-- Regression suite for ui-fix/host-mail polish across MerchantMaster.lua, MailHelper.lua, and UI_AHSellTab.lua.
-- Synthetic host state only; never loads SavedVariables.
local testsDir = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or "./"
local ns, frames, host = dofile(testsDir .. "host_fixture.lua")
local Theme, app, ui = ns.Theme, ns.app, ns.app.ui
local API = _G.MerchantMasterAPI

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("UI HOST MAIL POLISH FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

local function eq(actual, expected, msg)
	check(actual == expected, tostring(msg) .. " (got " .. tostring(actual) .. ", expected " .. tostring(expected) .. ")")
end

local function getAnchorPoint(widget, anchorName)
	if not (widget and widget.GetNumPoints and widget.GetPoint) then return nil end
	for i = 1, widget:GetNumPoints() do
		local pt, rel, relPt, x, y = widget:GetPoint(i)
		if pt == anchorName then
			return pt, rel, relPt, x, y
		end
	end
	return nil
end

-- =========================================================================
-- 1. P0 #2: Palette Token Integrity across all 6 Skins
-- =========================================================================
do
	local fh = assert(io.open(testsDir .. "../MerchantMaster.lua", "r"))
	local src = fh:read("*a")
	fh:close()
	check(not src:find("pal%.cardAlt[^B]", 1), "MerchantMaster.lua does not reference nonexistent pal.cardAlt")
	check(not src:find("pal%.windowBg", 1), "MerchantMaster.lua does not reference nonexistent pal.windowBg")
end

local allSkins = { "goblin", "human", "night_elf", "orc", "undead", "standard" }
for _, skinKey in ipairs(allSkins) do
	API.SetSkin(skinKey)
	local pal = Theme.GetActivePalette()
	check(type(pal.cardAltBg) == "table", skinKey .. " palette exposes cardAltBg")
	check(type(pal.winBg) == "table", skinKey .. " palette exposes winBg")
end

-- =========================================================================
-- 2. P0 #7: Main Header Metrics, Window Controls & Status Alignment
-- =========================================================================
API.SetSkin("goblin")
check(ui.topTaskListBtn:GetWidth() == 36 and ui.topTaskListBtn:GetHeight() == 36,
	"Custom skin: topTaskListBtn medallion is 36x36")
check(ui.topSendAuctionatorBtn:GetWidth() == 36 and ui.topSendAuctionatorBtn:GetHeight() == 36,
	"Custom skin: topSendAuctionatorBtn medallion is 36x36")
check(ui.topCartBtn:GetHeight() == 32,
	"Custom skin: topCartBtn height is 32px")
local function isSurfaceShown(surf)
	if not surf then return false end
	if surf.IsShown then return surf:IsShown() == true end
	if surf.fill and surf.fill.pieces and surf.fill.pieces[1] and surf.fill.pieces[1].IsShown then
		return surf.fill.pieces[1]:IsShown() == true
	end
	return false
end

check(isSurfaceShown(ui.topCartBtn.skinSurface),
	"Custom skin: topCartBtn renders framed glass_r8 surface")

for _, ck in ipairs({ "minimize", "maximize", "close" }) do
	local btn = ui.skinControls and ui.skinControls[ck]
	check(btn ~= nil, "skinControls." .. ck .. " exists")
	eq(btn:GetWidth(), 26, "skinControls." .. ck .. " width is 26px")
	eq(btn:GetHeight(), 26, "skinControls." .. ck .. " height is 26px")
	check(btn.surface ~= nil, "skinControls." .. ck .. " uses glass_r8 surface")
	check(btn.glyphHost ~= nil, "skinControls." .. ck .. " has inner vector glyphHost")
end

-- Standard skin round-trip preserves exact Apple HIG standard metrics
API.SetSkin("standard")
eq(ui.topTaskListBtn:GetWidth(), 48, "Standard skin restores topTaskListBtn width 48px")
eq(ui.topSendAuctionatorBtn:GetWidth(), 48, "Standard skin restores topSendAuctionatorBtn width 48px")
eq(ui.topCartBtn:GetHeight(), 48, "Standard skin restores topCartBtn height 48px")
check(not isSurfaceShown(ui.topCartBtn.skinSurface), "Standard skin hides custom Cart glass_r8 surface")

-- Status capsule hover pill (NineApple "pill") & detached measurement clearance
check(ui.statusCapsule.hoverPill ~= nil and ui.statusCapsule.hoverPill.surface ~= nil,
	"statusCapsule uses NineApple pill hoverPill frame")
check(ui.statusCapsule.hoverPill:IsShown() == false, "statusCapsule hoverPill starts hidden")
ui.statusCapsule:GetScript("OnEnter")(ui.statusCapsule)
check(ui.statusCapsule.hoverPill:IsShown() == true, "statusCapsule OnEnter reveals hoverPill")
ns._mmHostAnim.Step(0.15)
ui.statusCapsule:GetScript("OnLeave")(ui.statusCapsule)
ns._mmHostAnim.Step(0.15)
check(ui.statusCapsule.hoverPill:IsShown() == false, "statusCapsule OnLeave eases out and hides hoverPill")
check(ns._mmHostAnim.IsRunning() == false, "Animation ticker detaches cleanly when idle after status hover")

-- Detached measurement with standard 24px refresh button AND widened 78px "Scan AH" button
API.SetSkin("goblin")
local rb = app.ui and app.winChrome and app.winChrome.ahRefresh and app.winChrome.ahRefresh.button
if not rb and ui.statusSyncFs then rb = ui.statusSyncFs._rightAnchorBtn end
check(rb ~= nil, "statusSyncFs tracks ahRefresh.button reference")
local origRbW = rb:GetWidth()
rb:SetWidth(24)
local w24 = ui._updateStatusCapsuleWidth("Normal \194\183 Horde", "AH Ready")
local _, _, _, rx24 = getAnchorPoint(ui.statusSyncFs, "RIGHT")
eq(rx24, -(24 + 13), "statusSyncFs right offset is -(24+13) = -37px (8px gap left of 24px refresh btn)")

rb:SetWidth(78)
local w78 = ui._updateStatusCapsuleWidth("Normal \194\183 Horde", "Blizzard AH")
local _, _, _, rx78 = getAnchorPoint(ui.statusSyncFs, "RIGHT")
eq(rx78, -(78 + 13), "statusSyncFs right offset expands to -(78+13) = -91px (8px gap left of 78px Scan AH btn)")
check(w78 > w24, "statusCapsule widens cleanly for 78px Scan AH button without truncating status label")
rb:SetWidth(origRbW)
ui._updateStatusCapsuleWidth("Normal \194\183 Horde", "AH Ready")

-- =========================================================================
-- 3. P0 #8: Sidebar Nav Density, No Inactive Borders, Basket Badge & ScopeSeg
-- =========================================================================
API.SetSkin("goblin")
eq(ui.skinBasketNav:GetHeight(), 17, "Custom skin: basketNav height is 17px")
eq(ui.basketNavCount.frame:GetHeight(), 15, "Custom skin: basketNavCount badge height is 15px")
local activeNavCount, inactiveNavCount = 0, 0
for idx, nb in ipairs(ui.navOrder) do
	eq(nb:GetHeight(), 13, "Custom skin: nav row " .. idx .. " height is compact 13px")
	local _, sz = nb.labelFs:GetFont()
	eq(sz, 12, "Custom skin: nav row " .. idx .. " label is 12px")
	local isActive = (nb.skinActive ~= nil and nb.skinActive:IsShown() == true)
	if isActive then activeNavCount = activeNavCount + 1 else inactiveNavCount = inactiveNavCount + 1 end
	if nb.skinEdges then
		for eIdx = 1, #nb.skinEdges do
			eq(nb.skinEdges[eIdx]:IsShown(), isActive,
				"Custom skin: nav row " .. idx .. " edge " .. eIdx .. " shown only when active")
		end
	end
end
check(inactiveNavCount >= 17, "At least 17 inactive sidebar nav rows verified borderless")

-- scopeSeg/charScopeSeg removed; searchWrap sits cleanly at top of custom sidebar with zero dead gap
check(ui.scopeSeg == nil and ui.charScopeSeg == nil, "Custom skin: scopeSeg and charScopeSeg are removed")
local swPt, swRel, swRelPt, swX, swY = ui.searchWrap:GetPoint(1)
eq(swPt, "TOPLEFT", "Custom skin: searchWrap anchored TOPLEFT")
eq(swRel, ui.sidebar, "Custom skin: searchWrap anchored to sidebar")
eq(swRelPt, "TOPLEFT", "Custom skin: searchWrap relative TOPLEFT")
eq(swX, 12, "Custom skin: searchWrap x=12")
eq(swY, -8, "Custom skin: searchWrap shifts cleanly to top of sidebar y=-8 (zero dead gap)")
eq(ui.searchWrap:GetHeight(), 26, "Custom skin: searchWrap height is 26px")
local _, _, _, _, ovY = ui.sidebarSections[1]:GetPoint(1)
check(ovY == -38 and ovY < (swY - ui.searchWrap:GetHeight()),
	"Custom skin: OVERVIEW header clears searchWrap bottom with zero dead gap (y=" .. tostring(ovY) .. ")")

-- =========================================================================
-- 4. P0 #11: Writs Table Column Minimums, Widened Item/Area & Framed + Buy
-- =========================================================================
local writsTbl = ui.writsTable
check(writsTbl ~= nil and type(writsTbl.columns) == "table", "writsTable exists")
local writByKey = {}
for _, col in ipairs(writsTbl.columns) do
	writByKey[col.key] = col
	if col.minWidth then
		check(col.minWidth <= col.width, "Writs col '" .. tostring(col.key) .. "' minWidth <= width")
	end
end
check(writByKey.reqItemName.width >= 160 and writByKey.reqItemName.minWidth >= 160,
	"Writs Item column widened to >= 160px")
check(writByKey.zone.width >= 130 and writByKey.zone.minWidth >= 130,
	"Writs Area column widened to >= 130px")
for _, moneyKey in ipairs({ "writPrice", "mode", "grossTotal", "pouchRefund", "totalPrice", "pricePerRep" }) do
	local c = writByKey[moneyKey]
	check(c and c.minWidth and c.minWidth >= 58 and c.minWidth <= 74,
		"Writs money col '" .. moneyKey .. "' minWidth in [58, 74] (got " .. tostring(c and c.minWidth) .. ")")
end

-- Populate a Writs row and check col 13 framed "+ Buy" button
writsTbl.setRows({
	{
		writID = 22525, writName = "Test Writ", writFullName = "Craftsman's Writ - Test",
		reqItemID = 14047, reqItemName = "Runecloth", reqQty = 20, reqOwned = 0,
		zone = "Eastern Plaguelands", zoneShort = "EPL", areaDisplay = "EPL",
		unlock = { known = true }, profSkillLabel = "Tailor 250",
		rep = 125, writPrice = 10000, mode = "Buy", buyCost = 8000, grossTotal = 18000,
		pouchRefund = 7480, totalPrice = 10520, pricePerRep = 84, queuedCount = 0,
	},
})
local function firstTableRow(tbl)
	local found
	if tbl and tbl.scrollBox and tbl.scrollBox.ForEachFrame then
		tbl.scrollBox:ForEachFrame(function(frame)
			if not found and frame and frame.cells then found = frame end
		end)
	end
	return found
end

local wRow1 = firstTableRow(writsTbl)
check(wRow1 and wRow1.cells and wRow1.cells[14] ~= nil, "Writs row 1 col 14 button exists")
check(wRow1.cells[14].plate ~= nil, "Writs col 14 + Buy button uses framed glass_r8 plate")
check(wRow1.cells[14]:GetScript("OnEnter") == nil, "Writs col 14 keeps OnEnter nil (preserves tooltip contract)")

-- =========================================================================
-- 5. P1/P2: Filter Bars, Numeric Inset, Group Breaks, Profit Spread REP, Crates, Gauge & Cart Rail
-- =========================================================================
-- Standardized 24px filter bars
check(ui.cratesTitleFs ~= nil and ui.cratesTitleFs:GetJustifyH() == "LEFT",
	"Waylaid Crates title is LEFT-aligned")
eq(ui.spreadShopBtn:GetHeight(), 24, "Profit Spread filter bar button standardized to 24px")
check(ui.outlierPriceInput:GetHeight() == 24 and ui.outlierSetPriceBtn:GetHeight() == 24 and ui.outlierAddListBtn:GetHeight() == 24,
	"Price Outliers filter bar controls standardized to 24px")
check(ui.cratesCalcBtn:GetHeight() == 24 and ui.cratesBagBtn:GetHeight() == 24,
	"Waylaid Crates filter bar buttons standardized to 24px")
eq(ui.forgedSearchBox:GetHeight(), 24, "Forged Items search box standardized to 24px")

-- Right-aligned numeric cell inset (+3/-3px) & explicit col.groupBreak
local psTbl = ui.profitSpreadTable
check(psTbl ~= nil, "profitSpreadTable exists")
local psGroupBreaks = 0
for _, col in ipairs(psTbl.columns) do
	if col.groupBreak == true then psGroupBreaks = psGroupBreaks + 1 end
end
check(psGroupBreaks >= 2, "Profit Spread declares semantic col.groupBreak dividers")

-- Dynamic REP column collapse when all rows have rep == "-" and restore when rep exists
psTbl.setRows({
	{
		itemID = 3829, name = "Frost Oil", prof = "Alchemy", reqRep = 0, repSort = 0, repLabel = "-",
		craftCost = 1200, ahPrice = 2400, profit = 1080, margin = 90, dailySold = 5,
		expectedDailyProfit = 5400, listed = 2,
	},
})
eq(psTbl.columns[3].width, 0, "Profit Spread collapses all-'-' REP column to width 0")
check(psTbl.headerBtns[3]:IsShown() == false, "Profit Spread hides collapsed REP header")

-- Check +3/-3px inset on a right-aligned numeric cell in Profit Spread
local psRow1 = firstTableRow(psTbl)
check(psRow1 ~= nil, "Profit Spread row 1 rendered")
local foundInsetCell = false
for idx, col in ipairs(psTbl.columns) do
	if col.align == "RIGHT" and psRow1.cells[idx] and psRow1.cells[idx]._mmCellInset == 3 then
		foundInsetCell = true
		break
	end
end
check(foundInsetCell, "createSortableTable applies +3/-3px inset to right-aligned numeric cells")

-- Restore REP column when a row requires reputation
psTbl.setRows({
	{
		itemID = 13457, name = "Greater Fire Protection Potion", prof = "Alchemy",
		reqRep = 6, repSort = 6, repLabel = "Honored", repMet = false,
		craftCost = 5000, ahPrice = 9000, profit = 3550, margin = 71, dailySold = 4,
		expectedDailyProfit = 14200, listed = 3,
	},
})
check(psTbl.columns[3].width >= 38, "Profit Spread restores REP column when rep-locked rows are present")
check(psTbl.headerBtns[3]:IsShown() == true, "Profit Spread restores REP header when rep-locked rows are present")

-- Buy-Cap gauge seam check & OrderFlow strip contract (264 + 6 + 82 inside 356px)
local cbModal = ui.cartBuyerModal
check(cbModal ~= nil, "cartBuyerModal exists")
local collectAll = cbModal.collectAllBtn
local collectRef = cbModal.collectRefreshBtn
check(collectAll ~= nil and collectRef ~= nil, "CartBuyer collect buttons exist")
eq(collectAll:GetWidth(), 264, "OrderFlow contract: cbCollectAllBtn width preserved at 264px")
eq(collectAll:GetHeight(), 34, "OrderFlow contract: cbCollectAllBtn height preserved at 34px")
eq(collectRef:GetWidth(), 82, "OrderFlow contract: cbCollectRefreshBtn width preserved at 82px")
eq(collectRef:GetHeight(), 34, "OrderFlow contract: cbCollectRefreshBtn height preserved at 34px")

-- Trigger CartBuyer render with an active buy item to populate Buy-Cap gauge geometry
do
	local cb = app.cartBuyer
	app.sendShoppingRowsToBuyer({
		{ name = "Copper Ore", itemID = 2770, qty = 10, ahUnitPrice = 100 },
	}, "Polish Test")
	local st = cb.GetState()
	if st and st.items and st.items[1] then
		st.items[1].maxBuyUnit = 120
		st.items[1].liveUnit = 100
	end
	cbModal:Show()
	cbModal.Render()
	local cg = cbModal.capGauge
	check(cg ~= nil, "cartBuyerModal.capGauge exists")
	check(type(cg._capPx) == "number" and cg._capPx > 0, "Buy-Cap gauge computes positive _capPx at 80% MAX BUY tick")
	eq(cg._zoneEndPx, cg._capPx, "Buy-Cap gauge safe+tight bands terminate flush at 80% MAX BUY tick (zero 2% seam)")
	if cb.Reset then cb.Reset() end
	cbModal:Hide()
end

-- Draggable makeBaronScrollbar in CartBuyer
check(cbModal.listScrollTrack ~= nil and type(cbModal.listScrollTrack:GetScript("OnMouseDown")) == "function",
	"CartBuyer scrollbar track supports click-to-jump")
check(cbModal.listScrollThumb ~= nil and type(cbModal.listScrollThumb:GetScript("OnMouseDown")) == "function",
	"CartBuyer scrollbar thumb supports smooth drag")

-- =========================================================================
-- 6. P0 #12: MailHelper Consolidated ~340px Tabbed Inbox Panel & Plate CTAs
-- =========================================================================
local MH = ns.MailHelper
check(MH ~= nil, "ns.MailHelper loaded")
do
	-- Save/restore globals touched by MailHelper mount test
	local origMailFrame = _G.MailFrame
	local origInboxFrame = _G.InboxFrame
	local origSendMailFrame = _G.SendMailFrame
	local origOpenMailFrame = _G.OpenMailFrame
	local origOpenMailReplyBtn = _G.OpenMailReplyButton
	local origSendNameBox = _G.SendMailNameEditBox
	local origGetInboxNumItems = _G.GetInboxNumItems
	local origGetInboxHeaderInfo = _G.GetInboxHeaderInfo
	local origGetInboxItem = _G.GetInboxItem
	local origGetInboxItemLink = _G.GetInboxItemLink
	local origMailPresets = _G.MerchantMasterDB and _G.MerchantMasterDB.mailPresets

	local mf = CreateFrame("Frame", "TestPolishMailFrame", UIParent)
	mf:SetSize(338, 424)
	mf:Show()
	local inboxF = CreateFrame("Frame", "TestPolishInboxFrame", mf)
	inboxF:Show()
	local sendF = CreateFrame("Frame", "TestPolishSendMailFrame", mf)
	sendF:Hide()
	local openF = CreateFrame("Frame", "TestPolishOpenMailFrame", mf)
	openF:Hide()
	local replyBtn = CreateFrame("Button", "TestPolishReplyBtn", openF)
	replyBtn:SetSize(78, 22)
	local nameBox = CreateFrame("EditBox", "TestPolishSendNameBox", sendF)
	nameBox:SetText("")

	_G.MailFrame = mf
	_G.InboxFrame = inboxF
	_G.SendMailFrame = sendF
	_G.OpenMailFrame = openF
	_G.OpenMailReplyButton = replyBtn
	_G.SendMailNameEditBox = nameBox

	-- 9 inbox items (triggers 6-row cap + "+3 more" badge)
	_G.GetInboxNumItems = function() return 9, 9 end
	_G.GetInboxHeaderInfo = function(idx)
		return 134400, 134400, "Auction House", "Auction won: Item " .. idx, 0, 0, 29, 1, false, false, false, false, false
	end
	_G.GetInboxItem = function(idx, attIdx)
		if attIdx ~= 1 then return nil end
		return "Polish Mat " .. idx, 10000 + idx, 134400, 5, 1
	end
	_G.GetInboxItemLink = function(idx, attIdx)
		if attIdx ~= 1 then return nil end
		return "|cffffffff|Hitem:" .. (10000 + idx) .. ":0|h[Polish Mat " .. idx .. "]|h|r"
	end

	-- Clear cached frames so MH mounts cleanly onto our test MailFrame
	MH.itemPickerPanel = nil
	MH.presetsPanel = nil
	MH.writDumpBar = nil
	MH.openMailBtn = nil
	MH.inboxQuickStrip = nil
	MH.SetInboxTab("items")

	-- Configure 10 saved recipients (> 6 Inbox cap and > 8 SendMail cap)
	local roles = {
		{ "bank", "BankAlt" }, { "investmentStorage", "VaultAlt" },
		{ "auction", "AuctionAlt" }, { "mainCrafter", "CraftAlt" },
		{ "alchemy", "AlchAlt" }, { "blacksmithing", "SmithAlt" },
		{ "enchanting", "EnchAlt" }, { "engineering", "EngAlt" },
		{ "leatherworking", "LeatherAlt" }, { "tailoring", "TailorAlt" },
	}
	for _, r in ipairs(roles) do
		MH.SetPresetCharacter(r[1], r[2])
	end

	MH.MountOnMailFrame()
	MH.RefreshPresetsUI()

	local picker = MH.itemPickerPanel
	local presets = MH.presetsPanel
	check(picker ~= nil and presets ~= nil, "MailHelper mounted itemPickerPanel and presetsPanel")
	check(picker._topAccent ~= nil and presets._topAccent ~= nil,
		"MailHelper panels match MM Sell 2px gold top accent bar")
	check(MH.openMailBtn ~= nil and MH.openMailBtn._usesPlateButton == true,
		"MailHelper OpenMail CTA uses Theme.CreatePlateButton")
	check(MH.openMailBtn._cushionTex ~= nil, "MailHelper OpenMail CTA preserves _cushionTex")
	check(picker.rows[1].getAllBtn._usesPlateButton == true,
		"MailHelper item row Get All CTA uses Theme.CreatePlateButton")

	-- Tab 1 ("items"): expanded picker + collapsed 34px presets strip <= 340px total
	eq(MH.GetInboxTab(), "items", "Inbox defaults to 'items' tab")
	local totalItemsH = picker:GetHeight() + MH.DOCK_GAP_Y + presets:GetHeight()
	check(totalItemsH <= 340, "Tabbed Inbox ('items') combined height <= 340px (got " .. tostring(totalItemsH) .. ")")
	eq(presets:GetHeight(), 34, "Inactive presets panel collapses to 34px header strip in 'items' tab")
	check(presets.headerToggleBtn:IsShown() == true, "Collapsed presets strip exposes clickable headerToggleBtn")
	check(presets.buttons[2]._entry ~= nil, "Collapsed presets strip retains _entry binding for Click()")
	check(picker.moreBadge:IsShown() == true and picker.moreBadge:GetText() == "+3 more",
		"Item picker caps at 6 visible rows and shows '+3 more' overflow badge (got " .. tostring(picker.moreBadge:GetText()) .. ")")

	-- Tab 2 ("recipients"): collapsed 56px picker header + 6-row capped presets <= 340px total
	picker.tabRecipientsBtn:GetScript("OnClick")(picker.tabRecipientsBtn)
	eq(MH.GetInboxTab(), "recipients", "Clicking Recipients tab switches Inbox tab to 'recipients'")
	local totalRecipH = picker:GetHeight() + MH.DOCK_GAP_Y + presets:GetHeight()
	check(totalRecipH <= 340, "Tabbed Inbox ('recipients') combined height <= 340px (got " .. tostring(totalRecipH) .. ")")
	eq(picker:GetHeight(), 56, "Item picker collapses to 56px header+tabs bar in 'recipients' tab")
	check(presets.moreBadge:IsShown() == true and presets.moreBadge:GetText() == "+4 more",
		"Inbox Recipients tab caps at 6 rows and shows '+4 more' overflow badge (got " .. tostring(presets.moreBadge:GetText()) .. ")")

	-- SendMailFrame: safetyCaption aligned at X=14 and full 8-row page + "+2 more"
	inboxF:Hide()
	sendF:Show()
	MH.RefreshPresetsUI()
	check(picker:IsShown() == true and picker:GetHeight() == 56,
		"SendMail keeps collapsed 56px itemPickerPanel bar on top (got shown=" .. tostring(picker:IsShown()) .. ", h=" .. tostring(picker:GetHeight()) .. ")")
	local _, presetsRelTo = getAnchorPoint(presets, "TOPLEFT")
	check(presetsRelTo == picker, "SendMail stacks presetsPanel underneath itemPickerPanel")
	check(presets.safetyCaption ~= nil and presets.safetyCaption:IsShown() == true,
		"SendMail displays safetyCaption")
	local _, _, _, capX = getAnchorPoint(presets.safetyCaption, "BOTTOMLEFT")
	eq(capX, 14, "MailHelper safetyCaption is aligned at X=14")
	check(presets.moreBadge:IsShown() == true and presets.moreBadge:GetText() == "+2 more",
		"SendMail caps at 8 visible rows per page and shows '+2 more' overflow badge (got " .. tostring(presets.moreBadge:GetText()) .. ")")

	-- Restore globals & DB cleanly
	MH.SetInboxTab("items")
	_G.MailFrame = origMailFrame
	_G.InboxFrame = origInboxFrame
	_G.SendMailFrame = origSendMailFrame
	_G.OpenMailFrame = origOpenMailFrame
	_G.OpenMailReplyButton = origOpenMailReplyBtn
	_G.SendMailNameEditBox = origSendNameBox
	_G.GetInboxNumItems = origGetInboxNumItems
	_G.GetInboxHeaderInfo = origGetInboxHeaderInfo
	_G.GetInboxItem = origGetInboxItem
	_G.GetInboxItemLink = origGetInboxItemLink
	if _G.MerchantMasterDB then _G.MerchantMasterDB.mailPresets = origMailPresets end
end

-- =========================================================================
-- 7. P1/P2: AHSellTab Right-Aligned Unit Price, Depth Bars (0.12) & Sparkline
-- =========================================================================
local tab = ns.AHSellTab
check(tab ~= nil, "ns.AHSellTab loaded")
_G.AuctionHouseFrame:Show()
tab.EnsureAttached()
tab.SelectTab()

eq(tab.sellPricesCol1:GetJustifyH(), "RIGHT", "AHSellTab Unit Price / Buyout Price header is RIGHT-aligned")
eq(tab.sellPricesCol2:GetJustifyH(), "RIGHT", "AHSellTab Bid Price header is RIGHT-aligned")
eq(tab.sellPricesRows[1].c1:GetJustifyH(), "RIGHT", "AHSellTab Unit Price cell is RIGHT-aligned")
eq(tab.sellPricesRows[1].c2:GetJustifyH(), "RIGHT", "AHSellTab Bid Price cell is RIGHT-aligned")

-- Render Current Prices with 3 listings and verify cumulative depth bars at alpha 0.12
do
	local of = app.orderFlow
	local sl = of.GetState().stages.sell
	local origItems, origIdx = sl.items, sl.activeIndex
	sl.items = {
		{
			itemID = 2770, name = "Copper Ore", quality = 1, inBags = 20, totalQty = 20, remaining = 20, postQty = 20,
			channel = "ah", isCommodity = true, listingsScanned = true,
			currentListings = {
				{ price = 1000, quantity = 10, containsOwnerItem = false },
				{ price = 1100, quantity = 30, containsOwnerItem = true, numOwnerItems = 30 },
				{ price = 1250, quantity = 60, containsOwnerItem = false },
			},
		},
	}
	sl.activeIndex = 1
	tab.SetSubTab("prices")

	local r1, r2, r3, r4 = tab.sellPricesRows[1], tab.sellPricesRows[2], tab.sellPricesRows[3], tab.sellPricesRows[4]
	check(r1.depthBar and r1.depthBar:IsShown() == true, "Current Prices row 1 shows depthBar")
	check(r2.depthBar and r2.depthBar:IsShown() == true, "Current Prices row 2 shows depthBar")
	check(r3.depthBar and r3.depthBar:IsShown() == true, "Current Prices row 3 shows depthBar")
	check(r4.depthBar and r4.depthBar:IsShown() == false, "Unused Current Prices row 4 hides depthBar")
	eq(r1._depthAlpha, 0.12, "Current Prices depthBar alpha is 0.12")
	check(r1.depthBar:GetWidth() < r2.depthBar:GetWidth() and r2.depthBar:GetWidth() < r3.depthBar:GetWidth(),
		"Current Prices cumulative depthBar widths grow monotonically across listings")

	-- Render Price History with >= 2 trend points and verify compact mini sparkline header
	local origGetTrend7d = ns.MarketScan and ns.MarketScan.GetItemTrend7d
	if ns.MarketScan then
		local dayNow = math.floor(((time and time()) or 1700000000) / 86400)
		ns.MarketScan.GetItemTrend7d = function()
			return {
				currentPrice = 1400,
				trendPct = 18.5,
				direction = "up",
				source = "7d",
				points = {
					{ d = dayNow - 4, price = 1000, qty = 40, salesPerDay = 12 },
					{ d = dayNow - 3, price = 1100, qty = 35, salesPerDay = 14 },
					{ d = dayNow - 2, price = 1250, qty = 30, salesPerDay = 16 },
					{ d = dayNow - 1, price = 1320, qty = 28, salesPerDay = 15 },
					{ d = dayNow,     price = 1400, qty = 22, salesPerDay = 18 },
				},
			}
		end
		ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
		tab.SetSubTab("history")

		local spark = tab.sellHistorySparkline
		check(spark ~= nil and spark:IsShown() == true, "Price History displays compact mini trend sparkline header")
		eq(spark._pointCount, 5, "Sparkline renders all 5 trend points")
		eq(spark._trendDir, "up", "Sparkline detects upward price trend")
		check(spark.bars[1]:IsShown() == true and spark.bars[5]:IsShown() == true and spark.bars[6]:IsShown() == false,
			"Sparkline shows exact number of pooled bars (5 shown, bar 6 hidden)")
		check(spark.bars[5]:GetHeight() > spark.bars[1]:GetHeight(),
			"Sparkline bar height scales with price (newest bar taller than oldest on uptrend)")

		-- Empty / <2 points hides sparkline cleanly
		ns.MarketScan.GetItemTrend7d = function()
			return { currentPrice = 1000, points = { { d = dayNow, price = 1000, qty = 5 } } }
		end
		ns.priceCacheEpoch = (tonumber(ns.priceCacheEpoch) or 0) + 1
		tab.Render()
		check(spark:IsShown() == false, "Sparkline hides cleanly when fewer than 2 price points exist")

		ns.MarketScan.GetItemTrend7d = origGetTrend7d
	end

	sl.items, sl.activeIndex = origItems, origIdx
	tab.SetSubTab("prices")
end

-- =========================================================================
-- 8. Micro-Animations: 1px Press, HookScript Preservation, Combat Safety, Zero-Idle OnUpdate
-- =========================================================================
do
	local testBtn = CreateFrame("Button", nil, UIParent)
	testBtn:SetSize(80, 24)
	testBtn.fs = testBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	testBtn.fs:SetPoint("CENTER", testBtn, "CENTER", 0, 0)
	local existingDownCalls = 0
	testBtn:SetScript("OnMouseDown", function() existingDownCalls = existingDownCalls + 1 end)

	ns._mmHostAnim.AttachPressFeedback(testBtn, { target = testBtn.fs })
	testBtn:GetScript("OnMouseDown")(testBtn)
	eq(existingDownCalls, 1, "AttachPressFeedback preserves existing OnMouseDown script via HookScript")
	local _, _, _, _, yDown = getAnchorPoint(testBtn.fs, "CENTER")
	eq(yDown, -1, "Press feedback shifts target downward by 1px on OnMouseDown")

	testBtn:GetScript("OnMouseUp")(testBtn)
	local _, _, _, _, yUp = getAnchorPoint(testBtn.fs, "CENTER")
	eq(yUp, 0, "Press feedback restores target to exact resting Y on OnMouseUp")

	-- Combat lockdown guard: refuses point shifts when InCombatLockdown() returns true
	local origCombat = _G.InCombatLockdown
	_G.InCombatLockdown = function() return true end
	testBtn:GetScript("OnMouseDown")(testBtn)
	local _, _, _, _, yCombat = getAnchorPoint(testBtn.fs, "CENTER")
	eq(yCombat, 0, "Press feedback skips point shifts during InCombatLockdown()")
	_G.InCombatLockdown = origCombat

	-- Shared animation ticker attaches while active and detaches completely when idle
	local lastVal = 0
	local doneCalled = false
	ns._mmHostAnim.Animate("polish_test_tween", 0.10, 0, 1, function(v) lastVal = v end, function() doneCalled = true end)
	check(ns._mmHostAnim.IsRunning() == true, "Animation ticker attaches OnUpdate while tween is active")
	ns._mmHostAnim.Step(0.05)
	check(lastVal > 0.5 and lastVal < 1.0, "Ease-out cubic advances smoothly mid-tween")
	ns._mmHostAnim.Step(0.06)
	eq(lastVal, 1, "Tween lands cleanly on exact target value")
	check(doneCalled == true, "Tween invokes onDone callback upon completion")
	eq(ns._mmHostAnim.ActiveCount(), 0, "Active tween count drops to 0 after completion")
	check(ns._mmHostAnim.IsRunning() == false, "Animation ticker detaches OnUpdate (zero idle CPU)")

	-- Opus review P1/P2 regressions: idle hoverTex hidden even with Theme loaded + FontString restores if combat begins mid-click
	API.SetSkin("goblin")
	local nav1 = ui.navOrder and ui.navOrder[1]
	check(nav1 ~= nil and nav1.hoverFrame ~= nil and nav1.hoverFrame:IsShown() == false,
		"Sidebar nav1 hoverFrame starts hidden while idle with Theme loaded")
	if nav1 and nav1.hoverFrame then
		nav1:GetScript("OnEnter")(nav1)
		ns._mmHostAnim.Step(0.15)
		check(nav1.hoverFrame:IsShown() == true, "Sidebar nav1 hoverFrame reveals on OnEnter")
		nav1:GetScript("OnLeave")(nav1)
		ns._mmHostAnim.Step(0.15)
		check(nav1.hoverFrame:IsShown() == false, "Sidebar nav1 hoverFrame hides cleanly after OnLeave")
	end
	check(ui.skinBasketNav and ui.skinBasketNav.hoverFrame and ui.skinBasketNav.hoverFrame:IsShown() == false,
		"skinBasketNav hoverFrame starts hidden while idle with Theme loaded")
	check(ui.skinControls and ui.skinControls.close and (ui.skinControls.close.PaintControl ~= nil)
		and (ui.skinControls.close._hovWrap == nil or ui.skinControls.close._hovWrap:IsShown() == false),
		"skinControls.close initializes cleanly without stuck hover wrap")
	local origCombat2 = _G.InCombatLockdown
	testBtn:GetScript("OnMouseDown")(testBtn)
	local _, _, _, _, yMidDown = getAnchorPoint(testBtn.fs, "CENTER")
	eq(yMidDown, -1, "Press shifts unprotected FontString down before combat begins")
	_G.InCombatLockdown = function() return true end
	testBtn:GetScript("OnMouseUp")(testBtn)
	local _, _, _, _, yMidUp = getAnchorPoint(testBtn.fs, "CENTER")
	eq(yMidUp, 0, "OnMouseUp restores unprotected FontString to resting Y even if combat started mid-click")
	_G.InCombatLockdown = origCombat2
end

-- Wave 1 core-shell perf, correctness, and dead-code regressions
do
	-- 1. Dead UI widgets removed
	check(ui.originBtn == nil and ui.merchantOnlyCheck == nil and ui.navBasketCount == nil,
		"Wave 1: dead originBtn, merchantOnlyCheck, and navBasketCount removed")

	-- 2. SetListScrollOffset / SetDestScrollOffset early-return on unchanged offset
	local modal = ui.cartBuyerModal
	if modal and modal.SetListScrollOffset and modal.SetDestScrollOffset then
		local origRender = modal.Render
		local renderCalls = 0
		modal.Render = function(...) renderCalls = renderCalls + 1; return origRender(...) end
		modal.SetListScrollOffset(modal.GetListScrollOffset())
		modal.SetDestScrollOffset(modal.GetDestScrollOffset())
		modal.Render = origRender
		eq(renderCalls, 0, "Wave 1: SetListScrollOffset/SetDestScrollOffset no-op on unchanged offset")
	end

	-- 3. craftTimerBar has nil OnUpdate when idle/hidden
	if modal and modal.craftTimerBar then
		check(modal.craftTimerBar:GetScript("OnUpdate") == nil,
			"Wave 1: craftTimerBar OnUpdate is nil while idle/hidden")
	end

	-- 4. cbClearBtn & cbRestoreBtn tooltips wired
	if modal and modal.clearBtn and modal.restoreBtn then
		check(type(modal.clearBtn:GetScript("OnEnter")) == "function", "Wave 1: cbClearBtn has tooltip OnEnter")
		check(type(modal.restoreBtn:GetScript("OnEnter")) == "function", "Wave 1: cbRestoreBtn has tooltip OnEnter")
	end

	-- 5. resetDisenchantCrafterFilters clears skill min/max
	MerchantMasterDB.disenchantCrafterSkillMin = 150
	MerchantMasterDB.disenchantCrafterSkillMax = 250
	app.resetDisenchantCrafterFilters()
	check(MerchantMasterDB.disenchantCrafterSkillMin == nil and MerchantMasterDB.disenchantCrafterSkillMax == nil,
		"Wave 1: resetDisenchantCrafterFilters clears disenchantCrafterSkillMin/Max")

	-- 6. applyTableStyle skips redundant Theme.SetTableStyle when unchanged
	local curStyle = Theme.GetTableStyle()
	local origSetStyle = Theme.SetTableStyle
	local setStyleCalls = 0
	Theme.SetTableStyle = function(...) setStyleCalls = setStyleCalls + 1; return origSetStyle(...) end
	app.applyTableStyle(curStyle)
	Theme.SetTableStyle = origSetStyle
	eq(setStyleCalls, 0, "Wave 1: applyTableStyle skips redundant Theme.SetTableStyle when unchanged")

	-- 7. Watchlist tab sets statusText
	app.panel:Show()
	ui.statusText:SetText("STALE_STATUS")
	app.setTab("watchlist")
	check(ui.statusText:GetText():find("Watchlist", 1, true) ~= nil,
		"Wave 1: watchlist tab updates app.ui.statusText")

	-- 8. Dashboard mode switch syncs MerchantMasterDB.dashboardBriefRange
	app.setTab("dashboard")
	app.setDashboardMode("bloomberg")
	MerchantMasterDB.dashboardBriefRange = "30d"
	app.setDashboardMode("brief")
	if ui.dashBriefView and ui.dashBriefView.GetState then
		eq(ui.dashBriefView:GetState().rangeKey, "30d",
			"Wave 1: switching dashboard mode syncs MerchantMasterDB.dashboardBriefRange")
	end

	-- 9. Rep summaryBox & forgedBar responsive layout
	check(ui.repSummaryBox and type(ui.repSummaryBox.Layout) == "function", "Wave 1: repSummaryBox exposes Layout")
	ui.repSummaryBox:Layout(860)
	check(ui.forgedBar and type(ui.forgedBar.Layout) == "function", "Wave 1: forgedBar exposes Layout")
	ui.forgedBar:Layout(860)
	check(ui.forgedSearchBox:GetWidth() <= 224 and ui.forgedSearchBox:GetWidth() >= 90,
		"Wave 1: forgedBar Layout clamps forgedSearchBox width cleanly at 860px")

	-- 10. inTransitItemsForTarget does not double-count first-name-only eTo across sibling alts
	local origChars = MerchantMasterDB.chars
	local origTransit = MerchantMasterLedgerDB and MerchantMasterLedgerDB.inTransitMail
	local origInclAlts, origInclMail = MerchantMasterDB.includeAlts, MerchantMasterDB.includeMail
	MerchantMasterDB.includeAlts = true
	MerchantMasterDB.includeMail = true
	MerchantMasterDB.chars = {
		["Normal-Horde-Forever-Hero Main"] = { name = "Hero Main", firstName = "Hero", economy = "Normal-Horde", realm = "Forever", bags = {}, bank = {}, mail = {} },
		["Normal-Horde-Forever-John Doe"] = { name = "John Doe", firstName = "John", economy = "Normal-Horde", realm = "Forever", bags = {}, bank = {}, mail = {} },
		["Normal-Horde-Forever-John Smith"] = { name = "John Smith", firstName = "John", economy = "Normal-Horde", realm = "Forever", bags = {}, bank = {}, mail = {} },
	}
	app.charKey = "Normal-Horde-Forever-Hero Main"
	app.char = MerchantMasterDB.chars[app.charKey]
	_G.MerchantMasterLedgerDB = _G.MerchantMasterLedgerDB or {}
	_G.MerchantMasterLedgerDB.inTransitMail = {
		{ toChar = "Normal-Horde-Forever-John", fromChar = "Normal-Horde-Forever-Hero Main", econ = "Normal-Horde", expiresAt = time() + 3600, items = { [4306] = 7 } },
	}
	local byID = MerchantMasterAPI.GetOwnedCountsByID()
	eq(byID[4306], 7, "Wave 1: first-name-only inTransitMail counted once across sibling John Doe / John Smith alts")
	MerchantMasterDB.chars = origChars
	MerchantMasterDB.includeAlts, MerchantMasterDB.includeMail = origInclAlts, origInclMail
	_G.MerchantMasterLedgerDB.inTransitMail = origTransit
	if origChars and origChars[app.charKey] then app.char = origChars[app.charKey] end

	-- 11. an_* -> an_* sub-tab switch skips non-Analytics GetPlayerProfessions/GetMerchantReputation work
	app.setTab("an_overview")
	local origGetProfs, origGetRep = ns.GetPlayerProfessions, ns.GetMerchantReputation
	local profCalls, repCalls = 0, 0
	ns.GetPlayerProfessions = function(...) profCalls = profCalls + 1; return origGetProfs(...) end
	ns.GetMerchantReputation = function(...) repCalls = repCalls + 1; return origGetRep(...) end
	app.setTab("an_ledger")
	ns.GetPlayerProfessions, ns.GetMerchantReputation = origGetProfs, origGetRep
	eq(profCalls, 0, "Wave 1: an_* -> an_* sub-tab switch skips redundant GetPlayerProfessions")
	eq(repCalls, 0, "Wave 1: an_* -> an_* sub-tab switch skips redundant GetMerchantReputation")

	-- 12. panel:OnHide defers Pricing.TrimMemory() to avoid synchronous close stutter and cancels on quick reopen
	local origTrim = ns.Pricing and ns.Pricing.TrimMemory
	local origAfter = _G.C_Timer and _G.C_Timer.After
	local trimCalls = 0
	local deferredTimers = {}
	if ns.Pricing and _G.C_Timer then
		ns.Pricing.TrimMemory = function(...) trimCalls = trimCalls + 1; if origTrim then return origTrim(...) end end
		_G.C_Timer.After = function(delay, fn)
			deferredTimers[#deferredTimers + 1] = { delay = delay, fn = fn }
			if delay ~= 45 and origAfter then return origAfter(delay, fn) end
		end
		app.panel:Hide()
		eq(trimCalls, 0, "panel OnHide skips synchronous Pricing.TrimMemory() to prevent close lag")
		app.panel:Show()
		for _, t in ipairs(deferredTimers) do
			if t.delay == 45 and t.fn then t.fn() end
		end
		eq(trimCalls, 0, "Reopening panel before 45s cancels deferred Pricing.TrimMemory()")
		deferredTimers = {}
		app.panel:Hide()
		for _, t in ipairs(deferredTimers) do
			if t.delay == 45 and t.fn then t.fn() end
		end
		check(trimCalls >= 1, "Deferred Pricing.TrimMemory() runs after 45s while panel stays hidden")
		_G.C_Timer.After = origAfter
		ns.Pricing.TrimMemory = origTrim
	end

	-- 13. R2 Core Shell fixes: Pin HUD anchor/refresh, Quick Look statsRow copy, batch qty, 60s watcher, modals & dead code
	do
		-- 13a. Dead code removed
		check(app.getSidebarRailWidth == nil, "R2: dead app.getSidebarRailWidth removed")
		check(app.getRepColumnConfig == nil, "R2: dead app.getRepColumnConfig removed")
		check(ui.dashSubHdr == nil, "R2: dead app.ui.dashSubHdr removed")

		-- 13b. Pin HUD: anchorPanel early-returns when minimized (AH show/close does not restore 'main' pos)
		app.panel:Show()
		app.setTab("dashboard")
		app.setMinimized(true)
		app.panel.userMoved = false
		local restoreCalls = {}
		local origRestore = ns.Window.RestorePosition
		ns.Window.RestorePosition = function(frame, key)
			restoreCalls[#restoreCalls + 1] = key
			return true
		end
		app.panel:ClearAllPoints()
		app.panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 321, 654)
		if hostEnv and hostEnv.eventFrame and hostEnv.eventFrame._scripts and hostEnv.eventFrame._scripts.OnEvent then
			hostEnv.eventFrame._scripts.OnEvent(hostEnv.eventFrame, "AUCTION_HOUSE_CLOSED")
		end
		ns.Window.RestorePosition = origRestore
		eq(#restoreCalls, 0, "R2: AUCTION_HOUSE_CLOSED while minimized never teleports pinned HUD to 'main' position")
		local pt, _, _, px, py = app.panel:GetPoint(1)
		check(pt == "TOPLEFT" and px == 321 and py == 654,
			"R2: Pinned HUD keeps exact minimized coordinates across AH close")

		-- 13c. 60s snapshot freshness watcher calls ahRefresh:Update() once and MinimizedBar.Refresh() (never Sync)
		local refreshCtrl = ui.winChrome and ui.winChrome.ahRefresh
		local origUpd = refreshCtrl and refreshCtrl.Update
		local origMinSync = ns.MinimizedBar and ns.MinimizedBar.Sync
		local origMinRef = ns.MinimizedBar and ns.MinimizedBar.Refresh
		local updCalls, syncCalls, refCalls = 0, 0, 0
		if refreshCtrl and origUpd then
			refreshCtrl.Update = function(self, ...) updCalls = updCalls + 1; return origUpd(self, ...) end
		end
		if ns.MinimizedBar then
			ns.MinimizedBar.Sync = function(...) syncCalls = syncCalls + 1; if origMinSync then return origMinSync(...) end end
			ns.MinimizedBar.Refresh = function(...) refCalls = refCalls + 1; if origMinRef then return origMinRef(...) end end
		end
		app.tickSnapshotFreshnessWatcher()
		if refreshCtrl and origUpd then refreshCtrl.Update = origUpd end
		if ns.MinimizedBar then
			ns.MinimizedBar.Sync = origMinSync
			ns.MinimizedBar.Refresh = origMinRef
		end
		eq(updCalls, 1, "R2: 60s watcher calls ahRefresh:Update() exactly once (no double update)")
		eq(syncCalls, 0, "R2: 60s watcher does not call heavy MinimizedBar.Sync()")
		eq(refCalls, 1, "R2: 60s watcher refreshes minimized HUD once via MinimizedBar.Refresh()")
		app.setMinimized(false)

		-- 13d. Realm Market _guideModal closes on minimize and panel:Hide()
		app.setTab("realm_market")
		local rmView = ui.realmMarketView
		if rmView then
			local mockGuide = CreateFrame("Frame", nil, UIParent)
			mockGuide:Show()
			local origGuide = rmView._guideModal
			rmView._guideModal = mockGuide
			app.setMinimized(true)
			check(not mockGuide:IsShown(), "R2: setMinimized(true) closes Realm Market _guideModal")
			app.setMinimized(false)
			mockGuide:Show()
			app.panel:Hide()
			check(not mockGuide:IsShown(), "R2: panel:Hide() closes Realm Market _guideModal")
			rmView._guideModal = origGuide
		end
		app.panel:Show()

		-- 13e. buildRecipeQuickLookRow copies full statsRow fields (including sellable & wowheadURL) without mutating source
		local sampleRec
		for _, r in ipairs(ns.RECIPES or {}) do
			if r.outputItemID and r.outputItemID > 0 and r.bop ~= true and r.noOutput ~= true and r.isEnchant ~= true then
				sampleRec = r
				break
			end
		end
		check(sampleRec ~= nil, "R2: found sample tradeable recipe")
		local srcRow = { outputItemID = sampleRec.outputItemID, spellID = sampleRec.spellID, prof = sampleRec.prof, name = sampleRec.name }
		local ql = app.buildRecipeQuickLookRow(srcRow)
		check(ql ~= nil and ql ~= srcRow, "R2: buildRecipeQuickLookRow returns fresh copy without mutating source row")
		check(srcRow.sellable == nil and srcRow.recipe == nil, "R2: source row stays unmutated")
		check(ql.sellable == true, "R2: Quick Look row preserves sellable=true (no false 'Output is not tradeable')")
		check(type(ql.wowheadURL) == "string" and ql.wowheadURL ~= "", "R2: Quick Look row populates wowheadURL")

		-- 13f. adjustRecipeShoppingQty batch=true skips per-row provider RepaintShoppingQty
		local origRepaint = app.superListProvider and app.superListProvider.RepaintShoppingQty
		local repaintCalls = 0
		if app.superListProvider then
			app.superListProvider.RepaintShoppingQty = function(...)
				repaintCalls = repaintCalls + 1
				if origRepaint then return origRepaint(...) end
			end
		end
		local prevQueue = MerchantMasterDB.craftOrderQueue
		MerchantMasterDB.craftOrderQueue = {}
		local qBatch = app.adjustRecipeShoppingQty(sampleRec, 2, { batch = true })
		eq(qBatch, 2, "R2: adjustRecipeShoppingQty batch=true updates queued quantity")
		eq(repaintCalls, 0, "R2: adjustRecipeShoppingQty batch=true skips per-row RepaintShoppingQty")
		MerchantMasterDB.craftOrderQueue = prevQueue
		if app.superListProvider then app.superListProvider.RepaintShoppingQty = origRepaint end
	end

	-- =========================================================================
	-- 14. C3 Regression Coverage (#7, #11, #13, #15, #16, #20)
	-- =========================================================================
	do
		-- 14a (#7): repPop & wowheadModal Esc propagation + sidebarOptionsHost OnHide CloseDropDown
		app.panel:Show()
		app.setTab("rep")
		if app.toggleRepColumnSettings then
			app.toggleRepColumnSettings(true)
			local repPop = ui.repColSettingsPopover or ui.repColPopover or ui.repPop
			check(repPop ~= nil, "C3 #7: repColSettingsPopover exists")
			if repPop then
				local prop = nil
				local origProp = repPop.SetPropagateKeyboardInput
				repPop.SetPropagateKeyboardInput = function(self, v) prop = v; if origProp then origProp(self, v) end end
				repPop:GetScript("OnKeyDown")(repPop, "W")
				check(prop == true, "C3 #7: repPop leaves keyboard propagation true on WASD")
				repPop:GetScript("OnKeyDown")(repPop, "ESCAPE")
				check(prop == false and not repPop:IsShown(), "C3 #7: repPop consumes ESCAPE without resetting propagate=true in OnHide")
				repPop.SetPropagateKeyboardInput = origProp
			end
		end
		if ui.wowheadModal then
			local wm = ui.wowheadModal
			local prop = nil
			local origProp = wm.SetPropagateKeyboardInput
			wm.SetPropagateKeyboardInput = function(self, v) prop = v; if origProp then origProp(self, v) end end
			wm:Show()
			check(prop == true, "C3 #7: wowheadModal keeps propagate=true on show")
			wm:GetScript("OnKeyDown")(wm, "W")
			check(prop == true and wm:IsShown(), "C3 #7: wowheadModal passes WASD through")
			wm:GetScript("OnKeyDown")(wm, "ESCAPE")
			check(prop == false and not wm:IsShown(), "C3 #7: wowheadModal consumes ESCAPE without OnHide resetting propagate=true")
			wm.SetPropagateKeyboardInput = origProp
		end
		if ui.sidebarOptionsHost then
			local ddCloses = 0
			local origCloseDD = ns.Theme.CloseDropDown
			ns.Theme.CloseDropDown = function(...) ddCloses = ddCloses + 1; if origCloseDD then return origCloseDD(...) end end
			ui.sidebarOptionsHost:Show()
			ui.sidebarOptionsHost:Hide()
			check(ddCloses >= 1, "C3 #7: sidebarOptionsHost OnHide calls Theme.CloseDropDown()")
			ns.Theme.CloseDropDown = origCloseDD
		end

		-- 14b (#11): Header sort click re-sorts cached rows for profit_spread, writs, rep, calc_rep without app.refresh()
		local origRefresh = app.refresh
		for _, spec in ipairs({
			{ tab = "profit_spread", tbl = ui.profitSpreadTable },
			{ tab = "writs", tbl = ui.writsTable },
			{ tab = "rep", tbl = ui.repTable },
			{ tab = "calc_rep", tbl = ui.repPlanTable },
		}) do
			if spec.tbl and spec.tbl.headerBtns and spec.tbl.headerBtns[1] then
				app.setTab(spec.tab)
				local refHits = 0
				app.refresh = function() refHits = refHits + 1 end
				spec.tbl.headerBtns[1]:GetScript("OnClick")(spec.tbl.headerBtns[1])
				eq(refHits, 0, "C3 #11: header sort on " .. spec.tab .. " re-sorts cached rows without full app.refresh()")
				app.recipeStatsRevision = (app.recipeStatsRevision or 0) + 1
				spec.tbl.headerBtns[1]:GetScript("OnClick")(spec.tbl.headerBtns[1])
				eq(refHits, 1, "C3 #11: header sort on " .. spec.tab .. " falls back to app.refresh() when data revision changes")
				app.refresh = origRefresh
			end
		end

		-- 14c (#13): refreshCurrencyUI drops .Invalidate("prices"); single-item InvalidateItemPrices preserves uiPriceBank
		local badPriceInv = 0
		local origSLInv = ns.SuperList and ns.SuperList.Invalidate
		if ns.SuperList then
			ns.SuperList.Invalidate = function(reason, ...)
				if reason == "prices" then badPriceInv = badPriceInv + 1 end
				if origSLInv then return origSLInv(reason, ...) end
			end
		end
		app.refreshCurrencyUI()
		eq(badPriceInv, 0, "C3 #13: app.refreshCurrencyUI() never calls SuperList.Invalidate('prices')")
		if ns.SuperList then ns.SuperList.Invalidate = origSLInv end

		local sentinelBank = app.getUIPriceBank()
		sentinelBank.mktPrice[999999] = 12345
		sentinelBank.mktPrice[2589] = 500
		local bloomWipes = 0
		local origBloom = ns.DashboardBloombergModel and ns.DashboardBloombergModel.InvalidateCache
		if ns.DashboardBloombergModel then
			ns.DashboardBloombergModel.InvalidateCache = function(...)
				bloomWipes = bloomWipes + 1
				if origBloom then return origBloom(...) end
			end
		end
		ns.InvalidateItemPrices({ [2589] = true })
		check(app.uiPriceBank == sentinelBank and sentinelBank.mktPrice[999999] == 12345,
			"C3 #13: single-item InvalidateItemPrices does NOT wipe app.uiPriceBank")
		eq(bloomWipes, 0, "C3 #13: single-item InvalidateItemPrices does NOT broadcast-clear unrelated DashboardBloombergModel")
		if ns.DashboardBloombergModel then ns.DashboardBloombergModel.InvalidateCache = origBloom end

		-- 14d (#15): SPELL_UPDATE_COOLDOWN & ctx.isActive gated on not app._minimized; refreshQuickLook gated on visible
		local cdCalls = 0
		local origScanCD = app.scanPlayerCooldowns
		app.scanPlayerCooldowns = function() cdCalls = cdCalls + 1 end
		local origMin = app._minimized
		app._minimized = true
		app.panel:Show()
		if _G.C_Timer then
			local origAfter = _G.C_Timer.After
			_G.C_Timer.After = function(_, fn) fn() end
			-- Trigger SPELL_UPDATE_COOLDOWN through host event frame if accessible
			for _, f in ipairs(frames or {}) do
				local onEv = f and f.GetScript and f:GetScript("OnEvent")
				if onEv and f.IsEventRegistered and f:IsEventRegistered("SPELL_UPDATE_COOLDOWN") then
					onEv(f, "SPELL_UPDATE_COOLDOWN")
				end
			end
			_G.C_Timer.After = origAfter
		end
		eq(cdCalls, 0, "C3 #15: SPELL_UPDATE_COOLDOWN does not call scanPlayerCooldowns while minimized")
		app._minimized = origMin
		app.scanPlayerCooldowns = origScanCD

		-- 14e (#16): CartBuyer drawer defers heavy child construction until SetExtended(true)
		if ui.cartBuyerModal then
			local cbm = ui.cartBuyerModal
			check(type(cbm.treeChainNodes) == "table" and #cbm.treeChainNodes == 0,
				"C3 #16: CartBuyer drawer defers chain node construction until extended")
			check(type(cbm.treeDestRows) == "table" and #cbm.treeDestRows == 0,
				"C3 #16: CartBuyer drawer defers destination row construction until extended")
		end

		-- 14f (#20): Dead field selectedSpreadItemID trimmed
		check(app.selectedSpreadItemID == nil, "C3 #20: dead app.selectedSpreadItemID trimmed")

		-- 14g: AH_CLOSED & AH_PURCHASE lag regressions (with /mm open)
		local origRefreshAH = app.refresh
		local origInvStatsAH = app.invalidateRecipeStats
		local origTimerAH = _G.C_Timer and _G.C_Timer.After
		local ahRefHits, ahInvHits, ahTimers = 0, 0, {}
		local hostEvFrame = (hostEnv and hostEnv.eventFrame) or nil
		if not hostEvFrame then
			for _, f in ipairs(frames or {}) do
				if f and f._events and f._events["AUCTION_HOUSE_CLOSED"] and f._events["COMMODITY_PURCHASE_SUCCEEDED"] then
					hostEvFrame = f
					break
				end
			end
		end
		check(hostEvFrame ~= nil, "Perf: located host eventFrame for AH lag regressions")
		app.refresh = function() ahRefHits = ahRefHits + 1 end
		app.invalidateRecipeStats = function(r, ids) ahInvHits = ahInvHits + 1; return origInvStatsAH(r, ids) end
		if _G.C_Timer then _G.C_Timer.After = function(d, fn) ahTimers[#ahTimers + 1] = { delay = d, fn = fn } end end
		app.panel:Show()
		app.setTab("profit_spread")
		ahRefHits, ahInvHits, ahTimers = 0, 0, {}
		if hostEvFrame then hostEvFrame:GetScript("OnEvent")(hostEvFrame, "AUCTION_HOUSE_CLOSED") end
		eq(ahRefHits, 0, "Perf: AUCTION_HOUSE_CLOSED on non-bags tab skips synchronous app.refresh()")
		if hostEvFrame then
			hostEvFrame:GetScript("OnEvent")(hostEvFrame, "COMMODITY_PURCHASE_SUCCEEDED")
			hostEvFrame:GetScript("OnEvent")(hostEvFrame, "AUCTION_HOUSE_PURCHASE_COMPLETED", 555)
		end
		eq(ahInvHits, 0, "Perf: AH purchase events do not broad-invalidate recipe ownership stats")
		for _, t in ipairs(ahTimers) do if t.fn then t.fn() end end
		eq(ahRefHits, 0, "Perf: AH purchase events skip unrelated profit_spread refresh")
		-- Crafting cast deferral checks
		local origUnitCast = _G.UnitCastingInfo
		_G.UnitCastingInfo = function() return "Craft Spell" end
		ahTimers = {}
		app.scheduleRefresh("bags")
		check(#ahTimers == 1 and ahTimers[1].delay == 0.50, "Perf: scheduleRefresh('bags') defers while casting")
		if origTimerAH and _G.C_Timer then _G.C_Timer.After = origTimerAH end
		_G.UnitCastingInfo = origUnitCast
		app.invalidateRecipeStats = origInvStatsAH
		app.refresh = origRefreshAH

		-- 14h: Phase-1 P0 Host Polish Regressions (CORE-006, CORE-008, CORE-019, CORE-024, CORE-030)
		-- CORE-006: sidebarOptionsHost drops full-screen popCatcher and clears keyboard on PLAYER_REGEN_DISABLED
		check(ui.popCatcher == nil, "CORE-006: full-screen popCatcher frame removed")
		if ui.sidebarOptionsHost then
			local soh = ui.sidebarOptionsHost
			local function hasEv(f, ev)
				if f.IsEventRegistered then return f:IsEventRegistered(ev) == true end
				return type(f._events) == "table" and f._events[ev] == true
			end
			soh:Show()
			check(hasEv(soh, "GLOBAL_MOUSE_DOWN") and hasEv(soh, "PLAYER_REGEN_DISABLED"),
				"CORE-006: sidebarOptionsHost uses GLOBAL_MOUSE_DOWN + PLAYER_REGEN_DISABLED")
			local origICL = _G.InCombatLockdown
			local kbState = nil
			local origEK = soh.EnableKeyboard
			soh.EnableKeyboard = function(self, v) kbState = v; if origEK then origEK(self, v) end end
			soh:GetScript("OnEvent")(soh, "PLAYER_REGEN_DISABLED")
			check(kbState == false, "CORE-006: PLAYER_REGEN_DISABLED disables keyboard capture before combat lockdown")
			_G.InCombatLockdown = function() return true end
			soh:Hide()
			check(soh._pendingKeyDisable == true and hasEv(soh, "PLAYER_REGEN_ENABLED"),
				"CORE-006: OnHide during combat sets _pendingKeyDisable and keeps PLAYER_REGEN_ENABLED registered")
			_G.InCombatLockdown = function() return false end
			soh:GetScript("OnEvent")(soh, "PLAYER_REGEN_ENABLED")
			check(not soh._pendingKeyDisable and not hasEv(soh, "PLAYER_REGEN_ENABLED"),
				"CORE-006: PLAYER_REGEN_ENABLED flushes _pendingKeyDisable and unregisters cleanly")
			soh.EnableKeyboard = origEK
			_G.InCombatLockdown = origICL
		end

		-- CORE-008: Centralized app.setApplyAHCut & app.setIncludeMail invalidate caches & sync checkboxes
		local deInvCalls, bloomInvCalls = 0, 0
		local origDEInv = ns.DisenchantHelper and ns.DisenchantHelper.Invalidate
		local origBMInv = ns.DashboardBloombergModel and ns.DashboardBloombergModel.InvalidateCache
		if ns.DisenchantHelper then
			ns.DisenchantHelper.Invalidate = function(...) deInvCalls = deInvCalls + 1; if origDEInv then return origDEInv(...) end end
		end
		if ns.DashboardBloombergModel then
			ns.DashboardBloombergModel.InvalidateCache = function(...) bloomInvCalls = bloomInvCalls + 1; if origBMInv then return origBMInv(...) end end
		end
		local prevCut = MerchantMasterDB.applyAHCut
		app.setApplyAHCut(not prevCut)
		check(MerchantMasterDB.applyAHCut == (not prevCut), "CORE-008: app.setApplyAHCut toggles DB flag")
		if ns.DisenchantHelper then check(deInvCalls >= 1, "CORE-008: app.setApplyAHCut invalidates DisenchantHelper") end
		if ns.DashboardBloombergModel then check(bloomInvCalls >= 1, "CORE-008: app.setApplyAHCut invalidates DashboardBloombergModel") end
		app.setApplyAHCut(prevCut)
		if ns.DisenchantHelper then ns.DisenchantHelper.Invalidate = origDEInv end
		if ns.DashboardBloombergModel then ns.DashboardBloombergModel.InvalidateCache = origBMInv end

		-- CORE-019: Detached shopModal refreshes via scheduleRefresh when panel is hidden without applyPanelLayout
		if ui.shopModal then
			local shopSyncCalls = 0
			local origEnsureSync = app.ensureShoppingListSynced
			app.ensureShoppingListSynced = function(...) shopSyncCalls = shopSyncCalls + 1; if origEnsureSync then return origEnsureSync(...) end end
			app.panel:Hide()
			ui.shopModal:Show()
			app.scheduleRefresh("bags")
			check(shopSyncCalls >= 1, "CORE-019: scheduleRefresh('bags') updates detached shopModal while panel is hidden")
			ui.shopModal:Hide()
			app.ensureShoppingListSynced = origEnsureSync
		end

		-- CORE-024: returnFromDeepAnalysis maps legacy analytics sub-tab keys to consolidated portfolio/invest tabs
		local savedTab24 = app.activeTab
		app._deepAnalysisReturn = { tab = "an_wealth", mode = "brief" }
		app.returnFromDeepAnalysis()
		eq(app.activeTab, "an_portfolio", "CORE-024: returnFromDeepAnalysis normalizes an_wealth -> an_portfolio")
		app._deepAnalysisReturn = { tab = "an_recipes" }
		app.returnFromDeepAnalysis()
		eq(app.activeTab, "an_invest", "CORE-024: returnFromDeepAnalysis normalizes an_recipes -> an_invest")
		app.setTab(savedTab24 or "dashboard")

		-- CORE-030: syncDashboardMode falls back to classic when brief provider is absent
		local origEnsureBrief = app.ensureDashboardBrief
		local savedBriefView = app.ui.dashBriefView
		local savedDashMode = MerchantMasterDB.dashboardMode
		app.ui.dashBriefView = nil
		app.ensureDashboardBrief = function() return nil end
		MerchantMasterDB.dashboardMode = "brief"
		local effMode = app.syncDashboardMode()
		eq(effMode, "classic", "CORE-030: syncDashboardMode falls back to classic when Brief is unavailable")
		app.ensureDashboardBrief = origEnsureBrief
		app.ui.dashBriefView = savedBriefView
		MerchantMasterDB.dashboardMode = savedDashMode
		app.syncDashboardMode()

		-- 14i: Phase-2 P1 Host Performance Regressions (CORE-039, CORE-040, CORE-041, CORE-043, CORE-047)
		do
			-- CORE-039: bagCounts() clean hit preserves app.char.boundBags reference; alts() memoizes + lazy ledger name maps; getRecipeStatsContext zero-alloc hit & in-place mutation detection
			if app.char then
				app.bagCountsDirty = false
				app.cachedBagCounts = app.cachedBagCounts or {}
				app.cachedBoundBags = app.cachedBoundBags or { ["Bound Relic"] = 1 }
				local boundRef = { ["Bound Relic"] = 1 }
				app.char.boundBags = boundRef
				app.getBagCountByID(2589)
				check(app.char.boundBags == boundRef, "CORE-039: clean bagCounts() hit does not re-copy app.char.boundBags")
			end

			local origLdb39 = _G.MerchantMasterLedgerDB
			local origChars39 = MerchantMasterDB.chars
			local curEcon39 = (app.char and app.char.economy) or "Normal-Horde"
			_G.MerchantMasterLedgerDB = {
				inventory = {
					[curEcon39 .. "-Forever-LazyBankAlt"] = {
						econ = curEcon39,
						faction = (app.char and app.char.faction) or "Horde",
						bags = { [2589] = 7 },
						bagsAt = 1700000000,
						bank = { [2589] = 3 },
						bankAt = 1700000000,
						mail = {},
						mailAt = 1700000000,
					},
				},
				inTransitMail = {},
			}
			app._altsCache = nil
			local alts1 = app.getAlts()
			local alts2 = app.getAlts()
			check(alts1 == alts2, "CORE-039: app.getAlts() memoizes and returns identical table on clean cache hit")
			local lazyAlt = nil
			for _, a in ipairs(alts1) do
				if a.name == "LazyBankAlt" then lazyAlt = a; break end
			end
			check(lazyAlt ~= nil and rawget(lazyAlt, "bags") == nil and rawget(lazyAlt, "bank") == nil,
				"CORE-039: ledger alt defers invIDMapToNames bags/bank maps lazily until accessed")
			if lazyAlt then
				local resolvedBags = lazyAlt.bags
				check(type(resolvedBags) == "table" and rawget(lazyAlt, "bags") == resolvedBags,
					"CORE-039: accessing lazy ledger alt .bags resolves and caches name map once")
			end
			_G.MerchantMasterLedgerDB.inventory[curEcon39 .. "-Forever-SecondLedgerAlt"] = {
				econ = curEcon39,
				faction = (app.char and app.char.faction) or "Horde",
				bags = { [2589] = 2 },
				bagsAt = 1700000001,
			}
			local alts3 = app.getAlts()
			check(alts3 ~= alts1 and #alts3 == #alts1 + 1,
				"CORE-039: app.getAlts() invalidates automatically when ledger inventory gains an alt")
			_G.MerchantMasterLedgerDB = origLdb39
			MerchantMasterDB.chars = origChars39
			app._altsCache = nil

			local savedOutliers39 = MerchantMasterDB.outlierPrices
			MerchantMasterDB.outlierPrices = { [999123] = 100 }
			app.recipeStatsContext = nil
			local ctx1 = app.getRecipeStatsContext()
			local ctx2 = app.getRecipeStatsContext()
			check(ctx1 == ctx2, "CORE-039: getRecipeStatsContext() returns identical cached snapshot when unchanged")
			MerchantMasterDB.outlierPrices[999123] = 200
			local ctx3 = app.getRecipeStatsContext()
			check(ctx3 ~= ctx1 and ctx1.outlierPrices[999123] == 100 and ctx3.outlierPrices[999123] == 200
				and ctx3.revision == ctx1.revision + 1 and ctx3.ownedCounts == ctx1.ownedCounts,
				"CORE-039: getRecipeStatsContext() detects in-place mutation, clones changed field, and reuses unchanged fields")
			MerchantMasterDB.outlierPrices = savedOutliers39
			app.recipeStatsContext = nil

			-- CORE-040: superListContext wires isBusyDeferringRefresh & isQuickLookRowHovered skips hidden scrollBoxes
			if app.superListProvider and app.superListProvider._hostCtx then
				check(type(app.superListProvider._hostCtx.isBusyDeferringRefresh) == "function",
					"CORE-040: superListContext exposes isBusyDeferringRefresh")
			end
			local hiddenVisits = 0
			local sbTest = ui.cratesTable and ui.cratesTable.scrollBox
			if sbTest and ui.cratesView then
				local origVis = sbTest.IsVisible
				local origFEF = sbTest.ForEachFrame
				sbTest.IsVisible = function() return false end
				sbTest.ForEachFrame = function(self, fn) hiddenVisits = hiddenVisits + 1; return origFEF(self, fn) end
				if app.superListProvider and app.superListProvider._hostCtx and app.superListProvider._hostCtx.isQuickLookRowHovered then
					app.superListProvider._hostCtx.isQuickLookRowHovered()
				end
				sbTest.IsVisible = origVis
				sbTest.ForEachFrame = origFEF
				eq(hiddenVisits, 0, "CORE-040: isQuickLookRowHovered skips hidden scrollBoxes")
			end

			-- CORE-041: refreshCurrencyUI gates hidden app.refresh(); syncDashboardMode orders SetMode before SetShown;
			-- AUCTION_HOUSE_SHOW merges timers & avoids duplicate MinimizedBar.Refresh; AUCTION_HOUSE_CLOSED deduplicates AHBuyEngine
			local origRef41 = app.refresh
			local refCalls41 = 0
			app.refresh = function() refCalls41 = refCalls41 + 1 end
			app.panel:Hide()
			app.refreshCurrencyUI(true)
			eq(refCalls41, 0, "CORE-041: refreshCurrencyUI skips app.refresh() while main panel is hidden")
			app.refresh = origRef41

			-- syncDashboardMode sets mode/range BEFORE SetShown(true)
			local orderLog41 = {}
			local savedBloom41 = app.ui.dashBloombergView
			local savedMode41 = MerchantMasterDB.dashboardMode
			local fakeShown41 = false
			app.ui.dashBloombergView = {
				IsShown = function() return fakeShown41 end,
				SetShown = function(_, v) fakeShown41 = (v == true); if v then orderLog41[#orderLog41 + 1] = "show" end end,
				SetMode = function() orderLog41[#orderLog41 + 1] = "mode" end,
				SetRange = function() orderLog41[#orderLog41 + 1] = "range" end,
				Layout = function() orderLog41[#orderLog41 + 1] = "layout" end,
			}
			MerchantMasterDB.dashboardMode = "bloomberg"
			app.syncDashboardMode()
			check(orderLog41[1] == "mode" and orderLog41[#orderLog41] == "show",
				"CORE-041: syncDashboardMode runs SetMode before SetShown(true)")
			app.ui.dashBloombergView = savedBloom41
			MerchantMasterDB.dashboardMode = savedMode41
			app.syncDashboardMode()

			-- AUCTION_HOUSE_SHOW single timer + gated hidden StockBook/ShopPanel/MinimizedBar & AUCTION_HOUSE_CLOSED single AHBuyEngine close
			if hostEvFrame and _G.C_Timer then
				local origAfter41 = _G.C_Timer.After
				local timers41 = {}
				_G.C_Timer.After = function(d, fn) timers41[#timers41 + 1] = { d = d, fn = fn } end
				local sbSyncCalls41, mbRefCalls41, shopBtnCalls41 = 0, 0, 0
				local origSbSync = app.stockBookProvider and app.stockBookProvider.SyncQuickRefresh
				if app.stockBookProvider then
					app.stockBookProvider.SyncQuickRefresh = function() sbSyncCalls41 = sbSyncCalls41 + 1 end
				end
				local origMbRef = ns.MinimizedBar and ns.MinimizedBar.Refresh
				if ns.MinimizedBar then
					ns.MinimizedBar.Refresh = function() mbRefCalls41 = mbRefCalls41 + 1 end
				end
				local origShopUpd = ui.shopPanel and ui.shopPanel.updateQuickRefreshButton
				if ui.shopPanel then
					ui.shopPanel.updateQuickRefreshButton = function() shopBtnCalls41 = shopBtnCalls41 + 1 end
				end
				local savedNoAuto41 = app.isAutoOpenAtAHDisabled and app.isAutoOpenAtAHDisabled() or false
				if app.setAutoOpenAtAHDisabled then app.setAutoOpenAtAHDisabled(true) end
				app.panel:Hide()
				if ui.shopModal then ui.shopModal:Hide() end
				app.activeTab = "dashboard"
				timers41 = {}
				hostEvFrame:GetScript("OnEvent")(hostEvFrame, "AUCTION_HOUSE_SHOW")
				local zeroTimers41 = 0
				for _, t41 in ipairs(timers41) do
					if t41.d == 0 then zeroTimers41 = zeroTimers41 + 1 end
				end
				eq(zeroTimers41, 1, "CORE-041: AUCTION_HOUSE_SHOW schedules a single merged C_Timer.After(0) callback")
				eq(sbSyncCalls41 + mbRefCalls41 + shopBtnCalls41, 0,
					"CORE-041: AUCTION_HOUSE_SHOW skips synchronous hidden StockBook/Shop/MinimizedBar work")
				for _, t41 in ipairs(timers41) do if t41.d == 0 and t41.fn then t41.fn() end end
				eq(sbSyncCalls41, 0, "CORE-041: AUCTION_HOUSE_SHOW skips hidden StockBook SyncQuickRefresh")
				eq(shopBtnCalls41, 0, "CORE-041: AUCTION_HOUSE_SHOW skips hidden ShopModal updateQuickRefreshButton")
				eq(mbRefCalls41, 0, "CORE-041: AUCTION_HOUSE_SHOW skips hidden MinimizedBar.Refresh")

				local buyEngCloseCalls = 0
				local origBuyTabClose = ns.AHBuyTab and ns.AHBuyTab.OnAuctionHouseClosed
				local origBuyEngClose = ns.AHBuyEngine and ns.AHBuyEngine.OnAuctionHouseClosed
				if ns.AHBuyTab and ns.AHBuyEngine then
					ns.AHBuyEngine.OnAuctionHouseClosed = function() buyEngCloseCalls = buyEngCloseCalls + 1 end
					ns.AHBuyTab.OnAuctionHouseClosed = function() ns.AHBuyEngine.OnAuctionHouseClosed() end
					hostEvFrame:GetScript("OnEvent")(hostEvFrame, "AUCTION_HOUSE_CLOSED")
					eq(buyEngCloseCalls, 1, "CORE-041: AUCTION_HOUSE_CLOSED invokes AHBuyEngine.OnAuctionHouseClosed exactly once")
					ns.AHBuyTab.OnAuctionHouseClosed = origBuyTabClose
					ns.AHBuyEngine.OnAuctionHouseClosed = origBuyEngClose
				end
				if app.setAutoOpenAtAHDisabled then app.setAutoOpenAtAHDisabled(savedNoAuto41) end
				if app.stockBookProvider then app.stockBookProvider.SyncQuickRefresh = origSbSync end
				if ns.MinimizedBar then ns.MinimizedBar.Refresh = origMbRef end
				if ui.shopPanel then ui.shopPanel.updateQuickRefreshButton = origShopUpd end
				_G.C_Timer.After = origAfter41
			end

			-- CORE-041: /mm gf top20 single-render guard & openRealmMarket single-refresh guard & openDeepAnalysis _openingDeepAnalysis guard
			if app.ensureGoblinFinanceView and _G.SlashCmdList and _G.SlashCmdList.MERCHANTMASTER then
				local gfv = app.ensureGoblinFinanceView()
				if gfv then
					app.panel:Hide()
					app.setTab("dashboard")
					local gfRenderViews = {}
					local origGfRender = gfv.Render
					gfv.Render = function(self, ...)
						gfRenderViews[#gfRenderViews + 1] = self._activeView or "?"
						return origGfRender(self, ...)
					end
					_G.SlashCmdList.MERCHANTMASTER("gf top20")
					gfv.Render = origGfRender
					eq(#gfRenderViews, 1, "CORE-041: /mm gf top20 from closed panel renders GoblinFinance exactly once")
					eq(gfRenderViews[1], "top20", "CORE-041: /mm gf top20 renders top20 directly without pre-rendering view1")
					app.panel:Hide()
				end
			end
			if app.ensureRealmMarketView then
				local rmv = app.ensureRealmMarketView()
				if rmv then
					app.panel:Hide()
					app.setTab("dashboard")
					local rmRefCount = 0
					local origRmRefresh = rmv.Refresh
					rmv.Refresh = function(self, ...)
						rmRefCount = rmRefCount + 1
						return origRmRefresh(self, ...)
					end
					app.panel:Show()
					app.setTab("realm_market")
					rmv.Refresh = origRmRefresh
					eq(rmRefCount, 1, "CORE-041: switching to realm_market refreshes RealmMarket view exactly once")
					app.panel:Hide()
				end
			end
			if ns.DeepAnalysis and app.openDeepAnalysis then
				local daRefreshBeforeShow = 0
				local daShowCalls = 0
				local origDaRef = ns.DeepAnalysis.Refresh
				local origDaShow = ns.DeepAnalysis.ShowTarget
				ns.DeepAnalysis.Refresh = function(...) daRefreshBeforeShow = daRefreshBeforeShow + 1; if origDaRef then return origDaRef(...) end end
				ns.DeepAnalysis.ShowTarget = function(...) daShowCalls = daShowCalls + 1; if origDaShow then return origDaShow(...) end end
				app.panel:Show()
				app.setTab("dashboard")
				daRefreshBeforeShow, daShowCalls = 0, 0
				app.openDeepAnalysis({ kind = "item", itemID = 2589 })
				ns.DeepAnalysis.Refresh = origDaRef
				ns.DeepAnalysis.ShowTarget = origDaShow
				eq(daRefreshBeforeShow, 0, "CORE-041: openDeepAnalysis suppresses redundant DeepAnalysis.Refresh during tab switch")
				eq(daShowCalls, 1, "CORE-041: openDeepAnalysis calls DeepAnalysis.ShowTarget once")
				app.panel:Hide()
			end

			-- CORE-043: PLAYER_ENTERING_WORLD gates 1.0s retry on dirty/placeholder/empty bags, shares bag snapshot with Inventory.ScanCurrentChar, and exports app.scanTradeSkillWindow
			check(type(app.scanTradeSkillWindow) == "function", "CORE-043: app.scanTradeSkillWindow exported for Professor")
			if hostEvFrame and _G.C_Timer then
				local origAfter43 = _G.C_Timer.After
				local timers43 = {}
				_G.C_Timer.After = function(d, fn) timers43[#timers43 + 1] = { d = d, fn = fn } end
				app.bagsDirty = false
				app.bagCountsDirty = false
				app._hasPlaceholderBagItems = false
				app.cachedBagCounts = { ["Linen Cloth"] = 4 }
				hostEvFrame:GetScript("OnEvent")(hostEvFrame, "PLAYER_ENTERING_WORLD", false, false)
				eq(#timers43, 0, "CORE-043: zone-change PLAYER_ENTERING_WORLD with clean non-empty bags schedules 0 bag scans")
				timers43 = {}
				app._hasPlaceholderBagItems = true
				hostEvFrame:GetScript("OnEvent")(hostEvFrame, "PLAYER_ENTERING_WORLD", false, false)
				check(#timers43 >= 1, "CORE-043: PLAYER_ENTERING_WORLD schedules bag resync when placeholder items exist")
				app._hasPlaceholderBagItems = false
				_G.C_Timer.After = origAfter43
			end
			if ns.Analytics and ns.Analytics.Inventory and hostEvFrame then
				local invScanArg = nil
				local origInvScan = ns.Analytics.Inventory.ScanCurrentChar
				ns.Analytics.Inventory.ScanCurrentChar = function(opts)
					invScanArg = opts
					return origInvScan(opts)
				end
				app._lastBagCountsByID = { [999991] = 99 }
				hostEvFrame:GetScript("OnEvent")(hostEvFrame, "BAG_UPDATE_DELAYED")
				ns.Analytics.Inventory.ScanCurrentChar = origInvScan
				check(type(invScanArg) == "table" and type(invScanArg.bags) == "table" and type(invScanArg.boundBags) == "table",
					"CORE-043: BAG_UPDATE_DELAYED passes pre-scanned bags/boundBags snapshot to Inventory.ScanCurrentChar")
				check(type(ns._lastBagScanSnapshot) == "table" and type(ns._lastBagScanSnapshot.bags) == "table",
					"CORE-043: bagCounts stamps ns._lastBagScanSnapshot")
			end
			if ns.MP and ns.MP.GetCharKey then
				local origCT = _G.C_TradeSkillUI
				local origGetLive = ns.GetLivePlayerProfessions
				local origRecColor = ns.MP.RecordLiveRecipeColor
				local colorCalls = 0
				local mpDB43 = ns.GetProfessorDB and ns.GetProfessorDB() or _G.MerchantProfessorDB
				local ck43 = ns.MP.GetCharKey()
				ns.GetLivePlayerProfessions = function() return { alchemy = 150 } end
				ns.MP.RecordLiveRecipeColor = function(spID, rank, diff)
					if spID == 998877 and rank == 150 and diff == "optimal" then colorCalls = colorCalls + 1; return true end
					return false
				end
				_G.C_TradeSkillUI = {
					GetBaseProfessionInfo = function() return { professionID = 171, professionName = "Alchemy", skillLevel = 150 } end,
					GetAllRecipeIDs = function() return { 998877 } end,
					GetRecipeInfo = function(id)
						if id == 998877 then return { learned = true, name = "Test Elixir 43", difficulty = "optimal" } end
					end,
				}
				local changed43 = app.scanTradeSkillWindow()
				check(changed43 == true and colorCalls == 1 and mpDB43 and mpDB43.knownSpells and mpDB43.knownSpells[ck43] and mpDB43.knownSpells[ck43][998877] == true,
					"CORE-043: app.scanTradeSkillWindow writes mpDB.knownSpells[ck] and calls MP.RecordLiveRecipeColor")
				if mpDB43 and mpDB43.knownSpells and mpDB43.knownSpells[ck43] then mpDB43.knownSpells[ck43][998877] = nil end
				if app.char and app.char.knownSpells then app.char.knownSpells[998877] = nil end
				_G.C_TradeSkillUI = origCT
				ns.GetLivePlayerProfessions = origGetLive
				ns.MP.RecordLiveRecipeColor = origRecColor
			end

			-- CORE-047: Classic Dashboard drops invisible 1x1 actBtn/whBtn; refreshForgedView skips O(rows*queue) getForgedQueuedCount(row) & computes banked KPI2 from bestFavor
			for _, r47 in ipairs(ui.dashCraftRows or {}) do
				check(r47.actBtn == nil and r47.whBtn == nil, "CORE-047: dashCraftRows drop invisible 1x1 actBtn/whBtn frames")
			end
			for _, r47 in ipairs(ui.dashOutlierRows or {}) do
				check(r47.actBtn == nil and r47.whBtn == nil, "CORE-047: dashOutlierRows drop invisible 1x1 actBtn/whBtn frames")
			end
			if app.refreshForgedView and ns.BuildForgedDeliveryRows then
				local perRowQueueCalls = 0
				local origGetFQ = app.getForgedQueuedCount
				local origBuildForged = ns.BuildForgedDeliveryRows
				app.getForgedQueuedCount = function(arg)
					if arg ~= nil then perRowQueueCalls = perRowQueueCalls + 1 end
					return origGetFQ(arg)
				end
				ns.BuildForgedDeliveryRows = function()
					return {
						rows = {
							{ crateID = 211365, name = "Crate A", shortName = "Crate A", queuedCount = 3, costPerRep = 100, bankedCostPerRep = 100, bankedNetCost = 5000, emptyPrice = 5100, netCost = 5000, rep = 50, source = "Banked Favor" },
							{ crateID = 211367, name = "Crate B", shortName = "Crate B", queuedCount = 0, costPerRep = 120, bankedCostPerRep = 120, bankedNetCost = 6000, emptyPrice = 6100, netCost = 6000, rep = 50, source = "Banked Favor" },
						},
						favorRequired = 15,
						forgedRefund = 100,
						favorCost = 0,
						favorCashback = 0,
						bestFavorCrate = { crateName = "Feeder Crate", costPerFavor = 400, favorCashbackPerFavor = 50, tokens = 10, reward = 500 },
						bestBanked = { crateName = "Crate A", bankedCostPerRep = 100, emptyPrice = 5100, bankedNetCost = 5000 },
						meta = { availableCount = 2 },
					}
				end
				app.refreshForgedView({ forgedMode = "banked" })
				eq(perRowQueueCalls, 0, "CORE-047: refreshForgedView uses BuildForgedDeliveryRows queuedCount without per-row getForgedQueuedCount scans")
				local kpi2Text = ui.forgedKpis and ui.forgedKpis[2] and ui.forgedKpis[2].subFs and ui.forgedKpis[2].subFs:GetText() or ""
				check(kpi2Text:find("Feeder Crate", 1, true) ~= nil and kpi2Text:find("15F", 1, true) ~= nil,
					"CORE-047: forgedKpi2 uses mode-independent bestFavor rate/cashback even in banked mode")
				app.getForgedQueuedCount = origGetFQ
				ns.BuildForgedDeliveryRows = origBuildForged
			end

			-- Phase 3 regressions: CORE-058, CORE-065, CORE-066
			do
				-- CORE-058: buildRecipeQuickLookRow normalizes VC/DC per-craft craftCost -> per-unit & resolveQuickLookRow preserves buyCaps/DE/StockBook profit
				local multiRec
				for _, r in ipairs(ns.RECIPES or {}) do
					if (tonumber(r.numMade) or 1) >= 2 and r.outputItemID and r.outputItemID > 0 and r.bop ~= true and r.isEnchant ~= true then
						multiRec = r
						break
					end
				end
				check(multiRec ~= nil, "CORE-058: found multi-yield recipe (numMade >= 2)")
				if multiRec then
					local made58 = tonumber(multiRec.numMade) or 2
					local rawBatch58 = made58 * 125
					local caps58 = { [2447] = { maxBuyUnit = 90, source = "vendor_crafter" } }
					local rawVc = {
						recipe = multiRec,
						spellID = multiRec.spellID,
						outputItemID = multiRec.outputItemID,
						prof = multiRec.prof,
						name = multiRec.name,
						numMade = made58,
						craftCost = rawBatch58,
						avgVendor = rawBatch58 + 500,
						avgProfit = 500,
						moat = { score = 100, profitableCrafts = 10 },
						reagentBuyCaps = caps58,
					}
					check(ns.IsPerCraftCostRow(rawVc) == true, "CORE-058: IsPerCraftCostRow detects raw VC row")
					eq(ns.ResolveRecipeBatchCraftCost(rawVc, made58), rawBatch58, "CORE-058: ResolveRecipeBatchCraftCost keeps raw VC batch cost without re-multiplying")
					local qlVc = app.buildRecipeQuickLookRow(rawVc)
					check(qlVc ~= nil and qlVc ~= rawVc, "CORE-058: buildRecipeQuickLookRow normalizes VC row into fresh copy")
					eq(qlVc.craftCost, 125, "CORE-058: buildRecipeQuickLookRow divides per-craft VC craftCost by numMade")
					eq(qlVc.batchCraftCost, rawBatch58, "CORE-058: buildRecipeQuickLookRow records exact batchCraftCost")
					check(qlVc._craftCostBasis == "per_unit" and qlVc.craftCostIsPerCraft == false,
						"CORE-058: normalized VC row stamps _craftCostBasis='per_unit' and craftCostIsPerCraft=false")
					check(ns.IsPerCraftCostRow(qlVc) == false, "CORE-058: IsPerCraftCostRow returns false on normalized VC QuickLook row")
					eq(ns.ResolveRecipeBatchCraftCost(qlVc, made58), rawBatch58, "CORE-058: ResolveRecipeBatchCraftCost returns exact batch cost on normalized VC row (no double division)")
					check(qlVc.reagentBuyCaps == caps58, "CORE-058: normalized VC row preserves reagentBuyCaps")
					eq(rawVc.craftCost, rawBatch58, "CORE-058: raw VC row stays unmutated")

					-- resolveQuickLookRow on vendor_crafter, disenchant_crafter, stock_book preserves buyCaps, DE fields, Stock Book profit without mutating RecipeStats cache
					local origTab58 = app.activeTab
					local statsCached = ns.RecipeStats and ns.RecipeStats.Get and ns.RecipeStats.Get(multiRec, app.getRecipeStatsContext())
					app.activeTab = "disenchant_crafter"
					local dcPrev = {
						recipe = multiRec,
						spellID = multiRec.spellID,
						outputItemID = multiRec.outputItemID,
						prof = multiRec.prof,
						deEligible = true,
						minDE = 400,
						avgDE = 650,
						deSummary = "Strange Dust",
						reagentBuyCaps = caps58,
					}
					local dcRes = app.resolveQuickLookRow("recipe", dcPrev)
					check(dcRes and dcRes.deEligible == true and dcRes.minDE == 400 and dcRes.avgDE == 650 and dcRes.reagentBuyCaps == caps58,
						"CORE-058: resolveQuickLookRow preserves DE summary fields and reagentBuyCaps on disenchant_crafter fallback")
					check(statsCached == nil or (statsCached.reagentBuyCaps == nil and statsCached.deEligible == nil),
						"CORE-058: resolveQuickLookRow fallback does not mutate RecipeStats cached row")

					app.activeTab = "stock_book"
					local sbPrev = app.buildRecipeQuickLookRow({
						recipe = multiRec,
						itemID = multiRec.outputItemID,
						outputItemID = multiRec.outputItemID,
						spellID = multiRec.spellID,
						prof = multiRec.prof,
						numMade = made58,
						craftCost = 110,
						profit = 777,
						unitAH = 950,
					})
					check(sbPrev and sbPrev._stockBook == true and sbPrev.profit == 777,
						"CORE-058: Stock Book QuickLook row stamps _stockBook and preserves deposit-adjusted profit")
					local sbRes = app.resolveQuickLookRow("recipe", sbPrev)
					check(sbRes and sbRes.profit == 777,
						"CORE-058: resolveQuickLookRow preserves Stock Book deposit-adjusted profit across refresh")
					app.activeTab = origTab58
				end

				-- CORE-065: Buy-Cap Thermometer Gauge 90% safe/tight split, exact-cap pin == _capPx, clamped over-cap margin
				local of65 = app.orderFlow
				if of65 and cbModal and cbModal.Render then
					if of65.Reset then of65.Reset() end
					if of65.LoadFromShoppingRows then
						of65.LoadFromShoppingRows({
							{
								itemID = 2447, name = "Peacebloom", qty = 5, unitPrice = 900, lineCost = 4500, mode = "Buy AH",
								buyCap = { maxBuyUnit = 1000, breakEvenUnit = 1100, source = "vendor_crafter" },
							},
						}, { sourceTab = "vendor_crafter" })
					end
					local st65 = of65.GetState and of65.GetState()
					local ahIt = st65 and st65.stages and st65.stages.ah and st65.stages.ah.items and st65.stages.ah.items[1]
					if ahIt then
						ahIt.maxBuyUnit = 1000
						ahIt.liveUnit = 1000
						ahIt.buyCapMarginCopper = 0
						ahIt.overBuyCap = false
						cbModal:Show()
						cbModal.Render()
						local cg = cbModal.capGauge
						eq(cg._zoneEndPx, cg._capPx, "CORE-065: safe+tight terminate flush at _capPx")
						eq(cg._livePx, cg._capPx, "CORE-065: exact-cap liveUnit==maxBuyUnit pins directly on _capPx (never 1px in red)")
						check(cg._wSafe == math.floor(cg._capInner * 0.90),
							"CORE-065: safe-to-tight split sits at 90% of capInner (" .. tostring(cg._wSafe) .. " vs " .. tostring(math.floor(cg._capInner * 0.90)) .. ")")
						-- overBuyCap=true with positive margin clamps overage to 0 (no negative overage)
						ahIt.overBuyCap = true
						ahIt.buyCapMarginCopper = 50
						cbModal.Render()
						local rightTxt = (cbModal.capRightFs and cbModal.capRightFs:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
						check(rightTxt:find("STOP +0c over", 1, true) ~= nil,
							"CORE-065: overBuyCap=true with non-negative margin clamps overage to 0c, got " .. tostring(rightTxt))
						if of65.Reset then of65.Reset() end
						cbModal:Hide()
					end
				end

				-- CORE-066: statusScanBar fraction clamp + stepScanShuttle dt guard + walletMeterFill 0-rep hide & real track width
				local sbar66 = ui.statusScanBar
				if sbar66 and sbar66.LayoutFill then
					local prevIndet, prevFrac, prevPhase, prevPos = sbar66.indeterminate, sbar66.fraction, sbar66.shuttlePhase, sbar66.shuttlePos
					sbar66.indeterminate = false
					sbar66.fraction = 3.5
					sbar66:LayoutFill()
					check(sbar66.fillWidth == sbar66.trackWidth, "CORE-066: statusScanBar clamps fraction > 1 to trackWidth")
					sbar66.fraction = 0 / 0
					sbar66:LayoutFill()
					check(sbar66.fillWidth == 2, "CORE-066: statusScanBar clamps NaN fraction safely to min 2px")
					sbar66.indeterminate = true
					sbar66.shuttlePhase = 0.25
					sbar66.shuttlePos = 0.15625
					app.stepScanShuttle(0 / 0)
					app.stepScanShuttle(-0.5)
					app.stepScanShuttle(math.huge)
					check(sbar66.shuttlePhase == 0.25 and sbar66.shuttlePos == 0.15625,
						"CORE-066: stepScanShuttle ignores NaN, negative, and infinite dt")
					sbar66.indeterminate, sbar66.fraction, sbar66.shuttlePhase, sbar66.shuttlePos = prevIndet, prevFrac, prevPhase, prevPos
				end
				if ui.walletMeterFill and ui.walletMeterTrack then
					local origPB = ui.walletProgressBar
					local origRepFn = ns.GetMerchantReputation
					local origTrackW = ui.walletMeterTrack.GetWidth
					ui.walletProgressBar = nil
					ui.walletMeterTrack.GetWidth = function() return 100 end
					ns.GetMerchantReputation = function()
						return { factionName = "Durotar Supply & Logistics", standing = 4, standingName = "Neutral", inTierCurrent = 0, inTierMax = 3000, totalFromNeutral = 0 }
					end
					app.panel:Show()
					app.refresh()
					eq(ui.walletMeterFill:GetWidth(), 0, "CORE-066: walletMeterFill width is 0 at 0/3,000 rep")
					check(not ui.walletMeterFill:IsShown(), "CORE-066: walletMeterFill hides at 0/3,000 rep")
					ns.GetMerchantReputation = function()
						return { factionName = "Durotar Supply & Logistics", standing = 4, standingName = "Neutral", inTierCurrent = 1500, inTierMax = 3000, totalFromNeutral = 1500 }
					end
					app.refresh()
					eq(ui.walletMeterFill:GetWidth(), 50, "CORE-066: walletMeterFill uses actual 100px track width (50px at 50%), not forced 120px min")
					check(ui.walletMeterFill:IsShown(), "CORE-066: walletMeterFill shows when curTier > 0")
					ui.walletProgressBar = origPB
					ns.GetMerchantReputation = origRepFn
					ui.walletMeterTrack.GetWidth = origTrackW
				end

				-- CORE-076..079 Phase 5 Host/OrderFlow UI & UX polish regressions
				do
					local prevSkin76 = ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
					if ns.Theme.SetSkin then ns.Theme.SetSkin("standard") end
					if ui._paintTopRightControls then ui._paintTopRightControls() end
					if ui.topTaskListBtn and ui.topTaskListBtn.iconTex and ui.topTaskListBtn.iconTex._vertexColor then
						local vc = ui.topTaskListBtn.iconTex._vertexColor
						check(vc[1] == 1 and vc[2] == 1 and vc[3] == 1, "CORE-076: taskBtn.iconTex vertex color is white {1,1,1,1}")
					end
					if ui.topDisenchantBtn and ui.topDisenchantBtn.iconTex and ui.topDisenchantBtn.iconTex._vertexColor then
						local vc = ui.topDisenchantBtn.iconTex._vertexColor
						check(vc[1] == 1 and vc[2] == 1 and vc[3] == 1, "CORE-076: deBtn.iconTex vertex color is white {1,1,1,1}")
					end
					if app.buildSuperListContext then
						local slHost = app.buildSuperListContext().host
						if slHost and slHost.applyRowHighlight then
							local testRow = CreateFrame("Button", nil, app.panel)
							slHost.applyRowHighlight(testRow, { softSep = true })
							check(testRow._mmSoftSep == true and testRow.sep ~= nil and testRow.hl ~= nil,
								"CORE-076: applyRowHighlight({ softSep = true }) marks _mmSoftSep and builds sep + hl")
							local sepCol = testRow.sep._color
							local palSep = ns.Theme.PALETTE and ns.Theme.PALETTE.separator
							if sepCol and palSep then
								local expA = (palSep[4] or 0.45) * 0.45
								check(math.abs((sepCol[4] or 0) - expA) < 0.001,
									"CORE-076: softSep paints r.sep at 0.45x separator alpha")
							end
						end
					end
					check(ui.opacityControl ~= nil and ui.opacityControl._opts and type(ui.opacityControl._opts.onChange) == "function",
						"CORE-076: CreateOpacityControl wires onChange callback for MinimizedBar drawer alpha")
					if ui.winChrome and ui.winChrome.outerShadow then
						local sh = ui.winChrome.outerShadow
						local shShown = function()
							if sh.IsShown then return sh:IsShown() end
							return sh.pieces and sh.pieces[1] and sh.pieces[1]:IsShown() or false
						end
						local prevMin = app._minimized
						app._minimized = true
						app.applyPanelLayout()
						check(shShown() == false, "CORE-076: outerShadow hides when panel is minimized")
						app._minimized = false
						app.applyPanelLayout()
						check(shShown() == true, "CORE-076: outerShadow restores when panel is un-minimized")
						app._minimized = prevMin
					end
					if ns.Theme.SetSkin then ns.Theme.SetSkin(prevSkin76) end

					local prevUnlock77 = MerchantMasterDB.unlockFilter
					local prevKnown77 = MerchantMasterDB.knownRecipesOnly
					MerchantMasterDB.unlockFilter = "mine_profs"
					MerchantMasterDB.knownRecipesOnly = false
					app.panel:Show()
					app.refresh()
					eq(ui.unlockBtn:GetText(), "Show: My Profs (Potential)",
						"CORE-077: legacy unlockFilter='mine_profs' normalizes to 'Show: My Profs (Potential)' on unlockBtn")
					check(ui.scopeSeg == nil, "CORE-077: removed scopeSeg leaves unlockBtn filtering intact")
					MerchantMasterDB.unlockFilter = prevUnlock77
					MerchantMasterDB.knownRecipesOnly = prevKnown77

					local prevRawShop = app.rawUnifiedShoppingRows
					local prevDashMode78 = MerchantMasterDB.dashboardMode
					MerchantMasterDB.dashboardMode = "classic"
					local vendorItemID
					for vid in pairs(ns.VENDOR_REAGENTS or {}) do vendorItemID = vid; break end
					app.rawUnifiedShoppingRows = {
						{ itemID = 90001, name = "Main Goal", qty = 1, isMainRow = true },
						{ itemID = 90002, name = "Crafted Sub", qty = 2, makeMyself = true, lineCost = 500 },
						{ itemID = 90003, name = "Owned Leaf", qty = 0, rawQty = 3, lineCost = 0 },
						{ itemID = 90004, name = "Sub AH Leaf", qty = 4, isSubRow = true, lineCost = 400 },
						{ itemID = vendorItemID or 90005, name = "Vendor Flux", qty = 2, isSubRow = true, lineCost = 200 },
					}
					app.syncDashboardBasketCard()
					local shownNames78 = {}
					local vendorPillSeen = false
					for _, br in ipairs(ui.dashBasketRows or {}) do
						if br:IsShown() and br.rowData then
							shownNames78[br.rowData.name] = true
							if br.rowData.name == "Vendor Flux" and br.rowData.isVendor == true then
								vendorPillSeen = true
							end
						end
					end
					check(shownNames78["Sub AH Leaf"] == true and not shownNames78["Crafted Sub"] and not shownNames78["Owned Leaf"],
						"CORE-078: syncDashboardBasketCard includes isSubRow AH leaves and excludes makeMyself / qty==0")
					if vendorItemID then
						check(vendorPillSeen == true, "CORE-078: syncDashboardBasketCard detects vendor items via ns.VENDOR_REAGENTS")
					end
					app.rawUnifiedShoppingRows = prevRawShop
					MerchantMasterDB.dashboardMode = prevDashMode78

					for _, col in ipairs((ui.favorPlanTable and ui.favorPlanTable.columns) or {}) do
						if col.minWidth then
							check(col.minWidth <= col.width, "CORE-079: FAVOR_PLAN_COLS '" .. tostring(col.key) .. "' minWidth <= width")
						end
					end
					for _, col in ipairs((ui.repPlanTable and ui.repPlanTable.columns) or {}) do
						if col.minWidth then
							check(col.minWidth <= col.width, "CORE-079: REP_PLAN_COLS '" .. tostring(col.key) .. "' minWidth <= width")
						end
					end
					if ui.optSlashFs and ui.optSlashRightFs then
						check((ui.optSlashFs:GetWidth() or 0) <= 300 and (ui.optSlashRightFs:GetWidth() or 0) <= 300,
							"CORE-079: Blizzard Settings slash columns fit <= 625px canvas")
					end

					local of79 = ns.MarketScan and ns.MarketScan.OrderFlow
					if of79 then
						if of79.Reset then of79.Reset() end
						local st79 = of79.GetState()
						st79.stages.craft.tasks = {
							{ key = "t1", name = "Ready Craft", neededCrafts = 2, completedCrafts = 0, remainingCrafts = 2, reagents = {} },
							{ key = "t2", name = "Blocked Craft", neededCrafts = 1, completedCrafts = 0, remainingCrafts = 1, reagents = { { itemID = 999991, name = "Unobtainium", qtyPerCraft = 5 } } },
						}
						local crStats79 = of79.GetStageStats("craft")
						eq(crStats79.ready, 1, "CORE-079: OrderFlow.GetStageStats('craft') returns ready=1 for 1 craftable task")

						st79.stages.ah.items = {}
						st79.stages.vendor.items = {}
						if st79.stages.sell then st79.stages.sell.items = {} end
						st79.stages.craft.tasks = {
							{ key = "t1", name = "Done Craft", neededCrafts = 1, completedCrafts = 1, remainingCrafts = 0, status = "done", reagents = {} },
						}
						st79.stages.collect.items = {
							{ itemID = 2770, name = "Copper Ore", needed = 5, collected = 0, remaining = 5, source = "alt", status = "alt_info" },
						}
						st79.activeStage = "craft"
						of79.SetActiveStage("craft")
						local stAfter79 = of79.GetState()
						check(of79.IsPipelineComplete() == true, "CORE-079: IsPipelineComplete() is true with only alt_info remaining")
						check(stAfter79.stageCompletePrompt and stAfter79.stageCompletePrompt.action == "clear_queue",
							"CORE-079: stageCompletePrompt resolves to clear_queue when pipeline is complete despite alt_info row")

						local okBag79, errBag79 = of79.AddBagItemToSell(999992, nil, { requireInBags = true, classID = 19 })
						check(okBag79 == false and errBag79 == "not_in_bags",
							"CORE-079: AddBagItemToSell rejects missing item when requireInBags=true")
						if of79.Reset then of79.Reset() end
					end
				end
			end
		end
		app.panel:Hide()
	end
end

print("PASS: test_ui_host_mail_polish (" .. n .. " assertions)")
