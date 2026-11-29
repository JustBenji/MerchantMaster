-- Offline Lua 5.1 Verification Suite: Window Opacity Control & MM Sell Concept 4
-- Synthetic host/item state only; never loads SavedVariables. Pure ASCII only.

local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local addonDir = testsDir .. "../"

local count = 0
local function check(ok, msg)
	count = count + 1
	if not ok then
		error("OPACITY_CONCEPT4 FAIL [" .. count .. "]: " .. tostring(msg), 2)
	end
end

local function approx(a, b, eps, msg)
	eps = eps or 0.02
	check(type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps,
		string.format("%s (got %s, expected %s)", tostring(msg), tostring(a), tostring(b)))
end

local function getAnchorPoint(widget, anchorName)
	if not (widget and widget.GetNumPoints and widget.GetPoint) then return nil end
	for i = 1, widget:GetNumPoints() do
		local pt, rel, relPt, x, y = widget:GetPoint(i)
		if pt == anchorName then
			return pt, rel, relPt, x or 0, y or 0
		end
	end
	return nil
end

---------------------------------------------------------------------------------------------------
-- 0. Lua 5.1 Bytecode Compile & Peak Top-Level Local Limit Check (<= 200)
---------------------------------------------------------------------------------------------------
local function measureLua51TopLocals(filePath)
	local chunk, err = loadfile(filePath)
	check(chunk ~= nil, "Lua 5.1 loadfile succeeded for " .. filePath .. ": " .. tostring(err))
	local dump = string.dump(chunk)
	check(type(dump) == "string" and dump:sub(1, 5) == "\027LuaQ", "Valid Lua 5.1 bytecode header")
	local intSize = dump:byte(8)
	local sizeTSize = dump:byte(9)
	local instrSize = dump:byte(10)
	local numSize = dump:byte(11)
	local pos = 13

	local function readUInt(sz)
		local v, mult = 0, 1
		for i = 0, sz - 1 do
			v = v + dump:byte(pos + i) * mult
			mult = mult * 256
		end
		pos = pos + sz
		return v
	end

	local function readStr()
		local len = readUInt(sizeTSize)
		if len == 0 then return nil end
		local s = dump:sub(pos, pos + len - 2)
		pos = pos + len
		return s
	end

	-- Read main prototype header
	readStr() -- source name
	readUInt(intSize) -- lineDefined
	readUInt(intSize) -- lastLineDefined
	pos = pos + 4 -- nups, numparams, is_vararg, maxstacksize
	local maxStack = dump:byte(pos - 1)

	local codeN = readUInt(intSize)
	pos = pos + codeN * instrSize

	local constN = readUInt(intSize)
	for _ = 1, constN do
		local t = dump:byte(pos)
		pos = pos + 1
		if t == 1 then
			pos = pos + 1
		elseif t == 3 then
			pos = pos + numSize
		elseif t == 4 then
			readStr()
		end
	end

	local protoN = readUInt(intSize)
	-- Skip nested child prototypes by using debug line/local order? No, protos precede debug in Lua 5.1.
	-- Define recursive skipper so we read the top-level chunk's exact locvars table cleanly.
	local function skipProtoBody()
		readStr()
		readUInt(intSize)
		readUInt(intSize)
		pos = pos + 4
		local cn = readUInt(intSize)
		pos = pos + cn * instrSize
		local kn = readUInt(intSize)
		for _ = 1, kn do
			local kt = dump:byte(pos)
			pos = pos + 1
			if kt == 1 then
				pos = pos + 1
			elseif kt == 3 then
				pos = pos + numSize
			elseif kt == 4 then
				readStr()
			end
		end
		local pn = readUInt(intSize)
		for _ = 1, pn do
			skipProtoBody()
		end
		local li = readUInt(intSize)
		pos = pos + li * intSize
		local lv = readUInt(intSize)
		for _ = 1, lv do
			readStr()
			readUInt(intSize)
			readUInt(intSize)
		end
		local uv = readUInt(intSize)
		for _ = 1, uv do
			readStr()
		end
	end

	for _ = 1, protoN do
		skipProtoBody()
	end

	local lineInfoN = readUInt(intSize)
	pos = pos + lineInfoN * intSize

	local locVarsN = readUInt(intSize)
	local events = {}
	for _ = 1, locVarsN do
		readStr()
		local startpc = readUInt(intSize)
		local endpc = readUInt(intSize)
		events[#events + 1] = { pc = startpc, delta = 1 }
		events[#events + 1] = { pc = endpc, delta = -1 }
	end
	table.sort(events, function(a, b)
		if a.pc ~= b.pc then return a.pc < b.pc end
		return a.delta < b.delta
	end)
	local cur, peak = 0, 0
	for _, ev in ipairs(events) do
		cur = cur + ev.delta
		if cur > peak then peak = cur end
	end
	return peak, maxStack, locVarsN
end

local mmPeakLocals, mmMaxStack = measureLua51TopLocals(addonDir .. "MerchantMaster.lua")
check(mmPeakLocals > 0 and mmPeakLocals <= 200,
	string.format("MerchantMaster.lua top-level active locals %d <= 200 (maxstack=%d)", mmPeakLocals, mmMaxStack))
check(mmPeakLocals <= 195,
	string.format("MerchantMaster.lua keeps headroom <= 195 locals (measured %d/200)", mmPeakLocals))

local winPeakLocals = measureLua51TopLocals(addonDir .. "UI_Window.lua")
check(winPeakLocals > 0 and winPeakLocals <= 200,
	string.format("UI_Window.lua top-level locals %d <= 200", winPeakLocals))

local sellPeakLocals = measureLua51TopLocals(addonDir .. "UI_AHSellTab.lua")
check(sellPeakLocals > 0 and sellPeakLocals <= 200,
	string.format("UI_AHSellTab.lua top-level locals %d <= 200", sellPeakLocals))

---------------------------------------------------------------------------------------------------
-- 1. Load Full Addon via host_fixture.lua
---------------------------------------------------------------------------------------------------
local ns, frames, host = dofile(testsDir .. "host_fixture.lua")
local Theme = ns.Theme
local Window = ns.Window
local app = ns.app
local ui = app.ui
local API = _G.MerchantMasterAPI

check(Window ~= nil and type(Window.GetSavedOpacity) == "function"
	and type(Window.ApplyOpacity) == "function"
	and type(Window.CreateOpacityControl) == "function",
	"UI_Window exports GetSavedOpacity, ApplyOpacity, and CreateOpacityControl")

---------------------------------------------------------------------------------------------------
-- 2. Window Opacity: Clamp, SetIgnoreParentAlpha(true), Slider/Wheel/Presets, Persistence & Placement
---------------------------------------------------------------------------------------------------
do
	local function addAlphaSpies(w)
		if not w or w._mmSpied then return end
		w._mmSpied = true
		w._alpha = w._alpha or 1.0
		w._ignoreParentAlpha = w._ignoreParentAlpha or false
		w._ignoreCalls = w._ignoreCalls or {}
		local origSetAlpha = w.SetAlpha
		function w:SetAlpha(a)
			self._alpha = tonumber(a) or 1.0
			if origSetAlpha then origSetAlpha(self, a) end
		end
		function w:GetAlpha()
			return self._alpha
		end
		local origSetIgnore = w.SetIgnoreParentAlpha
		function w:SetIgnoreParentAlpha(flag)
			self._ignoreParentAlpha = (flag == true)
			self._ignoreCalls[#self._ignoreCalls + 1] = self._ignoreParentAlpha
			if origSetIgnore then origSetIgnore(self, flag) end
		end
		function w:IsIgnoringParentAlpha()
			return self._ignoreParentAlpha == true
		end
	end

	-- 2a. Standalone isolated Window.CreateOpacityControl with creation-time SetIgnoreParentAlpha spy
	local isoDB = {}
	local isoCreated = {}
	local origCF = _G.CreateFrame
	_G.CreateFrame = function(ft, nm, par, tmpl)
		local w = origCF(ft, nm, par, tmpl)
		addAlphaSpies(w)
		function w:SetFrameStrata(s) self._strata = s end
		function w:GetFrameStrata() return self._strata end
		if ft == "Slider" then
			w._setValueCalls = 0
			function w:SetMinMaxValues(lo, hi) self._minV, self._maxV = lo, hi end
			function w:GetMinMaxValues() return self._minV, self._maxV end
			function w:SetValueStep(s) self._step = s end
			function w:GetValueStep() return self._step end
			function w:SetObeyStepOnDrag(b) self._obeyStep = (b == true) end
			function w:SetOrientation(o) self._orient = o end
			function w:SetValue(v)
				self._setValueCalls = (self._setValueCalls or 0) + 1
				self._val = v
				if self._scripts and self._scripts.OnValueChanged then
					self._scripts.OnValueChanged(self, v)
				end
			end
			function w:GetValue() return self._val end
			function w:SetThumbTexture(tex) self._thumb = tex end
		end
		if not w.SetPushedTextOffset then
			function w:SetPushedTextOffset(x, y) self._pushedOffX, self._pushedOffY = x, y end
		end
		isoCreated[#isoCreated + 1] = w
		return w
	end

	local isoPanel = origCF("Frame", "IsoOpacityPanel", _G.UIParent)
	addAlphaSpies(isoPanel)
	local isoAnchor = origCF("Button", "IsoOpacityAnchor", isoPanel)
	local isoOpts = { name = "IsoOpacityPopoverTest", getWindowDB = function() return isoDB end }

	-- Default opacity = 100
	check(Window.GetSavedOpacity(isoOpts) == 100, "GetSavedOpacity defaults to 100 when DB empty")
	check(Window.ApplyOpacity(isoPanel, 0, true, isoOpts) == 5 and isoDB.opacity == 5,
		"ApplyOpacity clamps 0 -> 5% minimum")
	approx(isoPanel:GetAlpha(), 0.05, 1e-6, "Panel alpha set to 0.05 at 5% opacity")
	check(Window.ApplyOpacity(isoPanel, -25, true, isoOpts) == 5, "ApplyOpacity clamps negative -> 5%")
	check(Window.ApplyOpacity(isoPanel, 150, true, isoOpts) == 100 and isoDB.opacity == 100,
		"ApplyOpacity clamps 150 -> 100% maximum")
	approx(isoPanel:GetAlpha(), 1.0, 1e-6, "Panel alpha set to 1.0 at 100% opacity")
	check(Window.ApplyOpacity(isoPanel, 42.6, true, isoOpts) == 43 and isoDB.opacity == 43,
		"ApplyOpacity rounds fractional percentages to integer")
	isoDB.opacity = 0/0
	check(Window.GetSavedOpacity(isoOpts) == 100, "GetSavedOpacity ignores NaN safely")
	isoDB.opacity = math.huge
	check(Window.GetSavedOpacity(isoOpts) == 100, "GetSavedOpacity ignores Inf safely")
	local savedSecretFn = _G.issecretvalue
	local secretTok = {}
	_G.issecretvalue = function(v) return v == secretTok end
	isoDB.opacity = secretTok
	check(Window.GetSavedOpacity(isoOpts) == 100, "GetSavedOpacity ignores secretvalue safely")
	_G.issecretvalue = savedSecretFn
	isoDB.opacity = nil

	local isoCtrl = Window.CreateOpacityControl(isoPanel, isoAnchor, isoOpts)
	check(isoCtrl ~= nil and isoCtrl.popover ~= nil and isoCtrl.slider ~= nil,
		"CreateOpacityControl creates popover and slider")
	check(isoCtrl.popover:GetParent() == _G.UIParent and isoCtrl.popover:GetParent() ~= isoPanel,
		"Opacity popover is parented directly to UIParent (same hierarchy as catcher)")
	check(isoCtrl.popover:IsIgnoringParentAlpha() == true,
		"Opacity popover calls SetIgnoreParentAlpha(true) at creation")
	approx(isoCtrl.popover:GetAlpha(), 1.0, 1e-6,
		"Opacity popover keeps own alpha == 1.0 at creation")
	check(isoCtrl.slider._minV == 5 and isoCtrl.slider._maxV == 100 and isoCtrl.slider._step == 1,
		"Opacity slider range is strictly 5..100 with step 1")

	-- Show popover, verify FULLSCREEN_DIALOG strata & strict level order, drag down to 5%
	isoCtrl:Show()
	check(isoCtrl:IsShown() == true, "Opacity popover opens on :Show()")
	check(isoCtrl.catcher:GetFrameStrata() == "FULLSCREEN_DIALOG"
		and isoCtrl.popover:GetFrameStrata() == "FULLSCREEN_DIALOG"
		and isoCtrl.slider:GetFrameStrata() == "FULLSCREEN_DIALOG",
		"Catcher, popover, and slider all run in FULLSCREEN_DIALOG strata")
	check(isoCtrl.catcher:GetFrameLevel() < isoCtrl.popover:GetFrameLevel()
		and isoCtrl.popover:GetFrameLevel() < isoCtrl.slider:GetFrameLevel(),
		"Strict frame-level ordering: catcher < popover < slider")
	for _, pct in ipairs({ 25, 50, 100 }) do
		local pill = isoCtrl.presetByPct and isoCtrl.presetByPct[pct]
		check(pill ~= nil and pill:GetFrameStrata() == "FULLSCREEN_DIALOG"
			and pill:GetFrameLevel() > isoCtrl.popover:GetFrameLevel(),
			"Preset pill " .. pct .. "% sits in FULLSCREEN_DIALOG above popover")
	end

	-- Live drag OnValueChanged updates panel alpha cleanly without calling slider:SetValue() mid-drag
	isoCtrl.slider._val = 42.2
	isoCtrl.slider._setValueCalls = 0
	isoCtrl.slider:GetScript("OnValueChanged")(isoCtrl.slider, 42.2)
	approx(isoPanel:GetAlpha(), 0.42, 1e-6, "OnValueChanged mid-drag updates panel alpha to 0.42")
	check(isoCtrl.slider._setValueCalls == 0, "OnValueChanged mid-drag does not re-invoke slider:SetValue()")

	isoCtrl.slider:SetValue(5)
	approx(isoPanel:GetAlpha(), 0.05, 1e-6, "Dragging slider to 5 sets panel alpha to 0.05")
	check(isoDB.opacity == 5, "Slider change persists 5 to window DB")
	check(isoCtrl.readoutFs:GetText() == "Opacity: 5%", "Live readout updates to 'Opacity: 5%'")
	check(isoCtrl.popover:IsIgnoringParentAlpha() == true and isoCtrl.popover:GetAlpha() == 1.0,
		"At 5% panel opacity, popover preserves SetIgnoreParentAlpha(true) and alpha 1.0")

	-- Mousewheel +5% / -5%
	isoCtrl.popover:GetScript("OnMouseWheel")(isoCtrl.popover, 1)
	check(isoCtrl:GetOpacity() == 10 and isoDB.opacity == 10, "Mousewheel up advances 5% -> 10%")
	isoCtrl.slider:GetScript("OnMouseWheel")(isoCtrl.slider, -1)
	check(isoCtrl:GetOpacity() == 5 and isoDB.opacity == 5, "Mousewheel down steps 10% -> 5%")
	isoCtrl.slider:GetScript("OnMouseWheel")(isoCtrl.slider, -1)
	check(isoCtrl:GetOpacity() == 5, "Mousewheel down clamps cleanly at 5% floor")

	-- Quick preset pills (25% / 50% / 100%) + SetPushedTextOffset(0, 0)
	for _, pct in ipairs({ 25, 50, 100 }) do
		local pill = isoCtrl.presetByPct and isoCtrl.presetByPct[pct]
		check(pill ~= nil, "Preset pill exists for " .. pct .. "%")
		check(pill._pushedOffX == 0 and pill._pushedOffY == 0,
			"Preset pill " .. pct .. "% enforces SetPushedTextOffset(0, 0)")
		pill:Click("LeftButton")
		check(isoCtrl:GetOpacity() == pct and isoDB.opacity == pct,
			"Clicking " .. pct .. "% preset applies and saves " .. pct .. "%")
		approx(isoPanel:GetAlpha(), pct / 100, 1e-6, "Panel alpha matches " .. pct .. "% preset")
		check(isoCtrl.readoutFs:GetText() == ("Opacity: " .. pct .. "%"),
			"Readout matches " .. pct .. "% preset")
	end

	-- Auto-close triggers: ESCAPE, mouseover guard on catcher, click-outside catcher, panel OnHide, and zero OnUpdate
	isoCtrl:Show()
	isoCtrl.popover:GetScript("OnKeyDown")(isoCtrl.popover, "ESCAPE")
	check(not isoCtrl:IsShown(), "ESCAPE closes opacity popover")
	isoCtrl:Show()
	isoCtrl.popover.mouseOver = true
	isoCtrl.catcher:Click("LeftButton")
	check(isoCtrl:IsShown() == true, "Catcher click ignores events while mouse is over popover")
	isoCtrl.popover.mouseOver = false
	isoCtrl.catcher:Click("LeftButton")
	check(not isoCtrl:IsShown(), "Click-outside catcher closes opacity popover")
	isoCtrl:Show()
	isoPanel:Hide()
	check(not isoCtrl:IsShown(), "Hiding parent panel closes opacity popover")
	for _, w in ipairs({ isoCtrl.popover, isoCtrl.catcher, isoCtrl.slider }) do
		check(w:GetScript("OnUpdate") == nil, "Zero OnUpdate scripts on opacity control widgets")
	end

	_G.CreateFrame = origCF

	-- 2b. Live host chrome placement (Goblin/custom vs Modern Glass Dark & Light) & /reload restore
	local origOpacityDB = MerchantMasterDB.window and MerchantMasterDB.window.opacity
	app.panel:Show()
	API.SetSkin("goblin")
	check(ui.skinControls ~= nil and ui.skinControls:IsShown() == true, "Goblin skin shows skinControls")
	check(ui.skinControls:GetWidth() == 116, "Goblin skinControls widened to 116 for 4 buttons")
	local opBtn = ui.skinControls.opacity
	local minBtn = ui.skinControls.minimize
	local maxBtn = ui.skinControls.maximize
	local clsBtn = ui.skinControls.close
	check(opBtn ~= nil and minBtn ~= nil and maxBtn ~= nil and clsBtn ~= nil,
		"All 4 window control buttons exist (opacity, minimize, maximize, close)")
	local _, _, _, opX = getAnchorPoint(opBtn, "LEFT")
	local _, _, _, minX = getAnchorPoint(minBtn, "LEFT")
	local _, _, _, maxX = getAnchorPoint(maxBtn, "LEFT")
	local _, _, _, clsX = getAnchorPoint(clsBtn, "LEFT")
	check(opX == 0 and minX == 30 and maxX == 60 and clsX == 90 and opX < minX,
		string.format("Goblin skin places opacity strictly LEFT of minimize (x=%d,%d,%d,%d)", opX, minX, maxX, clsX))
	check(opBtn:GetWidth() == 26 and opBtn:GetHeight() == 26, "Opacity button is 26x26")
	check(opBtn.accessibilityLabel == "Window Opacity", "Opacity button exposes 'Window Opacity' accessibility label")
	check(opBtn.glyphHost ~= nil and opBtn._opacityFallbackParts == nil,
		"Opacity button uses native UI_Theme 6-part vector glyph without fallback")
	for _, r in ipairs({ opBtn:GetRegions() }) do
		check(r:GetObjectType() ~= "FontString", "Opacity button uses vector textures with zero ASCII FontStrings")
	end
	local _, taskRel, _, taskX = getAnchorPoint(ui.topTaskListBtn, "TOPRIGHT")
	check(taskRel == ui.skinControls and taskX <= -10,
		"topTaskListBtn anchors cleanly left of skinControls with >= 10px gap (zero overlap)")

	-- Modern Glass Dark & Light: skinControls hidden (test_warcraft_skins contract), topOpacityBtn visible & non-overlapping
	for _, mode in ipairs({ "dark", "light" }) do
		API.SetSkin("standard")
		Theme.SetMode(mode)
		app.setTab("dashboard")
		check(not ui.skinControls:IsShown(), "Modern Glass (" .. mode .. ") keeps skinControls hidden")
		check(ui.topOpacityBtn ~= nil and ui.topOpacityBtn:IsShown() == true,
			"Modern Glass (" .. mode .. ") exposes visible topOpacityBtn")
		local _, opRel, opRelPt, opRightX = getAnchorPoint(ui.topOpacityBtn, "TOPRIGHT")
		local _, tRel, tRelPt, taskRightX = getAnchorPoint(ui.topTaskListBtn, "TOPRIGHT")
		check(opRel == tRel and opRelPt == "TOPRIGHT" and tRelPt == "TOPRIGHT",
			"Modern Glass (" .. mode .. ") anchors topOpacityBtn and topTaskListBtn to same TOPRIGHT pane")
		check(opRightX == -12 and taskRightX <= -46,
			string.format("Modern Glass (%s) topOpacityBtn (-12) clear of topTaskListBtn (%d) by >= 8px", mode, taskRightX))
		app.setTab("bags")
		check(not ui.topOpacityBtn:IsShown(), "Modern Glass (" .. mode .. ") hides topOpacityBtn in compact bags view")
	end
	API.SetSkin("goblin")
	app.setTab("dashboard")

	-- Live app.panel + popover SetIgnoreParentAlpha(true) + DB save/restore across simulated /reload
	addAlphaSpies(app.panel)
	addAlphaSpies(ui.opacityControl.popover)
	ui.opacityControl:Toggle()
	check(ui.opacityControl:IsShown() == true, "Host opacity button/control toggles popover open")
	ui.opacityControl:SetOpacity(35, true)
	check(MerchantMasterDB.window and MerchantMasterDB.window.opacity == 35,
		"Host opacity persisted 35 in MerchantMasterDB.window.opacity")
	approx(app.panel:GetAlpha(), 0.35, 1e-6, "Host panel alpha updated to 0.35")
	check(ui.opacityControl.popover:IsIgnoringParentAlpha() == true and ui.opacityControl.popover:GetAlpha() == 1.0,
		"Host opacity popover maintains SetIgnoreParentAlpha(true) and alpha 1.0")

	-- Simulate /reload: reset panel alpha to 1.0 in memory, fire ADDON_LOADED -> restores 35%
	app.panel:SetAlpha(1.0)
	app.panel._mmOpacityPct = 100
	host.eventFrame:GetScript("OnEvent")(host.eventFrame, "ADDON_LOADED", "MerchantMaster")
	check(app.panel._mmOpacityPct == 35, "ADDON_LOADED restores saved 35% opacity on /reload")
	approx(app.panel:GetAlpha(), 0.35, 1e-6, "ADDON_LOADED applies 0.35 alpha to panel on /reload")
	app.panel:SetAlpha(1.0)
	app.panel._mmOpacityPct = 100
	ui.winChrome.window:ApplyFull()
	check(app.panel._mmOpacityPct == 35, "Window ApplyFull() also restores saved 35% opacity")

	-- Minimize hides open popover; restore 100% cleanly
	ui.opacityControl:Show()
	app.setMinimized(true)
	check(not ui.opacityControl:IsShown(), "Minimizing window closes open opacity popover")
	app.setMinimized(false, true)
	ui.opacityControl:SetOpacity(origOpacityDB or 100, true)
end

---------------------------------------------------------------------------------------------------
-- 3. UI_AHSellTab Concept 4 ("Carved Stone & Gold Filigree") + Light Mode Preservation
---------------------------------------------------------------------------------------------------
do
	local tab = ns.AHSellTab
	check(tab ~= nil, "ns.AHSellTab loaded")
	_G.AuctionHouseFrame:Show()
	tab.EnsureAttached()
	tab.SelectTab()

	local function plateFill(plate)
		local p = plate and plate.fill and plate.fill.pieces and plate.fill.pieces[1]
		return p and p._vertexColor or nil, p and p:IsShown()
	end
	local function plateStroke(plate)
		local p = plate and plate.stroke and plate.stroke.pieces and plate.stroke.pieces[1]
		return p and p._vertexColor or nil, p and p:IsShown()
	end

	-- Wrap iconDropBtn.tex.SetDesaturated so we observe Concept 4 + grayscale reset cleanly
	if tab.iconDropBtn and tab.iconDropBtn.tex and not tab.iconDropBtn.tex._mmDesatTracked then
		local tex = tab.iconDropBtn.tex
		tex._mmDesatTracked = true
		local origDesat = tex.SetDesaturated
		function tex:SetDesaturated(flag)
			self._desaturated = (flag == true)
			if origDesat then origDesat(self, flag) end
		end
	end

	-- 3a. Dark / Goblin Concept 4 inspection
	API.SetSkin("goblin")
	Theme.SetMode("dark")
	local of = app.orderFlow
	local sl = of.GetState().stages.sell
	local origItems, origIdx = sl.items, sl.activeIndex

	sl.items = {
		{
			itemID = 82001, name = "Synthetic Copper Ore", quality = 1, inBags = 12, totalQty = 12, remaining = 12, postQty = 12,
			channel = "ah", isCommodity = true, listingsScanned = true,
			currentListings = {
				{ price = 5000, quantity = 10, containsOwnerItem = false },
				{ price = 6000, quantity = 25, containsOwnerItem = true, numOwnerItems = 25 },
			},
		},
		{
			itemID = 82002, name = "Synthetic Sapphire Blade", quality = 3, inBags = 1, totalQty = 1, remaining = 1, postQty = 1,
			channel = "ah", isCommodity = false, itemLevel = 58, listingsScanned = false,
		},
	}
	sl.activeIndex = 1
	tab.SetSubTab("prices")
	tab.Render()

	-- Transparent tabFrame.bgPlate + translucent topBar over open Blizzard rock (Zone 2 open)
	local bgFill, bgShown = plateFill(tab.frame.bgPlate)
	local bgStroke = plateStroke(tab.frame.bgPlate)
	check((not bgShown) and (bgFill and (bgFill[4] or 0) == 0) and (bgStroke and (bgStroke[4] or 0) == 0),
		"Concept 4 Dark/Goblin: tabFrame.bgPlate is transparent and hidden over Blizzard stone")

	local topFill = plateFill(tab.topBar.plate)
	local topStroke = plateStroke(tab.topBar.plate)
	check(topFill and (topFill[4] or 1) <= 0.30,
		"Concept 4 Dark/Goblin: topBar uses subtle low-opacity wash (<=0.30), got " .. tostring(topFill and topFill[4]))
	check(topStroke and topStroke[1] > 0.60 and topStroke[2] > 0.45 and topStroke[3] < 0.30,
		"Concept 4 Dark/Goblin: topBar uses #b98a2e brass filigree border")
	check(not tab.topBarTopAccent:IsShown() and not tab.topDiv1:IsShown() and not tab.topDiv2:IsShown(),
		"Concept 4 Dark/Goblin: topBarTopAccent and vertical topDiv1/topDiv2 hidden for open stone Zone 2")

	-- Smoky-obsidian wells + marble texture + #44474d silver-iron inner rim + brass outer stroke
	for name, pane in pairs({
		sellZone1 = tab.sellZone1,
		sellBagPane = tab.sellBagPane,
		sellPricesBox = tab.sellPricesBox,
		sellVendorRow = tab.sellVendorRow,
		sellDepRow = tab.sellDepRow,
		noticeBar = tab.noticeBar,
	}) do
		check(pane ~= nil, "Concept 4 pane exists: " .. name)
		check(pane.wellDepthTex ~= nil and pane.wellDepthTex:IsShown() == true,
			"Concept 4 Dark/Goblin: " .. name .. ".wellDepthTex is shown")
		check(pane.wellMarbleTex ~= nil and pane.wellMarbleTex:IsShown() == true
			and pane.wellMarbleTex:GetTexture() == "Interface\\FrameGeneral\\UI-Background-Marble",
			"Concept 4 Dark/Goblin: " .. name .. ".wellMarbleTex uses UI-Background-Marble")
		local _, rimShown = plateStroke(pane.innerRim)
		local rimCol = plateStroke(pane.innerRim)
		check(pane.innerRim ~= nil and rimShown == true and rimCol and math.abs(rimCol[1] - 0.267) < 0.05,
			"Concept 4 Dark/Goblin: " .. name .. " displays #44474d silver-iron inner rim")
	end

	-- Electric-blue strokes/top accents removed on sellPricesPlate and sellSummaryTopAccent
	local pricesStroke = plateStroke(tab.sellPricesPlate)
	check(pricesStroke and pricesStroke[1] > 0.55 and pricesStroke[3] < 0.35,
		"Concept 4 Dark/Goblin: sellPricesPlate uses brass filigree border instead of electric blue")
	check(not tab.sellPricesTopAccent:IsShown() and not tab.sellSummaryTopAccent:IsShown() and not tab.sellBagTopAccent:IsShown(),
		"Concept 4 Dark/Goblin: legacy cyan/blue top accents hidden")

	-- Silver-iron metallic gradient headers (#2a2e36 -> #1b1e24) + brass bottom separator
	for hName, prefix in pairs({
		BAGS = "sellBag",
		CurrentPrices = "sellPrices",
		SellQueue = "sellQueue",
		PriceHistory = "sellHistory",
	}) do
		local bg = tab[prefix .. "HdrBg"]
		local bevel = tab[prefix .. "HdrBevel"]
		local sep = tab[prefix .. "HdrSep"]
		check(bg ~= nil and bg:IsShown() == true and bevel ~= nil and bevel:IsShown() == true and sep ~= nil,
			"Concept 4 Dark/Goblin: " .. hName .. " metallic header band and bevel shown")
	end

	-- socket.blp on iconDropBtn + quality ring behavior (hidden on Common, shown on Rare)
	local sockAsset = Theme.GetSkinAsset("goblin", "socket")
	check(tab.iconDropBtn.socketTex ~= nil and tab.iconDropBtn.socketTex:IsShown() == true
		and tab.iconDropBtn.socketTex:GetTexture() == sockAsset,
		"Concept 4 Dark/Goblin: iconDropBtn applies Goblin Baron socket.blp")
	local dropStrokeCommon = plateStroke(tab.iconDropBtn.plate)
	check(dropStrokeCommon and dropStrokeCommon[1] > 0.60 and dropStrokeCommon[3] < 0.30,
		"Concept 4 Dark/Goblin: Common staged item keeps #b98a2e brass socket perimeter (no white halo)")
	check(tab.iconDropBtn.qualRing ~= nil and select(2, plateStroke(tab.iconDropBtn.qualRing)) == false,
		"Concept 4 Dark/Goblin: qualRing stays hidden for Common (quality 1) item")

	sl.activeIndex = 2
	tab.Render()
	check(select(2, plateStroke(tab.iconDropBtn.qualRing)) == true,
		"Concept 4 Dark/Goblin: qualRing illuminates for Rare (quality 3) item")
	sl.activeIndex = 1
	tab.Render()

	-- Orderbook depthBar uses luminous warm-gold base and crisp emerald own-listing colors at light 0.12 alpha
	local dRow1, dRow2 = tab.sellPricesRows and tab.sellPricesRows[1], tab.sellPricesRows and tab.sellPricesRows[2]
	local dc1 = dRow1 and dRow1.depthBar and dRow1.depthBar._colorTexture
	local dc2 = dRow2 and dRow2.depthBar and dRow2.depthBar._colorTexture
	check(dc1 ~= nil and dc1[1] >= 0.90 and math.abs((dc1[4] or 0) - 0.12) < 1e-6,
		"Concept 4 Dark/Goblin: orderbook base depthBar uses luminous gold (r>=0.90) at 0.12 alpha")
	check(dc2 ~= nil and dc2[2] >= 0.85 and math.abs((dc2[4] or 0) - 0.12) < 1e-6,
		"Concept 4 Dark/Goblin: orderbook own-listing depthBar uses bright emerald (g>=0.85) at 0.12 alpha")

	-- kpi_bg.blp on sellSummaryCard + cta_bg.blp on postBtn
	local kpiAsset = Theme.GetSkinAsset("goblin", "kpi_bg")
	local ctaAsset = Theme.GetSkinAsset("goblin", "cta_bg")
	check(tab.sellSummaryCard.kpiBgTex ~= nil and tab.sellSummaryCard.kpiBgTex:IsShown() == true
		and tab.sellSummaryCard.kpiBgTex:GetTexture() == kpiAsset,
		"Concept 4 Dark/Goblin: sellSummaryCard applies Goblin Baron kpi_bg.blp")
	check(tab.sellSummaryCard.bronzeGrad ~= nil and tab.sellSummaryCard.bronzeGrad:IsShown() == true,
		"Concept 4 Dark/Goblin: sellSummaryCard bronze gradient shown")
	local sumStroke = plateStroke(tab.sellSummaryCard.plate)
	check(sumStroke and sumStroke[1] > 0.65 and sumStroke[3] < 0.30,
		"Concept 4 Dark/Goblin: sellSummaryCard uses #c0902e brass border")
	check(tab.postBtn.skinArt ~= nil and tab.postBtn.skinArt:IsShown() == true
		and tab.postBtn.skinArt:GetTexture() == ctaAsset,
		"Concept 4 Dark/Goblin: postBtn layers Goblin Baron cta_bg.blp")
	-- Verify makeFramedBtn press/release restores canonical label points cleanly
	if tab.postBtn.fs and tab.postBtn.GetScript then
		local onDown = tab.postBtn:GetScript("OnMouseDown")
		local onUp = tab.postBtn:GetScript("OnMouseUp")
		if onDown and onUp then
			local _, _, _, rx, ry = getAnchorPoint(tab.postBtn.fs, "LEFT")
			onDown(tab.postBtn, "LeftButton")
			onUp(tab.postBtn, "LeftButton")
			local _, _, _, ux, uy = getAnchorPoint(tab.postBtn.fs, "LEFT")
			check(ux == rx and uy == ry, "Concept 4: makeFramedBtn press/release restores label anchor cleanly")
		end
	end

	-- 3b. Light Mode preservation (Concept 4 dark overlays/BLPs off, opaque light bgPlate restored)
	API.SetSkin("standard")
	Theme.SetMode("light")
	tab.Render()

	local lBgFill, lBgShown = plateFill(tab.frame.bgPlate)
	check(lBgShown == true and lBgFill and lBgFill[1] > 0.85 and lBgFill[2] > 0.85 and lBgFill[3] > 0.85 and (lBgFill[4] or 0) >= 0.90,
		"Light mode: tabFrame.bgPlate restored opaque and visible")
	check(tab.topBarTopAccent:IsShown() == true and tab.topDiv1:IsShown() == true and tab.topDiv2:IsShown() == true
		and tab.sellPricesTopAccent:IsShown() == true and tab.sellSummaryTopAccent:IsShown() == true,
		"Light mode: top accents and zone dividers restored")
	check(not tab.sellZone1.wellDepthTex:IsShown() and not tab.sellZone1.wellMarbleTex:IsShown()
		and not select(2, plateStroke(tab.sellZone1.innerRim)),
		"Light mode: dark obsidian gradients, marble textures, and silver-iron rims hidden")
	check(not tab.iconDropBtn.socketTex:IsShown(), "Light mode: socket.blp hidden")
	check(not tab.sellSummaryCard.kpiBgTex:IsShown() and not tab.sellSummaryCard.bronzeGrad:IsShown(),
		"Light mode: bronze kpi_bg.blp and bronze gradient hidden")
	check(not tab.postBtn.skinArt:IsShown(), "Light mode: cta_bg.blp hidden")
	check(not tab.sellBagHdrBg:IsShown() and not tab.sellPricesHdrBg:IsShown(),
		"Light mode: dark metallic header bevels hidden")

	-- 3c. Round-trip back to Goblin Dark restores Concept 4 cleanly
	API.SetSkin("goblin")
	Theme.SetMode("dark")
	tab.Render()
	check((not select(2, plateFill(tab.frame.bgPlate))) and tab.iconDropBtn.socketTex:IsShown()
		and tab.sellSummaryCard.kpiBgTex:IsShown() and tab.postBtn.skinArt:IsShown(),
		"Switching Light -> Goblin Dark cleanly restores full Concept 4 stone/obsidian/brass chrome")

	sl.items, sl.activeIndex = origItems, origIdx
	tab.Render()
end

print(string.format("PASS: test_opacity_and_concept4 (%d assertions, MerchantMaster_locals=%d/200)", count, mmPeakLocals))
