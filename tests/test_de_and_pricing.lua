local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, frames, hostEnv = dofile(S .. "host_fixture.lua")
local app = ns.app
local db = MerchantMasterDB
local MP = ns.MP

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

-- Helper to stub C_Item.GetItemInfo & market prices cleanly
local origCItem = _G.C_Item
local origGetItemInfo = _G.GetItemInfo
local origGetItemMarketPrice = ns.GetItemMarketPrice
local origGetFallbackMarketPrice = ns.GetFallbackMarketPrice

local stubItems = {
	-- Uncommon ilvl 12 armor (Strange Dust 80% 1-2, Lesser Magic Essence 20% 1-2)
	[90001] = { "Green Chest", nil, 2, 12, 7, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 100, 4, 1 },
	-- Uncommon ilvl 12 weapon (Strange Dust 20% 1-2, Lesser Magic Essence 80% 1-2)
	[90002] = { "Green Sword", nil, 2, 12, 7, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 1, 120, 2, 7 },
	-- Rare ilvl 58 armor (Large Brilliant Shard 99.5%, Nexus Crystal 0.5%)
	[90003] = { "Blue Helm", nil, 3, 58, 53, "Armor", "Plate", 1, "INVTYPE_HEAD", 1, 500, 4, 4 },
	-- Epic ilvl 62 weapon (Nexus Crystal 100% 1x)
	[90004] = { "Epic Staff", nil, 4, 62, 60, "Weapon", "Staff", 1, "INVTYPE_2HWEAPON", 1, 1000, 2, 10 },
	-- Fishing Pole (classID 2, subclassID 20) -> MUST be rejected
	[90005] = { "Green Pole", nil, 2, 20, 15, "Weapon", "Fishing Poles", 1, "INVTYPE_2HWEAPON", 1, 100, 2, 20 },
	-- Thrown weapon (classID 2, subclassID 16) -> MUST be rejected
	[90006] = { "Green Knife", nil, 2, 20, 15, "Weapon", "Thrown", 1, "INVTYPE_THROWN", 1, 100, 2, 16 },
	-- Trinket (INVTYPE_TRINKET) -> MUST be rejected
	[90007] = { "Green Trinket", nil, 2, 25, 20, "Armor", "Misc", 1, "INVTYPE_TRINKET", 1, 100, 4, 0 },
	-- Shirt (INVTYPE_BODY) -> MUST be rejected
	[90008] = { "Green Shirt", nil, 2, 20, 1, "Armor", "Cloth", 1, "INVTYPE_BODY", 1, 10, 4, 1 },
	-- Consumable (classID 0) -> MUST be rejected
	[90009] = { "Green Potion", nil, 2, 20, 15, "Consumable", "Potion", 5, "", 1, 20, 0, 1 },
	-- Common armor (quality 1) -> MUST be rejected
	[90010] = { "White Chest", nil, 1, 12, 7, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 50, 4, 1 },
-- Uncommon ilvl 24 weapon -> tests Classic/Forever Astral Essence bracket fix (10998, not 10939)
	[90011] = { "Astral Sword", nil, 2, 24, 19, "Weapon", "Sword", 1, "INVTYPE_WEAPON", 1, 200, 2, 7 },
	-- Blacklisted NonDisenchantable item (Worn Shortbow / Shirt id 38 -> Recruit's Shirt)
	[38] = { "Recruit's Shirt", nil, 2, 20, 15, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 1, 4, 1 },
}

_G.C_Item = {
	GetItemInfo = function(arg)
		local id = type(arg) == "number" and arg or (type(arg) == "string" and tonumber(arg:match("item:(%d+)")))
		local row = id and stubItems[id]
		if row then return unpack(row) end
		if origCItem and origCItem.GetItemInfo then return origCItem.GetItemInfo(arg) end
		return nil
	end,
	GetDetailedItemLevelInfo = function(link)
		if type(link) == "string" and link:find("90001:scaled", 1, true) then return 58 end
		return nil
	end,
}

local matPrices = {
	[10940] = 100,   -- Strange Dust = 1s
	[10938] = 500,   -- Lesser Magic Essence = 5s
	[10998] = 900,   -- Lesser Astral Essence = 9s
	[14344] = 40000, -- Large Brilliant Shard = 4g
	[20725] = 100000,-- Nexus Crystal = 10g
	[16204] = 5000,  -- Illusion Dust = 50s
	[16203] = 20000, -- Greater Eternal Essence = 2g
}
ns.GetItemMarketPrice = function(id)
	if matPrices[id] == false then return nil end
	if matPrices[id] ~= nil then
		return matPrices[id], "Live AH"
	end
	return origGetItemMarketPrice(id)
end
ns.GetFallbackMarketPrice = function(id)
	if matPrices[id] == false then return nil end
	if id == 20725 then return 100000, "Fallback" end
	return origGetFallbackMarketPrice(id)
end

ns.InvalidatePriceCache()

-- 1. DE profile eligibility & exclusions
local matsA, errA = ns.GetItemDEProfile(90001)
check(matsA ~= nil and errA == nil, "Uncommon armor ilvl 12 should resolve DE profile")
local matsW, errW = ns.GetItemDEProfile(90002)
check(matsW ~= nil and errW == nil, "Uncommon weapon ilvl 12 should resolve DE profile")
check(ns.GetItemDEProfile(90005) == nil, "Fishing pole must be ineligible for DE")
check(ns.GetItemDEProfile(90006) == nil, "Thrown weapon must be ineligible for DE")
check(ns.GetItemDEProfile(90007) == nil, "Trinket must be ineligible for DE")
check(ns.GetItemDEProfile(90008) == nil, "Shirt must be ineligible for DE")
check(ns.GetItemDEProfile(90009) == nil, "Consumable must be ineligible for DE")
check(ns.GetItemDEProfile(90010) == nil, "Common quality armor must be ineligible for DE")
local _, errUncached = ns.GetItemDEProfile(999999)
check(errUncached == "uncached", "Uncached item must return uncached and not be negative-cached")

-- 2. DE EV math & applyAHCut
-- Armor ilvl 12: 0.80 * 1.5 * 100 + 0.20 * 1.5 * 500 = 120 + 150 = 270 gross; 257 net (95%)
local netA, grossA = ns.GetItemDEValue(90001, nil, true)
check(grossA == 270, "Armor ilvl 12 DE gross should be 270, got " .. tostring(grossA))
check(netA == 257, "Armor ilvl 12 DE net (95%) should be 257, got " .. tostring(netA))
local netANoCut = ns.GetItemDEValue(90001, nil, false)
check(netANoCut == 270, "Armor ilvl 12 DE net (no cut) should be 270, got " .. tostring(netANoCut))

-- Weapon ilvl 12: 0.20 * 1.5 * 100 + 0.80 * 1.5 * 500 = 30 + 600 = 630 gross
local netW, grossW = ns.GetItemDEValue(90002, nil, true)
check(grossW == 630, "Weapon ilvl 12 DE gross should be 630, got " .. tostring(grossW))
check(netW == 599, "Weapon ilvl 12 DE net should be 599, got " .. tostring(netW))

-- Detailed ilvl override via itemLink (90001:scaled -> ilvl 58 armor)
local netScaled, grossScaled = ns.GetItemDEValue(90001, "|Hitem:90001:scaled|h[Scaled]|h", true)
check(grossScaled and grossScaled > grossA, "Scaled ilvl 58 link should produce higher DE gross than ilvl 12")

-- Fallback price cushioning: remove direct price for Nexus Crystal (20725), keep fallback
matPrices[20725] = nil
ns.InvalidatePriceCache()
local netRare, grossRare = ns.GetItemDEValue(90003, nil, true)
check(grossRare ~= nil and grossRare > 39000, "Rare ilvl 58 DE should use fallback for unlisted 0.5% Nexus Crystal")
matPrices[20725] = 100000
ns.InvalidatePriceCache()

-- 3. Professor 3-way recovery (Vendor vs AH vs DE) & BoP guard
local evTest = {
	rec = { i = 90002, ench = false, bop = false },
	vendorUnit = 120,
	deNetUnit = 599,
	canAH = true,
	isUnlisted = true,
	isCustomPrice = false,
	ahGrossUnit = nil,
	ahNetUnit = 0,
	hotnessCap = 0,
}
local totOff, ahOff, vendOff, tagOff = MP.ComputeOutputsResale(evTest, 5, { includeVendorSell = true, useDisenchantRecovery = false, goalMode = "smart" }, 0)
check(totOff == 600 and tagOff == "Vendor (Unlisted)", "DE off should fall back to Vendor (Unlisted): got " .. tostring(totOff) .. " " .. tostring(tagOff))

local totOn, ahOn, vendOn, tagOn = MP.ComputeOutputsResale(evTest, 5, { includeVendorSell = true, useDisenchantRecovery = true, goalMode = "smart" }, 0)
check(totOn == 2995 and tagOn == "DE (est.)", "DE on should pick DE (est.) when 599 > 120: got " .. tostring(totOn) .. " " .. tostring(tagOn))

-- Overflow split: AH cap 2 out of 5, remaining 3 go to DE
evTest.isUnlisted = false
evTest.ahGrossUnit = 1000
evTest.ahNetUnit = 900
evTest.hotnessCap = 2
local totSplit, ahSplit, flSplit, tagSplit = MP.ComputeOutputsResale(evTest, 5, { includeVendorSell = true, useDisenchantRecovery = true, goalMode = "smart" }, 0)
check(totSplit == (2 * 900 + 3 * 599) and ahSplit == 2 and flSplit == 3 and tagSplit == "AH 2 + DE 3",
	"Hotness cap overflow should route remainder to DE: got " .. tostring(totSplit) .. " " .. tostring(tagSplit))

-- 4. Bartering single-owner discount & liveVendorBuyGlobal normalization (zero double-discounting)
db.liveVendorBuy = {}
db.liveVendorBuyGlobal = {}
local testReag = 2320 -- Coarse Thread (static vendor reagent)
local staticBase = ns.VENDOR_REAGENTS[testReag]
check(type(staticBase) == "number" and staticBase > 0, "Coarse Thread must be in VENDOR_REAGENTS")
local p0, live0 = ns.GetVendorBuyPrice(testReag, staticBase, false, 0)
local p2, live2 = ns.GetVendorBuyPrice(testReag, staticBase, false, 2)
check(live0 == false and live2 == false, "Static reagent must report isLiveObserved=false")
check(p0 == staticBase, "Bartering 0 must return full static price")
check(p2 == math.max(1, math.floor(staticBase * 0.90 + 0.5)), "Bartering 2 must apply 10% discount once")

-- Global cache normalization: Character A observes 81c at Bartering 2 + Honored (0.90 * 0.90 = 0.81 -> base 100c)
-- Character B (Bartering 0) must NOT inherit 81c; should receive normalized 100c!
db.liveVendorBuy["OtherChar-Forever"] = { [99123] = { price = 81, limited = false, bartering = 2, repDisc = true } }
db.liveVendorBuyGlobal[99123] = { basePrice = 100, limited = false }
local altB0 = ns.GetVendorBuyPrice(99123, nil, false, 0)
local altB2 = ns.GetVendorBuyPrice(99123, nil, false, 2)
check(altB0 == 100, "Bartering 0 alt should get undiscounted base 100 from liveVendorBuyGlobal, got " .. tostring(altB0))
check(altB2 == 90, "Bartering 2 alt should get 90 from liveVendorBuyGlobal, got " .. tostring(altB2))

-- Character cache invalidation when bartering rank changes
local myKey = (ns.app and ns.app.charKey) or "TestChar-Forever"
db.liveVendorBuy[myKey] = { [99124] = { price = 100, limited = false, bartering = 0, repDisc = false } }
db.liveVendorBuyGlobal[99124] = { basePrice = 100, limited = false }
local sameRank = ns.GetVendorBuyPrice(99124, nil, false, 0)
local newRank = ns.GetVendorBuyPrice(99124, nil, false, 2)
check(sameRank == 100, "Matching bartering rank uses char cache")
check(newRank == 90, "Changed bartering rank ignores stale char entry and applies new rank to basePrice, got " .. tostring(newRank))

-- 5. Tooltip defaults ON for DE Value, Craft Cost OFF, DE Breakdown compact OFF (P0 #10 Compact Preset)
check(ns.IsTooltipCraftCostEnabled() == false, "tooltipCraftCost must default false")
check(ns.IsTooltipDEValueEnabled() == true, "tooltipDEValue must default true")
check(ns.IsTooltipDEBreakdownEnabled() == false, "tooltipDEBreakdown must default false on compact new-install preset")

-- Check NonDisenchantable blacklist & Astral Essence fix & Epic ilvl 62 fixed 1x Nexus Crystal
local ok38, err38 = ns.IsItemDisenchantable(38)
check(not ok38 and err38 == "blacklisted", "NonDisenchantable item 38 must be rejected as blacklisted")
local bdAstral = ns.GetItemDEBreakdown(90011, nil, true)
check(bdAstral and #bdAstral.outcomes == 3 and bdAstral.outcomes[1].matID == 10998,
	"Uncommon ilvl 24 weapon must yield Lesser Astral Essence (10998) as primary outcome")
local bdEpic = ns.GetItemDEBreakdown(90004, nil, false)
check(bdEpic and bdEpic.grossCopper == 100000 and bdEpic.asGrossCopper == 100000
	and bdEpic.minGrossCopper == 100000 and bdEpic.maxGrossCopper == 100000
	and bdEpic.hasSalvagerBonus == false,
	"Epic ilvl 62 weapon must yield fixed 1x Nexus Crystal (100000c) with zero AS bonus")

-- Partial / unpriced outcome mats still return outcome breakdown instead of hiding tooltips
local origDust = matPrices[10940]
local origEss = matPrices[10938]
matPrices[10940] = false
ns.InvalidatePriceCache()
local bdPartial = ns.GetItemDEBreakdown(90002, nil, true)
check(bdPartial and bdPartial.missingPriceCount == 1 and #bdPartial.outcomes == 2 and (bdPartial.netCopper or 0) > 0,
	"Missing price on 1 of 2 DE mats must still return partial DE breakdown")
matPrices[10938] = false
ns.InvalidatePriceCache()
local bdZeroPriced = ns.GetItemDEBreakdown(90002, nil, true)
check(bdZeroPriced and bdZeroPriced.missingPriceCount == 2 and #bdZeroPriced.outcomes == 2 and bdZeroPriced.netCopper == nil,
	"All-unpriced DE mats must still return breakdown outcomes with netCopper == nil")
local valNil, _, valErr = ns.GetItemDEValue(90002, nil, true)
check(valNil == nil and valErr == "missing_price", "GetItemDEValue still returns nil + 'missing_price' when all mats unpriced")
matPrices[10940] = origDust
matPrices[10938] = origEss
ns.InvalidatePriceCache()

local function nearRGB(a, b)
	return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 0.02
end

local fakeTipLines = {}
local fakeTip = {
	GetItem = function() return "Green Sword", "|Hitem:90002|h[Green Sword]|h" end,
	AddDoubleLine = function(_, l, r, rL, gL, bL, rR, gR, bR)
		fakeTipLines[#fakeTipLines + 1] = { l, r, rL, gL, bL, rR, gR, bR }
	end,
	NumLines = function() return #fakeTipLines end,
}
-- Fresh compact install preset defaults to 2 DE tooltip lines (Header + DE Value est.)
check(ns.AppendEconTooltip(fakeTip) == true and #fakeTipLines == 2,
	"Fresh compact preset DE tooltip must add 2 lines (header + est.), got " .. tostring(#fakeTipLines))
MerchantMasterDB.ttDEArcaneSalvager = true
MerchantMasterDB.tooltipDEBreakdown = true
if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end
fakeTipLines = {}
check(ns.AppendEconTooltip(fakeTip) == true and #fakeTipLines == 5,
	"Default-enabled DE tooltip with header + AS + breakdown must add 5 lines, got " .. tostring(#fakeTipLines))
check(fakeTipLines[1][1] == "MerchantMaster Crafting & DE"
	and nearRGB(fakeTipLines[1][3], 1.00) and nearRGB(fakeTipLines[1][4], 0.82) and nearRGB(fakeTipLines[1][5], 0.00),
	"Econ tooltip line 1 must be Gold header 'MerchantMaster Crafting & DE'")
check(fakeTipLines[2][1] == "  DE Value (est.)"
	and nearRGB(fakeTipLines[2][3], 0.90) and nearRGB(fakeTipLines[2][4], 0.92) and nearRGB(fakeTipLines[2][5], 0.95)
	and nearRGB(fakeTipLines[2][6], 0.96) and nearRGB(fakeTipLines[2][7], 0.97) and nearRGB(fakeTipLines[2][8], 0.99),
	"DE tooltip label must match '  DE Value (est.)' with off-white RGB")
check(fakeTipLines[3][1] == "  DE Value (AS +20%)"
	and nearRGB(fakeTipLines[3][3], 0.78) and nearRGB(fakeTipLines[3][4], 0.64) and nearRGB(fakeTipLines[3][5], 1.00)
	and nearRGB(fakeTipLines[3][6], 0.78) and nearRGB(fakeTipLines[3][7], 0.64) and nearRGB(fakeTipLines[3][8], 1.00),
	"DE tooltip must include '  DE Value (AS +20%)' line with arcane purple RGB")
check(fakeTipLines[4][1]:find("^    ") ~= nil and fakeTipLines[4][1]:find("80%%", 1, false) ~= nil
	and fakeTipLines[5][1]:find("^    ") ~= nil and fakeTipLines[5][1]:find("20%%", 1, false) ~= nil
	and nearRGB(fakeTipLines[4][3], 0.84) and nearRGB(fakeTipLines[4][4], 0.86) and nearRGB(fakeTipLines[4][5], 0.90),
	"DE breakdown lines must use 4-space indent, include 80% and 20% outcome chances, and light slate RGB")
-- Dedup check: calling again on same tooltip without clear must not duplicate
check(ns.AppendEconTooltip(fakeTip) == false and #fakeTipLines == 5, "Duplicate call on same tooltip must not add extra lines")

-- GetTooltipData fallback (when GetItem() is nil, e.g., Retail/Classic TooltipDataProcessor / ShoppingTooltip)
local dataTipLines = {}
local dataTip = {
	GetItem = function() return nil end,
	GetTooltipData = function() return { itemID = 90002 } end,
	AddDoubleLine = function(_, l, r, rL, gL, bL, rR, gR, bR)
		dataTipLines[#dataTipLines + 1] = { l, r, rL, gL, bL, rR, gR, bR }
	end,
	NumLines = function() return #dataTipLines end,
}
check(ns.AppendEconTooltip(dataTip) == true and #dataTipLines == 5,
	"GetTooltipData itemID fallback must append Gold header + DE Value + AS + breakdown lines")

-- One-time SavedVariables migration flips previously saved tooltipDEValue = false to true on legacy profiles
MerchantMasterDB.ttDefaultsVersion = nil
MerchantMasterDB.tooltipDEValue = false
MerchantMasterDB.tooltipDEBreakdown = false
MerchantMasterDB.tooltipDEDefaultMigrated = nil
if hostEnv and hostEnv.eventFrame and hostEnv.eventFrame.GetScript then
	local onEv = hostEnv.eventFrame:GetScript("OnEvent")
	if onEv then onEv(hostEnv.eventFrame, "ADDON_LOADED", "MerchantMaster") end
end
check(MerchantMasterDB.tooltipDEValue == true and MerchantMasterDB.tooltipDEBreakdown == true and MerchantMasterDB.tooltipDEDefaultMigrated == true,
	"ADDON_LOADED one-time migration must enable DE tooltips on existing profiles")

-- Turning off DE breakdown only shows Gold header + DE Value + AS lines
app.setTooltipDEBreakdown(false)
fakeTipLines = {}
check(ns.AppendEconTooltip(fakeTip) == true and #fakeTipLines == 3,
	"DE tooltip with breakdown disabled must add 3 lines (header + est. + AS), got " .. tostring(#fakeTipLines))

-- Turning off ttDEArcaneSalvager hides AS +20% line cleanly
MerchantMasterDB.ttDEArcaneSalvager = false
if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end
fakeTipLines = {}
check(ns.AppendEconTooltip(fakeTip) == true and #fakeTipLines == 2
	and fakeTipLines[1][1] == "MerchantMaster Crafting & DE" and fakeTipLines[2][1] == "  DE Value (est.)",
	"ttDEArcaneSalvager = false must hide DE Value (AS +20%) line")
MerchantMasterDB.ttDEArcaneSalvager = true
if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end

-- Craft Cost + ttCraftProfit toggles and profit RGB colors
do
	local origCraftCostFn = ns.GetTooltipCraftCost
	local origMkt90002 = matPrices[90002]
	local stubCost = 1000
	ns.GetTooltipCraftCost = function(id)
		if id == 90002 then return stubCost end
		return origCraftCostFn and origCraftCostFn(id) or nil
	end
	matPrices[90002] = 2000 -- 95% net = 1900 -> +900 profit when stubCost=1000
	app.setTooltipDEValue(false)
	app.setTooltipCraftCost(true)
	MerchantMasterDB.ttCraftProfit = true
	if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end

	fakeTipLines = {}
	check(ns.AppendEconTooltip(fakeTip) == true and #fakeTipLines == 3,
		"Craft tooltip with ttCraftProfit=true must add 3 lines (header + Craft Cost + Craft Profit), got " .. tostring(#fakeTipLines))
	check(fakeTipLines[1][1] == "MerchantMaster Crafting & DE"
		and fakeTipLines[2][1] == "  Craft Cost (est.)"
		and fakeTipLines[3][1] == "  Craft Profit (est.)"
		and nearRGB(fakeTipLines[3][6], 0.28) and nearRGB(fakeTipLines[3][7], 0.88) and nearRGB(fakeTipLines[3][8], 0.45),
		"Positive Craft Profit must use '  Craft Profit (est.)' with positive green RGB")

	stubCost = 3000 -- 95% net = 1900 -> -1100 loss
	if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end
	fakeTipLines = {}
	check(ns.AppendEconTooltip(fakeTip) == true and #fakeTipLines == 3
		and nearRGB(fakeTipLines[3][6], 1.00) and nearRGB(fakeTipLines[3][7], 0.38) and nearRGB(fakeTipLines[3][8], 0.36),
		"Negative Craft Profit must use negative red RGB")

	MerchantMasterDB.ttCraftProfit = false
	if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end
	fakeTipLines = {}
	check(ns.AppendEconTooltip(fakeTip) == true and #fakeTipLines == 2
		and fakeTipLines[2][1] == "  Craft Cost (est.)",
		"ttCraftProfit = false must hide Craft Profit while keeping Craft Cost")

	MerchantMasterDB.ttCraftProfit = true
	app.setTooltipCraftCost(false)
	ns.GetTooltipCraftCost = origCraftCostFn
	matPrices[90002] = origMkt90002
	if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end
end

-- Turning off DE value adds 0 lines
app.setTooltipDEValue(false)
fakeTipLines = {}
check(ns.AppendEconTooltip(fakeTip) == false and #fakeTipLines == 0, "Disabled DE tooltip toggle must add 0 lines")

-- Re-enable and verify ineligible / blacklisted item adds 0 lines
app.setTooltipDEValue(true)
app.setTooltipDEBreakdown(true)
local blockedLines = {}
local blockedTip = {
	GetItem = function() return "Recruit's Shirt", "|Hitem:38|h[Recruit's Shirt]|h" end,
	AddDoubleLine = function(_, l, r) blockedLines[#blockedLines + 1] = { l, r } end,
	NumLines = function() return #blockedLines end,
}
check(ns.AppendEconTooltip(blockedTip) == false and #blockedLines == 0,
	"Blacklisted non-disenchantable item must add 0 tooltip lines")

-- 6. Classic/Forever eligibility parity: Off-hand (INVTYPE_HOLDABLE) allowed, Cosmetic excluded, Forever wands blacklisted
stubItems[90012] = { "Green Orb", nil, 2, 20, 15, "Armor", "Misc", 1, "INVTYPE_HOLDABLE", 1, 100, 4, 0 }
stubItems[90013] = { "Cosmetic Hat", nil, 2, 20, 1, "Armor", "Cosmetic", 1, "INVTYPE_HEAD", 1, 10, 4, 5 }
local okOH, errOH, metaOH = ns.IsItemDisenchantable(90012)
check(okOH == true and errOH == nil and metaOH and metaOH.equipLoc == "INVTYPE_HOLDABLE",
	"Held-in-Off-Hand (INVTYPE_HOLDABLE) uncommon item must be disenchantable")
local okCos, errCos = ns.IsItemDisenchantable(90013)
check(okCos == false and errCos == "ineligible", "Cosmetic armor (class 4, subclass 5) must be ineligible")
local okFwWand, errFwWand = ns.IsItemDisenchantable(249385) -- Brilliant Wand (Forever DB2 NO_DISENCHANT)
check(okFwWand == false and errFwWand == "blacklisted", "WoW Forever crafted Brilliant Wand (249385) must be blacklisted")
local okLowRareWep, errLowRareWep = ns.GetItemDEProfile(90014)
check(okLowRareWep == nil and errLowRareWep == "uncached", "Unknown synthetic 90014 uncached before stub")
stubItems[90014] = { "Low Blue Dagger", nil, 3, 12, 7, "Weapon", "Dagger", 1, "INVTYPE_WEAPON", 1, 200, 2, 15 }
local matsLowRareWep, errLowRareWep2 = ns.GetItemDEProfile(90014)
check(matsLowRareWep ~= nil and errLowRareWep2 == nil and #matsLowRareWep == 2,
	"Rare weapon ilvl 5-15 must resolve symmetric 2-mat DE profile")

-- 7. Static DE_ITEM_META & persistent deItemMetaCache fallback (with itemLink ilvl override)
check(type(ns.DE_ITEM_META) == "table" and ns.DE_ITEM_META[2300] ~= nil,
	"Static ns.DE_ITEM_META catalog must be loaded with Embossed Leather Vest (2300)")
local okStatic, errStatic, metaStatic = ns.IsItemDisenchantable(2300)
check(okStatic == true and errStatic == nil and metaStatic and metaStatic.metaSource == "static"
	and metaStatic.ilvl == 12 and metaStatic.classID == 4 and metaStatic.quality == 2,
	"Uncached craftable item 2300 must fall back to static ns.DE_ITEM_META")
-- Live lookup caches into MerchantMasterDB.deItemMetaCache, then fallback works when GetItemInfo returns nil
local liveCachedID = 90015
stubItems[liveCachedID] = { "Cached Belt", nil, 2, 14, 9, "Armor", "Leather", 1, "INVTYPE_WAIST", 1, 80, 4, 2 }
local okLiveC, _, metaLiveC = ns.IsItemDisenchantable(liveCachedID)
check(okLiveC == true and metaLiveC.metaSource == "live"
	and MerchantMasterDB.deItemMetaCache and MerchantMasterDB.deItemMetaCache[liveCachedID]
	and MerchantMasterDB.deItemMetaCache[liveCachedID].ilvl == 14,
	"Live GetItemInfo hit must populate MerchantMasterDB.deItemMetaCache")
stubItems[liveCachedID] = nil
local okFromCache, errFromCache, metaFromCache = ns.IsItemDisenchantable(liveCachedID)
check(okFromCache == true and errFromCache == nil and metaFromCache
	and metaFromCache.metaSource == "cache" and metaFromCache.ilvl == 14,
	"Uncached item previously seen must fall back to MerchantMasterDB.deItemMetaCache")

-- 8. Live Disenchant Learner: RecordDEObservation, GetDEObservationStats, AS normalization & Bayesian shrinkage
MerchantMasterDB.deObservations = nil
ns.ClearDECache()
local bdBase = ns.GetItemDEBreakdown(90001, nil, false)
check(bdBase and bdBase.learnedCasts == 0 and bdBase.learnedBlended == false
	and bdBase.grossCopper == 270 and bdBase.baselineNetCopper == 270,
	"0 casts must stay 100% equal to TSM/Wowhead baseline (270)")

-- Record 2 casts (< 3 threshold): stats tracked, but breakdown stays unblended baseline
local rec1Ok, rec1Bucket = ns.RecordDEObservation(90001, { { itemID = 10938, qty = 2 } }, { source = "helper" })
local rec2Ok = ns.RecordDEObservation(90001, { [10938] = 2 }, { source = "manual" })
check(rec1Ok == true and rec1Bucket == "4:2:12" and rec2Ok == true, "RecordDEObservation must accept array & map formats")
local st2 = ns.GetDEObservationStats(90001)
check(st2 and st2.casts == 2 and st2.asCasts == 0 and st2.bucketKey == "4:2:12"
	and st2.mats[10938] and st2.mats[10938].drops == 2 and st2.mats[10938].totalQty == 4,
	"GetDEObservationStats must report 2 recorded casts and mat totals")
local bd2 = ns.GetItemDEBreakdown(90001, nil, false)
check(bd2 and bd2.learnedCasts == 2 and bd2.learnedBlended == false and bd2.grossCopper == 270
	and bd2.baselineNetCopper == 270,
	"Below 3 casts must remain unblended baseline")

-- 3rd cast triggers Bayesian shrinkage: w = 3 / (3 + 10) = 3/13
-- Observed: 3 casts of 2x Lesser Magic Essence (10938 @ 500c) -> obsAmt(10938)=2.0, obsAmt(10940)=0
-- Blended gross = (10/13)*270 + (3/13)*(2.0*500) = (2700 + 3000)/13 = 438.46 -> 438
local rec3Ok = ns.RecordDEObservation(90001, { { itemID = 10938, qty = 1 }, { itemID = 10938, qty = 1 } }, { source = "helper" })
check(rec3Ok == true, "3rd cast with split stack must aggregate into single cast")
local st3 = ns.GetDEObservationStats(90001)
check(st3 and st3.casts == 3 and st3.mats[10938].drops == 3 and st3.mats[10938].totalQty == 6
	and st3.mats[10938].minQty == 2 and st3.mats[10938].maxQty == 2,
	"Split stack in one cast must count as 1 drop with qty 2")
local bd3 = ns.GetItemDEBreakdown(90001, nil, false)
check(bd3 and bd3.learnedCasts == 3 and bd3.learnedBlended == true
	and bd3.baselineNetCopper == 270 and bd3.grossCopper == 438,
	"3 casts must apply Bayesian shrinkage w=3/13 (expected 438, got " .. tostring(bd3 and bd3.grossCopper) .. ")")

-- Arcane Salvager (+20%) normalization: 10 AS casts yielding 1.8x Essence each (= 1.5 base, within [1-2]) must match 1.5 avgQty
MerchantMasterDB.deObservations = nil
ns.ClearDECache()
for _ = 1, 10 do
	ns.RecordDEObservation(90001, { [10938] = 1.8 }, { arcaneSalvager = true, source = "helper" })
end
local stAS = ns.GetDEObservationStats(90001)
check(stAS and stAS.casts == 10 and stAS.asCasts == 10
	and math.abs(stAS.mats[10938].avgQty - 1.5) < 1e-6,
	"AS casts must normalize qty / 1.20 so baseline avgQty stays 1.5, got " .. tostring(stAS and stAS.mats[10938] and stAS.mats[10938].avgQty))
-- At 10 casts, w = 10/20 = 0.50 -> blended gross = 0.5*270 + 0.5*750 = 510; AS gross = 510 * 1.20 = 612 (no double-count, within max roll)
local bdAS = ns.GetItemDEBreakdown(90001, nil, false)
check(bdAS and bdAS.learnedBlended == true and bdAS.grossCopper == 510 and bdAS.asGrossCopper == 612
	and bdAS.baselineNetCopper == 270,
	"AS-normalized 10 casts must yield blended gross 510 and AS gross 612, got " .. tostring(bdAS and bdAS.grossCopper) .. "/" .. tostring(bdAS and bdAS.asGrossCopper))

-- Bucket sharing: item 2300 (static meta: Armor Q=2 ilvl=12, same 4:2:12 bucket) inherits bucket observations
local bdBucketShared = ns.GetItemDEBreakdown(2300, nil, false)
check(bdBucketShared and bdBucketShared.learnedCasts == 10 and bdBucketShared.learnedBlended == true
	and bdBucketShared.grossCopper == 510,
	"Items sharing c:q:ilvl bucket (4:2:12) must share learned bucket statistics")

-- Defensive sanitization against corrupt SavedVariables entries
MerchantMasterDB.deObservations = {
	byBucket = {
		["4:2:12"] = {
			casts = "corrupt",
			asCasts = 999,
			mats = { ["bad"] = "nope", [10940] = { drops = -5, totalQty = 0/0 } },
		},
	},
	byItem = { [90001] = "broken" },
}
ns.ClearDECache()
local stCorrupt = ns.GetDEObservationStats(90001)
local bdCorrupt = ns.GetItemDEBreakdown(90001, nil, false)
check(stCorrupt == nil and bdCorrupt and bdCorrupt.learnedCasts == 0 and bdCorrupt.grossCopper == 270,
	"Corrupt deObservations entries must be safely sanitized back to baseline")

-- 9. Pass 1 review fixes & helpers: base cache isolation, byItem vs byBucket precedence, normalized novel AS bounds, obsVersion & IsDisenchantMaterial
check(ns.IsDisenchantMaterial(10940) == true and ns.IsDisenchantMaterial(20725) == true
	and ns.IsDisenchantMaterial(2589) == false and ns.IsDisenchantMaterial(nil) == false,
	"IsDisenchantMaterial identifies the 24 DE mats and rejects non-DE items")

-- Finding 1: scaled itemLink ilvl must never pollute base deItemMetaCache[itemID]
MerchantMasterDB.deItemMetaCache = {}
stubItems[90016] = { "Scaled Chest", nil, 2, 14, 9, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 80, 4, 1 }
local origGetItemInfoFn = _G.C_Item.GetItemInfo
_G.C_Item.GetItemInfo = function(arg)
	if type(arg) == "string" and arg:find("90016:scaled", 1, true) then
		return "Scaled Chest", nil, 2, 58, 9, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 80, 4, 1
	end
	if type(arg) == "string" and arg:find("90017:scaled", 1, true) then
		return "Link Only Chest", nil, 2, 58, 9, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 80, 4, 1
	end
	return origGetItemInfoFn(arg)
end
local ok90016, _, meta90016 = ns.IsItemDisenchantable(90016, "|Hitem:90016:scaled|h[Scaled Chest]|h")
check(ok90016 == true and MerchantMasterDB.deItemMetaCache[90016] and MerchantMasterDB.deItemMetaCache[90016].ilvl == 14,
	"deItemMetaCache stores base bare-itemID ilvl 14 rather than scaled link ilvl (got "
		.. tostring(MerchantMasterDB.deItemMetaCache[90016] and MerchantMasterDB.deItemMetaCache[90016].ilvl) .. ")")
local ok90017 = ns.IsItemDisenchantable(90017, "|Hitem:90017:scaled|h[Link Only Chest]|h")
check(ok90017 == true and MerchantMasterDB.deItemMetaCache[90017] == nil,
	"Link-only GetItemInfo hit without bare itemID must not populate base deItemMetaCache")
_G.C_Item.GetItemInfo = origGetItemInfoFn
stubItems[90016] = nil

-- Finding 2: larger/newer byItem entry must not be shadowed by a smaller byBucket entry
MerchantMasterDB.deObservations = nil
ns.ClearDECache()
local obsVBefore = ns.GetDEObservationVersion()
for _ = 1, 5 do
	ns.RecordDEObservation(90018, { [10938] = 1 }, { source = "manual" }) -- uncached -> byItem only (5 casts)
end
check(ns.GetDEObservationVersion() == obsVBefore + 5,
	"GetDEObservationVersion increments on each RecordDEObservation call")
stubItems[90018] = { "Late Cached Helm", nil, 2, 14, 9, "Armor", "Cloth", 1, "INVTYPE_HEAD", 1, 80, 4, 1 }
stubItems[90019] = { "Sibling Helm", nil, 2, 14, 9, "Armor", "Cloth", 1, "INVTYPE_HEAD", 1, 80, 4, 1 }
ns.RecordDEObservation(90019, { [10940] = 2 }, { source = "manual" }) -- writes 1 cast into bucket 4:2:14
local st90018 = ns.GetDEObservationStats(90018)
check(st90018 and st90018.casts == 5 and st90018.itemCasts == 5,
	"Larger uncached byItem (5 casts) must not be shadowed by smaller byBucket (1 cast), got casts=" .. tostring(st90018 and st90018.casts))
stubItems[90018] = nil
stubItems[90019] = nil

-- Finding 3: novel mat observed under AS (+20%) normalizes minAmount/maxAmount via baseMinQty/baseMaxQty
MerchantMasterDB.deObservations = nil
ns.ClearDECache()
for _ = 1, 3 do
	ns.RecordDEObservation(90001, { [11083] = 2.4 }, { arcaneSalvager = true, source = "helper" })
end
local bdNovelAS = ns.GetItemDEBreakdown(90001, nil, false)
local novelRow
for _, o in ipairs((bdNovelAS and bdNovelAS.outcomes) or {}) do
	if o.matID == 11083 then novelRow = o; break end
end
check(novelRow ~= nil and math.abs((novelRow.minAmount or 0) - 2.0) < 1e-6 and math.abs((novelRow.maxAmount or 0) - 2.0) < 1e-6,
	string.format("Novel AS mat minAmount/maxAmount must normalize to base 2.0 (got %s/%s)",
		tostring(novelRow and novelRow.minAmount), tostring(novelRow and novelRow.maxAmount)))

-- Tooltip displays 'Learned: N casts' when learnedCasts > 0
local learnedTipLines = {}
local learnedTip = {
	GetItem = function() return "Green Chest", "|Hitem:90001|h[Green Chest]|h" end,
	AddDoubleLine = function(_, l, r) learnedTipLines[#learnedTipLines + 1] = { l, r } end,
	NumLines = function() return #learnedTipLines end,
}
check(ns.AppendEconTooltip(learnedTip) == true, "AppendEconTooltip renders learned item tooltip")
local sawLearnedTip = false
for _, pair in ipairs(learnedTipLines) do
	if tostring(pair[2]):find("Learned: 3 casts", 1, true) then sawLearnedTip = true; break end
end
check(sawLearnedTip, "AppendEconTooltip displays 'Learned: 3 casts' when learnedCasts == 3")

-- 10. Pass 3: ns.IsArcaneSalvagerActive(explicitOverride) aura/DB detection & explicit false preservation
do
	local origCUA = _G.C_UnitAuras
	local origUnitBuff = _G.UnitBuff
	local origUnitAura = _G.UnitAura
	local origHelperAS = MerchantMasterDB.disenchantHelperAS
	local origCrafterAS = MerchantMasterDB.disenchantCrafterArcaneSalvager

	_G.C_UnitAuras = nil
	_G.UnitBuff = nil
	_G.UnitAura = nil
	MerchantMasterDB.disenchantHelperAS = false
	MerchantMasterDB.disenchantCrafterArcaneSalvager = false

	check(ns.IsArcaneSalvagerActive(nil) == false, "IsArcaneSalvagerActive(nil) false with no aura and no DB toggles")
	check(ns.IsArcaneSalvagerActive(true) == true, "IsArcaneSalvagerActive(true) honors explicit true")

	-- Explicit false MUST NOT be overwritten by DB flags or active aura
	MerchantMasterDB.disenchantHelperAS = true
	MerchantMasterDB.disenchantCrafterArcaneSalvager = true
	_G.UnitBuff = function(_, idx)
		if idx == 1 then return "Arcane Salvager", 132864, 1, nil, 0, 0, "player", false, false, 999985 end
		return nil
	end
	check(ns.IsArcaneSalvagerActive(false) == false,
		"IsArcaneSalvagerActive(false) preserves explicit false even when DB flags and buff are active")

	-- Automatic buff detection via UnitBuff (with DB flags off)
	MerchantMasterDB.disenchantHelperAS = false
	MerchantMasterDB.disenchantCrafterArcaneSalvager = false
	check(ns.IsArcaneSalvagerActive(nil) == true,
		"IsArcaneSalvagerActive(nil) detects 'Arcane Salvager' via UnitBuff")

	-- Automatic buff detection via C_UnitAuras
	_G.UnitBuff = nil
	_G.C_UnitAuras = {
		GetBuffDataByIndex = function(_, idx)
			if idx == 1 then return { name = "Boosted Disenchanting", spellId = 999986 } end
			return nil
		end,
	}
	check(ns.IsArcaneSalvagerActive(nil) == true,
		"IsArcaneSalvagerActive(nil) detects 'Boosted Disenchanting' via C_UnitAuras")

	-- DB fallback when no aura is active
	_G.C_UnitAuras = nil
	MerchantMasterDB.disenchantCrafterArcaneSalvager = true
	check(ns.IsArcaneSalvagerActive(nil) == true,
		"IsArcaneSalvagerActive(nil) detects disenchantCrafterArcaneSalvager DB toggle")
	MerchantMasterDB.disenchantCrafterArcaneSalvager = false
	MerchantMasterDB.disenchantHelperAS = true
	check(ns.IsArcaneSalvagerActive(nil) == true,
		"IsArcaneSalvagerActive(nil) detects disenchantHelperAS DB toggle")

	_G.C_UnitAuras = origCUA
	_G.UnitBuff = origUnitBuff
	_G.UnitAura = origUnitAura
	MerchantMasterDB.disenchantHelperAS = origHelperAS
	MerchantMasterDB.disenchantCrafterArcaneSalvager = origCrafterAS
end

-- 11. Expanded DB2 packed equipment catalog, DB2 no-DE merge, hintMeta synthesis, estimated fallbacks, fast EV, obs check & mat price coverage
do
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
	check(ns._defaultGetItemDEBreakdown == ns.GetItemDEBreakdown,
		"ns._defaultGetItemDEBreakdown must reference default ns.GetItemDEBreakdown")

	-- 11a. Packed DB2 world-drop BoE lookup (absent from craftable DE_ITEM_META)
	check(type(ns.DE_EQUIP_PACKED) == "table" and ns.DE_EQUIP_PACKED[763] ~= nil and ns.DE_ITEM_META[763] == nil,
		"World-drop BoE item 763 must be in DE_EQUIP_PACKED and absent from DE_ITEM_META")
	check(ns.DE_EQUIP_PACKED[810] ~= nil and ns.DE_ITEM_META[810] == nil,
		"World-drop Epic weapon 810 must be in DE_EQUIP_PACKED and absent from DE_ITEM_META")
	local ok763, err763, meta763 = ns.IsItemDisenchantable(763)
	check(ok763 == true and err763 == nil and meta763
		and meta763.metaSource == "static_db2"
		and meta763.quality == 2 and meta763.ilvl == 12
		and meta763.classID == 4 and meta763.subclassID == 2
		and meta763.equipLoc == "INVTYPE_WRIST",
		"Packed DB2 item 763 must unpack exact armor metadata on cold GetItemInfo cache")
	local bd763 = ns.GetItemDEBreakdown(763, nil, true)
	check(bd763 and bd763.grossCopper == 270 and bd763.netCopper == 257 and bd763.isEstimated == false and bd763.estimateReason == nil,
		"Packed DB2 item 763 must compute exact DE breakdown (257c net)")

	local ok810, err810, meta810 = ns.IsItemDisenchantable(810)
	check(ok810 == true and err810 == nil and meta810
		and meta810.metaSource == "static_db2"
		and meta810.quality == 4 and meta810.ilvl == 54
		and meta810.classID == 2 and meta810.equipLoc == "INVTYPE_WEAPONMAINHAND",
		"Packed DB2 item 810 must unpack exact weapon metadata")

	-- 11b. DB2 ITEM_FLAG_NO_DISENCHANT merge into DE_NON_DISENCHANTABLE
	check(type(ns.DE_DB2_NON_DISENCHANTABLE) == "table" and ns.DE_DB2_NON_DISENCHANTABLE[4614] == true,
		"DB2 ITEM_FLAG_NO_DISENCHANT table must contain item 4614")
	check(ns.DE_NON_DISENCHANTABLE[4614] == true,
		"DE_DB2_NON_DISENCHANTABLE must be merged into DE_NON_DISENCHANTABLE at load time")
	local ok4614, err4614 = ns.IsItemDisenchantable(4614)
	check(ok4614 == false and err4614 == "blacklisted",
		"DB2 NO_DISENCHANT item 4614 must be rejected as blacklisted")

	-- 11c. hintMeta + GetItemInfoInstant synthesis for brand-new uncached item & scaled Browse ilvl override
	MerchantMasterDB.deItemMetaCache = {}
	local origInstant = _G.C_Item.GetItemInfoInstant
	_G.C_Item.GetItemInfoInstant = function(arg)
		if arg == 998001 then
			return 998001, "Armor", "Plate", "INVTYPE_CHEST", 132630, 4, 4
		end
		if arg == 998002 then
			return 998002, "Consumable", "Potion", "", 134830, 0, 1
		end
		if origInstant then return origInstant(arg) end
		return nil
	end
	local okHint, errHint, metaHint = ns.IsItemDisenchantable(998001, nil, { quality = 2, ilvl = 12 })
	check(okHint == true and errHint == nil and metaHint
		and metaHint.metaSource == "browse_hint"
		and metaHint.classID == 4 and metaHint.subclassID == 4
		and metaHint.equipLoc == "INVTYPE_CHEST"
		and metaHint.quality == 2 and metaHint.ilvl == 12,
		"Brand-new uncached item with GetItemInfoInstant + hintMeta must synthesize browse_hint metadata")
	check(MerchantMasterDB.deItemMetaCache[998001] == nil,
		"browse_hint synthesis must not pollute MerchantMasterDB.deItemMetaCache")
	local bdHint = ns.GetItemDEBreakdown(998001, nil, true, { quality = 2, ilvl = 12 })
	check(bdHint and bdHint.netCopper == 257 and bdHint.isEstimated == false,
		"GetItemDEBreakdown must forward hintMeta and price browse_hint item cleanly")

	-- Ineligible item via GetItemInfoInstant + hintMeta must reject immediately (not uncached)
	local okHintInelig, errHintInelig = ns.IsItemDisenchantable(998002, nil, { quality = 2, ilvl = 20 })
	check(okHintInelig == false and errHintInelig == "ineligible",
		"Consumable with GetItemInfoInstant + hintMeta must be rejected as ineligible")

	-- Scaled Browse hintMeta.ilvl override on static item 763 (base ilvl 12 -> scaled ilvl 58) without cache collision or DB pollution
	local bd763Base = ns.GetItemDEBreakdown(763, nil, true)
	local bd763Scaled = ns.GetItemDEBreakdown(763, nil, true, { ilvl = 58 })
	check(bd763Base and bd763Scaled and bd763Base.ilvl == 12 and bd763Scaled.ilvl == 58
		and bd763Scaled.netCopper > bd763Base.netCopper,
		"hintMeta.ilvl override must produce scaled breakdown without colliding with base memo")
	check(MerchantMasterDB.deItemMetaCache[763] == nil,
		"hintMeta.ilvl override must not pollute MerchantMasterDB.deItemMetaCache")
	_G.C_Item.GetItemInfoInstant = origInstant

	-- 11d. Estimated bracket fallbacks (ilvl > 99, low Epic 20..39, ilvl < 5)
	matPrices[10978] = 2000 -- Small Glimmering Shard
	matPrices[11084] = 3000 -- Large Glimmering Shard
	matPrices[11138] = 4000 -- Small Glowing Shard
	matPrices[11139] = 5000 -- Large Glowing Shard
	ns.InvalidatePriceCache()

	-- ilvl > 99 clamped to 99 (61..99 bracket)
	stubItems[998010] = { "High Ilvl Chest", nil, 4, 105, 60, "Armor", "Plate", 1, "INVTYPE_CHEST", 1, 1000, 4, 4 }
	local rowsHi, errHi, metaHi, estHi, reasonHi = ns.GetItemDEProfile(998010)
	check(rowsHi ~= nil and errHi == nil and metaHi and metaHi.ilvl == 105
		and estHi == true and reasonHi == "clamped_high_ilvl"
		and rowsHi[1].matID == 20725 and rowsHi[1].minAmount == 1 and rowsHi[1].maxAmount == 1
		and rowsHi[1].amountOfMats == 1.000,
		"ilvl > 99 must clamp to 61..99 bracket with fixed 1x Nexus Crystal, isEstimated=true and reason='clamped_high_ilvl'")
	local bdHi = ns.GetItemDEBreakdown(998010, nil, false)
	check(bdHi and bdHi.isEstimated == true and bdHi.estimateReason == "clamped_high_ilvl"
		and bdHi.grossCopper == 100000 and bdHi.asGrossCopper == 100000 and bdHi.hasSalvagerBonus == false,
		"GetItemDEBreakdown must stamp isEstimated & estimateReason for clamped_high_ilvl with fixed 1x Nexus Crystal")

	-- Low Epic ilvl 20..39 mapped to matching Rare shard (2-4, avg 3.0)
	local lowEpicCases = {
		{ id = 998011, ilvl = 24, shard = 10978 },
		{ id = 998012, ilvl = 30, shard = 11084 },
		{ id = 998013, ilvl = 34, shard = 11138 },
		{ id = 998014, ilvl = 39, shard = 11139 },
	}
	for _, tc in ipairs(lowEpicCases) do
		stubItems[tc.id] = { "Low Epic", nil, 4, tc.ilvl, 20, "Armor", "Cloth", 1, "INVTYPE_HEAD", 1, 500, 4, 1 }
		local rLE, eLE, _, estLE, reasonLE = ns.GetItemDEProfile(tc.id)
		check(rLE ~= nil and eLE == nil and #rLE == 1 and rLE[1].matID == tc.shard
			and rLE[1].matRate == 1.0 and rLE[1].minAmount == 2 and rLE[1].maxAmount == 4 and rLE[1].amountOfMats == 3.0
			and estLE == true and reasonLE == "estimated_low_epic",
			"Low Epic ilvl " .. tc.ilvl .. " must map to shard " .. tc.shard .. " with estimated_low_epic")
	end
	local bdLE30 = ns.GetItemDEBreakdown(998012, nil, false)
	check(bdLE30 and bdLE30.isEstimated == true and bdLE30.estimateReason == "estimated_low_epic"
		and bdLE30.grossCopper == 9000,
		"Low Epic ilvl 30 breakdown must price 3.0 x 3000c = 9000c")

	-- ilvl < 5 clamped to 5 (5..15 bracket)
	stubItems[998015] = { "Tiny Green Boots", nil, 2, 2, 1, "Armor", "Leather", 1, "INVTYPE_FEET", 1, 20, 4, 2 }
	local rowsLo, errLo, _, estLo, reasonLo = ns.GetItemDEProfile(998015)
	check(rowsLo ~= nil and errLo == nil and #rowsLo == 2
		and estLo == true and reasonLo == "clamped_low_ilvl",
		"ilvl 1..4 must clamp to 5..15 bracket with isEstimated=true and reason='clamped_low_ilvl'")
	local bdLo = ns.GetItemDEBreakdown(998015, nil, true)
	check(bdLo and bdLo.isEstimated == true and bdLo.estimateReason == "clamped_low_ilvl" and bdLo.netCopper == 257,
		"ilvl 2 armor breakdown must match 5..15 bracket (257c net)")

	-- 11e. GetFastDEExpectedValue parity with GetItemDEBreakdown & edge cases
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
	local parityItems = { 90001, 90002, 90003, 90004, 998010, 998012, 998015 }
	for _, pid in ipairs(parityItems) do
		for _, applyCut in ipairs({ true, false }) do
			local bdP = ns.GetItemDEBreakdown(pid, nil, applyCut)
			check(bdP ~= nil, "Parity breakdown must resolve for " .. tostring(pid))
			local fvBase, fvEstBase = ns.GetFastDEExpectedValue(bdP.classID, bdP.quality, bdP.ilvl, false, applyCut)
			local fvAS, fvEstAS = ns.GetFastDEExpectedValue(bdP.classID, bdP.quality, bdP.ilvl, true, applyCut)
			check(fvBase == bdP.netCopper and fvEstBase == bdP.isEstimated,
				"GetFastDEExpectedValue base parity failed for item " .. tostring(pid) .. " cut=" .. tostring(applyCut)
					.. " (fast=" .. tostring(fvBase) .. " bd=" .. tostring(bdP.netCopper) .. ")")
			check(fvAS == bdP.asNetCopper and fvEstAS == bdP.isEstimated,
				"GetFastDEExpectedValue AS parity failed for item " .. tostring(pid) .. " cut=" .. tostring(applyCut)
					.. " (fast=" .. tostring(fvAS) .. " bd=" .. tostring(bdP.asNetCopper) .. ")")
		end
	end
	-- Edge cases: invalid quality/class/ilvl, out-of-band, and unpriced mats
	local fvInvQ, fvInvQEst = ns.GetFastDEExpectedValue(4, 1, 20, false, true)
	check(fvInvQ == nil and fvInvQEst == false, "Invalid quality 1 must return nil, false")
	local fvInvC, fvInvCEst = ns.GetFastDEExpectedValue(0, 2, 20, false, true)
	check(fvInvC == nil and fvInvCEst == false, "Invalid classID 0 must return nil, false")
	local fvOOB, fvOOBEst = ns.GetFastDEExpectedValue(4, 4, 10, false, true)
	check(fvOOB == nil and fvOOBEst == false, "Out-of-band Epic ilvl 10 must return nil, false")
	local orig11084 = matPrices[11084]
	matPrices[11084] = false
	ns.InvalidatePriceCache()
	local fvUnp, fvUnpEst = ns.GetFastDEExpectedValue(4, 4, 30, false, true)
	check(fvUnp == nil and fvUnpEst == true, "Unpriced estimated bucket must return nil, true")
	matPrices[11084] = orig11084
	ns.InvalidatePriceCache()

	-- 11f. HasDEObservations O(1) check
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
	check(ns.HasDEObservations(90001, 4, 2, 12) == false, "HasDEObservations false with 0 casts")
	ns.RecordDEObservation(90001, { [10940] = 2 }, { source = "manual" })
	ns.RecordDEObservation(90001, { [10940] = 2 }, { source = "manual" })
	check(ns.HasDEObservations(90001, 4, 2, 12) == false, "HasDEObservations false below 3 casts")
	ns.RecordDEObservation(90001, { [10940] = 2 }, { source = "manual" })
	check(ns.HasDEObservations(90001, 4, 2, 12) == true, "HasDEObservations true at 3 casts")
	check(ns.HasDEObservations(763, 4, 2, 12) == true, "HasDEObservations true via shared c:q:ilvl bucket")
	check(ns.HasDEObservations(90002, 2, 2, 12) == false, "HasDEObservations false for unrecorded bucket")

	-- 11g. GetDEMaterialPriceCoverage across all 24 enchanting mats
	local cov1 = ns.GetDEMaterialPriceCoverage()
	check(type(cov1) == "table" and cov1.total == 24
		and cov1.priced + cov1.missing == 24 and #cov1.missingNames == cov1.missing,
		"GetDEMaterialPriceCoverage must cover all 24 mats cleanly")
	local savedMatPrices = {}
	for matID in pairs(ns.DE_MAT_INFO) do
		savedMatPrices[matID] = matPrices[matID]
		matPrices[matID] = 1000
	end
	ns.InvalidatePriceCache()
	local covFull = ns.GetDEMaterialPriceCoverage()
	check(covFull.total == 24 and covFull.priced == 24 and covFull.missing == 0 and #covFull.missingNames == 0,
		"GetDEMaterialPriceCoverage reports 24/24 priced when all mats have prices")
	matPrices[10940] = false
	matPrices[20725] = false
	ns.InvalidatePriceCache()
	local covMiss2 = ns.GetDEMaterialPriceCoverage()
	check(covMiss2.total == 24 and covMiss2.priced == 22 and covMiss2.missing == 2 and #covMiss2.missingNames == 2,
		"GetDEMaterialPriceCoverage reports 22/24 priced and 2 missingNames when 2 mats are unpriced")
	for matID in pairs(ns.DE_MAT_INFO) do
		matPrices[matID] = savedMatPrices[matID]
	end
	stubItems[998010] = nil
	stubItems[998011] = nil
	stubItems[998012] = nil
	stubItems[998013] = nil
	stubItems[998014] = nil
	stubItems[998015] = nil
end

-- 12. Range-only Arcane Salvager (+20%): variable-range drops get +20%, fixed-1x drops do not
do
	check(ns.IsDEOutcomeSalvagerEligible({ minAmount = 1, maxAmount = 2 }) == true, "1-2 range is Salvager-eligible")
	check(ns.IsDEOutcomeSalvagerEligible({ minAmount = 2, maxAmount = 5 }) == true, "2-5 range is Salvager-eligible")
	check(ns.IsDEOutcomeSalvagerEligible({ minAmount = 1, maxAmount = 1 }) == false, "fixed 1-1 is NOT Salvager-eligible")
	check(ns.IsDEOutcomeSalvagerEligible(nil) == false, "nil row is NOT Salvager-eligible")

	-- Fixed-drop Rare Armor ilvl 58 (90003: 99.5% Large Brilliant [1-1], 0.5% Nexus [1-1]) -> NO Salvager bonus
	local bdFixedRare = ns.GetItemDEBreakdown(90003, nil, false)
	check(bdFixedRare ~= nil and bdFixedRare.hasSalvagerBonus == false
		and bdFixedRare.asGrossCopper == bdFixedRare.grossCopper
		and bdFixedRare.asNetCopper == bdFixedRare.netCopper
		and bdFixedRare.asMaxNetCopper == bdFixedRare.maxNetCopper
		and bdFixedRare.outcomes[1].asEligible == false
		and bdFixedRare.outcomes[1].evAsNetRounded == bdFixedRare.outcomes[1].evNetRounded,
		"Fixed-drop Rare armor (90003) receives zero Arcane Salvager bonus")
	check(ns.GetFastDEExpectedValue(4, 3, 58, true, true) == ns.GetFastDEExpectedValue(4, 3, 58, false, true),
		"GetFastDEExpectedValue gives identical net value with AS ON vs OFF for fixed-drop Rare bracket")

	-- Fixed-drop Rare Armor ilvl 49 (Green Lens bracket: 100% 1x Large Radiant Shard 11178) -> NO Salvager bonus
	matPrices[11178] = 20000
	stubItems[90020] = { "Synthetic Green Lens", nil, 3, 49, 44, "Armor", "Cloth", 1, "INVTYPE_HEAD", 1, 500, 4, 1 }
	stubItems[90021] = { "Synthetic Epic Chest", nil, 4, 58, 53, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 800, 4, 1 }
	ns.InvalidatePriceCache()

	local bdLens = ns.GetItemDEBreakdown(90020, nil, true)
	check(bdLens ~= nil and bdLens.hasSalvagerBonus == false
		and bdLens.netCopper == 19000 and bdLens.asNetCopper == 19000 and bdLens.asMaxNetCopper == 19000,
		"Green Lens bracket (Rare ilvl 49, 100% 1x shard) has hasSalvagerBonus=false and asNet==net==19000")
	check(ns.GetFastDEExpectedValue(4, 3, 49, true, true) == 19000
		and ns.GetFastDEExpectedValue(4, 3, 49, false, true) == 19000,
		"GetFastDEExpectedValue (4:3:49) returns 19000 both with and without AS")

	-- Both Epic ilvl 58 Armor (90021) and Epic ilvl 62 Weapon (90004) yield fixed 1x Nexus Crystal (zero AS bonus)
	local bdEpicFixed = ns.GetItemDEBreakdown(90021, nil, false)
	check(bdEpicFixed ~= nil and bdEpicFixed.hasSalvagerBonus == false
		and bdEpicFixed.grossCopper == 100000 and bdEpicFixed.asGrossCopper == 100000,
		"Epic ilvl 58 Armor (fixed 1x Nexus Crystal) gets zero AS bonus")
	local bdEpic62 = ns.GetItemDEBreakdown(90004, nil, false)
	check(bdEpic62 ~= nil and bdEpic62.hasSalvagerBonus == false
		and bdEpic62.grossCopper == 100000 and bdEpic62.asGrossCopper == 100000
		and bdEpic62.minGrossCopper == 100000 and bdEpic62.maxGrossCopper == 100000
		and ns.GetFastDEExpectedValue(2, 4, 62, true, false) == 100000
		and ns.GetFastDEExpectedValue(2, 4, 62, false, false) == 100000,
		"Epic ilvl 62 Weapon (fixed 1x Nexus Crystal) gets zero AS bonus")

	-- Ranged Epic ilvl 52 Armor (Small Brilliant Shard 14343, 2-4x, avg 3.0) shifts avg with AS while keeping min/max invariant
	matPrices[14343] = 25000
	stubItems[90023] = { "Synthetic Epic Bracers", nil, 4, 52, 47, "Armor", "Cloth", 1, "INVTYPE_WRIST", 1, 600, 4, 1 }
	ns.InvalidatePriceCache()
	local bdEpicRanged = ns.GetItemDEBreakdown(90023, nil, false)
	check(bdEpicRanged ~= nil and bdEpicRanged.hasSalvagerBonus == true
		and bdEpicRanged.outcomes[1].matID == 14343
		and bdEpicRanged.grossCopper == 75000 and bdEpicRanged.asGrossCopper == 90000
		and bdEpicRanged.minGrossCopper == 50000 and bdEpicRanged.maxGrossCopper == 100000
		and bdEpicRanged.asMaxGrossCopper == 100000 and bdEpicRanged.asMaxNetCopper == bdEpicRanged.maxNetCopper
		and bdEpicRanged.minGrossCopper <= bdEpicRanged.grossCopper
		and bdEpicRanged.grossCopper < bdEpicRanged.asGrossCopper
		and bdEpicRanged.asGrossCopper <= bdEpicRanged.maxGrossCopper,
		"Epic ilvl 52 Armor (2-4x Small Brilliant Shard) shifts avg with AS while keeping min/max bounds")
	matPrices[14343] = nil
	stubItems[90023] = nil
	ns.InvalidatePriceCache()

	-- Clamping: Rare Armor ilvl 18 (Strange Dust 75% 3-4, base avg 2.625; 2.625 * 1.20 = 3.15 -> clamped to 0.75 * 4 = 3.00)
	local clampedAmt = ns.GetDEOutcomeSalvagerAmount({ matRate = 0.75, minAmount = 3, maxAmount = 4, amountOfMats = 2.625 }, 1.20)
	check(math.abs(clampedAmt - 3.0) < 1e-6,
		"GetDEOutcomeSalvagerAmount clamps shifted average to matRate * maxAmount (expected 3.0, got " .. tostring(clampedAmt) .. ")")
	stubItems[90022] = { "Synthetic Rare Clamped", nil, 3, 18, 13, "Armor", "Cloth", 1, "INVTYPE_CHEST", 1, 200, 4, 1 }
	ns.InvalidatePriceCache()
	local bdClamp = ns.GetItemDEBreakdown(90022, nil, true)
	check(bdClamp ~= nil and bdClamp.asGrossCopper <= bdClamp.maxGrossCopper
		and bdClamp.asMaxNetCopper == bdClamp.maxNetCopper
		and ns.GetFastDEExpectedValue(4, 3, 18, true, true) == bdClamp.asNetCopper,
		"Rare ilvl 18 AS average is clamped within max roll and matches GetFastDEExpectedValue")
	stubItems[90022] = nil
	ns.InvalidatePriceCache()

	-- Mixed item: Weapon ilvl 24 (90011: 75% Essence 1-2 [1.10*900=990], 15% Dust 4-6 [0.75*100=75], 10% Shard 1-1 [0.10*10000=1000])
	-- Ranged gets +20% ((990+75)*1.20 = 1278), fixed Shard stays 1000 -> total asGross = 2278 vs base 2065
	matPrices[10978] = 10000
	ns.InvalidatePriceCache()
	local bdMixed = ns.GetItemDEBreakdown(90011, nil, false)
	check(bdMixed ~= nil and bdMixed.hasSalvagerBonus == true
		and bdMixed.grossCopper == 2065 and bdMixed.asGrossCopper == 2278
		and bdMixed.asGrossCopper < math.floor(bdMixed.grossCopper * 1.20 + 0.5),
		string.format("Mixed item applies +20%% only to ranged outcomes (got gross=%s, asGross=%s)",
			tostring(bdMixed and bdMixed.grossCopper), tostring(bdMixed and bdMixed.asGrossCopper)))

	-- Observation normalization: recording 1x Large Radiant Shard with arcaneSalvager=true must NOT divide 1 by 1.20
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
	for _ = 1, 5 do
		ns.RecordDEObservation(90020, { [11178] = 1 }, { arcaneSalvager = true, source = "helper" })
	end
	local stLensObs = ns.GetDEObservationStats(90020)
	check(stLensObs and stLensObs.mats[11178] and math.abs((stLensObs.mats[11178].avgQty or 0) - 1.0) < 1e-6,
		"RecordDEObservation keeps fixed 1x drop avgQty=1.0 under AS instead of dividing by 1.20 (got "
			.. tostring(stLensObs and stLensObs.mats[11178] and stLensObs.mats[11178].avgQty) .. ")")

	-- Tooltip on fixed-drop item annotates (fixed qty)
	MerchantMasterDB.ttDEArcaneSalvager = true
	if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end
	local fixedTipLines = {}
	local fixedTip = {
		GetItem = function() return "Synthetic Green Lens", "|Hitem:90020|h[Synthetic Green Lens]|h" end,
		AddDoubleLine = function(_, l, r) fixedTipLines[#fixedTipLines + 1] = { l, r } end,
		NumLines = function() return #fixedTipLines end,
	}
	check(ns.AppendEconTooltip(fixedTip) == true, "AppendEconTooltip renders fixed-drop tooltip")
	local sawFixedTag = false
	for _, pair in ipairs(fixedTipLines) do
		if pair[1] == "  DE Value (AS +20%)" and tostring(pair[2]):find("(fixed qty)", 1, true) ~= nil then
			sawFixedTag = true
			break
		end
	end
	check(sawFixedTag, "DE tooltip on fixed-drop item annotates '(fixed qty)' on AS line")

	matPrices[11178] = nil
	matPrices[10978] = nil
	stubItems[90020] = nil
	stubItems[90021] = nil
end

-- 11. Cycle 1 & 2 Regressions: H-CORE-03/04/11/18, H-PERF-12, TRIAGE-SEAM-11, #553 desc sort
do
	-- H-CORE-03: non-finite / float / secret itemID & secret hintMeta / opts
	local okNaN, errNaN = ns.IsItemDisenchantable(0 / 0)
	check(okNaN == false and errNaN == "invalid", "H-CORE-03: IsItemDisenchantable rejects NaN itemID")
	local okInf, errInf = ns.IsItemDisenchantable(math.huge)
	check(okInf == false and errInf == "invalid", "H-CORE-03: IsItemDisenchantable rejects Inf itemID")
	local okFlt, errFlt = ns.IsItemDisenchantable(90001.5)
	check(okFlt == false and errFlt == "invalid", "H-CORE-03: IsItemDisenchantable rejects float itemID")
	local bdNaN, bdNaNErr = ns.GetItemDEBreakdown(0 / 0)
	check(bdNaN == nil and bdNaNErr == "invalid", "H-CORE-03: GetItemDEBreakdown rejects NaN itemID")
	local origIsSecTbl = _G.issecrettable
	local secHint = {}
	_G.issecrettable = function(v) return v == secHint end
	local okSecCall, okSecRes = pcall(ns.IsItemDisenchantable, 90001, nil, secHint)
	check(okSecCall and okSecRes == true, "H-CORE-03: IsItemDisenchantable survives secret hintMeta table")
	local okRecSec = pcall(ns.RecordDEObservation, 90001, { [10940] = 1 }, secHint)
	check(okRecSec, "H-CORE-03: RecordDEObservation survives secret opts table")
	_G.issecrettable = origIsSecTbl

	-- H-CORE-04: hintMeta subclassID & equipLoc distinguish Fishing Pole (20) vs Sword (7)
	ns.ClearDECache()
	local bdPole, errPole = ns.GetItemDEBreakdown(90098, nil, false, { classID = 2, subclassID = 20, quality = 2, ilvl = 20, equipLoc = "INVTYPE_2HWEAPON" })
	local bdSword, errSword = ns.GetItemDEBreakdown(90098, nil, false, { classID = 2, subclassID = 7, quality = 2, ilvl = 20, equipLoc = "INVTYPE_WEAPON" })
	check(bdPole == nil and errPole == "ineligible", "H-CORE-04: Fishing pole hint rejected as ineligible")
	check(bdSword ~= nil and errSword == nil, "H-CORE-04: Sword hint with same itemID does not collide with cached ineligible error")

	-- H-PERF-12: DE_MEMO_MAX bounded reset across >1024 unique IDs
	ns.ClearDECache()
	for i = 1, 1100 do
		local id = 95000 + i
		local bd = ns.GetItemDEBreakdown(id, nil, false, { classID = 4, subclassID = 2, quality = 2, ilvl = 12, equipLoc = "INVTYPE_CHEST" })
		if i == 1100 then
			check(bd ~= nil and bd.grossCopper == 270, "H-PERF-12: GetItemDEBreakdown stays accurate past 1024-entry memo cap")
		end
	end
	ns.ClearDECache()

	-- H-CORE-11: Calculators vendor sell & AH deposit NaN/Inf/float safety under BeginEval
	ns.BeginEval()
	local okV1, vNaN = pcall(ns.GetVendorSellPrice, 0 / 0)
	local okV2, vSync = pcall(ns.SyncLiveVendorSell, 0 / 0)
	local okD1, dList, dExact, dSell = pcall(ns.GetAHListingDeposit, 0 / 0, 1, 1)
	local okD2, dUnit = pcall(ns.GetAHUnitDeposit, 0 / 0, 1, 1)
	ns.EndEval()
	check(okV1 and vNaN == nil, "H-CORE-11: GetVendorSellPrice(NaN) returns nil safely under BeginEval")
	check(okV2 and vSync == nil, "H-CORE-11: SyncLiveVendorSell(NaN) returns nil safely under BeginEval")
	check(okD1 and dList == nil and dExact == false and dSell == nil, "H-CORE-11: GetAHListingDeposit(NaN) returns nil,false,nil")
	check(okD2 and dUnit == 5, "H-CORE-11: GetAHUnitDeposit(NaN) returns default 5 safely")

	-- H-CORE-18: GetSavedItemLots & BuildSupplyPool corrupt/NaN/secret guards
	local origAhLots = MerchantMasterDB.ahLots
	MerchantMasterDB.ahLots = "corrupt_scalar"
	local okL1, lots1 = pcall(ns.GetSavedItemLots, 2447)
	check(okL1 and lots1 == nil, "H-CORE-18: GetSavedItemLots survives scalar db.ahLots")
	local econ = ns.CurrentEconomyInfo().effectiveKey
	MerchantMasterDB.ahLots = {
		[econ] = {
			[2447] = { at = time(), lots = { "bad_entry", { price = 0 / 0, qty = 5 }, { price = math.huge, qty = 1 }, { price = 150, qty = 4 } } },
		},
	}
	local okL2, lotsNaN = pcall(ns.GetSavedItemLots, 0 / 0, econ)
	check(okL2 and lotsNaN == nil, "H-CORE-18: GetSavedItemLots rejects NaN itemID")
	local pool = ns.BuildSupplyPool({ respectStock = true })
	local okP1, pNaN = pcall(pool.getLots, pool, 0 / 0)
	check(okP1 and type(pNaN) == "table" and #pNaN == 0, "H-CORE-18: BuildSupplyPool:getLots rejects NaN itemID")
	local okP2, pValid = pcall(pool.getLots, pool, 2447)
	check(okP2 and type(pValid) == "table" and #pValid == 1 and pValid[1].price == 150 and pValid[1].qty == 4,
		"H-CORE-18: BuildSupplyPool filters out scalar/NaN/Inf lot entries while keeping valid lots")
	MerchantMasterDB.ahLots = origAhLots

	-- TRIAGE-SEAM-11: GetRecipeCraftEligibility / GetItemCraftOption / ComputeSmartCraftCost honor opts allChars
	local origIsAllChars = ns.IsAllCharsCraftableActive
	local origIsKnown = ns.IsRecipeKnown
	local capturedKnownOpts = {}
	ns.IsAllCharsCraftableActive = function(o)
		if type(o) == "table" and o.craftableAllChars ~= nil then return o.craftableAllChars == true end
		if type(o) == "table" and o.currentCharOnly == true then return false end
		return false
	end
	ns.IsRecipeKnown = function(rec, o)
		capturedKnownOpts[#capturedKnownOpts + 1] = o
		return type(o) == "table" and o.craftableAllChars == true
	end
	local boltRec = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[2996] and ns.RECIPES_BY_OUTPUT[2996][1]
	if boltRec then
		ns.BeginEval()
		local _, canCur = ns.GetRecipeCraftEligibility(boltRec, {}, nil, nil, false)
		local _, canAll = ns.GetRecipeCraftEligibility(boltRec, {}, nil, nil, true)
		check(canCur == false and canAll == true,
			"TRIAGE-SEAM-11: GetRecipeCraftEligibility forwards allChars true/false to IsRecipeKnown")
		local optCur = ns.GetItemCraftOption(2996, { profMap = {}, currentCharOnly = true })
		local optAll = ns.GetItemCraftOption(2996, { profMap = {}, craftableAllChars = true })
		check(optCur and optCur.playerCanCraft == false and optAll and optAll.playerCanCraft == true,
			"TRIAGE-SEAM-11: GetItemCraftOption isolates craftableAllChars vs currentCharOnly without cache poisoning")
		local _, bdCur = ns.ComputeSmartCraftCost({ { 2996, 1 } }, 1, nil, { profMap = {}, subCraftMode = "smart", currentCharOnly = true })
		local _, bdAll = ns.ComputeSmartCraftCost({ { 2996, 1 } }, 1, nil, { profMap = {}, subCraftMode = "smart", craftableAllChars = true })
		check(bdCur and bdCur[1] and bdCur[1].craftOpt and bdCur[1].craftOpt.playerCanCraft == false
			and bdAll and bdAll[1] and bdAll[1].craftOpt and bdAll[1].craftOpt.playerCanCraft == true,
			"TRIAGE-SEAM-11: ComputeSmartCraftCost propagates opts allChars into nested craftOpt")
		ns.EndEval()
	end
	ns.IsAllCharsCraftableActive = origIsAllChars
	ns.IsRecipeKnown = origIsKnown

	-- #553: SortHierarchicalShoppingRows descending sub-row sort (Calculators.lua:2467)
	local subRows = {
		{ name = "Alpha", lineCost = 100, isMainRow = false, isSubRow = false },
		{ name = "Beta",  lineCost = 500, isMainRow = false, isSubRow = false },
		{ name = "Gamma", lineCost = 250, isMainRow = false, isSubRow = false },
	}
	local descSorted = ns.SortHierarchicalShoppingRows(subRows, "lineCost", false, "sub")
	check(#descSorted == 3 and descSorted[1].name == "Beta" and descSorted[2].name == "Gamma" and descSorted[3].name == "Alpha",
		"#553: SortHierarchicalShoppingRows scope='sub' asc=false sorts descending (500 -> 250 -> 100)")
end

-- 12. Cycle 4 Regressions: Bounded deItemMetaCache (<= 4096) + 0-alloc reuse, Calculators serializeMapSig secret safety
do
	-- Disenchant db.deItemMetaCache bounded cap + in-place reuse
	MerchantMasterDB.deItemMetaCache = {}
	local origGetInfo = _G.GetItemInfo
	local origCItemGetInfo = _G.C_Item and _G.C_Item.GetItemInfo
	local function synthGetInfo(id)
		if type(id) == "number" and id >= 800001 and id <= 804500 then
			return "Synth Gear " .. tostring(id), nil, 2, 45, 40, "Armor", "Cloth", 1, "INVTYPE_CHEST", 132644, 500, 4, 1
		end
		return origGetInfo and origGetInfo(id)
	end
	_G.GetItemInfo = synthGetInfo
	if _G.C_Item then _G.C_Item.GetItemInfo = synthGetInfo end
	ns.ClearDECache()
	ns.GetItemDEBreakdown(800001)
	local firstRef = MerchantMasterDB.deItemMetaCache[800001]
	check(type(firstRef) == "table" and firstRef.q == 2 and firstRef.ilvl == 45,
		"Cycle 4 DE MetaCache: populates db.deItemMetaCache entry")
	ns.ClearDECache()
	ns.GetItemDEBreakdown(800001)
	check(MerchantMasterDB.deItemMetaCache[800001] == firstRef,
		"Cycle 4 DE MetaCache: reuses existing entry table in-place without reallocating")
	for id = 800002, 804400 do
		ns.GetItemDEBreakdown(id)
	end
	local metaCount = 0
	for _ in pairs(MerchantMasterDB.deItemMetaCache) do metaCount = metaCount + 1 end
	check(metaCount <= 4096 and metaCount >= 3000,
		"Cycle 4 DE MetaCache: caps db.deItemMetaCache <= 4096 under 4,400 distinct items (got " .. tostring(metaCount) .. ")")
	_G.GetItemInfo = origGetInfo
	if _G.C_Item then _G.C_Item.GetItemInfo = origCItemGetInfo end
	MerchantMasterDB.deItemMetaCache = nil
	ns.ClearDECache()

	-- Calculators serializeMapSig secret-table safety
	local secretTbl = setmetatable({}, {
		__index = function() error("attempt to index secret table") end,
	})
	local origIsSecretVal = _G.issecretvalue
	local origIsSecretTbl = _G.issecrettable
	_G.issecretvalue = function(v) return v == secretTbl end
	_G.issecrettable = function(v) return v == secretTbl end
	ns.BeginEval()
	local okSec, costSec = pcall(ns.ComputeSmartCraftCost, { { 2996, 1 } }, 1, nil, {
		profMap = secretTbl,
		subCraftMode = "smart",
		subCraftOverrides = secretTbl,
	})
	ns.EndEval()
	_G.issecretvalue = origIsSecretVal
	_G.issecrettable = origIsSecretTbl
	check(okSec and (costSec == nil or type(costSec) == "number"),
		"Cycle 4 Calculators: ComputeSmartCraftCost/serializeMapSig survives secret subCraftOverrides & profMap")

	-- H-LIST-23 (Cycle 5): matchesParentProfession & GetRecipeCraftEligibility secret/corrupt guards
	local secretVal = setmetatable({}, {
		__eq = function() error("attempt to compare secret value") end,
		__tostring = function() error("attempt to stringify secret value") end,
	})
	_G.issecretvalue = function(v) return v == secretVal or v == secretTbl end
	_G.issecrettable = function(v) return v == secretTbl end
	local okE1, sp1, pc1 = pcall(ns.GetRecipeCraftEligibility, nil, {}, "tailoring", nil, false)
	local okE2, sp2, pc2 = pcall(ns.GetRecipeCraftEligibility, secretTbl, {}, "tailoring", nil, false)
	local okE3, sp3, pc3 = pcall(ns.GetRecipeCraftEligibility, { prof = "tailoring", skill = 50 }, { tailoring = "bad_skill" }, secretVal, secretTbl, false)
	local okE4, sp4, pc4 = pcall(ns.GetRecipeCraftEligibility, { prof = "tailoring", skill = 50 }, { tailoring = 0 / 0 }, "tailoring", nil, false)
	local okE5, sp5, pc5 = pcall(ns.GetRecipeCraftEligibility, { prof = "tailoring", skill = 50 }, { tailoring = 75 }, "tailoring", nil, false)
	local okSel, bestRec = pcall(ns.SelectBestRecipeForItem, 2996, secretVal, secretTbl, secretTbl)
	_G.issecretvalue = origIsSecretVal
	_G.issecrettable = origIsSecretTbl
	check(okE1 and sp1 == false and pc1 == false, "H-LIST-23: GetRecipeCraftEligibility(nil) returns false, false safely")
	check(okE2 and sp2 == false and pc2 == false, "H-LIST-23: GetRecipeCraftEligibility(SECRET_TBL) returns false, false safely")
	check(okE3 and sp3 == false and pc3 == false, "H-LIST-23: GetRecipeCraftEligibility survives non-numeric skill, secret parentProf, and secret parentProfs")
	check(okE4 and sp4 == true and pc4 == false, "H-LIST-23: GetRecipeCraftEligibility rejects NaN skill safely")
	check(okE5 and sp5 == true and pc5 == true, "H-LIST-23: GetRecipeCraftEligibility preserves normal true, true craft eligibility")
	check(okSel and (bestRec == nil or type(bestRec) == "table"), "H-LIST-23: SelectBestRecipeForItem survives secret parentProf/profMap/parentProfs")
end

-- 13. Vendor Honored (-10%) + Legacy Bartering + Dynamic AH vs Vendor Switching (GetVendorVsAHChoice)
do
	local origFac = _G.UnitFactionGroup
	local origCRep = _G.C_Reputation
	local origGetFacByID = _G.GetFactionInfoByID
	local origDbHonored = db.vendorHonoredDiscount
	local origDbBarter = db.barteringOverride
	local origLiveChar = db.liveVendorBuy
	local origLiveGlob = db.liveVendorBuyGlobal
	local origGetBarter = ns.GetBarteringRank
	local repMap = { [72] = 5, [47] = 5, [69] = 5, [54] = 5, [76] = 5, [81] = 5, [68] = 5, [530] = 5 }

	_G.UnitFactionGroup = function() return "Alliance" end
	_G.C_Reputation = {
		GetFactionDataByID = function(fid)
			return repMap[fid] and { reaction = repMap[fid] } or nil
		end,
	}
	_G.GetFactionInfoByID = nil
	db.vendorHonoredDiscount = nil
	db.barteringOverride = nil
	db.liveVendorBuy = nil
	db.liveVendorBuyGlobal = nil
	ns.GetBarteringRank = function() return 0 end
	ns.InvalidateVendorDiscountCache()

	-- Auto-detection off when below Honored (5 = Friendly)
	check(ns.HasCapitalHonoredDiscount() == false, "Honored discount false at Friendly (5)")
	local br0, hon0, mult0, lbl0 = ns.GetEffectiveVendorDiscount()
	check(br0 == 0 and hon0 == false and math.abs(mult0 - 1.0) < 1e-6 and lbl0 == "Base",
		"Base vendor discount at rank 0 / no Honored")

	-- Auto-detection ON at Honored (6) for Alliance capital
	repMap[72] = 6
	ns.InvalidateVendorDiscountCache()
	check(ns.HasCapitalHonoredDiscount() == true, "Honored discount true when Alliance capital Stormwind >= 6")
	local brH, honH, multH, lblH = ns.GetEffectiveVendorDiscount()
	check(brH == 0 and honH == true and math.abs(multH - 0.90) < 1e-6 and lblH == "Honored -10%",
		"Honored discount applies 0.90x multiplier, got " .. tostring(multH))

	-- Horde capital detection (Orgrimmar = 76)
	_G.UnitFactionGroup = function() return "Horde" end
	repMap[76] = 6
	ns.InvalidateVendorDiscountCache()
	check(ns.HasCapitalHonoredDiscount() == true, "Honored discount true when Horde capital Orgrimmar >= 6")

	-- Combine Honored (-10%) + Legacy Bartering (Rank 1 = -5% -> 0.855x; Rank 2 = -10% -> 0.81x)
	local br1, hon1, mult1 = ns.GetEffectiveVendorDiscount(1, true)
	check(br1 == 1 and hon1 == true and math.abs(mult1 - 0.855) < 1e-6,
		"Honored + Barter 1 combines multiplicatively to 0.855x, got " .. tostring(mult1))
	local br2, hon2, mult2, lbl2 = ns.GetEffectiveVendorDiscount(2, true)
	check(br2 == 2 and hon2 == true and math.abs(mult2 - 0.81) < 1e-6 and lbl2 == "Honored -10% + Barter 2/2",
		"Honored + Barter 2 combines multiplicatively to 0.81x, got " .. tostring(mult2))

	-- Silken Thread (4291, base vendor = 500c = 5s) & Crystal Vial (8925, base vendor = 500c = 5s)
	db.vendorHonoredDiscount = nil
	ns.GetBarteringRank = function() return 0 end
	repMap[76] = 5
	ns.InvalidateVendorDiscountCache()
	check(ns.GetVendorBuyPrice(4291) == 500, "Silken Thread base vendor price = 500c (5s)")
	check(ns.GetVendorBuyPrice(4291, nil, false, 0, true) == 450, "Silken Thread with Honored = 450c (4s50c)")
	check(ns.GetVendorBuyPrice(4291, nil, false, 2, true) == 405, "Silken Thread with Barter 2 + Honored = 405c (4s5c)")
	check(ns.GetVendorBuyPrice(8925, nil, false, 2, true) == 405, "Crystal Vial with Barter 2 + Honored = 405c")

	-- Forcing db.vendorHonoredDiscount = false ignores stale Honored recorded live vendor entry
	local ck = (app and app.charKey) or ns.activeCharKey or ((_G.UnitName and _G.UnitName("player") or "Default") .. "-" .. (_G.GetRealmName and _G.GetRealmName() or "Forever"))
	db.liveVendorBuy = { [ck] = { [4291] = { price = 450, bartering = 0, repDisc = true } } }
	db.vendorHonoredDiscount = false
	ns.InvalidateVendorDiscountCache()
	check(ns.GetVendorBuyPrice(4291) == 500,
		"db.vendorHonoredDiscount=false ignores previously recorded Honored live price and falls back to 500c base (got " .. tostring(ns.GetVendorBuyPrice(4291)) .. ")")
	db.liveVendorBuy = nil

	-- Dynamic GetVendorVsAHChoice switching (4291 Silken Thread, 8925 Crystal Vial)
	db.vendorHonoredDiscount = false
	ns.InvalidateVendorDiscountCache()
	local chAH = ns.GetVendorVsAHChoice(4291, { liveAHUnit = 420 })
	check(chAH.isVendorItem and chAH.route == "ah" and chAH.vendorUnit == 500 and chAH.ahUnit == 420 and chAH.savingsPerUnit == 80,
		"Silken Thread AH 4s20c < Base Vendor 5s -> route='ah' saves 80c")

	local chVend = ns.GetVendorVsAHChoice(4291, { liveAHUnit = 700 })
	check(chVend.isVendorItem and chVend.route == "vendor" and chVend.overpayPerUnit == 200,
		"Silken Thread AH 7s > Base Vendor 5s -> route='vendor' prevents 2s/ea overpay")

	-- Honored flips boundary decision: AH = 480c (4s80c) is cheaper than base 500c, MORE expensive than Honored 450c!
	local chPreHon = ns.GetVendorVsAHChoice(8925, { liveAHUnit = 480, honoredOverride = false, barteringOverride = 0 })
	local chWithHon = ns.GetVendorVsAHChoice(8925, { liveAHUnit = 480, honoredOverride = true, barteringOverride = 0 })
	check(chPreHon.route == "ah" and chWithHon.route == "vendor" and chWithHon.overpayPerUnit == 30,
		"Crystal Vial at 4s80c AH switches from AH (vs 5s base) to Vendor (vs 4s50c Honored, 30c savings)")

	_G.UnitFactionGroup = origFac
	_G.C_Reputation = origCRep
	_G.GetFactionInfoByID = origGetFacByID
	db.vendorHonoredDiscount = origDbHonored
	db.barteringOverride = origDbBarter
	db.liveVendorBuy = origLiveChar
	db.liveVendorBuyGlobal = origLiveGlob
	ns.GetBarteringRank = origGetBarter
	ns.InvalidateVendorDiscountCache()
end

-- 16. Wave 1 regressions: GetTooltipCraftCost (opts={}, unitCraftCost + unitCost fallback) & hoisted SortRows
do
	local origRecipesByOutput = ns.RECIPES_BY_OUTPUT
	local origGetItemCraftOption = ns.GetItemCraftOption
	local receivedOpts = nil
	local callCount = 0

	ns.RECIPES_BY_OUTPUT = {
		[99101] = { { outputItemID = 99101, prof = "alchemy", skill = 1 } },
		[99102] = { { outputItemID = 99102, prof = "alchemy", skill = 1 } },
	}
	ns.GetItemCraftOption = function(id, opts)
		callCount = callCount + 1
		receivedOpts = opts
		if id == 99101 then
			return { unitCraftCost = 4321.6 }
		elseif id == 99102 then
			return { unitCost = 1234.4 }
		end
		return nil
	end
	ns.InvalidatePriceCache()

	local c1 = ns.GetTooltipCraftCost(99101)
	check(c1 == 4322 and type(receivedOpts) == "table" and callCount == 1,
		"GetTooltipCraftCost passes opts={} table and reads opt.unitCraftCost (expected 4322, got " .. tostring(c1) .. ")")
	local c1Cached = ns.GetTooltipCraftCost(99101)
	check(c1Cached == 4322 and callCount == 1,
		"GetTooltipCraftCost memoizes result within same priceCacheEpoch")
	local c2 = ns.GetTooltipCraftCost(99102)
	check(c2 == 1234 and callCount == 2,
		"GetTooltipCraftCost falls back to opt.unitCost when unitCraftCost is nil (expected 1234, got " .. tostring(c2) .. ")")
	ns.InvalidatePriceCache()
	local c1AfterInv = ns.GetTooltipCraftCost(99101)
	check(c1AfterInv == 4322 and callCount == 3,
		"GetTooltipCraftCost memo clears on InvalidatePriceCache")

	ns.RECIPES_BY_OUTPUT = origRecipesByOutput
	ns.GetItemCraftOption = origGetItemCraftOption
	ns.InvalidatePriceCache()

	-- Hoisted ns.SortRows: case-insensitive stringCols with pre-lowercased keys, nil always last, tieCol & numeric sorts
	local rows = {
		{ name = "charlie", label = "charlie", val = 20, tie = 2 },
		{ name = "Alpha", label = "Alpha", val = 10, tie = 1 },
		{ name = "beta", label = "beta", val = nil, tie = 3 },
		{ name = "Delta", label = nil, val = 10, tie = 0 },
	}
	ns.SortRows(rows, "label", true, "tie", { label = true })
	check(rows[1].name == "Alpha" and rows[2].name == "beta" and rows[3].name == "charlie" and rows[4].name == "Delta",
		"Hoisted SortRows sorts stringCols case-insensitively ascending with nil last")
	ns.SortRows(rows, "label", false, "tie", { label = true })
	check(rows[1].name == "charlie" and rows[2].name == "beta" and rows[3].name == "Alpha" and rows[4].name == "Delta",
		"Hoisted SortRows sorts stringCols case-insensitively descending with nil still last")
	ns.SortRows(rows, "val", true, "tie", { label = true })
	check(rows[1].name == "Delta" and rows[2].name == "Alpha" and rows[3].name == "charlie" and rows[4].name == "beta",
		"Hoisted SortRows sorts numeric column ascending using tieCol and keeps nil last")
end

-- 15. R2 Deep Pricing regressions: guarded ClearDECache on targeted InvalidateItemPrices,
--     _evalCache vendorDiscount/vendorCharKey/vendorBuy memoization & BuildRecipeRow fast-path
do
	-- 15a. Guarded InvalidateTooltipEconCache / ClearDECache on targeted price invalidations
	local origClearDE = ns.ClearDECache
	local clearDECalls = 0
	ns.ClearDECache = function()
		clearDECalls = clearDECalls + 1
		if origClearDE then origClearDE() end
	end

	ns.InvalidateTooltipEconCache(999988)
	ns.InvalidateTooltipEconCache({ [999988] = true })
	check(clearDECalls == 0,
		"15a: InvalidateTooltipEconCache(non-DE item) skips ClearDECache (got " .. tostring(clearDECalls) .. ")")

	ns.InvalidateTooltipEconCache({ [999988] = true, [10940] = true }) -- 10940 = Strange Dust (in DE_MAT_INFO)
	check(clearDECalls == 1,
		"15a: InvalidateTooltipEconCache(DE_MAT_INFO item) invokes ClearDECache (got " .. tostring(clearDECalls) .. ")")

	ns.InvalidateTooltipEconCache()
	check(clearDECalls == 2,
		"15a: InvalidateTooltipEconCache() with no args still invokes ClearDECache (got " .. tostring(clearDECalls) .. ")")

	clearDECalls = 0
	ns.InvalidateItemPrices(999988)
	local nonDECalls = clearDECalls
	clearDECalls = 0
	ns.InvalidateItemPrices(10940)
	local deCalls = clearDECalls
	check(deCalls == nonDECalls + 1,
		"15a: InvalidateItemPrices passes ids to InvalidateTooltipEconCache (DE item invokes ClearDECache +1 vs non-DE: "
		.. tostring(deCalls) .. " vs " .. tostring(nonDECalls) .. ")")

	ns.ClearDECache = origClearDE

	-- 15b. _evalCache memoizes vendorDiscount, vendorCharKey, and vendorBuy[id]
	local origEffDisc = ns.GetEffectiveVendorDiscount
	local discCalls = 0
	ns.GetEffectiveVendorDiscount = function(bOv, hOv)
		discCalls = discCalls + 1
		return origEffDisc(bOv, hOv)
	end
	ns.InvalidateVendorDiscountCache()
	ns.BeginEval()
	local ec = ns._evalCache
	local vp1, vl1 = ns.GetVendorBuyPrice(2320) -- Coarse Thread (vendor reagent)
	local vp2, vl2 = ns.GetVendorBuyPrice(2320)
	local vpMiss1 = ns.GetVendorBuyPrice(999987)
	local vpMiss2 = ns.GetVendorBuyPrice(999987)
	check(vp1 ~= nil and vp1 == vp2 and vl1 == vl2 and vpMiss1 == nil and vpMiss2 == nil,
		"15b: GetVendorBuyPrice memoized inside _evalCache returns identical prices for hits and misses")
	check(discCalls == 1 and ec.vendorDiscount ~= nil and ec.vendorCharKey ~= nil
		and ec.vendorBuy[2320] ~= nil and ec.vendorBuy[999987] == false,
		"15b: _evalCache memoizes vendorDiscount (1 call), vendorCharKey, and vendorBuy hits/misses")

	ns.InvalidateEvalItem(ec, 2320)
	check(ec.vendorBuy[2320] == nil,
		"15b: InvalidateEvalItem clears ec.vendorBuy[itemID]")

	ns.InvalidateVendorDiscountCache()
	check(ec.vendorDiscount == nil and next(ec.vendorBuy) == nil,
		"15b: InvalidateVendorDiscountCache clears ec.vendorDiscount and ec.vendorBuy")

	-- 15c. BuildRecipeRow fast-path inside active BeginEval matches cold BuildRecipeRow
	local sampleRec = ns.RECIPES and ns.RECIPES[1]
	if sampleRec then
		local fastRow = ns.BuildRecipeRow(sampleRec, { profMap = {}, repState = {} })
		ns.EndEval()
		local coldRow = ns.BuildRecipeRow(sampleRec, { profMap = {}, repState = {} })
		check(fastRow ~= nil and coldRow ~= nil and fastRow.name == coldRow.name and fastRow.craftCost == coldRow.craftCost,
			"15c: BuildRecipeRow active-_evalCache fast-path matches cold BuildRecipeRow")
	else
		ns.EndEval()
	end
	ns.GetEffectiveVendorDiscount = origEffDisc
	ns.InvalidateVendorDiscountCache()
end

-- 16. Cycle 3 Regressions: #5 stackable unit deposit in BuildProfitSpreadRows,
--     #11 InvalidatePriceCache(nil) global-ids bug & BuildProfitSpreadRows cross-refresh memo,
--     #12 liveVendorSell LRU cap & ClearEquipmentPricingCaches pruning.
do
	-- 16a. #11 InvalidatePriceCache must pass nil (not undeclared global _G.ids) to InvalidateTooltipEconCache
	local origInvTooltip = ns.InvalidateTooltipEconCache
	local origClearDE = ns.ClearDECache
	local capturedTooltipArg = "NOT_CALLED"
	local clearDEHits = 0
	ns.InvalidateTooltipEconCache = function(arg)
		capturedTooltipArg = arg
		return origInvTooltip(arg)
	end
	ns.ClearDECache = function()
		clearDEHits = clearDEHits + 1
		if origClearDE then origClearDE() end
	end
	local origGlobalIds = _G.ids
	_G.ids = { [999999] = true } -- non-DE item; if InvalidatePriceCache passed _G.ids, capturedTooltipArg would be _G.ids
	ns.InvalidatePriceCache()
	_G.ids = origGlobalIds
	ns.InvalidateTooltipEconCache = origInvTooltip
	ns.ClearDECache = origClearDE
	check(capturedTooltipArg == nil and clearDEHits >= 1,
		"16a (#11): InvalidatePriceCache passes nil to InvalidateTooltipEconCache even when _G.ids is set (arg="
		.. tostring(capturedTooltipArg) .. ", ClearDECache calls=" .. tostring(clearDEHits) .. ")")

	-- 16b. #5 GetAHUnitDeposit edge cases (nil/0/>=1/maxStack) & BuildProfitSpreadRows stackable consumables/ammo
	local origGetInfo = _G.GetItemInfo
	local origCGetInfo = _G.C_Item and _G.C_Item.GetItemInfo
	local origGetMkt = ns.GetItemMarketPrice
	local origGetNumListed = ns.GetNumListed
	local origGetDailySold = ns.GetDailySold
	local origGetReagentCost = ns.GetReagentUnitCost
	local origSnapQuery = ns.QueryLocalSnapshot
	local origLiveSell = MerchantMasterDB.liveVendorSell
	MerchantMasterDB.liveVendorSell = {}

	local mockItemInfo = {
		-- Crafted Heavy Shot (8068): stackable ammo (maxStack=200, vendor=0c, numMade=200)
		[8068] = { "Crafted Heavy Shot", nil, 1, 15, 0, "Projectile", "Bullet", 200, "", 132382, 0, 6, 3, 0 },
		-- Minor Healing Potion (118): stackable consumable (maxStack=20, vendor=5c, numMade=1)
		[118]  = { "Minor Healing Potion", nil, 1, 5, 1, "Consumable", "Potion", 20, "", 134829, 5, 0, 1, 0 },
		-- Non-stackable low-vendor BoE craft (maxStack=1, vendor=50c, numMade=1) -> keeps full 100c floor
		[2844] = { "Copper Mace", nil, 1, 10, 5, "Weapon", "One-Handed Maces", 1, "INVTYPE_WEAPON", 133476, 50, 2, 4, 0 },
	}
	local function stubItemInfo(id)
		local row = mockItemInfo[id]
		if row then return unpack(row, 1, 14) end
		return origCGetInfo and origCGetInfo(id) or (origGetInfo and origGetInfo(id))
	end
	_G.GetItemInfo = stubItemInfo
	if _G.C_Item then _G.C_Item.GetItemInfo = stubItemInfo end

	ns.ResetEval()
	ns.InvalidatePriceCache()
	ns.BeginEval()
	local dShotNil = ns.GetAHUnitDeposit(8068, 1, nil)
	local dShotZero = ns.GetAHUnitDeposit(8068, 1, 0)
	local dShot200 = ns.GetAHUnitDeposit(8068, 1, 200)
	local dPotNil = ns.GetAHUnitDeposit(118, 1, nil)
	local dPotOne = ns.GetAHUnitDeposit(118, 1, 1)
	local dMaceOne = ns.GetAHUnitDeposit(2844, 1, 1)
	local dMaceZero = ns.GetAHUnitDeposit(2844, 1, 0)
	ns.EndEval()
	check(math.abs(dShotNil - 0.5) < 0.01 and math.abs(dShotZero - 0.5) < 0.01 and math.abs(dShot200 - 0.5) < 0.01,
		"16b (#5): GetAHUnitDeposit handles nil/0/200 craftYield for maxStack=200 ammo (0.5c/unit)")
	check(math.abs(dPotNil - 5.0) < 0.01 and math.abs(dPotOne - 5.0) < 0.01,
		"16b (#5): GetAHUnitDeposit returns 5.0c/unit for maxStack=20 Minor Healing Potion")
	check(math.abs(dMaceOne - 100.0) < 0.01 and math.abs(dMaceZero - 100.0) < 0.01,
		"16b (#5): GetAHUnitDeposit keeps 100c floor for maxStack=1 non-stackable equipment")

	-- Now verify BuildProfitSpreadRows computes accurate per-unit deposit & profitability for Heavy Shot & Minor Healing Potion
	ns.QueryLocalSnapshot = function() return nil, nil end
	ns.GetNumListed = function(id)
		if id == 8068 or id == 118 or id == 2844 then return 5 end
		return nil
	end
	ns.GetDailySold = function(id)
		if id == 8068 then return 400 end
		if id == 118 then return 25 end
		if id == 2844 then return 2 end
		return nil
	end
	ns.GetItemMarketPrice = function(id)
		if id == 8068 then return 15, "Live AH" end       -- netReal = 14c; craftCost = 5c; dep = 0.5c -> realized = 9c (old 100c dep gave -56c!)
		if id == 118 then return 50, "Live AH" end        -- netReal = 48c; craftCost = 25c; dep = 5c -> realized = 20c (old 100c dep gave -42c!)
		if id == 2844 then return 180, "Live AH" end      -- netReal = 171c; craftCost = 120c; dep = 100c (failProb 0.65 -> 65c) -> realized = -14c (excluded!)
		return origGetMkt(id)
	end
	ns.GetReagentUnitCost = function(id)
		if id == 4364 then return 500, "Live AH", false end -- Coarse Blasting Powder (1x) + Copper Bar (1x) = 1000c / 200 = 5c per Heavy Shot
		if id == 2840 then return 500, "Live AH", false end
		if id == 2447 then return 10, "Live AH", false end  -- Peacebloom (10) + Silverleaf (10) + Empty Vial (5) = 25c per Minor Healing Potion
		if id == 765 then return 10, "Live AH", false end
		if id == 3371 then return 5, "Vendor", true end
		if id == 2678 then return 100, "Live AH", false end
		return 100000, "Live AH", false
	end
	ns.InvalidatePriceCache()

	local shotRows = ns.BuildProfitSpreadRows({
		search = "Heavy Shot",
		profFilter = "engineering",
		subCraftMode = "buy_only",
		applyAHCut = true,
	})
	local shotRow
	for _, r in ipairs(shotRows) do
		if r.itemID == 8068 then shotRow = r; break end
	end
	check(shotRow ~= nil and shotRow.numMade == 200 and shotRow.craftCost == 5 and shotRow.realizedProfit == 9,
		"16b (#5): BuildProfitSpreadRows keeps Crafted Heavy Shot (numMade=200) profitable with 0.5c/unit deposit (realized=" .. tostring(shotRow and shotRow.realizedProfit) .. ")")

	local potRows = ns.BuildProfitSpreadRows({
		search = "Minor Healing Potion",
		profFilter = "alchemy",
		subCraftMode = "buy_only",
		applyAHCut = true,
	})
	local potRow
	for _, r in ipairs(potRows) do
		if r.itemID == 118 then potRow = r; break end
	end
	check(potRow ~= nil and potRow.craftCost == 25 and potRow.realizedProfit == 20,
		"16b (#5): BuildProfitSpreadRows keeps Minor Healing Potion (maxStack=20) profitable with 5c/unit deposit (realized=" .. tostring(potRow and potRow.realizedProfit) .. ")")

	-- 16c. #11 BuildProfitSpreadRows cross-refresh memo persists across EndEval(), isolates mutations, invalidates on epochs
	local h0, m0 = ns.GetProfitSpreadMemoStats()
	local memoOpts = { search = "Minor Healing Potion", profFilter = "alchemy", subCraftMode = "buy_only", applyAHCut = true }
	local rHit1, sHit1 = ns.BuildProfitSpreadRows(memoOpts)
	local h1, m1 = ns.GetProfitSpreadMemoStats()
	check(h1 == h0 + 1 and m1 == m0 and #rHit1 == #potRows and rHit1[1] and rHit1[1].realizedProfit == 20,
		"16c (#11): BuildProfitSpreadRows hits cross-refresh memo across EndEval() (hits " .. tostring(h0) .. "->" .. tostring(h1) .. ")")
	-- Mutating caller rows must not poison cached copy
	rHit1[1].adviceBadge = "MUTATED_BY_CALLER"
	rHit1[1].realizedProfit = -999999
	local rHit2 = ns.BuildProfitSpreadRows(memoOpts)
	check(rHit2[1] and rHit2[1].adviceBadge == nil and rHit2[1].realizedProfit == 20,
		"16c (#11): BuildProfitSpreadRows memo clones rows so caller mutations cannot corrupt cached copy")
	-- Price / recipe / rep epoch invalidations force recompute
	ns.InvalidateRecipeStateCache()
	local _ = ns.BuildProfitSpreadRows(memoOpts)
	local h2, m2 = ns.GetProfitSpreadMemoStats()
	check(m2 == m1 + 1, "16c (#11): InvalidateRecipeStateCache invalidates BuildProfitSpreadRows memo")
	ns.InvalidateReputationCache()
	local _ = ns.BuildProfitSpreadRows(memoOpts)
	local h3, m3 = ns.GetProfitSpreadMemoStats()
	check(m3 == m2 + 1, "16c (#11): InvalidateReputationCache invalidates BuildProfitSpreadRows memo")
	ns.InvalidatePriceCache()
	local _ = ns.BuildProfitSpreadRows(memoOpts)
	local h4, m4 = ns.GetProfitSpreadMemoStats()
	check(m4 == m3 + 1, "16c (#11): InvalidatePriceCache invalidates BuildProfitSpreadRows memo")

	-- 16d. #12 liveVendorSell LRU cap (<= 4096) & ClearEquipmentPricingCaches equipment pruning
	MerchantMasterDB.liveVendorSell = {}
	local origCItemInstant = _G.C_Item and _G.C_Item.GetItemInfoInstant
	local origGlobalInstant = _G.GetItemInfoInstant
	local function synthEquipInfo(id)
		if type(id) == "number" and id >= 910001 and id <= 914300 then
			return "Synth Blade " .. tostring(id), nil, 2, 40, 35, "Weapon", "Swords", 1, "INVTYPE_WEAPON", 135274, 1500, 2, 7, 2
		end
		return stubItemInfo(id)
	end
	local function synthEquipInstant(id)
		if type(id) == "number" and id >= 910001 and id <= 914300 then
			return id, "Weapon", "Swords", "INVTYPE_WEAPON", 135274, 2, 7
		end
		return origCItemInstant and origCItemInstant(id) or (origGlobalInstant and origGlobalInstant(id))
	end
	_G.GetItemInfo = synthEquipInfo
	_G.GetItemInfoInstant = synthEquipInstant
	if _G.C_Item then
		_G.C_Item.GetItemInfo = synthEquipInfo
		_G.C_Item.GetItemInfoInstant = synthEquipInstant
	end
	-- Keep one core catalog consumable in liveVendorSell + flood 4,300 non-catalog equipment items
	ns.SyncLiveVendorSell(118)
	for id = 910001, 914300 do
		ns.SyncLiveVendorSell(id)
	end
	local lvsCount, lvsCap = ns.GetLiveVendorSellCacheStats()
	local lvsActual = 0
	for _ in pairs(MerchantMasterDB.liveVendorSell) do lvsActual = lvsActual + 1 end
	check(lvsActual <= 4096 and lvsCount == lvsActual and lvsCap == 4096,
		"16d (#12): liveVendorSell is LRU-capped <= 4096 after 4,300 inserts (got " .. tostring(lvsActual) .. ")")
	-- Re-insert core item 118 and call ClearEquipmentPricingCaches -> equipment pruned, 118 preserved
	ns.SyncLiveVendorSell(118)
	local eqRes = ns.ClearEquipmentPricingCaches()
	check(eqRes and (eqRes.prunedLiveVendorSell or 0) >= 4000 and MerchantMasterDB.liveVendorSell[118] == 5 and MerchantMasterDB.liveVendorSell[914300] == nil,
		"16d (#12): ClearEquipmentPricingCaches prunes non-catalog equipment from liveVendorSell while preserving core items")

	-- Restore stubs
	_G.GetItemInfo = origGetInfo
	_G.GetItemInfoInstant = origGlobalInstant
	if _G.C_Item then
		_G.C_Item.GetItemInfo = origCGetInfo
		_G.C_Item.GetItemInfoInstant = origCItemInstant
	end
	ns.GetItemMarketPrice = origGetMkt
	ns.GetNumListed = origGetNumListed
	ns.GetDailySold = origGetDailySold
	ns.GetReagentUnitCost = origGetReagentCost
	ns.QueryLocalSnapshot = origSnapQuery
	MerchantMasterDB.liveVendorSell = origLiveSell
	ns.ResetEval()
	ns.InvalidatePriceCache()
end

-- 17. Phase-1 Regressions: CORE-007, CORE-009, CORE-025, CORE-026, CORE-027
do
	-- 17a (CORE-007): InvalidateItemPrices emits "item_prices" (not metadata-only "items")
	local seenReason = nil
	local unreg = ns.RegisterPriceChangeListener and ns.RegisterPriceChangeListener(function(r)
		seenReason = r
	end)
	ns.InvalidateItemPrices(10940)
	if type(unreg) == "function" then unreg() end
	check(seenReason == "item_prices",
		"17a (CORE-007): InvalidateItemPrices emits 'item_prices', got: " .. tostring(seenReason))

	-- 17b (CORE-009): InvalidateVendorDiscountCache clears reagentCost/craftOpt/smartCraft/candidates on uiPriceBank & _evalCache + emits vendor_discount
	local origApp009 = ns.app
	local origUiBank = ns.app and ns.app.uiPriceBank
	local testBank009 = { vendorDiscount = 0.9, vendorBuy = { [2320] = 10 }, reagentCost = { [2320] = 10 }, craftOpt = { [1] = {} }, smartCraft = { [1] = {} }, candidates = { [1] = {} } }
	ns.app = ns.app or {}
	ns.app.uiPriceBank = testBank009
	local seenVD = nil
	local unregVD = ns.RegisterPriceChangeListener and ns.RegisterPriceChangeListener(function(r)
		if r == "vendor_discount" then seenVD = true end
	end)
	ns.InvalidateVendorDiscountCache()
	if type(unregVD) == "function" then unregVD() end
	check(testBank009.vendorDiscount == nil and next(testBank009.reagentCost) == nil and next(testBank009.craftOpt) == nil
		and next(testBank009.smartCraft) == nil and next(testBank009.candidates) == nil and seenVD == true,
		"17b (CORE-009): InvalidateVendorDiscountCache clears derived uiPriceBank tables and notifies vendor_discount")
	testBank009.craftOpt[2], testBank009.smartCraft[2], testBank009.candidates[2] = {}, {}, {}
	ns.app.uiPriceBank = testBank009
	ns.InvalidateCraftDecisionCache(nil)
	check(next(testBank009.craftOpt) == nil and next(testBank009.smartCraft) == nil and next(testBank009.candidates) == nil,
		"17b (CORE-009): InvalidateCraftDecisionCache(nil) clears craftOpt/smartCraft/candidates on app.uiPriceBank")
	if origApp009 then origApp009.uiPriceBank = origUiBank end
	ns.app = origApp009

	-- 17c (CORE-026): PushEvalOpts / IsAllCharsCraftableActive honors opts.currentCharOnly = true
	local db = ns.GetDB()
	local origAllChars = db.craftableAllChars
	local origKnownOnly = db.knownRecipesOnly
	db.craftableAllChars = true
	db.knownRecipesOnly = true
	local tok = ns.PushEvalOpts({ currentCharOnly = true })
	check(tok ~= nil and ns.IsAllCharsCraftableActive() == false,
		"17c (CORE-026): PushEvalOpts({ currentCharOnly = true }) pushes token and disables IsAllCharsCraftableActive()")
	ns.PopEvalOpts(tok)
	check(ns.IsAllCharsCraftableActive() == true,
		"17c (CORE-026): PopEvalOpts restores IsAllCharsCraftableActive() == true")
	db.craftableAllChars = origAllChars
	db.knownRecipesOnly = origKnownOnly

	-- 17d (CORE-026): BuildCrateTooltipData memo invalidates when priceItemRevision or db.rewards changes
	local crate1 = ns.CRATES and ns.CRATES[1]
	if crate1 and ns.BuildCrateTooltipData then
		local t1 = ns.BuildCrateTooltipData(crate1)
		ns.priceItemRevision = (ns.priceItemRevision or 1) + 1
		local t2 = ns.BuildCrateTooltipData(crate1)
		check(t1 ~= nil and t2 ~= nil and t1 ~= t2,
			"17d (CORE-026): BuildCrateTooltipData invalidates memo when priceItemRevision bumps")
	end

	-- 17e (CORE-027): BuildProfitSpreadRows passes opts.priceBank to BeginEval, hashes priceBank/GetDynamicAHCut, skips caching on mid-run liveVendorSellEpoch bump
	ns.InvalidateProfitSpreadCache()
	local origDynCut = ns.GetDynamicAHCut
	local dynCutVal = 0.05
	ns.GetDynamicAHCut = function() return dynCutVal end
	local bankA, bankB = {}, {}
	local _, _ = ns.BuildProfitSpreadRows({ priceBank = bankA, profMap = {}, repState = {} })
	local h1, m1 = ns.GetProfitSpreadMemoStats()
	local _, _ = ns.BuildProfitSpreadRows({ priceBank = bankA, profMap = {}, repState = {} })
	local h2, m2 = ns.GetProfitSpreadMemoStats()
	check(h2 == h1 + 1 and m2 == m1,
		"17e (CORE-027): BuildProfitSpreadRows hits memo on identical priceBank")
	local _, _ = ns.BuildProfitSpreadRows({ priceBank = bankB, profMap = {}, repState = {} })
	local h3, m3 = ns.GetProfitSpreadMemoStats()
	check(m3 == m2 + 1,
		"17e (CORE-027): BuildProfitSpreadRows misses memo when opts.priceBank identity changes")
	dynCutVal = 0.15
	local _, _ = ns.BuildProfitSpreadRows({ priceBank = bankB, profMap = {}, repState = {} })
	local h4, m4 = ns.GetProfitSpreadMemoStats()
	check(m4 == m3 + 1,
		"17e (CORE-027): BuildProfitSpreadRows invalidates memo when GetDynamicAHCut() changes")
	ns.GetDynamicAHCut = origDynCut
	ns.InvalidateProfitSpreadCache()

	-- 17f (CORE-025): GetItemCostBasis rejects NaN, inf, and secret values cleanly
	local origSec25 = _G.issecretvalue
	local secretTok = {}
	_G.issecretvalue = function(v) return v == secretTok end
	local uSec = ns.GetItemCostBasis(secretTok)
	local uNaN = ns.GetItemCostBasis(0 / 0)
	local uInf = ns.GetItemCostBasis(math.huge)
	check(uSec == nil and uNaN == nil and uInf == nil,
		"17f (CORE-025): GetItemCostBasis safely rejects secret, NaN, and Inf itemIDs")
	_G.issecretvalue = origSec25
end

-- 18. Phase-2 (P1) Performance regressions: CORE-033, CORE-034, CORE-035 invalidators
do
	-- 18a (CORE-033): BeginEval charProfs memoization + scalar knownInfoByMode/knownRecByMode keys
	local origActiveChar = ns.activeChar
	local origChars = db.chars
	local origAllChars = db.craftableAllChars
	local altChar = {
		name = "AltCrafter",
		realm = "Forever",
		economy = "Normal-Horde",
		profs = { alchemy = 300 },
		knownSpells = { [17187] = true },
	}
	ns.activeChar = {
		name = "MainChar",
		realm = "Forever",
		economy = "Normal-Horde",
		profs = { tailoring = 225 },
		knownSpells = { [3813] = true },
	}
	db.chars = { ["AltCrafter-Forever"] = altChar }
	db.craftableAllChars = true

	ns.BeginEval()
	local ec = ns._evalCache
	check(type(ec) == "table" and type(ec.charProfs) == "table",
		"18a (CORE-033): BeginEval initializes ec.charProfs table")
	local cp1 = ns.GetCharProfessions(altChar)
	local cp2 = ns.GetCharProfessions(altChar)
	check(rawequal(cp1, cp2) and cp1.alchemy == 300,
		"18a (CORE-033): GetCharProfessions memoizes per character in ec.charProfs")

	-- Temporary wrappers (like Professor_Engine) must hit scalar spellID cache for BOTH known=true and known=false
	local wKnown1 = { spellID = 3813, name = "Small Silk Pack", prof = "tailoring", skill = 150 }
	local wKnown2 = { spellID = 3813, name = "Small Silk Pack", prof = "tailoring", skill = 150 }
	local wAlt1 = { spellID = 17187, name = "Transmute: Arcanite", prof = "alchemy", skill = 275 }
	local wAlt2 = { spellID = 17187, name = "Transmute: Arcanite", prof = "alchemy", skill = 275 }
	local wUnk1 = { spellID = 987654, name = "Unknown Test Craft", prof = "tailoring", skill = 1 }
	local wUnk2 = { spellID = 987654, name = "Unknown Test Craft", prof = "tailoring", skill = 1 }
	check(ns.IsRecipeKnown(wKnown1, { currentCharOnly = true }) == true, "18a: temporary known wrapper resolves true")
	check(ns.IsRecipeKnown(wKnown2, { currentCharOnly = true }) == true, "18a: second temporary known wrapper hits cache")
	check(ns.IsRecipeKnown(wAlt1, { craftableAllChars = true }) == true, "18a: alt-known alchemy recipe resolves true via memoized charProfs")
	check(ns.IsRecipeKnown(wAlt2, { craftableAllChars = true }) == true, "18a: second alt-known wrapper hits scalar all-mode cache")
	check(ns.IsRecipeKnown(wUnk1, { currentCharOnly = true }) == false, "18a: temporary unknown wrapper resolves false")
	check(ns.IsRecipeKnown(wUnk2, { currentCharOnly = true }) == false, "18a: second temporary unknown wrapper hits cached false")
	check(ec.knownRecByMode.self[3813] == true and ec.knownRecByMode.self[987654] == false
		and ec.knownRecByMode.all[17187] == true
		and ec.knownInfoByMode.self[3813] ~= nil and ec.knownInfoByMode.self[wKnown1] == nil and ec.knownInfoByMode.self[wKnown2] == nil,
		"18a (CORE-033): knownInfoByMode/knownRecByMode keyed by scalar spellID without leaking temp wrapper tables")
	local outOnly1 = { outputItemID = 555123, prof = "tailoring", name = "NoSpell" }
	local outOnly2 = { outputItemID = 555123, prof = "tailoring", name = "NoSpell" }
	local infoOut1 = ns.GetRecipeKnownInfo(outOnly1, { currentCharOnly = true })
	local infoOut2 = ns.GetRecipeKnownInfo(outOnly2, { currentCharOnly = true })
	check(rawequal(infoOut1, infoOut2) and ec.knownInfoByMode.self["out:555123:tailoring"] == infoOut1,
		"18a (CORE-033): outputItemID fallback uses stable scalar key")
	ns.EndEval()

	ns.activeChar = origActiveChar
	db.chars = origChars
	db.craftableAllChars = origAllChars

	-- 18b (CORE-034): BuildReputationOverview wraps key calc in BeginEval, caches scanLiveFactionMap on repStateEpoch,
	-- and runs lightweight post-miss epoch stamp instead of 3x uncached WoW API scans
	local origCRep34 = _G.C_Reputation
	local origGetProfs34 = _G.GetProfessions
	local origCCur34 = _G.C_CurrencyInfo
	local numFactionsCalls, merchantFacCalls, catalogFacCalls, getProfCalls, getFavorCalls = 0, 0, 0, 0, 0
	_G.C_Reputation = {
		GetFactionDataByID = function(fid)
			if fid == ns.FACTION_HORDE or fid == ns.FACTION_ALLIANCE then
				merchantFacCalls = merchantFacCalls + 1
				return { name = "Durotar Supply and Logistics", reaction = 5, currentReactionThreshold = 3000, nextReactionThreshold = 9000, currentStanding = 4500 }
			end
			if fid == 59 then catalogFacCalls = catalogFacCalls + 1 end
			return { reaction = 4 }
		end,
		GetNumFactions = function()
			numFactionsCalls = numFactionsCalls + 1
			return 1
		end,
		GetFactionDataByIndex = function()
			return { factionID = 59, name = "Thorium Brotherhood", reaction = 5 }
		end,
	}
	_G.GetProfessions = function(...)
		getProfCalls = getProfCalls + 1
		if origGetProfs34 then return origGetProfs34(...) end
	end
	_G.C_CurrencyInfo = {
		GetCurrencyInfo = function(cid)
			if cid == ns.FAVOR_CURRENCY_ID then
				getFavorCalls = getFavorCalls + 1
				return { quantity = 250, iconFileID = 133784 }
			end
			if origCCur34 and origCCur34.GetCurrencyInfo then
				return origCCur34.GetCurrencyInfo(cid)
			end
		end,
	}
	ns.InvalidateReputationCache()
	ns.InvalidatePriceCache()

	-- Cold MISS: key calc + impl share one BeginEval(), post-miss uses lightweight epochStamp -> 1x each WoW API scan (not 3x!)
	local ovMiss = ns.BuildReputationOverview({ profFilter = "all", unlockFilter = "all", rankFilter = 0 })
	check(type(ovMiss) == "table" and numFactionsCalls == 1,
		"18b (CORE-034): cold BuildReputationOverview scans live factions once (got " .. tostring(numFactionsCalls) .. ")")
	check(merchantFacCalls == 1 and catalogFacCalls == 1,
		"18b (CORE-034): cold BuildReputationOverview queries Merchant/Catalog factions once, not 3x (got "
		.. tostring(merchantFacCalls) .. "/" .. tostring(catalogFacCalls) .. ")")
	check(getProfCalls == 1,
		"18b (CORE-034): cold BuildReputationOverview queries GetProfessions once via eval cache (got " .. tostring(getProfCalls) .. ")")
	check(getFavorCalls == 1,
		"18b (CORE-034): cold BuildReputationOverview queries GetFavorBalance once via eval cache (got " .. tostring(getFavorCalls) .. ")")

	-- Warm HIT: scanLiveFactionMap stays cached behind ns.repStateEpoch (0 extra GetNumFactions calls!)
	local ovHit = ns.BuildReputationOverview({ profFilter = "all", unlockFilter = "all", rankFilter = 0 })
	check(type(ovHit) == "table" and numFactionsCalls == 1,
		"18b (CORE-034): warm BuildReputationOverview hit makes 0 GetNumFactions scans (got " .. tostring(numFactionsCalls) .. ")")
	check(getProfCalls == 2 and getFavorCalls == 2,
		"18b (CORE-034): warm BuildReputationOverview hit evaluates key once cleanly")

	-- InvalidateReputationCache bumps repStateEpoch and clears liveFactionCache
	ns.InvalidateReputationCache()
	local _ = ns.GetMerchantReputation()
	check(numFactionsCalls == 2,
		"18b (CORE-034): InvalidateReputationCache invalidates cached scanLiveFactionMap (got " .. tostring(numFactionsCalls) .. ")")

	_G.C_Reputation = origCRep34
	_G.GetProfessions = origGetProfs34
	_G.C_CurrencyInfo = origCCur34
	ns.InvalidateReputationCache()

	-- 18c (CORE-035): Cascading invalidator deduplication (1x downstream calls, 1x recipeStateEpoch bump)
	local origInvRepOv = ns.InvalidateReputationOverviewCache
	local origInvSpread = ns.InvalidateProfitSpreadCache
	local origInvMP = ns.MP and ns.MP.InvalidateSolveCache
	local cRepOv, cSpread, cMP = 0, 0, 0
	ns.InvalidateReputationOverviewCache = function(...)
		cRepOv = cRepOv + 1
		return origInvRepOv(...)
	end
	ns.InvalidateProfitSpreadCache = function(...)
		cSpread = cSpread + 1
		if origInvSpread then return origInvSpread(...) end
	end
	if ns.MP and origInvMP then
		ns.MP.InvalidateSolveCache = function(...)
			cMP = cMP + 1
			return origInvMP(...)
		end
	end

	-- InvalidateCrateTooltipCache is scoped solely to crateTooltipMemo (0 downstream cascades, 0 epoch bumps)
	local ep0 = ns.recipeStateEpoch or 1
	ns.InvalidateCrateTooltipCache()
	check((ns.recipeStateEpoch or 1) == ep0 and cRepOv == 0 and cSpread == 0 and cMP == 0,
		string.format("18c (CORE-035): InvalidateCrateTooltipCache does not cascade (ep=%d->%d, rep=%d, spread=%d, mp=%d)",
			ep0, ns.recipeStateEpoch or 1, cRepOv, cSpread, cMP))

	-- InvalidateItemPrices runs downstream invalidators exactly 1x and bumps recipeStateEpoch 1x (not 3x/4x)
	cRepOv, cSpread, cMP = 0, 0, 0
	local ep1 = ns.recipeStateEpoch or 1
	ns.InvalidateItemPrices({ 10940 })
	check((ns.recipeStateEpoch or 1) == ep1 + 1 and cRepOv == 1 and cSpread == 1 and (not origInvMP or cMP == 1),
		string.format("18c (CORE-035): InvalidateItemPrices cascades exactly 1x (ep+%d, rep=%d, spread=%d, mp=%d)",
			(ns.recipeStateEpoch or 1) - ep1, cRepOv, cSpread, cMP))

	-- InvalidatePriceCache runs downstream invalidators exactly 1x and bumps recipeStateEpoch 1x
	cRepOv, cSpread, cMP = 0, 0, 0
	local ep2 = ns.recipeStateEpoch or 1
	ns.InvalidatePriceCache({ suppressNotify = true })
	check((ns.recipeStateEpoch or 1) == ep2 + 1 and cRepOv == 1 and cSpread == 1 and (not origInvMP or cMP == 1),
		string.format("18c (CORE-035): InvalidatePriceCache cascades exactly 1x (ep+%d, rep=%d, spread=%d, mp=%d)",
			(ns.recipeStateEpoch or 1) - ep2, cRepOv, cSpread, cMP))

	ns.InvalidateReputationOverviewCache = origInvRepOv
	ns.InvalidateProfitSpreadCache = origInvSpread
	if ns.MP and origInvMP then ns.MP.InvalidateSolveCache = origInvMP end
end

-- 19. Phase 3 regressions: AH-038-DE (dynamic AH cut, cross-economy DE pricing, memo rev/invalidation)
--     and AH-045 (partial-price minNetCopper=0, secret aura skip, localized itemSpellName, auraOnly/live-API DB guard, broken ternary fix)
do
	local origDynCut = ns.GetDynamicAHCut
	local origCanPrice = ns.GetCanonicalItemPrice
	local origMktPrice = ns.GetItemMarketPrice
	local origFbPrice = ns.GetFallbackMarketPrice
	local origCUA = _G.C_UnitAuras
	local origUB = _G.UnitBuff
	local origUA = _G.UnitAura
	local origSecVal = _G.issecretvalue
	local origSecTbl = _G.issecrettable
	local origCItemGIS = _G.C_Item and _G.C_Item.GetItemSpell
	local origDHAS = MerchantMasterDB.disenchantHelperAS
	local origDCAS = MerchantMasterDB.disenchantCrafterArcaneSalvager

	-- 19a (AH-038-DE): Dynamic AH cut (Faction 5% vs Neutral 15% vs explicit override) + cross-economy isolation + memo revision
	ns.ClearDECache()
	MerchantMasterDB.deObservations = nil
	local econMatPrices = {
		["Normal:Horde"]   = { [10940] = 1000, [10938] = 2000 },
		["Normal:Neutral"] = { [10940] = 3000, [10938] = 6000 },
	}
	ns.GetCanonicalItemPrice = function(id, econOv)
		local ek = econOv or "Normal:Horde"
		local p = econMatPrices[ek] and econMatPrices[ek][id]
		if p then return { price = p, source = "Test-" .. ek } end
		return { price = nil, source = nil }
	end
	ns.GetFallbackMarketPrice = function(id, econOv)
		if econOv then
			local p = econMatPrices[econOv] and econMatPrices[econOv][id]
			if p then return p, "FB-" .. econOv end
			return nil, nil
		end
		return origFbPrice(id)
	end
	-- 90001: Uncommon ilvl 12 armor -> 80% 1-2 Strange Dust (avg 1.2) + 20% 1-2 Lesser Magic Essence (avg 0.3)
	-- Horde gross = 1.2*1000 + 0.3*2000 = 1800 -> 5% cut = 1710
	-- Neutral gross = 1.2*3000 + 0.3*6000 = 5400 -> 15% cut = 4590
	local bdHorde = ns.GetItemDEBreakdown(90001, nil, true, nil, "Normal:Horde")
	local bdNeutral = ns.GetItemDEBreakdown(90001, nil, true, nil, "Normal:Neutral")
	local bdCustomCut = ns.GetItemDEBreakdown(90001, nil, true, nil, "Normal:Horde", 0.20)
	check(bdHorde and bdHorde.grossCopper == 1800 and bdHorde.netCopper == 1710 and math.abs((bdHorde.ahCutRate or 0) - 0.05) < 1e-6,
		string.format("AH-038-DE: Horde DE breakdown uses 5%% cut (gross=%s, net=%s, cut=%s)",
			tostring(bdHorde and bdHorde.grossCopper), tostring(bdHorde and bdHorde.netCopper), tostring(bdHorde and bdHorde.ahCutRate)))
	check(bdNeutral and bdNeutral.grossCopper == 5400 and bdNeutral.netCopper == 4590 and math.abs((bdNeutral.ahCutRate or 0) - 0.15) < 1e-6,
		string.format("AH-038-DE: Neutral DE breakdown uses Neutral prices + 15%% cut (gross=%s, net=%s, cut=%s)",
			tostring(bdNeutral and bdNeutral.grossCopper), tostring(bdNeutral and bdNeutral.netCopper), tostring(bdNeutral and bdNeutral.ahCutRate)))
	check(bdCustomCut and bdCustomCut.netCopper == 1440 and math.abs((bdCustomCut.ahCutRate or 0) - 0.20) < 1e-6,
		"AH-038-DE: Explicit ahCutOverride=0.20 yields 80% netCopper (1440)")

	local fastHorde = ns.GetFastDEExpectedValue(4, 2, 12, false, true, "Normal:Horde")
	local fastNeutral = ns.GetFastDEExpectedValue(4, 2, 12, false, true, "Normal:Neutral")
	local fastCustom = ns.GetFastDEExpectedValue(4, 2, 12, false, true, "Normal:Horde", 0.20)
	check(fastHorde == 1710 and fastNeutral == 4590 and fastCustom == 1440,
		string.format("AH-038-DE: GetFastDEExpectedValue isolates econ & dynamic cut (H=%s N=%s C=%s)",
			tostring(fastHorde), tostring(fastNeutral), tostring(fastCustom)))

	-- GetItemDEValue forwards econOverride & ahCutOverride
	local valNeut, grossNeut = ns.GetItemDEValue(90001, nil, true, nil, "Normal:Neutral")
	check(valNeut == 4590 and grossNeut == 5400, "AH-038-DE: GetItemDEValue forwards econOverride & dynamic cut")

	-- GetDEMaterialPriceCoverage respects econOverride
	local covNeut = ns.GetDEMaterialPriceCoverage("Normal:Neutral")
	check(covNeut and covNeut.priced == 2 and covNeut.missing == (covNeut.total - 2),
		"AH-038-DE: GetDEMaterialPriceCoverage(econOverride) counts strictly Neutral priced mats (got " .. tostring(covNeut and covNeut.priced) .. ")")

	-- InvalidateDEItem(matID) clears BOTH deBreakdownMemo and deFastValMemo
	econMatPrices["Normal:Neutral"][10940] = 4000
	-- Without invalidation, memo stays warm; calling InvalidateDEItem(10940) must clear fastValMemo too
	ns.InvalidateDEItem(10940)
	local fastNeutralAfter = ns.GetFastDEExpectedValue(4, 2, 12, false, true, "Normal:Neutral")
	-- 1.2*4000 + 0.3*6000 = 6600 * 0.85 = 5610
	check(fastNeutralAfter == 5610,
		"AH-038-DE: InvalidateDEItem(DE_MAT_INFO) clears deFastValMemo (expected 5610, got " .. tostring(fastNeutralAfter) .. ")")

	-- GetPriceDataRevision bump invalidates memos automatically without ClearDECache
	econMatPrices["Normal:Neutral"][10940] = 5000
	ns.InvalidateItemPrices({ 10940 })
	local bdAfterRev = ns.GetItemDEBreakdown(90001, nil, true, nil, "Normal:Neutral")
	local fastAfterRev = ns.GetFastDEExpectedValue(4, 2, 12, false, true, "Normal:Neutral")
	-- 1.2*5000 + 0.3*6000 = 7800 * 0.85 = 6630
	check(bdAfterRev and bdAfterRev.netCopper == 6630 and fastAfterRev == 6630,
		"AH-038-DE: GetPriceDataRevision bump auto-invalidates deBreakdownMemo & deFastValMemo (got " .. tostring(fastAfterRev) .. ")")

	-- 19b (AH-045a): Partial-price item sets minGrossCopper=0 and minNetCopper=0 (never > netCopper)
	ns.GetCanonicalItemPrice = origCanPrice
	ns.GetFallbackMarketPrice = origFbPrice
	local saved10938 = matPrices[10938]
	local saved10940 = matPrices[10940]
	matPrices[10940] = 1000
	matPrices[10938] = false -- unpriced
	ns.InvalidatePriceCache()
	local bdPartial = ns.GetItemDEBreakdown(90001, nil, true)
	check(bdPartial and bdPartial.missingPriceCount == 1
		and bdPartial.minGrossCopper == 0 and bdPartial.minNetCopper == 0
		and bdPartial.minNetCopper <= bdPartial.netCopper,
		string.format("AH-045: Partial-price item forces minRollGross=0 (minNet=%s, net=%s, missing=%s)",
			tostring(bdPartial and bdPartial.minNetCopper), tostring(bdPartial and bdPartial.netCopper),
			tostring(bdPartial and bdPartial.missingPriceCount)))
	matPrices[10938] = saved10938
	matPrices[10940] = saved10940
	ns.InvalidatePriceCache()

	-- 19c (AH-045b): IsArcaneSalvagerActive skips secret auras, checks localized itemSpellName, and guards DB fallback
	local SECRET_AURA_OBJ = {}
	local SECRET_NAME = "__secret_aura_name__"
	_G.issecrettable = function(t) return t == SECRET_AURA_OBJ end
	_G.issecretvalue = function(v) return v == SECRET_NAME end
	_G.UnitBuff = nil
	_G.UnitAura = nil
	MerchantMasterDB.disenchantHelperAS = false
	MerchantMasterDB.disenchantCrafterArcaneSalvager = false
	_G.C_UnitAuras = {
		GetBuffDataByIndex = function(_, idx)
			if idx == 1 then return SECRET_AURA_OBJ end
			if idx == 2 then return { name = "Arcane Intellect", spellId = 1459 } end
			if idx == 3 then return { name = "Boosted Disenchanting", spellId = 999986 } end
			return nil
		end,
	}
	check(ns.IsArcaneSalvagerActive(nil) == true,
		"AH-045: IsArcaneSalvagerActive skips secret aura at slot 1 and finds Arcane Salvager at slot 3 (C_UnitAuras)")

	_G.C_UnitAuras = nil
	_G.UnitBuff = function(_, idx)
		if idx == 1 then return SECRET_NAME, nil, nil, nil, nil, nil, nil, nil, nil, 12345 end
		if idx == 2 then return "Arcane Salvager", nil, nil, nil, nil, nil, nil, nil, nil, 999985 end
		return nil
	end
	check(ns.IsArcaneSalvagerActive(nil) == true,
		"AH-045: IsArcaneSalvagerActive skips secret aura name at slot 1 and finds Arcane Salvager at slot 2 (UnitBuff)")

	-- Localized itemSpellName matched via GetAuraDataBySpellName
	_G.UnitBuff = nil
	_G.C_Item.GetItemSpell = function(id)
		if id == ns.DE_ARCANE_SALVAGER_ITEM_ID then return "Recyclage arcanique", 777777 end
		return nil
	end
	ns.ClearDECache()
	_G.C_UnitAuras = {
		GetAuraDataBySpellName = function(_, name)
			if name == "Recyclage arcanique" then return { name = "Recyclage arcanique", spellId = 777777 } end
			return nil
		end,
	}
	check(ns.IsArcaneSalvagerActive(nil) == true,
		"AH-045: IsArcaneSalvagerActive checks localized itemSpellName in GetAuraDataBySpellName")

	-- Live aura APIs confirm 0 matching buffs -> MUST return false even if DB toggles are true
	MerchantMasterDB.disenchantHelperAS = true
	MerchantMasterDB.disenchantCrafterArcaneSalvager = true
	_G.C_UnitAuras = {
		GetBuffDataByIndex = function(_, idx)
			if idx == 1 then return { name = "Arcane Intellect", spellId = 1459 } end
			return nil
		end,
	}
	check(ns.IsArcaneSalvagerActive(nil) == false,
		"AH-045: IsArcaneSalvagerActive returns false when live aura APIs confirm 0 AS buffs despite DB toggles")

	-- auraOnly=true skips DB fallback even when aura APIs are nil; auraOnly=nil preserves DB fallback when APIs are nil
	_G.C_UnitAuras = nil
	check(ns.IsArcaneSalvagerActive(nil, true) == false,
		"AH-045: IsArcaneSalvagerActive(nil, true) skips DB fallback when aura APIs are nil")
	check(ns.IsArcaneSalvagerActive(nil) == true,
		"AH-045: IsArcaneSalvagerActive(nil) preserves DB fallback when aura APIs are nil")

	-- 19d (AH-045d): Broken ternary fix -- explicit false in salvagerEligibleByMat prevents dividing fixed 2x drops by 1.20
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
	stubItems[90099] = { "Synthetic Fixed 2x Helm", nil, 3, 58, 53, "Armor", "Plate", 1, "INVTYPE_HEAD", 1, 500, 4, 4 }
	local origGetProf = ns.GetItemDEProfile
	ns.GetItemDEProfile = function(id, lnk, hm)
		if id == 90099 then
			return {
				{ matID = 14344, matRate = 1.0, minAmount = 2, maxAmount = 2, amountOfMats = 2.0 },
			}, nil, { classID = 4, quality = 3, ilvl = 58 }, false, nil
		end
		return origGetProf(id, lnk, hm)
	end
	for _ = 1, 3 do
		ns.RecordDEObservation(90099, { [14344] = 2 }, { arcaneSalvager = true, source = "helper" })
	end
	local obs90099 = ns.GetDEObservationStats(90099, nil, nil, { classID = 4, quality = 3, ilvl = 58 })
	ns.GetItemDEProfile = origGetProf
	stubItems[90099] = nil
	check(obs90099 and obs90099.mats[14344] and math.abs((obs90099.mats[14344].avgQty or 0) - 2.0) < 1e-6,
		"AH-045: Fixed 2-2 outcome (salvagerEligibleByMat[matID]==false) is not divided by 1.20 under AS (got "
		.. tostring(obs90099 and obs90099.mats[14344] and obs90099.mats[14344].avgQty) .. ")")

	ns.GetDynamicAHCut = origDynCut
	ns.GetCanonicalItemPrice = origCanPrice
	ns.GetItemMarketPrice = origMktPrice
	ns.GetFallbackMarketPrice = origFbPrice
	_G.C_UnitAuras = origCUA
	_G.UnitBuff = origUB
	_G.UnitAura = origUA
	_G.issecretvalue = origSecVal
	_G.issecrettable = origSecTbl
	if _G.C_Item then _G.C_Item.GetItemSpell = origCItemGIS end
	MerchantMasterDB.disenchantHelperAS = origDHAS
	MerchantMasterDB.disenchantCrafterArcaneSalvager = origDCAS
	MerchantMasterDB.deObservations = nil
	ns.ClearDECache()
end

-- Clean up learner state & restore stubs
MerchantMasterDB.deObservations = nil
MerchantMasterDB.deItemMetaCache = nil
_G.C_Item = origCItem
_G.GetItemInfo = origGetItemInfo
ns.GetItemMarketPrice = origGetItemMarketPrice
ns.GetFallbackMarketPrice = origGetFallbackMarketPrice
ns.InvalidatePriceCache()

print("test_de_and_pricing: PASS (" .. n .. " assertions)")
