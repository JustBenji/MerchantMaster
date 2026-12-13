-- MerchantMaster UI_DarkmoonTickets.lua
-- Darkmoon Faire Prize Tickets view modeled after Craftsman's Writs:
-- side-by-side Buy AH vs Craft Cost, Prof / Skill rank, built-in Selected-Item Ticket Calculator,
-- Price / Ticket ranking, and Unified Shopping List (+ Buy / + Craft / xN) queueing.
-- Pure ASCII, Lua 5.1 safe (locals <= 150, upvalues <= 40), zero polling handlers,
-- zero runtime frame/region/table allocations on Refresh/Select/Sort/Layout/Hover/RepaintShoppingQty.

local _, ns = ...
ns = ns or {}

local UI = ns.DarkmoonTicketsUI or {}
ns.DarkmoonTicketsUI = UI

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local ipairs, pcall, tsort = ipairs, pcall, table.sort

local C = {
	SUM_H = 36,
	CALC_TOP = -42,
	CALC_H = 68,
	CARD_TOP = -116,
	THEAD_H = 26,
	ROW_H = 24,
	POOL_ROWS = 22,
	SCROLL_W = 10,
	DEFAULT_W = 860,
	DEFAULT_H = 600,
	DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark",
	EMPTY_SIDEBAR = {},
	EMPTY_TBL = {},
	MONEY_OPTS = { section = "table_writs" },
	CLEAR_COL = { 0, 0, 0, 0 },
	HOVER_DARK = { 1, 1, 1, 0.06 },
	HOVER_LIGHT = { 0, 0, 0, 0.05 },
	STRIPE_DARK = { 1, 1, 1, 0.024 },
	STRIPE_LIGHT = { 0, 0, 0, 0.025 },
	SEL_DARK = { 0.22, 0.62, 0.96, 0.14 },
	SEL_LIGHT = { 0.12, 0.46, 0.88, 0.11 },
	HL_HDR_DARK = { 1, 1, 1, 0.05 },
	HL_HDR_LIGHT = { 0, 0, 0, 0.05 },
	HL_BTN_DARK = { 1, 1, 1, 0.14 },
	HL_BTN_LIGHT = { 0, 0, 0, 0.10 },
	WARN_INK_LIGHT = { 0.72, 0.34, 0.00, 1.0 },
	FALLBACK_PAL = {
		mode = "dark",
		text = { 0.94, 0.94, 0.96, 1.0 },
		textSecondary = { 0.72, 0.75, 0.80, 1.0 },
		textMuted = { 0.56, 0.60, 0.66, 1.0 },
		cardBg = { 0.10, 0.11, 0.14, 0.92 },
		inputBg = { 0.07, 0.08, 0.10, 0.95 },
		border = { 1, 1, 1, 0.10 },
		separator = { 1, 1, 1, 0.08 },
		gold = { 1.0, 0.82, 0.20, 1.0 },
		accentGreen = { 0.19, 0.82, 0.35, 1.0 },
		accentBlue = { 0.36, 0.72, 1.0, 1.0 },
		textBlue = { 0.00, 0.40, 0.82, 1.0 },
		accentOrange = { 1.0, 0.58, 0.18, 1.0 },
		cartMainAccent = { 0.54, 0.34, 0.00, 1.0 },
	},
	BADGE_DARK = {
		t5Bg = { 0.14, 0.42, 0.24, 0.42 }, t5Brd = { 0.24, 0.84, 0.44, 0.58 }, t5Txt = { 0.44, 0.96, 0.58, 1.0 },
		tLowBg = { 1.0, 1.0, 1.0, 0.07 }, tLowBrd = { 1.0, 1.0, 1.0, 0.16 }, tLowTxt = { 0.86, 0.88, 0.92, 1.0 },
		petBg = { 0.56, 0.36, 0.94, 0.26 }, petBrd = { 0.72, 0.54, 1.0, 0.55 }, petTxt = { 0.86, 0.76, 1.0, 1.0 },
		craftBg = { 0.16, 0.48, 0.88, 0.34 }, craftBrd = { 0.34, 0.70, 1.0, 0.60 }, craftTxt = { 0.64, 0.86, 1.0, 1.0 },
		buyBg = { 0.78, 0.56, 0.14, 0.26 }, buyBrd = { 0.96, 0.74, 0.28, 0.50 }, buyTxt = { 1.0, 0.86, 0.46, 1.0 },
		qBg = { 0.14, 0.48, 0.26, 0.48 }, qBrd = { 0.28, 0.88, 0.48, 0.68 }, qTxt = { 0.56, 1.0, 0.68, 1.0 },
		actBg = { 1.0, 1.0, 1.0, 0.08 }, actBrd = { 1.0, 1.0, 1.0, 0.20 }, actTxt = { 0.92, 0.94, 0.98, 1.0 },
	},
	BADGE_LIGHT = {
		t5Bg = { 0.08, 0.54, 0.22, 0.15 }, t5Brd = { 0.06, 0.48, 0.18, 0.45 }, t5Txt = { 0.04, 0.42, 0.14, 1.0 },
		tLowBg = { 0, 0, 0, 0.06 }, tLowBrd = { 0, 0, 0, 0.16 }, tLowTxt = { 0.20, 0.22, 0.28, 1.0 },
		petBg = { 0.46, 0.16, 0.82, 0.14 }, petBrd = { 0.46, 0.16, 0.82, 0.45 }, petTxt = { 0.42, 0.12, 0.74, 1.0 },
		craftBg = { 0.00, 0.40, 0.82, 0.14 }, craftBrd = { 0.00, 0.40, 0.82, 0.45 }, craftTxt = { 0.00, 0.34, 0.72, 1.0 },
		buyBg = { 0.74, 0.44, 0.04, 0.14 }, buyBrd = { 0.74, 0.44, 0.04, 0.45 }, buyTxt = { 0.58, 0.32, 0.00, 1.0 },
		qBg = { 0.06, 0.52, 0.22, 0.18 }, qBrd = { 0.06, 0.48, 0.18, 0.52 }, qTxt = { 0.04, 0.42, 0.14, 1.0 },
		actBg = { 0, 0, 0, 0.06 }, actBrd = { 0, 0, 0, 0.18 }, actTxt = { 0.14, 0.16, 0.20, 1.0 },
	},
	-- growWeight distributes extra width smoothly across Item and Money columns on widescreen
	COLUMNS = {
		{ key = "name",             label = "Turn-In Item", w = 160, minW = 128, grow = 42, align = "LEFT",   defaultAsc = true,
		  tip = "Required turn-in item and quantity. Left-click selects into Calculator; Right-click searches AH." },
		{ key = "npcShort",         label = "NPC",          w = 58,  minW = 48,  grow = 4,  align = "LEFT",   defaultAsc = true,
		  tip = "Darkmoon Faire NPC accepting this turn-in." },
		{ key = "profSkillSort",    label = "Prof / Skill", w = 72,  minW = 58,  grow = 6,  align = "LEFT",   defaultAsc = true,
		  tip = "Profession & skill needed to craft yourself (green if your character meets skill/knows recipe)." },
		{ key = "tier",             label = "Tier",         w = 42,  minW = 34,  grow = 0,  align = "CENTER", defaultAsc = true,
		  tip = "T1-T4 cap out at Neutral 500-2,500 rep. T5 repeats endlessly past rep cap. Pet = Jubling quest." },
		{ key = "tickets",          label = "Tix",          w = 40,  minW = 34,  grow = 0,  align = "RIGHT",  defaultAsc = false,
		  tip = "Darkmoon Faire Prize Tickets rewarded per turn-in." },
		{ key = "buyTurnInTotal",   label = "Buy AH",       w = 68,  minW = 52,  grow = 12, align = "RIGHT",  defaultAsc = true,
		  tip = "Option 1: AH buyout cost for one full turn-in stack." },
		{ key = "craftTurnInTotal", label = "Craft Cost",   w = 70,  minW = 52,  grow = 12, align = "RIGHT",  defaultAsc = true,
		  tip = "Option 2: Reagent cost to craft one full turn-in stack (blue when cheaper than AH)." },
		{ key = "mode",             label = "Mode",         w = 48,  minW = 40,  grow = 0,  align = "CENTER", defaultAsc = true,
		  tip = "Active method (Craft vs Buy AH). Click on craftable items with AH prices to toggle; Right-click to reset." },
		{ key = "turnInTotal",      label = "Best Total",   w = 70,  minW = 52,  grow = 12, align = "RIGHT",  defaultAsc = true,
		  tip = "Active turn-in total cost under selected Mode." },
		{ key = "pricePerTicket",   label = "Price / Tix",  w = 74,  minW = 56,  grow = 12, align = "RIGHT",  defaultAsc = true,
		  tip = "Cost per Darkmoon Faire Prize Ticket (Turn-In / Tickets). Lowest is cheapest." },
		{ key = "queued",           label = "+ Shop",       w = 62,  minW = 48,  grow = 0,  align = "CENTER", defaultAsc = false,
		  tip = "Left-click: add 1 turn-in to Shopping List | Right-click: remove 1 | Shift-click: open AH Buyer | Click header to sort." },
	},
	CALC_SOURCE_LABEL = "Darkmoon Tickets",
	CALC_META_CRAFT_SRC = { sourceLabel = "Darkmoon Tickets" },
}

local H = {}
local R = {}

function H.isSecret(v)
	if _G.issecretvalue then
		local ok, res = pcall(_G.issecretvalue, v)
		if ok and res then return true end
	end
	if type(v) == "table" and _G.issecrettable then
		local ok, res = pcall(_G.issecrettable, v)
		if ok and res then return true end
	end
	return false
end

function H.safeNum(v, fb)
	if H.isSecret(v) then return fb end
	local n = tonumber(v)
	if not n or n ~= n or n == math.huge or n == -math.huge then return fb end
	return n
end

function H.clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

function H.isShiftDown()
	if type(_G.IsShiftKeyDown) ~= "function" then return false end
	local ok, v = pcall(_G.IsShiftKeyDown)
	return ok and not H.isSecret(v) and v == true
end

function H.getPalette()
	local T = ns.Theme
	if T and type(T.GetActivePalette) == "function" then
		local p = T.GetActivePalette()
		if type(p) == "table" then return p end
	end
	return C.FALLBACK_PAL
end

function H.isCustomSkin()
	local T = ns.Theme
	return (T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin()) and true or false
end

function H.skinKey()
	local T = ns.Theme
	return (T and type(T.GetSkin) == "function" and T.GetSkin()) or "standard"
end

function H.badgePal(pal)
	if pal and pal.mode == "light" then return C.BADGE_LIGHT end
	return C.BADGE_DARK
end

function H.goldInk(pal)
	if pal and pal.mode == "light" then
		return pal.cartMainAccent or pal.text or C.FALLBACK_PAL.cartMainAccent
	end
	return (pal and pal.gold) or C.FALLBACK_PAL.gold
end

function H.blueInk(pal)
	if pal and pal.mode == "light" then
		return pal.textBlue or C.FALLBACK_PAL.textBlue
	end
	return (pal and (pal.textBlue or pal.accentBlue)) or C.FALLBACK_PAL.accentBlue
end

function H.getHost(view)
	return (view and (view._hostCtx or view._ctx)) or nil
end

function H.getDB(view)
	local hc = H.getHost(view)
	if hc and type(hc.getDB) == "function" then
		local db = hc.getDB()
		if type(db) == "table" then return db end
	end
	if type(_G.MerchantMasterDB) == "table" then return _G.MerchantMasterDB end
	view._fallbackDB = view._fallbackDB or {}
	return view._fallbackDB
end

