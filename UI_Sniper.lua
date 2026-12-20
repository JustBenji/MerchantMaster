-- MerchantMaster UI_Sniper.lua
-- Dedicated Sniper UI providing Gap Sniper (sniper_gap) and Vendor Sniper (sniper_vendor).
-- Follows Apple HIG / Liquid Glass + Warcraft Skins via UI_Theme.lua, lazy construction on
-- first Show(), zero idle OnUpdate scripts, fixed reusable virtual row pooling, and strictly
-- synchronous OnClick purchase actions for WoW Forever compliance.

local ADDON, ns = ...

-- Idempotent reload guard (test_wp2.lua): never recreate or double-register on reload.
if ns.UISniper and ns.sniperProvider then
	if _G.MerchantMasterAPI and _G.MerchantMasterAPI.RegisterSniper then
		_G.MerchantMasterAPI.RegisterSniper(ns.sniperProvider)
	end
	return
end

local UI = {}
ns.UISniper = UI

local unpack = unpack or table.unpack
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local format, tostring, tonumber, type, pairs, ipairs = string.format, tostring, tonumber, type, pairs, ipairs

---------------------------------------------------------------------------------------------------
-- Constants & Defaults
---------------------------------------------------------------------------------------------------

local ROW_POOL_SIZE = 18
local ROW_HEIGHT = 26
local HEADER_HEIGHT = 24
local LADDER_ROW_COUNT = 6
local LADDER_PANEL_HEIGHT = 160
local LADDER_ROW_HEIGHT = 17
local SCROLLBAR_WIDTH = 12
local SECTION_GAP = 8

local DE_QUALITY_LABELS = {
	all = "All (Green+)",
	green = "Uncommon",
	blue = "Rare",
	epic = "Epic",
}

local function normalizeDEQuality(q)
	if q == "green" or q == "blue" or q == "epic" or q == "all" then
		return q
	end
	return "all"
end

local function nextDEQuality(q)
	local cur = normalizeDEQuality(q)
	if cur == "all" then return "green" end
	if cur == "green" then return "blue" end
	if cur == "blue" then return "epic" end
	return "all"
end

local GAP_SCOPE_LABELS = {
	all = "All AH Items",
	commodities = "Commodities",
	items = "Equipment",
}

local function normalizeGapScope(scope)
	if scope == "commodities" or scope == "items" or scope == "all" then
		return scope
	end
	return "all"
end

local function nextGapScope(scope)
	local cur = normalizeGapScope(scope)
	if cur == "all" then return "commodities" end
	if cur == "commodities" then return "items" end
	return "all"
end

local FALLBACK_PALETTES = {
	dark = {
		mode = "dark",
		winBg = { 0.110, 0.110, 0.118, 0.99 },
		cardBg = { 0.173, 0.173, 0.180, 1.00 },
		cardAltBg = { 0.204, 0.204, 0.220, 1.00 },
		cardHover = { 0.224, 0.224, 0.239, 1.00 },
		inputBg = { 1.000, 1.000, 1.000, 0.075 },
		border = { 1.000, 1.000, 1.000, 0.12 },
		borderStrong = { 1.000, 1.000, 1.000, 0.22 },
		separator = { 0.329, 0.329, 0.345, 0.60 },
		text = { 1.000, 1.000, 1.000, 1.00 },
		textSecondary = { 0.922, 0.922, 0.961, 0.62 },
		textMuted = { 0.682, 0.682, 0.698, 1.00 },
		accentBlue = { 0.000, 0.569, 1.000, 1.00 },
		textBlue = { 0.361, 0.722, 1.000, 1.00 },
		accentGreen = { 0.188, 0.820, 0.345, 1.00 },
		accentOrange = { 1.000, 0.573, 0.188, 1.00 },
		accentRed = { 1.000, 0.380, 0.396, 1.00 },
		accentPurple = { 0.918, 0.553, 1.000, 1.00 },
		frameBorder = { 0.750, 0.560, 0.180, 1.00 },
		hexText = "ffffff",
		hexSecondary = "ebebf5",
		hexMuted = "98989d",
		hexPositive = "30d158",
		hexGreen = "30d158",
		hexBlue = "5ac8fa",
		hexOrange = "ff9230",
		hexRed = "ff4245",
		hexPurple = "bf5af2",
		hexGold = "ffd60a",
		hexSilver = "c7c7cc",
		hexCopper = "e08a5e",
	},
	light = {
		mode = "light",
		winBg = { 0.949, 0.949, 0.969, 0.99 },
		cardBg = { 1.000, 1.000, 1.000, 1.00 },
		cardAltBg = { 0.949, 0.949, 0.969, 1.00 },
		cardHover = { 0.898, 0.898, 0.918, 1.00 },
		inputBg = { 0.000, 0.000, 0.000, 0.06 },
		border = { 0.000, 0.000, 0.000, 0.08 },
		borderStrong = { 0.000, 0.000, 0.000, 0.14 },
		separator = { 0.235, 0.235, 0.263, 0.29 },
		text = { 0.000, 0.000, 0.000, 1.00 },
		textSecondary = { 0.235, 0.235, 0.263, 0.76 },
		textMuted = { 0.369, 0.384, 0.416, 1.00 },
		accentBlue = { 0.000, 0.533, 1.000, 1.00 },
		textBlue = { 0.000, 0.384, 0.800, 1.00 },
		accentGreen = { 0.000, 0.478, 0.169, 1.00 },
		accentOrange = { 0.702, 0.290, 0.000, 1.00 },
		accentRed = { 0.722, 0.078, 0.102, 1.00 },
		accentPurple = { 0.620, 0.125, 0.706, 1.00 },
		frameBorder = { 0.600, 0.440, 0.160, 1.00 },
		hexText = "000000",
		hexSecondary = "3c3c43",
		hexMuted = "5e626a",
		hexPositive = "007a2b",
		hexGreen = "007a2b",
		hexBlue = "0062cc",
		hexOrange = "b34a00",
		hexRed = "b8141a",
		hexPurple = "9e20b4",
		hexGold = "a87600",
		hexSilver = "63666e",
		hexCopper = "9c5630",
	},
}

---------------------------------------------------------------------------------------------------
-- Secret-Value & Defensive Helpers
---------------------------------------------------------------------------------------------------

local function readable(v)
	if type(_G.issecretvalue) == "function" then
		local ok, isSec = pcall(_G.issecretvalue, v)
		if not ok or isSec then return false end
	end
	if type(v) == "table" and type(_G.issecrettable) == "function" then
		local ok, isSec = pcall(_G.issecrettable, v)
		if not ok or isSec then return false end
	end
	return true
end

local function shown(frame)
	if type(frame) ~= "table" and type(frame) ~= "userdata" then
		return false
	end
	if type(frame.IsVisible) == "function" then
		local ok, val = pcall(frame.IsVisible, frame)
		if ok and readable(val) then
			return val == true
		end
	end
	if type(frame.IsShown) ~= "function" then
		return false
	end
	local ok, val = pcall(frame.IsShown, frame)
	return ok and readable(val) and val == true
end

local function safeNum(v, fallback)
	if not readable(v) then return fallback end
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then
		return fallback
	end
	return n
end

local function safeStr(v, fallback)
	if not readable(v) then return fallback or "" end
	if type(v) == "string" then return v end
	return fallback or ""
end

local function clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local uiCache = {
	qualityColors = {},
	mergedDefaults = nil,
	mergedDefaultsSE = nil,
	mergedDefaultsFn = nil,
	sortCtx = {},
	wipeArray = function(t)
		if type(_G.wipe) == "function" then
			_G.wipe(t)
		else
			for i = #t, 1, -1 do t[i] = nil end
		end
		return t
	end,
	sortAscCmp = function(a, b)
		local va, vb = a._uiSortKey, b._uiSortKey
		if va == vb then
			local na, nb = a._uiSortName, b._uiSortName
			if na ~= nb then return na < nb end
			return a._uiSortDealKey < b._uiSortDealKey
		end
		if va == nil then return false end
		if vb == nil then return true end
		return va < vb
	end,
	sortDescCmp = function(a, b)
		local va, vb = a._uiSortKey, b._uiSortKey
		if va == vb then
			local na, nb = a._uiSortName, b._uiSortName
			if na ~= nb then return na < nb end
			return a._uiSortDealKey < b._uiSortDealKey
		end
		if va == nil then return false end
		if vb == nil then return true end
		return va > vb
	end,
}

local function getNowMono()
	if type(_G.GetTime) == "function" then
		local ok, t = pcall(_G.GetTime)
		local n = ok and safeNum(t) or nil
		if n then return n end
	end
	if type(_G.time) == "function" then
		local ok, t = pcall(_G.time)
		local n = ok and safeNum(t) or nil
		if n then return n end
	end
	if type(os) == "table" and type(os.clock) == "function" then
		return os.clock()
	end
	return 0
end

local function shiftDown()
	if type(_G.IsShiftKeyDown) ~= "function" then return false end
	local ok, val = pcall(_G.IsShiftKeyDown)
	return ok and readable(val) and val == true
end

local function isAtAH()
	return shown(_G.AuctionHouseFrame)
end

local function getSE()
	local se = ns.SniperEngine
	if type(se) == "table" then return se end
	return nil
end

local function getTheme()
	local t = ns.Theme
	if type(t) == "table" then return t end
	return nil
end

function UI._liftTooltip()
	local T = getTheme()
	if T and type(T.LiftTooltip) == "function" and _G.GameTooltip then
		T.LiftTooltip(_G.GameTooltip)
	end
end

local function getPal()
	local T = getTheme()
	local mode = (T and T.GetMode and T.GetMode()) or "dark"
	if mode ~= "light" then mode = "dark" end
	local pal = (T and T.GetActivePalette and T.GetActivePalette())
		or (T and T.PALETTES and T.PALETTES[mode])
		or FALLBACK_PALETTES[mode]
	return pal, mode
end

local function isCustomSkin()
	local T = getTheme()
	return T and type(T.IsCustomSkin) == "function" and T.IsCustomSkin() == true
end

local function getTableStyle()
	if not isCustomSkin() then return "standard" end
	local T = getTheme()
	return (T and T.GetTableStyle and T.GetTableStyle()) or "t5_ruled"
end

local function hasSnapshotMode()
	if type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() then
		return false
	end
	if type(ns.HasSnapshots) == "function" and ns.HasSnapshots() then
		return true
	end
	if type(ns.HasSnapshotExtension) == "function" and ns.HasSnapshotExtension() then
		return true
	end
	if ns.app and ns.app.snapshotExtension ~= nil then
		return true
	end
	return false
end

local function applyFont(fs, size, weight, flags)
	if type(fs) ~= "table" then return end
	local T = getTheme()
	if T and type(T.ApplyFont) == "function" then
		T.ApplyFont(fs, size or 12, weight or "regular", flags or "")
	elseif type(fs.SetFont) == "function" then
		local fonts = T and T.FONTS
		local fallback = (fonts and fonts.fallback) or _G.STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF"
		local path = (weight == "semibold" or weight == "bold")
			and ((fonts and fonts.semibold) or fallback)
			or ((fonts and fonts.regular) or fallback)
		local ok = fs:SetFont(path, size or 12, flags or "")
		if ok == false then
			fs:SetFont(fallback, size or 12, flags or "")
		end
	end
	if type(fs.SetShadowOffset) == "function" then fs:SetShadowOffset(0, 0) end
	if type(fs.SetShadowColor) == "function" then fs:SetShadowColor(0, 0, 0, 0) end
end

local function setFsColor(fs, col, alphaOverride)
	if not fs or type(fs.SetTextColor) ~= "function" or type(col) ~= "table" then return end
	local r, g, b, a = col[1] or 1, col[2] or 1, col[3] or 1, alphaOverride or col[4] or 1
	if fs._uiLastR == r and fs._uiLastG == g and fs._uiLastB == b and fs._uiLastA == a then
		return
	end
	fs._uiLastR, fs._uiLastG, fs._uiLastB, fs._uiLastA = r, g, b, a
	fs:SetTextColor(r, g, b, a)
end

function uiCache.setText(fs, txt)
	if not fs or type(fs.SetText) ~= "function" then return end
	local s = (txt == nil) and "" or tostring(txt)
	if fs._uiLastText == s then return end
	fs._uiLastText = s
	fs:SetText(s)
end

function uiCache.setTex(tex, path)
	if not tex or type(tex.SetTexture) ~= "function" then return end
	if tex._uiLastTex == path then return end
	tex._uiLastTex = path
	tex:SetTexture(path)
end

function uiCache.setPill(pill, variant, text)
	if not pill or type(pill.SetVariant) ~= "function" then return end
	if pill._uiLastVar == variant and pill._uiLastText == text then return end
	pill._uiLastVar = variant
	pill._uiLastText = text
	pill:SetVariant(variant, text)
end

function uiCache.setActionBtn(btn, label, variant, enabled)
	if not btn then return end
	local wantEnabled = (enabled ~= false)
	if (not wantEnabled) and type(btn._mmResetPressFeedback) == "function" then
		btn._mmResetPressFeedback(btn)
	end
	if btn._lastText ~= label then
		btn._lastText = label
		btn:SetText(label)
	end
	if btn.SetVariant and btn._lastVariant ~= variant then
		btn._lastVariant = variant
		btn:SetVariant(variant)
	end
	if btn.SetEnabled and btn._lastEnabled ~= wantEnabled then
		btn._lastEnabled = wantEnabled
		btn:SetEnabled(wantEnabled)
	end
end

local function formatInt(n)
	local v = floor(safeNum(n, 0) + 0.5)
	local neg = v < 0
	local s = tostring(abs(v))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return neg and ("-" .. out) or out
end

local function formatMoney(copper, signed, sectionKey)
	local val = safeNum(copper)
	if val == nil then return "--" end
	local sec = sectionKey or "table_sniper"
	local T = getTheme()
	if T and type(T.FormatMoneyText) == "function" then
		local ok, txt = pcall(T.FormatMoneyText, val, signed, true, nil, sec)
		if ok and readable(txt) and type(txt) == "string" and txt ~= "" then
			return txt
		end
	end
	if type(ns.FormatMoneyCompact) == "function" then
		local ok, txt = pcall(ns.FormatMoneyCompact, val, signed, sec)
		if ok and readable(txt) and type(txt) == "string" and txt ~= "" then
			return txt
		end
	end
	local neg = val < 0
	local a = floor(abs(val) + 0.5)
	local g = floor(a / 10000)
	local s = floor((a % 10000) / 100)
	local c = a % 100
	local prefix = neg and "-" or (signed and a > 0 and "+" or "")
	if g > 0 then
		if s > 0 then return format("%s%sg %02ds", prefix, formatInt(g), s) end
		return format("%s%sg", prefix, formatInt(g))
	elseif s > 0 then
		if c > 0 then return format("%s%ds %02dc", prefix, s, c) end
		return format("%s%ds", prefix, s)
	end
	return format("%s%dc", prefix, c)
end

local function formatPercent(pct)
	local n = safeNum(pct)
	if n == nil then return "--" end
	if abs(n) >= 100 then
		return format("%.0f%%", n)
	end
	return format("%.1f%%", n)
end

local function formatHours(hours)
	local h = safeNum(hours)
	if h == nil or h <= 0 then return "--" end
	if h < 1 then
		return format("%dm", max(1, floor(h * 60 + 0.5)))
	elseif h < 48 then
		return format("%.1fh", h)
	end
	return format("%.1fd", h / 24)
end

local function formatSilverGoldInput(copper)
	local c = max(0, floor(safeNum(copper, 0) + 0.5))
	if c == 0 then return "0s" end
	if c >= 10000 and (c % 10000) == 0 then
		return format("%dg", floor(c / 10000))
	elseif c >= 10000 and (c % 100) == 0 then
		local g = floor(c / 10000)
		local s = floor((c % 10000) / 100)
		return format("%dg %ds", g, s)
	elseif (c % 100) == 0 then
		return format("%ds", floor(c / 100))
	end
	return format("%.1fs", c / 100)
end

local function parseSilverGoldInput(raw)
	local txt = safeStr(raw, ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
	if txt == "" then return 0 end
	local g = safeNum(txt:match("(%d+%.?%d*)%s*g"))
	local s = safeNum(txt:match("(%d+%.?%d*)%s*s"))
	local c = safeNum(txt:match("(%d+%.?%d*)%s*c"))
	if g or s or c then
		return max(0, floor((g or 0) * 10000 + (s or 0) * 100 + (c or 0) + 0.5))
	end
	local bare = safeNum(txt)
	if bare then
		-- Bare number in Vendor Min Profit defaults to silver (s).
		return max(0, floor(bare * 100 + 0.5))
	end
	return nil
end

local function resolveItemInfo(itemID, itemLink)
	local id = safeNum(itemID, 0)
	local name, link, quality, icon
	local query = (type(itemLink) == "string" and itemLink ~= "") and itemLink or (id > 0 and id or nil)
	if query then
		if _G.C_Item and type(_G.C_Item.GetItemInfo) == "function" then
			local ok, rName, rLink, rQual, _, _, _, _, _, _, rIcon = pcall(_G.C_Item.GetItemInfo, query)
			if ok then
				if readable(rName) and type(rName) == "string" then name = rName end
				if readable(rLink) and type(rLink) == "string" then link = rLink end
				if readable(rQual) and type(rQual) == "number" then quality = rQual end
				if readable(rIcon) and rIcon ~= nil then icon = rIcon end
			end
		elseif type(_G.GetItemInfo) == "function" then
			local ok, rName, rLink, rQual, _, _, _, _, _, _, rIcon = pcall(_G.GetItemInfo, query)
			if ok then
				if readable(rName) and type(rName) == "string" then name = rName end
				if readable(rLink) and type(rLink) == "string" then link = rLink end
				if readable(rQual) and type(rQual) == "number" then quality = rQual end
				if readable(rIcon) and rIcon ~= nil then icon = rIcon end
			end
		end
		if not icon and id > 0 and _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
			local ok, rIcon = pcall(_G.C_Item.GetItemIconByID, id)
			if ok and readable(rIcon) and rIcon ~= nil then icon = rIcon end
		end
	end
	return name, link, quality, icon
end

local function getDealItemVisual(deal)
	if type(deal) ~= "table" then return "Unknown Item", nil, 1, nil end
	local id = safeNum(deal.itemID, 0)
	local rawName = safeStr(deal.itemName or deal.name, "")
	local rawLink = safeStr(deal.itemLink, "")
	local rawQual = safeNum(deal.quality)
	local rawIcon = readable(deal.icon) and deal.icon or nil
	if deal._uiVisName
		and deal._uiVisId == id
		and deal._uiVisRawName == rawName
		and deal._uiVisRawLink == rawLink
		and (rawQual == nil or deal._uiVisQual == rawQual)
		and (rawIcon == nil or deal._uiVisIcon == rawIcon) then
		if not deal._uiVisMissAt or (getNowMono() - deal._uiVisMissAt) < 2.0 then
			return deal._uiVisName, deal._uiVisLink, deal._uiVisQual or 1, deal._uiVisIcon
		end
	end
	local name = rawName
	local link = rawLink
	local quality = rawQual
	local icon = rawIcon
	local unresolvedName = false
	if name == "" or not icon or quality == nil then
		local rName, rLink, rQual, rIcon = resolveItemInfo(id, link ~= "" and link or nil)
		if name == "" and rName then name = rName end
		if link == "" and rLink then link = rLink end
		if quality == nil and rQual then quality = rQual end
		if not icon and rIcon then icon = rIcon end
	end
	if name == "" then
		name = id > 0 and ("Item #" .. tostring(id)) or "Unknown Item"
		unresolvedName = (id > 0)
	end
	local outLink = (link ~= "" and link or nil)
	local outQual = quality or 1
	deal._uiVisId = id
	deal._uiVisRawName = rawName
	deal._uiVisRawLink = rawLink
	deal._uiVisName = name
	deal._uiVisLink = outLink
	deal._uiVisQual = outQual
	deal._uiVisIcon = icon
	deal._uiVisMissAt = unresolvedName and getNowMono() or nil
	deal._uiSortName = name:lower()
	return name, outLink, outQual, icon
end

local function qualityColorForDeal(quality, pal)
	local q = safeNum(quality, 1)
	if q == 1 then
		return pal.text
	end
	local iqc = _G.ITEM_QUALITY_COLORS
	if type(iqc) == "table" and type(iqc[q]) == "table" then
		local c = iqc[q]
		if type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
			-- In light mode darken bright uncommon green/white slightly for readability.
			if pal.mode == "light" and q == 2 then
				return pal.accentGreen
			end
			local cached = uiCache.qualityColors[q]
			if not cached or cached[1] ~= c.r or cached[2] ~= c.g or cached[3] ~= c.b then
				cached = { c.r, c.g, c.b, 1 }
				uiCache.qualityColors[q] = cached
			end
			return cached
		end
	end
	if q == 2 then return pal.accentGreen end
	if q == 3 then return pal.textBlue or pal.accentBlue end
	if q == 4 then return pal.accentPurple end
	if q == 5 then return pal.accentOrange end
	if q == 0 then return pal.textMuted end
	return pal.text
end

local function normalizeSubTab(subTab)
	if subTab == "sniper_vendor" or subTab == "vendor" then
		return "sniper_vendor"
	end
	if subTab == "sniper_de" or subTab == "de" or subTab == "disenchant" then
		return "sniper_de"
	end
	return "sniper_gap"
end

---------------------------------------------------------------------------------------------------
-- Persisted Config (MerchantMasterDB.sniper)
---------------------------------------------------------------------------------------------------

local fallbackConfig = {}

local function getMergedDefaults()
	local SE = getSE()
	local defFn = (SE and type(SE.GetDefaults) == "function") and SE.GetDefaults or nil
	if uiCache.mergedDefaults and uiCache.mergedDefaultsSE == SE and uiCache.mergedDefaultsFn == defFn then
		return uiCache.mergedDefaults
	end
	local out = {}
	if defFn then
		local ok, engDef = pcall(defFn)
		if ok and type(engDef) == "table" then
			for k, v in pairs(engDef) do
				out[k] = v
			end
		end
	end
	uiCache.mergedDefaults = out
	uiCache.mergedDefaultsSE = SE
	uiCache.mergedDefaultsFn = defFn
	return out
end

local function getConfig()
	local SE = getSE()
	local defs = getMergedDefaults()
	if SE and type(SE.GetSettings) == "function" then
		local ok, cfg = pcall(SE.GetSettings)
		if ok and type(cfg) == "table" then
			for k, v in pairs(defs) do
				if cfg[k] == nil then cfg[k] = v end
			end
			return cfg
		end
	end
	local db = _G.MerchantMasterDB
	local cfg
	if type(db) == "table" then
		if type(db.sniper) ~= "table" then db.sniper = {} end
		cfg = db.sniper
	else
		cfg = fallbackConfig
	end
	for k, v in pairs(defs) do
		if cfg[k] == nil then cfg[k] = v end
	end
	return cfg
end

local function updateConfig(key, value)
	local SE = getSE()
	if SE and type(SE.SetOption) == "function" then
		local ok, accepted = pcall(SE.SetOption, key, value)
		if ok then return accepted == true end
		return false
	end
	local cfg = getConfig()
	cfg[key] = value
	return true
end

---------------------------------------------------------------------------------------------------
-- Engine Deal Field Extractors (defensive aliases for seamless Wave B integration)
---------------------------------------------------------------------------------------------------

local function getDealKey(deal)
	if type(deal) ~= "table" then return "" end
	if deal.idKey ~= nil then return tostring(deal.idKey) end
	if deal.dealKey ~= nil then return tostring(deal.dealKey) end
	if deal.key ~= nil then return tostring(deal.key) end
	if deal.auctionID ~= nil then return tostring(deal.itemID or 0) .. ":" .. tostring(deal.auctionID) end
	return tostring(deal.itemID or 0) .. ":" .. tostring(deal.source or "")
end

local function getGapBuyQty(d) return safeNum(d.buyQty or d.qty or d.quantity, 0) end
local function getRemainingItemListings(d)
	if type(d) ~= "table" or d.kind ~= "item" then return 0 end
	if type(d.buyQueue) == "table" then
		return #d.buyQueue
	end
	local rem = safeNum(d.remainingListings)
	if rem ~= nil then return max(0, floor(rem)) end
	local lc = safeNum(d.listingCount)
	if lc ~= nil then return max(0, floor(lc)) end
	local tl = safeNum(d.totalListings)
	if tl ~= nil then return max(0, floor(tl)) end
	return 1
end
local function getGapListingCount(d)
	if type(d) ~= "table" then return 0 end
	local tl = safeNum(d.totalListings)
	if tl and tl > 0 then return floor(tl) end
	local bought = safeNum(d.boughtListings, 0)
	if bought > 0 then
		return floor(bought) + getRemainingItemListings(d)
	end
	local lc = safeNum(d.listingCount)
	if lc and lc > 0 then return floor(lc) end
	if type(d.buyQueue) == "table" and #d.buyQueue > 0 then
		return #d.buyQueue
	end
	local rem = safeNum(d.remainingListings)
	if rem and rem > 0 then return floor(rem) end
	return 0
end
local function formatGapQty(d)
	local qty = getGapBuyQty(d)
	if type(d) == "table" and d.kind == "item" then
		local totalLots = getGapListingCount(d)
		local rem = getRemainingItemListings(d)
		local bought = safeNum(d.boughtListings, 0)
		if bought > 0 and totalLots > 1 then
			return format("%sx (%d/%d lots)", formatInt(qty), rem, totalLots)
		end
		local lots = (type(d.buyQueue) == "table" and #d.buyQueue > 0) and #d.buyQueue or totalLots
		if lots > 1 then
			return format("%sx (%d lots)", formatInt(qty), lots)
		elseif lots == 1 then
			return format("%sx (1 lot)", formatInt(qty))
		end
		return format("%sx", formatInt(qty))
	end
	return formatInt(qty)
end
local function getGapAvgBuy(d) return safeNum(d.avgBuyPrice or d.avgBuy or d.avgUnitPrice, 0) end
local function getGapNextTier(d) return safeNum(d.nextTierPrice or d.nextTier or d.wallPrice, 0) end
local function getGapRelistPrice(d) return safeNum(d.relistPrice or d.resalePrice, max(0, getGapNextTier(d) - 1)) end
local function getGapPct(d) return safeNum(d.gapPct, 0) end
local function getGapRoiPct(d) return safeNum(d.roiPct, 0) end
local function getGapNetProfit(d) return safeNum(d.netProfit or d.profit, 0) end
local function getGapDailySold(d) return safeNum(d.dailySold or d.salesPerDay or d.effectiveDailySold, 0) end
local function getGapEstHours(d)
	local h = safeNum(d.estHoursToSell)
	if h and h > 0 then return h end
	local ds = getGapDailySold(d)
	local qty = getGapBuyQty(d)
	if ds > 0 and qty > 0 then
		return (qty / ds) * 24
	end
	return nil
end

local function getVendorAhPrice(d) return safeNum(d.ahPrice or d.minPrice or d.buyoutAmount or d.unitPrice, 0) end
local function getVendorSell(d) return safeNum(d.vendorSell or d.vendorPrice, 0) end
local function getVendorProfitUnit(d)
	local p = safeNum(d.profitPerUnit or d.unitProfit)
	if p ~= nil then return p end
	return getVendorSell(d) - getVendorAhPrice(d)
end
local function getVendorQty(d) return max(1, floor(safeNum(d.totalQuantity or d.qty or d.quantity, 1))) end
local function getVendorTotalProfit(d)
	local tp = safeNum(d.totalProfit)
	if tp ~= nil then return tp end
	return max(0, getVendorProfitUnit(d)) * getVendorQty(d)
end

local function getDynamicDECut(deal)
	local dCut = type(deal) == "table" and safeNum(deal.ahCutRate) or nil
	if dCut ~= nil and dCut >= 0 and dCut < 0.99 then
		return dCut
	end
	local econ = type(deal) == "table" and safeStr(deal.economy, "") or ""
	if type(ns.GetDynamicAHCut) == "function" then
		local ok, c = pcall(ns.GetDynamicAHCut, econ ~= "" and econ or nil)
		local cn = ok and safeNum(c) or nil
		if cn ~= nil and cn >= 0 and cn < 0.99 then
			return cn
		end
	end
	local SE = getSE()
	if SE and type(SE.GetDynamicAuctionCut) == "function" then
		local ok, c = pcall(SE.GetDynamicAuctionCut)
		local cn = ok and safeNum(c) or nil
		if cn ~= nil and cn >= 0 and cn < 0.99 then
			return cn
		end
	end
	return 0.05
end

local function getDEAhPrice(d)
	return safeNum(d.ahPrice or d.minPrice or d.buyoutAmount or d.unitPrice, 0)
end
local function getDEGrossValue(d, useAS)
	local bd = type(d.deBreakdown) == "table" and d.deBreakdown or nil
	local gross = safeNum(d.deGross)
	if gross == nil and bd then gross = safeNum(bd.grossCopper) end
	local asGross = safeNum(d.deAsGross)
	if asGross == nil and bd then asGross = safeNum(bd.asGrossCopper) end
	local asMult = 1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20)
	local netMult = max(0.01, 1 - getDynamicDECut(d))
	if gross == nil then
		local net = safeNum(d.deNet)
		if net ~= nil then
			gross = floor((net / netMult) + 0.5)
		end
	end
	if useAS then
		if asGross ~= nil then return asGross end
		if gross ~= nil then
			return (bd and bd.hasSalvagerBonus == false) and gross or floor(gross * asMult + 0.5)
		end
		local asNet = safeNum(d.deAsNet)
		if asNet ~= nil then return floor((asNet / netMult) + 0.5) end
	else
		if gross ~= nil then return gross end
	end
	return safeNum(d.deDisplayValue or d.deValue or d.vendorSell, 0)
end
local function getDEDisplayValue(d, useAS)
	return getDEGrossValue(d, useAS)
end
local function getDEEffectiveValue(d, useAS, applyAHCut)
	local cutOn = (applyAHCut ~= false)
	if not cutOn then
		return getDEGrossValue(d, useAS)
	end
	local bd = type(d.deBreakdown) == "table" and d.deBreakdown or nil
	local net = safeNum(d.deNet)
	local asNet = safeNum(d.deAsNet)
	local asMult = 1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20)
	local netMult = max(0.01, 1 - getDynamicDECut(d))
	if useAS then
		if asNet ~= nil then return asNet end
		if net ~= nil then
			return (bd and bd.hasSalvagerBonus == false) and net or floor(net * asMult + 0.5)
		end
	else
		if net ~= nil then return net end
	end
	local gross = safeNum(d.deGross)
	if gross ~= nil then
		local n = floor(gross * netMult + 0.5)
		local eligible = not (bd and bd.hasSalvagerBonus == false)
		return (useAS and eligible) and floor(n * asMult + 0.5) or n
	end
	return safeNum(d.deValue or d.vendorSell, 0)
