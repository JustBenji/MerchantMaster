-- Goblin Finance Institutional Shell & View Coordinator (Pure ASCII Lua 5.1)
-- Hosts View 1 (Market Overview), View 2 (Quant Screener & RRG), Top 20 (Buy & Sell Windows), and single-item Deep Dive.
-- Zero OnUpdate scripts, zero runtime frame allocations on redraw, pure ASCII, WCAG AA dark palette.
local addonName, ns = ...

local UI = {}
UI._instances = setmetatable({}, { __mode = "k" })
UI._primary = nil
ns.GoblinFinanceUI = UI

local floor, max, min = math.floor, math.max, math.min
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local ipairs, pairs, pcall = ipairs, pairs, pcall

local C = {
    ASSET_ROOT = "Interface\\AddOns\\" .. tostring(addonName or "MerchantMaster") .. "\\Assets\\goblin_finance\\",
    HEADER_H = 44,
    MAX_SEARCH_ROWS = 8,
    SEARCH_ROW_H = 30,
    SEARCH_DEBOUNCE_SEC = 0.14,
    QUICK_CHIPS = { "LOTUS", "TITAN", "ARCN", "DRMF", "RORB" },
    QUICK_CHIP_SET = { LOTUS = true, TITAN = true, ARCN = true, DRMF = true, RORB = true },
    VIEW_KEYS = { "view1", "view2", "top20" },
    COL = {
        bgCanvas      = { 0.039, 0.051, 0.071, 1.00 }, -- #0A0D12
        bgHeader      = { 0.051, 0.067, 0.090, 1.00 }, -- #0D1117
        bgInput       = { 0.039, 0.051, 0.071, 1.00 }, -- #0A0D12
        bgChip        = { 0.075, 0.090, 0.133, 1.00 }, -- #131722
        bgChipHover   = { 0.114, 0.145, 0.208, 1.00 }, -- #1D2535
        bgChipActive  = { 0.114, 0.306, 0.847, 1.00 }, -- #1D4ED8
        bgSegActive   = { 0.161, 0.384, 1.000, 1.00 }, -- #2962FF
        bgSegReturn   = { 0.114, 0.165, 0.278, 1.00 }, -- #1D2A47
        bgBadge       = { 0.110, 0.165, 0.322, 1.00 }, -- #1C2A52
        bgBackBtn     = { 0.086, 0.125, 0.200, 1.00 }, -- #162033
        bgBackHover   = { 0.125, 0.184, 0.294, 1.00 }, -- #202F4B
        bgLivePill    = { 0.043, 0.133, 0.110, 1.00 }, -- #0B221C
        bgStalePill   = { 0.165, 0.118, 0.039, 1.00 }, -- #2A1E0A
        bgAnchoredPill= { 0.067, 0.114, 0.176, 1.00 }, -- #111D2D
        bgRefresh     = { 0.086, 0.114, 0.169, 1.00 }, -- #161D2B
        bgRefreshHov  = { 0.125, 0.169, 0.247, 1.00 }, -- #202B3F
        bgDropdown    = { 0.063, 0.086, 0.133, 0.99 }, -- #101622
        bgRowHover    = { 0.118, 0.161, 0.247, 1.00 }, -- #1E293F
        border        = { 0.118, 0.149, 0.204, 1.00 }, -- #1E2634
        borderStrong  = { 0.165, 0.212, 0.294, 1.00 }, -- #2A364B
        borderCobalt  = { 0.231, 0.388, 0.839, 1.00 }, -- #3B63D6
        borderSky     = { 0.220, 0.741, 0.973, 0.85 }, -- #38BDF8
        borderLive    = { 0.000, 0.753, 0.529, 0.65 }, -- #00C087
        borderStale   = { 0.961, 0.620, 0.043, 0.70 }, -- #F59E0B
        borderAnchored= { 0.369, 0.608, 0.788, 0.65 }, -- #5E9BC9
        textPrimary   = { 0.945, 0.961, 0.976, 1.00 }, -- #F1F5F9
        textWhite     = { 1.000, 1.000, 1.000, 1.00 }, -- #FFFFFF
        textLight     = { 0.886, 0.910, 0.941, 1.00 }, -- #E2E8F0
        textSoft      = { 0.796, 0.835, 0.882, 1.00 }, -- #CBD5E1
        textSecondary = { 0.580, 0.639, 0.722, 1.00 }, -- #94A3B8
        textBadge     = { 0.576, 0.773, 0.992, 1.00 }, -- #93C5FD
        textLive      = { 0.431, 0.906, 0.718, 1.00 }, -- #6EE7B7
        textStale     = { 0.992, 0.902, 0.541, 1.00 }, -- #FDE68A
        textAnchored  = { 0.635, 0.824, 0.965, 1.00 }, -- #A2D2F6
        dotLive       = { 0.000, 0.753, 0.529, 1.00 }, -- #00C087
        dotStale      = { 0.961, 0.620, 0.043, 1.00 }, -- #F59E0B
        dotAnchored   = { 0.220, 0.741, 0.973, 1.00 }, -- #38BDF8
        upText        = { 0.204, 0.827, 0.600, 1.00 }, -- #34D399
        downText      = { 0.984, 0.443, 0.522, 1.00 }, -- #FB7185
        neutralText   = { 0.796, 0.835, 0.882, 1.00 }, -- #CBD5E1
    },
}

local H = {}
local Methods = {}

---------------------------------------------------------------------------------------------------
-- 1. Safe Helpers & Styling Primitives
---------------------------------------------------------------------------------------------------
function H.charts()
    return ns.GoblinFinanceCharts
end

function H.model()
    return ns.GoblinFinanceModel
end

function H.asset(name)
    local ch = H.charts()
    if ch and type(ch.AssetPath) == "function" then
        return ch.AssetPath(name)
    end
    return C.ASSET_ROOT .. tostring(name or "card_r6_fill.tga")
end

function H.applyFont(fs, size, weight)
    if not fs then return end
    local ch = H.charts()
    if ch and type(ch.ApplyFont) == "function" then
        ch.ApplyFont(fs, size or 11, weight or "regular")
        return
    end
    local theme = ns.Theme
    if theme and type(theme.ApplyFont) == "function" then
        pcall(theme.ApplyFont, fs, size or 11, weight or "regular")
        return
    end
    if fs.SetFont then
        fs:SetFont(_G.STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF", size or 11, "")
    end
    if fs.SetShadowOffset then fs:SetShadowOffset(0, 0) end
end

function H.setTextCol(fs, col)
    if not fs or not fs.SetTextColor or type(col) ~= "table" then return end
    fs:SetTextColor(col[1] or 1, col[2] or 1, col[3] or 1, col[4] ~= nil and col[4] or 1)
end

function H.setTexCol(tex, col, alphaOv)
    if not tex or type(col) ~= "table" then return end
    local r, g, b = col[1] or 1, col[2] or 1, col[3] or 1
    local a = alphaOv ~= nil and alphaOv or (col[4] ~= nil and col[4] or 1)
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a)
    elseif tex.SetTexture then
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        if tex.SetVertexColor then tex:SetVertexColor(r, g, b, a) end
    end
end

function H.setVertCol(tex, col, alphaOv)
    if not tex or type(col) ~= "table" then return end
    if type(tex.SetColor) == "function" then
        tex:SetColor(col, alphaOv)
        return
    end
    if not tex.SetVertexColor then return end
    local a = alphaOv ~= nil and alphaOv or (col[4] ~= nil and col[4] or 1)
    tex:SetVertexColor(col[1] or 1, col[2] or 1, col[3] or 1, a)
end

function H.createPillSurface(frame, fillCol, borderCol, layer, sub)
    local lyr = layer or "BACKGROUND"
    local sb = sub or 0
    local ch = H.charts()
    if ch and type(ch.CreateNineSlice) == "function" then
        local bg = ch.CreateNineSlice(frame, H.asset("pill_r4_fill.tga"), 4, lyr, sb, fillCol or C.COL.bgChip, false)
        local brd = ch.CreateNineSlice(frame, H.asset("pill_r4_stroke.tga"), 4, "BORDER", sb + 1, borderCol or C.COL.borderStrong, true)
        if not borderCol then
            brd:SetShown(false)
        end
        return bg, brd
    end
    local bg = frame:CreateTexture(nil, lyr, nil, sb)
    bg:SetAllPoints(frame)
    if bg.SetTexture then bg:SetTexture(H.asset("pill_r4_fill.tga")) end
    H.setVertCol(bg, fillCol or C.COL.bgChip)

    local brd = frame:CreateTexture(nil, lyr, nil, sb + 1)
    brd:SetAllPoints(frame)
    if brd.SetTexture then brd:SetTexture(H.asset("pill_r4_stroke.tga")) end
    if borderCol then
        H.setVertCol(brd, borderCol)
        brd:Show()
    else
        brd:Hide()
    end
    return bg, brd
end

function H.createCardSurface(frame, fillCol, borderCol, layer, sub)
    local ch = H.charts()
    if ch and type(ch.CreateNineSlice) == "function" then
        local fill = ch.CreateNineSlice(frame, H.asset("card_r6_fill.tga"), 6, layer or "BACKGROUND", sub or 0, fillCol or C.COL.bgHeader, false)
        local stroke = ch.CreateNineSlice(frame, H.asset("card_r6_stroke.tga"), 6, layer or "BORDER", (sub or 0) + 1, borderCol or C.COL.border, true)
        return fill, stroke
    end
    local bg = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    bg:SetAllPoints(frame)
    H.setTexCol(bg, fillCol or C.COL.bgHeader)
    return bg, nil
end

function H.normViewKey(key)
    if type(key) == "string" then
        local low = key:lower()
        if low == "view2" or low == "2" or low == "screener" or low == "rrg" then
            return "view2"
        elseif low == "top20" or low == "top" or low == "3" or low == "opportunities" then
            return "top20"
        end
    end
    return "view1"
end