function H.getModel()
	return ns.DarkmoonModel
end

function H.makeFS(parent, size, weight, align)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	local T = ns.Theme
	if T and type(T.SetFont) == "function" then
		T.SetFont(fs, size or 11, weight or "regular")
	elseif T and type(T.ApplySafeFont) == "function" then
		T.ApplySafeFont(fs, size or 11, weight or "regular")
	end
	if fs.SetJustifyH and align then fs:SetJustifyH(align) end
	if fs.SetWordWrap then fs:SetWordWrap(false) end
	return fs
end

function H.setTextColor(fs, col, aOverride)
	if not (fs and fs.SetTextColor and type(col) == "table") then return end
	fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, aOverride or col[4] or 1)
end

function H.setTexColor(tex, col)
	if not (tex and tex.SetColorTexture and type(col) == "table") then return end
	tex:SetColorTexture(col[1] or 0, col[2] or 0, col[3] or 0, col[4] or 1)
end

function H.makeFourEdges(parent, layer, sub)
	local edges = {}
	for i = 1, 4 do
		local e = parent:CreateTexture(nil, layer or "BORDER", nil, sub or 2)
		e:SetSize(1, 1)
		edges[i] = e
	end
	edges[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", 1, -1)
	edges[1]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -1, -1)
	edges[1]:SetHeight(1)
	edges[2]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 1, 1)
	edges[2]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -1, 1)
	edges[2]:SetHeight(1)
	edges[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", 1, -1)
	edges[3]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 1, 1)
	edges[3]:SetWidth(1)
	edges[4]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -1, -1)
	edges[4]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -1, 1)
	edges[4]:SetWidth(1)
	return edges
end

function H.makeRoundedPill(frame, cornerSz, withStroke)
	local T = ns.Theme
	local pill = {}
	if T and type(T.RoundRect) == "function" and type(T.ASSETS) == "table" and T.ASSETS.glass_r8_fill then
		local c = cornerSz or 5
		pill.fill = T.RoundRect(frame, frame, "BACKGROUND", 1, c, 0, 1, 1, 1, 0.16, T.ASSETS.glass_r8_fill)
		if withStroke ~= false and T.ASSETS.glass_r8_stroke then
			pill.stroke = T.RoundRect(frame, frame, "BORDER", 2, c, 0, 1, 1, 1, 0.40, T.ASSETS.glass_r8_stroke)
		end
		return pill
	end
	local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	bg:SetAllPoints(frame)
	pill.bg = bg
	if withStroke ~= false then
		pill.edges = H.makeFourEdges(frame, "BORDER", 2)
	end
	return pill
end

function H.paintRoundedPill(pill, bgCol, brdCol)
	if not pill then return end
	if pill.fill and bgCol then
		pill.fill:SetColor(bgCol[1] or 1, bgCol[2] or 1, bgCol[3] or 1, bgCol[4] or 1)
	elseif pill.bg and bgCol then
		H.setTexColor(pill.bg, bgCol)
	end
	if pill.stroke and brdCol then
		pill.stroke:SetColor(brdCol[1] or 1, brdCol[2] or 1, brdCol[3] or 1, brdCol[4] or 1)
	elseif pill.edges and brdCol then
		for i = 1, 4 do H.setTexColor(pill.edges[i], brdCol) end
	end
end

function H.makeBtn(parent, text, w, h, variant, onClick, fontSize, pill)
	local T = ns.Theme
	local btn
	if T and type(T.CreatePlateButton) == "function" then
		btn = T.CreatePlateButton(parent, text, w, h, {
			variant = variant or "secondary",
			fontSize = fontSize or 11,
			radius = 8,
			pill = pill,
			border = true,
			weight = variant == "primary" and "semibold" or "regular",
		})
	else
		btn = _G.CreateFrame("Button", nil, parent)
		btn:SetSize(w or 80, h or 24)
		local fs = H.makeFS(btn, fontSize or 11, "semibold", "CENTER")
		fs:SetPoint("CENTER", 0, 0)
		fs:SetText(text or "")
		btn.fs = fs
		function btn:SetText(t) fs:SetText(tostring(t or "")) end
		function btn:SetActive() end
		function btn:SetVariant() end
	end
	if onClick and btn.SetScript then
		btn:SetScript("OnClick", onClick)
	end
	return btn
end

function H.makeCard(parent)
	local card = _G.CreateFrame("Frame", nil, parent)
	local T = ns.Theme
	local pal = H.getPalette()
	if T and type(T.NineApple) == "function" then
		card._bgSurf = T.NineApple(card, "glass_r10", pal.cardBg, pal.frameBorder or pal.border, { noSpecular = true })
	else
		card._fallbackBg = card:CreateTexture(nil, "BACKGROUND", nil, 0)
		card._fallbackBg:SetAllPoints(card)
	end
	local skinTile = card:CreateTexture(nil, "BACKGROUND", nil, 1)
	skinTile:SetAllPoints(card)
	skinTile:Hide()
	card._skinTile = skinTile
	card._skinEdges = H.makeFourEdges(card, "BORDER", 2)
	for i = 1, 4 do card._skinEdges[i]:Hide() end
	return card
end

function H.paintCard(card, pal)
	if not card then return end
	local T = ns.Theme
	local isCustom = H.isCustomSkin()
	local sk = H.skinKey()
	local brd = pal.frameBorder or pal.border or C.FALLBACK_PAL.border
	if card._bgSurf then
		if isCustom then
			if card._bgSurf.SetAlpha then card._bgSurf:SetAlpha(0) end
		else
			if card._bgSurf.SetAlpha then card._bgSurf:SetAlpha(1) end
			if card._bgSurf.UpdateTheme then card._bgSurf:UpdateTheme(pal.cardBg, brd) end
		end
	elseif card._fallbackBg then
		H.setTexColor(card._fallbackBg, pal.cardBg or C.FALLBACK_PAL.cardBg)
	end
	local surfTex = isCustom and T and T.GetSkinAsset and (T.GetSkinAsset(sk, "surface") or T.GetSkinAsset(sk, "kpi_bg")) or nil
	if card._skinTile then
		if isCustom and surfTex then
			card._skinTile:SetTexture(surfTex, "CLAMP", "CLAMP")
			card._skinTile:SetVertexColor(1, 1, 1, 0.90)
			card._skinTile:Show()
		else
			card._skinTile:Hide()
		end
	end
	if card._skinEdges then
		for i = 1, 4 do
			local e = card._skinEdges[i]
			if isCustom and brd then
				e:SetColorTexture(brd[1] or 1, brd[2] or 1, brd[3] or 1, 0.72)
				e:Show()
			else
				e:Hide()
			end
		end
	end
end

function H.money(view, copper)
	local n = H.safeNum(copper, nil)
	if n == nil then return "--" end
	local hc = H.getHost(view)
	if hc and type(hc.moneyText) == "function" then
		return hc.moneyText(n, false, C.MONEY_OPTS)
	end
	if type(ns.FormatMoneyCompact) == "function" then
		return ns.FormatMoneyCompact(n, false)
	end
	local c = floor(n + 0.5)
	if c >= 10000 then
		return format("%.2fg", c / 10000)
	elseif c >= 100 then
		return format("%.1fs", c / 100)
	end
	return format("%dc", c)
end

function H.comma(view, n)
	local v = floor(H.safeNum(n, 0) or 0)
	local hc = H.getHost(view)
	if hc and type(hc.formatComma) == "function" then
		return hc.formatComma(v)
	end
	local s = tostring(v)
	while true do
		local nextStr, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
		s = nextStr
		if k == 0 then break end
	end
	return s
end

function H.findLabel(list, key, fb)
	for _, entry in ipairs(list or {}) do
		if entry.key == key then return entry.label end
	end
	return fb or tostring(key or "")
end

