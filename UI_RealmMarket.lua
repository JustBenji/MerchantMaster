local _, ns = ...

local RM = {}
ns.RealmMarketUI = RM

local H = {}

local function isFrameVisible(f)
	if not f then return false end
	if f.IsVisible then return f:IsVisible() and true or false end
	if f.IsShown then return f:IsShown() and true or false end
	return false
end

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
	if t and t.GetActivePalette then
		local p = t.GetActivePalette()
		if type(p) == "table" then return p end
	elseif t and t.GetPalette then
		local p = t.GetPalette()
		if type(p) == "table" then return p end
	end
	return {
		mode = "dark",
		winBg = { 0.110, 0.110, 0.118, 0.99 },
		toolbarBg = { 0.149, 0.149, 0.165, 0.95 },
		cardBg = { 0.173, 0.173, 0.180, 1.00 },
		cardAltBg = { 0.204, 0.204, 0.220, 1.00 },
		pillTrack = { 1.0, 1.0, 1.0, 0.08 },
		glassFill = { 0.12, 0.14, 0.19, 0.88 },
		glassHover = { 0.224, 0.224, 0.239, 1.00 },
		border = { 1.0, 1.0, 1.0, 0.14 },
		frameBorder = { 0.753, 0.565, 0.180, 1.0 },
		separator = { 0.329, 0.329, 0.345, 0.48 },
		text = { 1.0, 1.0, 1.0, 1.0 },
		textSecondary = { 0.922, 0.922, 0.961, 0.62 },
		textMuted = { 0.682, 0.682, 0.698, 1.0 },
		textBlue = { 0.361, 0.722, 1.000, 1.0 },
		accentBlue = { 0.000, 0.569, 1.000, 1.0 },
		accentGreen = { 0.188, 0.820, 0.345, 1.0 },
		accentRed = { 1.000, 0.380, 0.396, 1.0 },
		accentOrange = { 1.000, 0.573, 0.188, 1.0 },
		accentPurple = { 0.918, 0.553, 1.000, 1.0 },
		gold = { 1.0, 0.82, 0.20, 1.0 },
	}
end

function H.getTooltipPal()
	local cm = H.ChartMod()
	if cm and cm.TooltipPalette then return cm.TooltipPalette() end
	local pal = H.getPal()
	if pal and pal.mode == "light" then
		local t = H.T()
		return (t and t.PALETTES and t.PALETTES.dark) or pal
	end
	return pal
end

function H.tooltipGold(tpal)
	if tpal and tpal.gold then return tpal.gold end
	local pal = H.getPal()
	if pal and pal.mode ~= "light" and pal.gold then return pal.gold end
	return { 1.0, 0.82, 0.20, 1.0 }
end

function H.headerGold(pal)
	local p = pal or H.getPal()
	if p and p.mode == "light" then
		return { 0.54, 0.35, 0.0, 1.0 }
	end
	return (p and p.gold) or H.resolveBlue(p)
end

function H.resolveBlue(pal)
	local p = pal or H.getPal()
	return p.textBlue or p.accentBlue or { 0.000, 0.569, 1.000, 1.0 }
end

function H.swatch(col)
	local cm = H.ChartMod()
	if cm and cm.TooltipSwatch then return cm.TooltipSwatch(col) end
	local r = math.floor(math.max(0, math.min(1, (col and col[1]) or 1)) * 255 + 0.5)
	local g = math.floor(math.max(0, math.min(1, (col and col[2]) or 1)) * 255 + 0.5)
	local b = math.floor(math.max(0, math.min(1, (col and col[3]) or 1)) * 255 + 0.5)
	return string.format("|TInterface\\Buttons\\WHITE8x8:8:8:0:0:8:8:0:8:0:8:%d:%d:%d|t ", r, g, b)
end

function H.addColorRow(tip, col, label, valText, valCol, tpalOpt)
	local tpal = tpalOpt or H.getTooltipPal()
	local c = col or tpal.textSecondary or { 0.72, 0.76, 0.84, 1 }
	local vc = valCol or tpal.text or { 1, 1, 1, 1 }
	tip:AddDoubleLine(H.swatch(c) .. tostring(label), tostring(valText), c[1], c[2], c[3], vc[1], vc[2], vc[3])
end

local function finiteNum(v, default)
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then
		return default
	end
	return n
end

local REF_100_NORMAL = { { value = 100, label = "100 Normal" } }
local REF_100_START = { { value = 100, label = "100 Start" } }
local REF_100_SHORT = { { value = 100, label = "100" } }
local REF_MOOD_BANDS = {
	{ value = 0.15, label = "+0.15 Sell" },
	{ value = -0.15, label = "-0.15 Buy" },
}

function H.tintZones(zones, pal)
	if type(zones) ~= "table" then return zones end
	local p = pal or H.getPal()
	local buyCol = p.accentGreen or { 0.188, 0.820, 0.345, 1.0 }
	local sellCol = p.accentRed or { 1.000, 0.380, 0.396, 1.0 }
	for i = 1, #zones do
		local z = zones[i]
		if type(z) == "table" then
			z.color = (z.kind == "sell") and sellCol or buyCol
		end
	end
	return zones
end

function H.sliceDisplayLabel(sl)
	local base = (sl and sl.segLabel) or "All Realm"
	if sl and sl.fallbackToAll then
		return base .. " (All Realm fallback)"
	end
	return base
end

function H.updateVsBtnIdealWidth(vsBtn, segLabel)
	if not vsBtn or not vsBtn.fs then return end
	local lbl = "vs " .. tostring(segLabel or "Consumables")
	vsBtn.fs:SetText(lbl)
	if vsBtn.fs.SetWidth then vsBtn.fs:SetWidth(0) end
	local tw = (vsBtn.fs.GetUnboundedStringWidth and vsBtn.fs:GetUnboundedStringWidth())
		or (vsBtn.fs.GetStringWidth and vsBtn.fs:GetStringWidth()) or 0
	if tw <= 1 then tw = #lbl * 6.4 end
	vsBtn._idealWidth = math.max(72, math.ceil(tw + 18))
	local curW = (vsBtn.GetWidth and vsBtn:GetWidth()) or vsBtn._idealWidth
	if vsBtn.fs.SetWidth then vsBtn.fs:SetWidth(math.max(12, curW - 8)) end
end

local function fmtOneDec(v)
	return string.format("%.1f", finiteNum(v, 0))
end

local function fmtSignedTwoDec(v)
	return string.format("%+.2f", finiteNum(v, 0))
end

local function setRgbInPlace(dst, src)
	dst[1], dst[2], dst[3] = src[1], src[2], src[3]
	return dst
end

local function resolveFlowBarColor(flowState, pal, blueCol)
	if flowState == "none" then
		return pal.textMuted or pal.textSecondary
	elseif flowState == "new_only" or flowState == "balanced" then
		return blueCol
	elseif flowState == "unsold" then
		return pal.accentOrange
	end
	return pal.accentGreen
end