function H.readSavedView()
    local db = _G.MerchantMasterDB
    if type(db) == "table" and not H.isSecret(db) and not H.isSecret(db.goblinFinanceView) and db.goblinFinanceView ~= nil then
        return H.normViewKey(db.goblinFinanceView)
    end
    return "view1"
end

function H.saveActiveView(key)
    local norm = H.normViewKey(key)
    local db = _G.MerchantMasterDB
    if type(db) == "table" and not H.isSecret(db) then
        db.goblinFinanceView = norm
    end
    return norm
end

function H.isSecret(v)
    return (_G.issecretvalue and _G.issecretvalue(v) and true)
        or (type(v) == "table" and _G.issecrettable and _G.issecrettable(v) and true)
        or false
end

function H.nowSec(opts)
    if type(opts) == "table" and not H.isSecret(opts) and not H.isSecret(opts.now) then
        local o = tonumber(opts.now)
        if o and o == o and o ~= math.huge and o ~= -math.huge and o > 0 then
            return floor(o)
        end
    end
    if type(_G.GetServerTime) == "function" then
        local ok, t = pcall(_G.GetServerTime)
        if ok and not H.isSecret(t) then
            local n = tonumber(t)
            if n and n == n and n ~= math.huge and n ~= -math.huge and n > 0 then
                return floor(n)
            end
        end
    end
    if type(_G.time) == "function" then
        local ok, t = pcall(_G.time)
        if ok and not H.isSecret(t) then
            local n = tonumber(t)
            if n and n == n and n ~= math.huge and n ~= -math.huge and n > 0 then
                return floor(n)
            end
        end
    end
    if os and os.time then
        local n = tonumber(os.time())
        if n and n == n and n ~= math.huge and n ~= -math.huge and n > 0 then
            return floor(n)
        end
    end
    return 0
end

function H.resolveRealmTag(meta)
    local realm = (meta and type(meta.realm) == "string" and not H.isSecret(meta.realm) and meta.realm ~= "") and meta.realm or nil
    if not realm and type(_G.GetRealmName) == "function" then
        local ok, r = pcall(_G.GetRealmName)
        if ok and type(r) == "string" and not H.isSecret(r) and r ~= "" then realm = r end
    end
    if not realm then realm = "REALM" end
    local clean = realm:gsub("[^%w]", ""):upper()
    if #clean == 0 then clean = "REALM" end
    if #clean > 8 then clean = clean:sub(1, 8) end
    return "AZX-" .. clean
end

function H.formatAgeFromSec(sec)
    local diff = tonumber(sec)
    if not diff or diff ~= diff then return nil end
    diff = max(0, floor(diff))
    if diff < 90 then return "Live" end
    if diff < 3600 then return format("%dm ago", floor(diff / 60)) end
    if diff < 86400 then return format("%dh ago", floor(diff / 3600)) end
    return format("%dd ago", floor(diff / 86400))
end

function H.formatAgeDetailed(sec)
    local diff = tonumber(sec)
    if not diff or diff ~= diff then return nil end
    diff = max(0, floor(diff))
    if diff < 60 then return "Live (<1m)" end
    if diff < 3600 then return format("%dm ago", floor(diff / 60)) end
    if diff < 86400 then
        local h = floor(diff / 3600)
        local m = floor((diff % 3600) / 60)
        if m > 0 then return format("%dh %dm ago", h, m) end
        return format("%dh ago", h)
    end
    local d = floor(diff / 86400)
    local h = floor((diff % 86400) / 3600)
    if h > 0 then return format("%dd %dh ago", d, h) end
    return format("%dd ago", d)
end

function H.formatInt(n)
    local v = floor(tonumber(n) or 0)
    local neg = (v < 0)
    if neg then v = -v end
    local s = tostring(v)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return neg and ("-" .. out) or out
end

function H.getFreshnessMeta(self)
    local opts = H.getSnapshotOpts(self)
    local m = H.model()
    local fm = nil
    if m and type(m.GetSnapshotFreshnessMeta) == "function" then
        local ok, res = pcall(m.GetSnapshotFreshnessMeta, opts)
        if ok and type(res) == "table" then
            fm = res
        end
    end

    local now = H.nowSec(opts)

    local econKey = nil
    if fm and type(fm.econKey) == "string" and not H.isSecret(fm.econKey) and fm.econKey ~= "" then
        econKey = fm.econKey
    elseif type(opts) == "table" and type(opts.econKey) == "string" and not H.isSecret(opts.econKey) and opts.econKey ~= "" then
        econKey = opts.econKey
    elseif type(ns.CurrentEconomyInfo) == "function" then
        local ok, info = pcall(ns.CurrentEconomyInfo)
        if ok and type(info) == "table" and type(info.effectiveKey) == "string" and not H.isSecret(info.effectiveKey) and info.effectiveKey ~= "" then
            econKey = info.effectiveKey
        end
    end

    local updatedAt = nil
    if fm and not H.isSecret(fm.updatedAt) then
        local t = tonumber(fm.updatedAt)
        if t and t > 0 then updatedAt = t end
    end

    local itemCount = nil
    if fm and not H.isSecret(fm.itemCount) then
        local n = tonumber(fm.itemCount)
        if n and n >= 0 and n == n then itemCount = floor(n) end
    end

    -- Lightweight direct fallback if Model.GetSnapshotFreshnessMeta is not yet available (never runs BuildView1Snapshot)
    if not fm then
        if ns.Pricing and type(ns.Pricing.GetSnapshotMeta) == "function" and econKey then
            local ok, sm = pcall(ns.Pricing.GetSnapshotMeta, econKey)
            if ok and type(sm) == "table" then
                if not H.isSecret(sm.updatedAt) then
                    local t = tonumber(sm.updatedAt)
                    if t and t > 0 then updatedAt = t end
                end
                if itemCount == nil and not H.isSecret(sm.itemCount) then
                    local n = tonumber(sm.itemCount)
                    if n and n >= 0 and n == n then itemCount = floor(n) end
                end
            end
        end
        if type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB)
            and type(_G.MerchantMasterDB.ahPrices) == "table" and not H.isSecret(_G.MerchantMasterDB.ahPrices)
            and econKey then
            local bank = _G.MerchantMasterDB.ahPrices[econKey]
            if type(bank) == "table" and not H.isSecret(bank) and not H.isSecret(bank._scannedAt) then
                local t = tonumber(bank._scannedAt)
                if t and t > 0 and (not updatedAt or t > updatedAt) then updatedAt = t end
            end
        end
    end

    local ageSec = nil
    if fm and not H.isSecret(fm.ageSec) then
        local a = tonumber(fm.ageSec)
        if a and a >= 0 and a == a then ageSec = floor(a) end
    end
    if ageSec == nil and updatedAt and updatedAt > 0 and now > 0 then
        ageSec = max(0, floor(now - updatedAt))
    end

    local dataMode = (fm and type(fm.dataMode) == "string" and not H.isSecret(fm.dataMode) and fm.dataMode ~= "")
        and fm.dataMode
        or ((updatedAt and updatedAt > 0) and "live" or "anchored")

    local ageStr = (fm and type(fm.ageStr) == "string" and not H.isSecret(fm.ageStr) and fm.ageStr ~= "")
        and fm.ageStr or nil
    if not ageStr and ageSec ~= nil then
        ageStr = H.formatAgeFromSec(ageSec)
    end
    if not ageStr then
        ageStr = (dataMode == "live") and "Live" or "Anchored"
    end

    local realm = (fm and type(fm.realm) == "string" and not H.isSecret(fm.realm) and fm.realm ~= "")
        and fm.realm or nil

    local out = self._statusMeta
    if not out then
        out = {}
        self._statusMeta = out
    end
    out.dataMode = dataMode
    out.ageSec = ageSec
    out.ageStr = ageStr
    out.econKey = econKey
    out.itemCount = itemCount
    out.updatedAt = updatedAt
    out.realm = realm
    return out
end

function H.classifyFreshness(meta)
    local mode = meta and meta.dataMode or "anchored"
    local ageSec = meta and meta.ageSec
    local ageStr = meta and meta.ageStr
    if mode == "anchored" then
        return "anchored", "Anchored"
    end
    if ageSec ~= nil then
        if ageSec < 21600 then
            local lbl = (type(ageStr) == "string" and ageStr ~= "") and ageStr or (H.formatAgeFromSec(ageSec) or "Live")
            return "live", lbl
        elseif ageSec <= 86400 then
            if type(ageStr) == "string" and ageStr:find("Stale", 1, true) ~= nil then
                return "stale", ageStr
            end
            return "stale", format("Stale %dh", floor(ageSec / 3600))
        else
            local lbl = (type(ageStr) == "string" and ageStr ~= "" and ageStr ~= "Live" and ageStr ~= "Anchored")
                and ageStr or (H.formatAgeFromSec(ageSec) or "Anchored")
            return "anchored", lbl
        end
    end
    if mode == "live" then
        return "live", (type(ageStr) == "string" and ageStr ~= "") and ageStr or "Live"
    end
    return "anchored", "Anchored"
end

function H.activeDeepTf(self)
    if self._mode == "deepdive" then
        local dd = self._views and self._views.deepdive
        local tf = (dd and dd._tfKey) or self._pendingDeepTf
        if type(tf) == "string" and tf ~= "" then
            local up = tf:upper()
            if up == "1H" or up == "4H" or up == "1D" then
                return up
            end
        end
        return "1H"
    end
    if self._activeView == "view2" then
        local v2 = self._views and self._views.view2
        local wk = (v2 and (v2.corrWindow or v2.corrWinKey)) or "24H"
        local up = tostring(wk):upper()
        if up == "24H" or up == "24" or up == "1D" then
            return "1H"
        end
        return "1D"
    elseif self._activeView == "top20" then
        return "1H"
    end
    local v1 = self._views and self._views.view1
    local tf = v1 and v1.tfKey
    if type(tf) == "string" and tf ~= "" then
        local up = tf:upper()
        if up == "7D" or up == "5D" or up == "1M" or up == "3M" or up == "ALL" or up == "1W" then
            return "1D"
        elseif up == "4H" then
            return "4H"
        end
        return "1H"
    end
    if v1 and type(v1._trendTfKey) == "string" and v1._trendTfKey ~= "" then
        local up = v1._trendTfKey:upper()
        if up == "1H" or up == "4H" or up == "1D" then
            return up
        end
    end
    return "1H"