function H.cycleList(list, curKey)
	local idx = 1
	for i, entry in ipairs(list or {}) do
		if entry.key == curKey then idx = i; break end
	end
	idx = (idx % #list) + 1
	return list[idx]
end

function H.hideTooltip()
	if type(_G.GameTooltip_Hide) == "function" then
		_G.GameTooltip_Hide()
	elseif _G.GameTooltip and type(_G.GameTooltip.Hide) == "function" then
		_G.GameTooltip:Hide()
	end
end

function H.getRowQueuedCounts(view, r)
	local hc = H.getHost(view)
	if not (r and hc) then return 0, 0, 0, 0 end
	local craftQ = 0
	if r.recipe and type(hc.getRecipeShoppingQty) == "function" then
		craftQ = max(0, floor(H.safeNum(hc.getRecipeShoppingQty(r.recipe), 0) or 0))
	end
	local buyQ = 0
	if r.itemID and type(hc.getItemShoppingQty) == "function" then
		buyQ = max(0, floor(H.safeNum(hc.getItemShoppingQty(r.itemID), 0) or 0))
	end
	local itemQ = craftQ + buyQ
	local qPer = max(1, r.qty or 1)
	local turnIns = (itemQ > 0) and ceil(itemQ / qPer) or 0
	return turnIns, itemQ, craftQ, buyQ
end

function H.migrateRowQueue(view, r, targetMode)
	local hc = H.getHost(view)
	if not (hc and r and r.recipe and targetMode) then return end
	if type(hc.getRecipeShoppingQty) ~= "function"
		or type(hc.adjustRecipeShoppingQty) ~= "function"
		or type(hc.getItemShoppingQty) ~= "function"
		or type(hc.adjustItemShoppingQty) ~= "function" then
		return
	end
	if targetMode == "Buy" then
		local curCraft = max(0, floor(H.safeNum(hc.getRecipeShoppingQty(r.recipe), 0) or 0))
		if curCraft > 0 then
			hc.adjustRecipeShoppingQty(r.recipe, -curCraft)
			r.sourceLabel = C.CALC_SOURCE_LABEL
			hc.adjustItemShoppingQty(r, curCraft)
		end
	elseif targetMode == "Craft" then
		local curBuy = max(0, floor(H.safeNum(hc.getItemShoppingQty(r.itemID), 0) or 0))
		if curBuy > 0 then
			hc.adjustItemShoppingQty(r, -curBuy)
			hc.adjustRecipeShoppingQty(r.recipe, curBuy, C.CALC_META_CRAFT_SRC)
		end
	end
end

function H.adjustRowShopping(view, r, turnInDelta)
	local hc = H.getHost(view)
	if not (r and hc) then return 0 end
	local qPer = max(1, r.qty or 1)
	local itemDelta = (tonumber(turnInDelta) or 0) * qPer
	if itemDelta == 0 then return 0 end
	local canCraftQ = (r.recipe ~= nil and type(hc.adjustRecipeShoppingQty) == "function")
	local canBuyQ = (type(hc.adjustItemShoppingQty) == "function")
	local preferCraft = (r.mode == "Craft" and canCraftQ)
	if itemDelta > 0 then
		if preferCraft then
			hc.adjustRecipeShoppingQty(r.recipe, itemDelta, C.CALC_META_CRAFT_SRC)
		elseif canBuyQ then
			r.sourceLabel = C.CALC_SOURCE_LABEL
			hc.adjustItemShoppingQty(r, itemDelta)
		end
	else
		local rem = -itemDelta
		if preferCraft then
			local curCraft = (type(hc.getRecipeShoppingQty) == "function")
				and max(0, floor(H.safeNum(hc.getRecipeShoppingQty(r.recipe), 0) or 0)) or 0
			local takeCraft = min(curCraft, rem)
			if takeCraft > 0 then
				hc.adjustRecipeShoppingQty(r.recipe, -takeCraft, C.CALC_META_CRAFT_SRC)
				rem = rem - takeCraft
			end
			if rem > 0 and canBuyQ and type(hc.getItemShoppingQty) == "function" then
				local curBuy = max(0, floor(H.safeNum(hc.getItemShoppingQty(r.itemID), 0) or 0))
				local takeBuy = min(curBuy, rem)
				if takeBuy > 0 then
					r.sourceLabel = C.CALC_SOURCE_LABEL
					hc.adjustItemShoppingQty(r, -takeBuy)
				end
			end
		else
			if canBuyQ and type(hc.getItemShoppingQty) == "function" then
				local curBuy = max(0, floor(H.safeNum(hc.getItemShoppingQty(r.itemID), 0) or 0))
				local takeBuy = min(curBuy, rem)
				if takeBuy > 0 then
					r.sourceLabel = C.CALC_SOURCE_LABEL
					hc.adjustItemShoppingQty(r, -takeBuy)
					rem = rem - takeBuy
				end
			end
			if rem > 0 and canCraftQ and type(hc.getRecipeShoppingQty) == "function" then
				local curCraft = max(0, floor(H.safeNum(hc.getRecipeShoppingQty(r.recipe), 0) or 0))
				local takeCraft = min(curCraft, rem)
				if takeCraft > 0 then
					hc.adjustRecipeShoppingQty(r.recipe, -takeCraft, C.CALC_META_CRAFT_SRC)
				end
			end
		end
	end
	R.paintShoppingOnly(view)
	local _, totalItems = H.getRowQueuedCounts(view, r)
	return totalItems
end

function H.sendTurnInToBuyer(view, r, turnInCount)
	local DM = H.getModel()
	local hc = H.getHost(view)
	if not (DM and r and hc) then return end
	local turns = max(1, floor(H.safeNum(turnInCount, 1) or 1))
	local bRows = DM.BuildBuyerRows(r, turns)
	local title = turns > 1 and format("%s (%dx Darkmoon)", tostring(r.name), turns) or tostring(r.name or "Darkmoon Turn-In")
	if type(hc.sendShoppingRowsToBuyer) == "function" then
		hc.sendShoppingRowsToBuyer(bRows, title)
	elseif type(hc.searchAH) == "function" then
		hc.searchAH(r.name, r.qty * turns, r.itemID)
	end
end

function H.toggleRowMode(view, r, mouseBtn)
	if not r then return end
	local db = H.getDB(view)
	db.dmfModeOverrides = db.dmfModeOverrides or {}
	local targetMode
	if mouseBtn == "RightButton" then
		if db.dmfModeOverrides[r.itemID] == nil then return end
		db.dmfModeOverrides[r.itemID] = nil
		local modePref = db.dmfMode or "cheapest"
		if modePref == "craft" then
			targetMode = r.hasCraft and "Craft" or "Buy"
		elseif modePref == "buy" then
			targetMode = r.hasBuy and "Buy" or "Craft"
		else
			targetMode = r.craftCheaper and "Craft" or "Buy"
		end
	else
		if not (r.hasCraft and r.hasBuy) then return end
		targetMode = (r.mode == "Craft") and "Buy" or "Craft"
		db.dmfModeOverrides[r.itemID] = (targetMode == "Craft") and "craft" or "buy"
	end

	-- Migrate any already-queued quantity cleanly between craftOrderQueue and shoppingList
	if targetMode ~= r.mode then
		H.migrateRowQueue(view, r, targetMode)
	end

	UI.Refresh(view._ctx)
end

function H.selectRow(view, r)
	if not (view and r) then return end
	view._selectedItemID = r.itemID
	H.getDB(view).dmfSelectedItemID = r.itemID
	R.paintCalculator(view)
	R.paintRowsOnly(view)
end

function H.resolveSelectedRow(view)
	local rows = view and view._rows or C.EMPTY_TBL
	local selID = view and (view._selectedItemID or H.getDB(view).dmfSelectedItemID) or nil
	if selID then
		for i = 1, #rows do
			if rows[i] and rows[i].itemID == selID then
				view._selectedItemID = selID
				return rows[i]
			end
		end
	end
	local sum = view and view._summary or nil
	local fallbackID = (sum and ((sum.bestUnlimited and sum.bestUnlimited.itemID) or (sum.bestOverall and sum.bestOverall.itemID))) or nil
	if fallbackID then
		for i = 1, #rows do
			if rows[i] and rows[i].itemID == fallbackID then
				view._selectedItemID = fallbackID
				return rows[i]
			end
		end
	end
	if rows[1] then
		view._selectedItemID = rows[1].itemID
		return rows[1]
	end
	return nil
end

function H.showRowTooltip(view, anchor, row)
	local gt = _G.GameTooltip
	if not (gt and anchor and row and type(gt.SetOwner) == "function") then return end
	gt:SetOwner(anchor, "ANCHOR_RIGHT")
	if gt.ClearLines then gt:ClearLines() end
	if row.itemID and type(gt.SetItemByID) == "function" then
		pcall(gt.SetItemByID, gt, row.itemID)
		gt:AddLine(" ")
	else
		gt:AddLine(tostring(row.name or "Item"), 1, 0.84, 0.28)
	end

	gt:AddDoubleLine("Darkmoon NPC / Category:", format("%s (%s)", tostring(row.npc), tostring(row.category)), 0.78, 0.82, 0.88, 1, 1, 1)
	if row.isSpecialPet then
		gt:AddDoubleLine("Reward:", "Spawn of Jubjub (Unhatched Jubling Egg)", 0.78, 0.82, 0.88, 0.82, 0.68, 1.0)
		if row.rewardNote then gt:AddLine(row.rewardNote, 0.72, 0.88, 1.0, true) end
	else
		gt:AddDoubleLine("Tier / Min Level:", format("%s (Level %d+)", tostring(row.tierLabel), row.minLevel or 1), 0.78, 0.82, 0.88, 1, 0.9, 0.45)
		local repDesc = row.repeatableAtCap and "+100 Rep (Repeatable past rep cap for tickets)" or format("+100 Rep (Locks out at %s; max %d turn-ins = %d tix)", tostring(row.repCutoffLabel), row.maxRepTurnIns or 0, row.maxTicketsBeforeLockout or 0)
		gt:AddDoubleLine("Reputation Limit:", repDesc, 0.78, 0.82, 0.88, row.repeatableAtCap and 0.35 or 0.92, row.repeatableAtCap and 0.96 or 0.76, row.repeatableAtCap and 0.48 or 0.45)
		if not row.repeatableAtCap and (row.maxRepTurnIns or 0) > 0 then
			gt:AddLine(format("Cap Warning: Max %d turn-ins (%d items = %d tix) per char at %s. Cannot finish 1,200 tix with 1 T1-T4 item alone -- switch to T5 or use alts.",
				row.maxRepTurnIns, row.maxRepTurnIns * (row.qty or 1), row.maxTicketsBeforeLockout or 0, tostring(row.repCutoffLabel)), 1.0, 0.58, 0.18, true)
		end
		gt:AddDoubleLine("Tickets Per Turn-In:", format("%dx %s -> %d Tickets", row.qty, tostring(row.name), row.tickets), 0.78, 0.82, 0.88, 0.36, 0.92, 1.0)
	end

	gt:AddLine(" ")
	gt:AddDoubleLine(format("Option 1 - Buy %dx (%s):", row.qty, tostring(row.buySource or "AH")), H.money(view, row.buyTurnInTotal), 0.78, 0.82, 0.88, 1, 0.88, 0.45)
	if row.craftable then
		gt:AddDoubleLine(format("Option 2 - Craft (%s):", tostring(row.profSkillLabel)), H.money(view, row.craftTurnInTotal), 0.78, 0.82, 0.88, 0.42, 0.84, 1.0)
		if row.craftOpt and type(row.craftOpt.breakdown) == "table" then
			local batches = row.craftBatches or ceil(row.qty / max(1, tonumber(row.craftOpt.numMade) or 1))
			for i = 1, min(6, #row.craftOpt.breakdown) do
				local rg = row.craftOpt.breakdown[i]
				if rg then
					local need = (tonumber(rg.qty) or 0) * batches
					local rCost = rg.lineCost and (rg.lineCost * batches) or nil
					local rTag = rg.isVendor and "Vendor" or (rg.source or "AH")
					gt:AddDoubleLine(format("  - %dx %s (%s)", need, tostring(rg.name or "Mat"), rTag), H.money(view, rCost), 0.65, 0.68, 0.74, 0.85, 0.88, 0.92)
				end
			end
		end
	end
	local modeTag = (row.modeOverride and (tostring(row.mode) .. " (Manual Override)")) or tostring(row.mode)
	gt:AddDoubleLine("Active Mode / Turn-In Cost:", format("%s  |  %s", modeTag, H.money(view, row.turnInTotal)), 1.0, 0.84, 0.28, 1, 1, 1)
	if not row.isSpecialPet then
		gt:AddDoubleLine("Price / Ticket:", row.pricePerTicket and (H.money(view, row.pricePerTicket) .. " / tix") or "--", 1.0, 0.84, 0.28, 0.30, 0.94, 0.46)
	end

	local listed = row.listed ~= nil and tostring(floor(row.listed + 0.5)) or "0"
	local sold = row.dailySold ~= nil and format("%.1f/d", row.dailySold) or "--"
	gt:AddDoubleLine("Market Depth / Velocity:", format("%s listed | %s sold", listed, sold), 0.78, 0.82, 0.88, 0.55, 0.88, 1.0)
	if (row.owned or 0) > 0 then
		gt:AddDoubleLine("Owned Stock:", format("%d (%d turn-ins ready)", row.owned, row.ownedTurnIns or 0), 0.45, 0.90, 1.0, 1, 1, 1)
	end

	local qTurns, qItems, craftQ, buyQ = H.getRowQueuedCounts(view, row)
	if qItems > 0 then
		local qDesc
		if craftQ > 0 and buyQ > 0 then
			qDesc = format("%dx craft + %dx buy (%d turn-ins)", craftQ, buyQ, qTurns)
		elseif craftQ > 0 then
			qDesc = format("%dx craft (%d turn-ins)", craftQ, qTurns)
		else
			qDesc = format("%dx buy (%d turn-ins)", buyQ, qTurns)
		end
		gt:AddDoubleLine("In Shopping List:", qDesc, 0.35, 0.96, 0.55, 1, 1, 1)
	end

	gt:AddLine(" ")
	if row.hasCraft and row.hasBuy then
		gt:AddLine("Buy* = Craftable | Click Mode to toggle Craft/Buy (Right-click resets)", 0.56, 0.84, 1.0, true)
	end
	gt:AddLine("Click Row: select in Ticket Calculator  |  Right-Click Row: search AH", 0.65, 0.85, 1.0, true)
	gt:AddLine("Click + Buy/+ Craft: queue 1 turn-in in Shopping List (Right-Click removes, Shift opens AH Buyer)", 0.48, 0.94, 0.62, true)

	local T = ns.Theme
	if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
	gt:Show()
end

function H.createSliderScrollbar(parent, topInset, bottomInset, rightInset, onChange)
	local slider = _G.CreateFrame("Slider", nil, parent)
	slider:SetWidth(C.SCROLL_W)
	slider:SetPoint("TOPRIGHT", parent, "TOPRIGHT", rightInset or -3, -(topInset or 4))
	slider:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", rightInset or -3, bottomInset or 4)
	if slider.SetOrientation then slider:SetOrientation("VERTICAL") end
	if slider.SetMinMaxValues then slider:SetMinMaxValues(0, 0) end
	if slider.SetValueStep then slider:SetValueStep(1) end
	if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
	if slider.SetValue then slider:SetValue(0) end
	local thumb = slider:CreateTexture(nil, "ARTWORK")
	thumb:SetSize(5, 32)
	thumb:SetColorTexture(1, 1, 1, 0.35)
	if slider.SetThumbTexture then slider:SetThumbTexture(thumb) end
	if ns.Theme and type(ns.Theme.SlimScrollBar) == "function" then
		ns.Theme.SlimScrollBar(slider)
	end
	slider:Hide()

	local sb = { slider = slider, _offset = 0, _maxOff = 0, _setting = false, _shown = false, _onChange = onChange }
	slider:SetScript("OnValueChanged", function(_, rawVal)
		if sb._setting then return end
		local nextOff = H.clamp(floor((H.safeNum(rawVal, 0) or 0) + 0.5), 0, sb._maxOff)
		if nextOff ~= sb._offset then
			sb._offset = nextOff
			if type(sb._onChange) == "function" then sb._onChange(nextOff) end
		end
	end)
	function sb:SetOffset(off)
		local clamped = H.clamp(floor((tonumber(off) or 0) + 0.5), 0, self._maxOff)
		if clamped ~= self._offset then
			self._offset = clamped
			self._setting = true
			if self.slider.SetValue then self.slider:SetValue(clamped) end
			self._setting = false
			if type(self._onChange) == "function" then self._onChange(clamped) end
		end
	end
	function sb:BindWheel(target)
		if not target then return end
		if target.EnableMouseWheel then target:EnableMouseWheel(true) end
		local hook = target.HookScript or target.SetScript
		if type(hook) ~= "function" then return end
		hook(target, "OnMouseWheel", function(_, delta)
			if sb._maxOff <= 0 then return end
			local d = H.safeNum(delta, 0) or 0
			if d ~= 0 then sb:SetOffset(sb._offset - d) end
		end)
	end
	function sb:Update(totalCount, visibleCount, offset)
		local tot = max(0, floor(tonumber(totalCount) or 0))
		local vis = max(1, floor(tonumber(visibleCount) or 1))
		local maxOff = max(0, tot - vis)
		local clamped = H.clamp(floor(tonumber(offset) or 0), 0, maxOff)
		self._offset = clamped
		self._setting = true
		if self._maxOff ~= maxOff then
			self._maxOff = maxOff
			if self.slider.SetMinMaxValues then self.slider.SetMinMaxValues(0, maxOff) end
		end
		if self.slider.SetValue then self.slider:SetValue(clamped) end
		self._setting = false
		local wantShow = maxOff > 0
		if self._shown ~= wantShow then
			self._shown = wantShow
			if wantShow then self.slider:Show() else self.slider:Hide() end
		end
	end
	return sb
end

function H.buildCalcCard(view)
	local T = ns.Theme
	local card = H.makeCard(view)
	card:SetPoint("TOPLEFT", view, "TOPLEFT", 0, C.CALC_TOP)
	card:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, C.CALC_TOP)
	card:SetHeight(C.CALC_H)

	local icon = card:CreateTexture(nil, "ARTWORK")
	icon:SetSize(24, 24)
	icon:SetPoint("LEFT", card, "LEFT", 12, 7)
	if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
	icon:SetTexture(C.DEFAULT_ICON)
	card.icon = icon

	local itemFs = H.makeFS(card, 12, "semibold", "LEFT")
	itemFs:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -1)
	itemFs:SetWidth(140)
	itemFs:SetText("Select any item below")
	card.itemFs = itemFs

	local metaFs = H.makeFS(card, 10, "regular", "LEFT")
	metaFs:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, 1)
	metaFs:SetWidth(140)
	metaFs:SetText("Click row to calculate ticket plan")
	card.metaFs = metaFs

	local modeBtn = _G.CreateFrame("Button", nil, card)
	modeBtn:SetSize(48, 22)
	modeBtn:SetPoint("LEFT", icon, "RIGHT", 154, 0)
	if modeBtn.RegisterForClicks then modeBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
	modeBtn._pill = H.makeRoundedPill(modeBtn, 5, true)
	modeBtn.hl = modeBtn:CreateTexture(nil, "HIGHLIGHT")
	modeBtn.hl:SetAllPoints(modeBtn)
	modeBtn.hl:SetColorTexture(1, 1, 1, 0.12)
	modeBtn.fs = H.makeFS(modeBtn, 10, "semibold", "CENTER")
	modeBtn.fs:SetAllPoints(modeBtn)
	modeBtn:SetScript("OnClick", function(_, mouseBtn)
		local r = H.resolveSelectedRow(view)
		if r then H.toggleRowMode(view, r, mouseBtn) end
	end)
	modeBtn:SetScript("OnEnter", function(self)
		local gt = _G.GameTooltip
		if not (gt and type(gt.SetOwner) == "function") then return end
		gt:SetOwner(self, "ANCHOR_TOP")
		if gt.ClearLines then gt:ClearLines() end
		gt:AddLine("Toggle Craft vs Buy AH", 1, 0.84, 0.28)
		gt:AddLine("Left-click switches selected item between Craft and Buy AH (migrating queued items). Right-click resets to Automatic.", 0.90, 0.92, 0.96, true)
		if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
		gt:Show()
	end)
	modeBtn:SetScript("OnLeave", H.hideTooltip)
	modeBtn:SetScript("OnHide", H.hideTooltip)
	card.modeBtn = modeBtn

	local targetLbl = H.makeFS(card, 11, "regular", "LEFT")
	targetLbl:SetPoint("LEFT", modeBtn, "RIGHT", 8, 0)
	targetLbl:SetText("Tix:")
	card.targetLbl = targetLbl

	local targetEdit = _G.CreateFrame("EditBox", nil, card, "InputBoxTemplate")
	targetEdit:SetSize(46, 22)
	targetEdit:SetPoint("LEFT", targetLbl, "RIGHT", 4, 0)
	if targetEdit.SetAutoFocus then targetEdit:SetAutoFocus(false) end
	if targetEdit.SetNumeric then targetEdit:SetNumeric(true) end
	if targetEdit.SetMaxLetters then targetEdit:SetMaxLetters(5) end
	if targetEdit.SetJustifyH then targetEdit:SetJustifyH("CENTER") end
	if T and type(T.StyleEditBox) == "function" then
		T.StyleEditBox(targetEdit, { pill = false, border = true, fontSize = 11, leftInset = 4, rightInset = 4 })
	end
	targetEdit:SetText("1200")
	local function applyTarget(self)
		local rawTxt = self.GetText and self:GetText() or ""
		local n = (rawTxt == "" and 0) or H.safeNum(rawTxt, nil)
		if n and n >= 0 then
			H.getDB(view).dmfTargetTickets = floor(n + 0.5)
			UI.Refresh(view._ctx)
		end
	end
	targetEdit:SetScript("OnEnterPressed", function(self)
		applyTarget(self)
		if self.ClearFocus then self:ClearFocus() end
	end)
	targetEdit:SetScript("OnEscapePressed", function(self)
		self:SetText(tostring(H.getDB(view).dmfTargetTickets or 1200))
		if self.ClearFocus then self:ClearFocus() end
	end)
	targetEdit:SetScript("OnTextChanged", function(self, isUser)
		if isUser then
			local rawTxt = self.GetText and self:GetText() or ""
			local n = (rawTxt == "" and 0) or H.safeNum(rawTxt, nil)
			if n and n >= 0 then
				H.getDB(view).dmfTargetTickets = floor(n + 0.5)
				R.paintCalculator(view)
			end
		end
	end)
	card.targetEdit = targetEdit

	local preset50Btn = H.makeBtn(card, "50", 30, 22, "secondary", function()
		H.getDB(view).dmfTargetTickets = 50
		UI.Refresh(view._ctx)
	end, 10.5, true)
	preset50Btn:SetPoint("LEFT", targetEdit, "RIGHT", 4, 0)
	preset50Btn:SetScript("OnEnter", function(self)
		local gt = _G.GameTooltip
		if not (gt and type(gt.SetOwner) == "function") then return end
		gt:SetOwner(self, "ANCHOR_TOP")
		if gt.ClearLines then gt:ClearLines() end
		gt:AddLine("50 Tickets: Darkmoon Storage Box", 1, 0.84, 0.28)
		gt:AddLine("Gelvas Grimegate reward: 14-slot bag (50 Prize Tickets).", 0.90, 0.92, 0.96, true)
		if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
		gt:Show()
	end)
	preset50Btn:SetScript("OnLeave", H.hideTooltip)
	preset50Btn:SetScript("OnHide", H.hideTooltip)
	card.preset50Btn = preset50Btn

	local preset1200Btn = H.makeBtn(card, "1,200", 44, 22, "secondary", function()
		H.getDB(view).dmfTargetTickets = 1200
		UI.Refresh(view._ctx)
	end, 10.5, true)
	preset1200Btn:SetPoint("LEFT", preset50Btn, "RIGHT", 3, 0)
	preset1200Btn:SetScript("OnEnter", function(self)
		local gt = _G.GameTooltip
		if not (gt and type(gt.SetOwner) == "function") then return end
		gt:SetOwner(self, "ANCHOR_TOP")
		if gt.ClearLines then gt:ClearLines() end
		gt:AddLine("1,200 Tickets: Amulet / Orb of the Darkmoon", 1, 0.84, 0.28)
		gt:AddLine("Gelvas Grimegate level 60 epic neck rewards (1,200 Prize Tickets).", 0.90, 0.92, 0.96, true)
		gt:AddLine("Disclaimer: T1-T4 turn-ins lock out at Neutral 500-2,500 rep (5-300 tix/char). Only T5 items can finish 1,200 tix alone on 1 char.", 1.0, 0.58, 0.18, true)
		if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
		gt:Show()
	end)
	preset1200Btn:SetScript("OnLeave", H.hideTooltip)
	preset1200Btn:SetScript("OnHide", H.hideTooltip)
	card.preset1200Btn = preset1200Btn

	local addListBtn = H.makeBtn(card, "+ Add to List", 92, 24, "primary", function()
		local r = H.resolveSelectedRow(view)
		local DM = H.getModel()
		if not (r and DM) then return end
		local goal = floor(max(0, H.safeNum(H.getDB(view).dmfTargetTickets, 1200) or 1200) + 0.5)
		local plan = DM.CalculatePlan(r, goal)
		if plan and plan.turnIns > 0 then
			H.adjustRowShopping(view, r, plan.turnIns)
			local hc = H.getHost(view)
			if hc and type(hc.openShoppingWindow) == "function" then
				hc.openShoppingWindow(true)
			end
		end
	end, 10.5, true)
	addListBtn:SetPoint("RIGHT", card, "RIGHT", -10, 7)
	card.addListBtn = addListBtn

	local resultFs = H.makeFS(card, 11, "semibold", "RIGHT")
	resultFs:SetPoint("LEFT", preset1200Btn, "RIGHT", 6, 0)
	resultFs:SetPoint("RIGHT", addListBtn, "LEFT", -8, 0)
	resultFs:SetText("--")
	card.resultFs = resultFs

	local resultHit = _G.CreateFrame("Frame", nil, card)
	resultHit:SetPoint("TOPLEFT", resultFs, "TOPLEFT", -2, 6)
	resultHit:SetPoint("BOTTOMRIGHT", resultFs, "BOTTOMRIGHT", 2, -6)
	if resultHit.EnableMouse then resultHit:EnableMouse(true) end
	resultHit:SetScript("OnEnter", function(self)
		local full = card._resultFullText
		local gt = _G.GameTooltip
		if not (gt and full and full ~= "" and type(gt.SetOwner) == "function") then return end
		gt:SetOwner(self, "ANCHOR_TOP")
		if gt.ClearLines then gt:ClearLines() end
		gt:AddLine("Ticket Plan Summary", 1, 0.84, 0.28)
		gt:AddLine(full, 0.92, 0.94, 0.98, true)
		if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
		gt:Show()
	end)
	resultHit:SetScript("OnLeave", H.hideTooltip)
	resultHit:SetScript("OnHide", H.hideTooltip)
	card.resultHit = resultHit

	local noticeFs = H.makeFS(card, 10, "regular", "LEFT")
	noticeFs:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 5)
	noticeFs:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 5)
	if noticeFs.SetWordWrap then noticeFs:SetWordWrap(false) end
	noticeFs:SetText("Disclaimer: T1-T4 items lock out at Neutral 500-2,500 rep and cannot finish 1,200 tix alone on 1 char (finish with T5 or alts).")
	card.noticeFs = noticeFs

	local noticeHit = _G.CreateFrame("Frame", nil, card)
	noticeHit:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, 2)
	noticeHit:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 2)
	noticeHit:SetHeight(16)
	if noticeHit.EnableMouse then noticeHit:EnableMouse(true) end
	noticeHit:SetScript("OnEnter", function(self)
		local full = card._noticeFullText or (noticeFs.GetText and noticeFs:GetText())
		local gt = _G.GameTooltip
		if not (gt and full and full ~= "" and type(gt.SetOwner) == "function") then return end
		gt:SetOwner(self, "ANCHOR_TOP")
		if gt.ClearLines then gt:ClearLines() end
		gt:AddLine("Darkmoon Faire Reputation Cap", 1, 0.84, 0.28)
		gt:AddLine(full, 0.92, 0.94, 0.98, true)
		if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
		gt:Show()
	end)
	noticeHit:SetScript("OnLeave", H.hideTooltip)
	noticeHit:SetScript("OnHide", H.hideTooltip)
	card.noticeHit = noticeHit

	return card
