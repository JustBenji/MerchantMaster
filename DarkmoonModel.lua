-- MerchantMaster DarkmoonModel.lua
-- Darkmoon Faire Prize Ticket turn-in catalog, Craft vs Buy AH cost-per-ticket model,
-- target ticket estimator, and buyer-list builder.
-- Pure ASCII, Lua 5.1 safe (locals <= 150, upvalues <= 40).

local _, ns = ...
ns = ns or {}

local DM = ns.DarkmoonModel or {}
ns.DarkmoonModel = DM

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local lower, find = string.lower, string.find
local ipairs, pairs, pcall, tsort = ipairs, pairs, pcall, table.sort

ns.DARKMOON_TICKET_ITEM_ID = 19182
if type(ns.RegisterItem) == "function" then
	ns.RegisterItem(ns.DARKMOON_TICKET_ITEM_ID, "Darkmoon Faire Prize Ticket")
end

-- Gelvas Grimegate ticket rewards reference (for presets and tooltips)
ns.DARKMOON_REWARDS = {
	{ tickets = 5,    itemID = 19295, name = "Darkmoon Flower",        note = "Held off-hand flower" },
	{ tickets = 10,   itemID = 19292, name = "Last Month's Mutton",    note = "Novelty food weapon" },
	{ tickets = 12,   itemID = 19293, name = "Last Year's Mutton",     note = "Novelty food weapon" },
	{ tickets = 50,   itemID = 19291, name = "Darkmoon Storage Box",   note = "14-slot bag (50 tickets)" },
	{ tickets = 1200, itemID = 19491, name = "Amulet of the Darkmoon", note = "Level 60 epic melee/agi neck (1,200 tickets)" },
	{ tickets = 1200, itemID = 19426, name = "Orb of the Darkmoon",    note = "Level 60 epic caster/healer neck (1,200 tickets)" },
}

