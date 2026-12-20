-- MerchantMaster: Disenchanting Rules, Probabilities, Blacklist, Metadata Fallback & Live Learner
-- Ported 1-for-1 from TradeSkillMaster LibTSMData (DATA.Forever + NonDisenchantable.All)
-- with:
--   * Classic/Wowhead weapon Astral Essence bracket fix (ilvl 21-25 -> 10998, 26-30 -> 11082)
--   * Symmetric low-ilvl rare weapon bracket (ilvl 5-15 -> Strange Dust / Lesser Magic Essence)
--   * WoW: Forever DB2 ITEM_FLAG_NO_DISENCHANT (0x8000) crafted wands & non-DE catalog additions
--   * Classic/Forever eligibility parity (Held-in-Off-Hand eligible; Cosmetic armor, Fishing Poles, Thrown, Trinkets, Shirts, Tabards excluded; no ilvl skill gate in Forever)
--   * Static craftable metadata fallback (ns.DE_ITEM_META -> MerchantMasterDB.deItemMetaCache)
--   * Live Disenchant Learner with Arcane Salvager normalization & Bayesian shrinkage (w = casts / (casts + 10) once casts >= 3)

local _, ns = ...

do
	local function readable(v)
		return not (issecretvalue and issecretvalue(v))
			and not (type(v) == "table" and issecrettable and issecrettable(v))
	end

	local function isFiniteNumber(v)
		return readable(v) and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
	end

	local QUALITY_HEX = {
		[1] = "|cffffffff",
		[2] = "|cff1eff00",
		[3] = "|cff0070dd",
		[4] = "|cffa335ee",
	}

	local QUALITY_NAMES = {
		[2] = "Uncommon",
		[3] = "Rare",
		[4] = "Epic",
	}

	-- Arcane Salvager (WoW: Forever item 279985, Boosted Disenchanting camp utility): +20% expected extra loot
	-- Applies only to variable-range disenchant outcomes (maxAmount > minAmount), never fixed-quantity drops (e.g. 1x shards).
	ns.DE_ARCANE_SALVAGER_ITEM_ID = 279985
	ns.DE_ARCANE_SALVAGER_BONUS = 0.20

	function ns.IsDEOutcomeSalvagerEligible(row)
		if not readable(row) or type(row) ~= "table" then return false end
		local rawMin = row.minAmount or row.minQty
		local rawMax = row.maxAmount or row.maxQty
		local minA = readable(rawMin) and tonumber(rawMin) or nil
		local maxA = readable(rawMax) and tonumber(rawMax) or nil
		if not isFiniteNumber(minA) or not isFiniteNumber(maxA) then return false end
		return maxA > minA
	end

	function ns.GetDEOutcomeSalvagerAmount(row, asMult)
		if not readable(row) or type(row) ~= "table" then return 0 end
		local baseAmt = readable(row.amountOfMats) and tonumber(row.amountOfMats) or 0
		if not isFiniteNumber(baseAmt) or baseAmt <= 0 or not ns.IsDEOutcomeSalvagerEligible(row) then
			return isFiniteNumber(baseAmt) and baseAmt or 0
		end
		local rawMult = readable(asMult) and tonumber(asMult) or nil
		local mult = (isFiniteNumber(rawMult) and rawMult > 0) and rawMult or (1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20))
		local shifted = baseAmt * mult
		local rawRate = row.matRate or row.chance
		local rawMax = row.maxAmount or row.maxQty
		local rate = readable(rawRate) and tonumber(rawRate) or nil
		local maxA = readable(rawMax) and tonumber(rawMax) or nil
		if isFiniteNumber(rate) and rate > 0 and isFiniteNumber(maxA) and maxA > 0 then
			local maxExpected = rate * maxA
			if shifted > maxExpected then
				shifted = maxExpected
			end
		end
		return shifted
	end

	local AS_AURA_QUERY_NAMES = { "Arcane Salvager", "Boosted Disenchanting" }
	local asItemSpellCacheFn = nil
	local asItemSpellCacheID = nil
	local asItemSpellCacheName = nil
	local asItemSpellCacheRawName = nil
	local asItemSpellCacheSID = nil
	local asItemSpellCacheResolved = false

	local function clearASItemSpellCache()
		asItemSpellCacheFn = nil
		asItemSpellCacheID = nil
		asItemSpellCacheName = nil
		asItemSpellCacheRawName = nil
		asItemSpellCacheSID = nil
		asItemSpellCacheResolved = false
	end

	local function matchesAS(name, spellID, itemSpellName, itemSpellID)
		if itemSpellID and readable(spellID) and spellID == itemSpellID then
			return true
		end
		if readable(name) and type(name) == "string" and name ~= "" then
			local lo = name:lower()
			if lo:find("arcane salvager", 1, true)
				or lo:find("boosted disenchanting", 1, true)
				or (itemSpellName and lo == itemSpellName) then
				return true
			end
		end
		return false
	end

	function ns.IsArcaneSalvagerActive(explicitOverride, auraOnly)
		if explicitOverride ~= nil then
			return explicitOverride == true
		end
		local itemSpellName, itemSpellRawName, itemSpellID
		local asItemID = ns.DE_ARCANE_SALVAGER_ITEM_ID
		local getItemSpell = (_G.C_Item and _G.C_Item.GetItemSpell) or _G.GetItemSpell
		if type(getItemSpell) == "function" and asItemID then
			if asItemSpellCacheResolved and asItemSpellCacheFn == getItemSpell and asItemSpellCacheID == asItemID then
				itemSpellName = asItemSpellCacheName
				itemSpellRawName = asItemSpellCacheRawName
				itemSpellID = asItemSpellCacheSID
			else
				local okS, sName, sID = pcall(getItemSpell, asItemID)
				if okS and readable(sName) and type(sName) == "string" and sName ~= "" then
					itemSpellRawName = sName
					itemSpellName = sName:lower()
				end
				if okS and readable(sID) and type(sID) == "number" and sID > 0 then
					itemSpellID = sID
				end
				asItemSpellCacheFn = getItemSpell
				asItemSpellCacheID = asItemID
				asItemSpellCacheName = itemSpellName
				asItemSpellCacheRawName = itemSpellRawName
				asItemSpellCacheSID = itemSpellID
				asItemSpellCacheResolved = true
			end
		end
		local scannedAuras = false
		local sawAuraAPI = false
		local cua = _G.C_UnitAuras
		if type(cua) == "table" then
			if type(cua.GetAuraDataBySpellName) == "function" then
				sawAuraAPI = true
				for i = 1, #AS_AURA_QUERY_NAMES do
					local okA, data = pcall(cua.GetAuraDataBySpellName, "player", AS_AURA_QUERY_NAMES[i], "HELPFUL")
					if okA and readable(data) and type(data) == "table" then
						return true
					end
				end
				if itemSpellRawName and itemSpellName ~= "arcane salvager" and itemSpellName ~= "boosted disenchanting" then
					local okA, data = pcall(cua.GetAuraDataBySpellName, "player", itemSpellRawName, "HELPFUL")
					if okA and readable(data) and type(data) == "table" then
						return true
					end
				end
			end
			if type(cua.GetBuffDataByIndex) == "function" then
				scannedAuras = true
				sawAuraAPI = true
				for i = 1, 40 do
					local okA, data = pcall(cua.GetBuffDataByIndex, "player", i)
					if not okA then break end
					if not readable(data) then
						-- Secret aura slot; skip without aborting remaining slots
					elseif data == nil then
						break
					elseif type(data) == "table" then
						if matchesAS(data.name, data.spellId or data.spellID, itemSpellName, itemSpellID) then
							return true
						end
					end
				end
			elseif type(cua.GetAuraDataByIndex) == "function" then
				scannedAuras = true
				sawAuraAPI = true
				for i = 1, 40 do
					local okA, data = pcall(cua.GetAuraDataByIndex, "player", i, "HELPFUL")
					if not okA then break end
					if not readable(data) then
						-- Secret aura slot; skip without aborting remaining slots
					elseif data == nil then
						break
					elseif type(data) == "table" then
						if matchesAS(data.name, data.spellId or data.spellID, itemSpellName, itemSpellID) then
							return true
						end
					end
				end
			end
		end
		if not scannedAuras then
			local unitBuff = _G.UnitBuff
			if type(unitBuff) == "function" then
				sawAuraAPI = true
				for i = 1, 40 do
					local okA, name, _, _, _, _, _, _, _, _, spellID = pcall(unitBuff, "player", i)
					if not okA then break end
					if not readable(name) then
						if matchesAS(nil, spellID, itemSpellName, itemSpellID) then
							return true
						end
					elseif name == nil then
						break
					elseif matchesAS(name, spellID, itemSpellName, itemSpellID) then
						return true
					end
				end
			elseif type(_G.UnitAura) == "function" then
				sawAuraAPI = true
				for i = 1, 40 do
					local okA, name, _, _, _, _, _, _, _, _, spellID = pcall(_G.UnitAura, "player", i, "HELPFUL")
					if not okA then break end
					if not readable(name) then
						if matchesAS(nil, spellID, itemSpellName, itemSpellID) then
							return true
						end
					elseif name == nil then
						break
					elseif matchesAS(name, spellID, itemSpellName, itemSpellID) then
						return true
					end
				end
			end
		end
		if auraOnly == true or sawAuraAPI then
			return false
		end
		local db = _G.MerchantMasterDB
		if type(db) == "table" and (db.disenchantHelperAS == true or db.disenchantCrafterArcaneSalvager == true) then
			return true
		end
		return false
	end

	-- Bayesian shrinkage parameters for Live Disenchant Learner
	ns.DE_LEARN_MIN_CASTS = 3
	ns.DE_LEARN_PRIOR_WEIGHT = 10

	-- Static metadata for all 24 Vanilla / Forever enchanting materials
	ns.DE_MAT_INFO = {
		-- Dusts (Common)
		[10940] = { name = "Strange Dust", quality = 1, kind = "Dust" },
		[11083] = { name = "Soul Dust", quality = 1, kind = "Dust" },
		[11137] = { name = "Vision Dust", quality = 1, kind = "Dust" },
		[11176] = { name = "Dream Dust", quality = 1, kind = "Dust" },
		[16204] = { name = "Illusion Dust", quality = 1, kind = "Dust" },
		-- Essences (Uncommon)
		[10938] = { name = "Lesser Magic Essence", quality = 2, kind = "Essence" },
		[10939] = { name = "Greater Magic Essence", quality = 2, kind = "Essence" },
		[10998] = { name = "Lesser Astral Essence", quality = 2, kind = "Essence" },
		[11082] = { name = "Greater Astral Essence", quality = 2, kind = "Essence" },
		[11134] = { name = "Lesser Mystic Essence", quality = 2, kind = "Essence" },
		[11135] = { name = "Greater Mystic Essence", quality = 2, kind = "Essence" },
		[11174] = { name = "Lesser Nether Essence", quality = 2, kind = "Essence" },
		[11175] = { name = "Greater Nether Essence", quality = 2, kind = "Essence" },
		[16202] = { name = "Lesser Eternal Essence", quality = 2, kind = "Essence" },
		[16203] = { name = "Greater Eternal Essence", quality = 2, kind = "Essence" },
		-- Shards (Rare)
		[10978] = { name = "Small Glimmering Shard", quality = 3, kind = "Shard" },
		[11084] = { name = "Large Glimmering Shard", quality = 3, kind = "Shard" },
		[11138] = { name = "Small Glowing Shard", quality = 3, kind = "Shard" },
		[11139] = { name = "Large Glowing Shard", quality = 3, kind = "Shard" },
		[11177] = { name = "Small Radiant Shard", quality = 3, kind = "Shard" },
		[11178] = { name = "Large Radiant Shard", quality = 3, kind = "Shard" },
		[14343] = { name = "Small Brilliant Shard", quality = 3, kind = "Shard" },
		[14344] = { name = "Large Brilliant Shard", quality = 3, kind = "Shard" },
		-- Crystals (Epic)
		[20725] = { name = "Nexus Crystal", quality = 4, kind = "Crystal" },
	}

	-- Complete NonDisenchantable blacklist from TSM LibTSMData/Item/NonDisenchantable.lua (196 IDs)
	-- plus WoW: Forever DB2 ItemSparse ITEM_FLAG_NO_DISENCHANT (0x8000) crafted wands & catalog items.
	-- Alias ns.DE_DB2_NON_DISENCHANTABLE in-place so both names share one hash table without a 1,615-entry copy loop.
	local nonDE = (type(ns.DE_DB2_NON_DISENCHANTABLE) == "table") and ns.DE_DB2_NON_DISENCHANTABLE or {}
	ns.DE_NON_DISENCHANTABLE = nonDE
	local HARDCODED_NON_DISENCHANTABLE = {
		38, 45, 49, 53, 127, 148, 154,
		2105, 2575, 2576, 2577, 2579, 2587,
		3426, 3427, 3428,
		4330, 4332, 4333, 4334, 4335, 4336, 4344,
		5107, 6096, 6097, 6117, 6120, 6125, 6134,
		6136, 6384, 6385, 6795, 6796, 6833,
		10034, 10052, 10054, 10055, 10056,
		11287, 11288, 11289, 11290,
		13347, 16059, 16060, 17723, 18231,
		20033, 20034, -- Zandalar Robes (DB2 NO_DISENCHANT)
		20406, 20407, 20408, 20897, 20901, 21766,
		22749, 22750, -- Sentinel's Pants (DB2 NO_DISENCHANT)
		23345, 23473, 23476, 24143, 24358, 31279,
		41248, 41249, 41250, 41251, 41252, 41253, 41254, 41255,
		42360, 42361, 42363, 42365, 42368, 42369, 42370,
		42371, 42372, 42373, 42374, 42375, 42376, 42377, 42378,
		44693, 44694,
		45664, 45666, 45667, 45668, 45669, 45670, 45671, 45672, 45673, 45674,
		48663, 49567, 52252, 52485, 52486, 52487, 52488, 52548,
		53852, 60223, 68611, 75274, 84661, 89586,
		97826, 97827, 97828, 97829, 97830, 97831, 97832,
		109262, 122604, 127842, 128023, 128024,
		141408, 151607, 151771, 151772, 152632, 152633, 152635, 152637,
		167081, 167082,
		167177, 167178, 167179, 167180, 167181, 167182, 167183, 167184,
		167185, 167186, 167187, 167188, 167189, 167190, 167191, 167192,
		167193, 167194, 167195, 167196, 167197,
		186056, 186058, 186163,
		-- WoW: Forever crafted Enchanting wands (DB2 ItemSparse Flags_0 & 0x8000 = ITEM_FLAG_NO_DISENCHANT)
		217287, -- Greater Mystic Wand (Forever ID)
		231955, 231956, 231957, 231958, 231959, 231960, 231961, 231962,
		231963, 231964, 231965, 231966, 231967, 231968, 231969, 231970,
		234830, 234831, 234832, 234833, 234834, 234835, 234836, 234837,
		234881, 234882, 234883, 234884, 234885, 234886, 234887, 234888,
		234924, 234925, 234926, 234927, 234928, 234929, 234930, 234931,
		247789, -- Novice's Practice Wand
		249144, -- Twisted Nether Wand
		249232, -- Lesser Eternal Wand
		249234, -- Dreambough Wand
		249237, -- Greater Eternal Wand
		249385, -- Brilliant Wand
	}
	for i = 1, #HARDCODED_NON_DISENCHANTABLE do
		nonDE[HARDCODED_NON_DISENCHANTABLE[i]] = true
	end

	-- Excluded equipLocs: non-equippable, cosmetic shirts/tabards, trinkets, containers/ammo, thrown.
	-- Eligible slots include armor pieces, cloaks, shields, rings, necks, relics, weapons, wands (except blacklisted crafted wands), and Held-in-Off-Hand (INVTYPE_HOLDABLE).
	local DE_EXCLUDED_EQUIPLOCS = {
		[""] = true,
		INVTYPE_BODY = true,
		INVTYPE_TABARD = true,
		INVTYPE_TRINKET = true,
		INVTYPE_BAG = true,
		INVTYPE_AMMO = true,
		INVTYPE_QUIVER = true,
		INVTYPE_THROWN = true,
	}

	-- Target-indexed TSM DATA.Forever disenchant table (classID 2 = Weapon, 4 = Armor).
	-- WoW: Forever has no Enchanting skill level gate on disenchanting (requiredSkill = 1 across all brackets).
	-- Fixes applied over raw TSM DATA.Forever:
	--   1. ilvl 21-25 weapons -> Lesser Astral Essence (10998) and 26-30 -> Greater Astral Essence (11082).
	--   2. Symmetric low-ilvl rare weapon bracket (ilvl 5-15 -> 10940 20% 2-3, 10938 80% 2-3).
	local ARMOR = 4
	local WEAPON = 2
	ns.DE_DATA = {
		-- Dust
		[10940] = { -- Strange Dust
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 5,  maxItemLevel = 15, matRate = 0.800, minAmount = 1, maxAmount = 2, amountOfMats = 1.200 },
				{ class = ARMOR,  quality = 2, minItemLevel = 16, maxItemLevel = 20, matRate = 0.750, minAmount = 2, maxAmount = 3, amountOfMats = 1.850 },
				{ class = ARMOR,  quality = 2, minItemLevel = 21, maxItemLevel = 25, matRate = 0.750, minAmount = 4, maxAmount = 6, amountOfMats = 3.750 },
				{ class = ARMOR,  quality = 3, minItemLevel = 5,  maxItemLevel = 15, matRate = 0.800, minAmount = 2, maxAmount = 3, amountOfMats = 2.000 },
				{ class = ARMOR,  quality = 3, minItemLevel = 16, maxItemLevel = 19, matRate = 0.750, minAmount = 3, maxAmount = 4, amountOfMats = 2.625 },
				{ class = WEAPON, quality = 2, minItemLevel = 5,  maxItemLevel = 15, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 16, maxItemLevel = 20, matRate = 0.200, minAmount = 2, maxAmount = 3, amountOfMats = 0.500 },
				{ class = WEAPON, quality = 2, minItemLevel = 21, maxItemLevel = 25, matRate = 0.150, minAmount = 4, maxAmount = 6, amountOfMats = 0.750 },
				{ class = WEAPON, quality = 3, minItemLevel = 5,  maxItemLevel = 15, matRate = 0.200, minAmount = 2, maxAmount = 3, amountOfMats = 0.500 },
				{ class = WEAPON, quality = 3, minItemLevel = 16, maxItemLevel = 19, matRate = 0.200, minAmount = 3, maxAmount = 4, amountOfMats = 0.700 },
			},
		},
		[11083] = { -- Soul Dust
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 26, maxItemLevel = 30, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
				{ class = ARMOR,  quality = 2, minItemLevel = 31, maxItemLevel = 35, matRate = 0.750, minAmount = 2, maxAmount = 5, amountOfMats = 2.550 },
				{ class = WEAPON, quality = 2, minItemLevel = 26, maxItemLevel = 30, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 31, maxItemLevel = 35, matRate = 0.200, minAmount = 2, maxAmount = 5, amountOfMats = 0.700 },
			},
		},
		[11137] = { -- Vision Dust
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 36, maxItemLevel = 40, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
				{ class = ARMOR,  quality = 2, minItemLevel = 41, maxItemLevel = 45, matRate = 0.750, minAmount = 2, maxAmount = 5, amountOfMats = 2.550 },
				{ class = WEAPON, quality = 2, minItemLevel = 36, maxItemLevel = 40, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 41, maxItemLevel = 45, matRate = 0.200, minAmount = 2, maxAmount = 5, amountOfMats = 0.700 },
			},
		},
		[11176] = { -- Dream Dust
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 46, maxItemLevel = 50, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
				{ class = ARMOR,  quality = 2, minItemLevel = 51, maxItemLevel = 55, matRate = 0.750, minAmount = 2, maxAmount = 5, amountOfMats = 2.550 },
				{ class = WEAPON, quality = 2, minItemLevel = 46, maxItemLevel = 50, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 51, maxItemLevel = 55, matRate = 0.200, minAmount = 2, maxAmount = 5, amountOfMats = 0.700 },
			},
		},
		[16204] = { -- Illusion Dust
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 56, maxItemLevel = 60, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
				{ class = ARMOR,  quality = 2, minItemLevel = 61, maxItemLevel = 99, matRate = 0.750, minAmount = 2, maxAmount = 5, amountOfMats = 2.550 },
				{ class = WEAPON, quality = 2, minItemLevel = 56, maxItemLevel = 60, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 61, maxItemLevel = 99, matRate = 0.200, minAmount = 2, maxAmount = 5, amountOfMats = 0.700 },
			},
		},

		-- Essences
		[10938] = { -- Lesser Magic Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 5, maxItemLevel = 15, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = ARMOR,  quality = 3, minItemLevel = 5, maxItemLevel = 15, matRate = 0.200, minAmount = 2, maxAmount = 3, amountOfMats = 0.500 },
				{ class = WEAPON, quality = 2, minItemLevel = 5, maxItemLevel = 15, matRate = 0.800, minAmount = 1, maxAmount = 2, amountOfMats = 1.200 },
				{ class = WEAPON, quality = 3, minItemLevel = 5, maxItemLevel = 15, matRate = 0.800, minAmount = 2, maxAmount = 3, amountOfMats = 2.000 },
			},
		},
		[10939] = { -- Greater Magic Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 16, maxItemLevel = 20, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = ARMOR,  quality = 3, minItemLevel = 16, maxItemLevel = 19, matRate = 0.200, minAmount = 2, maxAmount = 3, amountOfMats = 0.500 },
				{ class = WEAPON, quality = 2, minItemLevel = 16, maxItemLevel = 20, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
				{ class = WEAPON, quality = 3, minItemLevel = 16, maxItemLevel = 19, matRate = 0.750, minAmount = 2, maxAmount = 3, amountOfMats = 1.875 },
			},
		},
		[10998] = { -- Lesser Astral Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 21, maxItemLevel = 25, matRate = 0.150, minAmount = 1, maxAmount = 2, amountOfMats = 0.220 },
				{ class = WEAPON, quality = 2, minItemLevel = 21, maxItemLevel = 25, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
			},
		},
		[11082] = { -- Greater Astral Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 26, maxItemLevel = 30, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 26, maxItemLevel = 30, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
			},
		},
		[11134] = { -- Lesser Mystic Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 31, maxItemLevel = 35, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 31, maxItemLevel = 35, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
			},
		},
		[11135] = { -- Greater Mystic Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 36, maxItemLevel = 40, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 36, maxItemLevel = 40, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
			},
		},
		[11174] = { -- Lesser Nether Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 41, maxItemLevel = 45, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 41, maxItemLevel = 45, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
			},
		},
		[11175] = { -- Greater Nether Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 46, maxItemLevel = 50, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 46, maxItemLevel = 50, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
			},
		},
		[16202] = { -- Lesser Eternal Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 51, maxItemLevel = 55, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = WEAPON, quality = 2, minItemLevel = 51, maxItemLevel = 55, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
			},
		},
		[16203] = { -- Greater Eternal Essence
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 56, maxItemLevel = 60, matRate = 0.200, minAmount = 1, maxAmount = 2, amountOfMats = 0.300 },
				{ class = ARMOR,  quality = 2, minItemLevel = 61, maxItemLevel = 99, matRate = 0.200, minAmount = 2, maxAmount = 3, amountOfMats = 0.500 },
				{ class = WEAPON, quality = 2, minItemLevel = 56, maxItemLevel = 60, matRate = 0.750, minAmount = 1, maxAmount = 2, amountOfMats = 1.100 },
				{ class = WEAPON, quality = 2, minItemLevel = 61, maxItemLevel = 99, matRate = 0.750, minAmount = 2, maxAmount = 3, amountOfMats = 1.850 },
			},
		},

		-- Shards
		[10978] = { -- Small Glimmering Shard
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 16, maxItemLevel = 20, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 2, minItemLevel = 21, maxItemLevel = 25, matRate = 0.100, minAmount = 1, maxAmount = 1, amountOfMats = 0.100 },
				{ class = ARMOR,  quality = 3, minItemLevel = 16, maxItemLevel = 19, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 3, minItemLevel = 20, maxItemLevel = 25, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 2, minItemLevel = 16, maxItemLevel = 20, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 2, minItemLevel = 21, maxItemLevel = 25, matRate = 0.100, minAmount = 1, maxAmount = 1, amountOfMats = 0.100 },
				{ class = WEAPON, quality = 3, minItemLevel = 16, maxItemLevel = 19, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 3, minItemLevel = 20, maxItemLevel = 25, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
			},
		},
		[11084] = { -- Large Glimmering Shard
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 26, maxItemLevel = 30, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 3, minItemLevel = 26, maxItemLevel = 30, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 2, minItemLevel = 26, maxItemLevel = 30, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 3, minItemLevel = 26, maxItemLevel = 30, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
			},
		},
		[11138] = { -- Small Glowing Shard
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 31, maxItemLevel = 35, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 3, minItemLevel = 31, maxItemLevel = 35, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 2, minItemLevel = 31, maxItemLevel = 35, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 3, minItemLevel = 31, maxItemLevel = 35, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
			},
		},
		[11139] = { -- Large Glowing Shard
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 36, maxItemLevel = 40, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 3, minItemLevel = 36, maxItemLevel = 40, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 2, minItemLevel = 36, maxItemLevel = 40, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 3, minItemLevel = 36, maxItemLevel = 40, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
			},
		},
		[11177] = { -- Small Radiant Shard
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 41, maxItemLevel = 45, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 3, minItemLevel = 41, maxItemLevel = 45, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = ARMOR,  quality = 4, minItemLevel = 40, maxItemLevel = 45, matRate = 1.000, minAmount = 2, maxAmount = 4, amountOfMats = 3.000 },
				{ class = WEAPON, quality = 2, minItemLevel = 41, maxItemLevel = 45, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 3, minItemLevel = 41, maxItemLevel = 45, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 4, minItemLevel = 40, maxItemLevel = 45, matRate = 1.000, minAmount = 2, maxAmount = 4, amountOfMats = 3.000 },
			},
		},
		[11178] = { -- Large Radiant Shard
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 46, maxItemLevel = 50, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 3, minItemLevel = 46, maxItemLevel = 50, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = ARMOR,  quality = 4, minItemLevel = 46, maxItemLevel = 50, matRate = 1.000, minAmount = 2, maxAmount = 4, amountOfMats = 3.000 },
				{ class = WEAPON, quality = 2, minItemLevel = 46, maxItemLevel = 50, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 3, minItemLevel = 46, maxItemLevel = 50, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 4, minItemLevel = 46, maxItemLevel = 50, matRate = 1.000, minAmount = 2, maxAmount = 4, amountOfMats = 3.000 },
			},
		},
		[14343] = { -- Small Brilliant Shard
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 51, maxItemLevel = 55, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 3, minItemLevel = 51, maxItemLevel = 55, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = ARMOR,  quality = 4, minItemLevel = 51, maxItemLevel = 55, matRate = 1.000, minAmount = 2, maxAmount = 4, amountOfMats = 3.000 },
				{ class = WEAPON, quality = 2, minItemLevel = 51, maxItemLevel = 55, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 3, minItemLevel = 51, maxItemLevel = 55, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 4, minItemLevel = 51, maxItemLevel = 55, matRate = 1.000, minAmount = 2, maxAmount = 4, amountOfMats = 3.000 },
			},
		},
		[14344] = { -- Large Brilliant Shard
			sourceInfo = {
				{ class = ARMOR,  quality = 2, minItemLevel = 56, maxItemLevel = 60, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 2, minItemLevel = 61, maxItemLevel = 99, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = ARMOR,  quality = 3, minItemLevel = 56, maxItemLevel = 60, matRate = 0.995, minAmount = 1, maxAmount = 1, amountOfMats = 0.995 },
				{ class = ARMOR,  quality = 3, minItemLevel = 61, maxItemLevel = 99, matRate = 0.990, minAmount = 1, maxAmount = 1, amountOfMats = 0.990 },
				{ class = WEAPON, quality = 2, minItemLevel = 56, maxItemLevel = 60, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 2, minItemLevel = 61, maxItemLevel = 99, matRate = 0.050, minAmount = 1, maxAmount = 1, amountOfMats = 0.050 },
				{ class = WEAPON, quality = 3, minItemLevel = 56, maxItemLevel = 60, matRate = 0.995, minAmount = 1, maxAmount = 1, amountOfMats = 0.995 },
				{ class = WEAPON, quality = 3, minItemLevel = 61, maxItemLevel = 99, matRate = 0.990, minAmount = 1, maxAmount = 1, amountOfMats = 0.990 },
			},
		},

		-- Crystals
		[20725] = { -- Nexus Crystal
			sourceInfo = {
				{ class = ARMOR,  quality = 3, minItemLevel = 56, maxItemLevel = 60, matRate = 0.005, minAmount = 1, maxAmount = 1, amountOfMats = 0.005 },
				{ class = ARMOR,  quality = 3, minItemLevel = 61, maxItemLevel = 99, matRate = 0.010, minAmount = 1, maxAmount = 1, amountOfMats = 0.010 },
				{ class = ARMOR,  quality = 4, minItemLevel = 56, maxItemLevel = 60, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = ARMOR,  quality = 4, minItemLevel = 61, maxItemLevel = 99, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 3, minItemLevel = 56, maxItemLevel = 60, matRate = 0.005, minAmount = 1, maxAmount = 1, amountOfMats = 0.005 },
				{ class = WEAPON, quality = 3, minItemLevel = 61, maxItemLevel = 99, matRate = 0.010, minAmount = 1, maxAmount = 1, amountOfMats = 0.010 },
				{ class = WEAPON, quality = 4, minItemLevel = 56, maxItemLevel = 60, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
				{ class = WEAPON, quality = 4, minItemLevel = 61, maxItemLevel = 99, matRate = 1.000, minAmount = 1, maxAmount = 1, amountOfMats = 1.000 },
			},
		},
	}

	-- Deterministic iteration order across all target mats (matches DE_MAT_INFO)
	local DE_MAT_ORDER = {
		10940, 11083, 11137, 11176, 16204,
		10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175, 16202, 16203,
		10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344,
		20725,
	}

	-- 3:1 Lesser <-> Greater Essence no-arbitrage parity pairs (mk-17 G1)
	local ESSENCE_PAIRS = {
		{ 10938, 10939 },
		{ 10998, 11082 },
		{ 11134, 11135 },
		{ 11174, 11175 },
		{ 16202, 16203 },
	}
	-- Pre-allocated scratch & cache tables for zero-alloc normalized DE mat pricing
	local SCRATCH_DE_ARR = { 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0 }
	local DE_NORM_OUT = {}
	local DE_NORM_RAW = {}
	local DE_NORM_SRC = {}
	local deNormCacheRev = nil
	local deNormCacheEcon = nil
	local lastCtxEconRaw = nil
	local lastCtxEconTag = ""
	local lastCtxIsNeutral = false
	local lastCtxCutRate = nil
	local lastCtxCutRev = nil
	local lastCtxCutFn = nil

	local DE_MEMO_MAX = 1024
	local deBreakdownMemo = {}
	local deBreakdownCount = 0
	local deBreakdownRev = nil
	local deProfileMemo = {}
	local deProfileCount = 0
	local deFastValMemo = {}
	local deFastValCount = 0
	local deFastValRev = nil
	local deFastValLastEcon = nil
	local deFastValLastCutBps = nil
	local deFastValLastTable = nil
	local deObsVersion = 0

	local function resetFastValMemo(rev)
		deFastValMemo = {}
		deFastValCount = 0
		deFastValRev = rev
		deFastValLastEcon = nil
		deFastValLastCutBps = nil
		deFastValLastTable = nil
	end

	local function setBreakdownMemo(k, v)
		if deBreakdownMemo[k] == nil then
			if deBreakdownCount >= DE_MEMO_MAX then
				deBreakdownMemo = {}
				deBreakdownCount = 0
			end
			deBreakdownCount = deBreakdownCount + 1
		end
		deBreakdownMemo[k] = v
	end

	local function setProfileMemo(k, v)
		if deProfileMemo[k] == nil then
			if deProfileCount >= DE_MEMO_MAX then
				deProfileMemo = {}
				deProfileCount = 0
			end
			deProfileCount = deProfileCount + 1
		end
		deProfileMemo[k] = v
	end

	function ns.ClearDECache()
		deBreakdownMemo = {}
		deBreakdownCount = 0
		deBreakdownRev = nil
		deNormCacheRev = nil
		deNormCacheEcon = nil
		lastCtxCutRate = nil
		lastCtxCutRev = nil
		lastCtxCutFn = nil
		resetFastValMemo(nil)
		clearASItemSpellCache()
	end

	local function invalidateDEBreakdownTarget(srcID, meta)
		if deBreakdownCount <= 0 then return 0 end
		local idStr = tostring(srcID)
		local idPrefix = idStr .. ":"
		local itemToken = "item:" .. idStr .. ":"
		local itemPipeToken = "item:" .. idStr .. "|"
		local removed = 0
		for k, entry in pairs(deBreakdownMemo) do
			local bd = entry and entry.bd
			local match = false
			if bd then
				if bd.itemID == srcID then
					match = true
				elseif meta and bd.classID == meta.classID and bd.quality == meta.quality and bd.ilvl == meta.ilvl then
					match = true
				end
			elseif k:sub(1, #idPrefix) == idPrefix
				or k:find(itemToken, 1, true) ~= nil
				or k:find(itemPipeToken, 1, true) ~= nil then
				match = true
			end
			if match then
				deBreakdownMemo[k] = nil
				removed = removed + 1
			end
		end
		if removed > 0 then
			deBreakdownCount = math.max(0, deBreakdownCount - removed)
		end
		return removed
	end

	-- Targeted invalidation for GET_ITEM_INFO_RECEIVED so unrelated breakdowns, fast EVs, and static profiles stay warm.
	function ns.InvalidateDEItem(itemID)
		local id = readable(itemID) and tonumber(itemID) or nil
		if not isFiniteNumber(id) or id <= 0 or id ~= math.floor(id) then
			return false
		end
		if id == ns.DE_ARCANE_SALVAGER_ITEM_ID then
			clearASItemSpellCache()
		end
		if ns.DE_MAT_INFO[id] then
			deBreakdownMemo = {}
			deBreakdownCount = 0
			deNormCacheRev = nil
			deNormCacheEcon = nil
			resetFastValMemo(nil)
			return true
		end
		invalidateDEBreakdownTarget(id, nil)
		return true
	end

	function ns.GetDEObservationVersion()
		return deObsVersion
	end

	function ns.IsDisenchantMaterial(itemID)
		local id = tonumber(itemID)
		return (id ~= nil and ns.DE_MAT_INFO[id] ~= nil) and true or false
	end

	-- -------------------------------------------------------------------------
	-- Persistent Metadata Cache & Live DE Observations Store
	-- -------------------------------------------------------------------------

	local DE_DB_META_MAX = 4096
	local DE_DB_META_EVICT = 512
	local deMetaDBRef = nil
	local deMetaDBCount = 0
	local MAX_BY_ITEM_OBS = 2000
	local BY_ITEM_OBS_EVICT_BATCH = 64
	local byItemObsRef = nil
	local byItemObsCount = 0

	local function cacheItemMetaInDB(itemID, quality, ilvl, classID, subclassID, equipLoc)
		local db = _G.MerchantMasterDB
		if type(db) ~= "table" then return end
		if not isFiniteNumber(itemID) or itemID <= 0 or itemID ~= math.floor(itemID) then return end
		if not isFiniteNumber(quality) or not isFiniteNumber(classID) then return end
		local mc = db.deItemMetaCache
		if type(mc) ~= "table" then
			mc = {}
			db.deItemMetaCache = mc
			deMetaDBRef = mc
			deMetaDBCount = 0
		elseif mc ~= deMetaDBRef then
			deMetaDBRef = mc
			local n = 0
			for _ in pairs(mc) do n = n + 1 end
			deMetaDBCount = n
		end
		local q = math.floor(quality)
		local lv = isFiniteNumber(ilvl) and math.max(0, math.floor(ilvl)) or 0
		local c = math.floor(classID)
		local sc = isFiniteNumber(subclassID) and math.floor(subclassID) or 0
		local eq = (readable(equipLoc) and type(equipLoc) == "string") and equipLoc or ""
		local prev = mc[itemID]
		if type(prev) == "table" then
			if prev.q == q and prev.ilvl == lv and prev.c == c and prev.sc == sc and prev.eq == eq then
				return
			end
			prev.q, prev.ilvl, prev.c, prev.sc, prev.eq = q, lv, c, sc, eq
			return
		end
		if deMetaDBCount >= DE_DB_META_MAX then
			local removed = 0
			for k in pairs(mc) do
				mc[k] = nil
				removed = removed + 1
				if removed >= DE_DB_META_EVICT then break end
			end
			deMetaDBCount = math.max(0, deMetaDBCount - removed)
		end
		mc[itemID] = { q = q, ilvl = lv, c = c, sc = sc, eq = eq }
		deMetaDBCount = deMetaDBCount + 1
	end

	local INV_TO_EQUIPLOC = {
		[0] = "",
		[1] = "INVTYPE_HEAD",
		[2] = "INVTYPE_NECK",
		[3] = "INVTYPE_SHOULDER",
		[4] = "INVTYPE_BODY",
		[5] = "INVTYPE_CHEST",
		[6] = "INVTYPE_WAIST",
		[7] = "INVTYPE_LEGS",
		[8] = "INVTYPE_FEET",
		[9] = "INVTYPE_WRIST",
		[10] = "INVTYPE_HAND",
		[11] = "INVTYPE_FINGER",
		[12] = "INVTYPE_TRINKET",
		[13] = "INVTYPE_WEAPON",
		[14] = "INVTYPE_SHIELD",
		[15] = "INVTYPE_RANGED",
		[16] = "INVTYPE_CLOAK",
		[17] = "INVTYPE_2HWEAPON",
		[18] = "INVTYPE_BAG",
		[19] = "INVTYPE_TABARD",
		[20] = "INVTYPE_ROBE",
		[21] = "INVTYPE_WEAPONMAINHAND",
		[22] = "INVTYPE_WEAPONOFFHAND",
		[23] = "INVTYPE_HOLDABLE",
		[24] = "INVTYPE_AMMO",
		[25] = "INVTYPE_THROWN",
		[26] = "INVTYPE_RANGEDRIGHT",
		[27] = "INVTYPE_QUIVER",
		[28] = "INVTYPE_RELIC",
	}

	local function unpackEquipMeta(packed)
		if type(packed) ~= "number" or packed <= 0 then return nil end
		local q = packed % 8
		local ilvl = math.floor(packed / 8) % 512
		local cBit = math.floor(packed / 4096) % 2
		local sc = math.floor(packed / 8192) % 32
		local inv = math.floor(packed / 262144) % 64
		return {
			q = q,
			ilvl = ilvl,
			c = (cBit == 0) and WEAPON or ARMOR,
			sc = sc,
			eq = INV_TO_EQUIPLOC[inv] or "",
		}
	end

	local function lookupFallbackMeta(itemID)
		local staticMeta = ns.DE_ITEM_META and ns.DE_ITEM_META[itemID]
		if type(staticMeta) == "table" and isFiniteNumber(staticMeta.q) and isFiniteNumber(staticMeta.c) then
			return staticMeta, "static"
		end
		local packed = ns.DE_EQUIP_PACKED and ns.DE_EQUIP_PACKED[itemID]
		if type(packed) == "number" and packed > 0 then
			local decoded = unpackEquipMeta(packed)
			if decoded and isFiniteNumber(decoded.q) and isFiniteNumber(decoded.c) then
				return decoded, "static_db2"
			end
		end
		local db = _G.MerchantMasterDB
		local mc = (type(db) == "table") and db.deItemMetaCache or nil
		local cachedMeta = (type(mc) == "table") and mc[itemID] or nil
		if type(cachedMeta) == "table" and isFiniteNumber(cachedMeta.q) and isFiniteNumber(cachedMeta.c) then
			return cachedMeta, "cache"
		end
		return nil, nil
	end

	local function sanitizeObsEntry(entry)
		if type(entry) ~= "table" then return nil end
		local casts = isFiniteNumber(entry.casts) and math.floor(entry.casts) or 0
		if casts <= 0 then return nil end
		local asCasts = isFiniteNumber(entry.asCasts) and math.floor(entry.asCasts) or 0
		if asCasts < 0 then asCasts = 0 end
		if asCasts > casts then asCasts = casts end
		local rawMats = type(entry.mats) == "table" and entry.mats or nil
		if not rawMats then return nil end

		local asMult = 1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20)
		local effDenom = (casts - asCasts) + (asCasts * asMult)
		if effDenom <= 0 then effDenom = casts end

		local cleanMats = {}
		local hasAny = false
		for k, m in pairs(rawMats) do
			local matID = tonumber(k)
			if matID and isFiniteNumber(matID) and matID > 0 and matID == math.floor(matID) and type(m) == "table" then
				local drops = isFiniteNumber(m.drops) and math.floor(m.drops) or 0
				local totalQty = isFiniteNumber(m.totalQty) and m.totalQty or 0
				if drops > 0 and totalQty > 0 then
					if drops > casts then drops = casts end
					local minQty = isFiniteNumber(m.minQty) and m.minQty or 1
					local maxQty = isFiniteNumber(m.maxQty) and m.maxQty or minQty
					if minQty < 0 then minQty = 0 end
					if maxQty < minQty then maxQty = minQty end
					local isLegacyFixed1 = maxQty <= 1
					local baseMinQty = isFiniteNumber(m.baseMinQty) and m.baseMinQty or nil
					local baseMaxQty = isFiniteNumber(m.baseMaxQty) and m.baseMaxQty or nil
					if baseMinQty == nil then
						baseMinQty = (asCasts == casts and not isLegacyFixed1) and (minQty / asMult) or minQty
					end
					if baseMaxQty == nil then
						baseMaxQty = (asCasts == casts and not isLegacyFixed1) and (maxQty / asMult) or maxQty
					end
					if baseMinQty < 0 then baseMinQty = 0 end
					if baseMaxQty < baseMinQty then baseMaxQty = baseMinQty end
					local baseQty = isFiniteNumber(m.baseQty) and m.baseQty or nil
					if baseQty ~= nil and baseQty < 0 then baseQty = nil end
					-- Unbiased baseline expected quantity per cast:
					--   * Preferred: baseQty / casts (where each eligible AS cast contributed qty / (1 + AS_BONUS) to baseQty)
					--   * Legacy fallback (entries lacking baseQty): totalQty / ((casts - asCasts) + asCasts * (1 + AS_BONUS)) for variable-range mats
					local avgQty = (baseQty ~= nil) and (baseQty / casts)
						or (isLegacyFixed1 and (totalQty / casts) or (totalQty / effDenom))
					local dropRate = drops / casts
					if dropRate > 1 then dropRate = 1 end
					cleanMats[matID] = {
						drops = drops,
						totalQty = totalQty,
						baseQty = baseQty or (avgQty * casts),
						minQty = minQty,
						maxQty = maxQty,
						baseMinQty = baseMinQty,
						baseMaxQty = baseMaxQty,
						avgQty = avgQty,
						dropRate = dropRate,
					}
					hasAny = true
				end
			end
		end
		if not hasAny then return nil end
		return {
			casts = casts,
			asCasts = asCasts,
			mats = cleanMats,
			lastSource = (entry.lastSource == "helper") and "helper" or "manual",
			lastAt = isFiniteNumber(entry.lastAt) and entry.lastAt or 0,
		}
	end

	local function ensureObsStore()
		local db = _G.MerchantMasterDB
		if type(db) ~= "table" then return nil end
		local obs = db.deObservations
		if type(obs) ~= "table" then
			obs = { version = 1, byBucket = {}, byItem = {} }
			db.deObservations = obs
		end
		if type(obs.byBucket) ~= "table" then obs.byBucket = {} end
		if type(obs.byItem) ~= "table" then obs.byItem = {} end
		if not isFiniteNumber(obs.version) then obs.version = 1 end
		return obs
	end

	local function getOrInitRawObsEntry(container, key)
		local e = container[key]
		if type(e) ~= "table" then
			e = { casts = 0, asCasts = 0, mats = {} }
			container[key] = e
			return e
		end
		local casts = isFiniteNumber(e.casts) and math.floor(e.casts) or 0
		if casts < 0 then casts = 0 end
		local asCasts = isFiniteNumber(e.asCasts) and math.floor(e.asCasts) or 0
		if asCasts < 0 then asCasts = 0 end
		if asCasts > casts then asCasts = casts end
		e.casts = casts
		e.asCasts = asCasts
		if type(e.mats) ~= "table" then e.mats = {} end
		return e
	end

	local function applyCastToEntry(entry, castQty, isAS, sourceTag, nowTs, salvagerEligibleByMat)
		local asMult = 1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20)
		-- Backfill baseQty & baseMinQty/baseMaxQty on legacy pre-existing mat records before adding this cast
		if entry.casts > 0 then
			local oldEff = (entry.casts - entry.asCasts) + (entry.asCasts * asMult)
			if oldEff <= 0 then oldEff = entry.casts end
			for matID, m in pairs(entry.mats) do
				if type(m) == "table" then
					local isLegacyFixed1 = isFiniteNumber(m.maxQty) and m.maxQty <= 1
					if not isFiniteNumber(m.baseQty) and isFiniteNumber(m.totalQty) then
						m.baseQty = isLegacyFixed1 and m.totalQty or ((m.totalQty / oldEff) * entry.casts)
					end
					if not isFiniteNumber(m.baseMinQty) and isFiniteNumber(m.minQty) then
						m.baseMinQty = (entry.asCasts == entry.casts and not isLegacyFixed1) and (m.minQty / asMult) or m.minQty
					end
					if not isFiniteNumber(m.baseMaxQty) and isFiniteNumber(m.maxQty) then
						m.baseMaxQty = (entry.asCasts == entry.casts and not isLegacyFixed1) and (m.maxQty / asMult) or m.maxQty
					end
				end
			end
		end

		entry.casts = entry.casts + 1
		if isAS then
			entry.asCasts = entry.asCasts + 1
		end
		entry.lastSource = sourceTag
		entry.lastAt = nowTs

		for matID, qty in pairs(castQty) do
			local knownEligible = nil
			if type(salvagerEligibleByMat) == "table" then
				knownEligible = salvagerEligibleByMat[matID]
			end
			local matEligible
			if knownEligible ~= nil then
				matEligible = knownEligible
			else
				local prevM = entry.mats[matID]
				local prevMax = (type(prevM) == "table" and isFiniteNumber(prevM.maxQty)) and prevM.maxQty or qty
				matEligible = (qty > 1) or (prevMax > 1)
			end
			local normQty = (isAS and matEligible) and (qty / asMult) or qty
			local m = entry.mats[matID]
			if type(m) ~= "table" then
				m = { drops = 0, totalQty = 0, baseQty = 0, minQty = qty, maxQty = qty, baseMinQty = normQty, baseMaxQty = normQty }
				entry.mats[matID] = m
			end
			local prevDrops = isFiniteNumber(m.drops) and math.floor(m.drops) or 0
			local prevTotal = isFiniteNumber(m.totalQty) and m.totalQty or 0
			local prevBase = isFiniteNumber(m.baseQty) and m.baseQty or prevTotal
			local prevMin = isFiniteNumber(m.minQty) and m.minQty or qty
			local prevMax = isFiniteNumber(m.maxQty) and m.maxQty or qty
			local prevBaseMin = isFiniteNumber(m.baseMinQty) and m.baseMinQty or normQty
			local prevBaseMax = isFiniteNumber(m.baseMaxQty) and m.baseMaxQty or normQty

			m.drops = prevDrops + 1
			m.totalQty = prevTotal + qty
			m.baseQty = prevBase + normQty
			m.minQty = (qty < prevMin) and qty or prevMin
			m.maxQty = (qty > prevMax) and qty or prevMax
			m.baseMinQty = (normQty < prevBaseMin) and normQty or prevBaseMin
			m.baseMaxQty = (normQty > prevBaseMax) and normQty or prevBaseMax
		end
	end

	function ns.GetDEMaterialMeta(matID)
		local info = ns.DE_MAT_INFO[matID]
		local liveName
		local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		if getInfo then
			local nm = getInfo(matID)
			if readable(nm) and type(nm) == "string" and nm ~= "" then
				liveName = nm
			end
		end
		local fallbackName = (ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[matID]) or (info and info.name) or ("Item #" .. tostring(matID))
		local name = liveName or fallbackName
		local quality = (info and info.quality) or 1
		local colorHex = QUALITY_HEX[quality] or QUALITY_HEX[1]
		return name, quality, colorHex, (info and info.kind) or "Material"
	end

	function ns.FormatDEChancePct(matRate)
		local pct = (tonumber(matRate) or 0) * 100
		if math.abs(pct - math.floor(pct + 0.5)) < 1e-4 then
			return tostring(math.floor(pct + 0.5))
		end
		return (string.format("%.2f", pct):gsub("0+$", ""):gsub("%.$", ""))
	end

	function ns.FormatDEAmount(amountOfMats)
		local v = tonumber(amountOfMats) or 0
		if math.abs(v - math.floor(v + 0.5)) < 1e-4 then
			return tostring(math.floor(v + 0.5))
		end
		return (string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", ""))
	end

	function ns.IsItemDisenchantable(itemID, itemLink, hintMeta)
		if not isFiniteNumber(itemID) or itemID <= 0 or itemID ~= math.floor(itemID) then
			return false, "invalid", nil
		end
		if ns.DE_NON_DISENCHANTABLE[itemID] then
			return false, "blacklisted", nil
		end
		local safeLink = (readable(itemLink) and type(itemLink) == "string" and itemLink ~= "") and itemLink or nil
		local safeHint = (readable(hintMeta) and type(hintMeta) == "table") and hintMeta or nil

		local name, quality, ilvl, equipLoc, classID, subclassID
		local metaSource = nil

		-- 1. Try live WoW client GetItemInfo on bare itemID first so base cache never stores scaled link ilvl
		local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		if getInfo then
			local lName, _, lQuality, lIlvl, _, _, _, _, lEquipLoc, _, _, lClassID, lSubclassID = getInfo(itemID)
			local fromBareID = (readable(lName) and lName and readable(lClassID) and lClassID and readable(lQuality) and lQuality) and true or false
			if not fromBareID and safeLink then
				lName, _, lQuality, lIlvl, _, _, _, _, lEquipLoc, _, _, lClassID, lSubclassID = getInfo(safeLink)
			end
			if readable(lName) and lName and readable(lClassID) and lClassID and readable(lQuality) and lQuality then
				name = lName
				quality = lQuality
				ilvl = readable(lIlvl) and lIlvl or 0
				equipLoc = (readable(lEquipLoc) and type(lEquipLoc) == "string") and lEquipLoc or ""
				classID = lClassID
				subclassID = (readable(lSubclassID) and type(lSubclassID) == "number") and lSubclassID or 0
				metaSource = "live"
				-- Only persist unscaled bare-itemID metadata into deItemMetaCache
				if fromBareID then
					cacheItemMetaInDB(itemID, quality, ilvl, classID, subclassID, equipLoc)
				end
			end
		end

		-- 2. Fallback to static ns.DE_ITEM_META, packed DB2 ns.DE_EQUIP_PACKED, then persistent MerchantMasterDB.deItemMetaCache
		if not metaSource then
			local fb, fbSrc = lookupFallbackMeta(itemID)
			if fb then
				quality = fb.q
				ilvl = tonumber(fb.ilvl) or 0
				classID = fb.c
				subclassID = tonumber(fb.sc) or 0
				equipLoc = type(fb.eq) == "string" and fb.eq or ""
				name = (ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[itemID])
					or (ns.ITEMS and ns.ITEMS[itemID] and ns.ITEMS[itemID].name)
					or ("Item #" .. tostring(itemID))
				metaSource = fbSrc
			end
		end

		-- 3. Fast-reject non-equipment via GetItemInfoInstant unconditionally when live & static/packed/DB fallbacks miss,
		--    and synthesize browse_hint metadata when safeHint is provided.
		if not metaSource then
			local instClassID, instSubclassID, instEquipLoc
			local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
			if type(getInstant) == "function" then
				local okI, _, _, _, iEquipLoc, _, iClassID, iSubclassID = pcall(getInstant, safeLink or itemID)
				if okI then
					if readable(iClassID) and isFiniteNumber(iClassID) then
						instClassID = math.floor(iClassID)
					end
					if readable(iSubclassID) and isFiniteNumber(iSubclassID) then
						instSubclassID = math.floor(iSubclassID)
					end
					if readable(iEquipLoc) and type(iEquipLoc) == "string" then
						instEquipLoc = iEquipLoc
					end
				end
			end

			local hClassID = instClassID
			if hClassID == nil and safeHint and isFiniteNumber(safeHint.classID) then
				hClassID = math.floor(safeHint.classID)
			end
			local hSubclassID = instSubclassID
			if hSubclassID == nil then
				hSubclassID = (safeHint and isFiniteNumber(safeHint.subclassID)) and math.floor(safeHint.subclassID) or 0
			end
			local hEquipLoc = (instEquipLoc and instEquipLoc ~= "") and instEquipLoc
				or ((safeHint and readable(safeHint.equipLoc) and type(safeHint.equipLoc) == "string") and safeHint.equipLoc or "")

			if hClassID ~= nil and hClassID ~= ARMOR and hClassID ~= WEAPON then
				return false, "ineligible", nil
			end
			if hEquipLoc ~= "" and DE_EXCLUDED_EQUIPLOCS[hEquipLoc] then
				return false, "ineligible", nil
			end
			if hEquipLoc == "" and instClassID ~= nil and instEquipLoc == "" then
				return false, "ineligible", nil
			end
			if hClassID == WEAPON and (hSubclassID == 20 or hSubclassID == 16) then
				return false, "ineligible", nil
			end
			if hClassID == ARMOR and hSubclassID == 5 then
				return false, "ineligible", nil
			end

			if safeHint then
				local hQuality = isFiniteNumber(safeHint.quality) and math.floor(safeHint.quality) or nil
				local hIlvl = isFiniteNumber(safeHint.ilvl) and math.floor(safeHint.ilvl) or nil
				if hQuality ~= nil and (hQuality < 2 or hQuality > 4) then
					return false, "ineligible", nil
				end
				if hClassID ~= nil and hQuality ~= nil and hIlvl ~= nil and hIlvl > 0 and hEquipLoc ~= "" then
					classID = hClassID
					subclassID = hSubclassID
					equipLoc = hEquipLoc
					quality = hQuality
					ilvl = hIlvl
					name = (readable(safeHint.name) and type(safeHint.name) == "string" and safeHint.name ~= "" and safeHint.name)
						or (ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[itemID])
						or (ns.ITEMS and ns.ITEMS[itemID] and ns.ITEMS[itemID].name)
						or ("Item #" .. tostring(itemID))
					metaSource = "browse_hint"
				end
			end
		end

		if not metaSource then
			if ns.RequestItemDataLoad then ns.RequestItemDataLoad(itemID) end
			return nil, "uncached", nil
		end

		if (classID ~= ARMOR and classID ~= WEAPON) or quality < 2 or quality > 4 then
			return false, "ineligible", nil
		end
		-- Exclude Fishing Poles (weapon subclass 20), Thrown weapons (weapon subclass 16), and Cosmetic armor (armor subclass 5)
		if classID == WEAPON and (subclassID == 20 or subclassID == 16) then
			return false, "ineligible", nil
		end
		if classID == ARMOR and subclassID == 5 then
			return false, "ineligible", nil
		end
		if not readable(equipLoc) or not equipLoc or DE_EXCLUDED_EQUIPLOCS[equipLoc] then
			return false, "ineligible", nil
		end

		-- Preserve itemLink detailed item level override regardless of live vs static/cache metadata source
		local appliedDetailedIlvl = false
		if safeLink then
			local getDetailed = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
			if getDetailed then
				local ok, detailed = pcall(getDetailed, safeLink)
				if ok and readable(detailed) and type(detailed) == "number" and detailed > 0 then
					ilvl = detailed
					appliedDetailedIlvl = true
				end
			end
		end
		-- Apply scaled Browse hintMeta.ilvl override when no itemLink detailed ilvl was read
		if not appliedDetailedIlvl and safeHint and isFiniteNumber(safeHint.ilvl) and safeHint.ilvl > 0 then
			ilvl = math.floor(safeHint.ilvl)
		end
		if not readable(ilvl) or type(ilvl) ~= "number" or ilvl <= 0 then
			return false, "ineligible", nil
		end

		return true, nil, {
			itemID = itemID,
			name = name,
			quality = quality,
			qualityName = QUALITY_NAMES[quality] or "Unknown",
			ilvl = ilvl,
			classID = classID,
			className = (classID == WEAPON) and "Weapon" or "Armor",
			subclassID = subclassID,
			equipLoc = equipLoc,
			metaSource = metaSource,
		}
	end

	-- Records one observed Disenchant cast into MerchantMasterDB.deObservations (both byItem and byBucket).
	-- lootedMats accepts either:
	--   * array of { itemID = matID, qty = count }
	--   * map of [matID] = count
	-- opts = { itemLink = string, arcaneSalvager = boolean, source = "manual" | "helper" }
	-- Arcane Salvager normalization:
	--   Each AS cast stores raw loot in totalQty/minQty/maxQty while contributing qty / (1 + DE_ARCANE_SALVAGER_BONUS)
	--   to baseQty, so AS (+20%) observations combine cleanly with non-AS casts without inflating the non-AS baseline.
	function ns.RecordDEObservation(sourceItemID, lootedMats, opts)
		opts = (readable(opts) and type(opts) == "table") and opts or {}
		local itemLink = (readable(opts.itemLink) and type(opts.itemLink) == "string") and opts.itemLink or nil
		local srcID = readable(sourceItemID) and tonumber(sourceItemID) or nil
		if (not srcID or not isFiniteNumber(srcID) or srcID <= 0) and itemLink then
			srcID = tonumber(itemLink:match("item:(%d+)"))
		end
		if not srcID or not isFiniteNumber(srcID) or srcID <= 0 or srcID ~= math.floor(srcID) then
			return false, "invalid"
		end
		if not readable(lootedMats) or type(lootedMats) ~= "table" then
			return false, "empty_loot"
		end

		-- Aggregate looted stacks per matID for this single DE cast
		local castQty = {}
		local matCount = 0
		if #lootedMats > 0 then
			for _, row in ipairs(lootedMats) do
				if readable(row) and type(row) == "table" then
					local rawMid = row.itemID or row.id
					local rawQty = row.qty or row.count
					local mid = readable(rawMid) and tonumber(rawMid) or nil
					local qty = readable(rawQty) and tonumber(rawQty) or nil
					if mid and isFiniteNumber(mid) and mid > 0 and mid == math.floor(mid)
						and qty and isFiniteNumber(qty) and qty > 0 then
						if not castQty[mid] then matCount = matCount + 1 end
						castQty[mid] = (castQty[mid] or 0) + qty
					end
				end
			end
		end
		if matCount == 0 then
			for k, v in pairs(lootedMats) do
				local mid = readable(k) and tonumber(k) or nil
				local qty = readable(v) and tonumber(v) or nil
				if mid and isFiniteNumber(mid) and mid > 0 and mid == math.floor(mid)
					and qty and isFiniteNumber(qty) and qty > 0 then
					if not castQty[mid] then matCount = matCount + 1 end
					castQty[mid] = (castQty[mid] or 0) + qty
				end
			end
		end
		if matCount == 0 then
			return false, "empty_loot"
		end

		local ok, err, meta = ns.IsItemDisenchantable(srcID, itemLink)
		if ok == false then
			return false, err or "ineligible"
		end

		local store = ensureObsStore()
		if not store then
			return false, "no_db"
		end

		local bucketKey = nil
		local salvagerEligibleByMat = nil
		if meta and meta.classID and meta.quality and meta.ilvl then
			bucketKey = tostring(meta.classID) .. ":" .. tostring(meta.quality) .. ":" .. tostring(meta.ilvl)
			local baseRows = ns.GetItemDEProfile and ns.GetItemDEProfile(srcID, itemLink, meta)
			if type(baseRows) == "table" and #baseRows > 0 then
				salvagerEligibleByMat = {}
				for _, br in ipairs(baseRows) do
					if br and br.matID then
						salvagerEligibleByMat[br.matID] = ns.IsDEOutcomeSalvagerEligible(br)
					end
				end
			end
		end

		local isAS = (opts.arcaneSalvager == true)
		local sourceTag = (opts.source == "helper") and "helper" or "manual"
		local nowTs = (type(_G.time) == "function") and _G.time() or 0

		local byItem = store.byItem
		if byItem ~= byItemObsRef then
			byItemObsRef = byItem
			local n = 0
			for _ in pairs(byItem) do
				n = n + 1
			end
			byItemObsCount = n
		end
		local isNewItemEntry = (type(byItem[srcID]) ~= "table")
		local itemEntry = getOrInitRawObsEntry(byItem, srcID)
		if isNewItemEntry then
			byItemObsCount = byItemObsCount + 1
		end
		applyCastToEntry(itemEntry, castQty, isAS, sourceTag, nowTs, salvagerEligibleByMat)

		-- Bound per-item observation store so SavedVariables never grow unbounded (byBucket retains aggregate stats)
		if byItemObsCount > MAX_BY_ITEM_OBS then
			local candidates = {}
			local realCount = 0
			for k, v in pairs(byItem) do
				realCount = realCount + 1
				if k ~= srcID then
					local lastAt = (type(v) == "table" and isFiniteNumber(v.lastAt)) and v.lastAt or 0
					local casts = (type(v) == "table" and isFiniteNumber(v.casts)) and v.casts or 0
					candidates[#candidates + 1] = { key = k, lastAt = lastAt, casts = casts }
				end
			end
			byItemObsCount = realCount
			if byItemObsCount > MAX_BY_ITEM_OBS then
				table.sort(candidates, function(a, b)
					if a.lastAt ~= b.lastAt then return a.lastAt < b.lastAt end
					if a.casts ~= b.casts then return a.casts < b.casts end
					return tostring(a.key) < tostring(b.key)
				end)
				local over = byItemObsCount - MAX_BY_ITEM_OBS
				local toDrop = math.min(#candidates, math.max(over, BY_ITEM_OBS_EVICT_BATCH))
				for i = 1, toDrop do
					byItem[candidates[i].key] = nil
				end
				byItemObsCount = math.max(0, byItemObsCount - toDrop)
			end
		end

		if bucketKey then
			local bucketEntry = getOrInitRawObsEntry(store.byBucket, bucketKey)
			applyCastToEntry(bucketEntry, castQty, isAS, sourceTag, nowTs, salvagerEligibleByMat)
		end

		deObsVersion = deObsVersion + 1
		invalidateDEBreakdownTarget(srcID, meta)
		return true, bucketKey
	end

	-- O(1) check returning true if live observations meet blending threshold for itemID or c:q:ilvl bucket.
	function ns.HasDEObservations(itemID, classID, quality, ilvl)
		local db = _G.MerchantMasterDB
		local obs = (type(db) == "table") and db.deObservations or nil
		if type(obs) ~= "table" then return false end
		local minCasts = ns.DE_LEARN_MIN_CASTS or 3
		if isFiniteNumber(itemID) and itemID > 0 and type(obs.byItem) == "table" then
			local ie = obs.byItem[itemID]
			if type(ie) == "table" and isFiniteNumber(ie.casts) and math.floor(ie.casts) >= minCasts then
				return true
			end
		end
		if isFiniteNumber(classID) and isFiniteNumber(quality) and isFiniteNumber(ilvl)
			and type(obs.byBucket) == "table" and next(obs.byBucket) ~= nil then
			local bk = tostring(math.floor(classID)) .. ":" .. tostring(math.floor(quality)) .. ":" .. tostring(math.floor(ilvl))
			local be = obs.byBucket[bk]
			if type(be) == "table" and isFiniteNumber(be.casts) and math.floor(be.casts) >= minCasts then
				return true
			end
		end
		return false
	end

	-- Returns sanitized observation stats for an item (preferring its c:q:ilvl bucket unless byItem has more/newer casts), or nil.
	function ns.GetDEObservationStats(itemID, itemLink, hintMeta, resolvedMeta)
		if not isFiniteNumber(itemID) or itemID <= 0 then
			return nil
		end
		local db = _G.MerchantMasterDB
		local obs = (type(db) == "table") and db.deObservations or nil
		if type(obs) ~= "table" then
			return nil
		end
		local hasByItem = (type(obs.byItem) == "table" and next(obs.byItem) ~= nil)
		local hasByBucket = (type(obs.byBucket) == "table" and next(obs.byBucket) ~= nil)
		if not hasByItem and not hasByBucket then
			return nil
		end

		local itemStats = hasByItem and sanitizeObsEntry(obs.byItem[itemID]) or nil
		local bucketKey = nil
		if hasByBucket or itemStats then
			local meta = (readable(resolvedMeta) and type(resolvedMeta) == "table") and resolvedMeta or nil
			if not meta then
				local ok
				ok, _, meta = ns.IsItemDisenchantable(itemID, itemLink, hintMeta)
				if not ok then meta = nil end
			end
			if meta and meta.classID and meta.quality and meta.ilvl then
				bucketKey = tostring(meta.classID) .. ":" .. tostring(meta.quality) .. ":" .. tostring(meta.ilvl)
			end
		end

		local bucketStats = (bucketKey and hasByBucket) and sanitizeObsEntry(obs.byBucket[bucketKey]) or nil

		local primary = bucketStats
		if not primary then
			primary = itemStats
		elseif itemStats then
			if itemStats.casts > primary.casts
				or (itemStats.casts == primary.casts and (itemStats.lastAt or 0) > (primary.lastAt or 0)) then
				primary = itemStats
			end
		end
		if not primary then
			return nil
		end
		return {
			casts = primary.casts,
			asCasts = primary.asCasts,
			itemCasts = itemStats and itemStats.casts or 0,
			bucketKey = bucketKey,
			mats = primary.mats,
			lastSource = primary.lastSource,
			lastAt = primary.lastAt,
		}
	end

	local function collectDEDataRows(classID, quality, effIlvl)
		local out = {}
		for _, matID in ipairs(DE_MAT_ORDER) do
			local target = ns.DE_DATA[matID]
			if target and target.sourceInfo then
				for _, info in ipairs(target.sourceInfo) do
					if info.class == classID
						and info.quality == quality
						and effIlvl >= info.minItemLevel
						and effIlvl <= info.maxItemLevel then
						out[#out + 1] = {
							matID, info.matRate, info.minAmount, info.maxAmount, info.amountOfMats,
							matID = matID,
							chance = info.matRate,
							matRate = info.matRate,
							minQty = info.minAmount,
							maxQty = info.maxAmount,
							minAmount = info.minAmount,
							maxAmount = info.maxAmount,
							amountOfMats = info.amountOfMats,
							requiredSkill = 1,
						}
						break
					end
				end
			end
		end
		return out
	end

	local function resolveDEBucketProfile(classID, quality, ilvl)
		local profKey = tostring(classID) .. ":" .. tostring(quality) .. ":" .. tostring(ilvl)
		local cached = deProfileMemo[profKey]
		if cached then
			if cached.err then return nil, cached.err, false, nil end
			return cached.rows, nil, cached.isEstimated == true, cached.estimateReason
		end

		local out = collectDEDataRows(classID, quality, ilvl)
		local isEstimated = false
		local estimateReason = nil

		if #out == 0 then
			if ilvl > 99 then
				out = collectDEDataRows(classID, quality, 99)
				if #out > 0 then
					isEstimated = true
					estimateReason = "clamped_high_ilvl"
				end
			elseif quality == 4 and ilvl >= 20 and ilvl < 40 then
				local shardID
				if ilvl <= 25 then
					shardID = 10978
				elseif ilvl <= 30 then
					shardID = 11084
				elseif ilvl <= 35 then
					shardID = 11138
				else
					shardID = 11139
				end
				out[1] = {
					shardID, 1.0, 2, 4, 3.0,
					matID = shardID,
					chance = 1.0,
					matRate = 1.0,
					minQty = 2,
					maxQty = 4,
					minAmount = 2,
					maxAmount = 4,
					amountOfMats = 3.0,
					requiredSkill = 1,
				}
				isEstimated = true
				estimateReason = "estimated_low_epic"
			elseif ilvl >= 1 and ilvl < 5 then
				out = collectDEDataRows(classID, quality, 5)
				if #out > 0 then
					isEstimated = true
					estimateReason = "clamped_low_ilvl"
				end
			end
		end

		if #out == 0 then
			setProfileMemo(profKey, { err = "out_of_band" })
			return nil, "out_of_band", false, nil
		end

		table.sort(out, function(a, b)
			if a.matRate ~= b.matRate then return a.matRate > b.matRate end
			return a.matID < b.matID
		end)

		setProfileMemo(profKey, {
			rows = out,
			isEstimated = isEstimated,
			estimateReason = estimateReason,
		})
		return out, nil, isEstimated, estimateReason
	end

	-- Returns outcomes (array of rows), errOrNil, metaInfo, isEstimated, estimateReason
	-- Each row supports both positional [1]=matID,[2]=matRate,[3]=minAmount,[4]=maxAmount,[5]=amountOfMats
	-- and named keys (matID, matRate, minAmount, maxAmount, amountOfMats, chance, minQty, maxQty).
	function ns.GetItemDEProfile(itemID, itemLink, hintMeta)
		local ok, err, meta = ns.IsItemDisenchantable(itemID, itemLink, hintMeta)
		if ok == nil then
			return nil, err or "uncached", nil, false, nil
		end
		if not ok or not meta then
			return nil, err or "ineligible", nil, false, nil
		end
		local rows, profErr, isEstimated, estimateReason = resolveDEBucketProfile(meta.classID, meta.quality, meta.ilvl)
		if profErr then
			return nil, profErr, meta, false, nil
		end
		return rows, nil, meta, isEstimated, estimateReason
	end

	local function getPriceDataRev()
		if type(ns.GetPriceDataRevision) == "function" then
			local r = ns.GetPriceDataRevision()
			if isFiniteNumber(r) then return r end
		end
		local ep = ns.priceCacheEpoch
		return isFiniteNumber(ep) and ep or 0
	end

	local function resolveDEContext(applyAHCut, econOverride, ahCutOverride)
		local applyCut = (applyAHCut ~= false)
		local explicitEcon = (readable(econOverride) and type(econOverride) == "string" and econOverride ~= "")
			and econOverride or nil
		local activeEcon = explicitEcon
		if not activeEcon and type(ns.CurrentEconomyInfo) == "function" then
			local okE, info = pcall(ns.CurrentEconomyInfo)
			if okE and readable(info) and type(info) == "table"
				and readable(info.effectiveKey) and type(info.effectiveKey) == "string" then
				activeEcon = info.effectiveKey
			end
		end
		local priceRev = getPriceDataRev()
		local econTag = ""
		local econIsNeutral = false
		local econMatchedCache = false
		if activeEcon ~= nil and activeEcon ~= "" then
			if activeEcon == lastCtxEconRaw then
				econTag = lastCtxEconTag
				econIsNeutral = lastCtxIsNeutral
				econMatchedCache = true
			else
				econTag = activeEcon:lower()
				econIsNeutral = (econTag == "neutral" or econTag:sub(-8) == ":neutral" or econTag:sub(-8) == "-neutral" or econTag:find("blackwater", 1, true) ~= nil)
				lastCtxEconRaw = activeEcon
				lastCtxEconTag = econTag
				lastCtxIsNeutral = econIsNeutral
				lastCtxCutRate = nil
				lastCtxCutRev = nil
				lastCtxCutFn = nil
			end
		end
		local cutRate = 0
		if applyCut then
			local ov = readable(ahCutOverride) and tonumber(ahCutOverride) or nil
			if isFiniteNumber(ov) and ov >= 0 and ov < 0.99 then
				cutRate = ov
			elseif econMatchedCache and lastCtxCutRev == priceRev and lastCtxCutRate ~= nil and lastCtxCutFn == ns.GetDynamicAHCut then
				cutRate = lastCtxCutRate
			elseif type(ns.GetDynamicAHCut) == "function" then
				local okC, c = pcall(ns.GetDynamicAHCut, explicitEcon or activeEcon)
				local n = okC and readable(c) and tonumber(c) or nil
				if isFiniteNumber(n) and n >= 0 and n < 0.99 then
					cutRate = n
				else
					cutRate = 0.05
				end
				if activeEcon ~= nil and activeEcon ~= "" then
					lastCtxCutRate = cutRate
					lastCtxCutRev = priceRev
					lastCtxCutFn = ns.GetDynamicAHCut
				end
			elseif econIsNeutral then
				cutRate = 0.15
			else
				cutRate = 0.05
			end
		end
		local cutMult = applyCut and (1 - cutRate) or 1
		local cutBps = applyCut and math.floor(cutRate * 10000 + 0.5) or 0
		return applyCut, explicitEcon, activeEcon or "", econTag, cutRate, cutMult, cutBps, priceRev
	end

	local function resolveDEMatPrice(matID, explicitEcon)
		local price, srcLabel
		if explicitEcon ~= nil then
			if type(ns.GetCanonicalItemPrice) == "function" then
				local can = ns.GetCanonicalItemPrice(matID, explicitEcon)
				if readable(can) and type(can) == "table" and isFiniteNumber(can.price) and can.price > 0 then
					price = can.price
					srcLabel = readable(can.source) and can.source or nil
				end
			elseif type(ns.GetItemMarketPrice) == "function" then
				price, srcLabel = ns.GetItemMarketPrice(matID, explicitEcon)
			end
			if (not isFiniteNumber(price) or price <= 0) and type(ns.GetFallbackMarketPrice) == "function" then
				price, srcLabel = ns.GetFallbackMarketPrice(matID, explicitEcon)
			end
		else
			if type(ns.GetItemMarketPrice) == "function" then
				price, srcLabel = ns.GetItemMarketPrice(matID)
			elseif type(ns.GetCanonicalItemPrice) == "function" then
				local can = ns.GetCanonicalItemPrice(matID)
				if readable(can) and type(can) == "table" and isFiniteNumber(can.price) and can.price > 0 then
					price = can.price
					srcLabel = readable(can.source) and can.source or nil
				end
			end
			if (not isFiniteNumber(price) or price <= 0) and type(ns.GetFallbackMarketPrice) == "function" then
				price, srcLabel = ns.GetFallbackMarketPrice(matID)
			end
		end
		if isFiniteNumber(price) and price > 0 then
			return price, srcLabel
		end
		return nil, nil
	end

	local function insertionSortMedian(arr, n)
		for i = 2, n do
			local v = arr[i]
			local j = i - 1
			while j >= 1 and arr[j] > v do
				arr[j + 1] = arr[j]
				j = j - 1
			end
			arr[j + 1] = v
		end
		local mid = math.floor(n / 2)
		if (n % 2) == 1 then
			return arr[mid + 1]
		end
		return math.floor((arr[mid] + arr[mid + 1]) * 0.5 + 0.5)
	end

	-- Zero-alloc median extraction from Hist7d (strictly prior completed days) or Hist24
	local function extractSeriesMedian(series, isHist7d)
		if not readable(series) or type(series) ~= "table"
			or not readable(series.prices) or type(series.prices) ~= "table" then
			return nil, 0
		end
		local prices = series.prices
		local cnt = 0
		if isHist7d then
			local startDay = isFiniteNumber(series.startDay) and math.floor(series.startDay) or nil
			local refTs = isFiniteNumber(series.updatedAt) and series.updatedAt or 0
			local todayDay = (refTs > 0) and math.floor(refTs / 86400) or 0
			if startDay ~= nil and todayDay > 0 then
				for d = startDay, startDay + 7 do
					if d < todayDay then
						local v = prices[d]
						if isFiniteNumber(v) and v > 0 and cnt < 24 then
							cnt = cnt + 1
							SCRATCH_DE_ARR[cnt] = v
						end
					end
				end
			end
			if cnt == 0 then
				local maxK = nil
				for k in pairs(prices) do
					if isFiniteNumber(k) and (maxK == nil or k > maxK) then
						maxK = k
					end
				end
				for k, v in pairs(prices) do
					if isFiniteNumber(v) and v > 0 and k ~= maxK and cnt < 24 then
						cnt = cnt + 1
						SCRATCH_DE_ARR[cnt] = v
					end
				end
			end
		else
			local startHour = isFiniteNumber(series.startHour) and math.floor(series.startHour) or nil
			if startHour ~= nil then
				for h = startHour, startHour + 23 do
					local v = prices[h]
					if isFiniteNumber(v) and v > 0 and cnt < 24 then
						cnt = cnt + 1
						SCRATCH_DE_ARR[cnt] = v
					end
				end
			else
				for _, v in pairs(prices) do
					if isFiniteNumber(v) and v > 0 and cnt < 24 then
						cnt = cnt + 1
						SCRATCH_DE_ARR[cnt] = v
					end
				end
			end
		end
		if cnt < 3 then
			return nil, cnt
		end
		return insertionSortMedian(SCRATCH_DE_ARR, cnt), cnt
	end

	-- Zero-alloc VWAP-10 depth guard: replaces thin bait rung (<=2u with >25% cliff) with 10-unit VWAP
	local function computeDepthVWAP10(tiers)
		if not readable(tiers) or type(tiers) ~= "table" or #tiers == 0 then
			return nil, 0
		end
		local t1 = tiers[1]
		if not readable(t1) or type(t1) ~= "table" then
			return nil, 0
		end
		local p1 = isFiniteNumber(t1.price) and t1.price or 0
		if p1 <= 0 then
			return nil, 0
		end
		local totQty = 0
		local nTiers = #tiers
		for i = 1, nTiers do
			local ti = tiers[i]
			if readable(ti) and type(ti) == "table" and isFiniteNumber(ti.qty) and ti.qty > 0 then
				totQty = totQty + ti.qty
			end
		end
		if totQty <= 0 then
			return nil, 0
		end
		local q1 = isFiniteNumber(t1.qty) and t1.qty or 0
		local t2 = tiers[2]
		local p2 = (readable(t2) and type(t2) == "table" and isFiniteNumber(t2.price)) and t2.price or 0
		if q1 <= 2 and p2 > p1 * 1.25 then
			local target = (totQty < 10) and totQty or 10
			local rem, cost = target, 0
			for i = 1, nTiers do
				local ti = tiers[i]
				if readable(ti) and type(ti) == "table" and isFiniteNumber(ti.price) and ti.price > 0
					and isFiniteNumber(ti.qty) and ti.qty > 0 then
					local take = (rem < ti.qty) and rem or ti.qty
					if take > 0 then
						cost = cost + take * ti.price
						rem = rem - take
						if rem <= 0 then break end
					end
				end
			end
			if rem < target then
				return math.floor(cost / (target - rem) + 0.5), totQty
			end
		end
		return p1, totQty
	end

	-- Module-cached zero-alloc normalized DE material price table per (econTag, priceRev) (mk-17 G1 + Conflict M3)
	-- Uses min(spot/depthVWAP10, med(hist7d_prior), med(hist24), 1.15*historical) + 3:1 Essence parity.
	-- NEVER uses snapRec.marketValue alone as an upward spike cap.
	local function ensureNormalizedDEMatTable(explicitEcon, econTag, priceRev)
		if deNormCacheRev == priceRev and deNormCacheEcon == econTag then
			return DE_NORM_OUT
		end
		local pricing = (readable(ns.Pricing) and type(ns.Pricing) == "table") and ns.Pricing or nil
		local querySnap = (type(ns.QueryLocalSnapshot) == "function") and ns.QueryLocalSnapshot or nil
		local getDepthRaw = pricing and ((type(pricing.GetItemSnapshotDepthRaw) == "function" and pricing.GetItemSnapshotDepthRaw)
			or (type(pricing.GetItemSnapshotDepth) == "function" and pricing.GetItemSnapshotDepth)) or nil
		local getH7 = (pricing and type(pricing.GetItemSnapshotHist7d) == "function") and pricing.GetItemSnapshotHist7d or nil
		local getH24 = (pricing and type(pricing.GetItemSnapshotHist24) == "function") and pricing.GetItemSnapshotHist24 or nil

		for i = 1, #DE_MAT_ORDER do
			local matID = DE_MAT_ORDER[i]
			local spot, srcLabel = resolveDEMatPrice(matID, explicitEcon)
			DE_NORM_RAW[matID] = spot
			DE_NORM_SRC[matID] = srcLabel

			local qty, hist = nil, nil
			if querySnap then
				local _, snapRec = querySnap(matID, explicitEcon)
				if readable(snapRec) and type(snapRec) == "table" then
					local rq = tonumber(snapRec.qty)
					if isFiniteNumber(rq) then qty = rq end
					local rh = tonumber(snapRec.historical)
					if isFiniteNumber(rh) and rh > 0 then hist = rh end
				end
			end
			if getDepthRaw then
				local tiers = getDepthRaw(matID, explicitEcon, true)
				local vwap, dQty = computeDepthVWAP10(tiers)
				if vwap and vwap > 0 and (not spot or vwap < spot) then
					spot = vwap
				end
				if (not qty or qty <= 0) and dQty > 0 then
					qty = dQty
				end
			end

			local h7 = getH7 and extractSeriesMedian(getH7(matID, explicitEcon), true) or nil
			local h24 = getH24 and extractSeriesMedian(getH24(matID, explicitEcon), false) or nil

			-- Thin-book guard: reject unanchored <=3 unit listing (e.g., thin neutral AH spoof)
			if qty ~= nil and qty <= 3 and not h7 and not hist then
				DE_NORM_OUT[matID] = nil
			else
				local p = spot
				if h7 and h7 > 0 and (not p or h7 < p) then p = h7 end
				if h24 and h24 > 0 and (not p or h24 < p) then p = h24 end
				if hist and hist > 0 then
					local histCap = (qty ~= nil and qty <= 5) and hist or math.floor(hist * 1.15 + 0.5)
					if not p or histCap < p then p = histCap end
				end
				DE_NORM_OUT[matID] = (p and p > 0) and math.floor(p + 0.5) or nil
			end
		end

		-- Enforce 3:1 Lesser <-> Greater Essence no-arbitrage parity
		for i = 1, #ESSENCE_PAIRS do
			local pair = ESSENCE_PAIRS[i]
			local lid, gid = pair[1], pair[2]
			local lp, gp = DE_NORM_OUT[lid], DE_NORM_OUT[gid]
			if lp and gp and lp > 0 and gp > 0 then
				local gFromL = lp * 3
				local lFromG = math.floor(gp / 3)
				if lFromG < 1 then lFromG = 1 end
				DE_NORM_OUT[gid] = (gp < gFromL) and gp or gFromL
				DE_NORM_OUT[lid] = (lp < lFromG) and lp or lFromG
			end
		end

		deNormCacheRev = priceRev
		deNormCacheEcon = econTag
		return DE_NORM_OUT
	end

	local function resolveNormalizedDEMatPrice(matID, explicitEcon, econTag, priceRev)
		if ns.DE_MAT_INFO[matID] then
			ensureNormalizedDEMatTable(explicitEcon, econTag, priceRev)
			return DE_NORM_OUT[matID], DE_NORM_SRC[matID], DE_NORM_RAW[matID]
		end
		local p, s = resolveDEMatPrice(matID, explicitEcon)
		return p, s, p
	end

	function ns.GetNormalizedDEMatTable(econOverride)
		local _, explicitEcon, _, econTag, _, _, _, priceRev = resolveDEContext(false, econOverride, nil)
		return ensureNormalizedDEMatTable(explicitEcon, econTag, priceRev)
	end

	function ns.GetNormalizedDEMatPrice(matID, econOverride)
		if not isFiniteNumber(matID) or matID <= 0 then
			return nil, nil, nil
		end
		local _, explicitEcon, _, econTag, _, _, _, priceRev = resolveDEContext(false, econOverride, nil)
		local normP, srcLabel, rawP = resolveNormalizedDEMatPrice(matID, explicitEcon, econTag, priceRev)
		return normP, rawP, srcLabel
	end

	-- Fast O(1) memoized normalized DE expected value per (econKey, cutBps, priceRev, classID, quality, ilvl) bucket.
	-- Uses normalized mat pricing (mk-17 G1); when requireComplete == true (default in GetFastNormalizedDEValue),
	-- enforces zero partial-price tolerance (returns nil if any outcome mat is unpriced, mk-17 G2).
	-- Returns netCopper (or nil), isEstimated, missingPriceCount with zero per-item allocations on memo hit.
	function ns.GetFastDEExpectedValue(classID, quality, ilvl, useAS, applyAHCut, econOverride, ahCutOverride, requireComplete)
		if (classID ~= ARMOR and classID ~= WEAPON)
			or not isFiniteNumber(quality) or not isFiniteNumber(ilvl) then
			return nil, false, 0
		end
		local q = math.floor(quality)
		local lv = math.floor(ilvl)
		if q < 2 or q > 4 or lv <= 0 then
			return nil, false, 0
		end
		local applyCut, explicitEcon, _, econTag, _, cutMult, cutBps, priceRev =
			resolveDEContext(applyAHCut, econOverride, ahCutOverride)
		if priceRev ~= deFastValRev then
			resetFastValMemo(priceRev)
		end
		local subTbl
		if deFastValLastTable ~= nil and deFastValLastEcon == econTag and deFastValLastCutBps == cutBps then
			subTbl = deFastValLastTable
		else
			local bKey = econTag .. ":" .. tostring(cutBps)
			subTbl = deFastValMemo[bKey]
			if not subTbl then
				if deFastValCount >= DE_MEMO_MAX then
					resetFastValMemo(priceRev)
				end
				subTbl = {}
				deFastValMemo[bKey] = subTbl
			end
			deFastValLastEcon = econTag
			deFastValLastCutBps = cutBps
			deFastValLastTable = subTbl
		end
		local key = lv * 16 + q * 2 + (classID == ARMOR and 1 or 0)
		local entry = subTbl[key]
		if not entry then
			local rows, profErr, isEstimated = resolveDEBucketProfile(classID, q, lv)
			if profErr or not rows then
				entry = { net = nil, asNet = nil, strictNet = nil, strictAsNet = nil, missing = 0, isEst = false }
			else
				ensureNormalizedDEMatTable(explicitEcon, econTag, priceRev)
				local asMult = 1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20)
				local gross, asGross = 0, 0
				local pricedCount = 0
				local rowCount = #rows
				for i = 1, rowCount do
					local row = rows[i]
					local price = resolveNormalizedDEMatPrice(row.matID, explicitEcon, econTag, priceRev)
					if price then
						pricedCount = pricedCount + 1
						local ev = row.amountOfMats * price
						local asAmt = ns.GetDEOutcomeSalvagerAmount(row, asMult)
						gross = gross + ev
						asGross = asGross + (asAmt * price)
					end
				end
				local netCopper, asNetCopper
				local strictNet, strictAsNet
				local missingCnt = rowCount - pricedCount
				if pricedCount > 0 then
					local grossCopper = math.floor(gross + 0.5)
					local asGrossCopper = math.floor(asGross + 0.5)
					netCopper = applyCut and math.floor(grossCopper * cutMult + 0.5) or grossCopper
					asNetCopper = applyCut and math.floor(asGrossCopper * cutMult + 0.5) or asGrossCopper
					if rowCount > 0 and missingCnt == 0 then
						strictNet = netCopper
						strictAsNet = asNetCopper
					end
				end
				entry = {
					net = netCopper,
					asNet = asNetCopper,
					strictNet = strictNet,
					strictAsNet = strictAsNet,
					missing = missingCnt,
					isEst = isEstimated == true,
				}
			end
			if deFastValCount >= DE_MEMO_MAX then
				resetFastValMemo(priceRev)
				local bKey = econTag .. ":" .. tostring(cutBps)
				subTbl = {}
				deFastValMemo[bKey] = subTbl
				deFastValLastEcon = econTag
				deFastValLastCutBps = cutBps
				deFastValLastTable = subTbl
			end
			subTbl[key] = entry
			deFastValCount = deFastValCount + 1
		end
		if requireComplete == true then
			return (useAS and entry.strictAsNet or entry.strictNet), entry.isEst, entry.missing
		end
		return (useAS and entry.asNet or entry.net), entry.isEst, entry.missing
	end

	function ns.GetFastNormalizedDEValue(classID, quality, ilvl, useAS, applyAHCut, econOverride, ahCutOverride)
		return ns.GetFastDEExpectedValue(classID, quality, ilvl, useAS, applyAHCut, econOverride, ahCutOverride, true)
	end

	-- Reports price coverage across all 24 enchanting materials in DE_MAT_ORDER.
	function ns.GetDEMaterialPriceCoverage(econOverride)
		local _, explicitEcon, _, econTag, _, _, _, priceRev = resolveDEContext(false, econOverride, nil)
		local normTbl = ensureNormalizedDEMatTable(explicitEcon, econTag, priceRev)
		local total = #DE_MAT_ORDER
		local priced = 0
		local missing = 0
		local missingNames = {}
		for i = 1, total do
			local matID = DE_MAT_ORDER[i]
			local price = normTbl[matID]
			if price then
				priced = priced + 1
			else
				missing = missing + 1
				local info = ns.DE_MAT_INFO[matID]
				missingNames[#missingNames + 1] = (info and info.name) or ("Item #" .. tostring(matID))
			end
		end
		return {
			total = total,
			priced = priced,
			missing = missing,
			missingNames = missingNames,
		}
	end

	-- Computes full DE breakdown priced via normalized MerchantMaster tracked prices (mk-17 G1),
	-- with Bayesian shrinkage blending from live observed DE casts once casts >= 3.
	-- Optional opts.rawSpot = true requests unnormalized raw-spot pricing for comparison tooltips.
	-- Returns breakdownTable (or nil), errOrNil.
	function ns.GetItemDEBreakdown(itemID, itemLink, applyAHCut, hintMeta, econOverride, ahCutOverride, opts)
		if not isFiniteNumber(itemID) or itemID <= 0 or itemID ~= math.floor(itemID) then
			return nil, "invalid"
		end
		local safeLink = (readable(itemLink) and type(itemLink) == "string" and itemLink ~= "") and itemLink or nil
		local useRaw = (readable(opts) and type(opts) == "table" and opts.rawSpot == true)
		local applyCut, explicitEcon, activeEcon, econTag, cutRate, cutMult, cutBps, priceRev =
			resolveDEContext(applyAHCut, econOverride, ahCutOverride)
		if priceRev ~= deBreakdownRev then
			deBreakdownMemo = {}
			deBreakdownCount = 0
			deBreakdownRev = priceRev
		end
		local hintSuffix = ""
		if readable(hintMeta) and type(hintMeta) == "table" then
			local hi = isFiniteNumber(hintMeta.ilvl) and math.floor(hintMeta.ilvl) or 0
			local hq = isFiniteNumber(hintMeta.quality) and math.floor(hintMeta.quality) or 0
			local hc = isFiniteNumber(hintMeta.classID) and math.floor(hintMeta.classID) or 0
			local hs = isFiniteNumber(hintMeta.subclassID) and math.floor(hintMeta.subclassID) or -1
			local hl = (readable(hintMeta.equipLoc) and type(hintMeta.equipLoc) == "string") and hintMeta.equipLoc or ""
			if hi > 0 or hq > 0 or hc > 0 or hs >= 0 or hl ~= "" then
				hintSuffix = ":h" .. tostring(hi) .. ":" .. tostring(hq) .. ":" .. tostring(hc) .. ":" .. tostring(hs) .. ":" .. hl
			end
		end
		local modeSuffix = useRaw and ":raw" or ""
		local cacheKey = tostring(safeLink or itemID) .. ":" .. tostring(cutBps) .. ":" .. econTag .. ":" .. tostring(priceRev) .. hintSuffix .. modeSuffix
		local hit = deBreakdownMemo[cacheKey]
		if hit then
			local staleHint = false
			if hit.fromBrowseHint then
				local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
				if getInfo then
					local lName, _, lQuality, _, _, _, _, _, _, _, _, lClassID = getInfo(itemID)
					if readable(lName) and lName and readable(lClassID) and lClassID and readable(lQuality) and lQuality then
						staleHint = true
					end
				end
			end
			if not staleHint then
				if hit.err then return nil, hit.err end
				return hit.bd, nil
			end
		end

		local mats, err, meta, isEstimated, estimateReason = ns.GetItemDEProfile(itemID, safeLink, hintMeta)
		if err == "uncached" then
			return nil, "uncached"
		end
		if not mats then
			setBreakdownMemo(cacheKey, { err = err or "ineligible" })
			return nil, err or "ineligible"
		end

		local obs = ns.GetDEObservationStats(itemID, safeLink, hintMeta, meta)
		local learnedCasts = (obs and obs.casts) or 0
		local minCasts = ns.DE_LEARN_MIN_CASTS or 3
		local priorW = ns.DE_LEARN_PRIOR_WEIGHT or 10
		local learnedBlended = (learnedCasts >= minCasts)
		local shrinkW = learnedBlended and (learnedCasts / (learnedCasts + priorW)) or 0

		-- Build combined outcome rows (baseline rows + any novel observed mats when blended)
		local evalRows = {}
		local seenMat = {}
		for _, row in ipairs(mats) do
			local matID = row.matID
			seenMat[matID] = true
			local baseAmt = row.amountOfMats
			local baseRate = row.matRate
			local effAmt = baseAmt
			local effRate = baseRate
			local obsAmt = nil
			local obsRate = nil
			if learnedBlended then
				local om = obs and obs.mats and obs.mats[matID]
				obsAmt = om and om.avgQty or 0
				obsRate = om and om.dropRate or 0
				effAmt = (1 - shrinkW) * baseAmt + shrinkW * obsAmt
				effRate = (1 - shrinkW) * baseRate + shrinkW * obsRate
			end
			evalRows[#evalRows + 1] = {
				matID = matID,
				matRate = effRate,
				minAmount = row.minAmount,
				maxAmount = row.maxAmount,
				amountOfMats = effAmt,
				baselineAmountOfMats = baseAmt,
			}
		end

		if learnedBlended and obs and obs.mats then
			local extraIDs = {}
			for matID in pairs(obs.mats) do
				if not seenMat[matID] then
					extraIDs[#extraIDs + 1] = matID
				end
			end
			table.sort(extraIDs)
			for _, matID in ipairs(extraIDs) do
				local om = obs.mats[matID]
				local rawMin = om.baseMinQty or om.minQty or 1
				local rawMax = om.baseMaxQty or om.maxQty or 1
				local cleanMin = math.max(1, math.floor(rawMin + 0.5))
				local cleanMax = math.max(cleanMin, math.floor(rawMax + 0.5))
				evalRows[#evalRows + 1] = {
					matID = matID,
					matRate = shrinkW * (om.dropRate or 0),
					minAmount = cleanMin,
					maxAmount = cleanMax,
					amountOfMats = shrinkW * (om.avgQty or 0),
					baselineAmountOfMats = 0,
				}
			end
			table.sort(evalRows, function(a, b)
				if a.matRate ~= b.matRate then return a.matRate > b.matRate end
				return a.matID < b.matID
			end)
		end

		local gross = 0
		local asGross = 0
		local baselineGross = 0
		local minRollGross = nil
		local maxRollGross = nil
		local pricedCount = 0
		local missingPriceCount = 0
		local pricedOutcomes = {}
		local hasSalvagerBonus = false
		local asMult = 1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20)

		for _, row in ipairs(evalRows) do
			local matID = row.matID
			local asEligible = ns.IsDEOutcomeSalvagerEligible(row)
			if asEligible then
				hasSalvagerBonus = true
			end
			local asAmt = ns.GetDEOutcomeSalvagerAmount(row, asMult)
			local price, srcLabel, rawPrice
			if useRaw then
				price, srcLabel = resolveDEMatPrice(matID, explicitEcon)
				rawPrice = price
			else
				price, srcLabel, rawPrice = resolveNormalizedDEMatPrice(matID, explicitEcon, econTag, priceRev)
			end
			local hasPrice = (price ~= nil)
			local matName, matQuality, matColor, matKind = ns.GetDEMaterialMeta(matID)
			local evGross, evNet, evNetRounded, minVal, maxVal
			local evAsGross, evAsNet, evAsGrossRounded, evAsNetRounded
			if hasPrice then
				pricedCount = pricedCount + 1
				evGross = row.amountOfMats * price
				evNet = applyCut and (evGross * cutMult) or evGross
				evNetRounded = math.floor(evNet + 0.5)
				evAsGross = asAmt * price
				evAsNet = applyCut and (evAsGross * cutMult) or evAsGross
				evAsGrossRounded = math.floor(evAsGross + 0.5)
				evAsNetRounded = math.floor(evAsNet + 0.5)
				minVal = row.minAmount * price
				maxVal = row.maxAmount * price
				gross = gross + evGross
				asGross = asGross + evAsGross
				baselineGross = baselineGross + (row.baselineAmountOfMats * price)
				if minRollGross == nil or minVal < minRollGross then minRollGross = minVal end
				if maxRollGross == nil or maxVal > maxRollGross then maxRollGross = maxVal end
			else
				missingPriceCount = missingPriceCount + 1
				price = nil
				srcLabel = "Unpriced"
			end

			pricedOutcomes[#pricedOutcomes + 1] = {
				matID = matID,
				name = matName,
				quality = matQuality,
				colorHex = matColor,
				kind = matKind,
				matRate = row.matRate,
				minAmount = row.minAmount,
				maxAmount = row.maxAmount,
				asEligible = asEligible,
				amountOfMats = row.amountOfMats,
				asAmountOfMats = asAmt,
				baselineAmountOfMats = row.baselineAmountOfMats,
				unitPrice = price,
				rawUnitPrice = rawPrice,
				priceSource = srcLabel or "Market",
				evGross = evGross,
				evNet = evNet,
				evNetRounded = evNetRounded,
				evAsGross = evAsGross,
				evAsNet = evAsNet,
				evAsGrossRounded = evAsGrossRounded,
				evAsNetRounded = evAsNetRounded,
				sharePct = 0,
			}
		end

		local grossCopper, netCopper, asGrossCopper, asNetCopper
		local baselineGrossCopper, baselineNetCopper
		local minGrossCopper, maxGrossCopper, minNetCopper, maxNetCopper
		local asMaxGrossCopper, asMaxNetCopper
		if pricedCount > 0 then
			if missingPriceCount > 0 then
				minRollGross = 0
			end
			grossCopper = math.floor(gross + 0.5)
			netCopper = applyCut and math.floor(grossCopper * cutMult + 0.5) or grossCopper
			baselineGrossCopper = learnedBlended and math.floor(baselineGross + 0.5) or grossCopper
			baselineNetCopper = learnedBlended
				and (applyCut and math.floor(baselineGrossCopper * cutMult + 0.5) or baselineGrossCopper)
				or netCopper
			asGrossCopper = math.floor(asGross + 0.5)
			asNetCopper = applyCut and math.floor(asGrossCopper * cutMult + 0.5) or asGrossCopper
			minGrossCopper = math.floor((minRollGross or 0) + 0.5)
			maxGrossCopper = math.floor((maxRollGross or 0) + 0.5)
			minNetCopper = applyCut and math.floor(minGrossCopper * cutMult + 0.5) or minGrossCopper
			maxNetCopper = applyCut and math.floor(maxGrossCopper * cutMult + 0.5) or maxGrossCopper
			asMaxGrossCopper = maxGrossCopper
			asMaxNetCopper = maxNetCopper
			for _, o in ipairs(pricedOutcomes) do
				if o.evGross then
					o.sharePct = (gross > 0) and ((o.evGross / gross) * 100) or 0
				end
			end
		end

		local primary = pricedOutcomes[1]
		local primarySummary = primary
			and (ns.FormatDEChancePct(primary.matRate) .. "% " .. primary.name)
			or ""

		local bd = {
			itemID = itemID,
			name = meta and meta.name or nil,
			quality = meta and meta.quality or nil,
			qualityName = meta and meta.qualityName or nil,
			ilvl = meta and meta.ilvl or nil,
			classID = meta and meta.classID or nil,
			className = meta and meta.className or nil,
			econKey = (activeEcon ~= "") and activeEcon or nil,
			applyAHCut = applyCut,
			ahCutRate = applyCut and cutRate or 0,
			ahNetMult = cutMult,
			grossCopper = grossCopper,
			netCopper = netCopper,
			baselineGrossCopper = baselineGrossCopper,
			baselineNetCopper = baselineNetCopper,
			asGrossCopper = asGrossCopper,
			asNetCopper = asNetCopper,
			hasSalvagerBonus = hasSalvagerBonus,
			minGrossCopper = minGrossCopper,
			maxGrossCopper = maxGrossCopper,
			minNetCopper = minNetCopper,
			maxNetCopper = maxNetCopper,
			asMaxGrossCopper = asMaxGrossCopper,
			asMaxNetCopper = asMaxNetCopper,
			pricedCount = pricedCount,
			missingPriceCount = missingPriceCount,
			learnedCasts = learnedCasts,
			learnedBlended = learnedBlended,
			isEstimated = isEstimated == true,
			estimateReason = estimateReason,
			primarySummary = primarySummary,
			isNormalized = (not useRaw),
			outcomes = pricedOutcomes,
		}
		setBreakdownMemo(cacheKey, {
			bd = bd,
			fromBrowseHint = (meta and meta.metaSource == "browse_hint") == true,
		})
		return bd, nil
	end
	ns._defaultGetItemDEBreakdown = ns.GetItemDEBreakdown

	function ns.GetItemDEBreakdownNormalized(itemID, itemLink, applyAHCut, hintMeta, econOverride, ahCutOverride)
		return ns.GetItemDEBreakdown(itemID, itemLink, applyAHCut, hintMeta, econOverride, ahCutOverride, nil)
	end

	-- Backward-compatible scalar EV helper: returns netCopper (or nil), grossCopper (or nil), errOrNil.
	function ns.GetItemDEValue(itemID, itemLink, applyAHCut, hintMeta, econOverride, ahCutOverride)
		local bd, err = ns.GetItemDEBreakdown(itemID, itemLink, applyAHCut, hintMeta, econOverride, ahCutOverride)
		if not bd then
			return nil, nil, err
		end
		if bd.netCopper == nil then
			return nil, nil, "missing_price"
		end
		return bd.netCopper, bd.grossCopper, nil
	end
end