end

function H.buildTableCard(view, card)
	local T = ns.Theme
	local header = _G.CreateFrame("Frame", nil, card)
	header:SetHeight(C.THEAD_H)
	header:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -4)
	header:SetPoint("TOPRIGHT", card, "TOPRIGHT", -(C.SCROLL_W + 10), -4)
	local headerSep = card:CreateTexture(nil, "BORDER", nil, 2)
	headerSep:SetHeight(1)
	headerSep:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -(C.THEAD_H + 4))
	headerSep:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -(C.THEAD_H + 4))
	card.header = header
	card.headerSep = headerSep

	card.headers = {}
	for idx = 1, #C.COLUMNS do
		local col = C.COLUMNS[idx]
		local hb = _G.CreateFrame("Button", nil, header)
		hb:SetHeight(C.THEAD_H)
		if hb.RegisterForClicks then hb:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
		local fs = H.makeFS(hb, 10, "semibold", col.align or "LEFT")
		fs:SetPoint("LEFT", hb, "LEFT", 3, 0)
		fs:SetPoint("RIGHT", hb, "RIGHT", -3, 0)
		fs:SetText(col.label)
		hb.fs = fs
		hb._colKey = col.key
		hb._colIdx = idx
		local hl = hb:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(hb)
		hl:SetColorTexture(1, 1, 1, 0.05)
		hb.hl = hl
		hb:SetScript("OnClick", function(self, btnName)
			if btnName == "RightButton" then
				view._sortCol = "pricePerTicket"
				view._sortAsc = true
			elseif view._sortCol == self._colKey then
				view._sortAsc = not (view._sortAsc == true)
			else
				view._sortCol = self._colKey
				view._sortAsc = (C.COLUMNS[self._colIdx].defaultAsc == true)
			end
			view._scrollOffset = 0
			R.sortAndPaintRows(view)
		end)
		hb:SetScript("OnEnter", function(self)
			local cDef = C.COLUMNS[self._colIdx]
			local gt = _G.GameTooltip
			if not (gt and cDef and type(gt.SetOwner) == "function") then return end
			gt:SetOwner(self, "ANCHOR_TOP")
			if gt.ClearLines then gt:ClearLines() end
			gt:AddLine(cDef.label, 1, 0.84, 0.28)
			gt:AddLine(cDef.tip, 0.90, 0.92, 0.96, true)
			if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
			gt:Show()
		end)
		hb:SetScript("OnLeave", H.hideTooltip)
		hb:SetScript("OnHide", H.hideTooltip)
		card.headers[idx] = hb
	end

	local listFrame = _G.CreateFrame("Frame", nil, card)
	listFrame:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -(C.THEAD_H + 6))
	listFrame:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -(C.SCROLL_W + 10), 6)
	if listFrame.SetClipsChildren then listFrame:SetClipsChildren(true) end
	card.listFrame = listFrame

	local scrollbar = H.createSliderScrollbar(card, C.THEAD_H + 6, 6, -3, function(nextOff)
		if nextOff ~= (view._scrollOffset or 0) then
			view._scrollOffset = nextOff
			R.paintRowsOnly(view)
		end
	end)
	scrollbar:BindWheel(listFrame)
	card.scrollbar = scrollbar

	card.rows = {}
	for i = 1, C.POOL_ROWS do
		local row = _G.CreateFrame("Button", nil, listFrame)
		row:SetHeight(C.ROW_H)
		if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end

		local bg = row:CreateTexture(nil, "BACKGROUND", nil, 0)
		bg:SetAllPoints(row)
		row.bg = bg

		local hoverBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		hoverBg:SetAllPoints(row)
		hoverBg:Hide()
		row.hoverBg = hoverBg

		local sep = row:CreateTexture(nil, "BORDER", nil, 1)
		sep:SetHeight(1)
		sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 2, 0)
		sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 0)
		row.sep = sep

		local icon = row:CreateTexture(nil, "ARTWORK", nil, 1)
		icon:SetSize(16, 16)
		if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
		row.icon = icon

		row.nameFs = H.makeFS(row, 11, "semibold", "LEFT")
		row.npcFs = H.makeFS(row, 10.5, "regular", "LEFT")
		row.profFs = H.makeFS(row, 10.5, "regular", "LEFT")

		local tierPill = _G.CreateFrame("Frame", nil, row)
		tierPill:SetSize(36, 17)
		tierPill._pill = H.makeRoundedPill(tierPill, 4, true)
		tierPill.fs = H.makeFS(tierPill, 9.5, "semibold", "CENTER")
		tierPill.fs:SetAllPoints(tierPill)
		row.tierPill = tierPill

		row.ticketsFs = H.makeFS(row, 11, "semibold", "RIGHT")
		row.buyFs = H.makeFS(row, 10.5, "regular", "RIGHT")
		row.craftFs = H.makeFS(row, 10.5, "regular", "RIGHT")

		local modeBtn = _G.CreateFrame("Button", nil, row)
		modeBtn:SetSize(44, 17)
		if modeBtn.RegisterForClicks then modeBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
		modeBtn._pill = H.makeRoundedPill(modeBtn, 4, true)
		modeBtn.hl = modeBtn:CreateTexture(nil, "HIGHLIGHT")
		modeBtn.hl:SetAllPoints(modeBtn)
		modeBtn.hl:SetColorTexture(1, 1, 1, 0.12)
		modeBtn.fs = H.makeFS(modeBtn, 9.5, "semibold", "CENTER")
		modeBtn.fs:SetAllPoints(modeBtn)
		modeBtn:SetScript("OnClick", function(self, mouseBtn)
			local r = self:GetParent()._row
			if r then H.toggleRowMode(view, r, mouseBtn) end
		end)
		modeBtn:SetScript("OnEnter", function(self)
			local pr = self:GetParent()
			if pr.hoverBg then pr.hoverBg:Show() end
			if pr._row then H.showRowTooltip(view, self, pr._row) end
		end)
		modeBtn:SetScript("OnLeave", function(self)
			local pr = self:GetParent()
			if pr.hoverBg then pr.hoverBg:Hide() end
			H.hideTooltip()
		end)
		modeBtn:SetScript("OnHide", H.hideTooltip)
		scrollbar:BindWheel(modeBtn)
		row.modeBtn = modeBtn

		row.turnInFs = H.makeFS(row, 11, "semibold", "RIGHT")
		row.perTicketFs = H.makeFS(row, 11, "semibold", "RIGHT")

		local shopBtn = _G.CreateFrame("Button", nil, row)
		shopBtn:SetSize(56, 17)
		if shopBtn.RegisterForClicks then shopBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
		shopBtn._pill = H.makeRoundedPill(shopBtn, 4, true)
		shopBtn.hl = shopBtn:CreateTexture(nil, "HIGHLIGHT")
		shopBtn.hl:SetAllPoints(shopBtn)
		shopBtn.hl:SetColorTexture(1, 1, 1, 0.14)
		shopBtn.fs = H.makeFS(shopBtn, 9.5, "semibold", "CENTER")
		shopBtn.fs:SetAllPoints(shopBtn)
		shopBtn.fs:SetText("+ Buy")
		shopBtn:SetScript("OnClick", function(self, mouseBtn)
			local r = self:GetParent()._row
			if not r then return end
			if H.isShiftDown() then
				H.sendTurnInToBuyer(view, r, 1)
			elseif mouseBtn == "RightButton" then
				H.adjustRowShopping(view, r, -1)
			else
				H.adjustRowShopping(view, r, 1)
			end
		end)
		shopBtn:SetScript("OnEnter", function(self)
			local pr = self:GetParent()
			if pr.hoverBg then pr.hoverBg:Show() end
			if pr._row then H.showRowTooltip(view, self, pr._row) end
		end)
		shopBtn:SetScript("OnLeave", function(self)
			local pr = self:GetParent()
			if pr.hoverBg then pr.hoverBg:Hide() end
			H.hideTooltip()
		end)
		shopBtn:SetScript("OnHide", H.hideTooltip)
		scrollbar:BindWheel(shopBtn)
		row.shopBtn = shopBtn

		row:SetScript("OnClick", function(self, mouseBtn)
			local r = self._row
			if not r then return end
			local hc = H.getHost(view)
			if H.isShiftDown() then
				if hc and hc.tryQuickLookChatLink and hc.tryQuickLookChatLink(r.itemID) then return end
				H.sendTurnInToBuyer(view, r, 1)
				return
			end
			if mouseBtn == "RightButton" then
				if hc and type(hc.searchAH) == "function" then
					hc.searchAH(r.name, r.qty, r.itemID)
				end
				return
			end
			H.selectRow(view, r)
		end)
		row:SetScript("OnEnter", function(self)
			if self.hoverBg then self.hoverBg:Show() end
			if self._row then H.showRowTooltip(view, self, self._row) end
		end)
		row:SetScript("OnLeave", function(self)
			if self.hoverBg then self.hoverBg:Hide() end
			H.hideTooltip()
		end)
		row:SetScript("OnHide", H.hideTooltip)
		scrollbar:BindWheel(row)
		row:Hide()
		card.rows[i] = row
	end
