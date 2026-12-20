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
		function gt:IsOwned(owner)
			return self._owner == owner and self:IsShown()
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
local flyoutClip = ui.sidebarFlyoutClip
local sidebar = ui.sidebar
local rightPane = ui.rightPane
local menuBtn = ui.collapsedMenuBtn
local expandBtn = ui.collapsedExpandBtn
local collapseBtn = ui.sidebarCollapseBtn
local wCtrl = ui.winChrome and ui.winChrome.window

check(rail ~= nil and rail:GetWidth() == 36, "collapsedSidebarRail exists with 36px width")
check(not rail:IsShown(), "collapsedSidebarRail hidden when expanded")
check(flyoutClip ~= nil and flyoutClip:GetParent() == panel and flyoutClip:DoesClipChildren() == true,
	"sidebarFlyoutClip exists on panel with SetClipsChildren(true)")
check(not flyoutClip:IsShown(), "sidebarFlyoutClip hidden when expanded")
check(sidebar.flyoutShadow ~= nil and sidebar.flyoutShadow:GetWidth() == 18 and #(sidebar.flyoutShadow.strips or {}) == 6,
	"flyoutShadow uses 6 smooth 3px strips (18px total)")
check(type(Theme.EASINGS.easeOutQuint) == "function"
	and Theme.EASINGS.easeOutQuint(0) == 0
	and Theme.EASINGS.easeOutQuint(1) == 1
	and math.abs(Theme.EASINGS.easeOutQuint(0.5) - 0.96875) < 1e-6,
	"Theme.EASINGS.easeOutQuint registered with exact quintic curve")
check(ui.winChrome ~= nil and ui.winChrome.deco ~= nil, "winChrome exposes deco frame")
check(menuBtn ~= nil and menuBtn:GetWidth() == 30 and menuBtn:GetHeight() == 30, "collapsedMenuBtn is 30x30")
check(expandBtn ~= nil and expandBtn.labelFs and expandBtn.labelFs:GetText() == ">", "collapsedExpandBtn shows '>'")
check(collapseBtn ~= nil and collapseBtn:GetParent() == sidebar and collapseBtn.labelFs:GetText() == "<",
	"sidebarCollapseBtn exists on sidebar header with '<'")
check(wCtrl ~= nil and type(wCtrl.SetMinWidthAdjustment) == "function" and type(wCtrl.GetMinimumWidth) == "function",
	"UI_Window controller exposes SetMinWidthAdjustment and GetMinimumWidth")

-- Zero idle OnUpdate on rail, clip viewport, or sidebar
check(rail:GetScript("OnUpdate") == nil, "collapsedSidebarRail has zero OnUpdate")
check(flyoutClip:GetScript("OnUpdate") == nil, "sidebarFlyoutClip has zero OnUpdate")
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
	-- Verify scopeSeg/charScopeSeg removed and sidebarCollapseBtn aligns with top-anchored searchWrap
	local cPt, cRel, cRelPt, cX, cY = collapseBtn:GetPoint(1)
	local swPt, swRel, swRelPt, swX, swY = ui.searchWrap:GetPoint(1)
	check(ui.scopeSeg == nil and ui.charScopeSeg == nil, "Goblin skin has no scopeSeg or charScopeSeg widget")
	check(swPt == "TOPLEFT" and swRel == sidebar and swRelPt == "TOPLEFT" and swX == 12 and swY == -8,
		"Goblin searchWrap anchors cleanly at top of sidebar TOPLEFT (12, -8) with zero dead gap")
	check(cPt == "TOPRIGHT" and cRel == sidebar and cRelPt == "TOPRIGHT" and cX == -10 and cY == -9,
		"Goblin sidebarCollapseBtn sits at TOPRIGHT (-10, -9) aligned with searchWrap")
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
check(rail:IsShown() and not sidebar:IsShown() and not flyoutClip:IsShown() and not app.isSidebarFlyoutOpen(),
	"Collapsed idle state before hover")

local baseSidebarLvl = sidebar:GetFrameLevel()
local baseChromeLvl = ui.winChrome.warcraftChrome.frame:GetFrameLevel()
local baseDecoLvl = ui.winChrome.deco:GetFrameLevel()
local baseResizeGripLvl = ui.winChrome.resizeGrip:GetFrameLevel()

-- Hover menuBtn: check exact tooltip, clipped viewport, outer frame on top, & smooth full-width slide-in
menuBtn.mouseOver = true
fireScript(menuBtn, "OnEnter")
check(tooltipHas("Hover to open menu \194\183 Click to dock sidebar"),
	"collapsedMenuBtn tooltip matches exact required wording")
check(app.isSidebarFlyoutOpen() and flyoutClip:IsShown() and sidebar:IsShown() and sidebar:GetWidth() == 216,
	"Hovering rail/menuBtn opens sidebar flyout inside clipped viewport at exact full width 216px")
check(sidebar:GetParent() == flyoutClip and flyoutClip:GetWidth() == 238,
	"Flyout reparents sidebar into sidebarFlyoutClip (width = 216 + 22 = 238, got " .. tostring(flyoutClip:GetWidth()) .. ")")
check(flyoutClip:GetFrameLevel() == rightPane:GetFrameLevel() + 64,
	"sidebarFlyoutClip sits at flyLvl - 1")
check(sidebar:GetFrameLevel() == rightPane:GetFrameLevel() + 65,
	"Flyout sidebar elevated to rightPane:GetFrameLevel() + 65 (got " .. tostring(sidebar:GetFrameLevel()) .. " vs " .. tostring(rightPane:GetFrameLevel() + 65) .. ")")
check(ui.winChrome.warcraftChrome.frame:GetFrameLevel() == sidebar:GetFrameLevel() + 8
	and ui.winChrome.warcraftChrome.frame:GetFrameLevel() > sidebar:GetFrameLevel(),
	"Outer warcraftChrome.frame elevated strictly above flyout sidebar (got " .. tostring(ui.winChrome.warcraftChrome.frame:GetFrameLevel()) .. ")")
check(ui.winChrome.deco:GetFrameLevel() == sidebar:GetFrameLevel() + 8
	and ui.winChrome.deco:GetFrameLevel() > sidebar:GetFrameLevel(),
	"Outer winChrome.deco elevated strictly above flyout sidebar (got " .. tostring(ui.winChrome.deco:GetFrameLevel()) .. ")")
