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

-- Hover menuBtn: check exact tooltip & flyout open + smooth slide-in micro-animation
menuBtn.mouseOver = true
fireScript(menuBtn, "OnEnter")
check(tooltipHas("Hover to open menu \194\183 Click to dock sidebar"),
	"collapsedMenuBtn tooltip matches exact required wording")
check(app.isSidebarFlyoutOpen() and sidebar:IsShown() and sidebar:GetWidth() == 216,
	"Hovering rail/menuBtn opens sidebar flyout at exact full width 216px")
check(sidebar:GetFrameLevel() == rightPane:GetFrameLevel() + 65,
	"Flyout sidebar elevated to rightPane:GetFrameLevel() + 65 (got " .. tostring(sidebar:GetFrameLevel()) .. " vs " .. tostring(rightPane:GetFrameLevel() + 65) .. ")")
check(sidebar.flyoutOpaqueBg and sidebar.flyoutOpaqueBg:IsShown(), "Flyout shows opaque backdrop")
check(sidebar.flyoutShadow and sidebar.flyoutShadow:IsShown(), "Flyout shows right drop-shadow")
-- Slide-in mid-flight & completion
do
	ns._mmHostAnim.Step(0.05)
	local _, _, _, midX = sidebar:GetPoint(1)
	local midA = sidebar:GetAlpha()
	check(midX > -32 and midX < 0, "Slide-in mid-flight offsetX in (-32, 0), got " .. tostring(midX))
	check(midA > 0 and midA < 1, "Slide-in mid-flight alpha in (0, 1), got " .. tostring(midA))
	ns._mmHostAnim.Step(0.20)
	local _, _, _, endX = sidebar:GetPoint(1)
	check(endX == 0 and sidebar:GetAlpha() == 1 and sidebar.flyoutShadow:GetAlpha() == 1,
		"Slide-in completes at offsetX=0, alpha=1 (got x=" .. tostring(endX) .. ", a=" .. tostring(sidebar:GetAlpha()) .. ")")
	check(ns._mmHostAnim.IsRunning() == false, "Slide-in detaches animation ticker when complete")