end

function H.viewFrame(v)
    if not v then return nil end
    if type(v.GetFrame) == "function" then
        return v:GetFrame()
    end
    return v.frame
end

function H.formatPrice(val)
    local ch = H.charts()
    if ch and type(ch.FormatGold) == "function" then
        return ch.FormatGold(val, 2, false)
    end
    local n = tonumber(val)
    if not n or n ~= n then return "--" end
    return format("%.2fg", n)
end

function H.formatPct(val)
    local ch = H.charts()
    if ch and type(ch.FormatPct) == "function" then
        return ch.FormatPct(val, 2, true)
    end
    local n = tonumber(val)
    if not n or n ~= n then return "--" end
    return format("%+.2f%%", n)
end

function H.showTooltip(owner, title, line1, line2)
    local tip = _G.GameTooltip
    if not (tip and tip.SetOwner and tip.SetText) then return end
    H._tipOwner = owner
    tip:SetOwner(owner, "ANCHOR_BOTTOM")
    tip:SetText(tostring(title or ""), 0.945, 0.961, 0.976, 1)
    if line1 then
        tip:AddLine(tostring(line1), 0.796, 0.835, 0.882, true)
    end
    if line2 then
        tip:AddLine(tostring(line2), 0.580, 0.639, 0.722, true)
    end
    tip:Show()
end

function H.hideTooltip()
    H._tipOwner = nil
    if _G.GameTooltip and _G.GameTooltip.Hide then
        _G.GameTooltip:Hide()
    end
end

function H.hideOwnedTooltip()
    local owned = H._tipOwner
    if not owned then return end
    H._tipOwner = nil
    local tip = _G.GameTooltip
    if not (tip and tip.Hide) then return end
    if type(tip.GetOwner) == "function" then
        local ok, cur = pcall(tip.GetOwner, tip)
        if ok and cur ~= nil and cur ~= owned then
            return
        end
    end
    tip:Hide()
end

function H.cleanupShellHoverAndChrome(self)
    if not self then return end
    H.hideSearchDropdown(self)
    if self._searchBox and self._searchBox.ClearFocus then
        pcall(self._searchBox.ClearFocus, self._searchBox)
    end
    if type(self._segBtns) == "table" then
        for _, b in pairs(self._segBtns) do
            if type(b) == "table" then b._hovered = false end
        end
    end
    if type(self._chips) == "table" then
        for i = 1, #self._chips do
            if type(self._chips[i]) == "table" then self._chips[i]._hovered = false end
        end
    end
    H.hideOwnedTooltip()
end

---------------------------------------------------------------------------------------------------
-- 2. Snapshot Options & Child View Lifecycle (Lazy Once, Zero Redraw Allocations)
---------------------------------------------------------------------------------------------------
function H.getSnapshotOpts(self)
    local opts = self._opts
    if opts and type(opts.getSnapshotOpts) == "function" then
        local ok, res = pcall(opts.getSnapshotOpts)
        if ok and type(res) == "table" then
            return res
        end
    end
    return nil
end

function H.makeChildOpts(self)
    if self._childOpts then return self._childOpts end
    self._childOpts = {
        onOpenDeepDive = function(itemIDOrTicker, fromView, tfKey)
            self:OpenDeepDive(itemIDOrTicker, fromView or self._activeView, tfKey)
        end,
        onBack = function()
            self:BackFromDeepDive()
        end,
        onSelectTicker = function(itemIDOrTicker)
            if itemIDOrTicker ~= nil and itemIDOrTicker ~= "" then
                if self._mode == "deepdive" then
                    self._deepTarget = itemIDOrTicker
                    H.syncSwitcherVisuals(self)
                else
                    self._selectedTicker = itemIDOrTicker
                end
                H.syncQuickChips(self)
            end
        end,
        onRefresh = function()
            self:Refresh(true)
        end,
        getSnapshotOpts = function()
            return H.getSnapshotOpts(self)
        end,
    }
    return self._childOpts
end

function H.ensureChildView(self, key)
    if self._views[key] then return self._views[key] end
    local mod = nil
    if key == "view1" then
        mod = ns.GoblinFinanceView1
    elseif key == "view2" then
        mod = ns.GoblinFinanceView2
    elseif key == "top20" then
        mod = ns.GoblinFinanceTop20UI
    elseif key == "deepdive" then
        mod = ns.GoblinFinanceDeepDive
    end
    if not (mod and type(mod.Create) == "function") then
        return nil
    end
    local child = mod.Create(self._body, H.makeChildOpts(self))
    if not child then return nil end
    local cf = H.viewFrame(child)
    if cf and cf.ClearAllPoints and cf.SetAllPoints then
        cf:ClearAllPoints()
        cf:SetAllPoints(self._body)
    end
    if child.Hide then child:Hide() end
    self._views[key] = child
    return child
end

function H.activeChildKey(self)
    if self._mode == "deepdive" then return "deepdive" end
    return self._activeView
end

---------------------------------------------------------------------------------------------------
-- 3. Header Visual State Sync (Switcher, Deep Dive Pill, Chips, Freshness, Autocomplete)
---------------------------------------------------------------------------------------------------
function H.syncSwitcherVisuals(self)
    local isDeep = (self._mode == "deepdive")
    local act = self._activeView
    local ret = self._deepReturnView or act

    for i = 1, #C.VIEW_KEYS do
        local k = C.VIEW_KEYS[i]
        local btn = self._segBtns[k]
        if btn then
            local isSel = (not isDeep) and (act == k)
            local isRet = isDeep and (ret == k)
            if isSel then
                H.setVertCol(btn._bg, C.COL.bgSegActive, 1.0)
                btn._bg:Show()
                H.setTextCol(btn._txt, C.COL.textWhite)
            elseif isRet then
                H.setVertCol(btn._bg, C.COL.bgSegReturn, 1.0)
                btn._bg:Show()
                H.setTextCol(btn._txt, C.COL.textLight)
            elseif btn._hovered then
                H.setVertCol(btn._bg, C.COL.bgChipHover, 1.0)
                btn._bg:Show()
                H.setTextCol(btn._txt, C.COL.textPrimary)
            else
                btn._bg:Hide()
                H.setTextCol(btn._txt, C.COL.textSoft)
            end
        end
    end

    if self._backBtn then
        self._backBtn:SetShown(isDeep)
        if isDeep then
            local retLbl
            if ret == "view2" then
                retLbl = "<- View 2"
            elseif ret == "top20" then
                retLbl = "<- Top 20"
            else
                retLbl = "<- View 1"
            end
            self._backBtn._txt:SetText(retLbl)
        end
    end
end

function H.resolveActiveSymbol(self, target)
    local tgt = target or self._selectedTicker or "LOTUS"
    if type(tgt) == "string" then
        local up = tgt:upper():gsub("^%s+", ""):gsub("%s+$", "")
        if C.QUICK_CHIP_SET[up] then return up end
        local asNum = tonumber(up)
        if asNum then tgt = floor(asNum) end
    end
    local m = H.model()
    if type(tgt) == "number" then
        local id = floor(tgt)
        local byId = m and m._top20Helpers and m._top20Helpers.FLAGSHIP_BY_ID
        local sp = byId and byId[id]
        if sp and type(sp.sym) == "string" and sp.sym ~= "" then
            return sp.sym
        end
        if not self:IsShown() then
            return tostring(id)
        end
    elseif not self:IsShown() then
        local s = tostring(tgt):upper()
        if #s > 8 then s = s:sub(1, 8) end
        return s
    end
    local v1 = self._views and self._views.view1
    local v1Sec = v1 and v1._snapshot and v1._snapshot.security
    if v1Sec and (v1Sec.sym == tgt or v1Sec.itemID == tgt) and type(v1Sec.sym) == "string" and v1Sec.sym ~= "" then
        return v1Sec.sym
    end
    if m and type(m.GetSecurityQuote) == "function" then
        local ok, sec = pcall(m.GetSecurityQuote, tgt, H.getSnapshotOpts(self))
        if ok and type(sec) == "table" and type(sec.sym) == "string" and sec.sym ~= "" then
            return sec.sym
        end
    end
    local s = tostring(tgt):upper()
    if #s > 8 then s = s:sub(1, 8) end
    return s
end

function H.resolveChipTooltipTitle(self, sym)
    local m = H.model()
    if m and type(m.GetSecurityQuote) == "function" then
        local ok, sec = pcall(m.GetSecurityQuote, sym, H.getSnapshotOpts(self))
        if ok and type(sec) == "table" then
            local name = (type(sec.name) == "string" and not H.isSecret(sec.name) and sec.name ~= "") and sec.name or nil
            local px = tonumber(sec.lastPrice)
            if name and px and px > 0 and px == px then
                return format("%s - %s (%s)", sym, name, H.formatPrice(px))
            elseif name then
                return format("%s - %s", sym, name)
            elseif px and px > 0 and px == px then
                return format("%s (%s)", sym, H.formatPrice(px))
            end
        end
    end
    return sym
end

function H.syncQuickChips(self)
    if self._mode == "deepdive" then
        for i = 1, #self._chips do
            self._chips[i]:Hide()
        end
        return
    end
    local activeSym = (self._activeView == "view1") and H.resolveActiveSymbol(self, self._selectedTicker) or nil
    for i = 1, #self._chips do
        local chip = self._chips[i]
        local isAct = (self._activeView == "view1") and (chip._sym == activeSym)
        if isAct then
            H.setVertCol(chip._bg, C.COL.bgChipActive)
            H.setVertCol(chip._brd, C.COL.borderSky)
            H.setTextCol(chip._txt, C.COL.textWhite)
        elseif chip._hovered then
            H.setVertCol(chip._bg, C.COL.bgChipHover)
            H.setVertCol(chip._brd, C.COL.borderCobalt)
            H.setTextCol(chip._txt, C.COL.textPrimary)
        else
            H.setVertCol(chip._bg, C.COL.bgChip)
            H.setVertCol(chip._brd, C.COL.borderStrong)
            H.setTextCol(chip._txt, C.COL.textSoft)
        end
    end