check(ui.winChrome.resizeGrip:GetFrameLevel() == sidebar:GetFrameLevel() + 10
	and ui.winChrome.resizeGrip:GetFrameLevel() > ui.winChrome.warcraftChrome.frame:GetFrameLevel(),
	"resizeGrip elevated strictly above warcraftChrome.frame (got " .. tostring(ui.winChrome.resizeGrip:GetFrameLevel()) .. ")")
check(sidebar.flyoutOpaqueBgGlass and sidebar.flyoutOpaqueBgGlass:IsShown()
	and sidebar.flyoutOpaqueBg and not sidebar.flyoutOpaqueBg:IsShown(),
	"Standard flyout shows rounded glass_r22 opaque backdrop and hides rectangular backdrop")
check(sidebar.flyoutShadow and sidebar.flyoutShadow:IsShown(), "Flyout shows right drop-shadow")
-- Slide-in mid-flight (full-width sub-pixel travel, decoupled alpha, shadow bloom, rail crossfade) & completion
do
	ns._mmHostAnim.Step(0.01)
	local _, midRel, _, midX = sidebar:GetPoint(1)
	local midA = sidebar:GetAlpha()
	local midShadowA = sidebar.flyoutShadow:GetAlpha()
	local midRailA = rail:GetAlpha()
	check(midRel == flyoutClip, "Slide-in anchors sidebar relative to sidebarFlyoutClip")
	check(midX > -216 and midX < 0, "Early slide-in full-width offsetX in (-216, 0), got " .. tostring(midX))
	check(math.abs(midX - math.floor(midX)) > 1e-4, "Slide-in uses smooth sub-pixel floats (no floor stepping), got " .. tostring(midX))
	check(midA > 0 and midA < 1, "Early slide-in decoupled alpha in (0, 1), got " .. tostring(midA))
	check(midShadowA > 0 and midShadowA < midA, "Early slide-in drop-shadow blooms behind sidebar alpha (shadow=" .. tostring(midShadowA) .. ", sb=" .. tostring(midA) .. ")")
	check(midRailA > 0.35 and midRailA < 1, "Early slide-in crossfades rail alpha in (0.35, 1), got " .. tostring(midRailA))

	ns._mmHostAnim.Step(0.04)
	local _, _, _, midX2 = sidebar:GetPoint(1)
	local midA2 = sidebar:GetAlpha()
	local midShadowA2 = sidebar.flyoutShadow:GetAlpha()
	local midRailA2 = rail:GetAlpha()
	check(midX2 > midX and midX2 < 0, "Mid slide-in advances smoothly rightward (x1=" .. tostring(midX) .. ", x2=" .. tostring(midX2) .. ")")
	check(midA2 == 1, "Decoupled sidebar alpha reaches solid 1.0 early while still sliding (a=" .. tostring(midA2) .. ")")
	check(midShadowA2 > midShadowA and midShadowA2 < 1, "Drop-shadow continues blooming mid-flight (s=" .. tostring(midShadowA2) .. ")")
	check(math.abs(midRailA2 - 0.35) < 1e-6, "Rail crossfades to 0.35 floor mid-flight (r=" .. tostring(midRailA2) .. ")")

	ns._mmHostAnim.Step(0.25)
	local _, endRel, _, endX = sidebar:GetPoint(1)
	check(endRel == flyoutClip and endX == 0 and sidebar:GetAlpha() == 1 and sidebar.flyoutShadow:GetAlpha() == 1
		and math.abs(rail:GetAlpha() - 0.35) < 1e-6,
		"Slide-in completes at offsetX=0, alpha=1, shadow=1, rail=0.35 (got x=" .. tostring(endX) .. ", a=" .. tostring(sidebar:GetAlpha()) .. ")")
	check(ns._mmHostAnim.IsRunning() == false, "Slide-in detaches animation ticker when complete")
end
do
	local rpPt, rpRel, rpRelPt = rightPane:GetPoint(1)
	check(rpPt == "TOPLEFT" and rpRel == rail and rpRelPt == "TOPRIGHT",
		"Opening flyout does NOT shift rightPane anchor away from collapsedSidebarRail")
end

-- Elevate sidebarOptionsHost strictly above elevated warcraftChrome.frame & resizeGrip when shown
if ui.sidebarOptionsHost then
	ui.sidebarOptionsHost:Show()
	app.openSidebarFlyout()
	check(ui.sidebarOptionsHost:GetFrameLevel() > ui.winChrome.warcraftChrome.frame:GetFrameLevel()
		and ui.sidebarOptionsHost:GetFrameLevel() >= sidebar:GetFrameLevel() + 14,
		"sidebarOptionsHost elevated strictly above elevated outer chrome (>= flyLvl + 14, got " .. tostring(ui.sidebarOptionsHost:GetFrameLevel()) .. ")")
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
		local _, outRel, _, outX = sidebar:GetPoint(1)
		local outShadowA = sidebar.flyoutShadow:GetAlpha()
		check(sidebar:IsShown() and flyoutClip:IsShown() and outRel == flyoutClip and outX < 0 and outX > -216
			and outShadowA > 0 and outShadowA < 1,
			"Slide-out early mid-flight keeps sidebar clipped and sliding left (x=" .. tostring(outX) .. ", shadow=" .. tostring(outShadowA) .. ")")
	end
	ns._mmHostAnim.Step(0.06)
	do
		local _, _, _, outX2 = sidebar:GetPoint(1)
		local outA2 = sidebar:GetAlpha()
		local outRailA2 = rail:GetAlpha()
		check(sidebar:IsShown() and outX2 < 0 and outX2 > -216 and outA2 > 0 and outA2 < 1 and outRailA2 > 0.35 and outRailA2 < 1,
			"Slide-out late mid-flight ramps sidebar alpha down & restores rail alpha (x=" .. tostring(outX2) .. ", a=" .. tostring(outA2) .. ", rail=" .. tostring(outRailA2) .. ")")
	end
	ns._mmHostAnim.Step(0.15)
	check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and not flyoutClip:IsShown() and rail:IsShown(),
		"Flyout closes and hides clip viewport when cursor outside rail/sidebar/popover and searchBox unfocused")
	check(sidebar:GetParent() == panel, "Completed slide-out reparents sidebar back to panel")
	check(sidebar:GetAlpha() == 1 and sidebar.flyoutShadow:GetAlpha() == 1 and rail:GetAlpha() == 1,
		"Completed slide-out resets sidebar, shadow, and rail alpha to 1")
	check(sidebar:GetFrameLevel() == baseSidebarLvl
		and ui.winChrome.warcraftChrome.frame:GetFrameLevel() == baseChromeLvl
		and ui.winChrome.deco:GetFrameLevel() == baseDecoLvl
		and ui.winChrome.resizeGrip:GetFrameLevel() == baseResizeGripLvl,
		"Completed slide-out restores exact base frame levels for sidebar, warcraftChrome, deco, and resizeGrip")
	check(not sidebar.flyoutOpaqueBg:IsShown() and not sidebar.flyoutOpaqueBgGlass:IsShown() and not sidebar.flyoutShadow:IsShown(),
		"Closing flyout hides both opaque backdrops and drop-shadow")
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
	ns._mmHostAnim.Step(0.30)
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
	ns._mmHostAnim.Step(0.30)
	do
		local _, revRel, _, revX = sidebar:GetPoint(1)
		check(app.isSidebarFlyoutOpen() and sidebar:IsShown() and revRel == flyoutClip and revX == 0 and sidebar:GetAlpha() == 1 and not ns._mmHostAnim.IsRunning(),
			"Interrupted slide-out finishes cleanly open at offsetX=0, alpha=1 (x=" .. tostring(revX) .. ")")
	end
	app.closeSidebarFlyout()

	_G.C_Timer.After = origAfter
