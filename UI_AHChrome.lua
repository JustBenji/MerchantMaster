local ADDON, ns = ...
local AHChrome = {}
ns.AHChrome = AHChrome

;(function()
	local function isSecretVal(v)
		return _G.issecretvalue ~= nil and _G.issecretvalue(v) == true
	end

	local function isSecretTbl(v)
		return type(v) == "table" and _G.issecrettable ~= nil and _G.issecrettable(v) == true
	end

	local function readable(v)
		return not isSecretVal(v) and not isSecretTbl(v)
	end

	local function trimStr(s)
		if not readable(s) or type(s) ~= "string" then return "" end
		return s:match("^%s*(.-)%s*$") or ""
	end

	-----------------------------------------------------------------------------------------------
	-- 1. Shared MM Sell Visual-Parity Palette & Chrome Constants
	-----------------------------------------------------------------------------------------------
	local WELL_GRAD_TOP = { 0.068, 0.070, 0.076, 0.44 }
	local WELL_GRAD_BOT = { 0.022, 0.023, 0.026, 0.70 }
	local HDR_METAL_TOP = { 0.165, 0.180, 0.212, 0.96 }
	local HDR_METAL_BOT = { 0.106, 0.118, 0.141, 0.96 }

	AHChrome.WELL_GRAD_TOP = WELL_GRAD_TOP
	AHChrome.WELL_GRAD_BOT = WELL_GRAD_BOT
	AHChrome.HDR_METAL_TOP = HDR_METAL_TOP
	AHChrome.HDR_METAL_BOT = HDR_METAL_BOT

	local STATIC = {
		fmtOptsUnsigned = { section = "mm_sell", signed = false },
		fmtOptsSigned = { section = "mm_sell", signed = true },
		qualLightText = { 0.10, 0.12, 0.16 },
		qualLightGreen = { 0.10, 0.56, 0.24 },
		qualFb = {
			[0] = { 0.62, 0.62, 0.62 },
			[1] = { 0.96, 0.96, 0.96 },
			[2] = { 0.12, 1.00, 0.00 },
			[3] = { 0.00, 0.44, 0.87 },
			[4] = { 0.64, 0.21, 0.93 },
			[5] = { 1.00, 0.50, 0.00 },
		},
		noticeFillLDanger = { 0.98, 0.90, 0.90, 1.0 },
		noticeFillLPos = { 0.88, 0.96, 0.90, 1.0 },
		noticeFillLWarn = { 0.99, 0.95, 0.86, 1.0 },
		noticeFillLInfo = { 0.90, 0.94, 0.98, 1.0 },
		noticeFillDDanger = { 0.14, 0.03, 0.04, 0.95 },
		noticeFillDWarn = { 0.16, 0.10, 0.02, 0.95 },
		noticeFillDDef = { 0.045, 0.045, 0.048, 0.94 },
		noticeStrokeLDanger = { 0.85, 0.24, 0.24, 0.85 },
		noticeStrokeLWarn = { 0.82, 0.48, 0.08, 0.85 },
		noticeStrokeLPos = { 0.12, 0.56, 0.28, 0.75 },
		noticeStrokeLInfo = { 0.10, 0.46, 0.82, 0.75 },
		noticeStrokeDDanger = { 0.94, 0.34, 0.34, 0.76 },
		noticeStrokeDWarn = { 0.96, 0.64, 0.18, 0.82 },
		noticeStrokeDDef = { 0.725, 0.541, 0.180, 0.74 },
		idleFillL = { 0.93, 0.94, 0.96, 0.85 },
		idleStrokeL = { 0.00, 0.00, 0.00, 0.12 },
		subtleBorderD = { 0.541, 0.451, 0.251, 0.70 },
		btnInactFillL = { 0.90, 0.92, 0.96, 1.0 },
		btnInactFillD = { 0.062, 0.066, 0.074, 0.92 },
		btnInactTextL = { 0.12, 0.15, 0.19, 1.0 },
		btnInactTextD = { 0.92, 0.91, 0.88, 1.0 },
		btnActFillL = { 0.00, 0.48, 0.22, 1.0 },
		btnActFillD = { 0.09, 0.36, 0.21, 0.98 },
		btnActStrokeL = { 0.00, 0.36, 0.16, 1.0 },
		btnActStrokeD = { 0.24, 0.92, 0.54, 0.95 },
		btnActText = { 1.0, 1.0, 1.0, 1.0 },
		subtleBorderL = { 0.00, 0.00, 0.00, 0.14 },
		goldBorderD = { 0.725, 0.541, 0.180, 0.82 },
	}

	function AHChrome.GetPal()
		local active = ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()
		if active then return active end
		if ns.Theme and ns.Theme.PALETTES and ns.Theme.GetMode then
			local p = ns.Theme.PALETTES[ns.Theme.GetMode()]
			if p then return p end
		end
		return (ns.Theme and (ns.Theme.PALETTE or ns.Theme.COLORS)) or {}
	end

	function AHChrome.IsLightTheme()
		return ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() == "light" and true or false
	end

	function AHChrome.PalHex(key, fb)
		if ns.Theme and type(ns.Theme.PalHex) == "function" then
			return ns.Theme.PalHex(key, fb)
		end
		local p = AHChrome.GetPal()
		return "|cff" .. tostring((p and p[key]) or fb or "ffffff")
	end

	function AHChrome.ApplyVerticalGradient(tex, topCol, botCol)
		if not (tex and topCol and botCol) then return end
		if ns.Theme and type(ns.Theme.SetGradientFill) == "function" then
			local ok = pcall(ns.Theme.SetGradientFill, tex, "VERTICAL", topCol, botCol)
			if ok then return end
		end
		if tex.SetColorTexture then
			tex:SetColorTexture(
				((topCol[1] or 0) + (botCol[1] or 0)) * 0.5,
				((topCol[2] or 0) + (botCol[2] or 0)) * 0.5,
				((topCol[3] or 0) + (botCol[3] or 0)) * 0.5,
				((topCol[4] or 1) + (botCol[4] or 1)) * 0.5
			)
		end
	end

	function AHChrome.DecorateObsidianWell(frame, kind, cornerSize)
		if not frame then return end
		local depthTex = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
		depthTex:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
		depthTex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
		frame.wellDepthTex = depthTex

		local marbleTex = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
		marbleTex:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
		marbleTex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
		if marbleTex.SetTexture then
			pcall(marbleTex.SetTexture, marbleTex, "Interface\\FrameGeneral\\UI-Background-Marble", "REPEAT", "REPEAT")
		end
		if marbleTex.SetHorizTile then pcall(marbleTex.SetHorizTile, marbleTex, true) end
		if marbleTex.SetVertTile then pcall(marbleTex.SetVertTile, marbleTex, true) end
		marbleTex:SetVertexColor(0.22, 0.22, 0.24, 0.34)
		frame.wellMarbleTex = marbleTex

		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			frame.innerRim = ns.Theme.NineApple(frame, kind or "glass_r8", false,
				{ 0.267, 0.278, 0.302, 0.60 },
				{ layer = "BORDER", strokeLayer = "BORDER", sub = 2, inset = 1, cornerSize = math.max(3, (cornerSize or 8) - 1), noSpecular = true })
		end
	end

	function AHChrome.ClearObsidianWell(frame)
		if not frame then return end
		frame._obsWellKey = nil
		frame._obsOuterR, frame._obsOuterG, frame._obsOuterB, frame._obsOuterA = nil, nil, nil, nil
		if frame.wellDepthTex then frame.wellDepthTex:Hide() end
		if frame.wellMarbleTex then frame.wellMarbleTex:Hide() end
		if frame.innerRim then frame.innerRim:SetShown(false) end
	end

	function AHChrome.PaintObsidianWell(frame, isLight, outerStroke, rimAlpha)
		if not frame then return end
		local rAlpha = rimAlpha or 0.60
		local key = isLight and "L" or ("D:" .. tostring(rAlpha))
		if frame._obsWellKey ~= key then
			frame._obsWellKey = key
			if isLight then
				frame._obsOuterR, frame._obsOuterG, frame._obsOuterB, frame._obsOuterA = nil, nil, nil, nil
				if frame.wellDepthTex and frame.wellDepthTex:IsShown() then frame.wellDepthTex:Hide() end
				if frame.wellMarbleTex and frame.wellMarbleTex:IsShown() then frame.wellMarbleTex:Hide() end
				if frame.innerRim then frame.innerRim:SetShown(false) end
			else
				if frame.wellDepthTex then
					AHChrome.ApplyVerticalGradient(frame.wellDepthTex, WELL_GRAD_TOP, WELL_GRAD_BOT)
					if not frame.wellDepthTex:IsShown() then frame.wellDepthTex:Show() end
				end
				if frame.wellMarbleTex then
					frame.wellMarbleTex:SetVertexColor(0.22, 0.22, 0.24, 0.34)
					if not frame.wellMarbleTex:IsShown() then frame.wellMarbleTex:Show() end
				end
				if frame.innerRim then
					frame.innerRim:SetStroke(0.267, 0.278, 0.302, rAlpha)
					frame.innerRim:SetShown(true)
				end
			end
		end
		if (not isLight) and frame.plate and outerStroke then
			local oa = outerStroke[4] or 0.80
			if frame._obsOuterR ~= outerStroke[1] or frame._obsOuterG ~= outerStroke[2]
				or frame._obsOuterB ~= outerStroke[3] or frame._obsOuterA ~= oa then
				frame._obsOuterR, frame._obsOuterG, frame._obsOuterB, frame._obsOuterA = outerStroke[1], outerStroke[2], outerStroke[3], oa
				frame.plate:SetStroke(outerStroke[1], outerStroke[2], outerStroke[3], oa)
			end
		end
	end

	local coinOvUnsigned = {}
	local coinOvSigned = {}
	local coinOvCount = 0
	local coinOvPalRef = nil
	local coinOvMode = nil
	local coinOvSkin = nil
	local coinOvCurCol = nil
	local COIN_OV_CACHE_MAX = 64

	function AHChrome.FormatCoinMoney(copper, overrideHex, signed)
		if copper == nil then return AHChrome.PalHex("hexMuted", "98989d") .. "-|r" end
		if ns.Theme and ns.Theme.FormatCurrency then
			if type(overrideHex) == "string" and overrideHex ~= "" then
				local p = AHChrome.GetPal()
				local st = ns.Theme.GetCurrencySectionState and ns.Theme.GetCurrencySectionState("mm_sell")
				local isCurCol = (st and st.colorMode == "currency") and true or false
				local modeKey = (p and p.mode) or ""
				local skinKey = (p and p.skin) or (ns.Theme.GetSkin and ns.Theme.GetSkin()) or ""
				if coinOvPalRef ~= p or coinOvMode ~= modeKey or coinOvSkin ~= skinKey or coinOvCurCol ~= isCurCol then
					for k in pairs(coinOvUnsigned) do coinOvUnsigned[k] = nil end
					for k in pairs(coinOvSigned) do coinOvSigned[k] = nil end
					coinOvCount = 0
					coinOvPalRef = p
					coinOvMode = modeKey
					coinOvSkin = skinKey
					coinOvCurCol = isCurCol
				end
				local bucket = signed and coinOvSigned or coinOvUnsigned
				local fmtOpts = bucket[overrideHex]
				if not fmtOpts then
					if coinOvCount >= COIN_OV_CACHE_MAX then
						for k in pairs(coinOvUnsigned) do coinOvUnsigned[k] = nil end
						for k in pairs(coinOvSigned) do coinOvSigned[k] = nil end
						coinOvCount = 0
					end
					local cleanHex = overrideHex:gsub("^|cff", ""):gsub("^|c%x%x", "")
					local ovPal = {
						hexText     = cleanHex,
						hexPositive = cleanHex,
						hexRed      = cleanHex,
						hexGold     = isCurCol and cleanHex or ((p and p.hexGold) or "ffd60a"),
						hexSilver   = isCurCol and cleanHex or ((p and p.hexSilver) or "c7c7cc"),
						hexCopper   = isCurCol and cleanHex or ((p and p.hexCopper) or "e08a5e"),
						hexMuted    = (p and p.hexMuted) or "98989d",
					}
					fmtOpts = { section = "mm_sell", signed = signed and true or false, paletteOverride = ovPal }
					bucket[overrideHex] = fmtOpts
					coinOvCount = coinOvCount + 1
				end
				return ns.Theme.FormatCurrency(copper, fmtOpts)
			end
			return ns.Theme.FormatCurrency(copper, signed and STATIC.fmtOptsSigned or STATIC.fmtOptsUnsigned)
		end
		local num = tonumber(copper) or 0
		local sign = num < 0 and "-" or (signed and num > 0 and "+" or "")
		local v = math.floor(math.abs(num) + 0.5)
		local g = math.floor(v / 10000)
		local s = math.floor((v % 10000) / 100)
		local c = v % 100
		local cGold = ns.COIN_GOLD or "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11:1:0|t"
		local cSilver = ns.COIN_SILVER or "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11:1:0|t"
		local cCopper = ns.COIN_COPPER or "|TInterface\\MoneyFrame\\UI-CopperIcon:11:11:1:0|t"
		local ov = nil
		if type(overrideHex) == "string" and overrideHex ~= "" then
			ov = (overrideHex:sub(1, 2) == "|c") and overrideHex or ("|cff" .. overrideHex)
		end
		local gHex = ov or AHChrome.PalHex("hexGold", "ffd60a")
		local sHex = ov or AHChrome.PalHex("hexSilver", "c7c7cc")
		local cHex = ov or AHChrome.PalHex("hexCopper", "e08a5e")
		if g > 0 then
			local out = sign .. gHex .. tostring(g) .. "|r" .. cGold
			if s > 0 or c > 0 then
				out = out .. " " .. sHex .. string.format("%02d", s) .. "|r" .. cSilver
			end
			if c > 0 then
				out = out .. " " .. cHex .. string.format("%02d", c) .. "|r" .. cCopper
			end
			return out
		elseif s > 0 then
			local out = sign .. sHex .. tostring(s) .. "|r" .. cSilver
			if c > 0 then
				out = out .. " " .. cHex .. string.format("%02d", c) .. "|r" .. cCopper
			end
			return out
		else
			return sign .. cHex .. tostring(c) .. "|r" .. cCopper
		end
	end

	function AHChrome.ApplySafeFont(fs, size, weight)
		if not fs then return end
		if ns.Theme and ns.Theme.ApplyFont then
			ns.Theme.ApplyFont(fs, size, weight)
		elseif ns.Theme and ns.Theme.SetFont then
			ns.Theme.SetFont(fs, size, "")
		end
	end

	function AHChrome.ResolveIconTex(itemID, spellID)
		if itemID and itemID > 0 then
			local tex = (_G.C_Item and _G.C_Item.GetItemIconByID and _G.C_Item.GetItemIconByID(itemID))
				or (_G.GetItemIcon and _G.GetItemIcon(itemID))
			if tex then return tex end
		end
		if spellID and spellID > 0 then
			local stex = (_G.C_Spell and _G.C_Spell.GetSpellTexture and _G.C_Spell.GetSpellTexture(spellID))
				or (_G.GetSpellTexture and _G.GetSpellTexture(spellID))
			if stex then return stex end
		end
		return ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark"
	end

	function AHChrome.GetQualityRGB(q)
		if AHChrome.IsLightTheme() then
			local p = AHChrome.GetPal()
			if (q or 1) == 1 then
				local c = (p and p.text) or STATIC.qualLightText
				return c[1], c[2], c[3]
			elseif q == 2 then
				local c = (p and p.accentGreen) or STATIC.qualLightGreen
				return c[1], c[2], c[3]
			end
		end
		if ns.GetItemQualityColor then
			local r, g, b = ns.GetItemQualityColor(q or 1)
			if r and g and b then return r, g, b end
		end
		if _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[q or 1] then
			local c = _G.ITEM_QUALITY_COLORS[q or 1]
			return c.r or 1, c.g or 1, c.b or 1
		end
		local c = STATIC.qualFb[q or 1] or STATIC.qualFb[1]
		return c[1], c[2], c[3]
	end

	function AHChrome.BuildSubTabButton(parent, label, width)
		local w = tonumber(width) or 112
		local h = 24
		if ns.Theme and type(ns.Theme.CreateFramedButton) == "function" then
			return ns.Theme.CreateFramedButton(parent, w, h, label, 10, { pulse = true })
		end
		local b = _G.CreateFrame("Button", nil, parent)
		b:SetSize(w, h)
		b._enabled = true
		b._label = tostring(label or "")
		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetAllPoints(b)
		fs:SetText(b._label)
		b.fs = fs
		function b:PaintStyle() end
		function b:PlayPressPulse() end
		function b:SetEnabled(en) self._enabled = (en == true) end
		function b:IsEnabled() return self._enabled ~= false end
		function b:SetText(txt) self._label = tostring(txt or ""); fs:SetText(self._label) end
		function b:GetText() return self._label end
		return b
	end

	local function getSkinKey()
		return (ns.Theme and type(ns.Theme.GetSkin) == "function" and ns.Theme.GetSkin()) or "default"
	end

	function AHChrome.SetShownCached(w, show)
		if not w then return end
		local want = (show == true)
		if w.IsShown then
			local cur = w:IsShown() and true or false
			if cur == want then return end
		end
		if want then
			if w.Show then w:Show() end
		else
			if w.Hide then w:Hide() end
		end
	end

	function AHChrome.SetFontTextCached(fs, txt)
		if not fs then return end
		if fs._mmCachedText == txt then return end
		fs._mmCachedText = txt
		fs:SetText(txt)
	end

	function AHChrome.SetButtonTextCached(btn, txt)
		if not btn then return end
		if btn._mmCachedText == txt then return end
		btn._mmCachedText = txt
		btn:SetText(txt)
	end

	function AHChrome.SetButtonEnabledCached(btn, en)
		if not btn then return end
		local b = (en == true)
		if btn._mmCachedEnabled == b then return end
		btn._mmCachedEnabled = b
		btn:SetEnabled(b)
	end

	function AHChrome.PaintButtonCached(btn, sig, fill, stroke, textCol, opt4, opt5)
		if not btn then return end
		if btn._mmLastPaintSig == sig then return end
		btn._mmLastPaintSig = sig
		if type(btn.PaintStyle) == "function" then
			btn:PaintStyle(fill, stroke, textCol, opt4, opt5)
		end
	end

	function AHChrome.SyncButtonStateAndPaint(btn, en, sig, fill, stroke, textCol, opt4, opt5)
		if not btn then return end
		local b = (en == true)
		local enChanged = (btn._mmCachedEnabled ~= b)
		local styleChanged = (btn._mmLastPaintSig ~= sig)
		if (not enChanged) and (not styleChanged) then return end
		if enChanged and styleChanged and btn._pulseRestore and btn.plate then
			btn._fill = (type(fill) == "table") and fill or nil
			btn._stroke = (type(stroke) == "table") and stroke or nil
			btn._textCol = (type(textCol) == "table") and textCol or nil
			btn._skinTexPath = (type(opt4) == "string" or type(opt4) == "number") and opt4 or nil
			btn._skinTint = (type(opt5) == "table") and opt5 or nil
			btn._mmLastPaintSig = sig
			btn._mmCachedEnabled = b
			btn:SetEnabled(b)
			return
		end
		if enChanged then
			btn._mmCachedEnabled = b
			btn:SetEnabled(b)
		end
		if styleChanged then
			btn._mmLastPaintSig = sig
			if type(btn.PaintStyle) == "function" then
				btn:PaintStyle(fill, stroke, textCol, opt4, opt5)
			end
		end
	end

	function AHChrome.PaintSubTabButton(btn, active, isLight)
		if not btn then return end
		local sig = (active and "1:" or "0:") .. (isLight and "L:" or "D:") .. tostring(getSkinKey())
		if btn._mmLastPaintSig == sig then return end
		btn._mmLastPaintSig = sig
		local fill = active
			and (isLight and STATIC.btnActFillL or STATIC.btnActFillD)
			or (isLight and STATIC.btnInactFillL or STATIC.btnInactFillD)
		local stroke = active
			and (isLight and STATIC.btnActStrokeL or STATIC.btnActStrokeD)
			or (isLight and STATIC.subtleBorderL or STATIC.goldBorderD)
		local txt = active
			and STATIC.btnActText
			or (isLight and STATIC.btnInactTextL or STATIC.btnInactTextD)
		if type(btn.PaintStyle) == "function" then
			btn:PaintStyle(fill, stroke, txt)
		end
	end

	function AHChrome.BuildNoticeBanner(tabFrame, topAnchorFrame)
		local noticeBar = _G.CreateFrame("Frame", nil, tabFrame)
		noticeBar:SetHeight(20)
		if topAnchorFrame then
			noticeBar:SetPoint("TOPLEFT", topAnchorFrame, "BOTTOMLEFT", 0, -4)
			noticeBar:SetPoint("TOPRIGHT", topAnchorFrame, "BOTTOMRIGHT", 0, -4)
		else
			noticeBar:SetPoint("TOPLEFT", tabFrame, "TOPLEFT", 10, -10)
			noticeBar:SetPoint("TOPRIGHT", tabFrame, "TOPRIGHT", -10, -10)
		end
		if ns.Theme and type(ns.Theme.NineApple) == "function" then
			noticeBar.plate = ns.Theme.NineApple(noticeBar, "glass_r8",
				{ 0.045, 0.045, 0.048, 0.94 },
				{ 0.541, 0.451, 0.251, 0.72 },
				{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
		end
		AHChrome.DecorateObsidianWell(noticeBar, "glass_r8", 6)
		local noticeFs = noticeBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		noticeFs:SetPoint("LEFT", noticeBar, "LEFT", 8, 0)
		noticeFs:SetPoint("RIGHT", noticeBar, "RIGHT", -8, 0)
		noticeFs:SetJustifyH("LEFT")
		noticeFs:SetWordWrap(false)
		AHChrome.ApplySafeFont(noticeFs, 9.5, "semibold")
		noticeFs:SetText(AHChrome.PalHex("hexMuted", "98989d") .. "Waiting for first action...|r")
		noticeBar:Show()
		return noticeBar, noticeFs
	end

	function AHChrome.PaintNoticeBanner(bar, fs, text, kind, isLight)
		if not bar then return end
		if isLight == nil then isLight = AHChrome.IsLightTheme() end
		local hasNotice = (type(text) == "string" and text ~= "")
		local nk = hasNotice and (kind or "info") or "idle"
		local skinKey = getSkinKey()
		local plateBucket = isLight and nk or ((nk == "danger" or nk == "warning" or nk == "idle") and nk or "def")
		if bar._mmNoticeBucket ~= plateBucket or bar._mmNoticeLight ~= isLight or bar._mmNoticeSkin ~= skinKey then
			bar._mmNoticeBucket = plateBucket
			bar._mmNoticeLight = isLight
			bar._mmNoticeSkin = skinKey
			if hasNotice then
				local nFill = isLight
					and ((nk == "danger" and STATIC.noticeFillLDanger)
						or (nk == "warning" and STATIC.noticeFillLWarn)
						or (nk == "positive" and STATIC.noticeFillLPos)
						or STATIC.noticeFillLInfo)
					or ((nk == "danger" and STATIC.noticeFillDDanger)
						or (nk == "warning" and STATIC.noticeFillDWarn)
						or STATIC.noticeFillDDef)
				local nStroke = isLight
					and ((nk == "danger" and STATIC.noticeStrokeLDanger)
						or (nk == "warning" and STATIC.noticeStrokeLWarn)
						or (nk == "positive" and STATIC.noticeStrokeLPos)
						or STATIC.noticeStrokeLInfo)
					or ((nk == "danger" and STATIC.noticeStrokeDDanger)
						or (nk == "warning" and STATIC.noticeStrokeDWarn)
						or STATIC.noticeStrokeDDef)
				if bar.plate then
					bar.plate:SetFill(nFill[1], nFill[2], nFill[3], nFill[4])
					bar.plate:SetStroke(nStroke[1], nStroke[2], nStroke[3], nStroke[4])
				end
				if (not isLight) and (nk == "danger" or nk == "warning") then
					AHChrome.ClearObsidianWell(bar)
				else
					AHChrome.PaintObsidianWell(bar, isLight, nil, 0.56)
				end
			else
				local idleFill = isLight and STATIC.idleFillL or STATIC.noticeFillDDef
				local idleStroke = isLight and STATIC.idleStrokeL or STATIC.subtleBorderD
				if bar.plate then
					bar.plate:SetFill(idleFill[1], idleFill[2], idleFill[3], idleFill[4])
					bar.plate:SetStroke(idleStroke[1], idleStroke[2], idleStroke[3], idleStroke[4])
				end
				AHChrome.PaintObsidianWell(bar, isLight, nil, 0.56)
			end
		end
		if fs then
			local rawKey = hasNotice and text or ""
			if bar._mmNoticeRawText ~= rawKey or bar._mmNoticeTextKind ~= nk or bar._mmNoticeTextLight ~= isLight or bar._mmNoticeTextSkin ~= skinKey then
				bar._mmNoticeRawText = rawKey
				bar._mmNoticeTextKind = nk
				bar._mmNoticeTextLight = isLight
				bar._mmNoticeTextSkin = skinKey
				if hasNotice then
					local nHex = (nk == "danger" and AHChrome.PalHex("hexDanger", "ff453a"))
						or (nk == "warning" and AHChrome.PalHex("hexWarning", "ff9230"))
						or (nk == "positive" and AHChrome.PalHex("hexPositive", "30d158"))
						or AHChrome.PalHex("hexInfo", "56d4e8")
					fs:SetText(nHex .. text .. "|r")
				else
					fs:SetText(AHChrome.PalHex("hexMuted", "98989d") .. "Waiting for first action...|r")
				end
			end
		end
		if not (bar.IsShown and bar:IsShown()) then
			bar:Show()
		end
	end

	function AHChrome.ComputeTopBarWidths(panelW)
		local w = tonumber(panelW) or 784
		if w < 600 then w = 784 end
		w = math.floor(w + 0.5)
		local wide = (w >= 1020)
		local pad = wide and 12 or 8
		local gap = wide and 12 or 6
		local z1W = wide and math.min(282, math.floor(w * 0.27)) or math.min(176, math.floor(w * 0.228))
		local z3W = wide and math.min(324, math.max(254, math.floor(w * 0.305))) or math.min(244, math.floor(w * 0.318))
		local div1X = pad + z1W + gap
		local z2X = div1X + gap
		local div2X = w - pad - z3W - gap
		local z2W = math.max(200, div2X - z2X - gap)
		return {
			width = w,
			wide = wide,
			pad = pad,
			gap = gap,
			z1W = z1W,
			z2W = z2W,
			z3W = z3W,
			div1X = div1X,
			z2X = z2X,
			div2X = div2X,
		}
	end

	-----------------------------------------------------------------------------------------------
	-- 2. Shared LibAHTab-1-0 Bootstrap with Auto-Compact Overflow Guard (> 6 total tabs)
	-----------------------------------------------------------------------------------------------
	local function isClassicCompactProject()
		return _G.WOW_PROJECT_ID ~= nil
			and _G.WOW_PROJECT_MAINLINE ~= nil
			and _G.WOW_PROJECT_ID ~= _G.WOW_PROJECT_MAINLINE
			and (_G.WOW_PROJECT_CAMELOT == nil or _G.WOW_PROJECT_ID ~= _G.WOW_PROJECT_CAMELOT)
	end

	function AHChrome.EnsureLibAHTab()
		local ls = _G.LibStub
		if ls then
			local existing = ls("LibAHTab-1-0", true)
			if existing and existing.CreateTab then
				return existing
			end
		end

		local lib = ls and ls:NewLibrary("LibAHTab-1-0", 5) or AHChrome._fallbackLib
		if not lib then
			lib = {}
			AHChrome._fallbackLib = lib
		end
		if lib.internalState and lib.CreateTab then
			return lib
		end

		local function computeTabMetrics(ahf, customCount)
			local baseCount = (ahf and type(ahf.Tabs) == "table") and #ahf.Tabs or 0
			local total = baseCount + (customCount or 0)
			local isClassic = isClassicCompactProject()
			if total > 6 then
				return 10, 56, (isClassic and -16 or 1)
			end
			return 20, 70, (isClassic and -14 or 3)
		end

		local function relayoutTabs(ahf)
			local st = lib.internalState
			if not (st and st.Tabs and #st.Tabs > 0) then return end
			local tabPadding, minTabWidth, offsetX = computeTabMetrics(ahf, #st.Tabs)
			local inset = math.max(0, (math.abs(offsetX) - 3) / 2)
			for i = 1, #st.Tabs do
				local t = st.Tabs[i]
				if _G.PanelTemplates_TabResize then
					pcall(_G.PanelTemplates_TabResize, t, tabPadding, nil, minTabWidth)
				end
				if t.ClearAllPoints then t:ClearAllPoints() end
				if i > 1 then
					t:SetPoint("TOPLEFT", st.Tabs[i - 1], "TOPRIGHT", offsetX, 0)
				else
					t:SetPoint("TOPLEFT", st.rootFrame, "TOPLEFT", offsetX, 0)
				end
				if t.SetHitRectInsets then
					t:SetHitRectInsets(inset, inset, 0, 0)
				end
			end
		end

		function lib:DoesIDExist(tabID)
			local ahf = _G.AuctionHouseFrame
			if lib.internalState and ahf and lib.internalState.hostFrame and lib.internalState.hostFrame ~= ahf then
				lib.internalState = nil
			end
			return lib.internalState ~= nil and lib.internalState.usedIDs[tabID] ~= nil
		end

		function lib:CreateTab(tabID, attachedFrame, displayText, tabHeader)
			local ahf = _G.AuctionHouseFrame
			if not ahf then return nil end
			if lib.internalState and lib.internalState.hostFrame and lib.internalState.hostFrame ~= ahf then
				lib.internalState = nil
			end
			if not lib.internalState then
				lib.internalState = {
					hostFrame = ahf,
					Tabs = {},
					usedIDs = {},
					selectedTab = nil,
				}
				local root = _G.CreateFrame("Frame", nil, ahf)
				root:SetSize(10, 10)
				if ahf.Tabs and #ahf.Tabs > 0 then
					root:SetPoint("TOPLEFT", ahf.Tabs[#ahf.Tabs], "TOPRIGHT")
				else
					root:SetPoint("BOTTOMLEFT", ahf, "BOTTOMLEFT", 12, -28)
				end
				lib.internalState.rootFrame = root
				if _G.hooksecurefunc and ahf.SetDisplayMode then
					_G.hooksecurefunc(ahf, "SetDisplayMode", function(_, mode)
						if type(mode) == "table" and not isSecretVal(mode) and not isSecretTbl(mode) and #mode > 0 and lib.internalState then
							for _, tab in ipairs(lib.internalState.Tabs) do
								if tab.frameRef and tab.frameRef.Hide then tab.frameRef:Hide() end
								if _G.PanelTemplates_DeselectTab then pcall(_G.PanelTemplates_DeselectTab, tab) end
							end
						end
					end)
				end
			end
			if lib:DoesIDExist(tabID) then
				return lib.internalState.usedIDs[tabID]
			end
			local newTab = _G.CreateFrame("Button", "LibAHFrame-1.0-" .. tabID, lib.internalState.rootFrame, "AuctionHouseFrameDisplayModeTabTemplate")
			table.insert(lib.internalState.Tabs, newTab)
			newTab:SetText(displayText)
			lib.internalState.usedIDs[tabID] = newTab
			relayoutTabs(ahf)
			if _G.PanelTemplates_DeselectTab then
				pcall(_G.PanelTemplates_DeselectTab, newTab)
			end
			newTab.frameRef = attachedFrame
			newTab.tabHeader = tabHeader or displayText
			if attachedFrame and attachedFrame.Hide then attachedFrame:Hide() end
			newTab:SetScript("OnClick", function()
				lib:SetSelected(tabID)
			end)
			return newTab
		end

		function lib:GetButton(tabID)
			return lib.internalState and lib.internalState.usedIDs[tabID] or nil
		end

		function lib:SetSelected(tabID)
			local ahf = _G.AuctionHouseFrame
			if not (lib.internalState and lib:DoesIDExist(tabID)) then return end
			if ahf and ahf.SetDisplayMode then
				ahf:SetDisplayMode({})
			end
			for _, tab in ipairs(lib.internalState.Tabs) do
				if tab.frameRef and tab.frameRef.Hide then tab.frameRef:Hide() end
				if _G.PanelTemplates_DeselectTab then pcall(_G.PanelTemplates_DeselectTab, tab) end
			end
			if ahf and ahf.Tabs then
				for _, tab in ipairs(ahf.Tabs) do
					if _G.PanelTemplates_DeselectTab then pcall(_G.PanelTemplates_DeselectTab, tab) end
				end
			end
			local selectedTab = lib:GetButton(tabID)
			if selectedTab then
				if _G.PanelTemplates_SelectTab then pcall(_G.PanelTemplates_SelectTab, selectedTab) end
				if ahf and ahf.SetTitle then pcall(ahf.SetTitle, ahf, selectedTab.tabHeader) end
				if selectedTab.frameRef and selectedTab.frameRef.Show then selectedTab.frameRef:Show() end
			end
		end

		return lib
	end

	-----------------------------------------------------------------------------------------------
	-- 3. Unified SPACE Override Binding Coordinator (Combat-Safe & EditBox-Focus-Safe)
	-----------------------------------------------------------------------------------------------
	local spaceBindOwner = _G.CreateFrame("Frame", nil, _G.UIParent)
	AHChrome.spaceBindOwner = spaceBindOwner

	local spaceBound = false
	local spacePendingSync = false
	local activeSpaceOwner = nil
	local activeSpaceBtn = nil
	local boundSpaceBtn = nil
	local spaceOwners = {}

	local function isEditBoxKeyboardFocused()
		if type(_G.GetCurrentKeyBoardFocus) ~= "function" then return false end
		local ok, focus = pcall(_G.GetCurrentKeyBoardFocus)
		if not ok or focus == nil then return false end
		if isSecretVal(focus) or isSecretTbl(focus) then return true end
		if type(focus) == "table" and type(focus.GetObjectType) == "function" then
			local okT, objType = pcall(focus.GetObjectType, focus)
			if okT and readable(objType) then
				return objType == "EditBox"
			end
		end
		return true
	end

	local function evalActiveFn(fnOrBool)
		if type(fnOrBool) == "function" then
			local ok, res = pcall(fnOrBool)
			return ok and res == true
		elseif type(fnOrBool) == "boolean" then
			return fnOrBool
		end
		return false
	end

	local function applySpaceBindingState()
		if _G.InCombatLockdown and _G.InCombatLockdown() then
			spacePendingSync = true
			return false
		end
		spacePendingSync = false

		local wantBind = (activeSpaceOwner ~= nil) and (type(activeSpaceBtn) == "string" and activeSpaceBtn ~= "")
		if wantBind and isEditBoxKeyboardFocused() then
			wantBind = false
		end

		if wantBind then
			if (not spaceBound) or boundSpaceBtn ~= activeSpaceBtn then
				if spaceBound and type(_G.ClearOverrideBindings) == "function" then
					pcall(_G.ClearOverrideBindings, spaceBindOwner)
					spaceBound = false
					boundSpaceBtn = nil
				end
				if type(_G.SetOverrideBindingClick) == "function" then
					pcall(_G.SetOverrideBindingClick, spaceBindOwner, false, "SPACE", activeSpaceBtn, "LeftButton")
					spaceBound = true
					boundSpaceBtn = activeSpaceBtn
				end
			end
		elseif spaceBound then
			if type(_G.ClearOverrideBindings) == "function" then
				pcall(_G.ClearOverrideBindings, spaceBindOwner)
			end
			spaceBound = false
			boundSpaceBtn = nil
		end
		return spaceBound
	end

	local function findFallbackActiveOwner(excludeOwnerId)
		for oid, rec in pairs(spaceOwners) do
			if oid ~= excludeOwnerId and type(rec) == "table" and type(rec.buttonName) == "string" and rec.buttonName ~= "" then
				if evalActiveFn(rec.isActiveFn) then
					return oid, rec.buttonName
				end
			end
		end
		return nil, nil
	end

	function AHChrome.SyncSpaceBinding(ownerId, targetButtonName, isActiveFn)
		if ownerId ~= nil then
			local rec = spaceOwners[ownerId]
			if type(targetButtonName) == "string" and targetButtonName ~= "" then
				if not rec then
					rec = {}
					spaceOwners[ownerId] = rec
				end
				rec.buttonName = targetButtonName
				if type(isActiveFn) == "function" then
					rec.isActiveFn = isActiveFn
				elseif rec.isActiveFn == nil and type(isActiveFn) == "boolean" then
					rec.isActiveFn = isActiveFn
				end
			end

			local wantActive
			if isActiveFn ~= nil then
				wantActive = evalActiveFn(isActiveFn)
			elseif rec then
				wantActive = evalActiveFn(rec.isActiveFn)
			else
				wantActive = false
			end

			if wantActive then
				local btn = (type(targetButtonName) == "string" and targetButtonName ~= "" and targetButtonName)
					or (rec and rec.buttonName)
					or nil
				activeSpaceOwner = ownerId
				activeSpaceBtn = btn
			elseif activeSpaceOwner == ownerId then
				local nextOwner, nextBtn = findFallbackActiveOwner(ownerId)
				activeSpaceOwner = nextOwner
				activeSpaceBtn = nextBtn
			end
		else
			-- Re-evaluate current owner (e.g. after EditBox focus lost or combat ended)
			if activeSpaceOwner ~= nil then
				local rec = spaceOwners[activeSpaceOwner]
				if rec and rec.isActiveFn ~= nil and not evalActiveFn(rec.isActiveFn) then
					local nextOwner, nextBtn = findFallbackActiveOwner(activeSpaceOwner)
					activeSpaceOwner = nextOwner
					activeSpaceBtn = nextBtn
				end
			else
				local nextOwner, nextBtn = findFallbackActiveOwner(nil)
				activeSpaceOwner = nextOwner
				activeSpaceBtn = nextBtn
			end
		end

		return applySpaceBindingState()
	end

	function AHChrome.ClearAllSpaceBindings(forcePendingRestore)
		activeSpaceOwner = nil
		activeSpaceBtn = nil
		if _G.InCombatLockdown and _G.InCombatLockdown() then
			spacePendingSync = true
			return false
		end
		spacePendingSync = (forcePendingRestore == true)
		if spaceBound and type(_G.ClearOverrideBindings) == "function" then
			pcall(_G.ClearOverrideBindings, spaceBindOwner)
		end
		spaceBound = false
		boundSpaceBtn = nil
		return true
	end

	function AHChrome.IsSpacePendingSync()
		return spacePendingSync and true or false
	end

	function AHChrome.GetSpaceBindingState()
		return activeSpaceOwner, boundSpaceBtn, spaceBound
	end

	function AHChrome.HookEditBoxForSpace(editBox, syncFn)
		if not editBox or isSecretVal(editBox) or isSecretTbl(editBox) then return false end
		if editBox._mmSpaceHooked then return true end
		editBox._mmSpaceHooked = true
		local cb = function()
			if type(syncFn) == "function" then
				pcall(syncFn)
			else
				AHChrome.SyncSpaceBinding()
			end
		end
		if type(editBox.HookScript) == "function" then
			pcall(editBox.HookScript, editBox, "OnEditFocusGained", cb)
			pcall(editBox.HookScript, editBox, "OnEditFocusLost", cb)
			return true
		elseif type(editBox.SetScript) == "function" then
			for _, scriptName in ipairs({ "OnEditFocusGained", "OnEditFocusLost" }) do
				local prev = type(editBox.GetScript) == "function" and editBox:GetScript(scriptName) or nil
				editBox:SetScript(scriptName, function(self, ...)
					if type(prev) == "function" then prev(self, ...) end
					cb()
				end)
			end
			return true
		end
		return false
	end

	-----------------------------------------------------------------------------------------------
	-- 4. Own-Alt Character & Ledger Resolver (O(1) Hash Lookup, Zero Sorting)
	-----------------------------------------------------------------------------------------------
	local function extractTailName(canonical)
		if type(canonical) ~= "string" or canonical == "" then return "" end
		local _, _, nm = canonical:match("^([^%-]+%-[^%-]+)%-([^%-]*)%-(.+)$")
		if nm and nm ~= "" then return trimStr(nm) end
		return trimStr(canonical:match("%-([^%-]+)$") or canonical)
	end

	local function stripRealmSuffix(name)
		local t = trimStr(name)
		if t == "" then return "" end
		local bare = t:match("^([^%-]+)%-")
		if bare and bare ~= "" then return trimStr(bare) end
		return t
	end

	local function extractFirstWord(name)
		local t = trimStr(name)
		if t == "" then return "" end
		local first = t:match("^([^%s%-]+)")
		return first and trimStr(first) or t
	end

	local function deriveCharEconomy(charKey, charRec)
		if type(charRec) == "table" and readable(charRec.economy) and type(charRec.economy) == "string" and charRec.economy ~= "" then
			return charRec.economy
		end
		local store = ns.Analytics and ns.Analytics.Store
		if store and type(store.DeriveEcon) == "function" and type(charKey) == "string" and charKey ~= "" then
			local ok, ec = pcall(store.DeriveEcon, charKey)
			if ok and readable(ec) and type(ec) == "string" and ec ~= "" then
				return ec
			end
		end
		if type(charKey) == "string" then
			local ec = charKey:match("^([^%-]+%-[^%-]+)%-")
			if ec and ec ~= "" then return ec end
		end
		return nil
	end

	function AHChrome.BuildOwnAltSet()
		local set = {}

		local fullPlayer = ""
		if type(ns.GetPlayerFullName) == "function" then
			local ok, v = pcall(ns.GetPlayerFullName)
			if ok and readable(v) and type(v) == "string" then
				fullPlayer = trimStr(v)
			end
		end

		local unitPlayer = ""
		if type(_G.UnitName) == "function" then
			local ok, u1, u2 = pcall(_G.UnitName, "player")
			if ok and readable(u1) and type(u1) == "string" then
				unitPlayer = trimStr(u1)
				if fullPlayer == "" then
					if _G.RegionalUniqueNamesEnabled and _G.RegionalUniqueNamesEnabled()
						and readable(u2) and type(u2) == "string" and trimStr(u2) ~= "" then
						fullPlayer = unitPlayer .. " " .. trimStr(u2)
					else
						fullPlayer = unitPlayer
					end
				end
			end
		end
		if fullPlayer == "" then
			local appChar = ns.app and type(ns.app.char) == "table" and ns.app.char or nil
			if appChar and readable(appChar.name) and type(appChar.name) == "string" then
				fullPlayer = trimStr(appChar.name)
			end
		end
		if unitPlayer == "" and fullPlayer ~= "" then
			unitPlayer = extractFirstWord(stripRealmSuffix(fullPlayer))
		end

		local currentFullLower = fullPlayer ~= "" and stripRealmSuffix(fullPlayer):lower() or ""
		local currentFullRawLower = fullPlayer ~= "" and fullPlayer:lower() or ""
		local currentPlayerLower = unitPlayer ~= "" and stripRealmSuffix(unitPlayer):lower() or currentFullLower
		local currentCharKey = (ns.app and readable(ns.app.charKey) and type(ns.app.charKey) == "string") and ns.app.charKey or nil
		if not currentCharKey then
			local store = ns.Analytics and ns.Analytics.Store
			if store and type(store.CurrentCharAndEcon) == "function" then
				local ok, cKey = pcall(store.CurrentCharAndEcon)
				if ok and readable(cKey) and type(cKey) == "string" and cKey ~= "" then
					currentCharKey = cKey
				end
			end
		end
		local currentEcon = nil
		if type(ns.DetectActiveEconomy) == "function" then
			local ok, ec = pcall(ns.DetectActiveEconomy)
			if ok and readable(ec) and type(ec) == "string" and ec ~= "" then
				currentEcon = ec
			end
		end
		if not currentEcon and ns.app and type(ns.app.char) == "table" and type(ns.app.char.economy) == "string" then
			currentEcon = ns.app.char.economy
		end
		if not currentEcon and currentCharKey then
			currentEcon = deriveCharEconomy(currentCharKey, nil)
		end

		set.currentPlayerLower = currentPlayerLower
		set.currentFullLower = currentFullLower
		set.currentCharKey = currentCharKey
		set.currentEcon = currentEcon

		local function isSameEconomy(econ)
			if not currentEcon or currentEcon == "" then return true end
			if not econ or econ == "" then return true end
			return econ == currentEcon
		end

		local function isCurrentSelf(low)
			if not low or low == "" then return true end
			if low == "player" then return true end
			if currentFullLower ~= "" and low == currentFullLower then return true end
			if currentFullRawLower ~= "" and low == currentFullRawLower then return true end
			if currentPlayerLower ~= "" and low == currentPlayerLower then return true end
			return false
		end

		local function registerAltName(rawName, canonicalName, charKey)
			if charKey and currentCharKey and charKey == currentCharKey then return end
			local trimmed = trimStr(rawName)
			if trimmed == "" then return end
			local canonical = trimStr(canonicalName)
			if canonical == "" then canonical = trimmed end

			local lowFull = trimmed:lower()
			local bare = stripRealmSuffix(trimmed)
			local lowBare = bare:lower()
			local isMultiWord = bare:find("%s") ~= nil

			-- Exclude the active character itself
			if isCurrentSelf(lowFull) or isCurrentSelf(lowBare) then return end

			if lowFull ~= "" and set[lowFull] == nil then
				set[lowFull] = canonical
			end
			if lowBare ~= "" and not isCurrentSelf(lowBare) and set[lowBare] == nil then
				set[lowBare] = canonical
			end
			if not isMultiWord then
				local first = extractFirstWord(bare)
				local lowFirst = first:lower()
				if lowFirst ~= "" and not isCurrentSelf(lowFirst) and set[lowFirst] == nil then
					set[lowFirst] = canonical
				end
			end
		end

		local db = _G.MerchantMasterDB
		local dbChars = (type(db) == "table" and not isSecretTbl(db) and type(db.chars) == "table" and not isSecretTbl(db.chars)) and db.chars or nil
		if type(db) == "table" and not isSecretTbl(db) then
			if dbChars then
				for charKey, rec in pairs(dbChars) do
					if type(charKey) == "string" and charKey ~= currentCharKey then
						local charEcon = deriveCharEconomy(charKey, rec)
						if isSameEconomy(charEcon) then
							local tail = extractTailName(charKey)
							local display = (type(rec) == "table" and readable(rec.name) and type(rec.name) == "string" and trimStr(rec.name) ~= "" and trimStr(rec.name))
								or (tail ~= "" and tail)
								or charKey
							registerAltName(display, display, charKey)
							if tail ~= "" then registerAltName(tail, display, charKey) end
							if type(rec) == "table" and readable(rec.firstName) and type(rec.firstName) == "string" then
								if not stripRealmSuffix(display):find("%s") then
									registerAltName(rec.firstName, display, charKey)
								end
							end
						end
					end
				end
			end

			if type(db.mailPresets) == "table" and not isSecretTbl(db.mailPresets) then
				local mp = db.mailPresets
				if type(mp.byEcon) == "table" and not isSecretTbl(mp.byEcon) then
					for econKey, econTbl in pairs(mp.byEcon) do
						local econOk = (type(econKey) ~= "string") or isSameEconomy(econKey)
						if econOk and type(econTbl) == "table" and not isSecretTbl(econTbl) then
							for k, v in pairs(econTbl) do
								if k == "professions" and type(v) == "table" and not isSecretTbl(v) then
									for _, pName in pairs(v) do
										if type(pName) == "string" and pName ~= "" then
											registerAltName(pName, pName)
										end
									end
								elseif type(v) == "string" and v ~= "" then
									registerAltName(v, v)
								end
							end
						end
					end
				end
				for k, entry in pairs(mp) do
					if k ~= "byEcon" and type(entry) == "table" and not isSecretTbl(entry) then
						local entryEcon = (readable(entry.economy) and type(entry.economy) == "string" and entry.economy)
							or (readable(entry.econ) and type(entry.econ) == "string" and entry.econ)
							or nil
						if isSameEconomy(entryEcon) then
							local r = entry.recipient or entry.char or entry.target or entry.to or entry.name
							if type(r) == "string" and r ~= "" then
								registerAltName(r, r)
							end
						end
					end
				end
			end
		end

		local ledger = _G.MerchantMasterLedgerDB
		if type(ledger) == "table" and not isSecretTbl(ledger) then
			for _, bucket in ipairs({ ledger.wealth, ledger.inventory }) do
				if type(bucket) == "table" and not isSecretTbl(bucket) then
					for charKey in pairs(bucket) do
						if type(charKey) == "string" and charKey ~= currentCharKey then
							local charRec = dbChars and dbChars[charKey] or nil
							local charEcon = deriveCharEconomy(charKey, charRec)
							if isSameEconomy(charEcon) then
								local tail = extractTailName(charKey)
								local display = (tail ~= "" and tail) or charKey
								registerAltName(display, display, charKey)
							end
						end
					end
				end
			end
		end

		return set
	end

	function AHChrome.IsOwnAltOwner(ownerName, ownAltSet)
		if not readable(ownerName) or type(ownerName) ~= "string" then return nil end
		local trimmed = trimStr(ownerName)
		if trimmed == "" then return nil end

		local low = trimmed:lower()
		if low == "player" then return nil end

		local set = (type(ownAltSet) == "table" and not isSecretTbl(ownAltSet)) and ownAltSet or AHChrome.BuildOwnAltSet()
		local hasDash = low:find("-", 1, true) ~= nil
		local bareLow = hasDash and stripRealmSuffix(low) or low

		local curFull = set.currentFullLower
		local curPlay = set.currentPlayerLower
		if type(curFull) == "string" and curFull ~= "" and (low == curFull or bareLow == curFull) then
			return nil
		end
		if type(curPlay) == "string" and curPlay ~= "" and (low == curPlay or bareLow == curPlay) then
			return nil
		end

		local hit = set[low]
		if type(hit) == "string" and hit ~= "" then return hit end
		if bareLow ~= low then
			hit = set[bareLow]
			if type(hit) == "string" and hit ~= "" then return hit end
		end

		if not bareLow:find("%s") then
			if bareLow:find("-", 1, true) then
				local firstLow = extractFirstWord(bareLow)
				if firstLow ~= "" and firstLow ~= bareLow and firstLow ~= curPlay and firstLow ~= curFull then
					hit = set[firstLow]
					if type(hit) == "string" and hit ~= "" then return hit end
				end
			end
		end
		return nil
	end

	function AHChrome.FindEstimatedAltLot(itemID, unitPrice, tierQty, ownAltSet, nowSec)
		local iid = tonumber(itemID)
		local uPrice = tonumber(unitPrice)
		local tQty = tonumber(tierQty)
		if not iid or iid <= 0 or not uPrice or uPrice <= 0 or not tQty or tQty <= 0 then
			return nil
		end

		local ledger = _G.MerchantMasterLedgerDB
		local lotsByChar = (type(ledger) == "table" and not isSecretTbl(ledger) and type(ledger.lots) == "table" and not isSecretTbl(ledger.lots))
			and ledger.lots or nil
		if not lotsByChar then return nil end

		local set = (type(ownAltSet) == "table" and not isSecretTbl(ownAltSet)) and ownAltSet or AHChrome.BuildOwnAltSet()
		local now = tonumber(nowSec)
			or (type(_G.time) == "function" and _G.time())
			or (os and os.time and os.time())
			or 0
		local currentChar = set.currentCharKey
		local currentEcon = set.currentEcon
		local dbChars = (_G.MerchantMasterDB and type(_G.MerchantMasterDB.chars) == "table") and _G.MerchantMasterDB.chars or nil

		for charKey, itemMap in pairs(lotsByChar) do
			if type(charKey) == "string" and charKey ~= currentChar and type(itemMap) == "table" and not isSecretTbl(itemMap) then
				local itemLots = itemMap[iid]
				if type(itemLots) == "table" and not isSecretTbl(itemLots) and #itemLots > 0 then
					local charRec = dbChars and dbChars[charKey] or nil
					local tail = extractTailName(charKey)
					local display = (type(charRec) == "table" and readable(charRec.name) and type(charRec.name) == "string" and trimStr(charRec.name) ~= "" and trimStr(charRec.name))
						or (tail ~= "" and tail)
						or charKey
					local displayLow = stripRealmSuffix(display):lower()
					local isSelf = (set.currentFullLower ~= "" and displayLow == set.currentFullLower)
						or (set.currentPlayerLower ~= "" and displayLow == set.currentPlayerLower)

					if not isSelf then
						local charEcon = deriveCharEconomy(charKey, charRec)
						if not currentEcon or not charEcon or charEcon == currentEcon then
							for i = 1, #itemLots do
								local lot = itemLots[i]
								if type(lot) == "table" and not isSecretTbl(lot) then
									local lotItem = lot.itemID
									if lotItem == nil or tonumber(lotItem) == iid then
										local postedAt = tonumber(lot.postedAt) or 0
										local lotQty = tonumber(lot.qty) or 0
										local lotUnit = tonumber(lot.unit) or 0
										if (now - postedAt) <= 172800
											and lotQty > 0
											and lotQty <= tQty
											and math.abs(lotUnit - uPrice) <= 1 then
											return display
										end
									end
								end
							end
						end
					end
				end
			end
		end
		return nil
	end
end)()
