-- Comprehensive Verification Suite: Legacy Single-Word Char Merge, Bank/Mail Backfill, Audit Auto-Repair,
-- Anti-Silent-Fold Decline Persistence & Merge Old Ledgers Modal (Pure Lua 5.1, SETGLOBALS = 0)
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local addonDir = hostEnv.addonDir

if not ns.DashboardBrief then
	local chunk, err = loadfile(addonDir .. "UI_DashboardBrief.lua")
	assert(chunk, "load UI_DashboardBrief.lua failed: " .. tostring(err))
	chunk("MerchantMaster", ns)
end

local app = ns.app
local Theme = ns.Theme
local Store = ns.Analytics and ns.Analytics.Store
local Inventory = ns.Analytics and ns.Analytics.Inventory
local Model = ns.Analytics and ns.Analytics.Model
local UI = ns.Analytics and ns.Analytics.UI
local Brief = ns.DashboardBrief

local assertions = 0
local cases = 0
local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local origGlobals = {
	UnitName = _G.UnitName,
	GetRealmName = _G.GetRealmName,
	UnitFactionGroup = _G.UnitFactionGroup,
	UnitGUID = _G.UnitGUID,
	GetMoney = _G.GetMoney,
	RegionalUniqueNamesEnabled = _G.RegionalUniqueNamesEnabled,
	InCombatLockdown = _G.InCombatLockdown,
	issecretvalue = _G.issecretvalue,
	issecrettable = _G.issecrettable,
	print = _G.print,
}

local function restoreGlobals()
	_G.UnitName = origGlobals.UnitName
	_G.GetRealmName = origGlobals.GetRealmName
	_G.UnitFactionGroup = origGlobals.UnitFactionGroup
	_G.UnitGUID = origGlobals.UnitGUID
	_G.GetMoney = origGlobals.GetMoney
	_G.RegionalUniqueNamesEnabled = origGlobals.RegionalUniqueNamesEnabled
	_G.InCombatLockdown = origGlobals.InCombatLockdown
	_G.issecretvalue = origGlobals.issecretvalue
	_G.issecrettable = origGlobals.issecrettable
	_G.print = origGlobals.print
end

local function resetWorld(opts)
	opts = opts or {}
	restoreGlobals()
	if UI._legacyMergeModal and UI._legacyMergeModal:IsShown() then
		UI._legacyMergeModal:Hide()
	end
	if UI.portfolioAuditModal and UI.portfolioAuditModal:IsShown() then
		UI.portfolioAuditModal:Hide()
	end
	if Theme and Theme.CloseDropDown then Theme.CloseDropDown() end
	_G.InCombatLockdown = function() return false end
	_G.RegionalUniqueNamesEnabled = opts.regionalUnique
	_G.GetRealmName = function() return opts.realm or "Forever" end
	_G.UnitFactionGroup = function() return opts.faction or "Horde" end
	_G.UnitName = function() return opts.playerName or "StandalonePlayer" end
	_G.UnitGUID = function() return opts.guid or "Player-16001-DEFAULT" end
	_G.GetMoney = function() return opts.money or 10000 end

	local charKey = opts.charKey or "Normal-Horde-Forever-StandalonePlayer"
	local econ = opts.econ or "Normal-Horde"
	_G.MerchantMasterDB = {
		chars = {
			[charKey] = {
				name = opts.playerName or "StandalonePlayer",
				firstName = opts.firstName or (opts.playerName or "StandalonePlayer"):match("^([^%s]+)"),
				realm = opts.realm or "Forever",
				faction = opts.faction or "Horde",
				economy = econ,
				guid = opts.guid or "Player-16001-DEFAULT",
				bags = {},
				boundBags = {},
				bank = {},
				boundBank = {},
				mail = {},
				knownSpells = {},
				knownOutputs = {},
				knownNames = {},
				scannedProfs = {},
				cooldowns = {},
				cooldownGroups = {},
				writCooldowns = {},
			},
		},
		itemIDs = {
			["Peacebloom"] = 2447,
			["Silverleaf"] = 765,
			["Wildvine"] = 8153,
			["Fire Oil"] = 6371,
		},
		costs = {},
		ahPrices = {},
		ahLots = {},
		uiSkin = opts.uiSkin or "goblin",
		uiThemeMode = opts.uiThemeMode or "dark",
	}
	_G.MerchantMasterLedgerDB = {}
	app.charKey = charKey
	app.char = _G.MerchantMasterDB.chars[charKey]
	app.mailboxItems = nil
	app._cachedOwnedCounts = nil
	app._cachedOwnedCountsByID = nil
	Store.Init()
	MerchantMasterLedgerDB.inventory = MerchantMasterLedgerDB.inventory or {}
	MerchantMasterLedgerDB.inTransitMail = MerchantMasterLedgerDB.inTransitMail or {}
	Inventory._canonCache = nil
	Inventory.version = (Inventory.version or 1) + 1
	Model.Invalidate()
	if Brief and Brief.Invalidate then Brief.Invalidate() end
end

local function fireEvent(ev, ...)
	hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, ev, ...)
end

local function click(btn, mouseBtn)
	check(btn ~= nil, "button exists for click")
	local fn = btn.GetScript and btn:GetScript("OnClick")
	check(type(fn) == "function", "button has OnClick handler")
	fn(btn, mouseBtn or "LeftButton")
end

local function findOpenDropDownMenu(ownerBtn)
	for _, fr in ipairs(createdFrames) do
		if fr.owner == ownerBtn and fr.rows and fr:IsShown() then
			return fr
		end
	end
	return nil
end

local function testCase(name, fn)
	local ok, err = xpcall(fn, debug.traceback)
	restoreGlobals()
	if not ok then
		error("CASE FAILED [" .. name .. "]: " .. tostring(err), 2)
	end
	cases = cases + 1
	print("PASS " .. name)
end

-- Bytecode OP_SETGLOBAL scanner for Lua 5.1 (64-bit size_t header: 12 bytes, OP_SETGLOBAL == 7)
local function countSetGlobals(path)
	local chunk, loadErr = loadfile(path)
	check(chunk ~= nil, "loadfile(" .. path .. ") succeeded: " .. tostring(loadErr))
	local bc = string.dump(chunk)
	local pos = 1
	local function u8()
		local v = bc:byte(pos)
		pos = pos + 1
		return v
	end
	local function u32()
		local b1, b2, b3, b4 = bc:byte(pos, pos + 3)
		pos = pos + 4
		return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
	end
	local sizeT = bc:byte(9)
	local intSize = bc:byte(8)
	local instrSize = bc:byte(10)
	local numSize = bc:byte(11)
	check(bc:sub(1, 4) == "\27Lua" and sizeT == 8 and intSize == 4 and instrSize == 4 and numSize == 8,
		"Lua 5.1 64-bit bytecode header valid for " .. path)
	pos = 13
	local function skipString()
		local lo = u32()
		local hi = u32()
		local len = lo + hi * 4294967296
		if len > 0 then pos = pos + len end
	end
	local setGlobals = 0
	local function scanProto()
		skipString() -- source
		pos = pos + 8 -- linedefined, lastlinedefined
		pos = pos + 4 -- nups, numparams, is_vararg, maxstacksize
		local codeCount = u32()
		for _ = 1, codeCount do
			local inst = u32()
			local op = inst % 64
			if op == 7 then -- OP_SETGLOBAL in Lua 5.1
				setGlobals = setGlobals + 1
			end
		end
		local constCount = u32()
		for _ = 1, constCount do
			local t = u8()
			if t == 1 then
				pos = pos + 1
			elseif t == 3 then
				pos = pos + numSize
			elseif t == 4 then
				skipString()
			end
		end
		local protoCount = u32()
		for _ = 1, protoCount do
			scanProto()
		end
		local lineCount = u32()
		pos = pos + lineCount * 4
		local locCount = u32()
		for _ = 1, locCount do
			skipString()
			pos = pos + 8
		end
		local upCount = u32()
		for _ = 1, upCount do
			skipString()
		end
	end
	scanProto()
	return setGlobals
end