-- All 21 repeatable Darkmoon Faire Prize Ticket turn-ins + Morja's Dark Iron Ale Mug pet turn-in.
-- Every ticket quest awards +100 Darkmoon Faire reputation up to repCutoff; Tier 5 repeats for tickets past rep cap.
ns.DARKMOON_TURNINS = {
	-- Yebb Neblegear (Beast Drops)
	{
		itemID = 5134, name = "Small Furry Paw", npc = "Yebb Neblegear", npcShort = "Yebb",
		category = "Beast Drops", prof = "farm", craftable = false,
		tier = 1, qty = 5, tickets = 1, minLevel = 1,
		repPerTurnIn = 100, repCutoff = 500, repCutoffLabel = "Neutral 500", repeatableAtCap = false,
	},
	{
		itemID = 11407, name = "Torn Bear Pelt", npc = "Yebb Neblegear", npcShort = "Yebb",
		category = "Beast Drops", prof = "farm", craftable = false,
		tier = 2, qty = 5, tickets = 4, minLevel = 10,
		repPerTurnIn = 100, repCutoff = 1100, repCutoffLabel = "Neutral 1,100", repeatableAtCap = false,
	},
	{
		itemID = 4582, name = "Soft Bushy Tail", npc = "Yebb Neblegear", npcShort = "Yebb",
		category = "Beast Drops", prof = "farm", craftable = false,
		tier = 3, qty = 5, tickets = 8, minLevel = 20,
		repPerTurnIn = 100, repCutoff = 1700, repCutoffLabel = "Neutral 1,700", repeatableAtCap = false,
	},
	{
		itemID = 5117, name = "Vibrant Plume", npc = "Yebb Neblegear", npcShort = "Yebb",
		category = "Beast Drops", prof = "farm", craftable = false,
		tier = 4, qty = 5, tickets = 12, minLevel = 30,
		repPerTurnIn = 100, repCutoff = 2500, repCutoffLabel = "Neutral 2,500", repeatableAtCap = false,
	},
	{
		itemID = 11404, name = "Evil Bat Eye", npc = "Yebb Neblegear", npcShort = "Yebb",
		category = "Beast Drops", prof = "farm", craftable = false,
		tier = 5, qty = 10, tickets = 20, minLevel = 40,
		repPerTurnIn = 100, repCutoff = 5999, repCutoffLabel = "Unlimited (T5)", repeatableAtCap = true,
	},
	{
		itemID = 19933, name = "Glowing Scorpid Blood", npc = "Yebb Neblegear", npcShort = "Yebb",
		category = "Beast Drops", prof = "farm", craftable = false,
		tier = 5, qty = 10, tickets = 20, minLevel = 40,
		repPerTurnIn = 100, repCutoff = 5999, repCutoffLabel = "Unlimited (T5)", repeatableAtCap = true,
	},

	-- Kerri Hicks (Blacksmithing)
	{
		itemID = 3240, name = "Coarse Weightstone", npc = "Kerri Hicks", npcShort = "Kerri",
		category = "Blacksmithing", prof = "blacksmithing", craftable = true,
		tier = 1, qty = 10, tickets = 1, minLevel = 1,
		repPerTurnIn = 100, repCutoff = 500, repCutoffLabel = "Neutral 500", repeatableAtCap = false,
	},
	{
		itemID = 3486, name = "Heavy Grinding Stone", npc = "Kerri Hicks", npcShort = "Kerri",
		category = "Blacksmithing", prof = "blacksmithing", craftable = true,
		tier = 2, qty = 7, tickets = 4, minLevel = 10,
		repPerTurnIn = 100, repCutoff = 1100, repCutoffLabel = "Neutral 1,100", repeatableAtCap = false,
	},
	{
		itemID = 3835, name = "Green Iron Bracers", npc = "Kerri Hicks", npcShort = "Kerri",
		category = "Blacksmithing", prof = "blacksmithing", craftable = true,
		tier = 3, qty = 3, tickets = 8, minLevel = 20,
		repPerTurnIn = 100, repCutoff = 1700, repCutoffLabel = "Neutral 1,700", repeatableAtCap = false,
	},
	{
		itemID = 7945, name = "Big Black Mace", npc = "Kerri Hicks", npcShort = "Kerri",
		category = "Blacksmithing", prof = "blacksmithing", craftable = true,
		tier = 4, qty = 1, tickets = 12, minLevel = 30,
		repPerTurnIn = 100, repCutoff = 2500, repCutoffLabel = "Neutral 2,500", repeatableAtCap = false,
	},
	{
		itemID = 12644, name = "Dense Grinding Stone", npc = "Kerri Hicks", npcShort = "Kerri",
		category = "Blacksmithing", prof = "blacksmithing", craftable = true,
		tier = 5, qty = 8, tickets = 20, minLevel = 40,
		repPerTurnIn = 100, repCutoff = 5999, repCutoffLabel = "Unlimited (T5)", repeatableAtCap = true,
	},

	-- Rinling (Engineering)
	{
		itemID = 4363, name = "Copper Modulator", npc = "Rinling", npcShort = "Rinling",
		category = "Engineering", prof = "engineering", craftable = true,
		tier = 1, qty = 5, tickets = 1, minLevel = 1,
		repPerTurnIn = 100, repCutoff = 500, repCutoffLabel = "Neutral 500", repeatableAtCap = false,
	},
	{
		itemID = 4375, name = "Whirring Bronze Gizmo", npc = "Rinling", npcShort = "Rinling",
		category = "Engineering", prof = "engineering", craftable = true,
		tier = 2, qty = 7, tickets = 4, minLevel = 10,
		repPerTurnIn = 100, repCutoff = 1100, repCutoffLabel = "Neutral 1,100", repeatableAtCap = false,
	},
	{
		itemID = 9313, name = "Green Firework", npc = "Rinling", npcShort = "Rinling",
		category = "Engineering", prof = "engineering", craftable = true,
		tier = 3, qty = 36, tickets = 8, minLevel = 20,
		repPerTurnIn = 100, repCutoff = 1700, repCutoffLabel = "Neutral 1,700", repeatableAtCap = false,
	},
	{
		itemID = 11590, name = "Mechanical Repair Kit", npc = "Rinling", npcShort = "Rinling",
		category = "Engineering", prof = "engineering", craftable = true,
		tier = 4, qty = 6, tickets = 12, minLevel = 30,
		repPerTurnIn = 100, repCutoff = 2500, repCutoffLabel = "Neutral 2,500", repeatableAtCap = false,
	},
	{
		itemID = 15994, name = "Thorium Widget", npc = "Rinling", npcShort = "Rinling",
		category = "Engineering", prof = "engineering", craftable = true,
		tier = 5, qty = 6, tickets = 20, minLevel = 40,
		repPerTurnIn = 100, repCutoff = 5999, repCutoffLabel = "Unlimited (T5)", repeatableAtCap = true,
	},

	-- Chronos (Leatherworking)
	{
		itemID = 2309, name = "Embossed Leather Boots", npc = "Chronos", npcShort = "Chronos",
		category = "Leatherworking", prof = "leatherworking", craftable = true,
		tier = 1, qty = 3, tickets = 1, minLevel = 1,
		repPerTurnIn = 100, repCutoff = 500, repCutoffLabel = "Neutral 500", repeatableAtCap = false,
	},
	{
		itemID = 2314, name = "Toughened Leather Armor", npc = "Chronos", npcShort = "Chronos",
		category = "Leatherworking", prof = "leatherworking", craftable = true,
		tier = 2, qty = 3, tickets = 4, minLevel = 10,
		repPerTurnIn = 100, repCutoff = 1100, repCutoffLabel = "Neutral 1,100", repeatableAtCap = false,
	},
	{
		itemID = 5739, name = "Barbaric Harness", npc = "Chronos", npcShort = "Chronos",
		category = "Leatherworking", prof = "leatherworking", craftable = true,
		tier = 3, qty = 3, tickets = 8, minLevel = 20,
		repPerTurnIn = 100, repCutoff = 1700, repCutoffLabel = "Neutral 1,700", repeatableAtCap = false,
	},
	{
		itemID = 8185, name = "Turtle Scale Leggings", npc = "Chronos", npcShort = "Chronos",
		category = "Leatherworking", prof = "leatherworking", craftable = true,
		tier = 4, qty = 1, tickets = 12, minLevel = 30,
		repPerTurnIn = 100, repCutoff = 2500, repCutoffLabel = "Neutral 2,500", repeatableAtCap = false,
	},
	{
		itemID = 15564, name = "Rugged Armor Kit", npc = "Chronos", npcShort = "Chronos",
		category = "Leatherworking", prof = "leatherworking", craftable = true,
		tier = 5, qty = 8, tickets = 20, minLevel = 40,
		repPerTurnIn = 100, repCutoff = 5999, repCutoffLabel = "Unlimited (T5)", repeatableAtCap = true,
	},

	-- Morja (Spawn of Jubjub Pet Quest)
	{
		itemID = 11325, name = "Dark Iron Ale Mug", npc = "Morja", npcShort = "Morja",
		category = "Jubling Pet", prof = "special", craftable = false, isSpecialPet = true,
		tier = 0, qty = 1, tickets = 0, minLevel = 1,
		repPerTurnIn = 0, repCutoff = 0, repCutoffLabel = "Jubling Pet",
		rewardNote = "Spawn of Jubjub: toss mugs to lure Jubjub to Morja for Unhatched Jubling Egg (0 tickets; bring 2+ mugs)",
		repeatableAtCap = false,
	},
}

