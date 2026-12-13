-- Standalone Lua 5.1 Test Suite: Inventory Snapshots, Bank/Mail/Guild Wipe Protection,
-- Unregistered Characters, Pagination (>50), Random-Suffix ID Parity & Secret-Value Safety.
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, frames, hostEnv = dofile(testsDir .. "host_fixture.lua")

local app = ns.app
local Analytics = ns.Analytics
local Store = assert(Analytics and Analytics.Store, "Analytics.Store loaded")
local Inventory = assert(Analytics and Analytics.Inventory, "Analytics.Inventory loaded")
local Capture = assert(Analytics and Analytics.Capture, "Analytics.Capture loaded")
local Model = assert(Analytics and Analytics.Model, "Analytics.Model loaded")
local Tooltips = assert(Analytics and Analytics.Tooltips, "Analytics.Tooltips loaded")
local StockModel = assert(ns.StockPortfolioModel, "StockPortfolioModel loaded")
local MH = assert(ns.MailHelper, "MailHelper loaded")
local UIConsole = assert(ns.UIConsole, "UIConsole loaded")
local eventFrame = assert(hostEnv.eventFrame, "host eventFrame")

local assertions = 0
local function check(cond, msg)
	assertions = assertions + 1
	if not cond then
		error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
	end
end

local function eq(actual, expected, msg)
	assertions = assertions + 1
	if actual ~= expected then
		error(string.format("ASSERTION FAILED [%d]: %s (got %s, expected %s)",
			assertions, tostring(msg or "eq"), tostring(actual), tostring(expected)), 2)
	end
end

local function fireHostEvent(ev, a1, a2, a3, a4)
	eventFrame._scripts.OnEvent(eventFrame, ev, a1, a2, a3, a4)
end

local function resetAllState(opts)
	opts = opts or {}
	local playerName = opts.playerName or "Mainchar"
	local surname = opts.surname
	local guid = opts.guid or "Player-16001-9001"
	local realm = opts.realm or "Forever"
	local faction = opts.faction or "Horde"
	local money = opts.money or 100000
	local nowTs = opts.now or 1794360000

	hostEnv.setFixtureNow(nowTs)
	_G.UnitName = function(unit)
		if unit == "player" then
			if surname then return playerName, surname end
			return playerName
		end
		return "TargetNPC"
	end
	_G.UnitGUID = function(unit)
		if unit == "player" then return guid end
		return nil
	end
	_G.GetRealmName = function() return realm end
	_G.GetNormalizedRealmName = function() return realm end
	_G.UnitFactionGroup = function() return faction end
	_G.GetMoney = function() return money end
	_G.RegionalUniqueNamesEnabled = function() return surname ~= nil end
	_G.Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
	_G.IsReagentBankUnlocked = function() return false end
	_G.GetGuildInfo = function() return nil end
	_G.GetNumGuildBankTabs = function() return 0 end
	_G.GetCurrentGuildBankTab = function() return 1 end
	_G.GetGuildBankMoney = function() return 0 end
	_G.GetGuildBankItemInfo = function() return nil end
	_G.GetGuildBankItemLink = function() return nil end
	_G.HasNewMail = function() return false end
	_G.GetInboxNumItems = function() return 0, 0 end
	_G.GetInboxHeaderInfo = function() return nil end
	_G.GetInboxInvoiceInfo = function() return nil end
	_G.GetInboxItem = function() return nil end
	_G.GetInboxItemLink = function() return nil end
	_G.GetInventoryItemID = function() return nil end
	_G.GetInventoryItemLink = function() return nil end
	_G.GetItemInfoInstant = function(arg)
		if type(arg) == "number" then return arg end
		if type(arg) == "string" then
			local lid = tonumber(arg:match("item:(%d+)"))
			if lid then return lid end
			return ns.ITEM_IDS_BY_NAME and ns.ITEM_IDS_BY_NAME[arg] or nil
		end
		return nil
	end
	if _G.C_Item then
		_G.C_Item.GetItemInfoInstant = _G.GetItemInfoInstant
		_G.C_Item.IsBound = function() return false end
		_G.C_Item.DoesItemExist = function(loc)
			if type(loc) == "table" and loc.bagID ~= nil and loc.slotIndex ~= nil and _G.C_Container then
				return _G.C_Container.GetContainerItemInfo(loc.bagID, loc.slotIndex) ~= nil
			end
			return false
		end
	end
	_G.NUM_BAG_SLOTS = 4
	_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 4
	_G.NUM_BANKBAGSLOTS = 7
	_G.ATTACHMENTS_MAX_RECEIVE = 16
	_G.ATTACHMENTS_MAX = 16
	_G.Enum = _G.Enum or {}
	_G.Enum.BagIndex = {
		Backpack = 0,
		Bag_1 = 1,
		Bag_2 = 2,
		Bag_3 = 3,
		Bag_4 = 4,
		Bank = -1,
		Reagentbank = -3,
		BankBag_1 = 5,
		BankBag_2 = 6,
		BankBag_3 = 7,
		BankBag_4 = 8,
		BankBag_5 = 9,
		BankBag_6 = 10,
		BankBag_7 = 11,
	}
	_G.Enum.PlayerInteractionType = _G.Enum.PlayerInteractionType or {
		Merchant = 5,
		Banker = 8,
		CharacterBanker = 68,
		MailInfo = 17,
	}
	_G.BankFrame = hostEnv.makeWidget("Frame", "BankFrame", _G.UIParent)
	_G.BankFrame:Hide()
	_G.MailFrame = hostEnv.makeWidget("Frame", "MailFrame", _G.UIParent)
	_G.MailFrame:Hide()
	_G.AuctionHouseFrame = _G.AuctionHouseFrame or hostEnv.makeWidget("Frame", "AuctionHouseFrame", _G.UIParent)
	_G.AuctionHouseFrame:Hide()
	_G.C_Bank = nil
	_G.issecretvalue = nil
	_G.issecrettable = nil

	-- Fire short timers (<=5s) immediately; hold long expiration timers (10s/30s/60s)
	_G.C_Timer = {
		After = function(delay, fn)
			if type(fn) == "function" and (tonumber(delay) or 0) <= 5 then fn() end
		end,
		NewTimer = function(_, _) return { Cancel = function() end } end,
	}

	_G.MerchantMasterDB = {
		chars = {},
		itemIDs = {},
		mailPresets = {},
		includeMail = true,
		includeBank = true,
		includeAlts = false,
	}
	fireHostEvent("ADDON_LOADED", "MerchantMaster")
	_G.MerchantMasterDB.mailPresets = {}
	_G.MerchantMasterDB.includeMail = true
	_G.MerchantMasterDB.includeBank = true
	_G.MerchantMasterDB.includeAlts = false
	_G.MerchantMasterLedgerDB = {
		schema = 1,
		stats = { chars = {}, transferPairs = {}, declinedCharMerges = {}, lastStanding = {} },
		days = {},
		roll = {},
		dayStats = {},
		snaps = {},
		wealth = {},
		inventory = {},
		lots = {},
		pouches = {},
		inTransitMail = {},
		guildInventory = {},
		basis = {},
		seenMail = {},
	}
	Store.initialized = false
	Store.Init()
	Inventory._canonCache = nil
	Inventory.version = 1
	Capture.loggedIn = false
	Capture._bankOpen = false
	Capture._mailObservedEmpty = nil
	Capture._pendingSeenEmptyReset = nil
	Capture._deferredBagScan = nil
	Capture.visitedMailboxThisSession = false
	Capture._testReady = true

	app.atBank = false
	app.atMailbox = false
	app.mailboxItems = nil
	app.mailboxScanPending = nil
	app._deferredBagResyncAfterMail = nil
	app.bagsDirty = true
	app.bagCountsDirty = true
	app.cachedBagCounts = nil
	app.cachedBagCountsByID = nil
	app._lastBagCountsByID = nil
	app._cachedOwnedCounts = nil
	app._cachedOwnedCountsByID = nil
	app._lastEquipSig = nil
	app._gearItemIDs = nil
	app.ownershipRev = (app.ownershipRev or 0) + 1
	ns.ITEM_NAMES_BY_ID = ns.ITEM_NAMES_BY_ID or {}
	ns.ITEM_IDS_BY_NAME = ns.ITEM_IDS_BY_NAME or {}

	if not opts.skipLogin then
		fireHostEvent("PLAYER_LOGIN")
		Capture.OnEvent(nil, "PLAYER_LOGIN")
	end
end

local function makeBagsMock(bagData, bankShownRef)
	_G.C_Container = {
		GetContainerNumSlots = function(bag)
			local tbl = bagData[bag]
			if type(tbl) == "table" and tbl._slots ~= nil then
				return tbl._slots
			end
			if type(tbl) == "table" then
				return tbl.slots or 16
			end
			return 0
		end,
		GetContainerItemInfo = function(bag, slot)
			if (bag == -1 or bag == -3 or (bag >= 5 and bag <= 11)) and bankShownRef and bankShownRef.closedReturnsNil then
				return nil
			end
			local tbl = bagData[bag]
			return tbl and tbl[slot] or nil
		end,
		GetContainerNumFreeSlots = function(bag)
			local tbl = bagData[bag]
			local n = (type(tbl) == "table" and (tbl._slots or tbl.slots)) or 0
			return n, 0
		end,
	}
end

---------------------------------------------------------------------------------------------------
-- 1. Bags, Reagent Bag, IsBound Fallback, Merchant Close & GET_ITEM_INFO_RECEIVED Resolution
---------------------------------------------------------------------------------------------------
do
	local bagState = {
		[0] = {
			slots = 16,
			[1] = { itemID = 2447, stackCount = 5, hyperlink = "|cffffffff|Hitem:2447::::::::20:::::|h[Peacebloom]|h|r", isBound = nil },
			[2] = { itemID = 4306, stackCount = 3, hyperlink = "|cffffffff|Hitem:4306::::::::20:::::|h[Silk Cloth]|h|r", isBound = false },
		},
	}
	resetAllState({ playerName = "BagTester", skipLogin = true })
	ns.ITEM_NAMES_BY_ID[2447] = "Peacebloom"
	ns.ITEM_IDS_BY_NAME["Peacebloom"] = 2447
	ns.ITEM_NAMES_BY_ID[4306] = "Silk Cloth"
	ns.ITEM_IDS_BY_NAME["Silk Cloth"] = 4306
	makeBagsMock(bagState)

	-- C_Item.IsBound fallback when info.isBound == nil (slot 1 bound, slot 2 unbound)
	local boundQueryCalls = 0
	_G.C_Item.IsBound = function(loc)
		boundQueryCalls = boundQueryCalls + 1
		return type(loc) == "table" and loc.bagID == 0 and loc.slotIndex == 1
	end

	-- PLAYER_LOGIN initializes char + scans bags + boundBags
	fireHostEvent("PLAYER_LOGIN")
	Capture.OnEvent(nil, "PLAYER_LOGIN")
	local charKey = app.charKey
	check(type(charKey) == "string" and charKey:find("BagTester", 1, true) ~= nil, "1a: PLAYER_LOGIN sets app.charKey")
	check(MerchantMasterDB.chars[charKey] == app.char, "1a: PLAYER_LOGIN registers MerchantMasterDB.chars[charKey]")
	eq(app.char.bags["Peacebloom"], 5, "1a: PLAYER_LOGIN scans bag Peacebloom=5")
	eq(app.char.boundBags["Peacebloom"], 5, "1b: forEachBagItem uses C_Item.IsBound fallback when info.isBound==nil")
	eq(app.char.boundBags["Silk Cloth"], nil, "1b: unbound Silk Cloth not marked bound")
	eq(MerchantMasterLedgerDB.inventory[charKey].bags[2447], 5, "1b: Ledger inventory records bag item 2447")
	eq(MerchantMasterLedgerDB.inventory[charKey].boundBags[2447], 5, "1b: Ledger inventory records boundBags via IsBound fallback")
	check(boundQueryCalls >= 2, "1b: C_Item.IsBound called when info.isBound==nil")

	-- BAG_UPDATE_DELAYED updates both host bags and ledger inventory
	bagState[0][2].stackCount = 11
	fireHostEvent("BAG_UPDATE_DELAYED")
	Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
	eq(app.char.bags["Silk Cloth"], 11, "1c: BAG_UPDATE_DELAYED updates host bag count")
	eq(MerchantMasterLedgerDB.inventory[charKey].bags[4306], 11, "1c: BAG_UPDATE_DELAYED updates ledger bag count")

	-- MERCHANT_CLOSED and PLAYER_INTERACTION_MANAGER_FRAME_HIDE(Merchant)
	bagState[0][3] = { itemID = 2450, stackCount = 7, hyperlink = "|cffffffff|Hitem:2450::::::::20:::::|h[Briarthorn]|h|r", isBound = false }
	ns.ITEM_NAMES_BY_ID[2450] = "Briarthorn"
	ns.ITEM_IDS_BY_NAME["Briarthorn"] = 2450
	fireHostEvent("MERCHANT_CLOSED")
	Capture.OnEvent(nil, "MERCHANT_CLOSED")
	eq(app.char.bags["Briarthorn"], 7, "1d: MERCHANT_CLOSED resyncs host bags")
	eq(MerchantMasterLedgerDB.inventory[charKey].bags[2450], 7, "1d: MERCHANT_CLOSED resyncs ledger bags")

	bagState[0][3].stackCount = 9
	fireHostEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", _G.Enum.PlayerInteractionType.Merchant)
	eq(app.char.bags["Briarthorn"], 9, "1e: PIM_FRAME_HIDE(Merchant) triggers scheduleBagResync -> updates bags")
	eq(MerchantMasterLedgerDB.inventory[charKey].bags[2450], 9, "1e: PIM_FRAME_HIDE(Merchant) syncs ledger bags via flushBagResync")

	-- Reagent Bag (Enum.BagIndex.ReagentBag = 5)
	_G.Enum.BagIndex.ReagentBag = 5
	_G.Enum.BagIndex.BankBag_1 = 6
	_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
	bagState[5] = {
		slots = 24,
		[1] = { itemID = 2453, stackCount = 14, hyperlink = "|cffffffff|Hitem:2453::::::::20:::::|h[Bruiseweed]|h|r", isBound = false },
	}
	ns.ITEM_NAMES_BY_ID[2453] = "Bruiseweed"
	ns.ITEM_IDS_BY_NAME["Bruiseweed"] = 2453
	local hostBags = app.getBagContainers()
	local invBags = Inventory.GetBagContainerIDs()
	local foundReagentHost, foundReagentInv = false, false
	for _, b in ipairs(hostBags) do if b == 5 then foundReagentHost = true end end
	for _, b in ipairs(invBags) do if b == 5 then foundReagentInv = true end end
	check(foundReagentHost and foundReagentInv, "1f: ReagentBag included in both host and Inventory bag container lists")
	fireHostEvent("BAG_UPDATE_DELAYED")
	Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
	eq(app.char.bags["Bruiseweed"], 14, "1f: ReagentBag item counted in host bags")
	eq(MerchantMasterLedgerDB.inventory[charKey].bags[2453], 14, "1f: ReagentBag item counted in ledger bags")
	-- Ensure ReagentBag (5) is NOT duplicated into bank container IDs
	local bankIDs = app.getBankContainers()
	local reagentInBank = false
	for _, b in ipairs(bankIDs) do if b == 5 then reagentInBank = true end end
	check(not reagentInBank, "1f: ReagentBag excluded from bank container list")

	-- GET_ITEM_INFO_RECEIVED resolving "Item #<id>" placeholder in bags and gear
	local uncachedBagID, uncachedGearID = 98765, 98766
	ns.ITEM_NAMES_BY_ID[uncachedBagID] = nil
	ns.ITEM_IDS_BY_NAME["Resolved Bag Herb"] = nil
	ns.ITEM_NAMES_BY_ID[uncachedGearID] = nil
	ns.ITEM_IDS_BY_NAME["Resolved Gear Helm"] = nil
	bagState[0][4] = { itemID = uncachedBagID, stackCount = 6, hyperlink = nil, isBound = false }
	local equipState = { [1] = { id = uncachedGearID, link = nil } }
	_G.GetInventoryItemID = function(unit, slot)
		if unit == "player" and equipState[slot] then return equipState[slot].id end
		return nil
	end
	_G.GetInventoryItemLink = function(unit, slot)
		if unit == "player" and equipState[slot] then return equipState[slot].link end
		return nil
	end
	fireHostEvent("BAG_UPDATE_DELAYED")
	Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
	fireHostEvent("PLAYER_EQUIPMENT_CHANGED", 1)
	Capture.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 1)
	eq(app.char.bags["Item #98765"], 6, "1g: uncached bag item stored with 'Item #98765' placeholder")
	eq(app.cachedBagCountsByID[uncachedBagID], 6, "1g: cachedBagCountsByID tracks uncached ID 98765")
	eq(app._gearItemIDs[uncachedGearID], 1, "1g: _gearItemIDs tracks uncached gear ID 98766 via GetInventoryItemID")
	eq(MerchantMasterLedgerDB.inventory[charKey].gear[uncachedGearID], 1, "1g: ledger gear records uncached ID 98766")
	eq(app.getBagCountByID(uncachedBagID), 6, "1g: getBagCountByID returns 6 for uncached item")
	eq(Inventory.GetItemBreakdown(uncachedBagID).bags, 6, "1g: Inventory.GetItemBreakdown counts uncached bag item")

	-- Item info arrives -> GET_ITEM_INFO_RECEIVED resolves placeholders cleanly
	ns.ITEM_NAMES_BY_ID[uncachedBagID] = "Resolved Bag Herb"
	ns.ITEM_IDS_BY_NAME["Resolved Bag Herb"] = uncachedBagID
	ns.ITEM_NAMES_BY_ID[uncachedGearID] = "Resolved Gear Helm"
	ns.ITEM_IDS_BY_NAME["Resolved Gear Helm"] = uncachedGearID
	bagState[0][4].hyperlink = "|cffffffff|Hitem:98765::::::::20:::::|h[Resolved Bag Herb]|h|r"
	equipState[1].link = "|cff1eff00|Hitem:98766::::::::20:::::|h[Resolved Gear Helm]|h|r"
	fireHostEvent("GET_ITEM_INFO_RECEIVED", uncachedBagID, true)
	fireHostEvent("GET_ITEM_INFO_RECEIVED", uncachedGearID, true)
	eq(app.char.bags["Item #98765"], nil, "1h: GET_ITEM_INFO_RECEIVED clears bag placeholder 'Item #98765'")
	eq(app.char.bags["Resolved Bag Herb"], 6, "1h: GET_ITEM_INFO_RECEIVED resolves real bag name")
	eq(app.cachedBagCountsByID[uncachedBagID], 6, "1h: bag ID count remains 6 after resolution")
	eq(app.char.gear["Resolved Gear Helm"], 1, "1h: GET_ITEM_INFO_RECEIVED rescans gear and resolves name")
	eq(app.itemIDs["Resolved Gear Helm"], uncachedGearID, "1h: app.itemIDs updated for resolved gear")
end

