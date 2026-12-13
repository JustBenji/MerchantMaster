-- Verification suite for Dual Minimized HUD (Concept 3 Strip 792x46 + Concept 5 Pill 496x48 + Drawer),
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

-- Wrap GameTooltip SetOwner / Hide / IsOwned / AddLine / AddDoubleLine so tooltip assertions are deterministic
do
	local gt = _G.GameTooltip
	if gt and not gt._mmMinBarTipTracked then
		gt._mmMinBarTipTracked = true
		local origSetOwner = gt.SetOwner
		local origHide = gt.Hide
		local origAddLine = gt.AddLine
		local origAddDouble = gt.AddDoubleLine
		function gt:SetOwner(owner, ...)
			self._owner = owner
			self._lines = {}
			if origSetOwner then return origSetOwner(self, owner, ...) end
		end
		function gt:Hide(...)
			self._owner = nil
			if origHide then return origHide(self, ...) end
		end
		function gt:IsOwned(owner)
			return self._owner == owner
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
-- 2. Concept 3 ("strip" 792x46): Layout, Telemetry, Sparkline, Tools & Restore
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
check(math.floor((panel:GetWidth() or 0) + 0.5) == 792 and math.floor((panel:GetHeight() or 0) + 0.5) == 46,
	"Concept 3 strip resizes panel to 792x46, got " .. tostring(panel:GetWidth()) .. "x" .. tostring(panel:GetHeight()))
check(MerchantMasterDB.window.width == 1680 and MerchantMasterDB.window.height == 820,
	"Minimizing preserves saved full-window width=1680 and height=820 without corruption")
check(app._savedPreMinWidth == 1680 and app._savedPreMinHeight == 820,
	"app._savedPreMinWidth and app._savedPreMinHeight captured accurately")

local st = MB.GetState()
check(st.root and st.root:IsShown(), "MinimizedBar root frame shown")
-- Fix #3: Background frame stays silent on hover (zero root OnEnter/OnLeave tooltip)
check(st.root:GetScript("OnEnter") == nil and st.root:GetScript("OnLeave") == nil,
	"MinimizedBar root background has NO OnEnter/OnLeave hover tooltip")
-- Fix #2: Strip X close button sits strictly inside root right edge with >=10px margin (exact 12px)
do
	local _, _, _, stripCloseX = st.strip.closeBtn:GetPoint(1)
	local stripCloseW = st.strip.closeBtn:GetWidth() or 0
	local stripRightMargin = MB.STRIP_W - ((stripCloseX or 0) + stripCloseW)
	check(stripRightMargin >= 10,
		"Strip close button sits inside root right edge with >=10px margin, got " .. tostring(stripRightMargin))
	-- Cycle 1: Strip sparkTag ("24H") clears sparkHost left edge with zero overlap
	local _, _, _, tagX = st.strip.sparkTag:GetPoint(1)
	local tagRight = (tagX or 0) + (st.strip.sparkTag:GetWidth() or 0)
	local _, _, _, sparkRightOff = st.strip.sparkHost:GetPoint(1)
	local sparkLeft = (st.strip.wealthBox:GetWidth() or 0) + (sparkRightOff or 0) - (st.strip.sparkHost:GetWidth() or 0)
	check(tagRight < sparkLeft,
		string.format("Strip 24H tag right (%d) clears sparkHost left (%d) with zero overlap", tagRight, sparkLeft))
end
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
	"Strip Crafting Task List badge shows live count 3")
check(st.strip.cartBtn.cntPill.fs:GetText() == "2", "Strip Cart pill shows live item count 2")
check(st.strip.ahBox.fs:GetText() == "AH 44m", "Strip AH status shows AH 44m")

-- Strip ahBox hover explains Snap vs AH age without style-switch or drag hint
st.strip.ahBox:GetScript("OnEnter")(st.strip.ahBox)
check(tooltipContains("Snap <age>") and tooltipContains("AH <age>") and not tooltipContains("switch UI style") and not tooltipContains("Right-click") and not tooltipContains("Drag to move"),
	"Strip ahBox tooltip explains Snap vs AH age without style-switch or drag text")
st.strip.ahBox:GetScript("OnLeave")(st.strip.ahBox)

-- CollectTelemetry skips redundant collectCartQuickRefreshItems() when style='strip' and updates topTaskListBtn badge
do
	local origCollect = app.collectCartQuickRefreshItems
	local collectCalls = 0
	app.collectCartQuickRefreshItems = function()
		collectCalls = collectCalls + 1
		return origCollect()
	end
	app.orderFlow.GetTaskListBadgeCount = function() return 5 end
	local stripTel = MB.CollectTelemetry(app)
	check(collectCalls == 0, "CollectTelemetry skips collectCartQuickRefreshItems() in strip style")
	check(stripTel.taskCount == 5 and ui.topTaskListBtn._badgeCount == 5,
		"CollectTelemetry refreshes topTaskListBtn._badgeCount accurately to 5")
	app.orderFlow.GetTaskListBadgeCount = function() return 3 end
	app.collectCartQuickRefreshItems = origCollect
	MB.Refresh()
end

-- Individual Strip tool tooltips use official addon names
st.strip.buyerBtn:GetScript("OnEnter")(st.strip.buyerBtn)
check(tooltipContains("Buy Shopping List on AH"), "Strip buyer button tooltip uses official 'Buy Shopping List on AH'")
st.strip.buyerBtn:GetScript("OnLeave")(st.strip.buyerBtn)
st.strip.taskBtn:GetScript("OnEnter")(st.strip.taskBtn)
check(tooltipContains("Crafting Task List"), "Strip task button tooltip uses official 'Crafting Task List'")
st.strip.taskBtn:GetScript("OnLeave")(st.strip.taskBtn)

-- Wealth hover tooltip shows 24h breakdown and clean right-click hint without drag text
st.strip.wealthBox:GetScript("OnEnter")(st.strip.wealthBox)
check(tooltipContains("24h Gain") and tooltipContains("Right-click to switch UI style") and not tooltipContains("Drag to move"),
	"Strip wealth hover tooltip shows 24h breakdown and 'Right-click to switch UI style'")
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
-- 3. Live Switch Strip <-> Pill & Concept 5 (512x48 + Pop-Down Drawer 512x206)
---------------------------------------------------------------------------------------------------
-- Right-click on root header toggles Strip -> Pill immediately while minimized!
st.root:GetScript("OnMouseUp")(st.root, "RightButton")
check(app.getMinimizedStyle() == "pill", "Right-clicking minimized header toggles style Strip -> Pill")
check(app._minimized == true and math.floor((panel:GetWidth() or 0) + 0.5) == 512
	and math.floor((panel:GetHeight() or 0) + 0.5) == 48,
	"Live switch to Pill resizes panel immediately to 512x48, got " .. tostring(panel:GetWidth()) .. "x" .. tostring(panel:GetHeight()))
-- Fix #2: Pill X close button sits strictly inside root right edge with >=10px margin (exact 16px)
do
	local _, _, _, pillCloseX = st.pill.closeBtn:GetPoint(1)
	local pillCloseW = st.pill.closeBtn:GetWidth() or 0
	local pillRightMargin = MB.PILL_W - ((pillCloseX or 0) + pillCloseW)
	check(pillRightMargin >= 10,
		"Pill close button sits inside root right edge with >=10px margin, got " .. tostring(pillRightMargin))
end
check(st.pill:IsShown() and not st.strip:IsShown(), "Pill view shown and Strip view hidden")
check(stripColors(st.pill.pctFs:GetText()) == "+30.4% 24h",
	"Pill shows 24h +30.4% 24h badge, got: " .. tostring(st.pill.pctFs:GetText()))
check(st.pill.cartBtn.cntPill.fs:GetText() == "2", "Pill shows compact Cart count 2")
check(st.pill.toolsBtn.badge:IsShown() and st.pill.toolsBtn.badge.fs:GetText() == "3",
	"Pill Tools button shows live task badge 3")
check(not MB.IsDrawerShown(), "Drawer starts closed in resting Pill state")

-- Pill ahBox, refreshBtn, and toolsBtn tooltips explain Snap vs AH (no style-switch text), click hint, Today's Profit, and task badge
st.pill.ahBox:GetScript("OnEnter")(st.pill.ahBox)
check(tooltipContains("Snap <age>") and tooltipContains("AH <age>") and not tooltipContains("switch UI style") and not tooltipContains("Right-click") and not tooltipContains("Drag to move"),
	"Pill ahBox tooltip explains Snap vs AH age without style-switch or drag text")
st.pill.ahBox:GetScript("OnLeave")(st.pill.ahBox)
st.pill.refreshBtn:GetScript("OnEnter")(st.pill.refreshBtn)
check(tooltipContains("Click to refresh AH prices."),
	"Pill refreshBtn tooltip includes matching 'Click to refresh AH prices.' hint")
st.pill.refreshBtn:GetScript("OnLeave")(st.pill.refreshBtn)
st.pill.toolsBtn:GetScript("OnEnter")(st.pill.toolsBtn)
check(tooltipContains("Today's Profit") and tooltipContains("Badge (3): 3 pending Crafting Tasks"),
	"Pill toolsBtn tooltip explains Today's Profit and Crafting Task badge count")
st.pill.toolsBtn:GetScript("OnLeave")(st.pill.toolsBtn)

-- Open Pop-Down Drawer (normal downward anchor when panel has room below)
panel.GetBottom = function() return 600 end
st.pill.toolsBtn:Click("LeftButton")
check(MB.IsDrawerShown() == true, "Clicking Tools opens Pop-Down Tool Drawer")
check(math.floor((st.drawer:GetWidth() or 0) + 0.5) == 512,
	"Pop-Down Drawer widened to 512px matching Pill, got " .. tostring(st.drawer:GetWidth()))
check(st.drawer.deBtn:GetWidth() == 239 and st.drawer.buyerBtn:GetWidth() == 239
	and st.drawer.taskBtn:GetWidth() == 239 and st.drawer.sniperBtn:GetWidth() == 239
	and st.drawer.quickRefreshCartBtn:GetWidth() == 488,
	"Drawer 2x2 grid buttons are 239px wide and bottom CTA is 488px wide")
check(st.drawer._flippedUp == false, "Drawer anchors below pill when sufficient screen bottom clearance exists")
check(st.drawer.metrics.wealth.labelFs:GetText() == "TOTAL WEALTH", "Drawer column 1 labeled TOTAL WEALTH")
check(st.drawer.metrics.gain24h.labelFs:GetText() == "24H GAIN",
	"Drawer column 2 explicitly labeled 24H GAIN (NOT All-Time Gain!)")
check(st.drawer.metrics.sessionPnL.labelFs:GetText() == "TODAY'S PROFIT",
	"Drawer column 3 labeled TODAY'S PROFIT, got: " .. tostring(st.drawer.metrics.sessionPnL.labelFs:GetText()))
check(stripColors(st.drawer.metrics.gain24h.valueFs:GetText()):find("+182", 1, true) ~= nil,
	"Drawer 24H GAIN shows +182g 70s")
check(stripColors(st.drawer.metrics.sessionPnL.valueFs:GetText()):find("+16", 1, true) ~= nil,
	"Drawer TODAY'S PROFIT shows today's profit +16g 61s")
-- Fix #4: Official Addon Names & Tooltips on Drawer Buttons
check(st.drawer.deBtn:IsShown() and st.drawer.buyerBtn:IsShown() and st.drawer.taskBtn:IsShown()
	and st.drawer.sniperBtn:IsShown() and st.drawer.quickRefreshCartBtn:IsShown(),
	"Drawer exposes Disenchant Helper, Buy Shopping List, Crafting Task List, Gap Sniper, and Quick Refresh Shopping List")
check(st.drawer.deBtn.fs:GetText() == "Disenchant Helper", "Drawer button 1 labeled 'Disenchant Helper'")
check(st.drawer.buyerBtn.fs:GetText() == "Buy Shopping List", "Drawer button 2 labeled 'Buy Shopping List'")
check(st.drawer.taskBtn.fs:GetText() == "Crafting Task List"
	and st.drawer.taskBtn.badge:IsShown() and st.drawer.taskBtn.badge.fs:GetText() == "3",
	"Drawer button 3 labeled 'Crafting Task List' with pill badge '3' (not 'Mail/Tasks')")
check(st.drawer.sniperBtn.fs:GetText() == "Gap Sniper", "Drawer button 4 labeled 'Gap Sniper'")
check(st.drawer.quickRefreshCartBtn.fs:GetText() == "Quick Refresh Shopping List",
	"Drawer bottom CTA labeled 'Quick Refresh Shopping List', got: " .. tostring(st.drawer.quickRefreshCartBtn.fs:GetText()))
st.drawer.buyerBtn:GetScript("OnEnter")(st.drawer.buyerBtn)
check(tooltipContains("Buy Shopping List on AH"), "Drawer Buy Shopping List tooltip shows full 'Buy Shopping List on AH'")
st.drawer.buyerBtn:GetScript("OnLeave")(st.drawer.buyerBtn)
st.drawer.taskBtn:GetScript("OnEnter")(st.drawer.taskBtn)
check(tooltipContains("Crafting Task List") and tooltipContains("3 pending craft tasks"),
	"Drawer Crafting Task List tooltip shows title and live pending count")
st.drawer.taskBtn:GetScript("OnLeave")(st.drawer.taskBtn)
st.drawer.sniperBtn:GetScript("OnEnter")(st.drawer.sniperBtn)
check(tooltipContains("Gap Sniper (opens main window)"),
	"Drawer Gap Sniper tooltip clearly indicates '(opens main window)'")
st.drawer.sniperBtn:GetScript("OnLeave")(st.drawer.sniperBtn)
st.drawer.quickRefreshCartBtn:GetScript("OnEnter")(st.drawer.quickRefreshCartBtn)
check(tooltipContains("Active Cart / Latest Scan:"),
	"Drawer Quick Refresh tooltip explains Active Cart count + Latest Scan age")
st.drawer.quickRefreshCartBtn:GetScript("OnLeave")(st.drawer.quickRefreshCartBtn)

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