end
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

	-- Unfocus searchBox & leave -> slides out smoothly and closes cleanly
	ui.searchBox.HasFocus = origHasFocus
	pending = {}
	fireScript(sidebar, "OnLeave")
	check(#pending == 1, "Leaving unfocused sidebar schedules close timer")
	pending[1].fn()
	check(not app.isSidebarFlyoutOpen() and sidebar:IsShown(),
		"Grace timer begins animated slide-out while sidebar stays visible mid-flight")
	ns._mmHostAnim.Step(0.04)
	do
		local _, _, _, outX = sidebar:GetPoint(1)
		local outA = sidebar:GetAlpha()
		check(sidebar:IsShown() and outX < 0 and outX > -32 and outA > 0 and outA < 1,
			"Slide-out mid-flight keeps sidebar shown and sliding left (x=" .. tostring(outX) .. ", a=" .. tostring(outA) .. ")")
	end
	ns._mmHostAnim.Step(0.20)
	check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and rail:IsShown(),
		"Flyout closes when cursor outside rail/sidebar/popover and searchBox unfocused")
	check(sidebar:GetAlpha() == 1 and sidebar.flyoutShadow:GetAlpha() == 1,
		"Completed slide-out resets sidebar and shadow alpha to 1")
	check(not sidebar.flyoutOpaqueBg:IsShown() and not sidebar.flyoutShadow:IsShown(),
		"Closing flyout hides opaque backdrop and drop-shadow")
	check(ns._mmHostAnim.IsRunning() == false, "Completed slide-out detaches animation ticker")

	-- Hovering sidebarOptionsHost while flyout is CLOSED must NOT pop open the left flyout
	if ui.sidebarOptionsHost then
		ui.sidebarOptionsHost:Show()
		ui.sidebarOptionsHost.mouseOver = true
		fireScript(ui.sidebarOptionsHost, "OnEnter")
		check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown(),
			"Hovering sidebarOptionsHost while flyout is closed does NOT pop left flyout")
		ui.sidebarOptionsHost.mouseOver = false
		ui.sidebarOptionsHost:Hide()
	end

	-- Keep open while sidebarOptionsHost is hovered (when flyout is already open)
	rail.mouseOver = true
	fireScript(rail, "OnEnter")
	ns._mmHostAnim.Step(0.20)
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

	-- Keep open while trafficLights or searchBox._mmClearBtn are hovered
	if ui.trafficLights and ui.trafficLights.closeBtn then
		ui.trafficLights.closeBtn.mouseOver = true
		pending = {}
		fireScript(sidebar, "OnLeave")
		pending[1].fn()
		check(app.isSidebarFlyoutOpen() and sidebar:IsShown(),
			"Flyout stays open while cursor is over trafficLights")
		ui.trafficLights.closeBtn.mouseOver = false
	end
	if ui.searchBox and ui.searchBox._mmClearBtn then
		ui.searchBox._mmClearBtn:Show()
		ui.searchBox._mmClearBtn.mouseOver = true
		pending = {}
		fireScript(sidebar, "OnLeave")
		pending[1].fn()
		check(app.isSidebarFlyoutOpen() and sidebar:IsShown(),
			"Flyout stays open while cursor is over searchBox._mmClearBtn")
		ui.searchBox._mmClearBtn.mouseOver = false
		ui.searchBox._mmClearBtn:Hide()
	end

	-- Mid-slide-out interruption: re-enter rail after Step(0.04) reverses smoothly back to open
	pending = {}
	fireScript(sidebar, "OnLeave")
	pending[1].fn()
	ns._mmHostAnim.Step(0.04)
	check(not app.isSidebarFlyoutOpen() and sidebar:IsShown(), "Mid-slide-out before re-hover")
	rail.mouseOver = true
	fireScript(rail, "OnEnter")
	rail.mouseOver = false
	check(app.isSidebarFlyoutOpen() and sidebar:IsShown(), "Re-entering rail mid-slide-out reopens flyout")
	ns._mmHostAnim.Step(0.20)
	do
		local _, _, _, revX = sidebar:GetPoint(1)
		check(app.isSidebarFlyoutOpen() and sidebar:IsShown() and revX == 0 and sidebar:GetAlpha() == 1 and not ns._mmHostAnim.IsRunning(),
			"Interrupted slide-out finishes cleanly open at offsetX=0, alpha=1 (x=" .. tostring(revX) .. ")")
	end
	app.closeSidebarFlyout()

	_G.C_Timer.After = origAfter
end

-- Clicking a nav button switches tab AND triggers smooth slide-out close
app.openSidebarFlyout(true)
check(app.isSidebarFlyoutOpen() and sidebar:IsShown(), "Flyout open before nav click")
local cratesBtn = ui.navBtns.crates
check(cratesBtn ~= nil, "Crates nav button exists")
fireScript(cratesBtn, "OnClick")
check(app.activeTab == "crates", "Clicking nav button switches activeTab to crates")
check(not app.isSidebarFlyoutOpen() and sidebar:IsShown(),
	"Clicking nav button begins animated slide-out while keeping sidebar visible mid-flight")
ns._mmHostAnim.Step(0.04)
do
	local _, _, _, navX = sidebar:GetPoint(1)
	check(sidebar:IsShown() and navX < 0 and navX > -32, "Nav-click slide-out shifts sidebar left mid-flight (x=" .. tostring(navX) .. ")")
end
ns._mmHostAnim.Step(0.20)
check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and rail:IsShown() and sidebar:GetAlpha() == 1 and not ns._mmHostAnim.IsRunning(),
	"Clicking nav button completes flyout slide-out and keeps collapsed rail visible")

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
check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and not rail:IsShown() and not ns._mmHostAnim.IsRunning(),
	"Minimizing closes flyout immediately and hides collapsedSidebarRail")

