-- MerchantMaster StockBookModel.lua
-- Pure data, inventory split, rolling 30d adaptive suggestion, live craft margin,
-- and idempotent crafting-queue engine for the AH Stock Book view.
-- Pure ASCII, Lua 5.1 safe, secret-value safe.

local _, ns = ...
ns = ns or {}

local M = ns.StockBookModel or {}
ns.StockBookModel = M

M.AH_FEE_RATE = 0.05
M.NET_MULTIPLIER = 0.95
M.DEPOSIT_RATE_8H = 0.20
M.LONG_CD_SECONDS = 82800
M._mutationRev = M._mutationRev or 0
M._itemListRev = M._itemListRev or 0
M._cache = M._cache or {}
M._qrCache = M._qrCache or {}
M._pickerPriceCache = M._pickerPriceCache or {}

M.DEFAULTS = {
	upkeepHours = 8,
	skipUnprofitable = true,
	minRestockPct = 25,
	minRestockQty = 1,
	defaultBatch = 1,
}

M.STATUS = {
	RESTOCK = "RESTOCK",
	STOCKED = "STOCKED",
	BELOW_MIN = "BELOW_MIN",
	SKIP_LOSS = "SKIP_LOSS",
	NO_PRICE = "NO_PRICE",
}

local STATUS_RANK = {
	RESTOCK = 1,
	ON_CD = 2,
	CD_BLOCKED = 2,
	SKIP_LOSS = 3,
	BELOW_MIN = 4,
	NO_PRICE = 5,
	STOCKED = 6,
}

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local strlower = string.lower
local tsort, tremove, tconcat = table.sort, table.remove, table.concat
local pcall, pairs = pcall, pairs

local H = {}

---------------------------------------------------------------------------------------------------
-- 1. Safety & Primitive Helpers
---------------------------------------------------------------------------------------------------
function H.isSecret(v)
	if _G.issecretvalue then
		local ok, r = pcall(_G.issecretvalue, v)
		if ok and r then return true end
	end
	if type(v) == "table" and _G.issecrettable then
		local ok, r = pcall(_G.issecrettable, v)
		if ok and r then return true end
	end
	return false
end

function H.safeNum(v, fallback)
	if H.isSecret(v) then return fallback end
	local n = tonumber(v)
	if not n or n ~= n or n == math.huge or n == -math.huge then return fallback end
	return n
end

function H.posNum(v)
	local n = H.safeNum(v, nil)
	if not n or n <= 0 then return nil end
	return n
end

function H.nonnegNum(v)
	local n = H.safeNum(v, nil)
	if not n or n < 0 then return nil end
	return n
end

function H.posInt(v)
	local n = H.safeNum(v, nil)
	if not n or n <= 0 then return nil end
	local r = floor(n + 0.5)
	if r < 1 then return nil end
	return r
end

function H.nonNegInt(v)
	local n = H.safeNum(v, nil)
	if not n or n < 0 then return nil end
	if n == 0 then return 0 end
	local r = floor(n + 0.5)
	if r < 1 then return nil end
	return r
end

function H.clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

function H.cleanZero(n)
	if n == nil then return nil end
	if n == 0 or abs(n) < 1e-9 then return 0 end
	return n
end

function H.ceilClean(x)
	local f = floor(x)
	if (x - f) <= 1e-9 then return f end
	return ceil(x)
end

function H.trim(raw)
	if H.isSecret(raw) or type(raw) ~= "string" then return "" end
	return (raw:match("^%s*(.-)%s*$")) or ""
end

function H.nowSec(override)
	local ov = H.posNum(override)
	if ov then return floor(ov) end
	local Store = ns.Analytics and ns.Analytics.Store
	if Store and type(Store.Now) == "function" then
		local ok, t = pcall(Store.Now)
		local nt = ok and H.posNum(t) or nil
		if nt then return floor(nt) end
	end
	if type(_G.time) == "function" then
		local ok, t = pcall(_G.time)
		local nt = ok and H.posNum(t) or nil
		if nt then return floor(nt) end
	end
	if os and type(os.time) == "function" then
		return floor(H.safeNum(os.time(), 0) or 0)
	end
	return 0
end

function H.isEconArg(v)
	if H.isSecret(v) or type(v) ~= "string" or v == "" then return false end
	if tonumber(v) ~= nil then return false end
	return true
end

function H.detectActiveEcon()
	if type(ns.DetectActiveEconomy) == "function" then
		local ok, e = pcall(ns.DetectActiveEconomy)
		if ok and not H.isSecret(e) and type(e) == "string" and e ~= "" then
			return e
		end
	end
	return nil
end

function H.getSelectedPriceEcon()
	if type(ns.CurrentEconomyInfo) == "function" then
		local ok, info = pcall(ns.CurrentEconomyInfo)
		if ok and type(info) == "table" and not H.isSecret(info) then
			local eff = info.effectiveKey
			if not H.isSecret(eff) and type(eff) == "string" and eff ~= "" and eff ~= "auto" then
				return eff
			end
		end
	end
	return H.detectActiveEcon()
end

function H.isNeutralEcon(econKey)
	if H.isSecret(econKey) or type(econKey) ~= "string" or econKey == "" then
		return false
	end
	local low = strlower(econKey)
	return low == "neutral" or low:sub(-8) == ":neutral" or low:sub(-8) == "-neutral"
end

function H.getAHCut(econKey)
	local econ = (not H.isSecret(econKey) and type(econKey) == "string" and econKey ~= "" and econKey ~= "auto")
		and econKey or nil
	if econ and H.isNeutralEcon(econ) then
		return 0.15
	end
	if type(ns.GetDynamicAHCut) == "function" then
		local ok, cut = pcall(ns.GetDynamicAHCut, econ)
		local n = ok and H.safeNum(cut, nil) or nil
		if n and n > 0 and n < 0.99 then
			return n
		end
	end
	local resolved = econ or H.resolveEcon(nil)
	if H.isNeutralEcon(resolved) then
		return 0.15
	end
	return M.AH_FEE_RATE
end

function H.resolveReagents(rec)
	if type(rec) ~= "table" or H.isSecret(rec) then return nil end
	if type(ns.ResolveRecipeReagents) == "function" then
		local ok, res = pcall(ns.ResolveRecipeReagents, rec)
		if ok and type(res) == "table" and not H.isSecret(res) and #res > 0 then
			return res
		end
	end
	local raw = rec.reagents
	if type(raw) == "table" and not H.isSecret(raw) and #raw > 0 then
		return raw
	end
	return nil
end

function H.resolveEcon(econOverride)
	if not H.isSecret(econOverride) and type(econOverride) == "string" and econOverride ~= "" and econOverride ~= "auto" then
		return econOverride
	end
	if type(ns.ResolveEconKey) == "function" then
		local ok, ek = pcall(ns.ResolveEconKey, econOverride)
		if ok and not H.isSecret(ek) and type(ek) == "string" and ek ~= "" then
			return ek
		end
	end
	if type(ns.CurrentEconomyInfo) == "function" then
		local ok, info = pcall(ns.CurrentEconomyInfo)
		if ok and type(info) == "table" and not H.isSecret(info) then
			local ek = info.effectiveKey or info.key
			if not H.isSecret(ek) and type(ek) == "string" and ek ~= "" then
				return ek
			end
		end
	end
	local active = H.detectActiveEcon()
	if active then
		return active
	end
	local Store = ns.Analytics and ns.Analytics.Store
	if Store and type(Store.CurrentCharAndEcon) == "function" then
		local ok, _, e = pcall(Store.CurrentCharAndEcon)
		if ok and not H.isSecret(e) and type(e) == "string" and e ~= "" then
			return e
		end
	end
	local db = _G.MerchantMasterDB
	if type(db) == "table" and not H.isSecret(db.activeEconomy) and type(db.activeEconomy) == "string" and db.activeEconomy ~= "" then
		return db.activeEconomy
	end
	return "Normal-Horde"
end

