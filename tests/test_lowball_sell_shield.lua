-- MerchantMaster Track C Test Suite: Sell Tab & Pricing Lowball Shield + AHCancelEngine V8
-- Covers mk_07 T1..T15, Conflict M3, Pricing mk_02 guards, AHCancelEngine V8, +0.00 KB GC,
-- and Lua 5.1 bytecode / top-level local / OP_SETGLOBAL / pure ASCII invariants.

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or nil
if not testsDir or testsDir == "" then
	local probe = io.open("host_fixture.lua", "r")
	if probe then
		probe:close()
		testsDir = "./"
	else
		testsDir = "tests/"
	end
end
local ns, _, hostEnv = dofile(testsDir .. "host_fixture.lua")
local addonDir = hostEnv.addonDir
local testAssertions = 0
local function check(cond, msg)
	testAssertions = testAssertions + 1
	return hostEnv.check(cond, msg)
end

local of = ns.OrderFlow or (ns.MarketScan and ns.MarketScan.OrderFlow)
local ms = ns.MarketScan
local tab = ns.AHSellTab
local md = ns.MarketDefense
local cancelEng = ns.AHCancelEngine

check(of ~= nil and ms ~= nil and tab ~= nil and md ~= nil and cancelEng ~= nil,
	"Required modules loaded: OrderFlow, MarketScan, AHSellTab, MarketDefense, AHCancelEngine")