end

function H.syncStatusBadge(self)
    if not self._statusPill then return end
    local meta = H.getFreshnessMeta(self)
    local realmTag = H.resolveRealmTag(meta)
    local tier, pillLabel = H.classifyFreshness(meta)
    local bgCol, brdCol, txtCol, dotCol
    if tier == "live" then
        bgCol, brdCol, txtCol, dotCol = C.COL.bgLivePill, C.COL.borderLive, C.COL.textLive, C.COL.dotLive
    elseif tier == "stale" then
        bgCol, brdCol, txtCol, dotCol = C.COL.bgStalePill, C.COL.borderStale, C.COL.textStale, C.COL.dotStale
    else
        bgCol, brdCol, txtCol, dotCol = C.COL.bgAnchoredPill, C.COL.borderAnchored, C.COL.textAnchored, C.COL.dotAnchored
    end
    H.setVertCol(self._statusPill._bg, bgCol)
    H.setVertCol(self._statusPill._brd, brdCol)
    H.setTextCol(self._statusTxt, txtCol)
    H.setVertCol(self._statusDot, dotCol)
    self._statusTier = tier
    self._statusRealmTag = realmTag
    self._statusTxt:SetText(realmTag .. " | " .. pillLabel)
end

function H.showStatusTooltip(self, owner)
    if not self._statusMeta then
        H.syncStatusBadge(self)
    end
    local meta = self._statusMeta
    local tier = self._statusTier or "anchored"
    local realmTag = self._statusRealmTag or H.resolveRealmTag(meta)
    local statusDesc
    if tier == "live" then
        statusDesc = "Live AH Snapshot"
    elseif tier == "stale" then
        statusDesc = "Stale AH Snapshot (6h-24h)"
    elseif meta and meta.ageSec ~= nil and meta.ageSec > 86400 and meta.dataMode ~= "anchored" then
        statusDesc = "Aged AH Snapshot (>24h)"
    else
        statusDesc = "Anchored Baseline"
    end
    local econLbl = (meta and meta.econKey) or "Unknown"
    local ageLbl
    if meta and meta.ageSec ~= nil and meta.dataMode ~= "anchored" then
        ageLbl = H.formatAgeDetailed(meta.ageSec) or meta.ageStr or "Unknown"
    elseif meta and meta.dataMode == "live" then
        ageLbl = meta.ageStr or "Live"
    else
        ageLbl = "No live scan (anchored)"
    end
    local countLbl
    if meta and meta.itemCount ~= nil then
        if meta.itemCount > 0 then
            countLbl = H.formatInt(meta.itemCount) .. " items"
        else
            countLbl = "0 items (baseline)"
        end
    else
        countLbl = "--"
    end
    local line1 = format("Economy: %s | Scan age: %s | Tracked: %s", econLbl, ageLbl, countLbl)
    local line2 = "AZX = Azeroth Exchange realm feed. Tiers: <6h Live (green), 6h-24h Stale (amber), >24h or Anchored (sky-slate)."
    H.showTooltip(owner, realmTag .. " - " .. statusDesc, line1, line2)
end

function H.hideSearchDropdown(self)
    self._searchSeq = (self._searchSeq or 0) + 1
    if self._searchDD then
        self._searchDD:Hide()
    end
end

