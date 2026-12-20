-- Comprehensive Verification Suite for AH Stock Book (Pure ASCII Lua 5.1)
-- Covers:
--   1. Static hygiene (pure ASCII, zero OnUpdate, zero '|cff...||r') & Lua 5.1 bytecode caps
--      (locals <= 150, upvalues <= 40) on StockBookModel.lua, UI_StockBook.lua, and tools/lua_frame_dump.lua
--   2. Craftable-only filter (rejects isEnchant, non-craftable, gather, sellable=false, BoP/ITEM_BOP)
--   3. ON AH vs bound-free STORAGE split (multi-char real Inventory + readyBags==nil mock fallback)
--   4. Rolling 30d adaptive Suggested (period="30d" & knownCostOnly=false, down on low sell-through/expiries,
--      up on high sell-through + profit gate, 30d-only fallback, realm velocity fallback + suppression/obsHours)
--   5. effMin clamping (0 stock never stuck in LOW GAP), BELOW_MIN + forceOnce, batchStep multiple of numMade
--   6. Live pricing, 5% AH fee + 8h deposit math, NO_PRICE safety (missing output or reagent), SKIP_LOSS + override
--   7. Idempotent QueueRestocks -> craftOrderQueue -> syncUnifiedShoppingList, dedup, stale pruning,
--      long-CD & shared Transmute cap, and SeedStarterRecipes
--   8. Native UI & Host Shell integration (tab routing, slash /mm stockbook & /mm restock, API, empty state,
--      Quick Seed, pooled Add Recipe modal w/ bulk add & combat-guarded ESCAPE, inline Target edit, all 8 sorts,
--      host search, theme/skin/currency repaints, 20 pooled rows w/ zero allocations, Hide cleanup, zero OnUpdate)

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local addonDir = hostEnv.addonDir

local assertions = 0
local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function approxEq(a, b, tol)
	if type(a) ~= "number" or type(b) ~= "number" then return false end
	return math.abs(a - b) <= (tol or 1e-4)
end

local function stripWoWColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function countAllRegions()
	local total = 0
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and type(f._regions) == "table" then
			total = total + #f._regions
		end
	end
	return total
end

local function isDescendantOf(frame, ancestor)
	local cur = frame
	local guard = 0
	while cur and guard < 40 do
		if cur == ancestor then return true end
		cur = (cur.GetParent and cur:GetParent()) or cur._parent
		guard = guard + 1
	end
	return false
end

local function inspectLua51Bytecode(filePath)
	local fn, err = loadfile(filePath)
	check(fn ~= nil, "compile " .. filePath .. ": " .. tostring(err))
	local dump = string.dump(fn)
	check(dump:sub(1, 4) == "\27Lua" and dump:byte(5) == 0x51, "Lua 5.1 bytecode header for " .. filePath)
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

	local maxLocals, maxUpvalues, topLocals, protoCount = 0, 0, 0, 0

	local function readProto(depth)
		protoCount = protoCount + 1
		skipStr()
		readInt(intSize)
		readInt(intSize)
		local nups = readU8()
		local numparams = readU8()
		readU8()
		readU8()
		if nups > maxUpvalues then maxUpvalues = nups end

		local codeN = readInt(intSize)
		pos = pos + codeN * instSize
		local constN = readInt(intSize)
		for _ = 1, constN do
			local t = readU8()
			if t == 1 then
				pos = pos + 1
			elseif t == 3 then
				pos = pos + numSize
			elseif t == 4 then
				skipStr()
			end
		end
		local subN = readInt(intSize)
		for _ = 1, subN do
			readProto(depth + 1)
		end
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
		local peak = cur
		for i = 1, #events do
			cur = cur + events[i].d
			if cur > peak then peak = cur end
		end
		if peak > maxLocals then maxLocals = peak end
		if depth == 0 then topLocals = peak end
		local upNameN = readInt(intSize)
		for _ = 1, upNameN do
			skipStr()
		end
	end

	readProto(0)
	return {
		protos = protoCount,
		topLocals = topLocals,
		maxLocals = maxLocals,
		maxUpvalues = maxUpvalues,
	}
end

---------------------------------------------------------------------------------------------------
-- 1. Static Hygiene & Lua 5.1 Bytecode Caps
---------------------------------------------------------------------------------------------------
do
	local SB_FILES = {
		"StockBookModel.lua",
		"UI_StockBook.lua",
	}
	for _, fname in ipairs(SB_FILES) do
		local fullPath = addonDir .. fname
		local fh = io.open(fullPath, "rb")
		check(fh ~= nil, "Stock Book file exists: " .. fname)
		local src = fh:read("*a")
		fh:close()

		local nonAscii = 0
		for i = 1, #src do
			if src:byte(i) >= 128 then
				nonAscii = nonAscii + 1
			end
		end
		check(nonAscii == 0, fname .. " is pure ASCII (non-ASCII bytes=" .. tostring(nonAscii) .. ")")
		check(not src:match('SetScript%s*%(%s*["\']OnUpdate["\']'), fname .. " has zero SetScript OnUpdate")
		check(not src:match('HookScript%s*%(%s*["\']OnUpdate["\']'), fname .. " has zero HookScript OnUpdate")
		check(not src:find("||r", 1, true) and not src:match("|cff%x%x%x%x%x%x||"),
			fname .. " has zero '|cff...||r' double-pipe literal escapes")

		local bc = inspectLua51Bytecode(fullPath)
		check(bc.maxLocals <= 150, string.format("%s maxLocals <= 150 (got %d)", fname, bc.maxLocals))
		check(bc.maxUpvalues <= 40, string.format("%s maxUpvalues <= 40 (got %d)", fname, bc.maxUpvalues))
	end

	-- Also verify lua_frame_dump.lua topLocals stays strictly <= 150 (no new file-scope locals)
	local dumpBC = inspectLua51Bytecode(addonDir .. "tools/lua_frame_dump.lua")
	check(dumpBC.topLocals <= 150 and dumpBC.maxLocals <= 150 and dumpBC.maxUpvalues <= 40,
		string.format("tools/lua_frame_dump.lua bytecode caps <= 150L/<=40U (topL=%d maxL=%d maxU=%d)",
			dumpBC.topLocals, dumpBC.maxLocals, dumpBC.maxUpvalues))
end

local M = ns.StockBookModel
local SB = ns.StockBookUI
local app = ns.app
local Theme = ns.Theme
local Store = ns.Analytics and ns.Analytics.Store
local AModel = ns.Analytics and ns.Analytics.Model
local Inv = ns.Analytics and ns.Analytics.Inventory

check(type(M) == "table", "ns.StockBookModel loaded")
check(type(SB) == "table", "ns.StockBookUI loaded")
local REQUIRED_EXPORTS = {
	"GetStore", "Invalidate", "BuildSnapshot", "AddRecipe", "RemoveItem",
	"SetTargetQty", "SetItemConfig", "SetSettings", "ApplySuggestedTarget",
	"ApplyAllSuggestedTargets", "SearchCraftables", "QueueRestocks", "SeedStarterRecipes",
}
for _, fnName in ipairs(REQUIRED_EXPORTS) do
	check(type(M[fnName]) == "function", "StockBookModel exports M." .. fnName)
end
check(type(M._mutationRev) == "number", "StockBookModel exports numeric M._mutationRev")

local FIXED_NOW = 1796572800
hostEnv.setFixtureNow(FIXED_NOW)

local ACTIVE_ECON = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey) or "Normal-Horde"

local function resetState(econ)
	econ = econ or ACTIVE_ECON
	if hostEnv.clearSyntheticSnapshots then hostEnv.clearSyntheticSnapshots() end
	_G.MerchantMasterDB = _G.MerchantMasterDB or {}
	_G.MerchantMasterDB.economy = econ
	_G.MerchantMasterDB.stockBook = {}
	_G.MerchantMasterDB.craftOrderQueue = {}
	_G.MerchantMasterDB.chars = {}
	_G.MerchantMasterDB.ahPrices = {}
	_G.MerchantMasterDB.ahPrices[econ] = {}
	_G.MerchantMasterDB.ahPrices[ACTIVE_ECON] = {}
	_G.MerchantMasterDB.subCraftMode = "buy"
	_G.MerchantMasterLedgerDB = {
		schema = 1,
		subSchema = 2,
		inventory = {},
		lots = {},
		inTransitMail = {},
		guildInventory = {},
		ledger = {},
		basis = {},
	}
	if Store then
		if Store.Init then Store.Init() else Store.db = _G.MerchantMasterLedgerDB end
		Store.accountingVersion = (Store.accountingVersion or 1) + 1
	end
	if Inv then Inv.version = (Inv.version or 1) + 1 end
	if AModel and AModel.Invalidate then AModel.Invalidate() end
	if ns.InvalidateEconomyDetectCache then ns.InvalidateEconomyDetectCache() end
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	M.Invalidate()
	return econ
end

local function seedPrices(econ, priceMap)
	_G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
	local targetKeys = { econ }
	if econ ~= ACTIVE_ECON then targetKeys[2] = ACTIVE_ECON end
	for _, ek in ipairs(targetKeys) do
		local bank = _G.MerchantMasterDB.ahPrices[ek] or {}
		for id, copper in pairs(priceMap) do
			if copper == false then
				bank[id] = nil
			else
				bank[id] = { price = copper, qty = 50, absent = false, at = FIXED_NOW - 120 }
			end
		end
		bank._scannedAt = FIXED_NOW - 120
		_G.MerchantMasterDB.ahPrices[ek] = bank
	end
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	M.Invalidate(econ)
end

