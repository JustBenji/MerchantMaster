local _, ns = ...

local RM = {}
ns.RealmMarketUI = RM

local H = {}

function H.T()
	return ns.Theme
end

function H.ChartMod()
	return ns.Analytics and ns.Analytics.Chart
end

function H.Model()
	return ns.RealmMarketModel
end

function H.getPal()
	local t = H.T()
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
		pillTrack = { 1.0, 1.0, 1.0, 0.08 },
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
	}
end

function H.resolveBlue(pal)
	local t = H.T()
	local custom = t and t.IsCustomSkin and t.IsCustomSkin()
	if custom and pal and pal.mode ~= "light" then
		return { 0.20, 0.74, 0.98, 1.00 }
	end
	return (pal and pal.accentBlue) or { 0.26, 0.62, 0.98, 1.00 }
end

function H.swatch(col)
	local cm = H.ChartMod()
	if cm and cm.TooltipSwatch then return cm.TooltipSwatch(col) end
	local r = math.floor(math.max(0, math.min(1, (col and col[1]) or 1)) * 255 + 0.5)
	local g = math.floor(math.max(0, math.min(1, (col and col[2]) or 1)) * 255 + 0.5)
	local b = math.floor(math.max(0, math.min(1, (col and col[3]) or 1)) * 255 + 0.5)
	return string.format("|TInterface\\Buttons\\WHITE8x8:8:8:0:0:8:8:0:8:0:8:%d:%d:%d|t ", r, g, b)
end

function H.addColorRow(tip, col, label, valText, valCol)
	local pal = H.getPal()
	local c = col or pal.textSecondary
	local vc = valCol or pal.text or { 1, 1, 1, 1 }
	tip:AddDoubleLine(H.swatch(c) .. tostring(label), tostring(valText), c[1], c[2], c[3], vc[1], vc[2], vc[3])
end

function H.formatInt(v)
	local n = math.floor((tonumber(v) or 0) + 0.5)
	local neg = n < 0
	if neg then n = -n end
	local s = tostring(n)
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return neg and ("-" .. out) or out
end

function H.formatRate(v)
	local n = tonumber(v) or 0
	if n >= 100 then return H.formatInt(n) end
	if n >= 10 then return string.format("%.1f", n) end
	if n > 0 then return string.format("%.2f", n) end
	return "0"
end

function H.formatSignedNum(v, fmt)
	return string.format(fmt or "%+.2f", tonumber(v) or 0)
end

function H.formatAge(ts)
	local t = tonumber(ts) or 0
	if t <= 0 then return "Unknown" end
	local now = (_G.time and _G.time()) or (os and os.time and os.time()) or t
	local diff = math.max(0, math.floor(now - t))
	if diff < 120 then return "Just now" end
	if diff < 3600 then return tostring(math.floor(diff / 60)) .. "m ago" end
	if diff < 86400 then return tostring(math.floor(diff / 3600)) .. "h ago" end
	return tostring(math.floor(diff / 86400)) .. "d ago"
end

function H.safeFont(fs, size, weight)
	if not fs then return end
	local t = H.T()
	if t and t.ApplyFont then
		pcall(t.ApplyFont, fs, size or 11, weight or "regular")
	elseif fs.SetFont then
		local path = (t and t.GetFontPath and t.GetFontPath(weight == "semibold")) or "Fonts\\FRIZQT__.TTF"
		pcall(fs.SetFont, fs, path, size or 11, "")
	end
end

