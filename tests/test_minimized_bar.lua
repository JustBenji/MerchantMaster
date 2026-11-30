-- Verification suite for Dual Minimized HUD (Concept 3 Strip 760x44 + Concept 5 Pill 450x46 + Drawer),
-- Console Appearance HUD Style picker, and Shopping Cart Scoped Quick Refresh button.

local S = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local ns, frames, hostEnv = dofile(S .. "host_fixture.lua")

local n = 0
local function check(ok, msg)
	n = n + 1
	if not ok then
		error("FAIL [" .. n .. "]: " .. tostring(msg), 2)
	end
end

local app = ns.app
local ui = app.ui
local panel = app.panel
local MB = ns.MinimizedBar
local Theme = ns.Theme

check(MB ~= nil, "ns.MinimizedBar module loaded via MerchantMaster.toc")
check(type(app.getMinimizedStyle) == "function" and type(app.setMinimizedStyle) == "function",
	"app.getMinimizedStyle and app.setMinimizedStyle exposed")
check(type(app.collectCartQuickRefreshItems) == "function" and type(app.refreshCartQuickPrices) == "function",
	"app.collectCartQuickRefreshItems and app.refreshCartQuickPrices exposed")

local function stripColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function readTooltipLines()
	local lines = {}
	local gt = _G.GameTooltip
	if not gt then return lines end
	if type(gt._lines) == "table" then
		for _, entry in ipairs(gt._lines) do
			if type(entry) == "table" then
				lines[#lines + 1] = tostring(entry.text or entry.left or entry[1] or "")
				if entry.right or entry[2] then
					lines[#lines + 1] = tostring(entry.right or entry[2] or "")
				end
			else
				lines[#lines + 1] = tostring(entry)
			end
		end
	end
	return lines
end

local function tooltipContains(needle)
	for _, ln in ipairs(readTooltipLines()) do
		if stripColors(ln):find(needle, 1, true) then return true end
	end
	return false
end

local function fireEvent(ev, ...)
	for _, f in ipairs(frames) do
		if f._events and f._events[ev] and f._scripts and f._scripts.OnEvent then
			f._scripts.OnEvent(f, ev, ...)
		end
	end
end

-- Wrap GameTooltip AddLine / AddDoubleLine so tooltip text assertions are deterministic
do
	local gt = _G.GameTooltip
	if gt and not gt._mmMinBarTipTracked then
		gt._mmMinBarTipTracked = true
		local origSetOwner = gt.SetOwner
		local origAddLine = gt.AddLine
		local origAddDouble = gt.AddDoubleLine
		function gt:SetOwner(...)
			self._lines = {}
			if origSetOwner then return origSetOwner(self, ...) end
		end
		function gt:AddLine(txt, ...)
			self._lines = self._lines or {}
			self._lines[#self._lines + 1] = { left = txt }
			if origAddLine then return origAddLine(self, txt, ...) end
		end
		function gt:AddDoubleLine(l, r, ...)
			self._lines = self._lines or {}
			self._lines[#self._lines + 1] = { left = l, right = r }
			if origAddDouble then return origAddDouble(self, l, r, ...) end
		end
	end
end

-- Seed realistic wealth series, orderFlow badge count, & cart data
local origBuildWealth = ns.DashboardBrief and ns.DashboardBrief.BuildWealthChartSeries
local origSalesSum = ns.DashboardBrief and ns.DashboardBrief.ComputeAHSalesSummary
local origTaskBadgeFn = app.orderFlow and app.orderFlow.GetTaskListBadgeCount
if app.orderFlow then
	app.orderFlow.GetTaskListBadgeCount = function() return 3 end
end
if ns.DashboardBrief then
	ns.DashboardBrief.BuildWealthChartSeries = function()
		local pts = {}
		for i = 1, 24 do
			pts[i] = { label = string.format("%02d:00", i - 1), value = 6009180 + i * 76125 }
		end
		return {
			mode = "hourly",
			points = pts,
			latestTotal = 7836180, -- 783g 61s 80c
			change24h = 1827000,   -- +182g 70s (+30.4%)
		}
	end
	ns.DashboardBrief.ComputeAHSalesSummary = function()
		return { todayProfit = 166100, todaySalesCount = 4 }
	end
end

---------------------------------------------------------------------------------------------------
-- 1. Style Persistence & Default ("strip")
---------------------------------------------------------------------------------------------------
MerchantMasterDB.minimizedStyle = nil
check(app.getMinimizedStyle() == "strip", "Default minimizedStyle resolves to 'strip'")
check(app.setMinimizedStyle("invalid_key") == "strip" and MerchantMasterDB.minimizedStyle == "strip",
	"Invalid minimizedStyle normalizes cleanly to 'strip'")
check(app.setMinimizedStyle("pill") == "pill" and MerchantMasterDB.minimizedStyle == "pill",
	"setMinimizedStyle('pill') persists to MerchantMasterDB.minimizedStyle")
check(app.setMinimizedStyle("strip") == "strip" and MerchantMasterDB.minimizedStyle == "strip",
	"setMinimizedStyle('strip') persists to MerchantMasterDB.minimizedStyle")

---------------------------------------------------------------------------------------------------
-- 2. Concept 3 ("strip" 760x44): Layout, Telemetry, Sparkline, Tools & Restore
---------------------------------------------------------------------------------------------------
MerchantMasterDB.window = MerchantMasterDB.window or {}
MerchantMasterDB.window.width = 1680
MerchantMasterDB.window.height = 820
panel:SetSize(1680, 820)
panel:Show()
app.setTab("dashboard")
app.ui._basketSummary = { count = 2, spend = 45000, unpriced = 0 }
app.ui.topTaskListBtn._badgeCount = 3
app.ui._statusSyncStr = "AH 44m"

app.setMinimized(true)
check(app._minimized == true and panel._mmMinimized == true, "setMinimized(true) sets app._minimized and panel._mmMinimized")
check(not ui.sidebar:IsShown() and not ui.rightPane:IsShown() and not ui.mainArea:IsShown() and not ui.toolbar:IsShown(),
	"setMinimized(true) hides legacy full-window sidebar, rightPane, mainArea, and toolbar")
check(not ui.skinHeader or not ui.skinHeader:IsShown(), "setMinimized(true) hides legacy skinHeader")
check(math.floor((panel:GetWidth() or 0) + 0.5) == 760 and math.floor((panel:GetHeight() or 0) + 0.5) == 44,
	"Concept 3 strip resizes panel to 760x44, got " .. tostring(panel:GetWidth()) .. "x" .. tostring(panel:GetHeight()))
check(MerchantMasterDB.window.width == 1680 and MerchantMasterDB.window.height == 820,
	"Minimizing preserves saved full-window width=1680 and height=820 without corruption")
check(app._savedPreMinWidth == 1680 and app._savedPreMinHeight == 820,
	"app._savedPreMinWidth and app._savedPreMinHeight captured accurately")

local st = MB.GetState()
check(st.root and st.root:IsShown(), "MinimizedBar root frame shown")
check(st.strip and st.strip:IsShown() and st.pill and not st.pill:IsShown(),
	"Strip view shown and Pill view hidden when style='strip'")
check(stripColors(st.strip.wealthFs:GetText()):find("783", 1, true) ~= nil,
	"Strip Total Wealth formats 783g 61s 80c, got: " .. stripColors(st.strip.wealthFs:GetText()))
check(stripColors(st.strip.deltaFs:GetText()):find("+30.4%", 1, true) ~= nil,
	"Strip 24h delta displays +30.4%, got: " .. stripColors(st.strip.deltaFs:GetText()))
local visibleSparkSegs = 0
for _, seg in ipairs(st.strip.sparkHost.segments or {}) do
	if seg:IsShown() then visibleSparkSegs = visibleSparkSegs + 1 end
end
check(visibleSparkSegs >= 10 and st.strip.sparkHost.endDot:IsShown(),
	"Strip 24h inline sparkline renders line segments (" .. visibleSparkSegs .. ") and endpoint dot")
check(st.strip.taskBadge:IsShown() and st.strip.taskBadge.fs:GetText() == "3",
	"Strip Mail/Tasks badge shows live count 3")
check(st.strip.cartBtn.cntPill.fs:GetText() == "2", "Strip Cart pill shows live item count 2")
check(st.strip.ahBox.fs:GetText() == "AH 44m", "Strip AH status shows AH 44m")

-- Wealth hover tooltip shows 24h breakdown and right-click style hint
st.strip.wealthBox:GetScript("OnEnter")(st.strip.wealthBox)
check(tooltipContains("24h Gain") and tooltipContains("Right-click header to switch Strip / Pill"),
	"Strip wealth hover tooltip shows 24h breakdown and right-click switch hint")
st.strip.wealthBox:GetScript("OnLeave")(st.strip.wealthBox)

-- Clicking Strip Cart pill toggles Shopping Cart modal
local wasShopShown = ui.shopModal:IsShown()
st.strip.cartBtn:Click("LeftButton")
check(ui.shopModal:IsShown() ~= wasShopShown, "Clicking Strip Cart pill toggles Shopping Cart")
ui.shopModal:Hide()
-- Re-seed basket summary & task badge (opening empty shopModal recalculated count=0)
app.ui._basketSummary = { count = 2, spend = 45000, unpriced = 0 }
app.ui.topTaskListBtn._badgeCount = 3
MB.Refresh()

-- Active currency display mode changes update MinimizedBar formatting immediately
app.applyPriceDisplayMode("full_fixed")
check(stripColors(st.strip.wealthFs:GetText()):find("783g", 1, true) ~= nil
	and stripColors(st.strip.wealthFs:GetText()):find("80c", 1, true) ~= nil,
	"MinimizedBar respects full_fixed currency display mode, got: " .. stripColors(st.strip.wealthFs:GetText()))
app.applyPriceDisplayMode("compact")
app.ui._basketSummary = { count = 2, spend = 45000, unpriced = 0 }
app.ui.topTaskListBtn._badgeCount = 3

---------------------------------------------------------------------------------------------------
-- 3. Live Switch Strip <-> Pill & Concept 5 (450x46 + Pop-Down Drawer)
---------------------------------------------------------------------------------------------------
-- Right-click on root header toggles Strip -> Pill immediately while minimized!
st.root:GetScript("OnMouseUp")(st.root, "RightButton")
check(app.getMinimizedStyle() == "pill", "Right-clicking minimized header toggles style Strip -> Pill")
check(app._minimized == true and math.floor((panel:GetWidth() or 0) + 0.5) == 450
	and math.floor((panel:GetHeight() or 0) + 0.5) == 46,
	"Live switch to Pill resizes panel immediately to 450x46, got " .. tostring(panel:GetWidth()) .. "x" .. tostring(panel:GetHeight()))
check(st.pill:IsShown() and not st.strip:IsShown(), "Pill view shown and Strip view hidden")
check(stripColors(st.pill.pctFs:GetText()) == "+30.4%", "Pill shows 24h +30.4% badge")
check(st.pill.cartBtn.cntPill.fs:GetText() == "2", "Pill shows compact Cart count 2")
check(st.pill.toolsBtn.badge:IsShown() and st.pill.toolsBtn.badge.fs:GetText() == "3",
	"Pill Tools button shows live task badge 3")
check(not MB.IsDrawerShown(), "Drawer starts closed in resting Pill state")

-- Open Pop-Down Drawer (normal downward anchor when panel has room below)
panel.GetBottom = function() return 600 end
st.pill.toolsBtn:Click("LeftButton")
check(MB.IsDrawerShown() == true, "Clicking Tools opens Pop-Down Tool Drawer")
check(st.drawer._flippedUp == false, "Drawer anchors below pill when sufficient screen bottom clearance exists")
check(st.drawer.metrics.wealth.labelFs:GetText() == "TOTAL WEALTH", "Drawer column 1 labeled TOTAL WEALTH")
check(st.drawer.metrics.gain24h.labelFs:GetText() == "24H GAIN",
	"Drawer column 2 explicitly labeled 24H GAIN (NOT All-Time Gain!)")
check(st.drawer.metrics.sessionPnL.labelFs:GetText() == "SESSION P&L", "Drawer column 3 labeled SESSION P&L")
check(stripColors(st.drawer.metrics.gain24h.valueFs:GetText()):find("+182", 1, true) ~= nil,
	"Drawer 24H GAIN shows +182g 70s")
check(stripColors(st.drawer.metrics.sessionPnL.valueFs:GetText()):find("+16", 1, true) ~= nil,
	"Drawer SESSION P&L shows today's profit +16g 61s")
check(st.drawer.deBtn:IsShown() and st.drawer.buyerBtn:IsShown() and st.drawer.taskBtn:IsShown()
	and st.drawer.sniperBtn:IsShown() and st.drawer.quickRefreshCartBtn:IsShown(),
	"Drawer exposes Disenchant Helper, Send to Buyer, Mail/Tasks, Gap Sniper, and Quick Refresh Cart")
check(st.drawer.taskBtn.fs:GetText() == "Mail/Tasks (3)", "Drawer Mail/Tasks label reflects count (3)")

-- Dismiss via Esc key
st.drawer:GetScript("OnKeyDown")(st.drawer, "ESCAPE")
check(not MB.IsDrawerShown(), "Pressing ESC dismisses Pop-Down Tool Drawer")

-- Re-open near screen bottom -> auto-flips upward!
panel.GetBottom = function() return 90 end
st.pill.toolsBtn:Click("LeftButton")
check(MB.IsDrawerShown() == true and st.drawer._flippedUp == true,
	"Drawer automatically flips upward when Pill is near screen bottom")

-- Dismiss via GLOBAL_MOUSE_DOWN outside click
st.drawer.IsMouseOver = function() return false end
st.pill.toolsBtn.IsMouseOver = function() return false end
st.mouseWatcher:GetScript("OnEvent")(st.mouseWatcher, "GLOBAL_MOUSE_DOWN")
check(not MB.IsDrawerShown(), "Outside GLOBAL_MOUSE_DOWN dismisses Pop-Down Tool Drawer")

-- Switching to Gap Sniper from Drawer restores window and opens sniper_gap tab
st.pill.toolsBtn:Click("LeftButton")
check(MB.IsDrawerShown(), "Drawer re-opened for Gap Sniper action")
st.drawer.sniperBtn:Click("LeftButton")
check(not MB.IsDrawerShown() and not app._minimized and app.activeTab == "sniper_gap",
	"Drawer Gap Sniper closes drawer, restores window, and switches to sniper_gap")

-- Re-minimize to Pill, test dragging saves separate 'minimized' position without corrupting full size
app.setMinimized(true)
check(app._minimized and math.floor((panel:GetWidth() or 0) + 0.5) == 450, "Re-minimized in Pill mode")
panel.GetLeft = function() return 420 end
panel.GetTop = function() return 880 end
st.onMinDragStop()
check(ns.Window.HasSavedPosition("minimized"), "Dragging minimized bar persists separate 'minimized' position key")
check(MerchantMasterDB.window.width == 1680 and MerchantMasterDB.window.height == 820,
	"Dragging minimized bar never corrupts saved full-window width/height")

---------------------------------------------------------------------------------------------------
-- 4. All 6 Skins & Dark/Light Mode Parity while Minimized + Full Restore
---------------------------------------------------------------------------------------------------
local allSkins = { "goblin", "human", "night_elf", "orc", "undead", "standard" }
for _, sk in ipairs(allSkins) do
	app.applyUiSkin(sk)
	if sk == "standard" then
		Theme.SetMode("light")
		check(app._minimized and st.root:IsShown() and not ui.sidebar:IsShown() and not ui.rightPane:IsShown(),
			"Standard Light preserves minimized bar without legacy sidebar/rightPane")
		Theme.SetMode("dark")
		check(app._minimized and st.root:IsShown() and not ui.sidebar:IsShown() and not ui.rightPane:IsShown(),
			"Standard Dark preserves minimized bar without legacy sidebar/rightPane")
	else
		check(app._minimized and st.root:IsShown() and not ui.sidebar:IsShown() and not ui.rightPane:IsShown()
			and (not ui.skinHeader or not ui.skinHeader:IsShown()),
			sk .. " skin preserves minimized bar cleanly without legacy chrome")
	end
end

-- Opacity button in minimized bar anchors & toggles opacityControl
st.pill.opacityBtn:Click("LeftButton")
check(ui.opacityControl and ui.opacityControl:IsShown(), "Minimized bar opacity button opens opacity popover")
ui.opacityControl:Hide()

-- Restore button returns full saved 1680x820 window and hides MinimizedBar + Drawer
st.pill.toolsBtn:Click("LeftButton")
check(MB.IsDrawerShown(), "Drawer open before restore")
st.pill.restoreBtn:Click("LeftButton")
check(not app._minimized and not panel._mmMinimized and not st.root:IsShown() and not MB.IsDrawerShown(),
	"Restore button exits minimized mode, hides MinimizedBar, and closes Drawer")
check(math.floor((panel:GetWidth() or 0) + 0.5) == 1680 and math.floor((panel:GetHeight() or 0) + 0.5) == 820,
	"Restore button restores exact saved 1680x820 full window size, got " .. tostring(panel:GetWidth()) .. "x" .. tostring(panel:GetHeight()))
check(ui.sidebar:IsShown() and ui.rightPane:IsShown() and ui.mainArea:IsShown(),
	"Restore button re-shows full window sidebar, rightPane, and mainArea")

---------------------------------------------------------------------------------------------------
-- 5. Console Appearance UI Option (UI_Console.lua)
---------------------------------------------------------------------------------------------------
app.setTab("console_ui")
local uv = ns.UIConsole and ns.UIConsole._state and ns.UIConsole._state.uiView
check(uv ~= nil and uv.minStyleBtns ~= nil and uv.minStyleBtns.strip ~= nil and uv.minStyleBtns.pill ~= nil,
	"Console Appearance exposes Minimized HUD Style strip and pill buttons")
uv.minStyleBtns.strip:GetScript("OnEnter")(uv.minStyleBtns.strip)
check((uv.pMetaFs:GetText() or ""):find("Strip 760x44", 1, true) ~= nil,
	"Hovering Strip button previews Strip 760x44 in Live Preview meta")
uv.minStyleBtns.strip:GetScript("OnLeave")(uv.minStyleBtns.strip)
uv.minStyleBtns.strip:Click("LeftButton")
check(app.getMinimizedStyle() == "strip", "Clicking Strip button in Console Appearance saves 'strip'")
uv.minStyleBtns.pill:Click("LeftButton")
check(app.getMinimizedStyle() == "pill", "Clicking Pill button in Console Appearance saves 'pill'")
local _, _, _, _, resetY = uv.resetPosBtn:GetPoint(1)
check(resetY == -414, "Window Positions shifted cleanly down 52px to y=-414, got " .. tostring(resetY))
uv.minStyleBtns.strip:Click("LeftButton")

---------------------------------------------------------------------------------------------------
-- 6. Shopping Cart Scoped Quick Refresh (Icon-Only Button + Recursive Collector + AH States)
---------------------------------------------------------------------------------------------------
local sp = ui.shopPanel
check(sp ~= nil and sp.quickRefreshBtn ~= nil, "shopPanel.quickRefreshBtn mounted in shopModal.header")
check(sp.quickRefreshBtn:GetWidth() == 26 and sp.quickRefreshBtn:GetHeight() == 26,
	"quickRefreshBtn is 26x26")
check((sp.quickRefreshBtn:GetText() or "") == "", "quickRefreshBtn is strictly icon-only (no text label)")
check(sp.quickRefreshBtn.icon ~= nil and sp.quickRefreshBtn.icon:GetTexture() == Theme.ASSETS.icon_refresh,
	"quickRefreshBtn displays Theme.ASSETS.icon_refresh")

-- Seed a Cart row with output + direct reagent + craftable sub-reagent + fixed vendor-only vial (3371)
local origVendorReagents = ns.VENDOR_REAGENTS
local origRecipesByOutput = ns.RECIPES_BY_OUTPUT
ns.VENDOR_REAGENTS = setmetatable({ [993371] = 5 }, { __index = origVendorReagents })
ns.RECIPES_BY_OUTPUT = setmetatable({
	[990020] = {
		{ outputItemID = 990020, reagents = { { itemID = 990030, qty = 2 }, { itemID = 993371, qty = 1 } } },
	},
	[990030] = {
		{ outputItemID = 990030, reagents = { { itemID = 990040, qty = 3 } } },
	},
}, { __index = origRecipesByOutput })

app.rawUnifiedShoppingRows = {
	{ isMainRow = true, itemID = 990010, name = "Test Elixir", reagents = { { itemID = 990020, qty = 1 }, { itemID = 993371, qty = 1 } } },
	{ isSubRow = true, itemID = 990020, name = "Sub Oil" },
	{ isSubRow = true, itemID = 990010, name = "Dup Output" }, -- duplicate test
}
MerchantMasterDB.shoppingList = {
	{ itemID = 990050, demandList = { { itemID = 990060, qty = 4 }, { itemID = 993371, qty = 2 } } },
}

local collected = app.collectCartQuickRefreshItems()
local idSet = {}
for _, id in ipairs(collected) do
	check(not idSet[id], "collectCartQuickRefreshItems deduplicates ID " .. tostring(id))
	idSet[id] = true
end
check(idSet[990010] and idSet[990020] and idSet[990030] and idSet[990040] and idSet[990050] and idSet[990060],
	"collectCartQuickRefreshItems collects cart outputs, demandList materials, and recursive sub-craft reagents")
check(not idSet[993371], "collectCartQuickRefreshItems skips pure fixed vendor-only items")
check(#collected == 6, "Collected exact 6 unique non-vendor item IDs, got " .. tostring(#collected))

-- AH closed: button stays visible-but-dimmed with exact tooltip
_G.AuctionHouseFrame:Hide()
sp.updateQuickRefreshButton()
check(sp.quickRefreshBtn:IsShown() and sp.quickRefreshBtn:GetAlpha() < 0.9,
	"AH closed keeps Cart quickRefreshBtn visible-but-dimmed")
sp.quickRefreshBtn:GetScript("OnEnter")(sp.quickRefreshBtn)
check(tooltipContains("Open the Auction House to scan these 6 Cart items (including reagents)."),
	"AH closed tooltip shows exact item count guidance")
sp.quickRefreshBtn:GetScript("OnLeave")(sp.quickRefreshBtn)

-- AH open: full brightness + StartScopedQuickRefresh wiring + active scanning tooltip
_G.AuctionHouseFrame:Show()
local qrCalls = {}
local mockQRState = nil
local origStartQR = ns.MarketScan.StartScopedQuickRefresh
local origGetQR = ns.MarketScan.GetQuickRefreshState
ns.MarketScan.StartScopedQuickRefresh = function(ids, opts)
	qrCalls[#qrCalls + 1] = { ids = ids, opts = opts }
	mockQRState = { active = true, scopeKey = opts.scopeKey, done = 2, total = #ids, label = opts.label }
	return true
end
ns.MarketScan.GetQuickRefreshState = function(scopeKey)
	if mockQRState and mockQRState.scopeKey == scopeKey then return mockQRState end
	return nil
end

sp.updateQuickRefreshButton()
check(sp.quickRefreshBtn:IsShown() and sp.quickRefreshBtn:GetAlpha() == 1,
	"AH open shows full-brightness Cart quickRefreshBtn")
sp.quickRefreshBtn:GetScript("OnEnter")(sp.quickRefreshBtn)
check(tooltipContains("Quick Refresh Cart (6 items + reagents)"),
	"AH open tooltip shows exact Cart item + reagent count")
sp.quickRefreshBtn:GetScript("OnLeave")(sp.quickRefreshBtn)

-- Click triggers StartScopedQuickRefresh(ids, { scopeKey = "cart", label = "Shopping Cart", onComplete = ... })
sp.quickRefreshBtn:Click("LeftButton")
check(#qrCalls == 1 and qrCalls[1].opts and qrCalls[1].opts.scopeKey == "cart"
	and qrCalls[1].opts.label == "Shopping Cart" and #qrCalls[1].ids == 6
	and type(qrCalls[1].opts.onComplete) == "function",
	"Clicking quickRefreshBtn invokes MarketScan.StartScopedQuickRefresh with scopeKey='cart'")

-- While scanning: tooltip reports Scanning 2/6... (click to cancel)
sp.quickRefreshBtn:GetScript("OnEnter")(sp.quickRefreshBtn)
check(tooltipContains("Scanning 2/6... (click to cancel)"),
	"Active scan tooltip shows exact Scanning i/N... (click to cancel)")
sp.quickRefreshBtn:GetScript("OnLeave")(sp.quickRefreshBtn)

-- Drawer Quick Refresh Cart button also triggers app.refreshCartQuickPrices()
app.setMinimizedStyle("pill")
app.setMinimized(true)
st.pill.toolsBtn:Click("LeftButton")
st.drawer.quickRefreshCartBtn:Click("LeftButton")
check(#qrCalls == 2 and qrCalls[2].opts.scopeKey == "cart",
	"Concept 5 Drawer Quick Refresh Cart CTA triggers app.refreshCartQuickPrices()")
app.setMinimized(false)

-- Restore mocks cleanly
if app.orderFlow and origTaskBadgeFn then app.orderFlow.GetTaskListBadgeCount = origTaskBadgeFn end
ns.MarketScan.StartScopedQuickRefresh = origStartQR
ns.MarketScan.GetQuickRefreshState = origGetQR

-- Live unmocked integration check against Builder 1's MarketScan.StartScopedQuickRefresh
if type(ns.MarketScan.StartScopedQuickRefresh) == "function" then
	_G.AuctionHouseFrame:Hide()
	local okClosed, errClosed = app.refreshCartQuickPrices()
	check(okClosed == false and errClosed == "ah_closed",
		"Live MarketScan.StartScopedQuickRefresh returns false, 'ah_closed' when AH is closed")
	_G.AuctionHouseFrame:Show()
	local okStart = app.refreshCartQuickPrices()
	local liveSt = ns.MarketScan.GetQuickRefreshState and ns.MarketScan.GetQuickRefreshState("cart")
	check(okStart == true and liveSt ~= nil and liveSt.active == true and liveSt.scopeKey == "cart" and liveSt.total == 6,
		"Live MarketScan.StartScopedQuickRefresh queues all 6 Cart items + reagents under scopeKey='cart'")
	local okCancel, cancelReason = app.refreshCartQuickPrices()
	check(okCancel == true and cancelReason == "cancelled",
		"Second click while active cleanly toggle-cancels live Cart Quick Refresh")
end

---------------------------------------------------------------------------------------------------
-- 7. #809/#810 Regressions: Secret AH Guard, Drawer Combat Keyboard Lifecycle, Zero _G Leaks
---------------------------------------------------------------------------------------------------
do
	-- Bug #4: No unintended _G frame registrations
	check(_G.MerchantMasterMinimizedBar == nil and _G.MerchantMasterMinimizedDrawer == nil,
		"#810 Bug 4: UI_MinimizedBar creates unnamed frames (zero _G.MerchantMasterMinimizedBar/Drawer leaks)")

	-- Bug #2(a): Secret AuctionHouseFrame table & secret IsShown() return value
	local origAH = _G.AuctionHouseFrame
	local origAF = _G.AuctionFrame
	local origIsSecV = _G.issecretvalue
	local origIsSecT = _G.issecrettable

	local secTblAH = setmetatable({}, { __index = function() error("secret AH frame indexed") end })
	_G.AuctionHouseFrame = secTblAH
	_G.AuctionFrame = nil
	_G.issecrettable = function(v) return v == secTblAH end
	_G.issecretvalue = function(v) return v == secTblAH end
	local okSecTbl = pcall(function()
		sp.updateQuickRefreshButton()
		sp.quickRefreshBtn:GetScript("OnEnter")(sp.quickRefreshBtn)
		sp.quickRefreshBtn:GetScript("OnLeave")(sp.quickRefreshBtn)
	end)
	check(okSecTbl and sp.quickRefreshBtn._ahOpen == false and sp.quickRefreshBtn:GetAlpha() < 0.9,
		"#810 Bug 2a: secret AuctionHouseFrame table never throws and keeps Cart quickRefreshBtn dimmed")

	local secShownVal = { __secret_bool = true }
	_G.AuctionHouseFrame = { IsShown = function() return secShownVal end }
	_G.issecrettable = function() return false end
	_G.issecretvalue = function(v) return v == secShownVal end
	local okSecRet = pcall(function()
		sp.updateQuickRefreshButton()
		sp.quickRefreshBtn:GetScript("OnEnter")(sp.quickRefreshBtn)
		sp.quickRefreshBtn:GetScript("OnLeave")(sp.quickRefreshBtn)
	end)
	check(okSecRet and sp.quickRefreshBtn._ahOpen == false
		and tooltipContains("Open the Auction House to scan"),
		"#810 Bug 2a: secret IsShown() return value is treated as AH closed (never truthy)")

	_G.AuctionHouseFrame = origAH
	_G.AuctionFrame = origAF
	_G.issecretvalue = origIsSecV
	_G.issecrettable = origIsSecT

	-- Bug #3: Pop-Down Drawer combat keyboard lifecycle (never swallows WASD/1-9 in combat)
	local origInCombat = _G.InCombatLockdown
	local mockCombat = false
	_G.InCombatLockdown = function() return mockCombat end

	local dr = st.drawer
	local kbEnabled, propInput = false, true
	local origEnKB = dr.EnableKeyboard
	local origSetProp = dr.SetPropagateKeyboardInput
	dr.EnableKeyboard = function(self, flag)
		kbEnabled = (flag == true)
		if origEnKB then origEnKB(self, flag) end
	end
	dr.SetPropagateKeyboardInput = function(self, flag)
		propInput = (flag == true)
		if origSetProp then origSetProp(self, flag) end
	end

	app.setMinimizedStyle("pill")
	app.setMinimized(true)
	MB.CloseDrawer()
	check(kbEnabled == false, "#810 Bug 3: Closed drawer has EnableKeyboard(false)")

	-- Open out of combat -> EnableKeyboard(true) + SetPropagateKeyboardInput(true)
	MB.OpenDrawer()
	check(kbEnabled == true and propInput == true,
		"#810 Bug 3: OpenDrawer out of combat enables keyboard with SetPropagateKeyboardInput(true)")

	-- Press ESCAPE -> closes drawer, disables keyboard, resets propagate=true
	dr:GetScript("OnKeyDown")(dr, "ESCAPE")
	check(not MB.IsDrawerShown() and kbEnabled == false and propInput == true,
		"#810 Bug 3: ESCAPE closes drawer, disables keyboard, and resets SetPropagateKeyboardInput(true)")

	-- Re-open out of combat, then enter combat and press W -> never swallows movement keys
	MB.OpenDrawer()
	check(kbEnabled == true and propInput == true, "#810 Bug 3: Re-opened drawer preserves propagate=true")
	mockCombat = true
	dr:GetScript("OnKeyDown")(dr, "W")
	check(propInput == true, "#810 Bug 3: Non-ESCAPE key in combat keeps SetPropagateKeyboardInput(true)")
	MB.CloseDrawer()
	check(kbEnabled == false, "#810 Bug 3: Closing drawer in combat still calls EnableKeyboard(false)")

	-- Open while already in combat -> defers EnableKeyboard(true) until PLAYER_REGEN_ENABLED
	MB.OpenDrawer()
	check(MB.IsDrawerShown() and kbEnabled == false,
		"#810 Bug 3: Opening drawer during combat leaves EnableKeyboard(false) so hotkeys cannot be swallowed")
	mockCombat = false
	st.mouseWatcher:GetScript("OnEvent")(st.mouseWatcher, "PLAYER_REGEN_ENABLED")
	check(kbEnabled == true and propInput == true,
		"#810 Bug 3: PLAYER_REGEN_ENABLED arms Escape with SetPropagateKeyboardInput(true)")

	MB.CloseDrawer()
	dr.EnableKeyboard = origEnKB
	dr.SetPropagateKeyboardInput = origSetProp
	_G.InCombatLockdown = origInCombat
	app.setMinimized(false)
end

ns.VENDOR_REAGENTS = origVendorReagents
ns.RECIPES_BY_OUTPUT = origRecipesByOutput
if ns.DashboardBrief then
	ns.DashboardBrief.BuildWealthChartSeries = origBuildWealth
	ns.DashboardBrief.ComputeAHSalesSummary = origSalesSum
end
_G.AuctionHouseFrame:Hide()
app.rawUnifiedShoppingRows = {}
MerchantMasterDB.shoppingList = {}
app.setMinimizedStyle("strip")

print(string.format("PASS: Minimized HUD & Cart Quick Refresh suite (%d assertions, 0 failures)", n))