---------------------------------------------------------------------------------------------------
-- 2. Bank, Reagent Bank, Wipe Protection, Inventory.IsBankOpen & Defensive hasCharTabs
---------------------------------------------------------------------------------------------------
do
	resetAllState({ playerName = "BankKeeper" })
	local charKey = app.charKey
	ns.ITEM_NAMES_BY_ID[4306] = "Silk Cloth"
	ns.ITEM_IDS_BY_NAME["Silk Cloth"] = 4306
	ns.ITEM_NAMES_BY_ID[2447] = "Peacebloom"
	ns.ITEM_IDS_BY_NAME["Peacebloom"] = 2447
	ns.ITEM_NAMES_BY_ID[7067] = "Elemental Earth"
	ns.ITEM_IDS_BY_NAME["Elemental Earth"] = 7067
	ns.ITEM_NAMES_BY_ID[8170] = "Rugged Leather"
	ns.ITEM_IDS_BY_NAME["Rugged Leather"] = 8170

	local bankStateCtrl = { closedReturnsNil = true }
	local bagData = {
		[0] = { slots = 16, [1] = { itemID = 2447, stackCount = 3, hyperlink = "|Hitem:2447|h[Peacebloom]|h", isBound = false } },
		[-1] = { slots = 28, [1] = { itemID = 4306, stackCount = 10, hyperlink = "|Hitem:4306|h[Silk Cloth]|h", isBound = true } },
		[-3] = { slots = 98, [1] = { itemID = 7067, stackCount = 4, hyperlink = "|Hitem:7067|h[Elemental Earth]|h", isBound = false } },
		[5] = { slots = 16 },
	}
	makeBagsMock(bagData, bankStateCtrl)

	local reagentUnlocked = false
	_G.IsReagentBankUnlocked = function() return reagentUnlocked end

	-- Verify IsBankOpen() checks BankFrame:IsShown() even if flags were left true
	Capture._bankOpen = true
	app.atBank = true
	_G.BankFrame:Hide()
	eq(Inventory.IsBankOpen(), false, "2a: Inventory.IsBankOpen() is false when BankFrame:IsShown()==false even if flags are true")

	-- AN-004: Bag-replacement addon cases where BankFrame is suppressed
	-- (1) BankFrame:UnregisterEvent("BANKFRAME_OPENED") -> IsEventRegistered("BANKFRAME_OPENED") == false
	_G.BankFrame.IsEventRegistered = function(_, ev) return ev ~= "BANKFRAME_OPENED" end
	eq(Inventory.IsBankOpen(), true, "2a-an004: IsBankOpen() falls back to flags when BankFrame unregistered BANKFRAME_OPENED")
	Capture._bankOpen = false
	app.atBank = false
	eq(Inventory.IsBankOpen(), false, "2a-an004: IsBankOpen() stays false when BankFrame suppressed and flags are false")
	_G.BankFrame.IsEventRegistered = nil

	-- (2) BankFrame hidden-parented (e.g. UIHider / Bagnon HiddenFrame)
	local hiderFrame = hostEnv.makeWidget("Frame", "HiddenBankParent", _G.UIParent)
	hiderFrame:Hide()
	_G.BankFrame._parent = hiderFrame
	Capture._bankOpen = true
	eq(Inventory.IsBankOpen(), true, "2a-an004: IsBankOpen() falls back to flags when BankFrame is hidden-parented")
	_G.BankFrame._parent = _G.UIParent
	Capture._bankOpen = false

	-- (3) C_PlayerInteractionManager reports Banker interaction active while BankFrame is hidden
	local oldPIM = _G.C_PlayerInteractionManager
	_G.C_PlayerInteractionManager = {
		IsInteractingNpcOfType = function(t) return t == _G.Enum.PlayerInteractionType.Banker end,
	}
	eq(Inventory.IsBankOpen(), true, "2a-an004: IsBankOpen() returns true when C_PlayerInteractionManager reports Banker")
	_G.C_PlayerInteractionManager = oldPIM
	Capture._bankOpen = false
	app.atBank = false

	-- Open bank
	bankStateCtrl.closedReturnsNil = false
	_G.BankFrame:Show()
	fireHostEvent("BANKFRAME_OPENED")
	Capture.OnEvent(nil, "BANKFRAME_OPENED")
	eq(Inventory.IsBankOpen(), true, "2a: Inventory.IsBankOpen() is true when BankFrame is shown and slots > 0")
	eq(app.char.bank["Silk Cloth"], 10, "2b: BANKFRAME_OPENED scans BANK_CONTAINER(-1)")
	eq(app.char.boundBank["Silk Cloth"], 10, "2b: BANKFRAME_OPENED scans boundBank")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[4306], 10, "2b: Ledger bank parity on BANKFRAME_OPENED")
	eq(MerchantMasterLedgerDB.inventory[charKey].boundBank[4306], 10, "2b: Ledger boundBank parity")

	-- PLAYERBANKSLOTS_CHANGED updates bank
	bagData[-1][1].stackCount = 8
	fireHostEvent("PLAYERBANKSLOTS_CHANGED", 1)
	Capture.OnEvent(nil, "PLAYERBANKSLOTS_CHANGED", 1)
	eq(app.char.bank["Silk Cloth"], 8, "2c: PLAYERBANKSLOTS_CHANGED updates host bank")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[4306], 8, "2c: PLAYERBANKSLOTS_CHANGED updates ledger bank")

	-- REAGENTBANK_PURCHASED + PLAYERREAGENTBANKSLOTS_CHANGED
	reagentUnlocked = true
	fireHostEvent("REAGENTBANK_PURCHASED")
	Capture.OnEvent(nil, "REAGENTBANK_PURCHASED")
	eq(app.char.bank["Elemental Earth"], 4, "2d: REAGENTBANK_PURCHASED scans ReagentBank(-3) into host bank")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[7067], 4, "2d: REAGENTBANK_PURCHASED scans ReagentBank(-3) into ledger bank")

	bagData[-3][1].stackCount = 12
	fireHostEvent("PLAYERREAGENTBANKSLOTS_CHANGED", 1)
	Capture.OnEvent(nil, "PLAYERREAGENTBANKSLOTS_CHANGED", 1)
	eq(app.char.bank["Elemental Earth"], 12, "2d: PLAYERREAGENTBANKSLOTS_CHANGED updates ReagentBank(-3) host")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[7067], 12, "2d: PLAYERREAGENTBANKSLOTS_CHANGED updates ReagentBank(-3) ledger")

	-- PLAYERBANKBAGSLOTS_CHANGED
	bagData[5][1] = { itemID = 8170, stackCount = 6, hyperlink = "|Hitem:8170|h[Rugged Leather]|h", isBound = false }
	fireHostEvent("PLAYERBANKBAGSLOTS_CHANGED")
	Capture.OnEvent(nil, "PLAYERBANKBAGSLOTS_CHANGED")
	eq(app.char.bank["Rugged Leather"], 6, "2e: PLAYERBANKBAGSLOTS_CHANGED updates equipped bank bag host")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[8170], 6, "2e: PLAYERBANKBAGSLOTS_CHANGED updates equipped bank bag ledger")

	-- CRITICAL Wipe Protection: Close bank where Classic -1 still reports 28 slots but all items return nil!
	bankStateCtrl.closedReturnsNil = true
	_G.BankFrame:Hide()
	bagData[0][1].stackCount = 5 -- bag withdraw right before close
	fireHostEvent("BANKFRAME_CLOSED")
	Capture.OnEvent(nil, "BANKFRAME_CLOSED")
	eq(app.atBank, false, "2f: BANKFRAME_CLOSED clears app.atBank")
	eq(Capture._bankOpen, false, "2f: BANKFRAME_CLOSED clears Capture._bankOpen")
	eq(app.char.bags["Peacebloom"], 5, "2f: BANKFRAME_CLOSED still updates bags")
	eq(MerchantMasterLedgerDB.inventory[charKey].bags[2447], 5, "2f: BANKFRAME_CLOSED still updates ledger bags")
	eq(app.char.bank["Silk Cloth"], 8, "2f: BANKFRAME_CLOSED NEVER wipes app.char.bank even when -1 has 28 empty slots")
	eq(app.char.bank["Elemental Earth"], 12, "2f: BANKFRAME_CLOSED preserves ReagentBank items")
	eq(app.char.bank["Rugged Leather"], 6, "2f: BANKFRAME_CLOSED preserves bank bag items")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[4306], 8, "2f: BANKFRAME_CLOSED NEVER wipes DB.inventory.bank[4306]")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[7067], 12, "2f: BANKFRAME_CLOSED NEVER wipes DB.inventory.bank[7067]")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[8170], 6, "2f: BANKFRAME_CLOSED NEVER wipes DB.inventory.bank[8170]")

	-- Also PIM_FRAME_HIDE(Banker) while bank reports 28 empty slots never wipes bank!
	app.atBank = true
	Capture._bankOpen = true
	fireHostEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", _G.Enum.PlayerInteractionType.Banker)
	eq(app.atBank, false, "2g: PIM_FRAME_HIDE(Banker) clears app.atBank")
	eq(app.char.bank["Silk Cloth"], 8, "2g: PIM_FRAME_HIDE(Banker) NEVER wipes app.char.bank")
	eq(MerchantMasterLedgerDB.inventory[charKey].bank[4306], 8, "2g: PIM_FRAME_HIDE(Banker) NEVER wipes DB.inventory.bank")

	-- Defensive hasCharTabs: CharacterBankTab_1 enum exists, C_Bank=nil, 0 slots on CharacterBankTab_1
	-- + AccountBankTab_1..5 Warbank exclusion
	_G.Enum.BagIndex.CharacterBankTab_1 = 12
	_G.Enum.BagIndex.AccountBankTab_1 = 13
	_G.Enum.BagIndex.AccountBankTab_2 = 14
	_G.C_Bank = nil
	bagData[12] = { _slots = 0 }
	bagData[13] = { slots = 98, [1] = { itemID = 2447, stackCount = 99 } }
	local defHostBank = app.getBankContainers()
	local defInvBank = Inventory.GetBankContainerIDs()
	local hasMinus1Host, hasMinus1Inv, hasWarbank = false, false, false
	for _, b in ipairs(defHostBank) do
		if b == -1 then hasMinus1Host = true end
		if b == 13 or b == 14 then hasWarbank = true end
	end
	for _, b in ipairs(defInvBank) do
		if b == -1 then hasMinus1Inv = true end
		if b == 13 or b == 14 then hasWarbank = true end
	end
	check(hasMinus1Host and hasMinus1Inv, "2h: defensive hasCharTabs falls back to Classic -1 when CharacterBankTab_1 has 0 slots and no C_Bank")
	check(not hasWarbank, "2h: Warbank AccountBankTab_* strictly excluded from bank containers")
end