end

-- Clicking a nav button switches tab AND keeps flyout open while hovered; closes on hover leave
app.openSidebarFlyout(true)
check(app.isSidebarFlyoutOpen() and sidebar:IsShown(), "Flyout open before nav click")
local cratesBtn = ui.navBtns.crates
check(cratesBtn ~= nil, "Crates nav button exists")
cratesBtn.mouseOver = true
fireScript(cratesBtn, "OnClick")
check(app.activeTab == "crates", "Clicking nav button switches activeTab to crates")
check(app.isSidebarFlyoutOpen() and not app._sidebarFlyoutClosing and sidebar:IsShown() and flyoutClip:IsShown(),
	"Clicking nav button keeps flyout open while cursor stays over menu")
check((not cratesBtn.IsMouseEnabled) or cratesBtn:IsMouseEnabled() == true,
	"Clicking nav button keeps nav button mouse-enabled while flyout remains open")
do
	local origAfter = _G.C_Timer.After
	local pending = {}
	_G.C_Timer.After = function(delay, fn)
		pending[#pending + 1] = { delay = delay, fn = fn }
	end
	cratesBtn.mouseOver = false
	fireScript(cratesBtn, "OnLeave")
	_G.C_Timer.After = origAfter
	check(#pending == 1, "Leaving menu after nav click schedules 0.22s close grace timer")
	pending[1].fn()
	check(not app.isSidebarFlyoutOpen() and sidebar:IsShown(),
		"Grace timer after leaving begins smooth animated slide-out")
	ns._mmHostAnim.Step(0.04)
	do
		local _, navRel, _, navX = sidebar:GetPoint(1)
		check(sidebar:IsShown() and navRel == flyoutClip and navX < 0 and navX > -216,
			"Hover-leave slide-out shifts sidebar left inside clip viewport mid-flight (x=" .. tostring(navX) .. ")")
	end
	ns._mmHostAnim.Step(0.25)
	check(not app.isSidebarFlyoutOpen() and not sidebar:IsShown() and not flyoutClip:IsShown() and sidebar:GetParent() == panel
		and rail:IsShown() and sidebar:GetAlpha() == 1 and rail:GetAlpha() == 1 and not ns._mmHostAnim.IsRunning(),
		"Hover-leave slide-out finishes cleanly, reparents sidebar, hides clip viewport, and keeps collapsed rail visible")
end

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
	check(sidebar:GetWidth() == 216 and sidebar.flyoutOpaqueBgGlass:IsShown() and not sidebar.flyoutOpaqueBg:IsShown(),
		"Apple " .. mode .. " flyout width=216 + rounded glass opaque backdrop (rectangular hidden)")
	app.closeSidebarFlyout()
end

for _, skin in ipairs({ "goblin", "human", "night_elf", "orc", "undead" }) do
	app.applyUiSkin(skin)
	check(rail:IsShown() and rail:GetWidth() == 36, skin .. " shows 36px rail")
	check(rail.skinBackground and rail.skinBackground:IsShown(), skin .. " paints custom sidebar_bg on rail")
	local skinBaseChrome = ui.winChrome.warcraftChrome.frame:GetFrameLevel()
	app.openSidebarFlyout(true)
	check(sidebar:GetWidth() == 220 and sidebar:GetParent() == flyoutClip and flyoutClip:IsShown() and flyoutClip:GetWidth() == 242
		and sidebar.flyoutOpaqueBg:IsShown() and sidebar.flyoutShadow:IsShown(),
		skin .. " flyout opens inside 242px clipped viewport at exact 220px with opaque backdrop and shadow")
	local l, top = Theme.GetSkinInset(skin)
	local _, clipRel, _, clipX, clipY = flyoutClip:GetPoint(1)
	local _, sbRel, _, sx = sidebar:GetPoint(1)
	check(clipRel == panel and clipX == l and clipY == -(top + 54),
		skin .. " flyoutClip anchors strictly inside outer border inset (l=" .. tostring(l) .. ", y=" .. tostring(-(top + 54)) .. "; got " .. tostring(clipX) .. "," .. tostring(clipY) .. ")")
	check(sbRel == flyoutClip and sx == 0,
		skin .. " flyout immediate open lands at offsetX=0 inside flyoutClip, got " .. tostring(sx))
	check(ui.winChrome.warcraftChrome.frame:GetFrameLevel() > sidebar:GetFrameLevel()
		and ui.winChrome.resizeGrip:GetFrameLevel() > ui.winChrome.warcraftChrome.frame:GetFrameLevel(),
		skin .. " keeps outer warcraftChrome & resizeGrip strictly above open flyout")
	app.closeSidebarFlyout()
	check(not flyoutClip:IsShown() and sidebar:GetParent() == panel
		and ui.winChrome.warcraftChrome.frame:GetFrameLevel() == skinBaseChrome,
		skin .. " flyout close hides clip viewport, reparents sidebar to panel, and restores chrome frame level")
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

	-- Apple 1140px collapsed: without scopeSeg in toolbar, full statusCapsule fits cleanly for both 102px empty cart and 184px max cart;
	-- narrow toolbar still engages compactEcon cleanly without overlap
	app.applyUiSkin("standard")
	wCtrl:SetSize(1320, 730)
	app.setSidebarCollapsed(true)
	local wApp1140Empty = ui._updateStatusCapsuleWidth("Auto \194\183 Normal \194\183 Horde", "AH Ready")
	check(ui.statusCapsule._compactEcon == false and wApp1140Empty <= 440,
		"Apple 1140px collapsed with 102px cart fits full statusCapsule (w=" .. tostring(wApp1140Empty) .. ")")
	if ui.topCartBtn then ui.topCartBtn:SetWidth(184) end
	local wApp1140 = ui._updateStatusCapsuleWidth("Auto \194\183 Normal \194\183 Horde", "AH Ready")
	check(ui.statusCapsule._compactEcon == false and wApp1140 <= 440,
		"Apple 1140px collapsed with 184px cart fits full statusCapsule without scopeSeg (w=" .. tostring(wApp1140) .. ")")
	ui.toolbar:SetWidth(440)
	local wAppNarrow = ui._updateStatusCapsuleWidth("Auto \194\183 Normal \194\183 Horde", "AH Ready")
	check(ui.statusCapsule._compactEcon == true and wAppNarrow <= 200,
		"Apple narrow toolbar (tbW=440) still engages compactEcon cleanly (w=" .. tostring(wAppNarrow) .. ")")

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

	-- 9b. Nav click preserves open flyout & mouse; animated closeSidebarFlyout disables mouse & suppresses rail reopen during flyoutClosing
	app.applyUiSkin("standard")
	app.setSidebarCollapsed(true)
	app.openSidebarFlyout(true)
	local nb = ui.navBtns.crates
	fireScript(nb, "OnClick")
	check(app.isSidebarFlyoutOpen() and not app._sidebarFlyoutClosing and sidebar:IsShown(),
		"Nav click preserves open flyout without forcing slide-out")
	if nb.IsMouseEnabled then
		check(nb:IsMouseEnabled() == true, "Nav button remains mouse-enabled after switching tab")
	end
	app.closeSidebarFlyout(true, true)
	check(app._sidebarFlyoutClosing == true, "C3 #2: animated close with suppressReopen enters flyoutClosing")
	if nb.IsMouseEnabled then
		check(nb:IsMouseEnabled() == false, "C3 #2: nav button mouse disabled during flyoutClosing")
	end
	rail.mouseOver = true
	fireScript(rail, "OnEnter")
	rail.mouseOver = false
	check(not app.isSidebarFlyoutOpen() and app._sidebarFlyoutClosing == true,
		"C3 #2: hover on rail during suppressReopen flyoutClosing does NOT reopen flyout")
	ns._mmHostAnim.Step(0.25)
	check(not app._sidebarFlyoutClosing and not sidebar:IsShown(),
		"C3 #2: suppressed slide-out finishes cleanly")
	if nb.IsMouseEnabled then
		check(nb:IsMouseEnabled() == true, "C3 #2: nav button mouse re-enabled after flyout close completes")
	end
	app.setSidebarCollapsed(false)
end

---------------------------------------------------------------------------------------------------
-- 10. Reduced Motion Snap (Instant Clipped Open/Close with Zero Active Tweens)
---------------------------------------------------------------------------------------------------
do
	local prevRM = Theme.AnimationsDisabled()
	app.applyUiSkin("goblin")
	app.setSidebarCollapsed(true)
	local rmBaseChrome = ui.winChrome.warcraftChrome.frame:GetFrameLevel()
	local rmBaseSidebar = sidebar:GetFrameLevel()
	Theme.SetAnimationsDisabled(true)

	-- Open snaps immediately without starting a tween
	app.openSidebarFlyout(false)
	local _, rmRel, _, rmX = sidebar:GetPoint(1)
	check(app.isSidebarFlyoutOpen() and flyoutClip:IsShown() and sidebar:IsShown()
		and sidebar:GetParent() == flyoutClip and rmRel == flyoutClip and rmX == 0
		and sidebar:GetAlpha() == 1 and sidebar.flyoutShadow:GetAlpha() == 1
		and math.abs(rail:GetAlpha() - 0.35) < 1e-6
		and not ns._mmHostAnim.IsRunning(),
		"Reduced Motion open snaps immediately to offsetX=0, alpha=1 with zero active tweens")
	check(ui.winChrome.warcraftChrome.frame:GetFrameLevel() > sidebar:GetFrameLevel(),
		"Reduced Motion open keeps outer frame chrome strictly above flyout")

	-- Animated close snaps immediately and restores parent, clip visibility, alphas, and base levels
	app.closeSidebarFlyout(true)
	check(not app.isSidebarFlyoutOpen() and not app._sidebarFlyoutClosing
		and not flyoutClip:IsShown() and not sidebar:IsShown() and rail:IsShown()
		and sidebar:GetParent() == panel
		and sidebar:GetAlpha() == 1 and sidebar.flyoutShadow:GetAlpha() == 1 and rail:GetAlpha() == 1
		and sidebar:GetFrameLevel() == rmBaseSidebar
		and ui.winChrome.warcraftChrome.frame:GetFrameLevel() == rmBaseChrome
		and not ns._mmHostAnim.IsRunning(),
		"Reduced Motion close snaps immediately and restores parent, clip viewport, alphas, and base levels")

	Theme.SetAnimationsDisabled(prevRM)
	app.setSidebarCollapsed(false)
end

---------------------------------------------------------------------------------------------------
-- 11. R2 #1: 2nd-Open Cycle with Simulated WoW SetParent Level Inheritance & Clip Level Reset
---------------------------------------------------------------------------------------------------
do
	app.applyUiSkin("goblin")
	app.setSidebarCollapsed(true)
	local panelLvl = panel:GetFrameLevel()
	sidebar:SetFrameLevel(panelLvl + 1)
	local origSetParent = sidebar.SetParent
	sidebar.SetParent = function(self, p)
		origSetParent(self, p)
		if p and p.GetFrameLevel and self.SetFrameLevel then
			self:SetFrameLevel((p:GetFrameLevel() or 1) + 1)
		end
	end

	for openIdx = 1, 3 do
		app.openSidebarFlyout(true)
		check(sidebar:GetParent() == flyoutClip and flyoutClip:GetFrameLevel() == math.max(rightPane:GetFrameLevel(), panelLvl) + 64,
			"R2 #1 open #" .. openIdx .. ": flyoutClip elevated to flyLvl - 1")
		app.closeSidebarFlyout()
		check(flyoutClip:GetFrameLevel() == panelLvl + 1 and sidebar.flyoutShadow:GetFrameLevel() == panelLvl + 1,
			"R2 #1 close #" .. openIdx .. ": flyoutClip & flyoutShadow reset to panelLvl + 1 (got clip="
			.. tostring(flyoutClip:GetFrameLevel()) .. ", shadow=" .. tostring(sidebar.flyoutShadow:GetFrameLevel()) .. ")")
		check(sidebar:GetFrameLevel() == panelLvl + 1,
			"R2 #1 close #" .. openIdx .. ": sidebar restored to pre-reparent base offset (got " .. tostring(sidebar:GetFrameLevel()) .. ")")
		check(sidebar:GetFrameLevel() < ui.winChrome.warcraftChrome.frame:GetFrameLevel()
			and sidebar:GetFrameLevel() < ui.winChrome.deco:GetFrameLevel(),
			"R2 #1 close #" .. openIdx .. ": sidebar stays strictly below warcraftChrome.frame and deco")
	end

	app.setSidebarCollapsed(false)
	check(sidebar:GetFrameLevel() < ui.winChrome.warcraftChrome.frame:GetFrameLevel()
		and sidebar:GetFrameLevel() < ui.winChrome.deco:GetFrameLevel(),
		"R2 #1 docked after 3 opens: sidebar remains strictly below outer warcraftChrome and deco")
	sidebar.SetParent = origSetParent
end

---------------------------------------------------------------------------------------------------
-- 12. R2 #2 & #9: Standard Light/Dark Rounded glass_r22 Backdrop & Light Shadow vs Warcraft Rect
---------------------------------------------------------------------------------------------------
do
	app.setSidebarCollapsed(true)
	for _, mode in ipairs({ "dark", "light" }) do
		app.applyUiSkin("standard")
		Theme.SetMode(mode)
		app.openSidebarFlyout(true)
		check(sidebar.flyoutOpaqueBgGlass and sidebar.flyoutOpaqueBgGlass:IsShown(),
			"R2 #2 Standard " .. mode .. ": shows rounded flyoutOpaqueBgGlass")
		check(sidebar.flyoutOpaqueBg and not sidebar.flyoutOpaqueBg:IsShown(),
			"R2 #2 Standard " .. mode .. ": hides square flyoutOpaqueBg")
		local piece1 = sidebar.flyoutOpaqueBgGlass.fill and sidebar.flyoutOpaqueBgGlass.fill.pieces and sidebar.flyoutOpaqueBgGlass.fill.pieces[1]
		check(piece1 ~= nil and piece1:GetTexture() == Theme.ASSETS.glass_r22_openright_fill,
			"R2 #2 Standard " .. mode .. ": uses glass_r22_openright_fill texture")
		check(piece1._vertexColor and math.abs((piece1._vertexColor[4] or 0) - 1.0) < 1e-6,
			"R2 #2 Standard " .. mode .. ": opaque glass fill has alpha == 1.0")
		local strip1A = sidebar.flyoutShadow.strips[1]._colorTexture and sidebar.flyoutShadow.strips[1]._colorTexture[4] or 0
		local expStrip1A = (mode == "light") and (0.34 * 0.58) or 0.34
		check(math.abs(strip1A - expStrip1A) < 1e-4,
			"R2 #9 Standard " .. mode .. ": flyoutShadow strip 1 alpha == " .. tostring(expStrip1A) .. " (got " .. tostring(strip1A) .. ")")
		app.closeSidebarFlyout()
		check(not sidebar.flyoutOpaqueBg:IsShown() and not sidebar.flyoutOpaqueBgGlass:IsShown(),
			"R2 #2 Standard " .. mode .. ": close hides both backdrops")
	end

	for _, skin in ipairs({ "goblin", "human", "night_elf", "orc", "undead" }) do
		app.applyUiSkin(skin)
		app.openSidebarFlyout(true)
		check(sidebar.flyoutOpaqueBg and sidebar.flyoutOpaqueBg:IsShown(),
			"R2 #2 " .. skin .. ": shows rectangular inset flyoutOpaqueBg")
		check(sidebar.flyoutOpaqueBgGlass and not sidebar.flyoutOpaqueBgGlass:IsShown(),
			"R2 #2 " .. skin .. ": hides rounded flyoutOpaqueBgGlass")
		local strip1A = sidebar.flyoutShadow.strips[1]._colorTexture and sidebar.flyoutShadow.strips[1]._colorTexture[4] or 0
		check(math.abs(strip1A - 0.34) < 1e-4,
			"R2 #9 " .. skin .. ": flyoutShadow strip 1 uses full dark alpha 0.34 (got " .. tostring(strip1A) .. ")")
		app.closeSidebarFlyout()
		check(not sidebar.flyoutOpaqueBg:IsShown() and not sidebar.flyoutOpaqueBgGlass:IsShown(),
			"R2 #2 " .. skin .. ": close hides both backdrops")
	end
	app.setSidebarCollapsed(false)
end

---------------------------------------------------------------------------------------------------
-- 13. R2 #3 & #7: Mouse-Blocking Lifecycle (sidebar, trafficLights, scopeSeg mid-close switch) & Tooltip
---------------------------------------------------------------------------------------------------
do
	app.applyUiSkin("standard")
	app.setSidebarCollapsed(false)
	check(sidebar:IsMouseEnabled() == false, "R2 #3 docked: sidebar mouse disabled to allow header drag")
	app.setSidebarCollapsed(true)
	check(sidebar:IsMouseEnabled() == false, "R2 #3 collapsed idle: sidebar mouse disabled")

	app.openSidebarFlyout(true)
	check(sidebar:IsMouseEnabled() == true, "R2 #3 open: sidebar mouse enabled to block bleed-through")
	check(ui.trafficLights.frame:IsMouseEnabled() == true and ui.trafficLights.closeBtn:IsMouseEnabled() == true
		and ui.trafficLights.minBtn:IsMouseEnabled() == true and ui.trafficLights.maxBtn:IsMouseEnabled() == true,
		"R2 #3 open: trafficLights mouse enabled")

	-- R2 #7: Hover collapseBtn -> tooltip owned -> animated close hides orphaned tooltip
	fireScript(collapseBtn, "OnEnter")
	check(_G.GameTooltip:IsOwned(collapseBtn) and _G.GameTooltip:IsShown(),
		"R2 #7 collapseBtn OnEnter shows GameTooltip owned by collapseBtn")

	app.closeSidebarFlyout(true)
	check(not _G.GameTooltip:IsShown(), "R2 #7 closeSidebarFlyout hides orphaned collapseBtn tooltip")
	check(app._sidebarFlyoutClosing == true and sidebar:IsMouseEnabled() == false,
		"R2 #3 closing: sidebar mouse disabled during flyoutClosing")
	check(ui.trafficLights.frame:IsMouseEnabled() == false and ui.trafficLights.closeBtn:IsMouseEnabled() == false
		and ui.trafficLights.minBtn:IsMouseEnabled() == false and ui.trafficLights.maxBtn:IsMouseEnabled() == false,
		"R2 #3 closing: trafficLights disabled during flyoutClosing")
	ns._mmHostAnim.Step(0.25)
	check(sidebar:IsMouseEnabled() == false, "R2 #3 after close: sidebar mouse remains disabled when docked/closed")
	check(ui.trafficLights.frame:IsMouseEnabled() == true and ui.trafficLights.closeBtn:IsMouseEnabled() == true
		and ui.trafficLights.minBtn:IsMouseEnabled() == true and ui.trafficLights.maxBtn:IsMouseEnabled() == true,
		"R2 #3 after close: trafficLights re-enabled on finishFlyoutClose")

	-- Goblin -> Standard skin switch mid-close must stay nil-safe and restore searchWrap/searchBox mouse state
	app.applyUiSkin("goblin")
	app.openSidebarFlyout(true)
	check(ui.scopeSeg == nil and ui.charScopeSeg == nil, "R2 #3 Goblin: scopeSeg/charScopeSeg cleanly removed")
	check(ui.searchWrap and ui.searchWrap:GetParent() == sidebar and ui.searchWrap:IsMouseEnabled() == true,
		"R2 #3 Goblin open: searchWrap parented to sidebar and mouse-enabled")
	app.closeSidebarFlyout(true)
	check(app._sidebarFlyoutClosing == true and ui.searchWrap:IsMouseEnabled() == false and ui.searchBox:IsMouseEnabled() == false,
		"R2 #3 Goblin closing: searchWrap/searchBox disabled during flyoutClosing")
	app.applyUiSkin("standard")
	ns._mmHostAnim.Step(0.25)
	check(not app._sidebarFlyoutClosing and ui.searchWrap:IsMouseEnabled() == true and ui.searchBox:IsMouseEnabled() == true,
		"R2 #3 post-switch finishFlyoutClose: searchWrap/searchBox restored cleanly after goblin->standard switch")
	app.setSidebarCollapsed(false)
end

---------------------------------------------------------------------------------------------------
-- 14. R2 #4: Mid-Slide-In Hover Re-Trigger Idempotency
---------------------------------------------------------------------------------------------------
do
	app.applyUiSkin("standard")
	app.setSidebarCollapsed(true)
	fireScript(menuBtn, "OnEnter")
	ns._mmHostAnim.Step(0.03)
	local _, _, _, xAt03 = sidebar:GetPoint(1)
	local aAt03 = sidebar:GetAlpha()
	check(xAt03 > -216 and xAt03 < 0, "R2 #4 mid-slide-in at 30ms has partial offsetX=" .. tostring(xAt03))

	-- Sweeping cursor across menuBtn, sidebar, and nav button must NOT reset/restart tween
	fireScript(menuBtn, "OnEnter")
	fireScript(sidebar, "OnEnter")
	fireScript(ui.navBtns.crates, "OnEnter")
	local _, _, _, xAfterReenter = sidebar:GetPoint(1)
	local aAfterReenter = sidebar:GetAlpha()
	check(xAfterReenter == xAt03 and aAfterReenter == aAt03,
		"R2 #4 mid-open hover re-enter preserves exact in-flight offsetX & alpha (before=" .. tostring(xAt03) .. ", after=" .. tostring(xAfterReenter) .. ")")
	-- Original 0.21s tween has 0.18s remaining; stepping 0.185s must complete without stretched duration
	ns._mmHostAnim.Step(0.185)
	local _, _, _, xDone = sidebar:GetPoint(1)
	check(xDone == 0 and sidebar:GetAlpha() == 1 and not ns._mmHostAnim.IsRunning(),
		"R2 #4 in-flight open completes on original 0.21s schedule without restart (x=" .. tostring(xDone) .. ")")
	app.closeSidebarFlyout()

	-- Calling openSidebarFlyout(true) mid-flight MUST still snap immediately to 1
	app.openSidebarFlyout(false)
	ns._mmHostAnim.Step(0.03)
	app.openSidebarFlyout(true)
	local _, _, _, xSnap = sidebar:GetPoint(1)
	check(xSnap == 0 and sidebar:GetAlpha() == 1 and not ns._mmHostAnim.IsRunning(),
		"R2 #4 openSidebarFlyout(true) mid-flight snaps immediately to offsetX=0, alpha=1")
	app.closeSidebarFlyout()
	app.setSidebarCollapsed(false)
end

---------------------------------------------------------------------------------------------------
-- 15. R2 #5 & #8: 60 FPS (Step(0.0167)) Slide-In Curve & hostAnim.Animate Fallback Easing
---------------------------------------------------------------------------------------------------
do
	app.applyUiSkin("standard")
	app.setSidebarCollapsed(true)
	app.openSidebarFlyout(false)
	ns._mmHostAnim.Step(0.0167)
	local _, _, _, f1X = sidebar:GetPoint(1)
	local f1A = sidebar:GetAlpha()
	local f1RailA = rail:GetAlpha()
	check(f1X > -216 and f1X < 0, "R2 #5 Frame 1 (60 FPS): offsetX in (-216, 0), got " .. tostring(f1X))
	check(f1A > 0 and f1A < 1, "R2 #5 Frame 1 (60 FPS): sidebar alpha smoothly in (0, 1), not snapped to 1 (got " .. tostring(f1A) .. ")")
	check(f1RailA > 0.35 and f1RailA < 1, "R2 #5 Frame 1 (60 FPS): rail alpha smoothly in (0.35, 1), got " .. tostring(f1RailA))
	app.closeSidebarFlyout()
	app.setSidebarCollapsed(false)

	-- R2 #8: hostAnim.Animate fallback ticker honors easing arg when Theme.Animate is absent
	local origThemeAnimate = Theme.Animate
	Theme.Animate = nil
	local linVal, quartVal = 0, 0
	ns._mmHostAnim.Animate("_r2_fb_lin", 0.20, 0, 1, function(v) linVal = v end, nil, "linear")
	ns._mmHostAnim.Animate("_r2_fb_quart", 0.20, 0, 1, function(v) quartVal = v end, nil, "easeOut")
	ns._mmHostAnim.Step(0.10)
	check(math.abs(linVal - 0.5) < 1e-4, "R2 #8 fallback ticker honors 'linear' easing (got " .. tostring(linVal) .. ")")
	check(math.abs(quartVal - 0.9375) < 1e-4, "R2 #8 fallback ticker honors 'easeOut' quartic easing (got " .. tostring(quartVal) .. ")")
	ns._mmHostAnim.Step(0.15)
	Theme.Animate = origThemeAnimate
end

---------------------------------------------------------------------------------------------------
-- 16. R2 #6 & #10: Live Skin Switch, OnSizeChanged (narrowHdr & skipPaint), & Abrupt Exits Mid-Close
---------------------------------------------------------------------------------------------------
do
	app.applyUiSkin("standard")
	MerchantMasterDB.window.width = 1660
	wCtrl:ApplyFull()
	app.setSidebarCollapsed(true)

	-- Live skin switch standard <-> goblin while open
	app.openSidebarFlyout(true)
	app.applyUiSkin("goblin")
	check(app.isSidebarFlyoutOpen() and flyoutClip:IsShown() and flyoutClip:GetWidth() == 242
		and sidebar:GetWidth() == 220 and sidebar.flyoutOpaqueBg:IsShown() and not sidebar.flyoutOpaqueBgGlass:IsShown(),
		"R2 #6 live standard->goblin while open updates flyoutClip=242, sidebar=220, rectangular backdrop")
	app.applyUiSkin("standard")
	check(app.isSidebarFlyoutOpen() and flyoutClip:IsShown() and flyoutClip:GetWidth() == 238
		and sidebar:GetWidth() == 216 and sidebar.flyoutOpaqueBgGlass:IsShown() and not sidebar.flyoutOpaqueBg:IsShown(),
		"R2 #6 live goblin->standard while open updates flyoutClip=238, sidebar=216, rounded glass backdrop")

	-- OnSizeChanged in Goblin crossing narrowHdr (1400 <-> 1150) while open AND skipPaint when not crossing
	app.applyUiSkin("goblin")
	panel:SetWidth(1400)
	fireScript(panel, "OnSizeChanged")
	check(app.isSidebarFlyoutOpen() and flyoutClip:IsShown() and ui.brandSubFs:IsShown(),
		"R2 #6 OnSizeChanged wide (1400) in Goblin while open preserves flyout and brandSubFs")
	-- Same narrowHdr regime resize must pass skipPaint=true (no redundant paintSidebarCollapseChrome)
	do
		local origUpdate = menuBtn.surface.UpdateTheme
		local paintCalls = 0
		menuBtn.surface.UpdateTheme = function(self, ...)
			paintCalls = paintCalls + 1
			return origUpdate(self, ...)
		end
		panel:SetWidth(1420)
		fireScript(panel, "OnSizeChanged")
		menuBtn.surface.UpdateTheme = origUpdate
		check(paintCalls == 0, "R2 #10 geometry-only OnSizeChanged skips paintSidebarCollapseChrome (calls=" .. tostring(paintCalls) .. ")")
	end
	panel:SetWidth(1150)
	fireScript(panel, "OnSizeChanged")
	check(app.isSidebarFlyoutOpen() and flyoutClip:IsShown() and not ui.brandSubFs:IsShown(),
		"R2 #6 OnSizeChanged crossing narrowHdr (1150) while open keeps flyout clipped and hides brandSubFs")

	-- Live skin switch & OnSizeChanged crossing narrowHdr while flyoutClosing == true
	app.closeSidebarFlyout(true)
	ns._mmHostAnim.Step(0.04)
	check(app._sidebarFlyoutClosing == true and sidebar:IsShown(), "R2 #6 entered flyoutClosing")
	panel:SetWidth(1400)
	fireScript(panel, "OnSizeChanged")
	check(app._sidebarFlyoutClosing == true and flyoutClip:IsShown() and ui.brandSubFs:IsShown(),
		"R2 #6 OnSizeChanged crossing narrowHdr while flyoutClosing keeps slide-out intact")
	app.applyUiSkin("standard")
	check(app._sidebarFlyoutClosing == true and sidebar.flyoutOpaqueBgGlass:IsShown() and not sidebar.flyoutOpaqueBg:IsShown(),
		"R2 #6 live goblin->standard while flyoutClosing swaps to rounded glass backdrop cleanly")
	ns._mmHostAnim.Step(0.20)
	check(not app._sidebarFlyoutClosing and not sidebar:IsShown() and not flyoutClip:IsShown() and sidebar:GetParent() == panel,
		"R2 #6 flyoutClosing finishes cleanly after mid-flight resize and skin switch")

	-- Abrupt exit 1: setSidebarCollapsed(false) while flyoutClosing == true
	app.openSidebarFlyout(true)
	app.closeSidebarFlyout(true)
	ns._mmHostAnim.Step(0.04)
	check(app._sidebarFlyoutClosing == true, "R2 #6 pre-dock flyoutClosing active")
	app.setSidebarCollapsed(false)
	check(not app._sidebarFlyoutClosing and not app.isSidebarFlyoutOpen() and not flyoutClip:IsShown()
		and sidebar:IsShown() and sidebar:GetParent() == panel and sidebar:GetAlpha() == 1
		and not ns._mmHostAnim.IsRunning(),
		"R2 #6 setSidebarCollapsed(false) mid-close cleanly docks sidebar and cancels tween")

	-- Abrupt exit 2: setTab("bags") while flyoutClosing == true
	app.setSidebarCollapsed(true)
	app.openSidebarFlyout(true)
	app.closeSidebarFlyout(true)
	ns._mmHostAnim.Step(0.04)
	check(app._sidebarFlyoutClosing == true, "R2 #6 pre-bags flyoutClosing active")
	app.setTab("bags")
	check(not app._sidebarFlyoutClosing and not flyoutClip:IsShown() and not sidebar:IsShown()
		and not rail:IsShown() and sidebar:GetParent() == panel and not ns._mmHostAnim.IsRunning(),
		"R2 #6 setTab('bags') mid-close cleanly cancels tween and hides sidebar/rail/clip")
	app.setTab("dashboard")

	-- Abrupt exit 3: setMinimized(true) while flyoutClosing == true
	app.openSidebarFlyout(true)
	app.closeSidebarFlyout(true)
	ns._mmHostAnim.Step(0.04)
	check(app._sidebarFlyoutClosing == true, "R2 #6 pre-minimize flyoutClosing active")
	app.setMinimized(true)
	check(not app._sidebarFlyoutClosing and not flyoutClip:IsShown() and not sidebar:IsShown()
		and not rail:IsShown() and sidebar:GetParent() == panel and not ns._mmHostAnim.IsRunning(),
		"R2 #6 setMinimized(true) mid-close cleanly cancels tween and hides sidebar/rail/clip")
	app.setMinimized(false)

	-- Abrupt exit 4: panel:Hide() while flyoutClosing == true
	app.openSidebarFlyout(true)
	app.closeSidebarFlyout(true)
	ns._mmHostAnim.Step(0.04)
	check(app._sidebarFlyoutClosing == true, "R2 #6 pre-hide flyoutClosing active")
	panel:Hide()
	check(not app._sidebarFlyoutClosing and not flyoutClip:IsShown() and not sidebar:IsShown()
		and sidebar:GetParent() == panel and not ns._mmHostAnim.IsRunning(),
		"R2 #6 panel:Hide() mid-close cleanly cancels tween and restores sidebar parent")
	panel:Show()
	app.setSidebarCollapsed(false)
end

---------------------------------------------------------------------------------------------------
-- 17. R2 #6 (Test 7): SetToplevel(true) Frame-Level Raise While Flyout Open
---------------------------------------------------------------------------------------------------
do
	app.applyUiSkin("goblin")
	app.setSidebarCollapsed(true)
	local startPanelLvl = panel:GetFrameLevel()
	sidebar:SetFrameLevel(startPanelLvl + 1)
	local offSb = sidebar:GetFrameLevel() - startPanelLvl
	local offWc = ui.winChrome.warcraftChrome.frame:GetFrameLevel() - startPanelLvl
	local offDeco = ui.winChrome.deco:GetFrameLevel() - startPanelLvl
	local offGrip = ui.winChrome.resizeGrip:GetFrameLevel() - startPanelLvl

	app.openSidebarFlyout(true)
	local raisedPanelLvl = startPanelLvl + 30
	panel:SetFrameLevel(raisedPanelLvl)
	app.closeSidebarFlyout()

	check(sidebar:GetFrameLevel() == raisedPanelLvl + offSb and sidebar:GetFrameLevel() > raisedPanelLvl,
		"R2 #7 SetToplevel raise: sidebar restored strictly above raised panel (" .. tostring(sidebar:GetFrameLevel()) .. " vs " .. tostring(raisedPanelLvl) .. ")")
	check(ui.winChrome.warcraftChrome.frame:GetFrameLevel() == raisedPanelLvl + offWc
		and ui.winChrome.warcraftChrome.frame:GetFrameLevel() > raisedPanelLvl,
		"R2 #7 SetToplevel raise: warcraftChrome.frame restored strictly above raised panel (" .. tostring(ui.winChrome.warcraftChrome.frame:GetFrameLevel()) .. ")")
	check(ui.winChrome.deco:GetFrameLevel() == raisedPanelLvl + offDeco
		and ui.winChrome.deco:GetFrameLevel() > raisedPanelLvl,
		"R2 #7 SetToplevel raise: deco restored strictly above raised panel (" .. tostring(ui.winChrome.deco:GetFrameLevel()) .. ")")
	check(ui.winChrome.resizeGrip:GetFrameLevel() == raisedPanelLvl + offGrip
		and ui.winChrome.resizeGrip:GetFrameLevel() > raisedPanelLvl,
		"R2 #7 SetToplevel raise: resizeGrip restored strictly above raised panel (" .. tostring(ui.winChrome.resizeGrip:GetFrameLevel()) .. ")")

	panel:SetFrameLevel(startPanelLvl)
	sidebar:SetFrameLevel(startPanelLvl + 1)
	ui.winChrome.warcraftChrome.frame:SetFrameLevel(startPanelLvl + offWc)
	ui.winChrome.deco:SetFrameLevel(startPanelLvl + offDeco)
	ui.winChrome.resizeGrip:SetFrameLevel(startPanelLvl + offGrip)
	app.setSidebarCollapsed(false)
end

print(string.format("PASS: Collapsible Sidebar suite: %d assertions, 0 failures", n))