-- Switching to Gap Sniper from Drawer restores window size AND saved 'main' position (#825 Finding #5)
do
	app.setMinimized(false)
	ns.Window.ClearSavedPosition(nil)
	local origGetLeft, origGetTop = panel.GetLeft, panel.GetTop
	panel.GetLeft = function() return 100 end
	panel.GetTop = function() return 940 end
	-- Minimize WITHOUT prior saved 'main' -> auto-saves pre-minimized 'main' position at (100, 940)!
	app.setMinimized(true)
	check(ns.Window.HasSavedPosition("main"),
		"setMinimized(true) auto-saves pre-minimized 'main' position when none was saved")
	-- Drag minimized Pill to (1400, 120)
	panel.GetLeft = function() return 1400 end
	panel.GetTop = function() return 120 end
	st.onMinDragStop()
	check(ns.Window.HasSavedPosition("minimized"), "Dragging minimized Pill saves separate 'minimized' position")
	-- Open Drawer and click Gap Sniper -> must restore saved 'main' x=100 (NOT Pill x=1400) + full 1680x820!
	st.pill.toolsBtn:Click("LeftButton")
	check(MB.IsDrawerShown(), "Drawer re-opened for Gap Sniper action")
	st.drawer.sniperBtn:Click("LeftButton")
	check(not MB.IsDrawerShown() and not app._minimized and app.activeTab == "sniper_gap",
		"Drawer Gap Sniper closes drawer, restores window, and switches to sniper_gap")
	local _, _, _, restoredX = panel:GetPoint(1)
	check(type(restoredX) == "number" and math.abs(restoredX - 100) < 1.0,
		"Drawer Gap Sniper restores saved 'main' x=100 instead of leaving Pill corner, got " .. tostring(restoredX))
	check(math.floor((panel:GetWidth() or 0) + 0.5) == 1680 and math.floor((panel:GetHeight() or 0) + 0.5) == 820,
		"Drawer Gap Sniper restores full 1680x820 dimensions")
	panel.GetLeft, panel.GetTop = origGetLeft, origGetTop
end

-- Switching to 'bags' tab while minimized hides MinimizedBar.root and clears _mmMinimized (#825 Finding #4)
do
	app.setMinimized(true)
	check(st.root:IsShown() and panel._mmMinimized == true, "Minimized before switching to bags")
	app.setTab("bags")
	check(not st.root:IsShown() and panel._mmMinimized == false and ui.bagView:IsShown(),
		"#825 Finding #4: switching to 'bags' while minimized hides MinimizedBar.root so bagView is clickable")
	app.setTab("dashboard")
	check(not app._minimized and not st.root:IsShown() and ui.mainArea:IsShown(),
		"Returning from bags to dashboard restores full main window cleanly")
end

-- Re-minimize to Pill, test dragging saves separate 'minimized' position without corrupting full size
app.setMinimized(true)
check(app._minimized and math.floor((panel:GetWidth() or 0) + 0.5) == 512, "Re-minimized in Pill mode (512px)")
panel.GetLeft = function() return 420 end
panel.GetTop = function() return 880 end
st.onMinDragStop()
check(ns.Window.HasSavedPosition("minimized"), "Dragging minimized bar persists separate 'minimized' position key")
check(MerchantMasterDB.window.width == 1680 and MerchantMasterDB.window.height == 820,
	"Dragging minimized bar never corrupts saved full-window width/height")

---------------------------------------------------------------------------------------------------
-- 4. All 6 Skins & Dark/Light Mode Parity (Borderless Chrome + Dynamic Icons + WCAG Contrast) + Restore
---------------------------------------------------------------------------------------------------
local function srgbLum(c)
	local function lin(v)
		v = math.max(0, math.min(1, v or 0))
		return (v <= 0.03928) and (v / 12.92) or (((v + 0.055) / 1.055) ^ 2.4)
	end
	return 0.2126 * lin(c[1]) + 0.7152 * lin(c[2]) + 0.0722 * lin(c[3])
end
local function contrastRatio(fg, bg)
	local l1, l2 = srgbLum(fg), srgbLum(bg)
	if l1 < l2 then l1, l2 = l2, l1 end
	return (l1 + 0.05) / (l2 + 0.05)
end
local function trackPlateFill(plate)
	if plate._mmFillTracked then return end
	plate._mmFillTracked = true
	local origSetFill = plate.SetFill
	function plate:SetFill(r, g, b, a)
		self._lastFill = { r or 0, g or 0, b or 0, a or 1 }
		if origSetFill then return origSetFill(self, r, g, b, a) end
	end
end
trackPlateFill(st.pill.toolsBtn.plate)
trackPlateFill(st.pill.cartBtn.cntPill.plate)
MB.ApplyTheme()

local function assertPillContrast(label)
	MB.OpenDrawer()
	local tr, tg, tb = st.pill.toolsBtn.fs:GetTextColor()
	local tf = st.pill.toolsBtn.plate._lastFill
	check(tf ~= nil, label .. ": Pill active Tools fill recorded")
	local toolsCR = contrastRatio({ tr, tg, tb }, tf)
	check(toolsCR >= 4.5,
		string.format("#825 Finding #2 (%s): Pill active Tools contrast %.2f:1 >= 4.5:1", label, toolsCR))
	local cr, cg, cb = st.pill.cartBtn.cntPill.fs:GetTextColor()
	local cf = st.pill.cartBtn.cntPill.plate._lastFill
	check(cf ~= nil, label .. ": Pill cart cntPill fill recorded")
	local cntCR = contrastRatio({ cr, cg, cb }, cf)
	check(cntCR >= 4.5,
		string.format("#825 Finding #3 (%s): Pill cart cntPill contrast %.2f:1 >= 4.5:1", label, cntCR))
	MB.CloseDrawer()
end

local allSkins = { "goblin", "human", "night_elf", "orc", "undead", "standard" }
for _, sk in ipairs(allSkins) do
	app.applyUiSkin(sk)
	if sk == "standard" then
		Theme.SetMode("light")
		check(app._minimized and st.root:IsShown() and not ui.sidebar:IsShown() and not ui.rightPane:IsShown(),
			"Standard Light preserves minimized bar without legacy sidebar/rightPane")
		if panel._mmWindowFrameRing then
			for _, piece in ipairs(panel._mmWindowFrameRing.pieces or {}) do
				check(not piece:IsShown(), "Standard Light hides outer WindowFrame ring while minimized")
			end
		end
		check(st.drawer.deBtn.icon:GetTexture() == Theme.ASSETS.icon_flask
			and st.drawer.buyerBtn.icon:GetTexture() == Theme.ASSETS.icon_send
			and st.drawer.taskBtn.icon:GetTexture() == Theme.ASSETS.icon_doc
			and st.drawer.sniperBtn.icon:GetTexture() == Theme.ASSETS.icon_bolt
			and st.drawer.quickRefreshCartBtn.icon:GetTexture() == Theme.ASSETS.icon_basket,
			"Standard Light swaps Drawer buttons cleanly to Apple monochrome icons")
		assertPillContrast("standard-light")
		Theme.SetMode("dark")
		check(app._minimized and st.root:IsShown() and not ui.sidebar:IsShown() and not ui.rightPane:IsShown(),
			"Standard Dark preserves minimized bar without legacy sidebar/rightPane")
		if panel._mmWindowFrameRing then
			for _, piece in ipairs(panel._mmWindowFrameRing.pieces or {}) do
				check(not piece:IsShown(), "Standard Dark hides outer WindowFrame ring while minimized")
			end
		end
		assertPillContrast("standard-dark")
	else
		check(app._minimized and st.root:IsShown() and not ui.sidebar:IsShown() and not ui.rightPane:IsShown()
			and (not ui.skinHeader or not ui.skinHeader:IsShown()),
			sk .. " skin preserves minimized bar cleanly without legacy chrome")
		-- Fix #1: Zero outer square chrome frame (shell, shellInner, base, rails, corners, crest all hidden)
		local ch = panel.warcraftChrome
		check(ch ~= nil and not ch.frame:IsShown() and not ch.base:IsShown() and not ch.crest:IsShown(),
			sk .. " hides outer warcraftChrome frame, base, and crest when minimized")
		for _, edgeKey in ipairs({ "top", "bottom", "left", "right" }) do
			check(not ch.shell[edgeKey]:IsShown() and not ch.shellInner[edgeKey]:IsShown(),
				sk .. " hides outer square shell/shellInner edge " .. edgeKey .. " when minimized")
			for _, tile in ipairs(ch.pools[edgeKey] or {}) do
				check(not tile:IsShown(), sk .. " hides outer rail pool " .. edgeKey .. " when minimized")
			end
		end
		-- Fix #4: Dynamic Warcraft skin icons on Drawer & Strip buttons
		check(st.drawer.deBtn.icon:GetTexture() == Theme.GetSkinAsset(sk, "de_btn")
			and st.drawer.buyerBtn.icon:GetTexture() == Theme.GetSkinAsset(sk, "send_btn")
			and st.drawer.taskBtn.icon:GetTexture() == Theme.GetSkinAsset(sk, "task_btn")
			and st.drawer.sniperBtn.icon:GetTexture() == Theme.ASSETS.icon_bolt
			and st.drawer.quickRefreshCartBtn.icon:GetTexture() == Theme.GetSkinAsset(sk, "cart_medallion"),
			sk .. " dynamically binds official Warcraft skin icons on Pill Drawer buttons")
		assertPillContrast(sk)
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
if panel._mmWindowFrameRing then
	for _, piece in ipairs(panel._mmWindowFrameRing.pieces or {}) do
		check(piece:IsShown(), "Standard mode restores WindowFrame ring after exiting minimized HUD")
	end
end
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
check((uv.pMetaFs:GetText() or ""):find("Strip 792x46", 1, true) ~= nil,
	"Hovering Strip button previews Strip 792x46 in Live Preview meta")
uv.minStyleBtns.strip:GetScript("OnLeave")(uv.minStyleBtns.strip)
uv.minStyleBtns.strip:Click("LeftButton")
check(app.getMinimizedStyle() == "strip", "Clicking Strip button in Console Appearance saves 'strip'")
uv.minStyleBtns.pill:Click("LeftButton")
check(app.getMinimizedStyle() == "pill", "Clicking Pill button in Console Appearance saves 'pill'")
local _, _, _, _, resetY = uv.resetPosBtn:GetPoint(1)
check(resetY == -444, "Window Positions shifted cleanly down to y=-444, got " .. tostring(resetY))
check(uv.minAlwaysOnTopBtn ~= nil, "Console Appearance exposes Keep Minimized Bar Always On Top toggle button")
do
	local _, _, _, _, pinToggleY = uv.minAlwaysOnTopBtn:GetPoint(1)
	local _, _, _, _, stripStyleY = uv.minStyleBtns.strip:GetPoint(1)
	check(pinToggleY == -390 and pinToggleY <= (stripStyleY - 24 - 3) and resetY <= (pinToggleY - 24 - 18),
		string.format("Console Always-On-Top toggle (y=%s) sits cleanly below Minimized HUD Style (y=%s) and above Window Positions (y=%s)",
			tostring(pinToggleY), tostring(stripStyleY), tostring(resetY)))
end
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

-- While scanning: tooltip reports Scanning 2/6... (click to cancel) and onProgress(st) live-updates hovered tooltip
sp.quickRefreshBtn:GetScript("OnEnter")(sp.quickRefreshBtn)
check(tooltipContains("Scanning 2/6... (click to cancel)"),
	"Active scan tooltip shows exact Scanning i/N... (click to cancel)")
qrCalls[1].opts.onProgress({ active = true, scopeKey = "cart", done = 4, total = 6, label = "Shopping Cart" })
check(tooltipContains("Scanning 4/6... (click to cancel)"),
	"onProgress(st) updates hovered Cart quickRefreshBtn GameTooltip live to 4/6")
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

-- Real-catalog tuple, MP.RECIPES_BY_SPELL ({i,r}), writTurnInQueue, spreadQueue "spell:", & secret qty regressions (#827 #1)
do
	ns.VENDOR_REAGENTS = origVendorReagents
	ns.RECIPES_BY_OUTPUT = origRecipesByOutput
	app.rawUnifiedShoppingRows = {}
	app.activeShoppingRows = {}
	MerchantMasterDB.shoppingList = { { itemID = 250516, qty = 1 } } -- Acolyte's Chain Belt -> 2840 Copper Bar -> 2770 Copper Ore
	MerchantMasterDB.craftOrderQueue = { { spellID = 7156, qty = 1 } } -- MP.RECIPES_BY_SPELL compact {i, r}
	MerchantMasterDB.writTurnInQueue = { [264049] = 1, [22600] = 2 } -- Azure Silk Hood writ (264049 -> 7048 + reagents) & raw 22600
	MerchantMasterDB.spreadQueue = { ["spell:7156"] = 1 }
	local realIDs = app.collectCartQuickRefreshItems()
	local realSet = {}
	for _, id in ipairs(realIDs) do realSet[id] = true end
	check(realSet[250516] and realSet[2840] and realSet[2770],
		"#827 #1: real { itemID, qty } tuple catalog resolves 250516 -> 2840 (Copper Bar) -> 2770 (Copper Ore)")
	check(realSet[264049] and realSet[7048] and realSet[22600],
		"#827 #1: writTurnInQueue resolves writ scroll (264049), required item (7048), and direct ID (22600)")
	local spRec = ns.MP and ns.MP.RECIPES_BY_SPELL and ns.MP.RECIPES_BY_SPELL[7156]
	if spRec and spRec.i then
		check(realSet[spRec.i], "#827 #1: spellID-only craftOrderQueue / spreadQueue 'spell:7156' resolves compact MP rec.i")
	end
	if spRec and type(spRec.r) == "table" and spRec.r[1] and spRec.r[1][1] and not (ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[spRec.r[1][1]]) then
		check(realSet[spRec.r[1][1]], "#827 #1: spellID-only craftOrderQueue / spreadQueue resolves compact MP rec.r[1][1]")
	end

	-- Secret qty guard in writTurnInQueue / spreadQueue
	local origIsSecV, origIsSecT = _G.issecretvalue, _G.issecrettable
	local secQty = setmetatable({}, { __tostring = function() error("secret qty touched") end })
	_G.issecretvalue = function(v) return v == secQty end
	_G.issecrettable = function(v) return v == secQty end
	MerchantMasterDB.writTurnInQueue = { [22600] = secQty }
	MerchantMasterDB.spreadQueue = { ["spell:7156"] = secQty }
	MerchantMasterDB.shoppingList = {}
	MerchantMasterDB.craftOrderQueue = {}
	local okSecQ, secOut = pcall(app.collectCartQuickRefreshItems)
	check(okSecQ and type(secOut) == "table" and #secOut == 0,
		"#827 #1: secret qty values in writTurnInQueue/spreadQueue never throw and are skipped")
	_G.issecretvalue, _G.issecrettable = origIsSecV, origIsSecT
	MerchantMasterDB.writTurnInQueue = {}
	MerchantMasterDB.spreadQueue = {}

	-- Clear chat feedback when clicked while AH closed or Cart empty
	local chatMsgs = {}
	local origPrint = _G.print
	_G.print = function(msg) chatMsgs[#chatMsgs + 1] = tostring(msg or "") end
	_G.AuctionHouseFrame:Hide()
	local okClosedEmpty, errCE = app.refreshCartQuickPrices()
	check(okClosedEmpty == false and (errCE == "ah_closed" or errCE == "empty")
		and #chatMsgs >= 1 and chatMsgs[#chatMsgs]:find("Open the Auction House", 1, true) ~= nil,
		"Clicking Quick Refresh while AH closed prints clear AH guidance")
	_G.AuctionHouseFrame:Show()
	local okEmptyOpen, errEO = app.refreshCartQuickPrices()
	check(okEmptyOpen == false and errEO == "empty"
		and #chatMsgs >= 2 and chatMsgs[#chatMsgs]:find("Shopping Cart is empty", 1, true) ~= nil,
		"Clicking Quick Refresh with empty Cart while AH open prints clear empty-cart guidance")
	_G.print = origPrint

	-- Restore 6-item synthetic cart for live integration checks below
	ns.VENDOR_REAGENTS = setmetatable({ [993371] = 5 }, { __index = origVendorReagents })
	ns.RECIPES_BY_OUTPUT = setmetatable({
		[990020] = { { outputItemID = 990020, reagents = { { itemID = 990030, qty = 2 }, { itemID = 993371, qty = 1 } } } },
		[990030] = { { outputItemID = 990030, reagents = { { itemID = 990040, qty = 3 } } } },
	}, { __index = origRecipesByOutput })
	app.rawUnifiedShoppingRows = {
		{ isMainRow = true, itemID = 990010, name = "Test Elixir", reagents = { { itemID = 990020, qty = 1 }, { itemID = 993371, qty = 1 } } },
		{ isSubRow = true, itemID = 990020, name = "Sub Oil" },
		{ isSubRow = true, itemID = 990010, name = "Dup Output" },
	}
	MerchantMasterDB.shoppingList = {
		{ itemID = 990050, demandList = { { itemID = 990060, qty = 4 }, { itemID = 993371, qty = 2 } } },
	}
end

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

	-- Bug #3 + #825 Finding #1: Pop-Down Drawer combat keyboard lifecycle (STRICTLY 0 combat EnableKeyboard/SetPropagateKeyboardInput calls)
	local origInCombat = _G.InCombatLockdown
	local mockCombat = false
	_G.InCombatLockdown = function() return mockCombat end

	local dr = st.drawer
	local kbEnabled, propInput = false, true
	local combatKbCalls, combatPropCalls = 0, 0
	local origEnKB = dr.EnableKeyboard
	local origSetProp = dr.SetPropagateKeyboardInput
	dr.EnableKeyboard = function(self, flag)
		if mockCombat then combatKbCalls = combatKbCalls + 1 end
		kbEnabled = (flag == true)
		if origEnKB then origEnKB(self, flag) end
	end
	dr.SetPropagateKeyboardInput = function(self, flag)
		if mockCombat then combatPropCalls = combatPropCalls + 1 end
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

	-- PLAYER_REGEN_DISABLED pre-closes drawer & disables keyboard before combat starts
	st.mouseWatcher:GetScript("OnEvent")(st.mouseWatcher, "PLAYER_REGEN_DISABLED")
	check(not MB.IsDrawerShown() and kbEnabled == false and propInput == true,
		"#825 Finding #1: PLAYER_REGEN_DISABLED pre-closes drawer and disables keyboard before combat lockdown")

	-- Re-open out of combat, press ESCAPE -> closes drawer, disables keyboard, and schedules next-tick propagate=true (after OnKeyDown returns)
	MB.OpenDrawer()
	dr:GetScript("OnKeyDown")(dr, "ESCAPE")
	check(not MB.IsDrawerShown() and kbEnabled == false and propInput == true,
		"#810 Bug 3: ESCAPE closes drawer, disables keyboard, and resets SetPropagateKeyboardInput(true)")

	-- Re-open out of combat, then enter combat: W, ESCAPE, CloseDrawer, and triggerAHRefresh make 0 combat keyboard/scan calls!
	MB.OpenDrawer()
	check(kbEnabled == true and propInput == true, "#810 Bug 3: Re-opened drawer preserves propagate=true")
	mockCombat = true
	dr:GetScript("OnKeyDown")(dr, "W")
	check(propInput == true and combatKbCalls == 0 and combatPropCalls == 0,
		"#825 Finding #1: Non-ESCAPE key in combat makes 0 keyboard calls and keeps propagate=true")
	dr:GetScript("OnKeyDown")(dr, "ESCAPE")
	check(not MB.IsDrawerShown() and st.pendingKeyboardDisable == true and combatKbCalls == 0 and combatPropCalls == 0,
		"#825 Finding #1: ESCAPE in combat hides drawer, sets pendingKeyboardDisable, and makes 0 EnableKeyboard/SetPropagateKeyboardInput calls")
	MB.CloseDrawer()
	check(combatKbCalls == 0 and combatPropCalls == 0,
		"#825 Finding #1: CloseDrawer() in combat never calls EnableKeyboard or SetPropagateKeyboardInput")

	-- Combat guard on triggerAHRefresh
	local origToggleScan = app.toggleScanOrPrompt
	local scanCallsInCombat = 0
	app.toggleScanOrPrompt = function() scanCallsInCombat = scanCallsInCombat + 1 end
	st.pill.refreshBtn:Click("LeftButton")
	check(scanCallsInCombat == 0, "Pill refreshBtn guards triggerAHRefresh during combat lockdown")
	app.toggleScanOrPrompt = origToggleScan

	-- Leaving combat flushes deferred EnableKeyboard(false) + SetPropagateKeyboardInput(true)
	mockCombat = false
	st.mouseWatcher:GetScript("OnEvent")(st.mouseWatcher, "PLAYER_REGEN_ENABLED")
	check(kbEnabled == false and propInput == true and st.pendingKeyboardDisable == false,
		"#825 Finding #1: PLAYER_REGEN_ENABLED flushes deferred EnableKeyboard(false) cleanly")

	-- Open while already in combat -> defers EnableKeyboard(true) until PLAYER_REGEN_ENABLED (0 combat calls)
	mockCombat = true
	MB.OpenDrawer()
	check(MB.IsDrawerShown() and kbEnabled == false and combatKbCalls == 0 and combatPropCalls == 0,
		"#810 Bug 3: Opening drawer during combat leaves EnableKeyboard(false) with 0 combat keyboard calls")
	mockCombat = false
	st.mouseWatcher:GetScript("OnEvent")(st.mouseWatcher, "PLAYER_REGEN_ENABLED")
	check(kbEnabled == true and propInput == true and combatKbCalls == 0 and combatPropCalls == 0,
		"#810 Bug 3: PLAYER_REGEN_ENABLED arms Escape with SetPropagateKeyboardInput(true) and strictly 0 combat calls total")

	MB.CloseDrawer()
	dr.EnableKeyboard = origEnKB
	dr.SetPropagateKeyboardInput = origSetProp
	_G.InCombatLockdown = origInCombat
	app.setMinimized(false)
end

-- 11. Portfolio Liquid Gold vs Inventory + Listed breakdown via Model.PortfolioSeries (UI-031)
do
	local Model = assert(ns.Analytics and ns.Analytics.Model, "ns.Analytics.Model must exist")
	local origPortfolioSeries = Model.PortfolioSeries
	local origCompute = Model.Compute
	local origGetMoney = _G.GetMoney
	local sawPortfolioSeriesCall = false
	local computePortfolioCalls = 0
	local portfolioFilters = nil

	Model.PortfolioSeries = function(filters)
		sawPortfolioSeriesCall = true
		portfolioFilters = filters
		return {
			series = {},
			intraday = {},
			latestTotal = 6211637,
			latestGold = 443739,
			latestItems = 5400000,
			latestListed = 367898,
		}
	end
	Model.Compute = function(viewName, filters)
		if viewName == "portfolio" then
			computePortfolioCalls = computePortfolioCalls + 1
		end
		if origCompute then return origCompute(viewName, filters) end
		return nil
	end

	app.setMinimizedStyle("pill")
	app.setMinimized(true)
	local tel = MB.CollectTelemetry(app)
	check(sawPortfolioSeriesCall and computePortfolioCalls == 0
		and portfolioFilters and portfolioFilters.char == "all" and portfolioFilters.period == "7d" and portfolioFilters.skipIntraday == true,
		"UI-031: CollectTelemetry queries Model.PortfolioSeries({ char = 'all', period = '7d', skipIntraday = true }) with 0 Model.Compute('portfolio') calls")
	check(tel.latestGold == 443739 and tel.latestItems == 5400000 and tel.latestListed == 367898,
		"CollectTelemetry keeps Liquid Gold (44g 37s 39c) distinct from Total Wealth (621g 16s 37c)")

	local st = MB.Ensure(panel, app)
	st.lastTelemetry = tel
	local gt = _G.GameTooltip
	local function findDoubleRight(labelNeedle)
		for _, entry in ipairs(gt._lines or {}) do
			if type(entry) == "table" and stripColors(entry.left or ""):find(labelNeedle, 1, true) then
				return stripColors(entry.right or ""):gsub("|T.-|t", " ")
			end
		end
		return ""
	end
	local iterCount = 0
	for _, ownerBtn in ipairs({ st.pill.wealthHit, st.strip.wealthBox }) do
		iterCount = iterCount + 1
		ownerBtn:GetScript("OnEnter")(ownerBtn)
		local liqStr = findDoubleRight("Liquid Gold:")
		local invStr = findDoubleRight("Inventory + Listed:")
		check(liqStr:find("44", 1, true) ~= nil and liqStr:find("37", 1, true) ~= nil and liqStr:find("39", 1, true) ~= nil
			and liqStr:find("621", 1, true) == nil,
			"Wealth tooltip Liquid Gold shows 44g 37s 39c instead of Total Wealth 621g, got: " .. liqStr)
		check(invStr:find("576", 1, true) ~= nil and invStr:find("78", 1, true) ~= nil and invStr:find("98", 1, true) ~= nil,
			"Wealth tooltip Inventory + Listed shows combined non-zero value 576g 78s 98c, got: " .. invStr)
		check(tooltipContains("Right-click to switch UI style") and not tooltipContains("Drag to move"),
			"Wealth tooltip shows only 'Right-click to switch UI style' without drag text")
		ownerBtn:GetScript("OnLeave")(ownerBtn)
	end
	check(iterCount == 2, "Wealth tooltip loop exercised both st.pill.wealthHit and st.strip.wealthBox (iterCount == 2)")

	-- Fallback when portfolio snapshot values are all zero: Liquid Gold uses GetMoney(), not wealthTotal
	Model.PortfolioSeries = function()
		return { series = {}, intraday = {}, latestTotal = 0, latestGold = 0, latestItems = 0, latestListed = 0 }
	end
	_G.GetMoney = function() return 421509 end
	local telFallback = MB.CollectTelemetry(app)
	check(telFallback.wealthTotal == 7836180 and telFallback.latestGold == 421509,
		"CollectTelemetry falls back to GetMoney() instead of wealthTotal when portfolio fields are zero")

	Model.PortfolioSeries = origPortfolioSeries
	Model.Compute = origCompute
	_G.GetMoney = origGetMoney
	app.setMinimized(false)
end

-- 12. Unit-Frame Circular Medallion Silhouette & Removed Strip Drag Dots
do
	app.setMinimizedStyle("strip")
	app.setMinimized(true)
	local st = MB.Ensure(panel, app)
	check(st.strip.gripDots == nil, "Strip view omits legacy drag grip dots completely")
	check(st.root.barBg ~= nil and st.root.barBg._points and st.root.barBg._points[1][4] == 26,
		"Minimized bar frame background starts inset at x=26 behind circular medallion")
	local baseLvl = st.root.barBg:GetFrameLevel() or 0
	for _, spec in ipairs({
		{ name = "Strip", cr = st.strip.crest, minSz = 56, barH = MB.STRIP_H, hit = st.strip.wealthBox },
		{ name = "Pill",  cr = st.pill.crest,  minSz = 58, barH = MB.PILL_H,  hit = st.pill.wealthHit },
	}) do
		local cr = spec.cr
		check(cr ~= nil and (cr:GetWidth() or 0) == spec.minSz and (cr:GetHeight() or 0) == spec.minSz
			and (cr:GetHeight() or 0) > spec.barH,
			spec.name .. " unit-frame medallion overhangs bar height cleanly")
		check(cr.outerRim ~= nil and cr.ring ~= nil and cr.innerRim ~= nil and cr.shadow ~= nil and cr.icon ~= nil,
			spec.name .. " medallion builds multi-ring unit-frame bezel and portrait icon")
		check(cr.icon:GetTexture() == ns.ADDON_ICON,
			spec.name .. " medallion uses high-res ns.ADDON_ICON logo")
		check((cr:GetFrameLevel() or 0) > baseLvl,
			spec.name .. " medallion sits at higher FrameLevel above barBg")
		check(cr:GetScript("OnEnter") == nil and cr:GetScript("OnLeave") == nil,
			spec.name .. " medallion leaves hover silent without background tooltip")
		local crX = (cr._points and cr._points[1] and cr._points[1][4]) or 0
		local crRight = crX + (cr:GetWidth() or 0)
		local hitX = (spec.hit and spec.hit._points and spec.hit._points[1] and spec.hit._points[1][4]) or 0
		check(hitX > crRight,
			string.format("%s wealth block (%d) clears medallion right edge (%d)", spec.name, hitX, crRight))
	end
	app.setMinimized(false)
end

-- 13. Frameless Strip Tool Icons (Goblin 28x28 skin medallions & Standard hover-only plate)
do
	local function plateShown(plate)
		if not plate then return false end
		if plate.fill and plate.fill.pieces and plate.fill.pieces[1] and plate.fill.pieces[1].IsShown then
			return plate.fill.pieces[1]:IsShown() == true
		end
		if plate._bg and plate._bg.IsShown then return plate._bg:IsShown() == true end
		return false
	end

	local prevSkin = Theme.GetSkin()
	app.setMinimizedStyle("strip")
	app.setMinimized(true)
	local st = MB.Ensure(panel, app)

	Theme.SetSkin("goblin", true)
	for _, btn in ipairs({ st.strip.deBtn, st.strip.buyerBtn, st.strip.taskBtn }) do
		check((btn:GetWidth() or 0) == 30 and not plateShown(btn.plate),
			"Goblin Strip tool icon hides square plate frame at rest")
		check((btn.icon:GetWidth() or 0) == 28 and (btn.icon:GetHeight() or 0) == 28
			and btn.skinHover and btn.skinHover:IsShown(),
			"Goblin Strip tool icon renders frameless 28x28 painted medallion")
	end

	Theme.SetSkin("standard", true)
	for _, btn in ipairs({ st.strip.deBtn, st.strip.buyerBtn, st.strip.taskBtn }) do
		check(not plateShown(btn.plate) and (btn.icon:GetWidth() or 0) == 18 and not btn.skinHover:IsShown(),
			"Standard Strip tool icon hides square plate at rest with 18x18 crisp icon")
		btn:GetScript("OnEnter")(btn)
		check(plateShown(btn.plate), "Standard Strip tool icon shows hover highlight plate on mouseover")
		btn:GetScript("OnLeave")(btn)
		check(not plateShown(btn.plate), "Standard Strip tool icon hides plate again on mouseleave")
	end

	Theme.SetSkin(prevSkin, true)
	app.setMinimized(false)
end

-- 14. Cycle 1 fixes: Classic AH guard, hidden-bar Refresh early-out, drawer-gated collectCartQuickRefreshItems,
--     drag-hover guards, smartTooltipAnchor, CloseDrawer/Hide cleanup, WCAG qrDim text alpha, 99+ cap & font shrink
do
	local st = MB.Ensure(panel, app)

	-- (a) Hidden-bar Refresh early-out marks dirty and skips CollectTelemetry, then flushes on Show
	app.setMinimized(false)
	local origCollectTel = MB.CollectTelemetry
	local telCalls = 0
	MB.CollectTelemetry = function(...)
		telCalls = telCalls + 1
		return origCollectTel(...)
	end
	MB.Refresh()
	check(telCalls == 0 and st.dirty == true,
		"Cycle 1: MinimizedBar.Refresh() early-outs with state.dirty=true when root is hidden")
	st.root:Show()
	check(telCalls == 1 and st.dirty == false,
		"Cycle 1: root:Show() flushes state.dirty via MinimizedBar.Refresh()")
	st.root:Hide()
	MB.CollectTelemetry = origCollectTel

	-- (b) Pill mode skips collectCartQuickRefreshItems() while drawer is closed, runs when drawer opens
	app.setMinimizedStyle("pill")
	app.setMinimized(true)
	local origCollectQR = app.collectCartQuickRefreshItems
	local qrCollectCalls = 0
	app.collectCartQuickRefreshItems = function()
		qrCollectCalls = qrCollectCalls + 1
		return origCollectQR()
	end
	MB.CloseDrawer()
	MB.Refresh()
	check(qrCollectCalls == 0, "Cycle 1: Pill mode skips collectCartQuickRefreshItems() when drawer is closed")
	MB.OpenDrawer()
	check(qrCollectCalls >= 1, "Cycle 1: Pill mode calls collectCartQuickRefreshItems() when drawer opens")
	app.collectCartQuickRefreshItems = origCollectQR

	-- (c) Classic AH (MarketScan.IsAHOpen returns true, false) dims quickRefreshCartBtn & explains modern AH required
	local origIsAHOpen = ns.MarketScan and ns.MarketScan.IsAHOpen
	if ns.MarketScan then
		ns.MarketScan.IsAHOpen = function() return true, false end
	end
	MB.Refresh()
	check(st.lastTelemetry and st.lastTelemetry.ahOpen == false and st.lastTelemetry.ahRawOpen == true and st.lastTelemetry.ahModern == false,
		"Cycle 1: Classic AH reports ahOpen=false, ahRawOpen=true, ahModern=false")
	check(st.drawer.quickRefreshCartBtn._qrDim == true,
		"Cycle 1: Classic AH keeps Drawer quickRefreshCartBtn dimmed")
	local qrFsA = (st.drawer.quickRefreshCartBtn.fs._textColor and st.drawer.quickRefreshCartBtn.fs._textColor[4]) or 1
	local qrMetaA = (st.drawer.quickRefreshCartBtn.metaFs._textColor and st.drawer.quickRefreshCartBtn.metaFs._textColor[4]) or 1
	check(qrFsA == 1.0 and qrMetaA == 1.0,
		"Cycle 1: Dimmed Quick Refresh text keeps alpha 1.0 for WCAG contrast (icons dim only)")
	st.drawer.quickRefreshCartBtn:GetScript("OnEnter")(st.drawer.quickRefreshCartBtn)
	check(tooltipContains("Quick Refresh requires the modern Auction House."),
		"Cycle 1: Classic AH Quick Refresh tooltip states modern Auction House is required")
	st.drawer.quickRefreshCartBtn:GetScript("OnLeave")(st.drawer.quickRefreshCartBtn)
	if ns.MarketScan then
		ns.MarketScan.IsAHOpen = origIsAHOpen
	end

	-- (d) smartTooltipAnchor flips Pill controls to ANCHOR_TOP while drawer is open below Pill, and near bottom edge
	local lastAnchor = nil
	local origSetOwner = _G.GameTooltip.SetOwner
	_G.GameTooltip.SetOwner = function(self, owner, anchor, ...)
		lastAnchor = anchor
		return origSetOwner(self, owner, anchor, ...)
	end
	st.drawer._flippedUp = false
	st.pill.toolsBtn:GetScript("OnEnter")(st.pill.toolsBtn)
	check(lastAnchor == "ANCHOR_TOP",
		"Cycle 1: Pill toolsBtn tooltip flips to ANCHOR_TOP while Drawer is open below Pill")
	-- CloseDrawer clears _hovered and hides tooltip
	MB.CloseDrawer()
	check(st.pill.toolsBtn._hovered == false and not _G.GameTooltip:IsShown(),
		"Cycle 1: CloseDrawer clears _hovered states and hides GameTooltip")
	-- Near bottom screen edge (<180px) flips to ANCHOR_TOP even when drawer closed
	local origGetBottom = st.pill.cartBtn.GetBottom
	st.pill.cartBtn.GetBottom = function() return 80 end
	st.pill.cartBtn:GetScript("OnEnter")(st.pill.cartBtn)
	check(lastAnchor == "ANCHOR_TOP",
		"Cycle 1: Near screen bottom (<180px) tooltip flips to ANCHOR_TOP")
	MB.Hide()
	check(st.pill.cartBtn._hovered == false and not _G.GameTooltip:IsShown(),
		"Cycle 1: MinimizedBar.Hide() clears _hovered states and hides GameTooltip")
	st.pill.cartBtn.GetBottom = origGetBottom
	_G.GameTooltip.SetOwner = origSetOwner

	-- (e) Drag-hover guard skips ApplyTheme() on hover handlers while dragging panel
	app.setMinimized(true)
	local origIsDragging = ns.Window and ns.Window.IsDragging
	local origApplyTheme = MB.ApplyTheme
	local themeCallsDuringDrag = 0
	if ns.Window then ns.Window.IsDragging = function() return true end end
	MB.ApplyTheme = function(...)
		themeCallsDuringDrag = themeCallsDuringDrag + 1
		return origApplyTheme(...)
	end
	st.pill.cartBtn:GetScript("OnEnter")(st.pill.cartBtn)
	st.pill.cartBtn:GetScript("OnLeave")(st.pill.cartBtn)
	st.pill.refreshBtn:GetScript("OnEnter")(st.pill.refreshBtn)
	st.pill.refreshBtn:GetScript("OnLeave")(st.pill.refreshBtn)
	st.pill.toolsBtn:GetScript("OnEnter")(st.pill.toolsBtn)
	st.pill.toolsBtn:GetScript("OnLeave")(st.pill.toolsBtn)
	check(themeCallsDuringDrag == 0, "Cycle 1: Hover handlers skip ApplyTheme() while panel is dragging")
	MB.ApplyTheme = origApplyTheme
	if ns.Window then ns.Window.IsDragging = origIsDragging end

	-- (f) 99+ cap on cartCount >= 100 and widened 22x15 badges + adaptive font shrink on Coin Icons
	local origBasket = app.ui._basketSummary
	local origTaskFn = app.orderFlow.GetTaskListBadgeCount
	local origFmtCompact = ns.FormatMoneyCompact
	app.ui._basketSummary = { count = 142, spend = 99999999, unpriced = 0 }
	app.orderFlow.GetTaskListBadgeCount = function() return 120 end
	ns.FormatMoneyCompact = function() return "12345|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t 67|TInterface\\MoneyFrame\\UI-SilverIcon:12:12|t" end
	MB.Refresh()
	check(st.pill.cartBtn.cntPill.fs:GetText() == "99+" and (st.pill.cartBtn.cntPill:GetWidth() or 0) == 22,
		"Cycle 1: Pill cart count >= 100 caps at '99+' with 22px pill width")
	check(st.pill.toolsBtn.badge.fs:GetText() == "99+" and (st.pill.toolsBtn.badge:GetWidth() or 0) == 22,
		"Cycle 1: Pill toolsBtn badge >= 100 caps at '99+' with 22x15 badge size")
	check(st.pill.wealthFs._mmAdaptiveSize == 10,
		"Cycle 1: Pill wealthFs steps down 1pt (11 -> 10) for Coin Icon / long currency string")
	-- Cycle 2: Pill wealthFs steps to 9pt for very wide Coin Icon strings, and Drawer telCard metrics adapt to 10pt
	ns.FormatMoneyCompact = function() return "123,456|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t 78|TInterface\\MoneyFrame\\UI-SilverIcon:12:12|t 90|TInterface\\MoneyFrame\\UI-CopperIcon:12:12|t" end
	MB.OpenDrawer()
	check(st.pill.wealthFs._mmAdaptiveSize == 9,
		"Cycle 2: Pill wealthFs steps down to 9pt for very wide Coin Icon string")
	check(st.drawer.metrics.wealth.valueFs._mmAdaptiveSize == 10,
		"Cycle 2: Pill Drawer telCard wealth metric adapts to 10pt for wide Coin Icon string")
	MB.CloseDrawer()
	ns.FormatMoneyCompact = origFmtCompact
	app.ui._basketSummary = origBasket
	app.orderFlow.GetTaskListBadgeCount = origTaskFn

	-- Cycle 2 / UI-031: CollectTelemetry queries Model.PortfolioSeries once and forwards pf as 4th arg to BuildWealthChartSeries
	do
		local Model = ns.Analytics and ns.Analytics.Model
		local Brief = ns.DashboardBrief
		if Model and Brief then
			local origPS = Model.PortfolioSeries
			local origSeries = Brief.BuildWealthChartSeries
			local pfCalls, got4thArg = 0, nil
			local fakePf = { series = {}, intraday = {}, latestTotal = 550000, latestGold = 150000, latestItems = 300000, latestListed = 100000 }
			Model.PortfolioSeries = function()
				pfCalls = pfCalls + 1
				return fakePf
			end
			Brief.BuildWealthChartSeries = function(bucket, win, econ, pfArg)
				got4thArg = pfArg
				return { latestTotal = 550000, change24h = 25000, points = { 525000, 550000 } }
			end
			MB.CollectTelemetry(app)
			check(pfCalls == 1 and got4thArg == fakePf,
				"Cycle 2 / UI-031: CollectTelemetry queries PortfolioSeries once and passes pf as 4th arg to BuildWealthChartSeries")
			Model.PortfolioSeries = origPS
			Brief.BuildWealthChartSeries = origSeries
		end
	end

	-- Cycle 2: MinimizedBar.Show() with state.dirty=true runs Refresh() strictly once (no double refresh)
	do
		app.setMinimized(false)
		st.dirty = true
		local origRef = MB.Refresh
		local refCalls = 0
		MB.Refresh = function(...)
			refCalls = refCalls + 1
			return origRef(...)
		end
		MB.Show(panel, app)
		check(refCalls == 1 and st.dirty == false,
			"Cycle 2: MinimizedBar.Show() clears dirty before root:Show() and runs Refresh() strictly once, got " .. tostring(refCalls))
		MB.Refresh = origRef
	end

	-- Cycle 2: Live Pill window-control button (closeBtn) uses smartTooltipAnchor (ANCHOR_TOP while Drawer open below)
	do
		app.setMinimizedStyle("pill")
		app.setMinimized(true)
		panel.GetBottom = function() return 600 end
		MB.OpenDrawer()
		local lastAnchor = nil
		local origSetOwner2 = _G.GameTooltip.SetOwner
		_G.GameTooltip.SetOwner = function(self, owner, anchor, ...)
			lastAnchor = anchor
			return origSetOwner2(self, owner, anchor, ...)
		end
		st.pill.closeBtn:GetScript("OnEnter")(st.pill.closeBtn)
		check(lastAnchor == "ANCHOR_TOP",
			"Cycle 2: Live Pill closeBtn window control flips tooltip to ANCHOR_TOP while Drawer is open below, got " .. tostring(lastAnchor))
		st.pill.closeBtn:GetScript("OnLeave")(st.pill.closeBtn)
		_G.GameTooltip.SetOwner = origSetOwner2
		MB.CloseDrawer()
	end

	-- Cycle 2: positionDrawer normalizes bottom with (panel:GetEffectiveScale() / uiScale)
	do
		local origEff = panel.GetEffectiveScale
		local origSc = panel.GetScale
		local origUiEff = _G.UIParent.GetEffectiveScale
		local origBot = panel.GetBottom
		panel.GetEffectiveScale = function() return 0.65 end
		panel.GetScale = function() return 0.5 end
		_G.UIParent.GetEffectiveScale = function() return 0.65 end
		panel.GetBottom = function() return 250 end
		MB.OpenDrawer()
		check(st.drawer._flippedUp == false,
			"Cycle 2: positionDrawer normalizes bottom via EffectiveScale/uiScale (250*1.0 clears 226 -> downward)")
		MB.CloseDrawer()
		panel.GetEffectiveScale = origEff
		panel.GetScale = origSc
		_G.UIParent.GetEffectiveScale = origUiEff
		panel.GetBottom = origBot
	end

	app.setMinimized(false)
end

---------------------------------------------------------------------------------------------------
-- 15. Feature 1: Persistent Foreground & Escape-Proof Minimized Bar
---------------------------------------------------------------------------------------------------
do
	check(type(app.getMinimizedAlwaysOnTop) == "function" and type(app.setMinimizedAlwaysOnTop) == "function",
		"Feature 1: app.getMinimizedAlwaysOnTop and app.setMinimizedAlwaysOnTop exposed")
	check(type(app.syncPanelEscapeBehavior) == "function",
		"Feature 1: app.syncPanelEscapeBehavior exposed")

	local function countSpecialFrames(name)
		local cnt = 0
		for _, v in ipairs(_G.UISpecialFrames or {}) do
			if v == name then cnt = cnt + 1 end
		end
		return cnt
	end

	local panelName = panel:GetName()
	check(panelName == "MerchantMasterPanel", "Feature 1: panel:GetName() is MerchantMasterPanel")

	-- Wrap SetFrameStrata / GetFrameStrata / SetClampedToScreen on panel so strata & clamp transitions are verified deterministically
	local origSetStrata = panel.SetFrameStrata
	local origGetStrata = panel.GetFrameStrata
	local origSetClamped = panel.SetClampedToScreen
	local curStrata = "MEDIUM"
	local clampedCalls = 0
	local lastClamped = nil
	panel.SetFrameStrata = function(self, s)
		curStrata = s
		if origSetStrata then return origSetStrata(self, s) end
	end
	panel.GetFrameStrata = function()
		return curStrata
	end
	panel.SetClampedToScreen = function(self, v)
		clampedCalls = clampedCalls + 1
		lastClamped = v
		if origSetClamped then return origSetClamped(self, v) end
	end
	panel._mmBaseStrata = nil

	-- Default is false
	MerchantMasterDB.minimizedAlwaysOnTop = nil
	check(app.getMinimizedAlwaysOnTop() == false, "Feature 1: default minimizedAlwaysOnTop is false")
	app.setMinimizedAlwaysOnTop(false)
	check(MerchantMasterDB.minimizedAlwaysOnTop == false and app.getMinimizedAlwaysOnTop() == false,
		"Feature 1: setMinimizedAlwaysOnTop(false) persists boolean false")

	-- Unpinned minimized stays in UISpecialFrames and keeps MEDIUM strata
	app.setTab("dashboard")
	app.setMinimizedStyle("strip")
	panel:Show()
	app.setMinimized(true)
	check(countSpecialFrames(panelName) == 1 and curStrata == "MEDIUM",
		"Feature 1: unpinned minimized bar keeps MerchantMasterPanel once in UISpecialFrames and MEDIUM strata")

	-- Pinning while minimized removes from UISpecialFrames, elevates strata to HIGH (saving MEDIUM once), and clamps to screen
	clampedCalls = 0
	app.setMinimizedAlwaysOnTop(true)
	check(MerchantMasterDB.minimizedAlwaysOnTop == true and app.getMinimizedAlwaysOnTop() == true,
		"Feature 1: setMinimizedAlwaysOnTop(true) persists true")
	check(countSpecialFrames(panelName) == 0,
		"Feature 1: pinned minimized bar removes MerchantMasterPanel from UISpecialFrames (Esc-proof)")
	check(panel._mmBaseStrata == "MEDIUM" and curStrata == "HIGH",
		"Feature 1: pinned minimized bar stores base strata MEDIUM once and elevates panel to HIGH, got " .. tostring(curStrata))
	check(clampedCalls >= 1 and lastClamped == true,
		"Feature 1: pinned minimized bar calls panel:SetClampedToScreen(true)")

	-- Expanding to full window restores UISpecialFrames (once) and MEDIUM strata while keeping setting true
	app.setMinimized(false)
	check(countSpecialFrames(panelName) == 1 and curStrata == "MEDIUM" and app.getMinimizedAlwaysOnTop() == true,
		"Feature 1: restoring full window returns panel once to UISpecialFrames and MEDIUM strata without clearing setting")

	-- Re-minimizing re-applies HIGH strata and removes from UISpecialFrames
	app.setMinimized(true)
	check(countSpecialFrames(panelName) == 0 and curStrata == "HIGH",
		"Feature 1: re-minimizing while pinned removes from UISpecialFrames and elevates strata to HIGH")

	-- Switching to bags mode while pinned & minimized restores UISpecialFrames & MEDIUM strata
	app.setTab("bags")
	check(countSpecialFrames(panelName) == 1 and curStrata == "MEDIUM",
		"Feature 1: bags mode restores panel once to UISpecialFrames and MEDIUM strata")
	app.setTab("dashboard")
	app.setMinimized(true)
	check(countSpecialFrames(panelName) == 0 and curStrata == "HIGH",
		"Feature 1: returning to minimized dashboard re-applies Esc-proof HIGH strata")

	-- Strip s.pinBtn click toggle, tooltip, and active highlight across Apple Glass (dark/light) & Baron (goblin)
	local st = MB.GetState()
	check(st.strip and st.strip.pinBtn ~= nil and st.pill and st.pill.pinBtn ~= nil,
		"Feature 1: both Strip (s.pinBtn) and Pill (p.pinBtn) create pin toggle buttons")
	trackPlateFill(st.strip.pinBtn.plate)
	trackPlateFill(st.pill.pinBtn.plate)

	-- Hover pinned Strip pinBtn -> shows Pinned tooltip
	st.strip.pinBtn:GetScript("OnEnter")(st.strip.pinBtn)
	check(tooltipContains("Pinned in Foreground (Esc-Proof)"),
		"Feature 1: pinned Strip pinBtn tooltip reads 'Pinned in Foreground (Esc-Proof)'")
	-- Click Strip pinBtn while hovered -> unpins, restores UISpecialFrames & MEDIUM, refreshes tooltip live
	st.strip.pinBtn:Click("LeftButton")
	check(app.getMinimizedAlwaysOnTop() == false and st.strip.pinBtn._pinned == false
		and countSpecialFrames(panelName) == 1 and curStrata == "MEDIUM",
		"Feature 1: clicking Strip pinBtn toggles off, restores UISpecialFrames once, and restores MEDIUM strata")
	check(tooltipContains("Pin in Foreground (Ignore Esc)"),
		"Feature 1: unpinned Strip pinBtn tooltip updates live to 'Pin in Foreground (Ignore Esc)'")
	st.strip.pinBtn:GetScript("OnLeave")(st.strip.pinBtn)

	-- Click Strip pinBtn again -> pins back on
	st.strip.pinBtn:Click("LeftButton")
	check(app.getMinimizedAlwaysOnTop() == true and st.strip.pinBtn._pinned == true
		and countSpecialFrames(panelName) == 0 and curStrata == "HIGH",
		"Feature 1: clicking Strip pinBtn toggles back on, removes from UISpecialFrames, and sets HIGH strata")

	-- Active highlight verified across Standard Dark, Standard Light, and Goblin (Baron)
	local prevSkin = Theme.GetSkin()
	for _, spec in ipairs({
		{ skin = "standard", mode = "dark" },
		{ skin = "standard", mode = "light" },
		{ skin = "goblin", mode = "dark" },
	}) do
		app.applyUiSkin(spec.skin)
		if spec.skin == "standard" then Theme.SetMode(spec.mode) end
		app.setMinimizedAlwaysOnTop(true)
		local pinnedFill = st.strip.pinBtn.plate._lastFill
		app.setMinimizedAlwaysOnTop(false)
		local unpinnedFill = st.strip.pinBtn.plate._lastFill
		check(pinnedFill ~= nil and unpinnedFill ~= nil
			and (pinnedFill[1] ~= unpinnedFill[1] or pinnedFill[2] ~= unpinnedFill[2] or pinnedFill[3] ~= unpinnedFill[3]),
			string.format("Feature 1: Strip pinBtn active highlight differs from unpinned fill in %s-%s", spec.skin, spec.mode))
	end
	Theme.SetSkin(prevSkin, true)

	-- Pill p.pinBtn click toggle, tooltip, and Drawer Escape handling while pinned
	app.setMinimizedStyle("pill")
	app.setMinimized(true)
	st.pill.pinBtn:GetScript("OnEnter")(st.pill.pinBtn)
	check(tooltipContains("Pin in Foreground (Ignore Esc)"),
		"Feature 1: unpinned Pill pinBtn tooltip reads 'Pin in Foreground (Ignore Esc)'")
	st.pill.pinBtn:Click("LeftButton")
	check(app.getMinimizedAlwaysOnTop() == true and st.pill.pinBtn._pinned == true
		and countSpecialFrames(panelName) == 0 and curStrata == "HIGH",
		"Feature 1: clicking Pill pinBtn toggles on, removes from UISpecialFrames, and sets HIGH strata")
	check(tooltipContains("Pinned in Foreground (Esc-Proof)"),
		"Feature 1: pinned Pill pinBtn tooltip updates live to 'Pinned in Foreground (Esc-Proof)'")
	st.pill.pinBtn:GetScript("OnLeave")(st.pill.pinBtn)

	-- Pill Drawer Escape closes ONLY the drawer, NOT the pinned minimized bar
	panel.GetBottom = function() return 600 end
	st.pill.toolsBtn:Click("LeftButton")
	check(MB.IsDrawerShown() == true and panel:IsShown() and st.root:IsShown(),
		"Feature 1: Pill Drawer opens cleanly while pinned")
	st.drawer:GetScript("OnKeyDown")(st.drawer, "ESCAPE")
	check(not MB.IsDrawerShown() and panel:IsShown() and st.root:IsShown()
		and app._minimized == true and countSpecialFrames(panelName) == 0 and curStrata == "HIGH",
		"Feature 1: ESC closes ONLY the Pill Drawer and keeps pinned minimized bar visible & Esc-proof")

	-- Explicit X close hides panel for current session WITHOUT clearing minimizedAlwaysOnTop
	st.pill.closeBtn:Click("LeftButton")
	check(not panel:IsShown() and MerchantMasterDB.minimizedAlwaysOnTop == true and app.getMinimizedAlwaysOnTop() == true,
		"Feature 1: explicit X close hides panel without clearing MerchantMasterDB.minimizedAlwaysOnTop")

	-- Console Appearance toggle button wiring & label sync
	panel:Show()
	app.setMinimized(false)
	app.setTab("console_ui")
	local uv2 = ns.UIConsole and ns.UIConsole._state and ns.UIConsole._state.uiView
	check(uv2 and uv2.minAlwaysOnTopBtn ~= nil, "Feature 1: Console Appearance minAlwaysOnTopBtn exists")
	check(uv2.minAlwaysOnTopBtn.fs:GetText() == "Keep Minimized Bar Always On Top (Esc-proof): ON",
		"Feature 1: Console toggle reflects ON state, got: " .. tostring(uv2.minAlwaysOnTopBtn.fs:GetText()))
	uv2.minAlwaysOnTopBtn:Click("LeftButton")
	check(app.getMinimizedAlwaysOnTop() == false
		and uv2.minAlwaysOnTopBtn.fs:GetText() == "Keep Minimized Bar Always On Top (Esc-proof): OFF",
		"Feature 1: clicking Console toggle switches setting OFF and updates label")
	uv2.minAlwaysOnTopBtn:Click("LeftButton")
	check(app.getMinimizedAlwaysOnTop() == true
		and uv2.minAlwaysOnTopBtn.fs:GetText() == "Keep Minimized Bar Always On Top (Esc-proof): ON",
		"Feature 1: clicking Console toggle switches setting ON and updates label")

	-- PLAYER_LOGIN auto-show when minimizedAlwaysOnTop == true (and combat guard!)
	local origInCombatLogin = _G.InCombatLockdown
	app.setTab("dashboard")
	app.setMinimized(false)
	panel:Hide()
	MerchantMasterDB.minimizedAlwaysOnTop = true
	_G.InCombatLockdown = function() return true end
	fireEvent("PLAYER_LOGIN")
	check(not panel:IsShown() and not app._minimized,
		"Feature 1: PLAYER_LOGIN skips auto-show during InCombatLockdown()")

	_G.InCombatLockdown = function() return false end
	fireEvent("PLAYER_LOGIN")
	check(panel:IsShown() and app._minimized == true and st.root:IsShown()
		and countSpecialFrames(panelName) == 0 and curStrata == "HIGH",
		"Feature 1: PLAYER_LOGIN auto-shows panel minimized, removes from UISpecialFrames, and sets HIGH strata when pinned")

	-- PLAYER_LOGIN does NOT auto-show when minimizedAlwaysOnTop == false
	app.setMinimizedAlwaysOnTop(false)
	app.setMinimized(false)
	panel:Hide()
	fireEvent("PLAYER_LOGIN")
	check(not panel:IsShown(),
		"Feature 1: PLAYER_LOGIN leaves panel hidden when minimizedAlwaysOnTop is false")
	_G.InCombatLockdown = origInCombatLogin

	-- Zero-overlap & >= 3px gap geometry check across ALL sibling controls in Strip AND Pill
	local function checkOrderedRow(label, barW, items)
		for i = 1, #items do
			local it = items[i]
			local _, _, _, x = it.f:GetPoint(1)
			local w = it.f:GetWidth() or 0
			local right = (x or 0) + w
			check(w > 0, label .. ": " .. it.name .. " has positive width")
			if i > 1 then
				local prev = items[i - 1]
				local _, _, _, px = prev.f:GetPoint(1)
				local pRight = (px or 0) + (prev.f:GetWidth() or 0)
				local gap = (x or 0) - pRight
				check(gap >= 3,
					string.format("%s: %s (left=%d) clears %s (right=%d) with >= 3px gap (got %dpx)",
						label, it.name, x or 0, prev.name, pRight, gap))
			end
			if i == #items then
				local margin = barW - right
				check(margin >= 10,
					string.format("%s: %s right edge (%d) stays inside bar (%d) with >= 10px margin (got %dpx)",
						label, it.name, right, barW, margin))
			end
		end
	end

	checkOrderedRow("Strip", MB.STRIP_W, {
		{ name = "crest",      f = st.strip.crest },
		{ name = "wealthBox",  f = st.strip.wealthBox },
		{ name = "div1",       f = st.strip.div1 },
		{ name = "deBtn",      f = st.strip.deBtn },
		{ name = "buyerBtn",   f = st.strip.buyerBtn },
		{ name = "taskBtn",    f = st.strip.taskBtn },
		{ name = "cartBtn",    f = st.strip.cartBtn },
		{ name = "div2",       f = st.strip.div2 },
		{ name = "ahBox",      f = st.strip.ahBox },
		{ name = "pinBtn",     f = st.strip.pinBtn },
		{ name = "opacityBtn", f = st.strip.opacityBtn },
		{ name = "restoreBtn", f = st.strip.restoreBtn },
		{ name = "closeBtn",   f = st.strip.closeBtn },
	})

	checkOrderedRow("Pill", MB.PILL_W, {
		{ name = "crest",      f = st.pill.crest },
		{ name = "wealthHit",  f = st.pill.wealthHit },
		{ name = "div1",       f = st.pill.div1 },
		{ name = "cartBtn",    f = st.pill.cartBtn },
		{ name = "ahBox",      f = st.pill.ahBox },
		{ name = "toolsBtn",   f = st.pill.toolsBtn },
		{ name = "pinBtn",     f = st.pill.pinBtn },
		{ name = "opacityBtn", f = st.pill.opacityBtn },
		{ name = "restoreBtn", f = st.pill.restoreBtn },
		{ name = "closeBtn",   f = st.pill.closeBtn },
	})

	-- Clean up mocks and restore defaults
	panel.SetFrameStrata = origSetStrata
	panel.GetFrameStrata = origGetStrata
	panel.SetClampedToScreen = origSetClamped
	app.setMinimizedAlwaysOnTop(false)
	app.setMinimized(false)
end

-- Cycle 3 #15: Throttle AH scan-page telemetry bursts & avoid 1:1 full ApplyTheme() per AH scan page
do
	local st = MB.Ensure(panel, app)
	panel:Show()
	app.setMinimizedStyle("strip")
	app.setMinimized(true)

	local origGetTime = _G.GetTime
	local mockT = 5000.0
	_G.GetTime = function() return mockT end

	local origGetState = ns.MarketScan and ns.MarketScan.GetState
	local origCollectTel = MB.CollectTelemetry
	local origApplyTheme = MB.ApplyTheme
	local telCalls, themeCalls = 0, 0
	if ns.MarketScan then
		ns.MarketScan.GetState = function() return { active = true, scanned = 10, total = 50 } end
	end
	MB.CollectTelemetry = function(...)
		telCalls = telCalls + 1
		return origCollectTel(...)
	end
	MB.ApplyTheme = function(...)
		themeCalls = themeCalls + 1
		return origApplyTheme(...)
	end

	-- First page starts scanning (not yet scanning -> runs full telemetry once, targeted chrome sync without full ApplyTheme)
	MB.Refresh()
	local telAfterStart = telCalls
	local themeAfterStart = themeCalls
	-- Simulate 8 rapid AH scan page callbacks within 0.08s
	for i = 1, 8 do
		mockT = mockT + 0.01
		MB.Refresh()
	end
	check(telCalls == telAfterStart,
		string.format("#15: 8 rapid AH scan page refreshes throttle CollectTelemetry (expected %d, got %d)", telAfterStart, telCalls))
	check(themeCalls == themeAfterStart and themeAfterStart == 0,
		string.format("#15: AH scan page refreshes perform 0 full ApplyTheme() restyles (got %d)", themeCalls))
	check(st.strip.ahBox.fs:GetText() == "Scanning",
		"#15: Throttled scan-page refresh keeps strip ahBox label synced to 'Scanning'")

	-- Standalone RefreshAHStatus updates AH status without running CollectTelemetry or full ApplyTheme
	local beforeAhTel, beforeAhTheme = telCalls, themeCalls
	MB.RefreshAHStatus()
	check(telCalls == beforeAhTel and themeCalls == beforeAhTheme,
		"#15: RefreshAHStatus updates AH status with 0 CollectTelemetry and 0 full ApplyTheme calls")

	if ns.MarketScan then ns.MarketScan.GetState = origGetState end
	MB.CollectTelemetry = origCollectTel
	MB.ApplyTheme = origApplyTheme
	_G.GetTime = origGetTime
	app.setMinimized(false)
end

-- Cycle 4: 60s Visible-Only Minimized Redraw & Passive Event Suppression
do
	local origGetTime60 = _G.GetTime
	local mockT60 = 6000.0
	_G.GetTime = function() return mockT60 end

	app.setMinimizedStyle("strip")
	app.panel:Show()
	app.setTab("dashboard")
	app.setMinimized(true)
	app._minimizedDirty = nil
	local st60 = MB.GetState()
	st60.dirty = false

	local minRefCalls, minAhStatusCalls, minTelCalls, fullLayoutCalls = 0, 0, 0, 0
	local origMinRef60 = MB.Refresh
	local origMinAh60 = MB.RefreshAHStatus
	local origTel60 = MB.CollectTelemetry
	local origLayout60 = app.layoutWindow
	MB.Refresh = function(...) minRefCalls = minRefCalls + 1; return origMinRef60(...) end
	MB.RefreshAHStatus = function(...) minAhStatusCalls = minAhStatusCalls + 1; return origMinAh60(...) end
	MB.CollectTelemetry = function(...) minTelCalls = minTelCalls + 1; return origTel60(...) end
	app.layoutWindow = function(...) fullLayoutCalls = fullLayoutCalls + 1; return origLayout60(...) end

	-- 1. app.refresh() while minimized updates only the visible minimized bar ONCE (no full-panel layout/chrome rebuild)
	app.refresh()
	check(minRefCalls == 1 and fullLayoutCalls == 0,
		string.format("60s-min: app.refresh() calls MinimizedBar.Refresh once (%d) and skips hidden layout (%d)", minRefCalls, fullLayoutCalls))

	-- 2. Passive background refreshes while minimized do NOT redraw; they mark dirty for the 60s tick
	minRefCalls = 0
	for _, rsn in ipairs({ "bags", "prices", "ownership", "currency" }) do
		app.scheduleRefresh(rsn)
	end
	check(app._minimizedDirty == true and st60.dirty == true and minRefCalls == 0,
		"60s-min: passive scheduleRefresh calls mark dirty and trigger 0 immediate redraws while minimized")

	-- 3. AH scan progress while minimized routes to light RefreshAHStatus with 0 full CollectTelemetry calls
	local telBeforeScan = minTelCalls
	app.updateScanChrome({ active = true, page = 3, matchedCount = 10 })
	check(minAhStatusCalls == 1 and minTelCalls == telBeforeScan and fullLayoutCalls == 0,
		"60s-min: updateScanChrome routes through RefreshAHStatus with 0 CollectTelemetry and 0 full layout")

	-- 4. Single 60s tick refreshes ONLY the visible minimized bar and clears _minimizedDirty
	minRefCalls = 0
	app.tickSnapshotFreshnessWatcher()
	check(minRefCalls == 1 and app._minimizedDirty == nil and fullLayoutCalls == 0,
		"60s-min: 60s watcher redraws minimized bar once and clears _minimizedDirty")

	-- 5. Restoring full window runs 1 app.refresh() and lays out full window cleanly
	local unminRefreshCalls = 0
	local origRefresh60 = app.refresh
	app.refresh = function(...) unminRefreshCalls = unminRefreshCalls + 1; return origRefresh60(...) end
	app.setMinimized(false)
	app.refresh = origRefresh60
	check(unminRefreshCalls == 1 and fullLayoutCalls >= 1,
		string.format("60s-min: un-minimizing restores full window with 1 refresh (ref=%d, layout=%d)", unminRefreshCalls, fullLayoutCalls))

	MB.Refresh = origMinRef60
	MB.RefreshAHStatus = origMinAh60
	MB.CollectTelemetry = origTel60
	app.layoutWindow = origLayout60
	_G.GetTime = origGetTime60
	app.panel:Hide()
end

-- UI-004 & UI-008: Direct MinimizedBar.Sync preserves saved window dimensions; ahBox Button OnClick guards drag
do
	local winCtrl = app.ui and app.ui.winChrome and app.ui.winChrome.window
	MerchantMasterDB.window = MerchantMasterDB.window or {}
	MerchantMasterDB.window.width, MerchantMasterDB.window.height = 1640, 880
	if winCtrl and winCtrl.SetCompact then winCtrl:SetCompact(false) end
	panel._mmMinimized = false
	MB.SetStyle("strip")
	MB.Sync(panel, app)
	check(panel._mmMinimized == true and (not winCtrl or winCtrl.compact == true),
		"UI-004: Direct MinimizedBar.Sync enforces panel._mmMinimized and winChrome.window:SetCompact(true)")
	check(MerchantMasterDB.window.width == 1640 and MerchantMasterDB.window.height == 880,
		"UI-004: Direct MinimizedBar.Sync does not clobber saved window dimensions to 1320x730")
	if winCtrl and winCtrl.SetCompact then winCtrl:SetCompact(false) end
	panel._mmMinimized = false
	MB.Hide()

	local st8 = MB.Ensure(panel, app)
	check(st8.strip.ahBox:GetScript("OnClick") ~= nil and st8.strip.ahBox:GetScript("OnMouseUp") == nil,
		"UI-008: Strip ahBox is a Button using OnClick (no raw OnMouseUp)")
	check(st8.pill.ahBox:GetScript("OnClick") ~= nil and st8.pill.ahBox:GetScript("OnMouseUp") == nil,
		"UI-008: Pill ahBox is a Button using OnClick (no raw OnMouseUp)")
	local reloadHits8 = 0
	local origTryReload8 = ns.TrySafeReload
	local origShift8 = _G.IsShiftKeyDown
	ns.TrySafeReload = function() reloadHits8 = reloadHits8 + 1 end
	_G.IsShiftKeyDown = function() return true end
	panel._mmDragging = true
	st8.strip.ahBox:GetScript("OnClick")(st8.strip.ahBox, "LeftButton")
	st8.pill.ahBox:GetScript("OnClick")(st8.pill.ahBox, "LeftButton")
	check(reloadHits8 == 0, "UI-008: ahBox OnClick suppresses TrySafeReload while panel is being dragged")
	panel._mmDragging = false
	st8.strip.ahBox:GetScript("OnClick")(st8.strip.ahBox, "LeftButton")
	check(reloadHits8 == 1, "UI-008: ahBox OnClick triggers TrySafeReload on genuine Shift-click when not dragging")
	ns.TrySafeReload = origTryReload8
	_G.IsShiftKeyDown = origShift8
end

-- Phase 2 (UI-029, UI-030, UI-031, UI-032): visibility gating, targeted hover repaints,
-- PortfolioSeries + telemetry memo + drawer scan throttle, and duplicate ApplyTheme/Refresh removal
do
	local stP2 = MB.Ensure(panel, app)

	-- UI-029: Closing panel leaves root:IsShown()==true, yet OpenDrawer/Refresh/RefreshAHStatus stay gated
	app.setMinimizedStyle("pill")
	panel:Show()
	app.setMinimized(true)
	check(stP2.root:IsShown() and panel:IsShown(), "UI-029: pill bar starts visible")
	stP2.pill.closeBtn:Click("LeftButton")
	check(not panel:IsShown() and stP2.root:IsShown(),
		"UI-029: triggerClose hides panel while root:IsShown() stays true")
	check(MB.OpenDrawer() == false and not MB.IsDrawerShown(),
		"UI-029: OpenDrawer refuses to float drawer while panel is hidden")
	local telClosed, ahClosed = 0, 0
	local origTel29 = MB.CollectTelemetry
	local origAH29 = MB.CollectAHStatus
	MB.CollectTelemetry = function(...) telClosed = telClosed + 1; return origTel29(...) end
	MB.CollectAHStatus = function(...) ahClosed = ahClosed + 1; return origAH29(...) end
	stP2.dirty = false
	MB.Refresh()
	check(telClosed == 0 and stP2.dirty == true,
		"UI-029: Refresh() early-outs with dirty=true and 0 CollectTelemetry when panel is hidden")
	stP2.dirty = false
	MB.RefreshAHStatus()
	check(ahClosed == 0 and stP2.dirty == true,
		"UI-029: RefreshAHStatus() early-outs with dirty=true and 0 CollectAHStatus when panel is hidden")
	-- Also verify IsVisible()==false gate when panel & root are shown
	panel:Show()
	local origRootVis = stP2.root.IsVisible
	stP2.root.IsVisible = function() return false end
	telClosed, ahClosed = 0, 0
	stP2.dirty = false
	check(MB.OpenDrawer() == false and not MB.IsDrawerShown(),
		"UI-029: OpenDrawer returns false when root:IsVisible() is false")
	MB.Refresh()
	MB.RefreshAHStatus()
	check(telClosed == 0 and ahClosed == 0 and stP2.dirty == true,
		"UI-029: Refresh & RefreshAHStatus early-out when root:IsVisible() is false")
	stP2.root.IsVisible = origRootVis
	MB.CollectTelemetry = origTel29
	MB.CollectAHStatus = origAH29

	-- UI-030: Hovering all 17 controls performs 0 full ApplyTheme() calls; ApplyTheme performs 0 root:ClearAllPoints()
	local applyCalls30, clearPtCalls30 = 0, 0
	local origApply30 = MB.ApplyTheme
	local origClearPts30 = stP2.root.ClearAllPoints
	MB.ApplyTheme = function(...) applyCalls30 = applyCalls30 + 1; return origApply30(...) end
	stP2.root.ClearAllPoints = function(self, ...) clearPtCalls30 = clearPtCalls30 + 1; return origClearPts30(self, ...) end

	-- Strip 7 controls
	app.setMinimizedStyle("strip")
	panel:Show()
	app.setMinimized(true)
	applyCalls30 = 0
	for _, btn in ipairs({
		stP2.strip.deBtn, stP2.strip.buyerBtn, stP2.strip.taskBtn,
		stP2.strip.cartBtn, stP2.strip.ahBox, stP2.strip.refreshBtn, stP2.strip.pinBtn,
	}) do
		btn:GetScript("OnEnter")(btn)
		btn:GetScript("OnLeave")(btn)
	end
	check(applyCalls30 == 0,
		"UI-030: Hovering all 7 Strip controls executes 0 full MinimizedBar.ApplyTheme() calls (got " .. tostring(applyCalls30) .. ")")

	-- Pill 5 controls + Drawer 5 controls
	app.setMinimizedStyle("pill")
	app.setMinimized(true)
	MB.OpenDrawer()
	applyCalls30 = 0
	for _, btn in ipairs({
		stP2.pill.cartBtn, stP2.pill.ahBox, stP2.pill.refreshBtn, stP2.pill.toolsBtn, stP2.pill.pinBtn,
		stP2.drawer.deBtn, stP2.drawer.buyerBtn, stP2.drawer.taskBtn, stP2.drawer.sniperBtn, stP2.drawer.quickRefreshCartBtn,
	}) do
		btn:GetScript("OnEnter")(btn)
		btn:GetScript("OnLeave")(btn)
	end
	check(applyCalls30 == 0,
		"UI-030: Hovering all 10 Pill + Drawer controls executes 0 full MinimizedBar.ApplyTheme() calls (got " .. tostring(applyCalls30) .. ")")

	clearPtCalls30 = 0
	origApply30()
	check(clearPtCalls30 == 0,
		"UI-030: MinimizedBar.ApplyTheme() performs 0 root:ClearAllPoints() calls (got " .. tostring(clearPtCalls30) .. ")")
	MB.CloseDrawer()
	MB.ApplyTheme = origApply30
	stP2.root.ClearAllPoints = origClearPts30

	-- UI-031: CollectTelemetry memoization + drawer-open Cart Quick Refresh scan throttle
	do
		local Model = ns.Analytics and ns.Analytics.Model
		local Brief = ns.DashboardBrief
		local origPS31 = Model.PortfolioSeries
		local origW31 = Brief.BuildWealthChartSeries
		local origS31 = Brief.ComputeAHSalesSummary
		local origGM31 = _G.GetMoney
		local pfHits, wHits, sHits = 0, 0, 0
		local mockGold31 = 250000
		_G.GetMoney = function() return mockGold31 end
		Model.PortfolioSeries = function(f)
			pfHits = pfHits + 1
			return { series = {}, intraday = {}, latestTotal = mockGold31, latestGold = mockGold31, latestItems = 0, latestListed = 0 }
		end
		Brief.BuildWealthChartSeries = function()
			wHits = wHits + 1
			return { latestTotal = mockGold31, change24h = 10000, points = { mockGold31 - 10000, mockGold31 } }
		end
		Brief.ComputeAHSalesSummary = function()
			sHits = sHits + 1
			return { todayProfit = 5000, todaySalesCount = 1 }
		end

		MB.InvalidateTelemetryCache()
		local t1 = MB.CollectTelemetry(app)
		local t2 = MB.CollectTelemetry(app)
		local t3 = MB.CollectTelemetry(app)
		check(pfHits == 1 and wHits == 1 and sHits == 1 and t1.wealthTotal == 250000 and t3.wealthTotal == 250000,
			string.format("UI-031: Repeated CollectTelemetry hits memo cache (pf=%d, w=%d, s=%d)", pfHits, wHits, sHits))

		-- Live UI fields still update on memo hit
		local prevBasket31 = app.ui._basketSummary
		app.ui._basketSummary = { count = 7, spend = 99000, unpriced = 0 }
		local t4 = MB.CollectTelemetry(app)
		check(pfHits == 1 and t4.cartCount == 7 and t4.cartSpend == 99000,
			"UI-031: Memo hit still returns fresh live cartCount/cartSpend without recomputing portfolio")
		app.ui._basketSummary = prevBasket31

		-- Gold change busts memo cache cleanly
		mockGold31 = 260000
		local t5 = MB.CollectTelemetry(app)
		check(pfHits == 2 and wHits == 2 and sHits == 2 and t5.wealthTotal == 260000,
			"UI-031: Money change busts CollectTelemetry memo cache cleanly")

		Model.PortfolioSeries = origPS31
		Brief.BuildWealthChartSeries = origW31
		Brief.ComputeAHSalesSummary = origS31
		_G.GetMoney = origGM31
		MB.InvalidateTelemetryCache()
	end

	-- UI-031 Drawer-open Cart Quick Refresh keeps 0.25s AH_SCAN_TELEMETRY_THROTTLE active
	do
		local origGT31 = _G.GetTime
		local mockT31 = 9000.0
		_G.GetTime = function() return mockT31 end
		local origGetQR31 = ns.MarketScan.GetQuickRefreshState
		local origCollectQR31 = app.collectCartQuickRefreshItems
		local origCollectTel31 = MB.CollectTelemetry
		local origApply31 = MB.ApplyTheme
		local qrState31 = { active = true, scopeKey = "cart", done = 1, total = 6, label = "Shopping Cart" }
		local qrWalkCalls, telBurstCalls, themeBurstCalls = 0, 0, 0
		ns.MarketScan.GetQuickRefreshState = function(sk) return (sk == "cart") and qrState31 or nil end
		app.collectCartQuickRefreshItems = function() qrWalkCalls = qrWalkCalls + 1; return { 1, 2, 3, 4, 5, 6 } end
		MB.CollectTelemetry = function(...) telBurstCalls = telBurstCalls + 1; return origCollectTel31(...) end
		MB.ApplyTheme = function(...) themeBurstCalls = themeBurstCalls + 1; return origApply31(...) end

		app.setMinimizedStyle("pill")
		panel:Show()
		app.setMinimized(true)
		MB.OpenDrawer()
		local telBase, qrBase, themeBase = telBurstCalls, qrWalkCalls, themeBurstCalls
		for step = 2, 6 do
			mockT31 = mockT31 + 0.02
			qrState31.done = step
			MB.Refresh()
		end
		check(telBurstCalls == telBase and qrWalkCalls == qrBase and themeBurstCalls == themeBase,
			string.format("UI-031: Drawer-open Cart Quick Refresh throttles rapid ticks (tel=%d/%d, qrWalk=%d/%d, theme=%d/%d)",
				telBurstCalls, telBase, qrWalkCalls, qrBase, themeBurstCalls, themeBase))
		check(stP2.drawer.quickRefreshCartBtn.fs:GetText() == "Scanning 6/6... (cancel)",
			"UI-031: Throttled drawer Cart Quick Refresh still updates scanning label live, got: " .. tostring(stP2.drawer.quickRefreshCartBtn.fs:GetText()))

		MB.CloseDrawer()
		ns.MarketScan.GetQuickRefreshState = origGetQR31
		app.collectCartQuickRefreshItems = origCollectQR31
		MB.CollectTelemetry = origCollectTel31
		MB.ApplyTheme = origApply31
		_G.GetTime = origGT31
	end

	-- UI-032: Sync() defers Refresh when hidden; OpenDrawer() 0 full ApplyTheme; triggerTogglePin 1 ApplyTheme; triggerGapSniper 1 app.refresh
	do
		-- (a) Sync() while panel hidden defers Refresh
		local origRef32 = MB.Refresh
		local refHiddenCalls = 0
		MB.Refresh = function(...) refHiddenCalls = refHiddenCalls + 1; return origRef32(...) end
		panel:Hide()
		stP2.dirty = false
		MB.Sync(panel, app)
		check(refHiddenCalls == 0 and stP2.dirty == true,
			"UI-032: MinimizedBar.Sync() defers Refresh() with state.dirty=true when panel is hidden")
		MB.Refresh = origRef32

		-- (b) OpenDrawer() performs 0 full ApplyTheme() calls when skin/style already synced
		app.setMinimizedStyle("pill")
		panel:Show()
		app.setMinimized(true)
		MB.CloseDrawer()
		local origApply32 = MB.ApplyTheme
		local applyOpenCalls = 0
		MB.ApplyTheme = function(...) applyOpenCalls = applyOpenCalls + 1; return origApply32(...) end
		MB.OpenDrawer()
		check(applyOpenCalls == 0 and MB.IsDrawerShown(),
			"UI-032: OpenDrawer() repaints only toolsBtn + drawer with 0 full ApplyTheme() calls (got " .. tostring(applyOpenCalls) .. ")")

		-- (c) triggerTogglePin calls ApplyTheme() at most once (not twice)
		local pinApplyCalls = 0
		MB.ApplyTheme = function(...) pinApplyCalls = pinApplyCalls + 1; return origApply32(...) end
		stP2.pill.pinBtn:Click("LeftButton")
		check(pinApplyCalls == 1,
			"UI-032: Clicking pinBtn invokes ApplyTheme() once via host (not twice; got " .. tostring(pinApplyCalls) .. ")")
		app.setMinimizedAlwaysOnTop(false)
		MB.ApplyTheme = origApply32

		-- (d) triggerGapSniper invokes app.refresh() strictly once
		local sniperRefreshCalls = 0
		local origAppRef32 = app.refresh
		app.refresh = function(...) sniperRefreshCalls = sniperRefreshCalls + 1; return origAppRef32(...) end
		if not MB.IsDrawerShown() then MB.OpenDrawer() end
		stP2.drawer.sniperBtn:Click("LeftButton")
		app.refresh = origAppRef32
		check(sniperRefreshCalls == 1 and app.activeTab == "sniper_gap" and not app._minimized,
			"UI-032: Drawer Gap Sniper calls app.refresh() strictly once (got " .. tostring(sniperRefreshCalls) .. ")")
	end
	app.setMinimized(false)
end

---------------------------------------------------------------------------------------------------
-- Phase 3 (UI-049 & UI-072): wealthTotal/component reconciliation, zero-baseline % suppression,
-- neutral 0c/flat colors, rotated non-CreateLine sparkline fallback, extrema-preserving decimation
---------------------------------------------------------------------------------------------------
do
	local Model = ns.Analytics and ns.Analytics.Model
	local Brief = ns.DashboardBrief
	local origPS49 = Model and Model.PortfolioSeries
	local origW49 = Brief and Brief.BuildWealthChartSeries
	local origS49 = Brief and Brief.ComputeAHSalesSummary
	local origGM49 = _G.GetMoney
	local stP3 = MB.Ensure(panel, app)

	-- (a) UI-049: 24 zero-value hourly slots + GetMoney()=250g reconciles wealthTotal=250g (never 0c above 250g)
	local zero24 = {}
	for i = 1, 24 do zero24[i] = { label = string.format("%02d:00", i - 1), value = 0 } end
	if Model then
		Model.PortfolioSeries = function()
			return { series = {}, intraday = {}, latestTotal = 0, latestGold = 0, latestItems = 0, latestListed = 0 }
		end
	end
	if Brief then
		Brief.BuildWealthChartSeries = function()
			return { mode = "hourly", points = zero24, latestTotal = 0, change24h = 0 }
		end
		Brief.ComputeAHSalesSummary = function()
			return { todayProfit = 0, todaySalesCount = 0 }
		end
	end
	_G.GetMoney = function() return 2500000 end -- 250g
	MB.InvalidateTelemetryCache()
	local telZeroSlots = MB.CollectTelemetry(app)
	check(telZeroSlots.wealthTotal == 2500000 and telZeroSlots.latestGold == 2500000
		and telZeroSlots.change24h == 0 and telZeroSlots.pct24h == 0,
		string.format("UI-049: 24 zero slots + 250g GetMoney reconciles wealthTotal=250g (got w=%s, g=%s, chg=%s, pct=%s)",
			tostring(telZeroSlots.wealthTotal), tostring(telZeroSlots.latestGold), tostring(telZeroSlots.change24h), tostring(telZeroSlots.pct24h)))

	-- Zero-change renders "0.0%" (NOT "+0.0%" or "-0.0%") and neutral colors (NOT bright accentGreen!)
	app.setMinimizedStyle("strip")
	panel:Show()
	app.setMinimized(true)
	MB.InvalidateTelemetryCache()
	MB.Refresh()
	local stripDeltaTxt = stripColors(stP3.strip.deltaFs:GetText())
	check(stripDeltaTxt:find("(0.0%)", 1, true) ~= nil and not stripDeltaTxt:find("+0.0%", 1, true) and not stripDeltaTxt:find("-0.0%", 1, true),
		"UI-049: Strip 0c delta formats '(0.0%)' without +/- sign, got: " .. stripDeltaTxt)
	local palP3 = Theme.GetActivePalette()
	local drG, dgG, dbG = stP3.strip.deltaFs:GetTextColor()
	check(math.abs((dgG or 0) - (palP3.accentGreen[2] or 0.82)) > 0.05,
		"UI-072: Strip 0c 24h delta uses neutral color instead of bright accentGreen")
	-- Flat sparkline endpoint dot also uses neutral color (NOT accentGreen)
	local endDotCol = stP3.strip.sparkHost.endDot and stP3.strip.sparkHost.endDot._vertexColor
	if type(endDotCol) == "table" then
		check(math.abs((endDotCol[2] or 0) - (palP3.accentGreen[2] or 0.82)) > 0.05,
			"UI-072: Flat 24h sparkline uses neutral color instead of bright accentGreen")
	end

	-- Drawer 0c 24H GAIN & TODAY'S PROFIT use neutral color (NOT bright accentGreen)
	app.setMinimizedStyle("pill")
	app.setMinimized(true)
	MB.OpenDrawer()
	check(stripColors(stP3.pill.pctFs:GetText()) == "0.0% 24h",
		"UI-049: Pill 0% formats '0.0% 24h' without +/- sign, got: " .. tostring(stP3.pill.pctFs:GetText()))
	local _, drGainG = stP3.drawer.metrics.gain24h.valueFs:GetTextColor()
	local _, drPnlG = stP3.drawer.metrics.sessionPnL.valueFs:GetTextColor()
	check(math.abs((drGainG or 0) - (palP3.accentGreen[2] or 0.82)) > 0.05
		and math.abs((drPnlG or 0) - (palP3.accentGreen[2] or 0.82)) > 0.05,
		"UI-072: Drawer 0c 24H GAIN and TODAY'S PROFIT use neutral color instead of bright accentGreen")
	MB.CloseDrawer()

	-- (b) UI-049: Zero baseline (0 -> 100g, base24h == 0) never fabricates +100.0%: pct24h==nil, Pill shows "-- 24h", Strip omits %
	if Model then
		Model.PortfolioSeries = function()
			return { series = {}, intraday = {}, latestTotal = 1000000, latestGold = 1000000, latestItems = 0, latestListed = 0 }
		end
	end
	if Brief then
		Brief.BuildWealthChartSeries = function()
			return { mode = "hourly", points = { { value = 0 }, { value = 1000000 } }, latestTotal = 1000000, change24h = 1000000 }
		end
	end
	_G.GetMoney = function() return 1000000 end
	MB.InvalidateTelemetryCache()
	local telZeroBase = MB.CollectTelemetry(app)
	check(telZeroBase.pct24h == nil, "UI-049: Zero baseline (base24h <= 0) leaves pct24h == nil instead of fabricating +100.0%")
	MB.Refresh()
	check(stripColors(stP3.pill.pctFs:GetText()) == "-- 24h",
		"UI-049: Pill displays '-- 24h' when base24h <= 0, got: " .. tostring(stP3.pill.pctFs:GetText()))
	app.setMinimizedStyle("strip")
	app.setMinimized(true)
	MB.InvalidateTelemetryCache()
	MB.Refresh()
	local zBaseStripTxt = stripColors(stP3.strip.deltaFs:GetText())
	check(zBaseStripTxt:find("%", 1, true) == nil,
		"UI-049: Strip omits fabricated % when base24h <= 0, got: " .. zBaseStripTxt)
	stP3.strip.wealthBox:GetScript("OnEnter")(stP3.strip.wealthBox)
	check(not tooltipContains("+100.0%"), "UI-049: Wealth tooltip never prints fabricated +100.0% on 0 baseline")
	stP3.strip.wealthBox:GetScript("OnLeave")(stP3.strip.wealthBox)

	-- (c) UI-049: Reconciling componentTotal > seriesWealthTotal updates change24h consistently without skewing base24h
	if Model then
		Model.PortfolioSeries = function()
			return { series = {}, intraday = {}, latestTotal = 2000000, latestGold = 1200000, latestItems = 500000, latestListed = 300000 }
		end
	end
	if Brief then
		Brief.BuildWealthChartSeries = function()
			-- series says 150g with +30g gain (base24h = 120g); component sum is 200g -> change24h updates to +80g, base24h stays 120g
			return { mode = "hourly", points = { { value = 1200000 }, { value = 1500000 } }, latestTotal = 1500000, change24h = 300000 }
		end
	end
	MB.InvalidateTelemetryCache()
	local telReconciled = MB.CollectTelemetry(app)
	check(telReconciled.wealthTotal == 2000000 and telReconciled.change24h == 800000
		and telReconciled.pct24h and math.abs(telReconciled.pct24h - (800000 / 1200000) * 100) < 0.01,
		string.format("UI-049: Upward wealthTotal reconciliation preserves origBase24h=120g (w=%s, chg=%s, pct=%s)",
			tostring(telReconciled.wealthTotal), tostring(telReconciled.change24h), tostring(telReconciled.pct24h)))

	-- (d) UI-072: >24 point sparkline preserves intermediate spike & dip extrema + non-CreateLine fallback uses SetRotation
	local pts60 = {}
	for i = 1, 60 do pts60[i] = { value = 1000 } end
	pts60[18] = { value = 5000 } -- sharp peak
	pts60[41] = { value = 100 }  -- sharp trough
	pts60[60] = { value = 1500 }
	if Brief then
		Brief.BuildWealthChartSeries = function()
			return { mode = "hourly", points = pts60, latestTotal = 1500, change24h = 500 }
		end
	end
	if Model then
		Model.PortfolioSeries = function()
			return { series = {}, intraday = {}, latestTotal = 1500, latestGold = 1500, latestItems = 0, latestListed = 0 }
		end
	end
	_G.GetMoney = function() return 1500 end
	local origSegs = stP3.strip.sparkHost.segments
	local rotSegs = {}
	local minYSeen, maxYSeen = 1e9, -1e9
	local posRot, negRot = 0, 0
	for i = 1, 23 do
		local seg = {
			_isLine = false,
			_shown = false,
			_rot = 0,
			ClearAllPoints = function() end,
			SetPoint = function(self, _, _, _, _, y)
				if type(y) == "number" then
					if y < minYSeen then minYSeen = y end
					if y > maxYSeen then maxYSeen = y end
				end
			end,
			SetSize = function() end,
			SetRotation = function(self, rad)
				self._rot = rad
				if rad > 0.05 then posRot = posRot + 1 end
				if rad < -0.05 then negRot = negRot + 1 end
			end,
			SetColorTexture = function() end,
			Show = function(self) self._shown = true end,
			Hide = function(self) self._shown = false end,
			IsShown = function(self) return self._shown end,
		}
		rotSegs[i] = seg
	end
	stP3.strip.sparkHost.segments = rotSegs
	MB.InvalidateTelemetryCache()
	MB.Refresh()
	check(posRot >= 1 and negRot >= 1,
		string.format("UI-072: Non-CreateLine sparkline fallback rotates segments by slope angle (pos=%d, neg=%d)", posRot, negRot))
	check(maxYSeen - minYSeen >= 8,
		string.format("UI-072: >24pt sparkline preserves spike/dip extrema across buckets (ySpan=%.1f)", maxYSeen - minYSeen))
	stP3.strip.sparkHost.segments = origSegs

	if Model then Model.PortfolioSeries = origPS49 end
	if Brief then
		Brief.BuildWealthChartSeries = origW49
		Brief.ComputeAHSalesSummary = origS49
	end
	_G.GetMoney = origGM49
	MB.InvalidateTelemetryCache()
	app.setMinimized(false)
end

-- 15. UI-099 & UI-100: Minimized scale clamp, Drawer relScale + opacity sync, lotScanTotal, UTF-8, Reload label, ClampRectInsets
do
	local st = MB.Ensure(panel, app)

	-- UI-099(a): MinimizedBar.Sync() applies minimized scale clamp instead of keeping full-window 0.7288x
	local origUIW, origUIH = UIParent.GetWidth, UIParent.GetHeight
	local origWinScale = MerchantMasterDB.window and MerchantMasterDB.window.scale
	MerchantMasterDB.window = MerchantMasterDB.window or {}
	MerchantMasterDB.window.scale = 1.0
	UIParent.GetWidth = function() return 1365 end
	UIParent.GetHeight = function() return 768 end
	panel:SetScale(0.7288)
	app.setMinimizedStyle("pill")
	app.setMinimized(true)
	check(math.abs((panel:GetScale() or 0) - 1.0) < 0.001,
		"UI-099: MinimizedBar.Sync() restores minimized Pill scale to 1.0 on 1365x768 instead of crushed 0.7288x")
	-- Drawer inherits relScale and flips using scaled (DRAWER_H + 12) * relScale
	panel:SetScale(0.8)
	local origUIEff = UIParent.GetEffectiveScale
	UIParent.GetEffectiveScale = function() return 1.0 end
	local origPanelEff = panel.GetEffectiveScale
	panel.GetEffectiveScale = function() return 0.8 end
	local origPanelBot = panel.GetBottom
	panel.GetBottom = function() return 240 end -- uiBottom = 192; 192 - (206+12)*0.8 = 17.6 >= 8 -> should NOT flip!
	MB.OpenDrawer()
	check(math.abs((st.drawer:GetScale() or 0) - 0.8) < 0.001 and st.drawer._flippedUp == false,
		"UI-099: positionDrawer scales drawer to relScale (0.8) and uses scaled DRAWER_H for flip-up check")
	-- Opacity sync in OpenDrawer(), Sync(), and Window.ApplyOpacity()
	ns.Window.ApplyOpacity(panel, 45, false)
	check(math.abs((st.drawer:GetAlpha() or 1) - 0.45) < 0.01,
		"UI-099: Window.ApplyOpacity syncs drawer alpha to panel alpha (0.45)")
	ns.Window.ApplyOpacity(panel, 100, false)
	check(math.abs((st.drawer:GetAlpha() or 0) - 1.0) < 0.01,
		"UI-099: Window.ApplyOpacity restores drawer alpha to 1.0")
	MB.CloseDrawer()
	panel.GetBottom = origPanelBot
	panel.GetEffectiveScale = origPanelEff
	UIParent.GetEffectiveScale = origUIEff
	UIParent.GetWidth, UIParent.GetHeight = origUIW, origUIH
	MerchantMasterDB.window.scale = origWinScale

	-- UI-100(a): CollectAHStatus detects active Deep Lot Scan (app.lotScanTotal > 0)
	local origLotTotal = app.lotScanTotal
	app.lotScanTotal = 12
	local ahLot = MB.CollectAHStatus(app)
	check(ahLot.ahScanning == true and ahLot.ahStatus == "blue" and ahLot.ahText == "Scanning",
		"UI-100: CollectAHStatus detects app.lotScanTotal > 0 as active scan")
	app.lotScanTotal = origLotTotal

	-- UI-100(b): UTF-8 codepoint boundary truncation (multi-byte middot/accented chars never split)
	local origSyncStr = app.ui._statusSyncStr
	app.ui._statusSyncStr = "AH 12m \194\183 Live\194\183Extra"
	local ahUtf = MB.CollectAHStatus(app)
	local lastByte = string.byte(ahUtf.ahText, #ahUtf.ahText)
	check(lastByte and (lastByte < 128 or lastByte >= 192 or (string.byte(ahUtf.ahText, #ahUtf.ahText - 1) or 0) >= 192),
		"UI-100: CollectAHStatus truncates UTF-8 on codepoint boundary without dangling continuation bytes")
	app.ui._statusSyncStr = origSyncStr

	-- UI-100(c): Shortened 'Reload' label, widened Strip/Pill cartBtn, and gated refreshBtn tooltip on not d.ahOpen
	local rc = (app.ui.winChrome and app.ui.winChrome.ahRefresh) or app.ui.ahRefresh
	local origStale = rc and rc.state and rc.state.staleForReload
	if rc and rc.state then
		rc.state.staleForReload = true
		local ahReload = MB.CollectAHStatus(app)
		check(ahReload.ahText == "Reload", "UI-100: staleForReload label shortened to 'Reload', got: " .. tostring(ahReload.ahText))
		_G.AuctionHouseFrame:Show()
		MB.Refresh()
		st.pill.refreshBtn:GetScript("OnEnter")(st.pill.refreshBtn)
		check(not tooltipContains("Left-click to reload UI") and tooltipContains("Click icon to scan live AH."),
			"UI-100: refreshBtn tooltip omits 'Left-click to reload UI' when d.ahOpen is true")
		st.pill.refreshBtn:GetScript("OnLeave")(st.pill.refreshBtn)
		_G.AuctionHouseFrame:Hide()
		MB.Refresh()
		st.pill.refreshBtn:GetScript("OnEnter")(st.pill.refreshBtn)
		check(tooltipContains("Left-click to reload UI"),
			"UI-100: refreshBtn tooltip shows 'Left-click to reload UI' when d.ahOpen is false")
		st.pill.refreshBtn:GetScript("OnLeave")(st.pill.refreshBtn)
		rc.state.staleForReload = origStale
	end
	check((st.strip.cartBtn:GetWidth() or 0) == 130 and (st.pill.cartBtn:GetWidth() or 0) == 54,
		"UI-100: Strip cartBtn widened to 130px and Pill cartBtn widened to 54px")

	-- UI-100(d): SetClampRectInsets toggled on minimize/restore
	local clampArgs = nil
	local origSetClamp = panel.SetClampRectInsets
	panel.SetClampRectInsets = function(_, l, r, t, b) clampArgs = { l, r, t, b } end
	MB.Sync(panel, app)
	check(clampArgs and clampArgs[1] == -4 and clampArgs[2] == 0 and clampArgs[3] == 6 and clampArgs[4] == -8,
		"UI-100: MinimizedBar.Sync sets SetClampRectInsets(-4, 0, 6, -8) for medallion overhang")
	MB.Hide()
	check(clampArgs and clampArgs[1] == 0 and clampArgs[2] == 0 and clampArgs[3] == 0 and clampArgs[4] == 0,
		"UI-100: MinimizedBar.Hide resets SetClampRectInsets(0, 0, 0, 0)")
	panel.SetClampRectInsets = origSetClamp
	app.setMinimized(false)
end

---------------------------------------------------------------------------------------------------
-- 22. O(1) Minimize/Restore Chrome Separation, Single-Pass Restore-to-Max & View Stamp Cache Hit
---------------------------------------------------------------------------------------------------
do
	local origSkin = ns.Theme and ns.Theme.GetSkin and ns.Theme.GetSkin() or "standard"
	if ns.Theme and ns.Theme.SetSkin then
		ns.Theme.SetSkin("goblin", true)
	end
	app.setTab("dashboard")
	panel:Show()
	app.setMinimized(false)
	if app.refreshSkinLayout then app.refreshSkinLayout(true) end
	app.refresh()

	-- Spy SetParent on full-window header controls, SetFont on nav buttons, and forced layoutWindow calls
	local setParentCalls, navFontCalls, forcedLayoutCalls = 0, 0, 0
	local watchedFrames = { ui.toolbar, ui.topCartBtn, ui.topTaskListBtn, ui.topSendAuctionatorBtn, ui.skinControls, ui.brandTitleFs }
	local origSetParents = {}
	for i, wf in ipairs(watchedFrames) do
		if wf and wf.SetParent then
			origSetParents[i] = wf.SetParent
			wf.SetParent = function(self, ...)
				setParentCalls = setParentCalls + 1
				return origSetParents[i](self, ...)
			end
		end
	end
	local origNavFonts = {}
	for i, nb in ipairs(ui.navOrder or {}) do
		if nb and nb.labelFs and nb.labelFs.SetFont then
			origNavFonts[i] = nb.labelFs.SetFont
			nb.labelFs.SetFont = function(self, ...)
				navFontCalls = navFontCalls + 1
				return origNavFonts[i](self, ...)
			end
		end
	end
	local origLayoutWin = app.layoutWindow
	app.layoutWindow = function(force)
		if force ~= false then forcedLayoutCalls = forcedLayoutCalls + 1 end
		return origLayoutWin(force)
	end

	-- Minimize + Restore back to same geometry on Goblin skin
	app.setMinimized(true)
	app.setMinimized(false)

	check(setParentCalls == 0,
		"O(1) minimize/restore chrome separation performs 0 SetParent reparenting calls (got " .. tostring(setParentCalls) .. ")")
	check(navFontCalls == 0,
		"O(1) minimize/restore performs 0 redundant nav SetFont calls (got " .. tostring(navFontCalls) .. ")")
	check(forcedLayoutCalls == 0,
		"O(1) minimize/restore performs 0 forced layoutWindow(true) calls (got " .. tostring(forcedLayoutCalls) .. ")")
	check(app._viewStampCacheHit == true,
		"Unchanged un-minimize hits version-stamped view cache")

	-- Restore spies
	for i, wf in ipairs(watchedFrames) do
		if origSetParents[i] then wf.SetParent = origSetParents[i] end
	end
	for i, nb in ipairs(ui.navOrder or {}) do
		if origNavFonts[i] then nb.labelFs.SetFont = origNavFonts[i] end
	end
	app.layoutWindow = origLayoutWin

	-- Single-pass Restore-to-Max via controls.maximize while minimized + Review #2707 Finding 4a/4b
	local maxBtn = ui.skinControls and ui.skinControls.maximize
	if maxBtn and maxBtn:GetScript("OnClick") then
		if ui.winChrome and ui.winChrome.window and ui.winChrome.window:IsZoomed() then
			ui.winChrome.window:ToggleZoom()
		end
		-- Finding 4a: full-window zoom toggle within same narrowHdr band still runs layoutSidebarNavScroll
		panel:SetSize(1680, 820)
		if app.refreshSkinLayout then app.refreshSkinLayout(true) end
		local navScrollCalls = 0
		local origNavScroll = app.layoutSidebarNavScroll
		if origNavScroll then
			app.layoutSidebarNavScroll = function(...)
				navScrollCalls = navScrollCalls + 1
				return origNavScroll(...)
			end
		end
		maxBtn:GetScript("OnClick")(maxBtn, "LeftButton")
		if origNavScroll then app.layoutSidebarNavScroll = origNavScroll end
		check(not origNavScroll or navScrollCalls >= 1,
			"Finding 4a: controls.maximize zoom toggle runs layoutSidebarNavScroll even within same narrowHdr band (calls=" .. tostring(navScrollCalls) .. ")")
		if ui.winChrome and ui.winChrome.window and ui.winChrome.window:IsZoomed() then
			maxBtn:GetScript("OnClick")(maxBtn, "LeftButton")
		end

		-- Finding 4b: saved 'main' position (333, 888) survives minimize -> maximize -> un-maximize
		panel:SetSize(1680, 820)
		panel:ClearAllPoints()
		panel:SetPoint("TOPLEFT", _G.UIParent, "BOTTOMLEFT", 333, 888)
		local origGetLeft, origGetTop = panel.GetLeft, panel.GetTop
		panel.GetLeft = function() return 333 end
		panel.GetTop = function() return 888 end
		if ns.Window and ns.Window.SavePosition then
			ns.Window.SavePosition(panel, "main")
		end
		app.setMinimized(true)
		panel.GetLeft, panel.GetTop = origGetLeft, origGetTop

		local restoreRefreshCount = 0
		local origRef = app.refresh
		app.refresh = function(...)
			restoreRefreshCount = restoreRefreshCount + 1
			return origRef(...)
		end
		maxBtn:GetScript("OnClick")(maxBtn, "LeftButton")
		app.refresh = origRef
		check(not app._minimized and ui.winChrome and ui.winChrome.window and ui.winChrome.window:IsZoomed(),
			"controls.maximize while minimized restores directly into zoomed full window")
		check(restoreRefreshCount == 1,
			"controls.maximize while minimized runs exactly 1 app.refresh() pass (got " .. tostring(restoreRefreshCount) .. ")")

		-- Click maximize again to un-zoom: must restore saved (333, 888) instead of CENTER (0, 0)
		maxBtn:GetScript("OnClick")(maxBtn, "LeftButton")
		local ptAfter, _, relAfter, xAfter, yAfter = panel:GetPoint(1)
		check(ptAfter == "TOPLEFT" and relAfter == "BOTTOMLEFT" and math.floor((tonumber(xAfter) or 0) + 0.5) == 333
			and math.floor((tonumber(yAfter) or 0) + 0.5) == 888,
			string.format("Finding 4b: minimize -> maximize -> un-maximize restores saved main pos (333, 888) (got %s/%s %s,%s)",
				tostring(ptAfter), tostring(relAfter), tostring(xAfter), tostring(yAfter)))
	end

	if ns.Theme and ns.Theme.SetSkin then
		ns.Theme.SetSkin(origSkin, true)
	end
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