DM.BY_ITEM_ID = {}
for _, entry in ipairs(ns.DARKMOON_TURNINS) do
	DM.BY_ITEM_ID[entry.itemID] = entry
	if type(ns.RegisterItem) == "function" then
		ns.RegisterItem(entry.itemID, entry.name)
	end
end

DM.TIER_FILTERS = {
	{ key = "all",       label = "All (22)" },
	{ key = "unlimited", label = "Unlim T5 (5)" },
	{ key = "t14",       label = "T1-T4 (16)" },
	{ key = "tickets",   label = "Tickets (21)" },
}

DM.NPC_FILTERS = {
	{ key = "all",            label = "All NPCs" },
	{ key = "Yebb Neblegear", label = "Yebb" },
	{ key = "Kerri Hicks",    label = "Kerri" },
	{ key = "Rinling",        label = "Rinling" },
	{ key = "Chronos",        label = "Chronos" },
	{ key = "Morja",          label = "Morja" },
}

DM.MODES = {
	{ key = "cheapest", label = "Mode: Best" },
	{ key = "buy",      label = "Mode: Buy AH" },
	{ key = "craft",    label = "Mode: Craft" },
}

local PROF_SHORT = {
	farm = "Beast",
	blacksmithing = "BS",
	engineering = "Eng",
	leatherworking = "LW",
	special = "Pet",
}

