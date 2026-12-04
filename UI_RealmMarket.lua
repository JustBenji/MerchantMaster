local _, ns = ...

local RM = {}
ns.RealmMarketUI = RM

local function T()
	return ns.Theme
end

local function ChartMod()
	return ns.Analytics and ns.Analytics.Chart
end

local function Model()
	return ns.RealmMarketModel
end

local function getPal()
	local t = T()
	if t and t.GetPalette then
		local p = t.GetPalette()
		if type(p) == "table" then return p end
	end
	return {
		mode = "dark",
		winBg = { 0.07, 0.08, 0.11, 0.96 },
		panelBg = { 0.09, 0.10, 0.14, 0.95 },
		cardBg = { 0.11, 0.12, 0.16, 0.94 },
		cardAltBg = { 0.14, 0.16, 0.21, 0.90 },
		glassFill = { 0.12, 0.14, 0.19, 0.88 },
		glassHover = { 0.18, 0.21, 0.27, 0.94 },
		border = { 0.24, 0.27, 0.34, 0.72 },
		separator = { 0.26, 0.29, 0.36, 0.55 },
		text = { 0.94, 0.95, 0.97, 1.0 },
		textSecondary = { 0.68, 0.72, 0.80, 1.0 },
		textMuted = { 0.48, 0.52, 0.60, 1.0 },
		accentBlue = { 0.26, 0.62, 0.98, 1.0 },
		accentGreen = { 0.16, 0.84, 0.48, 1.0 },
		accentRed = { 0.95, 0.32, 0.30, 1.0 },
		accentOrange = { 0.96, 0.66, 0.22, 1.0 },
		accentPurple = { 0.68, 0.44, 0.96, 1.0 },
		gold = { 0.90, 0.75, 0.34, 1.0 },
		hexGreen = "29d67a",
		hexRed = "f2524d",
		hexOrange = "f5a838",
		hexBlue = "429ef9",
		hexMuted = "7a8599",
	}
end

local function formatInt(v)
	local n = math.floor((tonumber(v) or 0) + 0.5)
	local neg = n < 0
	if neg then n = -n end
	local s = tostring(n)
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return neg and ("-" .. out) or out
end

local function formatRate(v)
	local n = tonumber(v) or 0
	if n >= 100 then return formatInt(n) end
	if n >= 10 then return string.format("%.1f", n) end
	if n > 0 then return string.format("%.2f", n) end
	return "0"
end

local function formatSignedNum(v, fmt)
	local n = tonumber(v) or 0
	return string.format(fmt or "%+.2f", n)
end

local function formatAge(ts)
	local t = tonumber(ts) or 0
	if t <= 0 then return "Unknown" end
	local now = (_G.time and _G.time()) or (os and os.time and os.time()) or t
	local diff = math.max(0, math.floor(now - t))
	if diff < 120 then return "Just now" end
	if diff < 3600 then return tostring(math.floor(diff / 60)) .. "m ago" end
	if diff < 86400 then return tostring(math.floor(diff / 3600)) .. "h ago" end
	return tostring(math.floor(diff / 86400)) .. "d ago"
end

local function safeFont(fs, size, weight)
	if not fs then return end
	local t = T()
	if t and t.ApplyFont then
		pcall(t.ApplyFont, fs, size or 11, weight or "regular")
	elseif fs.SetFont then
		local path = (t and t.GetFontPath and t.GetFontPath(weight == "semibold")) or "Fonts\\FRIZQT__.TTF"
		pcall(fs.SetFont, fs, path, size or 11, "")
	end
end

local function makeSurface(frame, fillKey, radius)
	local pal = getPal()
	local bg = pal[fillKey or "cardBg"] or pal.cardBg or { 0.11, 0.12, 0.16, 0.94 }
	local bd = pal.border or { 0.25, 0.28, 0.34, 0.7 }
	local t = T()
	if t and t.NineApple and not frame._mmSurface then
		frame._mmSurface = t.NineApple(frame, radius or "glass_r12", bg, false, { noSpecular = true })
	elseif frame._mmSurface and frame._mmSurface.UpdateTheme then
		pcall(frame._mmSurface.UpdateTheme, frame._mmSurface, bg, false)
	end
	if not frame._mmSurface then
		if not frame._mmBgTex then
			frame._mmBgTex = frame:CreateTexture(nil, "BACKGROUND", nil, 0)
			frame._mmBgTex:SetAllPoints(frame)
		end
		frame._mmBgTex:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.92)
	end
	if not frame._mmBorderTop then
		frame._mmBorderTop = frame:CreateTexture(nil, "BORDER", nil, 1)
		frame._mmBorderTop:SetPoint("TOPLEFT", 0, 0)
		frame._mmBorderTop:SetPoint("TOPRIGHT", 0, 0)
		frame._mmBorderTop:SetHeight(1)
	end
	frame._mmBorderTop:SetColorTexture(bd[1], bd[2], bd[3], (bd[4] or 0.7) * 0.45)
	if not frame._mmBorderBot then
		frame._mmBorderBot = frame:CreateTexture(nil, "BORDER", nil, 1)
		frame._mmBorderBot:SetPoint("BOTTOMLEFT", 0, 0)
		frame._mmBorderBot:SetPoint("BOTTOMRIGHT", 0, 0)
		frame._mmBorderBot:SetHeight(1)
	end
	frame._mmBorderBot:SetColorTexture(bd[1], bd[2], bd[3], (bd[4] or 0.7) * 0.35)
end