function H.populateSearchDropdown(self, query)
    local dd = self._searchDD
    if not dd then return {} end
    local m = H.model()
    local results = {}
    if m and type(m.SearchSecurities) == "function" then
        local ok, list = pcall(m.SearchSecurities, query or "", C.MAX_SEARCH_ROWS, H.getSnapshotOpts(self))
        if ok and type(list) == "table" then
            results = list
        end
    end
    self._searchResults = results

    local n = min(#results, C.MAX_SEARCH_ROWS)
    if n <= 0 then
        for i = 1, C.MAX_SEARCH_ROWS do
            self._searchRows[i]:Hide()
        end
        self._searchEmpty:Show()
        dd:SetHeight(42)
        dd:Show()
        return results
    end

    self._searchEmpty:Hide()
    for i = 1, C.MAX_SEARCH_ROWS do
        local row = self._searchRows[i]
        local rec = results[i]
        if rec then
            row._item = rec
            row._symTxt:SetText(tostring(rec.sym or ""))
            row._nameTxt:SetText(tostring(rec.name or ""))
            row._priceTxt:SetText(H.formatPrice(rec.lastPrice))
            local pct = tonumber(rec.dayPct)
            if pct == nil or pct ~= pct then
                row._pctTxt:SetText("--")
                H.setTextCol(row._pctTxt, C.COL.textSecondary)
            else
                row._pctTxt:SetText(H.formatPct(pct))
                if pct > 0.005 then
                    H.setTextCol(row._pctTxt, C.COL.upText)
                elseif pct < -0.005 then
                    H.setTextCol(row._pctTxt, C.COL.downText)
                else
                    H.setTextCol(row._pctTxt, C.COL.neutralText)
                end
            end
            row:Show()
        else
            row._item = nil
            row:Hide()
        end
    end
    dd:SetHeight(10 + n * C.SEARCH_ROW_H)
    dd:Show()
    return results
end

function H.clearExternalSearchBox()
    local extBox = ns.app and ns.app.ui and ns.app.ui.searchBox
    if extBox and extBox.GetText and extBox.SetText then
        local cur = extBox:GetText()
        if cur and cur ~= "" then
            extBox:SetText("")
        end
    end
end

function H.selectSearchResult(self, rec)
    if not rec then return end
    local target = rec.itemID or rec.sym
    H.hideSearchDropdown(self)
    if self._searchBox then
        self._suppressSearch = true
        self._searchBox:SetText("")
        self._suppressSearch = false
        if self._searchPlaceholder then self._searchPlaceholder:Show() end
        if self._searchClearBtn then self._searchClearBtn:Hide() end
        if self._searchBox.ClearFocus then self._searchBox:ClearFocus() end
    end
    H.clearExternalSearchBox()
    local fromView = (self._mode == "deepdive") and (self._deepReturnView or self._activeView) or self._activeView
    self:OpenDeepDive(target, fromView, H.activeDeepTf(self))
end

---------------------------------------------------------------------------------------------------
-- 4. Responsive Header & Body Layout (1100x620 .. 1600x960+)
---------------------------------------------------------------------------------------------------
function H.layoutHeader(self, width)
    local w = max(640, floor((tonumber(width) or 0) + 0.5))
    local isDeep = (self._mode == "deepdive")

    -- Right cluster widths: Refresh (64) + gap (6) + Status pill (132..160) + rightPad (10)
    local refreshW = 64
    local statusW = (w >= 1120) and 160 or 132
    local rightReserved = 10 + refreshW + 6 + statusW + 10
    if self._statusPill then
        self._statusPill:SetWidth(statusW)
    end

    -- Check whether standard left cluster leaves >= 84px for search (prevents overlap below w=718 in Deep Dive)
    local stdBackW = isDeep and (((w >= 960) and 80 or 72) + 8) or 0
    local stdLeft = (10 + 24 + 6 + 90) + 10 + 184 + 8 + stdBackW
    local compactHdr = (w - stdLeft - rightReserved) < 84

    -- Left cluster: Brand (logo + GOBLIN FINANCE pill) + Switcher
    local brandGap = compactHdr and 4 or 6
    local brandBadgeW = compactHdr and 56 or 90
    if self._brandBadge and self._brandLogo then
        self._brandBadge:ClearAllPoints()
        self._brandBadge:SetPoint("LEFT", self._brandLogo, "RIGHT", brandGap, 0)
        self._brandBadge:SetSize(brandBadgeW, 20)
        if self._brandBadgeFs then
            self._brandBadgeFs:SetText(compactHdr and "GF" or "GOBLIN FINANCE")
        end
    end
    local brandW = 10 + 24 + brandGap + brandBadgeW

    local segBtnW = compactHdr and 48 or 58
    local segStep = segBtnW + 2
    local segW = 10 + segBtnW * 3
    local curX = brandW + (compactHdr and 6 or 10)
    if self._segTrack then
        self._segTrack:ClearAllPoints()
        self._segTrack:SetPoint("LEFT", self._header, "LEFT", curX, 0)
        self._segTrack:SetSize(segW, 28)
    end
    if self._segBtns then
        local keys = C.VIEW_KEYS
        for i = 1, #keys do
            local b = self._segBtns[keys[i]]
            if b then
                b:ClearAllPoints()
                b:SetSize(segBtnW, 22)
                b:SetPoint("LEFT", self._segTrack, "LEFT", 3 + (i - 1) * segStep, 0)
            end
        end
    end
    curX = curX + segW + (compactHdr and 6 or 8)

    -- Deep Dive Back button (only visible in Deep Dive mode; redundant DEEP DIVE pill removed)
    if isDeep then
        local backW = compactHdr and 64 or ((w >= 960) and 80 or 72)
        if self._backBtn then
            self._backBtn:ClearAllPoints()
            self._backBtn:SetPoint("LEFT", self._header, "LEFT", curX, 0)
            self._backBtn:SetSize(backW, 26)
        end
        curX = curX + backW + (compactHdr and 6 or 8)
    end

    local availMid = max(48, w - curX - rightReserved)

    -- Budget Search EditBox + Quick Ticker Chips inside availMid (chips hidden in Deep Dive)
    local chipW = 46
    local chipGap = 4
    local minSearchW = min(148, availMid)
    local prefSearchW
    local maxSearchW
    if isDeep then
        prefSearchW = (w >= 1280) and 320 or ((w >= 1060) and 272 or 216)
        maxSearchW = 340
    else
        prefSearchW = (w >= 1280) and 220 or ((w >= 1060) and 188 or 158)
        maxSearchW = 236
    end

    local chipsBudget = availMid - minSearchW - 8
    local showChips = 0
    if (not isDeep) and chipsBudget >= chipW then
        showChips = min(#self._chips, floor((chipsBudget + chipGap) / (chipW + chipGap)))
    end
    if showChips == 1 then showChips = 0 end -- avoid orphan single chip when tight

    local chipsTotalW = (showChips > 0) and (showChips * chipW + (showChips - 1) * chipGap) or 0
    local searchW = min(availMid, min(maxSearchW, max(minSearchW, min(prefSearchW, availMid - (showChips > 0 and (chipsTotalW + 8) or 0)))))

    if self._searchWrap then
        self._searchWrap:ClearAllPoints()
        self._searchWrap:SetPoint("LEFT", self._header, "LEFT", curX, 0)
        self._searchWrap:SetSize(searchW, 26)
    end
    if self._searchDD then
        self._searchDD:SetWidth(max(260, min(380, searchW + 64)))
    end

    local chipX = curX + searchW + 8
    for i = 1, #self._chips do
        local chip = self._chips[i]
        if i <= showChips then
            chip:ClearAllPoints()
            chip:SetPoint("LEFT", self._header, "LEFT", chipX + (i - 1) * (chipW + chipGap), 0)
            chip:SetSize(chipW, 22)
            chip:Show()
        else
            chip:Hide()
        end
    end
end

---------------------------------------------------------------------------------------------------
-- 5. Instance Public API
---------------------------------------------------------------------------------------------------
function Methods:GetFrame()
    return self.frame
end

function Methods:IsShown()
    return self.frame and self.frame.IsShown and self.frame:IsShown() and true or false
end

function Methods:CloseDropdown()
    H.hideSearchDropdown(self)
end

function Methods:GetState()
    return {
        mode = self._mode,
        activeView = self._activeView,
        deepReturnView = self._deepReturnView,
        selectedTicker = self._selectedTicker,
        deepTarget = self._deepTarget,
        shown = self:IsShown(),
    }
end

function Methods:Layout(w, h)
    local rw = tonumber(w)
    local rh = tonumber(h)
    if (not rw or rw < 100) and self.frame and self.frame.GetWidth then
        rw = tonumber(self.frame:GetWidth()) or 0
    end
    if (not rh or rh < 100) and self.frame and self.frame.GetHeight then
        rh = tonumber(self.frame:GetHeight()) or 0
    end
    if not rw or rw < 100 then rw = 1180 end
    if not rh or rh < 100 then rh = 720 end

    self._lastW = rw
    self._lastH = rh
    H.layoutHeader(self, rw)

    local bodyW = max(320, rw)
    local bodyH = max(240, rh - C.HEADER_H)
    local actKey = H.activeChildKey(self)
    local child = self._views[actKey]
    if child and type(child.Layout) == "function" then
        child._lastShellW = bodyW
        child._lastShellH = bodyH
        child:Layout(bodyW, bodyH)
    end
end

function Methods:CancelPendingHydration()
    if self._hydratePending then
        self._hydrateGen = (self._hydrateGen or 0) + 1
        self._hydratePending = false
        self._hydratePendingSig = nil
        self._lastRenderSig = nil
        if self._fallbackFs and self._fallbackFs._mmLoadingPlaceholder then
            self._fallbackFs._mmLoadingPlaceholder = nil
            self._fallbackFs:Hide()
        end
    end
end

function Methods:Render(force)
    if force then
        self:Invalidate()
    end

    H.syncSwitcherVisuals(self)
    H.syncQuickChips(self)
    H.syncStatusBadge(self)

    local rw = (self.frame and self.frame.GetWidth and tonumber(self.frame:GetWidth())) or self._lastW or 1180
    local rh = (self.frame and self.frame.GetHeight and tonumber(self.frame:GetHeight())) or self._lastH or 720
    if rw <= 100 then rw = self._lastW or 1180 end
    if rh <= 100 then rh = self._lastH or 720 end
    H.layoutHeader(self, rw)

    local actKey = H.activeChildKey(self)
    local snapOpts = H.getSnapshotOpts(self)
    local bodyW = max(320, rw)
    local bodyH = max(240, rh - C.HEADER_H)
    local econKey = snapOpts and (snapOpts.econ or snapOpts.economy or snapOpts.econKey) or ""
    local priceRev = (type(ns.GetPriceDataRevision) == "function" and ns.GetPriceDataRevision())
        or (ns.priceCacheEpoch or 0)
    local nowSec = H.nowSec(snapOpts)
    local timeBucket = (type(snapOpts) == "table" and tonumber(snapOpts.now)) and floor(tonumber(snapOpts.now)) or floor(nowSec / 60)
    local top20Sig = ""
    if actKey == "top20" then
        local invVer = (ns.Analytics and ns.Analytics.Inventory and tonumber(ns.Analytics.Inventory.version)) or 0
        local ownRev = (ns.app and tonumber(ns.app.ownershipRev)) or 0
        local accVer = 0
        if ns.Analytics and ns.Analytics.Store then
            accVer = tonumber(ns.Analytics.Store.accountingVersion) or tonumber(ns.Analytics.Store.version) or 0
        end
        local stockMutRev = (ns.StockPortfolioModel and tonumber(ns.StockPortfolioModel._mutationRev)) or 0
        local sentRev = (ns.GoblinFinanceTop20 and type(ns.GoblinFinanceTop20.GetSentimentRev) == "function"
            and tonumber(ns.GoblinFinanceTop20.GetSentimentRev())) or 0
        local ahCut = (type(ns.GetDynamicAHCut) == "function" and tonumber(ns.GetDynamicAHCut())) or 0.05
        if ahCut ~= ahCut then ahCut = 0.05 end
        local t20View = self._views and self._views.top20
        local rScope = (t20View and t20View._recipeScope)
            or (type(_G.MerchantMasterDB) == "table" and _G.MerchantMasterDB.top20RecipeScope) or "all"
        local profRev = (ns.app and tonumber(ns.app.profRev)) or 0
        top20Sig = "|" .. tostring(invVer) .. "|" .. tostring(ownRev) .. "|" .. tostring(accVer)
            .. "|" .. tostring(stockMutRev) .. "|" .. tostring(floor(ahCut * 1000 + 0.5)) .. "|" .. tostring(sentRev)
            .. "|" .. tostring(rScope) .. "|" .. tostring(profRev)
    end
    local v1 = self._views and self._views.view1
    local v2 = self._views and self._views.view2
    local dd = self._views and self._views.deepdive
    local renderSig = tostring(self._invalEpoch or 0) .. "|" .. tostring(actKey) .. "|"
        .. tostring(self._selectedTicker or "") .. "|" .. tostring(self._deepTarget or "") .. "|"
        .. tostring((v1 and v1.tfKey) or "") .. "|" .. tostring((dd and dd._tfKey) or "") .. "|"
        .. tostring((v2 and (v2.corrWindow or v2.corrWinKey)) or "") .. "|" .. tostring((v2 and v2.showTickersInRRG) == true) .. "|"
        .. tostring(econKey) .. "|" .. tostring(priceRev) .. "|" .. tostring(timeBucket) .. top20Sig .. "|"
        .. tostring(floor(bodyW)) .. "x" .. tostring(floor(bodyH))

    local existingChild = self._views and self._views[actKey]
    local alreadyShown = existingChild and (type(existingChild.IsShown) == "function") and existingChild:IsShown() or false
    if (not force) and existingChild and alreadyShown and (not existingChild._dirty) and (not self._pendingDeepTf) and self._lastRenderSig == renderSig then
        return
    end

    local function renderBodyNow()
        local child = H.ensureChildView(self, actKey)
        for k, v in pairs(self._views) do
            if k ~= actKey and v and v.Hide and (type(v.IsShown) ~= "function" or v:IsShown()) then
                v:Hide()
            end
        end

        if not child then
            if self._fallbackFs then
                self._fallbackFs._mmLoadingPlaceholder = nil
                self._fallbackFs:SetText("Goblin Finance view module '" .. tostring(actKey) .. "' is not loaded.")
                self._fallbackFs:Show()
            end
            return
        end

        if self._fallbackFs then
            self._fallbackFs._mmLoadingPlaceholder = nil
            self._fallbackFs:Hide()
        end

        local childShown = (type(child.IsShown) == "function") and child:IsShown() or false
        local willSetData = (type(child.SetData) == "function")
        if type(child.Layout) == "function" and (child._lastShellW ~= bodyW or child._lastShellH ~= bodyH) then
            child._lastShellW = bodyW
            child._lastShellH = bodyH
            local prevSnap = child._snapshot or child._snap
            child:Layout(bodyW, bodyH, willSetData)
            if prevSnap then child._renderedOnce = true end
        end
        if type(child.SetData) == "function" then
            if actKey == "view1" then
                child:SetData(self._selectedTicker, nil, snapOpts)
            elseif actKey == "view2" then
                child:SetData(nil, nil, snapOpts)
            elseif actKey == "top20" then
                child:SetData(nil, snapOpts)
            elseif actKey == "deepdive" then
                local retLbl
                if self._deepReturnView == "view2" then
                    retLbl = "View 2"
                elseif self._deepReturnView == "top20" then
                    retLbl = "Top 20"
                else
                    retLbl = "View 1"
                end
                local ddTf = self._pendingDeepTf
                self._pendingDeepTf = nil
                child:SetData(self._deepTarget or self._selectedTicker or "TITAN", ddTf, retLbl, snapOpts)
            end
        end
        if not childShown and type(child.Show) == "function" then
            child:Show()
        elseif type(child.SetData) ~= "function" and type(child.Render) == "function" then
            child:Render()
        end
        self._lastRenderSig = renderSig
        self._renderSeq = (self._renderSeq or 0) + 1
    end

    local deferHydrate = (not force)
        and (ns.app and ns.app._deferOpenHydration == true)
        and (_G.C_Timer and type(_G.C_Timer.After) == "function")
        and self:IsShown()
    if deferHydrate then
        for k, v in pairs(self._views) do
            if k ~= actKey and v and v.Hide and (type(v.IsShown) ~= "function" or v:IsShown()) then
                v:Hide()
            end
        end
        if existingChild and (existingChild._renderedOnce or existingChild._snapshot or existingChild._snap) then
            if not alreadyShown and type(existingChild.Show) == "function" then
                existingChild:Show()
            end
            if self._fallbackFs then
                self._fallbackFs._mmLoadingPlaceholder = nil
                self._fallbackFs:Hide()
            end
        elseif self._fallbackFs then
            self._fallbackFs._mmLoadingPlaceholder = true
            self._fallbackFs:SetText("Updating market data...")
            self._fallbackFs:Show()
        end
        if self._hydratePending and self._hydratePendingSig == renderSig then
            return
        end
        self._hydrateGen = (self._hydrateGen or 0) + 1
        local myGen = self._hydrateGen
        self._hydratePending = true
        self._hydratePendingSig = renderSig
        _G.C_Timer.After(0, function()
            if self._hydrateGen ~= myGen or not self:IsShown() then return end
            if ns.app and (ns.app._minimized or (ns.app.panel and ns.app.panel.IsShown and not ns.app.panel:IsShown())) then
                return
            end
            self._hydratePending = false
            self._hydratePendingSig = nil
            renderBodyNow()
            if ns.app and ns.app.activeTab == "goblin_finance" and ns.app._computeViewStamp then
                ns.app._renderedViewStamp = ns.app._computeViewStamp("goblin_finance")
                ns.app._renderedViewTab = "goblin_finance"
            end
        end)
        return
    end

    self._hydrateGen = (self._hydrateGen or 0) + 1
    self._hydratePending = false
    self._hydratePendingSig = nil
    renderBodyNow()
end

function Methods:Refresh(force)
    if force then
        self:Invalidate()
    end
    self:Render(false)
end

function H.invalidateShellViews(self)
    self._invalEpoch = (self._invalEpoch or 0) + 1
    self._lastRenderSig = nil
    for _, v in pairs(self._views) do
        if v then
            v._snapshot = nil
            v._snap = nil
            v._snapshotOpts = nil
            v.snapshotOpts = nil
            v._isDirectSnap = false
            v._dirty = true
        end
    end
end

function Methods:Invalidate()
    self:CancelPendingHydration()
    H.invalidateShellViews(self)
    local m = H.model()
    if m and type(m.Invalidate) == "function" then
        m.Invalidate()
    end
    if ns.GoblinFinanceTop20 and type(ns.GoblinFinanceTop20.Invalidate) == "function" then
        ns.GoblinFinanceTop20.Invalidate()
    end
end

function Methods:Show(skipRender)
    if self.frame and self.frame.Show then
        self.frame:Show()
    end
    if not skipRender then
        self:Render(false)
    end
end

function Methods:Hide()
    self:CancelPendingHydration()
    H.cleanupShellHoverAndChrome(self)
    for _, v in pairs(self._views) do
        if v and type(v.Hide) == "function" and (type(v.IsShown) ~= "function" or v:IsShown()) then
            v:Hide()
        end
    end
    if self.frame and self.frame.Hide then
        self.frame:Hide()
    end
end

function Methods:SetView(key)
    self:CancelPendingHydration()
    local norm = H.saveActiveView(key)
    self._activeView = norm
    self._mode = "main"
    self._pendingDeepTf = nil
    H.hideSearchDropdown(self)
    if self:IsShown() then
        self:Render(false)
    else
        H.syncSwitcherVisuals(self)
        H.syncQuickChips(self)
        H.layoutHeader(self, self._lastW or 1180)
    end
end

function Methods:OpenDeepDive(itemIDOrTicker, fromViewKey, tfKey)
    self:CancelPendingHydration()
    local retView = (fromViewKey ~= nil) and H.normViewKey(fromViewKey) or self._activeView
    self._deepReturnView = retView
    self._mode = "deepdive"
    if itemIDOrTicker ~= nil and itemIDOrTicker ~= "" then
        self._deepTarget = itemIDOrTicker
    elseif not self._deepTarget then
        self._deepTarget = self._selectedTicker or "TITAN"
    end
    if type(tfKey) == "string" and tfKey ~= "" then
        self._pendingDeepTf = tfKey
    else
        self._pendingDeepTf = nil
    end
    H.hideSearchDropdown(self)
    if self._opts and type(self._opts.onOpenDeepDive) == "function" then
        pcall(self._opts.onOpenDeepDive, self._deepTarget, retView, tfKey)
    end
    if self:IsShown() then
        self:Render(false)
    else
        H.syncSwitcherVisuals(self)
        H.syncQuickChips(self)
        H.layoutHeader(self, self._lastW or 1180)
    end
end

function Methods:BackFromDeepDive()
    self:CancelPendingHydration()
    local targetView = self._deepReturnView or self._activeView or "view1"
    self._mode = "main"
    self._pendingDeepTf = nil
    self._activeView = H.saveActiveView(targetView)
    H.hideSearchDropdown(self)
    if self._opts and type(self._opts.onBack) == "function" then
        pcall(self._opts.onBack, targetView)
    end
    if self:IsShown() then
        self:Render(false)
    else
        H.syncSwitcherVisuals(self)
        H.syncQuickChips(self)
        H.layoutHeader(self, self._lastW or 1180)
    end
end

function Methods:ApplyExternalSearch(query, openFirst)
    local q = type(query) == "string" and query:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if self._searchBox then
        self._suppressSearch = true
        self._searchBox:SetText(q)
        self._suppressSearch = false
        if self._searchPlaceholder then self._searchPlaceholder:SetShown(q == "") end
        if self._searchClearBtn then self._searchClearBtn:SetShown(q ~= "") end
    end
    if q == "" then
        H.hideSearchDropdown(self)
        H.clearExternalSearchBox()
        return {}
    end
    self._searchSeq = (self._searchSeq or 0) + 1
    local results = H.populateSearchDropdown(self, q)
    if openFirst and results and results[1] then
        H.selectSearchResult(self, results[1])
    end
    return results
end

---------------------------------------------------------------------------------------------------
-- 6. Shell Construction (Single-Pass Pre-Allocation of All Header & Dropdown Widgets)
---------------------------------------------------------------------------------------------------
function H.buildHeader(self, root)
    local hdr = CreateFrame("Frame", nil, root)
    hdr:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, 0)
    hdr:SetHeight(C.HEADER_H)
    local hdrBg = hdr:CreateTexture(nil, "BACKGROUND", nil, 0)
    hdrBg:SetAllPoints(hdr)
    H.setTexCol(hdrBg, C.COL.bgHeader)
    local hdrSep = hdr:CreateTexture(nil, "BORDER", nil, 2)
    hdrSep:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
    hdrSep:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    hdrSep:SetHeight(1)
    H.setTexCol(hdrSep, C.COL.border)
    self._header = hdr

    -- Left Brand: logo_gf.tga + "GOBLIN FINANCE" pill
    local logo = hdr:CreateTexture(nil, "ARTWORK", nil, 2)
    logo:SetSize(24, 24)
    logo:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    if logo.SetTexture then logo:SetTexture(H.asset("logo_gf.tga")) end
    self._brandLogo = logo

    local badge = CreateFrame("Frame", nil, hdr)
    badge:SetSize(90, 20)
    badge:SetPoint("LEFT", logo, "RIGHT", 6, 0)
    H.createPillSurface(badge, C.COL.bgBadge, C.COL.borderCobalt, "BACKGROUND", 1)
    local badgeFs = badge:CreateFontString(nil, "OVERLAY")
    H.applyFont(badgeFs, 8.5, "semibold")
    badgeFs:SetPoint("CENTER", badge, "CENTER", 0, 0)
    badgeFs:SetText("GOBLIN FINANCE")
    H.setTextCol(badgeFs, C.COL.textBadge)
    self._brandBadge = badge
    self._brandBadgeFs = badgeFs

    -- Segmented Switcher: View 1 | View 2 | Top 20
    local segTrack = CreateFrame("Frame", nil, hdr)
    segTrack:SetSize(184, 28)
    H.createCardSurface(segTrack, C.COL.bgInput, C.COL.borderStrong, "BACKGROUND", 1)
    self._segTrack = segTrack
    self._segBtns = {}

    local segSpecs = {
        { key = "view1", label = "View 1", tipTitle = "View 1 - Market Overview", tipDesc = "Real AH snapshot indices, multi-pane chart, movers, 8 real WoW markets, whole-realm breadth, and verified Forever economic calendar." },
        { key = "view2", label = "View 2", tipTitle = "View 2 - Quant Screener & RRG", tipDesc = "Real AH snapshot internals, 8 real WoW markets treemap, JdK RRG rotation, 35-item quant screener, and 8x8 Pearson correlation." },
        { key = "top20", label = "Top 20", tipTitle = "Top 20 - Craft, Flip & Sell Windows", tipDesc = "Actionable Top 20 Craft-and-Flip setups across the live realm market and Top 20 sell windows from your own tradable inventory." },
    }
    for i, sp in ipairs(segSpecs) do
        local btn = CreateFrame("Button", nil, segTrack)
        btn:SetSize(58, 22)
        btn:SetPoint("LEFT", segTrack, "LEFT", 3 + (i - 1) * 60, 0)
        local bBg = btn:CreateTexture(nil, "BACKGROUND", nil, 2)
        bBg:SetAllPoints(btn)
        if bBg.SetTexture then bBg:SetTexture(H.asset("pill_r4_fill.tga")) end
        bBg:Hide()
        local bTxt = btn:CreateFontString(nil, "OVERLAY")
        H.applyFont(bTxt, 10.5, "semibold")
        bTxt:SetPoint("CENTER", btn, "CENTER", 0, 0)
        bTxt:SetText(sp.label)
        btn._bg = bBg
        btn._txt = bTxt
        btn._key = sp.key
        btn:SetScript("OnClick", function()
            self:SetView(sp.key)
            if ns.Sounds and ns.Sounds.OnTabSwitch then pcall(ns.Sounds.OnTabSwitch) end
        end)
        btn:SetScript("OnEnter", function(b)
            b._hovered = true
            H.syncSwitcherVisuals(self)
            H.showTooltip(b, sp.tipTitle, sp.tipDesc)
        end)
        btn:SetScript("OnLeave", function(b)
            b._hovered = false
            H.syncSwitcherVisuals(self)
            H.hideTooltip()
        end)
        self._segBtns[sp.key] = btn
    end

    -- Deep Dive Back Button (shortened label; redundant DEEP DIVE pill removed)
    local backBtn = CreateFrame("Button", nil, hdr)
    backBtn:SetSize(80, 26)
    backBtn._bg, backBtn._brd = H.createPillSurface(backBtn, C.COL.bgBackBtn, C.COL.borderCobalt, "BACKGROUND", 1)
    local backTxt = backBtn:CreateFontString(nil, "OVERLAY")
    H.applyFont(backTxt, 10, "semibold")
    backTxt:SetPoint("LEFT", backBtn, "LEFT", 6, 0)
    backTxt:SetPoint("RIGHT", backBtn, "RIGHT", -6, 0)
    backTxt:SetJustifyH("CENTER")
    backTxt:SetText("<- View 1")
    H.setTextCol(backTxt, C.COL.textLight)
    backBtn._txt = backTxt
    backBtn:SetScript("OnClick", function()
        self:BackFromDeepDive()
    end)
    backBtn:SetScript("OnEnter", function(b)
        H.setVertCol(b._bg, C.COL.bgBackHover)
        H.setVertCol(b._brd, C.COL.borderSky)
        local retName
        if self._deepReturnView == "view2" then
            retName = "View 2"
        elseif self._deepReturnView == "top20" then
            retName = "Top 20"
        else
            retName = "View 1"
        end
        H.showTooltip(b, "Return to " .. retName, "Close Deep Dive and restore " .. retName .. ".")
    end)
    backBtn:SetScript("OnLeave", function(b)
        H.setVertCol(b._bg, C.COL.bgBackBtn)
        H.setVertCol(b._brd, C.COL.borderCobalt)
        H.hideTooltip()
    end)
    backBtn:Hide()
    self._backBtn = backBtn

    -- Search EditBox + Clear Button
    local searchWrap = CreateFrame("Frame", nil, hdr)
    searchWrap:SetSize(200, 26)
    H.createCardSurface(searchWrap, C.COL.bgInput, C.COL.borderStrong, "BACKGROUND", 1)
    local sIco = searchWrap:CreateTexture(nil, "ARTWORK", nil, 2)
    sIco:SetSize(13, 13)
    sIco:SetPoint("LEFT", searchWrap, "LEFT", 8, 0)
    if sIco.SetTexture then sIco:SetTexture(H.asset("icon_search.tga")) end
    H.setVertCol(sIco, C.COL.textSecondary)

    local box = CreateFrame("EditBox", nil, searchWrap)
    box:SetPoint("LEFT", sIco, "RIGHT", 6, 0)
    box:SetPoint("RIGHT", searchWrap, "RIGHT", -22, 0)
    box:SetHeight(22)
    box:SetAutoFocus(false)
    H.applyFont(box, 10.5, "regular")
    if box.SetTextColor then box:SetTextColor(C.COL.textPrimary[1], C.COL.textPrimary[2], C.COL.textPrimary[3], 1) end
    if box.SetTextInsets then box:SetTextInsets(0, 0, 0, 0) end

    local ph = box:CreateFontString(nil, "ARTWORK")
    H.applyFont(ph, 10.5, "regular")
    ph:SetPoint("LEFT", box, "LEFT", 1, 0)
    ph:SetPoint("RIGHT", box, "RIGHT", -2, 0)
    ph:SetJustifyH("LEFT")
    ph:SetText("Search items or tickers...")
    H.setTextCol(ph, C.COL.textSecondary)

    local clearBtn = CreateFrame("Button", nil, searchWrap)
    clearBtn:SetSize(18, 18)
    clearBtn:SetPoint("RIGHT", searchWrap, "RIGHT", -4, 0)
    local clearFs = clearBtn:CreateFontString(nil, "OVERLAY")
    H.applyFont(clearFs, 10, "semibold")
    clearFs:SetPoint("CENTER", clearBtn, "CENTER", 0, 0)
    clearFs:SetText("x")
    H.setTextCol(clearFs, C.COL.textSecondary)
    clearBtn:Hide()
    clearBtn:SetScript("OnClick", function()
        self._suppressSearch = true
        box:SetText("")
        self._suppressSearch = false
        ph:Show()
        clearBtn:Hide()
        H.hideSearchDropdown(self)
        H.clearExternalSearchBox()
        if box.ClearFocus then box:ClearFocus() end
    end)

    box:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        local empty = (txt == "")
        ph:SetShown(empty)
        clearBtn:SetShown(not empty)
        if self._suppressSearch then return end
        if empty then
            H.hideSearchDropdown(self)
        else
            self._searchSeq = (self._searchSeq or 0) + 1
            local seq = self._searchSeq
            local timer = _G.C_Timer
            if timer and type(timer.After) == "function" then
                timer.After(C.SEARCH_DEBOUNCE_SEC, function()
                    if self._searchSeq ~= seq then return end
                    if not self:IsShown() then return end
                    local curTxt = (eb.GetText and eb:GetText()) or ""
                    if curTxt == "" then
                        H.hideSearchDropdown(self)
                    else
                        H.populateSearchDropdown(self, curTxt)
                    end
                end)
            else
                H.populateSearchDropdown(self, txt)
            end
        end
    end)
    box:SetScript("OnEditFocusGained", function(eb)
        local txt = eb:GetText() or ""
        self._searchSeq = (self._searchSeq or 0) + 1
        H.populateSearchDropdown(self, txt)
    end)
    box:SetScript("OnEditFocusLost", function()
        local ddCur = self._searchDD
        if not ddCur or not ddCur:IsShown() then return end
        local timer = _G.C_Timer
        if timer and type(timer.After) == "function" then
            timer.After(0.08, function()
                local ddNow = self._searchDD
                if not ddNow or not ddNow:IsShown() then return end
                if ddNow.IsMouseOver and ddNow:IsMouseOver() then return end
                if self._searchBox and self._searchBox.HasFocus and self._searchBox:HasFocus() then return end
                H.hideSearchDropdown(self)
            end)
        else
            if ddCur.IsMouseOver and ddCur:IsMouseOver() then return end
            H.hideSearchDropdown(self)
        end
    end)
    box:SetScript("OnEscapePressed", function(eb)
        H.hideSearchDropdown(self)
        if eb.ClearFocus then eb:ClearFocus() end
    end)
    box:SetScript("OnEnterPressed", function(eb)
        local txt = eb:GetText() or ""
        self._searchSeq = (self._searchSeq or 0) + 1
        local list = H.populateSearchDropdown(self, txt)
        if list and list[1] then
            H.selectSearchResult(self, list[1])
        else
            H.hideSearchDropdown(self)
            if eb.ClearFocus then eb:ClearFocus() end
        end
    end)

    self._searchWrap = searchWrap
    self._searchBox = box
    self._searchPlaceholder = ph
    self._searchClearBtn = clearBtn

    -- Pooled Autocomplete Dropdown (8 rows, allocated ONCE)
    local dd = CreateFrame("Frame", nil, root)
    if dd.SetFrameStrata then dd:SetFrameStrata("DIALOG") end
    if dd.SetFrameLevel then dd:SetFrameLevel(80) end
    dd:SetPoint("TOPLEFT", searchWrap, "BOTTOMLEFT", 0, -4)
    dd:SetSize(280, 10 + C.MAX_SEARCH_ROWS * C.SEARCH_ROW_H)
    H.createCardSurface(dd, C.COL.bgDropdown, C.COL.borderCobalt, "BACKGROUND", 0)
    dd:Hide()
    self._searchDD = dd
    self._searchRows = {}

    local emptyFs = dd:CreateFontString(nil, "OVERLAY")
    H.applyFont(emptyFs, 10, "regular")
    emptyFs:SetPoint("CENTER", dd, "CENTER", 0, 0)
    emptyFs:SetText("No matching items or tickers found")
    H.setTextCol(emptyFs, C.COL.textSecondary)
    emptyFs:Hide()
    self._searchEmpty = emptyFs

    for i = 1, C.MAX_SEARCH_ROWS do
        local row = CreateFrame("Button", nil, dd)
        row:SetPoint("TOPLEFT", dd, "TOPLEFT", 5, -5 - (i - 1) * C.SEARCH_ROW_H)
        row:SetPoint("TOPRIGHT", dd, "TOPRIGHT", -5, -5 - (i - 1) * C.SEARCH_ROW_H)
        row:SetHeight(C.SEARCH_ROW_H - 2)
        local rBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        rBg:SetAllPoints(row)
        H.setTexCol(rBg, C.COL.bgRowHover)
        rBg:Hide()

        local symTxt = row:CreateFontString(nil, "OVERLAY")
        H.applyFont(symTxt, 10, "semibold")
        symTxt:SetPoint("LEFT", row, "LEFT", 6, 0)
        symTxt:SetWidth(48)
        symTxt:SetJustifyH("LEFT")
        H.setTextCol(symTxt, C.COL.textBadge)

        local pctTxt = row:CreateFontString(nil, "OVERLAY")
        H.applyFont(pctTxt, 9.5, "semibold")
        pctTxt:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        pctTxt:SetWidth(52)
        pctTxt:SetJustifyH("RIGHT")
        H.setTextCol(pctTxt, C.COL.upText)

        local priceTxt = row:CreateFontString(nil, "OVERLAY")
        H.applyFont(priceTxt, 10, "semibold")
        priceTxt:SetPoint("RIGHT", pctTxt, "LEFT", -6, 0)
        priceTxt:SetWidth(60)
        priceTxt:SetJustifyH("RIGHT")
        H.setTextCol(priceTxt, C.COL.textLight)

        local nameTxt = row:CreateFontString(nil, "OVERLAY")
        H.applyFont(nameTxt, 10, "regular")
        nameTxt:SetPoint("LEFT", symTxt, "RIGHT", 4, 0)
        nameTxt:SetPoint("RIGHT", priceTxt, "LEFT", -6, 0)
        nameTxt:SetJustifyH("LEFT")
        if nameTxt.SetWordWrap then nameTxt:SetWordWrap(false) end
        H.setTextCol(nameTxt, C.COL.textPrimary)

        row._bg = rBg
        row._symTxt = symTxt
        row._nameTxt = nameTxt
        row._priceTxt = priceTxt
        row._pctTxt = pctTxt
        row:SetScript("OnEnter", function(r) r._bg:Show() end)
        row:SetScript("OnLeave", function(r) r._bg:Hide() end)
        row:SetScript("OnClick", function(r)
            if r._item then H.selectSearchResult(self, r._item) end
        end)
        row:Hide()
        self._searchRows[i] = row
    end

    -- Quick Ticker Chips (LOTUS, TITAN, ARCN, DRMF, RORB)
    self._chips = {}
    for i, sym in ipairs(C.QUICK_CHIPS) do
        local chip = CreateFrame("Button", nil, hdr)
        chip:SetSize(46, 22)
        chip._bg, chip._brd = H.createPillSurface(chip, C.COL.bgChip, C.COL.borderStrong, "BACKGROUND", 1)
        local cTxt = chip:CreateFontString(nil, "OVERLAY")
        H.applyFont(cTxt, 9.5, "semibold")
        cTxt:SetPoint("CENTER", chip, "CENTER", 0, 0)
        cTxt:SetText(sym)
        H.setTextCol(cTxt, C.COL.textSoft)
        chip._sym = sym
        chip._txt = cTxt
        chip:SetScript("OnClick", function()
            H.hideSearchDropdown(self)
            self._selectedTicker = sym
            if self._mode == "deepdive" then
                self:OpenDeepDive(sym, self._deepReturnView, H.activeDeepTf(self))
            elseif self._activeView == "view2" or self._activeView == "top20" then
                self:OpenDeepDive(sym, self._activeView, H.activeDeepTf(self))
            else
                self:Render(false)
            end
        end)
        chip:SetScript("OnEnter", function(b)
            b._hovered = true
            H.syncQuickChips(self)
            local title = H.resolveChipTooltipTitle(self, sym)
            local hint
            if self._activeView == "view2" or self._activeView == "top20" or self._mode == "deepdive" then
                hint = "Click to open single-item Deep Dive (" .. H.activeDeepTf(self) .. ")."
            else
                hint = "Click to focus chart on " .. sym .. "."
            end
            H.showTooltip(b, title, hint)
        end)
        chip:SetScript("OnLeave", function(b)
            b._hovered = false
            H.syncQuickChips(self)
            H.hideTooltip()
        end)
        self._chips[i] = chip
    end

    -- Right Cluster: Refresh Button + Live AZX-REALM Status Badge
    local refBtn = CreateFrame("Button", nil, hdr)
    refBtn:SetSize(64, 26)
    refBtn:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)
    refBtn._bg, refBtn._brd = H.createPillSurface(refBtn, C.COL.bgRefresh, C.COL.borderStrong, "BACKGROUND", 1)
    local refTxt = refBtn:CreateFontString(nil, "OVERLAY")
    H.applyFont(refTxt, 10, "semibold")
    refTxt:SetPoint("CENTER", refBtn, "CENTER", 0, 0)
    refTxt:SetText("Refresh")
    H.setTextCol(refTxt, C.COL.textPrimary)
    refBtn:SetScript("OnClick", function()
        if self._opts and type(self._opts.onRefresh) == "function" then
            H.invalidateShellViews(self)
            local seqBefore = self._renderSeq or 0
            pcall(self._opts.onRefresh)
            if (self._renderSeq or 0) == seqBefore then
                self:Invalidate()
                self:Render(false)
            end
        else
            self:Invalidate()
            self:Render(false)
        end
    end)
    refBtn:SetScript("OnEnter", function(b)
        H.setVertCol(b._bg, C.COL.bgRefreshHov)
        H.setVertCol(b._brd, C.COL.borderSky)
        H.showTooltip(b, "Refresh Goblin Finance", "Invalidates cached snapshots and recomputes indicators from latest realm prices.")
    end)
    refBtn:SetScript("OnLeave", function(b)
        H.setVertCol(b._bg, C.COL.bgRefresh)
        H.setVertCol(b._brd, C.COL.borderStrong)
        H.hideTooltip()
    end)
    self._refreshBtn = refBtn

    local statusPill = CreateFrame("Frame", nil, hdr)
    statusPill:SetSize(160, 24)
    statusPill:SetPoint("RIGHT", refBtn, "LEFT", -6, 0)
    if statusPill.EnableMouse then statusPill:EnableMouse(true) end
    statusPill._bg, statusPill._brd = H.createPillSurface(statusPill, C.COL.bgLivePill, C.COL.borderLive, "BACKGROUND", 1)
    local dot = statusPill:CreateTexture(nil, "ARTWORK", nil, 2)
    dot:SetSize(8, 8)
    dot:SetPoint("LEFT", statusPill, "LEFT", 8, 0)
    if dot.SetTexture then dot:SetTexture(H.asset("dot_node.tga")) end
    H.setVertCol(dot, C.COL.dotLive)
    local stTxt = statusPill:CreateFontString(nil, "OVERLAY")
    H.applyFont(stTxt, 9.5, "semibold")
    stTxt:SetPoint("LEFT", dot, "RIGHT", 5, 0)
    stTxt:SetPoint("RIGHT", statusPill, "RIGHT", -6, 0)
    stTxt:SetJustifyH("LEFT")
    if stTxt.SetWordWrap then stTxt:SetWordWrap(false) end
    stTxt:SetText("AZX-REALM | Live")
    H.setTextCol(stTxt, C.COL.textLive)
    statusPill:SetScript("OnEnter", function(p)
        H.showStatusTooltip(self, p)
    end)
    statusPill:SetScript("OnLeave", function()
        H.hideTooltip()
    end)
    self._statusPill = statusPill
    self._statusDot = dot
    self._statusTxt = stTxt