local function stripColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local B32 = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
local function encB32(n)
	n = math.floor(tonumber(n) or 0)
	if n <= 0 then return "0" end
	local out = {}
	while n > 0 do
		local rem = n % 32
		out[#out + 1] = B32:sub(rem + 1, rem + 1)
		n = math.floor(n / 32)
	end
	for i = 1, math.floor(#out / 2) do
		out[i], out[#out - i + 1] = out[#out - i + 1], out[i]
	end
	return table.concat(out)
end

-- Seed clean environment & mocks
local ECON = "Normal-Horde"
local NOW_TS = 1797717778 -- 2026-12-19 22:02:58 UTC
local CUR_DAY = math.floor(NOW_TS / 86400)
_G.time = function() return NOW_TS end
local simMono = 5000.0
_G.GetTime = function() return simMono end
_G.GetMoney = function() return 50000000 end
_G.IsUsingLegacyAuctionClient = function() return false end
_G.InCombatLockdown = function() return false end
_G.IsShiftKeyDown = function() return false end
_G.C_Timer = {
	After = function() end,
	NewTimer = function() return { Cancel = function() end } end,
}

local overrideBindings = {}
_G.SetOverrideBindingClick = function(owner, isPrio, key, btnName)
	overrideBindings[key] = { owner = owner, prio = isPrio, btnName = btnName }
end
_G.ClearOverrideBindings = function()
	for k in pairs(overrideBindings) do overrideBindings[k] = nil end
end

local tooltipLines = {}
local origGameTooltip = _G.GameTooltip
_G.GameTooltip = {
	SetOwner = function() tooltipLines = {} end,
	AddLine = function(_, txt) tooltipLines[#tooltipLines + 1] = tostring(txt or "") end,
	AddDoubleLine = function(_, l, r) tooltipLines[#tooltipLines + 1] = tostring(l or "") .. " :: " .. tostring(r or "") end,
	Show = function() end,
	Hide = function() end,
}

_G.AuctionHouseFrame = {
	IsShown = function() return true end,
	GetFrameLevel = function() return 10 end,
	SetDisplayMode = function() end,
	GetWidth = function() return 1020 end,
	GetHeight = function() return 680 end,
}

local db = _G.MerchantMasterDB
db.economy = "auto"
db.priceSource = "auto"
db.ahPrices = db.ahPrices or {}
db.ahPrices[ECON] = db.ahPrices[ECON] or {}
db.ahDaily = db.ahDaily or {}
db.ahDaily[ECON] = db.ahDaily[ECON] or {}
db.ahLots = db.ahLots or {}
db.ahLots[ECON] = db.ahLots[ECON] or {}
db.sellBeFloorClamp = false

-- Synthetic bag, item metadata, and C_AuctionHouse mocks
local bagSlots = {}
local itemMeta = {}
local mockCommLadder = {}
local mockItemLadder = {}
local mockOwned = {}
local mockCostBasis = {}
local mockVendorSell = {}
local mockDailySold = {}
local mockVariantRow = {}
local mockPersonalRec = {}
local postCommCalls = {}
local postItemCalls = {}
local cancelAuctionCalls = {}

local function setBagItem(slotIdx, itemID, qty, link, isComm, vendorSell, classID, itemLevel, quality, name)
	bagSlots[slotIdx] = {
		itemID = itemID,
		stackCount = qty,
		isLocked = false,
		isBound = false,
		hyperlink = link or ("|cffffffff|Hitem:" .. tostring(itemID) .. "::::::::60:::::::|h[" .. tostring(name or ("Item" .. itemID)) .. "]|h|r"),
		quality = quality or 1,
		iconFileID = 134400,
	}
	itemMeta[itemID] = {
		name = name or ("Item " .. tostring(itemID)),
		link = bagSlots[slotIdx].hyperlink,
		quality = quality or 1,
		itemLevel = itemLevel or 60,
		classID = classID or (isComm and 0 or 2),
		maxStack = isComm and 20 or 1,
		vendorSell = vendorSell or 200,
		isCommodity = isComm == true,
	}
	mockVendorSell[itemID] = vendorSell or 200
end

local origGetVendorSellPrice = ns.GetVendorSellPrice
ns.GetVendorSellPrice = function(id)
	if mockVendorSell[id] ~= nil then return mockVendorSell[id] end
	return origGetVendorSellPrice and origGetVendorSellPrice(id) or 0
end

local origGetItemCostBasis = ns.GetItemCostBasis
ns.GetItemCostBasis = function(id, econ, opts)
	local rec = mockCostBasis[id]
	if rec ~= nil then
		if rec == false then return nil, nil, nil, nil end
		local u = rec.unitCost or 0
		local cut = (opts and opts.channel == "vendor") and 0 or 0.05
		local be = (u > 0 and rec.kind ~= "loot") and md.ComputeBreakEvenCopper(u, cut) or 0
		return u, rec.kind or "buy_basis", be, { cut = cut, label = rec.label or "Buy Basis", shortLabel = "Cost" }
	end
	return origGetItemCostBasis and origGetItemCostBasis(id, econ, opts)
end

local origGetDailySold = ns.GetDailySold
ns.GetDailySold = function(id, econ)
	if mockDailySold[id] ~= nil then return mockDailySold[id] end
	return origGetDailySold and origGetDailySold(id, econ) or 0
end

_G.ItemLocation = {
	CreateFromBagAndSlot = function(_, b, s)
		return { bagID = b, slotIndex = s }
	end,
}

_G.C_Container = {
	GetContainerNumSlots = function(b) return (b == 0) and 20 or 0 end,
	GetContainerItemInfo = function(b, s) return (b == 0) and bagSlots[s] or nil end,
}

_G.C_Item = {
	DoesItemExist = function(loc) return loc ~= nil and loc.bagID == 0 and bagSlots[loc.slotIndex] ~= nil end,
	IsBound = function() return false end,
	GetItemMaxStackSizeByID = function(id)
		local m = itemMeta[id]
		return (m and m.maxStack) or 1
	end,
	GetItemInfo = function(idOrLink)
		local id = type(idOrLink) == "number" and idOrLink or tonumber(tostring(idOrLink or ""):match("item:(%d+)"))
		local m = id and itemMeta[id]
		if not m then return nil end
		local clsName = (m.classID == 2 and "Weapon") or (m.classID == 4 and "Armor") or "Consumable"
		return m.name, m.link, m.quality, m.itemLevel, 1, clsName, clsName, m.maxStack, "", 134400, m.vendorSell, m.classID, 0, 0, 0, nil, false
	end,
	GetItemInfoInstant = function(idOrLink)
		local id = type(idOrLink) == "number" and idOrLink or tonumber(tostring(idOrLink or ""):match("item:(%d+)"))
		local m = id and itemMeta[id]
		if not m then return id, nil, nil, nil, 134400, 0, 0 end
		return id, "Consumable", "Consumable", "", 134400, m.classID, 0
	end,
}
_G.GetItemInfo = _G.C_Item.GetItemInfo
_G.GetItemInfoInstant = _G.C_Item.GetItemInfoInstant

_G.Enum = _G.Enum or {}
_G.Enum.ItemCommodityStatus = { Unknown = 0, Item = 1, Commodity = 2 }
_G.Enum.ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Artifact = 6 }
_G.Enum.AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4, TimeRemaining = 5 }

local function makeItemKeySig(k)
	if type(k) ~= "table" then return "0:0:0:0" end
	return tostring(k.itemID or 0) .. ":" .. tostring(k.itemLevel or 0) .. ":" .. tostring(k.itemSuffix or 0) .. ":" .. tostring(k.battlePetSpeciesID or 0)
end

_G.C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return true end,
	IsSellItemValid = function() return true end,
	GetItemCommodityStatus = function(loc)
		local sl = loc and bagSlots[loc.slotIndex]
		local m = sl and itemMeta[sl.itemID]
		return (m and m.isCommodity) and 2 or 1
	end,
	GetItemKeyFromItem = function(loc)
		local sl = loc and bagSlots[loc.slotIndex]
		if not sl then return nil end
		local suf = tonumber(tostring(sl.hyperlink or ""):match("item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([%-]?%d+)")) or 0
		local m = itemMeta[sl.itemID]
		return { itemID = sl.itemID, itemLevel = (m and m.itemLevel) or 60, itemSuffix = suf, battlePetSpeciesID = 0 }
	end,
	GetItemKeyInfo = function(key)
		local id = type(key) == "table" and key.itemID or tonumber(key)
		local m = id and itemMeta[id]
		return { itemName = (m and m.name) or ("Item #" .. tostring(id)), isCommodity = (m and m.isCommodity) == true, isEquipment = (m and (m.classID == 2 or m.classID == 4)) == true, quality = (m and m.quality) or 1 }
	end,
	SendSellSearchQuery = function() return true end,
	SendSearchQuery = function() return true end,
	HasSearchResults = function() return true end,
	HasFullCommoditySearchResults = function() return true end,
	HasFullItemSearchResults = function() return true end,
	GetNumCommoditySearchResults = function(id)
		local l = mockCommLadder[id]
		return l and #l or 0
	end,
	GetCommoditySearchResultInfo = function(id, idx)
		local l = mockCommLadder[id]
		return l and l[idx] or nil
	end,
	GetCommoditySearchResultsQuantity = function(id)
		local l = mockCommLadder[id]
		if not l then return 0 end
		local tot = 0
		for i = 1, #l do tot = tot + (l[i].quantity or 0) end
		return tot
	end,
	GetNumItemSearchResults = function(key)
		local l = mockItemLadder[makeItemKeySig(key)] or mockItemLadder[tostring(key and key.itemID or 0)]
		return l and #l or 0
	end,
	GetItemSearchResultInfo = function(key, idx)
		local l = mockItemLadder[makeItemKeySig(key)] or mockItemLadder[tostring(key and key.itemID or 0)]
		return l and l[idx] or nil
	end,
	CalculateCommodityDeposit = function(id, dur, qty)
		local vs = mockVendorSell[id] or 200
		local mult = (dur == 1 and 0.05) or (dur == 2 and 0.20) or 0.60
		return math.max(100, math.floor(vs * (qty or 1) * mult + 0.5))
	end,
	CalculateItemDeposit = function(loc, dur, qty)
		local sl = loc and bagSlots[loc.slotIndex]
		local vs = (sl and mockVendorSell[sl.itemID]) or 1000
		local mult = (dur == 1 and 0.05) or (dur == 2 and 0.20) or 0.60
		return math.max(100, math.floor(vs * (qty or 1) * mult + 0.5))
	end,
	PostCommodity = function(loc, dur, qty, unitPrice)
		postCommCalls[#postCommCalls + 1] = { loc = loc, dur = dur, qty = qty, unitPrice = unitPrice }
		return false
	end,
	PostItem = function(loc, dur, qty, startBid, buyout)
		postItemCalls[#postItemCalls + 1] = { loc = loc, dur = dur, qty = qty, startBid = startBid, buyout = buyout }
		return false
	end,
	QueryOwnedAuctions = function() return true end,
	GetNumOwnedAuctions = function() return #mockOwned end,
	GetOwnedAuctionInfo = function(i) return mockOwned[i] end,
	CanCancelAuction = function() return true end,
	GetCancelCost = function() return 0 end,
	CancelAuction = function(aid)
		cancelAuctionCalls[#cancelAuctionCalls + 1] = aid
		return true
	end,
}

-- Load synthetic snapshots with Hist7d + LATEST (including co-poisoned marketValue test for Conflict M3!)
local function loadTestSnapshots()
	local metaStr = string.format(
		[[return {v=1,updatedAt=%d,source="blizzard",windowDays=7,itemCount=10,heatmapCount=0,depthCount=2,velocityCount=1,hist7dCount=6}]],
		NOW_TS
	)
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("META", ECON, metaStr)

	-- LATEST fields: id:minBuyout,marketValue,historical,qty,numAuctions,extra
	local latestBlob = table.concat({
		-- 91001: normal 10g item (used for T1..T7, T12, T14a)
		"91001:" .. table.concat({ encB32(100000), encB32(100000), encB32(100000), encB32(25), encB32(5), "0" }, ","),
		-- 91008: 5g body item with CO-POISONED 99g marketValue & minBuyout (Conflict M3 / T8 / T9!)
		"91008:" .. table.concat({ encB32(990000), encB32(990000), "0", encB32(1), encB32(1), "0" }, ","),
		-- 91010: 1g 20s body item (T10a)
		"91010:" .. table.concat({ encB32(12000), encB32(12000), encB32(12000), encB32(4), encB32(2), "0" }, ","),
		-- 91011: random-suffix BoE with base-ID 10g snapshot (T11a -- MUST BE IGNORED for suffix BoE!)
		"91011:" .. table.concat({ encB32(100000), encB32(100000), encB32(100000), encB32(15), encB32(10), "0" }, ","),
		-- 91015: marketValue-only item with NO Hist7d, NO historical, NO DEPTH (Conflict M3 secondary floor test!)
		"91015:" .. table.concat({ encB32(10000), encB32(80000), "0", encB32(10), encB32(3), "0" }, ","),
		-- 91016: 1u lowball in DEPTH (ResolveOutputSaleValuation downward lowball guard)
		"91016:" .. table.concat({ encB32(10000), encB32(90000), encB32(100000), encB32(2), encB32(2), "0" }, ","),
		-- 91017: Skinning Knife (97c body, bank-storage wall guard in recordOrderBookLots)
		"91017:" .. table.concat({ encB32(97), encB32(97), encB32(97), encB32(2), encB32(1), "0" }, ","),
		-- 91018: Lone 1u DEPTH spike only (NO Hist7d, NO historical -> P2 #3 depth_floor qEff>=2 guard)
		"91018:" .. table.concat({ encB32(990000), encB32(990000), "0", encB32(1), encB32(1), "0" }, ","),
		-- 91019: Sandwich book for ResolveOutputSaleValuation (body=50000, rawAH=10000, DEPTH={1u@10000, 5u@990000})
		"91019:" .. table.concat({ encB32(10000), encB32(50000), encB32(50000), encB32(2), encB32(2), "0" }, ","),
		-- 91021: Deep active market item (body=500, rawAH=3600, vendorSell=1200, listed=8 -> P1 #1)
		"91021:" .. table.concat({ encB32(3600), encB32(3600), encB32(500), encB32(8), encB32(4), "0" }, ","),
		-- 91022: Iridescent Pearl screenshot regression (body ~ 916c, deep real market @ 3536c)
		"91022:" .. table.concat({ encB32(916), encB32(916), encB32(916), encB32(89), encB32(45), "0" }, ","),
	}, ";")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("LATEST", ECON, latestBlob)

	-- HIST7D: startDay = CUR_DAY - 6 (strictly prior days d = CUR_DAY-6 .. CUR_DAY-1, plus today CUR_DAY!)
	local startDay = CUR_DAY - 6
	local function h7Row(id, vals)
		local p = {}
		for i = 1, #vals do p[i] = encB32(vals[i]) end
		return tostring(id) .. ":" .. encB32(startDay) .. "," .. table.concat(p, ",")
	end
	local hist7dBlob = table.concat({
		-- 91001: 6 prior days ~10g + today poisoned 1g (must exclude today CUR_DAY!)
		h7Row(91001, { 98000, 102000, 100000, 99000, 101000, 100000, 10000 }),
		-- 91008: 6 prior days ~5g + today spiked 99g (must exclude today & ignore co-poisoned marketValue=99g!)
		h7Row(91008, { 50000, 51000, 49000, 50000, 50500, 49500, 990000 }),
		-- 91010: 6 prior days ~1g 20s
		h7Row(91010, { 12000, 12000, 11800, 12200, 12000, 12000, 12000 }),
		-- 91011: base-ID Hist7d 10g (must NEVER be used for random-suffix BoE!)
		h7Row(91011, { 100000, 100000, 100000, 100000, 100000, 100000, 100000 }),
		-- 91016: 6 prior days ~10g
		h7Row(91016, { 100000, 100000, 100000, 100000, 100000, 100000, 10000 }),
		-- 91017: Skinning Knife 97c body
		h7Row(91017, { 97, 97, 97, 97, 97, 97, 97 }),
		-- 91019: 5g body
		h7Row(91019, { 50000, 50000, 50000, 50000, 50000, 50000, 10000 }),
		-- 91022: Iridescent Pearl ~9s 16c prior body
		h7Row(91022, { 916, 916, 916, 916, 916, 916, 3536 }),
	}, ";")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("HIST7D", ECON, hist7dBlob)

	-- DEPTH:
	-- 91016: 1u @ 1g lowball, 20u @ 10g real body
	-- 91018: lone 1u @ 99g spike (qEff = 1 -> MUST be rejected by Fallback 4!)
	-- 91019: sandwich {1u @ 1g, 5u @ 99g} vs 5g body -> lift then cap to 75000!
	local depthBlob = table.concat({
		"91016:" .. encB32(10000) .. "," .. encB32(1) .. "|" .. encB32(100000) .. "," .. encB32(20),
		"91018:" .. encB32(990000) .. "," .. encB32(1),
		"91019:" .. encB32(10000) .. "," .. encB32(1) .. "|" .. encB32(990000) .. "," .. encB32(5),
	}, ";")
	_G.MERCHANTMASTER_LOAD_SNAPSHOTS("DEPTH", ECON, depthBlob)

	ns.InvalidatePriceCache()
end

loadTestSnapshots()
tab.EnsureAttached()
tab.SelectTab()
if tab.topBar and tab.topBar.SetWidth then
	tab.topBar:SetWidth(1020)
	local sz = tab.topBar:GetScript("OnSizeChanged")
	if sz then sz(tab.topBar) end
end
of.OnAuctionHouseShow()

local function setupSellItem(slotIdx, itemID, qty, isComm, vendorSell, classID, link, name)
	bagSlots = {}
	setBagItem(slotIdx, itemID, qty, link, isComm, vendorSell, classID, 60, 2, name)
	of.ClearSellQueue()
	of.SetSellUndercutMode("match")
	of.AddBagItemToSell(itemID, qty, { itemLink = bagSlots[slotIdx].hyperlink, classID = classID, name = name })
	local sl = of.GetState().stages.sell
	return sl, sl.items[1]
end

local function runCommScan(itemID, ladder)
	mockCommLadder[itemID] = ladder
	local okS, errS = of.ScanSellItemMarket(1, "select")
	check(okS == true, "runCommScan dispatch failed for " .. tostring(itemID) .. ": " .. tostring(errS))
	local handled = ms.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", itemID)
	check(handled ~= false, "runCommScan HandleEvent returned false for " .. tostring(itemID) .. " (pending=" .. tostring(of.GetState().stages.sell.pendingSearch ~= nil) .. ")")
	tab.Render()
	tab.SyncSpaceBinding()
end

local function runItemScan(itemKey, ladder)
	mockItemLadder[makeItemKeySig(itemKey)] = ladder
	local okS, errS = of.ScanSellItemMarket(1, "select")
	check(okS == true, "runItemScan dispatch failed: " .. tostring(errS))
	ms.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", itemKey)
	tab.Render()
	tab.SyncSpaceBinding()
end

---------------------------------------------------------------------------------------------------
-- Pricing.lua GetNormalizedBodyPrice + Conflict M3 + mk_02 Guards
---------------------------------------------------------------------------------------------------
do
	-- Conflict M3: 91008 has co-poisoned marketValue=990000, Hist7d prior days ~50000, today=990000
	local body8, lo8, hi8, src8, cnt8 = ns.Pricing.GetNormalizedBodyPrice(91008, ECON)
	check(body8 ~= nil and math.abs(body8 - 50000) <= 200 and src8 == "hist7d" and cnt8 == 6,
		"M3/Pricing: GetNormalizedBodyPrice uses Hist7d prior days (~50000, n=6) and ignores today's 99g spike & co-poisoned marketValue (got "
		.. tostring(body8) .. ", src=" .. tostring(src8) .. ", n=" .. tostring(cnt8) .. ")")
	check(lo8 ~= nil and lo8 > 0 and hi8 ~= nil and hi8 >= body8,
		"M3/Pricing: GetNormalizedBodyPrice returns positive lowerFence <= body <= upperFence")

	-- GetConservativeSaleUnitPrice rejects co-poisoned marketValue=990000 and caps 990000 to ~50000!
	local cap8, wasCap8, capSrc8 = ns.GetConservativeSaleUnitPrice(91008, 990000, ECON)
	check(wasCap8 == true and cap8 ~= nil and math.abs(cap8 - 50000) <= 200 and capSrc8 == "Normalized Body",
		"M3/Pricing: GetConservativeSaleUnitPrice rejects co-poisoned 99g marketValue and caps to ~50000 (got "
		.. tostring(cap8) .. " / " .. tostring(capSrc8) .. ")")

	-- Conflict M3: marketValue alone MUST NOT be returned as upward spike cap (91015 has marketValue=80000, no Hist7d/historical/DEPTH)
	local body15NoOpt = ns.Pricing.GetNormalizedBodyPrice(91015, ECON)
	check(body15NoOpt == nil,
		"M3/Pricing: marketValue alone is NOT returned by default GetNormalizedBodyPrice (got " .. tostring(body15NoOpt) .. ")")
	local body15Floor, lo15, hi15, src15 = ns.Pricing.GetNormalizedBodyPrice(91015, { econKey = ECON, allowMarketValueFloor = true })
	check(body15Floor == 80000 and lo15 == 60000 and hi15 == nil and src15 == "snap_mv_floor",
		"M3/Pricing: marketValue allowed ONLY as secondary downward floor (upperFence=nil) when DEPTH is absent")

	-- Random-suffix BoE isolation on GetNormalizedBodyPrice: 91011 has base-ID Hist7d=100000 -> MUST return nil!
	local sufLink11 = "|cff1eff00|Hitem:91011::::::123:0:60:::::::|h[Green Blade of the Tiger]|h|r"
	local body11 = ns.Pricing.GetNormalizedBodyPrice(91011, { econKey = ECON, isRandomSuffixBoE = true, itemLink = sufLink11, suffixID = 123 })
	check(body11 == nil, "M3/Pricing: GetNormalizedBodyPrice excludes base-ID snapshots for random-suffix BoEs")

	-- mk_02 even-n naive midpoint fix on computePriorDailyMedianAnchor / GetWealthMarketAnchor (91020: {50000, 990000})
	db.ahDaily[ECON][91020] = {
		{ d = CUR_DAY - 2, lastP = 50000 },
		{ d = CUR_DAY - 1, lastP = 990000 },
		{ d = CUR_DAY,     lastP = 990000 },
	}
	ns.InvalidatePriceCache()
	local wAnc, wSrc = ns.GetWealthMarketAnchor(91020, ECON)
	check(wAnc == 50000 and wSrc == "Local AH History",
		"mk_02/Pricing: GetWealthMarketAnchor prior-day even-n guard returns 50000 (not 520000 linear midpoint), got " .. tostring(wAnc))

	-- mk_02 ResolveOutputSaleValuation: caps thin 1u @ 99g spike on 91008 to 1.5x body (~75000)
	local valSpike = ns.ResolveOutputSaleValuation(91008, 1, true, 40000, true, nil, ECON)
	check(valSpike and valSpike.unitAH ~= nil and valSpike.unitAH <= 76000,
		"mk_02/Pricing: ResolveOutputSaleValuation caps 1u 99g upward spike to ~75000 (got " .. tostring(valSpike and valSpike.unitAH) .. ")")
	-- mk_02 ResolveOutputSaleValuation: lifts 1u @ 1g lowball on 91016 via DEPTH floor (100000)
	local valLow = ns.ResolveOutputSaleValuation(91016, 1, true, 50000, true, nil, ECON)
	check(valLow and valLow.unitAH == 100000,
		"mk_02/Pricing: ResolveOutputSaleValuation lifts 1u 1g lowball to DEPTH bodyFloor 100000 (got " .. tostring(valLow and valLow.unitAH) .. ")")

	-- P1 #1 Regression (a): Deep active market (listed=8 > 3) NOT capped to 1.5x body -> active AH applies above vendorSell!
	mockVendorSell[91021] = 1200
	local valDeep = ns.ResolveOutputSaleValuation(91021, 8, true, 1000, true, nil, ECON)
	check(valDeep and valDeep.unitAH == 3600 and valDeep.usedVendorFloor == false,
		"P1#1a: ResolveOutputSaleValuation does NOT cap deep active market (listed=8, rawAH=3600, body=500, vendor=1200), got unitAH="
		.. tostring(valDeep and valDeep.unitAH) .. ", vendorFloor=" .. tostring(valDeep and valDeep.usedVendorFloor))

	-- P1 #1 Regression (b): Sandwich book (listed=2, DEPTH={1u@1g, 5u@99g}, body=5g) lifts 1g AND then caps to 75000 (1.5x body)!
	local valSand = ns.ResolveOutputSaleValuation(91019, 2, true, 40000, true, nil, ECON)
	check(valSand and valSand.unitAH == 75000,
		"P1#1b: ResolveOutputSaleValuation sandwich lifts 1g lowball and caps 99g wall to 75000 (got " .. tostring(valSand and valSand.unitAH) .. ")")

	-- P2 #3a Regression: Lone 1u DEPTH snapshot (qEff=1) is REJECTED as bodyPrice (returns nil, NOT 990000)!
	local body18 = ns.Pricing.GetNormalizedBodyPrice(91018, ECON)
	check(body18 == nil,
		"P2#3a: Lone 1u DEPTH snapshot (qEff=1) rejected by GetNormalizedBodyPrice (got " .. tostring(body18) .. ")")
end

---------------------------------------------------------------------------------------------------
-- T1: Classic 1-unit lowball bait (commodity, all 4 undercut rules + UI + ahPrices anti-poisoning)
---------------------------------------------------------------------------------------------------
do
	db.ahPrices[ECON][91001] = nil
	local sl, it = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 10000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "SellerA", "SellerB" }, totalNumberOfOwners = 2 },
	})
	check(it.shieldState == "lowball_wick" and it.shieldAnchorPrice == 100000 and it.shieldSkippedTiers == 1,
		"T1: 1u @ 1g bait skipped -> shieldState='lowball_wick', anchor=100000, skippedTiers=1 (got "
		.. tostring(it.shieldState) .. "/" .. tostring(it.shieldAnchorPrice) .. "/" .. tostring(it.shieldSkippedTiers) .. ")")

	of.SetSellUndercutMode("match")
	local pM, srcM = of.ComputeSellUnitPrice(it)
	check(pM == 100000 and srcM == "shield_bait", "T1: Match returns 100000 ('shield_bait'), got " .. tostring(pM) .. "/" .. tostring(srcM))
	of.SetSellUndercutMode("1c")
	check(of.ComputeSellUnitPrice(it) == 99999, "T1: -1c returns 99999")
	of.SetSellUndercutMode("1s")
	check(of.ComputeSellUnitPrice(it) == 99900, "T1: -1s returns 99900")
	of.SetSellUndercutMode("pct")
	check(of.ComputeSellUnitPrice(it) == 99000, "T1: -1% returns 99000")
	of.SetSellUndercutMode("match")
	tab.Render()

	check(stripColors(tab.sellPriceSrcFs:GetText()) == "Bait Skip",
		"T1: sellPriceSrcPill shows 'Bait Skip' (got '" .. stripColors(tab.sellPriceSrcFs:GetText()) .. "')")
	check(tab.sellShieldOverrideBtn ~= nil and tab.sellShieldOverrideBtn:IsShown()
		and stripColors(tab.sellShieldOverrideBtn:GetText()) == "Match Ask #1",
		"T1: pooled sellShieldOverrideBtn shown with 'Match Ask #1'")
	check(tab.sellPricesRows[1]._bgMode == 5 and stripColors(tab.sellPricesRows[1].c5:GetText()) == "Bait",
		"T1: Row 1 has Bait tint (bgMode==5) and amber 'Bait' in Owned? column")
	local metaTxt = stripColors(tab.spotMetaFs:GetText())
	check(metaTxt:find("3 sellers", 1, true) ~= nil and metaTxt:find("#1: 1u -> #2: 20u", 1, true) ~= nil,
		"T1: spotMetaFs displays seller count & #1 -> #2 depth summary (got '" .. metaTxt .. "')")
	check(db.ahPrices[ECON][91001] and db.ahPrices[ECON][91001].price == 100000,
		"T1: ahPrices stores clean Ask #2 (100000), NOT 1u bait (10000), got "
		.. tostring(db.ahPrices[ECON][91001] and db.ahPrices[ECON][91001].price))
end

---------------------------------------------------------------------------------------------------
-- T2: Mid-range 60% bait missed by old priceThreshold
---------------------------------------------------------------------------------------------------
do
	local _, it = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 60000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Bait60" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 1 },
	})
	check(it.shieldState == "lowball_wick" and it.shieldAnchorPrice == 100000 and of.ComputeSellUnitPrice(it) == 100000,
		"T2: 60% mid-range bait (6g vs 10g) skipped to 100000")
end

---------------------------------------------------------------------------------------------------
-- T3: Laddered multi-bait (2 consecutive 1u baits)
---------------------------------------------------------------------------------------------------
do
	local _, it = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 10000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 20000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 25, numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 2 },
	})
	check(it.shieldState == "lowball_wick" and it.shieldSkippedTiers == 2 and it.shieldSkippedQty == 2 and it.shieldAnchorPrice == 100000,
		"T3: Laddered 2-rung bait walks both rungs (skippedTiers=2, skippedQty=2, anchor=100000)")