---------------------------------------------------------------------------------------------------
-- 1. purgeStaleSingleWordSelfChars Ambiguity Safety & Decline Guard (MerchantMaster.lua)
---------------------------------------------------------------------------------------------------
testCase("1a. PLAYER_LOGIN purgeStaleSingleWordSelfChars never steals or deletes ambiguous 2+ chars", function()
	local oldThe = "Normal-Horde-Forever-The"
	local newEndboss = "Normal-Horde-Forever-The Endboss"
	local newBanker = "Normal-Horde-Forever-The Banker"
	resetWorld({
		charKey = newEndboss,
		playerName = "The Endboss",
		firstName = "The",
		guid = "Player-16001-END",
		regionalUnique = function() return true end,
	})
	MerchantMasterDB.chars[oldThe] = {
		name = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
		bank = { ["Wildvine"] = 12 }, mail = { ["Peacebloom"] = 8 },
		knownSpells = { [3338] = true },
	}
	MerchantMasterDB.chars[newBanker] = {
		name = "The Banker", firstName = "The", realm = "Forever", faction = "Horde",
		economy = "Normal-Horde", guid = "Player-16001-BNK",
		bags = {}, bank = {}, mail = {},
	}
	MerchantMasterLedgerDB.wealth[oldThe] = { econ = "Normal-Horde", at = hostEnv.getFixtureNow(), cats = { bank = { { id = 8153, qty = 12, unit = 100, total = 1200 } } } }
	MerchantMasterLedgerDB.snaps[oldThe] = { [Store.DayKey()] = { gold = 500, items = 1200, listed = 0, econ = "Normal-Horde" } }

	fireEvent("PLAYER_LOGIN")

	check(MerchantMasterDB.chars[oldThe] ~= nil, "ambiguous 'The' survives PLAYER_LOGIN in MerchantMasterDB.chars")
	check(MerchantMasterDB.chars[oldThe].bank["Wildvine"] == 12, "ambiguous 'The' keeps its bank data intact")
	check(MerchantMasterDB.chars[oldThe].mail["Peacebloom"] == 8, "ambiguous 'The' keeps its mail data intact")
	check(MerchantMasterDB.chars[newEndboss].bank["Wildvine"] == nil, "logging in 'The Endboss' did NOT steal bank from 'The'")
	check(MerchantMasterDB.chars[newEndboss].mail["Peacebloom"] == nil, "logging in 'The Endboss' did NOT steal mail from 'The'")
	check(MerchantMasterDB.chars[newEndboss].knownSpells[3338] == nil, "logging in 'The Endboss' did NOT steal knownSpells from 'The'")
	check(MerchantMasterLedgerDB.wealth[oldThe] ~= nil, "ambiguous 'The' stays in MerchantMasterLedgerDB")
end)

testCase("1b. PLAYER_LOGIN purgeStaleSingleWordSelfChars skips declined keys & ledger-present keys, purges non-ambiguous non-declined host-only key", function()
	local oldSolo = "Normal-Horde-Forever-Declined"
	local newSolo = "Normal-Horde-Forever-Declined Knight"
	resetWorld({
		charKey = newSolo,
		playerName = "Declined Knight",
		firstName = "Declined",
		guid = "Player-16001-DEC",
		regionalUnique = function() return true end,
	})
	-- Only 1 two-word char, NO ledger data on oldSolo, but SetCharMergeDeclined(oldSolo, true)!
	MerchantMasterDB.chars[oldSolo] = {
		name = "Declined", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
		bank = { ["Silverleaf"] = 5 }, mail = { ["Peacebloom"] = 3 },
	}
	Store.SetCharMergeDeclined(oldSolo, true)

	fireEvent("PLAYER_LOGIN")

	check(MerchantMasterDB.chars[oldSolo] ~= nil, "declined single-word key is NOT purged on PLAYER_LOGIN")
	check(MerchantMasterDB.chars[oldSolo].bank["Silverleaf"] == 5, "declined key retains bank")
	check(MerchantMasterDB.chars[newSolo].bank["Silverleaf"] == nil, "target did not steal bank from declined key")

	-- Non-declined, non-ambiguous, host-only stale self record with no ledger data IS purged cleanly
	local staleHostOnly = "Normal-Horde-Forever-Declined"
	Store.SetCharMergeDeclined(staleHostOnly, false)
	fireEvent("PLAYER_LOGIN")
	check(MerchantMasterDB.chars[staleHostOnly] == nil, "non-declined non-ambiguous host-only stale key purged")
	check(MerchantMasterDB.chars[newSolo].bank["Silverleaf"] == 5, "non-declined host-only bank carried to self")
end)