app.setMinimized(false)
check(not app._minimized and rail:IsShown() and not sidebar:IsShown() and panel:GetWidth() == 1660,
	"Un-minimizing restores collapsedSidebarRail and collapsed width 1660")

-- Switching to bags hides rail and closes flyout immediately
app.openSidebarFlyout(true)
app.setTab("bags")
check(not app.isSidebarFlyoutOpen() and not rail:IsShown() and not sidebar:IsShown() and not ns._mmHostAnim.IsRunning(),
	"Bags mode hides collapsedSidebarRail and closes flyout immediately")
app.setTab("dashboard")
check(rail:IsShown() and not sidebar:IsShown(), "Returning from bags restores collapsedSidebarRail")

-- Hiding panel closes open flyout immediately
app.openSidebarFlyout(true)
check(app.isSidebarFlyoutOpen(), "Flyout open before panel:Hide()")
panel:Hide()
check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and not ns._mmHostAnim.IsRunning(),
	"Hiding panel closes flyout immediately")

-- Calling setSidebarCollapsed while panel is hidden skips refreshSkinLayout(true)
do
	local origSkin = app.refreshSkinLayout
	local skinCalls = 0
	app.refreshSkinLayout = function(f)
		skinCalls = skinCalls + 1
		return origSkin(f)
	end
	app.setSidebarCollapsed(true, true)
	app.refreshSkinLayout = origSkin
	check(skinCalls == 0, "setSidebarCollapsed skips refreshSkinLayout(true) while panel is hidden")
end
panel:Show()

-- Opening/closing flyout does not invalidate _lastSkinLayoutSig
do
	local sigBefore = app._lastSkinLayoutSig
	app.openSidebarFlyout(true)
	app.refreshSkinLayout(false)
	check(app._lastSkinLayoutSig == sigBefore, "Opening flyout preserves _lastSkinLayoutSig (flyout omitted from sig)")
	app.closeSidebarFlyout()
end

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
	app.openSidebarFlyout(true)
	check(sidebar:GetWidth() == 220 and sidebar.flyoutOpaqueBg:IsShown() and sidebar.flyoutShadow:IsShown(),
		skin .. " flyout opens at exact 220px with opaque backdrop and shadow")
	local l = Theme.GetSkinInset(skin)
	local _, _, _, sx = sidebar:GetPoint(1)
	check(sx == l, skin .. " flyout immediate open lands at exact skin inset l=" .. tostring(l) .. ", got " .. tostring(sx))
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

---------------------------------------------------------------------------------------------------
-- 8. Tight-Width Header Overlap Guard (1136px Goblin, 1320px Goblin, 1140px Apple)
---------------------------------------------------------------------------------------------------
do
	local rb = ui.winChrome and ui.winChrome.ahRefresh and ui.winChrome.ahRefresh.button
	local origRbW = rb and rb:GetWidth() or 24
	local origCartW = ui.topCartBtn and ui.topCartBtn:GetWidth() or 120
	local origTbW = ui.toolbar:GetWidth()
	ui.toolbar:SetWidth(100) -- use fallback width calculation matching initial layout
	if ui.topCartBtn then ui.topCartBtn:SetWidth(184) end

	-- Goblin 1136px collapsed with 78px Scan AH button engages compactEcon without overlap
	app.applyUiSkin("goblin")
	wCtrl:SetSize(1320, 730)
	app.setSidebarCollapsed(true)
	if rb then rb:SetWidth(78) end
	local wGob1136 = ui._updateStatusCapsuleWidth("Auto \194\183 Normal \194\183 Horde", "No AH Scan Yet")
	check(ui.statusCapsule._compactEcon == true and wGob1136 <= 268,
		"Goblin 1136px collapsed engages compactEcon cleanly (w=" .. tostring(wGob1136) .. ")")

	-- Goblin 1320px expanded with long brandSubFs engages compactEcon without overlap
	app.setSidebarCollapsed(false)
	if ui.brandSubFs then ui.brandSubFs:SetText("Leatherworking 250 / Tailoring 225 / Herbalism 250") end
	if rb then rb:SetWidth(24) end
	local wGob1320 = ui._updateStatusCapsuleWidth("Auto \194\183 Normal \194\183 Horde", "AH Ready")
	check(ui.statusCapsule._compactEcon == true and wGob1320 <= 200,
		"Goblin 1320px expanded engages compactEcon cleanly (w=" .. tostring(wGob1320) .. ")")

	-- Apple 1140px collapsed engages compactEcon cleanly with bumped leftUsed=498
	app.applyUiSkin("standard")
	wCtrl:SetSize(1320, 730)
	app.setSidebarCollapsed(true)
	local wApp1140 = ui._updateStatusCapsuleWidth("Auto \194\183 Normal \194\183 Horde", "AH Ready")
	check(ui.statusCapsule._compactEcon == true and wApp1140 <= 192,
		"Apple 1140px collapsed engages compactEcon cleanly (w=" .. tostring(wApp1140) .. ")")

	app.setSidebarCollapsed(false)
	if rb then rb:SetWidth(origRbW) end
	if ui.topCartBtn then ui.topCartBtn:SetWidth(origCartW) end
	ui.toolbar:SetWidth(origTbW)