local function makePillButton(parent, label, width, height)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width or 90, height or 22)
	local bg = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
	bg:SetAllPoints(btn)
	btn._bgTex = bg

	local bdr = btn:CreateTexture(nil, "BORDER", nil, 0)
	bdr:SetPoint("BOTTOMLEFT", 0, 0)
	bdr:SetPoint("BOTTOMRIGHT", 0, 0)
	bdr:SetHeight(2)
	btn._accentBar = bdr

	local hl = btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(btn)
	hl:SetColorTexture(1, 1, 1, 0.08)

	local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("CENTER", 0, 0)
	fs:SetWordWrap(false)
	safeFont(fs, 11, "semibold")
	fs:SetText(label or "")
	btn.fs = fs
	if btn.SetFontString then btn:SetFontString(fs) end
	return btn
end

local function stylePillButton(btn, active, accent)
	if not btn then return end
	local pal = getPal()
	local ac = accent or pal.accentBlue
	if active then
		btn._bgTex:SetColorTexture(ac[1], ac[2], ac[3], (pal.mode == "light") and 0.18 or 0.24)
		btn._accentBar:SetColorTexture(ac[1], ac[2], ac[3], 0.95)
		btn._accentBar:Show()
		btn.fs:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1.0)
	else
		local bg = pal.cardAltBg or pal.glassFill or { 0.14, 0.15, 0.20, 0.85 }
		btn._bgTex:SetColorTexture(bg[1], bg[2], bg[3], (pal.mode == "light") and 0.65 or 0.70)
		btn._accentBar:Hide()
		local sc = pal.textSecondary or pal.text
		btn.fs:SetTextColor(sc[1], sc[2], sc[3], sc[4] or 1.0)
	end
end

local function regimeColor(pal, label)
	local s = tostring(label or ""):lower()
	if s:find("buyer") or s:find("cheap") or s:find("low") or s:find("quiet") then
		return (s:find("buyer") or s:find("cheap")) and pal.accentGreen or pal.accentBlue
	elseif s:find("seller") or s:find("elevated") or s:find("spike") or s:find("high") or s:find("busy") or s:find("active") then
		return (s:find("seller") or s:find("spike")) and pal.accentRed or pal.accentOrange
	end
	return pal.textSecondary
end

local function attachSimpleTooltip(frame, buildFn)
	if not frame then return end
	frame:EnableMouse(true)
	frame:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if not tip then return end
		tip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
		buildFn(tip)
		local t = T()
		if t and t.LiftTooltip then t.LiftTooltip(tip) end
		tip:Show()
	end)
	frame:SetScript("OnLeave", function()
		if _G.GameTooltip then _G.GameTooltip:Hide() end
	end)
end

local function syncHoverPeers(peers, src, idx)
	for _, peer in ipairs(peers) do
		if peer and peer ~= src and peer.SetHoverIndex then
			peer:SetHoverIndex(idx)
		end
	end
end