end

---------------------------------------------------------------------------------------------------
-- T4: Legitimate small undercut (9g 50s vs 10g -> NO false positive)
---------------------------------------------------------------------------------------------------
do
	local _, it = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 95000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Normal" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 1 },
	})
	of.SetSellUndercutMode("1c")
	tab.Render()
	check(it.shieldState == "none" and of.ComputeSellUnitPrice(it) == 94999
		and stripColors(tab.sellPriceSrcFs:GetText()) == "Live AH",
		"T4: Legitimate 95% undercut stays 'none', -1c=94999, blue 'Live AH' pill")
end

---------------------------------------------------------------------------------------------------
-- T5: 1-click Override & Re-enable & Refresh reset + Manual override preserved on active bait
---------------------------------------------------------------------------------------------------
do
	local _, it = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 10000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 1 },
	})
	-- Click Match Ask #1
	tab.sellShieldOverrideBtn:Click("LeftButton")
	check(it.shieldBypassed == true and of.ComputeSellUnitPrice(it) == 10000
		and tab.sellPriceGBox:GetText() == "1" and tab.sellPriceSBox:GetText() == "0" and tab.sellPriceCBox:GetText() == "0"
		and stripColors(tab.sellPriceSrcFs:GetText()) == "Ask #1"
		and stripColors(tab.sellShieldOverrideBtn:GetText()) == "Re-enable",
		"T5: Clicking 'Match Ask #1' sets shieldBypassed=true, boxes=1g0s0c, pill='Ask #1', btn='Re-enable'")
	-- Click Re-enable
	tab.sellShieldOverrideBtn:Click("LeftButton")
	check(it.shieldBypassed == false and of.ComputeSellUnitPrice(it) == 100000
		and stripColors(tab.sellPriceSrcFs:GetText()) == "Bait Skip",
		"T5: Clicking 'Re-enable' restores shieldBypassed=false and snaps back to 100000")
	-- Bypass again, then RefreshSellSearch with new 50s bait -> shield re-arms!
	tab.sellShieldOverrideBtn:Click("LeftButton")
	check(it.shieldBypassed == true, "T5: Re-bypassed before RefreshSellSearch")
	mockCommLadder[91001] = {
		{ unitPrice = 5000,   quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Bait2" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 1 },
	}
	of.RefreshSellSearch("refresh")
	ms.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 91001)
	tab.Render()
	check(it.shieldBypassed == false and of.ComputeSellUnitPrice(it) == 100000,
		"T5: RefreshSellSearch resets shieldBypassed=false and re-arms shield on new 50s bait")

	-- Active manual non-listing override (10g 50s) is NOT silently clobbered onto bait on Refresh
	of.SetSellItemPrice(1, 105000, nil)
	of.RefreshSellSearch("refresh")
	check(it.customPrice == 105000,
		"T5b: RefreshSellSearch does NOT silently clobber active manual override onto bait (got " .. tostring(it.customPrice) .. ")")
