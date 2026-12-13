-- Offline Lua 5.1 Verification Suite for MM Buy (AHBuyEngine + UI_AHBuyTab)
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

local function loadAddonFileIfMissing(field, relPath)
	if ns[field] ~= nil then return end
	local fn, err = loadfile(addonDir .. relPath)
	check(fn ~= nil, "loadfile " .. relPath .. " failed: " .. tostring(err))
	fn("MerchantMaster", ns)
	check(ns[field] ~= nil, relPath .. " must export ns." .. field)
end

loadAddonFileIfMissing("AHChrome", "UI_AHChrome.lua")
loadAddonFileIfMissing("AHBuyEngine", "AHBuyEngine.lua")
loadAddonFileIfMissing("AHBuyTab", "UI_AHBuyTab.lua")

local eng = ns.AHBuyEngine
local tab = ns.AHBuyTab
local ch = ns.AHChrome
local of = ns.MarketScan and ns.MarketScan.OrderFlow
local app = ns.app

---------------------------------------------------------------------------------------------------
-- 1. Lua 5.1 Bytecode Limit Inspector (<= 180/200 locals, <= 52/60 upvalues)
---------------------------------------------------------------------------------------------------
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

	local maxLocals = 0
	local maxUpvalues = 0
	local maxStack = 0
	local protoCount = 0

	local function readProto()
		protoCount = protoCount + 1
		skipStr() -- source
		readInt(intSize) -- linedefined
		readInt(intSize) -- lastlinedefined
		local nups = readU8()
		local numparams = readU8()
		local _isVararg = readU8()
		local stackSize = readU8()
		if nups > maxUpvalues then maxUpvalues = nups end
		if stackSize > maxStack then maxStack = stackSize end

		-- code
		local codeN = readInt(intSize)
		pos = pos + codeN * instSize
		-- constants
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
		-- nested protos
		local subN = readInt(intSize)
		for _ = 1, subN do
			readProto()
		end
		-- lineinfo
		local lineN = readInt(intSize)
		pos = pos + lineN * intSize
		-- locvars (exact peak concurrent locals via startpc/endpc sweep)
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
		if cur > maxLocals then maxLocals = cur end
		for i = 1, #events do
			cur = cur + events[i].d
			if cur > maxLocals then maxLocals = cur end
		end
		-- upvalue names
		local upNameN = readInt(intSize)
		for _ = 1, upNameN do
			skipStr()
		end
	end

	readProto()
	return {
		protos = protoCount,
		maxLocals = maxLocals,
		maxUpvalues = maxUpvalues,
		maxStack = maxStack,
	}
end

local bcEngine = inspectLua51Bytecode(addonDir .. "AHBuyEngine.lua")
local bcUI = inspectLua51Bytecode(addonDir .. "UI_AHBuyTab.lua")
check(bcEngine.maxLocals <= 180, "AHBuyEngine maxLocals <= 180, got " .. bcEngine.maxLocals)
check(bcEngine.maxUpvalues <= 52, "AHBuyEngine maxUpvalues <= 52, got " .. bcEngine.maxUpvalues)
check(bcUI.maxLocals <= 180, "UI_AHBuyTab maxLocals <= 180, got " .. bcUI.maxLocals)
check(bcUI.maxUpvalues <= 52, "UI_AHBuyTab maxUpvalues <= 52, got " .. bcUI.maxUpvalues)

---------------------------------------------------------------------------------------------------
-- 2. Test Harness Mocks (Modern AH, LibAHTab, Money, Time, Focus, Combat, Overrides)
---------------------------------------------------------------------------------------------------
local mockNow = 5000.0
local mockMoney = 500000 -- 50g
local mockQuoteRem = 60
local mockInCombat = false
local mockKeyFocus = nil
local overrideLog = {}
local activeOverrideBtn = nil
local callLog = {}

