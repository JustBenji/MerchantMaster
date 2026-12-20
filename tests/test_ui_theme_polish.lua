-- UI Theme Polish & Micro-Animations Verification Suite (Lua 5.1)
local testsDir = (debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./"
local ns, createdFrames, hostEnv = dofile(testsDir .. "host_fixture.lua")
local Theme = ns.Theme
local app = ns.app

local count = 0
local function check(ok, msg)
	count = count + 1
	if not ok then
		error("UI THEME POLISH FAIL [" .. count .. "]: " .. tostring(msg), 2)
	end
end

local function approx(a, b, eps, msg)
	eps = eps or 0.015
	check(type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps,
		string.format("%s (got %s, expected %s)", tostring(msg), tostring(a), tostring(b)))
end

local function strip(s)
	return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function hexToRgb(hex)
	return {
		tonumber(hex:sub(1, 2), 16) / 255,
		tonumber(hex:sub(3, 4), 16) / 255,
		tonumber(hex:sub(5, 6), 16) / 255,
	}
end

local function srgbToLinear(c)
	if c <= 0.03928 then return c / 12.92 end
	return ((c + 0.055) / 1.055) ^ 2.4
end

local function relLum(rgb)
	return 0.2126 * srgbToLinear(rgb[1]) + 0.7152 * srgbToLinear(rgb[2]) + 0.0722 * srgbToLinear(rgb[3])
end

local function contrastRatio(c1, c2)
	local l1, l2 = relLum(c1), relLum(c2)
	local hi, lo = math.max(l1, l2), math.min(l1, l2)
	return (hi + 0.05) / (lo + 0.05)
end

-- Flush any boot-time animations to start from a clean zero-idle baseline
Theme.StepAnimations(1.0)

---------------------------------------------------------------------------------------------------
-- 1. Micro-Animation Engine (Single Shared Ticker, Zero Idle CPU, Interruption, Headless Fallback)
---------------------------------------------------------------------------------------------------
do
	check(type(Theme.Animate) == "function", "Theme.Animate exported")
	check(type(Theme.StopAnimation) == "function", "Theme.StopAnimation exported")
	check(type(Theme.GetActiveTweenCount) == "function", "Theme.GetActiveTweenCount exported")
	check(type(Theme.EASINGS) == "table" and type(Theme.EASINGS.easeOut) == "function", "Theme.EASINGS exported")

	local vals, doneCount = {}, 0
	Theme.Animate("test_num", 0.10, function() return 0, 100 end, function(v)
		vals[#vals + 1] = v
	end, "easeOut", function()
		doneCount = doneCount + 1
	end)

	local ticker = Theme.GetAnimationTicker()
	check(ticker ~= nil and type(ticker:GetScript("OnUpdate")) == "function",
		"Active tween attaches OnUpdate to single shared ticker frame")
	check(Theme.GetActiveTweenCount() == 1, "Active tween count is 1 while running")

	-- Halfway step: easeOut should be ahead of linear 50
	ticker:GetScript("OnUpdate")(ticker, 0.05)
	check(#vals == 1 and vals[1] > 80 and vals[1] < 100,
		"easeOut halfway value is snappy (>80, <100), got " .. tostring(vals[1]))
	check(doneCount == 0 and Theme.GetActiveTweenCount() == 1, "Tween still running at 50ms")

	-- Complete step: finishes cleanly and detaches OnUpdate (zero idle CPU)
	ticker:GetScript("OnUpdate")(ticker, 0.06)
	approx(vals[#vals], 100, 1e-6, "Tween snaps to exact end value 100")
	check(doneCount == 1, "onDone fires once on completion")
	check(Theme.GetActiveTweenCount() == 0, "Active tween count drops to 0 on completion")
	check(ticker:GetScript("OnUpdate") == nil, "OnUpdate detaches automatically when active tweens == 0")

	-- Interruption / retargeting on the same key preserves activeCount == 1
	local curVal, oldDone, newDone = 0, 0, 0
	Theme.Animate("retarget_key", 0.20, function() return curVal, 100 end, function(v) curVal = v end, "linear", function() oldDone = oldDone + 1 end)
	Theme.StepAnimations(0.05)
	approx(curVal, 25, 0.5, "Linear tween at 25% reaches 25")
	Theme.Animate("retarget_key", 0.10, function() return curVal, 0 end, function(v) curVal = v end, "linear", function() newDone = newDone + 1 end)
	check(Theme.GetActiveTweenCount() == 1, "Retargeting same key keeps activeCount == 1")
	Theme.StepAnimations(0.05)
	approx(curVal, 12.5, 0.5, "Retargeted tween interpolates smoothly from interrupted value 25 -> 12.5")
	Theme.StepAnimations(0.06)
	approx(curVal, 0, 1e-6, "Retargeted tween finishes at 0")
	check(oldDone == 0 and newDone == 1, "Interrupted tween suppresses stale onDone and runs new onDone")
	check(Theme.GetActiveTweenCount() == 0 and ticker:GetScript("OnUpdate") == nil, "Ticker detaches after retargeted tween")

	-- RGBA table tweening + StopAnimation
	local colOut
	Theme.Animate("color_key", 0.10, { { 0, 0, 0, 0 }, { 1, 0.5, 0.25, 1 } }, function(c) colOut = { c[1], c[2], c[3], c[4] } end, "linear")
	Theme.StepAnimations(0.05)
	approx(colOut[1], 0.5, 0.01, "RGBA tween interpolates R")
	approx(colOut[2], 0.25, 0.01, "RGBA tween interpolates G")
	Theme.StopAnimation("color_key")
	check(Theme.GetActiveTweenCount() == 0 and ticker:GetScript("OnUpdate") == nil, "StopAnimation detaches ticker at 0")

	-- Headless Lua 5.1 fallback when GetTime is unavailable
	local savedGetTime = _G.GetTime
	_G.GetTime = nil
	local fbVal, fbDone = 0, false
	Theme.Animate("headless_key", 0.15, function() return 10, 90 end, function(v) fbVal = v end, function() fbDone = true end)
	_G.GetTime = savedGetTime
	approx(fbVal, 90, 1e-6, "Headless fallback without GetTime completes immediately to 90")
	check(fbDone == true and Theme.GetActiveTweenCount() == 0, "Headless fallback invokes onDone with 0 active tweens")
end

---------------------------------------------------------------------------------------------------
-- 2. P0 #2 — Goblin/Baron Tokens & Dark-Skin Muted Contrast (>= 4.85:1)
---------------------------------------------------------------------------------------------------
do
	local gob = Theme.SKIN_PALETTES.goblin
	check(gob ~= nil, "Goblin skin palette exists")
	-- Sky #4DC6F7 (0x4d/255=0.302, 0xc6/255=0.776, 0xf7/255=0.969)
	approx(gob.accentBlue[1], 0x4d / 255, 0.005, "Goblin accentBlue R (#4DC6F7)")
	approx(gob.accentBlue[2], 0xc6 / 255, 0.005, "Goblin accentBlue G (#4DC6F7)")
	approx(gob.accentBlue[3], 0xf7 / 255, 0.005, "Goblin accentBlue B (#4DC6F7)")
	check(gob.hexBlue == "4dc6f7", "Goblin hexBlue is 4dc6f7, got " .. tostring(gob.hexBlue))
	-- Distinct from accentGreen (#5ff9ad)
	check(math.abs(gob.accentBlue[3] - gob.accentGreen[3]) > 0.25, "Goblin accentBlue cleanly separated from accentGreen")
	-- Emerald pillThumb #1E7F4B (0x1e/255=0.118, 0x7f/255=0.498, 0x4b/255=0.294)
	approx(gob.pillThumb[1], 0x1e / 255, 0.005, "Goblin pillThumb R (#1E7F4B)")
	approx(gob.pillThumb[2], 0x7f / 255, 0.005, "Goblin pillThumb G (#1E7F4B)")
	approx(gob.pillThumb[3], 0x4b / 255, 0.005, "Goblin pillThumb B (#1E7F4B)")
	check(gob.pillThumb[2] > gob.pillThumb[1] * 2, "Goblin pillThumb is emerald, not brown")

	-- Check hexMuted >= 4.85:1 on dark and all 5 Warcraft dark skins
	local darkPalettes = {
		{ name = "dark",      pal = Theme.PALETTES.dark },
		{ name = "goblin",    pal = Theme.SKIN_PALETTES.goblin },
		{ name = "human",     pal = Theme.SKIN_PALETTES.human },
		{ name = "night_elf", pal = Theme.SKIN_PALETTES.night_elf },
		{ name = "orc",       pal = Theme.SKIN_PALETTES.orc },
		{ name = "undead",    pal = Theme.SKIN_PALETTES.undead },
	}
	for _, entry in ipairs(darkPalettes) do
		local pal = entry.pal
		local mutedRgb = hexToRgb(pal.hexMuted)
		local crCard = contrastRatio(mutedRgb, pal.cardBg)
		local crWin = contrastRatio(mutedRgb, pal.winBg)
		local crCardRounded = math.floor(crCard * 100 + 0.5) / 100
		check(crCardRounded >= 4.85, string.format("%s hexMuted (#%s) on cardBg contrast %.3f (%.2f) >= 4.85", entry.name, pal.hexMuted, crCard, crCardRounded))
		check(crWin >= 4.85, string.format("%s hexMuted (#%s) on winBg contrast %.2f >= 4.85", entry.name, pal.hexMuted, crWin))
	end

	-- FormatSalesPerDay uses pal.hexMuted for nil/zero (not legacy 6e6b64 / 7a766e)
	Theme.SetSkin("goblin", true)
	local sNil = Theme.FormatSalesPerDay(nil)
	local sZero = Theme.FormatSalesPerDay(0)
	check(sNil == "|cff" .. gob.hexMuted .. "—|r", "Goblin FormatSalesPerDay(nil) uses pal.hexMuted, got " .. tostring(sNil))
	check(sZero == "|cff" .. gob.hexMuted .. "0.0|r", "Goblin FormatSalesPerDay(0) uses pal.hexMuted, got " .. tostring(sZero))

	Theme.SetSkin("standard", true)
	Theme.SetMode("dark", true)
	check(Theme.FormatSalesPerDay(nil) == "|cff98989d—|r", "Dark FormatSalesPerDay(nil) uses dark hexMuted (#98989d)")
	check(Theme.FormatSalesPerDay(0) == "|cff98989d0.0|r", "Dark FormatSalesPerDay(0) uses dark hexMuted (#98989d)")
end

---------------------------------------------------------------------------------------------------
-- 3. P0 #1 — Skin-Aware Buttons (`attachApplePlate`) & `Theme.AttachButtonPressFeedback`
---------------------------------------------------------------------------------------------------
do
	Theme.SetSkin("goblin", true)
	local host = CreateFrame("Frame", nil, app.panel)
	host:SetSize(400, 120)

	local btn = Theme.CreatePlateButton(host, "Scan Market", 120, 24, { pill = true })
	check(btn._mmPlate ~= nil, "CreatePlateButton exposes _mmPlate")
	check(btn._mmPlate.isCustom == true and btn._mmPlate.shape == "glass_r8",
		"Custom skin converts pill=true interactive button to glass_r8")
	check(btn._mmPlate.cornerSize == math.min(6, math.floor(24 * 0.35)),
		"Custom skin clamps cornerSize to min(6, floor(h*0.35))=6, got " .. tostring(btn._mmPlate.cornerSize))
	check(btn._mmPlate.hasStroke == true and btn._mmPlate.stroke ~= nil,
		"Custom skin enforces mandatory 1px stroke on interactive buttons")
	check((btn._mmPlate.fillColor[4] or 0) >= 0.90,
		"Custom skin uses opaque fill (alpha >= 0.90), got " .. tostring(btn._mmPlate.fillColor[4]))

	-- Smaller height button verifies cornerSize clamp math.min(6, math.floor(h * 0.35))
	local smallBtn = Theme.CreatePlateButton(host, "Go", 48, 16, { pill = true })
	check(smallBtn._mmPlate.cornerSize == 5,
		"16px custom skin button clamps cornerSize to floor(16*0.35)=5, got " .. tostring(smallBtn._mmPlate.cornerSize))

	-- Status badge preserves pill even on custom skins
	local badgeBtn = Theme.CreatePlateButton(host, "Live", 56, 20, { variant = "badge", pill = true })
	check(badgeBtn._mmPlate.shape == "pill", "variant='badge' retains pill shape on custom skins")

	-- Live skin switch Goblin -> Standard -> Goblin swaps glass_r8 <-> pill cleanly
	Theme.SetSkin("standard", true)
	check(btn._mmPlate.isCustom == false and btn._mmPlate.shape == "pill" and btn._mmPlate.hasStroke == false,
		"Switching to Modern Glass restores borderless pill button")
	Theme.SetSkin("goblin", true)
	check(btn._mmPlate.isCustom == true and btn._mmPlate.shape == "glass_r8" and btn._mmPlate.hasStroke == true,
		"Switching back to Goblin restores framed glass_r8 button")

	-- Press & hover micro-feedback: preserves caller scripts via HookScript
	local origEnterCalls, origDownCalls = 0, 0
	local fbBtn = Theme.CreatePlateButton(host, "Post Item", 110, 26, { pill = true })
	fbBtn:HookScript("OnEnter", function() origEnterCalls = origEnterCalls + 1 end)
	fbBtn:HookScript("OnMouseDown", function() origDownCalls = origDownCalls + 1 end)

	local _, _, _, restX, restY = fbBtn._mmLabel:GetPoint(1)
	fbBtn:GetScript("OnMouseDown")(fbBtn, "LeftButton")
	local _, _, _, downX, downY = fbBtn._mmLabel:GetPoint(1)
	check(downX == restX and downY == restY - 1,
		string.format("OnMouseDown shifts label down by 1px (restY=%s, downY=%s)", tostring(restY), tostring(downY)))
	check(origDownCalls == 1, "HookScript preserves caller OnMouseDown")

	-- Second OnMouseDown while already pressed never double-shifts
	fbBtn:GetScript("OnMouseDown")(fbBtn, "LeftButton")
	local _, _, _, downY2 = nil, nil, nil, select(5, fbBtn._mmLabel:GetPoint(1))
	check(downY2 == restY - 1, "Repeated OnMouseDown does not double-shift label")

	fbBtn:GetScript("OnMouseUp")(fbBtn, "LeftButton")
	local _, _, _, upX, upY = fbBtn._mmLabel:GetPoint(1)
	check(upX == restX and upY == restY, "OnMouseUp cleanly restores rest anchor")

	-- Hover brighten & border ease (100ms) + ticker detach
	local strokeBefore = fbBtn._mmPlate.stroke.pieces[1]._vertexColor[1]
	fbBtn:GetScript("OnEnter")(fbBtn)
	check(origEnterCalls == 1, "HookScript preserves caller OnEnter")
	check(Theme.GetActiveTweenCount() >= 1, "Hover OnEnter starts smooth border/fill ease")
	Theme.StepAnimations(0.12)
	local strokeHovered = fbBtn._mmPlate.stroke.pieces[1]._vertexColor[1]
	check(strokeHovered > strokeBefore + 0.05,
		string.format("Hover brightens button border (%.3f -> %.3f)", strokeBefore, strokeHovered))
	check(Theme.GetActiveTweenCount() == 0, "Hover tween completes and detaches OnUpdate")

	fbBtn:GetScript("OnLeave")(fbBtn)
	Theme.StepAnimations(0.12)
	local strokeRestored = fbBtn._mmPlate.stroke.pieces[1]._vertexColor[1]
	approx(strokeRestored, strokeBefore, 0.005, "OnLeave restores base border color")
	check(Theme.GetActiveTweenCount() == 0, "Leave tween detaches OnUpdate")

	-- Disabled state skips press shift and hover ease
	fbBtn:SetEnabled(false)
	fbBtn:GetScript("OnMouseDown")(fbBtn, "LeftButton")
	check(select(5, fbBtn._mmLabel:GetPoint(1)) == restY, "Disabled button skips 1px press shift")
	fbBtn:GetScript("OnEnter")(fbBtn)
	check(Theme.GetActiveTweenCount() == 0, "Disabled button skips hover ease tween")
	fbBtn:SetEnabled(true)

	-- Combat lockdown safety: protected frame never fails or shifts points in combat
	local savedCombat = _G.InCombatLockdown
	_G.InCombatLockdown = function() return true end
	fbBtn.IsProtected = function() return true end
	local okCombat, errCombat = pcall(function()
		fbBtn:GetScript("OnMouseDown")(fbBtn, "LeftButton")
		fbBtn:GetScript("OnMouseUp")(fbBtn, "LeftButton")
	end)
	_G.InCombatLockdown = savedCombat
	fbBtn.IsProtected = nil
	check(okCombat, "InCombatLockdown press feedback never throws: " .. tostring(errCombat))
	check(select(5, fbBtn._mmLabel:GetPoint(1)) == restY, "Protected button never mutates anchors during InCombatLockdown")
end

---------------------------------------------------------------------------------------------------
-- 4. P0 #6 & P1 — SlimScrollBar, TYPE_SCALE & ApplyFont, SkinCheckButton, SegmentedControl, SubTabBar
---------------------------------------------------------------------------------------------------
do
	-- SlimScrollBar bare Slider with GetThumbTexture() == nil
	local bareSlider = CreateFrame("Slider", nil, app.panel)
	bareSlider._thumb = nil
	function bareSlider:GetThumbTexture() return self._thumb end
	function bareSlider:SetThumbTexture(path)
		local tex = self:CreateTexture(nil, "ARTWORK")
		tex:SetTexture(path)
		tex:SetSize(8, 8)
		self._thumb = tex
		self._thumbPathSet = path
		return tex
	end
	Theme.SetSkin("goblin", true)
	Theme.SlimScrollBar(bareSlider)
	check(bareSlider._thumbPathSet == "Interface\\Buttons\\WHITE8X8",
		"SlimScrollBar calls SetThumbTexture('Interface\\\\Buttons\\\\WHITE8X8') when thumb is nil")
	check(bareSlider._mmThumbTex ~= nil and bareSlider._mmThumbTex:GetWidth() == 4 and bareSlider._mmThumbTex:GetHeight() >= 28,
		"SlimScrollBar sizes created thumb visibly (4px wide, >=28px tall)")
	approx(bareSlider._mmThumbTex._colorTexture[4], 0.45, 0.005, "SlimScrollBar dark thumb alpha raised to 0.45")
	Theme.SetSkin("standard", true)
	Theme.SetMode("light", true)
	approx(bareSlider._mmThumbTex._colorTexture[4], 0.45, 0.005, "SlimScrollBar light thumb alpha raised to 0.45")

	-- TYPE_SCALE & integer rounding in ApplyFont
	check(type(Theme.TYPE_SCALE) == "table", "Theme.TYPE_SCALE exported")
	check(Theme.TYPE_SCALE.micro == 10 and Theme.TYPE_SCALE.body == 11 and Theme.TYPE_SCALE.title == 12
		and Theme.TYPE_SCALE.heading == 15 and Theme.TYPE_SCALE.kpi == 20,
		"Theme.TYPE_SCALE matches exact 10/11/12/15/20 5-step scale")
	local fs = app.panel:CreateFontString(nil, "OVERLAY")
	Theme.ApplyFont(fs, "kpi", "semibold")
	check(select(2, fs:GetFont()) == 20, "ApplyFont resolves named TYPE_SCALE token 'kpi' -> 20")
	Theme.ApplyFont(fs, 10.5, "regular")
	check(select(2, fs:GetFont()) == 11, "ApplyFont rounds 10.5 -> 11")
	Theme.ApplyFont(fs, 11.4, "regular")
	check(select(2, fs:GetFont()) == 11, "ApplyFont rounds 11.4 -> 11")
	Theme.ApplyFont(fs, 13.6, "semibold")
	check(select(2, fs:GetFont()) == 14, "ApplyFont rounds 13.6 -> 14")

	-- SkinCheckButton: 1px pill_stroke track border + 120ms sliding knob & track ease
	Theme.SetSkin("goblin", true)
	local cb = CreateFrame("CheckButton", nil, app.panel, "UICheckButtonTemplate")
	cb:SetChecked(false)
	Theme.SkinCheckButton(cb)
	check(cb._mmTrackBorder ~= nil and #cb._mmTrackBorder.pieces == 3,
		"SkinCheckButton attaches 1px pill_stroke 3-slice track border")
	check(cb._mmTrackBorder.pieces[1]:GetTexture() == Theme.ASSETS.pill_stroke,
		"SkinCheckButton track border uses Theme.ASSETS.pill_stroke")
	check(cb._mmTrackBorder.pieces[1]._vertexColor[4] >= 0.5,
		"SkinCheckButton OFF border is visibly stroked on Goblin skin")
	local _, _, _, offX = cb._mmKnob:GetPoint(1)
	approx(offX, 2, 0.01, "SkinCheckButton starts OFF with knob at x=2")

	cb:SetChecked(true)
	check(Theme.GetActiveTweenCount() >= 1, "Toggling CheckButton starts 120ms knob/track slide tween")
	Theme.StepAnimations(0.06)
	local _, _, _, midX = cb._mmKnob:GetPoint(1)
	check(midX > 2 and midX < 18, "Knob slides smoothly mid-tween (2 < x < 18), got " .. tostring(midX))
	Theme.StepAnimations(0.08)
	local _, _, _, onX = cb._mmKnob:GetPoint(1)
	approx(onX, 18, 0.01, "Knob finishes at x=18 on ON state")
	check(Theme.GetActiveTweenCount() == 0, "Switch animation detaches OnUpdate at completion")

	-- CreateSegmentedControl: auto-framed on custom skins + GetStringWidth widths + 130ms sliding thumb
	local seg = Theme.CreateSegmentedControl(app.panel, {
		{ key = "a", label = "Short" },
		{ key = "b", label = "Very Long Segment Label" },
		{ key = "c", label = "Third" },
	}, { height = 28, activeKey = "a" })
	check(seg.skinTrack ~= nil and seg.skinThumb ~= nil, "CreateSegmentedControl creates auto-framed custom skin layers")
	check(seg.skinTrack.fill.pieces[1]:IsShown() and seg.skinTrack.stroke.pieces[1]:IsShown(),
		"CreateSegmentedControl shows framed glass_r8 track with stroke on Goblin skin")
	check(not seg.track.fill.pieces[1]:IsShown(), "CreateSegmentedControl hides Modern Glass pill track on Goblin skin")
	local longBtnW = seg.buttons.b:GetWidth()
	local longStrW = seg.buttons.b._label:GetStringWidth()
	check(longBtnW >= longStrW + 24,
		string.format("SegmentedControl measures GetStringWidth with generous padding (btnW=%s >= strW+24=%s)",
			tostring(longBtnW), tostring(longStrW + 24)))
	-- Check sliding thumb animation
	local startX = select(4, seg.buttons.a:GetPoint(1))
	local endX = select(4, seg.buttons.b:GetPoint(1))
	seg:SetActive("b", false)
	check(Theme.GetActiveTweenCount() >= 1, "SegmentedControl SetActive triggers sliding thumb tween")
	Theme.StepAnimations(0.06)
	local _, _, _, slideX = seg.thumb:GetPoint(1)
	check(slideX > startX and slideX < endX,
		string.format("SegmentedControl thumb glides between tabs (%s < %s < %s)", tostring(startX), tostring(slideX), tostring(endX)))
	Theme.StepAnimations(0.10)
	local finalAnchor, finalRel = seg.thumb:GetPoint(1)
	check(finalAnchor == "TOPLEFT" and finalRel == seg.buttons.b,
		"SegmentedControl thumb locks cleanly to active button on completion")
	check(Theme.GetActiveTweenCount() == 0, "SegmentedControl animation detaches OnUpdate")

	-- Switching to Standard restores Modern Glass pill track on auto-framed segmented control
	Theme.SetSkin("standard", true)
	check(seg.track.fill.pieces[1]:IsShown() and not seg.skinTrack.fill.pieces[1]:IsShown(),
		"SegmentedControl restores Modern Glass pill track on Standard skin")

	-- CreateSubTabBar: auto-framed on custom skins + GetStringWidth widths + 130ms sliding thumb
	Theme.SetSkin("goblin", true)
	local subPicked
	local subBar = Theme.CreateSubTabBar(app.panel, {
		{ key = "t1", label = "Overview", hint = "Summary metrics" },
		{ key = "t2", label = "Forged Delivery (Reputation)", hint = "Rep planner" },
	}, function(k) subPicked = k end)
	check(subBar.trackSkin.fill.pieces[1]:IsShown() and subBar.trackSkin.stroke.pieces[1]:IsShown(),
		"CreateSubTabBar auto-frames with glass_r8 + stroke on Goblin skin")
	local t2W = subBar.buttons.t2:GetWidth()
	local t2StrW = subBar.buttons.t2._mmLabel:GetStringWidth()
	check(t2W >= t2StrW + 22, "CreateSubTabBar sizes wide tab from GetStringWidth + generous padding")
	subBar:SetActiveKey("t1")
	check(subBar.thumb:IsShown() and select(2, subBar.thumb:GetPoint(1)) == subBar.buttons.t1,
		"CreateSubTabBar snaps sliding thumb on first SetActiveKey")
	subBar:SetActiveKey("t2")
	check(Theme.GetActiveTweenCount() >= 1, "CreateSubTabBar animates thumb slide on tab change")
	Theme.StepAnimations(0.06)
	local _, _, _, subSlideX = subBar.thumb:GetPoint(1)
	check(subSlideX > 4, "CreateSubTabBar thumb slides smoothly mid-tween")
	Theme.StepAnimations(0.10)
	check(select(2, subBar.thumb:GetPoint(1)) == subBar.buttons.t2 and Theme.GetActiveTweenCount() == 0,
		"CreateSubTabBar thumb locks cleanly onto target tab and detaches ticker")
	subBar.buttons.t2:Click("LeftButton")
	check(subPicked == "t2", "CreateSubTabBar click handler works")
end

---------------------------------------------------------------------------------------------------
-- 5. OpenDropDown 110ms Alpha Ease-In, CreateWindowControlButton & Shared Formatters
---------------------------------------------------------------------------------------------------
do
	-- OpenDropDown 110ms alpha ease-in
	local ddAnchor = CreateFrame("Button", nil, app.panel)
	ddAnchor:SetSize(120, 24)
	Theme.CloseDropDown()
	local alphas = {}
	Theme.OpenDropDown(ddAnchor, { { key = "a", label = "Option A" }, { key = "b", label = "Option B" } }, "a", function() end)
	local dd = Theme.GetDropDownMenu()
	check(dd ~= nil and dd:IsShown(), "OpenDropDown opens menu")
	-- Re-open with alpha spy to measure exact 0 -> 1 curve
	Theme.CloseDropDown()
	local origSetAlpha = dd.SetAlpha
	dd.SetAlpha = function(self, a)
		alphas[#alphas + 1] = a
		if origSetAlpha then origSetAlpha(self, a) end
	end
	Theme.OpenDropDown(ddAnchor, { { key = "a", label = "Option A" }, { key = "b", label = "Option B" } }, "a", function() end)
	check(alphas[1] == 0 and Theme.GetActiveTweenCount() >= 1, "OpenDropDown starts at alpha 0 and animates")
	Theme.StepAnimations(0.055)
	check(alphas[#alphas] > 0.5 and alphas[#alphas] < 1.0,
		"OpenDropDown mid-ease alpha is smooth easeOut (0.5..1.0), got " .. tostring(alphas[#alphas]))
	Theme.StepAnimations(0.08)
	approx(alphas[#alphas], 1.0, 1e-6, "OpenDropDown finishes at alpha 1.0")
	check(Theme.GetActiveTweenCount() == 0, "OpenDropDown detaches ticker when done")
	dd.SetAlpha = origSetAlpha
	Theme.CloseDropDown()

	-- CreateWindowControlButton (close, minimize, maximize, settings)
	Theme.SetSkin("goblin", true)
	local clicked = {}
	local closeCtrl = Theme.CreateWindowControlButton(app.panel, "close", { onClick = function() clicked.close = true end })
	local minCtrl   = Theme.CreateWindowControlButton(app.panel, "minimize", { onClick = function() clicked.min = true end })
	local maxCtrl   = Theme.CreateWindowControlButton(app.panel, "maximize", { onClick = function() clicked.max = true end })
	check(closeCtrl:GetWidth() == 26 and closeCtrl:GetHeight() == 26, "CreateWindowControlButton defaults to 26x26")
	check(closeCtrl.plate ~= nil and closeCtrl.plate.kind == "glass_r8" and closeCtrl.plate.stroke ~= nil,
		"CreateWindowControlButton uses framed glass_r8 surface")
	check(closeCtrl.glyph and closeCtrl.glyph:GetTexture() == Theme.ASSETS.icon_close,
		"close window control uses icon_close texture")
	check(minCtrl.glyph and minCtrl.glyph._colorTexture ~= nil,
		"minimize window control uses vector SetColorTexture bar (not ASCII '-')")
	check(maxCtrl.glyph and maxCtrl.glyph:GetObjectType() == "Frame" and select("#", maxCtrl.glyph:GetRegions()) == 4,
		"maximize window control uses 4-bar vector square frame (not ASCII '[]')")
	for _, b in ipairs({ closeCtrl, minCtrl, maxCtrl }) do
		for _, r in ipairs({ b:GetRegions() }) do
			check(r:GetObjectType() ~= "FontString", "Window control uses zero ASCII FontString text")
		end
	end
	closeCtrl:Click("LeftButton")
	minCtrl:Click("LeftButton")
	maxCtrl:Click("LeftButton")
	check(clicked.close and clicked.min and clicked.max, "Window control onClick callbacks fire")

	-- Shared Formatters: thousands commas (2,564g) & FormatSalesPerDay (%.1f)
	check(strip(Theme.FormatMoneyText(25640000)) == "2,564g 00s",
		"FormatMoneyText adds thousands commas: got " .. strip(Theme.FormatMoneyText(25640000)))
	check(strip(Theme.FormatMoneyParts(25641234).text) == "2,564g 12s 34c",
		"FormatMoneyParts adds thousands commas: got " .. strip(Theme.FormatMoneyParts(25641234).text))
	check(Theme.FormatGold(25640000, { plain = true }) == "2,564g",
		"FormatGold formats 2,564g with thousands comma: got " .. tostring(Theme.FormatGold(25640000, { plain = true })))
	check(Theme.FormatNumber(1234567) == "1,234,567", "Theme.FormatNumber formats thousands commas")
	check(strip(Theme.FormatSalesPerDay(0.42)) == "0.4", "FormatSalesPerDay(0.42) -> '0.4', got " .. strip(Theme.FormatSalesPerDay(0.42)))
	check(strip(Theme.FormatSalesPerDay(4.26)) == "4.3", "FormatSalesPerDay(4.26) -> '4.3', got " .. strip(Theme.FormatSalesPerDay(4.26)))
	check(strip(Theme.FormatSalesPerDay(12.5)) == "12.5", "FormatSalesPerDay(12.5) -> '12.5', got " .. strip(Theme.FormatSalesPerDay(12.5)))
	check(strip(Theme.FormatSalesPerDay(125.4)) == "125.4", "FormatSalesPerDay(125.4) -> '125.4', got " .. strip(Theme.FormatSalesPerDay(125.4)))
	check(strip(Theme.FormatSalesPerDay(1540)) == "1.5k", "FormatSalesPerDay(1540) -> '1.5k', got " .. strip(Theme.FormatSalesPerDay(1540)))
	check(strip(Theme.FormatSalesPerDay(0.02)) == "<0.1", "FormatSalesPerDay(0.02) -> '<0.1', got " .. strip(Theme.FormatSalesPerDay(0.02)))
	check(strip(Theme.FormatSalesPerDay(0)) == "0.0", "FormatSalesPerDay(0) -> '0.0', got " .. strip(Theme.FormatSalesPerDay(0)))
	check(strip(Theme.FormatSalesPerDay(nil)) == "—", "FormatSalesPerDay(nil) -> '—', got " .. strip(Theme.FormatSalesPerDay(nil)))
end

-- Wave 1 regressions: no-op theme setters, SetTableStyle single refresh, cold-launch sig,
-- floating resize clamp/dedupe, scrollbar drag dedupe + click suppression, toast OnHide cleanup
do
	-- 1. Cold-launch default skin matches initial lastPaintedSig -> no pendingRepaint
	local freshNs = {}
	assert(loadfile(testsDir .. "../UI_Theme.lua"))("MerchantMaster", freshNs)
	local FT = freshNs.Theme
	FT.ApplySavedSettings("dark", "t5_ruled", "goblin", true)
	check(FT.HasPendingRepaint() == false, "Cold-launch default goblin/dark/t5_ruled sets no unnecessary pendingRepaint")

	-- 2. No-op SetMode/SetSkin/SetTableStyle skip widget repaints, and SetTableStyle skips modeCallbacks
	local wRepaints, modeCbHits, styleCbHits, skinCbHits = 0, 0, 0, 0
	local token = {}
	FT.RegisterWidget(token, function() wRepaints = wRepaints + 1 end)
	FT.OnModeChanged(function() modeCbHits = modeCbHits + 1 end)
	FT.OnTableStyleChanged(function() styleCbHits = styleCbHits + 1 end)
	FT.OnSkinChanged(function() skinCbHits = skinCbHits + 1 end)

	FT.SetSkin("goblin")
	FT.SetMode("dark")
	FT.SetTableStyle("t5_ruled")
	check(wRepaints == 0 and modeCbHits == 0 and styleCbHits == 0 and skinCbHits == 0,
		"No-op SetSkin/SetMode/SetTableStyle perform 0 repaints and 0 callbacks")

	FT.SetTableStyle("t5_well")
	check(wRepaints == 1 and styleCbHits == 1 and modeCbHits == 0,
		"SetTableStyle change repaints once and fires tableStyleCallbacks without duplicate modeCallbacks")

	-- Switching mode silently while on custom skin performs 0 repaints; following SetSkin("standard") repaints once
	wRepaints, modeCbHits, skinCbHits = 0, 0, 0
	FT.SetMode("light", true)
	check(wRepaints == 0 and FT.GetUserMode() == "light",
		"Silent SetMode while on custom skin updates user mode with 0 widget repaints")
	FT.SetSkin("standard")
	check(wRepaints == 1 and skinCbHits == 1 and FT.GetMode() == "light",
		"Following SetSkin('standard') switches directly to light palette in 1 repaint")

	-- 3. CreateFloatingWindow resize OnUpdate caches clamped (w,h), clamps to screen edges, and paintModal avoids double chrome paint
	local savedUIP = _G.UIParent
	local savedCur = _G.GetCursorPosition
	local savedMBD = _G.IsMouseButtonDown
	Theme.SetSkin("goblin", true)
	local origUIPW = savedUIP and savedUIP.GetWidth
	local origUIPH = savedUIP and savedUIP.GetHeight
	if savedUIP then
		savedUIP.GetWidth = function() return 1000 end
		savedUIP.GetHeight = function() return 700 end
	end
	local resizeHits, lastRW, lastRH = 0, 0, 0
	local fw = Theme.CreateFloatingWindow("MMWave1ResizeTest", "Resize Test", 500, 400, {
		warcraftChrome = true,
		resizable = true,
		minW = 300, minH = 250,
		maxW = 1400, maxH = 1000,
		onResize = function(w, h) resizeHits = resizeHits + 1; lastRW, lastRH = w, h end,
	})
	fw.GetLeft = function() return 200 end
	fw.GetTop = function() return 600 end
	local curX, curY = 400, 400
	_G.GetCursorPosition = function() return curX, curY end
	_G.IsMouseButtonDown = function() return true end
	fw.resizeGrip:GetScript("OnMouseDown")(fw.resizeGrip, "LeftButton")
	local onUpd = fw.resizeGrip:GetScript("OnUpdate")
	resizeHits = 0
	onUpd(fw.resizeGrip, 0.016)
	check(resizeHits == 0, "Floating resize OnUpdate skips unchanged cursor frame")
	curX, curY = 2000, -1000 -- beyond screen edges
	onUpd(fw.resizeGrip, 0.016)
	check(resizeHits == 1 and lastRW <= 788 and lastRH <= 588,
		"Floating resize clamps to screen edges (" .. tostring(lastRW) .. "x" .. tostring(lastRH) .. ")")
	onUpd(fw.resizeGrip, 0.016)
	check(resizeHits == 1, "Floating resize OnUpdate caches clamped (w,h) and skips duplicate SetSize")
	fw.resizeGrip:GetScript("OnMouseUp")(fw.resizeGrip, "LeftButton")
	-- Verify paintModal does not double-paint warcraftChrome on skin change and hidden fw defers until OnShow (UI-024)
	local chromePaints = 0
	local origPaint = fw.warcraftChrome.Paint
	fw.warcraftChrome.Paint = function(self, pal)
		chromePaints = chromePaints + 1
		return origPaint(self, pal)
	end
	Theme.SetSkin("orc", true)
	check(chromePaints == 0, "UI-024: Hidden floating window defers warcraftChrome:Paint until OnShow")
	fw:Show()
	check(chromePaints == 1, "UI-024: Showing floating window flushes deferred warcraftChrome:Paint once")
	Theme.SetSkin("goblin", true)
	check(chromePaints == 2, "Floating window warcraftChrome:Paint runs once per skin change while visible (not duplicated by paintModal)")
	fw:Hide()
	if savedUIP then
		savedUIP.GetWidth = origUIPW
		savedUIP.GetHeight = origUIPH
	end

	-- 4. BindScrollbarDrag caches lastOffset and suppresses post-drag OnClick jump
	local sbHost = CreateFrame("Frame", nil, app.panel)
	sbHost:SetSize(200, 160)
	local offCalls, stepCalls = 0, 0
	local sb = Theme.CreateLightScrollbar(sbHost, function(d) stepCalls = stepCalls + (d or 0) end, function() offCalls = offCalls + 1 end, 28)
	sb:Update(0, 5, 40, true)
	sb.GetTop = function() return 500 end
	curX, curY = 100, 440
	sb.thumb:GetScript("OnMouseDown")(sb.thumb, "LeftButton")
	local sbUpd = sb:GetScript("OnUpdate")
	check(type(sbUpd) == "function", "Scrollbar drag attaches OnUpdate")
	sbUpd(sb, 0.016)
	sbUpd(sb, 0.016)
	check(offCalls == 1, "BindScrollbarDrag dedupes identical cursor offset across frames (got " .. tostring(offCalls) .. ")")
	sb.thumb:GetScript("OnMouseUp")(sb.thumb, "LeftButton")
	sb.thumb:GetScript("OnClick")(sb.thumb)
	check(stepCalls == 0, "BindScrollbarDrag suppresses post-drag thumb OnClick -1 jump")
	sb.thumb:GetScript("OnClick")(sb.thumb)
	check(stepCalls == -1, "Subsequent non-drag thumb OnClick still steps -1")
	sb:Hide()

	-- 5. CreateToast OnUpdate fallback cleans up on Hide
	local savedCTimer = _G.C_Timer
	_G.C_Timer = nil
	local toast = Theme.CreateToast(app.panel)
	toast.ShowToast("Wave1 toast", "success", 2.0)
	check(type(toast.frame:GetScript("OnUpdate")) == "function", "CreateToast fallback attaches OnUpdate without C_Timer")
	toast.frame:Hide()
	check(toast.frame:GetScript("OnUpdate") == nil, "CreateToast OnHide clears fallback OnUpdate cleanly")
	_G.C_Timer = savedCTimer
	_G.GetCursorPosition = savedCur
	_G.IsMouseButtonDown = savedMBD
end

---------------------------------------------------------------------------------------------------
-- 6. Cycle 3 (#1 reloadPlate tokens, #7 ddMenu Esc, #13 hidden repaintAll, #18 Reduced Motion, #20 helpers)
---------------------------------------------------------------------------------------------------
do
	-- #1: reloadPlateLeft / reloadPlateRight / reloadPlateText across dark, light, and all 5 Warcraft skins (>= 4.5:1)
	local function overRgb(dst, src, a)
		a = math.max(0, math.min(1, a or 1))
		return {
			dst[1] + (src[1] - dst[1]) * a,
			dst[2] + (src[2] - dst[2]) * a,
			dst[3] + (src[3] - dst[3]) * a,
		}
	end
	local allPalettes = {
		{ name = "dark",      pal = Theme.PALETTES.dark },
		{ name = "light",     pal = Theme.PALETTES.light },
		{ name = "goblin",    pal = Theme.SKIN_PALETTES.goblin },
		{ name = "human",     pal = Theme.SKIN_PALETTES.human },
		{ name = "night_elf", pal = Theme.SKIN_PALETTES.night_elf },
		{ name = "orc",       pal = Theme.SKIN_PALETTES.orc },
		{ name = "undead",    pal = Theme.SKIN_PALETTES.undead },
	}
	for _, entry in ipairs(allPalettes) do
		local pal = entry.pal
		check(type(pal.reloadPlateLeft) == "table" and type(pal.reloadPlateRight) == "table" and type(pal.reloadPlateText) == "table",
			entry.name .. " exports reloadPlateLeft, reloadPlateRight, reloadPlateText")
		local bgBase = pal.toolbarBg or pal.winBg
		local compL = overRgb(bgBase, pal.reloadPlateLeft, pal.reloadPlateLeft[4] or 1)
		local compR = overRgb(bgBase, pal.reloadPlateRight, pal.reloadPlateRight[4] or 1)
		local crRawL = contrastRatio(pal.reloadPlateText, pal.reloadPlateLeft)
		local crRawR = contrastRatio(pal.reloadPlateText, pal.reloadPlateRight)
		local crCompL = contrastRatio(pal.reloadPlateText, compL)
		local crCompR = contrastRatio(pal.reloadPlateText, compR)
		check(crRawL >= 4.5 and crRawR >= 4.5 and crCompL >= 4.5 and crCompR >= 4.5,
			string.format("%s reloadPlate contrast >= 4.5:1 (raw=%.2f/%.2f, comp=%.2f/%.2f)",
				entry.name, crRawL, crRawR, crCompL, crCompR))
	end

	-- #7: ddMenu OnKeyDown handles ESCAPE only (closes + propagate=false) without swallowing WASD
	local ddOwner = CreateFrame("Button", nil, app.panel)
	ddOwner:SetSize(120, 24)
	Theme.CloseDropDown()
	Theme.OpenDropDown(ddOwner, { { key = "x", label = "Item X" }, { key = "y", label = "Item Y" } }, "x", function() end)
	local dd = Theme.GetDropDownMenu()
	check(dd ~= nil and dd:IsShown() and dd.keyboard == true and dd.propagate == true,
		"#7: OpenDropDown enables keyboard with propagate=true so WASD passes through")
	local onKey = dd:GetScript("OnKeyDown")
	check(type(onKey) == "function", "#7: ddMenu binds OnKeyDown")
	onKey(dd, "W")
	check(dd:IsShown() and dd.propagate == true, "#7: Non-Escape key ('W') keeps ddMenu open and propagate=true")
	onKey(dd, "ESCAPE")
	check(not dd:IsShown() and dd.keyboard == false and dd.propagate == false,
		"#7: ESCAPE closes ddMenu, consumes Escape (propagate=false), and disables keyboard")
	-- Re-open and close via Theme.CloseDropDown (non-Escape hide) resets propagate=true cleanly
	Theme.OpenDropDown(ddOwner, { { key = "x", label = "Item X" } }, "x", function() end)
	check(dd:IsShown() and dd.keyboard == true and dd.propagate == true, "#7: Re-opening ddMenu restores keyboard=true and propagate=true")
	Theme.CloseDropDown()
	check(not dd:IsShown() and dd.keyboard == false and dd.propagate == true,
		"#7: Non-Escape hide resets keyboard=false and propagate=true cleanly")

	-- #13: repaintAll skips hidden (:IsVisible()==false) frames, records dirtyThemeSig, and flushes on OnShow
	Theme.SetSkin("standard", true)
	Theme.SetMode("dark", true)
	local visF = CreateFrame("Frame", nil, app.panel)
	visF:Show()
	local hidF = CreateFrame("Frame", nil, app.panel)
	hidF:Hide()
	local visHits, hidHits = 0, 0
	Theme.RegisterWidget(visF, function() visHits = visHits + 1 end)
	Theme.RegisterWidget(hidF, function() hidHits = hidHits + 1 end)
	Theme.SetMode("light", true)
	check(visHits == 1, "#13: Visible registered frame repaints immediately on theme switch")
	check(hidHits == 0 and type(hidF.dirtyThemeSig) == "string" and hidF.dirtyThemeSig ~= "",
		"#13: Hidden registered frame skips repaint and records dirtyThemeSig")
	hidF:Show()
	check(hidHits == 1 and hidF.dirtyThemeSig == nil,
		"#13: Showing dirty hidden frame flushes pending theme repaint once and clears dirtyThemeSig")
	hidF:Hide()
	hidF:Show()
	check(hidHits == 1, "#13: Re-showing clean frame without theme change does not double-repaint")
	Theme.SetMode("dark", true)
	Theme.SetSkin("goblin", true)

	-- #18: Theme.AnimationsDisabled / Theme.SetAnimationsDisabled backed by MerchantMasterDB
	check(type(Theme.AnimationsDisabled) == "function" and type(Theme.SetAnimationsDisabled) == "function",
		"#18: Theme.AnimationsDisabled and Theme.SetAnimationsDisabled exported")
	local prevReduced = _G.MerchantMasterDB and _G.MerchantMasterDB.reducedMotion
	Theme.SetAnimationsDisabled(true)
	check(Theme.AnimationsDisabled() == true and _G.MerchantMasterDB.reducedMotion == true,
		"#18: SetAnimationsDisabled(true) persists to MerchantMasterDB.reducedMotion")
	local rmVal, rmDone = 0, false
	Theme.Animate("rm_test", 0.25, function() return 0, 42 end, function(v) rmVal = v end, "easeOut", function() rmDone = true end)
	local rmTicker = Theme.GetAnimationTicker()
	check(rmVal == 42 and rmDone == true and Theme.GetActiveTweenCount() == 0
		and (not rmTicker or rmTicker:GetScript("OnUpdate") == nil),
		"#18: Theme.Animate snaps immediately to final value with 0 active tweens under Reduced Motion")
	local rmTex = app.panel:CreateTexture(nil, "ARTWORK")
	rmTex:SetAlpha(0)
	Theme.FadeAlpha(rmTex, 0.75, 0.20)
	check(math.abs((rmTex:GetAlpha() or 0) - 0.75) < 1e-4 and Theme.GetActiveFadeCount() == 0,
		"#18: Theme.FadeAlpha snaps immediately to final alpha with 0 active fades under Reduced Motion")
	Theme.SetAnimationsDisabled(false)
	check(Theme.AnimationsDisabled() == false and _G.MerchantMasterDB.reducedMotion == false,
		"#18: SetAnimationsDisabled(false) re-enables animations and updates DB")
	if _G.MerchantMasterDB then _G.MerchantMasterDB.reducedMotion = prevReduced end

	-- #20: Shared Theme.SetGradientFill (table + 8-scalar + cached CreateColor + SetVertexColor) & Theme.FitColumnBudgets
	local savedCC = _G.CreateColor
	local ccCreated, lastGrad = 0, nil
	_G.CreateColor = function(r, g, b, a)
		ccCreated = ccCreated + 1
		local obj = { r = r, g = g, b = b, a = a }
		function obj:SetRGBA(nr, ng, nb, na) self.r, self.g, self.b, self.a = nr, ng, nb, na end
		return obj
	end
	local gTex = {
		SetColorTexture = function(self, r, g, b, a) self._ct = { r, g, b, a } end,
		SetVertexColor = function(self, r, g, b, a) self._vc = { r, g, b, a } end,
		SetGradient = function(self, dir, minC, maxC)
			lastGrad = { dir = dir, min = { minC.r, minC.g, minC.b, minC.a }, max = { maxC.r, maxC.g, maxC.b, maxC.a } }
		end,
	}
	local okG1 = Theme.SetGradientFill(gTex, "HORIZONTAL", 0.1, 0.2, 0.3, 0.8, 0.4, 0.5, 0.6, 0.9)
	check(okG1 == true and gTex._ct[1] == 1 and gTex._vc[1] == 1
		and lastGrad.dir == "HORIZONTAL" and lastGrad.min[1] == 0.1 and lastGrad.max[1] == 0.4,
		"#20: SetGradientFill supports 8-scalar HORIZONTAL form and resets white base/vertex color")
	local okG2 = Theme.SetGradientFill(gTex, "VERTICAL", { 0.9, 0.8, 0.7, 1.0 }, { 0.1, 0.2, 0.3, 0.5 })
	check(okG2 == true and lastGrad.dir == "VERTICAL" and lastGrad.min[1] == 0.1 and lastGrad.max[1] == 0.9,
		"#20: SetGradientFill supports table VERTICAL form (c1=TOP -> max, c2=BOTTOM -> min)")
	for _ = 1, 6 do
		Theme.SetGradientFill(gTex, "HORIZONTAL", 0.2, 0.3, 0.4, 1, 0.5, 0.6, 0.7, 1)
	end
	check(ccCreated == 2, "#20: SetGradientFill reuses 2 cached CreateColor objects across calls (got " .. tostring(ccCreated) .. ")")
	_G.CreateColor = savedCC

	-- UI-001: OpenDropDown combat keyboard cleanup (PLAYER_REGEN_DISABLED/ENABLED) + owner OnHide dismissal
	do
		local origInCombat = _G.InCombatLockdown
		local inCombatFlag = false
		_G.InCombatLockdown = function() return inCombatFlag end
		local ddOwn1 = CreateFrame("Button", nil, app.panel)
		ddOwn1:SetSize(120, 24)
		ddOwn1:Show()
		Theme.CloseDropDown()
		Theme.OpenDropDown(ddOwn1, { { key = "a", label = "Alpha" }, { key = "b", label = "Beta" } }, "a", function() end)
		local dd1 = Theme.GetDropDownMenu()
		check(dd1 and dd1:IsShown() and dd1.keyboard == true, "UI-001: OpenDropDown opens with keyboard enabled")
		check((dd1._events and dd1._events.PLAYER_REGEN_DISABLED and dd1._events.PLAYER_REGEN_ENABLED)
			or (dd1.IsEventRegistered and dd1:IsEventRegistered("PLAYER_REGEN_DISABLED") and dd1:IsEventRegistered("PLAYER_REGEN_ENABLED")),
			"UI-001: ddMenu registers PLAYER_REGEN_DISABLED and PLAYER_REGEN_ENABLED")
		local onEv = dd1:GetScript("OnEvent")
		check(type(onEv) == "function", "UI-001: ddMenu binds OnEvent handler")
		-- Combat entry disables keyboard immediately before lockdown
		onEv(dd1, "PLAYER_REGEN_DISABLED")
		check(dd1.keyboard == false and dd1.propagate == true, "UI-001: PLAYER_REGEN_DISABLED disables keyboard capture cleanly")
		-- Leaving combat while open re-enables ESC
		onEv(dd1, "PLAYER_REGEN_ENABLED")
		check(dd1.keyboard == true and dd1.propagate == true, "UI-001: PLAYER_REGEN_ENABLED restores ESC while menu stays shown")
		-- Closing in combat defers keyboard disable and flushes on PLAYER_REGEN_ENABLED
		inCombatFlag = true
		dd1:Hide()
		check(dd1._pendingEscDisable == true and dd1.keyboard == true,
			"UI-001: Closing ddMenu in combat records _pendingEscDisable without calling protected EnableKeyboard")
		inCombatFlag = false
		onEv(dd1, "PLAYER_REGEN_ENABLED")
		check(dd1._pendingEscDisable == false and dd1.keyboard == false and dd1.propagate == true,
			"UI-001: PLAYER_REGEN_ENABLED flushes deferred keyboard disable after combat")
		-- Hiding owner dismisses orphaned ddMenu cleanly
		Theme.OpenDropDown(ddOwn1, { { key = "a", label = "Alpha" } }, "a", function() end)
		check(dd1:IsShown(), "UI-001: Re-opened ddMenu for owner OnHide check")
		ddOwn1:Hide()
		check(not dd1:IsShown(), "UI-001: Hiding owner frame dismisses orphaned ddMenu")
		-- IsMouseOverDropDown & _dropDownMenu compatibility alias
		check(Theme._dropDownMenu == dd1, "IsMouseOverDropDown: Theme._dropDownMenu aliases GetDropDownMenu()")
		check(type(Theme.IsMouseOverDropDown) == "function" and Theme.IsMouseOverDropDown() == false,
			"IsMouseOverDropDown: returns false when menu hidden")
		ddOwn1:Show()
		Theme.OpenDropDown(ddOwn1, { { key = "a", label = "Alpha" }, { key = "b", label = "Beta" } }, "a", function() end)
		local origDdO = dd1.IsMouseOver
		local origBgO = dd1._appleBg and dd1._appleBg.IsMouseOver or nil
		local origR2O = dd1.rows[2] and dd1.rows[2].IsMouseOver or nil
		dd1.IsMouseOver = function() return false end
		if dd1._appleBg then dd1._appleBg.IsMouseOver = function() return false end end
		dd1.rows[2].IsMouseOver = function() return false end
		check(Theme.IsMouseOverDropDown() == false, "IsMouseOverDropDown: returns false when neither menu nor rows hovered")
		dd1.IsMouseOver = function() return true end
		check(Theme.IsMouseOverDropDown() == true, "IsMouseOverDropDown: returns true when ddMenu hovered")
		dd1.IsMouseOver = function() return false end
		dd1.rows[2].IsMouseOver = function() return true end
		check(Theme.IsMouseOverDropDown() == true, "IsMouseOverDropDown: returns true when only a shown row is hovered")
		dd1.IsMouseOver = origDdO
		if dd1._appleBg then dd1._appleBg.IsMouseOver = origBgO end
		dd1.rows[2].IsMouseOver = origR2O
		dd1:Hide()
		_G.InCombatLockdown = origInCombat
	end

	-- UI-002: CreateFloatingWindow resizeGrip combatSafeDrag + secret/NaN cursor guards
	do
		local origInCombat = _G.InCombatLockdown
		local origCursor = _G.GetCursorPosition
		local origSecret = _G.issecretvalue
		local inCombatFlag = true
		_G.InCombatLockdown = function() return inCombatFlag end
		local fw = Theme.CreateFloatingWindow("MMTestCombatResizeWin", "Resize Test", 500, 340, {
			resizable = true,
			combatSafeDrag = true,
			minW = 400,
			minH = 260,
		})
		fw:Show()
		local rg = fw.resizeGrip
		check(rg ~= nil, "UI-002: CreateFloatingWindow created resizeGrip")
		_G.GetCursorPosition = function() return 100, 100 end
		rg:GetScript("OnMouseDown")(rg, "LeftButton")
		check(rg._resizing == false and rg:GetScript("OnUpdate") == nil,
			"UI-002: Combat-safe resizeGrip blocks LeftButton drag start during combat")
		rg:GetScript("OnMouseDown")(rg, "RightButton")
		check(fw:GetWidth() == 500 and fw:GetHeight() == 340,
			"UI-002: Combat-safe resizeGrip blocks RightButton reset during combat")
		-- Out of combat with secret/NaN cursor must not throw or start invalid resize
		inCombatFlag = false
		local secCoord = {}
		_G.issecretvalue = function(v) return v == secCoord end
		_G.GetCursorPosition = function() return secCoord, 0 / 0 end
		local okSec = pcall(function() rg:GetScript("OnMouseDown")(rg, "LeftButton") end)
		check(okSec == true and rg._resizing == false,
			"UI-002: resizeGrip ignores secret/NaN GetCursorPosition cleanly")
		fw:Hide()
		_G.InCombatLockdown = origInCombat
		_G.GetCursorPosition = origCursor
		_G.issecretvalue = origSecret
	end

	-- UI-005, UI-006, UI-007: AHChrome SyncSpaceBinding, SyncButtonStateAndPaint, EnsureLibAHTab upgrade & fallback Hub
	if ns.AHChrome then
		local ch = ns.AHChrome
		-- UI-005: Boolean owner true -> false clears stored rec.isActiveFn so fallback never hijacks SPACE
		local origSetBind = _G.SetOverrideBindingClick
		local origClearBind = _G.ClearOverrideBindings
		local boundTarget = nil
		_G.SetOverrideBindingClick = function(_, _, _, btnName) boundTarget = btnName end
		_G.ClearOverrideBindings = function() boundTarget = nil end
		ch.ClearAllSpaceBindings(false)
		ch.SyncSpaceBinding("ui005_bool", "MM_UI005_BtnA", true)
		check(boundTarget == "MM_UI005_BtnA", "UI-005: Boolean true owner binds SPACE")
		ch.SyncSpaceBinding("ui005_bool", "MM_UI005_BtnA", false)
		ch.SyncSpaceBinding("ui005_other", "MM_UI005_BtnB", true)
		check(boundTarget == "MM_UI005_BtnB", "UI-005: Second owner takes SPACE")
		ch.SyncSpaceBinding("ui005_other", "MM_UI005_BtnB", false)
		check(boundTarget == nil, "UI-005: Deactivated boolean owner never hijacks SPACE via fallback")
		ch.ClearAllSpaceBindings(false)
		_G.SetOverrideBindingClick = origSetBind
		_G.ClearOverrideBindings = origClearBind

		-- UI-006: SyncButtonStateAndPaint never drops paints on non-pulse buttons or table-form opt4 on pulse buttons
		local npBtn = Theme.CreateFramedButton(app.panel, 96, 26, "NonPulse", 10, { pulse = false })
		npBtn:SetEnabled(false)
		npBtn._mmCachedEnabled = false
		npBtn._mmLastPaintSig = "old"
		ch.SyncButtonStateAndPaint(npBtn, true, "new_sig", { 0.12, 0.34, 0.56, 0.9 }, { 0.7, 0.8, 0.9, 1 }, { 0.91, 0.82, 0.73, 1 })
		local npR = select(1, npBtn.fs:GetTextColor())
		check(npBtn:IsEnabled() == true and npR and math.abs(npR - 0.91) < 0.01,
			"UI-006: Non-pulse SyncButtonStateAndPaint applies PaintStyle when both enabled & style change")
		local pBtn = Theme.CreateFramedButton(app.panel, 96, 26, "PulseTbl", 10, { pulse = true, useSkinArt = true })
		pBtn:SetEnabled(false)
		pBtn._mmCachedEnabled = false
		pBtn._mmLastPaintSig = "old_p"
		ch.SyncButtonStateAndPaint(pBtn, true, "new_p", { 0.1, 0.2, 0.3, 0.9 }, { 0.4, 0.5, 0.6, 1 }, { 1, 1, 1, 1 }, {
			specAlpha = 0.31,
			skinTexPath = Theme.ASSETS.glass_r8_fill,
			skinTint = { 0.9, 0.8, 0.7, 0.88 },
		})
		check(pBtn._specAlpha and math.abs(pBtn._specAlpha - 0.31) < 0.001 and pBtn._skinTexPath == Theme.ASSETS.glass_r8_fill,
			"UI-006: Pulse SyncButtonStateAndPaint preserves table-form opt4 instead of dropping it")

		-- UI-007: EnsureLibAHTab upgrades rev < 5 while preserving lib.internalState, and fallback Hub uses distinct name
		local origLibStub = _G.LibStub
		local oldTabState = { Tabs = {}, usedIDs = { preexisting = true } }
		local oldLib = { internalState = oldTabState, CreateTab = function() return "old" end }
		local storedRev = 3
		local upgradedRev = nil
		_G.LibStub = setmetatable({
			NewLibrary = function(_, name, rev)
				if name == "LibAHTab-1-0" and rev > storedRev then
					storedRev = rev
					upgradedRev = rev
					return oldLib
				end
				return nil
			end,
		}, {
			__call = function(_, name)
				if name == "LibAHTab-1-0" then return oldLib end
				return nil
			end,
		})
		local upgraded = ch.EnsureLibAHTab()
		check(upgraded == oldLib and upgradedRev == 5 and type(upgraded.RelayoutTabs) == "function"
			and upgraded.internalState == oldTabState and upgraded.internalState.usedIDs.preexisting == true,
			"UI-007: EnsureLibAHTab upgrades older rev to rev 5 with RelayoutTabs while preserving internalState")
		_G.LibStub = origLibStub

		local origAHF = _G.AuctionHouseFrame
		local minimalAH = CreateFrame("Frame", "MMTestMinimalAH", UIParent)
		minimalAH:SetSize(700, 480)
		_G.AuctionHouseFrame = minimalAH
		ch.EnsureHubAttached()
		check(ch.hubTabButton ~= nil and ch.hubTabButton:GetName() == "MerchantMaster_HubFallbackBtn",
			"UI-007: Fallback Hub button uses distinct MerchantMaster_HubFallbackBtn name (no LibAHTab collision)")
		check(ch.hubTabButton.GetPoint and ch.hubTabButton:GetPoint(1) ~= nil,
			"UI-007: Fallback Hub button is anchored cleanly")
		_G.AuctionHouseFrame = origAHF
	end

	-- UI-024: Theme.RegisterWidget hostFrame & widget.frame deferral, UnregisterWidget, NineApple noRegister, composite non-duplication
	do
		Theme.SetSkin("standard", true)
		Theme.SetMode("dark", true)

		-- Explicit hostFrame deferral + OnShow flush + UnregisterWidget
		local hostA = CreateFrame("Frame", nil, app.panel)
		hostA:Hide()
		local tokenA, hitsA = {}, 0
		Theme.RegisterWidget(tokenA, function() hitsA = hitsA + 1 end, hostA)
		Theme.SetMode("light", true)
		check(hitsA == 0 and type(tokenA.dirtyThemeSig) == "string",
			"UI-024: RegisterWidget(token, fn, hostFrame) defers hidden host and marks dirtyThemeSig")
		hostA:Show()
		check(hitsA == 1 and tokenA.dirtyThemeSig == nil,
			"UI-024: Showing hostFrame flushes deferred token callback once and clears dirtyThemeSig")
		check(Theme.UnregisterWidget(tokenA) == true and Theme.UnregisterWidget(tokenA) == false,
			"UI-024: UnregisterWidget returns true once then false")
		Theme.SetMode("dark", true)
		check(hitsA == 1, "UI-024: Unregistered widget never repaints on subsequent theme switches")

		-- Auto-resolving widget.frame on wrapper tables
		local hostB = CreateFrame("Frame", nil, app.panel)
		hostB:Hide()
		local wrapB, hitsB = { frame = hostB }, 0
		Theme.RegisterWidget(wrapB, function() hitsB = hitsB + 1 end)
		Theme.SetMode("light", true)
		check(hitsB == 0 and wrapB.dirtyThemeSig ~= nil,
			"UI-024: RegisterWidget auto-resolves widget.frame for hidden deferral")
		hostB:Show()
		check(hitsB == 1 and wrapB.dirtyThemeSig == nil,
			"UI-024: Showing widget.frame flushes auto-resolved wrapper once")
		Theme.UnregisterWidget(wrapB)

		-- NineApple opts.noRegister = true skips global registration; normal NineApple defers via host frame
		local surfHost = CreateFrame("Frame", nil, app.panel)
		surfHost:Hide()
		local noRegSurf = Theme.NineApple(surfHost, "glass_r10", "cardBg", "border", { noSpecular = true, noRegister = true })
		local regSurf = Theme.NineApple(surfHost, "glass_r10", "cardBg", "border", { noSpecular = true })
		local noRegHits, regHits = 0, 0
		local origNRU, origRU = noRegSurf.UpdateTheme, regSurf.UpdateTheme
		noRegSurf.UpdateTheme = function(self, ...) noRegHits = noRegHits + 1; return origNRU(self, ...) end
		regSurf.UpdateTheme = function(self, ...) regHits = regHits + 1; return origRU(self, ...) end
		Theme.SetMode("dark", true)
		check(noRegHits == 0 and regHits == 0 and regSurf.dirtyThemeSig ~= nil,
			"UI-024: Hidden NineApple defers via host frame and noRegister skips registration")
		surfHost:Show()
		check(regHits == 1 and noRegHits == 0,
			"UI-024: Showing host flushes registered NineApple once while noRegister surface stays unmanaged")
		Theme.UnregisterWidget(regSurf)

		-- Composite widget (CreateSegmentedControl) does not double-repaint inner NineApple surfaces
		local seg2 = Theme.CreateSegmentedControl(app.panel, { { key = "x", label = "X" }, { key = "y", label = "Y" } })
		seg2.frame:Hide()
		local innerTrackHits, innerSkinHits = 0, 0
		local origTrU, origSkU = seg2.track.UpdateTheme, seg2.skinTrack.UpdateTheme
		seg2.track.UpdateTheme = function(self, ...) innerTrackHits = innerTrackHits + 1; return origTrU(self, ...) end
		seg2.skinTrack.UpdateTheme = function(self, ...) innerSkinHits = innerSkinHits + 1; return origSkU(self, ...) end
		Theme.SetSkin("goblin", true)
		check(innerTrackHits == 0 and innerSkinHits == 0 and seg2.dirtyThemeSig ~= nil,
			"UI-024: Hidden CreateSegmentedControl defers and inner NineApple surfaces do not self-repaint")
		seg2.frame:Show()
		check(seg2.dirtyThemeSig == nil and seg2.skinTrack.fill.pieces[1]:IsShown() and innerTrackHits == 0 and innerSkinHits == 0,
			"UI-024: Showing CreateSegmentedControl paints once via parent callback with zero inner NineApple double-repaints")
		Theme.UnregisterWidget(seg2)

		-- CreateWarcraftFrameChrome defers on panel (not chrome.frame) and survives goblin -> standard -> goblin
		local wcPanel = CreateFrame("Frame", nil, app.panel)
		wcPanel:SetSize(420, 260)
		wcPanel:Show()
		Theme.SetSkin("goblin", true)
		local wc = Theme.CreateWarcraftFrameChrome(wcPanel)
		check(wc.frame:IsShown(), "UI-024: CreateWarcraftFrameChrome starts shown on Goblin skin")
		Theme.SetSkin("standard", true)
		check(not wc.frame:IsShown(), "UI-024: Switching to Standard hides chrome.frame")
		Theme.SetSkin("goblin", true)
		check(wc.frame:IsShown(),
			"UI-024: Switching goblin -> standard -> goblin restores chrome.frame because host is panel, not chrome.frame")
		Theme.UnregisterWidget(wc)
	end

	-- UI-026: GameTooltip global lifting scoped to MerchantMaster tooltips & deduplicated per show tick
	do
		Theme.SetSkin("standard", true)
		Theme.SetMode("light", true)
		local tip = _G.GameTooltip
		local origGetOwner = tip.GetOwner
		local origNumLines = tip.NumLines
		local origL1 = _G.GameTooltipTextLeft1
		local tipOwner = nil
		local getTextReads, setTextWrites = 0, 0
		local mockFs = { _text = "" }
		function mockFs:GetText() getTextReads = getTextReads + 1; return self._text end
		function mockFs:SetText(t) setTextWrites = setTextWrites + 1; self._text = t end
		_G.GameTooltipTextLeft1 = mockFs
		tip.GetOwner = function() return tipOwner end
		tip.NumLines = function() return 1 end

		-- 1. Non-MerchantMaster Blizzard/addon owner is left completely untouched
		local foreignOwner = CreateFrame("Frame", "BlizzardBagSlotMock", UIParent)
		tip:Hide()
		tipOwner = foreignOwner
		mockFs._text = "|cff000000Blizzard Black Text|r"
		getTextReads, setTextWrites = 0, 0
		tip:Show()
		check(getTextReads == 0 and setTextWrites == 0 and mockFs._text == "|cff000000Blizzard Black Text|r",
			"UI-026: Global tooltip hook skips non-MerchantMaster Blizzard/addon tooltips completely")

		-- 2. MerchantMaster-owned tooltip hidden -> shown lifts strictly ONCE (not 2x from OnShow + Show)
		local mmOwner = CreateFrame("Button", nil, app.panel)
		tip:Hide()
		tipOwner = mmOwner
		mockFs._text = "|cff00000012|r|cff8a5a00g|r"
		getTextReads, setTextWrites = 0, 0
		tip:Show()
		check(getTextReads == 1 and setTextWrites == 1 and mockFs._text == "|cffffffff12|r|cffffd60ag|r",
			string.format("UI-026: MerchantMaster tooltip Show() lifts strictly once (reads=%d writes=%d)", getTextReads, setTextWrites))

		-- 3. Explicit Theme.LiftTooltip + tip:Show() lifts strictly ONCE (not 3x)
		tip:Hide()
		mockFs._text = "|cff00000099|r|cff8a5a00g|r"
		getTextReads, setTextWrites = 0, 0
		Theme.LiftTooltip(tip)
		tip:Show()
		check(getTextReads == 1 and setTextWrites == 1 and mockFs._text == "|cffffffff99|r|cffffd60ag|r",
			string.format("UI-026: Explicit LiftTooltip + Show() lifts strictly once (reads=%d writes=%d)", getTextReads, setTextWrites))

		-- 4. Already-shown re-Show() still lifts newly written lines once (even without OnShow re-firing)
		mockFs._text = "|cff00000042|r|cff8a5a00g|r"
		getTextReads, setTextWrites = 0, 0
		local savedOnShow = tip._scripts.OnShow
		tip._scripts.OnShow = nil
		tip:Show()
		tip._scripts.OnShow = savedOnShow
		check(getTextReads == 1 and setTextWrites == 1 and mockFs._text == "|cffffffff42|r|cffffd60ag|r",
			string.format("UI-026: Already-shown re-Show() without OnShow still lifts once (reads=%d writes=%d)", getTextReads, setTextWrites))

		tip:Hide()
		tip.GetOwner = origGetOwner
		tip.NumLines = origNumLines
		_G.GameTooltipTextLeft1 = origL1
		Theme.SetMode("dark", true)
		Theme.SetSkin("goblin", true)
	end

	-- UI-027: Floating window warcraftChrome:Layout runs once per OnSizeChanged and 0 extra times in stopResize
	do
		Theme.SetSkin("goblin", true)
		local fw27 = Theme.CreateFloatingWindow("MMTestUI027Chrome", "Chrome Layout Test", 520, 360, {
			warcraftChrome = true,
			resizable = true,
			minW = 320, minH = 240,
		})
		fw27:Show()
		local layoutCalls = 0
		local origLayout = fw27.warcraftChrome.Layout
		fw27.warcraftChrome.Layout = function(self, ...)
			layoutCalls = layoutCalls + 1
			return origLayout(self, ...)
		end
		fw27:SetSize(640, 420)
		fw27:GetScript("OnSizeChanged")(fw27, 640, 420)
		check(layoutCalls == 1,
			"UI-027: Floating window OnSizeChanged executes warcraftChrome:Layout strictly once (got " .. tostring(layoutCalls) .. ")")
		check(#fw27.warcraftChrome.pools.top > 0 and fw27.warcraftChrome.corners.TOPLEFT:IsShown(),
			"UI-027: Hoisted layoutTilePool and placeCorner render rails and corners cleanly")

		-- stopResize does not issue an extra redundant warcraftChrome:Layout call
		local origCur27 = _G.GetCursorPosition
		_G.GetCursorPosition = function() return 300, 300 end
		fw27.resizeGrip:GetScript("OnMouseDown")(fw27.resizeGrip, "LeftButton")
		layoutCalls = 0
		fw27.resizeGrip:GetScript("OnMouseUp")(fw27.resizeGrip, "LeftButton")
		check(layoutCalls == 0,
			"UI-027: stopResize does not trigger redundant warcraftChrome:Layout (got " .. tostring(layoutCalls) .. ")")
		_G.GetCursorPosition = origCur27
		fw27:Hide()
		Theme.UnregisterWidget(fw27._mmModalChromeToken)
		Theme.UnregisterWidget(fw27.warcraftChrome)
	end

	-- UI-028: AHRefresh uses Theme.RegisterWidget(c, ..., panel), skips OnHide Update(), and preserves SkinButton registration
	if ns.AHRefresh then
		Theme.SetSkin("standard", true)
		Theme.SetMode("dark", true)
		local p28 = CreateFrame("Frame", nil, app.panel)
		p28:Show()
		local ctrl28 = ns.AHRefresh.Create(p28, nil)
		local updCalls = 0
		local origUpd = ctrl28.Update
		ctrl28.Update = function(self, ...)
			updCalls = updCalls + 1
			return origUpd(self, ...)
		end
		-- Visible non-silent SetSkin runs c:Update() strictly ONCE (not 2x from OnModeChanged + OnSkinChanged)
		Theme.SetSkin("goblin", false)
		check(updCalls == 1,
			"UI-028: Visible Theme.SetSkin runs AHRefresh Update once, not twice (got " .. tostring(updCalls) .. ")")
		-- Verify SkinButton's own plate callback on ctrl28.button survived (was not clobbered by AHRefresh)
		check(ctrl28.button._mmPlate and ctrl28.button._mmPlate.isCustom == true,
			"UI-028: AHRefresh RegisterWidget(c, ..., panel) preserves button SkinButton theme callback")
		-- Silent ApplySavedSettings / FlushPendingRepaint updates AHRefresh
		updCalls = 0
		Theme.ApplySavedSettings("light", "t5_ruled", "standard", true)
		check(Theme.HasPendingRepaint() == true and updCalls == 0,
			"UI-028: Deferred ApplySavedSettings queues pending repaint")
		Theme.FlushPendingRepaint()
		check(updCalls == 1,
			"UI-028: Silent FlushPendingRepaint updates visible AHRefresh once (got " .. tostring(updCalls) .. ")")
		-- Panel OnHide runs 0 c:Update() calls
		updCalls = 0
		p28:Hide()
		check(updCalls == 0,
			"UI-028: Panel OnHide skips full AHRefresh c:Update() query (got " .. tostring(updCalls) .. ")")
		-- Hidden theme switch defers Update (0 calls) and OnShow runs Update strictly ONCE (not twice)
		Theme.SetSkin("orc", false)
		check(updCalls == 0 and ctrl28.dirtyThemeSig ~= nil,
			"UI-028: Hidden AHRefresh defers theme repaint (0 Update calls)")
		p28:Show()
		check(updCalls == 1 and ctrl28.dirtyThemeSig == nil,
			"UI-028: Showing hidden dirty AHRefresh panel runs Update strictly once (got " .. tostring(updCalls) .. ")")
		p28:Hide()
		Theme.UnregisterWidget(ctrl28)
		Theme.UnregisterWidget(ctrl28.button)
		Theme.SetMode("dark", true)
		Theme.SetSkin("goblin", true)
	end

	-- UI-045, UI-046, UI-047, UI-048: Currency custom patterns, FormatNumber, shared formatters, FindEstimatedAltLot
	do
		local function fmtCustom(copper, pattern, signed, hideLead)
			return Theme.FormatCurrency(copper, {
				signed = signed,
				styleOverride = {
					colorMode = "market",
					unitStyle = "text",
					formatMode = "custom",
					customPattern = pattern,
					hideLeadingZeros = hideLead == true,
				},
			})
		end

		Theme.SetSkin("standard", true)
		Theme.SetMode("dark", true)
		local darkPal = Theme.GetActivePalette()

		-- UI-045(a): "0g 00c" keeps unrounded gold and full remainder copper (absVal % 10000)
		check(strip(fmtCustom(16050, "0g 00c", false, false)) == "1g 6050c",
			"UI-045: '0g 00c' formats 1g 60s 50c as '1g 6050c', got " .. strip(fmtCustom(16050, "0g 00c", false, false)))
		check(strip(fmtCustom(16050, "0g 00c", false, true)) == "1g 6050c",
			"UI-045: '0g 00c' hideLead=true formats 16050 as '1g 6050c'")
		check(strip(fmtCustom(10005, "0g 00c", false, false)) == "1g 05c",
			"UI-045: '0g 00c' pads sub-10c remainder to '1g 05c'")
		check(strip(fmtCustom(6050, "0g 00c", false, false)) == "0g 6050c",
			"UI-045: '0g 00c' formats 60s 50c as '0g 6050c'")
		check(strip(fmtCustom(6050, "0g 00c", false, true)) == "6050c",
			"UI-045: '0g 00c' hideLead=true formats 60s 50c as '6050c'")

		-- UI-045(b): "00s" rounds +50c into silver and never emits signed "-0s"/"-00s"/"+0s"
		local neg75Raw = fmtCustom(-75, "00s", true, false)
		local pos75Raw = fmtCustom(75, "00s", true, false)
		local neg49Raw = fmtCustom(-49, "00s", true, false)
		local pos49Raw = fmtCustom(49, "00s", true, true)
		check(strip(neg75Raw) == "-01s" and neg75Raw:lower():find("|cff" .. darkPal.hexRed, 1, true) ~= nil,
			"UI-045: '00s' rounds -75c to red '-01s', got " .. tostring(neg75Raw))
		check(strip(fmtCustom(-75, "00s", true, true)) == "-1s",
			"UI-045: '00s' hideLead=true rounds -75c to '-1s'")
		check(strip(pos75Raw) == "+01s" and pos75Raw:lower():find("|cff" .. darkPal.hexPositive, 1, true) ~= nil,
			"UI-045: '00s' rounds +75c to green '+01s', got " .. tostring(pos75Raw))
		check(strip(neg49Raw) == "00s" and neg49Raw:lower():find("|cff" .. darkPal.hexRed, 1, true) == nil,
			"UI-045: '00s' rounds -49c to neutral '00s' without red/minus, got " .. tostring(neg49Raw))
		check(strip(pos49Raw) == "0s" and pos49Raw:lower():find("|cff" .. darkPal.hexPositive, 1, true) == nil,
			"UI-045: '00s' hideLead=true rounds +49c to neutral '0s' without green/plus, got " .. tostring(pos49Raw))
		check(strip(fmtCustom(150, "00s", false, false)) == "02s",
			"UI-045: '00s' rounds 1s 50c up to '02s'")
		check(strip(fmtCustom(10050, "00s", false, false)) == "101s",
			"UI-045: '00s' rounds 1g 0s 50c up to '101s'")

		-- UI-045(c): formatGoldStr zero-pads before inserting thousands commas
		check(strip(fmtCustom(25640000, "00,000g", false, false)) == "02,564g",
			"UI-045: '00,000g' zero-pads >=1000g before commas -> '02,564g', got " .. strip(fmtCustom(25640000, "00,000g", false, false)))
		check(strip(fmtCustom(25640000, "000,000g", false, false)) == "002,564g",
			"UI-045: '000,000g' formats 2564g as '002,564g'")
		check(strip(fmtCustom(50000, "0,000g", false, false)) == "0,005g",
			"UI-045: '0,000g' formats 5g as '0,005g'")
		check(strip(fmtCustom(25640000, "0,000g", false, false)) == "2,564g",
			"UI-045: '0,000g' keeps 2564g as '2,564g'")
		check(strip(fmtCustom(25640000, "00000g", false, false)) == "02564g",
			"UI-045: '00000g' without commas formats 2564g as '02564g'")

		-- UI-046: Theme.FormatNumber negative rounding, -0.00 suppression, non-finite/huge decimals & secret guard
		check(Theme.FormatNumber(-5) == "-5", "UI-046: FormatNumber(-5) == '-5', got " .. tostring(Theme.FormatNumber(-5)))
		check(Theme.FormatNumber(-1000) == "-1,000", "UI-046: FormatNumber(-1000) == '-1,000', got " .. tostring(Theme.FormatNumber(-1000)))
		check(Theme.FormatNumber(-0.3) == "0", "UI-046: FormatNumber(-0.3) == '0', got " .. tostring(Theme.FormatNumber(-0.3)))
		check(Theme.FormatNumber(-0.5) == "-1", "UI-046: FormatNumber(-0.5) == '-1', got " .. tostring(Theme.FormatNumber(-0.5)))
		check(Theme.FormatNumber(0.5) == "1", "UI-046: FormatNumber(0.5) == '1'")
		check(Theme.FormatNumber(-0.001, 2) == "0.00", "UI-046: FormatNumber(-0.001, 2) suppresses '-0.00', got " .. tostring(Theme.FormatNumber(-0.001, 2)))
		check(Theme.FormatNumber(-1234.567, 2) == "-1,234.57", "UI-046: FormatNumber(-1234.567, 2) == '-1,234.57'")
		check(Theme.FormatNumber(12.3, math.huge) == "12", "UI-046: FormatNumber handles math.huge decimals without throwing")
		check(Theme.FormatNumber(12.3, 0 / 0) == "12", "UI-046: FormatNumber handles NaN decimals without throwing")
		check(Theme.FormatNumber(12.3, -3) == "12", "UI-046: FormatNumber clamps negative decimals to 0")
		check(Theme.FormatNumber(1.5, 99) == "1.500000000000", "UI-046: FormatNumber clamps decimals to 12")
		local savedSec46 = _G.issecretvalue
		local secTok46 = {}
		_G.issecretvalue = function(v) return v == secTok46 end
		check(Theme.FormatNumber(secTok46) == "0", "UI-046: FormatNumber guards secret values")

		-- UI-047(a): Theme.FormatSalesPerDay secret/non-number/NaN/Inf guards + 999.95 -> 1.0k threshold
		local nilDash = Theme.FormatSalesPerDay(nil)
		check(Theme.FormatSalesPerDay(secTok46) == nilDash, "UI-047: FormatSalesPerDay guards secret values")
		check(Theme.FormatSalesPerDay("abc") == nilDash, "UI-047: FormatSalesPerDay guards non-number strings")
		check(Theme.FormatSalesPerDay(0 / 0) == nilDash, "UI-047: FormatSalesPerDay guards NaN")
		check(Theme.FormatSalesPerDay(math.huge) == nilDash and Theme.FormatSalesPerDay(-math.huge) == nilDash,
			"UI-047: FormatSalesPerDay guards +/-math.huge")
		check(strip(Theme.FormatSalesPerDay(999.94)) == "999.9", "UI-047: FormatSalesPerDay(999.94) == '999.9'")
		check(strip(Theme.FormatSalesPerDay(999.95)) == "1.0k",
			"UI-047: FormatSalesPerDay(999.95) enters %.1fk as '1.0k', got " .. strip(Theme.FormatSalesPerDay(999.95)))
		check(strip(Theme.FormatSalesPerDay(999.99)) == "1.0k", "UI-047: FormatSalesPerDay(999.99) == '1.0k'")

		-- UI-047(a) Sales/Day v2 tooltip: <0.1 for 0 < v < 0.05 and <1h for obsH == 0 / < 1
		local savedDisp47 = ns.GetSalesDisplayInfo
		ns.GetSalesDisplayInfo = function()
			return {
				itemID = 88001, sourceKey = "snapshot", salesPerDay = 0.02, marketDailySold = 0.02,
				scopeLabel = "AH Snapshots (Est.)", confidenceLabel = "Day 1",
				windowTag = "<1h tracked", shortWindowTag = "<1h",
				itemObsHours = 0, snapRaw7d = 1, denomHours = 24, estSold = 0.02,
			}
		end
		local function flattenSalesLines(lines)
			local buf = {}
			for i = 1, #lines do
				local ln = lines[i]
				buf[#buf + 1] = (ln.kind == "double") and (ln.left .. " | " .. ln.right) or (ln.text or "")
			end
			return table.concat(buf, "\n")
		end
		local cmpLow = flattenSalesLines(Theme.BuildSalesPerDayLines(88001, { mode = "compact" }))
		local detLow = flattenSalesLines(Theme.BuildSalesPerDayLines(88001, { mode = "detailed" }))
		check(cmpLow:find("<0.1/d (Last 24h - <1h)", 1, true) ~= nil and cmpLow:find("7d avg", 1, true) == nil,
			"UI-047: Sales/Day v2 compact emits '<0.1' and '<1h' for sales=0.02, obsH=0:\n" .. cmpLow)
		check(detLow:find("Est. Sales / Day | <0.1 / day", 1, true) ~= nil
			and detLow:find("Window | Last 24h (<1h collected)", 1, true) ~= nil
			and detLow:find("Removed from AH (<1h) | 1", 1, true) ~= nil
			and detLow:find("0.0-day avg", 1, true) == nil,
			"UI-047: Sales/Day v2 detailed emits '<0.1' and '<1h' without '0.0-day avg':\n" .. detLow)

		-- Row fallback with nil GetSalesDisplayInfo & rowWinH == 0 must not emit "(Day 1 - 7d avg)"
		ns.GetSalesDisplayInfo = nil
		local fbCmp = flattenSalesLines(Theme.BuildSalesPerDayLines(88002, { mode = "compact", row = { salesPerDay = 0.03 } }))
		local fbDet = flattenSalesLines(Theme.BuildSalesPerDayLines(88002, { mode = "detailed", row = { salesPerDay = 0.03 } }))
		check(fbCmp:find("<0.1/d (Last 24h - <1h)", 1, true) ~= nil and fbCmp:find("7d avg", 1, true) == nil,
			"UI-047: Row fallback with obsH=0 avoids '(Day 1 - 7d avg)':\n" .. fbCmp)
		check(fbDet:find("Window | Last 24h (<1h collected)", 1, true) ~= nil and fbDet:find("0.0-day avg", 1, true) == nil,
			"UI-047: Row fallback detailed with obsH=0 emits '<1h collected':\n" .. fbDet)
		ns.GetSalesDisplayInfo = savedDisp47

		-- UI-047(b): Theme.FormatGold and formatMoneyInternal suppress sign after rounding to 0
		check(Theme.FormatGold(-0.3, { plain = true }) == "0c",
			"UI-047: FormatGold(-0.3) suppresses '-0c', got " .. tostring(Theme.FormatGold(-0.3, { plain = true })))
		check(Theme.FormatGold(0.3, { plain = true, signed = true }) == "0c",
			"UI-047: FormatGold(0.3, signed) suppresses '+0c', got " .. tostring(Theme.FormatGold(0.3, { plain = true, signed = true })))
		local fgNegZero = Theme.FormatGold(-0.3, { signed = true })
		check(strip(fgNegZero) == "0c" and fgNegZero:lower():find("|cff" .. darkPal.hexRed, 1, true) == nil,
			"UI-047: FormatGold(-0.3) uses neutral text ink, got " .. tostring(fgNegZero))
		check(Theme.FormatGold(secTok46, { plain = true }) == Theme.FormatGold(nil, { plain = true }),
			"UI-047: FormatGold guards secret values")

		local fmNegZero = Theme.FormatMoneyText(-0.3, true)
		local fmPosZero = Theme.FormatMoneyText(0.3, true)
		check(strip(fmNegZero) == "0c" and fmNegZero:lower():find("|cff" .. darkPal.hexRed, 1, true) == nil,
			"UI-047: formatMoneyInternal(-0.3, true) emits neutral '0c', got " .. tostring(fmNegZero))
		check(strip(fmPosZero) == "0c" and fmPosZero:lower():find("|cff" .. darkPal.hexPositive, 1, true) == nil,
			"UI-047: formatMoneyInternal(0.3, true) emits neutral '0c', got " .. tostring(fmPosZero))

		-- UI-047(c): AHChrome.FormatCoinMoney uppercase |CFF strip, readable(copper), and fallback zero-sign suppression
		if ns.AHChrome then
			local ch = ns.AHChrome
			local upHexOut = ch.FormatCoinMoney(12345, "|CFFff453a", false)
			check(upHexOut:find("|cff|CFF", 1, true) == nil and upHexOut:lower():find("|cffff453a", 1, true) ~= nil,
				"UI-047: FormatCoinMoney strips uppercase |CFF cleanly, got " .. tostring(upHexOut))
			local secCoin = ch.FormatCoinMoney(secTok46, "|CFFff453a", true)
			check(strip(secCoin) == "-", "UI-047: FormatCoinMoney guards secret copper via readable()")

			-- Test fallback path when Theme.FormatCurrency is temporarily nil
			local origFmtCur = Theme.FormatCurrency
			Theme.FormatCurrency = nil
			local fbNegZero = ch.FormatCoinMoney(-0.3, nil, true)
			local fbPosZero = ch.FormatCoinMoney(0.3, nil, true)
			local fbUpHex = ch.FormatCoinMoney(12345, "|CFFff453a", false)
			local fbNan = ch.FormatCoinMoney(0 / 0, nil, false)
			Theme.FormatCurrency = origFmtCur
			local fbNegZeroClean = strip(fbNegZero):gsub("|T[^|]+|t", "")
			local fbPosZeroClean = strip(fbPosZero):gsub("|T[^|]+|t", "")
			check(fbNegZeroClean == "0" and fbPosZeroClean == "0",
				string.format("UI-047: FormatCoinMoney fallback suppresses '-0c'/'+0c' sign after rounding (got '%s', '%s')", fbNegZeroClean, fbPosZeroClean))
			check(fbUpHex:find("|cff|CFF", 1, true) == nil and fbUpHex:find("|cffff453a", 1, true) ~= nil,
				"UI-047: FormatCoinMoney fallback normalizes uppercase |CFF to valid |cff")
			check(strip(fbNan) == "-", "UI-047: FormatCoinMoney fallback guards NaN")

			-- UI-048: AHChrome.FindEstimatedAltLot 6th arg expectedOwners & 3-value return
			local origLedger = _G.MerchantMasterLedgerDB
			local now48 = 1700000000
			_G.MerchantMasterLedgerDB = {
				lots = {
					["Normal-Horde-Forever-AltAlpha"] = {
						[88480] = { { itemID = 88480, postedAt = now48 - 600, qty = 5, unit = 1000 } },
						[88481] = {
							{ itemID = 88481, postedAt = now48 - 600, qty = 10, unit = 1000 },
							{ itemID = 88481, postedAt = now48 - 300, qty = 15, unit = 1000 },
						},
					},
					["Normal-Horde-Forever-AltBeta"] = {
						[88482] = { { itemID = 88482, postedAt = now48 - 600, qty = 15, unit = 1000 } },
					},
					["Normal-Horde-Forever-AltGamma"] = {
						[88482] = { { itemID = 88482, postedAt = now48 - 600, qty = 10, unit = 1000 } },
					},
				},
			}
			local altSet48 = { currentCharKey = "Normal-Horde-Forever-Main", currentEcon = "Normal-Horde", currentFullLower = "main", currentPlayerLower = "main" }

			-- Truncated multi-seller tier (totalOwners=5, nonSelfQty=500, 1 alt has qty=5) -> nil!
			local n1 = ch.FindEstimatedAltLot(88480, 1000, 500, altSet48, now48, 5)
			check(n1 == nil, "UI-048: Truncated multi-seller tier (5 owners, 500 qty, 1 alt with 5) returns nil")
			-- Single-seller tier (expectedOwners=1) matches single alt and returns (name, qty, count)
			local d1, q1, c1 = ch.FindEstimatedAltLot(88480, 1000, 5, altSet48, now48, 1)
			check(d1 == "AltAlpha" and q1 == 5 and c1 == 1,
				string.format("UI-048: Single-seller tier returns (AltAlpha, 5, 1), got (%s, %s, %s)", tostring(d1), tostring(q1), tostring(c1)))
			-- Legacy 5-arg caller (expectedOwners == nil) stays backwards-compatible
			local dLeg, qLeg, cLeg = ch.FindEstimatedAltLot(88480, 1000, 500, altSet48, now48)
			check(dLeg == "AltAlpha" and qLeg == 5 and cLeg == 1,
				"UI-048: Legacy 5-arg call preserves permissive match and returns (display, qty, count)")
			-- One alt with 2 lots totaling 25 on expectedOwners=2, tierQty=25 -> nil (matchedAltCount=1 < 2!)
			local nDup = ch.FindEstimatedAltLot(88481, 1000, 25, altSet48, now48, 2)
			check(nDup == nil, "UI-048: Single alt with 2 lots cannot satisfy expectedOwners=2")
			-- Two distinct alts covering both owner count (2>=2) AND tierQty (15+10=25>=25) -> match!
			local d2, q2, c2 = ch.FindEstimatedAltLot(88482, 1000, 25, altSet48, now48, 2)
			check(d2 == "AltBeta" and q2 == 25 and c2 == 2,
				string.format("UI-048: Two alts covering 2 owners & 25 qty return (AltBeta, 25, 2), got (%s, %s, %s)", tostring(d2), tostring(q2), tostring(c2)))
			-- Two distinct alts covering owner count (2>=2) but short on tierQty (25 < 30) -> nil!
			local nShort = ch.FindEstimatedAltLot(88482, 1000, 30, altSet48, now48, 2)
			check(nShort == nil, "UI-048: Two alts with qty 25 < tierQty 30 on expectedOwners=2 returns nil")
			-- Secret inputs return nil cleanly
			check(ch.FindEstimatedAltLot(secTok46, 1000, 5, altSet48, now48, 1) == nil,
				"UI-048: FindEstimatedAltLot guards secret inputs cleanly")
			_G.MerchantMasterLedgerDB = origLedger
		end

		_G.issecretvalue = savedSec46
		Theme.SetSkin("goblin", true)
	end
end

	-- UI-093: translateHex matches uppercase |cFF / |CFF color escapes in Light mode
	do
		Theme.SetSkin("standard", true)
		Theme.SetMode("light", true)
		local upper1 = Theme.ThemeText("|cFFffffffWhite|r")
		local upper2 = Theme.ThemeText("|CFFffffffWhite2|r")
		local lower1 = Theme.ThemeText("|cffffffffWhite3|r")
		check(upper1 ~= "|cFFffffffWhite|r" and upper1:find("|cff", 1, true) ~= nil,
			"UI-093: ThemeText translates uppercase |cFFffffff in Light mode, got: " .. tostring(upper1))
		check(upper2 ~= "|CFFffffffWhite2|r" and upper2:find("|cff", 1, true) ~= nil,
			"UI-093: ThemeText translates uppercase |CFFffffff in Light mode, got: " .. tostring(upper2))
		check(upper1:sub(1, 10) == lower1:sub(1, 10),
			"UI-093: Uppercase |cFFffffff maps to identical Light-mode ink as lowercase |cffffffff")
		Theme.SetMode("dark", true)
		Theme.SetSkin("goblin", true)
	end

	-- UI-095: SkinCheckButton preserveLabelColor + Disable/Enable, StyleEditBox inside clearBtn + OnTextChanged,
	--         CreateKpiCard _rawTitle + arg9 + no double syncInlineLayout, CreateSubTabBar live geometry, CreateFramedButton circle_fill
	do
		-- (1) SkinCheckButton
		local cb95 = CreateFrame("CheckButton", nil, app.panel)
		cb95:SetSize(20, 20)
		cb95.label = cb95:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		cb95.label:SetTextColor(0.22, 0.44, 0.66, 1)
		local cbEnabled = true
		function cb95:IsEnabled() return cbEnabled end
		function cb95:Disable() cbEnabled = false end
		function cb95:Enable() cbEnabled = true end
		Theme.SkinCheckButton(cb95, { preserveLabelColor = true })
		local lr, lg, lb = cb95.label:GetTextColor()
		check(math.abs(lr - 0.22) < 0.01 and math.abs(lg - 0.44) < 0.01 and math.abs(lb - 0.66) < 0.01,
			"UI-095: SkinCheckButton preserveLabelColor keeps custom label color")
		cb95:Disable()
		check(math.abs((cb95:GetAlpha() or 1) - 0.45) < 0.01,
			"UI-095: SkinCheckButton wrapped Disable() repaints disabled alpha")
		cb95:Enable()
		check(math.abs((cb95:GetAlpha() or 0) - 1.0) < 0.01,
			"UI-095: SkinCheckButton wrapped Enable() restores enabled alpha")

		-- (2) StyleEditBox withClear inside box + OnTextChanged
		local eb95 = CreateFrame("EditBox", nil, app.panel)
		eb95:SetSize(160, 24)
		eb95:SetText("")
		Theme.StyleEditBox(eb95, { withClear = true })
		local clr95 = eb95._mmClearBtn
		check(clr95 ~= nil and clr95:GetParent() == eb95 and not clr95:IsShown(),
			"UI-095: StyleEditBox withClear parents _mmClearBtn inside box and hides when empty")
		local cpt, crel, crpt, cx = clr95:GetPoint(1)
		check(cpt == "RIGHT" and crel == eb95 and crpt == "RIGHT" and cx == -3,
			"UI-095: StyleEditBox _mmClearBtn anchors RIGHT -3 inside box")
		eb95:SetText("copper")
		if eb95:GetScript("OnTextChanged") then eb95:GetScript("OnTextChanged")(eb95) end
		check(clr95:IsShown(), "UI-095: StyleEditBox OnTextChanged shows _mmClearBtn when non-empty")
		clr95:Click("LeftButton")
		check(eb95:GetText() == "" and not clr95:IsShown(),
			"UI-095: Clicking _mmClearBtn clears text and hides button")

		-- (3) CreateKpiCard _rawTitle restore + arg9 + single syncInlineLayout
		Theme.SetSkin("goblin", true)
		local kpi95 = Theme.CreateKpiCard(app.panel, { width = 220, height = 104 })
		kpi95:SetData("Total Profit", "120g", "24h", nil, nil, "gold", "+5%", "warning")
		check(kpi95.titleFs:GetText() == "TOTAL PROFIT" and kpi95._rawTitle == "Total Profit",
			"UI-095: CreateKpiCard stores _rawTitle and uppercases on Warcraft skin")
		check(kpi95._tagText == "+5%" and kpi95._tagVariant == "warning",
			"UI-095: CreateKpiCard colon SetData preserves arg9 tagVariant ('warning')")
		Theme.SetSkin("standard", true)
		check(kpi95.titleFs:GetText() == "Total Profit" and kpi95._skinTitle == nil,
			"UI-095: CreateKpiCard restores original mixed-case _rawTitle on Warcraft -> Standard switch")

		-- (4) CreateSubTabBar live geometry via getButtonGeom
		local bar95 = Theme.CreateSubTabBar(app.panel, {
			{ key = "a", label = "Alpha", width = 80 },
			{ key = "b", label = "Beta", width = 80 },
		}, function() end)
		bar95:SetActiveKey("a")
		bar95.buttons.b:ClearAllPoints()
		bar95.buttons.b:SetWidth(52)
		bar95.buttons.b:SetPoint("LEFT", bar95, "LEFT", 60, 0)
		bar95:SetActiveKey("b")
		Theme.StepAnimations(0.065)
		local _, _, _, midX = bar95.thumb:GetPoint(1)
		local midW = bar95.thumb:GetWidth()
		check(midX and midX < 60 and midW and midW < 80 and midW > 52,
			"UI-095: CreateSubTabBar tweens thumb toward live re-anchored button geometry (midX=" .. tostring(midX) .. ", midW=" .. tostring(midW) .. ")")
		Theme.StepAnimations(0.20)

		-- (5) CreateFramedButton withDot uses circle_fill
		local dotBtn95 = Theme.CreateFramedButton(app.panel, 100, 26, "Status", 10, { withDot = true })
		check(dotBtn95.dot ~= nil and dotBtn95.dot:GetTexture() == Theme.ASSETS.circle_fill,
			"UI-095: CreateFramedButton withDot uses Theme.ASSETS.circle_fill")
	end

	-- UI-097: AHChrome Hub semantic palette + ctaBtn hover preservation
	if ns.AHChrome then
		local ch = ns.AHChrome
		Theme.SetSkin("standard", true)
		Theme.SetMode("dark", true)
		local origAHF97 = _G.AuctionHouseFrame
		local mockAH97 = CreateFrame("Frame", "MMTestHub97AH", UIParent)
		mockAH97:SetSize(784, 486)
		_G.AuctionHouseFrame = mockAH97
		ch.EnsureHubAttached()
		if ch.hubFrame then ch.hubFrame:Show() end
		if ch.hubFrame and ch.hubFrame.bgPlate and ch.hubFrame.bgPlate.fill and ch.hubFrame.bgPlate.fill.pieces then
			local p0 = ch.hubFrame.bgPlate.fill.pieces[1]
			local vc = p0 and p0._vertexColor
			local palD = Theme.GetActivePalette()
			check(vc and math.abs(vc[1] - palD.winBg[1]) < 0.02 and math.abs(vc[2] - palD.winBg[2]) < 0.02,
				"UI-097: AHChrome Hub bgPlate resolves pal.winBg on Standard Dark instead of hardcoded Goblin green")
		end
		if ch.hubMenu and ch.hubMenu.GetChildren then
			local cards = {}
			for _, child in ipairs({ ch.hubMenu:GetChildren() }) do
				if child.ctaBtn and child.plate then cards[#cards + 1] = child end
			end
			if #cards >= 1 then
				local c0 = cards[1]
				c0.mouseOver = true
				c0:GetScript("OnEnter")(c0)
				check(c0._hovered == true, "UI-097: Hub card OnEnter sets _hovered=true")
				c0.mouseOver = false
				c0.ctaBtn.mouseOver = true
				c0:GetScript("OnLeave")(c0)
				check(c0._hovered == true, "UI-097: Moving cursor from hub card onto child ctaBtn preserves _hovered=true")
				c0.ctaBtn.mouseOver = false
				c0.ctaBtn:GetScript("OnLeave")(c0.ctaBtn)
				check(c0._hovered == false, "UI-097: Leaving ctaBtn clears hub card _hovered=false")
			end
		end
		if ch.hubFrame then ch.hubFrame:Hide() end
		_G.AuctionHouseFrame = origAHF97
		Theme.SetSkin("goblin", true)
	end

	-- UI-098: DecorateMainWindow outerShadow hides when panel._mmMinimized == true and restores on un-minimize
	do
		local os98 = app.ui and app.ui.winChrome and app.ui.winChrome.outerShadow
		local ring98 = app.panel and app.panel._mmWindowFrameRing
		if os98 and ring98 and os98.pieces and os98.pieces[1] then
			local prevMin = app.panel._mmMinimized
			app.panel._mmMinimized = true
			ring98:SyncShown()
			check(not os98.pieces[1]:IsShown(), "UI-098: WindowFrame.SyncShown hides outerShadow when panel._mmMinimized is true")
			app.panel._mmMinimized = false
			ring98:SyncShown()
			check(os98.pieces[1]:IsShown(), "UI-098: WindowFrame.SyncShown restores outerShadow when panel._mmMinimized is false")
			app.panel._mmMinimized = prevMin
		end
	end

-- Final zero-idle invariant check
Theme.StepAnimations(1.0)
local finalTicker = Theme.GetAnimationTicker()
check(Theme.GetActiveTweenCount() == 0 and (not finalTicker or finalTicker:GetScript("OnUpdate") == nil),
	"Zero active tweens and detached OnUpdate at suite exit")

print(string.format("UI Theme polish suite: %d assertions passed, 0 failures", count))