end

---------------------------------------------------------------------------------------------------
-- T6: Huge-stack lowball wall (200u @ 2g vs 10g body -> real crash, NOT thin bait)
---------------------------------------------------------------------------------------------------
do
	local _, it = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 20000,  quantity = 200, numOwnerItems = 0, containsOwnerItem = false, owners = { "Whale" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 1 },
	})
	check(it.shieldState == "deep_lowball_wall" and it.shieldAnchorPrice == 20000
		and stripColors(tab.sellPriceSrcFs:GetText()) == "Mkt Drop"
		and tab.sellShieldOverrideBtn:IsShown() and stripColors(tab.sellShieldOverrideBtn:GetText()) == "Use Body",
		"T6: 200u @ 2g wall sets deep_lowball_wall, keeps anchor=20000, shows 'Mkt Drop' + 'Use Body'")
	tab.sellShieldOverrideBtn:Click("LeftButton")
	check(it.customPrice ~= nil and math.abs(it.customPrice - 100000) <= 500,
		"T6: Clicking 'Use Body' sets customPrice to normalized body (~100000, got " .. tostring(it.customPrice) .. ")")

	-- P1 #4 Regression: 1u @ 1g bait in front of 200u @ 2g deep wall stays lowball_wick anchored to 20000 (NOT 10000!)
	local _, itW = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 10000,  quantity = 1,   numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 20000,  quantity = 200, numOwnerItems = 0, containsOwnerItem = false, owners = { "Crash" },  totalNumberOfOwners = 3 },
		{ unitPrice = 100000, quantity = 20,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Normal" }, totalNumberOfOwners = 2 },
	})
	check(itW.shieldState == "lowball_wick" and itW.shieldAnchorPrice == 20000 and of.ComputeSellUnitPrice(itW) == 20000
		and tab.sellPricesRows[1]._bgMode == 5,
		"P1#4: 1u @ 1g bait ahead of 200u @ 2g wall stays lowball_wick anchored to 20000 (got "
		.. tostring(itW.shieldState) .. "/" .. tostring(itW.shieldAnchorPrice) .. "/" .. tostring(of.ComputeSellUnitPrice(itW)) .. ")")

	-- P1 #5 Regression: self_lowball 'Match Own' matches own 10000 (live_own) instead of undercutting rival to 99999!
	local _, itSelf = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	of.SetSellUndercutMode("1c")
	runCommScan(91001, {
		{ unitPrice = 10000,  quantity = 1,  numOwnerItems = 1, containsOwnerItem = true,  owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Rival" },  totalNumberOfOwners = 1 },
	})
	local pSelfBefore, srcSelfBefore = of.ComputeSellUnitPrice(itSelf)
	check(itSelf.shieldState == "self_lowball" and pSelfBefore == 99999 and srcSelfBefore == "shield_bait"
		and tab.sellShieldOverrideBtn:IsShown() and stripColors(tab.sellShieldOverrideBtn:GetText()) == "Match Own",
		"P1#5-pre: self_lowball anchors to rival 99999 with 'Match Own' button (got " .. tostring(pSelfBefore) .. "/" .. tostring(srcSelfBefore) .. ")")
	tab.sellShieldOverrideBtn:Click("LeftButton")
	local pSelfAfter, srcSelfAfter = of.ComputeSellUnitPrice(itSelf)
	local noticeSelf = stripColors(tab.noticeFs:GetText())
	check(pSelfAfter == 10000 and srcSelfAfter == "live_own"
		and noticeSelf:find("matching own listing", 1, true) ~= nil
		and stripColors(tab.sellShieldOverrideBtn:GetText()) == "Re-enable",
		"P1#5-post: Clicking 'Match Own' matches own 10000 ('live_own') with own-listing notice (got "
		.. tostring(pSelfAfter) .. "/" .. tostring(srcSelfAfter) .. " notice='" .. noticeSelf .. "')")
	of.SetSellUndercutMode("match")
end

---------------------------------------------------------------------------------------------------
-- T7: Solo 1-unit lowball bait (single-listing market)
---------------------------------------------------------------------------------------------------
do
	db.ahPrices[ECON][91001] = { price = 100000, qty = 20, at = NOW_TS - 300 }
	local _, it = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 10000, quantity = 1, numOwnerItems = 0, containsOwnerItem = false, owners = { "SoloBait" }, totalNumberOfOwners = 1 },
	})
	of.SetSellUndercutMode("1c")
	local p7 = of.ComputeSellUnitPrice(it)
	check(it.shieldState == "lowball_wick_solo" and it.shieldAnchorIsSynthetic == true
		and math.abs(p7 - 100000) <= 500 and p7 == it.shieldAnchorPrice,
		"T7: Solo 1u bait anchors to clean body without subtracting -1c (got " .. tostring(p7) .. ")")
	check(db.ahPrices[ECON][91001].price == 100000,
		"T7: ahPrices NOT poisoned by solo 1u bait (stayed 100000, got " .. tostring(db.ahPrices[ECON][91001].price) .. ")")
end

---------------------------------------------------------------------------------------------------
-- T8: Solo 1-unit high outlier spike (99g vs 5g body) -- no Sell cap, no ahPrices poisoning
---------------------------------------------------------------------------------------------------
do
	db.ahPrices[ECON][91008] = { price = 50000, qty = 10, at = NOW_TS - 300 }
	local _, it = setupSellItem(1, 91008, 5, true, 200, 0, nil, "Spiked Herb")
	runCommScan(91008, {
		{ unitPrice = 990000, quantity = 1, numOwnerItems = 0, containsOwnerItem = false, owners = { "Troll99g" }, totalNumberOfOwners = 1 },
	})
	local p8, src8 = of.ComputeSellUnitPrice(it)
	check(it.shieldState == "none" and p8 == 990000 and src8 == "live_ah"
		and stripColors(tab.sellPriceSrcFs:GetText()) == "Live AH",
		"T8: 1u @ 99g spike vs 5g body stays 'none', live 990000, 'Live AH' pill (got "
		.. tostring(it.shieldState) .. "/" .. tostring(p8) .. "/" .. tostring(src8) .. ")")
	of.SetSellUndercutMode("1c")
	check(of.ComputeSellUnitPrice(it) == 989999, "T8: -1c works on live 99g listing (989999)")
	of.SetSellUndercutMode("match")
	check(db.ahPrices[ECON][91008].price == 50000,
		"T8: ahPrices NOT poisoned with 990000 spike (stayed 50000, got " .. tostring(db.ahPrices[ECON][91008].price) .. ")")
	local wr8 = of.GetSellConfirmationWarning(it, { qty = 5, unitPrice = 50000 })
	check(wr8 == nil,
		"T8: Posting manually at real 5g body (50000c) triggers ZERO false low_price warning (got " .. tostring(wr8) .. ")")
end

---------------------------------------------------------------------------------------------------
-- T8-Pearl: Iridescent Pearl screenshot regression + all Rule buttons (Match / -1c / -1s / -1%)
---------------------------------------------------------------------------------------------------
do
	db.ahPrices[ECON][91022] = { price = 916, qty = 40, at = NOW_TS - 300 }
	local _, itP = setupSellItem(1, 91022, 5, true, 750, 7, nil, "Iridescent Pearl")
	runCommScan(91022, {
		{ unitPrice = 3536, quantity = 1,  numOwnerItems = 0,  containsOwnerItem = false, owners = { "S1" }, totalNumberOfOwners = 1 },
		{ unitPrice = 3539, quantity = 1,  numOwnerItems = 0,  containsOwnerItem = false, owners = { "S2" }, totalNumberOfOwners = 1 },
		{ unitPrice = 3540, quantity = 9,  numOwnerItems = 0,  containsOwnerItem = false, owners = { "S3", "S4" }, totalNumberOfOwners = 2 },
		{ unitPrice = 3548, quantity = 59, numOwnerItems = 32, containsOwnerItem = true,  owners = { "player", "S5" }, totalNumberOfOwners = 10 },
		{ unitPrice = 3549, quantity = 19, numOwnerItems = 5,  containsOwnerItem = true,  owners = { "player", "S6" }, totalNumberOfOwners = 5 },
	})
	check(itP.shieldState == "none" and itP.shieldIsThinHighOutlier == false
		and stripColors(tab.sellPriceSrcFs:GetText()) == "Live AH",
		"T8-Pearl: Iridescent Pearl stays 'none' with 'Live AH' pill (got "
		.. tostring(itP.shieldState) .. "/" .. stripColors(tab.sellPriceSrcFs:GetText()) .. ")")
	check(db.ahPrices[ECON][91022] and db.ahPrices[ECON][91022].price == 3536,
		"T8-Pearl: Deep real market updates ahPrices to 3536 (got "
		.. tostring(db.ahPrices[ECON][91022] and db.ahPrices[ECON][91022].price) .. ")")

	local ruleExpect = {
		{ key = "match", price = 3536, g = "0", s = "35", c = "36" },
		{ key = "1c",    price = 3535, g = "0", s = "35", c = "35" },
		{ key = "1s",    price = 3436, g = "0", s = "34", c = "36" },
		{ key = "pct",   price = 3500, g = "0", s = "35", c = "0"  },
	}
	for _, exp in ipairs(ruleExpect) do
		local clicked = false
		for _, ub in ipairs(tab.sellUcBtns or {}) do
			if ub._ucKey == exp.key then
				ub:Click("LeftButton")
				clicked = true
				break
			end
		end
		check(clicked == true, "T8-Pearl: rule button found for " .. exp.key)
		local pRule = of.ComputeSellUnitPrice(itP)
		check(pRule == exp.price
			and tab.sellPriceGBox:GetText() == exp.g
			and tab.sellPriceSBox:GetText() == exp.s
			and tab.sellPriceCBox:GetText() == exp.c,
			string.format("T8-Pearl: rule %s -> price=%s boxes=%sg%ss%sc (got %s / %sg%ss%sc)",
				exp.key, tostring(exp.price), exp.g, exp.s, exp.c,
				tostring(pRule), tab.sellPriceGBox:GetText(), tab.sellPriceSBox:GetText(), tab.sellPriceCBox:GetText()))
		if exp.key == "1c" then
			local sref = of.ResolveSellSuggestRef(itP, nil, ECON)
			check(sref and sref.suggestCopper == 3535,
				"T8-Pearl: ResolveSellSuggestRef returns 3535 under -1c (got " .. tostring(sref and sref.suggestCopper) .. ")")
		end
	end
	of.SetSellUndercutMode("match")
end