local function getCycleActivePts(profile)
	if profile._activePts then
		return profile._activePts, profile._bestBuy, profile._bestSell
	end
	local activePts = {}
	local bestBuy, bestSell = nil, nil
	for _, pt in ipairs(profile) do
		if (pt.count or 0) > 0 then
			activePts[#activePts + 1] = pt
			local idxVal = finiteNum(pt.idx, 100)
			if not bestBuy or idxVal < finiteNum(bestBuy.idx, 100) then bestBuy = pt end
			if not bestSell or idxVal > finiteNum(bestSell.idx, 100) then bestSell = pt end
		end
	end
	profile._activePts = activePts
	profile._bestBuy = bestBuy
	profile._bestSell = bestSell
	return activePts, bestBuy, bestSell
end

local function getCycleFlowBars(profile, pal)
	local flowBars = profile._flowBars
	local blueCol = H.resolveBlue(pal)
	if not flowBars then
		flowBars = {}
		for i, pt in ipairs(profile) do
			local hasCnt = (pt.count or 0) > 0
			local soldVal = hasCnt and finiteNum(pt.sold, 0) or 0
			local cancVal = hasCnt and finiteNum(pt.canc, 0) or 0
			local expVal = hasCnt and finiteNum(pt.exp, 0) or 0
			local newVal = hasCnt and finiteNum(pt.newQ, 0) or 0
			local unsoldVal = cancVal + expVal
			local resolvedFlow = soldVal + unsoldVal
			local barVal = newVal + resolvedFlow
			local netFlow = newVal - resolvedFlow
			local flowState
			if (not hasCnt) or (resolvedFlow <= 0 and newVal <= 0) then
				flowState = "none"
			elseif resolvedFlow <= 0 and newVal > 0 then
				flowState = "new_only"
			elseif math.abs(soldVal - unsoldVal) < 0.01 then
				flowState = "balanced"
			elseif unsoldVal > soldVal then
				flowState = "unsold"
			else
				flowState = "sales"
			end
			flowBars[i] = {
				day = pt.day, label = pt.label, value = barVal,
				newQ = newVal, sold = soldVal, canc = cancVal, exp = expVal, net = netFlow,
				flowState = flowState,
				barColor = resolveFlowBarColor(flowState, pal, blueCol),
			}
		end
		profile._flowBars = flowBars
		profile._flowBarsPal = pal
	elseif profile._flowBarsPal ~= pal then
		for i = 1, #flowBars do
			flowBars[i].barColor = resolveFlowBarColor(flowBars[i].flowState, pal, blueCol)
		end
		profile._flowBarsPal = pal
	end
	return flowBars
end

local function formatStudioBotTooltip(tip, pt)
	local tpal = H.getTooltipPal()
	local mv = finiteNum(pt.mood, 0)
	local mc = select(1, H.moodColor(tpal, mv))
	local mTxt = H.plainMoodText(mv)
	tip:AddLine(tostring(pt.day or pt.label or ""), tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
	H.addColorRow(tip, mc, "Total Action (" .. mTxt .. "):", H.formatRate(pt.value) .. "/h", mc, tpal)
	H.addColorRow(tip, tpal.accentGreen, "Sold Flow (in Action) / h:", H.formatRate(finiteNum(pt.sold, 0)), nil, tpal)
	H.addColorRow(tip, tpal.accentBlue, "New Listings / h:", H.formatRate(finiteNum(pt.newQ, 0)), nil, tpal)
	H.addColorRow(tip, tpal.accentOrange, "Cancelled / h:", H.formatRate(finiteNum(pt.canc, 0)), nil, tpal)
	H.addColorRow(tip, tpal.accentRed, "Expired / h:", H.formatRate(finiteNum(pt.exp, 0)), nil, tpal)
end

local function formatCycleBotTooltip(tip, pt)
	local tpal = H.getTooltipPal()
	local fc, domText
	if pt.flowState == "none" then
		fc = tpal.textMuted or tpal.textSecondary
		domText = "No AH Activity"
	elseif pt.flowState == "new_only" then
		fc = tpal.accentBlue
		domText = "New Listings Only"
	elseif pt.flowState == "balanced" then
		fc = tpal.accentBlue
		domText = "Balanced Sales & Unsold"
	elseif pt.flowState == "unsold" then
		fc = tpal.accentOrange
		domText = "Unsold Listings Leading"
	else
		fc = tpal.accentGreen
		domText = "Real Sales Leading"
	end
	local netVal = finiteNum(pt.net, nil)
	if netVal == nil then
		netVal = finiteNum(pt.newQ, 0) - finiteNum(pt.sold, 0) - finiteNum(pt.canc, 0) - finiteNum(pt.exp, 0)
	end
	local netCol = (netVal > 0.01) and tpal.accentGreen or ((netVal < -0.01) and tpal.accentRed or tpal.textSecondary)
	tip:AddLine("Hour " .. (pt.label or ""), tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
	H.addColorRow(tip, fc, "What Dominates:", domText, fc, tpal)
	H.addColorRow(tip, tpal.accentBlue, "New Listings / h:", H.formatRate(pt.newQ), nil, tpal)
	H.addColorRow(tip, tpal.accentGreen, "Sold Flow (in Action) / h:", H.formatRate(pt.sold), nil, tpal)
	H.addColorRow(tip, tpal.accentOrange, "Cancelled / h:", H.formatRate(pt.canc), nil, tpal)
	H.addColorRow(tip, tpal.accentRed, "Expired / h:", H.formatRate(pt.exp), nil, tpal)
	H.addColorRow(tip, netCol, "Net Stock Flow / h:", H.formatSignedNum(netVal, "%+.1f"), nil, tpal)
end

local function formatDeckActTooltip(tip, pt)
	local tpal = H.getTooltipPal()
	local mv = finiteNum(pt.mood, 0)
	local mc = select(1, H.moodColor(tpal, mv))
	tip:AddLine(tostring(pt.day or pt.label or ""), tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
	H.addColorRow(tip, mc, "Market Mood:", string.format("%s (%+.2f)", H.plainMoodText(mv), mv), mc, tpal)
	H.addColorRow(tip, mc, "Total AH Action:", H.formatRate(pt.value) .. "/h", mc, tpal)
	H.addColorRow(tip, tpal.accentGreen, "Sold Flow (in Action) / h:", H.formatRate(finiteNum(pt.sold, 0)), nil, tpal)
	H.addColorRow(tip, tpal.accentBlue, "New:", H.formatRate(finiteNum(pt.newQ, 0)), nil, tpal)
	H.addColorRow(tip, tpal.accentOrange, "Cancelled / Exp:", string.format("%s / %s", H.formatRate(finiteNum(pt.canc, 0)), H.formatRate(finiteNum(pt.exp, 0))), nil, tpal)
end

local function formatInvBotTooltip(tip, pt)
	local tpal = H.getTooltipPal()
	local v = finiteNum(pt.value, 0)
	local mc = select(1, H.moodColor(tpal, v))
	local mLbl = H.plainMoodText(v)
	tip:AddLine(tostring(pt.day or pt.label or ""), tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
	H.addColorRow(tip, mc, "Mood (" .. mLbl .. "):", string.format("%+.2f", v), mc, tpal)
end

function H.formatInt(v)
	local m = H.Model()
	if m and type(m.FormatInt) == "function" then
		return m.FormatInt(v)
	end
	local shared = ns._uiHelpers and ns._uiHelpers.formatInt
	if type(shared) == "function" then
		return shared(v)
	end
	return tostring(math.floor(finiteNum(v, 0) + 0.5))
end

function H.formatRate(v)
	local n = finiteNum(v, 0)
	if n >= 100 then return H.formatInt(n) end
	if n >= 10 then return string.format("%.1f", n) end
	if n > 0 then return string.format("%.2f", n) end
	return "0"
end

function H.formatSignedNum(v, fmt)
	return string.format(fmt or "%+.2f", finiteNum(v, 0))
end

function H.formatAge(ts)
	local t = finiteNum(ts, 0)
	if t <= 0 then return "Unknown" end
	local now = (_G.time and finiteNum(_G.time(), nil)) or (os and os.time and finiteNum(os.time(), nil)) or t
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

function H.plainMoodText(moodNum, rawLabel)
	local m = H.Model()
	if m and type(m.PlainMoodText) == "function" then
		return m.PlainMoodText(moodNum, rawLabel)
	end
	return "Balanced"
end

function H.moodColor(pal, moodNum, label)
	local p = pal or H.getPal()
	local n = tonumber(moodNum)
	if n ~= nil then
		if n <= -0.15 then return p.accentGreen, "green" end
		if n >= 0.15 then return p.accentRed, "red" end
		return H.resolveBlue(p), "blue"
	end
	local s = tostring(label or ""):lower()
	if s:find("buyer") or s:find("cheap") or s:find("buy") or s:find("flood") or s:find("oversupply") or s:find("high") then
		return p.accentGreen, "green"
	elseif s:find("seller") or s:find("spike") or s:find("sell") or s:find("drain") or s:find("scarcity") or s:find("thin") or s:find("scarce") then
		return p.accentRed, "red"
	elseif s:find("low") or s:find("quiet") or s:find("slow") then
		return H.resolveBlue(p), "blue"
	elseif s:find("elevated") or s:find("busy") or s:find("active") or s:find("peak") then
		return p.accentOrange, "orange"
	end
	return H.resolveBlue(p), "blue"
end

local moodBarColorCache = setmetatable({}, { __mode = "k" })
function H.moodBarColor(pal, moodNum, alpha)
	local p = pal or H.getPal()
	local col, kind = H.moodColor(p, moodNum)
	local a = alpha or 0.90
	local byPal = moodBarColorCache[p]
	if not byPal then
		byPal = {}
		moodBarColorCache[p] = byPal
	end
	local byKind = byPal[kind]
	if not byKind then
		byKind = {}
		byPal[kind] = byKind
	end
	local cached = byKind[a]
	if not cached or cached[1] ~= col[1] or cached[2] ~= col[2] or cached[3] ~= col[3] then
		cached = { col[1], col[2], col[3], a }
		byKind[a] = cached
	end
	return cached
end

function H.makeStudioCard(parent, fillKey, accentKey)
	local f = CreateFrame("Frame", nil, parent)
	local t = H.T()
	local pal = H.getPal()
	local custom = t and t.IsCustomSkin and t.IsCustomSkin()
	f._rmFillKey = fillKey or "cardBg"
	f._rmAccentKey = accentKey or "neutral"
	local strokeKey = custom and "frameBorder" or "border"
	if t and t.NineApple then
		f._rmSurf = t.NineApple(f, "glass_r10", f._rmFillKey, strokeKey, { noSpecular = true })
	else
		local bg = pal[f._rmFillKey] or pal.cardBg
		f._rmBgTex = f:CreateTexture(nil, "BACKGROUND", nil, 0)
		f._rmBgTex:SetAllPoints(f)
		f._rmBgTex:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.94)
	end
	local topEdge = f:CreateTexture(nil, "BORDER", nil, 3)
	topEdge:SetPoint("TOPLEFT", 6, -1)
	topEdge:SetPoint("TOPRIGHT", -6, -1)
	topEdge:SetHeight(2)
	topEdge:Hide()
	f._rmTopEdge = topEdge
	return f
end

local ACCENT_DEFAULT_GOLD = { 0.96, 0.74, 0.22, 0.94 }
local ACCENT_DEFAULT_NEUTRAL = { 0.46, 0.56, 0.68, 0.48 }

local function resolveStudioAccent(p, ak)
	if ak == "gold" then
		return p.gold or ACCENT_DEFAULT_GOLD
	elseif ak == "orange" then
		return p.accentOrange or p.border or ACCENT_DEFAULT_NEUTRAL
	elseif ak == "blue" then
		return H.resolveBlue(p)
	elseif ak == "green" then
		return p.accentGreen or p.border or ACCENT_DEFAULT_NEUTRAL
	elseif ak == "red" then
		return p.accentRed or p.border or ACCENT_DEFAULT_NEUTRAL
	elseif ak == "purple" then
		return p.accentPurple or p.border or ACCENT_DEFAULT_NEUTRAL
	end
	return p.border or ACCENT_DEFAULT_NEUTRAL
end

function H.paintStudioCard(card, pal, overrideAccent)
	if not card then return end
	if overrideAccent ~= nil then card._rmAccentKey = overrideAccent end
	local t = H.T()
	local p = pal or H.getPal()
	local isLight = p and (p.mode == "light")
	local custom = t and t.IsCustomSkin and t.IsCustomSkin()
	local fk = card._rmFillKey or "cardBg"
	local strokeKey = custom and "frameBorder" or "border"
	if card._rmSurf and card._rmSurf.UpdateTheme then
		pcall(card._rmSurf.UpdateTheme, card._rmSurf, fk, strokeKey)
	elseif card._rmBgTex then
		local bg = p[fk] or p.cardBg
		card._rmBgTex:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.94)
	end
	local ak = card._rmAccentKey or "neutral"
	if card._rmTopEdge then
		if ak == "neutral" and not isLight then
			card._rmTopEdge:Hide()
		else
			local ac = resolveStudioAccent(p, ak)
			card._rmTopEdge:SetColorTexture(ac[1], ac[2], ac[3], isLight and 0.78 or 0.90)
			card._rmTopEdge:Show()
		end
	end
end

function H.makePillButton(parent, label, minW, height)
	local btn = CreateFrame("Button", nil, parent)
	local h = height or 22
	local t = H.T()
	local pal = H.getPal()
	local custom = t and t.IsCustomSkin and t.IsCustomSkin()
	if btn.SetPushedTextOffset then btn:SetPushedTextOffset(0, 0) end

	btn._stdC = math.max(6, math.floor(h * 0.5))
	btn._customC = math.max(2, math.min(6, math.floor(h * 0.35)))
	btn._pillKind = custom and "glass_r8" or "pill"
	if t and t.NineApple then
		if custom then
			btn._pillSurfCustom = t.NineApple(
				btn,
				"glass_r8",
				pal.cardAltBg or pal.cardBg,
				pal.frameBorder or pal.border,
				{ noSpecular = true, cornerSize = btn._customC }
			)
			btn._pillSurf = btn._pillSurfCustom
		else
			btn._pillSurfStd = t.NineApple(
				btn,
				"pill",
				pal.pillTrack or { 1, 1, 1, 0.08 },
				pal.border or { 1, 1, 1, 0.14 },
				{ noSpecular = true, cornerSize = btn._stdC }
			)
			btn._pillSurf = btn._pillSurfStd
		end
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
	if pal.mode == "light" then
		hl:SetColorTexture(0, 0, 0, 0.06)
	else
		hl:SetColorTexture(1, 1, 1, 0.08)
	end
	btn._hlTex = hl

	local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetWordWrap(false)
	fs:SetJustifyH("CENTER")
	H.safeFont(fs, 11, "semibold")
	fs:SetText(label or "")
	btn.fs = fs
	if btn.SetFontString then btn:SetFontString(fs) end

	local tw = (fs.GetStringWidth and fs:GetStringWidth()) or 0
	if tw <= 1 then tw = #(label or "") * 6.4 end
	btn._idealWidth = math.max(minW or 40, math.ceil(tw + 18))
	btn:SetSize(btn._idealWidth, h)
	fs:SetPoint("LEFT", btn, "LEFT", 4, 0)
	fs:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
	fs:SetWidth(math.max(12, btn._idealWidth - 8))
	return btn
end

function H.stylePillButton(btn, active, accent)
	if not btn then return end
	if btn.SetPushedTextOffset then btn:SetPushedTextOffset(0, 0) end
	local t = H.T()
	local pal = H.getPal()
	local isLight = pal.mode == "light"
	local custom = t and t.IsCustomSkin and t.IsCustomSkin()
	local ac = accent or H.resolveBlue(pal)
	if btn._pillSurfStd or btn._pillSurfCustom or btn._pillSurf then
		local wantKind = custom and "glass_r8" or "pill"
		btn._pillKind = wantKind
		if custom then
			if not btn._pillSurfCustom and t and t.NineApple then
				btn._pillSurfCustom = t.NineApple(
					btn,
					"glass_r8",
					pal.cardAltBg or pal.cardBg,
					pal.frameBorder or pal.border,
					{ noSpecular = true, cornerSize = btn._customC or 4 }
				)
			end
			if btn._pillSurfStd and btn._pillSurfStd.SetShown then btn._pillSurfStd:SetShown(false) end
			if btn._pillSurfCustom and btn._pillSurfCustom.SetShown then btn._pillSurfCustom:SetShown(true) end
			btn._pillSurf = btn._pillSurfCustom or btn._pillSurfStd or btn._pillSurf
		else
			if not btn._pillSurfStd and t and t.NineApple then
				btn._pillSurfStd = t.NineApple(
					btn,
					"pill",
					pal.pillTrack or { 1, 1, 1, 0.08 },
					pal.border or { 1, 1, 1, 0.14 },
					{ noSpecular = true, cornerSize = btn._stdC or 10 }
				)
			end
			if btn._pillSurfCustom and btn._pillSurfCustom.SetShown then btn._pillSurfCustom:SetShown(false) end
			if btn._pillSurfStd and btn._pillSurfStd.SetShown then btn._pillSurfStd:SetShown(true) end
			btn._pillSurf = btn._pillSurfStd or btn._pillSurfCustom or btn._pillSurf
		end
		local surf = btn._pillSurf
		local strokeKey = custom and "frameBorder" or "border"
		if surf then
			if active then
				if surf.SetFill then
					surf:SetFill(ac[1], ac[2], ac[3], isLight and 0.16 or (custom and 0.34 or 0.26))
				elseif surf.UpdateTheme then
					pcall(surf.UpdateTheme, surf, "glassHover", strokeKey)
				end
				if surf.SetStroke then
					surf:SetStroke(ac[1], ac[2], ac[3], isLight and 0.80 or 0.90)
				end
			else
				if surf.UpdateTheme then
					pcall(surf.UpdateTheme, surf, custom and "cardAltBg" or "pillTrack", strokeKey)
				elseif surf.SetFill then
					local bg = (custom and pal.cardAltBg) or pal.pillTrack or { 1, 1, 1, 0.08 }
					surf:SetFill(bg[1], bg[2], bg[3], bg[4] or (custom and 0.94 or 0.08))
				end
			end
		end
	elseif btn._bgTex then
		if active then
			btn._bgTex:SetColorTexture(ac[1], ac[2], ac[3], isLight and 0.18 or 0.26)
		else
			local bg = pal.cardAltBg or pal.glassFill
			btn._bgTex:SetColorTexture(bg[1], bg[2], bg[3], isLight and 0.65 or 0.78)
		end
	end
	if btn._hlTex then
		if isLight then
			btn._hlTex:SetColorTexture(0, 0, 0, 0.06)
		else
			btn._hlTex:SetColorTexture(1, 1, 1, 0.08)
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

function H.syncHoverPeers(peers, src, fracOrNil)
	for _, peer in ipairs(peers) do
		if peer and peer ~= src then
			if peer.SetHoverFraction then
				peer:SetHoverFraction(fracOrNil)
			elseif peer.SetHoverIndex and fracOrNil == nil then
				peer:SetHoverIndex(nil)
			end
		end
	end
end

function H.syncZoomPeers(peers, src, rangeOrNil)
	for _, peer in ipairs(peers) do
		if peer and peer ~= src and peer.SetZoomRange then
			peer:SetZoomRange(rangeOrNil)
		end
	end
end

function H.makePairZoom(state, peer)
	return function(rangeOrNil)
		if state.syncingZoom then return end
		state.syncingZoom = true
		if peer and peer.SetZoomRange then peer:SetZoomRange(rangeOrNil) end
		state.syncingZoom = false
	end
end

function H.makeDeckZoom(state, peers, src)
	return function(rangeOrNil)
		if state.syncingZoom then return end
		state.syncingZoom = true
		H.syncZoomPeers(peers, src, rangeOrNil)
		state.syncingZoom = false
	end
end

function H.buildGuideModal(root, mod)
	local t = H.T()
	local modal
	if t and t.CreateFloatingWindow then
		modal = t.CreateFloatingWindow("MerchantMasterRealmMarketGuide", "How Realm Market Works - Plain English Guide", 640, 510, {
			warcraftChrome = true,
			hideCrest = true,
			compactChrome = true,
			dontSaveLayout = true,
		})
	else
		modal = CreateFrame("Frame", "MerchantMasterRealmMarketGuide", _G.UIParent or root)
		modal:SetSize(640, 510)
		modal:SetPoint("CENTER", 0, 0)
		modal:SetFrameStrata("DIALOG")
		modal:EnableMouse(true)
		local pal0 = H.getPal()
		if t and t.NineApple then
			modal._fbSurf = t.NineApple(modal, "glass_r10", "winBg", "border", { noSpecular = true })
		else
			local fbBg = modal:CreateTexture(nil, "BACKGROUND", nil, 0)
			fbBg:SetAllPoints(modal)
			local c = pal0.winBg or { 0.11, 0.11, 0.12, 0.99 }
			fbBg:SetColorTexture(c[1], c[2], c[3], c[4] or 0.98)
			modal._fbBg = fbBg
		end
		local fbTitle = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		fbTitle:SetPoint("TOPLEFT", 14, -12)
		fbTitle:SetPoint("TOPRIGHT", -76, -12)
		fbTitle:SetJustifyH("LEFT")
		H.safeFont(fbTitle, 13, "semibold")
		fbTitle:SetText("How Realm Market Works - Plain English Guide")
		modal._fbTitleFs = fbTitle
		modal.closeBtn = H.makePillButton(modal, "Close", 60, 22)
		modal.closeBtn:SetPoint("TOPRIGHT", -10, -10)
		modal.closeBtn:SetScript("OnClick", function() modal:Hide() end)
		modal.body = CreateFrame("Frame", nil, modal)
		modal.body:SetPoint("TOPLEFT", 12, -42)
		modal.body:SetPoint("BOTTOMRIGHT", -12, 12)
		modal:Hide()
	end

	local body = modal.body
	local gotItBtn = H.makePillButton(body, "Got it - Back to Graphs", 160, 24)
	gotItBtn:SetPoint("BOTTOM", body, "BOTTOM", 0, 4)
	gotItBtn:SetScript("OnClick", function() modal:Hide() end)
	modal._gotItBtn = gotItBtn

	local sf = CreateFrame("ScrollFrame", nil, body)
	sf:SetPoint("TOPLEFT", body, "TOPLEFT", 2, -2)
	sf:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -16, 34)
	if sf.SetClipsChildren then sf:SetClipsChildren(true) end
	if sf.EnableMouseWheel then sf:EnableMouseWheel(true) end

	local sc = CreateFrame("Frame", nil, sf)
	sc:SetSize(580, 740)
	if sf.SetScrollChild then sf:SetScrollChild(sc) end

	local sb = CreateFrame("Slider", nil, body)
	sb:SetPoint("TOPRIGHT", body, "TOPRIGHT", -2, -2)
	sb:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -2, 34)
	sb:SetWidth(8)
	if sb.SetOrientation then sb:SetOrientation("VERTICAL") end
	if sb.SetMinMaxValues then sb:SetMinMaxValues(0, 260) end
	if sb.SetValue then sb:SetValue(0) end
	if t and t.SlimScrollBar then t.SlimScrollBar(sb) end
	sb:SetScript("OnValueChanged", function(_, val)
		if sf.SetVerticalScroll then sf:SetVerticalScroll(val) end
	end)
	sf:SetScript("OnMouseWheel", function(_, delta)
		local cur = (sb.GetValue and sb:GetValue()) or 0
		local hi = modal._maxScroll or 0
		if sb.GetMinMaxValues then
			local _, sbHi = sb:GetMinMaxValues()
			if sbHi ~= nil then hi = sbHi end
		end
		if sb.SetValue then sb:SetValue(math.max(0, math.min(hi, cur - delta * 36))) end
	end)

	local cards, rowRefs = {}, {}
	local sections = (mod and mod.GetGuideSections) and mod.GetGuideSections() or {}
	for _, sec in ipairs(sections) do
		local c = H.makeStudioCard(sc, "cardBg", sec.accent or "gold")
		local hdr = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hdr:SetPoint("TOPLEFT", 12, -8)
		hdr:SetPoint("TOPRIGHT", -12, -8)
		hdr:SetJustifyH("LEFT")
		H.safeFont(hdr, 11, "semibold")
		hdr:SetText(sec.title)
		c.hdr = hdr
		c._rows = {}

		for _, r in ipairs(sec.rows or {}) do
			local sw = c:CreateTexture(nil, "ARTWORK", nil, 2)
			sw:SetSize(10, 10)
			local tFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			tFs:SetJustifyH("LEFT")
			H.safeFont(tFs, 11, "semibold")
			tFs:SetText(r.term)

			local bFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			bFs:SetJustifyH("LEFT")
			bFs:SetWordWrap(true)
			H.safeFont(bFs, 10, "regular")
			bFs:SetText(r.text)

			local rowObj = { sw = sw, tFs = tFs, bFs = bFs, badge = r.badge, text = r.text or "" }
			c._rows[#c._rows + 1] = rowObj
			rowRefs[#rowRefs + 1] = rowObj
		end
		cards[#cards + 1] = c
	end

	local function layoutGuide()
		local sfW = (sf.GetWidth and finiteNum(sf:GetWidth(), 0)) or 0
		local scW = (sfW > 100) and sfW or 580
		sc:SetWidth(scW)
		local textW = math.max(200, scW - 46)
		local charsPerLine = math.max(40, math.floor(textW / 6.2))
		local y = -2
		for _, c in ipairs(cards) do
			c:ClearAllPoints()
			c:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, y)
			c:SetPoint("TOPRIGHT", sc, "TOPRIGHT", 0, y)
			local ry = -28
			for _, r in ipairs(c._rows or {}) do
				r.sw:ClearAllPoints()
				r.sw:SetPoint("TOPLEFT", c, "TOPLEFT", 14, ry - 2)
				r.tFs:ClearAllPoints()
				r.tFs:SetPoint("TOPLEFT", r.sw, "TOPRIGHT", 8, 2)
				r.tFs:SetPoint("RIGHT", c, "RIGHT", -12, 0)
				if r.tFs.SetWidth then r.tFs:SetWidth(textW) end
				r.bFs:ClearAllPoints()
				r.bFs:SetPoint("TOPLEFT", r.tFs, "BOTTOMLEFT", 0, -2)
				r.bFs:SetPoint("RIGHT", c, "RIGHT", -14, 0)
				if r.bFs.SetWidth then r.bFs:SetWidth(textW) end
				local termH = (r.tFs.GetStringHeight and finiteNum(r.tFs:GetStringHeight(), 0)) or 0
				if termH <= 1 then termH = 14 end
				local bodyH = (r.bFs.GetStringHeight and finiteNum(r.bFs:GetStringHeight(), 0)) or 0
				if bodyH <= 1 then
					bodyH = math.max(1, math.ceil(#r.text / charsPerLine)) * 13
				end
				local rowH = math.max(30, math.ceil(termH + 2 + bodyH + 8))
				ry = ry - rowH
			end
			local cardH = math.abs(ry) + 8
			c:SetHeight(cardH)
			y = y - cardH - 8
		end
		local contentH = math.abs(y) + 12
		sc:SetHeight(contentH)
		local sfH = (sf.GetHeight and finiteNum(sf:GetHeight(), 0)) or 0
		if sfH <= 1 then sfH = 410 end
		local maxScroll = math.max(0, math.ceil(contentH - sfH))
		modal._maxScroll = maxScroll
		if sb.SetMinMaxValues then sb:SetMinMaxValues(0, maxScroll) end
		if sb.GetValue and sb.SetValue then
			local curVal = finiteNum(sb:GetValue(), 0)
			if curVal > maxScroll then sb:SetValue(maxScroll) end
		end
		sb:SetShown(maxScroll > 0)
	end
	layoutGuide()
	if sf.HookScript then
		sf:HookScript("OnSizeChanged", layoutGuide)
	end

	local function paintModal()
		local pal = H.getPal()
		local blueCol = H.resolveBlue(pal)
		local badgeMap = {
			green = pal.accentGreen,
			red = pal.accentRed,
			blue = blueCol,
			orange = pal.accentOrange,
			purple = pal.accentPurple,
			band = { blueCol[1], blueCol[2], blueCol[3], 0.45 },
			dot_green = pal.accentGreen,
			dot_red = pal.accentRed,
		}
		local hc = H.headerGold(pal)
		if modal._fbSurf and modal._fbSurf.UpdateTheme then
			pcall(modal._fbSurf.UpdateTheme, modal._fbSurf, "winBg", "border")
		elseif modal._fbBg then
			local bg = pal.winBg or { 0.11, 0.11, 0.12, 0.99 }
			modal._fbBg:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.98)
		end
		if modal._fbTitleFs then
			modal._fbTitleFs:SetTextColor(hc[1], hc[2], hc[3], 1)
		end
		for _, c in ipairs(cards) do
			H.paintStudioCard(c, pal, c._rmAccentKey)
			c.hdr:SetTextColor(hc[1], hc[2], hc[3], 1)
		end
		for _, r in ipairs(rowRefs) do
			local bc = badgeMap[r.badge] or blueCol
			r.sw:SetColorTexture(bc[1], bc[2], bc[3], bc[4] or 1)
			r.tFs:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1)
			local scCol = pal.textSecondary or pal.text
			r.bFs:SetTextColor(scCol[1], scCol[2], scCol[3], scCol[4] or 1)
		end
		H.stylePillButton(gotItBtn, true, blueCol)
		if modal.closeBtn then
			if modal.closeBtn._mmPaint then
				modal.closeBtn._mmPaint()
			elseif modal.closeBtn._accentBar then
				H.stylePillButton(modal.closeBtn, false, blueCol)
			end
		end
	end

	paintModal()
	modal._paintModal = paintModal
	modal._layoutGuide = layoutGuide
	modal._sf = sf
	modal._sb = sb
	modal._cards = cards
	modal._rowRefs = rowRefs
	modal._dirtyTheme = false
	if modal.HookScript then
		modal:HookScript("OnShow", function()
			layoutGuide()
			if modal._dirtyTheme then
				modal._dirtyTheme = false
				paintModal()
			end
		end)
	end
	if t and t.RegisterWidget then
		t.RegisterWidget(modal, function()
			if isFrameVisible(modal) then
				modal._dirtyTheme = false
				paintModal()
			else
				modal._dirtyTheme = true
			end
		end)
	end
	return modal
end

function RM.Create(parent, _ctx)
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

	local function validViewKey(k)
		if type(k) == "string" then
			for _, v in ipairs(mod.VIEWS) do
				if v.key == k then return k end
			end
		end
		return "studio"
	end
	local function validSegKey(k, fallback)
		if type(k) == "string" and mod.SEG_LABELS[k] then return k end
		return fallback
	end
	local function validZoomKey(k)
		if type(k) == "string" then
			for _, z in ipairs(mod.ZOOMS) do
				if z.key == k then return k end
			end
		end
		return "7d"
	end

	local d = db()
	local initView = validViewKey(d.realmMarketView)
	local initSeg = validSegKey(d.realmMarketSeg, "all")
	local initZoom = validZoomKey(d.realmMarketZoom)
	local initCmpSeg = validSegKey(d.realmMarketCompareSeg, "consumables")
	if initCmpSeg == initSeg then
		initCmpSeg = (initSeg == "all") and "consumables" or "all"
	end
	local state = {
		viewKey = initView,
		segKey = initSeg,
		zoomKey = initZoom,
		cmpSegKey = initCmpSeg,
		lastW = 0,
		lastH = 0,
		syncing = false,
		syncingZoom = false,
		dirtyTheme = false,
		dirtyLayout = false,
		dirtyDeck = false,
		dirtySelection = false,
		deckRenderGen = 0,
		deckInFlight = false,
		deckPendingSig = nil,
		deckPendingSliceRef = nil,
		deckResizeSeq = 0,
		deckResizePending = false,
		activePal = nil,
		layoutDirty = { studio = true, cycle = true, cmp = true, deck = true, inversion = true },
		layoutBarsW = 0,
		layoutBarsCompare = nil,
		layoutBarsCmpSeg = nil,
		renderSig = {},
		renderSliceRef = {},
		kpiSig = nil,
		kpiSliceRef = nil,
		controlsSig = nil,
	}

	-- Row 1: 5 Views + "? How it works" + Zoom + Source Freshness
	local viewBar = H.makeStudioCard(root, "toolbarBg", "gold")
	viewBar:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	viewBar:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, 0)
	viewBar:SetHeight(32)

	local viewBtns = {}
	for _, vDef in ipairs(mod.VIEWS) do
		local b = H.makePillButton(viewBar, vDef.label, 76, 22)
		b._key = vDef.key
		b:SetScript("OnClick", function() root:SelectView(vDef.key) end)
		viewBtns[#viewBtns + 1] = b
		viewBtns[vDef.key] = b
	end

	local freshBtn = CreateFrame("Button", nil, viewBar)
	freshBtn:SetSize(124, 22)
	freshBtn:SetPoint("RIGHT", viewBar, "RIGHT", -8, 0)
	if freshBtn.SetPushedTextOffset then freshBtn:SetPushedTextOffset(0, 0) end
	local freshFs = freshBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	freshFs:SetAllPoints(freshBtn)
	freshFs:SetJustifyH("RIGHT")
	freshFs:SetWordWrap(false)
	H.safeFont(freshFs, 10, "regular")
	H.attachTooltip(freshBtn, function(tip)
		local sl = state.lastSlice
		local tpal = H.getTooltipPal()
		local gCol = H.tooltipGold(tpal)
		tip:AddLine("Realm Market Data Source", gCol[1], gCol[2], gCol[3])
		if not sl or not sl.hasData then
			H.addColorRow(tip, tpal.accentOrange, "Source:", "No Realm Market Data", tpal.accentOrange, tpal)
			tip:AddLine("Run an AH scan or sync MerchantMaster_Snapshots to populate Realm Market history.", 0.78, 0.82, 0.88, true)
		elseif sl.isFallback then
			H.addColorRow(tip, tpal.accentOrange, "Source:", "Local AH Scan (1 point)", nil, tpal)
			if sl.fallbackToAll then
				H.addColorRow(tip, tpal.accentOrange, "Segment Fallback:", string.format("No %s data - showing All Realm", tostring(sl.segLabel or "segment")), tpal.accentOrange, tpal)
			end
			tip:AddLine("Sync MerchantMaster_Snapshots to unlock 30-day hourly history, Buy/Sell ranges, and hourly demand.", 0.78, 0.82, 0.88, true)
		else
			local shownCount = #(sl.points or {})
			local rawCount = tonumber(sl.rawPointCount) or shownCount
			local ptsText = (rawCount ~= shownCount)
				and string.format("%d (from %d raw)", shownCount, rawCount)
				or tostring(shownCount)
			H.addColorRow(tip, tpal.accentGreen, "Source:", "MerchantMaster_Snapshots", nil, tpal)
			H.addColorRow(tip, tpal.accentBlue, "Latest Update:", H.formatAge(sl.latestTs or sl.updatedAt or 0), nil, tpal)
			H.addColorRow(tip, tpal.textSecondary, "Points Shown:", ptsText, nil, tpal)
			if sl.fallbackToAll then
				H.addColorRow(tip, tpal.accentOrange, "Segment Fallback:", string.format("No %s data - showing All Realm", tostring(sl.segLabel or "segment")), tpal.accentOrange, tpal)
			end
		end
	end)

	local zoomBtns = {}
	for idx, zDef in ipairs(mod.ZOOMS) do
		local b = H.makePillButton(viewBar, zDef.label, 38, 22)
		b._key = zDef.key
		if b.SetMotionScriptsWhileDisabled then
			b:SetMotionScriptsWhileDisabled(true)
		end
		b:SetScript("OnClick", function(self)
			if self.IsEnabled and not self:IsEnabled() then return end
			root:SelectZoom(zDef.key)
		end)
		H.attachTooltip(b, function(tip)
			local sl = state.lastSlice
			local tpal = H.getTooltipPal()
			local gCol = H.tooltipGold(tpal)
			tip:AddLine("Time Window: " .. zDef.label, gCol[1], gCol[2], gCol[3])
			if sl and sl.isFallback then
				H.addColorRow(tip, tpal.accentOrange, "Unavailable:", "Live AH Scan only holds 1 point", tpal.accentOrange, tpal)
				tip:AddLine("Sync MerchantMaster_Snapshots to unlock 24h / 7d / 30d history zoom.", 0.78, 0.82, 0.88, true)
			else
				H.addColorRow(tip, tpal.accentBlue, "Window:", "Show trailing " .. zDef.label .. " of hourly Realm Market data", nil, tpal)
			end
		end)
		zoomBtns[idx] = b
		zoomBtns[zDef.key] = b
	end

	local helpBtn = H.makePillButton(viewBar, "? How it works", 104, 22)
	helpBtn:SetScript("OnClick", function() root:ToggleGuide() end)
	H.attachTooltip(helpBtn, function(tip)
		local tpal = H.getTooltipPal()
		local gCol = H.tooltipGold(tpal)
		tip:AddLine("How to Read These Graphs", gCol[1], gCol[2], gCol[3])
		tip:AddLine("Click to open the plain-English guide explaining Buyer's vs Seller's Market, Price Index 100, Buy/Sell spots, and all 5 views.", 0.82, 0.86, 0.92, true)
	end)

	-- Row 2: 7 Segment Pills + View-3 comparison toggle
	local segBar = H.makeStudioCard(root, "cardBg", "gold")
	segBar:SetPoint("TOPLEFT", viewBar, "BOTTOMLEFT", 0, -4)
	segBar:SetPoint("TOPRIGHT", viewBar, "BOTTOMRIGHT", 0, -4)
	segBar:SetHeight(30)

	local segBtns = {}
	for idx, sDef in ipairs(mod.SEGMENTS) do
		local b = H.makePillButton(segBar, sDef.label, 58, 20)
		b._key = sDef.key
		b:SetScript("OnClick", function() root:SelectSegment(sDef.key) end)
		segBtns[idx] = b
		segBtns[sDef.key] = b
	end

	local vsBtn = H.makePillButton(segBar, "vs Consumables", 122, 20)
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
				root:Refresh(false)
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
	local kpiTitles = { "PRICE INDEX (100 = 7D NORM)", "ACTIVE LOTS (LISTINGS)", "EST. SOLD / HR", "MARKET MOOD" }
	local kpiAccents = { "blue", "orange", "green", "neutral" }
	for i = 1, 4 do
		local c = H.makeStudioCard(kpiRow, "cardBg", kpiAccents[i])
		local titleFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		titleFs:SetPoint("TOPLEFT", 12, -7)
		titleFs:SetPoint("TOPRIGHT", -10, -7)
		titleFs:SetJustifyH("LEFT")
		titleFs:SetWordWrap(false)
		H.safeFont(titleFs, 10, "semibold")
		titleFs:SetText(kpiTitles[i])

		local valFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		valFs:SetPoint("TOPLEFT", 12, -20)
		valFs:SetPoint("TOPRIGHT", -10, -20)
		valFs:SetJustifyH("LEFT")
		valFs:SetWordWrap(false)
		H.safeFont(valFs, 15, "semibold")

		local subFs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		subFs:SetPoint("TOPLEFT", 12, -38)
		subFs:SetPoint("TOPRIGHT", -10, -38)
		subFs:SetJustifyH("LEFT")
		subFs:SetWordWrap(false)
		H.safeFont(subFs, 10, "regular")

		c.titleFs, c.valFs, c.subFs = titleFs, valFs, subFs
		kpis[i] = c
	end

	H.attachTooltip(kpis[1], function(tip)
		local sl = state.lastSlice
		local tpal = H.getTooltipPal()
		local gCol = H.tooltipGold(tpal)
		tip:AddLine("Price Index (7-Day Normal = 100)", gCol[1], gCol[2], gCol[3])
		if not (sl and sl.hasData) then
			H.addColorRow(tip, tpal.accentOrange, "Status:", "No Realm Market Data", tpal.accentOrange, tpal)
			tip:AddLine("Run an AH scan or sync MerchantMaster_Snapshots to populate this metric.", 0.78, 0.82, 0.88, true)
			return
		end
		local cur = sl.cur or {}
		local pCol = select(1, H.moodColor(tpal, nil, cur.pReg))
		H.addColorRow(tip, tpal.accentBlue, "Current Price:", string.format("%.1f (%s, z %+.2f)", cur.idx or 100, tostring(cur.pReg or "Normal"), cur.pZH or 0), pCol, tpal)
		H.addColorRow(tip, tpal.textSecondary, "7-Day Baseline:", string.format("%+.2f vs normal", cur.pZ7 or 0), nil, tpal)
		H.addColorRow(tip, tpal.accentOrange, "Same Hour (7d):", string.format("%+.2f vs this hour", cur.pZH or 0), nil, tpal)
		H.addColorRow(tip, tpal.accentGreen, "Green Buy Dot:", "Price unusually low + Lots high", tpal.accentGreen, tpal)
		H.addColorRow(tip, tpal.accentRed, "Red Sell Dot:", "Price unusually high + Lots thin", tpal.accentRed, tpal)
	end)
	H.attachTooltip(kpis[2], function(tip)
		local sl = state.lastSlice
		local tpal = H.getTooltipPal()
		local gCol = H.tooltipGold(tpal)
		tip:AddLine("Active Lots (Auction Listings)", gCol[1], gCol[2], gCol[3])
		if not (sl and sl.hasData) then
			H.addColorRow(tip, tpal.accentOrange, "Status:", "No Realm Market Data", tpal.accentOrange, tpal)
			tip:AddLine("Run an AH scan or sync MerchantMaster_Snapshots to populate this metric.", 0.78, 0.82, 0.88, true)
			return
		end
		local cur = sl.cur or {}
		H.addColorRow(tip, tpal.accentOrange, "Lots on AH:", H.formatInt(cur.lots or 0), nil, tpal)
		H.addColorRow(tip, tpal.textSecondary, "Same Hour (7d):", string.format("%s (z %+.2f)", tostring(cur.sReg or "Normal"), cur.sZH or 0), nil, tpal)
		H.addColorRow(tip, tpal.accentBlue, "vs 7-Day Baseline:", string.format("%+.2f", cur.sZ7 or 0), nil, tpal)
		tip:AddLine("Counts individual auction listings (NOT total item units or online players).", 0.78, 0.82, 0.88, true)
	end)
	H.attachTooltip(kpis[3], function(tip)
		local sl = state.lastSlice
		local tpal = H.getTooltipPal()
		local gCol = H.tooltipGold(tpal)
		tip:AddLine("Estimated Sales Speed (Per Hour)", gCol[1], gCol[2], gCol[3])
		if not (sl and sl.hasData) then
			H.addColorRow(tip, tpal.accentOrange, "Status:", "No Realm Market Data", tpal.accentOrange, tpal)
			tip:AddLine("Run an AH scan or sync MerchantMaster_Snapshots to populate this metric.", 0.78, 0.82, 0.88, true)
			return
		end
		if sl.isFallback then
			H.addColorRow(tip, tpal.accentOrange, "Est. Units Sold / Hr:", "Live Scan (needs Snapshots)", tpal.accentOrange, tpal)
			tip:AddLine("Live AH Scan holds a single snapshot. Sync MerchantMaster_Snapshots to estimate hourly sales velocity.", 0.78, 0.82, 0.88, true)
			return
		end
		local cur = sl.cur or {}
		H.addColorRow(tip, tpal.accentGreen, "Est. Units Sold / Hr:", H.formatRate(cur.vel or 0), nil, tpal)
		H.addColorRow(tip, tpal.accentBlue, "Distinct Items Moving:", H.formatInt(cur.mov or 0), nil, tpal)
		H.addColorRow(tip, tpal.accentOrange, "vs This Hour (7d):", string.format("%s (z %+.2f)", tostring(cur.vReg or "Normal"), cur.vZH or 0), nil, tpal)
		tip:AddLine("Estimated from hourly Blizzard AH snapshots (counting partial stack shrinks, filtering high-price cancels and 2h/30m natural expiries; rolling 30d history updates forward as new polls arrive).", 0.78, 0.82, 0.88, true)
	end)
	H.attachTooltip(kpis[4], function(tip)
		local sl = state.lastSlice
		local tpal = H.getTooltipPal()
		local gCol = H.tooltipGold(tpal)
		tip:AddLine("Market Mood (Who Has the Advantage)", gCol[1], gCol[2], gCol[3])
		if not (sl and sl.hasData) then
			H.addColorRow(tip, tpal.accentOrange, "Status:", "No Realm Market Data", tpal.accentOrange, tpal)
			tip:AddLine("Run an AH scan or sync MerchantMaster_Snapshots to populate this metric.", 0.78, 0.82, 0.88, true)
			return
		end
		local cur = sl.cur or {}
		local mCol = select(1, H.moodColor(tpal, cur.mood, cur.mLbl))
		local pMood = H.plainMoodText(cur.mood, cur.mLbl)
		H.addColorRow(tip, mCol, "Current Mood:", string.format("%s (%+.2f)", pMood, cur.mood or 0), mCol, tpal)
		H.addColorRow(tip, tpal.accentBlue, "Total AH Action / Hr:", sl.isFallback and "Live Scan (needs Snapshots)" or H.formatRate(cur.act or 0), nil, tpal)
		H.addColorRow(tip, tpal.accentGreen, "Green (Buyer's Market):", "Good to BUY - prices low, heavy stock.", nil, tpal)
		H.addColorRow(tip, tpal.accentRed, "Red (Seller's Market):", "Good to SELL - prices high, scarce stock.", nil, tpal)
	end)

	-- Row 4: Body Canvas
	local body = CreateFrame("Frame", nil, root)
	body:SetPoint("TOPLEFT", kpiRow, "BOTTOMLEFT", 0, -6)
	body:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)

	local studioBox = CreateFrame("Frame", nil, body)
	studioBox:SetAllPoints(body)
	local studioTop = chartApi.CreateLineChart(studioBox, 700, 260, { title = "Price Index & Usual Price Range", studioAccent = true, deferThemeRedraw = true })
	local studioBot = chartApi.CreateBarChart(studioBox, 700, 170, { title = "Total AH Action / Hr", studioAccent = "gold", deferThemeRedraw = true })

	local cycleBox = CreateFrame("Frame", nil, body)
	cycleBox:SetAllPoints(body)
	cycleBox:Hide()
	local cycleTop = chartApi.CreateLineChart(cycleBox, 700, 260, { title = "Hourly Pattern (00:00 - 23:00)", studioAccent = true, deferThemeRedraw = true })
	local cycleBot = chartApi.CreateBarChart(cycleBox, 700, 170, { title = "Hourly Listing Flow", studioAccent = "gold", deferThemeRedraw = true })

	local invBox = CreateFrame("Frame", nil, body)
	invBox:SetAllPoints(body)
	invBox:Hide()
	local invTop = chartApi.CreateLineChart(invBox, 700, 260, { title = "Price vs Stock Shortage", studioAccent = true, deferThemeRedraw = true })
	local invBot = chartApi.CreateBarChart(invBox, 700, 170, { title = "Buyer vs Seller Meter", studioAccent = "gold", deferThemeRedraw = true })

	local cmpBox = CreateFrame("Frame", nil, body)
	cmpBox:SetAllPoints(body)
	cmpBox:Hide()
	local cmpLine = chartApi.CreateLineChart(cmpBox, 700, 220, { title = "Category Race (Both Start at 100)", studioAccent = true, deferThemeRedraw = true })
	local cmpTable = H.makeStudioCard(cmpBox, "cardBg", "gold")

	local cmpHdr = cmpTable:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cmpHdr:SetPoint("TOPLEFT", 12, -8)
	cmpHdr:SetPoint("TOPRIGHT", -12, -8)
	cmpHdr:SetJustifyH("LEFT")
	cmpHdr:SetWordWrap(false)
	H.safeFont(cmpHdr, 10, "semibold")
	cmpHdr:SetText("CATEGORY PULSE (CLICK ANY ROW TO FILTER)")

	local cmpCols = {
		{ title = "Category", w = 136, align = "LEFT" },
		{ title = "Price Idx", w = 78, align = "RIGHT" },
		{ title = "7d Trend", w = 72, align = "RIGHT" },
		{ title = "Lots", w = 88, align = "RIGHT" },
		{ title = "Sold/h", w = 72, align = "RIGHT" },
		{ title = "Action/h", w = 72, align = "RIGHT" },
		{ title = "Market Mood", w = 120, align = "RIGHT" },
	}
	local cmpHdrCells = {}
	for ci, col in ipairs(cmpCols) do
		local hfs = cmpTable:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		H.safeFont(hfs, 10, "semibold")
		hfs:SetJustifyH(col.align)
		hfs:SetWordWrap(false)
		hfs:SetText(col.title)
		cmpHdrCells[ci] = hfs
	end

	local cmpRows = {}
	for ri = 1, 7 do
		local rb = CreateFrame("Button", nil, cmpTable)
		rb:SetHeight(24)
		if rb.SetPushedTextOffset then rb:SetPushedTextOffset(0, 0) end
		local rBg = rb:CreateTexture(nil, "BACKGROUND", nil, 0)
		rBg:SetAllPoints(rb)
		rb._bgTex = rBg
		local rSw = rb:CreateTexture(nil, "ARTWORK", nil, 1)
		rSw:SetSize(8, 8)
		rb._swatchTex = rSw
		local rHl = rb:CreateTexture(nil, "HIGHLIGHT")
		rHl:SetAllPoints(rb)
		rHl:SetColorTexture(1, 1, 1, 0.07)
		rb._hlTex = rHl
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
			local tpal = H.getTooltipPal()
			local cur = row.cur or {}
			local rc = rb._rowColor or tpal.accentBlue
			local mc = select(1, H.moodColor(tpal, cur.mood, cur.mLbl))
			local chgLabel = (state.zoomKey == "24h" and "24h Chg:") or (state.zoomKey == "30d" and "30d Chg:") or "7d Chg:"
			local chgVal = row.windowChgPct
			local chgTxt = (chgVal ~= nil) and string.format("%+.1f%%", chgVal) or "-"
			local chgCol = (chgVal == nil) and (tpal.textMuted or tpal.textSecondary)
				or ((chgVal <= -0.1) and tpal.accentGreen or ((chgVal >= 0.1) and tpal.accentRed or tpal.textSecondary))
			tip:AddLine(H.swatch(rc) .. tostring(row.segLabel or "Category"), rc[1], rc[2], rc[3])
			if row.hasData == false then
				H.addColorRow(tip, tpal.textMuted, "Status:", "No Data", tpal.textMuted, tpal)
			else
				H.addColorRow(tip, tpal.accentBlue, "Price Index:", string.format("%.1f (%s)", cur.idx or 100, tostring(cur.pReg or "Normal")), nil, tpal)
				H.addColorRow(tip, chgCol, chgLabel, chgTxt, nil, tpal)
				H.addColorRow(tip, tpal.accentOrange, "Active Lots:", H.formatInt(cur.lots or 0), nil, tpal)
				H.addColorRow(tip, tpal.accentGreen, "Sold / Action /h:", string.format("%s/h  |  %s/h", H.formatRate(cur.vel or 0), H.formatRate(cur.act or 0)), nil, tpal)
				H.addColorRow(tip, mc, "Market Mood:", string.format("%s (%s)", H.plainMoodText(cur.mood, cur.mLbl), H.formatSignedNum(cur.mood)), mc, tpal)
			end
		end)
		cmpRows[ri] = rb
	end

	local deckBox = CreateFrame("Frame", nil, body)
	deckBox:SetAllPoints(body)
	deckBox:Hide()
	local deckPrice = chartApi.CreateLineChart(deckBox, 360, 200, { title = "1. Price Index", studioAccent = true, deferThemeRedraw = true })
	local deckLots = chartApi.CreateLineChart(deckBox, 360, 200, { title = "2. Active Lots (AH Stock)", studioAccent = "gold", deferThemeRedraw = true })
	local deckVel = chartApi.CreateLineChart(deckBox, 360, 200, { title = "3. Est. Sold / Hr", studioAccent = "gold", deferThemeRedraw = true })
	local deckAct = chartApi.CreateBarChart(deckBox, 360, 200, { title = "4. Total AH Action / Hr", studioAccent = "gold", deferThemeRedraw = true })
	local deckList = { deckPrice, deckLots, deckVel, deckAct }

	local function makeDeckHover(src)
		return function(fracOrNil)
			if state.syncing then return end
			state.syncing = true
			H.syncHoverPeers(deckList, src, fracOrNil)
			state.syncing = false
		end
	end
	local function makePairHover(peer)
		return function(fracOrNil)
			if state.syncing then return end
			state.syncing = true
			if peer and peer.SetHoverFraction then peer:SetHoverFraction(fracOrNil) end
			state.syncing = false
		end
	end

	root._studioTop, root._studioBot = studioTop, studioBot
	root._cycleTop, root._cycleBot = cycleTop, cycleBot
	root._invTop, root._invBot = invTop, invBot
	root._pairTop, root._pairBot = studioTop, studioBot
	root._cmpLine, root._cmpRows, root._cmpTable, root._cmpHdrCells = cmpLine, cmpRows, cmpTable, cmpHdrCells
	root._deckCharts = deckList
	root._viewBtns, root._segBtns, root._zoomBtns = viewBtns, segBtns, zoomBtns
	root._kpis = kpis
	root._helpBtn = helpBtn
	root._freshBtn = freshBtn
	root._vsBtn = vsBtn
	root._viewBar = viewBar
	root._H = H

	local function setPillSize(btn, bw, bh)
		btn:SetSize(bw, bh)
		if btn.fs and btn.fs.SetWidth then
			btn.fs:SetWidth(math.max(12, bw - 8))
		end
	end

	local function layoutBars(barW)
		local w = math.max(100, tonumber(barW) or 880)
		local gap = (w < 840) and 2 or 4
		local rightPad = 8
		local freshGap = (w < 640) and 4 or 6
		local fw = (w < 460) and 56 or ((w < 620) and 76 or ((w < 800) and 92 or 124))
		freshBtn:SetSize(fw, 22)
		freshBtn:ClearAllPoints()
		freshBtn:SetPoint("RIGHT", viewBar, "RIGHT", -rightPad, 0)

		local zoomShrink = (w < 620) and 0.72 or ((w < 820) and 0.88 or 1.0)
		local minZoomW = (w < 620) and 26 or 30
		local rightUsed = rightPad + fw
		local rightAnchor = freshBtn
		for i = #mod.ZOOMS, 1, -1 do
			local b = zoomBtns[i]
			local bw = math.max(minZoomW, math.floor((b._idealWidth or 38) * zoomShrink))
			local offset = (i == #mod.ZOOMS) and freshGap or gap
			setPillSize(b, bw, 22)
			b:ClearAllPoints()
			b:SetPoint("RIGHT", rightAnchor, "LEFT", -offset, 0)
			rightUsed = rightUsed + offset + bw
			rightAnchor = b
		end

		local compactHelp = (w < 840)
		helpBtn.fs:SetText(compactHelp and "? Guide" or "? How it works")
		local hw = (w < 620) and 54 or (compactHelp and 64 or math.max(98, helpBtn._idealWidth or 104))
		local helpGap = gap + 2
		setPillSize(helpBtn, hw, 22)
		helpBtn:ClearAllPoints()
		helpBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -helpGap, 0)
		rightUsed = rightUsed + helpGap + hw

		local rawViewSum = 0
		for i = 1, #mod.VIEWS do
			rawViewSum = rawViewSum + (viewBtns[i]._idealWidth or 84)
		end
		local availViewW = math.max(40, (w - rightUsed) - 8 - (gap + 2) - ((#mod.VIEWS - 1) * gap))
		local viewScale = math.min(1.0, availViewW / math.max(1, rawViewSum))
		local minViewW = math.min(44, math.floor(availViewW / math.max(1, #mod.VIEWS)))
		local viewWidths, sumViewW = {}, 0
		for i = 1, #mod.VIEWS do
			local bw = math.max(minViewW, math.floor((viewBtns[i]._idealWidth or 84) * viewScale))
			viewWidths[i] = bw
			sumViewW = sumViewW + bw
		end
		if sumViewW > availViewW and sumViewW > 0 then
			local shrink = availViewW / sumViewW
			for i = 1, #mod.VIEWS do
				viewWidths[i] = math.max(16, math.floor(viewWidths[i] * shrink))
			end
		end
		local vx = 8
		for i = 1, #mod.VIEWS do
			local b = viewBtns[i]
			local bw = viewWidths[i]
			setPillSize(b, bw, 22)
			b:ClearAllPoints()
			b:SetPoint("LEFT", viewBar, "LEFT", vx, 0)
			vx = vx + bw + gap
		end

		local vsShown = (state.viewKey == "compare")
		local vsIdeal = vsBtn._idealWidth or 122
		local vsW = vsShown and ((w < 620) and math.min(88, vsIdeal) or math.max(72, math.min(148, vsIdeal))) or 0
		if vsShown then
			setPillSize(vsBtn, vsW, 20)
			vsBtn:ClearAllPoints()
			vsBtn:SetPoint("RIGHT", segBar, "RIGHT", -8, 0)
		end
		local rawSegSum = 0
		for i = 1, #mod.SEGMENTS do
			rawSegSum = rawSegSum + (segBtns[i]._idealWidth or 68)
		end
		local segRightPad = vsShown and (vsW + 12) or 8
		local availSegW = math.max(60, w - 8 - segRightPad - ((#mod.SEGMENTS - 1) * gap))
		local segScale = math.min(1.0, availSegW / math.max(1, rawSegSum))
		local minSegW = math.min(36, math.floor(availSegW / math.max(1, #mod.SEGMENTS)))
		local segWidths, sumSegW = {}, 0
		for i = 1, #mod.SEGMENTS do
			local bw = math.max(minSegW, math.floor((segBtns[i]._idealWidth or 68) * segScale))
			segWidths[i] = bw
			sumSegW = sumSegW + bw
		end
		if sumSegW > availSegW and sumSegW > 0 then
			local shrink = availSegW / sumSegW
			for i = 1, #mod.SEGMENTS do
				segWidths[i] = math.max(16, math.floor(segWidths[i] * shrink))
			end
		end
		local sx = 8
		for i = 1, #mod.SEGMENTS do
			local b = segBtns[i]
			local bw = segWidths[i]
			setPillSize(b, bw, 20)
			b:ClearAllPoints()
			b:SetPoint("LEFT", segBar, "LEFT", sx, 0)
			sx = sx + bw + gap
		end
		state.layoutBarsW = w
		state.layoutBarsCompare = vsShown
		state.layoutBarsCmpSeg = vsShown and state.cmpSegKey or nil
	end

	local function paintControls()
		local pal = H.getPal()
		local t = H.T()
		local isLight = pal.mode == "light"
		local custom = t and t.IsCustomSkin and t.IsCustomSkin()
		if custom and not isLight then
			studioCanvasBg:SetColorTexture(0.006, 0.010, 0.014, 0.36)
			studioCanvasBg:Show()
		else
			studioCanvasBg:Hide()
		end
		H.paintStudioCard(viewBar, pal, "gold")
		H.paintStudioCard(segBar, pal, "gold")
		H.paintStudioCard(cmpTable, pal, "gold")
		local blueCol = H.resolveBlue(pal)
		for _, vDef in ipairs(mod.VIEWS) do
			H.stylePillButton(viewBtns[vDef.key], vDef.key == state.viewKey, blueCol)
		end
		for _, zDef in ipairs(mod.ZOOMS) do
			H.stylePillButton(zoomBtns[zDef.key], zDef.key == state.zoomKey, pal.gold or pal.accentOrange)
		end
		for _, sDef in ipairs(mod.SEGMENTS) do
			H.stylePillButton(segBtns[sDef.key], sDef.key == state.segKey, pal.accentGreen)
		end
		H.stylePillButton(helpBtn, root._guideModal and root._guideModal:IsShown(), pal.gold or pal.accentOrange)
		vsBtn:SetShown(state.viewKey == "compare")
		if vsBtn:IsShown() then
			H.updateVsBtnIdealWidth(vsBtn, mod.SEG_LABELS[state.cmpSegKey] or "Consumables")
			H.stylePillButton(vsBtn, true, pal.accentPurple or pal.accentOrange)
		end
		local mc = pal.textMuted or pal.textSecondary
		freshFs:SetTextColor(mc[1], mc[2], mc[3], 1.0)
	end

	local kpiCardAccents = { "blue", "orange", "green", "blue" }
	local function paintKpis(sl)
		local pal = H.getPal()
		if not (sl and sl.hasData) then
			local muted = pal.textMuted or pal.textSecondary
			for i = 1, 4 do
				H.paintStudioCard(kpis[i], pal, "neutral")
				kpis[i].titleFs:SetTextColor(muted[1], muted[2], muted[3], 1.0)
				kpis[i].valFs:SetText(i == 1 and "No Data" or "-")
				kpis[i].valFs:SetTextColor(muted[1], muted[2], muted[3], 1.0)
				kpis[i].subFs:SetText(i == 1 and "Run AH scan or sync snapshots" or "-")
				kpis[i].subFs:SetTextColor(muted[1], muted[2], muted[3], 1.0)
			end
			return
		end
		local cur = sl.cur or {}
		local isFb = sl and sl.isFallback
		local pCol = select(1, H.moodColor(pal, nil, cur.pReg))
		local sCol = select(1, H.moodColor(pal, nil, cur.sReg))
		local vCol = select(1, H.moodColor(pal, nil, cur.vReg))
		local mCol, mAccent = H.moodColor(pal, cur.mood, cur.mLbl)
		kpiCardAccents[4] = mAccent
		for i = 1, 4 do
			H.paintStudioCard(kpis[i], pal, kpiCardAccents[i])
			local mc = pal.textMuted or pal.textSecondary
			local sc = pal.textSecondary or pal.text
			kpis[i].titleFs:SetTextColor(mc[1], mc[2], mc[3], 1.0)
			kpis[i].subFs:SetTextColor(sc[1], sc[2], sc[3], sc[4] or 1.0)
		end
		local fbAllTag = sl.fallbackToAll and " | All Realm" or ""
		kpis[1].valFs:SetText(string.format("%.1f", cur.idx or 100))
		kpis[1].valFs:SetTextColor(pCol[1], pCol[2], pCol[3], 1.0)
		kpis[1].subFs:SetText((isFb and string.format("%s | Live Scan", tostring(cur.pReg or "Normal"))
			or string.format("%s | z %s (7d hr)", tostring(cur.pReg or "Normal"), H.formatSignedNum(cur.pZH, "%+.1f"))) .. fbAllTag)

		kpis[2].valFs:SetText(H.formatInt(cur.lots or 0))
		kpis[2].valFs:SetTextColor(sCol[1], sCol[2], sCol[3], 1.0)
		kpis[2].subFs:SetText(isFb and string.format("%s | Live Scan", tostring(cur.sReg or "Normal"))
			or string.format("%s | z %s (7d hr)", tostring(cur.sReg or "Normal"), H.formatSignedNum(cur.sZH, "%+.1f")))

		if isFb then
			local muted = pal.textMuted or pal.textSecondary
			kpis[3].valFs:SetText("-")
			kpis[3].valFs:SetTextColor(muted[1], muted[2], muted[3], 1.0)
			kpis[3].subFs:SetText("Live Scan (needs Snapshots)")
		else
			kpis[3].valFs:SetText(H.formatRate(cur.vel or 0) .. "/h")
			kpis[3].valFs:SetTextColor(vCol[1], vCol[2], vCol[3], 1.0)
			kpis[3].subFs:SetText(string.format("%s | %d items selling", tostring(cur.vReg or "Normal"), cur.mov or 0))
		end

		kpis[4].valFs:SetText(H.plainMoodText(cur.mood, cur.mLbl))
		kpis[4].valFs:SetTextColor(mCol[1], mCol[2], mCol[3], 1.0)
		kpis[4].subFs:SetText(isFb and string.format("Live Scan | %s", H.formatSignedNum(cur.mood))
			or string.format("AH Action %s/h | %s", H.formatRate(cur.act or 0), H.formatSignedNum(cur.mood)))
	end

	local function layoutCmpTable(w, h)
		if w <= 0 or h <= 0 then return end
		local innerW = math.max(240, w - 24)
		local totalNominal = 0
		for ci = 1, #cmpCols do totalNominal = totalNominal + cmpCols[ci].w end
		local colScale = (innerW < totalNominal) and (innerW / math.max(1, totalNominal)) or 1.0
		local colWidths = {}
		local fixedW = 0
		for ci = 2, #cmpCols do
			local cw = math.max(32, math.floor(cmpCols[ci].w * colScale))
			colWidths[ci] = cw
			fixedW = fixedW + cw
		end
		colWidths[1] = math.max(64, innerW - fixedW)
		if (colWidths[1] + fixedW) > innerW then
			local over = (colWidths[1] + fixedW) - innerW
			for ci = #cmpCols, 2, -1 do
				if over <= 0 then break end
				local take = math.min(over, math.max(0, colWidths[ci] - 28))
				colWidths[ci] = colWidths[ci] - take
				over = over - take
			end
		end
		local colX = {}
		local x = 12
		for ci = 1, #cmpCols do
			local cw = colWidths[ci]
			colX[ci] = { x = x, w = cw }
			cmpHdrCells[ci]:ClearAllPoints()
			cmpHdrCells[ci]:SetPoint("TOPLEFT", cmpTable, "TOPLEFT", x, -24)
			cmpHdrCells[ci]:SetWidth(cw)
			x = x + cw
		end
		local rowH = math.max(12, math.min(26, math.floor((h - 42) / 7)))
		for ri, rb in ipairs(cmpRows) do
			rb:ClearAllPoints()
			rb:SetPoint("TOPLEFT", cmpTable, "TOPLEFT", 6, -(38 + (ri - 1) * rowH))
			rb:SetPoint("TOPRIGHT", cmpTable, "TOPRIGHT", -6, -(38 + (ri - 1) * rowH))
			rb:SetHeight(math.max(10, rowH - 2))
			rb._swatchTex:ClearAllPoints()
			rb._swatchTex:SetPoint("LEFT", rb, "LEFT", 6, 0)
			for ci = 1, #cmpCols do
				rb.cells[ci]:ClearAllPoints()
				if ci == 1 then
					rb.cells[ci]:SetPoint("LEFT", rb._swatchTex, "RIGHT", 6, 0)
					rb.cells[ci]:SetWidth(math.max(44, colX[ci].w - 14))
				else
					rb.cells[ci]:SetPoint("LEFT", rb, "LEFT", colX[ci].x - 6, 0)
					rb.cells[ci]:SetWidth(colX[ci].w)
				end
			end
		end
	end

	local function resolveBucket(vk)
		if vk == "compare" then return "cmp" end
		if vk == "deck" then return "deck" end
		if vk == "cycle" then return "cycle" end
		if vk == "inversion" then return "inversion" end
		return "studio"
	end

	local function cancelDeckResizeTimer()
		state.deckResizeSeq = (state.deckResizeSeq or 0) + 1
		state.deckResizePending = false
	end

	local function scheduleDeckResizeRender()
		state.deckRenderGen = (state.deckRenderGen or 0) + 1
		state.deckInFlight = false
		state.deckPendingSig = nil
		state.deckPendingSliceRef = nil
		state.renderSig.deck = nil
		state.dirtyDeck = true
		local timerMod = _G.C_Timer
		if type(timerMod) == "table" and type(timerMod.After) == "function" then
			state.deckResizeSeq = (state.deckResizeSeq or 0) + 1
			local mySeq = state.deckResizeSeq
			state.deckResizePending = true
			timerMod.After(0.08, function()
				if mySeq ~= state.deckResizeSeq then return end
				state.deckResizePending = false
				if resolveBucket(state.viewKey) ~= "deck" or not isFrameVisible(root) then
					if resolveBucket(state.viewKey) == "deck" then
						state.dirtyDeck = true
					end
					return
				end
				state.dirtyDeck = false
				root:Refresh(false)
			end)
		else
			state.deckResizePending = false
			state.dirtyDeck = false
			root:Refresh(false)
		end
	end

	function root:Layout(width, height, skipRedraw)
		local w = tonumber(width) or (self.GetWidth and self:GetWidth()) or 880
		local h = tonumber(height) or (self.GetHeight and self:GetHeight()) or 580
		if w < 100 or h < 100 then return end
		local bucket = resolveBucket(state.viewKey)
		local isCmp = (state.viewKey == "compare")
		local cmpSegTag = isCmp and state.cmpSegKey or nil
		local sizeChanged = (math.abs(w - state.lastW) >= 2 or math.abs(h - state.lastH) >= 2)
		local barsNeedLayout = (math.abs(w - (state.layoutBarsW or 0)) >= 2)
			or (state.layoutBarsCompare ~= isCmp)
			or (state.layoutBarsCmpSeg ~= cmpSegTag)
		if not sizeChanged and not state.layoutDirty[bucket] and not barsNeedLayout then
			return
		end
		if sizeChanged then
			state.layoutDirty.studio = true
			state.layoutDirty.cycle = true
			state.layoutDirty.cmp = true
			state.layoutDirty.deck = true
			state.layoutDirty.inversion = true
		end
		state.lastW, state.lastH = w, h
		if barsNeedLayout then
			layoutBars(w)
		end

		if sizeChanged or not state.kpisLaidOut then
			local cardW = math.max(80, math.floor((w - 18) / 4))
			local lastW = math.max(cardW, w - 18 - (cardW * 3))
			for i = 1, 4 do
				kpis[i]:ClearAllPoints()
				kpis[i]:SetPoint("TOPLEFT", kpiRow, "TOPLEFT", (i - 1) * (cardW + 6), 0)
				kpis[i]:SetSize((i == 4) and lastW or cardW, 54)
			end
			state.kpisLaidOut = true
		end

		if not state.layoutDirty[bucket] then return end
		local bodyH = math.max(160, h - 132)
		if bucket == "cmp" then
			local availH = math.max(154, bodyH - 6)
			local cmpBotH = math.max(126, math.floor(availH * 0.46))
			local cmpTopH = math.max(28, availH - cmpBotH)
			cmpBotH = math.max(126, availH - cmpTopH)
			cmpLine:ClearAllPoints()
			cmpLine:SetPoint("TOPLEFT", cmpBox, "TOPLEFT", 0, 0)
			cmpLine:Layout(w, cmpTopH, skipRedraw)
			cmpTable:ClearAllPoints()
			cmpTable:SetPoint("TOPLEFT", cmpLine, "BOTTOMLEFT", 0, -6)
			cmpTable:SetSize(w, cmpBotH)
			layoutCmpTable(w, cmpBotH)
			state.layoutDirty.cmp = false
		elseif bucket == "deck" then
			local qw = math.max(140, math.floor((w - 6) / 2))
			local qw2 = math.max(140, (w - 6) - qw)
			local qh = math.max(76, math.floor((bodyH - 6) / 2))
			deckPrice:ClearAllPoints(); deckPrice:SetPoint("TOPLEFT", deckBox, "TOPLEFT", 0, 0); deckPrice:Layout(qw, qh, true)
			deckLots:ClearAllPoints(); deckLots:SetPoint("TOPLEFT", deckBox, "TOPLEFT", qw + 6, 0); deckLots:Layout(qw2, qh, true)
			deckVel:ClearAllPoints(); deckVel:SetPoint("TOPLEFT", deckBox, "TOPLEFT", 0, -(qh + 6)); deckVel:Layout(qw, qh, true)
			deckAct:ClearAllPoints(); deckAct:SetPoint("TOPLEFT", deckBox, "TOPLEFT", qw + 6, -(qh + 6)); deckAct:Layout(qw2, qh, true)
			state.layoutDirty.deck = false
			if not skipRedraw then
				if isFrameVisible(self) then
					scheduleDeckResizeRender()
				else
					cancelDeckResizeTimer()
					state.renderSig.deck = nil
					state.dirtyDeck = true
				end
			end
		else
			local topChart, botChart, boxFrame
			if bucket == "cycle" then
				topChart, botChart, boxFrame = cycleTop, cycleBot, cycleBox
			elseif bucket == "inversion" then
				topChart, botChart, boxFrame = invTop, invBot, invBox
			else
				topChart, botChart, boxFrame = studioTop, studioBot, studioBox
			end
			local topH = math.max(96, math.floor((bodyH - 6) * 0.60))
			local botH = math.max(60, (bodyH - 6) - topH)
			topChart:ClearAllPoints()
			topChart:SetPoint("TOPLEFT", boxFrame, "TOPLEFT", 0, 0)
			topChart:Layout(w, topH, skipRedraw)
			botChart:ClearAllPoints()
			botChart:SetPoint("TOPLEFT", topChart, "BOTTOMLEFT", 0, -6)
			botChart:Layout(w, botH, skipRedraw)
			state.layoutDirty[bucket] = false
		end
	end

	local function getNormLots(sl)
		local normLots = sl._normLots
		if normLots then return normLots end
		local pts = sl.points or {}
		normLots = {}
		local lotSum, lotN = 0, 0
		for _, p in ipairs(pts) do lotSum = lotSum + (p.lots or 0); lotN = lotN + 1 end
		local lotMean = (lotN > 0 and lotSum > 0) and (lotSum / lotN) or 1
		for i, p in ipairs(pts) do
			normLots[i] = 100 * ((p.lots or 0) / lotMean)
		end
		sl._normLots = normLots
		return normLots
	end

	local function getActPts(sl, pal)
		local actPts = sl._actPts
		local pts = sl.points or {}
		local precolor = (#pts <= 45)
		if not actPts then
			actPts = {}
			for i, p in ipairs(pts) do
				local dispLbl = p.label or p.day
				actPts[i] = {
					day = dispLbl, label = dispLbl, ts = p.ts, value = p.act,
					newQ = p.newQ, sold = p.sold, canc = p.canc, exp = p.exp, mood = p.mood,
					barColor = precolor and H.moodBarColor(pal, p.mood, 0.90) or nil,
				}
			end
			sl._actPts = actPts
			sl._actPtsPal = precolor and pal or nil
		elseif precolor and sl._actPtsPal ~= pal then
			for i = 1, #actPts do
				actPts[i].barColor = H.moodBarColor(pal, actPts[i].mood, 0.90)
			end
			sl._actPtsPal = pal
		end
		return actPts
	end

	local function getLotPts(sl)
		local lotPts = sl._lotPts
		if lotPts then return lotPts end
		local pts = sl.points or {}
		lotPts = {}
		for i, p in ipairs(pts) do
			lotPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = p.lots, lots = p.lots, lLo = p.lLo, lHi = p.lHi }
		end
		sl._lotPts = lotPts
		return lotPts
	end

	local function getVelPts(sl)
		local velPts = sl._velPts
		if velPts then return velPts end
		local pts = sl.points or {}
		velPts = {}
		for i, p in ipairs(pts) do
			velPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = p.vel, vel = p.vel, mov = p.mov }
		end
		sl._velPts = velPts
		return velPts
	end

	local function getInvPts(sl)
		local invPts = sl._invPts
		if invPts then return invPts end
		local pts = sl.points or {}
		invPts = {}
		for i, p in ipairs(pts) do
			local clampedInv = finiteNum(p.invSup, 100)
			local rawInv = finiteNum(p.rawInvSup, clampedInv)
			invPts[i] = { day = p.day, label = p.label, sortKey = p.sortKey, ts = p.ts, value = clampedInv, lots = p.lots, rawInv = rawInv, invPctVsNorm = p.invPctVsNorm, normLots = p.normLots }
		end
		sl._invPts = invPts
		return invPts
	end

	local function getMoodBars(sl, pal)
		local moodBars = sl._moodBars
		local pts = sl.points or {}
		local precolor = (#pts <= 45)
		if not moodBars then
			moodBars = {}
			for i, p in ipairs(pts) do
				local dispLbl = p.label or p.day
				moodBars[i] = {
					day = dispLbl, label = dispLbl, ts = p.ts, value = p.mood or 0, mood = p.mood,
					barColor = precolor and H.moodBarColor(pal, p.mood, 0.92) or nil,
				}
			end
			sl._moodBars = moodBars
			sl._moodBarsPal = precolor and pal or nil
		elseif precolor and sl._moodBarsPal ~= pal then
			for i = 1, #moodBars do
				moodBars[i].barColor = H.moodBarColor(pal, moodBars[i].mood, 0.92)
			end
			sl._moodBarsPal = pal
		end
		return moodBars
	end

	-- Pre-allocated per-chart option, series, legend, band, color, and callback caches (0 allocs per render)
	local cfg = (function()
		local c = {}
		local function resolveActBarColor(bp)
			return H.moodBarColor(state.activePal or H.getPal(), bp.mood, 0.90)
		end
		local function resolveMoodBarColor(bp)
			return H.moodBarColor(state.activePal or H.getPal(), bp.value, 0.92)
		end

		c.emptySeries = {}
		c.studioBandCol = { 0, 0, 0, 0.16 }
		c.studioStepCol = { 0, 0, 0, 0.82 }
		c.studioBand = { upper = nil, lower = nil, color = c.studioBandCol }
		c.studioStep = { name = "AH Stock (Scaled)", points = nil, independentScale = true, color = c.studioStepCol }
		c.studioTopSeries = { { name = "", colorKey = "blue", points = nil } }
		c.studioTopLegend = {
			{ color = nil, label = "Price Index", shape = "line" },
			{ color = c.studioBandCol, label = "Usual Price Range", shape = "band" },
			{ color = nil, label = "AH Stock (Scaled)", shape = "step" },
			{ color = nil, label = "Cheap Buy Spot", shape = "dot" },
			{ color = nil, label = "High Sell Spot", shape = "dot" },
		}
		c.studioTopOpts = {
			title = "",
			summary = "",
			preserveColor = true,
			preserveOrder = true,
			refLines = REF_100_NORMAL,
			band = c.studioBand,
			stepSeries = c.studioStep,
			zones = nil,
			legend = c.studioTopLegend,
			onHoverFraction = makePairHover(studioBot),
			onZoomRange = H.makePairZoom(state, studioBot),
			formatY = fmtOneDec,
			formatTooltip = function(tip, _, idx, _, _, refPt)
				local pts = state.studioPts
				local pt = refPt or (pts and pts[idx])
				if not pt then return end
				local tpal = H.getTooltipPal()
				tip:AddLine(pt.label or "", tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
				H.addColorRow(tip, tpal.accentBlue, "Price Index (100 = Normal):", string.format("%.1f", pt.idx or 100), nil, tpal)
				H.addColorRow(tip, tpal.accentBlue, "Usual Price Range:", string.format("%.1f .. %.1f", pt.bLo or 100, pt.bHi or 100), nil, tpal)
				H.addColorRow(tip, tpal.accentOrange, "Active Lots (AH Stock):", H.formatInt(pt.lots or 0), nil, tpal)
				H.addColorRow(tip, tpal.accentGreen, "Est. Sold / Hr:", H.formatRate(pt.vel or 0) .. "/h", nil, tpal)
				H.addColorRow(tip, tpal.textSecondary, "Total AH Action / Hr:", H.formatRate(pt.act or 0) .. "/h", nil, tpal)
				if pt.zone == "buy" then
					local bg = tpal.accentGreen
					if pt.zoneIdx ~= nil and (pt.bucketCount or 1) > 1 then
						tip:AddLine(H.swatch(bg) .. string.format("Cheap Buy Spot: %.1f at %s", pt.zoneIdx, tostring(pt.zoneLabel or pt.label or "")), bg[1], bg[2], bg[3])
					else
						tip:AddLine(H.swatch(bg) .. "Cheap Buy Spot (Low price + High stock)", bg[1], bg[2], bg[3])
					end
				elseif pt.zone == "sell" then
					local sr = tpal.accentRed
					if pt.zoneIdx ~= nil and (pt.bucketCount or 1) > 1 then
						tip:AddLine(H.swatch(sr) .. string.format("High Sell Spot: %.1f at %s", pt.zoneIdx, tostring(pt.zoneLabel or pt.label or "")), sr[1], sr[2], sr[3])
					else
						tip:AddLine(H.swatch(sr) .. "High Sell Spot (High price + Thin stock)", sr[1], sr[2], sr[3])
					end
				end
			end,
		}
		c.studioBotLegend = {
			{ color = nil, label = "Good to Buy", shape = "bar" },
			{ color = nil, label = "Balanced", shape = "bar" },
			{ color = nil, label = "Good to Sell", shape = "bar" },
		}
		c.studioBotOpts = {
			title = "",
			summary = "",
			summaryColor = nil,
			aggregate = "avg",
			resolveBarColor = resolveActBarColor,
			legend = c.studioBotLegend,
			onHoverFraction = makePairHover(studioTop),
			onZoomRange = H.makePairZoom(state, studioTop),
			formatY = H.formatRate,
			formatTooltip = formatStudioBotTooltip,
		}

		c.cycleTopSeries = { { name = "Avg Price Index by Hour", colorKey = "blue", points = nil } }
		c.cycleTopLegend = { { color = nil, label = "Avg Price by Hour", shape = "line" } }
		c.cycleTopOpts = {
			title = "",
			summary = "",
			preserveColor = true,
			preserveOrder = true,
			refLines = REF_100_NORMAL,
			legend = c.cycleTopLegend,
			onHoverFraction = makePairHover(cycleBot),
			onZoomRange = H.makePairZoom(state, cycleBot),
			formatY = fmtOneDec,
			formatTooltip = function(tip, _, idx, _, _, refPt)
				local pts = state.cycleLinePts
				local pt = refPt or (pts and pts[idx])
				if not pt then return end
				local tpal = H.getTooltipPal()
				tip:AddLine("Hour " .. (pt.label or "") .. string.format(" (%s, %d samples)", state.zoomKey, pt.count or 0), tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
				if (pt.count or 0) <= 0 or pt.idx == nil then
					H.addColorRow(tip, tpal.textMuted, "Status:", "No samples for this hour", tpal.textMuted, tpal)
				else
					H.addColorRow(tip, tpal.accentBlue, "Avg Price Index:", string.format("%.1f", pt.idx), nil, tpal)
					H.addColorRow(tip, tpal.accentOrange, "Avg Active Lots:", H.formatInt(pt.lots or 0), nil, tpal)
					H.addColorRow(tip, tpal.accentGreen, "Avg Est. Sold / Hr:", H.formatRate(pt.vel or 0), nil, tpal)
				end
			end,
		}
		c.cycleBotLegend = {
			{ color = nil, label = "Sales Leading", shape = "bar" },
			{ color = nil, label = "Balanced", shape = "bar" },
			{ color = nil, label = "Unsold Listings Leading", shape = "bar" },
		}
		c.cycleBotOpts = {
			title = "",
			summary = "Hover any hour for New / Sold / Cancelled / Expired",
			summaryColor = nil,
			legend = c.cycleBotLegend,
			onHoverFraction = makePairHover(cycleTop),
			onZoomRange = H.makePairZoom(state, cycleTop),
			formatY = H.formatRate,
			formatTooltip = formatCycleBotTooltip,
		}

		c.cmpByKey = {}
		c.cmpColorByName = {}
		c.cmpSeriesPool = {
			{ name = "", colorKey = "green", points = nil },
			{ name = "", colorKey = "orange", points = nil },
			{ name = "All Realm", colorKey = "blue", points = nil },
		}
		c.cmpLegendPool = {
			{ color = nil, label = "", shape = "line" },
			{ color = nil, label = "", shape = "line" },
			{ color = nil, label = "All Realm (Baseline)", shape = "line" },
		}
		c.cmpSeries = {}
		c.cmpLegend = {}
		c.cmpLineOpts = {
			title = "",
			preserveColor = true,
			preserveOrder = true,
			refLines = REF_100_START,
			legend = c.cmpLegend,
			formatY = fmtOneDec,
			formatTooltip = function(tip, pointKey, _, maps, lastSeries, refPt)
				local tpal = H.getTooltipPal()
				local colorByName = c.cmpColorByName
				tip:AddLine(tostring((refPt and (refPt.label or refPt.day)) or ""), tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
				for s, ser in ipairs(lastSeries or {}) do
					local found = maps and maps[s] and maps[s][pointKey]
					if found then
						local sc = colorByName[ser.name] or tpal.accentBlue
						H.addColorRow(tip, sc, ser.name or "Category", string.format("%.1f (Actual %.1f)", finiteNum(found.value, 100), finiteNum(found.rawIdx, 100)), nil, tpal)
					end
				end
			end,
		}

		c.deckPriceBandCol = { 0, 0, 0, 0.14 }
		c.deckPriceLegBandCol = { 0, 0, 0, 0.35 }
		c.deckPriceBand = { upper = nil, lower = nil, color = c.deckPriceBandCol }
		c.deckPriceSeries = { { name = "Price Index", colorKey = "blue", points = nil } }
		c.deckPriceLegend = {
			{ color = nil, label = "Price", shape = "line" },
			{ color = c.deckPriceLegBandCol, label = "Usual Range", shape = "band" },
			{ color = nil, label = "Buy Spot", shape = "dot" },
			{ color = nil, label = "Sell Spot", shape = "dot" },
		}
		c.deckPriceOpts = {
			title = "1. Price Index",
			summary = "",
			preserveColor = true,
			preserveOrder = true,
			zones = nil,
			refLines = REF_100_SHORT,
			band = c.deckPriceBand,
			legend = c.deckPriceLegend,
			onHoverFraction = makeDeckHover(deckPrice),
			onZoomRange = H.makeDeckZoom(state, deckList, deckPrice),
			formatY = fmtOneDec,
			formatTooltip = function(tip, _, idx, _, _, refPt)
				local pts = state.deckPts
				local pt = refPt or (pts and pts[idx])
				if not pt then return end
				local tpal = H.getTooltipPal()
				tip:AddLine(pt.label or "", tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
				H.addColorRow(tip, tpal.accentBlue, "Price Index:", string.format("%.1f (Usual %.1f..%.1f)", pt.idx or 100, pt.bLo or 100, pt.bHi or 100), nil, tpal)
				if pt.zone == "buy" then
					local sigTxt = (pt.zoneIdx ~= nil and (pt.bucketCount or 1) > 1)
						and string.format("Cheap Buy Spot (%.1f at %s)", pt.zoneIdx, tostring(pt.zoneLabel or pt.label or ""))
						or "Cheap Buy Spot"
					H.addColorRow(tip, tpal.accentGreen, "Signal:", sigTxt, tpal.accentGreen, tpal)
				elseif pt.zone == "sell" then
					local sigTxt = (pt.zoneIdx ~= nil and (pt.bucketCount or 1) > 1)
						and string.format("High Sell Spot (%.1f at %s)", pt.zoneIdx, tostring(pt.zoneLabel or pt.label or ""))
						or "High Sell Spot"
					H.addColorRow(tip, tpal.accentRed, "Signal:", sigTxt, tpal.accentRed, tpal)
				end
			end,
		}

		c.deckLotsBandCol = { 0, 0, 0, 0.12 }
		c.deckLotsLegBandCol = { 0, 0, 0, 0.35 }
		c.deckLotsBand = { upper = nil, lower = nil, color = c.deckLotsBandCol }
		c.deckLotsSeries = { { name = "Active Lots", colorKey = "orange", points = nil } }
		c.deckLotsLegend = {
			{ color = nil, label = "AH Stock", shape = "line" },
			{ color = c.deckLotsLegBandCol, label = "Usual Stock", shape = "band" },
		}
		c.deckLotsOpts = {
			title = "2. Active Lots (AH Stock)",
			summary = "",
			preserveColor = true,
			preserveOrder = true,
			band = c.deckLotsBand,
			legend = c.deckLotsLegend,
			onHoverFraction = makeDeckHover(deckLots),
			onZoomRange = H.makeDeckZoom(state, deckList, deckLots),
			formatY = H.formatInt,
			formatTooltip = function(tip, _, idx, _, _, refPt)
				local lotPts = state.deckLotPts
				local pt = refPt or (lotPts and lotPts[idx])
				if not pt then return end
				local tpal = H.getTooltipPal()
				tip:AddLine(pt.label or "", tpal.accentOrange[1], tpal.accentOrange[2], tpal.accentOrange[3])
				H.addColorRow(tip, tpal.accentOrange, "Active Lots:", string.format("%s (Usual %s..%s)", H.formatInt(pt.lots or 0), H.formatInt(pt.lLo or 0), H.formatInt(pt.lHi or 0)), nil, tpal)
			end,
		}

		c.deckVelSeries = { { name = "Est. Sold/hr", colorKey = "green", points = nil } }
		c.deckVelLegend = { { color = nil, label = "Est. Sold / Hr", shape = "line" } }
		c.deckVelOpts = {
			title = "3. Est. Sold / Hr",
			summary = "",
			preserveColor = true,
			preserveOrder = true,
			legend = c.deckVelLegend,
			onHoverFraction = makeDeckHover(deckVel),
			onZoomRange = H.makeDeckZoom(state, deckList, deckVel),
			formatY = H.formatRate,
			formatTooltip = function(tip, _, idx, _, _, refPt)
				local velPts = state.deckVelPts
				local pt = refPt or (velPts and velPts[idx])
				if not pt then return end
				local tpal = H.getTooltipPal()
				tip:AddLine(pt.label or "", tpal.accentGreen[1], tpal.accentGreen[2], tpal.accentGreen[3])
				H.addColorRow(tip, tpal.accentGreen, "Est. Sold / Hr:", H.formatRate(pt.vel or 0) .. "/h", nil, tpal)
				H.addColorRow(tip, tpal.accentBlue, "Items Selling:", H.formatInt(pt.mov or 0), nil, tpal)
			end,
		}

		c.deckActLegend = {
			{ color = nil, label = "Good to Buy", shape = "bar" },
			{ color = nil, label = "Balanced", shape = "bar" },
			{ color = nil, label = "Good to Sell", shape = "bar" },
		}
		c.deckActOpts = {
			title = "4. Total AH Action / Hr",
			summary = "",
			aggregate = "avg",
			resolveBarColor = resolveActBarColor,
			legend = c.deckActLegend,
			onHoverFraction = makeDeckHover(deckAct),
			onZoomRange = H.makeDeckZoom(state, deckList, deckAct),
			formatY = H.formatRate,
			formatTooltip = formatDeckActTooltip,
		}

		c.invTopSeries = {
			{ name = "Price Index", colorKey = "blue", points = nil },
			{ name = "Scarcity (UP = Low Stock)", colorKey = "purple", yAxis = "right", points = nil },
		}
		c.invTopLegend = {
			{ color = nil, label = "Price Index (Left)", shape = "line" },
			{ color = nil, label = "Scarcity (Right: UP = Low Stock)", shape = "line" },
		}
		c.invTopOpts = {
			title = "",
			summary = "",
			preserveColor = true,
			preserveOrder = true,
			dualAxis = true,
			refLines = REF_100_NORMAL,
			legend = c.invTopLegend,
			onHoverFraction = makePairHover(invBot),
			onZoomRange = H.makePairZoom(state, invBot),
			formatY = fmtOneDec,
			formatRightY = fmtOneDec,
			formatTooltip = function(tip, pointKey, idx, maps, _, refPt)
				local pts = state.invPts
				local invPts = state.invScarcityPts
				local pt = refPt or (pts and pts[idx])
				local ipt = (maps and maps[2] and maps[2][pointKey]) or (invPts and invPts[idx])
				if not pt then return end
				local tpal = H.getTooltipPal()
				local plottedInv = finiteNum((ipt and ipt.value) or pt.invSup, 100)
				local rawInv = finiteNum((ipt and ipt.rawInv) or pt.rawInvSup or pt.invSup, plottedInv)
				local pctNorm = finiteNum((ipt and ipt.invPctVsNorm) or pt.invPctVsNorm, nil)
				local normLots = finiteNum((ipt and ipt.normLots) or pt.normLots, 0)
				local scarTxt = (math.abs(rawInv - plottedInv) >= 0.05)
					and string.format("%.1f (plotted %.0f)", rawInv, plottedInv)
					or string.format("%.1f (100 = norm)", rawInv)
				local stockTxt = (normLots > 0 and pctNorm ~= nil)
					and string.format("%s lots (%+.0f%% vs %s norm)", H.formatInt(pt.lots or 0), pctNorm, H.formatInt(normLots))
					or (H.formatInt(pt.lots or 0) .. " lots")
				tip:AddLine(pt.label or "", tpal.accentBlue[1], tpal.accentBlue[2], tpal.accentBlue[3])
				H.addColorRow(tip, tpal.accentBlue, "Price Index:", string.format("%.1f", pt.idx or 100), nil, tpal)
				H.addColorRow(tip, tpal.accentPurple, "Scarcity Score:", scarTxt, nil, tpal)
				H.addColorRow(tip, tpal.accentOrange, "Actual AH Stock:", stockTxt, nil, tpal)
			end,
		}
		c.invBotLegend = {
			{ color = nil, label = "Good to Buy (<= -0.15)", shape = "bar" },
			{ color = nil, label = "Balanced", shape = "bar" },
			{ color = nil, label = "Good to Sell (>= +0.15)", shape = "bar" },
		}
		c.invBotOpts = {
			title = "Buyer vs Seller Meter (-1 Good to Buy  /  +1 Good to Sell)",
			summary = "",
			summaryColor = nil,
			aggregate = "mood",
			yMin = -1,
			yMax = 1,
			fixedStep = 0.5,
			minTickStep = 0.5,
			refLines = REF_MOOD_BANDS,
			resolveBarColor = resolveMoodBarColor,
			legend = c.invBotLegend,
			onHoverFraction = makePairHover(invTop),
			onZoomRange = H.makePairZoom(state, invTop),
			formatY = fmtSignedTwoDec,
			formatTooltip = formatInvBotTooltip,
		}
		return c
	end)()

	local function drawDeckPrice()
		local sl = state.deckRenderSl
		local pal = state.deckRenderPal
		if not sl or not pal then return end
		local pts = sl.points or {}
		local blueCol = H.resolveBlue(pal)
		state.deckPts = pts
		setRgbInPlace(cfg.deckPriceBandCol, blueCol)
		setRgbInPlace(cfg.deckPriceLegBandCol, blueCol)
		cfg.deckPriceBand.upper = sl.band.upper
		cfg.deckPriceBand.lower = sl.band.lower
		cfg.deckPriceSeries[1].points = pts
		cfg.deckPriceLegend[1].color = blueCol
		cfg.deckPriceLegend[3].color = pal.accentGreen
		cfg.deckPriceLegend[4].color = pal.accentRed
		cfg.deckPriceOpts.title = sl.fallbackToAll and ("1. Price Index (" .. H.sliceDisplayLabel(sl) .. ")") or "1. Price Index"
		cfg.deckPriceOpts.summary = string.format("%.1f", sl.cur.idx or 100)
		cfg.deckPriceOpts.zones = H.tintZones(sl.zones, pal)
		deckPrice:SetData(cfg.deckPriceSeries, cfg.deckPriceOpts)
	end

	local function drawDeckLots()
		local sl = state.deckRenderSl
		local pal = state.deckRenderPal
		if not sl or not pal then return end
		local lotPts = getLotPts(sl)
		state.deckLotPts = lotPts
		setRgbInPlace(cfg.deckLotsBandCol, pal.accentOrange)
		setRgbInPlace(cfg.deckLotsLegBandCol, pal.accentOrange)
		cfg.deckLotsBand.upper = sl.lotBand.upper
		cfg.deckLotsBand.lower = sl.lotBand.lower
		cfg.deckLotsSeries[1].points = lotPts
		cfg.deckLotsLegend[1].color = pal.accentOrange
		cfg.deckLotsOpts.summary = H.formatInt(sl.cur.lots or 0)
		deckLots:SetData(cfg.deckLotsSeries, cfg.deckLotsOpts)
	end

	local function drawDeckVel()
		local sl = state.deckRenderSl
		local pal = state.deckRenderPal
		if not sl or not pal then return end
		local velPts = getVelPts(sl)
		state.deckVelPts = velPts
		cfg.deckVelSeries[1].points = velPts
		cfg.deckVelLegend[1].color = pal.accentGreen
		cfg.deckVelOpts.summary = H.formatRate(sl.cur.vel or 0) .. "/h"
		deckVel:SetData(cfg.deckVelSeries, cfg.deckVelOpts)
	end

	local function drawDeckAct()
		local sl = state.deckRenderSl
		local pal = state.deckRenderPal
		if not sl or not pal then return end
		local blueCol = H.resolveBlue(pal)
		local actPts = getActPts(sl, pal)
		state.activePal = pal
		cfg.deckActLegend[1].color = pal.accentGreen
		cfg.deckActLegend[2].color = blueCol
		cfg.deckActLegend[3].color = pal.accentRed
		cfg.deckActOpts.summary = H.formatRate(sl.cur.act or 0) .. "/h"
		deckAct:SetData(actPts, cfg.deckActOpts)
	end

	local deckSteps = { drawDeckLots, drawDeckVel, drawDeckAct }

	local function renderStudio(sl, pal)
		local pts = sl.points or {}
		local normLots = getNormLots(sl)
		local blueCol = H.resolveBlue(pal)
		state.activePal = pal
		state.studioPts = pts
		setRgbInPlace(cfg.studioBandCol, blueCol)
		setRgbInPlace(cfg.studioStepCol, pal.accentOrange)
		local dispLbl = H.sliceDisplayLabel(sl)
		cfg.studioTopSeries[1].name = dispLbl .. " Price Index"
		cfg.studioTopSeries[1].points = pts
		cfg.studioBand.upper = sl.band.upper
		cfg.studioBand.lower = sl.band.lower
		cfg.studioStep.points = normLots
		cfg.studioTopLegend[1].color = blueCol
		cfg.studioTopLegend[3].color = pal.accentOrange
		cfg.studioTopLegend[4].color = pal.accentGreen
		cfg.studioTopLegend[5].color = pal.accentRed
		cfg.studioTopOpts.title = dispLbl .. " Price Index & Usual Price Range"
		cfg.studioTopOpts.summary = string.format("Idx %.1f | %s", sl.cur.idx or 100, H.plainMoodText(sl.cur.mood, sl.cur.mLbl))
		cfg.studioTopOpts.zones = H.tintZones(sl.zones, pal)
		studioTop:SetData(cfg.studioTopSeries, cfg.studioTopOpts)

		local barPts = getActPts(sl, pal)
		cfg.studioBotLegend[1].color = pal.accentGreen
		cfg.studioBotLegend[2].color = blueCol
		cfg.studioBotLegend[3].color = pal.accentRed
		cfg.studioBotOpts.title = dispLbl .. " Total AH Action / Hr"
		cfg.studioBotOpts.summary = string.format("Act %s/h | Sold %s/h", H.formatRate(sl.cur.act or 0), H.formatRate(sl.cur.vel or 0))
		cfg.studioBotOpts.summaryColor = pal.textSecondary
		studioBot:SetData(barPts, cfg.studioBotOpts)
	end

	local function renderCycle(sl, pal)
		local profile = mod.GetHourlyCycleProfile(state.segKey, nil, state.zoomKey)
		local blueCol = H.resolveBlue(pal)
		state.activePal = pal
		local activePts, bestBuy, bestSell = getCycleActivePts(profile)
		local hasActive = (#activePts > 0)
		state.cycleLinePts = hasActive and profile or cfg.emptySeries
		local cycleSummary = (bestBuy and bestSell)
			and string.format("Best Buy %s (%.1f) | Best Sell %s (%.1f)", bestBuy.label or "00:00", bestBuy.idx or 100, bestSell.label or "00:00", bestSell.idx or 100)
			or string.format("No hourly samples (%s window)", state.zoomKey)
		cfg.cycleTopSeries[1].points = hasActive and profile or cfg.emptySeries
		cfg.cycleTopLegend[1].color = blueCol
		cfg.cycleTopOpts.title = string.format("%s Hourly Pattern (%s Avg, 00:00 - 23:00)", H.sliceDisplayLabel(sl), state.zoomKey)
		cfg.cycleTopOpts.summary = cycleSummary
		cycleTop:SetData(hasActive and cfg.cycleTopSeries or cfg.emptySeries, cfg.cycleTopOpts)

		local flowBars = getCycleFlowBars(profile, pal)
		cfg.cycleBotLegend[1].color = pal.accentGreen
		cfg.cycleBotLegend[2].color = blueCol
		cfg.cycleBotLegend[3].color = pal.accentOrange
		cfg.cycleBotOpts.title = string.format("Hourly Listing Flow (%s Avg: Sales vs Unsold)", state.zoomKey)
		cfg.cycleBotOpts.summaryColor = pal.textSecondary
		cycleBot:SetData(flowBars, cfg.cycleBotOpts)
	end

	local function renderCompare(pal)
		local rows = mod.GetCompareRows(state.zoomKey)
		local byKey = cfg.cmpByKey
		for k in pairs(byKey) do byKey[k] = nil end
		for _, r in ipairs(rows) do byKey[r.segKey] = r end
		local primary = byKey[state.segKey] or byKey.all
		local peer = byKey[state.cmpSegKey]
		local realmAll = byKey.all
		local blueCol = H.resolveBlue(pal)
		local tpal = H.getTooltipPal()
		state.activePal = pal
		local colorByName = cfg.cmpColorByName
		for k in pairs(colorByName) do colorByName[k] = nil end
		colorByName["All Realm"] = tpal.accentBlue
		if primary then colorByName[primary.segLabel] = tpal.accentGreen end
		if peer then colorByName[peer.segLabel] = tpal.accentOrange end

		local series = cfg.cmpSeries
		local legendItems = cfg.cmpLegend
		local nSer = 0
		if primary and primary.hasData ~= false then
			nSer = nSer + 1
			local sObj = cfg.cmpSeriesPool[1]
			sObj.name = primary.segLabel
			sObj.points = primary.normPoints or {}
			series[nSer] = sObj
			local lObj = cfg.cmpLegendPool[1]
			lObj.color = pal.accentGreen
			lObj.label = primary.segLabel .. " (Selected)"
			legendItems[nSer] = lObj
		end
		if peer and peer ~= primary and peer.hasData ~= false then
			nSer = nSer + 1
			local sObj = cfg.cmpSeriesPool[2]
			sObj.name = peer.segLabel
			sObj.points = peer.normPoints or {}
			series[nSer] = sObj
			local lObj = cfg.cmpLegendPool[2]
			lObj.color = pal.accentOrange
			lObj.label = peer.segLabel .. " (vs)"
			legendItems[nSer] = lObj
		end
		if realmAll and realmAll ~= primary and realmAll ~= peer and realmAll.hasData ~= false then
			nSer = nSer + 1
			local sObj = cfg.cmpSeriesPool[3]
			sObj.points = realmAll.normPoints or {}
			series[nSer] = sObj
			local lObj = cfg.cmpLegendPool[3]
			lObj.color = blueCol
			legendItems[nSer] = lObj
		end
		for trim = nSer + 1, 3 do
			series[trim] = nil
			legendItems[trim] = nil
		end
		local raceTitle
		if nSer >= 3 then
			raceTitle = "Category Race (All Start at 100)"
		elseif nSer == 2 then
			raceTitle = string.format("Category Race: %s vs %s (Both Start at 100)", series[1].name or "Category", series[2].name or "Category")
		else
			raceTitle = string.format("Category Race: %s (Start at 100)", (series[1] and series[1].name) or (primary and primary.segLabel) or "Realm")
		end
		cfg.cmpLineOpts.title = raceTitle
		cmpLine:SetData(series, cfg.cmpLineOpts)
		if cmpHdrCells[3] then
			local chgColTitle = (state.zoomKey == "24h" and "24h Chg") or (state.zoomKey == "30d" and "30d Chg") or "7d Chg"
			cmpHdrCells[3]:SetText(chgColTitle)
		end
		for _, hfs in ipairs(cmpHdrCells) do
			hfs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1.0)
		end
		local hdrCol = H.headerGold(pal)
		cmpHdr:SetTextColor(hdrCol[1], hdrCol[2], hdrCol[3], 1.0)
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
				rb._rowColor = isSel and tpal.accentGreen or (isPeer and tpal.accentOrange or (isBase and tpal.accentBlue or tpal.textMuted))
				rb._swatchTex:SetColorTexture(swCol[1], swCol[2], swCol[3], 1.0)
				local cur = row.cur
				rb._bgTex:SetColorTexture(
					isSel and pal.accentGreen[1] or pal.cardAltBg[1],
					isSel and pal.accentGreen[2] or pal.cardAltBg[2],
					isSel and pal.accentGreen[3] or pal.cardAltBg[3],
					isSel and 0.16 or ((ri % 2 == 0) and 0.35 or 0.14)
				)
				if rb._hlTex then
					if pal.mode == "light" then
						rb._hlTex:SetColorTexture(0, 0, 0, 0.06)
					else
						rb._hlTex:SetColorTexture(1, 1, 1, 0.07)
					end
				end
				if row.hasData == false then
					local muted = pal.textMuted or pal.textSecondary
					rb.cells[1]:SetText(row.segLabel); rb.cells[1]:SetTextColor(muted[1], muted[2], muted[3], 1.0)
					rb.cells[2]:SetText("No Data"); rb.cells[2]:SetTextColor(muted[1], muted[2], muted[3], 1.0)
					for ci = 3, 7 do
						rb.cells[ci]:SetText("-")
						rb.cells[ci]:SetTextColor(muted[1], muted[2], muted[3], 1.0)
					end
				else
					local chgVal = row.windowChgPct
					local chgTxt = (chgVal ~= nil) and string.format("%+.1f%%", chgVal) or "-"
					local shiftCol = (chgVal == nil) and (pal.textMuted or pal.textSecondary)
						or ((chgVal <= -0.1) and pal.accentGreen or ((chgVal >= 0.1) and pal.accentRed or pal.textSecondary))
					local mCol = select(1, H.moodColor(pal, cur.mood, cur.mLbl))
					rb.cells[1]:SetText(row.segLabel); rb.cells[1]:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1.0)
					rb.cells[2]:SetText(string.format("%.1f", cur.idx or 100)); rb.cells[2]:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1.0)
					rb.cells[3]:SetText(chgTxt); rb.cells[3]:SetTextColor(shiftCol[1], shiftCol[2], shiftCol[3], 1.0)
					rb.cells[4]:SetText(H.formatInt(cur.lots or 0)); rb.cells[4]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
					rb.cells[5]:SetText(H.formatRate(cur.vel or 0)); rb.cells[5]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
					rb.cells[6]:SetText(H.formatRate(cur.act or 0)); rb.cells[6]:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1.0)
					rb.cells[7]:SetText(H.plainMoodText(cur.mood, cur.mLbl)); rb.cells[7]:SetTextColor(mCol[1], mCol[2], mCol[3], 1.0)
				end
				rb:Show()
			elseif rb then
				rb:Hide()
			end
		end
	end

	local function renderDeck(sl, pal, wantSig)
		cancelDeckResizeTimer()
		state.deckRenderGen = (state.deckRenderGen or 0) + 1
		local myGen = state.deckRenderGen
		state.activePal = pal
		state.deckRenderSl = sl
		state.deckRenderPal = pal

		drawDeckPrice()
		local timerMod = _G.C_Timer
		if type(timerMod) == "table" and type(timerMod.After) == "function" then
			state.deckInFlight = true
			state.deckPendingSig = wantSig
			state.deckPendingSliceRef = sl
			state.dirtyDeck = false
			state.renderSig.deck = nil
			local function runStep(stepIdx)
				if myGen ~= state.deckRenderGen then
					return
				end
				if state.viewKey ~= "deck" or not isFrameVisible(root) then
					state.deckInFlight = false
					state.deckPendingSig = nil
					state.deckPendingSliceRef = nil
					if state.viewKey == "deck" then
						state.dirtyDeck = true
					end
					return
				end
				deckSteps[stepIdx]()
				if stepIdx < #deckSteps then
					timerMod.After(0, function() runStep(stepIdx + 1) end)
				else
					state.deckInFlight = false
					state.deckPendingSig = nil
					state.deckPendingSliceRef = nil
					state.dirtyDeck = false
					state.renderSig.deck = wantSig
					state.renderSliceRef.deck = sl
				end
			end
			timerMod.After(0, function() runStep(1) end)
			return false
		else
			drawDeckLots()
			drawDeckVel()
			drawDeckAct()
			state.deckInFlight = false
			state.deckPendingSig = nil
			state.deckPendingSliceRef = nil
			state.dirtyDeck = false
			return true
		end
	end

	local function renderInversion(sl, pal)
		local pts = sl.points or {}
		local blueCol = H.resolveBlue(pal)
		local invPts = getInvPts(sl)
		local moodBars = getMoodBars(sl, pal)
		state.activePal = pal
		state.invPts = pts
		state.invScarcityPts = invPts
		cfg.invTopSeries[1].points = pts
		cfg.invTopSeries[2].points = invPts
		cfg.invTopLegend[1].color = blueCol
		cfg.invTopLegend[2].color = pal.accentPurple
		cfg.invTopOpts.title = H.sliceDisplayLabel(sl) .. " Price vs Stock Shortage (Purple Goes UP When Stock Drops)"
		cfg.invTopOpts.summary = string.format("Idx %.1f | Lots %s", sl.cur.idx or 100, H.formatInt(sl.cur.lots or 0))
		invTop:SetData(cfg.invTopSeries, cfg.invTopOpts)

		local summaryMoodCol = select(1, H.moodColor(pal, sl.cur.mood, sl.cur.mLbl))
		cfg.invBotLegend[1].color = pal.accentGreen
		cfg.invBotLegend[2].color = blueCol
		cfg.invBotLegend[3].color = pal.accentRed
		cfg.invBotOpts.summary = string.format("%s (%+.2f)", H.plainMoodText(sl.cur.mood, sl.cur.mLbl), sl.cur.mood or 0)
		cfg.invBotOpts.summaryColor = summaryMoodCol
		invBot:SetData(moodBars, cfg.invBotOpts)
	end

	function root:ToggleGuide()
		if not self._guideModal then
			local modal = H.buildGuideModal(self, mod)
			if modal and modal.HookScript then
				modal:HookScript("OnHide", function()
					state.controlsSig = nil
					if isFrameVisible(root) then
						paintControls()
					else
						local pal = H.getPal()
						H.stylePillButton(helpBtn, false, pal.gold or pal.accentOrange)
					end
				end)
			end
			self._guideModal = modal
		end
		self._guideModal:SetShown(not self._guideModal:IsShown())
		if self._guideModal:IsShown() and self._guideModal._paintModal then
			self._guideModal._paintModal()
		end
		state.controlsSig = nil
		paintControls()
	end

	function root:Refresh(force)
		state.dirtyTheme = false
		local pal = H.getPal()
		local t = H.T()
		local skinKey = (t and t.GetSkin and t.GetSkin()) or "standard"
		local themeSig = tostring(pal.mode or "dark") .. "|" .. tostring(skinKey)
		if force then
			state.renderSig.studio = nil
			state.renderSig.cycle = nil
			state.renderSig.cmp = nil
			state.renderSig.deck = nil
			state.renderSig.inversion = nil
			state.kpiSig = nil
			state.controlsSig = nil
		end
		local guideOpen = (root._guideModal and root._guideModal:IsShown()) and "1" or "0"
		local controlsSig = state.viewKey .. "|" .. state.segKey .. "|" .. state.zoomKey .. "|" .. state.cmpSegKey .. "|" .. themeSig .. "|" .. guideOpen
		if force or state.controlsSig ~= controlsSig then
			paintControls()
			state.controlsSig = controlsSig
		end
		local sl = mod.GetSlice(state.segKey, state.zoomKey)
		state.lastSlice = sl
		local kpiSig = state.segKey .. "|" .. state.zoomKey .. "|" .. themeSig
		if force or state.kpiSig ~= kpiSig or state.kpiSliceRef ~= sl then
			paintKpis(sl)
			state.kpiSig = kpiSig
			state.kpiSliceRef = sl
		end
		local zoomDisabled = (sl.isFallback == true)
		for _, zDef in ipairs(mod.ZOOMS) do
			local zb = zoomBtns[zDef.key]
			if zb then
				if zb.SetEnabled then
					zb:SetEnabled(not zoomDisabled)
				elseif zoomDisabled and zb.Disable then
					zb:Disable()
				elseif not zoomDisabled and zb.Enable then
					zb:Enable()
				end
				if zb.SetAlpha then
					zb:SetAlpha(zoomDisabled and 0.55 or 1.0)
				end
			end
		end
		if not sl.hasData then
			freshFs:SetText("No Data")
		elseif sl.isFallback then
			freshFs:SetText(sl.fallbackToAll and "Live Scan (All)" or "Live Scan (1 pt)")
		else
			local shownCount = #(sl.points or {})
			local rawCount = tonumber(sl.rawPointCount) or shownCount
			local fbTag = sl.fallbackToAll and " | All" or ""
			if rawCount ~= shownCount then
				freshFs:SetText(string.format("%s | %d/%d pts%s", H.formatAge(sl.latestTs or sl.updatedAt), shownCount, rawCount, fbTag))
			else
				freshFs:SetText(string.format("%s | %d pts%s", H.formatAge(sl.latestTs or sl.updatedAt), shownCount, fbTag))
			end
		end
		state.dirtySelection = false
		local bucket = resolveBucket(state.viewKey)
		local wantSig
		if bucket == "cmp" then
			wantSig = state.segKey .. "|" .. state.cmpSegKey .. "|" .. state.zoomKey .. "|" .. themeSig
		else
			wantSig = state.segKey .. "|" .. state.zoomKey .. "|" .. themeSig
		end
		local cw = (self.GetWidth and self:GetWidth()) or 880
		local ch = (self.GetHeight and self:GetHeight()) or 580
		local canLayout = (cw >= 100 and ch >= 100)
		local deckSizeChanged = (bucket == "deck")
			and canLayout
			and (state.layoutDirty.deck or math.abs(cw - state.lastW) >= 2 or math.abs(ch - state.lastH) >= 2)
		local deckAlreadyInFlight = (bucket == "deck")
			and state.deckInFlight == true
			and (not deckSizeChanged)
			and state.deckPendingSig == wantSig
			and state.deckPendingSliceRef == sl
		local needRender = force
			or deckSizeChanged
			or ((not deckAlreadyInFlight) and ((state.renderSig[bucket] ~= wantSig) or (state.renderSliceRef[bucket] ~= sl)))
		studioBox:SetShown(bucket == "studio")
		cycleBox:SetShown(bucket == "cycle")
		invBox:SetShown(bucket == "inversion")
		cmpBox:SetShown(bucket == "cmp")
		deckBox:SetShown(bucket == "deck")
		if bucket == "cycle" then
			root._pairTop, root._pairBot = cycleTop, cycleBot
		elseif bucket == "inversion" then
			root._pairTop, root._pairBot = invTop, invBot
		elseif bucket == "studio" then
			root._pairTop, root._pairBot = studioTop, studioBot
		end
		self:Layout(cw, ch, needRender)
		if bucket ~= "deck" then
			cancelDeckResizeTimer()
			state.deckRenderGen = (state.deckRenderGen or 0) + 1
			state.deckInFlight = false
			state.deckPendingSig = nil
			state.deckPendingSliceRef = nil
		end
		if needRender then
			if bucket == "cycle" then
				renderCycle(sl, pal)
				state.renderSig[bucket] = wantSig
				state.renderSliceRef[bucket] = sl
			elseif bucket == "cmp" then
				renderCompare(pal)
				state.renderSig[bucket] = wantSig
				state.renderSliceRef[bucket] = sl
			elseif bucket == "deck" then
				local syncDone = renderDeck(sl, pal, wantSig)
				if syncDone then
					state.renderSig[bucket] = wantSig
					state.renderSliceRef[bucket] = sl
				end
			elseif bucket == "inversion" then
				renderInversion(sl, pal)
				state.renderSig[bucket] = wantSig
				state.renderSliceRef[bucket] = sl
			else
				renderStudio(sl, pal)
				state.renderSig[bucket] = wantSig
				state.renderSliceRef[bucket] = sl
			end
		end
	end

	function root:SelectView(viewKey)
		viewKey = validViewKey(viewKey)
		if state.viewKey == viewKey and state.lastSlice ~= nil and not state.dirtyTheme and not state.dirtySelection then return end
		state.viewKey = viewKey
		db().realmMarketView = viewKey
		if isFrameVisible(self) then
			self:Refresh(false)
		else
			state.dirtySelection = true
		end
	end

	function root:SelectSegment(segKey)
		segKey = validSegKey(segKey, "all")
		if state.segKey == segKey and state.lastSlice ~= nil and not state.dirtyTheme and not state.dirtySelection then return end
		state.segKey = segKey
		db().realmMarketSeg = segKey
		if state.cmpSegKey == segKey then
			state.cmpSegKey = (segKey == "all") and "consumables" or "all"
			db().realmMarketCompareSeg = state.cmpSegKey
		end
		if isFrameVisible(self) then
			self:Refresh(false)
		else
			state.dirtySelection = true
		end
	end

	function root:SelectZoom(zoomKey)
		zoomKey = validZoomKey(zoomKey)
		if state.zoomKey == zoomKey and state.lastSlice ~= nil and not state.dirtyTheme and not state.dirtySelection then return end
		state.zoomKey = zoomKey
		db().realmMarketZoom = zoomKey
		if isFrameVisible(self) then
			self:Refresh(false)
		else
			state.dirtySelection = true
		end
	end

	function root:GetState()
		return {
			viewKey = state.viewKey,
			segKey = state.segKey,
			zoomKey = state.zoomKey,
			cmpSegKey = state.cmpSegKey,
		}
	end

	function root:IsDirty()
		return (state.dirtyTheme or state.dirtyDeck or state.dirtyLayout or state.dirtySelection or state.deckInFlight
			or (state.renderSig.studio == nil and state.renderSig.deck == nil)) and true or false
	end

	function root:ApplyTheme()
		if isFrameVisible(self) then
			self:Refresh(true)
		else
			state.dirtyTheme = true
			cancelDeckResizeTimer()
			state.deckRenderGen = (state.deckRenderGen or 0) + 1
			state.deckInFlight = false
			state.deckPendingSig = nil
			state.deckPendingSliceRef = nil
			state.renderSig.studio = nil
			state.renderSig.cycle = nil
			state.renderSig.cmp = nil
			state.renderSig.deck = nil
			state.renderSig.inversion = nil
			state.kpiSig = nil
			state.controlsSig = nil
		end
	end

	if root.HookScript then
		root:HookScript("OnShow", function()
			if root._mmSkipOnShowRefresh then return end
			if state.dirtyTheme then
				state.dirtyDeck = false
				state.dirtyLayout = false
				state.dirtySelection = false
				root:Refresh(true)
			elseif state.dirtyDeck or state.dirtyLayout or state.dirtySelection then
				state.dirtyDeck = false
				state.dirtyLayout = false
				state.dirtySelection = false
				root:Refresh(false)
			end
		end)
		root:HookScript("OnHide", function()
			local wasPendingDeck = state.deckInFlight or state.deckResizePending
			cancelDeckResizeTimer()
			state.deckRenderGen = (state.deckRenderGen or 0) + 1
			if wasPendingDeck then
				state.deckInFlight = false
				state.deckPendingSig = nil
				state.deckPendingSliceRef = nil
				state.dirtyDeck = true
				state.renderSig.deck = nil
			end
			if root._guideModal and root._guideModal:IsShown() then
				root._guideModal:Hide()
			end
		end)
		root:HookScript("OnSizeChanged", function(_, w, h)
			if not isFrameVisible(root) then
				state.dirtyLayout = true
				if resolveBucket(state.viewKey) == "deck" then
					state.dirtyDeck = true
				end
				return
			end
			if w and h and (math.abs(w - state.lastW) >= 2 or math.abs(h - state.lastH) >= 2) then
				root:Layout(w, h)
			end
		end)
	end

	local t = H.T()
	if t and t.RegisterWidget then
		t.RegisterWidget(root, function() root:ApplyTheme() end)
	end

	return root
end