function RM.Create(parent, ctx)
	local db = function() return _G.MerchantMasterDB or {} end
	local mod = Model()
	local chartApi = ChartMod()

	local root = CreateFrame("Frame", nil, parent)
	root:SetAllPoints(parent)
	root:Hide()

	local d = db()
	local state = {
		viewKey = d.realmMarketView or "studio",
		segKey = d.realmMarketSeg or "all",
		zoomKey = d.realmMarketZoom or "7d",
		cmpSegKey = d.realmMarketCompareSeg or "consumables",
		lastW = 0,
		lastH = 0,
		syncing = false,
	}
	if state.cmpSegKey == state.segKey then
		state.cmpSegKey = (state.segKey == "all") and "consumables" or "all"
	end

	-- Row 1: 5 Views + Zoom + Source Freshness Badge
	local viewBar = CreateFrame("Frame", nil, root)
	viewBar:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	viewBar:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, 0)
	viewBar:SetHeight(32)
	makeSurface(viewBar, "panelBg", "glass_r12")

	local viewBtns = {}
	local vx = 8
	for _, vDef in ipairs(mod.VIEWS) do
		local bw = (vDef.key == "cycle") and 112 or (vDef.key == "inversion" and 94 or 86)
		local b = makePillButton(viewBar, vDef.label, bw, 22)
		b:SetPoint("LEFT", viewBar, "LEFT", vx, 0)
		vx = vx + bw + 4
		b._key = vDef.key
		b:SetScript("OnClick", function()
			root:SelectView(vDef.key)
		end)
		viewBtns[vDef.key] = b
	end

	local freshFs = viewBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	freshFs:SetPoint("RIGHT", viewBar, "RIGHT", -10, 0)
	freshFs:SetJustifyH("RIGHT")
	safeFont(freshFs, 10, "regular")

	local zoomBtns = {}
	local rightAnchor = freshFs
	for idx = #mod.ZOOMS, 1, -1 do
		local zDef = mod.ZOOMS[idx]
		local b = makePillButton(viewBar, zDef.label, 42, 22)
		b:SetPoint("RIGHT", rightAnchor, "LEFT", idx == #mod.ZOOMS and -10 or -4, 0)
		b._key = zDef.key
		b:SetScript("OnClick", function()
			root:SelectZoom(zDef.key)
		end)
		zoomBtns[zDef.key] = b
		rightAnchor = b
	end

	-- Row 2: 7 Segment Pills + View-3 comparison toggle
	local segBar = CreateFrame("Frame", nil, root)
	segBar:SetPoint("TOPLEFT", viewBar, "BOTTOMLEFT", 0, -4)
	segBar:SetPoint("TOPRIGHT", viewBar, "BOTTOMRIGHT", 0, -4)
	segBar:SetHeight(30)
	makeSurface(segBar, "cardBg", "glass_r12")

	local segBtns = {}
	local sx = 8
	for _, sDef in ipairs(mod.SEGMENTS) do
		local bw = math.max(66, #sDef.label * 7 + 16)
		local b = makePillButton(segBar, sDef.label, bw, 20)
		b:SetPoint("LEFT", segBar, "LEFT", sx, 0)
		sx = sx + bw + 4
		b._key = sDef.key
		b:SetScript("OnClick", function()
			root:SelectSegment(sDef.key)
		end)
		segBtns[sDef.key] = b
	end

	local vsBtn = makePillButton(segBar, "vs Consumables", 128, 20)
	vsBtn:SetPoint("RIGHT", segBar, "RIGHT", -8, 0)
	vsBtn:SetScript("OnClick", function()
		local idx = 1
		for i, sDef in ipairs(mod.SEGMENTS) do
			if sDef.key == state.cmpSegKey then idx = i; break end
		end
		for step = 1, #mod.SEGMENTS do
			local nextSeg = mod.SEGMENTS[((idx + step - 1) % #mod.SEGMENTS) + 1]
			if nextSeg.key ~= state.segKey then
				state.cmpSegKey = nextSeg.key
				db().realmMarketCompareSeg = state.cmpSegKey
				root:Refresh(true)
				return
			end
		end
	end)
	vsBtn:Hide()

	-- Row 3: Slim 4-KPI Strip (54px)
	local kpiRow = CreateFrame("Frame", nil, root)
	kpiRow:SetPoint("TOPLEFT", segBar, "BOTTOMLEFT", 0, -6)
	kpiRow:SetPoint("TOPRIGHT", segBar, "BOTTOMRIGHT", 0, -6)
	kpiRow:SetHeight(54)

	local kpis = {}
	local kpiTitles = { "PRICE INDEX (100 BASE)", "ACTIVE LOTS (AH UNITS)", "SALES VELOCITY (/HR)", "MARKET MOOD" }
	for i = 1, 4 do
		local c = CreateFrame("Frame", nil, kpiRow)
		makeSurface(c, "cardBg", "glass_r12")
		local titleFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		titleFs:SetPoint("TOPLEFT", 12, -7)
		titleFs:SetPoint("TOPRIGHT", -10, -7)
		titleFs:SetJustifyH("LEFT")
		safeFont(titleFs, 10, "semibold")
		titleFs:SetText(kpiTitles[i])

		local valFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		valFs:SetPoint("TOPLEFT", 12, -20)
		valFs:SetPoint("TOPRIGHT", -10, -20)
		valFs:SetJustifyH("LEFT")
		safeFont(valFs, 15, "semibold")

		local subFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		subFs:SetPoint("TOPLEFT", 12, -38)
		subFs:SetPoint("TOPRIGHT", -10, -38)
		subFs:SetJustifyH("LEFT")
		safeFont(subFs, 10, "regular")

		c.titleFs, c.valFs, c.subFs = titleFs, valFs, subFs
		kpis[i] = c
	end

	attachSimpleTooltip(kpis[1], function(tip)
		local sl = state.lastSlice
		local cur = sl and sl.cur or {}
		tip:AddLine("Price Index (Geometric Mean, 30d = 100)")
		tip:AddDoubleLine("Current Index:", string.format("%.1f (%s)", cur.idx or 100, tostring(cur.pReg or "Normal")))
		tip:AddDoubleLine("vs 7d Median:", string.format("%+.2f z-score", cur.pZ7 or 0))
		tip:AddDoubleLine("vs Same Hour (HH:00):", string.format("%+.2f z-score", cur.pZH or 0))
		tip:AddLine("Buy Dot: Index below -1s band AND Lots above +1s band.", 0.25, 0.85, 0.45, true)
		tip:AddLine("Sell Dot: Index above +1s band AND Lots below -1s band.", 0.95, 0.35, 0.30, true)
	end)
	attachSimpleTooltip(kpis[2], function(tip)
		local sl = state.lastSlice
		local cur = sl and sl.cur or {}
		tip:AddLine("Active Lots (Listed AH Units)")
		tip:AddDoubleLine("Current Lots:", formatInt(cur.lots or 0))
		tip:AddDoubleLine("Regime / vs 7d:", string.format("%s (%+.2f)", tostring(cur.sReg or "Normal"), cur.sZ7 or 0))
		tip:AddDoubleLine("vs Same Hour:", string.format("%+.2f", cur.sZH or 0))
		tip:AddLine("Note: Reflects total listed AH supply, not direct online player count.", 0.72, 0.76, 0.84, true)
	end)
	attachSimpleTooltip(kpis[3], function(tip)
		local sl = state.lastSlice
		local cur = sl and sl.cur or {}
		tip:AddLine("Sales Velocity (FIFO Price-Ceiling Flow)")
		tip:AddDoubleLine("Units Sold / Hr:", formatRate(cur.vel or 0))
		tip:AddDoubleLine("Active Movers:", formatInt(cur.mov or 0))
		tip:AddDoubleLine("Velocity vs 7d:", string.format("%s (%+.2f)", tostring(cur.vReg or "Normal"), cur.vZH or 0))
		tip:AddLine("Matches partial stack shrinks and cheapest-ceiling lot disappearances between AH scans.", 0.72, 0.76, 0.84, true)
	end)
	attachSimpleTooltip(kpis[4], function(tip)
		local sl = state.lastSlice
		local cur = sl and sl.cur or {}
		tip:AddLine("Market Mood & Churn Activity")
		tip:AddDoubleLine("Mood Score:", string.format("%s (%+.2f)", tostring(cur.mLbl or "Balanced"), cur.mood or 0))
		tip:AddDoubleLine("Churn Activity / Hr:", formatRate(cur.act or 0))
		tip:AddDoubleLine("Activity Regime:", tostring(cur.aReg or "Normal"))
		tip:AddLine("Formula: Mood = clamp((PriceZ - SupplyZ) / 2, -1, +1). Negative = Buyer's Market.", 0.72, 0.76, 0.84, true)
	end)

	-- Row 4: Body Canvas
	local body = CreateFrame("Frame", nil, root)
	body:SetPoint("TOPLEFT", kpiRow, "BOTTOMLEFT", 0, -6)
	body:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)

	-- Shared Pair Views (Views 1 Studio, 2 Cycle & Flow, 5 Inversion)
	local pairBox = CreateFrame("Frame", nil, body)
	pairBox:SetAllPoints(body)
	local pairTop = chartApi.CreateLineChart(pairBox, 700, 260, { title = "Realm Price Index", studioAccent = true })
	local pairBot = chartApi.CreateBarChart(pairBox, 700, 170, { title = "Activity & Sold Velocity" })

	-- View 3: Compare (Line + 7-row Segment Pulse Table)
	local cmpBox = CreateFrame("Frame", nil, body)
	cmpBox:SetAllPoints(body)
	cmpBox:Hide()
	local cmpLine = chartApi.CreateLineChart(cmpBox, 700, 220, { title = "Segment Comparison (Indexed to 100 at Window Start)", studioAccent = true })
	local cmpTable = CreateFrame("Frame", nil, cmpBox)
	makeSurface(cmpTable, "cardBg", "glass_r12")

	local cmpHdr = cmpTable:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cmpHdr:SetPoint("TOPLEFT", 12, -8)
	safeFont(cmpHdr, 10, "semibold")
	cmpHdr:SetText("SEGMENT PULSE (CLICK ANY ROW TO FILTER)")

	local cmpCols = {
		{ title = "Segment", w = 130, align = "LEFT" },
		{ title = "Price Idx", w = 78, align = "RIGHT" },
		{ title = "7d Shift", w = 72, align = "RIGHT" },
		{ title = "Lots", w = 88, align = "RIGHT" },
		{ title = "Vel/h", w = 72, align = "RIGHT" },
		{ title = "Act/h", w = 72, align = "RIGHT" },
		{ title = "Market Mood", w = 120, align = "RIGHT" },
	}
	local cmpHdrCells = {}
	for ci, col in ipairs(cmpCols) do
		local hfs = cmpTable:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		safeFont(hfs, 10, "semibold")
		hfs:SetJustifyH(col.align)
		hfs:SetText(col.title)
		cmpHdrCells[ci] = hfs
	end

	local cmpRows = {}
	for ri = 1, 7 do
		local rb = CreateFrame("Button", nil, cmpTable)
		rb:SetHeight(24)
		local rBg = rb:CreateTexture(nil, "BACKGROUND", nil, 0)
		rBg:SetAllPoints(rb)
		rb._bgTex = rBg
		local rHl = rb:CreateTexture(nil, "HIGHLIGHT")
		rHl:SetAllPoints(rb)
		rHl:SetColorTexture(1, 1, 1, 0.07)
		rb.cells = {}
		for ci, col in ipairs(cmpCols) do
			local fs = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			safeFont(fs, 11, ci == 1 and "semibold" or "regular")
			fs:SetJustifyH(col.align)
			fs:SetWordWrap(false)
			rb.cells[ci] = fs
		end
		rb:SetScript("OnClick", function(self)
			if self._segKey then root:SelectSegment(self._segKey) end
		end)
		cmpRows[ri] = rb
	end

	-- View 4: 2x2 Quadrant Deck (4 synced charts)
	local deckBox = CreateFrame("Frame", nil, body)
	deckBox:SetAllPoints(body)
	deckBox:Hide()
	local deckPrice = chartApi.CreateLineChart(deckBox, 360, 200, { title = "1. Price Index (+/- 1s Band)", studioAccent = true })
	local deckLots = chartApi.CreateLineChart(deckBox, 360, 200, { title = "2. Active Lots (Supply Band)" })
	local deckVel = chartApi.CreateLineChart(deckBox, 360, 200, { title = "3. Sales Velocity (/hr)" })
	local deckAct = chartApi.CreateBarChart(deckBox, 360, 200, { title = "4. Listing Churn Activity (/hr)" })
	local deckList = { deckPrice, deckLots, deckVel, deckAct }

	local function makeDeckHover(src)
		return function(idx)
			if state.syncing then return end
			state.syncing = true
			syncHoverPeers(deckList, src, idx)
			state.syncing = false
		end
	end
	local function makePairHover(src)
		return function(idx)
			if state.syncing then return end
			state.syncing = true
			local target = (src == pairTop) and pairBot or pairTop
			if target and target.SetHoverIndex then target:SetHoverIndex(idx) end
			state.syncing = false
		end
	end

	root._pairTop, root._pairBot = pairTop, pairBot
	root._cmpLine, root._cmpRows = cmpLine, cmpRows
	root._deckCharts = deckList
	root._viewBtns, root._segBtns, root._zoomBtns = viewBtns, segBtns, zoomBtns
	root._kpis = kpis

	local function paintControls()
		local pal = getPal()
		makeSurface(viewBar, "panelBg", "glass_r12")
		makeSurface(segBar, "cardBg", "glass_r12")
		makeSurface(cmpTable, "cardBg", "glass_r12")
		for k, b in pairs(viewBtns) do
			stylePillButton(b, k == state.viewKey, pal.accentBlue)
		end
		for k, b in pairs(zoomBtns) do
			stylePillButton(b, k == state.zoomKey, pal.gold or pal.accentOrange)
		end
		for k, b in pairs(segBtns) do
			stylePillButton(b, k == state.segKey, pal.accentGreen)
		end
		vsBtn:SetShown(state.viewKey == "compare")
		if vsBtn:IsShown() then
			vsBtn.fs:SetText("vs " .. (mod.SEG_LABELS[state.cmpSegKey] or "Consumables"))
			stylePillButton(vsBtn, true, pal.accentPurple or pal.accentOrange)
		end
		freshFs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1.0)
	end

	local function paintKpis(sl)
		local pal = getPal()
		local cur = sl.cur or {}
		local pCol = regimeColor(pal, cur.pReg)
		local sCol = regimeColor(pal, cur.sReg)
		local vCol = regimeColor(pal, cur.vReg)
		local mCol = regimeColor(pal, cur.mLbl)
		for i = 1, 4 do
			makeSurface(kpis[i], "cardBg", "glass_r12")
			kpis[i].titleFs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1.0)
			kpis[i].subFs:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
		end
		kpis[1].valFs:SetText(string.format("%.1f", cur.idx or 100))
		kpis[1].valFs:SetTextColor(pCol[1], pCol[2], pCol[3], 1.0)
		kpis[1].subFs:SetText(string.format("%s (%s vs 7d)", tostring(cur.pReg or "Normal"), formatSignedNum(cur.pZ7)))

		kpis[2].valFs:SetText(formatInt(cur.lots or 0))
		kpis[2].valFs:SetTextColor(sCol[1], sCol[2], sCol[3], 1.0)
		kpis[2].subFs:SetText(string.format("%s (%s vs 7d)", tostring(cur.sReg or "Normal"), formatSignedNum(cur.sZ7)))

		kpis[3].valFs:SetText(formatRate(cur.vel or 0) .. "/h")
		kpis[3].valFs:SetTextColor(vCol[1], vCol[2], vCol[3], 1.0)
		kpis[3].subFs:SetText(string.format("%s | %d movers", tostring(cur.vReg or "Normal"), cur.mov or 0))

		kpis[4].valFs:SetText(tostring(cur.mLbl or "Balanced"))
		kpis[4].valFs:SetTextColor(mCol[1], mCol[2], mCol[3], 1.0)
		kpis[4].subFs:SetText(string.format("Act %s/h | %s", formatRate(cur.act or 0), formatSignedNum(cur.mood)))
	end

	local function layoutCmpTable(w, h)
		if w <= 0 or h <= 0 then return end
		local innerW = math.max(300, w - 24)
		local fixedW = 0
		for ci = 2, #cmpCols do fixedW = fixedW + cmpCols[ci].w end
		local nameW = math.max(100, innerW - fixedW - 12)
		local colX = {}
		local x = 12
		for ci, col in ipairs(cmpCols) do
			local cw = (ci == 1) and nameW or col.w
			colX[ci] = { x = x, w = cw }
			cmpHdrCells[ci]:ClearAllPoints()
			cmpHdrCells[ci]:SetPoint("TOPLEFT", cmpTable, "TOPLEFT", x, -24)
			cmpHdrCells[ci]:SetWidth(cw)
			x = x + cw
		end
		local rowH = math.max(18, math.min(26, math.floor((h - 46) / 7)))
		for ri, rb in ipairs(cmpRows) do
			rb:ClearAllPoints()
			rb:SetPoint("TOPLEFT", cmpTable, "TOPLEFT", 6, -(38 + (ri - 1) * rowH))
			rb:SetPoint("TOPRIGHT", cmpTable, "TOPRIGHT", -6, -(38 + (ri - 1) * rowH))
			rb:SetHeight(rowH - 2)
			for ci = 1, #cmpCols do
				rb.cells[ci]:ClearAllPoints()
				rb.cells[ci]:SetPoint("LEFT", rb, "LEFT", colX[ci].x - 6, 0)
				rb.cells[ci]:SetWidth(colX[ci].w)
			end
		end
	end

	function root:Layout(width, height)
		local w = tonumber(width) or (self.GetWidth and self:GetWidth()) or 880
		local h = tonumber(height) or (self.GetHeight and self:GetHeight()) or 580
		if w < 100 or h < 100 then return end
		state.lastW, state.lastH = w, h

		local cardW = math.max(80, math.floor((w - 18) / 4))
		for i = 1, 4 do
			kpis[i]:ClearAllPoints()
			kpis[i]:SetPoint("TOPLEFT", kpiRow, "TOPLEFT", (i - 1) * (cardW + 6), 0)
			kpis[i]:SetSize(cardW, 54)
		end

		local bodyH = math.max(200, h - 132)
		local topH = math.max(130, math.floor(bodyH * 0.60))
		local botH = math.max(96, bodyH - topH - 6)

		pairTop:ClearAllPoints()
		pairTop:SetPoint("TOPLEFT", pairBox, "TOPLEFT", 0, 0)
		pairTop:Layout(w, topH)
		pairBot:ClearAllPoints()
		pairBot:SetPoint("TOPLEFT", pairTop, "BOTTOMLEFT", 0, -6)
		pairBot:Layout(w, botH)

		local cmpTopH = math.max(120, math.floor(bodyH * 0.54))
		local cmpBotH = math.max(150, bodyH - cmpTopH - 6)
		cmpLine:ClearAllPoints()
		cmpLine:SetPoint("TOPLEFT", cmpBox, "TOPLEFT", 0, 0)
		cmpLine:Layout(w, cmpTopH)
		cmpTable:ClearAllPoints()
		cmpTable:SetPoint("TOPLEFT", cmpLine, "BOTTOMLEFT", 0, -6)
		cmpTable:SetSize(w, cmpBotH)
		layoutCmpTable(w, cmpBotH)

		local qw = math.max(140, math.floor((w - 6) / 2))
		local qh = math.max(100, math.floor((bodyH - 6) / 2))
		deckPrice:ClearAllPoints(); deckPrice:SetPoint("TOPLEFT", deckBox, "TOPLEFT", 0, 0); deckPrice:Layout(qw, qh)
		deckLots:ClearAllPoints(); deckLots:SetPoint("TOPLEFT", deckBox, "TOPLEFT", qw + 6, 0); deckLots:Layout(qw, qh)
		deckVel:ClearAllPoints(); deckVel:SetPoint("TOPLEFT", deckBox, "TOPLEFT", 0, -(qh + 6)); deckVel:Layout(qw, qh)
		deckAct:ClearAllPoints(); deckAct:SetPoint("TOPLEFT", deckBox, "TOPLEFT", qw + 6, -(qh + 6)); deckAct:Layout(qw, qh)
	end

	local function renderStudio(sl, pal)
		pairBox:Show(); cmpBox:Hide(); deckBox:Hide()
		local pts = sl.points or {}
		local normLots = {}
		local lotSum, lotN = 0, 0
		for _, p in ipairs(pts) do lotSum = lotSum + (p.lots or 0); lotN = lotN + 1 end
		local lotMean = (lotN > 0 and lotSum > 0) and (lotSum / lotN) or 1
		for i, p in ipairs(pts) do
			normLots[i] = 100 * ((p.lots or 0) / lotMean)
		end
		pairTop:SetData({
			{ name = sl.segLabel .. " Price Index", colorKey = "blue", points = pts },
		}, {
			title = sl.segLabel .. " Price Index (+/- 1s Band, Orange Supply Step)",
			summary = string.format("Idx %.1f | %s", sl.cur.idx or 100, tostring(sl.cur.mLbl or "Balanced")),
			preserveColor = true,
			preserveOrder = true,
			band = { upper = sl.band.upper, lower = sl.band.lower, color = { pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3], 0.14 } },
			stepSeries = { name = "Supply Index", points = normLots, color = { pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.78 } },
			zones = sl.zones,
			onHoverIndex = makePairHover(pairTop),
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
			formatTooltip = function(tip, _, idx)
				local pt = pts[idx]
				if not pt then return end
				tip:AddLine(pt.label or "", pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3])
				tip:AddDoubleLine("Price Index:", string.format("%.1f (Band %.1f..%.1f)", pt.idx, pt.bLo, pt.bHi))
				tip:AddDoubleLine("Active Lots:", formatInt(pt.lots))
				tip:AddDoubleLine("Sales Vel / Activity:", string.format("%s/h  |  %s/h", formatRate(pt.vel), formatRate(pt.act)))
				if pt.zone == "buy" then tip:AddLine("Signal: BUY WINDOW (Low price + High supply)", 0.2, 0.85, 0.45)
				elseif pt.zone == "sell" then tip:AddLine("Signal: SELL PEAK (High price + Thin supply)", 0.95, 0.35, 0.30) end
			end,
		})
		local barPts = {}
		for i, p in ipairs(pts) do
			local barCol = (p.mood >= 0.15) and pal.accentGreen or ((p.mood <= -0.15) and pal.accentRed or pal.accentBlue)
			barPts[i] = {
				day = p.day, label = p.label, value = p.act, vel = p.vel,
				newQ = p.newQ, sold = p.sold, canc = p.canc, exp = p.exp, mood = p.mood,
				barColor = { barCol[1], barCol[2], barCol[3], 0.88 },
			}
		end
		pairBot:SetData(barPts, {
			title = sl.segLabel .. " Churn Activity & Velocity (Per Hour)",
			summary = string.format("Act %s/h | Vel %s/h", formatRate(sl.cur.act or 0), formatRate(sl.cur.vel or 0)),
			onHoverIndex = makePairHover(pairBot),
			formatY = formatRate,
			formatTooltip = function(tip, pt)
				tip:AddLine(pt.label or "", pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3])
				tip:AddDoubleLine("Total Activity:", formatRate(pt.value) .. "/h")
				tip:AddDoubleLine("Sold (FIFO Est.):", formatInt(pt.sold))
				tip:AddDoubleLine("New Listings:", formatInt(pt.newQ))
				tip:AddDoubleLine("Cancelled / Expired:", string.format("%s / %s", formatInt(pt.canc), formatInt(pt.exp)))
			end,
		})
	end

	local function renderCycle(sl, pal)
		pairBox:Show(); cmpBox:Hide(); deckBox:Hide()
		local profile = mod.GetHourlyCycleProfile(state.segKey, state.econOverride)
		pairTop:SetData({
			{ name = "Avg Price Index by Hour", colorKey = "blue", points = profile },
		}, {
			title = sl.segLabel .. " 24h Intraday Rhythm (00:00 - 23:00 Folded History)",
			summary = "Find cheapest & peak hours directly from data",
			preserveColor = true,
			preserveOrder = true,
			onHoverIndex = makePairHover(pairTop),
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
			formatTooltip = function(tip, _, idx)
				local pt = profile[idx]
				if not pt then return end
				tip:AddLine("Hour " .. (pt.label or "") .. string.format(" (%d samples)", pt.count or 0), pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3])
				tip:AddDoubleLine("Avg Price Index:", string.format("%.1f", pt.idx))
				tip:AddDoubleLine("Avg Active Lots:", formatInt(pt.lots))
				tip:AddDoubleLine("Avg Sold / Hr:", formatRate(pt.vel))
			end,
		})
		local flowBars = {}
		for i, pt in ipairs(profile) do
			local expiryShare = (pt.canc + pt.exp) > pt.sold
			flowBars[i] = {
				day = pt.day, label = pt.label, value = pt.newQ + pt.sold + pt.canc + pt.exp,
				newQ = pt.newQ, sold = pt.sold, canc = pt.canc, exp = pt.exp,
				barColor = expiryShare and pal.accentOrange or pal.accentGreen,
			}
		end
		pairBot:SetData(flowBars, {
			title = "24h Listing Flow by Hour (Green = Demand-Led, Orange = Expiry/Cancel-Led)",
			summary = "Hover hour for New / Sold / Cancelled / Expired",
			onHoverIndex = makePairHover(pairBot),
			formatY = formatRate,
			formatTooltip = function(tip, pt)
				tip:AddLine("Hour " .. (pt.label or ""), pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3])
				tip:AddDoubleLine("New Listings / h:", formatRate(pt.newQ))
				tip:AddDoubleLine("Sold (FIFO) / h:", formatRate(pt.sold))
				tip:AddDoubleLine("Cancelled / h:", formatRate(pt.canc))
				tip:AddDoubleLine("Expired / h:", formatRate(pt.exp))
			end,
		})
	end

	local function renderCompare(pal)
		pairBox:Hide(); cmpBox:Show(); deckBox:Hide()
		local rows = mod.GetCompareRows(state.zoomKey, state.econOverride)
		local byKey = {}
		for _, r in ipairs(rows) do byKey[r.segKey] = r end
		local primary = byKey[state.segKey] or byKey.all
		local peer = byKey[state.cmpSegKey]
		local realmAll = byKey.all
		local series = {}
		if primary then series[#series + 1] = { name = primary.segLabel, colorKey = "green", points = primary.normPoints } end
		if peer and peer ~= primary then series[#series + 1] = { name = peer.segLabel, colorKey = "orange", points = peer.normPoints } end
		if realmAll and realmAll ~= primary and realmAll ~= peer then
			series[#series + 1] = { name = "All Realm", colorKey = "blue", points = realmAll.normPoints }
		end
		cmpLine:SetData(series, {
			title = string.format("Relative Performance (%s vs %s, Window Start = 100)", primary and primary.segLabel or "Realm", peer and peer.segLabel or "All"),
			preserveColor = true,
			preserveOrder = true,
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
		})
		for ci, hfs in ipairs(cmpHdrCells) do
			hfs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1.0)
		end
		cmpHdr:SetTextColor(pal.gold and pal.gold[1] or pal.text[1], pal.gold and pal.gold[2] or pal.text[2], pal.gold and pal.gold[3] or pal.text[3], 1.0)
		for ri = 1, 7 do
			local rb = cmpRows[ri]
			local row = rows[ri]
			if rb and row then
				rb._segKey = row.segKey
				local isSel = (row.segKey == state.segKey)
				local cur = row.cur
				rb._bgTex:SetColorTexture(
					isSel and pal.accentBlue[1] or pal.cardAltBg[1],
					isSel and pal.accentBlue[2] or pal.cardAltBg[2],
					isSel and pal.accentBlue[3] or pal.cardAltBg[3],
					isSel and 0.22 or ((ri % 2 == 0) and 0.35 or 0.14)
				)
				local shiftCol = (cur.pZ7 or 0) >= 0 and pal.accentGreen or pal.accentRed
				local mCol = regimeColor(pal, cur.mLbl)
				rb.cells[1]:SetText(row.segLabel); rb.cells[1]:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1.0)
				rb.cells[2]:SetText(string.format("%.1f", cur.idx or 100)); rb.cells[2]:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1.0)
				rb.cells[3]:SetText(formatSignedNum(cur.pZ7)); rb.cells[3]:SetTextColor(shiftCol[1], shiftCol[2], shiftCol[3], 1.0)
				rb.cells[4]:SetText(formatInt(cur.lots or 0)); rb.cells[4]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
				rb.cells[5]:SetText(formatRate(cur.vel or 0)); rb.cells[5]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
				rb.cells[6]:SetText(formatRate(cur.act or 0)); rb.cells[6]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
				rb.cells[7]:SetText(tostring(cur.mLbl or "Balanced")); rb.cells[7]:SetTextColor(mCol[1], mCol[2], mCol[3], 1.0)
				rb:Show()
			elseif rb then
				rb:Hide()
			end
		end
	end

	local function renderDeck(sl, pal)
		pairBox:Hide(); cmpBox:Hide(); deckBox:Show()
		local pts = sl.points or {}
		local lotPts, velPts, actPts = {}, {}, {}
		for i, p in ipairs(pts) do
			lotPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = p.lots }
			velPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = p.vel }
			actPts[i] = { day = p.day, label = p.label, value = p.act, barColor = (p.mood >= 0 and pal.accentGreen or pal.accentRed) }
		end
		deckPrice:SetData({ { name = "Price Index", colorKey = "blue", points = pts } }, {
			title = "1. Price Index (+/- 1s Band)", summary = string.format("%.1f", sl.cur.idx or 100),
			preserveColor = true, preserveOrder = true, zones = sl.zones,
			band = { upper = sl.band.upper, lower = sl.band.lower, color = { pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3], 0.14 } },
			onHoverIndex = makeDeckHover(deckPrice),
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
		})
		deckLots:SetData({ { name = "Active Lots", colorKey = "orange", points = lotPts } }, {
			title = "2. Active Lots (Supply Band)", summary = formatInt(sl.cur.lots or 0),
			preserveColor = true, preserveOrder = true,
			band = { upper = sl.lotBand.upper, lower = sl.lotBand.lower, color = { pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.12 } },
			onHoverIndex = makeDeckHover(deckLots),
			formatY = formatInt,
		})
		deckVel:SetData({ { name = "Sales/hr", colorKey = "green", points = velPts } }, {
			title = "3. Sales Velocity (/hr)", summary = formatRate(sl.cur.vel or 0) .. "/h",
			preserveColor = true, preserveOrder = true,
			onHoverIndex = makeDeckHover(deckVel),
			formatY = formatRate,
		})
		deckAct:SetData(actPts, {
			title = "4. Listing Activity (/hr)", summary = formatRate(sl.cur.act or 0) .. "/h",
			onHoverIndex = makeDeckHover(deckAct),
			formatY = formatRate,
			formatTooltip = function(tip, pt)
				tip:AddLine(pt.label or "", pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3])
				tip:AddDoubleLine("Churn Activity:", formatRate(pt.value) .. "/h")
			end,
		})
	end

	local function renderInversion(sl, pal)
		pairBox:Show(); cmpBox:Hide(); deckBox:Hide()
		local pts = sl.points or {}
		local invPts, moodBars = {}, {}
		for i, p in ipairs(pts) do
			invPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = p.invSup or 100 }
			moodBars[i] = {
				day = p.day, label = p.label, value = p.mood or 0,
				barColor = (p.mood >= 0) and pal.accentGreen or pal.accentRed,
			}
		end
		pairTop:SetData({
			{ name = "Price Index", colorKey = "blue", points = pts },
			{ name = "Inverted Supply (200 - SupplyIdx)", colorKey = "purple", points = invPts },
		}, {
			title = sl.segLabel .. " Price vs Inverted Supply (Supply Squeeze Tracking)",
			summary = "Price Blue vs Inverted Supply Purple",
			preserveColor = true, preserveOrder = true,
			onHoverIndex = makePairHover(pairTop),
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
		})
		pairBot:SetData(moodBars, {
			title = "Market Mood Oscillator (-1.0 Buyer's Market  /  +1.0 Seller's Market)",
			summary = string.format("%s (%+.2f)", tostring(sl.cur.mLbl or "Balanced"), sl.cur.mood or 0),
			onHoverIndex = makePairHover(pairBot),
			formatY = function(v) return string.format("%+.2f", tonumber(v) or 0) end,
			formatTooltip = function(tip, pt)
				tip:AddLine(pt.label or "", pal.accentBlue[1], pal.accentBlue[2], pal.accentBlue[3])
				tip:AddDoubleLine("Mood Score:", string.format("%+.2f", tonumber(pt.value) or 0))
			end,
		})
	end

	function root:Refresh(force)
		local pal = getPal()
		paintControls()
		local sl = mod.GetSlice(state.segKey, state.zoomKey, state.econOverride)
		state.lastSlice = sl
		paintKpis(sl)
		if sl.isFallback then
			freshFs:SetText("Live Scan Fallback (Need Snapshot Companion for 30d)")
		else
			freshFs:SetText(string.format("%s | %d pts", formatAge(sl.latestTs or sl.updatedAt), #(sl.points or {})))
		end
		if state.lastW <= 0 then
			self:Layout(self.GetWidth and self:GetWidth() or 880, self.GetHeight and self:GetHeight() or 580)
		end
		if state.viewKey == "cycle" then
			renderCycle(sl, pal)
		elseif state.viewKey == "compare" then
			renderCompare(pal)
		elseif state.viewKey == "deck" then
			renderDeck(sl, pal)
		elseif state.viewKey == "inversion" then
			renderInversion(sl, pal)
		else
			renderStudio(sl, pal)
		end
	end

	function root:SelectView(viewKey)
		local valid = false
		for _, v in ipairs(mod.VIEWS) do if v.key == viewKey then valid = true; break end end
		if not valid then viewKey = "studio" end
		state.viewKey = viewKey
		db().realmMarketView = viewKey
		self:Refresh(true)
	end

	function root:SelectSegment(segKey)
		if not mod.SEG_LABELS[segKey] then segKey = "all" end
		state.segKey = segKey
		db().realmMarketSeg = segKey
		if state.cmpSegKey == segKey then
			state.cmpSegKey = (segKey == "all") and "consumables" or "all"
			db().realmMarketCompareSeg = state.cmpSegKey
		end
		self:Refresh(true)
	end

	function root:SelectZoom(zoomKey)
		local valid = false
		for _, z in ipairs(mod.ZOOMS) do if z.key == zoomKey then valid = true; break end end
		if not valid then zoomKey = "7d" end
		state.zoomKey = zoomKey
		db().realmMarketZoom = zoomKey
		self:Refresh(true)
	end

	function root:GetState()
		return {
			viewKey = state.viewKey,
			segKey = state.segKey,
			zoomKey = state.zoomKey,
			cmpSegKey = state.cmpSegKey,
		}
	end

	function root:ApplyTheme()
		if self:IsShown() then
			self:Refresh(true)
		else
			paintControls()
		end
	end

	local t = T()
	if t and t.RegisterWidget then
		t.RegisterWidget(root, function() root:ApplyTheme() end)
	end

	return root
end