---------------------------------------------------------------------------------------------------
-- 2. Craftable-Only Filter (Rejects Enchant, Non-Craftable, Gather, Unsellable, BoP)
---------------------------------------------------------------------------------------------------
do
	local econ = resetState("SB-Filter-Horde")

	-- Reject real enchanting spell from catalog
	local enchRec = nil
	for _, rec in ipairs(ns.RECIPES or {}) do
		if rec and rec.isEnchant == true then enchRec = rec; break end
	end
	check(enchRec ~= nil and enchRec.isEnchant == true, "Catalog contains a real isEnchant recipe")
	check(M.IsCraftableRecipe(enchRec) == false, "IsCraftableRecipe rejects real isEnchant recipe")
	local eAdd, eErr = M.AddRecipe(enchRec, econ)
	check(eAdd == nil and type(eErr) == "string", "AddRecipe rejects isEnchant recipe cleanly")

	-- Reject synthetic isEnchant, gather, sellable=false, bop, zero-reagent recipes
	check(M.IsCraftableRecipe({ outputItemID = 10561, isEnchant = true, reagents = { { 3860, 1 } } }) == false,
		"Rejects synthetic isEnchant")
	check(M.IsCraftableRecipe({ outputItemID = 10561, prof = "gather", reagents = { { 3860, 1 } } }) == false,
		"Rejects gather recipe")
	check(M.IsCraftableRecipe({ outputItemID = 10561, prof = "engineering", sellable = false, reagents = { { 3860, 1 } } }) == false,
		"Rejects sellable == false recipe")
	check(M.IsCraftableRecipe({ outputItemID = 10561, prof = "engineering", bop = true, reagents = { { 3860, 1 } } }) == false,
		"Rejects bop == true recipe")
	check(M.IsCraftableRecipe({ outputItemID = 10561, prof = "engineering", reagents = {} }) == false,
		"Rejects recipe with empty reagents")

	-- Reject real BoP craftable (#250516 Acolyte's Chain Belt) & ITEM_BOP (#12662)
	local bopEntry, bopErr = M.AddRecipe(250516, econ)
	check(bopEntry == nil and type(bopErr) == "string", "AddRecipe rejects BoP craftable #250516")
	local itemBopEntry = M.AddRecipe(12662, econ)
	check(itemBopEntry == nil, "AddRecipe rejects ITEM_BOP #12662")

	-- Reject non-craftable raw materials (Black Lotus #13468, Runecloth #14047) & unknown ID
	check(M.AddRecipe(13468, econ) == nil, "AddRecipe rejects non-craftable Black Lotus #13468")
	check(M.AddRecipe(14047, econ) == nil, "AddRecipe rejects non-craftable Runecloth #14047")
	check(M.AddRecipe(999999, econ) == nil, "AddRecipe rejects unknown itemID #999999")

	-- Accept valid craftables including numMade=2 (#13423 Stonescale Oil)
	local rev0 = M._mutationRev
	local ok1 = M.AddRecipe(10561, econ, { targetQty = 12 })
	local ok2 = M.AddRecipe(13423, econ, { targetQty = 10 })
	check(ok1 ~= nil and ok1.itemID == 10561 and ok1.spellID == 12599 and ok1.targetQty == 12,
		"AddRecipe accepts Mithril Casing #10561")
	check(ok2 ~= nil and ok2.itemID == 13423 and ok2.spellID == 17551 and ok2.targetQty == 10,
		"AddRecipe accepts Stonescale Oil #13423 (numMade=2)")
	check(M._mutationRev == rev0 + 2, "AddRecipe increments M._mutationRev")

	-- Verify SearchCraftables excludes enchants & BoP and marks inBook correctly
	local searchRes = M.SearchCraftables("mithril casing", { econKey = econ, includePricing = false })
	local saw10561 = false
	for _, c in ipairs(searchRes) do
		check(c.recipe and M.IsCraftableRecipe(c.recipe), "SearchCraftables only returns craftable recipes")
		if c.itemID == 10561 then
			saw10561 = true
			check(c.inBook == true, "SearchCraftables flags #10561 as inBook=true")
		end
	end
	check(saw10561, "SearchCraftables finds Mithril Casing #10561")
	local exclRes = M.SearchCraftables("mithril casing", { econKey = econ, excludeInBook = true, includePricing = false })
	for _, c in ipairs(exclRes) do
		check(c.itemID ~= 10561, "SearchCraftables excludeInBook=true hides already-added #10561")
	end

	-- Tradeable Merchant's Favor & world engineering items previously misflagged sell=false / bop=true
	local fixedTradeable = { 260807, 260811, 260812, 260822, 260825, 260827, 274387, 274388 }
	for _, tid in ipairs(fixedTradeable) do
		local added = M.AddRecipe(tid, econ, { targetQty = 2 })
		check(added ~= nil and added.itemID == tid, "AddRecipe accepts tradeable engineering item #" .. tid)
		M.RemoveItem(tid, econ)
	end
	local function hasItem(list, wantID)
		for _, c in ipairs(list or {}) do
			if c.itemID == wantID then return true end
		end
		return false
	end
	check(hasItem(M.SearchCraftables("stealthman", { econKey = econ, includePricing = false }), 260827),
		"SearchCraftables finds Stealthman 52 #260827")
	check(hasItem(M.SearchCraftables("ultra recharge battery", { econKey = econ, includePricing = false }), 260822),
		"SearchCraftables finds Ultrasafe Rechargeable Battery #260822")
	check(hasItem(M.SearchCraftables("schematic: stealthman", { econKey = econ, includePricing = false }), 260827),
		"SearchCraftables matches recipeName (Schematic: Stealthman 52)")
	local allEng = M.SearchCraftables("engineering", { econKey = econ, includePricing = false, limit = 2500 })
	check(#allEng > 120, "SearchCraftables allows large profession queries past old 120 cap (" .. #allEng .. ")")

	-- Live C_Item.GetItemInfo bindType overrides stale static sellable=false / ITEM_BOP flags
	local prevGetItemInfo = _G.C_Item and _G.C_Item.GetItemInfo
	if _G.C_Item then
		ns.ITEM_BOP = ns.ITEM_BOP or {}
		ns.ITEM_BOP[260827] = true
		_G.C_Item.GetItemInfo = function(id)
			if id == 260827 then
				return "Stealthman 52", nil, 2, 55, 55, "Trade Goods", "Devices", 1, "", 134400, 5000, 7, 3, 0
			end
			if prevGetItemInfo then return prevGetItemInfo(id) end
			return nil
		end
		if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
		check(M.IsCraftableRecipe({ outputItemID = 260827, prof = "engineering", sellable = false, bop = true, reagents = { { 16204, 2 } } }) == true,
			"Live bindType=0 (Tradeable) overrides stale static sellable=false/ITEM_BOP in IsCraftableRecipe")
		ns.ITEM_BOP[260827] = nil
		_G.C_Item.GetItemInfo = prevGetItemInfo
		if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
	end
end

---------------------------------------------------------------------------------------------------
-- 3. Inventory Split: ON AH vs Bound-Free Storage (Real Multi-Char + readyBags==nil Mock Fallback)
---------------------------------------------------------------------------------------------------
do
	local econ = resetState("SB-Inv-Horde")
	seedPrices(econ, { [10561] = 29500, [3860] = 4500 })
	M.AddRecipe(10561, econ, { targetQty = 50 })

	-- Real multi-char inventory:
	--   CharA: bags=10 (boundBags=3 -> 7 ready), bank=8 (boundBank=2 -> 6 ready), mail=4
	--   CharB: bags=2 (boundBags=5 -> clamped 0 ready!), bank=3
	--   inTransit = 5, active AH lots = 6, gear = 1 (excluded), guildInventory = 9 (excluded)
	--   Expected: onAH = 6, inStorage = (7+0) + (6+3) + 4 + 5 = 25, totalStock = 31
	_G.MerchantMasterLedgerDB.inventory["SB-Inv-Horde-Forever-CharA"] = {
		econ = econ,
		updatedAt = FIXED_NOW,
		bankAt = FIXED_NOW,
		mailAt = FIXED_NOW,
		bags = { [10561] = 10 },
		bank = { [10561] = 8 },
		mail = { [10561] = 4 },
		boundBags = { [10561] = 3 },
		boundBank = { [10561] = 2 },
		gear = { [10561] = 1 },
	}
	_G.MerchantMasterLedgerDB.inventory["SB-Inv-Horde-Forever-CharB"] = {
		econ = econ,
		updatedAt = FIXED_NOW,
		bankAt = FIXED_NOW,
		bags = { [10561] = 2 },
		bank = { [10561] = 3 },
		boundBags = { [10561] = 5 },
	}
	_G.MerchantMasterLedgerDB.lots["SB-Inv-Horde-Forever-CharA"] = {
		[10561] = { { qty = 4, unit = 29500 }, { qty = 2, unit = 29800 } },
	}
	_G.MerchantMasterLedgerDB.inTransitMail = {
		{ econ = econ, toChar = "SB-Inv-Horde-Forever-CharA", expiresAt = FIXED_NOW + 3600, items = { [10561] = 5 } },
	}
	_G.MerchantMasterLedgerDB.guildInventory = {
		["SBTestGuild"] = { econ = econ, updatedAt = FIXED_NOW, tabItems = { [10561] = 9 } },
	}
	if Inv then Inv.version = (Inv.version or 1) + 1 end
	M.Invalidate(econ)

	local snap = M.BuildSnapshot(econ, { now = FIXED_NOW })
	local r = snap.byItemID[10561]
	check(r ~= nil, "Real multi-char inventory snapshot contains #10561")
	check(r.onAH == 6, "onAH counts active AH lots (expected 6, got " .. tostring(r.onAH) .. ")")
	check(r.readyBags == 7 and r.readyBank == 9 and r.mailQty == 4 and r.inTransitQty == 5,
		string.format("Bound-free storage buckets exact (readyBags=%s readyBank=%s mail=%s transit=%s)",
			tostring(r.readyBags), tostring(r.readyBank), tostring(r.mailQty), tostring(r.inTransitQty)))
	check(r.inStorage == 25 and r.totalStock == 31,
		string.format("inStorage=25 & totalStock=31 excluding bound/gear/guild (got %s / %s)",
			tostring(r.inStorage), tostring(r.totalStock)))

	-- Mock fallback when Inv.GetItemBreakdown omits readyBags / readyBank (readyBags == nil)
	local prevPrep = Inv.PrepareBreakdownContext
	local prevBD = Inv.GetItemBreakdown
	local prepCalls = 0
	Inv.PrepareBreakdownContext = function(ek)
		prepCalls = prepCalls + 1
		return { econFilter = ek, mock = true }
	end
	Inv.GetItemBreakdown = function(id)
		if id == 10561 then
			return { bags = 20, boundBags = 6, bank = 5, boundBank = 9, mail = 3, inTransit = 2, ah = 4 }
		end
		return { bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 0 }
	end
	M.Invalidate(econ)
	local snapMock = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
	Inv.PrepareBreakdownContext = prevPrep
	Inv.GetItemBreakdown = prevBD

	local rm = snapMock.byItemID[10561]
	check(prepCalls == 1, "PrepareBreakdownContext called exactly once per BuildSnapshot (got " .. tostring(prepCalls) .. ")")
	check(rm.onAH == 4, "Fallback mock preserves onAH=4")
	-- readyBags = max(0, 20-6)=14, readyBank = max(0, 5-9)=0, mail=3, inTransit=2 => inStorage=19, total=23
	check(rm.readyBags == 14 and rm.readyBank == 0 and rm.inStorage == 19 and rm.totalStock == 23,
		string.format("readyBags==nil mock fallback clamps bound stacks cleanly (readyBags=%s readyBank=%s inStorage=%s total=%s)",
			tostring(rm.readyBags), tostring(rm.readyBank), tostring(rm.inStorage), tostring(rm.totalStock)))
end

---------------------------------------------------------------------------------------------------
-- 4. Rolling 30d Adaptive Suggested (Up, Down, Expiries, Profit Gate, 30d Fallback, Realm Velocity)
---------------------------------------------------------------------------------------------------
do
	local econ = resetState("SB-Sug-Horde")
	seedPrices(econ, {
		-- Profitable outputs
		[10561] = 29500,   -- Mithril Casing (+profit)
		[13452] = 89000,   -- Elixir of the Mongoose (+profit)
		[13444] = 62000,   -- Major Mana Potion (+profit)
		[16006] = 485000,  -- Delicate Arcanite Converter (+profit)
		[13423] = 16500,   -- Stonescale Oil (numMade=2, +profit)
		[3829]  = 21000,   -- Frost Oil (numMade=2, +profit)
		-- Loss output (for profit-gate check on upward nudge!)
		[13446] = 12000,   -- Major Healing Potion (LOSS: 1.20g vs 3.35g mats)
		-- Reagents
		[3860]  = 4500,
		[13465] = 16000,
		[13466] = 14500,
		[8925]  = 500,
		[13463] = 9500,
		[13467] = 8000,
		[12360] = 380000,
		[14227] = 12000,
		[13422] = 9500,
		[3372]  = 400,
		[13464] = 8500,
		[3358]  = 2500,
		[3819]  = 3500,
	})
	M.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 1, defaultBatch = 1 }, econ)
	M.AddRecipe(10561, econ, { targetQty = 10 }) -- Case A: high sell-through + profit -> UP (1.20x)
	M.AddRecipe(16006, econ, { targetQty = 10 }) -- Case B: low sell-through (6/10 = 0.60 < 0.85) -> DOWN (0.60x)
	M.AddRecipe(13444, econ, { targetQty = 10 }) -- Case C: ahSoldLast7==0 & expSinceSale>0 -> DOWN (0.60x)
	M.AddRecipe(13446, econ, { spellID = 17556, targetQty = 10 }) -- Case D: high sell-through + LOSS -> profit gate blocks UP (steady 1.0x)
	M.AddRecipe(13452, econ, { targetQty = 10 }) -- Case E: 30d-only sales (last7=0, prev7=0, ahSold=90 -> 3/d)
	M.AddRecipe(13423, econ, { targetQty = 4 })  -- Case F: 0 personal sales -> realm velocity fallback (numMade=2!)
	M.AddRecipe(3829,  econ, { targetQty = 6 })  -- Case G: 0 personal sales + obsHours=2 -> uses Day-1 velocity immediately ("realm")

	local prevCompute = AModel.Compute
	local prevVel = ns.Pricing and ns.Pricing.GetItemSnapshotVelocity
	local prevSupp = ns.IsLocalSnapshotSuppressed
	local capturedView, capturedFilters = nil, nil

	AModel.Compute = function(viewName, filters)
		capturedView = viewName
		capturedFilters = filters
		local byID = {
			-- Case A (#10561): last7=42, prev7=42 -> dailyRate=6/d -> 8h base=2.0 -> 1.20x = 2.4 -> ceil = 3
			[10561] = { itemID = 10561, ahSold = 84, ahSoldLast7 = 42, ahSoldPrev7 = 42, expired = 0, expSinceSale = 0 },
			-- Case B (#16006): last7=60, prev7=60 -> dailyRate=120/7? No: (60*0.7+60*0.3)/7 = 60/7 = 8.571/d -> 8h base=2.857;
			--   closed=100+40=140, st=60/100=0.60 -> factor=0.60 -> 2.857*0.60 = 1.714 -> ceil=2
			[16006] = { itemID = 16006, ahSold = 60, ahSoldLast7 = 60, ahSoldPrev7 = 60, expired = 40, expSinceSale = 0 },
			-- Case C (#13444): last7=0, prev7=70 -> dailyRate=(70*0.3)/7 = 3.0/d -> 8h base=1.0;
			--   st=70/72=0.972 (>=0.85), but ahSoldLast7==0 and expSinceSale=2 -> factor=0.60, sugDir="down"
			[13444] = { itemID = 13444, ahSold = 70, ahSoldLast7 = 0, ahSoldPrev7 = 70, expired = 2, expSinceSale = 2 },
			-- Case D (#13446): high ST & ahSoldLast7=42, BUT profitPerUnitG < 0 -> MUST NOT nudge up!
			--   dailyRate=6.0/d -> 8h base=2.0 -> factor=1.0 (NOT 1.2) -> suggestedTarget=2
			[13446] = { itemID = 13446, ahSold = 84, ahSoldLast7 = 42, ahSoldPrev7 = 42, expired = 0, expSinceSale = 0 },
			-- Case E (#13452): last7=0, prev7=0, ahSold=180 -> dailyRate=180/30=6.0/d -> 8h base=2.0 -> steady -> 2
			[13452] = { itemID = 13452, ahSold = 180, ahSoldLast7 = 0, ahSoldPrev7 = 0, expired = 0, expSinceSale = 0 },
		}
		return { rows = {}, byItemID = byID }
	end

	local mockSuppressed = false
	ns.IsLocalSnapshotSuppressed = function() return mockSuppressed end
	if ns.Pricing then
		ns.Pricing.GetItemSnapshotVelocity = function(id)
			-- Case F (#13423 M0 trainer, 6% share, numMade=2): estDailySold=120 -> 120*0.06/24*8 = 2.4 -> ceil(2.4/2)*2 = 4
			if id == 13423 then return { estDailySold = 120, obsHours = 24 } end
			-- Case G (#3829 M0 open vendor recipe, 6% share, numMade=1): estDailySold=200, obsHours=2 -> 200*0.06/24*8 = 4.0 -> 4
			if id == 3829  then return { estDailySold = 200, obsHours = 2 } end
			return nil
		end
	end

	-- Seed 1 unit of #10561 in bags to verify suggestedMake = max(0, suggestedTarget - totalStock)
	_G.MerchantMasterLedgerDB.inventory["SB-Sug-Horde-Forever-Char"] = {
		econ = econ, updatedAt = FIXED_NOW, bags = { [10561] = 1 },
	}
	if Inv then Inv.version = (Inv.version or 1) + 1 end
	M.Invalidate(econ)

	local snap = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
	check(capturedView == "items" and capturedFilters ~= nil
		and capturedFilters.period == "30d"
		and capturedFilters.knownCostOnly == false
		and capturedFilters.char == "all"
		and capturedFilters.econ == econ,
		"Analytics.Model.Compute called with exact period='30d', knownCostOnly=false, char='all', econ")

	local rA = snap.byItemID[10561]
	check(rA.sugDir == "up" and approxEq(rA.sugFactor, 1.20) and rA.suggestedTarget == 3 and rA.suggestedMake == 2,
		string.format("Case A high-ST+profit nudges UP 1.20x (dir=%s f=%s sug=%s make=%s)",
			tostring(rA.sugDir), tostring(rA.sugFactor), tostring(rA.suggestedTarget), tostring(rA.suggestedMake)))

	local rB = snap.byItemID[16006]
	check(rB.sugDir == "down" and approxEq(rB.sugFactor, 0.60) and rB.suggestedTarget == 2,
		string.format("Case B low sell-through shifts DOWN (dir=%s f=%s sug=%s)",
			tostring(rB.sugDir), tostring(rB.sugFactor), tostring(rB.suggestedTarget)))

	local rC = snap.byItemID[13444]
	check(rC.sugDir == "down" and approxEq(rC.sugFactor, 0.60) and rC.suggestedTarget == 1,
		string.format("Case C zero last7 + expSinceSale shifts DOWN 0.60x (dir=%s f=%s sug=%s)",
			tostring(rC.sugDir), tostring(rC.sugFactor), tostring(rC.suggestedTarget)))

	local rD = snap.byItemID[13446]
	check(rD.profitPerUnitG < 0 and rD.sugDir == "steady" and approxEq(rD.sugFactor, 1.0) and rD.suggestedTarget == 2,
		string.format("Case D negative profit blocks upward nudge (profit=%s dir=%s f=%s sug=%s)",
			tostring(rD.profitPerUnitG), tostring(rD.sugDir), tostring(rD.sugFactor), tostring(rD.suggestedTarget)))

	local rE = snap.byItemID[13452]
	check(approxEq(rE.dailyRate, 6.0) and rE.sugDir == "steady" and rE.suggestedTarget == 2,
		string.format("Case E 30d-only sales fallback dailyRate=6.0 -> sug=2 (rate=%s dir=%s sug=%s)",
			tostring(rE.dailyRate), tostring(rE.sugDir), tostring(rE.suggestedTarget)))

	local rF = snap.byItemID[13423]
	check(rF.sugDir == "realm" and rF.suggestedTarget == 4 and (rF.suggestedTarget % 2 == 0)
		and type(rF.sugReason) == "string" and rF.sugReason:find("6%% share", 1, false) ~= nil,
		string.format("Case F 0 personal sales uses M0 6%% realm velocity aligned to numMade=2 (dir=%s sug=%s reason=%s)",
			tostring(rF.sugDir), tostring(rF.suggestedTarget), tostring(rF.sugReason)))

	local rG = snap.byItemID[3829]
	check(rG.sugDir == "realm" and rG.suggestedTarget == 4
		and type(rG.sugReason) == "string" and rG.sugReason:find("Day 1, 2h tracked, 6% share", 1, true) ~= nil,
		string.format("Case G uses obsHours=2 Day-1 M0 6%% velocity immediately (dir=%s sug=%s reason=%s)",
			tostring(rG.sugDir), tostring(rG.suggestedTarget), tostring(rG.sugReason)))

	-- Verify IsLocalSnapshotSuppressed() disables realm velocity fallback cleanly
	mockSuppressed = true
	M.Invalidate(econ)
	local snapSup = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
	check(snapSup.byItemID[13423].sugDir == "none" and snapSup.byItemID[13423].suggestedTarget == 4,
		"IsLocalSnapshotSuppressed()==true skips realm velocity fallback cleanly")
	mockSuppressed = false

	-- Verify ApplySuggestedTarget & ApplyAllSuggestedTargets
	M.Invalidate(econ)
	local appliedOne = M.ApplySuggestedTarget(10561, econ, { now = FIXED_NOW })
	check(appliedOne == 3 and M.GetStore(econ).items[10561].targetQty == 3,
		"ApplySuggestedTarget sets #10561 targetQty=3")
	local changedN = M.ApplyAllSuggestedTargets(econ, { now = FIXED_NOW })
	check(changedN >= 4 and M.GetStore(econ).items[16006].targetQty == 2 and M.GetStore(econ).items[13423].targetQty == 4 and M.GetStore(econ).items[3829].targetQty == 4,
		"ApplyAllSuggestedTargets applies remaining suggested targets cleanly (changed=" .. tostring(changedN) .. ")")

	AModel.Compute = prevCompute
	if ns.Pricing then ns.Pricing.GetItemSnapshotVelocity = prevVel end
	ns.IsLocalSnapshotSuppressed = prevSupp
end

---------------------------------------------------------------------------------------------------
-- 5. effMin Clamping, batchStep Multiple of numMade, Pricing/Deposit, NO_PRICE & SKIP_LOSS
---------------------------------------------------------------------------------------------------
do
	local econ = resetState("SB-Math-Horde")
	seedPrices(econ, {
		[10561] = 29500,  -- Mithril Casing (vendorSell=1000c=0.10g -> dep=0.02g; mats 3*0.45=1.35g)
		[3860]  = 4500,   -- Mithril Bar
		[13423] = 16500,  -- Stonescale Oil (numMade=2; mats 0.95+0.04=0.99g/2=0.495g/u)
		[13422] = 9500,   -- Stonescale Eel
		[3372]  = 400,    -- Leaded Vial
		[13446] = 20000,  -- Major Healing Potion (LOSS: 2.00g vs 3.35g mats)
		[13465] = 16000,
		[13464] = 8500,
		[8925]  = 500,
		[3829]  = 21000,  -- Frost Oil (numMade=2; LOW GAP test)
		[3358]  = 2500,
		[3819]  = 3500,
		-- #13444 Major Mana Potion: output priced, BUT reagent #13467 Icecap is MISSING -> NO_PRICE!
		[13444] = 62000,
		[13463] = 9500,
		[13467] = false,
		-- #16006 Delicate Arcanite Converter: output MISSING -> NO_PRICE!
		[16006] = false,
		[12360] = 380000,
		[14227] = 12000,
	})
	M.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 5, defaultBatch = 5 }, econ)

	-- 5a. effMin clamp: targetQty=2, minRestockQty=5, totalStock=0 -> effMin MUST clamp to 2 (NEVER LOW GAP at 0 stock!)
	M.AddRecipe(10561, econ, { targetQty = 2 })
	-- 5b. Stonescale Oil (numMade=2), defaultBatch=5 -> batchStep=ceil(5/2)*2=6; target=10, stock=3 -> shortfall=7 -> toMake=12, craftsNeeded=6!
	M.AddRecipe(13423, econ, { targetQty = 10 })
	-- 5c. Frost Oil (numMade=2), target=20, stock=18 -> shortfall=2 < effMin(5) -> BELOW_MIN (LOW GAP)
	M.AddRecipe(3829, econ, { targetQty = 20 })
	-- 5d. Major Healing Potion -> LOSS -> SKIP_LOSS
	M.AddRecipe(13446, econ, { spellID = 17556, targetQty = 10 })
	-- 5e. Major Mana Potion (missing 1 reagent) -> NO_PRICE
	M.AddRecipe(13444, econ, { targetQty = 10 })
	-- 5f. Delicate Arcanite Converter (missing sell price) -> NO_PRICE
	M.AddRecipe(16006, econ, { targetQty = 4 })

	_G.MerchantMasterLedgerDB.inventory["SB-Math-Horde-Forever-Char"] = {
		econ = econ,
		updatedAt = FIXED_NOW,
		bags = { [13423] = 3, [3829] = 18 },
	}
	if Inv then Inv.version = (Inv.version or 1) + 1 end
	M.Invalidate(econ)

	local snap = M.BuildSnapshot(econ, { now = FIXED_NOW })

	-- Verify exact deposit & profit math on #10561: sell=2.95g, dep=0.10*0.20=0.02g, net=2.95*0.95-0.02=2.7825g, craft=1.35g, profit=1.4325g
	local rMith = snap.byItemID[10561]
	check(rMith.effMin == 2 and rMith.status == "RESTOCK",
		string.format("0-stock item #10561 clamps effMin to targetQty=2 and stays RESTOCK (effMin=%s status=%s)",
			tostring(rMith.effMin), tostring(rMith.status)))
	check(approxEq(rMith.depositG, 0.02, 0.0005)
		and approxEq(rMith.craftCostG, 1.35, 0.001)
		and approxEq(rMith.netSellUnitG, 2.7825, 0.001)
		and approxEq(rMith.profitPerUnitG, 1.4325, 0.001),
		string.format("#10561 exact deposit/craft/profit math (dep=%s craft=%s net=%s profit=%s)",
			tostring(rMith.depositG), tostring(rMith.craftCostG), tostring(rMith.netSellUnitG), tostring(rMith.profitPerUnitG)))

	-- Verify Stonescale Oil numMade=2 batchStep & craftsNeeded
	local rOil = snap.byItemID[13423]
	check(rOil.recipeYield == 2 and rOil.batchStep == 6 and rOil.rawShortfall == 7
		and rOil.toMake == 12 and rOil.craftsNeeded == 6 and rOil.toMake == rOil.craftsNeeded * rOil.recipeYield
		and rOil.status == "RESTOCK" and rOil.queueQty == 12,
		string.format("Stonescale Oil numMade=2 batchStep=6 -> toMake=12 (6x) (step=%s make=%s crafts=%s)",
			tostring(rOil.batchStep), tostring(rOil.toMake), tostring(rOil.craftsNeeded)))

	-- Verify LOW GAP (BELOW_MIN) & forceOnce override
	local rGap = snap.byItemID[3829]
	check(rGap.status == "BELOW_MIN" and rGap.effMin == 5 and rGap.rawShortfall == 2 and rGap.queueQty == 0 and rGap.craftsNeeded == 0,
		"Frost Oil shortfall 2 < effMin 5 -> BELOW_MIN with queueQty=0")
	M.SetItemConfig(3829, { forceOnce = true }, econ)
	local snapForce = M.BuildSnapshot(econ, { now = FIXED_NOW })
	check(snapForce.byItemID[3829].status == "RESTOCK" and snapForce.byItemID[3829].queueQty == 6 and snapForce.byItemID[3829].craftsNeeded == 3,
		"forceOnce=true overrides BELOW_MIN to RESTOCK snapped to batchStep=6 (3x)")
	M.SetItemConfig(3829, { forceOnce = false }, econ)

	-- Verify NO_PRICE safety on missing reagent (#13444) AND missing sell price (#16006)
	local rNoReag = snap.byItemID[13444]
	check(rNoReag.craftCostG == nil and rNoReag.profitPerUnitG == nil and rNoReag.status == "NO_PRICE" and rNoReag.queueQty == 0,
		"Missing non-vendor reagent #13467 forces craftCostG=nil & status='NO_PRICE' with queueQty=0")
	local rNoSell = snap.byItemID[16006]
	check(rNoSell.sellPriceG == nil and rNoSell.profitPerUnitG == nil and rNoSell.status == "NO_PRICE" and rNoSell.queueQty == 0,
		"Missing sell price forces status='NO_PRICE' with queueQty=0")
	-- Per-item allowUnprofitable overrides NO_PRICE cleanly
	M.SetItemConfig(13444, { allowUnprofitable = true }, econ)
	check(M.BuildSnapshot(econ, { now = FIXED_NOW }).byItemID[13444].status == "RESTOCK",
		"allowUnprofitable=true overrides NO_PRICE cleanly")
	M.SetItemConfig(13444, { allowUnprofitable = false }, econ)

	-- Verify SKIP_LOSS guard + per-item & global overrides
	local rLoss = snap.byItemID[13446]
	check(rLoss.profitPerUnitG < 0 and rLoss.status == "SKIP_LOSS" and rLoss.queueQty == 0,
		"Unprofitable #13446 guarded as SKIP_LOSS when skipUnprofitable=true")
	M.SetItemConfig(13446, { allowUnprofitable = true }, econ)
	check(M.BuildSnapshot(econ, { now = FIXED_NOW }).byItemID[13446].status == "RESTOCK",
		"Per-item allowUnprofitable=true overrides SKIP_LOSS")
	M.SetItemConfig(13446, { allowUnprofitable = false }, econ)
	M.SetSettings({ skipUnprofitable = false }, econ)
	check(M.BuildSnapshot(econ, { now = FIXED_NOW }).byItemID[13446].status == "RESTOCK",
		"Global skipUnprofitable=false allows loss restock")
	M.SetSettings({ skipUnprofitable = true }, econ)

	-- Verify SetItemConfig per-item batchSize/minRestock & clearing via false
	M.SetItemConfig(13423, { batchSize = 4, minRestock = 2 }, econ)
	local sCfg = M.BuildSnapshot(econ, { now = FIXED_NOW }).byItemID[13423]
	check(sCfg.batchStep == 4 and sCfg.toMake == 8 and sCfg.craftsNeeded == 4,
		"Per-item batchSize=4 overrides defaultBatch=5 cleanly (toMake=8, 4x)")
	M.SetItemConfig(13423, { batchSize = false, minRestock = false }, econ)
	local sClr = M.GetStore(econ).items[13423]
	check(sClr.batchSize == nil and sClr.minRestock == nil, "SetItemConfig false clears per-item overrides")
end

---------------------------------------------------------------------------------------------------
-- 6. Idempotent QueueRestocks, Dedup, Stale Pruning, Transmute CD Guard, syncUnifiedShoppingList
---------------------------------------------------------------------------------------------------
do
	local econ = resetState("SB-Queue-Horde")
	seedPrices(econ, {
		[10561] = 29500,  [3860]  = 4500,   -- Mithril Casing (RESTOCK)
		[13423] = 16500,  [13422] = 9500,   [3372] = 400, -- Stonescale Oil (RESTOCK, yield=2)
		[13446] = 20000,  [13465] = 16000,  [13464] = 8500, [8925] = 500, -- Major Healing (SKIP_LOSS)
		[3829]  = 21000,  [3358]  = 2500,   [3819] = 3500, -- Frost Oil (LOW GAP)
		[7082]  = 500000, [7080]  = 200000, -- Transmute: Water to Air (cd=82800 -> max 1)
		[12360] = 600000, [12359] = 10000,  [12363] = 300000, -- Transmute: Arcanite (shared transmute CD!)
	})
	M.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 1, defaultBatch = 1 }, econ)
	M.AddRecipe(10561, econ, { targetQty = 10 })
	M.AddRecipe(13423, econ, { targetQty = 8 })
	M.AddRecipe(13446, econ, { spellID = 17556, targetQty = 10 })
	M.AddRecipe(3829,  econ, { targetQty = 20 })
	M.AddRecipe(7082,  econ, { targetQty = 5 })
	M.AddRecipe(12360, econ, { targetQty = 5 })

	_G.MerchantMasterLedgerDB.inventory["SB-Queue-Horde-Forever-Char"] = {
		econ = econ, updatedAt = FIXED_NOW, bags = { [3829] = 18 },
	}
	if Inv then Inv.version = (Inv.version or 1) + 1 end
	M.Invalidate(econ)

	-- Pre-seed 1 manual entry for #10561 (qty=3, no source) + 1 unrelated manual entry (#13452) + 1 stale stock_book entry (#13444)
	_G.MerchantMasterDB.craftOrderQueue = {
		{ spellID = 12599, outputItemID = 10561, prof = "engineering", qty = 3 },
		{ spellID = 17571, outputItemID = 13452, prof = "alchemy",     qty = 7, source = "manual" },
		{ spellID = 17580, outputItemID = 13444, prof = "alchemy",     qty = 9, source = "stock_book", econ = econ },
	}

	-- Single-item idempotency & dedup against manual #10561
	local cbCalls = 0
	local r1 = M.QueueRestocks(econ, {
		itemID = 10561,
		onQueueChanged = function() cbCalls = cbCalls + 1 end,
	})
	check(cbCalls == 1 and r1.queued == 1 and r1.updated == 1 and r1.added == 0,
		"Single-item QueueRestocks updates existing manual #10561 without duplicating")
	local cnt10561, qty10561 = 0, 0
	for _, q in ipairs(_G.MerchantMasterDB.craftOrderQueue) do
		if q.outputItemID == 10561 or q.spellID == 12599 then
			cnt10561 = cnt10561 + 1
			qty10561 = q.qty
		end
	end
	check(cnt10561 == 1 and qty10561 == 10, "Exactly 1 #10561 queue entry with updated qty=10")

	local r1Again = M.QueueRestocks(econ, { itemID = 10561, skipSync = true })
	check(r1Again.unchanged == 1 and r1Again.added == 0 and r1Again.updated == 0,
		"Second single-item QueueRestocks is strictly idempotent (unchanged=1)")

	-- Restock All: verify host syncUnifiedShoppingList fires, stale stock_book #13444 is pruned,
	-- unrelated manual #13452 is preserved, SKIP_LOSS/LOW GAP counted, and long-CD Transmute capped at 1 + shared CD skipped!
	local prevSync = app.syncUnifiedShoppingList
	local syncCalls = 0
	app.syncUnifiedShoppingList = function(...)
		syncCalls = syncCalls + 1
		if prevSync then return prevSync(...) end
	end
	local rAll = M.QueueRestocks(econ)
	app.syncUnifiedShoppingList = prevSync

	check(syncCalls == 1, "Restock All invokes app.syncUnifiedShoppingList automatically (got " .. tostring(syncCalls) .. ")")
	check(rAll.pruned == 1, "Restock All pruned 1 stale source=='stock_book' entry (#13444), got " .. tostring(rAll.pruned))
	check(rAll.skippedLoss == 1 and rAll.skippedGap == 1 and rAll.skippedCooldown == 1,
		string.format("Restock All tallies skippedLoss=%d skippedGap=%d skippedCooldown=%d",
			rAll.skippedLoss, rAll.skippedGap, rAll.skippedCooldown))
	check(rAll.queued == 3, "Restock All queued 3 items (#10561, #13423, and 1 Transmute), got " .. tostring(rAll.queued))

	local seenManual13452, seenStale13444, transmuteCount, transmuteMaxQty = false, false, 0, 0
	for _, q in ipairs(_G.MerchantMasterDB.craftOrderQueue) do
		if q.outputItemID == 13452 then seenManual13452 = true end
		if q.outputItemID == 13444 then seenStale13444 = true end
		if q.outputItemID == 7082 or q.outputItemID == 12360 then
			transmuteCount = transmuteCount + 1
			if (q.qty or 0) > transmuteMaxQty then transmuteMaxQty = q.qty end
		end
	end
	check(seenManual13452 and not seenStale13444,
		"Restock All preserves unrelated manual #13452 and removes stale stock_book #13444")
	check(transmuteCount == 1 and transmuteMaxQty == 1,
		string.format("Shared Transmute CD enforces 1 transmute capped at qty=1 (count=%d maxQty=%d)", transmuteCount, transmuteMaxQty))

	-- Re-running Restock All immediately is idempotent (0 added, 0 updated, 0 pruned)
	local rAll2 = M.QueueRestocks(econ, { skipSync = true })
	check(rAll2.added == 0 and rAll2.updated == 0 and rAll2.pruned == 0 and rAll2.unchanged == 3,
		"Repeated Restock All is strictly idempotent")

	-- Verify SeedStarterRecipes populates profitable craftables on an empty book
	local seedEcon = resetState("SB-Seed-Horde")
	seedPrices(seedEcon, {
		[10561] = 29500, [3860]  = 4500,
		[13423] = 16500, [13422] = 9500, [3372] = 400,
		[13452] = 89000, [13465] = 16000, [13466] = 14500, [8925] = 500,
		[13444] = 62000, [13463] = 9500, [13467] = 8000,
		[16006] = 485000, [12360] = 380000, [14227] = 12000,
	})
	local addedN, addedIDs = M.SeedStarterRecipes(seedEcon, { count = 5 })
	check(addedN == 5 and #addedIDs == 5, "SeedStarterRecipes seeds 5 profitable craftables (got " .. tostring(addedN) .. ")")
end

---------------------------------------------------------------------------------------------------
-- 7. Native UI & Host Shell Integration, Empty State, Add-Recipe Modal, Sorts, Themes, Zero Alloc
---------------------------------------------------------------------------------------------------
do
	local uiEcon = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey) or "Normal-Horde"
	resetState(uiEcon)
	seedPrices(uiEcon, {
		[10561] = 29500, [3860]  = 4500,
		[13423] = 16500, [13422] = 9500, [3372] = 400,
		[13452] = 89000, [13465] = 16000, [13466] = 14500, [8925] = 500,
		[13444] = 62000, [13463] = 9500, [13467] = 8000,
		[16006] = 485000, [12360] = 380000, [14227] = 12000,
		[13446] = 20000, [13464] = 8500,
		[3829]  = 21000, [3358]  = 2500, [3819] = 3500,
	})

	-- Tab routing: Sidebar button, Slash commands (/mm stockbook & /mm restock), MerchantMasterAPI.OpenStockBook
	if not app.panel:IsShown() then app.togglePanel("dashboard") else app.setTab("dashboard") end
	local sbBtn = app.ui and app.ui.navBtns and app.ui.navBtns.stock_book
	check(sbBtn ~= nil and sbBtn.targetTab == "stock_book" and sbBtn.labelFs:GetText() == "Stock Book",
		"Sidebar exposes Stock Book nav button")
	sbBtn:Click("LeftButton")
	check(app.activeTab == "stock_book" and app.ui.stockBookView and app.ui.stockBookView:IsShown(),
		"Clicking Stock Book nav button activates app.ui.stockBookView")

	app.setTab("dashboard")
	_G.SlashCmdList.MERCHANTMASTER("stockbook")
	check(app.activeTab == "stock_book", "'/mm stockbook' opens Stock Book tab")
	app.setTab("dashboard")
	_G.SlashCmdList.MERCHANTMASTER("restock")
	check(app.activeTab == "stock_book", "'/mm restock' opens Stock Book tab")
	app.setTab("dashboard")
	check(type(_G.MerchantMasterAPI.OpenStockBook) == "function", "MerchantMasterAPI.OpenStockBook exported")
	_G.MerchantMasterAPI.OpenStockBook()
	check(app.activeTab == "stock_book", "MerchantMasterAPI.OpenStockBook opens Stock Book tab")

	local view = app.ui.stockBookView
	local cc = view.controlCard
	local tc = view.tableCard
	check(cc ~= nil and tc ~= nil and #tc.rows == 20, "UI_StockBook pre-allocates exactly 20 pooled table rows")

	-- Empty state on 0 recipes
	SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "" })
	check(tc.emptyState:IsShown(), "Empty state shown when 0 recipes in Stock Book")
	check(tc.emptyState.titleFs:GetText() == "No craftable items in your AH Stock Book yet.",
		"Empty state displays exact spec title string")
	check(tc.emptyState.addBtn:IsShown() and tc.emptyState.seedBtn:IsShown(),
		"Empty state shows '+ Add Recipe' and 'Quick Seed Top 5 Profitable Crafts' buttons")

	-- Quick Seed button populates profitable crafts and hides empty state
	tc.emptyState.seedBtn:Click("LeftButton")
	check(not tc.emptyState:IsShown() and #(view._filteredRows or {}) == 5,
		"Clicking Quick Seed populates 5 profitable crafts and hides empty state")

	-- Add LOSS SKIP (#13446) & LOW GAP (#3829) items + stock so all interactive badges are present
	M.AddRecipe(13446, uiEcon, { spellID = 17556, targetQty = 10 })
	M.AddRecipe(3829,  uiEcon, { targetQty = 20 })
	M.AddRecipe(13423, uiEcon, { targetQty = 12 })
	_G.MerchantMasterLedgerDB.inventory[uiEcon .. "-Forever-UIHero"] = {
		econ = uiEcon, updatedAt = FIXED_NOW, bags = { [3829] = 18 },
	}
	if Inv then Inv.version = (Inv.version or 1) + 1 end
	SB.Invalidate()
	SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "" })

	-- Verify Add Recipe pooled modal: parented to UIParent (immune to panel strata demotion),
	-- sits strictly above catcher, opens/searches/toggles Known Only, click adds & STAYS OPEN,
	-- click again removes, combat-guarded ESCAPE, outside-click catcher, and tab-switch CloseModals()
	if app.panel and app.panel.SetFrameStrata then app.panel:SetFrameStrata("MEDIUM") end
	if app.syncPanelEscapeBehavior then app.syncPanelEscapeBehavior() end
	cc.addBtn:Click("LeftButton")
	check(view.addModal and view.addModal:IsShown() and view.addCatcher and view.addCatcher:IsShown(),
		"Clicking '+ Add Recipe' opens pooled addModal + catcher")
	check(view.addModal:GetParent() == (_G.UIParent or view:GetParent()),
		"addModal is parented to UIParent so panel strata changes cannot demote it below addCatcher")
	if view.addModal.GetFrameStrata and view.addCatcher.GetFrameStrata then
		check(view.addModal:GetFrameStrata() == "DIALOG" and view.addCatcher:GetFrameStrata() == "DIALOG",
			"addModal and addCatcher both live in DIALOG strata")
	end
	check(view.addModal:GetFrameLevel() > view.addCatcher:GetFrameLevel(),
		string.format("addModal frameLevel sits strictly above addCatcher (%d > %d)",
			tonumber(view.addModal:GetFrameLevel()) or 0,
			tonumber(view.addCatcher:GetFrameLevel()) or 0))
	view.addModal.searchBox:SetText("mithril casing")
	check(view.addModal.searchClear:IsShown() and view.addModal.rows[1]:IsShown(),
		"Add Recipe modal filters live on 'mithril casing'")
	local firstCand = view.addModal.rows[1]._cand
	check(firstCand ~= nil and firstCand.itemID == 10561, "First search hit is Mithril Casing #10561")
	local wasIn = (M.GetStore(uiEcon).items[10561] ~= nil)
	view.addModal.rows[1]:Click("LeftButton")
	check(view.addModal:IsShown(), "Clicking modal row keeps Add Recipe modal open for bulk adding")
	check((M.GetStore(uiEcon).items[10561] ~= nil) == (not wasIn),
		"Clicking modal row toggles item membership live")
	view.addModal.rows[1]:Click("LeftButton")
	check((M.GetStore(uiEcon).items[10561] ~= nil) == wasIn,
		"Second click in Add Recipe modal restores item membership cleanly")
	view.addModal.knownOnlyBtn:Click("LeftButton")
	check(view._pickerKnownOnly == true, "Known Only toggle updates picker filter")
	view.addModal.knownOnlyBtn:Click("LeftButton")
	view.addModal.searchClear:Click("LeftButton")
	check((view._pickerSearch or "") == "" and not view.addModal.searchClear:IsShown(),
		"Modal searchClear resets query cleanly")

	-- Combat-guarded ESCAPE on addModal (SetPropagateKeyboardInput is combat-protected; EnableKeyboard(false) is safe & required in combat per LIST-014)
	local escFn = view.addModal:GetScript("OnKeyDown")
	check(type(escFn) == "function", "Add Recipe modal binds OnKeyDown ESCAPE handler")
	local prevCombat = _G.InCombatLockdown
	local prevSetProp = view.addModal.SetPropagateKeyboardInput
	local prevEnKey = view.addModal.EnableKeyboard
	local combatProtectedCalls = 0
	local combatEnableFalseCalls = 0
	view.addModal.SetPropagateKeyboardInput = function(self, v)
		if _G.InCombatLockdown and _G.InCombatLockdown() then combatProtectedCalls = combatProtectedCalls + 1 end
		if prevSetProp then return prevSetProp(self, v) end
	end
	view.addModal.EnableKeyboard = function(self, v)
		if _G.InCombatLockdown and _G.InCombatLockdown() then
			if v == false then
				combatEnableFalseCalls = combatEnableFalseCalls + 1
			else
				combatProtectedCalls = combatProtectedCalls + 1
			end
		end
		if prevEnKey then return prevEnKey(self, v) end
	end
	_G.InCombatLockdown = function() return true end
	escFn(view.addModal, "ESCAPE")
	check(combatProtectedCalls == 0 and combatEnableFalseCalls >= 1 and not view.addModal:IsShown() and view.addModal._pendingKeyDisable == true,
		"ESCAPE during combat lockdown hides modal, calls EnableKeyboard(false) with 0 protected SetPropagateKeyboardInput calls, and queues pendingKeyDisable")
	_G.InCombatLockdown = function() return false end
	local onEv = view.addModal:GetScript("OnEvent")
	if onEv then onEv(view.addModal, "PLAYER_REGEN_ENABLED") end
	check(view.addModal._pendingKeyDisable == false, "PLAYER_REGEN_ENABLED clears deferred pendingKeyDisable cleanly")
	cc.addBtn:Click("LeftButton")
	check(view.addModal:IsShown(), "Modal reopens cleanly out of combat")
	escFn(view.addModal, "ESCAPE")
	check(not view.addModal:IsShown() and app.panel:IsShown() and view.addModal.propagate == false,
		"ESCAPE out of combat consumes key (propagate=false) and closes addModal without closing main panel")
	view.addModal.SetPropagateKeyboardInput = prevSetProp
	view.addModal.EnableKeyboard = prevEnKey
	_G.InCombatLockdown = prevCombat

	-- Outside-click catcher & tab-switch CloseModals()
	cc.addBtn:Click("LeftButton")
	check(view.addModal:IsShown(), "Modal reopens before catcher test")
	view.addCatcher:Click("LeftButton")
	check(not view.addModal:IsShown(), "Outside-click catcher closes addModal cleanly")
	cc.addBtn:Click("LeftButton")
	check(view.addModal:IsShown(), "Modal reopens before tab-switch test")
	app.setTab("watchlist")
	check(not view.addModal:IsShown(), "Switching away from Stock Book invokes CloseModals()")
	app.setTab("stock_book")

	-- Row controls: TARGET +/- and inline EditBox, STATUS LOSS SKIP override, LOW GAP hover +Force, +Queue & RepaintShoppingQty
	local function findVisibleRow(itemID)
		for i = 1, #tc.rows do
			local r = tc.rows[i]
			if r:IsShown() and r._row and r._row.itemID == itemID then return r end
		end
		return nil
	end

	local rOilUI = findVisibleRow(13423)
	check(rOilUI ~= nil, "Stonescale Oil #13423 row is visible in Stock Book table")
	check(rOilUI.makeFs:GetText():find("x)", 1, true) ~= nil,
		"Yield > 1 row renders 'Nu (Cx)' in TO MAKE column (got '" .. tostring(rOilUI.makeFs:GetText()) .. "')")
	local tgtBefore = rOilUI._row.targetQty
	rOilUI.incBtn:Click("LeftButton")
	check(M.GetStore(uiEcon).items[13423].targetQty == tgtBefore + 2,
		"Clicking '+' on yield=2 row increments targetQty by recipeYield (+2)")
	rOilUI.decBtn:Click("LeftButton")
	check(M.GetStore(uiEcon).items[13423].targetQty == tgtBefore,
		"Clicking '-' on yield=2 row decrements targetQty by recipeYield (-2)")

	-- Inline EditBox entry on TARGET value button
	rOilUI.valBtn:Click("LeftButton")
	check(tc.targetEdit:IsShown() and tc.targetEdit._itemID == 13423, "Clicking TARGET number opens pooled inline EditBox")
	tc.targetEdit:SetText("16")
	local onEnterEdit = tc.targetEdit:GetScript("OnEnterPressed")
	check(type(onEnterEdit) == "function", "Inline target EditBox has OnEnterPressed handler")
	onEnterEdit(tc.targetEdit)
	check(not tc.targetEdit:IsShown() and M.GetStore(uiEcon).items[13423].targetQty == 16,
		"Committing inline EditBox updates targetQty=16 and hides EditBox")

	-- LOSS SKIP clickable override
	local rLossUI = findVisibleRow(13446)
	check(rLossUI ~= nil and rLossUI.statusBtn.fs:GetText() == "LOSS SKIP",
		"Loss row #13446 renders 'LOSS SKIP' status pill (got '" .. tostring(rLossUI and rLossUI.statusBtn.fs:GetText()) .. "')")
	rLossUI.statusBtn:Click("LeftButton")
	check(M.GetStore(uiEcon).items[13446].allowUnprofitable == true,
		"Clicking LOSS SKIP enables per-item allowUnprofitable override")
	M.SetItemConfig(13446, { allowUnprofitable = false }, uiEcon)
	SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "" })

	-- LOW GAP hover -> '+Force' and click -> forces queue
	local rGapUI = findVisibleRow(3829)
	check(rGapUI ~= nil and rGapUI.statusBtn.fs:GetText() == "LOW GAP",
		"Low-gap row #3829 renders 'LOW GAP' status pill (got '" .. tostring(rGapUI and rGapUI.statusBtn.fs:GetText()) .. "')")
	rGapUI.statusBtn:GetScript("OnEnter")(rGapUI.statusBtn)
	check(rGapUI.statusBtn.fs:GetText() == "+Force", "Hovering LOW GAP reveals '+Force' label")
	rGapUI.statusBtn:GetScript("OnLeave")(rGapUI.statusBtn)
	check(rGapUI.statusBtn.fs:GetText() == "LOW GAP", "Leaving LOW GAP restores 'LOW GAP' label")

	-- Restock All CTA + Shopping List RepaintShoppingQty live sync on clearUnifiedShoppingList
	cc.restockAllBtn:Click("LeftButton")
	check(cc.feedbackFrame:IsShown() and #(cc.feedbackFs:GetText() or "") > 0,
		"Clicking Restock All displays feedback banner")
	local rOilAfterQ = findVisibleRow(13423)
	check(rOilAfterQ ~= nil and rOilAfterQ.statusBtn.fs:GetText():find("^QUEUED") ~= nil,
		"Restocked row #13423 displays 'QUEUED' pill (got '" .. tostring(rOilAfterQ and rOilAfterQ.statusBtn.fs:GetText()) .. "')")
	app.clearUnifiedShoppingList()
	local rOilAfterClr = findVisibleRow(13423)
	check(rOilAfterClr ~= nil and rOilAfterClr.statusBtn.fs:GetText() == "+Queue",
		"Host clearUnifiedShoppingList triggers RepaintShoppingQty -> '+Queue' immediately")

	-- All 8 column header sorts asc/desc + right-click reset
	check(#tc.headers == 8, "Stock Book table exposes 8 sortable column headers")
	for i = 1, #tc.headers do
		local hb = tc.headers[i]
		for pass = 1, 2 do
			local okSort, errSort = pcall(hb:GetScript("OnClick"), hb, "LeftButton")
			check(okSort, "Column sort " .. tostring(hb._colKey) .. " pass " .. pass .. " succeeds: " .. tostring(errSort))
			local txt = stripWoWColors(hb.fs:GetText())
			check(txt:find(" ^", 1, true) ~= nil or txt:find(" v", 1, true) ~= nil,
				"Sorted header renders ASCII ' ^'/' v' indicator (got '" .. txt .. "')")
		end
	end
	tc.headers[1]:GetScript("OnClick")(tc.headers[1], "RightButton")
	check(view._sortCol == "default", "Right-clicking column header resets sort to default")

	-- Host ctx.search filtering + filtered empty state + Clear Search
	SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "stonescale" })
	check(#(view._filteredRows or {}) == 1 and view._filteredRows[1].itemID == 13423,
		"Host search 'stonescale' filters Stock Book down to Stonescale Oil #13423")
	SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "zzz_no_match_zzz" })
	check(#(view._filteredRows or {}) == 0 and tc.emptyState:IsShown() and tc.emptyState.clearBtn:IsShown(),
		"Non-matching search shows filtered empty state with Clear Search button")
	tc.emptyState.clearBtn:Click("LeftButton")
	check((view._searchQuery or "") == "" and #(view._filteredRows or {}) >= 5,
		"Clicking Clear Search restores full Stock Book rows")

	-- Theme & Skin & Currency repaints (Dark, Light, and custom Warcraft skins)
	local prevSkin = Theme.GetSkin and Theme.GetSkin() or "standard"
	local prevMode = Theme.GetMode and Theme.GetMode() or "dark"
	for _, mode in ipairs({ "light", "dark" }) do
		if Theme.SetMode then Theme.SetMode(mode) end
		SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "" })
	end
	if Theme.SetSkin then
		for _, sk in ipairs({ "goblin", "human", "night_elf", "orc", "undead", "standard" }) do
			Theme.SetSkin(sk)
			SB.Layout(960, 620)
			SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "" })
		end
		Theme.SetSkin(prevSkin)
	end
	if Theme.SetMode then Theme.SetMode(prevMode) end

	-- ZERO frame & region allocations across repeated Refresh, Layout, Sort, RepaintShoppingQty, and Hovers
	SB.Layout(1020, 640)
	SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "" })
	local framesBefore = #createdFrames
	local regionsBefore = countAllRegions()
	for _ = 1, 2 do
		SB.Layout(680, 520)
		SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "" })
		SB.Layout(1180, 680)
		SB.Refresh({ econInfo = { effectiveKey = uiEcon }, search = "" })
		SB.RepaintShoppingQty()
		for i = 1, #tc.headers do
			tc.headers[i]:GetScript("OnClick")(tc.headers[i], "LeftButton")
		end
		tc.headers[1]:GetScript("OnClick")(tc.headers[1], "RightButton")
		for i = 1, 3 do
			local r = tc.rows[i]
			if r and r:IsShown() then
				r:GetScript("OnEnter")(r)
				r:GetScript("OnLeave")(r)
				r.onAHHit:GetScript("OnEnter")(r.onAHHit)
				r.onAHHit:GetScript("OnLeave")(r.onAHHit)
				r.storageHit:GetScript("OnEnter")(r.storageHit)
				r.storageHit:GetScript("OnLeave")(r.storageHit)
				r.sugBox:GetScript("OnEnter")(r.sugBox)
				r.sugBox:GetScript("OnLeave")(r.sugBox)
				r.makeHit:GetScript("OnEnter")(r.makeHit)
				r.makeHit:GetScript("OnLeave")(r.makeHit)
				r.profitHit:GetScript("OnEnter")(r.profitHit)
				r.profitHit:GetScript("OnLeave")(r.profitHit)
				r.statusBtn:GetScript("OnEnter")(r.statusBtn)
				r.statusBtn:GetScript("OnLeave")(r.statusBtn)
				r.removeBtn:GetScript("OnEnter")(r.removeBtn)
				r.removeBtn:GetScript("OnLeave")(r.removeBtn)
			end
		end
	end
	local framesAfter = #createdFrames
	local regionsAfter = countAllRegions()
	check(framesAfter == framesBefore,
		string.format("Zero frame allocations on Stock Book Refresh/Layout/Sort/Repaint/Hover (before=%d after=%d)",
			framesBefore, framesAfter))
	check(regionsAfter == regionsBefore,
		string.format("Zero region allocations on Stock Book Refresh/Layout/Sort/Repaint/Hover (before=%d after=%d)",
			regionsBefore, regionsAfter))

	-- Hide() hides GameTooltip cleanly & zero runtime OnUpdate scripts across entire Stock Book subtree
	tc.rows[1]:GetScript("OnEnter")(tc.rows[1])
	check(_G.GameTooltip:IsShown(), "GameTooltip shown on row hover before Hide()")
	view:Hide()
	check(not _G.GameTooltip:IsShown(), "Stock Book view:Hide() hides GameTooltip cleanly")
	view:Show()

	local onUpdateCount = 0
	for i = 1, #createdFrames do
		local f = createdFrames[i]
		if f and (isDescendantOf(f, view) or isDescendantOf(f, view.addModal)) then
			if f.GetScript and f:GetScript("OnUpdate") ~= nil then
				onUpdateCount = onUpdateCount + 1
			end
		end
	end
	check(onUpdateCount == 0, "Zero runtime OnUpdate scripts across Stock Book UI subtree (got " .. tostring(onUpdateCount) .. ")")

	-- Cleanup cleanly
	SB.CloseModals()
	if app.panel and app.panel.Hide then app.panel:Hide() end
	resetState(uiEcon)