function H.tableSig(tbl)
	if type(tbl) ~= "table" or H.isSecret(tbl) then return "" end
	local keys = {}
	for k, v in pairs(tbl) do
		if not H.isSecret(k) and not H.isSecret(v) and v ~= nil and v ~= false then
			keys[#keys + 1] = tostring(k) .. "=" .. tostring(v)
		end
	end
	if #keys == 0 then return "" end
	if #keys > 1 then tsort(keys) end
	return tconcat(keys, ",")
end

function H.queueSig(queue)
	if type(queue) ~= "table" or #queue == 0 then return "0" end
	local parts = { tostring(#queue) }
	for i = 1, #queue do
		local q = queue[i]
		if type(q) == "table" and not H.isSecret(q) then
			parts[#parts + 1] = tostring(H.posInt(q.spellID) or 0)
				.. ":" .. tostring(H.posInt(q.outputItemID or q.itemID) or 0)
				.. ":" .. tostring(floor((H.safeNum(q.qty, 0) or 0) + 0.5))
				.. ":" .. tostring((not H.isSecret(q.source) and type(q.source) == "string") and q.source or "")
				.. ":" .. tostring((not H.isSecret(q.econ) and type(q.econ) == "string") and q.econ or "")
				.. ":" .. ((not H.isSecret(q.forced) and q.forced == true) and "1" or "0")
		end
	end
	return tconcat(parts, ";")
end

function H.matchesSearch(text, query)
	if H.isSecret(query) then return false end
	local q = H.trim(query)
	if q == "" then return true end
	if H.isSecret(text) or type(text) ~= "string" then return false end
	local hay = strlower(text)
	local qLow = strlower(q)
	for tok in qLow:gmatch("%S+") do
		if hay:find(tok, 1, true) == nil then
			return false
		end
	end
	return true
end

M.MatchesSearch = H.matchesSearch

function H.profLabel(prof)
	if H.isSecret(prof) or type(prof) ~= "string" or prof == "" then return "" end
	local mpProfs = ns.MP and ns.MP.PROFESSIONS
	if type(mpProfs) == "table" and type(mpProfs[prof]) == "table" then
		local lbl = mpProfs[prof].short or mpProfs[prof].name
		if not H.isSecret(lbl) and type(lbl) == "string" and lbl ~= "" then
			return lbl
		end
	end
	return prof:sub(1, 1):upper() .. prof:sub(2)
end

function H.itemMeta(itemID, rec)
	local id = H.posInt(itemID)
	if not id then return "Item #0", ns.QUESTION_ICON or 134400, 1 end
	local name, icon, quality

	if type(rec) == "table" and not H.isSecret(rec) then
		if not H.isSecret(rec.name) and type(rec.name) == "string" and rec.name ~= "" then
			name = rec.name
		end
	end

	local d = ns.ITEMS_BY_ID and ns.ITEMS_BY_ID[id]
	if type(d) == "table" and not H.isSecret(d) then
		if not name and not H.isSecret(d.name) and type(d.name) == "string" and d.name ~= "" then name = d.name end
		if not icon and not H.isSecret(d.icon) and d.icon ~= nil then icon = d.icon end
		local q = H.nonnegNum(d.quality)
		if q ~= nil then quality = floor(q) end
	end

	if (not name or not icon or quality == nil) and ns.ITEMS and type(ns.ITEMS[id]) == "table" and not H.isSecret(ns.ITEMS[id]) then
		local md = ns.ITEMS[id]
		if not name and not H.isSecret(md.name) and type(md.name) == "string" and md.name ~= "" then name = md.name end
		if not icon and not H.isSecret(md.icon) and md.icon ~= nil then icon = md.icon end
		if quality == nil then
			local q = H.nonnegNum(md.quality)
			if q ~= nil then quality = floor(q) end
		end
	end

	if not name or not icon or quality == nil then
		local getInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
		if type(getInfo) == "function" then
			local ok, giName, _, giQ, _, _, _, _, _, _, giIcon = pcall(getInfo, id)
			if ok then
				if not name and not H.isSecret(giName) and type(giName) == "string" and giName ~= "" then name = giName end
				if not icon and not H.isSecret(giIcon) and giIcon ~= nil then icon = giIcon end
				if quality == nil then
					local q = H.nonnegNum(giQ)
					if q ~= nil then quality = floor(q) end
				end
			end
		end
	end

	if not name and type(ns.ItemName) == "function" then
		local ok, n = pcall(ns.ItemName, id)
		if ok and not H.isSecret(n) and type(n) == "string" and n ~= "" then name = n end
	end
	if not icon and type(ns.ItemIcon) == "function" then
		local ok, ic = pcall(ns.ItemIcon, id)
		if ok and not H.isSecret(ic) and ic ~= nil then icon = ic end
	end
	if not icon and ns.Analytics and ns.Analytics.Model and type(ns.Analytics.Model.ItemIcon) == "function" then
		local ok, ic = pcall(ns.Analytics.Model.ItemIcon, id)
		if ok and not H.isSecret(ic) and ic ~= nil then icon = ic end
	end

	return name or ("Item #" .. tostring(id)), icon or ns.QUESTION_ICON or 134400, quality or 1
end

function H.getProfMap(opts)
	if type(opts) == "table" and type(opts.profMap) == "table" and not H.isSecret(opts.profMap) then
		return opts.profMap
	end
	if type(ns.GetPlayerProfessions) == "function" then
		local ok, pm = pcall(ns.GetPlayerProfessions)
		if ok and type(pm) == "table" and not H.isSecret(pm) then
			return pm
		end
	end
	return {}
end

function H.getLiveCharProfMap(opts, profMap)
	if type(opts) == "table" and type(opts.liveProfMap) == "table" and not H.isSecret(opts.liveProfMap) then
		return opts.liveProfMap
	end
	if type(ns.GetLivePlayerProfessions) == "function" then
		local ok, lp = pcall(ns.GetLivePlayerProfessions)
		if ok and type(lp) == "table" and not H.isSecret(lp) and next(lp) ~= nil then
			return lp
		end
	end
	if type(profMap) == "table" and not H.isSecret(profMap) and next(profMap) ~= nil then
		return profMap
	end
	return nil
end

function H.isRowThisChar(rec, liveCharProfMap, isKnown)
	if type(rec) ~= "table" then return false end
	if rec.anyChar == true then return true end
	if type(liveCharProfMap) == "table" and next(liveCharProfMap) ~= nil then
		local p = rec.prof
		if not H.isSecret(p) and type(p) == "string" and p ~= "" then
			local v = liveCharProfMap[p]
			return (v ~= nil and v ~= false)
		end
		return false
	end
	return (isKnown == true)
end

function H.getSubCraftMode()
	local db = _G.MerchantMasterDB
	if type(db) == "table" and not H.isSecret(db) then
		local m = db.subCraftMode
		if m == "smart" or m == "all_sub" or m == "buy_only" then
			return m
		end
	end
	return "smart"
end

function H.getEvalBank(econ)
	local app = ns.app
	if type(app) ~= "table" or type(app.getUIPriceBank) ~= "function" then
		return nil
	end
	if type(econ) ~= "string" or econ == "" then
		return nil
	end
	if type(ns.CurrentEconomyInfo) ~= "function" then
		return nil
	end
	local okI, info = pcall(ns.CurrentEconomyInfo)
	if not okI or type(info) ~= "table" or H.isSecret(info) then
		return nil
	end
	local eff = info.effectiveKey
	if H.isSecret(eff) or type(eff) ~= "string" or eff == "" or eff ~= econ then
		return nil
	end
	local okB, bank = pcall(app.getUIPriceBank)
	if okB and type(bank) == "table" and not H.isSecret(bank) then
		return bank
	end
	return nil
end

function H.withEval(econ, fn, ...)
	local didBegin = false
	if type(ns.BeginEval) == "function" then
		local okB = pcall(ns.BeginEval, H.getEvalBank(econ))
		if okB then didBegin = true end
	end
	local ok, r1, r2, r3 = pcall(fn, ...)
	if didBegin and type(ns.EndEval) == "function" then
		pcall(ns.EndEval)
	end
	if not ok then
		error(r1, 0)
	end
	return r1, r2, r3
end

---------------------------------------------------------------------------------------------------
-- 2. Craftable-Only Recipe Validation & Resolution
---------------------------------------------------------------------------------------------------
function H.isItemSellableFast(itemID, staticSell)
	local id = H.posInt(itemID)
	if not id then return false end
	if type(ns.IsItemSellable) == "function" then
		local okS, sell = pcall(ns.IsItemSellable, id, staticSell, false)
		if okS and not H.isSecret(sell) then
			return sell ~= false
		end
	end
	if staticSell == false then return false end
	if type(ns.ITEM_BOP) == "table" and ns.ITEM_BOP[id] == true then return false end
	return true
end

function H.isCraftableRecipe(rec)
	if type(rec) ~= "table" or H.isSecret(rec) then return false end
	local outID = H.posInt(rec.outputItemID)
	if not outID then return false end
	if rec.isEnchant == true or rec.ench == true then return false end
	local staticSell = (rec.sellable ~= false) and (rec.bop ~= true)
	if not H.isItemSellableFast(outID, staticSell) then return false end
	local prof = rec.prof
	if prof == "gather" then return false end
	if rec.source == "gather" or rec.acqType == "gather" then return false end
	if type(ns.GetRecipeSourceBucket) == "function" then
		local okB, bucket = pcall(ns.GetRecipeSourceBucket, rec)
		if okB and bucket == "gather" then return false end
	end
	if rec.numMade ~= nil then
		local nm = H.safeNum(rec.numMade, nil)
		if not nm or nm < 1 then return false end
	end
	local reagents = H.resolveReagents(rec)
	if type(reagents) ~= "table" or #reagents == 0 then return false end
	return true
end

M.IsCraftableRecipe = H.isCraftableRecipe

function H.ensureSpellIndex()
	local src = ns.RECIPES
	local n = (type(src) == "table") and #src or 0
	if M._spellIndexSrc == src and M._spellIndexLen == n and type(M._spellIndex) == "table" then
		return M._spellIndex
	end
	local idx = {}
	if type(src) == "table" then
		for i = 1, n do
			local rec = src[i]
			if type(rec) == "table" then
				local sp = H.posInt(rec.spellID)
				if sp and not idx[sp] then
					idx[sp] = rec
				end
			end
		end
	end
	M._spellIndexSrc = src
	M._spellIndexLen = n
	M._spellIndex = idx
	return idx
end

function H.ensureOutputIndex()
	local src = ns.RECIPES
	local n = (type(src) == "table") and #src or 0
	local bySp = ns.RECIPES_BY_SPELL
	if M._outputIndexSrc == src and M._outputIndexLen == n
		and M._outputIndexBySpell == bySp and type(M._outputIndex) == "table" then
		return M._outputIndex
	end
	local idx = {}
	local seen = {}
	local function addRec(rec)
		if type(rec) ~= "table" or seen[rec] then return end
		local oid = H.posInt(rec.outputItemID)
		if not oid then return end
		seen[rec] = true
		local bucket = idx[oid]
		if not bucket then
			bucket = {}
			idx[oid] = bucket
		end
		bucket[#bucket + 1] = rec
	end
	if type(src) == "table" then
		for i = 1, n do
			addRec(src[i])
		end
	end
	if type(bySp) == "table" then
		for _, rec in pairs(bySp) do
			addRec(rec)
		end
	end
	M._outputIndexSrc = src
	M._outputIndexLen = n
	M._outputIndexBySpell = bySp
	M._outputIndex = idx
	return idx
end

function H.findRecipeBySpell(spellID, profMap)
	local sp = H.posInt(spellID)
	if not sp then return nil end
	if type(ns.RECIPES_BY_SPELL) == "table" then
		local r = ns.RECIPES_BY_SPELL[sp]
		if type(r) == "table" then return r end
	end
	local idx = H.ensureSpellIndex()
	if idx[sp] then return idx[sp] end
	if type(ns.ResolveCraftingOrderRecipe) == "function" then
		local ok, rec = pcall(ns.ResolveCraftingOrderRecipe, { spellID = sp }, profMap, false)
		if ok and type(rec) == "table" then return rec end
	end
	return nil
end

function H.recipeCandidateScore(rec, profMap)
	local score = H.safeNum(rec.skill, 1) or 1
	if type(profMap) == "table" and rec.prof and profMap[rec.prof] then
		score = score - 5000
	end
	if rec.source == "trainer" or rec.acqType == "trainer" then
		score = score - 500
	end
	if (H.safeNum(rec.cd, 0) or 0) >= 60 then
		score = score + 2000
	end
	return score
end

function H.resolveRecipe(itemID, spellID, profMap)
	local id = H.posInt(itemID)
	local sp = H.posInt(spellID)

	if sp then
		local bySp = H.findRecipeBySpell(sp, profMap)
		if bySp and H.isCraftableRecipe(bySp) then
			if not id or H.posInt(bySp.outputItemID) == id then
				return bySp
			end
		end
	end

	if id then
		if type(ns.SelectBestRecipeForItem) == "function" then
			local ok, best = pcall(ns.SelectBestRecipeForItem, id, nil, profMap)
			if ok and best and H.isCraftableRecipe(best) then
				return best
			end
		end

		local bestRec, bestScore = nil, 999999999
		local outList = (type(ns.RECIPES_BY_OUTPUT) == "table") and ns.RECIPES_BY_OUTPUT[id] or nil
		if type(outList) == "table" then
			for i = 1, #outList do
				local cand = outList[i]
				if H.isCraftableRecipe(cand) then
					local sc = H.recipeCandidateScore(cand, profMap)
					if sc < bestScore then
						bestRec, bestScore = cand, sc
					end
				end
			end
		end
		if bestRec then return bestRec end

		local idxList = H.ensureOutputIndex()[id]
		if type(idxList) == "table" then
			for i = 1, #idxList do
				local cand = idxList[i]
				if H.isCraftableRecipe(cand) then
					local sc = H.recipeCandidateScore(cand, profMap)
					if sc < bestScore then
						bestRec, bestScore = cand, sc
					end
				end
			end
		end
		if bestRec then return bestRec end
	end

	return nil
end

M.ResolveRecipe = H.resolveRecipe

function H.isRecipeKnown(rec, profMap)
	if not rec then return false end
	if type(ns.IsRecipeKnown) == "function" then
		local ok, known = pcall(ns.IsRecipeKnown, rec)
		if ok then return known == true end
		return false
	end
	if type(profMap) == "table" and rec.prof and profMap[rec.prof] then
		local sk = H.safeNum(profMap[rec.prof], 0) or 0
		local req = H.safeNum(rec.skill, 1) or 1
		if sk >= req and (rec.source == "trainer" or rec.acqType == "trainer") then
			return true
		end
	end
	return false
end

function H.formatCooldownRem(remSec)
	local s = max(0, floor((H.safeNum(remSec, 0) or 0) + 0.5))
	if s <= 0 then return nil end
	if s >= 3600 then
		local h = floor(s / 3600)
		local m = floor((s % 3600) / 60)
		if m > 0 then return format("%dh %dm", h, m) end
		return format("%dh", h)
	elseif s >= 60 then
		return format("%dm", floor(s / 60))
	end
	return format("%ds", s)
end

function H.normalizeCDWindowLabel(winLbl, rawCd)
	if not H.isSecret(winLbl) and type(winLbl) == "string" then
		local trimmed = H.trim(winLbl)
		if trimmed ~= "" and strlower(trimmed) ~= "cd" then
			return trimmed
		end
	end
	local sec = H.posNum(rawCd)
	if sec and sec >= 3600 then
		return format("%dh", floor(sec / 3600 + 0.5))
	end
	return nil
end

function H.getCooldownGuard(rec)
	if type(rec) ~= "table" then return false, nil, nil, false, 0, nil end
	if type(ns.GetRecipeCooldownInfo) == "function" then
		local ok, info = pcall(ns.GetRecipeCooldownInfo, rec)
		if ok and type(info) == "table" and not H.isSecret(info) then
			local nom = H.safeNum(info.nominalSeconds or info.baseSeconds, 0) or 0
			local grp = (not H.isSecret(info.sharedGroup) and type(info.sharedGroup) == "string" and info.sharedGroup ~= "") and info.sharedGroup or nil
			local isLong = (nom >= M.LONG_CD_SECONDS)
			local winLbl = H.normalizeCDWindowLabel(info.windowLabel, nom)
			local remSec = H.posNum(info.remainingSeconds) or 0
			local onCD = (info.onCooldown == true) or (remSec > 0)
			local remLbl = nil
			if onCD then
				if not H.isSecret(info.remainingLabel) and type(info.remainingLabel) == "string" and info.remainingLabel ~= "" then
					remLbl = info.remainingLabel
				elseif remSec > 0 then
					remLbl = H.formatCooldownRem(remSec)
				end
			end
			return isLong, grp, winLbl, onCD, onCD and remSec or 0, remLbl
		end
	end
	local rawCd = H.safeNum(rec.cd or rec.cooldown, 0) or 0
	local isLong = (rawCd >= M.LONG_CD_SECONDS)
	local grp = nil
	if type(ns.GetRecipeCooldownGroup) == "function" then
		local okG, g = pcall(ns.GetRecipeCooldownGroup, rec)
		if okG and not H.isSecret(g) and type(g) == "string" and g ~= "" then
			grp = g
		end
	end
	local winLbl = isLong and H.normalizeCDWindowLabel(nil, rawCd) or nil
	local onCD, remSec, remLbl = false, 0, nil
	if isLong and type(ns.GetPlayerRecipeCooldownRemaining) == "function" then
		local okR, rem = pcall(ns.GetPlayerRecipeCooldownRemaining, rec)
		local nRem = okR and H.posNum(rem) or nil
		if nRem then
			onCD = true
			remSec = nRem
			remLbl = H.formatCooldownRem(nRem)
		end
	end
	return isLong, grp, winLbl, onCD, remSec, remLbl
end

---------------------------------------------------------------------------------------------------
-- 3. SavedVariables Store & Settings
---------------------------------------------------------------------------------------------------
function H.getItemEntry(st, id)
	if type(st) ~= "table" or type(st.items) ~= "table" or not id then return nil end
	local strKey = tostring(id)
	local entry = st.items[id]
	if type(entry) == "table" then
		if st.items[strKey] ~= nil then
			st.items[strKey] = nil
		end
		return entry
	end
	local legacy = st.items[strKey]
	if type(legacy) == "table" then
		st.items[id] = legacy
		st.items[strKey] = nil
		return legacy
	end
	return nil
end

function M.GetStore(econKey)
	local econ = H.resolveEcon(econKey)
	if type(_G.MerchantMasterDB) ~= "table" then
		_G.MerchantMasterDB = {}
	end
	local db = _G.MerchantMasterDB
	if type(db.stockBook) ~= "table" then
		db.stockBook = {}
	end
	if type(db.stockBook[econ]) ~= "table" then
		db.stockBook[econ] = {}
	end
	local st = db.stockBook[econ]
	if type(st.settings) ~= "table" then
		st.settings = {}
	end
	local s = st.settings
	local uh = H.posNum(s.upkeepHours)
	s.upkeepHours = uh and H.clamp(uh, 1, 168) or M.DEFAULTS.upkeepHours
	if s.skipUnprofitable == nil then
		s.skipUnprofitable = M.DEFAULTS.skipUnprofitable
	else
		s.skipUnprofitable = (s.skipUnprofitable == true)
	end
	local pct = H.safeNum(s.minRestockPct, nil)
	s.minRestockPct = (pct ~= nil) and H.clamp(pct, 0, 100) or M.DEFAULTS.minRestockPct
	local mq = H.posInt(s.minRestockQty)
	s.minRestockQty = mq and min(9999, mq) or M.DEFAULTS.minRestockQty
	local dbatch = H.posInt(s.defaultBatch)
	s.defaultBatch = dbatch and min(999, dbatch) or M.DEFAULTS.defaultBatch

	if type(st.items) ~= "table" then
		st.items = {}
	end
	return st, econ
end

function H.invalidateSnapshotOnly(econKey, clearQR)
	if type(econKey) == "string" and econKey ~= "" then
		M._cache[econKey] = nil
		if clearQR then
			M._qrCache[econKey] = nil
		end
	else
		for k in pairs(M._cache) do
			M._cache[k] = nil
		end
		if clearQR then
			for k in pairs(M._qrCache) do
				M._qrCache[k] = nil
			end
		end
	end
end

function M.Invalidate(econKey, reason)
	local hasEcon = (type(econKey) == "string" and econKey ~= "")
	if reason == "ownership" or reason == "cooldown" or reason == "bags" or reason == "queue" then
		H.invalidateSnapshotOnly(hasEcon and econKey or nil, false)
		return
	end
	if reason == "prices" or reason == "item_prices" or reason == "snapshot"
		or reason == "tsm" or reason == "ah_scan" or reason == "rep" then
		H.invalidateSnapshotOnly(hasEcon and econKey or nil, false)
		if hasEcon then
			M._pickerPriceCache[econKey] = nil
		else
			for k in pairs(M._pickerPriceCache) do
				M._pickerPriceCache[k] = nil
			end
		end
		return
	end
	if reason == "skills" or reason == "professions" or reason == "known" then
		H.invalidateSnapshotOnly(hasEcon and econKey or nil, false)
		if hasEcon then
			M._pickerPriceCache[econKey] = nil
		else
			for k in pairs(M._pickerPriceCache) do
				M._pickerPriceCache[k] = nil
			end
		end
		M._candCache = nil
		return
	end
	if hasEcon then
		M._cache[econKey] = nil
		M._qrCache[econKey] = nil
		M._pickerPriceCache[econKey] = nil
	else
		for k in pairs(M._cache) do
			M._cache[k] = nil
		end
		for k in pairs(M._qrCache) do
			M._qrCache[k] = nil
		end
		for k in pairs(M._pickerPriceCache) do
			M._pickerPriceCache[k] = nil
		end
	end
	M._spellIndexSrc = nil
	M._spellIndexLen = nil
	M._spellIndex = nil
	M._outputIndexSrc = nil
	M._outputIndexLen = nil
	M._outputIndexBySpell = nil
	M._outputIndex = nil
	M._candCache = nil
end

---------------------------------------------------------------------------------------------------
-- 4. Pricing, Inventory & Sales Helpers
---------------------------------------------------------------------------------------------------
H._craftOut = H._craftOut or {}
H._histBuf = H._histBuf or {}
H._normOut = H._normOut or {}

function H.normalizeSellPriceC(id, rawSellC, econ)
	if not rawSellC or rawSellC <= 0 then return rawSellC, false end
	local buf = H._histBuf
	local n = 0
	if ns.Pricing and type(ns.Pricing.GetItemSnapshotHist7d) == "function" then
		local okH, h7 = pcall(ns.Pricing.GetItemSnapshotHist7d, id, econ)
		if okH and type(h7) == "table" and not H.isSecret(h7) and type(h7.prices) == "table" and type(h7.startDay) == "number" then
			local refTs = (type(h7.updatedAt) == "number" and h7.updatedAt > 0) and h7.updatedAt or (time and time() or 0)
			local refDay = (refTs > 0) and floor(refTs / 86400) or 0
			local sd = floor(h7.startDay)
			for d = sd, sd + 7 do
				if refDay <= 0 or d < refDay then
					local pv = h7.prices[d]
					if type(pv) == "number" and pv > 0 and pv == pv and n < 16 then
						n = n + 1
						buf[n] = pv
					end
				end
			end
		end
	end
	if n >= 3 then
		-- Insertion sort in-place (zero alloc)
		for i = 2, n do
			local v = buf[i]
			local j = i - 1
			while j >= 1 and buf[j] > v do
				buf[j + 1] = buf[j]
				j = j - 1
			end
			buf[j + 1] = v
		end
		local mid = floor((n + 1) * 0.5)
		local med = (n % 2 == 1) and buf[mid] or ((buf[mid] + buf[mid + 1]) * 0.5)
		local capC = floor(med * 1.50 + 0.5)
		local md = ns.MarketDefense
		if md and type(md.NormalizeSeriesInto) == "function" then
			md.NormalizeSeriesInto(H._normOut, buf, n, false, false)
			local uw = H._normOut.upperWick
			if type(uw) == "number" and uw > 0 and uw < capC then
				capC = floor(uw + 0.5)
			end
		end
		if capC > 0 and rawSellC > capC then
			return capC, true
		end
	elseif ns.Pricing and type(ns.Pricing.GetItemSnapshotLatest) == "function" then
		local okS, sr = pcall(ns.Pricing.GetItemSnapshotLatest, id, econ)
		if okS and type(sr) == "table" and not H.isSecret(sr) and type(sr.historical) == "number" and sr.historical > 0 then
			local capC = floor(sr.historical * 1.50 + 0.5)
			if rawSellC > capC then
				return capC, true
			end
		end
	end
	return rawSellC, false
end

function H.evaluatePricing(id, rec, econ, profMap, subMode, activeEcon, subOverrides)
	local recipeYield = max(1, floor(H.safeNum(rec and rec.numMade, 1) or 1))
	local selectedEcon = H.getSelectedPriceEcon() or activeEcon
	local db = _G.MerchantMasterDB
	local dbOk = (type(db) == "table" and not H.isSecret(db))
	if subOverrides == nil then
		if dbOk and type(db.subCraftOverrides) == "table" and not H.isSecret(db.subCraftOverrides) then
			subOverrides = db.subCraftOverrides
		end
	end

	-- Sell price: canonical price first (respecting isAbsent), else selected-economy market price fallback
	local sellPriceC, sellSource = nil, nil
	local markedAbsent = false
	if type(ns.GetCanonicalItemPrice) == "function" then
		local okC, can = pcall(ns.GetCanonicalItemPrice, id, econ)
		if okC and type(can) == "table" and not H.isSecret(can) then
			if can.isAbsent == true then
				markedAbsent = true
			else
				local cp = H.posNum(can.price)
				if cp then
					sellPriceC = cp
					if not H.isSecret(can.source) and type(can.source) == "string" then
						sellSource = can.source
					end
				end
			end
		end
	end
	if not sellPriceC and not markedAbsent and (selectedEcon == nil or econ == selectedEcon) and type(ns.GetItemMarketPrice) == "function" then
		local okM, p, src = pcall(ns.GetItemMarketPrice, id, econ)
		local np = okM and H.posNum(p) or nil
		if np then
			sellPriceC = np
			if not H.isSecret(src) and type(src) == "string" then
				sellSource = src
			end
		end
	end
	local rawSellPriceC = sellPriceC
	local sellPriceWickCapped = false
	if sellPriceC and sellPriceC > 0 then
		sellPriceC, sellPriceWickCapped = H.normalizeSellPriceC(id, sellPriceC, econ)
	end
	local sellPriceG = sellPriceC and H.cleanZero(sellPriceC / 10000.0) or nil

	-- Craft cost per unit: ComputeSmartCraftCost (already per unit) or sum GetReagentUnitCost / recipeYield
	local craftCostUnitC = nil
	local craftSource = nil
	local usedSubCraft = false
	local reagents = H.resolveReagents(rec)
	if type(reagents) == "table" and #reagents > 0 then
		if type(ns.ComputeSmartCraftCost) == "function" then
			local okS, smartUnit, _, srcTag, _, usedSub = pcall(
				ns.ComputeSmartCraftCost,
				reagents,
				recipeYield,
				id,
				{
					profMap = profMap,
					parentProf = rec.prof,
					subCraftMode = subMode,
					subCraftOverrides = subOverrides,
					economy = econ,
					econOverride = econ,
				}
			)
			if okS then
				local su = H.nonnegNum(smartUnit)
				if su ~= nil then
					craftCostUnitC = su
					if not H.isSecret(srcTag) and type(srcTag) == "string" then
						craftSource = srcTag
					else
						craftSource = "Reagents"
					end
					usedSubCraft = (usedSub == true)
				end
			end
		elseif type(ns.GetReagentUnitCost) == "function" then
			local batchSum = 0
			local complete = true
			for i = 1, #reagents do
				local pair = reagents[i]
				local rid = type(pair) == "table" and H.posInt(pair[1]) or nil
				local rqty = type(pair) == "table" and H.posNum(pair[2]) or nil
				if not rid or not rqty then
					complete = false
					break
				end
				local okR, uCost = pcall(ns.GetReagentUnitCost, rid, econ)
				local nu = okR and H.nonnegNum(uCost) or nil
				if nu == nil then
					complete = false
					break
				end
				batchSum = batchSum + (nu * rqty)
			end
			if complete then
				craftCostUnitC = batchSum / recipeYield
				craftSource = "Reagents"
			end
		end
	end
	-- Track D: Moat tier, leveling-byproduct classification & normalized reagent cost guard
	local cd = ns.CraftDefense
	local moatTier, moatMask, moatLabel = nil, 0, nil
	local isLevelingRisk = false
	local normCraftCostC = nil
	local hasHighMatWick, hasLowMatWick = false, false
	local rawCraftCostUnitC = craftCostUnitC
	if cd then
		if type(cd.GetItemMoatTier) == "function" then
			local mt, mm = cd.GetItemMoatTier(id)
			if mt ~= nil then
				moatTier, moatMask = mt, mm or 0
			elseif type(cd.GetRecipeMoatTier) == "function" and rec then
				local rmt, rmm = cd.GetRecipeMoatTier(rec)
				if rmt ~= nil then moatTier, moatMask = rmt, rmm or 0 end
			end
		elseif type(cd.GetRecipeMoatTier) == "function" and rec then
			local rmt, rmm = cd.GetRecipeMoatTier(rec)
			if rmt ~= nil then moatTier, moatMask = rmt, rmm or 0 end
		end
		if moatTier ~= nil then
			moatLabel = (cd.MOAT_TIER_LABELS and cd.MOAT_TIER_LABELS[moatTier]) or ("M" .. tostring(moatTier))
		end
		if type(cd.ClassifyLevelingByproduct) == "function" then
			local rawLvl, lvlReason = cd.ClassifyLevelingByproduct(id, econ)
			isLevelingRisk = (moatTier == nil or moatTier < 3)
				and rawLvl == true
				and lvlReason ~= "STRUCTURAL_RAW_UPCYCLE"
				and lvlReason ~= "STRUCTURAL_XMUTE"
				and lvlReason ~= "HYBRID_MOAT_OVERRIDE"
		end
		if type(cd.GetNormalizedCraftCost) == "function" then
			local cOut = H._craftOut
			local ncc = cd.GetNormalizedCraftCost(id, econ, {
				role = "mid",
				allowSubCraft = (subMode ~= "buy"),
				rec = rec,
				out = cOut,
			})
			if type(ncc) == "number" and ncc > 0 then
				normCraftCostC = ncc
				hasHighMatWick = (cOut.hasHighWick == true)
				hasLowMatWick = (cOut.hasLowWick == true)
				if craftCostUnitC == nil then
					craftCostUnitC = ncc
					craftSource = craftSource or "Normalized"
				elseif hasLowMatWick and ncc > craftCostUnitC then
					craftCostUnitC = floor(ncc + 0.5)
				elseif (cOut.reagentFlags or 0) % 4 >= 2 and ncc < craftCostUnitC then
					-- Forever 50g vendor cap applied on reagent
					craftCostUnitC = ncc
				end
			end
		end
	end
	local craftCostG = craftCostUnitC and H.cleanZero(craftCostUnitC / 10000.0) or nil
	local craftBatchCostG = craftCostG and H.cleanZero(craftCostG * recipeYield) or nil

	-- 8h AH deposit (durationIdx=2 => 20% faction / 100% neutral vendor sell, prorating 100c floor by max(yield, 20))
	local vendorSellC = 0
	if type(ns.ITEM_VENDOR_SELL) == "table" then
		local vs = H.nonnegNum(ns.ITEM_VENDOR_SELL[id])
		if vs ~= nil then vendorSellC = vs end
	end
	if vendorSellC == 0 and type(ns.GetVendorSellPrice) == "function" then
		local okV, v = pcall(ns.GetVendorSellPrice, id)
		local nv = okV and H.nonnegNum(v) or nil
		if nv ~= nil then vendorSellC = nv end
	end
	local isNeutral = H.isNeutralEcon(econ)
	if not isNeutral and type(ns.IsNeutralAHActive) == "function" then
		local okN, neutralFlag = pcall(ns.IsNeutralAHActive, econ)
		if okN and not H.isSecret(neutralFlag) and neutralFlag == true then
			isNeutral = true
		end
	end
	local depRate = isNeutral and 1.00 or M.DEPOSIT_RATE_8H
	local depositC = nil
	if type(ns.GetAHUnitDeposit) == "function" then
		local okD, ud = pcall(ns.GetAHUnitDeposit, id, 2, recipeYield, econ)
		local nud = okD and H.nonnegNum(ud) or nil
		if nud ~= nil then
			depositC = nud
		end
	end
	if depositC == nil then
		local batch = max(recipeYield, 20)
		local batchDep = max(100, floor(vendorSellC * batch * depRate + 0.5))
		depositC = batchDep / batch
	end
	local depositG = H.cleanZero(max(0.0, depositC / 10000.0))

	local applyAHCut = not (dbOk and db.applyAHCut == false)
	local ahCutRate = applyAHCut and H.getAHCut(econ) or 0.0
	local netMult = 1.0 - ahCutRate
	local ahFeeUnitG = sellPriceG and H.cleanZero(sellPriceG * ahCutRate) or nil
	local netSellUnitG = sellPriceG and H.cleanZero(sellPriceG * netMult - depositG) or nil
	local profitPerUnitG = nil
	local marginPct = nil
	if sellPriceG ~= nil and craftCostG ~= nil then
		profitPerUnitG = H.cleanZero(netSellUnitG - craftCostG)
		if craftCostG > 0 then
			marginPct = H.cleanZero((profitPerUnitG / craftCostG) * 100.0)
		end
	end

	local belowMatVerified = false
	local belowMatReason = nil
	if cd and type(cd.IsVerifiedBelowMatBargain) == "function" and sellPriceC and sellPriceC > 0 then
		local bmDs7d = nil
		if ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocity) == "function" then
			local okV, vRec = pcall(ns.Pricing.GetItemSnapshotVelocity, id, econ)
			if okV and type(vRec) == "table" and not H.isSecret(vRec) then
				bmDs7d = H.posNum(vRec.estDailySold)
			end
		end
		local okBM, bmReason = cd.IsVerifiedBelowMatBargain(id, sellPriceC, econ, {
			rec = rec,
			ahCutRate = ahCutRate,
			ds7d = bmDs7d,
		})
		belowMatVerified = (okBM == true)
		belowMatReason = bmReason
	end
	local preferBuyBelowMat = (not isLevelingRisk) and (belowMatVerified == true)
	local riskCode = nil
	if isLevelingRisk then
		riskCode = "LVL_DUMP"
	elseif belowMatVerified then
		riskCode = "BELOW_MAT"
	elseif hasHighMatWick then
		riskCode = "MAT_WICK"
	end

	return {
		sellPriceC = sellPriceC,
		rawSellPriceC = rawSellPriceC,
		sellPriceWickCapped = sellPriceWickCapped,
		sellPriceG = sellPriceG,
		sellSource = sellSource,
		craftCostC = craftCostUnitC,
		rawCraftCostC = rawCraftCostUnitC,
		normCraftCostC = normCraftCostC,
		craftCostG = craftCostG,
		craftBatchCostG = craftBatchCostG,
		craftSource = craftSource,
		usedSubCraft = usedSubCraft,
		vendorSellC = vendorSellC,
		depositG = depositG,
		depositRate = depRate,
		applyAHCut = applyAHCut,
		ahCutRate = ahCutRate,
		ahFeeUnitG = ahFeeUnitG,
		netSellUnitG = netSellUnitG,
		profitPerUnitG = profitPerUnitG,
		marginPct = marginPct,
		isCrafted = true,
		moatTier = moatTier,
		moatMask = moatMask,
		moatLabel = moatLabel,
		isLevelingRisk = isLevelingRisk,
		belowMatVerified = belowMatVerified,
		belowMatReason = belowMatReason,
		preferBuyBelowMat = preferBuyBelowMat,
		riskCode = riskCode,
		hasHighMatWick = hasHighMatWick,
		hasLowMatWick = hasLowMatWick,
	}
end

function H.readLiveOwnedAuctions()
	local ah = _G.C_AuctionHouse
	local frame = _G.AuctionHouseFrame
	if type(ah) ~= "table" or type(ah.GetNumOwnedAuctions) ~= "function" or type(ah.GetOwnedAuctionInfo) ~= "function" then
		return nil, nil, 0
	end
	if not (frame and type(frame.IsShown) == "function") then
		return nil, nil, 0
	end
	local okVis, vis = pcall(frame.IsShown, frame)
	if not okVis or H.isSecret(vis) or vis ~= true then
		return nil, nil, 0
	end
	local okN, rawN = pcall(ah.GetNumOwnedAuctions)
	local n = okN and H.safeNum(rawN, 0) or 0
	if not n or n <= 0 then
		return nil, nil, 0
	end
	local count = floor(n)
	local activeByID, soldByID = {}, {}
	for i = 1, count do
		local okI, info = pcall(ah.GetOwnedAuctionInfo, i)
		if okI and type(info) == "table" and not H.isSecret(info) then
			local st = info.status
			local qty = info.quantity
			if not H.isSecret(st) and not H.isSecret(qty) then
				local itemKey = (type(info.itemKey) == "table" and not H.isSecret(info.itemKey)) and info.itemKey or nil
				local rawID = (itemKey and itemKey.itemID) or info.itemID
				local id = H.posInt(rawID)
				if id then
					local q = max(1, floor(H.safeNum(qty, 1) or 1))
					local sNum = (st == nil) and 0 or H.safeNum(st, -1)
					if sNum == 0 then
						activeByID[id] = (activeByID[id] or 0) + q
					elseif sNum == 1 then
						soldByID[id] = (soldByID[id] or 0) + q
					end
				end
			end
		end
	end
	return activeByID, soldByID, count
end

function H.readStockSplit(id, econ, inv, invCtx, liveActive, liveSold, curChar)
	local liveCtx = (type(liveActive) == "table" and liveActive._lazyLive == true) and liveActive or nil
	local function ensureLive()
		if liveCtx then
			if not liveCtx.scanned then
				liveCtx.scanned = true
				liveCtx.active, liveCtx.sold = H.readLiveOwnedAuctions()
			end
			return liveCtx.active, liveCtx.sold, liveCtx.curChar, liveCtx.canonCurChar
		end
		return liveActive, liveSold, curChar, curChar
	end

	local bd = nil
	if inv and type(inv.GetItemBreakdown) == "function" then
		local ok, res = pcall(inv.GetItemBreakdown, id, econ, invCtx)
		if ok and type(res) == "table" and not H.isSecret(res) then
			bd = res
		end
	end
	if not bd then
		local liveAct, liveSld = ensureLive()
		local liveAH = (liveAct and liveAct[id]) or 0
		local livePending = (liveSld and liveSld[id]) or 0
		return liveAH, 0, liveAH, 0, 0, 0, 0, 0, 0, livePending, 0
	end

	local hasCurOwned
	if bd.hasCurCharOwnedSnap ~= nil then
		hasCurOwned = (bd.hasCurCharOwnedSnap == true)
	elseif liveCtx and liveCtx.ctxHasCurCharOwned ~= nil then
		hasCurOwned = (liveCtx.ctxHasCurCharOwned == true)
	elseif bd.hasOwnedSnap ~= nil then
		hasCurOwned = (bd.hasOwnedSnap == true)
	else
		hasCurOwned = (bd.ahActive ~= nil)
	end

	local onAH
	local ahSoldPending
	if hasCurOwned then
		onAH = max(0, floor(H.safeNum(bd.ahActive ~= nil and bd.ahActive or bd.ah, 0) or 0))
		ahSoldPending = max(0, floor(H.safeNum(bd.ahSoldPending, 0) or 0))
	else
		local liveAct, liveSld, cChar, canonChar = ensureLive()
		if liveAct ~= nil then
			-- Fallback guard before Capture commits DB.ownedAuctions[curChar]: combine alt AH + curChar live AH
			local altAH, altSoldPending = 0, 0
			if (cChar or canonChar) and type(bd.byChar) == "table" then
				for i = 1, #bd.byChar do
					local bc = bd.byChar[i]
					if type(bc) == "table" and bc.char ~= cChar and bc.char ~= canonChar then
						altAH = altAH + max(0, floor(H.safeNum(bc.ahActive ~= nil and bc.ahActive or bc.ah, 0) or 0))
						altSoldPending = altSoldPending + max(0, floor(H.safeNum(bc.ahSoldPending, 0) or 0))
					end
				end
			end
			onAH = altAH + max(0, floor(H.safeNum(liveAct[id], 0) or 0))
			ahSoldPending = altSoldPending + max(0, floor(H.safeNum(liveSld and liveSld[id], 0) or 0))
		else
			onAH = max(0, floor(H.safeNum(bd.ahActive ~= nil and bd.ahActive or bd.ah, 0) or 0))
			ahSoldPending = max(0, floor(H.safeNum(bd.ahSoldPending, 0) or 0))
		end
	end
	local guildQty = max(0, floor(H.safeNum(bd.guild, 0) or 0))
	local boundBags = max(0, floor(H.safeNum(bd.boundBags, 0) or 0))
	local boundBank = max(0, floor(H.safeNum(bd.boundBank, 0) or 0))
	local rawReadyBags = H.safeNum(bd.readyBags, nil)
	local readyBags
	if rawReadyBags ~= nil then
		readyBags = max(0, floor(rawReadyBags))
	else
		readyBags = max(0, floor((H.safeNum(bd.bags, 0) or 0) - boundBags))
	end
	local rawReadyBank = H.safeNum(bd.readyBank, nil)
	local readyBank
	if rawReadyBank ~= nil then
		readyBank = max(0, floor(rawReadyBank))
	else
		readyBank = max(0, floor((H.safeNum(bd.bank, 0) or 0) - boundBank))
	end
	local mailQty = max(0, floor(H.safeNum(bd.mail, 0) or 0))
	local transitQty = max(0, floor(H.safeNum(bd.inTransit, 0) or 0))
	local inStorage = max(0, floor(readyBags + readyBank + mailQty + transitQty))
	local totalStock = onAH + inStorage
	return onAH, inStorage, totalStock, readyBags, readyBank, mailQty, transitQty, boundBags, boundBank, ahSoldPending, guildQty
end

function H.readSalesByItemID(econ)
	local out = {}
	local aModel = ns.Analytics and ns.Analytics.Model
	if not (aModel and type(aModel.Compute) == "function") then
		return out
	end
	local ok, res = pcall(aModel.Compute, "items", {
		char = "all",
		econ = econ,
		period = "30d",
		knownCostOnly = false,
	})
	if not ok or type(res) ~= "table" or H.isSecret(res) then
		return out
	end
	if type(res.byItemID) == "table" and not H.isSecret(res.byItemID) then
		return res.byItemID
	end
	if type(res.rows) == "table" and not H.isSecret(res.rows) then
		for i = 1, #res.rows do
			local r = res.rows[i]
			if type(r) == "table" and not H.isSecret(r) then
				local rid = H.posInt(r.itemID)
				if rid and not out[rid] then
					out[rid] = r
				end
			end
		end
	end
	return out
end

function H.computeSuggestion(id, econ, salesRow, settings, recipeYield, entryTargetQty, profitPerUnitG, totalStock, moatTier)
	local ahSold30d = max(0, H.safeNum(salesRow and salesRow.ahSold, 0) or 0)
	local ahSoldLast7 = max(0, H.safeNum(salesRow and salesRow.ahSoldLast7, 0) or 0)
	local ahSoldPrev7 = max(0, H.safeNum(salesRow and salesRow.ahSoldPrev7, 0) or 0)
	local expired30d = max(0, H.safeNum(salesRow and salesRow.expired, 0) or 0)
	local expSinceSale = max(0, H.safeNum(salesRow and salesRow.expSinceSale, 0) or 0)

	local closed = ahSold30d + expired30d
	local recentSellThrough = (closed >= 2) and (ahSold30d / closed) or nil

	local upkeepHours = settings.upkeepHours or M.DEFAULTS.upkeepHours
	local dailyRate = nil
	local realmDailySold = nil
	local realmObsHours = nil
	local realmIsNewItem = false
	local sugFactor = nil
	local sugDir = "none"
	local sugReason = "No sales data yet (keeps current target)"
	local suggestedTarget = (entryTargetQty == 0) and 0 or max(recipeYield, entryTargetQty or recipeYield)

	if ahSoldLast7 > 0 or ahSoldPrev7 > 0 or ahSold30d > 0 then
		if (ahSoldLast7 + ahSoldPrev7) > 0 then
			dailyRate = (ahSoldLast7 * 0.70 + ahSoldPrev7 * 0.30) / 7.0
		else
			dailyRate = ahSold30d / 30.0
		end
		local baseTarget = (dailyRate / 24.0) * upkeepHours
		local factor = 1.0
		if recentSellThrough ~= nil and recentSellThrough < 0.85 then
			factor = H.clamp(recentSellThrough, 0.35, 0.90)
			sugDir = "down"
			sugReason = format("Sell-through %.0f%% (<85%%) - trimmed", recentSellThrough * 100.0)
		elseif ahSoldLast7 == 0 and expSinceSale > 0 then
			factor = 0.60
			sugDir = "down"
			sugReason = format("0 sold in 7d with %d expired - trimmed", floor(expSinceSale + 0.5))
		elseif (recentSellThrough == nil or recentSellThrough >= 0.95)
			and expSinceSale == 0
			and ahSoldLast7 >= 3
			and profitPerUnitG ~= nil
			and profitPerUnitG >= 0 then
			factor = 1.20
			sugDir = "up"
			sugReason = format("Strong 7d sales (%d sold, 0 exp) - nudged +20%%", floor(ahSoldLast7 + 0.5))
		else
			factor = 1.0
			sugDir = "steady"
			sugReason = format("Steady personal rate (%.1f/day)", dailyRate)
		end
		sugFactor = factor
		local rawTarget = max(1, H.ceilClean(baseTarget * factor))
		suggestedTarget = max(recipeYield, H.ceilClean(rawTarget / recipeYield) * recipeYield)
	elseif expired30d > 0 or expSinceSale > 0 then
		local expCnt = max(expired30d, expSinceSale)
		local factor = (expCnt >= 4) and 0.50 or 0.65
		sugFactor = factor
		sugDir = "down"
		sugReason = format("0 sold in 30d with %d expired - trimmed", floor(expCnt + 0.5))
		if entryTargetQty == 0 then
			suggestedTarget = 0
		else
			local curT = max(recipeYield, entryTargetQty or recipeYield)
			local rawTarget = max(1, floor(curT * factor))
			suggestedTarget = max(recipeYield, H.ceilClean(rawTarget / recipeYield) * recipeYield)
			if suggestedTarget >= curT and curT > recipeYield then
				suggestedTarget = max(recipeYield, curT - recipeYield)
			end
		end
	else
		local suppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)
		if not suppressed and ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocity) == "function" then
			local okV, vel = pcall(ns.Pricing.GetItemSnapshotVelocity, id, econ)
			if okV and type(vel) == "table" and not H.isSecret(vel) then
				local obsHours = H.safeNum(vel.obsHours, nil)
				local conf = H.safeNum(vel.confidence, nil)
				local estDailySold = H.posNum(vel.estDailySold)
				if estDailySold and (obsHours == nil or obsHours >= 1) and (conf == nil or conf > 0) then
					realmDailySold = estDailySold
					realmObsHours = obsHours
					realmIsNewItem = (vel.isNewItem == true)
					local effTier = moatTier
					if effTier == nil and ns.CraftDefense and type(ns.CraftDefense.GetItemMoatTier) == "function" then
						effTier = ns.CraftDefense.GetItemMoatTier(id)
					end
					local share = (effTier == 0 and 0.06) or (effTier == 1 and 0.10) or 0.15
					local sharePct = floor(share * 100 + 0.5)
					local rawRealm = ((estDailySold * share / 24.0) * upkeepHours) / recipeYield
					suggestedTarget = H.clamp(H.ceilClean(rawRealm) * recipeYield, recipeYield, 20 * recipeYield)
					sugDir = "realm"
					if realmIsNewItem or (obsHours and obsHours < 24) then
						sugReason = format("Realm velocity %.1f/day (Day 1, %dh tracked, %d%% share)",
							estDailySold, max(1, floor((obsHours or 1) + 0.5)), sharePct)
					else
						sugReason = format("Realm velocity %.1f/day (%d%% share)", estDailySold, sharePct)
					end
				end
			end
		end
	end

	suggestedTarget = H.clamp(floor(suggestedTarget + 0.5), 0, 9999)
	local suggestedMake = max(0, suggestedTarget - totalStock)
	return {
		ahSold30d = ahSold30d,
		ahSoldLast7 = ahSoldLast7,
		ahSoldPrev7 = ahSoldPrev7,
		expired30d = expired30d,
		expSinceSale = expSinceSale,
		closed30d = closed,
		recentSellThrough = recentSellThrough,
		dailyRate = dailyRate and H.cleanZero(dailyRate) or nil,
		realmDailySold = realmDailySold and H.cleanZero(realmDailySold) or nil,
		realmObsHours = realmObsHours,
		realmIsNewItem = realmIsNewItem,
		sugFactor = sugFactor,
		sugDir = sugDir,
		sugReason = sugReason,
		suggestedTarget = suggestedTarget,
		suggestedMake = suggestedMake,
	}
end

---------------------------------------------------------------------------------------------------
-- 5. Queue Matching & Helper Lookups
---------------------------------------------------------------------------------------------------
function H.queueEntryMatches(qEntry, spellID, itemID, econ)
	if type(qEntry) ~= "table" or H.isSecret(qEntry) then return false end
	if type(econ) == "string" and econ ~= "" then
		local qEcon = (not H.isSecret(qEntry.econ) and type(qEntry.econ) == "string" and qEntry.econ ~= "") and qEntry.econ or nil
		if qEcon ~= nil and qEcon ~= econ then
			return false
		end
	end
	local eSpell = H.posInt(qEntry.spellID)
	local eOut = H.posInt(qEntry.outputItemID or qEntry.itemID)
	if spellID and eSpell then
		if eSpell == spellID then return true end
		return false
	end
	if itemID and eOut and eOut == itemID then
		return true
	end
	return false
end

M.QueueEntryMatches = H.queueEntryMatches

function H.getQueuedInfo(queue, spellID, itemID, econ)
	if type(queue) ~= "table" or #queue == 0 then return 0, nil end
	local total = 0
	local src = nil
	for i = 1, #queue do
		local q = queue[i]
		if H.queueEntryMatches(q, spellID, itemID, econ) then
			local qty = max(0, floor((H.safeNum(q.qty, 0) or 0) + 0.5))
			total = total + qty
			if not src and type(q.source) == "string" then
				src = q.source
			end
		end
	end
	return total, src
end

function M.GetQueuedQty(itemIDOrRow, spellID, econKey)
	local db = _G.MerchantMasterDB
	local queue = (type(db) == "table" and type(db.craftOrderQueue) == "table") and db.craftOrderQueue or nil
	if not queue then return 0 end
	local id, sp
	local econ = econKey
	if type(itemIDOrRow) == "table" then
		id = H.posInt(itemIDOrRow.itemID or itemIDOrRow.outputItemID)
		sp = H.posInt(itemIDOrRow.spellID) or H.posInt(spellID)
		if econ == nil and type(itemIDOrRow.econ) == "string" and itemIDOrRow.econ ~= "" then
			econ = itemIDOrRow.econ
		end
	else
		id = H.posInt(itemIDOrRow)
		if type(spellID) == "string" and econ == nil then
			econ = spellID
			sp = nil
		else
			sp = H.posInt(spellID)
		end
	end
	local resolvedEcon = H.resolveEcon(econ)
	local qty = H.getQueuedInfo(queue, sp, id, resolvedEcon)
	return qty
end

---------------------------------------------------------------------------------------------------
-- 6. Snapshot Builder
---------------------------------------------------------------------------------------------------
function H.liveOwnedSig(activeByID, soldByID)
	return H.tableSig(activeByID) .. "#" .. H.tableSig(soldByID)
end

function H.snapshotCacheKey(st, econ, opts, profMap, subMode, subOverrides)
	local inv = ns.Analytics and ns.Analytics.Inventory
	local Store = ns.Analytics and ns.Analytics.Store
	local invVer = (inv and H.safeNum(inv.version, 0)) or 0
	local storeVer = (Store and (H.safeNum(Store.accountingVersion, 0) or 0)) or 0
	local storeBaseVer = (Store and (H.safeNum(Store.version, 0) or 0)) or 0
	local ahSalesVer = (Store and (H.safeNum(Store.ahSalesVersion, 0) or 0)) or 0
	local dayKey = (Store and type(Store.DayKey) == "function" and Store.DayKey()) or ""
	local priceRev = (type(ns.GetPriceDataRevision) == "function" and H.safeNum(ns.GetPriceDataRevision(), 0))
		or H.safeNum(ns.priceCacheEpoch, 0) or 0
	local db = _G.MerchantMasterDB
	local dbOk = (type(db) == "table" and not H.isSecret(db))
	local queue = (dbOk and type(db.craftOrderQueue) == "table") and db.craftOrderQueue or nil
	local qSig = H.queueSig(queue)
	local profSig = H.tableSig(profMap)
	local liveProfSig = H.tableSig(H.getLiveCharProfMap(opts, profMap))
	local ovSig = H.tableSig(subOverrides)
	local sup = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true) and "1" or "0"
	local allChars = (dbOk and db.craftableAllChars == true) and "1" or "0"
	local recEpoch = H.safeNum(ns.recipeStateEpoch, 0) or 0
	local priceSrc = (dbOk and not H.isSecret(db.priceSource) and type(db.priceSource) == "string") and db.priceSource or ""
	local bartOv = (dbOk and not H.isSecret(db.barteringOverride) and db.barteringOverride ~= nil) and tostring(db.barteringOverride) or ""
	local applyCut = (dbOk and db.applyAHCut == false) and "0" or "1"
	local dynCut = tostring(H.getAHCut(econ))
	local optNow = opts and H.posNum(opts.now) or ""
	local ahLiveCount = -1
	local ah = _G.C_AuctionHouse
	local frame = _G.AuctionHouseFrame
	if type(ah) == "table" and type(ah.GetNumOwnedAuctions) == "function" and frame and type(frame.IsShown) == "function" then
		local okV, vis = pcall(frame.IsShown, frame)
		if okV and not H.isSecret(vis) and vis == true then
			local okN, rawN = pcall(ah.GetNumOwnedAuctions)
			ahLiveCount = okN and floor(H.safeNum(rawN, 0) or 0) or 0
		end
	end
	return tostring(econ)
		.. "|" .. tostring(M._mutationRev or 0)
		.. "|" .. tostring(invVer)
		.. "|" .. tostring(storeVer) .. ":" .. tostring(storeBaseVer) .. ":" .. tostring(ahSalesVer) .. ":" .. tostring(dayKey)
		.. "|" .. tostring(priceRev)
		.. "|" .. tostring(subMode)
		.. "|" .. ovSig
		.. "|" .. profSig .. ":" .. liveProfSig
		.. "|" .. qSig
		.. "|" .. sup
		.. "|" .. allChars .. ":" .. tostring(recEpoch)
		.. "|" .. priceSrc .. ":" .. bartOv .. ":" .. applyCut .. ":" .. dynCut
		.. "|" .. tostring(ahLiveCount)
		.. "|" .. tostring(optNow)
end

local function buildSnapshotInner(econKey, opts, precomputedCacheKey, preScannedLive)
	local st, econ = M.GetStore(econKey)
	local settings = st.settings
	local tNow = H.nowSec(opts.now)
	local profMap = H.getProfMap(opts)
	local liveCharProfMap = H.getLiveCharProfMap(opts, profMap)
	local subMode = H.getSubCraftMode()
	local activeEcon = H.detectActiveEcon()

	local db = _G.MerchantMasterDB
	local subOverrides = (type(db) == "table" and not H.isSecret(db) and type(db.subCraftOverrides) == "table" and not H.isSecret(db.subCraftOverrides))
		and db.subCraftOverrides or nil

	local salesByID = H.readSalesByItemID(econ)
	local inv = ns.Analytics and ns.Analytics.Inventory
	local invCtx = nil
	if inv and type(inv.PrepareBreakdownContext) == "function" then
		local okCtx, ctxVal = pcall(inv.PrepareBreakdownContext, econ, tNow)
		if okCtx and type(ctxVal) == "table" then
			invCtx = ctxVal
		end
	end

	local liveCtx = nil
	if activeEcon == nil or econ == activeEcon then
		local curChar = nil
		local Store = ns.Analytics and ns.Analytics.Store
		if Store and type(Store.CurrentCharAndEcon) == "function" then
			local okC, c = pcall(Store.CurrentCharAndEcon)
			if okC and not H.isSecret(c) and type(c) == "string" and c ~= "" then
				curChar = c
			end
		end
		local canonCurChar = (curChar and type(invCtx) == "table" and type(invCtx.aliasMap) == "table" and invCtx.aliasMap[curChar]) or curChar
		local ctxHasCurCharOwned = nil
		if type(invCtx) == "table" and invCtx.hasCurCharOwnedSnap ~= nil then
			ctxHasCurCharOwned = (invCtx.hasCurCharOwnedSnap == true)
		elseif curChar and type(invCtx) == "table" and type(invCtx.charEntries) == "table" then
			ctxHasCurCharOwned = false
			for ci = 1, #invCtx.charEntries do
				local ce = invCtx.charEntries[ci]
				if type(ce) == "table" and (ce.char == canonCurChar or ce.char == curChar) then
					ctxHasCurCharOwned = (ce.charOwned ~= nil)
					break
				end
			end
		end
		liveCtx = {
			_lazyLive = true,
			scanned = (type(preScannedLive) == "table"),
			active = type(preScannedLive) == "table" and preScannedLive.active or nil,
			sold = type(preScannedLive) == "table" and preScannedLive.sold or nil,
			curChar = curChar,
			canonCurChar = canonCurChar,
			ctxHasCurCharOwned = ctxHasCurCharOwned,
		}
	end

	local queue = (type(db) == "table" and type(db.craftOrderQueue) == "table") and db.craftOrderQueue or nil

	local entryByID = {}
	local legacyEntries = {}
	for rawKey, entry in pairs(st.items) do
		if type(entry) == "table" and not H.isSecret(entry) then
			local id = H.posInt(rawKey) or H.posInt(entry.itemID)
			if id then
				if type(rawKey) == "number" and rawKey == id then
					entryByID[id] = entry
				elseif type(rawKey) == "string" then
					legacyEntries[#legacyEntries + 1] = { rawKey = rawKey, id = id, entry = entry }
				elseif entryByID[id] == nil then
					entryByID[id] = entry
				end
			end
		end
	end
	if #legacyEntries > 1 then
		tsort(legacyEntries, function(a, b)
			return a.rawKey < b.rawKey
		end)
	end
	for i = 1, #legacyEntries do
		local leg = legacyEntries[i]
		if entryByID[leg.id] == nil then
			entryByID[leg.id] = leg.entry
			st.items[leg.id] = leg.entry
		end
		st.items[leg.rawKey] = nil
	end
	local entryList = {}
	for id, entry in pairs(entryByID) do
		entryList[#entryList + 1] = { id = id, entry = entry }
	end
	tsort(entryList, function(a, b)
		if a.id < b.id then return true else return false end
	end)

	local rows = {}
	local byItemID = {}
	local restockCount, restockUnits, restockCrafts = 0, 0, 0
	local stockedCount, belowMinCount, skipLossCount, noPriceCount = 0, 0, 0, 0
	local queuedCount, hasSuggestions = 0, 0
	local totalOnAH, totalInStorage, totalStockSum = 0, 0, 0
	local estProfitG, estCostG = 0.0, 0.0
	local hasActiveCD, earliestCdReadyAt = false, nil

	for i = 1, #entryList do
		local id = entryList[i].id
		local entry = entryList[i].entry
		local rec = H.resolveRecipe(id, entry.spellID, profMap)
		if rec and H.isCraftableRecipe(rec) then
			local spellID = H.posInt(rec.spellID) or H.posInt(entry.spellID)
			local recipeYield = max(1, floor(H.safeNum(rec.numMade, 1) or 1))
			local name, icon, quality = H.itemMeta(id, rec)
			local isKnown = H.isRecipeKnown(rec, profMap)
			local isThisChar = H.isRowThisChar(rec, liveCharProfMap, isKnown)
			local isLongCD, cdSharedGroup, cdWindowLabel, onCooldown, cdRemSec, cdRemLbl = H.getCooldownGuard(rec)
			if onCooldown then
				hasActiveCD = true
				if cdRemSec and cdRemSec > 0 then
					local readyAt = tNow + cdRemSec
					if earliestCdReadyAt == nil or readyAt < earliestCdReadyAt then
						earliestCdReadyAt = readyAt
					end
				end
			end

			local onAH, inStorage, totalStock, readyBags, readyBank, mailQty, transitQty, boundBags, boundBank, ahSoldPending, guildQty =
				H.readStockSplit(id, econ, inv, invCtx, liveCtx)

			local pricing = H.evaluatePricing(id, rec, econ, profMap, subMode, activeEcon, subOverrides)

			local targetQty = max(0, floor(H.safeNum(entry.targetQty, recipeYield) or recipeYield))
			local rawShortfall = max(0, targetQty - totalStock)

			local itemMin = (entry.minRestock ~= nil) and H.nonNegInt(entry.minRestock) or nil
			local effMin
			if itemMin ~= nil then
				effMin = min(targetQty, itemMin)
			else
				local baseMin = settings.minRestockQty or 1
				local pctMin = H.ceilClean(targetQty * ((settings.minRestockPct or 0) / 100.0))
				effMin = min(targetQty, max(baseMin, pctMin))
			end

			local rawBatch = (entry.batchSize ~= nil and H.posInt(entry.batchSize)) or (settings.defaultBatch or 1)
			local batchStep = H.ceilClean(max(recipeYield, rawBatch) / recipeYield) * recipeYield

			local allowUnprof = (entry.allowUnprofitable == true)
			local forceOnce = (entry.forceOnce == true)
			if rawShortfall == 0 and forceOnce then
				entry.forceOnce = false
				forceOnce = false
			end

			local status, toMake, craftsNeeded, queueQty
			if rawShortfall == 0 then
				status = M.STATUS.STOCKED
				toMake = 0
				craftsNeeded = 0
				queueQty = 0
				stockedCount = stockedCount + 1
			elseif rawShortfall < effMin and not forceOnce then
				status = M.STATUS.BELOW_MIN
				toMake = 0
				craftsNeeded = 0
				queueQty = 0
				belowMinCount = belowMinCount + 1
			else
				toMake = H.ceilClean(rawShortfall / batchStep) * batchStep
				if isLongCD and toMake > recipeYield then
					toMake = recipeYield
				end
				craftsNeeded = floor(toMake / recipeYield)
				if pricing.profitPerUnitG == nil and not allowUnprof then
					status = M.STATUS.NO_PRICE
					queueQty = 0
					noPriceCount = noPriceCount + 1
				elseif pricing.profitPerUnitG ~= nil and pricing.profitPerUnitG < 0 and settings.skipUnprofitable and not allowUnprof then
					status = M.STATUS.SKIP_LOSS
					queueQty = 0
					skipLossCount = skipLossCount + 1
				else
					status = M.STATUS.RESTOCK
					queueQty = toMake
				end
			end

			local cdBlocked = false
			if status == M.STATUS.RESTOCK and not onCooldown and cdSharedGroup then
				cdBlocked = H.isSharedGroupBusy(queue, cdSharedGroup, spellID, id, profMap, econ)
			end
			local rowStatusRank = STATUS_RANK[status] or 9
			if status == M.STATUS.RESTOCK then
				if onCooldown then
					rowStatusRank = STATUS_RANK.ON_CD
				elseif cdBlocked then
					rowStatusRank = STATUS_RANK.CD_BLOCKED
				end
			end

			local sug = H.computeSuggestion(id, econ, salesByID[id], settings, recipeYield, targetQty, pricing.profitPerUnitG, totalStock, pricing.moatTier)
			if sug.suggestedTarget ~= targetQty then
				hasSuggestions = hasSuggestions + 1
			end

			local queuedQty, queuedSource = H.getQueuedInfo(queue, spellID, id, econ)
			if queuedQty > 0 then
				queuedCount = queuedCount + 1
			end

			totalOnAH = totalOnAH + onAH
			totalInStorage = totalInStorage + inStorage
			totalStockSum = totalStockSum + totalStock

			local profitTotalG = (pricing.profitPerUnitG ~= nil and queueQty > 0)
				and H.cleanZero(pricing.profitPerUnitG * queueQty) or nil

			local row = {
				itemID = id,
				spellID = spellID,
				name = name,
				nameLow = strlower(name),
				icon = icon,
				quality = quality,
				prof = rec.prof,
				profLabel = H.profLabel(rec.prof),
				recipeYield = recipeYield,
				numMade = recipeYield,
				isKnown = isKnown,
				isThisChar = isThisChar,
				isLongCD = isLongCD,
				onCooldown = onCooldown,
				cdRemainingSeconds = cdRemSec,
				cdRemainingLabel = cdRemLbl,
				cdWindowLabel = cdWindowLabel,
				cdSharedGroup = cdSharedGroup,
				cdBlocked = cdBlocked,
				recipe = rec,

				onAH = onAH,
				ahSoldPending = ahSoldPending,
				guildQty = guildQty,
				inStorage = inStorage,
				totalStock = totalStock,
				readyBags = readyBags,
				readyBank = readyBank,
				mailQty = mailQty,
				inTransitQty = transitQty,
				boundBags = boundBags,
				boundBank = boundBank,
				breakdown = {
					ah = onAH,
					ahActive = onAH,
					ahSoldPending = ahSoldPending,
					guild = guildQty,
					readyBags = readyBags,
					readyBank = readyBank,
					mail = mailQty,
					inTransit = transitQty,
					boundBags = boundBags,
					boundBank = boundBank,
					total = totalStock,
				},

				targetQty = targetQty,
				minRestock = entry.minRestock,
				batchSize = entry.batchSize,
				allowUnprofitable = allowUnprof,
				forceOnce = forceOnce,
				addedAt = H.nonnegNum(entry.addedAt) or 0,

				rawShortfall = rawShortfall,
				effMin = effMin,
				batchStep = batchStep,
				toMake = toMake,
				craftsNeeded = craftsNeeded,
				queueQty = queueQty,
				queuedQty = queuedQty,
				queuedSource = queuedSource,
				isQueued = (queuedQty > 0),

				status = status,
				statusRank = rowStatusRank,

				sellPriceC = pricing.sellPriceC,
				rawSellPriceC = pricing.rawSellPriceC,
				sellPriceWickCapped = pricing.sellPriceWickCapped,
				sellPriceG = pricing.sellPriceG,
				sellSource = pricing.sellSource,
				craftCostC = pricing.craftCostC,
				rawCraftCostC = pricing.rawCraftCostC,
				normCraftCostC = pricing.normCraftCostC,
				craftCostG = pricing.craftCostG,
				craftBatchCostG = pricing.craftBatchCostG,
				craftSource = pricing.craftSource,
				usedSubCraft = pricing.usedSubCraft,
				vendorSellC = pricing.vendorSellC,
				depositG = pricing.depositG,
				depositRate = pricing.depositRate,
				applyAHCut = pricing.applyAHCut,
				ahCutRate = pricing.ahCutRate,
				ahFeeUnitG = pricing.ahFeeUnitG,
				netSellUnitG = pricing.netSellUnitG,
				profitPerUnitG = pricing.profitPerUnitG,
				profitTotalG = profitTotalG,
				marginPct = pricing.marginPct,
				isCrafted = true,
				moatTier = pricing.moatTier,
				moatMask = pricing.moatMask,
				moatLabel = pricing.moatLabel,
				isLevelingRisk = pricing.isLevelingRisk,
				belowMatVerified = pricing.belowMatVerified,
				belowMatReason = pricing.belowMatReason,
				preferBuyBelowMat = pricing.preferBuyBelowMat,
				riskCode = pricing.riskCode,
				hasHighMatWick = pricing.hasHighMatWick,
				hasLowMatWick = pricing.hasLowMatWick,
				skipLossReason = (status == M.STATUS.SKIP_LOSS)
					and (pricing.isLevelingRisk and "LVL_DUMP" or (pricing.belowMatVerified and "BELOW_MAT" or "NEGATIVE_MARGIN"))
					or nil,

				ahSold30d = sug.ahSold30d,
				ahSoldLast7 = sug.ahSoldLast7,
				ahSoldPrev7 = sug.ahSoldPrev7,
				expired30d = sug.expired30d,
				expSinceSale = sug.expSinceSale,
				closed30d = sug.closed30d,
				recentSellThrough = sug.recentSellThrough,
				dailyRate = sug.dailyRate,
				realmDailySold = sug.realmDailySold,
				realmObsHours = sug.realmObsHours,
				realmIsNewItem = sug.realmIsNewItem,
				sugFactor = sug.sugFactor,
				sugDir = sug.sugDir,
				sugReason = sug.sugReason,
				suggestedTarget = sug.suggestedTarget,
				suggestedMake = sug.suggestedMake,
			}

			rows[#rows + 1] = row
			byItemID[id] = row
		end
	end

	local function sortRowsCmp(a, b)
		if a.statusRank ~= b.statusRank then
			if a.statusRank < b.statusRank then return true else return false end
		end
		if a.queueQty ~= b.queueQty then
			if a.queueQty > b.queueQty then return true else return false end
		end
		local pa = (a.profitPerUnitG ~= nil) and a.profitPerUnitG or -1e12
		local pb = (b.profitPerUnitG ~= nil) and b.profitPerUnitG or -1e12
		if pa ~= pb then
			if pa > pb then return true else return false end
		end
		if a.nameLow ~= b.nameLow then
			if a.nameLow < b.nameLow then return true else return false end
		end
		if a.itemID < b.itemID then return true else return false end
	end

	tsort(rows, sortRowsCmp)

	local claimedSharedCD = {}
	local anyCdBlockedFlip = false
	for i = 1, #rows do
		local r = rows[i]
		if r.status == M.STATUS.RESTOCK and not r.onCooldown then
			if r.cdSharedGroup then
				if r.cdBlocked or claimedSharedCD[r.cdSharedGroup] then
					if not r.cdBlocked then
						r.cdBlocked = true
						r.statusRank = STATUS_RANK.CD_BLOCKED
						anyCdBlockedFlip = true
					end
				else
					claimedSharedCD[r.cdSharedGroup] = true
				end
			end
			if not r.cdBlocked then
				local qQty = r.queueQty or 0
				restockCount = restockCount + 1
				restockUnits = restockUnits + qQty
				restockCrafts = restockCrafts + (r.craftsNeeded or 0)
				if r.profitPerUnitG ~= nil then
					estProfitG = estProfitG + (r.profitPerUnitG * qQty)
				end
				if r.craftCostG ~= nil then
					estCostG = estCostG + (r.craftCostG * qQty)
				end
			end
		end
	end
	if anyCdBlockedFlip then
		tsort(rows, sortRowsCmp)
	end

	local usedLiveOwned = (type(liveCtx) == "table" and liveCtx.scanned == true)
	local snap = {
		econ = econ,
		builtAt = tNow,
		mutationRev = M._mutationRev,
		_cacheKey = precomputedCacheKey or H.snapshotCacheKey(st, econ, opts, profMap, subMode, subOverrides),
		_usedLiveOwned = usedLiveOwned,
		_liveOwnedSig = usedLiveOwned and H.liveOwnedSig(liveCtx.active, liveCtx.sold) or nil,
		_storeRef = st,
		_hasActiveCD = hasActiveCD,
		_earliestCdReadyAt = earliestCdReadyAt,
		_cdMinuteBucket = hasActiveCD and floor(tNow / 60) or nil,
		settings = {
			upkeepHours = settings.upkeepHours,
			skipUnprofitable = settings.skipUnprofitable,
			minRestockPct = settings.minRestockPct,
			minRestockQty = settings.minRestockQty,
			defaultBatch = settings.defaultBatch,
		},
		rows = rows,
		byItemID = byItemID,
		summary = {
			totalItems = #rows,
			restockCount = restockCount,
			restockUnits = restockUnits,
			restockCrafts = restockCrafts,
			stockedCount = stockedCount,
			belowMinCount = belowMinCount,
			skipLossCount = skipLossCount,
			noPriceCount = noPriceCount,
			queuedCount = queuedCount,
			totalOnAH = totalOnAH,
			totalInStorage = totalInStorage,
			totalStock = totalStockSum,
			estProfitG = H.cleanZero(estProfitG),
			estCostG = H.cleanZero(estCostG),
			hasSuggestions = hasSuggestions,
		},
	}

	M._cache[econ] = snap
	return snap
end

function M.BuildSnapshot(econKey, opts)
	if type(econKey) == "table" and opts == nil then
		opts = econKey
		econKey = opts.econKey or opts.econ
	end
	opts = type(opts) == "table" and opts or {}
	local st, econ = M.GetStore(econKey)
	local precomputedCacheKey = nil
	local preScannedLive = nil
	if opts.force ~= true then
		local cached = M._cache[econ]
		if type(cached) == "table" and cached._storeRef == st then
			local profMap = H.getProfMap(opts)
			local subMode = H.getSubCraftMode()
			local db = _G.MerchantMasterDB
			local subOverrides = (type(db) == "table" and not H.isSecret(db) and type(db.subCraftOverrides) == "table" and not H.isSecret(db.subCraftOverrides))
				and db.subCraftOverrides or nil
			local cacheKey = H.snapshotCacheKey(st, econ, opts, profMap, subMode, subOverrides)
			precomputedCacheKey = cacheKey
			if cached._cacheKey == cacheKey then
				local cdFresh = true
				if cached._hasActiveCD then
					local nowT = H.nowSec(opts.now)
					if cached._earliestCdReadyAt ~= nil and nowT >= cached._earliestCdReadyAt then
						cdFresh = false
					elseif cached._cdMinuteBucket ~= nil and floor(nowT / 60) ~= cached._cdMinuteBucket then
						cdFresh = false
					elseif cached._earliestCdReadyAt == nil and nowT ~= cached.builtAt then
						cdFresh = false
					end
				end
				if cdFresh then
					if cached._usedLiveOwned == true then
						local liveAct, liveSld = H.readLiveOwnedAuctions()
						local curLiveSig = H.liveOwnedSig(liveAct, liveSld)
						if curLiveSig == cached._liveOwnedSig then
							return cached
						end
						preScannedLive = { active = liveAct, sold = liveSld }
					else
						return cached
					end
				end
			end
		end
	end
	return H.withEval(econ, buildSnapshotInner, econ, opts, precomputedCacheKey, preScannedLive)
end

---------------------------------------------------------------------------------------------------
-- 7. Mutations: AddRecipe, RemoveItem, SetTargetQty, SetItemConfig, SetSettings
---------------------------------------------------------------------------------------------------
function M.AddRecipe(arg1, arg2, arg3)
	local itemOrRecipe, econKey, opts
	if H.isEconArg(arg1) then
		econKey = arg1
		itemOrRecipe = arg2
		opts = arg3
	else
		itemOrRecipe = arg1
		if type(arg2) == "table" then
			opts = arg2
			econKey = opts.econKey or opts.econ
		else
			econKey = arg2
			opts = arg3
		end
	end
	opts = type(opts) == "table" and opts or {}

	if H.isSecret(itemOrRecipe) or itemOrRecipe == nil then
		return nil, "invalid"
	end

	local profMap = H.getProfMap(opts)
	local rec = nil
	local itemID = nil
	local spellID = H.posInt(opts.spellID)

	if type(itemOrRecipe) == "table" then
		if type(itemOrRecipe.recipe) == "table" and not H.isSecret(itemOrRecipe.recipe) then
			if not H.isCraftableRecipe(itemOrRecipe.recipe) then
				return nil, "not_craftable"
			end
			rec = itemOrRecipe.recipe
			if opts.targetQty == nil and itemOrRecipe.targetQty ~= nil then
				local merged = {}
				for k, v in pairs(opts) do merged[k] = v end
				merged.econKey = econKey
				merged.targetQty = itemOrRecipe.targetQty
				if merged.minRestock == nil then merged.minRestock = itemOrRecipe.minRestock end
				if merged.batchSize == nil then merged.batchSize = itemOrRecipe.batchSize end
				if merged.allowUnprofitable == nil then merged.allowUnprofitable = itemOrRecipe.allowUnprofitable end
				if merged.forceOnce == nil then merged.forceOnce = itemOrRecipe.forceOnce end
				merged.spellID = spellID or H.posInt(itemOrRecipe.spellID)
				merged.profMap = profMap
				merged.now = opts.now
				opts = merged
			end
		elseif itemOrRecipe.reagents ~= nil or itemOrRecipe.isEnchant ~= nil or itemOrRecipe.sellable ~= nil or itemOrRecipe.bop ~= nil then
			if not H.isCraftableRecipe(itemOrRecipe) then
				return nil, "not_craftable"
			end
			rec = itemOrRecipe
		else
			itemID = H.posInt(itemOrRecipe.outputItemID or itemOrRecipe.itemID)
			spellID = spellID or H.posInt(itemOrRecipe.spellID)
			if opts.targetQty == nil and itemOrRecipe.targetQty ~= nil then
				local merged = {}
				for k, v in pairs(opts) do merged[k] = v end
				merged.econKey = econKey
				merged.targetQty = itemOrRecipe.targetQty
				if merged.minRestock == nil then merged.minRestock = itemOrRecipe.minRestock end
				if merged.batchSize == nil then merged.batchSize = itemOrRecipe.batchSize end
				if merged.allowUnprofitable == nil then merged.allowUnprofitable = itemOrRecipe.allowUnprofitable end
				if merged.forceOnce == nil then merged.forceOnce = itemOrRecipe.forceOnce end
				merged.spellID = spellID
				merged.profMap = profMap
				merged.now = opts.now
				opts = merged
			end
		end
	else
		itemID = H.posInt(itemOrRecipe)
	end

	if not rec then
		rec = H.resolveRecipe(itemID, spellID, profMap)
	end
	if not rec or not H.isCraftableRecipe(rec) then
		return nil, "not_craftable"
	end

	local outID = H.posInt(rec.outputItemID)
	if not outID then return nil, "not_craftable" end
	local recSpell = H.posInt(rec.spellID) or spellID
	local recipeYield = max(1, floor(H.safeNum(rec.numMade, 1) or 1))

	local st, econ = M.GetStore(econKey)
	local existing = H.getItemEntry(st, outID)
	local entry
	if existing then
		entry = existing
	else
		entry = {
			itemID = outID,
			spellID = recSpell,
			prof = rec.prof,
			targetQty = max(recipeYield, 1),
			minRestock = nil,
			batchSize = nil,
			allowUnprofitable = false,
			forceOnce = false,
			addedAt = H.nowSec(opts.now),
		}
	end

	entry.itemID = outID
	entry.spellID = recSpell or entry.spellID
	entry.prof = rec.prof or entry.prof

	if opts.targetQty ~= nil then
		local tq = H.nonNegInt(opts.targetQty)
		if tq ~= nil then
			entry.targetQty = min(9999, tq)
		end
	elseif not existing then
		entry.targetQty = max(recipeYield, 1)
	end

	if opts.minRestock ~= nil then
		if opts.minRestock == false then
			entry.minRestock = nil
		else
			local mr = H.nonNegInt(opts.minRestock)
			if mr ~= nil then entry.minRestock = min(9999, mr) end
		end
	end
	if opts.batchSize ~= nil then
		if opts.batchSize == false then
			entry.batchSize = nil
		else
			local bs = H.posInt(opts.batchSize)
			if bs ~= nil then entry.batchSize = min(999, bs) end
		end
	end
	if opts.allowUnprofitable ~= nil then
		entry.allowUnprofitable = (opts.allowUnprofitable == true)
	end
	if opts.forceOnce ~= nil then
		entry.forceOnce = (opts.forceOnce == true)
	end

	st.items[tostring(outID)] = nil
	st.items[outID] = entry
	M._mutationRev = (M._mutationRev or 0) + 1
	M._itemListRev = (M._itemListRev or 0) + 1
	H.invalidateSnapshotOnly(econ, true)
	return entry, nil
end

function M.RemoveItem(arg1, arg2)
	local itemID, econKey
	if H.isEconArg(arg1) then
		econKey = arg1
		itemID = arg2
	else
		itemID = arg1
		econKey = arg2
	end
	local id = H.posInt(itemID)
	if not id then return false end
	local st, econ = M.GetStore(econKey)
	local existed = (st.items[id] ~= nil) or (st.items[tostring(id)] ~= nil)
	st.items[id] = nil
	st.items[tostring(id)] = nil
	if existed then
		M._mutationRev = (M._mutationRev or 0) + 1
		M._itemListRev = (M._itemListRev or 0) + 1
		H.invalidateSnapshotOnly(econ, true)
		return true
	end
	return false
end

function M.SetTargetQty(arg1, arg2, arg3)
	local itemID, targetQty, econKey
	if H.isEconArg(arg1) then
		econKey = arg1
		itemID = arg2
		targetQty = arg3
	else
		itemID = arg1
		targetQty = arg2
		econKey = arg3
	end
	local id = H.posInt(itemID)
	local qty = H.nonNegInt(targetQty)
	if not id or qty == nil then return nil end
	local st, econ = M.GetStore(econKey)
	local entry = H.getItemEntry(st, id)
	if not entry then return nil end
	entry.targetQty = min(9999, qty)
	M._mutationRev = (M._mutationRev or 0) + 1
	H.invalidateSnapshotOnly(econ, false)
	return entry.targetQty
end

function M.SetItemConfig(arg1, arg2, arg3)
	local itemID, patch, econKey
	if H.isEconArg(arg1) then
		econKey = arg1
		itemID = arg2
		patch = arg3
	else
		itemID = arg1
		patch = arg2
		econKey = arg3
	end
	local id = H.posInt(itemID)
	if not id or type(patch) ~= "table" or H.isSecret(patch) then return nil end
	local st, econ = M.GetStore(econKey)
	local entry = H.getItemEntry(st, id)
	if not entry then return nil end

	if patch.targetQty ~= nil then
		local tq = H.nonNegInt(patch.targetQty)
		if tq ~= nil then entry.targetQty = min(9999, tq) end
	end
	if patch.clearMinRestock == true or patch.minRestock == false then
		entry.minRestock = nil
	elseif patch.minRestock ~= nil then
		local mr = H.nonNegInt(patch.minRestock)
		if mr ~= nil then entry.minRestock = min(9999, mr) end
	end
	if patch.clearBatchSize == true or patch.batchSize == false then
		entry.batchSize = nil
	elseif patch.batchSize ~= nil then
		local bs = H.posInt(patch.batchSize)
		if bs ~= nil then entry.batchSize = min(999, bs) end
	end
	if patch.allowUnprofitable ~= nil then
		entry.allowUnprofitable = (patch.allowUnprofitable == true)
	end
	if patch.forceOnce ~= nil then
		entry.forceOnce = (patch.forceOnce == true)
	end
	local spellChanged = false
	if patch.spellID ~= nil then
		local sp = H.posInt(patch.spellID)
		if sp then
			local rec = H.resolveRecipe(id, sp, H.getProfMap(nil))
			if rec and H.isCraftableRecipe(rec) then
				local nextSpell = H.posInt(rec.spellID) or sp
				if entry.spellID ~= nextSpell then
					spellChanged = true
				end
				entry.spellID = nextSpell
				entry.prof = rec.prof or entry.prof
			end
		end
	end

	M._mutationRev = (M._mutationRev or 0) + 1
	if spellChanged then
		M._itemListRev = (M._itemListRev or 0) + 1
	end
	H.invalidateSnapshotOnly(econ, spellChanged)
	return entry
end

function M.SetSettings(arg1, arg2)
	local patch, econKey
	if H.isEconArg(arg1) and type(arg2) == "table" then
		econKey = arg1
		patch = arg2
	else
		patch = arg1
		econKey = arg2
	end
	if type(patch) ~= "table" or H.isSecret(patch) then return nil end
	local st, econ = M.GetStore(econKey)
	local s = st.settings

	if patch.upkeepHours ~= nil then
		local uh = H.posNum(patch.upkeepHours)
		if uh then s.upkeepHours = H.clamp(uh, 1, 168) end
	end
	if patch.skipUnprofitable ~= nil then
		s.skipUnprofitable = (patch.skipUnprofitable == true)
	end
	if patch.minRestockPct ~= nil then
		local pct = H.safeNum(patch.minRestockPct, nil)
		if pct ~= nil then s.minRestockPct = H.clamp(pct, 0, 100) end
	end
	if patch.minRestockQty ~= nil then
		local mq = H.posInt(patch.minRestockQty)
		if mq then s.minRestockQty = min(9999, mq) end
	end
	if patch.defaultBatch ~= nil then
		local dbatch = H.posInt(patch.defaultBatch)
		if dbatch then s.defaultBatch = min(999, dbatch) end
	end

	M._mutationRev = (M._mutationRev or 0) + 1
	H.invalidateSnapshotOnly(econ, false)
	return s
end

function M.ApplySuggestedTarget(arg1, arg2, arg3)
	local itemID, econKey, opts
	if H.isEconArg(arg1) then
		econKey = arg1
		itemID = arg2
		opts = arg3
	else
		itemID = arg1
		if type(arg2) == "table" then
			opts = arg2
			econKey = opts.econKey or opts.econ
		else
			econKey = arg2
			opts = arg3
		end
	end
	opts = type(opts) == "table" and opts or {}
	local id = H.posInt(itemID)
	if not id then return nil end
	local st, econ = M.GetStore(econKey)
	local entry = H.getItemEntry(st, id)
	if not entry then return nil end

	local snap = (type(opts.snapshot) == "table" and opts.snapshot.econ == econ) and opts.snapshot or M.BuildSnapshot(econ, opts)
	local row = snap and snap.byItemID and snap.byItemID[id] or nil
	if not row or not row.suggestedTarget then return nil end

	local nextT = H.clamp(floor(row.suggestedTarget + 0.5), 0, 9999)
	entry.targetQty = nextT
	M._mutationRev = (M._mutationRev or 0) + 1
	H.invalidateSnapshotOnly(econ, false)
	return entry.targetQty
end

function M.ApplyAllSuggestedTargets(econKey, opts)
	if type(econKey) == "table" and opts == nil then
		opts = econKey
		econKey = opts.econKey or opts.econ
	end
	opts = type(opts) == "table" and opts or {}
	local st, econ = M.GetStore(econKey)
	local snap = (type(opts.snapshot) == "table" and opts.snapshot.econ == econ) and opts.snapshot or M.BuildSnapshot(econ, opts)

	local changed = 0
	local changedIDs = {}
	for i = 1, #(snap and snap.rows or {}) do
		local row = snap.rows[i]
		local entry = H.getItemEntry(st, row.itemID)
		if entry and row.suggestedTarget ~= nil and row.suggestedTarget >= 0 then
			local nextT = H.clamp(floor(row.suggestedTarget + 0.5), 0, 9999)
			if entry.targetQty ~= nextT then
				entry.targetQty = nextT
				changed = changed + 1
				changedIDs[#changedIDs + 1] = row.itemID
			end
		end
	end
	if changed > 0 then
		M._mutationRev = (M._mutationRev or 0) + 1
		H.invalidateSnapshotOnly(econ, false)
	end
	return changed, changedIDs
end

---------------------------------------------------------------------------------------------------
-- 8. Craftable Search & Starter Seeding
---------------------------------------------------------------------------------------------------
function H.collectCraftableCandidates(profMap)
	local src = ns.RECIPES
	local srcLen = (type(src) == "table") and #src or 0
	local byOut = ns.RECIPES_BY_OUTPUT
	local bySp = ns.RECIPES_BY_SPELL
	local profSig = H.tableSig(profMap)
	local db = _G.MerchantMasterDB
	local allChars = (type(db) == "table" and not H.isSecret(db) and db.craftableAllChars == true) and "1" or "0"
	local recEpoch = H.safeNum(ns.recipeStateEpoch, 0) or 0
	local cc = M._candCache
	if type(cc) == "table"
		and cc.src == src and cc.srcLen == srcLen
		and cc.byOut == byOut and cc.bySp == bySp
		and cc.profSig == profSig
		and cc.allChars == allChars
		and cc.recEpoch == recEpoch then
		return cc.list
	end

	local bestByItem = {}
	local bestScoreByItem = {}

	local function consider(rec)
		if not H.isCraftableRecipe(rec) then return end
		local outID = H.posInt(rec.outputItemID)
		if not outID then return end
		local sc = H.recipeCandidateScore(rec, profMap)
		if H.isRecipeKnown(rec, profMap) then
			sc = sc - 20000
		end
		local prev = bestScoreByItem[outID]
		if prev == nil or sc < prev then
			bestByItem[outID] = rec
			bestScoreByItem[outID] = sc
		end
	end

	if type(src) == "table" and srcLen > 0 then
		for i = 1, srcLen do
			consider(src[i])
		end
	else
		if type(byOut) == "table" then
			for _, list in pairs(byOut) do
				if type(list) == "table" then
					for i = 1, #list do
						consider(list[i])
					end
				end
			end
		end
		if type(bySp) == "table" then
			for _, rec in pairs(bySp) do
				consider(rec)
			end
		end
	end

	local list = {}
	for outID, rec in pairs(bestByItem) do
		local name, icon, quality = H.itemMeta(outID, rec)
		local pLabel = H.profLabel(rec.prof)
		local nameLow = strlower(name)
		local profLow = (type(rec.prof) == "string") and strlower(rec.prof) or ""
		local recipeYield = max(1, floor(H.safeNum(rec.numMade, 1) or 1))
		local rawCd = H.safeNum(rec.cd or rec.cooldown, 0) or 0
		local isLongCD = (rawCd >= M.LONG_CD_SECONDS)
		local cdWindowLabel = nil
		if isLongCD then
			local normLbl = nil
			if type(ns.NormalizeCooldownWindow) == "function" then
				local okN, _, lbl = pcall(ns.NormalizeCooldownWindow, rawCd)
				if okN then normLbl = lbl end
			end
			cdWindowLabel = H.normalizeCDWindowLabel(normLbl, rawCd)
		end
		local recNameLow = (type(rec.recipeName) == "string" and not H.isSecret(rec.recipeName)) and strlower(rec.recipeName) or ""
		list[#list + 1] = {
			itemID = outID,
			spellID = H.posInt(rec.spellID),
			name = name,
			nameLow = nameLow,
			icon = icon,
			quality = quality,
			prof = rec.prof,
			profLow = profLow,
			profLabel = pLabel,
			hayLow = nameLow .. " " .. recNameLow .. " " .. strlower(pLabel) .. " " .. profLow .. " " .. tostring(outID),
			skill = H.safeNum(rec.skill, 1) or 1,
			recipeYield = recipeYield,
			isLongCD = isLongCD,
			cdWindowLabel = cdWindowLabel,
			recipe = rec,
		}
	end
	M._candCache = {
		src = src,
		srcLen = srcLen,
		byOut = byOut,
		bySp = bySp,
		profSig = profSig,
		allChars = allChars,
		recEpoch = recEpoch,
		list = list,
	}
	return list
end

local function searchCraftablesInner(query, opts)
	local st, econ = M.GetStore(opts.econKey or opts.econ)
	local profMap = H.getProfMap(opts)
	local subMode = H.getSubCraftMode()
	local activeEcon = H.detectActiveEcon()
	local db = _G.MerchantMasterDB
	local subOverrides = (type(db) == "table" and not H.isSecret(db) and type(db.subCraftOverrides) == "table" and not H.isSecret(db.subCraftOverrides))
		and db.subCraftOverrides or nil
	local qTrim = H.trim(query or "")
	local qLow = strlower(qTrim)
	local tokens = nil
	if qLow ~= "" then
		tokens = {}
		for tok in qLow:gmatch("%S+") do
			tokens[#tokens + 1] = tok
		end
	end
	local profFilter = (type(opts.prof) == "string" and opts.prof ~= "" and opts.prof ~= "all") and strlower(opts.prof) or nil
	local knownOnly = (opts.knownOnly == true)
	local excludeInBook = (opts.excludeInBook == true)
	local includePricing = (opts.includePricing ~= false)
	local limit = H.posInt(opts.limit) or 80
	if limit > 2500 then limit = 2500 end

	local priceMap = nil
	if includePricing then
		local priceRev = (type(ns.GetPriceDataRevision) == "function" and H.safeNum(ns.GetPriceDataRevision(), 0))
			or H.safeNum(ns.priceCacheEpoch, 0) or 0
		local allChars = (type(db) == "table" and not H.isSecret(db) and db.craftableAllChars == true) and "1" or "0"
		local applyCut = (type(db) == "table" and not H.isSecret(db) and db.applyAHCut == false) and "0" or "1"
		local dynCut = tostring(H.getAHCut(econ))
		local recEpoch = H.safeNum(ns.recipeStateEpoch, 0) or 0
		local pKey = tostring(priceRev) .. "|" .. tostring(subMode) .. "|" .. H.tableSig(subOverrides) .. "|" .. H.tableSig(profMap) .. "|" .. allChars .. "|" .. tostring(recEpoch) .. "|" .. applyCut .. "|" .. dynCut
		local bucket = M._pickerPriceCache[econ]
		if type(bucket) ~= "table" or bucket.key ~= pKey then
			bucket = { key = pKey, byID = {} }
			M._pickerPriceCache[econ] = bucket
		end
		priceMap = bucket.byID
	end

	local candList = H.collectCraftableCandidates(profMap)
	local matched = {}
	for i = 1, #candList do
		local base = candList[i]
		local outID = base.itemID
		local inBook = (H.getItemEntry(st, outID) ~= nil)
		if not (excludeInBook and inBook) then
			local profOk = (not profFilter) or (base.profLow == profFilter)
			if profOk then
				local matchQ = true
				if tokens then
					local hay = base.hayLow
					for ti = 1, #tokens do
						if hay:find(tokens[ti], 1, true) == nil then
							matchQ = false
							break
						end
					end
				end
				if matchQ then
					local isKnown = H.isRecipeKnown(base.recipe, profMap)
					if not (knownOnly and not isKnown) then
						local prefixMatch = (qLow ~= "" and base.nameLow:sub(1, #qLow) == qLow) and true or false
						local pricing = nil
						if includePricing then
							pricing = priceMap[outID]
							if pricing == nil then
								pricing = H.evaluatePricing(outID, base.recipe, econ, profMap, subMode, activeEcon, subOverrides)
								priceMap[outID] = pricing
							end
						end
						matched[#matched + 1] = {
							itemID = outID,
							spellID = base.spellID,
							name = base.name,
							nameLow = base.nameLow,
							icon = base.icon,
							quality = base.quality,
							prof = base.prof,
							profLabel = base.profLabel,
							skill = base.skill,
							recipeYield = base.recipeYield,
							numMade = base.recipeYield,
							isKnown = isKnown,
							inBook = inBook,
							isLongCD = base.isLongCD,
							cdWindowLabel = base.cdWindowLabel,
							sellPriceG = pricing and pricing.sellPriceG or nil,
							craftCostG = pricing and pricing.craftCostG or nil,
							depositG = pricing and pricing.depositG or 0,
							depositRate = pricing and pricing.depositRate or nil,
							applyAHCut = pricing and pricing.applyAHCut,
							ahCutRate = pricing and pricing.ahCutRate or nil,
							ahFeeUnitG = pricing and pricing.ahFeeUnitG or nil,
							profitPerUnitG = pricing and pricing.profitPerUnitG or nil,
							marginPct = pricing and pricing.marginPct or nil,
							_prefixMatch = prefixMatch,
							recipe = base.recipe,
						}
					end
				end
			end
		end
	end

	tsort(matched, function(a, b)
		if a._prefixMatch ~= b._prefixMatch then
			if a._prefixMatch then return true else return false end
		end
		if a.isKnown ~= b.isKnown then
			if a.isKnown then return true else return false end
		end
		local aPos = (a.profitPerUnitG ~= nil and a.profitPerUnitG > 0)
		local bPos = (b.profitPerUnitG ~= nil and b.profitPerUnitG > 0)
		if aPos ~= bPos then
			if aPos then return true else return false end
		end
		local pa = (a.profitPerUnitG ~= nil) and a.profitPerUnitG or -1e12
		local pb = (b.profitPerUnitG ~= nil) and b.profitPerUnitG or -1e12
		if pa ~= pb then
			if pa > pb then return true else return false end
		end
		if a.nameLow ~= b.nameLow then
			if a.nameLow < b.nameLow then return true else return false end
		end
		if a.itemID < b.itemID then return true else return false end
	end)

	local totalMatched = #matched
	local out = {}
	local n = min(limit, totalMatched)
	for i = 1, n do
		local c = matched[i]
		c._prefixMatch = nil
		out[i] = c
	end
	return out, totalMatched
end

function M.SearchCraftables(query, opts)
	if type(query) == "table" and opts == nil then
		opts = query
		query = opts.query or opts.search or ""
	end
	opts = type(opts) == "table" and opts or {}
	local _, econ = M.GetStore(opts.econKey or opts.econ)
	return H.withEval(econ, searchCraftablesInner, query, opts)
end

function M.SeedStarterRecipes(econKey, opts)
	if type(econKey) == "table" and opts == nil then
		opts = econKey
		econKey = opts.econKey or opts.econ
	end
	opts = type(opts) == "table" and opts or {}
	local st, econ = M.GetStore(econKey)
	local count = H.posInt(opts.count or opts.limit) or 5
	local candidates = M.SearchCraftables("", {
		econKey = econ,
		excludeInBook = true,
		includePricing = true,
		limit = H.posInt(opts.searchLimit) or 2500,
		profMap = opts.profMap,
	})

	-- Enrich candidates with Moat tier & leveling-byproduct exclusion (Track D)
	local cd = ns.CraftDefense
	for i = 1, #candidates do
		local c = candidates[i]
		if c.moatTier == nil and cd then
			if type(cd.GetItemMoatTier) == "function" and c.itemID then
				c.moatTier = cd.GetItemMoatTier(c.itemID)
			elseif type(cd.GetRecipeMoatTier) == "function" and c.recipe then
				c.moatTier = cd.GetRecipeMoatTier(c.recipe)
			end
		end
		if c.isLevelingRisk == nil and cd and type(cd.ClassifyLevelingByproduct) == "function" and c.itemID then
			local rawLvl, lvlReason = cd.ClassifyLevelingByproduct(c.itemID, econ)
			c.isLevelingRisk = (c.moatTier == nil or c.moatTier < 3)
				and rawLvl == true
				and lvlReason ~= "STRUCTURAL_RAW_UPCYCLE"
				and lvlReason ~= "STRUCTURAL_XMUTE"
				and lvlReason ~= "HYBRID_MOAT_OVERRIDE"
		end
	end

	local picks = {}
	local pickedSet = {}
	local function addFromFilter(fn)
		for i = 1, #candidates do
			if #picks >= count then return end
			local c = candidates[i]
			if not pickedSet[c.itemID] and not c.isLevelingRisk and fn(c) then
				pickedSet[c.itemID] = true
				picks[#picks + 1] = c
			end
		end
	end

	-- Tier 1a: known, non-long-CD, strictly profitable, Moat >= 2 (durable moats first)
	addFromFilter(function(c)
		return c.isKnown == true and not c.isLongCD and c.profitPerUnitG ~= nil and c.profitPerUnitG > 0
			and (c.moatTier or 0) >= 2
	end)
	-- Tier 1b: known, non-long-CD, strictly profitable (M0/M1 fallback)
	addFromFilter(function(c)
		return c.isKnown == true and not c.isLongCD and c.profitPerUnitG ~= nil and c.profitPerUnitG > 0
	end)
	-- Tier 2a: any craftable, non-long-CD, strictly profitable, Moat >= 2 (unless knownOnly)
	if not opts.knownOnly then
		addFromFilter(function(c)
			return not c.isLongCD and c.profitPerUnitG ~= nil and c.profitPerUnitG > 0
				and (c.moatTier or 0) >= 2
		end)
		-- Tier 2b: any craftable, non-long-CD, strictly profitable (M0/M1 fallback)
		addFromFilter(function(c)
			return not c.isLongCD and c.profitPerUnitG ~= nil and c.profitPerUnitG > 0
		end)
	end
	-- Tier 3: known non-long-CD unpriced or break-even, excluding negative-profit losses (unless requireProfit)
	if not opts.requireProfit then
		addFromFilter(function(c)
			return c.isKnown == true and not c.isLongCD and (c.profitPerUnitG == nil or c.profitPerUnitG >= 0)
		end)
	end

	local addedIDs = {}
	local defaultBase = H.posInt(opts.defaultTargetQty) or 4
	local suppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)

	for i = 1, #picks do
		local c = picks[i]
		local y = max(1, c.recipeYield or 1)
		local initTarget = H.ceilClean(defaultBase / y) * y
		if not suppressed and ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocity) == "function" then
			local okV, vel = pcall(ns.Pricing.GetItemSnapshotVelocity, c.itemID, econ)
			if okV and type(vel) == "table" and not H.isSecret(vel) then
				local obsH = H.safeNum(vel.obsHours, nil)
				local conf = H.safeNum(vel.confidence, nil)
				local estD = H.posNum(vel.estDailySold)
				if estD and (obsH == nil or obsH >= 1) and (conf == nil or conf > 0) then
					local effTier = c.moatTier
					local share = (effTier == 0 and 0.06) or (effTier == 1 and 0.10) or 0.15
					local rawR = ((estD * share / 24.0) * (st.settings.upkeepHours or 8)) / y
					initTarget = H.clamp(H.ceilClean(rawR) * y, y, 20 * y)
				end
			end
		end
		local entry = M.AddRecipe(c.recipe, econ, { targetQty = initTarget, profMap = opts.profMap })
		if entry then
			addedIDs[#addedIDs + 1] = c.itemID
		end
	end

	return #addedIDs, addedIDs
end

---------------------------------------------------------------------------------------------------
-- 9. Idempotent Craft Queue Synchronization
---------------------------------------------------------------------------------------------------
function H.isSharedGroupBusy(queue, sharedGroup, ownSpellID, ownItemID, profMap, econ)
	if not sharedGroup or type(queue) ~= "table" then return false end
	for i = 1, #queue do
		local q = queue[i]
		if type(q) == "table" and not H.isSecret(q) and (H.safeNum(q.qty, 0) or 0) > 0 then
			local qEcon = (not H.isSecret(q.econ) and type(q.econ) == "string" and q.econ ~= "") and q.econ or nil
			if not (type(econ) == "string" and econ ~= "" and qEcon ~= nil and qEcon ~= econ) then
				if not H.queueEntryMatches(q, ownSpellID, ownItemID, econ) then
					local qRec = H.resolveRecipe(q.outputItemID or q.itemID, q.spellID, profMap)
					if not qRec and type(ns.ResolveCraftingOrderRecipe) == "function" then
						local okR, resolved = pcall(ns.ResolveCraftingOrderRecipe, q, profMap, false)
						if okR and type(resolved) == "table" then qRec = resolved end
					end
					if qRec then
						local _, otherGrp = H.getCooldownGuard(qRec)
						if otherGrp == sharedGroup then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

function H.upsertQueueEntry(queue, row, desiredQty, econ, isForced)
	local rec = row.recipe
	local spellID = row.spellID
	local itemID = row.itemID
	local matchIdx = nil

	for i = #queue, 1, -1 do
		if H.queueEntryMatches(queue[i], spellID, itemID, econ) then
			if matchIdx == nil then
				matchIdx = i
			else
				-- Deduplicate extra matching rows cleanly
				tremove(queue, matchIdx)
				matchIdx = i
			end
		end
	end

	if matchIdx then
		local entry = queue[matchIdx]
		local prevQty = max(0, floor((H.safeNum(entry.qty, 0) or 0) + 0.5))
		entry.qty = desiredQty
		entry.idx = (rec and rec.idx) or entry.idx
		entry.spellID = spellID or entry.spellID
		entry.outputItemID = itemID or entry.outputItemID
		entry.prof = (rec and rec.prof) or entry.prof
		if type(econ) == "string" and econ ~= "" then
			entry.econ = econ
		end
		if isForced == true and (entry.source == "stock_book" or entry.source == "stock_book_forced") then
			entry.source = "stock_book_forced"
			entry.forced = true
		end
		if entry.reusedQty and entry.reusedQty > desiredQty then
			entry.reusedQty = desiredQty
		end
		if prevQty ~= desiredQty then
			return "updated"
		end
		return "unchanged"
	end

	queue[#queue + 1] = {
		idx = rec and rec.idx or nil,
		spellID = spellID,
		outputItemID = itemID,
		prof = rec and rec.prof or nil,
		qty = desiredQty,
		source = (isForced == true) and "stock_book_forced" or "stock_book",
		forced = (isForced == true) and true or nil,
		econ = econ,
	}
	return "added"
end

function M.QueueRestocks(econKey, opts)
	if type(econKey) == "table" and opts == nil then
		opts = econKey
		econKey = opts.econKey or opts.econ
	end
	opts = type(opts) == "table" and opts or {}

	local st, econ = M.GetStore(econKey)
	if type(_G.MerchantMasterDB) ~= "table" then
		_G.MerchantMasterDB = {}
	end
	local db = _G.MerchantMasterDB
	if type(db.craftOrderQueue) ~= "table" then
		db.craftOrderQueue = {}
	end
	local queue = db.craftOrderQueue
	local profMap = H.getProfMap(opts)
	local thisCharOnly = (opts.charScope == "this" or opts.thisCharOnly == true)

	local snap = M.BuildSnapshot(econ, { profMap = profMap, liveProfMap = opts.liveProfMap, now = opts.now })
	local targetItemID = H.posInt(opts.itemID)

	local addedCount, updatedCount, unchangedCount, prunedCount = 0, 0, 0, 0
	local skippedLoss, skippedGap, skippedNoPrice, skippedCooldown = 0, 0, 0, 0
	local clearedForceOnce = false
	local totalUnits = 0
	local queuedItems = {}

	if targetItemID then
		local row = snap.byItemID[targetItemID]
		if row then
			local desiredQty = 0
			if row.status == M.STATUS.RESTOCK then
				desiredQty = row.queueQty
			elseif opts.force == true then
				if row.rawShortfall > 0 then
					desiredQty = (row.toMake and row.toMake > 0) and row.toMake
						or (H.ceilClean(row.rawShortfall / row.batchStep) * row.batchStep)
				elseif opts.qty ~= nil then
					desiredQty = H.posInt(opts.qty) or 0
				end
			elseif opts.bypassMin == true and row.status == M.STATUS.BELOW_MIN then
				if row.profitPerUnitG == nil and not row.allowUnprofitable then
					skippedNoPrice = 1
				elseif row.profitPerUnitG ~= nil and row.profitPerUnitG < 0 and st.settings.skipUnprofitable and not row.allowUnprofitable then
					skippedLoss = 1
				elseif row.rawShortfall > 0 then
					desiredQty = H.ceilClean(row.rawShortfall / row.batchStep) * row.batchStep
				end
			else
				if row.status == M.STATUS.SKIP_LOSS then
					skippedLoss = 1
				elseif row.status == M.STATUS.BELOW_MIN then
					skippedGap = 1
				elseif row.status == M.STATUS.NO_PRICE then
					skippedNoPrice = 1
				end
			end

			if desiredQty > 0 then
				local cdCap = max(1, row.recipeYield or 1)
				if row.isLongCD and desiredQty > cdCap then
					desiredQty = cdCap
				end
				if (row.onCooldown and opts.force ~= true)
					or (row.cdSharedGroup and H.isSharedGroupBusy(queue, row.cdSharedGroup, row.spellID, row.itemID, profMap, econ)) then
					skippedCooldown = 1
				else
					local isForced = (opts.force == true)
						or (opts.bypassMin == true and row.status == M.STATUS.BELOW_MIN)
						or (row.forceOnce == true and row.rawShortfall < row.effMin)
					local op = H.upsertQueueEntry(queue, row, desiredQty, econ, isForced)
					if op == "added" then
						addedCount = 1
					elseif op == "updated" then
						updatedCount = 1
					else
						unchangedCount = 1
					end
					local entry = H.getItemEntry(st, row.itemID)
					if entry and entry.forceOnce == true then
						entry.forceOnce = false
						clearedForceOnce = true
					end
					totalUnits = desiredQty
					queuedItems[1] = {
						itemID = row.itemID,
						spellID = row.spellID,
						qty = desiredQty,
						craftsNeeded = max(1, H.ceilClean(desiredQty / max(1, row.recipeYield or 1))),
						name = row.name,
					}
				end
			end
		end
	else
		-- Restock All: build active restock set and clear completed forceOnce flags
		local activeRows = {}
		for i = 1, #snap.rows do
			local row = snap.rows[i]
			if not thisCharOnly or row.isThisChar == true then
				if row.rawShortfall == 0 then
					local entry = H.getItemEntry(st, row.itemID)
					if entry and entry.forceOnce == true then
						entry.forceOnce = false
						clearedForceOnce = true
					end
				end
				if row.status == M.STATUS.RESTOCK and row.queueQty > 0 then
					if row.onCooldown then
						skippedCooldown = skippedCooldown + 1
					else
						activeRows[#activeRows + 1] = row
					end
				elseif row.status == M.STATUS.SKIP_LOSS then
					skippedLoss = skippedLoss + 1
				elseif row.status == M.STATUS.BELOW_MIN then
					skippedGap = skippedGap + 1
				elseif row.status == M.STATUS.NO_PRICE then
					skippedNoPrice = skippedNoPrice + 1
				end
			end
		end

		-- Prune stale Stock Book entries:
		-- - unforced source == "stock_book": prune unless still in activeRows (or non-thisChar active restock when scoped to This Character)
		-- - user-forced source == "stock_book_forced" / q.forced == true: preserve while in book with rawShortfall > 0
		for i = #queue, 1, -1 do
			local q = queue[i]
			if type(q) == "table" and (q.source == "stock_book" or q.source == "stock_book_forced") and (q.econ == nil or q.econ == econ) then
				local isForcedQ = (q.source == "stock_book_forced" or q.forced == true)
				local keep = false
				if isForcedQ then
					for j = 1, #snap.rows do
						local sr = snap.rows[j]
						if H.queueEntryMatches(q, sr.spellID, sr.itemID, econ) then
							if (sr.rawShortfall or 0) > 0 then
								keep = true
							end
							break
						end
					end
				else
					for j = 1, #activeRows do
						local ar = activeRows[j]
						if H.queueEntryMatches(q, ar.spellID, ar.itemID, econ) then
							keep = true
							break
						end
					end
					if not keep and thisCharOnly then
						for j = 1, #snap.rows do
							local sr = snap.rows[j]
							if sr.isThisChar ~= true and H.queueEntryMatches(q, sr.spellID, sr.itemID, econ) then
								if sr.status == M.STATUS.RESTOCK and (sr.queueQty or 0) > 0 and sr.onCooldown ~= true then
									keep = true
								end
								break
							end
						end
					end
				end
				if not keep then
					tremove(queue, i)
					prunedCount = prunedCount + 1
				end
			end
		end

		-- Upsert each active restock row with cooldown & shared transmute enforcement
		for i = 1, #activeRows do
			local row = activeRows[i]
			local desiredQty = row.queueQty
			local cdCap = max(1, row.recipeYield or 1)
			if row.isLongCD and desiredQty > cdCap then
				desiredQty = cdCap
			end
			if row.onCooldown or (row.cdSharedGroup and H.isSharedGroupBusy(queue, row.cdSharedGroup, row.spellID, row.itemID, profMap, econ)) then
				skippedCooldown = skippedCooldown + 1
			else
				local rowForced = (row.forceOnce == true and row.rawShortfall < row.effMin)
				local op = H.upsertQueueEntry(queue, row, desiredQty, econ, rowForced)
				if op == "added" then
					addedCount = addedCount + 1
				elseif op == "updated" then
					updatedCount = updatedCount + 1
				else
					unchangedCount = unchangedCount + 1
				end
				local entry = H.getItemEntry(st, row.itemID)
				if entry and entry.forceOnce == true then
					entry.forceOnce = false
					clearedForceOnce = true
				end
				totalUnits = totalUnits + desiredQty
				queuedItems[#queuedItems + 1] = {
					itemID = row.itemID,
					spellID = row.spellID,
					qty = desiredQty,
					craftsNeeded = max(1, H.ceilClean(desiredQty / max(1, row.recipeYield or 1))),
					name = row.name,
				}
			end
		end
	end

	local queueMutated = (addedCount + updatedCount + prunedCount > 0) or clearedForceOnce
	if queueMutated then
		M._mutationRev = (M._mutationRev or 0) + 1
		H.invalidateSnapshotOnly(econ, false)
	end

	local result = {
		econ = econ,
		queued = #queuedItems,
		added = addedCount,
		updated = updatedCount,
		unchanged = unchangedCount,
		pruned = prunedCount,
		skippedLoss = skippedLoss,
		skippedGap = skippedGap,
		skippedNoPrice = skippedNoPrice,
		skippedCooldown = skippedCooldown,
		totalUnits = totalUnits,
		items = queuedItems,
	}

	if queueMutated then
		if type(opts.onQueueChanged) == "function" then
			pcall(opts.onQueueChanged, result)
		elseif opts.skipSync ~= true and ns.app and type(ns.app.syncUnifiedShoppingList) == "function" then
			pcall(ns.app.syncUnifiedShoppingList)
		end
	end

	return result
end

---------------------------------------------------------------------------------------------------
-- 10. Quick Refresh Item Collection (Mirroring UI_Watchlist.lua)
---------------------------------------------------------------------------------------------------
function M.CollectQuickRefreshItems(econKey, opts)
	local st, econ = M.GetStore(econKey)
	local list = type(ns.RECIPES) == "table" and ns.RECIPES or nil
	local recCount = list and #list or 0
	local vendorTbl = ns.VENDOR_REAGENTS
	local sellableFn = ns.IsItemSellable
	local profMap = H.getProfMap(opts)
	local profSig = H.tableSig(profMap)
	local cached = M._qrCache[econ]
	if type(cached) == "table"
		and cached.itemListRev == M._itemListRev
		and cached.store == st
		and cached.recipesRef == list
		and cached.recipesCount == recCount
		and cached.vendorRef == vendorTbl
		and cached.sellableFn == sellableFn
		and cached.profSig == profSig then
		return cached.ids
	end

	local ids, seen = {}, {}
	local entryIDs = {}
	local entryByID = {}
	local entryIsNumeric = {}
	for rawKey, entry in pairs(st.items) do
		if type(entry) == "table" and not H.isSecret(entry) then
			local id = H.posInt(rawKey) or H.posInt(entry.itemID)
			if id then
				local isNum = (type(rawKey) == "number" and rawKey == id)
				if not entryByID[id] then
					entryByID[id] = entry
					entryIsNumeric[id] = isNum
					entryIDs[#entryIDs + 1] = id
				elseif isNum and not entryIsNumeric[id] then
					entryByID[id] = entry
					entryIsNumeric[id] = true
				end
			end
		end
	end
	if #entryIDs == 0 then
		M._qrCache[econ] = {
			ids = ids,
			itemListRev = M._itemListRev,
			store = st,
			recipesRef = list,
			recipesCount = recCount,
			vendorRef = vendorTbl,
			sellableFn = sellableFn,
			profSig = profSig,
		}
		return ids
	end
	tsort(entryIDs)

	local function addID(rawID)
		local id = H.posInt(rawID)
		if not id or seen[id] then return end
		if type(vendorTbl) == "table" and vendorTbl[id] ~= nil then return end
		if not H.isItemSellableFast(id) then return end
		seen[id] = true
		ids[#ids + 1] = id
	end

	local function addTradeableScroll(recObj)
		if type(recObj) ~= "table" or H.isSecret(recObj) then return end
		local vellumID = H.posInt(recObj.vellumItemID or recObj.enchantItemID)
		if vellumID then addID(vellumID) end
		local sid = H.posInt(recObj.recipeItemID)
		if not sid then return end
		local acq = recObj.acqType
		if recObj.source == "camp" or acq == "camp" or acq == "vendor"
			or acq == "trainer" or acq == "quest" or acq == "drop_bop" then
			return
		end
		if (H.safeNum(recObj.favorCost, 0) or 0) > 0 or (H.safeNum(recObj.recipeVendorPrice, 0) or 0) > 0 then
			return
		end
		addID(sid)
	end

	local visitedDepth = {}
	local inStack = {}
	local subRecCache = {}
	local function walkRecipe(recObj, depth)
		if type(recObj) ~= "table" or H.isSecret(recObj) then return end
		if inStack[recObj] then return end
		local prevDepth = visitedDepth[recObj]
		if prevDepth ~= nil and prevDepth <= depth then return end
		visitedDepth[recObj] = depth
		inStack[recObj] = true
		addID(recObj.outputItemID)
		local rList = recObj.reagents
		if type(ns.ResolveRecipeReagents) == "function" then
			local okR, resolved = pcall(ns.ResolveRecipeReagents, recObj)
			if okR and type(resolved) == "table" and not H.isSecret(resolved) then
				rList = resolved
			end
		end
		if type(rList) == "table" then
			for i = 1, #rList do
				local rg = rList[i]
				if type(rg) == "table" and not H.isSecret(rg) and not rg.isVendor then
					local rid = H.posInt(rg.itemID or rg.id or rg[1])
					if rid and not (type(vendorTbl) == "table" and vendorTbl[rid] ~= nil) then
						addID(rid)
						if depth < 4 then
							local subRec = subRecCache[rid]
							if subRec == nil then
								subRec = H.resolveRecipe(rid, nil, profMap)
								if not subRec and type(ns.RECIPES_BY_OUTPUT) == "table" then
									local outList = ns.RECIPES_BY_OUTPUT[rid]
									if type(outList) == "table" then subRec = outList[1] end
								end
								subRecCache[rid] = subRec or false
							end
							if subRec then
								walkRecipe(subRec, depth + 1)
							end
						end
					end
				end
			end
		end
		inStack[recObj] = nil
	end

	for i = 1, #entryIDs do
		local id = entryIDs[i]
		local entry = entryByID[id]
		addID(id)
		local rec = H.resolveRecipe(id, entry.spellID, profMap)
		if rec then
			addTradeableScroll(rec)
			walkRecipe(rec, 0)
		end
	end

	M._qrCache[econ] = {
		ids = ids,
		itemListRev = M._itemListRev,
		store = st,
		recipesRef = list,
		recipesCount = recCount,
		vendorRef = vendorTbl,
		sellableFn = sellableFn,
		profSig = profSig,
	}
	return ids
end

return M