end

function UI.Create(parent, ctx)
	local view = _G.CreateFrame("Frame", nil, parent)
	view:SetAllPoints(parent)
	view:Hide()
	view._hostCtx = ctx
	view._ctx = ctx
	view._sortCol = "pricePerTicket"
	view._sortAsc = true
	view._scrollOffset = 0
	view._visibleRows = 16
	view._colX = {}
	view._colW = {}
	view._rows = {}

	local sumBar = H.makeCard(view)
	sumBar:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
	sumBar:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
	sumBar:SetHeight(C.SUM_H)
	view.sumBar = sumBar

	local shopListBtn = H.makeBtn(sumBar, "Shopping List", 96, 24, "secondary", function()
		local hc = H.getHost(view)
		if hc and type(hc.openShoppingWindow) == "function" then
			hc.openShoppingWindow(true)
		end
	end, 10.5, true)
	shopListBtn:SetPoint("RIGHT", sumBar, "RIGHT", -8, 0)

	local resetBtn = H.makeBtn(sumBar, "Reset", 48, 24, "ghost", function()
		local db = H.getDB(view)
		db.dmfTierFilter = "all"
		db.dmfNpcFilter = "all"
		db.dmfMode = "cheapest"
		db.dmfTargetTickets = 1200
		db.dmfModeOverrides = {}
		db.dmfSelectedItemID = nil
		view._selectedItemID = nil
		for _, r in ipairs(view._rows or C.EMPTY_TBL) do
			if r and r.hasCraft and r.hasBuy then
				local targetMode = r.craftCheaper and "Craft" or "Buy"
				H.migrateRowQueue(view, r, targetMode)
			end
		end
		local hc = H.getHost(view)
		if hc and type(hc.clearHostSearch) == "function" then
			hc.clearHostSearch()
		end
		UI.Refresh(view._ctx)
	end, 10.5, true)
	resetBtn:SetPoint("RIGHT", shopListBtn, "LEFT", -5, 0)

	local modeFilterBtn = H.makeBtn(sumBar, "Mode: Best", 104, 24, "secondary", function()
		local DM = H.getModel()
		local db = H.getDB(view)
		local nextMode = H.cycleList(DM.MODES, db.dmfMode or "cheapest").key
		db.dmfMode = nextMode
		local ovs = db.dmfModeOverrides
		for _, r in ipairs(view._rows or C.EMPTY_TBL) do
			if r and r.hasCraft and r.hasBuy and not (ovs and ovs[r.itemID] ~= nil) then
				local targetMode
				if nextMode == "craft" then
					targetMode = "Craft"
				elseif nextMode == "buy" then
					targetMode = "Buy"
				else
					targetMode = r.craftCheaper and "Craft" or "Buy"
				end
				H.migrateRowQueue(view, r, targetMode)
			end
		end
		UI.Refresh(view._ctx)
	end, 10.5, true)
	modeFilterBtn:SetPoint("RIGHT", resetBtn, "LEFT", -5, 0)

	local npcFilterBtn = H.makeBtn(sumBar, "All NPCs", 74, 24, "secondary", function()
		local DM = H.getModel()
		local db = H.getDB(view)
		db.dmfNpcFilter = H.cycleList(DM.NPC_FILTERS, db.dmfNpcFilter or "all").key
		UI.Refresh(view._ctx)
	end, 10.5, true)
	npcFilterBtn:SetPoint("RIGHT", modeFilterBtn, "LEFT", -5, 0)

	local tierFilterBtn = H.makeBtn(sumBar, "All (22)", 92, 24, "secondary", function()
		local DM = H.getModel()
		local db = H.getDB(view)
		db.dmfTierFilter = H.cycleList(DM.TIER_FILTERS, db.dmfTierFilter or "all").key
		UI.Refresh(view._ctx)
	end, 10.5, true)
	tierFilterBtn:SetPoint("RIGHT", npcFilterBtn, "LEFT", -5, 0)

	local summaryFs = H.makeFS(sumBar, 11.5, "regular", "LEFT")
	summaryFs:SetPoint("LEFT", sumBar, "LEFT", 12, 0)
	summaryFs:SetPoint("RIGHT", tierFilterBtn, "LEFT", -8, 0)
	summaryFs:SetText("Darkmoon Faire Tickets")

	local summaryHit = _G.CreateFrame("Frame", nil, sumBar)
	summaryHit:SetPoint("TOPLEFT", sumBar, "TOPLEFT", 10, -4)
	summaryHit:SetPoint("BOTTOMRIGHT", tierFilterBtn, "BOTTOMLEFT", -6, 0)
	if summaryHit.EnableMouse then summaryHit:EnableMouse(true) end
	summaryHit:SetScript("OnEnter", function(self)
		local full = sumBar._summaryFullText or (summaryFs.GetText and summaryFs:GetText())
		local gt = _G.GameTooltip
		if not (gt and full and full ~= "" and type(gt.SetOwner) == "function") then return end
		gt:SetOwner(self, "ANCHOR_BOTTOM")
		if gt.ClearLines then gt:ClearLines() end
		gt:AddLine("Darkmoon Faire Ticket Summary", 1, 0.84, 0.28)
		gt:AddLine(full, 0.92, 0.94, 0.98, true)
		local T = ns.Theme
		if T and type(T.LiftTooltip) == "function" then T.LiftTooltip(gt) end
		gt:Show()
	end)
	summaryHit:SetScript("OnLeave", H.hideTooltip)
	summaryHit:SetScript("OnHide", H.hideTooltip)

	sumBar.summaryFs = summaryFs
	sumBar.summaryHit = summaryHit
	sumBar.tierFilterBtn = tierFilterBtn
	sumBar.npcFilterBtn = npcFilterBtn
	sumBar.modeFilterBtn = modeFilterBtn
	sumBar.resetBtn = resetBtn
	sumBar.shopListBtn = shopListBtn

	view.calcCard = H.buildCalcCard(view)

	local tableCard = H.makeCard(view)
	tableCard:SetPoint("TOPLEFT", view, "TOPLEFT", 0, C.CARD_TOP)
	tableCard:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
	if tableCard.SetClipsChildren then tableCard:SetClipsChildren(true) end
	view.tableCard = tableCard
	H.buildTableCard(view, tableCard)

	local T = ns.Theme
	if T and type(T.RegisterWidget) == "function" then
		T.RegisterWidget(tableCard, UI.ApplyTheme)
	end

	UI._view = view
	UI.ApplyTheme()
	return view