end

function UI.Create(parent, opts)
    local root = CreateFrame("Frame", nil, parent)
    root:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    root:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    root:Hide()

    local bg = root:CreateTexture(nil, "BACKGROUND", nil, -4)
    bg:SetAllPoints(root)
    H.setTexCol(bg, C.COL.bgCanvas)

    local self = {
        frame = root,
        _parent = parent,
        _opts = type(opts) == "table" and opts or {},
        _views = {},
        _mode = "main",
        _activeView = H.readSavedView(),
        _deepReturnView = "view1",
        _selectedTicker = "LOTUS",
        _deepTarget = "TITAN",
        _lastW = 1180,
        _lastH = 720,
    }
    for k, fn in pairs(Methods) do
        self[k] = fn
    end

    H.buildHeader(self, root)

    local body = CreateFrame("Frame", nil, root)
    body:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -C.HEADER_H)
    body:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", 0, 0)
    self._body = body

    local fb = body:CreateFontString(nil, "OVERLAY")
    H.applyFont(fb, 12, "regular")
    fb:SetPoint("CENTER", body, "CENTER", 0, 0)
    H.setTextCol(fb, C.COL.textSecondary)
    fb:Hide()
    self._fallbackFs = fb

    root:SetScript("OnSizeChanged", function(_, w, h)
        if not self:IsShown() then return end
        if C_Timer and type(C_Timer.After) == "function" then
            self._resizeSeq = (self._resizeSeq or 0) + 1
            local seq = self._resizeSeq
            C_Timer.After(0.08, function()
                if self._resizeSeq ~= seq or not self:IsShown() then return end
                local cw = (root.GetWidth and root:GetWidth()) or w
                local ch = (root.GetHeight and root:GetHeight()) or h
                self:Layout(cw, ch)
            end)
        else
            self:Layout(w, h)
        end
    end)

    root:SetScript("OnHide", function()
        self:CancelPendingHydration()
        H.cleanupShellHoverAndChrome(self)
        for _, v in pairs(self._views) do
            if v and type(v._cleanupOnHide) == "function" then
                v:_cleanupOnHide()
            end
        end
    end)

    H.syncSwitcherVisuals(self)
    H.syncQuickChips(self)
    H.layoutHeader(self, self._lastW)

    UI._instances[self] = true
    UI._primary = self
    return self
