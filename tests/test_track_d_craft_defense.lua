-- Track D Cross-Addon Craft-Feeder Guards & DE/Vendor Hard Floors Test Suite
-- Pure ASCII, OP_SETGLOBAL == 0, dual-CWD safe (repo root or tests/).
-- Covers T-D09..T-D12 + all 9 Track D model modules.

local _src = debug.getinfo(1, "S").source
if _src:sub(1, 1) == "@" then _src = _src:sub(2) end
local testsDir = _src:match("^(.*[/\\])") or "./"
local addonDir = (testsDir == "./" or testsDir == ".\\") and "../" or (testsDir .. "../")

local ns, _, hostEnv = dofile(testsDir .. "host_fixture.lua")
addonDir = hostEnv.addonDir or addonDir

local localChecks = 0
local function assertD(cond, msg)
    localChecks = localChecks + 1
    if not cond then
        error("ASSERTION FAILED [" .. localChecks .. "]: [TrackD] " .. tostring(msg), 2)
    end
end

local function approxEq(a, b, eps)
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-4)
end

-- Base32 encoder matching MerchantMaster snapshot wire format (standard Lua tonumber(..., 32))
local B32 = "0123456789abcdefghijklmnopqrstuv"
local function encodeB32(n)
    n = math.floor((tonumber(n) or 0) + 0.5)
    if n <= 0 then return "0" end
    local t = {}
    while n > 0 do
        local r = n % 32
        t[#t + 1] = B32:sub(r + 1, r + 1)
        n = math.floor(n / 32)
    end
    local out = {}
    for i = #t, 1, -1 do out[#out + 1] = t[i] end
    return table.concat(out)
end

local function mkSeries(startKey, vals)
    local p = { encodeB32(startKey) }
    for i = 1, #vals do p[#p + 1] = encodeB32(vals[i]) end
    return table.concat(p, ",")
end

local function mkFlat(startKey, count, val)
    local p = { encodeB32(startKey) }
    for _ = 1, count do p[#p + 1] = encodeB32(val) end
    return table.concat(p, ",")
end

local function mkDepth(tiers)
    local p = {}
    for i = 1, #tiers do
        p[#p + 1] = encodeB32(tiers[i][1]) .. "," .. encodeB32(tiers[i][2])
    end
    return table.concat(p, "|")
end

local function ingestSnap(econKey, nowSec, items)
    hostEnv.setFixtureNow(nowSec)
    hostEnv.setMockAddon("MerchantMaster_Snapshots", { enabled = true, loaded = true, memKB = 512.0, version = "1.0.0" })
    if ns.snapshotRaw then ns.snapshotRaw[econKey] = nil end
    if ns.snapshotParsed then ns.snapshotParsed[econKey] = nil end
    local endDay = math.floor(nowSec / 86400)
    local startDay = endDay - 7
    local endHour = math.floor(nowSec / 3600)
    local latestP, h24P, h7dP, depthP, velP = {}, {}, {}, {}, {}
    for i = 1, #items do
        local s = items[i]
        latestP[#latestP + 1] = string.format("%d:%s,%s,%s,%s,%s,%s",
            s.id,
            encodeB32(s.spot or 0),
            encodeB32(s.mkt or s.spot or 0),
            encodeB32(s.hist or s.mkt or s.spot or 0),
            encodeB32(s.qty or 0),
            encodeB32(s.numA ~= nil and s.numA or 6),
            encodeB32(0))
        if type(s.h24) == "table" and #s.h24 > 0 then
            h24P[#h24P + 1] = tostring(s.id) .. ":" .. mkSeries(endHour - (#s.h24 - 1), s.h24)
        elseif s.spot and s.spot > 0 then
            h24P[#h24P + 1] = tostring(s.id) .. ":" .. mkFlat(endHour - 23, 24, s.spot)
        end
        if type(s.h7d) == "table" and #s.h7d > 0 then
            h7dP[#h7dP + 1] = tostring(s.id) .. ":" .. mkSeries(endDay - (#s.h7d - 1), s.h7d)
        elseif s.mkt and s.mkt > 0 and s.noH7d ~= true then
            h7dP[#h7dP + 1] = tostring(s.id) .. ":" .. mkFlat(startDay, 8, s.mkt)
        end
        if type(s.depth) == "table" and #s.depth > 0 then
            depthP[#depthP + 1] = tostring(s.id) .. ":" .. mkDepth(s.depth)
        end
        if s.vel ~= nil then
            local obsH = s.obsHours or 168
            if s.est24hSold ~= nil or s.isCommodity ~= nil then
                local flags = (s.isCommodity and 1 or 0) + (s.est24hSold ~= nil and 4 or 0)
                local e24 = s.est24hSold ~= nil and encodeB32(math.floor(s.est24hSold * 1000 + 0.5)) or ""
                local denom10 = encodeB32(math.floor(obsH * 10 + 0.5))
                velP[#velP + 1] = string.format("%d:%s,%s,%s,%s,%s,%s,%s", s.id,
                    encodeB32(math.floor(s.vel * 1000 + 0.5)),
                    encodeB32(obsH),
                    encodeB32(2),
                    encodeB32(math.floor(s.vel * 7 + 0.5)),
                    e24, denom10, encodeB32(flags))
            else
                velP[#velP + 1] = string.format("%d:%s,%s,%s,%s", s.id,
                    encodeB32(math.floor(s.vel * 1000 + 0.5)),
                    encodeB32(obsH),
                    encodeB32(2),
                    encodeB32(math.floor(s.vel * 7 + 0.5)))
            end
        end
    end
    ns.IngestSnapshotData("META", econKey,
        string.format("return {v=1,updatedAt=%d,source='blizzard',itemCount=%d}", nowSec, #items))
    ns.IngestSnapshotData("LATEST", econKey, table.concat(latestP, ";"))
    if #h24P > 0 then ns.IngestSnapshotData("HIST24", econKey, table.concat(h24P, ";")) end
    if #h7dP > 0 then ns.IngestSnapshotData("HIST7D", econKey, table.concat(h7dP, ";")) end
    if #depthP > 0 then ns.IngestSnapshotData("DEPTH", econKey, table.concat(depthP, ";")) end
    if #velP > 0 then ns.IngestSnapshotData("VELOCITY", econKey, table.concat(velP, ";")) end
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
end

-- Ensure SniperEngine.lua is loaded into host ns
if not ns.SniperEngine then
    assert(loadfile(addonDir .. "SniperEngine.lua"))("MerchantMaster", ns)
end

local SE = ns.SniperEngine
local CD = ns.CraftDefense
local GFM = ns.GoblinFinanceModel
local Top20 = ns.GoblinFinanceTop20
local SLM_AI = ns.AllItemsModel
local SLM_DC = ns.DisenchantCrafterModel
local DBM = ns.DashboardBloombergModel
local SBM = ns.StockBookModel
local RMM = ns.RealmMarketModel

assertD(SE ~= nil and CD ~= nil and GFM ~= nil and Top20 ~= nil,
    "All core Track D engines loaded (SE, CD, GFM, Top20)")
assertD(SLM_AI ~= nil and SLM_DC ~= nil and DBM ~= nil and SBM ~= nil and RMM ~= nil,
    "All secondary Track D models loaded (AI, DC, DBM, SBM, RMM)")

local NOW = 1797600000
local TD_ECON = "TrackD-Horde"

---------------------------------------------------------------------------------------------------
-- 1. SniperEngine: Gap Craft-Feeder, Vendor Cap (Thunder Ale), M3 Exempt, BUY <MAT, DE & Vendor
---------------------------------------------------------------------------------------------------
do
    local origSyncVendor = ns.SyncLiveVendorSell
    local origGetItemInfo = _G.C_Item and _G.C_Item.GetItemInfo
    local origGetDEBD = ns.GetItemDEBreakdown
    local origDefaultDEBD = ns._defaultGetItemDEBreakdown
    local origFastDE = ns.GetFastDEExpectedValue
    local origFastNormDE = ns.GetFastNormalizedDEValue
    local origIsDE = ns.IsItemDisenchantable
    local origHasObs = ns.HasDEObservations

    -- Synthetic clean M0 craft, M1 clean bargain craft, and M0 leveling-dump BoE
    local ID_RG_CLEAN = 981001
    local ID_M0_FEED  = 981002 -- M0 Trainer craft, normCraft=10g, ref=22g, listed at 17g -> FEEDER BLOCKED
    local ID_M1_BM    = 981003 -- M1 AH pattern, normCraft=40g, prior 7D=42g, spot=25g -> VERIFIED BUY <MAT
    local ID_LVL_BOE  = 981004 -- M0 Leatherworking skill=180 leveling green BoE -> LEVELING DUMP BLOCKED

    local savedItems, savedCls, savedSell, savedRecByOut = {}, {}, {}, {}
    local function saveAndReg(id, name, sell, cls, rec)
        savedItems[id] = ns.ITEMS[id]
        savedCls[id] = ns.ITEM_CLASS[id]
        savedSell[id] = ns.ITEM_VENDOR_SELL[id]
        savedRecByOut[id] = ns.RECIPES_BY_OUTPUT[id]
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls }
        ns.ITEM_CLASS[id] = cls
        ns.ITEM_VENDOR_SELL[id] = sell
        if rec then
            ns.RECIPES_BY_OUTPUT[id] = { rec }
        end
    end

    saveAndReg(ID_RG_CLEAN, "TrackD Clean Herb", 100, 7, nil)
    saveAndReg(ID_M0_FEED, "TrackD Open Trainer Elixir", 200, 0, {
        spellID = 981102, outputItemID = ID_M0_FEED, name = "TrackD Open Trainer Elixir",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "trainer",
        reagents = { { ID_RG_CLEAN, 1 } },
    })
    saveAndReg(ID_M1_BM, "TrackD Raid Pattern Elixir", 200, 0, {
        spellID = 981103, outputItemID = ID_M1_BM, name = "TrackD Raid Pattern Elixir",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "ah",
        reagents = { { ID_RG_CLEAN, 4 } },
    })
    saveAndReg(ID_LVL_BOE, "TrackD Leveling Leather Belt", 800, 4, {
        spellID = 981104, outputItemID = ID_LVL_BOE, name = "TrackD Leveling Leather Belt",
        prof = "leatherworking", skill = 180, numMade = 1, acqType = "trainer",
        reagents = { { ID_RG_CLEAN, 2 } },
    })

    -- Also set up M3 Arcanite Bar (#12360) reagents (#12359 Thorium Bar + #12363 Arcane Crystal)
    ingestSnap(TD_ECON, NOW, {
        { id = ID_RG_CLEAN, spot = 100000, mkt = 100000, hist = 100000, qty = 80, vel = 60, isCommodity = true },
        { id = ID_M0_FEED,  spot = 170000, mkt = 220000, hist = 220000, qty = 40, vel = 30, isCommodity = true },
        { id = ID_M1_BM,    spot = 250000, mkt = 420000, hist = 420000, qty = 35, vel = 20, isCommodity = true,
          h7d = { 420000, 420000, 420000, 420000, 420000, 420000, 420000, 290000 } },
        { id = ID_LVL_BOE,  spot = 90000,  mkt = 180000, hist = 180000, qty = 12, vel = 8,
          h7d = { 95000, 92000, 90000, 94000, 91000, 90000, 92000, 90000 } },
        -- Thunder Ale (2686): 50c NPC vs 12.5s AH
        { id = 2686,        spot = 1250,   mkt = 2500,   hist = 2500,   qty = 200, vel = 240, isCommodity = true },
        -- Arcanite Bar (12360): M3 cooldown exempt
        { id = 12359,       spot = 50000,  mkt = 50000,  hist = 50000,  qty = 100, vel = 80, isCommodity = true },
        { id = 12363,       spot = 300000, mkt = 300000, hist = 300000, qty = 60,  vel = 50, isCommodity = true },
        { id = 12360,       spot = 500000, mkt = 750000, hist = 750000, qty = 25,  vel = 40, isCommodity = true },
        -- Small Glowing Shard (11138) 5.03x sweep & Greater Mystic Essence (11135) 5.49x spike vs Lesser (11134)
        { id = 11138,       spot = 5000,   mkt = 5647,   hist = 994,    qty = 10,  numA = 4, vel = 20, isCommodity = true,
          h7d = { 990, 995, 1000, 992, 996, 994, 995, 5000 } },
        { id = 11134,       spot = 1000,   mkt = 1000,   hist = 1000,   qty = 80,  vel = 60, isCommodity = true },
        { id = 11135,       spot = 15000,  mkt = 15000,  hist = 15000,  qty = 10,  numA = 4, vel = 10, isCommodity = true,
          h7d = { 15000, 15000, 15000, 15000, 15000, 15000, 15000, 15000 } },
        -- Camp Blueprint 273125 hotfix target (hist7d 5000c vs stale static 25000c, qty=300)
        { id = 273125,      spot = 4500,   mkt = 5000,   hist = 5000,   qty = 300, vel = 20, isCommodity = true },
    })

    -- 1a. Thunder Ale (2686) rejected by Gap Sniper (vendor-buy ceiling 50c NPC vs 12.5s AH)
    local gapAle = SE.EvaluateCommodityGap(2686, {
        { unitPrice = 1250, quantity = 20 },
        { unitPrice = 2500, quantity = 30 },
    }, { econ = TD_ECON, refPrice = 2500, dailySold = 240, minProfitCopper = 1000, ignorePlayerGold = true })
    assertD(gapAle == nil, "Gap Sniper rejects Thunder Ale (2686) at 12.5s above 50c NPC vendor ceiling")

    SE.PruneBrowseCache(TD_ECON)
    SE.IngestBrowseBatch({
        { itemID = 2686, minPrice = 1250, totalQuantity = 50, quality = 1, isCommodity = true },
        { itemID = ID_M0_FEED, minPrice = 170000, totalQuantity = 40, quality = 1, isCommodity = true },
        { itemID = ID_M1_BM, minPrice = 250000, totalQuantity = 35, quality = 1, isCommodity = true },
    }, TD_ECON)
    local shortlistAle = SE.BuildGapShortlist({
        econ = TD_ECON, minProfitCopper = 1000, minDailySales = 1, guardCraftFeeder = true,
        ignorePlayerGold = true, browseOnly = true, forceRedrill = true,
    })
    local slMap = {}
    for _, c in ipairs(shortlistAle or {}) do slMap[c.itemID] = true end
    assertD(not slMap[2686], "BuildGapShortlist excludes Thunder Ale (2686) above NPC buy cap")
    assertD(not slMap[ID_M0_FEED], "BuildGapShortlist excludes M0 craft-feeder above elastic ceiling")
    assertD(slMap[ID_M1_BM] == true, "BuildGapShortlist keeps genuine below-mat M1 bargain")

    -- 1b. T-D06: M0 Trainer Craft-Feeder rejected by EvaluateCommodityGap
    local gapFeed = SE.EvaluateCommodityGap(ID_M0_FEED, {
        { unitPrice = 170000, quantity = 10 },
        { unitPrice = 240000, quantity = 20 },
    }, { econ = TD_ECON, refPrice = 220000, dailySold = 30, ignorePlayerGold = true })
    assertD(gapFeed == nil, "T-D06: EvaluateCommodityGap blocks M0 Trainer craft-feeder at 17g (normCraft=10g, ceil=10g)")

    -- 1c. Genuine 6-gate BUY <MAT bargain passes EvaluateCommodityGap with BUY_MAT chip & craftCapApplied
    local gapBM = SE.EvaluateCommodityGap(ID_M1_BM, {
        { unitPrice = 250000, quantity = 5 },
        { unitPrice = 440000, quantity = 20 },
    }, { econ = TD_ECON, refPrice = 450000, dailySold = 20, ignorePlayerGold = true })
    assertD(gapBM ~= nil and gapBM.isCrafted == true and gapBM.belowMatVerified == true
        and gapBM.isBelowMatBargain == true and gapBM.actionChip == "BUY_MAT"
        and gapBM.relistPrice <= gapBM.elasticCeilC and gapBM.craftCapApplied == true,
        "EvaluateCommodityGap promotes verified 6-gate BUY <MAT deal capped at elasticCeilC ("
        .. tostring(gapBM and gapBM.actionChip) .. ", relist=" .. tostring(gapBM and gapBM.relistPrice)
        .. ", ceil=" .. tostring(gapBM and gapBM.elasticCeilC) .. ")")

    -- 1d. Leveling byproduct dump rejected by EvaluateItemGap
    local gapLvl = SE.EvaluateItemGap(ID_LVL_BOE, {
        { auctionID = 9001, buyoutAmount = 90000, quantity = 1, itemLink = "|cff1eff00|Hitem:" .. ID_LVL_BOE .. "|h[TrackD Leveling Leather Belt]|h|r" },
        { auctionID = 9002, buyoutAmount = 190000, quantity = 1, itemLink = "|cff1eff00|Hitem:" .. ID_LVL_BOE .. "|h[TrackD Leveling Leather Belt]|h|r" },
    }, { econ = TD_ECON, refPrice = 180000, dailySold = 8, ignorePlayerGold = true })
    assertD(gapLvl == nil, "EvaluateItemGap excludes chronic leveling-byproduct BoE dump")

    -- 1e. M3 Cooldown Exemption: Arcanite Bar (#12360) allowed through normal refPrice guard
    local gapM3 = SE.EvaluateCommodityGap(12360, {
        { unitPrice = 500000, quantity = 4 },
        { unitPrice = 750000, quantity = 15 },
    }, { econ = TD_ECON, refPrice = 750000, dailySold = 40, ignorePlayerGold = true })
    assertD(gapM3 ~= nil and gapM3.moatTier == 3 and gapM3.elasticCeilC == nil and gapM3.actionChip == "FLIP",
        "M3 Cooldown Arcanite Bar (#12360) is exempt from elastic craft ceiling in Gap Sniper")

    -- 1f. T-D09: Normalized DE mat caps (Small Glowing Shard 11138 <= 1143c, Greater Mystic 11135 <= 3000c)
    local pShard = ns.GetNormalizedDEMatPrice(11138, TD_ECON)
    local pGme = ns.GetNormalizedDEMatPrice(11135, TD_ECON)
    assertD(pShard ~= nil and pShard <= 1143,
        "T-D09: Small Glowing Shard (11138) 5.03x sweep caps at <= 1143c (got " .. tostring(pShard) .. ")")
    assertD(pGme ~= nil and pGme <= 3000,
        "T-D09: Greater Mystic Essence (11135) spike caps at 3:1 Lesser parity <= 3000c (got " .. tostring(pGme) .. ")")

    -- 1g. T-D09: DE Sniper rejects missingPriceCount > 0 and < 10% ROI, accepts >= 10% ROI
    SE.ClearDEDeals()
    SE.PruneBrowseCache(TD_ECON)
    SE.SetOption("deMinProfitCopper", 500)
    SE.SetOption("deMinRoiPct", 10)
    SE.SetOption("deApplyAHCut", true)
    SE.SetOption("deUseArcaneSalvager", false)
    ns._defaultGetItemDEBreakdown = nil
    ns.GetItemDEBreakdown = function(itemID)
        if itemID == 981201 then
            return {
                quality = 2, ilvl = 45, className = "Armor",
                grossCopper = 11368, netCopper = 10800, minNetCopper = 3000, maxNetCopper = 22000,
                missingPriceCount = 0, isNormalized = true, primarySummary = "80% Dust",
                outcomes = { { matID = 11137 } },
            }, nil
        elseif itemID == 981202 then
            return {
                quality = 2, ilvl = 45, className = "Armor",
                grossCopper = 20000, netCopper = 19000, minNetCopper = 0, maxNetCopper = 25000,
                missingPriceCount = 1, isNormalized = true, primarySummary = "Partial",
                outcomes = { { matID = 11137 }, { matID = 11138 } },
            }, nil
        end
        return nil, "ineligible"
    end
    SE.IngestBrowseBatch({
        { itemID = 981201, minPrice = 10000, totalQuantity = 1, quality = 2, isCommodity = false }, -- 8% ROI < 10% -> REJECT
        { itemID = 981202, minPrice = 5000,  totalQuantity = 1, quality = 2, isCommodity = false }, -- missingPriceCount=1 -> REJECT
    }, TD_ECON)
    assertD(SE.deDealsByKey["de:981201"] == nil, "T-D09: DE Sniper rejects 8% ROI (< 10% deMinRoiPct) even when profit >= minProfitCopper")
    assertD(SE.deDealsByKey["de:981202"] == nil, "T-D09: DE Sniper rejects missingPriceCount > 0")

    SE.IngestBrowseBatch({
        { itemID = 981201, minPrice = 9500, totalQuantity = 1, quality = 2, isCommodity = false }, -- 13.7% ROI >= 10% -> ACCEPT
    }, TD_ECON)
    local deOk = SE.deDealsByKey["de:981201"]
    assertD(deOk ~= nil and deOk.actionChip == "DE" and deOk.isNormalizedDE == true and deOk.highSingleCastVariance == true,
        "T-D09: DE Sniper accepts >= 10% ROI normalized deal and flags highSingleCastVariance on 1u green")

    -- 1h. T-D05: Vendor Sniper requires live SyncLiveVendorSell (blocks Camp Blueprint 273125 stale static 25,000c)
    local prevBpSell = ns.ITEM_VENDOR_SELL[273125]
    ns.ITEM_VENDOR_SELL[273125] = 25000
    local liveBpSell = nil
    ns.SyncLiveVendorSell = function(id)
        if id == 273125 then return liveBpSell end
        return origSyncVendor and origSyncVendor(id) or nil
    end
    SE.ClearVendorDeals()
    SE.PruneBrowseCache(TD_ECON)
    SE.SetOption("vendorMinProfitCopper", 500)
    SE.IngestBrowseBatch({
        { itemID = 273125, minPrice = 4500, totalQuantity = 300, quality = 1, isCommodity = true },
    }, TD_ECON)
    assertD(SE.vendorDealsByKey["vendor:273125"] == nil,
        "T-D05: Vendor Sniper blocks Camp Blueprint 273125 stale static 25,000c when live SyncLiveVendorSell is nil")

    -- Live buy gate also blocks unverified vendor commodity deals (with AH open)
    local origAH = _G.C_AuctionHouse
    _G.C_AuctionHouse = _G.C_AuctionHouse or {}
    local origStartComm = _G.C_AuctionHouse.StartCommoditiesPurchase
    _G.C_AuctionHouse.StartCommoditiesPurchase = function() end
    SE.OnEvent("AUCTION_HOUSE_SHOW")
    local fakeVendorDeal = {
        idKey = "vendor:273125", kind = "commodity", isCommodity = true, mode = "vendor",
        itemID = 273125, vendorSell = 25000, buyQty = 10, totalCost = 45000, ahPrice = 4500, status = "ready_to_buy",
    }
    local okBuyUnv, errBuyUnv = SE.StartCommodityBuy(fakeVendorDeal)
    SE.OnEvent("AUCTION_HOUSE_CLOSED")
    _G.C_AuctionHouse.StartCommoditiesPurchase = origStartComm
    _G.C_AuctionHouse = origAH
    assertD(okBuyUnv == false and errBuyUnv == "unverified_vendor",
        "T-D05: StartCommodityBuy blocks vendor purchase when live SyncLiveVendorSell is nil (err=" .. tostring(errBuyUnv) .. ")")

    -- Once live SyncLiveVendorSell confirms 25000c, Vendor Sniper accepts it cleanly
    liveBpSell = 25000
    SE.IngestBrowseBatch({
        { itemID = 273125, minPrice = 4500, totalQuantity = 300, quality = 1, isCommodity = true },
    }, TD_ECON)
    local vOk = SE.vendorDealsByKey["vendor:273125"]
    assertD(vOk ~= nil and vOk.liveVendorVerified == true and vOk.actionChip == "VENDOR" and vOk.vendorSell == 25000,
        "T-D05: Vendor Sniper accepts deal once live SyncLiveVendorSell confirms 25,000c")

    -- Restore Sniper mocks & synthetic registry
    ns.ITEM_VENDOR_SELL[273125] = prevBpSell
    ns.SyncLiveVendorSell = origSyncVendor
    if _G.C_Item then _G.C_Item.GetItemInfo = origGetItemInfo end
    ns.GetItemDEBreakdown = origGetDEBD
    ns._defaultGetItemDEBreakdown = origDefaultDEBD
    ns.GetFastDEExpectedValue = origFastDE
    ns.GetFastNormalizedDEValue = origFastNormDE
    ns.IsItemDisenchantable = origIsDE
    ns.HasDEObservations = origHasObs
    SE.ClearDEDeals()
    SE.ClearVendorDeals()
    for _, id in ipairs({ ID_RG_CLEAN, ID_M0_FEED, ID_M1_BM, ID_LVL_BOE }) do
        ns.ITEMS[id] = savedItems[id]
        ns.ITEM_CLASS[id] = savedCls[id]
        ns.ITEM_VENDOR_SELL[id] = savedSell[id]
        ns.RECIPES_BY_OUTPUT[id] = savedRecByOut[id]
    end
end

---------------------------------------------------------------------------------------------------
-- 2. GoblinFinanceModel: Reset Sim resetCraftTrap, 6-gate buildEconomicGuard, Verdict Copy
---------------------------------------------------------------------------------------------------
do
    local gfmH = GFM._top20Helpers
    local GFM_ECON = "TrackD-GFM-Horde"
    local RG_ID = 982001
    local M0_ID = 982002
    local BM_ID = 982003
    local LVL_ID = 982004

    local sv = {}
    local function reg(id, name, sell, cls, rec)
        sv[id] = { i = ns.ITEMS[id], c = ns.ITEM_CLASS[id], s = ns.ITEM_VENDOR_SELL[id], r = ns.RECIPES_BY_OUTPUT[id] }
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls }
        ns.ITEM_CLASS[id] = cls
        ns.ITEM_VENDOR_SELL[id] = sell
        if rec then ns.RECIPES_BY_OUTPUT[id] = { rec } end
    end
    reg(RG_ID, "GFM Clean Mat", 100, 7, nil)
    reg(M0_ID, "GFM M0 Feeder Elixir", 200, 0, {
        spellID = 982102, outputItemID = M0_ID, name = "GFM M0 Feeder Elixir",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "trainer",
        reagents = { { RG_ID, 1 } },
    })
    reg(BM_ID, "GFM M1 Bargain Elixir", 200, 0, {
        spellID = 982103, outputItemID = BM_ID, name = "GFM M1 Bargain Elixir",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "ah",
        reagents = { { RG_ID, 5 } },
    })
    reg(LVL_ID, "GFM Leveling Bracers", 500, 4, {
        spellID = 982104, outputItemID = LVL_ID, name = "GFM Leveling Bracers",
        prof = "leatherworking", skill = 180, numMade = 1, acqType = "trainer",
        reagents = { { RG_ID, 2 } },
    })

    ingestSnap(GFM_ECON, NOW, {
        { id = RG_ID,  spot = 80000,  mkt = 80000,  hist = 80000,  qty = 100, vel = 80 },
        { id = M0_ID,  spot = 120000, mkt = 150000, hist = 150000, qty = 40,  vel = 30,
          depth = { { 120000, 40 }, { 160000, 20 } } },
        { id = BM_ID,  spot = 280000, mkt = 420000, hist = 420000, qty = 30,  vel = 25,
          h7d = { 420000, 420000, 420000, 420000, 420000, 420000, 420000, 310000 } },
        { id = LVL_ID, spot = 90000,  mkt = 95000,  hist = 95000,  qty = 20,  vel = 15,
          h7d = { 95000, 95000, 95000, 95000, 95000, 95000, 95000, 90000 } },
    })

    -- 2a. T-D06: Reset Sim flags resetCraftTrap=true, belowNetProfitQty=0, flipNetProfitG=0 on M0 feeder
    local secFeed = {
        itemID = M0_ID, sym = "FEED", name = "GFM M0 Feeder Elixir", sector = "Consumables",
        ahNet = 0.95, rawMinAskPx = 12.0, minAskPx = 12.0, lastPrice = 12.0,
        marketAvg7d = 15.0, listedQty = 40, hasLivePrice = true, vendorSellG = 0.02,
        craftIsLive = true, craftIsCooldown = false, craftCostG = 8.0,
    }
    local obFeed = gfmH.buildOrderBook(secFeed, GFM_ECON)
    local egFeed = gfmH.buildEconomicGuard(secFeed, obFeed, GFM_ECON)
    assertD(obFeed.resetCraftTrap == true and obFeed.belowNetProfitQty == 0 and obFeed.flipNetProfitG == 0,
        "T-D06: buildOrderBook sets resetCraftTrap=true, belowNetProfitQty=0, flipNetProfitG=0 on M0 feeder ("
        .. tostring(obFeed.resetCraftTrap) .. "," .. tostring(obFeed.belowNetProfitQty) .. "," .. tostring(obFeed.flipNetProfitG) .. ")")
    assertD(egFeed.primary == "CRAFT FEEDER" and egFeed.resetCraftTrap == true and (egFeed.aboveCraftPct or 0) > 40,
        "T-D06: buildEconomicGuard flags CRAFT FEEDER + resetCraftTrap=true on M0 feeder")

    -- 2b. Loose -2.1% below mats MUST NOT fire BUY <MAT or "strong craft-floor support"
    local secFee = {
        itemID = BM_ID, sym = "FEET", name = "GFM M1 Bargain Elixir", sector = "Consumables",
        ahNet = 0.95, rawMinAskPx = 39.10, minAskPx = 39.10, lastPrice = 39.10,
        marketAvg7d = 42.0, listedQty = 30, hasLivePrice = true, vendorSellG = 0.02,
        craftIsLive = true, craftIsCooldown = false, craftCostG = 40.0,
    }
    local egFee = gfmH.buildEconomicGuard(secFee, nil, GFM_ECON)
    assertD(egFee.belowMatVerified == false and egFee.belowCraftPct == nil,
        "buildEconomicGuard rejects loose -2.25% below-mat (no false BUY <MAT)")

    -- 2c. Verified 6-gate BUY <MAT (-30% below 40g normCraft, clean 42g prior 7D)
    local secBM = {
        itemID = BM_ID, sym = "BMBM", name = "GFM M1 Bargain Elixir", sector = "Consumables",
        ahNet = 0.95, rawMinAskPx = 28.0, minAskPx = 28.0, lastPrice = 28.0,
        marketAvg7d = 42.0, listedQty = 30, hasLivePrice = true, vendorSellG = 0.02,
        craftIsLive = true, craftIsCooldown = false, craftCostG = 40.0,
    }
    local egBM = gfmH.buildEconomicGuard(secBM, nil, GFM_ECON)
    assertD(egBM.belowMatVerified == true and egBM.primary == "BUY <MAT" and (egBM.belowCraftPct or 0) <= -29.0,
        "buildEconomicGuard emits BUY <MAT when all 6 gates pass")

    -- 2d. Leveling dump emits LEVELING DUMP (never BUY <MAT)
    local secLvl = {
        itemID = LVL_ID, sym = "LVLD", name = "GFM Leveling Bracers", sector = "Equipment",
        ahNet = 0.95, rawMinAskPx = 9.0, minAskPx = 9.0, lastPrice = 9.0,
        marketAvg7d = 9.5, listedQty = 20, hasLivePrice = true, vendorSellG = 0.05,
        craftIsLive = true, craftIsCooldown = false, craftCostG = 16.0,
    }
    local egLvl = gfmH.buildEconomicGuard(secLvl, nil, GFM_ECON)
    assertD(egLvl.primary == "LEVELING DUMP" and egLvl.isLevelingDump == true and egLvl.belowMatVerified == false,
        "buildEconomicGuard flags LEVELING DUMP on chronic skill-up dump")

    for id, s in pairs(sv) do
        ns.ITEMS[id], ns.ITEM_CLASS[id], ns.ITEM_VENDOR_SELL[id], ns.RECIPES_BY_OUTPUT[id] = s.i, s.c, s.s, s.r
    end
end

---------------------------------------------------------------------------------------------------
-- 3. GoblinFinanceTop20: Default FLIP/TECH/CATALYST/DIP Ceiling, 6-Gate <MATS, Wick Hold, Proven Dip
---------------------------------------------------------------------------------------------------
do
    local T20_ECON = "TrackD-Top20-Horde"
    local H20 = Top20._helpers
    local GFMH = GFM._top20Helpers
    local RG_STD = 983001
    local RG_WICK = 983002
    local M0_FLIP = 983003
    local SHALLOW_MAT = 983004
    local WICK_SELL = 983005
    local CLEAN_SELL = 983008
    local RG_CLEAN_HI = 983009
    local CAMP_DIP = 983006
    local HI3X_DIP = 983007

    local sv = {}
    local function reg(id, name, sell, cls, rec)
        sv[id] = { i = ns.ITEMS[id], c = ns.ITEM_CLASS[id], s = ns.ITEM_VENDOR_SELL[id], r = ns.RECIPES_BY_OUTPUT[id] }
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls }
        ns.ITEM_CLASS[id] = cls
        ns.ITEM_VENDOR_SELL[id] = sell
        if rec then ns.RECIPES_BY_OUTPUT[id] = { rec } end
    end

    reg(RG_STD, "T20 Clean Herb", 50, 7, nil)
    reg(RG_WICK, "T20 Wicked Essence", 50, 7, nil)
    reg(RG_CLEAN_HI, "T20 Clean Expensive Mat", 50, 7, nil)
    reg(M0_FLIP, "T20 M0 Elastic Flip Trap", 100, 0, {
        spellID = 983103, outputItemID = M0_FLIP, name = "T20 M0 Elastic Flip Trap",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "trainer",
        reagents = { { RG_STD, 1 } },
    })
    reg(SHALLOW_MAT, "T20 Shallow -8% Craft", 100, 0, {
        spellID = 983104, outputItemID = SHALLOW_MAT, name = "T20 Shallow -8% Craft",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "ah",
        reagents = { { RG_STD, 2 } },
    })
    reg(WICK_SELL, "T20 Wick Hold Target", 100, 0, {
        spellID = 983105, outputItemID = WICK_SELL, name = "T20 Wick Hold Target",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "ah",
        reagents = { { RG_WICK, 1 } },
    })
    reg(CLEAN_SELL, "T20 Clean Hold Control", 100, 0, {
        spellID = 983108, outputItemID = CLEAN_SELL, name = "T20 Clean Hold Control",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "ah",
        reagents = { { RG_CLEAN_HI, 1 } },
    })
    reg(CAMP_DIP, "T20 Camp Favor Craft", 100, 0, {
        spellID = 983106, outputItemID = CAMP_DIP, name = "T20 Camp Favor Craft",
        prof = "alchemy", skill = 300, numMade = 1, source = "camp", acqType = "camp", favorCost = 180,
        reagents = { { RG_STD, 1 } },
    })
    reg(HI3X_DIP, "T20 High 3x Ratio Craft", 100, 0, {
        spellID = 983107, outputItemID = HI3X_DIP, name = "T20 High 3x Ratio Craft",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "ah",
        reagents = { { RG_STD, 1 } },
    })

    local bullH24 = {}
    for k = 1, 24 do bullH24[k] = math.floor(85000 + k * 650) end

    ingestSnap(T20_ECON, NOW, {
        { id = RG_STD,      spot = 60000,   mkt = 60000,   hist = 60000,   qty = 100, vel = 80, isCommodity = true },
        -- 1u high wick on RG_WICK: 1000g spot vs 76g prior 7D
        { id = RG_WICK,     spot = 10000000, mkt = 10000000, hist = 760000, qty = 1, numA = 1, vel = 10, isCommodity = true,
          h7d = { 760000, 760000, 760000, 760000, 760000, 760000, 760000, 10000000 } },
        -- Clean deep reagent at 100g (zero wick) for craftFloorHold control
        { id = RG_CLEAN_HI, spot = 1000000, mkt = 1000000, hist = 1000000, qty = 60, numA = 10, vel = 40, isCommodity = true },
        -- T-D06: M0 craft at spot=10g, mkt=14g (above 6g elasticCeil!), real depth + bullish 1H
        { id = M0_FLIP,     spot = 100000,  mkt = 140000,  hist = 140000,  qty = 50, vel = 40, isCommodity = true,
          h24 = bullH24, depth = { { 100000, 20 }, { 145000, 30 } } },
        -- Shallow -8% below 12g mats + fee trap (-3% vs 7D) -> MUST NOT bypass fee trap or earn CRAFT <MATS!
        { id = SHALLOW_MAT, spot = 110400,  mkt = 114000,  hist = 114000,  qty = 40, vel = 40, isCommodity = true },
        -- Sell hold victim: spot=74g vs 7D=78g (-5.1% <= -3%), hist=50g (+48% vs 30D), raw craft=1000g (1u wick!)
        { id = WICK_SELL,   spot = 740000,  mkt = 780000,  hist = 500000,  qty = 10, vel = 50, isCommodity = true,
          h7d = { 780000, 780000, 780000, 780000, 780000, 780000, 780000, 740000 } },
        -- Control twin with identical spot/mkt/hist/GAK but clean 100g reagent -> HELD by craftFloorHold!
        { id = CLEAN_SELL,  spot = 740000,  mkt = 780000,  hist = 500000,  qty = 10, vel = 50, isCommodity = true,
          h7d = { 780000, 780000, 780000, 780000, 780000, 780000, 780000, 740000 } },
        -- Proven Dip Camp & >3x craft targets
        { id = CAMP_DIP,    spot = 180000,  mkt = 260000,  hist = 260000,  qty = 20, vel = 25, isCommodity = true },
        { id = HI3X_DIP,    spot = 200000,  mkt = 280000,  hist = 280000,  qty = 20, vel = 25, isCommodity = true },
    })

    _G.MerchantMasterLedgerDB = _G.MerchantMasterLedgerDB or {}
    _G.MerchantMasterLedgerDB.inventory = _G.MerchantMasterLedgerDB.inventory or {}
    _G.MerchantMasterLedgerDB.inventory["TrackD-T20-Tester"] = {
        econ = T20_ECON, updatedAt = NOW,
        bags = { [WICK_SELL] = 10, [CLEAN_SELL] = 10 },
    }
    if ns.StockPortfolioModel and ns.StockPortfolioModel.SetManualGAK then
        ns.StockPortfolioModel.SetManualGAK(WICK_SELL, 400000, T20_ECON)
        ns.StockPortfolioModel.SetManualGAK(CLEAN_SELL, 400000, T20_ECON)
    end
    if ns.Analytics and ns.Analytics.Inventory then
        ns.Analytics.Inventory.version = (ns.Analytics.Inventory.version or 1) + 1
    end

    Top20.Invalidate()
    local snap = Top20.BuildTop20Snapshot({ econKey = T20_ECON, now = NOW, force = true })
    local function findBy(rows, id)
        for _, r in ipairs(rows or {}) do if r.itemID == id then return r end end
        return nil
    end
    assertD(findBy(snap.buyRows, M0_FLIP) == nil,
        "T-D06: Top 20 default runBuyPipeline blocks M0 elastic FLIP/TECH/DIP above craft ceiling")
    assertD(findBy(snap.buyRows, SHALLOW_MAT) == nil,
        "Top 20 default runBuyPipeline rejects shallow -8% below-mat Fee-Trap bypass (strict 6-gate X >= 20%)")
    assertD(findBy(snap.sellRows, WICK_SELL) ~= nil,
        "T-D04: Sell Top 20 refuses craftFloorHold when reagent has 1u high wick (WICK_SELL surfaces cleanly)")
    assertD(findBy(snap.sellRows, CLEAN_SELL) == nil,
        "T-D04 Control: Sell Top 20 still applies craftFloorHold on clean non-wicked reagent (CLEAN_SELL held)")

    -- Proven Dip (evaluateInvAlpha with includeLiveDip=true) blocks Camp/Favor & med7d/craft > 3.0 crafts
    local origReadStats = H20.readInvAlphaStats
    H20.readInvAlphaStats = function(id)
        return {
            histHours7d = 168, h24Count = 24, qr24 = 0.5, iqrCv = 0.15,
            dipMed72hC = 260000, dipMed7dC = 260000, dipP75_7dC = 270000,
            s7d = 0.02, s72h = 0.01, med7dC = 260000,
        }
    end
    local dipMode = { econKey = T20_ECON, ahNet = 0.95, isNeutral = false, includeLiveDip = true, now = NOW, maxPosG = 400 }
    local resCamp = H20.evaluateInvAlpha({
        id = CAMP_DIP, spotC = 180000, listed = 10, numAuctions = 4, estDailySold = 25,
        spotSource = "live_scan", liveScanAgeSec = 60, isCommodity = true, velSource = "snapshot",
    }, GFMH, dipMode)
    local resHi3x = H20.evaluateInvAlpha({
        id = HI3X_DIP, spotC = 200000, listed = 10, numAuctions = 4, estDailySold = 25,
        spotSource = "live_scan", liveScanAgeSec = 60, isCommodity = true, velSource = "snapshot",
    }, GFMH, dipMode)
    H20.readInvAlphaStats = origReadStats
    assertD(resCamp == nil or resCamp.kind ~= "Dip",
        "Proven Dip blocks Camp/Favor craft leak (CAMP_DIP)")
    assertD(resHi3x == nil or resHi3x.kind ~= "Dip",
        "Proven Dip blocks high med7d/craft > 3.0 craft leak (HI3X_DIP)")

    for id, s in pairs(sv) do
        ns.ITEMS[id], ns.ITEM_CLASS[id], ns.ITEM_VENDOR_SELL[id], ns.RECIPES_BY_OUTPUT[id] = s.i, s.c, s.s, s.r
    end
end

---------------------------------------------------------------------------------------------------
-- 4. Pricing.lua: entry.limited Fix, Faction Guard & EvaluateMarketDemand M0 Downgrade
---------------------------------------------------------------------------------------------------
do
    local db = ns.GetDB()
    local origLive = db.liveVendorBuy
    local origGlob = db.liveVendorBuyGlobal
    local origFac = _G.UnitFactionGroup

    -- 4a. entry.limited overrides isKnownVendorReagent when allowLimited == false (Silken Thread 4291)
    db.liveVendorBuy = {}
    db.liveVendorBuyGlobal = {
        [4291] = { basePrice = 500, limited = true },
        [984001] = { basePrice = 200, limited = false, faction = "Alliance" },
    }
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    local pNoLim = ns.GetVendorBuyPrice(4291, nil, false, 0, false)
    local pLimOk = ns.GetVendorBuyPrice(4291, nil, true, 0, false)
    assertD(pNoLim == nil, "Pricing: entry.limited=true blocks known vendor reagent when allowLimited=false (got " .. tostring(pNoLim) .. ")")
    assertD(pLimOk == 500, "Pricing: entry.limited=true still returns 500c when allowLimited=true (got " .. tostring(pLimOk) .. ")")

    -- 4b. Faction-tagged liveVendorBuyGlobal skipped on opposite faction
    _G.UnitFactionGroup = function() return "Horde" end
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    local pWrongFac = ns.GetVendorBuyPrice(984001, nil, false, 0, false)
    assertD(pWrongFac == nil, "Pricing: liveVendorBuyGlobal faction='Alliance' skipped on Horde player")
    _G.UnitFactionGroup = function() return "Alliance" end
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    local pRightFac = ns.GetVendorBuyPrice(984001, nil, false, 0, false)
    assertD(pRightFac == 200, "Pricing: liveVendorBuyGlobal faction='Alliance' returned on Alliance player")

    db.liveVendorBuy = origLive
    db.liveVendorBuyGlobal = origGlob
    _G.UnitFactionGroup = origFac
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end

    -- 4c. EvaluateMarketDemand downgrades M0 Trainer craft (#13423 Stonescale Oil) from Monopoly
    local demM0 = ns.EvaluateMarketDemand(1, 4.0, true, 13423)
    local demM3 = ns.EvaluateMarketDemand(1, 4.0, true, 12360)
    local demRaw = ns.EvaluateMarketDemand(1, 4.0, true, 13468)
    assertD(demM0.isMonopoly == false and demM0.tierKey == "thin_elastic" and demM0.isFragileElastic == true and demM0.demandScore < 5000,
        "Pricing: EvaluateMarketDemand downgrades M0 Trainer craft (#13423) from Monopoly to thin_elastic")
    assertD(demM3.isMonopoly == true and demM3.demandScore >= 9000,
        "Pricing: EvaluateMarketDemand preserves Monopoly on M3 Cooldown (#12360)")
    assertD(demRaw.isMonopoly == true and demRaw.demandScore >= 9000,
        "Pricing: EvaluateMarketDemand preserves Monopoly on raw item (#13468)")
end

---------------------------------------------------------------------------------------------------
-- 5. Calculators.lua: Monopoly / Outlier M0 Guard & Normalized Reagent Cost
---------------------------------------------------------------------------------------------------
do
    local CALC_ECON = "TrackD-Calc-Horde"
    local origCurEcon = ns.CurrentEconomyInfo
    ns.CurrentEconomyInfo = function() return { effectiveKey = CALC_ECON, key = CALC_ECON, label = CALC_ECON } end

    -- #13423 Stonescale Oil (M0 trainer, 1x #13422 Stonescale Eel + 1x #3372 Leaded Vial, numMade=2)
    -- Seed 1u high wick on #13422 (100g spot vs 1g prior 7D!) and 1 listed on #13423
    ingestSnap(CALC_ECON, NOW, {
        { id = 13422, spot = 1000000, mkt = 1000000, hist = 10000, qty = 1, numA = 1, vel = 30,
          h7d = { 10000, 10000, 10000, 10000, 10000, 10000, 10000, 1000000 } },
        { id = 13423, spot = 8000,    mkt = 8000,    hist = 8000,  qty = 1, numA = 1, vel = 20 },
    })
    local outRows = ns.BuildOutlierRows({
        profFilter = "alchemy", outlierScope = "monopoly", outlierQuality = "all", economy = CALC_ECON,
    })
    local row13423 = nil
    for _, r in ipairs(outRows or {}) do
        if r.itemID == 13423 then row13423 = r; break end
    end
    assertD(row13423 ~= nil, "Calculators: BuildOutlierRows returns M0 #13423 in 'all' quality scope")
    assertD(row13423.moatTier == 0 and row13423.isFragileMonopoly == true and row13423.demand.isMonopoly == false,
        "Calculators: BuildOutlierRows tags M0 #13423 as fragile monopoly with demand.isMonopoly=false")
    -- Normalized craft cost for #13423 (numMade=2): <= 1.50*10000/2 + 200 = ~7700c; 1.18x = ~9100c (NEVER 2.35x 50g = 117g!)
    assertD(row13423.suggestedPrice < 20000,
        "Calculators: BuildOutlierRows caps M0 suggestedPrice via normalized mats + 1.18x (got " .. tostring(row13423.suggestedPrice) .. ")")

    ns.CurrentEconomyInfo = origCurEcon
end

---------------------------------------------------------------------------------------------------
-- 6. SuperListModel.lua: AllItems Moat/Monopoly + Dual-Normalized DE-Shuffle
---------------------------------------------------------------------------------------------------
do
    local SLM_ECON = "TrackD-SLM-Horde"
    local REAG_WICK = 986001
    local OUT_DE_GREEN = 986002
    local svI = ns.ITEMS[REAG_WICK]
    local svO = ns.ITEMS[OUT_DE_GREEN]
    ns.ITEMS[REAG_WICK] = { id = REAG_WICK, name = "SLM Lowball Leather", sell = 10, classID = 7 }
    ns.ITEMS[OUT_DE_GREEN] = { id = OUT_DE_GREEN, name = "SLM Shuffle Bracers", sell = 100, classID = 4 }
    ns.ITEM_CLASS[REAG_WICK] = 7
    ns.ITEM_CLASS[OUT_DE_GREEN] = 4

    -- Seed 1u lowball bait rung at 100c in front of 40u at 1000c (7D = 1000c) on REAG_WICK,
    -- plus 5.03x swept Small Glowing Shard (11138) on DE side!
    ingestSnap(SLM_ECON, NOW, {
        { id = REAG_WICK, spot = 100, mkt = 1000, hist = 1000, qty = 41, vel = 60, isCommodity = true,
          depth = { { 100, 1 }, { 1000, 40 } } },
        { id = 11138,     spot = 5000, mkt = 5647, hist = 994, qty = 2, numA = 1, vel = 20, isCommodity = true,
          h7d = { 990, 995, 1000, 992, 996, 994, 995, 5000 } },
        { id = 13423,     spot = 9000, mkt = 9000, hist = 9000, qty = 1, numA = 1, vel = 12 },
        { id = 13422,     spot = 10000, mkt = 10000, hist = 10000, qty = 40, vel = 30 },
    })

    -- 6a. AI.EvaluateItem passes itemID to EvaluateMarketDemand & exports Moat fields
    local aiRow = SLM_AI.EvaluateItem({
        itemID = 13423, name = "Stonescale Oil", sell = 100, bop = false, usedInCount = 0,
        bestRecipe = ns.RECIPES_BY_OUTPUT[13423] and ns.RECIPES_BY_OUTPUT[13423][1] or nil,
    }, { economy = SLM_ECON }, { econ = SLM_ECON })
    assertD(aiRow ~= nil and aiRow.isCrafted == true and aiRow.moatTier == 0 and aiRow.isFragileMonopoly == true
        and aiRow.demand and aiRow.demand.isMonopoly == false,
        "SuperListModel AI.EvaluateItem exports M0 moat fields and downgrades M0 Monopoly")

    -- 6b. DC.EvaluateRecipe dual-normalizes DE-Shuffle (normalized DE + floored lowball reagent wick!)
    local origCItem = _G.C_Item and _G.C_Item.GetItemInfo
    if _G.C_Item then
        _G.C_Item.GetItemInfo = function(id)
            if id == OUT_DE_GREEN then
                return "SLM Shuffle Bracers", "|cff1eff00|Hitem:" .. OUT_DE_GREEN .. "|h[SLM Shuffle Bracers]|h|r",
                    2, 35, 30, "Armor", "Leather", 1, "INVTYPE_WRIST", 132600, 100, 4, 2
            end
            return origCItem and origCItem(id)
        end
    end
    local recDE = {
        spellID = 986502, outputItemID = OUT_DE_GREEN, name = "SLM Shuffle Bracers",
        prof = "leatherworking", skill = 200, numMade = 1,
        reagents = { { REAG_WICK, 2 } },
    }
    local dcRow = SLM_DC.EvaluateRecipe(recDE, { economy = SLM_ECON, applyAHCut = true, subCraftMode = "buy" }, nil, {})
    if _G.C_Item then _G.C_Item.GetItemInfo = origCItem end
    assertD(dcRow ~= nil and dcRow.isNormalizedDE == true and dcRow.reagentLowWickFlag == true
        and dcRow.craftCost >= 1500 and dcRow.rawCraftCost == 200,
        "SuperListModel DC.EvaluateRecipe dual-normalizes DE-Shuffle: floors 1u 100c lowball reagent wick (raw="
        .. tostring(dcRow and dcRow.rawCraftCost) .. ", norm=" .. tostring(dcRow and dcRow.craftCost) .. ")")

    ns.ITEMS[REAG_WICK] = svI
    ns.ITEMS[OUT_DE_GREEN] = svO
end

---------------------------------------------------------------------------------------------------
-- 7. DashboardBloombergModel.lua: Suppress BUY ZONE & Cart on kind="item" Crafted Floods
---------------------------------------------------------------------------------------------------
do
    local BB_ECON = "TrackD-BB-Horde"
    local M0_BB = 987002
    local RG_BB = 987001
    local svM = ns.ITEMS[M0_BB]
    local svR = ns.ITEMS[RG_BB]
    local svRec = ns.RECIPES_BY_OUTPUT[M0_BB]
    ns.ITEMS[RG_BB] = { id = RG_BB, name = "BB Clean Ore", sell = 50, classID = 7 }
    ns.ITEMS[M0_BB] = { id = M0_BB, name = "BB Open Crafted Bar", sell = 100, classID = 7 }
    ns.ITEM_CLASS[RG_BB] = 7
    ns.ITEM_CLASS[M0_BB] = 7
    ns.RECIPES_BY_OUTPUT[M0_BB] = { {
        spellID = 987102, outputItemID = M0_BB, name = "BB Open Crafted Bar",
        prof = "mining", skill = 250, numMade = 1, acqType = "trainer",
        reagents = { { RG_BB, 1 } },
    } }
    ingestSnap(BB_ECON, NOW, {
        { id = RG_BB, spot = 100000, mkt = 100000, hist = 100000, qty = 100, vel = 80 },
        { id = M0_BB, spot = 210000, mkt = 250000, hist = 250000, qty = 80,  vel = 40 },
        { id = 4304,  spot = 400,    mkt = 600,    hist = 600,    qty = 500, vel = 300 },
    })

    local stocks = {
        -- kind == "item" (no recipe attached!) M0 craft trading at 21g (above 10g normCraft!) with -16% dip + 2.67x surge
        {
            key = "item:" .. tostring(M0_BB), kind = "item", itemID = M0_BB, name = "BB Open Crafted Bar",
            buyCount = 15, ledgerAvgBuyPrice = 250000, ahPrice = 210000, primaryPrice = 210000,
            buyDeltaPct = -16.0, deltaPct = -16.0, baseline = 250000, vol = 80, avgVol = 30,
            lo = 200000, hi = 260000, isWatched = true,
        },
        -- Raw Thick Leather (4304): STRUCTURAL_RAW_UPCYCLE exempt so raw reagent BUY ZONE still fires
        {
            key = "item:4304", kind = "item", itemID = 4304, name = "Thick Leather",
            buyCount = 40, ledgerAvgBuyPrice = 600, ahPrice = 400, primaryPrice = 400,
            buyDeltaPct = -33.3, deltaPct = -33.3, baseline = 600, vol = 500, avgVol = 200,
            lo = 380, hi = 620, isWatched = false,
        },
    }
    local stories = DBM.BuildHeadlines(stocks, {}, "7D", 1, 0, true, BB_ECON)
    local byId = {}
    for _, st in ipairs(stories or {}) do byId[st.id] = st end
    assertD(byId["deal_buy:item:" .. M0_BB] == nil and byId["deal_avg:item:" .. M0_BB] == nil
        and byId["surge:item:" .. M0_BB] == nil,
        "T-D06: Bloomberg buildHeadlines suppresses deal_buy/deal_avg/surge BUY ZONE on kind='item' M0 craft flood")
    assertD(byId["mover:item:" .. M0_BB] ~= nil and byId["mover:item:" .. M0_BB].cartItemID == nil,
        "T-D06: Bloomberg mover on crafted feeder strips 1-click Shopping Cart buy attachment")
    assertD(byId["deal_buy:item:4304"] ~= nil and byId["deal_buy:item:4304"].cartItemID == 4304,
        "Bloomberg preserves BUY ZONE + Cart for raw skinning reagent Thick Leather (4304)")

    ns.ITEMS[M0_BB], ns.ITEMS[RG_BB], ns.RECIPES_BY_OUTPUT[M0_BB] = svM, svR, svRec
end

---------------------------------------------------------------------------------------------------
-- 8. StockBookModel.lua: Normalized Pricing, Moat Sizing & Seeding, SKIP_LOSS BELOW_MAT vs LVL_DUMP
---------------------------------------------------------------------------------------------------
do
    local SB_ECON = "TrackD-SB-Horde"
    local RG_SB_LO = 988001
    local OUT_SPIKE = 988002
    local OUT_BM = 988003
    local OUT_LVL = 988004
    local sv = {}
    local function reg(id, name, sell, cls, rec)
        sv[id] = { i = ns.ITEMS[id], c = ns.ITEM_CLASS[id], s = ns.ITEM_VENDOR_SELL[id], r = ns.RECIPES_BY_OUTPUT[id] }
        ns.ITEMS[id] = { id = id, name = name, sell = sell, classID = cls }
        ns.ITEM_CLASS[id] = cls
        ns.ITEM_VENDOR_SELL[id] = sell
        if rec then ns.RECIPES_BY_OUTPUT[id] = { rec } end
    end
    reg(RG_SB_LO, "SB Lowball Mat", 50, 7, nil)
    reg(OUT_SPIKE, "SB Upward Wick Output", 100, 0, {
        spellID = 988102, outputItemID = OUT_SPIKE, name = "SB Upward Wick Output",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "trainer",
        reagents = { { RG_SB_LO, 1 } },
    })
    reg(OUT_BM, "SB Verified Below-Mat Elixir", 100, 0, {
        spellID = 988103, outputItemID = OUT_BM, name = "SB Verified Below-Mat Elixir",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "ah",
        reagents = { { RG_SB_LO, 4 } },
    })
    reg(OUT_LVL, "SB Chronic Leveling Boots", 500, 4, {
        spellID = 988104, outputItemID = OUT_LVL, name = "SB Chronic Leveling Boots",
        prof = "leatherworking", skill = 180, numMade = 1, acqType = "trainer",
        reagents = { { RG_SB_LO, 2 } },
    })

    ingestSnap(SB_ECON, NOW, {
        -- 1u lowball wick at 10000c before 40u at 100000c (7D = 100000c)
        { id = RG_SB_LO,  spot = 10000,  mkt = 100000, hist = 100000, qty = 41, vel = 60, isCommodity = true,
          depth = { { 10000, 1 }, { 100000, 40 } } },
        -- 1u upward sell spike at 500000c vs 7D = 90000c
        { id = OUT_SPIKE, spot = 500000, mkt = 500000, hist = 90000,  qty = 1,  vel = 20,
          h7d = { 90000, 90000, 90000, 90000, 90000, 90000, 90000, 500000 } },
        -- 6-gate verified BELOW_MAT: normCraft=40g, prior 7D=42g, spot=25g
        { id = OUT_BM,    spot = 250000, mkt = 420000, hist = 420000, qty = 30, vel = 25,
          h7d = { 420000, 420000, 420000, 420000, 420000, 420000, 420000, 290000 } },
        -- Chronic leveling dump: normCraft=20g, spot=8g, 7D=8.5g
        { id = OUT_LVL,   spot = 80000,  mkt = 85000,  hist = 85000,  qty = 25, vel = 15,
          h7d = { 85000, 85000, 85000, 85000, 85000, 85000, 85000, 80000 } },
    })
    _G.MerchantMasterDB.stockBook = _G.MerchantMasterDB.stockBook or {}
    _G.MerchantMasterDB.stockBook[SB_ECON] = nil
    SBM.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 1, defaultBatch = 1 }, SB_ECON)
    SBM.AddRecipe(ns.RECIPES_BY_OUTPUT[OUT_SPIKE][1], SB_ECON, { targetQty = 5 })
    SBM.AddRecipe(ns.RECIPES_BY_OUTPUT[OUT_BM][1], SB_ECON, { targetQty = 5 })
    SBM.AddRecipe(ns.RECIPES_BY_OUTPUT[OUT_LVL][1], SB_ECON, { targetQty = 5 })
    SBM.Invalidate(SB_ECON)
    local sbSnap = SBM.BuildSnapshot(SB_ECON, { now = NOW, force = true })

    local rSp = sbSnap.byItemID[OUT_SPIKE]
    local rBm = sbSnap.byItemID[OUT_BM]
    local rLv = sbSnap.byItemID[OUT_LVL]
    assertD(rSp ~= nil and rSp.sellPriceWickCapped == true and rSp.sellPriceC <= 135000 and rSp.hasLowMatWick == true
        and rSp.craftCostC >= 75000,
        "StockBookModel caps 1u upward sellPrice spike and floors 1u lowball reagent wick")
    assertD(rBm ~= nil and rBm.status == SBM.STATUS.SKIP_LOSS and rBm.belowMatVerified == true
        and rBm.preferBuyBelowMat == true and rBm.riskCode == "BELOW_MAT" and rBm.skipLossReason == "BELOW_MAT",
        "StockBookModel tags verified SKIP_LOSS row as BELOW_MAT with belowMatVerified=true")
    assertD(rLv ~= nil and rLv.status == SBM.STATUS.SKIP_LOSS and rLv.isLevelingRisk == true
        and rLv.belowMatVerified == false and rLv.riskCode == "LVL_DUMP" and rLv.skipLossReason == "LVL_DUMP",
        "StockBookModel tags chronic leveling SKIP_LOSS row as LVL_DUMP")

    -- Moat-aware sizing via public SBM.BuildSnapshot: M0=6%(5), M1=10%(8), M2=15%(12) on estDailySold=240, 8h upkeep
    local OUT_M2 = 988005
    reg(OUT_M2, "SB M2 BoP Pattern Elixir", 100, 0, {
        spellID = 988105, outputItemID = OUT_M2, name = "SB M2 BoP Pattern Elixir",
        prof = "alchemy", skill = 300, numMade = 1, acqType = "drop_bop",
        reagents = { { RG_SB_LO, 1 } },
    })
    SBM.AddRecipe(ns.RECIPES_BY_OUTPUT[OUT_M2][1], SB_ECON, { targetQty = 1 })
    local origVel = ns.Pricing.GetItemSnapshotVelocity
    ns.Pricing.GetItemSnapshotVelocity = function() return { estDailySold = 240, obsHours = 24 } end
    SBM.Invalidate(SB_ECON)
    local sbMoatSnap = SBM.BuildSnapshot(SB_ECON, { now = NOW, force = true })
    ns.Pricing.GetItemSnapshotVelocity = origVel
    local sugM0 = sbMoatSnap.byItemID[OUT_SPIKE]
    local sugM1 = sbMoatSnap.byItemID[OUT_BM]
    local sugM2 = sbMoatSnap.byItemID[OUT_M2]
    assertD(sugM0.suggestedTarget == 5 and sugM1.suggestedTarget == 8 and sugM2.suggestedTarget == 12,
        string.format("StockBookModel BuildSnapshot Moat share scaling M0=6%%(5), M1=10%%(8), M2=15%%(12) (got %s,%s,%s)",
            tostring(sugM0 and sugM0.suggestedTarget), tostring(sugM1 and sugM1.suggestedTarget), tostring(sugM2 and sugM2.suggestedTarget)))

    -- SeedStarterRecipes excludes isLevelingRisk and prefers M2+ over M0
    local origSearch = SBM.SearchCraftables
    local origAdd = SBM.AddRecipe
    local seededOrder = {}
    SBM.SearchCraftables = function()
        return {
            { itemID = OUT_LVL,   recipe = ns.RECIPES_BY_OUTPUT[OUT_LVL][1],   recipeYield = 1, isKnown = true, isLongCD = false, profitPerUnitG = 5.0, moatTier = 0, isLevelingRisk = true },
            { itemID = OUT_SPIKE, recipe = ns.RECIPES_BY_OUTPUT[OUT_SPIKE][1], recipeYield = 1, isKnown = true, isLongCD = false, profitPerUnitG = 4.0, moatTier = 0, isLevelingRisk = false },
            { itemID = OUT_BM,    recipe = ns.RECIPES_BY_OUTPUT[OUT_BM][1],    recipeYield = 1, isKnown = true, isLongCD = false, profitPerUnitG = 3.0, moatTier = 2, isLevelingRisk = false },
        }
    end
    SBM.AddRecipe = function(rec) seededOrder[#seededOrder + 1] = rec.outputItemID; return { itemID = rec.outputItemID } end
    local nSeed = SBM.SeedStarterRecipes(SB_ECON, { count = 5 })
    SBM.SearchCraftables = origSearch
    SBM.AddRecipe = origAdd
    assertD(nSeed == 2 and seededOrder[1] == OUT_BM and seededOrder[2] == OUT_SPIKE,
        "StockBookModel SeedStarterRecipes excludes isLevelingRisk and ranks M2+ ahead of M0")

    for id, s in pairs(sv) do
        ns.ITEMS[id], ns.ITEM_CLASS[id], ns.ITEM_VENDOR_SELL[id], ns.RECIPES_BY_OUTPUT[id] = s.i, s.c, s.s, s.r
    end
end

---------------------------------------------------------------------------------------------------
-- 9. RealmMarketModel.lua: Craft-Flood Warning Annotations & Deep Analysis Macro Caveat
---------------------------------------------------------------------------------------------------
do
    local RM_ECON = "TrackD-RM-Horde"
    local origGetData = RMM.GetData
    local ts = { NOW - 7200, NOW - 3600, NOW }
    local fakeSeg = {
        idx10 = { 1000, 960, 820 }, -- point 3 idx=82.0 < bLo=90.0
        bLo10 = { 900,  900, 900 },
        bHi10 = { 1100, 1100, 1100 },
        lots  = { 100,  110, 180 }, -- point 3 lots=180 > lHi=140 -> buy zone!
        lLo   = { 60,   60,  60 },
        lHi   = { 140,  140, 140 },
        vel   = { 50,   55,  60 },
        newQ  = { 10,   12,  25 },
        sold  = { 8,    9,   10 },
        canc  = { 2,    2,   3 },
        exp   = { 1,    1,   1 },
        act   = { 21,   24,  39 },
        mood1000 = { 0, -150, -450 },
        mov   = { 2,    3,   5 },
        cur   = { 820, -150, -120, -1, 180, 140, 1, 60, 0, 39, -450, 5 },
    }
    RMM.GetData = function()
        return {
            econKey = RM_ECON, updatedAt = NOW, windowDays = 7, isFallback = false,
            ts = ts,
            d = { all = fakeSeg, consumables = fakeSeg, herbs = fakeSeg },
        }
    end
    RMM.InvalidateCache()
    local slCons = RMM.GetSlice("consumables", "24h", RM_ECON)
    local slHerb = RMM.GetSlice("herbs", "24h", RM_ECON)
    assertD(slCons.isCraftedSeg == true and slCons.craftFloodWarning == true
        and type(slCons.buyZoneCaveat) == "string" and #slCons.zones == 1 and slCons.zones[1].craftFloodWarning == true,
        "RealmMarketModel annotates crafted-segment buy zones with craftFloodWarning & buyZoneCaveat")
    assertD(slHerb.isCraftedSeg == false and slHerb.craftFloodWarning == false and slHerb.buyZoneCaveat == nil,
        "RealmMarketModel keeps raw herbs segment free of craftFloodWarning")

    local macroM0 = RMM.GetDeepAnalysisMacroSummary(13423, RM_ECON)
    assertD(macroM0.itemIsCrafted == true and macroM0.itemMoatTier == 0
        and macroM0.craftFloodWarning == true and type(macroM0.buyZoneCaveat) == "string",
        "RealmMarketModel GetDeepAnalysisMacroSummary exports craftFloodWarning & moat metadata for M0 item")
    RMM.GetData = origGetData
    RMM.InvalidateCache()
end

---------------------------------------------------------------------------------------------------
-- 9b. Review-Pass Regressions: P1-1 MAT_WICK, P1-2 Arcanite/Upcycle LVL_DUMP, P2-2 Saturated M2
---------------------------------------------------------------------------------------------------
do
    local REG_ECON = "TrackD-Reg-Horde"

    -- Seed real items for P1-1 & P1-2:
    --   8170 Rugged Leather: 1u downward lowball 622c in front of 120u @ 1122c (7D=1122c)
    --   15564 Rugged Armor Kit (5x 8170): craftCost heals to 5610c, profitable @ 8000c (no MAT_WICK!)
    --   13465 Mountain Silversage: 1u upward spike 50g vs 2g 7D; 13466 Plaguebloom 2g; 8925 Crystal Vial 500c
    --   13452 Elixir of the Mongoose (2x 13465 + 2x 13466 + 1x 8925): sellPrice 15g, hasHighMatWick=true -> MAT_WICK!
    --   12360 Arcanite Bar (M3 + STRUCTURAL_XMUTE) & 4304 Thick Leather (STRUCTURAL_RAW_UPCYCLE): NOT LVL_DUMP!
    ingestSnap(REG_ECON, NOW, {
        { id = 8170,  spot = 622,    mkt = 1122,   hist = 1122,  qty = 121, numA = 12, vel = 300, isCommodity = true,
          depth = { { 622, 1 }, { 1122, 120 } },
          h7d = { 1120, 1125, 1122, 1118, 1124, 1122, 1122, 1122 } },
        { id = 15564, spot = 8000,   mkt = 8000,   hist = 8000,  qty = 20,  numA = 6,  vel = 40,  isCommodity = true,
          h7d = { 8000, 8000, 8000, 8000, 8000, 8000, 8000, 8000 } },
        { id = 13465, spot = 500000, mkt = 500000, hist = 20000, qty = 1,   numA = 1,  vel = 100, isCommodity = true,
          h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 500000 } },
        { id = 13466, spot = 20000,  mkt = 20000,  hist = 20000, qty = 100, numA = 10, vel = 100, isCommodity = true,
          h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 20000 } },
        { id = 8925,  spot = 500,    mkt = 500,    hist = 500,   qty = 500, numA = 5,  vel = 500, isCommodity = true },
        { id = 13452, spot = 150000, mkt = 150000, hist = 150000, qty = 25, numA = 8,  vel = 50,  isCommodity = true,
          h7d = { 150000, 150000, 150000, 150000, 150000, 150000, 150000, 150000 } },
        { id = 12359, spot = 50000,  mkt = 50000,  hist = 50000, qty = 100, numA = 10, vel = 80,  isCommodity = true },
        { id = 12363, spot = 300000, mkt = 300000, hist = 300000, qty = 60, numA = 8,  vel = 50,  isCommodity = true },
        { id = 12360, spot = 400000, mkt = 420000, hist = 420000, qty = 20, numA = 8,  vel = 40,  isCommodity = true,
          h7d = { 420000, 420000, 420000, 420000, 420000, 420000, 420000, 400000 } },
        { id = 4234,  spot = 250,    mkt = 250,    hist = 250,   qty = 200, numA = 10, vel = 200, isCommodity = true },
        { id = 4304,  spot = 600,    mkt = 600,    hist = 600,   qty = 300, numA = 15, vel = 250, isCommodity = true,
          h7d = { 600, 600, 600, 600, 600, 600, 600, 600 } },
    })

    -- P1-1 + P1-2 in StockBookModel
    _G.MerchantMasterDB.stockBook = _G.MerchantMasterDB.stockBook or {}
    _G.MerchantMasterDB.stockBook[REG_ECON] = nil
    SBM.SetSettings({ upkeepHours = 8, skipUnprofitable = true, minRestockPct = 25, minRestockQty = 1, defaultBatch = 1 }, REG_ECON)
    SBM.AddRecipe(ns.RECIPES_BY_OUTPUT[15564][1], REG_ECON, { targetQty = 5 })
    SBM.AddRecipe(ns.RECIPES_BY_OUTPUT[13452][1], REG_ECON, { targetQty = 5 })
    SBM.AddRecipe(ns.RECIPES_BY_OUTPUT[12360][1], REG_ECON, { targetQty = 5 })
    SBM.AddRecipe(ns.RECIPES_BY_OUTPUT[4304][1],  REG_ECON, { targetQty = 5 })
    SBM.Invalidate(REG_ECON)
    local regSnap = SBM.BuildSnapshot(REG_ECON, { now = NOW, force = true })

    local rKit = regSnap.byItemID[15564]
    local rMng = regSnap.byItemID[13452]
    local rArc = regSnap.byItemID[12360]
    local rThk = regSnap.byItemID[4304]
    assertD(rKit ~= nil and rKit.craftCostC >= 5500 and rKit.hasLowMatWick == true
        and rKit.hasHighMatWick == false and rKit.riskCode ~= "MAT_WICK",
        "P1-1: StockBookModel heals 1u Rugged Leather lowball without false MAT_WICK badge (cost="
        .. tostring(rKit and rKit.craftCostC) .. ", risk=" .. tostring(rKit and rKit.riskCode) .. ")")
    assertD(rMng ~= nil and rMng.hasHighMatWick == true and rMng.riskCode == "MAT_WICK",
        "P1-1: StockBookModel detects 1u upward Mountain Silversage spike via role='mid' and sets riskCode='MAT_WICK' (risk="
        .. tostring(rMng and rMng.riskCode) .. ")")
    assertD(rArc ~= nil and rArc.isLevelingRisk == false and rArc.riskCode ~= "LVL_DUMP" and rArc.moatTier == 3,
        "P1-2: StockBookModel never brands M3 Arcanite Bar (12360) as LVL_DUMP")
    assertD(rThk ~= nil and rThk.isLevelingRisk == false and rThk.riskCode ~= "LVL_DUMP",
        "P1-2: StockBookModel never brands raw leather upcycle Thick Leather (4304) as LVL_DUMP")

    -- P1-2 in SuperListModel & RealmMarketModel
    local aiArc = SLM_AI.EvaluateItem({
        itemID = 12360, name = "Arcanite Bar", sell = 5000, bop = false, usedInCount = 5,
        bestRecipe = ns.RECIPES_BY_OUTPUT[12360] and ns.RECIPES_BY_OUTPUT[12360][1] or nil,
    }, { economy = REG_ECON }, { econ = REG_ECON })
    assertD(aiArc ~= nil and aiArc.moatTier == 3 and aiArc.isLevelingRisk == false,
        "P1-2: SuperListModel AI.EvaluateItem never marks M3 Arcanite Bar (12360) as isLevelingRisk")

    local origRmGet = RMM.GetData
    local regSeg = {
        idx10 = { 1000 }, bLo10 = { 900 }, bHi10 = { 1100 },
        lots = { 100 }, lLo = { 60 }, lHi = { 140 },
        vel = { 50 }, newQ = { 10 }, sold = { 8 }, canc = { 2 }, exp = { 1 }, act = { 21 },
        mood1000 = { -350 }, mov = { 2 },
        cur = { 1000, 0, 0, 0, 100, 100, 0, 50, 0, 21, -350, 2 },
    }
    RMM.GetData = function()
        return { econKey = REG_ECON, updatedAt = NOW, windowDays = 7, isFallback = false, ts = { NOW }, d = { all = regSeg } }
    end
    RMM.InvalidateCache()
    local macroArc = RMM.GetDeepAnalysisMacroSummary(12360, REG_ECON)
    local macroThk = RMM.GetDeepAnalysisMacroSummary(4304, REG_ECON)
    assertD(macroArc ~= nil and macroArc.hasData == true and macroArc.itemMoatTier == 3 and macroArc.itemIsLevelingRisk == false,
        "P1-2: RealmMarketModel GetDeepAnalysisMacroSummary never marks Arcanite Bar (12360) as itemIsLevelingRisk")
    assertD(macroThk ~= nil and macroThk.hasData == true and macroThk.itemIsCrafted == false and macroThk.itemIsLevelingRisk == false,
        "P1-2: RealmMarketModel GetDeepAnalysisMacroSummary never marks Thick Leather (4304) as itemIsLevelingRisk")
    RMM.GetData = origRmGet
    RMM.InvalidateCache()

    -- P2-2: SniperEngine saturated M2 Camp Favor (1.05x vs 1.15x) on coalesced tiers!
    local ID_M2_RG = 989001
    local ID_M2_EQ = 989002
    local ID_M2_CM = 989003
    local svM2 = {}
    local function regM2(id, name, cls, rec)
        svM2[id] = { i = ns.ITEMS[id], c = ns.ITEM_CLASS[id], r = ns.RECIPES_BY_OUTPUT[id] }
        ns.ITEMS[id] = { id = id, name = name, sell = 500, classID = cls }
        ns.ITEM_CLASS[id] = cls
        if rec then ns.RECIPES_BY_OUTPUT[id] = { rec } end
    end
    regM2(ID_M2_RG, "Camp Satin Cloth", 7, nil)
    regM2(ID_M2_EQ, "Camp Favor Helm", 4, {
        spellID = 989102, outputItemID = ID_M2_EQ, name = "Camp Favor Helm",
        prof = "tailoring", skill = 300, numMade = 1, source = "camp", acqType = "camp", favorCost = 90,
        reagents = { { ID_M2_RG, 10 } },
    })
    regM2(ID_M2_CM, "Camp Favor Elixir", 0, {
        spellID = 989103, outputItemID = ID_M2_CM, name = "Camp Favor Elixir",
        prof = "alchemy", skill = 300, numMade = 1, source = "camp", acqType = "camp", favorCost = 90,
        reagents = { { ID_M2_RG, 10 } },
    })
    ingestSnap(REG_ECON, NOW, {
        { id = ID_M2_RG, spot = 100000,  mkt = 100000,  hist = 100000,  qty = 100, numA = 10, vel = 80, isCommodity = true },
        { id = ID_M2_EQ, spot = 800000,  mkt = 1120000, hist = 1120000, qty = 20,  numA = 20, vel = 12,
          h7d = { 1120000, 1120000, 1120000, 1120000, 1120000, 1120000, 1120000, 1120000 } },
        { id = ID_M2_CM, spot = 800000,  mkt = 1120000, hist = 1120000, qty = 25,  numA = 18, vel = 30, isCommodity = true,
          h7d = { 1120000, 1120000, 1120000, 1120000, 1120000, 1120000, 1120000, 1120000 } },
    })

    -- 20 individual equip listings collapsed into just 2 price tiers (1 @ 80g, 19 @ 112g); normCraft = 100g
    local satListings = {
        { auctionID = 99001, buyoutAmount = 800000, quantity = 1, itemLink = "|cff0070dd|Hitem:" .. ID_M2_EQ .. "|h[Camp Favor Helm]|h|r" },
    }
    for k = 2, 20 do
        satListings[k] = {
            auctionID = 99000 + k, buyoutAmount = 1120000, quantity = 1,
            itemLink = "|cff0070dd|Hitem:" .. ID_M2_EQ .. "|h[Camp Favor Helm]|h|r",
        }
    end
    local gapSatEq = SE.EvaluateItemGap(ID_M2_EQ, satListings, {
        econ = REG_ECON, refPrice = 1150000, dailySold = 12, ignorePlayerGold = true,
    })
    assertD(gapSatEq ~= nil and gapSatEq.moatTier == 2 and gapSatEq.elasticCeilC == 1050000
        and gapSatEq.relistPrice <= 1050000,
        "P2-2: EvaluateItemGap uses raw #listings (20 >= 15) for saturated M2 Camp 1.05x ceiling (got ceil="
        .. tostring(gapSatEq and gapSatEq.elasticCeilC) .. ", relist=" .. tostring(gapSatEq and gapSatEq.relistPrice) .. ")")

    -- 2 commodity price tiers with snapNA = 18 >= 15 -> saturated 1.05x ceiling (105g, NOT 115g)!
    -- At 80g (76.2% of 105g > 75% default buyCeilingPct, yet < 75% of 115g): saturated 105g rejects it!
    -- At 72g (68.6% of 105g <= 75%): accepted with elasticCeilC == 1050000 & relistPrice <= 1050000!
    local gapSatCmRej = SE.EvaluateCommodityGap(ID_M2_CM, {
        { unitPrice = 800000, quantity = 1 },
        { unitPrice = 1120000, quantity = 24 },
    }, { econ = REG_ECON, refPrice = 1150000, dailySold = 30, ignorePlayerGold = true })
    assertD(gapSatCmRej == nil,
        "P2-2: EvaluateCommodityGap saturated M2 (snapNA=18 >= 15) rejects 80g above 75% of 105g ceiling")

    local gapSatCm = SE.EvaluateCommodityGap(ID_M2_CM, {
        { unitPrice = 720000, quantity = 2 },
        { unitPrice = 1120000, quantity = 24 },
    }, { econ = REG_ECON, refPrice = 1150000, dailySold = 30, ignorePlayerGold = true })
    assertD(gapSatCm ~= nil and gapSatCm.moatTier == 2 and gapSatCm.elasticCeilC == 1050000
        and gapSatCm.relistPrice <= 1050000,
        "P2-2: EvaluateCommodityGap uses SnapshotStats numAuctions (18 >= 15) for saturated M2 Camp 1.05x ceiling (got ceil="
        .. tostring(gapSatCm and gapSatCm.elasticCeilC) .. ", relist=" .. tostring(gapSatCm and gapSatCm.relistPrice) .. ")")

    for id, s in pairs(svM2) do
        ns.ITEMS[id], ns.ITEM_CLASS[id], ns.RECIPES_BY_OUTPUT[id] = s.i, s.c, s.r
    end

    -- P1 (#3134): H._cdMemo invalidates on per-item AH scan (InvalidateItemPrices) & Bartering rank change (0 -> 2)
    local MEMO_ECON = "TrackD-Memo-Horde"
    ingestSnap(MEMO_ECON, NOW, {
        { id = 13465, spot = 10000,  mkt = 10000,  hist = 15000,  qty = 100, numA = 10, vel = 100, isCommodity = true,
          h7d = { 15000, 15000, 15000, 15000, 15000, 15000, 15000, 10000 } },
        { id = 13466, spot = 20000,  mkt = 20000,  hist = 20000,  qty = 100, numA = 10, vel = 100, isCommodity = true,
          h7d = { 20000, 20000, 20000, 20000, 20000, 20000, 20000, 20000 } },
        { id = 8925,  spot = 500,    mkt = 500,    hist = 500,    qty = 500, numA = 5,  vel = 500, isCommodity = true },
        { id = 13452, spot = 75000,  mkt = 75000,  hist = 75000,  qty = 20,  numA = 6,  vel = 40,  isCommodity = true },
        { id = 14048, spot = 4000,   mkt = 4000,   hist = 4000,   qty = 100, numA = 10, vel = 100, isCommodity = true,
          h7d = { 4000, 4000, 4000, 4000, 4000, 4000, 4000, 4000 } },
        { id = 8170,  spot = 1000,   mkt = 1000,   hist = 1000,   qty = 100, numA = 10, vel = 100, isCommodity = true,
          h7d = { 1000, 1000, 1000, 1000, 1000, 1000, 1000, 1000 } },
        { id = 14341, spot = 5000,   mkt = 5000,   hist = 5000,   qty = 50,  numA = 5,  vel = 50,  isCommodity = true },
        { id = 14046, spot = 45000,  mkt = 45000,  hist = 45000,  qty = 10,  numA = 4,  vel = 15 },
    })
    _G.MerchantMasterDB.ahPrices = _G.MerchantMasterDB.ahPrices or {}
    _G.MerchantMasterDB.ahPrices[MEMO_ECON] = {
        _scannedAt = NOW,
        [13465] = { price = 10000, minBuyout = 10000, qty = 100, numAuctions = 10, updatedAt = NOW },
    }
    local origCurEconMemo = ns.CurrentEconomyInfo
    local origBarterFn = ns.GetBarteringRank
    local origDbBarter = _G.MerchantMasterDB.superListBartering
    local mockBarter = 0
    ns.CurrentEconomyInfo = function() return { effectiveKey = MEMO_ECON, key = MEMO_ECON, label = MEMO_ECON } end
    ns.GetBarteringRank = function() return mockBarter end
    _G.MerchantMasterDB.superListBartering = 0
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    GFM.Invalidate()
    Top20.Invalidate()

    local gfmH = GFM._top20Helpers
    local H20m = Top20._helpers
    local t20Out = {}
    -- 1) Elixir of the Mongoose (13452): initial 6.05g -> per-item scan 13465 to 1.80g + InvalidateItemPrices -> 7.65g
    local secM1 = { itemID = 13452, minAskPx = 7.5, marketAvg7d = 7.5, listedQty = 20, numAuctions = 6 }
    gfmH.buildOrderBook(secM1, MEMO_ECON, false)
    H20m.evalCraftDefense(t20Out, 13452, 75000, MEMO_ECON, 6, 0.05, 40, 1250, false)
    local initGfmG = secM1.normCraftCostG
    local initT20G = t20Out.normCraftG
    assertD(initGfmG ~= nil and math.abs(initGfmG - 6.05) < 0.05 and initT20G ~= nil and math.abs(initT20G - 6.05) < 0.05,
        string.format("P1 (#3134): Initial Mongoose normCraft is 6.05g (gfm=%s, t20=%s)", tostring(initGfmG), tostring(initT20G)))

    -- Mutate ahPrices[MEMO_ECON][13465] to 1.80g WITHOUT changing _scannedAt or calling Top20.Invalidate()!
    _G.MerchantMasterDB.ahPrices[MEMO_ECON][13465] = { price = 18000, minBuyout = 18000, qty = 100, numAuctions = 10, updatedAt = NOW }
    if ns.InvalidateItemPrices then ns.InvalidateItemPrices({ 13465 }) end
    local realMngC = ns.CraftDefense.GetNormalizedCraftCost(13452, MEMO_ECON, { role = "floor", allowSubCraft = true })
    local secM2 = { itemID = 13452, minAskPx = 7.5, marketAvg7d = 7.5, listedQty = 20, numAuctions = 6 }
    gfmH.buildOrderBook(secM2, MEMO_ECON, false)
    H20m.evalCraftDefense(t20Out, 13452, 75000, MEMO_ECON, 6, 0.05, 40, 1250, false)
    assertD(realMngC ~= nil and math.abs(realMngC / 10000.0 - 7.65) < 0.05
        and secM2.normCraftCostG ~= nil and math.abs(secM2.normCraftCostG - (realMngC / 10000.0)) < 0.02
        and t20Out.normCraftG ~= nil and math.abs(t20Out.normCraftG - (realMngC / 10000.0)) < 0.02,
        string.format("P1 (#3134): InvalidateItemPrices refreshes Mongoose H._cdMemo to 7.65g (real=%.3fg, gfm=%s, t20=%s)",
            (realMngC or 0) / 10000.0, tostring(secM2.normCraftCostG), tostring(t20Out.normCraftG)))

    -- 2) Bartering rank 0 -> 2 on Runecloth Bag (14046): both GFM and Top20 immediately reflect Bartering discount!
    local realBag0 = ns.CraftDefense.GetNormalizedCraftCost(14046, MEMO_ECON, { role = "floor", allowSubCraft = true })
    local secB0 = { itemID = 14046, minAskPx = 4.5, marketAvg7d = 4.5, listedQty = 10, numAuctions = 4 }
    gfmH.buildOrderBook(secB0, MEMO_ECON, false)
    H20m.evalCraftDefense(t20Out, 14046, 45000, MEMO_ECON, 4, 0.05, 15, 1000, false)
    local gfmBag0, t20Bag0 = secB0.normCraftCostG, t20Out.normCraftG

    mockBarter = 2
    _G.MerchantMasterDB.superListBartering = 2
    local realBag2 = ns.CraftDefense.GetNormalizedCraftCost(14046, MEMO_ECON, { role = "floor", allowSubCraft = true })
    local secB2 = { itemID = 14046, minAskPx = 4.5, marketAvg7d = 4.5, listedQty = 10, numAuctions = 4 }
    gfmH.buildOrderBook(secB2, MEMO_ECON, false)
    H20m.evalCraftDefense(t20Out, 14046, 45000, MEMO_ECON, 4, 0.05, 15, 1000, false)
    assertD(realBag0 ~= nil and realBag2 ~= nil and realBag2 < realBag0
        and gfmBag0 ~= nil and t20Bag0 ~= nil
        and secB2.normCraftCostG ~= nil and math.abs(secB2.normCraftCostG - (realBag2 / 10000.0)) < 0.01
        and t20Out.normCraftG ~= nil and math.abs(t20Out.normCraftG - (realBag2 / 10000.0)) < 0.01
        and secB2.normCraftCostG < gfmBag0 and t20Out.normCraftG < t20Bag0,
        string.format("P1 (#3134): Bartering 0->2 invalidates H._cdMemo on Runecloth Bag 14046 (real %.3fg->%.3fg, gfm %s->%s, t20 %s->%s)",
            (realBag0 or 0) / 10000.0, (realBag2 or 0) / 10000.0, tostring(gfmBag0), tostring(secB2.normCraftCostG),
            tostring(t20Bag0), tostring(t20Out.normCraftG)))

    ns.CurrentEconomyInfo = origCurEconMemo
    ns.GetBarteringRank = origBarterFn
    _G.MerchantMasterDB.superListBartering = origDbBarter
    _G.MerchantMasterDB.ahPrices[MEMO_ECON] = nil
    if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
    GFM.Invalidate()
    Top20.Invalidate()
end

---------------------------------------------------------------------------------------------------
-- 10. T-D12: Lua 5.1 Bytecode, OP_SETGLOBAL == 0, Pure ASCII & Zero Steady-State GC Invariants
---------------------------------------------------------------------------------------------------
do
    local function inspectFile(relPath)
        local fullPath = addonDir .. relPath
        local fh = assert(io.open(fullPath, "rb"), "cannot open " .. fullPath)
        local src = fh:read("*a")
        fh:close()
        local nonAscii = 0
        for i = 1, #src do
            if src:byte(i) >= 128 then nonAscii = nonAscii + 1 end
        end
        local fn = assert(loadstring(src, "@" .. relPath))
        local dump = string.dump(fn)
        local intSize = dump:byte(8)
        local sizeT = dump:byte(9)
        local instSize = dump:byte(10)
        local numSize = dump:byte(11)
        local pos = 13
        local function readU32()
            local a, b, c, d = dump:byte(pos, pos + 3)
            pos = pos + 4
            return a + b * 256 + c * 65536 + d * 16777216
        end
        local function readInt(sz)
            local v, m = 0, 1
            for _ = 1, sz do v = v + dump:byte(pos) * m; m = m * 256; pos = pos + 1 end
            return v
        end
        local function skipStr()
            local len = readInt(sizeT)
            pos = pos + len
        end
        local maxLoc, maxUp, setGlobal, topLoc = 0, 0, 0, 0
        local function readProto(isRoot)
            skipStr()
            readInt(intSize); readInt(intSize)
            local nups = dump:byte(pos); local nparams = dump:byte(pos + 1)
            pos = pos + 4
            if nups > maxUp then maxUp = nups end
            local codeN = readInt(intSize)
            for _ = 1, codeN do
                local inst = readU32()
                if (inst % 64) == 7 then setGlobal = setGlobal + 1 end
            end
            local kN = readInt(intSize)
            for _ = 1, kN do
                local kt = dump:byte(pos); pos = pos + 1
                if kt == 1 then pos = pos + 1
                elseif kt == 3 then pos = pos + numSize
                elseif kt == 4 then skipStr() end
            end
            local pN = readInt(intSize)
            for _ = 1, pN do readProto(false) end
            local lineN = readInt(intSize)
            pos = pos + lineN * intSize
            local locN = readInt(intSize)
            local ev = {}
            for _ = 1, locN do
                skipStr()
                local s = readInt(intSize)
                local e = readInt(intSize)
                ev[#ev + 1] = { pc = s, d = 1 }
                ev[#ev + 1] = { pc = e + 1, d = -1 }
            end
            table.sort(ev, function(x, y) if x.pc ~= y.pc then return x.pc < y.pc end return x.d < y.d end)
            local cur, peak = nparams, nparams
            for i = 1, #ev do cur = cur + ev[i].d; if cur > peak then peak = cur end end
            if peak > maxLoc then maxLoc = peak end
            if isRoot then topLoc = peak end
            local upN = readInt(intSize)
            for _ = 1, upN do skipStr() end
        end
        readProto(true)
        return { topLoc = topLoc, maxLoc = maxLoc, maxUp = maxUp, setGlobal = setGlobal, nonAscii = nonAscii }
    end

    local checks = {
        { "SniperEngine.lua",            143, 150, 40, true },
        { "GoblinFinanceModel.lua",      150, 150, 40, true },
        { "GoblinFinanceTop20.lua",      150, 150, 40, true },
        { "Pricing.lua",                 154, 154, 40, false },
        { "Calculators.lua",             150, 150, 40, false },
        { "SuperListModel.lua",          150, 150, 40, false },
        { "DashboardBloombergModel.lua", 150, 150, 40, true },
        { "StockBookModel.lua",          150, 150, 40, true },
        { "RealmMarketModel.lua",        150, 150, 40, true },
        { "tests/test_track_d_craft_defense.lua", 150, 150, 40, true },
    }
    for _, spec in ipairs(checks) do
        local bc = inspectFile(spec[1])
        assertD(bc.setGlobal == 0, "T-D12: " .. spec[1] .. " has OP_SETGLOBAL == 0 (got " .. bc.setGlobal .. ")")
        assertD(bc.topLoc <= spec[2], "T-D12: " .. spec[1] .. " topLoc <= " .. spec[2] .. " (got " .. bc.topLoc .. ")")
        assertD(bc.maxLoc <= spec[3], "T-D12: " .. spec[1] .. " maxLoc <= " .. spec[3] .. " (got " .. bc.maxLoc .. ")")
        assertD(bc.maxUp <= spec[4], "T-D12: " .. spec[1] .. " maxUp <= " .. spec[4] .. " (got " .. bc.maxUp .. ")")
        if spec[5] then
            assertD(bc.nonAscii == 0, "T-D12: " .. spec[1] .. " is pure ASCII (got " .. bc.nonAscii .. " non-ASCII bytes)")
        end
    end

    -- Zero steady-state GC over 1,000 repeated Top20 evalCraftDefense calls
    local H20 = Top20._helpers
    local gcOut = {}
    for _ = 1, 20 do H20.evalCraftDefense(gcOut, 13452, 250000, TD_ECON, 6, 0.05, 50, 200, true) end
    collectgarbage("collect"); collectgarbage("collect")
    local memBefore = collectgarbage("count")
    for _ = 1, 1000 do H20.evalCraftDefense(gcOut, 13452, 250000, TD_ECON, 6, 0.05, 50, 200, true) end
    collectgarbage("collect"); collectgarbage("collect")
    local memAfter = collectgarbage("count")
    local gcDeltaKB = math.max(0, memAfter - memBefore)
    assertD(gcDeltaKB <= 0.1, string.format("T-D12: 1000x evalCraftDefense steady GC <= 0.1 KB (got %.6f KB)", gcDeltaKB))
end

print(string.format("PASS: test_track_d_craft_defense (%d assertions)", localChecks))