local function isSecret(v)
	if _G.issecretvalue then
		local ok, res = pcall(_G.issecretvalue, v)
		if ok and res then return true end
	end
	if type(v) == "table" and _G.issecrettable then
		local ok, res = pcall(_G.issecrettable, v)
		if ok and res then return true end
	end
	return false
end

local function safeNum(v)
	if isSecret(v) then return nil end
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then
		return nil
	end
	return n
end

local function safeStr(v, fallback)
	if isSecret(v) or v == nil then return fallback end
	return tostring(v)
end

local function safeTable(v)
	if isSecret(v) or type(v) ~= "table" then return nil end
	return v
end

local function matchesTierFilter(entry, tierFilter)
	if tierFilter == "unlimited" then
		return entry.repeatableAtCap == true
	elseif tierFilter == "t14" then
		return (not entry.isSpecialPet) and (entry.tier or 0) >= 1 and (entry.tier or 0) <= 4
	elseif tierFilter == "tickets" then
		return (not entry.isSpecialPet) and (entry.tickets or 0) > 0
	end
	return true
end

local function matchesNpcFilter(entry, npcFilter)
	if not npcFilter or npcFilter == "all" then return true end
	return entry.npc == npcFilter
end

local function matchesSearch(entry, itemName, needle)
	if needle == "" then return true end
	local tierText = entry.isSpecialPet and "pet jubjub" or ("t" .. tostring(entry.tier or 0))
	if find(lower(itemName or entry.name or ""), needle, 1, true) then return true end
	if find(lower(entry.npc or ""), needle, 1, true) then return true end
	if find(lower(entry.category or ""), needle, 1, true) then return true end
	if find(tierText, needle, 1, true) then return true end
	return false
end

local function chooseMode(buyTurnInTotal, craftTurnInTotal, modeOpt, override)
	local hasCraft = (craftTurnInTotal ~= nil)
	local hasBuy = (buyTurnInTotal ~= nil)
	if override == "craft" and hasCraft then
		return "Craft", craftTurnInTotal
	elseif override == "buy" and hasBuy then
		return "Buy", buyTurnInTotal
	end
	if modeOpt == "craft" then
		if hasCraft then return "Craft", craftTurnInTotal end
		if hasBuy then return "Buy", buyTurnInTotal end
	elseif modeOpt == "buy" then
		if hasBuy then return "Buy", buyTurnInTotal end
		if hasCraft then return "Craft", craftTurnInTotal end
	else
		-- cheapest
		if hasCraft and hasBuy then
			if craftTurnInTotal < buyTurnInTotal then
				return "Craft", craftTurnInTotal
			end
			return "Buy", buyTurnInTotal
		elseif hasCraft then
			return "Craft", craftTurnInTotal
		elseif hasBuy then
			return "Buy", buyTurnInTotal
		end
	end
	return hasCraft and "Craft" or "Buy", nil
end