end

function UI.GetSidebarControls()
	return C.EMPTY_SIDEBAR
end

function UI.ApplyTheme()
	local view = UI._view
	if not view then return end
	local pal = H.getPalette()
	local isLight = (pal.mode == "light")
	local btnHl = isLight and C.HL_BTN_LIGHT or C.HL_BTN_DARK

	H.paintCard(view.sumBar, pal)
	H.setTextColor(view.sumBar.summaryFs, pal.text or C.FALLBACK_PAL.text)

	local cc = view.calcCard
	H.paintCard(cc, pal)
	H.setTextColor(cc.itemFs, pal.text or C.FALLBACK_PAL.text)
	H.setTextColor(cc.metaFs, pal.textSecondary or C.FALLBACK_PAL.textSecondary)
	H.setTextColor(cc.targetLbl, pal.textSecondary or C.FALLBACK_PAL.textSecondary)
	if cc.modeBtn and cc.modeBtn.hl then H.setTexColor(cc.modeBtn.hl, btnHl) end
	if cc.targetEdit and cc.targetEdit.SetTextColor and pal.text then
		cc.targetEdit:SetTextColor(pal.text[1] or 1, pal.text[2] or 1, pal.text[3] or 1, 1)
	end

	local tc = view.tableCard
	H.paintCard(tc, pal)
	H.setTexColor(tc.headerSep, pal.separator or C.FALLBACK_PAL.separator)
	if tc.rows then
		for i = 1, #tc.rows do
			local r = tc.rows[i]
			if r and r.shopBtn and r.shopBtn.hl then H.setTexColor(r.shopBtn.hl, btnHl) end
		end
	end
	R.paintHeaders(view)
	R.paintCalculator(view)
	R.paintRowsOnly(view)
end

function R.paintCalculator(view)
	if not (view and view.calcCard) then return end
	local cc = view.calcCard
	local DM = H.getModel()
	local db = H.getDB(view)
	local pal = H.getPalette()
	local bp = H.badgePal(pal)
	local targetTickets = floor(max(0, H.safeNum(db.dmfTargetTickets, 1200) or 1200) + 0.5)

	if cc.targetEdit and not (cc.targetEdit.HasFocus and cc.targetEdit:HasFocus()) then
		local curText = cc.targetEdit.GetText and cc.targetEdit:GetText() or ""
		if curText ~= "" or targetTickets > 0 then
			cc.targetEdit:SetText(tostring(targetTickets))
		end
	end
	if cc.preset50Btn and cc.preset50Btn.SetVariant then
		cc.preset50Btn:SetVariant(targetTickets == 50 and "primary" or "secondary")
	end
	if cc.preset1200Btn and cc.preset1200Btn.SetVariant then
		cc.preset1200Btn:SetVariant(targetTickets == 1200 and "primary" or "secondary")
	end

	local warnCol = (pal and pal.mode == "light") and C.WARN_INK_LIGHT or (pal.accentOrange or C.FALLBACK_PAL.accentOrange)
	local r = H.resolveSelectedRow(view)
	if not r or not DM then
		cc.icon:SetTexture(C.DEFAULT_ICON)
		cc.itemFs:SetText("No matching items")
		cc.metaFs:SetText("Adjust filters to select an item")
		cc.modeBtn:Hide()
		cc.targetLbl:ClearAllPoints()
		cc.targetLbl:SetPoint("LEFT", cc.modeBtn, "LEFT", 0, 0)
		cc.resultFs:SetText("--")
		cc._resultFullText = nil
		if cc.noticeFs then
			local nTxt = "Disclaimer: T1-T4 items lock out at Neutral 500-2,500 rep and cannot finish 1,200 tix alone on 1 char (finish with T5 or alts)."
			cc._noticeFullText = nTxt
			cc.noticeFs:SetText(nTxt)
			H.setTextColor(cc.noticeFs, pal.textMuted or C.FALLBACK_PAL.textMuted)
		end
		if cc.addListBtn and cc.addListBtn.SetEnabled then cc.addListBtn:SetEnabled(false) end
		return
	end

	cc.icon:SetTexture(r.icon or C.DEFAULT_ICON)
	cc.itemFs:SetText(tostring(r.name or ("Item #" .. tostring(r.itemID))))

	local canToggle = (r.hasCraft and r.hasBuy)
	if canToggle then
		if r.mode == "Craft" then
			H.paintRoundedPill(cc.modeBtn._pill, bp.craftBg, bp.craftBrd)
			H.setTextColor(cc.modeBtn.fs, bp.craftTxt)
			cc.modeBtn.fs:SetText("Craft")
		else
			H.paintRoundedPill(cc.modeBtn._pill, bp.buyBg, bp.buyBrd)
			H.setTextColor(cc.modeBtn.fs, bp.buyTxt)
			cc.modeBtn.fs:SetText("Buy*")
		end
		cc.modeBtn:Show()
		cc.targetLbl:ClearAllPoints()
		cc.targetLbl:SetPoint("LEFT", cc.modeBtn, "RIGHT", (view._lastWidth and view._lastWidth < 760) and 4 or 8, 0)
	else
		cc.modeBtn:Hide()
		cc.targetLbl:ClearAllPoints()
		cc.targetLbl:SetPoint("LEFT", cc.modeBtn, "LEFT", 0, 0)
	end

	local plan = DM.CalculatePlan(r, targetTickets)
	if r.isSpecialPet then
		cc.metaFs:SetText(format("%s | Pet Quest (0 tix)", tostring(r.npc)))
	elseif plan and plan.exceedsRepCap then
		cc.metaFs:SetText(format("%s | Lockout: max %dx (%d tix)", tostring(r.tierLabel), plan.maxRepTurnIns or 0, plan.maxTickets or 0))
	else
		cc.metaFs:SetText(format("%s %s | %dx -> %d tix", tostring(r.npcShort), tostring(r.tierLabel), r.qty, r.tickets))
	end

	if cc.noticeFs then
		local nTxt
		if plan and plan.exceedsRepCap then
			nTxt = format(
				"Disclaimer: %s locks out at %s rep (max %dx = %s items / %d tix per char). Cannot reach %s tix alone on 1 char -- finish with T5 or alts.",
				tostring(r.tierLabel), tostring(r.repCutoffLabel), plan.maxRepTurnIns or 0,
				H.comma(view, (plan.maxRepTurnIns or 0) * (r.qty or 1)), plan.maxTickets or 0, H.comma(view, targetTickets))
			H.setTextColor(cc.noticeFs, warnCol)
		elseif r.tier and r.tier >= 1 and r.tier <= 4 then
			nTxt = format(
				"Disclaimer: %s caps at %s rep (max %dx = %d tix per char). You cannot finish 1,200 tix with one T1-T4 item alone -- use T5 past cap or alts.",
				tostring(r.tierLabel), tostring(r.repCutoffLabel), r.maxRepTurnIns or 0, r.maxTicketsBeforeLockout or 0)
			H.setTextColor(cc.noticeFs, warnCol)
		else
			nTxt = "Disclaimer: T5 items repeat endlessly to 1,200 tix on 1 char. T1-T4 items lock out at Neutral 500-2,500 rep and cannot finish 1,200 tix alone."
			H.setTextColor(cc.noticeFs, pal.textSecondary or C.FALLBACK_PAL.textSecondary)
		end
		cc._noticeFullText = nTxt
		cc.noticeFs:SetText(nTxt)
	end

	if not plan or plan.turnIns <= 0 then
		cc._resultFullText = nil
		cc.resultFs:SetText("Enter Tickets > 0")
		H.setTextColor(cc.resultFs, pal.textMuted or C.FALLBACK_PAL.textMuted)
		if cc.addListBtn and cc.addListBtn.SetEnabled then cc.addListBtn:SetEnabled(false) end
		return
	end

	if cc.addListBtn and cc.addListBtn.SetEnabled then cc.addListBtn:SetEnabled(true) end
	if plan.isSpecialPet then
		local petFull = format("Jubling Pet: %dx = %s (bring 2+ to lure)", plan.itemQty, H.money(view, plan.totalCost))
		cc._resultFullText = petFull
		cc.resultFs:SetText((view._lastWidth and view._lastWidth < 760)
			and format("Pet: %dx = %s", plan.itemQty, H.money(view, plan.totalCost)) or petFull)
		H.setTextColor(cc.resultFs, bp.petTxt)
	else
		local actWord = (plan.mode == "Craft") and "Craft" or "Buy"
		local batchNote = (plan.mode == "Craft" and (r.craftNumMade or 1) > 1 and plan.craftBatches > 0)
			and format(" (%dc)", plan.craftBatches) or ""
		local capNote = plan.exceedsRepCap and format(" [Max %d]", plan.maxRepTurnIns or 0) or ""
		local costStr = H.money(view, plan.totalCost)
		local pptStr = plan.pricePerTicket and (H.money(view, plan.pricePerTicket) .. "/tix") or "--"
		local fullRes = format("%dx = %s %s%s | %s (%s)%s",
			plan.turnIns, actWord, H.comma(view, plan.itemQty), batchNote, costStr, pptStr, capNote)
		cc._resultFullText = fullRes
		if view._lastWidth and view._lastWidth < 760 then
			cc.resultFs:SetText(format("%dx %s | %s%s", plan.turnIns, actWord, costStr, capNote))
		else
			cc.resultFs:SetText(fullRes)
		end
		H.setTextColor(cc.resultFs, plan.exceedsRepCap and warnCol or H.goldInk(pal))
	end
