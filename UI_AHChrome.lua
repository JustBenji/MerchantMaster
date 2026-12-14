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
		if not readable(copper) or copper == nil then return AHChrome.PalHex("hexMuted", "98989d") .. "-|r" end
		local hasOv = readable(overrideHex) and type(overrideHex) == "string" and overrideHex ~= ""
		if ns.Theme and ns.Theme.FormatCurrency then
			if hasOv then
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
					local cleanHex = overrideHex:gsub("^|[cC]%x%x", "")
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
		local num = tonumber(copper)
		if not num or num ~= num or num == math.huge or num == -math.huge then
			return AHChrome.PalHex("hexMuted", "98989d") .. "-|r"
		end
		local v = math.floor(math.abs(num) + 0.5)
		local sign = (v > 0 and num < 0) and "-" or ((v > 0 and signed and num > 0) and "+" or "")
		local g = math.floor(v / 10000)
		local s = math.floor((v % 10000) / 100)
		local c = v % 100
		local cGold = ns.COIN_GOLD or "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11:1:0|t"
		local cSilver = ns.COIN_SILVER or "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11:1:0|t"
		local cCopper = ns.COIN_COPPER or "|TInterface\\MoneyFrame\\UI-CopperIcon:11:11:1:0|t"
		local ov = nil
		if hasOv then
			ov = "|cff" .. overrideHex:gsub("^|[cC]%x%x", "")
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
		if enChanged and styleChanged and btn._usePulse and btn.plate and type(opt4) ~= "table" and type(opt4) ~= "number" then
			btn._fill = (type(fill) == "table") and fill or nil
			btn._stroke = (type(stroke) == "table") and stroke or nil
			btn._textCol = (type(textCol) == "table") and textCol or nil
			btn._skinTexPath = (type(opt4) == "string") and opt4 or nil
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
		local wide = (w >= 1000)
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
		local lib = nil
		if ls then
			if type(ls.NewLibrary) == "function" then
				lib = ls:NewLibrary("LibAHTab-1-0", 5)
				if not lib then
					local existing = ls("LibAHTab-1-0", true)
					if existing and existing.CreateTab then
						return existing
					end
				end
			else
				local existing = ls("LibAHTab-1-0", true)
				if existing and existing.CreateTab then
					return existing
				end
			end
		end

		if not lib then
			if AHChrome._fallbackLib and AHChrome._fallbackLib.CreateTab then
				return AHChrome._fallbackLib
			end
			lib = AHChrome._fallbackLib or {}
			AHChrome._fallbackLib = lib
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
			local visible = {}
			for i = 1, #st.Tabs do
				local t = st.Tabs[i]
				if t and (not t.IsShown or t:IsShown()) then
					visible[#visible + 1] = t
				end
			end
			local tabPadding, minTabWidth, offsetX = computeTabMetrics(ahf, #visible)
			local inset = math.max(0, (math.abs(offsetX) - 3) / 2)
			for i = 1, #visible do
				local t = visible[i]
				if _G.PanelTemplates_TabResize then
					pcall(_G.PanelTemplates_TabResize, t, tabPadding, nil, minTabWidth)
				end
				if t.ClearAllPoints then t:ClearAllPoints() end
				if i > 1 then
					t:SetPoint("TOPLEFT", visible[i - 1], "TOPRIGHT", offsetX, 0)
				elseif st.rootFrame then
					t:SetPoint("TOPLEFT", st.rootFrame, "TOPLEFT", offsetX, 0)
				end
				if t.SetHitRectInsets then
					t:SetHitRectInsets(inset, inset, 0, 0)
				end
			end
		end

		function lib:RelayoutTabs()
			relayoutTabs(_G.AuctionHouseFrame)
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
				elseif type(isActiveFn) == "boolean" and type(rec.isActiveFn) ~= "function" then
					rec.isActiveFn = isActiveFn
				end
			elseif rec then
				if type(isActiveFn) == "function" then
					rec.isActiveFn = isActiveFn
				elseif type(isActiveFn) == "boolean" and type(rec.isActiveFn) ~= "function" then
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
		return nil
	end

	function AHChrome.FindEstimatedAltLot(itemID, unitPrice, tierQty, ownAltSet, nowSec, expectedOwners)
		if not readable(itemID) or not readable(unitPrice) or not readable(tierQty) then
			return nil
		end
		local iid = tonumber(itemID)
		local uPrice = tonumber(unitPrice)
		local tQty = tonumber(tierQty)
		if not iid or iid ~= iid or iid == math.huge or iid <= 0
			or not uPrice or uPrice ~= uPrice or uPrice == math.huge or uPrice <= 0
			or not tQty or tQty ~= tQty or tQty == math.huge or tQty <= 0 then
			return nil
		end

		local expOwners = nil
		if expectedOwners ~= nil and readable(expectedOwners) then
			local n = tonumber(expectedOwners)
			if n and n == n and n ~= math.huge and n ~= -math.huge then
				expOwners = math.floor(n)
			end
		end

		local ledger = _G.MerchantMasterLedgerDB
		local lotsByChar = (type(ledger) == "table" and not isSecretTbl(ledger) and type(ledger.lots) == "table" and not isSecretTbl(ledger.lots))
			and ledger.lots or nil
		if not lotsByChar then return nil end

		local set = (type(ownAltSet) == "table" and not isSecretTbl(ownAltSet)) and ownAltSet or AHChrome.BuildOwnAltSet()
		local now = (readable(nowSec) and tonumber(nowSec))
			or (type(_G.time) == "function" and _G.time())
			or (os and os.time and os.time())
			or 0
		local currentChar = set.currentCharKey
		local currentEcon = set.currentEcon
		local dbChars = (_G.MerchantMasterDB and type(_G.MerchantMasterDB.chars) == "table") and _G.MerchantMasterDB.chars or nil

		local firstDisplay = nil
		local matchedAltQty = 0
		local matchedAltCount = 0
		local firstDisplayLow = nil
		local seenDisplayLow = nil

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
							local charMatchedQty = 0
							for i = 1, #itemLots do
								local lot = itemLots[i]
								if type(lot) == "table" and not isSecretTbl(lot) then
									local lotItem = lot.itemID
									if lotItem == nil or (readable(lotItem) and tonumber(lotItem) == iid) then
										local postedAt = (readable(lot.postedAt) and tonumber(lot.postedAt)) or 0
										local lotQty = (readable(lot.qty) and tonumber(lot.qty)) or 0
										local lotUnit = (readable(lot.unit) and tonumber(lot.unit)) or 0
										if (now - postedAt) <= 172800
											and lotQty > 0
											and lotQty <= tQty
											and math.abs(lotUnit - uPrice) <= 1 then
											charMatchedQty = charMatchedQty + lotQty
										end
									end
								end
							end
							if charMatchedQty > 0 then
								matchedAltQty = matchedAltQty + charMatchedQty
								if not firstDisplay or display < firstDisplay then
									firstDisplay = display
								end
								if matchedAltCount == 0 then
									firstDisplayLow = displayLow
									matchedAltCount = 1
								elseif displayLow ~= firstDisplayLow then
									if not seenDisplayLow then
										seenDisplayLow = { [firstDisplayLow] = true }
									end
									if not seenDisplayLow[displayLow] then
										seenDisplayLow[displayLow] = true
										matchedAltCount = matchedAltCount + 1
									end
								end
							end
						end
					end
				end
			end
		end

		if matchedAltCount == 0 then
			return nil
		end
		if expOwners ~= nil and expOwners > 1 then
			if matchedAltCount < expOwners or matchedAltQty < tQty then
				return nil
			end
		end
		return firstDisplay, matchedAltQty, matchedAltCount
	end

	-----------------------------------------------------------------------------------------------
	-- 5. Auction House Tabs Display Mode ("full" | "short" | "none") & Short-Mode "MM" Hub Screen
	-----------------------------------------------------------------------------------------------
	do
		local HUB_TAB_ID = "MerchantMaster_Hub"
		local HUB_TAB_LABEL = "MM"
		local HUB_TAB_HEADER = "MerchantMaster"

		local hubFrame = nil
		local hubTabBtn = nil
		local hubFallbackBtn = nil
		local hubAttachedHost = nil
		local hubAttachedLib = nil
		local hubBuilt = false
		local hubMenu = nil
		local hubHeaderBar = nil
		local hubContent = nil
		local hubBackBtn = nil
		local hubListBtn = nil
		local hubMenuListBtn = nil
		local hubMenuSettingsBtn = nil
		local hubLogoIcon = nil
		local hubTitleFs = nil
		local hubSubFs = nil
		local hubCards = {}
		local hubNavBtns = {}
		local hubDivTex = nil
		local activeHubView = nil
		local hubSwitching = false
		local lastHubLayoutW = -1
		local lastHubLayoutH = -1

		local HUB_VIEWS = {
			{
				key = "buy",
				label = "MM Buy",
				header = "MerchantMaster Buy",
				tag = "SEARCH & BUY",
				desc = "Search live listings, compare market prices, and buy commodities or gear fast.",
				cta = "Open MM Buy",
				icon = "Interface\\Icons\\INV_Misc_Coin_02",
			},
			{
				key = "sell",
				label = "MM Sell",
				header = "MerchantMaster Sell",
				tag = "POST & PROFIT",
				desc = "Post bag items with live undercuts, craft or buy cost basis, and break-even checks.",
				cta = "Open MM Sell",
				icon = "Interface\\Icons\\INV_Misc_Bag_10_Green",
			},
			{
				key = "cancel",
				label = "MM Cancel",
				header = "MerchantMaster Cancel",
				tag = "UNDERCUT SCAN",
				desc = "Scan your active auctions for undercuts and cancel listings quickly.",
				cta = "Open MM Cancel",
				icon = "Interface\\Icons\\INV_Misc_Note_01",
			},
		}

		local function isWidgetFrame(f)
			return type(f) == "table" and not isSecretTbl(f) and type(f.GetObjectType) == "function"
		end

		local function isHostAHFull()
			local ahf = _G.AuctionHouseFrame
			return ahf ~= nil and type(ahf) == "table" and not isSecretTbl(ahf)
				and ahf.Tabs ~= nil and #ahf.Tabs > 0 and ahf.SetDisplayMode ~= nil
		end

		local function getSubModule(key)
			if key == "buy" then return ns.AHBuyTab end
			if key == "sell" then return ns.AHSellTab end
			if key == "cancel" then return ns.AHCancelTab end
			return nil
		end

		function AHChrome.NormalizeAHTabsMode(val)
			if type(val) == "string" then
				local low = val:lower()
				if low == "short" then return "short" end
				if low == "none" then return "none" end
			end
			return "full"
		end

		function AHChrome.GetAHTabsMode()
			local db = _G.MerchantMasterDB
			if type(db) == "table" and not isSecretTbl(db) then
				return AHChrome.NormalizeAHTabsMode(db.ahTabsMode)
			end
			return "full"
		end

		function AHChrome.RelayoutLibAHTabs(lib)
			local l = lib
			if not l and _G.LibStub then
				l = _G.LibStub("LibAHTab-1-0", true)
			end
			if not (l and type(l) == "table" and not isSecretTbl(l)) then return end
			if type(l.RelayoutTabs) == "function" then
				pcall(l.RelayoutTabs, l)
				return
			end
			local st = l.internalState
			local ahf = _G.AuctionHouseFrame
			if not (st and type(st.Tabs) == "table" and #st.Tabs > 0) then return end
			local visible = {}
			for i = 1, #st.Tabs do
				local t = st.Tabs[i]
				if t and (not t.IsShown or t:IsShown()) then
					visible[#visible + 1] = t
				end
			end
			local baseCount = (ahf and type(ahf.Tabs) == "table") and #ahf.Tabs or 0
			local total = baseCount + #visible
			local isClassic = isClassicCompactProject()
			local pad = (total > 6) and 10 or 20
			local minW = (total > 6) and 56 or 70
			local offX = (total > 6) and (isClassic and -16 or 1) or (isClassic and -14 or 3)
			local inset = math.max(0, (math.abs(offX) - 3) / 2)
			for i = 1, #visible do
				local t = visible[i]
				if _G.PanelTemplates_TabResize then
					pcall(_G.PanelTemplates_TabResize, t, pad, nil, minW)
				end
				if t.ClearAllPoints then t:ClearAllPoints() end
				if i > 1 then
					t:SetPoint("TOPLEFT", visible[i - 1], "TOPRIGHT", offX, 0)
				elseif st.rootFrame then
					t:SetPoint("TOPLEFT", st.rootFrame, "TOPLEFT", offX, 0)
				end
				if t.SetHitRectInsets then
					t:SetHitRectInsets(inset, inset, 0, 0)
				end
			end
		end

		local function makeHubBtn(parent, w, h, label, fs)
			if ns.Theme and type(ns.Theme.CreateFramedButton) == "function" then
				return ns.Theme.CreateFramedButton(parent, w, h, label, fs or 10, { pulse = true })
			end
			local b = AHChrome.BuildSubTabButton(parent, label, w)
			if b and b.SetHeight then b:SetHeight(h or 24) end
			return b
		end

		local function resolveHubPalette(pal, isLight)
			local isCustom = ns.Theme and type(ns.Theme.IsCustomSkin) == "function" and ns.Theme.IsCustomSkin() == true
			local winBg = (pal and pal.winBg) or (isLight and { 0.96, 0.96, 0.98, 0.98 } or { 0.08, 0.08, 0.10, 0.96 })
			local toolbarBg = (pal and pal.toolbarBg) or (isLight and { 0.92, 0.93, 0.96, 0.96 } or { 0.10, 0.10, 0.12, 0.94 })
			local cardBg = (pal and pal.cardBg) or (isLight and { 0.93, 0.95, 0.98, 0.98 } or { 0.11, 0.11, 0.13, 0.94 })
			local cardHover = (pal and (pal.cardHoverBg or pal.cardAltBg)) or (isLight and { 0.98, 0.98, 1.0, 1.0 } or { 0.15, 0.16, 0.19, 0.96 })
			local border = (pal and (pal.frameBorder or pal.borderStrong)) or (isLight and { 0.70, 0.74, 0.80, 0.85 } or { 0.35, 0.37, 0.42, 0.80 })
			local hoverStroke = (pal and ((isCustom and (pal.accentGold or pal.frameBorder)) or pal.accentBlue))
				or (isLight and { 0.12, 0.48, 0.82, 0.90 } or { 0.30, 0.62, 0.98, 0.92 })
			local inactFill = (pal and (pal.btnBg or pal.cardAltBg)) or (isLight and STATIC.btnInactFillL or STATIC.btnInactFillD)
			local inactStroke = border
			local inactTxt = (pal and pal.text) or (isLight and STATIC.btnInactTextL or STATIC.btnInactTextD)
			return winBg, toolbarBg, cardBg, cardHover, border, hoverStroke, inactFill, inactStroke, inactTxt
		end

		local function paintHubCard(def, card)
			if not (hubBuilt and card and def) then return end
			local isLight = AHChrome.IsLightTheme()
			local pal = AHChrome.GetPal()
			local _, _, cardBg, cardHover, border, hoverStroke, inactFill, inactStroke, inactTxt = resolveHubPalette(pal, isLight)
			if card.plate then
				local cFill = card._hovered and cardHover or cardBg
				local cStroke = card._hovered and hoverStroke or border
				card.plate:SetFill(cFill[1], cFill[2], cFill[3], cFill[4] or (card._hovered and 0.98 or 0.94))
				card.plate:SetStroke(cStroke[1], cStroke[2], cStroke[3], card._hovered and 0.95 or (cStroke[4] or 0.82))
			end
			AHChrome.PaintObsidianWell(card, isLight, nil, 0.56)
			if card.tagFs then
				card.tagFs:SetText(AHChrome.PalHex("hexGold", "e5b84c") .. def.tag .. "|r")
			end
			if card.titleFs then
				card.titleFs:SetText(AHChrome.PalHex("hexText", isLight and "181c24" or "f4f2ec") .. def.label .. "|r")
			end
			if card.descFs then
				card.descFs:SetText(AHChrome.PalHex("hexMuted", "98989d") .. def.desc .. "|r")
			end
			if card.ctaBtn and type(card.ctaBtn.PaintStyle) == "function" then
				if card._hovered then
					card.ctaBtn:PaintStyle(
						isLight and STATIC.btnActFillL or STATIC.btnActFillD,
						isLight and STATIC.btnActStrokeL or STATIC.btnActStrokeD,
						STATIC.btnActText)
				else
					card.ctaBtn:PaintStyle(inactFill, inactStroke, inactTxt)
				end
			end
		end

		local function paintHubChrome()
			if not (hubBuilt and hubFrame) then return end
			local isLight = AHChrome.IsLightTheme()
			local pal = AHChrome.GetPal()
			local winBg, toolbarBg, _, _, border, _, inactFill, inactStroke, inactTxt = resolveHubPalette(pal, isLight)
			if hubFrame.bgPlate then
				hubFrame.bgPlate:SetFill(winBg[1], winBg[2], winBg[3], winBg[4] or 0.96)
				hubFrame.bgPlate:SetStroke(border[1], border[2], border[3], border[4] or 0.82)
			end
			if hubHeaderBar and hubHeaderBar.plate then
				hubHeaderBar.plate:SetFill(toolbarBg[1], toolbarBg[2], toolbarBg[3], toolbarBg[4] or 0.95)
				hubHeaderBar.plate:SetStroke(border[1], border[2], border[3], border[4] or 0.80)
			end
			if hubHeaderBar then
				AHChrome.PaintObsidianWell(hubHeaderBar, isLight, nil, 0.56)
			end
			if hubDivTex and hubDivTex.SetColorTexture then
				hubDivTex:SetColorTexture(border[1], border[2], border[3], isLight and 0.70 or 0.45)
			end
			if hubTitleFs then
				hubTitleFs:SetText(AHChrome.PalHex("hexText", isLight and "181c24" or "f4f2ec") .. "MerchantMaster Auction Hub|r")
			end
			if hubSubFs then
				hubSubFs:SetText(AHChrome.PalHex("hexMuted", "98989d") .. "Choose Buy, Sell, or Cancel (single MM tab mode)|r")
			end
			for _, def in ipairs(HUB_VIEWS) do
				local card = hubCards[def.key]
				if card then
					paintHubCard(def, card)
				end
				local nav = hubNavBtns[def.key]
				if nav then
					AHChrome.PaintSubTabButton(nav, activeHubView == def.key, isLight)
				end
			end
			for _, utilBtn in ipairs({ hubBackBtn, hubListBtn, hubMenuListBtn, hubMenuSettingsBtn }) do
				if utilBtn and type(utilBtn.PaintStyle) == "function" then
					AHChrome.PaintButtonCached(utilBtn, (isLight and "L:" or "D:") .. getSkinKey(), inactFill, inactStroke, inactTxt)
				end
			end
		end

		local function layoutHub()
			if not (hubBuilt and hubFrame) then return end
			local w = (hubFrame.GetWidth and hubFrame:GetWidth()) or 784
			local h = (hubFrame.GetHeight and hubFrame:GetHeight()) or 486
			if w <= 0 then w = 784 end
			if h <= 0 then h = 486 end
			if w == lastHubLayoutW and h == lastHubLayoutH then return end
			lastHubLayoutW, lastHubLayoutH = w, h
			local compact = (w < 860)
			local padX = compact and 20 or math.min(64, math.floor(w * 0.06))
			local gap = compact and 10 or 16
			local usableW = math.max(540, w - (padX * 2))
			local cardW = math.min(280, math.floor((usableW - (gap * 2)) / 3))
			local cardH = math.min(248, math.max(196, h - 184))
			local totalW = (cardW * 3) + (gap * 2)
			local startX = math.floor((w - totalW) * 0.5)
			local startY = -math.max(92, math.floor((h - cardH) * 0.5) - 6)
			for idx, def in ipairs(HUB_VIEWS) do
				local card = hubCards[def.key]
				if card then
					card:ClearAllPoints()
					card:SetSize(cardW, cardH)
					card:SetPoint("TOPLEFT", hubMenu, "TOPLEFT", startX + ((idx - 1) * (cardW + gap)), startY)
					if card.ctaBtn then
						card.ctaBtn:SetWidth(math.max(124, cardW - 28))
					end
				end
			end
			if hubMenuListBtn and hubMenuSettingsBtn then
				local btnY = startY - cardH - 18
				local totalUtilW = 148 + 10 + 148
				local utilX = math.floor((w - totalUtilW) * 0.5)
				hubMenuListBtn:ClearAllPoints()
				hubMenuListBtn:SetPoint("TOPLEFT", hubMenu, "TOPLEFT", utilX, btnY)
				hubMenuSettingsBtn:ClearAllPoints()
				hubMenuSettingsBtn:SetPoint("LEFT", hubMenuListBtn, "RIGHT", 10, 0)
			end
		end

		local function syncHubContainers()
			if not (hubBuilt and hubFrame) then return end
			local showSub = (activeHubView ~= nil)
			AHChrome.SetShownCached(hubMenu, not showSub)
			AHChrome.SetShownCached(hubHeaderBar, showSub)
			AHChrome.SetShownCached(hubContent, showSub)
		end

		local function buildHubUI()
			if hubBuilt then return end
			hubBuilt = true
			local ahf = _G.AuctionHouseFrame
			local parentFrame = isWidgetFrame(ahf) and ahf or _G.UIParent
			hubFrame = _G.CreateFrame("Frame", "MerchantMasterAHHubTabFrame", parentFrame)
			hubFrame:SetSize(784, 486)
			hubFrame:Hide()
			if ns.Theme and type(ns.Theme.NineApple) == "function" then
				hubFrame.bgPlate = ns.Theme.NineApple(hubFrame, "glass_r12",
					{ 0.03, 0.08, 0.05, 0.94 },
					{ 0.83, 0.64, 0.24, 0.72 },
					{ layer = "BACKGROUND", sub = 0, cornerSize = 10, noSpecular = true })
			end
			AHChrome.hubFrame = hubFrame

			hubMenu = _G.CreateFrame("Frame", nil, hubFrame)
			hubMenu:SetAllPoints(hubFrame)
			AHChrome.hubMenu = hubMenu

			hubLogoIcon = hubMenu:CreateTexture(nil, "ARTWORK")
			hubLogoIcon:SetSize(28, 28)
			hubLogoIcon:SetPoint("TOP", hubMenu, "TOP", 0, -24)
			if hubLogoIcon.SetTexture then
				hubLogoIcon:SetTexture(ns.ADDON_ICON or "Interface\\AddOns\\MerchantMaster\\Textures\\MerchantMasterLogo")
			end

			hubTitleFs = hubMenu:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
			hubTitleFs:SetPoint("TOP", hubLogoIcon, "BOTTOM", 0, -6)
			AHChrome.ApplySafeFont(hubTitleFs, 15, "semibold")

			hubSubFs = hubMenu:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			hubSubFs:SetPoint("TOP", hubTitleFs, "BOTTOM", 0, -4)
			AHChrome.ApplySafeFont(hubSubFs, 10.5, "regular")

			for _, def in ipairs(HUB_VIEWS) do
				local viewKey = def.key
				local card = _G.CreateFrame("Button", nil, hubMenu)
				card:SetSize(220, 210)
				if ns.Theme and type(ns.Theme.NineApple) == "function" then
					card.plate = ns.Theme.NineApple(card, "glass_r10",
						{ 0.045, 0.045, 0.048, 0.94 },
						{ 0.725, 0.541, 0.180, 0.78 },
						{ layer = "BACKGROUND", sub = 0, cornerSize = 8, noSpecular = true })
				end
				AHChrome.DecorateObsidianWell(card, "glass_r10", 8)

				local icon = card:CreateTexture(nil, "ARTWORK")
				icon:SetSize(34, 34)
				icon:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -14)
				if icon.SetTexture then icon:SetTexture(def.icon) end
				if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
				card.iconTex = icon

				local tagFs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				tagFs:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
				tagFs:SetPoint("RIGHT", card, "RIGHT", -12, 0)
				tagFs:SetJustifyH("LEFT")
				AHChrome.ApplySafeFont(tagFs, 8.5, "semibold")
				card.tagFs = tagFs

				local titleFs = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
				titleFs:SetPoint("TOPLEFT", tagFs, "BOTTOMLEFT", 0, -2)
				titleFs:SetPoint("RIGHT", card, "RIGHT", -12, 0)
				titleFs:SetJustifyH("LEFT")
				AHChrome.ApplySafeFont(titleFs, 13, "semibold")
				card.titleFs = titleFs

				local descFs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				descFs:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -62)
				descFs:SetPoint("RIGHT", card, "RIGHT", -14, 0)
				descFs:SetPoint("BOTTOM", card, "BOTTOM", 0, 48)
				descFs:SetJustifyH("LEFT")
				if descFs.SetJustifyV then descFs:SetJustifyV("TOP") end
				if descFs.SetWordWrap then descFs:SetWordWrap(true) end
				AHChrome.ApplySafeFont(descFs, 10, "regular")
				card.descFs = descFs

				local ctaBtn = makeHubBtn(card, 160, 26, def.cta, 10)
				ctaBtn:SetPoint("BOTTOM", card, "BOTTOM", 0, 14)
				ctaBtn:SetScript("OnClick", function()
					AHChrome.OpenHubSubView(viewKey)
				end)
				card.ctaBtn = ctaBtn

				local cardDef = def
				local function syncCardHover(wantHover)
					local over = wantHover == true
					if not over then
						local overCard = card.IsMouseOver and card:IsMouseOver() == true
						local overCta = ctaBtn.IsMouseOver and ctaBtn:IsMouseOver() == true
						over = overCard or overCta
					end
					if card._hovered ~= over then
						card._hovered = over
						paintHubCard(cardDef, card)
					end
				end
				card:SetScript("OnEnter", function()
					syncCardHover(true)
				end)
				card:SetScript("OnLeave", function()
					syncCardHover(false)
				end)
				if type(ctaBtn.HookScript) == "function" then
					ctaBtn:HookScript("OnEnter", function() syncCardHover(true) end)
					ctaBtn:HookScript("OnLeave", function() syncCardHover(false) end)
				elseif type(ctaBtn.SetScript) == "function" then
					local prevEnter = ctaBtn.GetScript and ctaBtn:GetScript("OnEnter")
					local prevLeave = ctaBtn.GetScript and ctaBtn:GetScript("OnLeave")
					ctaBtn:SetScript("OnEnter", function(self, ...)
						if prevEnter then prevEnter(self, ...) end
						syncCardHover(true)
					end)
					ctaBtn:SetScript("OnLeave", function(self, ...)
						if prevLeave then prevLeave(self, ...) end
						syncCardHover(false)
					end)
				end
				card:SetScript("OnClick", function()
					AHChrome.OpenHubSubView(viewKey)
				end)
				hubCards[viewKey] = card
			end

			hubMenuListBtn = makeHubBtn(hubMenu, 148, 24, "Buying List", 10)
			if hubMenuListBtn.RegisterForClicks then
				hubMenuListBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			end
			hubMenuListBtn:SetScript("OnClick", function(_, mouseBtn)
				if mouseBtn == "RightButton" then
					if ns.app and ns.app.togglePanel then ns.app.togglePanel("shopping") end
				elseif ns.app and ns.app.openAHBuyingTaskStrip then
					ns.app.openAHBuyingTaskStrip(true)
				end
			end)
			AHChrome.hubMenuListBtn = hubMenuListBtn

			hubMenuSettingsBtn = makeHubBtn(hubMenu, 148, 24, "AH Tab Settings", 10)
			hubMenuSettingsBtn:SetScript("OnClick", function()
				if ns.app and ns.app.togglePanel then
					if ns.app.IsShown and ns.app.IsShown() and ns.app.setTab then
						ns.app.setTab("console_settings")
					else
						ns.app.togglePanel("console_settings")
					end
				elseif ns.Console and ns.Console.Show then
					ns.Console.Show("console_settings")
				end
			end)
			AHChrome.hubMenuSettingsBtn = hubMenuSettingsBtn

			hubHeaderBar = _G.CreateFrame("Frame", nil, hubFrame)
			hubHeaderBar:SetHeight(28)
			hubHeaderBar:SetPoint("TOPLEFT", hubFrame, "TOPLEFT", 10, -6)
			hubHeaderBar:SetPoint("TOPRIGHT", hubFrame, "TOPRIGHT", -10, -6)
			if ns.Theme and type(ns.Theme.NineApple) == "function" then
				hubHeaderBar.plate = ns.Theme.NineApple(hubHeaderBar, "glass_r8",
					{ 0.045, 0.045, 0.048, 0.94 },
					{ 0.725, 0.541, 0.180, 0.78 },
					{ layer = "BACKGROUND", sub = 0, cornerSize = 6, noSpecular = true })
			end
			AHChrome.DecorateObsidianWell(hubHeaderBar, "glass_r8", 6)
			hubHeaderBar:Hide()
			AHChrome.hubHeaderBar = hubHeaderBar

			hubBackBtn = makeHubBtn(hubHeaderBar, 66, 22, "< Hub", 9.5)
			hubBackBtn:SetPoint("LEFT", hubHeaderBar, "LEFT", 6, 0)
			hubBackBtn:SetScript("OnClick", function()
				AHChrome.ShowHubMenu()
			end)
			AHChrome.hubBackBtn = hubBackBtn

			local prevNav = hubBackBtn
			for idx, def in ipairs(HUB_VIEWS) do
				local viewKey = def.key
				local nb = makeHubBtn(hubHeaderBar, 88, 22, def.label, 9.5)
				nb:SetPoint("LEFT", prevNav, "RIGHT", idx == 1 and 12 or 6, 0)
				nb:SetScript("OnClick", function()
					AHChrome.OpenHubSubView(viewKey)
				end)
				hubNavBtns[viewKey] = nb
				prevNav = nb
			end
			AHChrome.hubNavBtns = hubNavBtns

			hubListBtn = makeHubBtn(hubHeaderBar, 94, 22, "Buying List", 9.5)
			hubListBtn:SetPoint("RIGHT", hubHeaderBar, "RIGHT", -6, 0)
			if hubListBtn.RegisterForClicks then
				hubListBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			end
			hubListBtn:SetScript("OnClick", function(_, mouseBtn)
				if mouseBtn == "RightButton" then
					if ns.app and ns.app.togglePanel then ns.app.togglePanel("shopping") end
				elseif ns.app and ns.app.openAHBuyingTaskStrip then
					ns.app.openAHBuyingTaskStrip(true)
				end
			end)
			AHChrome.hubListBtn = hubListBtn

			hubDivTex = hubHeaderBar:CreateTexture(nil, "ARTWORK")
			hubDivTex:SetHeight(1)
			hubDivTex:SetPoint("TOPLEFT", hubHeaderBar, "BOTTOMLEFT", 0, -2)
			hubDivTex:SetPoint("TOPRIGHT", hubHeaderBar, "BOTTOMRIGHT", 0, -2)

			hubContent = _G.CreateFrame("Frame", nil, hubFrame)
			hubContent:SetPoint("TOPLEFT", hubFrame, "TOPLEFT", 0, -37)
			hubContent:SetPoint("BOTTOMRIGHT", hubFrame, "BOTTOMRIGHT", 0, 0)
			hubContent:Hide()
			AHChrome.hubContent = hubContent

			if hubFrame.HookScript then
				hubFrame:HookScript("OnSizeChanged", function()
					lastHubLayoutW, lastHubLayoutH = -1, -1
					layoutHub()
				end)
			elseif hubFrame.SetScript then
				hubFrame:SetScript("OnSizeChanged", function()
					lastHubLayoutW, lastHubLayoutH = -1, -1
					layoutHub()
				end)
			end

			if ns.Theme and type(ns.Theme.RegisterWidget) == "function" then
				ns.Theme.RegisterWidget(hubFrame, function()
					paintHubChrome()
				end)
			end
		end

		function AHChrome.IsHubShown()
			if not hubFrame then return false end
			if type(hubFrame.IsVisible) == "function" then
				return hubFrame:IsVisible() and true or false
			end
			return hubFrame:IsShown() and true or false
		end

		function AHChrome.EnsureHubAttached()
			if not hubBuilt then buildHubUI() end
			local ahf = _G.AuctionHouseFrame
			if not ahf then return false end
			local ahIsFrame = isWidgetFrame(ahf)
			if isHostAHFull() then
				if hubAttachedHost ~= nil and hubAttachedHost ~= ahf and AHChrome._fallbackLib then
					AHChrome._fallbackLib.internalState = nil
				end
				local lib = AHChrome.EnsureLibAHTab()
				if lib then
					if hubAttachedHost ~= ahf or hubAttachedLib ~= lib or not lib:DoesIDExist(HUB_TAB_ID) then
						hubAttachedHost = ahf
						hubAttachedLib = lib
						if ahIsFrame then
							if hubFrame.SetParent then hubFrame:SetParent(ahf) end
							if hubFrame.SetFrameLevel and ahf.GetFrameLevel then
								hubFrame:SetFrameLevel((ahf:GetFrameLevel() or 1) + 5)
							end
						end
						hubFrame:ClearAllPoints()
						hubFrame:SetPoint("TOPLEFT", ahf, "TOPLEFT", 6, -24)
						hubFrame:SetPoint("BOTTOMRIGHT", ahf, "BOTTOMRIGHT", -6, 28)
						lastHubLayoutW, lastHubLayoutH = -1, -1
						if not lib:DoesIDExist(HUB_TAB_ID) then
							lib:CreateTab(HUB_TAB_ID, hubFrame, HUB_TAB_LABEL, HUB_TAB_HEADER)
						end
						hubTabBtn = (lib.GetButton and lib:GetButton(HUB_TAB_ID)) or _G["LibAHFrame-1.0-" .. HUB_TAB_ID]
						if hubFallbackBtn and hubFallbackBtn.Hide then hubFallbackBtn:Hide() end
						AHChrome.hubTabButton = hubTabBtn
						if hubFrame.HookScript and not hubFrame._mmHubHooksInstalled then
							hubFrame._mmHubHooksInstalled = true
							hubFrame:HookScript("OnShow", function()
								if not hubSwitching then
									syncHubContainers()
									layoutHub()
									paintHubChrome()
								end
							end)
							hubFrame:HookScript("OnHide", function()
								if not hubSwitching then
									local prevMod = getSubModule(activeHubView)
									activeHubView = nil
									if prevMod and type(prevMod.HideTab) == "function" then
										prevMod.HideTab()
									end
									syncHubContainers()
								end
							end)
						end
					end
					if hubFallbackBtn and hubFallbackBtn.Hide then hubFallbackBtn:Hide() end
					if hubTabBtn and hubTabBtn.Show then hubTabBtn:Show() end
					AHChrome.RelayoutLibAHTabs(lib)
					return true
				end
			end
			if ahIsFrame then
				if hubFrame.SetParent then hubFrame:SetParent(ahf) end
				if hubFrame.SetFrameLevel and ahf.GetFrameLevel then
					hubFrame:SetFrameLevel((ahf:GetFrameLevel() or 1) + 5)
				end
			end
			local parentForBtn = ahIsFrame and ahf or _G.UIParent
			if not hubFallbackBtn then
				if ns.Theme and type(ns.Theme.CreateFramedButton) == "function" then
					hubFallbackBtn = ns.Theme.CreateFramedButton(parentForBtn, 48, 28, HUB_TAB_LABEL, 10, {
						name = "MerchantMaster_HubFallbackBtn",
						pulse = true,
					})
				else
					hubFallbackBtn = _G.CreateFrame("Button", "MerchantMaster_HubFallbackBtn", parentForBtn)
					hubFallbackBtn:SetSize(48, 28)
					local bg = hubFallbackBtn:CreateTexture(nil, "BACKGROUND")
					bg:SetAllPoints()
					bg:SetColorTexture(0.14, 0.16, 0.20, 0.94)
					local fs = hubFallbackBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
					fs:SetAllPoints()
					fs:SetJustifyH("CENTER")
					fs:SetText(HUB_TAB_LABEL)
					if hubFallbackBtn.SetFontString then hubFallbackBtn:SetFontString(fs) end
					hubFallbackBtn.fs = fs
					hubFallbackBtn:SetText(HUB_TAB_LABEL)
				end
				hubFallbackBtn:SetScript("OnClick", function()
					AHChrome.SelectHubTab()
				end)
			elseif hubFallbackBtn.SetParent and parentForBtn then
				hubFallbackBtn:SetParent(parentForBtn)
			end
			if hubFallbackBtn.ClearAllPoints and hubFallbackBtn.SetPoint then
				hubFallbackBtn:ClearAllPoints()
				if ahIsFrame and type(ahf.Tabs) == "table" and #ahf.Tabs > 0 and ahf.Tabs[#ahf.Tabs] then
					hubFallbackBtn:SetPoint("TOPLEFT", ahf.Tabs[#ahf.Tabs], "TOPRIGHT", 3, 0)
				elseif ahIsFrame then
					hubFallbackBtn:SetPoint("BOTTOMLEFT", ahf, "BOTTOMLEFT", 12, -28)
				else
					hubFallbackBtn:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", 12, 12)
				end
			end
			if hubTabBtn and hubTabBtn.Hide then hubTabBtn:Hide() end
			AHChrome.hubTabButton = hubFallbackBtn
			if hubFallbackBtn and hubFallbackBtn.Show then hubFallbackBtn:Show() end
			return true
		end

		function AHChrome.ShowHubMenu()
			AHChrome.EnsureHubAttached()
			local prevMod = getSubModule(activeHubView)
			activeHubView = nil
			if prevMod and type(prevMod.HideTab) == "function" then
				prevMod.HideTab()
			end
			syncHubContainers()
			layoutHub()
			paintHubChrome()
			local ahf = _G.AuctionHouseFrame
			if ahf and ahf.SetTitle then
				pcall(ahf.SetTitle, ahf, HUB_TAB_HEADER)
			end
			return true
		end

		function AHChrome.SelectHubTab()
			AHChrome.EnsureHubAttached()
			local prevMod = getSubModule(activeHubView)
			activeHubView = nil
			if prevMod and type(prevMod.HideTab) == "function" then
				prevMod.HideTab()
			end
			syncHubContainers()
			hubSwitching = true
			local ahf = _G.AuctionHouseFrame
			if isHostAHFull() and hubAttachedLib and hubAttachedLib.SetSelected and hubAttachedLib:DoesIDExist(HUB_TAB_ID) then
				hubAttachedLib:SetSelected(HUB_TAB_ID)
			else
				if ahf and ahf.SetDisplayMode then ahf:SetDisplayMode({}) end
				if hubFrame then hubFrame:Show() end
			end
			hubSwitching = false
			layoutHub()
			paintHubChrome()
			if ahf and ahf.SetTitle then
				pcall(ahf.SetTitle, ahf, HUB_TAB_HEADER)
			end
			return true
		end

		function AHChrome.OpenHubSubView(viewKey)
			local targetMod = getSubModule(viewKey)
			if not targetMod then return false end
			AHChrome.EnsureHubAttached()
			local ahf = _G.AuctionHouseFrame
			if activeHubView and activeHubView ~= viewKey then
				local prevMod = getSubModule(activeHubView)
				if prevMod and type(prevMod.HideTab) == "function" then
					prevMod.HideTab()
				end
			end
			activeHubView = viewKey
			syncHubContainers()
			local tf = targetMod.AttachEmbedded and targetMod.AttachEmbedded(hubContent) or nil
			hubSwitching = true
			if isHostAHFull() and hubAttachedLib and hubAttachedLib.SetSelected and hubAttachedLib:DoesIDExist(HUB_TAB_ID) then
				hubAttachedLib:SetSelected(HUB_TAB_ID)
			else
				if ahf and ahf.SetDisplayMode then ahf:SetDisplayMode({}) end
				if hubFrame then hubFrame:Show() end
			end
			hubSwitching = false
			if tf and tf.Show then tf:Show() end
			if type(targetMod.ActivateEmbedded) == "function" then
				targetMod.ActivateEmbedded()
			end
			local header = HUB_TAB_HEADER
			for _, def in ipairs(HUB_VIEWS) do
				if def.key == viewKey then header = def.header; break end
			end
			if ahf and ahf.SetTitle then pcall(ahf.SetTitle, ahf, header) end
			paintHubChrome()
			return true
		end

		function AHChrome.HideHub()
			local prevMod = getSubModule(activeHubView)
			activeHubView = nil
			if prevMod and type(prevMod.HideTab) == "function" then
				prevMod.HideTab()
			end
			if hubFrame and hubFrame:IsShown() then
				hubFrame:Hide()
			end
			syncHubContainers()
		end

		function AHChrome.OnAuctionHouseClosed()
			AHChrome.HideHub()
		end

		local function getTabBtnByID(tabMod, tabID)
			return (tabMod and tabMod.tabButton) or _G["LibAHFrame-1.0-" .. tabID]
		end

		local function restoreBlizzardAHDefaultView(ahf)
			if not ahf then return end
			if ahf.SetDisplayMode and _G.AuctionHouseFrameDisplayMode and _G.AuctionHouseFrameDisplayMode.Buy then
				pcall(ahf.SetDisplayMode, ahf, _G.AuctionHouseFrameDisplayMode.Buy)
			elseif type(ahf.Tabs) == "table" and ahf.Tabs[1] and ahf.Tabs[1].Click then
				pcall(ahf.Tabs[1].Click, ahf.Tabs[1])
			end
		end

		function AHChrome.ApplyAHTabsMode()
			local mode = AHChrome.GetAHTabsMode()
			local ahf = _G.AuctionHouseFrame
			local mmLogoBtn = (ns.app and ns.app.ui and ns.app.ui.ahMMTab) or _G.MerchantMasterAHTabBtn
			local sellMod, buyMod, cancelMod = ns.AHSellTab, ns.AHBuyTab, ns.AHCancelTab

			local prevView = nil
			if activeHubView ~= nil then
				prevView = activeHubView
			elseif AHChrome.IsHubShown() then
				prevView = "hub_menu"
			elseif sellMod and sellMod.IsShown and sellMod.IsShown() then
				prevView = "sell"
			elseif buyMod and buyMod.IsShown and buyMod.IsShown() then
				prevView = "buy"
			elseif cancelMod and cancelMod.IsShown and cancelMod.IsShown() then
				prevView = "cancel"
			end

			local fullBtns = {
				getTabBtnByID(sellMod, "MerchantMaster_Sell"),
				getTabBtnByID(buyMod, "MerchantMaster_Buy"),
				getTabBtnByID(cancelMod, "MerchantMaster_Cancel"),
			}

			if not ahf then return mode end

			if mode == "none" then
				AHChrome.HideHub()
				local hBtn = hubTabBtn or _G["LibAHFrame-1.0-" .. HUB_TAB_ID]
				if hBtn and hBtn.Hide then hBtn:Hide() end
				if hubFallbackBtn and hubFallbackBtn.Hide then hubFallbackBtn:Hide() end
				for _, mod in ipairs({ sellMod, buyMod, cancelMod }) do
					if mod and mod.HideTab then mod.HideTab() end
				end
				for _, b in ipairs(fullBtns) do
					if b and b.Hide then b:Hide() end
				end
				if mmLogoBtn and mmLogoBtn.Hide then mmLogoBtn:Hide() end
				AHChrome.RelayoutLibAHTabs()
				if prevView ~= nil then restoreBlizzardAHDefaultView(ahf) end
			elseif mode == "short" then
				for _, mod in ipairs({ sellMod, buyMod, cancelMod }) do
					if mod and mod.HideTab and activeHubView == nil then mod.HideTab() end
				end
				for _, b in ipairs(fullBtns) do
					if b and b.Hide then b:Hide() end
				end
				if mmLogoBtn and mmLogoBtn.Hide then mmLogoBtn:Hide() end
				AHChrome.EnsureHubAttached()
				if prevView == "sell" or prevView == "buy" or prevView == "cancel" then
					AHChrome.OpenHubSubView(prevView)
				else
					AHChrome.RelayoutLibAHTabs()
				end
			else
				AHChrome.HideHub()
				local hBtn = hubTabBtn or _G["LibAHFrame-1.0-" .. HUB_TAB_ID]
				if hBtn and hBtn.Hide then hBtn:Hide() end
				if hubFallbackBtn and hubFallbackBtn.Hide then hubFallbackBtn:Hide() end
				for _, mod in ipairs({ sellMod, buyMod, cancelMod }) do
					if mod and mod.EnsureAttached then mod.EnsureAttached() end
				end
				for _, b in ipairs({
					getTabBtnByID(sellMod, "MerchantMaster_Sell"),
					getTabBtnByID(buyMod, "MerchantMaster_Buy"),
					getTabBtnByID(cancelMod, "MerchantMaster_Cancel"),
				}) do
					if b and b.Show then b:Show() end
				end
				AHChrome.RelayoutLibAHTabs()
				if ns.app and ns.app.ensureAuctionHouseMMTab then
					ns.app.ensureAuctionHouseMMTab()
				end
				if prevView == "sell" or prevView == "buy" or prevView == "cancel" then
					local target = getSubModule(prevView)
					if target and target.SelectTab then target.SelectTab() end
				elseif prevView == "hub_menu" then
					restoreBlizzardAHDefaultView(ahf)
				end
			end
			return mode
		end

		function AHChrome.SetAHTabsMode(mode)
			local norm = AHChrome.NormalizeAHTabsMode(mode)
			if type(_G.MerchantMasterDB) ~= "table" or isSecretTbl(_G.MerchantMasterDB) then
				_G.MerchantMasterDB = {}
			end
			_G.MerchantMasterDB.ahTabsMode = norm
			AHChrome.ApplyAHTabsMode()
			return norm
		end
	end
end)()