end

---------------------------------------------------------------------------------------------------
-- 9. C3 #2: Docked Baron Hide()->Show() anchor preservation & nav-click flyoutClosing guard
---------------------------------------------------------------------------------------------------
do
	-- 9a. Docked Baron sidebar anchors survive panel:Hide()->Show() without reset to (0, 0)
	app.applyUiSkin("goblin")
	app.setSidebarCollapsed(false)
	panel:Show()
	local ptBefore, _, _, xBefore, yBefore = sidebar:GetPoint(1)
	check(ptBefore == "TOPLEFT" and yBefore < -40,
		"C3 #2: Docked Baron sidebar starts below skin header (y=" .. tostring(yBefore) .. ")")
	local closedResult = app.closeSidebarFlyout()
	check(closedResult == false, "C3 #2: closeSidebarFlyout early-returns false when flyout never opened")
	local _, _, _, xMid, yMid = sidebar:GetPoint(1)
	check(xMid == xBefore and yMid == yBefore,
		"C3 #2: closeSidebarFlyout no-op preserves docked Baron sidebar anchors (got " .. tostring(xMid) .. "," .. tostring(yMid) .. ")")
	panel:Hide()
	panel:Show()
	local _, _, _, xAfter, yAfter = sidebar:GetPoint(1)
	check(xAfter == xBefore and yAfter == yBefore,
		"C3 #2: Baron Hide()->Show() preserves docked sidebar anchors (got " .. tostring(xAfter) .. "," .. tostring(yAfter) .. ")")

	-- 9b. Nav click disables mouse on closing buttons & suppresses hover-reopen during flyoutClosing
	app.applyUiSkin("standard")
	app.setSidebarCollapsed(true)
	app.openSidebarFlyout(true)
	local nb = ui.navBtns.crates
	fireScript(nb, "OnClick")
	check(app._sidebarFlyoutClosing == true, "C3 #2: nav click enters flyoutClosing")
	if nb.IsMouseEnabled then
		check(nb:IsMouseEnabled() == false, "C3 #2: nav button mouse disabled during flyoutClosing")
	end
	rail.mouseOver = true
	fireScript(rail, "OnEnter")
	rail.mouseOver = false
	check(not app.isSidebarFlyoutOpen() and app._sidebarFlyoutClosing == true,
		"C3 #2: hover on rail during nav-click flyoutClosing does NOT reopen flyout")
	ns._mmHostAnim.Step(0.25)
	check(not app._sidebarFlyoutClosing and not sidebar:IsShown(),
		"C3 #2: nav-click slide-out finishes cleanly")
	if nb.IsMouseEnabled then
		check(nb:IsMouseEnabled() == true, "C3 #2: nav button mouse re-enabled after flyout close completes")
	end
	app.setSidebarCollapsed(false)
end

print(string.format("PASS: Collapsible Sidebar suite: %d assertions, 0 failures", n))
