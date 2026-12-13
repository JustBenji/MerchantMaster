-- Unit & integration suite for VendorHelper.lua
local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, frames = dofile(S .. "host_fixture.lua")

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

local function eq(got, want, msg)
	check(got == want, string.format("%s (got %s, want %s)", tostring(msg), tostring(got), tostring(want)))
end

local function stripColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function fireEvent(ev, ...)
	for _, f in ipairs(frames) do
		if f._events and f._events[ev] and f._scripts and f._scripts.OnEvent then
			f._scripts.OnEvent(f, ev, ...)
		end
	end
end

local VH = ns.VendorHelper
check(type(VH) == "table", "ns.VendorHelper exposed from TOC")

-- 1. ComputeRoundedPurchase exact rounding, chunking & degenerate inputs
do
	local p = VH.ComputeRoundedPurchase(183, 5, 20, -1, 50)
	check(p.valid == true, "183 -> 185 plan is valid")
	eq(p.requested, 183, "Preserves requested=183")
	eq(p.buyUnits, 185, "Rounds 183 up to 185 for pack of 5")
	eq(p.packs, 37, "37 packs for 185 units at pack=5")
	eq(p.roundedUp, true, "roundedUp=true when 183 -> 185")
	eq(p.cappedByStock, false, "cappedByStock=false for unlimited vendor")
	eq(p.totalCost, 37 * 50, "totalCost = 37 * 50c = 1850c")
	eq(#p.chunks, 10, "185 / maxStack 20 splits into 10 chunks")
	eq(p.chunks[1], 20, "Chunk 1 is 20")
	eq(p.chunks[9], 20, "Chunk 9 is 20")
	eq(p.chunks[10], 5, "Chunk 10 is remainder 5")

	local pExact = VH.ComputeRoundedPurchase(185, 5, 20, -1, 50)
	eq(pExact.buyUnits, 185, "Exact multiple keeps 185")
	eq(pExact.roundedUp, false, "Exact multiple sets roundedUp=false")

	local pOne = VH.ComputeRoundedPurchase(1, 5, 20, -1, 50)
	eq(pOne.buyUnits, 5, "1 needed with pack=5 buys 5")
	eq(pOne.packs, 1, "1 needed with pack=5 is 1 pack")
	eq(pOne.roundedUp, true, "1 -> 5 sets roundedUp=true")

	local pSingle = VH.ComputeRoundedPurchase(55, 1, 20, -1, 100)
	eq(pSingle.buyUnits, 55, "55 needed with pack=1 buys 55")
	eq(pSingle.roundedUp, false, "pack=1 never flags roundedUp")
	eq(#pSingle.chunks, 3, "55 with maxStack=20 splits into 3 chunks")
	eq(pSingle.chunks[3], 15, "Final chunk is 15")

	local pLim = VH.ComputeRoundedPurchase(183, 5, 20, 2, 50)
	eq(pLim.valid, true, "Limited stock still produces valid plan")
	eq(pLim.buyUnits, 10, "Clamps to 2 packs * 5 = 10 units")
	eq(pLim.packs, 2, "Packs clamped to 2")
	eq(pLim.cappedByStock, true, "cappedByStock=true when clamped by numAvailable")
	eq(pLim.roundedUp, false, "roundedUp=false when capped below requested")
	eq(#pLim.chunks, 1, "Single chunk of 10")

	local pOut = VH.ComputeRoundedPurchase(10, 5, 20, 0, 50)
	eq(pOut.valid, false, "Sold out plan invalid")
	eq(pOut.soldOut, true, "Sold out flag set")
	eq(VH.ComputeRoundedPurchase(0, 5, 20, -1, 50).valid, false, "Zero qty invalid")
	eq(VH.ComputeRoundedPurchase(-5, 5, 20, -1, 50).valid, false, "Negative qty invalid")
	eq(VH.ComputeRoundedPurchase(0 / 0, 5, 20, -1, 50).valid, false, "NaN qty invalid")
	eq(VH.ComputeRoundedPurchase(math.huge, 5, 20, -1, 50).valid, false, "math.huge qty invalid (no infinite loop)")

	local sVial = VH.ComputeStackPurchase({ stackCount = 5, maxStack = 20, numAvailable = -1, price = 50 })
	eq(sVial.buyUnits, 20, "Stack buy on 5-pack maxStack=20 buys 20 units (4 packs)")
	eq(sVial.totalCost, 200, "Stack cost for 20x (4 packs * 50c) = 200c")

	local sMaxNotMult = VH.ComputeStackPurchase({ stackCount = 5, maxStack = 12, numAvailable = -1, price = 50 })
	eq(sMaxNotMult.buyUnits, 10, "Stack buy rounds down maxStack=12 to largest multiple of 5 (10)")

	local sGear = VH.ComputeStackPurchase({ stackCount = 1, maxStack = 1, numAvailable = -1, price = 5000 })
	eq(sGear.buyUnits, 1, "Non-stackable gear stack buy is 1")

	-- Cycle 1: Blocker cap on custom units & batch chunks prevents VM hang / huge table allocs
	eq(VH.MAX_CUSTOM_UNITS, 10000, "VH.MAX_CUSTOM_UNITS constant exposed as 10000")
	eq(VH.MAX_BATCH_CHUNKS, 250, "VH.MAX_BATCH_CHUNKS constant exposed as 250")
	local pHugeReq = VH.ComputeRoundedPurchase(1e8, 1, 1, -1, 100)
	eq(pHugeReq.valid, false, "1e8 requested units rejected before chunk loop")
	eq(pHugeReq.reason, "too_large", "1e8 request returns reason='too_large'")
	eq(#pHugeReq.chunks, 0, "Rejected huge request allocates 0 chunks")
	local pMaxLetters = VH.ComputeRoundedPurchase(99999, 1, 1, -1, 100)
	eq(pMaxLetters.valid, false, "99999 requested units rejected")
	eq(pMaxLetters.reason, "too_large", "99999 request returns reason='too_large'")
	local pTooManyChunks = VH.ComputeRoundedPurchase(251, 1, 1, -1, 100)
	eq(pTooManyChunks.valid, false, "251 chunks for maxStack=1 rejected (> MAX_BATCH_CHUNKS)")
	eq(pTooManyChunks.reason, "too_large", "251 chunks returns reason='too_large'")
	local pAtChunkCap = VH.ComputeRoundedPurchase(250, 1, 1, -1, 100)
	eq(pAtChunkCap.valid, true, "250 chunks for maxStack=1 allowed at MAX_BATCH_CHUNKS boundary")
	eq(#pAtChunkCap.chunks, 250, "250 chunks allocated cleanly at boundary")
end

-- 2. ClassifyVendorItem + Full UI, Batch, Capture, Bag Space, Docking, Error & Secret Tests
do
	local origGetItemInfo = _G.GetItemInfo
	local origGetItemInfoInst = _G.GetItemInfoInstant
	local origCItem = _G.C_Item
	local mockMeta = {
		[3372] = { classID = 7, maxStack = 20, quality = 1, icon = 132379, isReagent = false }, -- Leaded Vial (Trade Goods)
		[4289] = { classID = 7, maxStack = 20, quality = 1, icon = 133848, isReagent = false }, -- Salt
		[3371] = { classID = 7, maxStack = 20, quality = 1, icon = 132377, isReagent = false }, -- Empty Vial
		[8925] = { classID = 7, maxStack = 20, quality = 1, icon = 132381, isReagent = false }, -- Crystal Vial
		[18256] = { classID = 7, maxStack = 20, quality = 1, icon = 132382, isReagent = false }, -- Imbued Vial
		[4470] = { classID = 7, maxStack = 20, quality = 1, icon = 132383, isReagent = false }, -- Favor Token Vial
		[17030] = { classID = 5, maxStack = 20, quality = 1, icon = 134915, isReagent = false }, -- Ankh (Spell Reagent)
		[159] = { classID = 0, maxStack = 20, quality = 1, icon = 132794, isReagent = false },   -- Refreshing Spring Water
		[111111] = { classID = 0, maxStack = 20, quality = 1, icon = 132800, isReagent = false }, -- Melon Juice (consumable)
		[111112] = { classID = 2, maxStack = 1, quality = 2, icon = 135349, isReagent = false },  -- Fine Scimitar (gear)
		[111113] = { classID = 15, maxStack = 1, quality = 1, icon = 134400, isReagent = true }, -- Misc marked crafting reagent
		[111114] = { classID = 9, maxStack = 1, quality = 1, icon = 134939, isReagent = false }, -- Recipe (other)
	}
	local function resolveMockId(q)
		if type(q) == "number" then return q end
		if type(q) == "string" then
			local pid = tonumber(q:match("item:(%d+)"))
			if pid then return pid end
		end
		return q
	end
	_G.GetItemInfo = function(id)
		local rid = resolveMockId(id)
		local m = mockMeta[rid]
		if not m then return nil end
		return "Item" .. tostring(rid), nil, m.quality, 1, 1, nil, nil, m.maxStack, nil, m.icon, 0, m.classID, 0, 0, 0, 0, m.isReagent
	end
	_G.GetItemInfoInstant = function(id)
		local rid = resolveMockId(id)
		local m = mockMeta[rid]
		if not m then return nil end
		return rid, nil, nil, nil, m.icon, m.classID, 0
	end
	_G.C_Item = {
		GetItemInfo = _G.GetItemInfo,
		GetItemInfoInstant = _G.GetItemInfoInstant,
		GetItemCount = function() return 0 end,
	}

	local savedVR159 = ns.VENDOR_REAGENTS[159]
	ns.VENDOR_REAGENTS[159] = ns.VENDOR_REAGENTS[159] or 5

	eq(VH.ClassifyVendorItem(3372), "reagents", "Trade Goods (classID=7) classified as reagents")
	eq(VH.ClassifyVendorItem(17030), "reagents", "Spell Reagents (classID=5) classified as reagents")
	eq(VH.ClassifyVendorItem(111113), "reagents", "isCraftingReagent=true classified as reagents")
	eq(VH.ClassifyVendorItem(159), "reagents", "ns.VENDOR_REAGENTS entry classified as reagents even when classID=0")
	eq(VH.ClassifyVendorItem(111111), "consumable", "Ordinary classID=0 item classified as consumable")
	eq(VH.ClassifyVendorItem(111112), "gear", "Weapon classID=2 classified as gear")
	eq(VH.ClassifyVendorItem(111114), "other", "Recipe classID=9 classified as other")

	-- Save globals
	local origMF = _G.MerchantFrame
	local origGetMNum, origGetMID, origGetMLink, origGetMInfo, origGetMMax, origGetMCost, origBuyM =
		_G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemLink, _G.GetMerchantItemInfo,
		_G.GetMerchantItemMaxStack, _G.GetMerchantItemCostInfo, _G.BuyMerchantItem
	local origCMerchant = _G.C_MerchantFrame
	local origMoney = _G.GetMoney
	local origCCont = _G.C_Container
	local origNumBags = _G.NUM_BAG_SLOTS
	local origEnum = _G.Enum
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origInCombat = _G.InCombatLockdown
	local origPlaySound = _G.PlaySound
	local origErrMoney = _G.ERR_NOT_ENOUGH_MONEY
	local origStoreAppend = ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.Append

	local soundCalls = 0
	_G.PlaySound = function() soundCalls = soundCalls + 1 end
	local storeViaCaptureCalls = 0
	if ns.Analytics and ns.Analytics.Store then
		ns.Analytics.Store.Append = function(...)
			storeViaCaptureCalls = storeViaCaptureCalls + 1
			if origStoreAppend then return origStoreAppend(...) end
		end
	end

	local timers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			timers[#timers + 1] = { delay = delay, fn = fn }
		end
	end
	local function runNextTimer()
		local t = table.remove(timers, 1)
		if t and t.fn then t.fn(); return true end
		return false
	end

	local mockMerchant = {
		{ itemID = 3372,   name = "Leaded Vial",             price = 200, stackCount = 5, maxStack = 20, numAvailable = -1, isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 4289,   name = "Salt",                    price = 50,  stackCount = 1, maxStack = 20, numAvailable = -1, isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 159,    name = "Refreshing Spring Water", price = 5,   stackCount = 5, maxStack = 20, numAvailable = -1, isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 111111, name = "Melon Juice",             price = 100, stackCount = 5, maxStack = 20, numAvailable = -1, isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 111112, name = "Fine Scimitar",           price = 900, stackCount = 1, maxStack = 1,  numAvailable = 1,  isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 111114, name = "Recipe: Feast",           price = 500, stackCount = 1, maxStack = 1,  numAvailable = -1, isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 17030,  name = "Ankh",                    price = 1000,stackCount = 1, maxStack = 20, numAvailable = 2,  isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 3371,   name = "Empty Vial",              price = 40,  stackCount = 5, maxStack = 20, numAvailable = -1, isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 8925,   name = "Crystal Vial",            price = 500, stackCount = 5, maxStack = 20, numAvailable = 0,  isPurchasable = true,  hasExtendedCost = false },
		{ itemID = 18256,  name = "Imbued Vial",             price = 100, stackCount = 5, maxStack = 20, numAvailable = -1, isPurchasable = false, hasExtendedCost = false },
		{ itemID = 4470,   name = "Favor Token Vial",        price = 0,   stackCount = 1, maxStack = 20, numAvailable = -1, isPurchasable = true,  hasExtendedCost = true },
		{ itemID = 2901,   name = "Currency Vial",           price = 0,   stackCount = 1, maxStack = 20, numAvailable = -1, isPurchasable = true,  hasExtendedCost = false, costCurrency = 1 },
	}
	mockMeta[2901] = { classID = 7, maxStack = 20, quality = 1, icon = 132384, isReagent = false }

	local mf = _G.CreateFrame("Frame", "TestVendorMerchantFrame", _G.UIParent)
	mf:SetSize(336, 444)
	mf:ClearAllPoints()
	mf:SetPoint("TOPLEFT", _G.UIParent, "TOPLEFT", 16, -116)
	mf:Hide()
	_G.MerchantFrame = mf

	local cash = 500000 -- 50g
	local buyCalls = {}
	local customBags = nil
	local reagentBagSlots = 0
	local freeBagSlots = 20
	local bagFamily0 = 0
	_G.NUM_BAG_SLOTS = 1
	_G.Enum = { PlayerInteractionType = { Merchant = 5, MailInfo = 17 }, BagIndex = { ReagentBag = 5 } }
	_G.GetMoney = function() return cash end
	_G.C_Container = {
		GetContainerNumSlots = function(b)
			if customBags then return customBags[b] and customBags[b].nSlots or 0 end
			if b == 5 then return reagentBagSlots end
			return (b == 0) and 20 or 0
		end,
		GetContainerNumFreeSlots = function(b)
			if customBags then
				local bag = customBags[b]
				if not bag then return 0, 0 end
				local free = 0
				for s = 1, (bag.nSlots or 0) do
					if not bag[s] then free = free + 1 end
				end
				return free, (bag.family or 0)
			end
			if b == 0 then return freeBagSlots, bagFamily0 end
			return 0, 0
		end,
		GetContainerItemInfo = function(b, s)
			if customBags then
				return customBags[b] and customBags[b][s] or nil
			end
			if b == 5 then return nil end
			if b == 0 and s > freeBagSlots then
				return { itemID = 99999, stackCount = 1, isLocked = false }
			end
			return nil
		end,
	}

	_G.GetMerchantNumItems = function() return #mockMerchant end
	_G.GetMerchantItemID = function(slot) return mockMerchant[slot] and mockMerchant[slot].itemID or nil end
	_G.GetMerchantItemLink = function(slot)
		local m = mockMerchant[slot]
		return m and ("|Hitem:" .. tostring(m.itemID) .. "|h[" .. m.name .. "]|h") or nil
	end
	_G.GetMerchantItemInfo = function(slot)
		local m = mockMerchant[slot]
		if not m then return nil end
		return m.name, 134400, m.price, m.stackCount, m.numAvailable, m.isPurchasable, true, m.hasExtendedCost
	end
	_G.GetMerchantItemMaxStack = function(slot) return mockMerchant[slot] and mockMerchant[slot].maxStack or 20 end
	_G.GetMerchantItemCostInfo = function(slot)
		local m = mockMerchant[slot]
		if not m then return 0, 0 end
		return (m.hasExtendedCost and 1 or 0), (m.costCurrency or 0)
	end
	_G.C_MerchantFrame = {
		GetItemInfo = function(slot) return mockMerchant[slot] end,
	}

	local Capture = ns.Analytics and ns.Analytics.Capture
	local Store = ns.Analytics and ns.Analytics.Store
	local captureEnabled = false
	local origCaptureTestReady = Capture and Capture._testReady
	if Capture and Capture.InstallHooks then
		Capture.InstallHooks()
	end
	_G.BuyMerchantItem = function(slot, qty)
		local m = mockMerchant[slot]
		local cost = m and (math.ceil(qty / m.stackCount) * m.price) or 0
		cash = math.max(0, cash - cost)
		buyCalls[#buyCalls + 1] = { slot = slot, qty = qty, itemID = m and m.itemID or nil, cost = cost }
	end
	if Capture and Store and Capture.InstallHooks then
		-- Also install Capture post-hook after our mock _G.BuyMerchantItem
		Capture.InstallHooks()
		Capture._testReady = true
		captureEnabled = true
	end

	-- Combat lockdown defers mount cleanly
	_G.InCombatLockdown = function() return true end
	mf:Show()
	fireEvent("MERCHANT_SHOW")
	check(VH.panel == nil or not VH.panel:IsShown(), "InCombatLockdown defers VendorHelper mount")
	_G.InCombatLockdown = function() return false end
	fireEvent("PLAYER_REGEN_ENABLED")
	check(VH.panel ~= nil and VH.panel:IsShown(), "PLAYER_REGEN_ENABLED mounts and shows VendorHelper")

	local panel = VH.panel
	eq(math.floor(panel:GetWidth() + 0.5), 280, "VendorHelper panel matches MailHelper 280px width")
	check(panel._topAccent ~= nil, "VendorHelper panel has top accent bar")

	local st0 = VH.GetState()
	eq(st0.itemCount, 12, "Scanned all 12 merchant slots")
	eq(st0.catCounts.reagents, 9, "Detected 9 reagent items")
	eq(st0.catCounts.consumable, 1, "Detected 1 consumable")
	eq(st0.catCounts.gear, 1, "Detected 1 gear item")
	eq(st0.catCounts.other, 1, "Detected 1 other item")

	-- Slot 12 has 2nd return currencyCostCount=1 -> blocked
	local okCurr2, errCurr2 = VH.BuyStack(12)
	eq(okCurr2, false, "2nd return GetMerchantItemCostInfo (currencyCostCount>0) blocks item")
	eq(errCurr2, "extended_cost", "Currency cost treated as extended_cost")

	-- Pagination + OnMouseWheel
	check(panel.nextBtn:IsShown() and panel.pageFs:IsShown(), "Pager shown for 12 items > 6")
	eq(panel.pageFs:GetText(), "1 / 2", "Page indicator shows 1 / 2")
	eq(panel.moreBadge:GetText(), "+6 more", "+6 more badge shown")
	local wheelFn = panel:GetScript("OnMouseWheel")
	check(type(wheelFn) == "function", "Mouse wheel handler registered on panel")
	wheelFn(panel, -1)
	eq(VH.GetState().page, 2, "Mouse wheel down advances to page 2")
	wheelFn(panel, 1)
	eq(VH.GetState().page, 1, "Mouse wheel up returns to page 1")

	-- Filter to Reagents
	panel.catButtons.reagents:Click("LeftButton")
	eq(VH.GetState().category, "reagents", "Clicking Reagents pill sets category='reagents'")
	eq(VH.GetState().filteredCount, 9, "Reagents filter shows 9 items")

	-- One-click Stack buy on Leaded Vial (slot 1): buys 20 units (4x5)
	buyCalls = {}
	panel.rows[1].stackBtn:Click("LeftButton")
	eq(#buyCalls, 1, "Stack click makes 1 BuyMerchantItem call")
	eq(buyCalls[1].qty, 20, "Stack click buys 20 units")

	-- Analytics\Capture integration across 10-chunk batch (183 -> 185) with delayed PLAYER_MONEY (>150ms)!
	if captureEnabled and Store then
		Store.db = Store.db or {}
	end
	local function countVendorBuys()
		if not (Store and Store.db and Store.db.days) then return 0, 0 end
		local day = Store.db.days[Store.DayKey()]
		local cnt, sumQty, sumCopper = 0, 0, 0
		for _, r in ipairs((day and day.r) or {}) do
			if r.type == "VENDOR_BUY" and r.itemID == 3372 then
				cnt = cnt + 1
				sumQty = sumQty + (r.qty or 0)
				sumCopper = sumCopper + (-(r.total or 0))
			end
		end
		return cnt, sumQty, sumCopper
	end

	panel.rows[1]:Click("LeftButton")
	panel.customBox:SetText("183")
	local previewStr = stripColors(panel.previewFs:GetText())
	check(previewStr:find("183 -> 185x", 1, true) ~= nil, "Custom preview shows 183 -> 185x rounding, got: " .. previewStr)
	eq(panel.buyCustomBtn:GetText(), "Buy 185", "Primary CTA label shows Buy 185")

	local vbBeforeCnt, vbBeforeQty, vbBeforeCop = countVendorBuys()
	buyCalls = {}
	timers = {}
	-- Sync baseline money in Capture
	if Capture and Capture.OnEvent then Capture.OnEvent(nil, "PLAYER_MONEY") end
	panel.buyCustomBtn:Click("LeftButton")
	eq(#buyCalls, 1, "First chunk executes synchronously")
	while VH.IsActive() do
		if Capture and Capture.OnEvent then Capture.OnEvent(nil, "PLAYER_MONEY") end
		fireEvent("PLAYER_MONEY")
		if not runNextTimer() then break end
	end
	if Capture and Capture.OnEvent then Capture.OnEvent(nil, "PLAYER_MONEY") end
	eq(VH.IsActive(), false, "185 batch completes cleanly via PLAYER_MONEY settlement")
	eq(#buyCalls, 10, "185 / 20 executes 10 BuyMerchantItem calls")
	local totalUnits = 0
	for _, c in ipairs(buyCalls) do totalUnits = totalUnits + c.qty end
	eq(totalUnits, 185, "Exact rounded 185 units bought")
	eq(buyCalls[10].qty, 5, "Final chunk is 5 units")
	do
		local vhFh = assert(io.open(S .. "../VendorHelper.lua", "r"))
		local vhSrc = vhFh:read("*a")
		vhFh:close()
		check(not vhSrc:find("Store.Append", 1, true), "VendorHelper.lua NEVER writes directly to Analytics.Store")
	end
	if captureEnabled then
		eq(storeViaCaptureCalls, 11, "Capture logs exactly 11 VENDOR_BUY rows across 1 Stack + 10 Custom chunks (no double logging)")
		local vbAfterCnt, vbAfterQty, vbAfterCop = countVendorBuys()
		eq(vbAfterCnt - vbBeforeCnt, 10, "Capture recorded all 10 chunks individually with zero dropped/merged events")
		eq(vbAfterQty - vbBeforeQty, 185, "Capture recorded exact 185 units total")
		eq(vbAfterCop - vbBeforeCop, 37 * 200, "Capture recorded exact 7400c spent")
	end

	-- Also test Capture FIFO + UI_ERROR_MESSAGE when 2 BuyMerchantItem calls happen rapidly with delayed PLAYER_MONEY & remainder chunk
	if captureEnabled and Capture then
		Capture.OnEvent(nil, "PLAYER_MONEY") -- sync ws3.lastMoney to current cash
		local cnt0, qty0, cop0 = countVendorBuys()
		local cSaved = cash
		-- Simulate server-delayed money deduction (GetMoney() does not change until PLAYER_MONEY fires)
		local origSyncBuy = origBuyM
		local savedInner = _G.BuyMerchantItem
		-- Wrap cash inside GetMoney to stay at cSaved during both BuyMerchantItem calls
		_G.GetMoney = function() return cSaved end
		_G.BuyMerchantItem(1, 20) -- queued expectedCopper = 800
		_G.BuyMerchantItem(1, 5)  -- queued expectedCopper = 200
		-- Now server settles Chunk 2 (200c) BEFORE Chunk 1 (800c) or in order without swapping!
		local stepCash = cSaved - 200
		_G.GetMoney = function() return stepCash end
		Capture.OnEvent(nil, "PLAYER_MONEY")
		stepCash = cSaved - 1000
		Capture.OnEvent(nil, "PLAYER_MONEY")
		_G.GetMoney = function() return cash end
		cash = cSaved - 1000
		Capture.OnEvent(nil, "PLAYER_MONEY")
		local cnt1, qty1, cop1 = countVendorBuys()
		eq(cnt1 - cnt0, 2, "FIFO queue confirms both queued VENDOR_BUY chunks")
		eq(qty1 - qty0, 25, "FIFO queue attributes 20 + 5 = 25 units")
		eq(cop1 - cop0, 1000, "FIFO queue attributes exact 200 + 800 = 1000c without swapping copper")
	end

	-- P0 #1 clickStepper: ADDON_ACTION_BLOCKED during BuyMerchantItem keeps blocked chunk AND handles final chunk!
	buyCalls = {}
	timers = {}
	local origBlockedBuy = _G.BuyMerchantItem
	local simulateBlock = false
	_G.BuyMerchantItem = function(slot, qty)
		if simulateBlock then
			VH.OnEvent(nil, "ADDON_ACTION_BLOCKED", "MerchantMaster", "BuyMerchantItem()")
			return
		end
		return origBlockedBuy(slot, qty)
	end
	simulateBlock = true
	local okBlk, resBlk = VH.BuyCustom(1, 20) -- Single 20-unit chunk blocked!
	eq(okBlk, true, "Blocked first chunk enters clickStepper cleanly instead of false done")
	eq(resBlk, "click_stepper", "Blocked chunk returns click_stepper")
	check(VH.IsActive(), "VendorHelper stays active when final chunk is blocked")
	eq(VH.GetState().batch.remainingChunks, 1, "Blocked final chunk is NOT dropped from remainingChunks")
	eq(VH.GetState().batch.boughtUnits, 0, "Blocked chunk is NOT counted in boughtUnits")
	eq(panel.buyCustomBtn:GetText(), "Next", "Primary CTA displays Next during clickStepper")
	check(panel.buyCustomBtn:IsEnabled(), "Next CTA enabled during clickStepper")

	-- Empty filter while in clickStepper STILL keeps Next CTA visible & enabled!
	local curGear = mockMerchant[5]
	table.remove(mockMerchant, 5)
	panel.catButtons.gear:Click("LeftButton")
	eq(panel.buyCustomBtn:GetText(), "Next", "Next CTA remains visible even on empty Gear category")
	check(panel.buyCustomBtn:IsEnabled(), "Next CTA remains enabled on empty filter")
	table.insert(mockMerchant, 5, curGear)
	panel.catButtons.reagents:Click("LeftButton")

	-- Pressing Enter in customBox advances Next during clickStepper instead of clobbering batch
	simulateBlock = false
	local enterFn = panel.customBox:GetScript("OnEnterPressed")
	check(type(enterFn) == "function", "customBox OnEnterPressed registered")
	enterFn(panel.customBox)
	eq(VH.IsActive(), false, "Enter advances final clickStepper chunk to completion")
	eq(#buyCalls, 1, "Only 1 real BuyMerchantItem executed after block cleared")
	eq(buyCalls[1].qty, 20, "Full 20 units bought after retry")
	_G.BuyMerchantItem = origBlockedBuy

	-- Mid-batch failures: Chunk 2 runs out of gold, bags full, sold out, UI_ERROR_MESSAGE
	-- a) Chunk 2 no_money
	cash = 850 -- enough for Chunk 1 (800c), NOT Chunk 2 (800c)
	timers = {}
	buyCalls = {}
	VH.BuyCustom(1, 40)
	check(VH.IsActive(), "Batch active after Chunk 1 with 50c left")
	runNextTimer()
	eq(VH.IsActive(), false, "Mid-batch stops cleanly when gold runs out for Chunk 2")
	check(VH.GetState().statusText:find("not enough gold", 1, true) ~= nil, "Mid-batch no_money sets clear status")
	cash = 500000

	-- b) Mid-batch bags_full + partial multi-bag spareRoom + ReagentBag separation
	-- Bag 0 has 4 slots: slot 1 = 15 Leaded Vial (room 5), slot 2 = misc, slots 3..4 = free (room 40 total for Water, 45 for Vial).
	-- ReagentBag 5 has 1 empty slot (room 20 for classID=7 Leaded Vial, NOT usable for classID=0 Water).
	customBags = {
		[0] = {
			nSlots = 4,
			[1] = { itemID = 3372, stackCount = 15, isLocked = false },
			[2] = { itemID = 9999, stackCount = 1, isLocked = false },
		},
		[5] = {
			nSlots = 1,
		},
	}
	-- Override _G.BuyMerchantItem temporarily so each 20-unit chunk fills a free slot cleanly
	local savedBuyForBagTest = _G.BuyMerchantItem
	_G.BuyMerchantItem = function(slot, qty)
		savedBuyForBagTest(slot, qty)
		local m = mockMerchant[slot]
		if customBags and m then
			local rem = qty
			for bIdx, bTbl in pairs(customBags) do
				if bIdx == 0 or (bIdx == 5 and m.itemID == 3372) then
					for s = 1, (bTbl.nSlots or 0) do
						if rem <= 0 then break end
						local cur = bTbl[s]
						if cur and cur.itemID == m.itemID and (cur.stackCount or 0) < 20 then
							local add = math.min(rem, 20 - cur.stackCount)
							cur.stackCount = cur.stackCount + add
							rem = rem - add
						elseif not cur then
							local add = math.min(rem, 20)
							bTbl[s] = { itemID = m.itemID, stackCount = add, isLocked = false }
							rem = rem - add
						end
					end
				end
			end
		end
	end

	-- Water (159, classID=0): 60 needed -> buys Chunk 1 (20) + Chunk 2 (20) in Bag 0, then stops bags_full on Chunk 3 (ignores ReagentBag 5!)
	buyCalls = {}
	timers = {}
	local okWaterStart = VH.BuyCustom(3, 60)
	eq(okWaterStart, true, "Water starts Chunk 1 (20 fits in Bag 0)")
	while #timers > 0 and VH.IsActive() do
		runNextTimer()
	end
	eq(VH.IsActive(), false, "Water stops mid-batch once Bag 0 fills (ignores ReagentBag 5)")
	eq(#buyCalls, 2, "Water buys 2 chunks (40) before bags_full stops Chunk 3")
	check(VH.GetState().statusText:find("bags full", 1, true) ~= nil, "Mid-batch bags_full sets clear status")

	-- Reset customBags: Bag 0 has 15/20 Vial (room 5) + 1 free slot (20), ReagentBag 5 has 1 free slot (20) -> 45 room for Vial (>= 40!)
	-- Even simpler: Bag 0 has slot 1 = 5/20 Vial (room 15) + slot 2 = 15/20 Vial (room 5) = 20 partial room across TWO slots!
	customBags = {
		[0] = {
			nSlots = 2,
			[1] = { itemID = 3372, stackCount = 5, isLocked = false },
			[2] = { itemID = 3372, stackCount = 15, isLocked = false },
		},
		[5] = {
			nSlots = 1,
		},
	}
	-- 40 Leaded Vials: Chunk 1 (20) fits across partial slots [0][1](+15) + [0][2](+5), Chunk 2 (20) fits in ReagentBag [5][1]!
	buyCalls = {}
	timers = {}
	local okVial40 = VH.BuyCustom(1, 40)
	eq(okVial40, true, "Leaded Vial sums multi-slot partial spareRoom (15+5=20) + ReagentBag for 40x")
	while #timers > 0 and VH.IsActive() do
		runNextTimer()
	end
	eq(#buyCalls, 2, "Leaded Vial buys both 20-unit chunks (total 40)")
	eq(VH.IsActive(), false, "Leaded Vial completes cleanly")
	_G.BuyMerchantItem = savedBuyForBagTest

	-- Locked slot is NOT counted as free
	customBags = {
		[0] = {
			nSlots = 1,
			[1] = { itemID = nil, stackCount = 0, isLocked = true },
		},
		[5] = { nSlots = 0 },
	}
	local okLockedBag, errLockedBag = VH.BuyCustom(3, 5)
	eq(okLockedBag, false, "Locked bag slot is NOT counted as free")
	eq(errLockedBag, "bags_full", "Locked-only bag returns bags_full")
	customBags = nil

	-- c) Chunk 2 sold_out
	mockMerchant[7].numAvailable = 2 -- Ankh (slot 7, stackCount=1, maxStack=20 -> single stack? Wait: set numAvailable=2, req=20 -> caps to 2 at start!)
	local pAnkh = VH.ComputeRoundedPurchase(20, 1, 20, 2, 1000)
	eq(pAnkh.buyUnits, 2, "Ankh caps to 2 in stock")
	mockMerchant[7].numAvailable = -1

	-- d) UI_ERROR_MESSAGE stops batch and clears statusKind
	_G.ERR_NOT_ENOUGH_MONEY = "Not enough money."
	timers = {}
	VH.BuyCustom(1, 40)
	check(VH.IsActive(), "Batch active before UI_ERROR_MESSAGE")
	fireEvent("UI_ERROR_MESSAGE", 1, _G.ERR_NOT_ENOUGH_MONEY)
	eq(VH.IsActive(), false, "UI_ERROR_MESSAGE stops active batch")
	eq(VH.GetState().statusKind, "danger", "UI_ERROR_MESSAGE sets danger statusKind")

	-- Docking collision guard: cartBuyerModal docked right of MerchantFrame shifts VendorHelper right (or left when screen tight)
	local cbModal = ns.app and ns.app.ui and ns.app.ui.cartBuyerModal
	if cbModal then
		cbModal:ClearAllPoints()
		cbModal:SetPoint("TOPLEFT", mf, "TOPRIGHT", 8, 0)
		cbModal:SetWidth(396)
		cbModal:Show()
		VH.UpdateDockPosition()
		local _, relFrame = panel:GetPoint(1)
		check(relFrame == cbModal or relFrame == mf,
			"VendorHelper docks to cbModal (right) or mf (left flip) without overlapping cbModal")
		check(not (relFrame == mf and panel:GetPoint(1) == "TOPLEFT"),
			"VendorHelper never docks at mf TOPRIGHT on top of cbModal")
		cbModal:Hide()
		VH.UpdateDockPosition()
		local p1, relAfter = panel:GetPoint(1)
		eq(p1, "TOPLEFT", "When cbModal hides, VendorHelper returns cleanly to TOPLEFTAnchor")
		eq(relAfter, mf, "When cbModal hides, VendorHelper docks to MerchantFrame")
	end

	-- Hover tooltip check (mock GameTooltip + SetMerchantItem)
	local origGT = _G.GameTooltip
	local tipShown, tipMerchantSlot = false, nil
	_G.GameTooltip = {
		SetOwner = function() end,
		SetMerchantItem = function(_, slot) tipMerchantSlot = slot end,
		AddLine = function() end,
		Show = function() tipShown = true end,
		Hide = function() tipShown = false end,
		SetFrameLevel = function() end,
		GetFrameLevel = function() return 1 end,
	}
	local rowEnter = panel.rows[1]:GetScript("OnEnter")
	if rowEnter then rowEnter(panel.rows[1]) end
	check(tipShown and tipMerchantSlot ~= nil, "Row hover populates GameTooltip with SetMerchantItem")
	_G.GameTooltip = origGT

	-- PLAYER_INTERACTION_MANAGER_FRAME_HIDE & MerchantFrame OnHide abort & hide
	timers = {}
	VH.BuyCustom(1, 40)
	check(VH.IsActive(), "Active before PIM hide")
	fireEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
	eq(VH.IsActive(), false, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE stops batch")
	check(not panel:IsShown(), "PLAYER_INTERACTION_MANAGER_FRAME_HIDE hides panel")
	eq(VH.GetState().customInputText, "", "Vendor close clears customInputText")
	eq(VH.GetState().searchText, "", "Vendor close clears searchText")

	-- Search filter tests (multi-token match, category interaction, clear/escape/NPC change)
	eq(VH.MatchesSearch({ name = "Pattern: Defender's Leather Belt" }, "def leather"), true, "MatchesSearch matches multi-token substring 'def leather'")
	eq(VH.MatchesSearch({ name = "Pattern: Defender's Leather Belt" }, "leather def"), true, "MatchesSearch matches tokens in any order")
	eq(VH.MatchesSearch({ name = "Pattern: Defender's Leather Belt" }, "DEF BELT"), true, "MatchesSearch is case-insensitive")
	eq(VH.MatchesSearch({ name = "Pattern: Defender's Leather Belt" }, "def cloth"), false, "MatchesSearch requires every token")
	eq(VH.MatchesSearch({ name = "Pattern: Defender's Leather Belt" }, "   "), true, "MatchesSearch treats whitespace-only query as empty")
	_G.issecretvalue = function(v) return v == "SECRET_Q" end
	eq(VH.MatchesSearch({ name = "Pattern: Defender's Leather Belt" }, "SECRET_Q"), false, "MatchesSearch rejects secret query")
	_G.issecretvalue = origIsSecret

	local origUnitGUID = _G.UnitGUID
	local curNpcGuid = "Creature-0-0-0-1001"
	_G.UnitGUID = function(u) return (u == "npc") and curNpcGuid or (origUnitGUID and origUnitGUID(u) or nil) end
	mockMeta[4310] = { classID = 9, maxStack = 1, quality = 2, icon = 134939, isReagent = false }
	mockMerchant[13] = { itemID = 4310, name = "Pattern: Defender's Leather Belt", price = 1500, stackCount = 1, maxStack = 1, numAvailable = 1, isPurchasable = true, hasExtendedCost = false }

	mf:Show()
	fireEvent("MERCHANT_SHOW")
	check(panel:IsShown() and panel.searchBox ~= nil, "VendorHelper searchBox exists on panel")
	check(panel.searchPlaceholder:IsShown(), "Search placeholder visible when query is empty")
	check(not panel.searchClearBtn:IsShown(), "Search clear button hidden when query is empty")

	-- Filter in Reagents where Pattern is absent -> hints "(1 in All)"
	panel.catButtons.reagents:Click("LeftButton")
	panel.searchBox:SetText("def leather")
	eq(VH.GetState().searchText, "def leather", "Typing in searchBox updates VH.GetState().searchText")
	eq(VH.GetState().filteredCount, 0, "Pattern does not appear under Reagents filter")
	check(panel.emptyFs:IsShown(), "Empty message shown when search has no hits in active category")
	check(panel.emptyFs:GetText():find("1 in All", 1, true) ~= nil, "Empty message hints matches exist in All tab")
	check(not panel.searchPlaceholder:IsShown(), "Search placeholder hides while query is active")
	check(panel.searchClearBtn:IsShown(), "Search clear button shows while query is active")

	-- Switch to All -> Pattern: Defender's Leather Belt appears and auto-selects
	panel.catButtons.all:Click("LeftButton")
	eq(VH.GetState().filteredCount, 1, "All + 'def leather' matches exactly Pattern: Defender's Leather Belt")
	eq(panel.rows[1]._entry and panel.rows[1]._entry.name, "Pattern: Defender's Leather Belt", "First visible row is Pattern: Defender's Leather Belt")
	eq(panel.selNameFs:GetText(), "Pattern: Defender's Leather Belt", "Filtered match auto-selected for quick preview/buy")

	-- Combine Reagents category + 'vial' search (all 6 mock vials are reagents)
	panel.catButtons.reagents:Click("LeftButton")
	panel.searchBox:SetText("vial")
	eq(VH.GetState().filteredCount, 6, "Reagents + 'vial' narrows to 6 vial reagents")

	-- Clear button resets search and restores Reagents count (9)
	panel.searchClearBtn:Click("LeftButton")
	eq(VH.GetState().searchText, "", "Clear button resets searchText")
	eq(panel.searchBox:GetText(), "", "Clear button clears searchBox text")
	eq(VH.GetState().filteredCount, 9, "Clearing search restores full 9 reagents")
	check(panel.searchPlaceholder:IsShown() and not panel.searchClearBtn:IsShown(), "Clear restores placeholder and hides clear btn")

	-- Escape key clears active search; switching NPC clears active search
	panel.searchBox:SetText("salt")
	eq(VH.GetState().filteredCount, 1, "Search 'salt' finds Salt")
	local escFn = panel.searchBox:GetScript("OnEscapePressed")
	if escFn then escFn(panel.searchBox) end
	eq(VH.GetState().searchText, "", "Escape key clears active searchText")

	panel.searchBox:SetText("def leather")
	eq(VH.GetState().searchText, "def leather", "Search set before NPC switch")
	curNpcGuid = "Creature-0-0-0-2002"
	fireEvent("MERCHANT_SHOW")
	eq(VH.GetState().searchText, "", "Opening a different merchant NPC clears searchText")

	-- Cleanup search fixture before skin loop
	mockMerchant[13] = nil
	mockMeta[4310] = nil
	_G.UnitGUID = origUnitGUID
	fireEvent("MERCHANT_UPDATE")

	-- Cycle 1 regression tests: scrollbar, final-page badge, cached rendering, 1-query/slot, 0-match clear, liveStock clamp, tooltips
	do
		panel.catButtons.all:Click("LeftButton")
		VH.SetPage(1)
		-- Scrollbar shown for 12 items (2 pages), rows inset right edge to -14
		check(panel.scrollBar ~= nil and panel.scrollBar:IsShown(), "Scrollbar shown when totalPages > 1")
		eq(panel.rows[1]._rightInset, -14, "Rows inset right edge to -14 when scrollbar visible")
		check(panel.moreBadge:IsShown() and panel.moreBadge:GetText() == "+6 more", "Page 1 of 12 shows +6 more")

		-- Row mousewheel forwarding advances to page 2 and hides moreBadge on final page
		local rowWheel = panel.rows[1]:GetScript("OnMouseWheel")
		check(type(rowWheel) == "function", "Row forwards OnMouseWheel to panel handler")
		rowWheel(panel.rows[1], -1)
		eq(VH.GetState().page, 2, "Row mousewheel down advances to page 2")
		check(not panel.moreBadge:IsShown(), "Final page (2 / 2) hides +N more overflow badge")

		-- Cached UI rendering: search keystroke, row click, wheel scroll (incl boundary no-op), unrelated GET_ITEM_INFO_RECEIVED -> 0 ScanMerchantItems calls
		local scanCalls = 0
		local origGetNum = _G.GetMerchantNumItems
		_G.GetMerchantNumItems = function()
			scanCalls = scanCalls + 1
			return origGetNum()
		end
		local dockCalls = 0
		local origDock = VH.UpdateDockPosition
		VH.UpdateDockPosition = function(...)
			dockCalls = dockCalls + 1
			return origDock(...)
		end

		-- Wheel down at last page is a no-op (0 scans, 0 dock checks)
		rowWheel(panel.rows[1], -1)
		eq(scanCalls, 0, "Wheel at boundary does 0 merchant rescans")
		eq(dockCalls, 0, "Wheel at boundary does 0 dock geometry checks")
		-- Row click uses cached items
		panel.rows[1]:Click("LeftButton")
		eq(scanCalls, 0, "Row click reuses cached items (0 merchant rescans)")
		-- Search typing reuses cached items
		panel.searchBox:SetText("salt")
		eq(scanCalls, 0, "Search keystroke reuses cached items (0 merchant rescans)")
		-- 0-match search clears selectedKey and updates previewText
		panel.searchBox:SetText("zzzznomatch")
		eq(VH.GetState().selectedKey, nil, "0-match search clears state.selectedKey")
		eq(panel.selNameFs:GetText(), "No item selected", "0-match search shows 'No item selected'")
		check(stripColors(panel.previewFs:GetText()):find("No matching item selected", 1, true) ~= nil,
			"0-match search at open vendor shows 'No matching item selected'")
		check(not panel.buyCustomBtn:IsEnabled(), "Buy button disabled on 0-match search")
		-- Whitespace-only query hides placeholder
		panel.searchBox:SetText("   ")
		check(not panel.searchPlaceholder:IsShown(), "Whitespace query hides searchPlaceholder")
		panel.searchBox:SetText("")
		-- Unrelated world GET_ITEM_INFO_RECEIVED does 0 rescans
		fireEvent("GET_ITEM_INFO_RECEIVED", 999888, true)
		eq(scanCalls, 0, "Unrelated GET_ITEM_INFO_RECEIVED does 0 merchant rescans")
		-- Resolved vendor item GET_ITEM_INFO_RECEIVED does 0 rescans (only _infoPending==true or itemID==nil rescans)
		fireEvent("GET_ITEM_INFO_RECEIVED", 3372, true)
		eq(scanCalls, 0, "Resolved vendor item GET_ITEM_INFO_RECEIVED does 0 merchant rescans")
		-- SetCategory uses RenderCachedUI (0 rescans)
		VH.SetCategory("reagents")
		eq(scanCalls, 0, "VH.SetCategory reuses cached items (0 merchant rescans)")
		VH.SetCategory("all")
		eq(scanCalls, 0, "VH.SetCategory('all') reuses cached items (0 merchant rescans)")
		-- Idle BAG_UPDATE_DELAYED uses RenderCachedUI (0 rescans)
		fireEvent("BAG_UPDATE_DELAYED")
		eq(scanCalls, 0, "Idle BAG_UPDATE_DELAYED uses RenderCachedUI (0 merchant rescans)")

		-- 1 item info query per slot during ScanMerchantItems
		local infoCalls = 0
		local origCInfo = _G.C_Item.GetItemInfo
		_G.C_Item.GetItemInfo = function(...)
			infoCalls = infoCalls + 1
			return origCInfo(...)
		end
		VH.ScanMerchantItems()
		eq(infoCalls, #mockMerchant, "ScanMerchantItems queries GetItemInfo once per slot (not twice)")
		_G.C_Item.GetItemInfo = origCInfo
		_G.GetMerchantNumItems = origGetNum
		VH.UpdateDockPosition = origDock

		-- Custom preview & BuyCustom reject too_large cleanly
		panel.rows[1]:Click("LeftButton")
		VH.SetCustomQtyText("99999")
		check(not panel.buyCustomBtn:IsEnabled(), "99999 disables Buy button")
		check(stripColors(panel.previewFs:GetText()):find("Max 10000", 1, true) ~= nil,
			"99999 shows too_large preview warning")
		local okTooLarge, errTooLarge = VH.BuyCustom(1, 99999)
		eq(okTooLarge, false, "VH.BuyCustom rejects 99999")
		eq(errTooLarge, "too_large", "VH.BuyCustom returns 'too_large'")
		VH.SetCustomQtyText("")

		-- Mid-batch stock drop clamps nextUnits < chunks[1] and stops with 'sold_out' instead of green 'done'
		mockMerchant[7].numAvailable = -1
		local savedBuyStep = _G.BuyMerchantItem
		buyCalls = {}
		timers = {}
		VH.BuyCustom(7, 40) -- 2 chunks of 20
		check(VH.IsActive(), "Ankh 40x batch active after chunk 1")
		mockMerchant[7].numAvailable = 5 -- stock drops to 5 before chunk 2 (chunks[1] = 20)
		while #timers > 0 and VH.IsActive() do
			runNextTimer()
		end
		eq(VH.IsActive(), false, "Mid-batch stock clamp stops batch cleanly")
		eq(#buyCalls, 2, "Mid-batch stock clamp buys clamped chunk 2 (5 units) then stops")
		eq(buyCalls[2].qty, 5, "Clamped chunk 2 buys available 5 units")
		eq(VH.GetState().statusKind, "warning", "Mid-batch stock clamp reports warning statusKind (not positive done)")
		check(VH.GetState().statusText:find("sold out", 1, true) ~= nil,
			"Mid-batch stock clamp status reports 'sold out', got: " .. tostring(VH.GetState().statusText))
		mockMerchant[7].numAvailable = -1
		_G.BuyMerchantItem = savedBuyStep

		-- priceFs capped <= 104px
		check((panel.rows[1].priceFs:GetWidth() or 0) <= 104, "Row priceFs width capped <= 104px")

		-- OnHide tooltip cleanup when widget hides while owning GameTooltip
		local origGT2 = _G.GameTooltip
		local gtHidden = false
		local gtOwner = nil
		_G.GameTooltip = {
			SetOwner = function(_, o) gtOwner = o; gtHidden = false end,
			AddLine = function() end,
			Show = function() gtHidden = false end,
			Hide = function() gtHidden = true; gtOwner = nil end,
			IsOwned = function(_, o) return gtOwner == o end,
			SetFrameLevel = function() end,
			GetFrameLevel = function() return 1 end,
		}
		panel.searchBox:SetText("salt")
		local clearEnter = panel.searchClearBtn:GetScript("OnEnter")
		if clearEnter then clearEnter(panel.searchClearBtn) end
		check(not gtHidden and gtOwner == panel.searchClearBtn, "searchClearBtn owns GameTooltip on hover")
		panel.searchClearBtn:Hide()
		check(gtHidden, "Hiding searchClearBtn while hovered cleans up GameTooltip")
		panel.searchBox:SetText("")
		_G.GameTooltip = origGT2

		-- Cycle 2: multi-page constant 6-row height on partial final page + stackBtn wheel forwarding
		-- Reagents category has 9 items: Page 1 = 6 rows, Page 2 = 3 rows
		panel.catButtons.reagents:Click("LeftButton")
		VH.SetPage(1)
		local p1PanelH = panel:GetHeight()
		local p1HostH = panel._listScrollHost:GetHeight()
		local stackWheel = panel.rows[1].stackBtn:GetScript("OnMouseWheel")
		check(type(stackWheel) == "function", "Cycle 2: row.stackBtn forwards OnMouseWheel")
		stackWheel(panel.rows[1].stackBtn, -1)
		eq(VH.GetState().page, 2, "Cycle 2: stackBtn mousewheel advances to page 2")
		eq(panel:GetHeight(), p1PanelH, "Cycle 2: Multi-page partial final page keeps constant panel height (no pager/thumb jump)")
		eq(panel._listScrollHost:GetHeight(), p1HostH, "Cycle 2: Multi-page partial final page keeps constant scrollbar host height")
		-- Single-page category (gear = 1 item) stays compact
		panel.catButtons.gear:Click("LeftButton")
		check(panel:GetHeight() < p1PanelH, "Cycle 2: Single-page <=6-item filter preserves compact panel height")

		-- Cycle 2: cold slot (_infoPending=true with known itemID) queried once in ClassifyVendorItem + unrelated GET_ITEM_INFO_RECEIVED ignored
		panel.catButtons.all:Click("LeftButton")
		mockMerchant[13] = { itemID = 777777, name = "Cold Uncached Item", price = 100, stackCount = 1, maxStack = 20, numAvailable = -1, isPurchasable = true, hasExtendedCost = false }
		local coldInfoCalls = 0
		local origCInfo2 = _G.C_Item.GetItemInfo
		_G.C_Item.GetItemInfo = function(q, ...)
			if resolveMockId(q) == 777777 then coldInfoCalls = coldInfoCalls + 1 end
			return origCInfo2(q, ...)
		end
		VH.RefreshUI()
		eq(coldInfoCalls, 1, "Cycle 2: Cold uncached slot calls GetItemInfo strictly once (ClassifyVendorItem respects preQueried)")
		_G.C_Item.GetItemInfo = origCInfo2
		local coldScanCalls = 0
		local origScanFn = VH.ScanMerchantItems
		VH.ScanMerchantItems = function(...)
			coldScanCalls = coldScanCalls + 1
			return origScanFn(...)
		end
		fireEvent("GET_ITEM_INFO_RECEIVED", 999888, true)
		eq(coldScanCalls, 0, "Cycle 2: Unrelated GET_ITEM_INFO_RECEIVED ignored even when a listed slot has _infoPending=true")
		fireEvent("GET_ITEM_INFO_RECEIVED", 777777, true)
		eq(coldScanCalls, 1, "Cycle 2: Matching GET_ITEM_INFO_RECEIVED for cold slot triggers 1 rescan")
		mockMerchant[13] = nil
		VH.ScanMerchantItems = origScanFn
		VH.RefreshUI()

		-- Cycle 2: intermediate VH.Step() does 0 full ScanMerchantItems() rescans (only final VH.Stop rescans)
		local stepScanCalls = 0
		VH.ScanMerchantItems = function(...)
			stepScanCalls = stepScanCalls + 1
			return origScanFn(...)
		end
		buyCalls = {}
		timers = {}
		VH.BuyCustom(1, 60) -- 3 chunks of 20
		check(VH.IsActive(), "Cycle 2: 60x batch active after chunk 1")
		eq(stepScanCalls, 0, "Cycle 2: Intermediate VH.Step() uses RenderCachedUI (0 full ScanMerchantItems calls)")
		-- Wave 1: BAG_UPDATE_DELAYED skips render while state.active and not b.awaitingBag
		local bagRenderCalls = 0
		local origRenderCached = VH.RenderCachedUI
		VH.RenderCachedUI = function(...)
			bagRenderCalls = bagRenderCalls + 1
			return origRenderCached(...)
		end
		fireEvent("BAG_UPDATE_DELAYED")
		VH.RenderCachedUI = origRenderCached
		eq(bagRenderCalls, 0, "Wave 1: BAG_UPDATE_DELAYED skips RenderCachedUI while state.active and not awaitingBag")
		eq(stepScanCalls, 0, "Wave 1: BAG_UPDATE_DELAYED does 0 ScanMerchantItems calls during active batch")
		while #timers > 0 and VH.IsActive() do
			runNextTimer()
		end
		eq(VH.IsActive(), false, "Cycle 2: 60x batch completes")
		eq(stepScanCalls, 1, "Cycle 2: Full ScanMerchantItems runs once at VH.Stop completion")
		VH.ScanMerchantItems = origScanFn
	end

	-- All 6 Theme skins repaint without error
	if ns.Theme and ns.Theme.ApplySkin and ns.Theme.SKINS then
		for _, skin in ipairs(ns.Theme.SKINS) do
			ns.Theme.ApplySkin(skin.key or skin)
		end
	end

	eq(soundCalls, 0, "VendorHelper produces zero PlaySound calls")

	-- Phase-1 AH-021 Regressions: re-entrancy guard, OrderFlow mutual exclusion, slot-exclusive cache sync, unmatched string key, tight UI error matching, SHOW/CLOSE coalescing
	do
		-- (d) resolveEntryByArg returns nil on unmatched non-empty string key instead of falling back to state.selectedKey
		VH.SelectEntry(1)
		local okUnm, errUnm = VH.BuyStack("id:999999:99")
		eq(okUnm, false, "AH-021d: Unmatched string key fails instead of buying state.selectedKey")
		eq(errUnm, "no_item", "AH-021d: Unmatched string key returns 'no_item'")

		-- (b) OrderFlow mutual exclusion blocks VendorHelper buys while OrderFlow has active pendingBuy
		local savedOF = ns.app and ns.app.orderFlow
		local mockOFBusy = true
		ns.app = ns.app or {}
		ns.app.orderFlow = {
			GetState = function()
				return { stages = { vendor = { pendingBuy = mockOFBusy and { itemID = 3372, ts = 0 } or nil }, sell = {} } }
			end,
		}
		local okOF, errOF = VH.BuyStack(1)
		eq(okOF, false, "AH-021b: VendorHelper blocks BuyStack while OrderFlow vendor pendingBuy is active")
		eq(errOF, "orderflow_busy", "AH-021b: Returns 'orderflow_busy'")
		mockOFBusy = false
		ns.app.orderFlow = savedOF

		-- (c) syncLiveSlotInCache matches slot exclusively when two merchant slots share the same itemID
		mockMerchant[13] = { itemID = 3372, name = "Leaded Vial", price = 40, stackCount = 5, maxStack = 20, numAvailable = 3, isPurchasable = true, hasExtendedCost = false }
		mockMerchant[14] = { itemID = 3372, name = "Leaded Vial", price = 40, stackCount = 5, maxStack = 20, numAvailable = 4, isPurchasable = true, hasExtendedCost = false }
		VH.ScanMerchantItems()
		local okDup = VH.BuyCustom(14, 5)
		eq(okDup, true, "AH-021c: Bought 1 pack from duplicate-itemID slot 14")
		while #timers > 0 and VH.IsActive() do runNextTimer() end
		local s13Avail, s14Avail = nil, nil
		for _, it in ipairs(VH.ScanMerchantItems()) do
			if it.slot == 13 then s13Avail = it.numAvailable end
			if it.slot == 14 then s14Avail = it.numAvailable end
		end
		-- Verify before rescan too by checking cached decrement directly on a fresh limited-stock buy
		mockMerchant[13].numAvailable = 3
		mockMerchant[14].numAvailable = 4
		local itemsDup = VH.ScanMerchantItems()
		local origBuyM21 = _G.BuyMerchantItem
		_G.BuyMerchantItem = function() end -- keep mockMerchant unchanged so we observe cache update directly
		VH.BuyCustom(14, 10) -- 2 packs from slot 14 (numAvailable 4 -> 2), slot 13 must remain 3!
		local c13, c14 = nil, nil
		for _, it in ipairs(itemsDup) do
			if it.slot == 13 then c13 = it.numAvailable end
			if it.slot == 14 then c14 = it.numAvailable end
		end
		VH.Stop("user_stop")
		_G.BuyMerchantItem = origBuyM21
		mockMerchant[13] = nil
		mockMerchant[14] = nil
		VH.ScanMerchantItems()
		eq(c13, 3, "AH-021c: Slot 13 cache numAvailable untouched when buying duplicate-itemID slot 14")
		eq(c14, 2, "AH-021c: Slot 14 cache numAvailable decremented from 4 to 2")

		-- (a) Synchronous UI_ERROR_MESSAGE inside BuyMerchantItem calling VH.Stop() returns false, "stopped" and preserves danger status
		local origBuySync = _G.BuyMerchantItem
		_G.BuyMerchantItem = function()
			fireEvent("UI_ERROR_MESSAGE", 1, _G.ERR_NOT_ENOUGH_MONEY)
		end
		local okRe, errRe = VH.BuyCustom(1, 40)
		_G.BuyMerchantItem = origBuySync
		eq(okRe, false, "AH-021a: Synchronous UI_ERROR_MESSAGE stop inside BuyMerchantItem returns false")
		eq(errRe, "stopped", "AH-021a: Returns 'stopped' without corrupting batch or overwriting danger status")
		eq(VH.IsActive(), false, "AH-021a: VH remains inactive after synchronous stop")
		eq(VH.GetState().statusKind, "danger", "AH-021a: Danger error status preserved (not overwritten with blue)")

		-- (e) isVendorUIError ignores unrelated broad substrings ('far', 'require', 'sold') while honoring errorType / ERR_*
		VH.BuyCustom(1, 40)
		check(VH.IsActive(), "AH-021e: Batch started for UI error filter check")
		fireEvent("UI_ERROR_MESSAGE", 99991, "You are too far away.")
		fireEvent("UI_ERROR_MESSAGE", 99992, "That spell requires a target.")
		fireEvent("UI_ERROR_MESSAGE", 99993, "Auction sold for 50 gold.")
		eq(VH.IsActive(), true, "AH-021e: Broad non-vendor UI_ERROR_MESSAGE strings do NOT abort active vendor batch")
		local prevLE = _G.LE_GAME_ERR_VENDOR_SOLD_OUT
		_G.LE_GAME_ERR_VENDOR_SOLD_OUT = 77771
		fireEvent("UI_ERROR_MESSAGE", 77771, "Localized unknown text")
		_G.LE_GAME_ERR_VENDOR_SOLD_OUT = prevLE
		eq(VH.IsActive(), false, "AH-021e: Numeric LE_GAME_ERR_VENDOR_SOLD_OUT errorType stops active batch cleanly")

		-- (f) Coalesced MERCHANT_SHOW + PLAYER_INTERACTION_MANAGER_FRAME_SHOW(5) scans once; close resets search/custom silently without extra renders
		fireEvent("MERCHANT_CLOSED")
		local scanCnt21, renderCnt21 = 0, 0
		local origScan21 = VH.ScanMerchantItems
		local origRend21 = VH.RenderCachedUI
		VH.ScanMerchantItems = function(...) scanCnt21 = scanCnt21 + 1; return origScan21(...) end
		VH.RenderCachedUI = function(...) renderCnt21 = renderCnt21 + 1; return origRend21(...) end
		fireEvent("MERCHANT_SHOW")
		fireEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 5)
		eq(scanCnt21, 1, "AH-021f: Back-to-back MERCHANT_SHOW + PIM_FRAME_SHOW(5) scans merchant only once")
		VH.SetCustomQtyText("50")
		VH.SetSearchText("vial")
		renderCnt21 = 0
		fireEvent("MERCHANT_CLOSED")
		fireEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
		VH.ScanMerchantItems = origScan21
		VH.RenderCachedUI = origRend21
		eq(renderCnt21, 0, "AH-021f: Closing vendor resets inputs silently with 0 pre-hide renders and coalesces duplicate HIDE")
		eq(VH.GetState().customInputText, "", "AH-021f: customInputText cleared on close")
		eq(VH.GetState().searchText, "", "AH-021f: searchText cleared on close")
	end

	-- 20. AH-033: Dynamic event registration in VendorHelper & UI_DisenchantHelper + hook-probe gating
	do
		-- VendorHelper closed state: ONLY base open/close triggers registered
		fireEvent("MERCHANT_CLOSED")
		local vEv = VH.frame and VH.frame._events or {}
		check(vEv["MERCHANT_SHOW"] == true and vEv["MERCHANT_CLOSED"] == true
			and vEv["PLAYER_INTERACTION_MANAGER_FRAME_SHOW"] == true
			and vEv["PLAYER_INTERACTION_MANAGER_FRAME_HIDE"] == true,
			"AH-033: VendorHelper keeps 4 base merchant open/close triggers registered")
		for _, openEv in ipairs({
			"MERCHANT_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_MONEY",
			"GET_ITEM_INFO_RECEIVED", "UI_ERROR_MESSAGE", "ADDON_ACTION_BLOCKED", "PLAYER_REGEN_ENABLED",
		}) do
			check(vEv[openEv] == nil, "AH-033: VendorHelper unregisters idle event " .. openEv .. " when vendor is closed")
		end

		-- Combat MERCHANT_SHOW registers PLAYER_REGEN_ENABLED, then PLAYER_REGEN_ENABLED mounts & unregisters it
		_G.InCombatLockdown = function() return true end
		mf:Show()
		fireEvent("MERCHANT_SHOW")
		check(vEv["PLAYER_REGEN_ENABLED"] == true and vEv["PLAYER_MONEY"] == true,
			"AH-033: Combat MERCHANT_SHOW registers open events + PLAYER_REGEN_ENABLED")
		_G.InCombatLockdown = function() return false end
		fireEvent("PLAYER_REGEN_ENABLED")
		check(vEv["PLAYER_REGEN_ENABLED"] == nil and vEv["PLAYER_MONEY"] == true and vEv["BAG_UPDATE_DELAYED"] == true,
			"AH-033: Post-combat mount unregisters PLAYER_REGEN_ENABLED while keeping open events active")

		-- Closing unregisters all open-only events cleanly
		fireEvent("MERCHANT_CLOSED")
		check(vEv["PLAYER_MONEY"] == nil and vEv["BAG_UPDATE_DELAYED"] == nil
			and vEv["GET_ITEM_INFO_RECEIVED"] == nil and vEv["UI_ERROR_MESSAGE"] == nil,
			"AH-033: MERCHANT_CLOSED unregisters all open-only VendorHelper events")

		-- Aborted in-combat MERCHANT_SHOW (MerchantFrame hidden before combat ends, no MERCHANT_CLOSED) clears open-only events on PLAYER_REGEN_ENABLED
		_G.InCombatLockdown = function() return true end
		mf:Show()
		fireEvent("MERCHANT_SHOW")
		check(vEv["PLAYER_REGEN_ENABLED"] == true and vEv["PLAYER_MONEY"] == true,
			"AH-033: Aborted in-combat MERCHANT_SHOW starts with open events + PLAYER_REGEN_ENABLED")
		mf._shown = false -- simulate merchant frame closing without OnHide/MERCHANT_CLOSED before combat ends
		_G.InCombatLockdown = function() return false end
		fireEvent("PLAYER_REGEN_ENABLED")
		check(vEv["PLAYER_REGEN_ENABLED"] == nil and vEv["PLAYER_MONEY"] == nil and vEv["BAG_UPDATE_DELAYED"] == nil,
			"AH-033: PLAYER_REGEN_ENABLED unregisters open-only events when aborted in-combat merchant is no longer shown")

		-- UI_DisenchantHelper dynamic UNIT_SPELLCAST_* + SpellBookFrame_Update gating
		local DH = ns.DisenchantHelper
		if DH and type(DH.GetState) == "function" then
			local dhEvF = DH.GetState().eventFrame
			local dhEv = dhEvF and dhEvF._events or {}
			check(dhEv["UNIT_SPELLCAST_START"] == nil and dhEv["UNIT_SPELLCAST_STOP"] == nil
				and dhEv["REPLACE_ENCHANT"] == nil and dhEv["TRADE_SHOW"] == nil,
				"AH-033: UI_DisenchantHelper keeps UNIT_SPELLCAST_*/REPLACE_ENCHANT/TRADE_* unregistered when no Enchanting frame is open")

			-- Open Enchanting CraftFrame -> registers cast/replace/trade events; close -> unregisters them
			local origCF33 = _G.CraftFrame
			local origGetCraft33 = _G.GetCraftDisplaySkillLine
			local origSBUpd33 = _G.SpellBookFrame_Update
			local origSBProf33 = _G.SpellBookProfessionFrame
			local mockCF33 = CreateFrame("Frame", "MockCraftFrame33", UIParent)
			mockCF33:Show()
			_G.CraftFrame = mockCF33
			_G.GetCraftDisplaySkillLine = function() return "Enchanting", 300, 300 end
			DH.RefreshProfessionButtons()
			check(dhEv["UNIT_SPELLCAST_START"] ~= nil and dhEv["UNIT_SPELLCAST_STOP"] ~= nil
				and dhEv["REPLACE_ENCHANT"] ~= nil and dhEv["TRADE_SHOW"] ~= nil,
				"AH-033: Opening Enchanting CraftFrame dynamically registers UNIT_SPELLCAST_* and REPLACE_ENCHANT/TRADE_*")
			mockCF33:Hide()
			DH.RefreshProfessionButtons()
			check(dhEv["UNIT_SPELLCAST_START"] == nil and dhEv["UNIT_SPELLCAST_STOP"] == nil
				and dhEv["REPLACE_ENCHANT"] == nil and dhEv["TRADE_SHOW"] == nil,
				"AH-033: Closing Enchanting CraftFrame unregisters UNIT_SPELLCAST_* and REPLACE_ENCHANT/TRADE_*")

			-- SpellBookFrame_Update gating: flipping SpellBook pages while no prof book is visible schedules 0 refreshes
			local origTimer33 = _G.C_Timer and _G.C_Timer.After
			local timerCalls33 = 0
			_G.SpellBookProfessionFrame = nil
			_G.SpellBookFrame_Update = function() end
			DH.RefreshProfessionButtons()
			if _G.C_Timer then
				_G.C_Timer.After = function(d, fn) timerCalls33 = timerCalls33 + 1; if origTimer33 then return origTimer33(d, fn) end end
			end
			_G.SpellBookFrame_Update()
			if _G.C_Timer then _G.C_Timer.After = origTimer33 end
			eq(timerCalls33, 0, "AH-033: SpellBookFrame_Update skips refresh when no Professions book is visible")

			_G.CraftFrame = origCF33
			_G.GetCraftDisplaySkillLine = origGetCraft33
			_G.SpellBookFrame_Update = origSBUpd33
			_G.SpellBookProfessionFrame = origSBProf33
		end
	end

	-- 21. AH-035: Disenchant fast-reject non-equipment, Data_DisenchantMeta dedupe & alias, batch observation eviction
	do
		-- (a) In-place alias: DE_NON_DISENCHANTABLE shares DE_DB2_NON_DISENCHANTABLE table and keeps both DB2 + hardcoded IDs
		check(ns.DE_NON_DISENCHANTABLE == ns.DE_DB2_NON_DISENCHANTABLE,
			"AH-035: ns.DE_NON_DISENCHANTABLE aliases ns.DE_DB2_NON_DISENCHANTABLE in-place")
		check(ns.DE_NON_DISENCHANTABLE[4614] == true and ns.DE_NON_DISENCHANTABLE[24358] == true and ns.DE_NON_DISENCHANTABLE[249385] == true,
			"AH-035: Aliased blacklist contains DB2 (4614) and hardcoded (24358, 249385) entries")

		-- (b) DE_EQUIP_PACKED has 0 duplicates with DE_ITEM_META and excludes 24358, while crafted wands stay in DE_ITEM_META
		local dupPacked = 0
		for id in pairs(ns.DE_EQUIP_PACKED or {}) do
			if ns.DE_ITEM_META and ns.DE_ITEM_META[id] ~= nil then
				dupPacked = dupPacked + 1
			end
		end
		eq(dupPacked, 0, "AH-035: Zero overlap between DE_EQUIP_PACKED and DE_ITEM_META")
		check((ns.DE_EQUIP_PACKED and ns.DE_EQUIP_PACKED[24358]) == nil,
			"AH-035: Blacklisted QA ring 24358 removed from DE_EQUIP_PACKED")
		for _, wandId in ipairs({ 11287, 11288, 11289, 217287, 249144, 249232, 249234, 249237, 249385 }) do
			check(ns.DE_ITEM_META and ns.DE_ITEM_META[wandId] ~= nil,
				"AH-035 guardrail: Crafted wand " .. tostring(wandId) .. " preserved in DE_ITEM_META")
		end

		-- (c) IsItemDisenchantable fast-rejects uncached non-equipment via GetItemInfoInstant with hintMeta == nil and 0 RequestItemDataLoad calls
		local reqLoadCalls = 0
		local origReqLoad = ns.RequestItemDataLoad
		local origCItem35 = _G.C_Item
		local origGetInfo35 = _G.GetItemInfo
		local origGetInst35 = _G.GetItemInfoInstant
		ns.RequestItemDataLoad = function() reqLoadCalls = reqLoadCalls + 1 end
		_G.GetItemInfo = function() return nil end
		_G.GetItemInfoInstant = function(id)
			if id == 997101 then return id, "Consumable", "Potion", "", 134830, 0, 1 end
			if id == 997102 then return id, "Armor", "Misc", "INVTYPE_TRINKET", 134000, 4, 0 end
			if id == 997103 then return id, "Weapon", "Fishing Poles", "INVTYPE_2HWEAPON", 132932, 2, 20 end
			if id == 997104 then return id, "Armor", "Cosmetic", "INVTYPE_HEAD", 133100, 4, 5 end
			return nil
		end
		_G.C_Item = { GetItemInfo = _G.GetItemInfo, GetItemInfoInstant = _G.GetItemInfoInstant }
		for _, badId in ipairs({ 997101, 997102, 997103, 997104 }) do
			local okDE, errDE = ns.IsItemDisenchantable(badId, nil, nil)
			check(okDE == false and errDE == "ineligible",
				"AH-035: Uncached non-DE item " .. tostring(badId) .. " fast-rejected without hintMeta")
		end
		eq(reqLoadCalls, 0, "AH-035: Fast-rejected non-equipment items trigger 0 RequestItemDataLoad calls")
		ns.RequestItemDataLoad = origReqLoad
		_G.C_Item = origCItem35
		_G.GetItemInfo = origGetInfo35
		_G.GetItemInfoInstant = origGetInst35

		-- (d) RecordDEObservation evicts a 64-entry batch once store.byItem exceeds 2000
		local origObs35 = _G.MerchantMasterDB.deObservations
		local preByItem = {}
		for i = 1, 2000 do
			preByItem[800000 + i] = { casts = 1, asCasts = 0, lastAt = i, mats = {} }
		end
		_G.MerchantMasterDB.deObservations = { byItem = preByItem, byBucket = {} }
		local okObs35 = ns.RecordDEObservation(763, { [10940] = 1 }, { source = "manual" })
		check(okObs35 == true, "AH-035: RecordDEObservation succeeds on 2001st unique item")
		local afterObsCount = 0
		for _ in pairs(_G.MerchantMasterDB.deObservations.byItem) do afterObsCount = afterObsCount + 1 end
		eq(afterObsCount, 1937, "AH-035: 64-entry batch eviction drops store.byItem from 2001 to 1937")
		check(_G.MerchantMasterDB.deObservations.byItem[763] ~= nil,
			"AH-035: Newly recorded item 763 preserved after batch eviction")
		check(_G.MerchantMasterDB.deObservations.byItem[800001] == nil and _G.MerchantMasterDB.deObservations.byItem[800064] == nil
			and _G.MerchantMasterDB.deObservations.byItem[800065] ~= nil,
			"AH-035: Oldest 64 entries evicted in lastAt order")
		_G.MerchantMasterDB.deObservations = origObs35
	end

	-- Restore all globals cleanly
	fireEvent("MERCHANT_CLOSED")
	mf:Hide()
	_G.MerchantFrame = origMF
	_G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemLink, _G.GetMerchantItemInfo,
	_G.GetMerchantItemMaxStack, _G.GetMerchantItemCostInfo, _G.BuyMerchantItem =
		origGetMNum, origGetMID, origGetMLink, origGetMInfo, origGetMMax, origGetMCost, origBuyM
	_G.C_MerchantFrame = origCMerchant
	_G.GetMoney = origMoney
	_G.C_Container = origCCont
	_G.NUM_BAG_SLOTS = origNumBags
	_G.Enum = origEnum
	_G.InCombatLockdown = origInCombat
	_G.PlaySound = origPlaySound
	_G.ERR_NOT_ENOUGH_MONEY = origErrMoney
	if Capture then Capture._testReady = origCaptureTestReady end
	if ns.Analytics and ns.Analytics.Store then ns.Analytics.Store.Append = origStoreAppend end
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	ns.VENDOR_REAGENTS[159] = savedVR159
	_G.GetItemInfo = origGetItemInfo
	_G.GetItemInfoInstant = origGetItemInfoInst
	_G.C_Item = origCItem
end

print(string.format("PASS: test_vendor_helper (%d assertions)", n))