end
local function getDEProfitUnit(d, useAS, applyAHCut)
	local val = getDEEffectiveValue(d, useAS, applyAHCut)
	local ahp = getDEAhPrice(d)
	if val > 0 or ahp > 0 then
		return val - ahp
	end
	return safeNum(d.profitPerUnit or d.unitProfit, 0)
end
local function getDEProfitableQty(d)
	return max(1, floor(safeNum(d.profitableQty or d.buyQty or d.quantity or d.totalQuantity, 1)))
end
local function getDEListedQty(d)
	return max(getDEProfitableQty(d), floor(safeNum(d.listedQty or d.totalQuantity or d.quantity, 1)))
end
local function getDETotalCost(d)
	local c = safeNum(d.totalCost)
	if c ~= nil and c > 0 then return c end
	return getDEAhPrice(d) * getDEProfitableQty(d)
end
local function getDETotalRevenue(d, useAS, applyAHCut)
	local cutOn = (applyAHCut ~= false)
	local dealCut = (d.usedAHCut ~= false)
	if (useAS == true) == (d.usedArcaneSalvager == true)
		and cutOn == dealCut
		and safeNum(d.totalRevenue) ~= nil then
		return d.totalRevenue
	end
	return getDEEffectiveValue(d, useAS, cutOn) * getDEProfitableQty(d)
end
local function getDETotalProfit(d, useAS, applyAHCut)
	local cutOn = (applyAHCut ~= false)
	local dealCut = (d.usedAHCut ~= false)
	if d.depthVerified == true
		and safeNum(d.totalProfit) ~= nil
		and ((useAS == true) == (d.usedArcaneSalvager == true))
		and (cutOn == dealCut) then
		return d.totalProfit
	end
	local rev = getDETotalRevenue(d, useAS, cutOn)
	local cost = getDETotalCost(d)
	if rev > 0 or cost > 0 then
		return rev - cost
	end
	return getDEProfitUnit(d, useAS, cutOn) * getDEProfitableQty(d)
end
local function formatDEQty(d)
	local prof = getDEProfitableQty(d)
	local listed = getDEListedQty(d)
	if d.depthVerified == true then
		if listed > prof then
			return format("%d/%d", prof, listed)
		end
		return tostring(prof)
	end
	if listed > 1 then
		return format("<=%d", listed)
	end
	return "1"
end
local function getDEYieldText(d)
	local s = safeStr(d.dePrimarySummary, "")
	if s ~= "" then return s end
	local bd = type(d.deBreakdown) == "table" and d.deBreakdown or nil
	if bd and safeStr(bd.primarySummary, "") ~= "" then
		return bd.primarySummary
	end
	return "--"
end

local function getActivePurchaseState()
	local SE = getSE()
	if SE and type(SE.GetPurchaseState) == "function" then
		local ok, ps = pcall(SE.GetPurchaseState)
		if ok and type(ps) == "table" then return ps end
	end
	return nil
end

local function resolveDealStep(deal, ps)
	if type(deal) ~= "table" then return "ready" end
	local SE = getSE()
	if SE and type(SE.pendingCheck) == "table" and SE.pendingCheck.deal == deal then
		return "checking"
	end
	local step = safeStr(deal.purchaseState or deal.actionState or deal.state or deal.status, "")
	if ps and (ps.active or ps.step or ps.state) then
		local psKey = (ps.idKey or ps.dealKey) and tostring(ps.idKey or ps.dealKey) or nil
		local dKey = getDealKey(deal)
		local matches = (ps.deal and ps.deal == deal)
			or (psKey and psKey == dKey)
			or (not psKey and ps.itemID and deal.itemID and ps.itemID == deal.itemID and (not ps.auctionID or ps.auctionID == deal.auctionID))
		if matches then
			local pStep = safeStr(ps.step or ps.state, "")
			if pStep ~= "" then step = pStep end
		end
	end
	step = step:lower()
	if (step == "ready_to_buy" or step == "verified")
		and deal.verifiedAt and SE and SE.LIVE_CHECK_TTL then
		local vAt = safeNum(deal.verifiedAt)
		local ttl = safeNum(SE.LIVE_CHECK_TTL)
		if vAt and ttl and ttl > 0 and (getNowMono() - vAt) > ttl then
			return "expired"
		end
	end
	if step == "" or step == "new" or step == "idle" then return "ready" end
	return step
end

local BLOCKED_REASON_LABELS = {
	ah_closed = { "Open AH", "Open the Auction House before buying or checking." },
	ah_busy = { "AH Busy", "Auction House channel busy. Try again in a moment." },
	bid_failed = { "Buy Failed", "Auction House buyout failed. Click Buy or Check again." },
	cart_buyer_busy = { "Cart Buyer Busy", "Finish or pause Cart Buyer before starting a sniper action." },
	insufficient_gold = { "Not Enough Gold", "Not enough gold for this purchase." },
	throttled = { "AH Busy", "Auction House busy. Click again in a moment." },
	purchase_in_flight = { "Purchase Active", "Another sniper purchase is already in flight." },
	needs_live_scan = { "Check at AH", "Snapshot equipment deal requires live Check at the Auction House." },
	expired = { "Check Expired", "Live verification expired. Click Check again." },
	unprofitable = { "Price Changed", "Listing is no longer profitable at current price." },
	empty_shortlist = { "No Matches", "No items matched your current shortlist filters." },
	insufficient_live_history = {
		"Need AH History",
		"Scan the AH at least twice (15+ minutes apart) to build local baseline prices for Gap Sniper.",
	},
	api_unavailable = { "AH Unavailable", "Auction House API is currently unavailable." },
}