local function buildRowsImpl(opts)
	opts = safeTable(opts) or {}
	local search = safeStr(opts.search, "")
	local needle = lower(search:gsub("^%s+", ""):gsub("%s+$", ""))
	local tierFilter = safeStr(opts.tierFilter, "all")
	local npcFilter = safeStr(opts.npcFilter, "all")
	local modeOpt = safeStr(opts.mode, "cheapest")
	local rowOverrides = safeTable(opts.rowOverrides) or {}
	local subCraftMode = safeStr(opts.subCraftMode, "smart")
	local subCraftOverrides = safeTable(opts.subCraftOverrides)
	local profMap = safeTable(opts.profMap) or (type(ns.GetPlayerProfessions) == "function" and safeTable(ns.GetPlayerProfessions()) or {})
	local ownedCounts = safeTable(opts.ownedCounts) or {}
	local targetTickets = floor(max(0, safeNum(opts.targetTickets) or 1200) + 0.5)

	local rows = {}
	local allTicketRows = {}
	local pricedCount = 0
	local bestOverall, bestUnlimited = nil, nil

	for _, entry in ipairs(ns.DARKMOON_TURNINS) do
		local id = entry.itemID
		local rawName = (type(ns.ItemName) == "function" and ns.ItemName(id, entry.name)) or entry.name
		local itemName = safeStr(rawName, entry.name)
		local rawIcon = (type(ns.ItemIcon) == "function" and ns.ItemIcon(id, ns.QUESTION_ICON)) or ns.QUESTION_ICON
		local itemIcon = (not isSecret(rawIcon) and rawIcon) or ns.QUESTION_ICON

		local buyRaw, buySource
		if type(ns.GetReagentUnitCost) == "function" then
			buyRaw, buySource = ns.GetReagentUnitCost(id)
		end
		local buyEach = safeNum(buyRaw)

		local craftOpt = nil
		if entry.craftable and type(ns.GetItemCraftOption) == "function" then
			craftOpt = ns.GetItemCraftOption(id, {
				subCraftMode = subCraftMode,
				subCraftOverrides = subCraftOverrides,
				profMap = profMap,
			})
		end
		local recipe = (craftOpt and craftOpt.recipe) or nil
		if not recipe and entry.craftable and type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT[id] then
			recipe = ns.RECIPES_BY_OUTPUT[id][1]
		end

		local qty = max(1, tonumber(entry.qty) or 1)
		local tickets = max(0, tonumber(entry.tickets) or 0)
		local craftNumMade = max(1, tonumber(craftOpt and craftOpt.numMade) or tonumber(recipe and recipe.numMade) or 1)
		local craftBatches = ceil(qty / craftNumMade)
		local craftBatchCost = nil
		if craftOpt and type(craftOpt.breakdown) == "table" and #craftOpt.breakdown > 0 then
			local bSum, bComplete = 0, true
			for _, rg in ipairs(craftOpt.breakdown) do
				local lc = safeNum(rg and rg.lineCost)
				if lc == nil then
					bComplete = false
					break
				end
				bSum = bSum + lc
			end
			if bComplete then craftBatchCost = bSum end
		end
		local craftEach = craftOpt and safeNum(craftOpt.unitCraftCost) or nil
		local buyTurnInTotal = buyEach and (buyEach * qty) or nil
		local craftTurnInTotal = (craftBatchCost and (craftBatchCost * craftBatches)) or (craftEach and (craftEach * qty)) or nil
		if craftEach == nil and craftTurnInTotal ~= nil then
			craftEach = craftTurnInTotal / qty
		elseif craftBatchCost ~= nil then
			craftEach = craftTurnInTotal / qty
		end

		local override = rowOverrides[id]
		local mode, turnInTotal = chooseMode(buyTurnInTotal, craftTurnInTotal, modeOpt, override)
		local unitCost = turnInTotal and (turnInTotal / qty) or nil
		local pricePerTicket = (turnInTotal and tickets > 0) and (turnInTotal / tickets) or nil
		local craftCheaper = (craftTurnInTotal ~= nil and (buyTurnInTotal == nil or craftTurnInTotal < buyTurnInTotal))

		local skill = (recipe and tonumber(recipe.skill)) or 0
		local profKey = (recipe and recipe.prof) or entry.prof
		local profSkillLabel, profSkillSort
		if entry.isSpecialPet then
			profSkillLabel = "Pet Quest"
			profSkillSort = "zzzz:0000"
		elseif entry.craftable then
			local pShort = PROF_SHORT[profKey] or entry.category or "Craft"
			profSkillLabel = (skill > 0) and format("%s %d", pShort, skill) or pShort
			profSkillSort = format("%s:%04d", tostring(profKey), skill)
		else
			profSkillLabel = "Beast Drop"
			profSkillSort = "farm:0000"
		end

		local unlock, canCraft = nil, false
		if entry.craftable and recipe and type(ns.EvaluateUnlock) == "function" then
			local okU, uRes = pcall(ns.EvaluateUnlock, profKey, skill, 0, 0, recipe, profMap, opts.repState)
			if okU and type(uRes) == "table" then
				unlock = uRes
				canCraft = (uRes.known == true or uRes.meetsSkill == true)
			end
		end

		local listed = type(ns.GetNumListed) == "function" and safeNum(ns.GetNumListed(id)) or nil
		local dailySold = type(ns.GetDailySold) == "function" and safeNum(ns.GetDailySold(id)) or nil
		local rawOwned = safeNum(ownedCounts[id]) or safeNum(ownedCounts[entry.name]) or safeNum(ownedCounts[itemName]) or 0
		local owned = max(0, floor(rawOwned))
		local ownedTurnIns = floor(owned / qty)

		local maxRepTurnIns = (not entry.repeatableAtCap and not entry.isSpecialPet and (entry.repPerTurnIn or 0) > 0 and (entry.repCutoff or 0) > 0)
			and floor(entry.repCutoff / entry.repPerTurnIn) or nil
		local maxTicketsBeforeLockout = (maxRepTurnIns and tickets > 0) and (maxRepTurnIns * tickets) or nil

		local turnInsForTarget = 0
		if entry.isSpecialPet then
			turnInsForTarget = 1
		elseif tickets > 0 and targetTickets > 0 then
			turnInsForTarget = ceil(targetTickets / tickets)
		end
		local itemsForTarget = turnInsForTarget * qty
		local targetTotalCost = (turnInTotal and turnInsForTarget > 0) and (turnInTotal * turnInsForTarget) or nil

		local tierLabel = entry.isSpecialPet and "Pet" or ("T" .. tostring(entry.tier or 0))
		local npcProfLabel = format("%s (%s)", entry.npcShort or entry.npc, PROF_SHORT[entry.prof] or entry.category)
		local quality = 1
		if type(ns.GetItemQuality) == "function" then
			quality = ns.GetItemQuality(id) or 1
		elseif ns.ITEM_QUALITY and ns.ITEM_QUALITY[id] then
			quality = ns.ITEM_QUALITY[id]
		end

		local row = {
			itemID = id,
			name = itemName,
			icon = itemIcon,
			quality = quality,
			npc = entry.npc,
			npcShort = entry.npcShort or entry.npc,
			npcProfLabel = npcProfLabel,
			category = entry.category,
			prof = entry.prof,
			skill = skill,
			profSkillLabel = profSkillLabel,
			profSkillSort = profSkillSort,
			unlock = unlock,
			canCraft = canCraft,
			recipe = recipe,
			craftable = entry.craftable == true,
			craftNumMade = craftNumMade,
			craftBatches = craftBatches,
			isSpecialPet = entry.isSpecialPet == true,
			tier = entry.tier or 0,
			tierLabel = tierLabel,
			qty = qty,
			tickets = tickets,
			minLevel = entry.minLevel or 1,
			repPerTurnIn = entry.repPerTurnIn or 0,
			repCutoff = entry.repCutoff or 0,
			repCutoffLabel = entry.repCutoffLabel or "",
			repeatableAtCap = entry.repeatableAtCap == true,
			maxRepTurnIns = maxRepTurnIns,
			maxTicketsBeforeLockout = maxTicketsBeforeLockout,
			rewardNote = entry.rewardNote,
			mode = mode,
			modeOverride = override,
			hasCraft = (craftTurnInTotal ~= nil),
			hasBuy = (buyTurnInTotal ~= nil),
			craftCheaper = craftCheaper,
			buyEach = buyEach,
			buySource = buySource,
			buyTurnInTotal = buyTurnInTotal,
			craftEach = craftEach,
			craftTurnInTotal = craftTurnInTotal,
			craftOpt = craftOpt,
			unitCost = unitCost,
			turnInTotal = turnInTotal,
			pricePerTicket = pricePerTicket,
			listed = listed,
			dailySold = dailySold,
			owned = owned,
			ownedTurnIns = ownedTurnIns,
			targetTickets = targetTickets,
			turnInsForTarget = turnInsForTarget,
			itemsForTarget = itemsForTarget,
			targetTotalCost = targetTotalCost,
		}

		if not entry.isSpecialPet and tickets > 0 then
			allTicketRows[#allTicketRows + 1] = row
			if pricePerTicket ~= nil then
				pricedCount = pricedCount + 1
				if not bestOverall or pricePerTicket < bestOverall.pricePerTicket then
					bestOverall = row
				end
				if entry.repeatableAtCap and (not bestUnlimited or pricePerTicket < bestUnlimited.pricePerTicket) then
					bestUnlimited = row
				end
			end
		end

		if matchesTierFilter(entry, tierFilter)
			and matchesNpcFilter(entry, npcFilter)
			and matchesSearch(entry, itemName, needle) then
			rows[#rows + 1] = row
		end
	end

	local bestTicketID = bestOverall and bestOverall.itemID or nil
	local bestUnlimID = bestUnlimited and bestUnlimited.itemID or nil
	for _, r in ipairs(rows) do
		r.isBestOverall = (bestTicketID ~= nil and r.itemID == bestTicketID)
		r.isBestUnlimited = (bestUnlimID ~= nil and r.itemID == bestUnlimID)
	end

	local rawTicketsOwned = safeNum(ownedCounts[ns.DARKMOON_TICKET_ITEM_ID])
		or safeNum(ownedCounts["Darkmoon Faire Prize Ticket"]) or 0
	local summary = {
		bestOverall = bestOverall,
		bestUnlimited = bestUnlimited,
		pricedCount = pricedCount,
		totalTicketQuests = 21,
		totalAllQuests = #ns.DARKMOON_TURNINS,
		matchedCount = #rows,
		targetTickets = targetTickets,
		ticketsOwned = max(0, floor(rawTicketsOwned)),
		allTicketRows = allTicketRows,
	}
	return rows, summary
end

function DM.BuildRows(opts)
	if type(ns.BeginEval) == "function" then ns.BeginEval() end
	opts = safeTable(opts) or {}
	local evalTok = ns.PushEvalOpts and ns.PushEvalOpts(opts)
	local ok, rows, summary = pcall(buildRowsImpl, opts)
	if evalTok and ns.PopEvalOpts then ns.PopEvalOpts(evalTok) end
	if type(ns.EndEval) == "function" then ns.EndEval() end
	if not ok then error(rows, 0) end
	return rows, summary
end
ns.BuildDarkmoonTicketRows = DM.BuildRows

local SORT_NUMERIC = {
	tier = true,
	qty = true,
	tickets = true,
	unitCost = true,
	buyTurnInTotal = true,
	craftTurnInTotal = true,
	turnInTotal = true,
	pricePerTicket = true,
	targetTotalCost = true,
	dailySold = true,
	listed = true,
	owned = true,
}

function DM.CalculatePlan(row, targetTickets)
	row = safeTable(row)
	if not row then return nil end
	local qty = max(1, floor(safeNum(row.qty) or 1))
	local tickets = max(0, floor(safeNum(row.tickets) or 0))
	if row.isSpecialPet then
		return {
			turnIns = 1,
			itemQty = qty,
			ticketsGained = 0,
			totalCost = safeNum(row.turnInTotal),
			pricePerTicket = nil,
			mode = safeStr(row.mode, "Buy"),
			isSpecialPet = true,
			craftBatches = 0,
		}
	end
	local goal = floor(max(0, safeNum(targetTickets) or 0) + 0.5)
	local turnIns = (goal > 0 and tickets > 0) and ceil(goal / tickets) or 0
	local itemQty = turnIns * qty
	local ticketsGained = turnIns * tickets
	local totalCost = (row.turnInTotal ~= nil and turnIns > 0) and (row.turnInTotal * turnIns) or nil
	local craftBatches = (row.mode == "Craft" and itemQty > 0) and ceil(itemQty / max(1, tonumber(row.craftNumMade) or 1)) or 0
	local maxTickets = row.maxTicketsBeforeLockout
	local maxTurnIns = row.maxRepTurnIns
	local exceedsRepCap = (maxTickets ~= nil and ticketsGained > maxTickets) and true or false
	return {
		turnIns = turnIns,
		itemQty = itemQty,
		ticketsGained = ticketsGained,
		totalCost = totalCost,
		pricePerTicket = row.pricePerTicket,
		mode = row.mode or "Buy",
		isSpecialPet = false,
		craftBatches = craftBatches,
		maxRepTurnIns = maxTurnIns,
		maxTickets = maxTickets,
		exceedsRepCap = exceedsRepCap,
	}
end

function DM.SortRows(rows, sortCol, sortAsc)
	if type(rows) ~= "table" or #rows <= 1 then return rows end
	local col = sortCol or "pricePerTicket"
	local asc = (sortAsc == nil) and true or (sortAsc == true)
	local isNum = SORT_NUMERIC[col] == true

	tsort(rows, function(a, b)
		local va = a and a[col] or nil
		local vb = b and b[col] or nil
		-- Treat zero-ticket pet rows as nil when sorting ticket economics
		if col == "pricePerTicket" or col == "tickets" or col == "targetTotalCost" then
			if a and a.isSpecialPet then va = nil end
			if b and b.isSpecialPet then vb = nil end
		end
		if va == nil and vb == nil then
			if (a.isSpecialPet == true) ~= (b.isSpecialPet == true) then
				return not a.isSpecialPet
			end
			return (a.itemID or 0) < (b.itemID or 0)
		elseif va == nil then
			return false
		elseif vb == nil then
			return true
		end
		if isNum then
			local na, nb = tonumber(va) or 0, tonumber(vb) or 0
			if na ~= nb then
				if asc then return na < nb else return na > nb end
			end
		else
			local sa, sb = lower(tostring(va)), lower(tostring(vb))
			if sa ~= sb then
				if asc then return sa < sb else return sa > sb end
			end
		end
		local pa = a.pricePerTicket
		local pb = b.pricePerTicket
		if pa ~= nil and pb ~= nil and pa ~= pb then
			return pa < pb
		elseif (pa ~= nil) ~= (pb ~= nil) then
			return pa ~= nil
		end
		return lower(tostring(a.name or "")) < lower(tostring(b.name or ""))
	end)
	return rows
end

-- Build AH Buyer shopping rows for N turn-ins of a Darkmoon Faire entry (expands craft leaf reagents).
function DM.BuildBuyerRows(row, turnInCount)
	row = safeTable(row)
	if not row then return {} end
	local mult = max(1, floor(safeNum(turnInCount) or 1))
	local totalNeed = max(1, (safeNum(row.qty) or 1) * mult)

	local rowCraftOpt = safeTable(row.craftOpt)
	local rowBreakdown = rowCraftOpt and safeTable(rowCraftOpt.breakdown) or nil
	if row.mode == "Craft" and rowBreakdown and #rowBreakdown > 0 then
		local batches = ceil(totalNeed / max(1, safeNum(rowCraftOpt.numMade) or 1))
		if type(ns.CollectLeafReagents) == "function" then
			local leafMap = ns.CollectLeafReagents(rowBreakdown, batches, {})
			local metaByID = {}
			local function collectMeta(list)
				for _, rg in ipairs(list or {}) do
					if not isSecret(rg) and type(rg) == "table" then
						local subOpt = safeTable(rg.craftOpt)
						local subBd = subOpt and safeTable(subOpt.breakdown) or nil
						if rg.makeMyself and subBd and #subBd > 0 then
							collectMeta(subBd)
						elseif safeNum(rg.itemID) then
							local m = metaByID[rg.itemID]
							if not m then
								metaByID[rg.itemID] = {
									name = safeStr(rg.name, nil) or (ns.ItemName and ns.ItemName(rg.itemID)) or ("Item #" .. tostring(rg.itemID)),
									isVendor = rg.isVendor == true,
									ahUnitPrice = safeNum(rg.ahUnitCost) or safeNum(rg.unitCost),
								}
							elseif rg.isVendor then
								m.isVendor = true
							end
						end
					end
				end
			end
			collectMeta(rowBreakdown)

			local ids = {}
			for id in pairs(leafMap) do ids[#ids + 1] = id end
			tsort(ids)
			local out = {}
			for _, id in ipairs(ids) do
				local need = leafMap[id]
				local m = metaByID[id]
				if need and need > 0 and not (m and m.isVendor) then
					out[#out + 1] = {
						itemID = id,
						name = (m and m.name) or (ns.ItemName and ns.ItemName(id)) or ("Item #" .. tostring(id)),
						qty = need,
						ahUnitPrice = m and m.ahUnitPrice or nil,
					}
				end
			end
			if #out > 0 then return out end
			-- Vendor-only recipes: never fall back to buying the finished item on AH
			local hadAnyMats = next(leafMap) ~= nil
			if hadAnyMats then return out end
		end
	end

	return {
		{
			itemID = row.itemID,
			name = row.name,
			qty = totalNeed,
			ahUnitPrice = row.buyEach,
		},
	}
end

function DM.Invalidate()
	return true
end