_G.GetTime = function() return mockNow end
_G.GetMoney = function() return mockMoney end
_G.InCombatLockdown = function() return mockInCombat end
_G.GetCurrentKeyBoardFocus = function() return mockKeyFocus end
_G.SetOverrideBindingClick = function(owner, prio, key, btnName, mouseBtn)
	overrideLog[#overrideLog + 1] = { op = "set", key = key, btn = btnName }
	activeOverrideBtn = btnName
end
_G.ClearOverrideBindings = function(owner)
	overrideLog[#overrideLog + 1] = { op = "clear" }
	activeOverrideBtn = nil
end

-- Build a full AuctionHouseFrame with Tabs + SetDisplayMode for LibAHTab attachment
local ahf = hostEnv.makeWidget("Frame", "AuctionHouseFrame", _G.UIParent)
ahf:SetSize(1080, 620)
ahf.Tabs = {
	hostEnv.makeWidget("Button", "AHTabBuy", ahf),
	hostEnv.makeWidget("Button", "AHTabSell", ahf),
	hostEnv.makeWidget("Button", "AHTabAuctions", ahf),
}
ahf.SetDisplayMode = function(self, mode) self._displayMode = mode end
ahf.SetTitle = function(self, title) self._title = title end
ahf.SearchBar = hostEnv.makeWidget("Frame", nil, ahf)
ahf.SearchBar.FilterButton = hostEnv.makeWidget("Button", nil, ahf.SearchBar)
ahf.SearchBar.SearchBox = hostEnv.makeWidget("EditBox", nil, ahf.SearchBar)
_G.AuctionHouseFrame = ahf
ahf:Show()

local mockBrowsePages = {
	[1] = {
		{ itemKey = { itemID = 2447, itemLevel = 1, itemSuffix = 0 }, totalQuantity = 320, minPrice = 100 },
		{ itemKey = { itemID = 19019, itemLevel = 60, itemSuffix = 0 }, totalQuantity = 2, minPrice = 25000 },
	},
	[2] = {
		{ itemKey = { itemID = 2449, itemLevel = 1, itemSuffix = 0 }, totalQuantity = 140, minPrice = 220 },
	},
}
local mockHasFullBrowse = false
local mockKeyInfo = {
	[2447] = { itemName = "Peacebloom", quality = 1, iconFileID = 134187, isCommodity = true },
	[2449] = { itemName = "Earthroot", quality = 1, iconFileID = 134185, isCommodity = true },
	[19019] = { itemName = "Thunderfury Blade", quality = 4, iconFileID = 135340, isCommodity = false },
	[31001] = { itemName = "Vendor Vial", quality = 1, iconFileID = 132379, isCommodity = true },
}
local mockCommResults = {}
local mockItemResults = {}
local browseQueries = {}
local searchQueries = {}
local moreBrowseCalls = 0
local startCommCalls = {}
local confirmCommCalls = {}
local cancelCommCalls = 0
local placeBidCalls = {}

_G.C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return true end,
	IsUsingLegacyAuctionClient = function() return false end,
	MakeItemKey = function(id, ilvl, suf)
		return { itemID = id, itemLevel = ilvl or 0, itemSuffix = suf or 0 }
	end,
	GetItemKeyInfo = function(k)
		return k and mockKeyInfo[k.itemID] or nil
	end,
	GetItemCommodityStatus = function(id)
		local ki = mockKeyInfo[id]
		if ki and ki.isCommodity then return 2 end
		return 1
	end,
	SendBrowseQuery = function(q)
		browseQueries[#browseQueries + 1] = q
	end,
	GetBrowseResults = function()
		return mockBrowsePages[1]
	end,
	HasFullBrowseResults = function()
		return mockHasFullBrowse
	end,
	RequestMoreBrowseResults = function()
		moreBrowseCalls = moreBrowseCalls + 1
	end,
	SendSearchQuery = function(key, sorts, separateOwner)
		searchQueries[#searchQueries + 1] = { key = key, sorts = sorts, separateOwner = separateOwner }
	end,
	GetNumCommoditySearchResults = function(itemID)
		return mockCommResults[itemID] and #mockCommResults[itemID] or 0
	end,
	GetCommoditySearchResultInfo = function(itemID, idx)
		return mockCommResults[itemID] and mockCommResults[itemID][idx] or nil
	end,
	GetCommoditySearchResultsQuantity = function(itemID)
		local sum = 0
		for _, r in ipairs(mockCommResults[itemID] or {}) do sum = sum + (r.quantity or 0) end
		return sum
	end,
	GetNumItemSearchResults = function(key)
		local id = key and key.itemID
		return (id and mockItemResults[id]) and #mockItemResults[id] or 0
	end,
	GetItemSearchResultInfo = function(key, idx)
		local id = key and key.itemID
		return (id and mockItemResults[id]) and mockItemResults[id][idx] or nil
	end,
	StartCommoditiesPurchase = function(itemID, qty)
		startCommCalls[#startCommCalls + 1] = { itemID = itemID, qty = qty }
		callLog[#callLog + 1] = "StartCommoditiesPurchase:" .. tostring(itemID) .. ":" .. tostring(qty)
	end,
	ConfirmCommoditiesPurchase = function(itemID, qty)
		confirmCommCalls[#confirmCommCalls + 1] = { itemID = itemID, qty = qty }
		callLog[#callLog + 1] = "ConfirmCommoditiesPurchase:" .. tostring(itemID) .. ":" .. tostring(qty)
		-- Simulate CartBuyer's secure hook running synchronously on ConfirmCommoditiesPurchase
		if app.cartBuyer and app.cartBuyer.OnCommodityPurchaseConfirmed then
			app.cartBuyer.OnCommodityPurchaseConfirmed(itemID, qty)
		end
	end,
	CancelCommoditiesPurchase = function()
		cancelCommCalls = cancelCommCalls + 1
		callLog[#callLog + 1] = "CancelCommoditiesPurchase"
	end,
	GetQuoteDurationRemaining = function()
		return mockQuoteRem
	end,
	PlaceBid = function(auctionID, amount)
		placeBidCalls[#placeBidCalls + 1] = { auctionID = auctionID, amount = amount }
		callLog[#callLog + 1] = "PlaceBid:" .. tostring(auctionID) .. ":" .. tostring(amount)
		-- Simulate CartBuyer's secure hook running synchronously on PlaceBid
		if app.cartBuyer and app.cartBuyer.OnItemBidPlaced then
			app.cartBuyer.OnItemBidPlaced(auctionID, amount)
		end
	end,
}

-- Wrap Analytics.Capture.CacheAuctionInfo to assert seeding order before PlaceBid
local capSeedCalls = {}
local origCacheAuctionInfo = ns.Analytics and ns.Analytics.Capture and ns.Analytics.Capture.CacheAuctionInfo
if ns.Analytics and ns.Analytics.Capture then
	ns.Analytics.Capture.CacheAuctionInfo = function(info, fallbackKey)
		capSeedCalls[#capSeedCalls + 1] = { auctionID = info and info.auctionID, itemKey = fallbackKey }
		callLog[#callLog + 1] = "CacheAuctionInfo:" .. tostring(info and info.auctionID)
		if origCacheAuctionInfo then
			return origCacheAuctionInfo(info, fallbackKey)
		end
		return true
	end
end

-- Seed synthetic snapshots & 7d trend so Pricing + Sparkline are deterministic
hostEnv.loadSyntheticSnapshots({
	items = {
		[2447] = { minBuyout = 100, marketValue = 120, historical = 115, qty = 320, dailySold = 45.5 },
		[19019] = { minBuyout = 25000, marketValue = 30000, historical = 28000, qty = 2, dailySold = 1.2 },
		[31001] = { minBuyout = 500, marketValue = 500, historical = 500, qty = 80, dailySold = 10.0 },
	},
})

-- Seed alt character for Own-Alt detection (AHChrome.BuildOwnAltSet)
_G.MerchantMasterDB = _G.MerchantMasterDB or {}
_G.MerchantMasterDB.chars = _G.MerchantMasterDB.chars or {}
_G.MerchantMasterDB.chars["Normal-Horde-BankAlt"] = { name = "BankAlt", bags = { ["Peacebloom"] = 12 } }
_G.MerchantMasterDB.includeAlts = true

---------------------------------------------------------------------------------------------------
-- 3. Tab Attachment, LibAHTab Registration & Order
---------------------------------------------------------------------------------------------------
if ns.AHSellTab and ns.AHSellTab.EnsureAttached then
	ns.AHSellTab.EnsureAttached()
end
check(tab.EnsureAttached() == true, "AHBuyTab.EnsureAttached succeeds")
check(tab.frame ~= nil and tab.frame:GetName() == "MerchantMasterAHBuyTabFrame", "AHBuyTab.frame created")
check(tab.tabButton ~= nil and tab.tabButton:GetName() == "LibAHFrame-1.0-MerchantMaster_Buy", "AHBuyTab.tabButton registered via LibAHTab")
check(tab.SelectTab() == true and tab.IsShown() == true, "AHBuyTab.SelectTab shows tab")

---------------------------------------------------------------------------------------------------
-- 4. AHChannel("ah_buy") Preemption & Isolation vs CartBuyer / orderFlow.stages.ah
---------------------------------------------------------------------------------------------------
-- Pretend market_scan holds channel -> ah_buy must preempt it cleanly
ns.AHChannel.Reset()
local okMs = ns.AHChannel.TryAcquire("market_scan", "browse")
check(okMs == true and ns.AHChannel.GetOwner() == "market_scan", "market_scan initially owns AHChannel")

-- Load an active Shopping Cart item into orderFlow.stages.ah so we verify ZERO mutation/interference!
of.LoadFromShoppingRows({
	{ name = "Peacebloom", itemID = 2447, qty = 10, ahUnitPrice = 100 },
	{ name = "Thunderfury Blade", itemID = 19019, qty = 1, ahUnitPrice = 25000 },
}, { title = "Test Cart" })
local ofSt = of.GetState()
ofSt.active = true
ofSt.activeStage = "ah"
check(#ofSt.stages.ah.items == 2 and ofSt.stages.ah.items[1].remaining == 10, "Cart seeded with 10 Peacebloom + 1 Thunderfury")

-- Browse search preempts market_scan and acquires ah_buy
local okBrowse = eng.SearchBrowse("Peace")
check(okBrowse == true, "SearchBrowse succeeds")
check(ns.AHChannel.GetOwner() == "ah_buy", "AHChannel acquired as ah_buy (preempted market_scan)")
check(#browseQueries == 1 and browseQueries[1].searchString == "Peace", "SendBrowseQuery received search string")

-- AUCTION_HOUSE_BROWSE_RESULTS_UPDATED populates page 1 and detects HasMoreBrowseResults
eng.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
check(ns.AHChannel.GetOwner() == nil, "AHChannel released cleanly after browse idle")
local srcSearch = eng.GetSourceItems("search")
check(#srcSearch == 2 and srcSearch[1].itemID == 2447, "Browse page 1 ingested 2 items")
check(eng.HasMoreBrowseResults() == true, "HasMoreBrowseResults true while HasFullBrowseResults() == false")

-- Pagination: RequestMoreBrowseResults + AUCTION_HOUSE_BROWSE_RESULTS_ADDED
check(eng.LoadMoreBrowseResults() == true and moreBrowseCalls == 1, "LoadMoreBrowseResults invokes RequestMoreBrowseResults")
mockHasFullBrowse = true
eng.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", mockBrowsePages[2])
srcSearch = eng.GetSourceItems("search")
check(#srcSearch == 3 and srcSearch[3].itemID == 2449, "Browse page 2 appended Earthroot")
check(eng.HasMoreBrowseResults() == false, "HasMoreBrowseResults false after full browse")

-- ITEM_KEY_ITEM_INFO_RECEIVED updates cached name/quality on browse row
mockKeyInfo[2449] = { itemName = "Earthroot Deluxe", quality = 2, iconFileID = 134185, isCommodity = true }
check(eng.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 2449) == true, "ITEM_KEY_ITEM_INFO_RECEIVED handled")
check(srcSearch[3].name == "Earthroot Deluxe" and srcSearch[3].quality == 2, "Browse row updated from ITEM_KEY_ITEM_INFO_RECEIVED")

-- Cart read-only source, Watchlist source, Recent cap 25
local cartSrc = eng.GetSourceItems("cart")
check(#cartSrc == 2 and cartSrc[1].itemID == 2447 and cartSrc[1].remaining == 10, "Cart source reads Shopping Cart read-only")
if ns.Watchlist and ns.Watchlist.Add then
	ns.Watchlist.Add({ kind = "item", itemID = 2447, name = "Peacebloom" })
	local wlSrc = eng.GetSourceItems("watchlist")
	check(#wlSrc >= 1, "Watchlist source pulls from ns.Watchlist")
end
for rid = 90001, 90030 do
	eng.SelectItem(rid, { noQuery = true })
end
local recentSrc = eng.GetSourceItems("recent")
check(#recentSrc == 25, "Recent list capped at 25 (got " .. #recentSrc .. ")")
check(recentSrc[1].itemID == 90030 and recentSrc[25].itemID == 90006, "Recent list keeps newest 25 in order")
check(#_G.MerchantMasterDB.ahBuy.recent == 25, "Recent list persisted under MerchantMasterDB.ahBuy.recent")

---------------------------------------------------------------------------------------------------
-- 5. Commodity 2-Step Buying: Forever 1c Math, Cumulative Row Select, >=50% Spike, Drift, Expiry
---------------------------------------------------------------------------------------------------
local genBefore = eng.GetState().queryGen
check(eng.SelectItem(cartSrc[1]) == true, "SelectItem from cart source succeeds")
check(eng.GetState().queryGen == genBefore + 1, "queryGen incremented monotonically")
check(searchQueries[#searchQueries].sorts[1].sortOrder == 0, "Commodity search uses Price sortOrder (0)")

-- Stale response for wrong itemID must be ignored
mockCommResults[9999] = { { unitPrice = 50, quantity = 10 } }
check(eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 9999) == false, "Stale commodity result for wrong itemID rejected")

-- Live commodity tiers for Peacebloom (2447):
-- Tier 1: 101c x 5 (3 owned by player -> only 2 buyable!)
-- Tier 2: 102c x 3 (0 owned -> 3 buyable; cumBuyable = 5)
-- Tier 3: 160c x 10 (0 owned -> 10 buyable; cumBuyable = 15; 160/101 = 1.584 >= 1.5 -> >=50% spread!)
mockCommResults[2447] = {
	{ unitPrice = 101, quantity = 5, numOwnerItems = 3, containsOwnerItem = true },
	{ unitPrice = 102, quantity = 3, numOwnerItems = 0, containsOwnerItem = false },
	{ unitPrice = 160, quantity = 10, numOwnerItems = 0, containsOwnerItem = false },
}
check(eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447) == true, "Commodity results ingested for 2447")
local st = eng.GetState()
check(#st.commodityListings == 3 and st.totalBuyableQty == 15, "Total buyable qty excludes 3 numOwnerItems (5-3+3+10=15)")

-- Clicking tier 2 sets cumulative buyable qty = 2 + 3 = 5 (excluding player's 3!)
check(eng.SelectCommodityTier(2) == true, "SelectCommodityTier(2) succeeds")
check(st.selectedQty == 5, "Tier 2 cumulative buyable qty = 5 (excluding numOwnerItems)")

-- WoW Forever 1c precision: qty=3 -> 2@101c + 1@102c = 304c -> ceil(304/3) = 102c (NOT 200c!)
eng.SetQuantity(3)
local cost3 = eng.GetCommodityCost()
check(cost3.totalPrice == 304 and cost3.unitPrice == 102, "Forever 1c precision: 304c / 3 = ceil 102c (got " .. cost3.unitPrice .. ")")
check(cost3.hasWideSpread == false, "101c..102c spread is <50%")

-- Quick-qty pills: 1, 5, 20 (clamped to 15), Stack (20->15), All Cheap (tiers <= 120c -> 5)
check(eng.SetQuickQuantity("1") == 1, "Quick pill 1 -> 1")
check(eng.SetQuickQuantity("5") == 5, "Quick pill 5 -> 5")
check(eng.SetQuickQuantity("20") == 15, "Quick pill 20 clamped to totalBuyable 15")
check(eng.SetQuickQuantity("stack") == 15, "Quick pill Stack clamped to 15")
check(eng.SetQuickQuantity("all_cheap") == 5, "Quick pill All Cheap selects tiers 1+2 = 5")

-- Clicking tier 3 selects qty=15 spanning 101c..160c (58.4% spread >= 50%)
eng.SelectCommodityTier(3)
check(st.selectedQty == 15, "Tier 3 selects cumulative buyable qty 15")
local cost15 = eng.GetCommodityCost()
check(cost15.hasWideSpread == true, "101c -> 160c triggers >= 50% wide spread guard")

-- Step 1 click 1: morphs Buy button to inline spike confirmation WITHOUT calling StartCommoditiesPurchase
local scBefore = #startCommCalls
local ok1, err1 = eng.ExecutePrimaryAction()
check(ok1 == false and err1 == "confirm_spike", "First click on >=50% spread arms inline confirmation")
check(#startCommCalls == scBefore, "StartCommoditiesPurchase NOT called before spike confirmation")
local paSpike = eng.GetPrimaryAction()
check(paSpike.style == "warning" and paSpike.label:find("Spike", 1, true) ~= nil, "Buy button morphed to Spike Confirm?")

-- Step 1 click 2: confirms spike and calls StartCommoditiesPurchase(2447, 15)
local ok2 = eng.ExecutePrimaryAction()
check(ok2 == true and #startCommCalls == scBefore + 1, "Second click calls StartCommoditiesPurchase")
check(startCommCalls[#startCommCalls].itemID == 2447 and startCommCalls[#startCommCalls].qty == 15, "StartCommoditiesPurchase args exact")
check(ns.AHChannel.GetOwner() == "ah_buy", "AHChannel held as ah_buy while quoting")

-- Editing qty mid-quote automatically calls CancelCommoditiesPurchase()
local canBefore = cancelCommCalls
eng.SetQuantity(4)
check(cancelCommCalls == canBefore + 1 and st.quote == nil, "Qty edit automatically calls CancelCommoditiesPurchase()")

-- Re-quote qty=4 (cost = 2*101 + 2*102 = 406c, expected unit = ceil(406/4) = 102c)
check(eng.ExecutePrimaryAction() == true, "StartCommoditiesPurchase for qty=4")

-- COMMODITY_PRICE_UPDATED with upward drift (102c -> 125c) -> inline Price Jump! Confirm? morph
eng.HandleEvent("COMMODITY_PRICE_UPDATED", 125, 500)
local paJump = eng.GetPrimaryAction()
check(st.quote and st.quote.state == "price_jump", "Quote drift moves state to price_jump")
check(paJump.label == "Price Jump! Confirm?" and paJump.style == "warning", "Button morphs to Price Jump! Confirm?")

-- Quote expiry check right before ConfirmCommoditiesPurchase
mockQuoteRem = 0
canBefore = cancelCommCalls
local confBefore = #confirmCommCalls
local okExp, errExp = eng.ExecutePrimaryAction()
check(okExp == false and errExp == "quote_expired", "Expired quote (GetQuoteDurationRemaining <= 0) blocks Confirm")
check(#confirmCommCalls == confBefore and cancelCommCalls == canBefore + 1, "Expired quote cancels cleanly without confirming")

-- COMMODITY_PRICE_UNAVAILABLE cancels cleanly
mockQuoteRem = 60
check(eng.ExecutePrimaryAction() == true, "Re-quote qty=4")
canBefore = cancelCommCalls
eng.HandleEvent("COMMODITY_PRICE_UNAVAILABLE")
check(cancelCommCalls == canBefore + 1 and st.quote == nil, "COMMODITY_PRICE_UNAVAILABLE cancels quote")

-- Full clean 2-step purchase + CartBuyer non-interference check!
check(eng.ExecutePrimaryAction() == true, "Start clean quote for qty=4")
eng.HandleEvent("COMMODITY_PRICE_UPDATED", 102, 406)
local paReady = eng.GetPrimaryAction()
check(paReady.label == "Confirm Buy [Space]" and paReady.style == "confirm", "Clean quote arms Confirm Buy [Space]")
confBefore = #confirmCommCalls
check(eng.ExecutePrimaryAction() == true and #confirmCommCalls == confBefore + 1, "Step 2 fires ConfirmCommoditiesPurchase")
-- Dispatch through BOTH MarketScan AND AHBuyEngine (exact live WoW path)
ns.MarketScan.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
eng.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(ofSt.stages.ah.items[1].remaining == 10 and ofSt.stages.ah.items[1].bought == 0,
	"CRITICAL: MM Buy ConfirmCommoditiesPurchase did NOT decrement Shopping Cart remaining (still 10)")

-- CancelCommoditiesPurchase cleanup on HideTab() and AUCTION_HOUSE_CLOSED
eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
eng.SetQuantity(2)
check(eng.ExecutePrimaryAction() == true, "Start quote before HideTab")
canBefore = cancelCommCalls
tab.HideTab()
check(cancelCommCalls == canBefore + 1 and st.quote == nil, "HideTab cancels active commodity quote")
check(ns.AHChannel.GetOwner() == nil, "HideTab releases AHChannel(ah_buy)")

tab.SelectTab()
eng.SetQuantity(2)
check(eng.ExecutePrimaryAction() == true, "Start quote before AUCTION_HOUSE_CLOSED")
canBefore = cancelCommCalls
tab.OnAuctionHouseClosed()
check(cancelCommCalls == canBefore + 1 and st.quote == nil, "AUCTION_HOUSE_CLOSED cancels active commodity quote")
check(ns.AHChannel.GetOwner() == nil, "AUCTION_HOUSE_CLOSED releases AHChannel(ah_buy)")

---------------------------------------------------------------------------------------------------
-- 6. Non-Commodity Gear/Item Buying: Self-Block, Own-Alt 4s Morph, CacheAuctionInfo Before PlaceBid
---------------------------------------------------------------------------------------------------
tab.SelectTab()
check(eng.SelectItem(cartSrc[2]) == true, "Select non-commodity Thunderfury (19019)")
check(searchQueries[#searchQueries].sorts[1].sortOrder == 1, "Non-commodity search uses Buyout sortOrder (1)")

local tfKey = { itemID = 19019, itemLevel = 60, itemSuffix = 0 }
mockItemResults[19019] = {
	{ auctionID = 7001, itemKey = tfKey, itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury Blade of the Bear]|h|r", buyoutAmount = 20000, bidAmount = 15000, quantity = 1, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
	{ auctionID = 7002, itemKey = tfKey, itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury Blade of the Monkey]|h|r", buyoutAmount = 22000, bidAmount = 18000, quantity = 1, containsOwnerItem = false, owners = { "BankAlt" }, totalNumberOfOwners = 1 },
	{ auctionID = 7003, itemKey = tfKey, itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury Blade of the Tiger]|h|r", buyoutAmount = 25000, bidAmount = 20000, quantity = 1, containsOwnerItem = false, owners = { "OtherSeller" }, totalNumberOfOwners = 1 },
}
check(eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", tfKey) == true, "Item search results ingested for 19019")
check(#st.itemListings == 3, "3 gear auctions loaded")
check(st.itemListings[1].auctionID == 7001 and st.itemListings[1].containsOwnerItem == true, "Listing 1 flagged as own auction")
check(st.itemListings[2].auctionID == 7002 and st.itemListings[2].ownAltName == "BankAlt", "Listing 2 detected as own-alt BankAlt via AHChrome")
check(st.itemListings[3].suffix == "of the Tiger" and st.itemListings[3].itemLevel == 60, "Random suffix and ilvl parsed")

-- Self-purchase strictly blocked
eng.SelectItemAuction(7001)
local bidBefore = #placeBidCalls
local okSelf, errSelf = eng.ExecutePrimaryAction()
check(okSelf == false and (errSelf == "own_auction" or errSelf == "disabled"), "Self-purchase blocked on own auction")
local okDirectSelf, errDirectSelf = eng.BuyItemAuction(7001)
check(okDirectSelf == false and errDirectSelf == "own_auction" and #placeBidCalls == bidBefore, "Direct BuyItemAuction blocks self-purchase")

-- Own-alt 4s inline confirmation morph
eng.SelectItemAuction(7002)
local okAlt1, errAlt1 = eng.ExecutePrimaryAction()
check(okAlt1 == false and errAlt1 == "confirm_own_alt" and #placeBidCalls == bidBefore, "Own-alt click 1 arms 4s confirm without PlaceBid")
check(eng.GetPrimaryAction().label == "Own Alt! Confirm?", "Button morphs to Own Alt! Confirm?")

-- Advance clock by 5s -> confirmation expired, re-arms instead of buying
mockNow = mockNow + 5.0
local okAltExp, errAltExp = eng.ExecutePrimaryAction()
check(okAltExp == false and errAltExp == "confirm_own_alt" and #placeBidCalls == bidBefore, "Expired own-alt confirm (>4s) does NOT PlaceBid")

-- Second click within 4s (at +1.5s) -> seeds Capture.CacheAuctionInfo BEFORE PlaceBid!
mockNow = mockNow + 1.5
callLog = {}
local okAlt2 = eng.ExecutePrimaryAction()
check(okAlt2 == true and #placeBidCalls == bidBefore + 1, "Second own-alt click within 4s fires PlaceBid")
check(placeBidCalls[#placeBidCalls].auctionID == 7002 and placeBidCalls[#placeBidCalls].amount == 22000, "PlaceBid args match 7002 @ 22000")
check(callLog[1] == "CacheAuctionInfo:7002" and callLog[2] == "PlaceBid:7002:22000",
	"Capture.CacheAuctionInfo seeded strictly BEFORE PlaceBid (got " .. tostring(callLog[1]) .. ", " .. tostring(callLog[2]) .. ")")

-- AUCTION_HOUSE_PURCHASE_COMPLETED removes bought auction & does NOT decrement Shopping Cart!
ns.MarketScan.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 7002)
eng.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 7002)
check(#st.itemListings == 2, "Purchased gear auction 7002 removed from live list")
check(ofSt.stages.ah.items[2].remaining == 1 and ofSt.stages.ah.items[2].bought == 0,
	"CRITICAL: MM Buy PlaceBid did NOT decrement Shopping Cart Thunderfury remaining (still 1)")

-- UI_ERROR_MESSAGE cleans up pending item buy and removes stale auction
eng.SelectItemAuction(7003)
check(eng.ExecutePrimaryAction() == true, "Start buyout for 7003")
eng.HandleEvent("UI_ERROR_MESSAGE", 1, "That auction is no longer available.")
check(st.pendingItemBuy == nil and #st.itemListings == 1, "UI_ERROR_MESSAGE clears pending buy and prunes stale auction")
check(ns.AHChannel.GetOwner() == nil, "AHChannel released after UI_ERROR_MESSAGE")

---------------------------------------------------------------------------------------------------
-- 7. Vendor Cheaper! Notice & Zone 1 Pill
---------------------------------------------------------------------------------------------------
local origVendorChoice = ns.GetVendorVsAHChoice
ns.GetVendorVsAHChoice = function(id, opts)
	if id == 31001 then
		return { isVendorItem = true, vendorUnit = 150, discountLabel = "Honored" }
	end
	return origVendorChoice and origVendorChoice(id, opts) or nil
end
eng.SelectItem(31001)
mockCommResults[31001] = { { unitPrice = 500, quantity = 40, numOwnerItems = 0, containsOwnerItem = false } }
eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 31001)
tab.Render()
check(st.vendorAlert ~= nil and st.vendorAlert.isCheaper == true and st.vendorAlert.overpayCopper == 350, "Vendor Cheaper alert computed")
check(type(st.notice) == "string" and st.notice:find("VENDOR CHEAPER!", 1, true) ~= nil, "VENDOR CHEAPER! notice populated")
check(tab.vendorPill:IsShown() == true, "Zone 1 Vendor Cheaper! pill shown")
ns.GetVendorVsAHChoice = origVendorChoice

---------------------------------------------------------------------------------------------------
-- 8. SPACE Override Binding: EditBox Focus Suspension & Combat Lockdown Deferral
---------------------------------------------------------------------------------------------------
mockInCombat = false
mockKeyFocus = nil
ch.ClearAllSpaceBindings()
activeOverrideBtn = nil
tab.SyncSpaceBinding()
check(activeOverrideBtn == "MerchantMasterBuyPrimaryBtn", "SPACE bound to MerchantMasterBuyPrimaryBtn when ready")

-- Focusing searchBox suspends SPACE binding
mockKeyFocus = tab.searchBox
if tab.searchBox:GetScript("OnEditFocusGained") then
	tab.searchBox:GetScript("OnEditFocusGained")(tab.searchBox)
end
check(activeOverrideBtn == nil, "SPACE suspended when searchBox has keyboard focus")

-- Focusing qtyBox also keeps SPACE suspended
mockKeyFocus = tab.qtyBox
if tab.qtyBox:GetScript("OnEditFocusGained") then
	tab.qtyBox:GetScript("OnEditFocusGained")(tab.qtyBox)
end
check(activeOverrideBtn == nil, "SPACE suspended when qtyBox has keyboard focus")

-- Blurring restores SPACE binding
mockKeyFocus = nil
if tab.qtyBox:GetScript("OnEditFocusLost") then
	tab.qtyBox:GetScript("OnEditFocusLost")(tab.qtyBox)
end
check(activeOverrideBtn == "MerchantMasterBuyPrimaryBtn", "SPACE restored when EditBox loses focus")

-- Combat lockdown defers SPACE binding mutations
mockInCombat = true
local ovBefore = #overrideLog
tab.SyncSpaceBinding(true)
check(#overrideLog == ovBefore, "Zero SetOverrideBindingClick/ClearOverrideBindings calls during InCombatLockdown")
check(tab.IsSpacePendingSync() == true, "IsSpacePendingSync() == true while deferred in combat")

mockInCombat = false
tab.SyncSpaceBinding()
check(tab.IsSpacePendingSync() == false, "Pending sync flushed cleanly after leaving combat")

-- SearchItem(itemID) & SearchItem(name) entrypoints
local sqBefore = #searchQueries
check(tab.SearchItem(2447) == true and #searchQueries == sqBefore + 1, "AHBuyTab.SearchItem(itemID) triggers live item search")
eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
local bqBefore = #browseQueries
check(tab.SearchItem("Peacebloom") == true and #browseQueries == bqBefore + 1, "AHBuyTab.SearchItem(name) triggers live browse query")
eng.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")

-- Open in MM Sell quick jump
if ns.AHSellTab and ns.AHSellTab.SelectTab then
	tab.openSellBtn:Click()
	check(ns.AHSellTab.IsShown() == true, "Open in MM Sell quick jump switches to MM Sell")
	tab.SelectTab()
	check(tab.IsShown() == true, "Return to MM Buy after quick jump")
end

---------------------------------------------------------------------------------------------------
-- 9. Pooled Zero-Alloc Redraws & _lastRenderVer Dirty Skip (Dark & Light Themes)
---------------------------------------------------------------------------------------------------
check(#tab.listingRows <= 14 and #tab.sourceRows <= 14 and #tab.cartRows <= 14 and #tab.historyRows <= 14,
	"All pooled row tables stay <= 14 widgets")

-- Warm one render pass
tab.Render()
local framesBefore = #createdFrames

-- Instrument row 1 c1:SetText to prove _lastRenderVer skips redundant work on identical redraw
local row1 = tab.listingRows[1]
local setTextCount = 0
local origSetText = row1.c1.SetText
row1.c1.SetText = function(self, txt)
	setTextCount = setTextCount + 1
	return origSetText(self, txt)
end
tab.Render()
tab.Render()
tab.Render()
check(setTextCount == 0, "Identical state redraw skips row SetText via _lastRenderVer (got " .. setTextCount .. ")")
row1.c1.SetText = origSetText

-- Stress 50 renders across Dark/Light themes, all 3 sub-tabs, and all 4 left sources -> 0 new frame allocations!
local modes = { "dark", "light" }
local subTabs = { "listings", "cart", "history" }
local sources = { "search", "cart", "watchlist", "recent" }
for iter = 1, 50 do
	if ns.Theme and ns.Theme.SetMode then
		ns.Theme.SetMode(modes[(iter % 2) + 1])
	end
	eng.SetSource(sources[(iter % 4) + 1])
	tab.SetSubTab(subTabs[(iter % 3) + 1])
	tab.Render()
end
check(#createdFrames == framesBefore, "Zero runtime frame allocations across 50 redraws (delta=" .. (#createdFrames - framesBefore) .. ")")

-- Clean teardown
tab.OnAuctionHouseClosed()
check(tab.IsShown() == false and ns.AHChannel.GetOwner() == nil, "Clean final teardown")

---------------------------------------------------------------------------------------------------
-- 10. Wave 4 Review Fix Regressions (#1447 P1 #1-#4 & P2 #1-#4)
---------------------------------------------------------------------------------------------------
tab.SelectTab()

-- P1 #1: AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED clears stuck S.quote (quoting/confirming) & pendingItemBuy + releases channel
mockCommResults[2447] = {
	{ unitPrice = 101, quantity = 10, numOwnerItems = 0, containsOwnerItem = false },
}
eng.SelectItem(cartSrc[1])
eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
eng.SetQuantity(2)
check(eng.ExecutePrimaryAction() == true and st.quote ~= nil and st.quote.state == "quoting", "P1#1: Commodity quote started (quoting)")
canBefore = cancelCommCalls
check(eng.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") == true, "P1#1: THROTTLED_MESSAGE_DROPPED handled during quoting")
check(st.quote == nil and cancelCommCalls == canBefore + 1 and ns.AHChannel.GetOwner() == nil,
	"P1#1: THROTTLED_MESSAGE_DROPPED cleared quoting state, cancelled quote, and released AHChannel")

-- Also test during confirming state
check(eng.ExecutePrimaryAction() == true, "P1#1: Start second quote")
eng.HandleEvent("COMMODITY_PRICE_UPDATED", 101, 202)
check(eng.ExecutePrimaryAction() == true and st.quote and st.quote.state == "confirming", "P1#1: Entered confirming state")
canBefore = cancelCommCalls
check(eng.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") == true, "P1#1: THROTTLED_MESSAGE_DROPPED handled during confirming")
check(st.quote == nil and cancelCommCalls == canBefore + 1 and ns.AHChannel.GetOwner() == nil,
	"P1#1: THROTTLED_MESSAGE_DROPPED cleared confirming state and released AHChannel")

-- Also test during pendingItemBuy
eng.SelectItem(cartSrc[2])
mockItemResults[19019] = {
	{ auctionID = 7101, itemKey = tfKey, itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r", buyoutAmount = 25000, bidAmount = 20000, quantity = 1, containsOwnerItem = false, owners = { "Seller1" }, totalNumberOfOwners = 1 },
	{ auctionID = 7102, itemKey = tfKey, itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r", buyoutAmount = 26000, bidAmount = 21000, quantity = 1, containsOwnerItem = false, owners = { "Seller2" }, totalNumberOfOwners = 1 },
}
eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", tfKey)
eng.SelectItemAuction(7101)
check(eng.ExecutePrimaryAction() == true and st.pendingItemBuy ~= nil, "P1#1: Item buyout in flight")
check(eng.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") == true, "P1#1: THROTTLED_MESSAGE_DROPPED handled during pendingItemBuy")
check(st.pendingItemBuy == nil and ns.AHChannel.GetOwner() == nil,
	"P1#1: THROTTLED_MESSAGE_DROPPED cleared pendingItemBuy and released AHChannel")

-- P1 #2: Unrelated UI_ERROR_MESSAGE ("Out of range.") does NOT abort quote or pendingItemBuy or release channel
check(eng.ExecutePrimaryAction() == true and st.pendingItemBuy ~= nil and ns.AHChannel.GetOwner() == "ah_buy",
	"P1#2: Item buyout in flight for UI_ERROR_MESSAGE filter test")
check(eng.HandleEvent("UI_ERROR_MESSAGE", 1, "Out of range.") == false, "P1#2: Unrelated UI error ignored during pendingItemBuy")
check(st.pendingItemBuy ~= nil and ns.AHChannel.GetOwner() == "ah_buy",
	"P1#2: pendingItemBuy and AHChannel remain intact after unrelated UI error")
-- Real AH error still cleans up, prunes stale auction, advances selectedAuctionID, and updates totalBuyableQty (P2 #4)
check(eng.HandleEvent("UI_ERROR_MESSAGE", 1, "That auction is no longer available.") == true, "P1#2: Real AH UI error handled")
check(st.pendingItemBuy == nil and #st.itemListings == 1 and st.totalBuyableQty == 1 and st.selectedAuctionID == 7102,
	"P2#4: Stale gear prune updates totalBuyableQty (1) and advances selectedAuctionID to 7102")

-- Unrelated UI error during locked commodity quote
eng.SelectItem(cartSrc[1])
eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
eng.SetQuantity(2)
check(eng.ExecutePrimaryAction() == true, "P1#2: Start commodity quote")
eng.HandleEvent("COMMODITY_PRICE_UPDATED", 101, 202)
canBefore = cancelCommCalls
check(eng.HandleEvent("UI_ERROR_MESSAGE", 1, "You can't mount here.") == false, "P1#2: Unrelated UI error ignored during locked quote")
check(st.quote ~= nil and cancelCommCalls == canBefore and ns.AHChannel.GetOwner() == "ah_buy",
	"P1#2: Locked quote preserved after unrelated UI error")

-- P1 #3: isBuySpaceEligible() requires pa.style ~= "warning" (Price Jump / Spike / Own Alt never bind SPACE)
mockInCombat = false
mockKeyFocus = nil
eng.HandleEvent("COMMODITY_PRICE_UPDATED", 140, 280) -- upward jump -> style="warning"
local paWarn = eng.GetPrimaryAction()
check(paWarn.style == "warning", "P1#3: Price jump produces style=warning")
ch.ClearAllSpaceBindings()
activeOverrideBtn = nil
tab.SyncSpaceBinding()
check(activeOverrideBtn == nil, "P1#3: SPACE NOT bound when primary action style == warning")
eng.CancelPending("user_cancel")

-- P1 #4: findRightmostMMTab checks LibStub("LibAHTab-1-0").internalState.Tabs (Auctionator compatibility)
do
	local lib = _G.LibStub and _G.LibStub("LibAHTab-1-0", true)
	if lib and type(lib.internalState) == "table" and type(lib.internalState.Tabs) == "table" then
		local thirdPartyTab = _G.CreateFrame("Button", "AuctionatorBuyTabBtn", _G.AuctionHouseFrame)
		thirdPartyTab:Show()
		thirdPartyTab.GetRight = function() return 9999 end
		table.insert(lib.internalState.Tabs, thirdPartyTab)
		if ns.app and ns.app.ensureAuctionHouseMMTab then
			ns.app.ensureAuctionHouseMMTab()
		end
		local mmBtn = _G.MerchantMasterAHTabBtn
		local anchorRel = mmBtn and mmBtn._points and mmBtn._points[1] and mmBtn._points[1][2] or nil
		check(anchorRel == thirdPartyTab, "P1#4: [MM Logo] anchors after third-party LibAHTab tab instead of overlapping")
		table.remove(lib.internalState.Tabs)
		thirdPartyTab:Hide()
	end
end

-- P2 #1: Narrow z1W=176 (vendorPill fits inside 176, itemMetaFs stacked cleanly) and w=1020 z2W=362 button sum <= 362
tab.topBar:SetWidth(784)
tab.Render()
local pillW = tab.vendorPill:GetWidth()
local pillPtX = (tab.vendorPill._points and tab.vendorPill._points[1] and tab.vendorPill._points[1][4]) or 0
check(pillPtX + pillW <= 176, string.format("P2#1: Narrow z1W=176 vendorPill right edge (%d) <= 176", pillPtX + pillW))
check(tab.itemMetaFs._justifyH == "LEFT", "P2#1: Narrow z1W=176 stacks itemMetaFs full-width above openSellBtn")
tab.topBar:SetWidth(1020)
tab.Render()
local z2Sum = tab.primaryBtn:GetWidth() + 8 + tab.refreshBtn:GetWidth() + 8 + tab.cancelBtn:GetWidth()
check(z2Sum <= 362, string.format("P2#1: w=1020 z2W=362 action buttons sum (%d) <= 362", z2Sum))

-- P2 #2: Buy Cart & History vertical scrollbars + OnMouseWheel + GetCurrencyRevision() repaint
check(tab.cartScrollBar ~= nil and tab.historyScrollBar ~= nil, "P2#2: Buy Cart and History sub-tabs have vertical scrollbars")
check(tab.cartArea:GetScript("OnMouseWheel") ~= nil and tab.historyArea:GetScript("OnMouseWheel") ~= nil,
	"P2#2: Buy Cart and History sub-tabs wire OnMouseWheel handlers")
tab.SetSubTab("cart")
tab.Render()
local cr1 = tab.cartRows[1]
local cartPriceRepaints = 0
local origCartPriceSetText = cr1.priceFs.SetText
cr1.priceFs.SetText = function(self, t)
	cartPriceRepaints = cartPriceRepaints + 1
	return origCartPriceSetText(self, t)
end
tab.Render()
check(cartPriceRepaints == 0, "P2#2: Identical Buy Cart render skips cached row repaint")
if ns.Theme and ns.Theme.SetCurrencyFormat then
	local prevFmt = ns.Theme.GetCurrencyFormat and ns.Theme.GetCurrencyFormat() or "icons"
	ns.Theme.SetCurrencyFormat(prevFmt == "icons" and "letters" or "icons")
	tab.Render()
	check(cartPriceRepaints >= 1, "P2#2: Currency format toggle repaints Buy Cart price cells via GetCurrencyRevision()")
	ns.Theme.SetCurrencyFormat(prevFmt)
end
cr1.priceFs.SetText = origCartPriceSetText

-- P2 #3: MarketScan COMMODITY_PURCHASE_FAILED ignores event when AHChannel owner is ah_buy
ofSt.stages.ah.directBuy = { kind = "commodity", state = "confirming", itemID = 2447, qty = 2, name = "Peacebloom" }
ns.AHChannel.TryAcquire("ah_buy", { kind = "buy_test", preemptScan = true })
ns.MarketScan.HandleEvent("COMMODITY_PURCHASE_FAILED")
check(ofSt.stages.ah.directBuy ~= nil, "P2#3: MarketScan COMMODITY_PURCHASE_FAILED ignores event while AHChannel owner == ah_buy")
ns.AHChannel.Release("ah_buy")
ofSt.stages.ah.directBuy = nil

-- P2 #4: qtyBox resyncs text on blur when clamped input leaves selectedQty unchanged
eng.SelectItem(cartSrc[1])
eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
eng.SetQuantity(10)
tab.SetSubTab("listings")
tab.Render()
tab.qtyBox:SetText("999999")
if tab.qtyBox:GetScript("OnEditFocusLost") then
	tab.qtyBox:GetScript("OnEditFocusLost")(tab.qtyBox)
end
check(tab.qtyBox:GetText() == "10", "P2#4: qtyBox resyncs clamped text on blur even when selectedQty unchanged (got " .. tostring(tab.qtyBox:GetText()) .. ")")

-- P2 #4: qtyBox resyncs text on blur when clamped input leaves selectedQty unchanged
eng.SelectItem(cartSrc[1])
eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
eng.SetQuantity(10)
tab.SetSubTab("listings")
tab.Render()
tab.qtyBox:SetText("999999")
if tab.qtyBox:GetScript("OnEditFocusLost") then
	tab.qtyBox:GetScript("OnEditFocusLost")(tab.qtyBox)
end
check(tab.qtyBox:GetText() == "10", "P2#4: qtyBox resyncs clamped text on blur even when selectedQty unchanged (got " .. tostring(tab.qtyBox:GetText()) .. ")")

---------------------------------------------------------------------------------------------------
-- Round 2 P1 Correctness & Performance Regression Contracts
---------------------------------------------------------------------------------------------------
do
	-- R2-P1#1: FindEstimatedAltLot runs when owners={} and totalNumberOfOwners==0 (live WoW commodity case),
	-- and skips ONLY when totalNumberOfOwners > 0 and #owners >= totalNumberOfOwners
	local origFindEst = ch.FindEstimatedAltLot
	local estCalls = 0
	ch.FindEstimatedAltLot = function(iid, uPrice, qty)
		estCalls = estCalls + 1
		if iid == 2447 and uPrice == 105 then
			return "BankAltEst"
		end
		return nil
	end
	mockCommResults[2447] = {
		{ unitPrice = 105, quantity = 20, containsOwnerItem = false, numOwnerItems = 0, owners = {}, totalNumberOfOwners = 0 },
		{ unitPrice = 110, quantity = 10, containsOwnerItem = false, numOwnerItems = 0, owners = { "KnownSeller" }, totalNumberOfOwners = 1 },
	}
	eng.SelectItem(cartSrc[1])
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	check(estCalls == 1, "R2-P1#1: FindEstimatedAltLot called on empty-owners/totalOwners==0 tier and skipped on complete-owners tier (calls=" .. estCalls .. ")")
	check(st.commodityListings[1] and st.commodityListings[1].ownAltName == "BankAltEst",
		"R2-P1#1: Estimated alt lot detected when totalNumberOfOwners == 0")
	ch.FindEstimatedAltLot = origFindEst

	-- R2-P1#3: Skin switch (standard dark <-> baron dark, both isLight=false) invalidates BuyTab caches
	if ns.Theme and ns.Theme.SetMode and ns.Theme.SetSkin then
		ns.Theme.SetMode("dark", true)
		ns.Theme.SetSkin("standard", true)
		eng.SetSource("search")
		eng.SearchBrowse("Peacebloom")
		eng.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
		tab.SetSubTab("listings")
		tab.Render()
		local sRow1 = tab.sourceRows[1]
		local lRow1 = tab.listingRows[1]
		local beforeSrcVer = sRow1._lastRenderVer
		local beforeLstVer = lRow1._lastRenderVer
		local maxQtyRepaints = 0
		local origMaxSetText = tab.maxQtyFs.SetText
		tab.maxQtyFs.SetText = function(self, t)
			maxQtyRepaints = maxQtyRepaints + 1
			return origMaxSetText(self, t)
		end
		tab.Render()
		check(maxQtyRepaints == 0, "R2-P1#3: Identical BuyTab render skips maxQtyFs repaint")
		ns.Theme.SetSkin("baron", true)
		tab.Render()
		check(sRow1._lastRenderVer ~= beforeSrcVer, "R2-P1#3: Skin switch (standard->baron dark) invalidates sourceRows")
		check(lRow1._lastRenderVer ~= beforeLstVer, "R2-P1#3: Skin switch (standard->baron dark) invalidates listingRows")
		check(maxQtyRepaints >= 1, "R2-P1#3: Skin switch (standard->baron dark) invalidates maxQtyFs")
		tab.maxQtyFs.SetText = origMaxSetText
		ns.Theme.SetSkin("standard", true)
	end

	-- R2-P1#5: S.recentCache invalidates on price revision, economy switch, store ref swap, and ITEM_KEY_ITEM_INFO_RECEIVED
	local origGetCanon = ns.GetCanonicalItemPrice
	local mockCanonPrice = 555
	ns.GetCanonicalItemPrice = function(iid)
		if iid == 2447 then return { price = mockCanonPrice, listed = 42 } end
		return origGetCanon and origGetCanon(iid) or nil
	end
	ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
	local recA = eng.GetSourceItems("recent")
	check(recA[1] and recA[1].itemID == 2447 and recA[1].minPrice == 555, "R2-P1#5 setup: Recent cache loads canonical price 555")
	mockCanonPrice = 777
	ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
	local recB = eng.GetSourceItems("recent")
	check(recB[1] and recB[1].minPrice == 777, "R2-P1#5: Recent cache invalidates on price revision change (got " .. tostring(recB[1] and recB[1].minPrice) .. ")")
	local prevName2447 = mockKeyInfo[2447].itemName
	mockKeyInfo[2447].itemName = "Peacebloom Refreshed"
	eng.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 2447)
	local recC = eng.GetSourceItems("recent")
	check(recC[1] and recC[1].name == "Peacebloom Refreshed", "R2-P1#5: Recent cache invalidates on ITEM_KEY_ITEM_INFO_RECEIVED (got " .. tostring(recC[1] and recC[1].name) .. ")")
	mockKeyInfo[2447].itemName = prevName2447
	ns.GetCanonicalItemPrice = origGetCanon

	-- R2-P1#6: Cold placeholder "Item #<id>" replaced on ITEM_KEY_ITEM_INFO_RECEIVED even when GetItemKeyInfo is nil
	local origPage1 = mockBrowsePages[1]
	mockBrowsePages[1] = {
		{ itemKey = { itemID = 30202, itemLevel = 1, itemSuffix = 0 }, totalQuantity = 5, minPrice = 900 },
	}
	mockKeyInfo[30202] = nil
	if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[30202] = nil end
	eng.SearchBrowse("Enchanted")
	eng.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	local coldRow = st.browseResults[1]
	eng.EnsureRowMeta(coldRow)
	check(coldRow.name == "Item #30202", "R2-P1#6 setup: Cold browse row falls back to placeholder 'Item #30202'")
	ns.ITEM_NAMES_BY_ID = ns.ITEM_NAMES_BY_ID or {}
	ns.ITEM_NAMES_BY_ID[30202] = "Real Enchanted Dust"
	eng.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 30202)
	check(coldRow.name == "Real Enchanted Dust",
		"R2-P1#6: Placeholder 'Item #30202' replaced by ITEM_NAMES_BY_ID on ITEM_KEY_ITEM_INFO_RECEIVED (got " .. tostring(coldRow.name) .. ")")
	ns.ITEM_NAMES_BY_ID[30202] = nil
	mockBrowsePages[1] = origPage1

	-- R2-P2: MarketScan clears stale ahLots and records absent=true when full==true and count==0 under ah_buy owner
	if ns.MarketScan and ns.MarketScan.HandleEvent then
		local econ = ns.DetectActiveEconomy and ns.DetectActiveEconomy() or "default"
		_G.MerchantMasterDB = _G.MerchantMasterDB or {}
		_G.MerchantMasterDB.ahLots = _G.MerchantMasterDB.ahLots or {}
		_G.MerchantMasterDB.ahLots[econ] = _G.MerchantMasterDB.ahLots[econ] or {}
		_G.MerchantMasterDB.ahLots[econ][30303] = { at = (type(_G.time) == "function" and _G.time() or 1000) - 5, lots = { { price = 999, qty = 5 } } }
		mockCommResults[30303] = {}
		local origHasFullComm = _G.C_AuctionHouse.HasFullCommoditySearchResults
		_G.C_AuctionHouse.HasFullCommoditySearchResults = function() return true end
		ns.AHChannel.TryAcquire("ah_buy", { kind = "buy_empty_test", preemptScan = true })
		ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 30303)
		ns.AHChannel.Release("ah_buy")
		_G.C_AuctionHouse.HasFullCommoditySearchResults = origHasFullComm
		local rec303 = _G.MerchantMasterDB.ahPrices and _G.MerchantMasterDB.ahPrices[econ] and _G.MerchantMasterDB.ahPrices[econ][30303]
		check(rec303 ~= nil and rec303.absent == true and rec303.qty == 0,
			"R2-P2: MarketScan records absent=true on full==true and count==0 under ah_buy")
		check(_G.MerchantMasterDB.ahLots[econ][30303] == nil,
			"R2-P2: MarketScan clears stale ahLots on live price/absent update")
	end

	-- R2-Perf Contracts: 0 runtime frame allocs during browse/scroll/buy/overview redraws + GetPrimaryAction table reuse
	eng.SearchBrowse("Peacebloom")
	eng.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	mockCommResults[2447] = {
		{ unitPrice = 100, quantity = 50, containsOwnerItem = false, numOwnerItems = 0, owners = { "SellerA" }, totalNumberOfOwners = 1 },
		{ unitPrice = 110, quantity = 50, containsOwnerItem = false, numOwnerItems = 0, owners = { "SellerB" }, totalNumberOfOwners = 1 },
	}
	eng.SelectItem(cartSrc[1])
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	tab.Render()

	local pa1 = eng.GetPrimaryAction()
	local pa2 = eng.GetPrimaryAction()
	check(pa1 == pa2, "R2-Perf: AHBuyEngine.GetPrimaryAction reuses persistent table (zero allocs)")

	local runtimeFrames = 0
	local origCreateFrame = _G.CreateFrame
	_G.CreateFrame = function(...)
		runtimeFrames = runtimeFrames + 1
		return origCreateFrame(...)
	end
	for qIdx = 1, 5 do
		eng.SetQuantity(qIdx * 5)
		tab.Render()
	end
	eng.ExecutePrimaryAction()
	eng.HandleEvent("COMMODITY_PRICE_UPDATED", 100, 2500)
	tab.Render()
	eng.ExecutePrimaryAction()
	eng.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
	tab.SetSubTab("cart")
	tab.Render()
	tab.SetSubTab("history")
	tab.Render()
	tab.SetSubTab("listings")
	tab.Render()
	_G.CreateFrame = origCreateFrame
	check(runtimeFrames == 0, "R2-Perf: Zero runtime frame allocations during buy/scroll/subtab redraws (got " .. runtimeFrames .. ")")
end

---------------------------------------------------------------------------------------------------
-- Round 3 Regression Contracts (Out-of-Combat SyncSpaceBinding(true) + UI_AHSellTab Fixes)
---------------------------------------------------------------------------------------------------
do
	-- R3-Buy#1: Out-of-combat SyncSpaceBinding(true) MUST clear SPACE binding (Lua 5.1 'and false or' fix)
	tab.SelectTab()
	mockCommResults[2447] = {
		{ unitPrice = 100, quantity = 20, containsOwnerItem = false, numOwnerItems = 0, owners = { "SellerA" }, totalNumberOfOwners = 1 },
	}
	eng.SelectItem(cartSrc[1])
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	eng.SetQuantity(2)
	tab.Render()
	mockInCombat = false
	mockKeyFocus = nil
	ch.ClearAllSpaceBindings()
	activeOverrideBtn = nil
	tab.SyncSpaceBinding()
	check(activeOverrideBtn == "MerchantMasterBuyPrimaryBtn", "R3-Buy#1a: SPACE bound out-of-combat when buy target ready")
	tab.SyncSpaceBinding(true)
	check(activeOverrideBtn == nil and tab.IsSpacePendingSync() == false,
		"R3-Buy#1b: Out-of-combat SyncSpaceBinding(true) clears SPACE binding cleanly (not deferred)")
	tab.SyncSpaceBinding()
	check(activeOverrideBtn == "MerchantMasterBuyPrimaryBtn", "R3-Buy#1c: SyncSpaceBinding() restores SPACE after out-of-combat forceClear")

	-- R3-Sell: UI_AHSellTab HandleBagDrop focus clear, Escape revert, and Custom reset button
	local sellTab = ns.AHSellTab
	check(sellTab ~= nil and type(sellTab.HandleBagDrop) == "function", "R3-Sell: ns.AHSellTab loaded with HandleBagDrop")
	sellTab.EnsureAttached()
	sellTab.SelectTab()

	-- Seed two real bag items (bag 0 slot 1 = Peacebloom 2447 @ 100c, bag 0 slot 2 = Earthroot 2449 @ 220c)
	local origGetNumSlots = _G.C_Container.GetContainerNumSlots
	local origGetItemInfo = _G.C_Container.GetContainerItemInfo
	local origIsSellValid = _G.C_AuctionHouse.IsSellItemValid
	local mockBagSlots = {
		[1] = { itemID = 2447, stackCount = 20, quality = 1, iconFileID = 134187, hyperlink = "|cffffffff|Hitem:2447::::::::60:::::|h[Peacebloom]|h|r", isBound = false },
		[2] = { itemID = 2449, stackCount = 15, quality = 1, iconFileID = 134185, hyperlink = "|cffffffff|Hitem:2449::::::::60:::::|h[Earthroot]|h|r", isBound = false },
		[3] = { itemID = 19019, stackCount = 1, quality = 4, iconFileID = 135340, hyperlink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury Blade]|h|r", isBound = false },
	}
	_G.C_Container.GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end
	_G.C_Container.GetContainerItemInfo = function(b, s) return (b == 0) and mockBagSlots[s] or nil end
	_G.C_AuctionHouse.IsSellItemValid = function() return true end

	-- Instrument sellPriceGBox with stateful HasFocus/ClearFocus firing OnEditFocusLost (exact WoW behavior)
	local gBox = sellTab.sellPriceGBox
	local sBox = sellTab.sellPriceSBox
	local cBox = sellTab.sellPriceCBox
	check(gBox ~= nil and sBox ~= nil and cBox ~= nil, "R3-Sell: Price G/S/C EditBoxes exposed")
	local origHasFocus = gBox.HasFocus
	local origClearFocus = gBox.ClearFocus
	local gBoxFocused = false
	gBox.HasFocus = function() return gBoxFocused end
	gBox.ClearFocus = function(self)
		if gBoxFocused then
			gBoxFocused = false
			local fl = self:GetScript("OnEditFocusLost")
			if fl then fl(self) end
		end
	end

	-- Drop Peacebloom (bag 0 slot 1) into Sell queue
	local okDrop1 = sellTab.HandleBagDrop(0, 1)
	check(okDrop1 == true, "R3-Sell#1a: HandleBagDrop(0, 1) adds Peacebloom to Sell queue")
	local sl = of.GetState().stages.sell
	local cur1 = sl.items[sl.activeIndex]
	check(cur1 ~= nil and cur1.itemID == 2447, "R3-Sell#1b: Active sell item is Peacebloom (2447)")
	sellTab.Render()
	local origGText = gBox:GetText()
	check(cur1.customPrice == nil, "R3-Sell#1c: Peacebloom starts with customPrice == nil")

	-- R3-Sell#2: OnEscapePressed clears focus, suppresses OnEditFocusLost commit, and reverts displayed text
	gBoxFocused = true
	gBox:SetText("99")
	local onEsc = gBox:GetScript("OnEscapePressed")
	check(type(onEsc) == "function", "R3-Sell#2a: sellPriceGBox wires OnEscapePressed")
	onEsc(gBox)
	check(gBoxFocused == false, "R3-Sell#2b: OnEscapePressed clears focus on sellPriceGBox")
	check(cur1.customPrice == nil, "R3-Sell#2c: OnEscapePressed suppresses OnEditFocusLost commit (customPrice stays nil)")
	check(gBox:GetText() == origGText,
		"R3-Sell#2d: OnEscapePressed reverts priceGBox text to '" .. tostring(origGText) .. "' (got '" .. tostring(gBox:GetText()) .. "')")

	-- R3-Sell#1: HandleBagDrop while sellPriceGBox is focused clears focus without committing stale typed text onto item 1, and syncs item 2!
	gBoxFocused = true
	gBox:SetText("77")
	local okDrop2 = sellTab.HandleBagDrop(0, 2)
	check(okDrop2 == true, "R3-Sell#1d: HandleBagDrop(0, 2) adds Earthroot (2449)")
	check(gBoxFocused == false, "R3-Sell#1e: HandleBagDrop clears EditBox focus cleanly")
	check(cur1.customPrice == nil, "R3-Sell#1f: HandleBagDrop does NOT commit stale typed '77' onto previous item Peacebloom")
	local cur2 = sl.items[sl.activeIndex]
	check(cur2 ~= nil and cur2.itemID == 2449 and cur2.customPrice == nil,
		"R3-Sell#1g: Active sell item switched to Earthroot (2449) with customPrice == nil")
	check(gBox:GetText() ~= "77",
		"R3-Sell#1h: HandleBagDrop force-resyncs priceGBox away from stale '77' (got '" .. tostring(gBox:GetText()) .. "')")

	-- R3-Sell#3: Custom priceSrcPill clickable Button resets Custom -> computed price cleanly
	local pill = sellTab.sellPriceSrcPill
	check(pill ~= nil and pill:GetObjectType() == "Button", "R3-Sell#3a: sellPriceSrcPill is a clickable Button")
	of.SetSellItemPrice(sl.activeIndex, 50000, nil)
	sellTab.Render()
	check(cur2.customPrice == 50000 and pill._srcKey == "custom" and gBox:GetText() == "5",
		"R3-Sell#3b: Setting 5g customPrice marks pill._srcKey=='custom' and displays '5' in priceGBox")
	pill:Click("LeftButton")
	check(cur2.customPrice == nil and pill._srcKey ~= "custom" and gBox:GetText() ~= "5",
		"R3-Sell#3c: Clicking Custom sellPriceSrcPill clears customPrice and resyncs price boxes (src=" .. tostring(pill._srcKey) .. ", g=" .. tostring(gBox:GetText()) .. ")")

	-- R3-Sell#4 (Phase C #1883): Non-commodity bid-only/listing-bid row reset via Custom pill or RefreshSellSearch clears bidPrice & bidFromListing (no false 'Bid >= BO!')
	local okDrop3 = sellTab.HandleBagDrop(0, 3)
	check(okDrop3 == true, "R3-Sell#4a: HandleBagDrop(0, 3) adds non-commodity Thunderfury (19019)")
	local curGear = sl.items[sl.activeIndex]
	check(curGear ~= nil and curGear.itemID == 19019 and not of.IsSellItemCommodity(curGear),
		"R3-Sell#4b: Active sell item is non-commodity gear (19019)")
	check(of.SelectSellListingPrice({ price = 0, bidPrice = 40000, containsOwnerItem = false }, false) == true,
		"R3-Sell#4c: Selecting bid-only gear listing sets bidFromListing & selectedListingIsBidOnly")
	check(curGear.selectedListingIsBidOnly == true and curGear.bidFromListing == true and (curGear.bidPrice or 0) > 0,
		"R3-Sell#4d: Bid-only selection recorded bidPrice=" .. tostring(curGear.bidPrice))
	sellTab.Render()
	check(pill._srcKey == "custom", "R3-Sell#4e: Bid-only listing selection shows Custom source pill")
	pill:Click("LeftButton")
	check(curGear.customPrice == nil and (curGear.bidPrice or 0) == 0
		and curGear.bidFromListing == false and curGear.selectedListingIsBidOnly == nil,
		"R3-Sell#4f: Clicking Custom pill resets bidPrice=0, bidFromListing=false, selectedListingIsBidOnly=nil")
	sellTab.Render()
	check(not tostring(sellTab.sellBidHintFs and sellTab.sellBidHintFs:GetText() or ""):find("Bid >= BO!", 1, true),
		"R3-Sell#4g: Custom pill reset clears false 'Bid >= BO!' warning")

	-- Same clearing on RefreshSellSearch after selecting a high-bid listing row
	check(of.SelectSellListingPrice({ price = 60000, bidPrice = 50000, containsOwnerItem = false }, false) == true,
		"R3-Sell#4h: Selecting listing with bid=50000 sets bidFromListing=true")
	check(curGear.bidFromListing == true and curGear.bidPrice == 50000, "R3-Sell#4i: Listing bid recorded (50000)")
	of.RefreshSellSearch("phase_c_test")
	check((curGear.bidPrice or 0) == 0 and curGear.bidFromListing == false and curGear.selectedListingIsBidOnly == nil,
		"R3-Sell#4j: RefreshSellSearch clears listing-derived bidPrice=0 and bidFromListing=false")
	sellTab.Render()
	check(not tostring(sellTab.sellBidHintFs and sellTab.sellBidHintFs:GetText() or ""):find("Bid >= BO!", 1, true),
		"R3-Sell#4k: RefreshSellSearch prevents false 'Bid >= BO!' warning")

	-- R3-Sell#5 (Phase C #1883): commitBidPrice() runs BEFORE commitPrimaryPrice() so bid-only typing (0 BO + 4g Bid) is never wiped!
	curGear.customPrice = 0
	curGear.bidPrice = 0
	curGear.bidFromListing = false
	sellTab.Render()
	gBox:SetText("0"); sBox:SetText("0"); cBox:SetText("0")
	sellTab.sellBidGBox:SetText("4"); sellTab.sellBidSBox:SetText("0"); sellTab.sellBidCBox:SetText("0")
	check(type(sellTab.commitSellInputsAndClearFocus) == "function", "R3-Sell#5a: commitSellInputsAndClearFocus exported")
	sellTab.commitSellInputsAndClearFocus()
	check(curGear.bidPrice == 40000 and curGear.customPrice == 0,
		string.format("R3-Sell#5b: commitBidPrice before commitPrimaryPrice preserves bid-only entry (bid=%s, customPrice=%s)",
			tostring(curGear.bidPrice), tostring(curGear.customPrice)))

	-- Restore mocks & clean up Sell tab
	gBox.HasFocus = origHasFocus
	gBox.ClearFocus = origClearFocus
	_G.C_Container.GetContainerNumSlots = origGetNumSlots
	_G.C_Container.GetContainerItemInfo = origGetItemInfo
	_G.C_AuctionHouse.IsSellItemValid = origIsSellValid
	if of.ClearSellStage then of.ClearSellStage() end
	sellTab.HideTab()
	tab.SelectTab()
end

-- Round 4: Auction House Tabs Mode ("full" | "short" | "none") + Short-Mode "MM" Hub Screen
do
	local sellTab = ns.AHSellTab
	local savedMode = _G.MerchantMasterDB and _G.MerchantMasterDB.ahTabsMode
	local lib = _G.LibStub and _G.LibStub("LibAHTab-1-0", true)

	check(ch.NormalizeAHTabsMode(nil) == "full" and ch.NormalizeAHTabsMode("SHORT") == "short" and ch.NormalizeAHTabsMode("none") == "none",
		"AH Tabs Mode normalizes nil/invalid->full, short, none")
	check(ch.GetAHTabsMode() == "full", "Default AH Tabs Mode is full")

	-- Ensure all 3 full tabs + [MM Logo] exist in full mode
	ch.SetAHTabsMode("full")
	if ns.AHCancelTab and ns.AHCancelTab.EnsureAttached then ns.AHCancelTab.EnsureAttached() end
	local sellBtn = sellTab.tabButton or _G["LibAHFrame-1.0-MerchantMaster_Sell"]
	local buyBtn = tab.tabButton or _G["LibAHFrame-1.0-MerchantMaster_Buy"]
	local cancelBtn = (ns.AHCancelTab and ns.AHCancelTab.tabButton) or _G["LibAHFrame-1.0-MerchantMaster_Cancel"]
	local logoBtn = _G.MerchantMasterAHTabBtn
	check(sellBtn and sellBtn:IsShown() and buyBtn and buyBtn:IsShown() and cancelBtn and cancelBtn:IsShown(),
		"Full mode shows MM Sell, MM Buy, and MM Cancel bottom tabs")
	check(logoBtn and logoBtn:IsShown(), "Full mode shows [MM Logo] Buying List button")

	-- Switch to Short (1x MM): preserves active tab view ("buy") inside Hub, hides 3 individual tabs + logo
	tab.SelectTab()
	check(tab.IsShown(), "MM Buy is active before switching full -> short")
	ch.SetAHTabsMode("short")
	local hubBtn = ch.hubTabButton or _G["LibAHFrame-1.0-MerchantMaster_Hub"]
	check(hubBtn ~= nil and hubBtn:IsShown() and hubBtn:GetText() == "MM",
		"Short mode shows single 'MM' bottom tab button")
	check((not sellBtn:IsShown()) and (not buyBtn:IsShown()) and (not cancelBtn:IsShown()) and (not (logoBtn and logoBtn:IsShown())),
		"Short mode hides separate MM Sell, MM Buy, MM Cancel, and [MM Logo] tabs")
	check(ch.IsHubShown() and tab.IsShown() and ch.hubHeaderBar:IsShown() and not ch.hubMenu:IsShown(),
		"Switching full->short while on MM Buy preserves Buy view embedded inside Hub")

	-- Clicking "< Hub" returns to the 3-card chooser menu
	ch.hubBackBtn:Click("LeftButton")
	check(ch.IsHubShown() and ch.hubMenu:IsShown() and not ch.hubHeaderBar:IsShown() and not tab.IsShown(),
		"Clicking '< Hub' hides sub-view and displays the 3-card MM Hub chooser")

	-- Opening MM Sell from Hub chooser embeds AHSellTab inside hubContent
	ch.OpenHubSubView("sell")
	check(ch.IsHubShown() and not ch.hubMenu:IsShown() and ch.hubHeaderBar:IsShown() and sellTab.IsShown(),
		"Opening MM Sell from Hub embeds AHSellTab inside hubContent")
	check(sellTab.frame and sellTab.frame:GetParent() == ch.hubContent,
		"Embedded AHSellTab parented to hubContent")

	-- Switching to MM Cancel via top switcher pill hides Sell and embeds Cancel
	ch.hubNavBtns.cancel:Click("LeftButton")
	check(not sellTab.IsShown() and ns.AHCancelTab and ns.AHCancelTab.IsShown(),
		"Hub top pill switches cleanly from MM Sell to MM Cancel")
	check(ns.AHCancelTab and ns.AHCancelTab.frame and ns.AHCancelTab.frame:GetParent() == ch.hubContent,
		"Embedded AHCancelTab parented to hubContent")

	-- Programmatic AHBuyTab.SelectTab() while in Short mode routes into Hub instead of standalone tab
	check(tab.SelectTab() == true and ch.IsHubShown() and tab.IsShown() and not (ns.AHCancelTab and ns.AHCancelTab.IsShown()),
		"Short mode routes programmatic SelectTab() through Hub")

	-- Closing AH resets Hub sub-view back to closed cleanly
	ch.OnAuctionHouseClosed()
	check(not ch.IsHubShown() and not tab.IsShown(), "OnAuctionHouseClosed hides Hub and active embedded sub-view")

	-- Re-opening Hub tab directly shows the 3-card chooser screen
	ch.SelectHubTab()
	check(ch.IsHubShown() and ch.hubMenu:IsShown() and not ch.hubHeaderBar:IsShown(),
		"Selecting MM Hub tab shows 3-card Buy/Sell/Cancel chooser screen")

	-- None mode hides everything including Hub button, blocks SelectTab(), and restores Blizzard view
	ch.SetAHTabsMode("none")
	check((not hubBtn:IsShown()) and (not sellBtn:IsShown()) and (not buyBtn:IsShown()) and (not cancelBtn:IsShown())
		and (not (logoBtn and logoBtn:IsShown())) and not ch.IsHubShown(),
		"None mode hides Hub tab, all MM tabs, and [MM Logo]")
	check(tab.SelectTab() == false and not tab.IsShown() and not ch.IsHubShown(),
		"None mode blocks SelectTab() from opening MM tabs")

	-- Live switching back to Full restores all 3 individual tabs, reparents frames to AH, and preserves LibAHTab spacing
	ch.SetAHTabsMode("full")
	check(sellBtn:IsShown() and buyBtn:IsShown() and cancelBtn:IsShown() and (logoBtn and logoBtn:IsShown()) and not hubBtn:IsShown(),
		"Switching back to full mode restores MM Sell/Buy/Cancel + [MM Logo] and hides MM Hub tab")
	check(tab.frame:GetParent() == _G.AuctionHouseFrame and sellTab.frame:GetParent() == _G.AuctionHouseFrame,
		"Full mode reparents Buy/Sell tabFrames back to AuctionHouseFrame")

	if lib and type(lib.RelayoutTabs) == "function" then
		ch.SetAHTabsMode("short")
		local pt = hubBtn._points and hubBtn._points[1]
		check(pt ~= nil and pt[2] == (lib.internalState and lib.internalState.rootFrame),
			"LibAHTab RelayoutTabs anchors single visible 'MM' tab cleanly at rootFrame without hidden-tab gap")
		ch.SetAHTabsMode("full")
	end

	_G.MerchantMasterDB.ahTabsMode = savedMode
	ch.ApplyAHTabsMode()
	tab.SelectTab()
end

---------------------------------------------------------------------------------------------------
-- Round 5: Phase-1 P0 Regression Contracts (AH-001, AH-004, AH-005, AH-006, AH-007, AH-008, AH-009, AH-010)
---------------------------------------------------------------------------------------------------
do
	-- AH-001: 1/N non-commodity bucket division, unit-price sort, shallow-copy Capture seed, bucket decrement on purchase
	tab.SelectTab()
	local origMaxStack = _G.C_Item and _G.C_Item.GetItemMaxStackSizeByID
	if _G.C_Item then
		_G.C_Item.GetItemMaxStackSizeByID = function(id)
			if id == 19019 then return 1 end
			if id == 19020 then return 5 end
			if id == 88881 then return nil end
			return origMaxStack and origMaxStack(id) or 1
		end
	end
	mockKeyInfo[19019] = { itemName = "Thunderfury Blade", quality = 4, iconFileID = 135340, isCommodity = false }
	local bucketKey = { itemID = 19019, itemLevel = 60, itemSuffix = 0 }
	eng.SelectItem({ itemID = 19019, itemKey = bucketKey, name = "Thunderfury Blade", isCommodity = false })
	local rawBucketInfo = {
		auctionID = 81001, itemKey = bucketKey,
		itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury Blade]|h|r",
		buyoutAmount = 50000, bidAmount = 40000, quantity = 5,
		containsOwnerItem = false, owners = { "SellerA", "SellerB" }, totalNumberOfOwners = 5,
	}
	local rawSingleInfo = {
		auctionID = 81002, itemKey = bucketKey,
		itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury Blade]|h|r",
		buyoutAmount = 45000, bidAmount = 40000, quantity = 1,
		containsOwnerItem = false, owners = { "SellerC" }, totalNumberOfOwners = 1,
	}
	mockItemResults[19019] = { rawBucketInfo, rawSingleInfo }
	eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", bucketKey)
	local st5 = eng.GetState()
	check(#st5.itemListings == 2, "AH-001: 2 non-commodity listings ingested")
	check(st5.itemListings[1].auctionID == 81002 and st5.itemListings[1].unitPrice == 45000,
		"AH-001: sortItemEntries orders 45000c single before 50000c 5-unit bucket (got aid=" .. tostring(st5.itemListings[1].auctionID) .. " u=" .. tostring(st5.itemListings[1].unitPrice) .. ")")
	check(st5.itemListings[2].auctionID == 81001 and st5.itemListings[2].unitPrice == 50000
		and st5.itemListings[2].quantity == 1 and st5.itemListings[2].lotQty == 1 and st5.itemListings[2].bucketCount == 5,
		"AH-001: 5-owner BoE bucket resolves lotQty=1, bucketCount=5, unitPrice=50000 (not 1/5 = 10000)")

	-- Buy from the 5-unit bucket -> Capture.CacheAuctionInfo receives shallow copy with quantity=1 without mutating rawInfo!
	local capturedSeedQty = nil
	local origCapWrap = ns.Analytics and ns.Analytics.Capture and ns.Analytics.Capture.CacheAuctionInfo
	if ns.Analytics and ns.Analytics.Capture then
		ns.Analytics.Capture.CacheAuctionInfo = function(info, fallbackKey)
			capturedSeedQty = info and info.quantity
			return origCapWrap and origCapWrap(info, fallbackKey)
		end
	end
	eng.SelectItemAuction(81001)
	local sqBeforeBucketBuy = #searchQueries
	check(eng.BuyItemAuction(81001) == true, "AH-001: BuyItemAuction on 5-unit bucket succeeds")
	check(capturedSeedQty == 1 and rawBucketInfo.quantity == 5,
		"AH-001: Capture.CacheAuctionInfo received shallow copy quantity=1 while rawBucketInfo.quantity remained 5")
	if ns.Analytics and ns.Analytics.Capture then
		ns.Analytics.Capture.CacheAuctionInfo = origCapWrap
	end
	eng.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 81001)
	local bucketAfter = nil
	for _, r in ipairs(st5.itemListings) do
		if r.auctionID == 81001 then bucketAfter = r end
	end
	check(bucketAfter ~= nil and bucketAfter.bucketCount == 4,
		"AH-001: Purchase from 5-unit bucket decrements bucketCount to 4 instead of wiping remaining 4 listings")
	check(#searchQueries == sqBeforeBucketBuy + 1,
		"AH-001: Purchase from multi-unit bucket triggers fresh SendSearchQuery for next auctionID")
	eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", bucketKey)

	-- AH-004: Synchronous PlaceBid / StartCommoditiesPurchase / ConfirmCommoditiesPurchase re-entrancy guards
	local origPlaceBid = _G.C_AuctionHouse.PlaceBid
	_G.C_AuctionHouse.PlaceBid = function(aid, amt)
		origPlaceBid(aid, amt)
		eng.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", aid)
	end
	eng.SelectItemAuction(81002)
	local okSyncBid = eng.BuyItemAuction(81002)
	check(okSyncBid == true and st5.pendingItemBuy == nil and tostring(st5.notice or ""):find("Purchased", 1, true) ~= nil,
		"AH-004: Synchronous PlaceBid completion does not crash and preserves Purchased notice")
	_G.C_AuctionHouse.PlaceBid = origPlaceBid

	local origStartComm = _G.C_AuctionHouse.StartCommoditiesPurchase
	local origConfComm = _G.C_AuctionHouse.ConfirmCommoditiesPurchase
	eng.SelectItem(cartSrc[1])
	mockCommResults[2447] = { { unitPrice = 100, quantity = 10, numOwnerItems = 0, containsOwnerItem = false } }
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	eng.SetQuantity(2)
	_G.C_AuctionHouse.StartCommoditiesPurchase = function(id, q)
		origStartComm(id, q)
		eng.HandleEvent("COMMODITY_PRICE_UPDATED", 100, 200)
	end
	check(eng.StartCommodityBuy() == true and st5.quote ~= nil and st5.quote.state == "awaiting_confirm"
		and tostring(st5.notice or ""):find("Quote locked", 1, true) ~= nil,
		"AH-004: Synchronous StartCommoditiesPurchase preserves Quote locked notice")
	_G.C_AuctionHouse.StartCommoditiesPurchase = origStartComm
	_G.C_AuctionHouse.ConfirmCommoditiesPurchase = function(id, q)
		origConfComm(id, q)
		eng.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
	end
	check(eng.ConfirmCommodityBuy() == true and st5.quote == nil
		and tostring(st5.notice or ""):find("Bought", 1, true) ~= nil or st5.pendingSearch ~= nil,
		"AH-004: Synchronous ConfirmCommoditiesPurchase completes cleanly without clobbering state")
	_G.C_AuctionHouse.ConfirmCommoditiesPurchase = origConfComm
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)

	-- AH-005: Watchdogs + UI_ERROR_MESSAGE clearing pendingSearch/browsePending + cancelBtn TTL expiry guard
	local origAfter5 = _G.C_Timer.After
	local qTimers5 = {}
	_G.C_Timer.After = function(delay, cb)
		if (delay or 0) <= 0 then
			return origAfter5(delay, cb)
		end
		qTimers5[#qTimers5 + 1] = { delay = delay, due = mockNow + delay, cb = cb }
	end
	local function drainTimers5(delta)
		mockNow = mockNow + delta
		local i = 1
		while i <= #qTimers5 do
			local t = qTimers5[i]
			if t.due <= mockNow then
				table.remove(qTimers5, i)
				t.cb()
			else
				i = i + 1
			end
		end
	end
	-- Watchdog on browsePending (15s)
	eng.SearchBrowse("Peacebloom")
	check(st5.browsePending == true and ns.AHChannel.GetOwner() == "ah_buy", "AH-005: SearchBrowse arms browsePending + ah_buy")
	drainTimers5(15.1)
	check(st5.browsePending == false and ns.AHChannel.GetOwner() == nil, "AH-005: 15s watchdog clears stuck browsePending and releases ah_buy")
	-- UI_ERROR_MESSAGE clears stuck pendingSearch
	eng.SelectItem(cartSrc[1])
	check(st5.pendingSearch ~= nil, "AH-005: pendingSearch active before UI error")
	check(eng.HandleEvent("UI_ERROR_MESSAGE", 1, "Auction house is throttled.") == true, "AH-005: AH UI_ERROR_MESSAGE clears pendingSearch")
	check(st5.pendingSearch == nil and ns.AHChannel.GetOwner() == nil, "AH-005: pendingSearch cleared and channel released on UI_ERROR_MESSAGE")
	-- Confirm TTL timer expires ownAltConfirm & hides cancelBtn
	eng.SelectItem({ itemID = 19019, itemKey = bucketKey, name = "Thunderfury Blade", isCommodity = false })
	mockItemResults[19019] = {
		{ auctionID = 81009, itemKey = bucketKey, buyoutAmount = 22000, bidAmount = 20000, quantity = 1, containsOwnerItem = false, owners = { "BankAlt" }, totalNumberOfOwners = 1 },
	}
	eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", bucketKey)
	eng.SelectItemAuction(81009)
	eng.BuyItemAuction(81009)
	tab.Render()
	check(st5.ownAltConfirm ~= nil and tab.cancelBtn:IsShown() == true, "AH-005: ownAltConfirm shows cancelBtn while active")
	drainTimers5(4.2)
	tab.Render()
	check(st5.ownAltConfirm == nil and tab.cancelBtn:IsShown() == false, "AH-005: TTL timer clears expired ownAltConfirm and hides cancelBtn")
	_G.C_Timer.After = origAfter5

	-- AH-006: Pre-throttle SearchBrowse/sendSelectedItemQuery does not acquire channel; SelectItem clears stale browse/search/queued closures
	local origThrottleReady5 = _G.C_AuctionHouse.IsThrottledMessageSystemReady
	_G.C_AuctionHouse.IsThrottledMessageSystemReady = function() return false end
	local okThrB, errThrB = eng.SearchBrowse("Peacebloom")
	check(okThrB == false and errThrB == "throttled" and st5.browsePending == false and ns.AHChannel.GetOwner() == nil,
		"AH-006: Pre-throttle SearchBrowse does not set browsePending or leak AHChannel(ah_buy)")
	-- Selecting another item clears queuedThrottledAction & bumps queryGen so Item A closure never fires
	local bqBeforeStale = #browseQueries
	eng.SelectItem(2447, { noQuery = true })
	_G.C_AuctionHouse.IsThrottledMessageSystemReady = origThrottleReady5
	eng.HandleEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
	check(#browseQueries == bqBeforeStale, "AH-006: SelectItem(noQuery) cleared stale queued browse closure")

	-- AH-007: Foreign AHChannel owner guards + browsePending required + hardened isBuyAHUIError
	eng.SelectItem(cartSrc[1])
	mockCommResults[2447] = { { unitPrice = 100, quantity = 10, numOwnerItems = 0, containsOwnerItem = false } }
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	eng.SetQuantity(2)
	eng.StartCommodityBuy()
	eng.HandleEvent("COMMODITY_PRICE_UPDATED", 100, 200)
	local lockedNotice = st5.notice
	check(eng.HandleEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") == false and st5.notice == lockedNotice,
		"AH-007: BROWSE_RESULTS_UPDATED ignored when browsePending==false so locked quote notice is not clobbered")
	-- Unrelated UI errors with "bid"/"already"/"no longer" substrings must NOT abort quote!
	check(eng.HandleEvent("UI_ERROR_MESSAGE", 1, "That spell is forbidden.") == false and st5.quote ~= nil,
		"AH-007: 'forbidden' does not falsely match 'bid' in isBuyAHUIError")
	check(eng.HandleEvent("UI_ERROR_MESSAGE", 1, "Already known.") == false and st5.quote ~= nil,
		"AH-007: 'Already known.' does not falsely match in isBuyAHUIError")
	check(eng.HandleEvent("UI_ERROR_MESSAGE", 1, "You are no longer rested.") == false and st5.quote ~= nil,
		"AH-007: 'no longer rested' does not falsely match in isBuyAHUIError")
	eng.CancelPending("user_cancel")
	-- Foreign owner ("sniper") causes HandleEvent to bail cleanly
	ns.AHChannel.TryAcquire("sniper", { kind = "test", preemptScan = true })
	check(eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447) == false,
		"AH-007: Foreign AHChannel owner 'sniper' causes AHBuyEngine.HandleEvent to bail")
	ns.AHChannel.Release("sniper")

	-- AH-008 & AH-009: UI_AHSellTab anyPriceBoxFocused, SPACE & Enter warning gate, HideTab channel release
	local sellTab5 = ns.AHSellTab
	if sellTab5 then
		local origNumS5 = _G.C_Container.GetContainerNumSlots
		local origItemS5 = _G.C_Container.GetContainerItemInfo
		local origSellValid5 = _G.C_AuctionHouse.IsSellItemValid
		_G.C_Container.GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end
		_G.C_Container.GetContainerItemInfo = function(b, s)
			if b == 0 and s == 1 then
				return { itemID = 2447, stackCount = 10, quality = 1, iconFileID = 134187, hyperlink = "|cffffffff|Hitem:2447::::::::60:::::|h[Peacebloom]|h|r", isBound = false }
			end
			return nil
		end
		_G.C_AuctionHouse.IsSellItemValid = function() return true end
		sellTab5.SelectTab()
		sellTab5.HandleBagDrop(0, 1)
		local sl5 = of.GetState().stages.sell
		-- AH-008a: Focusing G box prevents live Render from overwriting S/C boxes
		local gF = true
		local origGF = sellTab5.sellPriceGBox.HasFocus
		sellTab5.sellPriceGBox.HasFocus = function() return gF end
		sellTab5.sellPriceGBox:SetText("12")
		sellTab5.sellPriceSBox:SetText("34")
		sellTab5.sellPriceCBox:SetText("56")
		sellTab5.Render()
		check(sellTab5.sellPriceSBox:GetText() == "34" and sellTab5.sellPriceCBox:GetText() == "56",
			"AH-008: Focusing Gold box preserves sibling Silver/Copper EditBox text during Render")
		gF = false
		sellTab5.sellPriceGBox.HasFocus = origGF
		-- AH-008b: warningConfirm unbinds SPACE even when cur.channel == 'ah' and blocks Enter confirmation
		sellTab5.Render() -- resync EditBoxes to current item price after releasing G-box focus
		sl5.warningConfirm = { kind = "low_price", expiresAt = mockNow + 10 }
		mockInCombat = false
		mockKeyFocus = nil
		ch.ClearAllSpaceBindings()
		activeOverrideBtn = nil
		sellTab5.SyncSpaceBinding()
		check(activeOverrideBtn == nil, "AH-008: SPACE explicitly unbound when sl.warningConfirm ~= nil even with active AH item")
		local warnConfirmCalls = 0
		local origConfirmWarn = of.ConfirmLowPriceSellPost
		of.ConfirmLowPriceSellPost = function(...)
			warnConfirmCalls = warnConfirmCalls + 1
			return origConfirmWarn and origConfirmWarn(...)
		end
		local onEnterG = sellTab5.sellPriceGBox:GetScript("OnEnterPressed")
		if onEnterG then onEnterG(sellTab5.sellPriceGBox) end
		of.ConfirmLowPriceSellPost = origConfirmWarn
		check(warnConfirmCalls == 0 and sl5.warningConfirm ~= nil,
			"AH-008: Pressing Enter does not confirm/bypass sl.warningConfirm")
		sl5.warningConfirm = nil
		-- AH-009: HideTab clears pendingSearch/pendingKeyPrime/pendingRetryScan and releases AHChannel('orderflow_sell')
		ns.AHChannel.TryAcquire("orderflow_sell", { kind = "sell_scan", preemptScan = true })
		sl5.pendingSearch = { serial = 99 }
		sl5.pendingKeyPrime = { serial = 99 }
		sl5.pendingRetryScan = { retrySerial = 99 }
		sl5.pendingPost = nil
		sellTab5.HideTab()
		check(sl5.pendingSearch == nil and sl5.pendingKeyPrime == nil and sl5.pendingRetryScan == nil
			and ns.AHChannel.GetOwner() == nil,
			"AH-009: HideTab cancels pending sell search/prime/retry and releases AHChannel('orderflow_sell')")
		_G.C_Container.GetContainerNumSlots = origNumS5
		_G.C_Container.GetContainerItemInfo = origItemS5
		_G.C_AuctionHouse.IsSellItemValid = origSellValid5
		if of.ClearSellStage then of.ClearSellStage() end
		tab.SelectTab()
	end

	-- AH-010: Uncached numeric itemID routes to SelectItem; cold isCommodity==nil defers query until ITEM_KEY_ITEM_INFO_RECEIVED;
	-- empty-first-response retries once without wedging >50-lot items; vendorAlert updates on SelectItemAuction/prune; getOwnAltSet reacts to in-place db.chars mutation
	local origCommStatus5 = _G.C_AuctionHouse.GetItemCommodityStatus
	mockKeyInfo[88881] = nil
	_G.C_AuctionHouse.GetItemCommodityStatus = function(id)
		if id == 88881 then
			return mockKeyInfo[88881] and (mockKeyInfo[88881].isCommodity and 2 or 1) or 0
		end
		return origCommStatus5(id)
	end
	local bqBeforeNum = #browseQueries
	local sqBeforeNum = #searchQueries
	check(eng.SearchBrowse("88881") == true, "AH-010: Uncached numeric itemID in SearchBrowse routes cleanly to SelectItem(88881)")
	check(#browseQueries == bqBeforeNum and st5.selectedItem and st5.selectedItem.itemID == 88881,
		"AH-010: Uncached numeric itemID skipped literal SendBrowseQuery and selected item 88881")
	check(#searchQueries == sqBeforeNum and st5.pendingKeyPrime ~= nil,
		"AH-010: Cold item with unknown isCommodity deferred SendSearchQuery via pendingKeyPrime")
	mockKeyInfo[88881] = { itemName = "Cold Herb", quality = 1, iconFileID = 134187, isCommodity = true }
	eng.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 88881)
	check(st5.pendingKeyPrime == nil and st5.selectedItem.isCommodity == true and #searchQueries == sqBeforeNum + 1,
		"AH-010: ITEM_KEY_ITEM_INFO_RECEIVED resolved isCommodity=true and dispatched SendSearchQuery")
	-- Empty-first-response retry once vs >50-lot non-wedging
	local origHasFullComm5 = _G.C_AuctionHouse.HasFullCommoditySearchResults
	_G.C_AuctionHouse.HasFullCommoditySearchResults = function() return false end
	mockCommResults[88881] = {}
	local sqBeforeEmpty = #searchQueries
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 88881)
	check(#searchQueries == sqBeforeEmpty + 1 and st5.pendingSearch ~= nil and st5.pendingSearch.retriedEmpty == true,
		"AH-010: Empty-first-response (count=0, HasFull=false) retried once")
	-- Page 1 arrives with rows while HasFull=false (>50-lot item) -> MUST release pendingSearch immediately without wedging!
	mockCommResults[88881] = { { unitPrice = 200, quantity = 60, numOwnerItems = 0, containsOwnerItem = false } }
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 88881)
	check(st5.pendingSearch == nil and ns.AHChannel.GetOwner() == nil and #st5.commodityListings == 1,
		"AH-010: >50-lot page 1 (count>0, HasFull=false) released pendingSearch & ah_buy without wedging")
	_G.C_AuctionHouse.HasFullCommoditySearchResults = origHasFullComm5
	_G.C_AuctionHouse.GetItemCommodityStatus = origCommStatus5
	mockKeyInfo[88881] = nil

	-- AH-010: In-place db.chars mutation invalidates getOwnAltSet() cache
	_G.MerchantMasterDB.chars["Normal-Horde-FreshAlt5"] = { name = "FreshAlt5" }
	eng.SelectItem({ itemID = 19019, itemKey = bucketKey, name = "Thunderfury Blade", isCommodity = false })
	mockItemResults[19019] = {
		{ auctionID = 81050, itemKey = bucketKey, buyoutAmount = 30000, bidAmount = 25000, quantity = 1, containsOwnerItem = false, owners = { "FreshAlt5" }, totalNumberOfOwners = 1 },
	}
	eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", bucketKey)
	check(st5.itemListings[1] and st5.itemListings[1].ownAltName == "FreshAlt5",
		"AH-010: getOwnAltSet() detects in-place MerchantMasterDB.chars mutation")
	_G.MerchantMasterDB.chars["Normal-Horde-FreshAlt5"] = nil

	if _G.C_Item then _G.C_Item.GetItemMaxStackSizeByID = origMaxStack end
end

---------------------------------------------------------------------------------------------------
-- 16. Phase-2 Performance Regression Contracts (AH-024, AH-025, AH-026)
---------------------------------------------------------------------------------------------------
do
	local st6 = eng.GetState()

	-- AH-025a: Memoized Cart & Watchlist source lists with lazy visible-row EnsureRowMeta
	local keyInfoCalls6 = 0
	local origGetKeyInfo6 = _G.C_AuctionHouse.GetItemKeyInfo
	_G.C_AuctionHouse.GetItemKeyInfo = function(k)
		keyInfoCalls6 = keyInfoCalls6 + 1
		return origGetKeyInfo6(k)
	end
	local canonCalls6 = 0
	local origGetCanon6 = ns.GetCanonicalItemPrice
	ns.GetCanonicalItemPrice = function(iid)
		canonCalls6 = canonCalls6 + 1
		if iid == 2447 then return { price = 420, listed = 19 } end
		if iid == 2449 then return { price = 610, listed = 7 } end
		return origGetCanon6 and origGetCanon6(iid) or nil
	end

	of.LoadFromShoppingRows({
		{ itemID = 2447, name = "Peacebloom", qty = 10, ahUnitPrice = 120 },
		{ itemID = 19019, name = "Thunderfury Blade", qty = 1, ahUnitPrice = 25000 },
	})
	st6.cartCacheDirty = true
	keyInfoCalls6 = 0
	local c1 = eng.GetSourceItems("cart")
	check(#c1 == 2 and c1[1].itemID == 2447 and c1[1]._metaResolved == false and keyInfoCalls6 == 0,
		"AH-025: Cart source list builds lazily without eager GetItemKeyInfo calls")
	local c2 = eng.GetSourceItems("cart")
	check(c2 == c1, "AH-025: Repeated GetSourceItems('cart') returns memoized table ref")
	-- In-place remaining mutation invalidates Cart cache immediately
	local ofSt6 = of.GetState()
	ofSt6.stages.ah.items[1].remaining = 7
	local c3 = eng.GetSourceItems("cart")
	check(c3 ~= c1 and c3[1].remaining == 7,
		"AH-025: In-place OrderFlow cart remaining mutation invalidates S.cartCache")
	-- Rendering Cart sub-tab lazily resolves visible rows via EnsureRowMeta
	tab.SelectTab()
	tab.SetSubTab("cart")
	check(c3[1]._metaResolved == true and keyInfoCalls6 >= 1,
		"AH-025: renderCartList lazily runs EnsureRowMeta on visible cart rows")
	tab.SetSubTab("listings")

	-- Mouse-wheel scroll passes prefetched items (calls GetSourceItems once, not twice)
	local origGetSrc6 = eng.GetSourceItems
	local srcCallCount6 = 0
	eng.GetSourceItems = function(src)
		srcCallCount6 = srcCallCount6 + 1
		return origGetSrc6(src)
	end
	eng.SetSource("recent")
	tab.Render()
	srcCallCount6 = 0
	local srcWheel = tab.sourceListArea and tab.sourceListArea:GetScript("OnMouseWheel")
	if srcWheel then srcWheel(tab.sourceListArea, -1) end
	check(srcCallCount6 == 1,
		"AH-025: sourceListArea mouse-wheel scroll calls GetSourceItems once (got " .. tostring(srcCallCount6) .. ")")
	eng.GetSourceItems = origGetSrc6

	-- Watchlist memoization + lazy EnsureRowMeta + Watchlist mutation & priceRev invalidation
	if ns.Watchlist and ns.Watchlist.Add then
		st6.watchlistCacheDirty = true
		canonCalls6 = 0
		keyInfoCalls6 = 0
		local w1 = eng.GetSourceItems("watchlist")
		check(#w1 >= 1 and w1[1]._metaResolved == false and canonCalls6 == 0 and keyInfoCalls6 == 0,
			"AH-025: Watchlist source list builds lazily without eager GetCanonicalItemPrice/GetItemKeyInfo")
		local w2 = eng.GetSourceItems("watchlist")
		check(w2 == w1, "AH-025: Repeated GetSourceItems('watchlist') returns memoized table ref")
		eng.EnsureRowMeta(w1[1])
		check(w1[1]._metaResolved == true and w1[1].minPrice == 420 and canonCalls6 == 1,
			"AH-025: EnsureRowMeta lazily hydrates Watchlist row canonical price (got " .. tostring(w1[1].minPrice) .. ")")
		ns.Watchlist.Add({ kind = "item", itemID = 2449, name = "Earthroot" })
		local w3 = eng.GetSourceItems("watchlist")
		check(w3 ~= w1 and #w3 >= 2, "AH-025: Watchlist mutation invalidates S.watchlistCache")
		ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
		local w4 = eng.GetSourceItems("watchlist")
		check(w4 ~= w3, "AH-025: priceCacheEpoch bump invalidates S.watchlistCache")
	end

	-- AH-025b: Pooled processItemResults & in-place wipe of S.commodityListings/S.itemListings
	local commArrRef = st6.commodityListings
	local itemArrRef = st6.itemListings
	local gearKey6 = { itemID = 19019, itemLevel = 60, itemSuffix = 0 }
	eng.SelectItem({ itemID = 19019, itemKey = gearKey6, name = "Thunderfury Blade", isCommodity = false })
	mockItemResults[19019] = {
		{ auctionID = 92001, itemKey = gearKey6, buyoutAmount = 40000, bidAmount = 35000, quantity = 1, containsOwnerItem = false, owners = { "SellerA" }, totalNumberOfOwners = 1 },
		{ auctionID = 92002, itemKey = gearKey6, buyoutAmount = 45000, bidAmount = 40000, quantity = 1, containsOwnerItem = false, owners = { "SellerB" }, totalNumberOfOwners = 1 },
	}
	eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", gearKey6)
	check(st6.itemListings == itemArrRef and st6.commodityListings == commArrRef and #st6.itemListings == 2,
		"AH-025: processItemResults preserves pooled S.itemListings & S.commodityListings array refs")
	local pooledRowA, pooledRowB = st6.itemListings[1], st6.itemListings[2]
	eng.SelectItem({ itemID = 2447, itemKey = { itemID = 2447, itemLevel = 0, itemSuffix = 0 }, name = "Peacebloom", isCommodity = true })
	check(st6.itemListings == itemArrRef and #st6.itemListings == 0 and #st6.itemRowPool >= 2,
		"AH-025: SelectItem wipes S.itemListings in place and recycles rows into S.itemRowPool")
	mockCommResults[2447] = {
		{ unitPrice = 100, quantity = 10, numOwnerItems = 0, containsOwnerItem = false },
		{ unitPrice = 110, quantity = 20, numOwnerItems = 0, containsOwnerItem = false },
	}
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	check(st6.commodityListings == commArrRef and #st6.commodityListings == 2,
		"AH-025: processCommodityResults preserves pooled S.commodityListings ref")
	eng.SelectItem({ itemID = 19019, itemKey = gearKey6, name = "Thunderfury Blade", isCommodity = false })
	eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", gearKey6)
	local reusedAny = (st6.itemListings[1] == pooledRowA or st6.itemListings[1] == pooledRowB
		or st6.itemListings[2] == pooledRowA or st6.itemListings[2] == pooledRowB)
	check(st6.itemListings == itemArrRef and reusedAny,
		"AH-025: Second processItemResults batch reuses pooled item row tables")

	-- AH-025c: Gate S.recentCacheDirty on ITEM_KEY_ITEM_INFO_RECEIVED
	eng.SetSource("search")
	local recList6 = eng.GetSourceItems("recent")
	check(st6.recentCacheDirty == false and #recList6 >= 1, "AH-025 setup: recentCache clean after build")
	eng.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", 777777)
	check(st6.recentCacheDirty == false,
		"AH-025: Unrelated ITEM_KEY_ITEM_INFO_RECEIVED does NOT dirty S.recentCacheDirty")
	eng.HandleEvent("ITEM_KEY_ITEM_INFO_RECEIVED", recList6[1].itemID)
	check(st6.recentCacheDirty == true,
		"AH-025: Matching ITEM_KEY_ITEM_INFO_RECEIVED marks S.recentCacheDirty = true")

	_G.C_AuctionHouse.GetItemKeyInfo = origGetKeyInfo6
	ns.GetCanonicalItemPrice = origGetCanon6

	-- AH-024 & AH-026: UI_AHSellTab bag rescan fix, single open render, keystroke cache, history cache, depth memo
	local sellTab6 = ns.AHSellTab
	if sellTab6 then
		local origNumS6 = _G.C_Container.GetContainerNumSlots
		local origItemS6 = _G.C_Container.GetContainerItemInfo
		local origSellValid6 = _G.C_AuctionHouse.IsSellItemValid
		local origScanBags6 = of.ScanSellableBags
		local origTrend7d6 = ns.MarketScan and ns.MarketScan.GetItemTrend7d
		local bagScanCalls6 = 0

		_G.C_Container.GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end
		_G.C_Container.GetContainerItemInfo = function(b, s)
			if b == 0 and s == 1 then
				return { itemID = 2447, stackCount = 10, quality = 1, iconFileID = 134187, hyperlink = "|cffffffff|Hitem:2447::::::::60:::::|h[Peacebloom]|h|r", isBound = false }
			end
			return nil
		end
		_G.C_AuctionHouse.IsSellItemValid = function() return true end
		of.ScanSellableBags = function(...)
			bagScanCalls6 = bagScanCalls6 + 1
			return origScanBags6(...)
		end

		-- AH-024a: Single render on SelectTab open (even when _mmRenderDirty==true and active item triggers auto-scan)
		sellTab6.HideTab()
		sellTab6.SelectTab()
		sellTab6.HandleBagDrop(0, 1)
		sellTab6.HideTab()
		if sellTab6.frame then sellTab6.frame._mmRenderDirty = true end
		local renderBeforeOpen = sellTab6._renderSerial or 0
		bagScanCalls6 = 0
		sellTab6.SelectTab()
		check((sellTab6._renderSerial or 0) - renderBeforeOpen == 1,
			"AH-024: SelectTab open performs exactly 1 Render (got " .. tostring((sellTab6._renderSerial or 0) - renderBeforeOpen) .. ")")
		check(bagScanCalls6 == 1,
			"AH-024: SelectTab open performs exactly 1 bag scan (got " .. tostring(bagScanCalls6) .. ")")

		-- AH-024b: app.bagsDirty == true alone does NOT cause infinite bag rescans on repeated Renders
		app.bagsDirty = true
		bagScanCalls6 = 0
		for _ = 1, 5 do
			sellTab6.Render()
		end
		check(bagScanCalls6 == 0,
			"AH-024: 5x Render() with app.bagsDirty==true performs 0 bag rescans (got " .. tostring(bagScanCalls6) .. ")")
		sellTab6.MarkBagsDirty()
		sellTab6.Render()
		check(bagScanCalls6 == 1, "AH-024: Explicit MarkBagsDirty() triggers 1 bag rescan on next Render()")
		sellTab6.Render()
		check(bagScanCalls6 == 1, "AH-024: Subsequent Render() after rescan performs 0 bag rescans")
		app._bagResyncSeq = (app._bagResyncSeq or 0) + 1
		sellTab6.Render()
		check(bagScanCalls6 == 2, "AH-024: Advancing app._bagResyncSeq triggers 1 bag rescan")
		sellTab6.Render()
		check(bagScanCalls6 == 2, "AH-024: Steady app._bagResyncSeq triggers 0 extra rescans")

		-- AH-024c: Embedded Hub Show + ActivateEmbedded deduplicates via _didOnShowActivate
		sellTab6.HideTab()
		local hubHost6 = hostEnv.makeWidget("Frame", "TestHubHost6", _G.UIParent)
		hubHost6:Show()
		sellTab6.AttachEmbedded(hubHost6)
		local embBefore = sellTab6._renderSerial or 0
		sellTab6.frame:Show()
		sellTab6.ActivateEmbedded()
		check((sellTab6._renderSerial or 0) - embBefore == 1,
			"AH-024: Embedded Show + ActivateEmbedded renders exactly once (got " .. tostring((sellTab6._renderSerial or 0) - embBefore) .. ")")
		sellTab6.HideTab()
		sellTab6.EnsureAttached()
		sellTab6.SelectTab()

		-- AH-024d: Non-Tabs fallback installs consolidated lifecycle hooks so OnHide cancels pending search
		local origAHF6 = _G.AuctionHouseFrame
		local liteAH6 = hostEnv.makeWidget("Frame", "LiteAHFrame6", _G.UIParent)
		liteAH6:Show()
		_G.AuctionHouseFrame = liteAH6
		sellTab6.EnsureAttached()
		sellTab6.SelectTab()
		local slLite6 = of.GetState().stages.sell
		slLite6.pendingSearch = { serial = 601 }
		sellTab6.frame:Hide()
		check(sellTab6.frame._mmHooksInstalled == true and slLite6.pendingSearch == nil,
			"AH-024: Non-Tabs EnsureAttached fallback preserves consolidated OnHide lifecycle hook")
		_G.AuctionHouseFrame = origAHF6
		sellTab6.EnsureAttached()
		sellTab6.SelectTab()

		-- AH-026a: Keystrokes in price/bid EditBoxes hit _limitCache + _depositCache + _btnGateCache (0 bag/deposit storms)
		sellTab6.Render()
		local limCalls6, depCalls6, btnCalls6 = 0, 0, 0
		local origLim6 = of.GetSellPostLimit
		local origDep6 = of.ComputeSellDeposit
		local origBtn6 = of.GetSellPostButtonState
		-- Keep exact function references stable via single warm render, then verify 0 calls across 5 price keystrokes
		of.GetSellPostLimit = function(...) limCalls6 = limCalls6 + 1; return origLim6(...) end
		of.ComputeSellDeposit = function(...) depCalls6 = depCalls6 + 1; return origDep6(...) end
		of.GetSellPostButtonState = function(...) btnCalls6 = btnCalls6 + 1; return origBtn6(...) end
		sellTab6.Render() -- warms caches for wrapped fns
		limCalls6, depCalls6, btnCalls6 = 0, 0, 0
		local onTextG = sellTab6.sellPriceGBox:GetScript("OnTextChanged")
		local onTextS = sellTab6.sellPriceSBox:GetScript("OnTextChanged")
		local onTextC = sellTab6.sellPriceCBox:GetScript("OnTextChanged")
		sellTab6.sellPriceGBox:SetText("1"); onTextG(sellTab6.sellPriceGBox, true)
		sellTab6.sellPriceGBox:SetText("12"); onTextG(sellTab6.sellPriceGBox, true)
		sellTab6.sellPriceSBox:SetText("50"); onTextS(sellTab6.sellPriceSBox, true)
		sellTab6.sellPriceCBox:SetText("25"); onTextC(sellTab6.sellPriceCBox, true)
		sellTab6.sellPriceGBox:SetText("0"); sellTab6.sellPriceSBox:SetText("0"); sellTab6.sellPriceCBox:SetText("0")
		onTextG(sellTab6.sellPriceGBox, true)
		local disabledAtZero = (sellTab6.postBtn:IsEnabled() == false)
		sellTab6.sellPriceGBox:SetText("5"); onTextG(sellTab6.sellPriceGBox, true)
		local enabledAtFive = (sellTab6.postBtn:IsEnabled() == true)
		check(limCalls6 == 0 and depCalls6 == 0 and btnCalls6 == 0,
			string.format("AH-026: 6 price keystrokes perform 0 limit/deposit/btnState scans (lim=%d dep=%d btn=%d)", limCalls6, depCalls6, btnCalls6))
		check(disabledAtZero and enabledAtFive,
			"AH-026: Cached live postBtn evaluation disables at 0c and re-enables at 5g immediately")
		-- Changing qty calls GetSellPostButtonState once (which internally calls limit 1x + deposit 1x), and updateSellSummaryReadouts reuses returned deposit (no 2x duplicate)
		local onTextQ = sellTab6.sellQtyBox:GetScript("OnTextChanged")
		sellTab6.sellQtyBox:SetText("4")
		onTextQ(sellTab6.sellQtyBox, true)
		check(btnCalls6 == 1 and depCalls6 == 1 and limCalls6 == 1,
			string.format("AH-026: Qty keystroke calls btnState once and reuses returned deposit without duplicate scan (lim=%d dep=%d btn=%d)", limCalls6, depCalls6, btnCalls6))
		-- Subsequent price edit at new qty=4 hits all 3 caches (0 additional calls)
		sellTab6.sellPriceGBox:SetText("8"); onTextG(sellTab6.sellPriceGBox, true)
		check(btnCalls6 == 1 and depCalls6 == 1 and limCalls6 == 1,
			string.format("AH-026: Price keystroke after qty change hits caches with 0 extra scans (lim=%d dep=%d btn=%d)", limCalls6, depCalls6, btnCalls6))
		of.GetSellPostLimit = origLim6
		of.ComputeSellDeposit = origDep6
		of.GetSellPostButtonState = origBtn6

		-- AH-026b: renderHistoryList reuses cache across Render() calls until epoch/close invalidates
		local trendCalls6 = 0
		if ns.MarketScan then
			local dayNow6 = math.floor(((time and time()) or 1700000000) / 86400)
			ns.MarketScan.GetItemTrend7d = function(iid)
				trendCalls6 = trendCalls6 + 1
				return {
					currentPrice = 5000, trendPct = 5.0, direction = "up", source = "7d",
					points = {
						{ d = dayNow6 - 2, price = 4500, qty = 10, salesPerDay = 4 },
						{ d = dayNow6 - 1, price = 4800, qty = 12, salesPerDay = 5 },
						{ d = dayNow6, price = 5000, qty = 8, salesPerDay = 6 },
					},
				}
			end
			sellTab6.InvalidateHistoryCache()
			sellTab6.SetSubTab("history")
			check(trendCalls6 == 1, "AH-026: First history Render fetches GetItemTrend7d once (got " .. tostring(trendCalls6) .. ")")
			for _ = 1, 4 do sellTab6.Render() end
			check(trendCalls6 == 1, "AH-026: 4x steady history Render() reuses cache (got " .. tostring(trendCalls6) .. ")")
			ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
			sellTab6.Render()
			check(trendCalls6 == 2, "AH-026: priceCacheEpoch bump refreshes history cache (got " .. tostring(trendCalls6) .. ")")
			ns.MarketScan.GetItemTrend7d = origTrend7d6
		end

		-- AH-026c: Memoized totalDepthQty + cached row repaints in renderPricesList
		local sl6 = of.GetState().stages.sell
		if sl6 and sl6.items and sl6.items[sl6.activeIndex] then
			sl6.items[sl6.activeIndex].currentListings = {
				{ price = 5000, quantity = 10, containsOwnerItem = false },
				{ price = 5200, quantity = 25, containsOwnerItem = false },
				{ price = 5500, quantity = 15, containsOwnerItem = true, numOwnerItems = 15 },
			}
			sl6.items[sl6.activeIndex].listingsScanned = true
			sellTab6.SetSubTab("prices")
			check(sellTab6._depthMemo and sellTab6._depthMemo.total == 50,
				"AH-026: _depthMemo caches totalDepthQty = 50 across listings")
			local pVerBefore = sellTab6.sellPricesRows[1]._lastRenderVer
			sellTab6.Render()
			check(sellTab6.sellPricesRows[1]._lastRenderVer == pVerBefore,
				"AH-026: Steady 2nd Render() skips redundant Current Prices row repaint")
		end

		of.ScanSellableBags = origScanBags6
		_G.C_Container.GetContainerNumSlots = origNumS6
		_G.C_Container.GetContainerItemInfo = origItemS6
		_G.C_AuctionHouse.IsSellItemValid = origSellValid6
		if of.ClearSellStage then of.ClearSellStage() end
		sellTab6.HideTab()
		tab.SelectTab()
	end
end

---------------------------------------------------------------------------------------------------
-- 10. Phase 3 Regressions: AH-037 (Multi-Tier Commodity Quote) & AH-046 (MM Buy Sparkline + Depth)
---------------------------------------------------------------------------------------------------
do
	local function stripColorsP3(s)
		return tostring(s or "")
			:gsub("|c%x%x%x%x%x%x%x%x", "")
			:gsub("|r", "")
			:gsub("|T[^|]*UI%-GoldIcon[^|]*|t", "g")
			:gsub("|T[^|]*UI%-SilverIcon[^|]*|t", "s")
			:gsub("|T[^|]*UI%-CopperIcon[^|]*|t", "c")
			:gsub("|T.-|t", "")
	end
	local function srgbLin(c)
		if c <= 0.03928 then return c / 12.92 end
		return ((c + 0.055) / 1.055) ^ 2.4
	end
	local function relLum(r, g, b)
		return 0.2126 * srgbLin(r) + 0.7152 * srgbLin(g) + 0.0722 * srgbLin(b)
	end
	local function contrastOverBg(col, bg)
		local a = col[4] or 1
		local r = col[1] * a + bg[1] * (1 - a)
		local g = col[2] * a + bg[2] * (1 - a)
		local b = col[3] * a + bg[3] * (1 - a)
		local l1 = relLum(bg[1], bg[2], bg[3])
		local l2 = relLum(r, g, b)
		if l1 < l2 then l1, l2 = l2, l1 end
		return (l1 + 0.05) / (l2 + 0.05)
	end

	-- 10a. AH-037: Multi-tier commodity quote does not falsely trigger PRICE JUMP when marginal > blended avg
	local savedComm2447 = mockCommResults[2447]
	mockCommResults[2447] = {
		{ unitPrice = 100, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "SellerA" }, totalNumberOfOwners = 1 },
		{ unitPrice = 120, quantity = 5, containsOwnerItem = false, numOwnerItems = 0, owners = { "SellerB" }, totalNumberOfOwners = 1 },
	}
	tab.SelectTab()
	eng.SelectItem({ itemID = 2447, name = "Peacebloom", isCommodity = true, quality = 1 })
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	eng.SetQuantity(10)
	local costP3 = eng.GetCommodityCost()
	check(costP3 and costP3.totalPrice == 1100 and costP3.unitPrice == 110 and costP3.maxUnitPrice == 120,
		"AH-037: Multi-tier cost expects total=1100, blended avg=110, maxUnit=120")

	mockQuoteRem = 60
	mockInCombat = false
	mockKeyFocus = nil
	local okQ1 = eng.ExecutePrimaryAction()
	local stP3 = eng.GetState()
	check(okQ1 == true and stP3.quote ~= nil
		and stP3.quote.expectedUnitPrice == 110
		and stP3.quote.expectedMaxUnit == 120
		and stP3.quote.expectedTotal == 1100,
		"AH-037: Quote stores expectedUnitPrice=110, expectedMaxUnit=120, expectedTotal=1100")

	-- Blizzard COMMODITY_PRICE_UPDATED reports marginal top-tier unitPrice=120, total=1100
	eng.HandleEvent("COMMODITY_PRICE_UPDATED", 120, 1100)
	local paLock = eng.GetPrimaryAction()
	check(stP3.quote.state == "awaiting_confirm" and stP3.quote.priceJumped == false
		and stP3.quote.quotedAvgUnit == 110
		and paLock.style == "confirm" and paLock.label == "Confirm Buy [Space]",
		"AH-037: Multi-tier exact quote (marginal 120c, total 1100c) stays awaiting_confirm without false PRICE JUMP")
	check(stripColorsP3(stP3.notice):find("1s 10c ea", 1, true) ~= nil,
		"AH-037: Quote locked notice shows blended 1s 10c ea rather than marginal 1s 20c ea (got: " .. stripColorsP3(stP3.notice) .. ")")
	ch.ClearAllSpaceBindings()
	activeOverrideBtn = nil
	check(tab.SyncSpaceBinding() == true, "AH-037: [Space] binding stays enabled on multi-tier exact quote")

	-- Summary Card displays blended unitCost=110c (1s 10c) and vs Market % computed from blended 110c (not marginal 120c)
	stP3.marketRef = 100
	tab.Render()
	local unitTxt = stripColorsP3(tab.sumUnitVal:GetText())
	local mktTxt = stripColorsP3(tab.sumMktVal:GetText())
	check(unitTxt:find("1s", 1, true) ~= nil and unitTxt:find("10c", 1, true) ~= nil and unitTxt:find("20c", 1, true) == nil,
		"AH-037: Summary Card Unit Price shows blended 1s 10c instead of marginal 1s 20c (got: " .. unitTxt .. ")")
	check(mktTxt:find("110%", 1, true) ~= nil,
		"AH-037: Summary Card vs Market % uses blended 110c/100c = 110% (got: " .. mktTxt .. ")")

	-- Genuine total increase (1150 > 1100) DOES trigger price_jump and unbinds [Space]
	eng.HandleEvent("COMMODITY_PRICE_UPDATED", 120, 1150)
	local paRealJump = eng.GetPrimaryAction()
	check(stP3.quote.state == "price_jump" and stP3.quote.priceJumped == true and paRealJump.style == "warning",
		"AH-037: Genuine total jump (1150 > 1100) still flags price_jump warning")
	check(tab.SyncSpaceBinding() == false, "AH-037: Genuine price_jump unbinds [Space]")

	-- Unset expectedTotal fallback uses math.max(expectedUnitPrice, expectedMaxUnit)
	stP3.quote.expectedTotal = 0
	stP3.quote.state = "quoting"
	eng.HandleEvent("COMMODITY_PRICE_UPDATED", 120, 1100)
	check(stP3.quote.state == "awaiting_confirm" and stP3.quote.priceJumped == false,
		"AH-037: Unset expectedTotal accepts unit <= expectedMaxUnit (120 <= 120)")
	stP3.quote.state = "quoting"
	eng.HandleEvent("COMMODITY_PRICE_UPDATED", 125, 1150)
	check(stP3.quote.state == "price_jump" and stP3.quote.priceJumped == true,
		"AH-037: Unset expectedTotal flags price_jump when unit > expectedMaxUnit (125 > 120)")
	eng.CancelPending("test_done")

	-- 10b. AH-046: MM Buy sparkline hiding, partial-span trend, day-slotting, span floor, tooltips & Light contrast
	local origThemeMode = ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
	local dayBase = math.floor(((time and time()) or 1700000000) / 86400)
	local spark = tab.sparkline

	-- < 2 points hides sparkline frame cleanly and prints "No 7d data"
	stP3.trend7d = { curDay = dayBase, trendPct = nil, points = { { d = dayBase, price = 1000, qty = 5 } } }
	tab.Render()
	check(spark:IsShown() == false and stripColorsP3(tab.sparkTrendFs:GetText()) == "No 7d data",
		"AH-046: < 2 points hides sparkline frame (and baseline) and shows 'No 7d data'")

	-- 2..6 points with trendPct == nil never prints "No 7d data", slots by day with barW <= 10, and exposes point tooltip
	stP3.trend7d = {
		curDay = dayBase,
		trendPct = nil,
		hasFullWeek = false,
		points = {
			{ d = dayBase - 5, price = 1000, qty = 10 },
			{ d = dayBase - 2, price = 1100, qty = 14 },
			{ d = dayBase,     price = 1200, qty = 18 },
		},
	}
	tab.Render()
	local partialTxt = stripColorsP3(tab.sparkTrendFs:GetText())
	check(spark:IsShown() == true and spark._pointCount == 3
		and partialTxt:find("No 7d data", 1, true) == nil
		and partialTxt:find("+20.0%", 1, true) ~= nil
		and partialTxt:find("3/7d", 1, true) ~= nil,
		"AH-046: Partial 3-day span shows '+20.0% (3/7d)' instead of 'No 7d data' (got: " .. partialTxt .. ")")
	local b1W = spark.bars[1]:GetWidth()
	local _, _, _, b1X = spark.bars[1]:GetPoint(1)
	local _, _, _, b2X = spark.bars[2]:GetPoint(1)
	local _, _, _, b3X = spark.bars[3]:GetPoint(1)
	check(b1W <= 10 and b1X < b2X and b2X < b3X and (b2X - b1X) > (b3X - b2X),
		string.format("AH-046: 7d bars day-slotted with barW<=10 (w=%s, x1=%s, x2=%s, x3=%s)", tostring(b1W), tostring(b1X), tostring(b2X), tostring(b3X)))

	-- Point tooltip renders header, range, and dated points
	if _G.GameTooltip and spark:GetScript("OnEnter") then
		_G.GameTooltip:ClearLines()
		spark:GetScript("OnEnter")(spark)
		local joinedTip = stripColorsP3(table.concat(_G.GameTooltip._lines or {}, "\n"))
		check(joinedTip:find("Price Trend (3/7d)", 1, true) ~= nil
			and joinedTip:find("Range", 1, true) ~= nil
			and joinedTip:find("-5d", 1, true) ~= nil
			and joinedTip:find("Today", 1, true) ~= nil,
			"AH-046: MM Buy sparkline OnEnter renders point tooltip with Range and day labels")
	end

	-- Span floor math.max(span, maxP * 0.02): 1c change on 100g item stays flat (no 8x spike) & barW <= 10
	stP3.trend7d = {
		curDay = dayBase,
		trendPct = nil,
		points = {
			{ d = dayBase - 1, price = 1000000, qty = 5 },
			{ d = dayBase,     price = 1000001, qty = 5 },
		},
	}
	tab.Render()
	local flatH1, flatH2 = spark.bars[1]:GetHeight(), spark.bars[2]:GetHeight()
	check(spark.bars[1]:GetWidth() <= 10 and math.abs(flatH2 - flatH1) <= 1,
		string.format("AH-046: Span floor prevents 1c/100g spike and caps sparse barW<=10 (w=%s, h1=%s, h2=%s)",
			tostring(spark.bars[1]:GetWidth()), tostring(flatH1), tostring(flatH2)))

	-- Light mode sparkline contrast >= 4.5:1 and alpha >= 0.85 across up/down/flat
	if ns.Theme and ns.Theme.SetMode then
		ns.Theme.SetMode("light")
		local bgLightBuy = { 0.91, 0.93, 0.96 }
		local cases = {
			{ name = "up",   p1 = 1000, p2 = 1200 },
			{ name = "down", p1 = 1200, p2 = 1000 },
			{ name = "flat", p1 = 1000, p2 = 1000 },
		}
		for _, c in ipairs(cases) do
			stP3.trend7d = {
				curDay = dayBase,
				trendPct = nil,
				points = {
					{ d = dayBase - 1, price = c.p1, qty = 4 },
					{ d = dayBase,     price = c.p2, qty = 4 },
				},
			}
			tab.Render()
			local c1 = spark.bars[1]._colorTexture
			local c2 = spark.bars[2]._colorTexture
			local cr1 = c1 and contrastOverBg(c1, bgLightBuy) or 0
			local cr2 = c2 and contrastOverBg(c2, bgLightBuy) or 0
			check(c1 and (c1[4] or 0) >= 0.85 and cr1 >= 4.5 and c2 and (c2[4] or 0) >= 0.85 and cr2 >= 4.5,
				string.format("AH-046: Light sparkline (%s) alpha>=0.85 & contrast>=4.5:1 (a1=%.2f cr1=%.2f, a2=%.2f cr2=%.2f)",
					c.name, c1 and (c1[4] or 0) or 0, cr1, c2 and (c2[4] or 0) or 0, cr2))
		end
		ns.Theme.SetMode(origThemeMode)
	end

	-- 10c. AH-046: MM Buy depth bars scale by cumBuyableQty (not squashed by own wall)
	mockCommResults[2447] = {
		{ unitPrice = 90,  quantity = 1000, containsOwnerItem = true,  numOwnerItems = 1000, owners = { "Player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100, quantity = 50,   containsOwnerItem = false, numOwnerItems = 0,    owners = { "SellerA" }, totalNumberOfOwners = 1 },
		{ unitPrice = 110, quantity = 50,   containsOwnerItem = false, numOwnerItems = 0,    owners = { "SellerB" }, totalNumberOfOwners = 1 },
	}
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	tab.Render()
	local lr1, lr2, lr3 = tab.listingRows[1], tab.listingRows[2], tab.listingRows[3]
	check(lr1.depthBar:IsShown() == false and lr1._depthFrac == nil,
		"AH-046: MM Buy hides depthBar on leading own-only wall (cumBuyableQty == 0)")
	check(lr2.depthBar:IsShown() == true and lr2._depthFrac and math.abs(lr2._depthFrac - 0.5) < 1e-6,
		"AH-046: MM Buy row 2 scales to 50% of buyable depth (not squashed by 1000-unit own wall, got " .. tostring(lr2._depthFrac) .. ")")
	check(lr3.depthBar:IsShown() == true and lr3._depthFrac and math.abs(lr3._depthFrac - 1.0) < 1e-6,
		"AH-046: MM Buy row 3 scales to 100% of buyable depth")

	mockCommResults[2447] = savedComm2447
end

---------------------------------------------------------------------------------------------------
-- Round 11: Phase 5 UI/UX & Polish Regressions (AH-056, AH-057, AH-058, AH-059)
---------------------------------------------------------------------------------------------------
do
	-- AH-056: Preserve purchase receipt & failure notice across post-purchase refresh
	tab.SelectTab()
	mockKeyInfo[2447] = { itemName = "Peacebloom", quality = 1, iconFileID = 134217, isCommodity = true }
	mockCommResults[2447] = {
		{ unitPrice = 500, quantity = 20, containsOwnerItem = false, numOwnerItems = 0, owners = { "SellerA" }, totalNumberOfOwners = 1 },
	}
	eng.SelectItem(2447)
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	eng.SetQuantity(5)
	eng.ExecutePrimaryAction()
	eng.HandleEvent("COMMODITY_PRICE_UPDATED", 500, 2500)
	eng.ExecutePrimaryAction()
	eng.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
	local st56 = eng.GetState()
	check(tostring(st56.notice or ""):find("Bought 5x", 1, true) ~= nil,
		"AH-056: COMMODITY_PURCHASE_SUCCEEDED preserves receipt across immediate sendSelectedItemQuery (got '" .. tostring(st56.notice) .. "')")
	eng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2447)
	check(tostring(eng.GetState().notice or ""):find("Bought 5x", 1, true) ~= nil,
		"AH-056: processCommodityResults preserves purchase receipt when preserveNotice=true")

	-- AH-057: Tooltips & hoverTex on iconBtn, sourceRows, listingRows, cartRows, vendorPill, stockHit, sparkCard, primaryBtn
	check(tab.iconBtn and tab.iconBtn.hoverTex ~= nil and type(tab.iconBtn:GetScript("OnEnter")) == "function",
		"AH-057: iconBtn has hoverTex and OnEnter tooltip handler")
	check(tab.sourceRows[1] and tab.sourceRows[1].hoverTex ~= nil and type(tab.sourceRows[1]:GetScript("OnEnter")) == "function",
		"AH-057: sourceRows have pooled hoverTex and OnEnter handler")
	check(tab.listingRows[1] and tab.listingRows[1].hoverTex ~= nil and type(tab.listingRows[1]:GetScript("OnEnter")) == "function",
		"AH-057: listingRows have pooled hoverTex and OnEnter handler")
	check(tab.cartRows[1] and tab.cartRows[1].hoverTex ~= nil and type(tab.cartRows[1]:GetScript("OnEnter")) == "function",
		"AH-057: cartRows have pooled hoverTex and OnEnter handler")
	check(tab.vendorPill and type(tab.vendorPill:GetScript("OnEnter")) == "function",
		"AH-057: vendorPill has OnEnter tooltip handler")
	check(tab.stockHit and type(tab.stockHit:GetScript("OnEnter")) == "function",
		"AH-057: stockHit has OnEnter cross-alt stock breakdown tooltip handler")
	check(tab.sparkCard and type(tab.sparkCard:GetScript("OnEnter")) == "function",
		"AH-057: sparkCard has OnEnter tooltip handler")
	check(tab.primaryBtn and type(tab.primaryBtn:GetScript("OnEnter")) == "function",
		"AH-057: primaryBtn has OnEnter disabled-reason tooltip handler")

	-- AH-058: Responsive non-commodity listings at 320px, history headers + sep lines, sourceBtns x=6
	check(tab.cartHdrSep ~= nil and tab.historyHdrSep ~= nil and tab.historyColSep ~= nil and tab.histCol1 ~= nil and tab.histCol5 ~= nil,
		"AH-058: cartHdrSep, historyHdrSep, historyColSep, and 5-column history headers exist")
	local srcBtn1Pt = tab.sourceBtns and tab.sourceBtns[1] and tab.sourceBtns[1]._points and tab.sourceBtns[1]._points[1]
	check(srcBtn1Pt ~= nil and srcBtn1Pt[4] == 6,
		"AH-058: sourceBtns[1] starts at x=6 (got " .. tostring(srcBtn1Pt and srcBtn1Pt[4]) .. ")")
	local savedAreaW = tab.listingsArea.GetWidth
	tab.listingsArea.GetWidth = function() return 320 end
	local ncKey58 = { itemID = 19019, itemLevel = 60, itemSuffix = 0 }
	mockKeyInfo[19019] = { itemName = "Thunderfury Blade", quality = 4, iconFileID = 135340, isCommodity = false }
	mockItemResults[19019] = {
		{ auctionID = 95801, itemKey = ncKey58, itemLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury Blade]|h|r",
			buyoutAmount = 50000, bidAmount = 40000, quantity = 3, containsOwnerItem = false, owners = { "SellerA", "SellerB", "SellerC" }, totalNumberOfOwners = 3 },
	}
	eng.SelectItem({ itemID = 19019, itemKey = ncKey58, name = "Thunderfury Blade", isCommodity = false })
	eng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", ncKey58)
	tab.Render()
	local c1Pt = tab.listCol1._points and tab.listCol1._points[1]
	local c2Pt = tab.listCol2._points and tab.listCol2._points[1]
	check(c1Pt and c2Pt and ((c1Pt[4] or 0) + (tab.listCol1:GetWidth() or 0)) < (c2Pt[4] or 0),
		"AH-058: Non-commodity columns do not overlap at 320px width")
	check(tostring(tab.listingRows[1].c3:GetText() or ""):find("(3 avail)", 1, true) ~= nil,
		"AH-058: Non-commodity multi-unit bucket displays '(3 avail)' (got '" .. tostring(tab.listingRows[1].c3:GetText()) .. "')")
	tab.listingsArea.GetWidth = savedAreaW

	-- AH-059: openSellBtn disabled when bags == 0 + History 24h fallback + per-point pt.source
	check(tab.openSellBtn:IsEnabled() == false and type(tab.openSellBtn._disabledReason) == "string",
		"AH-059: openSellBtn disabled with tooltip reason when stk.bags == 0")
	local origT7 = ns.MarketScan.GetItemTrend7d
	local origT24 = ns.MarketScan.GetItemTrend24h
	ns.MarketScan.GetItemTrend7d = function() return { source = "merged", points = {} } end
	ns.MarketScan.GetItemTrend24h = function()
		return { source = "merged", curHour = 100, points = { { h = 99, price = 4200, qty = 7, source = "snapshot" } } }
	end
	ns.priceCacheEpoch = (ns.priceCacheEpoch or 0) + 1
	tab.SetSubTab("history")
	check(tab.historyRows[1]:IsShown() == true
		and tostring(tab.historyRows[1].c5:GetText() or ""):find("snapshot", 1, true) ~= nil,
		"AH-059: AHBuyTab history falls back to GetItemTrend24h and preserves per-point pt.source")
	ns.MarketScan.GetItemTrend7d = origT7
	ns.MarketScan.GetItemTrend24h = origT24
	tab.SetSubTab("listings")
end

-- Final teardown
tab.OnAuctionHouseClosed()
check(tab.IsShown() == false and ns.AHChannel.GetOwner() == nil, "Clean final teardown after Wave 4 regressions")

print(string.format(
	"PASS AH_BUY_SUITE: %d assertions | AHBuyEngine locals=%d/200 upvalues=%d/60 protos=%d | UI_AHBuyTab locals=%d/200 upvalues=%d/60 protos=%d",
	assertions,
	bcEngine.maxLocals, bcEngine.maxUpvalues, bcEngine.protos,
	bcUI.maxLocals, bcUI.maxUpvalues, bcUI.protos
))