function H.makeStudioCard(parent, fillKey, accentKey)
	local f = CreateFrame("Frame", nil, parent)
	local t = H.T()
	local pal = H.getPal()
	f._rmFillKey = fillKey or "cardBg"
	f._rmAccentKey = accentKey or "neutral"
	if t and t.NineApple then
		f._rmSurf = t.NineApple(f, "glass_r10", f._rmFillKey, "border", { noSpecular = true })
	else
		local bg = pal[f._rmFillKey] or pal.cardBg
		f._rmBgTex = f:CreateTexture(nil, "BACKGROUND", nil, 0)
		f._rmBgTex:SetAllPoints(f)
		f._rmBgTex:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.94)
	end
	local studioBg = f:CreateTexture(nil, "BACKGROUND", nil, 2)
	studioBg:SetPoint("TOPLEFT", 1, -1)
	studioBg:SetPoint("BOTTOMRIGHT", -1, 1)
	studioBg:Hide()
	f._rmStudioBg = studioBg

	local topEdge = f:CreateTexture(nil, "BORDER", nil, 3)
	topEdge:SetPoint("TOPLEFT", 1, -1)
	topEdge:SetPoint("TOPRIGHT", -1, -1)
	topEdge:SetHeight(2)
	topEdge:Hide()
	f._rmTopEdge = topEdge

	local edges = {}
	for _, side in ipairs({ "top", "bottom", "left", "right" }) do
		local e = f:CreateTexture(nil, "BORDER", nil, 2)
		if side == "top" then
			e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("TOPRIGHT", 0, 0); e:SetHeight(1)
		elseif side == "bottom" then
			e:SetPoint("BOTTOMLEFT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetHeight(1)
		elseif side == "left" then
			e:SetPoint("TOPLEFT", 0, 0); e:SetPoint("BOTTOMLEFT", 0, 0); e:SetWidth(1)
		else
			e:SetPoint("TOPRIGHT", 0, 0); e:SetPoint("BOTTOMRIGHT", 0, 0); e:SetWidth(1)
		end
		e:Hide()
		edges[#edges + 1] = e
	end
	f._rmEdges = edges
	return f
end

function H.paintStudioCard(card, pal, overrideAccent)
	if not card then return end
	if overrideAccent ~= nil then card._rmAccentKey = overrideAccent end
	local t = H.T()
	local isLight = pal and (pal.mode == "light")
	local custom = t and t.IsCustomSkin and t.IsCustomSkin()
	local fk = card._rmFillKey or "cardBg"
	if card._rmSurf and card._rmSurf.UpdateTheme then
		pcall(card._rmSurf.UpdateTheme, card._rmSurf, fk, "border")
	elseif card._rmBgTex then
		local bg = pal[fk] or pal.cardBg
		card._rmBgTex:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.94)
	end
	local ak = card._rmAccentKey or "neutral"
	local blueCol = H.resolveBlue(pal)
	local accentMap = {
		gold    = isLight and { 0.80, 0.48, 0.06, 0.85 } or (pal.gold or pal.headGold or { 0.96, 0.74, 0.22, 0.94 }),
		orange  = isLight and { 0.84, 0.40, 0.04, 0.85 } or pal.accentOrange,
		blue    = isLight and { 0.06, 0.48, 0.88, 0.85 } or blueCol,
		green   = isLight and { 0.08, 0.58, 0.28, 0.85 } or pal.accentGreen,
		red     = isLight and { 0.78, 0.16, 0.16, 0.85 } or pal.accentRed,
		purple  = isLight and { 0.56, 0.24, 0.82, 0.85 } or pal.accentPurple,
		neutral = isLight and { 0.18, 0.22, 0.28, 0.16 } or (pal.border or { 0.46, 0.56, 0.68, 0.48 }),
	}
	local ac = accentMap[ak] or accentMap.neutral
	if not isLight and card._rmStudioBg then
		local baseBg = pal[fk] or pal.cardBg or { 0.06, 0.09, 0.09, 1 }
		local bgA = (fk == "cardAltBg" or fk == "panelBg") and (custom and 0.92 or 0.80) or (custom and 0.88 or 0.74)
		card._rmStudioBg:SetColorTexture((baseBg[1] or 0.05) * 0.45, (baseBg[2] or 0.08) * 0.45, (baseBg[3] or 0.08) * 0.45, bgA)
		card._rmStudioBg:Show()
		card._rmTopEdge:SetColorTexture(ac[1], ac[2], ac[3], 0.94)
		card._rmTopEdge:Show()
		local edgeThick = (ak == "blue") and 2 or 1
		local edgeCol = (ak == "green") and (pal.border or ac) or ac
		local edgeA = (ak == "blue") and (custom and 0.74 or 0.54)
			or ((ak == "gold" or ak == "red") and (custom and 0.56 or 0.42) or (custom and 0.46 or 0.30))
		for idx, e in ipairs(card._rmEdges or {}) do
			if idx <= 2 then e:SetHeight(edgeThick) else e:SetWidth(edgeThick) end
			e:SetColorTexture(edgeCol[1], edgeCol[2], edgeCol[3], edgeA)
			e:Show()
		end
	elseif card._rmStudioBg then
		card._rmStudioBg:Hide()
		for _, e in ipairs(card._rmEdges or {}) do e:Hide() end
		if card._rmTopEdge then
			card._rmTopEdge:SetColorTexture(ac[1], ac[2], ac[3], (ak ~= "neutral") and 0.76 or 0.14)
			card._rmTopEdge:Show()
		end
	end
end

function H.makePillButton(parent, label, width, height)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width or 90, height or 22)
	local t = H.T()
	if t and t.NineApple then
		btn._pillSurf = t.NineApple(btn, "pill", "pillTrack", "border", { noSpecular = true })
	else
		local bg = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
		bg:SetAllPoints(btn)
		btn._bgTex = bg
	end

	local bdr = btn:CreateTexture(nil, "BORDER", nil, 2)
	bdr:SetPoint("BOTTOMLEFT", 6, 1)
	bdr:SetPoint("BOTTOMRIGHT", -6, 1)
	bdr:SetHeight(2)
	bdr:Hide()
	btn._accentBar = bdr

	local hl = btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(btn)
	hl:SetColorTexture(1, 1, 1, 0.08)

	local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("CENTER", 0, 0)
	fs:SetWordWrap(false)
	H.safeFont(fs, 11, "semibold")
	fs:SetText(label or "")
	btn.fs = fs
	if btn.SetFontString then btn:SetFontString(fs) end
	return btn
end

function H.stylePillButton(btn, active, accent)
	if not btn then return end
	local pal = H.getPal()
	local isLight = pal.mode == "light"
	local ac = accent or H.resolveBlue(pal)
	if btn._pillSurf then
		if active then
			if btn._pillSurf.SetFill then
				btn._pillSurf:SetFill(ac[1], ac[2], ac[3], isLight and 0.18 or 0.28)
			elseif btn._pillSurf.UpdateTheme then
				pcall(btn._pillSurf.UpdateTheme, btn._pillSurf, "glassHover", false)
			end
			if btn._pillSurf.SetStroke then
				btn._pillSurf:SetStroke(ac[1], ac[2], ac[3], 0.72)
			end
		else
			if btn._pillSurf.UpdateTheme then
				pcall(btn._pillSurf.UpdateTheme, btn._pillSurf, "pillTrack", "border")
			elseif btn._pillSurf.SetFill then
				local pt = pal.pillTrack or { 1, 1, 1, 0.08 }
				btn._pillSurf:SetFill(pt[1], pt[2], pt[3], pt[4] or 0.08)
			end
		end
	elseif btn._bgTex then
		if active then
			btn._bgTex:SetColorTexture(ac[1], ac[2], ac[3], isLight and 0.18 or 0.26)
		else
			local bg = pal.cardAltBg or pal.glassFill
			btn._bgTex:SetColorTexture(bg[1], bg[2], bg[3], isLight and 0.65 or 0.70)
		end
	end
	if active then
		btn._accentBar:SetColorTexture(ac[1], ac[2], ac[3], 0.95)
		btn._accentBar:Show()
		btn.fs:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1.0)
	else
		btn._accentBar:Hide()
		local sc = pal.textSecondary or pal.text
		btn.fs:SetTextColor(sc[1], sc[2], sc[3], sc[4] or 1.0)
	end
end

function H.moodColor(pal, moodNum, label)
	local n = tonumber(moodNum)
	if n ~= nil then
		if n <= -0.15 then return pal.accentGreen, "green" end
		if n >= 0.15 then return pal.accentRed, "red" end
		return H.resolveBlue(pal), "blue"
	end
	local s = tostring(label or ""):lower()
	if s:find("buyer") or s:find("cheap") or s:find("low") or s:find("quiet") then
		if s:find("buyer") or s:find("cheap") then return pal.accentGreen, "green" end
		return H.resolveBlue(pal), "blue"
	elseif s:find("seller") or s:find("elevated") or s:find("spike") or s:find("high") or s:find("busy") or s:find("active") then
		if s:find("seller") or s:find("spike") then return pal.accentRed, "red" end
		return pal.accentOrange, "orange"
	end
	return H.resolveBlue(pal), "blue"
end

function H.attachTooltip(frame, buildFn)
	if not frame then return end
	frame:EnableMouse(true)
	frame:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if not tip then return end
		tip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
		buildFn(tip)
		local t = H.T()
		if t and t.LiftTooltip then t.LiftTooltip(tip) end
		tip:Show()
	end)
	frame:SetScript("OnLeave", function()
		if _G.GameTooltip then _G.GameTooltip:Hide() end
	end)
end

function H.syncHoverPeers(peers, src, idx)
	for _, peer in ipairs(peers) do
		if peer and peer ~= src and peer.SetHoverIndex then
			peer:SetHoverIndex(idx)
		end
	end