---------------------------------------------------------------------------------------------------
-- 3. Equipped Gear, AH Lots (HasNewMail()==false Pruning) & Guild Bank Per-Tab + Cross-Economy
---------------------------------------------------------------------------------------------------
do
	resetAllState({ playerName = "GearGuild" })
	local charKey = app.charKey
	ns.ITEM_NAMES_BY_ID[19019] = "Thunderfury"
	ns.ITEM_IDS_BY_NAME["Thunderfury"] = 19019
	ns.ITEM_NAMES_BY_ID[2447] = "Peacebloom"
	ns.ITEM_IDS_BY_NAME["Peacebloom"] = 2447
	ns.ITEM_NAMES_BY_ID[4306] = "Silk Cloth"
	ns.ITEM_IDS_BY_NAME["Silk Cloth"] = 4306
	ns.ITEM_NAMES_BY_ID[2450] = "Briarthorn"
	ns.ITEM_IDS_BY_NAME["Briarthorn"] = 2450

	-- Equipped gear fallback via GetInventoryItemID when link is nil
	local gearMock = { [16] = { id = 19019, link = nil } }
	_G.GetInventoryItemID = function(u, s) return (u == "player" and gearMock[s]) and gearMock[s].id or nil end
	_G.GetInventoryItemLink = function(u, s) return (u == "player" and gearMock[s]) and gearMock[s].link or nil end
	fireHostEvent("PLAYER_EQUIPMENT_CHANGED", 16)
	Capture.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 16)
	eq(app.char.gear["Thunderfury"], 1, "3a: scanGear resolves unlinked gear via GetInventoryItemID + ns.ItemName")
	eq(app._gearItemIDs[19019], 1, "3a: _gearItemIDs tracks ID 19019")
	eq(MerchantMasterLedgerDB.inventory[charKey].gear[19019], 1, "3a: Ledger gear records ID 19019")

	-- UNIT_INVENTORY_CHANGED('player') skips when signature is unchanged, rescans when changed
	local gearScanCounter = 0
	local origScanGear = app.scanGear
	app._gearTestSeen = nil
	fireHostEvent("UNIT_INVENTORY_CHANGED", "player")
	-- Mutate slot 17 and fire UNIT_INVENTORY_CHANGED
	ns.ITEM_NAMES_BY_ID[18803] = "Finkle's Lava Dredger"
	gearMock[17] = { id = 18803, link = nil }
	fireHostEvent("UNIT_INVENTORY_CHANGED", "player")
	eq(app.char.gear["Finkle's Lava Dredger"], 1, "3a: UNIT_INVENTORY_CHANGED rescans when equipped signature changes")
	check(origScanGear ~= nil, "3a: scanGear exists")

	-- OWNED_AUCTIONS_UPDATED pruning when HasNewMail() == false even if visitedMailboxThisSession == false
	local nowTs = Store.Now()
	Store.PostLot(charKey, "Normal-Horde", 2447, 5, 200, 10, nowTs - 300, "Peacebloom", 7701)
	eq(#Store.Lots(charKey, 2447), 1, "3b: lot 7701 seeded")
	Capture.visitedMailboxThisSession = false
	_G.AuctionHouseFrame:Show()
	_G.C_AuctionHouse.GetNumOwnedAuctions = function() return 0 end
	_G.HasNewMail = function() return true end
	Capture.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
	eq(#Store.Lots(charKey, 2447), 1, "3b: HasNewMail()==true blocks lot pruning")

	_G.HasNewMail = function() return false end
	Capture.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
	eq(#Store.Lots(charKey, 2447), 0, "3b: HasNewMail()==false allows OWNED_AUCTIONS_UPDATED pruning without mailbox visit")
	_G.AuctionHouseFrame:Hide()

	-- Guild Bank per-tab preservation + cross-economy isolation + GUILDBANK_UPDATE_MONEY / GUILDBANKFRAME_CLOSED
	local gbState = {
		guild = "Baron Guild",
		numTabs = 3,
		activeTab = 2,
		money = 50000,
		tabs = {
			[1] = {},
			[2] = { [1] = { count = 20, link = "|Hitem:2447|h[Peacebloom]|h" } },
			[3] = {},
		},
	}
	_G.GetGuildInfo = function() return gbState.guild end
	_G.GetNumGuildBankTabs = function() return gbState.numTabs end
	_G.GetCurrentGuildBankTab = function() return gbState.activeTab end
	_G.GetGuildBankMoney = function() return gbState.money end
	_G.GetGuildBankItemInfo = function(tab, slot)
		local s = gbState.tabs[tab] and gbState.tabs[tab][slot]
		if s then return 134400, s.count end
		return nil
	end
	_G.GetGuildBankItemLink = function(tab, slot)
		local s = gbState.tabs[tab] and gbState.tabs[tab][slot]
		return s and s.link or nil
	end

	-- Open Guild Bank on Tab 2
	Capture.OnEvent(nil, "GUILDBANKFRAME_OPENED")
	local nhGuild = MerchantMasterLedgerDB.guildInventory["Normal-Horde:Baron Guild"]
	check(nhGuild ~= nil, "3c: guildInventory keyed by econ..':'..guild")
	eq(nhGuild.tabs[2][2447], 20, "3c: Tab 2 Peacebloom=20 captured")
	eq(nhGuild.tabItems[2447], 20, "3c: tabItems[2447]=20")
	eq(nhGuild.gold, 50000, "3c: Guild bank money=50000 captured")

	-- Switch to Tab 1 where client unloaded Tab 2 (returns nil!) -> Tab 2 MUST be preserved
	gbState.activeTab = 1
	gbState.tabs[2] = {}
	gbState.tabs[1] = { [1] = { count = 15, link = "|Hitem:4306|h[Silk Cloth]|h" } }
	Capture.OnEvent(nil, "GUILDBANKBAGSLOTS_CHANGED")
	nhGuild = MerchantMasterLedgerDB.guildInventory["Normal-Horde:Baron Guild"]
	eq(nhGuild.tabs[1][4306], 15, "3c: Tab 1 Silk Cloth=15 captured")
	eq(nhGuild.tabs[2][2447], 20, "3c: Opening/scanning Tab 1 NEVER wipes cached Tab 2")
	eq(nhGuild.tabItems[2447], 20, "3c: Recomputed tabItems keeps Tab 2 Peacebloom=20")
	eq(nhGuild.tabItems[4306], 15, "3c: Recomputed tabItems includes Tab 1 Silk Cloth=15")

	-- GUILDBANK_UPDATE_MONEY updates money without wiping tabs
	gbState.money = 75000
	Capture.OnEvent(nil, "GUILDBANK_UPDATE_MONEY")
	nhGuild = MerchantMasterLedgerDB.guildInventory["Normal-Horde:Baron Guild"]
	eq(nhGuild.gold, 75000, "3c: GUILDBANK_UPDATE_MONEY updates gold")
	eq(nhGuild.tabs[2][2447], 20, "3c: GUILDBANK_UPDATE_MONEY preserves cached tabs")

	-- GUILDBANKFRAME_CLOSED cancels any queued guild bank slot scan timer instead of wiping items/gold
	local queuedGb = {}
	local savedGbTimer = _G.C_Timer
	_G.C_Timer = { After = function(_, fn) queuedGb[#queuedGb + 1] = fn end }
	gbState.tabs[1] = { [1] = { count = 15, link = "|Hitem:4306|h[Silk Cloth]|h" } }
	gbState.tabs[2] = { [1] = { count = 20, link = "|Hitem:2447|h[Peacebloom]|h" } }
	gbState.money = 75000
	Capture.OnEvent(nil, "GUILDBANKFRAME_OPENED")
	Capture.OnEvent(nil, "GUILDBANKBAGSLOTS_CHANGED")
	check(#queuedGb == 1, "3c-race: GUILDBANKBAGSLOTS_CHANGED queues deferred guild bank scan")
	gbState.tabs[1] = {}
	gbState.tabs[2] = {}
	gbState.money = 0
	Capture.OnEvent(nil, "GUILDBANKFRAME_CLOSED")
	for _, fn in ipairs(queuedGb) do fn() end
	_G.C_Timer = savedGbTimer
	nhGuild = MerchantMasterLedgerDB.guildInventory["Normal-Horde:Baron Guild"]
	eq(nhGuild.tabs[1][4306], 15, "3c-race: stale post-close guild bank timer does NOT wipe Tab 1")
	eq(nhGuild.tabs[2][2447], 20, "3c-race: stale post-close guild bank timer does NOT wipe Tab 2")
	eq(nhGuild.gold, 75000, "3c-race: stale post-close guild bank timer does NOT wipe guild gold")
	Capture.OnEvent(nil, "GUILDBANK_UPDATE_MONEY")
	eq(MerchantMasterLedgerDB.guildInventory["Normal-Horde:Baron Guild"].gold, 75000,
		"3c-race: closed-frame GUILDBANK_UPDATE_MONEY does NOT overwrite guild gold with 0")

	-- Switch economy to Hardcore-Alliance with the SAME guild name -> isolated key
	_G.UnitFactionGroup = function() return "Alliance" end
	_G.C_GameRules = {
		IsGameRuleActive = function(rule) return rule == 1 end, -- HardcoreRuleset
	}
	gbState.activeTab = 1
	gbState.money = 12000
	gbState.tabs[1] = { [1] = { count = 8, link = "|Hitem:2450|h[Briarthorn]|h" } }
	Capture.OnEvent(nil, "GUILDBANKFRAME_OPENED")
	local hcGuild = MerchantMasterLedgerDB.guildInventory["Hardcore-Alliance:Baron Guild"]
	check(hcGuild ~= nil, "3d: Hardcore-Alliance:Baron Guild stored separately")
	eq(hcGuild.tabItems[2450], 8, "3d: Hardcore-Alliance guild has Briarthorn=8")
	eq(hcGuild.tabItems[2447], nil, "3d: Hardcore-Alliance guild does not leak Normal-Horde items")
	eq(nhGuild.tabItems[2447], 20, "3d: Normal-Horde:Baron Guild untouched by Hardcore-Alliance guild")
	eq(Inventory.GetItemBreakdown(2447, "Normal-Horde").guild, 20, "3d: GetItemBreakdown filters guild by economy")
	eq(Inventory.GetItemBreakdown(2447, "Hardcore-Alliance").guild, 0, "3d: Hardcore-Alliance sees 0 Peacebloom in guild")
	local nhCtx = Inventory.PrepareBreakdownContext("Normal-Horde")
	eq(Inventory.GetItemBreakdown(2447, "Hardcore-Alliance", nhCtx).guild, 0,
		"3d: GetItemBreakdown ignores breakdown ctx with mismatched econFilter")
	_G.C_GameRules = { IsGameRuleActive = function() return false end }
end

---------------------------------------------------------------------------------------------------
-- 4. Mailbox Snapshots (<1s, >50 Pagination, Sticky Empty, Empty Subject, Retrieving, 16-slot, COD, MailHelper)
---------------------------------------------------------------------------------------------------
do
	resetAllState({ playerName = "MailTester" })
	local charKey = app.charKey
	local econ = "Normal-Horde"
	ns.ITEM_NAMES_BY_ID[2447] = "Peacebloom"
	ns.ITEM_IDS_BY_NAME["Peacebloom"] = 2447
	ns.ITEM_NAMES_BY_ID[4306] = "Silk Cloth"
	ns.ITEM_IDS_BY_NAME["Silk Cloth"] = 4306
	ns.ITEM_NAMES_BY_ID[765] = "Silverleaf"
	ns.ITEM_IDS_BY_NAME["Silverleaf"] = 765

	-- Helper to drive mock inbox
	local inboxState = {
		count = 0,
		total = 0,
		mails = {}, -- [idx] = { sender, subject, money, cod, hasItem, invType, atts = { [slot] = { name, id, tex, qty, link } } }
	}
	_G.GetInboxNumItems = function() return inboxState.count, inboxState.total end
	_G.GetInboxHeaderInfo = function(idx)
		local m = inboxState.mails[idx]
		if not m then return nil end
		return 134400, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 30, m.hasItem, false, false
	end
	_G.GetInboxInvoiceInfo = function(idx)
		local m = inboxState.mails[idx]
		return m and m.invType or nil
	end
	_G.GetInboxItem = function(idx, slot)
		local m = inboxState.mails[idx]
		local a = m and m.atts and m.atts[slot]
		if not a then return nil end
		return a.name, a.id, a.tex or 134400, a.qty, 1, true
	end
	_G.GetInboxItemLink = function(idx, slot)
		local m = inboxState.mails[idx]
		local a = m and m.atts and m.atts[slot]
		return a and a.link or nil
	end

	-- 4a) Normal open + 16-slot attachment + COD exclusion + empty subject "" accepted (only nil aborted)
	inboxState.count = 3
	inboxState.total = 3
	inboxState.mails = {
		[1] = {
			sender = "FriendlyAlt", subject = "", money = 5000, cod = 0, hasItem = 1,
			atts = {
				[16] = { name = "Peacebloom", id = 2447, qty = 6, link = "|Hitem:2447|h[Peacebloom]|h" },
			},
		},
		[2] = {
			sender = "CodSeller", subject = "Pay me", money = 0, cod = 999, hasItem = 1,
			atts = {
				[1] = { name = "Silk Cloth", id = 4306, qty = 9, link = "|Hitem:4306|h[Silk Cloth]|h" },
			},
		},
		[3] = {
			sender = "Auction House", subject = "Auction successful: Peacebloom", money = 1200, cod = 0, hasItem = 0, invType = "seller",
			atts = {},
		},
	}
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	fireHostEvent("MAIL_INBOX_UPDATE")
	Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
	eq(app.char.mail["Peacebloom"], 6, "4a: 16-slot attachment and empty subject '' accepted")
	eq(app.char.mail["Silk Cloth"], nil, "4a: COD mail attachment excluded from ownership snapshot")
	eq(MerchantMasterLedgerDB.inventory[charKey].mail[2447], 6, "4a: Ledger mail[2447]=6")
	eq(MerchantMasterLedgerDB.inventory[charKey].mailGold, 5000, "4a: Non-AH player mailGold=5000 (AH seller 1200 excluded)")

	-- Subject == nil aborts both readMailboxOwnership and ScanMailboxSnapshot
	inboxState.mails[1].subject = nil
	eq(app.readMailboxOwnership(false, false), nil, "4b: subject==nil aborts readMailboxOwnership")
	eq(Capture.ScanMailboxSnapshot(false), nil, "4b: subject==nil aborts ScanMailboxSnapshot")
	inboxState.mails[1].subject = ""

	-- 4c) 'Retrieving data' rejection without corrupting prior snapshot
	inboxState.mails[1].subject = "Retrieving data"
	inboxState.mails[1].atts[16].name = "Retrieving data"
	inboxState.mails[1].atts[16].link = nil
	inboxState.mails[1].atts[16].id = nil
	eq(app.readMailboxOwnership(false, false), nil, "4c: Retrieving data rejected by readMailboxOwnership")
	eq(Capture.ScanMailboxSnapshot(false), nil, "4c: Retrieving data rejected by ScanMailboxSnapshot")
	eq(app.char.mail["Peacebloom"], 6, "4c: Retrieving data rejection preserves prior app.char.mail")
	eq(MerchantMasterLedgerDB.inventory[charKey].mail[2447], 6, "4c: Retrieving data rejection preserves prior ledger mail")

	-- Restore slot 1 valid, close mailbox
	inboxState.mails[1].subject = "Normal Mail"
	inboxState.mails[1].atts[16] = { name = "Peacebloom", id = 2447, qty = 6, link = "|Hitem:2447|h[Peacebloom]|h" }
	fireHostEvent("MAIL_CLOSED")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	_G.MailFrame:Hide()

	-- 4d) < 1s Quick open & close with NON-immediate timer queue:
	--   (i) MAIL_SHOW coalesces a 1s scan without frame-0 hitch; <1s MAIL_CLOSED flushes snapshot
	--   (ii) If WoW detaches inbox (0, 0) right on MAIL_CLOSED without _mailObservedEmpty, NEVER wipe mail!
	--   (iii) Unconfirmed AutoLootMailItem + MAIL_CLOSED preserves prior snapshot; confirmed take + <1s MAIL_CLOSED commits
	local queuedTimers = {}
	_G.C_Timer = {
		After = function(delay, fn) queuedTimers[#queuedTimers + 1] = { delay = delay, fn = fn } end,
		NewTimer = function(_, _) return { Cancel = function() end } end,
	}
	inboxState.count = 2
	inboxState.total = 2
	inboxState.mails = {
		[1] = { sender = "Alt", subject = "A", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Peacebloom", id = 2447, qty = 5, link = "|Hitem:2447|h[Peacebloom]|h" } } },
		[2] = { sender = "Alt", subject = "B", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Silk Cloth", id = 4306, qty = 3, link = "|Hitem:4306|h[Silk Cloth]|h" } } },
	}
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	check(#queuedTimers > 0, "4d(i): MAIL_SHOW coalesces 1s scan via C_Timer.After (no frame-0 hitch)")
	check(app.mailboxScanPending ~= nil and not app.mailboxScanPending.actionPending, "4d(i): MAIL_SHOW sets non-action pending scan")
	-- Close <1s BEFORE queuedTimers drains -> MAIL_CLOSED flushes snapshot
	fireHostEvent("MAIL_CLOSED")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	_G.MailFrame:Hide()
	eq(app.char.mail["Peacebloom"], 5, "4d(i): <1s MAIL_CLOSED flush updates Peacebloom=5")
	eq(app.char.mail["Silk Cloth"], 3, "4d(i): <1s MAIL_CLOSED flush updates Silk Cloth=3")
	eq(MerchantMasterLedgerDB.inventory[charKey].mail[2447], 5, "4d(i): <1s MAIL_CLOSED syncs ledger Peacebloom=5")
	eq(MerchantMasterLedgerDB.inventory[charKey].mail[4306], 3, "4d(i): <1s MAIL_CLOSED syncs ledger Silk Cloth=3")

	-- Reopen, receive MAIL_INBOX_UPDATE (inboxReady=true), then WoW detaches inbox (0,0) right at MAIL_CLOSED
	queuedTimers = {}
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	fireHostEvent("MAIL_INBOX_UPDATE")
	Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
	inboxState.count = 0
	inboxState.total = 0
	inboxState.mails = {}
	-- Note: NO MAIL_INBOX_UPDATE fired for (0,0), so Capture._mailObservedEmpty is nil!
	eq(Capture._mailObservedEmpty, nil, "4d(ii): _mailObservedEmpty is nil while non-empty")
	fireHostEvent("MAIL_CLOSED")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	_G.MailFrame:Hide()
	eq(app.char.mail["Peacebloom"], 5, "4d(ii): <1s MAIL_CLOSED with detached (0,0) does NOT wipe app.char.mail")
	eq(MerchantMasterLedgerDB.inventory[charKey].mail[2447], 5, "4d(ii): <1s MAIL_CLOSED with detached (0,0) does NOT wipe ledger mail")

	-- Unconfirmed AutoLootMailItem + immediate MAIL_CLOSED (no MAIL_INBOX_UPDATE) MUST NOT overwrite prior snapshot
	queuedTimers = {}
	inboxState.count = 2
	inboxState.total = 2
	inboxState.mails = {
		[1] = { sender = "Alt", subject = "A", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Peacebloom", id = 2447, qty = 5, link = "|Hitem:2447|h[Peacebloom]|h" } } },
		[2] = { sender = "Alt", subject = "B", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Silk Cloth", id = 4306, qty = 3, link = "|Hitem:4306|h[Silk Cloth]|h" } } },
	}
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	_G.AutoLootMailItem(1)
	check(app.mailboxScanPending ~= nil and app.mailboxScanPending.actionPending == true and not app.mailboxScanPending.inboxReady,
		"4d(iii): unconfirmed AutoLootMailItem sets actionPending=true, inboxReady=false")
	inboxState.count = 1
	inboxState.total = 1
	inboxState.mails = {
		[1] = { sender = "Alt", subject = "B", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Silk Cloth", id = 4306, qty = 3, link = "|Hitem:4306|h[Silk Cloth]|h" } } },
	}
	fireHostEvent("MAIL_CLOSED")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	_G.MailFrame:Hide()
	eq(app.char.mail["Peacebloom"], 5, "4d(iii): unconfirmed AutoLootMailItem + MAIL_CLOSED preserves prior snapshot")

	-- Now reopen, run TakeInboxItem + AutoLootMailItem, confirm via MAIL_INBOX_UPDATE (inboxReady=true), and close <1s
	queuedTimers = {}
	inboxState.count = 2
	inboxState.total = 2
	inboxState.mails = {
		[1] = { sender = "Alt", subject = "A", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Peacebloom", id = 2447, qty = 5, link = "|Hitem:2447|h[Peacebloom]|h" } } },
		[2] = { sender = "Alt", subject = "B", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Silk Cloth", id = 4306, qty = 3, link = "|Hitem:4306|h[Silk Cloth]|h" } } },
	}
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	_G.TakeInboxItem(1, 1)
	check(app.mailboxScanPending ~= nil and app.mailboxScanPending.actionPending == true, "4d(iii): TakeInboxItem queues mailbox rescan")
	_G.AutoLootMailItem(1)
	-- Server removed slot 1; slot 2 remains and MAIL_INBOX_UPDATE confirms the take
	inboxState.count = 1
	inboxState.total = 1
	inboxState.mails = {
		[1] = { sender = "Alt", subject = "B", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Silk Cloth", id = 4306, qty = 3, link = "|Hitem:4306|h[Silk Cloth]|h" } } },
	}
	fireHostEvent("MAIL_INBOX_UPDATE")
	Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
	check(app.mailboxScanPending ~= nil and app.mailboxScanPending.inboxReady == true, "4d(iii): MAIL_INBOX_UPDATE sets inboxReady=true")
	fireHostEvent("MAIL_CLOSED")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	_G.MailFrame:Hide()
	eq(app.char.mail["Peacebloom"], nil, "4d(iii): <1s close post-confirmed TakeInboxItem removes looted Peacebloom")
	eq(app.char.mail["Silk Cloth"], 3, "4d(iii): <1s close post-confirmed TakeInboxItem keeps remaining Silk Cloth=3")
	eq(MerchantMasterLedgerDB.inventory[charKey].mail[2447], nil, "4d(iii): Ledger clears looted Peacebloom after confirmed take + close")
	eq(MerchantMasterLedgerDB.inventory[charKey].mail[4306], 3, "4d(iii): Ledger synced after <1s post-confirmed TakeInboxItem close")

	-- Restore immediate C_Timer.After
	_G.C_Timer = {
		After = function(_, fn) if type(fn) == "function" then fn() end end,
		NewTimer = function(_, _) return { Cancel = function() end } end,
	}

	-- 4e) > 50 inbox pagination (visibleInbox=50, totalInbox=120) preserves unseen inTransitMail items & gold behind slot 50
	local nowTs = Store.Now()
	Inventory.RecordInTransitMail(charKey, { { itemID = 4306, qty = 12 } }, 50000, nowTs - 120, "SenderAlt", econ)
	Inventory.RecordInTransitMail(charKey, { { itemID = 2447, qty = 4 } }, 0, nowTs - 600, "Auction House", econ)
	inboxState.count = 50
	inboxState.total = 120
	inboxState.mails = {}
	for i = 1, 50 do
		inboxState.mails[i] = {
			sender = "Other", subject = "Silverleaf #" .. i, money = 0, cod = 0, hasItem = 1,
			atts = { [1] = { name = "Silverleaf", id = 765, qty = 1, link = "|Hitem:765|h[Silverleaf]|h" } },
		}
	end
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	local pagSnap = Capture.ScanMailboxSnapshot(false)
	check(pagSnap and pagSnap.paginated == true and pagSnap.visibleInbox == 50 and pagSnap.totalInbox == 120,
		"4e: >50 inbox marks paginated=true, visibleInbox=50, totalInbox=120")
	local bd4306 = Inventory.GetItemBreakdown(4306, econ)
	eq(bd4306.inTransit, 12, "4e: >50 pagination preserves unseen inTransitMail items (Silk Cloth=12)")
	local transitGoldSum = 0
	for _, te in ipairs(MerchantMasterLedgerDB.inTransitMail or {}) do
		if te.toChar == charKey and te.fromChar ~= "Auction House" then
			transitGoldSum = transitGoldSum + (tonumber(te.money) or 0)
		end
	end
	eq(transitGoldSum, 50000, "4e: >50 pagination preserves unseen inTransitMail gold (50000c)")
	eq(Inventory.GetItemBreakdown(2447, econ).inTransit, 4, "4e: >50 pagination preserves AH transit")
	fireHostEvent("MAIL_CLOSED")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	_G.MailFrame:Hide()

	-- 4f) Sticky _mailObservedEmpty reset on MAIL_SHOW / non-empty MAIL_INBOX_UPDATE,
	--     and MAIL_CLOSED preserving <1h AH purchases (ReceiveTransitMail instead of ClearInTransitForChar)
	inboxState.count = 0
	inboxState.total = 0
	inboxState.mails = {}
	Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
	eq(Capture._mailObservedEmpty, true, "4f: empty (0,0) MAIL_INBOX_UPDATE sets _mailObservedEmpty=true")
	-- Non-empty MAIL_INBOX_UPDATE resets it
	inboxState.count = 1
	inboxState.total = 1
	inboxState.mails = { [1] = { sender = "Alt", subject = "Hi", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Silverleaf", id = 765, qty = 2, link = "|Hitem:765|h[Silverleaf]|h" } } } }
	Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
	eq(Capture._mailObservedEmpty, nil, "4f: non-empty MAIL_INBOX_UPDATE resets _mailObservedEmpty")

	-- Observe empty again, then open with new mail via MAIL_SHOW -> resets _mailObservedEmpty
	inboxState.count = 0; inboxState.total = 0; inboxState.mails = {}
	Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
	eq(Capture._mailObservedEmpty, true, "4f: _mailObservedEmpty set true again on (0,0)")
	inboxState.count = 1; inboxState.total = 1
	inboxState.mails = { [1] = { sender = "Alt", subject = "Arrived", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Silverleaf", id = 765, qty = 2, link = "|Hitem:765|h[Silverleaf]|h" } } } }
	Capture.OnEvent(nil, "MAIL_SHOW")
	eq(Capture._mailObservedEmpty, nil, "4f: MAIL_SHOW resets sticky _mailObservedEmpty")

	-- Now observe genuine empty inbox on close: player transit retired, <1h AH purchase preserved!
	inboxState.count = 0; inboxState.total = 0; inboxState.mails = {}
	Capture.OnEvent(nil, "MAIL_INBOX_UPDATE")
	eq(Capture._mailObservedEmpty, true, "4f: genuine empty inbox sets _mailObservedEmpty=true")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	eq(Capture._mailObservedEmpty, nil, "4f: MAIL_CLOSED consumes _mailObservedEmpty")
	eq(Inventory.GetItemBreakdown(4306, econ).inTransit, 0, "4f: genuine empty MAIL_CLOSED retires player transit")
	eq(Inventory.GetItemBreakdown(2447, econ).inTransit, 4, "4f: genuine empty MAIL_CLOSED preserves <1h AH purchase transit")

	-- 4g) MailHelper Collect All snapshot commit + deferred bag resync
	local bagScanData = {
		[0] = { slots = 16, [1] = { itemID = 765, stackCount = 2, hyperlink = "|Hitem:765|h[Silverleaf]|h", isBound = false } },
	}
	makeBagsMock(bagScanData)
	inboxState.count = 1; inboxState.total = 1
	inboxState.mails = {
		[1] = { sender = "Alt", subject = "Batch", money = 0, cod = 0, hasItem = 1, atts = { [1] = { name = "Peacebloom", id = 2447, qty = 10, link = "|Hitem:2447|h[Peacebloom]|h" } } },
	}
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	MH.OnEvent(nil, "MAIL_SHOW")
	local mhTimers = {}
	_G.C_Timer = {
		After = function(_, fn) if type(fn) == "function" then mhTimers[#mhTimers + 1] = fn end end,
		NewTimer = function(_, _) return { Cancel = function() end } end,
	}
	local started = MH.Start("all")
	check(started == true or MH.IsActive(), "4g: MailHelper.Start('all') activates batch loot")
	-- Simulate bag change during active MailHelper collection -> deferred, not scanned mid-loot!
	bagScanData[0][2] = { itemID = 2447, stackCount = 10, hyperlink = "|Hitem:2447|h[Peacebloom]|h", isBound = false }
	fireHostEvent("BAG_UPDATE_DELAYED")
	Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
	check(Capture._deferredBagScan == true, "4g: Capture defers bag scan while MailHelper is active")
	check(app._deferredBagResyncAfterMail == true, "4g: host defers bag resync while MailHelper is active")
	-- Loot completes; MailHelper stops and commits final mailbox snapshot + flushes deferred bag resync
	_G.C_Timer = {
		After = function(_, fn) if type(fn) == "function" then fn() end end,
		NewTimer = function(_, _) return { Cancel = function() end } end,
	}
	inboxState.count = 0; inboxState.total = 0; inboxState.mails = {}
	MH.Stop("done")
	eq(Capture._deferredBagScan, nil, "4g: MailHelper.Stop flushes Capture._deferredBagScan")
	eq(app._deferredBagResyncAfterMail, nil, "4g: MailHelper.Stop flushes host._deferredBagResyncAfterMail")
	eq(app.char.bags["Peacebloom"], 10, "4g: deferred bag resync updates host bags after Collect All")
	eq(MerchantMasterLedgerDB.inventory[charKey].bags[2447], 10, "4g: deferred bag resync updates ledger bags after Collect All")
	eq(app.char.mail["Peacebloom"], nil, "4g: MailHelper Stop settled scan clears looted mailbox item")
	MH.OnEvent(nil, "MAIL_CLOSED")
	fireHostEvent("MAIL_CLOSED")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	_G.MailFrame:Hide()
end

---------------------------------------------------------------------------------------------------
-- 5. Unregistered Characters (mailPresets = {} completely empty!)
---------------------------------------------------------------------------------------------------
do
	resetAllState({ playerName = "MainSender", money = 50000 })
	local mainKey = app.charKey
	local econ = "Normal-Horde"
	eq(next(MerchantMasterDB.mailPresets), nil, "5: mailPresets is completely empty")

	ns.ITEM_NAMES_BY_ID[2447] = "Peacebloom"
	ns.ITEM_IDS_BY_NAME["Peacebloom"] = 2447
	ns.ITEM_NAMES_BY_ID[4306] = "Silk Cloth"
	ns.ITEM_IDS_BY_NAME["Silk Cloth"] = 4306
	ns.ITEM_NAMES_BY_ID[2450] = "Briarthorn"
	ns.ITEM_IDS_BY_NAME["Briarthorn"] = 2450
	ns.ITEM_NAMES_BY_ID[2453] = "Bruiseweed"
	ns.ITEM_IDS_BY_NAME["Bruiseweed"] = 2453
	ns.ITEM_NAMES_BY_ID[765] = "Silverleaf"
	ns.ITEM_IDS_BY_NAME["Silverleaf"] = 765

	-- Price source for Model.Compute('portfolio')
	hostEnv.loadSyntheticSnapshots({
		econ = econ,
		items = {
			[2447] = { minBuyout = 100, marketValue = 100, historical = 100 },
			[4306] = { minBuyout = 200, marketValue = 200, historical = 200 },
			[2450] = { minBuyout = 300, marketValue = 300, historical = 300 },
		},
	})

	-- 5a) Logged-in unregistered Char A + logged-in unregistered Bank Alt ("Aldric Stone")
	local bankAltKey = econ .. "-Forever-Aldric Stone"
	MerchantMasterDB.chars[bankAltKey] = {
		name = "Aldric Stone",
		firstName = "Aldric",
		guid = "Player-16001-9002",
		realm = "Forever",
		faction = "Horde",
		economy = econ,
		money = 20000,
		bags = { ["Peacebloom"] = 2 },
		bank = { ["Peacebloom"] = 8 },
		mail = { ["Peacebloom"] = 3 },
	}
	MerchantMasterLedgerDB.inventory[bankAltKey] = {
		econ = econ,
		faction = "Horde",
		updatedAt = Store.Now(),
		bankAt = Store.Now(),
		mailAt = Store.Now(),
		bags = { [2447] = 2 },
		bank = { [2447] = 8 },
		mail = { [2447] = 3 },
		gear = {},
		boundBags = {},
		boundBank = {},
	}
	-- Also main has 4 Peacebloom in bags + 1 in bank
	local mainBagData = {
		[0] = { slots = 16, [1] = { itemID = 2447, stackCount = 4, hyperlink = "|Hitem:2447|h[Peacebloom]|h", isBound = false } },
	}
	makeBagsMock(mainBagData)
	fireHostEvent("BAG_UPDATE_DELAYED")
	Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
	app.char.bank = app.char.bank or {}
	app.char.bank["Peacebloom"] = 1
	MerchantMasterLedgerDB.inventory[mainKey].bank[2447] = 1
	app.ownershipRev = (app.ownershipRev or 0) + 1

	-- Check all consumers with mailPresets == {}
	local bdAll = Inventory.GetItemBreakdown(2447, econ)
	eq(bdAll.bags, 6, "5a: GetItemBreakdown sums bags (4+2=6) with mailPresets={}")
	eq(bdAll.bank, 9, "5a: GetItemBreakdown sums bank (1+8=9) with mailPresets={}")
	eq(bdAll.mail, 3, "5a: GetItemBreakdown sums mail (3) with mailPresets={}")
	eq(bdAll.total, 18, "5a: GetItemBreakdown total=18 with mailPresets={}")

	local allItems = Inventory.GetAllItems({ econ = econ })
	local found2447 = nil
	for _, r in ipairs(allItems) do if r.itemID == 2447 then found2447 = r end end
	check(found2447 and found2447.total == 18, "5a: GetAllItems finds Peacebloom total=18 with mailPresets={}")

	local spQty, spDetails = StockModel.ResolveInventoryBreakdown(2447, econ)
	eq(spQty, 18, "5a: StockPortfolioModel counts 18 with mailPresets={}")
	eq(spDetails.bank, 9, "5a: StockPortfolioModel bank=9")

	-- Tooltips rendering with mailPresets == {}
	MerchantMasterDB.ttEnabled = true
	MerchantMasterDB.anTooltips = true
	MerchantMasterDB.anTooltipInventory = true
	MerchantMasterDB.ttInvByChar = true
	if ns.TooltipPrefs and ns.TooltipPrefs.InvalidateAll then ns.TooltipPrefs.InvalidateAll() end
	Tooltips.InvalidateAll()
	local tip = hostEnv.makeWidget("GameTooltip", "SnapTestTip", _G.UIParent)
	tip.GetItem = function() return "Peacebloom", "|Hitem:2447|h[Peacebloom]|h" end
	tip.GetOwner = function() return nil end
	tip:Show()
	local tipOk = Tooltips.OnTooltipItem(tip, 2447, 1)
	check(tipOk == true, "5a: Tooltips.OnTooltipItem returns true")
	local tipText = table.concat(tip._lines or {}, "\n")
	check(tipText:find("18 total", 1, true) ~= nil, "5a: Tooltips renders '18 total' with mailPresets={}")
	check(tipText:find("Aldric Stone", 1, true) ~= nil, "5a: Tooltips lists unregistered alt 'Aldric Stone'")

	local function getAltCountViaCrate(bagTbl, targetItemName)
		local origTipInfo = _G.C_TooltipInfo
		local prevSlot5 = bagTbl[0] and bagTbl[0][5]
		bagTbl[0] = bagTbl[0] or { slots = 16 }
		bagTbl[0][5] = {
			itemID = 248682, stackCount = 1, iconFileID = 236994,
			hyperlink = "|cff1eff00|Hitem:248682::::::::20:::::|h[Waylaid Crate: Apprentice Herbs]|h|r",
			isBound = false,
		}
		_G.C_TooltipInfo = {
			GetBagItem = function(b, s)
				if b == 0 and s == 5 then
					return {
						lines = {
							{ leftText = "Waylaid Crate: Apprentice Herbs" },
							{ leftText = "Use: Fill the crate with any bundle from the following list:\n- 20 " .. targetItemName },
						},
					}
				end
			end,
		}
		app.bagsDirty = true
		app.bagCountsDirty = true
		app.cachedBagCrates = nil
		app.panel:Show()
		app.setTab("bags")
		local rows = app.ui and app.ui.bagBox and app.ui.bagBox._dp and app.ui.bagBox._dp:GetCollection() or {}
		local foundAlt = 0
		for _, r in ipairs(rows) do
			if type(r.text) == "string" and r.text:find(targetItemName, 1, true) then
				local n = r.text:match("(%d+) on alts")
				if n then foundAlt = tonumber(n) or 0 end
			end
		end
		app.panel:Hide()
		bagTbl[0][5] = prevSlot5
		_G.C_TooltipInfo = origTipInfo
		app.bagsDirty = true
		app.bagCountsDirty = true
		app.cachedBagCrates = nil
		return foundAlt
	end

	-- MerchantMaster.lua ownedCounts / ownedCountsByID / altCount / getItemOwnershipBreakdown
	MerchantMasterDB.includeAlts = true
	app.ownershipRev = (app.ownershipRev or 0) + 1
	eq(_G.MerchantMasterAPI.GetOwnedCounts()["Peacebloom"], 18, "5a: ownedCounts() includes unregistered alt (18) when includeAlts=true")
	eq(_G.MerchantMasterAPI.GetOwnedCountsByID()[2447], 18, "5a: ownedCountsByID()[2447] == 18")
	eq(getAltCountViaCrate(mainBagData, "Peacebloom"), 13, "5a: altCount('Peacebloom') == 13 (2+8+3)")
	local ownBd = app.getItemOwnershipBreakdown(2447, "Peacebloom")
	eq(ownBd.bags, 4, "5a: breakdown bags=4")
	eq(ownBd.bank, 1, "5a: breakdown bank=1")
	eq(#ownBd.alts, 3, "5a: breakdown lists 3 alt locations (Bags, Bank, Mail)")

	-- Model.Compute('portfolio') counts unregistered chars
	local port = Model.Compute("portfolio", { econ = econ, period = "all" })
	check(port and port.latestItems >= 1800, "5a: Model.Compute('portfolio') values Peacebloom across unregistered chars")

	-- 5b) Mailing from Char A to unregistered previously-logged-in Char B ('Aldric Stone')
	--     vs ambiguous 'The' ('The Banker' + 'The Endboss') vs stranger 'Normal' / 'PvP'
	MerchantMasterDB.chars[econ .. "-Forever-The Banker"] = { name = "The Banker", economy = econ, faction = "Horde", realm = "Forever" }
	MerchantMasterDB.chars[econ .. "-Forever-The Endboss"] = { name = "The Endboss", economy = econ, faction = "Horde", realm = "Forever" }

	local composeMoney, composeCOD, composePostage = 0, 0, 30
	local composeAtt = nil
	_G.GetSendMailMoney = function() return composeMoney end
	_G.GetSendMailCOD = function() return composeCOD end
	_G.SetSendMailMoney = function(v) composeMoney = v end
	_G.SetSendMailCOD = function(v) composeCOD = v end
	_G.GetSendMailPrice = function() return composePostage end
	_G.ATTACHMENTS_MAX_SEND = 1
	_G.GetSendMailItem = function(slot)
		if slot == 1 and composeAtt then return composeAtt.name, composeAtt.id, 134400, composeAtt.qty end
		return nil
	end
	_G.GetSendMailItemLink = function(slot)
		if slot == 1 and composeAtt then return composeAtt.link end
		return nil
	end
	Capture.InstallHooks()

	local function sendMockMail(recipient, itemID, itemName, qty, gold)
		composeMoney = gold or 0
		composeCOD = 0
		composePostage = 30
		composeAtt = itemID and { id = itemID, name = itemName, qty = qty, link = "|Hitem:" .. itemID .. "|h[" .. itemName .. "]|h" } or nil
		_G.SetSendMailMoney(composeMoney)
		_G.SetSendMailCOD(0)
		Capture._StageSendMail(recipient, "Test")
		Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
	end

	-- 1) Send full name "Aldric Stone" -> internal + inTransitMail
	sendMockMail("Aldric Stone", 4306, "Silk Cloth", 5, 1000)
	local rowsToday = MerchantMasterLedgerDB.days[Store.DayKey()].r
	local lastTransfer = nil
	for i = #rowsToday, 1, -1 do
		if rowsToday[i].type == "MONEY_TRANSFER" then lastTransfer = rowsToday[i]; break end
	end
	check(lastTransfer and lastTransfer.extra.internal == true and lastTransfer.extra.pairKey ~= nil,
		"5b(1): Mailing full name 'Aldric Stone' (unregistered) marks internal=true")
	eq(Inventory.GetItemBreakdown(4306, econ).inTransit, 5, "5b(1): inTransit Silk Cloth=5 recorded for Aldric Stone")

	-- 2) Send unambiguous first name "Aldric" -> matches "Aldric Stone"!
	sendMockMail("Aldric", 4306, "Silk Cloth", 2, 500)
	lastTransfer = nil
	for i = #rowsToday, 1, -1 do
		if rowsToday[i].type == "MONEY_TRANSFER" then lastTransfer = rowsToday[i]; break end
	end
	check(lastTransfer and lastTransfer.extra.internal == true,
		"5b(2): Mailing unambiguous first name 'Aldric' matches 'Aldric Stone'")
	eq(Inventory.GetItemBreakdown(4306, econ).inTransit, 7, "5b(2): inTransit combines across full & first-name sends (5+2=7)")
	eq(getAltCountViaCrate(mainBagData, "Silk Cloth"), 7, "5b(2): altCount includes inTransitMail (7)")
	eq(_G.MerchantMasterAPI.GetOwnedCountsByID()[4306], 7, "5b(2): ownedCountsByID includes alt inTransitMail (7)")

	-- 3) Send ambiguous "The" -> MUST NOT match "The Banker" or "The Endboss"
	sendMockMail("The", 4306, "Silk Cloth", 1, 300)
	lastTransfer = nil
	for i = #rowsToday, 1, -1 do
		if rowsToday[i].type == "MONEY_TRANSFER" then lastTransfer = rowsToday[i]; break end
	end
	check(lastTransfer and lastTransfer.extra.internal == false and lastTransfer.extra.pairKey == nil,
		"5b(3): Ambiguous 'The' does NOT match The Banker / The Endboss")
	eq(Inventory.GetItemBreakdown(4306, econ).inTransit, 7, "5b(3): Ambiguous 'The' does not add inTransitMail")

	-- 4) Send stranger "Normal" or "PvP" -> MUST NEVER match (headShort deleted!)
	sendMockMail("Normal", 4306, "Silk Cloth", 1, 400)
	lastTransfer = nil
	for i = #rowsToday, 1, -1 do
		if rowsToday[i].type == "MONEY_TRANSFER" then lastTransfer = rowsToday[i]; break end
	end
	check(lastTransfer and lastTransfer.extra.internal == false,
		"5b(4): Stranger 'Normal' NEVER matches ownAlt (headShort deleted)")
	sendMockMail("PvP", nil, nil, 0, 450)
	lastTransfer = nil
	for i = #rowsToday, 1, -1 do
		if rowsToday[i].type == "MONEY_TRANSFER" then lastTransfer = rowsToday[i]; break end
	end
	check(lastTransfer and lastTransfer.extra.internal == false,
		"5b(4): Stranger 'PvP' NEVER matches ownAlt")

	-- 5) Switch to Char B ("Aldric Stone") and open mailbox -> reconciles cleanly without double counting
	_G.UnitName = function(u) if u == "player" then return "Aldric", "Stone" end return "NPC" end
	_G.UnitGUID = function(u) if u == "player" then return "Player-16001-9002" end end
	_G.RegionalUniqueNamesEnabled = function() return true end
	Capture.loggedIn = false
	fireHostEvent("PLAYER_LOGIN")
	Capture.OnEvent(nil, "PLAYER_LOGIN")
	eq(app.charKey, bankAltKey, "5b(5): Switching to Aldric Stone sets app.charKey")

	_G.GetInboxNumItems = function() return 2, 2 end
	_G.GetInboxHeaderInfo = function(idx)
		if idx == 1 then return 134400, nil, "MainSender", "Mail 1", 1000, 0, 30, 1, false, false end
		if idx == 2 then return 134400, nil, "MainSender", "Mail 2", 500, 0, 30, 1, false, false end
	end
	_G.GetInboxItem = function(idx, slot)
		if idx == 1 and slot == 1 then return "Silk Cloth", 4306, 134400, 5, 1, true end
		if idx == 2 and slot == 1 then return "Silk Cloth", 4306, 134400, 2, 1, true end
	end
	_G.GetInboxItemLink = function(idx, slot)
		if (idx == 1 or idx == 2) and slot == 1 then return "|Hitem:4306|h[Silk Cloth]|h" end
	end
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	local bdAfterArrive = Inventory.GetItemBreakdown(4306, econ)
	eq(bdAfterArrive.mail, 7, "5b(5): Aldric Stone mailbox counts arrived Silk Cloth=7")
	eq(bdAfterArrive.inTransit, 0, "5b(5): inTransit Silk Cloth retired cleanly with ZERO double-counting")
	eq(bdAfterArrive.total, 7, "5b(5): total Silk Cloth conserved at 7")
	fireHostEvent("MAIL_CLOSED")
	Capture.OnEvent(nil, "MAIL_CLOSED")
	_G.MailFrame:Hide()

	-- 5c) Brand-new never-logged-in alt ('FreshAlt') sent mail/gold -> ReconcileNewlyRegisteredChar + mailGold + DeductMailGold
	resetAllState({ playerName = "MainChar", money = 100000 })
	econ = "Normal-Horde"
	ns.ITEM_NAMES_BY_ID[2450] = "Briarthorn"
	ns.ITEM_IDS_BY_NAME["Briarthorn"] = 2450
	hostEnv.loadSyntheticSnapshots({
		econ = econ,
		items = { [2450] = { minBuyout = 300, marketValue = 300, historical = 300 } },
	})
	composeMoney = 15000; composeCOD = 0; composePostage = 30
	composeAtt = { id = 2450, name = "Briarthorn", qty = 4, link = "|Hitem:2450|h[Briarthorn]|h" }
	_G.SetSendMailMoney(15000)
	_G.SetSendMailCOD(0)
	Capture._StageSendMail("FreshAlt", "Starter Kit")
	Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
	local preRows = MerchantMasterLedgerDB.days[Store.DayKey()].r
	local preMoneyRow = nil
	for i = #preRows, 1, -1 do
		if preRows[i].type == "MONEY_TRANSFER" then preMoneyRow = preRows[i]; break end
	end
	check(preMoneyRow and preMoneyRow.extra.internal == false and preMoneyRow.extra.pairKey == nil,
		"5c: pre-login send to brand-new unlogged 'FreshAlt' starts internal=false, pairKey=nil")

	-- Now FreshAlt logs in for the FIRST time
	_G.UnitName = function(u) if u == "player" then return "FreshAlt" end return "NPC" end
	_G.UnitGUID = function(u) if u == "player" then return "Player-16001-9003" end end
	_G.RegionalUniqueNamesEnabled = function() return false end
	local freshMoney = 0
	_G.GetMoney = function() return freshMoney end
	makeBagsMock({ [0] = { slots = 16 } })
	Capture.loggedIn = false
	fireHostEvent("PLAYER_LOGIN")
	Capture.OnEvent(nil, "PLAYER_LOGIN")
	local freshKey = app.charKey
	check(preMoneyRow.extra.internal == true and preMoneyRow.extra.pairKey ~= nil,
		"5c: ReconcileNewlyRegisteredChar flips Main's outgoing MONEY_TRANSFER to internal=true with pairKey")
	eq(Inventory.GetItemBreakdown(2450, econ).inTransit, 4,
		"5c: ReconcileNewlyRegisteredChar seeds inTransitMail for FreshAlt (Briarthorn=4)")
	local portPreMail = Model.Compute("portfolio", { econ = econ, char = freshKey, period = "all" })
	eq(portPreMail.latestGold, 15000, "5c: Pre-mailbox portfolio Liquid Gold counts seeded 15000c transit gold")

	-- FreshAlt opens mailbox with the 4 Briarthorn + 15000c
	_G.GetInboxNumItems = function() return 1, 1 end
	_G.GetInboxHeaderInfo = function() return 134400, nil, "MainChar", "Starter Kit", 15000, 0, 30, 1, false, false end
	_G.GetInboxItem = function(_, slot) if slot == 1 then return "Briarthorn", 2450, 134400, 4, 1, true end end
	_G.GetInboxItemLink = function(_, slot) if slot == 1 then return "|Hitem:2450|h[Briarthorn]|h" end end
	_G.MailFrame:Show()
	fireHostEvent("MAIL_SHOW")
	Capture.OnEvent(nil, "MAIL_SHOW")
	eq(Inventory.GetItemBreakdown(2450, econ).mail, 4, "5c: MAIL_SHOW counts FreshAlt mail[2450]=4")
	eq(Inventory.GetItemBreakdown(2450, econ).inTransit, 0, "5c: MAIL_SHOW retires FreshAlt inTransit with zero double-counting")
	eq(MerchantMasterLedgerDB.inventory[freshKey].mailGold, 15000, "5c: MAIL_SHOW persists mailGold=15000")
	local portAtMail = Model.Compute("portfolio", { econ = econ, char = freshKey, period = "all" })
	eq(portAtMail.latestGold, 15000, "5c: Portfolio Liquid Gold at mailbox equals 15000c (zero double-counting)")

	-- FreshAlt loots the 15000c gold -> DeductMailGold + incoming MONEY_TRANSFER pairKey link + conservation
	Capture._preTakeMail(1)
	freshMoney = 15000
	Capture.OnEvent(nil, "PLAYER_MONEY")
	eq(MerchantMasterLedgerDB.inventory[freshKey].mailGold, 0, "5c: DeductMailGold reduces mailGold to 0 after looting")
	local inMoneyRow = nil
	for i = #preRows, 1, -1 do
		if preRows[i].type == "MONEY_TRANSFER" and preRows[i].total == 15000 then inMoneyRow = preRows[i]; break end
	end
	check(inMoneyRow and inMoneyRow.extra.internal == true and inMoneyRow.extra.pairKey == preMoneyRow.extra.pairKey,
		"5c: FreshAlt incoming MONEY_TRANSFER links to Main's reconciled pairKey")
	Capture.QueueWealthSnapshot({ force = true, sync = true })
	local portPostLoot = Model.Compute("portfolio", { econ = econ, char = freshKey, period = "all" })
	eq(portPostLoot.latestGold, 15000, "5c: Post-loot Liquid Gold conserved at exactly 15000c")
	_G.MailFrame:Hide()

	-- 5d) DB.inventory-only, DB.lots-only, and inTransitMail-only alts across Model, MerchantMaster & MarketScan
	resetAllState({ playerName = "ObserverMain", money = 1000 })
	econ = "Normal-Horde"
	local invOnlyKey = econ .. "-Forever-InvOnlyAlt"
	local lotOnlyKey = econ .. "-Forever-LotOnlyAlt"
	local trOnlyKey = econ .. "-Forever-TransitOnlyAlt"
	ns.ITEM_NAMES_BY_ID[2447] = "Peacebloom"
	ns.ITEM_IDS_BY_NAME["Peacebloom"] = 2447
	ns.ITEM_NAMES_BY_ID[4306] = "Silk Cloth"
	ns.ITEM_IDS_BY_NAME["Silk Cloth"] = 4306
	ns.ITEM_NAMES_BY_ID[2450] = "Briarthorn"
	ns.ITEM_IDS_BY_NAME["Briarthorn"] = 2450
	hostEnv.loadSyntheticSnapshots({
		econ = econ,
		items = {
			[2447] = { minBuyout = 100, marketValue = 100, historical = 100 },
			[4306] = { minBuyout = 200, marketValue = 200, historical = 200 },
			[2450] = { minBuyout = 300, marketValue = 300, historical = 300 },
		},
	})
	-- InvOnlyAlt exists ONLY in DB.inventory (NOT in DB.chars!)
	MerchantMasterLedgerDB.inventory[invOnlyKey] = {
		econ = econ, faction = "Horde", updatedAt = Store.Now(), bagsAt = Store.Now(),
		bags = { [2447] = 6 }, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {},
	}
	-- LotOnlyAlt exists ONLY in DB.lots
	Store.PostLot(lotOnlyKey, econ, 4306, 7, 250, 20, Store.Now() - 60, "Silk Cloth", 8801)
	-- TransitOnlyAlt exists ONLY in DB.inTransitMail
	Inventory.RecordInTransitMail(trOnlyKey, { { itemID = 2450, qty = 3 } }, 2500, Store.Now(), app.charKey, econ)
	Inventory.version = Inventory.version + 1

	local portSynthetic = Model.Compute("portfolio", { econ = econ, period = "all" })
	local portSeriesOnly = Model.Compute("portfolio", { econ = econ, period = "all" }, true)
	check(portSynthetic.latestItems >= 6 * 100 + 3 * 300,
		"5d: Model.Compute('portfolio') counts DB.inventory-only and inTransitMail-only alts")
	eq(portSeriesOnly.latestItems, portSynthetic.latestItems,
		"5d: Model.Compute('portfolio', seriesOnly) matches full latestItems")
	eq(portSynthetic.latestListed, 7 * 200, "5d: Model.Compute('portfolio') counts DB.lots-only alt at market price")
	check(portSynthetic.latestGold >= 1000 + 2500, "5d: Model.Compute('portfolio') counts TransitOnlyAlt gold")

	local matrix = Model.GetInventoryMatrix({ econ = econ, faction = "Horde" })
	local foundInvOnlyInMatrix = false
	for _, r in ipairs(matrix.rows or {}) do
		if r.itemID == 2447 then
			for _, bc in ipairs(r.charsSummary or {}) do
				if bc.char == invOnlyKey and bc.bags == 6 then foundInvOnlyInMatrix = true end
			end
		end
	end
	check(foundInvOnlyInMatrix, "5d: Model.GetInventoryMatrix faction='Horde' includes DB.inventory-only alt via resolveCharFaction")

	local lotBd = Inventory.GetItemBreakdown(4306, econ)
	eq(lotBd.ah, 7, "5d: Inventory.GetItemBreakdown includes DB.lots-only alt")

	MerchantMasterDB.includeAlts = true
	app.ownershipRev = (app.ownershipRev or 0) + 1
	local emptyBagData = { [0] = { slots = 16 } }
	makeBagsMock(emptyBagData)
	eq(getAltCountViaCrate(emptyBagData, "Peacebloom"), 6, "5d: host altCount includes DB.inventory-only alt")
	eq(getAltCountViaCrate(emptyBagData, "Briarthorn"), 3, "5d: host altCount includes inTransitMail-only alt")
	eq(_G.MerchantMasterAPI.GetOwnedCounts()["Peacebloom"], 6, "5d: host ownedCounts includes DB.inventory-only alt")
	eq(_G.MerchantMasterAPI.GetOwnedCounts()["Briarthorn"], 3, "5d: host ownedCounts includes inTransitMail-only alt")
	eq(_G.MerchantMasterAPI.GetOwnedCountsByID()[2447], 6, "5d: host ownedCountsByID includes DB.inventory-only alt")
	eq(_G.MerchantMasterAPI.GetOwnedCountsByID()[2450], 3, "5d: host ownedCountsByID includes inTransitMail-only alt")
	local hostBd2447 = app.getItemOwnershipBreakdown(2447, "Peacebloom")
	local hostBd2450 = app.getItemOwnershipBreakdown(2450, "Briarthorn")
	check(#hostBd2447.alts == 1 and hostBd2447.alts[1].qty == 6, "5d: getItemOwnershipBreakdown includes DB.inventory-only alt")
	check(#hostBd2450.alts == 1 and hostBd2450.alts[1].qty == 3 and hostBd2450.alts[1].location == "In-Transit",
		"5d: getItemOwnershipBreakdown includes inTransitMail-only alt")

	-- MarketScan.lua defaultOwnershipProvider fallback (when app.getItemOwnershipBreakdown is temporarily nil)
	Inventory.RecordInTransitMail(app.charKey, { { itemID = 2447, qty = 2 } }, 0, Store.Now(), "Other", econ)
	local savedGetBd = app.getItemOwnershipBreakdown
	app.getItemOwnershipBreakdown = nil
	local of = app.orderFlow
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "def1", name = "Crafted Potion", itemID = 92100, spellID = 99100, prof = "alchemy", qty = 1,
			reagents = { { itemID = 2447, name = "Peacebloom", qty = 8 } } },
		{ indent = 1, mainGroupKey = "def1", name = "Peacebloom", itemID = 2447, qty = 0, ownedUsed = 8 },
	}, { title = "Default Ownership Provider Fallback Test" })
	local colSt = of.GetState().stages.collect
	local foundMailCollect, foundAltCollect = false, false
	for _, it in ipairs(colSt.items or {}) do
		if it.itemID == 2447 and it.source == "mail" and it.needed == 2 then foundMailCollect = true end
		if it.itemID == 2447 and it.source == "alt" and it.needed == 6 then foundAltCollect = true end
	end
	app.getItemOwnershipBreakdown = savedGetBd
	of.ClearSavedState()
	check(foundMailCollect, "5d: MarketScan defaultOwnershipProvider includes active-char inTransitMail")
	check(foundAltCollect, "5d: MarketScan defaultOwnershipProvider honors includeAlts for DB.inventory-only alt")

	-- 5e) UI_Console includeMail / includeBank default ~= false + MailHelper.GetKnownEconomyCharacters vs IsSavedMailRecipient
	MerchantMasterDB.includeMail = nil
	MerchantMasterDB.includeBank = nil
	MerchantMasterDB.includeAlts = nil
	app.panel:Show()
	app.setTab("console_settings")
	UIConsole.Show("console_settings")
	local sv = UIConsole._state and UIConsole._state.settingsView
	local mailChk, bankChk, altsChk = nil, nil, nil
	for _, cb in ipairs((sv and sv.checks) or {}) do
		local txt = (cb.label and cb.label:GetText()) or ""
		if txt:find("Include items in mail", 1, true) then mailChk = cb
		elseif txt:find("Include items in bank", 1, true) then bankChk = cb
		elseif txt:find("Include items on alts", 1, true) then altsChk = cb end
	end
	check(mailChk ~= nil and mailChk._get() == true, "5e: Console includeMail defaults to true (~= false) when nil")
	check(bankChk ~= nil and bankChk._get() == true, "5e: Console includeBank defaults to true (~= false) when nil")
	check(altsChk ~= nil and altsChk._get() == false, "5e: Console includeAlts defaults to false when nil")
	app.panel:Hide()

	local known = MH.GetKnownEconomyCharacters(econ)
	local foundInvOnlyKnown = false
	for _, entry in ipairs(known) do
		if entry.name == "InvOnlyAlt" then foundInvOnlyKnown = true end
	end
	check(foundInvOnlyKnown, "5e: MailHelper.GetKnownEconomyCharacters includes Ledger-only DB.inventory char")
	eq(MH.IsSavedMailRecipient("InvOnlyAlt", econ), false, "5e: MailHelper.IsSavedMailRecipient checks mailPresets ONLY")
end

---------------------------------------------------------------------------------------------------
-- 6. Random-Suffix / ID-Authoritative Parity, Secret-Value Safety & SETGLOBALS = 0
---------------------------------------------------------------------------------------------------
do
	resetAllState({ playerName = "SuffixTest" })
	local mainKey = app.charKey
	local econ = "Normal-Horde"
	local lensID = 10504
	ns.ITEM_NAMES_BY_ID[lensID] = "Green Lens"
	ns.ITEM_IDS_BY_NAME["Green Lens"] = lensID

	-- Active char has "Green Lens of Shadow Wrath" in bank (unregistered suffix string in char.bank, ID in DB.inventory!)
	app.char.bank = app.char.bank or {}
	app.char.bank["Green Lens of Shadow Wrath"] = 2
	MerchantMasterLedgerDB.inventory[mainKey].bank[lensID] = 2
	MerchantMasterLedgerDB.inventory[mainKey].bankAt = Store.Now()

	-- Alt has "Green Lens of Shadow Wrath" in mail (ID in DB.inventory)
	local altKey = econ .. "-Forever-SuffixAlt"
	MerchantMasterDB.chars[altKey] = {
		name = "SuffixAlt", realm = "Forever", faction = "Horde", economy = econ,
		bags = {}, bank = {}, mail = { ["Green Lens of Shadow Wrath"] = 1 },
	}
	MerchantMasterLedgerDB.inventory[altKey] = {
		econ = econ, faction = "Horde", updatedAt = Store.Now(), mailAt = Store.Now(),
		bags = {}, bank = {}, mail = { [lensID] = 1 }, gear = {}, boundBags = {}, boundBank = {},
	}
	MerchantMasterDB.includeAlts = true
	app.ownershipRev = (app.ownershipRev or 0) + 1

	eq(_G.MerchantMasterAPI.GetOwnedCountsByID()[lensID], 3, "6a: ownedCountsByID counts random-suffix 'Green Lens of Shadow Wrath' via DB.inventory (2+1=3)")
	local bd = app.getItemOwnershipBreakdown(lensID, "Green Lens")
	eq(bd.bank, 2, "6a: getItemOwnershipBreakdown bank=2 for random-suffix gear via DB.inventory")
	check(#bd.alts == 1 and bd.alts[1].location == "Mail" and bd.alts[1].qty == 1,
		"6a: getItemOwnershipBreakdown alt mail=1 for random-suffix gear via DB.inventory")

	-- secVal / secTbl poison checks across new handlers
	local SECRET_TAG = {}
	local SECRET_STR = "secret_poison_token"
	_G.issecretvalue = function(v) return v == SECRET_STR or v == SECRET_TAG end
	_G.issecrettable = function(t) return t == SECRET_TAG end

	-- 1) Secret bag slot info + secret slots count
	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and SECRET_TAG or 0 end,
		GetContainerItemInfo = function() return SECRET_TAG end,
	}
	fireHostEvent("BAG_UPDATE_DELAYED")
	Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")

	-- 2) Secret GET_ITEM_INFO_RECEIVED
	fireHostEvent("GET_ITEM_INFO_RECEIVED", SECRET_TAG, SECRET_TAG)
	Capture.OnEvent(nil, "GET_ITEM_INFO_RECEIVED", SECRET_TAG, SECRET_TAG)

	-- 3) Secret mailbox count / header / invoice
	_G.GetInboxNumItems = function() return SECRET_TAG, 1 end
	eq(app.readMailboxOwnership(false, false), nil, "6b: readMailboxOwnership fails closed on secret inbox count")
	eq(Capture.ScanMailboxSnapshot(false), nil, "6b: Capture.ScanMailboxSnapshot fails closed on secret inbox count")
	eq(Inventory.ScanMailbox(), nil, "6b: Inventory.ScanMailbox fails closed on secret inbox count")
	_G.GetInboxNumItems = function() return 1, 1 end
	_G.GetInboxHeaderInfo = function() return nil, nil, SECRET_STR, SECRET_STR, 0, 0, 30, 1, false, false end
	eq(app.readMailboxOwnership(false, false), nil, "6b: readMailboxOwnership fails closed on secret sender/subject")
	eq(Inventory.ScanMailbox(), nil, "6b: Inventory.ScanMailbox fails closed on secret sender/subject")

	-- 4) Secret guild bank / owned auctions / equipment / BankFrame:IsShown()
	_G.GetGuildInfo = function() return SECRET_STR end
	_G.GetNumGuildBankTabs = function() return SECRET_TAG end
	_G.GetGuildBankMoney = function() return SECRET_TAG end
	Capture.OnEvent(nil, "GUILDBANKFRAME_OPENED")
	Capture.OnEvent(nil, "GUILDBANK_UPDATE_MONEY")
	Capture.OnEvent(nil, "GUILDBANKFRAME_CLOSED")

	_G.HasNewMail = function() return SECRET_TAG end
	_G.AuctionHouseFrame:Show()
	Capture.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
	_G.AuctionHouseFrame:Hide()

	_G.GetInventoryItemID = function() return SECRET_TAG end
	_G.GetInventoryItemLink = function() return SECRET_STR end
	fireHostEvent("UNIT_INVENTORY_CHANGED", SECRET_STR)
	fireHostEvent("PLAYER_EQUIPMENT_CHANGED", SECRET_TAG)
	Capture.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", SECRET_TAG)

	_G.BankFrame = { IsShown = function() return SECRET_TAG end }
	eq(Inventory.IsBankOpen(), false, "6b: Inventory.IsBankOpen fails closed on secret BankFrame:IsShown()")

	_G.issecretvalue = nil
	_G.issecrettable = nil
	eq(MerchantMasterLedgerDB.inventory[mainKey].bank[lensID], 2, "6b: secret value probes never corrupt stored inventory")

	-- 6b-2) Cycle 3 #3: Secret value mid-bag / mid-bank scan returns incomplete=true and preserves prior saved bags/bank
	do
		local savedCContainer = _G.C_Container
		local savedGetSlots = _G.GetContainerNumSlots
		local savedGetItem = _G.GetContainerItemInfo
		local savedIsSecret = _G.issecretvalue
		local savedIsSecretTbl = _G.issecrettable
		local SECRET_NUM = {}
		local SECRET_INFO = {}
		_G.issecretvalue = function(v) return v == SECRET_NUM or v == SECRET_INFO end
		_G.issecrettable = function(v) return v == SECRET_INFO end

		-- Seed clean prior bags + bank snapshot for mainKey
		_G.MerchantMasterLedgerDB.inventory[mainKey] = {
			econ = econ,
			faction = "Horde",
			bags = { [2447] = 15, [4306] = 7 },
			boundBags = { [2447] = 5 },
			bank = { [lensID] = 2, [4306] = 20 },
			boundBank = { [lensID] = 1 },
			mail = {},
			gear = {},
		}
		local verBefore = Inventory.version

		-- Mid-bag secret slot itemID
		_G.C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
			GetContainerItemInfo = function(bag, slot)
				if bag == 0 and slot == 1 then
					return { itemID = 765, stackCount = 1, hyperlink = "|Hitem:765|h[Silverleaf]|h", isBound = false }
				elseif bag == 0 and slot == 2 then
					return { itemID = SECRET_NUM, stackCount = 3, hyperlink = "|Hitem:2447|h[Peacebloom]|h", isBound = false }
				end
				return nil
			end,
		}
		Inventory.ScanCurrentChar({ char = mainKey, econ = econ, skipGear = true })
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].bags[2447], 15, "6b-2: mid-bag secret itemID preserves prior bags[2447]=15")
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].bags[4306], 7, "6b-2: mid-bag secret itemID preserves prior bags[4306]=7")
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].bags[765], nil, "6b-2: mid-bag secret itemID does not write partial scan")
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].boundBags[2447], 5, "6b-2: mid-bag secret itemID preserves prior boundBags")

		-- Mid-bag secret GetContainerNumSlots
		_G.C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and 1 or SECRET_NUM end,
			GetContainerItemInfo = function() return nil end,
		}
		Inventory.ScanCurrentChar({ char = mainKey, econ = econ, skipGear = true })
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].bags[2447], 15, "6b-2: secret bag slot count preserves prior bags")

		-- Mid-bank secret slot table
		_G.C_Container = {
			GetContainerNumSlots = function(bag) return bag == -1 and 2 or 0 end,
			GetContainerItemInfo = function(bag, slot)
				if bag == -1 and slot == 1 then
					return { itemID = 765, stackCount = 1, hyperlink = "|Hitem:765|h[Silverleaf]|h", isBound = false }
				elseif bag == -1 and slot == 2 then
					return SECRET_INFO
				end
				return nil
			end,
		}
		Inventory.ScanBank()
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].bank[lensID], 2, "6b-2: mid-bank secret slot preserves prior bank[lensID]=2")
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].bank[4306], 20, "6b-2: mid-bank secret slot preserves prior bank[4306]=20")
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].bank[765], nil, "6b-2: mid-bank secret slot does not overwrite with partial scan")
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].boundBank[lensID], 1, "6b-2: mid-bank secret slot preserves prior boundBank")
		eq(Inventory.version, verBefore, "6b-2: incomplete secret bag/bank scans do not bump Inventory.version")

		-- Mid-bank secret GetContainerNumSlots
		_G.C_Container = {
			GetContainerNumSlots = function() return SECRET_NUM end,
			GetContainerItemInfo = function() return nil end,
		}
		Inventory.ScanBank()
		eq(_G.MerchantMasterLedgerDB.inventory[mainKey].bank[lensID], 2, "6b-2: secret bank slot count preserves prior bank")

		_G.C_Container = savedCContainer
		_G.GetContainerNumSlots = savedGetSlots
		_G.GetContainerItemInfo = savedGetItem
		_G.issecretvalue = savedIsSecret
		_G.issecrettable = savedIsSecretTbl
	end

	-- 6c) Lua 5.1 Bytecode OP_SETGLOBAL == 0 verification across test_inventory_snapshots.lua and touched modules
	local function countSetGlobals(filePath)
		local fh = assert(io.open(filePath, "rb"))
		local src = fh:read("*a")
		fh:close()
		local chunk, err = loadstring(src, "@" .. filePath)
		assert(chunk ~= nil, "Failed to compile " .. filePath .. ": " .. tostring(err))
		local dump = string.dump(chunk)
		local pos = 13 -- skip 12-byte Lua 5.1 header (signature+version+format+endian+4 sizes)
		local endian = dump:byte(7) == 1
		local sizeT = dump:byte(9)
		local function readU32()
			local b1, b2, b3, b4 = dump:byte(pos, pos + 3)
			pos = pos + 4
			if endian then
				return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
			end
			return b4 + b3 * 256 + b2 * 65536 + b1 * 16777216
		end
		local function readSizeT()
			local v, mul = 0, 1
			if endian then
				for i = 0, sizeT - 1 do
					v = v + dump:byte(pos + i) * mul
					mul = mul * 256
				end
			else
				for i = sizeT - 1, 0, -1 do
					v = v + dump:byte(pos + i) * mul
					mul = mul * 256
				end
			end
			pos = pos + sizeT
			return v
		end
		local function skipString()
			local n = readSizeT()
			pos = pos + n
		end
		local setGlobals = 0
		local function walkProto()
			skipString() -- source
			pos = pos + 8 + 4 -- linedefined, lastlinedefined, nups/numparams/is_vararg/maxstacksize
			local nCode = readU32()
			for _ = 1, nCode do
				local instr = readU32()
				local op = instr % 64
				if op == 7 then -- OP_SETGLOBAL
					setGlobals = setGlobals + 1
				end
			end
			local nConsts = readU32()
			for _ = 1, nConsts do
				local t = dump:byte(pos); pos = pos + 1
				if t == 1 then pos = pos + 1
				elseif t == 3 then pos = pos + 8
				elseif t == 4 then skipString()
				end
			end
			local nProtos = readU32()
			for _ = 1, nProtos do walkProto() end
			local nLines = readU32(); pos = pos + nLines * 4
			local nLocs = readU32()
			for _ = 1, nLocs do skipString(); pos = pos + 8 end
			local nUps = readU32()
			for _ = 1, nUps do skipString() end
		end
		walkProto()
		return setGlobals
	end

	local zeroGlobalTargets = {
		testsDir .. "test_inventory_snapshots.lua",
		testsDir .. "../Analytics/Store.lua",
		testsDir .. "../Analytics/Inventory.lua",
		testsDir .. "../Analytics/Capture.lua",
		testsDir .. "../Analytics/Model.lua",
		testsDir .. "../Analytics/Tooltips.lua",
		testsDir .. "../StockPortfolioModel.lua",
		testsDir .. "../MailHelper.lua",
		testsDir .. "../MarketScan.lua",
		testsDir .. "../UI_Console.lua",
	}
	for _, fp in ipairs(zeroGlobalTargets) do
		eq(countSetGlobals(fp), 0, "6c: SETGLOBALS == 0 in " .. fp)
	end
