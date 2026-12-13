-- MerchantMaster UI_Console.lua
-- Unified Console & Admin Monitor page:
--   1. Overview            (RAM, SavedVariables, Live AH scans, Health, optional Snapshot cards)
--   2. Database            (WoW SavedVariables schema inspector + optional SQLite companion tables)
--   3. Perf & Debug        (Zero-overhead opt-in runtime profiler & privacy-safe Debug Bundle)
--   4. MerchantMasterSync  (Apple-style Sync Status, Install & Advanced CLI)
--   5. Settings            (Database Price Information, /mm options, Leveling filter & tooltips)
--   6. Mail                (Saved mail recipients, mailbox quick-pick buttons & safety net)
--   7. Tooltip Setup       (Item tooltip sections, price format, modifier & live example preview)
--   8. Addon UI            (Theme/skin, table style & price format switcher with live preview)
--   9. Sounds              (Master mute, race/theme voices, gender & live soundboard)
--  10. Data & Maintenance  (Two-click cache/ledger cleanup with hover tooltips, CSV export, slash help)
-- Pure ASCII only (BAD_GLYPHS=0).

local ADDON, ns = ...
ns = ns or {}

if ns.UIConsole then
	return
end

local UI = {}
ns.UIConsole = UI

local floor, max, min = math.floor, math.max, math.min
local format, tostring, tonumber, type, pairs, ipairs = string.format, tostring, tonumber, type, pairs, ipairs

local function fmtEstBytes(CE, bytes, truncated)
	return (truncated and "~" or "") .. CE.FormatBytes(bytes or 0)
end

local SUB_TABS = {
	console_overview = true,
	console_database = true,
	console_perf = true,
	console_setup2 = true,
	console_settings = true,
	console_mail = true,
	console_tooltips = true,
	console_ui = true,
	console_currency = true,
	console_sounds = true,
	console_data = true,
}

local SYSTEM_TABS = {
	console_overview = true,
	console_database = true,
	console_perf = true,
	console_data = true,
}

local FALLBACK_PALETTES = {
	dark = {
		mode = "dark",
		winBg = { 0.110, 0.110, 0.118, 0.99 },
		sidebarBg = { 0.125, 0.133, 0.160, 0.97 },
		toolbarBg = { 0.149, 0.149, 0.165, 0.95 },
		cardBg = { 0.173, 0.173, 0.180, 1.0 },
		cardAltBg = { 0.204, 0.204, 0.220, 1.0 },
		cardHover = { 0.224, 0.224, 0.239, 1.0 },
		navActiveBg = { 1.0, 1.0, 1.0, 0.13 },
		border = { 1.0, 1.0, 1.0, 0.12 },
		text = { 1, 1, 1, 1 },
		textSecondary = { 0.922, 0.922, 0.961, 0.62 },
		textMuted = { 0.682, 0.682, 0.698, 1.0 },
		textOnAccent = { 0, 0, 0, 1 },
		accentBlue = { 0, 0.569, 1.0, 1.0 },
		textBlue = { 0.361, 0.722, 1.0, 1.0 },
		accentGreen = { 0.188, 0.820, 0.345, 1.0 },
		accentOrange = { 1.0, 0.573, 0.188, 1.0 },
		accentRed = { 1.0, 0.380, 0.396, 1.0 },
		gold = { 1.0, 0.839, 0.039, 1.0 },
		separator = { 0.329, 0.329, 0.345, 0.6 },
		hexText = "ffffff",
		hexSecondary = "ebebf5",
		hexMuted = "98989d",
		hexGreen = "30d158",
		hexBlue = "5ac8fa",
		hexWarning = "ff9230",
		hexDanger = "ff4245",
		hexGold = "ffd60a",
		hexSilver = "c7c7cc",
		hexCopper = "e08a5e",
	},
	light = {
		mode = "light",
		winBg = { 0.949, 0.949, 0.969, 0.99 },
		sidebarBg = { 0.935, 0.938, 0.956, 0.97 },
		toolbarBg = { 0.949, 0.949, 0.969, 0.96 },
		cardBg = { 1, 1, 1, 1 },
		cardAltBg = { 0.949, 0.949, 0.969, 1 },
		cardHover = { 0.898, 0.898, 0.918, 1 },
		navActiveBg = { 0, 0, 0, 0.10 },
		border = { 0, 0, 0, 0.10 },
		text = { 0, 0, 0, 1 },
		textSecondary = { 0.235, 0.235, 0.263, 0.76 },
		textMuted = { 0.369, 0.384, 0.416, 1.0 },
		textOnAccent = { 0, 0, 0, 1 },
		accentBlue = { 0, 0.533, 1.0, 1.0 },
		textBlue = { 0, 0.384, 0.8, 1 },
		accentGreen = { 0, 0.478, 0.169, 1 },
		accentOrange = { 0.702, 0.290, 0, 1 },
		accentRed = { 0.722, 0.078, 0.102, 1 },
		gold = { 0.541, 0.353, 0.0, 1.0 },
		separator = { 0.235, 0.235, 0.263, 0.29 },
		hexText = "000000",
		hexSecondary = "3c3c43",
		hexMuted = "5e626a",
		hexGreen = "007a2b",
		hexBlue = "0062cc",
		hexWarning = "9e4b00",
		hexDanger = "b8141a",
		hexGold = "8a5a00",
		hexSilver = "5a606d",
		hexCopper = "9c4616",
	},
}

local state = {
	parent = nil,
	root = nil,
	built = false,
	themeHooked = false,
	activeSubTab = "console_overview",
	dirty = true,

	subTabBar = nil,
	systemSubBar = nil,
	perfPill = nil,
	refreshBtn = nil,

	overviewView = nil,
	databaseView = nil,
	perfView = nil,
	setupV2View = nil,
	settingsView = nil,
	mailView = nil,
	tooltipsView = nil,
	uiView = nil,
	currencyView = nil,
	soundsView = nil,
	dataView = nil,

	styledCards = {},
	themedText = {},
	themedSeparators = {},
	themedAccents = {},

	dbScrollOffset = 0,
	dbSelectedId = nil,
	dbItems = {},

	bundleOpts = {
		includeSettings = true,
		includeDatabase = true,
		includePerf = true,
		includeLogs = true,
		redactNames = true,
	},
	uiPreview = {
		skin = nil,
		mode = nil,
		tableStyle = nil,
		priceMode = nil,
		minimizedStyle = nil,
	},
	currencySection = "global",
	currencyCategory = "Global",
	currencyPreview = {
		colorMode = nil,
		unitStyle = nil,
		formatMode = nil,
		customPattern = nil,
		hideLeadingZeros = nil,
	},
	pruneDays = 30,
	armedAction = nil,
	actionStatus = "Ready.",
	actionStatusVariant = "muted",
	exportCsvText = "",

	tooltipSampleKey = "green_lens",

	settingsControls = {},
	mailControls = {},
	tooltipControls = {},
	uiControls = {},
	currencyControls = {},
	soundControls = {},
}

---------------------------------------------------------------------------------------------------
-- Defensive & Theme Helpers
---------------------------------------------------------------------------------------------------

local function getCE()
	return type(ns.ConsoleEngine) == "table" and ns.ConsoleEngine or nil
end

local function hasSnapshotExt()
	local CE = getCE()
	if CE and type(CE.HasSnapshotExtension) == "function" and CE.HasSnapshotExtension() then
		return true
	end
	return (ns.app and ns.app.snapshotExtension ~= nil) and true or false
end

local function hasSnapshotsAny()
	if hasSnapshotExt() then return true end
	if type(ns.HasSnapshots) == "function" and ns.HasSnapshots() then
		return true
	end
	return false
end

local function isSyncInSync()
	if type(ns.HasRawSnapshots) == "function" and ns.HasRawSnapshots() == true then
		return true
	end
	if ns.snapshotCleared == true then
		return false
	end
	if hasSnapshotExt() then return true end
	return false
end

local function isTSMToolInstalled()
	local api = rawget(_G, "TSM_API")
	if type(api) == "table" and type(api.GetCustomPriceValue) == "function" then
		return true
	end
	if type(ns.IsTSMAddonLoaded) == "function" and ns.IsTSMAddonLoaded() == true then
		return true
	end
	return false
end

local function hasMapPinsExt()
	local CE = getCE()
	if CE and type(CE.HasMapPinsExtension) == "function" and CE.HasMapPinsExtension() then
		return true
	end
	return (ns.app and ns.app.mapPinsProvider ~= nil) and true or false
end

local function getTheme()
	return type(ns.Theme) == "table" and ns.Theme or nil
end

local function getPal()
	local T = getTheme()
	local mode = (T and type(T.GetMode) == "function" and T.GetMode()) or "dark"
	if mode ~= "light" then mode = "dark" end
	local pal = (T and type(T.GetActivePalette) == "function" and T.GetActivePalette())
		or (T and T.PALETTES and T.PALETTES[mode])
		or FALLBACK_PALETTES[mode]
	return pal, mode
end

local function setFsColor(fs, col)
	if not fs or type(col) ~= "table" then return end
	if type(fs.SetTextColor) == "function" then
		fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1)
	end
end

local function applyFont(fs, size, weight)
	if not fs then return end
	local T = getTheme()
	if T and type(T.ApplyFont) == "function" then
		T.ApplyFont(fs, size or 12, weight or "regular", "")
	elseif type(fs.SetFont) == "function" then
		fs:SetFont("Fonts\\ARIALN.TTF", size or 12, "")
	end
	if type(fs.SetShadowOffset) == "function" then fs:SetShadowOffset(0, 0) end
	if type(fs.SetShadowColor) == "function" then fs:SetShadowColor(0, 0, 0, 0) end
end

local function createSurfaceCard(parent, kind, fillKey)
	local f = CreateFrame("Frame", nil, parent)
	local T = getTheme()
	local card
	if T and type(T.NineApple) == "function" then
		card = T.NineApple(f, kind or "glass_r12", fillKey or "cardBg", false, { noSpecular = true })
	end
	local bgFallback = not card and f:CreateTexture(nil, "BACKGROUND") or nil
	if bgFallback then bgFallback:SetAllPoints(f) end
	local entry = {
		frame = f,
		card = card,
		bgFallback = bgFallback,
		fillKey = fillKey or "cardBg",
	}
	state.styledCards[#state.styledCards + 1] = entry
	return f, entry
end

local function paintSurfaceCard(entry, pal)
	if not entry then return end
	if entry.card and type(entry.card.UpdateTheme) == "function" then
		entry.card:UpdateTheme()
	elseif entry.bgFallback and entry.bgFallback.SetColorTexture then
		local col = pal[entry.fillKey] or pal.cardBg
		entry.bgFallback:SetColorTexture(col[1], col[2], col[3], col[4] or 1)
	end
end

local function registerThemedFs(fs, colorKey)
	state.themedText[#state.themedText + 1] = { fs = fs, key = colorKey or "text" }
	setFsColor(fs, getPal()[colorKey or "text"] or getPal().text)
	return fs
end

local function createSeparator(parent)
	local tex = parent:CreateTexture(nil, "ARTWORK")
	tex:SetHeight(1)
	local sep = getPal().separator or { 0.4, 0.4, 0.4, 0.4 }
	if tex.SetColorTexture then
		tex:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)
	end
	state.themedSeparators[#state.themedSeparators + 1] = tex
	return tex
end

local function makeFs(parent, size, weight, colorKey, justifyH)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	applyFont(fs, size or 11, weight or "regular")
	if fs.SetJustifyH then fs:SetJustifyH(justifyH or "LEFT") end
	registerThemedFs(fs, colorKey or "text")
	return fs
end

function state.attachMicro(btn)
	if not btn or btn._consoleMicroFeedback then return btn end
	btn._consoleMicroFeedback = true
	local T = getTheme()
	if T and type(T.AttachTactileMicroUX) == "function" then
		if not btn._mmPressFeedbackAttached then
			T.AttachTactileMicroUX(btn, { addHover = true, hoverLayer = "HIGHLIGHT", hoverAlpha = 0.06 })
		end
	elseif T and type(T.AttachButtonPressFeedback) == "function" then
		T.AttachButtonPressFeedback(btn)
	end
	return btn
end

local function createCardTopAccent(card, colorKey, alpha)
	if not (card and card.CreateTexture) then return nil end
	local bar = card:CreateTexture(nil, "ARTWORK", nil, 2)
	bar:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -1)
	bar:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -1)
	bar:SetHeight(2)
	local entry = { tex = bar, key = colorKey or "accentBlue", alpha = alpha or 0.85 }
	local pal = getPal()
	local col = pal[entry.key] or pal.accentBlue
	bar:SetColorTexture(col[1], col[2], col[3], entry.alpha)
	state.themedAccents[#state.themedAccents + 1] = entry
	return bar, entry
end

local function createButton(parent, label, w, h, opts)
	local T = getTheme()
	local b
	if T and type(T.CreatePlateButton) == "function" then
		b = T.CreatePlateButton(parent, label, w, h, opts)
	else
		b = CreateFrame("Button", nil, parent)
		b:SetSize(w or 100, h or 24)
		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("CENTER", 0, 0)
		fs:SetText(label or "")
		b.fs = fs
		function b:SetVariant() end
		function b:SetActive() end
	end
	return state.attachMicro(b)
end

local function setButtonLabel(btn, text)
	if not btn then return end
	if btn.fs and type(btn.fs.SetText) == "function" then
		btn.fs:SetText(text or "")
	elseif type(btn.SetText) == "function" then
		btn:SetText(text or "")
	end
end

local function createCheck(parent, label, size, onClick, skinOpts)
	local cb = CreateFrame("CheckButton", nil, parent)
	cb:SetSize(20, 20)
	local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	lbl:SetPoint("LEFT", cb, "RIGHT", 6, 0)
	lbl:SetText(label or "")
	lbl:SetJustifyH("LEFT")
	if lbl.SetWordWrap then lbl:SetWordWrap(false) end
	applyFont(lbl, size or 11, "regular")
	cb.label = lbl
	if type(skinOpts) == "table" and skinOpts.preserveLabelColor then
		cb._mmCustomLabelColor = true
	end
	local T = getTheme()
	if T and type(T.SkinCheckButton) == "function" then
		T.SkinCheckButton(cb, skinOpts)
	else
		registerThemedFs(lbl, "text")
	end
	if onClick then
		cb:SetScript("OnClick", function(self)
			local checked = self.GetChecked and (self:GetChecked() == true) or false
			onClick(self, checked)
		end)
	end
	return cb
end

local function createSingleLineBox(parent, w, h, onChanged)
	local box = CreateFrame("EditBox", nil, parent)
	box:SetSize(w or 180, h or 22)
	if box.SetAutoFocus then box:SetAutoFocus(false) end
	local T = getTheme()
	if T and type(T.StyleEditBox) == "function" then
		T.StyleEditBox(box, { pill = false, border = true, fontSize = 11, leftInset = 6, rightInset = 6 })
	else
		applyFont(box, 11, "regular")
		registerThemedFs(box, "text")
	end
	if box.SetScript then
		box:SetScript("OnEscapePressed", function(self)
			if self.ClearFocus then self:ClearFocus() end
		end)
		box:SetScript("OnEnterPressed", function(self)
			if self.ClearFocus then self:ClearFocus() end
			if onChanged then onChanged(self) end
		end)
		box:SetScript("OnTextChanged", function(self, isUser)
			if isUser and onChanged then onChanged(self) end
		end)
	end
	return box
end

local MAX_MULTILINE_BYTES = 200 * 1024
local MAX_MULTILINE_HEIGHT = 12000

local function countNewlinesFast(txt)
	if type(txt) ~= "string" or txt == "" then return 0 end
	local n = 0
	local pos = 1
	local find = string.find
	while true do
		local hit = find(txt, "\n", pos, true)
		if not hit then break end
		n = n + 1
		pos = hit + 1
	end
	return n
end

local function splitTextIntoChunks(rawText, maxBytes)
	local s = tostring(rawText or "")
	local limit = max(1024, floor(tonumber(maxBytes) or MAX_MULTILINE_BYTES))
	local len = #s
	if len <= limit then
		return { s }
	end
	local chunks = {}
	local pos = 1
	local find = string.find
	local sub = string.sub
	while pos <= len do
		local remaining = len - pos + 1
		if remaining <= limit then
			chunks[#chunks + 1] = sub(s, pos, len)
			break
		end
		local endPos = pos + limit - 1
		local cutAt = nil
		local p = max(pos, endPos - 8192)
		while p <= endPos do
			local nl = find(s, "\n", p, true)
			if not nl or nl > endPos then break end
			cutAt = nl
			p = nl + 1
		end
		if cutAt and cutAt >= pos then
			chunks[#chunks + 1] = sub(s, pos, cutAt)
			pos = cutAt + 1
		else
			chunks[#chunks + 1] = sub(s, pos, endPos)
			pos = endPos + 1
		end
	end
	return chunks
end

local function createMultiLineArea(parent, opts)
	opts = type(opts) == "table" and opts or {}
	local isReadOnly = (opts.readOnly == true)
	local maxBytes = max(1024, floor(tonumber(opts.maxBytes) or MAX_MULTILINE_BYTES))

	local card = createSurfaceCard(parent, "glass_r8", "cardAltBg")
	local scroll = CreateFrame("ScrollFrame", nil, card)
	scroll:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -6)
	scroll:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -16, 6)

	local boxParent = (scroll.SetScrollChild ~= nil) and scroll or card
	local box = CreateFrame("EditBox", nil, boxParent)
	if box.SetMultiLine then box:SetMultiLine(true) end
	if box.SetAutoFocus then box:SetAutoFocus(false) end
	if box.SetJustifyH then box:SetJustifyH("LEFT") end
	applyFont(box, 11, "regular")
	registerThemedFs(box, "text")

	if scroll.SetScrollChild then
		box:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0)
		box:SetWidth(420)
		box:SetHeight(600)
		scroll:SetScrollChild(box)
		scroll:SetScript("OnSizeChanged", function(self, w)
			if w and w > 40 and box.SetWidth then
				box:SetWidth(floor(w - 6))
			end
		end)
		scroll:SetScript("OnMouseDown", function()
			if box.SetFocus then box:SetFocus() end
		end)
	else
		box:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -6)
		box:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -16, 6)
	end

	local sb = CreateFrame("Slider", nil, card)
	sb:SetWidth(6)
	sb:SetPoint("TOPRIGHT", card, "TOPRIGHT", -4, -6)
	sb:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -4, 6)
	if sb.SetOrientation then sb:SetOrientation("VERTICAL") end
	if sb.SetMinMaxValues then sb:SetMinMaxValues(0, 0) end
	if sb.SetValueStep then sb:SetValueStep(18) end
	if sb.SetValue then sb:SetValue(0) end
	local thumb = sb:CreateTexture(nil, "ARTWORK")
	thumb:SetSize(4, 28)
	thumb:SetColorTexture(1, 1, 1, 0.30)
	if sb.SetThumbTexture then sb:SetThumbTexture(thumb) end
	local T = getTheme()
	if T and type(T.SlimScrollBar) == "function" then
		T.SlimScrollBar(sb)
	end
	if sb.SetScript and scroll.SetVerticalScroll then
		sb:SetScript("OnValueChanged", function(_, val)
			if scroll.SetVerticalScroll then scroll:SetVerticalScroll(val or 0) end
		end)
	end
	if card.EnableMouseWheel then card:EnableMouseWheel(true) end
	card:SetScript("OnMouseWheel", function(_, delta)
		if scroll.GetVerticalScrollRange and scroll.SetVerticalScroll and scroll.GetVerticalScroll then
			local rng = scroll:GetVerticalScrollRange() or 0
			local cur = scroll:GetVerticalScroll() or 0
			local nextV = max(0, min(rng, cur - delta * 36))
			scroll:SetVerticalScroll(nextV)
			if sb.SetMinMaxValues then sb:SetMinMaxValues(0, rng) end
			if sb.SetValue then sb:SetValue(nextV) end
		end
	end)

	local area = {
		card = card,
		box = box,
		scroll = scroll,
		sb = sb,
		readOnly = isReadOnly,
		maxBytes = maxBytes,
		fullText = "",
		displayText = "",
		chunks = { "" },
		chunkIndex = 1,
		wasTruncated = false,
		_settingProgrammatic = false,
		_heightCalcCount = 0,
	}

	local function applyLayoutHeight(txt)
		area._heightCalcCount = area._heightCalcCount + 1
		local lineCount = 1 + countNewlinesFast(txt)
		local needH = min(MAX_MULTILINE_HEIGHT, max(180, lineCount * 14 + 24))
		if box.SetHeight then box:SetHeight(needH) end
		if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
		if scroll.GetVerticalScrollRange and sb.SetMinMaxValues then
			local rng = scroll:GetVerticalScrollRange() or 0
			sb:SetMinMaxValues(0, rng)
		end
	end

	function area.getChunkCount()
		return #(area.chunks or {})
	end

	function area.getChunkIndex()
		return area.chunkIndex or 1
	end

	function area.setChunk(idx)
		local list = area.chunks or { "" }
		local n = #list
		if n < 1 then
			list = { "" }
			n = 1
		end
		local clamped = max(1, min(n, floor(tonumber(idx) or 1)))
		area.chunkIndex = clamped
		local chunk = list[clamped] or ""
		local display = chunk
		if n > 1 then
			local CE = getCE()
			local fmtBytes = (CE and CE.FormatBytes) or function(v) return tostring(v) .. " B" end
			display = format("-- [Chunk %d/%d | %s of %s total -- exceeds 200 KB WoW EditBox cap] --\n%s",
				clamped, n, fmtBytes(#chunk), fmtBytes(#(area.fullText or "")), chunk)
		end
		area.displayText = display
		area._settingProgrammatic = true
		if box.SetText then box:SetText(display) end
		area._settingProgrammatic = false
		applyLayoutHeight(display)
		if scroll.SetVerticalScroll then scroll:SetVerticalScroll(0) end
		if sb.SetValue then sb:SetValue(0) end
		return display
	end

	function area.setContent(rawText)
		local s = tostring(rawText or "")
		area.fullText = s
		area.chunks = splitTextIntoChunks(s, area.maxBytes)
		area.wasTruncated = (#area.chunks > 1)
		return area.setChunk(1)
	end

	box:SetScript("OnEscapePressed", function(self)
		if self.ClearFocus then self:ClearFocus() end
	end)
	box:SetScript("OnTextChanged", function(self, isUser)
		if area._settingProgrammatic then
			return
		end
		if area.readOnly then
			if isUser then
				area._settingProgrammatic = true
				if self.SetText then self:SetText(area.displayText or "") end
				area._settingProgrammatic = false
				return
			end
			local cur = (self.GetText and self:GetText()) or ""
			if cur ~= area.displayText then
				area.fullText = cur
				area.displayText = cur
				area.chunks = { cur }
				area.chunkIndex = 1
				area.wasTruncated = false
				applyLayoutHeight(cur)
			end
			return
		end
		local cur = (self.GetText and self:GetText()) or ""
		area.displayText = cur
		applyLayoutHeight(cur)
	end)

	box._consoleArea = area
	return card, box, scroll, sb, area
end

local function selectAllInBox(box)
	if not box then return end
	if box.SetFocus then box:SetFocus() end
	if box.HighlightText then box:HighlightText() end
end

local function setStatusMsg(msg, variant)
	state.actionStatus = tostring(msg or "")
	state.actionStatusVariant = variant or "muted"
	local fs = state.dataView and state.dataView.actionStatusFs
	if fs then
		local pal = getPal()
		local hk = (state.actionStatusVariant == "danger") and "hexDanger"
			or ((state.actionStatusVariant == "warning") and "hexWarning"
			or ((state.actionStatusVariant == "green") and "hexGreen"
			or ((state.actionStatusVariant == "blue") and "hexBlue" or "hexSecondary")))
		fs:SetText(ns.Theme.WrapPalColor(hk, state.actionStatus, pal))
	end
end

local function attachTooltip(widget, title, lines, anchor)
	if not widget or type(widget.SetScript) ~= "function" then return end
	local onEnter = function(self)
		local gt = _G.GameTooltip
		if not gt then return end
		local tTitle = type(title) == "function" and title() or title
		local tLines = type(lines) == "function" and lines() or lines
		gt:SetOwner(self, anchor or "ANCHOR_RIGHT")
		gt:AddLine(tTitle or "", 1, 0.82, 0)
		for _, ln in ipairs(tLines or {}) do
			if type(ln) == "table" then
				gt:AddLine(ln[1] or "", ln[2] or 0.9, ln[3] or 0.9, ln[4] or 0.92, true)
			else
				gt:AddLine(tostring(ln or ""), 0.9, 0.92, 0.96, true)
			end
		end
		gt:Show()
	end
	local onLeave = function()
		if _G.GameTooltip_Hide then
			_G.GameTooltip_Hide()
		elseif _G.GameTooltip and _G.GameTooltip.Hide then
			_G.GameTooltip:Hide()
		end
	end
	if widget.HookScript then
		widget:HookScript("OnEnter", onEnter)
		widget:HookScript("OnLeave", onLeave)
	else
		widget:SetScript("OnEnter", onEnter)
		widget:SetScript("OnLeave", onLeave)
	end
end

---------------------------------------------------------------------------------------------------
-- Sub-View 1: Overview (console_overview)
---------------------------------------------------------------------------------------------------

local function buildOverviewView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -62)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local ov = {
		frame = frame,
		kpis = {},
		svRows = {},
	}

	local kpiBar = CreateFrame("Frame", nil, frame)
	kpiBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	kpiBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	kpiBar:SetHeight(104)
	ov.kpiBar = kpiBar

	local T = getTheme()
	local kpiSpecs = {
		{
			title = "Addon Memory (RAM)",
			icon = "bars",
			tipTitle = "Addon Memory (RAM)",
			tipLines = function()
				if hasSnapshotExt() then
					return {
						"Live Lua memory currently held in WoW RAM across MerchantMaster and loaded companions.",
						"Click Refresh to sample updated memory usage.",
					}
				end
				return {
					"Live Lua memory currently held in WoW RAM by MerchantMaster.",
					"Click Refresh to sample updated memory usage.",
				}
			end,
		},
		{
			title = "Snapshot Storage (Disk)",
			icon = "doc",
			tipTitle = "Snapshot Storage (Disk) vs Export Cap",
			tipLines = function()
				return {
					"Top number: total storage used on disk by the local snapshot SQLite database, WAL/SHM journal, sync log, and AddOn Lua export.",
					"Bottom Lua Export: size of the companion snapshot export loaded into WoW RAM vs its safety cap.",
				}
			end,
		},
		{
			title = "Live AH Scans",
			icon = "refresh",
			tipTitle = function()
				return hasSnapshotExt() and "AH Refreshes (Blizzard API / Manual)" or "In-Game Live AH Scans"
			end,
			tipLines = function()
				if hasSnapshotExt() then
					return {
						"API Runs: background polls by the snapshot companion (304 = Blizzard AH unchanged since last poll).",
						"Manual: full, partial, quick-refresh, single-item, and deep-lot AH scans run in-game on this account.",
					}
				end
				return {
					"Tracks full, partial, quick-refresh, single-item, and deep-lot Auction House scans run in-game on this account.",
					"Run two full AH scans spaced 15+ minutes apart to build local velocity estimates.",
				}
			end,
		},
		{
			title = "Health & Profiler",
			icon = "shield",
			tipTitle = "Addon Health & Runtime Profiler",
			tipLines = function()
				if hasSnapshotExt() then
					return {
						"Shows combined Snapshot Runner + Analytics Ledger errors and whether the opt-in runtime profiler is enabled.",
						"Console stays static during crafts and bag changes -- click Refresh to sample live numbers.",
					}
				end
				return {
					"Shows Analytics Ledger capture errors and whether the opt-in runtime profiler is enabled.",
					"Console stays static during crafts and bag changes -- click Refresh to sample live numbers.",
				}
			end,
		},
	}
	for i, spec in ipairs(kpiSpecs) do
		local c
		if T and type(T.CreateKpiCard) == "function" then
			c = T.CreateKpiCard(kpiBar, {
				height = 104,
				icon = spec.icon,
				uppercase = false,
				title = spec.title,
				value = "--",
				sub = "--",
			})
			c.frame:SetParent(kpiBar)
			if c.valueFs then applyFont(c.valueFs, 20, "semibold") end
			if c.subFs then applyFont(c.subFs, 11, "regular") end
		else
			local f = createSurfaceCard(kpiBar, "glass_r16", "cardBg")
			f:SetHeight(104)
			c = { frame = f }
			function c:SetData() end
		end
		if c.frame then
			if c.frame.EnableMouse then c.frame:EnableMouse(true) end
			attachTooltip(c.frame, spec.tipTitle, spec.tipLines, "ANCHOR_BOTTOM")
		end
		ov.kpis[i] = c
	end

	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -114)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(500)
	if leftCard.SetClipsChildren then leftCard:SetClipsChildren(true) end
	ov.leftCard = leftCard

	local leftTitle = makeFs(leftCard, 13, "semibold", "text")
	leftTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -12)
	leftTitle:SetText("SavedVariables & Static Catalog")

	local leftTotalFs = makeFs(leftCard, 11, "semibold", "textBlue", "RIGHT")
	leftTotalFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -13)
	leftTotalFs:SetText("--")
	ov.leftTotalFs = leftTotalFs

	local leftSep = createSeparator(leftCard)
	leftSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, -34)
	leftSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -34)

	for i = 1, 14 do
		local r = CreateFrame("Frame", nil, leftCard)
		r:SetHeight(19)
		r:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -(40 + (i - 1) * 19))
		r:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -(40 + (i - 1) * 19))
		local nameFs = makeFs(r, 11, "regular", "text")
		nameFs:SetPoint("LEFT", r, "LEFT", 0, 0)
		nameFs:SetPoint("RIGHT", r, "RIGHT", -150, 0)
		if nameFs.SetWordWrap then nameFs:SetWordWrap(false) end
		local countFs = makeFs(r, 11, "regular", "textSecondary", "RIGHT")
		countFs:SetPoint("RIGHT", r, "RIGHT", -76, 0)
		countFs:SetWidth(70)
		local sizeFs = makeFs(r, 11, "semibold", "text", "RIGHT")
		sizeFs:SetPoint("RIGHT", r, "RIGHT", 0, 0)
		sizeFs:SetWidth(70)
		ov.svRows[i] = { frame = r, nameFs = nameFs, countFs = countFs, sizeFs = sizeFs }
	end

	local catSep = createSeparator(leftCard)
	catSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, -312)
	catSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -312)
	ov.catSep = catSep

	local catHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	catHdr:SetPoint("TOPLEFT", catSep, "BOTTOMLEFT", 2, -6)
	catHdr:SetText("Static Addon Catalog")
	ov.catHdr = catHdr

	local catBody = makeFs(leftCard, 11, "regular", "text")
	catBody:SetPoint("TOPLEFT", catHdr, "BOTTOMLEFT", 0, -4)
	catBody:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -334)
	if catBody.SetWordWrap then catBody:SetWordWrap(true) end
	ov.catBody = catBody

	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	if rightCard.SetClipsChildren then rightCard:SetClipsChildren(true) end
	ov.rightCard = rightCard

	local rightTitle = makeFs(rightCard, 13, "semibold", "text")
	rightTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -12)
	rightTitle:SetText("In-Game Live AH Scans & Economy State")
	ov.rightTitle = rightTitle

	local rightSep = createSeparator(rightCard)
	rightSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -34)
	rightSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -34)

	local snapDetailFs = makeFs(rightCard, 11, "regular", "text")
	snapDetailFs:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -44)
	snapDetailFs:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -44)
	if snapDetailFs.SetJustifyV then snapDetailFs:SetJustifyV("TOP") end
	if snapDetailFs.SetWordWrap then snapDetailFs:SetWordWrap(true) end
	ov.snapDetailFs = snapDetailFs

	local midSep = createSeparator(rightCard)
	midSep:SetPoint("TOPLEFT", snapDetailFs, "BOTTOMLEFT", -2, -10)
	midSep:SetPoint("TOPRIGHT", snapDetailFs, "BOTTOMRIGHT", 2, -10)
	ov.midSep = midSep

	local manTitle = makeFs(rightCard, 13, "semibold", "text")
	manTitle:SetPoint("TOPLEFT", midSep, "BOTTOMLEFT", 2, -8)
	manTitle:SetText("In-Game Manual Scans & Economy State")
	ov.manTitle = manTitle

	local manDetailFs = makeFs(rightCard, 11, "regular", "text")
	manDetailFs:SetPoint("TOPLEFT", manTitle, "BOTTOMLEFT", 0, -6)
	manDetailFs:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)
	if manDetailFs.SetJustifyV then manDetailFs:SetJustifyV("TOP") end
	if manDetailFs.SetWordWrap then manDetailFs:SetWordWrap(true) end
	ov.manDetailFs = manDetailFs

	local function layoutLeftFooter()
		local totalItems = tonumber(ov._svCount) or 0
		local lcH = (leftCard.GetHeight and leftCard:GetHeight()) or 0
		local maxVis = #ov.svRows
		if lcH > 120 then
			maxVis = max(1, min(#ov.svRows, floor((lcH - 40 - 66) / 19)))
		end
		local shown = 0
		for i = 1, #ov.svRows do
			local row = ov.svRows[i]
			if i <= totalItems and i <= maxVis then
				row.frame:Show()
				shown = i
			else
				row.frame:Hide()
			end
		end
		local sepY = -(40 + shown * 19 + 6)
		catSep:ClearAllPoints()
		catSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, sepY)
		catSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, sepY)
		catHdr:ClearAllPoints()
		catHdr:SetPoint("TOPLEFT", catSep, "BOTTOMLEFT", 2, -6)
		catBody:ClearAllPoints()
		catBody:SetPoint("TOPLEFT", catHdr, "BOTTOMLEFT", 0, -4)
		catBody:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, sepY - 22)
	end
	ov.layoutLeftFooter = layoutLeftFooter

	function ov.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		local gap = 10
		local showSnap = hasSnapshotExt()
		local visibleKpis = {}
		for i, c in ipairs(ov.kpis) do
			if c and c.frame then
				if i == 2 and not showSnap then
					c.frame:Hide()
				else
					c.frame:Show()
					visibleKpis[#visibleKpis + 1] = c
				end
			end
		end
		local count = max(1, #visibleKpis)
		local kw = max(140, floor((w - gap * (count - 1)) / count))
		for idx, c in ipairs(visibleKpis) do
			c.frame:ClearAllPoints()
			c.frame:SetPoint("TOPLEFT", kpiBar, "TOPLEFT", (idx - 1) * (kw + gap), 0)
			c.frame:SetWidth(kw)
		end
		leftCard:SetWidth(max(340, floor((w - gap) * 0.50)))
		layoutLeftFooter()

		ov.midSep:ClearAllPoints()
		ov.manTitle:ClearAllPoints()
		ov.manDetailFs:ClearAllPoints()
		if showSnap then
			ov.rightTitle:SetText("Snapshot Sync & Manual AH Refreshes")
			ov.snapDetailFs:Show()
			ov.midSep:SetPoint("TOPLEFT", ov.snapDetailFs, "BOTTOMLEFT", -2, -10)
			ov.midSep:SetPoint("TOPRIGHT", ov.snapDetailFs, "BOTTOMRIGHT", 2, -10)
			ov.midSep:Show()
			ov.manTitle:SetPoint("TOPLEFT", ov.midSep, "BOTTOMLEFT", 2, -8)
			ov.manTitle:Show()
			ov.manDetailFs:SetPoint("TOPLEFT", ov.manTitle, "BOTTOMLEFT", 0, -6)
			ov.manDetailFs:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)
		else
			ov.rightTitle:SetText("In-Game Live AH Scans & Economy State")
			ov.snapDetailFs:Hide()
			ov.midSep:Hide()
			ov.manTitle:Hide()
			ov.manDetailFs:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -44)
			ov.manDetailFs:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)
		end
	end

	function ov.refresh(reason)
		local CE = getCE()
		if not CE then return end
		local showSnap = hasSnapshotExt()
		local showMapPins = hasMapPinsExt()
		local isManual = (reason == "manual_btn")
		local storage = CE.CollectStorageSnapshot(isManual and { useCache = false, force = true } or { useCache = true })
		local ref = CE.GetRefreshSummary()
		local perf = CE.GetPerfSnapshot()
		local sys = showSnap and storage.sysMeta or nil

		ov.layout()

		-- KPI 1: RAM
		local ramParts = { "Core " .. CE.FormatBytes((storage.ram.merchantMasterKB or 0) * 1024) }
		if showSnap or (storage.ram.snapshotsKB or 0) > 0 then
			ramParts[#ramParts + 1] = "Snap " .. CE.FormatBytes((storage.ram.snapshotsKB or 0) * 1024)
		end
		if showMapPins or (storage.ram.mapPinsKB or 0) > 0 then
			ramParts[#ramParts + 1] = "Pins " .. CE.FormatBytes((storage.ram.mapPinsKB or 0) * 1024)
		end
		ov.kpis[1]:SetData({
			title = "Addon Memory (RAM)",
			value = format("%.1f MB", (storage.ram.totalKB or 0) / 1024),
			sub = table.concat(ramParts, " | "),
		})

		-- KPI 2: Disk & Snapshots (only visible when snapshot companion registered)
		if showSnap then
			local ds = storage.diskSummary or {}
			if sys then
				ov.kpis[2]:SetData({
					title = "Snapshot Storage (Disk)",
					value = CE.FormatBytes(ds.snapshotDiskTotalBytes or 0),
					sub = format("Lua Export: %s / %s%s",
						CE.FormatBytes(ds.exportBytes or 0),
						CE.FormatBytes(ds.exportCapBytes or 0),
						ds.truncated and " (TRUNC)" or ""),
				})
			else
				ov.kpis[2]:SetData({
					title = "Snapshot Storage (Disk)",
					value = "--",
					sub = "SYSTEM export pending (run Setup/Export)",
				})
			end
		end

		-- KPI 3: AH Refreshes
		local totalManual = (ref.manualFullScans or 0) + (ref.manualPartialScans or 0)
			+ (ref.manualQuickRefreshes or 0) + (ref.manualSingleRefreshes or 0) + (ref.manualDeepLotScans or 0)
		if showSnap then
			local apiRuns = sys and (sys.totalRuns or 0) or 0
			local api304 = sys and (sys.log304 or 0) or 0
			ov.kpis[3]:SetData({
				title = "AH Refreshes (API / Manual)",
				value = format("%s / %s", CE.FormatInt(apiRuns), CE.FormatInt(totalManual)),
				sub = format("304: %d | Full: %d | Partial: %d | Quick: %d | Single: %d | Deep: %d",
					api304, ref.manualFullScans or 0, ref.manualPartialScans or 0,
					ref.manualQuickRefreshes or 0, ref.manualSingleRefreshes or 0, ref.manualDeepLotScans or 0),
			})
		else
			ov.kpis[3]:SetData({
				title = "Live AH Scans",
				value = CE.FormatInt(totalManual),
				sub = format("Full: %d | Partial: %d | Quick: %d | Single: %d | Deep: %d",
					ref.manualFullScans or 0, ref.manualPartialScans or 0,
					ref.manualQuickRefreshes or 0, ref.manualSingleRefreshes or 0, ref.manualDeepLotScans or 0),
			})
		end

		-- KPI 4: Health & Profiler
		local errTotal = (showSnap and sys) and ((sys.errRuns or 0) + (sys.logErrors or 0)) or 0
		local ldb = type(_G.MerchantMasterLedgerDB) == "table" and _G.MerchantMasterLedgerDB or nil
		local statsErr = ldb and type(ldb.stats) == "table" and type(ldb.stats.errors) == "table" and ldb.stats.errors or nil
		local txErr = 0
		if statsErr then
			for _, v in pairs(statsErr) do txErr = txErr + (tonumber(v) or 0) end
		end
		local totalErr = errTotal + txErr
		local warnings = (CE.GetWarnings and CE.GetWarnings()) or {}
		local warnCnt = #warnings
		local healthVal = totalErr > 0 and format("%d Errs", totalErr)
			or (warnCnt > 0 and format("%d Warn%s", warnCnt, warnCnt == 1 and "" or "s") or "Healthy")
		local healthSub
		if showSnap then
			healthSub = warnCnt > 0
				and format("SnapErr: %d | LedgerErr: %d | Warn: %d", errTotal, txErr, warnCnt)
				or format("SnapErr: %d | LedgerErr: %d", errTotal, txErr)
		else
			healthSub = warnCnt > 0
				and format("LedgerErr: %d | Warn: %d", txErr, warnCnt)
				or format("LedgerErr: %d", txErr)
		end
		ov.kpis[4]:SetData({
			title = "Health & Profiler",
			value = healthVal,
			tag = perf.enabled and "Prof ON" or "Prof OFF",
			tagVariant = perf.enabled and "orange" or "neutral",
			sub = healthSub,
		})

		-- SavedVariables breakdown rows
		ov.leftTotalFs:SetText("Est Total: " .. fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated))
		local svCount = 0
		for i = 1, #ov.svRows do
			local row = ov.svRows[i]
			local item = storage.savedTables[i]
			if item then
				svCount = i
				row.nameFs:SetText(format("%s (%s)", item.label, item.store .. "." .. item.key))
				row.countFs:SetText(CE.FormatInt(item.rows or 0) .. " rows")
				row.sizeFs:SetText(fmtEstBytes(CE, item.estBytes, item.truncated))
			else
				row.frame:Hide()
			end
		end
		ov._svCount = svCount
		layoutLeftFooter()

		local sc = storage.staticCatalog
		if showMapPins and sc.npcPins ~= nil then
			ov.catBody:SetText(format(
				"Items: %s  |  Recipes: %s  |  Writs: %s  |  Crates: %s  |  NPC Pins: %s",
				CE.FormatInt(sc.items), CE.FormatInt(sc.recipes), CE.FormatInt(sc.writs),
				CE.FormatInt(sc.crates), CE.FormatInt(sc.npcPins)))
		else
			ov.catBody:SetText(format(
				"Items: %s  |  Recipes: %s  |  Writs: %s  |  Crates: %s",
				CE.FormatInt(sc.items), CE.FormatInt(sc.recipes), CE.FormatInt(sc.writs),
				CE.FormatInt(sc.crates)))
		end

		ov._lastRef = ref
		ov._lastSys = sys
		ov.retheme()

		-- Manual AH scan summary
		local mLines = {}
		if not showSnap then
			local srcLabel = (ns.CurrentSourceInfo and ns.CurrentSourceInfo().label) or "Live AH"
			mLines[#mLines + 1] = format("Active Economy: %s   |   Price Source: %s",
				tostring(ref.activeEcon or "Normal-Horde"), tostring(srcLabel))
			mLines[#mLines + 1] = ""
		end
		mLines[#mLines + 1] = format("Full AH Scans: %d   |   Partial / Cancelled Scans: %d   |   Quick Refreshes: %d",
			ref.manualFullScans or 0, ref.manualPartialScans or 0, ref.manualQuickRefreshes or 0)
		mLines[#mLines + 1] = format("Single-Item Refreshes: %d   |   Deep Order-Book Lot Scans: %d",
			ref.manualSingleRefreshes or 0, ref.manualDeepLotScans or 0)
		mLines[#mLines + 1] = format("Last Full AH Scan: %s (%s) -- %s items in %.1fs",
			CE.FormatTimestamp(ref.lastFullScanAt), CE.FormatAge(ref.lastFullScanAt),
			CE.FormatInt(ref.lastFullScanItems or 0), ref.lastFullScanSec or 0)
		mLines[#mLines + 1] = format("Last Partial Scan: %s   |   Last Quick Refresh: %s   |   Last Single Refresh: %s",
			CE.FormatAge(ref.lastPartialAt), CE.FormatAge(ref.lastQuickRefreshAt), CE.FormatAge(ref.lastSingleAt))
		mLines[#mLines + 1] = format("Last Deep Lot Scan: %s   |   SavedVariables Root Total: %s",
			CE.FormatAge(ref.lastDeepLotAt), fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated))
		ov.manDetailFs:SetText(table.concat(mLines, "\n"))
	end

	function ov.retheme()
		local CE = getCE()
		local ref = ov._lastRef
		local sys = ov._lastSys
		if not (CE and ref) then return end
		if not hasSnapshotExt() then
			ov.snapDetailFs:SetText("")
			return
		end
		local pal = getPal()
		local sLines = {}
		local sm = ref.snapMeta
		if sm then
			sLines[#sLines + 1] = format("Active Economy: %s  |  Source: %s",
				ns.Theme.WrapPalColor("hexBlue", ref.activeEcon, pal), tostring(sm.source or "?"))
			sLines[#sLines + 1] = format("Snapshot Updated: %s (%s)",
				CE.FormatTimestamp(sm.updatedAt), CE.FormatAge(sm.updatedAt))
			sLines[#sLines + 1] = format("Catalog Coverage: %s items | %s heatmaps | %s depth | %s velocity (%dh)",
				CE.FormatInt(sm.itemCount or 0), CE.FormatInt(sm.heatmapCount or 0),
				CE.FormatInt(sm.depthCount or 0), CE.FormatInt(sm.velocityCount or 0),
				tonumber(sm.velocityObsHours) or 0)
		else
			sLines[#sLines + 1] = "Active Economy: " .. ns.Theme.WrapPalColor("hexWarning", ref.activeEcon .. " (No snapshot loaded)", pal)
		end
		sLines[#sLines + 1] = ""
		if sys then
			sLines[#sLines + 1] = format("Background Runner Task: %s (enabled=%s, every %dm, retain %dd)",
				tostring(sys.taskStatus), tostring(sys.taskEnabled), sys.intervalMin or 15, sys.retentionDays or 30)
			sLines[#sLines + 1] = format("Region: %s  |  API Credentials: %s  |  Houses: %s",
				tostring(sys.region),
				sys.credsSet and ns.Theme.WrapPalColor("hexGreen", "SET", pal) or ns.Theme.WrapPalColor("hexWarning", "MISSING", pal),
				tostring(sys.houseMap or ""))
			sLines[#sLines + 1] = format("SQLite Sync Runs: %d total (%d Blizz, %d Errors)",
				sys.totalRuns or 0, sys.blizzRuns or 0, sys.errRuns or 0)
			sLines[#sLines + 1] = format("Sync Log: %s (%d polls, %d 304 No-Change, %d exports, %d log errors)",
				CE.FormatBytes(sys.logBytes or 0), sys.logPolls or 0, sys.log304 or 0,
				sys.logExports or 0, sys.logErrors or 0)
			if sys.lastError and sys.lastError ~= "" then
				sLines[#sLines + 1] = ns.Theme.WrapPalColor("hexDanger", "Last Runner Error: " .. sys.lastError, pal)
			end
		else
			sLines[#sLines + 1] = ns.Theme.WrapPalColor("hexMuted", "SYSTEM telemetry unavailable from snapshot companion. Open Snapshot Settings tab or run export.", pal)
		end
		ov.snapDetailFs:SetText(table.concat(sLines, "\n"))
	end

	return ov
end

---------------------------------------------------------------------------------------------------
-- Sub-View 2: Database & Storage Inspector (console_database)
---------------------------------------------------------------------------------------------------

local DB_VISIBLE_ROWS = 15

local function buildDatabaseView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -62)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local dv = {
		frame = frame,
		rows = {},
	}

	local T = getTheme()

	-- Dedicated Snapshot Storage Card (Left, 50% width)
	local snapStorageCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	snapStorageCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	snapStorageCard:SetHeight(118)
	snapStorageCard:SetWidth(460)
	dv.snapStorageCard = snapStorageCard

	local snapTitle = makeFs(snapStorageCard, 12, "semibold", "text")
	snapTitle:SetPoint("TOPLEFT", snapStorageCard, "TOPLEFT", 14, -10)
	snapTitle:SetText("AH Snapshot Storage (On Disk)")
	dv.snapTitle = snapTitle

	if T and type(T.CreateBadgePill) == "function" then
		local pill = T.CreateBadgePill(snapStorageCard, "Not Installed", "neutral", { height = 20, fontSize = 10 })
		pill.frame:SetPoint("TOPRIGHT", snapStorageCard, "TOPRIGHT", -12, -8)
		dv.snapBadge = pill
	end

	local snapHeadline = makeFs(snapStorageCard, 13, "semibold", "textBlue")
	snapHeadline:SetPoint("TOPLEFT", snapStorageCard, "TOPLEFT", 14, -30)
	snapHeadline:SetPoint("TOPRIGHT", snapStorageCard, "TOPRIGHT", -14, -30)
	if snapHeadline.SetWordWrap then snapHeadline:SetWordWrap(false) end
	snapHeadline:SetText("External Disk DB: Not Installed (0 B)")
	dv.snapHeadline = snapHeadline

	local snapBody = makeFs(snapStorageCard, 11, "regular", "textSecondary")
	snapBody:SetPoint("TOPLEFT", snapStorageCard, "TOPLEFT", 14, -50)
	snapBody:SetPoint("BOTTOMRIGHT", snapStorageCard, "BOTTOMRIGHT", -14, 10)
	if snapBody.SetJustifyV then snapBody:SetJustifyV("TOP") end
	if snapBody.SetWordWrap then snapBody:SetWordWrap(true) end
	dv.snapBody = snapBody

	-- WoW SavedVariables & Combined Storage Card (Right, 50% width)
	local svStorageCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	svStorageCard:SetPoint("TOPLEFT", snapStorageCard, "TOPRIGHT", 10, 0)
	svStorageCard:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	svStorageCard:SetHeight(118)
	dv.svStorageCard = svStorageCard
	dv.summaryCard = svStorageCard

	local sumTitle = makeFs(svStorageCard, 12, "semibold", "text")
	sumTitle:SetPoint("TOPLEFT", svStorageCard, "TOPLEFT", 14, -10)
	sumTitle:SetText("WoW SavedVariables & Combined Storage")
	dv.sumTitle = sumTitle

	local svHeadline = makeFs(svStorageCard, 13, "semibold", "text")
	svHeadline:SetPoint("TOPLEFT", svStorageCard, "TOPLEFT", 14, -30)
	svHeadline:SetPoint("TOPRIGHT", svStorageCard, "TOPRIGHT", -14, -30)
	if svHeadline.SetWordWrap then svHeadline:SetWordWrap(false) end
	svHeadline:SetText("WoW SavedVariables Est: 0 B")
	dv.svHeadline = svHeadline

	local sumBody = makeFs(svStorageCard, 11, "regular", "textSecondary")
	sumBody:SetPoint("TOPLEFT", svStorageCard, "TOPLEFT", 14, -50)
	sumBody:SetPoint("BOTTOMRIGHT", svStorageCard, "BOTTOMRIGHT", -14, 10)
	if sumBody.SetJustifyV then sumBody:SetJustifyV("TOP") end
	if sumBody.SetWordWrap then sumBody:SetWordWrap(true) end
	dv.sumBody = sumBody

	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -126)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(460)
	dv.leftCard = leftCard

	local listHdr = makeFs(leftCard, 12, "semibold", "text")
	listHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, -10)
	listHdr:SetText("SavedVariables Tables -- Click to inspect")
	dv.listHdr = listHdr

	local pageInfoFs = makeFs(leftCard, 11, "regular", "textSecondary", "RIGHT")
	pageInfoFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -10)
	dv.pageInfoFs = pageInfoFs

	local lSep = createSeparator(leftCard)
	lSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 10, -30)
	lSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -10, -30)

	local sb = CreateFrame("Slider", nil, leftCard)
	sb:SetWidth(6)
	sb:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -4, -36)
	sb:SetPoint("BOTTOMRIGHT", leftCard, "BOTTOMRIGHT", -4, 34)
	if sb.SetOrientation then sb:SetOrientation("VERTICAL") end
	if sb.SetMinMaxValues then sb:SetMinMaxValues(0, 0) end
	if sb.SetValueStep then sb:SetValueStep(1) end
	if sb.SetValue then sb:SetValue(0) end
	local thumb = sb:CreateTexture(nil, "ARTWORK")
	thumb:SetSize(4, 32)
	thumb:SetColorTexture(1, 1, 1, 0.30)
	if sb.SetThumbTexture then sb:SetThumbTexture(thumb) end
	if T and type(T.SlimScrollBar) == "function" then T.SlimScrollBar(sb) end
	dv.scrollBar = sb

	for i = 1, DB_VISIBLE_ROWS do
		local r = CreateFrame("Button", nil, leftCard)
		r:SetHeight(22)
		r:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 10, -(36 + (i - 1) * 22))
		r:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -(36 + (i - 1) * 22))
		local bg = r:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(r)
		bg:SetColorTexture(0, 0, 0, 0)
		r.bg = bg

		local srcFs = makeFs(r, 10, "semibold", "textBlue")
		srcFs:SetPoint("LEFT", r, "LEFT", 6, 0)
		srcFs:SetWidth(94)
		if srcFs.SetWordWrap then srcFs:SetWordWrap(false) end

		local nameFs = makeFs(r, 11, "regular", "text")
		nameFs:SetPoint("LEFT", srcFs, "RIGHT", 6, 0)
		nameFs:SetPoint("RIGHT", r, "RIGHT", -125, 0)
		if nameFs.SetWordWrap then nameFs:SetWordWrap(false) end

		local metaFs = makeFs(r, 11, "regular", "textSecondary", "RIGHT")
		metaFs:SetPoint("RIGHT", r, "RIGHT", -6, 0)
		metaFs:SetWidth(116)

		r.srcFs, r.nameFs, r.metaFs = srcFs, nameFs, metaFs
		r:SetScript("OnClick", function(self)
			if self._entry then
				state.dbSelectedId = self._entry.id
				dv.renderRows()
				dv.renderDetail()
			end
		end)
		dv.rows[i] = r
	end

	local function getDbVisibleRows()
		local lcH = (leftCard.GetHeight and leftCard:GetHeight()) or 0
		if lcH <= 0 then lcH = 402 end
		return max(6, min(DB_VISIBLE_ROWS, floor((lcH - 72) / 22)))
	end

	if leftCard.EnableMouseWheel then leftCard:EnableMouseWheel(true) end
	leftCard:SetScript("OnMouseWheel", function(_, delta)
		local maxOff = max(0, #state.dbItems - getDbVisibleRows())
		state.dbScrollOffset = max(0, min(maxOff, state.dbScrollOffset - (delta > 0 and 2 or -2)))
		if sb.SetValue then sb:SetValue(state.dbScrollOffset) end
		dv.renderRows()
	end)
	if sb.SetScript then
		sb:SetScript("OnValueChanged", function(_, val)
			state.dbScrollOffset = floor((val or 0) + 0.5)
			dv.renderRows()
		end)
	end

	local prevBtn = createButton(leftCard, "Prev", 74, 22, { variant = "secondary", fontSize = 11 })
	prevBtn:SetPoint("BOTTOMLEFT", leftCard, "BOTTOMLEFT", 12, 8)
	prevBtn:SetScript("OnClick", function()
		state.dbScrollOffset = max(0, state.dbScrollOffset - 6)
		if sb.SetValue then sb:SetValue(state.dbScrollOffset) end
		dv.renderRows()
	end)

	local nextBtn = createButton(leftCard, "Next", 74, 22, { variant = "secondary", fontSize = 11 })
	nextBtn:SetPoint("LEFT", prevBtn, "RIGHT", 8, 0)
	nextBtn:SetScript("OnClick", function()
		local maxOff = max(0, #state.dbItems - getDbVisibleRows())
		state.dbScrollOffset = min(maxOff, state.dbScrollOffset + 6)
		if sb.SetValue then sb:SetValue(state.dbScrollOffset) end
		dv.renderRows()
	end)

	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	dv.rightCard = rightCard

	local detTitle = makeFs(rightCard, 13, "semibold", "text")
	detTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -12)
	detTitle:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -12)
	detTitle:SetText("Field & Schema Inspector")
	dv.detTitle = detTitle

	local detSep = createSeparator(rightCard)
	detSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -34)
	detSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -34)

	local detMeta = makeFs(rightCard, 11, "regular", "textSecondary")
	detMeta:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -44)
	detMeta:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -44)
	detMeta:SetHeight(56)
	if detMeta.SetJustifyV then detMeta:SetJustifyV("TOP") end
	if detMeta.SetWordWrap then detMeta:SetWordWrap(true) end
	dv.detMeta = detMeta

	local fieldBoxCard = createSurfaceCard(rightCard, "glass_r8", "cardAltBg")
	fieldBoxCard:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -106)
	fieldBoxCard:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)

	local fieldHdr = makeFs(fieldBoxCard, 11, "semibold", "textBlue")
	fieldHdr:SetPoint("TOPLEFT", fieldBoxCard, "TOPLEFT", 12, -10)
	fieldHdr:SetText("Columns / Fields")

	local fieldBody = makeFs(fieldBoxCard, 11, "regular", "text")
	fieldBody:SetPoint("TOPLEFT", fieldBoxCard, "TOPLEFT", 12, -30)
	fieldBody:SetPoint("BOTTOMRIGHT", fieldBoxCard, "BOTTOMRIGHT", -12, 12)
	if fieldBody.SetJustifyV then fieldBody:SetJustifyV("TOP") end
	if fieldBody.SetWordWrap then fieldBody:SetWordWrap(true) end
	dv.fieldBody = fieldBody

	function dv.renderRows()
		local pal = getPal()
		local items = state.dbItems or {}
		local visRows = getDbVisibleRows()
		local maxOff = max(0, #items - visRows)
		if state.dbScrollOffset > maxOff then state.dbScrollOffset = maxOff end
		if sb.SetMinMaxValues then sb:SetMinMaxValues(0, maxOff) end
		dv.pageInfoFs:SetText(format("%d tables (%d-%d)", #items, #items > 0 and (state.dbScrollOffset + 1) or 0,
			min(#items, state.dbScrollOffset + visRows)))
		for i = 1, DB_VISIBLE_ROWS do
			local r = dv.rows[i]
			local entry = (i <= visRows) and items[state.dbScrollOffset + i] or nil
			r._entry = entry
			if entry then
				r:Show()
				local sel = (state.dbSelectedId == entry.id)
				if sel then
					r.bg:SetColorTexture(pal.cardHover[1], pal.cardHover[2], pal.cardHover[3], pal.cardHover[4] or 0.9)
				elseif (i % 2) == 0 then
					r.bg:SetColorTexture(pal.cardAltBg[1], pal.cardAltBg[2], pal.cardAltBg[3], 0.45)
				else
					r.bg:SetColorTexture(0, 0, 0, 0)
				end
				r.srcFs:SetText(entry.kindTag or "")
				r.nameFs:SetText(entry.displayName or entry.key or "")
				r.metaFs:SetText(entry.statText or "")
			else
				r:Hide()
			end
		end
	end

	function dv.renderDetail()
		local sel
		for _, entry in ipairs(state.dbItems or {}) do
			if entry.id == state.dbSelectedId then
				sel = entry
				break
			end
		end
		if not sel then sel = state.dbItems[1] end
		if not sel then
			dv.detTitle:SetText("Field & Schema Inspector")
			dv.detMeta:SetText("No tables available.")
			dv.fieldBody:SetText("")
			return
		end
		state.dbSelectedId = sel.id
		dv.detTitle:SetText(format("%s (%s.%s)", sel.displayName or sel.key, sel.store, sel.key))
		dv.detMeta:SetText(format("Store: %s  |  Key: %s\nRows / Entries: %s  |  Detail: %s",
			tostring(sel.store), tostring(sel.key),
			getCE() and getCE().FormatInt(sel.rows or 0) or tostring(sel.rows or 0),
			tostring(sel.detailStat or "--")))
		dv.fieldBody:SetText(tostring(sel.fields or "(no field schema recorded)"))
	end

	function dv.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		snapStorageCard:SetWidth(max(320, floor((w - 10) / 2)))
		leftCard:SetWidth(max(360, floor((w - 10) * 0.48)))
		dv.renderRows()
	end

	function dv.refresh(reason)
		local CE = getCE()
		if not CE then return end
		local showSnap = hasSnapshotExt()
		local isManual = (reason == "manual_btn")
		local storage = CE.CollectStorageSnapshot(isManual and { useCache = false, force = true } or { useCache = true })
		local ds = storage.diskSummary or {}
		local sys = showSnap and storage.sysMeta or nil
		local ref = type(CE.GetRefreshSummary) == "function" and CE.GetRefreshSummary() or {}
		local addonState = ds.addonState or (type(CE.GetAddonState) == "function" and CE.GetAddonState("MerchantMaster_Snapshots") or "absent")
		local localSnapRows = 0
		for _, sv in ipairs(storage.savedTables or {}) do
			if sv.id == "MerchantMasterDB.ahSnapshots" then
				localSnapRows = tonumber(sv.rows) or 0
				break
			end
		end

		if showSnap then
			dv.listHdr:SetText("Tables (SQLite + SavedVariables) -- Click to inspect")
			if dv.snapBadge and dv.snapBadge.SetVariant then
				dv.snapBadge:SetVariant("green", "Active")
			end
			if sys then
				dv.snapHeadline:SetText(format(
					"Total on Disk: %s  |  %s Snapshots",
					CE.FormatBytes(ds.snapshotDiskTotalBytes or 0),
					CE.FormatInt(ds.snapshotRuns or 0)))
				dv.snapBody:SetText(format(
					"SQLite DB: %s  |  WAL: %s  |  SHM: %s  |  Sync Log: %s  |  Data Folder: %s\nAddOn Export: %s / %s%s  |  %s price rows  |  %dd window  |  %d err\nDB Path: %s",
					CE.FormatBytes(ds.dbBytes or 0),
					CE.FormatBytes(ds.walBytes or 0),
					CE.FormatBytes(ds.shmBytes or 0),
					CE.FormatBytes(ds.logBytes or 0),
					CE.FormatBytes(ds.dataDirBytes or 0),
					CE.FormatBytes(ds.exportBytes or 0),
					CE.FormatBytes(ds.exportCapBytes or 0),
					ds.truncated and " (TRUNC)" or "",
					CE.FormatInt(ds.snapshotRows or 0),
					ds.retentionDays or 30,
					ds.errRuns or 0,
					(ds.dbPath and ds.dbPath ~= "") and ds.dbPath or "(default data folder)"))
				dv.svHeadline:SetText("Combined Total (Disk + WoW): " .. fmtEstBytes(CE, ds.combinedTotalBytes, storage.savedBytesTruncated))
				dv.sumBody:SetText(format(
					"SavedVariables Est: %s across %d tables (MerchantMasterDB + MerchantMasterLedgerDB)\nSQLite Tables: %d  |  Pages: %s (%d free)  |  Journal: %s\nIn-Game Live AH Scans: %d full, %d partial  |  Last Sync: %s",
					fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated),
					#(storage.savedTables or {}),
					#(storage.sqliteTables or {}),
					CE.FormatInt(sys.pageCount or 0),
					sys.freelist or 0,
					tostring(sys.journalMode or "wal"),
					ref.manualFullScans or 0,
					ref.manualPartialScans or 0,
					CE.FormatTimestamp(ds.exportedAt or sys.exportedAt)))
			else
				dv.snapHeadline:SetText("Snapshot Helper Active  |  Disk Telemetry Pending")
				dv.snapBody:SetText("MerchantMaster_Snapshots is loaded, waiting for SYSTEM metrics from SnapshotData.lua.\nRun Sync Now in your Snapshot Maker tool and type /reload to view SQLite file sizes & snapshot counts.")
				dv.svHeadline:SetText("WoW SavedVariables Est: " .. fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated))
				dv.sumBody:SetText(format(
					"SavedVariables Est: %s across %d tracked tables (MerchantMasterDB + MerchantMasterLedgerDB)\nIn-Game Live AH Scans: %d full, %d partial  |  Local AH Snapshots: %s items",
					fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated),
					#(storage.savedTables or {}),
					ref.manualFullScans or 0,
					ref.manualPartialScans or 0,
					CE.FormatInt(localSnapRows)))
			end
		elseif addonState == "unloaded" then
			dv.listHdr:SetText("SavedVariables Tables -- Click to inspect")
			if dv.snapBadge and dv.snapBadge.SetVariant then
				dv.snapBadge:SetVariant("orange", "Restart WoW")
			end
			dv.snapHeadline:SetText("Restart WoW to Load Data Pack")
			dv.snapBody:SetText("MerchantMaster_Snapshots is enabled on disk, but WoW needs a full game restart (not just /reload) when a new or removed pack folder appears.")
			dv.svHeadline:SetText("WoW SavedVariables Est: " .. fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated))
			dv.sumBody:SetText(format(
				"SavedVariables Est: %s across %d tracked tables (MerchantMasterDB + MerchantMasterLedgerDB).\nIn-Game Live AH Scans: %d full, %d partial  |  Local AH Snapshots: %s items\nExternal Disk Pack: waiting for full WoW restart.",
				fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated),
				#(storage.savedTables or {}),
				ref.manualFullScans or 0,
				ref.manualPartialScans or 0,
				CE.FormatInt(localSnapRows)))
		elseif addonState == "disabled" then
			dv.listHdr:SetText("SavedVariables Tables -- Click to inspect")
			if dv.snapBadge and dv.snapBadge.SetVariant then
				dv.snapBadge:SetVariant("orange", "Disabled")
			end
			dv.snapHeadline:SetText("Data Pack Unchecked in Esc -> AddOns")
			dv.snapBody:SetText("The background Python sync already wrote snapshot data to disk, but WoW has MerchantMaster_Snapshots unchecked.\nOpen Esc -> AddOns, check MerchantMaster Snapshots, and click Reload UI to see your full disk size & snapshot count.")
			dv.svHeadline:SetText("WoW SavedVariables Est: " .. fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated))
			dv.sumBody:SetText(format(
				"SavedVariables Est: %s across %d tracked tables (MerchantMasterDB + MerchantMasterLedgerDB).\nIn-Game Live AH Scans: %d full, %d partial  |  Local AH Snapshots: %s items\nExternal SQLite Disk DB: hidden while MerchantMaster_Snapshots is disabled.",
				fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated),
				#(storage.savedTables or {}),
				ref.manualFullScans or 0,
				ref.manualPartialScans or 0,
				CE.FormatInt(localSnapRows)))
		else
			dv.listHdr:SetText("SavedVariables Tables -- Click to inspect")
			if dv.snapBadge and dv.snapBadge.SetVariant then
				dv.snapBadge:SetVariant("neutral", "Not Installed")
			end
			dv.snapHeadline:SetText("External Disk DB: Not Installed (0 B)")
			dv.snapBody:SetText("MerchantMaster is running standalone from live in-game AH scans.\nOpen the Snapshot Settings tab to set up the optional background Python sync (30-day disk DB; split Windows Task Scheduler & Linux systemd setup).")
			dv.svHeadline:SetText("WoW SavedVariables Est: " .. fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated))
			dv.sumBody:SetText(format(
				"SavedVariables Est: %s across %d tracked tables (MerchantMasterDB + MerchantMasterLedgerDB).\nIn-Game Live AH Scans: %d full, %d partial  |  Local AH Snapshots: %s items\nExternal SQLite Disk DB: 0 B (not loaded).",
				fmtEstBytes(CE, storage.totalSavedBytes, storage.savedBytesTruncated),
				#(storage.savedTables or {}),
				ref.manualFullScans or 0,
				ref.manualPartialScans or 0,
				CE.FormatInt(localSnapRows)))
		end

		local items = {}
		if showSnap then
			for _, st in ipairs(storage.sqliteTables or {}) do
				items[#items + 1] = {
					id = st.id,
					kindTag = "SQLite",
					store = st.store,
					key = st.key,
					displayName = st.label,
					rows = st.rows,
					statText = format("%s r | %d c", CE.FormatInt(st.rows or 0), st.cols or 0),
					detailStat = format("%d columns", st.cols or 0),
					fields = st.fields,
				}
			end
		end
		for _, sv in ipairs(storage.savedTables or {}) do
			local svSizeTxt = fmtEstBytes(CE, sv.estBytes, sv.truncated)
			items[#items + 1] = {
				id = sv.id,
				kindTag = sv.store == "MerchantMasterLedgerDB" and "Ledger"
					or (sv.key == "professor" and "Professor" or "SavedVars"),
				store = sv.store,
				key = sv.key,
				displayName = sv.label,
				rows = sv.rows,
				statText = format("%s r | %s", CE.FormatInt(sv.rows or 0), svSizeTxt),
				detailStat = "Est. " .. svSizeTxt,
				fields = sv.fields,
			}
		end
		state.dbItems = items
		if not state.dbSelectedId and items[1] then
			state.dbSelectedId = items[1].id
		end
		dv.renderRows()
		dv.renderDetail()
	end

	return dv
end

---------------------------------------------------------------------------------------------------
-- Sub-View 3: Performance Profiler & Support Debugger (console_perf)
---------------------------------------------------------------------------------------------------

local function buildPerfView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -62)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local pv = {
		frame = frame,
	}

	local ctrlCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	ctrlCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	ctrlCard:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	ctrlCard:SetHeight(114)
	pv.ctrlCard = ctrlCard

	local ctrlTitle = makeFs(ctrlCard, 13, "semibold", "text")
	ctrlTitle:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 14, -10)
	ctrlTitle:SetText("Performance & Diagnostics Controls")

	local noteFs = makeFs(ctrlCard, 11, "regular", "textSecondary")
	noteFs:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 14, -30)
	noteFs:SetPoint("TOPRIGHT", ctrlCard, "TOPRIGHT", -14, -30)
	noteFs:SetText("Zero-overhead default: when diagnostics are OFF, zero timing or probe hooks run anywhere in MerchantMaster.")
	pv.noteFs = noteFs

	local rtCheck = createCheck(ctrlCard, "Runtime & Transaction Profiler (Default OFF)", 11, function(_, on)
		local CE = getCE()
		if CE then CE.SetPerfEnabled(on) end
		UI.Refresh("toggle_perf")
	end)
	rtCheck:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 14, -54)
	pv.rtCheck = rtCheck

	local resetPerfBtn = createButton(ctrlCard, "Reset Timings", 110, 22, { variant = "secondary", fontSize = 11 })
	resetPerfBtn:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 355, -53)
	resetPerfBtn:SetScript("OnClick", function()
		local CE = getCE()
		if CE then CE.ResetPerfMetrics() end
		UI.Refresh("reset_perf")
	end)

	local probeCheck = createCheck(ctrlCard, "Ledger Capture Probe (Debug Log)", 11, function(_, on)
		if type(_G.MerchantMasterLedgerDB) == "table" then
			_G.MerchantMasterLedgerDB.probe = type(_G.MerchantMasterLedgerDB.probe) == "table" and _G.MerchantMasterLedgerDB.probe or {}
			_G.MerchantMasterLedgerDB.probe.enabled = (on == true)
		end
		UI.Refresh("toggle_probe")
	end)
	probeCheck:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 495, -54)
	pv.probeCheck = probeCheck

	local clearProbeBtn = createButton(ctrlCard, "Clear Log", 96, 22, { variant = "secondary", fontSize = 11 })
	clearProbeBtn:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 755, -53)
	clearProbeBtn:SetScript("OnClick", function()
		local CE = getCE()
		if CE then CE.RunAction("clear_probe_log") end
		UI.Refresh("clear_probe")
	end)

	local reloadHintFs = makeFs(ctrlCard, 11, "regular", "textBlue")
	reloadHintFs:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 14, -86)
	reloadHintFs:SetPoint("TOPRIGHT", ctrlCard, "TOPRIGHT", -14, -86)
	reloadHintFs:SetText("Tip: Enable Runtime Profiler or Ledger Probe only while testing, then turn OFF when finished.")
	pv.reloadHintFs = reloadHintFs

	-- Left lower card: Runtime & UI Timings
	local metricsCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	metricsCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -122)
	metricsCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	metricsCard:SetWidth(440)
	pv.metricsCard = metricsCard

	local mTitle = makeFs(metricsCard, 13, "semibold", "text")
	mTitle:SetPoint("TOPLEFT", metricsCard, "TOPLEFT", 14, -12)
	mTitle:SetText("Transaction & UI Timings")

	local mSep = createSeparator(metricsCard)
	mSep:SetPoint("TOPLEFT", metricsCard, "TOPLEFT", 12, -34)
	mSep:SetPoint("TOPRIGHT", metricsCard, "TOPRIGHT", -12, -34)

	local timingBody = makeFs(metricsCard, 11, "regular", "text")
	timingBody:SetPoint("TOPLEFT", metricsCard, "TOPLEFT", 14, -42)
	timingBody:SetPoint("BOTTOMRIGHT", metricsCard, "BOTTOMRIGHT", -14, 12)
	if timingBody.SetJustifyV then timingBody:SetJustifyV("TOP") end
	if timingBody.SetWordWrap then timingBody:SetWordWrap(true) end
	pv.timingBody = timingBody

	-- Right lower card: Debugger Copy-Paste Bundle
	local debugCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	debugCard:SetPoint("TOPLEFT", metricsCard, "TOPRIGHT", 10, 0)
	debugCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	pv.debugCard = debugCard

	local dTitle = makeFs(debugCard, 13, "semibold", "text")
	dTitle:SetPoint("TOPLEFT", debugCard, "TOPLEFT", 14, -12)
	dTitle:SetText("Debugger Copy-Paste Support Bundle")

	local dBytesFs = makeFs(debugCard, 11, "regular", "textSecondary", "RIGHT")
	dBytesFs:SetPoint("TOPRIGHT", debugCard, "TOPRIGHT", -14, -13)
	dBytesFs:SetText("Not generated")
	pv.dBytesFs = dBytesFs

	local BUNDLE_PLACEHOLDER = "Click 'Generate Debug Bundle' to build a copy-paste support report."
	local BUNDLE_STALE_PLACEHOLDER = "Bundle options changed. Click 'Generate Debug Bundle' to rebuild the report."
	pv.bundleGenerated = false
	pv.bundleStale = false

	local function markBundleStale()
		if pv.bundleGenerated then
			pv.bundleGenerated = false
			pv.bundleStale = true
			if pv.bundleArea and pv.bundleArea.setContent then
				pv.bundleArea.setContent(BUNDLE_STALE_PLACEHOLDER)
			elseif pv.bundleBox and pv.bundleBox.SetText then
				pv.bundleBox:SetText(BUNDLE_STALE_PLACEHOLDER)
			end
			pv.dBytesFs:SetText("Stale - click Generate")
		else
			pv.dBytesFs:SetText(pv.bundleStale and "Stale - click Generate" or "Not generated")
		end
	end

	-- Row 1: Settings, Database, Perf (fits cleanly in narrow 56% debug pane)
	local chkSet = createCheck(debugCard, "Settings", 11, function(_, on)
		state.bundleOpts.includeSettings = on
		markBundleStale()
	end)
	chkSet:SetPoint("TOPLEFT", debugCard, "TOPLEFT", 14, -38)
	local chkDB = createCheck(debugCard, "Database", 11, function(_, on)
		state.bundleOpts.includeDatabase = on
		markBundleStale()
	end)
	chkDB:SetPoint("TOPLEFT", debugCard, "TOPLEFT", 136, -38)
	local chkPerf = createCheck(debugCard, "Perf", 11, function(_, on)
		state.bundleOpts.includePerf = on
		markBundleStale()
	end)
	chkPerf:SetPoint("TOPLEFT", debugCard, "TOPLEFT", 264, -38)
	-- Row 2: Errors/Probe, Redact Names (zero overflow)
	local chkLogs = createCheck(debugCard, "Errors/Probe", 11, function(_, on)
		state.bundleOpts.includeLogs = on
		markBundleStale()
	end)
	chkLogs:SetPoint("TOPLEFT", debugCard, "TOPLEFT", 14, -64)
	local chkRedact = createCheck(debugCard, "Redact Names", 11, function(_, on)
		state.bundleOpts.redactNames = on
		markBundleStale()
	end)
	chkRedact:SetPoint("TOPLEFT", debugCard, "TOPLEFT", 162, -64)
	pv.chkSet, pv.chkDB, pv.chkPerf, pv.chkLogs, pv.chkRedact = chkSet, chkDB, chkPerf, chkLogs, chkRedact

	local genBtn = createButton(debugCard, "Generate Debug Bundle", 165, 24, { variant = "primary", pill = true, fontSize = 11 })
	genBtn:SetPoint("TOPLEFT", debugCard, "TOPLEFT", 14, -94)
	genBtn:SetScript("OnClick", function()
		pv.regenerateBundle()
		selectAllInBox(pv.bundleBox)
	end)
	pv.genBtn = genBtn

	local selAllBtn = createButton(debugCard, "Select All (Ctrl+C)", 135, 24, { variant = "secondary", fontSize = 11 })
	selAllBtn:SetPoint("LEFT", genBtn, "RIGHT", 8, 0)
	selAllBtn:SetScript("OnClick", function()
		selectAllInBox(pv.bundleBox)
	end)

	local boxCard, bundleBox, _, _, bundleArea = createMultiLineArea(debugCard, { readOnly = true, maxBytes = MAX_MULTILINE_BYTES })
	boxCard:SetPoint("TOPLEFT", debugCard, "TOPLEFT", 14, -126)
	boxCard:SetPoint("BOTTOMRIGHT", debugCard, "BOTTOMRIGHT", -14, 12)
	pv.bundleBox = bundleBox
	pv.bundleArea = bundleArea
	bundleArea.setContent(BUNDLE_PLACEHOLDER)

	function pv.regenerateBundle(overrideOpts)
		local CE = getCE()
		if not CE then return end
		local buildOpts = {
			includeSettings = state.bundleOpts.includeSettings,
			includeDatabase = state.bundleOpts.includeDatabase,
			includePerf = state.bundleOpts.includePerf,
			includeLogs = state.bundleOpts.includeLogs,
			redactNames = state.bundleOpts.redactNames,
			useCache = true,
		}
		if type(overrideOpts) == "table" then
			for k, v in pairs(overrideOpts) do
				buildOpts[k] = v
			end
		end
		local text = CE.BuildDebugBundle(buildOpts)
		pv.bundleGenerated = true
		pv.bundleStale = false
		if pv.bundleArea and pv.bundleArea.setContent then
			pv.bundleArea.setContent(text)
		elseif pv.bundleBox and pv.bundleBox.SetText then
			pv.bundleBox:SetText(text)
		end
		if pv.bundleArea and pv.bundleArea.wasTruncated then
			pv.dBytesFs:SetText(format("%s (chunk 1/%d)", CE.FormatBytes(#text), pv.bundleArea.getChunkCount()))
		else
			pv.dBytesFs:SetText(CE.FormatBytes(#text))
		end
	end

	function pv.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		local stacked = w < 870
		probeCheck:ClearAllPoints()
		clearProbeBtn:ClearAllPoints()
		reloadHintFs:ClearAllPoints()
		metricsCard:ClearAllPoints()
		if stacked then
			probeCheck:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 14, -80)
			clearProbeBtn:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 355, -79)
			reloadHintFs:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 14, -108)
			reloadHintFs:SetPoint("TOPRIGHT", ctrlCard, "TOPRIGHT", -14, -108)
			ctrlCard:SetHeight(136)
			metricsCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -144)
			metricsCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
		else
			probeCheck:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 495, -54)
			clearProbeBtn:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 755, -53)
			reloadHintFs:SetPoint("TOPLEFT", ctrlCard, "TOPLEFT", 14, -86)
			reloadHintFs:SetPoint("TOPRIGHT", ctrlCard, "TOPRIGHT", -14, -86)
			ctrlCard:SetHeight(114)
			metricsCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -122)
			metricsCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
		end
		metricsCard:SetWidth(max(340, floor((w - 10) * 0.44)))
	end

	function pv.refresh()
		local CE = getCE()
		if not CE then return end
		local perf = CE.GetPerfSnapshot()
		local ldb = type(_G.MerchantMasterLedgerDB) == "table" and _G.MerchantMasterLedgerDB or nil
		local probeOn = (ldb and type(ldb.probe) == "table" and ldb.probe.enabled == true) and true or false

		if pv.rtCheck.SetChecked then pv.rtCheck:SetChecked(perf.enabled == true) end
		if pv.probeCheck.SetChecked then pv.probeCheck:SetChecked(probeOn) end

		if pv.chkSet.SetChecked then pv.chkSet:SetChecked(state.bundleOpts.includeSettings) end
		if pv.chkDB.SetChecked then pv.chkDB:SetChecked(state.bundleOpts.includeDatabase) end
		if pv.chkPerf.SetChecked then pv.chkPerf:SetChecked(state.bundleOpts.includePerf) end
		if pv.chkLogs.SetChecked then pv.chkLogs:SetChecked(state.bundleOpts.includeLogs) end
		if pv.chkRedact.SetChecked then pv.chkRedact:SetChecked(state.bundleOpts.redactNames) end

		local tLines = {}
		tLines[#tLines + 1] = format("Runtime Profiler: %s  |  Recorded Tx: %d (avg %.3f ms, max %.3f ms)",
			perf.enabled and "ON" or "OFF", perf.txTotal or 0, perf.txAvgMs or 0, perf.txMaxMs or 0)
		if #perf.txByKind > 0 then
			for i = 1, min(8, #perf.txByKind) do
				local k = perf.txByKind[i]
				tLines[#tLines + 1] = format("  TX %-12s n=%d  avg=%.3fms  max=%.3fms", k.kind, k.count, k.avgMs, k.maxMs)
			end
		else
			tLines[#tLines + 1] = "  No transaction timings recorded yet."
		end
		if #perf.uiByTab > 0 then
			tLines[#tLines + 1] = ""
			tLines[#tLines + 1] = "Recent UI Refreshes:"
			for i = 1, min(8, #perf.uiByTab) do
				local u = perf.uiByTab[i]
				tLines[#tLines + 1] = format("  UI %-16s n=%d  avg=%.2fms  last=%.2fms", u.tab, u.count, u.avgMs, u.lastMs)
			end
		end
		if #perf.bootPhases > 0 then
			tLines[#tLines + 1] = ""
			tLines[#tLines + 1] = "Boot Phases:"
			for i = 1, min(6, #perf.bootPhases) do
				local bp = perf.bootPhases[i]
				tLines[#tLines + 1] = format("  %-18s %.2fms", tostring(bp.phase or "?"), bp.ms or 0)
			end
		end
		local warnings = (CE.GetWarnings and CE.GetWarnings()) or {}
		if #warnings > 0 then
			tLines[#tLines + 1] = ""
			tLines[#tLines + 1] = format("Runtime Warnings (%d):", #warnings)
			for i = max(1, #warnings - 3), #warnings do
				local w = warnings[i]
				tLines[#tLines + 1] = format("  [%s] %s", tostring(w.key or "warn"), tostring(w.msg or ""))
			end
		end
		pv.timingBody:SetText(table.concat(tLines, "\n"))

		if not pv.bundleGenerated and not pv.bundleStale then
			if pv.bundleArea and ((pv.bundleArea.displayText or "") == "") then
				pv.bundleArea.setContent(BUNDLE_PLACEHOLDER)
			end
			pv.dBytesFs:SetText("Not generated")
		end
	end

	return pv
end

---------------------------------------------------------------------------------------------------
-- Sub-View 4: MerchantMasterSync - Apple-Style Sync & Price Refresh Mode (console_setup2)
---------------------------------------------------------------------------------------------------

local function buildSetupV2View(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -34)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	-- Remove local unused addCardAccent wrapper now that createCardTopAccent is shared
	local v2 = {
		frame = frame,
		advExpanded = false,
		showDownloadRow = false,
	}

	-- 1. Hero Status Card (Apple-like minimal Install / glowing green In Sync card)
	local statusCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	statusCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	statusCard:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	statusCard:SetHeight(272)
	v2.heroAccent, v2.heroAccentEntry = createCardTopAccent(statusCard, "accentGreen", 0.90)
	v2.statusCard = statusCard

	local T = getTheme()
	local assets = T and T.ASSETS or nil
	local circleFill = (assets and assets.circle_fill) or "Interface\\AddOns\\MerchantMaster\\Assets\\apple\\circle_fill"
	local circleStroke = (assets and assets.circle_stroke) or "Interface\\AddOns\\MerchantMaster\\Assets\\apple\\circle_stroke"

	local orbWrap = CreateFrame("Frame", nil, statusCard)
	orbWrap:SetSize(52, 52)
	orbWrap:SetPoint("TOP", statusCard, "TOP", 0, -16)
	v2.orbWrap = orbWrap

	local orbHalo = orbWrap:CreateTexture(nil, "ARTWORK", nil, 1)
	orbHalo:SetAllPoints(orbWrap)
	if orbHalo.SetTexture then orbHalo:SetTexture(circleFill) end
	v2.orbHalo = orbHalo

	local orbRing = orbWrap:CreateTexture(nil, "ARTWORK", nil, 2)
	orbRing:SetSize(38, 38)
	orbRing:SetPoint("CENTER", orbWrap, "CENTER", 0, 0)
	if orbRing.SetTexture then orbRing:SetTexture(circleStroke) end
	v2.orbRing = orbRing

	local orbDot = orbWrap:CreateTexture(nil, "ARTWORK", nil, 3)
	orbDot:SetSize(18, 18)
	orbDot:SetPoint("CENTER", orbWrap, "CENTER", 0, 0)
	if orbDot.SetTexture then orbDot:SetTexture(circleFill) end
	v2.orbDot = orbDot

	local stTitle = makeFs(statusCard, 20, "semibold", "text", "CENTER")
	stTitle:SetPoint("TOP", orbWrap, "BOTTOM", 0, -6)
	stTitle:SetSize(680, 26)
	stTitle:SetText("MerchantMasterSync")
	v2.stTitle = stTitle

	local stBody = makeFs(statusCard, 11, "regular", "textSecondary", "CENTER")
	stBody:SetPoint("TOP", stTitle, "BOTTOM", 0, -4)
	stBody:SetSize(680, 26)
	if stBody.SetJustifyV then stBody:SetJustifyV("TOP") end
	if stBody.SetWordWrap then stBody:SetWordWrap(true) end
	v2.stBody = stBody

	local installBtn = createButton(statusCard, "Install", 168, 30, {
		variant = "primary",
		pill = true,
		fontSize = 12,
	})
	installBtn:SetPoint("TOP", stBody, "BOTTOM", 0, -10)
	attachTooltip(installBtn, "MerchantMasterSync Desktop App", {
		"Portable zero-setup desktop tray app for Windows, macOS, and Linux.",
		"Pulls hourly Auction House snapshots from GitHub (desktop app checks for updates every 15m).",
	})
	v2.installBtn = installBtn

	-- Quiet secondary link shown when already In-Sync so updating/reinstalling stays 1 click away
	local updateAppBtn = createButton(statusCard, "Reinstall / Update App", 156, 22, {
		variant = "ghost",
		fontSize = 10,
	})
	updateAppBtn:SetPoint("LEFT", installBtn, "RIGHT", 10, 0)
	updateAppBtn:Hide()
	attachTooltip(updateAppBtn, "Reinstall or Update MerchantMasterSync", {
		"Reveals the latest MerchantMasterSync desktop app release link.",
	})
	v2.updateAppBtn = updateAppBtn

	-- Ultra-clean 3-step visual strip shown before install
	local stepRow = makeFs(statusCard, 11, "regular", "textSecondary", "CENTER")
	stepRow:SetPoint("TOP", installBtn, "BOTTOM", 0, -14)
	stepRow:SetSize(720, 20)
	stepRow:SetText("1. Click Install    ->    2. Download & open MerchantMasterSync    ->    3. Type /reload in WoW")
	v2.stepRow = stepRow

	-- Compact URL drawer revealed cleanly when clicking Install / Download App
	local downloadRow = CreateFrame("Frame", nil, statusCard)
	downloadRow:SetSize(520, 44)
	downloadRow:SetPoint("TOP", installBtn, "BOTTOM", 0, -10)
	downloadRow:Hide()
	v2.downloadRow = downloadRow

	local downloadUrlBox = createSingleLineBox(downloadRow, 420, 24)
	downloadUrlBox:SetPoint("TOPLEFT", downloadRow, "TOPLEFT", 0, 0)
	v2.downloadUrlBox = downloadUrlBox

	local downloadCopyBtn = createButton(downloadRow, "Copy Link", 92, 24, {
		variant = "secondary",
		pill = true,
		fontSize = 10,
	})
	downloadCopyBtn:SetPoint("TOPRIGHT", downloadRow, "TOPRIGHT", 0, 0)
	downloadCopyBtn:SetScript("OnClick", function()
		selectAllInBox(downloadUrlBox)
		if v2.stFeed then
			v2.stFeed:SetText(ns.Theme.WrapPalColor("hexBlue", "Link highlighted - press Ctrl+C, open in your browser, run MerchantMasterSync, then /reload.", getPal()))
		end
	end)
	v2.downloadCopyBtn = downloadCopyBtn

	local downloadHintFs = makeFs(downloadRow, 10, "regular", "textMuted", "CENTER")
	downloadHintFs:SetPoint("TOPLEFT", downloadUrlBox, "BOTTOMLEFT", 0, -4)
	downloadHintFs:SetPoint("TOPRIGHT", downloadCopyBtn, "BOTTOMRIGHT", 0, -4)
	downloadHintFs:SetText("Press Ctrl+C, open in your browser, run the portable MerchantMasterSync app, then /reload.")
	v2.downloadHintFs = downloadHintFs

	local function revealDownloadRow()
		v2.showDownloadRow = true
		v2.retheme()
		selectAllInBox(v2.downloadUrlBox)
		if v2.stFeed then
			v2.stFeed:SetText(ns.Theme.WrapPalColor("hexBlue", "Link highlighted - press Ctrl+C, open in your browser, run MerchantMasterSync, then /reload.", getPal()))
		end
	end

	updateAppBtn:SetScript("OnClick", revealDownloadRow)

	installBtn:SetScript("OnClick", function()
		local installed = isSyncInSync()
		local bgMode = (type(ns.GetBackgroundPriceMode) == "function" and ns.GetBackgroundPriceMode()) or "none"
		if installed and bgMode == "local" then
			return
		end
		if installed and bgMode ~= "local" then
			if type(ns.SetBackgroundPriceMode) == "function" then
				ns.SetBackgroundPriceMode("local")
			else
				if type(_G.MerchantMasterDB) ~= "table" then _G.MerchantMasterDB = {} end
				_G.MerchantMasterDB.backgroundPriceMode = "local"
				_G.MerchantMasterDB.useTSMPrices = false
				if type(ns.InvalidatePriceCache) == "function" then ns.InvalidatePriceCache() end
			end
			local app = ns.app
			if app and app.ui and app.ui.optSourceBtn and type(ns.CurrentSourceInfo) == "function" then
				app.ui.optSourceBtn:SetText("Price Source: " .. ns.CurrentSourceInfo().label)
			end
			UI.SyncSettings()
			if app and type(app.refresh) == "function" then app.refresh() end
			v2.retheme()
			return
		end
		revealDownloadRow()
	end)

	local stFeed = makeFs(statusCard, 10, "regular", "textBlue", "CENTER")
	stFeed:SetPoint("BOTTOMLEFT", statusCard, "BOTTOMLEFT", 14, 10)
	stFeed:SetPoint("BOTTOMRIGHT", statusCard, "BOTTOMRIGHT", -14, 10)
	if stFeed.SetWordWrap then stFeed:SetWordWrap(true) end
	stFeed:SetText("Public Feed: JustBenji/MerchantMaster-SnapshotData (tag: snapshots-live)")
	v2.stFeed = stFeed

	-- 2. Sync Health Summary Cards (fills dead canvas cleanly when In-Sync & Terminal collapsed)
	local healthRow = CreateFrame("Frame", nil, frame)
	healthRow:SetPoint("TOPLEFT", statusCard, "BOTTOMLEFT", 0, -10)
	healthRow:SetPoint("TOPRIGHT", statusCard, "BOTTOMRIGHT", 0, -10)
	healthRow:SetHeight(112)
	healthRow:Hide()
	v2.healthRow = healthRow
	v2.healthCards = {}
	local healthSpecs = {
		{ title = "Feed Cadence & Source", accent = "accentGreen" },
		{ title = "Market & Heatmap Coverage", accent = "accentBlue" },
		{ title = "Local Disk Footprint", accent = "accentOrange" },
	}
	for i, sp in ipairs(healthSpecs) do
		local c = createSurfaceCard(healthRow, "glass_r12", "cardBg")
		createCardTopAccent(c, sp.accent, 0.75)
		c.titleFs = makeFs(c, 11, "semibold", "textMuted", "LEFT")
		c.titleFs:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -12)
		c.titleFs:SetPoint("TOPRIGHT", c, "TOPRIGHT", -14, -12)
		c.titleFs:SetText(sp.title)
		c.valueFs = makeFs(c, 16, "semibold", "text", "LEFT")
		c.valueFs:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -34)
		c.valueFs:SetPoint("TOPRIGHT", c, "TOPRIGHT", -14, -34)
		c.valueFs:SetText("--")
		c.subFs = makeFs(c, 10, "regular", "textSecondary", "LEFT")
		c.subFs:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -60)
		c.subFs:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -14, 10)
		if c.subFs.SetJustifyV then c.subFs:SetJustifyV("TOP") end
		if c.subFs.SetWordWrap then c.subFs:SetWordWrap(true) end
		c.subFs:SetText("")
		v2.healthCards[i] = c
	end

	-- 2. Collapsed-by-default Terminal / Advanced Drawer (PowerShell & Linux/macOS CLI commands)
	local advToggleBtn = createButton(frame, "Terminal / Advanced >", 172, 24, {
		variant = "secondary",
		pill = true,
		fontSize = 10,
	})
	advToggleBtn:SetPoint("TOPLEFT", statusCard, "BOTTOMLEFT", 0, -10)
	v2.advToggleBtn = advToggleBtn

	local advHintFs = makeFs(frame, 10, "regular", "textMuted", "LEFT")
	advHintFs:SetPoint("LEFT", advToggleBtn, "RIGHT", 10, 0)
	advHintFs:SetText("Optional PowerShell / Terminal setup, preview, rebuild & uninstall commands")
	v2.advHintFs = advHintFs

	local advPanel = CreateFrame("Frame", nil, frame)
	advPanel:SetPoint("TOPLEFT", advToggleBtn, "BOTTOMLEFT", 0, -8)
	advPanel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	advPanel:Hide()
	v2.advPanel = advPanel

	local function makeCopyRowV2(card, yOff, labelText, btnVariant)
		local isPrimary = (btnVariant == "primary")
		local lbl = makeFs(card, 11, "semibold", isPrimary and "gold" or "textMuted")
		lbl:SetPoint("TOPLEFT", card, "TOPLEFT", 14, yOff)
		lbl:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, yOff)
		lbl:SetText(labelText)

		local btnW = isPrimary and 88 or 74
		local boxRight = isPrimary and -112 or -98
		local box = createSingleLineBox(card, 320, 24)
		box:SetPoint("TOPLEFT", card, "TOPLEFT", 14, yOff - 16)
		box:SetPoint("TOPRIGHT", card, "TOPRIGHT", boxRight, yOff - 16)

		local selBtn = createButton(card, isPrimary and "Copy / Select" or "Select", btnW, 24, {
			variant = btnVariant or "secondary",
			pill = isPrimary,
			fontSize = isPrimary and 10 or 11,
		})
		selBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, yOff - 16)
		selBtn:SetScript("OnClick", function()
			selectAllInBox(box)
			if v2.stFeed then
				v2.stFeed:SetText(ns.Theme.WrapPalColor("hexBlue", "Command highlighted - press Ctrl+C, then paste once into PowerShell / Terminal.", getPal()))
			end
		end)
		return box, selBtn, lbl
	end

	-- Left Column inside Advanced Panel: Windows CLI
	local winCard = createSurfaceCard(advPanel, "glass_r12", "cardBg")
	winCard:SetPoint("TOPLEFT", advPanel, "TOPLEFT", 0, 0)
	winCard:SetPoint("BOTTOMLEFT", advPanel, "BOTTOMLEFT", 0, 0)
	winCard:SetWidth(460)
	createCardTopAccent(winCard, "accentBlue", 0.85)
	v2.winCard = winCard

	local winTitle = makeFs(winCard, 13, "semibold", "text")
	winTitle:SetPoint("TOPLEFT", winCard, "TOPLEFT", 14, -8)
	winTitle:SetText("Windows Automatic GitHub Sync (PowerShell)")

	local winSub = makeFs(winCard, 10, "regular", "textSecondary")
	winSub:SetPoint("TOPLEFT", winCard, "TOPLEFT", 14, -24)
	winSub:SetPoint("TOPRIGHT", winCard, "TOPRIGHT", -14, -24)
	winSub:SetText("Requires Python 3.11+ (python.org or winget install Python.Python.3.12) - Zero API Key")

	local wSep = createSeparator(winCard)
	wSep:SetPoint("TOPLEFT", winCard, "TOPLEFT", 12, -40)
	wSep:SetPoint("TOPRIGHT", winCard, "TOPRIGHT", -12, -40)

	v2.winInstallBox, v2.winSelectBtn = makeCopyRowV2(winCard, -48, "1. Recommended - 1-Line Auto-Setup:", "primary")
	v2.winAltBox, v2.winAltSelectBtn = makeCopyRowV2(winCard, -94, "2. Fallback (if 'py' is not recognized):", "secondary")
	v2.winCheckBox, v2.winCheckBtn = makeCopyRowV2(winCard, -140, "3. Preview Missing Data (--check-only):", "secondary")
	v2.winRebuildBox, v2.winRebuildBtn = makeCopyRowV2(winCard, -186, "4. Rebuild Snapshot DB (--force):", "secondary")
	v2.winUninstallBox, v2.winUninstallBtn = makeCopyRowV2(winCard, -232, "5. Turn Off Background Sync (uninstall-task):", "secondary")

	local winNote = makeFs(winCard, 10, "regular", "textSecondary")
	winNote:SetPoint("TOPLEFT", winCard, "TOPLEFT", 14, -278)
	winNote:SetPoint("BOTTOMRIGHT", winCard, "BOTTOMRIGHT", -14, 8)
	if winNote.SetJustifyV then winNote:SetJustifyV("TOP") end
	if winNote.SetWordWrap then winNote:SetWordWrap(true) end
	winNote:SetText("Installs background scheduled sync (zero UAC prompt, 100-350 KB/hr deltas). Rebuild re-syncs local cache; Uninstall turns off scheduled sync cleanly.")
	v2.winNote = winNote

	-- Right Column inside Advanced Panel: Linux / Steam Deck & macOS CLI
	local unixCard = createSurfaceCard(advPanel, "glass_r12", "cardBg")
	unixCard:SetPoint("TOPLEFT", winCard, "TOPRIGHT", 10, 0)
	unixCard:SetPoint("TOPRIGHT", advPanel, "TOPRIGHT", 0, 0)
	unixCard:SetPoint("BOTTOMRIGHT", advPanel, "BOTTOMRIGHT", 0, 0)
	createCardTopAccent(unixCard, "accentBlue", 0.85)
	v2.unixCard = unixCard

	local unixTitle = makeFs(unixCard, 13, "semibold", "text")
	unixTitle:SetPoint("TOPLEFT", unixCard, "TOPLEFT", 14, -8)
	unixTitle:SetText("Linux / Steam Deck & macOS Auto-Sync")

	local unixMacBtn = createButton(unixCard, "macOS", 56, 18, { variant = "secondary", pill = true, fontSize = 10 })
	unixMacBtn:SetPoint("TOPRIGHT", unixCard, "TOPRIGHT", -12, -7)
	local unixLinuxBtn = createButton(unixCard, "Linux", 54, 18, { variant = "secondary", pill = true, fontSize = 10 })
	unixLinuxBtn:SetPoint("RIGHT", unixMacBtn, "LEFT", -4, 0)
	v2.unixOsMode = "linux"
	v2.unixLinuxBtn = unixLinuxBtn
	v2.unixMacBtn = unixMacBtn
	v2.unixOsBtns = { linux = unixLinuxBtn, macos = unixMacBtn }

	local unixSub = makeFs(unixCard, 10, "regular", "textSecondary")
	unixSub:SetPoint("TOPLEFT", unixCard, "TOPLEFT", 14, -24)
	unixSub:SetPoint("TOPRIGHT", unixCard, "TOPRIGHT", -14, -24)
	unixSub:SetText("Auto-detects Wine, Lutris, Steam Deck, Bottles & macOS - Zero API Key")

	local uSep = createSeparator(unixCard)
	uSep:SetPoint("TOPLEFT", unixCard, "TOPLEFT", 12, -40)
	uSep:SetPoint("TOPRIGHT", unixCard, "TOPRIGHT", -12, -40)

	v2.linuxInstallBox, v2.linuxSelectBtn = makeCopyRowV2(unixCard, -48, "1. Recommended (Linux / Steam Deck 1-Line Auto-Setup):", "primary")
	v2.macInstallBox, v2.macSelectBtn = makeCopyRowV2(unixCard, -94, "2. macOS 1-Line Auto-Setup:", "secondary")
	v2.linuxCheckBox, v2.linuxCheckBtn = makeCopyRowV2(unixCard, -140, "3. Preview Missing Data (--check-only):", "secondary")
	v2.linuxRebuildBox, v2.linuxRebuildBtn = makeCopyRowV2(unixCard, -186, "4. Rebuild Snapshot DB (--force):", "secondary")
	v2.linuxUninstallBox, v2.linuxUninstallBtn = makeCopyRowV2(unixCard, -232, "5. Turn Off Background Sync (uninstall-task):", "secondary")

	local unixNote = makeFs(unixCard, 10, "regular", "textSecondary")
	unixNote:SetPoint("TOPLEFT", unixCard, "TOPLEFT", 14, -278)
	unixNote:SetPoint("BOTTOMRIGHT", unixCard, "BOTTOMRIGHT", -14, 8)
	if unixNote.SetJustifyV then unixNote:SetJustifyV("TOP") end
	if unixNote.SetWordWrap then unixNote:SetWordWrap(true) end
	unixNote:SetText("Uses isolated ~/.local/bin/mm-snapshots with SHA256 verification. Feed: github.com/JustBenji/MerchantMaster-SnapshotData")
	v2.unixNote = unixNote

	local function syncUnixCommands()
		local CE = getCE()
		local cmds = (CE and CE.INSTALL_COMMANDS_V2) or {}
		local isMac = (v2.unixOsMode == "macos")
		if unixLinuxBtn.SetActive then unixLinuxBtn:SetActive(not isMac) end
		if unixMacBtn.SetActive then unixMacBtn:SetActive(isMac) end
		local checkCmd = isMac
			and (cmds.macosCheck or "python3 -m snapshot_builder pull-github --check-only")
			or (cmds.linuxCheck or "")
		local rebuildCmd = isMac and (cmds.macosRebuild or "") or (cmds.linuxRebuild or "")
		local uninstallCmd = isMac and (cmds.macosUninstall or "") or (cmds.linuxUninstall or "")
		if v2.linuxCheckBox and v2.linuxCheckBox.SetText then v2.linuxCheckBox:SetText(checkCmd) end
		if v2.linuxRebuildBox and v2.linuxRebuildBox.SetText then v2.linuxRebuildBox:SetText(rebuildCmd) end
		if v2.linuxUninstallBox and v2.linuxUninstallBox.SetText then v2.linuxUninstallBox:SetText(uninstallCmd) end
		if isMac then
			unixNote:SetText("Uses Python 3 snapshot_builder CLI on macOS (launchd background sync). Feed: github.com/JustBenji/MerchantMaster-SnapshotData")
		else
			unixNote:SetText("Uses isolated ~/.local/bin/mm-snapshots with SHA256 verification. Feed: github.com/JustBenji/MerchantMaster-SnapshotData")
		end
	end
	function v2.setUnixOsMode(osKey)
		v2.unixOsMode = (osKey == "macos") and "macos" or "linux"
		syncUnixCommands()
	end
	unixLinuxBtn:SetScript("OnClick", function() v2.setUnixOsMode("linux") end)
	unixMacBtn:SetScript("OnClick", function() v2.setUnixOsMode("macos") end)

	local function applyDrawerLayout()
		local open = v2.advExpanded == true
		local showHealth = (not open) and isSyncInSync()
		stTitle:ClearAllPoints()
		stBody:ClearAllPoints()
		stFeed:ClearAllPoints()
		advToggleBtn:ClearAllPoints()
		if open then
			statusCard:SetHeight(72)
			orbWrap:Hide()
			installBtn:Hide()
			updateAppBtn:Hide()
			stepRow:Hide()
			downloadRow:Hide()
			healthRow:Hide()
			stTitle:SetJustifyH("LEFT")
			applyFont(stTitle, 13, "semibold")
			stTitle:SetPoint("TOPLEFT", statusCard, "TOPLEFT", 14, -8)
			stTitle:SetPoint("TOPRIGHT", statusCard, "TOPRIGHT", -14, -8)
			stTitle:SetHeight(18)
			stBody:SetJustifyH("LEFT")
			stBody:SetPoint("TOPLEFT", statusCard, "TOPLEFT", 14, -26)
			stBody:SetPoint("TOPRIGHT", statusCard, "TOPRIGHT", -14, -26)
			stBody:SetHeight(20)
			stFeed:SetJustifyH("LEFT")
			stFeed:SetPoint("BOTTOMLEFT", statusCard, "BOTTOMLEFT", 14, 6)
			stFeed:SetPoint("BOTTOMRIGHT", statusCard, "BOTTOMRIGHT", -14, 6)
			advToggleBtn:SetPoint("TOPLEFT", statusCard, "BOTTOMLEFT", 0, -10)
			setButtonLabel(advToggleBtn, "Terminal / Advanced v")
			advPanel:Show()
		else
			statusCard:SetHeight(272)
			orbWrap:Show()
			installBtn:Show()
			stTitle:SetJustifyH("CENTER")
			applyFont(stTitle, 20, "semibold")
			stTitle:SetPoint("TOP", orbWrap, "BOTTOM", 0, -6)
			stTitle:SetSize(680, 26)
			stBody:SetJustifyH("CENTER")
			stBody:SetPoint("TOP", stTitle, "BOTTOM", 0, -4)
			stBody:SetSize(680, 26)
			stFeed:SetJustifyH("CENTER")
			stFeed:SetPoint("BOTTOMLEFT", statusCard, "BOTTOMLEFT", 14, 10)
			stFeed:SetPoint("BOTTOMRIGHT", statusCard, "BOTTOMRIGHT", -14, 10)
			if showHealth then
				healthRow:Show()
				advToggleBtn:SetPoint("TOPLEFT", healthRow, "BOTTOMLEFT", 0, -10)
			else
				healthRow:Hide()
				advToggleBtn:SetPoint("TOPLEFT", statusCard, "BOTTOMLEFT", 0, -10)
			end
			setButtonLabel(advToggleBtn, "Terminal / Advanced >")
			advPanel:Hide()
		end
	end

	advToggleBtn:SetScript("OnClick", function()
		v2.advExpanded = not v2.advExpanded
		v2.retheme()
	end)

	function v2.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		local halfW = max(320, floor((w - 10) / 2))
		winCard:SetWidth(halfW)
		if v2.healthCards and #v2.healthCards == 3 then
			local gap = 10
			local cw = max(180, floor((w - gap * 2) / 3))
			for i, c in ipairs(v2.healthCards) do
				c:ClearAllPoints()
				c:SetPoint("TOPLEFT", healthRow, "TOPLEFT", (i - 1) * (cw + gap), 0)
				c:SetSize(i == 3 and max(180, w - (cw + gap) * 2) or cw, 112)
			end
		end
	end

	local function tintOrb(colorKey, pal)
		local p = pal or getPal()
		local col = p[colorKey] or p.accentBlue or { 0.24, 0.64, 0.98 }
		local r, g, b = col[1] or 0.24, col[2] or 0.64, col[3] or 0.98
		if v2.orbHalo and v2.orbHalo.SetVertexColor then
			v2.orbHalo:SetVertexColor(r, g, b, 0.22)
		end
		if v2.orbRing and v2.orbRing.SetVertexColor then
			v2.orbRing:SetVertexColor(r, g, b, 0.48)
		end
		if v2.orbDot and v2.orbDot.SetVertexColor then
			v2.orbDot:SetVertexColor(r, g, b, 1.0)
		end
		if v2.heroAccentEntry then
			v2.heroAccentEntry.key = colorKey
		end
		if v2.heroAccent and v2.heroAccent.SetColorTexture then
			v2.heroAccent:SetColorTexture(r, g, b, 0.90)
		end
	end

	function v2.retheme()
		local CE = getCE()
		if not CE then return end
		local pal = getPal()
		applyDrawerLayout()
		local installed = isSyncInSync()
		local addonState = type(CE.GetAddonState) == "function" and CE.GetAddonState("MerchantMaster_Snapshots") or (installed and "loaded" or "absent")
		local bgMode = (type(ns.GetBackgroundPriceMode) == "function" and ns.GetBackgroundPriceMode()) or "none"
		if installed and v2._lastSys == nil and ns.Pricing and type(ns.Pricing.GetSnapshotSystemMeta) == "function" then
			v2._lastSys = ns.Pricing.GetSnapshotSystemMeta()
		end

		local statusTag
		if not installed then
			v2.updateAppBtn:Hide()
			v2.installBtn:SetWidth(168)
			if ns.snapshotCleared == true then
				tintOrb("accentBlue", pal)
				v2.stTitle:SetText(ns.Theme.WrapPalColor("hexBlue", "Database Cleared", pal))
				v2.stBody:SetText("Price data was cleared (add-on kept intact). Open MerchantMasterSync and click Sync Now, then type /reload in WoW.")
				setButtonLabel(v2.installBtn, "Download App")
				if v2.installBtn.SetVariant then v2.installBtn:SetVariant("secondary") end
				statusTag = ns.Theme.WrapPalColor("hexBlue", "Cleared - Click Sync Now", pal)
			elseif addonState == "unloaded" then
				tintOrb("accentOrange", pal)
				v2.stTitle:SetText(ns.Theme.WrapPalColor("hexWarning", "Restart WoW to Load", pal))
				v2.stBody:SetText("MerchantMaster_Snapshots is enabled on disk, but WoW needs a full game restart (not just /reload) to load a newly added pack.")
				setButtonLabel(v2.installBtn, "Download App")
				if v2.installBtn.SetVariant then v2.installBtn:SetVariant("secondary") end
				statusTag = ns.Theme.WrapPalColor("hexWarning", "Restart WoW Required", pal)
			elseif addonState == "disabled" then
				tintOrb("accentOrange", pal)
				v2.stTitle:SetText(ns.Theme.WrapPalColor("hexWarning", "Enable Pack in WoW", pal))
				v2.stBody:SetText("SnapshotData.lua is on disk, but MerchantMaster_Snapshots is unchecked in Esc -> AddOns. Check it and click Reload UI.")
				setButtonLabel(v2.installBtn, "Download App")
				if v2.installBtn.SetVariant then v2.installBtn:SetVariant("secondary") end
				statusTag = ns.Theme.WrapPalColor("hexWarning", "Unchecked in Esc -> AddOns", pal)
			else
				tintOrb("accentBlue", pal)
				v2.stTitle:SetText("MerchantMasterSync")
				v2.stBody:SetText("Hourly Auction House snapshots via GitHub (desktop app checks every 15m) - no API key, no terminal needed.")
				setButtonLabel(v2.installBtn, "Install")
				if v2.installBtn.SetVariant then v2.installBtn:SetVariant("primary") end
				statusTag = ns.Theme.WrapPalColor("hexBlue", "Ready to Install", pal)
			end
		else
			tintOrb("accentGreen", pal)
			v2.stTitle:SetText(ns.Theme.WrapPalColor("hexGreen", "In-Sync", pal))
			local sys = v2._lastSys
			local ds = v2._lastDiskSummary
			if sys and not ds and type(CE.CollectStorageSnapshot) == "function" then
				local st = CE.CollectStorageSnapshot({ useCache = true })
				ds = st and st.diskSummary or nil
				v2._lastDiskSummary = ds
			end
			local pollMin = (sys and tonumber(sys.intervalMin)) or 15
			local diskTotal = (ds and tonumber(ds.snapshotDiskTotalBytes)) or 0
			if sys then
				v2.stBody:SetText(format("Snapshots: %s  |  Disk: %s  |  Checks every %dm (hourly feed)  |  Last Sync: %s",
					CE.FormatInt(ds and ds.snapshotRuns or sys.totalRuns or 0), CE.FormatBytes(diskTotal), pollMin, CE.FormatTimestamp(ds and ds.exportedAt or sys.exportedAt)))
			else
				v2.stBody:SetText("Hourly Auction House snapshots via GitHub are in-sync (desktop app checks every 15m).")
			end
			if bgMode ~= "local" then
				v2.installBtn:SetWidth(214)
				setButtonLabel(v2.installBtn, "Use as Active Price Source")
				if v2.installBtn.SetVariant then v2.installBtn:SetVariant("primary") end
				statusTag = ns.Theme.WrapPalColor("hexGreen", "In-Sync", pal) .. "  |  " .. ns.Theme.WrapPalColor("hexWarning", "Click above to activate", pal)
			else
				v2.installBtn:SetWidth(196)
				setButtonLabel(v2.installBtn, "Active Price Source")
				if v2.installBtn.SetVariant then v2.installBtn:SetVariant("secondary") end
				statusTag = ns.Theme.WrapPalColor("hexGreen", "In-Sync (Active)", pal)
			end
			if not v2.advExpanded then
				v2.updateAppBtn:Show()
			else
				v2.updateAppBtn:Hide()
			end

			-- Populate 3 Sync Health Summary cards
			local econ = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().effectiveKey) or "Normal-Horde"
			local meta = ns.Pricing and type(ns.Pricing.GetSnapshotMeta) == "function" and ns.Pricing.GetSnapshotMeta(econ) or nil
			if v2.healthCards and #v2.healthCards == 3 then
				local c1, c2, c3 = v2.healthCards[1], v2.healthCards[2], v2.healthCards[3]
				c1.valueFs:SetText(bgMode == "local" and ns.Theme.WrapPalColor("hexGreen", "Active Source", pal) or ns.Theme.WrapPalColor("hexWarning", "Standby", pal))
				c1.subFs:SetText(format("Hourly GitHub feed | Checks every %dm\nLast export: %s",
					pollMin, sys and CE.FormatTimestamp(sys.exportedAt) or (meta and CE.FormatTimestamp(meta.updatedAt) or "Loaded")))
				local itemCount = (meta and tonumber(meta.itemCount)) or 0
				local heatCount = (meta and tonumber(meta.heatmapCount)) or 0
				local snapRuns = (sys and tonumber(sys.totalRuns)) or 0
				c2.valueFs:SetText(CE.FormatInt(itemCount) .. " items")
				c2.subFs:SetText(format("7x24 Heatmaps: %s | Snapshots: %s\nEconomy: %s",
					CE.FormatInt(heatCount), CE.FormatInt(snapRuns), tostring(econ)))
				c3.valueFs:SetText(sys and CE.FormatBytes(diskTotal) or "--")
				c3.subFs:SetText(sys and format("SQLite: %s | Export: %s\nRegion: %s",
					CE.FormatBytes(ds and ds.sqliteBytes or 0),
					CE.FormatBytes(ds and ds.exportBytes or 0),
					tostring(sys.region or "eu"):upper()) or "Snapshot pack loaded into WoW.")
			end
		end

		if not v2.advExpanded then
			if v2.showDownloadRow then
				v2.stepRow:Hide()
				v2.downloadRow:Show()
			elseif not installed and addonState ~= "disabled" and addonState ~= "unloaded" and not ns.snapshotCleared then
				v2.downloadRow:Hide()
				v2.stepRow:SetText("1. Click Install    ->    2. Download & open MerchantMasterSync    ->    3. Type /reload in WoW")
				v2.stepRow:Show()
			elseif installed then
				v2.downloadRow:Hide()
				v2.stepRow:SetText("Hourly GitHub feed; desktop app checks every 15m and updates prices automatically on /reload.")
				v2.stepRow:Show()
			else
				v2.downloadRow:Hide()
				v2.stepRow:Hide()
			end
		end

		v2.stFeed:SetText("Public Feed: JustBenji/MerchantMaster-SnapshotData (tag: snapshots-live)  |  " .. statusTag)
		v2.layout()
	end

	function v2.refresh()
		local CE = getCE()
		if not CE then return end
		local installed = isSyncInSync()
		local storage = installed and type(CE.CollectStorageSnapshot) == "function"
			and CE.CollectStorageSnapshot({ useCache = true }) or nil
		v2._lastDiskSummary = storage and storage.diskSummary or nil
		v2._lastSys = (storage and storage.sysMeta)
			or (installed and ns.Pricing and type(ns.Pricing.GetSnapshotSystemMeta) == "function"
				and ns.Pricing.GetSnapshotSystemMeta() or nil)

		local cmds = CE.INSTALL_COMMANDS_V2 or {}
		if v2.downloadUrlBox and v2.downloadUrlBox.SetText then
			v2.downloadUrlBox:SetText(cmds.desktopAppUrl or cmds.guideUrl or "")
		end
		if v2.winInstallBox and v2.winInstallBox.SetText then v2.winInstallBox:SetText(cmds.windows or "") end
		if v2.winAltBox and v2.winAltBox.SetText then v2.winAltBox:SetText(cmds.windowsAlt or "") end
		if v2.winCheckBox and v2.winCheckBox.SetText then v2.winCheckBox:SetText(cmds.windowsCheck or "") end
		if v2.winRebuildBox and v2.winRebuildBox.SetText then v2.winRebuildBox:SetText(cmds.windowsRebuild or "") end
		if v2.winUninstallBox and v2.winUninstallBox.SetText then v2.winUninstallBox:SetText(cmds.windowsUninstall or "") end
		if v2.linuxInstallBox and v2.linuxInstallBox.SetText then v2.linuxInstallBox:SetText(cmds.linux or "") end
		if v2.macInstallBox and v2.macInstallBox.SetText then v2.macInstallBox:SetText(cmds.macos or "") end
		syncUnixCommands()

		v2.retheme()
	end

	return v2
end

---------------------------------------------------------------------------------------------------
-- Sub-View 5: Settings (console_settings)
---------------------------------------------------------------------------------------------------

local function buildSettingsView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -34)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local sv = {
		frame = frame,
		checks = {},
		modeBtns = {},
		_dbFeedback = nil,
	}

	-- Top Category Card: Database Price Information (Manual | TSM Tool Sync | MerchantMasterSync)
	local dbPriceCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	dbPriceCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	dbPriceCard:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	dbPriceCard:SetHeight(176)
	createCardTopAccent(dbPriceCard, "accentBlue", 0.72)
	sv.dbPriceCard = dbPriceCard

	local dbPriceTitle = makeFs(dbPriceCard, 13, "semibold", "text")
	dbPriceTitle:SetPoint("TOPLEFT", dbPriceCard, "TOPLEFT", 14, -10)
	dbPriceTitle:SetText("Database Price Information")

	local dbPriceStatusFs = makeFs(dbPriceCard, 11, "semibold", "textMuted", "RIGHT")
	dbPriceStatusFs:SetPoint("TOPRIGHT", dbPriceCard, "TOPRIGHT", -14, -10)
	dbPriceStatusFs:SetWidth(260)
	dbPriceStatusFs:SetText("Active: Manual")
	sv.dbPriceStatusFs = dbPriceStatusFs

	local dbSep = createSeparator(dbPriceCard)
	dbSep:SetPoint("TOPLEFT", dbPriceCard, "TOPLEFT", 12, -32)
	dbSep:SetPoint("TOPRIGHT", dbPriceCard, "TOPRIGHT", -12, -32)

	local dbPriceFeedbackFs = makeFs(dbPriceCard, 11, "regular", "textSecondary", "LEFT")
	dbPriceFeedbackFs:SetPoint("TOPLEFT", dbPriceCard, "TOPLEFT", 14, -142)
	dbPriceFeedbackFs:SetPoint("TOPRIGHT", dbPriceCard, "TOPRIGHT", -222, -142)
	dbPriceFeedbackFs:SetHeight(24)
	if dbPriceFeedbackFs.SetJustifyV then dbPriceFeedbackFs:SetJustifyV("MIDDLE") end
	dbPriceFeedbackFs:SetText("Only one database price source is active at a time.")
	sv.dbPriceFeedbackFs = dbPriceFeedbackFs

	local openSyncTabBtn = createButton(dbPriceCard, "Open MerchantMasterSync ->", 196, 24, {
		variant = "primary",
		pill = true,
		fontSize = 11,
	})
	openSyncTabBtn:SetPoint("TOPRIGHT", dbPriceCard, "TOPRIGHT", -14, -140)
	openSyncTabBtn:Hide()
	openSyncTabBtn:SetScript("OnClick", function()
		if ns.app and type(ns.app.setTab) == "function" then
			ns.app.setTab("console_setup2")
		else
			UI.Show("console_setup2")
		end
	end)
	sv.openSyncTabBtn = openSyncTabBtn

	local function syncDbPriceMode()
		local pal = getPal()
		local mode = (type(ns.GetBackgroundPriceMode) == "function" and ns.GetBackgroundPriceMode()) or "none"
		for k, btn in pairs(sv.modeBtns) do
			if btn and type(btn.SetActive) == "function" then
				btn:SetActive(k == mode)
			end
		end
		if mode == "local" then
			if isSyncInSync() then
				dbPriceStatusFs:SetText(ns.Theme.WrapPalColor("hexGreen", "Active: MerchantMasterSync", pal))
			else
				dbPriceStatusFs:SetText(ns.Theme.WrapPalColor("hexWarning", "MerchantMasterSync (Not Synced)", pal))
			end
		elseif mode == "tsm" then
			if isTSMToolInstalled() then
				dbPriceStatusFs:SetText(ns.Theme.WrapPalColor("hexGreen", "Active: TSM Tool Sync", pal))
			else
				dbPriceStatusFs:SetText(ns.Theme.WrapPalColor("hexWarning", "Error: TSM Tool Missing", pal))
			end
		else
			dbPriceStatusFs:SetText(ns.Theme.WrapPalColor("hexMuted", "Active: Manual", pal))
		end

		if sv._dbFeedback then
			local hk = (sv._dbFeedback.kind == "danger" and "hexDanger")
				or (sv._dbFeedback.kind == "warning" and "hexWarning")
				or "hexGreen"
			dbPriceFeedbackFs:SetText(ns.Theme.WrapPalColor(hk, sv._dbFeedback.text, pal))
			if sv._dbFeedback.showSyncLink then
				openSyncTabBtn:Show()
			else
				openSyncTabBtn:Hide()
			end
		else
			dbPriceFeedbackFs:SetText("Only one database price source is active at a time.")
			openSyncTabBtn:Hide()
		end
	end
	sv.syncDbPriceMode = syncDbPriceMode

	do
		local dbModeDefs = {
			{
				key = "none",
				y = -42,
				label = "Manual",
				desc = "Pull in the actual price data",
			},
			{
				key = "tsm",
				y = -72,
				label = "TSM Tool Sync",
				desc = "Pull in the latest price data by TSM (Refresh is 1x per hour)",
			},
			{
				key = "local",
				y = -102,
				label = "MerchantMasterSync",
				desc = "Hourly Auction House snapshots + historical data via GitHub (desktop app checks every 15m)",
			},
		}
		for _, def in ipairs(dbModeDefs) do
			local btn = createButton(dbPriceCard, def.label, 168, 24, {
				variant = "secondary",
				pill = true,
				fontSize = 11,
			})
			btn:SetPoint("TOPLEFT", dbPriceCard, "TOPLEFT", 14, def.y)

			local descFs = makeFs(dbPriceCard, 11, "regular", "textSecondary", "LEFT")
			descFs:SetPoint("TOPLEFT", btn, "TOPRIGHT", 14, 0)
			descFs:SetPoint("TOPRIGHT", dbPriceCard, "TOPRIGHT", -14, def.y)
			descFs:SetHeight(24)
			if descFs.SetJustifyV then descFs:SetJustifyV("MIDDLE") end
			descFs:SetText(def.desc)

			local modeKey = def.key
			btn:SetScript("OnClick", function()
				if modeKey == "tsm" and not isTSMToolInstalled() then
					sv._dbFeedback = {
						kind = "danger",
						text = "Error: TSM tool is not installed. Install TradeSkillMaster + TSM Desktop App and /reload.",
						showSyncLink = false,
					}
					syncDbPriceMode()
					return
				end
				if modeKey == "local" and not isSyncInSync() then
					sv._dbFeedback = {
						kind = "warning",
						text = "MerchantMasterSync is not in-sync yet. Open the MerchantMasterSync tab to install and sync first.",
						showSyncLink = true,
					}
					syncDbPriceMode()
					return
				end

				sv._dbFeedback = nil
				if type(ns.SetBackgroundPriceMode) == "function" then
					ns.SetBackgroundPriceMode(modeKey)
				else
					if type(_G.MerchantMasterDB) ~= "table" then _G.MerchantMasterDB = {} end
					_G.MerchantMasterDB.backgroundPriceMode = modeKey
					_G.MerchantMasterDB.useTSMPrices = (modeKey == "tsm")
					if type(ns.InvalidatePriceCache) == "function" then
						ns.InvalidatePriceCache()
					end
				end
				local app = ns.app
				if app and app.ui and app.ui.optSourceBtn and type(ns.CurrentSourceInfo) == "function" then
					app.ui.optSourceBtn:SetText("Price Source: " .. ns.CurrentSourceInfo().label)
				end
				if state.setupV2View and type(state.setupV2View.retheme) == "function" then
					state.setupV2View.retheme()
				end
				UI.SyncSettings()
				if app and type(app.refresh) == "function" then
					app.refresh()
				end
			end)
			sv.modeBtns[modeKey] = btn
		end
	end

	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -184)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(500)
	sv.leftCard = leftCard

	local leftTitle = makeFs(leftCard, 13, "semibold", "text")
	leftTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -12)
	leftTitle:SetText("General, Market & Pricing Settings")

	local econBtn = createButton(leftCard, "Economy: --", 220, 24, { dropdown = true, fontSize = 11 })
	econBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -40)
	econBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	econBtn:SetScript("OnClick", function(self, mouseBtn)
		if ns.app and type(ns.app.cycleEconomy) == "function" then
			ns.app.cycleEconomy(mouseBtn, self)
		end
		UI.SyncSettings()
	end)
	attachTooltip(econBtn, "Active Economy", {
		"Switches between Auto-detected realm/faction and any specific Classic Forever economy (Normal, PvP, RP, Hardcore x Horde/Alliance).",
		"Right-click to reset back to Auto.",
	})

	local sourceBtn = createButton(leftCard, "Price Source: --", 220, 24, { dropdown = true, fontSize = 11 })
	sourceBtn:SetPoint("LEFT", econBtn, "RIGHT", 8, 0)
	sourceBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	sourceBtn:SetScript("OnClick", function(self, mouseBtn)
		if not _G.MerchantMasterDB then return end
		local app = ns.app
		local function applySrc(pickedKey)
			_G.MerchantMasterDB.priceSource = pickedKey
			if ns.InvalidatePriceCache then ns.InvalidatePriceCache() end
			if app and app.ui and app.ui.optSourceBtn and ns.CurrentSourceInfo then
				app.ui.optSourceBtn:SetText("Price Source: " .. ns.CurrentSourceInfo().label)
			end
			if app and app.refresh then app.refresh() end
			UI.SyncSettings()
		end
		if mouseBtn == "RightButton" then
			applySrc("auto")
		else
			local avail = (ns.GetAvailablePriceSources and ns.GetAvailablePriceSources()) or ns.PRICE_SOURCES or {}
			local curKey = (ns.GetEffectivePriceSource and ns.GetEffectivePriceSource()) or _G.MerchantMasterDB.priceSource or "auto"
			local T = getTheme()
			if T and T.OpenDropDown then
				T.OpenDropDown(self, avail, curKey, applySrc, 210)
			end
		end
	end)
	attachTooltip(sourceBtn, "Primary Price Source", function()
		if hasSnapshotsAny() then
			return {
				"Controls whether MerchantMaster prefers Local Snapshot, Live AH Scans, or newest-timestamp Auto selection.",
				"Right-click to reset to Auto.",
			}
		end
		return {
			"Controls which Live AH price source MerchantMaster uses for crafting and resale calculations.",
			"Right-click to reset to Auto.",
		}
	end)

	local lSep = createSeparator(leftCard)
	lSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, -74)
	lSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -74)

	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	sv.rightCard = rightCard

	local rightTitle = makeFs(rightCard, 13, "semibold", "text")
	rightTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -12)
	rightTitle:SetText("Crafting & Shopping Scope + Tooltips")

	local rSep = createSeparator(rightCard)
	rSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -38)
	rSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -38)

	local function addCheck(hostCard, yOff, label, tipTitle, tipLines, getFn, setFn)
		local cb = createCheck(hostCard, label, 11, function(_, on)
			if not _G.MerchantMasterDB then _G.MerchantMasterDB = {} end
			setFn(on)
			UI.SyncSettings()
		end)
		cb:SetPoint("TOPLEFT", hostCard, "TOPLEFT", 14, yOff)
		if cb.label and cb.label.SetPoint then
			if cb.label.ClearAllPoints then cb.label:ClearAllPoints() end
			cb.label:SetPoint("TOPLEFT", cb, "TOPRIGHT", 6, 0)
			cb.label:SetPoint("TOPRIGHT", hostCard, "TOPRIGHT", -14, yOff)
			if cb.label.SetHeight then cb.label:SetHeight(20) end
			if cb.label.SetJustifyV then cb.label:SetJustifyV("MIDDLE") end
		end
		cb._get = getFn
		if tipTitle then
			attachTooltip(cb, tipTitle, tipLines)
		end
		sv.checks[#sv.checks + 1] = cb
		return cb
	end

	-- Left card: General, Market & Pricing checkboxes
	local minimapCheck = addCheck(leftCard, -86, "Show the minimap button",
		"Minimap Button", {
			"Shows or hides the MerchantMaster minimap icon (/mm minimap).",
		},
		function() return not (_G.MerchantMasterDB and _G.MerchantMasterDB.minimap and _G.MerchantMasterDB.minimap.hide) end,
		function(on)
			if ns.app and type(ns.app.setMinimapShown) == "function" then
				ns.app.setMinimapShown(on)
				return
			end
			_G.MerchantMasterDB.minimap = _G.MerchantMasterDB.minimap or {}
			_G.MerchantMasterDB.minimap.hide = not on
			local LDBI = _G.LibStub and _G.LibStub("LibDBIcon-1.0", true)
			if LDBI then
				if on then LDBI:Show(ADDON) else LDBI:Hide(ADDON) end
			end
		end)

	local autoOpenAhCheck = addCheck(leftCard, -114, "Open automatically with the Auction House",
		"Auto-Open at Auction House", {
			"When checked, opening the Auction House automatically opens MerchantMaster's main window.",
		},
		function()
			if ns.app and type(ns.app.isAutoOpenAtAHDisabled) == "function" then
				return not ns.app.isAutoOpenAtAHDisabled()
			end
			return not (_G.MerchantMasterDB and (_G.MerchantMasterDB.autoOpenAtAH == false or _G.MerchantMasterDB.hideWithAH == true))
		end,
		function(on)
			if ns.app and type(ns.app.setAutoOpenAtAHDisabled) == "function" then
				ns.app.setAutoOpenAtAHDisabled(not on)
				return
			end
			_G.MerchantMasterDB.hideWithAH = not on
			_G.MerchantMasterDB.autoOpenAtAH = on
			if ns.app and ns.app.ui and ns.app.ui.hideWithAH then ns.app.ui.hideWithAH:SetChecked(not on) end
			if ns.app and ns.app.ui and ns.app.ui.dashOnboardNoAutoOpenCheck then ns.app.ui.dashOnboardNoAutoOpenCheck:SetChecked(not on) end
		end)

	addCheck(leftCard, -142, "Deduct 5% Auction House cut from Crafting Profit",
		"5% AH Cut Deduction", {
			"Subtracts the standard 5% faction Auction House consignment fee from calculated crafting and resale profits.",
		},
		function() return not _G.MerchantMasterDB or _G.MerchantMasterDB.applyAHCut ~= false end,
		function(on)
			if ns.app and type(ns.app.setApplyAHCut) == "function" then
				ns.app.setApplyAHCut(on)
				return
			end
			_G.MerchantMasterDB.applyAHCut = on
			if ns.app and ns.app.refresh then ns.app.refresh() end
		end)

	local coldFilterCheck = addCheck(leftCard, -170, "Leveling guide: Smart filter skips cold items (< 0.05x Hotness)",
		"Leveling guide: Smart filter skips cold items", {
			"When checked, Professor Leveling Smart mode skips Cold (< 0.05x Hotness) crafts from AH resale valuation and falls back to Vendor/DE.",
			"Uncheck to permit a small demand-capped AH resale allowance on Cold leveling crafts.",
		},
		function() return not _G.MerchantMasterDB or _G.MerchantMasterDB.smartFilterColdItems ~= false end,
		function(on)
			if ns.app and type(ns.app.setSmartFilterColdItems) == "function" then
				ns.app.setSmartFilterColdItems(on)
				return
			end
			_G.MerchantMasterDB.smartFilterColdItems = on
			if ns.MP and ns.MP.InvalidateSolveCache then ns.MP.InvalidateSolveCache() end
			if ns.app and ns.app.refresh then ns.app.refresh() end
		end)

	local masterSoundCheck = addCheck(leftCard, -198, "Enable MerchantMaster sounds (Master)",
		"Master Sound Toggle", {
			"Turns all MerchantMaster race voice lines and UI sounds on or off.",
			"Syncs with Blizzard AddOn Settings and Console -> Sounds (/mm sounds).",
		},
		function()
			if ns.Sounds and type(ns.Sounds.IsEnabled) == "function" then
				return ns.Sounds.IsEnabled() == true
			end
			return not (_G.MerchantMasterDB and _G.MerchantMasterDB.soundEnabled == false)
		end,
		function(on)
			if ns.Sounds and type(ns.Sounds.SetEnabled) == "function" then
				ns.Sounds.SetEnabled(on)
			else
				_G.MerchantMasterDB.soundEnabled = on
			end
		end)

	addCheck(leftCard, -226, "Include Equipment in All Items (~13,000 items)",
		"All Items: Include Equipment", {
			"Off (default): skips loading ~13,000 Armory & AH equipment items for much faster database loads.",
			"On: includes all weapons and armor in the All Items table.",
		},
		function()
			if ns.AllItemsModel and type(ns.AllItemsModel.IsEquipmentIncluded) == "function" then
				return ns.AllItemsModel.IsEquipmentIncluded()
			end
			return _G.MerchantMasterDB and _G.MerchantMasterDB.includeEquipmentInAllItems == true
		end,
		function(on)
			if ns.AllItemsModel and type(ns.AllItemsModel.SetEquipmentIncluded) == "function" then
				ns.AllItemsModel.SetEquipmentIncluded(on)
			else
				_G.MerchantMasterDB.includeEquipmentInAllItems = (on == true)
			end
			if ns.AllItems and type(ns.AllItems.Refresh) == "function" then
				pcall(ns.AllItems.Refresh)
			end
			if ns.app and ns.app.refresh then ns.app.refresh() end
		end)

	local mailShortcutBtn = createButton(leftCard, "Mail Recipients ->", 156, 24, { variant = "secondary", fontSize = 11 })
	mailShortcutBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -258)
	mailShortcutBtn:SetScript("OnClick", function()
		if ns.app and type(ns.app.setTab) == "function" then
			ns.app.setTab("console_mail")
		else
			UI.Show("console_mail")
		end
	end)
	attachTooltip(mailShortcutBtn, "Mail Recipients & Safety", {
		"Configure per-economy Bank, Investment Storage, Auction, Main Crafter, Writ Dump, and Profession mail recipients.",
		"Customize mailbox quick-pick buttons and the unsaved-recipient confirmation popup.",
	})

	local tooltipShortcutBtn = createButton(leftCard, "Tooltip Setup ->", 132, 24, { variant = "secondary", fontSize = 11 })
	tooltipShortcutBtn:SetPoint("LEFT", mailShortcutBtn, "RIGHT", 6, 0)
	tooltipShortcutBtn:SetScript("OnClick", function()
		if ns.app and type(ns.app.setTab) == "function" then
			ns.app.setTab("console_tooltips")
		else
			UI.Show("console_tooltips")
		end
	end)
	attachTooltip(tooltipShortcutBtn, "Tooltip Setup", {
		"Customize item tooltip sections, price format, modifier key, and preview live examples.",
	})

	local soundsShortcutBtn = createButton(leftCard, "Sounds ->", 96, 24, { variant = "secondary", fontSize = 11 })
	soundsShortcutBtn:SetPoint("LEFT", tooltipShortcutBtn, "RIGHT", 6, 0)
	soundsShortcutBtn:SetScript("OnClick", function()
		if ns.app and type(ns.app.setTab) == "function" then
			ns.app.setTab("console_sounds")
		else
			UI.Show("console_sounds")
		end
	end)
	attachTooltip(soundsShortcutBtn, "Sounds & Race Voices", {
		"Configure WoW Classic race voice lines (align with theme or fixed race), gender, UI sounds, and audition the live soundboard.",
	})

	local currencyShortcutBtn = createButton(leftCard, "Currency Display ->", 168, 24, { variant = "secondary", fontSize = 11 })
	currencyShortcutBtn:SetPoint("TOPLEFT", mailShortcutBtn, "BOTTOMLEFT", 0, -6)
	currencyShortcutBtn:SetScript("OnClick", function()
		if ns.app and type(ns.app.setTab) == "function" then
			ns.app.setTab("console_currency")
		else
			UI.Show("console_currency")
		end
	end)
	attachTooltip(currencyShortcutBtn, "Currency Display Settings", {
		"Customize currency colors (Market Green/Red, Gold/Silver/Copper, White/Black), g/s/c vs coin icons, zero-padded formats, custom patterns, and per-section overrides.",
	})

	local leftNote = makeFs(leftCard, 11, "regular", "textSecondary")
	leftNote:SetPoint("BOTTOMLEFT", leftCard, "BOTTOMLEFT", 14, 14)
	leftNote:SetPoint("BOTTOMRIGHT", leftCard, "BOTTOMRIGHT", -14, 14)
	if leftNote.SetWordWrap then leftNote:SetWordWrap(true) end
	leftNote:SetText("All settings sync with Interface -> AddOns -> MerchantMaster. See 'Addon UI' for themes, 'Sounds' for race voices, and 'Data & Maintenance' for cleanup.")

	-- Right card: Inventory, Character & Item Tooltip checkboxes
	addCheck(rightCard, -50, "Include items in mail (Crafting / Crates / Shopping)",
		"Crafting & Shopping: Include Mail", {
			"Counts materials sitting in your cached mailbox when computing Crafting, Crates, and Shopping List gaps.",
			"Analytics, Wealth, Stock Portfolio, and Tooltips always count every character's bags, bank, and mail automatically.",
		},
		function() return not _G.MerchantMasterDB or _G.MerchantMasterDB.includeMail ~= false end,
		function(on)
			if ns.app and type(ns.app.setIncludeMail) == "function" then
				ns.app.setIncludeMail(on)
				return
			end
			_G.MerchantMasterDB.includeMail = on
			if ns.app and ns.app.mapPinsProvider and type(ns.app.mapPinsProvider.OnEvent) == "function" then
				ns.app.mapPinsProvider.OnEvent("HOST_CONTEXT_CHANGED")
			end
			if ns.app then
				if ns.app.invalidateRecipeStats then ns.app.invalidateRecipeStats("ownership") end
				if ns.app.ui and ns.app.ui.includeMail then ns.app.ui.includeMail:SetChecked(on) end
				if ns.app.refresh then ns.app.refresh() end
			end
		end)

	addCheck(rightCard, -82, "Include items in bank (Crafting / Crates / Shopping)",
		"Crafting & Shopping: Include Bank", {
			"Counts items stored in your personal bank when calculating Crafting, Crates, and Shopping List materials.",
			"Analytics, Wealth, Stock Portfolio, and Tooltips always count every character's bags, bank, and mail automatically.",
		},
		function() return not _G.MerchantMasterDB or _G.MerchantMasterDB.includeBank ~= false end,
		function(on)
			if ns.app and type(ns.app.setIncludeBank) == "function" then
				ns.app.setIncludeBank(on)
				return
			end
			_G.MerchantMasterDB.includeBank = on
			if ns.app and ns.app.mapPinsProvider and type(ns.app.mapPinsProvider.OnEvent) == "function" then
				ns.app.mapPinsProvider.OnEvent("HOST_CONTEXT_CHANGED")
			end
			if ns.app then
				if ns.app.invalidateRecipeStats then ns.app.invalidateRecipeStats("ownership") end
				if ns.app.ui and ns.app.ui.includeBank then ns.app.ui.includeBank:SetChecked(on) end
				if ns.app.refresh then ns.app.refresh() end
			end
		end)

	addCheck(rightCard, -114, "Include items on alts (Crafting / Crates / Shopping)",
		"Crafting & Shopping: Include Alts", {
			"Counts materials across your other characters in the same economy when planning Crafting, Crates, and Shopping List purchases.",
			"Analytics, Wealth, Stock Portfolio, and Tooltips always include every character's bags, bank, and mail even when this is off.",
		},
		function() return _G.MerchantMasterDB and _G.MerchantMasterDB.includeAlts == true end,
		function(on)
			if ns.app and type(ns.app.setIncludeAlts) == "function" then
				ns.app.setIncludeAlts(on)
				return
			end
			_G.MerchantMasterDB.includeAlts = on
			if ns.app and ns.app.mapPinsProvider and type(ns.app.mapPinsProvider.OnEvent) == "function" then
				ns.app.mapPinsProvider.OnEvent("HOST_CONTEXT_CHANGED")
			end
			if ns.app then
				if ns.app.invalidateRecipeStats then ns.app.invalidateRecipeStats("ownership") end
				if ns.app.ui and ns.app.ui.includeAlts then ns.app.ui.includeAlts:SetChecked(on) end
				if ns.app.refresh then ns.app.refresh() end
			end
		end)

	addCheck(rightCard, -146, "Craftable Now: include recipes learned on all characters",
		"All-Character Craft Scope", {
			"When filtering to Known Recipes ('Craftable Now'), shows recipes learned on any alt in your active economy and labels which alt crafts them.",
		},
		function() return _G.MerchantMasterDB and _G.MerchantMasterDB.craftableAllChars == true end,
		function(on)
			if ns.app and ns.app.setCraftableAllChars then ns.app.setCraftableAllChars(on) end
		end)

	local rTipSep = createSeparator(rightCard)
	rTipSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -176)
	rTipSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -176)

	local rTipTitle = makeFs(rightCard, 11, "semibold", "textMuted")
	rTipTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -186)
	rTipTitle:SetText("QUICK HOVER TOOLTIPS (FULL OPTIONS IN TOOLTIP SETUP)")

	addCheck(rightCard, -206, "Show Waylaid Crate cost & reputation tooltip on hover",
		"Waylaid Crate Tooltips", {
			"Adds cheapest fill options, Shopping List cost, and reputation/favor reward details when hovering Waylaid Crates.",
		},
		function() return ns.IsCrateTooltipEnabled and ns.IsCrateTooltipEnabled() == true end,
		function(on)
			if ns.app and ns.app.setCrateTooltips then ns.app.setCrateTooltips(on) end
		end)

	addCheck(rightCard, -236, "Show Craft Cost in item tooltips",
		"Tooltip: Craft Cost", {
			"Shows reagent craft cost for known/catalog items right inside WoW item hover tooltips.",
		},
		function() return ns.IsTooltipCraftCostEnabled and ns.IsTooltipCraftCostEnabled() == true end,
		function(on)
			if ns.app and ns.app.setTooltipCraftCost then ns.app.setTooltipCraftCost(on) end
		end)

	addCheck(rightCard, -266, "Show Disenchant Value in item tooltips",
		"Tooltip: Disenchant Value", {
			"Shows expected Disenchant value for BoE/BoP gear inside WoW item hover tooltips.",
		},
		function() return ns.IsTooltipDEValueEnabled and ns.IsTooltipDEValueEnabled() == true end,
		function(on)
			if ns.app and ns.app.setTooltipDEValue then ns.app.setTooltipDEValue(on) end
		end)

	sv.ahTabsModeBtns = {}
	local ahTabsModeDescMap = {
		full = "Fully Show: Separate MM Sell, MM Buy, MM Cancel & Buying List bottom tabs.",
		short = "Short (1x MM): Single MM tab opens a chooser screen for Buy, Sell, or Cancel.",
		none = "None: Hides all MerchantMaster Auction House bottom tabs cleanly.",
	}

	local rAhSep = createSeparator(rightCard)
	rAhSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -296)
	rAhSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -296)

	local rAhTitle = makeFs(rightCard, 11, "semibold", "textMuted")
	rAhTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -306)
	rAhTitle:SetText("AUCTION HOUSE TABS")

	local ahTabsModeDescFs = makeFs(rightCard, 11, "regular", "textSecondary", "LEFT")
	ahTabsModeDescFs:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -354)
	ahTabsModeDescFs:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -354)
	ahTabsModeDescFs:SetHeight(18)
	if ahTabsModeDescFs.SetWordWrap then ahTabsModeDescFs:SetWordWrap(false) end
	sv.ahTabsModeDescFs = ahTabsModeDescFs

	do
		local ahTabModeDefs = {
			{
				key = "full",
				label = "Fully Show",
				tips = {
					"Shows separate bottom tabs for MM Sell, MM Buy, MM Cancel, and Buying List at the Auction House.",
				},
			},
			{
				key = "short",
				label = "Short (1x MM)",
				tips = {
					"Shows a single compact 'MM' tab at the Auction House.",
					"Clicking 'MM' opens the MerchantMaster Hub screen to pick MM Buy, MM Sell, or MM Cancel.",
				},
			},
			{
				key = "none",
				label = "None",
				tips = {
					"Hides all MerchantMaster Auction House bottom tabs while keeping Blizzard tabs clean.",
				},
			},
		}
		local prevAhBtn = nil
		for idx, def in ipairs(ahTabModeDefs) do
			local modeKey = def.key
			local btn = createButton(rightCard, def.label, 128, 24, {
				variant = "secondary",
				pill = true,
				fontSize = 11,
			})
			if idx == 1 then
				btn:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -324)
			else
				btn:SetPoint("LEFT", prevAhBtn, "RIGHT", 6, 0)
			end
			btn:SetScript("OnClick", function()
				if ns.AHChrome and type(ns.AHChrome.SetAHTabsMode) == "function" then
					ns.AHChrome.SetAHTabsMode(modeKey)
				else
					if type(_G.MerchantMasterDB) ~= "table" then _G.MerchantMasterDB = {} end
					_G.MerchantMasterDB.ahTabsMode = modeKey
				end
				UI.SyncSettings()
			end)
			attachTooltip(btn, "Auction House Tabs: " .. def.label, def.tips)
			sv.ahTabsModeBtns[modeKey] = btn
			prevAhBtn = btn
		end
	end

	local rightNote = makeFs(rightCard, 11, "regular", "textSecondary")
	rightNote:SetPoint("BOTTOMLEFT", rightCard, "BOTTOMLEFT", 14, 14)
	rightNote:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)
	if rightNote.SetWordWrap then rightNote:SetWordWrap(true) end
	rightNote:SetText("Include Mail/Bank/Alts apply only to Crafting, Crates & Shopping List. Analytics, Wealth, Stock Portfolio & Tooltips always count every character's bags, bank, and mail even when Preset Mail Characters is empty.")

	state.settingsControls = {
		dbPriceCard = dbPriceCard,
		modeBtns = sv.modeBtns,
		dbPriceStatusFs = dbPriceStatusFs,
		dbPriceFeedbackFs = dbPriceFeedbackFs,
		openSyncTabBtn = openSyncTabBtn,
		econBtn = econBtn,
		sourceBtn = sourceBtn,
		minimapCheck = minimapCheck,
		autoOpenAhCheck = autoOpenAhCheck,
		coldFilterCheck = coldFilterCheck,
		masterSoundCheck = masterSoundCheck,
		mailShortcutBtn = mailShortcutBtn,
		tooltipShortcutBtn = tooltipShortcutBtn,
		soundsShortcutBtn = soundsShortcutBtn,
		currencyShortcutBtn = currencyShortcutBtn,
		ahTabsModeBtns = sv.ahTabsModeBtns,
		ahTabsModeDescFs = ahTabsModeDescFs,
		checks = sv.checks,
	}

	function sv.sync()
		syncDbPriceMode()
		local econLabel = (ns.CurrentEconomyInfo and ns.CurrentEconomyInfo().buttonLabel) or "Normal-Horde"
		local srcLabel = (ns.CurrentSourceInfo and ns.CurrentSourceInfo().label) or "Auto"
		setButtonLabel(econBtn, "Economy: " .. econLabel)
		setButtonLabel(sourceBtn, "Price Source: " .. srcLabel)
		local ahMode = (ns.AHChrome and type(ns.AHChrome.GetAHTabsMode) == "function" and ns.AHChrome.GetAHTabsMode())
			or (_G.MerchantMasterDB and (_G.MerchantMasterDB.ahTabsMode == "short" or _G.MerchantMasterDB.ahTabsMode == "none") and _G.MerchantMasterDB.ahTabsMode)
			or "full"
		for k, btn in pairs(sv.ahTabsModeBtns) do
			if btn and type(btn.SetActive) == "function" then
				btn:SetActive(k == ahMode)
			end
		end
		if ahTabsModeDescFs then
			ahTabsModeDescFs:SetText(ahTabsModeDescMap[ahMode] or ahTabsModeDescMap.full)
		end
		for _, cb in ipairs(sv.checks) do
			if cb.SetChecked and cb._get then
				cb:SetChecked(cb._get() == true)
			end
		end
	end

	function sv.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		local leftW = max(420, floor((w - 10) * 0.50))
		leftCard:SetWidth(leftW)
		local btnW = max(140, floor((leftW - 36) / 2))
		econBtn:SetWidth(btnW)
		sourceBtn:SetWidth(max(140, leftW - 36 - btnW))
		local shortcutSpace = leftW - 40
		local mailW = min(176, max(142, floor(shortcutSpace * 0.42)))
		local sndW = min(110, max(86, floor(shortcutSpace * 0.24)))
		local ttW = min(168, max(118, shortcutSpace - mailW - sndW))
		mailShortcutBtn:SetWidth(mailW)
		tooltipShortcutBtn:SetWidth(ttW)
		soundsShortcutBtn:SetWidth(sndW)
		currencyShortcutBtn:SetWidth(max(156, mailW))
		local rightW = max(360, w - leftW - 10)
		local pillW = max(90, floor((rightW - 40) / 3))
		for _, btn in pairs(sv.ahTabsModeBtns) do
			if btn and btn.SetWidth then btn:SetWidth(pillW) end
		end
		if leftNote and leftNote.SetShown then
			local lcH = (leftCard.GetHeight and leftCard:GetHeight()) or 0
			leftNote:SetShown(lcH <= 0 or lcH >= 345)
		end
		if rightNote and rightNote.SetShown then
			local rcH = (rightCard.GetHeight and rightCard:GetHeight()) or 0
			rightNote:SetShown(rcH <= 0 or rcH >= 420)
		end
	end

	function sv.refresh()
		sv.sync()
	end

	return sv
end

---------------------------------------------------------------------------------------------------
-- Sub-View 6: Mail Recipients & Send Safety Net (console_mail)
---------------------------------------------------------------------------------------------------

local function buildMailView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -34)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local mv = {
		frame = frame,
		inputs = {},
		pickBtns = {},
		coreRows = {},
		profCells = {},
		previewChips = {},
		syncing = false,
	}

	local function getMH()
		return type(ns.MailHelper) == "table" and ns.MailHelper or nil
	end

	local function getActiveEconLabel()
		if type(ns.CurrentEconomyInfo) == "function" then
			local info = ns.CurrentEconomyInfo()
			if type(info) == "table" and type(info.key) == "string" and info.key ~= "" then
				return info.key
			end
		end
		if type(ns.DetectActiveEconomy) == "function" then
			local e = ns.DetectActiveEconomy()
			if type(e) == "string" and e ~= "" then return e end
		end
		return "Normal-Horde"
	end

	local function isReadableVal(v)
		if _G.issecretvalue and _G.issecretvalue(v) then return false end
		if type(v) == "table" and _G.issecrettable and _G.issecrettable(v) then return false end
		return true
	end

	local function getSelfCharName()
		if type(ns.GetPlayerFullName) == "function" then
			local ok, full = pcall(ns.GetPlayerFullName)
			if ok and isReadableVal(full) and type(full) == "string" and full ~= "" then return full end
		end
		if type(_G.UnitName) == "function" then
			local n = _G.UnitName("player")
			if isReadableVal(n) and type(n) == "string" and n ~= "" then return n end
		end
		if ns.app and type(ns.app.char) == "table" and type(ns.app.char.name) == "string" then
			return ns.app.char.name
		end
		return ""
	end

	local function syncClearBtn(box)
		if box and box._mmClearBtn then
			local txt = (box.GetText and box:GetText()) or ""
			box._mmClearBtn:SetShown(txt ~= "")
		end
	end

	local function createPresetEditBox(hostParent, roleKey, defaultW)
		local box = CreateFrame("EditBox", nil, hostParent)
		box:SetSize(defaultW or 172, 22)
		if box.SetAutoFocus then box:SetAutoFocus(false) end
		local T = getTheme()
		if T and type(T.StyleEditBox) == "function" then
			T.StyleEditBox(box, { pill = false, border = true, fontSize = 11, leftInset = 6, withClear = true })
		else
			applyFont(box, 11, "regular")
			registerThemedFs(box, "text")
		end
		local function commitBox(self)
			if mv.syncing then return end
			local txt = (self.GetText and self:GetText()) or ""
			syncClearBtn(self)
			local MH = getMH()
			if MH and type(MH.SetPresetCharacter) == "function" then
				MH.SetPresetCharacter(roleKey, txt)
			end
			mv.renderPreview()
		end
		if box.SetScript then
			box:SetScript("OnEscapePressed", function(self)
				if self.ClearFocus then self:ClearFocus() end
			end)
			box:SetScript("OnEnterPressed", function(self)
				if self.ClearFocus then self:ClearFocus() end
				commitBox(self)
			end)
			if box.HookScript then
				box:HookScript("OnEditFocusLost", function(self)
					commitBox(self)
				end)
			else
				box:SetScript("OnEditFocusLost", function(self)
					commitBox(self)
				end)
			end
			box:SetScript("OnTextChanged", function(self, isUser)
				syncClearBtn(self)
				if isUser and not mv.syncing then
					commitBox(self)
				end
			end)
		end
		if box._mmClearBtn and type(box._mmClearBtn.HookScript) == "function" then
			box._mmClearBtn:HookScript("OnClick", function()
				syncClearBtn(box)
				local MH = getMH()
				if MH and type(MH.SetPresetCharacter) == "function" then
					MH.SetPresetCharacter(roleKey, "")
				end
				mv.renderPreview()
			end)
		end
		return box
	end

	local function openKnownCharPicker(ownerBtn, roleKey, box)
		local T = getTheme()
		local MH = getMH()
		local selfName = getSelfCharName()
		local normSelf = (MH and MH.NormalizeCharacterName) and MH.NormalizeCharacterName(selfName) or selfName
		local opts = {}
		local seenKeys = {}
		if normSelf and normSelf ~= "" then
			local sk = string.lower(normSelf)
			seenKeys[sk] = true
			opts[#opts + 1] = { key = normSelf, label = "Use This Character (" .. normSelf .. ")" }
		end
		local known = (MH and type(MH.GetKnownEconomyCharacters) == "function") and MH.GetKnownEconomyCharacters() or {}
		for _, ch in ipairs(known) do
			if ch and type(ch.name) == "string" and ch.name ~= "" then
				local ck = string.lower(ch.name)
				if not seenKeys[ck] then
					seenKeys[ck] = true
					opts[#opts + 1] = { key = ch.name, label = ch.name }
				end
			end
		end
		opts[#opts + 1] = { key = "__CLEAR__", label = "(Clear)" }

		local function onPick(val)
			local chosen = (val == "__CLEAR__") and "" or tostring(val or "")
			mv.syncing = true
			if box and box.SetText then box:SetText(chosen) end
			mv.syncing = false
			syncClearBtn(box)
			if MH and type(MH.SetPresetCharacter) == "function" then
				MH.SetPresetCharacter(roleKey, chosen)
			end
			mv.renderPreview()
		end

		if T and type(T.OpenDropDown) == "function" then
			local curVal = (box and box.GetText and box:GetText()) or ""
			T.OpenDropDown(ownerBtn, opts, curVal, onPick, 210)
		elseif normSelf and normSelf ~= "" then
			onPick(normSelf)
		end
	end

	-- Left Card (60%): Preset Mail Characters
	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(580)
	mv.leftCard = leftCard

	local titleFs = makeFs(leftCard, 13, "semibold", "text")
	titleFs:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -12)
	titleFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -12)
	titleFs:SetText("Preset Mail Characters (" .. getActiveEconLabel() .. ")")
	mv.titleFs = titleFs

	local subFs = makeFs(leftCard, 11, "regular", "textSecondary")
	subFs:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -30)
	subFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -30)
	subFs:SetText("Optional quick-pick buttons & typo alerts. Every character's bags, bank, and mail are ALWAYS counted automatically.")
	mv.subFs = subFs

	local coreSpecs = {
		{ key = "bank",              label = "Bank Character",     icon = 133784 },
		{ key = "investmentStorage", label = "Investment Storage", icon = 133786 },
		{ key = "auction",           label = "Auction Character",  icon = 133785 },
		{ key = "mainCrafter",       label = "Main Crafter",       icon = 136241 },
		{ key = "writDump",          label = "Writ Dump",          icon = 134939 },
	}
	for i, spec in ipairs(coreSpecs) do
		local yOff = -(48 + (i - 1) * 26)
		local row = CreateFrame("Frame", nil, leftCard)
		row:SetHeight(24)
		row:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, yOff)
		row:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, yOff)

		local ico = row:CreateTexture(nil, "ARTWORK")
		ico:SetSize(16, 16)
		ico:SetPoint("LEFT", row, "LEFT", 0, 0)
		ico:SetTexture(spec.icon)
		ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)

		local lbl = makeFs(row, 11, "semibold", "text")
		lbl:SetPoint("LEFT", ico, "RIGHT", 6, 0)
		lbl:SetWidth(122)
		lbl:SetText(spec.label)

		local box = createPresetEditBox(row, spec.key, 240)
		box:SetPoint("LEFT", lbl, "RIGHT", 6, 0)

		local pickBtn = createButton(row, "Pick", 64, 22, { dropdown = true, fontSize = 11 })
		pickBtn:SetPoint("RIGHT", row, "RIGHT", 0, 0)
		pickBtn:SetScript("OnClick", function(self)
			openKnownCharPicker(self, spec.key, box)
		end)
		attachTooltip(pickBtn, "Pick Character", {
			"Choose 'Use This Character' or any known character in your active economy.",
		})

		mv.inputs[spec.key] = box
		mv.pickBtns[spec.key] = pickBtn
		mv.coreRows[i] = { frame = row, box = box, pickBtn = pickBtn, key = spec.key }
	end

	local profSep = createSeparator(leftCard)
	profSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, -182)
	profSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -182)

	local profTitle = makeFs(leftCard, 12, "semibold", "text")
	profTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -190)
	profTitle:SetText("Profession Characters")

	local profSpecs = {
		{ key = "alchemy",        label = "Alchemy",        icon = 136240 },
		{ key = "blacksmithing",  label = "Blacksmithing",  icon = 136241 },
		{ key = "enchanting",     label = "Enchanting",     icon = 136244 },
		{ key = "engineering",    label = "Engineering",    icon = 136243 },
		{ key = "leatherworking", label = "Leatherworking", icon = 136247 },
		{ key = "tailoring",      label = "Tailoring",      icon = 136249 },
		{ key = "cooking",        label = "Cooking",        icon = 133971 },
		{ key = "firstaid",       label = "First Aid",      icon = 135966 },
	}
	for i, spec in ipairs(profSpecs) do
		local col = (i - 1) % 2
		local rowIdx = floor((i - 1) / 2)
		local cell = CreateFrame("Frame", nil, leftCard)
		cell:SetHeight(44)
		cell:SetWidth(250)

		local ico = cell:CreateTexture(nil, "ARTWORK")
		ico:SetSize(14, 14)
		ico:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, -1)
		ico:SetTexture(spec.icon)
		ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)

		local lbl = makeFs(cell, 11, "semibold", "textSecondary")
		lbl:SetPoint("LEFT", ico, "RIGHT", 5, 0)
		lbl:SetText(spec.label)

		local box = createPresetEditBox(cell, spec.key, 172)
		box:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, -18)

		local pickBtn = createButton(cell, "Pick", 62, 22, { dropdown = true, fontSize = 10 })
		pickBtn:SetPoint("TOPRIGHT", cell, "TOPRIGHT", 0, -18)
		pickBtn:SetScript("OnClick", function(self)
			openKnownCharPicker(self, spec.key, box)
		end)
		attachTooltip(pickBtn, "Pick " .. spec.label .. " Alt", {
			"Choose 'Use This Character' or any known character in your active economy.",
		})

		mv.inputs[spec.key] = box
		mv.pickBtns[spec.key] = pickBtn
		mv.profCells[i] = { frame = cell, col = col, row = rowIdx, box = box, pickBtn = pickBtn, key = spec.key }
	end

	local leftNote = makeFs(leftCard, 11, "regular", "textSecondary")
	leftNote:SetPoint("BOTTOMLEFT", leftCard, "BOTTOMLEFT", 14, 12)
	leftNote:SetPoint("BOTTOMRIGHT", leftCard, "BOTTOMRIGHT", -14, 12)
	if leftNote.SetWordWrap then leftNote:SetWordWrap(true) end
	leftNote:SetText("Optional: leaving this empty still counts every character's bags, bank, and mail. Presets only control quick-pick buttons, safety net warnings, and pre-first-login alt recognition.")

	-- Right Card (40%): Mailbox Quick-Pick Options, Safety Net & Live Preview Strip
	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	mv.rightCard = rightCard

	local dispTitle = makeFs(rightCard, 13, "semibold", "text")
	dispTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -12)
	dispTitle:SetText("Mailbox Quick-Pick Buttons")

	local function makeDispCheck(yOff, label, optKey, tipTitle, tipLines)
		local cb = createCheck(rightCard, label, 11, function(_, on)
			local MH = getMH()
			if MH and type(MH.SetDisplayOption) == "function" then
				MH.SetDisplayOption(optKey, on)
			end
			mv.renderPreview()
		end)
		cb:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, yOff)
		if cb.label then
			if cb.label.ClearAllPoints then cb.label:ClearAllPoints() end
			cb.label:SetPoint("TOPLEFT", cb, "TOPRIGHT", 6, -3)
			cb.label:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, yOff - 3)
			if cb.label.SetJustifyV then cb.label:SetJustifyV("TOP") end
			if cb.label.SetWordWrap then cb.label:SetWordWrap(true) end
		end
		if tipTitle then
			attachTooltip(cb, tipTitle, tipLines)
		end
		return cb
	end

	mv.showIconCheck = makeDispCheck(-38, "Show role icon", "showIcon", "Show Role Icon", {
		"Displays the primary role icon (Bank, Auction, Main Crafter, or Profession) on each mailbox button.",
	})
	mv.showNameCheck = makeDispCheck(-66, "Show character name", "showName", "Show Character Name", {
		"Displays the recipient's character name on each mailbox button.",
	})
	mv.showRoleCheck = makeDispCheck(-94, "Show role label", "showRole", "Show Role Label", {
		"Displays the saved role label (e.g. 'Bank / Auction') on each mailbox button.",
	})

	local dispHint = makeFs(rightCard, 10, "regular", "textSecondary")
	dispHint:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -120)
	dispHint:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -120)
	dispHint:SetText("If all 3 are unchecked, buttons display 2-letter initials.")

	local rSep1 = createSeparator(rightCard)
	rSep1:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -140)
	rSep1:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -140)

	local safetyTitle = makeFs(rightCard, 13, "semibold", "text")
	safetyTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -150)
	safetyTitle:SetText("Send Mail Safety Net")

	mv.warnUnsavedCheck = makeDispCheck(-176, "Confirm before mailing items to a character not saved here", "warnUnsaved",
		"Unsaved Recipient Confirmation", {
			"Shows a confirmation popup before sending mail with attached items to any character not listed on the left.",
			"Gold-only or text-only mail always sends without a popup. Presets are optional and do not affect inventory or mail counting.",
		})

	local safetyCaption = makeFs(rightCard, 11, "regular", "textSecondary")
	safetyCaption:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -210)
	safetyCaption:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -210)
	if safetyCaption.SetWordWrap then safetyCaption:SetWordWrap(true) end
	safetyCaption:SetText("Gold-only or text-only mail sends without a popup. Inventory & mail are always counted even with no presets.")
	mv.safetyCaption = safetyCaption

	local rSep2 = createSeparator(rightCard)
	rSep2:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -238)
	rSep2:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -238)

	local prevTitle = makeFs(rightCard, 12, "semibold", "text")
	prevTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -248)
	prevTitle:SetText("Live Mailbox Preview")

	local previewModeFs = makeFs(rightCard, 10, "regular", "textBlue", "RIGHT")
	previewModeFs:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -249)
	previewModeFs:SetText("Sample preview")
	mv.previewModeFs = previewModeFs

	local previewCard = createSurfaceCard(rightCard, "glass_r8", "cardAltBg")
	previewCard:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -270)
	previewCard:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)
	mv.previewCard = previewCard

	local prevStatusFs = makeFs(previewCard, 10, "semibold", "textSecondary")
	prevStatusFs:SetPoint("TOPLEFT", previewCard, "TOPLEFT", 10, -8)
	prevStatusFs:SetPoint("TOPRIGHT", previewCard, "TOPRIGHT", -10, -8)
	mv.prevStatusFs = prevStatusFs

	for i = 1, 6 do
		local chip = CreateFrame("Frame", nil, previewCard)
		chip:SetHeight(32)
		chip:SetPoint("TOPLEFT", previewCard, "TOPLEFT", 10, -(26 + (i - 1) * 34))
		chip:SetPoint("TOPRIGHT", previewCard, "TOPRIGHT", -10, -(26 + (i - 1) * 34))
		local cbg = chip:CreateTexture(nil, "BACKGROUND")
		if cbg.SetAllPoints then cbg:SetAllPoints(chip) else cbg:SetPoint("TOPLEFT", chip, "TOPLEFT", 0, 0) end
		chip.bg = cbg

		local ico = chip:CreateTexture(nil, "ARTWORK")
		ico:SetSize(16, 16)
		ico:SetPoint("LEFT", chip, "LEFT", 7, 0)
		ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		chip.iconTex = ico

		local nameFs = makeFs(chip, 11, "semibold", "text")
		if nameFs.SetWordWrap then nameFs:SetWordWrap(false) end
		chip.nameFs = nameFs

		local roleFs = makeFs(chip, 10, "regular", "textSecondary")
		if roleFs.SetWordWrap then roleFs:SetWordWrap(false) end
		chip.roleFs = roleFs

		local initFs = makeFs(chip, 11, "semibold", "text", "CENTER")
		initFs:SetPoint("CENTER", chip, "CENTER", 0, 0)
		initFs:Hide()
		chip.initFs = initFs

		chip:Hide()
		mv.previewChips[i] = chip
	end

	local SAMPLE_PREVIEW = {
		{ name = "Goldbank",    roleLabel = "Bank / Auction", icon = 133784, initials = "GB", isSelf = false },
		{ name = "Elara Vance", roleLabel = "Alchemy",        icon = 136240, initials = "EV", isSelf = false },
	}

	function mv.renderPreview()
		local MH = getMH()
		local pal = getPal()
		local disp = (MH and type(MH.GetDisplayOptions) == "function" and MH.GetDisplayOptions())
			or { showIcon = true, showName = true, showRole = true, warnUnsaved = true }
		local liveEntries = (MH and type(MH.BuildPresetRecipientEntries) == "function" and MH.BuildPresetRecipientEntries()) or {}
		local isSample = (#liveEntries == 0)
		local list = isSample and SAMPLE_PREVIEW or liveEntries

		local pcH = (previewCard.GetHeight and previewCard:GetHeight()) or 0
		if pcH <= 0 then pcH = 236 end
		local visChips = max(2, min(#mv.previewChips, floor((pcH - 30) / 34)))

		if mv.previewModeFs then
			local extraCount = (not isSample and #liveEntries > visChips) and (#liveEntries - visChips) or 0
			mv.previewModeFs:SetText(isSample and "Sample preview (0 saved)"
				or (extraCount > 0 and format("%d saved preset(s) (+%d more)", #liveEntries, extraCount)
					or format("%d saved preset(s)", #liveEntries)))
		end
		if mv.prevStatusFs then
			if disp.warnUnsaved then
				mv.prevStatusFs:SetText("Safety Net: " .. ns.Theme.WrapPalColor("hexGreen", "ON", pal) .. "  |  Unsaved items prompt before send")
			else
				mv.prevStatusFs:SetText("Safety Net: " .. ns.Theme.WrapPalColor("hexWarning", "OFF", pal) .. "  |  No popup on unsaved recipients")
			end
		end

		local showIcon = disp.showIcon == true
		local showName = disp.showName == true
		local showRole = disp.showRole == true
		local initialsOnly = (not showIcon) and (not showName) and (not showRole)

		for i = 1, #mv.previewChips do
			local chip = mv.previewChips[i]
			local entry = (i <= visChips) and list[i] or nil
			if entry then
				chip:Show()
				if chip.bg and chip.bg.SetColorTexture then
					local bgCol = pal.cardBg or { 0.17, 0.17, 0.18, 1 }
					chip.bg:SetColorTexture(bgCol[1], bgCol[2], bgCol[3], 0.92)
				end
				if initialsOnly then
					chip.iconTex:Hide()
					chip.nameFs:Hide()
					chip.roleFs:Hide()
					chip.initFs:Show()
					chip.initFs:SetText(entry.initials or "??")
				else
					chip.initFs:Hide()
					local leftX = 8
					if showIcon then
						chip.iconTex:Show()
						chip.iconTex:SetTexture(entry.icon)
						leftX = 28
					else
						chip.iconTex:Hide()
					end
					if showName then
						chip.nameFs:Show()
						chip.nameFs:ClearAllPoints()
						if showRole then
							chip.nameFs:SetPoint("TOPLEFT", chip, "TOPLEFT", leftX, -4)
							chip.nameFs:SetPoint("TOPRIGHT", chip, "TOPRIGHT", -8, -4)
						else
							chip.nameFs:SetPoint("LEFT", chip, "LEFT", leftX, 0)
							chip.nameFs:SetPoint("RIGHT", chip, "RIGHT", -8, 0)
						end
						chip.nameFs:SetText(entry.isSelf and (entry.name .. " (You)") or entry.name)
					else
						chip.nameFs:Hide()
					end
					if showRole then
						chip.roleFs:Show()
						chip.roleFs:ClearAllPoints()
						if showName then
							chip.roleFs:SetPoint("BOTTOMLEFT", chip, "BOTTOMLEFT", leftX, 4)
							chip.roleFs:SetPoint("BOTTOMRIGHT", chip, "BOTTOMRIGHT", -8, 4)
						else
							chip.roleFs:SetPoint("LEFT", chip, "LEFT", leftX, 0)
							chip.roleFs:SetPoint("RIGHT", chip, "RIGHT", -8, 0)
						end
						chip.roleFs:SetText(entry.roleLabel or "")
					else
						chip.roleFs:Hide()
					end
				end
			else
				chip:Hide()
			end
		end
	end

	function mv.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		local leftW = max(460, floor((w - 10) * 0.60))
		leftCard:SetWidth(leftW)

		local innerW = max(430, leftW - 28)
		local coreBoxW = max(148, innerW - 146 - 92)
		for _, r in ipairs(mv.coreRows) do
			if r.box and r.box.SetWidth then
				r.box:SetWidth(coreBoxW)
			end
		end

		local colGap = 14
		local cellW = max(210, floor((innerW - colGap) / 2))
		local profBoxW = max(126, cellW - 90)
		for _, c in ipairs(mv.profCells) do
			c.frame:ClearAllPoints()
			c.frame:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + c.col * (cellW + colGap), -(210 + c.row * 44))
			c.frame:SetWidth(cellW)
			if c.box and c.box.SetWidth then
				c.box:SetWidth(profBoxW)
			end
		end
		mv.renderPreview()
	end

	function mv.sync()
		local MH = getMH()
		mv.titleFs:SetText("Preset Mail Characters (" .. getActiveEconLabel() .. ")")
		local econ = (MH and type(MH.GetActiveEconPresets) == "function" and MH.GetActiveEconPresets()) or {}
		local disp = (MH and type(MH.GetDisplayOptions) == "function" and MH.GetDisplayOptions())
			or { showIcon = true, showName = true, showRole = true, warnUnsaved = true }

		mv.syncing = true
		for _, k in ipairs({ "bank", "investmentStorage", "auction", "mainCrafter", "writDump" }) do
			local box = mv.inputs[k]
			if box and box.SetText then
				box:SetText(type(econ[k]) == "string" and econ[k] or "")
				syncClearBtn(box)
			end
		end
		local profs = type(econ.professions) == "table" and econ.professions or {}
		for _, pk in ipairs({ "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid" }) do
			local box = mv.inputs[pk]
			if box and box.SetText then
				box:SetText(type(profs[pk]) == "string" and profs[pk] or "")
				syncClearBtn(box)
			end
		end
		mv.syncing = false

		if mv.showIconCheck and mv.showIconCheck.SetChecked then mv.showIconCheck:SetChecked(disp.showIcon == true) end
		if mv.showNameCheck and mv.showNameCheck.SetChecked then mv.showNameCheck:SetChecked(disp.showName == true) end
		if mv.showRoleCheck and mv.showRoleCheck.SetChecked then mv.showRoleCheck:SetChecked(disp.showRole == true) end
		if mv.warnUnsavedCheck and mv.warnUnsavedCheck.SetChecked then mv.warnUnsavedCheck:SetChecked(disp.warnUnsaved == true) end

		mv.renderPreview()
	end

	function mv.retheme()
		mv.renderPreview()
	end

	function mv.refresh()
		mv.sync()
	end

	state.mailControls = mv
	return mv
end

---------------------------------------------------------------------------------------------------
-- Sub-View 7: Tooltip Setup & Live Example Preview (console_tooltips)
---------------------------------------------------------------------------------------------------

local TOOLTIP_FALLBACK_DEFAULTS = {
	ttEnabled = true,
	ttPriceFormat = "colored",
	ttModifier = "none",
	ttMarketEnabled = true,
	ttMinBuyout = true,
	ttMarketValue = true,
	ttListedCount = true,
	ttVendorSell = false,
	tooltipCraftCost = false,
	ttCraftProfit = true,
	tooltipDEValue = true,
	ttDEArcaneSalvager = true,
	tooltipDEBreakdown = true,
	crateTooltips = true,
	anTooltips = true,
	ttAccSell = true,
	ttAccBasis = true,
	ttAccBreakEven = true,
	ttAccProfit = true,
	ttAccLastSold = true,
	ttAccSaleRate = true,
	ttAccSlowing = true,
	ttHideEmpty = true,
	anTooltipInventory = true,
	ttInvByChar = true,
	ttInvHideZero = true,
	ttInvCompact = true,
}

local TOOLTIP_SECTIONS = {
	{
		title = "Market & Pricing",
		items = {
			{ key = "ttMarketEnabled", label = "Show Market & Pricing section", tip = "Master switch for live AH and market price lines in item hover tooltips." },
			{ key = "ttMinBuyout",     label = "Min Buyout (AH lowest)", indent = true, parentKey = "ttMarketEnabled", tip = "Shows the lowest current Auction House buyout price." },
			{ key = "ttMarketValue",   label = "Market Value (7d)", indent = true, parentKey = "ttMarketEnabled", tip = "Shows historical or snapshot 7d Market Value alongside Min Buyout." },
			{ key = "ttListedCount",   label = "Listed count & scan age", indent = true, parentKey = "ttMarketEnabled", tip = "Shows active AH listing count and how recently prices were scanned." },
			{ key = "ttVendorSell",    label = "Vendor Sell price", indent = true, parentKey = "ttMarketEnabled", tip = "Shows MerchantMaster vendor sell reference line inside the Market section." },
		},
	},
	{
		title = "Crafting & Disenchant",
		items = {
			{ key = "tooltipCraftCost",   label = "Craft Cost (cheapest reagents)", tip = "Shows reagent crafting cost for known and catalog recipes on hover." },
			{ key = "ttCraftProfit",      label = "Craft Profit & margin", indent = true, parentKey = "tooltipCraftCost", tip = "Shows expected net profit after AH fee when Craft Cost is enabled." },
			{ key = "tooltipDEValue",     label = "Disenchant Value", tip = "Shows expected disenchant value for eligible gear inside tooltips." },
			{ key = "ttDEArcaneSalvager", label = "Arcane Salvager (+20% bonus)", indent = true, parentKey = "tooltipDEValue", tip = "Shows boosted disenchant value with the +20% Arcane Salvager perk on variable-range drops (no bonus on fixed 1x drops)." },
			{ key = "tooltipDEBreakdown", label = "DE material breakdown", indent = true, parentKey = "tooltipDEValue", tip = "Lists individual dust, essence, and shard drop odds under Disenchant Value." },
			{ key = "crateTooltips",      label = "Waylaid Crate fill cost & rep", tip = "Shows cheapest crate fill, Shopping List cost, and reputation/favor details." },
		},
	},
	{
		title = "Accounting",
		items = {
			{ key = "anTooltips",    label = "Show Accounting section", tip = "Master switch for personal sales, cost basis, and profit history in tooltips." },
			{ key = "ttAccSell",     label = "Avg Sell & Min / Max Sell", indent = true, parentKey = "anTooltips", tip = "Shows your average, minimum, and maximum historical sale prices." },
			{ key = "ttAccBasis",     label = "Avg Buy & Current Basis", indent = true, parentKey = "anTooltips", tip = "Shows your average buy cost and remaining FIFO inventory cost basis." },
			{ key = "ttAccBreakEven", label = "Sell Cost & Break-Even (AH cut)", indent = true, parentKey = "anTooltips", tip = "Shows your Craft/Buy cost and minimum AH break-even price (including AH cut) so you avoid selling at a loss." },
			{ key = "ttAccProfit",   label = "Avg Profit", indent = true, parentKey = "anTooltips", tip = "Shows your realized average profit per unit sold." },
			{ key = "ttAccLastSold", label = "Last Sold price", indent = true, parentKey = "anTooltips", tip = "Shows the unit price of your most recent recorded sale." },
			{ key = "ttAccSaleRate", label = "Sale Rate & Expires", indent = true, parentKey = "anTooltips", tip = "Shows historical sell-through percentage and expired auctions count." },
			{ key = "ttAccSlowing",  label = "Slowing / Over-listed alert", indent = true, parentKey = "anTooltips", tip = "Highlights items with repeated expires that need a price review." },
			{ key = "ttHideEmpty",   label = "Hide section when item has no history", indent = true, parentKey = "anTooltips", tip = "Suppresses the Accounting header when an item has zero recorded trades." },
		},
	},
	{
		title = "Inventory",
		items = {
			{ key = "anTooltipInventory", label = "Show Inventory section", tip = "Cross-character bag, bank, mail, and AH counts in tooltips." },
			{ key = "ttInvByChar",        label = "Per-character breakdown", indent = true, parentKey = "anTooltipInventory", tip = "Lists each character's owned quantities above the Total Inventory line." },
			{ key = "ttInvHideZero",      label = "Hide zero-count alts", indent = true, parentKey = "anTooltipInventory", tip = "Omits characters that currently hold 0 of the hovered item." },
			{ key = "ttInvCompact",       label = "Compact inventory line format", indent = true, parentKey = "anTooltipInventory", tip = "Uses compact counts like '42 (12 bags, 20 bank, 0 mail, 10 AH)' instead of verbose labels." },
		},
	},
}

local function buildFallbackTooltipPreview(sampleKey, getPref)
	local on = getPref("ttEnabled") ~= false
	local dim = { 0.42, 0.45, 0.50 }
	local gold = { 1.00, 0.82, 0.00 }
	local slate = { 0.62, 0.66, 0.72 }
	local white = { 0.90, 0.92, 0.95 }
	local green = { 0.28, 0.88, 0.45 }
	local function mkRow(left, right, enabled, isHeader, rL, gL, bL, rR, gR, bR)
		local active = on and (enabled ~= false)
		if not active then
			return { left = left, right = right, rL = dim[1], gL = dim[2], bL = dim[3], rR = dim[1], gR = dim[2], bR = dim[3], enabled = false, isHeader = isHeader == true }
		end
		return {
			left = left,
			right = right,
			rL = rL or (isHeader and gold[1] or white[1]),
			gL = gL or (isHeader and gold[2] or white[2]),
			bL = bL or (isHeader and gold[3] or white[3]),
			rR = rR or (isHeader and slate[1] or white[1]),
			gR = gR or (isHeader and slate[2] or white[2]),
			bR = bR or (isHeader and slate[3] or white[3]),
			enabled = true,
			isHeader = isHeader == true,
		}
	end
	local name = "Green Lens"
	local qRGB = { 0.00, 0.44, 0.87 }
	local sub = "Item Level 48  |  Binds when equipped"
	local sell = "Sell Price: 1g 12s 40c"
	if sampleKey == "silk_cloth" then
		name = "Silk Cloth"
		qRGB = { 1.00, 1.00, 1.00 }
		sub = "Trade Goods  |  Stack: 20"
		sell = "Sell Price: 1s 50c"
	elseif sampleKey == "waylaid_crate" then
		name = "Waylaid Supplies: Bronze Bars"
		qRGB = { 0.12, 1.00, 0.00 }
		sub = "Unique  |  Requires Level 15"
		sell = ""
	end
	local mOn = getPref("ttMarketEnabled") ~= false
	local cOn = getPref("tooltipCraftCost") == true
	local deOn = getPref("tooltipDEValue") ~= false
	local aOn = getPref("anTooltips") ~= false
	local iOn = getPref("anTooltipInventory") ~= false
	return {
		header = { name = name, qualityRGB = qRGB, subtitle = sub, sellPrice = sell },
		rows = {
			mkRow("MerchantMaster Market", "(Live AH)", mOn, true),
			mkRow("  Min Buyout", "18g 45s", mOn and getPref("ttMinBuyout") ~= false, false),
			mkRow("  Market Value", "21g 20s", mOn and getPref("ttMarketValue") ~= false, false),
			mkRow("  Listed", "7 (4m ago)", mOn and getPref("ttListedCount") ~= false, false),
			mkRow("MerchantMaster Craft & DE", "", cOn or deOn, true),
			mkRow("  Craft Cost", "11g 30s", cOn, false),
			mkRow("  Craft Profit", "+6g 22s (+55%)", cOn and getPref("ttCraftProfit") ~= false, false, white[1], white[2], white[3], green[1], green[2], green[3]),
			mkRow("  Disenchant Value", "4g 85s", deOn, false),
			mkRow("MerchantMaster Accounting", "(per 1)", aOn, true),
			mkRow("  Avg Sell", "19g 90s", aOn and getPref("ttAccSell") ~= false, false),
			mkRow("  Avg Profit", "+7g 60s", aOn and getPref("ttAccProfit") ~= false, false, white[1], white[2], white[3], green[1], green[2], green[3]),
			mkRow("MerchantMaster Inventory", "4 total", iOn, true),
			mkRow("  Total Inventory", "4", iOn, false),
		},
	}
end

local function buildTooltipsView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -34)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local tv = {
		frame = frame,
		checks = {},
		checkMeta = {},
		sampleBtns = {},
		presetBtns = {},
		formatBtns = {},
		modBtns = {},
		previewRows = {},
		sectionHeaders = {},
	}

	local function getTP()
		return type(ns.TooltipPrefs) == "table" and ns.TooltipPrefs or nil
	end

	local function getPref(key)
		local TP = getTP()
		if TP and type(TP.Get) == "function" then
			return TP.Get(key)
		end
		if _G.MerchantMasterDB and _G.MerchantMasterDB[key] ~= nil then
			return _G.MerchantMasterDB[key]
		end
		return TOOLTIP_FALLBACK_DEFAULTS[key]
	end

	local function syncExternalControls()
		if ns.app and ns.app.ui then
			local crateOn = getPref("crateTooltips") == true
			if ns.app.ui.optCrateTooltipCheck and ns.app.ui.optCrateTooltipCheck.SetChecked then
				ns.app.ui.optCrateTooltipCheck:SetChecked(crateOn)
			end
			if ns.app.ui.crateTooltipCheck and ns.app.ui.crateTooltipCheck.SetChecked then
				ns.app.ui.crateTooltipCheck:SetChecked(crateOn)
			end
		end
	end

	local function setPref(key, val)
		local TP = getTP()
		if TP and type(TP.Set) == "function" then
			TP.Set(key, val)
		else
			if not _G.MerchantMasterDB then _G.MerchantMasterDB = {} end
			_G.MerchantMasterDB[key] = val
			if ns.InvalidateMarketTooltipCache then ns.InvalidateMarketTooltipCache() end
			if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end
			if ns.InvalidateCrateTooltipCache then ns.InvalidateCrateTooltipCache() end
		end
		syncExternalControls()
		UI.SyncSettings()
	end

	local function applyPreset(name)
		local TP = getTP()
		if TP and type(TP.ApplyPreset) == "function" then
			TP.ApplyPreset(name)
		else
			if not _G.MerchantMasterDB then _G.MerchantMasterDB = {} end
			if name == "all" then
				for k, v in pairs(TOOLTIP_FALLBACK_DEFAULTS) do
					if type(v) == "boolean" then
						_G.MerchantMasterDB[k] = true
					end
				end
			elseif name == "compact" then
				for k, v in pairs(TOOLTIP_FALLBACK_DEFAULTS) do
					_G.MerchantMasterDB[k] = v
				end
				_G.MerchantMasterDB.ttListedCount = false
				_G.MerchantMasterDB.ttVendorSell = false
				_G.MerchantMasterDB.tooltipDEBreakdown = false
				_G.MerchantMasterDB.ttAccLastSold = false
				_G.MerchantMasterDB.ttAccSaleRate = false
				_G.MerchantMasterDB.ttInvByChar = false
				_G.MerchantMasterDB.ttInvCompact = true
			else
				for k, v in pairs(TOOLTIP_FALLBACK_DEFAULTS) do
					_G.MerchantMasterDB[k] = v
				end
			end
			if ns.InvalidateMarketTooltipCache then ns.InvalidateMarketTooltipCache() end
			if ns.InvalidateEconTooltipCache then ns.InvalidateEconTooltipCache() end
			if ns.InvalidateCrateTooltipCache then ns.InvalidateCrateTooltipCache() end
		end
		syncExternalControls()
		UI.SyncSettings()
	end

	-- -----------------------------------------------------------------------------------------------
	-- Top Global Options Bar (2 clean anchored rows, height 68px, zero horizontal collision)
	-- -----------------------------------------------------------------------------------------------
	local topBar = createSurfaceCard(frame, "glass_r12", "cardBg")
	topBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	topBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	topBar:SetHeight(68)
	tv.topBar = topBar

	-- Row 1: Master Toggle (left) + Presets (right)
	local masterCheck = createCheck(topBar, "Enable MM Tooltips", 11, function(_, on)
		setPref("ttEnabled", on)
	end)
	masterCheck:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -10)
	attachTooltip(masterCheck, "Enable MerchantMaster Tooltips", {
		"Master switch for all MerchantMaster item tooltip additions.",
		"Turn off to hide Market, Crafting, Disenchant, Accounting, Inventory, and Crate tooltip lines.",
	})
	tv.checks.ttEnabled = masterCheck
	tv.checkMeta.ttEnabled = { key = "ttEnabled", isMaster = true }

	-- Right-aligned Preset buttons on Row 1: All On, Compact, Reset
	do
		local resetBtn = createButton(topBar, "Reset", 54, 22, { variant = "secondary", fontSize = 10 })
		resetBtn:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -12, -9)
		resetBtn:SetScript("OnClick", function() applyPreset("reset") end)
		attachTooltip(resetBtn, "Reset Tooltip Defaults", { "Restores all tooltip options to MerchantMaster's recommended defaults." })
		tv.presetBtns.reset = resetBtn

		local compactBtn = createButton(topBar, "Compact", 64, 22, { variant = "secondary", fontSize = 10 })
		compactBtn:SetPoint("RIGHT", resetBtn, "LEFT", -4, 0)
		compactBtn:SetScript("OnClick", function() applyPreset("compact") end)
		attachTooltip(compactBtn, "Compact Preset", { "Keeps key buyout, DE, profit, and total inventory lines while hiding detailed breakdowns." })
		tv.presetBtns.compact = compactBtn

		local allBtn = createButton(topBar, "All On", 54, 22, { variant = "secondary", fontSize = 10 })
		allBtn:SetPoint("RIGHT", compactBtn, "LEFT", -4, 0)
		allBtn:SetScript("OnClick", function() applyPreset("all") end)
		attachTooltip(allBtn, "All On Preset", { "Enables every tooltip section and detail line." })
		tv.presetBtns.all = allBtn

		local preLbl = makeFs(topBar, 10, "semibold", "textSecondary")
		preLbl:SetPoint("RIGHT", allBtn, "LEFT", -6, 0)
		preLbl:SetText("Presets:")
		tv.presetLbl = preLbl
	end

	-- Subtle row divider between Row 1 and Row 2
	local rowDiv = createSeparator(topBar)
	rowDiv:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -35)
	rowDiv:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -12, -35)

	-- Row 2: Price Format + Modifier pills (left-to-right relative anchoring, fits < 520px)
	local fmtLbl = makeFs(topBar, 10, "semibold", "textSecondary")
	fmtLbl:SetPoint("TOPLEFT", topBar, "TOPLEFT", 14, -44)
	fmtLbl:SetText("Price:")

	do
		local fmtSpecs = {
			{ key = "colored", label = "Colored Text", w = 84 },
			{ key = "icons",   label = "Coin Icons",   w = 74 },
		}
		local prev = fmtLbl
		for idx, sp in ipairs(fmtSpecs) do
			local b = createButton(topBar, sp.label, sp.w, 22, { variant = "secondary", pill = true, fontSize = 10 })
			b:SetPoint("LEFT", prev, "RIGHT", idx == 1 and 6 or 4, 0)
			local fk = sp.key
			b:SetScript("OnClick", function()
				setPref("ttPriceFormat", fk)
			end)
			attachTooltip(b, "Tooltip Price Format: " .. sp.label, {
				fk == "icons"
					and "Renders WoW gold, silver, and copper coin textures inside tooltips."
					or "Renders compact colored g / s / c letters inside tooltips.",
			})
			tv.formatBtns[fk] = b
			prev = b
		end
	end

	local vDiv2 = topBar:CreateTexture(nil, "ARTWORK")
	vDiv2:SetSize(1, 18)
	vDiv2:SetPoint("LEFT", tv.formatBtns.icons, "RIGHT", 10, 0)
	state.themedSeparators[#state.themedSeparators + 1] = vDiv2

	local modLbl = makeFs(topBar, 10, "semibold", "textSecondary")
	modLbl:SetPoint("LEFT", vDiv2, "RIGHT", 10, 0)
	modLbl:SetText("Modifier:")

	do
		local modSpecs = {
			{ key = "none",  label = "Always", w = 52 },
			{ key = "shift", label = "Shift",  w = 44 },
			{ key = "alt",   label = "Alt",    w = 38 },
			{ key = "ctrl",  label = "Ctrl",   w = 42 },
		}
		local prev = modLbl
		for idx, sp in ipairs(modSpecs) do
			local b = createButton(topBar, sp.label, sp.w, 22, { variant = "secondary", pill = true, fontSize = 10 })
			b:SetPoint("LEFT", prev, "RIGHT", idx == 1 and 6 or 4, 0)
			local mk = sp.key
			b:SetScript("OnClick", function()
				setPref("ttModifier", mk)
			end)
			attachTooltip(b, "Tooltip Modifier: " .. sp.label, {
				mk == "none"
					and "Always shows MerchantMaster tooltip lines on hover (hold Shift for details & stack size)."
					or ("Only displays MerchantMaster tooltip lines while holding " .. sp.label .. "."),
			})
			tv.modBtns[mk] = b
			prev = b
		end
	end

	-- -----------------------------------------------------------------------------------------------
	-- Left Pane (~46%): Scrollable 4-Section Toggle List
	-- -----------------------------------------------------------------------------------------------
	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", topBar, "BOTTOMLEFT", 0, -8)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(450)
	tv.leftCard = leftCard

	local leftTitle = makeFs(leftCard, 13, "semibold", "text")
	leftTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -10)
	leftTitle:SetText("Tooltip Sections & Lines")

	local leftSub = makeFs(leftCard, 10, "regular", "textSecondary", "RIGHT")
	leftSub:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -12)
	leftSub:SetText("Changes apply immediately")

	local leftSep = createSeparator(leftCard)
	leftSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, -32)
	leftSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -32)

	local optScroll = CreateFrame("ScrollFrame", nil, leftCard)
	optScroll:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 6, -36)
	optScroll:SetPoint("BOTTOMRIGHT", leftCard, "BOTTOMRIGHT", -16, 8)
	tv.optScroll = optScroll

	local optChildParent = (optScroll.SetScrollChild ~= nil) and optScroll or leftCard
	local optChild = CreateFrame("Frame", nil, optChildParent)
	optChild:SetPoint("TOPLEFT", optChildParent, "TOPLEFT", 0, 0)
	optChild:SetWidth(410)
	if optScroll.SetScrollChild then
		optScroll:SetScrollChild(optChild)
	end
	tv.optChild = optChild

	local optSb = CreateFrame("Slider", nil, leftCard)
	optSb:SetWidth(6)
	optSb:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -4, -38)
	optSb:SetPoint("BOTTOMRIGHT", leftCard, "BOTTOMRIGHT", -4, 8)
	if optSb.SetOrientation then optSb:SetOrientation("VERTICAL") end
	if optSb.SetMinMaxValues then optSb:SetMinMaxValues(0, 0) end
	if optSb.SetValueStep then optSb:SetValueStep(20) end
	if optSb.SetValue then optSb:SetValue(0) end
	local optThumb = optSb:CreateTexture(nil, "ARTWORK")
	optThumb:SetSize(4, 32)
	optThumb:SetColorTexture(1, 1, 1, 0.30)
	if optSb.SetThumbTexture then optSb:SetThumbTexture(optThumb) end
	local T = getTheme()
	if T and type(T.SlimScrollBar) == "function" then
		T.SlimScrollBar(optSb)
	end
	if optSb.SetScript and optScroll.SetVerticalScroll then
		optSb:SetScript("OnValueChanged", function(_, val)
			if optScroll.SetVerticalScroll then optScroll:SetVerticalScroll(val or 0) end
		end)
	end
	tv.optSb = optSb

	local function syncOptScrollRange()
		if optScroll.UpdateScrollChildRect then optScroll:UpdateScrollChildRect() end
		if optScroll.GetVerticalScrollRange and optSb.SetMinMaxValues then
			local rng = max(0, optScroll:GetVerticalScrollRange() or 0)
			optSb:SetMinMaxValues(0, rng)
			if optSb.SetShown then optSb:SetShown(rng > 0) end
		end
	end

	local function onOptWheel(_, delta)
		if optScroll.GetVerticalScrollRange and optScroll.SetVerticalScroll and optScroll.GetVerticalScroll then
			local rng = max(0, optScroll:GetVerticalScrollRange() or 0)
			local cur = optScroll:GetVerticalScroll() or 0
			local nxt = max(0, min(rng, cur - delta * 32))
			optScroll:SetVerticalScroll(nxt)
			if optSb.SetMinMaxValues then optSb:SetMinMaxValues(0, rng) end
			if optSb.SetValue then optSb:SetValue(nxt) end
		end
	end
	if leftCard.EnableMouseWheel then leftCard:EnableMouseWheel(true) end
	leftCard:SetScript("OnMouseWheel", onOptWheel)
	if optScroll.EnableMouseWheel then optScroll:EnableMouseWheel(true) end
	optScroll:SetScript("OnMouseWheel", onOptWheel)

	-- Populate 4 grouped sections inside optChild
	do
		local y = 6
		for sIdx, sec in ipairs(TOOLTIP_SECTIONS) do
			if sIdx > 1 then
				local sDiv = createSeparator(optChild)
				sDiv:SetPoint("TOPLEFT", optChild, "TOPLEFT", 8, -y)
				sDiv:SetPoint("TOPRIGHT", optChild, "TOPRIGHT", -8, -y)
				y = y + 9
			end
			local hdrFs = makeFs(optChild, 11, "semibold", "textBlue")
			hdrFs:SetPoint("TOPLEFT", optChild, "TOPLEFT", 8, -y)
			hdrFs:SetText(sec.title)
			tv.sectionHeaders[sIdx] = hdrFs
			y = y + 20

			for _, item in ipairs(sec.items) do
				local key = item.key
				local cb = createCheck(optChild, item.label, 11, function(_, on)
					setPref(key, on)
				end, { preserveLabelColor = true })
				local xOff = item.indent and 22 or 8
				cb:SetPoint("TOPLEFT", optChild, "TOPLEFT", xOff, -y)
				if item.tip then
					attachTooltip(cb, item.label, { item.tip })
				end
				tv.checks[key] = cb
				tv.checkMeta[key] = item
				y = y + 24
			end
			y = y + 4
		end
		optChild:SetHeight(max(200, y + 10))
	end

	-- -----------------------------------------------------------------------------------------------
	-- Right Pane (~54%): TSM-Inspired "Example Tooltip" Live Preview Panel
	-- -----------------------------------------------------------------------------------------------
	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	tv.rightCard = rightCard

	local rightTitle = makeFs(rightCard, 13, "semibold", "text")
	rightTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -10)
	rightTitle:SetText("Example Tooltip")

	local dimHintFs = makeFs(rightCard, 10, "regular", "textSecondary", "RIGHT")
	dimHintFs:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -12)
	dimHintFs:SetWidth(130)
	if dimHintFs.SetWordWrap then dimHintFs:SetWordWrap(false) end
	dimHintFs:SetText("Dimmed = hidden")
	tv.dimHintFs = dimHintFs

	-- Sample item switcher pills
	do
		local sampleSpecs = {
			{ key = "green_lens",    label = "Green Lens",    w = 84 },
			{ key = "silk_cloth",    label = "Silk Cloth",    w = 74 },
			{ key = "waylaid_crate", label = "Waylaid Crate", w = 96 },
		}
		local prev
		for idx, sp in ipairs(sampleSpecs) do
			local b = createButton(rightCard, sp.label, sp.w, 22, { variant = "secondary", pill = true, fontSize = 10 })
			if idx == 1 then
				b:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -34)
			else
				b:SetPoint("LEFT", prev, "RIGHT", 6, 0)
			end
			local sk = sp.key
			b:SetScript("OnClick", function()
				state.tooltipSampleKey = sk
				tv.sync()
			end)
			attachTooltip(b, "Preview Sample: " .. sp.label, {
				"Switches the Example Tooltip below to inspect how " .. sp.label .. " renders with your current toggles.",
			})
			tv.sampleBtns[sk] = b
			prev = b
		end
	end

	local previewStatusFs = makeFs(rightCard, 10, "semibold", "textSecondary", "RIGHT")
	previewStatusFs:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -40)
	previewStatusFs:SetWidth(130)
	if previewStatusFs.SetWordWrap then previewStatusFs:SetWordWrap(false) end
	previewStatusFs:SetText("Active on hover")
	tv.previewStatusFs = previewStatusFs

	local rightSep = createSeparator(rightCard)
	rightSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -62)
	rightSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -62)

	-- Dark WoW Tooltip Preview Box (#0B0E14 fill, 1px crisp gold/slate border, rounded corners)
	local tipBox = CreateFrame("Frame", nil, rightCard)
	tipBox:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -72)
	tipBox:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)
	tv.tipBox = tipBox

	if T and type(T.NineApple) == "function" then
		tv.tipSurface = T.NineApple(tipBox, "glass_r8", { 0.043, 0.055, 0.078, 0.98 }, { 0.68, 0.58, 0.34, 0.85 }, { noSpecular = true })
	else
		local bg = tipBox:CreateTexture(nil, "BACKGROUND", nil, 0)
		bg:SetAllPoints(tipBox)
		bg:SetColorTexture(0.043, 0.055, 0.078, 0.98)
		local bTop = tipBox:CreateTexture(nil, "BORDER")
		bTop:SetHeight(1)
		bTop:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 0, 0)
		bTop:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", 0, 0)
		bTop:SetColorTexture(0.68, 0.58, 0.34, 0.85)
		local bBot = tipBox:CreateTexture(nil, "BORDER")
		bBot:SetHeight(1)
		bBot:SetPoint("BOTTOMLEFT", tipBox, "BOTTOMLEFT", 0, 0)
		bBot:SetPoint("BOTTOMRIGHT", tipBox, "BOTTOMRIGHT", 0, 0)
		bBot:SetColorTexture(0.68, 0.58, 0.34, 0.85)
		local bLeft = tipBox:CreateTexture(nil, "BORDER")
		bLeft:SetWidth(1)
		bLeft:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 0, 0)
		bLeft:SetPoint("BOTTOMLEFT", tipBox, "BOTTOMLEFT", 0, 0)
		bLeft:SetColorTexture(0.68, 0.58, 0.34, 0.85)
		local bRight = tipBox:CreateTexture(nil, "BORDER")
		bRight:SetWidth(1)
		bRight:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", 0, 0)
		bRight:SetPoint("BOTTOMRIGHT", tipBox, "BOTTOMRIGHT", 0, 0)
		bRight:SetColorTexture(0.68, 0.58, 0.34, 0.85)
	end

	-- WoW item header (quality-colored title, subtitle, vendor sell line)
	local headerNameFs = tipBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	headerNameFs:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 12, -10)
	headerNameFs:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -12, -10)
	headerNameFs:SetJustifyH("LEFT")
	if headerNameFs.SetWordWrap then headerNameFs:SetWordWrap(false) end
	applyFont(headerNameFs, 13, "semibold")
	tv.headerNameFs = headerNameFs

	local headerSubFs = tipBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	headerSubFs:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 12, -28)
	headerSubFs:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -12, -28)
	headerSubFs:SetJustifyH("LEFT")
	if headerSubFs.SetWordWrap then headerSubFs:SetWordWrap(false) end
	applyFont(headerSubFs, 10, "regular")
	tv.headerSubFs = headerSubFs

	local headerSellFs = tipBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	headerSellFs:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 12, -42)
	headerSellFs:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -12, -42)
	headerSellFs:SetJustifyH("LEFT")
	if headerSellFs.SetWordWrap then headerSellFs:SetWordWrap(false) end
	applyFont(headerSellFs, 10, "regular")
	tv.headerSellFs = headerSellFs

	local headerSep = tipBox:CreateTexture(nil, "ARTWORK")
	headerSep:SetHeight(1)
	headerSep:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 10, -58)
	headerSep:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -10, -58)
	headerSep:SetColorTexture(0.38, 0.42, 0.50, 0.45)
	tv.headerSep = headerSep

	-- Scrollable container inside tipBox for the 36 pooled double-column preview rows
	local tipScroll = CreateFrame("ScrollFrame", nil, tipBox)
	tipScroll:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 10, -64)
	tipScroll:SetPoint("BOTTOMRIGHT", tipBox, "BOTTOMRIGHT", -16, 8)
	tv.tipScroll = tipScroll

	local tipChildParent = (tipScroll.SetScrollChild ~= nil) and tipScroll or tipBox
	local tipChild = CreateFrame("Frame", nil, tipChildParent)
	tipChild:SetPoint("TOPLEFT", tipChildParent, "TOPLEFT", 0, 0)
	tipChild:SetWidth(420)
	tipChild:SetHeight(320)
	if tipScroll.SetScrollChild then
		tipScroll:SetScrollChild(tipChild)
	end
	tv.tipChild = tipChild

	local tipSb = CreateFrame("Slider", nil, tipBox)
	tipSb:SetWidth(5)
	tipSb:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -4, -64)
	tipSb:SetPoint("BOTTOMRIGHT", tipBox, "BOTTOMRIGHT", -4, 8)
	if tipSb.SetOrientation then tipSb:SetOrientation("VERTICAL") end
	if tipSb.SetMinMaxValues then tipSb:SetMinMaxValues(0, 0) end
	if tipSb.SetValueStep then tipSb:SetValueStep(16) end
	if tipSb.SetValue then tipSb:SetValue(0) end
	local tipThumb = tipSb:CreateTexture(nil, "ARTWORK")
	tipThumb:SetSize(4, 28)
	tipThumb:SetColorTexture(0.75, 0.78, 0.85, 0.30)
	if tipSb.SetThumbTexture then tipSb:SetThumbTexture(tipThumb) end
	if T and type(T.SlimScrollBar) == "function" then
		T.SlimScrollBar(tipSb)
	end
	if tipSb.SetScript and tipScroll.SetVerticalScroll then
		tipSb:SetScript("OnValueChanged", function(_, val)
			if tipScroll.SetVerticalScroll then tipScroll:SetVerticalScroll(val or 0) end
		end)
	end
	tv.tipSb = tipSb

	local function onTipWheel(_, delta)
		if tipScroll.GetVerticalScrollRange and tipScroll.SetVerticalScroll and tipScroll.GetVerticalScroll then
			local rng = max(0, tipScroll:GetVerticalScrollRange() or 0)
			local cur = tipScroll:GetVerticalScroll() or 0
			local nxt = max(0, min(rng, cur - delta * 28))
			tipScroll:SetVerticalScroll(nxt)
			if tipSb.SetMinMaxValues then tipSb:SetMinMaxValues(0, rng) end
			if tipSb.SetValue then tipSb:SetValue(nxt) end
		end
	end
	if tipBox.EnableMouseWheel then tipBox:EnableMouseWheel(true) end
	tipBox:SetScript("OnMouseWheel", onTipWheel)
	if tipScroll.EnableMouseWheel then tipScroll:EnableMouseWheel(true) end
	tipScroll:SetScript("OnMouseWheel", onTipWheel)

	-- 36 pooled double-column FontString rows
	for i = 1, 36 do
		local rf = CreateFrame("Frame", nil, tipChild)
		rf:SetHeight(15)
		rf:Hide()

		local rFs = rf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		rFs:SetPoint("RIGHT", rf, "RIGHT", -2, 0)
		rFs:SetJustifyH("RIGHT")
		if rFs.SetWordWrap then rFs:SetWordWrap(false) end
		applyFont(rFs, 11, "regular")

		local lFs = rf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		lFs:SetPoint("LEFT", rf, "LEFT", 2, 0)
		lFs:SetPoint("RIGHT", rFs, "LEFT", -8, 0)
		lFs:SetJustifyH("LEFT")
		if lFs.SetWordWrap then lFs:SetWordWrap(false) end
		applyFont(lFs, 11, "regular")

		tv.previewRows[i] = {
			frame = rf,
			leftFs = lFs,
			rightFs = rFs,
			enabled = false,
			isHeader = false,
		}
	end

	function tv.syncPreview()
		local sampleKey = state.tooltipSampleKey or "green_lens"
		local TP = getTP()
		local data
		if TP and type(TP.BuildPreviewLines) == "function" then
			local ok, res = pcall(TP.BuildPreviewLines, sampleKey)
			if ok and type(res) == "table" then
				data = res
			end
		end
		if type(data) ~= "table" then
			data = buildFallbackTooltipPreview(sampleKey, getPref)
		end

		local hdr = type(data.header) == "table" and data.header or {}
		local qRGB = type(hdr.qualityRGB) == "table" and hdr.qualityRGB or { 1, 1, 1 }
		headerNameFs:SetText(tostring(hdr.name or "Item Preview"))
		headerNameFs:SetTextColor(qRGB[1] or 1, qRGB[2] or 1, qRGB[3] or 1, 1)

		local subTxt = tostring(hdr.subtitle or "")
		local sellTxt = tostring(hdr.sellPrice or "")
		local hdrY = 28
		if subTxt ~= "" then
			headerSubFs:SetText(subTxt)
			headerSubFs:SetTextColor(0.72, 0.76, 0.82, 1)
			headerSubFs:ClearAllPoints()
			headerSubFs:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 12, -hdrY)
			headerSubFs:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -12, -hdrY)
			headerSubFs:Show()
			hdrY = hdrY + 14
		else
			headerSubFs:SetText("")
			headerSubFs:Hide()
		end
		if sellTxt ~= "" then
			headerSellFs:SetText(sellTxt)
			headerSellFs:SetTextColor(0.90, 0.92, 0.95, 1)
			headerSellFs:ClearAllPoints()
			headerSellFs:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 12, -hdrY)
			headerSellFs:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -12, -hdrY)
			headerSellFs:Show()
			hdrY = hdrY + 15
		else
			headerSellFs:SetText("")
			headerSellFs:Hide()
		end

		headerSep:ClearAllPoints()
		headerSep:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 10, -(hdrY + 2))
		headerSep:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -10, -(hdrY + 2))
		tipScroll:ClearAllPoints()
		tipScroll:SetPoint("TOPLEFT", tipBox, "TOPLEFT", 10, -(hdrY + 8))
		tipScroll:SetPoint("BOTTOMRIGHT", tipBox, "BOTTOMRIGHT", -16, 8)
		tipSb:ClearAllPoints()
		tipSb:SetPoint("TOPRIGHT", tipBox, "TOPRIGHT", -4, -(hdrY + 8))
		tipSb:SetPoint("BOTTOMRIGHT", tipBox, "BOTTOMRIGHT", -4, 8)

		local rows = type(data.rows) == "table" and data.rows or {}
		local y = 0
		local shownCount = 0
		for i = 1, 36 do
			local slot = tv.previewRows[i]
			local r = rows[i]
			if r then
				shownCount = shownCount + 1
				local isHdr = (r.isHeader == true)
				local isEn = (r.enabled ~= false)
				if shownCount > 1 and isHdr then
					y = y + 6
				end
				local rowH = isHdr and 17 or 15
				slot.frame:ClearAllPoints()
				slot.frame:SetPoint("TOPLEFT", tipChild, "TOPLEFT", 0, -y)
				slot.frame:SetPoint("TOPRIGHT", tipChild, "TOPRIGHT", 0, -y)
				slot.frame:SetHeight(rowH)
				applyFont(slot.leftFs, 11, isHdr and "semibold" or "regular")
				applyFont(slot.rightFs, 11, "regular")

				local rL = tonumber(r.rL) or (isEn and (isHdr and 1.00 or 0.90) or 0.42)
				local gL = tonumber(r.gL) or (isEn and (isHdr and 0.82 or 0.92) or 0.45)
				local bL = tonumber(r.bL) or (isEn and (isHdr and 0.00 or 0.95) or 0.50)
				local rR = tonumber(r.rR) or (isEn and (isHdr and 0.62 or 0.90) or 0.42)
				local gR = tonumber(r.gR) or (isEn and (isHdr and 0.66 or 0.92) or 0.45)
				local bR = tonumber(r.bR) or (isEn and (isHdr and 0.72 or 0.95) or 0.50)

				local rightTxt = tostring(r.right or "")
				slot.leftFs:ClearAllPoints()
				slot.leftFs:SetPoint("LEFT", slot.frame, "LEFT", 2, 0)
				if rightTxt ~= "" then
					slot.leftFs:SetPoint("RIGHT", slot.rightFs, "LEFT", -8, 0)
				else
					slot.leftFs:SetPoint("RIGHT", slot.frame, "RIGHT", -2, 0)
				end
				slot.leftFs:SetText(tostring(r.left or ""))
				slot.leftFs:SetTextColor(rL, gL, bL, 1)
				slot.rightFs:SetText(rightTxt)
				slot.rightFs:SetTextColor(rR, gR, bR, 1)
				slot.enabled = isEn
				slot.isHeader = isHdr
				slot.frame:Show()
				y = y + rowH
			else
				slot.leftFs:SetText("")
				slot.rightFs:SetText("")
				slot.enabled = false
				slot.isHeader = false
				slot.frame:Hide()
			end
		end

		tipChild:SetHeight(max(120, y + 10))
		if tipScroll.UpdateScrollChildRect then tipScroll:UpdateScrollChildRect() end
		if tipScroll.GetVerticalScrollRange and tipSb.SetMinMaxValues then
			local rng = max(0, tipScroll:GetVerticalScrollRange() or 0)
			tipSb:SetMinMaxValues(0, rng)
			if tipSb.SetShown then tipSb:SetShown(rng > 0) end
		end
	end

	function tv.sync()
		local pal = getPal()
		local masterOn = getPref("ttEnabled") ~= false
		local curFmt = tostring(getPref("ttPriceFormat") or "colored")
		local curMod = tostring(getPref("ttModifier") or "none")
		local curSample = tostring(state.tooltipSampleKey or "green_lens")

		for key, cb in pairs(tv.checks) do
			local on = getPref(key) == true
			if cb.SetChecked then cb:SetChecked(on) end
			if cb.label then
				local meta = tv.checkMeta[key]
				local dimmed = false
				if key ~= "ttEnabled" then
					if not masterOn then
						dimmed = true
					else
						local curMeta = meta
						local depth = 0
						while curMeta and curMeta.parentKey and depth < 6 do
							if getPref(curMeta.parentKey) == false then
								dimmed = true
								break
							end
							curMeta = tv.checkMeta[curMeta.parentKey]
							depth = depth + 1
						end
					end
				end
				setFsColor(cb.label, dimmed and (pal.textMuted or pal.textSecondary) or pal.text)
			end
		end

		for k, b in pairs(tv.formatBtns) do
			if b.SetActive then b:SetActive(k == curFmt) end
		end
		for k, b in pairs(tv.modBtns) do
			if b.SetActive then b:SetActive(k == curMod) end
		end
		for k, b in pairs(tv.sampleBtns) do
			if b.SetActive then b:SetActive(k == curSample) end
		end

		if not masterOn then
			previewStatusFs:SetText("All Tooltips OFF")
			setFsColor(previewStatusFs, pal.accentRed or pal.textSecondary)
		elseif curMod ~= "none" then
			local ml = (curMod == "shift" and "Shift") or (curMod == "alt" and "Alt") or (curMod == "ctrl" and "Ctrl") or curMod
			previewStatusFs:SetText("Hold " .. ml .. " to show")
			setFsColor(previewStatusFs, pal.accentOrange or pal.textSecondary)
		else
			previewStatusFs:SetText("Active on hover")
			setFsColor(previewStatusFs, pal.accentGreen or pal.textSecondary)
		end

		tv.syncPreview()
	end

	function tv.retheme()
		tv.sync()
	end

	function tv.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		local leftW = max(380, floor((w - 10) * 0.46))
		leftCard:SetWidth(leftW)
		if optChild.SetWidth then
			optChild:SetWidth(max(320, leftW - 26))
		end
		syncOptScrollRange()

		local rightW = max(360, w - leftW - 10)
		if tipChild.SetWidth then
			tipChild:SetWidth(max(300, rightW - 58))
		end
		if tipScroll.UpdateScrollChildRect then tipScroll:UpdateScrollChildRect() end
		if tipScroll.GetVerticalScrollRange and tipSb.SetMinMaxValues then
			local rng = max(0, tipScroll:GetVerticalScrollRange() or 0)
			tipSb:SetMinMaxValues(0, rng)
			if tipSb.SetShown then tipSb:SetShown(rng > 0) end
		end
	end

	function tv.refresh()
		tv.sync()
		tv.layout()
	end

	state.tooltipControls = {
		checks = tv.checks,
		sampleBtns = tv.sampleBtns,
		presetBtns = tv.presetBtns,
		formatBtns = tv.formatBtns,
		modBtns = tv.modBtns,
		previewRows = tv.previewRows,
		leftCard = tv.leftCard,
		rightCard = tv.rightCard,
		topBar = tv.topBar,
		tipBox = tv.tipBox,
		headerNameFs = tv.headerNameFs,
		headerSubFs = tv.headerSubFs,
		headerSellFs = tv.headerSellFs,
	}

	return tv
end

---------------------------------------------------------------------------------------------------
-- Sub-View 8: Addon UI & Live Theme Preview (console_ui)
---------------------------------------------------------------------------------------------------

-- UIUX-54: vertical overflow scroll for fixed-position left control cards (mouse wheel + light scrollbar).
-- Shifts every child/region anchored to the card's TOP* edge; BOTTOMLEFT flow item is re-anchored while scrolling.
function state.newCardVScroll(card, flow, extraFn)
	local sc = { offset = 0, maxOff = 0, items = {}, captured = false, viewH = 0, contentH = 0, placed = nil }
	local seen = {}
	local function capturePoints(obj)
		if not (obj and not seen[obj] and type(obj.GetNumPoints) == "function" and type(obj.GetPoint) == "function"
			and type(obj.SetPoint) == "function" and type(obj.ClearAllPoints) == "function") then
			return
		end
		seen[obj] = true
		local n = obj:GetNumPoints() or 0
		if n < 1 then return end
		local pts, hasCard = {}, false
		for i = 1, n do
			local p, rel, rp, x, y = obj:GetPoint(i)
			if type(p) ~= "string" then return end
			local onCard = (rel == card)
			if onCard then
				if p:sub(1, 3) ~= "TOP" then return end
				hasCard = true
			end
			pts[i] = { p, rel, rp, tonumber(x) or 0, tonumber(y) or 0, onCard }
		end
		if hasCard then
			sc.items[#sc.items + 1] = { obj = obj, pts = pts }
		end
	end
	local function bindChildWheel(obj)
		if not obj or obj == card or obj == sc.bar or obj._cardVScrollWheelBound then return end
		if type(obj.EnableMouseWheel) ~= "function" then return end
		if type(obj.IsMouseEnabled) == "function" and not obj:IsMouseEnabled() then return end
		obj._cardVScrollWheelBound = true
		obj:EnableMouseWheel(true)
		local wheelFn = function(_, delta)
			if sc.maxOff > 0 then sc.scrollBy(delta) end
		end
		if type(obj.HookScript) == "function" and type(obj.GetScript) == "function" and obj:GetScript("OnMouseWheel") then
			obj:HookScript("OnMouseWheel", wheelFn)
		elseif type(obj.SetScript) == "function" then
			obj:SetScript("OnMouseWheel", wheelFn)
		end
	end
	local function capture()
		sc.items = {}
		seen = {}
		if type(card.GetChildren) == "function" then
			for _, ch in ipairs({ card:GetChildren() }) do
				capturePoints(ch)
				bindChildWheel(ch)
			end
		end
		if type(card.GetRegions) == "function" then
			for _, rg in ipairs({ card:GetRegions() }) do capturePoints(rg) end
		end
		if type(extraFn) == "function" then
			for _, obj in ipairs(extraFn() or {}) do
				capturePoints(obj)
				bindChildWheel(obj)
			end
		end
		sc.captured = true
	end
	local function place(active, off)
		local key = active and off or false
		if sc.placed == key then return end
		sc.placed = key
		local shift = active and off or 0
		for _, it in ipairs(sc.items) do
			it.obj:ClearAllPoints()
			for _, pt in ipairs(it.pts) do
				it.obj:SetPoint(pt[1], pt[2], pt[3], pt[4], pt[6] and (pt[5] + shift) or pt[5])
			end
		end
		if flow and flow.obj then
			flow.obj:ClearAllPoints()
			if active then
				flow.obj:SetPoint("TOPLEFT", card, "TOPLEFT", flow.x, -flow.y + shift)
			else
				flow.obj:SetPoint(flow.restore[1], card, flow.restore[2], flow.restore[3], flow.restore[4])
			end
		end
	end
	function sc.apply(viewH, contentH)
		viewH = tonumber(viewH) or 0
		contentH = tonumber(contentH) or 0
		sc.viewH, sc.contentH = viewH, contentH
		if not sc.captured then capture() end
		local need = viewH > 0 and contentH > viewH
		sc.maxOff = need and floor(contentH - viewH) or 0
		if sc.offset > sc.maxOff then sc.offset = sc.maxOff end
		if card.SetClipsChildren then card:SetClipsChildren(need) end
		place(need, sc.offset)
		if need and not sc.bar then
			local T = getTheme()
			if T and type(T.CreateLightScrollbar) == "function" then
				sc.bar = T.CreateLightScrollbar(card, function(delta) sc.scrollBy(delta) end,
					function(v) sc.setOffset(v) end, 22)
			end
		end
		if sc.bar then
			local _, mode = getPal()
			sc.bar:Update(sc.offset, need and viewH or 1, need and contentH or 1, mode == "light")
		end
		return need
	end
	function sc.setOffset(v)
		v = max(0, min(sc.maxOff, floor((tonumber(v) or 0) + 0.5)))
		if v ~= sc.offset then
			sc.offset = v
			sc.apply(sc.viewH, sc.contentH)
		end
	end
	function sc.scrollBy(delta)
		sc.setOffset(sc.offset - (tonumber(delta) or 0) * 36)
	end
	if card.EnableMouseWheel then card:EnableMouseWheel(true) end
	if card.SetScript then
		card:SetScript("OnMouseWheel", function(_, delta)
			if sc.maxOff > 0 then sc.scrollBy(delta) end
		end)
	end
	return sc
end

local function resolvePreviewPalette(skinKey, modeKey)
	local T = getTheme()
	if skinKey and skinKey ~= "standard" and T and T.SKIN_PALETTES and T.SKIN_PALETTES[skinKey] then
		return T.SKIN_PALETTES[skinKey]
	end
	local mk = (modeKey == "light") and "light" or "dark"
	return (T and T.PALETTES and T.PALETTES[mk]) or FALLBACK_PALETTES[mk]
end

local function solidColor(col, fallback)
	local c = col or fallback or { 0.15, 0.15, 0.17, 1 }
	return c[1] or 0.15, c[2] or 0.15, c[3] or 0.17, 1
end

local function buildAddonUIView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -34)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local uv = {
		frame = frame,
		skinBtns = {},
		modeBtns = {},
		tableBtns = {},
		priceBtns = {},
		minStyleBtns = {},
		sampleRows = {},
		kpis = {},
		navItems = {},
	}

	-- Left Card: Controls
	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(475)
	uv.leftCard = leftCard

	local lTitle = makeFs(leftCard, 13, "semibold", "text")
	lTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -12)
	lTitle:SetText("Addon Appearance & Formatting (Hover to Preview)")

	local skinHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	skinHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -38)
	skinHdr:SetText("Window Skin / Theme")

	do
		local skins = {
			{ key = "goblin",    label = "Goblin (Trade Baron)",   swatch = { 0.18, 0.95, 0.56 } },
			{ key = "human",     label = "Human (Stormwind)",      swatch = { 0.48, 0.69, 0.96 } },
			{ key = "night_elf", label = "Night Elf (Kaldorei)",   swatch = { 0.40, 0.91, 0.98 } },
			{ key = "orc",       label = "Orc (Orgrimmar)",        swatch = { 0.87, 0.65, 0.29 } },
			{ key = "undead",    label = "Undead (Forsaken)",      swatch = { 0.38, 0.81, 0.78 } },
			{ key = "standard",  label = "Modern Glass",           swatch = { 0.36, 0.72, 1.0 } },
		}
		for i, info in ipairs(skins) do
			local col = (i - 1) % 2
			local row = floor((i - 1) / 2)
			local btn = createButton(leftCard, info.label, 212, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + col * 220, -(56 + row * 28))
			local dot = btn:CreateTexture(nil, "ARTWORK", nil, 1)
			dot:SetSize(8, 8)
			dot:SetPoint("LEFT", btn, "LEFT", 8, 0)
			dot:SetColorTexture(info.swatch[1], info.swatch[2], info.swatch[3], 1)
			if btn.HookScript then
				btn:HookScript("OnEnter", function()
					state.uiPreview.skin = info.key
					if info.key == "standard" then
						state.uiPreview.mode = nil
					end
					uv.renderPreview()
				end)
				btn:HookScript("OnLeave", function()
					state.uiPreview.skin = nil
					uv.renderPreview()
				end)
			end
			btn:SetScript("OnClick", function()
				state.uiPreview.skin = nil
				if ns.app and ns.app.applyUiSkin then
					ns.app.applyUiSkin(info.key)
				elseif getTheme() and getTheme().SetSkin then
					getTheme().SetSkin(info.key)
				end
				uv.sync()
			end)
			attachTooltip(btn, info.label, {
				"Hover to preview this window skin on the right.",
				"Click to apply immediately.",
			})
			uv.skinBtns[info.key] = btn
		end
	end

	local modeHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	modeHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -148)
	modeHdr:SetText("Modern Glass Appearance")

	do
		local modes = {
			{ key = "dark",  label = "Dark Mode" },
			{ key = "light", label = "Light Mode" },
		}
		for i, m in ipairs(modes) do
			local btn = createButton(leftCard, m.label, 140, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + (i - 1) * 148, -166)
			if btn.HookScript then
				btn:HookScript("OnEnter", function()
					state.uiPreview.skin = "standard"
					state.uiPreview.mode = m.key
					uv.renderPreview()
				end)
				btn:HookScript("OnLeave", function()
					state.uiPreview.skin = nil
					state.uiPreview.mode = nil
					uv.renderPreview()
				end)
			end
			btn:SetScript("OnClick", function()
				state.uiPreview.skin = nil
				state.uiPreview.mode = nil
				local T = getTheme()
				if _G.MerchantMasterDB then _G.MerchantMasterDB.uiThemeMode = m.key end
				if T and T.GetSkin and T.GetSkin() ~= "standard" and ns.app and ns.app.applyUiSkin then
					if T.SetMode then T.SetMode(m.key, true) end
					ns.app.applyUiSkin("standard")
				elseif T and T.SetMode then
					T.SetMode(m.key)
				end
				uv.sync()
			end)
			attachTooltip(btn, m.label, {
				"Switches Modern Glass between Dark and Light mode.",
			})
			uv.modeBtns[m.key] = btn
		end
	end

	local tblHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	tblHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -202)
	tblHdr:SetText("Table Style")

	do
		local styles = {
			{ key = "t5_ruled",  label = "Ruled Lines" },
			{ key = "t5_well",   label = "Deep Well" },
			{ key = "t3_strips", label = "Card Strips" },
			{ key = "classic",   label = "Classic" },
		}
		for i, stInfo in ipairs(styles) do
			local col = (i - 1) % 2
			local row = floor((i - 1) / 2)
			local btn = createButton(leftCard, stInfo.label, 212, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + col * 220, -(220 + row * 28))
			if btn.HookScript then
				btn:HookScript("OnEnter", function()
					state.uiPreview.tableStyle = stInfo.key
					uv.renderPreview()
				end)
				btn:HookScript("OnLeave", function()
					state.uiPreview.tableStyle = nil
					uv.renderPreview()
				end)
			end
			btn:SetScript("OnClick", function()
				state.uiPreview.tableStyle = nil
				if ns.app and ns.app.applyTableStyle then
					ns.app.applyTableStyle(stInfo.key)
				elseif getTheme() and getTheme().SetTableStyle then
					getTheme().SetTableStyle(stInfo.key)
				end
				uv.sync()
			end)
			uv.tableBtns[stInfo.key] = btn
		end
	end

	local pFmtHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	pFmtHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -288)
	pFmtHdr:SetText("Price Display Format")

	do
		local pModes = {
			{ key = "compact",    label = "Standard" },
			{ key = "no_copper",  label = "Gold & Silver" },
			{ key = "full_fixed", label = "00g 00s 00c" },
		}
		for i, pm in ipairs(pModes) do
			local btn = createButton(leftCard, pm.label, 140, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + (i - 1) * 146, -306)
			if btn.HookScript then
				btn:HookScript("OnEnter", function()
					state.uiPreview.priceMode = pm.key
					uv.renderPreview()
				end)
				btn:HookScript("OnLeave", function()
					state.uiPreview.priceMode = nil
					uv.renderPreview()
				end)
			end
			btn:SetScript("OnClick", function()
				state.uiPreview.priceMode = nil
				if ns.app and ns.app.applyPriceDisplayMode then
					ns.app.applyPriceDisplayMode(pm.key)
				end
				uv.sync()
			end)
			uv.priceBtns[pm.key] = btn
		end
	end

	local minStyleHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	minStyleHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -344)
	minStyleHdr:SetText("Minimized HUD Style")

	do
		local minStyles = {
			{
				key = "strip",
				label = "Slim 3-Zone Strip (792x46)",
				desc = "Always-visible 3-zone telemetry strip with Total Wealth, 24h delta + inline sparkline, quick tools, cart pill, AH age, and window controls.",
			},
			{
				key = "pill",
				label = "Minimal Pill + Drawer (512x48)",
				desc = "Ultra-compact ticker pill with expandable pop-down drawer showing 24H Gain, Today's Profit, 1-click tools, and Quick Refresh Shopping List.",
			},
		}
		for i, ms in ipairs(minStyles) do
			local btn = createButton(leftCard, ms.label, 212, 24, { variant = "secondary", fontSize = 10 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + (i - 1) * 220, -362)
			if btn.HookScript then
				btn:HookScript("OnEnter", function()
					state.uiPreview.minimizedStyle = ms.key
					uv.renderPreview()
				end)
				btn:HookScript("OnLeave", function()
					state.uiPreview.minimizedStyle = nil
					uv.renderPreview()
				end)
			end
			btn:SetScript("OnClick", function()
				state.uiPreview.minimizedStyle = nil
				if ns.app and ns.app.setMinimizedStyle then
					ns.app.setMinimizedStyle(ms.key)
				elseif ns.MinimizedBar and ns.MinimizedBar.SetStyle then
					ns.MinimizedBar.SetStyle(ms.key, ns.app)
				elseif _G.MerchantMasterDB then
					_G.MerchantMasterDB.minimizedStyle = ms.key
				end
				uv.sync()
			end)
			attachTooltip(btn, ms.label, { ms.desc, "Click to save and live-switch if currently minimized. Tip: Right-click the minimized bar anytime to swap styles." })
			uv.minStyleBtns[ms.key] = btn
		end
	end

	local minAlwaysOnTopBtn = createButton(leftCard, "Keep Minimized Bar Always On Top (Esc-proof): OFF", 432, 24, { variant = "secondary", fontSize = 10 })
	minAlwaysOnTopBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -390)
	minAlwaysOnTopBtn:SetScript("OnClick", function()
		local cur = (ns.app and ns.app.getMinimizedAlwaysOnTop and ns.app.getMinimizedAlwaysOnTop())
			or (_G.MerchantMasterDB and _G.MerchantMasterDB.minimizedAlwaysOnTop == true)
			or false
		local nextVal = not cur
		if ns.app and ns.app.setMinimizedAlwaysOnTop then
			ns.app.setMinimizedAlwaysOnTop(nextVal)
		elseif _G.MerchantMasterDB then
			_G.MerchantMasterDB.minimizedAlwaysOnTop = nextVal
		end
		uv.sync()
	end)
	attachTooltip(minAlwaysOnTopBtn, "Keep Minimized Bar Always On Top (Esc-proof)", {
		"Keeps the minimized HUD elevated above normal windows (HIGH strata), ignores Escape, and auto-opens minimized on login.",
		"Explicitly clicking the X close button hides it for the current session without clearing this setting.",
	})
	uv.minAlwaysOnTopBtn = minAlwaysOnTopBtn

	local posHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	posHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -426)
	posHdr:SetText("Window Positions")

	local resetPosBtn = createButton(leftCard, "Reset Window Positions", 188, 24, { variant = "secondary", fontSize = 11 })
	resetPosBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -444)
	resetPosBtn:SetScript("OnClick", function()
		if ns.app and ns.app.resetWindowPositions then
			ns.app.resetWindowPositions()
		elseif ns.Window and ns.Window.ClearSavedPosition then
			ns.Window.ClearSavedPosition(nil)
		end
	end)
	attachTooltip(resetPosBtn, "Reset Window Positions", {
		"Clears saved positions for MerchantMaster, Disenchant Helper, Crafter/Trade Strip, and Shopping List so they return to smart default spawning.",
	})
	uv.resetPosBtn = resetPosBtn

	local currencyShortcutBtn = createButton(leftCard, "Customize Currency...", 176, 24, { variant = "secondary", fontSize = 11 })
	currencyShortcutBtn:SetPoint("LEFT", resetPosBtn, "RIGHT", 8, 0)
	currencyShortcutBtn:SetScript("OnClick", function()
		if ns.app and type(ns.app.setTab) == "function" then
			ns.app.setTab("console_currency")
		else
			UI.Show("console_currency")
		end
	end)
	attachTooltip(currencyShortcutBtn, "Customize Currency Display", {
		"Opens Console -> Currency (/mm currency) for text colors, coin icons vs g/s/c, zero-padded units, custom patterns, and per-section formats.",
	})
	uv.currencyShortcutBtn = currencyShortcutBtn

	local sidebarCollapseBtn = createButton(leftCard, "Collapsible Hover Sidebar: OFF", 248, 24, { variant = "secondary", fontSize = 11 })
	sidebarCollapseBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -476)
	sidebarCollapseBtn:SetScript("OnClick", function()
		local cur = (ns.app and ns.app.isSidebarCollapsed and ns.app.isSidebarCollapsed())
			or (_G.MerchantMasterDB and _G.MerchantMasterDB.sidebarCollapsed == true) or false
		if ns.app and ns.app.setSidebarCollapsed then
			ns.app.setSidebarCollapsed(not cur)
		elseif _G.MerchantMasterDB then
			_G.MerchantMasterDB.sidebarCollapsed = not cur
		end
		uv.sync()
	end)
	attachTooltip(sidebarCollapseBtn, "Collapsible Hover Sidebar", {
		"Collapses the left sidebar into a 36px slim rail and shrinks the window to reclaim real screen space.",
		"Hover the slim left rail anytime to reveal the full sidebar as a floating overlay.",
	})
	uv.sidebarCollapseBtn = sidebarCollapseBtn

	local reducedMotionBtn = createButton(leftCard, "Reduced Motion: OFF", 176, 24, { variant = "secondary", fontSize = 11 })
	reducedMotionBtn:SetPoint("LEFT", sidebarCollapseBtn, "RIGHT", 8, 0)
	reducedMotionBtn:SetScript("OnClick", function()
		local T = getTheme()
		local cur = (T and type(T.AnimationsDisabled) == "function" and T.AnimationsDisabled())
			or (_G.MerchantMasterDB and _G.MerchantMasterDB.reducedMotion == true) or false
		if T and type(T.SetAnimationsDisabled) == "function" then
			T.SetAnimationsDisabled(not cur)
		elseif _G.MerchantMasterDB then
			_G.MerchantMasterDB.reducedMotion = not cur
		end
		uv.sync()
	end)
	attachTooltip(reducedMotionBtn, "Reduced Motion", {
		"Disables UI slide, hover fade, and scan spinner animations so controls jump immediately to their final state.",
		"Saved per account in MerchantMasterDB.reducedMotion.",
	})
	uv.reducedMotionBtn = reducedMotionBtn

	local uiNote = makeFs(leftCard, 11, "regular", "textSecondary")
	uiNote:SetPoint("BOTTOMLEFT", leftCard, "BOTTOMLEFT", 14, 14)
	uiNote:SetPoint("BOTTOMRIGHT", leftCard, "BOTTOMRIGHT", -14, 14)
	if uiNote.SetWordWrap then uiNote:SetWordWrap(true) end
	uiNote:SetText("Hover any option above to preview changes on the right without applying them. Click any button to save immediately.")
	uv.uiNote = uiNote
	uv.vscroll = state.newCardVScroll(leftCard, nil, function()
		local list = { minAlwaysOnTopBtn, resetPosBtn, currencyShortcutBtn, sidebarCollapseBtn, reducedMotionBtn }
		for _, tbl in ipairs({ uv.skinBtns, uv.modeBtns, uv.tableBtns, uv.priceBtns, uv.minStyleBtns }) do
			for _, b in pairs(tbl) do list[#list + 1] = b end
		end
		return list
	end)

	-- Right Card: Live UI Preview Canvas
	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	uv.rightCard = rightCard

	local pHeaderFs = makeFs(rightCard, 13, "semibold", "text")
	pHeaderFs:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -12)
	if pHeaderFs.SetWordWrap then pHeaderFs:SetWordWrap(false) end
	if pHeaderFs.SetMaxLines then pHeaderFs:SetMaxLines(1) end
	pHeaderFs:SetText("Live Preview")
	uv.pHeaderFs = pHeaderFs

	local pMetaFs = makeFs(rightCard, 11, "regular", "textSecondary", "RIGHT")
	pMetaFs:SetPoint("TOPLEFT", pHeaderFs, "TOPRIGHT", 10, -1)
	pMetaFs:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -13)
	if pMetaFs.SetWordWrap then pMetaFs:SetWordWrap(false) end
	if pMetaFs.SetMaxLines then pMetaFs:SetMaxLines(1) end
	pMetaFs:SetText("--")
	uv.pMetaFs = pMetaFs

	local pSep = createSeparator(rightCard)
	pSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -34)
	pSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -34)

	-- Miniature MerchantMaster frame
	local miniWin = CreateFrame("Frame", nil, rightCard)
	miniWin:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 16, -46)
	miniWin:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -16, 44)
	uv.miniWin = miniWin
	local miniWinBg = miniWin:CreateTexture(nil, "BACKGROUND", nil, 0)
	miniWinBg:SetAllPoints(miniWin)
	uv.miniWinBg = miniWinBg

	local miniSide = CreateFrame("Frame", nil, miniWin)
	miniSide:SetPoint("TOPLEFT", miniWin, "TOPLEFT", 0, 0)
	miniSide:SetPoint("BOTTOMLEFT", miniWin, "BOTTOMLEFT", 0, 0)
	miniSide:SetWidth(120)
	uv.miniSide = miniSide
	local miniSideBg = miniSide:CreateTexture(nil, "BACKGROUND", nil, 1)
	miniSideBg:SetAllPoints(miniSide)
	uv.miniSideBg = miniSideBg

	local miniBrand = miniSide:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	miniBrand:SetPoint("TOPLEFT", miniSide, "TOPLEFT", 10, -10)
	applyFont(miniBrand, 11, "semibold")
	miniBrand:SetText("MerchantMaster")
	uv.miniBrand = miniBrand

	local navLabels = { "Today's Overview", "All Recipes", "Waylaid Crates", "Gap Sniper" }
	for i, lbl in ipairs(navLabels) do
		local nf = CreateFrame("Frame", nil, miniSide)
		nf:SetHeight(20)
		nf:SetPoint("TOPLEFT", miniSide, "TOPLEFT", 8, -(36 + (i - 1) * 24))
		nf:SetPoint("TOPRIGHT", miniSide, "TOPRIGHT", -8, -(36 + (i - 1) * 24))
		local nbg = nf:CreateTexture(nil, "BACKGROUND", nil, 2)
		nbg:SetAllPoints(nf)
		local nfs = nf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		nfs:SetPoint("LEFT", nf, "LEFT", 8, 0)
		nfs:SetJustifyH("LEFT")
		applyFont(nfs, 10, i == 1 and "semibold" or "regular")
		nfs:SetText(lbl)
		uv.navItems[i] = { frame = nf, bg = nbg, fs = nfs, active = (i == 1) }
	end

	local miniWallet = CreateFrame("Frame", nil, miniSide)
	miniWallet:SetHeight(48)
	miniWallet:SetPoint("BOTTOMLEFT", miniSide, "BOTTOMLEFT", 8, 8)
	miniWallet:SetPoint("BOTTOMRIGHT", miniSide, "BOTTOMRIGHT", -8, 8)
	local mwBg = miniWallet:CreateTexture(nil, "BACKGROUND", nil, 2)
	mwBg:SetAllPoints(miniWallet)
	local mwLbl = miniWallet:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	mwLbl:SetPoint("TOPLEFT", miniWallet, "TOPLEFT", 8, -7)
	applyFont(mwLbl, 9, "regular")
	mwLbl:SetText("Character Gold")
	local mwVal = miniWallet:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	mwVal:SetPoint("BOTTOMLEFT", miniWallet, "BOTTOMLEFT", 8, 7)
	applyFont(mwVal, 11, "semibold")
	uv.miniWallet = { bg = mwBg, lbl = mwLbl, val = mwVal }

	local miniToolbar = CreateFrame("Frame", nil, miniWin)
	miniToolbar:SetHeight(32)
	miniToolbar:SetPoint("TOPLEFT", miniSide, "TOPRIGHT", 8, -8)
	miniToolbar:SetPoint("TOPRIGHT", miniWin, "TOPRIGHT", -8, -8)
	local mtBg = miniToolbar:CreateTexture(nil, "BACKGROUND", nil, 1)
	mtBg:SetAllPoints(miniToolbar)
	local mtPill = CreateFrame("Frame", nil, miniToolbar)
	mtPill:SetSize(88, 20)
	mtPill:SetPoint("LEFT", miniToolbar, "LEFT", 8, 0)
	local mtPillBg = mtPill:CreateTexture(nil, "BACKGROUND", nil, 2)
	mtPillBg:SetAllPoints(mtPill)
	local mtPillFs = mtPill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	mtPillFs:SetPoint("CENTER", 0, 0)
	applyFont(mtPillFs, 10, "semibold")
	mtPillFs:SetText("Craftable Now")
	local mtStat = miniToolbar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	mtStat:SetPoint("RIGHT", miniToolbar, "RIGHT", -8, 0)
	applyFont(mtStat, 10, "regular")
	mtStat:SetText("Normal-Horde | Live AH")
	uv.miniToolbar = { bg = mtBg, pillBg = mtPillBg, pillFs = mtPillFs, statFs = mtStat }

	for i = 1, 2 do
		local kc = CreateFrame("Frame", nil, miniWin)
		kc:SetHeight(56)
		local kbg = kc:CreateTexture(nil, "BACKGROUND", nil, 1)
		kbg:SetAllPoints(kc)
		local kt = kc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		kt:SetPoint("TOPLEFT", kc, "TOPLEFT", 10, -8)
		applyFont(kt, 10, "semibold")
		kt:SetText(i == 1 and "BEST CRAFT PROFIT" or "DAILY SPREAD")
		local kv = kc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		kv:SetPoint("BOTTOMLEFT", kc, "BOTTOMLEFT", 10, 10)
		applyFont(kv, 13, "semibold")
		uv.kpis[i] = { frame = kc, bg = kbg, titleFs = kt, valFs = kv }
	end

	local miniTable = CreateFrame("Frame", nil, miniWin)
	miniTable:SetPoint("TOPLEFT", miniToolbar, "BOTTOMLEFT", 0, -68)
	miniTable:SetPoint("BOTTOMRIGHT", miniWin, "BOTTOMRIGHT", -8, 8)
	local tblBg = miniTable:CreateTexture(nil, "BACKGROUND", nil, 1)
	tblBg:SetAllPoints(miniTable)
	uv.miniTable = miniTable
	uv.miniTableBg = tblBg

	local thName = miniTable:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	thName:SetPoint("TOPLEFT", miniTable, "TOPLEFT", 10, -6)
	applyFont(thName, 10, "semibold")
	thName:SetText("Recipe / Item")
	local thBuy = miniTable:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	thBuy:SetPoint("TOPRIGHT", miniTable, "TOPRIGHT", -96, -6)
	thBuy:SetWidth(84)
	thBuy:SetJustifyH("RIGHT")
	applyFont(thBuy, 10, "semibold")
	thBuy:SetText("Cost")
	local thProfit = miniTable:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	thProfit:SetPoint("TOPRIGHT", miniTable, "TOPRIGHT", -10, -6)
	thProfit:SetWidth(84)
	thProfit:SetJustifyH("RIGHT")
	applyFont(thProfit, 10, "semibold")
	thProfit:SetText("Net Profit")
	local thDiv = miniTable:CreateTexture(nil, "ARTWORK")
	thDiv:SetHeight(1)
	thDiv:SetPoint("TOPLEFT", miniTable, "TOPLEFT", 6, -22)
	thDiv:SetPoint("TOPRIGHT", miniTable, "TOPRIGHT", -6, -22)
	uv.tblHeaders = { thName, thBuy, thProfit, div = thDiv }

	local sampleItems = {
		{ name = "Flask of Supreme Power", cost = 214550, profit = 68500 },
		{ name = "Elixir of Mongoose",     cost = 52400,  profit = 18250 },
		{ name = "Major Mana Potion",      cost = 31800,  profit = 9400 },
		{ name = "Solid Dynamite",         cost = 1850,   profit = -340 },
	}
	for i, si in ipairs(sampleItems) do
		local rf = CreateFrame("Frame", nil, miniTable)
		rf:SetHeight(24)
		rf:SetPoint("TOPLEFT", miniTable, "TOPLEFT", 6, -(26 + (i - 1) * 28))
		rf:SetPoint("TOPRIGHT", miniTable, "TOPRIGHT", -6, -(26 + (i - 1) * 28))
		local rbg = rf:CreateTexture(nil, "BACKGROUND", nil, 2)
		rbg:SetAllPoints(rf)
		local rline = rf:CreateTexture(nil, "ARTWORK")
		rline:SetHeight(1)
		rline:SetPoint("BOTTOMLEFT", rf, "BOTTOMLEFT", 0, 0)
		rline:SetPoint("BOTTOMRIGHT", rf, "BOTTOMRIGHT", 0, 0)
		local nFs = rf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		nFs:SetPoint("LEFT", rf, "LEFT", 6, 0)
		nFs:SetPoint("RIGHT", rf, "RIGHT", -182, 0)
		nFs:SetJustifyH("LEFT")
		if nFs.SetWordWrap then nFs:SetWordWrap(false) end
		applyFont(nFs, 11, "regular")
		nFs:SetText(si.name)
		local bFs = rf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		bFs:SetPoint("RIGHT", rf, "RIGHT", -90, 0)
		bFs:SetWidth(84)
		bFs:SetJustifyH("RIGHT")
		applyFont(bFs, 11, "regular")
		local pFs = rf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		pFs:SetPoint("RIGHT", rf, "RIGHT", -6, 0)
		pFs:SetWidth(84)
		pFs:SetJustifyH("RIGHT")
		applyFont(pFs, 11, "semibold")
		uv.sampleRows[i] = { frame = rf, bg = rbg, line = rline, nameFs = nFs, buyFs = bFs, profitFs = pFs, sample = si }
	end

	local pFooterFs = makeFs(rightCard, 11, "regular", "textSecondary")
	pFooterFs:SetPoint("BOTTOMLEFT", rightCard, "BOTTOMLEFT", 16, 14)
	pFooterFs:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -16, 14)
	pFooterFs:SetText("Hover Skin, Mode, Table Style, or Price Format to preview above - Minimized HUD switches live or via right-click.")
	uv.pFooterFs = pFooterFs

	function uv.renderPreview()
		local T = getTheme()
		local curSkin = (T and T.GetSkin and T.GetSkin()) or "goblin"
		local curMode = (T and T.GetMode and T.GetMode()) or "dark"
		local curTbl = (T and T.GetTableStyle and T.GetTableStyle()) or "t5_ruled"
		local globalSt = T and type(T.GetCurrencySectionState) == "function"
			and T.GetCurrencySectionState("global") or nil
		local curPrice = (globalSt and (globalSt.formatMode or (globalSt.style and globalSt.style.formatMode)))
			or (T and T.GetPriceDisplayMode and T.GetPriceDisplayMode())
			or "compact"
		local curMinStyle = (ns.app and ns.app.getMinimizedStyle and ns.app.getMinimizedStyle())
			or ((_G.MerchantMasterDB and _G.MerchantMasterDB.minimizedStyle == "pill") and "pill" or "strip")

		local isHovering = (state.uiPreview.skin ~= nil) or (state.uiPreview.mode ~= nil)
			or (state.uiPreview.tableStyle ~= nil) or (state.uiPreview.priceMode ~= nil)
			or (state.uiPreview.minimizedStyle ~= nil)
		local isHoveringPrice = (state.uiPreview.priceMode ~= nil)
		local pSkin = state.uiPreview.skin or curSkin
		local pMode = state.uiPreview.mode or curMode
		local pTbl = state.uiPreview.tableStyle or curTbl
		local pPrice = state.uiPreview.priceMode or curPrice
		local pMinStyle = state.uiPreview.minimizedStyle or curMinStyle

		local pPal = resolvePreviewPalette(pSkin, pMode)
		local pPriceLabel = pPrice
		local function fmtPreviewAmt(copper, signed)
			if T and type(T.FormatCurrency) == "function" then
				return T.FormatCurrency(copper, {
					signed = signed,
					section = "global",
					modeOverride = isHoveringPrice and pPrice or nil,
					paletteOverride = pPal,
				})
			end
			return "--"
		end

		pHeaderFs:SetText(isHovering and "Live Preview (Hovering)" or "Live Preview (Active)")
		local minHudTag = (pMinStyle == "pill") and "Pill 512x48" or "Strip 792x46"
		local rcW = (rightCard.GetWidth and tonumber(rightCard:GetWidth())) or 520
		applyFont(pMetaFs, (rcW > 0 and rcW < 580) and 10 or 11, "regular")
		pMetaFs:SetText(format("Skin: %s | Table: %s | Price: %s | HUD: %s",
			pSkin == "standard" and ("standard-" .. pMode) or pSkin, pTbl, pPriceLabel, minHudTag))
		if state.uiPreview.minimizedStyle == "pill" then
			pFooterFs:SetText("Minimized HUD: Minimal Pill (512x48) + Pop-Down Drawer (24H Gain, Today's Profit, 1-click tools, Cart Refresh).")
		elseif state.uiPreview.minimizedStyle == "strip" then
			pFooterFs:SetText("Minimized HUD: Slim 3-Zone Strip (792x46) with inline 24h sparkline, quick tools, cart pill, and AH age.")
		else
			pFooterFs:SetText("Hover Skin, Mode, Table Style, or Price Format to preview above - Minimized HUD switches live or via right-click.")
		end

		miniWinBg:SetColorTexture(solidColor(pPal.winBg))
		miniSideBg:SetColorTexture(solidColor(pPal.sidebarBg))
		setFsColor(miniBrand, pPal.titleCream or pPal.text)

		for _, ni in ipairs(uv.navItems) do
			if ni.active then
				local nac = pPal.navActiveBg or pPal.accentBlue
				ni.bg:SetColorTexture(nac[1] or 0.3, nac[2] or 0.5, nac[3] or 0.8, 0.30)
				setFsColor(ni.fs, pPal.text)
			else
				ni.bg:SetColorTexture(0, 0, 0, 0)
				setFsColor(ni.fs, pPal.textSecondary)
			end
		end
		uv.miniWallet.bg:SetColorTexture(solidColor(pPal.cardBg))
		setFsColor(uv.miniWallet.lbl, pPal.textSecondary)
		setFsColor(uv.miniWallet.val, pPal.text)
		uv.miniWallet.val:SetText(fmtPreviewAmt(12485670, false))

		uv.miniToolbar.bg:SetColorTexture(solidColor(pPal.toolbarBg or pPal.cardBg))
		uv.miniToolbar.pillBg:SetColorTexture(solidColor(pPal.accentBlue))
		setFsColor(uv.miniToolbar.pillFs, pPal.textOnAccent or pPal.text)
		setFsColor(uv.miniToolbar.statFs, pPal.textSecondary)
		uv.miniToolbar.statFs:SetText(hasSnapshotsAny() and "Normal-Horde | Snap 4m" or "Normal-Horde | Live AH")

		uv.kpis[1].bg:SetColorTexture(solidColor(pPal.cardBg))
		setFsColor(uv.kpis[1].titleFs, pPal.textSecondary)
		setFsColor(uv.kpis[1].valFs, pPal.accentGreen or pPal.text)
		uv.kpis[1].valFs:SetText(fmtPreviewAmt(124580, true))

		uv.kpis[2].bg:SetColorTexture(solidColor(pPal.cardBg))
		setFsColor(uv.kpis[2].titleFs, pPal.textSecondary)
		setFsColor(uv.kpis[2].valFs, pPal.text)
		uv.kpis[2].valFs:SetText(fmtPreviewAmt(214850, false))

		-- Table container & style preview
		if pTbl == "t5_well" then
			uv.miniTableBg:SetColorTexture(solidColor(pPal.cardAltBg))
		else
			uv.miniTableBg:SetColorTexture(solidColor(pPal.cardBg))
		end
		for idx = 1, 3 do
			setFsColor(uv.tblHeaders[idx], pPal.textSecondary)
		end
		local sep = pPal.separator or { 0.4, 0.4, 0.4, 0.5 }
		uv.tblHeaders.div:SetColorTexture(sep[1] or 0.4, sep[2] or 0.4, sep[3] or 0.4, sep[4] or 0.5)

		for idx, row in ipairs(uv.sampleRows) do
			if pTbl == "t3_strips" then
				row.bg:SetColorTexture(solidColor(pPal.cardAltBg))
				row.line:Hide()
			elseif pTbl == "t5_well" then
				if (idx % 2) == 0 then
					local cb = pPal.cardBg
					row.bg:SetColorTexture(cb[1] or 0.2, cb[2] or 0.2, cb[3] or 0.2, 0.55)
				else
					row.bg:SetColorTexture(0, 0, 0, 0)
				end
				row.line:Hide()
			elseif pTbl == "classic" then
				if (idx % 2) == 0 then
					row.bg:SetColorTexture(solidColor(pPal.cardAltBg))
				else
					row.bg:SetColorTexture(solidColor(pPal.cardBg))
				end
				row.line:Show()
				row.line:SetColorTexture(sep[1] or 0.4, sep[2] or 0.4, sep[3] or 0.4, 0.35)
			else -- t5_ruled
				row.bg:SetColorTexture(0, 0, 0, 0)
				row.line:Show()
				row.line:SetColorTexture(sep[1] or 0.4, sep[2] or 0.4, sep[3] or 0.4, 0.55)
			end
			setFsColor(row.nameFs, pPal.text)
			setFsColor(row.buyFs, pPal.textSecondary)
			row.buyFs:SetText(fmtPreviewAmt(row.sample.cost, false))
			local isPos = row.sample.profit >= 0
			setFsColor(row.profitFs, isPos and (pPal.accentGreen or pPal.text) or (pPal.accentRed or pPal.text))
			row.profitFs:SetText(fmtPreviewAmt(row.sample.profit, true))
		end
	end

	function uv.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		local lcW = max(450, floor((w - 10) * 0.47))
		leftCard:SetWidth(lcW)
		local rcW = max(100, w - lcW - 10)
		applyFont(pMetaFs, (rcW < 580) and 10 or 11, "regular")
		local mw = (miniWin.GetWidth and miniWin:GetWidth()) or 480
		if mw <= 0 then mw = 480 end

		-- UIUX-54: narrow miniature window (< 360px) drops the sidebar and the Cost column
		local narrow = (mw < 360)
		miniSide:SetShown(not narrow)
		miniToolbar:ClearAllPoints()
		if narrow then
			miniToolbar:SetPoint("TOPLEFT", miniWin, "TOPLEFT", 8, -8)
		else
			miniToolbar:SetPoint("TOPLEFT", miniSide, "TOPRIGHT", 8, -8)
		end
		miniToolbar:SetPoint("TOPRIGHT", miniWin, "TOPRIGHT", -8, -8)
		local tbW = narrow and (mw - 16) or (mw - 136)
		uv.miniToolbar.statFs:SetShown(tbW >= 250)
		local showCost = (tbW >= 270)
		uv.tblHeaders[2]:SetShown(showCost)
		for _, row in ipairs(uv.sampleRows) do
			row.buyFs:SetShown(showCost)
			row.nameFs:ClearAllPoints()
			row.nameFs:SetPoint("LEFT", row.frame, "LEFT", 6, 0)
			row.nameFs:SetPoint("RIGHT", row.frame, "RIGHT", showCost and -182 or -96, 0)
		end

		local kw = max(narrow and 84 or 120, floor((tbW - 8) / 2))
		uv.kpis[1].frame:ClearAllPoints()
		uv.kpis[1].frame:SetPoint("TOPLEFT", miniToolbar, "BOTTOMLEFT", 0, -6)
		uv.kpis[1].frame:SetWidth(kw)
		uv.kpis[2].frame:ClearAllPoints()
		uv.kpis[2].frame:SetPoint("TOPLEFT", uv.kpis[1].frame, "TOPRIGHT", 8, 0)
		uv.kpis[2].frame:SetPoint("TOPRIGHT", miniToolbar, "BOTTOMRIGHT", 0, -6)

		-- UIUX-54: leftCard vertical overflow at short heights (540px windows): scroll + hide footer note
		local lcH = (leftCard.GetHeight and leftCard:GetHeight()) or 0
		uiNote:SetShown(lcH <= 0 or lcH >= 554)
		uv.vscroll.apply(lcH, 514)
	end

	function uv.sync()
		local T = getTheme()
		local curSkin = (T and T.GetSkin and T.GetSkin()) or "goblin"
		local curMode = (T and T.GetMode and T.GetMode()) or "dark"
		local curTbl = (T and T.GetTableStyle and T.GetTableStyle()) or "t5_ruled"
		local globalSt = T and type(T.GetCurrencySectionState) == "function"
			and T.GetCurrencySectionState("global") or nil
		local curPrice = (globalSt and (globalSt.formatMode or (globalSt.style and globalSt.style.formatMode)))
			or (T and T.GetPriceDisplayMode and T.GetPriceDisplayMode())
			or "compact"
		local curMinStyle = (ns.app and ns.app.getMinimizedStyle and ns.app.getMinimizedStyle())
			or ((_G.MerchantMasterDB and _G.MerchantMasterDB.minimizedStyle == "pill") and "pill" or "strip")
		local sbCollapsed = (ns.app and ns.app.isSidebarCollapsed and ns.app.isSidebarCollapsed())
			or (_G.MerchantMasterDB and _G.MerchantMasterDB.sidebarCollapsed == true) or false
		for k, b in pairs(uv.skinBtns) do
			if b.SetActive then b:SetActive(k == curSkin) end
		end
		for k, b in pairs(uv.modeBtns) do
			if b.SetActive then b:SetActive(curSkin == "standard" and k == curMode) end
		end
		for k, b in pairs(uv.tableBtns) do
			if b.SetActive then b:SetActive(k == curTbl) end
		end
		for k, b in pairs(uv.priceBtns) do
			if b.SetActive then b:SetActive(k == curPrice) end
		end
		for k, b in pairs(uv.minStyleBtns) do
			if b.SetActive then b:SetActive(k == curMinStyle) end
		end
		if uv.minAlwaysOnTopBtn then
			local pinnedOn = (ns.app and ns.app.getMinimizedAlwaysOnTop and ns.app.getMinimizedAlwaysOnTop())
				or (_G.MerchantMasterDB and _G.MerchantMasterDB.minimizedAlwaysOnTop == true)
				or false
			setButtonLabel(uv.minAlwaysOnTopBtn, "Keep Minimized Bar Always On Top (Esc-proof): " .. (pinnedOn and "ON" or "OFF"))
			if uv.minAlwaysOnTopBtn.SetActive then uv.minAlwaysOnTopBtn:SetActive(pinnedOn) end
		end
		if uv.sidebarCollapseBtn then
			setButtonLabel(uv.sidebarCollapseBtn, "Collapsible Hover Sidebar: " .. (sbCollapsed and "ON" or "OFF"))
			if uv.sidebarCollapseBtn.SetActive then uv.sidebarCollapseBtn:SetActive(sbCollapsed) end
		end
		if uv.reducedMotionBtn then
			local rmOn = (T and type(T.AnimationsDisabled) == "function" and T.AnimationsDisabled())
				or (_G.MerchantMasterDB and _G.MerchantMasterDB.reducedMotion == true) or false
			setButtonLabel(uv.reducedMotionBtn, "Reduced Motion: " .. (rmOn and "ON" or "OFF"))
			if uv.reducedMotionBtn.SetActive then uv.reducedMotionBtn:SetActive(rmOn) end
		end
		uv.renderPreview()
	end

	function uv.refresh()
		uv.sync()
	end

	state.uiControls = uv
	return uv
end

---------------------------------------------------------------------------------------------------
-- Sub-View 8B: Currency Display Personalization (console_currency)
---------------------------------------------------------------------------------------------------

local function buildCurrencyView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -34)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local cv = {
		frame = frame,
		catBtns = {},
		colorBtns = {},
		unitBtns = {},
		formatBtns = {},
		previewRows = {},
		overrideRows = {},
		_syncingPattern = false,
		_lastPatternAppliedMsg = nil,
	}

	local CATEGORIES = {
		{ key = "Global",      label = "Global",      w = 64, primary = "global" },
		{ key = "Strips & AH", label = "Strips & AH", w = 88, primary = "mm_merchant" },
		{ key = "Overviews",   label = "Overviews",   w = 80, primary = "overviews" },
		{ key = "Tables",      label = "Tables",      w = 64, primary = "tables" },
		{ key = "Tooltips",    label = "Tooltips",    w = 72, primary = "tooltips" },
	}

	local SAMPLE_ROWS = {
		{ label = "AH Price (Rising)",     copper = 20000,    signed = false, marketDir = 1 },
		{ label = "AH Price (Falling)",    copper = 10502,    signed = false, marketDir = -1 },
		{ label = "Portfolio / High Gold", copper = 25641234, signed = false, marketDir = 0 },
		{ label = "24h Change (Down)",     copper = -4000,    signed = true,  marketDir = -1 },
		{ label = "Profit / Impact (Up)",  copper = 500000,   signed = true,  marketDir = 1 },
		{ label = "Low Copper Value",      copper = 85,       signed = false, marketDir = 0 },
	}

	local COLOR_LABELS = { market = "Market (Green / Red)", currency = "Currency Colors", mono = "White / Black" }
	local UNIT_LABELS = { text = "Letters (g s c)", icons = "Coin Icons" }
	local FORMAT_LABELS = {
		compact = "Standard",
		zero_padded = "0g00s00c",
		fixed_4g = "0000g00s00c",
		unpadded_all = "0g0s0c",
		no_copper = "Gold & Silver",
		full_fixed = "00g 00s 00c",
		custom = "Custom",
	}

	local function sectionInfo(secKey)
		local T = getTheme()
		local byKey = T and T.CURRENCY_SECTION_BY_KEY
		return (byKey and byKey[secKey]) or { key = "global", label = "Global Default", group = "Global", hint = "" }
	end

	local function sectionStatusTag(secKey)
		local T = getTheme()
		if not T or type(T.GetCurrencySectionState) ~= "function" then return "Default", "hexSecondary" end
		local st = T.GetCurrencySectionState(secKey)
		if st.source == "custom" then
			return "Custom", "hexGreen"
		elseif st.source == "builtin" then
			return "Default", "hexGold"
		elseif st.inheritedFrom then
			local pInfo = sectionInfo(st.inheritedFrom)
			return "Inherits: " .. (pInfo.label or st.inheritedFrom), "hexBlue"
		end
		return "Default", "hexSecondary"
	end

	local function clearHoverPreview()
		state.currencyPreview.colorMode = nil
		state.currencyPreview.unitStyle = nil
		state.currencyPreview.formatMode = nil
		state.currencyPreview.customPattern = nil
		state.currencyPreview.hideLeadingZeros = nil
	end

	local function applySectionPatch(patch)
		local T = getTheme()
		local secKey = state.currencySection or "global"
		clearHoverPreview()
		if ns.app and type(ns.app.applyCurrencyConfig) == "function" then
			ns.app.applyCurrencyConfig(secKey, patch)
		elseif T and type(T.SetCurrencySectionConfig) == "function" then
			T.SetCurrencySectionConfig(secKey, patch)
		end
		cv.sync()
	end

	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(478)
	cv.leftCard = leftCard

	local lTitle = makeFs(leftCard, 13, "semibold", "text")
	lTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -12)
	lTitle:SetText("Currency Display Settings (Hover to Preview)")

	local catHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	catHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -36)
	catHdr:SetText("Category & Target Section")

	do
		local cx = 14
		for _, cat in ipairs(CATEGORIES) do
			local btn = createButton(leftCard, cat.label, cat.w, 22, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", cx, -54)
			btn:SetScript("OnClick", function()
				cv.selectSection(cat.primary)
			end)
			cv.catBtns[cat.key] = btn
			cx = cx + cat.w + 6
		end
	end

	local sectionBtn = createButton(leftCard, "Section: Global Default", 252, 24, { dropdown = true, fontSize = 11 })
	sectionBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -84)
	cv.sectionBtn = sectionBtn

	local sourceBadge = makeFs(leftCard, 10, "semibold", "textSecondary", "RIGHT")
	sourceBadge:SetPoint("TOPLEFT", sectionBtn, "TOPRIGHT", 8, 0)
	sourceBadge:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -84)
	sourceBadge:SetHeight(24)
	if sourceBadge.SetJustifyV then sourceBadge:SetJustifyV("MIDDLE") end
	sourceBadge:SetText("Built-in Default")
	cv.sourceBadge = sourceBadge

	local sectionHintFs = makeFs(leftCard, 10, "regular", "textSecondary", "LEFT")
	sectionHintFs:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -112)
	sectionHintFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -112)
	if sectionHintFs.SetHeight then sectionHintFs:SetHeight(24) end
	if sectionHintFs.SetWordWrap then sectionHintFs:SetWordWrap(true) end
	cv.sectionHintFs = sectionHintFs

	sectionBtn:SetScript("OnClick", function(self)
		local T = getTheme()
		if not (T and type(T.OpenDropDown) == "function") then return end
		local list = (T and T.CURRENCY_SECTIONS) or {}
		local pal = getPal()
		local cat = state.currencyCategory or "Global"
		local opts = {}
		for _, sec in ipairs(list) do
			if sec.group == cat then
				local tagText, tagHexKey = sectionStatusTag(sec.key)
				opts[#opts + 1] = {
					key = sec.key,
					label = format("%s  %s", sec.label or sec.key, ns.Theme.WrapPalColor(tagHexKey, "[" .. tagText .. "]", pal)),
				}
			end
		end
		T.OpenDropDown(self, opts, state.currencySection, function(pickedKey)
			if pickedKey then
				cv.selectSection(pickedKey)
			end
		end, 332)
	end)

	-- Inheritance & group actions
	local inheritBtn = createButton(leftCard, "Inherit from Parent", 184, 22, { variant = "secondary", fontSize = 11 })
	inheritBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -142)
	inheritBtn:SetScript("OnClick", function()
		local secKey = state.currencySection or "global"
		if secKey == "global" then return end
		local T = getTheme()
		clearHoverPreview()
		if ns.app and type(ns.app.clearCurrencySectionOverride) == "function" then
			ns.app.clearCurrencySectionOverride(secKey, true)
		elseif T and type(T.ClearCurrencySectionOverride) == "function" then
			T.ClearCurrencySectionOverride(secKey, true)
		end
		cv.sync()
	end)
	attachTooltip(inheritBtn, "Inherit Parent Format", {
		"Clears this section's custom override (or built-in Watchlist/MM Sell default) so it inherits from its parent group or Global Default.",
	})
	cv.inheritBtn = inheritBtn

	local applyGroupBtn = createButton(leftCard, "Apply to All Sections", 184, 22, { variant = "secondary", fontSize = 11 })
	applyGroupBtn:SetPoint("LEFT", inheritBtn, "RIGHT", 8, 0)
	applyGroupBtn:SetScript("OnClick", function()
		local secKey = state.currencySection or "global"
		if secKey ~= "global" and secKey ~= "overviews" and secKey ~= "tables" then return end
		local T = getTheme()
		clearHoverPreview()
		if ns.app and type(ns.app.applyCurrencyToGroup) == "function" then
			ns.app.applyCurrencyToGroup(secKey)
		elseif T and type(T.ApplyCurrencyToGroup) == "function" then
			T.ApplyCurrencyToGroup(secKey)
		end
		cv.sync()
	end)
	attachTooltip(applyGroupBtn, "Apply Format to Group", {
		"Applies the selected group settings to every child section inside this group and resets child overrides to inherit it.",
	})
	cv.applyGroupBtn = applyGroupBtn

	-- Text Color selector
	local colorHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	colorHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -174)
	colorHdr:SetText("Text Color")

	do
		local T = getTheme()
		local cModes = (T and T.CURRENCY_COLOR_MODES) or {
			{ key = "market", short = "Market", label = "Market (Green / Red)", hint = "" },
			{ key = "currency", short = "Currency", label = "Currency Colors", hint = "" },
			{ key = "mono", short = "Mono", label = "White / Black", hint = "" },
		}
		for i, cm in ipairs(cModes) do
			local btn = createButton(leftCard, cm.label, 136, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + (i - 1) * 143, -192)
			attachTooltip(btn, cm.label, {
				cm.hint or "",
				"Hover to preview on the right without saving.",
			})
			if btn.HookScript then
				btn:HookScript("OnEnter", function()
					state.currencyPreview.colorMode = cm.key
					cv.renderPreview()
				end)
				btn:HookScript("OnLeave", function()
					state.currencyPreview.colorMode = nil
					cv.renderPreview()
				end)
			end
			btn:SetScript("OnClick", function()
				applySectionPatch({ colorMode = cm.key })
			end)
			cv.colorBtns[cm.key] = btn
		end
	end

	-- Unit Style selector (g s c vs Coin Icons)
	local unitHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	unitHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -226)
	unitHdr:SetText("Unit Display")

	do
		local T = getTheme()
		local uStyles = (T and T.CURRENCY_UNIT_STYLES) or {
			{ key = "text", short = "g s c", label = "Letters (g s c)", hint = "" },
			{ key = "icons", short = "Icons", label = "Coin Icons", hint = "" },
		}
		for i, us in ipairs(uStyles) do
			local btn = createButton(leftCard, us.label, 207, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + (i - 1) * 215, -244)
			attachTooltip(btn, us.label, {
				us.hint or "",
				"Hover to preview on the right without saving.",
			})
			if btn.HookScript then
				btn:HookScript("OnEnter", function()
					state.currencyPreview.unitStyle = us.key
					cv.renderPreview()
				end)
				btn:HookScript("OnLeave", function()
					state.currencyPreview.unitStyle = nil
					cv.renderPreview()
				end)
			end
			btn:SetScript("OnClick", function()
				applySectionPatch({ unitStyle = us.key })
			end)
			cv.unitBtns[us.key] = btn
		end
	end

	-- Unit Format & Padding selector
	local fmtHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	fmtHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -278)
	fmtHdr:SetText("Unit Format & Padding")

	do
		local T = getTheme()
		local fModes = (T and T.CURRENCY_FORMAT_MODES) or {
			{ key = "compact", label = "Standard", hint = "" },
			{ key = "zero_padded", label = "0g00s00c", hint = "" },
			{ key = "fixed_4g", label = "0000g00s00c", hint = "" },
			{ key = "unpadded_all", label = "0g0s0c", hint = "" },
			{ key = "no_copper", label = "Gold & Silver", hint = "" },
			{ key = "full_fixed", label = "00g 00s 00c", hint = "" },
			{ key = "custom", label = "Custom", hint = "" },
		}
		for i, fm in ipairs(fModes) do
			local isRow1 = (i <= 4)
			local idxInRow = isRow1 and (i - 1) or (i - 5)
			local btnW = isRow1 and 101 or 136
			local stepX = isRow1 and 107 or 143
			local yOff = isRow1 and -296 or -324
			local btn = createButton(leftCard, fm.label, btnW, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + idxInRow * stepX, yOff)
			attachTooltip(btn, fm.label, {
				fm.hint or "",
				"Hover to preview on the right without saving.",
			})
			if btn.HookScript then
				btn:HookScript("OnEnter", function()
					state.currencyPreview.formatMode = fm.key
					cv.renderPreview()
				end)
				btn:HookScript("OnLeave", function()
					state.currencyPreview.formatMode = nil
					cv.renderPreview()
				end)
			end
			btn:SetScript("OnClick", function()
				applySectionPatch({ formatMode = fm.key })
			end)
			cv.formatBtns[fm.key] = btn
		end
	end

	-- Hide Leading Zero Units (Indented Look) toggle
	local hideLeadingZerosBtn = createButton(leftCard, "Hide Leading Zeros: OFF", 216, 24, { variant = "secondary", fontSize = 11 })
	hideLeadingZerosBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -356)
	attachTooltip(hideLeadingZerosBtn, "Hide Leading Zero Units (Indented Look)", {
		"Drops unused leading units (0g, 00s) while keeping lower units padded so right-aligned columns stay stepped and aligned (e.g. 5g 00s 00c, 50s 00c, 85c).",
		"Available for 0g00s00c, 00g 00s 00c, 0g0s0c, and Custom formats. Hover to preview without saving.",
	})
	if hideLeadingZerosBtn.HookScript then
		hideLeadingZerosBtn:HookScript("OnEnter", function()
			local T = getTheme()
			local secKey = state.currencySection or "global"
			local curSt = (T and type(T.GetCurrencySectionState) == "function" and T.GetCurrencySectionState(secKey)) or {}
			local pol = (T and type(T.GetCurrencyLeadingZeroPolicy) == "function" and T.GetCurrencyLeadingZeroPolicy(curSt.formatMode)) or "toggle"
			if pol ~= "toggle" then return end
			state.currencyPreview.hideLeadingZeros = not (curSt.hideLeadingZeros == true)
			cv.renderPreview()
		end)
		hideLeadingZerosBtn:HookScript("OnLeave", function()
			state.currencyPreview.hideLeadingZeros = nil
			cv.renderPreview()
		end)
	end
	hideLeadingZerosBtn:SetScript("OnClick", function()
		local T = getTheme()
		local secKey = state.currencySection or "global"
		local curSt = (T and type(T.GetCurrencySectionState) == "function" and T.GetCurrencySectionState(secKey)) or {}
		local pol = (T and type(T.GetCurrencyLeadingZeroPolicy) == "function" and T.GetCurrencyLeadingZeroPolicy(curSt.formatMode)) or "toggle"
		if pol ~= "toggle" then return end
		applySectionPatch({ hideLeadingZeros = not (curSt.hideLeadingZeros == true) })
	end)
	cv.hideLeadingZerosBtn = hideLeadingZerosBtn

	local hideLeadingZerosHintFs = makeFs(leftCard, 10, "regular", "textSecondary", "LEFT")
	hideLeadingZerosHintFs:SetPoint("TOPLEFT", hideLeadingZerosBtn, "TOPRIGHT", 8, 0)
	hideLeadingZerosHintFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -356)
	hideLeadingZerosHintFs:SetHeight(24)
	if hideLeadingZerosHintFs.SetJustifyV then hideLeadingZerosHintFs:SetJustifyV("MIDDLE") end
	hideLeadingZerosHintFs:SetText("")
	cv.hideLeadingZerosHintFs = hideLeadingZerosHintFs

	-- Custom Pattern editor
	local patHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	patHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -392)
	patHdr:SetText("Custom Pattern (e.g. 0g00s00c, 0000g00s00c, 0g 00s 00c)")

	local customPatternBox, applyPatternBtn, patternStatusFs
	local function validatePatternInput(txt, appliedMsg)
		local T = getTheme()
		local trimmed = tostring(txt or ""):match("^%s*(.-)%s*$")
		local valid = false
		if T and type(T.ParseCurrencyPattern) == "function" then
			local _, ok = T.ParseCurrencyPattern(trimmed)
			valid = (ok == true)
		else
			valid = trimmed:find("[0,]g") ~= nil or trimmed:find("0s") ~= nil or trimmed:find("0c") ~= nil
		end
		local pal = getPal()
		if valid then
			patternStatusFs:SetText(ns.Theme.WrapPalColor("hexGreen", appliedMsg or "Valid pattern", pal))
		else
			patternStatusFs:SetText(ns.Theme.WrapPalColor("hexDanger", "Invalid: need 0g, 00s, or 00c", pal))
		end
		return trimmed, valid
	end

	local function applyCustomPattern()
		local trimmed, valid = validatePatternInput(customPatternBox:GetText() or "")
		if not valid then
			cv._lastPatternAppliedMsg = nil
			return false
		end
		local msg = "Applied: " .. trimmed
		cv._lastPatternAppliedMsg = msg
		applySectionPatch({ formatMode = "custom", customPattern = trimmed })
		validatePatternInput(trimmed, msg)
		return true
	end

	customPatternBox = createSingleLineBox(leftCard, 152, 24, function(box)
		if cv._syncingPattern then return end
		cv._editingPattern = true
		cv._lastPatternAppliedMsg = nil
		local trimmed, valid = validatePatternInput(box:GetText() or "")
		if valid then
			state.currencyPreview.customPattern = trimmed
			state.currencyPreview.formatMode = "custom"
		else
			state.currencyPreview.customPattern = nil
			state.currencyPreview.formatMode = nil
		end
		cv.renderPreview()
		cv._editingPattern = false
	end)
	customPatternBox:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -410)
	if customPatternBox.SetScript then
		customPatternBox:SetScript("OnEnterPressed", function(self)
			if self.ClearFocus then self:ClearFocus() end
			applyCustomPattern()
		end)
	end
	cv.customPatternBox = customPatternBox

	applyPatternBtn = createButton(leftCard, "Apply Pattern", 106, 24, { variant = "secondary", fontSize = 11 })
	applyPatternBtn:SetPoint("LEFT", customPatternBox, "RIGHT", 6, 0)
	applyPatternBtn:SetScript("OnClick", applyCustomPattern)
	attachTooltip(applyPatternBtn, "Apply Custom Currency Pattern", {
		"Saves your custom pattern for the selected section and switches Unit Format to Custom.",
	})
	cv.applyPatternBtn = applyPatternBtn

	patternStatusFs = makeFs(leftCard, 10, "regular", "textSecondary", "LEFT")
	patternStatusFs:SetPoint("TOPLEFT", applyPatternBtn, "TOPRIGHT", 8, 0)
	patternStatusFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -410)
	patternStatusFs:SetHeight(24)
	if patternStatusFs.SetJustifyV then patternStatusFs:SetJustifyV("MIDDLE") end
	patternStatusFs:SetText("")
	cv.patternStatusFs = patternStatusFs

	-- Reset actions footer
	local resetSectionBtn = createButton(leftCard, "Reset Section", 144, 24, { variant = "secondary", fontSize = 11 })
	resetSectionBtn:SetPoint("BOTTOMLEFT", leftCard, "BOTTOMLEFT", 14, 14)
	resetSectionBtn:SetScript("OnClick", function()
		local secKey = state.currencySection or "global"
		local T = getTheme()
		clearHoverPreview()
		if ns.app and type(ns.app.clearCurrencySectionOverride) == "function" then
			ns.app.clearCurrencySectionOverride(secKey, false)
		elseif T and type(T.ClearCurrencySectionOverride) == "function" then
			T.ClearCurrencySectionOverride(secKey, false)
		end
		cv._lastPatternAppliedMsg = nil
		patternStatusFs:SetText("")
		cv.sync()
	end)
	attachTooltip(resetSectionBtn, "Reset Selected Section", {
		"Clears your custom changes for the current section and restores its built-in default or parent format.",
	})
	cv.resetSectionBtn = resetSectionBtn

	local resetAllBtn = createButton(leftCard, "Reset All to Defaults", 168, 24, { variant = "secondary", fontSize = 11 })
	resetAllBtn:SetPoint("LEFT", resetSectionBtn, "RIGHT", 8, 0)
	resetAllBtn:SetScript("OnClick", function()
		local T = getTheme()
		clearHoverPreview()
		if ns.app and type(ns.app.resetAllCurrencyConfig) == "function" then
			ns.app.resetAllCurrencyConfig()
		elseif T and type(T.ResetAllCurrencyConfig) == "function" then
			T.ResetAllCurrencyConfig()
		end
		cv._lastPatternAppliedMsg = nil
		patternStatusFs:SetText("")
		cv.sync()
	end)
	attachTooltip(resetAllBtn, "Reset All Currency Settings", {
		"Restores every section to MerchantMaster defaults (Watchlist: Market + Coin Icons + 0g00s00c; MM Sell: Currency + Coin Icons; Global: Market + g s c).",
	})
	cv.resetAllBtn = resetAllBtn
	cv.vscroll = state.newCardVScroll(leftCard, {
		obj = resetSectionBtn, x = 14, y = 452,
		restore = { "BOTTOMLEFT", "BOTTOMLEFT", 14, 14 },
	}, function()
		local list = { cv.sectionBtn, cv.sourceBadge, cv.inheritBtn, cv.hideLeadingZerosBtn, cv.hideLeadingZerosHintFs, cv.customPatternBox, cv.patternStatusFs }
		for _, tbl in ipairs({ cv.catBtns, cv.colorBtns, cv.unitBtns, cv.formatBtns }) do
			for _, b in pairs(tbl) do list[#list + 1] = b end
		end
		return list
	end)
	do
		local origSetOffset = cv.vscroll.setOffset
		cv.vscroll.setOffset = function(v)
			local T = getTheme()
			local dd = T and type(T.GetDropDownMenu) == "function" and T.GetDropDownMenu() or nil
			if dd and dd.owner == sectionBtn and type(T.CloseDropDown) == "function" then
				T.CloseDropDown()
			end
			return origSetOffset(v)
		end
	end

	-- Right Card: Live Preview & Active Overrides
	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	cv.rightCard = rightCard

	local rMetaFs = makeFs(rightCard, 10, "regular", "textSecondary", "RIGHT")
	rMetaFs:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -14)
	if rMetaFs.SetWordWrap then rMetaFs:SetWordWrap(false) end
	rMetaFs:SetText("--")
	cv.rMetaFs = rMetaFs

	local rTitle = makeFs(rightCard, 13, "semibold", "text", "LEFT")
	rTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -12)
	rTitle:SetPoint("TOPRIGHT", rMetaFs, "TOPLEFT", -8, 2)
	if rTitle.SetWordWrap then rTitle:SetWordWrap(false) end
	rTitle:SetText("Live Preview & Active Overrides")
	cv.rTitle = rTitle

	local previewBox = createSurfaceCard(rightCard, "glass_r8", "cardAltBg")
	previewBox:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -38)
	previewBox:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -38)
	previewBox:SetHeight(192)
	cv.previewBox = previewBox

	local pColL = makeFs(previewBox, 10, "semibold", "textSecondary", "LEFT")
	pColL:SetPoint("TOPLEFT", previewBox, "TOPLEFT", 12, -8)
	pColL:SetText("SAMPLE CONTEXT")

	local pColR = makeFs(previewBox, 10, "semibold", "textSecondary", "RIGHT")
	pColR:SetPoint("TOPRIGHT", previewBox, "TOPRIGHT", -12, -8)
	pColR:SetText("RIGHT-ALIGNED OUTPUT")

	local pSep = createSeparator(previewBox)
	pSep:SetPoint("TOPLEFT", previewBox, "TOPLEFT", 10, -24)
	pSep:SetPoint("TOPRIGHT", previewBox, "TOPRIGHT", -10, -24)

	for i, sample in ipairs(SAMPLE_ROWS) do
		local rf = CreateFrame("Frame", nil, previewBox)
		rf:SetHeight(24)
		rf:SetPoint("TOPLEFT", previewBox, "TOPLEFT", 10, -(28 + (i - 1) * 26))
		rf:SetPoint("TOPRIGHT", previewBox, "TOPRIGHT", -10, -(28 + (i - 1) * 26))
		local stripe = rf:CreateTexture(nil, "BACKGROUND", nil, 1)
		stripe:SetAllPoints(rf)
		if (i % 2) == 0 then
			stripe:SetColorTexture(1, 1, 1, 0.03)
		else
			stripe:SetColorTexture(0, 0, 0, 0)
		end
		local lFs = makeFs(rf, 11, "regular", "textSecondary", "LEFT")
		lFs:SetPoint("LEFT", rf, "LEFT", 6, 0)
		lFs:SetText(sample.label)

		local vFs = makeFs(rf, 11, "semibold", "text", "RIGHT")
		vFs:SetPoint("RIGHT", rf, "RIGHT", -6, 0)
		vFs:SetPoint("LEFT", lFs, "RIGHT", 8, 0)
		vFs:SetText("--")

		cv.previewRows[i] = { frame = rf, stripe = stripe, labelFs = lFs, valueFs = vFs, sample = sample, rowIdx = i }
	end

	local ovHdr = makeFs(rightCard, 11, "semibold", "textSecondary")
	ovHdr:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -242)
	ovHdr:SetText("Customized & Built-in Section Rules (Click to Edit)")

	local ovEmptyFs = makeFs(rightCard, 11, "regular", "textSecondary", "LEFT")
	ovEmptyFs:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -264)
	ovEmptyFs:SetText("All sections currently inherit Global Default.")
	ovEmptyFs:Hide()
	cv.ovEmptyFs = ovEmptyFs

	local ovScroll = CreateFrame("ScrollFrame", nil, rightCard)
	ovScroll:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -260)
	ovScroll:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -20, 12)
	cv.ovScroll = ovScroll

	local ovChildParent = (ovScroll.SetScrollChild ~= nil) and ovScroll or rightCard
	local ovChild = CreateFrame("Frame", nil, ovChildParent)
	ovChild:SetPoint("TOPLEFT", ovChildParent, "TOPLEFT", 0, 0)
	ovChild:SetSize(440, 20)
	if ovScroll.SetScrollChild then
		ovScroll:SetScrollChild(ovChild)
	end
	cv.ovChild = ovChild

	local ovSb = CreateFrame("Slider", nil, rightCard)
	ovSb:SetWidth(6)
	ovSb:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -6, -260)
	ovSb:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -6, 12)
	if ovSb.SetOrientation then ovSb:SetOrientation("VERTICAL") end
	if ovSb.SetMinMaxValues then ovSb:SetMinMaxValues(0, 0) end
	if ovSb.SetValueStep then ovSb:SetValueStep(20) end
	if ovSb.SetValue then ovSb:SetValue(0) end
	local ovThumb = ovSb:CreateTexture(nil, "ARTWORK")
	ovThumb:SetSize(4, 28)
	ovThumb:SetColorTexture(1, 1, 1, 0.30)
	if ovSb.SetThumbTexture then ovSb:SetThumbTexture(ovThumb) end
	do
		local T = getTheme()
		if T and type(T.SlimScrollBar) == "function" then
			T.SlimScrollBar(ovSb)
		end
	end
	if ovSb.SetScript and ovScroll.SetVerticalScroll then
		ovSb:SetScript("OnValueChanged", function(_, val)
			if ovScroll.SetVerticalScroll then ovScroll:SetVerticalScroll(val or 0) end
		end)
	end
	if ovScroll.EnableMouseWheel then ovScroll:EnableMouseWheel(true) end
	if ovScroll.SetScript then
		ovScroll:SetScript("OnMouseWheel", function(_, delta)
			local cur = (ovSb.GetValue and ovSb:GetValue()) or 0
			local maxS = ovScroll._maxScroll or 0
			local nxt = max(0, min(maxS, cur - (delta or 0) * 40))
			if ovSb.SetValue then ovSb:SetValue(nxt) end
			if ovScroll.SetVerticalScroll then ovScroll:SetVerticalScroll(nxt) end
		end)
	end
	ovSb:Hide()
	cv.ovSb = ovSb

	local maxOvRows = 28
	do
		local T = getTheme()
		if T and type(T.CURRENCY_SECTIONS) == "table" and #T.CURRENCY_SECTIONS > maxOvRows then
			maxOvRows = #T.CURRENCY_SECTIONS
		end
	end
	for idx = 1, maxOvRows do
		local oBtn = CreateFrame("Button", nil, ovChild)
		oBtn:SetHeight(19)
		oBtn:SetPoint("TOPLEFT", ovChild, "TOPLEFT", 0, -((idx - 1) * 20))
		oBtn:SetPoint("TOPRIGHT", ovChild, "TOPRIGHT", 0, -((idx - 1) * 20))
		local obg = oBtn:CreateTexture(nil, "BACKGROUND", nil, 1)
		obg:SetAllPoints(oBtn)
		local nFs = makeFs(oBtn, 11, "regular", "text", "LEFT")
		nFs:SetPoint("LEFT", oBtn, "LEFT", 8, 0)
		if nFs.SetWordWrap then nFs:SetWordWrap(false) end
		local sFs = makeFs(oBtn, 10, "regular", "textSecondary", "RIGHT")
		sFs:SetPoint("RIGHT", oBtn, "RIGHT", -8, 0)
		sFs:SetPoint("LEFT", nFs, "RIGHT", 8, 0)
		if sFs.SetWordWrap then sFs:SetWordWrap(false) end
		oBtn:SetScript("OnClick", function(self)
			if self.secKey then
				cv.selectSection(self.secKey)
			end
		end)
		oBtn:Hide()
		cv.overrideRows[idx] = { frame = oBtn, bg = obg, labelFs = nFs, summaryFs = sFs, secKey = nil }
	end

	local function updateOvScroll(rowCount)
		local nRows = tonumber(rowCount) or cv._ovCount or 0
		cv._ovCount = nRows
		local contentH = max(1, nRows * 20)
		local viewW = (ovScroll.GetWidth and ovScroll:GetWidth()) or 0
		if viewW <= 0 then
			local rw = (rightCard.GetWidth and rightCard:GetWidth()) or 480
			viewW = max(200, rw - 34)
		end
		ovChild:SetWidth(viewW)
		ovChild:SetHeight(contentH)
		local viewH = (ovScroll.GetHeight and ovScroll:GetHeight()) or 0
		if viewH <= 0 then
			local rh = (rightCard.GetHeight and rightCard:GetHeight()) or 580
			viewH = max(120, rh - 272)
		end
		local maxS = max(0, contentH - viewH)
		ovScroll._maxScroll = maxS
		if ovSb.SetMinMaxValues then ovSb:SetMinMaxValues(0, maxS) end
		local cur = (ovSb.GetValue and ovSb:GetValue()) or 0
		if cur > maxS then
			cur = maxS
			if ovSb.SetValue then ovSb:SetValue(cur) end
			if ovScroll.SetVerticalScroll then ovScroll:SetVerticalScroll(cur) end
		end
		if maxS > 0 then ovSb:Show() else ovSb:Hide() end
	end

	function cv.selectSection(secKey)
		local T = getTheme()
		local byKey = T and T.CURRENCY_SECTION_BY_KEY
		local info = (byKey and byKey[secKey]) and byKey[secKey] or sectionInfo("global")
		state.currencySection = info.key
		state.currencyCategory = info.group or "Global"
		clearHoverPreview()
		local dd = T and type(T.GetDropDownMenu) == "function" and T.GetDropDownMenu() or nil
		if dd and dd.owner == sectionBtn and type(T.CloseDropDown) == "function" then
			T.CloseDropDown()
		end
		cv.sync()
	end

	function cv.renderPreview()
		local T = getTheme()
		local secKey = state.currencySection or "global"
		local base = (T and type(T.GetCurrencySectionState) == "function" and T.GetCurrencySectionState(secKey))
			or { colorMode = "market", unitStyle = "text", formatMode = "compact", customPattern = "0g00s00c", hideLeadingZeros = false }
		local effHide = (type(state.currencyPreview.hideLeadingZeros) == "boolean")
			and state.currencyPreview.hideLeadingZeros
			or (base.hideLeadingZeros == true)
		local pStyle = {
			colorMode = state.currencyPreview.colorMode or base.colorMode,
			unitStyle = state.currencyPreview.unitStyle or base.unitStyle,
			formatMode = state.currencyPreview.formatMode or base.formatMode,
			customPattern = state.currencyPreview.customPattern or base.customPattern,
			hideLeadingZeros = effHide,
		}
		local isHover = (state.currencyPreview.colorMode ~= nil
			or state.currencyPreview.unitStyle ~= nil
			or state.currencyPreview.formatMode ~= nil
			or state.currencyPreview.customPattern ~= nil
			or state.currencyPreview.hideLeadingZeros ~= nil)
		local policy = (T and type(T.GetCurrencyLeadingZeroPolicy) == "function" and T.GetCurrencyLeadingZeroPolicy(pStyle.formatMode)) or "toggle"
		local pal = getPal()
		local metaTxt = format("%s  |  %s  |  %s%s%s",
			COLOR_LABELS[pStyle.colorMode] or pStyle.colorMode,
			UNIT_LABELS[pStyle.unitStyle] or pStyle.unitStyle,
			(pStyle.formatMode == "custom" and (pStyle.customPattern or "Custom")) or (FORMAT_LABELS[pStyle.formatMode] or pStyle.formatMode),
			(policy == "toggle" and effHide == true) and "  |  Indented" or "",
			isHover and "  [Preview]" or "")
		rMetaFs:SetText(metaTxt)

		for _, row in ipairs(cv.previewRows) do
			setFsColor(row.valueFs, pal.text)
			local formatted
			if T and type(T.FormatCurrency) == "function" then
				formatted = T.FormatCurrency(row.sample.copper, {
					section = secKey,
					signed = row.sample.signed,
					marketDir = row.sample.marketDir,
					styleOverride = pStyle,
				})
			else
				formatted = "--"
			end
			row.valueFs:SetText(formatted)
			local stripeA = ((row.stripe and 1) and ((pal.mode == "light") and 0.04 or 0.03)) or 0.03
			if row.rowIdx and (row.rowIdx % 2) == 0 then
				row.stripe:SetColorTexture(pal.text[1], pal.text[2], pal.text[3], stripeA)
			end
		end
	end

	function cv.sync()
		local T = getTheme()
		local secKey = state.currencySection or "global"
		local info = sectionInfo(secKey)
		if info.key ~= secKey then
			secKey = "global"
			state.currencySection = secKey
		end
		state.currencyCategory = info.group or state.currencyCategory or "Global"

		local st = (T and type(T.GetCurrencySectionState) == "function" and T.GetCurrencySectionState(secKey))
			or { colorMode = "market", unitStyle = "text", formatMode = "compact", customPattern = "0g00s00c", source = "builtin" }
		local raw = (T and type(T.GetCurrencySectionRaw) == "function" and T.GetCurrencySectionRaw(secKey)) or nil
		local bDef = T and T.CURRENCY_BUILTIN_DEFAULTS and T.CURRENCY_BUILTIN_DEFAULTS[secKey]
		local pal = getPal()

		for catKey, btn in pairs(cv.catBtns) do
			if btn.SetActive then btn:SetActive(catKey == state.currencyCategory) end
		end
		setButtonLabel(sectionBtn, "Section: " .. (info.label or secKey))
		sectionHintFs:SetText(info.hint or "")

		if st.source == "custom" then
			sourceBadge:SetText(ns.Theme.WrapPalColor("hexGreen", "Custom Override", pal))
		elseif st.source == "builtin" then
			sourceBadge:SetText(ns.Theme.WrapPalColor("hexGold", "Built-in Default", pal))
		elseif st.inheritedFrom then
			local pInfo = sectionInfo(st.inheritedFrom)
			sourceBadge:SetText(ns.Theme.WrapPalColor("hexBlue", "Inherits: " .. (pInfo.label or st.inheritedFrom), pal))
		else
			sourceBadge:SetText("Default")
		end

		local canInherit = (secKey ~= "global") and ((raw ~= nil and raw.inherit ~= true) or (bDef ~= nil and (raw == nil or raw.inherit ~= true)))
		if secKey == "global" then
			inheritBtn:Hide()
			applyGroupBtn:ClearAllPoints()
			applyGroupBtn:SetPoint("TOPLEFT", inheritBtn, "TOPLEFT", 0, 0)
			setButtonLabel(applyGroupBtn, "Apply to All Sections")
			applyGroupBtn:Show()
		else
			local pInfo = sectionInfo(info.parent or "global")
			setButtonLabel(inheritBtn, "Inherit from " .. (pInfo.label or "Global"))
			inheritBtn:Show()
			if inheritBtn.SetEnabled then inheritBtn:SetEnabled(canInherit) end
			if secKey == "overviews" or secKey == "tables" then
				applyGroupBtn:ClearAllPoints()
				applyGroupBtn:SetPoint("LEFT", inheritBtn, "RIGHT", 8, 0)
				setButtonLabel(applyGroupBtn, secKey == "overviews" and "Apply to All Overviews" or "Apply to All Tables")
				applyGroupBtn:Show()
			else
				applyGroupBtn:Hide()
			end
		end

		if resetSectionBtn.SetEnabled then
			resetSectionBtn:SetEnabled(raw ~= nil)
		end

		for k, b in pairs(cv.colorBtns) do
			if b.SetActive then b:SetActive(k == st.colorMode) end
		end
		for k, b in pairs(cv.unitBtns) do
			if b.SetActive then b:SetActive(k == st.unitStyle) end
		end
		for k, b in pairs(cv.formatBtns) do
			if b.SetActive then b:SetActive(k == st.formatMode) end
		end

		local policy = (T and type(T.GetCurrencyLeadingZeroPolicy) == "function" and T.GetCurrencyLeadingZeroPolicy(st.formatMode)) or "toggle"
		if policy == "always" then
			setButtonLabel(hideLeadingZerosBtn, "Hide Leading Zeros: Always On")
			if hideLeadingZerosBtn.SetActive then hideLeadingZerosBtn:SetActive(true) end
			if hideLeadingZerosBtn.SetEnabled then hideLeadingZerosBtn:SetEnabled(false) end
			hideLeadingZerosHintFs:SetText("Built into this format")
		elseif policy == "fixed" then
			setButtonLabel(hideLeadingZerosBtn, "Hide Leading Zeros: Fixed Off")
			if hideLeadingZerosBtn.SetActive then hideLeadingZerosBtn:SetActive(false) end
			if hideLeadingZerosBtn.SetEnabled then hideLeadingZerosBtn:SetEnabled(false) end
			hideLeadingZerosHintFs:SetText("Disabled for fixed 0000g width")
		else
			if hideLeadingZerosBtn.SetEnabled then hideLeadingZerosBtn:SetEnabled(true) end
			local curHide = (st.hideLeadingZeros == true)
			setButtonLabel(hideLeadingZerosBtn, curHide and "Hide Leading Zeros: ON" or "Hide Leading Zeros: OFF")
			if hideLeadingZerosBtn.SetActive then hideLeadingZerosBtn:SetActive(curHide) end
			hideLeadingZerosHintFs:SetText(curHide and "Indented (50s 00c, 5g 00s 00c)" or "Shows 0g / 00s prefixes")
		end

		if not cv._editingPattern then
			cv._syncingPattern = true
			if customPatternBox.SetText then
				customPatternBox:SetText(st.customPattern or "0g00s00c")
			end
			cv._syncingPattern = false
		end
		if patternStatusFs and (patternStatusFs.GetText and (patternStatusFs:GetText() or "") ~= "") then
			validatePatternInput(customPatternBox:GetText() or "", cv._lastPatternAppliedMsg)
		end

		-- Refresh Active Overrides list
		local sections = (T and T.CURRENCY_SECTIONS) or {}
		local ovCount = 0
		for _, sec in ipairs(sections) do
			if ovCount >= #cv.overrideRows then break end
			local sRaw = (T and type(T.GetCurrencySectionRaw) == "function" and T.GetCurrencySectionRaw(sec.key)) or nil
			local sDef = T and T.CURRENCY_BUILTIN_DEFAULTS and T.CURRENCY_BUILTIN_DEFAULTS[sec.key]
			local isNotable = (sRaw ~= nil) or (sec.key ~= "global" and sDef ~= nil)
			if isNotable then
				ovCount = ovCount + 1
				local row = cv.overrideRows[ovCount]
				local eff = T.GetCurrencySectionState(sec.key)
				row.secKey = sec.key
				row.labelFs:SetText(sec.label or sec.key)
				local tag, tagHexKey = sectionStatusTag(sec.key)
				local fmtName = (eff.formatMode == "custom" and (eff.customPattern or "Custom")) or (FORMAT_LABELS[eff.formatMode] or eff.formatMode)
				local effPolicy = (T and type(T.GetCurrencyLeadingZeroPolicy) == "function" and T.GetCurrencyLeadingZeroPolicy(eff.formatMode)) or "toggle"
				if effPolicy == "toggle" and eff.hideLeadingZeros == true then
					fmtName = fmtName .. " (Indented)"
				end
				row.summaryFs:SetText(format("%s | %s | %s  %s",
					eff.colorMode or "market",
					eff.unitStyle or "text",
					fmtName,
					ns.Theme.WrapPalColor(tagHexKey, "[" .. tag .. "]", pal)))
				if sec.key == secKey then
					local ab = pal.accentBlue or { 0.24, 0.64, 0.98 }
					row.bg:SetColorTexture(ab[1], ab[2], ab[3], 0.14)
				else
					row.bg:SetColorTexture(pal.text[1], pal.text[2], pal.text[3], (ovCount % 2 == 0) and 0.04 or 0.02)
				end
				row.frame:Show()
			end
		end
		for i = ovCount + 1, #cv.overrideRows do
			cv.overrideRows[i].secKey = nil
			cv.overrideRows[i].frame:Hide()
		end
		ovEmptyFs:SetShown(ovCount == 0)
		updateOvScroll(ovCount)

		cv.renderPreview()
	end

	function cv.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		leftCard:SetWidth(max(450, floor((w - 10) * 0.48)))
		updateOvScroll(cv._ovCount or 0)
		-- UIUX-54: leftCard controls need ~490px; scroll them below that instead of overlapping the reset footer
		local lcH = (leftCard.GetHeight and leftCard:GetHeight()) or 0
		cv.vscroll.apply(lcH, 490)
	end

	if frame.HookScript then
		frame:HookScript("OnHide", function()
			clearHoverPreview()
			local T = getTheme()
			local dd = T and type(T.GetDropDownMenu) == "function" and T.GetDropDownMenu() or nil
			if dd and dd.owner == sectionBtn and type(T.CloseDropDown) == "function" then
				T.CloseDropDown()
			end
		end)
	end

	function cv.refresh()
		cv.sync()
	end

	state.currencyControls = cv
	return cv
end

---------------------------------------------------------------------------------------------------
-- Sub-View 9: Sounds & WoW Race Voices (console_sounds)
---------------------------------------------------------------------------------------------------

local function buildSoundsView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -34)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local snd = {
		frame = frame,
		modeBtns = {},
		genderBtns = {},
		channelBtns = {},
		previewBtns = {},
		triggerLines = {},
	}

	local function S()
		return type(ns.Sounds) == "table" and ns.Sounds or nil
	end

	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(500)
	snd.leftCard = leftCard

	local lTitle = makeFs(leftCard, 13, "semibold", "text")
	lTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -12)
	lTitle:SetText("Master & Character Voices")

	local lSep = createSeparator(leftCard)
	lSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, -32)
	lSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -32)

	snd.masterCheck = createCheck(leftCard, "Enable MerchantMaster sounds (Master)", 11, function(_, on)
		if S() and S().SetEnabled then
			S().SetEnabled(on)
		elseif _G.MerchantMasterDB then
			_G.MerchantMasterDB.soundEnabled = on
			UI.SyncSettings()
		end
	end)
	snd.masterCheck:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -44)
	attachTooltip(snd.masterCheck, "Master Sound On / Off", {
		"Turns all MerchantMaster character voice lines and UI sounds on or off.",
		"Mirrored in Console -> Settings and Blizzard Interface -> AddOns -> MerchantMaster.",
	})

	snd.voiceCheck = createCheck(leftCard, "Enable character voice lines (open & exit)", 11, function(_, on)
		if S() and S().SetVoiceEnabled then
			S().SetVoiceEnabled(on)
		elseif _G.MerchantMasterDB then
			_G.MerchantMasterDB.soundVoiceEnabled = on
			UI.SyncSettings()
		end
	end)
	snd.voiceCheck:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -72)
	attachTooltip(snd.voiceCheck, "Character Voice Lines", {
		"Plays WoW Classic Auctioneer & NPC greetings on main window open and farewells on exit (30s cooldown).",
		"Independent from UI & action sounds so you can keep one on without the other.",
	})

	local modeHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	modeHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -104)
	modeHdr:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -104)
	if modeHdr.SetWordWrap then modeHdr:SetWordWrap(false) end
	modeHdr:SetText("Voice Race Source")

	do
		local modes = {
			{ key = "theme", label = "Align with Theme", w = 172, hint = "Automatically matches Goblin, Human, Night Elf, Orc, or Undead voices to your active UI Theme (Modern Glass uses Goblin)." },
			{ key = "fixed", label = "Fixed Race",       w = 124, hint = "Always use the specific WoW Classic race chosen below regardless of your visual skin." },
		}
		local x = 14
		for _, m in ipairs(modes) do
			local btn = createButton(leftCard, m.label, m.w, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", x, -122)
			x = x + m.w + 8
			local mKey = m.key
			btn:SetScript("OnClick", function()
				if S() and S().SetVoiceMode then S().SetVoiceMode(mKey) end
				snd.sync()
			end)
			attachTooltip(btn, m.label, { m.hint })
			snd.modeBtns[mKey] = btn
		end
	end

	snd.activeVoiceFs = makeFs(leftCard, 11, "regular", "textBlue")
	snd.activeVoiceFs:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -152)
	snd.activeVoiceFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -152)
	snd.activeVoiceFs:SetText("Active voice: Goblin (from Goblin theme)")

	local raceBtn = createButton(leftCard, "Fixed Race: Goblin", 240, 24, { dropdown = true, fontSize = 11 })
	raceBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -172)
	raceBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	raceBtn:SetScript("OnClick", function(self, mouseBtn)
		local mod = S()
		if mouseBtn == "RightButton" then
			if mod and mod.SetVoiceMode then mod.SetVoiceMode("theme") end
			snd.sync()
			return
		end
		local T = getTheme()
		if not (T and type(T.OpenDropDown) == "function") then return end
		local opts = {}
		for _, r in ipairs((mod and mod.RACES) or {}) do
			opts[#opts + 1] = { key = r.key, label = r.label }
		end
		local cur = (mod and mod.GetFixedRace and mod.GetFixedRace()) or "goblin"
		T.OpenDropDown(self, opts, cur, function(pickedKey)
			if mod then
				if mod.SetFixedRace then mod.SetFixedRace(pickedKey) end
				if mod.SetVoiceMode then mod.SetVoiceMode("fixed") end
			end
			snd.sync()
		end, 190)
	end)
	attachTooltip(raceBtn, "Choose Fixed Race", {
		"Select any of the 9 Classic races (Goblin, Human, Night Elf, Orc, Undead, Dwarf, Gnome, Tauren, Troll).",
		"Picking a race activates Fixed Race mode. Right-click to snap back to Align with Theme.",
	})
	snd.raceBtn = raceBtn

	local genderHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	genderHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -208)
	genderHdr:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -208)
	if genderHdr.SetWordWrap then genderHdr:SetWordWrap(false) end
	genderHdr:SetText("Voice Gender")

	do
		local genders = {
			{ key = "mixed",  label = "Mixed" },
			{ key = "male",   label = "Male" },
			{ key = "female", label = "Female" },
		}
		for i, g in ipairs(genders) do
			local btn = createButton(leftCard, g.label, 96, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + (i - 1) * 104, -226)
			local gKey = g.key
			btn:SetScript("OnClick", function()
				if S() and S().SetGender then S().SetGender(gKey) end
				snd.sync()
			end)
			attachTooltip(btn, "Voice Gender: " .. g.label, {
				gKey == "mixed" and "Randomly cycles through both male and female NPC lines without back-to-back repeats."
					or ("Plays only " .. g.label .. " NPC voice lines for the active race."),
			})
			snd.genderBtns[gKey] = btn
		end
	end

	local chanHdr = makeFs(leftCard, 11, "semibold", "textSecondary")
	chanHdr:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -264)
	chanHdr:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -264)
	if chanHdr.SetWordWrap then chanHdr:SetWordWrap(false) end
	chanHdr:SetText("WoW Sound Channel")

	do
		local chans = {
			{ key = "SFX",    label = "SFX",    hint = "Uses WoW Sound Effects slider (default)." },
			{ key = "Master", label = "Master", hint = "Uses WoW Master volume even if SFX or Dialog is lowered." },
			{ key = "Dialog", label = "Dialog", hint = "Uses WoW Dialog volume slider." },
		}
		for i, ch in ipairs(chans) do
			local btn = createButton(leftCard, ch.label, 96, 24, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14 + (i - 1) * 104, -282)
			local cKey = ch.key
			btn:SetScript("OnClick", function()
				if S() and S().SetChannel then S().SetChannel(cKey) end
				snd.sync()
			end)
			attachTooltip(btn, "Channel: " .. ch.label, { ch.hint })
			snd.channelBtns[cKey] = btn
		end
	end

	local leftNote = makeFs(leftCard, 10, "regular", "textSecondary")
	leftNote:SetPoint("BOTTOMLEFT", leftCard, "BOTTOMLEFT", 14, 14)
	leftNote:SetPoint("BOTTOMRIGHT", leftCard, "BOTTOMRIGHT", -14, 14)
	if leftNote.SetWordWrap then leftNote:SetWordWrap(true) end
	leftNote:SetText("Voices start silently after login and limit Open/Exit greetings & farewells to once every 30s so rapid toggles stay pleasant.")

	-- Right Card: UI Sounds & Live Soundboard
	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	snd.rightCard = rightCard

	local rTitle = makeFs(rightCard, 13, "semibold", "text")
	rTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -12)
	rTitle:SetText("UI Sounds & Live Soundboard")

	local rSep = createSeparator(rightCard)
	rSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -32)
	rSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -32)

	snd.uiCheck = createCheck(rightCard, "Enable UI & action sounds", 11, function(_, on)
		if S() and S().SetUiEnabled then
			S().SetUiEnabled(on)
		elseif _G.MerchantMasterDB then
			_G.MerchantMasterDB.soundUiEnabled = on
			UI.SyncSettings()
		end
	end)
	snd.uiCheck:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -44)
	attachTooltip(snd.uiCheck, "UI & Action Sounds", {
		"Subtle clicks on tab switches and Shopping/Disenchant helpers, Stage 2 Collect Refresh click, Clear Cart purse sound, and Collect All / Craft Complete / All Posted coin chimes.",
	})

	local trigHdr = makeFs(rightCard, 11, "semibold", "textSecondary")
	trigHdr:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -76)
	trigHdr:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -76)
	if trigHdr.SetWordWrap then trigHdr:SetWordWrap(false) end
	trigHdr:SetText("Sound Triggers (Zero WoW Native Overlap)")

	local trigCard = createSurfaceCard(rightCard, "glass_r8", "cardAltBg")
	trigCard:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -94)
	trigCard:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -94)
	trigCard:SetHeight(124)

	do
		local trigRows = {
			"Main Window Open / Exit: Race greeting & farewell (30s cooldown)",
			"Sidebar Tabs & Helper Windows: Subtle UI tab click",
			"Collect Refresh & Collect All: Filter click & coin completion chime",
			"Crafting Task List & Clear Cart: Orc Peon craft voices (no cooldown) + coin chime",
			"Skipped Intentionally: Mailbox (native audio), Sniper & Price alerts",
		}
		for i, text in ipairs(trigRows) do
			local y = -10 - (i - 1) * 21
			local colorKey = (i == #trigRows) and "textSecondary" or "text"
			local fs = makeFs(trigCard, 11, "regular", colorKey)
			fs:SetPoint("TOPLEFT", trigCard, "TOPLEFT", 10, y)
			fs:SetPoint("TOPRIGHT", trigCard, "TOPRIGHT", -10, y)
			if fs.SetWordWrap then fs:SetWordWrap(false) end
			fs:SetText(text)
			snd.triggerLines[i] = fs
		end
	end

	local testHdr = makeFs(rightCard, 11, "semibold", "textSecondary")
	testHdr:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -230)
	testHdr:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -230)
	if testHdr.SetWordWrap then testHdr:SetWordWrap(false) end
	testHdr:SetText("Live Soundboard Preview")

	snd.previewStatusFs = makeFs(rightCard, 11, "regular", "textSecondary")
	snd.previewStatusFs:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -284)
	snd.previewStatusFs:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -284)
	if snd.previewStatusFs.SetWordWrap then snd.previewStatusFs:SetWordWrap(true) end
	snd.previewStatusFs:SetText("Click any test button above to audition sounds immediately.")

	local function runPreview(fnName)
		local mod = S()
		if not (mod and type(mod[fnName]) == "function") then return end
		local ok, playedId, desc = mod[fnName]()
		if ok then
			setFsColor(snd.previewStatusFs, getPal().accentGreen or getPal().text)
			snd.previewStatusFs:SetText(format("Played: %s (#%s) on %s channel.", tostring(desc), tostring(playedId), mod.GetChannel()))
		elseif desc == "muted" then
			setFsColor(snd.previewStatusFs, getPal().accentOrange or getPal().textSecondary)
			snd.previewStatusFs:SetText("Master sounds are muted - enable Master Sound on the left to preview.")
		else
			setFsColor(snd.previewStatusFs, getPal().textSecondary)
			snd.previewStatusFs:SetText("No sound played (check audio device or AddOn state).")
		end
	end

	do
		local tests = {
			{ key = "greeting", label = "Test Greeting", fn = "PreviewGreeting", hint = "Plays a random greeting line for the currently resolved race & gender." },
			{ key = "farewell", label = "Test Farewell", fn = "PreviewFarewell", hint = "Plays a random farewell line for the currently resolved race & gender." },
			{ key = "ui",       label = "Test UI Click", fn = "PreviewUiClick",  hint = "Plays the subtle tab/helper UI click sound." },
		}
		for i, t in ipairs(tests) do
			local btn = createButton(rightCard, t.label, 116, 26, { variant = "secondary", fontSize = 11 })
			btn:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14 + (i - 1) * 124, -248)
			local fnName, tKey = t.fn, t.key
			btn:SetScript("OnClick", function() runPreview(fnName) end)
			attachTooltip(btn, t.label, { t.hint })
			snd.previewBtns[tKey] = btn
		end
	end

	local rightNote = makeFs(rightCard, 10, "regular", "textSecondary")
	rightNote:SetPoint("BOTTOMLEFT", rightCard, "BOTTOMLEFT", 14, 14)
	rightNote:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)
	if rightNote.SetWordWrap then rightNote:SetWordWrap(true) end
	rightNote:SetText("Preview buttons bypass cooldowns so you can test any race or gender combination instantly.")

	function snd.sync()
		local mod = S()
		local enabled = not mod or mod.IsEnabled()
		local voiceOn = not mod or mod.IsVoiceEnabled()
		local uiOn = not mod or mod.IsUiEnabled()
		local mode = (mod and mod.GetVoiceMode and mod.GetVoiceMode()) or "theme"
		local fixedRace = (mod and mod.GetFixedRace and mod.GetFixedRace()) or "goblin"
		local resolvedRace, _, skinKey = "goblin", "theme", "goblin"
		if mod and mod.GetResolvedRace then
			resolvedRace, _, skinKey = mod.GetResolvedRace()
		end
		local gender = (mod and mod.GetGender and mod.GetGender()) or "mixed"
		local ch = (mod and mod.GetChannel and mod.GetChannel()) or "SFX"

		if snd.masterCheck.SetChecked then snd.masterCheck:SetChecked(enabled == true) end
		if snd.voiceCheck.SetChecked then snd.voiceCheck:SetChecked(voiceOn == true) end
		if snd.uiCheck.SetChecked then snd.uiCheck:SetChecked(uiOn == true) end

		for k, b in pairs(snd.modeBtns) do
			if b.SetActive then b:SetActive(k == mode) end
		end
		for k, b in pairs(snd.genderBtns) do
			if b.SetActive then b:SetActive(k == gender) end
		end
		for k, b in pairs(snd.channelBtns) do
			if b.SetActive then b:SetActive(k == ch) end
		end

		local resLabel = (mod and mod.GetRaceLabel and mod.GetRaceLabel(resolvedRace)) or resolvedRace
		local fixLabel = (mod and mod.GetRaceLabel and mod.GetRaceLabel(fixedRace)) or fixedRace
		if mode == "theme" then
			local skinLabel = (skinKey == "night_elf" and "Night Elf")
				or (skinKey == "standard" and "Modern Glass")
				or (tostring(skinKey):gsub("^%l", string.upper))
			snd.activeVoiceFs:SetText(format("Active voice: %s (from %s theme)", resLabel, skinLabel))
			setButtonLabel(snd.raceBtn, "Pick Fixed Race (" .. fixLabel .. ")")
		else
			snd.activeVoiceFs:SetText(format("Active voice: %s (Fixed Race override)", resLabel))
			setButtonLabel(snd.raceBtn, "Fixed Race: " .. fixLabel)
		end

		if enabled == true and snd.previewStatusFs and snd.previewStatusFs.GetText then
			local curStatus = snd.previewStatusFs:GetText() or ""
			if curStatus:find("Master sounds are muted", 1, true) then
				snd.previewStatusFs:SetText("Click any test button above to audition sounds immediately.")
				setFsColor(snd.previewStatusFs, getPal().textSecondary)
			end
		end
	end

	function snd.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		local leftW = max(390, floor((w - 10) * 0.50))
		leftCard:SetWidth(leftW)
		local rightW = max(240, w - 10 - leftW)
		local pw = max(76, floor((rightW - 44) / 3))
		local order = { "greeting", "farewell", "ui" }
		for i, k in ipairs(order) do
			local btn = snd.previewBtns[k]
			if btn then
				btn:SetWidth(pw)
				btn:ClearAllPoints()
				btn:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14 + (i - 1) * (pw + 8), -248)
			end
		end
	end

	function snd.refresh()
		snd.sync()
	end

	state.soundControls = snd
	return snd
end

---------------------------------------------------------------------------------------------------
-- Sub-View 7: Data & Maintenance (console_data)
---------------------------------------------------------------------------------------------------

local function buildDataView(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -62)
	frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

	local dv = {
		frame = frame,
		armedBtns = {},
		actionBtns = {},
	}

	local leftCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	leftCard:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	leftCard:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	leftCard:SetWidth(520)
	dv.leftCard = leftCard

	local dTitle = makeFs(leftCard, 13, "semibold", "text")
	dTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -12)
	dTitle:SetText("Data & Maintenance Actions (Hover Buttons for Details)")

	local actionStatusFs = makeFs(leftCard, 11, "semibold", "textSecondary")
	actionStatusFs:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -32)
	actionStatusFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -32)
	actionStatusFs:SetHeight(24)
	actionStatusFs:SetText(state.actionStatus)
	dv.actionStatusFs = actionStatusFs

	local function resetArmedLabels()
		state.armedAction = nil
		for _, info in ipairs(dv.armedBtns) do
			setButtonLabel(info.btn, info.idleLabel)
			if info.btn.SetVariant then info.btn:SetVariant("secondary") end
		end
	end
	dv.resetArmed = resetArmedLabels

	local function makeActionBtn(label, x, y, w, actionKey, argFn, destructive, tipTitle, tipLines)
		local btn = createButton(leftCard, label, w or 224, 24, {
			variant = "secondary",
			fontSize = 11,
		})
		btn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", x, y)
		if destructive then
			dv.armedBtns[#dv.armedBtns + 1] = { btn = btn, idleLabel = label, actionKey = actionKey }
		end
		btn:SetScript("OnClick", function(self)
			if destructive and state.armedAction ~= actionKey then
				resetArmedLabels()
				state.armedAction = actionKey
				setButtonLabel(self, "Confirm: " .. label .. "?")
				if self.SetVariant then self:SetVariant("danger") end
				setStatusMsg("Click again to confirm '" .. label .. "'.", "warning")
				return
			end
			resetArmedLabels()
			local CE = getCE()
			if not CE then return end
			local arg = argFn and argFn() or nil
			local res = CE.RunAction(actionKey, arg)
			if res and res.ok then
				setStatusMsg(res.message, "green")
			else
				setStatusMsg((res and res.message) or "Action failed.", "danger")
			end
			UI.Refresh("data_action")
		end)
		attachTooltip(btn, tipTitle or label, tipLines)
		dv.actionBtns[actionKey] = btn
		return btn
	end

	makeActionBtn("Pack AH History", 14, -64, 232, "pack_ah_history", nil, false,
		"Pack AH History", {
			"What it does: Compresses timestamped AH price rings in MerchantMasterDB.ahHistory, ahDaily, and ahSnapshots.",
			"When to use: To reduce SavedVariables memory/size after heavy scanning.",
			"What it resets: Nothing -- keeps all price history intact in tighter delta format.",
		})

	dv.forgetAhBtn = makeActionBtn("Forget Live AH Prices", 258, -64, 232, "forget_live_ah", nil, true,
		"Forget Live AH Prices (2-Click Confirm)", {
			"What it does: Wipes saved live AH prices (ahPrices, costs, ahLots) for your active economy only.",
			"When to use: If a broken or incomplete AH scan left bad prices and you want a clean slate before re-scanning.",
			"What it resets: Current manual scan buyouts & lot depth (keeps recipes, settings, and Ledger history).",
		})

	makeActionBtn("Queue Wealth Snapshot", 14, -96, 232, "queue_wealth_snapshot", nil, false,
		"Queue Wealth Snapshot", {
			"What it does: Immediately records current character gold, bags/bank/mail value, and open auctions to MerchantMasterLedgerDB.wealth.",
			"When to use: Right after a big payout or buyout when you want Analytics -> Portfolio updated now.",
			"What it resets: Nothing -- appends one new wealth timestamp.",
		})

	dv.clearSellerBtn = makeActionBtn("Clear Seller Cache", 258, -96, 232, "clear_seller_stats", nil, true,
		"Clear Seller Cache (2-Click Confirm)", {
			"What it does: Clears MerchantMasterDB.sellerStats (monopoly/competitor seller concentration cache).",
			"When to use: If seller names or competitor counts look stale and you want them rebuilt on the next AH scan.",
			"What it resets: SellerStats concentration cache only (keeps all item prices and Ledger history).",
		})

	makeActionBtn("Reset Analytics Errors", 14, -128, 232, "reset_ledger_errors", nil, false,
		"Reset Analytics Errors", {
			"What it does: Zeroes MerchantMasterLedgerDB.stats.errors and re-enables Ledger capture hooks if tripped by the circuit breaker.",
			"When to use: After resolving an issue shown in Perf & Debug when Analytics Ledger tracking was paused.",
			"What it resets: Error counters and paused hook flags only (keeps all transactions).",
		})

	dv.clearSniperBtn = makeActionBtn("Clear Sniper Cache", 258, -128, 232, "clear_sniper_cache", nil, true,
		"Clear Sniper Cache (2-Click Confirm)", {
			"What it does: Clears active Gap Sniper & Vendor Sniper results, Sniper session profit counters, drill-down cache, and history.",
			"When to use: Starting a fresh AH session so old or already-bought snipes are cleared.",
			"What it resets: Sniper deals list & session counters only (keeps SavedVariables prices and Ledger).",
		})

	local pSep = createSeparator(leftCard)
	pSep:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 12, -166)
	pSep:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -166)

	local pTitle = makeFs(leftCard, 12, "semibold", "text")
	pTitle:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -176)
	pTitle:SetText("Ledger Prune & CSV Export")

	local pruneDaysBtn = createButton(leftCard, "Cutoff: 30d", 112, 24, { dropdown = true, fontSize = 11 })
	pruneDaysBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -200)
	pruneDaysBtn:SetScript("OnClick", function(self)
		local T = getTheme()
		if T and T.OpenDropDown then
			T.OpenDropDown(self, {
				{ key = 30, label = "Older than 30 days" },
				{ key = 60, label = "Older than 60 days" },
				{ key = 90, label = "Older than 90 days" },
			}, state.pruneDays, function(k)
				state.pruneDays = k
				setButtonLabel(pruneDaysBtn, format("Cutoff: %dd", k))
			end, 160)
		end
	end)
	attachTooltip(pruneDaysBtn, "Ledger Retention Cutoff", {
		"Select how many recent days of individual transaction rows to keep in full detail before pruning folds older days.",
	})
	dv.pruneDaysBtn = pruneDaysBtn

	local previewBtn = createButton(leftCard, "Preview Prune", 122, 24, { variant = "secondary", fontSize = 11 })
	previewBtn:SetPoint("LEFT", pruneDaysBtn, "RIGHT", 6, 0)
	previewBtn:SetScript("OnClick", function()
		resetArmedLabels()
		local CE = getCE()
		if not CE then return end
		local p = CE.PreviewPruneLedger(state.pruneDays)
		if type(p) == "table" and p.ok ~= false then
			dv.pruneInfoFs:SetText(format("Preview (< %s): %d days, %d rows | %s -> %s",
				tostring(p.cutoffDay or "?"), p.daysToPrune or 0, p.rowsToPrune or 0,
				CE.FormatBytes(p.estBytesBefore or 0), CE.FormatBytes(p.estBytesAfter or 0)))
		else
			dv.pruneInfoFs:SetText("Preview error: " .. tostring(p and p.err or "unavailable"))
		end
	end)
	attachTooltip(previewBtn, "Preview Ledger Prune", {
		"What it does: Safely dry-runs retention folding without changing data, reporting how many days, rows, and bytes will be reclaimed.",
		"When to use: Click before Prune Ledger.",
	})
	dv.previewBtn = previewBtn

	dv.pruneBtn = makeActionBtn("Prune Ledger", 258, -200, 114, "prune_ledger", function() return state.pruneDays end, true,
		"Prune Ledger (2-Click Confirm)", {
			"What it does: Folds Ledger transaction rows older than the selected cutoff (30d/60d/90d) into compact archived checkpoints.",
			"When to use: Every few weeks if MerchantMasterLedgerDB becomes huge on reload.",
			"What it resets: Removes individual old daily rows before cutoff (all-time profit, cost basis, and wealth totals stay intact).",
		})

	local exportCsvBtn = createButton(leftCard, "Export CSV", 112, 24, { variant = "secondary", fontSize = 11 })
	exportCsvBtn:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 378, -200)
	exportCsvBtn:SetScript("OnClick", function()
		resetArmedLabels()
		local CE = getCE()
		if not CE then return end
		local res = CE.RunAction("export_ledger_csv")
		if res and res.ok then
			if dv.setCsvContent then
				dv.setCsvContent(res.data or "", res.message)
			else
				state.exportCsvText = res.data or ""
				if dv.csvBox and dv.csvBox.SetText then dv.csvBox:SetText(state.exportCsvText) end
				setStatusMsg(res.message, "green")
			end
			selectAllInBox(dv.csvBox)
		else
			setStatusMsg((res and res.message) or "Export failed.", "danger")
		end
	end)
	attachTooltip(exportCsvBtn, "Export Ledger CSV", {
		"What it does: Generates full CSV accounting output of MerchantMasterLedgerDB below and selects it for Ctrl+C.",
		"When to use: For Excel / Google Sheets analysis or offline backup.",
		"What it resets: Nothing -- read-only export.",
	})
	dv.exportCsvBtn = exportCsvBtn

	local pruneInfoFs = makeFs(leftCard, 11, "regular", "textSecondary")
	pruneInfoFs:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -230)
	pruneInfoFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -230)
	pruneInfoFs:SetText("Click 'Preview Prune' before pruning old ledger rows.")
	dv.pruneInfoFs = pruneInfoFs

	local nextChunkBtn = createButton(leftCard, "Next >", 58, 18, { variant = "secondary", fontSize = 10 })
	nextChunkBtn:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -14, -228)
	nextChunkBtn:Hide()
	local prevChunkBtn = createButton(leftCard, "< Prev", 58, 18, { variant = "secondary", fontSize = 10 })
	prevChunkBtn:SetPoint("RIGHT", nextChunkBtn, "LEFT", -4, 0)
	prevChunkBtn:Hide()
	dv.prevChunkBtn = prevChunkBtn
	dv.nextChunkBtn = nextChunkBtn

	local csvCard, csvBox, _, _, csvArea = createMultiLineArea(leftCard, { readOnly = true, maxBytes = MAX_MULTILINE_BYTES })
	csvCard:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -252)
	csvCard:SetPoint("BOTTOMRIGHT", leftCard, "BOTTOMRIGHT", -14, 14)
	dv.csvBox = csvBox
	dv.csvArea = csvArea

	function dv.syncCsvChunkControls()
		local n = csvArea.getChunkCount()
		local idx = csvArea.getChunkIndex()
		local multi = n > 1
		if prevChunkBtn.SetShown then prevChunkBtn:SetShown(multi) end
		if nextChunkBtn.SetShown then nextChunkBtn:SetShown(multi) end
		pruneInfoFs:ClearAllPoints()
		pruneInfoFs:SetPoint("TOPLEFT", leftCard, "TOPLEFT", 14, -230)
		pruneInfoFs:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", multi and -138 or -14, -230)
		if multi then
			if prevChunkBtn.SetEnabled then prevChunkBtn:SetEnabled(idx > 1) end
			if nextChunkBtn.SetEnabled then nextChunkBtn:SetEnabled(idx < n) end
			local CE = getCE()
			local totalLbl = (CE and CE.FormatBytes) and CE.FormatBytes(#(csvArea.fullText or "")) or (tostring(#(csvArea.fullText or "")) .. " B")
			pruneInfoFs:SetText(format("Large CSV (> 200 KB): chunk %d/%d (%s total).", idx, n, totalLbl))
		end
	end

	function dv.setCsvContent(rawCsv, okMsg)
		local s = tostring(rawCsv or "")
		state.exportCsvText = s
		csvArea.setContent(s)
		dv.syncCsvChunkControls()
		if csvArea.wasTruncated then
			local CE = getCE()
			local totalLbl = (CE and CE.FormatBytes) and CE.FormatBytes(#s) or (tostring(#s) .. " B")
			setStatusMsg(format("Exported %s (%d chunks > 200 KB; showing chunk 1/%d).",
				totalLbl, csvArea.getChunkCount(), csvArea.getChunkCount()), "warning")
		elseif okMsg then
			setStatusMsg(okMsg, "green")
		end
	end

	prevChunkBtn:SetScript("OnClick", function()
		if csvArea.getChunkIndex() > 1 then
			csvArea.setChunk(csvArea.getChunkIndex() - 1)
			dv.syncCsvChunkControls()
			selectAllInBox(dv.csvBox)
		end
	end)
	nextChunkBtn:SetScript("OnClick", function()
		if csvArea.getChunkIndex() < csvArea.getChunkCount() then
			csvArea.setChunk(csvArea.getChunkIndex() + 1)
			dv.syncCsvChunkControls()
			selectAllInBox(dv.csvBox)
		end
	end)

	-- Right Card: Quick Use-Case Guide + Slash Reference
	local rightCard = createSurfaceCard(frame, "glass_r12", "cardBg")
	rightCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", 10, 0)
	rightCard:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	dv.rightCard = rightCard

	local guideTitle = makeFs(rightCard, 13, "semibold", "text")
	guideTitle:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -12)
	guideTitle:SetText("When to Use Maintenance Actions")

	local guideBody = makeFs(rightCard, 11, "regular", "textSecondary")
	guideBody:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -36)
	guideBody:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -14, -36)
	guideBody:SetHeight(184)
	if guideBody.SetJustifyV then guideBody:SetJustifyV("TOP") end
	if guideBody.SetWordWrap then guideBody:SetWordWrap(true) end
	guideBody:SetText(table.concat({
		"- Pack AH History: Shrinks SavedVariables size without losing prices.",
		"- Forget Live AH Prices: Clears bad or stale AH scan prices before running a fresh scan.",
		"- Queue Wealth Snapshot: Forces an immediate Portfolio gold/stock checkpoint.",
		"- Clear Seller Cache: Rebuilds competitor concentration on your next scan.",
		"- Reset Analytics Errors: Clears tripped capture-hook breaker flags.",
		"- Clear Sniper Cache: Clears active Gap/Vendor Sniper deals and session stats.",
		"- Prune Ledger: Folds old daily tx rows while keeping lifetime profit totals.",
		"All destructive buttons require two clicks to confirm.",
	}, "\n"))

	local slSep = createSeparator(rightCard)
	slSep:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 12, -228)
	slSep:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -228)

	local slHdr = makeFs(rightCard, 12, "semibold", "text")
	slHdr:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -238)
	slHdr:SetText("Slash Commands Reference")

	local slashHelpFs = makeFs(rightCard, 10, "regular", "textSecondary")
	slashHelpFs:SetPoint("TOPLEFT", rightCard, "TOPLEFT", 14, -260)
	slashHelpFs:SetPoint("BOTTOMRIGHT", rightCard, "BOTTOMRIGHT", -14, 14)
	if slashHelpFs.SetJustifyV then slashHelpFs:SetJustifyV("TOP") end
	if slashHelpFs.SetWordWrap then slashHelpFs:SetWordWrap(true) end
	dv.slashHelpFs = slashHelpFs

	function dv.sync()
		if ns.app and type(ns.app.buildSlashHelp) == "function" then
			dv.slashHelpFs:SetText(ns.app.buildSlashHelp())
		end
	end

	function dv.layout()
		local w = (frame.GetWidth and frame:GetWidth()) or 1000
		if w <= 0 then w = 1000 end
		leftCard:SetWidth(max(506, floor((w - 10) * 0.54)))
	end

	function dv.refresh()
		dv.sync()
	end

	return dv
end

---------------------------------------------------------------------------------------------------
-- Top Bar, Theme Integration & Lazy Build
---------------------------------------------------------------------------------------------------

local function buildSubTabBar(root)
	-- Consolidated 6-tab primary strip (< 560px) keeping Settings -> Mail -> Tooltip Setup order
	local defs = {
		{ key = "console_settings", label = "Settings", width = 58, hint = "Database Price Information, market, inventory scope & tooltips" },
		{ key = "console_mail", label = "Mail", width = 42, hint = "Saved mail recipients, mailbox quick-pick buttons & send safety net" },
		{ key = "console_tooltips", label = "Tooltip Setup", width = 88, hint = "Customize item tooltip sections, price format & live example preview" },
		{ key = "console_ui", label = "Addon UI", width = 64, hint = "Window skins, dark/light mode, table styles & price formats with live preview" },
		{ key = "console_currency", label = "Currency", width = 66, hint = "Customize currency text colors, g/s/c vs coin icons, padding & per-section formats" },
		{ key = "console_sounds", label = "Sounds", width = 58, hint = "Master sound toggle, theme-aligned race voices, gender & UI sound controls" },
		{ key = "console_setup2", label = "MerchantMasterSync", width = 132, hint = "MerchantMasterSync desktop app status & setup" },
		{ key = "console_overview", label = "System & Data", width = 98, hint = "Overview, Database, Perf & Debug, and Data & Maintenance" },
	}
	local sysDefs = {
		{ key = "console_overview", label = "Overview", width = 68, hint = "Addon RAM, SavedVariables, Live AH scans & health" },
		{ key = "console_database", label = "Database", width = 70, hint = "WoW SavedVariables schema inspector" },
		{ key = "console_perf", label = "Perf & Debug", width = 88, hint = "Opt-in runtime profiler & support debug bundle" },
		{ key = "console_data", label = "Data & Maintenance", width = 126, hint = "Cache clears, Ledger pruning, CSV export & slash commands" },
	}
	local function onSelect(key)
		if ns.Sounds and type(ns.Sounds.OnTabSwitch) == "function" then
			ns.Sounds.OnTabSwitch()
		end
		if ns.app and type(ns.app.setTab) == "function" then
			ns.app.setTab(key)
		else
			UI.Show(key)
		end
	end

	local T = getTheme()
	local function makeTabBar(tabDefs)
		local b
		if T and type(T.CreateSubTabBar) == "function" then
			b = T.CreateSubTabBar(root, tabDefs, onSelect)
		else
			b = CreateFrame("Frame", nil, root)
			b:SetHeight(26)
			b.buttons = {}
			local x = 4
			for _, d in ipairs(tabDefs) do
				local btn = createButton(b, d.label, d.width, 20, { variant = "ghost", pill = true })
				btn:SetPoint("LEFT", b, "LEFT", x, 0)
				local k = d.key
				btn:SetScript("OnClick", function() onSelect(k) end)
				b.buttons[k] = btn
				x = x + d.width + 4
			end
			b.rightStart = x + 6
			function b:SetActiveKey(activeKey)
				for k, btn in pairs(self.buttons) do
					if btn.SetActive then btn:SetActive(k == activeKey) end
				end
			end
		end
		b._defs = tabDefs
		for _, btn in pairs(b.buttons or {}) do
			state.attachMicro(btn)
		end
		return b
	end

	local bar = makeTabBar(defs)
	bar:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	bar:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, 0)

	local refreshBtn = createButton(bar, "Refresh", 76, 20, { variant = "secondary", fontSize = 11 })
	refreshBtn:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
	refreshBtn:SetScript("OnClick", function()
		UI.Refresh("manual_btn")
	end)
	state.refreshBtn = refreshBtn

	if T and type(T.CreateBadgePill) == "function" then
		local pill = T.CreateBadgePill(bar, "Profiler OFF", "neutral", { height = 20, fontSize = 11 })
		pill.frame:SetPoint("RIGHT", refreshBtn, "LEFT", -6, 0)
		state.perfPill = pill
	end

	local sysBar = makeTabBar(sysDefs)
	sysBar:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
	sysBar:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -4)
	sysBar:Hide()

	state.subTabBar = bar
	state.systemSubBar = sysBar

	function bar.layoutTabs()
		local barW = (bar.GetWidth and bar:GetWidth()) or (state.root and state.root.GetWidth and state.root:GetWidth()) or 0
		if barW <= 0 then return end
		local pill = state.perfPill
		local pf = pill and pill.frame
		local CE = getCE()
		local perfOn = CE and CE.IsPerfEnabled and CE.IsPerfEnabled() == true
		local showPill = (pf ~= nil) and (perfOn or barW >= 780)
		if pf and pf.SetShown then pf:SetShown(showPill) end
		local pillW = 0
		if showPill then
			pillW = (pf.GetWidth and pf:GetWidth()) or 90
			if pillW <= 0 then pillW = 90 end
		end
		local refW = (state.refreshBtn and state.refreshBtn.GetWidth and state.refreshBtn:GetWidth()) or 76
		if refW <= 0 then refW = 76 end
		local rightReserved = 6 + refW + 6 + (showPill and (pillW + 6) or 0) + 6
		local availW = max(240, barW - rightReserved)
		local gap = (availW < 640) and 2 or 4
		local baseSum = 0
		for _, d in ipairs(defs) do
			local btn = bar.buttons and bar.buttons[d.key]
			if btn then
				if not btn._baseTabW then
					local cw = (btn.GetWidth and btn:GetWidth()) or d.width
					btn._baseTabW = (cw and cw > 0) and cw or d.width
				end
				baseSum = baseSum + btn._baseTabW
			end
		end
		local nTabs = #defs
		local needW = baseSum + max(0, nTabs - 1) * gap + 4
		local scale = (needW > availW and baseSum > 0) and ((availW - 4 - max(0, nTabs - 1) * gap) / baseSum) or 1.0
		local x = 4
		for _, d in ipairs(defs) do
			local btn = bar.buttons and bar.buttons[d.key]
			if btn then
				local bw = max(36, floor((btn._baseTabW or d.width) * scale))
				if btn.SetWidth then btn:SetWidth(bw) end
				if btn.ClearAllPoints and btn.SetPoint then
					btn:ClearAllPoints()
					btn:SetPoint("LEFT", bar, "LEFT", x, 0)
				end
				local lbl = btn._mmLabel or btn.fs
				if lbl and lbl.ClearAllPoints and lbl.SetPoint then
					lbl:ClearAllPoints()
					lbl:SetPoint("LEFT", btn, "LEFT", 4, 0)
					lbl:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
					if lbl.SetWordWrap then lbl:SetWordWrap(false) end
				end
				x = x + bw + gap
			end
		end
		bar.rightStart = x + 4
		if bar._activeKey and type(bar.SetActiveKey) == "function" then
			bar:SetActiveKey(bar._activeKey)
		end
	end
end

local VIEW_SPECS = {
	console_overview = { field = "overviewView", builder = buildOverviewView },
	console_database = { field = "databaseView", builder = buildDatabaseView },
	console_perf = { field = "perfView", builder = buildPerfView },
	console_setup2 = { field = "setupV2View", builder = buildSetupV2View },
	console_settings = { field = "settingsView", builder = buildSettingsView },
	console_mail = { field = "mailView", builder = buildMailView },
	console_tooltips = { field = "tooltipsView", builder = buildTooltipsView },
	console_ui = { field = "uiView", builder = buildAddonUIView },
	console_currency = { field = "currencyView", builder = buildCurrencyView },
	console_sounds = { field = "soundsView", builder = buildSoundsView },
	console_data = { field = "dataView", builder = buildDataView },
}

local function applyThemeSlice(startCard, startText, startSep, startAcc)
	local pal = getPal()
	for i = startCard, #state.styledCards do
		paintSurfaceCard(state.styledCards[i], pal)
	end
	for i = startText, #state.themedText do
		local item = state.themedText[i]
		setFsColor(item.fs, pal[item.key] or pal.text)
	end
	local sep = pal.separator or { 0.4, 0.4, 0.4, 0.4 }
	for i = startSep, #state.themedSeparators do
		local tex = state.themedSeparators[i]
		if tex and tex.SetColorTexture then
			tex:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.4)
		end
	end
	local accents = state.themedAccents or {}
	for i = startAcc, #accents do
		local acc = accents[i]
		if acc and acc.tex and acc.tex.SetColorTexture then
			local col = pal[acc.key] or pal.accentBlue or { 0.24, 0.64, 0.98 }
			acc.tex:SetColorTexture(col[1], col[2], col[3], acc.alpha or 0.85)
		end
	end
end

local function ensureBuilt()
	if state.built or not state.root then return end
	state.built = true
	buildSubTabBar(state.root)
	UI.ApplyTheme()
end

local function ensureView(subTab, forShow)
	if not state.root then return nil end
	if not state.built then
		ensureBuilt()
	end
	if subTab == "console_setup" then
		subTab = "console_setup2"
	end
	local spec = VIEW_SPECS[subTab]
	if not spec then return nil end
	local existing = state[spec.field]
	if existing then
		return existing
	end
	local prevCards = #state.styledCards
	local prevText = #state.themedText
	local prevSep = #state.themedSeparators
	local prevAcc = #(state.themedAccents or {})
	local view = spec.builder(state.root)
	state[spec.field] = view
	if view and view.frame and view.frame.Hide then
		view.frame:Hide()
	end
	applyThemeSlice(prevCards + 1, prevText + 1, prevSep + 1, prevAcc + 1)
	if subTab == "console_data" and view and view.actionStatusFs then
		setStatusMsg(state.actionStatus, state.actionStatusVariant)
	end
	if not forShow and view then
		if type(view.retheme) == "function" then view.retheme() end
		if type(view.layout) == "function" then view.layout() end
		if type(view.sync) == "function" then view.sync() end
	end
	return view
end

local function makeLazyControlsProxy(subTab, viewField, ctrlField)
	local proxy
	proxy = setmetatable({}, {
		__index = function(_, k)
			if not state.built or not state.root then return nil end
			if not state[viewField] then
				ensureView(subTab, false)
			end
			local cur = state[ctrlField]
			if type(cur) == "table" and cur ~= proxy then
				return cur[k]
			end
			return nil
		end,
	})
	return proxy
end

state.settingsControls = makeLazyControlsProxy("console_settings", "settingsView", "settingsControls")
state.mailControls = makeLazyControlsProxy("console_mail", "mailView", "mailControls")
state.tooltipControls = makeLazyControlsProxy("console_tooltips", "tooltipsView", "tooltipControls")
state.uiControls = makeLazyControlsProxy("console_ui", "uiView", "uiControls")
state.currencyControls = makeLazyControlsProxy("console_currency", "currencyView", "currencyControls")
state.soundControls = makeLazyControlsProxy("console_sounds", "soundsView", "soundControls")

---------------------------------------------------------------------------------------------------
-- Provider Public API
---------------------------------------------------------------------------------------------------

function UI.Mount(parent)
	if state.root then
		if parent and state.root:GetParent() ~= parent then
			state.root:SetParent(parent)
			state.root:ClearAllPoints()
			state.root:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
			state.root:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
		end
		return state.root
	end
	state.parent = parent
	local root = CreateFrame("Frame", nil, parent)
	root:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
	root:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
	root:Hide()
	state.root = root

	local T = getTheme()
	if not state.themeHooked and T then
		state.themeHooked = true
		if type(T.RegisterWidget) == "function" then
			T.RegisterWidget(root, UI.ApplyTheme)
		elseif type(T.OnModeChanged) == "function" then
			T.OnModeChanged(function() UI.ApplyTheme() end)
		elseif type(T.OnSkinChanged) == "function" then
			T.OnSkinChanged(function() UI.ApplyTheme() end)
		end
	end
	return root
end

local function getView(subTab)
	local spec = VIEW_SPECS[subTab]
	return spec and state[spec.field] or nil
end

local function isConsoleVisible()
	if not UI.IsShown() then return false end
	if state.root and type(state.root.IsVisible) == "function" and not state.root:IsVisible() then
		return false
	end
	return true
end

function UI.Show(subTab)
	if not state.root then return false end
	if not (ns.app and ns.app.snapshotExtension) and type(ns.EnsureSnapshotsLoaded) == "function" then
		ns.EnsureSnapshotsLoaded()
	end
	ensureBuilt()
	if subTab == "console_setup" then
		subTab = "console_setup2"
	end
	local wasShown = UI.IsShown()
	local prevTab = state.activeSubTab
	local target = SUB_TABS[subTab] and subTab or "console_overview"
	if wasShown and prevTab == target and not state.dirty then
		if not getView(target) then
			local builtView = ensureView(target, true)
			if builtView and builtView.frame then builtView.frame:Show() end
			UI.Layout()
			UI.Refresh("show")
		end
		return true
	end
	state.activeSubTab = target
	ensureView(target, true)
	state.root:Show()
	local isSystemTab = SYSTEM_TABS[target] == true
	if state.subTabBar and state.subTabBar.SetActiveKey then
		state.subTabBar:SetActiveKey(isSystemTab and "console_overview" or target)
	end
	if state.systemSubBar then
		if isSystemTab then
			state.systemSubBar:Show()
			if state.systemSubBar.SetActiveKey then state.systemSubBar:SetActiveKey(target) end
		else
			state.systemSubBar:Hide()
		end
	end
	if target ~= "console_currency" then
		local T = getTheme()
		local secBtn = state.currencyView and state.currencyView.sectionBtn or nil
		local dd = T and type(T.GetDropDownMenu) == "function" and T.GetDropDownMenu() or nil
		if secBtn and dd and dd.owner == secBtn and type(T.CloseDropDown) == "function" then
			T.CloseDropDown()
		end
	end
	if prevTab ~= target then
		if type(state.uiPreview) == "table" then
			state.uiPreview.skin = nil
			state.uiPreview.mode = nil
			state.uiPreview.tableStyle = nil
			state.uiPreview.priceMode = nil
			state.uiPreview.minimizedStyle = nil
		end
		if type(state.currencyPreview) == "table" then
			state.currencyPreview.colorMode = nil
			state.currencyPreview.unitStyle = nil
			state.currencyPreview.formatMode = nil
			state.currencyPreview.customPattern = nil
			state.currencyPreview.hideLeadingZeros = nil
		end
	end
	if target ~= "console_data" and state.dataView and type(state.dataView.resetArmed) == "function" then
		state.dataView.resetArmed()
	end
	for k, spec in pairs(VIEW_SPECS) do
		local v = state[spec.field]
		if v and v.frame then
			if k == target then v.frame:Show() else v.frame:Hide() end
		end
	end
	UI.Layout()
	UI.Refresh("show")
	return true
end

function UI.Hide()
	state.dirty = true
	local T = getTheme()
	local secBtn = state.currencyView and state.currencyView.sectionBtn or nil
	local dd = T and type(T.GetDropDownMenu) == "function" and T.GetDropDownMenu() or nil
	if secBtn and dd and dd.owner == secBtn and type(T.CloseDropDown) == "function" then
		T.CloseDropDown()
	end
	if state.dataView and type(state.dataView.resetArmed) == "function" then
		state.dataView.resetArmed()
	end
	if type(state.uiPreview) == "table" then
		state.uiPreview.skin = nil
		state.uiPreview.mode = nil
		state.uiPreview.tableStyle = nil
		state.uiPreview.priceMode = nil
		state.uiPreview.minimizedStyle = nil
	end
	if type(state.currencyPreview) == "table" then
		state.currencyPreview.colorMode = nil
		state.currencyPreview.unitStyle = nil
		state.currencyPreview.formatMode = nil
		state.currencyPreview.customPattern = nil
		state.currencyPreview.hideLeadingZeros = nil
	end
	if state.root then state.root:Hide() end
	return true
end

function UI.IsShown()
	return state.root ~= nil and state.root:IsShown() == true
end

function UI.GetActiveSubTab()
	return state.activeSubTab
end

function UI.Layout()
	if not state.built or not UI.IsShown() then return end
	if state.subTabBar and type(state.subTabBar.layoutTabs) == "function" then
		state.subTabBar.layoutTabs()
	end
	local active = getView(state.activeSubTab)
	if active and type(active.layout) == "function" then
		active.layout()
	end
end

function UI.ApplyTheme()
	if not state.built then return end
	applyThemeSlice(1, 1, 1, 1)
	local _, mode = getPal()
	local isLight = (mode == "light")
	for _, v in ipairs({ state.uiView, state.currencyView }) do
		local bar = v and v.vscroll and v.vscroll.bar
		if bar and type(bar.PaintTheme) == "function" then
			bar:PaintTheme(isLight)
		end
	end
	if state.dataView and state.dataView.actionStatusFs then
		setStatusMsg(state.actionStatus, state.actionStatusVariant)
	end
	if UI.IsShown() then
		if state.activeSubTab == "console_overview" and state.overviewView and type(state.overviewView.retheme) == "function" then
			state.overviewView.retheme()
		elseif state.activeSubTab == "console_setup2" and state.setupV2View and type(state.setupV2View.retheme) == "function" then
			state.setupV2View.retheme()
		elseif state.activeSubTab == "console_settings" and state.settingsView and type(state.settingsView.sync) == "function" then
			state.settingsView.sync()
		elseif state.activeSubTab == "console_database" and state.databaseView and type(state.databaseView.renderRows) == "function" then
			state.databaseView.renderRows()
		elseif state.activeSubTab == "console_mail" and state.mailView and type(state.mailView.retheme) == "function" then
			state.mailView.retheme()
		elseif state.activeSubTab == "console_tooltips" and state.tooltipsView and type(state.tooltipsView.retheme) == "function" then
			state.tooltipsView.retheme()
		elseif state.activeSubTab == "console_ui" and state.uiView and type(state.uiView.sync) == "function" then
			state.uiView.sync()
		elseif state.activeSubTab == "console_currency" and state.currencyView and type(state.currencyView.sync) == "function" then
			state.currencyView.sync()
		elseif state.activeSubTab == "console_sounds" and state.soundsView and type(state.soundsView.sync) == "function" then
			state.soundsView.sync()
		end
	end
end

function UI.SyncSettings()
	if not state.built then return end
	if not isConsoleVisible() then
		state.dirty = true
		return
	end
	local tab = state.activeSubTab
	if tab == "console_setup2" then
		if state.setupV2View and type(state.setupV2View.retheme) == "function" then
			state.setupV2View.retheme()
		end
	elseif tab == "console_settings" then
		if state.settingsView and type(state.settingsView.sync) == "function" then
			state.settingsView.sync()
		end
		local snd = state.soundsView
		if snd and snd.masterCheck and snd.masterCheck.SetChecked then
			local on = (ns.Sounds and type(ns.Sounds.IsEnabled) == "function")
				and (ns.Sounds.IsEnabled() == true)
				or not (_G.MerchantMasterDB and _G.MerchantMasterDB.soundEnabled == false)
			snd.masterCheck:SetChecked(on)
		end
	elseif tab == "console_mail" then
		if state.mailView and type(state.mailView.sync) == "function" then
			state.mailView.sync()
		end
	elseif tab == "console_tooltips" then
		if state.tooltipsView and type(state.tooltipsView.sync) == "function" then
			state.tooltipsView.sync()
		end
	elseif tab == "console_ui" then
		if state.uiView and type(state.uiView.sync) == "function" then
			state.uiView.sync()
		end
	elseif tab == "console_currency" then
		if state.currencyView and type(state.currencyView.sync) == "function" then
			state.currencyView.sync()
		end
	elseif tab == "console_sounds" then
		if state.soundsView and type(state.soundsView.sync) == "function" then
			state.soundsView.sync()
		end
		local sv = state.settingsView
		local msc = sv and type(state.settingsControls) == "table" and rawget(state.settingsControls, "masterSoundCheck")
		if msc and msc.SetChecked and msc._get then
			msc:SetChecked(msc._get() == true)
		end
	elseif tab == "console_data" then
		if state.dataView and type(state.dataView.sync) == "function" then
			state.dataView.sync()
		end
	end
end

function UI.SyncExtensions()
	if not state.built then return end
	local CE = getCE()
	if CE and type(CE.InvalidateStorageCache) == "function" then
		CE.InvalidateStorageCache()
	end
	if UI.IsShown() then
		UI.Layout()
		UI.Refresh("extension_changed")
		UI.SyncSettings()
	else
		state.dirty = true
	end
end

function UI.Refresh(reason)
	if not state.built or not UI.IsShown() then
		state.dirty = true
		return
	end
	if reason == "manual_btn" and not hasSnapshotExt() and type(ns.EnsureSnapshotsLoaded) == "function" then
		ns.EnsureSnapshotsLoaded(true)
	end
	if reason == "app_refresh" then
		if state.activeSubTab == "console_settings"
			or state.activeSubTab == "console_mail"
			or state.activeSubTab == "console_tooltips"
			or state.activeSubTab == "console_ui"
			or state.activeSubTab == "console_currency"
			or state.activeSubTab == "console_sounds"
			or state.activeSubTab == "console_data" then
			UI.SyncSettings()
		end
		return
	end
	state.dirty = false
	local CE = getCE()
	if state.perfPill and CE then
		local on = CE.IsPerfEnabled()
		state.perfPill:SetVariant(on and "orange" or "neutral", on and "Profiler ON" or "Profiler OFF")
	end
	local active = getView(state.activeSubTab)
	if active and type(active.refresh) == "function" then
		active.refresh(reason)
	end
end

UI._state = state

---------------------------------------------------------------------------------------------------
-- Provider Registration (Idempotent)
---------------------------------------------------------------------------------------------------

local provider = {
	Mount = UI.Mount,
	Show = UI.Show,
	Hide = UI.Hide,
	Refresh = UI.Refresh,
	Layout = UI.Layout,
	ApplyTheme = UI.ApplyTheme,
	SyncSettings = UI.SyncSettings,
	SyncExtensions = UI.SyncExtensions,
	IsShown = UI.IsShown,
	GetActiveSubTab = UI.GetActiveSubTab,
}

ns.consoleProvider = provider

if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterConsole) == "function" then
	_G.MerchantMasterAPI.RegisterConsole(provider)
elseif ns.app and type(ns.app.registerConsole) == "function" then
	ns.app.registerConsole(provider)
end
