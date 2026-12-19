local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, frames = dofile(S .. "host_fixture.lua")

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

local app = ns.app
local cb = app.cartBuyer
local modal = app.ui.cartBuyerModal
check(cb ~= nil, "app.cartBuyer engine exposed")
check(modal ~= nil, "app.ui.cartBuyerModal floating window exposed")
check(app.isBuiltInAHBuyerEnabled == nil, "legacy app.isBuiltInAHBuyerEnabled removed")
check(app.setBuiltInAHBuyer == nil, "legacy app.setBuiltInAHBuyer removed")
check(app.multiSearchAuctionator == nil, "legacy app.multiSearchAuctionator removed")
check(app.sendShoppingRowsToAuctionator == nil, "legacy app.sendShoppingRowsToAuctionator removed")
check(type(app.multiSearchBuyer) == "function", "app.multiSearchBuyer defined")
check(type(app.sendShoppingRowsToBuyer) == "function", "app.sendShoppingRowsToBuyer defined")
check(type(app.openCartBuyer) == "function", "app.openCartBuyer defined")

-- 1. Standalone Built-in AH Buyer is the sole native path even if Auctionator global exists
local origAuctionator = _G.Auctionator
local atrCalled = 0
_G.Auctionator = { API = { v1 = { MultiSearchAdvanced = function() atrCalled = atrCalled + 1 end } } }
check(app.ui.shopPanel.buyerModeBtn == nil, "Legacy Buyer mode toggle button removed from Shopping panel")
check(app.ui.shopPanel.buyAllBtn:GetText() == "Send to Auction House", "Standalone CTA shows Send to Auction House")
local dashAucLabel = (app.ui.dashAucBtn._mmLabel and app.ui.dashAucBtn._mmLabel:GetText()) or app.ui.dashAucBtn:GetText()
check(dashAucLabel == "Buy on AH", "Dashboard CTA shows Buy on AH")

-- Track Blizzard searchAH calls and ensure protected purchase APIs are NEVER called by addon code
_G.AuctionHouseFrame:Show()
local protectedCalled = false
local mockLiveCommodity = {
	[2770] = { { unitPrice = 1500, quantity = 50 } }, -- 15s live vs 1s cart target (+1400%!)
	[2771] = { { unitPrice = 90, quantity = 50 } },   -- 90c live vs 100c cart target (OK)
}
_G.C_AuctionHouse = {
	StartCommoditiesPurchase = function() protectedCalled = true end,
	ConfirmCommoditiesPurchase = function() protectedCalled = true end,
	PlaceBid = function() protectedCalled = true end,
	GetNumCommoditySearchResults = function(itemID)
		return mockLiveCommodity[itemID] and #mockLiveCommodity[itemID] or 0
	end,
	GetCommoditySearchResultInfo = function(itemID, idx)
		return mockLiveCommodity[itemID] and mockLiveCommodity[itemID][idx] or nil
	end,
}

local ahSearches = {}
local origSearchAH = app.searchAH
app.searchAH = function(name, qty, itemID)
	ahSearches[#ahSearches + 1] = { name = name, qty = qty, itemID = itemID }
	return true
end

-- Also make C_Timer.After immediate for deterministic auto-advance check
local origAfter = _G.C_Timer and _G.C_Timer.After
if _G.C_Timer then
	_G.C_Timer.After = function(_, fn) fn() end
end

-- 3. Send shopping rows -> opens sidecar, deduplicates Copper Ore (5 + 3 = 8), opens item 1 in Blizzard native AH
atrCalled = 0
local opened = app.sendShoppingRowsToBuyer({
	{ name = "Copper Ore", itemID = 2770, qty = 5, ahUnitPrice = 100 },
	{ name = "Copper Ore", itemID = 2770, qty = 3, ahUnitPrice = 100 },
	{ name = "Tin Ore", itemID = 2771, qty = 5, ahUnitPrice = 100 },
	{ name = "Rare Recipe", itemID = 19019, qty = 1, ahUnitPrice = 25000 },
	{ name = "Crafted Bar", itemID = 2840, qty = 2, makeMyself = true },
	{ name = "Vendor Flux", itemID = 2880, qty = 3, isVendor = true },
}, "Shopping List")
_G.Auctionator = origAuctionator

check(opened == true, "sendShoppingRowsToBuyer returns true in standalone built-in mode")
check(atrCalled == 0, "Standalone built-in mode never invokes Auctionator")
check(modal:IsShown(), "Built-in AH Cart sidecar opens")
check(protectedCalled == false, "Zero protected purchase APIs called by addon code")

local st = cb.GetState()
check(#st.items == 3, "Cart loaded 3 deduplicated AH items, got " .. #st.items)
check(st.items[1].needed == 8 and st.items[1].itemID == 2770, "Duplicate Copper Ore merged to qty 8")
check(#ahSearches == 1 and ahSearches[1].itemID == 2770 and ahSearches[1].qty == 8,
	"Item 1 opened directly in Blizzard native AH with qty 8 pre-filled")
check(st.items[1].status == "active", "Item 1 marked active (In AH)")
check(st.items[1].targetUnit == 100, "Item 1 preserves shopping cart target price (100c = 1s)")

-- 3b. Blizzard live AH results arrive at 15s (1500c) vs 1s (100c) cart price -> flags +1400% PRICE JUMP!
ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
check(st.items[1].liveUnit == 1500, "Item 1 captures live AH unit price (1500c = 15s)")
check(st.items[1].priceDeltaPct == 1400 and st.items[1].priceAlert == "high",
	"1s -> 15s jump triggers high price alert (+1400%)")
check(st.noticeKind == "danger", "Price jump sets danger notice banner")

-- 4. User buys in Blizzard's native AH: ConfirmCommoditiesPurchase hook + COMMODITY_PURCHASE_SUCCEEDED
-- Partial buy (3 of 8) keeps item 1 active with remaining=5 and reloads AH qty to 5
cb.OnCommodityPurchaseConfirmed(2770, 3)
ns.MarketScan.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(st.items[1].bought == 3 and st.items[1].remaining == 5 and st.items[1].status == "active",
	"Partial native purchase updates bought=3 remaining=5")
check(#ahSearches == 2 and ahSearches[2].itemID == 2770 and ahSearches[2].qty == 5,
	"Partial native purchase reloads Blizzard AH with remaining qty 5")

-- Remaining buy (5 of 8) marks item 1 done and auto-opens item 2 (Tin Ore, qty 5) in Blizzard AH!
cb.OnCommodityPurchaseConfirmed(2770, 5)
ns.MarketScan.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(st.items[1].bought == 8 and st.items[1].remaining == 0 and st.items[1].status == "done",
	"Completed native purchase marks item 1 done")
check(st.activeIndex == 2 and st.items[2].status == "active", "Auto-advanced to item 2 (Tin Ore)")
check(#ahSearches == 3 and ahSearches[3].itemID == 2771 and ahSearches[3].qty == 5,
	"Auto-opened item 2 (Tin Ore, qty 5) in Blizzard native AH")
ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2771)
check(st.items[2].liveUnit == 90 and st.items[2].priceAlert == "ok" and st.noticeKind == "positive",
	"Live price at/below cart target (90c <= 100c) marks priceAlert=ok")

-- 5. MarkBought on item 2 marks it done and auto-opens item 3 (Rare Recipe, qty 1)
cb.MarkBought()
check(st.items[2].status == "done" and st.items[2].remaining == 0, "MarkBought completes item 2")
check(st.activeIndex == 3 and st.items[3].status == "active", "MarkBought auto-advances to item 3")
check(#ahSearches == 4 and ahSearches[4].itemID == 19019 and ahSearches[4].qty == 1,
	"Auto-opened item 3 (Rare Recipe, qty 1) in Blizzard native AH")
check(protectedCalled == false, "Protected purchase APIs still never called directly by addon")

-- 6. Legacy Switch to Auctionator button is completely removed from Cart sidecar
check(modal.modeBtn == nil, "Legacy Switch to Auctionator button removed from Cart sidecar")
modal:Hide()

-- Helper to dispatch WoW events through all registered frames
local function fireEvent(ev, ...)
	for _, f in ipairs(frames) do
		if f._events and f._events[ev] and f._scripts and f._scripts.OnEvent then
			f._scripts.OnEvent(f, ev, ...)
		end
	end
end

-- 7. Provenance threading, multi-recipe merging, main panel minimize/restore, waiting state & Buying For slide-out
MerchantMasterDB.ahBuyerExtended = false
local mainPanel = app.panel
local shopModal = app.ui.shopModal
check(mainPanel ~= nil and shopModal ~= nil, "Main panel and shopModal exposed")

-- Show both main panel and shopping cart modal, then close AH to test AH Closed Waiting state
mainPanel:Show()
shopModal:Show()
_G.AuctionHouseFrame:Hide()
ahSearches = {}

local provOpened = app.sendShoppingRowsToBuyer({
	{
		name = "Small Flame Sac",
		itemID = 4402,
		qty = 22,
		ahUnitPrice = 1450,
		isSubRow = true,
		parentSubName = "Fire Oil",
		categoryName = "Fire Protection Potion",
		sourceKind = "leveling",
		sourceLabel = "Leveling #12",
	},
	{
		name = "Dreamfoil",
		itemID = 13463,
		qty = 6,
		ahUnitPrice = 8200,
		categoryName = "Elixir of the Mongoose",
		sourceKind = "craft_order",
		sourceLabel = "Daily Craft",
	},
	{
		name = "Dreamfoil",
		itemID = 13463,
		qty = 4,
		ahUnitPrice = 8200,
		categoryName = "Elixir of the Mongoose",
		sourceKind = "craft_order",
		sourceLabel = "Daily Craft",
	},
	{
		name = "Dreamfoil",
		itemID = 13463,
		qty = 2,
		ahUnitPrice = 8200,
		categoryName = "Greater Fire Protection Potion",
		sourceKind = "craft_order",
		sourceLabel = "Craft Order",
	},
}, "Shopping List")

check(provOpened == true, "enterAHBuyingMode succeeds when AH is closed")
check(app._ahBuyingMode == true, "app._ahBuyingMode flag active")
check(modal:IsShown(), "AH Trade Strip opens when AH is closed")
check(not mainPanel:IsShown(), "enterAHBuyingMode hides giant main panel cleanly")
check(not shopModal:IsShown(), "enterAHBuyingMode hides shopping cart modal cleanly")

-- Provenance verification
local pst = cb.GetState()
check(#pst.items == 2, "Loaded 2 deduplicated AH items with provenance")
check(pst.items[1].itemID == 4402 and pst.items[1].needed == 22, "Item 1 is 22x Small Flame Sac")
check(pst.items[1].provenance and #pst.items[1].provenance == 1, "Small Flame Sac has 1 provenance chain")
check(pst.items[1].provenance[1].subCraftName == "Fire Oil", "Sub-craft Fire Oil preserved")
check(pst.items[1].provenance[1].targetName == "Fire Protection Potion", "Target Fire Protection Potion preserved")
check(pst.items[1].provenance[1].sourceLabel == "Leveling #12", "Leveling #12 source label preserved")

check(pst.items[2].itemID == 13463 and pst.items[2].needed == 12, "Shared Dreamfoil summed to 12")
check(pst.items[2].provenance and #pst.items[2].provenance == 2, "Dreamfoil merged duplicate Mongoose rows into 2 distinct destinations")
check(pst.items[2].provenance[1].targetName == "Elixir of the Mongoose" and pst.items[2].provenance[1].qty == 10,
	"Duplicate Dreamfoil -> Mongoose entries merged (6 + 4 = 10)")
check(pst.items[2].provenance[2].targetName == "Greater Fire Protection Potion" and pst.items[2].provenance[2].qty == 2,
	"Second Dreamfoil destination preserved (2x Greater Fire Protection Potion)")

local dests = cb.GetAllDestinations()
check(#dests == 3, "GetAllDestinations returns 3 unique destination goals, got " .. #dests)

-- Strict AH Closed Waiting state checks (NO Open AH button, NO subtext, ONLY exact text!)
check(pst.waitingForAH == true, "CartBuyer tracks waitingForAH = true while AH closed")
check(modal.waitingBanner and modal.waitingBanner:IsShown(), "Waiting banner shown while AH is closed")
check(modal.waitingFs and modal.waitingFs:GetText() == "Please open Auction House to start.",
	"Waiting banner text is strictly 'Please open Auction House to start.'")
check(modal.spotlightCard and not modal.spotlightCard:IsShown(),
	"Spotlight card (with Open in AH button) is completely hidden while AH is closed")
check(modal.rows[1]:IsShown() and modal.rows[2]:IsShown(), "Item cards remain visible while waiting for AH")
check(#ahSearches == 0, "No Blizzard AH search fired while AH is closed")

-- Buying For slide-out toggle works even while waiting
check(math.floor(modal:GetWidth() + 0.5) == 396, "Compact AH Trade Strip width is 396")
check(modal.treePane and not modal.treePane:IsShown(), "Craft Tree slide-out pane hidden when compact")
modal.extendBtn:Click("LeftButton")
check(math.floor(modal:GetWidth() + 0.5) == 706, "Extended Buying For widens AH Trade Strip to 706")
check(MerchantMasterDB.ahBuyerExtended == true, "Buying For extended state persisted to SavedVariables")
check(modal.treePane:IsShown(), "Craft Tree slide-out pane visible when Buying For is toggled ON")
check(modal.treeChainNodes[1]:IsShown() and modal.treeChainNodes[2]:IsShown() and modal.treeChainNodes[3]:IsShown(),
	"3-step sub-craft chain (Small Flame Sac -> Fire Oil -> Fire Protection Potion) rendered in Craft Tree")
check(modal.treeChainNodes[2].textFs:GetText():find("Fire Oil", 1, true) ~= nil, "Chain node 2 mentions Fire Oil sub-craft")
check(modal.treeDestRows[1]:IsShown() and modal.treeDestRows[2]:IsShown() and modal.treeDestRows[3]:IsShown(),
	"All 3 Cart Destinations populated in right pane")

-- AUCTION_HOUSE_SHOW while waiting: hides waitingBanner, shows spotlightCard, auto-loads item #1, keeps main panel hidden!
_G.AuctionHouseFrame:Show()
fireEvent("AUCTION_HOUSE_SHOW")
check(not modal.waitingBanner:IsShown(), "AUCTION_HOUSE_SHOW hides waiting banner")
check(modal.spotlightCard:IsShown(), "AUCTION_HOUSE_SHOW reveals Active Deal Spotlight card")
check(pst.waitingForAH == false, "waitingForAH cleared on AUCTION_HOUSE_SHOW")
check(not mainPanel:IsShown(), "AUCTION_HOUSE_SHOW keeps giant main panel hidden while in AH Buying Mode")
check(#ahSearches == 1 and ahSearches[1].itemID == 4402 and ahSearches[1].qty == 22,
	"AUCTION_HOUSE_SHOW auto-loads item #1 (22x Small Flame Sac) in Blizzard AH")

-- AUCTION_HOUSE_CLOSED returns modal cleanly to Waiting state when items remain unbought
_G.AuctionHouseFrame:Hide()
fireEvent("AUCTION_HOUSE_CLOSED")
check(modal:IsShown(), "AH Trade Strip stays visible when AH closes mid-queue")
check(modal.waitingBanner:IsShown(), "Waiting banner returns on AUCTION_HOUSE_CLOSED")
check(not modal.spotlightCard:IsShown(), "Spotlight card hides again on AUCTION_HOUSE_CLOSED")
check(modal.waitingFs:GetText() == "Please open Auction House to start.", "Exact waiting text preserved after AH closes")

-- Collapse Buying For back to compact 396
modal.extendBtn:Click("LeftButton")
check(math.floor(modal:GetWidth() + 0.5) == 396, "Toggling Buying For OFF collapses width back to 396")
check(not modal.treePane:IsShown(), "Craft Tree pane hidden after collapse")

-- Restore Full button exits AH Buying Mode and restores main MerchantMaster panel
modal.restoreBtn:Click("LeftButton")
check(app._ahBuyingMode == false, "Restore Full clears app._ahBuyingMode")
check(not modal:IsShown(), "Restore Full hides AH Trade Strip")
check(mainPanel:IsShown(), "Restore Full restores full MerchantMaster window")

-- 8. V3 Owner Upgrades: Overview stats (qty+price), Expected/Live/Diff Spotlight, centered Open in AH,
--    Auctionator hidden, NO "For ..." row hints, NO "Crafting Order" dest pills, selectable destination filter,
--    and genuine scrolling + visible scrollbars on BOTH Buying List and All Cart Destinations!
_G.AuctionHouseFrame:Show()
MerchantMasterDB.ahBuyerExtended = true
local v3Rows = {}
for idx = 1, 10 do
	local destName = "Craft Goal " .. tostring(idx <= 8 and idx or (idx - 2))
	v3Rows[#v3Rows + 1] = {
		name = "Reagent " .. tostring(idx),
		itemID = 50000 + idx,
		qty = 5,
		ahUnitPrice = 1000, -- 10s expected each
		categoryName = destName,
		sourceKind = "craft_order",
		sourceLabel = "Crafting Order",
	}
end
mockLiveCommodity[50001] = { { unitPrice = 800, quantity = 50 } }  -- -20% cheaper (-2s)
mockLiveCommodity[50002] = { { unitPrice = 1000, quantity = 50 } } -- exact match (0c / 0%)
mockLiveCommodity[50003] = { { unitPrice = 1300, quantity = 50 } } -- +30% jump (+3s)

ahSearches = {}
local v3Ok = app.sendShoppingRowsToBuyer(v3Rows, "Shopping List")
check(v3Ok == true, "V3 10-item / 8-destination cart loaded")

-- 8a. Auctionator button completely removed from AH Trade Strip
check(modal.modeBtn == nil, "Auctionator button is removed from AH Trade Strip")

-- 8b. Centered Open in AH button (no off-center left dot!)
check(modal.buyBtn.dot == nil, "Open in AH has no off-center left dot")
check(modal.buyBtn:GetText() == "Open in AH", "Open in AH label preserved")

local function stripColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

-- 8c. Bigger Spotlight with Expected / Live AH / Difference + zero clutter
ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 50001)
local v3st = cb.GetState()
check(v3st.items[1].priceDiffCopper == -200 and v3st.items[1].priceDeltaPct == -20,
	"Cheaper live AH stores signed priceDiffCopper=-200 and priceDeltaPct=-20")
check(modal.metricsBox and modal.metricsBox:IsShown(), "Expected / Live AH / Difference metrics box shown in Spotlight")
check(stripColors(modal.spotExpectedFs:GetText()):find("10s", 1, true) ~= nil, "Spotlight Expected shows 10s, got: " .. stripColors(modal.spotExpectedFs:GetText()))
check(stripColors(modal.spotLiveFs:GetText()):find("8s", 1, true) ~= nil, "Spotlight Live AH shows 8s, got: " .. stripColors(modal.spotLiveFs:GetText()))
check(stripColors(modal.spotDiffFs:GetText()):find("-20%", 1, true) ~= nil, "Spotlight Difference shows negative -20% savings")
check(modal.noticeFs:IsShown() and modal.noticeBar and modal.noticeBar:IsShown(), "Live notice pill bar shown when notice text is active")

-- Exact match check on item 2
cb.SelectItem(2)
ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 50002)
check(v3st.items[2].priceDiffCopper == 0 and v3st.items[2].priceDeltaPct == 0, "Exact match diff is 0c / 0%")
check(modal.spotDiffFs:GetText():find("0%", 1, true) ~= nil, "Spotlight Difference shows 0c (0%) on exact match")

-- Pricier check on item 3
cb.SelectItem(3)
ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 50003)
check(v3st.items[3].priceDiffCopper == 300 and v3st.items[3].priceDeltaPct == 30, "Pricier live AH stores +300c / +30%")
check(modal.spotDiffFs:GetText():find("+30%", 1, true) ~= nil, "Spotlight Difference shows +30% warning")

-- 8d. Overview stats track Bought & To Buy in BOTH price and quantities
cb.MarkBought(1) -- 5 units at 800c live = 4000c spent
local ov = cb.GetOverviewStats()
check(ov.totalItems == 10 and ov.boughtItems == 1 and ov.remainingItems == 9, "Overview item counts: 1/10 bought, 9 remaining")
check(ov.totalUnits == 50 and ov.boughtUnits == 5 and ov.remainingUnits == 45, "Overview unit counts: 5/50 qty bought, 45 remaining")
check(ov.spentCopper == 4000, "Overview spentCopper tracks exact 4000c (40s) spent")
check(ov.totalEstCopper == 50000, "Overview totalEstCopper is 50000c (5g)")
check(modal.summaryFs:GetText():find("Bought:", 1, true) ~= nil and modal.summaryFs:GetText():find("5/50 qty", 1, true) ~= nil,
	"Ribbon line 1 displays Bought items, qty, and spent price")
check(modal.toBuySummaryFs:GetText():find("To Buy:", 1, true) ~= nil and modal.toBuySummaryFs:GetText():find("45 qty", 1, true) ~= nil,
	"Ribbon line 2 displays To Buy items, qty, and remaining/total price")

-- 8e. Buying List rows have NO "For ..." subtitle & visible scrollbar when > 8 items
check(not modal.rows[1].cells.hint:IsShown(), "Buying List rows hide 'For ...' subtitle")
check(modal.listScrollTrack:IsShown(), "Buying List scrollbar visible for 10 items (> 8 visible)")
local firstIdxBefore = modal.rows[1]._itemIndex
modal.SetListScrollOffset(2)
check(modal.GetListScrollOffset() == 2 and modal.rows[1]._itemIndex == firstIdxBefore + 2,
	"Buying List scrolls cleanly via offset")
modal.SetListScrollOffset(0)

-- 8f. All Cart Destinations: NO "Crafting Order" pills, visible scrollbar when > 5 goals, and clickable filtering!
local allDests = cb.GetAllDestinations()
check(#allDests == 8, "GetAllDestinations returns all 8 destinations (no cap), got " .. #allDests)
check(modal.treeDestRows[1].tagPill == nil, "All Cart Destinations have NO 'Crafting Order' source pills")
check(modal.treeDestRows[1].progFs:GetText():find("1/1", 1, true) ~= nil, "Destination 1 shows clean bought progress 1/1")
check(modal.destScrollTrack:IsShown(), "All Cart Destinations scrollbar visible for 8 goals (> 5 visible)")
local firstDestBefore = modal.treeDestRows[1]._destKey
modal.SetDestScrollOffset(2)
check(modal.GetDestScrollOffset() == 2 and modal.treeDestRows[1]._destKey ~= firstDestBefore,
	"All Cart Destinations scrolls cleanly via offset")
modal.SetDestScrollOffset(0)

-- Click Craft Goal 7 (which has 2 reagents: Reagent 7 and Reagent 9)
modal.SetDestScrollOffset(3) -- brings Craft Goal 7 into visible slots (goals 4,5,6,7,8 -> slot 4)
local clickedGoal7 = false
for _, dr in ipairs(modal.treeDestRows) do
	if dr:IsShown() and dr._destKey == "Craft Goal 7" then
		dr:Click("LeftButton")
		clickedGoal7 = true
		break
	end
end
check(clickedGoal7 == true, "Found and clicked Craft Goal 7 in scrolled Destinations list")
check(cb.GetDestinationFilter() == "Craft Goal 7", "Clicking destination activates destination filter")
check(modal.filterBar:IsShown() and modal.filterFs:GetText():find("Craft Goal 7", 1, true) ~= nil,
	"Active destination filter bar shown above Buying List")
local visFiltered = cb.GetVisibleItems()
check(#visFiltered == 2 and visFiltered[1].item.itemID == 50007 and visFiltered[2].item.itemID == 50009,
	"Buying List filtered strictly to Craft Goal 7's 2 reagents")
check(modal.rows[1]:IsShown() and modal.rows[2]:IsShown() and not modal.rows[3]:IsShown(),
	"Only 2 filtered rows rendered in Buying List")

-- Click Clear button to restore all items
modal.filterClearBtn:Click("LeftButton")
check(cb.GetDestinationFilter() == nil, "Clear button removes destination filter")
check(not modal.filterBar:IsShown(), "Filter bar hides after clearing filter")
check(#cb.GetVisibleItems() == 10, "All 10 items restored after clearing destination filter")

-- Clicking same destination twice toggles filter ON then OFF
modal.SetDestScrollOffset(0)
modal.treeDestRows[2]:Click("LeftButton")
check(cb.GetDestinationFilter() == "Craft Goal 2", "Click 1 selects Craft Goal 2 filter")
modal.treeDestRows[2]:Click("LeftButton")
check(cb.GetDestinationFilter() == nil, "Click 2 on active destination toggles filter back to All")

-- 9. Compact Proposal B: Buy-Cap Thermometer Price Gauge + OVER! row badge
check(modal.capGauge and not modal.capGauge:IsShown(), "Non-cap cart hides thermometer capGauge")
check(modal.spotlightCard:GetHeight() == 156, "Non-cap cart keeps 156px Spotlight height, got " .. tostring(modal.spotlightCard:GetHeight()))

app.exitAHBuyingMode(false)

local capRows = {
	{
		name = "Heavy Blasting Powder",
		qty = 20,
		itemID = 50101,
		ahUnitPrice = 310,
		maxBuyUnit = 395,
		breakEvenUnit = 436,
		categoryName = "Heavy Dynamite",
		targetName = "Heavy Dynamite",
		targetItemID = 4378,
		sourceKind = "craft_order",
		sourceLabel = "Crafting Order",
	},
	{
		name = "Solid Stone",
		qty = 40,
		itemID = 50102,
		ahUnitPrice = 350,
		maxBuyUnit = 395,
		breakEvenUnit = 436,
		categoryName = "Solid Dynamite",
		targetName = "Solid Dynamite",
		targetItemID = 10507,
		sourceKind = "craft_order",
		sourceLabel = "Crafting Order",
	},
}
mockLiveCommodity[50101] = { { unitPrice = 310, quantity = 40 } } -- safe (85c under 395c cap)
mockLiveCommodity[50102] = { { unitPrice = 420, quantity = 40 } } -- over cap (+25c over 395c cap)

local capOk = app.sendShoppingRowsToBuyer(capRows, "Vendor Crafter Plan")
check(capOk == true, "Capped cart loaded into AH Trade Strip")
check(modal.capGauge and modal.capGauge:IsShown(), "Capped cart reveals thermometer capGauge when AH open")
check(modal.spotlightCard:GetHeight() == 182, "Capped cart expands Spotlight height to 182px, got " .. tostring(modal.spotlightCard:GetHeight()))
check(not modal.capLivePin:IsShown(), "Live AH needle hidden before commodity scan returns")
check(stripColors(modal.capLeftFs:GetText()):find("MAX BUY", 1, true) ~= nil,
	"Cap gauge left label shows MAX BUY threshold, got: " .. stripColors(modal.capLeftFs:GetText()))

-- Item 1 live scan below cap: safe green margin + needle < 80%
ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 50101)
check(modal.capLivePin:IsShown(), "Safe item reveals live AH needle on thermometer")
check(type(modal.capGauge._liveFrac) == "number" and modal.capGauge._liveFrac < 0.80,
	"Safe item positions live AH needle left of 80% cap tick, got " .. tostring(modal.capGauge._liveFrac))
local capSafeRight = stripColors(modal.capRightFs:GetText())
check(capSafeRight:find("85c", 1, true) ~= nil and capSafeRight:find("left", 1, true) ~= nil,
	"Safe item right label shows 85c left headroom, got: " .. capSafeRight)

-- Item 2 live scan above cap: STOP warning + needle > 80% + OVER! row pill
cb.SelectItem(2)
ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 50102)
check(modal.capLivePin:IsShown(), "Over-cap item reveals live AH needle on thermometer")
check(type(modal.capGauge._liveFrac) == "number" and modal.capGauge._liveFrac > 0.80,
	"Over-cap item positions live AH needle right of 80% cap tick, got " .. tostring(modal.capGauge._liveFrac))
local capOverRight = stripColors(modal.capRightFs:GetText())
check(capOverRight:find("STOP", 1, true) ~= nil and capOverRight:find("25c", 1, true) ~= nil,
	"Over-cap item right label shows STOP +25c over, got: " .. capOverRight)
check(stripColors(modal.rows[2].statusPill.fs:GetText()) == "OVER!",
	"Over-cap Buying List row pill shows OVER!, got: " .. stripColors(modal.rows[2].statusPill.fs:GetText()))

-- Repaint across Goblin skin, Standard Dark, and Standard Light without errors
if ns.Theme and ns.Theme.SetSkin and ns.Theme.SetMode then
	ns.Theme.SetSkin("goblin")
	modal.Render()
	check(modal.capGauge:IsShown() and stripColors(modal.rows[2].statusPill.fs:GetText()) == "OVER!",
		"Goblin skin repaints thermometer gauge and OVER! badge cleanly")
	ns.Theme.SetSkin("standard")
	ns.Theme.SetMode("dark")
	modal.Render()
	check(modal.capGauge:IsShown(), "Standard Dark repaints thermometer gauge cleanly")
	ns.Theme.SetMode("light")
	modal.Render()
	check(modal.capGauge:IsShown() and stripColors(modal.rows[2].statusPill.fs:GetText()) == "OVER!",
		"Standard Light repaints thermometer gauge and OVER! badge cleanly")
	ns.Theme.SetMode("dark")
	modal.Render()
end

app.exitAHBuyingMode(false)

-- Restore mocks from V1-V3 AH Buyer suite
app.searchAH = origSearchAH
if _G.C_Timer and origAfter then _G.C_Timer.After = origAfter end

---------------------------------------------------------------------------------------------------
-- 10. 4-Stage OrderFlow Engine Suite (AH -> Vendor -> Collect Owned -> Crafting Task List)
---------------------------------------------------------------------------------------------------
local of = app.orderFlow
check(of ~= nil and of == ns.MarketScan.OrderFlow, "app.orderFlow / ns.MarketScan.OrderFlow exposed")

-- Track CastSpellByName to guarantee zero-taint compliance (must NEVER be invoked)
local origCastSpellByName = _G.CastSpellByName
local castSpellCalled = false
_G.CastSpellByName = function() castSpellCalled = true end

-- Save globals we mock for Stages 2-4
local origCContainer = _G.C_Container
local origGetMerchantNumItems = _G.GetMerchantNumItems
local origGetMerchantItemID = _G.GetMerchantItemID
local origGetMerchantItemInfo = _G.GetMerchantItemInfo
local origGetMerchantItemMaxStack = _G.GetMerchantItemMaxStack
local origBuyMerchantItem = _G.BuyMerchantItem
local origGetMoney = _G.GetMoney
local origMerchantFrame = _G.MerchantFrame
local origBankFrame = _G.BankFrame
local origMailFrame = _G.MailFrame
local origTradeSkillFrame = _G.TradeSkillFrame
local origCraftFrame = _G.CraftFrame
local origProfessionsFrame = _G.ProfessionsFrame
local origCTradeSkillUI = _G.C_TradeSkillUI
local origGetInboxNumItems = _G.GetInboxNumItems
local origGetInboxHeaderInfo = _G.GetInboxHeaderInfo
local origGetInboxItem = _G.GetInboxItem
local origGetInboxItemLink = _G.GetInboxItemLink
local origTakeInboxItem = _G.TakeInboxItem
local origClearCursor = _G.ClearCursor
local origGetTradeSkillLine = _G.GetTradeSkillLine
local origGetNumTradeSkills = _G.GetNumTradeSkills
local origGetTradeSkillInfo = _G.GetTradeSkillInfo
local origGetTradeSkillRecipeLink = _G.GetTradeSkillRecipeLink
local origSelectTradeSkill = _G.SelectTradeSkill
local origTradeSkillFrameSetSel = _G.TradeSkillFrame_SetSelection
local origDoTradeSkill = _G.DoTradeSkill
local origGetCraftDisplaySkillLine = _G.GetCraftDisplaySkillLine
local origGetNumCrafts = _G.GetNumCrafts
local origGetCraftInfo = _G.GetCraftInfo
local origGetCraftRecipeLink = _G.GetCraftRecipeLink
local origSelectCraft = _G.SelectCraft
local origCraftFrameSetSel = _G.CraftFrame_SetSelection
local origDoCraft = _G.DoCraft
local origIsForeignTS = ns.IsForeignTradeSkill
local origGetBagCountByID = app.getBagCountByID

-- Reusable live bag + bank + container mock
local mockBags = { [0] = {}, [1] = {} }
local mockBank = { [-1] = {}, [5] = {} }
local mockBagMaxSlots = { [0] = 4, [1] = 4 }
local mockBankMaxSlots = { [-1] = 6, [5] = 4 }
local bankUseCalls, bankSplitCalls, bankPickupCalls, cursorClears = {}, {}, {}, 0

local function setBagItem(bag, slot, itemID, qty)
	if itemID and qty and qty > 0 then
		mockBags[bag][slot] = { itemID = itemID, stackCount = qty, isLocked = false }
	else
		mockBags[bag][slot] = nil
	end
end

local function setBankItem(bag, slot, itemID, qty, locked)
	if itemID and qty and qty > 0 then
		mockBank[bag][slot] = { itemID = itemID, stackCount = qty, isLocked = locked == true }
	else
		mockBank[bag][slot] = nil
	end
end

local function getMockBagQty(itemID)
	local sum = 0
	for b = 0, 1 do
		for s = 1, mockBagMaxSlots[b] do
			local it = mockBags[b][s]
			if it and it.itemID == itemID then sum = sum + it.stackCount end
		end
	end
	return sum
end

local function addMockBagQty(itemID, delta)
	if delta <= 0 then return end
	for b = 0, 1 do
		for s = 1, mockBagMaxSlots[b] do
			local it = mockBags[b][s]
			if it and it.itemID == itemID then
				it.stackCount = it.stackCount + delta
				return
			end
		end
	end
	for b = 0, 1 do
		for s = 1, mockBagMaxSlots[b] do
			if not mockBags[b][s] then
				mockBags[b][s] = { itemID = itemID, stackCount = delta, isLocked = false }
				return
			end
		end
	end
end

app.getBagCountByID = nil -- exercise live C_Container bag scanner directly
_G.C_Container = {
	GetContainerNumSlots = function(b)
		if mockBags[b] then return mockBagMaxSlots[b] or 0 end
		if mockBank[b] then return mockBankMaxSlots[b] or 0 end
		return 0
	end,
	GetContainerItemInfo = function(b, s)
		if mockBags[b] then return mockBags[b][s] end
		if mockBank[b] then return mockBank[b][s] end
		return nil
	end,
	GetContainerNumFreeSlots = function(b)
		if not mockBags[b] then return 0, 0 end
		local free = 0
		for s = 1, mockBagMaxSlots[b] do
			if not mockBags[b][s] then free = free + 1 end
		end
		return free, 0
	end,
	UseContainerItem = function(b, s)
		bankUseCalls[#bankUseCalls + 1] = { bag = b, slot = s }
		local entry = mockBank[b] and mockBank[b][s]
		if entry then
			addMockBagQty(entry.itemID, entry.stackCount)
			mockBank[b][s] = nil
		end
	end,
	SplitContainerItem = function(b, s, qty)
		bankSplitCalls[#bankSplitCalls + 1] = { bag = b, slot = s, qty = qty }
		local entry = mockBank[b] and mockBank[b][s]
		if entry and entry.stackCount >= qty then
			entry.stackCount = entry.stackCount - qty
			if entry.stackCount <= 0 then mockBank[b][s] = nil end
			_G._mmSplitPayload = { itemID = entry.itemID, stackCount = qty }
		end
	end,
	PickupContainerItem = function(b, s)
		bankPickupCalls[#bankPickupCalls + 1] = { bag = b, slot = s }
		if _G._mmSplitPayload and mockBags[b] and not mockBags[b][s] then
			mockBags[b][s] = { itemID = _G._mmSplitPayload.itemID, stackCount = _G._mmSplitPayload.stackCount, isLocked = false }
			_G._mmSplitPayload = nil
		end
	end,
}
_G.ClearCursor = function() cursorClears = cursorClears + 1 end

-- Mock frames for Vendor / Bank / Mail / TradeSkill / Craft / Professions
local function makeSimpleFrame(name)
	local f = { _name = name, _shown = false }
	function f:Show() self._shown = true end
	function f:Hide() self._shown = false end
	function f:IsShown() return self._shown end
	return f
end
_G.MerchantFrame = makeSimpleFrame("MerchantFrame")
_G.BankFrame = makeSimpleFrame("BankFrame")
_G.MailFrame = makeSimpleFrame("MailFrame")
_G.TradeSkillFrame = makeSimpleFrame("TradeSkillFrame")
_G.CraftFrame = makeSimpleFrame("CraftFrame")
_G.ProfessionsFrame = makeSimpleFrame("ProfessionsFrame")
_G.AuctionHouseFrame:Hide()

-- 9a. Unified 4-stage extraction from mixed hierarchical shopping rows
--     Includes: 2-level nested Sub-Craft (Depth 2 -> Depth 1 -> Main Order),
--               split row (ownedUsed > 0 AND qty > 0), vendor items, AH items,
--               and a second Main Order for cross-stage destination filtering.
setBagItem(0, 1, 70001, 4) -- 4x Owned Herb already in bags
local mixedRows = {
	-- Main Order 1: Greater Fire Elixir (Alchemy, spell 90010, Depth 0)
	{
		isMainRow = true, indent = 0, mainGroupKey = "grp:fire",
		name = "Greater Fire Elixir", itemID = 70100, spellID = 90010, prof = "alchemy",
		qty = 2, sourceKind = "craft_order", sourceLabel = "Craft Order",
		reagents = { { itemID = 70090, qty = 1 }, { itemID = 70010, qty = 5 } },
	},
	-- Depth 1 Sub-Craft: Refined Fire Oil (Alchemy, spell 90005)
	{
		isMainRow = false, indent = 1, mainGroupKey = "grp:fire", isSubBranchRoot = true, subGroupKey = "grp:fire:sub:1",
		name = "Refined Fire Oil", itemID = 70090, spellID = 90005, craftProf = "alchemy",
		qty = 2, makeMyself = true, categoryName = "Greater Fire Elixir",
		sourceKind = "craft_order", sourceLabel = "Craft Order",
		reagents = { { itemID = 70080, qty = 2 }, { itemID = 70001, qty = 5 } },
	},
	-- Depth 2 Sub-Craft: Smelted Ember Core (Mining, spell 90001, deepest!)
	{
		isMainRow = false, indent = 2, mainGroupKey = "grp:fire", isSubRow = true, parentSubName = "Refined Fire Oil",
		name = "Smelted Ember Core", itemID = 70080, spellID = 90001, craftProf = "mining",
		qty = 4, makeMyself = true, categoryName = "Greater Fire Elixir",
		sourceKind = "craft_order", sourceLabel = "Craft Order",
		reagents = { { itemID = 70002, qty = 1 } },
	},
	-- AH Leaf under Depth 2 Sub-Craft: Raw Ember Ore (item 70002)
	{
		isMainRow = false, indent = 3, mainGroupKey = "grp:fire", isSubRow = true, parentSubName = "Smelted Ember Core",
		name = "Raw Ember Ore", itemID = 70002, qty = 4, ahUnitPrice = 250,
		categoryName = "Greater Fire Elixir", sourceKind = "craft_order", sourceLabel = "Craft Order",
	},
	-- Split Row: Owned Herb (item 70001) -> 10 ownedUsed (4 bags + 3 bank + 2 mail + 1 alt) AND 6 AH qty!
	{
		isMainRow = false, indent = 2, mainGroupKey = "grp:fire", isSubRow = true, parentSubName = "Refined Fire Oil",
		name = "Sunfire Herb", itemID = 70001, qty = 6, ownedUsed = 10, ahUnitPrice = 500,
		categoryName = "Greater Fire Elixir", sourceKind = "craft_order", sourceLabel = "Craft Order",
	},
	-- Vendor Leaf 1: Crystal Vial (item 70010, qty 45 -> tests maxStack=20 chunking!)
	{
		isMainRow = false, indent = 1, mainGroupKey = "grp:fire",
		name = "Crystal Vial", itemID = 70010, qty = 45, isVendor = true, vendorUnitPrice = 50,
		categoryName = "Greater Fire Elixir", sourceKind = "craft_order", sourceLabel = "Craft Order",
	},
	-- Main Order 2: Enchant Bracer - Firepower (Enchanting, spell 90020, CraftFrame!)
	{
		isMainRow = true, indent = 0, mainGroupKey = "grp:ench",
		name = "Enchant Bracer - Firepower", itemID = nil, spellID = 90020, prof = "enchanting",
		qty = 1, sourceKind = "craft_order", sourceLabel = "Craft Order",
		reagents = { { itemID = 70011, qty = 7 }, { itemID = 70003, qty = 2 } },
	},
	-- Vendor Leaf 2: Pack Vial (item 70011, qty 7, vendor sells stackCount=5)
	{
		isMainRow = false, indent = 1, mainGroupKey = "grp:ench",
		name = "Enchanting Flux", itemID = 70011, qty = 7, isVendor = true, vendorUnitPrice = 100,
		categoryName = "Enchant Bracer - Firepower", sourceKind = "craft_order", sourceLabel = "Craft Order",
	},
	-- Vendor Leaf 3: Token Item (extended cost - skipped by BuyAll)
	{
		isMainRow = false, indent = 1, mainGroupKey = "grp:ench",
		name = "Token Reagent", itemID = 70012, qty = 2, isVendor = true, vendorUnitPrice = 100,
		categoryName = "Enchant Bracer - Firepower", sourceKind = "craft_order", sourceLabel = "Craft Order",
	},
	-- Vendor Leaf 4: Sold-Out Limited Item (numAvailable=0 - skipped by BuyAll)
	{
		isMainRow = false, indent = 1, mainGroupKey = "grp:ench",
		name = "Limited Pattern", itemID = 70013, qty = 1, isVendor = true, vendorUnitPrice = 500,
		categoryName = "Enchant Bracer - Firepower", sourceKind = "craft_order", sourceLabel = "Craft Order",
	},
	-- AH Leaf under Main Order 2: Arcane Dust (item 70003)
	{
		isMainRow = false, indent = 1, mainGroupKey = "grp:ench",
		name = "Arcane Dust", itemID = 70003, qty = 2, ahUnitPrice = 300,
		categoryName = "Enchant Bracer - Firepower", sourceKind = "craft_order", sourceLabel = "Craft Order",
	},
}

local counts = of.LoadFromShoppingRows(mixedRows, {
	title = "4-Stage Test Cart",
	ownershipProvider = function(itemID)
		if itemID == 70001 then
			return {
				bags = 4,
				bank = 3,
				mail = 2,
				alts = { { name = "Bankalt", location = "Bank", qty = 5 } },
			}
		end
		return { bags = getMockBagQty(itemID), bank = 0, mail = 0, alts = {} }
	end,
})

check(counts.ah == 3, "Stage 1 extracted 3 AH items (including split row qty=6), got " .. tostring(counts.ah))
check(counts.vendor == 4, "Stage 2 extracted 4 Vendor items, got " .. tostring(counts.vendor))
check(counts.collect == 4, "Stage 3 split 10x Sunfire Herb across 4 buckets (bags/bank/mail/alt), got " .. tostring(counts.collect))
check(counts.craft == 4, "Stage 4 extracted 4 Craft tasks (2 sub-crafts + 2 main orders), got " .. tostring(counts.craft))

local ofState = of.GetState()
check(of.GetActiveStage() == "ah", "Initial activeStage is ah when AH items present")
local pipe = of.GetPipelineSummary()
check(#pipe == 4 and pipe[1].key == "ah" and pipe[2].key == "collect" and pipe[3].key == "vendor" and pipe[4].key == "craft",
	"GetPipelineSummary returns all 4 Task Strip stages in canonical order (1. AH -> 2. Collect -> 3. Vendor -> 4. Craft)")
check(pipe[1].total == 3 and pipe[2].total == 4 and pipe[3].total == 4 and pipe[4].total == 4 and of.HasSellItems(),
	"Pipeline summary stage totals match extracted counts (and main output queued in MM Sell)")

-- 9b. Stage 3 Vendor Flow: NPC_PINS hint, merchant scan, maxStack chunking, BuyAll guards, BAG_UPDATE_DELAYED
check(of.GetNextIncompleteStage("ah") == "collect" and of.GetNextIncompleteStage("collect") == "vendor"
	and of.GetNextIncompleteStage("vendor") == "craft",
	"Canonical pipeline order is 1. AH -> 2. Collect -> 3. Vendor -> 4. Craft")
local pinHint, pinNpcID = of.LookupVendorHint(6270, "Alliance")
check(pinHint == "Trade Goods Vendor" and pinNpcID == nil,
	"LookupVendorHint falls back cleanly to Trade Goods Vendor when NPC_PINS is absent, got " .. tostring(pinHint))
local fallbackHint = of.LookupVendorHint(70010, "Horde")
check(fallbackHint == "Trade Goods Vendor", "LookupVendorHint falls back to Trade Goods Vendor")

of.SetActiveStage("vendor")
check(of.GetActiveStage() == "vendor", "SetActiveStage switches to vendor")
check(of.GetWaitingMessage("vendor") == "Please open a Vendor to start.", "Closed vendor waiting message exact")
local okClosedBuy, errClosedBuy = of.BuyVendorItem(1)
check(okClosedBuy == false and errClosedBuy == "vendor_closed", "BuyVendorItem refuses when vendor is closed")

local merchantBuyCalls = {}
local mockMerchantStock = {
	{ itemID = 70010, name = "Crystal Vial",    price = 50,  stackCount = 1, numAvailable = -1, maxStack = 20, hasExtendedCost = false },
	{ itemID = 70011, name = "Enchanting Flux", price = 500, stackCount = 5, numAvailable = -1, maxStack = 20, hasExtendedCost = false },
	{ itemID = 70012, name = "Token Reagent",   price = 0,   stackCount = 1, numAvailable = -1, maxStack = 20, hasExtendedCost = true  },
	{ itemID = 70013, name = "Limited Pattern", price = 500, stackCount = 1, numAvailable = 0,  maxStack = 1,  hasExtendedCost = false },
}
_G.GetMerchantNumItems = function() return #mockMerchantStock end
_G.GetMerchantItemID = function(slot) return mockMerchantStock[slot] and mockMerchantStock[slot].itemID end
_G.GetMerchantItemInfo = function(slot)
	local s = mockMerchantStock[slot]
	if not s then return nil end
	return s.name, 134400, s.price, s.stackCount, s.numAvailable, true, true, s.hasExtendedCost
end
_G.GetMerchantItemMaxStack = function(slot) return mockMerchantStock[slot] and mockMerchantStock[slot].maxStack or 20 end
_G.GetMoney = function() return 500000 end
_G.BuyMerchantItem = function(slot, qty)
	merchantBuyCalls[#merchantBuyCalls + 1] = { slot = slot, qty = qty }
	local s = mockMerchantStock[slot]
	if s then
		addMockBagQty(s.itemID, qty)
	end
end

_G.MerchantFrame:Show()
of.OnMerchantShow()
check(of.GetWaitingMessage("vendor") == nil, "Open vendor clears waiting message")
local vItems = ofState.stages.vendor.items
check(vItems[1].inStockHere == true and vItems[1].merchantSlot == 1 and vItems[1].maxStack == 20 and vItems[1].status == "in_stock",
	"MERCHANT_SHOW matches Crystal Vial slot 1 in stock")
check(vItems[2].inStockHere == true and vItems[2].stackCount == 5 and vItems[2].liveUnit == 100,
	"MERCHANT_SHOW computes liveUnit = price/stackCount (500/5 = 100c)")
check(vItems[3].hasExtendedCost == true and vItems[4].numAvailable == 0,
	"MERCHANT_SHOW captures hasExtendedCost and numAvailable=0 flags")

-- Single click BuyVendorItem on Crystal Vial (needed=45, maxStack=20) -> buys first 20-stack chunk
local okBuy1 = of.BuyVendorItem(1)
check(okBuy1 == true and #merchantBuyCalls == 1 and merchantBuyCalls[1].slot == 1 and merchantBuyCalls[1].qty == 20,
	"BuyVendorItem chunks 45 needed by maxStack=20 -> BuyMerchantItem(1, 20)")
of.OnBagUpdateDelayed()
check(vItems[1].bought == 20 and vItems[1].remaining == 25 and ofState.stages.vendor.spentCopper == 1000,
	"BAG_UPDATE_DELAYED reconciles first 20 Crystal Vials (bought=20, remaining=25, spent=1000c)")

-- BuyAllAtCurrentVendor finishes remaining 25 Crystal Vials (20 + 5) AND 7 Enchanting Flux (2 packs of 5),
-- while skipping Token Reagent (hasExtendedCost) and Limited Pattern (numAvailable == 0)!
merchantBuyCalls = {}
local bulkCount = of.BuyAllAtCurrentVendor()
check(bulkCount == 2, "BuyAllAtCurrentVendor bought 2 valid items and skipped extended-cost + sold-out, got " .. tostring(bulkCount))
check(#merchantBuyCalls == 3
	and merchantBuyCalls[1].slot == 1 and merchantBuyCalls[1].qty == 20
	and merchantBuyCalls[2].slot == 1 and merchantBuyCalls[2].qty == 5
	and merchantBuyCalls[3].slot == 2 and merchantBuyCalls[3].qty == 10,
	"BuyAllAtCurrentVendor chunked 25 -> (20, 5) and 7-pack5 -> (10 units)")
of.OnBagUpdateDelayed()
check(vItems[1].status == "done" and vItems[1].remaining == 0, "Crystal Vial completed via BAG_UPDATE_DELAYED")
check(vItems[2].status == "done" and vItems[2].remaining == 0, "Enchanting Flux completed via BAG_UPDATE_DELAYED")
check(vItems[3].remaining == 2 and vItems[4].remaining == 1, "Skipped extended-cost and sold-out items untouched")

-- Refusing direct BuyVendorItem on extended cost & sold out, then skipping them to finish Stage 2
local okExt, errExt = of.BuyVendorItem(3)
check(okExt == false and errExt == "extended_cost", "BuyVendorItem blocks hasExtendedCost item")
local okSold, errSold = of.BuyVendorItem(4)
check(okSold == false and errSold == "sold_out", "BuyVendorItem blocks numAvailable==0 sold-out item")
of.SkipVendorItem(3)
of.SkipVendorItem(4)
local vStatsDone = of.GetStageStats("vendor")
check(vStatsDone.complete == true and vStatsDone.remaining == 0, "Stage 3 Vendor complete after buying/skipping")
check(ofState.stageCompletePrompt and ofState.stageCompletePrompt.nextStage == "craft"
	and ofState.stageCompletePrompt.label == "Next: 4. Craft ->",
	"Vendor completion surfaces 'Next: 4. Craft ->' prompt while Craft pending")

_G.MerchantFrame:Hide()
of.OnMerchantClosed()
check(ofState.env.atVendor == false and vItems[3].inStockHere == false, "MERCHANT_CLOSED clears atVendor and liveVendorSlots")

-- 9c. Stage 2 Collect Owned Flow: Bags -> Mail -> Bank -> Alt, dynamic waiting plaques, Bank full+partial split, Mail + COD guard, Alt non-blocking
of.SetActiveStage("collect")
check(of.GetActiveStage() == "collect", "SetActiveStage moves to Stage 2 Collect")

local cItems = ofState.stages.collect.items
local bySrc = {}
for idx, it in ipairs(cItems) do bySrc[it.source] = { idx = idx, item = it } end
check(bySrc.bags and bySrc.bags.item.status == "done" and bySrc.bags.item.needed == 4 and bySrc.bags.item.remaining == 0,
	"In Bags bucket auto-marked done (4/4)")
check(bySrc.mail and bySrc.mail.item.needed == 2 and bySrc.mail.item.remaining == 2 and bySrc.mail.item.status == "pending",
	"In Mail bucket pending (2) before Bank")
check(bySrc.bank and bySrc.bank.item.needed == 3 and bySrc.bank.item.remaining == 3 and bySrc.bank.item.status == "pending",
	"In Bank bucket pending (3)")
check(bySrc.mail.item._order < bySrc.bank.item._order and bySrc.mail.idx < bySrc.bank.idx,
	"Mail bucket allocated and ordered strictly before Bank bucket (Inventory > Mail > Bank)")
check(bySrc.alt and bySrc.alt.item.status == "alt_info" and bySrc.alt.item.altLabel == "On Alt: Bankalt (Bank 5x)",
	"On Alt bucket passive alt_info with exact label including alt count, got: " .. tostring(bySrc.alt and bySrc.alt.item.altLabel))
check(of.GetCollectWaitingMessage() == "Please open Mailbox or Bank to start.",
	"Both Mail and Bank pending -> 'Please open Mailbox or Bank to start.'")

-- Open Bank with a stack of 10 Sunfire Herb in BANK_CONTAINER (-1) slot 1 (needs 3 -> partial SplitContainerItem!)
setBankItem(-1, 1, 70001, 10, false)
_G.BankFrame:Show()
of.OnBankShow()
check(of.GetCollectWaitingMessage() == nil, "Opening Bank clears Collect waiting message")
-- Re-index after sort
bySrc = {}
for idx, it in ipairs(ofState.stages.collect.items) do bySrc[it.source] = { idx = idx, item = it } end
check(bySrc.bank.item.availableHere == 10 and bySrc.bank.item.status == "ready",
	"BANKFRAME_OPENED scans BANK_CONTAINER(-1) and marks bank item ready (10 available)")

-- Test bags-full guard on partial split
for b = 0, 1 do
	for s = 1, mockBagMaxSlots[b] do
		if not mockBags[b][s] then setBagItem(b, s, 99999, 1) end
	end
end
local okFull, errFull = of.WithdrawFromBank(bySrc.bank.idx)
check(okFull == false and errFull == "bags_full" and ofState.notice == "Bags full - free 1 slot to split stack.",
	"Partial bank split guards against full bags cleanly")

-- Free 1 bag slot -> partial stack split uses ClearCursor + SplitContainerItem + PickupContainerItem!
setBagItem(1, 4, nil, nil)
bankSplitCalls, bankPickupCalls, cursorClears = {}, {}, 0
local okSplit = of.WithdrawFromBank(bySrc.bank.idx)
check(okSplit == true and cursorClears == 1 and #bankSplitCalls == 1 and bankSplitCalls[1].qty == 3 and #bankPickupCalls == 1,
	"Partial bank withdrawal calls ClearCursor + SplitContainerItem(3) + PickupContainerItem")
of.OnBagUpdateDelayed()
check(bySrc.bank.item.collected == 3 and bySrc.bank.item.remaining == 0 and bySrc.bank.item.status == "done",
	"BAG_UPDATE_DELAYED completes bank withdrawal (3/3)")
for b = 0, 1 do
	for s = 1, mockBagMaxSlots[b] do
		if mockBags[b][s] and mockBags[b][s].itemID == 99999 then setBagItem(b, s, nil, nil) end
	end
end

-- Test full-stack UseContainerItem path on a dedicated bank item
of.OnBankClosed()
_G.BankFrame:Hide()
check(of.GetCollectWaitingMessage() == "Please open Mailbox to start.",
	"After Bank done with Mail pending -> 'Please open Mailbox to start.'")

-- Open Mailbox: mail #1 is COD (codAmount = 5000 -> MUST BE SKIPPED!), mail #2 is safe (2x item 70001)
local mailTakeCalls = {}
local mockInbox = {
	{ sender = "Scammer", subject = "COD Trap", cod = 5000, hasItem = 1, attach = { [1] = { name = "Sunfire Herb", itemID = 70001, count = 2 } } },
	{ sender = "Auction", subject = "Won",      cod = 0,    hasItem = 1, attach = { [1] = { name = "Sunfire Herb", itemID = 70001, count = 2 } } },
}
_G.GetInboxNumItems = function() return #mockInbox end
_G.GetInboxHeaderInfo = function(idx)
	local m = mockInbox[idx]
	if not m then return nil end
	return nil, nil, m.sender, m.subject, 0, m.cod, 30, m.hasItem
end
_G.GetInboxItem = function(mailIdx, attachIdx)
	local m = mockInbox[mailIdx]
	local a = m and m.attach and m.attach[attachIdx]
	if not a then return nil end
	return a.name, a.itemID, 134400, a.count, 1, true
end
_G.GetInboxItemLink = function(mailIdx, attachIdx)
	local m = mockInbox[mailIdx]
	local a = m and m.attach and m.attach[attachIdx]
	if not a then return nil end
	return "|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. a.name .. "]|h|r"
end
_G.TakeInboxItem = function(mailIdx, attachIdx)
	mailTakeCalls[#mailTakeCalls + 1] = { mailIdx = mailIdx, attachIdx = attachIdx }
	local m = mockInbox[mailIdx]
	local a = m and m.attach and m.attach[attachIdx]
	if a then
		addMockBagQty(a.itemID, a.count)
		m.attach[attachIdx] = nil
	end
end

_G.MailFrame:Show()
of.OnMailShow()
bySrc = {}
for idx, it in ipairs(ofState.stages.collect.items) do bySrc[it.source] = { idx = idx, item = it } end
check(bySrc.mail.item.availableHere == 2 and bySrc.mail.item.status == "ready",
	"MAIL_SHOW ignores COD mail #1 and finds 2x Sunfire Herb in safe mail #2")
local okMail = of.CollectFromMail(bySrc.mail.idx)
check(okMail == true and #mailTakeCalls == 1 and mailTakeCalls[1].mailIdx == 2 and mailTakeCalls[1].attachIdx == 1,
	"CollectFromMail invokes TakeInboxItem strictly on non-COD mail #2 (never COD mail #1)")
of.OnBagUpdateDelayed()
check(bySrc.mail.item.collected == 2 and bySrc.mail.item.remaining == 0 and bySrc.mail.item.status == "done",
	"BAG_UPDATE_DELAYED completes mail collection (2/2)")

-- Verify On Alt item keeps Stage 2 complete=false until resolved, while actionableRemaining == 0
local cStatsDone = of.GetStageStats("collect")
check(cStatsDone.actionableRemaining == 0 and cStatsDone.complete == false and cStatsDone.altCount == 1,
	"Stage 2 Collect keeps complete=false while On Alt items remain (altCount=1, actionableRemaining=0)")
check(ofState.stageCompletePrompt == nil,
	"Stage 2 does not prematurely prompt completion while On Alt items are still outstanding")

_G.MailFrame:Hide()
of.OnMailClosed()

-- 9d. Stage 4 Crafting Task List: Bottom-up topo sort, TradeSkillFrame + CraftFrame + C_TradeSkillUI,
--     foreign-skill guard, bag readiness, UNIT_SPELLCAST_SUCCEEDED auto-progress & auto-advance
local advCraft = of.AdvanceToNextStage()
check(advCraft == "craft" and of.GetActiveStage() == "craft", "AdvanceToNextStage moves collect -> craft")

local tasks = ofState.stages.craft.tasks
check(#tasks == 4, "Stage 4 has 4 sorted craft tasks")
-- Strict bottom-up topological order:
-- 1) Depth 2 SUB-CRAFT: Smelted Ember Core (mining, spell 90001)
-- 2) Depth 1 SUB-CRAFT: Refined Fire Oil (alchemy, spell 90005)
-- 3) Depth 0 MAIN ORDER: Greater Fire Elixir (alchemy, spell 90010) OR Enchant Bracer (enchanting, spell 90020)
check(tasks[1].spellID == 90001 and tasks[1].isSubCraft == true and tasks[1].depth == 2 and tasks[1].profBadge == "MINE",
	"Task 1 is deepest Depth-2 SUB-CRAFT Smelted Ember Core (MINE)")
check(tasks[2].spellID == 90005 and tasks[2].isSubCraft == true and tasks[2].depth == 1 and tasks[2].profBadge == "ALCH",
	"Task 2 is Depth-1 SUB-CRAFT Refined Fire Oil (ALCH)")
-- Greater Fire Elixir must strictly follow Refined Fire Oil
local fireElixirIdx, enchBracerIdx = nil, nil
for i, t in ipairs(tasks) do
	if t.spellID == 90010 then fireElixirIdx = i end
	if t.spellID == 90020 then enchBracerIdx = i end
end
check(fireElixirIdx and fireElixirIdx > 2 and tasks[fireElixirIdx].tier == "main_order",
	"Main Order Greater Fire Elixir sorted strictly after its sub-crafts")
check(enchBracerIdx and enchBracerIdx > 2 and tasks[enchBracerIdx].profBadge == "ENCH",
	"Main Order Enchant Bracer sorted after sub-crafts with ENCH badge")

-- Closed profession waiting message & zero CastSpellByName calls
check(of.GetWaitingMessage("craft") == "Please open Mining to start.",
	"Closed profession shows 'Please open Mining to start.'")
local okClosedCraft, errClosedCraft = of.CraftActiveTask(1)
check(okClosedCraft == false and errClosedCraft == "wrong_profession" and castSpellCalled == false,
	"CraftActiveTask refuses when profession closed and never calls CastSpellByName")

-- Classic TradeSkillFrame: Smelting -> mining, foreign-skill guard, SelectTradeSkill + DoTradeSkill
local tsSelCalls, tsDoCalls = {}, {}
local mockTSSkillLine = "Smelting"
local mockTSList = {
	{ name = "Smelting", sType = "header" },
	{ name = "Smelted Ember Core", sType = "optimal", spellID = 90001 },
	{ name = "Refined Fire Oil", sType = "optimal", spellID = 90005 },
	{ name = "Greater Fire Elixir", sType = "optimal", spellID = 90010 },
}
_G.C_TradeSkillUI = { GetBaseProfessionInfo = function() return nil end, GetRecipeInfo = function() return nil end }
_G.GetTradeSkillLine = function() return mockTSSkillLine, 300, 300 end
_G.GetNumTradeSkills = function() return #mockTSList end
_G.GetTradeSkillInfo = function(i) local r = mockTSList[i]; return r and r.name, r and r.sType end
_G.GetTradeSkillRecipeLink = function(i)
	local r = mockTSList[i]
	return r and r.spellID and ("|cffffd000|Henchant:" .. tostring(r.spellID) .. "|h[" .. r.name .. "]|h|r") or nil
end
_G.SelectTradeSkill = function(i) tsSelCalls[#tsSelCalls + 1] = i end
_G.TradeSkillFrame_SetSelection = function(i) tsSelCalls[#tsSelCalls + 1] = "set:" .. tostring(i) end
_G.DoTradeSkill = function(i, qty) tsDoCalls[#tsDoCalls + 1] = { index = i, qty = qty } end

-- Foreign TradeSkill rejection
ns.IsForeignTradeSkill = function() return true end
_G.TradeSkillFrame:Show()
check(of.GetOpenProfession() == nil, "GetOpenProfession rejects foreign/linked trade skill window")
ns.IsForeignTradeSkill = function() return false end

of.OnTradeSkillShow()
local openPK, openPF = of.GetOpenProfession()
check(openPK == "mining" and openPF == "TradeSkillFrame", "Smelting maps to mining on TradeSkillFrame")
check(of.GetWaitingMessage("craft") == nil, "Matching profession clears waiting message")

-- Missing reagents check before putting Raw Ember Ore (70002) in bags
local r0 = of.ComputeTaskReadiness(tasks[1])
check(r0.matsReadyCount == 0 and r0.canCraftNow == 0, "Zero Raw Ember Ore in bags -> canCraftNow = 0")
local okNoMats, errNoMats = of.CraftActiveTask(1)
check(okNoMats == false and errNoMats == "missing_reagents", "CraftActiveTask refuses when reagents missing")

-- Put 4x Raw Ember Ore (70002) into bags -> readiness jumps to 4/4!
setBagItem(0, 2, 70002, 4)
of.OnBagUpdateDelayed()
local r1 = of.ComputeTaskReadiness(tasks[1])
check(r1.matsReadyCount == 1 and r1.totalReagents == 1 and r1.canCraftNow == 4,
	"Live bag readiness updates to matsReady=1/1, canCraftNow=4")

tsSelCalls, tsDoCalls = {}, {}
local okTSCraft = of.CraftActiveTask(1)
check(okTSCraft == true and #tsDoCalls == 1 and tsDoCalls[1].index == 2 and tsDoCalls[1].qty == 4,
	"CraftActiveTask executes SelectTradeSkill + DoTradeSkill(2, 4)")
check(tsSelCalls[1] == 2 and tsSelCalls[2] == "set:2", "TradeSkillFrame selection synced before DoTradeSkill")

-- Non-player UNIT_SPELLCAST_SUCCEEDED ignored; 4 player casts complete Task 1 and advance to Task 2
check(of.OnSpellcastSucceeded("party1", 90001) == false, "Non-player UNIT_SPELLCAST_SUCCEEDED ignored")
check(of.OnSpellcastSucceeded("player", 90001) == true and tasks[1].completedCrafts == 1 and tasks[1].remainingCrafts == 3,
	"Player spellcast #1 decrements remainingCrafts to 3")
of.OnSpellcastSucceeded("player", 90001)
of.OnSpellcastSucceeded("player", 90001)
of.OnSpellcastSucceeded("player", 90001)
check(tasks[1].status == "done" and tasks[1].remainingCrafts == 0 and ofState.stages.craft.activeIndex == 2,
	"4th spellcast marks Task 1 done and auto-advances activeIndex to Task 2 (Refined Fire Oil)")

-- Switch to Modern ProfessionsFrame + C_TradeSkillUI for Alchemy (Tasks 2 -> 3)
_G.TradeSkillFrame:Hide()
_G.ProfessionsFrame:Show()
local modernOpenCalls, modernSelectCalls, modernCraftCalls = {}, {}, {}
_G.ProfessionsFrame.CraftingPage = {
	RecipeList = {
		SelectRecipe = function(_, info, skipScroll)
			modernSelectCalls[#modernSelectCalls + 1] = { recipeID = info and info.recipeID, skipScroll = skipScroll }
		end,
	},
}
_G.C_TradeSkillUI = {
	GetBaseProfessionInfo = function() return { professionID = 171, professionName = "Alchemy" } end,
	GetRecipeInfo = function(spID)
		if spID == 90005 or spID == 90010 then return { recipeID = spID, learned = true } end
		return nil
	end,
	OpenRecipe = function(spID) modernOpenCalls[#modernOpenCalls + 1] = spID end,
	CraftRecipe = function(spID, qty) modernCraftCalls[#modernCraftCalls + 1] = { spellID = spID, qty = qty } end,
}
-- Provide 4x Smelted Ember Core (70080) + 10x Sunfire Herb (70001) in bags for 2x Refined Fire Oil
setBagItem(0, 3, 70080, 4)
setBagItem(0, 1, 70001, 10)
of.OnTradeSkillShow()
local modPK, modPF = of.GetOpenProfession()
check(modPK == "alchemy" and modPF == "ProfessionsFrame", "C_TradeSkillUI detects Alchemy on ProfessionsFrame")
check(#modernOpenCalls == 0, "OnTradeSkillShow NEVER calls hardware-protected C_TradeSkillUI.OpenRecipe (zero Forever 16001 taint)")
check(modernSelectCalls[#modernSelectCalls] and modernSelectCalls[#modernSelectCalls].recipeID == 90005,
	"Opening Alchemy auto-selects unblocked task Refined Fire Oil (90005) via unprotected RecipeList:SelectRecipe")

local okModCraft = of.CraftActiveTask(2)
check(okModCraft == true and #modernCraftCalls == 1 and modernCraftCalls[1].spellID == 90005 and modernCraftCalls[1].qty == 2,
	"Modern ProfessionsFrame calls C_TradeSkillUI.CraftRecipe(90005, 2)")

-- Finish Refined Fire Oil (2 casts) -> auto-advances to same-profession Greater Fire Elixir (90010) via unprotected SelectRecipe!
modernOpenCalls, modernSelectCalls = {}, {}
of.OnSpellcastSucceeded("player", 90005)
of.OnSpellcastSucceeded("player", 90005)
check(tasks[2].status == "done" and ofState.stages.craft.activeIndex == fireElixirIdx,
	"Completing Refined Fire Oil auto-advances to same-profession Greater Fire Elixir")
check(#modernOpenCalls == 0, "OnSpellcastSucceeded NEVER calls hardware-protected C_TradeSkillUI.OpenRecipe")
check(modernSelectCalls[1] and modernSelectCalls[1].recipeID == 90010,
	"Auto-advance auto-highlights next same-profession recipe (90010) via unprotected RecipeList:SelectRecipe")

-- Verify hardware-click fallback when CraftingPage.RecipeList.SelectRecipe is unavailable
local savedCP = _G.ProfessionsFrame.CraftingPage
_G.ProfessionsFrame.CraftingPage = nil
modernOpenCalls = {}
of.SelectCraftRecipe(fireElixirIdx, false)
check(#modernOpenCalls == 0, "SelectCraftRecipe(idx, false) refuses to call OpenRecipe even without RecipeList")
of.SelectCraftRecipe(fireElixirIdx, true)
check(modernOpenCalls[1] == 90010, "SelectCraftRecipe(idx, true) falls back to OpenRecipe during hardware clicks")
_G.ProfessionsFrame.CraftingPage = savedCP

of.MarkCraftDone(fireElixirIdx)
check(tasks[fireElixirIdx].status == "done", "MarkCraftDone completes Greater Fire Elixir")

-- Classic CraftFrame for Enchanting (Enchant Bracer - Firepower, spell 90020)
_G.ProfessionsFrame:Hide()
_G.CraftFrame:Show()
local craftSelCalls, craftDoCalls = {}, {}
_G.GetCraftDisplaySkillLine = function() return "Enchanting", 300, 300 end
_G.GetNumCrafts = function() return 1 end
_G.GetCraftInfo = function(i) if i == 1 then return "Enchant Bracer - Firepower", nil, "optimal" end end
_G.GetCraftRecipeLink = function(i)
	if i == 1 then return "|cffffd000|Henchant:90020|h[Enchant Bracer - Firepower]|h|r" end
end
_G.SelectCraft = function(i) craftSelCalls[#craftSelCalls + 1] = i end
_G.CraftFrame_SetSelection = function(i) craftSelCalls[#craftSelCalls + 1] = "set:" .. tostring(i) end
_G.DoCraft = function(i) craftDoCalls[#craftDoCalls + 1] = i end

-- Provide reagents for Enchant Bracer (7x 70011 + 2x 70003)
setBagItem(0, 4, 70011, 7)
setBagItem(1, 1, 70003, 2)
of.OnCraftShow()
local crPK, crPF = of.GetOpenProfession()
check(crPK == "enchanting" and crPF == "CraftFrame", "CraftFrame detects Enchanting")
local okEnchCraft = of.CraftActiveTask(enchBracerIdx)
check(okEnchCraft == true and #craftDoCalls == 1 and craftDoCalls[1] == 1,
	"CraftActiveTask on CraftFrame executes SelectCraft + DoCraft(1)")
of.OnSpellcastSucceeded("player", 90020)
check(tasks[enchBracerIdx].status == "done" and of.GetStageStats("craft").complete == true,
	"Enchanting spellcast completes final Stage 4 task")
check(castSpellCalled == false, "Zero CastSpellByName calls across entire 4-stage crafting workflow")

-- 9e. Cross-Stage Destination Filter & Full-Stack Bank Withdrawal + Auto-Skip Empty Stage Check
local crossDests = of.GetAllDestinations()
check(#crossDests == 2, "GetAllDestinations aggregates 2 goals across all 4 stages, got " .. tostring(#crossDests))
of.SetDestinationFilter("Enchant Bracer - Firepower")
check(#of.GetVisibleStageEntries("ah") == 1 and of.GetVisibleStageEntries("ah")[1].item.itemID == 70003,
	"Destination filter scopes Stage 1 AH strictly to Enchant Bracer reagents")
check(#of.GetVisibleStageEntries("vendor") == 3,
	"Destination filter scopes Stage 2 Vendor strictly to Enchant Bracer vendor items")
check(#of.GetVisibleStageEntries("collect") == 0,
	"Destination filter scopes Stage 3 Collect strictly to Enchant Bracer owned items (0)")
check(#of.GetVisibleStageEntries("craft") == 1 and of.GetVisibleStageEntries("craft")[1].item.spellID == 90020,
	"Destination filter scopes Stage 4 Craft strictly to Enchant Bracer craft task")
of.SetDestinationFilter("Enchant Bracer - Firepower") -- toggle off
check(of.GetDestinationFilter() == nil and #of.GetVisibleStageEntries("craft") == 4,
	"Toggling active destination clears cross-stage filter")

-- Full-stack Bank UseContainerItem + Auto-skip empty Stage 2 (Vendor) check
mockBags = { [0] = {}, [1] = {} }
mockBank = { [-1] = {}, [5] = {} }
setBankItem(5, 2, 70055, 5, false) -- exact 5 needed -> UseContainerItem(5, 2)
local skipCounts = of.LoadFromShoppingRows({
	{ name = "AH Only Mat", itemID = 70050, qty = 2, ahUnitPrice = 100, categoryName = "Goal X" },
	{ name = "Bank Exact Mat", itemID = 70055, qty = 0, ownedUsed = 5, categoryName = "Goal X" },
}, {
	title = "Auto-Skip Test",
	ownershipProvider = function(id)
		if id == 70055 then return { bags = 0, bank = 5, mail = 0, alts = {} } end
		return { bags = 0, bank = 0, mail = 0, alts = {} }
	end,
})
check(skipCounts.ah == 1 and skipCounts.vendor == 0 and skipCounts.collect == 1 and skipCounts.craft == 0,
	"Loaded AH + Collect with empty Vendor & Craft stages")
check(of.GetNextIncompleteStage("ah") == "collect",
	"GetNextIncompleteStage auto-skips empty Stage 2 (vendor) -> Stage 3 (collect)")
cb.MarkBought(1)
check(ofState.stageCompletePrompt and ofState.stageCompletePrompt.nextStage == "collect",
	"Completing Stage 1 auto-prompts Stage 3 Collect when Stage 2 Vendor is empty")
of.AdvanceToNextStage()
bankUseCalls = {}
_G.BankFrame:Show()
of.OnBankShow()
local okFullWithdraw = of.WithdrawFromBank(1)
check(okFullWithdraw == true and #bankUseCalls == 1 and bankUseCalls[1].bag == 5 and bankUseCalls[1].slot == 2,
	"Full-stack bank withdrawal (count <= remaining) invokes UseContainerItem(5, 2)")
of.OnBagUpdateDelayed()
check(ofState.stages.collect.items[1].status == "done" and of.GetNextIncompleteStage("collect") == nil,
	"All non-empty stages complete -> GetNextIncompleteStage returns nil")

-- Restore all mocked globals cleanly
_G.CastSpellByName = origCastSpellByName
_G.C_Container = origCContainer
_G.GetMerchantNumItems = origGetMerchantNumItems
_G.GetMerchantItemID = origGetMerchantItemID
_G.GetMerchantItemInfo = origGetMerchantItemInfo
_G.GetMerchantItemMaxStack = origGetMerchantItemMaxStack
_G.BuyMerchantItem = origBuyMerchantItem
_G.GetMoney = origGetMoney
_G.MerchantFrame = origMerchantFrame
_G.BankFrame = origBankFrame
_G.MailFrame = origMailFrame
_G.TradeSkillFrame = origTradeSkillFrame
_G.CraftFrame = origCraftFrame
_G.ProfessionsFrame = origProfessionsFrame
_G.C_TradeSkillUI = origCTradeSkillUI
_G.GetInboxNumItems = origGetInboxNumItems
_G.GetInboxHeaderInfo = origGetInboxHeaderInfo
_G.GetInboxItem = origGetInboxItem
_G.GetInboxItemLink = origGetInboxItemLink
_G.TakeInboxItem = origTakeInboxItem
_G.ClearCursor = origClearCursor
_G.GetTradeSkillLine = origGetTradeSkillLine
_G.GetNumTradeSkills = origGetNumTradeSkills
_G.GetTradeSkillInfo = origGetTradeSkillInfo
_G.GetTradeSkillRecipeLink = origGetTradeSkillRecipeLink
_G.SelectTradeSkill = origSelectTradeSkill
_G.TradeSkillFrame_SetSelection = origTradeSkillFrameSetSel
_G.DoTradeSkill = origDoTradeSkill
_G.GetCraftDisplaySkillLine = origGetCraftDisplaySkillLine
_G.GetNumCrafts = origGetNumCrafts
_G.GetCraftInfo = origGetCraftInfo
_G.GetCraftRecipeLink = origGetCraftRecipeLink
_G.SelectCraft = origSelectCraft
_G.CraftFrame_SetSelection = origCraftFrameSetSel
_G.DoCraft = origDoCraft
ns.IsForeignTradeSkill = origIsForeignTS
app.getBagCountByID = origGetBagCountByID

---------------------------------------------------------------------------------------------------
-- 11. 4-Stage UI Shell, Stage Switching, Auto-Docking & WoW Event Integration Suite
---------------------------------------------------------------------------------------------------
;(function()
	check(type(app.enterOrderFlowMode) == "function", "app.enterOrderFlowMode exposed")
	check(type(app.getItemOwnershipBreakdown) == "function", "app.getItemOwnershipBreakdown exposed")
	check(modal.stageBar ~= nil, "cartBuyerModal.stageBar exposed")
	check(modal.stageBtns and modal.stageBtns.ah and modal.stageBtns.vendor and modal.stageBtns.collect and modal.stageBtns.craft,
		"cartBuyerModal.stageBtns exposes all 4 stage buttons")
	check(modal.nextStageBtn ~= nil and modal.extraBtn ~= nil, "cartBuyerModal exposes nextStageBtn and extraBtn")
	check(math.floor(modal:GetHeight() + 0.5) == 684, "4-stage Baron Trade Strip height is 684, got " .. tostring(modal:GetHeight()))

	-- Test app.getItemOwnershipBreakdown returns structured bags/bank/mail/alts table
	app.char = app.char or {}
	app.char.bank = app.char.bank or {}
	app.char.mail = app.char.mail or {}
	local origBankVal = app.char.bank["Small Flame Sac"]
	local origMailVal = app.char.mail["Small Flame Sac"]
	app.char.bank["Small Flame Sac"] = 4
	app.char.mail["Small Flame Sac"] = 2
	local ob = app.getItemOwnershipBreakdown(4402, "Small Flame Sac")
	check(type(ob) == "table" and ob.bank == 4 and ob.mail == 2 and type(ob.alts) == "table",
		"getItemOwnershipBreakdown reads bank/mail/alts breakdown")
	app.char.bank["Small Flame Sac"] = origBankVal
	app.char.mail["Small Flame Sac"] = origMailVal

	-- Setup deterministic mock frames & APIs for UI + WoW Event integration tests
	local sMF = _G.MerchantFrame
	local sBF = _G.BankFrame
	local sMLF = _G.MailFrame
	local sTSF = _G.TradeSkillFrame
	local sCF = _G.CraftFrame
	local sPF = _G.ProfessionsFrame
	local sGetMNum, sGetMID, sGetMInfo, sGetMMax, sBuyM = _G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo, _G.GetMerchantItemMaxStack, _G.BuyMerchantItem
	local sCCont, sGetInNum, sGetInHdr, sGetInItem, sGetInLink, sTakeIn = _G.C_Container, _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxItem, _G.GetInboxItemLink, _G.TakeInboxItem
	local sGetTSL, sGetNTS, sGetTSI, sGetTSLink, sSelTS, sDoTS = _G.GetTradeSkillLine, _G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillRecipeLink, _G.SelectTradeSkill, _G.DoTradeSkill
	local sGetBag = app.getBagCountByID
	local sIsForeign = ns.IsForeignTradeSkill
	local sCTrade = _G.C_TradeSkillUI

	local uiMF = CreateFrame("Frame", "UIMockMerchant", UIParent); uiMF:SetSize(400, 480); uiMF:Hide()
	local uiBF = CreateFrame("Frame", "UIMockBank", UIParent); uiBF:SetSize(400, 480); uiBF:Hide()
	local uiMLF = CreateFrame("Frame", "UIMockMail", UIParent); uiMLF:SetSize(400, 480); uiMLF:Hide()
	local uiTSF = CreateFrame("Frame", "UIMockTS", UIParent); uiTSF:SetSize(420, 480); uiTSF:Hide()
	_G.MerchantFrame = uiMF
	_G.BankFrame = uiBF
	_G.MailFrame = uiMLF
	_G.TradeSkillFrame = uiTSF
	_G.CraftFrame = nil
	_G.ProfessionsFrame = nil
	_G.C_TradeSkillUI = nil
	ns.IsForeignTradeSkill = function() return false end

	local uiBags = { [71001] = 6, [71002] = 0, [71003] = 0, [71004] = 0, [71005] = 0 }
	app.getBagCountByID = function(id) return uiBags[id] or 0 end

	local uiMerchantBuyCalls = {}
	_G.GetMerchantNumItems = function() return 1 end
	_G.GetMerchantItemID = function(s) return (s == 1) and 71002 or nil end
	_G.GetMerchantItemInfo = function(s)
		if s == 1 then return "UI Crystal Vial", nil, 500, 1, -1, true, false, false end
	end
	_G.GetMerchantItemMaxStack = function() return 20 end
	_G.BuyMerchantItem = function(slot, qty)
		uiMerchantBuyCalls[#uiMerchantBuyCalls + 1] = { slot = slot, qty = qty }
		uiBags[71002] = (uiBags[71002] or 0) + qty
	end

	local uiBankUseCalls = {}
	_G.C_Container = {
		GetContainerNumSlots = function(b) return (b == -1) and 2 or 4 end,
		GetContainerItemInfo = function(b, s)
			if b == -1 and s == 1 and uiBags[71003] == 0 then
				return { itemID = 71003, stackCount = 3, isLocked = false }
			end
			return nil
		end,
		GetContainerItemID = function(b, s)
			if b == -1 and s == 1 and uiBags[71003] == 0 then return 71003 end
			return nil
		end,
		GetContainerNumFreeSlots = function() return 4, 0 end,
		UseContainerItem = function(b, s)
			uiBankUseCalls[#uiBankUseCalls + 1] = { bag = b, slot = s }
			uiBags[71003] = 3
		end,
	}

	local uiMailTakeCalls = {}
	local uiSnapperTaken = false
	_G.GetInboxNumItems = function() return 2, 2 end
	_G.GetInboxHeaderInfo = function(i)
		if i == 1 then return nil, nil, "Bankalt", "Mats", 0, 0, 10, (uiBags[71004] == 0) and 1 or 0
		elseif i == 2 then return nil, nil, "Auction House", "Auction won: UI Snapper", 0, 0, 10, uiSnapperTaken and 0 or 1 end
	end
	_G.GetInboxItem = function(m, a)
		if m == 1 and a == 1 and uiBags[71004] == 0 then return "UI Mail Herb", 71004, nil, 4
		elseif m == 2 and a == 1 and not uiSnapperTaken then return "UI Snapper", 71001, nil, 4 end
	end
	_G.GetInboxItemLink = function(m, a)
		if m == 1 and a == 1 and uiBags[71004] == 0 then return "|cffffffff|Hitem:71004::::::::60:::::::|h[UI Mail Herb]|h|r"
		elseif m == 2 and a == 1 and not uiSnapperTaken then return "|cffffffff|Hitem:71001::::::::60:::::::|h[UI Snapper]|h|r" end
	end
	_G.TakeInboxItem = function(m, a)
		uiMailTakeCalls[#uiMailTakeCalls + 1] = { mail = m, attach = a }
		if m == 1 then
			uiBags[71004] = 4
		elseif m == 2 and not uiSnapperTaken then
			uiSnapperTaken = true
			uiBags[71001] = (uiBags[71001] or 0) + 4
		end
	end

	local uiCraftCalls = {}
	_G.GetTradeSkillLine = function() return "Alchemy", 300, 300 end
	_G.GetNumTradeSkills = function() return 2 end
	_G.GetTradeSkillInfo = function(i)
		if i == 1 then return "UI Fire Oil", "optimal"
		elseif i == 2 then return "UI Fire Pot", "optimal" end
	end
	_G.GetTradeSkillRecipeLink = function(i)
		if i == 1 then return "|cffffd000|Henchant:91001|h[UI Fire Oil]|h|r"
		elseif i == 2 then return "|cffffd000|Henchant:91002|h[UI Fire Pot]|h|r" end
	end
	_G.SelectTradeSkill = function() end
	_G.DoTradeSkill = function(idx, qty)
		uiCraftCalls[#uiCraftCalls + 1] = { idx = idx, qty = qty }
	end

	_G.AuctionHouseFrame:Hide()
	MerchantMasterDB.ahBuyerExtended = false

	-- Load 4-stage pipeline through OrderFlow and enterOrderFlowMode
	local countsUI = of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "u1", name = "UI Fire Pot", itemID = 71010, spellID = 91002, prof = "alchemy", qty = 2, sourceKind = "craft_order", sourceLabel = "Crafting Order",
			reagents = { { itemID = 71005, name = "UI Fire Oil", qty = 1 }, { itemID = 71002, name = "UI Crystal Vial", qty = 1 } } },
		{ indent = 1, mainGroupKey = "u1", isSubBranchRoot = true, subGroupKey = "us1", name = "UI Fire Oil", itemID = 71005, spellID = 91001, prof = "alchemy", craftProf = "alchemy", qty = 2, makeMyself = true, categoryName = "UI Fire Pot",
			reagents = { { itemID = 71001, name = "UI Snapper", qty = 2 } } },
		{ indent = 2, isSubRow = true, mainGroupKey = "u1", subGroupKey = "us1", parentSubName = "UI Fire Oil", name = "UI Snapper", itemID = 71001, qty = 4, ahUnitPrice = 200, categoryName = "UI Fire Pot" },
		{ indent = 1, mainGroupKey = "u1", name = "UI Crystal Vial", itemID = 71002, qty = 2, isVendor = true, vendorUnitPrice = 500, categoryName = "UI Fire Pot" },
		{ indent = 1, mainGroupKey = "u1", name = "UI Bank Sac", itemID = 71003, qty = 0, ownedUsed = 3, categoryName = "UI Fire Pot" },
		{ indent = 1, mainGroupKey = "u1", name = "UI Mail Herb", itemID = 71004, qty = 0, ownedUsed = 4, categoryName = "UI Fire Pot" },
	}, {
		title = "UI 4-Stage Test",
		ownershipProvider = function(id)
			if id == 71003 then return { bags = 0, bank = 3, mail = 0, alts = {} } end
			if id == 71004 then return { bags = 0, bank = 0, mail = 4, alts = {} } end
			return { bags = uiBags[id] or 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	check(countsUI.ah == 1 and countsUI.collect == 2 and countsUI.vendor == 1 and countsUI.craft == 2,
		"UI test loaded all 4 stages (1 AH, 2 Collect, 1 Vendor, 2 Craft)")
	app.enterOrderFlowMode("ah")
	check(modal:IsShown() and modal.titleFs:GetText() == "AH TRADE STRIP", "Stage 1 opens with AH TRADE STRIP title")

	-- Complete Stage 1 -> Next Stage emerald CTA appears and advances to Stage 2 Collect
	cb.MarkBought(1)
	check(modal.nextStageBtn:IsShown() and modal.nextStageBtn:GetText():find("2. Collect", 1, true) ~= nil,
		"Stage 1 completion shows emerald Next: 2. Collect -> button")
	modal.nextStageBtn:Click("LeftButton")
	check(of.GetActiveStage() == "collect" and modal.titleFs:GetText() == "COLLECT OWNED STRIP", "Stage 2 Collect active")
	check(modal.waitingBanner:IsShown() and modal.waitingFs:GetText() == "Please open Mailbox or Bank to start.",
		"Stage 2 waiting plaque dynamically requests Mailbox or Bank")
	check(not modal.openProfBtn:IsShown(), "Secure openProfBtn stays hidden on Collect stage")

	-- MAIL_SHOW -> docks beside MailFrame, takes mail via UI click + BAG_UPDATE_DELAYED
	uiMLF:Show()
	fireEvent("MAIL_SHOW")
	local _, dockRelM = modal:GetPoint(1)
	check(dockRelM == uiMLF, "MAIL_SHOW auto-docks strip beside MailFrame")
	check(modal.spotlightCard:IsShown() and modal.buyBtn:GetText() == "Collect 1x" and modal.markBtn:GetText() == "All This Item",
		"Stage 2 Mail open shows Collect 1x and All This Item buttons")
	modal.buyBtn:Click("LeftButton")
	check(#uiMailTakeCalls == 1, "Stage 2 UI click executes TakeInboxItem")
	fireEvent("BAG_UPDATE_DELAYED")
	modal.buyBtn:Click("LeftButton")
	check(#uiMailTakeCalls == 2, "Stage 2 UI second click collects AH-bought UI Snapper from Mail")
	fireEvent("BAG_UPDATE_DELAYED")
	uiMLF:Hide()
	fireEvent("MAIL_CLOSED")
	check(modal.waitingBanner:IsShown() and modal.waitingFs:GetText() == "Please open Bank to start.",
		"After Mail done, waiting plaque narrows strictly to 'Please open Bank to start.'")

	-- BANKFRAME_OPENED -> docks beside BankFrame, withdraws via UI click + BAG_UPDATE_DELAYED -> Next: 3. Vendor ->
	uiBF:Show()
	fireEvent("BANKFRAME_OPENED")
	local _, dockRelB = modal:GetPoint(1)
	check(dockRelB == uiBF, "BANKFRAME_OPENED auto-docks strip beside BankFrame")
	check(modal.spotlightCard:IsShown() and modal.buyBtn:GetText() == "Take 1x" and modal.markBtn:GetText() == "All This Item",
		"Stage 2 Bank open shows Take 1x and All This Item buttons")
	modal.buyBtn:Click("LeftButton")
	check(#uiBankUseCalls == 1, "Stage 2 UI click executes Bank withdrawal")
	fireEvent("BAG_UPDATE_DELAYED")
	uiBF:Hide()
	fireEvent("BANKFRAME_CLOSED")
	check(of.GetStageStats("collect").complete == true, "Stage 2 Collect completes after Mail & Bank collected")
	check(modal.nextStageBtn:IsShown() and modal.nextStageBtn:GetText():find("3. Vendor", 1, true) ~= nil,
		"Stage 2 Collect completion prompts Next: 3. Vendor ->")

	-- Advance to Stage 3 Vendor: MERCHANT_SHOW docks beside MerchantFrame, buys via click + BAG_UPDATE_DELAYED
	modal.nextStageBtn:Click("LeftButton")
	check(of.GetActiveStage() == "vendor", "Clicking nextStageBtn advances cleanly to Stage 3 Vendor")
	check(modal.titleFs:GetText() == "VENDOR ORDER STRIP", "Stage 3 updates header to VENDOR ORDER STRIP")
	check(modal.waitingBanner:IsShown() and modal.waitingFs:GetText() == "Please open a Vendor to start.",
		"Stage 3 closed vendor displays strict waiting plaque")
	check(not modal.spotlightCard:IsShown(), "Stage 3 closed vendor hides Spotlight")

	uiMF:Show()
	fireEvent("MERCHANT_SHOW")
	local _, dockRelV = modal:GetPoint(1)
	check(dockRelV == uiMF, "MERCHANT_SHOW auto-docks strip beside MerchantFrame")
	check(not modal.waitingBanner:IsShown() and modal.spotlightCard:IsShown(), "MERCHANT_SHOW reveals Stage 3 Spotlight")
	check(modal.buyBtn:GetText() == "Buy from Vendor" and modal.buyBtn:IsEnabled(), "Stage 3 primary CTA is Buy from Vendor")
	modal.buyBtn:Click("LeftButton")
	check(#uiMerchantBuyCalls == 1 and uiMerchantBuyCalls[1].qty == 2, "Stage 3 UI click executes BuyMerchantItem(1, 2)")
	fireEvent("BAG_UPDATE_DELAYED")
	check(of.GetStageStats("vendor").complete == true, "BAG_UPDATE_DELAYED completes Stage 3 Vendor")
	check(modal.nextStageBtn:IsShown() and modal.nextStageBtn:GetText():find("4. Craft", 1, true) ~= nil,
		"Stage 3 Vendor completion prompts Next: 4. Craft ->")
	uiMF:Hide()
	fireEvent("MERCHANT_CLOSED")

	-- Switch to Stage 4 Craft via nextStageBtn -> Clickable 'Click to open Alchemy' SecureActionButton
	modal.stageBtns.craft:Click("LeftButton")
	check(of.GetActiveStage() == "craft" and modal.titleFs:GetText() == "CRAFTING TASK STRIP",
		"Stage 4 button switches to CRAFTING TASK STRIP")
	check(modal.waitingBanner:IsShown() and modal.waitingFs:GetText() == "Click to open Alchemy",
		"Stage 4 closed profession displays clickable 'Click to open Alchemy' waiting plaque, got " .. tostring(modal.waitingFs:GetText()))
	check(modal.openProfBtn:IsShown() and modal.openProfBtn:GetAttribute("type") == "spell"
		and modal.openProfBtn:GetAttribute("spell") == "Alchemy",
		"Secure openProfBtn configures type='spell', spell='Alchemy'")

	-- TRADE_SKILL_SHOW -> docks beside TradeSkillFrame, hides openProfBtn, shows SUB-CRAFT + ALCH + Craft 2x + Extended Reagents Drawer
	uiTSF:Show()
	fireEvent("TRADE_SKILL_SHOW")
	local _, dockRelT = modal:GetPoint(1)
	check(dockRelT == uiTSF, "TRADE_SKILL_SHOW auto-docks strip beside TradeSkillFrame")
	check(not modal.waitingBanner:IsShown() and not modal.openProfBtn:IsShown() and modal.spotlightCard:IsShown(),
		"TRADE_SKILL_SHOW hides waiting plaque/openProfBtn and reveals Stage 4 Spotlight")
	check(modal.spotTierPill:IsShown() and stripColors(modal.spotTierPill.fs:GetText()) == "SUB-CRAFT",
		"Stage 4 active sub-craft shows SUB-CRAFT badge pill")
	check(modal.spotProfPill:IsShown() and stripColors(modal.spotProfPill.fs:GetText()) == "ALCH",
		"Stage 4 active task shows ALCH profession badge pill")
	check(modal.buyBtn:GetText() == "Craft 2x" and modal.buyBtn:IsEnabled(), "Stage 4 primary CTA shows Craft 2x")

	-- Open Extended Drawer on Stage 4 -> shows CURRENT TASK REAGENTS with In Bags stock
	local compactBtnW = modal.stageBtns.craft:GetWidth()
	local compactTotalStageW = modal.stageBtns.ah:GetWidth() + modal.stageBtns.collect:GetWidth() + modal.stageBtns.vendor:GetWidth() + compactBtnW + 12
	check(compactTotalStageW <= 396 - 24, "Compact stageBar 4 pills fit cleanly inside 396px frame, got totalW=" .. tostring(compactTotalStageW))
	modal.SetExtended(true)
	local extBtnW = modal.stageBtns.craft:GetWidth()
	check(extBtnW > compactBtnW + 50, "Expanding 396->706 immediately widens stageBtns.craft (" .. tostring(compactBtnW) .. " -> " .. tostring(extBtnW) .. ")")
	check(modal.treePane:IsShown() and modal.treeChainNodes[1]:IsShown(), "Stage 4 extended drawer shows reagent card")
	check(stripColors(modal.treeChainNodes[1].subFs:GetText()):find("In Bags: 10 / 4", 1, true) ~= nil,
		"Stage 4 reagent card displays live bag stock (In Bags: 10 / 4)")
	modal.SetExtended(false)
	local reCompactBtnW = modal.stageBtns.craft:GetWidth()
	local reCompactTotalW = modal.stageBtns.ah:GetWidth() + modal.stageBtns.collect:GetWidth() + modal.stageBtns.vendor:GetWidth() + reCompactBtnW + 12
	check(reCompactTotalW <= 396 - 24 and reCompactBtnW == compactBtnW,
		"Collapsing 706->396 immediately shrinks stageBtns back inside 396px frame (no overflow), got " .. tostring(reCompactTotalW))
	modal.SetExtended(true)

	-- Click Craft 2x and fire UNIT_SPELLCAST_SUCCEEDED twice -> completes sub-craft & advances to Main Order!
	modal.buyBtn:Click("LeftButton")
	check(#uiCraftCalls == 1 and uiCraftCalls[1].idx == 1 and uiCraftCalls[1].qty == 2,
		"Stage 4 UI Craft click invokes DoTradeSkill(1, 2)")
	fireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-u1", 91001)
	fireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-u2", 91001)
	local crStUI = of.GetState().stages.craft
	check(crStUI.tasks[1].status == "done" and crStUI.activeIndex == 2,
		"UNIT_SPELLCAST_SUCCEEDED completes sub-craft and auto-advances to Main Order task")
	check(stripColors(modal.spotTierPill.fs:GetText()) == "MAIN ORDER",
		"Main Order task displays gold MAIN ORDER badge pill")

	-- TRADE_SKILL_CLOSE returns clickable waiting plaque cleanly when craft tasks remain
	uiTSF:Hide()
	fireEvent("TRADE_SKILL_CLOSE")
	check(modal.waitingBanner:IsShown() and modal.waitingFs:GetText() == "Click to open Alchemy"
		and modal.openProfBtn:IsShown() and modal.openProfBtn:GetAttribute("spell") == "Alchemy",
		"TRADE_SKILL_CLOSE returns Stage 4 to clickable 'Click to open Alchemy' plaque")

	-- Cleanup
	modal.SetExtended(false)
	app.exitAHBuyingMode(false)
	_G.MerchantFrame, _G.BankFrame, _G.MailFrame, _G.TradeSkillFrame, _G.CraftFrame, _G.ProfessionsFrame = sMF, sBF, sMLF, sTSF, sCF, sPF
	_G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemInfo, _G.GetMerchantItemMaxStack, _G.BuyMerchantItem = sGetMNum, sGetMID, sGetMInfo, sGetMMax, sBuyM
	_G.C_Container, _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxItem, _G.GetInboxItemLink, _G.TakeInboxItem = sCCont, sGetInNum, sGetInHdr, sGetInItem, sGetInLink, sTakeIn
	_G.GetTradeSkillLine, _G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillRecipeLink, _G.SelectTradeSkill, _G.DoTradeSkill = sGetTSL, sGetNTS, sGetTSI, sGetTSLink, sSelTS, sDoTS
	app.getBagCountByID = sGetBag
	ns.IsForeignTradeSkill = sIsForeign
	_G.C_TradeSkillUI = sCTrade
end)()

---------------------------------------------------------------------------------------------------
-- 12. Total-Time Craft Loading Bar, Forever 16001 ReagentBag, Collect Priority & Clickable Prof
---------------------------------------------------------------------------------------------------
;(function()
	check(modal.craftTimerBar ~= nil and modal.craftTimerFs ~= nil and modal.craftTimerFill ~= nil,
		"Exposes craftTimerBar, craftTimerFs, and craftTimerFill on cartBuyerModal")
	check(modal.craftFooter == nil and modal.autoCraftBtn == nil and modal.autoCraftConfirmModal == nil,
		"Auto Craft footer, button, and confirmation modal removed cleanly")
	check(_G.MerchantMasterAutoCraftBtn == nil and of.StartAutoCraft == nil and of.ContinueAutoCraft == nil,
		"Auto Craft global API and Start/ContinueAutoCraft functions removed cleanly")
	check(modal.openProfBtn ~= nil and _G.MerchantMasterOpenProfBtn == modal.openProfBtn,
		"Exposes SecureActionButtonTemplate MerchantMasterOpenProfBtn on modal")

	local sTSF = _G.TradeSkillFrame
	local sCF = _G.CraftFrame
	local sPF = _G.ProfessionsFrame
	local sCTrade = _G.C_TradeSkillUI
	local sCSpell = _G.C_Spell
	local sUnitCast = _G.UnitCastingInfo
	local sGetTime = _G.GetTime
	local sGetTSL, sGetNTS, sGetTSI, sGetTSLink, sSelTS, sDoTS = _G.GetTradeSkillLine, _G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillRecipeLink, _G.SelectTradeSkill, _G.DoTradeSkill
	local sGetBag = app.getBagCountByID
	local sIsForeign = ns.IsForeignTradeSkill
	local sCCont = _G.C_Container
	local sEnum = _G.Enum
	local sNumBags = _G.NUM_BAG_SLOTS
	local sNumTotalBags = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS

	local simNow = 1000
	_G.GetTime = function() return simNow end

	local wTSF = CreateFrame("Frame", "Wave3MockTS", UIParent); wTSF:SetSize(420, 480); wTSF:Hide()
	_G.TradeSkillFrame = wTSF
	_G.CraftFrame = nil
	_G.ProfessionsFrame = nil
	_G.C_TradeSkillUI = nil
	ns.IsForeignTradeSkill = function() return false end

	local wBags = { [6359] = 10, [3371] = 10, [6371] = 0, [4402] = 6, [3372] = 6 }
	app.getBagCountByID = function(id) return wBags[id] or 0 end

	local tsScanCount = 0
	local wCraftCalls = {}
	local wSelectedIdx = nil
	_G.GetTradeSkillLine = function() return "Alchemy", 300, 300 end
	_G.GetNumTradeSkills = function()
		tsScanCount = tsScanCount + 1
		return 2
	end
	_G.GetTradeSkillInfo = function(i)
		if i == 1 then return "Fire Oil", "optimal"
		elseif i == 2 then return "Fire Protection Potion", "optimal" end
	end
	_G.GetTradeSkillRecipeLink = function(i)
		if i == 1 then return "|cffffd000|Henchant:7837|h[Fire Oil]|h|r"
		elseif i == 2 then return "|cffffd000|Henchant:7257|h[Fire Protection Potion]|h|r" end
	end
	_G.SelectTradeSkill = function(idx) wSelectedIdx = idx end
	_G.DoTradeSkill = function(idx, qty)
		wCraftCalls[#wCraftCalls + 1] = { idx = idx, qty = qty }
	end

	-- Load 2-recipe Alchemy chain (Sub-Craft: Fire Oil qty=4 -> 2 crafts at c=2 yield, ct=5000ms; Main Order: Fire Protection Potion x2)
	MerchantMasterDB.ahBuyerExtended = false
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "w1", name = "Fire Protection Potion", itemID = 6049, spellID = 7257, prof = "alchemy", qty = 2, sourceKind = "craft_order", sourceLabel = "Crafting Order",
			reagents = { { itemID = 4402, name = "Small Flame Sac", qty = 1 }, { itemID = 6371, name = "Fire Oil", qty = 1 }, { itemID = 3372, name = "Leaded Vial", qty = 1 } } },
		{ indent = 1, mainGroupKey = "w1", isSubBranchRoot = true, subGroupKey = "ws1", name = "Fire Oil", itemID = 6371, spellID = 7837, prof = "alchemy", craftProf = "alchemy", qty = 4, makeMyself = true, categoryName = "Fire Protection Potion",
			reagents = { { itemID = 6359, name = "Firefin Snapper", qty = 2 }, { itemID = 3371, name = "Empty Vial", qty = 1 } } },
	}, { title = "Batch Loading Bar Craft Plan" })

	app.enterOrderFlowMode("craft")
	-- Closed Alchemy shows Click to open Alchemy with SecureActionButton spell="Alchemy"
	check(modal.waitingBanner:IsShown() and modal.waitingFs:GetText() == "Click to open Alchemy",
		"Stage 4 closed Alchemy shows 'Click to open Alchemy'")
	check(modal.openProfBtn:IsShown() and modal.openProfBtn:GetAttribute("type") == "spell"
		and modal.openProfBtn:GetAttribute("spell") == "Alchemy",
		"Closed Alchemy wires openProfBtn spell='Alchemy'")

	-- Verify Mining resolves to spell='Smelting'
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "m_mine", name = "Smelt Copper", itemID = 2840, spellID = 2657, prof = "mining", qty = 2, sourceKind = "craft_order", sourceLabel = "Crafting Order" },
	}, { title = "Mining Open Spell Check" })
	app.enterOrderFlowMode("craft")
	check(modal.waitingFs:GetText() == "Click to open Smelting (Mining)"
		and modal.openProfBtn:GetAttribute("spell") == "Smelting",
		"Closed Mining displays 'Click to open Smelting (Mining)' and binds spell='Smelting', got " .. tostring(modal.waitingFs:GetText()))

	-- Restore Alchemy 2-recipe batch and open Alchemy
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "w1", name = "Fire Protection Potion", itemID = 6049, spellID = 7257, prof = "alchemy", qty = 2, sourceKind = "craft_order", sourceLabel = "Crafting Order",
			reagents = { { itemID = 4402, name = "Small Flame Sac", qty = 1 }, { itemID = 6371, name = "Fire Oil", qty = 1 }, { itemID = 3372, name = "Leaded Vial", qty = 1 } } },
		{ indent = 1, mainGroupKey = "w1", isSubBranchRoot = true, subGroupKey = "ws1", name = "Fire Oil", itemID = 6371, spellID = 7837, prof = "alchemy", craftProf = "alchemy", qty = 4, makeMyself = true, categoryName = "Fire Protection Potion",
			reagents = { { itemID = 6359, name = "Firefin Snapper", qty = 2 }, { itemID = 3371, name = "Empty Vial", qty = 1 } } },
	}, { title = "Batch Loading Bar Craft Plan" })
	app.enterOrderFlowMode("craft")
	wTSF:Show()
	app._tsSessionScanned = false
	app._lastTradeSkillScanTime = 0
	app._lastCraftEventTime = 0
	fireEvent("TRADE_SKILL_SHOW")

	-- 1. Cast time population from Data_Recipes + C_Spell.GetSpellInfo haste override
	local crSt = of.GetState().stages.craft
	check(crSt.tasks[1] and crSt.tasks[1].castTimeMs == 5000,
		"Craft task castTimeMs populated from Data_Recipes (Fire Oil = 5000ms), got " .. tostring(crSt.tasks[1] and crSt.tasks[1].castTimeMs))
	local baseEta = of.GetTaskEtaSec(crSt.tasks[1], simNow)
	check(math.abs(baseEta - 10.0) < 0.01, "GetTaskEtaSec returns 10.0s for 2 crafts x 5000ms, got " .. tostring(baseEta))
	_G.C_Spell = {
		GetSpellInfo = function(sid)
			if sid == 7837 then return { castTime = 1500 } end
			if sid == 7257 then return { castTime = 2000 } end
			return nil
		end,
	}
	local hastedEta = of.GetTaskEtaSec(crSt.tasks[1], simNow)
	check(math.abs(hastedEta - 3.0) < 0.01, "C_Spell.GetSpellInfo haste override scales 2x 1500ms -> 3.0s, got " .. tostring(hastedEta))
	if modal.Render then modal.Render() end

	-- 2. Full-width Stage 4 Loading Bar & 7-row capacity without bottom footer
	check(modal.craftTimerBar:IsShown(), "Stage 4 shows craftTimerBar when profession is open")
	check(not modal.openProfBtn:IsShown(), "openProfBtn hides when profession is open")
	local _, _, _, trX2 = modal.craftTimerTrack:GetPoint(2)
	check(trX2 == 0, "cbCraftTimerBar track spans full width inside Spotlight (TOPRIGHT offset 0, got " .. tostring(trX2) .. ")")
	check(math.floor(modal.spotlightCard:GetHeight() + 0.5) == 182,
		"Stage 4 expands spotlightCard height to 182px for craftTimerBar, got " .. tostring(modal.spotlightCard:GetHeight()))
	check(modal.getVisCap(false, true) == 6,
		"Stage 4 visCap reserves 1 row for Unified Refresh Footer (6 visible with craftTimerBar, got " .. tostring(modal.getVisCap(false, true)) .. ")")
	check(modal.getVisCap(false, true, false, false) == 7,
		"Stage 4 visCap allows 7 rows when footer hidden (got " .. tostring(modal.getVisCap(false, true, false, false)) .. ")")
	check(not modal.craftTimerFill:IsShown(), "craftTimerFill is hidden while idle at 0%")
	local idleTxt = modal.craftTimerFs:GetText() or ""
	check(idleTxt:find("Est. ", 1, true) ~= nil and idleTxt:find("Queue ", 1, true) ~= nil,
		"Idle craftTimerFs shows 'Est. ... | Queue ...', got: " .. tostring(idleTxt))

	-- Simulate live UNIT_SPELLCAST_START with 0.75s elapsed / 1.5s on Craft #1 of 2 (total batch = 3.0s -> taskFrac = 0.25!)
	_G.UnitCastingInfo = function(u)
		if u == "player" then
			return "Fire Oil", "Fire Oil", nil, (simNow - 0.75) * 1000, (simNow + 0.75) * 1000, true, "cast-w3-1", false, 7837
		end
	end
	fireEvent("UNIT_SPELLCAST_START", "player", "cast-w3-1", 7837)
	local midTiming = of.GetCraftTimingSummary(simNow)
	check(math.abs((midTiming.taskFrac or 0) - 0.25) < 0.02 and math.abs((midTiming.taskLeftSec or 0) - 2.25) < 0.02,
		"Total-time loading bar computes taskFrac=0.25 and taskLeftSec=2.25s mid-craft #1 (got frac=" .. tostring(midTiming.taskFrac) .. ", left=" .. tostring(midTiming.taskLeftSec) .. ")")
	check(modal.craftTimerFill:IsShown() and modal.craftTimerFill:GetWidth() >= 4,
		"UNIT_SPELLCAST_START shows craftTimerFill with positive width")
	local castTxt = modal.craftTimerFs:GetText() or ""
	check(castTxt:find("Crafting 2.2s left", 1, true) ~= nil or castTxt:find("Crafting 2.3s left", 1, true) ~= nil,
		"Mid-cast craftTimerFs shows total batch time remaining ('Crafting ~2.3s left'), got: " .. tostring(castTxt))

	-- Switching around in Craft list while Recipe #1 is crafting keeps active timer pinned ONLY to Recipe #1 and marks Row 1 pill 'CRAFTING'!
	of.SelectCraftTask(2)
	local otherTiming = of.GetCraftTimingSummary(simNow)
	check(otherTiming.isSelectedTaskCrafting == false and otherTiming.isOtherTaskCrafting == true
		and otherTiming.craftingTaskKey == crSt.tasks[1].taskKey and (otherTiming.taskFrac or 0) == 0,
		"Clicking Recipe #2 while Recipe #1 casts does NOT move active timer onto Recipe #2")
	check(not modal.craftTimerFill:IsShown() and (modal.craftTimerFs:GetText() or ""):find("Est. ", 1, true) ~= nil,
		"Selected Recipe #2 displays static Est. timer instead of moving fill from Recipe #1")
	check((modal.rows[1].cells.status:GetText() or ""):find("CRAFTING", 1, true) ~= nil
		and (modal.rows[2].cells.status:GetText() or ""):find("No Mats", 1, true) ~= nil,
		"Background crafting Recipe #1 displays 'CRAFTING' status pill while Recipe #2 displays 'No Mats', got r1="
		.. tostring(modal.rows[1].cells.status:GetText()) .. ", r2=" .. tostring(modal.rows[2].cells.status:GetText()))
	of.SelectCraftTask(1)
	check(of.GetCraftTimingSummary(simNow).isSelectedTaskCrafting == true and modal.craftTimerFill:IsShown(),
		"Selecting back to actively crafting Recipe #1 immediately resumes live timer fill")

	-- Complete Craft #1 of 2: UNIT_SPELLCAST_STOP (non-interrupted) -> SUCCEEDED bridges smoothly with ZERO flash!
	_G.UnitCastingInfo = function() return nil end
	fireEvent("UNIT_SPELLCAST_STOP", "player", "cast-w3-1", 7837)
	local stopBridgeTiming = of.GetCraftTimingSummary(simNow)
	check(modal.craftTimerFill:IsShown() and (stopBridgeTiming.taskFrac or 0) >= 0.24
		and of.GetActiveCraftingTaskKey(simNow) == crSt.tasks[1].taskKey,
		"UNIT_SPELLCAST_STOP before SUCCEEDED keeps fill visible & monotonic (no flash), got frac=" .. tostring(stopBridgeTiming.taskFrac))
	fireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-w3-1", 7837)
	local after1Timing = of.GetCraftTimingSummary(simNow)
	check(math.abs((after1Timing.taskFrac or 0) - 0.50) < 0.02,
		"Between Craft #1 and #2, taskFrac remains 0.50 (does not reset to 0), got " .. tostring(after1Timing.taskFrac))
	check(modal.craftTimerFill:IsShown() and modal.craftTimerFill:GetWidth() >= 100,
		"Between crafts of a multi-craft batch, loading fill stays visible at 50% progress")

	-- After the 1.5s grace window expires idle, batch flag clears back to Ready while 50% batch fill stays intact
	simNow = simNow + 2.0
	local expiredGrace = of.ExpireCraftingBatchIfNeeded(simNow)
	check(expiredGrace == true and of.GetActiveCraftingTaskKey(simNow) == nil,
		"ExpireCraftingBatchIfNeeded clears CRAFTING status after 1.5s idle grace")
	check((modal.rows[1].cells.status:GetText() or ""):find("Ready", 1, true) ~= nil and modal.craftTimerFill:IsShown(),
		"After grace expiry, Row 1 returns to 'Ready' while 50% fill stays visible")
	wBags[6371] = 4
	fireEvent("UNIT_SPELLCAST_START", "player", "cast-w3-2", 7837)
	check((modal.rows[1].cells.status:GetText() or ""):find("CRAFTING", 1, true) ~= nil, "Craft #2 start re-activates CRAFTING pill")

	-- Finish Craft #2 -> advances cleanly to task #2 & badge count drops 2 -> 1
	check(of.GetTaskListBadgeCount and of.GetTaskListBadgeCount() == 2,
		"OrderFlow.GetTaskListBadgeCount() reports 2 before recipe 1 completes")
	fireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-w3-2", 7837)
	check(of.GetTaskListBadgeCount() == 1, "GetTaskListBadgeCount drops to 1 after recipe 1 completes")
	check(wSelectedIdx == 2, "Completing recipe 1 auto-selects next recipe index (2)")

	-- Interrupted cast immediately clears CRAFTING state
	fireEvent("UNIT_SPELLCAST_START", "player", "cast-w3-int", 7257)
	check(of.GetActiveCraftingTaskKey(simNow) == crSt.tasks[2].taskKey, "Started task #2 cast activates CRAFTING")
	fireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "cast-w3-int", 7257)
	check(of.GetActiveCraftingTaskKey(simNow) == nil and (modal.rows[2].cells.status:GetText() or ""):find("Ready", 1, true) ~= nil,
		"UNIT_SPELLCAST_INTERRUPTED clears CRAFTING status immediately")

	-- 3. Craft-Finish Lag Fix: TRADE_SKILL_UPDATE session scan guard prevents repeat full rescans
	local scansAfterShow = tsScanCount
	simNow = simNow + 10
	fireEvent("TRADE_SKILL_UPDATE")
	simNow = simNow + 10
	fireEvent("TRADE_SKILL_UPDATE")
	simNow = simNow + 10
	fireEvent("TRADE_SKILL_UPDATE")
	check(tsScanCount == scansAfterShow,
		"Repeat TRADE_SKILL_UPDATE events do not trigger redundant GetNumTradeSkills scans while session scanned (" .. tostring(scansAfterShow) .. " vs " .. tostring(tsScanCount) .. ")")

	-- TRADE_SKILL_CLOSE resets session guard, hides craftTimerBar, and restores clickable openProfBtn
	wTSF:Hide()
	fireEvent("TRADE_SKILL_CLOSE")
	check(app._tsSessionScanned == false, "TRADE_SKILL_CLOSE resets app._tsSessionScanned to false")
	check(not modal.craftTimerBar:IsShown(), "TRADE_SKILL_CLOSE hides craftTimerBar")
	check(modal.openProfBtn:IsShown() and modal.waitingFs:GetText() == "Click to open Alchemy",
		"TRADE_SKILL_CLOSE restores clickable 'Click to open Alchemy' plaque")

	-- 4. WoW: Forever 16001 ReagentBag (bag 5) + CharacterBankTab_1..9 + Collect Priority (Inventory > Mail > Bank)
	app.getBagCountByID = sGetBag
	_G.NUM_BAG_SLOTS = 4
	_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
	_G.Enum = {
		PlayerInteractionType = { Merchant = 5, Banker = 8, CharacterBanker = 44, MailInfo = 17 },
		BagIndex = {
			Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4,
			ReagentBag = 5,
			CharacterBankTab_1 = 12, CharacterBankTab_2 = 13, CharacterBankTab_3 = 14,
			-- Notice BankBag_1 is intentionally nil just like WoW: Forever 16001!
		},
	}
	local bagListF = app.getBagContainers()
	local hasBag5 = false
	for _, bid in ipairs(bagListF) do if bid == 5 then hasBag5 = true end end
	check(hasBag5 == true, "Forever 16001: getBagContainers() includes ReagentBag (bag 5) even when BankBag_1 is nil")

	local bankListF = app.getBankContainers()
	local hasTab12, hasReagentInBank = false, false
	for _, bid in ipairs(bankListF) do
		if bid == 12 then hasTab12 = true end
		if bid == 5 then hasReagentInBank = true end
	end
	check(hasTab12 == true and hasReagentInBank == false,
		"Forever 16001: getBankContainers() includes CharacterBankTab_1 (12) and excludes ReagentBag (5)")

	_G.C_Container = {
		GetContainerNumSlots = function(bag)
			if bag == 0 then return 1 end
			if bag == 5 then return 4 end
			if bag == 12 then return 2 end
			return 0
		end,
		GetContainerItemInfo = function(bag, slot)
			if bag == 0 and slot == 1 then
				return {
					itemID = 6359,
					stackCount = 7,
					hyperlink = "|cffffffff|Hitem:6359::::::::60:::::::|h[Firefin Snapper]|h|r",
				}
			end
			if bag == 5 and slot == 1 then
				return {
					itemID = 3372,
					stackCount = 99,
					hyperlink = "|cffffffff|Hitem:3372::::::::60:::::::|h[Leaded Vial]|h|r",
				}
			end
			return nil
		end,
		GetContainerItemLink = function(bag, slot)
			if bag == 0 and slot == 1 then return "|cffffffff|Hitem:6359::::::::60:::::::|h[Firefin Snapper]|h|r" end
			if bag == 5 and slot == 1 then return "|cffffffff|Hitem:3372::::::::60:::::::|h[Leaded Vial]|h|r" end
			return nil
		end,
		GetContainerItemID = function(bag, slot)
			if bag == 0 and slot == 1 then return 6359 end
			if bag == 5 and slot == 1 then return 3372 end
			return nil
		end,
	}
	app.bagCountsDirty = true
	app.cachedBagCountsByID = nil
	local vialCnt = app.getBagCountByID(3372)
	check(vialCnt == 99, "Forever 16001: getBagCountByID finds 99x Leaded Vial inside ReagentBag (5), got " .. tostring(vialCnt))

	-- Priority: 10 needed with bags=3, mail=4, bank=5 -> strictly allocates 3 bags, 4 mail, 3 bank!
	of.LoadFromShoppingRows({
		{ name = "Priority Herb", itemID = 13463, qty = 0, ownedUsed = 10, categoryName = "Priority Goal" },
		{ name = "Leaded Vial", itemID = 3372, qty = 0, ownedUsed = 15, categoryName = "Priority Goal" },
	}, {
		title = "Collect Priority Test",
		ownershipProvider = function(id)
			if id == 13463 then return { bags = 3, mail = 4, bank = 5, alts = {} } end
			return { bags = app.getBagCountByID(id), mail = 0, bank = 20, alts = {} }
		end,
	})
	local prioItems = of.GetState().stages.collect.items
	local herbMail, herbBank, herbBags, vialBags, vialBank = 0, 0, 0, 0, 0
	for _, it in ipairs(prioItems) do
		if it.itemID == 13463 then
			if it.source == "bags" then herbBags = it.needed
			elseif it.source == "mail" then herbMail = it.needed
			elseif it.source == "bank" then herbBank = it.needed end
		elseif it.itemID == 3372 then
			if it.source == "bags" then vialBags = it.needed
			elseif it.source == "bank" then vialBank = it.needed end
		end
	end
	check(herbBags == 3 and herbMail == 4 and herbBank == 3,
		string.format("Collect prioritizes Inventory > Mail > Bank (expected bags=3, mail=4, bank=3; got %d, %d, %d)", herbBags, herbMail, herbBank))
	check(vialBags == 15 and vialBank == 0,
		"ReagentBag (5) vials fulfill entire 15x requirement in Inventory (bags=15, bank=0)")

	-- 5. bagCounts / app.getBagCountByID cache fix: app.bagsDirty alone must not bust bagCounts cache
	local containerSlotCalls = 0
	local origNumSlots = _G.C_Container.GetContainerNumSlots
	_G.C_Container.GetContainerNumSlots = function(bag)
		containerSlotCalls = containerSlotCalls + 1
		return origNumSlots(bag)
	end
	app.bagCountsDirty = true
	app.cachedBagCountsByID = nil
	local cnt1 = app.getBagCountByID(6359)
	check(cnt1 == 7 and app.bagCountsDirty == false, "Initial getBagCountByID populates cache (got " .. tostring(cnt1) .. ")")
	local callsAfterPopulate = containerSlotCalls
	app.bagsDirty = true
	for _ = 1, 5 do
		check(app.getBagCountByID(6359) == 7, "Cached getBagCountByID returns 7 even when app.bagsDirty=true")
	end
	check(containerSlotCalls == callsAfterPopulate,
		"app.bagsDirty alone does NOT bust app.getBagCountByID cache (calls " .. tostring(callsAfterPopulate) .. " vs " .. tostring(containerSlotCalls) .. ")")

	-- Cleanup
	if tab and tab.HideTab then tab.HideTab() end
	app.exitAHBuyingMode(false)
	_G.TradeSkillFrame, _G.CraftFrame, _G.ProfessionsFrame = sTSF, sCF, sPF
	_G.C_TradeSkillUI, _G.C_Spell, _G.UnitCastingInfo, _G.GetTime = sCTrade, sCSpell, sUnitCast, sGetTime
	_G.GetTradeSkillLine, _G.GetNumTradeSkills, _G.GetTradeSkillInfo, _G.GetTradeSkillRecipeLink, _G.SelectTradeSkill, _G.DoTradeSkill = sGetTSL, sGetNTS, sGetTSI, sGetTSLink, sSelTS, sDoTS
	app.getBagCountByID = sGetBag
	ns.IsForeignTradeSkill = sIsForeign
	_G.C_Container = sCCont
	_G.Enum = sEnum
	_G.NUM_BAG_SLOTS = sNumBags
	_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = sNumTotalBags
end)()

---------------------------------------------------------------------------------------------------
-- 11. WS4: Shared ns.AHChannel Lease, Direct One-Click Cart Buying & Sniper Unlisted/Cap Guards
---------------------------------------------------------------------------------------------------
local function runWS4Tests()
	local ch = ns.AHChannel
	check(ch ~= nil and type(ch.TryAcquire) == "function" and type(ch.Release) == "function"
		and type(ch.GetOwner) == "function" and type(ch.GetKind) == "function" and type(ch.IsBusy) == "function",
		"WS4: ns.AHChannel lease API exported")

	-- 11a. AHChannel lease semantics: acquire, mutual exclusion, market_scan preemption, release, AH close reset
	ch.Reset()
	check(ch.GetOwner() == nil and ch.IsBusy() == false and ch.IsBusy("cart_buyer") == false,
		"WS4: AHChannel starts idle")
	local ok1, err1 = ch.TryAcquire("market_scan", "browse")
	check(ok1 == true and err1 == nil and ch.GetOwner() == "market_scan" and ch.GetKind() == "browse",
		"WS4: market_scan acquires AHChannel")
	check(ch.IsBusy("market_scan") == false and ch.IsBusy("sniper") == true and ch.IsBusy("cart_buyer") == true,
		"WS4: IsBusy excludes current owner and flags others")
	-- Explicit player action preempts background market_scan
	local ok2 = ch.TryAcquire("cart_buyer", { kind = "commodity", preemptScan = true })
	check(ok2 == true and ch.GetOwner() == "cart_buyer" and ch.GetKind() == "commodity",
		"WS4: cart_buyer preempts market_scan cleanly")
	-- Mutual exclusion between active non-scan owners
	local ok3, err3 = ch.TryAcquire("sniper", "commodity")
	check(ok3 == false and tostring(err3):find("cart_buyer", 1, true) ~= nil,
		"WS4: sniper blocked while cart_buyer holds AHChannel")
	check(ch.Release("sniper") == false and ch.GetOwner() == "cart_buyer",
		"WS4: wrong owner cannot release cart_buyer lease")
	check(ch.Release("cart_buyer") == true and ch.GetOwner() == nil and ch.IsBusy() == false,
		"WS4: owner releases AHChannel cleanly")

	-- Save globals for WS4 direct buy tests
	local origCAH = _G.C_AuctionHouse
	local origMoney = _G.GetMoney
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origLegacy = _G.IsUsingLegacyAuctionClient
	local origSearchAH2 = app.searchAH
	local origMailHelper = ns.MailHelper
	local origOpenCart = app.openCartBuyer

	local pendingTimers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			pendingTimers[#pendingTimers + 1] = { delay = delay, fn = fn, fired = false }
		end
	end
	local function flushTimers(minDelay)
		local list = pendingTimers
		pendingTimers = {}
		for _, t in ipairs(list) do
			if not t.fired and (not minDelay or t.delay >= minDelay) then
				t.fired = true
				t.fn()
			end
		end
	end

	local ahCalls = { start = {}, confirm = {}, cancel = 0, bid = {} }
	local mockMoney = 1000000 -- 100g
	local mockThrottledReady = true
	local mockQuoteRemaining = 25
	local mockCommResults = {}
	local mockItemResults = {}

	_G.GetMoney = function() return mockMoney end
	_G.IsUsingLegacyAuctionClient = function() return false end
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return mockThrottledReady end,
		GetQuoteDurationRemaining = function() return mockQuoteRemaining end,
		StartCommoditiesPurchase = function(...)
			ahCalls.start[#ahCalls.start + 1] = { n = select("#", ...), a1 = select(1, ...), a2 = select(2, ...), a3 = select(3, ...) }
			return true
		end,
		ConfirmCommoditiesPurchase = function(id, qty)
			ahCalls.confirm[#ahCalls.confirm + 1] = { itemID = id, qty = qty }
			-- Simulate host hook firing synchronously during ConfirmCommoditiesPurchase
			cb.OnCommodityPurchaseConfirmed(id, qty)
			return true
		end,
		CancelCommoditiesPurchase = function()
			ahCalls.cancel = ahCalls.cancel + 1
		end,
		PlaceBid = function(auctionID, amount)
			ahCalls.bid[#ahCalls.bid + 1] = { auctionID = auctionID, amount = amount }
			-- Simulate host hook firing synchronously during PlaceBid (must be ignored for self-initiated bids!)
			cb.OnItemBidPlaced(auctionID, amount)
			return true
		end,
		GetNumCommoditySearchResults = function(itemID)
			return mockCommResults[itemID] and #mockCommResults[itemID] or 0
		end,
		GetCommoditySearchResultInfo = function(itemID, i)
			return mockCommResults[itemID] and mockCommResults[itemID][i] or nil
		end,
		GetNumItemSearchResults = function(key)
			local id = type(key) == "table" and key.itemID or nil
			return id and mockItemResults[id] and #mockItemResults[id] or 0
		end,
		GetItemSearchResultInfo = function(key, i)
			local id = type(key) == "table" and key.itemID or nil
			return id and mockItemResults[id] and mockItemResults[id][i] or nil
		end,
	}

	local searchCount = 0
	app.searchAH = function() searchCount = searchCount + 1; return true end
	_G.AuctionHouseFrame:Show()

	-- 11b. app.multiSearchBuyer delegates to openCartBuyer natively
	local delegatedTerms = nil
	app.openCartBuyer = function(ct) delegatedTerms = ct; return true end
	local multiRes = app.multiSearchBuyer("Test Multi", { { name = "Peacebloom", itemID = 2447, qty = 4 } })
	app.openCartBuyer = origOpenCart
	check(multiRes == true and delegatedTerms and #delegatedTerms == 1 and delegatedTerms[1].itemID == 2447,
		"WS4: multiSearchBuyer delegates to openCartBuyer natively")

	-- 11c. OrderFlow.CollectFromMail defers when ns.MailHelper.IsActive() is true
	ns.MailHelper = { IsActive = function() return true end }
	local mailTakeCalled = false
	local origTakeMail = _G.TakeInboxItem
	_G.TakeInboxItem = function() mailTakeCalled = true end
	of.LoadFromShoppingRows({
		{ name = "Sunfire Herb", itemID = 70001, qty = 0, ownedUsed = 2, categoryName = "Mail Test" },
	}, {
		title = "Mail Guard Test",
		ownershipProvider = function() return { bags = 0, bank = 0, mail = 2, alts = {} } end,
	})
	of.SetActiveStage("collect")
	local colOk, colReason = of.CollectFromMail(1)
	check(colOk == false and colReason == "mail_helper_active" and mailTakeCalled == false,
		"WS4: OrderFlow.CollectFromMail pauses/defers when MailHelper.IsActive() is true")
	ns.MailHelper = origMailHelper
	_G.TakeInboxItem = origTakeMail

	-- 11d. Direct 2-click commodity buy (quote, confirm, verifiedTotal in spentCopper, all 5 GetPrimaryAction states)
	app.sendShoppingRowsToBuyer({
		{ name = "Copper Ore", itemID = 61001, qty = 5, ahUnitPrice = 1000, maxBuyUnit = 1200 },
		{ name = "Rare Blade", itemID = 61002, qty = 2, ahUnitPrice = 20000, maxBuyUnit = 25000 },
		{ name = "Final Herb", itemID = 61003, qty = 1, ahUnitPrice = 500 },
	}, "WS4 Direct Cart")
	local dst = cb.GetState()
	check(cb.GetPrimaryAction().state == "idle" and cb.GetPrimaryAction().label == "Open in AH",
		"WS4: idle before live search shows Open in AH")

	-- Zero cross-talk when ah_seller owns channel
	ch.TryAcquire("ah_seller", "sell_search")
	mockCommResults[61001] = { { unitPrice = 99999, quantity = 50 } }
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 61001)
	check(dst.items[1].liveUnit == nil and dst.items[1].liveKind == nil,
		"WS4: handleCartBuyerEvent ignores COMMODITY_SEARCH_RESULTS_UPDATED when ah_seller owns AHChannel")
	ch.Release("ah_seller")

	-- Real live commodity search arrives for Copper Ore: 5x at 1000c = 5000c
	mockCommResults[61001] = { { unitPrice = 1000, quantity = 20 } }
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 61001)
	check(dst.items[1].liveKind == "commodity" and dst.items[1].liveAvailQty == 5 and dst.items[1].liveTotal == 5000,
		"WS4: commodity search records liveKind='commodity', liveAvailQty=5, liveTotal=5000")
	local paIdle = cb.GetPrimaryAction()
	check(paIdle.state == "idle" and paIdle.label == "Buy 5x" and paIdle.enabled == true and paIdle.wideConfirm == false,
		"WS4: GetPrimaryAction idle commodity shows 'Buy 5x', got " .. tostring(paIdle.label))
	check(cb.GetCancelAction().active == false and cb.GetCancelAction().label == "Mark Bought",
		"WS4: GetCancelAction idle shows Mark Bought")

	-- Click 1: ExecutePrimaryAction starts commodity quote with STRICTLY 2 args
	pendingTimers = {}
	local sOk = cb.ExecutePrimaryAction()
	check(sOk == true, "WS4: Click 1 StartDirectBuy succeeds")
	check(#ahCalls.start == 1 and ahCalls.start[1].n == 2 and ahCalls.start[1].a1 == 61001 and ahCalls.start[1].a2 == 5,
		"WS4: StartCommoditiesPurchase invoked with strictly 2 args (61001, 5)")
	check(ch.GetOwner() == "cart_buyer" and cb.IsPurchaseInFlight() == true,
		"WS4: AHChannel acquired by cart_buyer during quoting")
	local paQuoting = cb.GetPrimaryAction()
	check(paQuoting.state == "quoting" and paQuoting.enabled == false and paQuoting.label == "Quoting...",
		"WS4: GetPrimaryAction quoting state verified")
	check(cb.GetCancelAction().active == true and cb.GetCancelAction().label == "Cancel Buy",
		"WS4: GetCancelAction during quoting shows Cancel Buy")

	-- COMMODITY_PRICE_UPDATED with slight jump within 5% tolerance (1020c ea, 5100c total <= 5250c)
	local evHandled = ns.MarketScan.HandleEvent("COMMODITY_PRICE_UPDATED", 1020, 5100)
	check(evHandled == true, "WS4: MarketScan.HandleEvent returns true for COMMODITY_PRICE_UPDATED")
	local paConfirm = cb.GetPrimaryAction()
	check(paConfirm.state == "awaiting_confirm" and paConfirm.enabled == true and paConfirm.wideConfirm == true,
		"WS4: GetPrimaryAction awaiting_confirm sets wideConfirm=true")
	check(dst.directBuy and dst.directBuy.verifiedTotal == 5100, "WS4: verifiedTotal preserved from arg2 (5100)")

	-- Expired quote blocks ConfirmDirectBuy
	mockQuoteRemaining = 0
	local expOk, expErr = cb.ConfirmDirectBuy()
	check(expOk == false and expErr == "quote_expired" and ch.GetOwner() == nil,
		"WS4: GetQuoteDurationRemaining()==0 aborts ConfirmDirectBuy and releases lease")
	mockQuoteRemaining = 25

	-- Price jump above 5% tolerance / cap rejects quote automatically
	check(cb.StartDirectBuy() == true, "WS4: restart commodity quote for jump test")
	local cancelBefore = ahCalls.cancel
	ns.MarketScan.HandleEvent("COMMODITY_PRICE_UPDATED", 1100, 5500) -- 5500 > floor(5000*1.05)=5250
	check(dst.directBuy == nil and ch.GetOwner() == nil and ahCalls.cancel == cancelBefore + 1,
		"WS4: price jump above 5% tolerance cancels quote and releases lease")

	-- COMMODITY_PRICE_UNAVAILABLE aborts cleanly
	check(cb.StartDirectBuy() == true, "WS4: restart commodity quote for unavailable test")
	local unavailHandled = ns.MarketScan.HandleEvent("COMMODITY_PRICE_UNAVAILABLE")
	check(unavailHandled == true and dst.directBuy == nil and ch.GetOwner() == nil,
		"WS4: COMMODITY_PRICE_UNAVAILABLE cancels quote and releases lease")

	-- Full 2-click commodity buy completion records exact verifiedTotal (5100c) and advances to item 2
	pendingTimers = {}
	check(cb.StartDirectBuy() == true, "WS4: start commodity quote for full confirm")
	ns.MarketScan.HandleEvent("COMMODITY_PRICE_UPDATED", 1020, 5100)
	local cOk = cb.ExecutePrimaryAction()
	check(cOk == true, "WS4: Click 2 ConfirmDirectBuy succeeds")
	local paConfirming = cb.GetPrimaryAction()
	check(paConfirming.state == "confirming" and paConfirming.enabled == false and paConfirming.wideConfirm == true,
		"WS4: GetPrimaryAction confirming state verified")
	check(#ahCalls.confirm == 1 and ahCalls.confirm[1].itemID == 61001 and ahCalls.confirm[1].qty == 5,
		"WS4: ConfirmCommoditiesPurchase called with (61001, 5)")
	-- Confirm hook did NOT overwrite verifiedTotal
	ns.MarketScan.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
	check(dst.spentCopper == 5100, "WS4: COMMODITY_PURCHASE_SUCCEEDED records exact verifiedTotal (5100c), got " .. tostring(dst.spentCopper))
	check(dst.items[1].status == "done" and dst.activeIndex == 2 and ch.GetOwner() == nil,
		"WS4: commodity purchase completes item 1, releases lease, and advances to item 2")

	-- 11e. Non-commodity 1-click buyout: unit cap, stack warning, self-hook no-lockout, AUCTION_HOUSE_PURCHASE_COMPLETED auto-advance
	-- First test over-cap block (unitBuyout = 60000 / 2 = 30000 > maxBuyUnit 25000)
	mockItemResults[61002] = {
		{ auctionID = 9001, buyoutAmount = 60000, quantity = 2, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 61002 })
	check(dst.items[2].liveKind == "item" and dst.items[2].overBuyCap == true,
		"WS4: item search flags overBuyCap when unitBuyout > maxBuyUnit")
	local capBlkOk, capBlkErr = cb.StartDirectBuy()
	check(capBlkOk == false and capBlkErr == "over_buy_cap",
		"WS4: overBuyCap blocks StartDirectBuy for non-commodity item")
	check(cb.GetPrimaryAction().action == "open_in_ah",
		"WS4: overBuyCap primary action falls back to Open in AH")

	-- Now provide valid listing: stack of 3x for 54000c (18000c ea <= 25000c cap, stack 3 > remaining 2 -> warning!)
	mockItemResults[61002] = {
		{ auctionID = 9000, buyoutAmount = 10000, quantity = 1, containsOwnerItem = true }, -- owner listing skipped
		{ auctionID = 9002, buyoutAmount = 54000, quantity = 3, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 61002 })
	check(dst.items[2].liveAuctionID == 9002 and dst.items[2].liveAuctionQty == 3 and dst.items[2].liveBuyout == 54000
		and dst.items[2].overbuyStackWarning == true and dst.items[2].overBuyCap == false,
		"WS4: item search skips owner listing, records liveAuctionQty=3 and overbuyStackWarning=true")
	local paItem = cb.GetPrimaryAction()
	check(paItem.state == "idle" and paItem.label == "Buy 3x (!)" and paItem.overbuyStackWarning == true,
		"WS4: GetPrimaryAction shows stack warning 'Buy 3x (!)', got " .. tostring(paItem.label))

	-- Legacy AH guard blocks direct buy
	_G.IsUsingLegacyAuctionClient = function() return true end
	local legOk, legErr = cb.StartDirectBuy()
	check(legOk == false and legErr == "legacy_ah", "WS4: IsUsingLegacyAuctionClient blocks StartDirectBuy")
	_G.IsUsingLegacyAuctionClient = function() return false end

	-- Click 1: non-commodity PlaceBid (self-initiated OnItemBidPlaced must NOT create pendingExternalBid!)
	pendingTimers = {}
	local bOk = cb.ExecutePrimaryAction()
	check(bOk == true, "WS4: 1-click non-commodity buyout succeeds")
	check(#ahCalls.bid == 1 and ahCalls.bid[1].auctionID == 9002 and ahCalls.bid[1].amount == 54000,
		"WS4: PlaceBid invoked with (9002, 54000)")
	check(dst.pendingExternalBid == nil, "WS4: self-initiated PlaceBid hook does not create pendingExternalBid lockout")
	local paBuying = cb.GetPrimaryAction()
	check(paBuying.state == "buying" and paBuying.enabled == false and paBuying.label == "Buying...",
		"WS4: GetPrimaryAction buying state verified")

	-- AUCTION_HOUSE_PURCHASE_COMPLETED completes item 2, adds 54000c, releases lease, and auto-advances to item 3
	local buyCompHandled = ns.MarketScan.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9002)
	check(buyCompHandled == true, "WS4: HandleEvent returns true for AUCTION_HOUSE_PURCHASE_COMPLETED")
	check(dst.spentCopper == 5100 + 54000, "WS4: item buyout adds exact 54000c to spentCopper")
	check(dst.items[2].status == "done" and dst.activeIndex == 3 and ch.GetOwner() == nil,
		"WS4: item buyout marks item 2 done, releases lease, and advances to item 3")

	-- 11f. Serial-guarded watchdog timeout releases wedged lease without cancelling newer serial
	mockCommResults[61003] = { { unitPrice = 500, quantity = 10 } }
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 61003)
	pendingTimers = {}
	check(cb.StartDirectBuy() == true, "WS4: start quote for watchdog test")
	local firstWatchdog = pendingTimers[#pendingTimers]
	check(firstWatchdog ~= nil and firstWatchdog.delay == 30, "WS4: 30s quote watchdog armed")
	-- Cancel & restart -> first watchdog becomes stale and must NOT cancel the new directBuy
	cb.CancelDirectBuy("user cancel")
	check(cb.StartDirectBuy() == true, "WS4: restart quote with new serial")
	firstWatchdog.fn()
	check(dst.directBuy ~= nil and ch.GetOwner() == "cart_buyer",
		"WS4: stale watchdog serial does not cancel active directBuy")
	-- Firing active watchdog cancels and releases lease
	flushTimers(30)
	check(dst.directBuy == nil and ch.GetOwner() == nil,
		"WS4: active 30s watchdog cancels wedged quote and releases AHChannel")

	-- 11g. SniperEngine WS4/WS2 guards: AHChannel mutual exclusion, qty==0 skip, 1.25x snapHist cap
	local SE = ns.SniperEngine
	check(SE ~= nil, "WS4: ns.SniperEngine loaded for cross-subsystem checks")
	SE.atAH = true
	-- Hold cart_buyer lease -> Sniper StartCommodityBuy must refuse with cart_buyer_busy
	ch.TryAcquire("cart_buyer", "commodity")
	local snBlk, snErr = SE.StartCommodityBuy({ idKey = "c:61003", itemID = 61003, buyQty = 1, totalCost = 500, mode = "gap" })
	check(snBlk == false and snErr == "cart_buyer_busy",
		"WS4: Sniper StartCommodityBuy blocked when cart_buyer holds AHChannel, got " .. tostring(snErr))
	ch.Release("cart_buyer")

	-- Hold sniper lease via SE.StartCommodityBuy -> CartBuyer StartDirectBuy must refuse
	local snStartOk = SE.StartCommodityBuy({ idKey = "c:61003", itemID = 61003, buyQty = 1, totalCost = 500, mode = "gap" })
	check(snStartOk == true and ch.GetOwner() == "sniper", "WS4: Sniper acquires 'sniper' AHChannel lease on purchase start")
	local cbBlk, cbBlkErr = cb.StartDirectBuy()
	check(cbBlk == false and tostring(cbBlkErr):find("sniper", 1, true) ~= nil,
		"WS4: CartBuyer StartDirectBuy blocked while sniper holds AHChannel")
	SE.CancelActivePurchase("test cleanup")
	check(ch.GetOwner() == nil, "WS4: Sniper CancelActivePurchase releases 'sniper' AHChannel lease")

	-- Sniper qty==0 skip + 1.25x snapHist anti-manipulation cap
	local origQuerySnap = ns.QueryLocalSnapshot
	local origSnapParsed = ns.snapshotParsed
	local origRegSaleFn = ns.Pricing and ns.Pricing.GetItemSnapshotRegionSale
	local origVendorFn = ns.GetVendorSellPrice
	local origConserv = ns.GetConservativeSaleUnitPrice
	local origDemandFn = ns.GetMultiSourceDemand

	local testEcon = "WS4-Test-Econ"
	local testSnap = {
		-- Unlisted 14d item (qty=0, even if minBuyout were non-zero): MUST be skipped by both Vendor & Gap scans!
		[62001] = { minBuyout = 100, marketValue = 50000, historical = 50000, qty = 0 },
		-- Listed item with inflated marketValue (50000) vs historical (10000) and no regSale -> capped at 12500!
		[62002] = { minBuyout = 2000, marketValue = 50000, historical = 10000, qty = 10 },
	}
	ns.snapshotParsed = { [testEcon] = { items = testSnap, meta = { updatedAt = 1760000000 } } }
	ns.QueryLocalSnapshot = function(id)
		local r = testSnap[id]
		return r and (r.minBuyout or r.marketValue) or nil, r
	end
	if ns.Pricing then ns.Pricing.GetItemSnapshotRegionSale = function() return nil end end
	ns.GetVendorSellPrice = function(id) return (id == 62001) and 50000 or 10 end
	ns.GetConservativeSaleUnitPrice = nil
	ns.GetMultiSourceDemand = function() return { effectiveDailySold = 20, dailySold = 20, demandSource = "velocity", confidence = 2 } end

	local refP, refSrc = SE.GetReferencePrice(62002, testEcon)
	check(refP == 12500 and refSrc == "snapshot_hist_cap",
		"WS4: GetReferencePrice caps snapMV at 1.25 * snapHist when regSale==nil (expected 12500/snapshot_hist_cap, got "
		.. tostring(refP) .. "/" .. tostring(refSrc) .. ")")

	SE.ClearVendorDeals()
	SE.ScanSnapshotForVendorDeals(testEcon, { minProfitCopper = 100 })
	check(SE.vendorDealsByKey["vendor:62001"] == nil,
		"WS4: ScanSnapshotForVendorDeals skips unlisted snapshot row with qty==0")

	local sl = SE.BuildGapShortlist({ econ = testEcon, minDailySales = 1, minProfitCopper = 100, minQuality = 0 })
	local foundUnlisted = false
	for _, entry in ipairs(sl) do
		if entry.itemID == 62001 then foundUnlisted = true end
	end
	check(not foundUnlisted, "WS4: BuildGapShortlist skips unlisted snapshot row with qty==0")

	-- Restore WS4 mocks cleanly
	ns.QueryLocalSnapshot = origQuerySnap
	ns.snapshotParsed = origSnapParsed
	if ns.Pricing then ns.Pricing.GetItemSnapshotRegionSale = origRegSaleFn end
	ns.GetVendorSellPrice = origVendorFn
	ns.GetConservativeSaleUnitPrice = origConserv
	ns.GetMultiSourceDemand = origDemandFn
	ch.Reset()
	app.exitAHBuyingMode(false)
	app.searchAH = origSearchAH2
	_G.C_AuctionHouse = origCAH
	_G.GetMoney = origMoney
	_G.IsUsingLegacyAuctionClient = origLegacy
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
end
runWS4Tests()

---------------------------------------------------------------------------------------------------
-- 12. WS4 Review Regressions (Majors #1-#4 from review_ws1_ws4.md)
---------------------------------------------------------------------------------------------------
local function runWS4ReviewRegressions()
	local ch = ns.AHChannel
	local SE = ns.SniperEngine
	local origCAH = _G.C_AuctionHouse
	local origMoney = _G.GetMoney
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origLegacy = _G.IsUsingLegacyAuctionClient
	local origSearchAH3 = app.searchAH
	local origSearchBar = _G.AuctionHouseFrame and _G.AuctionHouseFrame.SearchBar

	local timers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			timers[#timers + 1] = { delay = delay, fn = fn }
		end
	end

	local mockThrottled = true
	local mockItems = {}
	_G.GetMoney = function() return 1000000 end
	_G.IsUsingLegacyAuctionClient = function() return false end
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return mockThrottled end,
		GetQuoteDurationRemaining = function() return 25 end,
		StartCommoditiesPurchase = function() return true end,
		ConfirmCommoditiesPurchase = function(id, qty)
			cb.OnCommodityPurchaseConfirmed(id, qty)
			return true
		end,
		CancelCommoditiesPurchase = function() end,
		PlaceBid = function() return true end,
		GetNumItemSearchResults = function(key)
			local id = type(key) == "table" and key.itemID or nil
			return id and mockItems[id] and #mockItems[id] or 0
		end,
		GetItemSearchResultInfo = function(key, i)
			local id = type(key) == "table" and key.itemID or nil
			return id and mockItems[id] and mockItems[id][i] or nil
		end,
	}

	local searchCalls = 0
	app.searchAH = function() searchCalls = searchCalls + 1; return true end
	ch.Reset()
	_G.AuctionHouseFrame:Show()

	-- Load 2 items: item 1 non-commodity (63001, liveAuctionID=111, liveBuyout=5000), item 2 commodity (63002)
	app.sendShoppingRowsToBuyer({
		{ name = "Relic Sword", itemID = 63001, qty = 1, ahUnitPrice = 5000 },
		{ name = "Peacebloom", itemID = 63002, qty = 5, ahUnitPrice = 200 },
	}, "WS4 Regressions")
	mockItems[63001] = {
		{ auctionID = 111, buyoutAmount = 5000, quantity = 1, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 63001 })
	local st = cb.GetState()
	check(st.items[1].liveAuctionID == 111 and st.items[1].liveBuyout == 5000,
		"WS4-R: item 1 seeded with liveAuctionID=111, liveBuyout=5000")

	-- MAJOR #1: Unrelated auctionID (999) must NOT bind to cart item (111) or complete it
	cb.OnItemBidPlaced(999, 5000)
	check(st.pendingExternalBid == nil and cb.IsPurchaseInFlight() == false,
		"WS4-R1: unmatched auctionID 999 does not set pendingExternalBid")
	local handledUnrelated = ns.MarketScan.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 999)
	check(handledUnrelated == false and st.items[1].remaining == 1 and st.items[1].status ~= "done",
		"WS4-R1: AUCTION_HOUSE_PURCHASE_COMPLETED(999) never completes cart item 111")

	-- MAJOR #2a: Ordinary below-buyout bid (2500 < 5000) must NOT set pendingExternalBid
	cb.OnItemBidPlaced(111, 2500)
	check(st.pendingExternalBid == nil and cb.IsPurchaseInFlight() == false,
		"WS4-R2: below-buyout bid (2500 vs 5000) ignored by OnItemBidPlaced")

	-- MAJOR #2b: Exact buyout bid sets pendingExternalBid + 15s serial watchdog
	timers = {}
	cb.OnItemBidPlaced(111, 5000)
	check(st.pendingExternalBid ~= nil and st.pendingExternalBid.auctionID == 111 and cb.IsPurchaseInFlight() == true,
		"WS4-R2: matching buyout bid sets pendingExternalBid")
	check(#timers == 1 and timers[1].delay == 15, "WS4-R2: 15s expiration watchdog armed on pendingExternalBid")
	local firstExtTimer = timers[1]
	-- CancelDirectBuy clears pendingExternalBid and bumps serial so stale timer is harmless
	cb.CancelDirectBuy("test cancel")
	check(st.pendingExternalBid == nil and cb.IsPurchaseInFlight() == false,
		"WS4-R2: CancelDirectBuy clears pendingExternalBid")

	-- Re-arm, test stale watchdog does not clear newer pendingExternalBid, then active watchdog expires it
	timers = {}
	cb.OnItemBidPlaced(111, 5000)
	firstExtTimer.fn()
	check(st.pendingExternalBid ~= nil, "WS4-R2: stale watchdog serial does not clear newer pendingExternalBid")
	timers[1].fn()
	check(st.pendingExternalBid == nil and cb.IsPurchaseInFlight() == false,
		"WS4-R2: active 15s watchdog expires pendingExternalBid cleanly")

	-- AUCTION_HOUSE_CLOSED clears pendingExternalBid
	cb.OnItemBidPlaced(111, 5000)
	check(st.pendingExternalBid ~= nil, "WS4-R2: pendingExternalBid set before AH close")
	_G.AuctionHouseFrame:Hide()
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_CLOSED")
	check(st.pendingExternalBid == nil and cb.IsPurchaseInFlight() == false,
		"WS4-R2: AUCTION_HOUSE_CLOSED clears pendingExternalBid")

	-- MarkBought clears pendingExternalBid
	_G.AuctionHouseFrame:Show()
	cb.OpenInAH(1)
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 63001 })
	cb.OnItemBidPlaced(111, 5000)
	check(st.pendingExternalBid ~= nil, "WS4-R2: pendingExternalBid set before MarkBought")
	cb.MarkBought(1)
	check(st.pendingExternalBid == nil and cb.IsPurchaseInFlight() == false,
		"WS4-R2: MarkBought clears pendingExternalBid")

	-- MAJOR #3: OnCommodityPurchaseConfirmed ignores confirmations while Sniper holds AHChannel
	-- CartBuyer is now active on item 2 (itemID 63002, qty 5)
	check(st.active == true and st.items[2].itemID == 63002 and st.items[2].remaining == 5,
		"WS4-R3: CartBuyer active on item 2 (63002)")
	SE.atAH = true
	local snDeal = { idKey = "c:63002", itemID = 63002, itemName = "Peacebloom", buyQty = 5, totalCost = 1000, relistPrice = 10000, estProfit = 46500, mode = "gap", status = "ready" }
	local sOk = SE.StartCommodityBuy(snDeal)
	check(sOk == true and ch.GetOwner() == "sniper", "WS4-R3: Sniper acquired 'sniper' lease for commodity buy")
	SE.OnEvent("COMMODITY_PRICE_UPDATED", 200, 1000)
	local scOk = SE.ConfirmCommodityBuy(snDeal)
	check(scOk == true, "WS4-R3: Sniper ConfirmCommodityBuy succeeded")
	-- Host ConfirmCommoditiesPurchase hook fired cb.OnCommodityPurchaseConfirmed(63002, 5) synchronously;
	-- CartBuyer MUST have ignored it so pendingExternal stays nil!
	check(st.pendingExternal == nil, "WS4-R3: OnCommodityPurchaseConfirmed ignored while sniper owns AHChannel")
	SE.OnEvent("COMMODITY_PURCHASE_SUCCEEDED")
	check(SE.GetPurchaseState() == nil and snDeal.status == "bought" and ch.GetOwner() == nil,
		"WS4-R3: Sniper completed its own COMMODITY_PURCHASE_SUCCEEDED cleanly")
	check(st.items[2].bought == 0 and st.items[2].remaining == 5,
		"WS4-R3: CartBuyer item 2 untouched by Sniper commodity purchase")

	-- MAJOR #4a: OpenInAH rejected with "ah_busy" when another subsystem holds AHChannel
	ch.TryAcquire("ah_sell", { kind = "sell_search", preemptScan = true })
	local callsBeforeBusy = searchCalls
	local openOk, openErr = cb.OpenInAH(2)
	check(openOk == false and openErr == "ah_busy" and searchCalls == callsBeforeBusy,
		"WS4-R4: OpenInAH rejects with 'ah_busy' when ah_sell owns AHChannel")
	ch.Release("ah_sell")

	-- MAJOR #4b: sendWantedWhenReady re-checks IsBusy("cart_buyer") before deferred StartSearch dispatch
	app.searchAH = origSearchAH3
	local startSearchCount = 0
	local mockBar = {
		SetSearchText = function() end,
		StartSearch = function() startSearchCount = startSearchCount + 1 end,
	}
	_G.AuctionHouseFrame.SearchBar = mockBar
	mockThrottled = false
	app.searchAH("Peacebloom", 5, 2447)
	check(startSearchCount == 0 and app.wanted and app.wanted.pendingBar == mockBar,
		"WS4-R4: throttled searchAH defers StartSearch via pendingBar")
	-- Another subsystem acquires AHChannel before throttle becomes ready
	ch.TryAcquire("ah_undercut", { kind = "undercut", preemptScan = true })
	mockThrottled = true
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
	check(startSearchCount == 0,
		"WS4-R4: deferred sendWantedWhenReady aborts StartSearch when AHChannel is busy")
	ch.Release("ah_undercut")

	-- Once channel is free, deferred search dispatches cleanly on throttle ready
	mockThrottled = false
	app.searchAH("Peacebloom", 5, 2447)
	mockThrottled = true
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
	check(startSearchCount == 1,
		"WS4-R4: deferred sendWantedWhenReady dispatches StartSearch when AHChannel is idle")

	-- MAJOR #5 (re-review): Cross-cart externalBidSerial watchdog isolation across resetAllStages
	app.searchAH = function() return true end
	timers = {}
	app.sendShoppingRowsToBuyer({
		{ name = "Relic Sword", itemID = 63001, qty = 1, ahUnitPrice = 5000 },
	}, "Cart 1")
	mockItems[63001] = {
		{ auctionID = 211, buyoutAmount = 5000, quantity = 1, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 63001 })
	cb.OnItemBidPlaced(211, 5000)
	check(#timers == 1 and timers[1].delay == 15, "WS4-R5: Cart 1 manual buyout armed 15s watchdog")
	local cart1Watchdog = timers[1]

	-- Load Cart 2 before Cart 1's watchdog fires, and start manual buyout on Cart 2
	timers = {}
	app.sendShoppingRowsToBuyer({
		{ name = "Arcane Staff", itemID = 63003, qty = 1, ahUnitPrice = 9000 },
	}, "Cart 2")
	mockItems[63003] = {
		{ auctionID = 222, buyoutAmount = 9000, quantity = 1, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 63003 })
	cb.OnItemBidPlaced(222, 9000)
	local st2 = cb.GetState()
	check(st2.pendingExternalBid ~= nil and st2.pendingExternalBid.auctionID == 222,
		"WS4-R5: Cart 2 manual buyout staged pendingExternalBid for auction 222")

	-- Fire Cart 1's stale watchdog: Cart 2's pendingExternalBid MUST survive and complete normally!
	cart1Watchdog.fn()
	check(st2.pendingExternalBid ~= nil and st2.pendingExternalBid.auctionID == 222,
		"WS4-R5: Cart 1 watchdog does not clear Cart 2 pendingExternalBid after resetAllStages")
	local comp2 = ns.MarketScan.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 222)
	check(comp2 == true and st2.items[1].status == "done" and st2.spentCopper == 9000,
		"WS4-R5: Cart 2 manual buyout completes normally after Cart 1 watchdog fired")

	-- Cleanup
	ch.Reset()
	app.exitAHBuyingMode(false)
	app.searchAH = origSearchAH3
	if _G.AuctionHouseFrame then _G.AuctionHouseFrame.SearchBar = origSearchBar end
	_G.C_AuctionHouse = origCAH
	_G.GetMoney = origMoney
	_G.IsUsingLegacyAuctionClient = origLegacy
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
end
runWS4ReviewRegressions()

local function runVendorRecognitionRegressions()
	local of = app.orderFlow
	local origMF = _G.MerchantFrame
	local origAHF = _G.AuctionHouseFrame
	local origUnitName = _G.UnitName
	local origEnum = _G.Enum
	local origGetMNum, origGetMID, origGetMLink, origGetMInfo, origGetMMax, origBuyM =
		_G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemLink, _G.GetMerchantItemInfo, _G.GetMerchantItemMaxStack, _G.BuyMerchantItem
	local origCMerchant = _G.C_MerchantFrame
	local origMoney = _G.GetMoney
	local origCapture = ns.CaptureMerchantVendorPrices
	local origGetBag = app.getBagCountByID
	local origCContVR = _G.C_Container
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After

	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and 8 or 0 end,
		GetContainerNumFreeSlots = function(b) return b == 0 and 8 or 0, 0 end,
		GetContainerItemInfo = function() return nil end,
	}

	if _G.C_Timer then _G.C_Timer.After = function(_, fn) fn() end end
	local vMF = CreateFrame("Frame", "MockRegressMerchant", UIParent); vMF:Hide()
	_G.MerchantFrame = vMF
	if _G.AuctionHouseFrame then _G.AuctionHouseFrame:Hide() end
	_G.UnitName = function(unit)
		if unit == "npc" then return "Mani Winterhoof" end
		return origUnitName and origUnitName(unit) or "TestPlayer"
	end
	_G.GetMoney = function() return 500000 end

	local bags = { [4711] = 0 }
	app.getBagCountByID = function(id) return bags[id] or 0 end

	local buyCalls = {}
	_G.GetMerchantNumItems = function() return 1 end
	_G.GetMerchantItemID = function() return nil end
	_G.GetMerchantItemLink = function() return nil end
	_G.GetMerchantItemInfo = nil
	_G.C_MerchantFrame = {
		GetItemInfo = function(slot)
			if slot == 1 then
				return {
					itemID = 4711,
					name = "Leaded Vial",
					price = 162,
					stackCount = 5,
					numAvailable = -1,
					isPurchasable = true,
					hasExtendedCost = false,
				}
			end
		end,
	}
	_G.GetMerchantItemMaxStack = function() return 20 end
	_G.BuyMerchantItem = function(slot, qty)
		buyCalls[#buyCalls + 1] = { slot = slot, qty = qty }
		bags[4711] = (bags[4711] or 0) + qty
	end

	-- 1) CaptureMerchantVendorPrices throwing on MERCHANT_SHOW while modal is hidden still tracks vendor;
	--    opening OrderFlow on "ah" then switching to "2. Vendor" recognizes open vendor, renders Spotlight,
	--    reconciles manual bag purchases, and buys bundled Leaded Vial with qty=20 (4x5).
	ns.CaptureMerchantVendorPrices = function() error("simulated vendor capture failure") end
	modal:Hide()
	vMF:Show()
	fireEvent("MERCHANT_SHOW")
	check(of.GetState().env.atVendor == true and of.GetState().env.vendorName == "Mani Winterhoof",
		"VR-1: MERCHANT_SHOW sets atVendor even when modal is hidden and CaptureMerchantVendorPrices errors")

	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "vr1", name = "Stonescale Oil", itemID = 13423, spellID = 17559, prof = "alchemy", qty = 6,
			reagents = { { itemID = 13422, name = "Stonescale Eel", qty = 1 }, { itemID = 4711, name = "Leaded Vial", qty = 1 } } },
		{ indent = 1, mainGroupKey = "vr1", name = "Stonescale Eel", itemID = 13422, qty = 473, ahUnitPrice = 500 },
		{ indent = 1, mainGroupKey = "vr1", name = "Leaded Vial", itemID = 4711, qty = 496, isVendor = true, vendorUnitPrice = 32 },
	}, {
		title = "Vendor Recognition Test",
		ownershipProvider = function(id) return { bags = bags[id] or 0, bank = 0, mail = 0, alts = {} } end,
	})
	app.enterOrderFlowMode("ah")
	modal.stageBtns.vendor:Click("LeftButton")
	check(of.GetActiveStage() == "vendor", "VR-1b: clicking stageBtns.vendor switches to vendor")
	check(not modal.waitingBanner:IsShown() and modal.spotlightCard:IsShown(),
		"VR-1c: open vendor hides waiting plaque and shows Spotlight")
	check((modal.hdrSubFs:GetText() or ""):find("MANI WINTERHOOF", 1, true) ~= nil,
		"VR-1d: header shows DOCKED TO VENDOR - MANI WINTERHOOF")
	check(modal.buyBtn:IsEnabled(), "VR-1e: Buy from Vendor button enabled when vendor stocked via C_MerchantFrame.GetItemInfo")

	-- Manual buy of 2x5 Leaded Vial while open reconciles via BAG_UPDATE_DELAYED
	bags[4711] = 10
	fireEvent("BAG_UPDATE_DELAYED")
	local vItem = of.GetState().stages.vendor.items[1]
	check(vItem.bought == 10 and vItem.remaining == 486,
		"VR-1f: manual vendor purchase reconciles via BAG_UPDATE_DELAYED (10/496)")

	-- Click Buy from Vendor on bundled 5-pack item -> passes 20 individual units (maxStack=20), NOT 4 packs
	modal.buyBtn:Click("LeftButton")
	check(#buyCalls == 1 and buyCalls[1].slot == 1 and buyCalls[1].qty == 20,
		"VR-1g: BuyVendorItem passes individual unit count (20) to BuyMerchantItem for 5-pack Leaded Vial (got calls="
		.. tostring(#buyCalls) .. " qty=" .. tostring(buyCalls[1] and buyCalls[1].qty) .. " notice=" .. tostring(of.GetState().notice) .. ")")
	fireEvent("BAG_UPDATE_DELAYED")
	check(vItem.bought == 30 and vItem.remaining == 466,
		"VR-1h: BAG_UPDATE_DELAYED reconciles bundled purchase (30/496)")

	-- 2) PLAYER_INTERACTION_MANAGER_FRAME_SHOW / HIDE opens & closes vendor without MERCHNAT_SHOW/CLOSED
	vMF:Hide()
	fireEvent("MERCHANT_CLOSED")
	check(of.GetState().env.atVendor == false and modal.waitingBanner:IsShown(),
		"VR-2a: MERCHANT_CLOSED returns strip to waiting state")
	_G.Enum = { PlayerInteractionType = { Merchant = 5, Banker = 8, CharacterBanker = 8, MailInfo = 17 } }
	vMF:Show()
	fireEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 5)
	check(of.GetState().env.atVendor == true and not modal.waitingBanner:IsShown() and modal.spotlightCard:IsShown(),
		"VR-2b: PLAYER_INTERACTION_MANAGER_FRAME_SHOW(Merchant) opens vendor recognition")
	vMF:Hide()
	fireEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
	check(of.GetState().env.atVendor == false and modal.waitingBanner:IsShown(),
		"VR-2c: PLAYER_INTERACTION_MANAGER_FRAME_HIDE(Merchant) closes vendor recognition")

	-- 3) Live MerchantFrame:IsShown() without ANY event fired is still detected on BuyVendorItem & Render
	local silentMF = CreateFrame("Frame", "MockSilentMerchant", UIParent)
	_G.MerchantFrame = silentMF
	silentMF:Show()
	check(modal.waitingBanner:IsShown(), "Pre-sync banner check before render")
	modal.Render()
	check(of.GetState().env.atVendor == true and not modal.waitingBanner:IsShown() and modal.spotlightCard:IsShown(),
		"VR-3a: Render SyncLiveEnvironment detects open MerchantFrame without events")
	buyCalls = {}
	local okSilentBuy = of.BuyVendorItem(1)
	check(okSilentBuy == true and #buyCalls == 1 and buyCalls[1].qty == 20,
		"VR-3b: BuyVendorItem succeeds when MerchantFrame is open without prior event")

	-- 4) sendShoppingRowsToBuyer while standing at open vendor (AH closed) opens directly to Stage 2 vendor
	ns.CaptureMerchantVendorPrices = origCapture
	app.enterOrderFlowMode("ah")
	app.exitAHBuyingMode(false)
	app.sendShoppingRowsToBuyer({
		{ name = "Stonescale Eel", itemID = 13422, qty = 10, ahUnitPrice = 500 },
		{ name = "Leaded Vial", itemID = 4711, qty = 20, isVendor = true, vendorUnitPrice = 32 },
	}, "At Vendor Cart")
	check(of.GetActiveStage() == "vendor" and modal:IsShown() and modal.spotlightCard:IsShown(),
		"VR-4: sendShoppingRowsToBuyer at open vendor lands directly on Stage 2 vendor Spotlight")

	-- Cleanup
	silentMF:Hide()
	fireEvent("MERCHANT_CLOSED")
	app.exitAHBuyingMode(false)
	_G.MerchantFrame = origMF
	_G.AuctionHouseFrame = origAHF
	_G.UnitName = origUnitName
	_G.Enum = origEnum
	_G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemLink, _G.GetMerchantItemInfo, _G.GetMerchantItemMaxStack, _G.BuyMerchantItem =
		origGetMNum, origGetMID, origGetMLink, origGetMInfo, origGetMMax, origBuyM
	_G.C_MerchantFrame = origCMerchant
	_G.GetMoney = origMoney
	ns.CaptureMerchantVendorPrices = origCapture
	app.getBagCountByID = origGetBag
	_G.C_Container = origCContVR
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
end
runVendorRecognitionRegressions()

local function runReloadPersistenceRegressions()
	local savedQueue = MerchantMasterDB.craftOrderQueue
	local savedRows = app.rawUnifiedShoppingRows
	local savedActiveRows = app.activeShoppingRows
	local savedSpentAH

	MerchantMasterDB.craftOrderQueue = {
		{ idx = 1, spellID = 7257, outputItemID = 6049, qty = 3 },
	}
	local sig1 = app.getOrderFlowCartSignature()
	check(type(sig1) == "string" and sig1:find("cq:", 1, true) ~= nil,
		"getOrderFlowCartSignature encodes queued craft orders deterministically")

	local persistRows = {
		{ isMainRow = true, mainGroupKey = "rp1", name = "Fire Protection Potion", itemID = 6049, spellID = 7257, prof = "alchemy", qty = 3, sourceKind = "craft_order", sourceLabel = "Crafting Order",
			reagents = { { itemID = 4402, name = "Small Flame Sac", qty = 1 }, { itemID = 3372, name = "Leaded Vial", qty = 1 } } },
		{ indent = 1, mainGroupKey = "rp1", name = "Small Flame Sac", itemID = 4402, qty = 3, ahUnitPrice = 400 },
		{ indent = 1, mainGroupKey = "rp1", name = "Firefin Snapper", itemID = 6359, qty = 0, ownedUsed = 4 },
		{ indent = 1, mainGroupKey = "rp1", name = "Leaded Vial", itemID = 3372, qty = 3, isVendor = true, vendorUnitPrice = 40 },
	}
	of.LoadFromShoppingRows(persistRows, {
		title = "Reload Progress Cart",
		cartSig = sig1,
		ownershipProvider = function(id)
			if id == 6359 then return { bags = 0, mail = 4, bank = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	local ahSt = of.GetState().stages.ah
	ahSt.items[1].bought = 2
	ahSt.items[1].remaining = 1
	ahSt.spentCopper = 800
	savedSpentAH = ahSt.spentCopper
	local colSt = of.GetState().stages.collect
	colSt.items[1].collected = 3
	colSt.items[1].remaining = 1
	local venSt = of.GetState().stages.vendor
	venSt.items[1].bought = 1
	venSt.items[1].remaining = 2
	venSt.spentCopper = 40
	local crSt = of.GetState().stages.craft
	crSt.tasks[1].completedCrafts = 1
	crSt.tasks[1].remainingCrafts = 2
	of.SetActiveStage("craft")

	local blob = MerchantMasterDB.orderFlowState
	check(type(blob) == "table" and blob.cartSig == sig1 and blob.activeStage == "craft",
		"SaveState persists OrderFlow snapshot into MerchantMasterDB.orderFlowState")
	check(blob.stages.ah.items[1].bought == 2 and blob.stages.collect.items[1].collected == 3
		and blob.stages.vendor.items[1].bought == 1 and blob.stages.craft.tasks[1].completedCrafts == 1,
		"Serialized snapshot stores partial counters across ALL 4 stages (AH/Collect/Vendor/Craft)")

	-- Simulate fresh /reload Lua VM: wipe in-memory state via ClearSavedState, re-inject saved SavedVariables, call RestoreState()
	local diskSnapshot = blob
	of.ClearSavedState()
	check(not of.HasAnyItems() and MerchantMasterDB.orderFlowState == nil,
		"ClearSavedState clears both memory and MerchantMasterDB.orderFlowState")
	MerchantMasterDB.orderFlowState = diskSnapshot
	local restoredOk = of.RestoreState()
	check(restoredOk == true and of.HasActiveSessionForSig(sig1) == true and of.GetActiveStage() == "craft",
		"RestoreState recovers session & cartSig after simulated /reload")
	local rSt = of.GetState()
	check(rSt.stages.ah.items[1].bought == 2 and rSt.stages.ah.items[1].remaining == 1 and rSt.stages.ah.spentCopper == savedSpentAH,
		"Restored Stage 1 AH preserves bought=2, remaining=1, and spentCopper")
	check(rSt.stages.collect.items[1].collected == 3 and rSt.stages.collect.items[1].remaining == 1,
		"Restored Stage 2 Collect preserves collected=3 and remaining=1")
	check(rSt.stages.vendor.items[1].bought == 1 and rSt.stages.vendor.items[1].remaining == 2 and rSt.stages.vendor.spentCopper == 40,
		"Restored Stage 3 Vendor preserves bought=1, remaining=2, and spentCopper")
	check(rSt.stages.craft.tasks[1].completedCrafts == 1 and rSt.stages.craft.tasks[1].remainingCrafts == 2,
		"Restored Stage 4 Craft preserves completedCrafts=1 and remainingCrafts=2")

	-- Re-opening via sendShoppingRowsToBuyer when cart signature matches reuses restored progress instead of resetting!
	app.sendShoppingRowsToBuyer(persistRows, "Reload Progress Cart")
	local afterSendSt = of.GetState()
	check(afterSendSt.stages.ah.items[1].bought == 2 and afterSendSt.stages.craft.tasks[1].completedCrafts == 1,
		"Re-opening Send to AH / Task List after /reload keeps all stage counters intact")
	app.exitAHBuyingMode(false)

	-- Changing cart order (sig2 ~= sig1) rebuilds with preserveProgress=true so partial progress carries over cleanly
	MerchantMasterDB.craftOrderQueue[1].qty = 4
	local sig2 = app.getOrderFlowCartSignature()
	check(sig2 ~= sig1, "Changing craft queue changes getOrderFlowCartSignature")
	persistRows[1].qty = 4
	persistRows[2].qty = 4
	app.sendShoppingRowsToBuyer(persistRows, "Expanded Cart")
	local afterGrowSt = of.GetState()
	check(afterGrowSt.stages.ah.items[1].needed == 4 and afterGrowSt.stages.ah.items[1].bought == 2
		and afterGrowSt.stages.craft.tasks[1].neededCrafts == 4 and afterGrowSt.stages.craft.tasks[1].completedCrafts == 1,
		"Expanding cart preserves existing bought/completedCrafts counters while updating needed totals")
	cb.MarkBought(1)
	check(MerchantMasterDB.orderFlowState and MerchantMasterDB.orderFlowState.stages.ah.items[1].status == "done",
		"cb.MarkBought(1) automatically persists status='done' to MerchantMasterDB.orderFlowState")
	app.exitAHBuyingMode(false)

	-- Empty Cart clears persisted orderFlowState
	app.clearUnifiedShoppingList()
	check(MerchantMasterDB.orderFlowState == nil and not of.HasAnyItems(),
		"clearUnifiedShoppingList clears MerchantMasterDB.orderFlowState and in-memory OrderFlow")

	MerchantMasterDB.craftOrderQueue = savedQueue
	app.rawUnifiedShoppingRows = savedRows
	app.activeShoppingRows = savedActiveRows
end
runReloadPersistenceRegressions()

-- 15. Stage 5 Sell (100% Auctionator-Parity AH Selling + Bag Grid + Vendor Channel)
local function runStage5AuctionatorParityTests()
	local of = app.orderFlow
	local origAH = _G.C_AuctionHouse
	local origCCont = _G.C_Container
	local origAHF = _G.AuctionHouseFrame
	local origMF = _G.MerchantFrame
	local origIL = _G.ItemLocation
	local origGetTime = _G.GetTime
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origGetItemInfo = _G.GetItemInfo
	local origCItem = _G.C_Item
	local origSetOverrideClick = _G.SetOverrideBindingClick
	local origClearOverride = _G.ClearOverrideBindings
	local origInCombat = _G.InCombatLockdown
	local origShiftDown = _G.IsShiftKeyDown
	local origGetMoney = _G.GetMoney

	-- 0. Zero legacy symbols / Bindings.xml removed
	local legLo, legHi = "dr" .. "ip", "Dr" .. "ip"
	check(_G.BINDING_HEADER_MERCHANTMASTER == nil and _G["MerchantMaster" .. legHi .. "PostFromKey"] == nil,
		"Zero legacy keybind globals remain after removal")
	check(of.SetSellMode == nil and of["Start" .. legHi] == nil and of["Tick" .. legHi] == nil and of["Get" .. legHi .. "DueItems"] == nil
		and of["Set" .. legHi .. "ItemConfig"] == nil and of["SetAll" .. legHi .. "Enabled"] == nil and of["PostNextDue" .. legHi] == nil,
		"Zero legacy scheduling APIs remain on OrderFlow")
	check(modal.sellModeStdBtn == nil and modal["sellMode" .. legHi .. "Btn"] == nil and modal["sell" .. legHi .. "Bar"] == nil
		and modal[legLo .. "TickFrame"] == nil and modal[legLo .. "WheelBtn"] == nil,
		"Zero legacy mode/panel widgets remain on cartBuyerModal")
	check(modal.buyBtn and modal.buyBtn.GetName and modal.buyBtn:GetName() == "MerchantMasterTaskActionBtn",
		"Task Strip primary button renamed to MerchantMasterTaskActionBtn")
	local tab = ns.AHSellTab
	check(tab ~= nil, "ns.AHSellTab module loaded")
	tab.EnsureAttached()
	check(tab.postBtn and tab.postBtn.GetName and tab.postBtn:GetName() == "MerchantMasterSellPostBtn",
		"MM Sell primary Post button owns global name MerchantMasterSellPostBtn")
	check(modal.stageBtns.sell == nil and modal.sellForm == nil and modal.sellBagPane == nil,
		"Task Strip has 4 stages with no inline Stage 5 Sell widgets")
	local fBind = io.open("../Bindings.xml", "r")
	if fBind then fBind:close() end
	check(fBind == nil, "Bindings.xml has been deleted from addon root")

	local mockNow = 5000
	local scheduledTimers = {}
	_G.GetTime = function() return mockNow end
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			if not delay or delay <= 0 then
				fn()
			else
				scheduledTimers[#scheduledTimers + 1] = { at = mockNow + delay, fn = fn, fired = false }
			end
		end
	end
	local function advanceTimers(sec)
		mockNow = mockNow + sec
		for _, t in ipairs(scheduledTimers) do
			if not t.fired and mockNow >= t.at then
				t.fired = true
				t.fn()
			end
		end
	end

	local mockMoney = 5000000
	_G.GetMoney = function() return mockMoney end
	local mockShift = false
	_G.IsShiftKeyDown = function() return mockShift end
	local mockInCombat = false
	_G.InCombatLockdown = function() return mockInCombat end
	local overrideBindCalls = {}
	local clearOverrideCalls = 0
	_G.SetOverrideBindingClick = function(owner, prio, key, btnName, mouseBtn)
		overrideBindCalls[#overrideBindCalls + 1] = { owner = owner, prio = prio, key = key, btn = btnName, mouse = mouseBtn }
	end
	_G.ClearOverrideBindings = function(owner)
		clearOverrideCalls = clearOverrideCalls + 1
	end

	local itemMetaMap = {
		[81001] = { name = "Daily Potion A", quality = 1, itemLevel = 35, maxStack = 20, sellPrice = 200, classID = 0, isReagent = false },
		[81002] = { name = "Daily Elixir B", quality = 2, itemLevel = 40, maxStack = 20, sellPrice = 300, classID = 0, isReagent = false },
		[81003] = { name = "Vendor Craft C", quality = 1, itemLevel = 20, maxStack = 20, sellPrice = 500, classID = 7, isReagent = true },
		[81004] = { name = "Bag Herb D", quality = 1, itemLevel = 15, maxStack = 20, sellPrice = 50, classID = 7, isReagent = true },
		[81005] = { name = "Tempered Blade", quality = 3, itemLevel = 58, maxStack = 1, sellPrice = 4000, classID = 2, isReagent = false },
		[81008] = { name = "Runed Ring", quality = 3, itemLevel = 52, maxStack = 1, sellPrice = 1500, classID = 4, isReagent = false },
		[81009] = { name = "Silver Dagger", quality = 2, itemLevel = 44, maxStack = 1, sellPrice = 1000, classID = 2, isReagent = false },
		[81010] = { name = "Caged Whelp", quality = 3, itemLevel = 1, maxStack = 1, sellPrice = 0, classID = 17, isReagent = false },
	}
	local mockDoesExist = true
	_G.GetItemInfo = function(idOrLink)
		local id = tonumber(idOrLink)
		if not id and type(idOrLink) == "string" then
			id = tonumber(idOrLink:match("item:(%d+)"))
		end
		local m = id and itemMetaMap[id] or nil
		if m then
			local lnk = (type(idOrLink) == "string" and idOrLink:find("|H", 1, true)) and idOrLink
				or ("|cffffffff|Hitem:" .. tostring(id) .. "::::::::60:::::::|h[" .. m.name .. "]|h|r")
			return m.name, lnk, m.quality, m.itemLevel, 1, "Misc", "Misc", m.maxStack, "", 134400, m.sellPrice, m.classID, 0, 0, 0, nil, m.isReagent
		end
		if origGetItemInfo then return origGetItemInfo(idOrLink) end
		return nil
	end
	_G.C_Item = {
		GetItemInfo = _G.GetItemInfo,
		GetDetailedItemLevelInfo = function(idOrLink)
			local id = tonumber(idOrLink) or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
			return (id and itemMetaMap[id] and itemMetaMap[id].itemLevel) or nil
		end,
		DoesItemExist = function() return mockDoesExist end,
		IsBound = function() return false end,
		GetItemIconByID = function() return 134400 end,
	}

	local bagState = {
		[0] = {
			[1] = { itemID = 81001, stackCount = 5, isLocked = false, isBound = false },
			[2] = { itemID = 81002, stackCount = 6, isLocked = false, isBound = false },
			[3] = { itemID = 81003, stackCount = 4, isLocked = false, isBound = false },
		},
	}
	local function markBagsDirty()
		app.bagsDirty = true
		app.bagCountsDirty = true
		app.cachedBagCountsByID = nil
		if ns.AHSellTab and type(ns.AHSellTab.MarkBagsDirty) == "function" then
			ns.AHSellTab.MarkBagsDirty()
		end
	end
	markBagsDirty()

	local vendorUseCalls = {}
	local postCommCalls = {}
	local confirmCommCalls = {}
	local postItemCalls = {}
	local confirmItemCalls = {}
	local cancelSellCalls = 0
	local searchCalls = {}
	local mockCommLadder = {}
	local mockItemLadder = {}
	local mockNeedsConfirm = false
	local mockIsNonCommodity = { [81005] = true, [81008] = true, [81009] = true, [81010] = true }
	local mockSellValidByID = {}
	local mockAvailPostCount = nil
	local mockThrottleReady = true
	local mockHasSearchResults = nil
	local mockHasFullComm = nil
	local mockCommDepositOverride = nil

	_G.ItemLocation = {
		CreateFromBagAndSlot = function(_, bag, slot) return { bagID = bag, slotIndex = slot } end,
	}
	_G.C_Container = {
		GetContainerNumSlots = function(b) return (b == 0) and 8 or 0 end,
		GetContainerItemInfo = function(b, s) return bagState[b] and bagState[b][s] or nil end,
		UseContainerItem = function(b, s)
			vendorUseCalls[#vendorUseCalls + 1] = { bag = b, slot = s }
			if bagState[b] and bagState[b][s] then
				bagState[b][s] = nil
				markBagsDirty()
			end
		end,
	}
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return mockThrottleReady end,
		IsSellItemValid = function(loc)
			local slot = loc and bagState[loc.bagID] and bagState[loc.bagID][loc.slotIndex]
			if slot and mockSellValidByID[slot.itemID] ~= nil then return mockSellValidByID[slot.itemID] end
			return true
		end,
		GetAvailablePostCount = function(loc)
			return mockAvailPostCount
		end,
		GetItemCommodityStatus = function(loc)
			local slot = loc and bagState[loc.bagID] and bagState[loc.bagID][loc.slotIndex]
			if slot and mockIsNonCommodity[slot.itemID] then return 1 end
			return 2
		end,
		GetItemKeyFromItem = function(loc)
			local slot = bagState[loc.bagID] and bagState[loc.bagID][loc.slotIndex]
			local id = slot and slot.itemID or 0
			local m = itemMetaMap[id]
			return {
				itemID = id,
				itemLevel = (not mockIsNonCommodity[id]) and 0 or (m and m.itemLevel or 0),
				itemSuffix = 0,
				battlePetSpeciesID = 0,
			}
		end,
		MakeItemKey = function(id, ilvl, suf, sp)
			return { itemID = id, itemLevel = ilvl or 0, itemSuffix = suf or 0, battlePetSpeciesID = sp or 0 }
		end,
		GetItemKeyInfo = function(k)
			return { itemID = k.itemID, isCommodity = not mockIsNonCommodity[k.itemID] }
		end,
		SendSellSearchQuery = function(k, sorts, splitOwned)
			searchCalls[#searchCalls + 1] = { fn = "SendSellSearchQuery", key = k, sorts = sorts, splitOwned = splitOwned }
		end,
		SendSearchQuery = function(k, sorts, splitOwned)
			searchCalls[#searchCalls + 1] = { fn = "SendSearchQuery", key = k, sorts = sorts, splitOwned = splitOwned }
		end,
		HasSearchResults = function()
			if mockHasSearchResults ~= nil then return mockHasSearchResults end
			return true
		end,
		HasFullCommoditySearchResults = function()
			if mockHasFullComm ~= nil then return mockHasFullComm end
			return true
		end,
		GetCommoditySearchResultsQuantity = function(id)
			local tot = 0
			for _, r in ipairs(mockCommLadder[id] or {}) do tot = tot + (r.quantity or 1) end
			return tot
		end,
		GetNumCommoditySearchResults = function(id) return mockCommLadder[id] and #mockCommLadder[id] or 0 end,
		GetCommoditySearchResultInfo = function(id, idx) return mockCommLadder[id] and mockCommLadder[id][idx] or nil end,
		GetNumItemSearchResults = function(k)
			local id = type(k) == "table" and k.itemID or k
			return mockItemLadder[id] and #mockItemLadder[id] or 0
		end,
		GetItemSearchResultInfo = function(k, idx)
			local id = type(k) == "table" and k.itemID or k
			return mockItemLadder[id] and mockItemLadder[id][idx] or nil
		end,
		CalculateCommodityDeposit = function(id, dur, qty)
			if mockCommDepositOverride ~= nil then return mockCommDepositOverride end
			local mult = (dur == 1 and 15) or (dur == 2 and 60) or 180
			return mult * (qty or 1)
		end,
		CalculateItemDeposit = function(loc, dur, qty)
			local mult = (dur == 1 and 25) or (dur == 2 and 100) or 300
			return mult * (qty or 1)
		end,
		PostCommodity = function(loc, dur, qty, unitPrice)
			postCommCalls[#postCommCalls + 1] = { loc = loc, dur = dur, qty = qty, unitPrice = unitPrice }
			return mockNeedsConfirm
		end,
		PostItem = function(loc, dur, qty, bid, buyout)
			postItemCalls[#postItemCalls + 1] = { loc = loc, dur = dur, qty = qty, bid = bid, buyout = buyout }
			return mockNeedsConfirm
		end,
		ConfirmPostCommodity = function(loc, dur, qty, unitPrice)
			confirmCommCalls[#confirmCommCalls + 1] = { loc = loc, dur = dur, qty = qty, unitPrice = unitPrice }
		end,
		ConfirmPostItem = function(loc, dur, qty, bid, buyout)
			confirmItemCalls[#confirmItemCalls + 1] = { loc = loc, dur = dur, qty = qty, bid = bid, buyout = buyout }
		end,
		CancelSell = function()
			cancelSellCalls = cancelSellCalls + 1
		end,
	}
	local ahShown = true
	local mfShown = false
	_G.AuctionHouseFrame = { IsShown = function() return ahShown end }
	_G.MerchantFrame = { IsShown = function() return mfShown end }

	-- 1. Load crafted outputs & check Forever defaults (8h duration=2, Match undercut="match") + clean serialization
	local sellRows = {
		{ isMainRow = true, mainGroupKey = "m1", name = "Daily Potion A", itemID = 81001, spellID = 98001, prof = "alchemy", qty = 5, sourceKind = "spread", sourceLabel = "Daily Spread" },
		{ name = "Sub Oil", itemID = 81099, spellID = 98099, prof = "alchemy", qty = 5, makeMyself = true, indent = 1, mainGroupKey = "m1" },
		{ isMainRow = true, mainGroupKey = "m2", name = "Daily Elixir B", itemID = 81002, spellID = 98002, prof = "alchemy", qty = 6, sourceKind = "spread", sourceLabel = "Daily Spread" },
		{ isMainRow = true, mainGroupKey = "m3", name = "Vendor Craft C", itemID = 81003, spellID = 98003, prof = "alchemy", qty = 4, sourceKind = "craft_order", sourceLabel = "Craft Order" },
	}
	local cnts = of.LoadFromShoppingRows(sellRows, { title = "Auctionator Parity Sell Test" })
	check(cnts.sell == 3, "Stage 5 Sell extracted 3 main craft outputs (excluding sub-craft), got " .. tostring(cnts.sell))
	local sl = of.GetState().stages.sell
	check(sl.duration == 2 and sl.undercutMode == "match",
		"Stage 5 defaults match Auctionator Forever 16001: duration=2 (8h) and undercutMode='match'")
	check(sl.mode == nil and sl[legLo .. "Running"] == nil, "Stage 5 state contains zero legacy mode/running fields")
	local serClean = of.SerializeState()
	check(serClean and serClean.stages and serClean.stages.sell
		and serClean.stages.sell.duration == 2 and serClean.stages.sell.undercutMode == "match"
		and serClean.stages.sell.mode == nil and serClean.stages.sell.items[1][legLo .. "Enabled"] == nil,
		"SerializeState preserves Stage 5 parity fields with zero legacy fields")

	-- Open MM Sell AH Tab & verify AH-scoped SPACE override shortcut binds cleanly (priority=false!)
	overrideBindCalls = {}
	clearOverrideCalls = 0
	tab.SelectTab()
	check(tab.IsShown(), "tab.SelectTab() displays standalone MM Sell tab")
	check(#overrideBindCalls == 1 and overrideBindCalls[1].key == "SPACE"
		and overrideBindCalls[1].prio == false and overrideBindCalls[1].btn == "MerchantMasterSellPostBtn",
		"MM Sell binds non-priority SPACE override to MerchantMasterSellPostBtn while at AH")
	check(#searchCalls >= 1 and searchCalls[#searchCalls].splitOwned == true,
		"MM Sell search passes splitOwnedItems=true")

	-- 2. Commodity UI: Unit Price label, Bid Price hidden, Duration 2h/8h/24h, Undercut cycle, Copper precision, Deposit + Total Price
	check(tab.sellForm:IsShown() and not tab.sellBidRow:IsShown(),
		"Commodity shows sellForm and hides Bid Price row")
	check(stripColors(tab.sellPriceLbl:GetText()) == "Unit Price",
		"Commodity price label is 'Unit Price', got: " .. tostring(stripColors(tab.sellPriceLbl:GetText())))
	check(tab.sellDurBtns[1]:GetText() == "2h" and tab.sellDurBtns[2]:GetText() == "8h" and tab.sellDurBtns[3]:GetText() == "24h",
		"Duration pills show WoW Forever 2h / 8h / 24h")
	check(tab.sellMaxBtn and not tab.sellMaxBtn:IsEnabled(),
		"Max button is auto-disabled when Quantity == GetPostLimit() (5 == 5)")

	-- Quantity clamp & Max re-enable
	of.SetSellItemQty(1, 2)
	tab.Render()
	check(of.GetSellPostQty(sl.items[1]) == 2 and tab.sellMaxBtn:IsEnabled(),
		"Reducing qty to 2 enables Max button")
	of.SetSellItemQty(1, 99)
	check(of.GetSellPostQty(sl.items[1]) == 5, "Quantity > GetPostLimit() auto-clamps down to GetPostLimit (5)")
	of.SetSellItemQty(1, 2)
	tab.sellMaxBtn:Click("LeftButton")
	check(of.GetSellPostQty(sl.items[1]) == 5 and not tab.sellMaxBtn:IsEnabled(),
		"Clicking Max sets qty=5 and disables Max button")

	-- Duration click immediately recalculates Deposit
	tab.sellDurBtns[1]:Click("LeftButton")
	local dep2h = of.ComputeSellDeposit(sl.items[1], 1, 5)
	local depTxt2h = stripColors(tab.sellDepValFs:GetText())
	tab.sellDurBtns[3]:Click("LeftButton")
	local dep24h = of.ComputeSellDeposit(sl.items[1], 3, 5)
	local depTxt24h = stripColors(tab.sellDepValFs:GetText())
	check(sl.duration == 3 and dep24h > dep2h and depTxt2h ~= depTxt24h and depTxt24h ~= "" and depTxt24h ~= "-",
		"Switching Duration 2h -> 24h immediately recalculates live Deposit (" .. tostring(dep2h) .. " -> " .. tostring(dep24h) .. ")")
	tab.sellDurBtns[2]:Click("LeftButton")

	-- 3. Live Current Prices ladder (commodities) + self-match + undercut modes + click-row-to-price + Shift-click exact match
	mockCommLadder[81001] = {
		{ unitPrice = 25000, quantity = 10, numOwnerItems = 0, containsOwnerItem = false, owners = { "RivalA" }, totalNumberOfOwners = 1, timeLeftSeconds = 7200 },
		{ unitPrice = 25500, quantity = 5, numOwnerItems = 5, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1, timeLeftSeconds = 3600 },
		{ unitPrice = 26000, quantity = 40, numOwnerItems = 0, containsOwnerItem = false, owners = { "RivalB", "RivalC" }, totalNumberOfOwners = 4, timeLeftSeconds = 1800 },
	}
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81001)
	check(tab.sellPricesBox:IsShown() and tab.sellPricesRows[1]:IsShown() and tab.sellPricesRows[2]:IsShown() and tab.sellPricesRows[3]:IsShown(),
		"Current Prices panel renders 3 live commodity rows")
	check(stripColors(tab.sellPricesCol1:GetText()) == "Unit Price" and stripColors(tab.sellPricesCol3:GetText()) == "Avail"
		and stripColors(tab.sellPricesCol5:GetText()) == "Owned?"
		and not tab.sellPricesCol2:IsShown() and not tab.sellPricesCol4:IsShown(),
		"Current Prices commodity headers show Unit Price | Avail | Owned?")
	check(tab.sellPricesVDivs and tab.sellPricesVDivs[1]:IsShown() and tab.sellPricesVDivs[2]:IsShown()
		and not tab.sellPricesVDivs[3]:IsShown() and not tab.sellPricesVDivs[4]:IsShown(),
		"Current Prices commodity mode displays 2 vertical column guide lines")
	check(stripColors(tab.sellPricesRows[2].c5:GetText()) == "Yes" and stripColors(tab.sellPricesRows[1].c5:GetText()) == "-",
		"Current Prices marks own listing with 'Yes' and competitor with '-'")
	check(tab.sellPricesRows[1].c1:GetText():find("UI-GoldIcon", 1, true) ~= nil,
		"Current Prices formats money with WoW Gold/Silver/Copper coin icons")
	check(of.ComputeSellUnitPrice(sl.items[1]) == 25000,
		"Default Match (0% LIFO) matches competitor price 25000c")

	-- Switch undercut rules: 1c -> 1s -> pct
	tab.sellUcBtns[2]:Click("LeftButton")
	check(sl.undercutMode == "1c" and of.ComputeSellUnitPrice(sl.items[1]) == 24999,
		"Undercut -1c computes 24999c (exact 1c copper precision on Forever 16001)")
	tab.sellUcBtns[3]:Click("LeftButton")
	check(sl.undercutMode == "1s" and of.ComputeSellUnitPrice(sl.items[1]) == 24900,
		"Undercut -1s computes 24900c")
	tab.sellUcBtns[4]:Click("LeftButton")
	check(sl.undercutMode == "pct" and of.ComputeSellUnitPrice(sl.items[1]) == 24750,
		"Undercut -1% computes 24750c")
	of.SetSellUndercutMode("1c")

	-- Click competitor row 3 (26000c) -> sets customPrice = 25999c (undercut -1c); Shift-click row 3 -> exact 26000c; Click own row 2 -> exact 25500c!
	tab.sellPricesRows[3]:Click("LeftButton")
	check(sl.items[1].customPrice == 25999, "Left-clicking competitor Current Prices row sets undercut price (25999c)")
	mockShift = true
	tab.sellPricesRows[3]:Click("LeftButton")
	mockShift = false
	check(sl.items[1].customPrice == 26000, "Shift-clicking competitor Current Prices row sets exact price (26000c)")
	tab.sellPricesRows[2]:Click("LeftButton")
	check(sl.items[1].customPrice == 25500, "Left-clicking own Current Prices row matches exact price (25500c) without undercutting self")

	-- Copper precision G/S/C input + zero mid-keystroke corruption + live Total Price update
	sl.items[1].customPrice = 25500
	tab.Render()
	tab.sellPriceGBox:SetText("1")
	tab.sellPriceSBox:SetText("23")
	tab.sellPriceCBox:SetText("45")
	local onTxtPrice = tab.sellPriceGBox:GetScript("OnTextChanged")
	if onTxtPrice then onTxtPrice(tab.sellPriceGBox, true) end
	check(sl.items[1].customPrice == 25500,
		"Typing in sellPriceGBox does NOT corrupt model mid-keystroke (stays 25500)")
	local liveTotRaw = stripColors(tab.sellTotalValFs:GetText())
	check(liveTotRaw:find("UI-GoldIcon", 1, true) ~= nil and liveTotRaw:find("6|T", 1, true) ~= nil
		and liveTotRaw:find("17|T", 1, true) ~= nil and liveTotRaw:find("25|T", 1, true) ~= nil,
		"Typing updates Total Price live with coin icons (5 * 1g23s45c = 6g 17s 25c), got: " .. tostring(liveTotRaw))
	local onLost = tab.sellPriceCBox:GetScript("OnEditFocusLost")
	if onLost then onLost(tab.sellPriceCBox) end
	check(sl.items[1].customPrice == 12345,
		"OnEditFocusLost commits exact copper precision 1g 23s 45c -> 12345c (no 1s rounding)")

	-- Self-match when player is lowest commodity seller (containsOwnerItem + owners[1]=="player")
	sl.items[1].customPrice = nil
	mockCommLadder[81001] = {
		{ unitPrice = 28000, quantity = 5, numOwnerItems = 5, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
		{ unitPrice = 29000, quantity = 20, numOwnerItems = 0, containsOwnerItem = false, owners = { "RivalX" }, totalNumberOfOwners = 1 },
	}
	of.ScanSellItemMarket(1, "select")
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81001)
	check(sl.items[1].liveUnit == 28000 and sl.items[1].liveIsOwn == true and of.ComputeSellUnitPrice(sl.items[1]) == 28000,
		"Self-match when lowest row is player: matches 28000c without undercutting self even under -1c rule")

	-- Empty-result retry guard (SearchScan.lua:45,59)
	searchCalls = {}
	mockHasSearchResults = false
	of.ScanSellItemMarket(1, "select")
	local beforeRetry = #searchCalls
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81001)
	check(#searchCalls == beforeRetry + 1 and sl.pendingSearch ~= nil,
		"Empty-result retry guard retries once when HasSearchResults()==false")
	mockHasSearchResults = true
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81001)
	check(sl.pendingSearch == nil, "Retry search completes cleanly once HasSearchResults()==true")
	mockHasSearchResults = nil

	-- 4. Low-Price Commodity Threshold & Below-Vendor Warning Confirmation Gate
	mockCommLadder[81001] = {
		{ unitPrice = 50000, quantity = 500, numOwnerItems = 0, containsOwnerItem = false, owners = { "MarketA" }, totalNumberOfOwners = 1 },
	}
	of.ScanSellItemMarket(1, "select")
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81001)
	check(sl.items[1].priceThreshold and math.abs(sl.items[1].priceThreshold - 19000) < 1,
		"Commodity PriceWarningThreshold computed accurately (19000c for 5g market), got: " .. tostring(sl.items[1].priceThreshold))
	check(tab.postAllBtn == nil and tab.doneBtn == nil and tab.skipBtn == nil
		and tab.sellChBtn == nil and tab.sellVendorBar == nil,
		"Removed legacy UI buttons (postAllBtn/doneBtn/skipBtn/sellChBtn/sellVendorBar)")
	check(tab.cancelBtn ~= nil and not tab.cancelBtn:IsShown(),
		"Context-only cancelBtn is hidden when idle")
	of.SetSellItemPrice(1, 15000, 0) -- 1g 50s <= 1g 90s threshold!
	local okLow, errLow, whyLow = of.PostSellItem(1)
	check(okLow == false and errLow == "confirm_low_price" and whyLow == "low_price",
		"Posting <= PriceWarningThreshold triggers low_price confirmation gate")
	check(tab.postBtn:GetText() == "Confirm Low Price" and tab.cancelBtn:IsShown() and tab.cancelBtn:GetText() == "Cancel",
		"UI switches to 'Confirm Low Price' and reveals context-only 'Cancel' when warningConfirm is pending")
	tab.cancelBtn:Click("LeftButton")
	check(sl.warningConfirm == nil and tab.postBtn:GetText() == "Post" and not tab.cancelBtn:IsShown(),
		"Clicking context-only Cancel clears warningConfirm and hides cancelBtn cleanly")

	-- Below-vendor guard: vendorSell=200c; posting at 205c -> after 5% cut floor(205*0.95)=194 < 200 -> below_vendor!
	-- Also verify sellVendorRow warning tint + StaticPopup MERCHANTMASTER_CONFIRM_BELOW_VENDOR flow!
	local savedPopupShow = _G.StaticPopup_Show
	local savedPopupHide = _G.StaticPopup_Hide
	local shownPopups, hiddenPopups = {}, {}
	local dlgBV = _G.StaticPopupDialogs and _G.StaticPopupDialogs["MERCHANTMASTER_CONFIRM_BELOW_VENDOR"]
	check(dlgBV ~= nil and dlgBV.button1 == "Post on AH" and dlgBV.button2 == "Cancel"
		and type(dlgBV.text) == "string" and dlgBV.text:find("5%% AH cut", 1, true) ~= nil,
		"StaticPopupDialogs['MERCHANTMASTER_CONFIRM_BELOW_VENDOR'] registered with exact buttons & 5% AH cut text")
	_G.StaticPopup_Show = function(which, a1, a2, a3, a4)
		check(a3 == nil and a4 == nil, "StaticPopup_Show passes strictly (which, arg1, arg2) with no 4th/5th args")
		local formatted = string.format(dlgBV.text, a1, a2)
		shownPopups[#shownPopups + 1] = { which = which, a1 = a1, a2 = a2, formatted = formatted }
	end
	_G.StaticPopup_Hide = function(which)
		hiddenPopups[#hiddenPopups + 1] = which
	end
	of.SetSellItemPrice(1, 205, 0)
	tab.Render()
	check(tab.sellVendorRow ~= nil and tab.sellVendorRow._isBelowVendor == true
		and stripColors(tab.sellVendorValFs:GetText()):find("(> AH Net!)", 1, true) ~= nil,
		"sellVendorRow highlights warning and displays '(> AH Net!)' when 95% AH net < vendor value")
	tab.postBtn:Click("LeftButton")
	check(sl.warningConfirm ~= nil and sl.warningConfirm.reason == "below_vendor" and tab.cancelBtn:IsShown(),
		"Clicking Post below vendor value (after 5% AH cut) triggers below_vendor confirmation gate")
	check(#shownPopups == 1 and shownPopups[1].which == "MERCHANTMASTER_CONFIRM_BELOW_VENDOR"
		and shownPopups[1].formatted:find("5% AH cut", 1, true) ~= nil
		and shownPopups[1].formatted:find("more at vendor).", 1, true) ~= nil,
		"Clicking Post on below_vendor shows MERCHANTMASTER_CONFIRM_BELOW_VENDOR StaticPopup with valid 2-arg WoW format")
	-- Cancel via popup OnCancel clears warningConfirm and hides cancelBtn
	dlgBV.OnCancel()
	check(sl.warningConfirm == nil and not tab.cancelBtn:IsShown(),
		"MERCHANTMASTER_CONFIRM_BELOW_VENDOR OnCancel clears warningConfirm cleanly")
	-- Re-trigger via Enter key in price box, then verify item change auto-hides StaticPopup
	tab.sellPriceGBox:GetScript("OnEnterPressed")(tab.sellPriceGBox)
	check(#shownPopups == 2 and sl.warningConfirm ~= nil and sl.warningConfirm.reason == "below_vendor",
		"Pressing Enter on below_vendor also shows MERCHANTMASTER_CONFIRM_BELOW_VENDOR StaticPopup")
	of.SelectSellItem(2)
	check(#hiddenPopups >= 1 and hiddenPopups[#hiddenPopups] == "MERCHANTMASTER_CONFIRM_BELOW_VENDOR",
		"Changing active item auto-hides MERCHANTMASTER_CONFIRM_BELOW_VENDOR StaticPopup")
	of.SelectSellItem(1)
	-- Verify OnAccept ("Post on AH") confirms and dispatches PostCommodity, and OnAuctionHouseClosed auto-hides popup
	tab.postBtn:Click("LeftButton")
	check(#shownPopups == 3 and sl.warningConfirm ~= nil and sl.warningConfirm.reason == "below_vendor",
		"Re-clicking Post below vendor opens popup #3")
	local beforeHideAH = #hiddenPopups
	tab.OnAuctionHouseClosed()
	check(#hiddenPopups == beforeHideAH + 1 and hiddenPopups[#hiddenPopups] == "MERCHANTMASTER_CONFIRM_BELOW_VENDOR",
		"OnAuctionHouseClosed auto-hides MERCHANTMASTER_CONFIRM_BELOW_VENDOR StaticPopup")
	tab.SelectTab()
	of.CancelPendingSellPost("clear")
	postCommCalls = {}
	tab.postBtn:Click("LeftButton")
	check(sl.warningConfirm ~= nil and sl.warningConfirm.reason == "below_vendor",
		"Below-vendor confirmation armed before popup OnAccept")
	dlgBV.OnAccept()
	check(sl.warningConfirm == nil and #postCommCalls == 1 and postCommCalls[1].unitPrice == 205,
		"MERCHANTMASTER_CONFIRM_BELOW_VENDOR OnAccept ('Post on AH') dispatches PostCommodity at 205c")
	of.CancelPendingSellPost("clear")
	-- Direct backend check for exact floor(effectiveUnitPrice * 0.95) < vendorPrice (qty=1 edge)
	local warnR1, warnMsg1 = of.GetSellConfirmationWarning(1, { qty = 1, unitPrice = 210 })
	check(warnR1 == "below_vendor" and type(warnMsg1) == "string" and warnMsg1:find("5% AH cut", 1, true) ~= nil,
		"GetSellConfirmationWarning checks per-unit floor(210*0.95)=199 < 200 -> below_vendor")
	local warnR2 = of.GetSellConfirmationWarning(1, { qty = 1, unitPrice = 211 })
	check(warnR2 ~= "below_vendor",
		"GetSellConfirmationWarning allows floor(211*0.95)=200 >= 200 (not below_vendor)")
	_G.StaticPopup_Show = savedPopupShow
	_G.StaticPopup_Hide = savedPopupHide

	-- 5. PostCommodity + needsConfirmation -> ConfirmPostCommodity + ComposeAuctionPostedMessage + auto-advance
	of.SetSellItemPrice(1, 49999, 0)
	mockNeedsConfirm = true
	postCommCalls = {}
	confirmCommCalls = {}
	local okP1, stP1 = of.PostSellItem(1)
	check(okP1 == true and stP1 == "awaiting_confirm" and #postCommCalls == 1 and postCommCalls[1].qty == 5 and postCommCalls[1].unitPrice == 49999 and postCommCalls[1].dur == 2,
		"PostCommodity passes exact (loc, dur=2, qty=5, unitPrice=49999) and enters awaiting_confirm")
	check(tab.postBtn:GetText() == "Confirm Post" and tab.cancelBtn:IsShown() and tab.cancelBtn:GetText() == "Cancel",
		"UI switches to 'Confirm Post' and reveals context-only 'Cancel' when needsConfirmation==true")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55499)
	check(sl.pendingPost ~= nil and sl.pendingPost.state == "awaiting_confirm",
		"AUCTION_HOUSE_AUCTION_CREATED ignored while awaiting_confirm")
	local okC1, stC1 = of.ConfirmPendingSellPost()
	check(okC1 == true and stC1 == "confirming" and #confirmCommCalls == 1 and confirmCommCalls[1].unitPrice == 49999,
		"ConfirmPostCommodity called with exact params")
	bagState[0][1] = nil
	markBagsDirty()
	searchCalls = {}
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55501)
	tab.Render()
	check(sl.items[1].status == "done" and sl.items[1].remaining == 0 and sl.activeIndex == 1
		and #searchCalls >= 1 and searchCalls[1].key.itemID == sl.items[1].itemID,
		"AUCTION_HOUSE_AUCTION_CREATED marks item 1 done, stays on item 1, and refreshes same item")
	check(stripColors(tab.activeFs:GetText()) == "Daily Potion A"
		and stripColors(tab.zone1EyebrowFs:GetText()) == "SELECTED ITEM (EMPTY)"
		and tab.iconDropBtn.countFs:GetText() == ""
		and stripColors(tab.spotSubFs:GetText()) == "In Bags: 0  |  Empty (All Posted)"
		and tab.postBtn:GetText() == "Item Posted"
		and not tab.postBtn:IsEnabled()
		and tab.sellRefreshBtn:IsEnabled(),
		"Single post keeps last posted item name in grayscale empty state, 'Item Posted', and Refresh enabled")
	check((sl.notice or ""):find("Daily Potion Ax5", 1, true) ~= nil
		and (sl.notice or ""):find("each)", 1, true) ~= nil,
		"Posted summary matches ComposeAuctionPostedMessage format for qty>1, got: " .. tostring(sl.notice))
	mockNeedsConfirm = false

	-- 6. Non-Commodity UI & all 4 Bid/Buyout combinations + Equipment (iLvl) + BattlePet (petLvl) + OnEnterPressed posts!
	bagState[0][4] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
		hyperlink = "|cff0070dd|Hitem:81005::::::::60:::::::|h[Tempered Blade]|h|r" }
	bagState[0][5] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
		hyperlink = "|cff0070dd|Hitem:81005::::::::60:::::::|h[Tempered Blade]|h|r" }
	bagState[0][6] = { itemID = 81010, stackCount = 1, isLocked = false, isBound = false,
		hyperlink = "|cff0070dd|Hbattlepet:200:25:3:100:100:100:0|h[Caged Whelp]|h|r" }
	markBagsDirty()

	-- Add weapon from bag (no explicit qty) -> defaults to postQty = 1 (even though 2 in bags!)
	of.AddBagItemToSell(81005, nil, { name = "Tempered Blade", itemLink = bagState[0][4].hyperlink, classID = 2, itemLevel = 58, quality = 3, useDefaultQty = true })
	local bladeIdx = #sl.items
	tab.Render()
	check(of.GetSellPostQty(sl.items[bladeIdx]) == 1 and of.GetSellPostLimit(sl.items[bladeIdx]) == 2,
		"Weapon bag item defaults Quantity to 1 (while GetPostLimit == 2)")
	check(stripColors(tab.activeFs:GetText()) == "Tempered Blade (58)",
		"Equipment header appends (itemLevel), got: " .. tostring(stripColors(tab.activeFs:GetText())))
	check(stripColors(tab.sellPriceLbl:GetText()) == "Buyout Price" and tab.sellBidRow:IsShown(),
		"Non-commodity shows 'Buyout Price' and displays Bid Price row")

	-- Non-commodity Current Prices ladder filters by itemLevel (58 matches, 40 ignored!), aggregates identical rows (Avail=2), and shows 5 cols: Buyout Price | Bid Price | Avail | iLvl | Owned?
	mockItemLadder[81005] = {
		{ itemKey = { itemID = 81005, itemLevel = 40, itemSuffix = 0 }, buyoutAmount = 10000, bidAmount = 8000, quantity = 1, containsOwnerItem = false },
		{ itemKey = { itemID = 81005, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 90000, bidAmount = 75000, quantity = 1, containsOwnerItem = false, owners = { "SmithX" } },
		{ itemKey = { itemID = 81005, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 90000, bidAmount = 75000, quantity = 1, containsOwnerItem = false, owners = { "SmithY" } },
		{ itemKey = { itemID = 81005, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 95000, bidAmount = 80000, quantity = 1, containsOwnerItem = true, owners = { "player" } },
	}
	of.ScanSellItemMarket(bladeIdx, "select")
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 81005, itemLevel = 0, itemSuffix = 0 })
	check(#(sl.items[bladeIdx].currentListings or {}) == 2 and sl.items[bladeIdx].liveUnit == 90000
		and sl.items[bladeIdx].currentListings[1].quantity == 2 and sl.items[bladeIdx].currentListings[2].containsOwnerItem == true,
		"Equipment search filters iLvl 40, aggregates duplicate competitor rows (Avail=2), and keeps owned row separate")
	check(stripColors(tab.sellPricesCol1:GetText()) == "Buyout Price" and stripColors(tab.sellPricesCol2:GetText()) == "Bid Price"
		and stripColors(tab.sellPricesCol3:GetText()) == "Avail" and stripColors(tab.sellPricesCol4:GetText()) == "iLvl"
		and stripColors(tab.sellPricesCol5:GetText()) == "Owned?"
		and tab.sellPricesCol2:IsShown() and tab.sellPricesCol4:IsShown(),
		"Equipment Current Prices displays all 5 columns: Buyout Price | Bid Price | Avail | iLvl | Owned?")
	check(stripColors(tab.sellPricesRows[1].c3:GetText()) == "2" and stripColors(tab.sellPricesRows[1].c4:GetText()) == "58"
		and stripColors(tab.sellPricesRows[2].c5:GetText()) == "Yes",
		"Equipment Current Prices renders aggregated Avail=2, iLvl=58, and Owned?=Yes")
	check(tab.sellPricesVDivs and tab.sellPricesVDivs[1]:IsShown() and tab.sellPricesVDivs[2]:IsShown()
		and tab.sellPricesVDivs[3]:IsShown() and tab.sellPricesVDivs[4]:IsShown(),
		"Equipment Current Prices shows all 4 vertical column guide lines")
	-- Click row 1 (90000 BO, 75000 Bid) under -1c -> sets BO=89999 and carries Bid=75000 (< 89999)
	tab.sellPricesRows[1]:Click("LeftButton")
	check(sl.items[bladeIdx].customPrice == 89999 and sl.items[bladeIdx].bidPrice == 75000,
		"Clicking non-commodity row sets undercut Buyout (89999c) and carries Bid (75000c)")

	-- Mode (a): Bid >= Buyout > 0 -> Post MUST be DISABLED!
	of.SetSellItemPrice(bladeIdx, 80000, 80000)
	tab.Render()
	local okGe, errGe = of.GetSellPostButtonState(bladeIdx)
	check(okGe == false and errGe == "bid_ge_buyout" and not tab.postBtn:IsEnabled(),
		"Post button is DISABLED when Bid >= Buyout > 0")
	of.SetSellItemPrice(bladeIdx, 80000, 85000)
	check(of.GetSellPostButtonState(bladeIdx) == false, "Post button stays DISABLED when Bid > Buyout > 0")

	-- Mode (b): Buyout-only (Buyout=90000, Bid=0) -> PostItem(loc, dur, 1, nil, 90000)
	postItemCalls = {}
	of.SetSellItemPrice(bladeIdx, 90000, 0)
	local okBO = of.PostSellItem(bladeIdx)
	check(okBO == true and #postItemCalls == 1 and postItemCalls[1].bid == nil and postItemCalls[1].buyout == 90000,
		"Non-commodity Buyout-only calls PostItem(loc, dur, 1, nil, 90000)")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55601)
	check((sl.notice or ""):find("buyout at", 1, true) ~= nil and not (sl.notice or ""):find("bidding at", 1, true),
		"Single-item buyout-only message formats 'buyout at <price>'")

	-- Mode (c): Bid + Buyout (Buyout=90000, Bid=70000) -> PostItem(loc, dur, 1, 70000, 90000)
	bagState[0][4] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
		hyperlink = "|cff0070dd|Hitem:81005::::::::60:::::::|h[Tempered Blade]|h|r" }
	markBagsDirty()
	of.SelectSellItem(bladeIdx)
	check(sl.items[bladeIdx].bidPrice == 0, "Selecting item clears bidPrice to 0")
	of.SetSellItemPrice(bladeIdx, 90000, 70000)
	local okBB = of.PostSellItem(bladeIdx)
	check(okBB == true and #postItemCalls == 2 and postItemCalls[2].bid == 70000 and postItemCalls[2].buyout == 90000,
		"Non-commodity Bid+Buyout calls PostItem(loc, dur, 1, 70000, 90000)")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55602)
	check((sl.notice or ""):find("bidding at", 1, true) ~= nil and (sl.notice or ""):find("buyout at", 1, true) ~= nil,
		"Single-item bid+buyout message includes both 'bidding at' and 'buyout at'")

	-- Mode (d): Bid-only (Buyout=0, Bid=60000) via OnEnterPressed -> PostItem(loc, dur, 1, 60000, nil)
	bagState[0][4] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
		hyperlink = "|cff0070dd|Hitem:81005::::::::60:::::::|h[Tempered Blade]|h|r" }
	markBagsDirty()
	of.SelectSellItem(bladeIdx)
	of.SetSellItemQty(bladeIdx, 1)
	of.SetSellItemPrice(bladeIdx, 0, 0)
	tab.Render()
	tab.sellBidGBox:SetText("6")
	tab.sellBidSBox:SetText("0")
	tab.sellBidCBox:SetText("0")
	tab.sellBidGBox:GetScript("OnEnterPressed")(tab.sellBidGBox)
	check(#postItemCalls == 3 and postItemCalls[3].bid == 60000 and postItemCalls[3].buyout == nil,
		"Bid-only (Buyout=0, Bid=60000) via OnEnterPressed commits and invokes PostItem(loc, dur, 1, 60000, nil)")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55603)

	-- Battlepet header formatting (petLevel) & default qty = 1
	of.AddBagItemToSell(81010, nil, { name = "Caged Whelp", itemLink = bagState[0][6].hyperlink, classID = 17, quality = 3, useDefaultQty = true })
	local petIdx = #sl.items
	tab.Render()
	check(stripColors(tab.activeFs:GetText()) == "Caged Whelp (25)" and of.GetSellPostQty(sl.items[petIdx]) == 1,
		"Battlepet appends (petLevel) and defaults qty=1, got: " .. tostring(stripColors(tab.activeFs:GetText())))
	of.RemoveSellItem(petIdx)
	of.RemoveSellItem(bladeIdx)

	-- 7. Bags grid + Sell Queue tab + backend Vendor channel (AH form stays shown in MM Sell!)
	of.SelectSellItem(3)
	-- Vendor channel clears SPACE override binding while MM Sell keeps AH pricing form visible cleanly
	clearOverrideCalls = 0
	sl.items[3].channel = "vendor"
	mfShown = true
	of.OnMerchantShow()
	tab.Render()
	tab.SyncSpaceBinding()
	check(clearOverrideCalls >= 1 and tab.sellForm:IsShown() and tab.sellVendorBar == nil,
		"Vendor channel clears SPACE override while MM Sell keeps AH pricing form visible cleanly")
	local okVend = of.SellToVendor(3)
	check(okVend == true and #vendorUseCalls == 1 and sl.items[3].status == "done",
		"SellToVendor sells vendor-flagged item 3 and marks it done")
	mfShown = false
	of.OnMerchantClosed()
	of.SelectSellItem(2)
	tab.Render()

	-- Left-side Bags grid & Sell Queue mini-tab per-row X remove
	bagState[0][7] = { itemID = 81004, stackCount = 9, isLocked = false, isBound = false }
	markBagsDirty()
	tab.Render()
	check(tab.sellBagPane:IsShown(), "MM Sell left-side categorized Bags pane is shown")
	local tileNew = nil
	for _, tile in ipairs(tab.sellBagTiles or {}) do
		if tile:IsShown() and tile._bagRec and tile._bagRec.itemID == 81004 then tileNew = tile; break end
	end
	check(tileNew ~= nil, "Bag grid displays sellable unqueued item 81004")
	tileNew:Click("LeftButton")
	check(#sl.items == 4 and sl.items[4].itemID == 81004 and of.GetSellPostQty(sl.items[4]) == 9,
		"Clicking commodity bag tile adds item 81004 with default qty = GetPostLimit() (9)")
	tab.SetSubTab("queue")
	check(tab.sellQueueView:IsShown(), "Sell Queue sub-tab displays queue view")
	local row4 = nil
	for _, r in ipairs(tab.sellQueueRows or {}) do
		if r:IsShown() and r._itemIndex == 4 then row4 = r; break end
	end
	check(row4 ~= nil and row4.removeBtn and row4.removeBtn:IsShown() and row4.chBtn == nil,
		"Sell Queue row displays per-row X remove button with channel toggle removed")
	row4.removeBtn:Click("LeftButton")
	check(#sl.items == 3, "Clicking per-row X removes item from Sell queue")
	tab.SetSubTab("prices")

	-- 8. GetMoney() < deposit block + Throttle events (all 6) & 8s wedge + UI_ERROR_MESSAGE + Multisell + Refresh lastItemInfo + Combat safety
	of.SelectSellItem(2)
	of.SetSellItemPrice(2, 20000, 0)
	mockMoney = 5
	tab.Render()
	local okLowGold, errLowGold = of.PostSellItem(2)
	check(okLowGold == false and errLowGold == "insufficient_money" and not tab.postBtn:IsEnabled(),
		"GetMoney() < deposit blocks PostSellItem and disables Post button")
	local lowDepRaw = tab.sellDepValFs:GetText()
	local _, cOpen = lowDepRaw:gsub("|cff", "")
	local _, cClose = lowDepRaw:gsub("|r", "")
	check(cOpen > 0 and cOpen == cClose and lowDepRaw:find("UI-", 1, true) ~= nil,
		"Low-money deposit applies override danger hex with balanced |cff/|r tags (no nested/unmatched |r): " .. tostring(lowDepRaw))
	mockMoney = 5000000

	-- Throttle gating across events + 8s safety valve
	mockThrottleReady = false
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
	check(of.GetSellPrimaryAction().enabled == false, "Throttled AH disables Post button")
	mockNow = mockNow + 9
	check(of.GetSellPrimaryAction().enabled == true, "Throttle wedge safety valve releases after 8s")
	mockThrottleReady = true
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")

	-- ConfirmPostItem watchdog + UI_ERROR_MESSAGE recovery + AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED
	scheduledTimers = {}
	mockNeedsConfirm = true
	of.PostSellItem(2, { qty = 1, duration = 1, unitPrice = 20000 })
	of.ConfirmPendingSellPost()
	advanceTimers(16)
	check(sl.pendingPost == nil, "ConfirmPendingSellPost watchdog clears wedged post after 15s")
	mockNeedsConfirm = false
	of.PostSellItem(2, { qty = 1, duration = 1, unitPrice = 20000 })
	ns.MarketScan.HandleEvent("UI_ERROR_MESSAGE", 1, "Out of range.")
	check(sl.pendingPost ~= nil, "Unrelated UI_ERROR_MESSAGE ignored during post")
	ns.MarketScan.HandleEvent("UI_ERROR_MESSAGE", 1, "Not enough money")
	check(sl.pendingPost == nil, "AH UI_ERROR_MESSAGE cleanly clears pendingPost")
	of.PostSellItem(2, { qty = 1, duration = 1, unitPrice = 20000 })
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
	check(sl.pendingPost == nil, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED cleanly clears pendingPost")

	-- Multisell START / UPDATE / FAILURE (partial credit) + CancelSell on cancel during multisell
	bagState[0][5] = { itemID = 81009, stackCount = 3, isLocked = false, isBound = false }
	markBagsDirty()
	of.AddBagItemToSell(81009, 3)
	local msIdx = #sl.items
	of.SetSellItemQty(msIdx, 3)
	of.SetSellItemPrice(msIdx, 15000, 0)
	local okMs = of.PostSellItem(msIdx)
	check(okMs == true and sl.pendingPost ~= nil, "Started qty=3 non-commodity multisell")
	ns.MarketScan.HandleEvent("AUCTION_MULTISELL_START", 3)
	check(sl.pendingPost.multisellActive == true and (sl.notice or ""):find("0/3", 1, true) ~= nil,
		"AUCTION_MULTISELL_START activates multisell progress tracking")
	ns.MarketScan.HandleEvent("AUCTION_MULTISELL_UPDATE", 2, 3)
	bagState[0][5].stackCount = 1
	markBagsDirty()
	ns.MarketScan.HandleEvent("AUCTION_MULTISELL_FAILURE")
	check(sl.pendingPost == nil and sl.items[msIdx].soldQty == 2 and sl.items[msIdx].remaining == 1,
		"AUCTION_MULTISELL_FAILURE credits partial 2/3 posted and cleans up")

	-- Cancel during active multisell calls C_AuctionHouse.CancelSell()
	bagState[0][5].stackCount = 2
	markBagsDirty()
	of.SetSellItemQty(msIdx, 2)
	of.SetSellItemPrice(msIdx, 15000, 0)
	of.PostSellItem(msIdx)
	ns.MarketScan.HandleEvent("AUCTION_MULTISELL_START", 2)
	cancelSellCalls = 0
	of.CancelPendingSellPost("user_cancel")
	check(cancelSellCalls == 1 and sl.pendingPost == nil,
		"Cancelling active multisell calls C_AuctionHouse.CancelSell()")
	of.RemoveSellItem(msIdx)

	-- Refresh scans lastItemInfo when queue becomes empty!
	of.RemoveSellItem(3); of.RemoveSellItem(2); of.RemoveSellItem(1)
	check(#sl.items == 0 and sl.lastItemInfo ~= nil, "Queue empty retains sl.lastItemInfo for Refresh")
	searchCalls = {}
	local okRefLast = of.RefreshSellSearch()
	check(okRefLast == true and #searchCalls == 1 and searchCalls[1].key.itemID == sl.lastItemInfo.itemID,
		"RefreshSellSearch re-scans sl.lastItemInfo when Sell queue is empty")
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", sl.lastItemInfo.itemID)

	-- 9. Strict Review Regression Tests (Fixes 1-8)
	local focusBoxes = {
		tab.sellQtyBox, tab.sellPriceGBox, tab.sellPriceSBox, tab.sellPriceCBox,
		tab.sellBidGBox, tab.sellBidSBox, tab.sellBidCBox,
	}
	local curFocusedBox = nil
	for _, bx in ipairs(focusBoxes) do
		if bx then
			bx._origHasFocus = bx.HasFocus
			bx._origClearFocus = bx.ClearFocus
			bx._origSetFocus = bx.SetFocus
			bx.HasFocus = function(self) return curFocusedBox == self end
			bx.ClearFocus = function(self)
				if curFocusedBox == self then
					curFocusedBox = nil
					local lost = self.GetScript and self:GetScript("OnEditFocusLost")
					if lost then lost(self) end
				end
			end
			bx.SetFocus = function(self)
				if curFocusedBox and curFocusedBox ~= self then
					curFocusedBox:ClearFocus()
				end
				curFocusedBox = self
			end
		end
	end

	-- Ensure fresh commodity item 81004 in bags (10x)
	bagState[0][7] = { itemID = 81004, stackCount = 10, isLocked = false, isBound = false }
	markBagsDirty()
	of.AddBagItemToSell(81004, 10, { name = "Bag Herb D", useDefaultQty = true })
	local rIdx = #sl.items
	mockCommLadder[81004] = {
		{ itemID = 81004, unitPrice = 25000, quantity = 15, owners = { "RivalHerb" }, containsOwnerItem = false },
		{ itemID = 81004, unitPrice = 28000, quantity = 8, owners = { "SellerTwo" }, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81004)
	of.SetSellUndercutMode("match")
	tab.Render()

	-- Fix #3: Tabbing/blurring through Qty -> G -> S -> C without editing must NOT lock customPrice
	check(sl.items[rIdx].customPrice == nil, "Fix #3 precondition: customPrice starts nil (follows live AH)")
	tab.sellQtyBox:SetFocus()
	tab.sellQtyBox:GetScript("OnTabPressed")(tab.sellQtyBox)
	tab.sellPriceGBox:GetScript("OnTabPressed")(tab.sellPriceGBox)
	tab.sellPriceSBox:GetScript("OnTabPressed")(tab.sellPriceSBox)
	tab.sellPriceCBox:GetScript("OnEditFocusLost")(tab.sellPriceCBox)
	check(sl.items[rIdx].customPrice == nil,
		"Fix #3: Tabbing/blurring through Price boxes without editing does NOT lock customPrice")
	of.SetSellUndercutMode("1c")
	check((of.ComputeSellUnitPrice(sl.items[rIdx])) == 24999,
		"Fix #3: Undercut Rule still recalculates live price cleanly after tabbing through inputs")
	of.SetSellUndercutMode("match")

	-- Fix #4: Setting Quantity = 0 must NOT bounce back to GetPostLimit(); Max stays enabled, Post stays disabled
	of.SetSellItemQty(rIdx, 0)
	tab.Render()
	local qZero, limZero = of.GetSellPostQty(sl.items[rIdx])
	check(qZero == 0 and limZero == 10 and tab.sellQtyBox:GetText() == "0"
		and tab.sellMaxBtn:IsEnabled() == true and tab.postBtn:IsEnabled() == false,
		"Fix #4: User-entered Quantity=0 stays 0 across Render(), keeps Max enabled and Post disabled")
	tab.sellMaxBtn:Click("LeftButton")
	check(of.GetSellPostQty(sl.items[rIdx]) == 10, "Fix #4: Clicking Max restores full GetPostLimit (10) from 0")

	-- Fix #2: Clicking Current Prices row / Max / - / + / Rule while an EditBox has focus clears focus & leaves zero stale hybrid price
	tab.sellPriceGBox:SetFocus()
	tab.sellPriceGBox:SetText("99")
	tab.sellPricesRows[2]:Click("LeftButton")
	check((not tab.sellPriceGBox:HasFocus()) and tab.sellPriceGBox:GetText() == "2" and tab.sellPriceSBox:GetText() == "80" and tab.sellPriceCBox:GetText() == "0",
		"Fix #2: Clicking Current Prices row while Gold box focused clears focus and updates ALL G/S/C boxes (no hybrid 99g80s)")
	tab.sellQtyBox:SetFocus()
	tab.sellQtyBox:SetText("99")
	tab.sellQtyMinus:Click("LeftButton")
	check((not tab.sellQtyBox:HasFocus()) and tab.sellQtyBox:GetText() == "9",
		"Fix #2: Clicking Qty - while Qty box focused clears focus and updates box text cleanly")
	tab.sellPriceGBox:SetFocus()
	tab.sellPriceGBox:SetText("77")
	tab.sellUcBtns[2]:Click("LeftButton")
	check((not tab.sellPriceGBox:HasFocus()) and tab.sellPriceGBox:GetText() == "2",
		"Fix #2: Clicking Rule button while Price box focused clears focus and updates price boxes cleanly")
	of.SetSellUndercutMode("match")

	-- Fix #1: Typing new Price & Qty in focused EditBoxes and clicking Post commits BOTH before PostCommodity
	postCommCalls = {}
	tab.sellQtyBox:SetFocus()
	tab.sellQtyBox:SetText("4")
	tab.sellQtyBox:GetScript("OnTextChanged")(tab.sellQtyBox, true)
	tab.sellPriceGBox:SetFocus()
	tab.sellPriceGBox:SetText("3")
	tab.sellPriceSBox:SetText("15")
	tab.sellPriceCBox:SetText("7")
	tab.sellPriceGBox:GetScript("OnTextChanged")(tab.sellPriceGBox, true)
	tab.postBtn:Click("LeftButton")
	check(#postCommCalls == 1 and postCommCalls[1].qty == 4 and postCommCalls[1].unitPrice == 31507
		and (not tab.sellPriceGBox:HasFocus()) and (not tab.sellQtyBox:HasFocus()),
		"Fix #1: Clicking Post while EditBoxes focused commits qty=4 & price=31507 and clears focus BEFORE PostCommodity")
	bagState[0][7].stackCount = 6
	markBagsDirty()
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55701)

	-- Fix #5: Completing the LAST item in queue refreshes Current Prices directly into the displayed ladder (Owned? = Yes)
	-- Also test throttled post_complete_refresh 0.45s retry!
	postCommCalls = {}
	of.SetSellItemQty(rIdx, 6)
	tab.Render()
	tab.sellPriceGBox:SetFocus()
	tab.sellPriceGBox:SetText("2")
	tab.sellPriceSBox:SetText("45")
	tab.sellPriceCBox:SetText("0")
	tab.sellPriceGBox:GetScript("OnTextChanged")(tab.sellPriceGBox, true)
	tab.commitSellInputsAndClearFocus()
	of.PostSellItem()
	check(#postCommCalls == 1 and postCommCalls[1].qty == 6 and postCommCalls[1].unitPrice == 24500,
		"Fix #1: PostSellItem posts committed 24500 via PostCommodity")
	bagState[0][7] = nil
	markBagsDirty()
	searchCalls = {}
	-- Simulate AH throttle busy immediately after posting -> 0.45s retry MUST still dispatch post_complete_refresh even though item is done!
	scheduledTimers = {}
	mockThrottleReady = false
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55702)
	check(sl.items[rIdx].status == "done" and #searchCalls == 0 and #scheduledTimers >= 1,
		"Addendum #4: Throttled post_complete_refresh schedules 0.45s retry instead of dropping refresh")
	mockThrottleReady = true
	advanceTimers(1)
	check(#searchCalls >= 1,
		"Addendum #4: 0.45s throttled post_complete_refresh retry dispatches live refresh even when item status=='done'")
	mockCommLadder[81004] = {
		{ itemID = 81004, unitPrice = 24500, quantity = 6, owners = { "player" }, containsOwnerItem = true },
		{ itemID = 81004, unitPrice = 25000, quantity = 15, owners = { "RivalHerb" }, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81004)
	tab.Render()
	check(tab.sellPricesRows[1] and tab.sellPricesRows[1]:IsShown()
		and tab.sellPricesRows[1]._listing and tab.sellPricesRows[1]._listing.containsOwnerItem == true
		and stripColors(tab.sellPricesRows[1].c5:GetText()) == "Yes",
		"Fix #5: Post-completion Current Prices immediately displays player's new listing (Owned? = Yes)")
	check(tab.postBtn:GetText() == "All Posted!" and of.GetSellPrimaryAction().label == "All Posted!"
		and not tab.postBtn:IsEnabled()
		and stripColors(tab.activeFs:GetText()) == "Bag Herb D"
		and stripColors(tab.spotSubFs:GetText()) == "In Bags: 0  |  Empty (All Posted)"
		and stripColors(tab.spotMetaFs:GetText()):find("Posted", 1, true) ~= nil,
		"Completing all items renders grayscale empty state for last posted item, updates button to 'All Posted!', and keeps Current Prices")

	-- Fix #8: Action row geometry (postBtn + sellRefreshBtn height 30 + context-only cancelBtn hidden) & non-clipped spotSubFs/activeFs
	check(tab.sellRefreshBtn:GetWidth() >= 56 and tab.sellRefreshBtn:GetHeight() == 30
		and not tab.cancelBtn:IsShown()
		and tab.sellQtyMinus:GetWidth() >= 22 and tab.sellQtyPlus:GetWidth() >= 22,
		"Fix #8: Sell Refresh (h=30) sits on Row 4 with cancelBtn hidden when idle and non-truncating widths")
	local subH = tab.spotSubFs and tab.spotSubFs.GetHeight and tab.spotSubFs:GetHeight() or 0
	local actH = tab.activeFs and tab.activeFs.GetHeight and tab.activeFs:GetHeight() or 0
	check(subH >= 12 and actH >= 16,
		"Fix #8: MM Sell spotSubFs (h=" .. tostring(subH) .. ") and activeFs (h=" .. tostring(actH) .. ") have non-clipping heights")

	-- Fix #6: Non-commodity click buyout-only row preserves existing Bid when existingBid < newBuyout, clears when >= newBuyout
	bagState[0][4] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
		hyperlink = "|cff0070dd|Hitem:81005::::::::60:::::::|h[Tempered Blade]|h|r" }
	markBagsDirty()
	of.AddBagItemToSell(81005, 1, { name = "Tempered Blade", itemLink = bagState[0][4].hyperlink, classID = 2, itemLevel = 58, quality = 3 })
	local b6Idx = #sl.items
	of.SetSellItemPrice(b6Idx, 120000, 50000)
	of.SelectSellListingPrice({ price = 90000, bidPrice = nil, containsOwnerItem = false }, true)
	check(sl.items[b6Idx].customPrice == 90000 and sl.items[b6Idx].bidPrice == 50000,
		"Fix #6: Clicking buyout-only row (90000) preserves existing Bid (50000 < 90000)")
	of.SelectSellListingPrice({ price = 40000, bidPrice = nil, containsOwnerItem = false }, true)
	check(sl.items[b6Idx].customPrice == 40000 and sl.items[b6Idx].bidPrice == 0,
		"Fix #6: Clicking lower buyout-only row (40000) clears existing Bid (50000 >= 40000)")
	of.RemoveSellItem(b6Idx)

	-- Fix #7: Battlepet battlePetSpeciesID mismatch rejected + unbagged 0c commodity deposit returns 0, true
	bagState[0][6] = { itemID = 82800, stackCount = 1, isLocked = false, isBound = false,
		hyperlink = "|cff0070dd|Hbattlepet:239:25:3:1400:260:260:0000000000000000|h[Caged Whelp]|h|r" }
	mockIsNonCommodity[82800] = true
	itemMetaMap[82800] = { name = "Pet Cage", quality = 3, itemLevel = 1, maxStack = 1, sellPrice = 0, classID = 17, isReagent = false }
	markBagsDirty()
	of.AddBagItemToSell(82800, 1, { name = "Caged Whelp", itemLink = bagState[0][6].hyperlink, classID = 17, quality = 3 })
	local bpIdx = #sl.items
	mockItemLadder[82800] = {
		{ itemKey = { itemID = 82800, itemLevel = 25, itemSuffix = 0, battlePetSpeciesID = 999 }, buyoutAmount = 11111, quantity = 1, owners = { "WrongPet" }, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 82800, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 999 })
	check(sl.pendingSearch ~= nil and (not sl.items[bpIdx].listingsScanned),
		"Fix #7: ITEM_SEARCH_RESULTS_UPDATED with mismatched battlePetSpeciesID (999 vs 239) is rejected")
	mockItemLadder[82800] = {
		{ itemKey = { itemID = 82800, itemLevel = 25, itemSuffix = 0, battlePetSpeciesID = 239 }, buyoutAmount = 77700, quantity = 1, owners = { "RightPet" }, containsOwnerItem = false },
	}
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 82800, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 239 })
	check(sl.items[bpIdx].listingsScanned == true and sl.items[bpIdx].liveUnit == 77700,
		"Fix #7: Matching battlePetSpeciesID (239) is accepted and populates liveUnit=77700")
	of.RemoveSellItem(bpIdx)
	mockCommDepositOverride = 0
	local depZero, depLive = of.ComputeSellDeposit({ itemID = 81004, isCommodity = true, vendorSell = 500 }, 2, 5)
	mockCommDepositOverride = nil
	check(depZero == 0 and depLive == true,
		"Fix #7: Unbagged commodity CalculateCommodityDeposit returning 0c returns (0, true) instead of fallback 100c")
	of.RemoveSellItem(rIdx)
	for _, bx in ipairs(focusBoxes) do
		if bx then
			bx.HasFocus = bx._origHasFocus
			bx.ClearFocus = bx._origClearFocus
			bx.SetFocus = bx._origSetFocus
			bx._origHasFocus, bx._origClearFocus, bx._origSetFocus = nil, nil, nil
		end
	end

	-- Combat lockdown defers SPACE override clear & HideTab clears cleanly
	of.AddBagItemToSell(81004, 5)
	tab.Render()
	clearOverrideCalls = 0
	mockInCombat = true
	tab.SyncSpaceBinding(true)
	check(clearOverrideCalls == 0 and tab.IsSpacePendingSync() == true,
		"InCombatLockdown defers ClearOverrideBindings cleanly without error")
	mockInCombat = false
	fireEvent("PLAYER_REGEN_ENABLED")
	check(tab.IsSpacePendingSync() == false, "PLAYER_REGEN_ENABLED flushes deferred SPACE binding sync")
	clearOverrideCalls = 0
	tab.HideTab()
	check(clearOverrideCalls >= 1 and not tab.IsShown(), "tab.HideTab clears SPACE override binding cleanly")

	-- #418 + #429: Partial batch post keeps item staged, isLocked stack-split race preserved, final post grayscale clears, restage resets
	do
		tab.SelectTab()
		local iconTex = tab.iconDropBtn.tex
		local origDesat = iconTex.SetDesaturated
		iconTex.SetDesaturated = function(self, flag)
			self._desaturated = (flag == true)
			if origDesat then origDesat(self, flag) end
		end

		sl.items = {}
		sl.activeIndex = nil
		bagState[0][7] = { itemID = 81004, stackCount = 20, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:81004::::::::60:::::::|h[Bag Herb D]|h|r" }
		markBagsDirty()
		of.AddBagItemToSell(81004, 5)
		local pIdx = #sl.items
		sl.activeIndex = pIdx
		of.SetSellItemPrice(pIdx, 25000, 0)
		tab.Render()

		-- (a) Partial batch post: 20 in bags, post 5 -> stays staged with 15 left & postQty=5
		check(of.PostSellItem(pIdx) == true, "#418(a): Started partial batch post (5 of 20)")
		bagState[0][7].stackCount = 15
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55901)
		tab.Render()
		check(sl.items[pIdx].status ~= "done" and sl.items[pIdx].remaining == 15 and sl.items[pIdx].inBags == 15
			and sl.items[pIdx].postQty == 5 and sl.activeIndex == pIdx,
			"#418(a): Partial batch post (5/20) kept item staged with remaining=15, inBags=15, postQty=5")
		check(iconTex._desaturated == false and iconTex._vertexColor and iconTex._vertexColor[1] == 1,
			"#418(a): Active partial-post item keeps full color icon (not desaturated)")
		check(stripColors(tab.zone1EyebrowFs:GetText()) == "SELECTED ITEM",
			"#418(a): Active partial-post item keeps 'SELECTED ITEM' eyebrow")

		-- (b) #429 isLocked == true stack-split race during partial batch post (15 -> post 5 -> 10 remaining)
		check(of.PostSellItem(pIdx) == true, "#429(b): Started second partial batch post (5 of 15)")
		bagState[0][7].isLocked = true
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55902)
		tab.Render()
		check(sl.items[pIdx].status ~= "done" and sl.items[pIdx].remaining == 10 and sl.items[pIdx].inBags == 10
			and sl.items[pIdx].postQty == 5 and of.GetSellPostLimit(sl.items[pIdx]) == 10,
			"#429(b): Locked stack split during AUCTION_HOUSE_AUCTION_CREATED keeps remaining=10, inBags=10, postQty=5, limit=10")
		bagState[0][7].isLocked = false
		bagState[0][7].stackCount = 10
		markBagsDirty()
		ns.MarketScan.HandleEvent("BAG_UPDATE_DELAYED")

		-- (c) Final post: 0 left in bags -> done + muted grayscale icon/name + tooltip
		of.SetSellItemQty(pIdx, 10)
		check(of.PostSellItem(pIdx) == true, "#418(c): Started final batch post (10 of 10)")
		bagState[0][7] = nil
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 55903)
		tab.Render()
		check(sl.items[pIdx].status == "done" and sl.items[pIdx].remaining == 0 and sl.items[pIdx].inBags == 0,
			"#418(c): Posting last 10 clears item to status='done', remaining=0, inBags=0")
		check(iconTex:GetTexture() == 134400 and iconTex._desaturated == true
			and iconTex._vertexColor and math.abs(iconTex._vertexColor[1] - 0.62) < 0.02
			and math.abs(iconTex._vertexColor[4] - 0.72) < 0.02,
			"#418(c): Grayscale cleared slot preserves real item icon with SetDesaturated(true) and muted gray vertex color")
		check(stripColors(tab.activeFs:GetText()) == "Bag Herb D"
			and (tab.activeFs:GetText():find("|cff8e9299", 1, true) ~= nil or tab.activeFs:GetText():find("|cff5e626a", 1, true) ~= nil)
			and stripColors(tab.zone1EyebrowFs:GetText()) == "SELECTED ITEM (EMPTY)"
			and stripColors(tab.spotSubFs:GetText()) == "In Bags: 0  |  Empty (All Posted)",
			"#418(c): Grayscale cleared slot displays muted item name, SELECTED ITEM (EMPTY), and In Bags: 0 | Empty (All Posted)")
		if _G.GameTooltip and tab.iconDropBtn:GetScript("OnEnter") then
			_G.GameTooltip:ClearLines()
			tab.iconDropBtn:GetScript("OnEnter")(tab.iconDropBtn)
			local tipJoined = table.concat(_G.GameTooltip._lines or {}, "\n")
			check(tipJoined:find("0 left in bags", 1, true) ~= nil,
				"#418(c): Grayscale cleared slot tooltip explains '0 left in bags'")
		end

		-- (d) Re-staging a new item resets SetDesaturated(false) and SetVertexColor(1,1,1,1)
		bagState[0][2] = { itemID = 81002, stackCount = 3, isLocked = false, isBound = false,
			hyperlink = "|cff1eff00|Hitem:81002::::::::60:::::::|h[Daily Elixir B]|h|r" }
		markBagsDirty()
		of.AddBagItemToSell(81002, 3)
		sl.activeIndex = #sl.items
		tab.Render()
		check(iconTex._desaturated == false and iconTex._vertexColor
			and iconTex._vertexColor[1] == 1 and iconTex._vertexColor[2] == 1
			and iconTex._vertexColor[3] == 1 and iconTex._vertexColor[4] == 1,
			"#418(d): Re-staging item after grayscale clear resets SetDesaturated(false) and SetVertexColor(1,1,1,1)")
		check(stripColors(tab.zone1EyebrowFs:GetText()) == "SELECTED ITEM"
			and stripColors(tab.activeFs:GetText()) == "Daily Elixir B",
			"#418(d): Re-staging item restores SELECTED ITEM eyebrow and new item title")

		iconTex.SetDesaturated = origDesat
		bagState[0][2] = nil
		bagState[0][7] = nil
		sl.items = {}
		sl.activeIndex = nil
		markBagsDirty()
	end

	-- Repeat/Partial Post Stay-Selected Regressions (sync bag decrement, commodity link mismatch, non-commodity uniqueID vs suffixID, transient IsSellItemValid, locked split BAG_UPDATE_DELAYED)
	do
		tab.SelectTab()
		sl.items = {}
		sl.activeIndex = nil
		sl.pendingPost = nil
		sl.pendingSearch = nil
		sl.warningConfirm = nil
		sl.lastItemInfo = nil

		-- (1) Synchronous bag decrement inside PostCommodity (20 -> 10 on post 10; 2 -> 1 on post 1) must NOT double-subtract
		local origPostComm = _G.C_AuctionHouse.PostCommodity
		_G.C_AuctionHouse.PostCommodity = function(loc, dur, qty, unitPrice)
			local slot = loc and bagState[loc.bagID] and bagState[loc.bagID][loc.slotIndex]
			if slot then
				local rem = (slot.stackCount or 1) - (qty or 1)
				if rem <= 0 then
					bagState[loc.bagID][loc.slotIndex] = nil
				else
					slot.stackCount = rem
				end
				markBagsDirty()
			end
			return origPostComm(loc, dur, qty, unitPrice)
		end

		bagState[0][7] = { itemID = 81004, stackCount = 20, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:81004::::::::60:::::::|h[Bag Herb D]|h|r" }
		markBagsDirty()
		of.AddBagItemToSell(81004, 10)
		local sIdx = #sl.items
		sl.activeIndex = sIdx
		of.SetSellItemPrice(sIdx, 25000, 0)
		tab.Render()
		check(of.PostSellItem(sIdx) == true, "Repeat-post(1a): Started 10-of-20 post with sync bag decrement")
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56201)
		tab.Render()
		check(sl.items[sIdx].status ~= "done" and sl.items[sIdx].remaining == 10 and sl.items[sIdx].inBags == 10
			and sl.items[sIdx].postQty == 10 and sl.activeIndex == sIdx
			and tab.postBtn:IsEnabled() and stripColors(tab.zone1EyebrowFs:GetText()) == "SELECTED ITEM",
			"Repeat-post(1a): Sync decrement 20->10 keeps item selected with remaining=10, inBags=10, postQty=10")

		sl.items = {}
		sl.activeIndex = nil
		sl.pendingSearch = nil
		bagState[0][7] = { itemID = 81004, stackCount = 2, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:81004::::::::60:::::::|h[Bag Herb D]|h|r" }
		markBagsDirty()
		of.AddBagItemToSell(81004, 1)
		sIdx = #sl.items
		of.SetSellItemPrice(sIdx, 25000, 0)
		check(of.PostSellItem(sIdx) == true, "Repeat-post(1b): Started 1-of-2 post with sync bag decrement")
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56202)
		tab.Render()
		check(sl.items[sIdx].status ~= "done" and sl.items[sIdx].remaining == 1 and sl.items[sIdx].inBags == 1
			and sl.items[sIdx].postQty == 1 and sl.activeIndex == sIdx and tab.postBtn:IsEnabled(),
			"Repeat-post(1b): Sync decrement 2->1 keeps item selected instead of clearing")
		check(of.PostSellItem(sIdx) == true, "Repeat-post(1c): Started final 1-of-1 post with sync bag decrement")
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56203)
		tab.Render()
		check(sl.items[sIdx].status == "done" and sl.items[sIdx].remaining == 0 and sl.items[sIdx].inBags == 0,
			"Repeat-post(1c): Final sync decrement 1->0 marks item done cleanly")
		_G.C_AuctionHouse.PostCommodity = origPostComm

		-- (2) Multi-stack commodity with differing hyperlink metadata (linkLevel=60 vs linkLevel=1:259)
		sl.items = {}
		sl.activeIndex = nil
		sl.pendingSearch = nil
		bagState[0][7] = { itemID = 81004, stackCount = 5, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:81004::::::::60:::::::|h[Bag Herb D]|h|r" }
		bagState[0][6] = { itemID = 81004, stackCount = 5, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:81004::::::::1:259::::::|h[Bag Herb D]|h|r" }
		markBagsDirty()
		of.AddBagItemToSell(81004, 5, { itemLink = bagState[0][7].hyperlink })
		local cIdx = #sl.items
		check(sl.items[cIdx].inBags == 10 and of.GetSellPostLimit(sl.items[cIdx]) == 10,
			"Repeat-post(2): Commodity counts both stacks (inBags=10) despite link metadata differences")
		of.SetSellItemPrice(cIdx, 25000, 0)
		of.SetSellItemQty(cIdx, 5)
		check(of.PostSellItem(cIdx) == true, "Repeat-post(2): Started post of first stack (5)")
		bagState[0][7] = nil
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56204)
		tab.Render()
		check(sl.items[cIdx].status ~= "done" and sl.items[cIdx].remaining == 5 and sl.items[cIdx].inBags == 5
			and sl.items[cIdx].postQty == 5 and sl.activeIndex == cIdx,
			"Repeat-post(2): Posting stack 1 keeps stack 2 (differing hyperlink) selected with remaining=5, inBags=5")
		bagState[0][6] = nil
		markBagsDirty()

		-- (3) Identical non-commodities with distinct per-instance uniqueIDs vs distinct suffixID variants
		sl.items = {}
		sl.activeIndex = nil
		sl.pendingSearch = nil
		bagState[0][3] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
			hyperlink = "|cff0070dd|Hitem:81005:0:0:0:0:0:-42:2001:60:::::::|h[Tempered Blade]|h|r" }
		bagState[0][4] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
			hyperlink = "|cff0070dd|Hitem:81005:0:0:0:0:0:0:1001:60:::::::|h[Tempered Blade]|h|r" }
		bagState[0][5] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
			hyperlink = "|cff0070dd|Hitem:81005:0:0:0:0:0:0:1002:60:::::::|h[Tempered Blade]|h|r" }
		bagState[0][6] = { itemID = 81005, stackCount = 1, isLocked = false, isBound = false,
			hyperlink = "|cff0070dd|Hitem:81005:0:0:0:0:0:0:1003:60:::::::|h[Tempered Blade]|h|r" }
		markBagsDirty()
		local bagList = of.ScanSellableBags()
		local baseTileCount, suffixTileCount = 0, 0
		for _, br in ipairs(bagList) do
			if br.itemID == 81005 then
				if br.itemLink and br.itemLink:find(":-42:", 1, true) then
					suffixTileCount = br.totalCount
				else
					baseTileCount = br.totalCount
				end
			end
		end
		check(baseTileCount == 3 and suffixTileCount == 1,
			"Repeat-post(3): Groups 3 uniqueID copies into 1 bag tile while keeping -42 suffix separate")

		of.AddBagItemToSell(81005, nil, { name = "Tempered Blade", itemLink = bagState[0][4].hyperlink, classID = 2, itemLevel = 58, quality = 3, useDefaultQty = true })
		local ncIdx = #sl.items
		check(sl.items[ncIdx].inBags == 3 and of.GetSellPostLimit(sl.items[ncIdx]) == 3 and of.GetSellPostQty(sl.items[ncIdx]) == 1,
			"Repeat-post(3): Staged non-commodity sees all 3 identical copies and defaults postQty=1")
		of.SetSellItemPrice(ncIdx, 90000, 0)
		check(of.PostSellItem(ncIdx) == true, "Repeat-post(3): Posted 1st of 3 identical non-commodities")
		bagState[0][4] = nil
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56205)
		tab.Render()
		check(sl.items[ncIdx].status ~= "done" and sl.items[ncIdx].remaining == 2 and sl.items[ncIdx].inBags == 2
			and sl.items[ncIdx].postQty == 1 and sl.activeIndex == ncIdx
			and sl.items[ncIdx].itemLink ~= "|cff0070dd|Hitem:81005:0:0:0:0:0:0:1001:60:::::::|h[Tempered Blade]|h|r",
			"Repeat-post(3): 1st non-commodity post keeps item selected (remaining=2) and refreshes itemLink to remaining copy")
		check(of.PostSellItem(ncIdx) == true, "Repeat-post(3): Posted 2nd of 3 identical non-commodities")
		bagState[0][5] = nil
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56206)
		tab.Render()
		check(sl.items[ncIdx].status ~= "done" and sl.items[ncIdx].remaining == 1 and sl.items[ncIdx].inBags == 1
			and sl.items[ncIdx].postQty == 1 and sl.activeIndex == ncIdx,
			"Repeat-post(3): 2nd non-commodity post keeps last copy selected (remaining=1)")
		check(of.PostSellItem(ncIdx) == true, "Repeat-post(3): Posted 3rd of 3 identical non-commodities")
		bagState[0][6] = nil
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56207)
		tab.Render()
		check(sl.items[ncIdx].status == "done" and sl.items[ncIdx].remaining == 0 and sl.items[ncIdx].inBags == 0,
			"Repeat-post(3): 3rd non-commodity post finishes cleanly (status='done', remaining=0)")
		bagState[0][3] = nil
		markBagsDirty()

		-- (4) Transient IsSellItemValid == false during AUCTION_HOUSE_AUCTION_CREATED on a partial post
		sl.items = {}
		sl.activeIndex = nil
		sl.pendingSearch = nil
		bagState[0][7] = { itemID = 81004, stackCount = 20, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:81004::::::::60:::::::|h[Bag Herb D]|h|r" }
		markBagsDirty()
		of.AddBagItemToSell(81004, 5)
		local vIdx = #sl.items
		of.SetSellItemPrice(vIdx, 25000, 0)
		check(of.PostSellItem(vIdx) == true, "Repeat-post(4): Started partial post before transient IsSellItemValid=false")
		mockSellValidByID[81004] = false
		bagState[0][7].stackCount = 15
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56208)
		mockSellValidByID[81004] = nil
		tab.Render()
		check(sl.items[vIdx].status ~= "done" and sl.items[vIdx].remaining == 15 and sl.items[vIdx].inBags == 15
			and sl.items[vIdx].postQty == 5 and sl.activeIndex == vIdx,
			"Repeat-post(4): Transient IsSellItemValid=false during AUCTION_HOUSE_AUCTION_CREATED keeps partial post selected")

		-- (5) Intermediate BAG_UPDATE_DELAYED while split stack is still isLocked=true preserves postQty=5 and _bagLagCap
		sl.items = {}
		sl.activeIndex = nil
		sl.pendingSearch = nil
		bagState[0][7] = { itemID = 81004, stackCount = 20, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:81004::::::::60:::::::|h[Bag Herb D]|h|r" }
		markBagsDirty()
		of.AddBagItemToSell(81004, 5)
		local lIdx = #sl.items
		of.SetSellItemQty(lIdx, 5)
		of.SetSellItemPrice(lIdx, 25000, 0)
		check(of.PostSellItem(lIdx) == true, "Repeat-post(5): Started partial post before locked BAG_UPDATE_DELAYED")
		bagState[0][7].isLocked = true
		bagState[0][7].stackCount = 20
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56209)
		check(sl.items[lIdx].remaining == 15 and sl.items[lIdx].inBags == 15 and sl.items[lIdx]._bagLagCap == 15
			and sl.items[lIdx].postQty == 5,
			"Repeat-post(5): Pre-event locked completion sets remaining=15, _bagLagCap=15, postQty=5")
		bagState[0][7].stackCount = 15
		markBagsDirty()
		ns.MarketScan.HandleEvent("BAG_UPDATE_DELAYED")
		tab.Render()
		check(sl.items[lIdx]._bagLagCap == 15 and sl.items[lIdx].inBags == 15 and sl.items[lIdx].postQty == 5
			and sl.items[lIdx].status ~= "done" and sl.activeIndex == lIdx,
			"Repeat-post(5): Intermediate BAG_UPDATE_DELAYED while locked preserves _bagLagCap=15 and postQty=5")
		bagState[0][7].isLocked = false
		markBagsDirty()
		ns.MarketScan.HandleEvent("BAG_UPDATE_DELAYED")
		tab.Render()
		local postQUnlock, limUnlock = of.GetSellPostQty(sl.items[lIdx])
		check(postQUnlock == 5 and limUnlock == 15 and sl.items[lIdx]._bagLagCap == nil and tab.postBtn:IsEnabled(),
			"Repeat-post(5): Unlocking stack clears _bagLagCap and keeps GetSellPostQty=5, limit=15")

		mockSellValidByID[81004] = nil
		bagState[0][3] = nil
		bagState[0][4] = nil
		bagState[0][5] = nil
		bagState[0][6] = nil
		bagState[0][7] = nil
		sl.items = {}
		sl.activeIndex = nil
		sl.pendingPost = nil
		sl.pendingSearch = nil
		sl.warningConfirm = nil
		sl.lastItemInfo = nil
		markBagsDirty()
	end

	-- MM Sell Unit Price Update Bug Fix regressions (Pristine Leather partial-stack post, row click sync, undercut recalc, Refresh reset, pill width, restore)
	do
		tab.SelectTab()
		tab.SetSubTab("prices")
		sl.items = {}
		sl.activeIndex = nil
		sl.pendingPost = nil
		sl.pendingSearch = nil
		sl.warningConfirm = nil
		itemMetaMap[81011] = { name = "Pristine Leather", quality = 1, itemLevel = 1, maxStack = 1000, sellPrice = 50, classID = 7, isReagent = true }
		bagState[0][7] = { itemID = 81011, stackCount = 466, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:81011::::::::60:::::::|h[Pristine Leather]|h|r" }
		markBagsDirty()

		of.AddBagItemToSell(81011, 100, { name = "Pristine Leather" })
		local plIdx = #sl.items
		sl.activeIndex = plIdx
		of.SetSellUndercutMode("1c")
		mockCommLadder[81011] = {
			{ unitPrice = 274, quantity = 50, numOwnerItems = 50, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
			{ unitPrice = 300, quantity = 200, numOwnerItems = 0, containsOwnerItem = false, owners = { "LeatherRival" }, totalNumberOfOwners = 2 },
		}
		ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81011)

		-- Verify priceSrcPill width in wide (76px) and compact (66px) layouts so "Own Top" never truncates
		tab.topBar:SetWidth(1048)
		tab.Render()
		check(tab.sellPriceSrcPill:GetWidth() == 76 and stripColors(tab.sellPriceSrcFs:GetText()) == "Own Top",
			"Sell price fix: Wide sellPriceSrcPill is 76px wide and displays 'Own Top', got w="
				.. tostring(tab.sellPriceSrcPill:GetWidth()) .. " txt=" .. tostring(stripColors(tab.sellPriceSrcFs:GetText())))
		check(tab.sellPriceGBox:GetText() == "0" and tab.sellPriceSBox:GetText() == "2" and tab.sellPriceCBox:GetText() == "74",
			"Sell price fix: Initial Own Top price populates 0g 2s 74c")
		tab.topBar:SetWidth(768)
		tab.Render()
		check(tab.sellPriceSrcPill:GetWidth() == 66,
			"Sell price fix: Compact sellPriceSrcPill widens to 66px, got w=" .. tostring(tab.sellPriceSrcPill:GetWidth()))
		tab.topBar:SetWidth(1048)
		tab.Render()

		-- Click row 2 (300c = 3s 00c) even while an EditBox reports lagging focus -> updates G/S/C immediately to 0/2/99 and highlights row 2
		local origGHasFocus = tab.sellPriceGBox.HasFocus
		local origGClearFocus = tab.sellPriceGBox.ClearFocus
		tab.sellPriceGBox.HasFocus = function() return true end
		tab.sellPriceGBox.ClearFocus = function() end
		tab.sellPriceGBox:SetText("99")
		tab.sellPricesRows[2]:Click("LeftButton")
		tab.sellPriceGBox.HasFocus = origGHasFocus
		tab.sellPriceGBox.ClearFocus = origGClearFocus
		check(sl.items[plIdx].customPrice == 299 and sl.items[plIdx].selectedListingPrice == 300
			and sl.items[plIdx].selectedListingForceMatch == false and sl.items[plIdx].selectedListingIsOwn == false,
			"Sell price fix: Clicking 300c competitor row sets customPrice=299 and selectedListingPrice=300")
		check(tab.sellPriceGBox:GetText() == "0" and tab.sellPriceSBox:GetText() == "2" and tab.sellPriceCBox:GetText() == "99"
			and stripColors(tab.sellPriceSrcFs:GetText()) == "Custom",
			"Sell price fix: Clicking 300c row updates G/S/C boxes immediately to 0/2/99 even under lagging EditBox focus")
		check(tab.sellPricesRows[2]._isSelected == true and tab.sellPricesRows[2].selBar and tab.sellPricesRows[2].selBar:IsShown()
			and tab.sellPricesRows[1]._isSelected == false and tab.sellPricesRows[1].selBar and not tab.sellPricesRows[1].selBar:IsShown(),
			"Sell price fix: Selected 300c row shows warm-gold selection indicator while unselected own row stays clean")

		-- Partial stack post (100 of 466) preserves customPrice=299 and selectedListingPrice=300 across post_refresh
		postCommCalls = {}
		of.SetSellItemQty(plIdx, 100)
		tab.postBtn:Click("LeftButton")
		check(#postCommCalls == 1 and postCommCalls[1].qty == 100 and postCommCalls[1].unitPrice == 299,
			"Sell price fix: Partial stack post submits 100x at 299c")
		bagState[0][7].stackCount = 366
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56101)
		check(sl.items[plIdx].remaining == 366 and sl.items[plIdx].postQty == 100
			and sl.items[plIdx].customPrice == 299 and sl.items[plIdx].selectedListingPrice == 300,
			"Sell price fix: Partial stack completion (stayOnItem=true) preserves customPrice=299 and selectedListingPrice=300")
		-- post_refresh ladder returns with Own Top still at 274c + newly posted 299c + rival at 300c
		mockCommLadder[81011] = {
			{ unitPrice = 274, quantity = 50, numOwnerItems = 50, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
			{ unitPrice = 299, quantity = 100, numOwnerItems = 100, containsOwnerItem = true, owners = { "player" }, totalNumberOfOwners = 1 },
			{ unitPrice = 300, quantity = 200, numOwnerItems = 0, containsOwnerItem = false, owners = { "LeatherRival" }, totalNumberOfOwners = 2 },
		}
		ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81011)
		check(sl.items[plIdx].liveUnit == 274 and sl.items[plIdx].liveIsOwn == true
			and sl.items[plIdx].customPrice == 299 and sl.items[plIdx].selectedListingPrice == 300,
			"Sell price fix: post_refresh does NOT revert customPrice=299 back to liveUnit=274 Own Top")
		check(tab.sellPriceGBox:GetText() == "0" and tab.sellPriceSBox:GetText() == "2" and tab.sellPriceCBox:GetText() == "99",
			"Sell price fix: Unit Price boxes remain 0g 2s 99c after post_refresh")
		check(tab.sellPricesRows[3]._isSelected == true and tab.sellPricesRows[3].selBar:IsShown()
			and tab.sellPricesRows[1]._isSelected == false and tab.sellPricesRows[2]._isSelected == false,
			"Sell price fix: Highlight tracks 300c listing row cleanly after ladder shifts to row 3")

		-- Undercut rule changes recalculate from selectedListingPrice (300c): -1c -> match -> -1s -> -1% -> cycle
		tab.sellUcBtns[1]:Click("LeftButton")
		check(sl.undercutMode == "match" and sl.items[plIdx].customPrice == 300
			and tab.sellPriceGBox:GetText() == "0" and tab.sellPriceSBox:GetText() == "3" and tab.sellPriceCBox:GetText() == "0",
			"Sell price fix: Switching rule -1c -> match recalculates selectedListingPrice 300c -> 300c (0/3/0)")
		tab.sellUcBtns[3]:Click("LeftButton")
		check(sl.undercutMode == "1s" and sl.items[plIdx].customPrice == 200
			and tab.sellPriceGBox:GetText() == "0" and tab.sellPriceSBox:GetText() == "2" and tab.sellPriceCBox:GetText() == "0",
			"Sell price fix: Switching rule match -> -1s recalculates selectedListingPrice 300c -> 200c (0/2/0)")
		tab.sellUcBtns[4]:Click("LeftButton")
		check(sl.undercutMode == "pct" and sl.items[plIdx].customPrice == 297
			and tab.sellPriceGBox:GetText() == "0" and tab.sellPriceSBox:GetText() == "2" and tab.sellPriceCBox:GetText() == "97",
			"Sell price fix: Switching rule -1s -> -1% recalculates selectedListingPrice 300c -> 297c (0/2/97)")
		of.CycleSellUndercutMode()
		of.CycleSellUndercutMode()
		tab.Render()
		check(sl.undercutMode == "1c" and sl.items[plIdx].customPrice == 299
			and tab.sellPriceGBox:GetText() == "0" and tab.sellPriceSBox:GetText() == "2" and tab.sellPriceCBox:GetText() == "99",
			"Sell price fix: CycleSellUndercutMode (pct -> match -> 1c) recalculates selectedListingPrice 300c -> 299c")

		-- Shift-click exact match, own-row click, and manual typed price are NOT altered by undercut mode changes
		mockShift = true
		tab.sellPricesRows[3]:Click("LeftButton")
		mockShift = false
		check(sl.items[plIdx].customPrice == 300 and sl.items[plIdx].selectedListingForceMatch == true,
			"Sell price fix: Shift-clicking 300c row sets selectedListingForceMatch=true")
		of.SetSellUndercutMode("1s")
		check(sl.items[plIdx].customPrice == 300,
			"Sell price fix: Undercut change preserves exact Shift-clicked listing price (300c)")
		tab.sellPricesRows[1]:Click("LeftButton")
		check(sl.items[plIdx].customPrice == 274 and sl.items[plIdx].selectedListingIsOwn == true
			and tab.sellPricesRows[1]._isSelected == true and tab.sellPricesRows[1].selBar:IsShown(),
			"Sell price fix: Clicking own 274c row keeps own highlight + shows gold accent bar and sets selectedListingIsOwn=true")
		of.SetSellUndercutMode("1c")
		check(sl.items[plIdx].customPrice == 274,
			"Sell price fix: Undercut change preserves clicked own listing price (274c)")
		of.SetSellItemPrice(plIdx, 450, nil)
		check(sl.items[plIdx].customPrice == 450 and sl.items[plIdx].selectedListingPrice == nil
			and tab.sellPricesRows[1]._isSelected == false and tab.sellPricesRows[3]._isSelected == false,
			"Sell price fix: Manual SetSellItemPrice clears selectedListingPrice and removes row highlight")
		of.SetSellUndercutMode("1s")
		check(sl.items[plIdx].customPrice == 450,
			"Sell price fix: Undercut change preserves manual customPrice (450c) when selectedListingPrice is nil")

		-- RefreshSellSearch resets customPrice + selectedListingPrice back to live AH lowest (274c Own Top)
		of.SetSellUndercutMode("1c")
		tab.sellPricesRows[3]:Click("LeftButton")
		check(sl.items[plIdx].customPrice == 299 and sl.items[plIdx].selectedListingPrice == 300,
			"Sell price fix: Re-selecting 300c row restores customPrice=299 before Refresh test")
		searchCalls = {}
		tab.sellRefreshBtn:Click("LeftButton")
		check(sl.items[plIdx].customPrice == nil and sl.items[plIdx].selectedListingPrice == nil and #searchCalls >= 1,
			"Sell price fix: RefreshSellSearch clears customPrice and selectedListingPrice and dispatches live scan")
		check(tab.sellPriceGBox:GetText() == "0" and tab.sellPriceSBox:GetText() == "2" and tab.sellPriceCBox:GetText() == "74"
			and stripColors(tab.sellPriceSrcFs:GetText()) == "Own Top"
			and tab.sellPricesRows[3]._isSelected == false and not tab.sellPricesRows[3].selBar:IsShown(),
			"Sell price fix: Refresh immediately resets Unit Price boxes to live AH lowest 0/2/74 (Own Top) and clears highlight")
		ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 81011)
		check((of.ComputeSellUnitPrice(sl.items[plIdx])) == 274,
			"Sell price fix: Completed Refresh scan stays on live AH lowest (274c)")

		-- SelectSellItem & RestoreState handle selectedListingPrice cleanly
		tab.sellPricesRows[3]:Click("LeftButton")
		bagState[0][2] = { itemID = 81002, stackCount = 3, isLocked = false, isBound = false,
			hyperlink = "|cff1eff00|Hitem:81002::::::::60:::::::|h[Daily Elixir B]|h|r" }
		markBagsDirty()
		of.AddBagItemToSell(81002, 3)
		local secondIdx = #sl.items
		sl.items[secondIdx].customPrice = nil
		sl.items[secondIdx].selectedListingPrice = 9999
		of.SelectSellItem(secondIdx)
		check(sl.items[secondIdx].selectedListingPrice == nil,
			"Sell price fix: SelectSellItem clears stale selectedListingPrice when customPrice is nil")
		of.SelectSellItem(plIdx)
		check(sl.items[plIdx].customPrice == 299 and sl.items[plIdx].selectedListingPrice == 300,
			"Sell price fix: SelectSellItem preserves valid customPrice and selectedListingPrice when switching back")
		local snapSell = of.SerializeState()
		snapSell.stages.sell.items[secondIdx].selectedListingPrice = 8888
		of.RestoreState(snapSell)
		sl = of.GetState().stages.sell
		check(sl.items[plIdx].customPrice == 299 and sl.items[plIdx].selectedListingPrice == 300
			and sl.items[plIdx].selectedListingForceMatch == false and sl.items[plIdx].selectedListingIsOwn == false
			and sl.items[secondIdx].selectedListingPrice == nil,
			"Sell price fix: RestoreState preserves valid selectedListingPrice and strips stale selectedListingPrice without customPrice")
		of.RemoveSellItem(secondIdx)

		-- Final remaining stack post (366 of 366 -> remainingBags == 0, stayOnItem == false) clears customPrice & selectedListingPrice
		sl.pendingSearch = nil
		of.SetSellItemQty(plIdx, 366)
		postCommCalls = {}
		tab.postBtn:Click("LeftButton")
		check(#postCommCalls == 1 and postCommCalls[1].qty == 366 and postCommCalls[1].unitPrice == 299,
			"Sell price fix: Final stack post submits remaining 366x at 299c")
		bagState[0][7] = nil
		markBagsDirty()
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 56102)
		check(sl.items[plIdx].status == "done" and sl.items[plIdx].customPrice == nil
			and sl.items[plIdx].selectedListingPrice == nil and sl.items[plIdx].selectedListingForceMatch == nil
			and sl.items[plIdx].selectedListingIsOwn == nil,
			"Sell price fix: Finishing final stack (stayOnItem=false) clears customPrice and selectedListing metadata")

		bagState[0][2] = nil
		bagState[0][7] = nil
		mockCommLadder[81011] = nil
		itemMetaMap[81011] = nil
		sl.items = {}
		sl.activeIndex = nil
		sl.pendingSearch = nil
		markBagsDirty()
	end

	-- Cleanup
	tab.HideTab()
	_G.C_AuctionHouse = origAH
	_G.C_Container = origCCont
	_G.AuctionHouseFrame = origAHF
	_G.MerchantFrame = origMF
	_G.ItemLocation = origIL
	_G.GetTime = origGetTime
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	_G.GetItemInfo = origGetItemInfo
	_G.C_Item = origCItem
	_G.SetOverrideBindingClick = origSetOverrideClick
	_G.ClearOverrideBindings = origClearOverride
	_G.InCombatLockdown = origInCombat
	_G.IsShiftKeyDown = origShiftDown
	_G.GetMoney = origGetMoney
end
runStage5AuctionatorParityTests()

---------------------------------------------------------------------------------------------------
-- 14. Audit Fixes Regressions (#46 Backend + #47 UI/Events + #48 Live-WoW Scan Timeout)
---------------------------------------------------------------------------------------------------
local function runAuditFix46_47_48Regressions()
	local of = app.orderFlow
	local origAH = _G.C_AuctionHouse
	local origAHF = _G.AuctionHouseFrame
	local origMF = _G.MerchantFrame
	local origBF = _G.BankFrame
	local origTSF = _G.TradeSkillFrame
	local origCF = _G.CraftFrame
	local origCCont = _G.C_Container
	local origIL = _G.ItemLocation
	local origGetTime = _G.GetTime
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origInCombat = _G.InCombatLockdown
	local origEnum = _G.Enum
	local origGetMNum, origGetMID, origGetMLink, origGetMInfo, origGetMMax, origBuyM =
		_G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemLink, _G.GetMerchantItemInfo, _G.GetMerchantItemMaxStack, _G.BuyMerchantItem
	local origCMerchant = _G.C_MerchantFrame
	local origCTrade = _G.C_TradeSkillUI
	local origMoney = _G.GetMoney
	local origSearchAH = app.searchAH
	local origGetBag = app.getBagCountByID

	local mockNow = 50000
	_G.GetTime = function() return mockNow end
	local scheduledTimers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			scheduledTimers[#scheduledTimers + 1] = { at = mockNow + (tonumber(delay) or 0), fn = fn }
		end
	end
	local function advanceTimers(sec)
		mockNow = mockNow + sec
		local keep = {}
		local run = {}
		for _, t in ipairs(scheduledTimers) do
			if t.at <= mockNow then run[#run + 1] = t.fn else keep[#keep + 1] = t end
		end
		scheduledTimers = keep
		for _, fn in ipairs(run) do fn() end
	end

	local ahOpen = true
	local ahFrame = CreateFrame("Frame", "Audit46AHFrame", UIParent)
	ahFrame.IsShown = function() return ahOpen end
	_G.AuctionHouseFrame = ahFrame
	local mfFrame = CreateFrame("Frame", "Audit46MerchantFrame", UIParent); mfFrame:Hide()
	_G.MerchantFrame = mfFrame
	local bfFrame = CreateFrame("Frame", "Audit46BankFrame", UIParent); bfFrame:Hide()
	_G.BankFrame = bfFrame
	local tsfFrame = CreateFrame("Frame", "Audit46TSF", UIParent); tsfFrame:Hide()
	_G.TradeSkillFrame = tsfFrame
	local cfFrame = CreateFrame("Frame", "Audit46CF", UIParent); cfFrame:Hide()
	_G.CraftFrame = cfFrame
	local mockCombat = false
	_G.InCombatLockdown = function() return mockCombat end
	_G.GetMoney = function() return 9000000 end
	_G.Enum = {
		PlayerInteractionType = { Merchant = 5, Banker = 8, CharacterBanker = 8, MailInfo = 17 },
		AuctionHouseSortOrder = { Price = 0, Buyout = 4 },
		BagIndex = { CharacterBankTab_1 = 6 },
	}

	local bagState = { [0] = {}, [6] = {} }
	local bankMainSlots = 0
	local usedVendorSlots = {}
	_G.C_Container = {
		GetContainerNumSlots = function(b)
			if b == -1 then return bankMainSlots end
			if b == 0 then return 8 end
			if b == 6 then return 4 end
			return 0
		end,
		GetContainerNumFreeSlots = function(b)
			if b == 0 then return 4, 0 end
			return 0, 0
		end,
		GetContainerItemInfo = function(b, s)
			return bagState[b] and bagState[b][s] or nil
		end,
		UseContainerItem = function(b, s)
			usedVendorSlots[#usedVendorSlots + 1] = { bag = b, slot = s }
		end,
	}
	_G.ItemLocation = {
		CreateFromBagAndSlot = function(a, b, c)
			local bag, slot
			if type(a) == "table" then bag, slot = b, c else bag, slot = a, b end
			return { bagID = bag, slotIndex = slot }
		end,
	}
	app.getBagCountByID = function(id)
		local total = 0
		for s = 1, 8 do
			local it = bagState[0][s]
			if it and it.itemID == id then total = total + (it.stackCount or 1) end
		end
		return total
	end

	local commLadder = {}
	local itemLadder = {}
	local keyInfoMap = {}
	local searchLog = {}
	local mockAH = {
		IsThrottledMessageSystemReady = function() return true end,
		GetItemKeyFromItem = function(loc)
			local info = bagState[loc.bagID] and bagState[loc.bagID][loc.slotIndex]
			if info and info.itemID then return { itemID = info.itemID, itemLevel = info.itemLevel or 0, itemSuffix = 0 } end
			return nil
		end,
		GetItemKeyInfo = function(key)
			return key and keyInfoMap[key.itemID] or nil
		end,
		SendSellSearchQuery = function(key, sorts, minLvl)
			searchLog[#searchLog + 1] = { fn = "SendSellSearchQuery", itemID = key and key.itemID, sortOrder = sorts and sorts[1] and sorts[1].sortOrder }
		end,
		SendSearchQuery = function(key, sorts, minLvl)
			searchLog[#searchLog + 1] = { fn = "SendSearchQuery", itemID = key and key.itemID, sortOrder = sorts and sorts[1] and sorts[1].sortOrder }
		end,
		GetNumCommoditySearchResults = function(id) return commLadder[id] and #commLadder[id] or 0 end,
		GetCommoditySearchResultInfo = function(id, idx) return commLadder[id] and commLadder[id][idx] or nil end,
		GetNumItemSearchResults = function(key)
			local id = type(key) == "table" and key.itemID or key
			return itemLadder[id] and #itemLadder[id] or 0
		end,
		GetItemSearchResultInfo = function(key, idx)
			local id = type(key) == "table" and key.itemID or key
			return itemLadder[id] and itemLadder[id][idx] or nil
		end,
		IsSellItemValid = function(loc)
			local info = bagState[loc.bagID] and bagState[loc.bagID][loc.slotIndex]
			return info ~= nil and not info.isBound and info.ahValid ~= false
		end,
		CalculateItemDeposit = function() return 100 end,
		PostCommodity = function() return false end,
		PostItem = function() return false end,
		StartCommoditiesPurchase = function() end,
		ConfirmCommoditiesPurchase = function() end,
		CancelCommoditiesPurchase = function() end,
		PlaceBid = function() end,
	}
	_G.C_AuctionHouse = mockAH

	-- 1) #47 Blocker #1: cbNoticeFs / cbNoticeBar visible & tinted across stages, hides when empty
	of.LoadFromShoppingRows({
		{ name = "Audit Herb A", itemID = 92001, qty = 5, ahUnitPrice = 500 },
		{ name = "Audit Herb B", itemID = 92002, qty = 5, ahUnitPrice = 600 },
	}, { title = "Audit47 Notice & AH Test" })
	local openedIndices = {}
	app.searchAH = function(name, qty, itemID)
		openedIndices[#openedIndices + 1] = itemID
		return true
	end
	local ahSt = cb.GetState()
	ahSt.items[1].status = "done"; ahSt.items[1].remaining = 0; ahSt.items[1].bought = 5
	app.enterOrderFlowMode("ah")
	check(cb.GetState().activeIndex == 2 and openedIndices[#openedIndices] == 92002,
		"enterOrderFlowMode('ah') opens first pending item #2 (92002), not hardcoded #1")

	local ofSt = of.GetState()
	ofSt.notice = "Deposit too high for test"
	ofSt.noticeKind = "danger"
	modal.Render()
	check(modal.noticeBar:IsShown() and modal.noticeFs:IsShown()
		and stripColors(modal.noticeFs:GetText()) == "Deposit too high for test",
		"cbNoticeBar & cbNoticeFs display live danger notice text")
	local visWithNotice = modal.getVisCap(false, false)
	ofSt.notice = nil
	cb.GetState().notice = nil
	modal.Render()
	check(not modal.noticeBar:IsShown() and not modal.noticeFs:IsShown(),
		"cbNoticeBar & cbNoticeFs auto-hide when notice is cleared")
	local visNoNotice = modal.getVisCap(false, false)
	check(visWithNotice == visNoNotice - 1,
		"getVisCap(hasFilter, hasCap) auto-deducts 1 row when cbNoticeBar is shown (" .. tostring(visWithNotice) .. " vs " .. tostring(visNoNotice) .. ")")

	-- Stage 1 empty/done waiting banner guard + clearItemLiveAH + numOwnerItems subtraction + throttle recovery
	commLadder[92002] = { { unitPrice = 550, quantity = 5, numOwnerItems = 5 } }
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 92002)
	check(cb.GetState().items[2].liveUnit == nil,
		"Stage 1 commodity scan subtracts numOwnerItems and clears stale liveUnit when 0 buyable units remain")
	commLadder[92002] = { { unitPrice = 550, quantity = 6, numOwnerItems = 2 } }
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 92002)
	check(cb.GetState().items[2].liveAvailQty == 4 and cb.GetState().items[2].liveUnit == 550,
		"Stage 1 commodity scan subtracts 2 own items from 6 total -> liveAvailQty=4")
	commLadder[92002] = {}
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 92002)
	check(cb.GetState().items[2].liveUnit == nil and cb.GetState().items[2].liveAvailQty == nil,
		"Empty commodity search clears stale Stage 1 liveUnit/liveAvailQty")
	cb.GetState().items[2].status = "done"; cb.GetState().items[2].remaining = 0; cb.GetState().items[2].bought = 5
	ahOpen = false
	of.OnAuctionHouseClosed()
	modal.Render()
	check(not modal.waitingBanner:IsShown(), "Completed Stage 1 with AH closed does NOT show 'Please open Auction House to start.'")
	ahOpen = true
	of.OnAuctionHouseShow()

	-- 2) #47.3 Stage 2 Collect: '0 in Bank' warning tint + BANKFRAME_CLOSED / PLAYER_INTERACTION_MANAGER Forever Bank Tab scan
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "b1", name = "Bank Potion", itemID = 92100, spellID = 99100, prof = "alchemy", qty = 1,
			reagents = { { itemID = 92101, name = "Bank Herb", qty = 4 } } },
		{ indent = 1, mainGroupKey = "b1", name = "Bank Herb", itemID = 92101, qty = 0, ownedUsed = 4 },
	}, {
		title = "Stage 2 Bank Tab Test",
		ownershipProvider = function(id)
			if id == 92101 then return { bags = 0, bank = 4, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	bagState[6][1] = { itemID = 92101, stackCount = 4, isLocked = false,
		hyperlink = "|cffffffff|Hitem:92101::::::::60:::::::|h[Bank Herb]|h|r" }
	bankMainSlots = 0 -- Forever 16001 Character Bank Tabs only (BANK_CONTAINER -1 has 0 slots)
	bfFrame:Show()
	fireEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 8)
	check(app.atBank == true and of.GetState().env.atBank == true,
		"PLAYER_INTERACTION_MANAGER_FRAME_SHOW(CharacterBanker) sets app.atBank and env.atBank")
	-- Simulate 0 in bank to check warning tint on '0 in Bank'
	local colItem = of.GetState().stages.collect.items[1]
	colItem.availableHere = 0
	modal.Render()
	local liveTxt = modal.spotLiveFs:GetText() or ""
	check(liveTxt:find("0 in Bank", 1, true) ~= nil and not liveTxt:find("30d158", 1, true),
		"Stage 2 '0 in Bank' uses warning tint instead of green hexPositive, got: " .. tostring(liveTxt))
	-- Withdraw while bank is open fires PLAYERBANKSLOTS_CHANGED, then BANKFRAME_CLOSED preserves bank without scanning on close
	bagState[6][1] = { itemID = 92101, stackCount = 2, isLocked = false,
		hyperlink = "|cffffffff|Hitem:92101::::::::60:::::::|h[Bank Herb]|h|r" }
	fireEvent("PLAYERBANKSLOTS_CHANGED")
	advanceTimers(0.2)
	bagState[6][1] = nil
	bfFrame:Hide()
	fireEvent("BANKFRAME_CLOSED")
	check(app.atBank == false and app.char and app.char.bank and app.char.bank["Bank Herb"] == 2,
		"PLAYERBANKSLOTS_CHANGED captures Forever Character Bank Tab while open and BANKFRAME_CLOSED preserves bank without scanning on close")

	-- 3) #46 + #47.3 Stage 3 Vendor: 'Done' label, pack-rounded TOTAL COST, Buy All Here disabled when 0 stocked, isPurchasable==false blocked
	_G.GetMerchantNumItems = function() return 2 end
	_G.GetMerchantItemID = function(s) return s == 1 and 92201 or 92202 end
	_G.GetMerchantItemLink = function() return nil end
	_G.GetMerchantItemInfo = nil
	_G.GetMerchantItemMaxStack = function() return 20 end
	local vendBuys = {}
	_G.BuyMerchantItem = function(s, q) vendBuys[#vendBuys + 1] = { slot = s, qty = q } end
	_G.C_MerchantFrame = {
		GetItemInfo = function(slot)
			if slot == 1 then
				return { itemID = 92201, name = "Locked Pattern", price = 5000, stackCount = 1, numAvailable = -1, isPurchasable = false, hasExtendedCost = false }
			elseif slot == 2 then
				return { itemID = 92202, name = "Pack Vial", price = 1000, stackCount = 5, numAvailable = -1, isPurchasable = true, hasExtendedCost = false }
			end
		end,
	}
	of.LoadFromShoppingRows({
		{ name = "Locked Pattern", itemID = 92201, qty = 1, isVendor = true, vendorUnitPrice = 5000 },
	}, { title = "Vendor Locked Test" })
	of.SetActiveStage("vendor")
	mfFrame:Show()
	of.OnMerchantShow()
	modal.Render()
	check(modal.nextBtn:GetText() == "Done", "Stage 3 Vendor cbNextBtn renamed from 'Mark' to 'Done'")
	check(not modal.buyBtn:IsEnabled() and not modal.markBtn:IsEnabled(),
		"Stage 3 disables Buy and Buy All Here when only item is isPurchasable=false")
	local okLock, errLock = of.BuyVendorItem(1)
	check(okLock == false and errLock == "not_purchasable", "BuyVendorItem rejects isPurchasable=false with 'not_purchasable'")

	-- Pack-rounded TOTAL COST: need 3 of 5-pack @ 1000c (10s) -> 1 pack = 10s (NOT 6s)
	of.LoadFromShoppingRows({
		{ name = "Pack Vial", itemID = 92202, qty = 3, isVendor = true, vendorUnitPrice = 200 },
	}, { title = "Vendor Pack Cost Test" })
	of.SetActiveStage("vendor")
	of.OnMerchantShow()
	modal.Render()
	check(stripColors(modal.spotDiffFs:GetText()):find("10s", 1, true) ~= nil,
		"Stage 3 pack-sold TOTAL COST rounds up to full 5-pack cost (10s), got: " .. stripColors(modal.spotDiffFs:GetText()))
	check(modal.markBtn:IsEnabled(), "Stage 3 enables Buy All Here when stocked purchasable item is present")
	mfFrame:Hide()
	of.OnMerchantClosed()

	-- 4) #46 + #47.3 Stage 4 Craft: minimized spellcast tracking, interrupt reset, multi-output qty, combat banner, CraftFrame 1x, >4 reagents + overflow
	local eightReagents = {}
	for rIdx = 1, 8 do
		eightReagents[rIdx] = { itemID = 92310 + rIdx, name = "Reagent " .. rIdx, qty = 1 }
	end
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "c8", name = "Grand Elixir", itemID = 92300, spellID = 99300, prof = "alchemy", qty = 3, numMade = 2,
			reagents = eightReagents },
	}, { title = "Stage 4 Audit Test" })
	of.SetActiveStage("craft")
	-- Combat waiting banner
	mockCombat = true
	modal.Render()
	check((modal.waitingFs:GetText() or ""):find("Leave combat to open", 1, true) ~= nil,
		"Stage 4 waiting banner in combat displays 'Leave combat to open ...', got: " .. tostring(modal.waitingFs:GetText()))
	mockCombat = false
	-- Open Alchemy + check 6 reagents + '+2 more reagents' overflow in right drawer
	_G.C_TradeSkillUI = {
		GetBaseProfessionInfo = function() return { professionName = "Alchemy" } end,
	}
	tsfFrame:Show()
	of.OnTradeSkillShow()
	modal.SetExtended(true)
	modal.Render()
	check(modal.treeChainNodes[6] and modal.treeChainNodes[6]:IsShown(),
		"Stage 4 Reagents drawer renders up to 6 reagent nodes without truncating at 4")
	check(modal.treeChainOverflowFs and modal.treeChainOverflowFs:IsShown()
		and stripColors(modal.treeChainOverflowFs:GetText()):find("+2 more reagents", 1, true) ~= nil,
		"Stage 4 Reagents drawer shows '+2 more reagents' when recipe has 8 reagents")
	modal.SetExtended(false)
	-- Minimized Trade Strip still tracks UNIT_SPELLCAST_START/INTERRUPTED/SUCCEEDED + multi-output (numMade=2 -> 2 queued in Sell per craft!)
	modal:Hide()
	app._ahBuyingMode = false
	fireEvent("UNIT_SPELLCAST_START", "player", "cast-1", 99300)
	of.GetState().stages.craft.tasks[1].status = "active"
	fireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "cast-1", 99300)
	check(of.GetState().stages.craft.tasks[1].status == "pending"
		and (of.GetState().notice or ""):find("interrupted", 1, true) ~= nil,
		"UNIT_SPELLCAST_INTERRUPTED while minimized resets active craft to pending with notice")
	fireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 99300)
	check(of.GetState().stages.craft.tasks[1].completedCrafts == 1,
		"UNIT_SPELLCAST_SUCCEEDED tracks craft progress even when Trade Strip is hidden/minimized")
	local sellQItem = of.GetState().stages.sell.items[1]
	check(sellQItem and sellQItem.totalQty == 4,
		"Multi-output recipe (qty=3, numMade=2 -> 2 crafts) queues 4 units into Stage 5 Sell, got: " .. tostring(sellQItem and sellQItem.totalQty))
	tsfFrame:Hide()
	_G.C_TradeSkillUI = nil
	-- Classic CraftFrame shows 'Craft 1x' instead of 'Craft Nx'
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "ce", name = "Enchant Test", itemID = 92350, spellID = 99350, prof = "enchanting", qty = 5,
			reagents = { { itemID = 92351, name = "Strange Dust", qty = 1 } } },
	}, { title = "Classic CraftFrame 1x Test" })
	bagState[0][1] = { itemID = 92351, stackCount = 10, isLocked = false }
	cfFrame:Show()
	of.GetState().env.openProfKey = "enchanting"
	app.enterOrderFlowMode("craft")
	modal.Render()
	check(modal.buyBtn:GetText() == "Craft 1x",
		"Classic CraftFrame shows 'Craft 1x' (crafts 1 at a time), got: " .. tostring(modal.buyBtn:GetText()))
	cfFrame:Hide()

	-- 5) Stage 5 Sell Audit Regressions (Vendor split guard, Legacy AH gate, scan key-prime fallback & bid-only preference)
	bagState[0][1] = { itemID = 92401, stackCount = 5, isLocked = false, isBound = false, ahValid = true, itemLevel = 25,
		hyperlink = "|cffffffff|Hitem:92401::::::::60:::::::|h[Audit Flask]|h|r" }
	bagState[0][2] = { itemID = 92402, stackCount = 4, isLocked = false, isBound = false, ahValid = true, itemLevel = 45,
		hyperlink = "|cff1eff00|Hitem:92402::::::::60:::::::|h[Crafted Blade]|h|r" }
	keyInfoMap[92401] = { itemName = "Audit Flask", isCommodity = true }
	keyInfoMap[92402] = { itemName = "Crafted Blade", isCommodity = false }
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "s1", name = "Audit Flask", itemID = 92401, spellID = 99401, prof = "alchemy", qty = 5 },
		{ isMainRow = true, mainGroupKey = "s2", name = "Crafted Blade", itemID = 92402, spellID = 99402, prof = "blacksmithing", qty = 2 },
	}, { title = "MM Sell Audit Test" })
	local tab = ns.AHSellTab
	tab.SelectTab()
	local sl = of.GetState().stages.sell

	-- MM Sell left categorized bag pane shown cleanly while Task Strip keeps no sellBagPane
	tab.Render()
	check(tab.sellBagPane:IsShown() and modal.sellBagPane == nil, "MM Sell displays categorized Bags pane independently of Task Strip")

	-- Vendor-flagged item keeps AH pricing form visible cleanly in MM Sell while backend SellToVendor guards oversell
	sl.items[2].channel = "vendor"
	of.SelectSellItem(2)
	mfFrame:Show()
	of.OnMerchantShow()
	tab.Render()
	check(tab.sellForm:IsShown() and tab.sellVendorBar == nil,
		"Vendor-flagged item keeps AH pricing form visible cleanly in MM Sell (no sellVendorBar)")
	of.SetSellItemQty(2, 2)
	sl.items[2].vendorSell = 500
	usedVendorSlots = {}
	local okVendOver, errVendOver = of.SellToVendor(2)
	check(okVendOver == false and errVendOver == "split_needed" and #usedVendorSlots == 0,
		"SellToVendor refuses to oversell stack of 4 when remaining=2 (returns split_needed)")
	mfFrame:Hide()
	of.OnMerchantClosed()

	-- Legacy AH disables Post button (tab.postBtn) via both nil C_AuctionHouse and IsUsingLegacyAuctionClient()
	of.SelectSellItem(1)
	_G.C_AuctionHouse = nil
	tab.Render()
	check(not tab.postBtn:IsEnabled(), "MM Sell disables 'Post' when C_AuctionHouse is nil")
	_G.C_AuctionHouse = mockAH
	local origLegacyClient = _G.IsUsingLegacyAuctionClient
	_G.IsUsingLegacyAuctionClient = function() return true end
	tab.Render()
	check(not tab.postBtn:IsEnabled(), "MM Sell disables 'Post' when IsUsingLegacyAuctionClient() == true")
	_G.IsUsingLegacyAuctionClient = origLegacyClient

	-- Live-WoW Scan Resilience:
	-- (a) Mismatched isCommodity guess (guessed false, server answers COMMODITY_SEARCH_RESULTS_UPDATED)
	of.SelectSellItem(1)
	keyInfoMap[92401] = { itemName = "Audit Flask", isCommodity = false }
	commLadder[92401] = { { unitPrice = 32000, quantity = 8, numOwnerItems = 0 } }
	searchLog = {}
	of.ScanSellItemMarket(1, "select")
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 92401)
	check(sl.pendingSearch == nil and sl.items[1].liveUnit == 32000,
		"COMMODITY_SEARCH_RESULTS_UPDATED accepted despite mismatched isCommodity=false guess (liveUnit=32000)")

	-- (b) Non-commodity prefers lowest buyout listing over bid-only bait (88000c over 5000c bid-only)
	sl.items[2].channel = "ah"
	of.SelectSellItem(2)
	keyInfoMap[92402] = { itemName = "Crafted Blade", isCommodity = true }
	itemLadder[92402] = {
		{ buyoutAmount = 0, bidAmount = 5000, quantity = 1, containsOwnerItem = false },
		{ buyoutAmount = 88000, bidAmount = 70000, quantity = 1, containsOwnerItem = false },
	}
	of.ScanSellItemMarket(2, "select")
	ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 92402, itemLevel = 45, itemSuffix = 0 })
	check(sl.pendingSearch == nil and sl.items[2].liveUnit == 88000,
		"ITEM_SEARCH_RESULTS_UPDATED prefers buyout (88000c) over bid-only bait (5000c)")

	-- (c) GetItemKeyInfo returns nil -> 1.5s prime fallback fires search query automatically without hanging 15s!
	keyInfoMap[92401] = nil
	scheduledTimers = {}
	searchLog = {}
	of.ScanSellItemMarket(1, "select")
	check(sl.pendingKeyPrime ~= nil and #searchLog == 0, "Unprimed key awaits ITEM_KEY_ITEM_INFO_RECEIVED initially")
	advanceTimers(2)
	check(#searchLog == 1 and sl.pendingSearch ~= nil,
		"1.5s prime fallback dispatches search query automatically when ITEM_KEY_ITEM_INFO_RECEIVED never fires")
	ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 92401)
	check(sl.pendingSearch == nil and sl.items[1].liveUnit == 32000,
		"Prime-fallback scan completes cleanly instead of timing out")

	-- Cleanup
	if tab and tab.HideTab then tab.HideTab() end
	app.exitAHBuyingMode(false)
	_G.C_AuctionHouse = origAH
	_G.AuctionHouseFrame = origAHF
	_G.MerchantFrame = origMF
	_G.BankFrame = origBF
	_G.TradeSkillFrame = origTSF
	_G.CraftFrame = origCF
	_G.C_Container = origCCont
	_G.ItemLocation = origIL
	_G.GetTime = origGetTime
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	_G.InCombatLockdown = origInCombat
	_G.Enum = origEnum
	_G.GetMerchantNumItems, _G.GetMerchantItemID, _G.GetMerchantItemLink, _G.GetMerchantItemInfo, _G.GetMerchantItemMaxStack, _G.BuyMerchantItem =
		origGetMNum, origGetMID, origGetMLink, origGetMInfo, origGetMMax, origBuyM
	_G.C_MerchantFrame = origCMerchant
	_G.C_TradeSkillUI = origCTrade
	_G.GetMoney = origMoney
	app.searchAH = origSearchAH
	app.getBagCountByID = origGetBag
end
runAuditFix46_47_48Regressions()

---------------------------------------------------------------------------------------------------
-- 15. Forever 16001 Two-Word Surname Character Identity & Syndicator Self-Exclusion (#57)
---------------------------------------------------------------------------------------------------
local function runForeverSurnameAltRegression()
	local of = app.orderFlow
	local origRegNames = _G.RegionalUniqueNamesEnabled
	local origConstants = _G.Constants
	local origUnitName = _G.UnitName
	local origUnitGUID = _G.UnitGUID
	local origGetRealm = _G.GetRealmName
	local origNormRealm = _G.GetNormalizedRealmName
	local origSyn = _G.Syndicator
	local origCCont = _G.C_Container
	local origChars = MerchantMasterDB.chars
	local origLedgerInv = type(_G.MerchantMasterLedgerDB) == "table" and _G.MerchantMasterLedgerDB.inventory or nil
	local origLedgerLots = type(_G.MerchantMasterLedgerDB) == "table" and _G.MerchantMasterLedgerDB.lots or nil
	local origLedgerTransit = type(_G.MerchantMasterLedgerDB) == "table" and _G.MerchantMasterLedgerDB.inTransitMail or nil
	local origCharKey = app.charKey
	local origChar = app.char
	local origActiveChar = ns.activeChar
	local origIncludeAlts = MerchantMasterDB.includeAlts
	local origLegacy = MerchantMasterDB.enableLegacyPriceAddons
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After

	if _G.C_Timer then _G.C_Timer.After = function() end end
	_G.RegionalUniqueNamesEnabled = function() return true end
	_G.Constants = { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " } }
	_G.UnitName = function(u)
		if u == "player" then return "Aldric", "Stone" end
		return origUnitName and origUnitName(u) or "NPC"
	end
	_G.UnitGUID = function(u)
		if u == "player" then return "Player-16001-0001" end
		return origUnitGUID and origUnitGUID(u) or nil
	end
	_G.GetRealmName = function() return "Forever" end
	_G.GetNormalizedRealmName = function() return "Forever" end
	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end,
		GetContainerNumFreeSlots = function(b) return b == 0 and 3 or 0, 0 end,
		GetContainerItemInfo = function(b, s)
			if b == 0 and s == 1 then
				return { itemID = 92901, stackCount = 10, isLocked = false,
					hyperlink = "|cffffffff|Hitem:92901::::::::60:::::::|h[Test Surname Herb]|h|r" }
			end
			return nil
		end,
	}

	local fullNm, firstNm = app.getForeverPlayerName()
	check(fullNm == "Aldric Stone" and firstNm == "Aldric",
		"getForeverPlayerName returns 'Aldric Stone', 'Aldric' when RegionalUniqueNamesEnabled() == true")

	local activeEcon = ns.DetectActiveEconomy()
	local oldKey = activeEcon .. "-Forever-Aldric"
	local newKey = activeEcon .. "-Forever-Aldric Stone"
	if type(_G.MerchantMasterLedgerDB) == "table" then
		_G.MerchantMasterLedgerDB.inventory = {}
		_G.MerchantMasterLedgerDB.lots = {}
		_G.MerchantMasterLedgerDB.inTransitMail = {}
	end
	MerchantMasterDB.chars = {
		[oldKey] = {
			name = "Aldric",
			realm = "Forever",
			faction = "Horde",
			economy = activeEcon,
			bags = { ["Test Surname Herb"] = 10 },
			bank = { ["Test Surname Herb"] = 7 },
			mail = {},
		},
	}

	fireEvent("PLAYER_LOGIN")
	check(app.charKey == newKey, "PLAYER_LOGIN builds full surname charKey '" .. tostring(newKey) .. "', got '" .. tostring(app.charKey) .. "'")
	check(app.char.name == "Aldric Stone" and app.char.firstName == "Aldric" and app.char.guid == "Player-16001-0001",
		"PLAYER_LOGIN records full name, firstName, and player GUID on app.char")
	check(MerchantMasterDB.chars[oldKey] == nil,
		"PLAYER_LOGIN migrates and removes legacy single-word self key '" .. tostring(oldKey) .. "'")
	check(app.char.bank and app.char.bank["Test Surname Herb"] == 7,
		"PLAYER_LOGIN migration preserves saved bank counts from legacy single-word self entry")

	-- Also inject a stale unmigrated single-word 'Aldric' char entry + same-GUID entry -> alts() MUST skip both!
	MerchantMasterDB.chars[activeEcon .. "-Forever-AldricStale"] = {
		name = "Aldric",
		realm = "Forever",
		faction = "Horde",
		economy = activeEcon,
		bags = { ["Test Surname Herb"] = 10 },
	}
	MerchantMasterDB.chars[activeEcon .. "-Forever-SameGuidAlias"] = {
		name = "OldAldric",
		guid = "Player-16001-0001",
		realm = "Forever",
		faction = "Horde",
		economy = activeEcon,
		bags = { ["Test Surname Herb"] = 10 },
	}
	local altList = app.getAlts()
	check(#altList == 0, "alts() excludes stale single-word self and same-GUID self entries, got count=" .. tostring(#altList))

	-- Seed real alt ('BankAlt Last') in native MerchantMasterDB.chars (Syndicator legacy bridge removed)
	MerchantMasterDB.chars[activeEcon .. "-Forever-BankAlt Last"] = {
		name = "BankAlt Last",
		realm = "Forever",
		faction = "Horde",
		economy = activeEcon,
		bags = { ["Test Surname Herb"] = 5 },
		bank = {},
		mail = {},
	}
	MerchantMasterDB.includeAlts = true
	app.ownershipRev = (app.ownershipRev or 0) + 1

	local bd = app.getItemOwnershipBreakdown(92901, "Test Surname Herb")
	check(#bd.alts == 1 and bd.alts[1].name == "BankAlt Last" and bd.alts[1].qty == 5 and bd.alts[1].location == "Bags",
		"getItemOwnershipBreakdown excludes self ('Aldric'/'Aldric Stone') and reports only real alt 'BankAlt Last' (5x), got count="
		.. tostring(#bd.alts) .. " first=" .. tostring(bd.alts[1] and bd.alts[1].name))

	-- Stage 2 Collect using live getItemOwnershipBreakdown never lists Aldric / Aldric Stone as an alt
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "sn1", name = "Surname Potion", itemID = 92900, spellID = 99900, prof = "alchemy", qty = 1,
			reagents = { { itemID = 92901, name = "Test Surname Herb", qty = 22 } } },
		{ indent = 1, mainGroupKey = "sn1", name = "Test Surname Herb", itemID = 92901, qty = 0, ownedUsed = 22 },
	}, {
		title = "Forever Surname Stage 2 Collect Test",
		ownershipProvider = function(id, nm) return app.getItemOwnershipBreakdown(id, nm) end,
	})
	local altItems = {}
	for _, it in ipairs(of.GetState().stages.collect.items or {}) do
		if it.source == "alt" then altItems[#altItems + 1] = it end
	end
	check(#altItems == 1 and altItems[1].altLabel == "On Alt: BankAlt Last (Bags 5x)",
		"Stage 2 Collect alt bucket shows only real alt 'BankAlt Last' (never self Aldric/Aldric Stone), got: "
		.. tostring(altItems[1] and altItems[1].altLabel))

	-- #62.1: Single-string "Aldric Stone" from UnitName("player") (with second == nil and RegionalUniqueNamesEnabled() == false) still splits firstName == "Aldric"
	_G.RegionalUniqueNamesEnabled = function() return false end
	_G.UnitName = function(u)
		if u == "player" then return "Aldric Stone", nil end
		return origUnitName and origUnitName(u) or "NPC"
	end
	local singleFull, singleFirst = app.getForeverPlayerName()
	check(singleFull == "Aldric Stone" and singleFirst == "Aldric",
		"#62: Single-string UnitName('player')='Aldric Stone' (second=nil) still splits firstName='Aldric', got: "
		.. tostring(singleFull) .. " / " .. tostring(singleFirst))

	-- #62.2: Stale "Aldric" under a DIFFERENT key with stale old bags (Mageweave Cloth / Gold Power Core / Thorium Bar) is purged on PLAYER_LOGIN without copying old bags
	local weirdKey = activeEcon .. "-OldRealmName-Aldric"
	MerchantMasterDB.chars = {
		[weirdKey] = {
			name = "Aldric",
			realm = "OldRealmName",
			faction = "Horde",
			economy = activeEcon,
			bags = { ["Mageweave Cloth"] = 40, ["Gold Power Core"] = 12, ["Thorium Bar"] = 25 },
			bank = { ["Test Surname Herb"] = 9 },
			mail = {},
		},
	}
	fireEvent("PLAYER_LOGIN")
	check(MerchantMasterDB.chars[weirdKey] == nil,
		"#62: PLAYER_LOGIN purges stale 'Aldric' under arbitrary key '" .. tostring(weirdKey) .. "'")
	check(app.char.bank and app.char.bank["Test Surname Herb"] == 9,
		"#62: PLAYER_LOGIN preserves bank counts when migrating arbitrary stale 'Aldric' key")
	check(not (app.char.bags and (app.char.bags["Mageweave Cloth"] or app.char.bags["Gold Power Core"] or app.char.bags["Thorium Bar"])),
		"#62: PLAYER_LOGIN never copies stale old bags (Mageweave/Gold Power Core/Thorium Bar) into 'Aldric Stone'")

	-- #61: OrderFlow.RestoreState strips stale "On Alt: Aldric" rows on /reload
	local origSavedOrderFlow = MerchantMasterDB.orderFlowState
	MerchantMasterDB.orderFlowState = {
		active = true,
		activeStage = "collect",
		stages = {
			collect = {
				activeIndex = 2,
				items = {
					{
						name = "Mageweave Cloth",
						itemID = 4338,
						source = "alt",
						status = "alt_info",
						needed = 20,
						collected = 0,
						remaining = 20,
						altLabel = "On Alt: Aldric (Bags 20x)",
						altOwners = { { name = "Aldric", location = "Bags", qty = 20 } },
					},
					{
						name = "Thorium Bar",
						itemID = 12359,
						source = "alt",
						status = "alt_info",
						needed = 15,
						collected = 0,
						remaining = 15,
						altLabel = "On Alt: Aldric (Bags 10x), BankAlt Last (Bank 5x)",
						altOwners = {
							{ name = "Aldric", location = "Bags", qty = 10 },
							{ name = "BankAlt Last", location = "Bank", qty = 5 },
						},
					},
				},
			},
		},
	}
	of.RestoreState()
	local restoredCol = of.GetState().stages.collect
	check(#restoredCol.items == 1 and restoredCol.items[1].itemID == 12359,
		"#61: OrderFlow.RestoreState drops self-only 'On Alt: Aldric' collect row cleanly, got count=" .. tostring(#restoredCol.items))
	check(restoredCol.items[1].altLabel == "On Alt: BankAlt Last (Bank 5x)" and restoredCol.items[1].remaining == 5 and restoredCol.items[1].needed == 5,
		"#61: OrderFlow.RestoreState strips self from mixed alt row, rebuilds altLabel, and clamps qty to 5, got: "
		.. tostring(restoredCol.items[1].altLabel) .. " rem=" .. tostring(restoredCol.items[1].remaining))
	check(restoredCol.activeIndex == 1,
		"#61: OrderFlow.RestoreState clamps collect activeIndex to valid range (1), got: " .. tostring(restoredCol.activeIndex))
	MerchantMasterDB.orderFlowState = origSavedOrderFlow

	-- Cleanup
	_G.RegionalUniqueNamesEnabled = origRegNames
	_G.Constants = origConstants
	_G.UnitName = origUnitName
	_G.UnitGUID = origUnitGUID
	_G.GetRealmName = origGetRealm
	_G.GetNormalizedRealmName = origNormRealm
	_G.Syndicator = origSyn
	_G.C_Container = origCCont
	MerchantMasterDB.chars = origChars
	if type(_G.MerchantMasterLedgerDB) == "table" then
		_G.MerchantMasterLedgerDB.inventory = origLedgerInv
		_G.MerchantMasterLedgerDB.lots = origLedgerLots
		_G.MerchantMasterLedgerDB.inTransitMail = origLedgerTransit
	end
	app.charKey = origCharKey
	app.char = origChar
	ns.activeChar = origActiveChar
	MerchantMasterDB.includeAlts = origIncludeAlts
	MerchantMasterDB.enableLegacyPriceAddons = origLegacy
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	app.cachedBagCounts = nil
	app.cachedBagCountsByID = nil
	app._cachedOwnedCounts = nil
	app._cachedOwnedCountsByID = nil
	app.bagsDirty = true
	app.bagCountsDirty = true
	app.ownershipRev = (app.ownershipRev or 0) + 1
end
runForeverSurnameAltRegression()

---------------------------------------------------------------------------------------------------
-- 16. Forever 16001 TSM-Style BAG_UPDATE / PLAYER_ENTERING_WORLD Resync & /mm resync (#67)
---------------------------------------------------------------------------------------------------
local function runForeverBagResyncRegression()
	local origCCont = _G.C_Container
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origRegNames = _G.RegionalUniqueNamesEnabled
	local origUnitName = _G.UnitName
	local origUnitGUID = _G.UnitGUID
	local origGetRealm = _G.GetRealmName
	local origSynData = _G.SYNDICATOR_DATA
	local origChars = MerchantMasterDB.chars
	local origCharKey = app.charKey
	local origChar = app.char
	local origActiveChar = ns.activeChar

	local timers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			timers[#timers + 1] = { delay = tonumber(delay) or 0, fn = fn }
		end
	end
	local function runTimersByDelay(maxDelay)
		local keep, toRun = {}, {}
		for _, t in ipairs(timers) do
			if t.delay <= maxDelay then toRun[#toRun + 1] = t.fn else keep[#keep + 1] = t end
		end
		timers = keep
		for _, fn in ipairs(toRun) do fn() end
	end

	local liveBags = {
		[0] = {},
		[1] = { [1] = { itemID = 93001, stackCount = 6, isLocked = false, hyperlink = "|cffffffff|Hitem:93001::::::::60:::::::|h[Live Bag1 Herb]|h|r" } },
		[2] = {},
	}
	_G.C_Container = {
		GetContainerNumSlots = function(b) return liveBags[b] and 4 or 0 end,
		GetContainerNumFreeSlots = function(b) return liveBags[b] and 3 or 0, 0 end,
		GetContainerItemInfo = function(b, s) return liveBags[b] and liveBags[b][s] or nil end,
	}
	_G.RegionalUniqueNamesEnabled = function() return true end
	_G.UnitName = function(u)
		if u == "player" then return "Aldric", "Stone" end
		return origUnitName and origUnitName(u) or "NPC"
	end
	_G.UnitGUID = function(u)
		if u == "player" then return "Player-16001-0001" end
		return origUnitGUID and origUnitGUID(u) or nil
	end
	_G.GetRealmName = function() return "Forever" end

	local activeEcon = ns.DetectActiveEconomy()
	local charKey = activeEcon .. "-Forever-Aldric Stone"
	MerchantMasterDB.chars = {
		[charKey] = {
			name = "Aldric Stone",
			firstName = "Aldric",
			guid = "Player-16001-0001",
			realm = "Forever",
			faction = "Horde",
			economy = activeEcon,
			bags = { ["Mageweave Cloth"] = 40, ["Thorium Bar"] = 25 },
			bank = {},
			mail = {},
		},
	}
	app.charKey = charKey
	app.char = MerchantMasterDB.chars[charKey]
	ns.activeChar = app.char

	local mmEventFrame = nil
	for _, fr in ipairs(frames) do
		if fr._events and fr._events["BAG_UPDATE"] and fr._events["PLAYER_ENTERING_WORLD"] then
			mmEventFrame = fr
			break
		end
	end
	check(mmEventFrame ~= nil, "#67: Main MerchantMaster event frame registers BAG_UPDATE and PLAYER_ENTERING_WORLD")
	local function fireMM(ev, ...)
		if mmEventFrame and mmEventFrame._scripts and mmEventFrame._scripts.OnEvent then
			mmEventFrame._scripts.OnEvent(mmEventFrame, ev, ...)
		end
	end

	-- 1) Burst of BAG_UPDATE events coalesces into 1 next-frame timer and clears stale bag items from bag 1..5
	timers = {}
	fireMM("BAG_UPDATE", 1)
	fireMM("BAG_UPDATE", 1)
	fireMM("BAG_UPDATE", 2)
	check(#timers == 1 and timers[1].delay == 0,
		"#67: Multiple BAG_UPDATE events coalesce into 1 next-frame C_Timer.After(0), got count=" .. tostring(#timers))
	runTimersByDelay(0)
	check(app.char.bags["Live Bag1 Herb"] == 6 and app.char.bags["Mageweave Cloth"] == nil and app.char.bags["Thorium Bar"] == nil,
		"#67: BAG_UPDATE resyncs non-backpack bag 1 and drops stale Mageweave Cloth / Thorium Bar")

	-- 2) PLAYER_ENTERING_WORLD schedules next-frame (0s) + 1.0s safety resync for slow Forever container load
	liveBags[1][1] = nil
	timers = {}
	fireMM("PLAYER_ENTERING_WORLD", true, false)
	runTimersByDelay(0)
	check(app.char.bags["Live Bag1 Herb"] == nil,
		"#67: PLAYER_ENTERING_WORLD next-frame resync removes emptied bag item")
	liveBags[2][1] = { itemID = 93002, stackCount = 4, isLocked = false, hyperlink = "|cffffffff|Hitem:93002::::::::60:::::::|h[Late Loaded Ore]|h|r" }
	runTimersByDelay(1.0)
	check(app.char.bags["Late Loaded Ore"] == 4,
		"#67: PLAYER_ENTERING_WORLD 1.0s safety resync captures late-loaded Forever bag 2 item")

	-- 3) /mm resync (app.resyncBags) clears stale caches, purges stale single-word 'Aldric', and omits removed Syndicator ghost scan
	app.char.bags["Gold Power Core"] = 12
	local staleAldricKey = activeEcon .. "-Forever-Aldric"
	MerchantMasterDB.chars[staleAldricKey] = {
		name = "Aldric",
		realm = "Forever",
		faction = "Horde",
		economy = activeEcon,
		bags = { ["Gold Power Core"] = 12 },
		bank = {},
	}
	local res = app.resyncBags(false)
	check(res.purged == 1 and MerchantMasterDB.chars[staleAldricKey] == nil,
		"#67: app.resyncBags purges stale single-word 'Aldric' record")
	check(app.char.bags["Gold Power Core"] == nil and app.char.bags["Late Loaded Ore"] == 4 and res.bagTypes == 1,
		"#67: app.resyncBags refreshes app.char.bags from live containers and removes stale Gold Power Core")
	check(res.syndicatorGhosts == nil, "#67: app.resyncBags omits removed Syndicator ghost scan in standalone mode")
	SlashCmdList.MERCHANTMASTER("resync")
	check(app.char.bags["Late Loaded Ore"] == 4 and app.char.bags["Gold Power Core"] == nil,
		"#67: /mm resync slash command executes cleanly")

	-- Cleanup
	_G.C_Container = origCCont
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	_G.RegionalUniqueNamesEnabled = origRegNames
	_G.UnitName = origUnitName
	_G.UnitGUID = origUnitGUID
	_G.GetRealmName = origGetRealm
	_G.SYNDICATOR_DATA = origSynData
	MerchantMasterDB.chars = origChars
	app.charKey = origCharKey
	app.char = origChar
	ns.activeChar = origActiveChar
	app.cachedBagCounts = nil
	app.cachedBagCountsByID = nil
	app._cachedOwnedCounts = nil
	app._cachedOwnedCountsByID = nil
	app.bagsDirty = true
	app.bagCountsDirty = true
	app.ownershipRev = (app.ownershipRev or 0) + 1
end
runForeverBagResyncRegression()

-- 22. Regression A: Craft-Complete Clear Queue, Unblocked Re-Buy & Mid-Session Mail Non-Double-Deduction
local function runCraftCompleteClearAndRebuyRegression()
	local modal = app.ui and app.ui.cartBuyerModal
	local origAHF = _G.AuctionHouseFrame
	local origMailF = _G.MailFrame
	local origTSF = _G.TradeSkillFrame
	local origCCont = _G.C_Container
	local origGetBag = app.getBagCountByID
	local origOwn = app.getItemOwnershipBreakdown
	local origSendSig = app.getOrderFlowCartSignature

	local ahShown = true
	local mailShown = false
	local bagCounts = { [95001] = 0 }
	_G.AuctionHouseFrame = { IsShown = function() return ahShown end }
	_G.MailFrame = { IsShown = function() return mailShown end }
	_G.TradeSkillFrame = { IsShown = function() return true end }
	_G.C_Container = {
		GetContainerNumSlots = function() return 0 end,
		GetContainerItemInfo = function() return nil end,
	}
	app.getBagCountByID = function(id) return bagCounts[id] or 0 end
	app.getItemOwnershipBreakdown = function(id)
		return { bags = bagCounts[id] or 0, bank = 0, mail = 0, alts = {} }
	end

	local sigIdx = "sig-rebuy-same"
	app.getOrderFlowCartSignature = function() return sigIdx end

	local buyCraftRows = {
		{ name = "Reg Herb", itemID = 95001, qty = 4, unitPrice = 500, estUnitCost = 500 },
		{ isMainRow = true, mainGroupKey = "rc1", name = "Reg Potion", itemID = 95002, spellID = 99502, prof = "alchemy", qty = 1,
			reagents = { { itemID = 95001, name = "Reg Herb", qty = 4 } } },
	}
	check(app.sendShoppingRowsToBuyer(buyCraftRows, "Rebuy Regression") == true,
		"RegA: Initial sendShoppingRowsToBuyer succeeds")
	of.SetActiveStage("ah")
	of.GetState().stages.ah.items[1].bought = 4
	of.GetState().stages.ah.items[1].remaining = 0
	of.GetState().stages.ah.items[1].status = "done"

	-- Simulate craft completion after mail collect
	bagCounts[95001] = 4
	local colSt = of.GetState().stages.collect
	colSt.items = { { itemID = 95001, name = "Reg Herb", source = "mail", needed = 4, collected = 4, remaining = 0, status = "done" } }
	bagCounts[95001] = 0
	of.SetActiveStage("craft")
	of.MarkCraftDone(1)
	check(of.IsPipelineComplete() == true and of.IsCraftCycleComplete() == true,
		"RegA: Pipeline and craft cycle report complete after craft finishes")
	local stComp = of.GetState()
	check(stComp.stageCompletePrompt and stComp.stageCompletePrompt.action == "clear_queue"
		and stComp.stageCompletePrompt.label == "Clear Queue ->",
		"RegA: Completed craft surfaces Clear Queue -> stage prompt")
	modal.Render()
	check(modal.clearBtn and modal.clearBtn:IsShown() and modal.nextStageBtn:GetText() == "Clear Queue ->",
		"RegA: Header Clear button and Clear Queue -> CTA both visible after craft completion")

	-- Re-buying with IDENTICAL signature must NOT be blocked or marked done!
	check(of.HasActiveSessionForSig(sigIdx) == false,
		"RegA: HasActiveSessionForSig returns false once craft cycle is complete")
	check(app.sendShoppingRowsToBuyer(buyCraftRows, "Rebuy Same Sig") == true,
		"RegA: Re-sending identical rows after craft completion succeeds")
	local reAH = of.GetState().stages.ah.items[1]
	local reCr = of.GetState().stages.craft.tasks[1]
	check(of.GetActiveStage() == "ah" and reAH and reAH.bought == 0 and reAH.remaining == 4 and reAH.status ~= "done",
		"RegA: Re-buying resets activeStage to 'ah' with full remaining=4 (craft does not block buying)")
	check(reCr and reCr.completedCrafts == 0 and reCr.remainingCrafts == 1 and reCr.status ~= "done",
		"RegA: Re-buying resets craft task completedCrafts to 0")

	-- Direct LoadFromShoppingRows(preserveProgress=true) after craft complete also clears prior bought/craft state
	of.GetState().stages.ah.items[1].bought = 4
	of.GetState().stages.ah.items[1].remaining = 0
	of.GetState().stages.ah.items[1].status = "done"
	of.SetActiveStage("craft")
	of.MarkCraftDone(1)
	of.LoadFromShoppingRows(buyCraftRows, { title = "Direct Reload", preserveProgress = true, cartSig = sigIdx })
	check(of.GetState().stages.ah.items[1].bought == 0 and of.GetState().stages.ah.items[1].remaining == 4
		and of.GetState().stages.craft.tasks[1].completedCrafts == 0,
		"RegA: Direct LoadFromShoppingRows(preserveProgress=true) after completed craft does not carry over bought or craft counts")

	-- Mid-session queue expansion: bought 4, collected 4 into bags -> adding 4 more must NOT double-deduct mail-collected 4!
	of.GetState().stages.ah.items[1].bought = 4
	of.GetState().stages.ah.items[1].remaining = 0
	of.GetState().stages.ah.items[1].status = "done"
	of.GetState().stages.collect.items = {
		{ itemID = 95001, name = "Reg Herb", source = "mail", needed = 4, collected = 4, remaining = 0, status = "done" },
	}
	bagCounts[95001] = 4 -- Already in bags so BuildUnifiedShoppingList asks only for the new 4
	of.LoadFromShoppingRows({
		{ name = "Reg Herb", itemID = 95001, qty = 4, unitPrice = 500, estUnitCost = 500 },
		{ isMainRow = true, mainGroupKey = "rc2", name = "Reg Potion", itemID = 95002, spellID = 99502, prof = "alchemy", qty = 2,
			reagents = { { itemID = 95001, name = "Reg Herb", qty = 8 } } },
	}, { title = "Mid-session Expand", preserveProgress = true, cartSig = "sig-mid-2" })
	local midAH = of.GetState().stages.ah.items[1]
	check(midAH and midAH.bought == 0 and midAH.remaining == 4,
		"RegA: Mid-session expansion subtracts mailCollected (4) from old.bought (4) so remaining stays 4 (zero double-deduction)")

	-- Clear Queue wipes craftOrderQueue and OrderFlow cleanly
	bagCounts[95001] = 0
	of.GetState().stages.ah.items[1].bought = 4; of.GetState().stages.ah.items[1].remaining = 0; of.GetState().stages.ah.items[1].status = "done"
	of.SetActiveStage("craft")
	of.MarkCraftDone(1)
	MerchantMasterDB.craftOrderQueue = { { spellID = 99502, count = 1 } }
	modal.Render()
	modal.nextStageBtn:Click("LeftButton")
	check(not of.HasAnyItems() and MerchantMasterDB.orderFlowState == nil
		and #MerchantMasterDB.craftOrderQueue == 0,
		"RegA: Clicking Clear Queue -> clears OrderFlow and craftOrderQueue")

	-- Header Clear button works equivalently
	of.LoadFromShoppingRows(buyCraftRows, { title = "Header Clear Test" })
	modal.clearBtn:Click("LeftButton")
	check(not of.HasAnyItems(),
		"RegA: Clicking header Clear button clears OrderFlow")

	app.exitAHBuyingMode(false)
	_G.AuctionHouseFrame = origAHF
	_G.MailFrame = origMailF
	_G.TradeSkillFrame = origTSF
	_G.C_Container = origCCont
	app.getBagCountByID = origGetBag
	app.getItemOwnershipBreakdown = origOwn
	app.getOrderFlowCartSignature = origSendSig
end
runCraftCompleteClearAndRebuyRegression()

-- 23. Regression B: Alt Bank Stays ALT Despite AH Mail (No False Conversion + Genuine Alt Mail Split)
local function runAltBankVsMailRegression()
	local origMailF = _G.MailFrame
	local origNumItems = _G.GetInboxNumItems
	local origHdrInfo = _G.GetInboxHeaderInfo
	local origInvInfo = _G.GetInboxInvoiceInfo
	local origGetItem = _G.GetInboxItem
	local origGetLink = _G.GetInboxItemLink
	local origOwn = app.getItemOwnershipBreakdown
	local origGetBag = app.getBagCountByID

	local inbox = {
		{ sender = "Auction House", subj = "Auction won: Sun Copper (5)", invoice = "buyer",
			atts = { { itemID = 95100, name = "Sun Copper", count = 5 } } },
		{ sender = "Auction House", subj = "Auction expired: Sun Copper (3)", invoice = "seller",
			atts = { { itemID = 95100, name = "Sun Copper", count = 3 } } },
	}
	_G.MailFrame = { IsShown = function() return true end }
	_G.GetInboxNumItems = function() return #inbox, #inbox end
	_G.GetInboxHeaderInfo = function(idx)
		local m = inbox[idx]
		if not m then return nil end
		return nil, nil, m.sender, m.subj, 0, 0, 30, #m.atts
	end
	_G.GetInboxInvoiceInfo = function(idx)
		local m = inbox[idx]
		return m and m.invoice or nil
	end
	_G.GetInboxItem = function(idx, aIdx)
		local att = inbox[idx] and inbox[idx].atts[aIdx]
		if not att then return nil end
		return att.name, att.itemID, 134400, att.count, 1, true
	end
	_G.GetInboxItemLink = function(idx, aIdx)
		local att = inbox[idx] and inbox[idx].atts[aIdx]
		return att and ("|cffffffff|Hitem:" .. tostring(att.itemID) .. "::::::::60:::::::|h[" .. att.name .. "]|h|r") or nil
	end
	app.getBagCountByID = function() return 0 end
	app.getItemOwnershipBreakdown = function(id)
		if id == 95100 then
			return { bags = 0, bank = 0, mail = 0, alts = { { name = "Bankalt", location = "Bank", qty = 5 } } }
		end
		return { bags = 0, bank = 0, mail = 0, alts = {} }
	end

	of.LoadFromShoppingRows({
		{ name = "Sun Copper", itemID = 95100, qty = 5, ownedUsed = 5, ahUnitPrice = 400 },
	}, { title = "Alt vs AH Mail", ownershipProvider = app.getItemOwnershipBreakdown })

	-- Simulate AH buying the remaining 5 -> creates a MAIL row for 5 beside the ALT Bank row for 5
	of.GetState().stages.ah.items[1].bought = 0
	if of.SetActiveStage then of.SetActiveStage("collect") end
	local colItems = of.GetState().stages.collect.items
	colItems[#colItems + 1] = {
		itemID = 95100, name = "Sun Copper", source = "mail", needed = 5, collected = 0, remaining = 5,
		status = "pending", purchasedFromAH = true,
	}

	if of.OnMailShow then of.OnMailShow() end
	of.ScanOpenMailbox()
	local foundAlt, foundAHMail = nil, nil
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 95100 and it.source == "alt" then foundAlt = it
		elseif it.itemID == 95100 and it.source == "mail" then foundAHMail = it end
	end
	check(foundAlt ~= nil and foundAlt.status == "alt_info" and foundAlt.needed == 5,
		"RegB: Alt Bank item remains ALT (alt_info, 5x) even with AH buyer + AH expired mail in inbox")
	check(foundAHMail ~= nil and foundAHMail.status == "ready" and foundAHMail.needed == 5,
		"RegB: AH mail entry matches inbox attachment as MAIL (ready, 5x)")

	-- Direct CollectFromMail on ALT index refuses cleanly
	local altIdx = nil
	for idx, it in ipairs(of.GetState().stages.collect.items) do
		if it.source == "alt" and it.itemID == 95100 then altIdx = idx; break end
	end
	local colAltOk, colAltErr = of.CollectFromMail(altIdx)
	check(colAltOk == false and colAltErr == "not_mail_item" and of.GetState().stages.collect.items[altIdx].source == "alt",
		"RegB: CollectFromMail rejects source=='alt' without converting it to 'mail'")

	-- RestoreState self-healing on saved legacy mail row holding altOwners/altLabel
	local savedCorrupt = of.SerializeState()
	for _, it in ipairs(savedCorrupt.stages.collect.items) do
		if it.source == "alt" and it.itemID == 95100 then
			it.source = "mail"
			it.status = "pending"
		end
	end
	of.ClearSavedState()
	MerchantMasterDB.orderFlowState = savedCorrupt
	of.RestoreState()
	local healedAlt = nil
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.source == "alt" and it.altOwners and #it.altOwners > 0 then healedAlt = it; break end
	end
	check(healedAlt ~= nil and healedAlt.status == "alt_info",
		"RegB: RestoreState self-heals saved mail row with altOwners/altLabel back to source='alt', status='alt_info'")

	-- Genuine non-AH mail sent directly by Bankalt-Realm splits cleanly without wiping remaining Alt Bank qty!
	inbox[3] = { sender = "Bankalt-Forever", subj = "Here is some copper", invoice = nil,
		atts = { { itemID = 95100, name = "Sun Copper", count = 3 } } }
	of.ScanOpenMailbox()
	local altAfterSplit, altMailRow = nil, nil
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 95100 and it.source == "alt" then altAfterSplit = it
		elseif it.itemID == 95100 and it.source == "mail" and it.purchasedFromAH ~= true then altMailRow = it end
	end
	check(altAfterSplit ~= nil and altAfterSplit.needed == 2 and altAfterSplit.altLabel == "On Alt: Bankalt (Bank 2x)",
		"RegB: Genuine 3x non-AH mail from Bankalt leaves remaining 2x as ALT ('Bankalt (Bank 2x)')")
	check(altMailRow ~= nil and altMailRow.needed == 3 and altMailRow.status == "ready",
		"RegB: Genuine 3x non-AH mail from Bankalt splits into its own ready MAIL entry")
	-- Re-scanning is idempotent (no duplicate deduction)
	of.ScanOpenMailbox()
	check(altAfterSplit.needed == 2 and altMailRow.needed == 3,
		"RegB: Second ScanOpenMailbox is idempotent after alt-mail split")

	of.ClearSavedState()
	_G.MailFrame = origMailF
	_G.GetInboxNumItems = origNumItems
	_G.GetInboxHeaderInfo = origHdrInfo
	_G.GetInboxInvoiceInfo = origInvInfo
	_G.GetInboxItem = origGetItem
	_G.GetInboxItemLink = origGetLink
	app.getItemOwnershipBreakdown = origOwn
	app.getBagCountByID = origGetBag
end
runAltBankVsMailRegression()

-- 24. Regression C: Standalone MM Sell AH Tab (LibAHTab, Drag-and-Drop, Categories, Sub-Tabs)
local function runStandaloneMMSellTabRegression()
	local origAHF = _G.AuctionHouseFrame
	local origAH = _G.C_AuctionHouse
	local origCCont = _G.C_Container
	local origCurInfo = _G.GetCursorInfo
	local origClearCur = _G.ClearCursor
	local origGetItemInfo = _G.GetItemInfo
	local origCItem = _G.C_Item

	local mockTabs = { CreateFrame("Button", "MockAHBuyTab", UIParent), CreateFrame("Button", "MockAHSellTab", UIParent) }
	local ahTitle = ""
	local displayModeHooked = {}
	local ahShown = true
	local mockFullAH = CreateFrame("Frame", "MockFullAHFrame", UIParent)
	mockFullAH:SetSize(820, 540)
	mockFullAH.Tabs = mockTabs
	mockFullAH.IsShown = function() return ahShown end
	mockFullAH.SetTitle = function(_, t) ahTitle = t end
	mockFullAH.SetDisplayMode = function(_, mode)
		-- Trigger posthooks on fallback lib if hooksecurefunc isn't stubbed
		for _, fn in ipairs(displayModeHooked) do fn(mockFullAH, mode) end
	end
	local origHookSec = _G.hooksecurefunc
	_G.hooksecurefunc = function(tbl, fnName, cb)
		if tbl == mockFullAH and fnName == "SetDisplayMode" then
			displayModeHooked[#displayModeHooked + 1] = cb
		elseif origHookSec then
			return origHookSec(tbl, fnName, cb)
		end
	end
	_G.AuctionHouseFrame = mockFullAH

	local bagItems = {
		[1] = { itemID = 96001, stackCount = 1, isLocked = false, isBound = false, quality = 3,
			hyperlink = "|cff0070dd|Hitem:96001::::::::60:::::::|h[Runed Sword]|h|r" },
		[2] = { itemID = 96002, stackCount = 1, isLocked = false, isBound = true, quality = 3,
			hyperlink = "|cff0070dd|Hitem:96002::::::::60:::::::|h[Bound Helmet]|h|r" },
		[3] = { itemID = 96003, stackCount = 5, isLocked = false, isBound = false, quality = 1,
			hyperlink = "|cffffffff|Hitem:96003::::::::60:::::::|h[Mana Draft]|h|r" },
		[4] = { itemID = 96004, stackCount = 10, isLocked = false, isBound = false, quality = 2,
			hyperlink = "|cff1eff00|Hitem:96004::::::::60:::::::|h[Green Gem]|h|r" },
	}
	local metaTbl = {
		[96001] = { name = "Runed Sword", classID = 2, quality = 3, ilvl = 55, maxStack = 1, sell = 1000 },
		[96002] = { name = "Bound Helmet", classID = 4, quality = 3, ilvl = 55, maxStack = 1, sell = 1000 },
		[96003] = { name = "Mana Draft", classID = 0, quality = 1, ilvl = 20, maxStack = 20, sell = 50 },
		[96004] = { name = "Green Gem", classID = 7, quality = 2, ilvl = 30, maxStack = 20, sell = 250 },
	}
	local bagDirtyReset = function()
		app.bagsDirty = true
		app.bagCountsDirty = true
		app.cachedBagCountsByID = nil
		if ns.AHSellTab and type(ns.AHSellTab.MarkBagsDirty) == "function" then
			ns.AHSellTab.MarkBagsDirty()
		end
	end
	bagDirtyReset()

	_G.GetItemInfo = function(idOrLink)
		local id = tonumber(idOrLink) or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
		local m = id and metaTbl[id]
		if m then
			return m.name, bagItems[1] and bagItems[1].hyperlink or ("item:" .. id), m.quality, m.ilvl, 1, "Misc", "Misc", m.maxStack, "", 134400, m.sell, m.classID, 0, 0, 0, nil, false
		end
		return origGetItemInfo and origGetItemInfo(idOrLink) or nil
	end
	_G.C_Item = {
		GetItemInfo = _G.GetItemInfo,
		GetDetailedItemLevelInfo = function(idOrLink)
			local id = tonumber(idOrLink) or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
			return (id and metaTbl[id] and metaTbl[id].ilvl) or nil
		end,
		DoesItemExist = function() return true end,
		IsBound = function(loc)
			local slot = loc and bagItems[loc.slotIndex]
			return slot and slot.isBound == true or false
		end,
		GetItemIconByID = function() return 134400 end,
	}
	_G.C_Container = {
		GetContainerNumSlots = function(b) return (b == 0) and 4 or 0 end,
		GetContainerItemInfo = function(b, s) return (b == 0) and bagItems[s] or nil end,
	}
	_G.C_AuctionHouse = {
		IsSellItemValid = function(loc)
			local slot = loc and bagItems[loc.slotIndex]
			return not (slot and slot.isBound == true)
		end,
		GetItemCommodityStatus = function(loc)
			local slot = loc and bagItems[loc.slotIndex]
			return (slot and metaTbl[slot.itemID] and metaTbl[slot.itemID].maxStack == 1) and 1 or 2
		end,
		GetItemKeyFromItem = function(loc)
			local slot = loc and bagItems[loc.slotIndex]
			return { itemID = slot and slot.itemID or 0, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
		end,
		MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		GetItemKeyInfo = function() return { isCommodity = true } end,
		SendSellSearchQuery = function() end,
		SendSearchQuery = function() end,
		IsThrottledMessageSystemReady = function() return true end,
	}

	local cursorCleared = 0
	_G.ClearCursor = function() cursorCleared = cursorCleared + 1 end
	_G.GetCursorInfo = function() return nil end

	of.ClearSavedState()
	local tab = ns.AHSellTab
	tab.EnsureAttached()
	check(tab.tabButton and tab.tabButton:GetText() == "MM Sell",
		"RegC: Standalone AH tab attaches cleanly with label 'MM Sell'")

	tab.SelectTab()
	check(tab.IsShown() and ahTitle == "MerchantMaster - Sell",
		"RegC: Selecting MM Sell shows tab frame and sets AH title to 'MerchantMaster - Sell'")

	mockFullAH:SetDisplayMode({ 1 })
	check(not tab.IsShown(), "RegC: Switching AH displayMode hides MM Sell tab cleanly")

	SlashCmdList.MERCHANTMASTER("sell")
	check(tab.IsShown(), "RegC: /mm sell selects MM Sell tab when Auction House is open")

	-- Drag-and-drop: valid sword adds; soulbound helmet rejects & clears cursor!
	local okDropSword = tab.HandleBagDrop(0, 1)
	check(okDropSword == true and #of.GetState().stages.sell.items == 1 and of.GetState().stages.sell.items[1].itemID == 96001,
		"RegC: Drag/drop bag item adds sellable Weapon (96001) to MM Sell")

	cursorCleared = 0
	local okDropBound, errDropBound = tab.HandleBagDrop(0, 2)
	check(okDropBound == false and errDropBound == "bound" and cursorCleared >= 1,
		"RegC: Drag/drop rejects soulbound item cleanly and clears cursor")

	-- Bag categories rendered on left pane (Weapon, Consumable, Trade Goods; Bound Helmet excluded)
	local hdrTexts = {}
	for _, h in ipairs(tab.sellBagCatHdrs or {}) do
		if h:IsShown() then hdrTexts[#hdrTexts + 1] = stripColors(h:GetText()) end
	end
	local hasWep, hasCons, hasTG = false, false, false
	for _, ht in ipairs(hdrTexts) do
		if ht == "Weapon" then hasWep = true
		elseif ht == "Consumable" then hasCons = true
		elseif ht == "Trade Goods" then hasTG = true end
	end
	check(hasWep and hasCons and hasTG,
		"RegC: Left bag grid groups items by category headers (Weapon, Consumable, Trade Goods)")

	-- Price History sub-tab renders daily trend points cleanly
	local econ = ns.DetectActiveEconomy and ns.DetectActiveEconomy() or "Alliance"
	local origDaily = MerchantMasterDB and MerchantMasterDB.ahDaily
	MerchantMasterDB = MerchantMasterDB or {}
	MerchantMasterDB.ahDaily = MerchantMasterDB.ahDaily or {}
	MerchantMasterDB.ahDaily[econ] = MerchantMasterDB.ahDaily[econ] or {}
	local curDay = math.floor(((time and time()) or 1700000000) / 86400)
	MerchantMasterDB.ahDaily[econ][96001] = {
		{ d = curDay - 1, lastP = 42000, lastQ = 12 },
		{ d = curDay, lastP = 45000, lastQ = 8 },
	}
	tab.SetSubTab("history")
	check(tab.sellHistoryView:IsShown() and tab.sellHistoryRows[1]:IsShown(),
		"RegC: Price History sub-tab renders recorded daily price rows for active item")

	-- Sell Queue sub-tab + Clear Queue button
	tab.SetSubTab("queue")
	check(tab.sellQueueView:IsShown() and tab.sellQueueClearBtn:IsEnabled(),
		"RegC: Sell Queue sub-tab shows queue and enabled Clear button")
	tab.sellQueueClearBtn:Click("LeftButton")
	check(#of.GetState().stages.sell.items == 0 and not tab.sellQueueClearBtn:IsEnabled(),
		"RegC: Clicking Clear in Sell Queue sub-tab empties queue and disables Clear")

	-- Closing AH hides tab and clears SPACE binding
	tab.OnAuctionHouseClosed()
	check(not tab.IsShown(), "RegC: Closing AH hides MM Sell tab cleanly")

	-- Auctionator LibAHTab-1-0 compatibility: CreateTab returns nil & tabFrame reparents to AuctionHouseFrame
	local origLibStub = _G.LibStub
	local extTabs = {}
	local extBtn = CreateFrame("Button", "LibAHFrame-1.0-MerchantMaster_Sell", UIParent)
	local extSelected = nil
	local extLibAHTab = {
		DoesIDExist = function(_, id) return extTabs[id] ~= nil end,
		CreateTab = function(_, id, attachedFrame, displayText, tabHeader)
			extTabs[id] = { frameRef = attachedFrame, displayText = displayText, tabHeader = tabHeader, btn = extBtn }
			extBtn:SetText(displayText)
			attachedFrame:Hide()
			return nil
		end,
		GetButton = function(_, id) return extTabs[id] and extTabs[id].btn or nil end,
		SetSelected = function(_, id)
			extSelected = id
			if extTabs[id] and extTabs[id].frameRef then extTabs[id].frameRef:Show() end
		end,
	}
	_G.LibStub = setmetatable({}, {
		__call = function(_, name)
			if name == "LibAHTab-1-0" then return extLibAHTab end
			if origLibStub then return origLibStub(name) end
			return nil
		end,
	})
	local mockAuctionatorAH = CreateFrame("Frame", "MockAuctionatorAHFrame", UIParent)
	mockAuctionatorAH:SetSize(820, 540)
	mockAuctionatorAH.Tabs = { CreateFrame("Button", "MockAucTab1", UIParent) }
	mockAuctionatorAH.IsShown = function() return true end
	mockAuctionatorAH.SetDisplayMode = function() end
	_G.AuctionHouseFrame = mockAuctionatorAH
	tab.EnsureAttached()
	check(tab.tabButton == extBtn and extBtn:GetText() == "MM Sell",
		"RegC: Real LibAHTab CreateTab returning nil resolves tabButton via GetButton")
	check(tab.frame and tab.frame.GetParent and tab.frame:GetParent() == mockAuctionatorAH,
		"RegC: EnsureAttached reparents MM Sell frame onto active AuctionHouseFrame")
	tab.SelectTab()
	check(extSelected == "MerchantMaster_Sell" and tab.IsShown(),
		"RegC: SelectTab delegates through external LibAHTab SetSelected cleanly")
	tab.OnAuctionHouseClosed()
	_G.LibStub = origLibStub

	if MerchantMasterDB then
		if MerchantMasterDB.ahDaily and MerchantMasterDB.ahDaily[econ] then
			MerchantMasterDB.ahDaily[econ][96001] = nil
		end
		MerchantMasterDB.ahDaily = origDaily
	end
	_G.hooksecurefunc = origHookSec
	_G.AuctionHouseFrame = origAHF
	_G.C_AuctionHouse = origAH
	_G.C_Container = origCCont
	_G.GetCursorInfo = origCurInfo
	_G.ClearCursor = origClearCur
	_G.GetItemInfo = origGetItemInfo
	_G.C_Item = origCItem
	bagDirtyReset()
end
runStandaloneMMSellTabRegression()

-- Regression D: Sell Auto-Refresh (SelectTab / atAH / 0.45s retry + cancel) & TopBar Redesign (UcBtns, Equip/Vendor, Wide/Compact Bounds)
local function runSellAutoRefreshAndTopBarRedesignTests()
	local of = ns.MarketScan.OrderFlow
	local tab = ns.AHSellTab
	local origAHF = _G.AuctionHouseFrame
	local origAH = _G.C_AuctionHouse
	local origCCont = _G.C_Container
	local origGetItemInfo = _G.GetItemInfo
	local origCItem = _G.C_Item
	local origGetTime = _G.GetTime
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origTryAcquire = ns.AHChannel and ns.AHChannel.TryAcquire

	local simTime = 1000.0
	_G.GetTime = function() return simTime end

	local pendingTimers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			pendingTimers[#pendingTimers + 1] = { at = simTime + (delay or 0), delay = delay or 0, fn = fn, fired = false }
		end
	end
	local function runTimers(dt)
		simTime = simTime + (dt or 0)
		local i = 1
		while i <= #pendingTimers do
			local t = pendingTimers[i]
			if not t.fired and t.at <= simTime + 1e-6 then
				t.fired = true
				t.fn()
			end
			i = i + 1
		end
	end

	local ahOpen = true
	local mockAHF = CreateFrame("Frame", "MockSellRefreshAHFrame", UIParent)
	mockAHF:SetSize(1080, 660)
	mockAHF.IsShown = function() return ahOpen end
	mockAHF.SetDisplayMode = function() end
	_G.AuctionHouseFrame = mockAHF

	local mockBag = {
		[1] = { itemID = 97001, stackCount = 12, quality = 1, isLocked = false, isBound = false,
			hyperlink = "|cffffffff|Hitem:97001::::::::60:::::::|h[Refresh Elixir]|h|r" },
		[2] = { itemID = 97002, stackCount = 1, quality = 3, isLocked = false, isBound = false,
			hyperlink = "|cff0070dd|Hitem:97002::::::::60:::::::|h[Refresh Helm]|h|r" },
	}
	local meta = {
		[97001] = { name = "Refresh Elixir", quality = 1, ilvl = 55, class = "Consumable", classID = 0, maxStack = 20, vendor = 500 },
		[97002] = { name = "Refresh Helm", quality = 3, ilvl = 62, class = "Armor", classID = 4, maxStack = 1, vendor = 2500 },
	}
	_G.C_Container = {
		GetContainerNumSlots = function(b) return (b == 0) and 2 or 0 end,
		GetContainerItemInfo = function(b, s) return (b == 0) and mockBag[s] or nil end,
	}
	_G.GetItemInfo = function(q)
		local id = tonumber(q) or tonumber(tostring(q or ""):match("item:(%d+)"))
		local m = id and meta[id]
		if not m then return nil end
		return m.name, "|cffffffff|Hitem:" .. id .. "|h[" .. m.name .. "]|h|r", m.quality, m.ilvl, 45, m.class, m.class, m.maxStack, "", 134400, m.vendor, m.classID, 0
	end
	_G.C_Item = {
		GetItemInfo = _G.GetItemInfo,
		GetItemIconByID = function() return 134400 end,
		DoesItemExist = function(loc) return loc and mockBag[loc.slotIndex] ~= nil end,
		IsBound = function() return false end,
	}

	local throttleReady = true
	local channelBusy = false
	local searchDispatches = {}
	_G.C_AuctionHouse = {
		IsSellItemValid = function() return true end,
		GetItemCommodityStatus = function(loc)
			local s = loc and mockBag[loc.slotIndex]
			return (s and s.itemID == 97002) and 1 or 2
		end,
		GetItemKeyFromItem = function(loc)
			local s = loc and mockBag[loc.slotIndex]
			local id = s and s.itemID or 0
			return { itemID = id, itemLevel = (id == 97002) and 62 or 0, itemSuffix = 0, battlePetSpeciesID = 0 }
		end,
		MakeItemKey = function(id, ilvl) return { itemID = id, itemLevel = ilvl or 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
		GetItemKeyInfo = function(k) return { itemID = k.itemID, isCommodity = (k.itemID ~= 97002) } end,
		SendSellSearchQuery = function(k) searchDispatches[#searchDispatches + 1] = k.itemID end,
		SendSearchQuery = function(k) searchDispatches[#searchDispatches + 1] = k.itemID end,
		IsThrottledMessageSystemReady = function() return throttleReady end,
		CalculateCommodityDeposit = function(_, dur, qty) return (dur or 2) * 100 * (qty or 1) end,
		CalculateItemDeposit = function(_, dur, qty) return (dur or 2) * 200 * (qty or 1) end,
	}
	if ns.AHChannel and origTryAcquire then
		ns.AHChannel.TryAcquire = function(owner, opts)
			if channelBusy then return false end
			return origTryAcquire(owner, opts)
		end
	end

	of.ClearSavedState()
	local st = of.GetState()
	local sl = st.stages.sell
	st.env.atAH = false -- intentionally stale to prove live atAH() works!

	-- 1. AddBagItemToSell & SelectSellItem trigger live scan via atAH() even when orderFlow.env.atAH == false
	searchDispatches = {}
	of.AddBagItemToSell(97001, nil, { useDefaultQty = true })
	check(#searchDispatches == 1 and searchDispatches[1] == 97001,
		"RegD: AddBagItemToSell triggers live AH scan via atAH() even when orderFlow.env.atAH == false")
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end

	searchDispatches = {}
	of.AddBagItemToSell(97002, nil, { useDefaultQty = true })
	check(#searchDispatches == 1 and searchDispatches[1] == 97002,
		"RegD: AddBagItemToSell triggers live AH scan for equipment (97002) via atAH()")
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end

	searchDispatches = {}
	of.SelectSellItem(1)
	check(#searchDispatches == 1 and searchDispatches[1] == 97001,
		"RegD: SelectSellItem triggers live AH scan via atAH() even when orderFlow.env.atAH == false")
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end

	-- 2. SelectTab ALWAYS refreshes even when cur.listingsScanned == true, dedupes within 2s, resets on HideTab
	sl.items[1].listingsScanned = true
	tab.HideTab()
	searchDispatches = {}
	tab.SelectTab()
	check(#searchDispatches == 1 and searchDispatches[1] == 97001,
		"RegD: SelectTab triggers live AH scan even when cur.listingsScanned == true")
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end

	-- Rapid re-call within 2s dedupes
	simTime = simTime + 0.5
	searchDispatches = {}
	tab.SelectTab()
	check(#searchDispatches == 0,
		"RegD: Rapid SelectTab within 2s dedupes redundant same-item scan")

	-- HideTab resets dedupe -> reopening immediately scans even within 2s
	tab.HideTab()
	searchDispatches = {}
	tab.SelectTab()
	check(#searchDispatches == 1 and searchDispatches[1] == 97001,
		"RegD: HideTab resets auto-scan dedupe so reopening MM Sell immediately refreshes live AH")
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end

	-- 3. Throttled / channel_busy schedule a single 0.45s retry; executes when ready & cancels on AH close or Vendor switch
	pendingTimers = {}
	searchDispatches = {}
	throttleReady = false
	local okTh, errTh = of.ScanSellItemMarket(1, "select")
	check(okTh == false and errTh == "throttled" and #pendingTimers == 1 and math.abs(pendingTimers[1].delay - 0.45) < 0.01,
		"RegD: Throttled ScanSellItemMarket schedules a single 0.45s retry timer")
	throttleReady = true
	runTimers(0.45)
	check(#searchDispatches == 1 and searchDispatches[1] == 97001,
		"RegD: 0.45s throttled retry dispatches live scan once AH throttle clears")
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end

	-- channel_busy schedules 0.45s retry -> executes once channel releases
	pendingTimers = {}
	searchDispatches = {}
	channelBusy = true
	local okBusy, errBusy = of.ScanSellItemMarket(1, "select")
	check(okBusy == false and errBusy == "channel_busy" and #pendingTimers == 1,
		"RegD: channel_busy ScanSellItemMarket schedules a single 0.45s retry timer")
	channelBusy = false
	runTimers(0.45)
	check(#searchDispatches == 1 and searchDispatches[1] == 97001,
		"RegD: 0.45s channel_busy retry dispatches live scan once AHChannel clears")
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end

	-- Retry cancels cleanly if OnAuctionHouseClosed fires before 0.45s (even if AH reopens before 0.45s!)
	pendingTimers = {}
	searchDispatches = {}
	throttleReady = false
	of.ScanSellItemMarket(1, "select")
	of.OnAuctionHouseClosed()
	throttleReady = true
	ahOpen = true
	runTimers(0.45)
	check(#searchDispatches == 0,
		"RegD: 0.45s retry cancels cleanly after OnAuctionHouseClosed (searchSerial guard)")

	-- Retry cancels cleanly if item switches to vendor before 0.45s
	pendingTimers = {}
	searchDispatches = {}
	throttleReady = false
	of.ScanSellItemMarket(1, "select")
	sl.items[1].channel = "vendor"
	throttleReady = true
	runTimers(0.45)
	check(#searchDispatches == 0,
		"RegD: 0.45s retry cancels cleanly when item channel switches to vendor")
	sl.items[1].channel = "ah"
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end

	-- 4. Side-by-side sellUcBtns (Match, -1c, -1s, -1%)
	check(tab.sellUcBtns and #tab.sellUcBtns == 4,
		"RegD: sellUcBtns exposes 4 side-by-side undercut rule buttons")
	tab.sellUcBtns[2]:Click("LeftButton")
	check(sl.undercutMode == "1c", "RegD: sellUcBtns[2] sets undercutMode = '1c'")
	tab.sellUcBtns[3]:Click("LeftButton")
	check(sl.undercutMode == "1s", "RegD: sellUcBtns[3] sets undercutMode = '1s'")
	tab.sellUcBtns[4]:Click("LeftButton")
	check(sl.undercutMode == "pct", "RegD: sellUcBtns[4] sets undercutMode = 'pct'")
	tab.sellUcBtns[1]:Click("LeftButton")
	check(sl.undercutMode == "match", "RegD: sellUcBtns[1] sets undercutMode = 'match'")

	-- 5. Commodity vs Equipment vs Vendor visibility & live vendor typing readout
	of.SelectSellItem(1)
	sl.pendingSearch = nil
	tab.Render()
	check(tab.sellUnitRow:IsShown() and not tab.sellBidRow:IsShown(),
		"RegD: Commodity shows Price/Item summary row and hides Starting Bid row")

	of.SelectSellItem(2)
	sl.pendingSearch = nil
	tab.Render()
	check(tab.sellBidRow:IsShown() and tab.sellUnitRow:IsShown() and tab.sellSummaryCard:IsShown(),
		"RegD: Equipment shows Starting Bid row and keeps Price/Item summary card visible")

	-- Vendor-flagged item keeps AH form & Zone 3 Vendor Value alert bar visible cleanly; typing live updates Vendor Value warning!
	sl.items[1].channel = "vendor"
	of.SelectSellItem(1)
	tab.Render()
	check(tab.sellForm:IsShown() and tab.sellVendorBar == nil and tab.sellVendorRow:IsShown()
		and tab.postBtn:IsShown() and tab.sellRefreshBtn:IsShown()
		and tab.sellDurLbl:IsShown() and tab.sellDurBtns[1]:IsShown()
		and tab.sellRuleLbl:IsShown() and tab.sellUcBtns[1]:IsShown(),
		"RegD: MM Sell keeps AH form, Vendor Value bar, Duration, and Rule buttons visible cleanly")

	sl.items[1].channel = "ah"
	sl.pendingSearch = nil
	tab.Render()
	-- Live typing in price boxes triggers sellVendorRow 5% AH cut warning live (vendorSell=500c -> 526c * 0.95 = 499c < 500c!)
	tab.sellPriceGBox:SetText("0")
	tab.sellPriceSBox:SetText("5")
	tab.sellPriceCBox:SetText("26")
	local pOnTxt = tab.sellPriceCBox:GetScript("OnTextChanged")
	if pOnTxt then pOnTxt(tab.sellPriceCBox, true) end
	check(tab.sellVendorRow._isBelowVendor == true and stripColors(tab.sellVendorValFs:GetText()):find("(> AH Net!)", 1, true) ~= nil,
		"RegD: Live typing price 5s26c (95% net 499c < 500c vendor) flags sellVendorRow warning live")
	tab.sellPriceCBox:SetText("27")
	if pOnTxt then pOnTxt(tab.sellPriceCBox, true) end
	check(tab.sellVendorRow._isBelowVendor == false and stripColors(tab.sellVendorValFs:GetText()):find("(> AH Net!)", 1, true) == nil,
		"RegD: Live typing price 5s27c (95% net 500c >= 500c vendor) clears sellVendorRow warning live")

	-- Scroll-perf assertion: 20 bag scrolls + 20 prices scrolls execute ZERO ScanSellableBags / GetContainerItemInfo calls!
	local perfListings = {}
	for i = 1, 30 do
		perfListings[i] = { price = 10000 + i * 100, quantity = 5, containsOwnerItem = (i == 2) }
	end
	sl.items[1].currentListings = perfListings
	sl.items[1].listingsScanned = true
	tab.SetSubTab("prices")
	tab.Render()
	local scanCallsDuringScroll = 0
	local contCallsDuringScroll = 0
	local origScanBags = of.ScanSellableBags
	local origGetCont = _G.C_Container.GetContainerItemInfo
	of.ScanSellableBags = function(...)
		scanCallsDuringScroll = scanCallsDuringScroll + 1
		return origScanBags(...)
	end
	_G.C_Container.GetContainerItemInfo = function(...)
		contCallsDuringScroll = contCallsDuringScroll + 1
		return origGetCont(...)
	end
	local bagWheelFn = tab.sellBagGrid:GetScript("OnMouseWheel")
	local pricesWheelFn = tab.sellPricesListArea:GetScript("OnMouseWheel")
	for i = 1, 20 do
		bagWheelFn(tab.sellBagGrid, (i % 2 == 1) and -1 or 1)
		pricesWheelFn(tab.sellPricesListArea, (i % 2 == 1) and -1 or 1)
	end
	of.ScanSellableBags = origScanBags
	_G.C_Container.GetContainerItemInfo = origGetCont
	check(scanCallsDuringScroll == 0 and contCallsDuringScroll == 0,
		"RegD Perf: 20 bag scrolls + 20 prices scrolls execute 0 ScanSellableBags ("
			.. tostring(scanCallsDuringScroll) .. ") and 0 GetContainerItemInfo (" .. tostring(contCallsDuringScroll) .. ") calls")

	-- 6. Wide (1080px host -> 1048px topBar) and Compact (796px host -> 764px topBar) layoutTopBar bounds: zero overflow past topDiv2
	local function getPointX(widget)
		if widget and widget.GetPoint then
			local _, _, _, x = widget:GetPoint(1)
			return tonumber(x) or 0
		end
		return 0
	end
	mockAHF:SetSize(1080, 660)
	tab.topBar:SetWidth(1048)
	tab.Render()
	local wideFormRight = getPointX(tab.sellForm) + (tab.sellForm:GetWidth() or 0)
	local wideDiv2X = getPointX(tab.topDiv2)
	check(wideDiv2X > 0 and wideFormRight < wideDiv2X,
		"RegD: Wide layoutTopBar keeps sellForm strictly left of topDiv2 (" .. tostring(wideFormRight) .. " < " .. tostring(wideDiv2X) .. ")")

	mockAHF:SetSize(800, 540)
	tab.topBar:SetWidth(768)
	tab.Render()
	local cmpFormRight = getPointX(tab.sellForm) + (tab.sellForm:GetWidth() or 0)
	local cmpDiv2X = getPointX(tab.topDiv2)
	check(cmpDiv2X > 0 and cmpFormRight < cmpDiv2X,
		"RegD: Compact (768px) layoutTopBar keeps sellForm strictly left of topDiv2 (" .. tostring(cmpFormRight) .. " < " .. tostring(cmpDiv2X) .. ")")

	-- 7. Wave 2 MM Sell UX Upgrades: Zero-shift Notice Bar, hint removal, hover/press polish, Zone 2/3 layout, 5-row live Summary Card
	mockAHF:SetSize(1080, 660)
	tab.topBar:SetWidth(1048)

	-- 7a. Always-shown noticeBar ("Waiting for first action..." when nil) & zero layout shift on sellBagPane
	sl.notice = nil
	sl.noticeKind = nil
	tab.Render()
	check(tab.noticeBar ~= nil and tab.noticeBar:IsShown() == true
		and stripColors(tab.noticeFs:GetText()) == "Waiting for first action...",
		"Sell UX: noticeBar stays visible with 'Waiting for first action...' when sl.notice is nil")
	local bagP1, bagRel1, bagRp1, bagX1, bagY1 = tab.sellBagPane:GetPoint(1)

	sl.notice = "Added [Refresh Elixir] x12 to Sell Queue"
	sl.noticeKind = "positive"
	tab.Render()
	check(tab.noticeBar:IsShown() == true
		and stripColors(tab.noticeFs:GetText()):find("Added [Refresh Elixir]", 1, true) ~= nil,
		"Sell UX: noticeBar renders active positive notice text")
	local bagP2, bagRel2, bagRp2, bagX2, bagY2 = tab.sellBagPane:GetPoint(1)
	check(bagP1 == bagP2 and bagRel1 == tab.noticeBar and bagRel2 == tab.noticeBar
		and bagRp1 == bagRp2 and bagX1 == bagX2 and bagY1 == bagY2,
		"Sell UX: sellBagPane anchor never shifts between nil notice and active notice")

	-- 7b. Removed dropHintBox / sellBagHintFs while iconDropBtn drag/click drop still works
	check(tab.dropHintBox == nil and tab.sellBagHintFs == nil,
		"Sell UX: dropHintBox and sellBagHintFs are removed (nil)")
	local origGetCursorInfo = _G.GetCursorInfo
	local origCCursor = _G.C_Cursor
	local origClearCursor = _G.ClearCursor
	_G.GetCursorInfo = function() return "item", 97001, "|cffffffff|Hitem:97001|h[Refresh Elixir]|h|r" end
	_G.C_Cursor = { GetCursorItem = function() return { bagID = 0, slotIndex = 1 } end }
	_G.ClearCursor = function() end
	local dropOk = false
	local origDropPulse = tab.iconDropBtn.PlayPressPulse
	local dropPulsed = false
	tab.iconDropBtn.PlayPressPulse = function(self, ...)
		dropPulsed = true
		return origDropPulse(self, ...)
	end
	if tab.iconDropBtn:GetScript("OnReceiveDrag") then
		tab.iconDropBtn:GetScript("OnReceiveDrag")(tab.iconDropBtn)
		dropOk = true
	end
	tab.iconDropBtn.PlayPressPulse = origDropPulse
	_G.GetCursorInfo = origGetCursorInfo
	_G.C_Cursor = origCCursor
	_G.ClearCursor = origClearCursor
	runTimers(0.12)
	check(dropOk and dropPulsed and sl.items[1] and sl.items[1].itemID == 97001,
		"Sell UX: iconDropBtn OnReceiveDrag triggers PlayPressPulse and stages cursor item cleanly")

	-- 7c. Hover highlight (hoverTex), press micro-animation (pressTex, OnMouseDown/OnMouseUp/PostClick, PlayPressPulse) & ZERO OnUpdate
	local function verifyInteractivePolish(widget, label, isTile)
		check(widget ~= nil, "Sell UX: " .. label .. " exists")
		check(widget.hoverTex ~= nil and widget.pressTex ~= nil,
			"Sell UX: " .. label .. " pre-allocates hoverTex and pressTex")
		check(type(widget.PlayPressPulse) == "function",
			"Sell UX: " .. label .. " exposes PlayPressPulse()")
		check(widget.GetScript and widget:GetScript("OnUpdate") == nil,
			"Sell UX: " .. label .. " has ZERO OnUpdate script")
		local onEnter = widget:GetScript("OnEnter")
		local onLeave = widget:GetScript("OnLeave")
		local onDown = widget:GetScript("OnMouseDown")
		local onUp = widget:GetScript("OnMouseUp")
		local postClick = widget:GetScript("PostClick")
		check(type(onEnter) == "function" and type(onLeave) == "function"
			and type(onDown) == "function" and type(onUp) == "function",
			"Sell UX: " .. label .. " defines OnEnter, OnLeave, OnMouseDown, OnMouseUp")
		if not isTile then
			check(type(postClick) == "function", "Sell UX: " .. label .. " defines PostClick press pulse")
		end
		onEnter(widget)
		check(widget.hoverTex:IsShown() == true, "Sell UX: " .. label .. " OnEnter shows hoverTex")
		onLeave(widget)
		check(widget.hoverTex:IsShown() == false, "Sell UX: " .. label .. " OnLeave hides hoverTex")
		onDown(widget)
		check(widget._pressed == true, "Sell UX: " .. label .. " OnMouseDown sets _pressed")
		if not isTile then
			check(widget.pressTex:IsShown() == true, "Sell UX: " .. label .. " OnMouseDown shows pressTex")
		end
		onUp(widget)
		check(widget._pressed == false and widget.pressTex:IsShown() == false,
			"Sell UX: " .. label .. " OnMouseUp clears _pressed and hides pressTex")
		widget:PlayPressPulse()
		check(widget.pressTex:IsShown() == true, "Sell UX: " .. label .. " PlayPressPulse shows pressTex")
		runTimers(0.12)
		check(widget.pressTex:IsShown() == false, "Sell UX: " .. label .. " PlayPressPulse restores pressTex after timer")
	end

	of.SelectSellItem(1)
	sl.pendingSearch = nil
	tab.Render()
	verifyInteractivePolish(tab.sellBagTiles[1], "sellBagTiles[1]", true)
	verifyInteractivePolish(tab.postBtn, "postBtn", false)
	verifyInteractivePolish(tab.sellRefreshBtn, "sellRefreshBtn", false)
	verifyInteractivePolish(tab.sellUcBtns[1], "sellUcBtns[1]", false)
	verifyInteractivePolish(tab.sellDurBtns[1], "sellDurBtns[1]", false)

	-- 7d. Layout hierarchy: sellUcBtns in sellForm below sellPriceRow; sellDurBtns in sellZone3 between sellVendorRow and sellSummaryCard
	local function getPointY(widget)
		if widget and widget.GetPoint then
			local _, _, _, _, y = widget:GetPoint(1)
			return tonumber(y) or 0
		end
		return 0
	end
	check(tab.sellRuleRow:GetParent() == tab.sellForm
		and tab.sellUcBtns[1]:GetParent() == tab.sellRuleRow
		and getPointY(tab.sellRuleRow) < getPointY(tab.sellPriceRow),
		"Sell UX: sellUcBtns sit inside sellForm strictly below sellPriceRow")
	check(tab.sellDurRow:GetParent() == tab.sellZone3
		and tab.sellDurBtns[1]:GetParent() == tab.sellDurRow
		and tab.sellDepRow and tab.sellDepRow:GetParent() == tab.sellZone3
		and getPointY(tab.sellDurRow) < getPointY(tab.sellVendorRow)
		and getPointY(tab.sellDepRow) < getPointY(tab.sellDurRow)
		and getPointY(tab.sellSummaryCard) < getPointY(tab.sellDepRow),
		"Sell UX: sellDepRow stands alone in sellZone3 strictly between sellDurRow and sellSummaryCard")

	local function fsSizeOf(fs)
		if fs and fs.GetFont then return select(2, fs:GetFont()) end
		return nil
	end
	check(fsSizeOf(tab.sellVendorLbl) == 10 and fsSizeOf(tab.sellVendorValFs) == 10
		and fsSizeOf(tab.sellDepLbl) == 10 and fsSizeOf(tab.sellDepValFs) == 10
		and fsSizeOf(tab.sellUnitLbl) == 10 and fsSizeOf(tab.sellUnitSummaryFs) == 10
		and fsSizeOf(tab.sellTotalLbl) == 10 and fsSizeOf(tab.sellTotalValFs) == 10
		and fsSizeOf(tab.sellCutLbl) == 10 and fsSizeOf(tab.sellCutValFs) == 10
		and fsSizeOf(tab.sellNetLbl) == 11 and fsSizeOf(tab.sellNetValFs) == 11,
		"Sell UX: uniform 10pt summary/deposit row fonts and 11pt Net Payout font")

	-- 7e. sellSummaryCard renders all 5 summary rows and updates live on Price/Qty typing & Duration switch
	check(tab.sellSummaryCard:IsShown() == true and tab.sellUnitRow:IsShown() == true,
		"Sell UX: sellSummaryCard and sellUnitRow are visible")
	check(stripColors(tab.sellUnitLbl:GetText()):find("Price / Item", 1, true) ~= nil
		and stripColors(tab.sellTotalLbl:GetText()):find("Total Price", 1, true) ~= nil
		and stripColors(tab.sellCutLbl:GetText()):find("AH Cut (5%)", 1, true) ~= nil
		and stripColors(tab.sellDepLbl:GetText()):find("Deposit", 1, true) ~= nil
		and stripColors(tab.sellNetLbl:GetText()):find("Net Payout (95%)", 1, true) ~= nil,
		"Sell UX: sellSummaryCard displays all 5 summary row labels")

	of.SelectSellItem(1)
	sl.pendingSearch = nil
	tab.Render()
	tab.sellQtyBox:SetText("3")
	local qOnTxt = tab.sellQtyBox:GetScript("OnTextChanged")
	if qOnTxt then qOnTxt(tab.sellQtyBox, true) end
	tab.sellPriceGBox:SetText("10")
	tab.sellPriceSBox:SetText("0")
	tab.sellPriceCBox:SetText("0")
	if pOnTxt then pOnTxt(tab.sellPriceCBox, true) end
	-- 3 * 10g = 30g gross; 5% cut = 1g 50s; 95% net = 28g 50s
	local function normCoin(s)
		return stripColors(s)
			:gsub("|T[^|]*GoldIcon[^|]*|t", "g")
			:gsub("|T[^|]*SilverIcon[^|]*|t", "s")
			:gsub("|T[^|]*CopperIcon[^|]*|t", "c")
	end
	local unitTxt = normCoin(tab.sellUnitSummaryFs:GetText())
	local totalTxt = normCoin(tab.sellTotalValFs:GetText())
	local cutTxt = normCoin(tab.sellCutValFs:GetText())
	local netTxt = normCoin(tab.sellNetValFs:GetText())
	check(unitTxt:find("10g", 1, true) ~= nil and unitTxt:find("Net", 1, true) == nil and unitTxt:find("9g 50s", 1, true) == nil,
		"Sell UX: Price/Item summary updates live to 10g without (Net ...), got: " .. unitTxt)
	check(tostring(tab.sellPriceGTag:GetText() or ""):find("UI-GoldIcon", 1, true) ~= nil
		and tostring(tab.sellPriceSTag:GetText() or ""):find("UI-SilverIcon", 1, true) ~= nil
		and tostring(tab.sellPriceCTag:GetText() or ""):find("UI-CopperIcon", 1, true) ~= nil
		and tostring(tab.sellBidGTag:GetText() or ""):find("UI-GoldIcon", 1, true) ~= nil
		and tostring(tab.sellBidSTag:GetText() or ""):find("UI-SilverIcon", 1, true) ~= nil
		and tostring(tab.sellBidCTag:GetText() or ""):find("UI-CopperIcon", 1, true) ~= nil,
		"Sell UX: Unit Price and Starting Bid inputs use coin texture icons instead of g/s/c letters")
	check(totalTxt:find("30g", 1, true) ~= nil,
		"Sell UX: Total Price updates live to 30g, got: " .. totalTxt)
	check(cutTxt:find("1g 50s", 1, true) ~= nil,
		"Sell UX: AH Cut (5%) updates live to -1g 50s, got: " .. cutTxt)
	check(netTxt:find("28g 50s", 1, true) ~= nil,
		"Sell UX: Net Payout (95%) updates live to 28g 50s, got: " .. netTxt)

	local depBeforeDur = stripColors(tab.sellDepValFs:GetText())
	tab.sellDurBtns[3]:Click("LeftButton") -- switch 8h -> 24h
	local depLblAfter = stripColors(tab.sellDepLbl:GetText())
	local depAfterDur = stripColors(tab.sellDepValFs:GetText())
	check(depLblAfter:find("24h", 1, true) ~= nil and depAfterDur ~= depBeforeDur,
		"Sell UX: switching duration to 24h updates Deposit label and value live")

	-- 7f. Bottom AH MerchantMaster logo button next to MM Sell opens AH Buying Task Strip
	if app.ensureAuctionHouseMMTab then
		local ahMMTab = app.ensureAuctionHouseMMTab()
		check(ahMMTab ~= nil and ahMMTab == _G.MerchantMasterAHTabBtn and ahMMTab:IsShown(),
			"AH bottom MerchantMaster logo tab button is created and visible beside MM Sell")
		local pt = ahMMTab._points and ahMMTab._points[1]
		check(pt and pt[1] == "TOPLEFT" and pt[3] == "TOPRIGHT",
			"MerchantMasterAHTabBtn anchors TOPLEFT -> TOPRIGHT beside MM Sell tab")
		local onClick = ahMMTab:GetScript("OnClick")
		check(type(onClick) == "function", "MerchantMasterAHTabBtn registers Left/Right OnClick")
		onClick(ahMMTab, "LeftButton")
		check(app.ui and app.ui.cartBuyerModal and app.ui.cartBuyerModal:IsShown(),
			"Clicking MerchantMasterAHTabBtn opens the AH Buying Task Strip")
		if app.exitAHBuyingMode then app.exitAHBuyingMode(false) end
		if app.ui and app.ui.cartBuyerModal and app.ui.cartBuyerModal.Hide then
			app.ui.cartBuyerModal:Hide()
		end
		ahMMTab:Hide()
	end

	-- 7g. MM Sell vs Buyer List notice isolation across actions, tab switches, and LoadFromShoppingRows
	of.LoadFromShoppingRows({
		{ name = "Buyer Herb", itemID = 97010, qty = 2, ahUnitPrice = 10000 },
	}, { title = "Notice Isolation Test" })
	sl = st.stages.sell
	st.notice = "PRICE JUMP! Cart expected 1g ea, live AH is 2g ea (+100%)."
	st.noticeKind = "danger"
	sl.notice = nil
	sl.noticeKind = "info"
	tab.SelectTab()
	tab.Render()
	check(stripColors(tab.noticeFs:GetText()) == "Waiting for first action...",
		"Notice isolation: Buyer List danger alert never leaks into MM Sell noticeBar")

	local origGetMoneyIso = _G.GetMoney
	local origPostCommIso = _G.C_AuctionHouse.PostCommodity
	_G.GetMoney = function() return 5000000 end
	_G.C_AuctionHouse.PostCommodity = function() return false end
	of.AddBagItemToSell(97001, nil, { useDefaultQty = true })
	sl.pendingSearch = nil
	if ns.AHChannel and ns.AHChannel.Release then ns.AHChannel.Release("orderflow_sell") end
	of.SetSellItemPrice(1, 50000, 0)
	local okPostIso = of.PostSellItem(1, { qty = 2, duration = 2, unitPrice = 50000 })
	check(okPostIso == true, "Notice isolation: PostSellItem succeeds cleanly in Sell test harness")
	ns.MarketScan.HandleEvent("AUCTION_HOUSE_AUCTION_CREATED", 97901)
	_G.C_AuctionHouse.PostCommodity = origPostCommIso
	_G.GetMoney = origGetMoneyIso

	tab.Render()
	check((sl.notice or ""):find("Posted Refresh Elixirx2", 1, true) ~= nil
		and sl.noticeKind == "positive"
		and stripColors(tab.noticeFs:GetText()):find("Posted Refresh Elixirx2", 1, true) ~= nil
		and st.notice == "PRICE JUMP! Cart expected 1g ea, live AH is 2g ea (+100%)."
		and st.noticeKind == "danger"
		and cb.GetState().notice == "PRICE JUMP! Cart expected 1g ea, live AH is 2g ea (+100%).",
		"Notice isolation: MM Sell post updates only sl.notice/tab.noticeFs while Buyer List alert stays intact")

	-- Switch MM Sell -> Buyer List -> MM Sell and verify each keeps its own banner message
	tab.HideTab()
	of.SetActiveStage("ah")
	modal.Render()
	check(modal.noticeBar:IsShown() and stripColors(modal.noticeFs:GetText()):find("PRICE JUMP!", 1, true) ~= nil
		and (sl.notice or ""):find("Posted Refresh Elixirx2", 1, true) ~= nil,
		"Notice isolation: switching to Buyer List displays Buyer List alert without losing MM Sell notice")

	tab.SelectTab()
	tab.Render()
	check(stripColors(tab.noticeFs:GetText()):find("Posted Refresh Elixirx2", 1, true) ~= nil
		and stripColors(modal.noticeFs:GetText()):find("PRICE JUMP!", 1, true) ~= nil,
		"Notice isolation: switching back to MM Sell restores MM Sell notice while Buyer List keeps its own")

	-- LoadFromShoppingRows(preserveProgress=true) preserves MM Sell's notice cleanly
	of.LoadFromShoppingRows({
		{ name = "Buyer Herb", itemID = 97010, qty = 2, ahUnitPrice = 10000 },
	}, { title = "Notice Isolation Test", preserveProgress = true })
	sl = st.stages.sell
	tab.Render()
	check((sl.notice or ""):find("Posted Refresh Elixirx2", 1, true) ~= nil
		and sl.noticeKind == "positive"
		and st.notice == nil,
		"Notice isolation: LoadFromShoppingRows(preserveProgress) keeps sl.notice while resetting Buyer List st.notice")

	-- 7h. Sell Cost & Break-Even readout (wide + narrow responsive, live typing loss tinting, non-blocking post, tooltips, loot, cleared state)
	do
		local origGetCostBasis = ns.GetItemCostBasis
		local costState = { unit = 100000, kind = "craft_basis", be = 105264, label = "Your Craft Cost", short = "Craft", basisQty = 2, src = "craft", cut = 0.05 }
		ns.GetItemCostBasis = function(id, _, opts)
			if id == 97001 then
				if costState.none then return nil, nil, nil, nil end
				if costState.loot then
					return 0, "loot", 0, { label = "Looted (0 cost)", shortLabel = "Looted", basisQty = 3, src = "loot", cut = 0.05, isLoot = true }
				end
				local cut = (type(opts) == "table" and (opts.applyAHCut == false or opts.channel == "vendor")) and 0 or (costState.cut or 0.05)
				local be = (cut > 0) and math.ceil(costState.unit / (1 - cut)) or costState.unit
				return costState.unit, costState.kind, be, {
					label = costState.label,
					shortLabel = costState.short,
					basisQty = costState.basisQty,
					src = costState.src,
					cut = cut,
				}
			end
			return origGetCostBasis and origGetCostBasis(id, _, opts)
		end

		of.AddBagItemToSell(97001, nil, { useDefaultQty = true })
		tab.SelectTab()
		tab._costRefCache = nil
		if tab.topBar.SetWidth then tab.topBar:SetWidth(1048) end
		local wideHook = tab.topBar:GetScript("OnSizeChanged")
		if wideHook then wideHook(tab.topBar) end
		of.SelectSellItem(1)
		sl.pendingSearch = nil
		tab.Render()

		-- Type losing unit price (9g, net 8g 55s < 10g Craft Cost -> BE 10g 52s 64c)
		tab.sellQtyBox:SetText("4")
		if qOnTxt then qOnTxt(tab.sellQtyBox, true) end
		tab.sellPriceGBox:SetText("9")
		tab.sellPriceSBox:SetText("0")
		tab.sellPriceCBox:SetText("0")
		if pOnTxt then pOnTxt(tab.sellPriceCBox, true) end

		local costTxtWide = normCoin(tab.sellCostFs and tab.sellCostFs:GetText() or "")
		check(tab.sellCostRow ~= nil and tab.sellCostRow:IsShown() == true
			and tab.sellCostRow._isBelowCost == true
			and costTxtWide:find("Craft", 1, true) ~= nil
			and costTxtWide:find("10g", 1, true) ~= nil
			and costTxtWide:find("BE", 1, true) ~= nil
			and tab.postBtn:IsEnabled() == true,
			"Sell Cost strip shows Craft + BE in wide mode, flags _isBelowCost=true on 9g loss, and keeps Post button enabled: " .. costTxtWide)
		local pHex = (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette().hexPositive) or "30d158"
		local _pal = (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or {}
		local dHex = _pal.hexDangerText or _pal.hexDanger or "ff7074"
		check(stripColors(tab.sellNetLbl:GetText()):find("Net Payout (95%)", 1, true) ~= nil
			and (tab.sellNetLbl:GetText() or ""):find(dHex, 1, true) ~= nil
			and (tab.sellNetLbl:GetText() or ""):find(pHex, 1, true) == nil,
			"Zone 3 Net Payout keeps exact label and tints danger red when below cost")

		-- Hover tooltips on sellCostRow and sellSummaryCard show Craft Cost, Break-Even, and Est. Profit / Item
		local costTipLines = {}
		local origAddLine, origAddDbl = _G.GameTooltip.AddLine, _G.GameTooltip.AddDoubleLine
		_G.GameTooltip.AddLine = function(self, l, ...) costTipLines[#costTipLines + 1] = tostring(l); if origAddLine then return origAddLine(self, l, ...) end end
		_G.GameTooltip.AddDoubleLine = function(self, l, r, ...) costTipLines[#costTipLines + 1] = tostring(l) .. " :: " .. tostring(r); if origAddDbl then return origAddDbl(self, l, r, ...) end end
		local enterCost = tab.sellCostRow:GetScript("OnEnter")
		if enterCost then enterCost(tab.sellCostRow) end
		local joinedTip = table.concat(costTipLines, "\n")
		check(joinedTip:find("Your Craft Cost", 1, true) ~= nil
			and joinedTip:find("Break-Even (5% AH, excl. deposit)", 1, true) ~= nil
			and joinedTip:find("Est. Profit / Item", 1, true) ~= nil
			and joinedTip:find("ledger 2/4", 1, true) ~= nil,
			"sellCostRow hover tooltip renders source, break-even, per-item P/L, and partial ledger note")
		costTipLines = {}
		local enterSum = tab.sellSummaryCard:GetScript("OnEnter")
		if enterSum then enterSum(tab.sellSummaryCard) end
		local sumJoined = table.concat(costTipLines, "\n")
		check(sumJoined:find("Cost Source :: Your Craft Cost", 1, true) ~= nil
			and sumJoined:find("Break-Even (5% AH, excl. deposit)", 1, true) ~= nil,
			"sellSummaryCard dynamic hover tooltip includes active item cost and break-even")
		_G.GameTooltip.AddLine, _G.GameTooltip.AddDoubleLine = origAddLine, origAddDbl

		-- Narrow 768px layout switches to compact BE format (no clipping) & profitable 12g clears loss
		if tab.topBar.SetWidth then tab.topBar:SetWidth(768) end
		if tab.sellCostRow.SetWidth then tab.sellCostRow:SetWidth(160) end
		if wideHook then wideHook(tab.topBar) end
		tab.sellPriceGBox:SetText("12")
		if pOnTxt then pOnTxt(tab.sellPriceCBox, true) end
		local costTxtNarrow = normCoin(tab.sellCostFs and tab.sellCostFs:GetText() or "")
		check(tab.sellCostRow._isBelowCost == false
			and costTxtNarrow:find("BE ", 1, true) == 1
			and costTxtNarrow:find("Craft", 1, true) == nil,
			"Sell Cost strip uses compact 'BE ...' text in narrow 768px AH frame when profitable: " .. costTxtNarrow)

		-- Restore wide width and verify 0-cost loot shows Looted (0c cost) without false red warning
		if tab.topBar.SetWidth then tab.topBar:SetWidth(1048) end
		if tab.sellCostRow.SetWidth then tab.sellCostRow:SetWidth(270) end
		if wideHook then wideHook(tab.topBar) end
		costState.loot = true
		tab._costRefCache = nil
		tab.Render()
		check(tab.sellCostRow:IsShown() == true and tab.sellCostRow._isBelowCost == false
			and stripColors(tab.sellCostFs:GetText()) == "Looted (0c cost)",
			"0-cost looted item displays 'Looted (0c cost)' with _isBelowCost=false")

		-- Explicit manualGAK=0 shows 'Manual (0c cost)' (NOT 'Looted (0c cost)')
		costState.loot = nil
		local oldRealCost = origGetCostBasis
		ns.GetItemCostBasis = function(id, econArg, optsArg)
			if id == 97001 and costState.manualZero then
				return 0, "manual", 0, { label = "Buy Cost (Manual)", shortLabel = "Manual", basisQty = 0, cut = 0.05, isManual = true }
			end
			return oldRealCost and oldRealCost(id, econArg, optsArg)
		end
		costState.manualZero = true
		tab._costRefCache = nil
		tab.Render()
		check(tab.sellCostRow:IsShown() == true and tab.sellCostRow._isBelowCost == false
			and stripColors(tab.sellCostFs:GetText()) == "Manual (0c cost)",
			"manualGAK=0 displays 'Manual (0c cost)' instead of 'Looted (0c cost)'")
		costState.manualZero = nil

		-- Cleared/empty slot hides sellCostRow cleanly
		sl.items[1].status = "done"
		sl.items[1].remaining = 0
		tab._costRefCache = nil
		tab.Render()
		check(tab.sellCostRow:IsShown() == false and tab.sellCostRow._isBelowCost == false,
			"Completed/empty Sell slot hides sellCostRow cleanly")

		ns.GetItemCostBasis = origGetCostBasis
		tab._costRefCache = nil
	end

	-- 7i. Unmocked ns.GetItemCostBasis precedence (manualGAK -> Store.Basis -> Est. Craft), 15%/0% cuts, and InvalidateVendorDiscountCache
	do
		local store = ns.Analytics and ns.Analytics.Store
		local origBasisFn = store and store.Basis
		local origGetCut = ns.GetDynamicAHCut
		local origGetCraftOpt = ns.GetItemCraftOption
		local origRecOut = ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[97099]
		local origSP = _G.MerchantMasterDB and _G.MerchantMasterDB.stockPortfolio

		local mockCut = 0.05
		local mockBasisQty, mockBasisAvg, mockBasisSrc = 4, 10000, "craft"
		local mockCraftCost = 20000
		if store then
			store.Basis = function(_, id)
				if id == 97099 then return mockBasisQty, mockBasisAvg, mockBasisSrc end
				return 0, 0, nil
			end
		end
		ns.GetDynamicAHCut = function() return mockCut end
		ns.RECIPES_BY_OUTPUT = ns.RECIPES_BY_OUTPUT or {}
		ns.RECIPES_BY_OUTPUT[97099] = { itemID = 97099, spellID = 97099 }
		ns.GetItemCraftOption = function(id)
			if id == 97099 then return { unitCraftCost = mockCraftCost } end
			return origGetCraftOpt and origGetCraftOpt(id)
		end

		local econKey = (ns.ResolveEconKey and ns.ResolveEconKey()) or "Normal-Horde"
		_G.MerchantMasterDB.stockPortfolio = {
			[econKey] = {
				tracked = {
					["97099"] = { manualGAK = 0, enabled = true },
				},
			},
		}

		-- (1) String-keyed manualGAK = 0 beats Store.Basis; disabled tracked entry falls through to Store.Basis
		local uM0, kM0, beM0, mM0 = ns.GetItemCostBasis(97099, econKey)
		check(uM0 == 0 and kM0 == "manual" and beM0 == 0 and mM0 and mM0.isManual == true,
			"Real GetItemCostBasis: string-keyed manualGAK=0 overrides Store.Basis cleanly")
		_G.MerchantMasterDB.stockPortfolio[econKey].tracked["97099"].enabled = false

		-- (2) Store.Basis craft + 15% Neutral AH cut + 0% vendor cut
		mockCut = 0.15
		local u15, k15, be15, m15 = ns.GetItemCostBasis(97099, econKey)
		check(u15 == 10000 and k15 == "craft_basis" and be15 == 11765 and m15 and m15.label == "Your Craft Cost",
			"Real GetItemCostBasis: craft basis @ 15% Neutral AH cut gives BE=11765 (got " .. tostring(be15) .. ")")
		local uV, kV, beV = ns.GetItemCostBasis(97099, econKey, { channel = "vendor" })
		check(uV == 10000 and kV == "craft_basis" and beV == 10000,
			"Real GetItemCostBasis: vendor channel applies 0% cut so BE == 10000")

		-- (3) 0-cost loot in Store.Basis stays 'loot' (0c) and does NOT fall through to 20000c Est. Craft Cost
		mockBasisQty, mockBasisAvg, mockBasisSrc = 2, 0, "loot"
		local uL, kL, beL = ns.GetItemCostBasis(97099, econKey)
		check(uL == 0 and kL == "loot" and beL == 0,
			"Real GetItemCostBasis: 0-cost looted stock returns 0,'loot' without falling through to Est. Craft Cost")

		-- (4) Empty ledger falls back to memoized GetTooltipCraftCost, and InvalidateVendorDiscountCache clears tooltipCraftMemo
		mockBasisQty, mockBasisAvg, mockBasisSrc = 0, 0, nil
		mockCut = 0.05
		local uC1, kC1, beC1 = ns.GetItemCostBasis(97099, econKey)
		check(uC1 == 20000 and kC1 == "craft" and beC1 == 21053,
			"Real GetItemCostBasis: empty ledger falls back to Est. Craft Cost 20000 (BE=21053)")
		mockCraftCost = 25000
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		local uC2, kC2, beC2 = ns.GetItemCostBasis(97099, econKey)
		check(uC2 == 25000 and kC2 == "craft" and beC2 == 26316,
			"InvalidateVendorDiscountCache busts tooltipCraftMemo so GetItemCostBasis sees updated 25000 craft cost")

		if store then store.Basis = origBasisFn end
		ns.GetDynamicAHCut = origGetCut
		ns.GetItemCraftOption = origGetCraftOpt
		ns.RECIPES_BY_OUTPUT[97099] = origRecOut
		_G.MerchantMasterDB.stockPortfolio = origSP
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
	end

	-- Cleanup
	tab.HideTab()
	of.ClearSavedState()
	if ns.AHChannel and origTryAcquire then ns.AHChannel.TryAcquire = origTryAcquire end
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	_G.GetTime = origGetTime
	_G.AuctionHouseFrame = origAHF
	_G.C_AuctionHouse = origAH
	_G.C_Container = origCCont
	_G.GetItemInfo = origGetItemInfo
	_G.C_Item = origCItem
	if ns.MarketScan and ns.MarketScan.MarkBagsDirty then ns.MarketScan.MarkBagsDirty() end
end
runSellAutoRefreshAndTopBarRedesignTests()

-- 7j. Spec A OrderFlow.ResolveSellSuggestRef, UI_AHSellTab sellSuggestRow & Layout Fixes, and UI_AHBuyTab w=1000..1048 Regression
local function runSellSuggestSpecATests()
	local of = ns.MarketScan.OrderFlow
	local tab = ns.AHSellTab
	local ch = ns.AHChrome
	local buyTab = ns.AHBuyTab
	local store = ns.Analytics and ns.Analytics.Store
	local inv = ns.Analytics and ns.Analytics.Inventory
	local efe = ns.EquipFlipperEngine

	local origAHF = _G.AuctionHouseFrame
	local origAH = _G.C_AuctionHouse
	local origCCont = _G.C_Container
	local origGetItemInfo = _G.GetItemInfo
	local origCItem = _G.C_Item
	local origGetTime = _G.GetTime
	local origTime = _G.time
	local origGetMoney = _G.GetMoney
	local origIsShift = _G.IsShiftKeyDown
	local origGetCostBasis = ns.GetItemCostBasis
	local origQuerySnap = ns.QueryLocalSnapshot
	local origGetMV7 = ns.GetItemMarketValue7d
	local origGetCut = ns.GetDynamicAHCut
	local origGetVendor = ns.GetVendorSellPrice
	local origResolveEcon = ns.ResolveEconKey
	local origCurrEcon = ns.CurrentEconomyInfo
	local origDetectEcon = ns.DetectActiveEconomy
	local origSniper = ns.SniperEngine
	local origGetCachedRow = efe and efe.GetCachedVariantRow
	local origGetCachedPers = efe and efe.GetCachedPersonalRecord
	local origPauseReason = inv and inv.GetBasisAutoResetPauseReason
	local origArmory = ns.ArmoryData
	local origDBEcon = _G.MerchantMasterDB and _G.MerchantMasterDB.economy
	local origDaily = _G.MerchantMasterDB and _G.MerchantMasterDB.ahDaily
	local origThemeMode = (ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode()) or "dark"
	local origThemeSkin = (ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin()) or "standard"

	local function normCoin7j(s)
		return stripColors(s)
			:gsub("|T[^|]*GoldIcon[^|]*|t", "g")
			:gsub("|T[^|]*SilverIcon[^|]*|t", "s")
			:gsub("|T[^|]*CopperIcon[^|]*|t", "c")
	end

	local function getPt(w, idx)
		if not (w and w.GetPoint) then return nil end
		return w:GetPoint(idx or 1)
	end

	local function hasPointAnchor(w, anchorName)
		local np = (w and w.GetNumPoints and w:GetNumPoints()) or 0
		for i = 1, np do
			local a = w:GetPoint(i)
			if a == anchorName then return true end
		end
		return false
	end

	local simNow = 1794360000
	_G.time = function() return simNow end
	_G.GetTime = function() return 2000.0 end
	_G.GetMoney = function() return 50000000 end
	_G.IsShiftKeyDown = function() return false end

	-- -------------------------------------------------------------------------
	-- 7j-1. OrderFlow.ResolveSellSuggestRef (All 5 Steps, F1/F2/F3/F10)
	-- -------------------------------------------------------------------------
	do
		local ahOpen = false
		local mockAHF = CreateFrame("Frame", "MockSpecAAHFrame", UIParent)
		mockAHF:SetSize(1048, 538)
		mockAHF.IsShown = function() return ahOpen end
		mockAHF.SetDisplayMode = function() end
		_G.AuctionHouseFrame = mockAHF

		of.ClearSavedState()
		local sl = of.GetState().stages.sell
		sl.duration = 3 -- 24h
		sl.equipDuration = 3
		sl.undercutMode = "match"
		sl.undercutPct = 1

		-- Disable external snapshot/EFE side effects for deterministic unit assertions
		ns.QueryLocalSnapshot = function() return nil, nil end
		ns.GetItemMarketValue7d = function() return nil end
		if efe then
			efe.GetCachedVariantRow = function() return nil end
			efe.GetCachedPersonalRecord = function() return nil end
		end

		-- Early hide guards: nil, vendor channel, soulbound
		check(of.ResolveSellSuggestRef(nil, nil, "Normal-Horde") == nil,
			"7j: ResolveSellSuggestRef(nil) returns nil")
		check(of.ResolveSellSuggestRef({ itemID = 97801, channel = "vendor", vendorSell = 5000 }, nil, "Normal-Horde") == nil,
			"7j: ResolveSellSuggestRef hides on channel=='vendor'")
		check(of.ResolveSellSuggestRef({ itemID = 97801, channel = "ah", isSoulbound = true, vendorSell = 5000 }, nil, "Normal-Horde") == nil,
			"7j: ResolveSellSuggestRef hides on isSoulbound==true")

		-- F1 Plate worked example: vendorSell=20000 (2g), cost=30000 (3g), 24h Faction deposit=12000 (1g20s), Live=40000 (4g)
		local plateIt = {
			itemID = 97801,
			channel = "ah",
			isCommodity = false,
			isEquipment = true,
			vendorSell = 20000,
			postQty = 1,
			remaining = 1,
			currentListings = {
				{ price = 40000, quantity = 1, containsOwnerItem = false },
			},
		}
		local plateRef = of.ResolveSellSuggestRef(plateIt, { unitCost = 30000, kind = "buy_basis" }, "Normal-Horde")
		check(plateRef ~= nil
			and plateRef.cutRate == 0.05
			and plateRef.costBE == 31579
			and plateRef.vendorBE == 21053
			and plateRef.floorCopper == 31579
			and plateRef.suggestCopper == 40000
			and plateRef.tag == "Live"
			and plateRef.source == "live"
			and plateRef.belowFloor == false
			and plateRef.netUnit == 38000
			and plateRef.estProfitPerItem == 8000
			and plateRef.stackDeposit == 12000
			and plateRef.unitDeposit == 12000
			and plateRef.oneFailBE == 44211
			and plateRef.depositCaution == true,
			"7j (F1): Plate item excludes refundable deposit from floorCopper (31579), accepts 4g Live (+80s net), computes 1-Fail BE (44211) & depositCaution=true")

		-- F1 20x Peacebloom commodity stack vs unit deposit (120c stack -> 6c/u, NOT 100c/u!)
		local pbIt = {
			itemID = 97802,
			channel = "ah",
			isCommodity = true,
			vendorSell = 10,
			postQty = 20,
			remaining = 20,
			currentListings = {
				{ price = 50, quantity = 100, containsOwnerItem = false },
			},
		}
		local pbRef = of.ResolveSellSuggestRef(pbIt, { unitCost = 20, kind = "buy_basis" }, "Normal-Horde")
		check(pbRef ~= nil
			and pbRef.postQty == 20
			and pbRef.floorCopper == 22
			and pbRef.stackDeposit == 120
			and pbRef.unitDeposit == 6
			and pbRef.oneFailBE == 28
			and pbRef.suggestCopper == 50
			and pbRef.tag == "Live"
			and pbRef.belowFloor == false
			and pbRef.depositCaution == false,
			"7j (F1): 20x Peacebloom spreads 120c stack deposit to 6c/u (oneFailBE=28, no false Mkt < BE)")

		-- Step 1: Cached Equipment Flipper Target (T3 + Comp Cap + zero cold build on nil)
		if efe then
			local mockEfeRow = { targetEvalPrice = 1245000, avgSellCopper = 1245000, priceTier = 3, isCompCapped = false }
			efe.GetCachedVariantRow = function() return mockEfeRow end
			local s1It = {
				itemID = 97803,
				itemLink = "|cff1eff00|Hitem:97803::::::14340::60:::::::|h[Green Lens of the Eagle]|h|r",
				itemLevel = 45,
				isCommodity = false,
				isEquipment = true,
				vendorSell = 5000,
				postQty = 1,
				remaining = 1,
			}
			local r1 = of.ResolveSellSuggestRef(s1It, { unitCost = 700250, kind = "buy_basis" }, "Normal-Horde")
			check(r1 ~= nil and r1.suggestCopper == 1245000 and r1.tag == "T3" and r1.source == "flipper"
				and r1.estProfitPerItem == 482500 and r1.belowFloor == false,
				"7j (Step 1): Warm Flipper T3 target returns 124g 50s with +48g 25s estProfitPerItem")

			mockEfeRow = { targetEvalPrice = 95000, avgSellCopper = 95000, rawAvgSellCopper = 300000, priceTier = 3, isCompCapped = true }
			local r1Cap = of.ResolveSellSuggestRef(s1It, { unitCost = 50000, kind = "buy_basis" }, "Normal-Horde")
			check(r1Cap ~= nil and r1Cap.suggestCopper == 95000 and r1Cap.tag == "Cap" and r1Cap.source == "flipper",
				"7j (Step 1 / F2): Comp-capped Flipper row returns targetEvalPrice (9g 50s, not 30g) with tag 'Cap'")
			efe.GetCachedVariantRow = function() return nil end
		end

		-- Step 2: isExclusivelyOwnRow mixed commodity bucket, sole seller, bid-only skip, & BelowFloor + recoveryTarget
		local mixedRow = { price = 6000, quantity = 50, containsOwnerItem = true, numOwnerItems = 5 }
		local soleRow = { price = 6000, quantity = 50, containsOwnerItem = true, numOwnerItems = 50 }
		local rivalRow = { price = 9000, quantity = 10, containsOwnerItem = false }
		check(of.IsExclusivelyOwnRow(mixedRow, true) == false and of.IsExclusivelyOwnRow(soleRow, true) == true,
			"7j (F10): IsExclusivelyOwnRow keeps mixed commodity bucket (5/50) and excludes sole-owner bucket (50/50)")

		local mixIt = {
			itemID = 97804,
			isCommodity = true,
			vendorSell = 100,
			postQty = 1,
			remaining = 1,
			currentListings = { mixedRow, rivalRow },
		}
		local rMix = of.ResolveSellSuggestRef(mixIt, { unitCost = 3000 }, "Normal-Horde")
		check(rMix ~= nil and rMix.suggestCopper == 6000 and rMix.tag == "Live",
			"7j (Step 2): Mixed commodity bucket (5 own / 50 total) preserves competitor 60s price")

		local soleIt = {
			itemID = 97804,
			isCommodity = true,
			vendorSell = 100,
			postQty = 1,
			remaining = 1,
			currentListings = { soleRow, rivalRow },
		}
		local rSole = of.ResolveSellSuggestRef(soleIt, { unitCost = 3000 }, "Normal-Horde")
		check(rSole ~= nil and rSole.suggestCopper == 9000 and rSole.tag == "Live",
			"7j (Step 2): Sole-owned commodity row (50/50) is skipped so next competitor 90s is used")

		-- Sole-seller commodity search result preserves ownObservedQty so no false absence is recorded
		do
			local origRecAbs = ns.MarketScan.RecordLiveAbsence
			local absCalled = 0
			ns.MarketScan.RecordLiveAbsence = function(...)
				absCalled = absCalled + 1
				if origRecAbs then return origRecAbs(...) end
			end
			local prevAH = _G.C_AuctionHouse
			ahOpen = true
			_G.C_AuctionHouse = {
				GetNumCommoditySearchResults = function(id) return (id == 97804) and 1 or 0 end,
				GetCommoditySearchResultInfo = function(id, idx)
					if id == 97804 and idx == 1 then
						return { itemID = 97804, unitPrice = 6000, quantity = 50, numOwnerItems = 50, containsOwnerItem = true, owners = { "Player" } }
					end
					return nil
				end,
				HasFullCommoditySearchResults = function() return true end,
			}
			sl.items = { { itemID = 97804, isCommodity = true, remaining = 5, inBags = 5, status = "ready" } }
			sl.activeIndex = 1
			sl.pendingSearch = { itemIndex = 1, isLastItem = false, itemID = 97804, isCommodity = true, serial = 1 }
			ns.MarketScan.HandleEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 97804)
			_G.C_AuctionHouse = prevAH
			ahOpen = false
			ns.MarketScan.RecordLiveAbsence = origRecAbs
			check(absCalled == 0 and sl.items[1].listingsScanned == true and sl.items[1].liveIsOwn == true,
				"7j (F10): Sole-seller commodity search result preserves ownObservedQty (zero false absence writes)")
			sl.items = {}
			sl.pendingSearch = nil
		end

		-- Non-commodity bid-only 1s row skipped; real 5g buyout taken
		local bidOnlyIt = {
			itemID = 97805,
			isCommodity = false,
			vendorSell = 1000,
			postQty = 1,
			remaining = 1,
			currentListings = {
				{ price = 0, bidPrice = 100, quantity = 1, containsOwnerItem = false },
				{ price = 50000, bidPrice = 40000, quantity = 1, containsOwnerItem = false },
			},
		}
		local rBidSkip = of.ResolveSellSuggestRef(bidOnlyIt, { unitCost = 20000 }, "Normal-Horde")
		check(rBidSkip ~= nil and rBidSkip.suggestCopper == 50000 and rBidSkip.tag == "Live",
			"7j (Step 2): Non-commodity bid-only 1s row is ignored in favor of 5g buyout")

		-- BelowFloor (Mkt < BE) + recoveryTarget (+5% rounded nicely)
		local bfIt = {
			itemID = 97806,
			isCommodity = true,
			vendorSell = 500,
			postQty = 1,
			remaining = 1,
			currentListings = {
				{ price = 25000, quantity = 10, containsOwnerItem = false },
			},
		}
		local rBF = of.ResolveSellSuggestRef(bfIt, { unitCost = 32000 }, "Normal-Horde")
		check(rBF ~= nil
			and rBF.floorCopper == 33685
			and rBF.belowFloor == true
			and rBF.liveMarketCopper == 25000
			and rBF.recoveryTarget == 35500
			and rBF.suggestCopper == 35500
			and rBF.source == "recovery"
			and rBF.tag == "+5%",
			"7j (Step 2/5): Live 2g50s < BE 3g36s85c sets belowFloor=true and recoveryTarget=3g55s (+5%)")

		-- Step 3: 7d Realm Value (QueryLocalSnapshot) + standalone ahDaily 7d median + skipped on random-suffix BoEs
		ns.QueryLocalSnapshot = function(id)
			if id == 97807 or id == 97808 then return 80000, { marketValue = 80000 } end
			return nil, nil
		end
		local s3Comm = { itemID = 97807, isCommodity = true, vendorSell = 500, postQty = 1, remaining = 1 }
		local rS3 = of.ResolveSellSuggestRef(s3Comm, { unitCost = 40000 }, "Normal-Horde")
		check(rS3 ~= nil and rS3.suggestCopper == 80000 and rS3.tag == "7d" and rS3.source == "market_7d",
			"7j (Step 3): 7d Realm Value returns 8g with tag '7d'")

		local s3BoE = {
			itemID = 97808,
			itemLink = "|cff1eff00|Hitem:97808::::::14340::60:::::::|h[Random Suffix BoE]|h|r",
			isCommodity = false,
			isEquipment = true,
			suffixID = 14340,
			vendorSell = 5000,
			postQty = 1,
			remaining = 1,
		}
		local rS3BoE = of.ResolveSellSuggestRef(s3BoE, { unitCost = 40000 }, "Normal-Horde")
		check(rS3BoE ~= nil and rS3BoE.source == "floor" and rS3BoE.tag == "+15%" and rS3BoE.isRandomSuffixBoE == true,
			"7j (Step 3): Random-suffix BoE skips base-ID 7d Realm Value (falls through to Step 5)")

		-- Standalone ahDaily 7d median (>= 2 days accepted in Step 3)
		ns.QueryLocalSnapshot = function() return nil, nil end
		local curDay7j = math.floor(simNow / 86400)
		_G.MerchantMasterDB.ahDaily = _G.MerchantMasterDB.ahDaily or {}
		_G.MerchantMasterDB.ahDaily["Normal-Horde"] = _G.MerchantMasterDB.ahDaily["Normal-Horde"] or {}
		_G.MerchantMasterDB.ahDaily["Normal-Horde"][97809] = {
			{ d = curDay7j - 3, lastP = 50000 },
			{ d = curDay7j - 2, lastP = 90000 },
			{ d = curDay7j - 1, lastP = 70000 },
		}
		local rDaily = of.ResolveSellSuggestRef({ itemID = 97809, isCommodity = true, vendorSell = 500, postQty = 1, remaining = 1 }, { unitCost = 30000 }, "Normal-Horde")
		check(rDaily ~= nil and rDaily.suggestCopper == 70000 and rDaily.tag == "7d" and rDaily.source == "market_7d",
			"7j (Step 3): Standalone ahDaily 7d median (>=2 days) returns 7g with tag '7d'")

		-- Step 4: 30d pure AH_SELL DB.roll (zero VENDOR_SELL dilution, 0 UnpackDayString calls) + warm EFE personal record for suffixed BoEs
		if store and type(store.Append) == "function" then
			local rollChar, rollEcon = store.CurrentCharAndEcon()
			local todayKey = store.DayKey(simNow)
			local origUnpack = store.UnpackDayString
			local unpackCalls = 0
			store.UnpackDayString = function(...)
				unpackCalls = unpackCalls + 1
				return origUnpack(...)
			end
			-- 9x vendored @ 20s + 1x AH_SELL @ 2g (gross 20000c, fee 1000c, net 19000c)
			store.Append({ type = "VENDOR_SELL", time = simNow - 60, char = rollChar, econ = rollEcon, itemID = 97810, qty = 9, unit = 2000, total = 18000 })
			store.Append({ type = "AH_SELL", time = simNow - 30, char = rollChar, econ = rollEcon, itemID = 97810, qty = 1, unit = 20000, total = 19000, extra = { gross = 20000, fee = 1000 } })
			unpackCalls = 0
			local rS4 = of.ResolveSellSuggestRef({ itemID = 97810, isCommodity = true, vendorSell = 2000, postQty = 1, remaining = 1 }, { unitCost = 10000 }, rollEcon)
			store.UnpackDayString = origUnpack
			check(rS4 ~= nil and rS4.suggestCopper == 20000 and rS4.tag == "Avg" and rS4.source == "personal_avg" and unpackCalls == 0,
				"7j (Step 4 / F10): 30d pure AH_SELL DB.roll returns exact 2g (zero VENDOR_SELL dilution, 0 UnpackDayString calls)")
			-- Clean synthetic roll/day entry for 97810
			if store.DB and store.DB.roll and store.DB.roll[todayKey] and store.DB.roll[todayKey][rollChar] then
				store.DB.roll[todayKey][rollChar][97810] = nil
			end
		end
		if efe then
			efe.GetCachedPersonalRecord = function(_, id, suf)
				if id == 97808 and suf == 14340 then
					return { soldCount = 2, medianGross = 150000, avgGross = 145000 }
				end
				return nil
			end
			local rS4BoE = of.ResolveSellSuggestRef(s3BoE, { unitCost = 40000 }, "Normal-Horde")
			check(rS4BoE ~= nil and rS4BoE.suggestCopper == 150000 and rS4BoE.tag == "Avg" and rS4BoE.source == "personal_avg",
				"7j (Step 4): Random-suffix BoE reads warm EFE.GetCachedPersonalRecord (15g, tag 'Avg')")
			efe.GetCachedPersonalRecord = function() return nil end
		end

		-- Step 5: nil on 0c-vendor empty market; manualGAK=0 & Looted never 0c; monotonic roundUpNice across 0c -> 1c; sub-50c step=1c
		local zeroEmptyIt = { itemID = 97811, isCommodity = true, vendorSell = 0, postQty = 1, remaining = 1 }
		check(of.ResolveSellSuggestRef(zeroEmptyIt, nil, "Normal-Horde") == nil,
			"7j (Step 5 / F10): 0c-vendor empty market returns nil (hides sellSuggestRow)")
		check(of.ResolveSellSuggestRef(zeroEmptyIt, { unitCost = 0, kind = "manual" }, "Normal-Horde") == nil,
			"7j (Step 5): manualGAK=0 with 0c vendor and empty market returns nil (never 0c)")
		check(of.ResolveSellSuggestRef(zeroEmptyIt, { unitCost = 0, kind = "loot" }, "Normal-Horde") == nil,
			"7j (Step 5): Looted (0c) with 0c vendor and empty market returns nil (never 0c)")

		local monoIt = { itemID = 97812, isCommodity = false, vendorSell = 20000, postQty = 1, remaining = 1 }
		local rMono0 = of.ResolveSellSuggestRef(monoIt, { unitCost = 0, kind = "loot" }, "Normal-Horde")
		local rMonoMan0 = of.ResolveSellSuggestRef(monoIt, { unitCost = 0, kind = "manual" }, "Normal-Horde")
		local rMono1 = of.ResolveSellSuggestRef(monoIt, { unitCost = 1, kind = "buy_basis" }, "Normal-Horde")
		local rMonoV = of.ResolveSellSuggestRef(monoIt, { unitCost = 20000, kind = "buy_basis" }, "Normal-Horde")
		check(rMono0 ~= nil and rMono0.suggestCopper == 24500
			and rMonoMan0 ~= nil and rMonoMan0.suggestCopper == 24500
			and rMono1 ~= nil and rMono1.suggestCopper == 24500
			and rMonoV ~= nil and rMonoV.suggestCopper == 24500
			and rMono0.tag == "+15%" and rMono0.source == "floor",
			"7j (Step 5 / F10): Monotonic roundUpNice across 0c -> 1c -> vendorSell (24500c, zero cliff, manualGAK=0 & Looted never 0c)")

		local sub50It = { itemID = 97813, isCommodity = true, vendorSell = 0, postQty = 1, remaining = 1 }
		local rSub50 = of.ResolveSellSuggestRef(sub50It, { unitCost = 35, kind = "buy_basis" }, "Normal-Horde")
		check(rSub50 ~= nil and rSub50.floorCopper == 37 and rSub50.suggestCopper == 43,
			"7j (Step 5 / F10): Sub-50c commodity (35c cost -> 37c BE) uses 1c step -> 43c (not 100c)")

		-- Neutral 3-mode verification (F3): "Normal-Blackwater", "Normal-Horde:neutral", and "auto" at live Neutral AH
		local neutIt = { itemID = 97814, isCommodity = false, vendorSell = 10000, postQty = 1, remaining = 1 }
		local rNBW = of.ResolveSellSuggestRef(neutIt, { unitCost = 10000, kind = "buy_basis" }, "Normal-Blackwater")
		check(rNBW ~= nil and rNBW.cutRate == 0.15 and rNBW.floorCopper == 11765 and rNBW.stackDeposit == 30000 and rNBW.oneFailBE == 47059,
			"7j (F3): Neutral 'Normal-Blackwater' uses 15% cut (BE=11765) and 5x 24h deposit (30000c, 1-Fail BE=47059)")
		local rNHN = of.ResolveSellSuggestRef(neutIt, { unitCost = 10000, kind = "buy_basis" }, "Normal-Horde:neutral")
		check(rNHN ~= nil and rNHN.cutRate == 0.15 and rNHN.floorCopper == 11765 and rNHN.stackDeposit == 30000,
			"7j (F3): Neutral 'Normal-Horde:neutral' uses 15% cut and 5x 24h deposit (30000c)")
		_G.MerchantMasterDB.economy = "auto"
		local origSEIsNeutral = origSniper and origSniper.IsNeutralAH
		if origSniper then
			origSniper.IsNeutralAH = function() return true end
		else
			ns.SniperEngine = { IsNeutralAH = function() return true end }
		end
		ns.ResolveEconKey = function() return "Normal-Horde" end
		local rAutoN = of.ResolveSellSuggestRef(neutIt, { unitCost = 10000, kind = "buy_basis" }, "auto")
		check(rAutoN ~= nil and rAutoN.cutRate == 0.15 and rAutoN.floorCopper == 11765 and rAutoN.stackDeposit == 30000,
			"7j (F3): Neutral 'auto' at live Neutral AH uses 15% cut and 5x 24h deposit (30000c)")
		if origSniper then
			origSniper.IsNeutralAH = origSEIsNeutral
		else
			ns.SniperEngine = origSniper
		end
		ns.ResolveEconKey = origResolveEcon
		_G.MerchantMasterDB.economy = origDBEcon
	end

	-- -------------------------------------------------------------------------
	-- 7j-2. UI_AHSellTab sellSuggestRow Geometry, Width Modes, Clicks, Reset, Tooltips & Theme
	-- -------------------------------------------------------------------------
	do
		local ahOpen = true
		local mockAHF = CreateFrame("Frame", "MockSellSuggestAHFrame", UIParent)
		mockAHF:SetSize(1048, 538)
		mockAHF.IsShown = function() return ahOpen end
		mockAHF.SetDisplayMode = function() end
		_G.AuctionHouseFrame = mockAHF

		local boeLink = "|cff1eff00|Hitem:97820::::::14340::60:::::::|h[Eagle Lens]|h|r"
		local commLink = "|cffffffff|Hitem:97821::::::::60:::::::|h[SpecA Herb]|h|r"
		local mockBag = {
			[1] = { itemID = 97820, stackCount = 1, quality = 2, isLocked = false, isBound = false, hyperlink = boeLink },
			[2] = { itemID = 97821, stackCount = 20, quality = 1, isLocked = false, isBound = false, hyperlink = commLink },
		}
		local meta = {
			[97820] = { name = "Eagle Lens", quality = 2, ilvl = 45, class = "Armor", classID = 4, maxStack = 1, vendor = 5000 },
			[97821] = { name = "SpecA Herb", quality = 1, ilvl = 20, class = "Trade Goods", classID = 7, maxStack = 20, vendor = 10 },
		}
		_G.C_Container = {
			GetContainerNumSlots = function(b) return (b == 0) and 2 or 0 end,
			GetContainerItemInfo = function(b, s) return (b == 0) and mockBag[s] or nil end,
		}
		_G.GetItemInfo = function(q)
			local id = tonumber(q) or tonumber(tostring(q or ""):match("item:(%d+)"))
			local m = id and meta[id]
			if not m then return nil end
			return m.name, (id == 97820 and boeLink or commLink), m.quality, m.ilvl, 45, m.class, m.class, m.maxStack, "", 134400, m.vendor, m.classID, 0
		end
		_G.C_Item = {
			GetItemInfo = _G.GetItemInfo,
			GetItemInfoInstant = function(q)
				local id = tonumber(q) or tonumber(tostring(q or ""):match("item:(%d+)"))
				local m = id and meta[id]
				return id, m and m.class or "Misc", m and m.class or "Misc", "", 134400, m and m.classID or 0, 0
			end,
			GetItemIconByID = function() return 134400 end,
			DoesItemExist = function(loc) return loc and mockBag[loc.slotIndex] ~= nil end,
			IsBound = function() return false end,
		}
		_G.C_AuctionHouse = {
			IsSellItemValid = function() return true end,
			GetItemCommodityStatus = function(loc)
				local s = loc and mockBag[loc.slotIndex]
				return (s and s.itemID == 97820) and 1 or 2
			end,
			GetItemKeyFromItem = function(loc)
				local s = loc and mockBag[loc.slotIndex]
				local id = s and s.itemID or 0
				return { itemID = id, itemLevel = (id == 97820) and 45 or 0, itemSuffix = (id == 97820) and 14340 or 0, battlePetSpeciesID = 0 }
			end,
			MakeItemKey = function(id, ilvl, suf) return { itemID = id, itemLevel = ilvl or 0, itemSuffix = suf or 0, battlePetSpeciesID = 0 } end,
			GetItemKeyInfo = function(k) return { itemID = k.itemID, isCommodity = (k.itemID ~= 97820) } end,
			SendSellSearchQuery = function() end,
			SendSearchQuery = function() end,
			IsThrottledMessageSystemReady = function() return true end,
			CalculateCommodityDeposit = function(_, dur, qty) return math.max(100, (dur == 3 and 6 or 2) * (qty or 1)) end,
			CalculateItemDeposit = function(_, dur) return (dur == 3) and 3000 or 1000 end,
		}

		local costOverride = { unit = 700250, kind = "buy_basis", cut = 0.05 }
		ns.GetItemCostBasis = function(id)
			if id == 97820 or id == 97821 then
				if costOverride.none then return nil, nil, nil, nil end
				local cut = costOverride.cut or 0.05
				local u = costOverride.unit or 0
				local be = (u > 0) and math.ceil(u / (1 - cut)) or 0
				return u, costOverride.kind or "buy_basis", be, { label = "Your Buy Cost", shortLabel = "Cost", basisQty = 2, cut = cut }
			end
			return origGetCostBasis and origGetCostBasis(id)
		end
		ns.QueryLocalSnapshot = function() return nil, nil end
		ns.GetItemMarketValue7d = function() return nil end
		if efe then
			efe.GetCachedVariantRow = function(_, link)
				if type(link) == "string" and link:find("97820", 1, true) then
					return { targetEvalPrice = 1245000, avgSellCopper = 1245000, priceTier = 3, isCompCapped = false }
				end
				return nil
			end
			efe.GetCachedPersonalRecord = function() return nil end
		end

		of.ClearSavedState()
		if ns.MarketScan and ns.MarketScan.MarkBagsDirty then ns.MarketScan.MarkBagsDirty() end
		tab.MarkBagsDirty()
		local sl = of.GetState().stages.sell
		sl.duration = 3
		sl.equipDuration = 3
		sl.undercutMode = "match"

		of.AddBagItemToSell(97820, 1, { itemLink = boeLink, name = "Eagle Lens", classID = 4, itemLevel = 45, quality = 2 })
		sl.pendingSearch = nil
		sl.items[1].isEquipment = true
		sl.items[1].suffixID = 14340
		sl.items[1].vendorSell = 5000
		sl.items[1].currentListings = {}
		for li = 1, 10 do
			sl.items[1].currentListings[li] = { price = 1300000 + li * 1000, bidPrice = 0, quantity = 1, itemLevel = 45, containsOwnerItem = false }
		end
		sl.items[1].listingsScanned = true

		-- 1048px outer AH -> topBarW = 1016px enters Wide mode (z1W = 274, fullZ1W = 258)!
		tab.SelectTab()
		tab.frame:SetSize(1036, 486)
		tab.topBar:SetWidth(1016)
		local szHook = tab.topBar:GetScript("OnSizeChanged")
		if szHook then szHook(tab.topBar) end
		tab._costRefCache = nil
		tab.Render()

		local tb1016 = ch.ComputeTopBarWidths(1016)
		check(tb1016.wide == true and tb1016.z1W == 274 and tab._isWideTopBar == true
			and tab.sellZone1:GetWidth() == 274
			and tab.sellSuggestRow:GetWidth() == 258
			and tab.sellCostRow:GetWidth() == 258,
			"7j (F11): 1048px outer AH (topBarW=1016) enters Wide mode with z1W=274 and fullZ1W=258")

		-- Verify exact zone1 compaction, zero summaryCard tear, and 200px pListArea (9 rows)
		local _, _, _, iconX, iconY = getPt(tab.iconDropBtn, 1)
		local _, _, _, actX, actY = getPt(tab.activeFs, 1)
		local _, _, _, subX, subY = getPt(tab.spotSubFs, 1)
		local metaPt, metaRel, metaRelPt, _, metaY = getPt(tab.spotMetaFs, 1)
		local _, _, _, sugX, sugY = getPt(tab.sellSuggestRow, 1)
		local _, _, _, costX, costY = getPt(tab.sellCostRow, 1)
		check(iconY == -22 and tab.iconDropBtn:GetWidth() == 52 and tab.iconDropBtn:GetHeight() == 52
			and actX == 68 and actY == -22
			and subY == -78 and tab.spotSubFs:GetHeight() == 15
			and metaPt == "TOPLEFT" and metaRel == tab.spotSubFs and metaRelPt == "BOTTOMLEFT" and metaY == -2 and tab.spotMetaFs:GetHeight() == 15
			and tab.sellSuggestRow:GetHeight() == 16 and sugY == 22
			and tab.sellCostRow:GetHeight() == 16 and costY == 4,
			"7j (F11): Compact zone1 geometry holds (spotMeta bottom -110, suggestRow [-118..-134], costRow [-136..-152])")
		-- Verify strict vertical ordering inside 156px zone1 (no overlap!)
		local zone1H = 156
		local metaBottom = math.abs(subY) + tab.spotSubFs:GetHeight() + math.abs(metaY) + tab.spotMetaFs:GetHeight()
		local sugTop = zone1H - (sugY + tab.sellSuggestRow:GetHeight())
		local sugBottom = zone1H - sugY
		local costTop = zone1H - (costY + tab.sellCostRow:GetHeight())
		check(metaBottom == 110 and sugTop == 118 and sugTop > metaBottom and sugBottom == 134 and sugBottom < costTop and costTop == 136,
			"7j (F11): sellSuggestRow strictly below spotMetaFs (8px gap) and above sellCostRow (2px gap)")

		-- summaryCard: height == 78, NO conflicting BOTTOMRIGHT anchor (0px tear!)
		check(tab.sellSummaryCard:GetHeight() == 78
			and hasPointAnchor(tab.sellSummaryCard, "TOPLEFT")
			and hasPointAnchor(tab.sellSummaryCard, "TOPRIGHT")
			and not hasPointAnchor(tab.sellSummaryCard, "BOTTOMRIGHT"),
			"7j (F11): zone3.summaryCard height==78 with TOPLEFT+TOPRIGHT only (zero BOTTOMRIGHT tear)")

		-- topBar == 176px -> pListArea == 200px (>= 198px), all 9 sellPricesRows visible!
		local tabH = tab.frame:GetHeight()
		local topH = tab.topBar:GetHeight()
		local noticeH = tab.noticeBar:GetHeight()
		local pHdrH = tab.sellPricesHdr:GetHeight()
		local pListAreaH = tabH - 10 - topH - 4 - noticeH - 6 - 38 - 2 - pHdrH - 2 - 6
		local shownPRows = 0
		for ri = 1, #tab.sellPricesRows do
			if tab.sellPricesRows[ri]:IsShown() then shownPRows = shownPRows + 1 end
		end
		check(topH == 176 and pListAreaH == 200 and pListAreaH >= 198 and shownPRows == 9,
			"7j (F11): topBar=176px preserves pListArea=" .. tostring(pListAreaH) .. "px and all 9 pricesBox rows (shown=" .. tostring(shownPRows) .. ")")

		-- Wide format: Sug: 124g 50s (T3 | +48g 25s) (no 00c, pure ASCII |, zero non-ASCII)
		local wideSugTxt = normCoin7j(tab.sellSuggestFs:GetText())
		check(tab.sellSuggestRow:IsShown() == true
			and wideSugTxt == "Sug: 124g 50s (T3 | +48g 25s)"
			and wideSugTxt:find("00c", 1, true) == nil
			and not (tab.sellSuggestFs:GetText() or ""):find("[\128-\255]"),
			"7j (F11): Wide T3 format strips 00c and uses pure ASCII '|', got: " .. wideSugTxt)

		-- Narrow 784px / 768px format: Sug: 124g 50s (no (+net), icon 42x42, activeFs x=58, spotSub y=-68)
		tab.topBar:SetWidth(736) -- 768px outer AH
		if szHook then szHook(tab.topBar) end
		tab.Render()
		local _, _, _, nActX, nActY = getPt(tab.activeFs, 1)
		local _, _, _, _, nSubY = getPt(tab.spotSubFs, 1)
		local narrowSugTxt = normCoin7j(tab.sellSuggestFs:GetText())
		check(tab._isWideTopBar == false
			and tab.iconDropBtn:GetWidth() == 42 and tab.iconDropBtn:GetHeight() == 42
			and nActX == 58 and nActY == -22 and nSubY == -68
			and narrowSugTxt == "Sug: 124g 50s"
			and narrowSugTxt:find("+", 1, true) == nil
			and narrowSugTxt:find("T3", 1, true) == nil,
			"7j (F11): Narrow 768px uses 42x42 icon, activeFs x=58, spotSub y=-68, and compact 'Sug: 124g 50s': " .. narrowSugTxt)

		-- BelowFloor amber format: Narrow 'Sug: 3g 55s (!)' and Wide 'Sug: 3g 55s (Mkt < BE)'
		if efe then efe.GetCachedVariantRow = function() return nil end end
		costOverride = { unit = 32000, kind = "buy_basis", cut = 0.05 }
		sl.items[1].currentListings = { { price = 25000, bidPrice = 0, quantity = 1, itemLevel = 45, containsOwnerItem = false } }
		tab._costRefCache = nil
		tab.Render()
		local narrowBfTxt = normCoin7j(tab.sellSuggestFs:GetText())
		check(tab.sellSuggestRow._stateKind == "warn" and narrowBfTxt == "Sug: 3g 55s (!)",
			"7j (F11): Narrow belowFloor renders amber 'Sug: 3g 55s (!)', got: " .. narrowBfTxt)

		tab.topBar:SetWidth(1016)
		if szHook then szHook(tab.topBar) end
		tab.Render()
		local wideBfTxt = normCoin7j(tab.sellSuggestFs:GetText())
		check(tab.sellSuggestRow._stateKind == "warn" and wideBfTxt == "Sug: 3g 55s (Mkt < BE)",
			"7j (F11): Wide belowFloor renders amber 'Sug: 3g 55s (Mkt < BE)', got: " .. wideBfTxt)

		-- Dynamic anchor when sellCostRow is hidden: sellSuggestRow moves to y=4 (zero 22px gap!)
		costOverride = { none = true }
		sl.items[1].currentListings = { { price = 80000, bidPrice = 0, quantity = 1, itemLevel = 45, containsOwnerItem = false } }
		tab._costRefCache = nil
		tab.Render()
		local _, _, _, _, sugYHiddenCost = getPt(tab.sellSuggestRow, 1)
		check(tab.sellCostRow:IsShown() == false and tab.sellSuggestRow:IsShown() == true and sugYHiddenCost == 4,
			"7j (F11): Hiding sellCostRow re-anchors sellSuggestRow dynamically to y=4 (zero 22px gap), got y=" .. tostring(sugYHiddenCost))

		-- Restore cost basis so sellCostRow reappears -> sellSuggestRow returns to y=22
		costOverride = { unit = 40000, kind = "buy_basis", cut = 0.05 }
		tab._costRefCache = nil
		tab.Render()
		local _, _, _, _, sugYRestoredCost = getPt(tab.sellSuggestRow, 1)
		check(tab.sellCostRow:IsShown() == true and sugYRestoredCost == 22,
			"7j (F11): Showing sellCostRow restores sellSuggestRow anchor to y=22")

		-- Left-click with cur.bidPrice == nil (zero Lua error, Post enabled, _forceSyncPriceBoxes == false)
		sl.items[1].bidPrice = nil
		sl.items[1].bidFromListing = false
		sl.items[1].customPrice = nil
		sl.items[1].currentListings = { { price = 80000, bidPrice = 0, quantity = 1, itemLevel = 45, containsOwnerItem = false } }
		tab.Render()
		local sugClick = tab.sellSuggestRow:GetScript("OnClick")
		check(type(sugClick) == "function", "7j: sellSuggestRow registers OnClick script")
		sugClick(tab.sellSuggestRow, "LeftButton")
		local canPostNilBid = of.GetSellPostButtonState(1)
		check(sl.items[1].customPrice == 80000 and canPostNilBid == true and tab._forceSyncPriceBoxes == false
			and tab.sellPriceGBox:GetText() == "8" and tab.sellPriceSBox:GetText() == "0" and tab.sellPriceCBox:GetText() == "0",
			"7j (F11): Left-click with cur.bidPrice==nil fills 8g cleanly, keeps Post enabled, and resets _forceSyncPriceBoxes=false")

		-- Left-click with cur.bidPrice >= suggestCopper clears bid=0 so GetSellPostButtonState()==true (no bid_ge_buyout lockout!)
		sl.items[1].bidPrice = 100000
		sl.items[1].bidFromListing = false
		sl.items[1].customPrice = 120000
		tab.Render()
		sugClick(tab.sellSuggestRow, "LeftButton")
		local canPostHiBid, reasonHiBid = of.GetSellPostButtonState(1)
		check(sl.items[1].customPrice == 80000 and sl.items[1].bidPrice == 0
			and canPostHiBid == true and reasonHiBid == nil and tab._forceSyncPriceBoxes == false,
			"7j (F11): Left-click with cur.bidPrice (10g) >= suggestCopper (8g) clears bid=0 and keeps GetSellPostButtonState()==true")

		-- Left-click with lower valid cur.bidPrice < suggestCopper preserves bidPrice
		sl.items[1].bidPrice = 50000
		sl.items[1].bidFromListing = false
		sl.items[1].customPrice = 120000
		tab.Render()
		sugClick(tab.sellSuggestRow, "LeftButton")
		check(sl.items[1].customPrice == 80000 and sl.items[1].bidPrice == 50000 and tab._forceSyncPriceBoxes == false,
			"7j (F11): Left-click preserves valid lower bidPrice (5g < 8g)")

		-- Guarded no-op while sl.pendingPost ~= nil
		sl.pendingPost = { itemID = 97820 }
		sl.items[1].customPrice = 99000
		sugClick(tab.sellSuggestRow, "LeftButton")
		check(sl.items[1].customPrice == 99000, "7j (F11): sellSuggestRow click is ignored while sl.pendingPost is active")
		sl.pendingPost = nil

		-- Right-click resets customPrice back to live AH pricing
		sugClick(tab.sellSuggestRow, "RightButton")
		check(sl.items[1].customPrice == nil and tab._forceSyncPriceBoxes == false,
			"7j (F11): Right-click on sellSuggestRow resets customPrice to nil (Live) and clears _forceSyncPriceBoxes")

		-- Hover tooltips: sellSuggestRow (stack note, Source, Profit, ROI, Margin, Deposit/1-Fail BE, Caution, vs Live, belowFloor, Footer)
		-- and sellCostRow (Auto-reset paused + Cost basis shared across suffixes)
		local tipLines = {}
		local origAddLine, origAddDbl = _G.GameTooltip.AddLine, _G.GameTooltip.AddDoubleLine
		_G.GameTooltip.AddLine = function(self, l, ...) tipLines[#tipLines + 1] = tostring(l); if origAddLine then return origAddLine(self, l, ...) end end
		_G.GameTooltip.AddDoubleLine = function(self, l, r, ...) tipLines[#tipLines + 1] = tostring(l) .. " :: " .. tostring(r); if origAddDbl then return origAddDbl(self, l, r, ...) end end

		-- Setup belowFloor + high-deposit caution on BoE item so all tooltip lines appear
		costOverride = { unit = 32000, kind = "buy_basis", cut = 0.05 }
		sl.items[1].currentListings = { { price = 25000, bidPrice = 0, quantity = 1, itemLevel = 45, containsOwnerItem = false } }
		tab._costRefCache = nil
		tab.Render()
		local sugEnter = tab.sellSuggestRow:GetScript("OnEnter")
		local sugLeave = tab.sellSuggestRow:GetScript("OnLeave")
		if sugEnter then sugEnter(tab.sellSuggestRow) end
		local sugTipJoined = table.concat(tipLines, "\n")
		check(sugTipJoined:find("Suggested Sale Price", 1, true) ~= nil
			and sugTipJoined:find("Source & Formula", 1, true) ~= nil
			and sugTipJoined:find("Est. Profit / Item", 1, true) ~= nil
			and sugTipJoined:find("ROI (on Cost)", 1, true) ~= nil
			and sugTipJoined:find("Margin (on Sale)", 1, true) ~= nil
			and sugTipJoined:find("Upfront Deposit (refunded on sale):", 1, true) ~= nil
			and sugTipJoined:find("1-Fail BE:", 1, true) ~= nil
			and sugTipJoined:find("Caution:", 1, true) ~= nil
			and sugTipJoined:find("vs Live Min AH", 1, true) ~= nil
			and sugTipJoined:find("Warning: Live AH is below Break-Even", 1, true) ~= nil
			and sugTipJoined:find("Left-click: Fill Buyout | Right-click: Reset to Live", 1, true) ~= nil,
			"7j (F1/F11): sellSuggestRow hover tooltip includes all required profit/ROI/Margin/deposit/caution/live/footer lines")
		if sugLeave then sugLeave(tab.sellSuggestRow) end

		-- Stack note check on 20x commodity
		of.AddBagItemToSell(97821, 20, { itemLink = commLink, name = "SpecA Herb", classID = 7, quality = 1 })
		sl.pendingSearch = nil
		sl.items[2].currentListings = { { price = 500, quantity = 100, containsOwnerItem = false } }
		of.SelectSellItem(2)
		sl.pendingSearch = nil
		costOverride = { unit = 200, kind = "buy_basis", cut = 0.05 }
		tab._costRefCache = nil
		tab.Render()
		tipLines = {}
		if sugEnter then sugEnter(tab.sellSuggestRow) end
		local stackTipJoined = table.concat(tipLines, "\n")
		check(stackTipJoined:find("x20 stack", 1, true) ~= nil,
			"7j (F1): sellSuggestRow hover tooltip shows stack note when postQty > 1")
		if sugLeave then sugLeave(tab.sellSuggestRow) end

		-- sellCostRow tooltip: Auto-reset paused + Cost basis shared across suffixes
		of.SelectSellItem(1)
		sl.pendingSearch = nil
		if inv then
			inv.GetBasisAutoResetPauseReason = function(_, id)
				if id == 97820 then return "Auto-reset paused: open Bank/Mail on BankAlt" end
				return nil
			end
		end
		ns.ArmoryData = {
			ResolveSuffixFromLink = function() return 97820, 45, 14340 end,
			GetSellPriceIfLoaded = function() return 5000, 1 end,
		}
		tab._costRefCache = nil
		tab.Render()
		tipLines = {}
		local costEnter = tab.sellCostRow:GetScript("OnEnter")
		if costEnter then costEnter(tab.sellCostRow) end
		local costTipJoined = table.concat(tipLines, "\n")
		check(costTipJoined:find("Auto-reset paused: open Bank/Mail on BankAlt", 1, true) ~= nil
			and costTipJoined:find("Auto-reset paused: Auto-reset paused:", 1, true) == nil
			and costTipJoined:find("Cost basis shared across suffixes", 1, true) ~= nil,
			"7j (F4/F8): sellCostRow tooltip appends Auto-reset paused reason and multi-suffix shared-basis note")
		_G.GameTooltip.AddLine, _G.GameTooltip.AddDoubleLine = origAddLine, origAddDbl

		-- ApplyTheme / Dark <-> Light repaint updates sellSuggestRow cleanly
		if ns.Theme and ns.Theme.SetMode then
			costOverride = { unit = 32000, kind = "buy_basis", cut = 0.05 }
			tab._costRefCache = nil
			if ns.Theme.SetSkin then ns.Theme.SetSkin("standard") end
			ns.Theme.SetMode("light")
			tab.Render()
			check(tab.sellSuggestRow._suggestChromeKey == "L:warn",
				"7j (F11): Light theme switch repaints sellSuggestRow chrome cleanly (got " .. tostring(tab.sellSuggestRow._suggestChromeKey) .. ")")
			ns.Theme.SetMode(origThemeMode)
			if ns.Theme.SetSkin then ns.Theme.SetSkin(origThemeSkin) end
			tab.Render()
			check(tab.sellSuggestRow._suggestChromeKey == "D:warn" or tab.sellSuggestRow._suggestChromeKey == "L:warn",
				"7j (F11): Restoring original theme repaints sellSuggestRow cleanly")
		end

		tab.HideTab()
	end

	-- -------------------------------------------------------------------------
	-- 7j-3. UI_AHBuyTab Layout Regression at w=1000..1048 & Bytecode/ASCII Gate
	-- -------------------------------------------------------------------------
	do
		check(buyTab ~= nil and type(buyTab.EnsureAttached) == "function",
			"7j (F11 #4): ns.AHBuyTab loaded for w=1000..1048 blast-radius check")
		local buyAHF = CreateFrame("Frame", "MockBuyBlastAHFrame", UIParent)
		buyAHF:SetSize(1048, 538)
		buyAHF.IsShown = function() return true end
		buyAHF.SetDisplayMode = function() end
		_G.AuctionHouseFrame = buyAHF
		buyTab.EnsureAttached()
		for _, w in ipairs({ 1000, 1016, 1020, 1048 }) do
			local m = ch.ComputeTopBarWidths(w)
			check(m.wide == true
				and (m.pad + m.z1W + m.gap) == m.div1X
				and (m.div1X + m.gap) == m.z2X
				and (m.z2X + m.z2W + m.gap) == m.div2X
				and (m.div2X + m.gap + m.z3W + m.pad) == w,
				"7j (F11 #4): ComputeTopBarWidths(" .. tostring(w) .. ") enters Wide mode with exact non-overlapping zone boundaries")

			buyTab.topBar:SetWidth(w)
			buyTab.Render()
			local _, _, _, nameX = getPt(buyTab.itemNameFs, 1)
			local _, _, _, pillX = getPt(buyTab.vendorPill, 1)
			local _, _, _, stkX = getPt(buyTab.stockFs, 1)
			local z2BtnSum = buyTab.primaryBtn:GetWidth() + 8 + buyTab.refreshBtn:GetWidth() + 8 + buyTab.cancelBtn:GetWidth()
			check(buyTab.buyZone1:GetWidth() == m.z1W
				and buyTab.buyForm:GetWidth() == m.z2W
				and buyTab.buyZone3:GetWidth() == m.z3W
				and (nameX + buyTab.itemNameFs:GetWidth()) <= m.z1W
				and (pillX + buyTab.vendorPill:GetWidth()) <= m.z1W
				and (stkX + buyTab.stockFs:GetWidth()) <= m.z1W
				and z2BtnSum <= m.z2W
				and 258 <= m.z2W
				and (m.z3W - 8 - buyTab.sparkline:GetWidth() - 6 - 8) >= 140,
				"7j (F11 #4): UI_AHBuyTab has zero overlap/clipping at w=" .. tostring(w)
					.. " (z2BtnSum=" .. tostring(z2BtnSum) .. "/" .. tostring(m.z2W) .. ")")
		end
		buyTab.HideTab()
	end

	-- Bytecode & pure-ASCII regression gate for UI_AHSellTab.lua and UI_AHChrome.lua
	do
		local addonDir = S .. "../"
		local function checkBytecodeAndAscii(relPath, maxLocLimit, maxUpvLimit)
			local fh = assert(io.open(addonDir .. relPath, "rb"))
			local src = fh:read("*a")
			fh:close()
			local nonAscii = 0
			for i = 1, #src do
				if src:byte(i) > 127 then nonAscii = nonAscii + 1 end
			end
			local fn, err = loadfile(addonDir .. relPath)
			check(fn ~= nil, "7j compile " .. relPath .. ": " .. tostring(err))
			local dump = string.dump(fn)
			local intSize, sizeT, instSize, numSize = dump:byte(8), dump:byte(9), dump:byte(10), dump:byte(11)
			local pos = 13
			local function readU8() local b = dump:byte(pos); pos = pos + 1; return b end
			local function readInt(sz)
				local v = 0
				for i = 0, sz - 1 do v = v + dump:byte(pos + i) * (256 ^ i) end
				pos = pos + sz
				return v
			end
			local function skipStr() local len = readInt(sizeT); pos = pos + len end
			local maxLoc, maxUpv, setGlob = 0, 0, 0
			local function walk()
				skipStr()
				readInt(intSize); readInt(intSize)
				local nups = readU8()
				local numparams = readU8()
				readU8(); readU8()
				if nups > maxUpv then maxUpv = nups end
				local codeN = readInt(intSize)
				for _ = 1, codeN do
					if (readInt(instSize) % 64) == 7 then setGlob = setGlob + 1 end
				end
				local constN = readInt(intSize)
				for _ = 1, constN do
					local t = readU8()
					if t == 1 then pos = pos + 1
					elseif t == 3 then pos = pos + numSize
					elseif t == 4 then skipStr() end
				end
				local subN = readInt(intSize)
				for _ = 1, subN do walk() end
				local lineN = readInt(intSize)
				pos = pos + lineN * intSize
				local locN = readInt(intSize)
				local evs = {}
				for _ = 1, locN do
					skipStr()
					local spc, epc = readInt(intSize), readInt(intSize)
					evs[#evs + 1] = { pc = spc, d = 1 }
					evs[#evs + 1] = { pc = epc + 1, d = -1 }
				end
				table.sort(evs, function(a, b) if a.pc ~= b.pc then return a.pc < b.pc end return a.d < b.d end)
				local cur = numparams
				if cur > maxLoc then maxLoc = cur end
				for i = 1, #evs do
					cur = cur + evs[i].d
					if cur > maxLoc then maxLoc = cur end
				end
				local upN = readInt(intSize)
				for _ = 1, upN do skipStr() end
			end
			walk()
			check(nonAscii == 0 and setGlob == 0 and maxLoc <= maxLocLimit and maxUpv <= maxUpvLimit,
				string.format("7j Bytecode/ASCII gate %s: nonAscii=%d OP_SETGLOBAL=%d maxLocals=%d/%d maxUpvalues=%d/%d",
					relPath, nonAscii, setGlob, maxLoc, maxLocLimit, maxUpv, maxUpvLimit))
		end
		checkBytecodeAndAscii("UI_AHSellTab.lua", 180, 52)
		checkBytecodeAndAscii("UI_AHChrome.lua", 180, 52)
	end

	-- Cleanup
	tab.HideTab()
	of.ClearSavedState()
	tab._costRefCache = nil
	_G.AuctionHouseFrame = origAHF
	_G.C_AuctionHouse = origAH
	_G.C_Container = origCCont
	_G.GetItemInfo = origGetItemInfo
	_G.C_Item = origCItem
	_G.GetTime = origGetTime
	_G.time = origTime
	_G.GetMoney = origGetMoney
	_G.IsShiftKeyDown = origIsShift
	ns.GetItemCostBasis = origGetCostBasis
	ns.QueryLocalSnapshot = origQuerySnap
	ns.GetItemMarketValue7d = origGetMV7
	ns.GetDynamicAHCut = origGetCut
	ns.GetVendorSellPrice = origGetVendor
	ns.ResolveEconKey = origResolveEcon
	ns.CurrentEconomyInfo = origCurrEcon
	ns.DetectActiveEconomy = origDetectEcon
	ns.SniperEngine = origSniper
	if efe then
		efe.GetCachedVariantRow = origGetCachedRow
		efe.GetCachedPersonalRecord = origGetCachedPers
	end
	if inv then
		inv.GetBasisAutoResetPauseReason = origPauseReason
	end
	ns.ArmoryData = origArmory
	if _G.MerchantMasterDB then
		_G.MerchantMasterDB.economy = origDBEcon
		_G.MerchantMasterDB.ahDaily = origDaily
	end
	if ns.MarketScan and ns.MarketScan.MarkBagsDirty then ns.MarketScan.MarkBagsDirty() end
end
runSellSuggestSpecATests()

-- =============================================================================
-- Stage 2 Collect All (Bank + Mail batch workflow + UI spotlight buttons)
-- =============================================================================
local function runCollectAllTests()
	local of = app.orderFlow
	local modal = app.ui and app.ui.cartBuyerModal
	local origCCont = _G.C_Container
	local origClearCursor = _G.ClearCursor
	local origBF = _G.BankFrame
	local origMailF = _G.MailFrame
	local origGetTime = _G.GetTime
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origGetInboxNum = _G.GetInboxNumItems
	local origGetInboxHeader = _G.GetInboxHeaderInfo
	local origGetInboxItem = _G.GetInboxItem
	local origGetInboxLink = _G.GetInboxItemLink
	local origTakeInbox = _G.TakeInboxItem
	local origMailHelper = ns.MailHelper
	local origGetBag = app.getBagCountByID

	local mockNow = 70000
	_G.GetTime = function() return mockNow end

	local scheduledTimers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			scheduledTimers[#scheduledTimers + 1] = { at = mockNow + (tonumber(delay) or 0), delay = tonumber(delay) or 0, fn = fn }
		end
	end
	local function advanceTimers(sec)
		mockNow = mockNow + sec
		local keep, run = {}, {}
		for _, t in ipairs(scheduledTimers) do
			if t.at <= mockNow then run[#run + 1] = t.fn else keep[#keep + 1] = t end
		end
		scheduledTimers = keep
		for _, fn in ipairs(run) do fn() end
	end

	-- Mock bags (0..1, 4 slots each) and bank (-1, 6 slots)
	local mockBagMax = { [0] = 4, [1] = 4, [-1] = 6 }
	local mockCont = { [0] = {}, [1] = {}, [-1] = {} }
	local function clearCont(bag)
		mockCont[bag] = {}
	end
	local function setSlot(bag, slot, itemID, qty, locked)
		if itemID and qty and qty > 0 then
			mockCont[bag][slot] = { itemID = itemID, stackCount = qty, isLocked = locked or false }
		else
			mockCont[bag][slot] = nil
		end
	end
	local function addBagItem(itemID, qty)
		for b = 0, 1 do
			for s = 1, mockBagMax[b] do
				local cell = mockCont[b][s]
				if cell and cell.itemID == itemID then
					cell.stackCount = cell.stackCount + qty
					return true
				end
			end
		end
		for b = 0, 1 do
			for s = 1, mockBagMax[b] do
				if not mockCont[b][s] then
					mockCont[b][s] = { itemID = itemID, stackCount = qty, isLocked = false }
					return true
				end
			end
		end
		return false
	end
	local function bagCount(itemID)
		local tot = 0
		for b = 0, 1 do
			for s = 1, mockBagMax[b] do
				local cell = mockCont[b][s]
				if cell and cell.itemID == itemID then tot = tot + (cell.stackCount or 0) end
			end
		end
		return tot
	end

	local useCalls, splitCalls, pickupCalls, clearCursorCount = {}, {}, {}, 0
	local splitPending = nil
	_G.ClearCursor = function()
		clearCursorCount = clearCursorCount + 1
		splitPending = nil
	end
	_G.C_Container = {
		GetContainerNumSlots = function(b) return mockBagMax[b] or 0 end,
		GetContainerItemInfo = function(b, s)
			local c = mockCont[b] and mockCont[b][s]
			if not c then return nil end
			return { itemID = c.itemID, stackCount = c.stackCount, isLocked = c.isLocked }
		end,
		GetContainerItemID = function(b, s)
			local c = mockCont[b] and mockCont[b][s]
			return c and c.itemID or nil
		end,
		UseContainerItem = function(b, s)
			useCalls[#useCalls + 1] = { bag = b, slot = s }
			local c = mockCont[b] and mockCont[b][s]
			if c then
				addBagItem(c.itemID, c.stackCount)
				mockCont[b][s] = nil
			end
		end,
		SplitContainerItem = function(b, s, qty)
			splitCalls[#splitCalls + 1] = { bag = b, slot = s, qty = qty }
			local c = mockCont[b] and mockCont[b][s]
			if c and c.stackCount >= qty then
				c.stackCount = c.stackCount - qty
				if c.stackCount <= 0 then mockCont[b][s] = nil end
				splitPending = { itemID = c.itemID, qty = qty }
			end
		end,
		PickupContainerItem = function(b, s)
			pickupCalls[#pickupCalls + 1] = { bag = b, slot = s }
			if splitPending then
				setSlot(b, s, splitPending.itemID, splitPending.qty, false)
				splitPending = nil
			end
		end,
	}
	app.getBagCountByID = bagCount

	local bf = _G.CreateFrame("Frame")
	bf:Hide()
	_G.BankFrame = bf
	local mf = _G.CreateFrame("Frame")
	mf:Hide()
	_G.MailFrame = mf

	local mockInbox = {}
	local mailTakeCalls = {}
	_G.GetInboxNumItems = function() return #mockInbox end
	_G.GetInboxHeaderInfo = function(idx)
		local m = mockInbox[idx]
		if not m then return nil end
		return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 30, m.hasItem
	end
	_G.GetInboxItem = function(mailIdx, attachIdx)
		local m = mockInbox[mailIdx]
		local a = m and m.attach and m.attach[attachIdx]
		if not a then return nil end
		return a.name, a.itemID, 134400, a.count, 1, true, a.isBound
	end
	_G.GetInboxItemLink = function(mailIdx, attachIdx)
		local m = mockInbox[mailIdx]
		local a = m and m.attach and m.attach[attachIdx]
		if not a or not a.itemID then return nil end
		return "|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. tostring(a.name or "") .. "]|h|r"
	end
	_G.TakeInboxItem = function(mailIdx, attachIdx)
		mailTakeCalls[#mailTakeCalls + 1] = { mailIdx = mailIdx, attachIdx = attachIdx }
		local m = mockInbox[mailIdx]
		local a = m and m.attach and m.attach[attachIdx]
		if a then
			addBagItem(a.itemID, a.count)
			m.attach[attachIdx] = nil
		end
	end

	-- 1. Closed Bank & Mail guard
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Batch Herb A", itemID = 78101, qty = 0, ownedUsed = 4, ahUnitPrice = 100 },
		{ name = "Batch Herb B", itemID = 78102, qty = 0, ownedUsed = 3, ahUnitPrice = 100 },
		{ name = "Batch Herb C", itemID = 78103, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
	}, {
		title = "Collect All Bank Test",
		ownershipProvider = function(id)
			if id == 78101 then return { bags = 0, bank = 4, mail = 0, alts = {} } end
			if id == 78102 then return { bags = 0, bank = 3, mail = 0, alts = {} } end
			if id == 78103 then return { bags = 0, bank = 2, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	check(of.HasCollectableAtCurrentSource() == false,
		"CollectAll: HasCollectableAtCurrentSource is false when Bank and Mail are closed")
	local closedOk, closedErr = of.CollectAllAtCurrentSource()
	check(closedOk == false and closedErr == "source_closed" and of.IsCollectAllActive() == false
		and of.GetState().notice == "Please open Bank or Mailbox to collect all.",
		"CollectAll: Refuses cleanly when neither Bank nor Mailbox is open")

	-- 2. Bank multi-item batch: Item A exact stack (UseContainerItem), Item B missing (skip), Item C larger stack (SplitContainerItem)
	clearCont(0); clearCont(1); clearCont(-1)
	setSlot(-1, 1, 78101, 4, false)  -- exact match for Item A (4)
	-- Item B (78102) intentionally missing from bank
	setSlot(-1, 2, 78103, 10, false) -- stack of 10 > needed 2 -> split stack!
	bf:Show()
	of.OnBankShow()
	check(of.HasCollectableAtCurrentSource() == true,
		"CollectAll: HasCollectableAtCurrentSource is true when open Bank has matching items")

	useCalls, splitCalls, pickupCalls, clearCursorCount = {}, {}, {}, 0
	scheduledTimers = {}
	local bStartOk = of.CollectAllAtCurrentSource()
	check(bStartOk == true and of.IsCollectAllActive() == true and #useCalls == 1 and useCalls[1].slot == 1,
		"CollectAll Bank: Starts batch and withdraws Item A (exact stack via UseContainerItem)")

	-- Bag update completes Item A and schedules next step after 0.15s
	of.OnBagUpdateDelayed()
	local cItems = of.GetState().stages.collect.items
	local byID = {}
	for _, it in ipairs(cItems) do byID[it.itemID] = it end
	check(byID[78101].status == "done" and byID[78101].collected == 4 and of.IsCollectAllActive() == true,
		"CollectAll Bank: Bag update reconciles Item A (4/4) and keeps batch active")

	-- Advance 0.2s -> skips missing Item B (not_in_bank) and immediately splits Item C (2 from 10)
	advanceTimers(0.2)
	check(#splitCalls == 1 and splitCalls[1].qty == 2 and #pickupCalls == 1 and clearCursorCount >= 1
		and of.IsCollectAllActive() == true,
		"CollectAll Bank: Skips missing Item B and splits 2x Item C from bank stack of 10")

	-- Bag update completes Item C -> advance 0.2s -> finishes cleanly!
	of.OnBagUpdateDelayed()
	advanceTimers(0.2)
	check(byID[78103].status == "done" and byID[78103].collected == 2
		and byID[78102].status ~= "done" and byID[78102].remaining == 3
		and of.IsCollectAllActive() == false
		and of.GetState().notice == "Collected 2 item(s) from Bank (some needed items still pending)."
		and of.GetState().noticeKind == "info",
		"CollectAll Bank: Completes all present items, leaves missing item untouched, and posts honest pending notice")

	-- 3. Bank bags-full stop
	clearCont(0); clearCont(1); clearCont(-1)
	for b = 0, 1 do
		for s = 1, mockBagMax[b] do setSlot(b, s, 99991, 1, false) end
	end
	setSlot(-1, 1, 78102, 10, false)
	of.ScanOpenBank()
	local fullOk, fullErr = of.CollectAllAtCurrentSource()
	check(fullOk == false and fullErr == "bags_full" and of.IsCollectAllActive() == false
		and of.GetState().noticeKind == "warning",
		"CollectAll Bank: Stops cleanly with warning when bags are full")
	clearCont(0); clearCont(1)

	-- 4. Bank close cancel mid-batch + stale timer safety
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Cancel Herb 1", itemID = 78111, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
		{ name = "Cancel Herb 2", itemID = 78112, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
	}, {
		title = "Collect All Bank Close Test",
		ownershipProvider = function(id)
			if id == 78111 or id == 78112 then return { bags = 0, bank = 2, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	clearCont(-1)
	setSlot(-1, 1, 78111, 2, false)
	setSlot(-1, 2, 78112, 2, false)
	bf:Show()
	of.OnBankShow()
	useCalls = {}
	scheduledTimers = {}
	of.CollectAllAtCurrentSource()
	check(of.IsCollectAllActive() == true and #useCalls == 1, "CollectAll Bank close test: batch active after item 1")
	bf:Hide()
	of.OnBankClosed()
	check(of.IsCollectAllActive() == false and of.GetState().stages.collect.pendingTake == nil
		and of.GetState().notice == "Stopped Collect All - Bank closed.",
		"CollectAll Bank: Closing Bank mid-batch cancels cleanly and clears pendingTake")
	advanceTimers(5.0)
	check(#useCalls == 1, "CollectAll Bank: Stale timers do not fire withdrawals after Bank closes")

	-- 5. ADDON_ACTION_BLOCKED cancel mid-batch
	clearCont(0); clearCont(1); clearCont(-1)
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Blocked Herb", itemID = 78121, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
	}, {
		title = "Collect All Action Blocked Test",
		ownershipProvider = function(id)
			if id == 78121 then return { bags = 0, bank = 2, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	setSlot(-1, 1, 78121, 2, false)
	bf:Show()
	of.OnBankShow()
	scheduledTimers = {}
	of.CollectAllAtCurrentSource()
	check(of.IsCollectAllActive() == true, "CollectAll ActionBlocked: batch active before block event")
	if of._collectActionFrame and of._collectActionFrame.GetScript then
		local onEv = of._collectActionFrame:GetScript("OnEvent")
		if onEv then onEv(of._collectActionFrame, "ADDON_ACTION_BLOCKED", "MerchantMaster", "UseContainerItem") end
	else
		of.OnActionBlocked("MerchantMaster", "UseContainerItem")
	end
	check(of.IsCollectAllActive() == false and of.GetState().stages.collect.pendingTake == nil
		and (of.GetState().notice or ""):find("hardware action blocked", 1, true) ~= nil,
		"CollectAll: ADDON_ACTION_BLOCKED cancels active Collect All cleanly")
	bf:Hide()
	of.OnBankClosed()

	-- 6. Mail Collect All: MailHelper.IsActive guard, multi-item batch + COD skip + missing skip, bags full stop, user StopCollectAll
	clearCont(0); clearCont(1); clearCont(-1)
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Mail Herb 1", itemID = 78201, qty = 0, ownedUsed = 3, ahUnitPrice = 100 },
		{ name = "Mail Herb Missing", itemID = 78202, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
		{ name = "Mail Herb 3", itemID = 78203, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
	}, {
		title = "Collect All Mail Test",
		ownershipProvider = function(id)
			if id == 78201 then return { bags = 0, bank = 0, mail = 3, alts = {} } end
			if id == 78202 then return { bags = 0, bank = 0, mail = 2, alts = {} } end
			if id == 78203 then return { bags = 0, bank = 0, mail = 2, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	mockInbox = {
		{ sender = "Scam", subject = "COD", cod = 9999, hasItem = 1, attach = { [1] = { name = "Mail Herb 1", itemID = 78201, count = 3 } } },
		{ sender = "AH",   subject = "Won", cod = 0,    hasItem = 1, attach = { [1] = { name = "Mail Herb 1", itemID = 78201, count = 3 } } },
		{ sender = "AH",   subject = "Won", cod = 0,    hasItem = 1, attach = { [1] = { name = "Mail Herb 3", itemID = 78203, count = 2 } } },
	}
	mf:Show()
	of.OnMailShow()

	-- MailHelper.IsActive() guard
	mailTakeCalls = {}
	ns.MailHelper = { IsActive = function() return true end }
	local mhOk, mhErr = of.CollectAllAtCurrentSource()
	check(mhOk == false and mhErr == "mail_helper_active" and of.IsCollectAllActive() == false and #mailTakeCalls == 0,
		"CollectAll Mail: Refuses cleanly when ns.MailHelper.IsActive() is true")

	-- Multi-item Mail batch
	ns.MailHelper = { IsActive = function() return false end }
	scheduledTimers = {}
	local mStartOk = of.CollectAllAtCurrentSource()
	check(mStartOk == true and of.IsCollectAllActive() == true and #mailTakeCalls == 1 and mailTakeCalls[1].mailIdx == 2,
		"CollectAll Mail: Starts batch and takes non-COD mail #2 (skipping COD mail #1)")
	of.OnBagUpdateDelayed()
	advanceTimers(0.2)
	check(#mailTakeCalls == 2 and mailTakeCalls[2].mailIdx == 3 and of.IsCollectAllActive() == true,
		"CollectAll Mail: Skips missing Mail Herb 2 and loots Mail Herb 3 from mail #3")
	of.OnBagUpdateDelayed()
	advanceTimers(0.2)
	local mByID = {}
	for _, it in ipairs(of.GetState().stages.collect.items) do mByID[it.itemID] = it end
	check(mByID[78201].status == "done" and mByID[78203].status == "done" and mByID[78202].status ~= "done"
		and of.IsCollectAllActive() == false
		and of.GetState().notice == "Collected 2 item(s) from Mailbox (some needed items still pending)."
		and of.GetState().noticeKind == "info",
		"CollectAll Mail: Finishes batch with honest pending Mailbox notice")

	-- Mail bags-full stop
	clearCont(0); clearCont(1)
	for b = 0, 1 do
		for s = 1, mockBagMax[b] do setSlot(b, s, 99992, 1, false) end
	end
	mockInbox = {
		{ sender = "AH", subject = "Won", cod = 0, hasItem = 1, attach = { [1] = { name = "Mail Herb Missing", itemID = 78202, count = 2 } } },
	}
	of.ScanOpenMailbox()
	mailTakeCalls = {}
	local mFullOk, mFullErr = of.CollectAllAtCurrentSource()
	check(mFullOk == false and mFullErr == "bags_full" and of.IsCollectAllActive() == false and #mailTakeCalls == 0
		and of.GetState().noticeKind == "warning",
		"CollectAll Mail: Stops cleanly with bags_full warning when bags are full")
	clearCont(0); clearCont(1)

	-- User StopCollectAll("user_stop") mid-batch
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Stop Mail 1", itemID = 78211, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
		{ name = "Stop Mail 2", itemID = 78212, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
	}, {
		title = "Collect All User Stop Test",
		ownershipProvider = function(id)
			if id == 78211 or id == 78212 then return { bags = 0, bank = 0, mail = 2, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	mockInbox = {
		{ sender = "AH", subject = "Won", cod = 0, hasItem = 1, attach = { [1] = { name = "Stop Mail 1", itemID = 78211, count = 2 } } },
		{ sender = "AH", subject = "Won", cod = 0, hasItem = 1, attach = { [1] = { name = "Stop Mail 2", itemID = 78212, count = 2 } } },
	}
	of.OnMailShow()
	mailTakeCalls = {}
	scheduledTimers = {}
	of.CollectAllAtCurrentSource()
	check(of.IsCollectAllActive() == true and #mailTakeCalls == 1, "CollectAll UserStop: active after first mail take")
	local stopped = of.StopCollectAll("user_stop")
	check(stopped == true and of.IsCollectAllActive() == false and of.GetState().notice == "Stopped Collect All.",
		"CollectAll UserStop: StopCollectAll cancels loop cleanly")
	of.OnBagUpdateDelayed()
	advanceTimers(1.0)
	check(#mailTakeCalls == 1, "CollectAll UserStop: Does not take second mail after user Stop")
	mf:Hide()
	of.OnMailClosed()

	-- 7. UI Button Wiring & Layout Assertions on Collect Stage
	-- Spotlight: Take 1x | All This Item | Mark Done | Skip, plus bottom-left Collect All
	if modal and modal.Render then
		clearCont(0); clearCont(1); clearCont(-1)
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "UI Bank Herb 1", itemID = 78301, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
			{ name = "UI Bank Herb 2", itemID = 78302, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
		}, {
			title = "Collect All UI Button Test",
			ownershipProvider = function(id)
				if id == 78301 or id == 78302 then return { bags = 0, bank = 2, mail = 0, alts = {} } end
				return { bags = 0, bank = 0, mail = 0, alts = {} }
			end,
		})
		of.SetActiveStage("collect")
		-- Open Bank with 0 matching items -> Spotlight shows Take 1x / All This Item disabled, Mark Done enabled, Skip shown & enabled, bottom Collect All disabled
		bf:Show()
		of.OnBankShow()
		modal.Render()
		check(modal.buyBtn:GetText() == "Take 1x" and not modal.buyBtn:IsEnabled()
			and modal.markBtn:GetText() == "All This Item" and not modal.markBtn:IsEnabled()
			and modal.nextBtn:GetText() == "Mark Done" and modal.nextBtn:IsEnabled()
			and modal.extraBtn:GetText() == "Skip" and modal.extraBtn:IsShown() and modal.extraBtn:IsEnabled()
			and modal.collectAllBtn ~= nil and not modal.collectAllBtn:IsEnabled(),
			"CollectAll UI: Open Bank with 0 matches shows Take 1x, All This Item, Mark Done, Skip, and disabled bottom Collect All")

		-- Check 4-button row fits cleanly inside 332px span (no overlap! 3 gaps * 5px = 15px)
		local totalW = (modal.buyBtn:GetWidth() or 0) + (modal.markBtn:GetWidth() or 0)
			+ (modal.nextBtn:GetWidth() or 0) + (modal.extraBtn:GetWidth() or 0) + 15
		check(totalW == 332, "CollectAll UI: 4-button Collect spotlight row spans exact 332px without overflow (got " .. tostring(totalW) .. ")")

		-- Populate matching Bank items -> Take 1x, All This Item, and bottom Collect All enable cleanly
		setSlot(-1, 1, 78301, 2, false)
		setSlot(-1, 2, 78302, 2, false)
		of.OnBankShow()
		modal.Render()
		check(modal.buyBtn:IsEnabled()
			and modal.markBtn:GetText() == "All This Item" and modal.markBtn:IsEnabled()
			and (modal.collectAllBtn:GetText() or ""):find("Collect All from Bank", 1, true) ~= nil
			and modal.collectAllBtn:IsEnabled(),
			"CollectAll UI: Take 1x, All This Item, and bottom Collect All enable when Bank has matching items")

		-- Bottom Collect All starts overview-wide batch ("all" mode) and flips to Stop Collect All
		scheduledTimers = {}
		modal.collectAllBtn:Click("LeftButton")
		modal.Render()
		check(of.IsCollectAllActive() == true and of.GetCollectAllMode() == "all"
			and modal.collectAllBtn:GetText() == "Stop Collect All"
			and modal.collectAllBtn:IsEnabled() and not modal.markBtn:IsEnabled(),
			"CollectAll UI: Clicking bottom Collect All starts overview batch in 'all' mode and flips to Stop Collect All")

		modal.collectAllBtn:Click("LeftButton")
		modal.Render()
		check(of.IsCollectAllActive() == false
			and (modal.collectAllBtn:GetText() or ""):find("Collect All from Bank", 1, true) ~= nil,
			"CollectAll UI: Clicking Stop Collect All cancels overview batch")

		-- Reload fresh Bank items so Spotlight item batch can be tested cleanly
		clearCont(0); clearCont(1); clearCont(-1)
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "UI Bank Herb 1", itemID = 78301, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
			{ name = "UI Bank Herb 2", itemID = 78302, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
		}, {
			title = "Collect All Item UI Test",
			ownershipProvider = function(id)
				if id == 78301 or id == 78302 then return { bags = 0, bank = 2, mail = 0, alts = {} } end
				return { bags = 0, bank = 0, mail = 0, alts = {} }
			end,
		})
		of.SetActiveStage("collect")
		setSlot(-1, 1, 78301, 2, false)
		setSlot(-1, 2, 78302, 2, false)
		of.OnBankShow()
		modal.Render()

		-- Spotlight "All This Item" starts per-item batch ("item" mode) and disables bottom Collect All
		scheduledTimers = {}
		modal.markBtn:Click("LeftButton")
		modal.Render()
		check(of.IsCollectAllActive() == true and of.GetCollectAllMode() == "item"
			and modal.markBtn:GetText() == "Stop" and modal.markBtn:IsEnabled()
			and not modal.collectAllBtn:IsEnabled(),
			"CollectAll UI: Clicking All This Item starts per-item batch and flips to Stop")

		modal.markBtn:Click("LeftButton")
		modal.Render()
		check(of.IsCollectAllActive() == false and modal.markBtn:GetText() == "All This Item",
			"CollectAll UI: Clicking Stop cancels per-item batch and restores All This Item label")

		-- Reload fresh Bank items and test Spotlight "Take 1x" (cbBuyBtn) takes only a single item stack
		clearCont(0); clearCont(1); clearCont(-1)
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "UI Bank Herb 1", itemID = 78301, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
			{ name = "UI Bank Herb 2", itemID = 78302, qty = 0, ownedUsed = 2, ahUnitPrice = 100 },
		}, {
			title = "Take 1x UI Test",
			ownershipProvider = function(id)
				if id == 78301 or id == 78302 then return { bags = 0, bank = 2, mail = 0, alts = {} } end
				return { bags = 0, bank = 0, mail = 0, alts = {} }
			end,
		})
		of.SetActiveStage("collect")
		setSlot(-1, 1, 78301, 2, false)
		setSlot(-1, 2, 78302, 2, false)
		of.OnBankShow()
		modal.Render()

		modal.buyBtn:Click("LeftButton")
		of.OnBagUpdateDelayed()
		modal.Render()
		local stAfterSingle = of.GetState().stages.collect
		local byID = {}
		for _, it in ipairs(stAfterSingle.items or {}) do byID[it.itemID] = it end
		check(byID[78301] and byID[78301].status == "done"
			and byID[78302] and byID[78302].status ~= "done",
			"CollectAll UI: Clicking Take 1x takes only the active item stack without touching other items")

		-- Clicking Mark Done (cbNextBtn) calls MarkCollected; clicking Skip (cbExtraBtn) calls SkipCollectItem
		local curItem = of.GetState().stages.collect.items[of.GetState().stages.collect.activeIndex]
		modal.nextBtn:Click("LeftButton")
		check(curItem.status == "done" and curItem.remaining == 0,
			"CollectAll UI: Clicking Mark Done (cbNextBtn) marks active collect item done")

		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Skip Herb", itemID = 78309, qty = 0, ownedUsed = 1, ahUnitPrice = 100 },
		}, {
			ownershipProvider = function() return { bags = 0, bank = 1, mail = 0, alts = {} } end,
		})
		of.SetActiveStage("collect")
		modal.Render()
		local activeBeforeSkip = of.GetState().stages.collect.items[of.GetState().stages.collect.activeIndex]
		modal.extraBtn:Click("LeftButton")
		check(activeBeforeSkip.status == "skipped",
			"CollectAll UI: Clicking Skip (cbExtraBtn) marks active collect item skipped")

		bf:Hide()
		of.OnBankClosed()
	end

	-- Cleanup
	of.ClearSavedState()
	_G.C_Container = origCCont
	_G.ClearCursor = origClearCursor
	_G.BankFrame = origBF
	_G.MailFrame = origMailF
	_G.GetTime = origGetTime
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	_G.GetInboxNumItems = origGetInboxNum
	_G.GetInboxHeaderInfo = origGetInboxHeader
	_G.GetInboxItem = origGetInboxItem
	_G.GetInboxItemLink = origGetInboxLink
	_G.TakeInboxItem = origTakeInbox
	ns.MailHelper = origMailHelper
	app.getBagCountByID = origGetBag
end
runCollectAllTests()

-- 11. Free Dragging & Per-Window Position Persistence (order_flow, main, resetWindowPositions)
;(function()
	ns.Window.ClearSavedPosition(nil)
	mainPanel.userMoved = false
	if shopModal then shopModal._mmUserPositioned = false end

	local origMailFrame = _G.MailFrame
	local origBankFrame = _G.BankFrame
	local origMerchantFrame = _G.MerchantFrame
	local origTradeSkillFrame = _G.TradeSkillFrame
	local mockMail = {
		_shown = true,
		IsShown = function(self) return self._shown end,
		IsVisible = function(self) return self._shown end,
		GetLeft = function() return 50 end,
		GetRight = function() return 450 end,
		GetTop = function() return 820 end,
		GetScale = function() return 1 end,
		GetEffectiveScale = function() return 1 end,
	}
	local mockBank = {
		_shown = false,
		IsShown = function(self) return self._shown end,
		IsVisible = function(self) return self._shown end,
		GetLeft = function() return 80 end,
		GetRight = function() return 520 end,
		GetEffectiveScale = function() return 1 end,
	}
	local mockMerchant = {
		_shown = false,
		IsShown = function(self) return self._shown end,
		IsVisible = function(self) return self._shown end,
		GetLeft = function() return 90 end,
		GetRight = function() return 480 end,
		GetEffectiveScale = function() return 1 end,
	}
	local mockTS = {
		_shown = false,
		IsShown = function(self) return self._shown end,
		IsVisible = function(self) return self._shown end,
		GetLeft = function() return 110 end,
		GetRight = function() return 660 end,
		GetEffectiveScale = function() return 1 end,
	}
	_G.MailFrame = mockMail
	_G.BankFrame = mockBank
	_G.MerchantFrame = mockMerchant
	_G.TradeSkillFrame = mockTS

	modal:Show()
	app.dockCartBuyerModal()
	local dp, drel, drp = modal:GetPoint(1)
	check(dp == "TOPLEFT" and drel == mockMail and drp == "TOPRIGHT",
		"Undragged AH Trade / Order Flow Strip smart-docks beside visible MailFrame")
	check(modal.dockModeBtn ~= nil and modal.dockModeBtn:GetText() == "Snap",
		"Order Flow dock toggle defaults to Snap mode")

	local origModalLeft, origModalTop = modal.GetLeft, modal.GetTop

	-- Click Snap -> Lock: blocks dragging and keeps panel attached to MailFrame
	modal.dockModeBtn:Click("LeftButton")
	check(ns.Window.GetMode("order_flow") == "lock" and modal.dockModeBtn:GetText() == "Lock",
		"Clicking Snap switches order_flow to Lock mode")
	modal.GetLeft = function() return 700 end
	modal.GetTop = function() return 900 end
	modal.header:GetScript("OnDragStart")(modal.header)
	modal.header:GetScript("OnDragStop")(modal.header)
	local lp, lrel, lrp = modal:GetPoint(1)
	check(lp == "TOPLEFT" and lrel == mockMail and lrp == "TOPRIGHT"
		and ns.Window.GetMode("order_flow") == "lock"
		and not ns.Window.HasSavedPosition("order_flow"),
		"Lock mode prevents dragging Order Flow Strip and keeps it attached to MailFrame")

	-- Click Lock -> Free -> Snap re-docks immediately beside open MailFrame
	modal.dockModeBtn:Click("LeftButton")
	check(ns.Window.GetMode("order_flow") == "free" and modal.dockModeBtn:GetText() == "Free",
		"Clicking Lock switches order_flow to Free mode")
	modal.dockModeBtn:Click("LeftButton")
	local reP, reRel, reRp = modal:GetPoint(1)
	check(ns.Window.GetMode("order_flow") == "snap" and modal.dockModeBtn:GetText() == "Snap"
		and reP == "TOPLEFT" and reRel == mockMail and reRp == "TOPRIGHT",
		"Clicking Free switches back to Snap and immediately re-docks beside MailFrame")

	-- Drag Order Flow Strip header in Snap mode -> switches to Free, saves order_flow position, resists NPC re-docking
	modal.GetLeft = function() return 620 end
	modal.GetTop = function() return 820 end
	modal.header:GetScript("OnDragStart")(modal.header)
	modal.header:GetScript("OnDragStop")(modal.header)
	check(ns.Window.GetMode("order_flow") == "free"
		and modal.dockModeBtn:GetText() == "Free"
		and ns.Window.HasSavedPosition("order_flow")
		and MerchantMasterDB.windowPositions.order_flow.x == 620
		and MerchantMasterDB.windowPositions.order_flow.y == 820,
		"Dragging Order Flow Strip in Snap switches to Free and saves order_flow position")

	mockBank._shown = true
	mockMerchant._shown = true
	mockTS._shown = true
	app.dockCartBuyerModal()
	fireEvent("MAIL_SHOW")
	fireEvent("BANKFRAME_OPENED")
	fireEvent("MERCHANT_SHOW")
	fireEvent("TRADE_SKILL_SHOW")
	fireEvent("BAG_UPDATE_DELAYED")
	local sp, srel, srp, sx, sy = modal:GetPoint(1)
	check(sp == "TOPLEFT" and srel == UIParent and srp == "BOTTOMLEFT"
		and math.abs((sx or 0) - 620) < 1 and math.abs((sy or 0) - 820) < 1,
		"Dragged Order Flow Strip stays in place across dockCartBuyerModal and NPC events")

	-- Drag Main MerchantMaster Window via toolbar -> saves 'main' shared across tabs
	mainPanel:Show()
	local origPanLeft, origPanTop = mainPanel.GetLeft, mainPanel.GetTop
	mainPanel.GetLeft = function() return 40 end
	mainPanel.GetTop = function() return 940 end
	mainPanel:ClearAllPoints()
	mainPanel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 40, 940)
	app.ui.toolbar:GetScript("OnDragStart")(app.ui.toolbar)
	app.ui.toolbar:GetScript("OnDragStop")(app.ui.toolbar)
	check(ns.Window.HasSavedPosition("main") and mainPanel.userMoved == true
		and MerchantMasterDB.windowPositions.main.x == 40
		and MerchantMasterDB.windowPositions.main.y == 940,
		"Dragging main toolbar saves per-window 'main' position")

	app.setTab("sniper_de")
	app.setTab("dashboard")
	_G.AuctionHouseFrame:Show()
	fireEvent("AUCTION_HOUSE_SHOW")
	local countKeys = 0
	for _ in pairs(MerchantMasterDB.windowPositions) do countKeys = countKeys + 1 end
	check(countKeys == 2 and MerchantMasterDB.windowPositions.sniper_de == nil
		and MerchantMasterDB.windowPositions.dashboard == nil,
		"Switching tabs keeps single shared 'main' position without per-tab keys")
	local mp, mrel, mrp, mx, my = mainPanel:GetPoint(1)
	check(mp == "TOPLEFT" and mrel == UIParent and mrp == "BOTTOMLEFT"
		and math.abs((mx or 0) - 40) < 1 and math.abs((my or 0) - 940) < 1,
		"Dragged Main window stays in place across tab switches and AUCTION_HOUSE_SHOW")

	-- Reload simulation: fresh userMoved=false + CENTER reset restores saved 'main' position
	mainPanel.userMoved = false
	mainPanel:ClearAllPoints()
	mainPanel:SetPoint("CENTER")
	mainPanel:Hide()
	app.togglePanel()
	local rpMain, rrMain, rrpMain, rxMain, ryMain = mainPanel:GetPoint(1)
	check(rpMain == "TOPLEFT" and rrMain == UIParent and rrpMain == "BOTTOMLEFT"
		and math.abs((rxMain or 0) - 40) < 1 and math.abs((ryMain or 0) - 940) < 1,
		"Reopening Main window after reload restores saved 'main' position")

	-- Reset Window Positions clears saved positions and returns windows to smart defaults
	_G.AuctionHouseFrame:Hide()
	mockBank._shown = false
	mockMerchant._shown = false
	mockTS._shown = false
	app.resetWindowPositions()
	check(not ns.Window.HasSavedPosition("order_flow")
		and not ns.Window.HasSavedPosition("main")
		and ns.Window.GetMode("order_flow") == "snap"
		and modal.dockModeBtn:GetText() == "Snap"
		and mainPanel.userMoved == false,
		"app.resetWindowPositions clears saved positions, resets mode to snap, and resets userMoved")
	local rp, rrel, rrp = modal:GetPoint(1)
	check(rp == "TOPLEFT" and rrel == mockMail and rrp == "TOPRIGHT",
		"app.resetWindowPositions immediately re-docks open Order Flow Strip to default anchor")

	modal.GetLeft, modal.GetTop = origModalLeft, origModalTop
	mainPanel.GetLeft, mainPanel.GetTop = origPanLeft, origPanTop
	modal:Hide()
	mainPanel:Hide()
	_G.AuctionHouseFrame:Hide()
	_G.MailFrame = origMailFrame
	_G.BankFrame = origBankFrame
	_G.MerchantFrame = origMerchantFrame
	_G.TradeSkillFrame = origTradeSkillFrame
	ns.Window.ClearSavedPosition(nil)
end)()

---------------------------------------------------------------------------------------------------
-- 17. ProfessionsFrame Dock Clearance & MerchantMaster Top Side Tab
---------------------------------------------------------------------------------------------------
;(function()
	local origProfFrame = _G.ProfessionsFrame
	local origTabGlobal = _G.MerchantMasterProfTabBtn
	local origUiTab = app.ui.profMMTab
	local origOverviewGlobal = _G.ProfessionsOverviewTab

	local mockPF = CreateFrame("Frame", "MockProfFrameDockTest", UIParent)
	mockPF:SetSize(760, 580)
	mockPF:ClearAllPoints()
	mockPF:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 40, 820)
	mockPF.GetLeft = function() return 40 end
	mockPF.GetRight = function() return 800 end
	mockPF.GetTop = function() return 820 end
	mockPF.GetBottom = function() return 240 end
	mockPF.GetEffectiveScale = function() return 1 end
	mockPF:Show()

	local mockOverviewTab = CreateFrame("Button", "MockProfOverviewTab", mockPF)
	mockOverviewTab:SetSize(42, 38)
	mockOverviewTab:SetPoint("TOPLEFT", mockPF, "TOPRIGHT", 0, -28)
	mockOverviewTab.GetLeft = function() return 800 end
	mockOverviewTab.GetRight = function() return 842 end
	mockOverviewTab.GetEffectiveScale = function() return 1 end
	mockOverviewTab:Show()
	mockPF.ProfessionsOverviewTab = mockOverviewTab
	_G.ProfessionsOverviewTab = mockOverviewTab
	_G.ProfessionsFrame = mockPF

	-- Force fresh attachment on our test ProfessionsFrame
	app.ui.profMMTab = nil
	_G.MerchantMasterProfTabBtn = nil
	local mmTab = app.ensureProfessionsMMTab()
	check(mmTab ~= nil and mmTab == app.ui.profMMTab, "app.ensureProfessionsMMTab creates and attaches app.ui.profMMTab")
	local tp, trel, trp = mmTab:GetPoint(1)
	check(tp == "BOTTOMLEFT" and trel == mockOverviewTab and trp == "TOPLEFT",
		"MerchantMaster Prof side tab anchors BOTTOMLEFT -> ProfessionsOverviewTab TOPLEFT")
	local iconTexPath = mmTab.iconTex and mmTab.iconTex.GetTexture and mmTab.iconTex:GetTexture() or ""
	check(tostring(iconTexPath):find("MerchantMasterLogo", 1, true) ~= nil,
		"MerchantMaster Prof side tab displays MerchantMasterLogo, got: " .. tostring(iconTexPath))

	-- Dock Crafting Task Strip in Snap mode -> must clear 42px tab protrusion by >= 52px
	ns.Window.SetMode("order_flow", "snap")
	ns.Window.ClearSavedPosition("order_flow")
	app.enterOrderFlowMode("craft")
	check(modal:IsShown(), "Order Flow opens in craft stage")
	local dp, drel, drp, dx = modal:GetPoint(1)
	check(dp == "TOPLEFT" and drel == mockPF and drp == "TOPRIGHT" and type(dx) == "number" and dx >= 52,
		"dockCartBuyerModal clears 42px ProfessionsOverviewTab by >= 52px, got gap=" .. tostring(dx))

	-- Left-click on MerchantMaster Prof side tab opens Crafting Task Strip ('craft' stage)
	app.exitAHBuyingMode(false)
	check(not modal:IsShown(), "Order Flow hidden before Left-click tab test")
	mmTab:Click("LeftButton")
	check(modal:IsShown() and of.GetActiveStage() == "craft",
		"Left-click on MerchantMaster Prof side tab enters Crafting Task Strip ('craft' stage)")

	-- Right-click opens MerchantMaster Recipes panel
	mainPanel:Hide()
	mmTab:Click("RightButton")
	check(mainPanel:IsShown() and app.activeTab == "recipes",
		"Right-click on MerchantMaster Prof side tab opens MerchantMaster Recipes")

	-- Cleanup restored globals
	if app.exitAHBuyingMode then app.exitAHBuyingMode(false) end
	mainPanel:Hide()
	mmTab:Hide()
	mockPF:Hide()
	_G.ProfessionsFrame = origProfFrame
	_G.ProfessionsOverviewTab = origOverviewGlobal
	_G.MerchantMasterProfTabBtn = origTabGlobal
	app.ui.profMMTab = origUiTab
	ns.Window.ClearSavedPosition(nil)
end)()

-- 12. Collect Refresh Button, Cross-Char Rebucket, Heart-of-the-Wild Bank->Mail Promotion,
--     Honest Completion Notices, AH inTransit Lifecycle, Locked Bank Slots, Quick-Close Grace,
--     Inventory.ScanMailbox Guards, alts() GUID Dedup & Partial-Craft Resize Conservation
;(function()
	local of = app.orderFlow
	local origCharKey = app.charKey
	local origChar = app.char
	local origMailboxItems = app.mailboxItems
	local origAtBank, origAtMail = app.atBank, app.atMail
	local origCharsDB = MerchantMasterDB.chars
	local origOrderFlowState = MerchantMasterDB.orderFlowState
	local origLedgerDB = _G.MerchantMasterLedgerDB
	local origCCont = _G.C_Container
	local origBF = _G.BankFrame
	local origMailF = _G.MailFrame
	local origAHF = _G.AuctionHouseFrame
	local origGetTime = _G.GetTime
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origGetInboxNum = _G.GetInboxNumItems
	local origGetInboxHeader = _G.GetInboxHeaderInfo
	local origGetInboxItem = _G.GetInboxItem
	local origGetInboxLink = _G.GetInboxItemLink
	local origTakeInbox = _G.TakeInboxItem
	local origAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
	local origRetrieving = _G.RETRIEVING_DATA
	local origMailHelper = ns.MailHelper
	local origGetBag = app.getBagCountByID
	local origUnitName = _G.UnitName
	local origIncludeMail = MerchantMasterDB.includeMail
	local origIncludeBank = MerchantMasterDB.includeBank
	local origIncludeAlts = MerchantMasterDB.includeAlts

	local mockNow = 80000
	_G.GetTime = function() return mockNow end

	local scheduledTimers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			scheduledTimers[#scheduledTimers + 1] = { at = mockNow + (tonumber(delay) or 0), fn = fn }
		end
	end
	local function advanceTimers(sec)
		mockNow = mockNow + sec
		local keep, run = {}, {}
		for _, t in ipairs(scheduledTimers) do
			if t.at <= mockNow then run[#run + 1] = t.fn else keep[#keep + 1] = t end
		end
		scheduledTimers = keep
		for _, fn in ipairs(run) do fn() end
	end

	local itemNames = {
		[79101] = "Refresh Herb",
		[79102] = "Skipped Root",
		[79103] = "Switch Ore",
		[8140]  = "Heart of the Wild",
		[79104] = "Reg Snapper",
		[79105] = "Locked Crystal",
		[79106] = "Quick Mail Moss",
		[79107] = "SlotTwo Bar",
		[79108] = "COD Scam Pearl",
		[79109] = "Safe Ink",
		[79110] = "Alt Dedup Silk",
		[79111] = "Partial AH Bloom",
		[79112] = "Partial Vendor Vial",
		[79113] = "Partial Bank Dust",
	}
	local origNames, origIDs = {}, {}
	for id, nm in pairs(itemNames) do
		origNames[id] = ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[id]
		origIDs[nm] = ns.ITEM_IDS_BY_NAME and ns.ITEM_IDS_BY_NAME[nm]
		if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[id] = nm end
		if ns.ITEM_IDS_BY_NAME then ns.ITEM_IDS_BY_NAME[nm] = id end
		app.itemIDs[nm] = id
	end

	local mockBagMax = { [0] = 6, [1] = 6, [-1] = 6 }
	local mockCont = { [0] = {}, [1] = {}, [-1] = {} }
	local function resetContainers()
		mockCont[0] = {}
		mockCont[1] = {}
		mockCont[-1] = {}
	end
	local function setSlot(bag, slot, itemID, qty, locked)
		if itemID and qty and qty > 0 then
			local nm = itemNames[itemID] or ("Item #" .. tostring(itemID))
			local lnk = "|cffffffff|Hitem:" .. tostring(itemID) .. "::::::::60:::::|h[" .. nm .. "]|h|r"
			mockCont[bag][slot] = { itemID = itemID, stackCount = qty, isLocked = locked or false, hyperlink = lnk }
		else
			mockCont[bag][slot] = nil
		end
	end
	local function addBagItem(itemID, qty)
		for b = 0, 1 do
			for s = 1, mockBagMax[b] do
				local c = mockCont[b][s]
				if c and c.itemID == itemID then
					c.stackCount = c.stackCount + qty
					return true
				end
			end
		end
		for b = 0, 1 do
			for s = 1, mockBagMax[b] do
				if not mockCont[b][s] then
					setSlot(b, s, itemID, qty, false)
					return true
				end
			end
		end
		return false
	end
	local function countBag(itemID)
		local tot = 0
		for b = 0, 1 do
			for s = 1, mockBagMax[b] do
				local c = mockCont[b][s]
				if c and c.itemID == itemID then tot = tot + (c.stackCount or 0) end
			end
		end
		return tot
	end

	_G.C_Container = {
		GetContainerNumSlots = function(b) return mockBagMax[b] or 0 end,
		GetContainerItemInfo = function(b, s)
			local c = mockCont[b] and mockCont[b][s]
			if not c then return nil end
			return { itemID = c.itemID, stackCount = c.stackCount, isLocked = c.isLocked, hyperlink = c.hyperlink }
		end,
		GetContainerItemID = function(b, s)
			local c = mockCont[b] and mockCont[b][s]
			return c and c.itemID or nil
		end,
		GetContainerNumFreeSlots = function() return 4, 0 end,
		UseContainerItem = function(b, s)
			local c = mockCont[b] and mockCont[b][s]
			if c and not c.isLocked then
				addBagItem(c.itemID, c.stackCount)
				mockCont[b][s] = nil
			end
		end,
	}
	app.getBagCountByID = function(id) return countBag(id) end

	local bf = _G.CreateFrame("Frame")
	bf:Hide()
	_G.BankFrame = bf
	local mf = _G.CreateFrame("Frame")
	mf:Hide()
	_G.MailFrame = mf
	if _G.AuctionHouseFrame then _G.AuctionHouseFrame:Hide() end
	ns.MailHelper = { IsActive = function() return false end }

	local mockInbox = {}
	local mockInboxTotal = nil
	_G.RETRIEVING_DATA = "Retrieving data"
	_G.GetInboxNumItems = function()
		return #mockInbox, (mockInboxTotal ~= nil and mockInboxTotal or #mockInbox)
	end
	_G.GetInboxHeaderInfo = function(idx)
		local m = mockInbox[idx]
		if not m then return nil end
		return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 30, m.hasItem
	end
	_G.GetInboxItem = function(mailIdx, attachIdx)
		local m = mockInbox[mailIdx]
		local a = m and m.attach and m.attach[attachIdx]
		if not a then return nil end
		return a.name, a.itemID, 134400, a.count, 1, true, a.isBound
	end
	_G.GetInboxItemLink = function(mailIdx, attachIdx)
		local m = mockInbox[mailIdx]
		local a = m and m.attach and m.attach[attachIdx]
		if not a or not a.itemID then return nil end
		return "|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. tostring(a.name or "") .. "]|h|r"
	end
	_G.TakeInboxItem = function(mailIdx, attachIdx)
		local m = mockInbox[mailIdx]
		local a = m and m.attach and m.attach[attachIdx]
		if a then
			addBagItem(a.itemID, a.count)
			m.attach[attachIdx] = nil
		end
	end

	local function switchChar(charKey, charTbl, firstName)
		MerchantMasterDB.chars[charKey] = charTbl
		app.charKey = charKey
		app.char = charTbl
		app.mailboxItems = nil
		if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.db and ns.Analytics.Store.db.inventory then
			ns.Analytics.Store.db.inventory[charKey] = nil
		end
		if type(_G.MerchantMasterLedgerDB) == "table" and type(_G.MerchantMasterLedgerDB.inventory) == "table" then
			_G.MerchantMasterLedgerDB.inventory[charKey] = nil
		end
		_G.UnitName = function() return firstName or charTbl.firstName or charTbl.name end
		if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.ResetForTest then
			-- leave Store untouched if ResetForTest absent; SyncCurrentChar handles below
		end
		app.bagsDirty = true
		app.bagCountsDirty = true
		app.ownershipRev = (app.ownershipRev or 0) + 1
	end

	MerchantMasterDB.includeMail = true
	MerchantMasterDB.includeBank = true
	MerchantMasterDB.includeAlts = true
	MerchantMasterDB.chars = {
		["Orin Vale-Forever"] = {
			name = "Orin Vale", firstName = "Orin", guid = "Player-99-0001",
			realm = "Forever", faction = "Horde", economy = "EU|Horde|Forever|sc",
			bags = {}, bank = { ["Refresh Herb"] = 20, ["Skipped Root"] = 5 }, mail = {}, updatedAt = 100,
		},
		["The Endboss-Forever"] = {
			name = "The Endboss", firstName = "The", guid = "Player-99-0002",
			realm = "Forever", faction = "Horde", economy = "EU|Horde|Forever|sc",
			bags = {}, bank = { ["Switch Ore"] = 10, ["Heart of the Wild"] = 20 }, mail = {}, updatedAt = 100,
		},
	}
	if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.db then
		ns.Analytics.Store.db.inTransitMail = {}
		ns.Analytics.Store.db.inventory = {}
	end
	switchChar("Orin Vale-Forever", MerchantMasterDB.chars["Orin Vale-Forever"], "Orin")

	-- (1) Collect Refresh button UI + RefreshCollectForCurrentChar (closed-station snapshot preservation + mail/bags rebucket + 50-mail cap warning)
	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Refresh Herb", itemID = 79101, qty = 0, ownedUsed = 20, ahUnitPrice = 100 },
		{ name = "Skipped Root", itemID = 79102, qty = 0, ownedUsed = 5, ahUnitPrice = 100 },
	}, {
		title = "Collect Refresh Test",
		ownershipProvider = function(id)
			if id == 79101 then return { bags = 0, bank = 20, mail = 0, alts = {} } end
			if id == 79102 then return { bags = 0, bank = 5, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	-- Mark Skipped Root as skipped before refresh
	for idx, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 79102 then
			of.SetActiveStage("collect")
			of.SkipCollectItem(idx)
			break
		end
	end
	app.enterOrderFlowMode("collect")
	modal.Render()
	check(modal.collectRefreshBtn ~= nil and modal.collectRefreshBtn:IsShown() and modal.collectRefreshBtn:IsEnabled()
		and modal.collectRefreshBtn:GetText() == "Refresh",
		"Regress 1: Stage 2 Collect shows enabled Refresh footer button")
	local caW = (modal.collectAllBtn and modal.collectAllBtn:GetWidth()) or 0
	local crW = (modal.collectRefreshBtn and modal.collectRefreshBtn:GetWidth()) or 0
	check(crW == 82 and (caW + 6 + crW) <= 372,
		"Regress 1: Collect All + Refresh widths fit footer cleanly without overlap")

	-- Closed Bank & Mail: cached bank/mail snapshots must be preserved when clicking Refresh!
	app.char.bank["Refresh Herb"] = 5
	app.char.mail["Refresh Herb"] = 15
	app.ownershipRev = (app.ownershipRev or 0) + 1
	modal.collectRefreshBtn:Click("LeftButton")
	check(app.char.bank["Refresh Herb"] == 5 and app.char.mail["Refresh Herb"] == 15,
		"Regress 1: Refresh preserves cached Bank and Mail snapshots while stations are closed")
	local mailQty1, bankQty1, skipStatus1 = 0, 0, nil
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 79101 and it.source == "mail" then mailQty1 = mailQty1 + (it.remaining or 0)
		elseif it.itemID == 79101 and it.source == "bank" then bankQty1 = bankQty1 + (it.remaining or 0)
		elseif it.itemID == 79102 then skipStatus1 = it.status end
	end
	check(mailQty1 == 15 and bankQty1 == 5 and skipStatus1 == "skipped",
		"Regress 1: Refresh re-buckets Bank->Mail (15 Mail, 5 Bank) and preserves skipped status")

	-- Now put 5x in Bags + open Mailbox with 15x and total=55 (50-mail cap overflow)
	setSlot(0, 1, 79101, 5, false)
	mockInbox = {
		{ sender = "The Endboss", subject = "Mats", cod = 0, hasItem = 1, attach = { [1] = { name = "Refresh Herb", itemID = 79101, count = 15 } } },
	}
	mockInboxTotal = 55
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	of.RefreshCollectForCurrentChar()
	local bagsDone1, mailRem1 = 0, 0
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 79101 and it.source == "bags" and it.status == "done" then bagsDone1 = bagsDone1 + (it.collected or 0)
		elseif it.itemID == 79101 and it.source == "mail" then mailRem1 = mailRem1 + (it.remaining or 0) end
	end
	check(bagsDone1 == 5 and mailRem1 == 15 and of.GetState().noticeKind == "warning"
		and (of.GetState().notice or ""):find("50%-mail cap", 1, false) ~= nil,
		"Regress 1: Refresh marks 5x Bags [OK], keeps 15x Mail, and warns on 50-mail cap overflow")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()
	mockInboxTotal = nil

	-- (2) Cross-character RestoreState auto-rebucket via ownerCharKey
	resetContainers()
	switchChar("The Endboss-Forever", MerchantMasterDB.chars["The Endboss-Forever"], "The")
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Switch Ore", itemID = 79103, qty = 0, ownedUsed = 10, ahUnitPrice = 100 },
	}, { title = "Cross Char Switch Test" })
	local savedEndboss = of.SerializeState()
	check(savedEndboss and savedEndboss.ownerCharKey == "The Endboss-Forever",
		"Regress 2: SerializeState stamps ownerCharKey")
	MerchantMasterDB.chars["Orin Vale-Forever"].bank = {}
	MerchantMasterDB.chars["Orin Vale-Forever"].mail = { ["Switch Ore"] = 10 }
	switchChar("Orin Vale-Forever", MerchantMasterDB.chars["Orin Vale-Forever"], "Orin")
	local restoredOk = of.RestoreState(savedEndboss)
	local switchIt = of.GetState().stages.collect.items[1]
	check(restoredOk == true and of.GetState().ownerCharKey == "Orin Vale-Forever"
		and switchIt and switchIt.source == "mail" and switchIt.remaining == 10,
		"Regress 2: RestoreState auto-rebuckets Bank->Mail when switched to a different character")

	-- (3) Bank-only Mailbox scan & Heart of the Wild Bank->Mail promotion + Alt subject guard
	resetContainers()
	MerchantMasterDB.chars["Orin Vale-Forever"].bank = { ["Heart of the Wild"] = 20 }
	MerchantMasterDB.chars["Orin Vale-Forever"].mail = {}
	app.ownershipRev = (app.ownershipRev or 0) + 1
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 20, ahUnitPrice = 100 },
	}, { title = "Heart Bank->Mail Test" })
	of.SetActiveStage("collect")
	check(of.GetState().stages.collect.items[1].source == "bank", "Regress 3: Precondition starts in Bank")
	mockInbox = {
		{ sender = "The Endboss", subject = "Auction mats from bank", cod = 0, hasItem = 1, attach = { [1] = { name = "Heart of the Wild", itemID = 8140, count = 160 } } },
	}
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	local heartIt = of.GetState().stages.collect.items[1]
	check(heartIt.source == "mail" and heartIt.remaining == 20 and heartIt.availableHere == 160 and heartIt.status == "ready",
		"Regress 3a: Bank-only Mailbox open promotes Heart of the Wild Bank->Mail (availableHere=160)")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	-- Alt source with known alt sender + 'Auction ...' subject promotes Alt->Mail with mailFromAlt=true
	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 20, ahUnitPrice = 100 },
	}, {
		title = "Alt Subject Guard Test",
		ownershipProvider = function(id)
			if id == 8140 then
				return { bags = 0, bank = 0, mail = 0, alts = { { name = "The Endboss", location = "Bank", qty = 20 } } }
			end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	check(of.GetState().stages.collect.items[1].source == "alt", "Regress 3b: Precondition starts in Alt")
	mockInbox = {
		{ sender = "The Endboss", subject = "Auction mats from bank", cod = 0, hasItem = 1, attach = { [1] = { name = "Heart of the Wild", itemID = 8140, count = 20 } } },
	}
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	local altPromoIt = of.GetState().stages.collect.items[1]
	check(altPromoIt.source == "mail" and altPromoIt.mailFromAlt == true and altPromoIt.remaining == 20,
		"Regress 3b: Known alt sender promotes Alt->Mail with mailFromAlt=true despite 'Auction' subject")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	-- (4) StopCollectAll('done') honest outcomes (positive vs warning overflow) + altCount pending guard
	resetContainers()
	MerchantMasterDB.chars["Orin Vale-Forever"].bank = {}
	MerchantMasterDB.chars["Orin Vale-Forever"].mail = { ["Heart of the Wild"] = 10 }
	app.ownershipRev = (app.ownershipRev or 0) + 1
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 10, ahUnitPrice = 100 },
	}, {
		title = "StopCollectAll Outcomes",
		ownershipProvider = function(id)
			if id == 8140 then return { bags = 0, bank = 0, mail = 10, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	mockInbox = {
		{ sender = "AH", subject = "Won Heart", cod = 0, hasItem = 1, attach = { [1] = { name = "Heart of the Wild", itemID = 8140, count = 6 } } },
	}
	for i = 2, 50 do
		mockInbox[i] = { sender = "Other", subject = "Other", cod = 0, hasItem = 0 }
	end
	mockInboxTotal = 54 -- 4 behind 50-mail cap
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	scheduledTimers = {}
	of.CollectAllAtCurrentSource()
	of.OnBagUpdateDelayed()
	advanceTimers(0.2)
	check(of.GetState().noticeKind == "warning" and (of.GetState().notice or ""):find("4 more mail", 1, true) ~= nil,
		"Regress 4a: Partial Mail Collect All + 50-mail cap emits honest warning banner (not green)")
	mockInboxTotal = nil
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	-- Partial pending without 50-mail cap overflow -> info pending notice; full Bank completion -> positive notice
	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 10, ahUnitPrice = 100 },
	}, {
		title = "StopCollectAll Info Outcome",
		ownershipProvider = function(id)
			if id == 8140 then return { bags = 0, bank = 0, mail = 10, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	mockInbox = {
		{ sender = "AH", subject = "Won Heart", cod = 0, hasItem = 1, attach = { [1] = { name = "Heart of the Wild", itemID = 8140, count = 6 } } },
	}
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	scheduledTimers = {}
	of.CollectAllAtCurrentSource()
	of.OnBagUpdateDelayed()
	advanceTimers(0.2)
	check(of.GetState().noticeKind == "info" and (of.GetState().notice or ""):find("still pending", 1, true) ~= nil,
		"Regress 4b: Partial Mail Collect All without overflow emits honest info pending banner")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 4, ahUnitPrice = 100 },
	}, {
		title = "StopCollectAll Positive Outcome",
		ownershipProvider = function(id)
			if id == 8140 then return { bags = 0, bank = 4, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	setSlot(-1, 1, 8140, 4, false)
	app.atBank = true
	bf:Show()
	of.OnBankShow()
	scheduledTimers = {}
	of.CollectAllAtCurrentSource()
	of.OnBagUpdateDelayed()
	advanceTimers(0.2)
	check(of.GetState().noticeKind == "positive" and of.GetState().notice == "Collected all needed items from Bank!",
		"Regress 4c: Complete Bank Collect All emits positive completion banner")
	bf:Hide()
	app.atBank = false
	of.OnBankClosed()

	-- Pending Alt item blocks false 'All owned items collected!' notice
	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Alt Dedup Silk", itemID = 79110, qty = 0, ownedUsed = 5, ahUnitPrice = 100 },
	}, {
		title = "Pending Alt Notice Guard",
		ownershipProvider = function(id)
			if id == 79110 then
				return { bags = 0, bank = 0, mail = 2, alts = { { name = "The Endboss", location = "Bank", qty = 3 } } }
			end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	mockInbox = {
		{ sender = "The Endboss", subject = "Silk", cod = 0, hasItem = 1, attach = { [1] = { name = "Alt Dedup Silk", itemID = 79110, count = 2 } } },
	}
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	local okTake2 = of.CollectFromMail(1)
	check(okTake2 == true, "Regress 4d: Mail portion collected")
	of.OnBagUpdateDelayed()
	local altStats = of.GetStageStats("collect")
	check(altStats.complete == false and altStats.altCount == 1
		and of.GetState().notice ~= "All owned items collected!",
		"Regress 4d: Pending Alt item prevents false 'All owned items collected!' notice")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	-- (5) MarkBought -> Collect Mail (_createdByAH, purchasedFromAH), GetAllDestinations exclusion, AH inTransitMail settle
	resetContainers()
	if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.db then
		ns.Analytics.Store.db.inTransitMail = {}
	end
	MerchantMasterDB.chars["Orin Vale-Forever"].mail = {}
	app.ownershipRev = (app.ownershipRev or 0) + 1
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "r5", name = "Dest Potion", itemID = 79901, qty = 1, sourceKind = "craft_order", sourceLabel = "Craft Order" },
		{ indent = 1, mainGroupKey = "r5", name = "Reg Snapper", itemID = 79104, qty = 4, ahUnitPrice = 50, categoryName = "Dest Potion", sourceKind = "craft_order", sourceLabel = "Craft Order" },
	}, {
		title = "AH MarkBought Lifecycle",
		ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end,
	})
	cb.MarkBought(1)
	local ahMailRow = nil
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 79104 and it.source == "mail" then ahMailRow = it end
	end
	local destList = of.GetAllDestinations()
	local ahTransitFound = 0
	if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.db then
		for _, e in ipairs(ns.Analytics.Store.db.inTransitMail or {}) do
			if e and e.fromChar == "Auction House" and e.items and e.items[79104] then
				ahTransitFound = ahTransitFound + (e.items[79104] or 0)
			end
		end
	end
	local bdBeforeMail = app.getItemOwnershipBreakdown(79104, "Reg Snapper")
	check(ahMailRow ~= nil and ahMailRow.purchasedFromAH == true and ahMailRow._createdByAH == true and ahMailRow.remaining == 4,
		"Regress 5: MarkBought queues Collect Mail item with purchasedFromAH & _createdByAH flags")
	check(#destList == 1 and destList[1].totalItems == 2 and destList[1].boughtItems == 1,
		"Regress 5: _createdByAH dynamic mail entry is excluded from GetAllDestinations counts (2 not 3)")
	check(ahTransitFound == 4 and (bdBeforeMail.inTransit or 0) == 0,
		"Regress 5: AH purchase records inTransitMail without double-counting active OrderFlow purchase in owned breakdown")
	of.MarkCollected(1)
	local ahTransitAfter = 0
	if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.db then
		for _, e in ipairs(ns.Analytics.Store.db.inTransitMail or {}) do
			if e and e.fromChar == "Auction House" and e.items and e.items[79104] then
				ahTransitAfter = ahTransitAfter + (e.items[79104] or 0)
			end
		end
	end
	check(ahTransitAfter == 0, "Regress 5: Collecting AH Mail settles Auction House inTransitMail to 0")

	-- (6) Locked Bank slot exclusion
	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Locked Crystal", itemID = 79105, qty = 0, ownedUsed = 10, ahUnitPrice = 100 },
	}, {
		title = "Locked Bank Slot Test",
		ownershipProvider = function(id)
			if id == 79105 then return { bags = 0, bank = 10, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	setSlot(-1, 1, 79105, 10, true)
	app.atBank = true
	bf:Show()
	of.OnBankShow()
	check(of.GetState().stages.collect.items[1].availableHere == 0 and of.GetCollectAllSummary().itemCount == 0,
		"Regress 6: Locked Bank slot is excluded from availableHere and CollectAllSummary")
	setSlot(-1, 1, 79105, 10, false)
	of.ScanOpenBank()
	check(of.GetState().stages.collect.items[1].availableHere == 10 and of.GetCollectAllSummary().itemCount == 1,
		"Regress 6: Unlocked Bank slot becomes availableHere=10 on ScanOpenBank")
	bf:Hide()
	app.atBank = false
	of.OnBankClosed()

	-- (7) Post-MAIL_CLOSED _recentCloseGrace + cached char.mail / mailboxItems decrement
	resetContainers()
	app.char.mail = { ["Quick Mail Moss"] = 5 }
	app.mailboxItems = { [79106] = 5 }
	app.ownershipRev = (app.ownershipRev or 0) + 1
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Quick Mail Moss", itemID = 79106, qty = 0, ownedUsed = 5, ahUnitPrice = 100 },
	}, {
		title = "Quick Close Grace Test",
		ownershipProvider = function(id)
			if id == 79106 then return { bags = 0, bank = 0, mail = 5, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	mockInbox = {
		{ sender = "AH", subject = "Won Moss", cod = 0, hasItem = 1, attach = { [1] = { name = "Quick Mail Moss", itemID = 79106, count = 5 } } },
	}
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	-- Simulate TakeInboxItem where bag delta arrives right AFTER MAIL_CLOSED
	local origTakeTmp = _G.TakeInboxItem
	_G.TakeInboxItem = function() end
	of.CollectFromMail(1)
	_G.TakeInboxItem = origTakeTmp
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()
	local cSt7 = of.GetState().stages.collect
	check(cSt7.pendingTake == nil and cSt7._recentCloseGrace ~= nil and cSt7._recentCloseGrace.hadPendingTake == true,
		"Regress 7: OnMailClosed clears pendingTake=nil while arming _recentCloseGrace")
	mockNow = mockNow + 0.5
	setSlot(0, 1, 79106, 5, false)
	of.OnBagUpdateDelayed()
	check(cSt7.items[1].status == "done" and (app.char.mail["Quick Mail Moss"] or 0) == 0
		and (app.mailboxItems[79106] or 0) == 0,
		"Regress 7: Late BAG_UPDATE_DELAYED within 3s grace completes Mail item and decrements cached char.mail & mailboxItems")

	-- (8) Inventory.ScanMailbox slot-1-empty + COD skip + RETRIEVING_DATA abort + alts() GUID dedup
	if ns.Analytics and ns.Analytics.Inventory and ns.Analytics.Inventory.ScanMailbox and ns.Analytics.Store then
		local invMod = ns.Analytics.Inventory
		local storeMod = ns.Analytics.Store
		local charK, econK = storeMod.CurrentCharAndEcon and storeMod.CurrentCharAndEcon()
		if charK then
			mockInbox = {
				{ sender = "Friend", subject = "Looted Slot 1", cod = 0, hasItem = 1, attach = { [2] = { name = "SlotTwo Bar", itemID = 79107, count = 8 } } },
				{ sender = "Scam", subject = "COD Trap", cod = 50000, hasItem = 1, attach = { [1] = { name = "COD Scam Pearl", itemID = 79108, count = 10 } } },
				{ sender = "Banker", subject = "Ink", cod = 0, hasItem = 1, attach = { [1] = { name = "Safe Ink", itemID = 79109, count = 4 } } },
			}
			local snapMail = invMod.ScanMailbox()
			check(snapMail ~= nil and snapMail.mail and snapMail.mail[79107] == 8 and (snapMail.mail[79108] or 0) == 0 and snapMail.mail[79109] == 4,
				"Regress 8a: Inventory.ScanMailbox counts attachment slot 2 when slot 1 is nil and skips COD mail")
			mockInbox[3].subject = _G.RETRIEVING_DATA
			mockInbox[3].attach[1] = { name = _G.RETRIEVING_DATA, itemID = nil, count = 4 }
			local nilSnap = invMod.ScanMailbox()
			check(nilSnap == nil and snapMail.mail[79107] == 8 and (invMod.GetItemBreakdown(79107).mail or 0) == 8,
				"Regress 8b: Uncached RETRIEVING_DATA attachment (name=RETRIEVING_DATA, itemID=nil) aborts Inventory.ScanMailbox with nil without corrupting prior snapshot")
			mockInbox[3].money = 100
			mockInbox[3].hasItem = 0
			mockInbox[3].attach = {}
			check(invMod.ScanMailbox() == nil and snapMail.mail[79107] == 8,
				"Regress 8b-cash: Cash-only RETRIEVING_DATA (money=100, hasItem=0) aborts Inventory.ScanMailbox with nil")
			local prevAttachMax8b = _G.ATTACHMENTS_MAX_RECEIVE
			_G.ATTACHMENTS_MAX_RECEIVE = 16
			local att16 = {}
			for s = 1, 16 do
				att16[s] = { name = "Safe Ink", itemID = 79109, count = 20, isBound = false }
			end
			mockInbox[3] = { sender = "Auction House", subject = _G.RETRIEVING_DATA, money = 0, cod = 0, hasItem = 16, attach = att16 }
			local snapForever = invMod.ScanMailbox()
			local ownForever = app.readMailboxOwnership(true, false)
			of.ClearSavedState()
			of.LoadFromShoppingRows({
				{ name = "Safe Ink", itemID = 79109, qty = 0, ownedUsed = 320, ahUnitPrice = 100 },
			}, {
				title = "Forever 16-Slot Retrieving Scan",
				ownershipProvider = function(id)
					if id == 79109 then return { bags = 0, bank = 0, mail = 320, alts = {} } end
					return { bags = 0, bank = 0, mail = 0, alts = {} }
				end,
			})
			of.SetActiveStage("collect")
			app.atMailbox = true
			mf:Show()
			of.OnMailShow()
			of.ScanOpenMailbox()
			local safeRow8b = of.GetState().stages.collect.items[1]
			check(snapForever ~= nil and snapForever.mail[79109] == 320 and snapForever.mail[79107] == 8
				and ownForever ~= nil and ownForever.items[79109] == 320 and ownForever.items[79107] == 8
				and safeRow8b ~= nil and safeRow8b.availableHere == 320,
				"Regress 8b-forever: WoW Forever 1.60.1 subject=RETRIEVING_DATA (cod=0, money=0, ATTACHMENTS_MAX_RECEIVE=16, 16/16 loaded) succeeds across Inventory.ScanMailbox, readMailboxOwnership, and OrderFlow.ScanOpenMailbox")
			mf:Hide()
			app.atMailbox = false
			of.OnMailClosed()
			_G.ATTACHMENTS_MAX_RECEIVE = prevAttachMax8b
		end
	end
	MerchantMasterDB.chars = {
		["ThirdChar-Forever"] = {
			name = "Third Char", firstName = "Third", guid = "Player-99-0003",
			realm = "Forever", faction = "Horde", economy = "EU|Horde|Forever|sc",
			bags = {}, bank = {}, mail = {}, updatedAt = 100,
		},
		["Endboss-Forever"] = {
			name = "Endboss", guid = "Player-99-DEDUP",
			realm = "Forever", faction = "Horde", economy = "EU|Horde|Forever|sc",
			bags = {}, bank = { ["Alt Dedup Silk"] = 20 }, mail = {}, updatedAt = 100,
		},
		["Endboss Forever-Forever"] = {
			name = "Endboss Forever", firstName = "Endboss", guid = "Player-99-DEDUP",
			realm = "Forever", faction = "Horde", economy = "EU|Horde|Forever|sc",
			bags = {}, bank = { ["Alt Dedup Silk"] = 20 }, mail = {}, updatedAt = 200,
		},
	}
	switchChar("ThirdChar-Forever", MerchantMasterDB.chars["ThirdChar-Forever"], "Third")
	local bdDedup = app.getItemOwnershipBreakdown(79110, "Alt Dedup Silk")
	local altSum = 0
	for _, ae in ipairs(bdDedup.alts or {}) do altSum = altSum + (ae.qty or 0) end
	check(altSum == 20, "Regress 8c: alts() GUID dedup counts shared-GUID Endboss once (20, not 40)")

	-- (9) Partial-craft resize conservation (never double-credits consumed crafts or falsifies unbought/uncollected rows)
	resetContainers()
	MerchantMasterDB.chars["ThirdChar-Forever"].bank = { ["Partial Bank Dust"] = 5 }
	app.ownershipRev = (app.ownershipRev or 0) + 1
	of.ClearSavedState()
	local r9RowsA = {
		{ isMainRow = true, mainGroupKey = "p9", name = "Resized Elix", itemID = 79909, spellID = 99909, prof = "alchemy", qty = 5, sourceKind = "craft_order", sourceLabel = "Craft Order",
			reagents = { { itemID = 79111, qty = 2 }, { itemID = 79112, qty = 1 }, { itemID = 79113, qty = 1 } } },
		{ indent = 1, mainGroupKey = "p9", name = "Partial AH Bloom", itemID = 79111, qty = 10, ahUnitPrice = 100, categoryName = "Resized Elix" },
		{ indent = 1, mainGroupKey = "p9", name = "Partial Vendor Vial", itemID = 79112, qty = 5, isVendor = true, vendorUnitPrice = 10, categoryName = "Resized Elix" },
		{ indent = 1, mainGroupKey = "p9", name = "Partial Bank Dust", itemID = 79113, qty = 0, ownedUsed = 5, categoryName = "Resized Elix" },
	}
	local prov9 = function(id)
		if id == 79113 then return { bags = 0, bank = 5, mail = 0, alts = {} } end
		return { bags = countBag(id), bank = 0, mail = 0, alts = {} }
	end
	of.LoadFromShoppingRows(r9RowsA, { title = "Resize A", ownershipProvider = prov9 })
	-- Bought all 10 AH Bloom, bought all 5 Vendor Vial, withdrew 5 Bank Dust, crafted 2 of 5 (consumed 4 AH, 2 Vial, 2 Dust; unconsumed in bags: 6 AH, 3 Vial, 3 Dust)
	cb.MarkBought(1)
	local ven9 = of.GetState().stages.vendor.items[1]
	ven9.bought, ven9.remaining, ven9.status = 5, 0, "done"
	setSlot(0, 1, 79111, 6, false)
	setSlot(0, 2, 79112, 3, false)
	setSlot(0, 3, 79113, 3, false)
	local crT9 = of.GetState().stages.craft.tasks[1]
	crT9.completedCrafts, crT9.remainingCrafts = 2, 3
	-- Resize order from 5 -> 7 (+2 crafts total => net remaining crafts = 5, needing 4 more AH Bloom, 2 more Vendor Vial, 2 more Bank Dust; Bank still has 5? no, suppose 3 uncollected in bags, 2 new need in AH or remaining bank)
	local r9RowsB = {
		{ isMainRow = true, mainGroupKey = "p9", name = "Resized Elix", itemID = 79909, spellID = 99909, prof = "alchemy", qty = 5, _origOrderQty = 7, _completedCraftsDeducted = 2, sourceKind = "craft_order", sourceLabel = "Craft Order",
			reagents = { { itemID = 79111, qty = 2 }, { itemID = 79112, qty = 1 }, { itemID = 79113, qty = 1 } } },
		{ indent = 1, mainGroupKey = "p9", name = "Partial AH Bloom", itemID = 79111, qty = 4, ownedUsed = 6, ahUnitPrice = 100, categoryName = "Resized Elix" },
		{ indent = 1, mainGroupKey = "p9", name = "Partial Vendor Vial", itemID = 79112, qty = 2, ownedUsed = 3, isVendor = true, vendorUnitPrice = 10, categoryName = "Resized Elix" },
		{ indent = 1, mainGroupKey = "p9", name = "Partial Bank Dust", itemID = 79113, qty = 0, ownedUsed = 5, categoryName = "Resized Elix" },
	}
	r9RowsB._deductedReagentsTotal = { [79111] = 4, [79112] = 2, [79113] = 2 }
	-- Put 3 AH in bags (say bags consumed), suppose bags have 0 unbought; live check: AH bought was 10, minus 4 consumed & any bags growth -> wait: row qty=4 already reflects live bags, old AH bought (10) - accounted(4 + mailCollected(0)) = 6? Wait: if live row says qty=4 more needed when AH row was preserved... let's verify exact conservation!
	MerchantMasterDB.chars["ThirdChar-Forever"].bank = { ["Partial Bank Dust"] = 2 }
	of.LoadFromShoppingRows(r9RowsB, {
		title = "Resize B",
		preserveProgress = true,
		deductOwned = true,
		ownershipProvider = function(id)
			if id == 79113 then return { bags = 3, bank = 2, mail = 0, alts = {} } end
			return { bags = countBag(id), bank = 0, mail = 0, alts = {} }
		end,
	})
	local ah9After = of.GetState().stages.ah.items[1]
	local ven9After = of.GetState().stages.vendor.items[1]
	local bankDustRem = 0
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 79113 and it.source == "bank" then bankDustRem = bankDustRem + (it.remaining or 0) end
	end
	check(ah9After ~= nil and ah9After.remaining == 4 and ah9After.status ~= "done",
		"Regress 9: Resized AH row keeps unbought qty 4 pending cleanly")
	check(ven9After ~= nil and ven9After.remaining == 2 and ven9After.status ~= "done",
		"Regress 9: Resized Vendor row keeps unbought qty 2 pending instead of falsely copying prior bought=5")
	check(bankDustRem == 2,
		"Regress 9: Resized Bank Collect row keeps uncollected Bank Dust remaining=2 instead of falsely copying prior done")

	-- (10) Finding #1: ReceiveTransitMail alias cleanup clears single-word Forever alias inTransitMail
	if ns.Analytics and ns.Analytics.Inventory and ns.Analytics.Store and ns.Analytics.Store.db then
		local invMod = ns.Analytics.Inventory
		local storeDb = ns.Analytics.Store.db
		storeDb.inTransitMail = {}
		storeDb.inventory = {
			["Normal-Horde-Forever-Orin Vale"] = { econ = "Normal-Horde", bags = {}, bank = {}, mail = {} },
		}
		local nowEpoch = _G.time()
		invMod.RecordInTransitMail("Normal-Horde-Forever-Orin", { { itemID = 4304, qty = 25 } }, 0, nowEpoch, "Normal-Horde-Forever-The Endboss", "Normal-Horde")
		local bdAliasBefore = invMod.GetItemBreakdown(4304)
		invMod.ReceiveTransitMail("Normal-Horde-Forever-Orin Vale", {}, { fullScan = true, snapshotAt = nowEpoch + 10 })
		local bdAliasAfter = invMod.GetItemBreakdown(4304)
		check((bdAliasBefore.inTransit or 0) == 25 and (bdAliasAfter.inTransit or 0) == 0,
			"Regress 10: ReceiveTransitMail clears single-word alias inTransitMail cleanly (no shadow upvalue bug)")
	end

	-- (11) Finding #2: Sub-craft completedCrafts + leaf subDeductedTotal conservation on resize
	resetContainers()
	of.ClearSavedState()
	local r11RowsA = {
		{ isMainRow = true, mainGroupKey = "m11", name = "Main Tonic", itemID = 79911, spellID = 99911, prof = "alchemy", qty = 10, sourceKind = "craft_order", sourceLabel = "Craft Order",
			reagents = { { itemID = 79109, qty = 1 } } },
		{ indent = 1, mainGroupKey = "m11", isSubBranchRoot = true, subGroupKey = "s11", name = "Sub Vial", itemID = 79109, spellID = 99910, prof = "alchemy", craftProf = "alchemy", qty = 10, makeMyself = true, categoryName = "Main Tonic",
			reagents = { { itemID = 79112, qty = 1 } } },
		{ indent = 2, isSubRow = true, mainGroupKey = "m11", subGroupKey = "s11", parentSubName = "Sub Vial", name = "Partial Vendor Vial", itemID = 79112, qty = 10, isVendor = true, vendorUnitPrice = 10, categoryName = "Main Tonic" },
	}
	of.LoadFromShoppingRows(r11RowsA, { title = "Subcraft Resize A", ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
	local v11 = of.GetState().stages.vendor.items[1]
	v11.bought, v11.remaining, v11.status = 10, 0, "done"
	for _, t in ipairs(of.GetState().stages.craft.tasks) do
		t.completedCrafts = 5
		t.remainingCrafts = 5
	end
	setSlot(0, 1, 79112, 5, false) -- 5 left in bags, 5 already crafted into 5 Sub Vials and consumed
	local r11RowsB = {
		{ isMainRow = true, mainGroupKey = "m11", name = "Main Tonic", itemID = 79911, spellID = 99911, prof = "alchemy", qty = 9, _origOrderQty = 14, _completedCraftsDeducted = 5, sourceKind = "craft_order", sourceLabel = "Craft Order",
			reagents = { { itemID = 79109, qty = 1 } } },
		{ indent = 1, mainGroupKey = "m11", isSubBranchRoot = true, subGroupKey = "s11", name = "Sub Vial", itemID = 79109, spellID = 99910, prof = "alchemy", craftProf = "alchemy", qty = 9, makeMyself = true, categoryName = "Main Tonic",
			reagents = { { itemID = 79112, qty = 1 } } },
		{ indent = 2, isSubRow = true, mainGroupKey = "m11", subGroupKey = "s11", parentSubName = "Sub Vial", name = "Partial Vendor Vial", itemID = 79112, qty = 4, ownedUsed = 5, isVendor = true, vendorUnitPrice = 10, categoryName = "Main Tonic" },
	}
	r11RowsB._deductedReagentsTotal = { [79109] = 5, [79112] = 5 }
	of.LoadFromShoppingRows(r11RowsB, {
		title = "Subcraft Resize B",
		preserveProgress = true,
		deductOwned = true,
		ownershipProvider = function(id) return { bags = countBag(id), bank = 0, mail = 0, alts = {} } end,
	})
	local subTask11 = nil
	for _, t in ipairs(of.GetState().stages.craft.tasks) do
		if t.isSubCraft then subTask11 = t end
	end
	local v11After = of.GetState().stages.vendor.items[1]
	check(subTask11 and subTask11.neededCrafts == 14 and subTask11.completedCrafts == 5 and subTask11.remainingCrafts == 9,
		"Regress 11: Resized sub-craft restores consumed crafts cleanly (remaining=9, not double-subtracted to 4)")
	check(v11After and v11After.remaining == 4 and v11After.status ~= "done",
		"Regress 11: Resized leaf Vendor mat behind sub-craft keeps 4 remaining pending cleanly")

	-- (12) Finding #3: Pre-existing owned Mail (10) + AH buy (50) preserves S3.5 merge, GetAllDestinations units, ah.bought, and Refresh _createdByAH
	resetContainers()
	MerchantMasterDB.chars["ThirdChar-Forever"].mail = { ["Reg Snapper"] = 10 }
	app.ownershipRev = (app.ownershipRev or 0) + 1
	of.ClearSavedState()
	local r12Rows = {
		{ isMainRow = true, mainGroupKey = "m12", name = "Snapper Dish", itemID = 79912, qty = 1, sourceKind = "craft_order", sourceLabel = "Craft Order" },
		{ indent = 1, mainGroupKey = "m12", name = "Reg Snapper", itemID = 79104, qty = 50, ownedUsed = 10, ahUnitPrice = 50, categoryName = "Snapper Dish", sourceKind = "craft_order", sourceLabel = "Craft Order" },
	}
	of.LoadFromShoppingRows(r12Rows, {
		title = "Merged Owned + AH Mail",
		ownershipProvider = function(id)
			if id == 79104 then return { bags = 0, bank = 0, mail = 10, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	cb.MarkBought(1)
	local mRow12 = nil
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 79104 and it.source == "mail" then mRow12 = it end
	end
	local dest12 = of.GetAllDestinations()
	check(mRow12 and mRow12.needed == 60 and mRow12._ahAddedQty == 50 and mRow12._createdByAH == nil,
		"Regress 12a: Merged owned (10) + AH (50) mail row preserves needed=60 and tracks _ahAddedQty=50")
	check(#dest12 == 1 and dest12[1].totalItems == 3 and dest12[1].totalUnits == 61,
		"Regress 12b: GetAllDestinations caps merged Mail provenance at owned portion (50+10+1=61, not 111)")
	of.LoadFromShoppingRows(r12Rows, {
		title = "Merged Owned + AH Mail Sync",
		preserveProgress = true,
		deductOwned = true,
		ownershipProvider = function(id)
			if id == 79104 then return { bags = 0, bank = 0, mail = 10, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	check(of.GetState().stages.ah.items[1].bought == 50 and of.GetState().stages.ah.items[1].remaining == 0,
		"Regress 12c: preserveProgress reload keeps ah.bought=50 intact alongside 10 pre-owned mail")

	-- Pure _createdByAH survives RefreshCollectForCurrentChar
	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ isMainRow = true, mainGroupKey = "m12b", name = "Pure AH Potion", itemID = 79913, qty = 1, sourceKind = "craft_order", sourceLabel = "Craft Order" },
		{ indent = 1, mainGroupKey = "m12b", name = "Reg Snapper", itemID = 79104, qty = 4, ahUnitPrice = 50, categoryName = "Pure AH Potion", sourceKind = "craft_order", sourceLabel = "Craft Order" },
	}, { title = "Pure AH Refresh", ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
	cb.MarkBought(1)
	of.RefreshCollectForCurrentChar({ silent = true, ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
	local dest12p = of.GetAllDestinations()
	local r12Pure = of.GetState().stages.collect.items[1]
	check(r12Pure and r12Pure._createdByAH == true and #dest12p == 1 and dest12p[1].totalItems == 2,
		"Regress 12d: RefreshCollectForCurrentChar preserves _createdByAH=true and GetAllDestinations excludes dynamic AH mail")

	-- (13) Finding #4: RETRIEVING_DATA during RefreshCollectForCurrentChar never wipes cached app.char.mail
	resetContainers()
	app.char.mail = { ["Refresh Herb"] = 100 }
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Refresh Herb", itemID = 79101, qty = 0, ownedUsed = 100, ahUnitPrice = 100 },
	}, {
		title = "RETRIEVING_DATA Guard",
		ownershipProvider = function(id)
			if id == 79101 then return { bags = 0, bank = 0, mail = 100, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	mockInbox = {
		{ sender = "AH", subject = _G.RETRIEVING_DATA, cod = 0, hasItem = 1, attach = { [1] = { name = _G.RETRIEVING_DATA, itemID = nil, count = 1 } } },
	}
	app.atMailbox = true
	mf:Show()
	of.RefreshCollectForCurrentChar()
	check(app.char.mail["Refresh Herb"] == 100,
		"Regress 13: RETRIEVING_DATA inbox during Refresh preserves cached app.char.mail (no wipe to 0)")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	-- (14) Finding #5: preserveProgress=true with opts.deductOwned=false honors opts even if DB default is true
	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Reg Snapper", itemID = 79104, qty = 100, ahUnitPrice = 50 },
	}, { title = "DeductOwned False Test", ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
	local origSearch14 = app.searchAH
	app.searchAH = function() return true end
	if _G.AuctionHouseFrame and _G.AuctionHouseFrame.Show then _G.AuctionHouseFrame:Show() end
	app.enterOrderFlowMode("ah")
	cb.OnCommodityPurchaseConfirmed(79104, 40)
	ns.MarketScan.HandleEvent("COMMODITY_PURCHASE_SUCCEEDED")
	if _G.AuctionHouseFrame and _G.AuctionHouseFrame.Hide then _G.AuctionHouseFrame:Hide() end
	app.searchAH = origSearch14
	local st14Pre = of.GetState().stages.ah.items[1]
	check(st14Pre and st14Pre.bought == 40,
		"Regress 14 precheck: bought=40, got " .. tostring(st14Pre and st14Pre.bought) .. ", col=" .. tostring(#(of.GetState().stages.collect.items)))
	of.MarkCollected(1)
	setSlot(0, 1, 79104, 40, false)
	of.LoadFromShoppingRows({
		{ name = "Reg Snapper", itemID = 79104, qty = 100, ahUnitPrice = 50 },
	}, {
		title = "DeductOwned False Sync",
		preserveProgress = true,
		deductOwned = false,
		ownershipProvider = function() return { bags = 40, bank = 0, mail = 0, alts = {} } end,
	})
	local st14After = of.GetState().stages.ah.items[1]
	check(st14After.bought == 40 and st14After.remaining == 60,
		"Regress 14: preserveProgress with opts.deductOwned=false keeps bought=40, remaining=60; got b=" .. tostring(st14After.bought) .. ", r=" .. tostring(st14After.remaining))
	if app.exitAHBuyingMode then app.exitAHBuyingMode(false) end

	-- (15) Finding #6: Over-stack MAIL_CLOSED grace decrements full stack (20->0) & completeSendMail updates cachedBagCounts + ownershipRev
	resetContainers()
	app.char.mail = { ["Quick Mail Moss"] = 20 }
	app.mailboxItems = { [79106] = 20 }
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Quick Mail Moss", itemID = 79106, qty = 0, ownedUsed = 5, ahUnitPrice = 100 },
	}, {
		title = "Over-Stack Grace Test",
		ownershipProvider = function(id)
			if id == 79106 then return { bags = 0, bank = 0, mail = 20, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	mockInbox = {
		{ sender = "AH", subject = "Stack 20", cod = 0, hasItem = 1, attach = { [1] = { name = "Quick Mail Moss", itemID = 79106, count = 20 } } },
	}
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	local origTake15 = _G.TakeInboxItem
	_G.TakeInboxItem = function() end
	of.CollectFromMail(1)
	_G.TakeInboxItem = origTake15
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()
	mockNow = mockNow + 0.4
	setSlot(0, 1, 79106, 20, false)
	of.OnBagUpdateDelayed()
	check((app.char.mail["Quick Mail Moss"] or 0) == 0 and (app.mailboxItems[79106] or 0) == 0,
		"Regress 15a: Over-stack MAIL_CLOSED grace decrements cached char.mail by full attachment stack (20->0, not 15)")

	if ns.Analytics and ns.Analytics.Capture and ns.Analytics.Capture._StageSendMail then
		local origGetSendMailItem = _G.GetSendMailItem
		local origGetSendMailItemLink = _G.GetSendMailItemLink
		local origGetSendMailMoney = _G.GetSendMailMoney
		local origGetSendMailCOD = _G.GetSendMailCOD
		local origGetSendMailPrice = _G.GetSendMailPrice
		if ns.Analytics.Store and ns.Analytics.Store.CurrentCharAndEcon then
			local curK, curE = ns.Analytics.Store.CurrentCharAndEcon()
			local revBefore = app.ownershipRev or 0
			app.charKey = curK
			app.char = { name = "Third Char", realm = "Forever", faction = "Horde", economy = curE, bags = { ["Safe Ink"] = 10 }, mail = {}, bank = {} }
			app.cachedBagCounts = { ["Safe Ink"] = 10 }
			app.cachedBagCountsByID = { [79109] = 10 }
			app._cachedOwnedCounts = { ["Safe Ink"] = 10 }
			MerchantMasterDB.chars[curK] = app.char
			local recKey15 = tostring(curE or "Normal-Horde") .. "-Forever-Orin Vale"
			MerchantMasterDB.chars[recKey15] = { name = "Orin Vale", realm = "Forever", faction = "Horde", economy = curE, bags = {}, bank = {}, mail = {} }
			_G.GetSendMailItem = function(idx) if idx == 1 then return "Safe Ink", 79109, 134400, 4 end end
			_G.GetSendMailItemLink = function(idx) if idx == 1 then return "|cffffffff|Hitem:79109::::::::60:::::|h[Safe Ink]|h|r" end end
			_G.GetSendMailMoney = function() return 0 end
			_G.GetSendMailCOD = function() return 0 end
			_G.GetSendMailPrice = function() return 0 end
			ns.Analytics.Capture._StageSendMail("Orin Vale")
			ns.Analytics.Capture.OnEvent(nil, "MAIL_SEND_SUCCESS")
			check((app.cachedBagCounts["Safe Ink"] or 0) == 6 and (app.cachedBagCountsByID[79109] or 0) == 6
				and app._cachedOwnedCounts == nil and (app.ownershipRev or 0) > revBefore,
				"Regress 15b: completeSendMail decrements cachedBagCounts & cachedBagCountsByID and bumps ownershipRev")
		end
		_G.GetSendMailItem = origGetSendMailItem
		_G.GetSendMailItemLink = origGetSendMailItemLink
		_G.GetSendMailMoney = origGetSendMailMoney
		_G.GetSendMailCOD = origGetSendMailCOD
		_G.GetSendMailPrice = origGetSendMailPrice
	end

	-- (16) Finding #7e: Partial Bank->Mail split marks residual Bank row 'done' cleanly
	resetContainers()
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 20, ahUnitPrice = 100 },
	}, {
		title = "Partial Bank Split Status",
		ownershipProvider = function(id)
			if id == 8140 then return { bags = 0, bank = 20, mail = 0, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	local origBankIt16 = of.GetState().stages.collect.items[1]
	origBankIt16.collected = 5
	origBankIt16.remaining = 15
	mockInbox = {
		{ sender = "The Endboss", subject = "Heart", cod = 0, hasItem = 1, attach = { [1] = { name = "Heart of the Wild", itemID = 8140, count = 15 } } },
	}
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	local residualBank16, promotedMail16 = nil, nil
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 8140 and it.source == "bank" then residualBank16 = it
		elseif it.itemID == 8140 and it.source == "mail" then promotedMail16 = it end
	end
	check(residualBank16 and residualBank16.needed == 5 and residualBank16.remaining == 0 and residualBank16.status == "done"
		and promotedMail16 and promotedMail16.needed == 15 and promotedMail16.status == "ready",
		"Regress 16: Partial Bank->Mail split marks residual Bank row status='done' (no zombie pending row)")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	-- Cleanup restored state
	of.ClearSavedState()
	resetContainers()
	for id, nm in pairs(itemNames) do
		if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[id] = origNames[id] end
		if ns.ITEM_IDS_BY_NAME then ns.ITEM_IDS_BY_NAME[nm] = origIDs[nm] end
		app.itemIDs[nm] = origIDs[nm]
	end
	MerchantMasterDB.chars = origCharsDB
	MerchantMasterDB.orderFlowState = origOrderFlowState
	MerchantMasterDB.includeMail = origIncludeMail
	MerchantMasterDB.includeBank = origIncludeBank
	MerchantMasterDB.includeAlts = origIncludeAlts
	_G.MerchantMasterLedgerDB = origLedgerDB
	app.charKey = origCharKey
	app.char = origChar
	app.mailboxItems = origMailboxItems
	app.atBank, app.atMail = origAtBank, origAtMail
	_G.C_Container = origCCont
	_G.BankFrame = origBF
	_G.MailFrame = origMailF
	_G.AuctionHouseFrame = origAHF
	_G.GetTime = origGetTime
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	_G.GetInboxNumItems = origGetInboxNum
	_G.GetInboxHeaderInfo = origGetInboxHeader
	_G.GetInboxItem = origGetInboxItem
	_G.GetInboxItemLink = origGetInboxLink
	_G.TakeInboxItem = origTakeInbox
	_G.ATTACHMENTS_MAX_RECEIVE = origAttachMax
	_G.RETRIEVING_DATA = origRetrieving
	ns.MailHelper = origMailHelper
	app.getBagCountByID = origGetBag
	_G.UnitName = origUnitName
	app.cachedBagCounts = nil
	app.cachedBagCountsByID = nil
	app._cachedOwnedCounts = nil
	app._cachedOwnedCountsByID = nil
	app.bagsDirty = true
	app.bagCountsDirty = true
	app.ownershipRev = (app.ownershipRev or 0) + 1
end)()

-- 27. Track D Regression: Partial multi-item mail across ALL 5 mail scanners (5-return & 6-return GetInboxItem)
-- Scenario: Mail originally held Thick Leather + Heart of the Wild; slot 1 (Thick Leather) was looted -> nil,
-- slots 2 & 3 hold Heart of the Wild x20 each (total 40), subject remains stale "Thick Leather (20)",
-- and hasItem is stale/mismatched (2, 1, 3, true).
;(function()
	local of = app.orderFlow
	local origCharKey = app.charKey
	local origChar = app.char
	local origMailboxItems = app.mailboxItems
	local origAtBank, origAtMail = app.atBank, app.atMail
	local origCharsDB = MerchantMasterDB.chars
	local origOrderFlowState = MerchantMasterDB.orderFlowState
	local origIncludeMail = MerchantMasterDB.includeMail
	local origIncludeBank = MerchantMasterDB.includeBank
	local origIncludeAlts = MerchantMasterDB.includeAlts
	local origLedgerDB = _G.MerchantMasterLedgerDB
	local origCCont = _G.C_Container
	local origCItem = _G.C_Item
	local origGetInst = _G.GetItemInfoInstant
	local origMailF = _G.MailFrame
	local origInboxF = _G.InboxFrame
	local origSendF = _G.SendMailFrame
	local origOpenF = _G.OpenMailFrame
	local origGetInboxNum = _G.GetInboxNumItems
	local origGetInboxHeader = _G.GetInboxHeaderInfo
	local origGetInboxInvoice = _G.GetInboxInvoiceInfo
	local origGetInboxItem = _G.GetInboxItem
	local origGetInboxLink = _G.GetInboxItemLink
	local origTakeInbox = _G.TakeInboxItem
	local origAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
	local origRetrieving = _G.RETRIEVING_DATA
	local origGetBag = app.getBagCountByID
	local origUnitName = _G.UnitName
	local origCapReady = ns.Analytics and ns.Analytics.Capture and ns.Analytics.Capture._testReady

	local tracked = { [4304] = "Thick Leather", [8140] = "Heart of the Wild" }
	local origNames, origIDs, origAppIDs = {}, {}, {}
	for id, nm in pairs(tracked) do
		origNames[id] = ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[id]
		origIDs[nm] = ns.ITEM_IDS_BY_NAME and ns.ITEM_IDS_BY_NAME[nm]
		origAppIDs[nm] = app.itemIDs[nm]
		if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[id] = nm end
		if ns.ITEM_IDS_BY_NAME then ns.ITEM_IDS_BY_NAME[nm] = id end
		app.itemIDs[nm] = id
	end

	local bagCont = {}
	local function clearBags()
		bagCont = {}
	end
	local function setBagSlot(slot, itemID, qty)
		if itemID and qty and qty > 0 then
			local nm = tracked[itemID] or ("Item " .. tostring(itemID))
			local lnk = "|cffffffff|Hitem:" .. tostring(itemID) .. "::::::::60:::::|h[" .. nm .. "]|h|r"
			bagCont[slot] = { itemID = itemID, stackCount = qty, isLocked = false, hyperlink = lnk }
		else
			bagCont[slot] = nil
		end
	end
	local function addToBags(itemID, qty)
		for s = 1, 8 do
			if bagCont[s] and bagCont[s].itemID == itemID then
				bagCont[s].stackCount = bagCont[s].stackCount + qty
				return true
			end
		end
		for s = 1, 8 do
			if not bagCont[s] then
				setBagSlot(s, itemID, qty)
				return true
			end
		end
		return false
	end
	local function countInBags(itemID)
		local tot = 0
		for s = 1, 8 do
			if bagCont[s] and bagCont[s].itemID == itemID then tot = tot + (bagCont[s].stackCount or 0) end
		end
		return tot
	end

	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and 8 or 0 end,
		GetContainerItemInfo = function(b, s)
			if b ~= 0 then return nil end
			return bagCont[s]
		end,
		GetContainerItemID = function(b, s)
			if b ~= 0 then return nil end
			return bagCont[s] and bagCont[s].itemID or nil
		end,
		GetContainerNumFreeSlots = function() return 4, 0 end,
	}
	app.getBagCountByID = function(id) return countInBags(id) end

	local function instLookup(spec)
		local id = tonumber(spec) or (type(spec) == "string" and tonumber(spec:match("item:(%d+)")))
		if id == 8140 or spec == "Heart of the Wild" then return 8140, "Trade Goods", "Other", "", 134334, 7, 0 end
		if id == 4304 or spec == "Thick Leather" then return 4304, "Trade Goods", "Leather", "", 134254, 7, 0 end
		return nil
	end
	_G.C_Item = { GetItemInfoInstant = instLookup }
	_G.GetItemInfoInstant = instLookup

	local mf = _G.CreateFrame("Frame")
	mf:Show()
	_G.MailFrame = mf
	_G.InboxFrame = { IsShown = function() return true end }
	_G.SendMailFrame = { IsShown = function() return false end }
	_G.OpenMailFrame = { IsShown = function() return false end }
	_G.ATTACHMENTS_MAX_RECEIVE = 12
	_G.RETRIEVING_DATA = "Retrieving data"

	_G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
	if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.Init then
		ns.Analytics.Store.Init()
	end
	if ns.Analytics and ns.Analytics.Capture then
		ns.Analytics.Capture._testReady = true
	end

	MerchantMasterDB.includeMail = true
	MerchantMasterDB.includeBank = true
	MerchantMasterDB.includeAlts = true
	MerchantMasterDB.chars = {
		["Orin Vale-Forever"] = {
			name = "Orin Vale", firstName = "Orin", guid = "Player-99-0001",
			realm = "Forever", faction = "Horde", economy = "EU|Horde|Forever|sc",
			bags = {}, bank = {}, mail = { ["Thick Leather"] = 20, ["Heart of the Wild"] = 40 }, updatedAt = 100,
		},
	}
	app.charKey = "Orin Vale-Forever"
	app.char = MerchantMasterDB.chars["Orin Vale-Forever"]
	_G.UnitName = function() return "Orin" end

	local modes = {
		{ label = "5-return", sig5 = true, useLink = true, tex = 134334 },
		{ label = "5-return-nolink", sig5 = true, useLink = false, tex = "Interface\\Icons\\INV_Misc_Organ_03" },
		{ label = "6-return", sig5 = false, useLink = true, tex = 134334 },
		{ label = "6-return-nolink", sig5 = false, useLink = false, tex = 134334 },
	}
	local validHasCases = { 2, 1, true }

	for _, mode in ipairs(modes) do
		for _, hasVal in ipairs(validHasCases) do
			clearBags()
			app.char.bags = {}
			app.char.mail = { ["Thick Leather"] = 20, ["Heart of the Wild"] = 40 }
			app.mailboxItems = { [4304] = 20, [8140] = 40 }
			app.bagsDirty = true
			app.bagCountsDirty = true
			app.ownershipRev = (app.ownershipRev or 0) + 1

			local inbox = {
				[1] = {
					sender = "Auction House",
					subject = "Thick Leather (20)",
					cod = 0,
					hasItem = hasVal,
					attach = {
						[1] = nil,
						[2] = { name = "Heart of the Wild", itemID = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
						[3] = { name = "Heart of the Wild", itemID = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
					},
				},
			}
			_G.GetInboxNumItems = function() return #inbox, #inbox end
			_G.GetInboxHeaderInfo = function(idx)
				local m = inbox[idx]
				if not m then return nil end
				return nil, nil, m.sender, m.subject, 0, m.cod or 0, 30, m.hasItem, false, false
			end
			_G.GetInboxInvoiceInfo = function() return nil end
			_G.GetInboxItem = function(mailIdx, attachIdx)
				local m = inbox[mailIdx]
				local a = m and m.attach and m.attach[attachIdx]
				if not a then return nil end
				if mode.sig5 then return a.name, a.tex, a.count, a.quality, a.canUse end
				return a.name, a.itemID, a.tex, a.count, a.quality, a.canUse
			end
			_G.GetInboxItemLink = function(mailIdx, attachIdx)
				if not mode.useLink then return nil end
				local m = inbox[mailIdx]
				local a = m and m.attach and m.attach[attachIdx]
				return a and ("|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
			end
			_G.TakeInboxItem = function(mailIdx, attachIdx)
				local m = inbox[mailIdx]
				local a = m and m.attach and m.attach[attachIdx]
				if a then
					addToBags(a.itemID, a.count)
					m.attach[attachIdx] = nil
				end
			end

			-- 1) app.readMailboxOwnership
			local ownSnap = app.readMailboxOwnership(true, false)
			check(ownSnap ~= nil and ownSnap.items[8140] == 40 and ownSnap.items[4304] == nil
				and ownSnap.names["Heart of the Wild"] == 40 and ownSnap.names["Thick Leather"] == nil,
				"TrackD readMailboxOwnership reports 40x Heart / 0x Leather (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

			-- 2) Capture.ScanMailboxSnapshot
			local capSnap = ns.Analytics.Capture.ScanMailboxSnapshot(true)
			check(capSnap ~= nil and capSnap.items[8140] == 40 and capSnap.items[4304] == nil
				and capSnap.names["Heart of the Wild"] == 40 and capSnap.names["Thick Leather"] == nil,
				"TrackD Capture.ScanMailboxSnapshot reports 40x Heart / 0x Leather (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

			-- 3) Inventory.ScanMailbox
			local invSnap = ns.Analytics.Inventory.ScanMailbox()
			check(invSnap ~= nil and invSnap.mail[8140] == 40 and (invSnap.mail[4304] or 0) == 0,
				"TrackD Inventory.ScanMailbox reports 40x Heart / 0x Leather (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

			-- 4) MailHelper.ScanInboxItems
			local mhGroups = ns.MailHelper.ScanInboxItems()
			check(#mhGroups == 1 and mhGroups[1].itemID == 8140 and mhGroups[1].totalQty == 40 and mhGroups[1].stackCount == 2,
				"TrackD MailHelper.ScanInboxItems reports 40x Heart / 0x Leather (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

			-- 5) OrderFlow.ScanOpenMailbox + OrderFlow.RefreshCollectForCurrentChar
			of.ClearSavedState()
			of.LoadFromShoppingRows({
				{ name = "Thick Leather", itemID = 4304, qty = 0, ownedUsed = 20, ahUnitPrice = 100 },
				{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 40, ahUnitPrice = 200 },
			}, { title = "TrackD Partial Mail" })
			of.SetActiveStage("collect")
			app.atMailbox = true
			mf:Show()
			of.OnMailShow()
			of.ScanOpenMailbox()

			local leatherMailRow, heartRow
			for _, it in ipairs(of.GetState().stages.collect.items) do
				if it.itemID == 4304 and it.source == "mail" then leatherMailRow = it
				elseif it.itemID == 8140 and it.source == "mail" then heartRow = it end
			end
			check(heartRow ~= nil and heartRow.availableHere == 40 and heartRow.status == "ready"
				and leatherMailRow ~= nil and (leatherMailRow.availableHere or 0) == 0,
				"TrackD ScanOpenMailbox sets availableHere=40 for Heart and 0 for Thick Leather mail row (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

			-- Simulate Thick Leather x20 already received in bags before Refresh re-syncs ownership
			setBagSlot(1, 4304, 20)
			app.bagsDirty = true
			app.bagCountsDirty = true
			of.RefreshCollectForCurrentChar()
			check((app.char.mail["Heart of the Wild"] or 0) == 40 and (app.char.mail["Thick Leather"] or 0) == 0
				and (app.mailboxItems[8140] or 0) == 40 and (app.mailboxItems[4304] or 0) == 0,
				"TrackD RefreshCollectForCurrentChar commits 40x Heart and clears stale Thick Leather (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

			local heartMailRow, leatherBagDone = nil, false
			for _, it in ipairs(of.GetState().stages.collect.items) do
				if it.itemID == 8140 and it.source == "mail" then heartMailRow = it end
				if it.itemID == 4304 and it.source == "bags" and it.status == "done" and (it.collected or 0) == 20 then leatherBagDone = true end
			end
			check(leatherBagDone and heartMailRow ~= nil and heartMailRow.remaining == 40
				and heartMailRow.availableHere == 40 and heartMailRow.status == "ready",
				"TrackD RefreshCollectForCurrentChar keeps 40x Heart ready in mail & marks looted Leather in bags (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

			-- Verify CollectFromMail loots sparse slots 3 & 2 cleanly without tripping on nil slot 1
			local ok1 = of.CollectFromMail(1)
			if not ok1 then
				for ci, it in ipairs(of.GetState().stages.collect.items) do
					if it == heartMailRow then ok1 = of.CollectFromMail(ci); break end
				end
			end
			of.OnBagUpdateDelayed()
			local ok2 = false
			for ci, it in ipairs(of.GetState().stages.collect.items) do
				if it == heartMailRow then ok2 = of.CollectFromMail(ci); break end
			end
			of.OnBagUpdateDelayed()
			check(ok1 and ok2 and heartMailRow.collected == 40 and heartMailRow.remaining == 0 and heartMailRow.status == "done"
				and countInBags(8140) == 40,
				"TrackD CollectFromMail loots both remaining Heart slots (20+20=40) cleanly (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")

			mf:Hide()
			app.atMailbox = false
			of.OnMailClosed()
		end

		-- Also verify stale over-reported hasItem=3 (2 loaded slots) across MailHelper, OrderFlow, and readMailboxOwnership fallback
		clearBags()
		app.char.bags = {}
		app.char.mail = { ["Thick Leather"] = 20, ["Heart of the Wild"] = 40 }
		app.mailboxItems = { [4304] = 20, [8140] = 40 }
		local overInbox = {
			[1] = {
				sender = "Auction House",
				subject = "Thick Leather (20)",
				cod = 0,
				hasItem = 3,
				attach = {
					[1] = nil,
					[2] = { name = "Heart of the Wild", itemID = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
					[3] = { name = "Heart of the Wild", itemID = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
				},
			},
		}
		_G.GetInboxNumItems = function() return #overInbox, #overInbox end
		_G.GetInboxHeaderInfo = function(idx)
			local m = overInbox[idx]
			if not m then return nil end
			return nil, nil, m.sender, m.subject, 0, 0, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function() return nil end
		_G.GetInboxItem = function(mailIdx, attachIdx)
			local m = overInbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			if not a then return nil end
			if mode.sig5 then return a.name, a.tex, a.count, a.quality, a.canUse end
			return a.name, a.itemID, a.tex, a.count, a.quality, a.canUse
		end
		_G.GetInboxItemLink = function(mailIdx, attachIdx)
			if not mode.useLink then return nil end
			local m = overInbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			return a and ("|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
		end
		local mhOver = ns.MailHelper.ScanInboxItems()
		check(#mhOver == 1 and mhOver[1].itemID == 8140 and mhOver[1].totalQty == 40,
			"TrackD MailHelper scans 40x Heart even when hasItem=3 over-declares (" .. mode.label .. ")")
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Thick Leather", itemID = 4304, qty = 0, ownedUsed = 20, ahUnitPrice = 100 },
			{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 40, ahUnitPrice = 200 },
		}, { title = "TrackD OverDeclared Scan" })
		of.SetActiveStage("collect")
		app.atMailbox = true
		mf:Show()
		of.OnMailShow()
		of.ScanOpenMailbox()
		local heartOver, leatherOver
		for _, it in ipairs(of.GetState().stages.collect.items) do
			if it.itemID == 8140 then heartOver = it elseif it.itemID == 4304 then leatherOver = it end
		end
		check(heartOver and heartOver.availableHere == 40 and leatherOver and leatherOver.availableHere == 0,
			"TrackD OrderFlow.ScanOpenMailbox finds 40x Heart / 0x Leather even when hasItem=3 (" .. mode.label .. ")")
		check(app.readMailboxOwnership(true, false) == nil and ns.Analytics.Capture.ScanMailboxSnapshot(true) == nil
			and ns.Analytics.Inventory.ScanMailbox() == nil,
			"TrackD ownership snapshots guard unstreamed hasItem=3 with 2 loaded slots (" .. mode.label .. ")")
		mf:Hide()
		app.atMailbox = false
		of.OnMailClosed()
	end

	-- Standalone fallback: when Capture.ScanMailboxSnapshot returns nil (readOnly Accounting), RefreshCollectForCurrentChar uses readMailboxOwnership
	if ns.Analytics and ns.Analytics.Store then
		local origRO = ns.Analytics.Store.readOnly
		ns.Analytics.Store.readOnly = true
		clearBags()
		app.char.bags = {}
		app.char.mail = { ["Thick Leather"] = 20, ["Heart of the Wild"] = 40 }
		app.mailboxItems = { [4304] = 20, [8140] = 40 }
		local standaloneInbox = {
			[1] = {
				sender = "Auction House",
				subject = "Thick Leather (20)",
				cod = 0,
				hasItem = 2,
				attach = {
					[1] = nil,
					[2] = { name = "Heart of the Wild", itemID = 8140, tex = 134334, count = 20, quality = 2, canUse = true },
					[3] = { name = "Heart of the Wild", itemID = 8140, tex = 134334, count = 20, quality = 2, canUse = true },
				},
			},
		}
		_G.GetInboxNumItems = function() return #standaloneInbox, #standaloneInbox end
		_G.GetInboxHeaderInfo = function(idx)
			local m = standaloneInbox[idx]
			if not m then return nil end
			return nil, nil, m.sender, m.subject, 0, 0, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function() return nil end
		_G.GetInboxItem = function(mailIdx, attachIdx)
			local m = standaloneInbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			if not a then return nil end
			return a.name, a.tex, a.count, a.quality, a.canUse
		end
		_G.GetInboxItemLink = function(mailIdx, attachIdx)
			local m = standaloneInbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			return a and ("|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
		end
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 40, ahUnitPrice = 200 },
		}, { title = "TrackD Standalone Fallback" })
		of.SetActiveStage("collect")
		app.atMailbox = true
		mf:Show()
		of.OnMailShow()
		of.RefreshCollectForCurrentChar()
		check((app.char.mail["Heart of the Wild"] or 0) == 40 and (app.char.mail["Thick Leather"] or 0) == 0
			and (app.mailboxItems[8140] or 0) == 40 and (app.mailboxItems[4304] or 0) == 0,
			"TrackD RefreshCollectForCurrentChar readMailboxOwnership fallback commits 40x Heart / 0x Leather (5-return)")
		mf:Hide()
		app.atMailbox = false
		of.OnMailClosed()
		ns.Analytics.Store.readOnly = origRO
	end

	-- Wave 3: 5-return a2==linkID collision, item:0/a2=0 guard, and fail-closed cod==nil/subj==nil/"" across ALL 5 scanners
	do
		clearBags()
		app.char.bags = {}
		app.char.mail = {}
		app.mailboxItems = {}
		local w3Inbox = {
			[1] = {
				sender = "Auction House",
				subject = "Thick Leather (20)",
				cod = 0,
				hasItem = 2,
				attach = {
					[1] = nil,
					[2] = { name = "Heart of the Wild", itemID = 8140, tex = 8140, count = 20, quality = 2, canUse = true },
					[3] = { name = "Heart of the Wild", itemID = 8140, tex = 8140, count = 20, quality = 2, canUse = true },
				},
			},
		}
		_G.GetInboxNumItems = function() return #w3Inbox, #w3Inbox end
		_G.GetInboxHeaderInfo = function(idx)
			local m = w3Inbox[idx]
			if not m then return nil end
			return nil, nil, m.sender, m.subject, 0, m.cod, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function() return nil end
		_G.GetInboxItem = function(mailIdx, attachIdx)
			local m = w3Inbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			if not a then return nil end
			return a.name, a.tex, a.count, a.quality, a.canUse
		end
		_G.GetInboxItemLink = function(mailIdx, attachIdx)
			local m = w3Inbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			return a and ("|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
		end
		local w3Own = app.readMailboxOwnership(true, false)
		local w3Cap = ns.Analytics.Capture.ScanMailboxSnapshot(true)
		local w3Inv = ns.Analytics.Inventory.ScanMailbox()
		local w3Mh = ns.MailHelper.ScanInboxItems()
		check(w3Own and w3Own.items[8140] == 40, "Wave3 readMailboxOwnership 5-return a2==linkID collision gives 40, not 4")
		check(w3Cap and w3Cap.items[8140] == 40, "Wave3 Capture 5-return a2==linkID collision gives 40, not 4")
		check(w3Inv and w3Inv.mail[8140] == 40, "Wave3 Inventory 5-return a2==linkID collision gives 40, not 4")
		check(#w3Mh == 1 and w3Mh[1].totalQty == 40, "Wave3 MailHelper 5-return a2==linkID collision gives 40, not 4")
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 40, ahUnitPrice = 200 },
		}, {
			title = "Wave3 Collision",
			ownershipProvider = function(id)
				if id == 8140 then return { bags = 0, bank = 0, mail = 40, alts = {} } end
				return { bags = 0, bank = 0, mail = 0, alts = {} }
			end,
		})
		of.SetActiveStage("collect")
		app.atMailbox = true
		mf:Show()
		of.OnMailShow()
		of.ScanOpenMailbox()
		local colHeart = of.GetState().stages.collect.items[1]
		check(colHeart and colHeart.availableHere == 40, "Wave3 OrderFlow.ScanOpenMailbox 5-return a2==linkID collision gives 40, not 4")

		-- item:0 + a2=0 guard across all 5 scanners
		w3Inbox[1].subject = "Zero item"
		w3Inbox[1].hasItem = 1
		w3Inbox[1].attach = { [1] = { name = "Mystery", itemID = 0, tex = 134400, count = 5, quality = 1, canUse = true } }
		_G.GetInboxItem = function(mailIdx, attachIdx)
			local m = w3Inbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			if not a then return nil end
			return a.name, 0, a.tex, a.count, a.quality, a.canUse
		end
		check(app.readMailboxOwnership(true, false) == nil, "Wave3 readMailboxOwnership rejects item:0 + a2=0")
		check(ns.Analytics.Capture.ScanMailboxSnapshot(true) == nil, "Wave3 Capture rejects item:0 + a2=0")
		check(ns.Analytics.Inventory.ScanMailbox() == nil, "Wave3 Inventory rejects item:0 + a2=0")
		local w3MhZero = ns.MailHelper.ScanInboxItems()
		check(#w3MhZero == 1 and w3MhZero[1].itemID == nil, "Wave3 MailHelper item:0 + a2=0 normalizes itemID=nil")
		of.ScanOpenMailbox()
		check((of.GetState().liveMailSlots or {})[0] == nil, "Wave3 OrderFlow.ScanOpenMailbox never pollutes liveMailSlots[0]")

		-- Fail-closed cod == nil / subj == nil / subj == "" on mails with attachments
		local w3BadHdrs = {
			{ subject = "Unloaded COD", cod = nil, hasItem = 1 },
			{ subject = nil, cod = 0, hasItem = 1 },
			{ subject = "", cod = 0, hasItem = 1 },
		}
		w3Inbox[1].attach = { [1] = { name = "Heart of the Wild", itemID = 8140, tex = 134334, count = 20, quality = 2, canUse = true } }
		_G.GetInboxItem = function(mailIdx, attachIdx)
			local m = w3Inbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			if not a then return nil end
			return a.name, a.itemID, a.tex, a.count, a.quality, a.canUse
		end
		for bi, bh in ipairs(w3BadHdrs) do
			w3Inbox[1].subject = bh.subject
			w3Inbox[1].cod = bh.cod
			w3Inbox[1].hasItem = bh.hasItem
			if bh.subject ~= "" then
				check(app.readMailboxOwnership(true, false) == nil, "Wave3 readMailboxOwnership fail-closed #" .. bi)
				check(ns.Analytics.Capture.ScanMailboxSnapshot(true) == nil, "Wave3 Capture fail-closed #" .. bi)
				check(ns.Analytics.Inventory.ScanMailbox() == nil, "Wave3 Inventory fail-closed #" .. bi)
			else
				check(app.readMailboxOwnership(true, false) ~= nil, "Wave3 readMailboxOwnership accepts empty subject '' #" .. bi)
			end
			check(#ns.MailHelper.ScanInboxItems() == 0, "Wave3 MailHelper fail-closed #" .. bi)
			of.ScanOpenMailbox()
			check((of.GetState().stages.collect.items[1].availableHere or 0) == 0, "Wave3 OrderFlow.ScanOpenMailbox fail-closed #" .. bi)
		end

		-- Cash-only hasItem=false invoice with cod==nil stays unaffected
		w3Inbox[1] = { sender = "Auction House", subject = "Auction successful: Copper Bar (5)", cod = nil, hasItem = false, attach = {} }
		_G.GetInboxHeaderInfo = function(idx)
			local m = w3Inbox[idx]; if not m then return nil end
			return nil, nil, m.sender, m.subject, 500, m.cod, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function() return "seller", "Copper Bar", "Buyer", 500, 500, 0, 25, 0, 0, 0, 5, true end
		check(ns.Analytics.Capture.ScanMailboxSnapshot(true) ~= nil, "Wave3 Capture allows cash-only hasItem=false with cod=nil")
		check(ns.Analytics.Inventory.ScanMailbox() ~= nil, "Wave3 Inventory allows cash-only hasItem=false with cod=nil")

		mf:Hide()
		app.atMailbox = false
		of.OnMailClosed()
	end

	of.ClearSavedState()
	for id, nm in pairs(tracked) do
		if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[id] = origNames[id] end
		if ns.ITEM_IDS_BY_NAME then ns.ITEM_IDS_BY_NAME[nm] = origIDs[nm] end
		app.itemIDs[nm] = origAppIDs[nm]
	end
	MerchantMasterDB.chars = origCharsDB
	MerchantMasterDB.orderFlowState = origOrderFlowState
	MerchantMasterDB.includeMail = origIncludeMail
	MerchantMasterDB.includeBank = origIncludeBank
	MerchantMasterDB.includeAlts = origIncludeAlts
	_G.MerchantMasterLedgerDB = origLedgerDB
	if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.Init then
		ns.Analytics.Store.Init()
	end
	if ns.Analytics and ns.Analytics.Capture then
		ns.Analytics.Capture._testReady = origCapReady
	end
	app.charKey = origCharKey
	app.char = origChar
	app.mailboxItems = origMailboxItems
	app.atBank, app.atMail = origAtBank, origAtMail
	_G.C_Container = origCCont
	_G.C_Item = origCItem
	_G.GetItemInfoInstant = origGetInst
	_G.MailFrame = origMailF
	_G.InboxFrame = origInboxF
	_G.SendMailFrame = origSendF
	_G.OpenMailFrame = origOpenF
	_G.GetInboxNumItems = origGetInboxNum
	_G.GetInboxHeaderInfo = origGetInboxHeader
	_G.GetInboxInvoiceInfo = origGetInboxInvoice
	_G.GetInboxItem = origGetInboxItem
	_G.GetInboxItemLink = origGetInboxLink
	_G.TakeInboxItem = origTakeInbox
	_G.ATTACHMENTS_MAX_RECEIVE = origAttachMax
	_G.RETRIEVING_DATA = origRetrieving
	app.getBagCountByID = origGetBag
	_G.UnitName = origUnitName
	app.cachedBagCounts = nil
	app.cachedBagCountsByID = nil
	app._cachedOwnedCounts = nil
	app._cachedOwnedCountsByID = nil
	app.bagsDirty = true
	app.bagCountsDirty = true
	app.ownershipRev = (app.ownershipRev or 0) + 1
end)()

-- 28. WoW Forever 1.60.1 16-Slot Mailbox, Orin Sparse Multi-Mail, Throttled MAIL_INBOX_UPDATE & /mm mergechar
;(function()
	local of = app.orderFlow
	local origCharKey = app.charKey
	local origChar = app.char
	local origMailboxItems = app.mailboxItems
	local origAtBank, origAtMail = app.atBank, app.atMail
	local origCharsDB = MerchantMasterDB.chars
	local origOrderFlowState = MerchantMasterDB.orderFlowState
	local origIncludeMail = MerchantMasterDB.includeMail
	local origIncludeBank = MerchantMasterDB.includeBank
	local origIncludeAlts = MerchantMasterDB.includeAlts
	local origAnChar = MerchantMasterDB.anChar
	local origAnChars = MerchantMasterDB.anChars
	local origLedgerDB = _G.MerchantMasterLedgerDB
	local origCCont = _G.C_Container
	local origCItem = _G.C_Item
	local origGetInst = _G.GetItemInfoInstant
	local origMailF = _G.MailFrame
	local origInboxF = _G.InboxFrame
	local origSendF = _G.SendMailFrame
	local origOpenF = _G.OpenMailFrame
	local origGetInboxNum = _G.GetInboxNumItems
	local origGetInboxHeader = _G.GetInboxHeaderInfo
	local origGetInboxInvoice = _G.GetInboxInvoiceInfo
	local origGetInboxItem = _G.GetInboxItem
	local origGetInboxLink = _G.GetInboxItemLink
	local origTakeInbox = _G.TakeInboxItem
	local origAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
	local origRetrieving = _G.RETRIEVING_DATA
	local origGetTime = _G.GetTime
	local origTimerAfter = _G.C_Timer and _G.C_Timer.After
	local origGetBag = app.getBagCountByID
	local origUnitName = _G.UnitName
	local origPrint = _G.print
	local origCapReady = ns.Analytics and ns.Analytics.Capture and ns.Analytics.Capture._testReady

	local tracked = {
		[4304] = "Thick Leather",
		[8140] = "Heart of the Wild",
		[8153] = "Wildvine",
		[1015] = "Red Wolf Meat",
		[1529] = "Jade",
	}
	local origNames, origIDs, origAppIDs = {}, {}, {}
	for id, nm in pairs(tracked) do
		origNames[id] = ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[id]
		origIDs[nm] = ns.ITEM_IDS_BY_NAME and ns.ITEM_IDS_BY_NAME[nm]
		origAppIDs[nm] = app.itemIDs[nm]
		if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[id] = nm end
		if ns.ITEM_IDS_BY_NAME then ns.ITEM_IDS_BY_NAME[nm] = id end
		app.itemIDs[nm] = id
	end

	local mockNow = 90000
	_G.GetTime = function() return mockNow end
	local scheduledTimers = {}
	if _G.C_Timer then
		_G.C_Timer.After = function(delay, fn)
			scheduledTimers[#scheduledTimers + 1] = { at = mockNow + (tonumber(delay) or 0), fn = fn }
		end
	end
	local function advanceTimers(sec)
		mockNow = mockNow + sec
		local keep, run = {}, {}
		for _, t in ipairs(scheduledTimers) do
			if t.at <= mockNow then run[#run + 1] = t.fn else keep[#keep + 1] = t end
		end
		scheduledTimers = keep
		for _, fn in ipairs(run) do fn() end
	end

	local bagCont = {}
	local function clearBags() bagCont = {} end
	local function setBagSlot(slot, itemID, qty)
		if itemID and qty and qty > 0 then
			local nm = tracked[itemID] or ("Item " .. tostring(itemID))
			local lnk = "|cffffffff|Hitem:" .. tostring(itemID) .. "::::::::60:::::|h[" .. nm .. "]|h|r"
			bagCont[slot] = { itemID = itemID, stackCount = qty, isLocked = false, hyperlink = lnk }
		else
			bagCont[slot] = nil
		end
	end
	local function addToBags(itemID, qty)
		for s = 1, 16 do
			if bagCont[s] and bagCont[s].itemID == itemID then
				bagCont[s].stackCount = bagCont[s].stackCount + qty
				return true
			end
		end
		for s = 1, 16 do
			if not bagCont[s] then
				setBagSlot(s, itemID, qty)
				return true
			end
		end
		return false
	end
	local function countInBags(itemID)
		local tot = 0
		for s = 1, 16 do
			if bagCont[s] and bagCont[s].itemID == itemID then tot = tot + (bagCont[s].stackCount or 0) end
		end
		return tot
	end

	_G.C_Container = {
		GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
		GetContainerItemInfo = function(b, s) return b == 0 and bagCont[s] or nil end,
		GetContainerItemID = function(b, s) return (b == 0 and bagCont[s]) and bagCont[s].itemID or nil end,
		GetContainerNumFreeSlots = function() return 16, 0 end,
	}
	app.getBagCountByID = function(id) return countInBags(id) end

	local function instLookup(spec)
		local id = tonumber(spec) or (type(spec) == "string" and tonumber(spec:match("item:(%d+)")))
		if id and tracked[id] then return id, "Trade Goods", "Other", "", 134334, 7, 0 end
		for tid, nm in pairs(tracked) do
			if spec == nm then return tid, "Trade Goods", "Other", "", 134334, 7, 0 end
		end
		return nil
	end
	_G.C_Item = { GetItemInfoInstant = instLookup }
	_G.GetItemInfoInstant = instLookup

	local mf = _G.CreateFrame("Frame")
	mf:Show()
	_G.MailFrame = mf
	_G.InboxFrame = { IsShown = function() return true end }
	_G.SendMailFrame = { IsShown = function() return false end }
	_G.OpenMailFrame = { IsShown = function() return false end }
	_G.RETRIEVING_DATA = "Retrieving data"

	_G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
	if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.Init then
		ns.Analytics.Store.Init()
	end
	if ns.Analytics and ns.Analytics.Capture then
		ns.Analytics.Capture._testReady = true
	end

	MerchantMasterDB.includeMail = true
	MerchantMasterDB.includeBank = true
	MerchantMasterDB.includeAlts = true
	MerchantMasterDB.chars = {
		["Normal-Horde-Forever-Orin Vale"] = {
			name = "Orin Vale", firstName = "Orin", guid = "Player-99-0001",
			realm = "Forever", faction = "Horde", economy = "Normal-Horde",
			bags = {}, bank = {}, mail = {}, updatedAt = 100,
		},
	}
	app.charKey = "Normal-Horde-Forever-Orin Vale"
	app.char = MerchantMasterDB.chars[app.charKey]
	_G.UnitName = function() return "Orin", "Vale" end

	local curInbox = {}
	local attReads = 0
	local function setupInboxHooks()
		_G.GetInboxNumItems = function() return #curInbox, #curInbox end
		_G.GetInboxHeaderInfo = function(idx)
			local m = curInbox[idx]
			if not m then return nil end
			return nil, nil, m.sender, m.subject, m.money or 0, m.cod, 30, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function() return nil end
		_G.GetInboxItem = function(mailIdx, attachIdx)
			attReads = attReads + 1
			local m = curInbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			if not a then return nil end
			return a.name, a.itemID, 134334, a.count, 1, true, a.isBound or false
		end
		_G.GetInboxItemLink = function(mailIdx, attachIdx)
			local m = curInbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			if not a or not a.itemID then return nil end
			return "|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. tostring(a.name or "") .. "]|h|r"
		end
		_G.TakeInboxItem = function(mailIdx, attachIdx)
			local m = curInbox[mailIdx]
			local a = m and m.attach and m.attach[attachIdx]
			if a then
				addToBags(a.itemID, a.count)
				m.attach[attachIdx] = nil
			end
		end
	end
	setupInboxHooks()

	-- 28a. Orin Vale exact 5-mail sparse-slot scenario (default maxAtt=16 via nil, plus 16 explicit)
	for _, attachMaxVal in ipairs({ false, 16 }) do
		clearBags()
		app.char.bags = {}
		app.char.mail = { ["Thick Leather"] = 20, ["Heart of the Wild"] = 160, ["Wildvine"] = 140 }
		app.mailboxItems = { [4304] = 20, [8140] = 160, [8153] = 140 }
		app.bagsDirty = true
		app.bagCountsDirty = true
		app.ownershipRev = (app.ownershipRev or 0) + 1
		_G.ATTACHMENTS_MAX_RECEIVE = attachMaxVal and attachMaxVal or nil
		curInbox = {
			{ sender = "Auction House", subject = "Auction won: Wildvine (60)", money = 0, cod = 0, hasItem = 3,
				attach = {
					[10] = { name = "Wildvine", itemID = 8153, count = 20 },
					[11] = { name = "Wildvine", itemID = 8153, count = 20 },
					[12] = { name = "Wildvine", itemID = 8153, count = 20 },
				} },
			{ sender = "Auction House", subject = "Auction won: Wildvine (80)", money = 0, cod = 0, hasItem = 4,
				attach = {
					[4] = { name = "Wildvine", itemID = 8153, count = 20 },
					[5] = { name = "Wildvine", itemID = 8153, count = 20 },
					[6] = { name = "Wildvine", itemID = 8153, count = 20 },
					[7] = { name = "Wildvine", itemID = 8153, count = 20 },
				} },
			{ sender = "Auction House", subject = "Auction won: Heart of the Wild (60)", money = 0, cod = 0, hasItem = 3,
				attach = {
					[10] = { name = "Heart of the Wild", itemID = 8140, count = 20 },
					[11] = { name = "Heart of the Wild", itemID = 8140, count = 20 },
					[12] = { name = "Heart of the Wild", itemID = 8140, count = 20 },
				} },
			{ sender = "Auction House", subject = "Auction won: Heart of the Wild (60)", money = 0, cod = 0, hasItem = 3,
				attach = {
					[1] = { name = "Heart of the Wild", itemID = 8140, count = 20 },
					[2] = { name = "Heart of the Wild", itemID = 8140, count = 20 },
					[8] = { name = "Heart of the Wild", itemID = 8140, count = 20 },
				} },
			{ sender = "Auction House", subject = "Thick Leather (20)", money = 0, cod = 0, hasItem = 2,
				attach = {
					[3] = { name = "Heart of the Wild", itemID = 8140, count = 20 },
					[4] = { name = "Heart of the Wild", itemID = 8140, count = 20 },
				} },
		}
		local lblMax = attachMaxVal and "max16" or "default16"
		local ownB = app.readMailboxOwnership(true, false)
		local capB = ns.Analytics.Capture.ScanMailboxSnapshot(true)
		local invB = ns.Analytics.Inventory.ScanMailbox()
		local mhB = ns.MailHelper.ScanInboxItems()
		check(ownB and ownB.items[8140] == 160 and ownB.items[8153] == 140 and ownB.items[4304] == nil,
			"28a Orin readMailboxOwnership gives 160 Heart + 140 Wildvine (" .. lblMax .. ")")
		check(capB and capB.items[8140] == 160 and capB.items[8153] == 140 and capB.items[4304] == nil,
			"28a Orin Capture.ScanMailboxSnapshot gives 160 Heart + 140 Wildvine (" .. lblMax .. ")")
		check(invB and invB.mail[8140] == 160 and invB.mail[8153] == 140 and (invB.mail[4304] or 0) == 0,
			"28a Orin Inventory.ScanMailbox gives 160 Heart + 140 Wildvine (" .. lblMax .. ")")
		local mhHeart, mhWild = nil, nil
		for _, g in ipairs(mhB) do
			if g.itemID == 8140 then mhHeart = g elseif g.itemID == 8153 then mhWild = g end
		end
		check(#mhB == 2 and mhHeart and mhHeart.totalQty == 160 and mhWild and mhWild.totalQty == 140,
			"28a Orin MailHelper.ScanInboxItems gives 160 Heart + 140 Wildvine (" .. lblMax .. ")")

		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Heart of the Wild", itemID = 8140, qty = 0, ownedUsed = 160, ahUnitPrice = 200 },
			{ name = "Wildvine", itemID = 8153, qty = 0, ownedUsed = 140, ahUnitPrice = 150 },
			{ name = "Thick Leather", itemID = 4304, qty = 0, ownedUsed = 20, ahUnitPrice = 100 },
		}, { title = "Orin Sparse Mail" })
		of.SetActiveStage("collect")
		app.atMailbox = true
		mf:Show()
		of.OnMailShow()
		of.RefreshCollectForCurrentChar()
		of.ScanOpenMailbox()
		local rHeart, rWild, rLeather
		for _, it in ipairs(of.GetState().stages.collect.items) do
			if it.itemID == 8140 and it.source == "mail" then rHeart = it
			elseif it.itemID == 8153 and it.source == "mail" then rWild = it
			elseif it.itemID == 4304 and it.source == "mail" then rLeather = it end
		end
		check(rHeart and rHeart.availableHere == 160 and rWild and rWild.availableHere == 140
			and (not rLeather or (rLeather.availableHere or 0) == 0)
			and app.char.mail["Heart of the Wild"] == 160 and app.char.mail["Wildvine"] == 140
			and app.char.mail["Thick Leather"] == nil,
			"28a Orin OrderFlow commits 160 Heart + 140 Wildvine + 0 Thick Leather (" .. lblMax .. ")")
		mf:Hide()
		app.atMailbox = false
		of.OnMailClosed()
	end

	-- 28b. WoW Forever 1.60.1 Mail #18 16-slot "Retrieving data" + sparse slots 5..16 (maxAtt default 16)
	_G.ATTACHMENTS_MAX_RECEIVE = nil
	local slots16 = {}
	for s = 1, 16 do
		slots16[s] = { name = "Wildvine", itemID = 8153, count = 20, isBound = false }
	end
	local slots5to16 = {}
	for s = 5, 16 do
		slots5to16[s] = { name = "Red Wolf Meat", itemID = 1015, count = 20, isBound = false }
	end
	curInbox = {
		{ sender = "Auction House", subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, attach = slots16 },
		{ sender = "Auction House", subject = "Auction won: Red Wolf Meat (320)", money = 0, cod = 0, hasItem = 12, attach = slots5to16 },
	}
	local own18 = app.readMailboxOwnership(true, false)
	local cap18 = ns.Analytics.Capture.ScanMailboxSnapshot(true)
	local inv18 = ns.Analytics.Inventory.ScanMailbox()
	local mh18 = ns.MailHelper.ScanInboxItems()
	check(own18 and own18.items[8153] == 320 and own18.items[1015] == 240,
		"28b Forever 16-slot Retrieving data + slots 5..16 succeeds in readMailboxOwnership (320 Wildvine, 240 Red Wolf Meat)")
	check(cap18 and cap18.items[8153] == 320 and cap18.items[1015] == 240,
		"28b Forever 16-slot Retrieving data + slots 5..16 succeeds in Capture.ScanMailboxSnapshot")
	check(inv18 and inv18.mail[8153] == 320 and inv18.mail[1015] == 240,
		"28b Forever 16-slot Retrieving data + slots 5..16 succeeds in Inventory.ScanMailbox")
	check(#mh18 == 2, "28b Forever 16-slot Retrieving data + slots 5..16 returns 2 groups in MailHelper.ScanInboxItems")

	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Wildvine", itemID = 8153, qty = 0, ownedUsed = 320, ahUnitPrice = 150 },
		{ name = "Red Wolf Meat", itemID = 1015, qty = 0, ownedUsed = 240, ahUnitPrice = 50 },
	}, {
		title = "Forever 16-Slot OrderFlow",
		ownershipProvider = function(id)
			if id == 8153 then return { bags = 0, bank = 0, mail = 320, alts = {} } end
			if id == 1015 then return { bags = 0, bank = 0, mail = 240, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	of.ScanOpenMailbox()
	local ofWild, ofWolf = nil, nil
	for _, it in ipairs(of.GetState().stages.collect.items) do
		if it.itemID == 8153 then ofWild = it elseif it.itemID == 1015 then ofWolf = it end
	end
	check(ofWild and ofWild.availableHere == 320 and ofWolf and ofWolf.availableHere == 240,
		"28b Forever 16-slot Retrieving data + slots 5..16 sets OrderFlow availableHere=320 / 240")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	-- Partial Mail #18 (hasItem=16, slots 1..12 loaded + slot 16 name="Retrieving data") must NOT populate liveMailSlots
	local partialMail18 = {}
	for s = 1, 12 do
		partialMail18[s] = { name = "Wildvine", itemID = 8153, count = 20, isBound = false }
	end
	partialMail18[16] = { name = "Retrieving data", itemID = nil, count = 1 }
	curInbox = {
		{ sender = "Auction House", subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, attach = partialMail18 },
	}
	of.ClearSavedState()
	of.LoadFromShoppingRows({
		{ name = "Wildvine", itemID = 8153, qty = 0, ownedUsed = 320, ahUnitPrice = 150 },
	}, {
		title = "Partial Mail 18 Guard",
		ownershipProvider = function(id)
			if id == 8153 then return { bags = 0, bank = 0, mail = 320, alts = {} } end
			return { bags = 0, bank = 0, mail = 0, alts = {} }
		end,
	})
	of.SetActiveStage("collect")
	app.atMailbox = true
	mf:Show()
	of.OnMailShow()
	of.ScanOpenMailbox()
	local partWildRow = of.GetState().stages.collect.items[1]
	check((of.GetState().liveMailSlots or {})[8153] == nil and partWildRow and (partWildRow.availableHere or 0) == 0,
		"28b OrderFlow.ScanOpenMailbox hides partial Mail #18 (slots 1..12 + slot 16 Retrieving data) from liveMailSlots")
	partialMail18[16] = nil
	of.ScanOpenMailbox()
	check((of.GetState().liveMailSlots or {})[8153] == nil and (partWildRow.availableHere or 0) == 0,
		"28b OrderFlow.ScanOpenMailbox hides incomplete Mail #18 (12/16 loaded) from liveMailSlots")
	mf:Hide()
	app.atMailbox = false
	of.OnMailClosed()

	-- 28c. Post-expiry MAIL_INBOX_UPDATE throttled rescan & zero idle attachment reads
	of.ClearSavedState()
	local mmEventFrame = nil
	for _, fr in ipairs(frames) do
		if fr._events and fr._events["MAIL_SHOW"] and fr._events["MAIL_INBOX_UPDATE"] then
			mmEventFrame = fr
			break
		end
	end
	check(mmEventFrame ~= nil, "28c Main event frame registered for MAIL_SHOW and MAIL_INBOX_UPDATE")
	local function fireMM(ev, ...)
		mmEventFrame._scripts.OnEvent(mmEventFrame, ev, ...)
	end

	fireMM("MAIL_CLOSED")
	app.char.mail = {}
	app.mailboxItems = {}
	scheduledTimers = {}
	local origScanOpen = of.ScanOpenMailbox
	-- Start with an incomplete mail so initial 3s pending expires without committing
	local partial16 = {}
	for s = 1, 8 do partial16[s] = { name = "Wildvine", itemID = 8153, count = 20 } end
	curInbox = {
		{ sender = "Auction House", subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, attach = partial16 },
	}
	fireMM("MAIL_SHOW")
	advanceTimers(1.0)
	advanceTimers(1.0)
	advanceTimers(1.0)
	check(app.mailboxScanPending == nil and app._mailboxCommittedSession == nil,
		"28c Initial 3s pending expires when inbox remains partial (uncommitted)")

	-- Now server finishes loading all 16 slots -> post-expiry MAIL_INBOX_UPDATE triggers rescan and commits
	for s = 9, 16 do partial16[s] = { name = "Wildvine", itemID = 8153, count = 20 } end
	fireMM("MAIL_INBOX_UPDATE")
	check(app.mailboxScanPending ~= nil,
		"28c Post-expiry MAIL_INBOX_UPDATE queues rescan when session has not yet committed")
	advanceTimers(1.0)
	check(app._mailboxCommittedSession == app.mailboxSession and app.char.mail["Wildvine"] == 320
		and app.mailboxScanPending == nil,
		"28c Post-expiry rescan commits 320 Wildvine and records committed session")

	-- Idle MAIL_INBOX_UPDATE storm when headers are unchanged: IDLE_ATTACHMENT_READS == 0
	attReads = 0
	for _ = 1, 8 do
		advanceTimers(2.0)
		fireMM("MAIL_INBOX_UPDATE")
	end
	check(attReads == 0 and app.mailboxScanPending == nil,
		"28c Unchanged inbox MAIL_INBOX_UPDATE storm performs 0 attachment reads (got " .. tostring(attReads) .. ")")

	-- Header change triggers throttled rescan: immediate <1.0s arms coalesced deferred check, >=1.0s executes and commits
	local rescanT0 = mockNow
	curInbox[2] = { sender = "Auction House", subject = "Auction won: Jade (5)", money = 0, cod = 0, hasItem = 1,
		attach = { [1] = { name = "Jade", itemID = 1529, count = 5 } } }
	fireMM("MAIL_INBOX_UPDATE")
	check(app.mailboxScanPending ~= nil and app._lastInboxUpdateRescanAt == rescanT0,
		"28c Changed header after cooldown queues MAIL_INBOX_UPDATE rescan")
	-- Settle synchronously via QueueMailboxScan("sync") inside <1.0s window, then test <1.0s throttle
	app.QueueMailboxScan("sync")
	check(app.char.mail["Jade"] == 5 and app.mailboxScanPending == nil,
		"28c Sync settles Jade=5 cleanly")
	advanceTimers(0.3)
	curInbox[3] = { sender = "Auction House", subject = "Auction won: Thick Leather (10)", money = 0, cod = 0, hasItem = 1,
		attach = { [1] = { name = "Thick Leather", itemID = 4304, count = 10 } } }
	fireMM("MAIL_INBOX_UPDATE")
	check(app.mailboxScanPending == nil and app.char.mail["Thick Leather"] == nil,
		"28c Header change within <1.0s cooldown is throttled without immediate rescan")
	advanceTimers(0.8) -- now 1.1s since rescanT0 -> deferred check fires & queues scan
	check(app.mailboxScanPending ~= nil,
		"28c Coalesced deferred check queues rescan once >=1.0s cooldown expires")
	advanceTimers(1.0)
	check(app.char.mail["Thick Leather"] == 10,
		"28c Post-cooldown rescan commits Thick Leather=10")

	-- (a) Emptied 1-mail inbox after initial commit fires MAIL_INBOX_UPDATE -> inboxReady=true commits empty char.mail
	advanceTimers(2.0)
	curInbox = {
		{ sender = "Auction House", subject = "Auction won: Jade (5)", money = 0, cod = 0, hasItem = 1,
			attach = { [1] = { name = "Jade", itemID = 1529, count = 5 } } },
	}
	fireMM("MAIL_INBOX_UPDATE")
	advanceTimers(1.0)
	check(app.char.mail["Jade"] == 5 and app.char.mail["Wildvine"] == nil,
		"28c Single-mail inbox baseline commits Jade=5")
	advanceTimers(2.0)
	curInbox = {}
	fireMM("MAIL_INBOX_UPDATE")
	check(app.mailboxScanPending ~= nil and app.mailboxScanPending.inboxReady == true,
		"28c Emptied inbox MAIL_INBOX_UPDATE sets inboxReady=true on pending rescan")
	advanceTimers(1.0)
	check(next(app.char.mail) == nil and app.mailboxScanPending == nil,
		"28c Emptied 1-mail inbox commits empty char.mail cleanly")

	-- (b) Rapid <0.5s same-count burst arms ONE coalesced deferred check that captures late Wildvine=20; idle <0.5s burst reads 0 attachments
	advanceTimers(2.0)
	curInbox = {
		{ sender = "Auction House", subject = "Auction won: Jade (5)", money = 0, cod = 0, hasItem = 1,
			attach = { [1] = { name = "Jade", itemID = 1529, count = 5 } } },
	}
	fireMM("MAIL_INBOX_UPDATE")
	advanceTimers(1.0)
	check(app.char.mail["Jade"] == 5, "28c Re-seeded 1-mail baseline for <0.5s burst test")
	advanceTimers(2.0)
	-- Unchanged MAIL_INBOX_UPDATE primes _lastInboxHeaderCheckAt with 0 attachment reads
	attReads = 0
	fireMM("MAIL_INBOX_UPDATE")
	check(attReads == 0 and app.mailboxScanPending == nil,
		"28c Initial idle header check reads 0 attachments")
	-- Mutate mail #1 subject & payload without changing count (1 -> 1) and fire rapid <0.5s burst
	curInbox[1] = { sender = "Auction House", subject = "Auction won: Wildvine (20)", money = 0, cod = 0, hasItem = 1,
		attach = { [1] = { name = "Wildvine", itemID = 8153, count = 20 } } }
	local timersBeforeBurst = #scheduledTimers
	advanceTimers(0.1)
	fireMM("MAIL_INBOX_UPDATE")
	advanceTimers(0.1)
	fireMM("MAIL_INBOX_UPDATE")
	advanceTimers(0.1)
	fireMM("MAIL_INBOX_UPDATE")
	local timersAddedBurst = #scheduledTimers - timersBeforeBurst
	check(timersAddedBurst == 1 and app.mailboxScanPending == nil,
		"28c Rapid <0.5s burst arms exactly 1 coalesced deferred timer (got " .. tostring(timersAddedBurst) .. ")")
	advanceTimers(0.3) -- 0.6s total > 0.501s deferred check fires
	check(app.mailboxScanPending ~= nil and app.mailboxScanPending.inboxReady == true,
		"28c Coalesced deferred check detects changed header and queues rescan")
	advanceTimers(1.0)
	check(app.char.mail["Wildvine"] == 20 and app.char.mail["Jade"] == nil,
		"28c Coalesced deferred rescan commits late Wildvine=20")
	-- Rapid <0.5s idle burst when headers stay unchanged still performs 0 attachment reads
	advanceTimers(2.0)
	attReads = 0
	fireMM("MAIL_INBOX_UPDATE")
	for _ = 1, 5 do
		advanceTimers(0.1)
		fireMM("MAIL_INBOX_UPDATE")
	end
	advanceTimers(1.0)
	check(attReads == 0 and app.mailboxScanPending == nil,
		"28c Rapid <0.5s idle burst performs 0 attachment reads (got " .. tostring(attReads) .. ")")
	fireMM("MAIL_CLOSED")
	of.ScanOpenMailbox = origScanOpen

	-- 28d. /mm mergechar listing + /mm mergechar "The" "The Endboss" integration
	_G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {} } }
	ns.Analytics.Store.Init()
	local Store = ns.Analytics.Store
	local keyOld = "Normal-Horde-Forever-The"
	local keyEndboss = "Normal-Horde-Forever-The Endboss"
	local keyBankalt = "Normal-Horde-Forever-The Bankalt"
	MerchantMasterDB.chars = {
		[keyOld] = {
			name = "The", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
			bags = { ["Stale Ore"] = 7 }, bank = {}, mail = { ["Stale Herb"] = 13 }, updatedAt = 100,
		},
		[keyEndboss] = {
			name = "The Endboss", firstName = "The", guid = "Player-99-0002", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
			bags = { ["Wildvine"] = 20 }, bank = {}, mail = { ["Wildvine"] = 320 }, updatedAt = 200,
		},
		[keyBankalt] = {
			name = "The Bankalt", firstName = "The", guid = "Player-99-0003", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
			bags = {}, bank = {}, mail = {}, updatedAt = 150,
		},
	}
	local dayKey = Store.DayKey()
	Store.SaveSnapshot(keyOld, dayKey, { gold = 1234, items = 500, listed = 0, bags = 500, bank = 0, mail = 0, econ = "Normal-Horde" },
		{ total = 1734, econ = "Normal-Horde", cats = { gold = 1234, bags = 500, bank = 0, mail = 0, gear = 0, listed = 0 } })
	Store.SaveSnapshot(keyEndboss, dayKey, { gold = 5000, items = 1000, listed = 0, bags = 1000, bank = 0, mail = 0, econ = "Normal-Horde" },
		{ total = 6000, econ = "Normal-Horde", cats = { gold = 5000, bags = 1000, bank = 0, mail = 0, gear = 0, listed = 0 } })
	Store.db.inventory = Store.db.inventory or {}
	Store.db.inventory[keyOld] = { econ = "Normal-Horde", bags = { [4304] = 7 }, bank = {}, mail = {} }
	Store.db.stats.chars = Store.db.stats.chars or {}
	Store.db.stats.chars[keyOld] = { revenue = 500, cost = 200, profit = 300, txCount = 1 }
	Store.db.stats.firstLive = Store.db.stats.firstLive or {}
	Store.db.stats.firstLive[keyOld] = 1700000000
	Store.Append({ char = keyOld, type = "AH_SELL", itemID = 4304, qty = 5, total = 500, unit = 100, time = 1700000100 })
	MerchantMasterDB.anChar = keyOld
	MerchantMasterDB.anChars = { [keyOld] = true }
	app.charKey = keyEndboss
	app.char = MerchantMasterDB.chars[keyEndboss]

	check(Store.MigrateForeverSurnames(MerchantMasterDB.chars) == 0,
		"28d MigrateForeverSurnames ambiguity guard refuses to auto-guess shared-first-word 'The'")

	local printed = {}
	_G.print = function(...)
		local parts = {}
		for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
		printed[#printed + 1] = table.concat(parts, " ")
	end
	SlashCmdList.MERCHANTMASTER("mergechar")
	local listOut = table.concat(printed, "\n")
	check(listOut:find("The", 1, true) ~= nil and listOut:find("The Endboss", 1, true) ~= nil
		and listOut:find("/mm mergechar", 1, true) ~= nil,
		"28d /mm mergechar prints ambiguous legacy key, candidates, and usage hint")

	printed = {}
	app._cachedOwnedCounts = { ["Stale Ore"] = 7 }
	app._cachedOwnedCountsByID = { [4304] = 7 }
	local revBeforeMerge = app.ownershipRev or 0
	SlashCmdList.MERCHANTMASTER('mergechar "The" "The Endboss"')
	local mergeOut = table.concat(printed, "\n")
	check(mergeOut:find("Merged", 1, true) ~= nil and mergeOut:find(keyOld, 1, true) ~= nil
		and mergeOut:find(keyEndboss, 1, true) ~= nil,
		"28d /mm mergechar \"The\" \"The Endboss\" prints merge confirmation")
	check(MerchantMasterDB.chars[keyOld] == nil
		and MerchantMasterDB.chars[keyEndboss] ~= nil
		and MerchantMasterDB.chars[keyEndboss].bags["Wildvine"] == 20
		and Store.db.wealth[keyOld] == nil
		and Store.db.inventory[keyOld] == nil
		and Store.db.stats.chars[keyOld] == nil
		and Store.db.stats.firstLive[keyOld] == nil
		and MerchantMasterDB.anChar == keyEndboss
		and #(Store.ListAmbiguousCharKeys(MerchantMasterDB.chars)) == 0,
		"28d /mm mergechar merges all Store + host tables into The Endboss and clears orphan The key")
	check((app.ownershipRev or 0) > revBeforeMerge
		and app._cachedOwnedCounts == nil and app._cachedOwnedCountsByID == nil,
		"28d /mm mergechar bumps ownershipRev and invalidates owned count caches")

	printed = {}
	SlashCmdList.MERCHANTMASTER('mergechar "MissingChar" "The Endboss"')
	local errOut = table.concat(printed, "\n")
	check(errOut:find("Merge failed", 1, true) ~= nil,
		"28d /mm mergechar on missing source reports Merge failed cleanly")

	-- Unquoted /mm mergechar The The Endboss + active app.char refresh + app.mailboxItems clear + active-source guard
	MerchantMasterDB.chars[keyOld] = {
		name = "The", firstName = "The", realm = "Forever", faction = "Horde", economy = "Normal-Horde",
		bags = { ["Stale Ore"] = 3 }, bank = {}, mail = { ["Stale Herb"] = 9 }, updatedAt = 100,
	}
	Store.db.wealth[keyOld] = { total = 900, econ = "Normal-Horde", cats = { gold = 900, bags = 0, bank = 0, mail = 0, gear = 0, listed = 0 } }
	local staleCharRef = { name = "Stale", bags = {}, bank = {}, mail = { ["Stale"] = 99 } }
	app.charKey = keyEndboss
	app.char = staleCharRef
	app.mailboxItems = { [4304] = 99 }
	printed = {}
	SlashCmdList.MERCHANTMASTER("mergechar The The Endboss")
	local unqOut = table.concat(printed, "\n")
	check(unqOut:find("Merged", 1, true) ~= nil and MerchantMasterDB.chars[keyOld] == nil
		and Store.db.wealth[keyOld] == nil
		and app.mailboxItems == nil
		and app.char == MerchantMasterDB.chars[keyEndboss]
		and app.char.bags["Wildvine"] == 20,
		"28d Unquoted /mm mergechar The The Endboss clears app.mailboxItems, refreshes app.char, and keeps oldKey deleted")

	printed = {}
	SlashCmdList.MERCHANTMASTER('mergechar "The Endboss" "The Bankalt"')
	local activeGuardOut = table.concat(printed, "\n")
	check(activeGuardOut:find("Merge failed", 1, true) ~= nil
		and MerchantMasterDB.chars[keyEndboss] ~= nil
		and MerchantMasterDB.chars[keyBankalt] ~= nil,
		"28d /mm mergechar refuses merging active logged-in character keyEndboss cleanly")
	_G.print = origPrint

	-- Cleanup
	of.ClearSavedState()
	clearBags()
	for id, nm in pairs(tracked) do
		if ns.ITEM_NAMES_BY_ID then ns.ITEM_NAMES_BY_ID[id] = origNames[id] end
		if ns.ITEM_IDS_BY_NAME then ns.ITEM_IDS_BY_NAME[nm] = origIDs[nm] end
		app.itemIDs[nm] = origAppIDs[nm]
	end
	MerchantMasterDB.chars = origCharsDB
	MerchantMasterDB.orderFlowState = origOrderFlowState
	MerchantMasterDB.includeMail = origIncludeMail
	MerchantMasterDB.includeBank = origIncludeBank
	MerchantMasterDB.includeAlts = origIncludeAlts
	MerchantMasterDB.anChar = origAnChar
	MerchantMasterDB.anChars = origAnChars
	_G.MerchantMasterLedgerDB = origLedgerDB
	if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.Init then
		ns.Analytics.Store.Init()
	end
	if ns.Analytics and ns.Analytics.Capture then
		ns.Analytics.Capture._testReady = origCapReady
	end
	app.charKey = origCharKey
	app.char = origChar
	app.mailboxItems = origMailboxItems
	app.atBank, app.atMail = origAtBank, origAtMail
	app.atMailbox = false
	app.mailboxScanPending = nil
	app._lastInboxUpdateRescanAt = nil
	app._lastInboxHeaderCheckAt = nil
	app._mailboxCommittedSession = nil
	app._mailboxCommittedHeaderSig = nil
	app._mailboxCommittedCount = nil
	app._mailboxCommittedTotal = nil
	_G.C_Container = origCCont
	_G.C_Item = origCItem
	_G.GetItemInfoInstant = origGetInst
	_G.MailFrame = origMailF
	_G.InboxFrame = origInboxF
	_G.SendMailFrame = origSendF
	_G.OpenMailFrame = origOpenF
	_G.GetInboxNumItems = origGetInboxNum
	_G.GetInboxHeaderInfo = origGetInboxHeader
	_G.GetInboxInvoiceInfo = origGetInboxInvoice
	_G.GetInboxItem = origGetInboxItem
	_G.GetInboxItemLink = origGetInboxLink
	_G.TakeInboxItem = origTakeInbox
	_G.ATTACHMENTS_MAX_RECEIVE = origAttachMax
	_G.RETRIEVING_DATA = origRetrieving
	_G.GetTime = origGetTime
	if _G.C_Timer and origTimerAfter then _G.C_Timer.After = origTimerAfter end
	app.getBagCountByID = origGetBag
	_G.UnitName = origUnitName
	app.cachedBagCounts = nil
	app.cachedBagCountsByID = nil
	app._cachedOwnedCounts = nil
	app._cachedOwnedCountsByID = nil
	app.bagsDirty = true
	app.bagCountsDirty = true
	app.ownershipRev = (app.ownershipRev or 0) + 1
end)()

-- 29. Cycle 2 Workflows Regressions: H-WF-07, UIUX-32 (MailHelper), H-WF-23 & UIUX-27 (UI_AHSellTab), H-LIST-19 & UIUX-30 (UI_DisenchantHelper)
;(function()
	local MH = ns.MailHelper
	local AS = ns.AHSellTab
	local DH = ns.DisenchantHelper

	-- 29a. H-WF-07: Partial hybrid-mail loot rolls back remaining gold so lootedCopper is never double-counted
	if MH then
		local origNum = _G.GetInboxNumItems
		local origHdr = _G.GetInboxHeaderInfo
		local origItem = _G.GetInboxItem
		local origLink = _G.GetInboxItemLink
		local origAutoLoot = _G.AutoLootMailItem
		local origTakeMoney = _G.TakeInboxMoney
		local origFree = _G.C_Container and _G.C_Container.GetContainerNumFreeSlots
		local origAfter = _G.C_Timer and _G.C_Timer.After
		local origMailF = _G.MailFrame

		local mf = CreateFrame("Frame", nil, UIParent)
		mf:Show()
		_G.MailFrame = mf
		if _G.C_Container then _G.C_Container.GetContainerNumFreeSlots = function() return 4, 0 end end
		if _G.C_Timer then _G.C_Timer.After = function() end end

		local hybrid = { sender = "BuyerOne", subject = "Hybrid Mail", money = 50000, cod = 0, days = 29, items = {
			{ name = "Strange Dust", tex = 132858, count = 5, q = 1, link = "|cffffffff|Hitem:10940|h[Strange Dust]|h|r" },
			{ name = "Copper Ore", tex = 134566, count = 10, q = 1, link = "|cffffffff|Hitem:2770|h[Copper Ore]|h|r" },
			{ name = "Linen Cloth", tex = 132889, count = 20, q = 1, link = "|cffffffff|Hitem:2589|h[Linen Cloth]|h|r" },
		} }
		local mailAlive = true
		_G.GetInboxNumItems = function() return mailAlive and 1 or 0, mailAlive and 1 or 0 end
		_G.GetInboxHeaderInfo = function(idx)
			if not mailAlive or idx ~= 1 then return nil end
			local cnt = #hybrid.items
			return nil, nil, hybrid.sender, hybrid.subject, hybrid.money, hybrid.cod, hybrid.days, (cnt > 0) and cnt or nil, false, false
		end
		_G.GetInboxItem = function(idx, ai)
			if not mailAlive or idx ~= 1 then return nil end
			local it = hybrid.items[ai]
			if not it then return nil end
			return it.name, 10940, it.tex, it.count, it.q, false
		end
		_G.GetInboxItemLink = function(idx, ai)
			if not mailAlive or idx ~= 1 then return nil end
			local it = hybrid.items[ai]
			return it and it.link or nil
		end
		_G.AutoLootMailItem = function(idx)
			if idx == 1 and #hybrid.items > 0 then
				-- Partial loot: removes 1 attachment while leaving 50000c on the mail
				table.remove(hybrid.items, 1)
			end
		end
		_G.TakeInboxMoney = function(idx)
			if idx == 1 then
				hybrid.money = 0
				if #hybrid.items == 0 then mailAlive = false end
			end
		end

		MH.OnEvent(nil, "MAIL_SHOW")
		MH.Start("all") -- Step 1: AutoLootMailItem loots 3 -> 2 items, leaves 50000c
		-- Next step reconciles partial loot (rolls back uncollected 50000c) and loots 2 -> 1
		MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
		-- Loots 1 -> 0 items (money still 50000c)
		MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
		-- Now 0 items + 50000c -> calls TakeInboxMoney and finishes
		MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
		MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
		local st = MH.GetState and MH.GetState() or {}
		check((st.lootedCopper or 0) == 50000,
			"H-WF-07: Partial hybrid-mail loot counts exact 50000c (got " .. tostring(st.lootedCopper) .. ")")

		-- UIUX-32: tabRecipientsBtn tooltip, presetsPanel mousewheel, Light hover tint & 'Oth 12' compact pill
		local picker = MH.itemPickerPanel
		local presets = MH.presetsPanel
		check(picker ~= nil and picker.tabRecipientsBtn ~= nil and type(picker.tabRecipientsBtn:GetScript("OnEnter")) == "function",
			"UIUX-32: tabRecipientsBtn has OnEnter tooltip attached")
		check(presets ~= nil and type(presets:GetScript("OnMouseWheel")) == "function",
			"UIUX-32: presetsPanel supports OnMouseWheel paging")

		-- Seed 12 'other' items to verify compact 'Oth 12' pill label
		local origGetInfo = _G.GetItemInfo
		local origGetInstant = _G.GetItemInfoInstant
		_G.GetItemInfoInstant = function(id) return id, "Misc", "Other", "", 134400, 15, 0 end
		local manyMails = {}
		for mi = 1, 12 do
			manyMails[mi] = { name = "Gadget " .. mi, id = 91000 + mi }
		end
		_G.GetInboxNumItems = function() return #manyMails, #manyMails end
		_G.GetInboxHeaderInfo = function(idx)
			if not manyMails[idx] then return nil end
			return nil, nil, "Banker", "Stuff " .. idx, 0, 0, 29, 1, false, false
		end
		_G.GetInboxItem = function(idx, ai)
			local m = manyMails[idx]
			if not m or ai ~= 1 then return nil end
			return m.name, m.id, 134400, 1, 1, false
		end
		_G.GetInboxItemLink = function(idx, ai)
			local m = manyMails[idx]
			if not m or ai ~= 1 then return nil end
			return "|cffffffff|Hitem:" .. m.id .. "|h[" .. m.name .. "]|h|r"
		end
		MH.RefreshItemPickerUI()
		local othBtn = picker and picker.catButtons and picker.catButtons.other
		check(othBtn ~= nil and othBtn.GetText and othBtn:GetText() == "Oth 12",
			"UIUX-32: other category pill uses compact 'Oth 12' when count >= 10 (got " .. tostring(othBtn and othBtn.GetText and othBtn:GetText()) .. ")")

		MH.Stop("user_stop")
		MH.OnEvent(nil, "MAIL_CLOSED")
		_G.GetItemInfo = origGetInfo
		_G.GetItemInfoInstant = origGetInstant
		_G.GetInboxNumItems = origNum
		_G.GetInboxHeaderInfo = origHdr
		_G.GetInboxItem = origItem
		_G.GetInboxItemLink = origLink
		_G.AutoLootMailItem = origAutoLoot
		_G.TakeInboxMoney = origTakeMoney
		if _G.C_Container then _G.C_Container.GetContainerNumFreeSlots = origFree end
		if _G.C_Timer then _G.C_Timer.After = origAfter end
		_G.MailFrame = origMailF
	end

	-- 29b. H-WF-23 & UIUX-27 (UI_AHSellTab): corrupt trend points + histColHeader + empty bag overlay
	if AS and ns.MarketScan then
		local origTrend7 = ns.MarketScan.GetItemTrend7d
		local origTrend24 = ns.MarketScan.GetItemTrend24h
		local of = app.orderFlow
		local origScanBags = of and of.ScanSellableBags

		AS.EnsureAttached()
		if of then
			of.ScanSellableBags = function() return {} end
			local sl = of.GetState and of.GetState().stages.sell
			if sl then
				sl.items = { { itemID = 10940, name = "Strange Dust", remaining = 5, qty = 5, price = 1500 } }
				sl.activeIndex = 1
			end
		end
		ns.MarketScan.GetItemTrend7d = function()
			return {
				source = "7d",
				currentPrice = "bad_cur",
				trendPct = "bad_pct",
				points = {
					{ d = 19000, price = 1500, qty = 10, salesPerDay = 2.5 },
					{ d = "bad_day", price = 2500, qty = 5, salesPerDay = 1.0 },
					{ d = 19001, price = math.huge, qty = "bad_qty", salesPerDay = "bad_vel" },
					"not_a_table",
				},
			}
		end
		ns.MarketScan.GetItemTrend24h = function() return nil end

		AS.SetSubTab("history")
		local okHist, errHist = pcall(AS.Render, true)
		check(okHist, "H-WF-23: Price History survives corrupt string/Inf/non-table trend points (" .. tostring(errHist) .. ")")
		check(AS.histColHeader ~= nil and AS.histColHeader.c1:GetText() == "When" and AS.histColHeader.c2:GetText() == "Unit Price",
			"UIUX-27: Price History creates 20px column header strip (When | Unit Price | ...)")
		check(AS.sellBagEmptyFs ~= nil and AS.sellBagEmptyFs:IsShown() == true,
			"UIUX-27: Empty sell bag grid shows 'No auctionable items in bags' hint")

		-- Cycle 4: Hot-path Render() GC check, secret cursor guard, and OnAuctionHouseClosed history wipe
		AS.SetSubTab("prices")
		AS.Render()
		collectgarbage("collect")
		local memBefore = collectgarbage("count")
		for _ = 1, 50 do
			AS.Render()
		end
		local memTransient = collectgarbage("count") - memBefore
		collectgarbage("collect")
		local memRetained = collectgarbage("count") - memBefore
		check(memRetained < 8,
			string.format("Cycle 4: 50x AHSellTab.Render() retained heap delta < 8KB (retained=%.2fKB, transient=%.2fKB)", memRetained, memTransient))

		local origIsSecTbl = _G.issecrettable
		local origCCursor = _G.C_Cursor
		local secLoc = { bagID = 0, slotIndex = 1 }
		_G.issecrettable = function(v) return v == secLoc end
		_G.C_Cursor = { GetCursorItem = function() return secLoc end }
		local okSecDrop, errSecDrop = pcall(AS.HandleBagDrop)
		check(okSecDrop, "Cycle 4: AHSellTab.HandleBagDrop survives secret cursor table (" .. tostring(errSecDrop) .. ")")
		_G.issecrettable = origIsSecTbl
		_G.C_Cursor = origCCursor

		AS.OnAuctionHouseClosed()
		AS.SetSubTab("history")
		local okPostClose, errPostClose = pcall(AS.Render)
		check(okPostClose, "Cycle 4: AHSellTab.Render() cleanly rebuilds history after OnAuctionHouseClosed (" .. tostring(errPostClose) .. ")")

		-- Cycle 5: sellCoinOvCache key includes active skin so dark Warcraft skin switches refresh ovPal immediately
		if ns.Theme and type(ns.Theme.SetSkin) == "function" and type(ns.Theme.GetSkin) == "function"
			and type(ns.Theme.FormatCurrency) == "function" and type(AS.FormatCoinMoney) == "function" then
			local origSkin = ns.Theme.GetSkin()
			local origMode = ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
			local origFmtCur = ns.Theme.FormatCurrency
			local capturedOv = {}
			ns.Theme.FormatCurrency = function(copper, opts)
				capturedOv[#capturedOv + 1] = opts and opts.paletteOverride or nil
				return origFmtCur(copper, opts)
			end
			ns.Theme.SetMode("dark", true)
			ns.Theme.SetSkin("goblin", true)
			local palGob = ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()
			AS.FormatCoinMoney(12345, "ff453a")
			local ovGob = capturedOv[#capturedOv]

			ns.Theme.SetSkin("night_elf", true)
			local palElf = ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()
			AS.FormatCoinMoney(12345, "ff453a")
			local ovElf = capturedOv[#capturedOv]

			check(ovGob ~= nil and ovElf ~= nil and ovGob ~= ovElf,
				"Cycle 5: sellCoinOvCache partitions override palette options by active skin (goblin vs night_elf)")
			if palGob and palElf and palGob.hexMuted and palElf.hexMuted then
				check(ovGob.hexMuted == palGob.hexMuted and ovElf.hexMuted == palElf.hexMuted,
					string.format("Cycle 5: sellCoinOvCache refreshes hexMuted across skins (%s vs %s)",
						tostring(ovGob.hexMuted), tostring(ovElf.hexMuted)))
			end
			ns.Theme.FormatCurrency = origFmtCur
			ns.Theme.SetSkin(origSkin, true)
			ns.Theme.SetMode(origMode, true)
		end

		ns.MarketScan.GetItemTrend7d = origTrend7
		ns.MarketScan.GetItemTrend24h = origTrend24
		if of then of.ScanSellableBags = origScanBags end
		AS.SetSubTab("prices")
	end

	-- 29c. H-LIST-19 & UIUX-30 (UI_DisenchantHelper): RegisterWidget preserves paintModal & Light rarity/track tint
	if DH and ns.Theme and type(ns.Theme.SetMode) == "function" then
		local origMode = ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
		ns.Theme.SetMode("dark", true)
		DH.Show()
		local st = DH.GetState and DH.GetState()
		local f = st and st.frame
		check(f ~= nil and f.titleFs ~= nil, "H-LIST-19: DisenchantHelper window built with titleFs")
		ns.Theme.SetMode("light", true)
		if f and f.titleFs and f.titleFs.GetTextColor then
			local tr, tg, tb = f.titleFs:GetTextColor()
			check((tr or 1) < 0.5 and (tg or 1) < 0.5 and (tb or 1) < 0.5,
				string.format("H-LIST-19: Light Mode updates DisenchantHelper titleFs to dark ink (got %.2f,%.2f,%.2f)",
					tr or -1, tg or -1, tb or -1))
		end
		DH.Hide()
		ns.Theme.SetMode(origMode, true)
	end

	-- 29d. Shopping Cart Header Scoped Quick Refresh (icon-only 26x26 button + recursive real-catalog collector)
	do
		local sp = app.ui and app.ui.shopPanel
		check(sp ~= nil and sp.quickRefreshBtn ~= nil, "Cart header exposes icon-only quickRefreshBtn")
		check(sp.quickRefreshBtn:GetWidth() == 26 and sp.quickRefreshBtn:GetHeight() == 26
			and (sp.quickRefreshBtn:GetText() or "") == "",
			"Cart quickRefreshBtn is 26x26 icon-only with no text label")
		check(type(app.collectCartQuickRefreshItems) == "function" and type(app.refreshCartQuickPrices) == "function",
			"Cart quick refresh collector & runner exposed on app")
		local prevRaw, prevAct = app.rawUnifiedShoppingRows, app.activeShoppingRows
		local prevSL, prevWT, prevSP = MerchantMasterDB.shoppingList, MerchantMasterDB.writTurnInQueue, MerchantMasterDB.spreadQueue
		app.rawUnifiedShoppingRows, app.activeShoppingRows = {}, {}
		MerchantMasterDB.shoppingList = { { itemID = 250516, qty = 1 } }
		MerchantMasterDB.writTurnInQueue = { [264049] = 1 }
		MerchantMasterDB.spreadQueue = { ["spell:7156"] = 1 }
		local ids = app.collectCartQuickRefreshItems()
		local seen = {}
		for _, id in ipairs(ids) do seen[id] = true end
		check(seen[250516] and seen[2840] and seen[2770] and seen[264049] and seen[7048],
			"Cart quick refresh collector walks real {itemID,qty} tuple catalog, writTurnInQueue, and spreadQueue 'spell:' keys")

		-- Cycle 2 Finding #2: Classic AuctionFrame (hasModern=false) dims Cart quickRefreshBtn & explains modern AH requirement
		local prevCAH, prevAHF, prevAF = _G.C_AuctionHouse, _G.AuctionHouseFrame, _G.AuctionFrame
		local prevPrint = _G.print
		local classicMsgs, classicTip = {}, {}
		local gt = _G.GameTooltip
		local prevSetOwner, prevAddLine = gt and gt.SetOwner, gt and gt.AddLine
		if gt then
			function gt:SetOwner(...) classicTip = {}; if prevSetOwner then return prevSetOwner(self, ...) end end
			function gt:AddLine(txt, ...) classicTip[#classicTip + 1] = tostring(txt or ""); if prevAddLine then return prevAddLine(self, txt, ...) end end
		end
		_G.print = function(msg) classicMsgs[#classicMsgs + 1] = tostring(msg or "") end
		_G.C_AuctionHouse = nil
		if prevAHF and prevAHF.Hide then prevAHF:Hide() end
		_G.AuctionFrame = { IsShown = function() return true end }
		sp.updateQuickRefreshButton()
		check(sp.quickRefreshBtn._ahOpen == false and sp.quickRefreshBtn:GetAlpha() < 0.9,
			"Cycle 2 #2: Classic AuctionFrame (hasModern=false) dims Cart quickRefreshBtn and marks _ahOpen=false")
		sp.quickRefreshBtn:GetScript("OnEnter")(sp.quickRefreshBtn)
		local hasModernTip = false
		for _, ln in ipairs(classicTip) do
			if ln:find("Quick Refresh requires the modern Auction House.", 1, true) then hasModernTip = true end
		end
		check(hasModernTip, "Cycle 2 #2: Classic AuctionFrame tooltip explains 'Quick Refresh requires the modern Auction House.'")
		sp.quickRefreshBtn:GetScript("OnLeave")(sp.quickRefreshBtn)
		local okClassic, errClassic = app.refreshCartQuickPrices()
		check(okClassic == false and errClassic == "ah_closed"
			and #classicMsgs >= 1 and classicMsgs[#classicMsgs]:find("Quick Refresh requires the modern Auction House.", 1, true) ~= nil,
			"Cycle 2 #2: Clicking Cart Quick Refresh on Classic AuctionFrame prints 'Quick Refresh requires the modern Auction House.'")
		if gt then gt.SetOwner, gt.AddLine = prevSetOwner, prevAddLine end
		_G.print = prevPrint
		_G.C_AuctionHouse, _G.AuctionHouseFrame, _G.AuctionFrame = prevCAH, prevAHF, prevAF

		app.rawUnifiedShoppingRows, app.activeShoppingRows = prevRaw, prevAct
		MerchantMasterDB.shoppingList, MerchantMasterDB.writTurnInQueue, MerchantMasterDB.spreadQueue = prevSL, prevWT, prevSP
	end

	-- 30. Vendor-vs-AH Overpay Alert, Unified 4-Stage Refresh + Dynamic Rebalance, Footer Honored Cycle & Pill-Only Collection UI
	do
		local of = app.orderFlow
		local prevHonored = MerchantMasterDB.vendorHonoredDiscount
		local prevBarter = MerchantMasterDB.barteringOverride
		local prevMode = ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
		local origGetMarket = ns.GetItemMarketPrice
		local origStartComm = _G.C_AuctionHouse and _G.C_AuctionHouse.StartCommoditiesPurchase
		local origCancelComm = _G.C_AuctionHouse and _G.C_AuctionHouse.CancelCommoditiesPurchase
		local origMoney = _G.GetMoney
		local wasAHShown = _G.AuctionHouseFrame and _G.AuctionHouseFrame.IsShown and _G.AuctionHouseFrame:IsShown()

		MerchantMasterDB.vendorHonoredDiscount = false
		MerchantMasterDB.barteringOverride = 0
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		local mockMkt = {}
		ns.GetItemMarketPrice = function(id)
			if mockMkt[id] ~= nil then return mockMkt[id], "Live AH" end
			return origGetMarket(id)
		end

		-- A. Unrefreshed AH Vendor-Overpay Alert (Silken Thread 4291: AH 7s vs Vendor 5s -> hard-blocks buy & alerts!)
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Silken Thread", itemID = 4291, qty = 10, ahUnitPrice = 700, isVendor = false },
		}, { title = "Vendor Overpay Guard", ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
		app.enterOrderFlowMode("ah")
		_G.AuctionHouseFrame:Show()
		modal.Render()

		local ahSt1 = of.GetState().stages.ah
		local thIt = ahSt1.items[1]
		check(thIt and thIt.vendorCheaperAlert == true and thIt.priceAlert == "vendor_cheaper"
			and thIt.vendorUnitPrice == 500 and thIt.vendorOverpayCopper == 200,
			"Unrefreshed AH Silken Thread at 7s triggers vendorCheaperAlert (vendor=5s, overpay=2s)")
		local pillRaw1 = modal.rows[1].cells.status:GetText() or ""
		local pillClean1 = pillRaw1:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		check(pillClean1 == "VEND!",
			"AH row displays 'VEND!' status pill when AH price exceeds vendor price, got: " .. tostring(pillRaw1))
		local paAlert = cb.GetPrimaryAction()
		local caAlert = cb.GetCancelAction()
		check(paAlert and paAlert.action == "move_to_vendor" and paAlert.label == "Move -> Vendor" and paAlert.state == "vendor_alert",
			"Primary action switches to Move -> Vendor on vendor_cheaper alert")
		check(caAlert and caAlert.action == "open_in_ah" and caAlert.label == "Open in AH",
			"Secondary action keeps Open in AH fallback on vendor_cheaper alert")
		check(modal.buyBtn:GetWidth() == 132 and modal.markBtn:GetWidth() == 100 and modal.nextBtn:GetWidth() == 88,
			"ah_vendor_alert Spotlight sizes Move -> Vendor (132px), Open in AH (100px), Next (88px) cleanly")

		local okDirect, errDirect = cb.StartDirectBuy()
		check(okDirect == false and errDirect == "vendor_cheaper" and of.GetState().noticeKind == "danger",
			"StartDirectBuy refuses accidental AH buy on vendor_cheaper alert")

		-- Commodity quote arrival at 7s when vendor is 5s cancels server quote & alerts immediately
		local cancelCommCalls = 0
		if _G.C_AuctionHouse then
			_G.C_AuctionHouse.CancelCommoditiesPurchase = function() cancelCommCalls = cancelCommCalls + 1 end
		end
		_G.GetMoney = function() return 1000000 end
		ahSt1.directBuy = {
			index = 1, itemID = 4291, kind = "commodity", state = "quoting",
			qty = 10, maxBuyUnit = 800, startedAt = time(),
		}
		fireEvent("COMMODITY_PRICE_UPDATED", 700, 7000)
		check(cancelCommCalls >= 1 and ahSt1.directBuy == nil and thIt.vendorCheaperAlert == true
			and of.GetState().noticeKind == "danger",
			"COMMODITY_PRICE_UPDATED cancels commodity quote and emits danger alert when AH quotes 7s vs 5s vendor")

		-- Clicking primary Move -> Vendor button shifts Silken Thread to Stage 3 Vendor
		local okMove, errMove = cb.ExecutePrimaryAction()
		check(okMove == true and errMove == nil and #of.GetState().stages.ah.items == 0
			and #of.GetState().stages.vendor.items == 1 and of.GetState().stages.vendor.items[1].itemID == 4291,
			"ExecutePrimaryAction moves overpaying AH Silken Thread cleanly into Stage 3 Vendor")

		-- B. Unified 4-Stage Footer Refresh + footerInfoBtn Honored Cycle + Dynamic AH <-> Vendor Switching
		mockMkt[4291] = 350 -- Live/market AH drops to 3s50c (< 5s vendor)
		of.LoadFromShoppingRows({
			{ name = "Crystal Vial", itemID = 8925, qty = 8, isVendor = true, vendorUnitPrice = 500 },
			{ name = "Silken Thread", itemID = 4291, qty = 6, isVendor = true, vendorUnitPrice = 500 },
			{ isMainRow = true, name = "Silk Mantle", itemID = 7062, spellID = 3856, prof = "tailoring", qty = 1, sourceKind = "craft_order",
				reagents = { { itemID = 4291, name = "Silken Thread", qty = 1 } } },
		}, {
			title = "Unified Refresh & Dynamic Switch",
			ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end,
		})

		-- Verify Refresh + footerInfoBtn appear across all stages (ah, collect, vendor, craft)
		app.enterOrderFlowMode("vendor")
		modal.Render()
		check(modal.collectRefreshBtn:IsShown() and modal.collectRefreshBtn:IsEnabled() and modal.collectRefreshBtn:GetText() == "Refresh",
			"Unified Refresh button is shown and enabled on Stage 3 (Vendor)")
		check(modal.footerInfoBtn:IsShown() and (modal.footerInfoBtn:GetText() or ""):find("Vendor:", 1, true) ~= nil,
			"footerInfoBtn displays Vendor discount formula on Stage 3 (Vendor)")

		-- Clicking footerInfoBtn cycles Honored discount (false -> nil -> true)
		local preCycle = MerchantMasterDB.vendorHonoredDiscount
		modal.footerInfoBtn:Click("LeftButton")
		check(MerchantMasterDB.vendorHonoredDiscount ~= preCycle,
			"Clicking footerInfoBtn cycles MerchantMasterDB.vendorHonoredDiscount")
		MerchantMasterDB.vendorHonoredDiscount = false
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end

		-- RefreshAllStages moves Silken Thread (3s50c AH < 5s Vendor) from Vendor -> AH, keeping Crystal Vial (5s Vendor) in Vendor
		mockMkt[8925] = 650 -- Crystal Vial 6s50c on AH -> stays in Vendor
		of.RefreshAllStages({ skipAHScan = true, skipLiveScan = true, useScannedMarket = true })
		local stAfterR1 = of.GetState()
		check(#stAfterR1.stages.ah.items == 1 and stAfterR1.stages.ah.items[1].itemID == 4291
			and stAfterR1.stages.ah.items[1].targetUnit == 350,
			"RefreshAllStages switches Silken Thread from Vendor -> AH when market drops to 3s50c")
		check(#stAfterR1.stages.vendor.items == 1 and stAfterR1.stages.vendor.items[1].itemID == 8925,
			"Crystal Vial remains in Vendor when AH (6s50c) exceeds 5s vendor price")

		-- Now AH price spikes to 7s and user clicks Refresh -> moves back AH -> Vendor cleanly even when stale liveUnit existed!
		mockMkt[4291] = 700
		of.RefreshAllStages({ skipAHScan = true, skipLiveScan = true, useScannedMarket = true })
		local stAfterR2 = of.GetState()
		check(#stAfterR2.stages.ah.items == 0 and #stAfterR2.stages.vendor.items == 2,
			"RefreshAllStages moves Silken Thread back AH -> Vendor when market rises to 7s")

		-- Verify footer buttons also show cleanly on Stage 1 (AH) and Stage 4 (Craft)
		app.enterOrderFlowMode("craft")
		modal.Render()
		check(modal.collectRefreshBtn:IsShown() and modal.footerInfoBtn:IsShown()
			and (modal.footerInfoBtn:GetText() or ""):find("Craft:", 1, true) ~= nil,
			"Unified Refresh & Craft status footer shown cleanly on Stage 4 (Craft)")

		-- C. Collection Pill-Only UI, Full Unclipped Counts, Alt Name, Light Contrast & Scroll Wheel
		of.LoadFromShoppingRows({
			{ name = "Done Silk", itemID = 79501, qty = 0, ownedUsed = 12, ahUnitPrice = 100 },
			{ name = "Mail Ore", itemID = 79502, qty = 0, ownedUsed = 180, ahUnitPrice = 100 },
			{ name = "Bank Leather", itemID = 79503, qty = 0, ownedUsed = 1200, ahUnitPrice = 100 },
			{ name = "Alt Herb", itemID = 79504, qty = 0, ownedUsed = 40, ahUnitPrice = 100 },
			{ name = "Multi Alt Dust", itemID = 79505, qty = 0, ownedUsed = 25, ahUnitPrice = 100 },
		}, {
			title = "Collect Pill Parity Test",
			ownershipProvider = function(id)
				if id == 79501 then return { bags = 12, bank = 0, mail = 0, alts = {} } end
				if id == 79502 then return { bags = 0, bank = 0, mail = 180, alts = {} } end
				if id == 79503 then return { bags = 0, bank = 1200, mail = 0, alts = {} } end
				if id == 79504 then return { bags = 0, bank = 0, mail = 0, alts = { { name = "Bankalt-Forever", location = "Bank", qty = 40 } } } end
				if id == 79505 then return { bags = 0, bank = 0, mail = 0, alts = {
					{ name = "Aldric", location = "Bags", qty = 15 },
					{ name = "Zuljin", location = "Bank", qty = 10 },
				} } end
				return { bags = 0, bank = 0, mail = 0, alts = {} }
			end,
		})
		app.enterOrderFlowMode("collect")
		modal.Render()

		-- Simulate partial progress on Bank Leather (1000/1200) to verify dynamic count column expansion
		for _, cit in ipairs(of.GetState().stages.collect.items) do
			if cit.itemID == 79503 and cit.source == "bank" then
				cit.collected = 1000
				cit.remaining = 200
			end
		end
		modal.Render()

		local seenPills, needWidths, pillRaws = {}, {}, {}
		for ri = 1, 5 do
			local row = modal.rows[ri]
			check(row:IsShown(), "Collect row " .. ri .. " is shown")
			check(not row.cells.live:IsShown() and (row.cells.live:GetText() or "") == "",
				"Collect row " .. ri .. " hides duplicate live text (pill only)")
			local pillRaw = row.cells.status:GetText() or ""
			local pillTxt = pillRaw:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
			seenPills[pillTxt] = row
			pillRaws[pillTxt] = pillRaw
			needWidths[pillTxt] = row.cells.need:GetWidth()
		end
		check(seenPills["Mail"] ~= nil and seenPills["Bank"] ~= nil and seenPills["Bankalt"] ~= nil
			and seenPills["Aldric +1"] ~= nil and seenPills["DONE"] ~= nil,
			"Collect rows show pill statuses DONE, Mail, Bank, Bankalt, and Aldric +1")
		check(pillRaws["Mail"]:find("|cff1c222b", 1, true) ~= nil,
			"Mail white pill uses dark contrast text '|cff1c222b'")
		check((needWidths["Mail"] or 0) >= 54 and (needWidths["Bank"] or 0) >= 68,
			string.format("Collect count columns expand dynamically so '180/180' / '1200/1200' never truncate (Mail=%s, Bank=%s)",
				tostring(needWidths["Mail"]), tostring(needWidths["Bank"])))

		-- Collect Spotlight under Light Mode must NOT render white |cffffffffMail|r text!
		ns.Theme.SetMode("light", true)
		local prevAtMail = app.atMailbox
		local prevMF = _G.MailFrame
		local testMF = CreateFrame("Frame", nil, UIParent)
		testMF:Show()
		_G.MailFrame = testMF
		app.atMailbox = true
		of.OnMailShow()
		for ci, cit in ipairs(of.GetState().stages.collect.items) do
			if cit.source == "mail" then
				of.SelectCollectItem(ci)
				break
			end
		end
		modal.Render()
		local spotMailVal = (modal.spotExpectedFs and modal.spotExpectedFs:GetText()) or ""
		check(spotMailVal:find("Mail", 1, true) ~= nil and spotMailVal:find("|cffffffff", 1, true) == nil,
			"Collect Spotlight Mail value uses dark-ink contrast in Light Mode (got: " .. tostring(spotMailVal) .. ")")
		check(modal.rows[1]:GetScript("OnMouseWheel") ~= nil, "Collect rows forward OnMouseWheel for list scrolling")
		testMF:Hide()
		_G.MailFrame = prevMF
		app.atMailbox = prevAtMail
		of.OnMailClosed()

		ns.Theme.SetMode(prevMode, true)
		if _G.AuctionHouseFrame then
			if wasAHShown then _G.AuctionHouseFrame:Show() else _G.AuctionHouseFrame:Hide() end
		end
		_G.GetMoney = origMoney
		if _G.C_AuctionHouse then
			_G.C_AuctionHouse.StartCommoditiesPurchase = origStartComm
			_G.C_AuctionHouse.CancelCommoditiesPurchase = origCancelComm
		end
		ns.GetItemMarketPrice = origGetMarket
		MerchantMasterDB.vendorHonoredDiscount = prevHonored
		MerchantMasterDB.barteringOverride = prevBarter
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
	end

	-- 31. Trade Strip Fast Collect All from Mail (AutoLootMailItem homogeneous mails, bottom-up ties, 0.02s step, scan & resync deferral)
	do
		local of = app.orderFlow
		local origNum = _G.GetInboxNumItems
		local origHdr = _G.GetInboxHeaderInfo
		local origInv = _G.GetInboxInvoiceInfo
		local origItem = _G.GetInboxItem
		local origLink = _G.GetInboxItemLink
		local origTake = _G.TakeInboxItem
		local origAuto = _G.AutoLootMailItem
		local origTimer = _G.C_Timer
		local origGetContSlots = _G.C_Container and _G.C_Container.GetContainerNumSlots
		local origGetContInfo = _G.C_Container and _G.C_Container.GetContainerItemInfo
		local origMF = _G.MailFrame
		local origMH = ns.MailHelper
		local origScanOpen = of.ScanOpenMailbox
		local origQueueScan = app.QueueMailboxScan

		local fastBags = {}
		local fastTimers = {}
		local autoLootLog, takeItemLog = {}, {}
		local scanMailboxCalls, queueScanReasons = 0, {}

		if _G.C_Container then
			_G.C_Container.GetContainerNumSlots = function(b) return (b == 0) and 16 or 0 end
			_G.C_Container.GetContainerItemInfo = function(b, s)
				local sl = (b == 0) and fastBags[s] or nil
				if not sl then return nil end
				return { itemID = sl.id, stackCount = sl.qty, isLocked = false }
			end
		end
		_G.C_Timer = {
			After = function(sec, fn) fastTimers[#fastTimers + 1] = { sec = sec, fn = fn } end,
		}
		local function addFastBag(id, qty)
			for s = 1, 16 do
				if not fastBags[s] then
					fastBags[s] = { id = id, qty = qty }
					app.bagCountsDirty = true
					return
				end
			end
		end

		local fInbox = {
			-- #1: Gold + 2x Silken Thread -> NOT safe for AutoLootMailItem (money > 0), uses TakeInboxItem
			{ sender = "Alt", subject = "Gold + Thread", cod = 0, money = 5000, hasItem = 2, atts = {
				[1] = { name = "Silken Thread", id = 4291, count = 20 },
				[2] = { name = "Silken Thread", id = 4291, count = 20 },
			} },
			-- #2: Mixed -> NOT homogeneous, uses TakeInboxItem
			{ sender = "Alt", subject = "Mixed", cod = 0, money = 0, hasItem = 2, atts = {
				[1] = { name = "Crystal Vial", id = 8925, count = 10 },
				[2] = { name = "Silken Thread", id = 4291, count = 15 },
			} },
			-- #3: Homogeneous 3x20 = 60 Silken Thread (<= remNeed) -> AutoLootMailItem in 1 call!
			{ sender = "Auction House", subject = "Won: Silken Thread", cod = 0, money = 0, hasItem = 3, atts = {
				[1] = { name = "Silken Thread", id = 4291, count = 20 },
				[2] = { name = "Silken Thread", id = 4291, count = 20 },
				[3] = { name = "Silken Thread", id = 4291, count = 20 },
			} },
		}
		_G.GetInboxNumItems = function() return #fInbox, #fInbox end
		_G.GetInboxHeaderInfo = function(i)
			local m = fInbox[i]
			if not m then return end
			return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, m.hasItem, false, false
		end
		_G.GetInboxInvoiceInfo = function() return nil end
		_G.GetInboxItem = function(i, s)
			local m = fInbox[i]; local a = m and m.atts and m.atts[s]
			if not a then return nil end
			return a.name, a.id, 132903, a.count, 1, true
		end
		_G.GetInboxItemLink = function(i, s)
			local m = fInbox[i]; local a = m and m.atts and m.atts[s]
			return a and ("|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
		end
		_G.AutoLootMailItem = function(i)
			autoLootLog[#autoLootLog + 1] = i
			local m = fInbox[i]
			if not m then return end
			for s = 1, 16 do
				local a = m.atts and m.atts[s]
				if a then addFastBag(a.id, a.count); m.atts[s] = nil end
			end
			table.remove(fInbox, i)
		end
		_G.TakeInboxItem = function(i, s)
			takeItemLog[#takeItemLog + 1] = { mailIdx = i, attachIdx = s }
			local m = fInbox[i]; local a = m and m.atts and m.atts[s]
			if a then
				addFastBag(a.id, a.count)
				m.atts[s] = nil
				local hasL = false
				for _ in pairs(m.atts) do hasL = true break end
				if not hasL and (m.money or 0) == 0 then table.remove(fInbox, i) end
			end
		end
		of.ScanOpenMailbox = function(...)
			scanMailboxCalls = scanMailboxCalls + 1
			return origScanOpen(...)
		end
		app.QueueMailboxScan = function(reason)
			queueScanReasons[#queueScanReasons + 1] = reason
		end
		ns.MailHelper = { IsActive = function() return false end }

		local fMF = CreateFrame("Frame", nil, UIParent)
		fMF:Show()
		_G.MailFrame = fMF
		app.atMailbox = true

		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Silken Thread", itemID = 4291, qty = 0, ownedUsed = 115, ahUnitPrice = 500 },
		}, {
			title = "Fast Collect All Mail",
			ownershipProvider = function(id)
				if id == 4291 then return { bags = 0, bank = 0, mail = 115, alts = {} } end
				return { bags = 0, bank = 0, mail = 0, alts = {} }
			end,
		})
		of.SetActiveStage("collect")
		of.OnMailShow()

		-- Manual Take 1x stays single-stack TakeInboxItem (never AutoLootMailItem)
		autoLootLog, takeItemLog = {}, {}
		local okManual = of.CollectFromMail(1)
		check(okManual == true and #autoLootLog == 0 and #takeItemLog == 1,
			"Manual CollectFromMail ('Take 1x') strictly uses single-stack TakeInboxItem (no AutoLootMailItem)")
		check(takeItemLog[1].mailIdx == 3,
			string.format("Bottom-up tie-breaking picks highest mailIdx (#3 vs #1 for 20x), got mailIdx=%s", tostring(takeItemLog[1].mailIdx)))
		of.OnBagUpdateDelayed()

		-- Reset with Mail #3 homogeneous 3x20 = 60, Mail #1 money=5000, Mail #2 mixed (15x)
		fastBags = {}
		app.bagCountsDirty = true
		fInbox = {
			{ sender = "Alt", subject = "Gold + Thread", cod = 0, money = 5000, hasItem = 2, atts = {
				[1] = { name = "Silken Thread", id = 4291, count = 20 },
				[2] = { name = "Silken Thread", id = 4291, count = 20 },
			} },
			{ sender = "Alt", subject = "Mixed", cod = 0, money = 0, hasItem = 2, atts = {
				[1] = { name = "Crystal Vial", id = 8925, count = 10 },
				[2] = { name = "Silken Thread", id = 4291, count = 15 },
			} },
			{ sender = "Auction House", subject = "Won: Silken Thread", cod = 0, money = 0, hasItem = 3, atts = {
				[1] = { name = "Silken Thread", id = 4291, count = 20 },
				[2] = { name = "Silken Thread", id = 4291, count = 20 },
				[3] = { name = "Silken Thread", id = 4291, count = 20 },
			} },
		}
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Silken Thread", itemID = 4291, qty = 0, ownedUsed = 115, ahUnitPrice = 500 },
		}, {
			title = "Fast Collect All Mail Batch",
			ownershipProvider = function(id)
				if id == 4291 then return { bags = 0, bank = 0, mail = 115, alts = {} } end
				return { bags = 0, bank = 0, mail = 0, alts = {} }
			end,
		})
		of.SetActiveStage("collect")
		of.OnMailShow()

		autoLootLog, takeItemLog, fastTimers, queueScanReasons = {}, {}, {}, {}
		scanMailboxCalls = 0
		local okBatch = of.CollectAllAtCurrentSource()
		check(okBatch == true and #autoLootLog == 1 and autoLootLog[1] == 3 and #takeItemLog == 0,
			"CollectAll from Mail uses single AutoLootMailItem(3) call for homogeneous 3x20 mail")
		check(scanMailboxCalls <= 1,
			"CollectAll step 1 avoids redundant multi-scans (got " .. tostring(scanMailboxCalls) .. ")")

		local scansBeforeUpdates = scanMailboxCalls
		-- Fire MAIL_INBOX_UPDATE while pendingTake is active: must NOT call ScanOpenMailbox
		of.OnMailInboxUpdate()
		check(scanMailboxCalls == scansBeforeUpdates,
			"OnMailInboxUpdate during CollectAll skips redundant full inbox scan")

		-- Fire OnBagUpdateDelayed -> reconciles 60x, schedules <=0.05s step without ScanOpenMailbox!
		of.OnBagUpdateDelayed()
		local stepTimer = nil
		for _, t in ipairs(fastTimers) do
			if (t.sec or 99) <= 0.1 then stepTimer = t; break end
		end
		check(scanMailboxCalls == scansBeforeUpdates and stepTimer ~= nil and stepTimer.sec <= 0.05,
			string.format("OnBagUpdateDelayed during CollectAll skips inbox scan and schedules <=0.05s step (sec=%s, scans=%d)",
				tostring(stepTimer and stepTimer.sec), scanMailboxCalls))

		-- Drain remaining 3 steps (Mail #1 slot 2, Mail #1 slot 1, Mail #2 slot 2 -> done!)
		for stepIdx = 1, 6 do
			if not of.IsCollectAllActive() then break end
			local pend = {}
			for _, t in ipairs(fastTimers) do
				if (t.sec or 99) <= 0.1 then pend[#pend + 1] = t end
			end
			fastTimers = {}
			for _, t in ipairs(pend) do t.fn() end
			if of.IsCollectAllActive() then of.OnBagUpdateDelayed() end
		end
		local colStFast = of.GetState().stages.collect.items[1]
		check(not of.IsCollectAllActive() and colStFast.collected == 115 and colStFast.remaining == 0 and colStFast.status == "done",
			string.format("Fast CollectAll finished 115/115 Silken Thread across homogeneous + gold + mixed mails (collected=%s)", tostring(colStFast and colStFast.collected)))
		check(#autoLootLog == 1 and #takeItemLog == 3,
			string.format("Expected 1 AutoLoot + 3 TakeInboxItem calls (instead of 6 single takes); got auto=%d take=%d", #autoLootLog, #takeItemLog))
		check(#queueScanReasons >= 1 and queueScanReasons[#queueScanReasons] == "settled",
			"StopCollectAll flushes settled mailbox scan once upon completion")

		fMF:Hide()
		_G.MailFrame = origMF
		app.atMailbox = false
		of.OnMailClosed()
		of.ScanOpenMailbox = origScanOpen
		app.QueueMailboxScan = origQueueScan
		ns.MailHelper = origMH
		_G.GetInboxNumItems = origNum
		_G.GetInboxHeaderInfo = origHdr
		_G.GetInboxInvoiceInfo = origInv
		_G.GetInboxItem = origItem
		_G.GetInboxItemLink = origLink
		_G.TakeInboxItem = origTake
		_G.AutoLootMailItem = origAuto
		_G.C_Timer = origTimer
		if _G.C_Container then
			_G.C_Container.GetContainerNumSlots = origGetContSlots
			_G.C_Container.GetContainerItemInfo = origGetContInfo
		end
	end

	-- 32. GetBarteringRank misses cache, footerInfoBtn active-scan guard, and RebalanceVendorVsAH Honored restore
	do
		local origCTraits = _G.C_Traits
		local origMktPrice = ns.GetItemMarketPrice
		local origGetQR = ns.MarketScan and ns.MarketScan.GetQuickRefreshState
		local origHonored = MerchantMasterDB and MerchantMasterDB.vendorHonoredDiscount
		local traitCalls = 0
		_G.C_Traits = {
			GetConfigIDByTreeID = function() traitCalls = traitCalls + 1; return 99 end,
			GetTreeNodes = function() return { 1 } end,
			GetNodeInfo = function() return { entryIDs = { 2 }, activeRank = 0 } end,
			GetEntryInfo = function() return { definitionID = 3 } end,
			GetDefinitionInfo = function() return { spellID = 999999 } end,
		}
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		local r1 = ns.GetBarteringRank()
		local r2 = ns.GetBarteringRank()
		check(r1 == 0 and r2 == 0 and traitCalls == 1,
			"GetBarteringRank caches 0 when C_Traits is present and does not find Bartering (calls=" .. tostring(traitCalls) .. ")")
		_G.C_Traits = origCTraits
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end

		local of = app.orderFlow
		of.ClearSavedState()
		ns.GetItemMarketPrice = function(id)
			if id == 4291 then return 420, "Live AH" end
			return origMktPrice(id)
		end
		MerchantMasterDB.vendorHonoredDiscount = false
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		of.LoadFromShoppingRows({
			{ name = "Silken Thread", itemID = 4291, qty = 10, ahUnitPrice = 420, isVendor = false },
		}, { title = "Rebalance Honored Check", ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
		app.enterOrderFlowMode("ah")
		if of.RebalanceVendorVsAH then of.RebalanceVendorVsAH() end
		local stReb = of.GetState().stages.ah
		local rodIt = stReb.items[1]
		local origTarget = rodIt and rodIt.targetUnit
		local capOff = rodIt and rodIt.maxBuyUnit
		MerchantMasterDB.vendorHonoredDiscount = true
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		if of.RebalanceVendorVsAH then of.RebalanceVendorVsAH() end
		local capOn = stReb.items[1] and stReb.items[1].maxBuyUnit
		MerchantMasterDB.vendorHonoredDiscount = false
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		if of.RebalanceVendorVsAH then of.RebalanceVendorVsAH() end
		local backIt = stReb.items[1]
		check(backIt and backIt.targetUnit == origTarget and capOff ~= nil and capOn ~= nil and capOn < capOff and backIt.maxBuyUnit == capOff,
			string.format("RebalanceVendorVsAH preserves targetUnit and restores maxBuyUnit across Honored toggle (orig=%s back=%s capOff=%s capOn=%s)",
				tostring(origTarget), tostring(backIt and backIt.targetUnit), tostring(capOff), tostring(capOn)))

		if ns.MarketScan then
			ns.MarketScan.GetQuickRefreshState = function(key)
				if key == "orderflow_refresh" then return { active = true, done = 1, total = 3 } end
				return nil
			end
		end
		local beforeClick = MerchantMasterDB.vendorHonoredDiscount
		modal.footerInfoBtn:Click("LeftButton")
		check(MerchantMasterDB.vendorHonoredDiscount == beforeClick,
			"footerInfoBtn ignores clicks while orderflow_refresh quick scan is active")
		if ns.MarketScan then ns.MarketScan.GetQuickRefreshState = origGetQR end
		MerchantMasterDB.vendorHonoredDiscount = origHonored
		if ns.InvalidateVendorDiscountCache then ns.InvalidateVendorDiscountCache() end
		ns.GetItemMarketPrice = origMktPrice
		of.ClearSavedState()
	end

	-- 33. Performance Regression: BAG_UPDATE + BAG_UPDATE_DELAYED resync dedup, Stage 4 sell-scan deferral & hidden OrderFlow deferral
	do
		local of = app.orderFlow
		local origNumSlots = _G.C_Container and _G.C_Container.GetContainerNumSlots
		local origItemInfo = _G.C_Container and _G.C_Container.GetContainerItemInfo
		local origDoesExist = _G.C_Item and _G.C_Item.DoesItemExist
		local origIsBound = _G.C_Item and _G.C_Item.IsBound
		local origIsSellValid = _G.C_AuctionHouse and _G.C_AuctionHouse.IsSellItemValid
		local origTimer = _G.C_Timer
		local queuedTimers = {}
		local slotPassCalls = 0
		local bagItems = { [1001] = 2, [2001] = 1 }

		_G.C_Timer = {
			After = function(_, fn)
				if type(fn) == "function" then
					queuedTimers[#queuedTimers + 1] = fn
				end
			end,
		}
		if _G.C_Item then
			_G.C_Item.DoesItemExist = function() return true end
			_G.C_Item.IsBound = function() return false end
		end
		if _G.C_AuctionHouse then
			_G.C_AuctionHouse.IsSellItemValid = function() return true end
		end
		if _G.C_Container then
			_G.C_Container.GetContainerNumSlots = function(b)
				if b == 0 then slotPassCalls = slotPassCalls + 1 end
				return b == 0 and 2 or 0
			end
			_G.C_Container.GetContainerItemInfo = function(b, s)
				if b ~= 0 then return nil end
				if s == 1 and (bagItems[1001] or 0) > 0 then
					return { itemID = 1001, stackCount = bagItems[1001], hyperlink = "|Hitem:1001|h[Craft Mat]|h", isBound = false }
				elseif s == 2 and (bagItems[2001] or 0) > 0 then
					return { itemID = 2001, stackCount = bagItems[2001], hyperlink = "|Hitem:2001|h[Output Item]|h", isBound = false }
				end
				return nil
			end
		end

		local mmEvFrame
		for _, f in ipairs(frames) do
			if f._events and f._events["BAG_UPDATE"] and f._events["BAG_UPDATE_DELAYED"] and f ~= modal then
				mmEvFrame = f
				break
			end
		end
		check(mmEvFrame ~= nil, "33a: Found main MerchantMaster BAG_UPDATE / BAG_UPDATE_DELAYED event frame")

		-- Fire BAG_UPDATE (queues 0s timer) then BAG_UPDATE_DELAYED immediately; drain queued timer -> must scan bags ONCE total
		of.ClearSavedState()
		queuedTimers = {}
		slotPassCalls = 0
		bagItems[1001] = 4
		mmEvFrame:GetScript("OnEvent")(mmEvFrame, "BAG_UPDATE", 0)
		check(#queuedTimers == 1, "33a: BAG_UPDATE queues 1 deferred bag resync timer")
		mmEvFrame:GetScript("OnEvent")(mmEvFrame, "BAG_UPDATE_DELAYED")
		local afterDelayedCalls = slotPassCalls
		for _, fn in ipairs(queuedTimers) do fn() end
		check(afterDelayedCalls >= 1 and slotPassCalls == afterDelayedCalls,
			string.format("33a: BAG_UPDATE_DELAYED cancels pending BAG_UPDATE timer so drained timer does 0 extra scans (%d -> %d)",
				afterDelayedCalls, slotPassCalls))

		-- Stage 4 craft OnBagUpdateDelayed defers sell-stage scan until AH/Merchant opens
		of.LoadFromShoppingRows({
			{ name = "Crafted Output", itemID = 2001, qty = 0, ownedUsed = 1, isCraft = true, spellID = 999001, reagents = { { itemID = 1001, qty = 1 } }, sellChannel = "ah" },
		}, { title = "Perf Defer Check", ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
		of.GetState().stages.sell.items = {
			{ itemID = 2001, name = "Output Item", channel = "ah", totalQty = 5, remaining = 5, soldQty = 0, inBags = 0, status = "pending" },
		}
		of.SetActiveStage("craft")
		modal:Show()
		app._ahBuyingMode = true
		slotPassCalls = 0
		bagItems[2001] = 3
		of.OnBagUpdateDelayed()
		local stCraft = of.GetState()
		check(stCraft.stages.sell._sellBagsDirty == true and stCraft.stages.sell.items[1].inBags == 0,
			"33b: Stage 4 craft OnBagUpdateDelayed skips sell bag scan and flags _sellBagsDirty=true")
		of.OnAuctionHouseShow()
		check(stCraft.stages.sell._sellBagsDirty == nil and stCraft.stages.sell.items[1].inBags == 3,
			"33b: Opening AH flushes _sellBagsDirty and updates sell.inBags=3, got " .. tostring(stCraft.stages.sell.items[1].inBags))
		of.OnAuctionHouseClosed()

		-- Hidden + idle OrderFlow skips OnBagUpdateDelayed on BAG_UPDATE_DELAYED until reopened
		of.SetActiveStage("craft")
		modal:Hide()
		app._ahBuyingMode = false
		of.GetState().env.atVendor = false
		of.GetState().env.atBank = false
		of.GetState().env.atMail = false
		of.GetState().env.atAH = false
		of.GetState().env.openProfKey = nil
		of.GetState().stages.vendor.pendingBuy = nil
		of.GetState().stages.sell.pendingVendorSell = nil
		of.GetState().stages.collect.pendingTake = nil
		bagItems[1001] = 7
		mmEvFrame:GetScript("OnEvent")(mmEvFrame, "BAG_UPDATE_DELAYED")
		check(of.GetState()._bagsDirtyWhileHidden == true,
			"33c: Hidden idle OrderFlow defers OnBagUpdateDelayed on BAG_UPDATE_DELAYED")
		app.enterOrderFlowMode("ah")
		check(of.GetState()._bagsDirtyWhileHidden == nil,
			"33c: Reopening OrderFlow flushes deferred _bagsDirtyWhileHidden")

		_G.C_Timer = origTimer
		if _G.C_Item then
			_G.C_Item.DoesItemExist = origDoesExist
			_G.C_Item.IsBound = origIsBound
		end
		if _G.C_AuctionHouse then
			_G.C_AuctionHouse.IsSellItemValid = origIsSellValid
		end
		if _G.C_Container then
			_G.C_Container.GetContainerNumSlots = origNumSlots
			_G.C_Container.GetContainerItemInfo = origItemInfo
		end
		of.ClearSavedState()
		modal:Hide()
		app._ahBuyingMode = false
	end

	-- 34. Regression: Non-commodity grouped lot qty, AH transit zero double-deduction, Moo->Crafter transfer, and RestoreState self-healing
	do
		local of = app.orderFlow
		local origCAH = _G.C_AuctionHouse
		local origCItem = _G.C_Item
		local origCCont = _G.C_Container
		local origCTimer = _G.C_Timer
		local origMoney = _G.GetMoney
		local origLegacy = _G.IsUsingLegacyAuctionClient
		local origMailF = _G.MailFrame
		local origAHF = _G.AuctionHouseFrame
		local origNumInbox = _G.GetInboxNumItems
		local origHdrInbox = _G.GetInboxHeaderInfo
		local origItemInbox = _G.GetInboxItem
		local origLinkInbox = _G.GetInboxItemLink
		local origGetItemCount = _G.GetItemCount
		local origLedger = _G.MerchantMasterLedgerDB
		local origCharsDB = MerchantMasterDB.chars
		local origOFState = MerchantMasterDB.orderFlowState
		local origCharKey = app.charKey
		local origChar = app.char
		local origMailboxItems = app.mailboxItems
		local origAtMail = app.atMail
		local origAtMailbox = app.atMailbox
		local origSearchAH34 = app.searchAH
		local origBagCountFn = app.getBagCountByID

		local testEcon34 = "Normal-Horde"
		local mooKey34 = "Normal-Horde-Forever-Moo Mongoose"
		local crafterKey34 = "Normal-Horde-Forever-Crafter Alpha"
		local bagCounts34 = {}
		local inbox34 = {}

		MerchantMasterDB.chars = {
			[mooKey34] = { name = "Moo Mongoose", realm = "Forever", faction = "Horde", economy = testEcon34, bags = {}, bank = {}, mail = {} },
			[crafterKey34] = { name = "Crafter Alpha", realm = "Forever", faction = "Horde", economy = testEcon34, bags = {}, bank = {}, mail = {} },
		}
		_G.MerchantMasterLedgerDB = { schema = 1, stats = { chars = {}, recon = {}, probe = { enabled = false, log = {} } }, days = {}, inTransitMail = {}, inventory = {}, lots = {}, pouches = {} }
		if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.Init then
			ns.Analytics.Store.Init()
		end

		app.charKey = mooKey34
		app.char = MerchantMasterDB.chars[mooKey34]
		app.mailboxItems = {}
		app.searchAH = function() return true end
		app.getBagCountByID = function(id) return bagCounts34[id] or 0 end
		_G.GetItemCount = function(id) return bagCounts34[id] or 0 end
		_G.GetMoney = function() return 10000000 end
		_G.IsUsingLegacyAuctionClient = function() return false end
		local pendingTimers34 = {}
		_G.C_Timer = { After = function(delay, fn) if type(fn) == "function" then pendingTimers34[#pendingTimers34 + 1] = { delay = delay, fn = fn } end end }
		_G.C_Container = {
			GetContainerNumSlots = function() return 0 end,
			GetContainerItemInfo = function() return nil end,
		}
		_G.C_Item = {
			GetItemMaxStackSizeByID = function(id)
				if id == 18986 then return 1 end
				return 20
			end,
			DoesItemExist = function() return false end,
		}
		local auctionInfoMap34 = {
			[91801] = { auctionID = 91801, itemID = 18986, buyoutAmount = 149998, quantity = 1 },
			[91802] = { auctionID = 91802, itemID = 18986, buyoutAmount = 149998, quantity = 1 },
			[91803] = { auctionID = 91803, itemID = 18986, buyoutAmount = 149998, quantity = 1 },
		}
		_G.C_AuctionHouse = {
			IsThrottledMessageSystemReady = function() return true end,
			GetNumItemSearchResults = function(key) return (key and key.itemID == 18986) and 1 or 0 end,
			GetItemSearchResultInfo = function(key, i)
				if key and key.itemID == 18986 and i == 1 then
					return { auctionID = 91801, buyoutAmount = 149998, quantity = 8, containsOwnerItem = false, totalNumberOfOwners = 3 }
				end
				return nil
			end,
			GetAuctionInfoByID = function(aid) return auctionInfoMap34[aid] end,
			PlaceBid = function() return true end,
		}
		if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end

		-- 34a: Grouped non-stackable item (18986, maxStack=1, info.quantity=8 -> lotQty=1, Buy 1x) & 3 sequential buys
		of.ClearSavedState()
		local rows34a = {
			{ isMainRow = true, mainGroupKey = "r34", name = "EZ-Thro Field Transporter: Gadgetzan", itemID = 260819, spellID = 1266932, prof = "engineering", qty = 3,
				sourceKind = "craft_order", sourceLabel = "Crafting Order",
				reagents = { { itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", qty = 1 } } },
			{ indent = 1, mainGroupKey = "r34", name = "Ultrasafe Transporter: Gadgetzan", itemID = 18986, qty = 3, ahUnitPrice = 149998, categoryName = "EZ-Thro Field Transporter: Gadgetzan", sourceKind = "craft_order", sourceLabel = "Crafting Order" },
		}
		of.LoadFromShoppingRows(rows34a, {
			title = "Transporter Grouping",
			ownershipProvider = function(id) return { bags = bagCounts34[id] or 0, bank = 0, mail = 0, alts = {} } end,
		})
		_G.AuctionHouseFrame:Show()
		app.enterOrderFlowMode("ah")
		ns.MarketScan.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 18986 })
		local ah34 = of.GetState().stages.ah
		local pa34 = cb.GetPrimaryAction()
		check(ah34.items[1].liveUnit == 149998 and ah34.items[1].liveAuctionQty == 1 and ah34.items[1].liveAvailQty == 8
			and ah34.items[1].overbuyStackWarning == false and pa34.label == "Buy 1x",
			"34a: Grouped non-stackable item (maxStack=1, info.quantity=8) resolves liveUnit=149998, lotQty=1, availQty=8, label='Buy 1x'")

		check(cb.StartDirectBuy(1) == true, "34a: StartDirectBuy succeeds on lot 1 (91801)")
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 91801)
		cb.OnItemBidPlaced(91802, 149998)
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 91802)
		cb.OnItemBidPlaced(91803, 149998)
		ns.MarketScan.HandleEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 91803)

		local tr34Sum = 0
		for _, e in ipairs(_G.MerchantMasterLedgerDB.inTransitMail or {}) do
			if e and e.fromChar == "Auction House" and e.items and e.items[18986] then
				tr34Sum = tr34Sum + (e.items[18986] or 0)
			end
		end
		local mailRow34 = nil
		for _, it in ipairs(of.GetState().stages.collect.items) do
			if it.itemID == 18986 and it.source == "mail" then mailRow34 = it end
		end
		check(ah34.items[1].bought == 3 and ah34.items[1].remaining == 0 and ah34.spentCopper == 449994
			and mailRow34 ~= nil and mailRow34.needed == 3 and tr34Sum == 3,
			string.format("34a: 3 sequential 1x buys record bought=3, spent=449994, collect=3, inTransit=3 (got b=%s spent=%s col=%s tr=%s)",
				tostring(ah34.items[1].bought), tostring(ah34.spentCopper), tostring(mailRow34 and mailRow34.needed), tostring(tr34Sum)))

		-- 34b: AH inTransitMail zero double-deduction across commitMailboxSnapshot + bag loot + MarkCollected
		_G.MerchantMasterLedgerDB.inTransitMail = {}
		bagCounts34 = {}
		of.ClearSavedState()
		of.LoadFromShoppingRows({
			{ name = "Reg Snapper", itemID = 79104, qty = 5, ahUnitPrice = 50 },
		}, { title = "AH Transit No Double Deduct", ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
		cb.MarkBought(1)
		local invMod34 = ns.Analytics and ns.Analytics.Inventory
		if invMod34 then
			_G.GetInboxNumItems = function() return 1, 1 end
			_G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction won: Reg Snapper", 0, 0, 30, 1 end
			_G.GetInboxItem = function(_, slot) if slot == 1 then return "Reg Snapper", 79104, 134400, 3 end end
			_G.GetInboxItemLink = function(_, slot) if slot == 1 then return "|Hitem:79104|h[Reg Snapper]|h" end end
			local mbSnap34 = app.readMailboxOwnership(true, false)
			check(type(app.CommitMailboxSnapshot) == "function" and mbSnap34 ~= nil and mbSnap34.items[79104] == 3,
				"34b: readMailboxOwnership reads 3x Reg Snapper in slot 1")
			app.CommitMailboxSnapshot(mbSnap34)
			local mailItem34b = of.GetState().stages.collect.items[1]
			local trAfterSnap = 0
			for _, e in ipairs(_G.MerchantMasterLedgerDB.inTransitMail or {}) do
				if e and e.fromChar == "Auction House" and e.items and e.items[79104] then
					trAfterSnap = trAfterSnap + (e.items[79104] or 0)
				end
			end
			check(trAfterSnap == 2 and mailItem34b and mailItem34b._ahTransitSettled == 3,
				"34b: Mailbox arrival deducts 3 from 5 inTransitMail (leaving 2) and marks _ahTransitSettled=3, got tr=" .. tostring(trAfterSnap))

			-- Loot those 3 items into bags -> OnBagUpdateDelayed must NOT deduct those 3 again!
			local mf34 = { _shown = false, IsShown = function(s) return s._shown end, Show = function(s) s._shown = true end, Hide = function(s) s._shown = false end }
			_G.MailFrame = mf34
			app.atMailbox = true
			mf34:Show()
			of.SetActiveStage("collect")
			of.OnMailShow()
			bagCounts34[79104] = 3
			of.OnBagUpdateDelayed()
			local trAfterLoot = 0
			for _, e in ipairs(_G.MerchantMasterLedgerDB.inTransitMail or {}) do
				if e and e.fromChar == "Auction House" and e.items and e.items[79104] then
					trAfterLoot = trAfterLoot + (e.items[79104] or 0)
				end
			end
			check(trAfterLoot == 2 and mailItem34b.collected == 3 and mailItem34b.remaining == 2,
				string.format("34b: Looting 3 arrived items does NOT double-deduct AH inTransitMail (still 2, not 0), got tr=%s col=%s rem=%s",
					tostring(trAfterLoot), tostring(mailItem34b.collected), tostring(mailItem34b.remaining)))
			-- MarkCollected on remaining 2 settles only the 2 unsettled units (2 -> 0)
			of.MarkCollected(1)
			local trAfterMark = 0
			for _, e in ipairs(_G.MerchantMasterLedgerDB.inTransitMail or {}) do
				if e and e.fromChar == "Auction House" and e.items and e.items[79104] then
					trAfterMark = trAfterMark + (e.items[79104] or 0)
				end
			end
			check(trAfterMark == 0, "34b: MarkCollected settles remaining 2 unsettled AH transit to 0, got " .. tostring(trAfterMark))
			mf34:Hide()
			app.atMailbox = false
			of.OnMailClosed()
		end

		-- 34c: Moo->Crafter transfer + BuildPlan(preserveProgress=true) caps stale ahMail at plan demand (3 in bags -> 1 DONE row) & drops removed items
		of.ClearSavedState()
		bagCounts34 = {}
		app.charKey = mooKey34
		app.char = MerchantMasterDB.chars[mooKey34]
		of.LoadFromShoppingRows({
			{ isMainRow = true, mainGroupKey = "r34c", name = "EZ-Thro Field Transporter: Gadgetzan", itemID = 260819, spellID = 1266932, prof = "engineering", qty = 3,
				sourceKind = "craft_order", sourceLabel = "Crafting Order",
				reagents = { { itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", qty = 1 } } },
			{ indent = 1, mainGroupKey = "r34c", name = "Ultrasafe Transporter: Gadgetzan", itemID = 18986, qty = 3, ahUnitPrice = 149998, categoryName = "EZ-Thro Field Transporter: Gadgetzan", sourceKind = "craft_order", sourceLabel = "Crafting Order" },
		}, { title = "Moo->Crafter Transfer", ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end })
		-- Simulate stale inflated AH mail on Moo (remaining=5) before Crafter logs in holding 3 in bags
		of.GetState().stages.collect.items = {
			{ _order = 1, key = "18986:mail", itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", source = "mail",
				purchasedFromAH = true, _createdByAH = true, _ahAddedQty = 5, needed = 5, collected = 0, remaining = 5, status = "pending",
				provenance = { { qty = 3, sourceKind = "craft_order", targetName = "EZ-Thro Field Transporter: Gadgetzan" } } },
		}
		app.charKey = crafterKey34
		app.char = MerchantMasterDB.chars[crafterKey34]
		bagCounts34 = { [18986] = 3 }
		of.LoadFromShoppingRows({
			{ isMainRow = true, mainGroupKey = "r34c", name = "EZ-Thro Field Transporter: Gadgetzan", itemID = 260819, spellID = 1266932, prof = "engineering", qty = 3,
				sourceKind = "craft_order", sourceLabel = "Crafting Order",
				reagents = { { itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", qty = 1 } } },
			{ indent = 1, mainGroupKey = "r34c", name = "Ultrasafe Transporter: Gadgetzan", itemID = 18986, qty = 0, ownedUsed = 3, ahUnitPrice = 149998, categoryName = "EZ-Thro Field Transporter: Gadgetzan", sourceKind = "craft_order", sourceLabel = "Crafting Order" },
		}, {
			title = "Moo->Crafter Transfer",
			preserveProgress = true,
			deductOwned = true,
			ownershipProvider = function(id) return { bags = bagCounts34[id] or 0, bank = 0, mail = 0, alts = {} } end,
		})
		local col34c = of.GetState().stages.collect.items
		check(#col34c == 1 and col34c[1].itemID == 18986 and col34c[1].source == "bags" and col34c[1].needed == 3 and col34c[1].status == "done",
			"34c: Crafter holding 3/3 in bags with preserveProgress gets ONLY 18986:bags 3/3 DONE (no phantom Mail or Alt rows), got count=" .. tostring(#col34c))

		-- Removed item from cart clears stale ahMail completely
		of.GetState().stages.collect.items = {
			{ _order = 1, key = "18986:mail", itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", source = "mail",
				purchasedFromAH = true, _createdByAH = true, _ahAddedQty = 4, needed = 4, collected = 0, remaining = 4, status = "pending" },
		}
		of.LoadFromShoppingRows({
			{ name = "Thorium Bar", itemID = 12359, qty = 2, ahUnitPrice = 1990 },
		}, {
			title = "Removed Item Test",
			preserveProgress = true,
			deductOwned = true,
			ownershipProvider = function() return { bags = 0, bank = 0, mail = 0, alts = {} } end,
		})
		local foundRemoved18986 = false
		for _, it in ipairs(of.GetState().stages.collect.items) do
			if it.itemID == 18986 then foundRemoved18986 = true end
		end
		check(not foundRemoved18986, "34c: Removed item drops stale prevSnap.ahMail entry completely")

		-- 34d: RestoreState self-heals Crafter's corrupted snapshot (2 mail + 2 alt + 3 bags = 7 on 3-craft order) & leaves standalone shopping untouched
		of.RestoreState({
			title = "Shopping List",
			ownerCharKey = crafterKey34,
			stages = {
				ah = { activeIndex = 1, spentCopper = 0, items = {} },
				vendor = { activeIndex = 1, spentCopper = 0, items = {} },
				collect = {
					activeIndex = 1,
					items = {
						{ _order = 1, key = "18986:mail", itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", source = "mail",
							purchasedFromAH = true, _ahAddedQty = 2, needed = 2, collected = 0, remaining = 2, status = "pending",
							provenance = { { qty = 3, sourceKind = "craft_order", targetName = "EZ-Thro Field Transporter: Gadgetzan" } } },
						{ _order = 2, key = "18986:alt", itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", source = "alt",
							altLabel = "On Alt: Moo Mongoose (In-Transit 2x)", altOwners = { { name = "Moo Mongoose", location = "In-Transit", qty = 2 } },
							needed = 2, collected = 0, remaining = 2, status = "alt_info",
							provenance = { { qty = 3, sourceKind = "craft_order", targetName = "EZ-Thro Field Transporter: Gadgetzan" } } },
						{ _order = 3, key = "18986:bags", itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", source = "bags",
							needed = 3, collected = 3, remaining = 0, status = "done",
							provenance = { { qty = 3, sourceKind = "craft_order", targetName = "EZ-Thro Field Transporter: Gadgetzan" } } },
						{ _order = 4, key = "12359:mail", itemID = 12359, name = "Thorium Bar", source = "mail",
							purchasedFromAH = true, _ahAddedQty = 5, needed = 5, collected = 0, remaining = 5, status = "pending",
							provenance = { { qty = 5, sourceKind = "shopping", targetName = "Shopping List" } } },
					},
				},
				craft = {
					activeIndex = 1,
					tasks = {
						{ taskKey = "main:s:1266932", spellID = 1266932, itemID = 260819, name = "EZ-Thro Field Transporter: Gadgetzan",
							neededCrafts = 3, completedCrafts = 0, remainingCrafts = 3, status = "pending",
							reagents = { { itemID = 18986, name = "Ultrasafe Transporter: Gadgetzan", qtyPerCraft = 1 } } },
					},
				},
				sell = { activeIndex = 1, items = {} },
			},
		})
		local healed34d = of.GetState().stages.collect.items
		local need18986Sum, count18986Rows, need12359Sum = 0, 0, 0
		for _, it in ipairs(healed34d) do
			if it.itemID == 18986 then
				count18986Rows = count18986Rows + 1
				need18986Sum = need18986Sum + (it.needed or 0)
			elseif it.itemID == 12359 then
				need12359Sum = need12359Sum + (it.needed or 0)
			end
		end
		check(count18986Rows == 1 and need18986Sum == 3 and healed34d[1].source == "bags" and healed34d[1].status == "done" and need12359Sum == 5,
			string.format("34d: RestoreState self-heals corrupted 18986 (7->3 bags DONE only) while keeping shopping row (5), got rows=%d need=%d shop=%d",
				count18986Rows, need18986Sum, need12359Sum))

		-- Restore Section 34 environment
		if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
		if app.exitAHBuyingMode then app.exitAHBuyingMode(false) end
		of.ClearSavedState()
		_G.C_AuctionHouse = origCAH
		_G.C_Item = origCItem
		_G.C_Container = origCCont
		_G.C_Timer = origCTimer
		_G.GetMoney = origMoney
		_G.IsUsingLegacyAuctionClient = origLegacy
		_G.MailFrame = origMailF
		_G.AuctionHouseFrame = origAHF
		_G.GetInboxNumItems = origNumInbox
		_G.GetInboxHeaderInfo = origHdrInbox
		_G.GetInboxItem = origItemInbox
		_G.GetInboxItemLink = origLinkInbox
		_G.GetItemCount = origGetItemCount
		_G.MerchantMasterLedgerDB = origLedger
		MerchantMasterDB.chars = origCharsDB
		MerchantMasterDB.orderFlowState = origOFState
		app.charKey = origCharKey
		app.char = origChar
		app.mailboxItems = origMailboxItems
		app.atMail = origAtMail
		app.atMailbox = origAtMailbox
		app.searchAH = origSearchAH34
		app.getBagCountByID = origBagCountFn
		if ns.Analytics and ns.Analytics.Store and ns.Analytics.Store.Init then
			ns.Analytics.Store.Init()
		end
	end

	-- =========================================================================
	-- Section 35: Phase-1 P0 Audit Regressions (CORE-002,003,011,012,013,014,015,016)
	-- =========================================================================
	do
		local ms = ns.MarketScan
		local of = ms.OrderFlow
		local cb = ms.CartBuyer
		local origCAH35 = _G.C_AuctionHouse
		local origCItem35 = _G.C_Item
		local origCCont35 = _G.C_Container
		local origAHF35 = _G.AuctionHouseFrame
		local origMF35 = _G.MerchantFrame
		local origCombat35 = _G.InCombatLockdown
		local origVH35 = ns.VendorHelper
		local origGetMerchNum = _G.GetMerchantNumItems
		local origGetMerchID = _G.GetMerchantItemID
		local origGetMerchInfo = _G.GetMerchantItemInfo
		local origGetMerchCostInfo = _G.GetMerchantItemCostInfo
		local origBuyMerch = _G.BuyMerchantItem
		local origGetMoney35 = _G.GetMoney
		local origMailF35 = _G.MailFrame
		local origNumInbox35 = _G.GetInboxNumItems
		local origHdrInbox35 = _G.GetInboxHeaderInfo
		local origItemInbox35 = _G.GetInboxItem
		local origLinkInbox35 = _G.GetInboxItemLink
		local origLegacy35 = _G.IsUsingLegacyAuctionClient
		local origCTimer35 = _G.C_Timer
		_G.IsUsingLegacyAuctionClient = function() return false end
		_G.C_Timer = { After = function() end, NewTimer = function() return { Cancel = function() end } end }

		-- 35a (CORE-011): AHChannel.TryAcquire requires explicit preemptScan=true to preempt market_scan
		if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
		local okM1 = ns.AHChannel.TryAcquire("market_scan", "browse")
		local okNoPre, errNoPre = ns.AHChannel.TryAcquire("ah_buy", { kind = "ah_buy", preemptScan = false })
		local okPre = ns.AHChannel.TryAcquire("ah_buy", { kind = "ah_buy", preemptScan = true })
		check(okM1 == true and okNoPre == false and errNoPre == "busy:market_scan" and okPre == true and ns.AHChannel.GetOwner() == "ah_buy",
			"35a (CORE-011): AHChannel.TryAcquire requires explicit preemptScan=true to preempt market_scan")
		ns.AHChannel.Reset()

		-- 35b (CORE-011): app.searchAH respects InCombatLockdown and busy AHChannel before touching AuctionHouseFrame
		local touchedAHMode = false
		_G.AuctionHouseFrame = {
			IsShown = function() return true end,
			SetDisplayMode = function() touchedAHMode = true end,
			SearchBar = { SetSearchText = function() touchedAHMode = true end, StartSearch = function() end },
		}
		_G.InCombatLockdown = function() return true end
		local okCbt, errCbt = app.searchAH("Linen Cloth", 1, 2589)
		check(okCbt == false and errCbt == "combat" and not touchedAHMode,
			"35b (CORE-011): app.searchAH blocks in combat before touching AuctionHouseFrame")
		_G.InCombatLockdown = function() return false end
		ns.AHChannel.TryAcquire("ah_buy", { kind = "ah_buy" })
		local okBusy, errBusy = app.searchAH("Linen Cloth", 1, 2589)
		check(okBusy == false and errBusy == "busy" and not touchedAHMode,
			"35b (CORE-011): app.searchAH blocks when AHChannel is busy before touching AuctionHouseFrame")
		ns.AHChannel.Reset()

		-- 35c (CORE-012 & CORE-015): HasAnyItems excludes Stage 5 Sell while HasSellItems returns true; AddBagItemToSell honors opts.requireInBags
		of.ClearSavedState()
		_G.C_Container = {
			GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end,
			GetContainerItemInfo = function() return nil end,
		}
		local okPhantom, errPhantom = of.AddBagItemToSell(2589, nil, { requireInBags = true })
		check(okPhantom == false and errPhantom == "not_in_bags" and not of.HasSellItems(),
			"35c (CORE-015): AddBagItemToSell({ requireInBags = true }) rejects unowned item with 'not_in_bags'")
		local okAddFree = of.AddBagItemToSell(2589, 1)
		check(okAddFree == true and of.HasAnyItems() == false and of.HasSellItems() == true,
			"35c (CORE-012): Standalone Stage 5 Sell item keeps HasAnyItems()==false and HasSellItems()==true")

		-- 35d (CORE-013): SellToVendor rejects unvendorable item, soulbound slot, and mismatched itemLink
		local used35 = {}
		local slots35 = {
			[1] = { itemID = 93501, stackCount = 1, isLocked = false, isBound = true, hyperlink = "|cff1eff00|Hitem:93501::::::::60:::::::|h[Bound Sword]|h|r" },
			[2] = { itemID = 93501, stackCount = 1, isLocked = false, isBound = false, hyperlink = "|cff1eff00|Hitem:93501::::::500::60:::::::|h[Other Variant]|h|r" },
		}
		_G.C_Container = {
			GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end,
			GetContainerItemInfo = function(b, s) return b == 0 and slots35[s] or nil end,
			UseContainerItem = function(b, s) used35[#used35 + 1] = s end,
		}
		_G.C_Item = {
			DoesItemExist = function(loc) return loc and loc.bagID == 0 and slots35[loc.slotIndex] ~= nil end,
			IsBound = function(loc) local r = loc and loc.bagID == 0 and slots35[loc.slotIndex]; return r and r.isBound == true or false end,
			GetItemInfo = function() return nil end,
			GetItemInfoInstant = function() return nil end,
		}
		_G.MerchantFrame = { IsShown = function() return true end }
		of.OnMerchantShow()
		of.ClearSellQueue()
		of.AddBagItemToSell(93501, 1, { channel = "vendor", itemLink = "|cff1eff00|Hitem:93501::::::::60:::::::|h[Bound Sword]|h|r" })
		local sl35 = of.GetState().stages.sell
		sl35.items[1].vendorSell = 0
		local okUnvend, errUnvend = of.SellToVendor(1)
		check(okUnvend == false and errUnvend == "not_vendorable" and #used35 == 0,
			"35d (CORE-013): SellToVendor blocks non-vendorable item up front")
		sl35.items[1].vendorSell = 500
		local okBound, errBound = of.SellToVendor(1)
		check(okBound == false and errBound == "sell_failed" and #used35 == 0,
			"35d (CORE-013): SellToVendor skips soulbound slot and mismatched variant link")

		-- 35e (CORE-014): PauseMailCollect exists, VendorHelper.IsActive blocks vendor ops, ScanOpenVendor flags GetMerchantItemCostInfo
		check(type(of.PauseMailCollect) == "function", "35e (CORE-014): OrderFlow.PauseMailCollect is exposed")
		ns.VendorHelper = { IsActive = function() return true end }
		local okVH, errVH = of.SellToVendor(1)
		check(okVH == false and errVH == "vendor_helper_active",
			"35e (CORE-014): SellToVendor blocks when VendorHelper.IsActive() is true")
		ns.VendorHelper = { IsActive = function() return false end }
		of.LoadFromShoppingRows({
			{ name = "Token Vendor Item", itemID = 93510, qty = 2, isVendor = true, unitPrice = 100 },
		}, { title = "Vendor Cost Test" })
		_G.GetMerchantNumItems = function() return 1 end
		_G.GetMerchantItemID = function() return 93510 end
		_G.GetMerchantItemInfo = function() return "Token Vendor Item", nil, 0, 1, -1, true, false, false end
		_G.GetMerchantItemCostInfo = function() return 1, 0 end
		of.ScanOpenVendor()
		local vItem35 = of.GetState().stages.vendor.items[1]
		check(vItem35 and vItem35.hasExtendedCost == true,
			"35e (CORE-014): ScanOpenVendor flags token/currency vendor items via GetMerchantItemCostInfo")
		local okExtBuy, errExtBuy = of.BuyVendorItem(1)
		check(okExtBuy == false and errExtBuy == "extended_cost",
			"35e (CORE-014): BuyVendorItem refuses extended-cost currency item")

		-- 35f (CORE-016): OnSpellcastStop ignores mismatched castGUID; MarkCraftDone clears craftingBatch/pendingCraft; AH skipped guard
		of.LoadFromShoppingRows({
			{ isMainRow = true, mainGroupKey = "c35", name = "Test Craft", itemID = 93520, spellID = 935200, prof = "alchemy", qty = 2,
				reagents = { { itemID = 93521, name = "Test Herb", qty = 1 } } },
			{ indent = 1, mainGroupKey = "c35", name = "Test Herb", itemID = 93521, qty = 2, ahUnitPrice = 100 },
		}, { title = "CORE-016 Test" })
		local st35 = of.GetState()
		st35.stages.ah.items[1].status = "skipped"
		local ahStats35 = of.GetStageStats("ah")
		check(ahStats35.remaining == 0 and ahStats35.remainingUnits == 0 and ahStats35.complete == true,
			"35f (CORE-016): GetStageStats('ah') treats skipped items as non-remaining with remainingUnits=0")
		local cr35 = st35.stages.craft
		local tKey35 = cr35.tasks[1].taskKey
		cr35.activeCast = { taskKey = tKey35, spellID = 935200, castGUID = "cast-active-1" }
		cr35.craftingBatch = { taskKey = tKey35, spellID = 935200, lastFrac = 0.5 }
		cr35.pendingCraft = { taskKey = tKey35, spellID = 935200 }
		local stoppedWrong = of.OnSpellcastStop("player", 935200, true, "cast-spam-2")
		check(stoppedWrong == false and cr35.activeCast ~= nil and cr35.craftingBatch ~= nil,
			"35f (CORE-016): OnSpellcastStop ignores mismatched castGUID from spam-click")
		of.MarkCraftDone(1)
		check(cr35.activeCast == nil and cr35.craftingBatch == nil and cr35.pendingCraft == nil,
			"35f (CORE-016): MarkCraftDone clears matching activeCast, craftingBatch, and pendingCraft")

		-- 35g (CORE-003 & CORE-002): Equipment variant search records unfiltered allObservedQty/allBuyoutMin & containsAccountItem on sell listing
		of.ClearSellQueue()
		slots35[3] = { itemID = 93530, stackCount = 1, isLocked = false, isBound = false, itemLevel = 58,
			hyperlink = "|cff1eff00|Hitem:93530::::::::60:::::::|h[Variant Blade]|h|r" }
		_G.C_Item.GetItemMaxStackSizeByID = function() return 1 end
		local baseKey35 = { itemID = 93530, itemLevel = 0, itemSuffix = 0 }
		_G.C_AuctionHouse = {
			IsThrottledMessageSystemReady = function() return true end,
			GetItemKeyFromItem = function() return { itemID = 93530, itemLevel = 58, itemSuffix = 0 } end,
			GetItemKeyInfo = function() return { itemName = "Variant Blade", isCommodity = false } end,
			SendSellSearchQuery = function() return true end,
			SendSearchQuery = function() return true end,
			HasFullItemSearchResults = function() return true end,
			GetNumItemSearchResults = function() return 2 end,
			GetItemSearchResultInfo = function(_, idx)
				if idx == 1 then
					return { itemKey = { itemID = 93530, itemLevel = 40, itemSuffix = 0 }, buyoutAmount = 15000, quantity = 1, containsOwnerItem = false, containsAccountItem = false }
				end
				return { itemKey = { itemID = 93530, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 80000, quantity = 2, containsOwnerItem = false, containsAccountItem = true, totalNumberOfOwners = 2 }
			end,
		}
		local econ35 = ns.DetectActiveEconomy()
		MerchantMasterDB.ahPrices = MerchantMasterDB.ahPrices or {}
		MerchantMasterDB.ahPrices[econ35] = MerchantMasterDB.ahPrices[econ35] or {}
		of.AddBagItemToSell(93530, 1, { itemLink = slots35[3].hyperlink, classID = 2, itemLevel = 58 })
		local scanOk35, scanErr35 = of.ScanSellItemMarket(1, "select")
		ms.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", baseKey35)
		local sellIt35 = of.GetState().stages.sell.items[1]
		local ahRec35 = MerchantMasterDB.ahPrices[econ35][93530]
		local l35 = sellIt35 and sellIt35.currentListings and sellIt35.currentListings[1]
		check(sellIt35 and #(sellIt35.currentListings or {}) == 1
			and l35 and l35.price == 80000
			and l35.quantity == 2
			and l35.containsAccountItem == true,
			string.format("35g (CORE-001/002): Equipment sell listing divides by lotQty=1 (80000c, qty=2) and attaches containsAccountItem=true (scan=%s/%s n=%s p=%s q=%s acct=%s pend=%s)",
				tostring(scanOk35), tostring(scanErr35),
				tostring(sellIt35 and sellIt35.currentListings and #sellIt35.currentListings),
				tostring(l35 and l35.price), tostring(l35 and l35.quantity), tostring(l35 and l35.containsAccountItem),
				tostring(of.GetState().stages.sell.pendingSearch ~= nil)))
		check(ahRec35 and ahRec35.price == 15000 and ahRec35.qty == 3 and ahRec35.itemWide == false,
			"35g (CORE-003): Equipment sell search records unfiltered allBuyoutMin=15000, allObservedQty=3, itemWide=false on known variants")

		-- 35h (CORE-015 Rework): Multi-page sell pagination checks RequestMore* false return, populates page 1 immediately, and defers while throttled
		local queuedTimers35h = {}
		_G.C_Timer = {
			After = function(delay, fn)
				queuedTimers35h[#queuedTimers35h + 1] = { delay = delay, fn = fn }
			end,
			NewTimer = function() return { Cancel = function() end } end,
		}
		-- Case A: HasFullItemSearchResults() == false, RequestMoreItemSearchResults returns false -> page 1 populated & pendingSearch/channel released immediately
		of.ClearSellQueue()
		slots35[4] = { itemID = 93531, stackCount = 1, isLocked = false, isBound = false, itemLevel = 58,
			hyperlink = "|cff1eff00|Hitem:93531::::::::60:::::::|h[Paged Blade A]|h|r" }
		local key35hA = { itemID = 93531, itemLevel = 0, itemSuffix = 0 }
		local reqMoreCallsA = 0
		_G.C_AuctionHouse = {
			IsThrottledMessageSystemReady = function() return true end,
			GetItemKeyFromItem = function() return { itemID = 93531, itemLevel = 58, itemSuffix = 0 } end,
			GetItemKeyInfo = function() return { itemName = "Paged Blade A", isCommodity = false } end,
			SendSellSearchQuery = function() return true end,
			SendSearchQuery = function() return true end,
			HasFullItemSearchResults = function() return false end,
			GetNumItemSearchResults = function() return 1 end,
			GetItemSearchResultInfo = function()
				return { itemKey = { itemID = 93531, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 45000, quantity = 1, containsOwnerItem = false }
			end,
			RequestMoreItemSearchResults = function()
				reqMoreCallsA = reqMoreCallsA + 1
				return false
			end,
		}
		of.AddBagItemToSell(93531, 1, { itemLink = slots35[4].hyperlink, classID = 2, itemLevel = 58 })
		of.ScanSellItemMarket(1, "select")
		ms.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", key35hA)
		local sellA = of.GetState().stages.sell
		local itA = sellA.items[1]
		local recA = MerchantMasterDB.ahPrices[econ35][93531]
		check(reqMoreCallsA == 1 and itA and #(itA.currentListings or {}) == 1 and itA.liveUnit == 45000
			and sellA.pendingSearch == nil and (ns.AHChannel.GetOwner() == nil)
			and recA and recA.price == 45000 and recA.itemWide == false,
			"35h-A (CORE-015): RequestMoreItemSearchResults returning false populates page 1 and clears pendingSearch/AHChannel without 15s wedge")

		-- Case B: Page 1 returns hasMore=true -> page 1 immediately visible while pendingSearch active; Page 2 merges & cleans up
		of.ClearSellQueue()
		slots35[5] = { itemID = 93532, stackCount = 1, isLocked = false, isBound = false, itemLevel = 58,
			hyperlink = "|cff1eff00|Hitem:93532::::::::60:::::::|h[Paged Blade B]|h|r" }
		local key35hB = { itemID = 93532, itemLevel = 0, itemSuffix = 0 }
		local pageB = 1
		local reqMoreCallsB = 0
		_G.C_AuctionHouse = {
			IsThrottledMessageSystemReady = function() return true end,
			GetItemKeyFromItem = function() return { itemID = 93532, itemLevel = 58, itemSuffix = 0 } end,
			GetItemKeyInfo = function() return { itemName = "Paged Blade B", isCommodity = false } end,
			SendSellSearchQuery = function() return true end,
			SendSearchQuery = function() return true end,
			HasFullItemSearchResults = function() return pageB >= 2 end,
			GetNumItemSearchResults = function() return pageB == 1 and 1 or 2 end,
			GetItemSearchResultInfo = function(_, idx)
				if idx == 1 then
					return { itemKey = { itemID = 93532, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 50000, quantity = 1, containsOwnerItem = false }
				end
				return { itemKey = { itemID = 93532, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 60000, quantity = 1, containsOwnerItem = false }
			end,
			RequestMoreItemSearchResults = function()
				reqMoreCallsB = reqMoreCallsB + 1
				return true
			end,
		}
		of.AddBagItemToSell(93532, 1, { itemLink = slots35[5].hyperlink, classID = 2, itemLevel = 58 })
		of.ScanSellItemMarket(1, "select")
		ms.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", key35hB)
		local sellB = of.GetState().stages.sell
		local itB = sellB.items[1]
		check(reqMoreCallsB == 1 and itB and #(itB.currentListings or {}) == 1 and itB.liveUnit == 50000
			and sellB.pendingSearch ~= nil and sellB.pendingSearch.morePending == true
			and ns.AHChannel.GetOwner() == "orderflow_sell",
			"35h-B1 (CORE-015): Multi-page page 1 populates listings immediately while keeping pendingSearch and AHChannel for page 2")
		pageB = 2
		ms.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", key35hB)
		local recB = MerchantMasterDB.ahPrices[econ35][93532]
		check(itB and #(itB.currentListings or {}) == 2 and sellB.pendingSearch == nil
			and (ns.AHChannel.GetOwner() == nil) and recB and recB.price == 50000 and recB.qty == 2,
			"35h-B2 (CORE-015): Multi-page page 2 merges full listings, clears pendingSearch, and releases AHChannel")

		-- Case C: Throttled when page 1 arrives -> populates page 1, defers RequestMore via 0.25s timer, then cleans up when deferred call returns false
		of.ClearSellQueue()
		queuedTimers35h = {}
		slots35[6] = { itemID = 93533, stackCount = 1, isLocked = false, isBound = false, itemLevel = 58,
			hyperlink = "|cff1eff00|Hitem:93533::::::::60:::::::|h[Paged Blade C]|h|r" }
		local key35hC = { itemID = 93533, itemLevel = 0, itemSuffix = 0 }
		local throttledReadyC = true
		local reqMoreCallsC = 0
		_G.C_AuctionHouse = {
			IsThrottledMessageSystemReady = function() return throttledReadyC end,
			GetItemKeyFromItem = function() return { itemID = 93533, itemLevel = 58, itemSuffix = 0 } end,
			GetItemKeyInfo = function() return { itemName = "Paged Blade C", isCommodity = false } end,
			SendSellSearchQuery = function() return true end,
			SendSearchQuery = function() return true end,
			HasFullItemSearchResults = function() return false end,
			GetNumItemSearchResults = function() return 1 end,
			GetItemSearchResultInfo = function()
				return { itemKey = { itemID = 93533, itemLevel = 58, itemSuffix = 0 }, buyoutAmount = 70000, quantity = 1, containsOwnerItem = false }
			end,
			RequestMoreItemSearchResults = function()
				reqMoreCallsC = reqMoreCallsC + 1
				return false
			end,
		}
		of.AddBagItemToSell(93533, 1, { itemLink = slots35[6].hyperlink, classID = 2, itemLevel = 58 })
		of.ScanSellItemMarket(1, "select")
		queuedTimers35h = {}
		throttledReadyC = false
		ms.HandleEvent("ITEM_SEARCH_RESULTS_UPDATED", key35hC)
		local sellC = of.GetState().stages.sell
		local itC = sellC.items[1]
		check(reqMoreCallsC == 0 and #queuedTimers35h == 1 and queuedTimers35h[1].delay == 0.25
			and itC and #(itC.currentListings or {}) == 1 and itC.liveUnit == 70000
			and sellC.pendingSearch ~= nil and ns.AHChannel.GetOwner() == "orderflow_sell",
			"35h-C1 (CORE-015): Throttled page 1 populates listings immediately and defers RequestMore via 0.25s timer")
		throttledReadyC = true
		queuedTimers35h[1].fn()
		local recC = MerchantMasterDB.ahPrices[econ35][93533]
		check(reqMoreCallsC == 1 and sellC.pendingSearch == nil and (ns.AHChannel.GetOwner() == nil)
			and recC and recC.price == 70000 and recC.itemWide == false,
			"35h-C2 (CORE-015): Deferred RequestMore fires when throttle clears and finalizes cleanly on false return")

		-- Restore Section 35 environment
		of.OnMerchantClosed()
		of.ClearSavedState()
		if ns.AHChannel and ns.AHChannel.Reset then ns.AHChannel.Reset() end
		_G.IsUsingLegacyAuctionClient = origLegacy35
		_G.C_Timer = origCTimer35
		_G.C_AuctionHouse = origCAH35
		_G.C_Item = origCItem35
		_G.C_Container = origCCont35
		_G.AuctionHouseFrame = origAHF35
		_G.MerchantFrame = origMF35
		_G.InCombatLockdown = origCombat35
		ns.VendorHelper = origVH35
		_G.GetMerchantNumItems = origGetMerchNum
		_G.GetMerchantItemID = origGetMerchID
		_G.GetMerchantItemInfo = origGetMerchInfo
		_G.GetMerchantItemCostInfo = origGetMerchCostInfo
		_G.BuyMerchantItem = origBuyMerch
		_G.GetMoney = origGetMoney35
		_G.MailFrame = origMailF35
		_G.GetInboxNumItems = origNumInbox35
		_G.GetInboxHeaderInfo = origHdrInbox35
		_G.GetInboxItem = origItemInbox35
		_G.GetInboxItemLink = origLinkInbox35
	end
end)()

-- ---------------------------------------------------------------------------
-- 36. Phase-2 P1 Performance regression tests: CORE-037 & CORE-038 (OrderFlow)
-- ---------------------------------------------------------------------------
;(function()
	local of = ns.MarketScan and ns.MarketScan.OrderFlow
	if not of then return end

	local origCTimer36 = _G.C_Timer
	local origCCont36 = _G.C_Container
	local origCItem36 = _G.C_Item
	local origCAH36 = _G.C_AuctionHouse
	local origItemLoc36 = _G.ItemLocation
	local origMailF36 = _G.MailFrame
	local origNumInbox36 = _G.GetInboxNumItems
	local origHdrInbox36 = _G.GetInboxHeaderInfo
	local origItemInbox36 = _G.GetInboxItem
	local origLinkInbox36 = _G.GetInboxItemLink
	local origInvInbox36 = _G.GetInboxInvoiceInfo
	local origSerialize36 = of.SerializeState
	local origIsSecret36 = _G.issecretvalue
	local origPrint36 = _G.print
	local origBagsDirty36 = app.bagsDirty

	local timers36 = {}
	local function resetTimers36()
		timers36 = {}
	end
	local function flushTimers36(targetDelay)
		local batch = timers36
		timers36 = {}
		for i = 1, #batch do
			if targetDelay == nil or batch[i].delay == targetDelay then
				batch[i].fn()
			else
				timers36[#timers36 + 1] = batch[i]
			end
		end
	end
	_G.C_Timer = {
		After = function(delay, fn)
			timers36[#timers36 + 1] = { delay = delay, fn = fn }
		end,
		NewTimer = function() return { Cancel = function() end } end,
	}

	-- 36a (CORE-037): notifyOrderFlow debounces SaveState via 0.5s timer; explicit SaveState flushes synchronously & skips duplicate timer write
	of.ClearSavedState()
	of.RestoreState({
		version = 2,
		ownerCharKey = app.charKey,
		activeStage = "sell",
		stages = {
			ah = { items = {}, activeIndex = 1, spentCopper = 0 },
			collect = { items = {}, activeIndex = 1 },
			vendor = { items = {}, activeIndex = 1, spentCopper = 0 },
			craft = { tasks = {}, activeIndex = 1 },
			sell = {
				items = {
					{ itemID = 94101, name = "Debounce Item", isCommodity = true, totalQty = 2, needed = 2, soldQty = 0, remaining = 2, channel = "ah", status = "pending" },
				},
				activeIndex = 1,
				duration = 2,
				undercutMode = "match",
				undercutPct = 1,
			},
		},
	})
	of.SaveState()
	local serializeCount36 = 0
	of.SerializeState = function(...)
		serializeCount36 = serializeCount36 + 1
		return origSerialize36(...)
	end
	resetTimers36()
	of.SetSellDuration(1)
	of.SetSellDuration(2)
	of.SetSellDuration(3)
	of.SetSellUndercutMode("1c")
	of.SetSellUndercutMode("match")
	local saveTimerCount = 0
	for i = 1, #timers36 do
		if timers36[i].delay == 0.5 then saveTimerCount = saveTimerCount + 1 end
	end
	check(serializeCount36 == 0 and saveTimerCount == 1,
		"36a (CORE-037): 5 rapid OrderFlow mutations trigger 0 sync SerializeState calls and 1 debounced 0.5s timer (ser=" .. tostring(serializeCount36) .. ", timers=" .. tostring(saveTimerCount) .. ")")
	flushTimers36(0.5)
	check(serializeCount36 == 1 and type(MerchantMasterDB.orderFlowState) == "table",
		"36a (CORE-037): firing 0.5s debounce timer runs SerializeState once and persists orderFlowState (ser=" .. tostring(serializeCount36) .. ")")
	of.SetSellDuration(1)
	check(serializeCount36 == 1, "36a (CORE-037): next mutation stays debounced before explicit SaveState")
	of.SaveState()
	check(serializeCount36 == 2, "36a (CORE-037): explicit OrderFlow.SaveState() flushes synchronously immediately")
	flushTimers36(0.5)
	check(serializeCount36 == 2, "36a (CORE-037): stale 0.5s timer after explicit SaveState does not double-serialize")

	-- 36b (CORE-037): RestoreState populates sellItems[i].inBags in a single batched bag pass (not N*slots)
	local getContInfoCalls36 = 0
	local slots36 = {}
	for i = 1, 6 do
		slots36[i] = {
			itemID = 94100 + i,
			stackCount = i * 2,
			isLocked = false,
			isBound = false,
			hyperlink = "|cffffffff|Hitem:" .. tostring(94100 + i) .. "::::::::60:::::::|h[Batch Item " .. tostring(i) .. "]|h|r",
		}
	end
	_G.ItemLocation = {
		CreateFromBagAndSlot = function(_, bag, slot) return { bagID = bag, slotIndex = slot } end,
	}
	_G.C_Container = {
		GetContainerNumSlots = function(b) return (b == 0) and 8 or 0 end,
		GetContainerItemInfo = function(b, s)
			getContInfoCalls36 = getContInfoCalls36 + 1
			return (b == 0) and slots36[s] or nil
		end,
	}
	_G.C_Item = {
		GetItemInfo = function(idOrLink)
			local id = tonumber(idOrLink) or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
			return "Batch Item " .. tostring(id or 0), "item:" .. tostring(id or 0), 1, 20, 1, "Trade Goods", "Parts", 20, "", 134400, 100, 7, 0, 0, 0, nil, true
		end,
		DoesItemExist = function() return true end,
		IsBound = function() return false end,
	}
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		IsSellItemValid = function() return true end,
		GetItemKeyFromItem = function(loc)
			local s = loc and slots36[loc.slotIndex]
			return s and { itemID = s.itemID, itemLevel = 0, itemSuffix = 0 } or nil
		end,
		GetItemKeyInfo = function(key)
			return key and { itemName = "Batch Item", isCommodity = true } or nil
		end,
		CalculateCommodityDeposit = function() return 100 end,
		CalculateItemDeposit = function() return 100 end,
	}
	local savedSellItems = {}
	for i = 1, 6 do
		savedSellItems[i] = {
			itemID = 94100 + i,
			itemLink = slots36[i].hyperlink,
			name = "Batch Item " .. tostring(i),
			isCommodity = true,
			totalQty = i * 2,
			needed = i * 2,
			soldQty = 0,
			remaining = i * 2,
			channel = "ah",
			status = "pending",
		}
	end
	getContInfoCalls36 = 0
	of.RestoreState({
		version = 2,
		ownerCharKey = app.charKey,
		activeStage = "sell",
		stages = {
			ah = { items = {}, activeIndex = 1, spentCopper = 0 },
			collect = { items = {}, activeIndex = 1 },
			vendor = { items = {}, activeIndex = 1, spentCopper = 0 },
			craft = { tasks = {}, activeIndex = 1 },
			sell = { items = savedSellItems, activeIndex = 1, duration = 2, undercutMode = "match", undercutPct = 1 },
		},
	})
	local restoredSell = of.GetState().stages.sell.items
	check(getContInfoCalls36 == 8 and restoredSell[1].inBags == 2 and restoredSell[6].inBags == 12,
		"36b (CORE-037): RestoreState scans 8 bag slots once (not 6*8=48) and populates all 6 sellItems.inBags (calls=" .. tostring(getContInfoCalls36) .. ")")

	-- 36c (CORE-037): IsSellItemCommodity short-circuits on cached item.isCommodity with 0 bag scans
	getContInfoCalls36 = 0
	local cTrue = of.IsSellItemCommodity({ itemID = 94101, isCommodity = true })
	local cFalse = of.IsSellItemCommodity({ itemID = 94102, isCommodity = false })
	check(cTrue == true and cFalse == false and getContInfoCalls36 == 0,
		"36c (CORE-037): IsSellItemCommodity checks cached item.isCommodity first with 0 bag scans (calls=" .. tostring(getContInfoCalls36) .. ")")

	-- 36d (CORE-037): findSellableBagSlot caches across GetSellPostButtonState / ComputeSellDeposit and invalidates on OnBagUpdateDelayed
	local origAHF36 = _G.AuctionHouseFrame
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	app.bagsDirty = false
	restoredSell[1].liveUnit = 5000
	restoredSell[1].customPrice = 5000
	getContInfoCalls36 = 0
	local canPost1, reason1 = of.GetSellPostButtonState(1)
	local callsFirst36d = getContInfoCalls36
	local canPost2 = of.GetSellPostButtonState(1)
	local dep2 = of.ComputeSellDeposit(restoredSell[1], 2, 2)
	check(canPost1 == true and canPost2 == true and dep2 == 100 and callsFirst36d > 0 and getContInfoCalls36 == callsFirst36d,
		"36d (CORE-037): findSellableBagSlot cache serves repeated GetSellPostButtonState + ComputeSellDeposit with 0 extra bag scans (canPost=" .. tostring(canPost1) .. "/" .. tostring(reason1) .. ", first=" .. tostring(callsFirst36d) .. ", after=" .. tostring(getContInfoCalls36) .. ")")
	slots36[1] = nil
	of.OnBagUpdateDelayed()
	local canPost3 = of.GetSellPostButtonState(1)
	check(canPost3 == false and getContInfoCalls36 > callsFirst36d,
		"36d (CORE-037): OnBagUpdateDelayed invalidates findSellableBagSlot cache so removed item is detected")
	_G.AuctionHouseFrame = origAHF36
	slots36[1] = { itemID = 94101, stackCount = 2, isLocked = false, isBound = false,
		hyperlink = "|cffffffff|Hitem:94101::::::::60:::::::|h[Batch Item 1]|h|r" }

	-- 36e (CORE-037): RefreshAllStages serializes at most once (via debounced save) and does not duplicate sell bag scans
	of.SaveState()
	resetTimers36()
	serializeCount36 = 0
	getContInfoCalls36 = 0
	of.RefreshAllStages({ skipLiveScan = true })
	check(serializeCount36 == 0 and getContInfoCalls36 == 8,
		"36e (CORE-037): RefreshAllStages avoids sync SerializeState and runs sell bag scan once (ser=" .. tostring(serializeCount36) .. ", bagCalls=" .. tostring(getContInfoCalls36) .. ")")
	flushTimers36(0.5)
	check(serializeCount36 == 1, "36e (CORE-037): RefreshAllStages debounced flush serializes once (ser=" .. tostring(serializeCount36) .. ")")

	-- 36f (CORE-038): Dynamic ADDON_ACTION_BLOCKED registration + foreign-addon/AutoLootMailItem/secret-arg handling
	local af36 = of._collectActionFrame
	check(af36 ~= nil and not af36._mmActionBlockedReg,
		"36f (CORE-038): _collectActionFrame is NOT registered for ADDON_ACTION_BLOCKED while idle")
	of.RestoreState({
		version = 2,
		ownerCharKey = app.charKey,
		activeStage = "collect",
		stages = {
			ah = { items = {}, activeIndex = 1, spentCopper = 0 },
			collect = {
				items = {
					{ key = "mail:94101", itemID = 94101, name = "Batch Item 1", source = "mail", needed = 2, collected = 0, remaining = 2, status = "ready", availableHere = 2 },
				},
				activeIndex = 1,
			},
			vendor = { items = {}, activeIndex = 1, spentCopper = 0 },
			craft = { tasks = {}, activeIndex = 1 },
			sell = { items = {}, activeIndex = 1, duration = 2, undercutMode = "match", undercutPct = 1 },
		},
	})
	_G.MailFrame = { IsShown = function() return true end }
	_G.GetInboxNumItems = function() return 1, 1 end
	_G.GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction won: Batch Item 1", 0, 0, 30, 1, false, false, false, false, false, true end
	_G.GetInboxInvoiceInfo = function() return "buyer" end
	_G.GetInboxItem = function() return "Batch Item 1", 94101, 134400, 2, 1, true end
	_G.GetInboxItemLink = function() return slots36[1].hyperlink end
	of.OnMailInboxUpdate()
	of.CollectAllAtCurrentSource()
	check(of.IsCollectAllActive() == true and af36._mmActionBlockedReg == true,
		"36f (CORE-038): CollectAll registers ADDON_ACTION_BLOCKED when starting")
	of.OnActionBlocked("SomeOtherAddon", "UseContainerItem")
	check(of.IsCollectAllActive() == true and af36._mmActionBlockedReg == true,
		"36f (CORE-038): foreign readable addonArg does not stop CollectAll")
	of.OnActionBlocked("MerchantMaster", "AutoLootMailItem")
	check(of.IsCollectAllActive() == false and af36._mmActionBlockedReg == false,
		"36f (CORE-038): AutoLootMailItem stops CollectAll and unregisters ADDON_ACTION_BLOCKED")
	-- Secret unreadable args fail closed when pendingTake is in flight
	of.CollectAllAtCurrentSource()
	local cSt36 = of.GetState().stages.collect
	cSt36.pendingTake = { itemID = 94101, startedAt = 1 }
	local secretTok36 = {}
	_G.issecretvalue = function(v) return v == secretTok36 end
	of.OnActionBlocked(secretTok36, secretTok36)
	_G.issecretvalue = origIsSecret36
	check(of.IsCollectAllActive() == false and af36._mmActionBlockedReg == false,
		"36f (CORE-038): unreadable secret ADDON_ACTION_BLOCKED args fail closed while pendingTake is active")
	-- OnWindowHide also unregisters ADDON_ACTION_BLOCKED
	of.CollectAllAtCurrentSource()
	check(af36._mmActionBlockedReg == true, "36f (CORE-038): CollectAll re-registers before OnWindowHide check")
	of.OnWindowHide()
	check(af36._mmActionBlockedReg == false, "36f (CORE-038): OnWindowHide unregisters ADDON_ACTION_BLOCKED cleanly")

	-- 36g (CORE-038): ScanOpenMailbox caches isAHMail in liveMailMeta without repeat GetInboxHeaderInfo/GetInboxInvoiceInfo calls + SellPriceSortSpec static reuse
	local hdrCalls36g = 0
	local invCalls36g = 0
	_G.GetInboxNumItems = function() return 2, 2 end
	_G.GetInboxHeaderInfo = function(idx)
		hdrCalls36g = hdrCalls36g + 1
		if idx == 1 then
			return nil, nil, "Altbanker-Realm", "Auction won: Batch Item 1", 0, 0, 30, 3, false, false, false, false, false, true
		end
		return nil, nil, "Altbanker-Realm", "Mats", 0, 0, 30, 3, false, false, false, false, false, true
	end
	_G.GetInboxInvoiceInfo = function(idx)
		invCalls36g = invCalls36g + 1
		return idx == 1 and "buyer" or nil
	end
	_G.GetInboxItem = function(idx, attachIdx)
		if attachIdx and attachIdx > 3 then return nil end
		if idx == 1 then return "Batch Item 1", 94101, 134400, 2, 1, true end
		return "Batch Item 2", 94102, 134400, 4, 1, true
	end
	_G.GetInboxItemLink = function(idx, attachIdx)
		if attachIdx and attachIdx > 3 then return nil end
		return slots36[idx] and slots36[idx].hyperlink or nil
	end
	_G.MailFrame = { IsShown = function() return false end }
	of.RestoreState({
		version = 2,
		ownerCharKey = app.charKey,
		activeStage = "collect",
		stages = {
			ah = { items = {}, activeIndex = 1, spentCopper = 0 },
			collect = {
				items = {
					{ key = "alt:94101", itemID = 94101, name = "Batch Item 1", source = "alt", needed = 6, collected = 0, remaining = 6, status = "pending", altOwners = { { name = "Altbanker", qty = 6 } } },
					{ key = "alt:94102", itemID = 94102, name = "Batch Item 2", source = "alt", needed = 12, collected = 0, remaining = 12, status = "pending", altOwners = { { name = "Altbanker", qty = 12 } } },
				},
				activeIndex = 1,
			},
			vendor = { items = {}, activeIndex = 1, spentCopper = 0 },
			craft = { tasks = {}, activeIndex = 1 },
			sell = { items = {}, activeIndex = 1, duration = 2, undercutMode = "match", undercutPct = 1 },
		},
	})
	_G.MailFrame = { IsShown = function() return true end }
	hdrCalls36g = 0
	invCalls36g = 0
	of.OnMailShow()
	local meta36g = of.GetState().liveMailMeta
	check(hdrCalls36g == 2 and invCalls36g == 2 and meta36g and meta36g[1] and meta36g[1].isAHMail == true and meta36g[2] and meta36g[2].isAHMail == false,
		"36g (CORE-038): ScanOpenMailbox calls GetInboxHeaderInfo/InvoiceInfo once per mail across 6 attachments and caches isAHMail in liveMailMeta (hdr=" .. tostring(hdrCalls36g) .. ", inv=" .. tostring(invCalls36g) .. ")")
	local sortC1 = of.SellPriceSortSpec(true)
	local sortC2 = of.SellPriceSortSpec(true)
	local sortI1 = of.SellPriceSortSpec(false)
	local sortI2 = of.SellPriceSortSpec(false)
	check(sortC1 == sortC2 and sortI1 == sortI2 and sortC1 ~= sortI1,
		"36g (CORE-038): SellPriceSortSpec reuses hoisted static SELL_SORT_COMM and SELL_SORT_ITEM tables")

	-- 36h (CORE-038): sendShoppingRowsToBuyer enters OrderFlow directly and emits updated copy on empty list
	local printed36h = {}
	_G.print = function(msg) printed36h[#printed36h + 1] = tostring(msg) end
	app.sendShoppingRowsToBuyer({}, "Empty Test")
	_G.print = origPrint36
	local foundEmptyCopy36h = false
	for i = 1, #printed36h do
		if printed36h[i]:find("No actionable items needed in this shopping list.", 1, true) then
			foundEmptyCopy36h = true
			break
		end
	end
	check(foundEmptyCopy36h == true,
		"36h (CORE-038): sendShoppingRowsToBuyer prints 'No actionable items needed in this shopping list.' on empty list")

	-- Restore Section 36 environment
	of.SerializeState = origSerialize36
	of.ClearSavedState()
	app.bagsDirty = origBagsDirty36
	_G.C_Timer = origCTimer36
	_G.C_Container = origCCont36
	_G.C_Item = origCItem36
	_G.C_AuctionHouse = origCAH36
	_G.ItemLocation = origItemLoc36
	_G.MailFrame = origMailF36
	_G.GetInboxNumItems = origNumInbox36
	_G.GetInboxHeaderInfo = origHdrInbox36
	_G.GetInboxItem = origItemInbox36
	_G.GetInboxItemLink = origLinkInbox36
	_G.GetInboxInvoiceInfo = origInvInbox36
	_G.issecretvalue = origIsSecret36
	_G.print = origPrint36
end)()

-- 37. Phase 3 Regressions: AH-036 (UI_AHSellTab dynamic AH cut & stack profit tooltip) & AH-046 (MM Sell depth + sparkline)
;(function()
	local tab = ns.AHSellTab
	local of = ns.MarketScan and ns.MarketScan.OrderFlow
	if not (tab and of) then return end

	local function stripC37(s)
		return tostring(s or "")
			:gsub("|c%x%x%x%x%x%x%x%x", "")
			:gsub("|r", "")
			:gsub("|T[^|]*UI%-GoldIcon[^|]*|t", "g")
			:gsub("|T[^|]*UI%-SilverIcon[^|]*|t", "s")
			:gsub("|T[^|]*UI%-CopperIcon[^|]*|t", "c")
			:gsub("|T.-|t", "")
	end
	local function srgbLin37(c)
		if c <= 0.03928 then return c / 12.92 end
		return ((c + 0.055) / 1.055) ^ 2.4
	end
	local function relLum37(r, g, b)
		return 0.2126 * srgbLin37(r) + 0.7152 * srgbLin37(g) + 0.0722 * srgbLin37(b)
	end
	local function contrastOverBg37(col, bg)
		local a = col[4] or 1
		local r = col[1] * a + bg[1] * (1 - a)
		local g = col[2] * a + bg[2] * (1 - a)
		local b = col[3] * a + bg[3] * (1 - a)
		local l1 = relLum37(bg[1], bg[2], bg[3])
		local l2 = relLum37(r, g, b)
		if l1 < l2 then l1, l2 = l2, l1 end
		return (l1 + 0.05) / (l2 + 0.05)
	end

	local origDynCut = ns.GetDynamicAHCut
	local origCostBasis = ns.GetItemCostBasis
	local origTrend7 = ns.MarketScan and ns.MarketScan.GetItemTrend7d
	local origTrend24 = ns.MarketScan and ns.MarketScan.GetItemTrend24h
	local origPopupShow = _G.StaticPopup_Show
	local origPopupHide = _G.StaticPopup_Hide
	local origAHF = _G.AuctionHouseFrame
	local origThemeMode = ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() or "dark"

	_G.AuctionHouseFrame = _G.AuctionHouseFrame or { IsShown = function() return true end }
	local origAHShown = _G.AuctionHouseFrame.IsShown
	_G.AuctionHouseFrame.IsShown = function() return true end

	tab.EnsureAttached()
	tab.SelectTab()
	local sl = of.GetState().stages.sell
	local origItems, origIdx, origWarn = sl.items, sl.activeIndex, sl.warningConfirm

	-- 37a. AH-036: Dynamic 15% Neutral AH cut across vendor readout, vendor tooltip, and below-vendor popup
	local curCut = 0.05
	ns.GetDynamicAHCut = function() return curCut end

	sl.items = {
		{
			itemID = 98361, name = "Neutral Cut Ore", quality = 1,
			inBags = 20, totalQty = 20, remaining = 20, postQty = 20,
			channel = "ah", isCommodity = true, vendorSell = 200,
			customPrice = 220, listingsScanned = true,
			currentListings = {
				{ price = 220, quantity = 10, containsOwnerItem = false },
				{ price = 250, quantity = 20, containsOwnerItem = true, numOwnerItems = 20 },
			},
		},
		{
			itemID = 98362, name = "Neutral Cut Blade", quality = 3,
			inBags = 1, totalQty = 1, remaining = 1, postQty = 1,
			channel = "ah", isCommodity = false, itemLevel = 58, vendorSell = 500,
			customPrice = 1000, listingsScanned = true,
			currentListings = {
				{ price = 1000, bidPrice = 900, quantity = 1, itemLevel = 58, containsOwnerItem = false },
				{ price = 1200, bidPrice = 1100, quantity = 1, itemLevel = 60, containsOwnerItem = false },
			},
		},
	}
	sl.activeIndex = 1
	sl.warningConfirm = nil
	tab.SetSubTab("prices")

	-- At 5% cut: floor(220 * 0.95) = 209 >= 200 -> NOT below vendor
	curCut = 0.05
	tab.Render()
	check(tab.sellVendorRow._isBelowVendor == false,
		"37a (AH-036): At 5% Faction AH cut, 220c buyout (209c net) >= 200c vendor is not flagged below-vendor")
	if _G.GameTooltip and tab.sellVendorRow:GetScript("OnEnter") then
		_G.GameTooltip:ClearLines()
		tab.sellVendorRow:GetScript("OnEnter")(tab.sellVendorRow)
		local vTip5 = stripC37(table.concat(_G.GameTooltip._lines or {}, "\n"))
		check(vTip5:find("95% AH net", 1, true) ~= nil and vTip5:find("5% AH cut", 1, true) ~= nil,
			"37a (AH-036): vendorRow tooltip dynamically reports 95% net / 5% cut at Faction AH")
	end

	-- At 15% Neutral AH cut: floor(220 * 0.85) = 187 < 200 -> flagged below vendor!
	curCut = 0.15
	tab.Render()
	check(tab.sellVendorRow._isBelowVendor == true
		and stripC37(tab.sellVendorValFs:GetText()):find("(> AH Net!)", 1, true) ~= nil,
		"37a (AH-036): At 15% Neutral AH cut, 220c buyout (187c net) < 200c vendor highlights '(> AH Net!)'")
	if _G.GameTooltip and tab.sellVendorRow:GetScript("OnEnter") then
		_G.GameTooltip:ClearLines()
		tab.sellVendorRow:GetScript("OnEnter")(tab.sellVendorRow)
		local vTip15 = stripC37(table.concat(_G.GameTooltip._lines or {}, "\n"))
		check(vTip15:find("85% AH net", 1, true) ~= nil and vTip15:find("15% AH cut", 1, true) ~= nil,
			"37a (AH-036): vendorRow tooltip dynamically reports 85% net / 15% cut at Neutral AH")
	end

	-- Below-vendor popup uses dynamic 15% cut text and 187c net (13c diff), strictly 2-arg StaticPopup_Show
	local popups37 = {}
	_G.StaticPopup_Show = function(which, a1, a2, a3)
		check(a3 == nil, "37a (AH-036): StaticPopup_Show passes strictly 2 format args")
		local dlg = _G.StaticPopupDialogs and _G.StaticPopupDialogs[which]
		popups37[#popups37 + 1] = { which = which, text = dlg and dlg.text or "", formatted = dlg and string.format(dlg.text, a1, a2) or "" }
	end
	_G.StaticPopup_Hide = function() end
	sl.warningConfirm = { reason = "below_vendor", itemIndex = 1, unitPrice = 220, bidPrice = 0 }
	tab._h.showBelowVendorPopup(of)
	check(#popups37 == 1 and popups37[1].text:find("15%% AH cut", 1, true) ~= nil
		and popups37[1].formatted:find("15% AH cut", 1, true) ~= nil
		and stripC37(popups37[1].formatted):find("13c more at vendor", 1, true) ~= nil,
		"37a (AH-036): Below-vendor StaticPopup uses dynamic 15% AH cut and 187c net / 13c vendor delta (got: " .. stripC37(popups37[1] and popups37[1].formatted or "") .. ")")
	-- Restoring 5% cut updates popup dialog text back to 5%% AH cut
	curCut = 0.05
	sl.warningConfirm = { reason = "below_vendor", itemIndex = 1, unitPrice = 205, bidPrice = 0 }
	tab._h.showBelowVendorPopup(of)
	check(#popups37 == 2 and popups37[2].text:find("5%% AH cut", 1, true) ~= nil
		and popups37[2].formatted:find("5% AH cut", 1, true) ~= nil,
		"37a (AH-036): Below-vendor StaticPopup reverts to 5% AH cut at Faction AH")
	sl.warningConfirm = nil

	-- 37b. AH-036: appendSellCostTooltipLines computes Est. Total (xQ) from stack netTotal - stack cost (no 0.95c*q drift)
	curCut = 0.05
	sl.items[1].customPrice = 101
	sl.items[1].postQty = 20
	local origGetPostQty37 = of.GetSellPostQty
	of.GetSellPostQty = function(it)
		if it and it.itemID == 98361 then return 20, 20 end
		return origGetPostQty37 and origGetPostQty37(it) or 1, 1
	end
	ns.GetItemCostBasis = function(id)
		if id == 98361 then
			return 95, "ledger_fifo", 100, { label = "Ledger FIFO", shortLabel = "FIFO", basisQty = 20, cut = 0.05 }
		end
		return origCostBasis and origCostBasis(id)
	end
	tab._costRefCache = nil
	tab.Render()
	-- Per-unit: floor(101 * 0.95) = 95 => plUnit = 0c; stack (x20): floor(20 * 101 * 0.95) - 20 * 95 = 1919 - 1900 = +19c
	if _G.GameTooltip and tab.sellSummaryCard and tab.sellSummaryCard:GetScript("OnEnter") then
		_G.GameTooltip:ClearLines()
		tab.sellSummaryCard:GetScript("OnEnter")(tab.sellSummaryCard)
		local sumTip = stripC37(table.concat(_G.GameTooltip._lines or {}, "\n"))
		check(sumTip:find("Est. Total (x20)", 1, true) ~= nil and sumTip:find("+19c", 1, true) ~= nil,
			"37b (AH-036): Est. Total (x20) matches stack netTotal - q*unitCost (+19c, not 20*0c=0c drift): " .. sumTip)
	end
	of.GetSellPostQty = origGetPostQty37

	-- 37c. AH-046: MM Sell hides depth bars on non-commodities while preserving them on commodities
	sl.activeIndex = 1
	tab.SetSubTab("prices")
	check(tab.sellPricesRows[1].depthBar:IsShown() == true and tab.sellPricesRows[2].depthBar:IsShown() == true,
		"37c (AH-046): Commodity Current Prices still displays depth bars")
	sl.activeIndex = 2
	tab.Render()
	check(tab.sellPricesRows[1].depthBar:IsShown() == false and tab.sellPricesRows[2].depthBar:IsShown() == false
		and tab.sellPricesRows[1]._depthFrac == nil,
		"37c (AH-046): Non-commodity gear hides Current Prices depth bars")

	-- 37d. AH-046: MM Sell 24h fallback sparkline color aligns with t24.trendPct (even when 16-bar slice reverses)
	local now37 = (time and time()) or 1700000000
	local curHr37 = math.floor(now37 / 3600)
	local pts24Rev = {}
	for h = 19, 0, -1 do
		local px = (h == 19) and 100 or ((h == 15) and 200 or 150)
		pts24Rev[#pts24Rev + 1] = { h = curHr37 - h, price = px, qty = 5 }
	end
	ns.MarketScan.GetItemTrend7d = function() return { currentPrice = nil, points = {} } end
	ns.MarketScan.GetItemTrend24h = function()
		return { currentPrice = 150, trendPct = 50.0, curHour = curHr37, source = "24h", points = pts24Rev }
	end
	sl.activeIndex = 1
	tab.InvalidateHistoryCache()
	ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
	tab.SetSubTab("history")
	local hSpark = tab.sellHistorySparkline
	check(hSpark:IsShown() == true and hSpark._trendDir == "up"
		and stripC37(tab.sellHistorySummaryFs:GetText()):find("24h Trend: +50.0%", 1, true) ~= nil,
		"37d (AH-046): 24h fallback sparkline color ('up') aligns with t24.trendPct (+50.0%) despite 16-bar slice 200->150 dip")

	-- 37e. AH-046: MM Sell sparkline span floor (1c/100g), barW <= 10 cap, Light contrast >= 4.5:1, and point tooltip
	local day37 = math.floor(now37 / 86400)
	ns.MarketScan.GetItemTrend7d = function()
		return {
			curDay = day37, currentPrice = 1000001, trendPct = nil, source = "7d",
			points = {
				{ d = day37 - 4, price = 1000000, qty = 8 },
				{ d = day37,     price = 1000001, qty = 9 },
			},
		}
	end
	if ns.Theme and ns.Theme.SetMode then ns.Theme.SetMode("light") end
	tab.InvalidateHistoryCache()
	ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
	tab.Render()
	local hb1, hb2 = hSpark.bars[1], hSpark.bars[2]
	local _, _, _, hx1 = hb1:GetPoint(1)
	local _, _, _, hx2 = hb2:GetPoint(1)
	local bgLightSell = { 0.96, 0.97, 0.99 }
	local hc1 = hb1._colorTexture
	local hc2 = hb2._colorTexture
	local hcr1 = hc1 and contrastOverBg37(hc1, bgLightSell) or 0
	local hcr2 = hc2 and contrastOverBg37(hc2, bgLightSell) or 0
	check(hb1:GetWidth() <= 10 and math.abs(hb2:GetHeight() - hb1:GetHeight()) <= 1 and (hx2 - hx1) >= 40,
		string.format("37e (AH-046): MM Sell sparkline caps barW<=10, day-slots 2 sparse days, and applies span floor (w=%s, dx=%s, h1=%s, h2=%s)",
			tostring(hb1:GetWidth()), tostring(hx2 - hx1), tostring(hb1:GetHeight()), tostring(hb2:GetHeight())))
	check(hc1 and (hc1[4] or 0) >= 0.85 and hcr1 >= 4.5 and hc2 and (hc2[4] or 0) >= 0.85 and hcr2 >= 4.5,
		string.format("37e (AH-046): MM Sell Light sparkline alpha>=0.85 & contrast>=4.5:1 (a1=%.2f cr1=%.2f, a2=%.2f cr2=%.2f)",
			hc1 and (hc1[4] or 0) or 0, hcr1, hc2 and (hc2[4] or 0) or 0, hcr2))
	if _G.GameTooltip and hSpark:GetScript("OnEnter") then
		_G.GameTooltip:ClearLines()
		hSpark:GetScript("OnEnter")(hSpark)
		local hsTip = stripC37(table.concat(_G.GameTooltip._lines or {}, "\n"))
		check(hsTip:find("7d Price History", 1, true) ~= nil
			and hsTip:find("Range", 1, true) ~= nil
			and hsTip:find("-4d", 1, true) ~= nil
			and hsTip:find("Today", 1, true) ~= nil,
			"37e (AH-046): MM Sell sparkline OnEnter renders point tooltip with Range and day labels")
	end

	-- Restore Section 37 environment
	if ns.Theme and ns.Theme.SetMode then ns.Theme.SetMode(origThemeMode) end
	ns.GetDynamicAHCut = origDynCut
	ns.GetItemCostBasis = origCostBasis
	if ns.MarketScan then
		ns.MarketScan.GetItemTrend7d = origTrend7
		ns.MarketScan.GetItemTrend24h = origTrend24
	end
	_G.StaticPopup_Show = origPopupShow
	_G.StaticPopup_Hide = origPopupHide
	if _G.AuctionHouseFrame then _G.AuctionHouseFrame.IsShown = origAHShown end
	_G.AuctionHouseFrame = origAHF
	sl.items, sl.activeIndex, sl.warningConfirm = origItems, origIdx, origWarn
	tab._costRefCache = nil
	tab.InvalidateHistoryCache()
	tab.SetSubTab("prices")
	tab.HideTab()
end)()

-- Section 38: Cluster 4 Separate Equipment 8h Sell Duration, BoECatalog/Instant Detection & 24h High-Deposit Guard
do
	local of = ns.OrderFlow
	local tab = ns.UI and ns.UI.AHSellTab
	if not (of and tab) then return end

	local function stripC38(s)
		return (tostring(s or "")):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]+|t", "")
	end

	local origADIsLoaded = ns.ArmoryData and ns.ArmoryData.IsLoaded
	local origBC = ns.BoECatalog
	local origInst = _G.GetItemInfoInstant
	local origCItem = _G.C_Item
	local origCCont = _G.C_Container
	local origItemLoc = _G.ItemLocation
	local origCAH = _G.C_AuctionHouse
	local origAHF = _G.AuctionHouseFrame
	local origCostBasis = ns.GetItemCostBasis
	local origDynCut = ns.GetDynamicAHCut
	local origThemeMode = ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() or "dark"
	local origTime = _G.time
	local origMoney = _G.GetMoney

	_G.time = function() return 1798300000 end
	_G.GetMoney = function() return 50000000 end
	ns.GetDynamicAHCut = function() return 0.05 end

	if ns.ArmoryData then
		ns.ArmoryData.IsLoaded = function() return false end
	end
	ns.BoECatalog = {
		IsLoaded = function() return true end,
		GetItemIfLoaded = function(id)
			if id == 98382 then return { id = 98382, q = 2, ilvl = 45 } end
			return nil
		end,
		GetBaseItemLevel = function(id)
			if id == 98382 then return 45 end
			return nil
		end,
	}
	_G.GetItemInfoInstant = function(idOrLink)
		local id = tonumber(idOrLink) or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
		if id == 98383 or id == 98381 then
			return id, "Armor", "Plate", "INVTYPE_CHEST", 132624, 4, 4
		elseif id == 98384 then
			return id, "Tradeskill", "Herb", "", 134400, 7, 9
		end
		if origInst then return origInst(idOrLink) end
		return nil
	end

	-- 38a. Cold IsSellItemEquipment detection via BoECatalog and GetItemInfoInstant
	check(of.IsSellItemEquipment({ itemID = 98382 }) == true,
		"38a: IsSellItemEquipment detects BoECatalog equipment even when ArmoryData is unloaded")
	check(of.IsSellItemEquipment({ itemID = 98383 }) == true,
		"38a: IsSellItemEquipment detects classID==4 equipment via GetItemInfoInstant when unloaded")
	check(of.IsSellItemEquipment({ itemID = 98384, isCommodity = true }) == false,
		"38a: IsSellItemEquipment returns false for commodity item")

	-- 38b. Separate sl.equipDuration (8h default) independent of commodity sl.duration across Save/Load
	of.ClearSavedState()
	local sl = of.GetState().stages.sell
	local commIt = { itemID = 98384, name = "Herb Stack", isCommodity = true, isEquipment = false, vendorSell = 50, postQty = 5, remaining = 5, channel = "ah", status = "pending" }
	local eqIt = {
		itemID = 98381, name = "Plate Guard", itemLink = "|cffffffff|Hitem:98381::::::::60:::::::|h[Plate Guard]|h|r",
		isCommodity = false, isEquipment = true, classID = 4, vendorSell = 20000,
		postQty = 1, remaining = 1, needed = 1, totalQty = 1, channel = "ah", status = "pending",
		currentListings = { { price = 40000, bidPrice = 0, quantity = 1, containsOwnerItem = false } },
		listingsScanned = true,
	}
	sl.items = { commIt, eqIt }
	sl.activeIndex = 1
	of.SetSellDuration(3)
	check(sl.duration == 3 and of.GetEffectiveSellDuration(commIt) == 3 and of.GetEffectiveSellDuration(eqIt) == 2,
		"38b: Commodity duration=24h leaves equipment effective duration at 8h (equipDuration=2)")
	sl.activeIndex = 2
	of.SetSellDuration(1)
	check(sl.equipDuration == 1 and sl.duration == 3 and of.GetEffectiveSellDuration(eqIt) == 1 and of.GetEffectiveSellDuration(commIt) == 3,
		"38b: Equipment SetSellDuration(2h) updates equipDuration=1 without changing commodity duration=3")
	of.SetSellDuration(3) -- eqIt = 24h too for persistence check
	of.SaveState()
	of.ClearSavedState()
	of.LoadState()
	local slLoaded = of.GetState().stages.sell
	check(slLoaded.duration == 3 and slLoaded.equipDuration == 3,
		"38b: SaveState/LoadState persists both duration and equipDuration independently")

	-- 38c. 24h High-Deposit confirmation gate & Confirm 24h Post label vs safe 8h
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	local eqSlot = {
		itemID = 98381, stackCount = 1, isLocked = false, isBound = false,
		hyperlink = "|cffffffff|Hitem:98381::::::::60:::::::|h[Plate Guard]|h|r",
	}
	_G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bagID = bag, slotIndex = slot } end }
	_G.C_Container = {
		GetContainerNumSlots = function(b) return (b == 0) and 1 or 0 end,
		GetContainerItemInfo = function(b, s) return (b == 0 and s == 1) and eqSlot or nil end,
	}
	_G.C_Item = {
		GetItemInfo = function()
			return "Plate Guard", eqSlot.hyperlink, 2, 50, 45, "Armor", "Plate", 1, "INVTYPE_CHEST", 132624, 20000, 4, 1, 0, 0, nil, false
		end,
		GetItemInfoInstant = _G.GetItemInfoInstant,
		DoesItemExist = function() return true end,
		IsBound = function() return false end,
	}
	_G.C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return true end,
		IsSellItemValid = function() return true end,
		GetItemKeyFromItem = function() return { itemID = 98381, itemLevel = 50, itemSuffix = 0 } end,
		GetItemKeyInfo = function() return { itemName = "Plate Guard", isCommodity = false } end,
		CalculateCommodityDeposit = function() return 100 end,
		CalculateItemDeposit = function(_, d, qty)
			local mult = (d == 1 and 0.05) or (d == 2 and 0.20) or 0.60
			return math.floor(20000 * mult * (qty or 1) + 0.5)
		end,
	}
	ns.GetItemCostBasis = function(id)
		if id == 98381 then return 30000 end
		return nil
	end
	sl = of.GetState().stages.sell
	sl.items = { eqIt }
	sl.activeIndex = 1
	sl.duration = 2
	sl.equipDuration = 3
	sl.warningConfirm = nil
	of.OnBagUpdateDelayed()

	local wr8, wm8 = of.GetSellConfirmationWarning(eqIt, { qty = 1, unitPrice = 40000, duration = 2 })
	check(wr8 == nil and wm8 == nil, "38c: 8h equipment duration does NOT trigger high_deposit_24h warning")
	local wr24, wm24 = of.GetSellConfirmationWarning(eqIt, { qty = 1, unitPrice = 40000, duration = 3 })
	check(wr24 == "high_deposit_24h" and type(wm24) == "string" and wm24:find("High 24h equipment deposit", 1, true) ~= nil,
		"38c: 24h equipment with >35% deposit/profit triggers high_deposit_24h warning")

	local okPost, errPost, whyPost = of.PostSellItem(nil, { unitPrice = 40000, qty = 1, duration = 3 })
	local paWarn = of.GetSellPrimaryAction()
	check(okPost == false and errPost == "confirm_low_price" and whyPost == "high_deposit_24h"
		and sl.warningConfirm and sl.warningConfirm.reason == "high_deposit_24h"
		and paWarn and paWarn.label == "Confirm 24h Post",
		"38c: PostSellItem intercepts high 24h equipment deposit and sets primary CTA to 'Confirm 24h Post'")
	sl.warningConfirm = nil

	-- 38d. UI_AHSellTab shows inline amber Deposit (24h)! & High Dep cues when depositCaution == true
	tab.EnsureAttached()
	tab.SelectTab()
	if ns.Theme and ns.Theme.SetMode then ns.Theme.SetMode("dark") end
	local origTopBarW = tab.topBar:GetWidth()
	local szHook38 = tab.topBar:GetScript("OnSizeChanged")
	tab.topBar:SetWidth(1016)
	if szHook38 then szHook38(tab.topBar) end
	tab._costRefCache = nil
	tab.Render()
	local depLblWide = stripC38(tab.sellDepLbl and tab.sellDepLbl:GetText() or "")
	local sugWide = stripC38(tab.sellSuggestFs and tab.sellSuggestFs:GetText() or "")
	check(tab.sellSuggestRow._stateKind == "warn"
		and sugWide:find("| High Dep", 1, true) ~= nil
		and depLblWide == "Deposit (24h)!",
		"38d: Wide Sell panel highlights 'Deposit (24h)!' and '| High Dep' when depositCaution==true (got lbl='" .. depLblWide .. "', sug='" .. sugWide .. "')")

	tab.topBar:SetWidth(736)
	if szHook38 then szHook38(tab.topBar) end
	tab.Render()
	local sugNarrow = stripC38(tab.sellSuggestFs and tab.sellSuggestFs:GetText() or "")
	check(tab.sellSuggestRow._stateKind == "warn" and sugNarrow:find("(!)", 1, true) ~= nil,
		"38d: Narrow Sell panel appends amber '(!)' for depositCaution (got '" .. sugNarrow .. "')")

	-- Clean restore
	if origTopBarW and origTopBarW > 0 then
		tab.topBar:SetWidth(origTopBarW)
		if szHook38 then szHook38(tab.topBar) end
	end
	if ns.Theme and ns.Theme.SetMode then ns.Theme.SetMode(origThemeMode) end
	if ns.ArmoryData then ns.ArmoryData.IsLoaded = origADIsLoaded end
	ns.BoECatalog = origBC
	_G.GetItemInfoInstant = origInst
	_G.C_Item = origCItem
	_G.C_Container = origCCont
	_G.ItemLocation = origItemLoc
	_G.C_AuctionHouse = origCAH
	_G.AuctionHouseFrame = origAHF
	ns.GetItemCostBasis = origCostBasis
	ns.GetDynamicAHCut = origDynCut
	_G.time = origTime
	_G.GetMoney = origMoney
	of.ClearSavedState()
	tab._costRefCache = nil
	tab.HideTab()
end

print("PASS: test_cart_buyer (" .. n .. " assertions)")