end

function R.paintHeaders(view)
	local tc = view and view.tableCard
	if not tc then return end
	local pal = H.getPalette()
	local isLight = (pal.mode == "light")
	local hlCol = isLight and C.HL_HDR_LIGHT or C.HL_HDR_DARK
	local activeCol = H.goldInk(pal)
	local idleCol = pal.textSecondary or C.FALLBACK_PAL.textSecondary
	for idx = 1, #C.COLUMNS do
		local hb = tc.headers[idx]
		local col = C.COLUMNS[idx]
		H.setTexColor(hb.hl, hlCol)
		if view._sortCol == col.key then
			hb.fs:SetText(col.label .. (view._sortAsc and " ^" or " v"))
			H.setTextColor(hb.fs, activeCol)
		else
			hb.fs:SetText(col.label)
			H.setTextColor(hb.fs, idleCol)
		end
	end
end

function R.layoutRow(tc, row, idx, colX, colW)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", tc.listFrame, "TOPLEFT", 0, -((idx - 1) * C.ROW_H))
	row:SetPoint("TOPRIGHT", tc.listFrame, "TOPRIGHT", 0, -((idx - 1) * C.ROW_H))
	row:SetHeight(C.ROW_H)

	row.icon:ClearAllPoints()
	row.icon:SetPoint("LEFT", row, "LEFT", colX[1] + 2, 0)
	row.nameFs:ClearAllPoints()
	row.nameFs:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
	row.nameFs:SetWidth(max(40, colW[1] - 26))

	row.npcFs:ClearAllPoints()
	row.npcFs:SetPoint("LEFT", row, "LEFT", colX[2] + 3, 0)
	row.npcFs:SetWidth(max(24, colW[2] - 6))

	row.profFs:ClearAllPoints()
	row.profFs:SetPoint("LEFT", row, "LEFT", colX[3] + 3, 0)
	row.profFs:SetWidth(max(24, colW[3] - 6))

	row.tierPill:SetWidth(min(38, max(24, colW[4] - 4)))
	row.tierPill:ClearAllPoints()
	row.tierPill:SetPoint("CENTER", row, "LEFT", colX[4] + colW[4] * 0.5, 0)

	row.ticketsFs:ClearAllPoints()
	row.ticketsFs:SetPoint("LEFT", row, "LEFT", colX[5] + 2, 0)
	row.ticketsFs:SetWidth(max(20, colW[5] - 5))

	row.buyFs:ClearAllPoints()
	row.buyFs:SetPoint("LEFT", row, "LEFT", colX[6] + 2, 0)
	row.buyFs:SetWidth(max(28, colW[6] - 5))

	row.craftFs:ClearAllPoints()
	row.craftFs:SetPoint("LEFT", row, "LEFT", colX[7] + 2, 0)
	row.craftFs:SetWidth(max(28, colW[7] - 5))

	row.modeBtn:SetWidth(min(46, max(28, colW[8] - 4)))
	row.modeBtn:ClearAllPoints()
	row.modeBtn:SetPoint("CENTER", row, "LEFT", colX[8] + colW[8] * 0.5, 0)

	row.turnInFs:ClearAllPoints()
	row.turnInFs:SetPoint("LEFT", row, "LEFT", colX[9] + 2, 0)
	row.turnInFs:SetWidth(max(28, colW[9] - 5))

	row.perTicketFs:ClearAllPoints()
	row.perTicketFs:SetPoint("LEFT", row, "LEFT", colX[10] + 2, 0)
	row.perTicketFs:SetWidth(max(30, colW[10] - 5))

	row.shopBtn:SetWidth(min(58, max(36, colW[11] - 4)))
	row.shopBtn:ClearAllPoints()
	row.shopBtn:SetPoint("CENTER", row, "LEFT", colX[11] + colW[11] * 0.5, 0)
end

function R.paintShopButton(view, row, r, pal)
	local bp = H.badgePal(pal)
	local qTurns = H.getRowQueuedCounts(view, r)
	if qTurns > 0 then
		H.paintRoundedPill(row.shopBtn._pill, bp.qBg, bp.qBrd)
		H.setTextColor(row.shopBtn.fs, bp.qTxt)
		row.shopBtn.fs:SetText("x" .. tostring(qTurns))
	else
		H.paintRoundedPill(row.shopBtn._pill, bp.actBg, bp.actBrd)
		H.setTextColor(row.shopBtn.fs, bp.actTxt)
		row.shopBtn.fs:SetText(r.mode == "Craft" and "+ Craft" or "+ Buy")
	end
end

function R.paintShoppingOnly(view)
	if not (view and view.tableCard and view.tableCard.rows) then return end
	local pal = H.getPalette()
	for _, row in ipairs(view.tableCard.rows) do
		if row._row and row.IsShown and row:IsShown() then
			R.paintShopButton(view, row, row._row, pal)
		end
	end
end

function R.paintSingleRow(view, row, r, dataIdx, pal)
	local isLight = (pal.mode == "light")
	local bp = H.badgePal(pal)
	row._row = r

	local isSel = (view._selectedItemID ~= nil and view._selectedItemID == r.itemID)
	local bgCol = isSel and (isLight and C.SEL_LIGHT or C.SEL_DARK)
		or (((dataIdx % 2) == 0) and (isLight and C.STRIPE_LIGHT or C.STRIPE_DARK) or C.CLEAR_COL)
	H.setTexColor(row.bg, bgCol)
	H.setTexColor(row.hoverBg, isLight and C.HOVER_LIGHT or C.HOVER_DARK)
	local sepCol = pal.separator or C.FALLBACK_PAL.separator
	row.sep:SetColorTexture(sepCol[1], sepCol[2], sepCol[3], (sepCol[4] or 0.4) * 0.42)

	row.icon:SetTexture(r.icon or C.DEFAULT_ICON)
	local ownTag = ((r.owned or 0) >= r.qty) and " (Own)" or ""
	row.nameFs:SetText(format("%dx %s%s", r.qty, tostring(r.name or ("Item #" .. tostring(r.itemID))), ownTag))
	H.setTextColor(row.nameFs, pal.text or C.FALLBACK_PAL.text)

	row.npcFs:SetText(tostring(r.npcShort or r.npc))
	H.setTextColor(row.npcFs, pal.textSecondary or C.FALLBACK_PAL.textSecondary)

	row.profFs:SetText(tostring(r.profSkillLabel or "--"))
	H.setTextColor(row.profFs, r.canCraft and (pal.accentGreen or C.FALLBACK_PAL.accentGreen) or (pal.textSecondary or C.FALLBACK_PAL.textSecondary))

	if r.isSpecialPet then
		H.paintRoundedPill(row.tierPill._pill, bp.petBg, bp.petBrd)
		H.setTextColor(row.tierPill.fs, bp.petTxt)
	elseif r.repeatableAtCap then
		H.paintRoundedPill(row.tierPill._pill, bp.t5Bg, bp.t5Brd)
		H.setTextColor(row.tierPill.fs, bp.t5Txt)
	else
		H.paintRoundedPill(row.tierPill._pill, bp.tLowBg, bp.tLowBrd)
		H.setTextColor(row.tierPill.fs, bp.tLowTxt)
	end
	row.tierPill.fs:SetText(tostring(r.tierLabel))

	if r.isSpecialPet then
		row.ticketsFs:SetText("Pet")
		H.setTextColor(row.ticketsFs, bp.petTxt)
	else
		row.ticketsFs:SetText("+" .. tostring(r.tickets))
		H.setTextColor(row.ticketsFs, H.blueInk(pal))
	end

	row.buyFs:SetText(H.money(view, r.buyTurnInTotal))
	H.setTextColor(row.buyFs, (r.mode == "Buy" and r.buyTurnInTotal) and (pal.text or C.FALLBACK_PAL.text) or (pal.textSecondary or C.FALLBACK_PAL.textSecondary))

	if r.craftable then
		row.craftFs:SetText(H.money(view, r.craftTurnInTotal))
		if r.craftCheaper then
			H.setTextColor(row.craftFs, H.blueInk(pal))
		else
			H.setTextColor(row.craftFs, pal.textSecondary or C.FALLBACK_PAL.textSecondary)
		end
	else
		row.craftFs:SetText("--")
		H.setTextColor(row.craftFs, pal.textMuted or C.FALLBACK_PAL.textMuted)
	end

	local canToggle = (r.hasCraft and r.hasBuy)
	if r.mode == "Craft" then
		H.paintRoundedPill(row.modeBtn._pill, bp.craftBg, bp.craftBrd)
		H.setTextColor(row.modeBtn.fs, bp.craftTxt)
	else
		H.paintRoundedPill(row.modeBtn._pill, bp.buyBg, bp.buyBrd)
		H.setTextColor(row.modeBtn.fs, bp.buyTxt)
	end
	row.modeBtn.fs:SetText((canToggle and r.mode == "Buy") and "Buy*" or tostring(r.mode))
	H.setTexColor(row.modeBtn.hl, canToggle and (isLight and C.HL_BTN_LIGHT or C.HL_BTN_DARK) or C.CLEAR_COL)

	row.turnInFs:SetText(H.money(view, r.turnInTotal))
	H.setTextColor(row.turnInFs, pal.text or C.FALLBACK_PAL.text)

	if r.isSpecialPet then
		row.perTicketFs:SetText("Pet")
		H.setTextColor(row.perTicketFs, bp.petTxt)
	else
		row.perTicketFs:SetText(r.pricePerTicket and H.money(view, r.pricePerTicket) or "--")
		local pCol = (r.isBestOverall or r.isBestUnlimited) and (pal.accentGreen or C.FALLBACK_PAL.accentGreen) or H.goldInk(pal)
		H.setTextColor(row.perTicketFs, pCol)
	end

	R.paintShopButton(view, row, r, pal)