---------------------------------------------------------------------------------------------------
-- 2. Store.ListPendingCharMerges & Store.ListLegacyMergeCandidates
---------------------------------------------------------------------------------------------------
testCase("2. ListPendingCharMerges / ListLegacyMergeCandidates discovery, realm mismatch, hyphenated surnames, packed days, orphans & exclusions", function()
	local activeChar = "Normal-Horde-Forever-Alex Stone"
	resetWorld({
		charKey = activeChar,
		playerName = "Alex Stone",
		firstName = "Alex",
		guid = "Player-16001-ALX",
	})
	check(Store.ListLegacyMergeCandidates == Store.ListPendingCharMerges,
		"Store.ListLegacyMergeCandidates aliases Store.ListPendingCharMerges")

	-- (a) Realm-prefix mismatch: Normal-Horde--Alex vs Normal-Horde-Forever-Alex Stone
	local oldAlexEmptyRealm = "Normal-Horde--Alex"
	MerchantMasterDB.chars[oldAlexEmptyRealm] = { name = "Alex", realm = "", faction = "Horde", economy = "Normal-Horde" }
	MerchantMasterLedgerDB.wealth[oldAlexEmptyRealm] = { econ = "Normal-Horde", at = hostEnv.getFixtureNow(), cats = {} }

	-- (b) Hyphenated surname: Normal-Horde-Forever-Mira Stone-Hammer matched with Normal-Horde--Mira
	local oldMira = "Normal-Horde--Mira"
	local newMiraHyphen = "Normal-Horde-Forever-Mira Stone-Hammer"
	MerchantMasterDB.chars[oldMira] = { name = "Mira", realm = "", faction = "Horde", economy = "Normal-Horde" }
	MerchantMasterDB.chars[newMiraHyphen] = { name = "Mira Stone-Hammer", firstName = "Mira", realm = "Forever", faction = "Horde", economy = "Normal-Horde" }

	-- (c) Packed-only DB.days discovery: Normal-Horde-Forever-Packer only inside packed DB.days[day].s
	local oldPacker = "Normal-Horde-Forever-Packer"
	local newPacker = "Normal-Horde--Packer Runner"
	local dOld = Store.DayKey(hostEnv.getFixtureNow() - 86400 * 3)
	MerchantMasterDB.chars[newPacker] = { name = "Packer Runner", firstName = "Packer", realm = "", faction = "Horde", economy = "Normal-Horde" }
	MerchantMasterLedgerDB.days[dOld] = {
		s = Store.PackRows({
			{ time = hostEnv.getFixtureNow() - 86400 * 3, char = oldPacker, econ = "Normal-Horde", type = "AH_SELL", itemID = 2447, qty = 2, unit = 100, total = 190, extra = { eid = "pk1", gross = 200, fee = 10 } },
		}),
	}

	-- (d) Ambiguous 2+ matches: "The" -> The Banker, The Endboss
	local oldThe = "Normal-Horde-Forever-The"
	local theBanker = "Normal-Horde-Forever-The Banker"
	local theEndboss = "Normal-Horde-Forever-The Endboss"
	MerchantMasterDB.chars[oldThe] = { name = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde" }
	MerchantMasterDB.chars[theBanker] = { name = "The Banker", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", guid = "Player-16001-TB" }
	MerchantMasterDB.chars[theEndboss] = { name = "The Endboss", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", guid = "Player-16001-TE" }

	-- (e) Orphaned 0-match Forever key: "Oldmule"
	local oldMule = "Normal-Horde-Forever-Oldmule"
	MerchantMasterLedgerDB.snaps[oldMule] = { [Store.DayKey()] = { gold = 2500, items = 0, listed = 0, econ = "Normal-Horde" } }

	-- (f) Placeholder Normal-Horde-Forever-Player & cross-econ char (should NOT be in Normal-Horde allCharOptions)
	MerchantMasterDB.chars["Normal-Horde-Forever-Player"] = { name = "Player", economy = "Normal-Horde" }
	MerchantMasterDB.chars["PvP-Alliance-Forever-Varian Wrynn"] = { name = "Varian Wrynn", economy = "PvP-Alliance" }

	local pending = Store.ListPendingCharMerges(MerchantMasterDB.chars)
	local byOld = {}
	for _, e in ipairs(pending) do byOld[e.oldKey] = e end

	check(byOld["Normal-Horde-Forever-Player"] == nil, "Normal-Horde-Forever-Player excluded from ListPendingCharMerges")
	check(byOld[oldAlexEmptyRealm] ~= nil and #byOld[oldAlexEmptyRealm].candidates == 1 and byOld[oldAlexEmptyRealm].suggestedKey == activeChar,
		"realm-prefix mismatch Normal-Horde--Alex matches Normal-Horde-Forever-Alex Stone")
	check(byOld[oldMira] ~= nil and #byOld[oldMira].candidates == 1 and byOld[oldMira].suggestedKey == newMiraHyphen,
		"hyphenated surname Alex/Mira Stone-Hammer matches cleanly")
	check(byOld[oldPacker] ~= nil and byOld[oldPacker].rowCount == 1 and byOld[oldPacker].suggestedKey == newPacker,
		"packed-only DB.days key discovered across realm-prefix mismatch")
	check(byOld[oldThe] ~= nil and byOld[oldThe].isAmbiguous == true and byOld[oldThe].isOrphan == false and #byOld[oldThe].candidates == 2,
		"ambiguous 'The' surfaced with 2 candidates")
	check(byOld[oldThe].candidateNames[1] == "The Banker" and byOld[oldThe].candidateNames[2] == "The Endboss",
		"ambiguous 'The' candidateNames sorted as The Banker, The Endboss")

	local orphan = byOld[oldMule]
	check(orphan ~= nil and orphan.isOrphan == true and orphan.isAmbiguous == false and #orphan.candidates == 0,
		"0-match Forever key 'Oldmule' surfaced as isOrphan=true")
	local optKeys = {}
	for _, opt in ipairs(orphan.allCharOptions or {}) do optKeys[opt.key] = true end
	check(optKeys[activeChar] and optKeys[newMiraHyphen] and optKeys[theBanker] and optKeys[theEndboss],
		"orphan allCharOptions includes all same-econ two-word chars")
	check(not optKeys["PvP-Alliance-Forever-Varian Wrynn"],
		"orphan allCharOptions excludes cross-economy two-word chars")

	-- Dismissed excluded by default, included with { includeDismissed = true }
	Store.SetCharMergeDeclined(oldMule, true)
	local afterDecline = Store.ListPendingCharMerges(MerchantMasterDB.chars)
	local foundDefault = false
	for _, e in ipairs(afterDecline) do if e.oldKey == oldMule then foundDefault = true end end
	check(not foundDefault, "declined key excluded from ListPendingCharMerges by default")
	local withDismissed = Store.ListPendingCharMerges(MerchantMasterDB.chars, { includeDismissed = true })
	local foundDismissed = false
	for _, e in ipairs(withDismissed) do if e.oldKey == oldMule then foundDismissed = true end end
	check(foundDismissed, "declined key included when includeDismissed=true")

	-- Active single-word live char excluded
	resetWorld({
		charKey = "Normal-Horde-Whitemane-Solo",
		playerName = "Solo",
		firstName = "Solo",
		realm = "Whitemane",
		guid = "Player-16001-SOLO",
		regionalUnique = function() return false end,
	})
	MerchantMasterDB.chars["Normal-Horde-Whitemane-Other"] = { name = "Other", realm = "Whitemane", economy = "Normal-Horde" }
	MerchantMasterLedgerDB.snaps["Normal-Horde-Whitemane-Other"] = { [Store.DayKey()] = { gold = 100, items = 0, listed = 0, econ = "Normal-Horde" } }
	local nonForever = Store.ListPendingCharMerges(MerchantMasterDB.chars)
	check(#nonForever == 0, "non-Forever realm (RegionalUniqueNamesEnabled=false, 0 two-word chars) does NOT surface 0-match orphans or active single-word char")

	-- When RegionalUniqueNamesEnabled() == true, 0-match non-active orphan IS surfaced even before any two-word alt exists
	_G.RegionalUniqueNamesEnabled = function() return true end
	local withUnique = Store.ListPendingCharMerges(MerchantMasterDB.chars)
	check(#withUnique == 1 and withUnique[1].oldKey == "Normal-Horde-Whitemane-Other" and withUnique[1].isOrphan == true,
		"RegionalUniqueNamesEnabled=true surfaces non-active 0-match orphan while excluding active single-word char")
end)

---------------------------------------------------------------------------------------------------
-- 3. Lossless Store.MergeCharKey (Existing, Custom allowNewTarget, Bank/Mail Backfill, All Tables)
---------------------------------------------------------------------------------------------------
testCase("3a. Store.MergeCharKey allowNewTarget normalization, realm derivation, hostChars seeding & rejections", function()
	local activeKey = "Normal-Horde-Forever-Active Hero"
	resetWorld({
		charKey = activeKey,
		playerName = "Active Hero",
		firstName = "Active",
		realm = "Forever",
		guid = "Player-16001-ACT",
	})
	local oldOrphan = "Normal-Horde--Oldmule"
	MerchantMasterDB.chars[oldOrphan] = { name = "Oldmule", realm = "", faction = "Horde", economy = "Normal-Horde" }
	MerchantMasterLedgerDB.snaps[oldOrphan] = { [Store.DayKey()] = { gold = 5000, items = 0, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterDB.chars["PvP-Alliance-Forever-Enemy Hero"] = { name = "Enemy Hero", economy = "PvP-Alliance" }
	MerchantMasterDB.chars["Normal-Horde-Forever-Guid One"] = { name = "Guid One", economy = "Normal-Horde", guid = "GUID-1" }
	MerchantMasterDB.chars["Normal-Horde-Forever-Guid Two"] = { name = "Guid Two", economy = "Normal-Horde", guid = "GUID-2" }

	-- Rejections
	local ok, err
	ok, err = Store.MergeCharKey(oldOrphan, "Solo", MerchantMasterDB.chars, { allowNewTarget = true })
	check(ok == false and tostring(err):find("two%-word") ~= nil, "rejects single-word custom target: " .. tostring(err))
	ok, err = Store.MergeCharKey(oldOrphan, "Bad, Name", MerchantMasterDB.chars, { allowNewTarget = true })
	check(ok == false, "rejects comma in custom target")
	ok, err = Store.MergeCharKey(oldOrphan, "Bad|Name", MerchantMasterDB.chars, { allowNewTarget = true })
	check(ok == false, "rejects pipe in custom target")
	ok, err = Store.MergeCharKey(oldOrphan, "Bad:Name", MerchantMasterDB.chars, { allowNewTarget = true })
	check(ok == false, "rejects colon in custom target")
	ok, err = Store.MergeCharKey(oldOrphan, "Fallback Player", MerchantMasterDB.chars, { allowNewTarget = true })
	check(ok == false, "rejects reserved name Fallback Player")
	ok, err = Store.MergeCharKey(oldOrphan, string.rep("A", 30) .. " " .. string.rep("B", 20), MerchantMasterDB.chars, { allowNewTarget = true })
	check(ok == false, "rejects >48 char custom target")
	_G.issecretvalue = function(v) return v == "SECRET_VAL" end
	ok, err = Store.MergeCharKey(oldOrphan, "SECRET_VAL", MerchantMasterDB.chars, { allowNewTarget = true })
	check(ok == false, "rejects secret target value")
	_G.issecretvalue = origGlobals.issecretvalue

	ok, err = Store.MergeCharKey("Normal-Horde-Forever-Guid One", "Normal-Horde-Forever-Guid Two", MerchantMasterDB.chars)
	check(ok == false and tostring(err):find("GUID") ~= nil, "rejects GUID conflict")
	ok, err = Store.MergeCharKey(oldOrphan, "PvP-Alliance-Forever-Enemy Hero", MerchantMasterDB.chars)
	check(ok == false and tostring(err):find("econom") ~= nil, "rejects cross-economy merge")
	ok, err = Store.MergeCharKey(activeKey, "Normal-Horde-Forever-Guid Two", MerchantMasterDB.chars)
	check(ok == false and tostring(err):find("active") ~= nil, "rejects active character as source")

	-- Custom new target: lowercase normalized + realm derived from activeKey ("Forever", never empty!)
	local info
	ok, info = Store.MergeCharKey(oldOrphan, "  oldmule   stone-Forever ", MerchantMasterDB.chars, { allowNewTarget = true })
	check(ok == true and info.createdNew == true, "allowNewTarget creates normalized custom target")
	check(info.newKey == "Normal-Horde-Forever-Oldmule Stone", "canonical key derives non-empty realm and title-cases words: " .. tostring(info.newKey))
	local seeded = MerchantMasterDB.chars[info.newKey]
	check(type(seeded) == "table" and seeded.name == "Oldmule Stone" and seeded.firstName == "Oldmule" and seeded.realm == "Forever" and seeded.economy == "Normal-Horde",
		"MerchantMasterDB.chars[newKey] seeded with canonical metadata")
	check(MerchantMasterDB.chars[oldOrphan] == nil and MerchantMasterLedgerDB.snaps[info.newKey] ~= nil,
		"old orphan deleted and snaps migrated to newKey")
end)

testCase("3b. Bank & Mail Backfill Blocker Fix + All Migrated Tables (transferPairs, codExpectations, armory, professor, mailPresets, lots/replayBase, snaps, archivedLoot, packed/archivedDays)", function()
	local oldKey = "Normal-Horde-Forever-Oldmule"
	local newKey = "Normal-Horde-Forever-Oldmule Stone"
	resetWorld({
		charKey = newKey,
		playerName = "Oldmule Stone",
		firstName = "Oldmule",
		guid = "Player-16001-OM",
		money = 12000,
	})
	local now = hostEnv.getFixtureNow()
	local today = Store.DayKey(now)
	local pastDay = Store.DayKey(now - 86400 * 5)
	local archDay = Store.DayKey(now - 86400 * 120)

	-- Logged-in target has ONLY bags scanned (bankAt=nil, mailAt=nil); oldKey has bank, boundBank, mail, mailGold!
	MerchantMasterLedgerDB.inventory = {
		[newKey] = {
			econ = "Normal-Horde", faction = "Horde", updatedAt = now,
			bags = { [2447] = 5 }, boundBags = {},
			bank = {}, boundBank = {}, bankAt = nil,
			mail = {}, mailAt = nil, mailGold = 0,
			gear = {},
		},
		[oldKey] = {
			econ = "Normal-Horde", faction = "Horde", updatedAt = now - 600,
			bags = { [2447] = 99 }, -- stale bags must NOT overwrite target's live bags
			bank = { [8153] = 14 }, boundBank = { [8153] = 4 }, bankAt = now - 700,
			mail = { [765] = 20 }, mailAt = now - 650, mailGold = 45000,
		},
	}
	MerchantMasterDB.chars[oldKey] = {
		name = "Oldmule", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
		bank = { ["Wildvine"] = 14 }, boundBank = { ["Wildvine"] = 4 },
		mail = { ["Silverleaf"] = 20 },
	}
	-- Target already scanned bank/mail negative guard check on a second pair
	local scannedOld = "Normal-Horde-Forever-Scanned"
	local scannedNew = "Normal-Horde-Forever-Scanned Two"
	MerchantMasterLedgerDB.inventory[scannedNew] = {
		econ = "Normal-Horde", bags = {}, bank = { [6371] = 2 }, bankAt = now - 10, mail = { [2447] = 1 }, mailAt = now - 10, mailGold = 100,
	}
	MerchantMasterLedgerDB.inventory[scannedOld] = {
		econ = "Normal-Horde", bags = {}, bank = { [8153] = 50 }, bankAt = now - 500, mail = { [765] = 50 }, mailAt = now - 500, mailGold = 99999,
	}

	-- transferPairs, codExpectations, armoryWishlist, armorySchool, professor, mailPresets
	MerchantMasterLedgerDB.stats.transferPairs = {
		{ pairKey = "p1", fromChar = oldKey, toChar = "Normal-Horde-Forever-Other Alt", amount = 5000, at = now - 100 },
		{ pairKey = "p2", fromChar = "Normal-Horde-Forever-Other Alt", toChar = oldKey, amount = 3000, at = now - 50 },
	}
	MerchantMasterLedgerDB.stats.codExpectations = {
		{ sellerChar = oldKey, recipient = "Buyer One", itemID = 2447, qty = 2, cod = 500, at = now - 100 },
		{ sellerChar = "Normal-Horde-Forever-Other Alt", recipient = "Oldmule", itemID = 765, qty = 3, cod = 900, at = now - 80 },
	}
	MerchantMasterDB.armoryWishlist = {
		[oldKey] = { [1234] = { priority = 1 }, [5678] = { priority = 2 } },
		[newKey] = { [1234] = { priority = 9 } },
	}
	MerchantMasterDB.armorySchool = { [oldKey] = "feral" }
	MerchantMasterDB.professor = {
		knownSpells = { ["Oldmule-Forever"] = { [101] = true, [102] = true }, ["Oldmule Stone-Forever"] = { [101] = false } },
		lockedRoutesByChar = { ["Oldmule-Forever"] = { [5] = true } },
	}
	MerchantMasterDB.mailPresets = {
		byEcon = {
			["Normal-Horde"] = {
				bank = "Oldmule",
				investmentStorage = "Oldmule",
				auction = "Other Alt",
				mainCrafter = "oldmule",
				professions = { Alchemy = "Oldmule", Tailoring = "Other Alt" },
			},
		},
	}

	-- DB.lots ghost-lot guard vs DB.replayBase.lots merge
	MerchantMasterLedgerDB.lots[oldKey] = { [9999] = { { qty = 10, unit = 100, postedAt = now - 4000, auctionID = 901 } } }
	MerchantMasterLedgerDB.lots[newKey] = {} -- empty live scan: must NOT resurrect ghost lot 9999
	MerchantMasterLedgerDB.replayBase = {
		basis = {}, deOriginPool = {}, ret = {}, pouches = {}, itemStats = {},
		lots = {
			[oldKey] = { [2447] = { { qty = 4, unit = 50, postedAt = now - 300, auctionID = 111 }, { qty = 2, unit = 50, postedAt = now - 200, auctionID = 222 } } },
			[newKey] = { [2447] = { { qty = 4, unit = 50, postedAt = now - 300, auctionID = 111 } } },
		},
	}

	-- Backfilled snaps + intradaySnaps + wealthBackfill
	MerchantMasterLedgerDB.snaps[newKey] = {
		[pastDay] = { gold = 1, items = 1, listed = 0, econ = "Normal-Horde", backfilled = true },
	}
	MerchantMasterLedgerDB.snaps[oldKey] = {
		[pastDay] = { gold = 7000, items = 2000, listed = 0, econ = "Normal-Horde" }, -- real snap!
	}
	MerchantMasterLedgerDB.intradaySnaps[today] = {
		points = {
			{ at = now - 3600, chars = {
				[newKey] = { gold = 1, items = 1, listed = 0, backfilled = true },
				[oldKey] = { gold = 7000, items = 2000, listed = 0 },
			} },
		},
	}
	MerchantMasterLedgerDB.wealthBackfill["Normal-Horde"] = { at = now - 100 }

	-- archivedLoot re-alias across Store.Init() without doubling + merge
	MerchantMasterLedgerDB.archivedLoot[oldKey] = { [8153] = 5 }
	MerchantMasterLedgerDB.archivedLoot[newKey] = { [8153] = 2 }
	-- Simulate SavedVariables reload desync where DB.loot[ARCHIVE_DAY] is a separate table copy
	MerchantMasterLedgerDB.loot[Store.ARCHIVE_DAY] = {
		[oldKey] = { [8153] = 5 },
		[newKey] = { [8153] = 2 },
	}
	Store.Init()
	check(MerchantMasterLedgerDB.loot[Store.ARCHIVE_DAY] == MerchantMasterLedgerDB.archivedLoot,
		"Store.Init re-aliases DB.loot[ARCHIVE_DAY] to DB.archivedLoot")
	check(MerchantMasterLedgerDB.archivedLoot[oldKey][8153] == 5 and MerchantMasterLedgerDB.archivedLoot[newKey][8153] == 2,
		"Store.Init re-aliasing does NOT double archivedLoot counts")

	-- Packed DB.days and archivedDays (unpacked + packed)
	MerchantMasterLedgerDB.days[pastDay] = {
		s = Store.PackRows({
			{ time = now - 86400 * 5, char = oldKey, econ = "Normal-Horde", type = "AH_SELL", itemID = 2447, qty = 3, unit = 100, total = 285, extra = { eid = "pd1", gross = 300, fee = 15 } },
		}),
	}
	MerchantMasterLedgerDB.archivedDays[archDay] = {
		r = {
			{ time = now - 86400 * 120, char = oldKey, econ = "Normal-Horde", type = "AH_BUY", itemID = 765, qty = 5, unit = 40, total = -200, extra = { eid = "ad1" } },
		},
	}

	-- Market prices for portfolio verification
	hostEnv.ns.GetItemMarketPrice = function(id)
		if id == 2447 then return 100, "Saved" end
		if id == 8153 then return 200, "Saved" end
		if id == 765 then return 50, "Saved" end
		return nil, nil
	end

	local okM, infoM = Store.MergeCharKey(oldKey, newKey, MerchantMasterDB.chars)
	check(okM == true and infoM.newKey == newKey, "MergeCharKey oldmule -> Oldmule Stone succeeded")

	-- Verify bank/mail backfill in DB.inventory + GetItemBreakdown + portfolio
	local invNew = MerchantMasterLedgerDB.inventory[newKey]
	check(invNew.bags[2447] == 5, "live bags preserved (not overwritten by stale oldKey bags)")
	check(invNew.bank[8153] == 14 and invNew.boundBank[8153] == 4 and invNew.bankAt == now - 700,
		"unscanned target DB.inventory receives oldKey bank, boundBank, bankAt")
	check(invNew.mail[765] == 20 and invNew.mailAt == now - 650 and invNew.mailGold == 45000,
		"unscanned target DB.inventory receives oldKey mail, mailAt, mailGold")

	local bdWild = Inventory.GetItemBreakdown(8153, "Normal-Horde")
	check(bdWild and bdWild.bank == 14 and bdWild.total == 14, "GetItemBreakdown immediately reflects backfilled bank (14x Wildvine)")
	local bdSilver = Inventory.GetItemBreakdown(765, "Normal-Horde")
	check(bdSilver and bdSilver.mail == 20 and bdSilver.total == 20, "GetItemBreakdown immediately reflects backfilled mail (20x Silverleaf)")

	local pAfter = Model.Compute("portfolio", { char = newKey, econ = "Normal-Horde", period = "7d" })
	local byCat = {}
	for _, c in ipairs(pAfter.categories or {}) do byCat[c.catKey] = c end
	check(byCat.bank and byCat.bank.total > 0, "portfolio bank category immediately reflects backfilled bank")
	check(byCat.mail and byCat.mail.total == 20 * 50, "portfolio mail category immediately reflects backfilled mail (1000c)")
	local hasInboxGoldRow = false
	for _, it in ipairs((byCat.gold and byCat.gold.items) or {}) do
		if it.basis == "Unlooted Mail" and it.total == 45000 then hasInboxGoldRow = true end
	end
	check(byCat.gold and byCat.gold.total == 7000 + 45000 and hasInboxGoldRow,
		"portfolio gold includes backfilled 45000c mailGold (got " .. tostring(byCat.gold and byCat.gold.total) .. ")")

	-- Already-scanned target negative guard
	local okS = Store.MergeCharKey(scannedOld, scannedNew, MerchantMasterDB.chars)
	check(okS == true, "already-scanned target merge succeeded")
	local invScanned = MerchantMasterLedgerDB.inventory[scannedNew]
	check(invScanned.bank[6371] == 2 and invScanned.bank[8153] == nil and invScanned.mailGold == 100,
		"already-scanned bankAt/mailAt target is NOT overwritten by oldKey bank/mail")

	-- Verify all migrated tables
	check(MerchantMasterLedgerDB.stats.transferPairs[1].fromChar == newKey and MerchantMasterLedgerDB.stats.transferPairs[2].toChar == newKey,
		"transferPairs fromChar & toChar migrated")
	check(MerchantMasterLedgerDB.stats.codExpectations[1].sellerChar == newKey and MerchantMasterLedgerDB.stats.codExpectations[2].recipient == newKey,
		"codExpectations sellerChar & short-name recipient migrated")
	check(MerchantMasterDB.armoryWishlist[oldKey] == nil and MerchantMasterDB.armoryWishlist[newKey][1234].priority == 9 and MerchantMasterDB.armoryWishlist[newKey][5678].priority == 2,
		"armoryWishlist unioned without clobbering existing")
	check(MerchantMasterDB.armorySchool[oldKey] == nil and MerchantMasterDB.armorySchool[newKey] == "feral",
		"armorySchool migrated")
	check(MerchantMasterDB.professor.knownSpells["Oldmule-Forever"] == nil
		and MerchantMasterDB.professor.knownSpells["Oldmule Stone-Forever"][101] == false
		and MerchantMasterDB.professor.knownSpells["Oldmule Stone-Forever"][102] == true
		and MerchantMasterDB.professor.lockedRoutesByChar["Oldmule-Forever"] == nil
		and MerchantMasterDB.professor.lockedRoutesByChar["Oldmule Stone-Forever"][5] == true,
		"professor knownSpells & lockedRoutesByChar migrated without clobbering")
	local presets = MerchantMasterDB.mailPresets.byEcon["Normal-Horde"]
	check(presets.bank == "Oldmule Stone" and presets.investmentStorage == "Oldmule Stone" and presets.mainCrafter == "Oldmule Stone"
		and presets.auction == "Other Alt" and presets.professions.Alchemy == "Oldmule Stone" and presets.professions.Tailoring == "Other Alt",
		"mailPresets exact matches updated to Oldmule Stone")
	check(MerchantMasterLedgerDB.lots[oldKey] == nil and MerchantMasterLedgerDB.lots[newKey][9999] == nil,
		"DB.lots ghost-lot guard preserved (empty live lots does not resurrect 9999)")
	check(MerchantMasterLedgerDB.replayBase.lots[oldKey] == nil and #MerchantMasterLedgerDB.replayBase.lots[newKey][2447] == 2,
		"replayBase.lots merged non-duplicate lots by auctionID")
	check(MerchantMasterLedgerDB.snaps[newKey][pastDay].gold == 7000 and MerchantMasterLedgerDB.snaps[newKey][pastDay].backfilled ~= true,
		"real snap overwrote backfilled==true snap")
	check(MerchantMasterLedgerDB.intradaySnaps[today].points[1].chars[newKey].gold == 7000
		and MerchantMasterLedgerDB.intradaySnaps[today].points[1].chars[newKey].backfilled ~= true,
		"real intraday snap overwrote backfilled==true intraday snap")
	check(MerchantMasterLedgerDB.wealthBackfill["Normal-Horde"] == nil,
		"DB.wealthBackfill cleared for economy")
	check(MerchantMasterLedgerDB.archivedLoot[oldKey] == nil and MerchantMasterLedgerDB.archivedLoot[newKey][8153] == 7
		and MerchantMasterLedgerDB.loot[Store.ARCHIVE_DAY][newKey][8153] == 7,
		"archivedLoot merged cleanly without doubling and stays aliased")
	local unpackedPast = Store.UnpackDayString(MerchantMasterLedgerDB.days[pastDay].s)
	check(#unpackedPast == 1 and unpackedPast[1].char == newKey, "packed DB.days rewritten to newKey")
	check(MerchantMasterLedgerDB.archivedDays[archDay].r[1].char == newKey, "archivedDays rewritten to newKey")
end)

---------------------------------------------------------------------------------------------------
-- 4. Anti-Silent-Fold on "No" (declinedCharMerges)
---------------------------------------------------------------------------------------------------
testCase("4. SetCharMergeDeclined keeps oldKey separate across MigrateForeverSurnames, Inventory, Model, DashboardBrief & purgeStaleSingleWordSelfChars", function()
	local oldKey = "Normal-Horde-Forever-Alex"
	local newKey = "Normal-Horde-Forever-Alex Stone"
	resetWorld({
		charKey = newKey,
		playerName = "Alex Stone",
		firstName = "Alex",
		guid = "Player-16001-ALX",
		regionalUnique = function() return true end,
	})
	local now = hostEnv.getFixtureNow()
	local today = Store.DayKey(now)

	MerchantMasterDB.chars[oldKey] = {
		name = "Alex", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
		bags = { ["Peacebloom"] = 3 }, bank = { ["Wildvine"] = 2 }, mail = {},
	}
	MerchantMasterLedgerDB.inventory[oldKey] = {
		econ = "Normal-Horde", faction = "Horde", updatedAt = now,
		bags = { [2447] = 3 }, bank = {}, mail = {}, gear = {},
	}
	MerchantMasterLedgerDB.inventory[newKey] = {
		econ = "Normal-Horde", faction = "Horde", updatedAt = now,
		bags = { [2447] = 5 }, bank = {}, mail = {}, gear = {},
	}
	MerchantMasterLedgerDB.snaps[oldKey] = { [today] = { gold = 1000, items = 0, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[newKey] = { [today] = { gold = 2000, items = 0, listed = 0, econ = "Normal-Horde" } }
	local t1, t2 = now - 7200, now - 3600
	local d1, d2 = Store.DayKey(t1), Store.DayKey(t2)
	MerchantMasterLedgerDB.intradaySnaps[d1] = MerchantMasterLedgerDB.intradaySnaps[d1] or { points = {} }
	MerchantMasterLedgerDB.intradaySnaps[d2] = MerchantMasterLedgerDB.intradaySnaps[d2] or { points = {} }
	table.insert(MerchantMasterLedgerDB.intradaySnaps[d1].points, {
		at = t1, chars = {
			[oldKey] = { gold = 1000, items = 0, listed = 0 },
			[newKey] = { gold = 2000, items = 0, listed = 0 },
		},
	})
	table.insert(MerchantMasterLedgerDB.intradaySnaps[d2].points, {
		at = t2, chars = {
			[oldKey] = { gold = 1000, items = 0, listed = 0 },
			[newKey] = { gold = 2000, items = 0, listed = 0 },
		},
	})

	check(Store.SetCharMergeDeclined(oldKey, true) == true and Store.IsCharMergeDeclined(oldKey) == true,
		"SetCharMergeDeclined persists declined state")

	local migCount = Store.MigrateForeverSurnames(MerchantMasterDB.chars, newKey)
	check(migCount == 0 and MerchantMasterDB.chars[oldKey] ~= nil,
		"MigrateForeverSurnames skips declined oldKey")

	fireEvent("PLAYER_LOGIN")
	check(MerchantMasterDB.chars[oldKey] ~= nil,
		"purgeStaleSingleWordSelfChars skips declined oldKey on PLAYER_LOGIN")

	local bd = Inventory.GetItemBreakdown(2447, "Normal-Horde")
	check(bd and #bd.byChar == 2 and bd.total == 8,
		"Inventory.canonicalInventoryChars keeps declined oldKey separate in GetItemBreakdown (2 chars, total 8)")

	local p = Model.Compute("portfolio", { char = "all", econ = "Normal-Horde", period = "7d" })
	local seenOld, seenNew = false, false
	for _, bc in ipairs(p.byChar or {}) do
		if bc.char == oldKey then seenOld = true end
		if bc.char == newKey then seenNew = true end
	end
	check(seenOld and seenNew, "Model.resolveCanonicalPortfolioChars keeps declined oldKey separate in portfolio.byChar")

	Brief.Invalidate()
	local series = Brief.BuildWealthChartSeries("hourly", "24h", "Normal-Horde", p, now)
	check(series and series.usedIntradaySnaps == true and series.points[22].value == 3000 and series.points[23].value == 3000,
		"UI_DashboardBrief BuildWealthChartSeries sums both declined oldKey (1000) + newKey (2000) separately = 3000, got " .. tostring(series and series.points[23] and series.points[23].value))
end)

---------------------------------------------------------------------------------------------------
-- 5. Portfolio Audit Discovery & BLANK_ITEM Auto-Repair
---------------------------------------------------------------------------------------------------
testCase("5. AnalyzePortfolio surfaces ALIAS + BLANK_ITEM and SyncPortfolio auto-repairs resolvable BLANK_ITEM", function()
	local activeKey = "Normal-Horde-Forever-Audit Hero"
	resetWorld({
		charKey = activeKey,
		playerName = "Audit Hero",
		firstName = "Audit",
		guid = "Player-16001-AUD",
	})
	local now = hostEnv.getFixtureNow()
	local oldThe = "Normal-Horde-Forever-The"
	MerchantMasterDB.chars[oldThe] = { name = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde" }
	MerchantMasterDB.chars["Normal-Horde-Forever-The Banker"] = { name = "The Banker", firstName = "The", economy = "Normal-Horde" }
	MerchantMasterDB.chars["Normal-Horde-Forever-The Endboss"] = { name = "The Endboss", firstName = "The", economy = "Normal-Horde" }
	MerchantMasterDB.chars["Normal-Horde-Forever-Orphan"] = { name = "Orphan", economy = "Normal-Horde" }
	MerchantMasterLedgerDB.snaps["Normal-Horde-Forever-Orphan"] = { [Store.DayKey()] = { gold = 100, items = 0, listed = 0, econ = "Normal-Horde" } }

	-- Resolvable BLANK_ITEM rows (AH_SELL, COD_SELL, AH_BUY) + unresolvable BLANK_ITEM row
	local rSell = Store.Append({ char = activeKey, econ = "Normal-Horde", type = "AH_SELL", itemID = 0, qty = 2, unit = 500, total = 950, time = now - 300, extra = { gross = 1000, fee = 50, buyer = "CustomerA", name = "Peacebloom" } })
	local rCod = Store.Append({ char = activeKey, econ = "Normal-Horde", type = "COD_SELL", itemID = 0, qty = 1, unit = 800, total = 800, time = now - 200, extra = { gross = 800, buyer = "CustomerB", name = "Wildvine" } })
	local rBuy = Store.Append({ char = activeKey, econ = "Normal-Horde", type = "AH_BUY", itemID = 0, qty = 3, unit = 100, total = -300, time = now - 100, extra = { seller = "SellerC", name = "Unknown Mystery Item" } })
	check(rSell and rCod and rBuy, "blank-item rows appended")

	local repBefore = Inventory.AnalyzePortfolio({ char = activeKey, econ = "Normal-Horde", bankOpen = false, now = now })
	local aliasChars, blankEids = {}, {}
	for _, f in ipairs(repBefore.findings or {}) do
		if f.code == "ALIAS" then aliasChars[f.char] = f end
		if f.code == "BLANK_ITEM" then blankEids[f.eid] = f end
	end
	check(aliasChars[oldThe] ~= nil and type(aliasChars[oldThe].reason) == "string" and aliasChars[oldThe].reason:find("Ambiguous", 1, true) ~= nil,
		"AnalyzePortfolio surfaces ambiguous single-word ALIAS")
	check(aliasChars["Normal-Horde-Forever-Orphan"] ~= nil and aliasChars["Normal-Horde-Forever-Orphan"].isOrphan == true,
		"AnalyzePortfolio surfaces 0-match orphan ALIAS")
	check(blankEids[rSell.extra.eid] ~= nil and blankEids[rCod.extra.eid] ~= nil and blankEids[rBuy.extra.eid] ~= nil,
		"AnalyzePortfolio surfaces BLANK_ITEM for AH_SELL, COD_SELL, and AH_BUY")

	local syncRes = Inventory.SyncPortfolio({ char = activeKey, econ = "Normal-Horde", bankOpen = false, now = now, liveBags = {} })
	check(syncRes and syncRes.ok == true, "SyncPortfolio completes")

	local blankAfter = {}
	for _, f in ipairs((syncRes.after and syncRes.after.findings) or {}) do
		if f.code == "BLANK_ITEM" then blankAfter[f.eid] = f end
	end
	check(blankAfter[rSell.extra.eid] == nil and blankAfter[rCod.extra.eid] == nil,
		"SyncPortfolio auto-repaired resolvable Peacebloom AH_SELL and Wildvine COD_SELL BLANK_ITEM rows")
	check(blankAfter[rBuy.extra.eid] ~= nil,
		"SyncPortfolio keeps unresolvable BLANK_ITEM surfaced")

	local fixedSell, fixedCod = false, false
	Store.IterDays(nil, nil, function(_, dayRows)
		for _, r in ipairs(dayRows) do
			if r.extra and r.extra.eid == rSell.extra.eid and r.itemID == 2447 then fixedSell = true end
			if r.extra and r.extra.eid == rCod.extra.eid and r.itemID == 8153 then fixedCod = true end
		end
	end)
	check(fixedSell and fixedCod, "Store.Correct updated itemID on auto-repaired rows")
end)

---------------------------------------------------------------------------------------------------
-- 6. Full UI.ShowLegacyLedgerMergeModal & Host Integration (All 6 Skins + Light/Dark + Combat + ESC + Slash)
---------------------------------------------------------------------------------------------------
testCase("6a. Modal queue (1 of 2 -> 2 of 2 -> closed), Yes merge, No decline + anti-nag, Choose other name (dropdown + custom + validation + orphan auto-expand)", function()
	local oldThe = "Normal-Horde-Forever-The"
	local theEndboss = "Normal-Horde-Forever-The Endboss"
	local theBanker = "Normal-Horde-Forever-The Banker"
	local oldOrphan = "Normal-Horde-Forever-Oldmule"
	resetWorld({
		charKey = theEndboss,
		playerName = "The Endboss",
		firstName = "The",
		guid = "Player-16001-TE",
		regionalUnique = function() return true end,
	})
	local now = hostEnv.getFixtureNow()
	MerchantMasterDB.chars[oldThe] = {
		name = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
		bank = { ["Wildvine"] = 7 }, mail = {},
	}
	MerchantMasterLedgerDB.inventory[oldThe] = {
		econ = "Normal-Horde", faction = "Horde", updatedAt = now - 100,
		bags = {}, bank = { [8153] = 7 }, bankAt = now - 100, mail = {}, mailGold = 15000,
	}
	MerchantMasterLedgerDB.inventory[theEndboss] = {
		econ = "Normal-Horde", faction = "Horde", updatedAt = now,
		bags = { [2447] = 4 }, bank = {}, mail = {},
	}
	MerchantMasterDB.chars[theBanker] = {
		name = "The Banker", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde", guid = "Player-16001-TB",
	}
	MerchantMasterLedgerDB.snaps[oldThe] = { [Store.DayKey()] = { gold = 100, items = 700, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.snaps[oldOrphan] = { [Store.DayKey()] = { gold = 2500, items = 0, listed = 0, econ = "Normal-Horde" } }
	MerchantMasterLedgerDB.days[Store.DayKey()] = {
		r = {
			{ time = now - 50, char = oldOrphan, econ = "Normal-Horde", type = "AH_SELL", itemID = 2447, qty = 1, unit = 100, total = 95, extra = { eid = "om1", gross = 100, fee = 5 } },
		},
	}

	-- Firing PLAYER_LOGIN auto-prompts modal after 3s C_Timer
	fireEvent("PLAYER_LOGIN")
	local box = UI._legacyMergeModal
	check(box ~= nil and box:IsShown() == true, "PLAYER_LOGIN 3s timer auto-opens UI._legacyMergeModal")
	check(box.title:GetText() == "Merge Old Ledgers", "Modal title is 'Merge Old Ledgers'")
	check(box.counterText:IsShown() and box.counterText:GetText() == "1 of 2",
		"Modal counter displays '1 of 2', got " .. tostring(box.counterText:GetText()))
	check(box.promptText:GetText() == 'Merge old ledgers "Oldmule" into a full "First Last" character name?',
		"First entry (Oldmule) shows orphan prompt: " .. tostring(box.promptText:GetText()))
	check(box.chooserExpanded == true and box.chooserFrame:IsShown() == true and not box.yesBtn:IsShown(),
		"Orphan entry auto-expands chooserFrame and hides Yes button")

	-- Test invalid input errors WITHOUT closing or mutating data
	box.customEditBox:SetText("")
	click(box.confirmBtn)
	check(box:IsShown() and box.errorText:IsShown() and box.errorText:GetText() ~= "",
		"Empty submit shows inline errorText without closing modal")
	check(MerchantMasterLedgerDB.snaps[oldOrphan] ~= nil, "Empty submit does not mutate data")

	box.customEditBox:SetText("bad|name")
	click(box.confirmBtn)
	check(box:IsShown() and box.errorText:IsShown(), "Pipe character shows inline errorText without closing")

	box.customEditBox:SetText("Solo")
	click(box.confirmBtn)
	check(box:IsShown() and box.errorText:IsShown(), "Single-word input 'Solo' shows inline errorText without closing")

	-- Click "No" on Oldmule -> sets SetCharMergeDeclined, advances queue to 2 of 2 ('The')
	click(box.noBtn)
	check(Store.IsCharMergeDeclined(oldOrphan) == true, "Clicking No persists SetCharMergeDeclined(oldOrphan, true)")
	check(box:IsShown() and box.counterText:GetText() == "2 of 2",
		"Queue advances from '1 of 2' to '2 of 2', got " .. tostring(box.counterText:GetText()))
	check(box.promptText:GetText() == 'Merge old ledgers "The" with "The Endboss"?',
		"Exact copy for suggested entry: " .. tostring(box.promptText:GetText()))
	check(box.contextText:GetText():find("Multiple characters share this first name", 1, true) ~= nil,
		"Ambiguity subtitle shown in contextText: " .. tostring(box.contextText:GetText()))
	check(box.yesBtn:IsShown() and not box.chooserFrame:IsShown(),
		"Non-orphan entry shows Yes button and starts with chooser collapsed")

	-- Click "Yes" on 'The' -> merges via ApplyLegacyCharMerge, updates ownership/wealth, closes queue!
	local prevRev = app.ownershipRev or 0
	click(box.yesBtn)
	check(not box:IsShown(), "Modal closes after last entry in queue")
	check(MerchantMasterDB.chars[oldThe] == nil and MerchantMasterLedgerDB.snaps[oldThe] == nil and MerchantMasterLedgerDB.inventory[oldThe] == nil,
		"Clicking Yes leaves zero stale keys for 'The'")
	check((app.ownershipRev or 0) > prevRev, "Clicking Yes bumps app.ownershipRev via ApplyLegacyCharMerge")
	local bdAfterYes = Inventory.GetItemBreakdown(8153, "Normal-Horde")
	check(bdAfterYes and bdAfterYes.bank == 7, "Clicking Yes backfills 7x Wildvine bank into The Endboss ownership")
	local portAfterYes = Model.Compute("portfolio", { char = theEndboss, econ = "Normal-Horde", period = "7d" })
	local hasMailGold = false
	for _, c in ipairs(portAfterYes.categories or {}) do
		if c.catKey == "gold" and c.total >= 15000 then hasMailGold = true end
	end
	check(hasMailGold, "Clicking Yes updates portfolio wealth with backfilled 15000c mailGold")

	-- Next PLAYER_LOGIN does NOT auto-prompt for declined Oldmule
	fireEvent("PLAYER_LOGIN")
	check(not box:IsShown(), "Next PLAYER_LOGIN does NOT auto-prompt for declined Oldmule")

	-- /mm mergechar (no args) opens modal with includeDismissed = true!
	local chatOut = {}
	_G.print = function(m) chatOut[#chatOut + 1] = tostring(m) end
	SlashCmdList.MERCHANTMASTER("mergechar")
	_G.print = origGlobals.print
	check(box:IsShown() and box.currentEntry and box.currentEntry.oldKey == oldOrphan,
		"/mm mergechar (no args) opens modal with dismissed Oldmule (includeDismissed=true)")
	box:Hide()

	-- Audit & Sync "Merge Ledgers" button ALSO opens modal with includeDismissed = true!
	local auditBox = UI.ShowPortfolioAudit({ char = theEndboss, econ = "Normal-Horde" })
	check(auditBox and auditBox:IsShown() and auditBox.mergeLedgersBtn ~= nil, "Audit & Sync exposes mergeLedgersBtn")
	click(auditBox.mergeLedgersBtn)
	check(box:IsShown() and box.currentEntry and box.currentEntry.oldKey == oldOrphan,
		"Audit & Sync 'Merge Ledgers' button opens modal with includeDismissed=true")

	-- Choose other name: (a) pick character from dropdown -> merges cleanly!
	check(box.chooserFrame:IsShown(), "Orphan chooserFrame is open")
	click(box.charDropdown)
	local ddMenu = findOpenDropDownMenu(box.charDropdown)
	check(ddMenu ~= nil and #ddMenu.options >= 2, "charDropdown opens pooled dropdown with same-econ two-word chars")
	local bankerRow
	for i, opt in ipairs(ddMenu.options) do
		if opt.key == theBanker then bankerRow = ddMenu.rows[i] end
	end
	check(bankerRow ~= nil, "The Banker option exists in charDropdown")
	click(bankerRow)
	check(box.selectedTargetKey == theBanker and box.customEditBox:GetText() == "The Banker",
		"Picking dropdown option syncs selectedTargetKey and customEditBox text")
	click(box.confirmBtn)
	check(not box:IsShown() and MerchantMasterLedgerDB.snaps[oldOrphan] == nil and MerchantMasterLedgerDB.snaps[theBanker] ~= nil,
		"Confirm Merge after picking dropdown option merges Oldmule into The Banker")

	-- (b) Typing custom name "Freshmule Stone" in open EditBox merges with allowNewTarget = true!
	local oldFresh = "Normal-Horde-Forever-Freshmule"
	MerchantMasterLedgerDB.snaps[oldFresh] = { [Store.DayKey()] = { gold = 4200, items = 0, listed = 0, econ = "Normal-Horde" } }
	local openedBox = UI.ShowLegacyLedgerMergeModal()
	check(openedBox ~= nil and openedBox:IsShown() and openedBox.currentEntry.oldKey == oldFresh,
		"ShowLegacyLedgerMergeModal opens for Freshmule orphan")
	openedBox.customEditBox:SetText("Freshmule Stone")
	click(openedBox.confirmBtn)
	check(not openedBox:IsShown()
		and MerchantMasterLedgerDB.snaps[oldFresh] == nil
		and MerchantMasterLedgerDB.snaps["Normal-Horde-Forever-Freshmule Stone"] ~= nil
		and MerchantMasterDB.chars["Normal-Horde-Forever-Freshmule Stone"] ~= nil,
		"Custom name 'Freshmule Stone' in open EditBox merges cleanly with allowNewTarget=true")
end)

testCase("6b. Combat deferral, ESCAPE leaves app.panel open, /mm audit + /mm resync + /mm resyncbags, ALL 6 Warcraft skins + Light/Dark, 0 unskinned checkboxes, 0 flat 1px highlights", function()
	local activeKey = "Normal-Horde-Forever-The Endboss"
	resetWorld({
		charKey = activeKey,
		playerName = "The Endboss",
		firstName = "The",
		guid = "Player-16001-TE",
		regionalUnique = function() return true end,
	})
	local oldKey = "Normal-Horde-Forever-Combatmule"
	MerchantMasterLedgerDB.snaps[oldKey] = { [Store.DayKey()] = { gold = 900, items = 0, listed = 0, econ = "Normal-Horde" } }

	-- Combat deferral: InCombatLockdown() == true -> defers cleanly, zero protected calls in combat
	local inCombat = true
	_G.InCombatLockdown = function() return inCombat end
	local modalRes, modalReason = UI.ShowLegacyLedgerMergeModal()
	check(modalRes == nil and modalReason == "deferred_combat" and UI._legacyMergePendingCombat == true,
		"ShowLegacyLedgerMergeModal defers cleanly during InCombatLockdown()")
	check(UI._legacyMergeModal == nil or not UI._legacyMergeModal:IsShown(),
		"Modal stays closed during combat lockdown")

	-- Dispatch PLAYER_REGEN_ENABLED to all registered frames (just like WoW client)
	local regenCount = 0
	inCombat = false
	for _, fr in ipairs(createdFrames) do
		if fr._events and fr._events.PLAYER_REGEN_ENABLED and fr ~= UI._legacyMergeModal and fr.GetScript then
			local fn = fr:GetScript("OnEvent")
			if fn then
				regenCount = regenCount + 1
				fn(fr, "PLAYER_REGEN_ENABLED")
			end
		end
	end
	check(regenCount > 0, "combatDeferFrame registered PLAYER_REGEN_ENABLED")
	local box = UI._legacyMergeModal
	check(box ~= nil and box:IsShown() == true and UI._legacyMergePendingCombat == false,
		"PLAYER_REGEN_ENABLED automatically opens deferred Legacy Merge Modal")

	-- ESCAPE closes ONLY modal while leaving app.panel open!
	app.panel:Show()
	check(app.panel:IsShown() == true, "app.panel is open before ESCAPE")
	box:GetScript("OnKeyDown")(box, "ESCAPE")
	check(not box:IsShown(), "ESCAPE closes Legacy Merge Modal")
	check(box.propagate == false or box._escConsumed == false, "ESCAPE stops propagation during modal close")
	check(app.panel:IsShown() == true, "app.panel remains open when ESCAPE closes Legacy Merge Modal")

	-- /mm audit, /mm resync, /mm resyncbags
	local msgs = {}
	_G.print = function(m) msgs[#msgs + 1] = tostring(m) end
	SlashCmdList.MERCHANTMASTER("audit")
	check(UI.portfolioAuditModal ~= nil and UI.portfolioAuditModal:IsShown() == true,
		"/mm audit opens Portfolio Audit modal")
	UI.portfolioAuditModal:Hide()

	local seqBefore = app._bagResyncSeq or 0
	SlashCmdList.MERCHANTMASTER("resync")
	check((app._bagResyncSeq or 0) > seqBefore, "/mm resync triggers flushBagResync")
	local seqMid = app._bagResyncSeq or 0
	SlashCmdList.MERCHANTMASTER("resyncbags")
	check((app._bagResyncSeq or 0) > seqMid, "/mm resyncbags alias triggers flushBagResync")
	_G.print = origGlobals.print

	-- Re-open modal for all 6 Warcraft skins + standard Light/Dark verification
	box = UI.ShowLegacyLedgerMergeModal()
	check(box ~= nil and box:IsShown(), "Modal open for theme sweep")
	if not box.chooserFrame:IsShown() then
		click(box.chooseBtn)
	end
	check(box.chooserFrame:IsShown(), "Chooser expanded for theme sweep")

	local skins = { "goblin", "human", "night_elf", "orc", "undead", "standard" }
	for _, skin in ipairs(skins) do
		app.applyUiSkin(skin)
		if skin == "standard" then
			for _, mode in ipairs({ "light", "dark" }) do
				Theme.SetMode(mode)
				UI.ApplyTheme()
				check(box:IsShown() and box.title:GetTextColor() ~= nil and box.promptText:GetTextColor() ~= nil,
					"standard " .. mode .. " paints Legacy Merge Modal cleanly")
				check(box.backdrop._dimTex and box.backdrop._dimTex._colorTexture ~= nil,
					"standard " .. mode .. " updates backdrop dim texture")
			end
		else
			UI.ApplyTheme()
			check(box:IsShown() and box.title:GetTextColor() ~= nil and box.chooserFrame:IsShown(),
				"Warcraft skin " .. skin .. " paints Legacy Merge Modal cleanly")
		end
	end

	-- Audit modal controls: 0 unskinned checkboxes (UICheckButtonTemplate) & 0 flat 1px highlights
	local modalWidgets = { box, box.chooserFrame, box.yesBtn, box.noBtn, box.chooseBtn, box.charDropdown, box.confirmBtn, box.closeBtn, box.customEditBox }
	for _, w in ipairs(modalWidgets) do
		check(w:GetObjectType() ~= "CheckButton", "No unskinned CheckButton on Legacy Merge Modal")
		for _, reg in ipairs(w._regions or {}) do
			if reg:GetObjectType() == "Texture" and reg:GetDrawLayer() == "HIGHLIGHT" then
				local rw, rh = reg:GetWidth(), reg:GetHeight()
				check(not (rw == 1 or rh == 1), "No flat 1px highlight texture on Legacy Merge Modal")
			end
		end
	end
	box:Hide()
end)

---------------------------------------------------------------------------------------------------
-- 7. SETGLOBALS = 0 Bytecode Verification across Analytics, UI_DashboardBrief & This Test Suite
---------------------------------------------------------------------------------------------------
testCase("7. SETGLOBALS = 0 across Store, Inventory, Transfer, Tooltips, Capture, Model, UI, UI_DashboardBrief, and test_legacy_merge_modal.lua", function()
	local files = {
		"Analytics/Store.lua",
		"Analytics/Inventory.lua",
		"Analytics/Transfer.lua",
		"Analytics/Tooltips.lua",
		"Analytics/Capture.lua",
		"Analytics/Model.lua",
		"Analytics/UI.lua",
		"UI_DashboardBrief.lua",
		"tests/test_legacy_merge_modal.lua",
	}
	for _, rel in ipairs(files) do
		local count = countSetGlobals(addonDir .. rel)
		check(count == 0, rel .. " must have SETGLOBALS=0, got " .. tostring(count))
	end
end)

print(string.format("Legacy Merge Modal suite: %d cases, %d assertions, 0 failures", cases, assertions))