---------------------------------------------------------------------------------------------------
-- T9: Sandwich attack (1u @ 1g + 1u @ 99g, body = 5g) -- skips 1g bait, keeps live 99g, protects ahPrices
---------------------------------------------------------------------------------------------------
do
	db.ahPrices[ECON][91008] = { price = 50000, qty = 10, at = NOW_TS - 300 }
	local _, it = setupSellItem(1, 91008, 5, true, 200, 0, nil, "Spiked Herb")
	runCommScan(91008, {
		{ unitPrice = 10000,  quantity = 1, numOwnerItems = 0, containsOwnerItem = false, owners = { "SandA" }, totalNumberOfOwners = 1 },
		{ unitPrice = 990000, quantity = 1, numOwnerItems = 0, containsOwnerItem = false, owners = { "SandB" }, totalNumberOfOwners = 1 },
	})
	local p9 = of.ComputeSellUnitPrice(it)
	check(it.shieldState == "lowball_wick" and it.shieldAnchorPrice == 990000 and p9 == 990000
		and tab.sellPricesRows[1]._bgMode == 5,
		"T9: Sandwich attack (1g + 99g vs 5g body) skips 1g bait (bgMode==5) to live 990000 (got "
		.. tostring(it.shieldState) .. "/" .. tostring(p9) .. ")")
	of.SetSellUndercutMode("1c")
	check(of.ComputeSellUnitPrice(it) == 989999, "T9: -1c works on shielded live Ask #2 (989999)")
	of.SetSellUndercutMode("match")
	check(db.ahPrices[ECON][91008].price == 50000,
		"T9: ahPrices NOT poisoned by sandwich high outlier (stayed 50000, got " .. tostring(db.ahPrices[ECON][91008].price) .. ")")
	check(it.priceThreshold ~= nil and math.abs(it.priceThreshold - 19000) <= 100,
		"P2#3b: sandwich high outlier computes priceThreshold (~19000) from bodyPrice=50000, NOT 7000 from Row 1 bait (got " .. tostring(it.priceThreshold) .. ")")
end

