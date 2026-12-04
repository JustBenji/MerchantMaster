-- Verification suite for Feature 2: Collapsible Left Sidebar with Hover-to-Reveal Full-Size Flyout
-- Covers saved setting, 5-cycle collapse/expand width reclamation (zero drift), UI_Window minWidth adjustment,
-- hover flyout elevation/backdrop/shadow, 0.22s C_Timer.After grace + flyoutGen cancellation, click-nav auto-close,
-- minimized/bags/hide handling, Apple Light/Dark + all 5 Custom/Baron skins, narrow header fit, and Console UI toggle.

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
local ui = app.ui
local panel = app.panel
local Theme = ns.Theme

local function fireScript(widget, name, ...)
	local fn = widget and widget.GetScript and widget:GetScript(name)
	check(type(fn) == "function", "Expected script " .. tostring(name) .. " on widget")
	return fn(widget, ...)
end

-- Wrap GameTooltip for deterministic tooltip text verification
do
	local gt = _G.GameTooltip
	if gt and not gt._mmSidebarTipTracked then
		gt._mmSidebarTipTracked = true
		local origSetOwner = gt.SetOwner
		local origHide = gt.Hide
		local origAddLine = gt.AddLine
		function gt:SetOwner(owner, ...)
			self._owner = owner
			self._lines = {}
			if origSetOwner then return origSetOwner(self, owner, ...) end
		end
		function gt:Hide(...)
			self._owner = nil
			if origHide then return origHide(self, ...) end
		end
		function gt:AddLine(txt, ...)
			self._lines = self._lines or {}
			self._lines[#self._lines + 1] = tostring(txt or "")
			if origAddLine then return origAddLine(self, txt, ...) end
		end
	end
end

local function tooltipHas(needle)
	local gt = _G.GameTooltip
	for _, line in ipairs((gt and gt._lines) or {}) do
		if tostring(line):find(needle, 1, true) then return true end
	end
	return false
end

---------------------------------------------------------------------------------------------------
-- 1. API Presence, Defaults & Rail Widget Structure
---------------------------------------------------------------------------------------------------
check(type(app.isSidebarCollapsed) == "function", "app.isSidebarCollapsed exists")
check(type(app.setSidebarCollapsed) == "function", "app.setSidebarCollapsed exists")
check(type(app.openSidebarFlyout) == "function", "app.openSidebarFlyout exists")
check(type(app.closeSidebarFlyout) == "function", "app.closeSidebarFlyout exists")
check(MerchantMasterDB.sidebarCollapsed == false, "MerchantMasterDB.sidebarCollapsed defaults to false")
check(app.isSidebarCollapsed() == false, "app.isSidebarCollapsed() defaults to false")

local rail = ui.collapsedSidebarRail
local sidebar = ui.sidebar
local rightPane = ui.rightPane
local menuBtn = ui.collapsedMenuBtn
local expandBtn = ui.collapsedExpandBtn
local collapseBtn = ui.sidebarCollapseBtn
local wCtrl = ui.winChrome and ui.winChrome.window

check(rail ~= nil and rail:GetWidth() == 36, "collapsedSidebarRail exists with 36px width")
check(not rail:IsShown(), "collapsedSidebarRail hidden when expanded")
check(menuBtn ~= nil and menuBtn:GetWidth() == 30 and menuBtn:GetHeight() == 30, "collapsedMenuBtn is 30x30")
check(expandBtn ~= nil and expandBtn.labelFs and expandBtn.labelFs:GetText() == ">", "collapsedExpandBtn shows '>'")
check(collapseBtn ~= nil and collapseBtn:GetParent() == sidebar and collapseBtn.labelFs:GetText() == "<",
	"sidebarCollapseBtn exists on sidebar header with '<'")
check(wCtrl ~= nil and type(wCtrl.SetMinWidthAdjustment) == "function" and type(wCtrl.GetMinimumWidth) == "function",
	"UI_Window controller exposes SetMinWidthAdjustment and GetMinimumWidth")

-- Zero idle OnUpdate on rail or sidebar
check(rail:GetScript("OnUpdate") == nil, "collapsedSidebarRail has zero OnUpdate")
check(sidebar:GetScript("OnUpdate") == nil, "sidebar has zero OnUpdate")

---------------------------------------------------------------------------------------------------
-- 2. Real Window Width Reclamation: 5 Cycles (Zero Drift) in Apple Liquid Glass (delta = 180)
---------------------------------------------------------------------------------------------------
app.applyUiSkin("standard")
Theme.SetMode("dark")
panel:Show()
app.setTab("dashboard")
MerchantMasterDB.window = MerchantMasterDB.window or {}
MerchantMasterDB.window.width = 1840
MerchantMasterDB.window.height = 730
MerchantMasterDB.window.scale = 1
wCtrl:ApplyFull()

check(panel:GetWidth() == 1840 and MerchantMasterDB.window.width == 1840, "Apple start width is 1840")
check(wCtrl:GetMinimumWidth() == 1320, "Apple expanded minWidth is 1320")
check(sidebar:IsShown() and not rail:IsShown(), "Apple expanded shows sidebar and hides rail")

-- Verify sidebarCollapseBtn clears trafficLights in Apple Liquid Glass
do
	local cPt, cRel, cRelPt, cX, cY = collapseBtn:GetPoint(1)
	check(cPt == "TOPRIGHT" and cRel == sidebar and cRelPt == "TOPRIGHT" and cX == -10 and cY == -12,
		"Apple sidebarCollapseBtn anchored TOPRIGHT (-10, -12) clear of traffic lights")
end

for cycle = 1, 5 do
	app.setSidebarCollapsed(true)
	check(app.isSidebarCollapsed() == true and MerchantMasterDB.sidebarCollapsed == true,
		"Apple cycle " .. cycle .. " collapsed state saved")
	check(MerchantMasterDB.window._expandedWidth == 1840,
		"Apple cycle " .. cycle .. " saved _expandedWidth=1840, got " .. tostring(MerchantMasterDB.window._expandedWidth))
	check(panel:GetWidth() == 1660 and MerchantMasterDB.window.width == 1660,
		"Apple cycle " .. cycle .. " shrinks width by 180 to 1660, got " .. tostring(panel:GetWidth()))
	check(wCtrl:GetMinimumWidth() == 1140,
		"Apple cycle " .. cycle .. " lowers minWidth to 1140, got " .. tostring(wCtrl:GetMinimumWidth()))
	check(rail:IsShown() and not sidebar:IsShown(), "Apple cycle " .. cycle .. " shows rail and hides sidebar")
	local rpPt, rpRel, rpRelPt = rightPane:GetPoint(1)
	check(rpPt == "TOPLEFT" and rpRel == rail and rpRelPt == "TOPRIGHT",
		"Apple cycle " .. cycle .. " anchors rightPane TOPLEFT to collapsedSidebarRail TOPRIGHT")

	app.setSidebarCollapsed(false)
	check(app.isSidebarCollapsed() == false and MerchantMasterDB.sidebarCollapsed == false,
		"Apple cycle " .. cycle .. " expanded state saved")
	check(panel:GetWidth() == 1840 and MerchantMasterDB.window.width == 1840,
		"Apple cycle " .. cycle .. " restores exact 1840 with zero drift, got " .. tostring(panel:GetWidth()))
	check(wCtrl:GetMinimumWidth() == 1320,
		"Apple cycle " .. cycle .. " restores minWidth=1320, got " .. tostring(wCtrl:GetMinimumWidth()))
	check(sidebar:IsShown() and not rail:IsShown(), "Apple cycle " .. cycle .. " restores sidebar and hides rail")
	local rpPt2, rpRel2, rpRelPt2 = rightPane:GetPoint(1)
	check(rpPt2 == "TOPLEFT" and rpRel2 == sidebar and rpRelPt2 == "TOPRIGHT",
		"Apple cycle " .. cycle .. " restores rightPane TOPLEFT to sidebar TOPRIGHT")
end

-- Minimum width collapse/expand in Apple: 1320 <-> 1140
wCtrl:SetSize(1320, 730)
check(panel:GetWidth() == 1320, "Apple set to minimum expanded width 1320")
app.setSidebarCollapsed(true)
check(panel:GetWidth() == 1140 and MerchantMasterDB.window.width == 1140,
	"Apple minimum collapsed width is 1140, got " .. tostring(panel:GetWidth()))
wCtrl:SetSize(900, 730)
check(panel:GetWidth() == 1140, "Apple collapsed minWidth floor clamps 900 to 1140")
app.setSidebarCollapsed(false)
check(panel:GetWidth() == 1320 and wCtrl:GetMinimumWidth() == 1320,
	"Apple expands from 1140 back to 1320 and restores minWidth=1320")

-- Idempotent collapse + skipResize=true must never double-shrink
app.setSidebarCollapsed(true)
check(panel:GetWidth() == 1140, "Collapsed once to 1140")
app.setSidebarCollapsed(true)
check(panel:GetWidth() == 1140, "Idempotent setSidebarCollapsed(true) does not double-shrink")
app.setSidebarCollapsed(true, true)
check(panel:GetWidth() == 1140, "skipResize=true preserves width")

-- Screen-edge clamping on expand (UIParent width = 1920, maxScreenW = 1896)
MerchantMasterDB.window.width = 1850
wCtrl:ApplyFull()
check(panel:GetWidth() == 1850, "Pre-expand collapsed width set to 1850")
app.setSidebarCollapsed(false)
check(panel:GetWidth() == 1896 and MerchantMasterDB.window.width == 1896,
	"Expand clamps 1850+180=2030 cleanly to screen max 1896, got " .. tostring(panel:GetWidth()))

---------------------------------------------------------------------------------------------------
-- 3. Real Window Width Reclamation: 5 Cycles in Baron/Goblin (delta = 184) + Narrow Header Fit
---------------------------------------------------------------------------------------------------
app.applyUiSkin("goblin")
MerchantMasterDB.window.width = 1840
MerchantMasterDB.window.height = 730
wCtrl:ApplyFull()
check(panel:GetWidth() == 1840 and sidebar:GetWidth() == 220, "Goblin expanded width=1840, sidebar=220")

for cycle = 1, 5 do
	app.setSidebarCollapsed(true)
	check(panel:GetWidth() == 1656 and MerchantMasterDB.window.width == 1656,
		"Goblin cycle " .. cycle .. " shrinks by 184 to 1656, got " .. tostring(panel:GetWidth()))
	check(wCtrl:GetMinimumWidth() == 1136,
		"Goblin cycle " .. cycle .. " lowers minWidth to 1136, got " .. tostring(wCtrl:GetMinimumWidth()))
	check(rail:IsShown() and not sidebar:IsShown(), "Goblin cycle " .. cycle .. " shows rail, hides sidebar")

	app.setSidebarCollapsed(false)
	check(panel:GetWidth() == 1840 and MerchantMasterDB.window.width == 1840,
		"Goblin cycle " .. cycle .. " restores exact 1840 with zero drift, got " .. tostring(panel:GetWidth()))
	check(wCtrl:GetMinimumWidth() == 1320, "Goblin cycle " .. cycle .. " restores minWidth=1320")
end

-- Minimum collapsed width in Goblin (1136px): verify headerFrame & skin controls fit cleanly without overlap
wCtrl:SetSize(1320, 730)
app.setSidebarCollapsed(true)
check(panel:GetWidth() == 1136 and MerchantMasterDB.window.width == 1136,
	"Goblin minimum collapsed width is 1136, got " .. tostring(panel:GetWidth()))
do
	local l, _, r = Theme.GetSkinInset("goblin")
	local hdrW = 1136 - l - r -- 1096px
	local _, _, _, tbLeftX = ui.toolbar:GetPoint(1)
	local _, _, _, titleRightX = ui.brandTitleFs:GetPoint(2)
	local _, _, _, ctrlRightOff = ui.skinControls:GetPoint(1)
	check(ui.skinHeader:IsShown() and ui.skinControls:IsShown(), "Goblin 1136px shows headerFrame and skinControls")
	check(not ui.brandSubFs:IsShown(), "Goblin 1136px hides brandSubFs to keep header spacious")
	check(titleRightX <= tbLeftX, "Goblin 1136px brandTitleFs right (" .. tostring(titleRightX) .. ") clears toolbar left (" .. tostring(tbLeftX) .. ")")
	local controlsSpan = math.abs(ctrlRightOff) + ui.skinControls:GetWidth() + 10 + 36 + 6 + 36 + 6 + 184 + 6 + 36 + 8
	local toolbarAvailW = hdrW - tbLeftX - controlsSpan
	check(toolbarAvailW >= 260,
		"Goblin 1136px toolbar fits statusCapsule + toolsBtn cleanly even with max 184px cart (avail=" .. tostring(toolbarAvailW) .. ")")
	-- Verify sidebarCollapseBtn clears Baron portrait & scopeSeg
	local cPt, cRel, cRelPt, cX, cY = collapseBtn:GetPoint(1)
	check(cPt == "TOPRIGHT" and cRel == sidebar and cRelPt == "TOPRIGHT" and cX == -10 and cY == -39,
		"Goblin sidebarCollapseBtn sits at TOPRIGHT (-10, -39) clear of scopeSeg and Baron portrait")
end
app.setSidebarCollapsed(false)
check(panel:GetWidth() == 1320 and ui.brandSubFs:IsShown(), "Goblin 1320px expanded restores brandSubFs and 1320 width")

---------------------------------------------------------------------------------------------------
-- 4. Hover-to-Reveal Full-Size Flyout, Elevation, Backdrop/Shadow, Grace Timer & Click-Nav Auto-Close
---------------------------------------------------------------------------------------------------
app.applyUiSkin("standard")
Theme.SetMode("dark")
MerchantMasterDB.window.width = 1840
MerchantMasterDB.window.height = 730
wCtrl:ApplyFull()
app.setSidebarCollapsed(true)
check(rail:IsShown() and not sidebar:IsShown() and not app.isSidebarFlyoutOpen(), "Collapsed idle state before hover")

-- Hover menuBtn: check exact tooltip & flyout open
menuBtn.mouseOver = true
fireScript(menuBtn, "OnEnter")
check(tooltipHas("Hover to open menu \194\183 Click to dock sidebar"),
	"collapsedMenuBtn tooltip matches exact required wording")
check(app.isSidebarFlyoutOpen() and sidebar:IsShown() and sidebar:GetWidth() == 216,
	"Hovering rail/menuBtn opens sidebar flyout at exact full width 216px")
check(sidebar:GetFrameLevel() == rightPane:GetFrameLevel() + 45,
	"Flyout sidebar elevated to rightPane:GetFrameLevel() + 45 (got " .. tostring(sidebar:GetFrameLevel()) .. " vs " .. tostring(rightPane:GetFrameLevel() + 45) .. ")")
check(sidebar.flyoutOpaqueBg and sidebar.flyoutOpaqueBg:IsShown(), "Flyout shows opaque backdrop")
check(sidebar.flyoutShadow and sidebar.flyoutShadow:IsShown(), "Flyout shows right drop-shadow")
do
	local rpPt, rpRel, rpRelPt = rightPane:GetPoint(1)
	check(rpPt == "TOPLEFT" and rpRel == rail and rpRelPt == "TOPRIGHT",
		"Opening flyout does NOT shift rightPane anchor away from collapsedSidebarRail")
end

-- Elevate sidebarOptionsHost above rightPane (and flyout) when shown
if ui.sidebarOptionsHost then
	ui.sidebarOptionsHost:Show()
	app.openSidebarFlyout()
	check(ui.sidebarOptionsHost:GetFrameLevel() > sidebar:GetFrameLevel(),
		"sidebarOptionsHost elevated strictly above flyout and rightPane")
	ui.sidebarOptionsHost:Hide()
end

-- Test 0.22s C_Timer.After grace timer + flyoutGen cancellation + focus/mouseOver guards
do
	local origAfter = _G.C_Timer.After
	local pending = {}
	_G.C_Timer.After = function(delay, fn)
		pending[#pending + 1] = { delay = delay, fn = fn }
	end

	-- Leave menuBtn while cursor moves onto sidebar -> timer fires -> stays open
	menuBtn.mouseOver = false
	sidebar.mouseOver = true
	fireScript(menuBtn, "OnLeave")
	check(#pending == 1 and math.abs(pending[1].delay - 0.22) < 1e-6,
		"OnLeave schedules C_Timer.After(0.22, ...) grace timer")
	pending[1].fn()
	check(app.isSidebarFlyoutOpen() and sidebar:IsShown(),
		"Flyout stays open when cursor is over sidebar")

	-- Leave sidebar -> re-enter rail BEFORE timer fires -> stale timer ignored via flyoutGen
	pending = {}
	sidebar.mouseOver = false
	fireScript(sidebar, "OnLeave")
	check(#pending == 1, "Leaving sidebar schedules grace timer")
	local staleTimer = pending[1].fn
	rail.mouseOver = true
	fireScript(rail, "OnEnter")
	rail.mouseOver = false
	staleTimer()
	check(app.isSidebarFlyoutOpen() and sidebar:IsShown(),
		"Stale flyoutGen timer ignored after re-entering rail")

	-- Leave while searchBox has focus -> stays open
	pending = {}
	local origHasFocus = ui.searchBox.HasFocus
	ui.searchBox.HasFocus = function() return true end
	fireScript(sidebar, "OnLeave")
	check(#pending == 1, "Leaving sidebar while search focused schedules check")
	pending[1].fn()
	check(app.isSidebarFlyoutOpen() and sidebar:IsShown(),
		"Flyout stays open while searchBox has focus")

	-- Unfocus searchBox & leave -> closes cleanly
	ui.searchBox.HasFocus = origHasFocus
	pending = {}
	fireScript(sidebar, "OnLeave")
	check(#pending == 1, "Leaving unfocused sidebar schedules close timer")
	pending[1].fn()
	check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and rail:IsShown(),
		"Flyout closes when cursor outside rail/sidebar/popover and searchBox unfocused")
	check(not sidebar.flyoutOpaqueBg:IsShown() and not sidebar.flyoutShadow:IsShown(),
		"Closing flyout hides opaque backdrop and drop-shadow")

	-- Keep open while sidebarOptionsHost is hovered
	rail.mouseOver = true
	fireScript(rail, "OnEnter")
	check(app.isSidebarFlyoutOpen(), "Flyout reopened on rail hover")
	rail.mouseOver = false
	ui.sidebarOptionsHost:Show()
	ui.sidebarOptionsHost.mouseOver = true
	pending = {}
	fireScript(rail, "OnLeave")
	pending[1].fn()
	check(app.isSidebarFlyoutOpen() and sidebar:IsShown(),
		"Flyout stays open while cursor is over sidebarOptionsHost")
	ui.sidebarOptionsHost.mouseOver = false
	ui.sidebarOptionsHost:Hide()

	_G.C_Timer.After = origAfter
end

-- Clicking a nav button switches tab AND closes flyout immediately
app.openSidebarFlyout()
check(app.isSidebarFlyoutOpen() and sidebar:IsShown(), "Flyout open before nav click")
local cratesBtn = ui.navBtns.crates
check(cratesBtn ~= nil, "Crates nav button exists")
fireScript(cratesBtn, "OnClick")
check(app.activeTab == "crates", "Clicking nav button switches activeTab to crates")
check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and rail:IsShown(),
	"Clicking nav button closes flyout immediately and keeps collapsed rail visible")

-- Direct collapse/expand button clicks
fireScript(expandBtn, "OnClick")
check(not app.isSidebarCollapsed() and sidebar:IsShown() and not rail:IsShown() and panel:GetWidth() == 1840,
	"Clicking rail '>' expandBtn docks sidebar and restores width to 1840")
fireScript(collapseBtn, "OnClick")
check(app.isSidebarCollapsed() and rail:IsShown() and not sidebar:IsShown() and panel:GetWidth() == 1660,
	"Clicking sidebar '<' collapseBtn collapses sidebar and shrinks width to 1660")
fireScript(menuBtn, "OnClick")
check(not app.isSidebarCollapsed() and sidebar:IsShown() and not rail:IsShown() and panel:GetWidth() == 1840,
	"Clicking rail menuBtn docks sidebar and restores width to 1840")

---------------------------------------------------------------------------------------------------
-- 5. Minimized Mode, Bags Mode & Panel Hide Close Flyout & Hide Rail
---------------------------------------------------------------------------------------------------
app.setSidebarCollapsed(true)
check(panel:GetWidth() == 1660 and rail:IsShown(), "Collapsed before minimize test")
app.openSidebarFlyout()
check(app.isSidebarFlyoutOpen(), "Flyout open before minimize")

app.setMinimized(true)
check(app._minimized == true, "Minimized active")
check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and not rail:IsShown(),
	"Minimizing closes flyout and hides collapsedSidebarRail")

app.setMinimized(false)
check(not app._minimized and rail:IsShown() and not sidebar:IsShown() and panel:GetWidth() == 1660,
	"Un-minimizing restores collapsedSidebarRail and collapsed width 1660")

-- Switching to bags hides rail and closes flyout
app.openSidebarFlyout()
app.setTab("bags")
check(not app.isSidebarFlyoutOpen() and not rail:IsShown() and not sidebar:IsShown(),
	"Bags mode hides collapsedSidebarRail and closes flyout")
app.setTab("dashboard")
check(rail:IsShown() and not sidebar:IsShown(), "Returning from bags restores collapsedSidebarRail")

-- Hiding panel closes open flyout
app.openSidebarFlyout()
check(app.isSidebarFlyoutOpen(), "Flyout open before panel:Hide()")
panel:Hide()
check(not app.isSidebarFlyoutOpen(), "Hiding panel closes flyout immediately")
panel:Show()

---------------------------------------------------------------------------------------------------
-- 6. Seamless Styling Across Apple Light/Dark + All 5 Custom/Baron Skins
---------------------------------------------------------------------------------------------------
for _, mode in ipairs({ "dark", "light" }) do
	app.applyUiSkin("standard")
	Theme.SetMode(mode)
	check(rail:IsShown() and rail:GetWidth() == 36, "Apple " .. mode .. " shows 36px rail")
	check(rail.surface ~= nil, "Apple " .. mode .. " rail has NineApple glass surface")
	check(not rail.skinBackground or not rail.skinBackground:IsShown(), "Apple " .. mode .. " hides custom skinBackground on rail")
	app.openSidebarFlyout()
	check(sidebar:GetWidth() == 216 and sidebar.flyoutOpaqueBg:IsShown(), "Apple " .. mode .. " flyout width=216 + opaque backdrop")
	app.closeSidebarFlyout()
end

for _, skin in ipairs({ "goblin", "human", "night_elf", "orc", "undead" }) do
	app.applyUiSkin(skin)
	check(rail:IsShown() and rail:GetWidth() == 36, skin .. " shows 36px rail")
	check(rail.skinBackground and rail.skinBackground:IsShown(), skin .. " paints custom sidebar_bg on rail")
	app.openSidebarFlyout()
	check(sidebar:GetWidth() == 220 and sidebar.flyoutOpaqueBg:IsShown() and sidebar.flyoutShadow:IsShown(),
		skin .. " flyout opens at exact 220px with opaque backdrop and shadow")
	app.closeSidebarFlyout()
end

---------------------------------------------------------------------------------------------------
-- 7. Console Addon UI leftCard Toggle Button ("Collapsible Hover Sidebar: ON / OFF")
---------------------------------------------------------------------------------------------------
app.applyUiSkin("standard")
app.setSidebarCollapsed(false)
app.setTab("console_ui")
local uv = ns.UIConsole and ns.UIConsole._state and ns.UIConsole._state.uiView
check(uv ~= nil and uv.sidebarCollapseBtn ~= nil, "Console Addon UI leftCard exposes sidebarCollapseBtn")
check(uv.sidebarCollapseBtn:GetParent() == uv.leftCard, "sidebarCollapseBtn is parented inside leftCard")
check(uv.sidebarCollapseBtn.fs:GetText() == "Collapsible Hover Sidebar: OFF",
	"Console button initially displays 'Collapsible Hover Sidebar: OFF', got " .. tostring(uv.sidebarCollapseBtn.fs:GetText()))

fireScript(uv.sidebarCollapseBtn, "OnClick")
check(app.isSidebarCollapsed() == true and uv.sidebarCollapseBtn.fs:GetText() == "Collapsible Hover Sidebar: ON",
	"Clicking Console toggle enables collapsed sidebar and updates label to ON")

fireScript(uv.sidebarCollapseBtn, "OnClick")
check(app.isSidebarCollapsed() == false and uv.sidebarCollapseBtn.fs:GetText() == "Collapsible Hover Sidebar: OFF",
	"Clicking Console toggle again disables collapsed sidebar and updates label to OFF")

-- Live sync when toggled via sidebar collapse button while Console Addon UI is open
fireScript(collapseBtn, "OnClick")
check(uv.sidebarCollapseBtn.fs:GetText() == "Collapsible Hover Sidebar: ON",
	"Collapsing via sidebar '<' live-syncs Console button label to ON")
fireScript(expandBtn, "OnClick")
check(uv.sidebarCollapseBtn.fs:GetText() == "Collapsible Hover Sidebar: OFF",
	"Expanding via rail '>' live-syncs Console button label to OFF")

print(string.format("PASS: Collapsible Sidebar suite: %d assertions, 0 failures", n))