local function describeBlockedReason(errCode, engineMsg)
	local code = safeStr(errCode, ""):lower()
	local entry = BLOCKED_REASON_LABELS[code]
	local eng = safeStr(engineMsg, "")
	if entry then
		return entry[1], (eng ~= "" and eng or entry[2])
	end
	if eng ~= "" then
		local short = (#eng > 22) and (eng:sub(1, 19) .. "...") or eng
		return short, eng
	end
	if code ~= "" then
		return code, "Action blocked: " .. code
	end
	return "Action Blocked", "Action could not be completed."
end

local function gapActionPresentation(deal, ps, isSelected)
	local step = resolveDealStep(deal, ps)
	if step == "checking" or step == "verifying" then
		return "Checking...", "secondary", false, "checking"
	elseif step == "unavailable" or step == "gone" then
		return "Gone", "ghost", false, "unavailable"
	elseif step == "quoting" or step == "requesting_quote" then
		return "Quoting...", "secondary", false, step
	elseif step == "awaiting_confirm" or step == "confirm" then
		return "Confirm", "primary", true, step
	elseif step == "confirming" or step == "buying" or step == "purchasing" then
		return "Buying...", "secondary", false, step
	elseif step == "bought" or step == "purchased" or step == "done" then
		return "Bought", "ghost", false, step
	end

	-- Reserve solid primary CTA strictly for Confirm or the actively selected deal row.
	local readyVariant = isSelected and "primary" or "secondary"
	if type(deal) == "table" and deal.kind == "item" then
		if deal.needsLiveScan == true or type(deal.buyQueue) ~= "table" then
			return "Check", "secondary", true, "needs_live_scan"
		end
		local rem = getRemainingItemListings(deal)
		if rem <= 0 then
			return "Bought", "ghost", false, "bought"
		end
		local label = (rem > 1) and format("Buy (%d)", rem) or "Buy"
		if step == "failed" or step == "cancelled" or step == "canceled" or step == "expired" then
			return label, "secondary", true, step
		end
		return label, readyVariant, true, "ready"
	end

	if step == "failed" or step == "cancelled" or step == "canceled" or step == "expired" then
		return "Buy", "secondary", true, step
	end
	return "Buy", readyVariant, true, "ready"
end

local function vendorActionPresentation(deal, ps)
	local step = resolveDealStep(deal, ps)
	local isComm = (deal and (deal.isCommodity == true or deal.kind == "commodity"))
	if step == "checking" or step == "verifying" then
		return "Checking...", "secondary", false, "Checking"
	elseif step == "quoting" or step == "requesting_quote" then
		return "Quoting...", "secondary", false, "Quoting"
	elseif step == "awaiting_confirm" or step == "confirm" then
		return "Confirm", "primary", true, "Confirm"
	elseif step == "ready_to_buy" or step == "verified" then
		local qn = (type(deal) == "table" and type(deal.buyQueue) == "table") and #deal.buyQueue or 0
		return (qn > 1 and format("Buy (%d)", qn) or "Buy"), "primary", true, "Verified"
	elseif step == "buying" or step == "confirming" or step == "purchasing" then
		return "Buying...", "secondary", false, "Buying"
	elseif step == "bought" or step == "purchased" or step == "done" then
		return "Bought", "ghost", false, "Bought"
	elseif step == "gone" or step == "unavailable" then
		return "Gone", "ghost", false, "Gone"
	elseif step == "price_up" or step == "overpriced" or step == "not_profitable" then
		return "Price Up", "ghost", false, "Price Up"
	elseif step == "expired" then
		return "Check", "secondary", true, "Expired"
	elseif step == "unverified" then
		return "Check", "secondary", true, "New"
	elseif step == "failed" or step == "cancelled" or step == "canceled" then
		return isComm and "Buy" or "Check", "secondary", true, "Retry"
	end
	if isComm then
		return "Buy", "secondary", true, "Ready"
	end
	return "Check", "secondary", true, "New"
end

---------------------------------------------------------------------------------------------------
-- Internal State
---------------------------------------------------------------------------------------------------

local state = {
	_h = uiCache,
	parent = nil,
	root = nil,
	built = false,
	themeHooked = false,
	listenerHooked = false,
	activeSubTab = "sniper_gap",
	dirty = true,
	themeDirty = false,
	_inShow = false,
	refreshTimerPending = false,
	pendingRefreshReason = nil,
	refreshSerial = 0,

	gapView = nil,
	vendorView = nil,
	deView = nil,

	gapSort = { col = "netProfit", asc = false },
	vendorSort = { col = "profitPerUnit", asc = false },
	deSort = { col = "totalProfit", asc = false },
	gapRows = {},
	vendorRows = {},
	deRows = {},
	gapDealsDirty = true,

	selectedGapKey = nil,
	selectedGapDeal = nil,
	ladderExpanded = false,

	statusOverride = nil,
	statusMessage = nil,
	statusVariant = nil,
	vendorStatusMsg = nil,
	vendorStatusIsError = false,
	vendorStatusAt = 0,
	deStatusMsg = nil,
	deStatusIsError = false,
	deStatusAt = 0,
	_deMatWarn = nil,
	_deMatWarnAt = nil,

	styledCards = {},
	themedText = {},
	themedSeparators = {},
	tables = {},
}

---------------------------------------------------------------------------------------------------
-- Surface & Skin Helpers (Apple HIG + Warcraft Skins)
---------------------------------------------------------------------------------------------------

local function createSurfaceCard(parent, kind, fillKey)
	local f = CreateFrame("Frame", nil, parent)
	local T = getTheme()
	local card
	if T and type(T.NineApple) == "function" then
		card = T.NineApple(f, kind or "glass_r10", fillKey or "cardBg", false, { noSpecular = true })
	end
	local bgFallback = not card and f:CreateTexture(nil, "BACKGROUND") or nil
	if bgFallback then bgFallback:SetAllPoints(f) end

	local skinEdges = {}
	for _, side in ipairs({ "top", "bottom", "left", "right" }) do
		local t = f:CreateTexture(nil, "BORDER", nil, 2)
		if side == "top" then
			t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
			t:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
			t:SetHeight(1)
		elseif side == "bottom" then
			t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
			t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
			t:SetHeight(1)
		elseif side == "left" then
			t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
			t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
			t:SetWidth(1)
		else
			t:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
			t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
			t:SetWidth(1)
		end
		t:Hide()
		skinEdges[side] = t
	end

	local entry = {
		frame = f,
		card = card,
		bgFallback = bgFallback,
		fillKey = fillKey or "cardBg",
		skinEdges = skinEdges,
	}
	state.styledCards[#state.styledCards + 1] = entry
	return f, entry
end

local function paintSurfaceCard(entry, pal)
	if not entry then return end
	if entry.card and entry.card.UpdateTheme then
		entry.card:UpdateTheme()
	elseif entry.bgFallback then
		local col = pal[entry.fillKey] or pal.cardBg
		entry.bgFallback:SetColorTexture(col[1], col[2], col[3], col[4] or 1)
	end
	local custom = isCustomSkin()
	local fb = pal.frameBorder or pal.borderStrong or { 0.75, 0.56, 0.18, 0.85 }
	for _, tex in pairs(entry.skinEdges) do
		if custom then
			tex:SetColorTexture(fb[1], fb[2], fb[3], 0.72)
			tex:Show()
		else
			tex:Hide()
		end
	end
end

local function registerThemedFs(fs, colorKey)
	state.themedText[#state.themedText + 1] = { fs = fs, key = colorKey or "text" }
	return fs
end

local function createSeparator(parent)
	local tex = parent:CreateTexture(nil, "ARTWORK")
	tex:SetHeight(1)
	state.themedSeparators[#state.themedSeparators + 1] = tex
	return tex
end

-- Zero-idle-OnUpdate micro-UX delegate (backed by shared ns.Theme helpers, 0 extra upvalues).
state._micro = {}
do
	local M = state._micro
	function M.stopFade(tex)
		local T = getTheme()
		if T and type(T.StopFade) == "function" then
			return T.StopFade(tex)
		end
	end
	function M.fadeAlpha(tex, toAlpha, duration, hideAtZero)
		local T = getTheme()
		if T and type(T.FadeAlpha) == "function" then
			return T.FadeAlpha(tex, toAlpha, duration, hideAtZero)
		end
		if tex and tex.SetAlpha then
			local target = clamp(tonumber(toAlpha) or 0, 0, 1)
			if target > 0 and tex.Show then tex:Show() end
			tex:SetAlpha(target)
			if hideAtZero and target <= 0.001 and tex.Hide then tex:Hide() end
		end
	end
	function M.attachButton(btn, opts)
		local T = getTheme()
		if T and type(T.AttachTactileMicroUX) == "function" then
			return T.AttachTactileMicroUX(btn, opts)
		end
		return btn
	end
end

local function createButton(parent, label, w, h, opts)
	local T = getTheme()
	local initVariant = (opts and opts.variant) or "secondary"
	local b
	if T and type(T.CreatePlateButton) == "function" then
		b = T.CreatePlateButton(parent, label, w, h, opts)
		if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end
		b._sniperVariant = initVariant
		if type(b.SetVariant) == "function" then
			local origSetVar = b.SetVariant
			function b:SetVariant(v)
				self._sniperVariant = v or self._sniperVariant
				return origSetVar(self, v)
			end
		end
		return b
	end
	b = CreateFrame("Button", nil, parent)
	b:SetSize(w or 96, h or 24)
	if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(b)
	bg:SetColorTexture(0.24, 0.24, 0.28, 1)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("CENTER", 0, 0)
	fs:SetText(label or "")
	if b.SetFontString then b:SetFontString(fs) end
	b.fs = fs
	b._sniperVariant = initVariant
	function b:SetVariant(v) self._sniperVariant = v or self._sniperVariant end
	function b:SetActive() end
	state._micro.attachButton(b, { addHover = true, hoverAlpha = 0.08 })
	return b
end

local function createBadgePill(parent, text, variant, opts)
	local T = getTheme()
	if T and type(T.CreateBadgePill) == "function" then
		return T.CreateBadgePill(parent, text, variant, opts)
	end
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(84, (opts and opts.height) or 20)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(f)
	bg:SetColorTexture(0.25, 0.25, 0.30, 0.85)
	local lbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	lbl:SetPoint("CENTER", 0, 0)
	lbl:SetText(text or "")
	local pill = { frame = f, label = lbl, variant = variant or "neutral" }
	function pill:SetVariant(v, t)
		if v then self.variant = v end
		if t ~= nil then
			lbl:SetText(tostring(t))
			f:SetWidth(max(44, #tostring(t) * 6 + 16))
		end
	end
	return pill
end

local function createProgressBar(parent, h, opts)
	local T = getTheme()
	if T and type(T.CreateProgressBar) == "function" then
		return T.CreateProgressBar(parent, h or 6, opts)
	end
	local f = CreateFrame("Frame", nil, parent)
	f:SetHeight(h or 6)
	local track = f:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints(f)
	track:SetColorTexture(1, 1, 1, 0.14)
	local fill = f:CreateTexture(nil, "ARTWORK")
	fill:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
	fill:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
	fill:SetWidth(1)
	fill:SetColorTexture(0.0, 0.569, 1.0, 0.9)
	local bar = { frame = f, _frac = 0 }
	function bar:SetValue(frac, col)
		self._frac = clamp(safeNum(frac, 0), 0, 1)
		local w = max(1, (f.GetWidth and f:GetWidth()) or 160)
		fill:SetWidth(max(1, floor(w * self._frac + 0.5)))
		if self._frac <= 0 then fill:Hide() else fill:Show() end
		if type(col) == "table" then
			fill:SetColorTexture(col[1], col[2], col[3], col[4] or 0.9)
		end
	end
	function bar:SetColor(col)
		if type(col) == "table" then
			fill:SetColorTexture(col[1], col[2], col[3], col[4] or 0.9)
		end
	end
	return bar
end

local function createNumericField(parent, labelText, boxW, tooltipText, onCommit, railOpts)
	local wrap = CreateFrame("Frame", nil, parent)
	wrap:SetHeight(22)

	local fixedLblW = railOpts and tonumber(railOpts.labelW) or nil
	local lbl = wrap:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	lbl:SetPoint("LEFT", wrap, "LEFT", 0, 0)
	if fixedLblW then
		lbl:SetWidth(fixedLblW)
		lbl:SetJustifyH((railOpts and railOpts.labelJustify) or "RIGHT")
	else
		lbl:SetJustifyH("LEFT")
	end
	if lbl.SetWordWrap then lbl:SetWordWrap(false) end
	applyFont(lbl, 11, "regular")
	lbl:SetText(labelText)
	registerThemedFs(lbl, "textSecondary")

	local effBoxW = boxW or 48
	local box = CreateFrame("EditBox", nil, wrap)
	box:SetSize(effBoxW, 20)
	box:SetPoint("LEFT", lbl, "RIGHT", 6, 0)
	if box.SetAutoFocus then box:SetAutoFocus(false) end
	if box.SetMaxLetters then box:SetMaxLetters(14) end
	if box.SetJustifyH then box:SetJustifyH("RIGHT") end

	local T = getTheme()
	if T and type(T.StyleEditBox) == "function" then
		T.StyleEditBox(box, { pill = false, border = true, fontSize = 11, leftInset = 6, rightInset = 6 })
	else
		applyFont(box, 11, "regular")
		local bg = box:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(box)
		bg:SetColorTexture(1, 1, 1, 0.08)
	end

	local function commit(isBlur)
		local curTxt = box:GetText()
		if isBlur and box._mmFocusVal ~= nil and curTxt == box._mmFocusVal then
			return
		end
		box._mmFocusVal = curTxt
		if type(onCommit) == "function" then
			onCommit(curTxt, box)
		end
	end
	box:SetScript("OnEditFocusGained", function(self)
		self._mmFocusVal = self:GetText()
	end)
	box:SetScript("OnEnterPressed", function(self)
		commit(false)
		if self.ClearFocus then self:ClearFocus() end
	end)
	box:SetScript("OnEscapePressed", function(self)
		self._mmFocusVal = self:GetText()
		if self.ClearFocus then self:ClearFocus() end
		if UI.IsShown() then UI.Refresh("escape_filter") end
	end)
	box:SetScript("OnEditFocusLost", function()
		commit(true)
	end)

	if tooltipText and tooltipText ~= "" then
		local function showTip(owner)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(owner, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine(labelText, 1, 1, 1)
			_G.GameTooltip:AddLine(tooltipText, 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end
		local function hideTip()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end
		box:HookScript("OnEnter", showTip)
		box:HookScript("OnLeave", hideTip)
	end

	local lblW = fixedLblW or max(36, ceil((lbl.GetStringWidth and lbl:GetStringWidth()) or (#labelText * 6)))
	wrap:SetWidth(lblW + 6 + effBoxW + 4)
	wrap._railLabelW = lblW

	return { wrap = wrap, label = lbl, box = box }
end

local function createToggleField(parent, labelText, tooltipText, onToggle)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetSize(34, 18)
	local lbl = cb.Text or cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	lbl:SetText(labelText)
	cb.label = lbl
	local T = getTheme()
	if T and type(T.SkinCheckButton) == "function" then
		T.SkinCheckButton(cb)
	else
		applyFont(lbl, 11, "regular")
		lbl:ClearAllPoints()
		lbl:SetPoint("LEFT", cb, "RIGHT", 6, 0)
	end
	applyFont(lbl, 11, "regular")

	cb:SetScript("OnClick", function(self)
		local on = self.GetChecked and self:GetChecked() and true or false
		if type(onToggle) == "function" then
			onToggle(on)
		end
	end)
	if tooltipText and tooltipText ~= "" then
		cb:HookScript("OnEnter", function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine(labelText, 1, 1, 1)
			_G.GameTooltip:AddLine(tooltipText, 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end)
		cb:HookScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
	end
	return cb
end

---------------------------------------------------------------------------------------------------
-- Fixed Reusable Virtual Pooled Table
---------------------------------------------------------------------------------------------------

local function createPooledTable(parent, columns, opts)
	opts = opts or {}
	local container, cardEntry = createSurfaceCard(parent, "glass_r10", "cardBg")

	-- Header bar
	local header = CreateFrame("Frame", nil, container)
	header:SetHeight(HEADER_HEIGHT)
	header:SetPoint("TOPLEFT", container, "TOPLEFT", 1, -1)
	header:SetPoint("TOPRIGHT", container, "TOPRIGHT", -1, -1)

	local headerBg = header:CreateTexture(nil, "BACKGROUND", nil, 1)
	headerBg:SetAllPoints(header)
	headerBg:Hide()

	local headerSep = createSeparator(header)
	headerSep:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 6, 0)
	headerSep:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", -6, 0)

	-- Body clip area
	local body = CreateFrame("Frame", nil, container)
	body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 4, -3)
	body:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -(SCROLLBAR_WIDTH + 8), 4)
	if body.SetClipsChildren then body:SetClipsChildren(true) end
	if body.EnableMouseWheel then body:EnableMouseWheel(true) end

	-- Slim scrollbar
	local scrollBar = CreateFrame("Slider", nil, container)
	scrollBar:SetWidth(SCROLLBAR_WIDTH)
	scrollBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", -3, -(HEADER_HEIGHT + 4))
	scrollBar:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -3, 4)
	if scrollBar.SetOrientation then scrollBar:SetOrientation("VERTICAL") end
	if scrollBar.SetMinMaxValues then scrollBar:SetMinMaxValues(0, 0) end
	if scrollBar.SetValueStep then scrollBar:SetValueStep(1) end
	if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
	if scrollBar.SetValue then scrollBar:SetValue(0) end
	local thumb = scrollBar:CreateTexture(nil, "ARTWORK")
	thumb:SetSize(4, 32)
	thumb:SetColorTexture(1, 1, 1, 0.28)
	if scrollBar.SetThumbTexture then scrollBar:SetThumbTexture(thumb) end
	local T = getTheme()
	if T and type(T.SlimScrollBar) == "function" then
		T.SlimScrollBar(scrollBar)
	end

	-- Empty state text
	local emptyFs = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	emptyFs:SetPoint("CENTER", body, "CENTER", 0, 4)
	emptyFs:SetWidth(420)
	emptyFs:SetJustifyH("CENTER")
	if emptyFs.SetWordWrap then emptyFs:SetWordWrap(true) end
	applyFont(emptyFs, 12, "regular")
	registerThemedFs(emptyFs, "textMuted")
	emptyFs:Hide()

	local tbl = {
		container = container,
		cardEntry = cardEntry,
		header = header,
		headerBg = headerBg,
		headerSep = headerSep,
		body = body,
		scrollBar = scrollBar,
		emptyFs = emptyFs,
		columns = columns,
		headers = {},
		rows = {},
		data = {},
		scrollOffset = 0,
		visibleCount = ROW_POOL_SIZE,
		colX = {},
		colW = {},
		opts = opts,
		_settingSlider = false,
	}

	-- Create column header buttons
	for idx, col in ipairs(columns) do
		local hb = CreateFrame("Button", nil, header)
		hb:SetHeight(HEADER_HEIGHT)
		if hb.SetPushedTextOffset then hb:SetPushedTextOffset(0, 0) end
		local fs = hb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("LEFT", hb, "LEFT", 4, 0)
		fs:SetPoint("RIGHT", hb, "RIGHT", -4, 0)
		fs:SetJustifyH(col.align or "LEFT")
		if fs.SetWordWrap then fs:SetWordWrap(false) end
		if fs.SetMaxLines then fs:SetMaxLines(1) end
		applyFont(fs, 11, "semibold")
		fs:SetText(col.label)
		hb.fs = fs
		hb.col = col

		local hl = hb:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(hb)
		hl:SetColorTexture(1, 1, 1, 0.05)

		if col.sortable ~= false then
			hb:SetScript("OnClick", function()
				if type(opts.onHeaderClick) == "function" then
					opts.onHeaderClick(col.key)
				end
			end)
			state._micro.attachButton(hb, { addHover = true, hoverAlpha = 0.06 })
		end
		if col.hint then
			hb:HookScript("OnEnter", function(self)
				if not _G.GameTooltip then return end
				_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
				_G.GameTooltip:ClearLines()
				_G.GameTooltip:AddLine(col.label, 1, 1, 1)
				_G.GameTooltip:AddLine(col.hint, 0.85, 0.85, 0.90, true)
				UI._liftTooltip()
				_G.GameTooltip:Show()
			end)
			hb:HookScript("OnLeave", function()
				if _G.GameTooltip then _G.GameTooltip:Hide() end
			end)
		end
		tbl.headers[idx] = hb
	end

	local function resetRowButton(row)
		local btn = row and row.actionBtn
		if btn and type(btn._mmResetPressFeedback) == "function" then
			btn._mmResetPressFeedback(btn)
		end
	end

	local function layoutRow(row, i)
		if not row then return end
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -((i - 1) * ROW_HEIGHT))
		row:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -((i - 1) * ROW_HEIGHT))
		if tbl.colX[1] == nil then return end
		for idx, col in ipairs(tbl.columns) do
			local cell = row.cells[idx]
			local cx = tbl.colX[idx]
			local cw = tbl.colW[idx]
			if col.kind == "item" or col.kind == "action" then
				cell:ClearAllPoints()
				cell:SetPoint("TOPLEFT", row, "TOPLEFT", cx, 0)
				cell:SetWidth(cw)
				if col.kind == "action" and cell.btn then
					cell.btn:SetWidth(max(48, cw - 6))
				end
			else
				cell:ClearAllPoints()
				cell:SetPoint("LEFT", row, "LEFT", cx + 4, 0)
				cell:SetWidth(max(12, cw - 8))
			end
		end
	end

	local function paintRowChrome(row, pal)
		if not row then return end
		row._bgMode = nil
		row._bgPalMode = nil
		if row.actionBtn then
			row.actionBtn._lastVariant = nil
			row.actionBtn._lastEnabled = nil
		end
		for _, cell in ipairs(row.cells) do
			if type(cell) == "table" then
				if cell.fs then cell.fs._uiLastR = nil end
				if cell._uiLastR ~= nil then cell._uiLastR = nil end
			end
		end
		if row.hl and row.hl.SetColorTexture then
			if pal.mode == "light" then
				row.hl:SetColorTexture(0, 0, 0, 0.04)
			else
				row.hl:SetColorTexture(1, 1, 1, 0.055)
			end
		end
		if row.rule and row.rule.SetColorTexture then
			local sep = pal.separator
			row.rule:SetColorTexture(sep[1], sep[2], sep[3], (sep[4] or 0.4) * 0.45)
		end
		if row.selBar and row.selBar.SetColorTexture then
			local ac = pal.accentBlue
			row.selBar:SetColorTexture(ac[1], ac[2], ac[3], 1)
		end
	end

	-- Lazily allocate up to ROW_POOL_SIZE reusable row frames on demand
	local function ensureRow(i)
		local existing = tbl.rows[i]
		if existing then return existing end
		local row = CreateFrame("Button", nil, body)
		row:SetHeight(ROW_HEIGHT)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row._poolIndex = i
		row._uiShown = false

		local bg = row:CreateTexture(nil, "BACKGROUND", nil, 0)
		bg:SetAllPoints(row)
		row.bg = bg

		local selBar = row:CreateTexture(nil, "ARTWORK", nil, 1)
		selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
		selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 2)
		selBar:SetWidth(3)
		selBar:Hide()
		row.selBar = selBar

		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(row)
		hl:SetColorTexture(1, 1, 1, 0.06)
		row.hl = hl

		local rule = row:CreateTexture(nil, "BORDER", nil, 0)
		rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 4, 0)
		rule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 0)
		rule:SetHeight(1)
		row.rule = rule

		row.cells = {}
		for idx, col in ipairs(columns) do
			if col.kind == "item" then
				local cell = CreateFrame("Frame", nil, row)
				cell:SetHeight(ROW_HEIGHT)
				local ic = cell:CreateTexture(nil, "ARTWORK")
				ic:SetSize(18, 18)
				ic:SetPoint("LEFT", cell, "LEFT", 4, 0)
				if ic.SetTexCoord then ic:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
				local fs = cell:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				fs:SetPoint("LEFT", ic, "RIGHT", 6, 0)
				fs:SetPoint("RIGHT", cell, "RIGHT", -4, 0)
				fs:SetJustifyH("LEFT")
				if fs.SetWordWrap then fs:SetWordWrap(false) end
				if fs.SetMaxLines then fs:SetMaxLines(1) end
				applyFont(fs, 11, "regular")
				local badgeFs = cell:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				badgeFs:SetPoint("RIGHT", cell, "RIGHT", -4, 0)
				badgeFs:SetJustifyH("RIGHT")
				if badgeFs.SetWordWrap then badgeFs:SetWordWrap(false) end
				if badgeFs.SetMaxLines then badgeFs:SetMaxLines(1) end
				applyFont(badgeFs, 9.5, "semibold")
				badgeFs:Hide()
				cell.icon = ic
				cell.fs = fs
				cell.badgeFs = badgeFs
				cell._badgeShown = false
				row.cells[idx] = cell
			elseif col.kind == "action" then
				local cell = CreateFrame("Frame", nil, row)
				cell:SetHeight(ROW_HEIGHT)
				local btn = createButton(cell, "Buy", max(64, (col.width or 84) - 8), ROW_HEIGHT - 6, {
					variant = "secondary",
					fontSize = 11,
					weight = "semibold",
				})
				btn:SetPoint("CENTER", cell, "CENTER", 0, 0)
				btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
				-- Strictly synchronous OnClick handler for WoW Forever protected AH calls.
				btn:SetScript("OnClick", function(self, mouseButton)
					local deal = row._deal
					if deal and type(opts.onActionClick) == "function" then
						opts.onActionClick(deal, mouseButton, row, self)
					end
				end)
				btn:HookScript("OnEnter", function(self)
					if row._deal and type(opts.onActionTooltip) == "function" then
						opts.onActionTooltip(self, row._deal)
					end
				end)
				btn:HookScript("OnLeave", function()
					if _G.GameTooltip then _G.GameTooltip:Hide() end
				end)
				cell.btn = btn
				row.actionBtn = btn
				row.cells[idx] = cell
			else
				local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				fs:SetJustifyH(col.align or "LEFT")
				if fs.SetWordWrap then fs:SetWordWrap(false) end
				if fs.SetMaxLines then fs:SetMaxLines(1) end
				applyFont(fs, 11, col.bold and "semibold" or "regular")
				row.cells[idx] = fs
			end
		end

		row:SetScript("OnClick", function(self, mouseButton)
			local deal = self._deal
			if not deal then return end
			if shiftDown() then
				local _, link = getDealItemVisual(deal)
				if link then
					if type(_G.ChatEdit_InsertLink) == "function" then
						pcall(_G.ChatEdit_InsertLink, link)
						return
					end
				end
			end
			if type(opts.onRowClick) == "function" then
				opts.onRowClick(deal, mouseButton, self)
			end
		end)
		row:SetScript("OnEnter", function(self)
			if self._deal and type(opts.onRowTooltip) == "function" then
				opts.onRowTooltip(self, self._deal)
			end
		end)
		row:SetScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)

		row:Hide()
		tbl.rows[i] = row
		layoutRow(row, i)
		paintRowChrome(row, getPal())
		return row
	end

	function tbl:Layout(force)
		local bodyW = (body.GetWidth and body:GetWidth()) or 0
		if bodyW < 200 then
			local cw = (container.GetWidth and container:GetWidth()) or 0
			bodyW = max(560, cw - SCROLLBAR_WIDTH - 14)
		end
		local bodyH = (body.GetHeight and body:GetHeight()) or 0
		if bodyH < ROW_HEIGHT then
			bodyH = ROW_POOL_SIZE * ROW_HEIGHT
		end
		local theme = ns.Theme
		local curRev = (theme and theme.GetCurrencyRevision and theme.GetCurrencyRevision()) or 0
		if (not force) and self._lastLayoutW == bodyW and self._lastLayoutH == bodyH and self._lastCurRev == curRev then
			self:UpdateScrollBounds()
			return
		end
		self._lastLayoutW = bodyW
		self._lastLayoutH = bodyH
		self._lastCurRev = curRev

		local vis = clamp(floor(bodyH / ROW_HEIGHT), 1, ROW_POOL_SIZE)
		self.visibleCount = vis

		local getCurW = theme and theme.GetCurrencyColumnWidth
		local hasCurW = type(getCurW) == "function"
		local baseW, needs, needTotal, baseFixedTotal = {}, {}, 0, 0
		for idx, col in ipairs(self.columns) do
			if not col.flex then
				local bw = col.width or 76
				local pw = col.prefWidth or 0
				if col.money and hasCurW then
					local cw = getCurW(col.currencySection or "table_sniper", col.moneySigned)
					if cw > pw then pw = cw end
				end
				local need = max(0, pw - bw)
				baseW[idx] = bw
				needs[idx] = need
				needTotal = needTotal + need
				baseFixedTotal = baseFixedTotal + bw
			end
		end

		local prefFlex = 140
		local minFlexForCur = 90
		local availExtra = max(0, bodyW - prefFlex - baseFixedTotal)
		-- When currency columns need more space than spare room above prefFlex,
		-- reclaim slack from non-money fixed columns (down to minWidth) and flex (down to minFlexForCur).
		if needTotal > availExtra then
			local deficit = needTotal - availExtra
			local nmSlack, nmSlacks = 0, {}
			for idx, col in ipairs(self.columns) do
				if not col.flex and not col.money then
					local floorW = col.minWidth or (col.kind == "action" and 72 or 48)
					local sl = max(0, (baseW[idx] or 0) - floorW)
					nmSlacks[idx] = sl
					nmSlack = nmSlack + sl
				end
			end
			if nmSlack > 0 then
				local borrow = min(deficit, nmSlack)
				local usedB, cumB = 0, 0
				baseFixedTotal = 0
				for idx, col in ipairs(self.columns) do
					if not col.flex then
						local sl = nmSlacks[idx] or 0
						if sl > 0 then
							cumB = cumB + sl
							local share = floor(borrow * cumB / nmSlack)
							local cut = share - usedB
							usedB = share
							baseW[idx] = baseW[idx] - cut
						end
						baseFixedTotal = baseFixedTotal + baseW[idx]
					end
				end
				availExtra = max(0, bodyW - prefFlex - baseFixedTotal)
			end
			if needTotal > availExtra then
				availExtra = max(availExtra, max(0, bodyW - minFlexForCur - baseFixedTotal))
			end
		end

		local pool1 = (needTotal > 0 and availExtra > 0) and min(availExtra, needTotal) or 0
		local fixedTotal, used1, cumNeed = 0, 0, 0
		local colWidths = {}
		for idx, col in ipairs(self.columns) do
			if not col.flex then
				cumNeed = cumNeed + (needs[idx] or 0)
				local share1 = needTotal > 0 and floor(pool1 * cumNeed / needTotal) or 0
				local w = baseW[idx] + share1 - used1
				used1 = share1
				colWidths[idx] = w
				fixedTotal = fixedTotal + w
			end
		end

		local flexW = bodyW - fixedTotal
		local minFlex = (needTotal > 0) and minFlexForCur or 104
		if flexW < minFlex then
			local excess = minFlex - flexW
			local totalSlack, slacks = 0, {}
			for idx, col in ipairs(self.columns) do
				if not col.flex and col.kind ~= "action" then
					local floorW = col.money and 64 or (col.minWidth or 44)
					local sl = max(0, (colWidths[idx] or 0) - floorW)
					slacks[idx] = sl
					totalSlack = totalSlack + sl
				end
			end
			if totalSlack > 0 then
				local trimPool = min(excess, totalSlack)
				local usedTrim, cumSlack = 0, 0
				fixedTotal = 0
				for idx, col in ipairs(self.columns) do
					if not col.flex then
						local sl = slacks[idx] or 0
						if sl > 0 then
							cumSlack = cumSlack + sl
							local share = floor(trimPool * cumSlack / totalSlack)
							local cut = share - usedTrim
							usedTrim = share
							colWidths[idx] = colWidths[idx] - cut
						end
						fixedTotal = fixedTotal + colWidths[idx]
					end
				end
				flexW = bodyW - fixedTotal
			end

			local hardMinFlex = 64
			if flexW < hardMinFlex then
				local needCut = hardMinFlex - flexW
				local hardSlack, hSlacks = 0, {}
				for idx, col in ipairs(self.columns) do
					if not col.flex then
						local hardW = (col.kind == "action") and 58 or 34
						local sl = max(0, (colWidths[idx] or 0) - hardW)
						hSlacks[idx] = sl
						hardSlack = hardSlack + sl
					end
				end
				if hardSlack > 0 then
					local trimPool = min(needCut, hardSlack)
					local usedTrim, cumSlack = 0, 0
					fixedTotal = 0
					for idx, col in ipairs(self.columns) do
						if not col.flex then
							local sl = hSlacks[idx] or 0
							if sl > 0 then
								cumSlack = cumSlack + sl
								local share = floor(trimPool * cumSlack / hardSlack)
								local cut = share - usedTrim
								usedTrim = share
								colWidths[idx] = colWidths[idx] - cut
							end
							fixedTotal = fixedTotal + colWidths[idx]
						end
					end
					flexW = bodyW - fixedTotal
				end
			end
			if flexW < 40 then flexW = max(24, bodyW - fixedTotal) end
		end

		local x = 0
		for idx, col in ipairs(self.columns) do
			local w = col.flex and flexW or colWidths[idx]
			self.colX[idx] = x
			self.colW[idx] = w
			local hb = self.headers[idx]
			hb:ClearAllPoints()
			hb:SetPoint("TOPLEFT", header, "TOPLEFT", x + 4, 0)
			hb:SetWidth(w)
			x = x + w
		end

		for i = 1, #self.rows do
			layoutRow(self.rows[i], i)
		end

		self:UpdateScrollBounds()
	end

	function tbl:UpdateScrollBounds()
		local total = #self.data
		local maxOffset = max(0, total - self.visibleCount)
		self.scrollOffset = clamp(self.scrollOffset, 0, maxOffset)
		self._settingSlider = true
		if scrollBar.SetMinMaxValues and self._lastMaxOffset ~= maxOffset then
			self._lastMaxOffset = maxOffset
			scrollBar:SetMinMaxValues(0, maxOffset)
		end
		if scrollBar.SetValue and self._lastSliderVal ~= self.scrollOffset then
			self._lastSliderVal = self.scrollOffset
			scrollBar:SetValue(self.scrollOffset)
		end
		self._settingSlider = false
		local wantShow = maxOffset > 0
		if self._lastBarShown ~= wantShow then
			self._lastBarShown = wantShow
			if wantShow then
				scrollBar:Show()
			else
				scrollBar:Hide()
			end
		end
	end

	function tbl:ResetScroll()
		self.scrollOffset = 0
		self:UpdateScrollBounds()
	end

	function tbl:PaintHeaders(sortState)
		local pal = getPal()
		for _, hb in ipairs(self.headers) do
			local col = hb.col
			local text = col.label
			if sortState and sortState.col == col.key then
				text = text .. (sortState.asc and " ^" or " v")
				setFsColor(hb.fs, pal.text)
			else
				setFsColor(hb.fs, pal.textSecondary)
			end
			state._h.setText(hb.fs, text)
		end
	end

	function tbl:PaintChrome()
		local pal = getPal()
		paintSurfaceCard(self.cardEntry, pal)
		local style = getTableStyle()
		local custom = isCustomSkin() and (style == "t5_ruled" or style == "t5_well" or style == "t3_strips")
		local T2 = getTheme()
		if custom and T2 and T2.GetSkinAsset and T2.GetSkin then
			local assetName = (style == "t3_strips") and "panel_hdr" or "header_bg"
			headerBg:SetTexture(T2.GetSkinAsset(T2.GetSkin(), assetName))
			headerBg:SetVertexColor(1, 1, 1, 0.94)
			headerBg:Show()
		else
			headerBg:Hide()
		end
		for _, hb in ipairs(self.headers) do
			if hb and hb.fs then hb.fs._uiLastR = nil end
		end
		for i = 1, #self.rows do
			paintRowChrome(self.rows[i], pal)
		end
	end

	function tbl:RenderRows(fromSlider)
		if not fromSlider and scrollBar.SetValue and self._lastSliderVal ~= self.scrollOffset then
			self._settingSlider = true
			self._lastSliderVal = self.scrollOffset
			scrollBar:SetValue(self.scrollOffset)
			self._settingSlider = false
		end

		local pal = getPal()
		local ps = getActivePurchaseState()
		local cfg = getConfig()
		local startIdx = self.scrollOffset
		local vis = self.visibleCount
		local data = self.data
		local maxLoop = max(#self.rows, min(ROW_POOL_SIZE, vis))
		for i = 1, maxLoop do
			local dataIdx = startIdx + i
			local deal = (i <= vis) and data[dataIdx] or nil
			if deal then
				local row = ensureRow(i)
				local dealKey = getDealKey(deal)
				if row._boundDealKey ~= dealKey then
					resetRowButton(row)
					row._boundDealKey = dealKey
				end
				row._deal = deal
				row._dataIndex = dataIdx
				local isSelected = type(opts.isSelected) == "function" and opts.isSelected(deal) or false
				local wasSelected = (row._wasSelected == true)
				row._wasSelected = isSelected
				local bgMode = isSelected and "sel" or (((dataIdx % 2) == 0) and "even" or "odd")
				if isSelected then
					if row._bgMode ~= "sel" or row._bgPalMode ~= pal.mode then
						local ac = pal.accentBlue
						row.bg:SetColorTexture(ac[1], ac[2], ac[3], pal.mode == "light" and 0.12 or 0.16)
						row._bgMode = "sel"
						row._bgPalMode = pal.mode
					end
					if not wasSelected and state._micro and state._micro.fadeAlpha then
						if row.selBar.SetAlpha then row.selBar:SetAlpha(0) end
						row.selBar:Show()
						state._micro.fadeAlpha(row.selBar, 1, 0.095, false)
						if row.bg.SetAlpha then
							row.bg:SetAlpha(0.35)
							state._micro.fadeAlpha(row.bg, 1, 0.095, false)
						end
					elseif not wasSelected then
						if state._micro and state._micro.stopFade then
							state._micro.stopFade(row.selBar)
							state._micro.stopFade(row.bg)
						end
						if row.selBar.SetAlpha then row.selBar:SetAlpha(1) end
						if row.bg.SetAlpha then row.bg:SetAlpha(1) end
						row.selBar:Show()
					end
				elseif row._bgMode ~= bgMode or row._bgPalMode ~= pal.mode or wasSelected then
					if state._micro and state._micro.stopFade then
						state._micro.stopFade(row.bg)
						state._micro.stopFade(row.selBar)
					end
					if row.bg.SetAlpha then row.bg:SetAlpha(1) end
					if bgMode == "even" then
						if pal.mode == "light" then
							row.bg:SetColorTexture(0, 0, 0, 0.025)
						else
							row.bg:SetColorTexture(1, 1, 1, 0.025)
						end
					else
						row.bg:SetColorTexture(0, 0, 0, 0)
					end
					row.selBar:Hide()
					row._bgMode = bgMode
					row._bgPalMode = pal.mode
				end
				if type(opts.bindRow) == "function" then
					opts.bindRow(row, deal, pal, ps, cfg)
				end
				if not row._uiShown then
					row._uiShown = true
					row:Show()
				end
			else
				local row = self.rows[i]
				if row and (row._uiShown or row._deal ~= nil or row._boundDealKey ~= nil) then
					resetRowButton(row)
					row._deal = nil
					row._boundDealKey = nil
					row._wasSelected = false
					row._uiShown = false
					row:Hide()
				end
			end
		end
	end

	function tbl:Render(rowsData, sortState, emptyMsg)
		self.data = rowsData or {}
		self:PaintHeaders(sortState)
		self:UpdateScrollBounds()

		local total = #self.data
		if total == 0 then
			for i = 1, #self.rows do
				local row = self.rows[i]
				resetRowButton(row)
				row._deal = nil
				row._boundDealKey = nil
				row._wasSelected = false
				row._uiShown = false
				if state._micro and state._micro.stopFade then
					state._micro.stopFade(row.selBar)
					state._micro.stopFade(row.bg)
				end
				row:Hide()
			end
			state._h.setText(emptyFs, emptyMsg or "No deals found.")
			emptyFs:Show()
			return
		end
		emptyFs:Hide()
		self:RenderRows(true)
	end

	-- Scroll events (ZERO OnUpdate!)
	scrollBar:SetScript("OnValueChanged", function(_, value)
		if tbl._settingSlider then return end
		local nextOff = floor(safeNum(value, 0) + 0.5)
		if nextOff ~= tbl.scrollOffset then
			tbl.scrollOffset = nextOff
			tbl._lastSliderVal = nextOff
			if type(opts.onScroll) == "function" then
				opts.onScroll(true)
			else
				tbl:RenderRows(true)
			end
		end
	end)
	local function onTableWheel(_, delta)
		local total = #tbl.data
		local maxOffset = max(0, total - tbl.visibleCount)
		if maxOffset <= 0 then return end
		local step = (delta > 0) and -3 or 3
		local nextOff = clamp(tbl.scrollOffset + step, 0, maxOffset)
		if nextOff ~= tbl.scrollOffset then
			tbl.scrollOffset = nextOff
			if type(opts.onScroll) == "function" then
				opts.onScroll(false)
			else
				tbl:RenderRows(false)
			end
		end
	end
	body:SetScript("OnMouseWheel", onTableWheel)
	if scrollBar.EnableMouseWheel then scrollBar:EnableMouseWheel(true) end
	scrollBar:SetScript("OnMouseWheel", onTableWheel)
	if container.HookScript then
		container:HookScript("OnSizeChanged", function()
			if state.built and UI.IsShown() then
				tbl:Layout()
				if #tbl.data > 0 then
					tbl:RenderRows(true)
				elseif type(opts.onScroll) == "function" then
					opts.onScroll(true)
				end
			end
		end)
	end

	state.tables[#state.tables + 1] = tbl
	return tbl
end

---------------------------------------------------------------------------------------------------
-- Sorting & Filtering
---------------------------------------------------------------------------------------------------

local function dealSortName(deal)
	if type(deal) ~= "table" then return "" end
	local sn = deal._uiSortName
	if sn ~= nil then return sn end
	local n = getDealItemVisual(deal)
	sn = n:lower()
	deal._uiSortName = sn
	return sn
end

local function sortDeals(list, sortState, getValFn, ctx)
	local n = #list
	if n <= 1 then return list end
	local col = sortState.col
	local isNameCol = (col == "name")
	local hasString = false
	for i = 1, n do
		local d = list[i]
		local v = getValFn(d, col, ctx)
		if (not isNameCol) and type(v) == "string" then
			v = v:lower()
			hasString = true
		end
		d._uiSortKey = v
		d._uiSortName = dealSortName(d)
		d._uiSortDealKey = getDealKey(d)
	end
	if hasString then
		for i = 1, n do
			local d = list[i]
			local v = d._uiSortKey
			if v ~= nil and type(v) ~= "string" then
				d._uiSortKey = tostring(v):lower()
			end
		end
	end
	table.sort(list, sortState.asc and uiCache.sortAscCmp or uiCache.sortDescCmp)
	return list
end

local function gapSortValue(deal, col, ctx)
	if col == "name" then
		return dealSortName(deal)
	elseif col == "buyQty" then return getGapBuyQty(deal)
	elseif col == "avgBuyPrice" then return getGapAvgBuy(deal)
	elseif col == "nextTierPrice" then return getGapNextTier(deal)
	elseif col == "gapPct" then return getGapPct(deal)
	elseif col == "netProfit" then return getGapNetProfit(deal)
	elseif col == "estHoursToSell" then return getGapEstHours(deal)
	elseif col == "actionState" then return resolveDealStep(deal, ctx and ctx.ps or nil)
	end
	return getGapNetProfit(deal)
end

local function vendorSortValue(deal, col, ctx)
	if col == "name" then
		return dealSortName(deal)
	elseif col == "ahPrice" then return getVendorAhPrice(deal)
	elseif col == "vendorSell" then return getVendorSell(deal)
	elseif col == "profitPerUnit" then return getVendorProfitUnit(deal)
	elseif col == "source" then return safeStr(deal.source, "Snapshot")
	elseif col == "status" then
		local _, _, _, statusLbl = vendorActionPresentation(deal, ctx and ctx.ps or nil)
		return statusLbl
	elseif col == "actionState" then
		local lbl = vendorActionPresentation(deal, ctx and ctx.ps or nil)
		return lbl
	end
	return getVendorProfitUnit(deal)
end

local function deSortValue(deal, col, ctx)
	local useAS, applyAHCut, ps
	if ctx then
		useAS = ctx.useAS
		applyAHCut = ctx.applyAHCut
		ps = ctx.ps
	else
		local cfg = getConfig()
		useAS = (cfg.deUseArcaneSalvager == true)
		applyAHCut = (cfg.deApplyAHCut ~= false)
		ps = getActivePurchaseState()
	end
	if col == "name" then
		return dealSortName(deal)
	elseif col == "qty" then return getDEProfitableQty(deal)
	elseif col == "ahPrice" then return getDEAhPrice(deal)
	elseif col == "deValue" then return getDEDisplayValue(deal, useAS)
	elseif col == "profitPerUnit" then return getDEProfitUnit(deal, useAS, applyAHCut)
	elseif col == "totalProfit" then return getDETotalProfit(deal, useAS, applyAHCut)
	elseif col == "yieldSummary" then return getDEYieldText(deal)
	elseif col == "source" then return safeStr(deal.source, "Snapshot")
	elseif col == "status" then
		local _, _, _, statusLbl = vendorActionPresentation(deal, ps)
		return statusLbl
	elseif col == "actionState" then
		local lbl = vendorActionPresentation(deal, ps)
		return lbl
	end
	return getDEProfitUnit(deal, useAS, applyAHCut)
end

local function collectGapDeals()
	local SE = getSE()
	local raw = {}
	if SE and type(SE.GetGapDeals) == "function" then
		local ok, res = pcall(SE.GetGapDeals)
		if ok and type(res) == "table" then raw = res end
	end
	local cfg = getConfig()
	local scope = normalizeGapScope(cfg.gapScope)
	local minGap = safeNum(cfg.minGapPct, 0)
	local minRoi = safeNum(cfg.minRoiPct, 0)
	local minProfit = safeNum(cfg.minProfitCopper, 0)
	local maxSpend = safeNum(cfg.maxSpendCopper, 0)
	local maxShare = safeNum(cfg.maxBuyShareDailyPct, 0)
	local minQty = safeNum(cfg.minQty, 0)
	local minSales = safeNum(cfg.minDailySales, 0)

	local ps = getActivePurchaseState()
	state.gapRows = state.gapRows or {}
	local out = uiCache.wipeArray(state.gapRows)
	for _, d in ipairs(raw) do
		if type(d) == "table" then
			local isItem = (d.kind == "item")
			local pass = true
			if scope == "commodities" and isItem then pass = false end
			if scope == "items" and not isItem then pass = false end

			local boughtListings = safeNum(d.boughtListings, 0)
			local step = resolveDealStep(d, ps)
			local preserveInProgress = (boughtListings > 0) or (step ~= "ready")

			if pass and not preserveInProgress then
				local qty = getGapBuyQty(d)
				local totalCost = safeNum(d.totalCost, qty * getGapAvgBuy(d))
				local netProfit = getGapNetProfit(d)
				local gapPct = getGapPct(d)
				local roiPct = getGapRoiPct(d)
				local dailySold = getGapDailySold(d)
				if not isItem and minQty > 0 and qty < minQty then pass = false end
				if minGap > 0 and gapPct < minGap then pass = false end
				if minRoi > 0 and roiPct < minRoi then pass = false end
				if minProfit > 0 and netProfit < minProfit then pass = false end
				if maxSpend > 0 and totalCost > maxSpend then pass = false end
				if minSales > 0 and dailySold < minSales then pass = false end
				if maxShare > 0 and dailySold > 0 then
					local shareCap = isItem
						and max(1, floor(dailySold * (maxShare / 100) + 0.5))
						or floor(dailySold * (maxShare / 100))
					if qty > shareCap then pass = false end
				end
			end
			if pass then
				out[#out + 1] = d
			end
		end
	end
	local ctx = uiCache.sortCtx
	ctx.ps = ps
	return sortDeals(out, state.gapSort, gapSortValue, ctx)
end

local function isInProgressDealStep(step)
	return step == "checking"
		or step == "quoting"
		or step == "awaiting_confirm"
		or step == "confirming"
		or step == "buying"
end

local function formatGoldInput(copper)
	local g = safeNum(copper, 0) / 10000
	if g == floor(g) then
		return tostring(floor(g))
	end
	return format("%.4f", g):gsub("0+$", ""):gsub("%.$", "")
end

local function collectVendorDeals()
	local SE = getSE()
	local raw = {}
	if SE and type(SE.GetVendorDeals) == "function" then
		local ok, res = pcall(SE.GetVendorDeals)
		if ok and type(res) == "table" then raw = res end
	end
	local cfg = getConfig()
	local minProfit = safeNum(cfg.vendorMinProfitCopper, 0)
	local includeComm = cfg.vendorIncludeCommodities ~= false
	local ps = getActivePurchaseState()

	state.vendorRows = state.vendorRows or {}
	local out = uiCache.wipeArray(state.vendorRows)
	for _, d in ipairs(raw) do
		if type(d) == "table" then
			local step = resolveDealStep(d, ps)
			local preserveInProgress = isInProgressDealStep(step)
			local pUnit = getVendorProfitUnit(d)
			local pass = (pUnit >= minProfit)
			if not includeComm and (d.isCommodity == true or d.kind == "commodity") then
				pass = false
			end
			if pass or preserveInProgress then
				out[#out + 1] = d
			end
		end
	end
	local ctx = uiCache.sortCtx
	ctx.ps = ps
	return sortDeals(out, state.vendorSort, vendorSortValue, ctx)
end

local function collectDEDeals()
	local SE = getSE()
	local raw = {}
	if SE and type(SE.GetDEDeals) == "function" then
		local ok, res = pcall(SE.GetDEDeals)
		if ok and type(res) == "table" then raw = res end
	end
	local cfg = getConfig()
	local minProfit = safeNum(cfg.deMinProfitCopper, 0)
	local useAS = (cfg.deUseArcaneSalvager == true)
	local applyAHCut = (cfg.deApplyAHCut ~= false)
	local qualFilter = normalizeDEQuality(cfg.deQualityFilter)
	local ps = getActivePurchaseState()

	state.deRows = state.deRows or {}
	local out = uiCache.wipeArray(state.deRows)
	for _, d in ipairs(raw) do
		if type(d) == "table" then
			local step = resolveDealStep(d, ps)
			local preserveInProgress = isInProgressDealStep(step)
			local pUnit = getDEProfitUnit(d, useAS, applyAHCut)
			local pass = (pUnit >= minProfit)
			local q = safeNum(d.quality)
			if qualFilter == "green" and q ~= 2 then pass = false end
			if qualFilter == "blue" and q ~= 3 then pass = false end
			if qualFilter == "epic" and q ~= 4 then pass = false end
			if pass or preserveInProgress then
				out[#out + 1] = d
			end
		end
	end
	local ctx = uiCache.sortCtx
	ctx.useAS = useAS
	ctx.applyAHCut = applyAHCut
	ctx.ps = ps
	return sortDeals(out, state.deSort, deSortValue, ctx)
end

---------------------------------------------------------------------------------------------------
-- Expandable Bottom Price Ladder Panel (Gap Sniper)
---------------------------------------------------------------------------------------------------

local function openSniperDeepAnalysis(deal)
	if not deal then return false end
	local openFn = ns.app and ns.app.openDeepAnalysis
	if type(openFn) ~= "function" then return false end
	local itemID = safeNum(deal.itemID, 0)
	if itemID <= 0 then return false end
	local name, _, _, icon = getDealItemVisual(deal)
	local tab = (ns.app and ns.app.activeTab) or "sniper"
	local ok, res = pcall(openFn, {
		kind = "item",
		itemID = floor(itemID),
		name = name,
		icon = icon,
	}, { tab = tab, wasQuickLookOpen = false })
	return ok and res ~= false
end

local function buildLadderPanel(parent, onClose)
	local frame, cardEntry = createSurfaceCard(parent, "glass_r10", "cardAltBg")
	frame:SetHeight(LADDER_PANEL_HEIGHT)
	frame:Hide()

	-- Top header line
	local icon = frame:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -8)
	if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

	local titleFs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	titleFs:SetPoint("LEFT", icon, "RIGHT", 7, 0)
	titleFs:SetJustifyH("LEFT")
	if titleFs.SetWordWrap then titleFs:SetWordWrap(false) end
	applyFont(titleFs, 12, "semibold")
	registerThemedFs(titleFs, "text")

	local closeBtn = createButton(frame, "", 20, 20, {
		icon = "close",
		iconSize = 10,
		variant = "ghost",
		pill = true,
	})
	closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -7)
	closeBtn:SetScript("OnClick", function()
		if type(onClose) == "function" then onClose() end
	end)

	local deepAnalysisBtn = createButton(frame, "Deep Analysis >", 104, 20, {
		variant = "secondary",
		fontSize = 10,
		weight = "semibold",
		pill = true,
	})
	deepAnalysisBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
	deepAnalysisBtn:SetScript("OnClick", function()
		if state.selectedGapDeal then
			openSniperDeepAnalysis(state.selectedGapDeal)
		end
	end)

	local subtitleFs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	subtitleFs:SetPoint("LEFT", titleFs, "RIGHT", 8, 0)
	subtitleFs:SetPoint("RIGHT", deepAnalysisBtn, "LEFT", -8, 0)
	subtitleFs:SetJustifyH("LEFT")
	if subtitleFs.SetWordWrap then subtitleFs:SetWordWrap(false) end
	if subtitleFs.SetMaxLines then subtitleFs:SetMaxLines(1) end
	applyFont(subtitleFs, 11, "regular")
	registerThemedFs(subtitleFs, "textSecondary")

	-- Economics breakdown line
	local econFs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	econFs:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -29)
	econFs:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -29)
	econFs:SetJustifyH("LEFT")
	if econFs.SetWordWrap then econFs:SetWordWrap(false) end
	if econFs.SetMaxLines then econFs:SetMaxLines(1) end
	applyFont(econFs, 11, "regular")
	registerThemedFs(econFs, "textSecondary")

	local sep = createSeparator(frame)
	sep:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -45)
	sep:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -45)

	-- Fixed reusable ladder tier rows (zero dynamic creation!)
	local tierRows = {}
	for i = 1, LADDER_ROW_COUNT do
		local r = CreateFrame("Frame", nil, frame)
		r:SetHeight(LADDER_ROW_HEIGHT)
		r:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -(49 + (i - 1) * (LADDER_ROW_HEIGHT + 1)))
		r:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -(49 + (i - 1) * (LADDER_ROW_HEIGHT + 1)))

		local rowBg = r:CreateTexture(nil, "BACKGROUND", nil, 0)
		rowBg:SetAllPoints(r)
		r.bg = rowBg

		local tagFs = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		tagFs:SetPoint("LEFT", r, "LEFT", 4, 0)
		tagFs:SetWidth(48)
		tagFs:SetJustifyH("LEFT")
		if tagFs.SetWordWrap then tagFs:SetWordWrap(false) end
		if tagFs.SetMaxLines then tagFs:SetMaxLines(1) end
		applyFont(tagFs, 10, "semibold")
		r.tagFs = tagFs

		local priceFs = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		priceFs:SetPoint("LEFT", tagFs, "RIGHT", 4, 0)
		priceFs:SetWidth(106)
		priceFs:SetJustifyH("RIGHT")
		if priceFs.SetWordWrap then priceFs:SetWordWrap(false) end
		if priceFs.SetMaxLines then priceFs:SetMaxLines(1) end
		applyFont(priceFs, 11, "regular")
		r.priceFs = priceFs

		local qtyFs = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		qtyFs:SetPoint("LEFT", priceFs, "RIGHT", 8, 0)
		qtyFs:SetWidth(106)
		qtyFs:SetJustifyH("LEFT")
		if qtyFs.SetWordWrap then qtyFs:SetWordWrap(false) end
		if qtyFs.SetMaxLines then qtyFs:SetMaxLines(1) end
		applyFont(qtyFs, 11, "regular")
		r.qtyFs = qtyFs

		local noteFs = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		noteFs:SetPoint("RIGHT", r, "RIGHT", -4, 0)
		noteFs:SetWidth(88)
		noteFs:SetJustifyH("RIGHT")
		if noteFs.SetWordWrap then noteFs:SetWordWrap(false) end
		if noteFs.SetMaxLines then noteFs:SetMaxLines(1) end
		applyFont(noteFs, 10, "regular")
		r.noteFs = noteFs

		local barTrack = r:CreateTexture(nil, "BACKGROUND", nil, 1)
		barTrack:SetPoint("LEFT", qtyFs, "RIGHT", 8, 0)
		barTrack:SetPoint("RIGHT", noteFs, "LEFT", -8, 0)
		barTrack:SetHeight(6)
		r.barTrack = barTrack

		local barFill = r:CreateTexture(nil, "ARTWORK", nil, 1)
		barFill:SetPoint("LEFT", barTrack, "LEFT", 0, 0)
		barFill:SetHeight(6)
		barFill:SetWidth(4)
		r.barFill = barFill

		r:Hide()
		tierRows[i] = r
	end

	local function computeTrackW(priceW)
		local barW = tierRows[1] and tierRows[1].barTrack and tierRows[1].barTrack.GetWidth
			and safeNum(tierRows[1].barTrack:GetWidth(), 0) or 0
		if barW > 20 then
			return barW
		end
		local fw = (frame.GetWidth and safeNum(frame:GetWidth(), 0)) or 0
		if fw <= 0 then
			fw = (parent and parent.GetWidth and safeNum(parent:GetWidth(), 0)) or 0
		end
		if fw <= 0 then
			fw = 680
		end
		return max(60, fw - ((priceW or 94) + 298))
	end

	local ladder = {
		frame = frame,
		cardEntry = cardEntry,
		icon = icon,
		titleFs = titleFs,
		subtitleFs = subtitleFs,
		econFs = econFs,
		tierRows = tierRows,
		_lastPriceW = 94,
	}

	function ladder:Layout()
		if not shown(frame) then return end
		local trackW = computeTrackW(ladder._lastPriceW or 94)
		ladder._lastTrackW = trackW
		for i = 1, LADDER_ROW_COUNT do
			local r = tierRows[i]
			if r and shown(r) and r.barFill and r._barFrac then
				r.barFill:SetWidth(max(4, floor(trackW * r._barFrac + 0.5)))
			end
		end
	end

	frame:SetScript("OnSizeChanged", function()
		if ladder.Layout then
			ladder:Layout()
		end
	end)

	function ladder:Render(deal)
		if type(deal) ~= "table" then
			frame:Hide()
			return
		end
		frame:Show()
		local pal = getPal()
		local T = getTheme()
		local name, _, quality, ic = getDealItemVisual(deal)
		icon:SetTexture(ic or (T and T.ASSETS and T.ASSETS.icon_coins) or "Interface\\Icons\\INV_Misc_QuestionMark")
		titleFs:SetText(name)
		setFsColor(titleFs, qualityColorForDeal(quality, pal))

		local buyQty = getGapBuyQty(deal)
		local avgBuy = getGapAvgBuy(deal)
		local totalCost = safeNum(deal.totalCost, buyQty * avgBuy)
		local nextTier = getGapNextTier(deal)
		local relist = getGapRelistPrice(deal)
		local ahCut = safeNum(deal.ahCut, 0)
		local SE = getSE()
		local cutRate = safeNum(deal.ahCutRate) or (SE and SE.GetDynamicAuctionCut and SE.GetDynamicAuctionCut()) or 0.05
		local deposit = safeNum(deal.deposit, 0)
		local depHours = safeNum(deal.depositHours, 8)
		local netProfit = getGapNetProfit(deal)
		local roiPct = getGapRoiPct(deal)
		local estHrs = getGapEstHours(deal)
		local dailySold = getGapDailySold(deal)

		local isItemDeal = (deal.kind == "item")
		if isItemDeal then
			local totalLots = max(1, getGapListingCount(deal))
			local rem = getRemainingItemListings(deal)
			local bought = safeNum(deal.boughtListings, 0)
			local lotText
			if deal.needsLiveScan == true or type(deal.buyQueue) ~= "table" then
				lotText = format("%d %s, needs Check", totalLots, totalLots == 1 and "lot" or "lots")
			elseif bought > 0 or rem ~= totalLots then
				lotText = format("%d/%d lots left", rem, totalLots)
			else
				lotText = format("%d %s", totalLots, totalLots == 1 and "lot" or "lots")
			end
			subtitleFs:SetText(format("Price Ladder | Equipment (%sx, %s @ avg %s -> Total %s)", formatInt(buyQty), lotText, formatMoney(avgBuy), formatMoney(totalCost)))
		else
			subtitleFs:SetText(format("Price Ladder | Commodity (Buy %s @ avg %s -> Total %s)", formatInt(buyQty), formatMoney(avgBuy), formatMoney(totalCost)))
		end

		local capNote = ""
		if nextTier > 0 and relist > 0 and relist < (nextTier - 1) then
			capNote = " [Ref Cap]"
		end
		if state._h and type(state._h.resolveSniperBadges) == "function" then
			local actD, riskD, moatD = state._h.resolveSniperBadges(deal, "gap")
			if riskD and riskD.bracket then
				capNote = capNote .. " " .. riskD.bracket
			elseif actD and actD.key == "ACT_BUY_MAT" and actD.bracket then
				capNote = capNote .. " " .. actD.bracket
			end
			if moatD and moatD.bracket then
				capNote = capNote .. " " .. moatD.bracket
			end
		end
		econFs:SetText(format(
			"Relist: %s%s  |  AH Cut (%d%%): -%s  |  Deposit Risk (%dh): %s  |  Net: %s (%s ROI)  |  Est. Sell: %s (%.1f/d)",
			formatMoney(relist),
			capNote,
			floor(cutRate * 100 + 0.5),
			formatMoney(ahCut),
			depHours,
			formatMoney(deposit),
			formatMoney(netProfit, true),
			formatPercent(roiPct),
			formatHours(estHrs),
			dailySold
		))

		-- Build tier display list (from deal.ladder or synthesized fallback from avgBuy/nextTier)
		local tiers = type(deal.ladder) == "table" and deal.ladder or nil
		if not tiers or #tiers == 0 then
			tiers = {
				{ unitPrice = avgBuy, quantity = buyQty, cumulativeQty = buyQty, isBuy = true },
				{ unitPrice = nextTier, quantity = safeNum(deal.nextTierQty, 1), isWall = true },
			}
		end

		-- Compute running cumulative quantity across raw tiers and collapse intermediate [BUY] tiers
		-- whenever #tiers > LADDER_ROW_COUNT so [WALL] + 1 post-wall context tier are never dropped.
		local rawCum = {}
		local runCum = 0
		local wallIdx = nil
		for i = 1, #tiers do
			local td = tiers[i]
			local tQty = safeNum(td.quantity or td.qty, 0)
			runCum = safeNum(td.cumulativeQty or td.cumQty) or (runCum + tQty)
			rawCum[i] = runCum
			if not wallIdx and ((td.isWall == true) or (td.wall == true) or (td.role == "wall")) then
				wallIdx = i
			end
		end

		local displayTiers = tiers
		if #tiers > LADDER_ROW_COUNT and wallIdx then
			local hasPostWall = (wallIdx < #tiers)
			local postCount = hasPostWall and 1 or 0
			local preSlots = LADDER_ROW_COUNT - 1 - postCount
			if (wallIdx - 1) > preSlots and preSlots >= 3 then
				local keepHead = preSlots - 2
				local collapsed = {}
				for i = 1, keepHead do
					collapsed[#collapsed + 1] = tiers[i]
				end
				local cStart = keepHead + 1
				local cEnd = wallIdx - 2
				local sumQty, sumCost, sumLots = 0, 0, 0
				for i = cStart, cEnd do
					local td = tiers[i]
					local uP = safeNum(td.unitPrice or td.price, 0)
					local q = safeNum(td.quantity or td.qty, 0)
					local l = safeNum(td.listingCount or td.listings or td.lots, 0)
					sumQty = sumQty + q
					sumCost = sumCost + (uP * q)
					sumLots = sumLots + l
				end
				local avgP = (sumQty > 0) and floor((sumCost / sumQty) + 0.5) or 0
				collapsed[#collapsed + 1] = {
					unitPrice = avgP,
					quantity = sumQty,
					cumulativeQty = rawCum[cEnd] or sumQty,
					listingCount = (sumLots > 0) and sumLots or nil,
					isBuy = true,
					isSummary = true,
					summaryCount = (cEnd - cStart + 1),
				}
				local lastPre = tiers[wallIdx - 1]
				collapsed[#collapsed + 1] = {
					unitPrice = lastPre.unitPrice or lastPre.price,
					quantity = lastPre.quantity or lastPre.qty,
					cumulativeQty = rawCum[wallIdx - 1],
					listingCount = lastPre.listingCount or lastPre.listings or lastPre.lots,
					buyQty = lastPre.buyQty,
					isBuy = lastPre.isBuy,
					buy = lastPre.buy,
					role = lastPre.role,
				}
				local wallTd = tiers[wallIdx]
				collapsed[#collapsed + 1] = {
					unitPrice = wallTd.unitPrice or wallTd.price,
					quantity = wallTd.quantity or wallTd.qty,
					cumulativeQty = rawCum[wallIdx],
					listingCount = wallTd.listingCount or wallTd.listings or wallTd.lots,
					isWall = true,
					role = "wall",
				}
				if hasPostWall then
					local postTd = tiers[wallIdx + 1]
					collapsed[#collapsed + 1] = {
						unitPrice = postTd.unitPrice or postTd.price,
						quantity = postTd.quantity or postTd.qty,
						cumulativeQty = rawCum[wallIdx + 1],
						listingCount = postTd.listingCount or postTd.listings or postTd.lots,
						role = postTd.role,
					}
				end
				displayTiers = collapsed
			end
		end

		local maxQty = 1
		local count = min(#displayTiers, LADDER_ROW_COUNT)
		for i = 1, count do
			local q = safeNum(displayTiers[i].quantity or displayTiers[i].qty, 0)
			if q > maxQty then maxQty = q end
		end

		local priceW = 94
		if T and type(T.GetCurrencyColumnWidth) == "function" then
			priceW = max(94, T.GetCurrencyColumnWidth("table_sniper", false))
		end
		if ladder._lastPriceW ~= priceW then
			ladder._lastPriceW = priceW
			for i = 1, LADDER_ROW_COUNT do
				if tierRows[i] and tierRows[i].priceFs then
					tierRows[i].priceFs:SetWidth(priceW)
				end
			end
		end
		local trackW = computeTrackW(priceW)
		ladder._lastTrackW = trackW
		local cum = 0
		for i = 1, LADDER_ROW_COUNT do
			local r = tierRows[i]
			local td = displayTiers[i]
			if td then
				local unitP = safeNum(td.unitPrice or td.price, 0)
				local tQty = safeNum(td.quantity or td.qty, 0)
				local tLots = safeNum(td.listingCount or td.listings or td.lots)
				local buyPart = safeNum(td.buyQty)
				cum = safeNum(td.cumulativeQty or td.cumQty) or (cum + tQty)
				local isWall = (td.isWall == true) or (td.wall == true) or (td.role == "wall")
				local isBuy = (not isWall) and ((td.isBuy == true) or (td.buy == true) or (td.role == "buy") or (buyPart and buyPart > 0))

				if isBuy then
					local gc = pal.accentGreen
					r.bg:SetColorTexture(gc[1], gc[2], gc[3], pal.mode == "light" and 0.10 or 0.12)
					r.tagFs:SetText("[BUY]")
					setFsColor(r.tagFs, pal.accentGreen)
					r.barFill:SetColorTexture(gc[1], gc[2], gc[3], 0.85)
					if td.isSummary == true and td.summaryCount then
						r.noteFs:SetText(format("+%d tiers", td.summaryCount))
					else
						r.noteFs:SetText(buyPart and buyPart < tQty and format("Take %d/%d", buyPart, tQty) or (isItemDeal and "Buy Lot" or "Sweep"))
					end
					setFsColor(r.noteFs, pal.accentGreen)
				elseif isWall then
					local oc = pal.accentOrange
					r.bg:SetColorTexture(oc[1], oc[2], oc[3], pal.mode == "light" and 0.12 or 0.14)
					r.tagFs:SetText("[WALL]")
					setFsColor(r.tagFs, pal.accentOrange)
					r.barFill:SetColorTexture(oc[1], oc[2], oc[3], 0.85)
					r.noteFs:SetText("Cliff Wall")
					setFsColor(r.noteFs, pal.accentOrange)
				else
					r.bg:SetColorTexture(0, 0, 0, 0)
					r.tagFs:SetText("TIER")
					setFsColor(r.tagFs, pal.textMuted)
					local bc = pal.textMuted
					r.barFill:SetColorTexture(bc[1], bc[2], bc[3], 0.45)
					r.noteFs:SetText("")
				end

				r.priceFs:SetText(formatMoney(unitP))
				setFsColor(r.priceFs, pal.text)
				if isItemDeal and tLots and tLots > 0 then
					local lotN = floor(tLots)
					r.qtyFs:SetText(format("x%s (%d %s)", formatInt(tQty), lotN, lotN == 1 and "lot" or "lots"))
				else
					r.qtyFs:SetText(format("x%s  (cum %s)", formatInt(tQty), formatInt(cum)))
				end
				setFsColor(r.qtyFs, pal.textSecondary)

				local mt = pal.mode == "light" and { 0, 0, 0, 0.08 } or { 1, 1, 1, 0.10 }
				r.barTrack:SetColorTexture(mt[1], mt[2], mt[3], mt[4])
				local frac = clamp(tQty / maxQty, 0.06, 1)
				r._barFrac = frac
				r.barFill:SetWidth(max(4, floor(trackW * frac + 0.5)))

				r:Show()
			else
				r._barFrac = nil
				r:Hide()
			end
		end
	end

	return ladder
end

---------------------------------------------------------------------------------------------------
-- Sub-View 1: Gap Sniper (sniper_gap)
---------------------------------------------------------------------------------------------------

local GAP_COLUMNS = {
	{ key = "name",           label = "Item",       flex = true,  align = "LEFT",   kind = "item",   hint = "Item name. Click row to expand Price Ladder. Shift-click to link in chat." },
	{ key = "buyQty",         label = "Buy Qty",    width = 84,   align = "RIGHT",  hint = "Total units (and lots for equipment) to buy across underpriced tiers." },
	{ key = "avgBuyPrice",    label = "Avg Buy",    width = 86,   align = "RIGHT",  money = true, currencySection = "table_sniper", hint = "Weighted average purchase price per unit." },
	{ key = "nextTierPrice",  label = "Next Tier",  width = 86,   align = "RIGHT",  money = true, currencySection = "table_sniper", hint = "Resale cliff wall unit price above the bought tiers." },
	{ key = "gapPct",         label = "Gap %",      width = 58,   align = "RIGHT",  hint = "Percentage gap between average buy price and relist price." },
	{ key = "netProfit",      label = "Net Profit", width = 94,   align = "RIGHT",  bold = true, money = true, moneySigned = true, currencySection = "table_sniper", hint = "Estimated net profit after dynamic AH cut (5% or 15%); Forever deposit is refunded on sale." },
	{ key = "estHoursToSell", label = "Est. Sell",  width = 64,   align = "RIGHT",  hint = "Estimated hours to sell buyQty based on multi-source daily sales velocity." },
	{ key = "actionState",    label = "Action",     width = 88,   align = "CENTER", kind = "action", sortable = false, hint = "Left-click: Buy -> Confirm (commodities) or Buy (N) PlaceBid (equipment). Right-click: Cancel." },
}

local function layoutGapFilterCard(gv)
	if not (gv and gv.filterCard and gv.filters and gv.filters.scopeBtn and gv.filters.scopeLabel) then return end
	local fc = gv.filterCard
	local w = safeNum(fc.GetWidth and fc:GetWidth(), 0)
	local narrow = (w > 0 and w < 806)
	if gv._narrowFilters == narrow then return end
	gv._narrowFilters = narrow
	local sBtn = gv.filters.scopeBtn
	local sLbl = gv.filters.scopeLabel
	if sBtn.ClearAllPoints then sBtn:ClearAllPoints() end
	if sLbl.ClearAllPoints then sLbl:ClearAllPoints() end
	if narrow then
		fc:SetHeight(88)
		sBtn:SetPoint("TOPLEFT", fc, "TOPLEFT", 122, -61)
		sLbl:SetPoint("RIGHT", sBtn, "LEFT", -6, 0)
	else
		fc:SetHeight(62)
		sBtn:SetPoint("TOPRIGHT", fc, "TOPRIGHT", -12, -7)
		sLbl:SetPoint("RIGHT", sBtn, "LEFT", -6, 0)
	end
	if type(gv.anchorGapTable) == "function" then
		gv.anchorGapTable()
	end
end

do
	local H = state._h
	H.SECTION_GAP = SECTION_GAP
	H.getMergedDefaults = getMergedDefaults
	H.GAP_SCOPE_LABELS = GAP_SCOPE_LABELS
	H.GAP_COLUMNS = GAP_COLUMNS
	H.normalizeGapScope = normalizeGapScope
	H.nextGapScope = nextGapScope
	H.getGapBuyQty = getGapBuyQty
	H.getRemainingItemListings = getRemainingItemListings
	H.getGapListingCount = getGapListingCount
	H.formatGapQty = formatGapQty
	H.getGapAvgBuy = getGapAvgBuy
	H.getGapNextTier = getGapNextTier
	H.getGapRelistPrice = getGapRelistPrice
	H.getGapPct = getGapPct
	H.getGapRoiPct = getGapRoiPct
	H.getGapNetProfit = getGapNetProfit
	H.getGapDailySold = getGapDailySold
	H.getGapEstHours = getGapEstHours
	H.collectGapDeals = collectGapDeals
	H.buildLadderPanel = buildLadderPanel
	H.layoutGapFilterCard = layoutGapFilterCard

	-- Unified ns.BadgeSpec helpers (zero runtime table/closure allocs; graceful fallback when nil)
	function H.resolveSniperBadges(deal, laneKey)
		local BS = ns.BadgeSpec
		if not (BS and type(deal) == "table") then return nil, nil, nil end
		local actDesc = nil
		if deal.actionKey ~= nil then
			actDesc = BS.GetAction(deal.actionKey)
		end
		if not actDesc then
			if deal.belowMatVerified == true or deal.isBelowMat == true or deal.isBelowMatBargain == true then
				actDesc = BS.GetAction("BUY_MAT")
			elseif laneKey == "vendor" then
				actDesc = BS.GetAction("VEND")
			elseif laneKey == "de" then
				actDesc = BS.GetAction("DE")
			else
				actDesc = BS.GetAction("FLIP")
			end
		end
		local riskDesc = nil
		if deal.riskKey ~= nil then
			riskDesc = BS.GetRisk(deal.riskKey)
		elseif deal.riskCode ~= nil then
			riskDesc = BS.GetRisk(deal.riskCode)
		elseif deal.craftRiskCode ~= nil then
			riskDesc = BS.GetRisk(deal.craftRiskCode)
		end
		if not riskDesc then
			if deal.craftFeeder == true or deal.isCraftFeeder == true or deal.craftFeederTrap == true or deal.craftFeederCapped == true then
				riskDesc = BS.GetRisk("FEEDER")
			elseif deal.isLevelingDump == true or deal.isLvlDump == true or deal.levelingDump == true then
				riskDesc = BS.GetRisk("LVL_DUMP")
			elseif deal.isBaitAsk1 == true or deal.baitAsk1 == true then
				riskDesc = BS.GetRisk("BAIT_1")
			elseif deal.deMatWickUp == true or deal.isNextTierWickUp == true or deal.wickUp == true or deal.hasWickUp == true then
				riskDesc = BS.GetRisk("WICK_UP")
			elseif deal.highUndercut == true or (safeNum(deal.rivalSellers, 0) >= 5) then
				riskDesc = BS.GetRisk("HIGH_UC")
			end
		end
		local moatDesc = nil
		if deal.moatTier ~= nil then
			moatDesc = BS.GetMoat(deal.moatTier, deal.moatMask)
		elseif deal.craftMoatTier ~= nil then
			moatDesc = BS.GetMoat(deal.craftMoatTier, deal.moatMask)
		end
		return actDesc, riskDesc, moatDesc
	end

	function H.paintItemBadge(itemCell, deal, laneKey, pal)
		local bfs = itemCell and itemCell.badgeFs
		if not bfs then return end
		local BS = ns.BadgeSpec
		local actDesc, riskDesc = H.resolveSniperBadges(deal, laneKey)
		local pick = riskDesc
		if not pick and actDesc and (actDesc.key == "ACT_BUY_MAT" or (deal and deal.actionKey ~= nil)) then
			pick = actDesc
		end
		if pick and BS then
			local isLight = (type(pal) == "table" and pal.mode == "light")
			local bp = BS.GetPalette(pick.tone, isLight)
			local lbl = pick.bracket or pick.text
			if itemCell._badgeText ~= lbl then
				itemCell._badgeText = lbl
				bfs:SetText(lbl)
			end
			if bp and bp.txt then
				setFsColor(bfs, bp.txt)
			end
			if not itemCell._badgeShown then
				itemCell._badgeShown = true
				bfs:Show()
				if itemCell.fs then
					itemCell.fs:ClearAllPoints()
					itemCell.fs:SetPoint("LEFT", itemCell.icon, "RIGHT", 6, 0)
					itemCell.fs:SetPoint("RIGHT", bfs, "LEFT", -4, 0)
				end
			end
		else
			if itemCell._badgeShown then
				itemCell._badgeShown = false
				itemCell._badgeText = nil
				bfs:Hide()
				if itemCell.fs then
					itemCell.fs:ClearAllPoints()
					itemCell.fs:SetPoint("LEFT", itemCell.icon, "RIGHT", 6, 0)
					itemCell.fs:SetPoint("RIGHT", itemCell, "RIGHT", -4, 0)
				end
			end
		end
	end

	function H.appendSniperBadgeTooltip(deal, laneKey)
		if not (_G.GameTooltip and ns.BadgeSpec) then return end
		local actDesc, riskDesc, moatDesc = H.resolveSniperBadges(deal, laneKey)
		if actDesc and actDesc.tip and actDesc.tip ~= "" then
			local ap = ns.BadgeSpec.GetPalette(actDesc.tone, false)
			if ap and ap.txt then
				_G.GameTooltip:AddLine(actDesc.tip, ap.txt[1], ap.txt[2], ap.txt[3], true)
			else
				_G.GameTooltip:AddLine(actDesc.tip, 0.85, 0.92, 1.0, true)
			end
		end
		local ceilC = safeNum(deal.elasticCeilC or deal.craftCost or deal.normCraftC, 0)
		if moatDesc or ceilC > 0 then
			local moatTxt = (moatDesc and moatDesc.text) or "Crafted"
			local valTxt = ceilC > 0 and format("%s (%s)", formatMoney(ceilC), moatTxt) or moatTxt
			_G.GameTooltip:AddDoubleLine("Craft Ceiling / Moat:", valTxt, 0.78, 0.78, 0.82, 0.87, 0.83, 1.0)
		end
		if riskDesc and riskDesc.tip and riskDesc.tip ~= "" then
			local rp = ns.BadgeSpec.GetPalette(riskDesc.tone, false)
			if rp and rp.txt then
				_G.GameTooltip:AddLine(riskDesc.tip, rp.txt[1], rp.txt[2], rp.txt[3], true)
			else
				_G.GameTooltip:AddLine(riskDesc.tip, 1.0, 0.82, 0.45, true)
			end
		end
	end
end

local function buildGapView(parent)
	local H = state._h
	local view = CreateFrame("Frame", nil, parent)
	view:SetAllPoints(parent)

	-- 1. Top Action & Status Card
	local topCard = createSurfaceCard(view, "glass_r10", "cardBg")
	topCard:SetHeight(58)
	topCard:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
	topCard:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)

	local scanBtn = createButton(topCard, "Start Gap Scan", 132, 26, {
		variant = "primary",
		icon = "bolt",
		iconSize = 13,
		fontSize = 12,
		weight = "semibold",
	})
	scanBtn:SetPoint("LEFT", topCard, "LEFT", 12, 0)

	local snapBtn = createButton(topCard, "Scan Snapshot", 118, 26, {
		variant = "secondary",
		icon = "refresh",
		iconSize = 12,
		fontSize = 11,
	})
	snapBtn:SetPoint("LEFT", scanBtn, "RIGHT", 8, 0)

	local statusPill = createBadgePill(topCard, "Ready", "neutral", { height = 20, fontSize = 11 })
	statusPill.frame:SetPoint("TOPRIGHT", topCard, "TOPRIGHT", -12, -9)

	local progressFs = topCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	progressFs:SetPoint("TOPLEFT", snapBtn, "TOPRIGHT", 14, 7)
	progressFs:SetPoint("RIGHT", statusPill.frame, "LEFT", -10, 0)
	progressFs:SetJustifyH("LEFT")
	if progressFs.SetWordWrap then progressFs:SetWordWrap(false) end
	if progressFs.SetMaxLines then progressFs:SetMaxLines(1) end
	applyFont(progressFs, 11, "regular")
	registerThemedFs(progressFs, "textSecondary")
	progressFs:SetText("Scanned 0 / 0 | Deals: 0 | AH Cut: 5%")

	local function syncGapSnapshotLayout()
		local showSnap = hasSnapshotMode()
		if showSnap then
			snapBtn:Show()
			if progressFs.ClearAllPoints then progressFs:ClearAllPoints() end
			progressFs:SetPoint("TOPLEFT", snapBtn, "TOPRIGHT", 14, 7)
			progressFs:SetPoint("RIGHT", statusPill.frame, "LEFT", -10, 0)
		else
			snapBtn:Hide()
			if progressFs.ClearAllPoints then progressFs:ClearAllPoints() end
			progressFs:SetPoint("TOPLEFT", scanBtn, "TOPRIGHT", 14, 7)
			progressFs:SetPoint("RIGHT", statusPill.frame, "LEFT", -10, 0)
		end
	end
	syncGapSnapshotLayout()

	local progressBar = createProgressBar(topCard, 6, { value = 0 })
	progressBar.frame:SetPoint("TOPLEFT", progressFs, "BOTTOMLEFT", 0, -7)
	progressBar.frame:SetPoint("RIGHT", topCard, "RIGHT", -12, 0)

	-- 2. Filter Strip Card (2 strictly aligned 4-rail rows, persisted in MerchantMasterDB.sniper)
	local filterCard = createSurfaceCard(view, "glass_r10", "cardBg")
	filterCard:SetHeight(62)
	filterCard:SetPoint("TOPLEFT", topCard, "BOTTOMLEFT", 0, -H.SECTION_GAP)
	filterCard:SetPoint("TOPRIGHT", topCard, "BOTTOMRIGHT", 0, -H.SECTION_GAP)
	if filterCard.HookScript then
		filterCard:HookScript("OnSizeChanged", function()
			if state.built and UI.IsShown() and state.gapView then
				H.layoutGapFilterCard(state.gapView)
			end
		end)
	end

	local filters = {}
	local gapTable

	local function refreshAfterFilter()
		if gapTable then gapTable:ResetScroll() end
		if UI.IsShown() then UI.Refresh("filter_changed") end
	end

	-- 4 aligned input rails (Row 1 y=-7, Row 2 y=-34; identical labelW + boxW per vertical rail)
	local RAIL1_X, RAIL1_LBL_W, RAIL1_BOX_W = 12, 104, 48
	local RAIL2_X, RAIL2_LBL_W, RAIL2_BOX_W = 184, 84, 48
	local RAIL3_X, RAIL3_LBL_W, RAIL3_BOX_W = 336, 82, 54
	local RAIL4_X, RAIL4_LBL_W, RAIL4_BOX_W = 492, 84, 54

	-- Row 1: Economics + calm secondary Scope toggle
	filters.minGapPct = createNumericField(filterCard, "Min Gap %", RAIL1_BOX_W, "Minimum percentage price gap between avg buy and relist price.", function(txt, box)
		local v = safeNum(txt)
		if v then
			v = clamp(v, 0, 500)
			updateConfig("minGapPct", v)
			refreshAfterFilter()
		else
			box:SetText(tostring(getConfig().minGapPct))
		end
	end, { labelW = RAIL1_LBL_W, labelJustify = "RIGHT" })
	filters.minGapPct.wrap:SetPoint("TOPLEFT", filterCard, "TOPLEFT", RAIL1_X, -7)

	filters.minRoiPct = createNumericField(filterCard, "Min ROI %", RAIL2_BOX_W, "Minimum net return on investment after dynamic AH cut (deposit refunded on sale).", function(txt, box)
		local v = safeNum(txt)
		if v then
			v = clamp(v, 0, 1000)
			updateConfig("minRoiPct", v)
			refreshAfterFilter()
		else
			box:SetText(tostring(getConfig().minRoiPct))
		end
	end, { labelW = RAIL2_LBL_W, labelJustify = "RIGHT" })
	filters.minRoiPct.wrap:SetPoint("TOPLEFT", filterCard, "TOPLEFT", RAIL2_X, -7)

	filters.minProfitGold = createNumericField(filterCard, "Min Profit (g)", RAIL3_BOX_W, "Minimum net profit in gold (e.g. 10 = 10g).", function(txt, box)
		local v = safeNum(txt)
		if v then
			v = clamp(v, 0, 999999)
			local nextCopper = floor(v * 10000 + 0.5)
			if nextCopper ~= safeNum(getConfig().minProfitCopper, 0) then
				updateConfig("minProfitCopper", nextCopper)
				refreshAfterFilter()
			end
		else
			box:SetText(formatGoldInput(getConfig().minProfitCopper))
		end
	end, { labelW = RAIL3_LBL_W, labelJustify = "RIGHT" })
	filters.minProfitGold.wrap:SetPoint("TOPLEFT", filterCard, "TOPLEFT", RAIL3_X, -7)

	filters.maxSpendGold = createNumericField(filterCard, "Max Spend (g)", RAIL4_BOX_W, "Maximum total gold to invest in a single gap flip (0 = character available gold).", function(txt, box)
		local v = safeNum(txt)
		if v then
			v = clamp(v, 0, 9999999)
			local nextCopper = floor(v * 10000 + 0.5)
			if nextCopper ~= safeNum(getConfig().maxSpendCopper, 0) then
				updateConfig("maxSpendCopper", nextCopper)
				refreshAfterFilter()
			end
		else
			box:SetText(formatGoldInput(getConfig().maxSpendCopper))
		end
	end, { labelW = RAIL4_LBL_W, labelJustify = "RIGHT" })
	filters.maxSpendGold.wrap:SetPoint("TOPLEFT", filterCard, "TOPLEFT", RAIL4_X, -7)

	local scopeBtn = createButton(filterCard, H.GAP_SCOPE_LABELS.all, 108, 22, {
		variant = "secondary",
		pill = false,
		border = true,
		fontSize = 11,
		weight = "semibold",
	})
	scopeBtn:SetPoint("TOPRIGHT", filterCard, "TOPRIGHT", -12, -7)
	scopeBtn:SetScript("OnClick", function()
		local cur = H.normalizeGapScope(getConfig().gapScope)
		local nxt = H.nextGapScope(cur)
		updateConfig("gapScope", nxt)
		refreshAfterFilter()
	end)
	scopeBtn:HookScript("OnEnter", function(self)
		if not _G.GameTooltip then return end
		local cur = H.normalizeGapScope(getConfig().gapScope)
		_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
		_G.GameTooltip:ClearLines()
		_G.GameTooltip:AddLine("Scan & Filter Scope: " .. (H.GAP_SCOPE_LABELS[cur] or "All AH Items"), 1, 1, 1)
		_G.GameTooltip:AddLine("Click to cycle: All AH Items -> Commodities -> Equipment.", 0.85, 0.85, 0.90, true)
		_G.GameTooltip:AddLine(
			hasSnapshotMode()
				and "Applies to 2-Stage Gap Scan, Snapshot preview, and visible deals."
				or "Applies to 2-Stage Gap Scan and visible deals.",
			0.65, 0.65, 0.72, true
		)
		UI._liftTooltip()
		_G.GameTooltip:Show()
	end)
	scopeBtn:HookScript("OnLeave", function()
		if _G.GameTooltip then _G.GameTooltip:Hide() end
	end)

	local scopeLbl = filterCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	scopeLbl:SetPoint("RIGHT", scopeBtn, "LEFT", -6, 0)
	scopeLbl:SetJustifyH("RIGHT")
	if scopeLbl.SetWordWrap then scopeLbl:SetWordWrap(false) end
	applyFont(scopeLbl, 11, "regular")
	scopeLbl:SetText("Scope")
	registerThemedFs(scopeLbl, "textSecondary")
	filters.scopeBtn = scopeBtn
	filters.scopeLabel = scopeLbl

	-- Row 2: Liquidity & Anti-Bait (aligned strictly on Rails 1-4)
	filters.maxBuyShareDailyPct = createNumericField(filterCard, "Max % Daily Sales", RAIL1_BOX_W, "Liquidity cap: never buy more than this % of estimated daily sales.", function(txt, box)
		local v = safeNum(txt)
		if v then
			v = clamp(v, 1, 500)
			updateConfig("maxBuyShareDailyPct", v)
			refreshAfterFilter()
		else
			box:SetText(tostring(getConfig().maxBuyShareDailyPct))
		end
	end, { labelW = RAIL1_LBL_W, labelJustify = "RIGHT" })
	filters.maxBuyShareDailyPct.wrap:SetPoint("TOPLEFT", filterCard, "TOPLEFT", RAIL1_X, -34)

	filters.minDailySales = createNumericField(filterCard, "Min Sales/Day", RAIL2_BOX_W, "Minimum estimated daily sales velocity to consider an item.", function(txt, box)
		local v = safeNum(txt)
		if v then
			v = clamp(v, 0, 100000)
			updateConfig("minDailySales", v)
			refreshAfterFilter()
		else
			box:SetText(tostring(getConfig().minDailySales))
		end
	end, { labelW = RAIL2_LBL_W, labelJustify = "RIGHT" })
	filters.minDailySales.wrap:SetPoint("TOPLEFT", filterCard, "TOPLEFT", RAIL2_X, -34)

	filters.minQty = createNumericField(filterCard, "Min Qty", RAIL3_BOX_W, "Anti-bait guard for commodities: minimum units below the wall to ignore 1-unit bait traps (equipment allows 1).", function(txt, box)
		local v = safeNum(txt)
		if v then
			v = max(1, floor(v))
			updateConfig("minQty", v)
			refreshAfterFilter()
		else
			box:SetText(tostring(getConfig().minQty))
		end
	end, { labelW = RAIL3_LBL_W, labelJustify = "RIGHT" })
	filters.minQty.wrap:SetPoint("TOPLEFT", filterCard, "TOPLEFT", RAIL3_X, -34)

	filters.fastSellersFirst = createToggleField(filterCard, "Fast Sellers First", "Prioritize highest daily-velocity items first during scans.", function(on)
		updateConfig("fastSellersFirst", on)
		refreshAfterFilter()
	end)
	filters.fastSellersFirst:SetPoint("TOPLEFT", filterCard, "TOPLEFT", RAIL4_X + 14, -36)

	-- 3. Expandable Bottom Price Ladder Panel (constructed lazily on first expand)
	local ladder
	local gapViewObj

	local function anchorGapTable()
		gapTable.container:ClearAllPoints()
		gapTable.container:SetPoint("TOPLEFT", filterCard, "BOTTOMLEFT", 0, -H.SECTION_GAP)
		gapTable.container:SetPoint("TOPRIGHT", filterCard, "BOTTOMRIGHT", 0, -H.SECTION_GAP)
		if state.ladderExpanded and state.selectedGapDeal and ladder then
			gapTable.container:SetPoint("BOTTOMLEFT", ladder.frame, "TOPLEFT", 0, H.SECTION_GAP)
			gapTable.container:SetPoint("BOTTOMRIGHT", ladder.frame, "TOPRIGHT", 0, H.SECTION_GAP)
		else
			gapTable.container:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
			gapTable.container:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
		end
	end

	local function ensureLadder()
		if ladder then return ladder end
		local c0, t0, s0, tb0 = #state.styledCards + 1, #state.themedText + 1, #state.themedSeparators + 1, #state.tables + 1
		ladder = H.buildLadderPanel(view, function()
			state.ladderExpanded = false
			state.selectedGapKey = nil
			state.selectedGapDeal = nil
			ladder.frame:Hide()
			anchorGapTable()
			gapTable:Layout()
			UI.Refresh("close_ladder")
		end)
		ladder.frame:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
		ladder.frame:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
		if H.paintThemeSlice then
			H.paintThemeSlice(getPal(), c0, t0, s0, tb0)
		end
		if gapViewObj then gapViewObj.ladder = ladder end
		return ladder
	end

	-- 4. Sortable Deals Table
	gapTable = createPooledTable(view, H.GAP_COLUMNS, {
		onHeaderClick = function(colKey)
			if state.gapSort.col == colKey then
				state.gapSort.asc = not state.gapSort.asc
			else
				state.gapSort.col = colKey
				state.gapSort.asc = (colKey == "name" or colKey == "estHoursToSell")
			end
			if gapTable then gapTable:ResetScroll() end
			UI.Refresh("gap_sort")
		end,
		isSelected = function(deal)
			return state.ladderExpanded and state.selectedGapKey ~= nil and getDealKey(deal) == state.selectedGapKey
		end,
		onRowClick = function(deal, mouseButton)
			if mouseButton == "RightButton" then
				openSniperDeepAnalysis(deal)
				return
			end
			local key = getDealKey(deal)
			if state.ladderExpanded and state.selectedGapKey == key then
				state.ladderExpanded = false
				state.selectedGapKey = nil
				state.selectedGapDeal = nil
				if ladder then ladder.frame:Hide() end
			else
				state.ladderExpanded = true
				state.selectedGapKey = key
				state.selectedGapDeal = deal
				ensureLadder():Render(deal)
			end
			anchorGapTable()
			gapTable:Layout()
			gapTable:RenderRows(true)
		end,
		-- Strictly synchronous OnClick invocation for protected AH calls!
		onActionClick = function(deal, mouseButton)
			local SE = getSE()
			if not SE then
				state.statusOverride = "Engine Missing"
				state.statusMessage = "SniperEngine not loaded."
				state.statusVariant = "warning"
				UI.Refresh("no_engine")
				return
			end
			local preSerial = state.refreshSerial or 0
			local okAct, errCode
			if mouseButton == "RightButton" then
				if type(SE.HandleRowAction) == "function" then
					SE.HandleRowAction(deal, "cancel")
				elseif type(SE.CancelActivePurchase) == "function" then
					SE.CancelActivePurchase("Cancelled by user.")
				end
			else
				state.statusOverride = nil
				state.statusMessage = nil
				if type(SE.HandleRowAction) == "function" then
					okAct, errCode = SE.HandleRowAction(deal)
					if okAct == false then
						local engMsg = (type(SE.scan) == "table" and safeStr(SE.scan.statusText, "")) or ""
						local shortMsg, fullMsg = describeBlockedReason(errCode, engMsg)
						state.statusOverride = shortMsg
						state.statusMessage = fullMsg
						state.statusVariant = "warning"
					end
				end
			end
			if okAct == false or (state.refreshSerial or 0) == preSerial then
				UI.Refresh("gap_action")
			end
		end,
		onActionTooltip = function(owner, deal)
			if not _G.GameTooltip then return end
			local ps = getActivePurchaseState()
			local lbl, _, _, step = gapActionPresentation(deal, ps)
			_G.GameTooltip:SetOwner(owner, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Gap Action: " .. lbl, 1, 1, 1)
			if deal.kind == "item" then
				local rem = H.getRemainingItemListings(deal)
				if step == "checking" then
					_G.GameTooltip:AddLine("Checking live Auction House listings for exact buyout and auctionID...", 0.85, 0.85, 0.90, true)
				elseif step == "unavailable" then
					_G.GameTooltip:AddLine("No qualifying listings remain on the Auction House.", 1.0, 0.45, 0.45, true)
				elseif step == "needs_live_scan" or deal.needsLiveScan == true or type(deal.buyQueue) ~= "table" then
					_G.GameTooltip:AddLine("Snapshot preview: Left-click to Check live Auction House listings before buying.", 0.85, 0.85, 0.90, true)
				elseif step == "buying" or step == "confirming" or step == "purchasing" then
					_G.GameTooltip:AddLine("Submitting PlaceBid buyout on Auction House...", 0.85, 0.85, 0.90, true)
				elseif step == "bought" or rem <= 0 then
					_G.GameTooltip:AddLine("All cheap listings up to target wall purchased.", 0.30, 0.85, 0.45, true)
				elseif rem > 1 then
					_G.GameTooltip:AddLine(format("Left-click: Buy next cheap listing via PlaceBid (%d listings remaining until target wall).", rem), 0.30, 0.85, 0.45, true)
					_G.GameTooltip:AddLine("Right-click: Cancel in-flight purchase.", 1.0, 0.58, 0.25, true)
				else
					_G.GameTooltip:AddLine("Left-click: Buy cheap listing via PlaceBid on Auction House.", 0.30, 0.85, 0.45, true)
				end
			elseif step == "awaiting_confirm" or step == "confirm" then
				_G.GameTooltip:AddLine("Left-click: Confirm commodity purchase on AH.", 0.30, 0.85, 0.45, true)
				_G.GameTooltip:AddLine("Right-click: Cancel active quote.", 1.0, 0.58, 0.25, true)
			elseif step == "quoting" then
				_G.GameTooltip:AddLine("Waiting for COMMODITY_PRICE_UPDATED quote...", 0.85, 0.85, 0.90, true)
				_G.GameTooltip:AddLine("Right-click: Cancel quote.", 1.0, 0.58, 0.25, true)
			else
				_G.GameTooltip:AddLine("Left-click: Request live AH commodity quote (2-step safe buy).", 0.85, 0.85, 0.90, true)
			end
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end,
		onRowTooltip = function(owner, deal)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
			_G.GameTooltip:ClearLines()
			local id = safeNum(deal.itemID, 0)
			local name, link = getDealItemVisual(deal)
			if link and _G.GameTooltip.SetHyperlink then
				pcall(_G.GameTooltip.SetHyperlink, _G.GameTooltip, link)
			elseif id > 0 and _G.GameTooltip.SetItemByID then
				pcall(_G.GameTooltip.SetItemByID, _G.GameTooltip, id)
			else
				_G.GameTooltip:AddLine(name, 1, 1, 1)
			end
			_G.GameTooltip:AddLine(" ")
			if deal.kind == "item" then
				local rem = H.getRemainingItemListings(deal)
				local totalLots = max(1, H.getGapListingCount(deal))
				if deal.needsLiveScan == true or type(deal.buyQueue) ~= "table" then
					_G.GameTooltip:AddDoubleLine("Type:", format("Equipment (%d %s, needs Check)", totalLots, totalLots == 1 and "lot" or "lots"), 0.78, 0.78, 0.82, 0.95, 0.75, 0.35)
				else
					_G.GameTooltip:AddDoubleLine("Type:", format("Equipment (%d/%d lots left)", rem, totalLots), 0.78, 0.78, 0.82, 0.95, 0.75, 0.35)
				end
			else
				_G.GameTooltip:AddDoubleLine("Type:", "Commodity", 0.78, 0.78, 0.82, 0.6, 0.82, 1)
			end
			_G.GameTooltip:AddDoubleLine("Buy Qty / Total Cost:", format("%s  (%s)", H.formatGapQty(deal), formatMoney(safeNum(deal.totalCost, H.getGapBuyQty(deal) * H.getGapAvgBuy(deal)))), 0.78, 0.78, 0.82, 1, 1, 1)
			_G.GameTooltip:AddDoubleLine("Relist / Next Wall:", format("%s / %s", formatMoney(H.getGapRelistPrice(deal)), formatMoney(H.getGapNextTier(deal))), 0.78, 0.78, 0.82, 1, 0.82, 0.2)
			_G.GameTooltip:AddDoubleLine("Net Profit / ROI:", format("%s (%s)", formatMoney(H.getGapNetProfit(deal), true), formatPercent(H.getGapRoiPct(deal))), 0.78, 0.78, 0.82, 0.2, 0.85, 0.4)
			_G.GameTooltip:AddDoubleLine("Est. Sell / Daily:", format("%s (%.1f/d)", formatHours(H.getGapEstHours(deal)), H.getGapDailySold(deal)), 0.78, 0.78, 0.82, 0.6, 0.82, 1)
			if H.appendSniperBadgeTooltip then H.appendSniperBadgeTooltip(deal, "gap") end
			_G.GameTooltip:AddLine("Left-Click: Price Ladder | Right-Click: Deep Analysis | Shift-Click: Link", 0.65, 0.72, 0.80)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end,
		bindRow = function(row, deal, pal, ps)
			local T = getTheme()
			local name, _, quality, ic = getDealItemVisual(deal)
			local itemCell = row.cells[1]
			state._h.setTex(itemCell.icon, ic or (T and T.ASSETS and T.ASSETS.icon_coins) or "Interface\\Icons\\INV_Misc_QuestionMark")
			state._h.setText(itemCell.fs, name)
			setFsColor(itemCell.fs, qualityColorForDeal(quality, pal))
			if state._h.paintItemBadge then state._h.paintItemBadge(itemCell, deal, "gap", pal) end

			state._h.setText(row.cells[2], H.formatGapQty(deal))
			setFsColor(row.cells[2], deal.kind == "item" and pal.textSecondary or pal.text)

			state._h.setText(row.cells[3], formatMoney(H.getGapAvgBuy(deal)))
			setFsColor(row.cells[3], pal.text)

			state._h.setText(row.cells[4], formatMoney(H.getGapNextTier(deal)))
			setFsColor(row.cells[4], pal.textSecondary)

			local gapPct = H.getGapPct(deal)
			state._h.setText(row.cells[5], formatPercent(gapPct))
			setFsColor(row.cells[5], gapPct >= 30 and pal.accentGreen or (pal.textBlue or pal.accentBlue))

			local net = H.getGapNetProfit(deal)
			state._h.setText(row.cells[6], formatMoney(net, true))
			setFsColor(row.cells[6], net >= 0 and pal.accentGreen or pal.accentRed)

			local hrs = H.getGapEstHours(deal)
			state._h.setText(row.cells[7], formatHours(hrs))
			if hrs and hrs <= 12 then
				setFsColor(row.cells[7], pal.accentGreen)
			elseif hrs and hrs <= 36 then
				setFsColor(row.cells[7], pal.text)
			else
				setFsColor(row.cells[7], pal.textSecondary)
			end

			local activePs = ps or getActivePurchaseState()
			local isSel = state.ladderExpanded and state.selectedGapKey ~= nil and getDealKey(deal) == state.selectedGapKey
			local btnLabel, variant, enabled = gapActionPresentation(deal, activePs, isSel)
			state._h.setActionBtn(row.cells[8].btn, btnLabel, variant, enabled)
		end,
		onScroll = function(fromSlider)
			if #state.gapRows > 0 then
				gapTable:RenderRows(fromSlider)
			elseif state.gapView then
				state.gapView.repaintRows()
			end
		end,
	})
	anchorGapTable()

	local function buildScanOpts()
		local cfg = getConfig()
		local out = {}
		for k, v in pairs(cfg) do out[k] = v end
		local scope = H.normalizeGapScope(cfg.gapScope)
		out.gapScope = scope
		out.scope = scope
		return out
	end

	-- Top bar button handlers
	scanBtn:SetScript("OnClick", function()
		local SE = getSE()
		if not SE then
			state.statusOverride = "Engine unavailable"
			state.statusVariant = "warning"
			UI.Refresh("no_engine")
			return
		end
		local sc = (SE.GetScanProgress and SE.GetScanProgress()) or {}
		local rawScan = (type(SE.scan) == "table") and SE.scan or nil
		local active = (sc.active == true) or (sc.scanning == true) or (rawScan and rawScan.active == true)
		if active then
			if type(SE.StopGapScan) == "function" then
				SE.StopGapScan()
			end
		else
			state.statusOverride = nil
			state.statusMessage = nil
			state.lastEmptyReason = nil
			local opts = buildScanOpts()
			local okStart, errCode
			if type(SE.StartGapScan) == "function" then
				okStart, errCode = SE.StartGapScan(opts)
			end
			if okStart == false then
				if safeStr(errCode, ""):lower() == "insufficient_live_history" then
					state.lastEmptyReason = "insufficient_live_history"
				end
				local engMsg = (type(SE.scan) == "table" and safeStr(SE.scan.statusText, "")) or ""
				local shortMsg, fullMsg = describeBlockedReason(errCode, engMsg)
				state.statusOverride = shortMsg
				state.statusMessage = fullMsg
				state.statusVariant = "warning"
			end
		end
		UI.Refresh("gap_scan_toggle")
	end)
	scanBtn:HookScript("OnEnter", function(self)
		if not _G.GameTooltip then return end
		local cur = H.normalizeGapScope(getConfig().gapScope)
		_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
		_G.GameTooltip:ClearLines()
		_G.GameTooltip:AddLine("2-Stage Gap Scan (" .. (H.GAP_SCOPE_LABELS[cur] or "All AH Items") .. ")", 1, 1, 1)
		_G.GameTooltip:AddLine("Stage 1/2: Sweeps all AH lowest prices.", 0.85, 0.85, 0.90, true)
		_G.GameTooltip:AddLine("Stage 2/2: Drills only underpriced hits in selected scope.", 0.85, 0.85, 0.90, true)
		UI._liftTooltip()
		_G.GameTooltip:Show()
	end)
	scanBtn:HookScript("OnLeave", function()
		if _G.GameTooltip then _G.GameTooltip:Hide() end
	end)

	snapBtn:SetScript("OnClick", function()
		local SE = getSE()
		if not SE then
			state.statusOverride = "Engine unavailable"
			state.statusVariant = "warning"
			UI.Refresh("no_engine")
			return
		end
		state.statusOverride = nil
		state.statusMessage = nil
		local opts = buildScanOpts()
		if type(SE.ScanSnapshotForGapDeals) == "function" then
			SE.ScanSnapshotForGapDeals(nil, opts)
		end
		UI.Refresh("gap_snapshot_scan")
	end)
	snapBtn:HookScript("OnEnter", function(self)
		if not _G.GameTooltip then return end
		local cur = H.normalizeGapScope(getConfig().gapScope)
		_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
		_G.GameTooltip:ClearLines()
		_G.GameTooltip:AddLine("Scan Snapshot (" .. (H.GAP_SCOPE_LABELS[cur] or "All AH Items") .. ")", 1, 1, 1)
		_G.GameTooltip:AddLine("Instant offline/online gap preview from the 15-min snapshot for the selected scope.", 0.85, 0.85, 0.90, true)
		UI._liftTooltip()
		_G.GameTooltip:Show()
	end)
	snapBtn:HookScript("OnLeave", function()
		if _G.GameTooltip then _G.GameTooltip:Hide() end
	end)

	local function syncFilterInputs()
		local cfg = getConfig()
		local defs = H.getMergedDefaults()
		local function setUnfocused(box, text)
			if not box or (box.HasFocus and box:HasFocus()) then return end
			box:SetText(text)
		end
		setUnfocused(filters.minGapPct.box, tostring(safeNum(cfg.minGapPct, defs.minGapPct)))
		setUnfocused(filters.minRoiPct.box, tostring(safeNum(cfg.minRoiPct, defs.minRoiPct)))
		setUnfocused(filters.minProfitGold.box, formatGoldInput(safeNum(cfg.minProfitCopper, defs.minProfitCopper)))
		setUnfocused(filters.maxSpendGold.box, formatGoldInput(safeNum(cfg.maxSpendCopper, defs.maxSpendCopper)))
		setUnfocused(filters.maxBuyShareDailyPct.box, tostring(safeNum(cfg.maxBuyShareDailyPct, defs.maxBuyShareDailyPct)))
		setUnfocused(filters.minDailySales.box, tostring(safeNum(cfg.minDailySales, defs.minDailySales)))
		setUnfocused(filters.minQty.box, tostring(safeNum(cfg.minQty, defs.minQty)))
		if filters.fastSellersFirst.SetChecked then
			filters.fastSellersFirst:SetChecked(cfg.fastSellersFirst ~= false)
		end
		if filters.scopeBtn then
			local scope = H.normalizeGapScope(cfg.gapScope)
			filters.scopeBtn:SetText(H.GAP_SCOPE_LABELS[scope] or H.GAP_SCOPE_LABELS.all)
			if filters.scopeBtn.SetVariant then
				filters.scopeBtn:SetVariant("secondary")
			end
			if filters.scopeBtn.SetActive then
				filters.scopeBtn:SetActive(scope ~= "all")
			end
		end
	end

	local function repaintRows()
		local scope = H.normalizeGapScope(getConfig().gapScope)
		local scopeLabel = H.GAP_SCOPE_LABELS[scope] or H.GAP_SCOPE_LABELS.all
		local SE = getSE()
		local emptyReason = state.lastEmptyReason
			or (SE and type(SE.scan) == "table" and safeStr(SE.scan.lastEmptyReason, ""))
			or ""
		local emptyMsg
		if emptyReason == "insufficient_live_history" then
			emptyMsg = "Scan the AH at least twice (15+ minutes apart) to build local baseline prices for Gap Sniper."
		elseif hasSnapshotMode() then
			emptyMsg = format("No gap deals for %s. Click [Scan Snapshot] for an instant preview or [Start Gap Scan] at the Auction House.", scopeLabel)
		else
			emptyMsg = format("No gap deals for %s. Click [Start Gap Scan] at the Auction House.", scopeLabel)
		end
		gapTable:Render(state.gapRows, state.gapSort, emptyMsg)
	end

	local function refreshGapView(reason)
		syncGapSnapshotLayout()
		if state.gapView then H.layoutGapFilterCard(state.gapView) end
		syncFilterInputs()
		local SE = getSE()
		local rawDeals = (SE and type(SE.GetGapDeals) == "function") and SE.GetGapDeals() or nil
		local rawCount = type(rawDeals) == "table" and #rawDeals or 0
		local psNow = getActivePurchaseState()
		local canReuseRows = (reason == "scan_progress" or reason == "browse_progress")
			and (not state.gapDealsDirty)
			and (state._lastGapRawRef == rawDeals)
			and (state._lastGapRawCount == rawCount)
			and (state._lastGapPsRef == psNow)
			and (state._lastGapSortCol == state.gapSort.col)
			and (state._lastGapSortAsc == state.gapSort.asc)
		if not canReuseRows then
			state.gapRows = H.collectGapDeals()
			state.gapDealsDirty = false
			state._lastGapRawRef = rawDeals
			state._lastGapRawCount = rawCount
			state._lastGapPsRef = psNow
			state._lastGapSortCol = state.gapSort.col
			state._lastGapSortAsc = state.gapSort.asc
		end

		-- Keep selected ladder deal synced with latest deal object
		if not canReuseRows and state.ladderExpanded and state.selectedGapKey then
			local found
			for _, d in ipairs(state.gapRows) do
				if getDealKey(d) == state.selectedGapKey then
					found = d
					break
				end
			end
			if found then
				state.selectedGapDeal = found
				ensureLadder():Render(found)
			else
				state.ladderExpanded = false
				state.selectedGapKey = nil
				state.selectedGapDeal = nil
				if ladder then ladder.frame:Hide() end
			end
			anchorGapTable()
		end

		local sc = (SE and SE.GetScanProgress and SE.GetScanProgress()) or {}
		local rawScan = (SE and type(SE.scan) == "table") and SE.scan or nil
		local scanning = (sc.active == true) or (sc.scanning == true) or (rawScan and rawScan.active == true)
		local phase = safeStr(sc.phase or (rawScan and rawScan.phase), ""):lower()
		if phase == "" and scanning then
			if sc.awaitingBrowse == true or (rawScan and rawScan.awaitingBrowse == true) then
				phase = "browse"
			else
				phase = "drill"
			end
		end
		local scanned = safeNum(sc.scanned, rawScan and safeNum(rawScan.scanned, 0) or 0)
		local total = safeNum(sc.total, rawScan and safeNum(rawScan.total, 0) or 0)
		local dealsN = #state.gapRows
		local cutRate = (SE and SE.GetDynamicAuctionCut and safeNum(SE.GetDynamicAuctionCut())) or safeNum(sc.ahCutRate or sc.ahCut, 0.05)
		local isNeutral = (SE and SE.IsNeutralAH and SE.IsNeutralAH() == true) or (sc.isNeutral == true) or (cutRate >= 0.14)

		-- Primary scan button toggle
		if scanning then
			scanBtn:SetText("Stop")
			if scanBtn.SetVariant then scanBtn:SetVariant("danger") end
		else
			scanBtn:SetText("Start Gap Scan")
			if scanBtn.SetVariant then scanBtn:SetVariant("primary") end
		end

		-- Progress bar & 2-stage telemetry text
		local cutPct = floor(cutRate * 100 + 0.5)
		local cutSuffix = isNeutral and format("%d%% Neutral", cutPct) or format("%d%%", cutPct)
		local pal = getPal()
		local frac = 0
		local barColor = pal.accentBlue

		if scanning and phase == "browse" then
			local ms = (ns.MarketScan and type(ns.MarketScan.GetState) == "function") and ns.MarketScan.GetState() or nil
			local browseSeen = safeNum(sc.browseSeen or sc.seen or (rawScan and (rawScan.browseSeen or rawScan.seen)) or (ms and ms.active and ms.seen), 0)
			local browseTotal = safeNum(sc.browseTotal or (rawScan and rawScan.browseTotal), 0)
			local browsePage = safeNum(sc.browsePage or (rawScan and rawScan.browsePage) or (ms and ms.active and ms.page), 0)
			if browseTotal > 0 and browseSeen > 0 then
				progressFs:SetText(format("Stage 1/2: Sweeping all AH lowest prices... (%s / %s seen)", formatInt(browseSeen), formatInt(browseTotal)))
				frac = clamp(browseSeen / browseTotal, 0.08, 0.98)
			elseif browseSeen > 0 then
				if browsePage > 0 then
					progressFs:SetText(format("Stage 1/2: Sweeping all AH lowest prices... (page %d, %s seen)", floor(browsePage), formatInt(browseSeen)))
				else
					progressFs:SetText(format("Stage 1/2: Sweeping all AH lowest prices... (%s seen)", formatInt(browseSeen)))
				end
				local progressUnits = (browsePage > 0) and browsePage or (browseSeen / 500)
				frac = min(0.92, 0.15 + 0.77 * (1 - 1 / (1 + progressUnits * 0.18)))
			elseif browsePage > 0 then
				progressFs:SetText(format("Stage 1/2: Sweeping all AH lowest prices... (page %d)", floor(browsePage)))
				frac = min(0.92, 0.15 + 0.77 * (1 - 1 / (1 + browsePage * 0.18)))
			else
				progressFs:SetText("Stage 1/2: Sweeping all AH lowest prices...")
				frac = 0.15
			end
			barColor = pal.accentBlue
		elseif scanning and phase == "drill" then
			progressFs:SetText(format("Stage 2/2: Drilling %d / %d hits | Deals: %d | AH Cut: %s", scanned, total, dealsN, cutSuffix))
			frac = (total > 0) and clamp(scanned / total, 0.04, 1) or (dealsN > 0 and 1 or 0.04)
			barColor = pal.accentBlue
		else
			if state.statusMessage and state.statusMessage ~= "" then
				progressFs:SetText(format("%s | Deals: %d | AH Cut: %s", state.statusMessage, dealsN, cutSuffix))
			else
				progressFs:SetText(format("Scanned %d / %d | Deals: %d | AH Cut: %s", scanned, total, dealsN, cutSuffix))
			end
			frac = (total > 0) and clamp(scanned / total, 0, 1) or (dealsN > 0 and 1 or 0)
			barColor = (dealsN > 0) and pal.accentGreen or pal.accentBlue
		end
		progressBar:SetValue(frac, barColor)

		-- Status pill
		local ps = psNow
		local psStep = ps and safeStr(ps.step or ps.state, ""):lower() or ""
		local pillText, pillVar = "Ready", "neutral"
		if psStep == "awaiting_confirm" or psStep == "confirm" then
			pillText, pillVar = "Confirm Buy", "positive"
		elseif psStep == "quoting" or psStep == "requesting_quote" then
			pillText, pillVar = "Quoting...", "info"
		elseif psStep == "buying" or psStep == "confirming" or psStep == "purchasing" then
			pillText, pillVar = "Buying...", "info"
		elseif state.statusOverride then
			pillText = state.statusOverride
			pillVar = state.statusVariant or "warning"
		elseif scanning and phase == "browse" then
			pillText, pillVar = "Stage 1/2", "info"
		elseif scanning and phase == "drill" then
			pillText, pillVar = "Stage 2/2", "info"
		elseif scanning then
			pillText, pillVar = "Scanning", "info"
		elseif isNeutral then
			pillText, pillVar = "Neutral 15%", "warning"
		elseif dealsN > 0 then
			pillText, pillVar = format("%d Deals", dealsN), "positive"
		elseif not isAtAH() then
			if hasSnapshotMode() then
				pillText, pillVar = "Offline Preview", "neutral"
			else
				pillText, pillVar = "Open AH", "neutral"
			end
		end
		state._h.setPill(statusPill, pillVar, pillText)

		if (not canReuseRows) or dealsN == 0 then
			gapTable:Layout()
			repaintRows()
		end
	end

	gapViewObj = {
		frame = view,
		topCard = topCard,
		filterCard = filterCard,
		table = gapTable,
		ladder = ladder,
		ensureLadder = ensureLadder,
		scanBtn = scanBtn,
		snapBtn = snapBtn,
		statusPill = statusPill,
		progressBar = progressBar,
		filters = filters,
		refresh = refreshGapView,
		repaintRows = repaintRows,
		anchorGapTable = anchorGapTable,
	}
	return gapViewObj
end

---------------------------------------------------------------------------------------------------
-- Sub-View 2 & 3 Shared Helpers (Vendor Sniper & Disenchant Sniper)
---------------------------------------------------------------------------------------------------

local function triggerFullBrowseScan(statusField, cfg, tag)
	if not isAtAH() then
		state[statusField] = "Open Auction House to run Full AH Browse."
		UI.Refresh(tag .. "_need_ah")
		return
	end
	state[statusField] = "Scanning AH Browse..."
	if ns.MarketScan and type(ns.MarketScan.EnsureBrowseRunning) == "function" then
		ns.MarketScan.EnsureBrowseRunning()
	else
		local ms = ns.MarketScan and ns.MarketScan.GetState and ns.MarketScan.GetState()
		if not (ms and ms.active) then
			if ns.app and type(ns.app.refreshAllMarketValues) == "function" then
				ns.app.refreshAllMarketValues()
			elseif _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RefreshMarket) == "function" then
				_G.MerchantMasterAPI.RefreshMarket()
			end
		end
	end
	UI.Refresh(tag .. "_browse_scan")
end

local function paintRowStatusCell(cell, statusLbl, pal)
	state._h.setText(cell, statusLbl)
	if statusLbl == "Verified" or statusLbl == "Confirm" or statusLbl == "Bought" then
		setFsColor(cell, pal.accentGreen)
	elseif statusLbl == "Checking" or statusLbl == "Quoting" or statusLbl == "Buying" then
		setFsColor(cell, pal.textBlue or pal.accentBlue)
	elseif statusLbl == "Gone" or statusLbl == "Price Up" then
		setFsColor(cell, pal.accentRed)
	elseif statusLbl == "Expired" or statusLbl == "Retry" then
		setFsColor(cell, pal.warning or pal.accentAmber or pal.accentOrange or pal.accentRed)
	else
		setFsColor(cell, pal.textSecondary)
	end
end

---------------------------------------------------------------------------------------------------
-- Sub-View 2: Vendor Sniper (sniper_vendor)
---------------------------------------------------------------------------------------------------

local VENDOR_COLUMNS = {
	{ key = "name",          label = "Item",          flex = true, align = "LEFT",   kind = "item",   hint = "Item listed below NPC vendor sell price. Shift-click to link in chat." },
	{ key = "ahPrice",       label = "AH Price",      width = 88,  align = "RIGHT",  money = true, currencySection = "table_sniper", hint = "Cheapest Auction House buyout price per unit." },
	{ key = "vendorSell",    label = "Vendor Sell",   width = 88,  align = "RIGHT",  money = true, currencySection = "table_sniper", hint = "NPC vendor sell value per unit (verified by itemLink on Check)." },
	{ key = "profitPerUnit", label = "Profit / Unit", width = 94,  align = "RIGHT",  bold = true, money = true, moneySigned = true, currencySection = "table_sniper", hint = "Guaranteed risk-free profit per unit (Vendor Sell - AH Price)." },
	{ key = "source",        label = "Source",        width = 74,  align = "CENTER", hint = "Where the deal was detected on the Auction House." },
	{ key = "status",        label = "Status",        width = 82,  align = "CENTER", hint = "Live verification and purchase state." },
	{ key = "actionState",   label = "Action",        width = 88,  align = "CENTER", kind = "action", sortable = false, hint = "Left-click: Check -> Buy (items) or Buy -> Confirm (commodities). Right-click: Cancel." },
}

do
	local H = state._h
	H.VENDOR_COLUMNS = VENDOR_COLUMNS
	H.getVendorAhPrice = getVendorAhPrice
	H.getVendorSell = getVendorSell
	H.getVendorProfitUnit = getVendorProfitUnit
	H.getVendorQty = getVendorQty
	H.getVendorTotalProfit = getVendorTotalProfit
	H.collectVendorDeals = collectVendorDeals
	H.vendorActionPresentation = vendorActionPresentation
	H.triggerFullBrowseScan = triggerFullBrowseScan
	H.resolveDealStep = resolveDealStep
	H.paintRowStatusCell = paintRowStatusCell
end

local function buildVendorView(parent)
	local H = state._h
	local view = CreateFrame("Frame", nil, parent)
	view:SetAllPoints(parent)

	-- 1. Top Action & KPI Card
	local topCard = createSurfaceCard(view, "glass_r10", "cardBg")
	topCard:SetHeight(52)
	topCard:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
	topCard:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)

	local snapBtn = createButton(topCard, "Scan Snapshot", 124, 26, {
		variant = "primary",
		icon = "search",
		iconSize = 12,
		fontSize = 11,
		weight = "semibold",
	})
	snapBtn:SetPoint("LEFT", topCard, "LEFT", 12, 0)

	local browseBtn = createButton(topCard, "Full AH Browse", 126, 26, {
		variant = "secondary",
		icon = "refresh",
		iconSize = 12,
		fontSize = 11,
	})
	browseBtn:SetPoint("LEFT", snapBtn, "RIGHT", 8, 0)

	local clearBtn = createButton(topCard, "Clear", 68, 26, {
		variant = "secondary",
		icon = "close",
		iconSize = 10,
		fontSize = 11,
	})
	clearBtn:SetPoint("LEFT", browseBtn, "RIGHT", 8, 0)

	local function syncVendorSnapshotLayout()
		local showSnap = hasSnapshotMode()
		if showSnap then
			snapBtn:Show()
			if snapBtn.SetVariant then snapBtn:SetVariant("primary") end
			if browseBtn.ClearAllPoints then browseBtn:ClearAllPoints() end
			browseBtn:SetPoint("LEFT", snapBtn, "RIGHT", 8, 0)
			if browseBtn.SetVariant then browseBtn:SetVariant("secondary") end
		else
			snapBtn:Hide()
			if browseBtn.ClearAllPoints then browseBtn:ClearAllPoints() end
			browseBtn:SetPoint("LEFT", topCard, "LEFT", 12, 0)
			if browseBtn.SetVariant then browseBtn:SetVariant("primary") end
		end
	end
	syncVendorSnapshotLayout()

	local kpiPill = createBadgePill(topCard, format("Guaranteed: %s", formatMoney(0)), "positive", { height = 22, fontSize = 11, weight = "semibold" })
	kpiPill.frame:SetPoint("RIGHT", topCard, "RIGHT", -12, 0)

	local statusFs = topCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	statusFs:SetPoint("LEFT", clearBtn, "RIGHT", 12, 0)
	statusFs:SetPoint("RIGHT", kpiPill.frame, "LEFT", -10, 0)
	statusFs:SetJustifyH("LEFT")
	if statusFs.SetWordWrap then statusFs:SetWordWrap(false) end
	if statusFs.SetMaxLines then statusFs:SetMaxLines(1) end
	applyFont(statusFs, 11, "regular")
	registerThemedFs(statusFs, "textSecondary")
	statusFs:SetText("")

	-- 2. Filter Strip Card (1 clean row, persisted in MerchantMasterDB.sniper)
	local filterCard = createSurfaceCard(view, "glass_r10", "cardBg")
	filterCard:SetHeight(38)
	filterCard:SetPoint("TOPLEFT", topCard, "BOTTOMLEFT", 0, -H.SECTION_GAP)
	filterCard:SetPoint("TOPRIGHT", topCard, "BOTTOMRIGHT", 0, -H.SECTION_GAP)

	local filters = {}
	local vendorTable
	local function refreshAfterFilter()
		if vendorTable then vendorTable:ResetScroll() end
		if UI.IsShown() then UI.Refresh("vendor_filter_changed") end
	end

	filters.minProfit = createNumericField(filterCard, "Min Profit (s/g)", 66, "Minimum vendor profit per unit. Examples: 50s, 2g, 1g 50s, or bare silver (50).", function(txt, box)
		local parsed = parseSilverGoldInput(txt)
		if parsed ~= nil then
			updateConfig("vendorMinProfitCopper", parsed)
			box:SetText(formatSilverGoldInput(parsed))
			refreshAfterFilter()
		else
			box:SetText(formatSilverGoldInput(getConfig().vendorMinProfitCopper))
		end
	end)
	filters.minProfit.wrap:SetPoint("LEFT", filterCard, "LEFT", 12, 0)

	filters.includeCommodities = createToggleField(filterCard, "Include Commodities", "Include stackable commodity items listed below vendor sell price.", function(on)
		updateConfig("vendorIncludeCommodities", on)
		refreshAfterFilter()
	end)
	filters.includeCommodities:SetPoint("LEFT", filters.minProfit.wrap, "RIGHT", 18, 0)

	filters.autoBrowse = createToggleField(filterCard, "Auto-populate from Browse", "Automatically capture vendor snipes during every MarketScan AH browse.", function(on)
		updateConfig("vendorAutoFromBrowse", on)
		refreshAfterFilter()
	end)
	filters.autoBrowse:SetPoint("LEFT", filters.includeCommodities.label, "RIGHT", 22, 0)

	-- 3. Sortable Deals Table
	vendorTable = createPooledTable(view, H.VENDOR_COLUMNS, {
		onHeaderClick = function(colKey)
			if state.vendorSort.col == colKey then
				state.vendorSort.asc = not state.vendorSort.asc
			else
				state.vendorSort.col = colKey
				state.vendorSort.asc = (colKey == "name" or colKey == "ahPrice" or colKey == "source")
			end
			if vendorTable then vendorTable:ResetScroll() end
			UI.Refresh("vendor_sort")
		end,
		onRowClick = function(deal, mouseButton)
			if mouseButton == "RightButton" then
				openSniperDeepAnalysis(deal)
			end
		end,
		-- Strictly synchronous OnClick invocation for protected AH calls!
		onActionClick = function(deal, mouseButton, _, btn)
			local SE = getSE()
			if not SE then
				state.vendorStatusMsg = "SniperEngine not loaded"
				state.vendorStatusIsError = true
				state.vendorStatusAt = getNowMono()
				UI.Refresh("no_engine")
				return
			end
			local preSerial = state.refreshSerial or 0
			local okAct, errCode
			if mouseButton == "RightButton" then
				local cancelled = false
				if type(SE.HandleVendorAction) == "function" then
					cancelled = (SE.HandleVendorAction(deal, "cancel") ~= false)
				elseif type(SE.CancelActivePurchase) == "function" then
					cancelled = (SE.CancelActivePurchase("Cancelled by user.") ~= false)
				end
				if cancelled and (not state.vendorStatusMsg or state.vendorStatusMsg == "") then
					state.vendorStatusMsg = "Cancelled."
					state.vendorStatusIsError = false
					state.vendorStatusAt = getNowMono()
				end
			else
				state.vendorStatusMsg = nil
				state.vendorStatusIsError = false
				state.vendorStatusAt = 0
				if type(SE.HandleVendorAction) == "function" then
					local act = (btn and (btn._lastText == "Check" or (btn.GetText and btn:GetText() == "Check")) and deal.status == "ready_to_buy") and "check" or nil
					okAct, errCode = SE.HandleVendorAction(deal, act)
					if okAct == false then
						local engMsg = (type(SE.scan) == "table" and safeStr(SE.scan.statusText, "")) or ""
						local _, fullMsg = describeBlockedReason(errCode, engMsg)
						state.vendorStatusMsg = fullMsg
						state.vendorStatusIsError = true
						state.vendorStatusAt = getNowMono()
					elseif not state.vendorStatusMsg then
						local engMsg = (type(SE.scan) == "table" and safeStr(SE.scan.statusText, "")) or ""
						if engMsg ~= "" and engMsg:lower() ~= "idle" then
							state.vendorStatusMsg = engMsg
							state.vendorStatusIsError = false
							state.vendorStatusAt = getNowMono()
						end
					end
				end
			end
			if okAct == false or (state.refreshSerial or 0) == preSerial then
				UI.Refresh("vendor_action")
			end
		end,
		onActionTooltip = function(owner, deal)
			if not _G.GameTooltip then return end
			local ps = getActivePurchaseState()
			local lbl, _, _, statusLbl = H.vendorActionPresentation(deal, ps)
			_G.GameTooltip:SetOwner(owner, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Vendor Action: " .. lbl, 1, 1, 1)
			if deal.isCommodity then
				_G.GameTooltip:AddLine("Commodity: Buy -> Confirm (2-click Forever safe purchase).", 0.85, 0.85, 0.90, true)
			elseif statusLbl == "Verified" then
				_G.GameTooltip:AddLine("Verified live auctionID + itemLink vendor value. Click Buy to PlaceBid.", 0.30, 0.85, 0.45, true)
			else
				_G.GameTooltip:AddLine("Click Check to verify live buyout and exact itemLink vendor sell value before buying.", 0.85, 0.85, 0.90, true)
			end
			_G.GameTooltip:AddLine("Right-click: Cancel pending check or quote.", 0.70, 0.70, 0.76, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end,
		onRowTooltip = function(owner, deal)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
			_G.GameTooltip:ClearLines()
			local id = safeNum(deal.itemID, 0)
			local name, link = getDealItemVisual(deal)
			if link and _G.GameTooltip.SetHyperlink then
				pcall(_G.GameTooltip.SetHyperlink, _G.GameTooltip, link)
			elseif id > 0 and _G.GameTooltip.SetItemByID then
				pcall(_G.GameTooltip.SetItemByID, _G.GameTooltip, id)
			else
				_G.GameTooltip:AddLine(name, 1, 1, 1)
			end
			_G.GameTooltip:AddLine(" ")
			_G.GameTooltip:AddDoubleLine("AH Buyout:", formatMoney(H.getVendorAhPrice(deal)), 0.78, 0.78, 0.82, 1, 1, 1)
			_G.GameTooltip:AddDoubleLine("Vendor Sell:", formatMoney(H.getVendorSell(deal)), 0.78, 0.78, 0.82, 1, 0.82, 0.2)
			_G.GameTooltip:AddDoubleLine("Guaranteed Profit / Unit:", formatMoney(H.getVendorProfitUnit(deal), true), 0.78, 0.78, 0.82, 0.2, 0.85, 0.4)
			local qty = H.getVendorQty(deal)
			if qty > 1 then
				_G.GameTooltip:AddDoubleLine("Listed Qty / Total:", format("x%d  (%s)", qty, formatMoney(H.getVendorTotalProfit(deal), true)), 0.78, 0.78, 0.82, 0.2, 0.85, 0.4)
			end
			_G.GameTooltip:AddDoubleLine("Source:", safeStr(deal.source, "Snapshot"), 0.78, 0.78, 0.82, 0.6, 0.82, 1)
			if H.appendSniperBadgeTooltip then H.appendSniperBadgeTooltip(deal, "vendor") end
			_G.GameTooltip:AddLine("Right-Click: Deep Analysis | Shift-Click: Link", 0.65, 0.72, 0.80)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end,
		bindRow = function(row, deal, pal, ps)
			local T = getTheme()
			local name, _, quality, ic = getDealItemVisual(deal)
			local itemCell = row.cells[1]
			H.setTex(itemCell.icon, ic or (T and T.ASSETS and T.ASSETS.icon_coins) or "Interface\\Icons\\INV_Misc_QuestionMark")
			H.setText(itemCell.fs, name)
			setFsColor(itemCell.fs, qualityColorForDeal(quality, pal))
			if H.paintItemBadge then H.paintItemBadge(itemCell, deal, "vendor", pal) end

			H.setText(row.cells[2], formatMoney(H.getVendorAhPrice(deal)))
			setFsColor(row.cells[2], pal.text)

			H.setText(row.cells[3], formatMoney(H.getVendorSell(deal)))
			setFsColor(row.cells[3], pal.textSecondary)

			local pUnit = H.getVendorProfitUnit(deal)
			H.setText(row.cells[4], formatMoney(pUnit, true))
			setFsColor(row.cells[4], pUnit > 0 and pal.accentGreen or pal.accentRed)

			local src = safeStr(deal.source, "Snapshot")
			H.setText(row.cells[5], src)
			setFsColor(row.cells[5], src:lower() == "browse" and (pal.textBlue or pal.accentBlue) or pal.accentPurple)

			local activePs = ps or getActivePurchaseState()
			local btnLabel, variant, enabled, statusLbl = H.vendorActionPresentation(deal, activePs)
			H.paintRowStatusCell(row.cells[6], statusLbl, pal)

			H.setActionBtn(row.cells[7].btn, btnLabel, variant, enabled)
		end,
		onScroll = function(fromSlider)
			if #state.vendorRows > 0 then
				vendorTable:RenderRows(fromSlider)
			elseif state.vendorView then
				state.vendorView.repaintRows()
			end
		end,
	})
	vendorTable.container:SetPoint("TOPLEFT", filterCard, "BOTTOMLEFT", 0, -H.SECTION_GAP)
	vendorTable.container:SetPoint("TOPRIGHT", filterCard, "BOTTOMRIGHT", 0, -H.SECTION_GAP)
	vendorTable.container:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
	vendorTable.container:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

	-- Top bar button handlers
	snapBtn:SetScript("OnClick", function()
		local SE = getSE()
		if not SE then
			state.vendorStatusMsg = "SniperEngine not loaded"
			UI.Refresh("no_engine")
			return
		end
		state.vendorStatusMsg = nil
		if type(SE.ScanSnapshotForVendorDeals) == "function" then
			local cfg = getConfig()
			SE.ScanSnapshotForVendorDeals(nil, {
				vendorMinProfitCopper = cfg.vendorMinProfitCopper,
				minProfitCopper = cfg.vendorMinProfitCopper,
				vendorIncludeCommodities = cfg.vendorIncludeCommodities,
				includeCommodities = cfg.vendorIncludeCommodities,
			})
		end
		UI.Refresh("vendor_snapshot_scan")
	end)
	if snapBtn.HookScript then
		snapBtn:HookScript("OnEnter", function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Scan Snapshot", 1, 1, 1)
			_G.GameTooltip:AddLine("Instant preview of items listed below NPC vendor sell value using the cached snapshot.", 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end)
		snapBtn:HookScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
	end

	browseBtn:SetScript("OnClick", function()
		H.triggerFullBrowseScan("vendorStatusMsg", getConfig(), "vendor")
	end)
	if browseBtn.HookScript then
		browseBtn:HookScript("OnEnter", function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Full AH Browse", 1, 1, 1)
			_G.GameTooltip:AddLine("Sweeps live Auction House pages and collects items priced below NPC vendor sell value.", 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end)
		browseBtn:HookScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
	end

	clearBtn:SetScript("OnClick", function()
		state.vendorStatusMsg = nil
		local SE = getSE()
		if SE and type(SE.ClearVendorDeals) == "function" then
			SE.ClearVendorDeals()
		end
		state.vendorRows = {}
		if vendorTable then vendorTable:ResetScroll() end
		UI.Refresh("vendor_clear")
	end)
	if clearBtn.HookScript then
		clearBtn:HookScript("OnEnter", function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Clear Vendor Snipes", 1, 1, 1)
			_G.GameTooltip:AddLine("Clears the current list of vendor snipe results.", 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end)
		clearBtn:HookScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
	end

	local function syncFilterInputs()
		local cfg = getConfig()
		if filters.minProfit.box and (not filters.minProfit.box.HasFocus or not filters.minProfit.box:HasFocus()) then
			filters.minProfit.box:SetText(formatSilverGoldInput(cfg.vendorMinProfitCopper))
		end
		if filters.includeCommodities.SetChecked then
			filters.includeCommodities:SetChecked(cfg.vendorIncludeCommodities ~= false)
		end
		if filters.autoBrowse.SetChecked then
			filters.autoBrowse:SetChecked(cfg.vendorAutoFromBrowse ~= false)
		end
	end

	local function repaintRows()
		local emptyMsg = hasSnapshotMode()
			and "No vendor snipes found yet. Click [Scan Snapshot] for an instant scan or [Full AH Browse] at the Auction House."
			or "No vendor snipes found yet. Click [Full AH Browse] at the Auction House."
		local SE = getSE()
		if #state.vendorRows == 0 and SE and type(SE.GetVendorDeals) == "function" then
			local ok, raw = pcall(SE.GetVendorDeals)
			if ok and type(raw) == "table" and #raw > 0 then
				emptyMsg = format("%d vendor snipe(s) hidden by current filters (Min Profit / Include Commodities).", #raw)
			end
		end
		vendorTable:Render(state.vendorRows, state.vendorSort, emptyMsg)
	end

	local function refreshVendorView()
		syncVendorSnapshotLayout()
		syncFilterInputs()
		state.vendorRows = H.collectVendorDeals()

		local totalGuaranteed = 0
		local activeCount = 0
		local ps = getActivePurchaseState()
		for _, d in ipairs(state.vendorRows) do
			local step = H.resolveDealStep(d, ps)
			if step ~= "bought" and step ~= "purchased" and step ~= "done"
				and step ~= "gone" and step ~= "unavailable"
				and step ~= "price_up" and step ~= "overpriced" and step ~= "not_profitable" then
				totalGuaranteed = totalGuaranteed + max(0, H.getVendorTotalProfit(d))
				activeCount = activeCount + 1
			end
		end

		local kpiText = activeCount > 0
			and format("Guaranteed: %s (%d)", formatMoney(totalGuaranteed), activeCount)
			or format("Guaranteed: %s", formatMoney(0))
		H.setPill(kpiPill, totalGuaranteed > 0 and "positive" or "neutral", kpiText)

		local pal = getPal()
		local nowT = getNowMono()
		local ms = ns.MarketScan and ns.MarketScan.GetState and ns.MarketScan.GetState()
		local statusText = ""
		local statusColor = pal.textSecondary
		if state.vendorStatusMsg and state.vendorStatusMsg ~= "" and (state.vendorStatusIsError or ((nowT - (state.vendorStatusAt or 0)) < 8)) then
			statusText = state.vendorStatusMsg
			if state.vendorStatusIsError then
				statusColor = pal.accentRed or pal.warning or pal.accentOrange
			elseif state.vendorStatusMsg:find("^Bought ") then
				statusColor = pal.accentGreen
			end
		elseif ms and ms.active then
			statusText = format("Browse scanning page %d...", safeNum(ms.page, 1))
		elseif state.vendorStatusMsg then
			statusText = state.vendorStatusMsg
		elseif not isAtAH() then
			if hasSnapshotMode() then
				statusText = "Snapshot preview mode (open AH to check and buy)"
			else
				statusText = "Open the Auction House to run Full AH Browse"
			end
		end
		state._h.setText(statusFs, statusText)
		setFsColor(statusFs, statusColor)

		vendorTable:Layout()
		repaintRows()
	end

	return {
		frame = view,
		topCard = topCard,
		filterCard = filterCard,
		table = vendorTable,
		snapBtn = snapBtn,
		browseBtn = browseBtn,
		clearBtn = clearBtn,
		kpiPill = kpiPill,
		filters = filters,
		refresh = refreshVendorView,
		repaintRows = repaintRows,
	}
end

---------------------------------------------------------------------------------------------------
-- Sub-View 3: Disenchant Sniper (sniper_de)
---------------------------------------------------------------------------------------------------

local DE_COLUMNS = {
	{ key = "name",          label = "Item",          flex = true, align = "LEFT",   kind = "item",   hint = "Equipment listed below expected Disenchant value. Shift-click to link in chat." },
	{ key = "qty",           label = "Qty",           width = 58,  minWidth = 44, align = "RIGHT",  hint = "Profitable Buy Depth / total listed (4/9 means 4 profitable out of 9 listed; <=N means Check needed for tiers)." },
	{ key = "ahPrice",       label = "AH Price",      width = 82,  align = "RIGHT",  money = true, currencySection = "disenchant", hint = "Cheapest Auction House buyout price per unit." },
	{ key = "deValue",       label = "DE Value",      width = 82,  align = "RIGHT",  money = true, currencySection = "disenchant", hint = "Expected gross Disenchant material value (+20% with AS)." },
	{ key = "profitPerUnit", label = "Profit / Unit", width = 84,  align = "RIGHT",  money = true, moneySigned = true, currencySection = "disenchant", hint = "Expected profit per unit (Effective DE Value - AH Price; applies dynamic 5%/15% AH cut when toggled ON)." },
	{ key = "totalProfit",   label = "Max Profit",    width = 90,  align = "RIGHT",  bold = true, money = true, moneySigned = true, currencySection = "disenchant", hint = "Max potential Buy Depth profit across all profitable listings (Max DE Revenue - Total Buy Cost)." },
	{ key = "yieldSummary",  label = "Expected Mat",  width = 104, minWidth = 74, align = "LEFT",   hint = "Primary expected Disenchant material and drop rate." },
	{ key = "source",        label = "Source",        width = 62,  minWidth = 50, align = "CENTER", hint = "Where the deal was detected on the Auction House." },
	{ key = "status",        label = "Status",        width = 68,  minWidth = 56, align = "CENTER", hint = "Live verification and purchase state." },
	{ key = "actionState",   label = "Action",        width = 84,  minWidth = 72, align = "CENTER", kind = "action", sortable = false, hint = "Left-click: Check -> Buy (PlaceBid). Right-click: Cancel." },
}

do
	local H = state._h
	H.DE_QUALITY_LABELS = DE_QUALITY_LABELS
	H.DE_COLUMNS = DE_COLUMNS
	H.normalizeDEQuality = normalizeDEQuality
	H.nextDEQuality = nextDEQuality
	H.getDEAhPrice = getDEAhPrice
	H.getDEDisplayValue = getDEDisplayValue
	H.getDEEffectiveValue = getDEEffectiveValue
	H.getDEProfitUnit = getDEProfitUnit
	H.getDEProfitableQty = getDEProfitableQty
	H.getDEListedQty = getDEListedQty
	H.getDETotalCost = getDETotalCost
	H.getDETotalRevenue = getDETotalRevenue
	H.getDETotalProfit = getDETotalProfit
	H.formatDEQty = formatDEQty
	H.getDEYieldText = getDEYieldText
	H.collectDEDeals = collectDEDeals
end

local function buildDEView(parent)
	local H = state._h
	local view = CreateFrame("Frame", nil, parent)
	view:SetAllPoints(parent)

	-- 1. Top Action & KPI Card
	local topCard = createSurfaceCard(view, "glass_r10", "cardBg")
	topCard:SetHeight(52)
	topCard:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
	topCard:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)

	local snapBtn = createButton(topCard, "Scan Snapshot", 118, 26, {
		variant = "primary",
		icon = "search",
		iconSize = 12,
		fontSize = 11,
		weight = "semibold",
	})
	snapBtn:SetPoint("LEFT", topCard, "LEFT", 12, 0)
	if snapBtn.HookScript then
		snapBtn:HookScript("OnEnter", function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Scan Snapshot", 1, 1, 1)
			_G.GameTooltip:AddLine("Instant disenchant preview from the cached snapshot using current AS +20% and dynamic AH Cut settings.", 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end)
		snapBtn:HookScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
	end

	local browseBtn = createButton(topCard, "Scan All Equipment", 138, 26, {
		variant = "secondary",
		icon = "refresh",
		iconSize = 12,
		fontSize = 11,
	})
	browseBtn:SetPoint("LEFT", snapBtn, "RIGHT", 6, 0)
	if browseBtn.HookScript then
		browseBtn:HookScript("OnEnter", function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Scan All Equipment", 1, 1, 1)
			_G.GameTooltip:AddLine("Runs a server-filtered AH scan of Weapons & Armor (Green, Blue, Epic) using an ultra-light 2-stage EV pre-filter.", 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end)
		browseBtn:HookScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
	end

	local clearBtn = createButton(topCard, "Clear", 64, 26, {
		variant = "secondary",
		icon = "close",
		iconSize = 10,
		fontSize = 11,
	})
	clearBtn:SetPoint("LEFT", browseBtn, "RIGHT", 6, 0)
	if clearBtn.HookScript then
		clearBtn:HookScript("OnEnter", function(self)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Clear Disenchant Snipes", 1, 1, 1)
			_G.GameTooltip:AddLine("Clears the current list of disenchant snipe results.", 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end)
		clearBtn:HookScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
	end

	local kpiPill = createBadgePill(topCard, format("Est. DE Profit: %s", formatMoney(0, nil, "disenchant")), "positive", { height = 22, fontSize = 11, weight = "semibold" })
	kpiPill.frame:SetPoint("RIGHT", topCard, "RIGHT", -12, 0)

	local statusFs = topCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	statusFs:SetPoint("LEFT", clearBtn, "RIGHT", 10, 0)
	statusFs:SetPoint("RIGHT", kpiPill.frame, "LEFT", -8, 0)
	statusFs:SetJustifyH("LEFT")
	if statusFs.SetJustifyV then statusFs:SetJustifyV("MIDDLE") end
	if statusFs.SetWordWrap then statusFs:SetWordWrap(true) end
	if statusFs.SetMaxLines then statusFs:SetMaxLines(2) end
	applyFont(statusFs, 11, "regular")
	registerThemedFs(statusFs, "textSecondary")
	statusFs:SetText("")

	local deTopCompact = false
	local function layoutDETopCard()
		local showSnap = hasSnapshotMode()
		local topW = (topCard.GetWidth and topCard:GetWidth()) or 0
		if topW <= 0 and view.GetWidth then topW = view:GetWidth() or 0 end
		local compact = (topW > 0 and topW < 740)
		deTopCompact = compact
		topCard:SetHeight(compact and 64 or 52)
		if showSnap then
			snapBtn:Show()
			if snapBtn.SetVariant then snapBtn:SetVariant("primary") end
			if snapBtn.ClearAllPoints then snapBtn:ClearAllPoints() end
			if compact then
				snapBtn:SetPoint("TOPLEFT", topCard, "TOPLEFT", 12, -8)
			else
				snapBtn:SetPoint("LEFT", topCard, "LEFT", 12, 0)
			end
			if browseBtn.ClearAllPoints then browseBtn:ClearAllPoints() end
			browseBtn:SetPoint("LEFT", snapBtn, "RIGHT", compact and 4 or 6, 0)
			if browseBtn.SetVariant then browseBtn:SetVariant("secondary") end
		else
			snapBtn:Hide()
			if browseBtn.ClearAllPoints then browseBtn:ClearAllPoints() end
			if compact then
				browseBtn:SetPoint("TOPLEFT", topCard, "TOPLEFT", 12, -8)
			else
				browseBtn:SetPoint("LEFT", topCard, "LEFT", 12, 0)
			end
			if browseBtn.SetVariant then browseBtn:SetVariant("primary") end
		end
		if clearBtn.ClearAllPoints then clearBtn:ClearAllPoints() end
		clearBtn:SetPoint("LEFT", browseBtn, "RIGHT", compact and 4 or 6, 0)
		if kpiPill and kpiPill.frame and kpiPill.frame.ClearAllPoints then
			kpiPill.frame:ClearAllPoints()
			if compact then
				kpiPill.frame:SetPoint("TOPRIGHT", topCard, "TOPRIGHT", -12, -10)
			else
				kpiPill.frame:SetPoint("RIGHT", topCard, "RIGHT", -12, 0)
			end
		end
		if statusFs and statusFs.ClearAllPoints then
			statusFs:ClearAllPoints()
			if compact then
				statusFs:SetPoint("BOTTOMLEFT", topCard, "BOTTOMLEFT", 12, 8)
				statusFs:SetPoint("BOTTOMRIGHT", topCard, "BOTTOMRIGHT", -12, 8)
			else
				statusFs:SetPoint("LEFT", clearBtn, "RIGHT", 10, 0)
				statusFs:SetPoint("RIGHT", kpiPill.frame, "LEFT", -8, 0)
			end
		end
	end

	layoutDETopCard()
	if topCard.HookScript then
		topCard:HookScript("OnSizeChanged", layoutDETopCard)
	end

	-- 2. Filter Strip Card
	local filterCard = createSurfaceCard(view, "glass_r10", "cardBg")
	filterCard:SetHeight(38)
	filterCard:SetPoint("TOPLEFT", topCard, "BOTTOMLEFT", 0, -H.SECTION_GAP)
	filterCard:SetPoint("TOPRIGHT", topCard, "BOTTOMRIGHT", 0, -H.SECTION_GAP)

	local filters = {}
	local deTable
	local function refreshAfterFilter()
		if deTable then deTable:ResetScroll() end
		if UI.IsShown() then UI.Refresh("de_filter_changed") end
	end

	filters.minProfit = createNumericField(filterCard, "Min Profit (s/g)", 64, "Minimum expected disenchant profit per unit. Examples: 50s, 2g, 1g 50s, or bare silver (50).", function(txt, box)
		local parsed = parseSilverGoldInput(txt)
		if parsed ~= nil then
			updateConfig("deMinProfitCopper", parsed)
			box:SetText(formatSilverGoldInput(parsed))
			local SE = getSE()
			if SE and type(SE.RefreshDEDealsFromCache) == "function" then
				SE.RefreshDEDealsFromCache()
			end
			refreshAfterFilter()
		else
			box:SetText(formatSilverGoldInput(getConfig().deMinProfitCopper))
		end
	end)
	filters.minProfit.wrap:SetPoint("LEFT", filterCard, "LEFT", 12, 0)

	filters.useAS = createToggleField(filterCard, "AS +20%", "Apply Arcane Salvager +20% expected extra yield on variable-range disenchant drops (not fixed 1x drops).", function(on)
		updateConfig("deUseArcaneSalvager", on)
		local SE = getSE()
		if SE and type(SE.RefreshDEDealsFromCache) == "function" then
			local cfg = getConfig()
			SE.RefreshDEDealsFromCache(nil, {
				deUseArcaneSalvager = on,
				useArcaneSalvager = on,
				deApplyAHCut = cfg.deApplyAHCut ~= false,
				applyAHCut = cfg.deApplyAHCut ~= false,
			})
		end
		refreshAfterFilter()
	end)
	filters.useAS:SetPoint("LEFT", filters.minProfit.wrap, "RIGHT", 14, 0)

	filters.applyAHCut = createToggleField(filterCard, format("%d%% AH Cut", floor(getDynamicDECut() * 100 + 0.5)), "Deduct the active Auction House fee (5% Faction / 15% Neutral) from expected DE material value when calculating Profit / Unit and Max Profit. AH Price and DE Value stay raw.", function(on)
		updateConfig("deApplyAHCut", on)
		local SE = getSE()
		if SE and type(SE.RefreshDEDealsFromCache) == "function" then
			local cfg = getConfig()
			SE.RefreshDEDealsFromCache(nil, {
				deUseArcaneSalvager = cfg.deUseArcaneSalvager == true,
				useArcaneSalvager = cfg.deUseArcaneSalvager == true,
				deApplyAHCut = on,
				applyAHCut = on,
			})
		end
		refreshAfterFilter()
	end)
	filters.applyAHCut:SetPoint("LEFT", filters.useAS.label, "RIGHT", 14, 0)

	local qualLbl = filterCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	qualLbl:SetPoint("LEFT", filters.applyAHCut.label, "RIGHT", 16, 0)
	qualLbl:SetJustifyH("LEFT")
	if qualLbl.SetWordWrap then qualLbl:SetWordWrap(false) end
	applyFont(qualLbl, 11, "regular")
	qualLbl:SetText("Quality")
	registerThemedFs(qualLbl, "textSecondary")

	local qualBtn = createButton(filterCard, H.DE_QUALITY_LABELS.all, 102, 22, {
		variant = "secondary",
		pill = false,
		border = true,
		fontSize = 11,
		weight = "semibold",
	})
	qualBtn:SetPoint("LEFT", qualLbl, "RIGHT", 6, 0)
	qualBtn:SetScript("OnClick", function()
		local cur = H.normalizeDEQuality(getConfig().deQualityFilter)
		updateConfig("deQualityFilter", H.nextDEQuality(cur))
		refreshAfterFilter()
	end)
	if qualBtn.HookScript then
		qualBtn:HookScript("OnEnter", function(self)
			if not _G.GameTooltip then return end
			local cur = H.normalizeDEQuality(getConfig().deQualityFilter)
			_G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Equipment Quality Filter: " .. (H.DE_QUALITY_LABELS[cur] or H.DE_QUALITY_LABELS.all), 1, 1, 1)
			_G.GameTooltip:AddLine("Click to cycle: All (Green+) -> Green Only -> Blue Only -> Epic Only.", 0.85, 0.85, 0.90, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end)
		qualBtn:HookScript("OnLeave", function()
			if _G.GameTooltip then _G.GameTooltip:Hide() end
		end)
	end
	filters.qualBtn = qualBtn

	filters.autoBrowse = createToggleField(filterCard, "Auto-browse", "Automatically capture disenchant snipes during every MarketScan AH browse.", function(on)
		updateConfig("deAutoFromBrowse", on)
		refreshAfterFilter()
	end)
	filters.autoBrowse:SetPoint("LEFT", qualBtn, "RIGHT", 14, 0)

	local function layoutDEFilterCard()
		local fcW = (filterCard.GetWidth and filterCard:GetWidth()) or 0
		if fcW <= 0 and view.GetWidth then fcW = view:GetWidth() or 0 end
		local wrap2 = (fcW > 0 and fcW < 740)
		filterCard:SetHeight(wrap2 and 64 or 38)
		filters.minProfit.wrap:ClearAllPoints()
		filters.useAS:ClearAllPoints()
		filters.applyAHCut:ClearAllPoints()
		qualLbl:ClearAllPoints()
		qualBtn:ClearAllPoints()
		filters.autoBrowse:ClearAllPoints()
		if wrap2 then
			filters.minProfit.wrap:SetPoint("TOPLEFT", filterCard, "TOPLEFT", 12, -8)
			filters.useAS:SetPoint("LEFT", filters.minProfit.wrap, "RIGHT", 12, 0)
			filters.applyAHCut:SetPoint("LEFT", filters.useAS.label, "RIGHT", 12, 0)
			qualLbl:SetPoint("TOPLEFT", filterCard, "TOPLEFT", 12, -40)
			qualBtn:SetPoint("LEFT", qualLbl, "RIGHT", 6, 0)
			filters.autoBrowse:SetPoint("LEFT", qualBtn, "RIGHT", 14, 0)
		else
			filters.minProfit.wrap:SetPoint("LEFT", filterCard, "LEFT", 12, 0)
			filters.useAS:SetPoint("LEFT", filters.minProfit.wrap, "RIGHT", 14, 0)
			filters.applyAHCut:SetPoint("LEFT", filters.useAS.label, "RIGHT", 14, 0)
			qualLbl:SetPoint("LEFT", filters.applyAHCut.label, "RIGHT", 16, 0)
			qualBtn:SetPoint("LEFT", qualLbl, "RIGHT", 6, 0)
			filters.autoBrowse:SetPoint("LEFT", qualBtn, "RIGHT", 14, 0)
		end
	end
	layoutDEFilterCard()
	if filterCard.HookScript then
		filterCard:HookScript("OnSizeChanged", layoutDEFilterCard)
	end

	-- 3. Sortable Deals Table
	deTable = createPooledTable(view, H.DE_COLUMNS, {
		onHeaderClick = function(colKey)
			if state.deSort.col == colKey then
				state.deSort.asc = not state.deSort.asc
			else
				state.deSort.col = colKey
				state.deSort.asc = (colKey == "name" or colKey == "ahPrice" or colKey == "source" or colKey == "yieldSummary")
			end
			if deTable then deTable:ResetScroll() end
			UI.Refresh("de_sort")
		end,
		onRowClick = function(deal, mouseButton)
			if mouseButton == "RightButton" then
				openSniperDeepAnalysis(deal)
			end
		end,
		-- Strictly synchronous OnClick invocation for protected AH calls!
		onActionClick = function(deal, mouseButton, _, btn)
			local SE = getSE()
			if not SE then
				state.deStatusMsg = "SniperEngine not loaded"
				state.deStatusIsError = true
				state.deStatusAt = getNowMono()
				UI.Refresh("no_engine")
				return
			end
			local preSerial = state.refreshSerial or 0
			local okAct, errCode
			if mouseButton == "RightButton" then
				local cancelled = false
				if type(SE.HandleDEAction) == "function" then
					cancelled = (SE.HandleDEAction(deal, "cancel") ~= false)
				elseif type(SE.CancelActivePurchase) == "function" then
					cancelled = (SE.CancelActivePurchase("Cancelled by user.") ~= false)
				end
				if cancelled and (not state.deStatusMsg or state.deStatusMsg == "") then
					state.deStatusMsg = "Cancelled."
					state.deStatusIsError = false
					state.deStatusAt = getNowMono()
				end
			else
				state.deStatusMsg = nil
				state.deStatusIsError = false
				state.deStatusAt = 0
				if type(SE.HandleDEAction) == "function" then
					local act = (btn and (btn._lastText == "Check" or (btn.GetText and btn:GetText() == "Check")) and deal.status == "ready_to_buy") and "check" or nil
					okAct, errCode = SE.HandleDEAction(deal, act)
					if okAct == false then
						local engMsg = (type(SE.scan) == "table" and safeStr(SE.scan.statusText, "")) or ""
						local _, fullMsg = describeBlockedReason(errCode, engMsg)
						state.deStatusMsg = fullMsg
						state.deStatusIsError = true
						state.deStatusAt = getNowMono()
					elseif not state.deStatusMsg then
						local engMsg = (type(SE.scan) == "table" and safeStr(SE.scan.statusText, "")) or ""
						if engMsg ~= "" and engMsg:lower() ~= "idle" then
							state.deStatusMsg = engMsg
							state.deStatusIsError = false
							state.deStatusAt = getNowMono()
						end
					end
				end
			end
			if okAct == false or (state.refreshSerial or 0) == preSerial then
				UI.Refresh("de_action")
			end
		end,
		onActionTooltip = function(owner, deal)
			if not _G.GameTooltip then return end
			local ps = getActivePurchaseState()
			local lbl, _, _, statusLbl = vendorActionPresentation(deal, ps)
			_G.GameTooltip:SetOwner(owner, "ANCHOR_TOP")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Disenchant Action: " .. lbl, 1, 1, 1)
			if statusLbl == "Verified" then
				_G.GameTooltip:AddLine("Verified live auctionID + itemLink DE value. Click Buy to PlaceBid.", 0.30, 0.85, 0.45, true)
			else
				_G.GameTooltip:AddLine("Click Check to verify live buyout and exact itemLink DE value before buying.", 0.85, 0.85, 0.90, true)
			end
			_G.GameTooltip:AddLine("Right-click: Cancel pending check.", 0.70, 0.70, 0.76, true)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end,
		onRowTooltip = function(owner, deal)
			if not _G.GameTooltip then return end
			_G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
			_G.GameTooltip:ClearLines()
			local id = safeNum(deal.itemID, 0)
			local name, link = getDealItemVisual(deal)
			if link and _G.GameTooltip.SetHyperlink then
				pcall(_G.GameTooltip.SetHyperlink, _G.GameTooltip, link)
			elseif id > 0 and _G.GameTooltip.SetItemByID then
				pcall(_G.GameTooltip.SetItemByID, _G.GameTooltip, id)
			else
				_G.GameTooltip:AddLine(name, 1, 1, 1)
			end
			local cfg = getConfig()
			local useAS = (cfg.deUseArcaneSalvager == true)
			local applyAHCut = (cfg.deApplyAHCut ~= false)
			local ahP = H.getDEAhPrice(deal)
			local deGrossVal = H.getDEDisplayValue(deal, useAS)
			local deEffVal = H.getDEEffectiveValue(deal, useAS, applyAHCut)
			local pUnit = H.getDEProfitUnit(deal, useAS, applyAHCut)
			local roi = ahP > 0 and ((pUnit / ahP) * 100) or 0
			local profQty = H.getDEProfitableQty(deal)
			local listedQty = H.getDEListedQty(deal)
			local totCost = H.getDETotalCost(deal)
			local totRev = H.getDETotalRevenue(deal, useAS, applyAHCut)
			local totProfit = H.getDETotalProfit(deal, useAS, applyAHCut)
			local totRoi = totCost > 0 and ((totProfit / totCost) * 100) or 0
			local bd = type(deal.deBreakdown) == "table" and deal.deBreakdown or nil
			local clsName = safeStr(deal.className or (bd and bd.className), "")
			local ilvlVal = safeNum(deal.ilvl or (bd and bd.ilvl), 0)
			_G.GameTooltip:AddLine(" ")
			if clsName ~= "" and ilvlVal > 0 then
				_G.GameTooltip:AddLine(format("Class: %s | ilvl %d", clsName, floor(ilvlVal)), 0.78, 0.84, 0.92)
			elseif clsName ~= "" then
				_G.GameTooltip:AddLine("Class: " .. clsName, 0.78, 0.84, 0.92)
			elseif ilvlVal > 0 then
				_G.GameTooltip:AddLine(format("ilvl %d", floor(ilvlVal)), 0.78, 0.84, 0.92)
			end
			if deal.isEstimated == true or (bd and bd.isEstimated == true) then
				local estReason = safeStr(deal.estimateReason or (bd and bd.estimateReason), "")
				local note = (estReason ~= "") and ("Note: Estimated DE bracket (" .. estReason .. ")") or "Note: Estimated DE bracket"
				_G.GameTooltip:AddLine(note, 1.0, 0.72, 0.22, true)
			end
			_G.GameTooltip:AddDoubleLine("AH Buyout:", formatMoney(ahP, nil, "disenchant"), 0.78, 0.78, 0.82, 1, 1, 1)
			_G.GameTooltip:AddDoubleLine(
				useAS and "Expected DE Value (AS +20%) (Gross):" or "Expected DE Value (Gross):",
				formatMoney(deGrossVal, nil, "disenchant"),
				0.78, 0.78, 0.82, 1, 0.82, 0.2
			)
			local cutRate = getDynamicDECut(deal)
			local cutPct = floor(cutRate * 100 + 0.5)
			local netMult = max(0.01, 1 - cutRate)
			if applyAHCut then
				_G.GameTooltip:AddDoubleLine(
					useAS and format("Expected DE Revenue (-%d%% AH, AS +20%%):", cutPct) or format("Expected DE Revenue (-%d%% AH):", cutPct),
					formatMoney(deEffVal, nil, "disenchant"),
					0.78, 0.78, 0.82, 0.95, 0.76, 0.25
				)
			else
				_G.GameTooltip:AddDoubleLine(
					"AH Cut:",
					"Off (using gross mats)",
					0.78, 0.78, 0.82, 0.65, 0.90, 1.0
				)
			end
			_G.GameTooltip:AddDoubleLine("Expected Profit / Unit:", format("%s (%s ROI)", formatMoney(pUnit, true, "disenchant"), formatPercent(roi)), 0.78, 0.78, 0.82, 0.2, 0.85, 0.4)
			if deal.depthVerified == true then
				_G.GameTooltip:AddDoubleLine("Buy Depth (Qty):", format("%d profitable / %d listed", profQty, listedQty), 0.78, 0.78, 0.82, 0.65, 0.90, 1.0)
			else
				_G.GameTooltip:AddDoubleLine("Buy Depth (Qty):", format("Up to %d listed (click Check for exact listings)", listedQty), 0.78, 0.78, 0.82, 0.95, 0.82, 0.35)
			end
			_G.GameTooltip:AddDoubleLine("Total Buy Cost:", formatMoney(totCost, nil, "disenchant"), 0.78, 0.78, 0.82, 1, 1, 1)
			_G.GameTooltip:AddDoubleLine("Max DE Revenue:", formatMoney(totRev, nil, "disenchant"), 0.78, 0.78, 0.82, 1, 0.82, 0.2)
			_G.GameTooltip:AddDoubleLine("Max Total Profit:", format("%s (%s ROI)", formatMoney(totProfit, true, "disenchant"), formatPercent(totRoi)), 0.78, 0.78, 0.82, 0.2, 0.92, 0.45)
			if type(deal.moatTiers) == "table" and #deal.moatTiers > 0 then
				_G.GameTooltip:AddLine("Profitable Price Tiers:", 0.78, 0.78, 0.82)
				local shownT = min(#deal.moatTiers, 5)
				for idx = 1, shownT do
					local t = deal.moatTiers[idx]
					if type(t) == "table" then
						_G.GameTooltip:AddDoubleLine(
							format("  %dx @ %s", safeNum(t.qty, 1), formatMoney(safeNum(t.price, 0), nil, "disenchant")),
							format("+%s/u", formatMoney(safeNum(t.profitPerUnit, 0), nil, "disenchant")),
							0.70, 0.85, 1.0, 0.25, 0.88, 0.45
						)
					end
				end
			end
			if safeNum(deal.wallPrice) and safeNum(deal.wallPrice) > 0 then
				_G.GameTooltip:AddDoubleLine("Next Wall:", formatMoney(deal.wallPrice, nil, "disenchant"), 0.78, 0.78, 0.82, 0.95, 0.55, 0.25)
			end
			if bd and type(bd.outcomes) == "table" and #bd.outcomes > 0 then
				_G.GameTooltip:AddLine("Expected Disenchant Materials:", 0.78, 0.78, 0.82)
				local asMult = useAS and (1 + (ns.DE_ARCANE_SALVAGER_BONUS or 0.20)) or 1
				local shownOut = min(#bd.outcomes, 5)
				for idx = 1, shownOut do
					local o = bd.outcomes[idx]
					if type(o) == "table" then
						local eligible
						if o.asEligible ~= nil then
							eligible = (o.asEligible == true)
						else
							eligible = (o.minAmount == nil and o.maxAmount == nil) or ((o.maxAmount or 0) > (o.minAmount or 0))
						end
						local rowMult = eligible and asMult or 1
						local dispAmt = o.amountOfMats
						if useAS then
							if o.asAmountOfMats ~= nil then
								dispAmt = o.asAmountOfMats
							elseif eligible and o.amountOfMats ~= nil then
								dispAmt = o.amountOfMats * asMult
							end
						end
						local pctTxt = (ns.FormatDEChancePct and ns.FormatDEChancePct(o.matRate)) or format("%.0f", (o.matRate or 0) * 100)
						local amtTxt = (ns.FormatDEAmount and ns.FormatDEAmount(dispAmt)) or format("%.2f", dispAmt or 0)
						local baseEv
						if applyAHCut then
							baseEv = o.evNetRounded or (o.evNet and floor(o.evNet + 0.5)) or (o.evGross and floor(o.evGross * netMult + 0.5)) or 0
						else
							baseEv = (o.evGross and floor(o.evGross + 0.5))
								or (o.evNetRounded and floor((o.evNetRounded / netMult) + 0.5))
								or (o.evNet and floor((o.evNet / netMult) + 0.5))
								or 0
						end
						local dispEv
						if applyAHCut then
							dispEv = useAS and (o.evAsNetRounded or floor(baseEv * rowMult + 0.5)) or baseEv
						else
							dispEv = useAS and (o.evAsGrossRounded or floor(baseEv * rowMult + 0.5)) or baseEv
						end
						_G.GameTooltip:AddDoubleLine(
							format("  %s%% %s (x%s)", tostring(pctTxt), tostring(o.name or "Mat"), tostring(amtTxt)),
							formatMoney(dispEv, nil, "disenchant"),
							0.70, 0.85, 1.0, 1, 1, 1
						)
					end
				end
				if bd.learnedBlended then
					_G.GameTooltip:AddLine(format("Includes Live DE Learner data (%d casts)", safeNum(bd.learnedCasts, 0)), 0.55, 0.90, 0.65)
				end
			end
			_G.GameTooltip:AddDoubleLine("Source:", safeStr(deal.source, "Snapshot"), 0.78, 0.78, 0.82, 0.6, 0.82, 1)
			if H.appendSniperBadgeTooltip then H.appendSniperBadgeTooltip(deal, "de") end
			_G.GameTooltip:AddLine("Right-Click: Deep Analysis | Shift-Click: Link", 0.65, 0.72, 0.80)
			UI._liftTooltip()
			_G.GameTooltip:Show()
		end,
		bindRow = function(row, deal, pal, ps, cfg)
			local T = getTheme()
			local activeCfg = cfg or getConfig()
			local useAS = (activeCfg.deUseArcaneSalvager == true)
			local applyAHCut = (activeCfg.deApplyAHCut ~= false)
			local name, _, quality, ic = getDealItemVisual(deal)
			local itemCell = row.cells[1]
			state._h.setTex(itemCell.icon, ic or (T and T.ASSETS and T.ASSETS.icon_star) or "Interface\\Icons\\INV_Misc_QuestionMark")
			state._h.setText(itemCell.fs, name)
			setFsColor(itemCell.fs, qualityColorForDeal(quality, pal))
			if H.paintItemBadge then H.paintItemBadge(itemCell, deal, "de", pal) end

			local profQty = H.getDEProfitableQty(deal)
			state._h.setText(row.cells[2], H.formatDEQty(deal))
			setFsColor(row.cells[2], (deal.depthVerified == true and profQty > 1) and (pal.accentBlue or pal.textBlue or pal.text) or pal.textSecondary)

			state._h.setText(row.cells[3], formatMoney(H.getDEAhPrice(deal), nil, "disenchant"))
			setFsColor(row.cells[3], pal.text)

			state._h.setText(row.cells[4], formatMoney(H.getDEDisplayValue(deal, useAS), nil, "disenchant"))
			setFsColor(row.cells[4], pal.textSecondary)

			local pUnit = H.getDEProfitUnit(deal, useAS, applyAHCut)
			state._h.setText(row.cells[5], formatMoney(pUnit, true, "disenchant"))
			setFsColor(row.cells[5], pUnit > 0 and pal.accentGreen or pal.accentRed)

			local maxProf = H.getDETotalProfit(deal, useAS, applyAHCut)
			state._h.setText(row.cells[6], formatMoney(maxProf, true, "disenchant"))
			setFsColor(row.cells[6], maxProf > 0 and pal.accentGreen or pal.accentRed)

			state._h.setText(row.cells[7], H.getDEYieldText(deal))
			setFsColor(row.cells[7], pal.textSecondary)

			local src = safeStr(deal.source, "Snapshot")
			state._h.setText(row.cells[8], src)
			setFsColor(row.cells[8], src:lower() == "browse" and (pal.textBlue or pal.accentBlue) or pal.accentPurple)

			local activePs = ps or getActivePurchaseState()
			local btnLabel, variant, enabled, statusLbl = vendorActionPresentation(deal, activePs)
			H.paintRowStatusCell(row.cells[9], statusLbl, pal)

			state._h.setActionBtn(row.cells[10].btn, btnLabel, variant, enabled)
		end,
		onScroll = function(fromSlider)
			if #state.deRows > 0 then
				deTable:RenderRows(fromSlider)
			elseif state.deView then
				state.deView.repaintRows()
			end
		end,
	})
	deTable.container:SetPoint("TOPLEFT", filterCard, "BOTTOMLEFT", 0, -H.SECTION_GAP)
	deTable.container:SetPoint("TOPRIGHT", filterCard, "BOTTOMRIGHT", 0, -H.SECTION_GAP)
	deTable.container:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 0, 0)
	deTable.container:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)

	-- Top bar button handlers
	snapBtn:SetScript("OnClick", function()
		local SE = getSE()
		if not SE then
			state.deStatusMsg = "SniperEngine not loaded"
			state.deStatusIsError = true
			state.deStatusAt = getNowMono()
			UI.Refresh("no_engine")
			return
		end
		state.deStatusMsg = nil
		state.deStatusIsError = false
		state.deStatusAt = 0
		state._deMatWarnAt = nil
		if type(SE.ScanSnapshotForDEDeals) == "function" then
			local cfg = getConfig()
			SE.ScanSnapshotForDEDeals(nil, {
				deMinProfitCopper = cfg.deMinProfitCopper,
				minProfitCopper = cfg.deMinProfitCopper,
				deUseArcaneSalvager = cfg.deUseArcaneSalvager,
				useArcaneSalvager = cfg.deUseArcaneSalvager,
				deApplyAHCut = cfg.deApplyAHCut ~= false,
				applyAHCut = cfg.deApplyAHCut ~= false,
			})
		end
		UI.Refresh("de_snapshot_scan")
	end)

	browseBtn:SetScript("OnClick", function()
		local SE = getSE()
		if SE and type(SE.StartDEEquipmentBrowseScan) == "function" then
			local okStart, errCode = SE.StartDEEquipmentBrowseScan(getConfig())
			if okStart == false then
				local engMsg = (type(SE.scan) == "table" and safeStr(SE.scan.statusText, "")) or ""
				local _, fullMsg = describeBlockedReason(errCode, engMsg)
				state.deStatusMsg = fullMsg
				state.deStatusIsError = true
				state.deStatusAt = getNowMono()
			else
				state.deStatusMsg = "Scanning all AH equipment..."
				state.deStatusIsError = false
				state.deStatusAt = 0
			end
			UI.Refresh("de_equipment_browse_scan")
			return
		end
		H.triggerFullBrowseScan("deStatusMsg", getConfig(), "de")
	end)

	clearBtn:SetScript("OnClick", function()
		state.deStatusMsg = nil
		state.deStatusIsError = false
		state.deStatusAt = 0
		local SE = getSE()
		if SE and type(SE.ClearDEDeals) == "function" then
			SE.ClearDEDeals()
		end
		state.deRows = {}
		if deTable then deTable:ResetScroll() end
		UI.Refresh("de_clear")
	end)

	local function syncFilterInputs()
		local cfg = getConfig()
		if filters.minProfit.box and (not filters.minProfit.box.HasFocus or not filters.minProfit.box:HasFocus()) then
			filters.minProfit.box:SetText(formatSilverGoldInput(cfg.deMinProfitCopper))
		end
		if filters.useAS.SetChecked then
			filters.useAS:SetChecked(cfg.deUseArcaneSalvager == true)
		end
		if filters.applyAHCut and filters.applyAHCut.SetChecked then
			filters.applyAHCut:SetChecked(cfg.deApplyAHCut ~= false)
		end
		if filters.applyAHCut and filters.applyAHCut.label then
			state._h.setText(filters.applyAHCut.label, format("%d%% AH Cut", floor(getDynamicDECut() * 100 + 0.5)))
		end
		if filters.qualBtn then
			local qKey = H.normalizeDEQuality(cfg.deQualityFilter)
			filters.qualBtn:SetText(H.DE_QUALITY_LABELS[qKey] or H.DE_QUALITY_LABELS.all)
			if filters.qualBtn.SetVariant then
				filters.qualBtn:SetVariant("secondary")
			end
			if filters.qualBtn.SetActive then
				filters.qualBtn:SetActive(qKey ~= "all")
			end
		end
		if filters.autoBrowse.SetChecked then
			filters.autoBrowse:SetChecked(cfg.deAutoFromBrowse ~= false)
		end
	end

	local function repaintRows()
		local emptyMsg = hasSnapshotMode()
			and "No disenchant snipes found yet. Click [Scan Snapshot] for an instant scan or [Scan All Equipment] at the Auction House."
			or "No disenchant snipes found yet. Click [Scan All Equipment] at the Auction House."
		local SE = getSE()
		if #state.deRows == 0 and SE and type(SE.GetDEDeals) == "function" then
			local ok, raw = pcall(SE.GetDEDeals)
			if ok and type(raw) == "table" and #raw > 0 then
				emptyMsg = format("%d disenchant snipe(s) hidden by current filters (Min Profit / Quality).", #raw)
			end
		end
		deTable:Render(state.deRows, state.deSort, emptyMsg)
	end

	local function refreshDEView()
		layoutDETopCard()
		layoutDEFilterCard()
		syncFilterInputs()
		state.deRows = H.collectDEDeals()

		local cfg = getConfig()
		local useAS = (cfg.deUseArcaneSalvager == true)
		local applyAHCut = (cfg.deApplyAHCut ~= false)
		local totalProfit = 0
		local activeCount = 0
		local totalUnits = 0
		local ps = getActivePurchaseState()
		for _, d in ipairs(state.deRows) do
			local step = H.resolveDealStep(d, ps)
			if step ~= "bought" and step ~= "purchased" and step ~= "done"
				and step ~= "gone" and step ~= "unavailable"
				and step ~= "price_up" and step ~= "overpriced" and step ~= "not_profitable" then
				totalProfit = totalProfit + max(0, H.getDETotalProfit(d, useAS, applyAHCut))
				totalUnits = totalUnits + H.getDEProfitableQty(d)
				activeCount = activeCount + 1
			end
		end

		local kpiText
		if deTopCompact then
			kpiText = activeCount > 0
				and format("DE: %s (%d items, %d units)", formatMoney(totalProfit, nil, "disenchant"), activeCount, totalUnits)
				or format("DE: %s", formatMoney(0, nil, "disenchant"))
		else
			kpiText = activeCount > 0
				and format("Est. DE Profit: %s (%d items, %d units)", formatMoney(totalProfit, nil, "disenchant"), activeCount, totalUnits)
				or format("Est. DE Profit: %s", formatMoney(0, nil, "disenchant"))
		end
		state._h.setPill(kpiPill, totalProfit > 0 and "positive" or "neutral", kpiText)

		local SE = getSE()
		local deStats = (SE and type(SE.GetDEScanStats) == "function") and SE.GetDEScanStats() or nil
		local nowT = getNowMono()
		if state._deMatWarnAt == nil or (nowT - state._deMatWarnAt) >= 2.0 then
			local mw = ""
			if type(ns.GetDEMaterialPriceCoverage) == "function" then
				local activeEcon = (type(ns.DetectActiveEconomy) == "function") and ns.DetectActiveEconomy() or nil
				local okCov, cov = pcall(ns.GetDEMaterialPriceCoverage, activeEcon)
				if okCov and type(cov) == "table" and safeNum(cov.missing, 0) > 0 then
					mw = format(" (%d/%d DE mats unpriced)", floor(safeNum(cov.missing, 0)), floor(safeNum(cov.total, 24)))
				end
			end
			state._deMatWarn = mw
			state._deMatWarnAt = nowT
		end
		local matWarn = state._deMatWarn or ""

		local statsText = nil
		if deStats and (safeNum(deStats.equipScanned, 0) > 0 or safeNum(deStats.uncachedPending, 0) > 0 or safeNum(deStats.profitable, 0) > 0) then
			statsText = format(
				"Scanned %s equip | %d profitable | %d uncached%s",
				formatInt(safeNum(deStats.equipScanned, 0)),
				floor(safeNum(deStats.profitable, 0)),
				floor(safeNum(deStats.uncachedPending, 0)),
				matWarn
			)
		end

		local pal = getPal()
		local ms = ns.MarketScan and ns.MarketScan.GetState and ns.MarketScan.GetState()
		local hasActiveDEOp = SE and (
			(type(SE.pendingCheck) == "table" and SE.pendingCheck.mode == "de")
			or (type(SE.purchase) == "table" and SE.purchase.mode == "de")
		)
		local isGenericScanMsg = state.deStatusMsg and (
			state.deStatusMsg == "Scanning all AH equipment..."
			or state.deStatusMsg == "Scanning all AH equipment for disenchant deals..."
			or state.deStatusMsg == "Scanning AH Browse..."
			or state.deStatusMsg:find("^Disenchant snapshot scan:") ~= nil
		)
		local hasRecentDEFeedback = (state.deStatusMsg and state.deStatusMsg ~= "" and not isGenericScanMsg)
			and (state.deStatusIsError == true or ((nowT - (state.deStatusAt or 0)) < 8))

		local statusText = ""
		local statusColor = pal.textSecondary
		if hasActiveDEOp then
			local activeMsg = (state.deStatusMsg and state.deStatusMsg ~= "" and not isGenericScanMsg) and state.deStatusMsg
				or (type(SE.scan) == "table" and safeStr(SE.scan.statusText, ""))
				or ""
			if activeMsg == "" or activeMsg:lower() == "idle" then
				activeMsg = (type(SE.purchase) == "table" and SE.purchase.mode == "de")
					and "Submitting buyout..."
					or "Checking live Auction House listing..."
			end
			statusText = activeMsg
			statusColor = state.deStatusIsError and (pal.accentRed or pal.warning or pal.accentOrange) or (pal.textBlue or pal.accentBlue)
		elseif hasRecentDEFeedback then
			statusText = (state.deStatusIsError or state.deStatusMsg:find("^Bought ")) and state.deStatusMsg or (state.deStatusMsg .. matWarn)
			if state.deStatusIsError then
				statusColor = pal.accentRed or pal.warning or pal.accentOrange
			elseif state.deStatusMsg:find("^Bought ") then
				statusColor = pal.accentGreen
			end
		elseif ms and ms.active then
			if deStats and safeNum(deStats.equipScanned, 0) > 0 then
				statusText = format(
					"Page %d | Scanned %s equip | %d profitable | %d uncached%s",
					safeNum(ms.page, 1),
					formatInt(safeNum(deStats.equipScanned, 0)),
					floor(safeNum(deStats.profitable, 0)),
					floor(safeNum(deStats.uncachedPending, 0)),
					matWarn
				)
			else
				statusText = format("Browse scanning page %d...%s", safeNum(ms.page, 1), matWarn)
			end
		elseif state.deStatusMsg then
			if statsText and isGenericScanMsg then
				statusText = statsText
			else
				statusText = (state.deStatusIsError or state.deStatusMsg:find("^Bought ")) and state.deStatusMsg or (state.deStatusMsg .. matWarn)
				if state.deStatusIsError then
					statusColor = pal.accentRed or pal.warning or pal.accentOrange
				elseif state.deStatusMsg:find("^Bought ") then
					statusColor = pal.accentGreen
				end
			end
		elseif statsText then
			statusText = statsText
		elseif not isAtAH() then
			if hasSnapshotMode() then
				statusText = "Snapshot preview mode (open AH to check and buy)" .. matWarn
			else
				statusText = "Open the Auction House to run Scan All Equipment" .. matWarn
			end
		else
			statusText = matWarn ~= "" and matWarn:gsub("^ ", "") or ""
		end
		state._h.setText(statusFs, statusText)
		setFsColor(statusFs, statusColor)

		deTable:Layout()
		repaintRows()
	end

	return {
		frame = view,
		topCard = topCard,
		filterCard = filterCard,
		table = deTable,
		snapBtn = snapBtn,
		browseBtn = browseBtn,
		clearBtn = clearBtn,
		statusFs = statusFs,
		kpiPill = kpiPill,
		filters = filters,
		syncControls = syncFilterInputs,
		refresh = refreshDEView,
		repaintRows = repaintRows,
	}
end

---------------------------------------------------------------------------------------------------
-- Engine Listener & Lazy Construction
---------------------------------------------------------------------------------------------------

local function isWarningStatusText(msg)
	local low = safeStr(msg, ""):lower()
	if low == "" or low == "idle" then return false end
	return low:find("open the auction house", 1, true) ~= nil
		or low:find("cart buyer", 1, true) ~= nil
		or low:find("not enough gold", 1, true) ~= nil
		or low:find("not enough money", 1, true) ~= nil
		or low:find("busy", 1, true) ~= nil
		or low:find("throttled", 1, true) ~= nil
		or low:find("timed out", 1, true) ~= nil
		or low:find("failed", 1, true) ~= nil
		or low:find("cancelled", 1, true) ~= nil
		or low:find("canceled", 1, true) ~= nil
		or low:find("expired", 1, true) ~= nil
		or low:find("interrupted", 1, true) ~= nil
		or low:find("unavailable", 1, true) ~= nil
		or low:find("no longer available", 1, true) ~= nil
		or low:find("no longer profitable", 1, true) ~= nil
		or low:find("no profitable", 1, true) ~= nil
		or low:find("sniped", 1, true) ~= nil
		or low:find("higher bid", 1, true) ~= nil
		or low:find("not found", 1, true) ~= nil
		or low:find("already been sold", 1, true) ~= nil
		or low:find("no listing", 1, true) ~= nil
		or low:find("moved above", 1, true) ~= nil
end

local COALESCED_ENGINE_EVENTS = {
	status = true,
	scan_progress = true,
	browse_progress = true,
	vendor_deals = true,
	vendor_status = true,
	de_deals = true,
	de_status = true,
	gap_deals = true,
}

local function scheduleCoalescedRefresh(reason)
	state.dirty = true
	state.pendingRefreshReason = reason
	if state.refreshTimerPending then return end
	if _G.C_Timer and type(_G.C_Timer.After) == "function" then
		state.refreshTimerPending = true
		_G.C_Timer.After(0.1, function()
			state.refreshTimerPending = false
			local pendingReason = state.pendingRefreshReason or "coalesced"
			state.pendingRefreshReason = nil
			if state.dirty and UI.IsShown() then
				UI.Refresh(pendingReason)
			end
		end)
	else
		UI.Refresh(reason)
	end
end

local function onEngineEvent(eventType, payload)
	if eventType == "browse_complete" then
		state._deMatWarnAt = nil
	end
	local pMode = nil
	if type(payload) == "table" then
		pMode = (type(payload.purchase) == "table" and payload.purchase.mode)
			or (type(payload.deal) == "table" and payload.deal.mode)
			or payload.mode
			or payload.scope
	end
	local isDEEvent = (pMode == "de") or (type(eventType) == "string" and eventType:find("^de_") ~= nil)
	local isVendorEvent = (pMode == "vendor") or (type(eventType) == "string" and eventType:find("^vendor_") ~= nil)

	if eventType == "scan_started" or eventType == "scan_progress" or eventType == "scan_phase"
		or eventType == "scan_complete" or eventType == "scan_stopped"
		or eventType == "browse_progress" or eventType == "browse_complete"
		or eventType == "purchase_started" or eventType == "purchase_quoted" or eventType == "purchase_quote"
		or eventType == "purchase_succeeded" or eventType == "purchase_done" then
		local stopMsg = (eventType == "scan_stopped" and type(payload) == "table") and safeStr(payload.statusText, "") or ""
		local stopReason = (eventType == "scan_stopped" and type(payload) == "table") and safeStr(payload.reason, ""):lower() or ""
		if stopReason == "insufficient_live_history" then
			state.lastEmptyReason = "insufficient_live_history"
			local shortMsg, fullMsg = describeBlockedReason("insufficient_live_history", stopMsg)
			state.statusOverride = shortMsg
			state.statusMessage = fullMsg
			state.statusVariant = "warning"
		elseif stopMsg ~= "" and isWarningStatusText(stopMsg) then
			state.lastEmptyReason = nil
			local shortMsg, fullMsg = describeBlockedReason(nil, stopMsg)
			state.statusOverride = shortMsg
			state.statusMessage = fullMsg
			state.statusVariant = "warning"
		else
			state.statusOverride = nil
			if eventType == "scan_started" or eventType == "scan_progress" or eventType == "scan_phase"
				or eventType == "browse_progress" or eventType == "purchase_succeeded" or eventType == "purchase_done" then
				state.statusMessage = nil
				state.lastEmptyReason = nil
			elseif eventType == "scan_stopped" and stopReason == "" then
				state.lastEmptyReason = nil
			end
		end
		if (isDEEvent or isVendorEvent)
			and (eventType == "purchase_started" or eventType == "purchase_succeeded" or eventType == "purchase_done") then
			local SE = getSE()
			local msg = (type(payload) == "table" and safeStr(payload.message or payload.statusText, "")) or ""
			if msg == "" and SE and type(SE.scan) == "table" then
				msg = safeStr(SE.scan.statusText, "")
			end
			if msg ~= "" and msg:lower() ~= "idle" then
				if isDEEvent then
					state.deStatusMsg = msg
					state.deStatusIsError = false
					state.deStatusAt = getNowMono()
				elseif isVendorEvent then
					state.vendorStatusMsg = msg
					state.vendorStatusIsError = false
					state.vendorStatusAt = getNowMono()
				end
			end
		end
	elseif type(payload) == "string" then
		local msg = safeStr(payload, "")
		if msg ~= "" and msg:lower() ~= "idle" then
			local isErr = (eventType == "error") or isWarningStatusText(msg)
			if isDEEvent or state.activeSubTab == "sniper_de" then
				state.deStatusMsg = msg
				state.deStatusIsError = isErr
				state.deStatusAt = getNowMono()
			elseif isVendorEvent or state.activeSubTab == "sniper_vendor" then
				state.vendorStatusMsg = msg
				state.vendorStatusIsError = isErr
				state.vendorStatusAt = getNowMono()
			end
			if eventType == "status" or eventType == "error" then
				local SE = getSE()
				local scanning = SE and type(SE.scan) == "table" and SE.scan.active == true
				if isWarningStatusText(msg) then
					local shortMsg, fullMsg = describeBlockedReason(nil, msg)
					state.statusOverride = shortMsg
					state.statusMessage = fullMsg
					state.statusVariant = (eventType == "error") and "danger" or "warning"
				elseif not scanning then
					state.statusMessage = msg
				end
			end
		end
	elseif type(payload) == "table" then
		local msg = ""
		if type(payload.error) == "string" and payload.error ~= "" then
			msg = safeStr(payload.error, "")
		elseif type(payload.message) == "string" and payload.message ~= "" then
			msg = safeStr(payload.message, "")
		elseif type(payload.reason) == "string" and payload.reason ~= "" then
			msg = safeStr(payload.reason, "")
		elseif type(payload.statusText) == "string" and payload.statusText ~= "" then
			msg = safeStr(payload.statusText, "")
		end
		if msg ~= "" then
			local isErr = (payload.error == true)
				or (payload.variant == "warning")
				or (payload.variant == "danger")
				or (eventType == "error")
				or (eventType == "purchase_cancelled")
				or (eventType == "purchase_failed")
				or (eventType == "de_check_failed")
				or (eventType == "de_unavailable")
				or isWarningStatusText(msg)
			local fullMsg = msg
			if payload.code then
				local _, desc = describeBlockedReason(payload.code, msg)
				fullMsg = desc
			end
			if isDEEvent then
				state.deStatusMsg = fullMsg
				state.deStatusIsError = isErr
				state.deStatusAt = getNowMono()
			elseif isVendorEvent then
				state.vendorStatusMsg = fullMsg
				state.vendorStatusIsError = isErr
				state.vendorStatusAt = getNowMono()
			end
			if payload.error or eventType == "error" or eventType == "purchase_cancelled" or eventType == "purchase_failed" then
				local shortMsg, desc = describeBlockedReason(payload.code, msg)
				state.statusOverride = shortMsg
				state.statusMessage = desc
				state.statusVariant = (payload.error or eventType == "purchase_failed") and "danger" or (payload.variant or "warning")
				if (not isDEEvent) and (not isVendorEvent) then
					if state.activeSubTab == "sniper_de" then
						state.deStatusMsg = desc
						state.deStatusIsError = isErr
						state.deStatusAt = getNowMono()
					elseif state.activeSubTab == "sniper_vendor" then
						state.vendorStatusMsg = desc
						state.vendorStatusIsError = isErr
						state.vendorStatusAt = getNowMono()
					end
				end
			end
		end
	end
	if eventType ~= "scan_progress" and eventType ~= "browse_progress" and eventType ~= "status" then
		state.gapDealsDirty = true
	end
	if not UI.IsShown() then
		state.dirty = true
		return
	end
	local reason = eventType or "engine_event"
	local isUrgentStatus = (eventType == "de_status" or eventType == "vendor_status")
		and type(payload) == "table"
		and (payload.error ~= nil or payload.variant == "warning" or payload.variant == "danger" or payload.code ~= nil)
	if COALESCED_ENGINE_EVENTS[eventType] and not isUrgentStatus then
		scheduleCoalescedRefresh(reason)
		return
	end
	UI.Refresh(reason)
end

local function attachEngineListener()
	if state.listenerHooked then return end
	local SE = getSE()
	if SE and type(SE.SetListener) == "function" then
		local ok = pcall(SE.SetListener, onEngineEvent)
		if ok then state.listenerHooked = true end
	end
end

local function hookThemeEvents()
	if state.themeHooked then return end
	local T = getTheme()
	if not T then return end
	state.themeHooked = true
	local function onThemeChange()
		if not state.built then return end
		if not UI.IsShown() then
			state.themeDirty = true
			return
		end
		UI.ApplyTheme()
	end
	if type(T.RegisterWidget) == "function" and state.root then
		T.RegisterWidget(state.root, onThemeChange)
	elseif type(T.OnModeChanged) == "function" then
		T.OnModeChanged(onThemeChange)
	end
	if type(T.OnCurrencyChanged) == "function" then
		T.OnCurrencyChanged(function()
			if state.built then
				UI.Invalidate("currency")
			end
		end)
	end
end

local function paintThemeSlice(pal, cardFrom, textFrom, sepFrom, tblFrom)
	for i = cardFrom, #state.styledCards do
		paintSurfaceCard(state.styledCards[i], pal)
	end
	for i = textFrom, #state.themedText do
		local item = state.themedText[i]
		local col = pal[item.key] or pal.text
		if item.fs then item.fs._uiLastR = nil end
		setFsColor(item.fs, col)
	end
	local sep = pal.separator
	for i = sepFrom, #state.themedSeparators do
		local tex = state.themedSeparators[i]
		if tex and tex.SetColorTexture then
			tex:SetColorTexture(sep[1], sep[2], sep[3], sep[4] or 0.5)
		end
	end
	for i = tblFrom, #state.tables do
		state.tables[i]:PaintChrome()
	end
end
state._h.paintThemeSlice = paintThemeSlice

local function ensureRootInitialized()
	if not state.root then return false end
	if not state.built then
		state.built = true
		local c0, t0, s0, tb0 = #state.styledCards + 1, #state.themedText + 1, #state.themedSeparators + 1, #state.tables + 1
		local bar = createSurfaceCard(state.root, "glass_r10", "cardBg")
		bar:SetPoint("TOPLEFT", state.root, "TOPLEFT", 0, 0)
		bar:SetPoint("TOPRIGHT", state.root, "TOPRIGHT", 0, 0)
		bar:SetHeight(28)
		state.workspaceBar = bar
		state.workspaceButtons = {}
		local specs = {
			{ key = "sniper_gap",    label = "Gap Sniper",        w = 96  },
			{ key = "sniper_vendor", label = "Vendor Sniper",     w = 108 },
			{ key = "sniper_de",     label = "Disenchant Sniper", w = 132 },
			{ key = "equip_flipper", label = "Equipment Flipper", w = 134 },
		}
		local prevBtn
		for idx, sp in ipairs(specs) do
			local tabKey = sp.key
			local btn = createButton(bar, sp.label, sp.w, 22, {
				variant = (tabKey == state.activeSubTab) and "primary" or "secondary",
				pill = true,
				fontSize = 11,
			})
			if idx == 1 then
				btn:SetPoint("LEFT", bar, "LEFT", 6, 0)
			else
				btn:SetPoint("LEFT", prevBtn, "RIGHT", 4, 0)
			end
			btn:SetScript("OnClick", function()
				if ns.app and type(ns.app.setTab) == "function" then
					ns.app.setTab(tabKey)
				elseif tabKey ~= "equip_flipper" then
					UI.Show(tabKey)
				end
			end)
			state.workspaceButtons[tabKey] = btn
			prevBtn = btn
		end
		local contentHost = CreateFrame("Frame", nil, state.root)
		contentHost:SetPoint("TOPLEFT", state.root, "TOPLEFT", 0, -34)
		contentHost:SetPoint("BOTTOMRIGHT", state.root, "BOTTOMRIGHT", 0, 0)
		state.contentHost = contentHost
		paintThemeSlice(getPal(), c0, t0, s0, tb0)
		hookThemeEvents()
		attachEngineListener()
	end
	return true
end

state._h.syncWorkspaceBar = function(force)
	if type(state.workspaceButtons) ~= "table" then return end
	local activeKey = normalizeSubTab(state.activeSubTab)
	for tabKey, btn in pairs(state.workspaceButtons) do
		local isAct = (tabKey == activeKey)
		local wantVar = isAct and "primary" or "secondary"
		if btn.SetVariant and (force or btn._sniperVariant ~= wantVar) then
			btn:SetVariant(wantVar)
		end
		if btn.SetActive then
			btn:SetActive(isAct)
		end
	end
end

local function ensureSubTabBuilt(subTab)
	if not ensureRootInitialized() then return nil end
	local host = state.contentHost or state.root
	local target = normalizeSubTab(subTab or state.activeSubTab)
	if target == "sniper_vendor" then
		if not state.vendorView then
			local c0, t0, s0, tb0 = #state.styledCards + 1, #state.themedText + 1, #state.themedSeparators + 1, #state.tables + 1
			state.vendorView = buildVendorView(host)
			state.vendorView.frame:Hide()
			paintThemeSlice(getPal(), c0, t0, s0, tb0)
		end
		return state.vendorView
	elseif target == "sniper_de" then
		if not state.deView then
			local c0, t0, s0, tb0 = #state.styledCards + 1, #state.themedText + 1, #state.themedSeparators + 1, #state.tables + 1
			state.deView = buildDEView(host)
			state.deView.frame:Hide()
			paintThemeSlice(getPal(), c0, t0, s0, tb0)
		end
		return state.deView
	else
		if not state.gapView then
			local c0, t0, s0, tb0 = #state.styledCards + 1, #state.themedText + 1, #state.themedSeparators + 1, #state.tables + 1
			state.gapView = buildGapView(host)
			state.gapView.frame:Hide()
			paintThemeSlice(getPal(), c0, t0, s0, tb0)
		end
		return state.gapView
	end
end

---------------------------------------------------------------------------------------------------
-- Provider Public Lifecycle API
---------------------------------------------------------------------------------------------------

function UI.Mount(parent)
	if not parent then return false end
	if state.root then
		if state.parent ~= parent then
			state.parent = parent
			if state.root.SetParent then state.root:SetParent(parent) end
			state.root:ClearAllPoints()
			state.root:SetAllPoints(parent)
		end
		return state.root
	end
	state.parent = parent
	-- Lightweight hidden root only: ZERO row frames created until first Show()!
	local root = CreateFrame("Frame", nil, parent)
	root:SetAllPoints(parent)
	root:Hide()
	local hookFn = root.HookScript or root.SetScript
	if hookFn then
		hookFn(root, "OnShow", function()
			if state._inShow or not state.built then return end
			attachEngineListener()
			if state.themeDirty then
				UI.ApplyTheme(true)
			end
			if state.dirty then
				UI.Refresh("show")
			end
		end)
		hookFn(root, "OnHide", function()
			state.dirty = true
			state.pendingRefreshReason = nil
		end)
	end
	state.root = root
	return root
end

function UI.Show(subTab)
	if not state.root then return false end
	if subTab ~= nil then
		state.activeSubTab = normalizeSubTab(subTab)
	end
	ensureSubTabBuilt(state.activeSubTab)
	attachEngineListener()

	state._inShow = true
	state.root:Show()
	state._inShow = false

	if state.activeSubTab == "sniper_vendor" then
		if state.gapView and state.gapView.frame then state.gapView.frame:Hide() end
		if state.deView and state.deView.frame then state.deView.frame:Hide() end
		if state.vendorView and state.vendorView.frame then state.vendorView.frame:Show() end
	elseif state.activeSubTab == "sniper_de" then
		if state.gapView and state.gapView.frame then state.gapView.frame:Hide() end
		if state.vendorView and state.vendorView.frame then state.vendorView.frame:Hide() end
		if state.deView and state.deView.frame then state.deView.frame:Show() end
	else
		if state.vendorView and state.vendorView.frame then state.vendorView.frame:Hide() end
		if state.deView and state.deView.frame then state.deView.frame:Hide() end
		if state.gapView and state.gapView.frame then state.gapView.frame:Show() end
	end
	if state._h.syncWorkspaceBar then
		state._h.syncWorkspaceBar(false)
	end
	if state.themeDirty then
		UI.ApplyTheme(true)
	end
	state.dirty = false
	state.gapDealsDirty = true
	state._deMatWarnAt = nil
	UI.Refresh("show")
	return true
end

function UI.Hide()
	state.dirty = true
	state.pendingRefreshReason = nil
	if state.root then
		state.root:Hide()
	end
	if state.gapView and state.gapView.frame then state.gapView.frame:Hide() end
	if state.vendorView and state.vendorView.frame then state.vendorView.frame:Hide() end
	if state.deView and state.deView.frame then state.deView.frame:Hide() end
end

function UI.IsShown()
	return state.root ~= nil and shown(state.root)
end

function UI.GetActiveSubTab()
	return state.activeSubTab
end

function UI.GetViews()
	return {
		gap = state.gapView,
		vendor = state.vendorView,
		de = state.deView,
		workspaceBar = state.workspaceBar,
		workspaceButtons = state.workspaceButtons,
		contentHost = state.contentHost,
	}
end

UI._h = state._h

function UI.Layout()
	if not state.built or not UI.IsShown() then return end
	if state.activeSubTab == "sniper_vendor" and state.vendorView then
		state.vendorView.table:Layout()
		state.vendorView.repaintRows()
	elseif state.activeSubTab == "sniper_de" and state.deView then
		state.deView.table:Layout()
		state.deView.repaintRows()
	elseif state.gapView then
		layoutGapFilterCard(state.gapView)
		state.gapView.anchorGapTable()
		state.gapView.table:Layout()
		state.gapView.repaintRows()
		if state.gapView.ladder and state.gapView.ladder.Layout then
			state.gapView.ladder:Layout()
		end
	end
end

function UI.ApplyTheme(skipRefresh)
	if not state.built then return end
	if not UI.IsShown() then
		state.themeDirty = true
		return
	end
	state.themeDirty = false
	local pal = getPal()
	paintThemeSlice(pal, 1, 1, 1, 1)
	if state._h.syncWorkspaceBar then
		state._h.syncWorkspaceBar(true)
	end
	if state.gapView and state.gapView.statusPill then state.gapView.statusPill._uiLastVar = nil end
	if state.vendorView and state.vendorView.kpiPill then state.vendorView.kpiPill._uiLastVar = nil end
	if state.deView and state.deView.kpiPill then state.deView.kpiPill._uiLastVar = nil end
	if not skipRefresh and UI.IsShown() then
		UI.Refresh("theme")
	end
end

function UI.Refresh(reason)
	if not state.built or not UI.IsShown() then
		state.dirty = true
		return
	end
	attachEngineListener()
	state.refreshSerial = (state.refreshSerial or 0) + 1
	state.dirty = false
	state.pendingRefreshReason = nil
	if reason == "show" or reason == "de_snapshot_scan" or reason == "browse_complete" then
		state._deMatWarnAt = nil
	end
	if state.activeSubTab == "sniper_vendor" then
		if state.vendorView then state.vendorView.refresh(reason) end
	elseif state.activeSubTab == "sniper_de" then
		if state.deView then state.deView.refresh(reason) end
	else
		if state.gapView then state.gapView.refresh(reason) end
	end
end

function UI.Invalidate(reason)
	state.dirty = true
	state.gapDealsDirty = true
	if UI.IsShown() then
		UI.Refresh(reason or "invalidate")
	end
end

---------------------------------------------------------------------------------------------------
-- Provider Registration (Idempotent)
---------------------------------------------------------------------------------------------------

local provider = {
	Mount = UI.Mount,
	Show = UI.Show,
	Hide = UI.Hide,
	Refresh = UI.Refresh,
	ApplyTheme = UI.ApplyTheme,
	Invalidate = UI.Invalidate,
	IsShown = UI.IsShown,
	Layout = UI.Layout,
	GetActiveSubTab = UI.GetActiveSubTab,
}

ns.sniperProvider = provider

if _G.MerchantMasterAPI and type(_G.MerchantMasterAPI.RegisterSniper) == "function" then
	_G.MerchantMasterAPI.RegisterSniper(provider)
end