---------------------------------------------------------------------------------------------------
-- T10: 2-listing ambiguity (real Ask #1 vs troll Ask #2, with and without body)
---------------------------------------------------------------------------------------------------
do
	-- (a) body = 1g 20s confirms 1g is real -> state == "none", anchor = 10000
	local _, itA = setupSellItem(1, 91010, 1, false, 200, 2, nil, "Normal Sword")
	local key10 = { itemID = 91010, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	runItemScan(key10, {
		{ auctionID = 101, itemKey = { itemID = 91010, itemLevel = 60, itemSuffix = 0 }, buyoutAmount = 10000,  quantity = 1, containsOwnerItem = false, owners = { "Real" }, totalNumberOfOwners = 1 },
		{ auctionID = 102, itemKey = { itemID = 91010, itemLevel = 60, itemSuffix = 0 }, buyoutAmount = 100000, quantity = 1, containsOwnerItem = false, owners = { "Troll" }, totalNumberOfOwners = 1 },
	})
	check(itA.shieldState == "none" and itA.shieldAnchorPrice == 10000,
		"T10a: Body (1g 20s) confirms 1g Ask #1 is real (state='none', anchor=10000)")

	-- (b) no body history (91099), 2-listing spread 1g vs 10g -> thin_spread_info, stays at 10000
	local _, itB = setupSellItem(1, 91099, 1, false, 200, 2, nil, "Rare Unknown Blade")
	local key99 = { itemID = 91099, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	runItemScan(key99, {
		{ auctionID = 103, itemKey = { itemID = 91099, itemLevel = 60, itemSuffix = 0 }, buyoutAmount = 10000,  quantity = 1, containsOwnerItem = false, owners = { "Seller1" }, totalNumberOfOwners = 1 },
		{ auctionID = 104, itemKey = { itemID = 91099, itemLevel = 60, itemSuffix = 0 }, buyoutAmount = 100000, quantity = 1, containsOwnerItem = false, owners = { "Seller2" }, totalNumberOfOwners = 1 },
	})
	check(itB.shieldState == "thin_spread_info" and itB.shieldAnchorPrice == 10000,
		"T10b: No history & no Ask #2 cluster returns thin_spread_info and keeps anchor=10000 (got "
		.. tostring(itB.shieldState) .. "/" .. tostring(itB.shieldAnchorPrice) .. ")")
end

---------------------------------------------------------------------------------------------------
-- T11: Random-suffix BoE isolation, merged equip seller count, & bid-only protection
---------------------------------------------------------------------------------------------------
do
	-- (a) Random-suffix BoE 91011 (suffix 123) has base-ID snapshot 10g -> ignored!
	-- Variant listings: 1u @ 1g bait, 2 distinct sellers @ 3g -> merged row preserves totalNumberOfOwners=2 & cluster skips 1g -> 30000!
	local sufLink = "|cff1eff00|Hitem:91011::::::123:0:60:::::::|h[Green Blade of the Tiger]|h|r"
	local _, itA = setupSellItem(1, 91011, 1, false, 500, 2, sufLink, "Green Blade of the Tiger")
	-- Before scan: ComputeSellUnitPrice must NOT pull base-ID 10g snapshot (100000)!
	local prePrice, preSrc = of.ComputeSellUnitPrice(itA)
	check(prePrice ~= 100000 and preSrc == "vendor_fallback",
		"T11a-pre: Random-suffix BoE skips base-ID GetCanonicalItemPrice(100000), got " .. tostring(prePrice) .. "/" .. tostring(preSrc))

	local key11 = { itemID = 91011, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	runItemScan(key11, {
		{ auctionID = 111, itemKey = { itemID = 91011, itemLevel = 60, itemSuffix = 123 }, itemLink = sufLink, buyoutAmount = 10000, quantity = 1, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ auctionID = 112, itemKey = { itemID = 91011, itemLevel = 60, itemSuffix = 123 }, itemLink = sufLink, buyoutAmount = 30000, quantity = 1, containsOwnerItem = false, owners = { "SellerA" }, totalNumberOfOwners = 1 },
		{ auctionID = 113, itemKey = { itemID = 91011, itemLevel = 60, itemSuffix = 123 }, itemLink = sufLink, buyoutAmount = 30000, quantity = 1, containsOwnerItem = false, owners = { "SellerB" }, totalNumberOfOwners = 1 },
	})
	local mergedRow2 = itA.currentListings and itA.currentListings[2]
	check(mergedRow2 and mergedRow2.quantity == 2 and mergedRow2.auctionCount == 2 and mergedRow2.totalNumberOfOwners == 2,
		"T11a-merge: Merged equal-priced equipment row preserves distinct sellers (qty=2, auctionCount=2, totalNumberOfOwners=2)")
	check(itA.shieldState == "lowball_wick" and itA.shieldAnchorPrice == 30000 and of.ComputeSellUnitPrice(itA) == 30000,
		"T11a: Random-suffix BoE ignores base-ID 10g snapshot & 2u @ 3g cluster skips 1g bait -> 30000 (got "
		.. tostring(itA.shieldState) .. "/" .. tostring(itA.shieldAnchorPrice) .. ")")

	-- (b) Bid-only 1s (100c) listing, no buyouts -> bid_only, Buyout NOT auto-filled with 100c!
	local _, itB = setupSellItem(1, 91098, 1, false, 200, 2, nil, "Bid Only Axe")
	local key98 = { itemID = 91098, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	runItemScan(key98, {
		{ auctionID = 114, itemKey = { itemID = 91098, itemLevel = 60, itemSuffix = 0 }, buyoutAmount = 0, bidAmount = 100, minBid = 100, quantity = 1, containsOwnerItem = false, owners = { "Bidder" }, totalNumberOfOwners = 1 },
	})
	local boB = of.ComputeSellUnitPrice(itB)
	check(itB.shieldState == "bid_only" and boB == 0 and itB.liveUnit == nil,
		"T11b: Bid-only 1s listing sets shieldState='bid_only' and does NOT auto-fill 100c into Buyout (got " .. tostring(boB) .. ")")
end

---------------------------------------------------------------------------------------------------
-- T12: Own auctions, own alts & mixed commodity tiers
---------------------------------------------------------------------------------------------------
do
	-- (a) Own 5u @ 2g 80s, rival 20u @ 2g 90s -> live_own (28000)
	local _, itA = setupSellItem(1, 91001, 5, true, 200, 0, nil, "Dreamfoil Flask")
	of.SetSellUndercutMode("1c")
	runCommScan(91001, {
		{ unitPrice = 28000, quantity = 5,  numOwnerItems = 5, containsOwnerItem = true,  owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 29000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Rival" },  totalNumberOfOwners = 1 },
	})
	local pA, srcA = of.ComputeSellUnitPrice(itA)
	check(pA == 28000 and srcA == "live_own", "T12a: Own top listing returns 28000 ('live_own')")

	-- (b) Own alt 10u @ 10g, rival 10u @ 10g 50s -> alt excluded from competitor undercut!
	local origBuildAlt = ns.AHChrome and ns.AHChrome.BuildOwnAltSet
	local origIsAlt = ns.AHChrome and ns.AHChrome.IsOwnAltOwner
	if ns.AHChrome then
		ns.AHChrome.BuildOwnAltSet = function() return { altbanker = true } end
		ns.AHChrome.IsOwnAltOwner = function(name) return tostring(name or ""):lower() == "altbanker" end
	end
	local _, itB = setupSellItem(1, 91001, 5, true, 200, 0, nil, "Dreamfoil Flask")
	of.SetSellUndercutMode("1c")
	runCommScan(91001, {
		{ unitPrice = 100000, quantity = 10, numOwnerItems = 0, containsOwnerItem = false, owners = { "AltBanker" }, totalNumberOfOwners = 1 },
		{ unitPrice = 105000, quantity = 10, numOwnerItems = 0, containsOwnerItem = false, owners = { "Stranger" },  totalNumberOfOwners = 1 },
	})
	local pB, srcB = of.ComputeSellUnitPrice(itB)
	check(pB == 100000 and srcB == "live_own",
		"T12b: Own alt at Ask #1 is NOT undercut under -1c rule (returns 100000 'live_own', got " .. tostring(pB) .. "/" .. tostring(srcB) .. ")")
	if ns.AHChrome then
		ns.AHChrome.BuildOwnAltSet = origBuildAlt
		ns.AHChrome.IsOwnAltOwner = origIsAlt
	end

	-- (c) Mixed tier (5 own + 45 rival @ 10g), bait 1u @ 1g -> compQty=45, bait skipped to 100000
	local _, itC = setupSellItem(1, 91001, 5, true, 200, 0, nil, "Dreamfoil Flask")
	of.SetSellUndercutMode("match")
	runCommScan(91001, {
		{ unitPrice = 10000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 50, numOwnerItems = 5, containsOwnerItem = true,  owners = { "Rival1", "player" }, totalNumberOfOwners = 2 },
	})
	check(itC.shieldState == "lowball_wick" and itC.shieldAsk2Qty == 45 and of.ComputeSellUnitPrice(itC) == 100000,
		"T12c: Mixed tier preserves compQty=45 and skips 1u bait to 100000 (got ask2Qty=" .. tostring(itC.shieldAsk2Qty) .. ")")
end

---------------------------------------------------------------------------------------------------
-- T13: Break-Even floor guard, undercut-step clamp & shared-basis BoE handling
---------------------------------------------------------------------------------------------------
do
	-- (a) cost = 9g 50s (95000 -> BE = 100000), Ask #2 = 100000, rule -1% -> clamped to BE = 100000!
	mockCostBasis[91001] = { unitCost = 95000, kind = "buy_basis" }
	local _, itA = setupSellItem(1, 91001, 5, true, 200, 0, nil, "Dreamfoil Flask")
	of.SetSellUndercutMode("pct")
	runCommScan(91001, {
		{ unitPrice = 10000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 1 },
	})
	local pA = of.ComputeSellUnitPrice(itA)
	check(pA == 100000,
		"T13a: -1% undercut (99000) off break-even Ask #2 (100000) clamped up to BE=100000 (got " .. tostring(pA) .. ")")

	-- (b) cost = 8g (80000 -> BE = 84211), real deep market 6g x 50u -> Spacebar disabled, PostSellItem returns below_breakeven, Post btn = 'Confirm Loss Post'
	mockCostBasis[91001] = { unitCost = 80000, kind = "buy_basis" }
	local slB, itB = setupSellItem(1, 91001, 5, true, 200, 0, nil, "Dreamfoil Flask")
	of.SetSellUndercutMode("match")
	runCommScan(91001, {
		{ unitPrice = 60000, quantity = 50, numOwnerItems = 0, containsOwnerItem = false, owners = { "Crash" }, totalNumberOfOwners = 3 },
	})
	check(overrideBindings["SPACE"] == nil,
		"T13b: Spacebar auto-post binding is DISABLED when active sell price is below Break-Even")
	local okLoss, errLoss, whyLoss = of.PostSellItem(1)
	tab.Render()
	local paLoss = of.GetSellPrimaryAction()
	check(okLoss == false and errLoss == "confirm_low_price" and whyLoss == "below_breakeven",
		"T13b: PostSellItem blocks below-BE sale with ('confirm_low_price', 'below_breakeven'), got "
		.. tostring(errLoss) .. "/" .. tostring(whyLoss))
	check(paLoss and paLoss.label == "Confirm Loss Post" and stripColors(tab.postBtn:GetText()) == "Confirm Loss Post",
		"T13b: Post button morphs to amber 'Confirm Loss Post' (got '" .. tostring(paLoss and paLoss.label) .. "')")
	of.CancelPendingSellPost("clear")

	-- (c) Shared-basis multi-suffix BoE shows red warning in sellCostRow WITHOUT hard below_breakeven block!
	mockCostBasis[91011] = { unitCost = 80000, kind = "buy_basis" }
	local sufLink = "|cff1eff00|Hitem:91011::::::123:0:60:::::::|h[Green Blade of the Tiger]|h|r"
	local _, itC = setupSellItem(1, 91011, 1, false, 500, 2, sufLink, "Green Blade of the Tiger")
	of.SetSellItemPrice(1, 60000, 0)
	tab.Render()
	local wrShared = of.GetSellConfirmationWarning(itC, { qty = 1, unitPrice = 60000, duration = 2 })
	check(tab.sellCostRow._isBelowCost == true and tab.sellCostRow._isSharedBasis == true and wrShared ~= "below_breakeven",
		"T13c: Shared-basis BoE shows red cost warning without hard below_breakeven block (wr=" .. tostring(wrShared) .. ")")
	mockCostBasis[91001] = nil
	mockCostBasis[91011] = nil
end

---------------------------------------------------------------------------------------------------
-- T14: totalQty <= 4 threshold, non-commodity threshold, high_deposit_24h fix, Safe Cap, & sellDepRow tooltip
---------------------------------------------------------------------------------------------------
do
	-- (a) totalQty = 4 (1u @ 1g, 3u @ 10g) -> priceThreshold = 34000 (from Ask #2, NOT 7000 from Row 1!)
	local _, itA = setupSellItem(1, 91001, 2, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 10000,  quantity = 1, numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 3, numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 2 },
	})
	check(itA.priceThreshold ~= nil and math.abs(itA.priceThreshold - 34000) < 1,
		"T14a: totalQty=4 computes priceThreshold=34000 from clean Ask #2 (NOT 7000 from Row 1), got " .. tostring(itA.priceThreshold))

	-- Non-commodity priceThreshold is populated (was nil for 100% of non-commodities!)
	local _, itEq = setupSellItem(1, 91010, 1, false, 500, 2, nil, "Normal Sword")
	runItemScan({ itemID = 91010, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, {
		{ auctionID = 141, itemKey = { itemID = 91010, itemLevel = 60, itemSuffix = 0 }, buyoutAmount = 12000, quantity = 1, containsOwnerItem = false, owners = { "S1" }, totalNumberOfOwners = 1 },
	})
	check(itEq.priceThreshold == 6000,
		"T14a-equip: Non-commodity priceThreshold populated at 50% body (6000c, got " .. tostring(itEq.priceThreshold) .. ")")

	-- (b) Strict Gate Severity Order (P1 #2) + 24h equip estProfit <= 0 fix:
	--     below_vendor -> low_price -> below_breakeven -> high_deposit_24h
	local _, itDep = setupSellItem(1, 91097, 1, false, 3334, 4, nil, "Heavy Plate Greaves")
	-- vendorSell=3334 -> 24h deposit = floor(3334 * 0.60 + 0.5) = 2000c; unitPrice=30000 -> net=28500
	-- (b1) Shared-basis (or zero estProfit=0) 24h equip with estProfit <= 0 still triggers high_deposit_24h!
	local wr24Shared, wm24Shared = of.GetSellConfirmationWarning(itDep, {
		qty = 1, unitPrice = 30000, duration = 3, costRef = { unitCost = 33500, isSharedBasis = true },
	})
	check(wr24Shared == "high_deposit_24h" and type(wm24Shared) == "string" and wm24Shared:find("High 24h equipment deposit", 1, true) ~= nil,
		"T14b-1: 24h equip with estProfit=-5000 (shared basis) triggers high_deposit_24h (got " .. tostring(wr24Shared) .. ")")
	local wr24Zero = of.GetSellConfirmationWarning(itDep, {
		qty = 1, unitPrice = 30000, duration = 3, costRef = { unitCost = 28500 },
	})
	check(wr24Zero == "high_deposit_24h",
		"T14b-2: 24h equip with estProfit==0 still triggers high_deposit_24h (got " .. tostring(wr24Zero) .. ")")
	-- (b2) P1 #2: Non-shared 24h equip sold below cost fires below_breakeven BEFORE high_deposit_24h!
	local wr24BE = of.GetSellConfirmationWarning(itDep, {
		qty = 1, unitPrice = 30000, duration = 3, costRef = { unitCost = 33500, isSharedBasis = false },
	})
	check(wr24BE == "below_breakeven",
		"P1#2a: 24h equip sold below cost fires below_breakeven BEFORE high_deposit_24h (got " .. tostring(wr24BE) .. ")")
	-- (b3) P1 #2: 24h equip fat-fingered below priceThreshold fires low_price BEFORE high_deposit_24h!
	itDep.priceThreshold = 2500000
	mockVendorSell[91097] = 30000 -- 24h dep = 18000 > 0.35 * 47500 (16625)
	local wr24LP = of.GetSellConfirmationWarning(itDep, {
		qty = 1, unitPrice = 50000, duration = 3, costRef = { unitCost = 0, kind = "loot" },
	})
	check(wr24LP == "low_price",
		"P1#2b: 24h equip fat-finger below priceThreshold fires low_price BEFORE high_deposit_24h (got " .. tostring(wr24LP) .. ")")
	itDep.priceThreshold = nil
	mockVendorSell[91097] = 3334

	-- (c) Dynamic sellDepRow hover tooltip shows 2h/8h/24h deposits + Max Relists Before Loss
	mockCostBasis[91097] = { unitCost = 20000, kind = "buy_basis" }
	of.SetSellItemPrice(1, 40000, 0)
	of.SetSellDuration(2)
	tab._costRefCache = nil
	tab.Render()
	tooltipLines = {}
	local depEnter = tab.sellDepRow:GetScript("OnEnter")
	if depEnter then depEnter(tab.sellDepRow) end
	local joinedDepTip = table.concat(tooltipLines, "\n")
	check(joinedDepTip:find("2h / 8h / 24h Deposit", 1, true) ~= nil
		and joinedDepTip:find("Max Relists Before Loss", 1, true) ~= nil,
		"T14c: sellDepRow dynamic tooltip shows 2h/8h/24h deposits and Max Relists Before Loss")
	mockCostBasis[91097] = nil

	-- (d) recordOrderBookLots anti-poisoning:
	--     (1) 1u @ 1g bait ahead of 20u @ 10g writes 100000 (clean Ask #2) to ahPrices!
	--     (2) Solo 1u @ 99g upward spike skips overwriting clean ahPrices (stays 100000)!
	of.ClearSellQueue()
	if ns.AHChannel and type(ns.AHChannel.Clear) == "function" then ns.AHChannel.Clear() end
	db.ahPrices[ECON][91001] = nil
	simMono = simMono + 2
	mockCommLadder[91001] = {
		{ unitPrice = 10000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "Market" }, totalNumberOfOwners = 2 },
	}
	ms.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 91001)
	check(db.ahPrices[ECON][91001] and db.ahPrices[ECON][91001].price == 100000,
		"T14d-1: recordOrderBookLots writes clean Ask #2 (100000) instead of 1u lowball bait (10000), got "
		.. tostring(db.ahPrices[ECON][91001] and db.ahPrices[ECON][91001].price))

	simMono = simMono + 2
	mockCommLadder[91001] = {
		{ unitPrice = 990000, quantity = 1, numOwnerItems = 0, containsOwnerItem = false, owners = { "Spiker" }, totalNumberOfOwners = 1 },
	}
	ms.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 91001)
	check(db.ahPrices[ECON][91001] and db.ahPrices[ECON][91001].price == 100000,
		"T14d-2: recordOrderBookLots skips overwriting ahPrices on solo 1u upward spike (990000), kept "
		.. tostring(db.ahPrices[ECON][91001] and db.ahPrices[ECON][91001].price))

	-- (3) P2 #2 Regression: Skinning Knife (91017, body=97c) with 2u @ 97c + 29u @ 99999c storage wall keeps 97c!
	db.ahPrices[ECON][91017] = nil
	simMono = simMono + 2
	mockCommLadder[91017] = {
		{ unitPrice = 97,    quantity = 2,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Vendor1" }, totalNumberOfOwners = 1 },
		{ unitPrice = 99999, quantity = 29, numOwnerItems = 0, containsOwnerItem = false, owners = { "Banker" },  totalNumberOfOwners = 1 },
	}
	ms.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 91017)
	check(db.ahPrices[ECON][91017] and db.ahPrices[ECON][91017].price == 97,
		"P2#2: recordOrderBookLots passes refHistC=97c so 29u @ 99999c bank-storage wall does NOT hijack ahPrices (got "
		.. tostring(db.ahPrices[ECON][91017] and db.ahPrices[ECON][91017].price) .. ")")

	-- Direct check of UI_AHSellTab.lua copy replacement ("M5 Cap" -> "Safe Cap")
	local fhSell = assert(io.open(addonDir .. "UI_AHSellTab.lua", "r"))
	local sellSrc = fhSell:read("*a")
	fhSell:close()
	check(sellSrc:find("M5 Cap", 1, true) == nil and sellSrc:find("Safe Cap", 1, true) ~= nil,
		"T14d-3: UI_AHSellTab.lua replaced internal 'M5 Cap' copy with 'Safe Cap'")
end

---------------------------------------------------------------------------------------------------
-- AHCancelEngine V8 Tests (Anti-1u-Grief, Below-Cost Hold, Deposit-ROI Hold, & Sell Tab Undercut Cue)
---------------------------------------------------------------------------------------------------
do
	local function resetCancelAndScan(owned, commMap, itemMap)
		of.ClearSellQueue()
		mockOwned = owned or {}
		mockCommLadder = commMap or {}
		mockItemLadder = itemMap or {}
		cancelAuctionCalls = {}
		if cancelEng.OnAuctionHouseShow then cancelEng.OnAuctionHouseShow() end
		cancelEng.HandleEvent("OWNED_AUCTIONS_UPDATED")
		local okSt, errSt = cancelEng.StartScan()
		check(okSt == true, "V8 StartScan failed: " .. tostring(errSt))
		local guard = 0
		while cancelEng.GetState().scanning and guard < 20 do
			guard = guard + 1
			local q = cancelEng.GetState().activeQuery
			if q and q.isCommodity then
				cancelEng.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", q.itemID)
			elseif q then
				cancelEng.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", q.queryKey)
			end
		end
		return cancelEng.GetState()
	end

	-- V8-1: 1u LIFO match & 1u -1c grief on 20x Flask of Supreme Power (dep8h=2g, dep24h=6g) -> hold_micro_grief, CancelNext refuses!
	itemMeta[92001] = { name = "Flask of Supreme Power", quality = 1, itemLevel = 60, classID = 0, maxStack = 20, vendorSell = 5000, isCommodity = true }
	mockVendorSell[92001] = 5000 -- 20x @ 8h = 2g (20000c), 24h = 6g (60000c)
	mockCostBasis[92001] = false
	local st1 = resetCancelAndScan(
		{
			{ auctionID = 92101, itemKey = { itemID = 92001 }, quantity = 20, buyoutAmount = 200000, status = 0, timeLeftSeconds = 28000 },
			{ auctionID = 92102, itemKey = { itemID = 92001 }, quantity = 20, buyoutAmount = 200000, status = 0, timeLeftSeconds = 80000 },
		},
		{
			[92001] = {
				{ unitPrice = 199999, quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Griefer" }, totalNumberOfOwners = 1 },
				{ unitPrice = 200000, quantity = 40, numOwnerItems = 40, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
			},
		}
	)
	check(st1.rowsByAuctionID[92101].status == "hold_micro_grief"
		and st1.rowsByAuctionID[92101].isActionable == false
		and #st1.undercutQueue == 0,
		"V8-1: 1u -1c grief ahead of 20-stack Flasks held as 'hold_micro_grief' (excluded from undercutQueue, got "
		.. tostring(st1.rowsByAuctionID[92101].status) .. ")")
	local okCN1, errCN1 = cancelEng.CancelNext()
	check(okCN1 == false and errCN1 == "queue_empty",
		"V8-1: CancelNext refuses to burn 2g-6g deposits chasing 1u troll unit")
	-- P1 #3b/c Regression: Safe filter includes hold_* rows, group safeCount matches, Cancel Tab renders 'Hold' (not '?')!
	cancelEng.SetFilter("safe")
	local stSafe = cancelEng.GetState()
	local grp92001 = stSafe.itemGroupByID and stSafe.itemGroupByID[92001]
	check(#stSafe.filteredRows == 2 and grp92001 and grp92001.safeCount == 2,
		"P1#3b: Safe filter & group safeCount include V8 hold_* rows (filtered=" .. tostring(#stSafe.filteredRows)
		.. ", grpSafe=" .. tostring(grp92001 and grp92001.safeCount) .. ")")
	if ns.AHCancelTab and ns.AHCancelTab._h and type(ns.AHCancelTab._h.getOverviewUndercutTag) == "function" then
		local holdLbl = ns.AHCancelTab._h.getOverviewUndercutTag(st1.rowsByAuctionID[92101], false)
		check(holdLbl == "Hold",
			"P1#3c: UI_AHCancelTab renders 'Hold' badge for hold_micro_grief (got '" .. tostring(holdLbl) .. "')")
	end
	cancelEng.SetFilter("all")

	-- V8-2: Below-cost hold floor (10u rival at 19g when costBasis = 19g 50s -> net 18g 05s < 19g 50s)
	mockCostBasis[92001] = { unitCost = 195000, kind = "buy_basis" }
	local st2 = resetCancelAndScan(
		{
			{ auctionID = 92103, itemKey = { itemID = 92001 }, quantity = 20, buyoutAmount = 210000, status = 0, timeLeftSeconds = 28000 },
		},
		{
			[92001] = {
				{ unitPrice = 190000, quantity = 10, numOwnerItems = 0, containsOwnerItem = false, owners = { "Dumper" }, totalNumberOfOwners = 1 },
				{ unitPrice = 210000, quantity = 20, numOwnerItems = 20, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
			},
		}
	)
	check(st2.rowsByAuctionID[92103].status == "hold_below_cost"
		and st2.rowsByAuctionID[92103].statusLabel == "Below Cost - Hold"
		and #st2.undercutQueue == 0,
		"V8-2: Undercut pushing net below cost basis held as 'Below Cost - Hold' (got "
		.. tostring(st2.rowsByAuctionID[92103].status) .. ")")

	-- V8-3: Deposit-ROI hold floor (20x Flasks 24h dep = 6g, remaining profit = 6g 20s < 2.0 * 6g)
	mockCostBasis[92001] = { unitCost = 185000, kind = "buy_basis" }
	local st3 = resetCancelAndScan(
		{
			{ auctionID = 92104, itemKey = { itemID = 92001 }, quantity = 20, buyoutAmount = 210000, status = 0, timeLeftSeconds = 80000 },
		},
		{
			[92001] = {
				{ unitPrice = 198000, quantity = 10, numOwnerItems = 0, containsOwnerItem = false, owners = { "Rival" }, totalNumberOfOwners = 1 },
				{ unitPrice = 210000, quantity = 20, numOwnerItems = 20, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
			},
		}
	)
	check(st3.rowsByAuctionID[92104].status == "hold_deposit_roi"
		and st3.rowsByAuctionID[92104].statusLabel == "High Dep - Hold"
		and #st3.undercutQueue == 0,
		"V8-3: Remaining profit < 2x relist deposit held as 'High Dep - Hold' (got "
		.. tostring(st3.rowsByAuctionID[92104].status) .. ")")

	-- V8-4: Non-commodity 1u -1c grief held vs real -2g undercut triggers CancelNext
	itemMeta[92002] = { name = "Runic Leather Pants", quality = 2, itemLevel = 58, classID = 4, maxStack = 1, vendorSell = 20885, isCommodity = false }
	mockVendorSell[92002] = 20885
	mockCostBasis[92002] = false
	local key92002 = { itemID = 92002, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	local st4a = resetCancelAndScan(
		{
			{ auctionID = 92201, itemKey = { itemID = 92002, itemLevel = 58, itemSuffix = 0 }, quantity = 1, buyoutAmount = 500000, status = 0, timeLeftSeconds = 28000 },
		},
		nil,
		{
			[makeItemKeySig(key92002)] = {
				{ auctionID = 92299, itemKey = { itemID = 92002, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 499999, quantity = 1, containsOwnerItem = false, owners = { "Grief1c" }, totalNumberOfOwners = 1 },
				{ auctionID = 92201, itemKey = { itemID = 92002, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 500000, quantity = 1, containsOwnerItem = true,  owners = { "player" },  totalNumberOfOwners = 1 },
			},
		}
	)
	check(st4a.rowsByAuctionID[92201].status == "hold_micro_grief" and #st4a.undercutQueue == 0,
		"V8-4a: 1u -1c micro-grief on high-vendor BoE held as hold_micro_grief")

	local st4b = resetCancelAndScan(
		{
			{ auctionID = 92201, itemKey = { itemID = 92002, itemLevel = 58, itemSuffix = 0 }, quantity = 1, buyoutAmount = 500000, status = 0, timeLeftSeconds = 28000 },
		},
		nil,
		{
			[makeItemKeySig(key92002)] = {
				{ auctionID = 92298, itemKey = { itemID = 92002, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 480000, quantity = 1, containsOwnerItem = false, owners = { "RealRival" }, totalNumberOfOwners = 1 },
				{ auctionID = 92201, itemKey = { itemID = 92002, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 500000, quantity = 1, containsOwnerItem = true,  owners = { "player" },    totalNumberOfOwners = 1 },
			},
		}
	)
	check(st4b.rowsByAuctionID[92201].status == "undercut" and #st4b.undercutQueue == 1,
		"V8-4b: Real -2g BoE undercut still triggers undercut & enters undercutQueue")

	-- P1 #3a Regression: Random-suffix BoE ('of the Boar', suffix=42) NOT false-locked by base-ID cost basis (30g)!
	itemMeta[92003] = { name = "Simple Kilt of the Boar", quality = 2, itemLevel = 30, classID = 4, maxStack = 1, vendorSell = 500, isCommodity = false }
	mockVendorSell[92003] = 500
	mockCostBasis[92003] = { unitCost = 300000, kind = "buy_basis" } -- 30g from 'of Shadow Wrath'
	local boarLink = "|cff1eff00|Hitem:92003::::::42:0:30:::::::|h[Simple Kilt of the Boar]|h|r"
	local key92003 = { itemID = 92003, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
	local st4c = resetCancelAndScan(
		{
			{ auctionID = 92301, itemKey = { itemID = 92003, itemLevel = 30, itemSuffix = 42 }, itemLink = boarLink, quantity = 1, buyoutAmount = 20000, status = 0, timeLeftSeconds = 28000 },
		},
		nil,
		{
			[makeItemKeySig(key92003)] = {
				{ auctionID = 92399, itemKey = { itemID = 92003, itemLevel = 30, itemSuffix = 42 }, itemLink = boarLink, buyoutAmount = 18000, quantity = 1, containsOwnerItem = false, owners = { "RivalBoar" }, totalNumberOfOwners = 1 },
				{ auctionID = 92301, itemKey = { itemID = 92003, itemLevel = 30, itemSuffix = 42 }, itemLink = boarLink, buyoutAmount = 20000, quantity = 1, containsOwnerItem = true,  owners = { "player" },    totalNumberOfOwners = 1 },
			},
		}
	)
	check(st4c.rowsByAuctionID[92301].status == "undercut" and #st4c.undercutQueue == 1,
		"P1#3a: Random-suffix BoE skips base-ID cost basis (30g) so 'of the Boar' stays 'undercut' (got "
		.. tostring(st4c.rowsByAuctionID[92301].status) .. ")")
	mockCostBasis[92003] = nil

	-- V8-5: Valid profitable multi-unit commodity undercut triggers CancelNext + UI_AHSellTab spotMetaFs '| Undercut' cue!
	mockCostBasis[92001] = { unitCost = 100000, kind = "buy_basis" }
	local st5 = resetCancelAndScan(
		{
			{ auctionID = 92105, itemKey = { itemID = 92001 }, quantity = 20, buyoutAmount = 210000, status = 0, timeLeftSeconds = 28000 },
		},
		{
			[92001] = {
				{ unitPrice = 190000, quantity = 10, numOwnerItems = 0, containsOwnerItem = false, owners = { "Rival" }, totalNumberOfOwners = 1 },
				{ unitPrice = 210000, quantity = 20, numOwnerItems = 20, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
			},
		}
	)
	check(st5.rowsByAuctionID[92105].status == "undercut" and #st5.undercutQueue == 1,
		"V8-5: Profitable multi-unit commodity undercut triggers undercut & CancelNext")
	-- Check Sell Tab spotMetaFs reflects AHCancelEngine undercut status!
	local _, itUc = setupSellItem(1, 92001, 5, true, 5000, 0, nil, "Flask of Supreme Power")
	runCommScan(92001, {
		{ unitPrice = 190000, quantity = 10, numOwnerItems = 0, containsOwnerItem = false, owners = { "Rival" }, totalNumberOfOwners = 1 },
	})
	local ucMeta = stripColors(tab.spotMetaFs:GetText())
	check(ucMeta:find("| Undercut", 1, true) ~= nil,
		"V8-5: UI_AHSellTab spotMetaFs displays '| Undercut' cue when AHCancelEngine reports active undercut (got '" .. ucMeta .. "')")
	local okCN5 = cancelEng.CancelNext()
	check(okCN5 == true and cancelAuctionCalls[#cancelAuctionCalls] == 92105,
		"V8-5: CancelNext dispatches CancelAuction for valid profitable undercut")
	mockCostBasis[92001] = nil
	mockCostBasis[92002] = nil
	mockOwned = {}
	cancelEng.HandleEvent("OWNED_AUCTIONS_UPDATED")
end

---------------------------------------------------------------------------------------------------
-- T15: Zero-Alloc GC Invariance (1,000 hot iterations) + Static Bytecode / Local / ASCII Audit
---------------------------------------------------------------------------------------------------
local hotGcDeltaKB = 0
local renderDeltaKB = 0
local renderNewFrames = 0
do
	local slGC, itGC = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	local gcLadder = {
		{ unitPrice = 10000,  quantity = 1,  numOwnerItems = 0, containsOwnerItem = false, owners = { "Baiter" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "SellerA", "SellerB" }, totalNumberOfOwners = 2 },
	}
	runCommScan(91001, gcLadder)
	local bodyOptsGC = { econKey = ECON, isRandomSuffixBoE = false }
	local shieldOptsGC = { isExclOwnFn = of.IsExclusivelyOwnRow }
	local themeSigGC = "D:" .. tostring(tab._c and tab._c.getSkinKey and tab._c.getSkinKey() or "default")

	-- Warmup
	for _ = 1, 20 do
		tab.Render()
		ns.Pricing.GetNormalizedBodyPrice(91001, bodyOptsGC)
		md.EvaluateSellListings(gcLadder, true, 21, 100000, shieldOptsGC)
		of.ComputeSellUnitPrice(itGC)
		of.IsSellItemBelowBreakEven(itGC)
		tab._h.updateShieldNotice(itGC, slGC, false, themeSigGC)
		tab._h.hasActiveUndercutForItem(itGC)
	end

	-- Strict +0.00 KB GC check on ALL Track C hot-path functions (1,000 iterations)
	collectgarbage("collect")
	collectgarbage("collect")
	collectgarbage("stop")
	local kb0 = collectgarbage("count")
	for _ = 1, 1000 do
		ns.Pricing.GetNormalizedBodyPrice(91001, bodyOptsGC)
		md.EvaluateSellListings(gcLadder, true, 21, 100000, shieldOptsGC)
		of.ComputeSellUnitPrice(itGC)
		of.IsSellItemBelowBreakEven(itGC)
		tab._h.updateShieldNotice(itGC, slGC, false, themeSigGC)
		tab._h.hasActiveUndercutForItem(itGC)
	end
	local kb1 = collectgarbage("count")
	collectgarbage("restart")
	hotGcDeltaKB = math.max(0, kb1 - kb0)
	check(hotGcDeltaKB <= 0.01,
		string.format("T15-hot: 1,000x Track C hot-path calls must be +0.00 KB GC (got %.6f KB)", hotGcDeltaKB))

	-- T15-render: 1,000x AHSellTab.Render() creates 0 new frames/regions and adds <= 0.5 KB vs unshielded baseline
	local origCreateFrame = _G.CreateFrame
	local newFrames = 0
	_G.CreateFrame = function(...)
		newFrames = newFrames + 1
		return origCreateFrame(...)
	end
	collectgarbage("collect")
	collectgarbage("collect")
	collectgarbage("stop")
	local s0 = collectgarbage("count")
	for _ = 1, 1000 do
		md.EvaluateSellListings(gcLadder, true, 21, 100000, shieldOptsGC)
		of.ComputeSellUnitPrice(itGC)
		tab.Render()
	end
	local s1 = collectgarbage("count")
	collectgarbage("restart")
	local shieldedRenderKB = math.max(0, s1 - s0)
	renderNewFrames = newFrames

	-- Equal-row-count unshielded baseline render (2 tiers, no shield trigger)
	local _, itBase = setupSellItem(1, 91001, 10, true, 200, 0, nil, "Dreamfoil Flask")
	runCommScan(91001, {
		{ unitPrice = 99000,  quantity = 10, numOwnerItems = 0, containsOwnerItem = false, owners = { "SellerA" }, totalNumberOfOwners = 1 },
		{ unitPrice = 100000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "SellerB" }, totalNumberOfOwners = 1 },
	})
	for _ = 1, 20 do tab.Render() end
	newFrames = 0
	collectgarbage("collect")
	collectgarbage("collect")
	collectgarbage("stop")
	local u0 = collectgarbage("count")
	for _ = 1, 1000 do
		of.ComputeSellUnitPrice(itBase)
		tab.Render()
	end
	local u1 = collectgarbage("count")
	collectgarbage("restart")
	_G.CreateFrame = origCreateFrame
	local baseRenderKB = math.max(0, u1 - u0)
	renderDeltaKB = math.max(0, shieldedRenderKB - baseRenderKB)
	check(renderNewFrames == 0 and newFrames == 0,
		string.format("T15-frames: 1,000x AHSellTab.Render() must create 0 new frames (got %d/%d)", renderNewFrames, newFrames))
	check(renderDeltaKB <= 0.5,
		string.format("T15-render: Shielded vs baseline 1,000x AHSellTab.Render() incremental GC must be <= 0.5 KB (got %.4f KB; shielded=%.2f base=%.2f)",
			renderDeltaKB, shieldedRenderKB, baseRenderKB))
end

-- Static Lua 5.1 bytecode & ASCII audit for all 4 owned production files (+ this test file)
local function auditLua51File(relPath, maxTopLocals, maxNonAscii)
	local fullPath = addonDir .. relPath
	local fh = assert(io.open(fullPath, "rb"))
	local src = fh:read("*a")
	fh:close()

	local nonAscii = 0
	for i = 1, #src do
		if src:byte(i) > 127 then nonAscii = nonAscii + 1 end
	end
	check(nonAscii <= (maxNonAscii or 0),
		string.format("%s non-ASCII bytes=%d exceeds baseline %d", relPath, nonAscii, maxNonAscii or 0))

	local chunk, loadErr = loadstring(src, "@" .. relPath)
	check(chunk ~= nil, relPath .. " failed to compile: " .. tostring(loadErr))
	local dump = string.dump(chunk)
	local pos = 13
	local intSize = dump:byte(8)
	local sizeT = dump:byte(9)
	local instrSize = dump:byte(10)
	local numSize = dump:byte(11)

	local function readU32()
		local b1, b2, b3, b4 = dump:byte(pos, pos + 3)
		pos = pos + 4
		return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
	end
	local function readSizeT()
		local v = 0
		for i = 0, sizeT - 1 do
			v = v + dump:byte(pos + i) * (256 ^ i)
		end
		pos = pos + sizeT
		return v
	end
	local function readStr()
		local len = readSizeT()
		if len == 0 then return "" end
		local s = dump:sub(pos, pos + len - 2)
		pos = pos + len
		return s
	end

	local setGlobals = 0
	local topLocals = 0
	local maxLocals = 0
	local maxUpvalues = 0
	local protoCount = 0

	local function parseProto(isTop)
		protoCount = protoCount + 1
		readStr()
		readU32() -- linedefined
		readU32() -- lastlinedefined
		local nups = dump:byte(pos); pos = pos + 1
		pos = pos + 1 -- numparams
		pos = pos + 1 -- is_vararg
		pos = pos + 1 -- maxstacksize
		if nups > maxUpvalues then maxUpvalues = nups end

		local nCode = readU32()
		for _ = 1, nCode do
			local ins = readU32()
			local op = ins % 64
			if op == 7 then -- OP_SETGLOBAL in Lua 5.1
				setGlobals = setGlobals + 1
			end
		end

		local nConst = readU32()
		for _ = 1, nConst do
			local ct = dump:byte(pos); pos = pos + 1
			if ct == 1 then
				pos = pos + 1
			elseif ct == 3 then
				pos = pos + numSize
			elseif ct == 4 then
				readStr()
			end
		end

		local nProtos = readU32()
		for _ = 1, nProtos do
			parseProto(false)
		end

		local nLines = readU32()
		pos = pos + nLines * intSize

		local nLocals = readU32()
		local liveStarts, liveEnds = {}, {}
		for idxL = 1, nLocals do
			readStr()
			local spc = readU32()
			local epc = readU32()
			liveStarts[idxL] = spc
			liveEnds[idxL] = epc
		end
		local peakLive = 0
		for idxA = 1, nLocals do
			local pc = liveStarts[idxA]
			local cnt = 0
			for idxB = 1, nLocals do
				if liveStarts[idxB] <= pc and pc < liveEnds[idxB] then
					cnt = cnt + 1
				end
			end
			if cnt > peakLive then peakLive = cnt end
		end
		if isTop then topLocals = peakLive end
		if peakLive > maxLocals then maxLocals = peakLive end

		local nUpNames = readU32()
		for _ = 1, nUpNames do
			readStr()
		end
	end

	parseProto(true)
	check(setGlobals == 0, relPath .. " must have OP_SETGLOBAL == 0 (got " .. tostring(setGlobals) .. ")")
	check(topLocals <= maxTopLocals,
		string.format("%s top-level locals=%d exceeds cap %d", relPath, topLocals, maxTopLocals))
	return topLocals, maxLocals, maxUpvalues, protoCount, setGlobals, nonAscii
end

local pTop, _, pUp, pPro = auditLua51File("Pricing.lua", 154, 186) -- +0 net top-level locals vs HEAD=154/200
local mTop, mMax, mUp, mPro = auditLua51File("MarketScan.lua", 45, 10) -- +0 net top-level locals vs HEAD=45/200
check(mMax <= 150, "MarketScan.lua maxActiveLocals=" .. tostring(mMax) .. " exceeds 150")
local uTop, _, uUp, uPro = auditLua51File("UI_AHSellTab.lua", 118, 0) -- +0 net top-level locals vs HEAD=118/200 (116 + addonName,ns) & pure ASCII!
local cTop, _, cUp, cPro = auditLua51File("AHCancelEngine.lua", 3, 0) -- +0 net top-level locals vs HEAD=3/200 & pure ASCII!
auditLua51File("UI_AHCancelTab.lua", 180, 0)
auditLua51File("tests/test_lowball_sell_shield.lua", 190, 0)

_G.GameTooltip = origGameTooltip

print(string.format(
	"LOWBALL_SELL_SHIELD_OK assertions=%d hotGcKB=%.6f renderDeltaKB=%.4f newFrames=%d | Pricing(top=%d,up=%d,p=%d) MarketScan(top=%d,up=%d,p=%d) UI_AHSellTab(top=%d,up=%d,p=%d) AHCancelEngine(top=%d,up=%d,p=%d)",
	testAssertions, hotGcDeltaKB, renderDeltaKB, renderNewFrames,
	pTop, pUp, pPro, mTop, mUp, mPro, uTop, uUp, uPro, cTop, cUp, cPro
))