end

function RM.Create(parent, ctx)
	local db = function() return _G.MerchantMasterDB or {} end
	local mod = H.Model()
	local chartApi = H.ChartMod()

	local root = CreateFrame("Frame", nil, parent)
	root:SetAllPoints(parent)
	root:Hide()

	local studioCanvasBg = root:CreateTexture(nil, "BACKGROUND", nil, -3)
	studioCanvasBg:SetAllPoints(root)
	studioCanvasBg:Hide()
	root._studioCanvasBg = studioCanvasBg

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
	local viewBar = H.makeStudioCard(root, "panelBg", "gold")
	viewBar:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	viewBar:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, 0)
	viewBar:SetHeight(32)

	local viewBtns = {}
	local vx = 8
	for _, vDef in ipairs(mod.VIEWS) do
		local bw = (vDef.key == "cycle") and 106 or (vDef.key == "inversion" and 90 or 82)
		local b = H.makePillButton(viewBar, vDef.label, bw, 22)
		b:SetPoint("LEFT", viewBar, "LEFT", vx, 0)
		vx = vx + bw + 4
		b._key = vDef.key
		b:SetScript("OnClick", function() root:SelectView(vDef.key) end)
		viewBtns[vDef.key] = b
	end

	local freshBtn = CreateFrame("Button", nil, viewBar)
	freshBtn:SetSize(156, 22)
	freshBtn:SetPoint("RIGHT", viewBar, "RIGHT", -8, 0)
	local freshFs = freshBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	freshFs:SetAllPoints(freshBtn)
	freshFs:SetJustifyH("RIGHT")
	freshFs:SetWordWrap(false)
	H.safeFont(freshFs, 10, "regular")
	H.attachTooltip(freshBtn, function(tip)
		local sl = state.lastSlice
		local pal = H.getPal()
		tip:AddLine("Realm Market Data Source", pal.gold[1], pal.gold[2], pal.gold[3])
		if sl and sl.isFallback then
			H.addColorRow(tip, pal.accentOrange, "Source:", "Local AH Scan (1 point)")
			tip:AddLine("Install/sync MerchantMasterSync to unlock 30-day hourly history, Buy/Sell bands, and FIFO flow.", 0.72, 0.76, 0.84, true)
		else
			H.addColorRow(tip, pal.accentGreen, "Source:", "MerchantMasterSync Snapshot")
			H.addColorRow(tip, H.resolveBlue(pal), "Latest Update:", H.formatAge(sl and (sl.latestTs or sl.updatedAt) or 0))
			H.addColorRow(tip, pal.textSecondary, "Points Shown:", tostring(sl and #(sl.points or {}) or 0))
		end
	end)

	local zoomBtns = {}
	local rightAnchor = freshBtn
	for idx = #mod.ZOOMS, 1, -1 do
		local zDef = mod.ZOOMS[idx]
		local b = H.makePillButton(viewBar, zDef.label, 40, 22)
		b:SetPoint("RIGHT", rightAnchor, "LEFT", idx == #mod.ZOOMS and -8 or -4, 0)
		b._key = zDef.key
		b:SetScript("OnClick", function() root:SelectZoom(zDef.key) end)
		zoomBtns[zDef.key] = b
		rightAnchor = b
	end

	-- Row 2: 7 Segment Pills + View-3 comparison toggle
	local segBar = H.makeStudioCard(root, "cardBg", "gold")
	segBar:SetPoint("TOPLEFT", viewBar, "BOTTOMLEFT", 0, -4)
	segBar:SetPoint("TOPRIGHT", viewBar, "BOTTOMRIGHT", 0, -4)
	segBar:SetHeight(30)

	local segBtns = {}
	local sx = 8
	for _, sDef in ipairs(mod.SEGMENTS) do
		local bw = math.max(64, #sDef.label * 7 + 16)
		local b = H.makePillButton(segBar, sDef.label, bw, 20)
		b:SetPoint("LEFT", segBar, "LEFT", sx, 0)
		sx = sx + bw + 4
		b._key = sDef.key
		b:SetScript("OnClick", function() root:SelectSegment(sDef.key) end)
		segBtns[sDef.key] = b
	end

	local vsBtn = H.makePillButton(segBar, "vs Consumables", 128, 20)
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
	local kpiAccents = { "blue", "orange", "green", "neutral" }
	for i = 1, 4 do
		local c = H.makeStudioCard(kpiRow, "cardBg", kpiAccents[i])
		local titleFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		titleFs:SetPoint("TOPLEFT", 12, -7)
		titleFs:SetPoint("TOPRIGHT", -10, -7)
		titleFs:SetJustifyH("LEFT")
		H.safeFont(titleFs, 10, "semibold")
		titleFs:SetText(kpiTitles[i])

		local valFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		valFs:SetPoint("TOPLEFT", 12, -20)
		valFs:SetPoint("TOPRIGHT", -10, -20)
		valFs:SetJustifyH("LEFT")
		H.safeFont(valFs, 15, "semibold")

		local subFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		subFs:SetPoint("TOPLEFT", 12, -38)
		subFs:SetPoint("TOPRIGHT", -10, -38)
		subFs:SetJustifyH("LEFT")
		H.safeFont(subFs, 10, "regular")

		c.titleFs, c.valFs, c.subFs = titleFs, valFs, subFs
		kpis[i] = c
	end

	H.attachTooltip(kpis[1], function(tip)
		local sl = state.lastSlice
		local cur = sl and sl.cur or {}
		local pal = H.getPal()
		local pCol = select(1, H.moodColor(pal, nil, cur.pReg))
		tip:AddLine("Price Index (Geometric Mean, 30d = 100)", pal.gold[1], pal.gold[2], pal.gold[3])
		H.addColorRow(tip, H.resolveBlue(pal), "Current Index:", string.format("%.1f (%s)", cur.idx or 100, tostring(cur.pReg or "Normal")), pCol)
		H.addColorRow(tip, pal.textSecondary, "vs 7d Median:", string.format("%+.2f z-score", cur.pZ7 or 0))
		H.addColorRow(tip, pal.accentOrange, "vs Same Hour (HH:00):", string.format("%+.2f z-score", cur.pZH or 0))
		H.addColorRow(tip, pal.accentGreen, "Buy Dot:", "Index < -1s AND Lots > +1s", pal.accentGreen)
		H.addColorRow(tip, pal.accentRed, "Sell Dot:", "Index > +1s AND Lots < -1s", pal.accentRed)
	end)
	H.attachTooltip(kpis[2], function(tip)
		local sl = state.lastSlice
		local cur = sl and sl.cur or {}
		local pal = H.getPal()
		tip:AddLine("Active Lots (Listed AH Units)", pal.gold[1], pal.gold[2], pal.gold[3])
		H.addColorRow(tip, pal.accentOrange, "Current Lots:", H.formatInt(cur.lots or 0))
		H.addColorRow(tip, pal.textSecondary, "Regime / vs 7d:", string.format("%s (%+.2f)", tostring(cur.sReg or "Normal"), cur.sZ7 or 0))
		H.addColorRow(tip, H.resolveBlue(pal), "vs Same Hour:", string.format("%+.2f", cur.sZH or 0))
		tip:AddLine("Note: Reflects listed AH supply units, not direct online player count.", 0.72, 0.76, 0.84, true)
	end)
	H.attachTooltip(kpis[3], function(tip)
		local sl = state.lastSlice
		local cur = sl and sl.cur or {}
		local pal = H.getPal()
		tip:AddLine("Sales Velocity (FIFO Price-Ceiling Flow)", pal.gold[1], pal.gold[2], pal.gold[3])
		H.addColorRow(tip, pal.accentGreen, "Units Sold / Hr:", H.formatRate(cur.vel or 0))
		H.addColorRow(tip, H.resolveBlue(pal), "Active Movers:", H.formatInt(cur.mov or 0))
		H.addColorRow(tip, pal.accentOrange, "Velocity vs 7d:", string.format("%s (%+.2f)", tostring(cur.vReg or "Normal"), cur.vZH or 0))
		tip:AddLine("Matches partial stack shrinks and cheapest-ceiling lot disappearances between AH scans.", 0.72, 0.76, 0.84, true)
	end)
	H.attachTooltip(kpis[4], function(tip)
		local sl = state.lastSlice
		local cur = sl and sl.cur or {}
		local pal = H.getPal()
		local mCol = select(1, H.moodColor(pal, cur.mood, cur.mLbl))
		tip:AddLine("Market Mood & Churn Activity", pal.gold[1], pal.gold[2], pal.gold[3])
		H.addColorRow(tip, mCol, "Mood Score:", string.format("%s (%+.2f)", tostring(cur.mLbl or "Balanced"), cur.mood or 0), mCol)
		H.addColorRow(tip, H.resolveBlue(pal), "Churn Activity / Hr:", H.formatRate(cur.act or 0))
		H.addColorRow(tip, pal.accentOrange, "Activity Regime:", tostring(cur.aReg or "Normal"))
		H.addColorRow(tip, pal.accentGreen, "Negative (< -0.15):", "Buyer's Market (Cheap + High Supply)")
		H.addColorRow(tip, pal.accentRed, "Positive (> +0.15):", "Seller's Market (Pricey + Thin Supply)")
	end)

	-- Row 4: Body Canvas
	local body = CreateFrame("Frame", nil, root)
	body:SetPoint("TOPLEFT", kpiRow, "BOTTOMLEFT", 0, -6)
	body:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)

	local pairBox = CreateFrame("Frame", nil, body)
	pairBox:SetAllPoints(body)
	local pairTop = chartApi.CreateLineChart(pairBox, 700, 260, { title = "Realm Price Index", studioAccent = true })
	local pairBot = chartApi.CreateBarChart(pairBox, 700, 170, { title = "Activity & Sold Velocity", studioAccent = "gold" })

	local cmpBox = CreateFrame("Frame", nil, body)
	cmpBox:SetAllPoints(body)
	cmpBox:Hide()
	local cmpLine = chartApi.CreateLineChart(cmpBox, 700, 220, { title = "Segment Comparison (Indexed to 100 at Window Start)", studioAccent = true })
	local cmpTable = H.makeStudioCard(cmpBox, "cardBg", "gold")

	local cmpHdr = cmpTable:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cmpHdr:SetPoint("TOPLEFT", 12, -8)
	H.safeFont(cmpHdr, 10, "semibold")
	cmpHdr:SetText("SEGMENT PULSE (CLICK ANY ROW TO FILTER)")

	local cmpCols = {
		{ title = "Segment", w = 136, align = "LEFT" },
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
		H.safeFont(hfs, 10, "semibold")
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
		local rSw = rb:CreateTexture(nil, "ARTWORK", nil, 1)
		rSw:SetSize(8, 8)
		rb._swatchTex = rSw
		local rHl = rb:CreateTexture(nil, "HIGHLIGHT")
		rHl:SetAllPoints(rb)
		rHl:SetColorTexture(1, 1, 1, 0.07)
		rb.cells = {}
		for ci, col in ipairs(cmpCols) do
			local fs = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			H.safeFont(fs, 11, ci == 1 and "semibold" or "regular")
			fs:SetJustifyH(col.align)
			fs:SetWordWrap(false)
			rb.cells[ci] = fs
		end
		rb:SetScript("OnClick", function(self)
			if self._segKey then root:SelectSegment(self._segKey) end
		end)
		H.attachTooltip(rb, function(tip)
			local row = rb._rowData
			if not row then return end
			local pal = H.getPal()
			local cur = row.cur or {}
			local rc = rb._rowColor or H.resolveBlue(pal)
			local mc = select(1, H.moodColor(pal, cur.mood, cur.mLbl))
			tip:AddLine(H.swatch(rc) .. tostring(row.segLabel or "Segment"), rc[1], rc[2], rc[3])
			H.addColorRow(tip, H.resolveBlue(pal), "Price Index:", string.format("%.1f (%s)", cur.idx or 100, tostring(cur.pReg or "Normal")))
			H.addColorRow(tip, (cur.pZ7 or 0) >= 0 and pal.accentGreen or pal.accentRed, "7d Shift:", H.formatSignedNum(cur.pZ7))
			H.addColorRow(tip, pal.accentOrange, "Active Lots:", H.formatInt(cur.lots or 0))
			H.addColorRow(tip, pal.accentGreen, "Sales Vel / Churn:", string.format("%s/h  |  %s/h", H.formatRate(cur.vel or 0), H.formatRate(cur.act or 0)))
			H.addColorRow(tip, mc, "Market Mood:", string.format("%s (%s)", tostring(cur.mLbl or "Balanced"), H.formatSignedNum(cur.mood)), mc)
		end)
		cmpRows[ri] = rb
	end

	local deckBox = CreateFrame("Frame", nil, body)
	deckBox:SetAllPoints(body)
	deckBox:Hide()
	local deckPrice = chartApi.CreateLineChart(deckBox, 360, 200, { title = "1. Price Index (+/- 1s Band)", studioAccent = true })
	local deckLots = chartApi.CreateLineChart(deckBox, 360, 200, { title = "2. Active Lots (Supply Band)", studioAccent = "gold" })
	local deckVel = chartApi.CreateLineChart(deckBox, 360, 200, { title = "3. Sales Velocity (/hr)", studioAccent = "gold" })
	local deckAct = chartApi.CreateBarChart(deckBox, 360, 200, { title = "4. Listing Churn Activity (/hr)", studioAccent = "gold" })
	local deckList = { deckPrice, deckLots, deckVel, deckAct }

	local function makeDeckHover(src)
		return function(idx)
			if state.syncing then return end
			state.syncing = true
			H.syncHoverPeers(deckList, src, idx)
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
		local pal = H.getPal()
		local t = H.T()
		local isLight = pal.mode == "light"
		local custom = t and t.IsCustomSkin and t.IsCustomSkin()
		if custom and not isLight then
			studioCanvasBg:SetColorTexture(0.006, 0.010, 0.016, 0.64)
			studioCanvasBg:Show()
		else
			studioCanvasBg:Hide()
		end
		H.paintStudioCard(viewBar, pal, "gold")
		H.paintStudioCard(segBar, pal, "gold")
		H.paintStudioCard(cmpTable, pal, "gold")
		local blueCol = H.resolveBlue(pal)
		for k, b in pairs(viewBtns) do
			H.stylePillButton(b, k == state.viewKey, blueCol)
		end
		for k, b in pairs(zoomBtns) do
			H.stylePillButton(b, k == state.zoomKey, pal.gold or pal.accentOrange)
		end
		for k, b in pairs(segBtns) do
			H.stylePillButton(b, k == state.segKey, pal.accentGreen)
		end
		vsBtn:SetShown(state.viewKey == "compare")
		if vsBtn:IsShown() then
			vsBtn.fs:SetText("vs " .. (mod.SEG_LABELS[state.cmpSegKey] or "Consumables"))
			H.stylePillButton(vsBtn, true, pal.accentPurple or pal.accentOrange)
		end
		freshFs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1.0)
	end

	local function paintKpis(sl)
		local pal = H.getPal()
		local cur = sl and sl.cur or {}
		local pCol = select(1, H.moodColor(pal, nil, cur.pReg))
		local sCol = select(1, H.moodColor(pal, nil, cur.sReg))
		local vCol = select(1, H.moodColor(pal, nil, cur.vReg))
		local mCol, mAccent = H.moodColor(pal, cur.mood, cur.mLbl)
		local cardAccents = { "blue", "orange", "green", mAccent }
		for i = 1, 4 do
			H.paintStudioCard(kpis[i], pal, cardAccents[i])
			kpis[i].titleFs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1.0)
			kpis[i].subFs:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
		end
		kpis[1].valFs:SetText(string.format("%.1f", cur.idx or 100))
		kpis[1].valFs:SetTextColor(pCol[1], pCol[2], pCol[3], 1.0)
		kpis[1].subFs:SetText(string.format("%s (%s vs 7d)", tostring(cur.pReg or "Normal"), H.formatSignedNum(cur.pZ7)))

		kpis[2].valFs:SetText(H.formatInt(cur.lots or 0))
		kpis[2].valFs:SetTextColor(sCol[1], sCol[2], sCol[3], 1.0)
		kpis[2].subFs:SetText(string.format("%s (%s vs 7d)", tostring(cur.sReg or "Normal"), H.formatSignedNum(cur.sZ7)))

		kpis[3].valFs:SetText(H.formatRate(cur.vel or 0) .. "/h")
		kpis[3].valFs:SetTextColor(vCol[1], vCol[2], vCol[3], 1.0)
		kpis[3].subFs:SetText(string.format("%s | %d movers", tostring(cur.vReg or "Normal"), cur.mov or 0))

		kpis[4].valFs:SetText(tostring(cur.mLbl or "Balanced"))
		kpis[4].valFs:SetTextColor(mCol[1], mCol[2], mCol[3], 1.0)
		kpis[4].subFs:SetText(string.format("Act %s/h | %s", H.formatRate(cur.act or 0), H.formatSignedNum(cur.mood)))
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
			rb._swatchTex:ClearAllPoints()
			rb._swatchTex:SetPoint("LEFT", rb, "LEFT", 6, 0)
			for ci = 1, #cmpCols do
				rb.cells[ci]:ClearAllPoints()
				if ci == 1 then
					rb.cells[ci]:SetPoint("LEFT", rb._swatchTex, "RIGHT", 6, 0)
					rb.cells[ci]:SetWidth(math.max(60, colX[ci].w - 14))
				else
					rb.cells[ci]:SetPoint("LEFT", rb, "LEFT", colX[ci].x - 6, 0)
					rb.cells[ci]:SetWidth(colX[ci].w)
				end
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
		local blueCol = H.resolveBlue(pal)
		local bandCol = { blueCol[1], blueCol[2], blueCol[3], 0.16 }
		local buyGreen = { 0.14, 0.84, 0.46, 1.0 }
		local sellRed = { 0.96, 0.30, 0.28, 1.0 }
		pairTop:SetData({
			{ name = sl.segLabel .. " Price Index", colorKey = "blue", points = pts },
		}, {
			title = sl.segLabel .. " Price Index (+/- 1s Band & Supply Step)",
			summary = string.format("Idx %.1f | %s", sl.cur.idx or 100, tostring(sl.cur.mLbl or "Balanced")),
			preserveColor = true,
			preserveOrder = true,
			band = { upper = sl.band.upper, lower = sl.band.lower, color = bandCol },
			stepSeries = { name = "Supply Index", points = normLots, color = { pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.82 } },
			zones = sl.zones,
			legend = {
				{ color = blueCol, label = "Price Index", shape = "line" },
				{ color = bandCol, label = "Normal Band (+/-1s)", shape = "band" },
				{ color = pal.accentOrange, label = "Supply Step", shape = "step" },
				{ color = buyGreen, label = "Buy Window", shape = "dot" },
				{ color = sellRed, label = "Sell Peak", shape = "dot" },
			},
			onHoverIndex = makePairHover(pairTop),
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
			formatTooltip = function(tip, _, idx)
				local pt = pts[idx]
				if not pt then return end
				tip:AddLine(pt.label or "", blueCol[1], blueCol[2], blueCol[3])
				H.addColorRow(tip, blueCol, "Price Index:", string.format("%.1f", pt.idx))
				H.addColorRow(tip, { blueCol[1], blueCol[2], blueCol[3], 0.85 }, "Normal Band (+/-1s):", string.format("%.1f .. %.1f", pt.bLo, pt.bHi))
				H.addColorRow(tip, pal.accentOrange, "Active Lots (Supply):", H.formatInt(pt.lots))
				H.addColorRow(tip, pal.accentGreen, "Sales Velocity:", H.formatRate(pt.vel) .. "/h")
				H.addColorRow(tip, pal.textSecondary, "Churn Activity:", H.formatRate(pt.act) .. "/h")
				if pt.zone == "buy" then
					tip:AddLine(H.swatch(buyGreen) .. "BUY WINDOW (Low price + High supply)", buyGreen[1], buyGreen[2], buyGreen[3])
				elseif pt.zone == "sell" then
					tip:AddLine(H.swatch(sellRed) .. "SELL PEAK (High price + Thin supply)", sellRed[1], sellRed[2], sellRed[3])
				end
			end,
		})
		local barPts = {}
		for i, p in ipairs(pts) do
			local barCol = select(1, H.moodColor(pal, p.mood))
			barPts[i] = {
				day = p.day, label = p.label, value = p.act, vel = p.vel,
				newQ = p.newQ, sold = p.sold, canc = p.canc, exp = p.exp, mood = p.mood,
				barColor = { barCol[1], barCol[2], barCol[3], 0.90 },
			}
		end
		pairBot:SetData(barPts, {
			title = sl.segLabel .. " Churn Activity & Listing Flow (Per Hour)",
			summary = string.format("Act %s/h | Vel %s/h", H.formatRate(sl.cur.act or 0), H.formatRate(sl.cur.vel or 0)),
			legend = {
				{ color = pal.accentGreen, label = "Buyer's Market", shape = "bar" },
				{ color = blueCol, label = "Balanced", shape = "bar" },
				{ color = pal.accentRed, label = "Seller's Market", shape = "bar" },
			},
			onHoverIndex = makePairHover(pairBot),
			formatY = H.formatRate,
			formatTooltip = function(tip, pt)
				local mv = tonumber(pt.mood) or 0
				local mc = select(1, H.moodColor(pal, mv))
				local mTxt = (mv <= -0.15) and "Buyer's Market" or ((mv >= 0.15) and "Seller's Market" or "Balanced")
				tip:AddLine(pt.label or "", blueCol[1], blueCol[2], blueCol[3])
				H.addColorRow(tip, mc, "Total Activity (" .. mTxt .. "):", H.formatRate(pt.value) .. "/h", mc)
				H.addColorRow(tip, pal.accentGreen, "Sold (FIFO Est.):", H.formatInt(tonumber(pt.sold) or 0))
				H.addColorRow(tip, blueCol, "New Listings:", H.formatInt(tonumber(pt.newQ) or 0))
				H.addColorRow(tip, pal.accentOrange, "Cancelled:", H.formatInt(tonumber(pt.canc) or 0))
				H.addColorRow(tip, pal.accentRed, "Expired:", H.formatInt(tonumber(pt.exp) or 0))
			end,
		})
	end

	local function renderCycle(sl, pal)
		pairBox:Show(); cmpBox:Hide(); deckBox:Hide()
		local profile = mod.GetHourlyCycleProfile(state.segKey, state.econOverride)
		local blueCol = H.resolveBlue(pal)
		pairTop:SetData({
			{ name = "Avg Price Index by Hour", colorKey = "blue", points = profile },
		}, {
			title = sl.segLabel .. " 24h Intraday Rhythm (00:00 - 23:00 Folded History)",
			summary = "Find cheapest & peak hours directly from data",
			preserveColor = true,
			preserveOrder = true,
			legend = {
				{ color = blueCol, label = "Avg Price Index by Hour", shape = "line" },
			},
			onHoverIndex = makePairHover(pairTop),
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
			formatTooltip = function(tip, _, idx)
				local pt = profile[idx]
				if not pt then return end
				tip:AddLine("Hour " .. (pt.label or "") .. string.format(" (%d samples)", pt.count or 0), blueCol[1], blueCol[2], blueCol[3])
				H.addColorRow(tip, blueCol, "Avg Price Index:", string.format("%.1f", pt.idx))
				H.addColorRow(tip, pal.accentOrange, "Avg Active Lots:", H.formatInt(pt.lots))
				H.addColorRow(tip, pal.accentGreen, "Avg Sold / Hr:", H.formatRate(pt.vel))
			end,
		})
		local flowBars = {}
		for i, pt in ipairs(profile) do
			local expiryShare = (pt.canc + pt.exp) > pt.sold
			flowBars[i] = {
				day = pt.day, label = pt.label, value = pt.newQ + pt.sold + pt.canc + pt.exp,
				newQ = pt.newQ, sold = pt.sold, canc = pt.canc, exp = pt.exp, expiryShare = expiryShare,
				barColor = expiryShare and pal.accentOrange or pal.accentGreen,
			}
		end
		pairBot:SetData(flowBars, {
			title = "24h Listing Flow by Hour",
			summary = "Hover hour for New / Sold / Cancelled / Expired",
			legend = {
				{ color = pal.accentGreen, label = "Demand-Led (Sold >= Canc+Exp)", shape = "bar" },
				{ color = pal.accentOrange, label = "Expiry/Cancel-Led", shape = "bar" },
			},
			onHoverIndex = makePairHover(pairBot),
			formatY = H.formatRate,
			formatTooltip = function(tip, pt)
				local fc = pt.expiryShare and pal.accentOrange or pal.accentGreen
				tip:AddLine("Hour " .. (pt.label or ""), blueCol[1], blueCol[2], blueCol[3])
				H.addColorRow(tip, fc, "Dominant Flow:", pt.expiryShare and "Expiry / Cancel-Led" or "Demand-Led", fc)
				H.addColorRow(tip, blueCol, "New Listings / h:", H.formatRate(pt.newQ))
				H.addColorRow(tip, pal.accentGreen, "Sold (FIFO) / h:", H.formatRate(pt.sold))
				H.addColorRow(tip, pal.accentOrange, "Cancelled / h:", H.formatRate(pt.canc))
				H.addColorRow(tip, pal.accentRed, "Expired / h:", H.formatRate(pt.exp))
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
		local blueCol = H.resolveBlue(pal)
		local series, legendItems = {}, {}
		if primary then
			series[#series + 1] = { name = primary.segLabel, colorKey = "green", points = primary.normPoints }
			legendItems[#legendItems + 1] = { color = pal.accentGreen, label = primary.segLabel .. " (Selected)", shape = "line" }
		end
		if peer and peer ~= primary then
			series[#series + 1] = { name = peer.segLabel, colorKey = "orange", points = peer.normPoints }
			legendItems[#legendItems + 1] = { color = pal.accentOrange, label = peer.segLabel .. " (vs)", shape = "line" }
		end
		if realmAll and realmAll ~= primary and realmAll ~= peer then
			series[#series + 1] = { name = "All Realm", colorKey = "blue", points = realmAll.normPoints }
			legendItems[#legendItems + 1] = { color = blueCol, label = "All Realm (Baseline)", shape = "line" }
		end
		cmpLine:SetData(series, {
			title = string.format("Relative Performance (%s vs %s, Window Start = 100)", primary and primary.segLabel or "Realm", peer and peer.segLabel or "All"),
			preserveColor = true,
			preserveOrder = true,
			legend = legendItems,
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
			formatTooltip = function(tip, pointKey, _, maps, lastSeries, refPt)
				tip:AddLine(tostring((refPt and (refPt.label or refPt.day)) or ""), blueCol[1], blueCol[2], blueCol[3])
				for s, ser in ipairs(lastSeries or {}) do
					local found = maps and maps[s] and maps[s][pointKey]
					if found then
						local sc = ser.color or blueCol
						H.addColorRow(tip, sc, ser.name or "Segment", string.format("%.1f (Raw %.1f)", tonumber(found.value) or 100, tonumber(found.rawIdx) or 100))
					end
				end
			end,
		})
		for _, hfs in ipairs(cmpHdrCells) do
			hfs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1.0)
		end
		cmpHdr:SetTextColor(pal.gold and pal.gold[1] or pal.text[1], pal.gold and pal.gold[2] or pal.text[2], pal.gold and pal.gold[3] or pal.text[3], 1.0)
		for ri = 1, 7 do
			local rb = cmpRows[ri]
			local row = rows[ri]
			if rb and row then
				rb._segKey = row.segKey
				rb._rowData = row
				local isSel = (row.segKey == state.segKey)
				local isPeer = (peer and row.segKey == peer.segKey)
				local isBase = (row.segKey == "all" and not isSel and not isPeer)
				local swCol = isSel and pal.accentGreen or (isPeer and pal.accentOrange or (isBase and blueCol or pal.textMuted))
				rb._rowColor = swCol
				rb._swatchTex:SetColorTexture(swCol[1], swCol[2], swCol[3], 1.0)
				local cur = row.cur
				rb._bgTex:SetColorTexture(
					isSel and pal.accentGreen[1] or pal.cardAltBg[1],
					isSel and pal.accentGreen[2] or pal.cardAltBg[2],
					isSel and pal.accentGreen[3] or pal.cardAltBg[3],
					isSel and 0.16 or ((ri % 2 == 0) and 0.35 or 0.14)
				)
				local shiftCol = (cur.pZ7 or 0) >= 0 and pal.accentGreen or pal.accentRed
				local mCol = select(1, H.moodColor(pal, cur.mood, cur.mLbl))
				rb.cells[1]:SetText(row.segLabel); rb.cells[1]:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1.0)
				rb.cells[2]:SetText(string.format("%.1f", cur.idx or 100)); rb.cells[2]:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1.0)
				rb.cells[3]:SetText(H.formatSignedNum(cur.pZ7)); rb.cells[3]:SetTextColor(shiftCol[1], shiftCol[2], shiftCol[3], 1.0)
				rb.cells[4]:SetText(H.formatInt(cur.lots or 0)); rb.cells[4]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
				rb.cells[5]:SetText(H.formatRate(cur.vel or 0)); rb.cells[5]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
				rb.cells[6]:SetText(H.formatRate(cur.act or 0)); rb.cells[6]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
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
		local blueCol = H.resolveBlue(pal)
		local buyGreen = { 0.14, 0.84, 0.46, 1.0 }
		local sellRed = { 0.96, 0.30, 0.28, 1.0 }
		local lotPts, velPts, actPts = {}, {}, {}
		for i, p in ipairs(pts) do
			local barCol = select(1, H.moodColor(pal, p.mood))
			lotPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = p.lots }
			velPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = p.vel }
			actPts[i] = {
				day = p.day, label = p.label, value = p.act, mood = p.mood,
				sold = p.sold, newQ = p.newQ, canc = p.canc, exp = p.exp,
				barColor = { barCol[1], barCol[2], barCol[3], 0.90 },
			}
		end
		deckPrice:SetData({ { name = "Price Index", colorKey = "blue", points = pts } }, {
			title = "1. Price Index (+/- 1s Band)", summary = string.format("%.1f", sl.cur.idx or 100),
			preserveColor = true, preserveOrder = true, zones = sl.zones,
			band = { upper = sl.band.upper, lower = sl.band.lower, color = { blueCol[1], blueCol[2], blueCol[3], 0.14 } },
			legend = {
				{ color = blueCol, label = "Price", shape = "line" },
				{ color = { blueCol[1], blueCol[2], blueCol[3], 0.35 }, label = "+/-1s", shape = "band" },
				{ color = buyGreen, label = "Buy", shape = "dot" },
				{ color = sellRed, label = "Sell", shape = "dot" },
			},
			onHoverIndex = makeDeckHover(deckPrice),
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
			formatTooltip = function(tip, _, idx)
				local pt = pts[idx]
				if not pt then return end
				tip:AddLine(pt.label or "", blueCol[1], blueCol[2], blueCol[3])
				H.addColorRow(tip, blueCol, "Price Index:", string.format("%.1f (%.1f..%.1f)", pt.idx, pt.bLo, pt.bHi))
				if pt.zone == "buy" then H.addColorRow(tip, buyGreen, "Signal:", "Buy Window", buyGreen)
				elseif pt.zone == "sell" then H.addColorRow(tip, sellRed, "Signal:", "Sell Peak", sellRed) end
			end,
		})
		deckLots:SetData({ { name = "Active Lots", colorKey = "orange", points = lotPts } }, {
			title = "2. Active Lots (Supply Band)", summary = H.formatInt(sl.cur.lots or 0),
			preserveColor = true, preserveOrder = true,
			band = { upper = sl.lotBand.upper, lower = sl.lotBand.lower, color = { pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.12 } },
			legend = {
				{ color = pal.accentOrange, label = "Active Lots", shape = "line" },
				{ color = { pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3], 0.35 }, label = "+/-1s Supply", shape = "band" },
			},
			onHoverIndex = makeDeckHover(deckLots),
			formatY = H.formatInt,
			formatTooltip = function(tip, _, idx)
				local pt = pts[idx]
				if not pt then return end
				tip:AddLine(pt.label or "", pal.accentOrange[1], pal.accentOrange[2], pal.accentOrange[3])
				H.addColorRow(tip, pal.accentOrange, "Active Lots:", string.format("%s (%s..%s)", H.formatInt(pt.lots), H.formatInt(pt.lLo), H.formatInt(pt.lHi)))
			end,
		})
		deckVel:SetData({ { name = "Sales/hr", colorKey = "green", points = velPts } }, {
			title = "3. Sales Velocity (/hr)", summary = H.formatRate(sl.cur.vel or 0) .. "/h",
			preserveColor = true, preserveOrder = true,
			legend = {
				{ color = pal.accentGreen, label = "Sales Velocity (/hr)", shape = "line" },
			},
			onHoverIndex = makeDeckHover(deckVel),
			formatY = H.formatRate,
			formatTooltip = function(tip, _, idx)
				local pt = pts[idx]
				if not pt then return end
				tip:AddLine(pt.label or "", pal.accentGreen[1], pal.accentGreen[2], pal.accentGreen[3])
				H.addColorRow(tip, pal.accentGreen, "Sales Velocity:", H.formatRate(pt.vel) .. "/h")
				H.addColorRow(tip, blueCol, "Active Movers:", H.formatInt(pt.mov))
			end,
		})
		deckAct:SetData(actPts, {
			title = "4. Listing Activity (/hr)", summary = H.formatRate(sl.cur.act or 0) .. "/h",
			legend = {
				{ color = pal.accentGreen, label = "Buyer's", shape = "bar" },
				{ color = blueCol, label = "Balanced", shape = "bar" },
				{ color = pal.accentRed, label = "Seller's", shape = "bar" },
			},
			onHoverIndex = makeDeckHover(deckAct),
			formatY = H.formatRate,
			formatTooltip = function(tip, pt)
				local mv = tonumber(pt.mood) or 0
				local mc = select(1, H.moodColor(pal, mv))
				tip:AddLine(pt.label or "", blueCol[1], blueCol[2], blueCol[3])
				H.addColorRow(tip, mc, "Churn Activity:", H.formatRate(pt.value) .. "/h", mc)
				H.addColorRow(tip, pal.accentGreen, "Sold:", H.formatInt(tonumber(pt.sold) or 0))
				H.addColorRow(tip, blueCol, "New:", H.formatInt(tonumber(pt.newQ) or 0))
				H.addColorRow(tip, pal.accentOrange, "Cancelled / Exp:", string.format("%s / %s", H.formatInt(tonumber(pt.canc) or 0), H.formatInt(tonumber(pt.exp) or 0)))
			end,
		})
	end

	local function renderInversion(sl, pal)
		pairBox:Show(); cmpBox:Hide(); deckBox:Hide()
		local pts = sl.points or {}
		local blueCol = H.resolveBlue(pal)
		local invPts, moodBars = {}, {}
		for i, p in ipairs(pts) do
			local barCol = (p.mood >= 0) and pal.accentRed or pal.accentGreen
			invPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = p.invSup or 100 }
			moodBars[i] = {
				day = p.day, label = p.label, value = p.mood or 0,
				barColor = { barCol[1], barCol[2], barCol[3], 0.92 },
			}
		end
		pairTop:SetData({
			{ name = "Price Index", colorKey = "blue", points = pts },
			{ name = "Inverted Supply (200 - SupplyIdx)", colorKey = "purple", points = invPts },
		}, {
			title = sl.segLabel .. " Price vs Inverted Supply (Supply Squeeze Tracking)",
			summary = string.format("Idx %.1f | Lots %s", sl.cur.idx or 100, H.formatInt(sl.cur.lots or 0)),
			preserveColor = true, preserveOrder = true,
			legend = {
				{ color = blueCol, label = "Price Index", shape = "line" },
				{ color = pal.accentPurple, label = "Inverted Supply (200 - SupplyIdx)", shape = "line" },
			},
			onHoverIndex = makePairHover(pairTop),
			formatY = function(v) return string.format("%.1f", tonumber(v) or 0) end,
			formatTooltip = function(tip, _, idx)
				local pt = pts[idx]
				if not pt then return end
				tip:AddLine(pt.label or "", blueCol[1], blueCol[2], blueCol[3])
				H.addColorRow(tip, blueCol, "Price Index:", string.format("%.1f", pt.idx))
				H.addColorRow(tip, pal.accentPurple, "Inverted Supply:", string.format("%.1f (Squeeze)", pt.invSup or 100))
				H.addColorRow(tip, pal.accentOrange, "Actual Active Lots:", H.formatInt(pt.lots))
			end,
		})
		pairBot:SetData(moodBars, {
			title = "Market Mood Oscillator (-1.0 Buyer's Market  /  +1.0 Seller's Market)",
			summary = string.format("%s (%+.2f)", tostring(sl.cur.mLbl or "Balanced"), sl.cur.mood or 0),
			legend = {
				{ color = pal.accentGreen, label = "-Mood: Buyer's Market (Cheap)", shape = "bar" },
				{ color = pal.accentRed, label = "+Mood: Seller's Market (Pricey)", shape = "bar" },
			},
			onHoverIndex = makePairHover(pairBot),
			formatY = function(v) return string.format("%+.2f", tonumber(v) or 0) end,
			formatTooltip = function(tip, pt)
				local v = tonumber(pt.value) or 0
				local mc = (v >= 0) and pal.accentRed or pal.accentGreen
				local mLbl = (v <= -0.15) and "Buyer's Market" or ((v >= 0.15) and "Seller's Market" or "Balanced")
				tip:AddLine(pt.label or "", blueCol[1], blueCol[2], blueCol[3])
				H.addColorRow(tip, mc, "Market Mood (" .. mLbl .. "):", string.format("%+.2f", v), mc)
			end,
		})
	end

	function root:Refresh(force)
		local pal = H.getPal()
		paintControls()
		local sl = mod.GetSlice(state.segKey, state.zoomKey, state.econOverride)
		state.lastSlice = sl
		paintKpis(sl)
		if sl.isFallback then
			freshFs:SetText("Live Scan (1 pt)")
		else
			freshFs:SetText(string.format("%s | %d pts", H.formatAge(sl.latestTs or sl.updatedAt), #(sl.points or {})))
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
			if state.lastSlice then paintKpis(state.lastSlice) end
			local pal = H.getPal()
			cmpHdr:SetTextColor(pal.gold and pal.gold[1] or pal.text[1], pal.gold and pal.gold[2] or pal.text[2], pal.gold and pal.gold[3] or pal.text[3], 1.0)
		end
	end

	local t = H.T()
	if t and t.RegisterWidget then
		t.RegisterWidget(root, function() root:ApplyTheme() end)
	end

	return root
end