end

---------------------------------------------------------------------------------------------------
-- 8. Round 1 Live ON AH & STORAGE Parity, BoE Swap, Forever Alias Merge, QueryOwnedAuctions Prime
---------------------------------------------------------------------------------------------------
do
	local Capture = ns.Analytics and ns.Analytics.Capture
	check(Capture ~= nil, "Analytics.Capture loaded for Round 1 parity checks")

	local econ = ACTIVE_ECON
	local curChar, curEcon = Store.CurrentCharAndEcon()
	check(type(curChar) == "string" and curChar ~= "", "Store.CurrentCharAndEcon resolves active charKey")
	econ = curEcon or econ

	local prevAHFrame = _G.AuctionHouseFrame
	local prevCAH = _G.C_AuctionHouse
	local prevHasNewMail = _G.HasNewMail
	local prevCContainer = _G.C_Container
	local prevCItemIsBound = _G.C_Item and _G.C_Item.IsBound
	local prevCTimer = _G.C_Timer
	local prevAppChar = app.char
	local prevAppCharKey = app.charKey
	local prevBuyingMode = app._ahBuyingMode
	local prevLoggedIn = Capture.loggedIn
	local prevTestReady = Capture._testReady
	local prevVisitedMail = Capture.visitedMailboxThisSession

	local ok8, err8 = pcall(function()
		-- 8a. Owner bug-report scenario:
		-- 20x Gnomish Universal Remote (#7506), 1x Dimensional Ripper - Everlook (#18984),
		-- 1x Goblin Jumper Cables XL (#18587), 1x Lifelike Mechanical Toad (#15996) as status==0,
		-- PLUS 3x Sold: (#7506, status==1), while HasNewMail()==true and DB.lots only has 4 Remotes!
		resetState(econ)
		Capture.loggedIn = true
		Capture._testReady = true
		Capture.visitedMailboxThisSession = false

		seedPrices(econ, {
			[7506]  = 85000, [2841] = 1200, [4375] = 4500, [814] = 900, [818] = 3500, [774] = 2500,
			[18984] = 320000, [7910] = 18000, [3860] = 4500, [7077] = 16000, [18631] = 45000, [10586] = 12000,
			[18587] = 290000, [15994] = 9500, [7191] = 18000, [14227] = 12000,
			[15996] = 210000, [12803] = 24000, [10558] = 15000, [8170] = 4200,
		})
		M.AddRecipe(7506,  econ, { targetQty = 25 })
		M.AddRecipe(18984, econ, { targetQty = 3 })
		M.AddRecipe(18587, econ, { targetQty = 3 })
		M.AddRecipe(15996, econ, { targetQty = 3 })

		-- Seed stale partial DB.lots (only 4 Remotes, simulating Auctionator/external postings)
		_G.MerchantMasterLedgerDB.lots[curChar] = {
			[7506] = {
				{ qty = 1, unit = 85000, auctionID = 5001, postedAt = FIXED_NOW - 600 },
				{ qty = 1, unit = 85000, auctionID = 5002, postedAt = FIXED_NOW - 600 },
				{ qty = 1, unit = 85000, auctionID = 5003, postedAt = FIXED_NOW - 600 },
				{ qty = 1, unit = 85000, auctionID = 5004, postedAt = FIXED_NOW - 600 },
			},
		}

		local ownedList = {}
		for i = 1, 20 do
			ownedList[#ownedList + 1] = {
				auctionID = 5000 + i,
				itemKey = { itemID = 7506, itemLevel = 0, itemSuffix = 0 },
				quantity = 1,
				status = 0,
				buyoutAmount = 85000,
			}
		end
		for i = 1, 3 do
			ownedList[#ownedList + 1] = {
				auctionID = 5100 + i,
				itemKey = { itemID = 7506, itemLevel = 0, itemSuffix = 0 },
				quantity = 1,
				status = 1,
				buyoutAmount = 85000,
			}
		end
		ownedList[#ownedList + 1] = {
			auctionID = 5021, itemKey = { itemID = 18984, itemLevel = 0, itemSuffix = 0 },
			quantity = 1, status = 0, buyoutAmount = 320000,
		}
		ownedList[#ownedList + 1] = {
			auctionID = 5022, itemKey = { itemID = 18587, itemLevel = 0, itemSuffix = 0 },
			quantity = 1, status = 0, buyoutAmount = 290000,
		}
		ownedList[#ownedList + 1] = {
			auctionID = 5023, itemKey = { itemID = 15996, itemLevel = 0, itemSuffix = 0 },
			quantity = 1, status = 0, buyoutAmount = 210000,
		}

		local mockCAH = {}
		for k, v in pairs(prevCAH or {}) do mockCAH[k] = v end
		mockCAH.GetNumOwnedAuctions = function() return #ownedList end
		mockCAH.GetOwnedAuctionInfo = function(idx) return ownedList[idx] end
		mockCAH.IsThrottledMessageSystemReady = function() return true end
		_G.C_AuctionHouse = mockCAH
		_G.HasNewMail = function() return true end
		_G.AuctionHouseFrame:Show()

		Capture.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")

		local oa = _G.MerchantMasterLedgerDB.ownedAuctions and _G.MerchantMasterLedgerDB.ownedAuctions[curChar]
		check(type(oa) == "table" and oa.active and oa.soldPending,
			"OWNED_AUCTIONS_UPDATED populates DB.ownedAuctions[char] even when HasNewMail()==true")
		check(oa.active[7506] == 20 and oa.active[18984] == 1 and oa.active[18587] == 1 and oa.active[15996] == 1,
			string.format("DB.ownedAuctions.active exact 20,1,1,1 (got %s,%s,%s,%s)",
				tostring(oa.active[7506]), tostring(oa.active[18984]), tostring(oa.active[18587]), tostring(oa.active[15996])))
		check(oa.soldPending[7506] == 3,
			"DB.ownedAuctions.soldPending captures 3x status==1 Remotes (got " .. tostring(oa.soldPending[7506]) .. ")")
		check(#(_G.MerchantMasterLedgerDB.lots[curChar][7506] or {}) == 4,
			"HasNewMail()==true still protects DB.lots from premature pruning")

		local snapOA = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snapOA.byItemID[7506].onAH == 20 and snapOA.byItemID[7506].ahSoldPending == 3
			and snapOA.byItemID[7506].breakdown.ahSoldPending == 3,
			string.format("StockBook Remote #7506 ON AH=20 with status==1 excluded and ahSoldPending=3 (got onAH=%s pending=%s)",
				tostring(snapOA.byItemID[7506].onAH), tostring(snapOA.byItemID[7506].ahSoldPending)))
		check(snapOA.byItemID[18984].onAH == 1 and snapOA.byItemID[18587].onAH == 1 and snapOA.byItemID[15996].onAH == 1,
			"StockBook ON AH exact 1,1,1 for #18984, #18587, #15996")

		-- Verify tooltip surfaces Sold Pending cleanly
		SB._H.showStockTooltip(app.ui.stockBookView, snapOA.byItemID[7506])
		local sawSoldPendingTip = false
		for _, ln in ipairs(_G.GameTooltip._lines or {}) do
			if tostring(ln):find("Sold Pending", 1, true) and tostring(ln):find("3", 1, true) then
				sawSoldPendingTip = true
				break
			end
		end
		check(sawSoldPendingTip, "Stock breakdown tooltip surfaces 'Sold Pending' count for status==1 auctions")
		_G.GameTooltip:Hide()

		-- Also verify completely empty DB.lots (100% external Auctionator posts) shows exact 20,1,1,1
		_G.MerchantMasterLedgerDB.lots = {}
		Inv.version = (Inv.version or 1) + 1
		local snapEmptyLots = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snapEmptyLots.byItemID[7506].onAH == 20 and snapEmptyLots.byItemID[18984].onAH == 1
			and snapEmptyLots.byItemID[18587].onAH == 1 and snapEmptyLots.byItemID[15996].onAH == 1,
			"Empty DB.lots still shows exact ON AH 20,1,1,1 from DB.ownedAuctions")

		-- Canceling 1 Remote via AUCTION_CANCELED decrements ON AH cleanly (20 -> 19)
		Capture.OnEvent(nil, "AUCTION_CANCELED", 5020)
		local snapAfterCancel = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(oa.active[7506] == 19 and oa.byAuctionID[5020] == nil and oa.canceledIDs and oa.canceledIDs[5020] == true,
			"AUCTION_CANCELED decrements DB.ownedAuctions active count and records canceledIDs[5020]")
		check(snapAfterCancel.byItemID[7506].onAH == 19 and snapAfterCancel.byItemID[7506].ahSoldPending == 3
			and snapAfterCancel.byItemID[18984].onAH == 1,
			"StockBook ON AH immediately drops 20 -> 19 after AUCTION_CANCELED (got " .. tostring(snapAfterCancel.byItemID[7506].onAH) .. ")")

		-- Verify live owned-auction fallback in StockBookModel when Inv.GetItemBreakdown omits ahActive (bd.ahActive == nil)
		local prevPrep = Inv.PrepareBreakdownContext
		local prevBD = Inv.GetItemBreakdown
		Inv.PrepareBreakdownContext = function(ek) return { econFilter = ek, mockLive = true } end
		Inv.GetItemBreakdown = function(id)
			if id == 7506 then
				return {
					bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 2,
					byChar = {
						{ char = curChar, ah = 0 },
						{ char = econ .. "-Forever-AltBanker", ah = 2 },
					},
				}
			end
			return { bags = 0, bank = 0, mail = 0, inTransit = 0, ah = 0 }
		end
		M.Invalidate(econ)
		local snapLiveFb = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		Inv.PrepareBreakdownContext = prevPrep
		Inv.GetItemBreakdown = prevBD
		check(snapLiveFb.byItemID[7506].onAH == 22 and snapLiveFb.byItemID[7506].ahSoldPending == 3,
			string.format("readLiveOwnedAuctions fallback adds altAH(2) + liveActive(20) = 22 and isolates soldPending=3 (got %s / %s)",
				tostring(snapLiveFb.byItemID[7506].onAH), tostring(snapLiveFb.byItemID[7506].ahSoldPending)))

		_G.AuctionHouseFrame:Hide()

		-- 8b. STORAGE paths: bags, bank, mail, inTransit (e.econ==nil fallback), boundBags/boundBank,
		-- legacySnapshot backfill when inv.bankAt==nil / inv.mailAt==nil, guildQty isolation,
		-- equal-count BoE swap (flushBagResync boundBags diff), and Forever surname alias merging
		resetState(econ)
		seedPrices(econ, { [7506] = 85000, [2841] = 1200, [4375] = 4500, [814] = 900, [818] = 3500, [774] = 2500 })
		M.AddRecipe(7506, econ, { targetQty = 50 })

		local altBackfill = econ .. "-Forever-LegacyAlchemist"
		_G.MerchantMasterDB.chars[altBackfill] = {
			name = "LegacyAlchemist",
			economy = econ,
			faction = "Horde",
			bags = { ["Gnomish Universal Remote"] = 6 },
			bank = { ["Gnomish Universal Remote"] = 7 },
			mail = { ["Gnomish Universal Remote"] = 3 },
			boundBank = { ["Gnomish Universal Remote"] = 2 },
		}
		-- inv exists with scanned bags (6 total, 1 bound -> 5 readyBags), but bankAt==nil & mailAt==nil (empty bank/mail)
		_G.MerchantMasterLedgerDB.inventory[altBackfill] = {
			econ = econ,
			updatedAt = FIXED_NOW,
			bankAt = nil,
			mailAt = nil,
			bags = { [7506] = 6 },
			bank = {},
			mail = {},
			boundBags = { [7506] = 1 },
			boundBank = {},
		}
		-- inTransit entry with e.econ == nil (must derive economy from charEconomy(e.toChar)!)
		_G.MerchantMasterLedgerDB.inTransitMail = {
			{ toChar = altBackfill, expiresAt = FIXED_NOW + 3600, items = { [7506] = 4 } },
			{ toChar = "Hardcore-Alliance-Forever-OtherEcon", expiresAt = FIXED_NOW + 3600, items = { [7506] = 99 } },
		}
		-- Guild bank stock (must expose guildQty=11 cleanly without polluting inStorage!)
		_G.MerchantMasterLedgerDB.guildInventory = {
			["EngiVault"] = { econ = econ, updatedAt = FIXED_NOW, tabItems = { [7506] = 11 } },
		}
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1
		M.Invalidate(econ)

		local snapStor = M.BuildSnapshot(econ, { now = FIXED_NOW })
		local rs = snapStor.byItemID[7506]
		-- Expected: readyBags=6-1=5, readyBank=7-2=5 (legacy backfill!), mail=3 (legacy backfill!), inTransit=4 (e.econ==nil!),
		-- inStorage=5+5+3+4=17, guildQty=11 (excluded from inStorage/totalStock!)
		check(rs.readyBags == 5 and rs.readyBank == 5 and rs.mailQty == 3 and rs.inTransitQty == 4,
			string.format("STORAGE legacy backfill + e.econ==nil transit + boundBank exact (bags=%s bank=%s mail=%s transit=%s)",
				tostring(rs.readyBags), tostring(rs.readyBank), tostring(rs.mailQty), tostring(rs.inTransitQty)))
		check(rs.inStorage == 17 and rs.totalStock == 17 and rs.guildQty == 11 and rs.breakdown.guild == 11,
			string.format("guildQty=11 exposed cleanly without polluting inStorage=17 (inStorage=%s total=%s guild=%s)",
				tostring(rs.inStorage), tostring(rs.totalStock), tostring(rs.guildQty)))

		SB._H.showStockTooltip(app.ui.stockBookView, rs)
		local sawGuildTip = false
		for _, ln in ipairs(_G.GameTooltip._lines or {}) do
			if tostring(ln):find("Guild Bank:", 1, true) and tostring(ln):find("11", 1, true) then
				sawGuildTip = true
				break
			end
		end
		check(sawGuildTip, "Stock breakdown tooltip displays Guild Bank line cleanly")
		_G.GameTooltip:Hide()

		-- Equal-count BoE swap: flushBagResync detects boundBags diff even when total bag count is unchanged!
		resetState(econ)
		seedPrices(econ, { [7506] = 85000, [2841] = 1200, [4375] = 4500, [814] = 900, [818] = 3500, [774] = 2500 })
		M.AddRecipe(7506, econ, { targetQty = 10 })
		local boeBound = false
		_G.C_Container = {
			GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
			GetContainerNumFreeSlots = function(b) return b == 0 and 15 or 0, 0 end,
			GetContainerItemInfo = function(b, s)
				if b == 0 and s == 1 then
					return {
						itemID = 7506,
						stackCount = 1,
						isBound = boeBound,
						hyperlink = "|cff1eff00|Hitem:7506::::::::60:::::|h[Gnomish Universal Remote]|h|r",
					}
				end
				return nil
			end,
		}
		if _G.C_Item then
			_G.C_Item.IsBound = function() return boeBound end
		end
		app.charKey = curChar
		app.char = { name = "StandalonePlayer", economy = econ, faction = "Horde", realm = "Forever", bags = {}, bank = {}, mail = {}, boundBags = {} }
		_G.MerchantMasterDB.chars[curChar] = app.char
		app.bagsDirty = true
		app.bagCountsDirty = true
		app.cachedBagCounts = nil
		app.cachedBagCountsByID = nil
		app._lastBagCountsByID = nil
		app.cachedBoundBags = nil
		app.cachedBoundBagsByID = nil
		app._lastBoundBagCountsByID = nil

		-- First scan: 1 unbound Remote -> readyBags=1, inStorage=1
		hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "BAG_UPDATE_DELAYED")
		local snapUnbound = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snapUnbound.byItemID[7506].readyBags == 1 and snapUnbound.byItemID[7506].boundBags == 0
			and snapUnbound.byItemID[7506].inStorage == 1,
			"Initial unbound BoE scan yields readyBags=1, boundBags=0, inStorage=1")

		-- Swap to bound (same total count == 1!) and fire ONLY host BAG_UPDATE_DELAYED (exercises flushBagResync boundChanged)
		boeBound = true
		hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "BAG_UPDATE_DELAYED")
		local invAfterSwap = _G.MerchantMasterLedgerDB.inventory[curChar]
		local snapBound = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(invAfterSwap and invAfterSwap.bags[7506] == 1 and invAfterSwap.boundBags and invAfterSwap.boundBags[7506] == 1,
			"Equal-count BoE swap resyncs DB.inventory[char].boundBags via flushBagResync")
		check(snapBound.byItemID[7506].readyBags == 0 and snapBound.byItemID[7506].boundBags == 1
			and snapBound.byItemID[7506].inStorage == 0,
			"Equal-count BoE swap updates Stock Book inStorage 1 -> 0 cleanly")

		-- Forever surname alias merging (DB.ownedAuctions + DB.inventory)
		resetState(econ)
		seedPrices(econ, { [7506] = 85000, [2841] = 1200, [4375] = 4500, [814] = 900, [818] = 3500, [774] = 2500 })
		M.AddRecipe(7506, econ, { targetQty = 20 })
		local oldAlias = econ .. "-Forever-Tinker"
		local newForever = econ .. "-Forever-Tinker Spark"
		_G.MerchantMasterDB.chars[oldAlias] = { name = "Tinker", economy = econ, faction = "Horde", bags = {}, bank = {}, mail = {} }
		_G.MerchantMasterDB.chars[newForever] = { name = "Tinker Spark", economy = econ, faction = "Horde", bags = {}, bank = {}, mail = {} }
		_G.MerchantMasterLedgerDB.inventory[oldAlias] = {
			econ = econ, updatedAt = FIXED_NOW - 100, bankAt = FIXED_NOW - 100, mailAt = FIXED_NOW - 100,
			bags = { [7506] = 1 }, bank = { [7506] = 3 }, mail = { [7506] = 2 },
		}
		_G.MerchantMasterLedgerDB.inventory[newForever] = {
			econ = econ, updatedAt = FIXED_NOW, bankAt = nil, mailAt = nil,
			bags = { [7506] = 2 }, bank = {}, mail = {},
		}
		_G.MerchantMasterLedgerDB.ownedAuctions[oldAlias] = {
			updatedAt = FIXED_NOW - 50, econ = econ,
			active = { [7506] = 5 }, soldPending = { [7506] = 1 },
			byAuctionID = { [7701] = { itemID = 7506, qty = 5, status = 0 } },
		}
		local okM, mergeRes = Store.MergeCharKey(oldAlias, newForever, _G.MerchantMasterDB.chars)
		check(okM == true and mergeRes and mergeRes.oldKey == oldAlias and mergeRes.newKey == newForever,
			"Store.MergeCharKey merges Forever single-word alias into two-word char")
		check(_G.MerchantMasterLedgerDB.ownedAuctions[oldAlias] == nil
			and _G.MerchantMasterLedgerDB.ownedAuctions[newForever] ~= nil
			and _G.MerchantMasterLedgerDB.ownedAuctions[newForever].active[7506] == 5,
			"Forever alias merge moves DB.ownedAuctions cleanly and deletes old alias key")
		check(_G.MerchantMasterLedgerDB.inventory[oldAlias] == nil
			and _G.MerchantMasterLedgerDB.inventory[newForever].bags[7506] == 2
			and _G.MerchantMasterLedgerDB.inventory[newForever].bank[7506] == 3
			and _G.MerchantMasterLedgerDB.inventory[newForever].mail[7506] == 2,
			"Forever alias merge retains destination bags and backfills bank/mail from alias without double-count")
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1
		local snapAlias = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snapAlias.byItemID[7506].onAH == 5 and snapAlias.byItemID[7506].ahSoldPending == 1
			and snapAlias.byItemID[7506].inStorage == 7,
			string.format("Merged Forever char reports exact onAH=5, pending=1, inStorage=7 (got %s / %s / %s)",
				tostring(snapAlias.byItemID[7506].onAH), tostring(snapAlias.byItemID[7506].ahSoldPending),
				tostring(snapAlias.byItemID[7506].inStorage)))

		-- 8c. Safe QueryOwnedAuctions prime on AUCTION_HOUSE_SHOW (single query per session,
		-- guards against throttle/buying/OWNED_AUCTIONS_UPDATED, never breaks AHCancelTab.SelectTab)
		local deferredTimers = {}
		local function drainDeferred()
			local n = #deferredTimers
			for i = 1, n do
				local cb = deferredTimers[i]
				deferredTimers[i] = nil
				if type(cb) == "function" then cb() end
			end
			deferredTimers = {}
		end
		_G.C_Timer = {
			After = function(delay, fn)
				if type(fn) ~= "function" then return end
				if (tonumber(delay) or 0) > 0 then
					deferredTimers[#deferredTimers + 1] = fn
				else
					fn()
				end
			end,
			NewTimer = function(_, _) return { Cancel = function() end } end,
		}

		local primeQueryCalls = 0
		local throttleReady = true
		local primeCAH = {}
		for k, v in pairs(prevCAH or {}) do primeCAH[k] = v end
		primeCAH.IsThrottledMessageSystemReady = function() return throttleReady end
		primeCAH.QueryOwnedAuctions = function() primeQueryCalls = primeQueryCalls + 1 end
		primeCAH.GetNumOwnedAuctions = function() return 0 end
		primeCAH.GetOwnedAuctionInfo = function() return nil end
		_G.C_AuctionHouse = primeCAH
		app._ahBuyingMode = false
		if ns.AHCancelEngine and ns.AHCancelEngine.OnAuctionHouseClosed then
			ns.AHCancelEngine.OnAuctionHouseClosed()
		end
		Capture.ResetOwnedAuctionsSession()

		_G.AuctionHouseFrame:Show()
		Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
		check(primeQueryCalls == 0 and #deferredTimers == 1,
			"AUCTION_HOUSE_SHOW defers QueryOwnedAuctions prime via 0.25s timer")
		-- Second AUCTION_HOUSE_SHOW before timer fires must NOT schedule a duplicate prime
		Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
		check(#deferredTimers == 1, "Duplicate AUCTION_HOUSE_SHOW in same session does not schedule second timer")
		drainDeferred()
		check(primeQueryCalls == 1, "Deferred prime fires QueryOwnedAuctions exactly once (got " .. tostring(primeQueryCalls) .. ")")
		-- Third AUCTION_HOUSE_SHOW after query already ran in this session must NOT re-query
		Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
		drainDeferred()
		check(primeQueryCalls == 1, "Prime never double-queries within the same AH session")

		-- AUCTION_HOUSE_CLOSED resets session; an unqueried empty (n==0) OWNED_AUCTIONS_UPDATED must NOT block the 0.25s prime,
		-- whereas a real non-empty OWNED_AUCTIONS_UPDATED skips the duplicate QueryOwnedAuctions prime.
		Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
		Capture.OnEvent(nil, "OWNED_AUCTIONS_UPDATED") -- n==0 unqueried -> rejected (allowEmpty==false)
		drainDeferred()
		check(primeQueryCalls == 2, "Rejected unqueried n==0 OWNED_AUCTIONS_UPDATED does not block 0.25s prime (got " .. tostring(primeQueryCalls) .. ")")

		Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		local oneOwnedRow = { auctionID = 98765, itemKey = { itemID = 7506 }, itemID = 7506, quantity = 1, status = 0, buyoutAmount = 10000 }
		primeCAH.GetNumOwnedAuctions = function() return 1 end
		primeCAH.GetOwnedAuctionInfo = function(idx) return idx == 1 and oneOwnedRow or nil end
		Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
		Capture.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
		drainDeferred()
		primeCAH.GetNumOwnedAuctions = function() return 0 end
		primeCAH.GetOwnedAuctionInfo = function() return nil end
		check(primeQueryCalls == 2, "Prime skips QueryOwnedAuctions if valid non-empty OWNED_AUCTIONS_UPDATED already arrived")

		-- Guards: throttle not ready OR buying mode blocks prime
		Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		throttleReady = false
		Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
		drainDeferred()
		check(primeQueryCalls == 2, "Prime skips QueryOwnedAuctions when throttled message system is not ready")
		throttleReady = true

		Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		app._ahBuyingMode = true
		Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
		drainDeferred()
		check(primeQueryCalls == 2, "Prime skips QueryOwnedAuctions while app._ahBuyingMode is active")
		app._ahBuyingMode = false

		-- Guard: AHCancelEngine already loaded/pending skips duplicate Capture prime
		if ns.AHCancelEngine and type(ns.AHCancelEngine.GetState) == "function" then
			local prevGetCancelState = ns.AHCancelEngine.GetState
			ns.AHCancelEngine.GetState = function() return { ownedLoaded = true } end
			Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
			Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
			drainDeferred()
			ns.AHCancelEngine.GetState = prevGetCancelState
			check(primeQueryCalls == 2, "Prime skips QueryOwnedAuctions when AHCancelEngine already has ownedLoaded==true")
		end

		-- AHCancelTab.SelectTab still refreshes owned auctions cleanly after Capture priming
		if ns.AHCancelTab and type(ns.AHCancelTab.SelectTab) == "function" then
			Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
			Capture.OnEvent(nil, "AUCTION_HOUSE_SHOW")
			drainDeferred()
			check(primeQueryCalls == 3, "Fresh AH session primes QueryOwnedAuctions once (total=3)")
			local callsBeforeCancelTab = primeQueryCalls
			local okSel, selRes = pcall(ns.AHCancelTab.SelectTab)
			check(okSel and selRes == true, "AHCancelTab.SelectTab succeeds cleanly after Capture prime: " .. tostring(selRes))
			check(primeQueryCalls == callsBeforeCancelTab + 1,
				"AHCancelTab.SelectTab still triggers AHCancelEngine.RefreshOwned QueryOwnedAuctions cleanly")
			if ns.AHCancelTab.HideTab then ns.AHCancelTab.HideTab() end
			if ns.AHCancelTab.OnAuctionHouseClosed then ns.AHCancelTab.OnAuctionHouseClosed() end
			if ns.AHCancelEngine and ns.AHCancelEngine.OnAuctionHouseClosed then
				ns.AHCancelEngine.OnAuctionHouseClosed()
			end
		end

		Capture.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
		_G.AuctionHouseFrame:Hide()
	end)

	_G.AuctionHouseFrame = prevAHFrame
	_G.C_AuctionHouse = prevCAH
	_G.HasNewMail = prevHasNewMail
	_G.C_Container = prevCContainer
	if _G.C_Item then _G.C_Item.IsBound = prevCItemIsBound end
	_G.C_Timer = prevCTimer
	app.char = prevAppChar
	app.charKey = prevAppCharKey
	app._ahBuyingMode = prevBuyingMode
	Capture.loggedIn = prevLoggedIn
	Capture._testReady = prevTestReady
	Capture.visitedMailboxThisSession = prevVisitedMail
	if _G.AuctionHouseFrame and _G.AuctionHouseFrame.Hide then _G.AuctionHouseFrame:Hide() end
	resetState(econ)
	check(ok8, "Section 8 Live ON AH / STORAGE / Prime checks failed: " .. tostring(err8))
end

---------------------------------------------------------------------------------------------------
-- 9. Round 1 Watchlist-Style Quick Refresh (M.CollectQuickRefreshItems + quickRefreshBtn)
---------------------------------------------------------------------------------------------------
do
	local econ = ACTIVE_ECON
	resetState(econ)

	local prevMS = ns.MarketScan
	local prevStart = prevMS and prevMS.StartScopedQuickRefresh
	local prevCancel = prevMS and prevMS.CancelQuickRefresh
	local prevGetState = prevMS and prevMS.GetQuickRefreshState
	local prevIsAHOpen = prevMS and prevMS.IsAHOpen
	local prevCAH = _G.C_AuctionHouse
	local prevIsSellable = ns.IsItemSellable

	local ok9, err9 = pcall(function()
		-- 9a. M.CollectQuickRefreshItems: empty book, outputs, tradeable scrolls, direct reagents,
		-- recursive sub-craft reagents up to depth 4, skips vendor/BoP/unsellable, deduplicates & caches
		local emptyIDs = M.CollectQuickRefreshItems(econ)
		check(type(emptyIDs) == "table" and #emptyIDs == 0, "CollectQuickRefreshItems returns empty list on empty book")

		M.AddRecipe(15996, econ, { targetQty = 2 }) -- Lifelike Mechanical Toad (acq='ah', recipeItemID=16044, reagents 12803,15994,10558,8170)
		M.AddRecipe(18587, econ, { targetQty = 2 }) -- Goblin Jumper Cables XL (acq='ah', recipeItemID=18653, shares 15994!)
		M.AddRecipe(7506,  econ, { targetQty = 4 }) -- Gnomish Universal Remote (acq='vendor', rbuy=1200 -> scroll 7560 excluded!)
		M.AddRecipe(13423, econ, { targetQty = 4 }) -- Stonescale Oil (reagent 3372 Leaded Vial is vendor -> excluded!)

		local ids1 = M.CollectQuickRefreshItems(econ)
		local ids2 = M.CollectQuickRefreshItems(econ)
		check(ids1 == ids2, "CollectQuickRefreshItems caches result table cleanly when unchanged")

		local hasID, dupCount = {}, 0
		for i = 1, #ids1 do
			local id = ids1[i]
			check(type(id) == "number" and id > 0 and math.floor(id) == id, "CollectQuickRefreshItems yields positive integer itemIDs")
			if hasID[id] then dupCount = dupCount + 1 end
			hasID[id] = true
		end
		check(dupCount == 0, "CollectQuickRefreshItems deduplicates shared reagents cleanly (dups=" .. tostring(dupCount) .. ")")
		check(hasID[15996] and hasID[18587] and hasID[7506] and hasID[13423],
			"CollectQuickRefreshItems includes all Stock Book output items")
		check(hasID[16044] and hasID[18653],
			"CollectQuickRefreshItems includes tradeable AH recipe scrolls (#16044, #18653)")
		check(not hasID[7560],
			"CollectQuickRefreshItems excludes vendor-bought schematic (#7560)")
		check(hasID[12803] and hasID[15994] and hasID[10558] and hasID[12359] and hasID[10620] and hasID[3577] and hasID[2776],
			"CollectQuickRefreshItems includes direct reagents and recursive sub-craft reagents (Thorium Widget -> Bar -> Ore, Gold Power Core -> Bar -> Ore)")
		check(not hasID[3372],
			"CollectQuickRefreshItems skips vendor reagents (#3372 Leaded Vial)")

		-- Explicit depth-4 recursion boundary + BoP/unsellable exclusion using clean temporary synthetic chain
		local synOut0, synR1, synR2, synR3, synR4, synR5 = 990100, 990101, 990102, 990103, 990104, 990105
		local synBop, synUnsell, synVend = 990106, 990107, 990108
		local synRecs = {
			{ spellID = 991100, outputItemID = synOut0, prof = "engineering", name = "Syn Depth 0",
			  reagents = { { synR1, 1 }, { synBop, 1 }, { synUnsell, 1 }, { synVend, 1 } } },
			{ spellID = 991101, outputItemID = synR1, prof = "engineering", name = "Syn Depth 1", reagents = { { synR2, 1 } } },
			{ spellID = 991102, outputItemID = synR2, prof = "engineering", name = "Syn Depth 2", reagents = { { synR3, 1 } } },
			{ spellID = 991103, outputItemID = synR3, prof = "engineering", name = "Syn Depth 3", reagents = { { synR4, 1 } } },
			{ spellID = 991104, outputItemID = synR4, prof = "engineering", name = "Syn Depth 4", reagents = { { synR5, 1 } } },
			{ spellID = 991105, outputItemID = synR5, prof = "engineering", name = "Syn Depth 5", reagents = { { 990109, 1 } } },
		}
		ns.VENDOR_REAGENTS = ns.VENDOR_REAGENTS or {}
		ns.ITEM_BOP = ns.ITEM_BOP or {}
		ns.RECIPES_BY_OUTPUT = ns.RECIPES_BY_OUTPUT or {}
		ns.RECIPES_BY_SPELL = ns.RECIPES_BY_SPELL or {}
		ns.VENDOR_REAGENTS[synVend] = 500
		ns.ITEM_BOP[synBop] = true
		ns.IsItemSellable = function(id)
			if id == synUnsell then return false end
			if prevIsSellable then return prevIsSellable(id) end
			return true
		end
		for _, r in ipairs(synRecs) do
			ns.RECIPES_BY_OUTPUT[r.outputItemID] = { r }
			ns.RECIPES_BY_SPELL[r.spellID] = r
		end

		local synOk, synErr = pcall(function()
			M.AddRecipe(synRecs[1], econ, { targetQty = 1 })
			local synIDs = M.CollectQuickRefreshItems(econ)
			local synSet = {}
			for _, id in ipairs(synIDs) do synSet[id] = true end
			check(synSet[synOut0] and synSet[synR1] and synSet[synR2] and synSet[synR3] and synSet[synR4] and synSet[synR5],
				"CollectQuickRefreshItems walks recursive sub-crafts up to depth 4 (collecting depth 4's reagents)")
			check(not synSet[990109],
				"CollectQuickRefreshItems stops recursion cleanly at depth 4 (depth 5 reagent #990109 excluded)")
			check(not synSet[synVend] and not synSet[synBop] and not synSet[synUnsell],
				"CollectQuickRefreshItems excludes vendor, BoP, and unsellable reagents")
			M.RemoveItem(synOut0, econ)
		end)
		for _, r in ipairs(synRecs) do
			ns.RECIPES_BY_OUTPUT[r.outputItemID] = nil
			ns.RECIPES_BY_SPELL[r.spellID] = nil
		end
		ns.VENDOR_REAGENTS[synVend] = nil
		ns.ITEM_BOP[synBop] = nil
		ns.IsItemSellable = prevIsSellable
		M.Invalidate(econ)
		check(synOk, "Synthetic depth-4 Quick Refresh check failed: " .. tostring(synErr))

		-- 9b. quickRefreshBtn states (ah_closed, empty, ready, scanning), click start/cancel, onComplete refresh
		if not app.panel:IsShown() then app.togglePanel("stock_book") else app.setTab("stock_book") end
		local view = app.ui.stockBookView
		local qrBtn = view.controlCard and view.controlCard.quickRefreshBtn
		check(qrBtn ~= nil and qrBtn == view.quickRefreshBtn, "view.controlCard.quickRefreshBtn exists and aliases view.quickRefreshBtn")
		check(qrBtn:GetWidth() == 24 and qrBtn:GetHeight() == 24, "quickRefreshBtn is 24x24")

		local mockAHOpen = false
		local mockActiveState = nil
		local startCalls, cancelCalls, lastStartIDs, lastStartOpts, lastCancelScope = 0, 0, nil, nil, nil
		local ownedQueryOnComplete = 0

		local mockCAH = {}
		for k, v in pairs(prevCAH or {}) do mockCAH[k] = v end
		mockCAH.IsThrottledMessageSystemReady = function() return true end
		mockCAH.QueryOwnedAuctions = function() ownedQueryOnComplete = ownedQueryOnComplete + 1 end
		_G.C_AuctionHouse = mockCAH

		ns.MarketScan.IsAHOpen = function() return mockAHOpen, true end
		ns.MarketScan.GetQuickRefreshState = function(scopeKey)
			if scopeKey == "stock_book" then return mockActiveState end
			return nil
		end
		ns.MarketScan.StartScopedQuickRefresh = function(ids, opts)
			startCalls = startCalls + 1
			lastStartIDs = ids
			lastStartOpts = opts
			mockActiveState = { active = true, scopeKey = opts and opts.scopeKey or "stock_book", done = 2, total = #ids }
			if opts and type(opts.onProgress) == "function" then opts.onProgress(mockActiveState) end
			return true
		end
		ns.MarketScan.CancelQuickRefresh = function(scopeKey)
			cancelCalls = cancelCalls + 1
			lastCancelScope = scopeKey
			mockActiveState = nil
			return true
		end

		-- State 1: ah_closed
		mockAHOpen = false
		_G.AuctionHouseFrame:Hide()
		SB.Refresh({ econInfo = { effectiveKey = econ }, search = "" })
		check(qrBtn._qrState == "ah_closed" and approxEq(qrBtn:GetAlpha(), 0.55, 0.01),
			"quickRefreshBtn enters ah_closed state (alpha=0.55) when AH is closed")
		qrBtn:Click("LeftButton")
		check(startCalls == 0 and type(qrBtn._qrLastNotice) == "string" and qrBtn._qrLastNotice:find("Open the Auction House", 1, true) ~= nil,
			"Clicking quickRefreshBtn when ah_closed does not scan and emits notice")

		-- State 2: empty (AH open + 0 Stock Book items)
		resetState(econ)
		mockAHOpen = true
		_G.AuctionHouseFrame:Show()
		SB.Refresh({ econInfo = { effectiveKey = econ }, search = "" })
		check(qrBtn._qrState == "empty" and approxEq(qrBtn:GetAlpha(), 0.55, 0.01),
			"quickRefreshBtn enters empty state when AH is open and Stock Book has 0 items")
		qrBtn:Click("LeftButton")
		check(startCalls == 0 and type(qrBtn._qrLastNotice) == "string" and qrBtn._qrLastNotice:find("Add craftable recipes", 1, true) ~= nil,
			"Clicking quickRefreshBtn when empty does not scan and emits notice")

		-- State 3: ready (AH open + items > 0)
		seedPrices(econ, { [10561] = 29500, [3860] = 4500 })
		M.AddRecipe(10561, econ, { targetQty = 10 })
		SB.Refresh({ econInfo = { effectiveKey = econ }, search = "" })
		local expectedIDs = M.CollectQuickRefreshItems(econ)
		check(qrBtn._qrState == "ready" and approxEq(qrBtn:GetAlpha(), 1.0, 0.01) and qrBtn._qrItemCount == #expectedIDs,
			string.format("quickRefreshBtn enters ready state with count=%d (got state=%s count=%s)",
				#expectedIDs, tostring(qrBtn._qrState), tostring(qrBtn._qrItemCount)))

		-- State 4: click when ready -> StartScopedQuickRefresh(ids, { scopeKey = "stock_book", ... }) -> scanning
		qrBtn:Click("LeftButton")
		check(startCalls == 1 and lastStartOpts ~= nil and lastStartOpts.scopeKey == "stock_book"
			and type(lastStartIDs) == "table" and #lastStartIDs == #expectedIDs,
			"Clicking ready quickRefreshBtn calls StartScopedQuickRefresh with scopeKey='stock_book' and collected IDs")
		check(qrBtn._qrState == "scanning", "quickRefreshBtn enters scanning state while active")

		qrBtn:GetScript("OnEnter")(qrBtn)
		local sawScanTip = false
		for _, ln in ipairs(_G.GameTooltip._lines or {}) do
			if tostring(ln):find("Scanning 2/" .. tostring(#expectedIDs) .. "... (click to cancel)", 1, true) then
				sawScanTip = true
				break
			end
		end
		check(sawScanTip, "Scanning quickRefreshBtn tooltip displays 'Scanning 2/N... (click to cancel)'")
		qrBtn:GetScript("OnLeave")(qrBtn)

		-- Clicking while active calls CancelQuickRefresh("stock_book")
		qrBtn:Click("LeftButton")
		check(cancelCalls == 1 and lastCancelScope == "stock_book" and startCalls == 1 and qrBtn._qrState == "ready",
			"Clicking active quickRefreshBtn cancels 'stock_book' scope and returns to ready")

		-- Start again and trigger onComplete: verifies QueryOwnedAuctions + SB.Invalidate() + SB.Refresh()
		qrBtn:Click("LeftButton")
		check(startCalls == 2 and type(lastStartOpts.onComplete) == "function",
			"Restarted quickRefreshBtn exposes onComplete callback")
		mockActiveState = nil
		seedPrices(econ, { [10561] = 41000, [3860] = 4500 })
		local prevSnap = view._snapshot
		lastStartOpts.onComplete()
		check(ownedQueryOnComplete == 1, "quickRefreshBtn onComplete safely primes QueryOwnedAuctions when AH open & ready")
		check(view._snapshot ~= prevSnap and approxEq(view._snapshot.byItemID[10561].sellPriceG, 4.10, 0.001),
			"quickRefreshBtn onComplete invalidates & refreshes Stock Book with updated AH price")
		check(qrBtn._qrState == "ready", "quickRefreshBtn returns to ready state after onComplete")

		-- Host AUCTION_HOUSE_CLOSED syncs quickRefreshBtn back to ah_closed
		mockAHOpen = false
		_G.AuctionHouseFrame:Hide()
		hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "AUCTION_HOUSE_CLOSED")
		check(qrBtn._qrState == "ah_closed", "Host AUCTION_HOUSE_CLOSED syncs quickRefreshBtn to ah_closed")
	end)

	if prevMS then
		prevMS.StartScopedQuickRefresh = prevStart
		prevMS.CancelQuickRefresh = prevCancel
		prevMS.GetQuickRefreshState = prevGetState
		prevMS.IsAHOpen = prevIsAHOpen
	end
	_G.C_AuctionHouse = prevCAH
	ns.IsItemSellable = prevIsSellable
	if _G.AuctionHouseFrame and _G.AuctionHouseFrame.Hide then _G.AuctionHouseFrame:Hide() end
	SB.CloseModals()
	if app.panel and app.panel.Hide then app.panel:Hide() end
	resetState(econ)
	check(ok9, "Section 9 Quick Refresh checks failed: " .. tostring(err9))
end

---------------------------------------------------------------------------------------------------
-- 10. Round 1 Functional, UI & Logic Fixes (Known Check, Quick Look, Shift-Link, Cell Clicks,
--     Long-CD / onCooldown, QUEUED Click, forceOnce, Suggested Guards, Cache, Filter, Layout)
---------------------------------------------------------------------------------------------------
do
	local econ = ACTIVE_ECON
	resetState(econ)

	local prevIsKnown = ns.IsRecipeKnown
	local prevGetCD = ns.GetRecipeCooldownInfo
	local prevCompute = AModel.Compute
	local prevVel = ns.Pricing and ns.Pricing.GetItemSnapshotVelocity
	local prevShift = _G.IsShiftKeyDown
	local prevChatLink = _G.ChatEdit_InsertLink
	local prevOpenDropDown = Theme.OpenDropDown

	local ok10, err10 = pcall(function()
		-- 10a. H.isRecipeKnown strictly requires learned recipe when ns.IsRecipeKnown exists
		seedPrices(econ, {
			[10561] = 29500, [3860] = 4500, -- Mithril Casing (engineering, trainer, skill 215)
			[15996] = 210000, [12803] = 24000, [15994] = 9500, [10558] = 15000, [8170] = 4200, -- World/AH drop
		})
		M.AddRecipe(10561, econ, { targetQty = 6 })
		M.AddRecipe(15996, econ, { targetQty = 2 })
		local engProfMap = { engineering = 300 }

		ns.IsRecipeKnown = function() return false end
		M.Invalidate(econ)
		local snapUnlearned = M.BuildSnapshot(econ, { now = FIXED_NOW, profMap = engProfMap, force = true })
		check(snapUnlearned.byItemID[10561].isKnown == false,
			"H.isRecipeKnown does NOT pass unlearned trainer recipe on skill alone when ns.IsRecipeKnown exists")
		local srUnlearned = M.SearchCraftables("mithril casing", { econKey = econ, knownOnly = true, profMap = engProfMap, includePricing = false })
		local sawInKnownOnly = false
		for _, c in ipairs(srUnlearned) do
			if c.itemID == 10561 then sawInKnownOnly = true end
		end
		check(not sawInKnownOnly, "SearchCraftables(knownOnly=true) excludes unlearned trainer recipe when ns.IsRecipeKnown returns false")

		ns.IsRecipeKnown = function(rec) return rec and rec.outputItemID == 10561 end
		M.Invalidate(econ)
		local snapLearned = M.BuildSnapshot(econ, { now = FIXED_NOW, profMap = engProfMap, force = true })
		check(snapLearned.byItemID[10561].isKnown == true and snapLearned.byItemID[15996].isKnown == false,
			"H.isRecipeKnown trusts ns.IsRecipeKnown==true for learned recipe and false for unlearned")

		ns.IsRecipeKnown = nil
		M.Invalidate(econ)
		local snapNoAPI = M.BuildSnapshot(econ, { now = FIXED_NOW, profMap = engProfMap, force = true })
		check(snapNoAPI.byItemID[10561].isKnown == true and snapNoAPI.byItemID[15996].isKnown == false,
			"When ns.IsRecipeKnown is nil, trainer recipe with sufficient skill falls back to known while non-trainer stays unlearned")
		ns.IsRecipeKnown = prevIsKnown

		-- 10b. Long-CD cap, onCooldown guard, forceOnce clear, NO_PRICE & 0-sold+expired30d Suggested guards, M._cache
		resetState(econ)
		seedPrices(econ, {
			[10561] = 29500,  [3860]  = 4500, -- Mithril Casing (RESTOCK)
			[13423] = 16500,  [13422] = 9500, [3372] = 400, -- Stonescale Oil (numMade=2, 0-sold+expired30d test)
			[3829]  = 21000,  [3358]  = 2500, [3819] = 3500, -- Frost Oil (LOW GAP / forceOnce test)
			[13446] = 20000,  [13465] = 16000, [13464] = 8500, [8925] = 500, -- Major Healing (SKIP_LOSS)
			[16006] = false,  [12360] = 380000, [14227] = 12000, -- Delicate Arcanite Converter (NO_PRICE)
			[7082]  = 500000, [7080]  = 200000, -- Transmute: Water to Air (cd=82800)
		})
		M.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 5, defaultBatch = 1 }, econ)
		M.AddRecipe(10561, econ, { targetQty = 10 })
		M.AddRecipe(13423, econ, { targetQty = 10 })
		M.AddRecipe(3829,  econ, { targetQty = 20 })
		M.AddRecipe(13446, econ, { spellID = 17556, targetQty = 10 })
		M.AddRecipe(16006, econ, { targetQty = 6 })
		M.AddRecipe(7082,  econ, { targetQty = 5 })

		_G.MerchantMasterLedgerDB.inventory[econ .. "-Forever-LogicHero"] = {
			econ = econ, updatedAt = FIXED_NOW, bags = { [3829] = 18 },
		}
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1

		local computeCalls = 0
		AModel.Compute = function()
			computeCalls = computeCalls + 1
			return {
				rows = {},
				byItemID = {
					-- NO_PRICE item (#16006) has strong 7d sales -> MUST NOT nudge UP +20%!
					[16006] = { itemID = 16006, ahSold = 84, ahSoldLast7 = 42, ahSoldPrev7 = 42, expired = 0, expSinceSale = 0 },
					-- 0-sold item (#13423) has expired30d=4 -> MUST trim down, NOT fall back to Realm Velocity!
					[13423] = { itemID = 13423, ahSold = 0, ahSoldLast7 = 0, ahSoldPrev7 = 0, expired = 4, expSinceSale = 4 },
				},
			}
		end
		if ns.Pricing then
			ns.Pricing.GetItemSnapshotVelocity = function(id)
				if id == 13423 then return { estDailySold = 240, obsHours = 24 } end
				return nil
			end
		end

		-- Long-CD ready first (not onCooldown)
		local mockOnCD = false
		ns.GetRecipeCooldownInfo = function(rec)
			if rec and rec.outputItemID == 7082 then
				return {
					nominalSeconds = 82800,
					sharedGroup = "transmute",
					windowLabel = "CD",
					onCooldown = mockOnCD,
					remainingSeconds = mockOnCD and 5400 or 0,
					remainingLabel = mockOnCD and "1h 30m" or nil,
				}
			end
			if prevGetCD then return prevGetCD(rec) end
			return nil
		end

		M.Invalidate(econ)
		local snap1 = M.BuildSnapshot(econ, { now = FIXED_NOW })
		local snap2 = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snap1 == snap2 and computeCalls == 1,
			string.format("M._cache reuses warm snapshot on unchanged state (sameRef=%s computeCalls=%d)",
				tostring(snap1 == snap2), computeCalls))
		local snapForceRebuild = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		check(snapForceRebuild ~= snap1 and computeCalls == 2,
			"M.BuildSnapshot with force=true bypasses warm M._cache cleanly")
		M.SetTargetQty(10561, 11, econ)
		local snapMutated = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snapMutated ~= snapForceRebuild and snapMutated.byItemID[10561].targetQty == 11,
			"M.SetTargetQty invalidates M._cache cleanly")
		M.SetTargetQty(10561, 10, econ)
		snap1 = M.BuildSnapshot(econ, { now = FIXED_NOW })

		-- Verify NO_PRICE never nudges UP +20%
		local rNoP = snap1.byItemID[16006]
		check(rNoP.profitPerUnitG == nil and rNoP.status == "NO_PRICE"
			and rNoP.sugDir == "steady" and approxEq(rNoP.sugFactor, 1.0),
			string.format("NO_PRICE item never nudges UP +20%% (dir=%s factor=%s)",
				tostring(rNoP.sugDir), tostring(rNoP.sugFactor)))

		-- Verify 0-sold with expired30d > 0 trims down instead of inflating via Realm Velocity
		local rZeroExp = snap1.byItemID[13423]
		check(rZeroExp.sugDir == "down" and approxEq(rZeroExp.sugFactor, 0.50) and rZeroExp.suggestedTarget < 10,
			string.format("0-sold with expired30d=4 trims down instead of using Realm Velocity (dir=%s f=%s sug=%s)",
				tostring(rZeroExp.sugDir), tostring(rZeroExp.sugFactor), tostring(rZeroExp.suggestedTarget)))

		-- Verify Long-CD caps toMake/queueQty to 1 craft (recipeYield=1) and normalizes windowLabel without "CD"
		local rCDReady = snap1.byItemID[7082]
		check(rCDReady.isLongCD == true and rCDReady.onCooldown == false
			and rCDReady.toMake == 1 and rCDReady.craftsNeeded == 1 and rCDReady.queueQty == 1
			and rCDReady.cdWindowLabel == "23h",
			string.format("Long-CD ready row caps toMake/queueQty=1 and normalizes windowLabel (make=%s q=%s lbl=%s)",
				tostring(rCDReady.toMake), tostring(rCDReady.queueQty), tostring(rCDReady.cdWindowLabel)))

		-- Verify Long-CD onCooldown excludes from summary.restockCount and skips in QueueRestocks
		mockOnCD = true
		M.Invalidate(econ)
		local snapOnCD = M.BuildSnapshot(econ, { now = FIXED_NOW })
		local rOnCD = snapOnCD.byItemID[7082]
		check(rOnCD.onCooldown == true and rOnCD.cdRemainingSeconds == 5400 and rOnCD.cdRemainingLabel == "1h 30m",
			"Long-CD onCooldown surfaces remainingSeconds and remainingLabel")
		check(snapOnCD.summary.restockCount == 2,
			"onCooldown row is excluded from snap.summary.restockCount (expected 2 for #10561+#13423, got " .. tostring(snapOnCD.summary.restockCount) .. ")")
		local qCD = M.QueueRestocks(econ, { itemID = 7082, skipSync = true })
		check(qCD.queued == 0 and qCD.skippedCooldown == 1,
			"Single-item QueueRestocks skips onCooldown recipe cleanly")

		-- Verify forceOnce clears after single-item QueueRestocks AND at rawShortfall == 0
		M.SetItemConfig(3829, { forceOnce = true }, econ)
		check(M.GetStore(econ).items[3829].forceOnce == true, "forceOnce set on BELOW_MIN #3829")
		local qForce = M.QueueRestocks(econ, { itemID = 3829, skipSync = true })
		check(qForce.queued == 1 and M.GetStore(econ).items[3829].forceOnce == false,
			"Single-item QueueRestocks clears forceOnce after queueing")

		-- Set forceOnce again, then fulfill stock to target (rawShortfall == 0) -> BuildSnapshot clears it
		M.SetItemConfig(3829, { forceOnce = true }, econ)
		_G.MerchantMasterLedgerDB.inventory[econ .. "-Forever-LogicHero"].bags[3829] = 20
		Inv.version = (Inv.version or 1) + 1
		local snapCleared = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snapCleared.byItemID[3829].rawShortfall == 0 and snapCleared.byItemID[3829].forceOnce == false
			and M.GetStore(econ).items[3829].forceOnce == false,
			"BuildSnapshot clears forceOnce cleanly when rawShortfall == 0")

		-- Restore #3829 to LOW GAP (bags=18) & clear craft queue before UI checks
		_G.MerchantMasterLedgerDB.inventory[econ .. "-Forever-LogicHero"].bags[3829] = 18
		_G.MerchantMasterDB.craftOrderQueue = {}
		Inv.version = (Inv.version or 1) + 1
		M.Invalidate(econ)

		-- 10c. UI Checks: Quick Look payload, Shift+LeftClick item link, cell click forwarding,
		-- QUEUED pill opens Shopping List without looping, All | Needs Restock filter + M.MatchesSearch,
		-- Restock All (N) unqueued count, and responsive layout 560..660px with zero overlap/overflow
		if not app.panel:IsShown() then app.togglePanel("stock_book") else app.setTab("stock_book") end
		local view = app.ui.stockBookView
		local cc = view.controlCard
		local tc = view.tableCard

		local qlCalls, lastQLKind, lastQLPayload = 0, nil, nil
		local shopOpenCalls = 0
		local uiCtx = {
			econInfo = { effectiveKey = econ },
			search = "",
			openQuickLook = function(kind, payload)
				qlCalls = qlCalls + 1
				lastQLKind = kind
				lastQLPayload = payload
				return true
			end,
			openShoppingWindow = function()
				shopOpenCalls = shopOpenCalls + 1
				return true
			end,
		}
		SB.Layout(960, 620)
		SB.Refresh(uiCtx)

		local function findRow(itemID)
			for i = 1, #tc.rows do
				local r = tc.rows[i]
				if r:IsShown() and r._row and r._row.itemID == itemID then return r end
			end
			return nil
		end

		-- Verify onCooldown row UI pill ("ON CD") & no "CD CD" text in metaFs
		local rCDUI = findRow(7082)
		check(rCDUI ~= nil and rCDUI.statusBtn.fs:GetText() == "ON CD",
			"onCooldown row renders 'ON CD' pill (got '" .. tostring(rCDUI and rCDUI.statusBtn.fs:GetText()) .. "')")
		check(not (rCDUI.metaFs:GetText() or ""):find("CD CD", 1, true)
			and (rCDUI.metaFs:GetText() or ""):find("On CD (1h 30m)", 1, true) ~= nil,
			"onCooldown row metaFs renders 'On CD (1h 30m)' without 'CD CD' (got '" .. tostring(rCDUI.metaFs:GetText()) .. "')")

		-- Restock All (N) counts ONLY unqueued actionable rows (#10561 and #13423 = 2; excludes #7082 onCooldown, #13446 SKIP_LOSS, #3829 LOW GAP, #16006 NO_PRICE)
		check(cc.restockAllBtn.fs:GetText() == "Restock All (2)" and cc.restockAllBtn:IsEnabled() == true,
			"Restock All (N) counts only unqueued actionable rows (expected 'Restock All (2)', got '" .. tostring(cc.restockAllBtn.fs:GetText()) .. "')")

		-- Quick Look payload on row Left-click
		local rMithUI = findRow(10561)
		check(rMithUI ~= nil, "Mithril Casing #10561 visible in Stock Book")
		rMithUI:Click("LeftButton")
		check(qlCalls == 1 and lastQLKind == "recipe" and type(lastQLPayload) == "table",
			"Left-clicking Stock Book row opens recipe Quick Look")
		check(lastQLPayload.recipe == rMithUI._row.recipe
			and lastQLPayload.prof == "engineering"
			and lastQLPayload.numMade == 1
			and type(lastQLPayload.craftCost) == "number" and lastQLPayload.craftCost > 0
			and type(lastQLPayload.profit) == "number" and lastQLPayload.profit > 0
			and type(lastQLPayload.unitAH) == "number" and lastQLPayload.unitAH > 0,
			"Quick Look payload exposes valid recipe, prof, numMade, craftCost, profit, and unitAH")
		check(rMithUI._qlData.recipe == rMithUI._row.recipe and rMithUI._qlData.prof == "engineering"
			and rMithUI._qlData.numMade == 1 and type(rMithUI._qlData.craftCost) == "number"
			and type(rMithUI._qlData.profit) == "number",
			"Row _qlData populated cleanly with recipe, prof, numMade, craftCost, and profit")

		-- Also smoke-test real host openQuickLook + app.buildRecipeQuickLookRow end-to-end
		if app.superListProvider and type(app.openQuickLook) == "function" then
			local prevOpenQL = uiCtx.openQuickLook
			uiCtx.openQuickLook = function(kind, rowPayload, opts)
				return app.openQuickLook(kind, rowPayload, opts)
			end
			rMithUI:Click("LeftButton")
			local hud = app.superListProvider.GetQuickLookFrame and app.superListProvider.GetQuickLookFrame()
			check(hud ~= nil and hud:IsShown(), "Real host app.openQuickLook opens recipe Quick Look HUD from Stock Book row")
			if app.superListProvider.CloseQuickLook then app.superListProvider.CloseQuickLook() end
			uiCtx.openQuickLook = prevOpenQL
		end

		-- Shift+LeftClick inserts item link without opening Quick Look
		local insertedLink = nil
		_G.IsShiftKeyDown = function() return true end
		_G.ChatEdit_InsertLink = function(lnk)
			insertedLink = lnk
			return true
		end
		rMithUI:Click("LeftButton")
		_G.IsShiftKeyDown = function() return false end
		_G.ChatEdit_InsertLink = prevChatLink
		check(type(insertedLink) == "string" and insertedLink:find("|Hitem:10561", 1, true) ~= nil and qlCalls == 1,
			"Shift+LeftClick inserts item link and does not open Quick Look (link=" .. tostring(insertedLink) .. ")")

		-- Click forwarding on onAHHit, storageHit, sugBox, makeHit, profitHit (Left -> Quick Look, Right -> Context Menu)
		local ddCalls, lastDDOpts = 0, nil
		Theme.OpenDropDown = function(_, opts)
			ddCalls = ddCalls + 1
			lastDDOpts = opts
		end
		local hitCells = {
			{ name = "onAHHit",    w = rMithUI.onAHHit },
			{ name = "storageHit", w = rMithUI.storageHit },
			{ name = "sugBox",     w = rMithUI.sugBox },
			{ name = "makeHit",    w = rMithUI.makeHit },
			{ name = "profitHit",  w = rMithUI.profitHit },
		}
		for _, cell in ipairs(hitCells) do
			local beforeQL, beforeDD = qlCalls, ddCalls
			cell.w:Click("LeftButton")
			check(qlCalls == beforeQL + 1, cell.name .. " forwards LeftButton click to Quick Look")
			cell.w:Click("RightButton")
			check(ddCalls == beforeDD + 1, cell.name .. " forwards RightButton click to row actions menu")
		end
		check(type(lastDDOpts) == "table" and lastDDOpts[3] and lastDDOpts[3].label == "Allow Loss Override (OFF)",
			"Row actions dropdown formats dynamic Allow Loss Override (ON/OFF) label")
		Theme.OpenDropDown = prevOpenDropDown

		-- Queue #10561 -> Restock All decrements (2 -> 1), clicking QUEUED opens Shopping List without looping,
		-- and Shift+Click on QUEUED unqueues it cleanly!
		rMithUI.statusBtn:Click("LeftButton")
		check(cc.restockAllBtn.fs:GetText() == "Restock All (1)",
			"Queueing 1 actionable row decrements Restock All to 'Restock All (1)' (got '" .. tostring(cc.restockAllBtn.fs:GetText()) .. "')")
		local rMithQ = findRow(10561)
		check(rMithQ ~= nil and rMithQ.statusBtn.fs:GetText():find("^QUEUED") ~= nil,
			"Queued #10561 renders QUEUED pill")
		local qLenBefore = #(_G.MerchantMasterDB.craftOrderQueue or {})
		rMithQ.statusBtn:Click("LeftButton")
		check(shopOpenCalls == 1 and #(_G.MerchantMasterDB.craftOrderQueue or {}) == qLenBefore,
			"Clicking QUEUED pill opens Shopping List once without re-queueing or looping")

		-- Queue second actionable row (#13423) -> Restock All hits (0) and disables
		local rOilUI = findRow(13423)
		check(rOilUI ~= nil, "Stonescale Oil #13423 visible")
		rOilUI.statusBtn:Click("LeftButton")
		check(cc.restockAllBtn.fs:GetText() == "Restock All (0)" and cc.restockAllBtn:IsEnabled() == false,
			"When all actionable rows are queued, Restock All reads 'Restock All (0)' and disables")

		-- Shift+Click QUEUED on #10561 unqueues cleanly -> Restock All (1)
		_G.IsShiftKeyDown = function() return true end
		findRow(10561).statusBtn:Click("LeftButton")
		_G.IsShiftKeyDown = function() return false end
		check(cc.restockAllBtn.fs:GetText() == "Restock All (1)" and findRow(10561).statusBtn.fs:GetText() == "+Queue",
			"Shift+Click on QUEUED unqueues #10561 and restores '+Queue' + 'Restock All (1)'")

		-- All | Needs Restock filter pill + multi-token M.MatchesSearch + display status labels
		check(M.MatchesSearch("Major Healing Potion Alchemy loss skip", "healing loss") == true
			and M.MatchesSearch("Major Healing Potion Alchemy loss skip", "skip major") == true
			and M.MatchesSearch("Major Healing Potion Alchemy loss skip", "healing stocked") == false,
			"M.MatchesSearch supports order-independent multi-token matching")

		check(cc.filterBtn.fs:GetText() == "All" and #(view._filteredRows or {}) == 6,
			"Default filter pill is 'All' showing all 6 tracked rows")
		cc.filterBtn:Click("LeftButton")
		check(cc.filterBtn.fs:GetText() == "Needs Restock" and #(view._filteredRows or {}) == 3,
			"Clicking filter pill switches to 'Needs Restock' showing only RESTOCK/QUEUED rows (got " .. tostring(#(view._filteredRows or {})) .. ")")
		-- Combine Needs Restock with multi-token search matching display status label 'queued'
		uiCtx.search = "stonescale queued"
		SB.Refresh(uiCtx)
		check(#(view._filteredRows or {}) == 1 and view._filteredRows[1].itemID == 13423,
			"Needs Restock + multi-token 'stonescale queued' narrows strictly to queued #13423")

		-- Switch back to All and search display status labels ('loss skip', 'low gap', 'no price')
		cc.filterBtn:Click("LeftButton")
		check(cc.filterBtn.fs:GetText() == "All", "Second filter click restores 'All'")
		uiCtx.search = "loss skip"
		SB.Refresh(uiCtx)
		check(#(view._filteredRows or {}) == 1 and view._filteredRows[1].itemID == 13446,
			"Search 'loss skip' matches SKIP_LOSS display status label (#13446)")
		uiCtx.search = "low gap"
		SB.Refresh(uiCtx)
		check(#(view._filteredRows or {}) == 1 and view._filteredRows[1].itemID == 3829,
			"Search 'low gap' matches BELOW_MIN display status label (#3829)")
		uiCtx.search = "no price"
		SB.Refresh(uiCtx)
		check(#(view._filteredRows or {}) == 1 and view._filteredRows[1].itemID == 16006,
			"Search 'no price' matches NO_PRICE display status label (#16006)")
		uiCtx.search = ""
		SB.Refresh(uiCtx)

		-- Responsive control bar & table layout at 560..660px (and wrap boundary 739/740/860): ZERO overlap & ZERO overflow!
		for _, w in ipairs({ 560, 600, 620, 644, 660, 739, 740, 860 }) do
			SB.Layout(w, 560)
			local wrap = (w < 740)
			check(cc:GetHeight() == (wrap and 96 or 68),
				string.format("Control bar height at w=%d is %d (got %s)", w, wrap and 96 or 68, tostring(cc:GetHeight())))

			-- Verify control bar left/right groups have zero horizontal overlap
			local leftRow1End, rightRow1Start
			if wrap then
				leftRow1End = 10 + cc.addBtn:GetWidth() + 4 + cc.filterBtn:GetWidth() + 4 + cc.skipLossBtn:GetWidth()
				rightRow1Start = w - 10 - cc.restockAllBtn:GetWidth() - 5 - cc.useAllSugBtn:GetWidth() - 5 - cc.quickRefreshBtn:GetWidth()
				local leftRow2End = 10 + cc.upkeepBtn:GetWidth() + 4 + cc.triggerBtn:GetWidth() + 4 + cc.batchBtn:GetWidth()
				check(leftRow2End <= w - 10,
					string.format("Control bar row 2 fits inside w=%d (end=%d)", w, leftRow2End))
			else
				local gap = (w < 860) and 3 or 4
				local rGap = (w < 860) and 4 or 5
				leftRow1End = 10 + cc.addBtn:GetWidth() + gap + cc.filterBtn:GetWidth() + gap
					+ cc.upkeepBtn:GetWidth() + gap + cc.triggerBtn:GetWidth() + gap
					+ cc.batchBtn:GetWidth() + gap + cc.skipLossBtn:GetWidth()
				rightRow1Start = w - 10 - cc.restockAllBtn:GetWidth() - rGap - cc.useAllSugBtn:GetWidth() - rGap - cc.quickRefreshBtn:GetWidth()
			end
			check(leftRow1End < rightRow1Start,
				string.format("Control bar row 1 has zero overlap at w=%d (leftEnd=%d < rightStart=%d)", w, leftRow1End, rightRow1Start))

			-- Verify table column widths fit strictly within listFrame width with zero overflow
			local bodyW = tc.listFrame:GetWidth()
			local colSum = 0
			for idx = 1, 8 do
				check(tc._colX[idx] == colSum,
					string.format("Column %d x-offset matches cumulative sum at w=%d", idx, w))
				check(tc._colW[idx] >= 34,
					string.format("Column %d width >= 34 at w=%d (got %s)", idx, w, tostring(tc._colW[idx])))
				colSum = colSum + tc._colW[idx]
			end
			check(colSum <= bodyW and (tc._colX[8] + tc._colW[8]) <= bodyW,
				string.format("Table columns have zero overflow at w=%d (sum=%d bodyW=%d)", w, colSum, bodyW))
		end
	end)

	ns.IsRecipeKnown = prevIsKnown
	ns.GetRecipeCooldownInfo = prevGetCD
	AModel.Compute = prevCompute
	if ns.Pricing then ns.Pricing.GetItemSnapshotVelocity = prevVel end
	_G.IsShiftKeyDown = prevShift
	_G.ChatEdit_InsertLink = prevChatLink
	Theme.OpenDropDown = prevOpenDropDown
	SB.CloseModals()
	if app.panel and app.panel.Hide then app.panel:Hide() end
	resetState(econ)
	check(ok10, "Section 10 Stock Book Round 1 functional/UI/logic checks failed: " .. tostring(err10))
end

---------------------------------------------------------------------------------------------------
-- 11. Round 2 P1/P2 Regression Tests (hasCurCharOwnedSnap, Forced Queue Preservation, M._cache
--     CD/AllChars/Epoch Invalidation, Two-Spell Same-Output Isolation, RepaintShoppingQty Filter,
--     QuickRefresh DAG/Vendor/profSig, Suggested Paused/Clamp, QuickRefresh onComplete Hidden Skip)
---------------------------------------------------------------------------------------------------
do
	local econ = ACTIVE_ECON
	resetState(econ)

	local prevCAH = _G.C_AuctionHouse
	local prevGetCD = ns.GetRecipeCooldownInfo
	local prevCompute = AModel.Compute
	local prevVel = ns.Pricing and ns.Pricing.GetItemSnapshotVelocity
	local prevShift = _G.IsShiftKeyDown
	local prevMS = ns.MarketScan
	local prevStart = prevMS and prevMS.StartScopedQuickRefresh
	local prevCancel = prevMS and prevMS.CancelQuickRefresh
	local prevGetState = prevMS and prevMS.GetQuickRefreshState
	local prevIsAHOpen = prevMS and prevMS.IsAHOpen
	local prevSBInvalidate = SB.Invalidate
	local prevSBRefresh = SB.Refresh
	local prevAppRefresh = app.refresh
	local prevRecEpoch = ns.recipeStateEpoch
	local prevAllChars = _G.MerchantMasterDB and _G.MerchantMasterDB.craftableAllChars
	local prevIsSellable = ns.IsItemSellable

	local ok11, err11 = pcall(function()
		local curChar = Store and Store.CurrentCharAndEcon and Store.CurrentCharAndEcon() or (app and app.charKey) or (econ .. "-Forever-StandalonePlayer")

		-------------------------------------------------------------------------------------------
		-- 11a. [P1-1] Real Inventory.GetItemBreakdown hasCurCharOwnedSnap gating + alt byChar merge
		-------------------------------------------------------------------------------------------
		resetState(econ)
		hostEnv.setFixtureNow(FIXED_NOW)
		seedPrices(econ, {
			[7506] = 10000, [4389] = 1500, [4387] = 1200, [4371] = 1800, [10558] = 3000, [7067] = 800,
		})
		M.AddRecipe(7506, econ, { targetQty = 30 })

		local ownedRows = {}
		for i = 1, 20 do
			ownedRows[#ownedRows + 1] = {
				auctionID = 75000 + i,
				itemKey = { itemID = 7506 },
				itemID = 7506,
				quantity = 1,
				status = 0,
				buyoutAmount = 10000,
			}
		end
		for i = 1, 3 do
			ownedRows[#ownedRows + 1] = {
				auctionID = 75100 + i,
				itemKey = { itemID = 7506 },
				itemID = 7506,
				quantity = 1,
				status = 1,
				buyoutAmount = 10000,
			}
		end

		local ownedInfoCalls = 0
		local mockCAH = {}
		for k, v in pairs(prevCAH or {}) do mockCAH[k] = v end
		mockCAH.GetNumOwnedAuctions = function() return #ownedRows end
		mockCAH.GetOwnedAuctionInfo = function(idx)
			ownedInfoCalls = ownedInfoCalls + 1
			return ownedRows[idx]
		end
		mockCAH.IsThrottledMessageSystemReady = function() return true end
		_G.C_AuctionHouse = mockCAH
		_G.AuctionHouseFrame:Show()

		-- Subcase 1: DB.ownedAuctions[curChar] empty (no alt) -> picks up 20 active + 3 soldPending from live AH
		_G.MerchantMasterLedgerDB.ownedAuctions = {}
		_G.MerchantMasterLedgerDB.lots = {
			[curChar] = {
				[7506] = { { qty = 7, unit = 10000, auctionID = 75001, postedAt = FIXED_NOW - 300 } },
			},
		}
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1
		M.Invalidate(econ)
		ownedInfoCalls = 0
		local snapLiveCur = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		local rLiveCur = snapLiveCur.byItemID[7506]
		check(ownedInfoCalls == 23,
			"[P1-1] Empty DB.ownedAuctions[curChar] scans live C_AuctionHouse rows (expected 23, got " .. tostring(ownedInfoCalls) .. ")")
		check(rLiveCur ~= nil and rLiveCur.onAH == 20 and rLiveCur.ahSoldPending == 3,
			string.format("[P1-1] Live AH fallback picks up onAH=20, ahSoldPending=3 without double-counting curChar DB.lots (got onAH=%s sold=%s)",
				tostring(rLiveCur and rLiveCur.onAH), tostring(rLiveCur and rLiveCur.ahSoldPending)))

		-- Subcase 2: Alt has valid DB.ownedAuctions[altChar] (4 active + 1 soldPending) while curChar has NO ownedAuctions
		-- Must still detect hasCurCharOwnedSnap == false, scan live curChar (20+3), and merge alt byChar (4+1) -> 24 active, 4 soldPending
		local altChar = econ .. "-Forever-StockAltBanker"
		_G.MerchantMasterLedgerDB.ownedAuctions = {
			[altChar] = {
				updatedAt = FIXED_NOW,
				econ = econ,
				active = { [7506] = 4 },
				soldPending = { [7506] = 1 },
				byAuctionID = { [76001] = { itemID = 7506, qty = 4, status = 0 } },
			},
		}
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1
		M.Invalidate(econ)
		ownedInfoCalls = 0
		local snapLiveMerge = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		local rLiveMerge = snapLiveMerge.byItemID[7506]
		check(ownedInfoCalls == 23,
			"[P1-1] Alt-only ownedAuctions still triggers live curChar scan because hasCurCharOwnedSnap==false (calls=" .. tostring(ownedInfoCalls) .. ")")
		check(rLiveMerge.onAH == 24 and rLiveMerge.ahSoldPending == 4,
			string.format("[P1-1] Merges alt byChar (4/1) with live curChar (20/3) without double-counting curChar lots (got onAH=%s sold=%s)",
				tostring(rLiveMerge.onAH), tostring(rLiveMerge.ahSoldPending)))

		-- Subcase 3: DB.ownedAuctions[curChar] IS populated (valid) -> skips C_AuctionHouse.GetOwnedAuctionInfo completely (0 calls)
		_G.MerchantMasterLedgerDB.ownedAuctions[curChar] = {
			updatedAt = FIXED_NOW,
			econ = econ,
			active = { [7506] = 20 },
			soldPending = { [7506] = 3 },
			byAuctionID = { [75001] = { itemID = 7506, qty = 1, status = 0 } },
		}
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1
		M.Invalidate(econ)
		ownedInfoCalls = 0
		local snapCachedCur = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		local rCachedCur = snapCachedCur.byItemID[7506]
		check(ownedInfoCalls == 0,
			"[P1-1] Populated DB.ownedAuctions[curChar] skips scanning C_AuctionHouse.GetOwnedAuctionInfo (calls=" .. tostring(ownedInfoCalls) .. ")")
		check(rCachedCur.onAH == 24 and rCachedCur.ahSoldPending == 4,
			string.format("[P1-1] Populated curChar+alt DB.ownedAuctions yields exact onAH=24, ahSoldPending=4 (got %s/%s)",
				tostring(rCachedCur.onAH), tostring(rCachedCur.ahSoldPending)))

		-- Subcase 4: >52h stale DB.ownedAuctions[curChar] invalidates hasCurCharOwnedSnap -> re-enables live AH fallback
		_G.MerchantMasterLedgerDB.ownedAuctions[curChar].updatedAt = FIXED_NOW - (53 * 3600)
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1
		M.Invalidate(econ)
		ownedInfoCalls = 0
		local snapStaleCur = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		check(ownedInfoCalls == 23 and snapStaleCur.byItemID[7506].onAH == 24 and snapStaleCur.byItemID[7506].ahSoldPending == 4,
			"[P1-1] >52h stale DB.ownedAuctions[curChar] falls back to live curChar AH + valid alt cleanly")

		_G.AuctionHouseFrame:Hide()
		_G.C_AuctionHouse = prevCAH

		-------------------------------------------------------------------------------------------
		-- 11b. [P1-2] forceOnce clears during Restock All + forced entries survive Restock All
		-------------------------------------------------------------------------------------------
		resetState(econ)
		hostEnv.setFixtureNow(FIXED_NOW)
		seedPrices(econ, {
			[10561] = 29500,  [3860]  = 4500,   -- Mithril Casing (RESTOCK)
			[3829]  = 21000,  [3358]  = 2500, [3819] = 3500, -- Frost Oil (numMade=2, LOW GAP)
			[7082]  = 500000, [7080]  = 200000, -- Transmute: Water to Air (ON CD)
		})
		M.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 5, defaultBatch = 1 }, econ)
		M.AddRecipe(10561, econ, { targetQty = 10 })
		M.AddRecipe(3829,  econ, { targetQty = 20 })
		M.AddRecipe(7082,  econ, { targetQty = 5 })

		_G.MerchantMasterLedgerDB.inventory[econ .. "-Forever-R2Hero"] = {
			econ = econ, updatedAt = FIXED_NOW, bags = { [3829] = 18 },
		}
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1

		ns.GetRecipeCooldownInfo = function(rec)
			if rec and rec.outputItemID == 7082 then
				return {
					nominalSeconds = 82800,
					sharedGroup = "transmute",
					windowLabel = "23h",
					onCooldown = true,
					remainingSeconds = 3600,
					remainingLabel = "1h",
				}
			end
			if prevGetCD then return prevGetCD(rec) end
			return nil
		end
		M.Invalidate(econ)

		-- Part A: forceOnce clears during Restock All AND tagged stock_book_forced survives next Restock All while rawShortfall > 0
		M.SetItemConfig(3829, { forceOnce = true }, econ)
		check(M.GetStore(econ).items[3829].forceOnce == true, "[P1-2] forceOnce armed on LOW GAP #3829")
		local rAllForce = M.QueueRestocks(econ, { skipSync = true })
		check(M.GetStore(econ).items[3829].forceOnce == false,
			"[P1-2] Restock All clears entry.forceOnce cleanly after queueing")
		local q3829 = nil
		for _, q in ipairs(_G.MerchantMasterDB.craftOrderQueue or {}) do
			if q.outputItemID == 3829 then q3829 = q end
		end
		check(q3829 ~= nil and q3829.source == "stock_book_forced" and q3829.forced == true and q3829.qty == 2,
			"[P1-2] Restock All tags forceOnce LOW GAP entry as source='stock_book_forced', forced=true")
		check(rAllForce.queued == 2, "[P1-2] Restock All queued #10561 and forced #3829 (got " .. tostring(rAllForce.queued) .. ")")

		-- Second Restock All while #3829 is back to BELOW_MIN (forceOnce==false) but rawShortfall==2 > 0
		local rAllSurvive = M.QueueRestocks(econ, { skipSync = true })
		local still3829 = nil
		for _, q in ipairs(_G.MerchantMasterDB.craftOrderQueue or {}) do
			if q.outputItemID == 3829 then still3829 = q end
		end
		check(rAllSurvive.pruned == 0 and still3829 ~= nil and still3829.source == "stock_book_forced" and still3829.forced == true,
			"[P1-2] Forced queue entry survives subsequent Restock All while rawShortfall > 0")

		-- Part B: Single-item +Force on LOW GAP (#3829) AND Shift-Force on ON CD (#7082) via UI survive Restock All,
		-- show QUEUED (N), Shift-unqueue cleanly, and prune once rawShortfall == 0
		_G.MerchantMasterDB.craftOrderQueue = {}
		if not app.panel:IsShown() then app.togglePanel("stock_book") else app.setTab("stock_book") end
		local view = app.ui.stockBookView
		local tc = view.tableCard
		local cc = view.controlCard
		local uiCtx = { econInfo = { effectiveKey = econ }, search = "" }
		SB.Layout(960, 620)
		SB.Refresh(uiCtx)

		local function findVisibleRow(itemID)
			for i = 1, #tc.rows do
				local r = tc.rows[i]
				if r:IsShown() and r._row and r._row.itemID == itemID then return r end
			end
			return nil
		end

		local rLowGap = findVisibleRow(3829)
		local rOnCD = findVisibleRow(7082)
		check(rLowGap ~= nil and rLowGap.statusBtn.fs:GetText() == "LOW GAP", "[P1-2] #3829 displays LOW GAP before force")
		check(rOnCD ~= nil and rOnCD.statusBtn.fs:GetText() == "ON CD", "[P1-2] #7082 displays ON CD before force")

		-- Click LOW GAP (+Force) and Shift+Click ON CD
		rLowGap.statusBtn:Click("LeftButton")
		_G.IsShiftKeyDown = function() return true end
		findVisibleRow(7082).statusBtn:Click("LeftButton")
		_G.IsShiftKeyDown = function() return false end

		local f3829, f7082 = nil, nil
		for _, q in ipairs(_G.MerchantMasterDB.craftOrderQueue or {}) do
			if q.outputItemID == 3829 then f3829 = q end
			if q.outputItemID == 7082 then f7082 = q end
		end
		check(f3829 ~= nil and f3829.source == "stock_book_forced" and f3829.forced == true,
			"[P1-2] UI +Force on LOW GAP creates stock_book_forced entry")
		check(f7082 ~= nil and f7082.source == "stock_book_forced" and f7082.forced == true and f7082.qty == 1,
			"[P1-2] UI Shift+Click on ON CD creates stock_book_forced entry capped at 1 craft")

		-- Run Restock All -> both forced entries survive (pruned == 0) while #10561 is added
		local rAllKeep = M.QueueRestocks(econ, { skipSync = true })
		check(rAllKeep.pruned == 0, "[P1-2] Restock All preserves both LOW GAP and ON CD forced entries (pruned=" .. tostring(rAllKeep.pruned) .. ")")
		SB.Refresh(uiCtx)
		local rLowGapQ = findVisibleRow(3829)
		local rOnCDQ = findVisibleRow(7082)
		check(rLowGapQ ~= nil and rLowGapQ.statusBtn.fs:GetText() == "QUEUED (2)",
			"[P1-2] Surviving forced LOW GAP renders 'QUEUED (2)' (got '" .. tostring(rLowGapQ and rLowGapQ.statusBtn.fs:GetText()) .. "')")
		check(rOnCDQ ~= nil and rOnCDQ.statusBtn.fs:GetText() == "QUEUED (1)",
			"[P1-2] Surviving forced ON CD renders 'QUEUED (1)' (got '" .. tostring(rOnCDQ and rOnCDQ.statusBtn.fs:GetText()) .. "')")

		-- Shift-click QUEUED on #3829 unqueues cleanly
		_G.IsShiftKeyDown = function() return true end
		rLowGapQ.statusBtn:Click("LeftButton")
		_G.IsShiftKeyDown = function() return false end
		check(M.GetQueuedQty(3829) == 0 and findVisibleRow(3829).statusBtn.fs:GetText() == "LOW GAP",
			"[P1-2] Shift-click unqueues stock_book_forced #3829 cleanly back to LOW GAP")

		-- Once #7082 stock reaches target (rawShortfall == 0), Restock All prunes the forced entry
		_G.MerchantMasterLedgerDB.inventory[econ .. "-Forever-R2Hero"].bags[7082] = 5
		Inv.version = (Inv.version or 1) + 1
		local rAllPruneForced = M.QueueRestocks(econ, { skipSync = true })
		check(rAllPruneForced.pruned == 1 and M.GetQueuedQty(7082) == 0,
			"[P1-2] Restock All prunes forced entry cleanly once rawShortfall == 0")

		-------------------------------------------------------------------------------------------
		-- 11c. [P1-3] M._cache cooldown expiry/minute-bucket (with & without opts.now),
		--      db.craftableAllChars toggle, and ns.recipeStateEpoch bump
		-------------------------------------------------------------------------------------------
		resetState(econ)
		hostEnv.setFixtureNow(FIXED_NOW)
		seedPrices(econ, {
			[10561] = 29500, [3860] = 4500,
			[7082]  = 500000, [7080] = 200000,
		})
		M.AddRecipe(10561, econ, { targetQty = 10 })
		M.AddRecipe(7082,  econ, { targetQty = 5 })

		local cdReadyAt = FIXED_NOW + 120
		local cdNowOverride = nil
		ns.GetRecipeCooldownInfo = function(rec)
			if rec and rec.outputItemID == 7082 then
				local curT = cdNowOverride or _G.time()
				local rem = math.max(0, cdReadyAt - curT)
				return {
					nominalSeconds = 82800,
					sharedGroup = "transmute",
					windowLabel = "23h",
					onCooldown = rem > 0,
					remainingSeconds = rem,
					remainingLabel = rem > 0 and (tostring(math.ceil(rem / 60)) .. "m") or nil,
				}
			end
			if prevGetCD then return prevGetCD(rec) end
			return nil
		end
		M.Invalidate(econ)

		-- Without opts.now: warm hit inside same minute, rebuild on minute-bucket rollover, rebuild on cooldown expiry
		local sCD0 = M.BuildSnapshot(econ)
		check(sCD0._hasActiveCD == true and sCD0._earliestCdReadyAt == cdReadyAt and sCD0.byItemID[7082].onCooldown == true,
			"[P1-3] Snapshot tracks _hasActiveCD and _earliestCdReadyAt on active cooldown")
		hostEnv.setFixtureNow(FIXED_NOW + 15)
		local sCDSameMin = M.BuildSnapshot(econ)
		check(sCDSameMin == sCD0,
			"[P1-3] BuildSnapshot without opts.now reuses warm cache within same minute bucket before expiry")
		hostEnv.setFixtureNow(FIXED_NOW + 65)
		local sCDNextMin = M.BuildSnapshot(econ)
		check(sCDNextMin ~= sCD0 and sCDNextMin.byItemID[7082].onCooldown == true and sCDNextMin.byItemID[7082].cdRemainingSeconds == 55,
			"[P1-3] BuildSnapshot without opts.now invalidates cache on minute-bucket rollover (rem=" .. tostring(sCDNextMin.byItemID[7082].cdRemainingSeconds) .. ")")
		hostEnv.setFixtureNow(FIXED_NOW + 125)
		local sCDExpired = M.BuildSnapshot(econ)
		check(sCDExpired ~= sCDNextMin and sCDExpired._hasActiveCD == false and sCDExpired.byItemID[7082].onCooldown == false,
			"[P1-3] BuildSnapshot without opts.now invalidates cache when cooldown expires")

		-- With explicit opts.now advancing past cooldown expiry
		hostEnv.setFixtureNow(FIXED_NOW)
		cdNowOverride = FIXED_NOW
		M.Invalidate(econ)
		local sOpt1 = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(sOpt1.byItemID[7082].onCooldown == true and sOpt1._earliestCdReadyAt == cdReadyAt,
			"[P1-3] BuildSnapshot(opts.now) caches active cooldown metadata")
		cdNowOverride = FIXED_NOW + 130
		local sOpt2 = M.BuildSnapshot(econ, { now = FIXED_NOW + 130 })
		check(sOpt2 ~= sOpt1 and sOpt2.byItemID[7082].onCooldown == false,
			"[P1-3] BuildSnapshot(opts.now) advancing past cooldown expiry rebuilds snapshot")
		cdNowOverride = nil
		ns.GetRecipeCooldownInfo = prevGetCD

		-- db.craftableAllChars toggle & ns.recipeStateEpoch bump invalidate M._cache, M._candCache, and _pickerPriceCache
		_G.MerchantMasterDB.craftableAllChars = false
		M.Invalidate(econ)
		local sBase = M.BuildSnapshot(econ, { now = FIXED_NOW })
		M.SearchCraftables("mithril casing", { econKey = econ, includePricing = true })
		-- Confirm warm caches hold steady before toggling db.craftableAllChars
		local sBaseWarm = M.BuildSnapshot(econ, { now = FIXED_NOW })
		local candRef0 = M._candCache
		local priceKey0 = M._pickerPriceCache[econ] and M._pickerPriceCache[econ].key
		check(sBaseWarm == sBase, "[P1-3] Warm snapshot cache holds steady before craftableAllChars toggle")

		_G.MerchantMasterDB.craftableAllChars = true
		local sAllChars = M.BuildSnapshot(econ, { now = FIXED_NOW })
		M.SearchCraftables("mithril casing", { econKey = econ, includePricing = true })
		local candRef1 = M._candCache
		local priceKey1 = M._pickerPriceCache[econ] and M._pickerPriceCache[econ].key
		check(sAllChars ~= sBase and candRef1 ~= candRef0 and candRef1.allChars == "1" and priceKey1 ~= priceKey0,
			"[P1-3] Toggling db.craftableAllChars invalidates M._cache, M._candCache, and _pickerPriceCache without manual M.Invalidate")

		-- Confirm warm caches hold steady before bumping ns.recipeStateEpoch
		local sAllCharsWarm = M.BuildSnapshot(econ, { now = FIXED_NOW })
		M.SearchCraftables("mithril casing", { econKey = econ, includePricing = true })
		check(sAllCharsWarm == sAllChars and M._candCache == candRef1,
			"[P1-3] Warm snapshot and candidate caches hold steady before ns.recipeStateEpoch bump")

		local bumpedEpoch = (ns.recipeStateEpoch or 0) + 1
		ns.recipeStateEpoch = bumpedEpoch
		local sEpoch = M.BuildSnapshot(econ, { now = FIXED_NOW })
		M.SearchCraftables("mithril casing", { econKey = econ, includePricing = true })
		local candRef2 = M._candCache
		local priceKey2 = M._pickerPriceCache[econ] and M._pickerPriceCache[econ].key
		check(sEpoch ~= sAllChars and candRef2 ~= candRef1 and candRef2.recEpoch >= bumpedEpoch and priceKey2 ~= priceKey1,
			"[P1-3] Bumping ns.recipeStateEpoch invalidates M._cache, M._candCache, and _pickerPriceCache without manual M.Invalidate")
		_G.MerchantMasterDB.craftableAllChars = false

		-------------------------------------------------------------------------------------------
		-- 11d. [P1-4] Two-spell same-output mismatch (Mining 3308 vs Alchemy 11479 on Gold Bar #3577)
		-------------------------------------------------------------------------------------------
		resetState(econ)
		hostEnv.setFixtureNow(FIXED_NOW)
		seedPrices(econ, { [3577] = 20000, [2776] = 5000, [3575] = 4000 })
		-- Track Gold Bar #3577 specifically via Mining Smelt Gold (spellID=3308)
		local gbEntry = M.AddRecipe(3577, econ, { spellID = 3308, targetQty = 10 })
		check(gbEntry ~= nil and gbEntry.spellID == 3308, "[P1-4] Added Gold Bar #3577 with Mining spellID=3308")

		-- Queue ONLY Alchemy Transmute: Iron to Gold (spellID=11479) on the SAME outputItemID=3577
		_G.MerchantMasterDB.craftOrderQueue = {
			{ spellID = 11479, outputItemID = 3577, prof = "alchemy", qty = 4, source = "manual" },
		}
		SB.Refresh(uiCtx)
		local rGB = findVisibleRow(3577)
		check(rGB ~= nil and rGB._row.spellID == 3308, "[P1-4] Gold Bar row resolves Mining spellID=3308")
		check(SB._H.getQueuedQty(view, rGB._row) == 0 and rGB.statusBtn.fs:GetText() == "+Queue",
			"[P1-4] Queueing Alchemy spell 11479 on #3577 does NOT show QUEUED on Mining spell 3308 row (got '" .. tostring(rGB.statusBtn.fs:GetText()) .. "')")

		-- Click +Queue on Mining spell 3308 -> BOTH spells coexist; row shows ONLY Mining's qty=10 (NOT 14!)
		rGB.statusBtn:Click("LeftButton")
		local rGBQ = findVisibleRow(3577)
		check(rGBQ ~= nil and SB._H.getQueuedQty(view, rGBQ._row) == 10 and rGBQ.statusBtn.fs:GetText() == "QUEUED (10)",
			"[P1-4] Mining spell 3308 shows strictly 'QUEUED (10)' excluding Alchemy spell 11479 qty=4 (got '" .. tostring(rGBQ and rGBQ.statusBtn.fs:GetText()) .. "')")

		-- Shift+Click QUEUED on Mining spell 3308 unqueues ONLY 3308 and preserves Alchemy spell 11479 intact!
		_G.IsShiftKeyDown = function() return true end
		rGBQ.statusBtn:Click("LeftButton")
		_G.IsShiftKeyDown = function() return false end
		local alchStill, mineStill = 0, 0
		for _, q in ipairs(_G.MerchantMasterDB.craftOrderQueue or {}) do
			if q.spellID == 11479 then alchStill = alchStill + (q.qty or 0) end
			if q.spellID == 3308 then mineStill = mineStill + (q.qty or 0) end
		end
		check(mineStill == 0 and alchStill == 4 and findVisibleRow(3577).statusBtn.fs:GetText() == "+Queue",
			string.format("[P1-4] Shift-unqueue on spell 3308 preserves Alchemy spell 11479 untouched (mine=%d alch=%d)", mineStill, alchStill))

		-------------------------------------------------------------------------------------------
		-- 11e. [P1-5] SB.RepaintShoppingQty() under Needs Restock removes unqueued LOW GAP row
		-------------------------------------------------------------------------------------------
		resetState(econ)
		hostEnv.setFixtureNow(FIXED_NOW)
		seedPrices(econ, {
			[10561] = 29500, [3860] = 4500,
			[3829]  = 21000, [3358] = 2500, [3819] = 3500,
		})
		M.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 5, defaultBatch = 1 }, econ)
		M.AddRecipe(10561, econ, { targetQty = 10 })
		M.AddRecipe(3829,  econ, { targetQty = 20 })
		_G.MerchantMasterLedgerDB.inventory[econ .. "-Forever-R2Hero"] = {
			econ = econ, updatedAt = FIXED_NOW, bags = { [3829] = 18 },
		}
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1
		-- Force-queue LOW GAP #3829 so it appears under Needs Restock
		M.QueueRestocks(econ, { itemID = 3829, force = true, skipSync = true })

		view._filterMode = "restock"
		SB.Refresh(uiCtx)
		check(#(view._filteredRows or {}) == 2 and findVisibleRow(10561) ~= nil and findVisibleRow(3829) ~= nil,
			"[P1-5] Needs Restock initially shows both RESTOCK #10561 and queued LOW GAP #3829")

		-- Simulate external Shopping List unqueue of #3829 followed by SB.RepaintShoppingQty()
		_G.MerchantMasterDB.craftOrderQueue = {}
		local framesBeforeRepaint = #createdFrames
		local regionsBeforeRepaint = countAllRegions()
		SB.RepaintShoppingQty()
		check(#(view._filteredRows or {}) == 1 and view._filteredRows[1].itemID == 10561,
			"[P1-5] SB.RepaintShoppingQty removes unqueued LOW GAP #3829 from view._filteredRows under Needs Restock")
		check(findVisibleRow(3829) == nil and findVisibleRow(10561) ~= nil,
			"[P1-5] SB.RepaintShoppingQty hides unqueued LOW GAP #3829 row cleanly while keeping #10561 visible")
		check(#createdFrames == framesBeforeRepaint and countAllRegions() == regionsBeforeRepaint,
			"[P1-5] SB.RepaintShoppingQty allocates zero frames and zero regions")
		view._filterMode = "all"

		-------------------------------------------------------------------------------------------
		-- 11f. [P2-1] M.CollectQuickRefreshItems: DAG depth-shadowing, vendorTbl sub-craft block
		--      (#247789 / vendor #247786), and profSig in _qrCache
		-------------------------------------------------------------------------------------------
		resetState(econ)
		-- Part A: Real #247789 Novice's Practice Wand -> vendor #247786 Mote of Magic (which is also a recipe using #10940 Strange Dust)
		M.AddRecipe(247789, econ, { targetQty = 5 })
		check(type(ns.VENDOR_REAGENTS) == "table" and ns.VENDOR_REAGENTS[247786] ~= nil,
			"[P2-1] Catalog marks #247786 Mote of Magic in ns.VENDOR_REAGENTS")
		local qrWand = M.CollectQuickRefreshItems(econ)
		local qrWandSet = {}
		for _, id in ipairs(qrWand) do qrWandSet[id] = true end
		check(qrWandSet[247789] == true and not qrWandSet[247786] and not qrWandSet[4470] and not qrWandSet[10940],
			"[P2-1] vendorTbl[rid] blocks vendor #247786 AND stops sub-craft recursion into #10940 Strange Dust")

		-- Part B: profSig included in M._qrCache (real #10558 Gold Power Core -> #3577 Gold Bar: Mining #2776 vs Alchemy #3575/#2772)
		resetState(econ)
		M.AddRecipe(10558, econ, { targetQty = 4 })
		local idsMining = M.CollectQuickRefreshItems(econ, { profMap = { mining = 300 } })
		local idsAlch = M.CollectQuickRefreshItems(econ, { profMap = { alchemy = 300 } })
		local setM, setA = {}, {}
		for _, id in ipairs(idsMining) do setM[id] = true end
		for _, id in ipairs(idsAlch) do setA[id] = true end
		check(idsMining ~= idsAlch,
			"[P2-1] CollectQuickRefreshItems includes profSig in _qrCache and does not reuse stale profMap result")
		check(setM[2776] == true and not setM[3575],
			"[P2-1] Mining profMap resolves #3577 sub-craft via Smelt Gold (collects Gold Ore #2776)")
		check(setA[3575] == true and setA[2772] == true and not setA[2776],
			"[P2-1] Alchemy profMap resolves #3577 sub-craft via Transmute Iron to Gold (collects #3575/#2772)")

		-- Part C: DAG depth-shadowing (SharedX reached at depth 4 FIRST, then depth 1 SECOND -> must expand all descendants!) + cycle safety
		local dagRoot, dagB1, dagB2, dagB3 = 992100, 992101, 992102, 992103
		local dagSharedX, dagSXSub, dagSXDeep, dagSXLeaf, dagSXFinal = 992110, 992111, 992112, 992113, 992114
		local dagCyc1, dagCyc2 = 992120, 992121
		local dagRecs = {
			{ spellID = 993100, outputItemID = dagRoot,    prof = "engineering", name = "DAG Root",    reagents = { { dagB1, 1 }, { dagSharedX, 1 }, { dagCyc1, 1 } } },
			{ spellID = 993101, outputItemID = dagB1,      prof = "engineering", name = "DAG B1",      reagents = { { dagB2, 1 } } },
			{ spellID = 993102, outputItemID = dagB2,      prof = "engineering", name = "DAG B2",      reagents = { { dagB3, 1 } } },
			{ spellID = 993103, outputItemID = dagB3,      prof = "engineering", name = "DAG B3",      reagents = { { dagSharedX, 1 } } },
			{ spellID = 993110, outputItemID = dagSharedX, prof = "engineering", name = "DAG SharedX", reagents = { { dagSXSub, 1 } } },
			{ spellID = 993111, outputItemID = dagSXSub,   prof = "engineering", name = "DAG SXSub",   reagents = { { dagSXDeep, 1 } } },
			{ spellID = 993112, outputItemID = dagSXDeep,  prof = "engineering", name = "DAG SXDeep",  reagents = { { dagSXLeaf, 1 } } },
			{ spellID = 993113, outputItemID = dagSXLeaf,  prof = "engineering", name = "DAG SXLeaf",  reagents = { { dagSXFinal, 1 } } },
			{ spellID = 993120, outputItemID = dagCyc1,    prof = "engineering", name = "DAG Cyc1",    reagents = { { dagCyc2, 1 } } },
			{ spellID = 993121, outputItemID = dagCyc2,    prof = "engineering", name = "DAG Cyc2",    reagents = { { dagCyc1, 1 } } },
		}
		ns.RECIPES_BY_OUTPUT = ns.RECIPES_BY_OUTPUT or {}
		ns.RECIPES_BY_SPELL = ns.RECIPES_BY_SPELL or {}
		for _, r in ipairs(dagRecs) do
			ns.RECIPES_BY_OUTPUT[r.outputItemID] = { r }
			ns.RECIPES_BY_SPELL[r.spellID] = r
		end
		local dagOk, dagErr = pcall(function()
			resetState(econ)
			M.AddRecipe(dagRecs[1], econ, { targetQty = 1 })
			local dagIDs = M.CollectQuickRefreshItems(econ)
			local dagSet = {}
			for _, id in ipairs(dagIDs) do dagSet[id] = true end
			check(dagSet[dagSharedX] and dagSet[dagSXSub] and dagSet[dagSXDeep] and dagSet[dagSXLeaf] and dagSet[dagSXFinal],
				"[P2-1] DAG depth-shadowing re-expands SharedX at depth 1 after initial visit at depth 4 (collecting all descendants to depth 4)")
			check(dagSet[dagCyc1] and dagSet[dagCyc2],
				"[P2-1] Active inStack guard terminates cycles cleanly without infinite recursion")
		end)
		for _, r in ipairs(dagRecs) do
			ns.RECIPES_BY_OUTPUT[r.outputItemID] = nil
			ns.RECIPES_BY_SPELL[r.spellID] = nil
		end
		M.Invalidate(econ)
		check(dagOk, "[P2-1] Synthetic DAG check failed: " .. tostring(dagErr))

		-------------------------------------------------------------------------------------------
		-- 11g. [P2-2] SUGGESTED math keeps paused targetQty==0 at 0 (none & 0-sold+expired down)
		--      and clamps <= 9999
		-------------------------------------------------------------------------------------------
		resetState(econ)
		hostEnv.setFixtureNow(FIXED_NOW)
		seedPrices(econ, {
			[10561] = 29500, [3860]  = 4500,                -- yield=1, paused "none"
			[13423] = 16500, [13422] = 9500, [3372] = 400,  -- yield=2, paused "none"
			[3829]  = 21000, [3358]  = 2500, [3819] = 3500, -- yield=2, paused 0-sold + expired "down"
			[16006] = 485000, [12360] = 380000, [14227] = 12000, -- extreme velocity -> clamp 9999
		})
		M.SetSettings({ upkeepHours = 24, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 1, defaultBatch = 1 }, econ)
		M.AddRecipe(10561, econ, { targetQty = 0 })
		M.AddRecipe(13423, econ, { targetQty = 0 })
		M.AddRecipe(3829,  econ, { targetQty = 0 })
		M.AddRecipe(16006, econ, { targetQty = 10 })

		AModel.Compute = function()
			return {
				rows = {},
				byItemID = {
					[3829]  = { itemID = 3829,  ahSold = 0, ahSoldLast7 = 0, ahSoldPrev7 = 0, expired = 5, expSinceSale = 5 },
					[16006] = { itemID = 16006, ahSold = 500000, ahSoldLast7 = 300000, ahSoldPrev7 = 200000, expired = 0, expSinceSale = 0 },
				},
			}
		end
		if ns.Pricing then
			ns.Pricing.GetItemSnapshotVelocity = function() return nil end
		end
		M.Invalidate(econ)
		local snapSugR2 = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		check(snapSugR2.byItemID[10561].sugDir == "none" and snapSugR2.byItemID[10561].suggestedTarget == 0,
			"[P2-2] Paused targetQty==0 (yield=1) stays suggestedTarget=0 on 'none'")
		check(snapSugR2.byItemID[13423].sugDir == "none" and snapSugR2.byItemID[13423].suggestedTarget == 0,
			"[P2-2] Paused targetQty==0 (yield=2) stays suggestedTarget=0 on 'none'")
		check(snapSugR2.byItemID[3829].sugDir == "down" and snapSugR2.byItemID[3829].suggestedTarget == 0,
			"[P2-2] Paused targetQty==0 with 0-sold+expired stays suggestedTarget=0 on 'down'")
		check(snapSugR2.byItemID[16006].suggestedTarget == 9999,
			"[P2-2] Extreme sales velocity clamps suggestedTarget strictly <= 9999 (got " .. tostring(snapSugR2.byItemID[16006].suggestedTarget) .. ")")
		check(snapSugR2.summary.hasSuggestions == 1,
			"[P2-2] Only #16006 counts toward hasSuggestions (3 paused target==0 rows already match 0)")

		local appClamp = M.ApplySuggestedTarget(16006, econ, { now = FIXED_NOW })
		local snapAfterClamp = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(appClamp == 9999 and snapAfterClamp.byItemID[16006].targetQty == 9999 and snapAfterClamp.byItemID[16006].suggestedTarget == 9999,
			"[P2-2] ApplySuggestedTarget converges cleanly at 9999 so [Use] turns into [OK]")
		AModel.Compute = prevCompute
		if ns.Pricing then ns.Pricing.GetItemSnapshotVelocity = prevVel end

		-------------------------------------------------------------------------------------------
		-- 11h. [P2-3] quickRefreshBtn onComplete calls SB.Invalidate(), refreshes when shown,
		--      and skips hidden refresh when tab switched away (+ compact w=740 layout widths)
		-------------------------------------------------------------------------------------------
		resetState(econ)
		seedPrices(econ, { [10561] = 29500, [3860] = 4500 })
		M.AddRecipe(10561, econ, { targetQty = 10 })

		local capturedOnComplete = nil
		local qrActive = nil
		ns.MarketScan.IsAHOpen = function() return true, true end
		ns.MarketScan.GetQuickRefreshState = function(scopeKey)
			if scopeKey == "stock_book" then return qrActive end
			return nil
		end
		ns.MarketScan.StartScopedQuickRefresh = function(ids, opts)
			capturedOnComplete = opts and opts.onComplete
			qrActive = { active = true, scopeKey = "stock_book", done = 1, total = #ids }
			return true
		end
		ns.MarketScan.CancelQuickRefresh = function()
			qrActive = nil
			return true
		end
		local qrCAH = {}
		for k, v in pairs(prevCAH or {}) do qrCAH[k] = v end
		qrCAH.IsThrottledMessageSystemReady = function() return true end
		qrCAH.QueryOwnedAuctions = function() end
		_G.C_AuctionHouse = qrCAH
		_G.AuctionHouseFrame:Show()

		if not app.panel:IsShown() then app.togglePanel("stock_book") else app.setTab("stock_book") end
		SB.Layout(740, 560)
		check(cc.filterBtn:GetWidth() == 90 and cc.skipLossBtn:GetWidth() == 86
			and cc.upkeepBtn:GetWidth() == 75 and cc.triggerBtn:GetWidth() == 85 and cc.useAllSugBtn:GetWidth() == 73,
			"[P2-3] Compact w=740 layout applies widened button widths cleanly")
		local left740 = 10 + cc.addBtn:GetWidth() + 3 + cc.filterBtn:GetWidth() + 3 + cc.upkeepBtn:GetWidth() + 3
			+ cc.triggerBtn:GetWidth() + 3 + cc.batchBtn:GetWidth() + 3 + cc.skipLossBtn:GetWidth()
		local right740 = 740 - 10 - cc.restockAllBtn:GetWidth() - 4 - cc.useAllSugBtn:GetWidth() - 4 - cc.quickRefreshBtn:GetWidth()
		check((right740 - left740) >= 8,
			string.format("[P2-3] Compact w=740 retains >=8px clearance (gap=%d)", right740 - left740))

		SB.Refresh(uiCtx)
		local invCalls, sbRefCalls, appRefCalls = 0, 0, 0
		SB.Invalidate = function(...)
			invCalls = invCalls + 1
			return prevSBInvalidate(...)
		end
		SB.Refresh = function(...)
			sbRefCalls = sbRefCalls + 1
			return prevSBRefresh(...)
		end
		app.refresh = function(...)
			appRefCalls = appRefCalls + 1
			return prevAppRefresh(...)
		end

		-- Shown & active tab == "stock_book": onComplete calls SB.Invalidate() AND refreshes live
		view.quickRefreshBtn:Click("LeftButton")
		check(type(capturedOnComplete) == "function", "[P2-3] quickRefreshBtn registered onComplete callback")
		qrActive = nil
		invCalls, sbRefCalls, appRefCalls = 0, 0, 0
		capturedOnComplete()
		check(invCalls == 1 and (appRefCalls == 1 or sbRefCalls == 1) and view._dirty == false,
			string.format("[P2-3] Shown onComplete calls SB.Invalidate() and refreshes live (inv=%d appRef=%d sbRef=%d dirty=%s)",
				invCalls, appRefCalls, sbRefCalls, tostring(view._dirty)))

		-- Tab switched away (H.shown(view) == false): onComplete calls SB.Invalidate() (marks _dirty=true) and SKIPS hidden refresh!
		view.quickRefreshBtn:Click("LeftButton")
		qrActive = nil
		view:Hide()
		invCalls, sbRefCalls, appRefCalls = 0, 0, 0
		capturedOnComplete()
		check(invCalls == 1 and view._dirty == true and appRefCalls == 0 and sbRefCalls == 0,
			string.format("[P2-3] Hidden onComplete calls SB.Invalidate() and skips hidden refresh (inv=%d dirty=%s appRef=%d sbRef=%d)",
				invCalls, tostring(view._dirty), appRefCalls, sbRefCalls))

		-- Showing view later triggers OnShow deferred refresh cleanly
		view:Show()
		check(sbRefCalls == 1 and view._dirty == false,
			"[P2-3] Re-showing dirty view after hidden onComplete refreshes cleanly via OnShow")
	end)

	SB.Invalidate = prevSBInvalidate
	SB.Refresh = prevSBRefresh
	app.refresh = prevAppRefresh
	if prevMS then
		prevMS.StartScopedQuickRefresh = prevStart
		prevMS.CancelQuickRefresh = prevCancel
		prevMS.GetQuickRefreshState = prevGetState
		prevMS.IsAHOpen = prevIsAHOpen
	end
	_G.C_AuctionHouse = prevCAH
	ns.GetRecipeCooldownInfo = prevGetCD
	AModel.Compute = prevCompute
	if ns.Pricing then ns.Pricing.GetItemSnapshotVelocity = prevVel end
	_G.IsShiftKeyDown = prevShift
	ns.recipeStateEpoch = prevRecEpoch
	ns.IsItemSellable = prevIsSellable
	if _G.MerchantMasterDB then _G.MerchantMasterDB.craftableAllChars = prevAllChars end
	if _G.AuctionHouseFrame and _G.AuctionHouseFrame.Hide then _G.AuctionHouseFrame:Hide() end
	hostEnv.setFixtureNow(FIXED_NOW)
	SB.CloseModals()
	if app.panel and app.panel.Hide then app.panel:Hide() end
	resetState(econ)
	check(ok11, "Section 11 Stock Book Round 2 regression checks failed: " .. tostring(err11))
end

---------------------------------------------------------------------------------------------------
-- 12. Round 3 P2-2 Regression Test (Mid-Build Shared Transmute Expiry Cache Key Stabilization)
---------------------------------------------------------------------------------------------------
do
	local econ = ACTIVE_ECON
	resetState(econ)

	local prevActiveChar = ns.activeChar
	local prevGetSpellCD = _G.GetSpellCooldown
	local prevGetCD = ns.GetRecipeCooldownInfo
	local prevIsKnown = ns.IsRecipeKnown
	local prevRecEpoch = ns.recipeStateEpoch
	local prevPrep = Inv and Inv.PrepareBreakdownContext
	local prevAllChars = _G.MerchantMasterDB and _G.MerchantMasterDB.craftableAllChars

	local ok12, err12 = pcall(function()
		_G.MerchantMasterDB.craftableAllChars = false
		hostEnv.setFixtureNow(FIXED_NOW)
		seedPrices(econ, {
			[7082] = 500000,
			[7080] = 200000,
		})
		local tEntry = M.AddRecipe(7082, econ, { targetQty = 5 })
		local tSpell = tEntry and tEntry.spellID
		check(tSpell == 17562,
			"[R3 P2-2] Transmute: Water to Air resolves shared transmute spellID 17562 (got " .. tostring(tSpell) .. ")")

		ns.activeChar = {
			name = "R3AlchTester",
			economy = econ,
			professions = { alchemy = 300 },
			knownSpells = { [tSpell] = true },
			cooldowns = { [tSpell] = FIXED_NOW + 3600 },
			cooldownGroups = { alchemy_transmute = FIXED_NOW + 3600 },
		}
		ns.IsRecipeKnown = function(rec)
			if type(rec) == "table" and (rec.spellID == tSpell or rec.s == tSpell) then
				return true
			end
			return false
		end
		_G.GetSpellCooldown = function(sid)
			if sid == tSpell then return 0, 0 end
			if prevGetSpellCD then return prevGetSpellCD(sid) end
			return nil
		end

		local prepCount, cdEvalCount = 0, 0
		if Inv and prevPrep then
			Inv.PrepareBreakdownContext = function(...)
				prepCount = prepCount + 1
				return prevPrep(...)
			end
		end
		if type(prevGetCD) == "function" then
			ns.GetRecipeCooldownInfo = function(...)
				cdEvalCount = cdEvalCount + 1
				return prevGetCD(...)
			end
		end

		-- Case A: Cold BuildSnapshot expires stale shared transmute CD mid-build (bumping ns.recipeStateEpoch);
		-- immediate next warm BuildSnapshot MUST return the exact cached snapshot with zero redundant rebuilds.
		M.Invalidate(econ)
		local ep0 = ns.recipeStateEpoch or 0
		local snap1 = M.BuildSnapshot(econ, { now = FIXED_NOW })
		local prepAfterCold = prepCount
		check((ns.recipeStateEpoch or 0) == ep0 + 1,
			string.format("[R3 P2-2] Mid-build shared transmute expiry bumped ns.recipeStateEpoch (%d -> %d)",
				ep0, ns.recipeStateEpoch or 0))
		check(ns.activeChar.cooldownGroups.alchemy_transmute == nil
			and snap1.byItemID[7082] ~= nil and snap1.byItemID[7082].onCooldown == false,
			"[R3 P2-2] Shared transmute cooldown cleared cleanly during BuildSnapshot")
		check(cdEvalCount == 1 and prepAfterCold >= 1,
			string.format("[R3 P2-2] Cold BuildSnapshot evaluated cooldown once (cdCalls=%d prepCalls=%d)", cdEvalCount, prepAfterCold))

		local snapWarm = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snapWarm == snap1 and cdEvalCount == 1 and prepCount == prepAfterCold,
			string.format("[R3 P2-2] Immediate warm BuildSnapshot returns cached snapshot without redundant rebuild (same=%s cdCalls=%d prep=%d/%d)",
				tostring(snapWarm == snap1), cdEvalCount, prepCount, prepAfterCold))

		-- Case B: Forced BuildSnapshot expiring shared transmute CD mid-build also stabilizes cache key cleanly.
		ns.activeChar.cooldowns[tSpell] = FIXED_NOW + 3600
		ns.activeChar.cooldownGroups.alchemy_transmute = FIXED_NOW + 3600
		local ep1 = ns.recipeStateEpoch or 0
		local snapForced = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		local prepAfterForced = prepCount
		check((ns.recipeStateEpoch or 0) == ep1 + 1 and cdEvalCount == 2 and prepAfterForced > prepAfterCold,
			string.format("[R3 P2-2] Forced BuildSnapshot expired shared transmute mid-build (epoch %d -> %d, cdCalls=%d)",
				ep1, ns.recipeStateEpoch or 0, cdEvalCount))

		local snapForcedWarm = M.BuildSnapshot(econ, { now = FIXED_NOW })
		check(snapForcedWarm == snapForced and cdEvalCount == 2 and prepCount == prepAfterForced,
			string.format("[R3 P2-2] Immediate warm BuildSnapshot after forced expiry hits cache with zero redundant rebuild (same=%s cdCalls=%d prep=%d/%d)",
				tostring(snapForcedWarm == snapForced), cdEvalCount, prepCount, prepAfterForced))
	end)

	if Inv and prevPrep then Inv.PrepareBreakdownContext = prevPrep end
	ns.GetRecipeCooldownInfo = prevGetCD
	ns.activeChar = prevActiveChar
	_G.GetSpellCooldown = prevGetSpellCD
	ns.IsRecipeKnown = prevIsKnown
	ns.recipeStateEpoch = prevRecEpoch
	if _G.MerchantMasterDB then _G.MerchantMasterDB.craftableAllChars = prevAllChars end
	hostEnv.setFixtureNow(FIXED_NOW)
	resetState(econ)
	check(ok12, "Section 12 Stock Book Round 3 P2-2 regression check failed: " .. tostring(err12))
end

-- Section 13: Phase-1 P0 regressions (LIST-001, LIST-010, LIST-014)
do
	local econ = "Normal-Horde"
	local otherEcon = "Hardcore-Alliance"
	resetState(econ)
	seedPrices(econ, {
		[10561] = 29500, [3860] = 4500,
		[3829]  = 21000, [3358] = 2500, [3819] = 3500,
	})

	-- LIST-001: legacy string-key migration outside pairs(), numeric priority over string duplicate, CollectQuickRefreshItems & getItemEntry cleanup
	local st = M.GetStore(econ)
	st.items[10561] = { itemID = 10561, targetQty = 12, addedAt = FIXED_NOW }
	st.items["10561"] = { itemID = 10561, targetQty = 99, addedAt = FIXED_NOW - 500 }
	st.items["3829"] = { itemID = 3829, targetQty = 7, addedAt = FIXED_NOW }
	local qrBefore = M.CollectQuickRefreshItems(econ)
	check(type(qrBefore) == "table" and #qrBefore >= 2, "LIST-001: CollectQuickRefreshItems handles mixed numeric/string keys safely")
	local snap001 = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
	check(st.items["10561"] == nil and st.items[10561] ~= nil and st.items[10561].targetQty == 12,
		"LIST-001: BuildSnapshot prefers canonical numeric entry and removes duplicate string key")
	check(st.items["3829"] == nil and st.items[3829] ~= nil and st.items[3829].targetQty == 7,
		"LIST-001: BuildSnapshot migrates legacy string-only key to numeric key cleanly")
	check(snap001.byItemID[10561] and snap001.byItemID[10561].targetQty == 12,
		"LIST-001: Snapshot row reflects canonical numeric targetQty=12 (not shadowed by stale string duplicate)")
	st.items["10561"] = { itemID = 10561, targetQty = 88 }
	M.SetTargetQty(10561, 14, econ)
	check(st.items["10561"] == nil and st.items[10561].targetQty == 14,
		"LIST-001: getItemEntry removes duplicate string key when numeric entry exists")

	-- LIST-010: Cross-economy queue scoping (GetQueuedQty, QueueRestocks, syncQueueLookup) + hidden early return
	_G.MerchantMasterDB.craftOrderQueue = {
		{ spellID = 12615, outputItemID = 10561, qty = 5, source = "stock_book", econ = otherEcon },
	}
	check(M.GetQueuedQty(10561, nil, econ) == 0 and M.GetQueuedQty(10561, nil, otherEcon) == 5,
		"LIST-010: M.GetQueuedQty scopes entries strictly by economy")
	local snapEcon = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
	check(snapEcon.byItemID[10561] and snapEcon.byItemID[10561].queuedQty == 0,
		"LIST-010: BuildSnapshot ignores another economy's craftOrderQueue entry")
	local resQ = M.QueueRestocks(econ, { itemID = 10561, skipSync = true })
	check(resQ.added == 1 and M.GetQueuedQty(10561, nil, econ) > 0 and M.GetQueuedQty(10561, nil, otherEcon) == 5,
		"LIST-010: QueueRestocks adds separate entry for active economy without clobbering other economy")
	-- LIST-014(b): 0-change no-op QueueRestocks skips _mutationRev bump and onQueueChanged
	local revBeforeNoop = M._mutationRev
	local cbCount = 0
	local resNoop = M.QueueRestocks(econ, { itemID = 10561, onQueueChanged = function() cbCount = cbCount + 1 end })
	check(resNoop.added == 0 and resNoop.updated == 0 and resNoop.pruned == 0
		and M._mutationRev == revBeforeNoop and cbCount == 0,
		"LIST-014: 0-change no-op QueueRestocks skips _mutationRev bump and onQueueChanged sync")

	-- LIST-014(b): AddRecipe merges caller opts instead of clobbering them when itemOrRecipe.targetQty is set
	M.RemoveItem(10561, econ)
	local addedRec = M.AddRecipe({ itemID = 10561, targetQty = 10, minRestock = 9 }, econ, { minRestock = 3, allowUnprofitable = true })
	check(addedRec ~= nil and st.items[10561].targetQty == 10 and st.items[10561].minRestock == 3 and st.items[10561].allowUnprofitable == true,
		"LIST-014: M.AddRecipe preserves caller opts fields when falling back to itemOrRecipe.targetQty")

	-- LIST-014(a): snapshotCacheKey responds to priceSource / barteringOverride / applyAHCut changes
	local snapK1 = M.BuildSnapshot(econ, { now = FIXED_NOW })
	local prevBarter = _G.MerchantMasterDB.barteringOverride
	_G.MerchantMasterDB.barteringOverride = 3
	local snapK2 = M.BuildSnapshot(econ, { now = FIXED_NOW })
	check(snapK2 ~= snapK1, "LIST-014: snapshotCacheKey invalidates on db.barteringOverride change")
	_G.MerchantMasterDB.barteringOverride = prevBarter

	-- LIST-010 & LIST-014(d): hidden RepaintShoppingQty / SyncQuickRefresh early-return + resolveEcon rejects "auto" + double-buffered _qlData
	local view = SB._view
	if view then
		local wasShown = view:IsShown()
		view:Hide()
		view._dirty = false
		SB.RepaintShoppingQty()
		check(view._dirty == true, "LIST-010: SB.RepaintShoppingQty early-returns with _dirty=true while hidden")
		view._dirty = false
		local qrSt = SB.SyncQuickRefresh()
		check(qrSt == nil and view._dirty == true, "LIST-010: SB.SyncQuickRefresh early-returns with _dirty=true while hidden")
		local resolvedAuto = SB._H.resolveEcon({ econInfo = { effectiveKey = "auto" } })
		check(resolvedAuto ~= "auto" and type(resolvedAuto) == "string" and resolvedAuto ~= "",
			"LIST-014: UI_StockBook H.resolveEcon rejects 'auto' sentinel")
		if wasShown then view:Show() end
	end
	resetState(econ)
end

---------------------------------------------------------------------------------------------------
-- 12. Phase-2 P1 Performance Regressions (LIST-020: O(1) output index, split Invalidate, UIPriceBank)
---------------------------------------------------------------------------------------------------
do
	local econ = ACTIVE_ECON
	local otherEcon = "Hardcore-Alliance"
	resetState(econ)
	seedPrices(econ, {
		[10561] = 32000, [3860] = 4500, -- Mithril Casing / Mithril Bar
		[3829] = 18000, [3356] = 2500, [3820] = 2000, -- Frost Oil
	})

	-- 12a: H.resolveRecipe uses cached M._outputIndex (O(1) leaf-reagent misses without scanning ns.RECIPES)
	local missRes = M.ResolveRecipe(999997, nil, {})
	check(missRes == nil and type(M._outputIndex) == "table",
		"LIST-020: M.ResolveRecipe builds and caches M._outputIndex on miss (O(1) lookup)")
	local cachedOutIdx = M._outputIndex
	local missRes2 = M.ResolveRecipe(999998, nil, {})
	check(missRes2 == nil and M._outputIndex == cachedOutIdx,
		"LIST-020: Subsequent leaf-reagent misses reuse cached M._outputIndex without rebuilding")

	-- 12b: Split invalidation preserves _pickerPriceCache, _candCache, _spellIndex, _outputIndex across book/ownership/cooldown/queue mutations
	M.AddRecipe(10561, econ, { targetQty = 8 })
	M.SearchCraftables("mithril", { econKey = econ, includePricing = true })
	M.BuildSnapshot(econ, { now = FIXED_NOW })
	local qrWarm = M.CollectQuickRefreshItems(econ)
	local ppcBefore = M._pickerPriceCache[econ]
	local candBefore = M._candCache
	local outIdxBefore = M._outputIndex
	check(ppcBefore ~= nil and candBefore ~= nil and outIdxBefore ~= nil and qrWarm ~= nil,
		"LIST-020: Warmed _pickerPriceCache, _candCache, _outputIndex, and _qrCache")

	-- Non-list book mutations (SetTargetQty, SetItemConfig non-spell, SetSettings, QueueRestocks) keep ALL warm caches incl. _qrCache!
	M.SetTargetQty(10561, 12, econ)
	M.SetItemConfig(10561, { minRestock = 2 }, econ)
	M.SetSettings({ upkeepHours = 12 }, econ)
	M.QueueRestocks(econ, { itemID = 10561, skipSync = true })
	check(M._cache[econ] == nil, "LIST-020: Book mutations still invalidate snapshot M._cache[econ]")
	check(M._pickerPriceCache[econ] == ppcBefore and M._candCache == candBefore and M._outputIndex == outIdxBefore,
		"LIST-020: Target/config/settings/queue mutations preserve _pickerPriceCache, _candCache, and _outputIndex")
	check(M.CollectQuickRefreshItems(econ) == qrWarm,
		"LIST-020: Target/config/settings/queue mutations preserve M._qrCache[econ]")

	-- Ownership and cooldown invalidations preserve _pickerPriceCache, _candCache, _outputIndex, and _qrCache
	SB.Invalidate("ownership")
	SB.Invalidate("cooldown")
	check(M._pickerPriceCache[econ] == ppcBefore and M._candCache == candBefore and M._outputIndex == outIdxBefore
		and M.CollectQuickRefreshItems(econ) == qrWarm,
		"LIST-020: SB.Invalidate('ownership'/'cooldown') preserves _pickerPriceCache, _candCache, _outputIndex, and _qrCache")

	-- AddRecipe / RemoveItem invalidate _cache and _qrCache while STILL preserving _pickerPriceCache, _candCache, _outputIndex
	M.AddRecipe(3829, econ, { targetQty = 4 })
	check(M._pickerPriceCache[econ] == ppcBefore and M._candCache == candBefore and M._outputIndex == outIdxBefore,
		"LIST-020: AddRecipe preserves _pickerPriceCache, _candCache, and _outputIndex")
	local qrAfterAdd = M.CollectQuickRefreshItems(econ)
	check(qrAfterAdd ~= qrWarm, "LIST-020: AddRecipe invalidates M._qrCache[econ] so newly added recipe reagents are collected")

	-- Price invalidation clears _cache and _pickerPriceCache while keeping _candCache, _outputIndex, and _qrCache warm
	SB.Invalidate("prices")
	check(M._pickerPriceCache[econ] == nil and M._candCache == candBefore and M._outputIndex == outIdxBefore
		and M.CollectQuickRefreshItems(econ) == qrAfterAdd,
		"LIST-020: SB.Invalidate('prices') clears _pickerPriceCache while preserving _candCache, _outputIndex, and _qrCache")

	-- Full 0-arg M.Invalidate() still clears all caches safely
	M.Invalidate()
	check(M._candCache == nil and M._outputIndex == nil and next(M._qrCache) == nil and next(M._pickerPriceCache) == nil,
		"LIST-020: Unscoped M.Invalidate() clears all caches safely")

	-- 12c: H.withEval passes ns.app.getUIPriceBank() ONLY when econ == CurrentEconomyInfo().effectiveKey
	do
		local origBegin, origEnd = ns.BeginEval, ns.EndEval
		local origGetBank = app.getUIPriceBank
		local sentinelBank = { _sbSentinel = true }
		local beginBanks, endCount = {}, 0
		app.getUIPriceBank = function() return sentinelBank end
		ns.BeginEval = function(bank)
			beginBanks[#beginBanks + 1] = bank or false
			if origBegin then return origBegin(bank) end
		end
		ns.EndEval = function()
			endCount = endCount + 1
			if origEnd then return origEnd() end
		end

		M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		M.SearchCraftables("mithril", { econKey = econ, includePricing = false })
		M.BuildSnapshot(otherEcon, { now = FIXED_NOW, force = true })
		M.SearchCraftables("mithril", { econKey = otherEcon, includePricing = false })

		ns.BeginEval, ns.EndEval = origBegin, origEnd
		app.getUIPriceBank = origGetBank
		check(#beginBanks == 4 and endCount == 4,
			string.format("LIST-020: BuildSnapshot/SearchCraftables pair BeginEval/EndEval (begin=%d end=%d)", #beginBanks, endCount))
		check(beginBanks[1] == sentinelBank and beginBanks[2] == sentinelBank
			and beginBanks[3] == false and beginBanks[4] == false,
			"LIST-020: H.withEval passes getUIPriceBank() only for active economy and nil for cross-economy")
	end

	resetState(econ)
end

---------------------------------------------------------------------------------------------------
-- 13. Phase-3 P2 Regressions (LIST-035: Cross-econ, ResolveRecipeReagents, Dynamic AH Cut, Deposit Floor, 0.5c deadband, SeedStarterRecipes)
---------------------------------------------------------------------------------------------------
do
	local econ = ACTIVE_ECON
	local neutralEcon = "Normal-Horde:neutral"
	resetState(econ)
	resetState(neutralEcon)

	-- 13a (LIST-035a): ResolveRecipeReagents in isCraftableRecipe & evaluatePricing + econ forwarding to ComputeSmartCraftCost + CurrentEconomyInfo gate
	do
		local origResReag = ns.ResolveRecipeReagents
		local origSmart = ns.ComputeSmartCraftCost
		local origCanon = ns.GetCanonicalItemPrice
		local origMkt = ns.GetItemMarketPrice
		local origCurEcon = ns.CurrentEconomyInfo
		local origDetect = ns.DetectActiveEconomy

		local recDyn = { outputItemID = 10561, spellID = 12617, prof = "engineering", numMade = 1, reagents = {} }
		ns.ResolveRecipeReagents = function(r)
			if r == recDyn or (type(r) == "table" and r.outputItemID == 10561) then return { { 3860, 3 } } end
			return origResReag and origResReag(r) or (r and r.reagents)
		end
		check(M.IsCraftableRecipe(recDyn) == true,
			"LIST-035a: isCraftableRecipe resolves dynamic reagents via ns.ResolveRecipeReagents")

		local seenSmartEcon, seenReagLen, leakedMktCalls = nil, 0, 0
		ns.ComputeSmartCraftCost = function(reags, made, outID, opts)
			seenSmartEcon = opts and (opts.economy or opts.econOverride)
			seenReagLen = type(reags) == "table" and #reags or 0
			return 10000, {}, "CrossEconMats", 10000, false
		end
		ns.GetCanonicalItemPrice = function() return { price = nil, isAbsent = false } end
		ns.DetectActiveEconomy = function() return econ end
		ns.CurrentEconomyInfo = function() return { effectiveKey = "OtherRealm-Alliance" } end
		ns.GetItemMarketPrice = function() leakedMktCalls = leakedMktCalls + 1; return 77777, "Leak" end

		M.AddRecipe(10561, econ, { targetQty = 4 })
		local snapA = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true })
		local rowA = snapA.byItemID[10561]
		check(rowA ~= nil and seenSmartEcon == econ and seenReagLen == 1 and leakedMktCalls == 0 and rowA.sellPriceC == nil,
			string.format("LIST-035a: BuildSnapshot forwards economy=%s, uses ResolveRecipeReagents (len=%d), and gates GetItemMarketPrice on CurrentEconomyInfo().effectiveKey (leaks=%d)",
				tostring(seenSmartEcon), seenReagLen, leakedMktCalls))

		ns.ResolveRecipeReagents = origResReag
		ns.ComputeSmartCraftCost = origSmart
		ns.GetCanonicalItemPrice = origCanon
		ns.GetItemMarketPrice = origMkt
		ns.CurrentEconomyInfo = origCurEcon
		ns.DetectActiveEconomy = origDetect
	end

	-- 13b (LIST-035b): applyAHCut=false, 15% Neutral AH cut & deposit, fallback 100c floor / max(yield, 20), dynamic tooltip copy
	do
		resetState(econ)
		resetState(neutralEcon)
		seedPrices(econ, { [10561] = 29500, [3860] = 4500 })
		seedPrices(neutralEcon, { [10561] = 29500, [3860] = 4500 })
		M.AddRecipe(10561, econ, { targetQty = 4 })
		M.AddRecipe(10561, neutralEcon, { targetQty = 4 })

		-- applyAHCut == false -> 0% AH cut
		local prevApplyCut = _G.MerchantMasterDB.applyAHCut
		_G.MerchantMasterDB.applyAHCut = false
		local prOff = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true }).byItemID[10561]
		check(prOff ~= nil and prOff.ahCutRate == 0 and prOff.ahFeeUnitG == 0 and approxEq(prOff.netSellUnitG, 2.95 - prOff.depositG, 0.0005),
			string.format("LIST-035b: db.applyAHCut=false applies 0%% cut (cut=%s fee=%s net=%s)",
				tostring(prOff and prOff.ahCutRate), tostring(prOff and prOff.ahFeeUnitG), tostring(prOff and prOff.netSellUnitG)))
		_G.MerchantMasterDB.applyAHCut = true

		-- Neutral AH -> 15% AH cut & 100% 8h deposit (0.10g vendor * 1.00 = 0.10g deposit)
		local origSmart2 = ns.ComputeSmartCraftCost
		ns.ComputeSmartCraftCost = function() return 13500, {}, "Mats", 13500, false end
		local prNeut = M.BuildSnapshot(neutralEcon, { now = FIXED_NOW, force = true }).byItemID[10561]
		check(prNeut ~= nil and approxEq(prNeut.ahCutRate, 0.15, 0.0001) and approxEq(prNeut.ahFeeUnitG, 2.95 * 0.15, 0.0005)
			and approxEq(prNeut.depositG, 0.10, 0.0005)
			and approxEq(prNeut.netSellUnitG, 2.95 * 0.85 - 0.10, 0.0005),
			string.format("LIST-035b: Neutral AH uses 15%% cut & 100%% 8h deposit (cut=%s dep=%s net=%s)",
				tostring(prNeut and prNeut.ahCutRate), tostring(prNeut and prNeut.depositG), tostring(prNeut and prNeut.netSellUnitG)))
		ns.ComputeSmartCraftCost = origSmart2

		-- Fallback deposit floor (when GetAHUnitDeposit is nil) divides 100c by max(yield, 20)
		local origUnitDep = ns.GetAHUnitDeposit
		local origVendorSell = ns.GetVendorSellPrice
		local origVendorTbl = ns.ITEM_VENDOR_SELL
		ns.GetAHUnitDeposit = nil
		ns.GetVendorSellPrice = function() return 0 end
		ns.ITEM_VENDOR_SELL = {}
		local prFloor = M.BuildSnapshot(econ, { now = FIXED_NOW, force = true }).byItemID[10561]
		check(prFloor ~= nil and approxEq(prFloor.depositG, 0.0005, 0.00005),
			"LIST-035b: Fallback 100c deposit floor divides by max(yield, 20) -> 5c = 0.0005g (got " .. tostring(prFloor and prFloor.depositG) .. ")")
		ns.GetAHUnitDeposit = origUnitDep
		ns.GetVendorSellPrice = origVendorSell
		ns.ITEM_VENDOR_SELL = origVendorTbl

		-- UI_StockBook showProfitTooltip renders dynamic % AH Cut and % Deposit
		local gt = _G.GameTooltip
		if gt and SB._H and SB._H.showProfitTooltip then
			gt._lines = {}
			SB._H.showProfitTooltip(SB._view or app.panel, prNeut)
			local saw15Cut, saw100Dep = false, false
			for _, ln in ipairs(gt._lines or {}) do
				local txt = type(ln) == "table" and tostring(ln.left or "") or tostring(ln or "")
				if txt:find("15% AH Cut:", 1, true) then saw15Cut = true end
				if txt:find("8h AH Deposit (100% vendor):", 1, true) then saw100Dep = true end
			end
			check(saw15Cut and saw100Dep, "LIST-035b: showProfitTooltip renders dynamic 15% AH Cut and 100% vendor deposit")

			gt._lines = {}
			SB._H.showProfitTooltip(SB._view or app.panel, prOff)
			local sawOff = false
			for _, ln in ipairs(gt._lines or {}) do
				local txt = type(ln) == "table" and tostring(ln.left or "") or tostring(ln or "")
				if txt:find("AH Cut: 0% (OFF)", 1, true) then sawOff = true end
			end
			check(sawOff, "LIST-035b: showProfitTooltip renders 'AH Cut: 0% (OFF)' when applyAHCut is false")
		end
		_G.MerchantMasterDB.applyAHCut = prevApplyCut
	end

	-- 13c (LIST-035c): UI_StockBook lowers cleanZero deadband to 0.00005 (0.5c) so -1c..-49c render as red loss, not 0g
	do
		check(SB._H.fmtGoldShort(-0.0025, true) == "-25c",
			"LIST-035c: fmtGoldShort(-0.0025g) renders '-25c' instead of '0g' (got " .. tostring(SB._H.fmtGoldShort(-0.0025, true)) .. ")")
		check(SB._H.fmtProfitCell(-0.0025) == "-25c LOSS",
			"LIST-035c: fmtProfitCell(-0.0025g) renders '-25c LOSS' (got " .. tostring(SB._H.fmtProfitCell(-0.0025)) .. ")")
		check(SB._H.fmtProfitCell(0.0015) == "+15c",
			"LIST-035c: fmtProfitCell(+0.0015g) renders '+15c' (got " .. tostring(SB._H.fmtProfitCell(0.0015)) .. ")")
		check(SB._H.fmtProfitCell(-0.00003) == "0g",
			"LIST-035c: Sub-0.5c value still clamps to '0g' without '-0c'")
	end

	-- 13d (LIST-035d): SeedStarterRecipes raises cap > 300, excludes negative-profit Tier 3, aligns obsHours >= 1
	do
		local seedEcon2 = "SB-Seed-P3-Horde"
		resetState(seedEcon2)
		local origSearch = M.SearchCraftables
		local origAdd = M.AddRecipe
		local origVel = ns.Pricing and ns.Pricing.GetItemSnapshotVelocity
		local origSup = ns.IsLocalSnapshotSuppressed

		local seenLimit = nil
		local addedRecs = {}
		M.SearchCraftables = function(_, opts)
			seenLimit = opts and opts.limit
			return {
				{ itemID = 10561, recipe = { outputItemID = 10561, numMade = 1 }, recipeYield = 1, isKnown = true, isLongCD = false, profitPerUnitG = -0.5 }, -- LOSS: must NOT seed in Tier 3!
				{ itemID = 3829,  recipe = { outputItemID = 3829,  numMade = 1 }, recipeYield = 1, isKnown = true, isLongCD = false, profitPerUnitG = nil },   -- Unpriced known: OK in Tier 3
				{ itemID = 13423, recipe = { outputItemID = 13423, numMade = 2 }, recipeYield = 2, isKnown = false, isLongCD = false, profitPerUnitG = 1.2 },  -- Profitable Tier 2
			}
		end
		ns.IsLocalSnapshotSuppressed = function() return false end
		if ns.Pricing then
			ns.Pricing.GetItemSnapshotVelocity = function(id)
				if id == 13423 then return { estDailySold = 200, obsHours = 1, confidence = 0.5 } end
				return nil
			end
		end
		M.AddRecipe = function(rec, ek, opts)
			addedRecs[#addedRecs + 1] = { id = rec.outputItemID, targetQty = opts and opts.targetQty }
			return { itemID = rec.outputItemID }
		end

		local nAdded, ids = M.SeedStarterRecipes(seedEcon2, { count = 5 })
		M.SearchCraftables = origSearch
		M.AddRecipe = origAdd
		ns.IsLocalSnapshotSuppressed = origSup
		if ns.Pricing then ns.Pricing.GetItemSnapshotVelocity = origVel end

		check(seenLimit and seenLimit >= 2500,
			"LIST-035d: SeedStarterRecipes raises SearchCraftables limit to >= 2500 (got " .. tostring(seenLimit) .. ")")
		check(nAdded == 2 and ids[1] == 13423 and ids[2] == 3829,
			string.format("LIST-035d: SeedStarterRecipes excludes negative-profit Tier 3 (#10561) and picks profitable Tier 2 + unpriced Tier 3 (n=%d ids=%s,%s)",
				nAdded, tostring(ids[1]), tostring(ids[2])))
		check(addedRecs[1] and addedRecs[1].id == 13423 and addedRecs[1].targetQty == 4,
			"LIST-035d: SeedStarterRecipes accepts obsHours==1 velocity with M0 6% share target sizing (expected 4, got " .. tostring(addedRecs[1] and addedRecs[1].targetQty) .. ")")
		resetState(seedEcon2)
	end

	-- 13e (LIST-057 & LIST-058): Phase-5 layout, bypassMin, forceOnce toggle, Restock All sync/prune, shared-CD ranking, targetEdit lifecycle, tooltip trigger source & modal craftable count
	do
		local econ5 = "SB-P5-Horde"
		resetState(econ5)
		hostEnv.setFixtureNow(FIXED_NOW)
		seedPrices(econ5, {
			[10561] = 29500,  [3860]  = 4500,                -- Mithril Casing (profitable)
			[3829]  = 21000,  [3358]  = 2500, [3819] = 3500, -- Frost Oil (profitable)
			[13423] = 5000,   [13422] = 9500, [3372] = 400,  -- Stonescale Oil (loss)
			[7082]  = 500000, [7080]  = 200000,              -- Transmute: Water to Air (shared transmute)
			[7076]  = 480000, [7078]  = 200000,              -- Transmute: Fire to Earth (shared transmute)
		})
		M.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 5, defaultBatch = 1 }, econ5)
		M.AddRecipe(10561, econ5, { targetQty = 10 })
		M.AddRecipe(3829,  econ5, { targetQty = 20 })
		M.AddRecipe(13423, econ5, { targetQty = 20 })
		_G.MerchantMasterLedgerDB.inventory[econ5 .. "-Forever-P5Hero"] = {
			econ = econ5, updatedAt = FIXED_NOW,
			bags = { [3829] = 18, [13423] = 18 }, -- both BELOW_MIN (shortfall=2 < effMin=5)
		}
		Inv._canonCache = nil
		Inv.version = (Inv.version or 1) + 1

		-- LIST-058(a): bypassMin = true queues profitable BELOW_MIN (#3829) while preserving SKIP_LOSS (#13423) and onCooldown
		local resLossMin = M.QueueRestocks(econ5, { itemID = 13423, bypassMin = true, skipSync = true })
		check(resLossMin.queued == 0 and resLossMin.skippedLoss == 1,
			"LIST-058a: bypassMin preserves SKIP_LOSS guard on unprofitable BELOW_MIN row")
		local resOkMin = M.QueueRestocks(econ5, { itemID = 3829, bypassMin = true, skipSync = true })
		check(resOkMin.queued == 1 and resOkMin.added == 1 and M.GetQueuedQty(3829, nil, econ5) == 2,
			"LIST-058a: bypassMin queues profitable BELOW_MIN row (#3829)")

		local prevGetCD5 = ns.GetRecipeCooldownInfo
		ns.GetRecipeCooldownInfo = function(rec)
			if rec and (rec.outputItemID == 7082 or rec.outputItemID == 7076) then
				return {
					nominalSeconds = 82800,
					sharedGroup = "alchemy_transmute",
					windowLabel = "23h",
					onCooldown = false,
					remainingSeconds = 0,
				}
			end
			if prevGetCD5 then return prevGetCD5(rec) end
			return nil
		end
		M.AddRecipe(7082, econ5, { targetQty = 3 })
		M.AddRecipe(7076, econ5, { targetQty = 3 })
		M.Invalidate(econ5)

		-- LIST-058(c): Shared-CD contention in BuildSnapshot marks second transmute cdBlocked & excludes from restockCount
		local snapCD5 = M.BuildSnapshot(econ5, { now = FIXED_NOW, force = true })
		local r7082 = snapCD5.byItemID[7082]
		local r7076 = snapCD5.byItemID[7076]
		local blockedN = (r7082 and r7082.cdBlocked and 1 or 0) + (r7076 and r7076.cdBlocked and 1 or 0)
		check(blockedN == 1, "LIST-058c: Exactly 1 of 2 shared-CD RESTOCK recipes is marked cdBlocked in BuildSnapshot (got " .. tostring(blockedN) .. ")")
		check(snapCD5.summary.restockCount == 2,
			"LIST-058c: summary.restockCount counts #10561 + 1 shared-CD transmute (excluding cdBlocked sibling, got " .. tostring(snapCD5.summary.restockCount) .. ")")
		local readyRank = SB._H.statusSortRank(SB._view, snapCD5.byItemID[10561])
		local blockedRow = (r7082 and r7082.cdBlocked) and r7082 or r7076
		local blockedRank = SB._H.statusSortRank(SB._view, blockedRow)
		check(readyRank > blockedRank,
			string.format("LIST-058c: CD_BLOCKED ranks strictly below ready RESTOCK (%d > %d)", readyRank, blockedRank))

		-- LIST-057: addModal height >= 466, picker row nameFs/metaFs TOPRIGHT/BOTTOMRIGHT, controlCard summaryFs BOTTOMRIGHT
		if not app.panel:IsShown() then app.togglePanel("stock_book") else app.setTab("stock_book") end
		local view5 = app.ui.stockBookView
		local uiCtx5 = { econInfo = { effectiveKey = econ5 }, search = "" }
		SB.Layout(960, 620)
		SB.Refresh(uiCtx5)
		check(view5.addModal:GetHeight() >= 466,
			"LIST-057: addModal height >= 466px so 10x34px listArea fits without clipping (got " .. tostring(view5.addModal:GetHeight()) .. ")")
		local pr1 = view5.addModal.rows[1]
		local nameHasRightOnly, metaHasRightOnly = false, false
		for _, pt in ipairs(pr1.nameFs._points or {}) do
			if pt[1] == "RIGHT" then nameHasRightOnly = true end
		end
		for _, pt in ipairs(pr1.metaFs._points or {}) do
			if pt[1] == "RIGHT" then metaHasRightOnly = true end
		end
		check(not nameHasRightOnly and not metaHasRightOnly,
			"LIST-057: addModal picker nameFs/metaFs avoid vertical-center RIGHT anchor collisions")
		SB._H.setFeedback(view5, "Test feedback", "info", false)
		local sumHasRightOnly = false
		for _, pt in ipairs(view5.controlCard.summaryFs._points or {}) do
			if pt[1] == "RIGHT" then sumHasRightOnly = true end
		end
		check(not sumHasRightOnly, "LIST-057: controlCard.summaryFs uses BOTTOMRIGHT anchor when feedback is shown")
		SB._H.setFeedback(view5, "", "info", false)
		sumHasRightOnly = false
		for _, pt in ipairs(view5.controlCard.summaryFs._points or {}) do
			if pt[1] == "RIGHT" then sumHasRightOnly = true end
		end
		check(not sumHasRightOnly, "LIST-057: controlCard.summaryFs uses BOTTOMRIGHT anchor when feedback is hidden")

		-- LIST-058(b): Restock All counts queuedQty ~= desiredQty and prunable entries; formatQueueFeedback reports res.pruned
		_G.MerchantMasterDB.craftOrderQueue = {
			{ spellID = snapCD5.byItemID[10561].spellID, outputItemID = 10561, qty = 4, source = "stock_book", econ = econ5 }, -- mismatched qty (4 ~= 10)
			{ spellID = 999999, outputItemID = 999999, qty = 2, source = "stock_book", econ = econ5 }, -- prunable stale entry
		}
		SB.Refresh(uiCtx5)
		local raTxt = view5.controlCard.restockAllBtn:GetText() or ""
		check(raTxt == "Restock All (3)" and view5.controlCard.restockAllBtn:IsEnabled(),
			"LIST-058b: Restock All enables and counts mismatched qty + unqueued ready + prunable entry (got '" .. raTxt .. "')")
		-- Shared-CD sibling already queued externally must not mark unforced stock_book entry as prunable (no infinite no-op Restock All)
		_G.MerchantMasterDB.craftOrderQueue = {
			{ spellID = snapCD5.byItemID[10561].spellID, outputItemID = 10561, qty = 10, source = "stock_book", econ = econ5 },
			{ spellID = r7082.spellID, outputItemID = 7082, qty = 1, source = "stock_book", econ = econ5 },
			{ spellID = r7076.spellID, outputItemID = 7076, qty = 1, source = "crafter", econ = econ5 },
		}
		SB.Refresh(uiCtx5)
		local raCdTxt = view5.controlCard.restockAllBtn:GetText() or ""
		check(raCdTxt == "Restock All (0)" and not view5.controlCard.restockAllBtn:IsEnabled(),
			"LIST-058b: cdBlocked unforced stock_book entry is not counted as prunable when M.QueueRestocks retains it (got '" .. raCdTxt .. "')")
		local fbPruneMsg = SB._H.formatQueueFeedback({ queued = 0, pruned = 2 })
		check(fbPruneMsg:find("Pruned 2", 1, true) ~= nil,
			"LIST-058b: formatQueueFeedback includes res.pruned count (got '" .. tostring(fbPruneMsg) .. "')")

		-- LIST-058(d): Focused targetEdit preserved across background SB.Refresh + ClearFocus on hideTargetEdit
		local visRow10561 = nil
		for i = 1, #view5.tableCard.rows do
			local rw = view5.tableCard.rows[i]
			if rw:IsShown() and rw._row and rw._row.itemID == 10561 then visRow10561 = rw; break end
		end
		check(visRow10561 ~= nil, "LIST-058d: Found visible row #10561")
		if visRow10561 then
			visRow10561.valBtn:Click("LeftButton")
			local eb = view5.tableCard.targetEdit
			local clearCount = 0
			local prevCF = eb.ClearFocus
			eb.ClearFocus = function(self) clearCount = clearCount + 1; if prevCF then return prevCF(self) end end
			eb.HasFocus = function() return true end
			eb:SetText("77")
			SB.Refresh(uiCtx5)
			check(eb:IsShown() and eb._itemID == 10561 and eb:GetText() == "77",
				"LIST-058d: Background SB.Refresh preserves focused targetEdit text and itemID")
			SB._H.hideTargetEdit(view5)
			check(not eb:IsShown() and eb._itemID == nil and clearCount >= 1,
				"LIST-058d: H.hideTargetEdit clears _itemID, calls ClearFocus(), and hides targetEdit")
			eb.ClearFocus = prevCF
			eb.HasFocus = nil
		end

		-- LIST-058(e): showTargetMakeTooltip shows governing trigger source + Add Modal counts craftables from view._snapshot
		local gt5 = _G.GameTooltip
		if gt5 then
			gt5._lines = {}
			SB._H.showTargetMakeTooltip(view5, { targetQty = 10, totalStock = 8, rawShortfall = 2, effMin = 4, minRestock = 4, batchStep = 1, recipeYield = 1, toMake = 0, craftsNeeded = 0 }, { minRestockPct = 25, minRestockQty = 1 })
			local sawOverride = false
			for _, ln in ipairs(gt5._lines or {}) do
				local txt = type(ln) == "table" and tostring(ln.left or "") or tostring(ln or "")
				if txt:find("per-item override", 1, true) then sawOverride = true end
			end
			check(sawOverride, "LIST-058e: showTargetMakeTooltip displays 'per-item override' when r.minRestock is set")
		end
		M.GetStore(econ5).items[888888] = { itemID = 888888, targetQty = 5 } -- raw non-craftable entry
		SB._R.paintPickerRowsOnly(view5)
		local modalCountTxt = view5.addModal.countFs:GetText() or ""
		check(modalCountTxt == format("%d recipes in Stock Book", #view5._snapshot.rows),
			"LIST-058e: Add Modal countFs counts craftable snapshot rows instead of raw bookItems (got '" .. modalCountTxt .. "')")

		ns.GetRecipeCooldownInfo = prevGetCD5
		SB.CloseModals()
		resetState(econ5)
	end

	resetState(econ)
	resetState(neutralEcon)
end

print(string.format("Stock Book suite: PASSED (%d assertions)", assertions))