end

function R.paintRowsOnly(view)
	local tc = view and view.tableCard
	if not tc then return end
	local rows = view._rows or C.EMPTY_TBL
	local pal = H.getPalette()
	local visibleRows = view._visibleRows or 16
	if tc.listFrame and tc.listFrame.GetHeight then
		local lh = H.safeNum(tc.listFrame:GetHeight(), 0) or 0
		if lh > 40 then visibleRows = H.clamp(floor(lh / C.ROW_H), 1, C.POOL_ROWS) end
	end

	tc.scrollbar:Update(#rows, visibleRows, view._scrollOffset or 0)
	local off = tc.scrollbar._offset or 0
	view._scrollOffset = off

	for i = 1, C.POOL_ROWS do
		local row = tc.rows[i]
		local dataIdx = off + i
		local r = (i <= visibleRows) and rows[dataIdx] or nil
		if r then
			R.paintSingleRow(view, row, r, dataIdx, pal)
			row:Show()
		else
			row._row = nil
			row:Hide()
		end
	end
end

function R.sortRowsByQueued(view)
	local rows = view._rows
	if type(rows) ~= "table" or #rows <= 1 then return end
	local asc = (view._sortAsc == true)
	local qMap = {}
	for i = 1, #rows do
		local r = rows[i]
		qMap[r] = H.getRowQueuedCounts(view, r)
	end
	tsort(rows, function(a, b)
		local qa = qMap[a] or 0
		local qb = qMap[b] or 0
		if qa ~= qb then
			if asc then return qa < qb else return qa > qb end
		end
		local pa, pb = a.pricePerTicket, b.pricePerTicket
		if pa ~= nil and pb ~= nil and pa ~= pb then
			return pa < pb
		elseif (pa ~= nil) ~= (pb ~= nil) then
			return pa ~= nil
		end
		return (a.itemID or 0) < (b.itemID or 0)
	end)
end

function R.sortAndPaintRows(view)
	if view._sortCol == "queued" then
		R.sortRowsByQueued(view)
	else
		local DM = H.getModel()
		if DM and type(DM.SortRows) == "function" then
			DM.SortRows(view._rows, view._sortCol, view._sortAsc)
		end
	end
	R.paintHeaders(view)
	R.paintCalculator(view)
	R.paintRowsOnly(view)
end

function UI.Refresh(ctx)
	local view = UI._view
	if not view then return end
	if type(ctx) == "table" then view._ctx = ctx end
	local DM = H.getModel()
	if not DM then return end

	local db = H.getDB(view)
	local c = view._ctx or {}
	local targetTickets = floor(max(0, H.safeNum(db.dmfTargetTickets, 1200) or 1200) + 0.5)
	local rows, summary = DM.BuildRows({
		search = c.search or "",
		tierFilter = db.dmfTierFilter or "all",
		npcFilter = db.dmfNpcFilter or "all",
		mode = db.dmfMode or "cheapest",
		rowOverrides = db.dmfModeOverrides,
		subCraftMode = c.subCraftMode or db.subCraftMode or "smart",
		subCraftOverrides = c.subCraftOverrides or db.subCraftOverrides,
		profMap = c.profMap,
		repState = c.repState,
		ownedCounts = c.countsByID or c.counts,
		targetTickets = targetTickets,
	})
	view._rows = rows
	view._summary = summary

	local sb = view.sumBar
	sb.tierFilterBtn:SetText(H.findLabel(DM.TIER_FILTERS, db.dmfTierFilter or "all"))
	sb.npcFilterBtn:SetText(H.findLabel(DM.NPC_FILTERS, db.dmfNpcFilter or "all"))
	sb.modeFilterBtn:SetText(H.findLabel(DM.MODES, db.dmfMode or "cheapest"))

	local bAll, bUnl = summary.bestOverall, summary.bestUnlimited
	local sAll = bAll and format("%s %s/tix", tostring(bAll.name), H.money(view, bAll.pricePerTicket)) or "--"
	local sUnl = bUnl and format("%s %s/tix", tostring(bUnl.name), H.money(view, bUnl.pricePerTicket)) or "--"
	local fullSum = format("Best: %s | T5: %s | Bags: %s tix", sAll, sUnl, H.comma(view, summary.ticketsOwned or 0))
	sb._summaryFullText = fullSum
	if view._lastWidth and view._lastWidth < 760 then
		local sAllShort = bAll and (H.money(view, bAll.pricePerTicket) .. "/tix") or "--"
		local sUnlShort = bUnl and (H.money(view, bUnl.pricePerTicket) .. "/tix") or "--"
		sb.summaryFs:SetText(format("Best: %s | T5: %s | %s tix", sAllShort, sUnlShort, H.comma(view, summary.ticketsOwned or 0)))
	else
		sb.summaryFs:SetText(fullSum)
	end

	R.sortAndPaintRows(view)
end

function UI.RepaintShoppingQty()
	if UI._view then R.paintShoppingOnly(UI._view) end
end

function UI.Layout(width, height)
	local view = UI._view
	if not view then return end
	local w = max(620, floor(H.safeNum(width, C.DEFAULT_W) or C.DEFAULT_W))
	local h = max(360, floor(H.safeNum(height, C.DEFAULT_H) or C.DEFAULT_H))
	local prevCompact = (view._lastWidth ~= nil and view._lastWidth < 760)
	local compactBar = w < 760
	view._lastWidth = w

	-- Adapt Calculator left item width and compact controls cleanly for 620px..1600px+ widths
	local cc = view.calcCard
	if cc and cc.itemFs and cc.metaFs then
		local itemW = (w >= 1100 and 216) or (w >= 860 and 172) or (compactBar and 104 or 132)
		cc.itemFs:SetWidth(itemW)
		cc.metaFs:SetWidth(itemW)
		if cc.modeBtn then
			cc.modeBtn:ClearAllPoints()
			cc.modeBtn:SetPoint("LEFT", cc.icon, "RIGHT", 8 + itemW + (compactBar and 4 or 6), 0)
			cc.modeBtn:SetWidth(compactBar and 42 or 48)
		end
		if cc.targetEdit then cc.targetEdit:SetWidth(compactBar and 40 or 46) end
		if cc.preset50Btn then cc.preset50Btn:SetWidth(compactBar and 26 or 30) end
		if cc.preset1200Btn then cc.preset1200Btn:SetWidth(compactBar and 38 or 44) end
		if cc.addListBtn then
			cc.addListBtn:SetWidth(compactBar and 74 or 92)
			cc.addListBtn:SetText(compactBar and "+ Add" or "+ Add to List")
		end
	end

	-- Adapt top sumBar button widths on narrow 620px windows so summary text remains visible
	local sb = view.sumBar
	if sb then
		sb.tierFilterBtn:SetWidth(compactBar and 72 or 92)
		sb.npcFilterBtn:SetWidth(compactBar and 58 or 74)
		sb.modeFilterBtn:SetWidth(compactBar and 82 or 104)
		sb.resetBtn:SetWidth(compactBar and 40 or 48)
		sb.shopListBtn:SetWidth(compactBar and 78 or 96)
		if prevCompact ~= compactBar and view._summary then
			local bAll, bUnl = view._summary.bestOverall, view._summary.bestUnlimited
			if compactBar then
				local sAllShort = bAll and (H.money(view, bAll.pricePerTicket) .. "/tix") or "--"
				local sUnlShort = bUnl and (H.money(view, bUnl.pricePerTicket) .. "/tix") or "--"
				sb.summaryFs:SetText(format("Best: %s | T5: %s | %s tix", sAllShort, sUnlShort, H.comma(view, view._summary.ticketsOwned or 0)))
			elseif sb._summaryFullText then
				sb.summaryFs:SetText(sb._summaryFullText)
			end
		end
	end
	if prevCompact ~= compactBar then
		R.paintCalculator(view)
	end

	local tc = view.tableCard
	local bodyW = max(560, w - (C.SCROLL_W + 18))
	local colW = view._colW
	local colX = view._colX
	local baseSum, minSum, totalGrow = 0, 0, 0
	for idx = 1, #C.COLUMNS do
		local col = C.COLUMNS[idx]
		baseSum = baseSum + col.w
		minSum = minSum + col.minW
		totalGrow = totalGrow + (col.grow or 0)
	end

	if bodyW >= baseSum and totalGrow > 0 then
		local extra = bodyW - baseSum
		local used = 0
		for idx = 2, #C.COLUMNS do
			local col = C.COLUMNS[idx]
			local cw = col.w + floor(extra * ((col.grow or 0) / totalGrow))
			colW[idx] = cw
			used = used + cw
		end
		colW[1] = max(C.COLUMNS[1].minW, bodyW - used)
	else
		local targetFixed = max(240, bodyW - C.COLUMNS[1].minW)
		local minFixed = minSum - C.COLUMNS[1].minW
		local scale = targetFixed / max(1, minFixed)
		local used = 0
		for idx = 2, #C.COLUMNS do
			local cw = max(28, floor(C.COLUMNS[idx].minW * scale + 0.5))
			colW[idx] = cw
			used = used + cw
		end
		colW[1] = max(60, bodyW - used)
	end

	local x = 0
	for idx = 1, #C.COLUMNS do
		colX[idx] = x
		local hb = tc.headers[idx]
		hb:ClearAllPoints()
		hb:SetPoint("TOPLEFT", tc.header, "TOPLEFT", x, 0)
		hb:SetWidth(colW[idx])
		x = x + colW[idx]
	end

	for i = 1, C.POOL_ROWS do
		R.layoutRow(tc, tc.rows[i], i, colX, colW)
	end
	local bodyH = max(C.ROW_H, h - (116 + C.THEAD_H + 12))
	view._visibleRows = H.clamp(floor(bodyH / C.ROW_H), 1, C.POOL_ROWS)
	R.paintRowsOnly(view)
end

UI._C = C
UI._H = H
UI._R = R

if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterDarkmoonTickets) == "function" then
	_G.MerchantMasterAPI.RegisterDarkmoonTickets(UI)
end