end

-- 5e) End-to-end Pricing.GetWealthMarketAnchor (snapshot, prior-day ahDaily median, TSM, cross-econ isolation, Eval invalidation)
do
	resetAllState({ playerName = "WealthAnchorTester", money = 1000 })
	local econA = "Normal-Horde"
	local econB = "PvP-Alliance"
	local dayNow = math.floor(time() / 86400)
	local itemSnap = 95101
	local itemDailyOnly = 95102
	ns.ITEM_NAMES_BY_ID[itemSnap] = "Anchor Snap Item"
	ns.ITEM_NAMES_BY_ID[itemDailyOnly] = "Anchor Daily Item"

	hostEnv.loadSyntheticSnapshots({
		econ = econA,
		items = {
			[itemSnap] = { minBuyout = 5000000, marketValue = 12000, historical = 10000, qty = 3, numA = 2 },
		},
	})
	hostEnv.loadSyntheticSnapshots({
		econ = econB,
		items = {
			[itemSnap] = { minBuyout = 45000, marketValue = 45000, historical = 40000, qty = 5, numA = 3 },
		},
	})

	-- Prior-day ahDaily observations for itemDailyOnly (with today's spiked observation intentionally excluded!)
	MerchantMasterDB.ahDaily = MerchantMasterDB.ahDaily or {}
	MerchantMasterDB.ahDaily[econA] = MerchantMasterDB.ahDaily[econA] or {}
	MerchantMasterDB.ahDaily[econA][itemDailyOnly] = {
		{ d = dayNow - 3, lastP = 9000 },
		{ d = dayNow - 2, lastP = 11000 },
		{ d = dayNow - 1, lastP = 10000 },
		{ d = dayNow,     lastP = 5000000 }, -- today's fake wall must NOT pollute prior-day anchor!
	}
	MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
	MerchantMasterDB.ahPrices[econA] = {
		_scannedAt = time(),
		[itemSnap] = { price = 5000000, qty = 4, at = time() },
		[itemDailyOnly] = { price = 5000000, qty = 4, at = time() },
	}
	if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

	ns.BeginEval()
	local ancA, ancSrcA = ns.GetWealthMarketAnchor(itemSnap, econA)
	local ancB, ancSrcB = ns.GetWealthMarketAnchor(itemSnap, econB)
	local ancDaily, ancDailySrc = ns.GetWealthMarketAnchor(itemDailyOnly, econA)
	eq(ancA, 12000, "5e: GetWealthMarketAnchor returns 7d marketValue 12000 for econA")
	eq(ancB, 45000, "5e: GetWealthMarketAnchor isolates econB cache (45000 != 12000)")
	eq(ancDaily, 10000, "5e: prior-day ahDaily median ignores today's 500g spike (median {9000,10000,11000} == 10000)")
	check(ancSrcA ~= nil and ancSrcB ~= nil and ancDailySrc == "Local AH History",
		"5e: anchor sources populated cleanly")

	-- Verify InvalidateEvalItem clears both wealthAnchor and wealthAnchorByEcon
	MerchantMasterDB.ahDaily[econA][itemDailyOnly] = {
		{ d = dayNow - 1, lastP = 22000 },
	}
	ns.InvalidateItemPrices({ [itemDailyOnly] = true })
	local ancDailyAfter = ns.GetWealthMarketAnchor(itemDailyOnly, econA)
	ns.EndEval()
	eq(ancDailyAfter, 22000, "5e: InvalidateItemPrices clears wealthAnchorByEcon so updated anchor is read")

	-- Verify end-to-end Portfolio caps 500g posted wall against 1g prior-day ahDaily median without snapshots on itemDailyOnly
	Store.PostLot(app.charKey, econA, itemDailyOnly, 3, 5000000, 10, Store.Now() - 60, "Anchor Daily Item", 99123)
	Capture.QueueWealthSnapshot({ sync = true, force = true })
	Model.Invalidate()
	local portAnchor = Model.Compute("portfolio", { char = app.charKey, econ = econA, period = "30d" })
	eq(portAnchor.latestListed, 3 * 22000, "5e: end-to-end Portfolio caps 500g fake listing to 2.2g updated prior-day ahDaily anchor (66000c)")
	eq(portAnchor.latestListedAsk, 3 * 5000000, "5e: end-to-end Portfolio preserves raw latestListedAsk (1500g)")
end

---------------------------------------------------------------------------------------------------
-- 6. P0 Analytics Regressions (AN-001, AN-002, AN-003, AN-013, AN-017)
---------------------------------------------------------------------------------------------------
do
	resetAllState({ playerName = "Hero", surname = "Prime", guid = "Player-16001-1111", faction = "Horde", money = 50000 })
	local curChar = app.charKey
	local econ = "Normal-Horde"
	local nowTs = Store.Now()
	ns.ITEM_NAMES_BY_ID[2447] = "Peacebloom"
	ns.ITEM_NAMES_BY_ID[4306] = "Silk Cloth"
	ns.ITEM_NAMES_BY_ID[7067] = "Elemental Earth"
	ns.ITEM_IDS_BY_NAME["Peacebloom"] = 2447
	ns.ITEM_IDS_BY_NAME["Silk Cloth"] = 4306
	ns.ITEM_IDS_BY_NAME["Elemental Earth"] = 7067

	-- Live bags/gear on active player
	makeBagsMock({
		[0] = { slots = 16, [1] = { itemID = 2447, stackCount = 9, hyperlink = "|Hitem:2447|h[Peacebloom]|h", isBound = false } },
	})
	_G.GetInventoryItemID = function(unit, slot)
		if unit == "player" and slot == 1 then return 4306 end
		return nil
	end

	-- AN-001: Distinct-GUID and declined alias chars must NEVER be purged by SyncPortfolio
	local distinctAlias = "Normal-Horde-RealmB-Hero Prime"
	local declinedAlias = "Normal-Horde-RealmC-Hero Prime"
	MerchantMasterDB.chars[distinctAlias] = { name = "Hero Prime", guid = "Player-16001-2222", faction = "Horde", economy = econ, bags = { ["Silk Cloth"] = 4 } }
	MerchantMasterDB.chars[declinedAlias] = { name = "Hero Prime", faction = "Horde", economy = econ, bags = { ["Elemental Earth"] = 2 } }
	Store.db.inventory[distinctAlias] = { econ = econ, faction = "Horde", bags = { [4306] = 4 }, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {}, updatedAt = nowTs - 60 }
	Store.db.inventory[declinedAlias] = { econ = econ, faction = "Horde", bags = { [7067] = 2 }, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {}, updatedAt = nowTs - 60 }
	Store.db.snaps[distinctAlias] = { [Store.DayKey(nowTs)] = { gold = 12345, items = 0, listed = 0, econ = econ } }
	Store.db.snaps[declinedAlias] = { [Store.DayKey(nowTs)] = { gold = 23456, items = 0, listed = 0, econ = econ } }
	Store.db.lots[distinctAlias] = { [4306] = { { qty = 2, unit = 100, postedAt = nowTs - 100 } } }
	Store.SetCharMergeDeclined(declinedAlias, true)

	local syncRes1 = Inventory.SyncPortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs })
	check(syncRes1 and syncRes1.ok == true, "6a-an001: SyncPortfolio completes cleanly with distinct-GUID & declined aliases")
	check(Store.db.inventory[distinctAlias] ~= nil and Store.db.snaps[distinctAlias] ~= nil and Store.db.lots[distinctAlias] ~= nil and MerchantMasterDB.chars[distinctAlias] ~= nil,
		"6a-an001: distinct-GUID alias data is NOT purged")
	check(Store.db.inventory[declinedAlias] ~= nil and Store.db.snaps[declinedAlias] ~= nil and MerchantMasterDB.chars[declinedAlias] ~= nil,
		"6a-an001: declined alias data is NOT purged")

	-- AN-001 fallback guard: if Store.MergeCharKey returns false for any reason, SyncPortfolio must NOT call purgeKey
	local rejectAlias = "Normal-Horde-RealmD-Hero Prime"
	MerchantMasterDB.chars[rejectAlias] = { name = "Hero Prime", faction = "Horde", economy = econ }
	Store.db.inventory[rejectAlias] = { econ = econ, faction = "Horde", bags = { [7067] = 7 }, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {}, updatedAt = nowTs - 60 }
	local origMerge = Store.MergeCharKey
	Store.MergeCharKey = function() return false, "synthetic reject" end
	Inventory.SyncPortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs })
	Store.MergeCharKey = origMerge
	check(Store.db.inventory[rejectAlias] ~= nil and Store.db.inventory[rejectAlias].bags[7067] == 7,
		"6a-an001: MergeCharKey returning false never falls through to purgeKey")

	-- AN-002: Offline alt char must NOT have stored bags/gear/faction overwritten by live 'player'
	local offlineAlt = "Normal-Alliance-Forever-BankAlt"
	MerchantMasterDB.chars[offlineAlt] = { name = "BankAlt", faction = "Alliance", economy = "Normal-Alliance", bags = { ["Silk Cloth"] = 12 }, gear = { ["Elemental Earth"] = 1 } }
	Store.db.inventory[offlineAlt] = {
		econ = "Normal-Alliance", faction = "Alliance",
		bags = { [4306] = 12 }, bank = { [7067] = 3 }, mail = {}, gear = { [7067] = 1 },
		boundBags = {}, boundBank = {}, updatedAt = nowTs - 120,
	}
	local scanOff = Inventory.ScanCurrentChar({ char = offlineAlt })
	check(scanOff ~= nil and scanOff.bags[4306] == 12 and scanOff.bags[2447] == nil and scanOff.gear[7067] == 1 and scanOff.gear[4306] == nil and scanOff.faction == "Alliance",
		"6b-an002: ScanCurrentChar(offlineAlt) preserves stored bags, gear, and faction without reading live player")
	local anaOff = Inventory.AnalyzePortfolio({ char = offlineAlt, econ = "Normal-Alliance", now = nowTs })
	local offDrift = 0
	for _, f in ipairs(anaOff.findings or {}) do
		if f.code == "BAG_DRIFT" or f.code == "GEAR_DRIFT" then offDrift = offDrift + 1 end
	end
	eq(offDrift, 0, "6b-an002: AnalyzePortfolio(offlineAlt) skips live player bag/gear drift comparison")
	Inventory.SyncPortfolio({ char = offlineAlt, econ = "Normal-Alliance", now = nowTs })
	eq(Store.db.inventory[offlineAlt].bags[4306], 12, "6b-an002: SyncPortfolio(offlineAlt) preserves offline bags")
	eq(Store.db.inventory[offlineAlt].bags[2447], nil, "6b-an002: SyncPortfolio(offlineAlt) does not inject live player bags")
	eq(Store.db.inventory[offlineAlt].gear[7067], 1, "6b-an002: SyncPortfolio(offlineAlt) preserves offline gear")
	eq(Store.db.inventory[offlineAlt].faction, "Alliance", "6b-an002: SyncPortfolio(offlineAlt) preserves offline faction")

	-- AN-003: AH 1-hour mail delay + partial taken item cleanup on stuck multi-item transit mail
	Store.db.inventory[curChar].mailAt = nowTs
	Store.db.inventory[curChar].mail = { [7067] = 2 }
	Store.db.inTransitMail = {
		-- AH mail sent 30 min ago -> still in 1h delivery delay, NOT stale!
		{ id = "ah_fresh", fromChar = "Auction House", toChar = curChar, econ = econ, sentAt = nowTs - 1800, expiresAt = nowTs + 86400, items = { [2447] = 5 }, money = 0 },
		-- AH mail sent 2h ago -> past 1h delay & not in mail -> stale!
		{ id = "ah_old", fromChar = "Auction House", toChar = curChar, econ = econ, sentAt = nowTs - 7200, expiresAt = nowTs + 86400, items = { [4306] = 3 }, money = 0 },
		-- Player mail partially looted: 2447 taken, 7067 still in mail + gold > 0
		{ id = "partial_tr", fromChar = "Alt", toChar = curChar, econ = econ, sentAt = nowTs - 600, expiresAt = nowTs + 86400, items = { [2447] = 4, [7067] = 2 }, money = 500 },
	}
	local anaTr = Inventory.AnalyzePortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs })
	local flaggedAHFresh, flaggedAHOld, flaggedPartialTaken = false, false, false
	for _, f in ipairs(anaTr.findings or {}) do
		if f.code == "STALE_TRANSIT" and f.itemID == 2447 and f.storedQty == 5 then flaggedAHFresh = true end
		if f.code == "STALE_TRANSIT" and f.itemID == 4306 then flaggedAHOld = true end
		if f.code == "STALE_TRANSIT" and f.itemID == 2447 and f.storedQty == 4 then flaggedPartialTaken = true end
	end
	eq(flaggedAHFresh, false, "6c-an003: AnalyzePortfolio respects 1h AH mail delay (<3600s not STALE_TRANSIT)")
	eq(flaggedAHOld, true, "6c-an003: AnalyzePortfolio flags AH mail >=3600s old after mailbox check")
	eq(flaggedPartialTaken, true, "6c-an003: AnalyzePortfolio flags taken item inside partially looted transit mail")

	local syncTr = Inventory.SyncPortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs })
	check(syncTr and syncTr.ok == true, "6c-an003: SyncPortfolio completes transit cleanup")
	local foundFresh, foundOld, partialEntry = false, false, nil
	for _, tr in ipairs(Store.db.inTransitMail or {}) do
		if tr.id == "ah_fresh" then foundFresh = true end
		if tr.id == "ah_old" then foundOld = true end
		if tr.id == "partial_tr" then partialEntry = tr end
	end
	eq(foundFresh, true, "6c-an003: SyncPortfolio keeps <1h AH transit mail alive")
	eq(foundOld, false, "6c-an003: SyncPortfolio prunes >=1h stale AH transit mail")
	check(partialEntry ~= nil and partialEntry.items[2447] == nil and partialEntry.items[7067] == 2 and partialEntry.money == 500,
		"6c-an003: SyncPortfolio prunes taken item key (2447) from stuck multi-item/gold transit mail while keeping remaining item & gold")

	-- AN-017: STALE_LOT aligned to 52h TTL and scans ALL chars in econ
	local altSameEcon = "Normal-Horde-Forever-AltCrafter"
	Store.db.lots[curChar] = {
		[2447] = { { qty = 2, unit = 100, postedAt = nowTs - 50 * 3600 } }, -- 50h: between 48h and 52h -> NOT stale!
	}
	Store.db.lots[altSameEcon] = {
		[7067] = { { qty = 4, unit = 300, postedAt = nowTs - 55 * 3600 } }, -- 55h on alt -> STALE!
	}
	local anaLots = Inventory.AnalyzePortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs })
	local flagged50h, flaggedAlt55h = false, false
	for _, f in ipairs(anaLots.findings or {}) do
		if f.code == "STALE_LOT" and f.itemID == 2447 then flagged50h = true end
		if f.code == "STALE_LOT" and f.itemID == 7067 and f.char == altSameEcon then flaggedAlt55h = true end
	end
	eq(flagged50h, false, "6d-an017: 50h open AH lot is NOT flagged STALE_LOT (aligned to 52h TTL)")
	eq(flaggedAlt55h, true, "6d-an017: >52h open AH lot on alt in same econ IS flagged STALE_LOT")
	Inventory.SyncPortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs })
	eq(#(Store.Lots(curChar, 2447)), 1, "6d-an017: SyncPortfolio keeps 50h lot on active char")
	eq(#(Store.Lots(altSameEcon, 7067)), 0, "6d-an017: SyncPortfolio prunes >52h stale lot on alt char in same econ")

	-- AN-013: NotifyOwnershipChange propagates to StockPortfolioModel, Watchlist, Armory, and MinimizedBar
	local spmInv, wlInv, armoryCalls, minDirty, schedCount = 0, 0, 0, 0, 0
	local savedSPM = ns.StockPortfolioModel
	local savedMinBar = ns.MinimizedBar
	local savedWL = app.watchlistProvider
	local savedArm = app.armoryProvider
	local savedSched = app.scheduleRefresh
	local savedTab = app.activeTab
	local savedMin = app._minimized
	local savedPanel = app.panel
	ns.StockPortfolioModel = { Invalidate = function() spmInv = spmInv + 1 end }
	ns.MinimizedBar = { MarkDirty = function() minDirty = minDirty + 1 end }
	app.watchlistProvider = { Invalidate = function() wlInv = wlInv + 1 end }
	app.armoryProvider = { OnWearContextChanged = function(kind) if kind == "ownership" then armoryCalls = armoryCalls + 1 end end }
	app.scheduleRefresh = function() schedCount = schedCount + 1 end
	app.panel = { IsVisible = function() return true end }
	app.activeTab = "watchlist"
	app._minimized = false
	Inventory.NotifyOwnershipChange("ownership")
	check(spmInv >= 1, "6e-an013: NotifyOwnershipChange invalidates StockPortfolioModel")
	eq(wlInv, 1, "6e-an013: NotifyOwnershipChange invalidates watchlistProvider")
	eq(armoryCalls, 1, "6e-an013: NotifyOwnershipChange calls armoryProvider.OnWearContextChanged('ownership')")
	eq(schedCount, 1, "6e-an013: NotifyOwnershipChange schedules refresh when watchlist tab is active")
	eq(minDirty, 0, "6e-an013: MinimizedBar.MarkDirty not called when not minimized")

	-- Verify headless StockPortfolioModel invalidation even when stockPortfolioProvider is absent
	local savedSPProv = app.stockPortfolioProvider
	app.stockPortfolioProvider = nil
	local prevSpmInv = spmInv
	Inventory.NotifyOwnershipChange("ownership")
	eq(spmInv, prevSpmInv + 1, "6e-an013: NotifyOwnershipChange invalidates StockPortfolioModel headlessly without stockPortfolioProvider")
	app.stockPortfolioProvider = savedSPProv

	app._minimized = true
	Inventory.NotifyOwnershipChange("ownership")
	eq(minDirty, 1, "6e-an013: NotifyOwnershipChange calls MinimizedBar.MarkDirty when minimized")
	eq(schedCount, 2, "6e-an013: NotifyOwnershipChange skips scheduleRefresh while minimized")

	ns.StockPortfolioModel = savedSPM
	ns.MinimizedBar = savedMinBar
	app.watchlistProvider = savedWL
	app.armoryProvider = savedArm
	app.scheduleRefresh = savedSched
	app.activeTab = savedTab
	app._minimized = savedMin
	app.panel = savedPanel
end

---------------------------------------------------------------------------------------------------
-- 7. P1 Performance Regressions: AN-025 (SyncPortfolio single scan/batch/basisDiffs) & AN-038 (Tooltips)
---------------------------------------------------------------------------------------------------
do
	resetAllState({ playerName = "PerfSync", now = 1796000000 })
	local curChar = app.charKey
	local econ = "Normal-Horde"
	local nowTs = hostEnv.getFixtureNow()

	-- AN-025: SyncPortfolio scans live bags once (not 4x), skips middle AnalyzePortfolio, batches BLANK_ITEM via CorrectBatch
	ns.ITEM_NAMES_BY_ID[2447] = "Peacebloom"
	ns.ITEM_IDS_BY_NAME["Peacebloom"] = 2447
	ns.ITEM_NAMES_BY_ID[4306] = "Silk Cloth"
	ns.ITEM_IDS_BY_NAME["Silk Cloth"] = 4306
	local bagSlotQueries = 0
	local origCont = _G.C_Container
	_G.C_Container = {
		GetContainerNumSlots = function(b)
			if b == 0 then bagSlotQueries = bagSlotQueries + 1; return 2 end
			return 0
		end,
		GetContainerItemInfo = function(b, s)
			if b == 0 and s == 1 then
				return { itemID = 2447, stackCount = 3, hyperlink = "|Hitem:2447|h[Peacebloom]|h", isBound = false }
			end
			return nil
		end,
	}
	Store.Append({ type = "AH_BUY", char = curChar, econ = econ, itemID = 2447, qty = 10, unit = 100, total = -1000, time = nowTs - 600, where = "AH" })
	Store.Append({ type = "AH_SELL", char = curChar, econ = econ, itemID = 0, qty = 1, unit = 150, total = 150, time = nowTs - 300, where = "AH", extra = { name = "Peacebloom", gross = 150, fee = 0 } })
	Store.Append({ type = "AH_SELL", char = curChar, econ = econ, itemID = 0, qty = 2, unit = 150, total = 300, time = nowTs - 200, where = "AH", extra = { name = "Peacebloom", gross = 300, fee = 0 } })
	Store.Append({ type = "AH_BUY", char = curChar, econ = econ, itemID = 0, qty = 1, unit = 200, total = -200, time = nowTs - 100, where = "AH", extra = { name = "Silk Cloth" } })
	Store.db.inventory = Store.db.inventory or {}
	Store.db.inventory[curChar] = { econ = econ, bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {}, bankAt = nowTs - 50, updatedAt = nowTs - 50 }

	local analyzeCalls, batchCalls, singleCorrectCalls = 0, 0, 0
	local origAnalyze = Inventory.AnalyzePortfolio
	local origCorrectBatch = Store.CorrectBatch
	local origCorrect = Store.Correct
	Inventory.AnalyzePortfolio = function(...) analyzeCalls = analyzeCalls + 1; return origAnalyze(...) end
	Store.CorrectBatch = function(...) batchCalls = batchCalls + 1; return origCorrectBatch(...) end
	Store.Correct = function(...) singleCorrectCalls = singleCorrectCalls + 1; return origCorrect(...) end

	local syncRes = Inventory.SyncPortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs, reconcileBasis = true })
	Inventory.AnalyzePortfolio = origAnalyze
	Store.CorrectBatch = origCorrectBatch
	Store.Correct = origCorrect
	_G.C_Container = origCont

	check(syncRes and syncRes.ok == true, "7a-an025: SyncPortfolio(reconcileBasis=true) completes cleanly")
	eq(analyzeCalls, 2, "7a-an025: SyncPortfolio calls AnalyzePortfolio exactly twice (before + after, no middle pass)")
	eq(batchCalls, 1, "7a-an025: SyncPortfolio repairs all 3 BLANK_ITEM rows in 1 batched CorrectBatch call")
	eq(singleCorrectCalls, 0, "7a-an025: SyncPortfolio makes 0 per-row Store.Correct calls when CorrectBatch is present")
	check(bagSlotQueries <= 2, "7a-an025: live bag container slots queried once (no 4x rescan; got " .. tostring(bagSlotQueries) .. ")")
	local blankLeft = 0
	for _, f in ipairs(syncRes.after.findings or {}) do if f.code == "BLANK_ITEM" then blankLeft = blankLeft + 1 end end
	eq(blankLeft, 0, "7a-an025: all 3 resolvable BLANK_ITEM rows repaired cleanly")
	check(syncRes.auditEntry.basisAdjusted >= 1, "7a-an025: direct computeBasisDiffs still aligns excess basis accurately")

	-- AN-038: Tooltips economy override invalidation, ring buffer + O(1) formatJobs queue, and live now() breakdownCtx TTLs
	local tipNow = 1796000000
	hostEnv.setFixtureNow(tipNow)
	MerchantMasterDB.ttEnabled = true
	MerchantMasterDB.anTooltips = true
	MerchantMasterDB.anTooltipInventory = true
	MerchantMasterDB.ttInvByChar = false
	MerchantMasterDB.ttHideEmpty = true
	Store.db.lots[curChar] = { [2447] = { { qty = 5, unit = 100, postedAt = tipNow - 51 * 3600 } } }
	Store.db.inTransitMail = {
		{ id = "tr:an038", fromChar = "Alt", toChar = curChar, econ = econ, sentAt = tipNow - 100, expiresAt = tipNow + 1800, items = { [4306] = 4 }, money = 0 },
	}
	Store.db.inventory[curChar] = { econ = econ, bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {}, updatedAt = tipNow }
	Tooltips.Invalidate()

	local function makeTip()
		local lines = {}
		return {
			_lines = lines,
			AddDoubleLine = function(_, l, r) lines[#lines + 1] = tostring(l or "") .. "|" .. tostring(r or "") end,
			AddLine = function(_, l) lines[#lines + 1] = tostring(l or "") end,
			Show = function() end,
		}
	end
	local function tipHas(t, sub)
		for _, ln in ipairs(t._lines) do if ln:find(sub, 1, true) then return true end end
		return false
	end

	-- Prime at t0 (lot age 51h -> active; transit expires in 30m -> active)
	local t1 = makeTip()
	Tooltips.OnTooltipItem(t1, 2447, 1)
	check(tipHas(t1, "5 total"), "7b-an038: 51h AH lot counted before 52h TTL")

	-- Advance clock +2h on SAME calendar day without bumping Store.version or Inventory.version!
	-- Item 4306 (not yet in prepared cache) must see expired transit mail (0 total, not frozen 4 total!)
	-- And live GetItemBreakdown on cached ctx must expire the 53h AH lot too.
	local verSnap, invVerSnap = Store.version, Inventory.version
	tipNow = tipNow + 2 * 3600
	hostEnv.setFixtureNow(tipNow)
	eq(Store.version, verSnap, "7b-an038 setup: Store.version unchanged")
	eq(Inventory.version, invVerSnap, "7b-an038 setup: Inventory.version unchanged")
	local t2 = makeTip()
	Tooltips.OnTooltipItem(t2, 4306, 1)
	check(not tipHas(t2, "4 total"), "7b-an038: expired inTransitMail excluded via live now() even when Store/Inventory versions unchanged")
	local ctxOld = Inventory.PrepareBreakdownContext(econ, tipNow - 2 * 3600)
	local bdLive = Inventory.GetItemBreakdown(2447, econ, ctxOld, tipNow)
	eq(bdLive.ah, 0, "7b-an038: GetItemBreakdown evaluates 52h AH lot TTL against live nowTs")

	-- Economy override via ResolveEconKey invalidates Tooltips generation even when app.char.economy is unchanged
	local savedResEcon = ns.ResolveEconKey
	local curEconOverride = econ
	ns.ResolveEconKey = function() return curEconOverride end
	Tooltips.Invalidate()
	local tE1 = makeTip()
	Tooltips.OnTooltipItem(tE1, 2447, 1)
	curEconOverride = "PvP-Alliance"
	Store.db.inventory["PvP-Alliance-Forever-PvpAlt"] = { econ = "PvP-Alliance", bags = { [2447] = 9 }, bank = {}, mail = {}, gear = {}, updatedAt = tipNow }
	local tE2 = makeTip()
	Tooltips.OnTooltipItem(tE2, 2447, 1)
	check(tipHas(tE2, "9 total"), "7b-an038: Tooltips generation resolves econ via Store.CurrentCharAndEcon() override")
	ns.ResolveEconKey = savedResEcon

	-- Ring eviction (>512 items) + head/tail formatJobs queue drain cleanly across batched ticks
	local origPrepStats = Model.GetPreparedTooltipStats
	Model.GetPreparedTooltipStats = function() return { avgSell = 100 }, nil, true end
	local origCTimer = _G.C_Timer
	local fmtTimers = {}
	_G.C_Timer = { After = function(_, fn) fmtTimers[#fmtTimers + 1] = fn end }
	Tooltips.Invalidate()
	local ids520 = {}
	for i = 1, 520 do ids520[i] = 50000 + i end
	Tooltips.PrimeItems(ids520)
	local safety = 0
	local tIdx = 1
	while tIdx <= #fmtTimers and safety < 2000 do
		local fn = fmtTimers[tIdx]
		tIdx = tIdx + 1
		safety = safety + 1
		fn()
	end
	_G.C_Timer = origCTimer
	Model.GetPreparedTooltipStats = origPrepStats
	check(safety < 2000, "7b-an038: 520 primed items drain cleanly via O(1) head/tail formatJobs and 512-slot ring buffer")
	local t520 = makeTip()
	Tooltips.OnTooltipItem(t520, 50520, 1)
	check(tipHas(t520, "Avg Sell"), "7b-an038: newest ring entry (50520) served from prepared cache cleanly")
end

---------------------------------------------------------------------------------------------------
-- 8. Phase 3 Regressions: AN-041 (Portfolio basis/bank/guild/bound/deOriginPool),
--    AN-051 (Tooltips active econ, gear, guild bank, Shift stack BE, duplicate Min/Max Sell),
--    AN-052 (ReceiveTransitMail FIFO + nil, legacyCache idsCount/unresolved, GetAllItems filters)
---------------------------------------------------------------------------------------------------
do
	-- AN-041: Bank knowledge guard (empty hostChar.bank={} & unscanned alt), bd.guild in phys, boundCur alt/closed-bank, ConsumeBasis deOriginPool/b.src cleanup
	resetAllState({ playerName = "P3Main", now = 1796500000 })
	local nowTs = hostEnv.getFixtureNow()
	local curChar = app.charKey
	local econ = "Normal-Horde"
	local altChar = "Normal-Horde-Forever-P3BankAlt"

	-- Active char has empty hostChar.bank = {} (as initialized on login) and NO bankAt -> reconcileBasis MUST skip!
	MerchantMasterDB.chars[curChar].bank = {}
	Store.db.inventory[curChar] = { econ = econ, bags = { [4306] = 2 }, bank = {}, mail = {}, gear = {}, updatedAt = nowTs }
	Store.AddBasis(econ, 4306, 10, 1000, nil, "buy")
	local skipEmpty = Inventory.SyncPortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs, reconcileBasis = true, liveBags = { [4306] = 2 }, liveBagSlots = 16 })
	check(skipEmpty and skipEmpty.ok and skipEmpty.auditEntry.basisAdjusted == 0,
		"8a-an041: reconcileBasis skips when active char only has empty hostChar.bank={} and bankAt==nil")
	eq(Store.Basis(econ, 4306), 10, "8a-an041: basis untouched when active char bank unknown")

	-- Active char HAS bankAt, but another alt on the same economy has NO bank knowledge -> reconcileBasis MUST skip!
	Store.db.inventory[curChar].bankAt = nowTs - 10
	Store.db.inventory[altChar] = { econ = econ, bags = {}, bank = {}, mail = {}, gear = {}, updatedAt = nowTs }
	local skipAlt = Inventory.SyncPortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs, reconcileBasis = true, liveBags = { [4306] = 2 }, liveBagSlots = 16 })
	check(skipAlt and skipAlt.ok and skipAlt.auditEntry.basisAdjusted == 0,
		"8a-an041: reconcileBasis skips when an economy alt has no bank knowledge")
	eq(Store.Basis(econ, 4306), 10, "8a-an041: basis untouched when economy alt bank unknown")

	-- Guild bank stock (bd.guild) counts in phys (no false BASIS_EXCESS); alt/closed-bank bound counts in boundCur (no false BASIS_DEFICIT)
	Store.db.inventory[altChar].bankAt = nowTs - 10
	Store.db.inventory[altChar].bank = { [2447] = 5 }
	Store.db.inventory[altChar].boundBank = { [2447] = 5 }
	Store.db.itemStats[econ] = Store.db.itemStats[econ] or {}
	Store.db.itemStats[econ][2447] = { lastSoldTs = nowTs - 100 }
	Inventory.CaptureGuildSnapshot("P3Guild", econ, { { [4306] = 8 } }, 0)
	local repGuild = Inventory.AnalyzePortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs, liveBags = { [4306] = 2 }, liveBagSlots = 16 })
	local sawExcess4306, sawDeficit2447 = false, false
	for _, f in ipairs(repGuild.findings or {}) do
		if f.code == "BASIS_EXCESS" and f.itemID == 4306 then sawExcess4306 = true end
		if f.code == "BASIS_DEFICIT" and f.itemID == 2447 then sawDeficit2447 = true end
	end
	check(not sawExcess4306, "8a-an041: bd.guild (8) + bags (2) == basis (10) emits zero false BASIS_EXCESS")
	check(not sawDeficit2447, "8a-an041: alt boundBank (5) included in boundCur emits zero false BASIS_DEFICIT")

	-- reconcileBasis uses Store.ConsumeBasis so b.src clears at 0 and deOriginPool is trimmed/cleared
	Store.AddBasis(econ, 10940, 4, 400, { srcItemID = 9001, srcName = "Green Axe" }, "de")
	check(Store.db.deOriginPool[econ] and Store.db.deOriginPool[econ][10940] ~= nil, "8a-an041 setup: deOriginPool seeded for 10940")
	local syncDe = Inventory.SyncPortfolio({ char = curChar, econ = econ, bankOpen = false, now = nowTs, reconcileBasis = true, liveBags = { [4306] = 2 }, liveBagSlots = 16 })
	check(syncDe and syncDe.ok and syncDe.auditEntry.basisAdjusted == 1, "8a-an041: reconcileBasis aligns excess DE item when all econ banks known")
	local deQ, _, deSrc = Store.Basis(econ, 10940)
	eq(deQ, 0, "8a-an041: reconciled 10940 basis qty drops to 0")
	eq(deSrc, nil, "8a-an041: reconciled 10940 clears b.src at 0")
	eq(Store.db.deOriginPool[econ] and Store.db.deOriginPool[econ][10940], nil, "8a-an041: reconciled 10940 clears DB.deOriginPool entry")

	-- AN-051: Tooltips active economy filter, entry.gear in charTotal/formatInvCounts, Guild Bank row, Shift stack BE, duplicate Min/Max Sell
	resetAllState({ playerName = "TipP3", now = 1796600000 })
	local tipT = hostEnv.getFixtureNow()
	local tipChar = app.charKey
	local tipEcon = "Normal-Horde"
	MerchantMasterDB.ttEnabled = true
	MerchantMasterDB.anTooltips = true
	MerchantMasterDB.anTooltipInventory = true
	MerchantMasterDB.ttInvByChar = true
	MerchantMasterDB.ttInvHideZero = true
	MerchantMasterDB.ttInvCompact = true
	MerchantMasterDB.ttAccSell = true
	MerchantMasterDB.ttAccBasis = true
	MerchantMasterDB.ttAccBreakEven = true
	MerchantMasterDB.applyAHCut = true
	Store.db.inventory[tipChar] = { econ = tipEcon, bags = { [4306] = 2 }, bank = {}, mail = {}, gear = { [4306] = 1 }, updatedAt = tipT }
	Store.db.inventory["Normal-Alliance-Forever-EnemyAlt"] = { econ = "Normal-Alliance", bags = { [4306] = 50 }, bank = {}, mail = {}, gear = {}, updatedAt = tipT }
	local gTipSnap = Inventory.CaptureGuildSnapshot("HordeGuild", tipEcon, { { [4306] = 4 } }, 0)
	if gTipSnap then gTipSnap.updatedAt = tipT - 10 * 86400 end -- stale >7d

	local savedPrep = Model.GetPreparedTooltipStats
	local savedCostBasis = ns.GetItemCostBasis
	local savedDynCut = ns.GetDynamicAHCut
	local savedShift = _G.IsShiftKeyDown
	local savedFmt = ns.FormatMoneyCompact
	ns.FormatMoneyCompact = function(v) return tostring(math.floor((tonumber(v) or 0) + 0.5)) .. "c" end
	ns.GetDynamicAHCut = function() return 0.05 end
	ns.GetItemCostBasis = function() return 1, "buy", 2, { label = "Your Cost", shortLabel = "Buy" } end
	Model.GetPreparedTooltipStats = function()
		return { avgSell = 500, minSell = 500, maxSell = 500, curBasis = 1 }, nil, true
	end
	Tooltips.Invalidate()

	local function buildTip(id, qty, shiftDown)
		_G.IsShiftKeyDown = function() return shiftDown == true end
		local lines = {}
		local tip = {
			AddDoubleLine = function(_, l, r) lines[#lines + 1] = { l, r } end,
			AddLine = function(_, l) lines[#lines + 1] = { l, "" } end,
		}
		Tooltips.OnTooltipItem(tip, id, qty)
		return lines
	end
	local function findTipLine(lines, sub)
		for _, ln in ipairs(lines) do
			if tostring(ln[1]):find(sub, 1, true) or tostring(ln[2]):find(sub, 1, true) then return ln end
		end
		return nil
	end

	local lines1 = buildTip(4306, 1, false)
	local totLn = findTipLine(lines1, "Total Inventory")
	check(totLn and totLn[2] == "7 total", "8b-an051: Tooltips filters inventory to active econ (2 bags + 1 gear + 4 guild = 7, excluding 50 Alliance; got " .. tostring(totLn and totLn[2]) .. ")")
	local charLn = findTipLine(lines1, "TipP3")
	check(charLn and charLn[2] == "3 (2 bags, 0 bank, 0 mail, 0 AH, 1 gear)",
		"8b-an051: compact formatInvCounts includes entry.gear in charTotal and appends ', 1 gear' (got " .. tostring(charLn and charLn[2]) .. ")")
	local guildLn = findTipLine(lines1, "Guild Bank")
	check(guildLn and guildLn[1]:find("(stale)", 1, true) and guildLn[2] == "4 guild",
		"8b-an051: Guild Bank row rendered with stale marker and '4 guild'")
	check(findTipLine(lines1, "Min / Max Sell") == nil,
		"8b-an051: Min / Max Sell omitted when minSell == maxSell")

	-- Shift stack x20 on 1c basis at 5% AH cut: stack BE = ceil(20/0.95) = 22c (NOT 2c*20 = 40c!)
	local lines20 = buildTip(4306, 20, true)
	local basisLn20 = findTipLine(lines20, "Current Basis")
	check(basisLn20 and basisLn20[2]:find("BE 22c", 1, true) and not basisLn20[2]:find("BE 40c", 1, true),
		"8b-an051: Shift x20 stack break-even computes calcBreakEvenForCost(1*20)=22c instead of 2*20=40c (got " .. tostring(basisLn20 and basisLn20[2]) .. ")")

	-- Verbose format includes ', Gear 1'
	MerchantMasterDB.ttInvCompact = false
	Tooltips.Invalidate()
	local linesVerbose = buildTip(4306, 1, false)
	local charVerbose = findTipLine(linesVerbose, "TipP3")
	check(charVerbose and charVerbose[2] == "Bags 2, Bank 0, Mail 0, In-Transit 0, AH 0, Gear 1",
		"8b-an051: verbose formatInvCounts appends ', Gear 1' when gear > 0")

	Model.GetPreparedTooltipStats = savedPrep
	ns.GetItemCostBasis = savedCostBasis
	ns.GetDynamicAHCut = savedDynCut
	_G.IsShiftKeyDown = savedShift
	ns.FormatMoneyCompact = savedFmt
	Tooltips.Invalidate()

	-- AN-052: ReceiveTransitMail FIFO + nil at 0, legacyCache idsCount & unresolved guard, GetAllItems filters
	resetAllState({ playerName = "P3Inv", now = 1796700000 })
	local t52 = hostEnv.getFixtureNow()
	local c52 = app.charKey
	local e52 = "Normal-Horde"
	-- FIFO partial delivery + nil key cleanup
	Store.db.inTransitMail = {
		{ id = "older", fromChar = "AltA", toChar = c52, econ = e52, sentAt = t52 - 200, expiresAt = t52 + 3600, items = { [4306] = 2 }, money = 500 },
		{ id = "newer", fromChar = "AltB", toChar = c52, econ = e52, sentAt = t52 - 50, expiresAt = t52 + 3600, items = { [4306] = 4 }, money = 0 },
	}
	local recvCount = Inventory.ReceiveTransitMail(c52, { [4306] = 3 })
	eq(recvCount, 3, "8c-an052: ReceiveTransitMail deducts requested 3 units")
	eq(Store.db.inTransitMail[1].id, "older", "8c-an052: older entry with money survives")
	eq(Store.db.inTransitMail[1].items[4306], nil, "8c-an052: depleted item key is set to nil (never 0) and consumed FIFO first")
	eq(Store.db.inTransitMail[2].items[4306], 3, "8c-an052: newer entry loses remaining 1 unit (4 -> 3) in FIFO order")

	-- legacyCache invalidates when MerchantMasterDB.itemIDs mutates in place & never caches unresolved 0-ID entries
	local legChar = "Normal-Horde-Forever-LegacyCacheAlt"
	MerchantMasterDB.chars[legChar] = { name = "LegacyCacheAlt", economy = e52, bags = { ["Mystery Herb"] = 7 } }
	MerchantMasterDB.itemIDs = MerchantMasterDB.itemIDs or {}
	MerchantMasterDB.itemIDs["Mystery Herb"] = nil
	local bdBeforeID = Inventory.GetItemBreakdown(77889, e52)
	eq(bdBeforeID.bags, 0, "8c-an052: unresolved legacy item yields 0 before itemIDs learns it")
	MerchantMasterDB.itemIDs["Mystery Herb"] = 77889 -- in-place mutation of same table reference!
	local bdAfterID = Inventory.GetItemBreakdown(77889, e52)
	eq(bdAfterID.bags, 7, "8c-an052: legacyCache invalidates on in-place itemIDs mutation & uncached unresolved item resolves to 7")

	-- GetAllItems enforces case-insensitive econ, offline filter, lots econ, expired transit, and qty > 0
	local allyLegChar = "Normal-Alliance-Forever-AllyLegAlt"
	MerchantMasterDB.chars[allyLegChar] = { name = "AllyLegAlt", economy = "Normal-Alliance", bags = { ["Mystery Herb"] = 11 } }
	Store.db.inventory[c52] = { econ = e52, bags = { [4306] = 5 }, bank = {}, mail = {}, gear = {}, updatedAt = t52 }
	Store.db.lots[allyLegChar] = { [99001] = { { qty = 3, unit = 100, postedAt = t52 - 60 } } }
	Store.db.inTransitMail = {
		{ id = "exp", fromChar = "Alt", toChar = c52, econ = e52, sentAt = t52 - 5000, expiresAt = t52 - 10, items = { [99002] = 2 }, money = 0 },
		{ id = "zero", fromChar = "Alt", toChar = c52, econ = e52, sentAt = t52 - 100, expiresAt = t52 + 3600, items = { [99003] = 0 }, money = 0 },
	}
	Store.db.guildInventory = {
		["G1|" .. e52] = { econ = e52, tabItems = { [99004] = 0, [99005] = 6 }, updatedAt = t52 },
	}
	local allCaseInsens = Inventory.GetAllItems({ econ = "normal-horde", includeOffline = true })
	local byIDAll = {}
	for _, it in ipairs(allCaseInsens) do byIDAll[it.itemID] = it.total end
	eq(byIDAll[4306], 5, "8c-an052: GetAllItems matches filters.econ case-insensitively ('normal-horde')")
	eq(byIDAll[77889], 7, "8c-an052: GetAllItems includes Horde legacy offline alt (7) and excludes Alliance alt (11)")
	eq(byIDAll[99001], nil, "8c-an052: GetAllItems enforces filters.econ on root.lots (excludes Alliance lot)")
	eq(byIDAll[99002], nil, "8c-an052: GetAllItems excludes expired inTransitMail items")
	eq(byIDAll[99003], nil, "8c-an052: GetAllItems excludes 0-qty inTransitMail items")
	eq(byIDAll[99004], nil, "8c-an052: GetAllItems excludes 0-qty guild tabItems")
	eq(byIDAll[99005], 6, "8c-an052: GetAllItems includes positive guild tabItems")

	local allOnlineOnly = Inventory.GetAllItems({ econ = e52, includeOffline = false })
	local byIDOnline = {}
	for _, it in ipairs(allOnlineOnly) do byIDOnline[it.itemID] = it.total end
	eq(byIDOnline[77889], nil, "8c-an052: GetAllItems(includeOffline=false) excludes offline hostChars through PrepareBreakdownContext")
	eq(byIDOnline[4306], 5, "8c-an052: GetAllItems(includeOffline=false) retains scanned DB.inventory items")
end

-- ============================================================================
-- 9. Paginated Mailbox Persistence, [MAILBOX_OVERFLOW] Finding & SyncPortfolio Basis Guard
-- ============================================================================
do
	local pChar, pEcon = Store.CurrentCharAndEcon()
	local t9 = 1700300000
	_G.time = function() return t9 end
	_G.MerchantMasterLedgerDB.inventory = _G.MerchantMasterLedgerDB.inventory or {}
	_G.MerchantMasterLedgerDB.inventory[pChar] = nil
	_G.MerchantMasterLedgerDB.ownedAuctions = _G.MerchantMasterLedgerDB.ownedAuctions or {}
	_G.MerchantMasterLedgerDB.ownedAuctions[pChar] = nil
	_G.MerchantMasterLedgerDB.lots = _G.MerchantMasterLedgerDB.lots or {}
	_G.MerchantMasterLedgerDB.lots[pChar] = {}
	_G.MerchantMasterLedgerDB.basis = _G.MerchantMasterLedgerDB.basis or {}
	_G.MerchantMasterLedgerDB.basis[pEcon] = {}

	-- 9a) AcceptMailboxSnapshot persists mailPaginated, mailVisible, mailTotal, ahMailGold, ahSellerQty, ahReturnMail
	local ver0 = Inventory.version
	local snap9 = Inventory.AcceptMailboxSnapshot({
		items = { [2447] = 4 },
		visibleInbox = 50,
		totalInbox = 75,
		paginated = true,
		inboxPlayerMoney = 1234,
		inboxAHSellerMoney = 9500,
		ahSellerQty = { [4306] = 2 },
		ahReturnMail = { [2447] = 4 },
	})
	check(snap9 ~= nil and snap9.mailPaginated == true and snap9.mailVisible == 50 and snap9.mailTotal == 75,
		"9a: AcceptMailboxSnapshot persists mailPaginated=true, mailVisible=50, mailTotal=75")
	eq(snap9.ahMailGold, 9500, "9a: AcceptMailboxSnapshot persists ahMailGold=9500")
	eq(snap9.ahSellerQty and snap9.ahSellerQty[4306], 2, "9a: AcceptMailboxSnapshot persists ahSellerQty[4306]=2")
	eq(snap9.ahReturnMail and snap9.ahReturnMail[2447], 4, "9a: AcceptMailboxSnapshot persists ahReturnMail[2447]=4")
	check(Inventory.version > ver0, "9a: AcceptMailboxSnapshot bumps Inventory.version")

	-- 9b) ScanCurrentChar preserves all paginated/AH-mail metadata intact without spurious version bump
	local afterScan = Inventory.ScanCurrentChar({ char = pChar, econ = pEcon, bags = {}, boundBags = {}, bank = {}, boundBank = {}, skipGear = true })
	eq(afterScan.mailPaginated, true, "9b: ScanCurrentChar preserves mailPaginated=true")
	eq(afterScan.mailVisible, 50, "9b: ScanCurrentChar preserves mailVisible=50")
	eq(afterScan.mailTotal, 75, "9b: ScanCurrentChar preserves mailTotal=75")
	eq(afterScan.ahMailGold, 9500, "9b: ScanCurrentChar preserves ahMailGold=9500")
	eq(afterScan.ahSellerQty and afterScan.ahSellerQty[4306], 2, "9b: ScanCurrentChar preserves ahSellerQty[4306]=2")
	eq(afterScan.ahReturnMail and afterScan.ahReturnMail[2447], 4, "9b: ScanCurrentChar preserves ahReturnMail[2447]=4")
	local verBeforeScan2 = Inventory.version
	Inventory.ScanCurrentChar({ char = pChar, econ = pEcon, bags = {}, boundBags = {}, bank = {}, boundBank = {}, skipGear = true })
	eq(Inventory.version, verBeforeScan2, "9b: identical ScanCurrentChar with preserved mail metadata does not bump version")

	-- 9c) DeductAHMailGold and DeductAHReturnMail decrement cleanly
	local deducted = Inventory.DeductAHMailGold(pChar, 4500, 4306, 1)
	eq(deducted, 4500, "9c: DeductAHMailGold returns deducted 4500c")
	eq(_G.MerchantMasterLedgerDB.inventory[pChar].ahMailGold, 5000, "9c: ahMailGold decremented 9500 -> 5000")
	eq(_G.MerchantMasterLedgerDB.inventory[pChar].ahSellerQty[4306], 1, "9c: ahSellerQty[4306] decremented 2 -> 1")
	local retTaken = Inventory.DeductAHReturnMail(pChar, 2447, 4)
	eq(retTaken, 4, "9c: DeductAHReturnMail returns deducted 4 units")
	eq(_G.MerchantMasterLedgerDB.inventory[pChar].ahReturnMail, nil, "9c: depleted ahReturnMail table clears to nil")

	-- 9d) AnalyzePortfolio emits [MAILBOX_OVERFLOW] warning finding when mailPaginated == true
	_G.MerchantMasterLedgerDB.inventory[pChar].bankAt = t9
	_G.MerchantMasterLedgerDB.basis[pEcon] = { [765] = { qty = 10, avg = 500 } } -- 10 units in basis, 0 visible (hidden behind slot 50)
	local auditOv = Inventory.AnalyzePortfolio({ char = pChar, econ = pEcon, now = t9, bankOpen = true })
	local sawOverflow, overflowReason = false, ""
	for _, f in ipairs(auditOv.findings or {}) do
		if f.code == "MAILBOX_OVERFLOW" and f.char == pChar then
			sawOverflow = true
			overflowReason = tostring(f.reason or "")
		end
	end
	check(sawOverflow and overflowReason:find("50/75", 1, true) ~= nil,
		"9d: AnalyzePortfolio emits [MAILBOX_OVERFLOW] finding with 50/75 counts (got '" .. overflowReason .. "')")

	-- 9e) SyncPortfolio({ reconcileBasis = true }) hard-skips basis write-offs under mailPaginated == true (even with bankOpen == true!)
	local syncRes = Inventory.SyncPortfolio({ char = pChar, econ = pEcon, now = t9, bankOpen = true, reconcileBasis = true })
	eq(_G.MerchantMasterLedgerDB.basis[pEcon][765].qty, 10,
		"9e: SyncPortfolio({ reconcileBasis = true }) preserves basis qty=10 under mailPaginated == true")
	local sawSkipMsg = false
	for _, act in ipairs(syncRes.actions or {}) do
		if tostring(act):find("mailbox overflow", 1, true) then sawSkipMsg = true end
	end
	check(sawSkipMsg, "9e: SyncPortfolio reports mailbox overflow skip reason in actions")

	-- 9f) Review Finding #5: Store.MergeCharKey copies pagination & AH-mail metadata even when oldInv.mail == {} and dstHadMailScan == false,
	--     and Store.ListPendingCharMerges (charHasStoredInventory) recognizes alias holding only ahMailGold / mailPaginated
	local oldAlias = "Normal-Horde-Forever-Bram"
	local newCanon = "Normal-Horde-Forever-Bram Iron"
	_G.MerchantMasterDB.chars = _G.MerchantMasterDB.chars or {}
	_G.MerchantMasterDB.chars[oldAlias] = { name = "Bram", economy = pEcon, faction = "Horde", bags = {}, bank = {}, mail = {}, gear = {} }
	_G.MerchantMasterDB.chars[newCanon] = { name = "Bram Iron", economy = pEcon, faction = "Horde", bags = {}, bank = {}, mail = {}, gear = {} }
	_G.MerchantMasterLedgerDB.inventory[oldAlias] = {
		econ = pEcon,
		bags = {}, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {},
		mailAt = t9 - 30,
		mailPaginated = true,
		mailVisible = 50,
		mailTotal = 75,
		ahMailGold = 28500,
		ahSellerQty = { [7506] = 3 },
		ahSellerGoldByItem = { [7506] = 28500 },
		ahReturnMail = { [2447] = 4 },
		ahExpiredMail = { [2447] = 4 },
		closedCancelMailQty = { [4306] = 2 },
	}
	_G.MerchantMasterLedgerDB.inventory[newCanon] = {
		econ = pEcon,
		bags = { [2447] = 1 }, bank = {}, mail = {}, gear = {}, boundBags = {}, boundBank = {},
		mailAt = nil,
	}
	local pendingMerges = Store.ListPendingCharMerges(_G.MerchantMasterDB.chars, { includeDismissed = true })
	local sawBramMerge = false
	for _, pm in ipairs(pendingMerges or {}) do
		if pm.oldKey == oldAlias and pm.suggestedKey == newCanon and pm.hasInventory == true then sawBramMerge = true end
	end
	check(sawBramMerge, "9f: ListPendingCharMerges (charHasStoredInventory) detects alias holding only ahMailGold/mailPaginated")
	local okMerge5 = Store.MergeCharKey(oldAlias, newCanon, _G.MerchantMasterDB.chars)
	local mergedInv = _G.MerchantMasterLedgerDB.inventory[newCanon]
	check(okMerge5 == true and mergedInv ~= nil
		and mergedInv.ahMailGold == 28500
		and mergedInv.mailPaginated == true
		and mergedInv.mailVisible == 50
		and mergedInv.mailTotal == 75
		and mergedInv.mailAt == (t9 - 30)
		and mergedInv.ahSellerQty and mergedInv.ahSellerQty[7506] == 3
		and mergedInv.ahSellerGoldByItem and mergedInv.ahSellerGoldByItem[7506] == 28500
		and mergedInv.ahReturnMail and mergedInv.ahReturnMail[2447] == 4
		and mergedInv.ahExpiredMail and mergedInv.ahExpiredMail[2447] == 4
		and mergedInv.closedCancelMailQty and mergedInv.closedCancelMailQty[4306] == 2,
		"9f: Store.MergeCharKey copies mailAt, mailPaginated, mailVisible, mailTotal, ahMailGold, and AH mail maps onto newKey")
end

print(string.format("Inventory snapshots suite: %d assertions, 0 failures", assertions))