end

---------------------------------------------------------------------------------------------------
-- 7. Module-Level Facade Forwarding (matches ns.GoblinFinanceUI public API contract)
---------------------------------------------------------------------------------------------------
function UI.Invalidate()
    local m = H.model()
    if m and type(m.Invalidate) == "function" then
        m.Invalidate()
    end
    if ns.GoblinFinanceTop20 and type(ns.GoblinFinanceTop20.Invalidate) == "function" then
        ns.GoblinFinanceTop20.Invalidate()
    end
    for inst in pairs(UI._instances) do
        if inst and type(inst.Invalidate) == "function" then
            inst:Invalidate()
        end
    end
end

function UI.Show()
    if UI._primary then UI._primary:Show() end
end

function UI.Hide()
    if UI._primary then UI._primary:Hide() end
end

function UI.Render(force)
    if UI._primary then UI._primary:Render(force) end
end

function UI.SetView(key)
    H.saveActiveView(key)
    if UI._primary then UI._primary:SetView(key) end
end

function UI.OpenDeepDive(itemIDOrTicker, fromViewKey, tfKey)
    if UI._primary then UI._primary:OpenDeepDive(itemIDOrTicker, fromViewKey, tfKey) end
end

function UI.BackFromDeepDive()
    if UI._primary then UI._primary:BackFromDeepDive() end
end

function UI.ApplyExternalSearch(query, openFirst)
    if UI._primary then return UI._primary:ApplyExternalSearch(query, openFirst) end
    return {}
end

return UI
