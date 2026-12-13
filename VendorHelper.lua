-- MerchantMaster VendorHelper.lua
-- Compact vendor batch buyer docked to Blizzard's MerchantFrame.
-- Never writes to Analytics\Store directly; invokes standard global WoW vendor
-- APIs (BuyMerchantItem) so Analytics\Capture logs once.

local ADDON, ns = ...
ns = ns or {}

local VH = ns.VendorHelper or {}
ns.VendorHelper = VH

VH.DOCK_PANEL_WIDTH = 280
VH.DOCK_GAP_X = 8
VH.ITEM_PAGE_SIZE = 6
VH.LIST_TOP_Y = 78
VH.CHUNK_SETTLE_DELAY_SEC = 0.05
VH.STALL_WATCHDOG_SEC = 1.5
VH.MAX_CUSTOM_UNITS = 10000
VH.MAX_BATCH_CHUNKS = 250

VH.ITEM_CATEGORIES = {
    { key = "all",        label = "All" },
    { key = "reagents",   label = "Reagents" },
    { key = "consumable", label = "Cons" },
    { key = "gear",       label = "Gear" },
    { key = "other",      label = "Other" },
}

local function hasSecret(...)
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if _G.issecrettable and type(v) == "table" and _G.issecrettable(v) then return true end
        if _G.issecretvalue and _G.issecretvalue(v) then return true end
    end
    return false
end

local function trimOuter(raw)
    if hasSecret(raw) or type(raw) ~= "string" then return "" end
    return (raw:match("^%s*(.-)%s*$")) or ""
end

local function safeNumber(v, allowNeg)
    if hasSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == math.huge or v == -math.huge then return nil end
    if not allowNeg and v < 0 then return nil end
    return v
end

local function getPalette()
    local theme = ns.Theme
    if theme and type(theme.GetActivePalette) == "function" then
        local p = theme.GetActivePalette()
        if type(p) == "table" then return p end
    end
    return {
        mode = "dark",
        cardBg = { 0.149, 0.149, 0.165, 0.96 },
        cardAltBg = { 0.180, 0.180, 0.196, 1.0 },
        inputBg = { 0.110, 0.110, 0.125, 0.98 },
        border = { 1.0, 1.0, 1.0, 0.14 },
        borderStrong = { 1.0, 1.0, 1.0, 0.22 },
        text = { 1.0, 1.0, 1.0, 1.0 },
        textSecondary = { 0.922, 0.922, 0.961, 0.72 },
        textMuted = { 0.682, 0.682, 0.698, 1.0 },
        accentBlue = { 0.20, 0.58, 1.00, 1.0 },
        accentGreen = { 0.19, 0.82, 0.35, 1.0 },
        accentRed = { 0.92, 0.26, 0.28, 1.0 },
        gold = { 0.85, 0.68, 0.28, 0.85 },
        hexText = "ffffff",
        hexMuted = "98989d",
        hexPositive = "30d158",
        hexWarning = "ff9230",
        hexDanger = "ff4245",
        hexBlue = "5ac8fa",
    }
end

local function palHex(key, fb)
    local T = ns.Theme
    if T and type(T.PalHex) == "function" then
        return T.PalHex(key, fb)
    end
    local p = getPalette()
    local hex = (type(p) == "table" and type(p[key]) == "string" and p[key] ~= "") and p[key] or (fb or "ffffff")
    return "|cff" .. hex
end

local QUALITY_COLORS = {
    [0] = { 0.62, 0.62, 0.62 },
    [1] = { 1.00, 1.00, 1.00 },
    [2] = { 0.12, 1.00, 0.00 },
    [3] = { 0.36, 0.70, 1.00 },
    [4] = { 0.82, 0.52, 1.00 },
    [5] = { 1.00, 0.50, 0.00 },
}

local QUALITY_COLORS_LIGHT = {
    [0] = { 0.38, 0.38, 0.40 },
    [2] = { 0.06, 0.50, 0.12 },
    [3] = { 0.00, 0.36, 0.76 },
    [4] = { 0.50, 0.14, 0.76 },
    [5] = { 0.78, 0.36, 0.00 },
}

local function qualityRGB(q, pal)
    if pal and pal.mode == "light" then
        if q == 1 or q == nil then
            return pal.text or { 0.10, 0.12, 0.16 }
        end
        return QUALITY_COLORS_LIGHT[q] or pal.text or { 0.10, 0.12, 0.16 }
    end
    return QUALITY_COLORS[q] or (pal and pal.text) or { 1, 1, 1 }
end

local function formatCopperSimple(copper)
    local n = math.max(0, math.floor((tonumber(copper) or 0) + 0.5))
    local theme = ns.Theme
    if theme and type(theme.FormatCurrency) == "function" then
        local ok, formatted = pcall(theme.FormatCurrency, n, { section = "global" })
        if ok and not hasSecret(formatted) and type(formatted) == "string" and formatted ~= "" then
            return formatted
        end
    end
    local g = math.floor(n / 10000)
    local s = math.floor((n % 10000) / 100)
    local c = n % 100
    if g > 0 then
        return string.format("%dg %02ds", g, s)
    elseif s > 0 then
        return string.format("%ds %02dc", s, c)
    end
    return string.format("%dc", c)
end

local function stripMoneyTags(s)
    return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function formatCopperCompact(copper)
    return stripMoneyTags(formatCopperSimple(copper))
end

-- Micro-interaction & tooltip helpers (same contract as MailHelper.lua)
local vhAttachPressFeedback, vhLiftTooltip, attachVendorTooltip
do
    local function safeHook(frame, eventName, fn)
        if not (frame and fn) then return end
        if frame.HookScript then
            local ok = pcall(frame.HookScript, frame, eventName, fn)
            if ok then return end
        end
        if frame.GetScript and frame.SetScript then
            local prev = frame:GetScript(eventName)
            if prev then
                frame:SetScript(eventName, function(...)
                    prev(...)
                    return fn(...)
                end)
            else
                frame:SetScript(eventName, fn)
            end
        end
    end

    vhLiftTooltip = function(tip)
        local T = ns.Theme
        if T and type(T.LiftTooltip) == "function" then
            T.LiftTooltip(tip or _G.GameTooltip)
        elseif ns._mmHostAnim and type(ns._mmHostAnim.LiftTooltip) == "function" then
            ns._mmHostAnim.LiftTooltip(tip or _G.GameTooltip)
        end
    end

    local function shiftY(target, down)
        if not (target and target.GetNumPoints and target.GetPoint and target.ClearAllPoints and target.SetPoint) then return end
        local want = (down == true)
        local inCombat = (_G.InCombatLockdown and _G.InCombatLockdown()) and true or false
        if inCombat and want then return end
        if inCombat and target.IsProtected then
            local ok, prot = pcall(target.IsProtected, target)
            if ok and prot then return end
        end
        if (target._mmPressShifted == true) == want then return end
        if not target._mmRestPts then
            local n = target:GetNumPoints() or 0
            if n <= 0 then return end
            local pts = {}
            for i = 1, n do
                local pt, rel, relPt, x, y = target:GetPoint(i)
                if pt then pts[#pts + 1] = { pt, rel, relPt, tonumber(x) or 0, tonumber(y) or 0 } end
            end
            if #pts == 0 then return end
            target._mmRestPts = pts
        end
        target._mmPressShifted = want
        local dy = want and -1 or 0
        target:ClearAllPoints()
        for i = 1, #target._mmRestPts do
            local p = target._mmRestPts[i]
            target:SetPoint(p[1], p[2], p[3], p[4], p[5] + dy)
        end
    end

    vhAttachPressFeedback = function(btn, opts)
        if not btn or btn._mmPressBound then return btn end
        opts = opts or {}
        local T = ns.Theme
        if not opts.hoverTex and T and type(T.AttachButtonPressFeedback) == "function" then
            btn._mmPressBound = true
            pcall(T.AttachButtonPressFeedback, btn, opts)
            return btn
        end
        if not opts.hoverTex and ns._mmHostAnim and type(ns._mmHostAnim.AttachPressFeedback) == "function" then
            return ns._mmHostAnim.AttachPressFeedback(btn, opts)
        end
        btn._mmPressBound = true
        local hoverTex = opts.hoverTex
        local hoverAlpha = tonumber(opts.hoverAlpha) or 0.14
        local hoverDur = tonumber(opts.hoverDur) or 0.09
        local function getTarget()
            if opts.noShift then return nil end
            return opts.target or btn._mmPressTarget or btn.fs or btn._mmLabel or btn.nameFs
        end
        local function setHovInstant(a)
            if not hoverTex then return end
            if hoverTex.SetAlpha then hoverTex:SetAlpha(a) end
            if hoverTex.SetShown then hoverTex:SetShown(a > 0.005)
            elseif a > 0.005 and hoverTex.Show then hoverTex:Show()
            elseif a <= 0.005 and hoverTex.Hide then hoverTex:Hide() end
        end
        if hoverTex then setHovInstant(0) end
        if hoverTex and not opts.noHoverHook then
            safeHook(btn, "OnEnter", function(self)
                if self._enabled == false or (self.IsEnabled and not self:IsEnabled()) then return end
                local th = ns.Theme
                if th and type(th.FadeAlpha) == "function" then
                    th.FadeAlpha(hoverTex, hoverAlpha, hoverDur, false)
                else
                    setHovInstant(hoverAlpha)
                end
            end)
            safeHook(btn, "OnLeave", function()
                shiftY(getTarget(), false)
                local th = ns.Theme
                if th and type(th.FadeAlpha) == "function" then
                    th.FadeAlpha(hoverTex, 0, hoverDur, true)
                else
                    setHovInstant(0)
                end
            end)
        end
        safeHook(btn, "OnMouseDown", function(self)
            if self._enabled == false or (self.IsEnabled and not self:IsEnabled()) then return end
            shiftY(getTarget(), true)
        end)
        safeHook(btn, "OnMouseUp", function()
            shiftY(getTarget(), false)
        end)
        safeHook(btn, "OnHide", function()
            shiftY(getTarget(), false)
            if hoverTex then
                local th = ns.Theme
                if th and type(th.StopFade) == "function" then th.StopFade(hoverTex) end
                setHovInstant(0)
            end
        end)
        return btn
    end

    attachVendorTooltip = function(widget, getTitle, getLines, setMerchantSlotFn)
        if not widget or type(widget.SetScript) ~= "function" then return end
        local onEnter = function(self)
            local gt = _G.GameTooltip
            if not gt or type(gt.SetOwner) ~= "function" then return end
            gt:SetOwner(self, "ANCHOR_RIGHT")
            local usedGameTip = false
            if type(setMerchantSlotFn) == "function" then
                local slot = setMerchantSlotFn(self)
                if slot and type(gt.SetMerchantItem) == "function" then
                    local okTip = pcall(gt.SetMerchantItem, gt, slot)
                    if okTip then usedGameTip = true end
                end
            end
            local title = type(getTitle) == "function" and getTitle(self) or getTitle
            if not usedGameTip then
                if not title or title == "" then return end
                gt:AddLine(title, 1, 0.82, 0)
            elseif title and title ~= "" then
                gt:AddLine(" ")
                gt:AddLine("Vendor Helper", 1, 0.82, 0)
            end
            local lines = type(getLines) == "function" and getLines(self) or getLines
            for _, ln in ipairs(lines or {}) do
                gt:AddLine(tostring(ln), 0.9, 0.92, 0.96, true)
            end
            vhLiftTooltip(gt)
            gt:Show()
        end
        local onLeave = function()
            if type(_G.GameTooltip_Hide) == "function" then
                _G.GameTooltip_Hide()
            elseif _G.GameTooltip and type(_G.GameTooltip.Hide) == "function" then
                _G.GameTooltip:Hide()
            end
        end
        local onHide = function(self)
            local gt = _G.GameTooltip
            if gt and type(gt.IsOwned) == "function" then
                local okOwn, owned = pcall(gt.IsOwned, gt, self)
                if okOwn and owned then onLeave() end
            end
        end
        if type(widget.HookScript) == "function" then
            widget:HookScript("OnEnter", onEnter)
            widget:HookScript("OnLeave", onLeave)
            widget:HookScript("OnHide", onHide)
        else
            widget:SetScript("OnEnter", onEnter)
            widget:SetScript("OnLeave", onLeave)
            widget:SetScript("OnHide", onHide)
        end
    end
end

local state = {
    merchantOpen = false,
    merchantNpcSig = nil,
    pendingMount = false,
    active = false,
    waitingStep = false,
    clickStepper = false,
    stepBlockedThisCall = false,
    serial = 0,
    category = "all",
    searchText = "",
    page = 1,
    totalPages = 1,
    selectedKey = nil,
    customInputText = "",
    items = {},
    itemsScanned = false,
    catCounts = { all = 0, reagents = 0, consumable = 0, gear = 0, other = 0 },
    batch = nil,
    statusText = "Ready",
    statusKind = "muted",
    suppressEditChanged = false,
    suppressSearchChanged = false,
}

local function safeShow(w)
    if w and type(w.Show) == "function" then w:Show() end
end

local function safeHide(w)
    if w and type(w.Hide) == "function" then w:Hide() end
end

local function paintSurfaceFallback(surf)
    if not surf then return end
    local p = getPalette()
    if type(surf.UpdateTheme) == "function" then
        surf:UpdateTheme()
        return
    end
    if surf.SetFill and p.cardBg then
        surf:SetFill(p.cardBg[1], p.cardBg[2], p.cardBg[3], p.cardBg[4] or 0.96)
    end
    if surf.SetBorder and p.borderStrong then
        surf:SetBorder(p.borderStrong[1], p.borderStrong[2], p.borderStrong[3], p.borderStrong[4] or 0.22)
    end
    if surf.SetColors and p.cardBg and p.borderStrong then
        surf:SetColors(p.cardBg, p.borderStrong)
    end
end

local function getSavedCategory()
    local db = _G.MerchantMasterDB
    if type(db) == "table" and type(db.vendorHelperCategory) == "string" then
        for _, cat in ipairs(VH.ITEM_CATEGORIES) do
            if cat.key == db.vendorHelperCategory then
                return cat.key
            end
        end
    end
    return state.category or "all"
end

local function setSavedCategory(catKey)
    local valid = false
    for _, cat in ipairs(VH.ITEM_CATEGORIES) do
        if cat.key == catKey then
            valid = true
            break
        end
    end
    local key = valid and catKey or "all"
    state.category = key
    if type(_G.MerchantMasterDB) == "table" then
        _G.MerchantMasterDB.vendorHelperCategory = key
    end
    return key
end

local function getPlayerMoney()
    if type(_G.GetMoney) ~= "function" then return nil end
    local ok, m = pcall(_G.GetMoney)
    if not ok or hasSecret(m) then return nil end
    return safeNumber(m)
end

local function isMerchantFrameShown()
    local mf = _G.MerchantFrame
    if not mf or hasSecret(mf) then return false end
    if type(mf.IsShown) == "function" then
        local ok, shown = pcall(mf.IsShown, mf)
        if not ok or hasSecret(shown) then return false end
        return shown == true
    end
    return true
end

local function isMerchantAvailable()
    if not state.merchantOpen then return false end
    if _G.MerchantFrame ~= nil and not isMerchantFrameShown() then
        return false
    end
    return true
end

local function currentNpcSignature()
    if type(_G.UnitGUID) == "function" then
        local ok, g = pcall(_G.UnitGUID, "npc")
        if ok and not hasSecret(g) and type(g) == "string" and g ~= "" then
            return g
        end
    end
    if type(_G.UnitName) == "function" then
        local ok, n = pcall(_G.UnitName, "npc")
        if ok and not hasSecret(n) and type(n) == "string" and n ~= "" then
            return "name:" .. n
        end
    end
    return nil
end

local function getItemInfoCached(itemID, itemLink, fallbackName)
    local query = itemLink or itemID or fallbackName
    local quality, classID, isCraftingReagent, maxStack, icon
    local infoFn = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
    if type(infoFn) == "function" and query ~= nil then
        local ok, _, _, q, _, _, _, _, stackSz, _, tex, _, cid, _, _, _, _, isReag = pcall(infoFn, query)
        if ok then
            if not hasSecret(q) and tonumber(q) ~= nil then quality = tonumber(q) end
            if not hasSecret(stackSz) and tonumber(stackSz) ~= nil then maxStack = tonumber(stackSz) end
            if not hasSecret(tex) and tex ~= nil then icon = tex end
            if not hasSecret(cid) and tonumber(cid) ~= nil then classID = tonumber(cid) end
            if not hasSecret(isReag) and isReag == true then isCraftingReagent = true end
        end
    end
    if classID == nil or icon == nil then
        local instFn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
        if type(instFn) == "function" and query ~= nil then
            local okI, _, _, _, _, instIcon, instCid = pcall(instFn, query)
            if okI then
                if icon == nil and not hasSecret(instIcon) and instIcon ~= nil then icon = instIcon end
                if classID == nil and not hasSecret(instCid) and tonumber(instCid) ~= nil then classID = tonumber(instCid) end
            end
        end
    end
    if classID == nil and itemID and type(ns.ITEM_CLASS) == "table" then
        local cidFallback = tonumber(ns.ITEM_CLASS[itemID])
        if cidFallback ~= nil then classID = cidFallback end
    end
    return quality, classID, isCraftingReagent, maxStack, icon
end

function VH.ClassifyVendorItem(itemID, itemLink, fallbackName, preClassID, preIsCraftingReagent, preQueried)
    if hasSecret(itemID, itemLink, fallbackName, preClassID, preIsCraftingReagent, preQueried) then
        return "other"
    end
    local classID, isCraftingReagent = preClassID, preIsCraftingReagent
    if (not preQueried) and classID == nil and isCraftingReagent == nil then
        local _, qClassID, qIsReagent = getItemInfoCached(itemID, itemLink, fallbackName)
        classID = qClassID
        isCraftingReagent = qIsReagent
    end
    if isCraftingReagent == true or classID == 7 or classID == 5 then
        return "reagents"
    end
    local cleanID = safeNumber(tonumber(itemID))
    if cleanID and cleanID > 0 and type(ns.VENDOR_REAGENTS) == "table" and ns.VENDOR_REAGENTS[cleanID] ~= nil then
        return "reagents"
    end
    if classID == 0 then
        return "consumable"
    end
    if classID == 2 or classID == 4 or classID == 1 then
        return "gear"
    end
    return "other"
end

function VH.MatchesSearch(entry, query)
    if hasSecret(query) then return false end
    local q = trimOuter(query)
    if q == "" then return true end
    if hasSecret(entry) or type(entry) ~= "table" or hasSecret(entry.name) then
        return false
    end
    local hay = string.lower(tostring(entry.name or ""))
    local qLow = string.lower(q)
    for tok in qLow:gmatch("%S+") do
        if hay:find(tok, 1, true) == nil then
            return false
        end
    end
    return true
end

function VH.ComputeRoundedPurchase(requestedUnits, stackCount, maxStack, numAvailable, packPrice)
    if hasSecret(requestedUnits, stackCount, maxStack, numAvailable, packPrice) then
        return {
            valid = false, reason = "invalid_qty", requested = 0, buyUnits = 0, packs = 0,
            stackCount = 1, maxStack = 20, roundedUp = false, cappedByStock = false,
            soldOut = false, totalCost = 0, chunks = {},
        }
    end
    local sc = math.max(1, math.floor(safeNumber(tonumber(stackCount)) or 1))
    local ms = math.max(1, math.floor(safeNumber(tonumber(maxStack)) or 20))
    local pp = math.max(0, math.floor(safeNumber(tonumber(packPrice)) or 0))
    local reqRaw = safeNumber(tonumber(requestedUnits))
    local req = reqRaw and math.floor(reqRaw) or 0
    if req <= 0 then
        return {
            valid = false,
            reason = "invalid_qty",
            requested = 0,
            buyUnits = 0,
            packs = 0,
            stackCount = sc,
            maxStack = ms,
            roundedUp = false,
            cappedByStock = false,
            soldOut = false,
            totalCost = 0,
            chunks = {},
        }
    end
    if req > VH.MAX_CUSTOM_UNITS then
        return {
            valid = false,
            reason = "too_large",
            requested = req,
            buyUnits = 0,
            packs = 0,
            stackCount = sc,
            maxStack = ms,
            roundedUp = false,
            cappedByStock = false,
            soldOut = false,
            totalCost = 0,
            chunks = {},
        }
    end
    local availNum = (numAvailable ~= nil) and safeNumber(tonumber(numAvailable), true) or nil
    if availNum ~= nil and availNum == 0 then
        return {
            valid = false,
            reason = "sold_out",
            requested = req,
            buyUnits = 0,
            packs = 0,
            stackCount = sc,
            maxStack = ms,
            roundedUp = false,
            cappedByStock = false,
            soldOut = true,
            totalCost = 0,
            chunks = {},
        }
    end

    local packs = math.ceil(req / sc)
    local buyUnits = packs * sc
    local cappedByStock = false
    if availNum ~= nil and availNum > 0 then
        local maxPacks = math.floor(availNum)
        if packs > maxPacks then
            packs = maxPacks
            buyUnits = packs * sc
            cappedByStock = true
        end
    end
    if buyUnits <= 0 then
        return {
            valid = false,
            reason = "sold_out",
            requested = req,
            buyUnits = 0,
            packs = 0,
            stackCount = sc,
            maxStack = ms,
            roundedUp = false,
            cappedByStock = cappedByStock,
            soldOut = true,
            totalCost = 0,
            chunks = {},
        }
    end

    local roundedUp = (not cappedByStock) and (buyUnits > req)
    local totalCost = packs * pp
    local chunkMax
    if sc > 1 then
        chunkMax = (ms >= sc) and (math.floor(ms / sc) * sc) or sc
    else
        chunkMax = ms
    end
    chunkMax = math.max(sc, chunkMax)

    if buyUnits > VH.MAX_CUSTOM_UNITS or math.ceil(buyUnits / chunkMax) > VH.MAX_BATCH_CHUNKS then
        return {
            valid = false,
            reason = "too_large",
            requested = req,
            buyUnits = 0,
            packs = 0,
            stackCount = sc,
            maxStack = ms,
            roundedUp = roundedUp,
            cappedByStock = cappedByStock,
            soldOut = false,
            totalCost = 0,
            chunks = {},
        }
    end

    local chunks = {}
    local rem = buyUnits
    while rem > 0 do
        local take = math.min(rem, chunkMax)
        if sc > 1 and take > sc and (take % sc) ~= 0 then
            take = math.floor(take / sc) * sc
        end
        if take < sc and sc > 1 then
            take = math.min(rem, sc)
        end
        if take <= 0 then break end
        chunks[#chunks + 1] = take
        rem = rem - take
    end

    return {
        valid = (#chunks > 0 and buyUnits > 0),
        reason = nil,
        requested = req,
        buyUnits = buyUnits,
        packs = packs,
        stackCount = sc,
        maxStack = ms,
        roundedUp = roundedUp,
        cappedByStock = cappedByStock,
        soldOut = false,
        totalCost = totalCost,
        chunks = chunks,
    }
end

function VH.ComputeStackPurchase(entry)
    if hasSecret(entry) or type(entry) ~= "table" then
        return VH.ComputeRoundedPurchase(0, 1, 1, 0, 0)
    end
    local sc = math.max(1, math.floor(safeNumber(tonumber(entry.stackCount)) or 1))
    local ms = math.max(1, math.floor(safeNumber(tonumber(entry.maxStack)) or 20))
    local stackUnits
    if sc > 1 and ms >= sc then
        stackUnits = math.floor(ms / sc) * sc
    else
        stackUnits = math.max(sc, ms)
    end
    return VH.ComputeRoundedPurchase(stackUnits, sc, ms, entry.numAvailable, entry.price)
end

local function makeEntryKey(itemID, slot)
    if itemID and itemID > 0 then
        return "id:" .. tostring(itemID) .. ":" .. tostring(slot)
    end
    return "slot:" .. tostring(slot)
end

local function readSingleMerchantSlot(slot)
    local itemID = nil
    if type(_G.GetMerchantItemID) == "function" then
        local okId, mid = pcall(_G.GetMerchantItemID, slot)
        if okId and not hasSecret(mid) then
            local n = safeNumber(mid)
            if n and n > 0 then itemID = math.floor(n) end
        end
    end

    local link = nil
    if type(_G.GetMerchantItemLink) == "function" then
        local okL, rawL = pcall(_G.GetMerchantItemLink, slot)
        if okL and not hasSecret(rawL) and type(rawL) == "string" and rawL ~= "" then
            link = rawL
            if not itemID then
                local parsedID = tonumber(rawL:match("item:(%d+)"))
                if parsedID and parsedID > 0 then itemID = parsedID end
            end
        end
    end

    local name, icon, price, stackCount, numAvailable, isPurchasable, hasExtendedCost, isUsable
    local merchantInfoFn = _G.C_MerchantFrame and (_G.C_MerchantFrame.GetItemInfo or _G.C_MerchantFrame.GetMerchantItemInfo)
    if type(merchantInfoFn) == "function" then
        local okM, info = pcall(merchantInfoFn, slot)
        if okM and type(info) == "table" and not hasSecret(info) then
            if not hasSecret(info.name) and type(info.name) == "string" and info.name ~= "" then name = info.name end
            if not hasSecret(info.texture) and info.texture ~= nil then icon = info.texture end
            if not hasSecret(info.icon) and info.icon ~= nil then icon = icon or info.icon end
            if not hasSecret(info.price, info.buyPrice) then
                price = safeNumber(info.price) or safeNumber(info.buyPrice)
            end
            if not hasSecret(info.stackCount, info.quantity, info.stackSize) then
                stackCount = safeNumber(info.stackCount) or safeNumber(info.quantity) or safeNumber(info.stackSize)
            end
            if not hasSecret(info.numAvailable) and info.numAvailable ~= nil then
                numAvailable = safeNumber(info.numAvailable, true)
            end
            if not hasSecret(info.isPurchasable) and info.isPurchasable ~= nil then
                isPurchasable = (info.isPurchasable ~= false)
            end
            if not hasSecret(info.hasExtendedCost) and info.hasExtendedCost ~= nil then
                hasExtendedCost = (info.hasExtendedCost == true)
            end
            if not hasSecret(info.isUsable) and info.isUsable ~= nil then
                isUsable = (info.isUsable ~= false)
            end
            if not hasExtendedCost then
                if (not hasSecret(info.currencyID) and (safeNumber(info.currencyID) or 0) > 0)
                    or (type(info.currencyCosts) == "table" and not hasSecret(info.currencyCosts) and next(info.currencyCosts) ~= nil) then
                    hasExtendedCost = true
                end
            end
            if (not itemID) and not hasSecret(info.itemID) then
                local n = safeNumber(info.itemID)
                if n and n > 0 then itemID = math.floor(n) end
            end
        elseif okM and hasSecret(info) then
            return nil
        end
    end

    if (name == nil or icon == nil or price == nil or stackCount == nil or numAvailable == nil or isPurchasable == nil or hasExtendedCost == nil)
        and type(_G.GetMerchantItemInfo) == "function" then
        local okG, gName, gTex, gPrice, gQty, gAvail, gPurch, gUsable, gExt = pcall(_G.GetMerchantItemInfo, slot)
        if okG then
            if hasSecret(gName, gTex, gPrice, gQty, gAvail, gPurch, gUsable, gExt) then
                return nil
            end
            if name == nil and type(gName) == "string" and gName ~= "" then name = gName end
            if icon == nil and gTex ~= nil then icon = gTex end
            if price == nil then price = safeNumber(gPrice) end
            if stackCount == nil then stackCount = safeNumber(gQty) end
            if numAvailable == nil then numAvailable = safeNumber(gAvail, true) end
            if isPurchasable == nil and gPurch ~= nil then isPurchasable = (gPurch ~= false) end
            if isUsable == nil and gUsable ~= nil then isUsable = (gUsable ~= false) end
            if hasExtendedCost == nil and gExt ~= nil then hasExtendedCost = (gExt == true) end
        end
    end

    if not hasExtendedCost and type(_G.GetMerchantItemCostInfo) == "function" then
        local okC, itemCostCount, currencyCostCount = pcall(_G.GetMerchantItemCostInfo, slot)
        if okC and not hasSecret(itemCostCount, currencyCostCount) then
            if (safeNumber(itemCostCount) or 0) > 0 or (safeNumber(currencyCostCount) or 0) > 0 then
                hasExtendedCost = true
            end
        end
    end

    if not itemID and type(name) == "string" and name ~= "" and type(ns.ITEM_IDS_BY_NAME) == "table" then
        local byName = tonumber(ns.ITEM_IDS_BY_NAME[name])
        if byName and byName > 0 then itemID = byName end
    end

    if (not name or name == "") and (not itemID or itemID <= 0) then
        return nil
    end

    local quality, classID, isCraftingReagent, cachedMaxStack, cachedIcon = getItemInfoCached(itemID, link, name)
    local maxStack = nil
    if type(_G.GetMerchantItemMaxStack) == "function" then
        local okMs, ms = pcall(_G.GetMerchantItemMaxStack, slot)
        if okMs and not hasSecret(ms) then
            local n = safeNumber(ms)
            if n and n >= 1 then maxStack = math.floor(n) end
        end
    end
    if not maxStack and cachedMaxStack and cachedMaxStack >= 1 then
        maxStack = math.floor(cachedMaxStack)
    end

    local sc = math.max(1, math.floor(stackCount or 1))
    local ms = math.max(1, maxStack or 20)
    local bagMs = math.max(1, (cachedMaxStack and cachedMaxStack >= 1) and math.floor(cachedMaxStack) or ms)
    local avail = (numAvailable ~= nil) and math.floor(numAvailable) or -1
    local ext = (hasExtendedCost == true)
    local purch = (isPurchasable ~= false)
    local priceUnknown = (price == nil and not ext)
    local cat = VH.ClassifyVendorItem(itemID, link, name, classID, isCraftingReagent, true)
    local isReagentBagEligible = (isCraftingReagent == true) or (classID == 7)
    local dispName = (type(name) == "string" and name ~= "") and name or ("Item #" .. tostring(itemID or slot))

    return {
        slot = slot,
        key = makeEntryKey(itemID, slot),
        itemID = itemID,
        name = dispName,
        link = link,
        icon = icon or cachedIcon or 134400,
        quality = quality or 1,
        price = math.max(0, math.floor(price or 0)),
        priceUnknown = priceUnknown,
        stackCount = sc,
        maxStack = ms,
        bagMaxStack = bagMs,
        numAvailable = avail,
        isPurchasable = purch,
        isUsable = (isUsable ~= false),
        hasExtendedCost = ext,
        category = cat,
        isReagentBagEligible = isReagentBagEligible,
        _infoPending = (quality == nil and classID == nil),
        canBuy = (not ext) and (not priceUnknown) and purch and (avail ~= 0),
    }
end

function VH.ScanMerchantItems()
    local emptyCounts = { all = 0, reagents = 0, consumable = 0, gear = 0, other = 0 }
    if not isMerchantAvailable() then
        state.items = {}
        state.catCounts = emptyCounts
        return {}, emptyCounts
    end
    if type(_G.GetMerchantNumItems) ~= "function" then
        state.items = {}
        state.catCounts = emptyCounts
        return {}, emptyCounts
    end
    local okNum, rawNum = pcall(_G.GetMerchantNumItems)
    if not okNum or hasSecret(rawNum) then
        state.items = {}
        state.catCounts = emptyCounts
        return {}, emptyCounts
    end
    local numItems = math.max(0, math.floor(safeNumber(rawNum) or 0))
    local items = {}
    local counts = { all = 0, reagents = 0, consumable = 0, gear = 0, other = 0 }

    for slot = 1, numItems do
        local entry = readSingleMerchantSlot(slot)
        if entry then
            items[#items + 1] = entry
            counts.all = counts.all + 1
            counts[entry.category] = (counts[entry.category] or 0) + 1
        end
    end

    state.items = items
    state.catCounts = counts
    state.itemsScanned = true
    return items, counts
end

local function getBagContainerList()
    local bags = {}
    local maxBag = safeNumber(_G.NUM_BAG_SLOTS) or 4
    for b = 0, maxBag do
        bags[#bags + 1] = b
    end
    local enumIdx = _G.Enum and _G.Enum.BagIndex
    local reagentBag = enumIdx and safeNumber(enumIdx.ReagentBag)
    if reagentBag and reagentBag > maxBag then
        bags[#bags + 1] = reagentBag
    end
    return bags
end

local function getBagNumSlots(bag)
    if _G.C_Container and type(_G.C_Container.GetContainerNumSlots) == "function" then
        local ok, n = pcall(_G.C_Container.GetContainerNumSlots, bag)
        if ok and not hasSecret(n) then return math.max(0, math.floor(safeNumber(n) or 0)) end
    elseif type(_G.GetContainerNumSlots) == "function" then
        local ok, n = pcall(_G.GetContainerNumSlots, bag)
        if ok and not hasSecret(n) then return math.max(0, math.floor(safeNumber(n) or 0)) end
    end
    return 0
end

local function getBagSlotInfo(bag, slot)
    if _G.C_Container and type(_G.C_Container.GetContainerItemInfo) == "function" then
        local ok, info = pcall(_G.C_Container.GetContainerItemInfo, bag, slot)
        if not ok then
            return nil, 0, true, true
        end
        if hasSecret(info) then
            return nil, 0, true, true
        end
        if type(info) == "table" then
            if hasSecret(info.itemID, info.stackCount, info.isLocked, info.hyperlink) then
                return nil, 0, true, true
            end
            local id = safeNumber(info.itemID)
            if not id and type(info.hyperlink) == "string" then
                id = tonumber(info.hyperlink:match("item:(%d+)"))
            end
            return id, safeNumber(info.stackCount) or (id and 1 or 0), info.isLocked == true, false
        end
        return nil, 0, false, false
    elseif type(_G.GetContainerItemInfo) == "function" then
        local ok, tex, cnt, locked, _, _, _, link = pcall(_G.GetContainerItemInfo, bag, slot)
        if not ok then
            return nil, 0, true, true
        end
        if hasSecret(tex, cnt, locked, link) then
            return nil, 0, true, true
        end
        local id = (type(link) == "string") and tonumber(link:match("item:(%d+)")) or nil
        if tex ~= nil and not id then
            return nil, 0, locked == true, true
        end
        return id, safeNumber(cnt) or (id and 1 or 0), locked == true, false
    end
    return nil, 0, false, false
end

local function getOwnedBagCount(itemID)
    if not itemID or itemID <= 0 then return 0 end
    if _G.C_Item and type(_G.C_Item.GetItemCount) == "function" then
        local ok, n = pcall(_G.C_Item.GetItemCount, itemID, false)
        if ok and not hasSecret(n) and tonumber(n) ~= nil then
            return math.max(0, math.floor(tonumber(n)))
        end
    elseif type(_G.GetItemCount) == "function" then
        local ok, n = pcall(_G.GetItemCount, itemID, false)
        if ok and not hasSecret(n) and tonumber(n) ~= nil then
            return math.max(0, math.floor(tonumber(n)))
        end
    end
    local total = 0
    for _, b in ipairs(getBagContainerList()) do
        local nSlots = getBagNumSlots(b)
        for s = 1, nSlots do
            local sid, cnt = getBagSlotInfo(b, s)
            if sid == itemID then
                total = total + math.max(1, cnt or 1)
            end
        end
    end
    return total
end

local function hasBagSpaceForItem(itemID, incomingQty, maxStackFallback, isReagentBagEligible)
    local bagList = getBagContainerList()
    local totalSlots = 0
    for _, b in ipairs(bagList) do
        totalSlots = totalSlots + getBagNumSlots(b)
    end
    if totalSlots <= 0 then
        -- Headless tests without container slots configured
        return true
    end
    local maxBag = safeNumber(_G.NUM_BAG_SLOTS) or 4
    local need = math.max(1, math.floor(safeNumber(incomingQty) or 1))
    local _, _, _, cachedMax = getItemInfoCached(itemID, nil, nil)
    local ms = math.max(1, math.floor(safeNumber(cachedMax) or safeNumber(maxStackFallback) or 20))
    local spareRoom = 0

    for _, b in ipairs(bagList) do
        local nSlots = getBagNumSlots(b)
        if nSlots > 0 then
            local isGeneralOrReagent = false
            if b == 0 then
                isGeneralOrReagent = true
            elseif b > maxBag then
                isGeneralOrReagent = (isReagentBagEligible == true)
            else
                local fam = nil
                if _G.C_Container and type(_G.C_Container.GetContainerNumFreeSlots) == "function" then
                    local ok, _, f = pcall(_G.C_Container.GetContainerNumFreeSlots, b)
                    if ok and not hasSecret(f) then fam = safeNumber(f) end
                elseif type(_G.GetContainerNumFreeSlots) == "function" then
                    local ok, _, f = pcall(_G.GetContainerNumFreeSlots, b)
                    if ok and not hasSecret(f) then fam = safeNumber(f) end
                elseif not (_G.C_Container and _G.C_Container.GetContainerNumFreeSlots) and not _G.GetContainerNumFreeSlots then
                    fam = 0
                end
                isGeneralOrReagent = (fam == 0)
            end
            for s = 1, nSlots do
                local sid, cnt, locked, unreadable = getBagSlotInfo(b, s)
                if not unreadable then
                    if not sid and not locked and isGeneralOrReagent then
                        spareRoom = spareRoom + ms
                        if spareRoom >= need then
                            return true
                        end
                    elseif itemID and itemID > 0 and sid == itemID and not locked and ms > 1 and cnt > 0 and cnt < ms then
                        spareRoom = spareRoom + (ms - cnt)
                        if spareRoom >= need then
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

local function resolveEntryByArg(entryOrSlot)
    if type(entryOrSlot) == "table" then
        return entryOrSlot
    end
    local items = state.items
    if #items == 0 then
        items = VH.ScanMerchantItems()
    end
    if type(entryOrSlot) == "number" then
        for _, it in ipairs(items) do
            if it.slot == entryOrSlot then return it end
        end
        return nil
    end
    if type(entryOrSlot) == "string" then
        if entryOrSlot ~= "" then
            for _, it in ipairs(items) do
                if it.key == entryOrSlot then return it end
            end
            return nil
        end
    elseif entryOrSlot ~= nil then
        return nil
    end
    if state.selectedKey then
        for _, it in ipairs(items) do
            if it.key == state.selectedKey then return it end
        end
        local selID = tonumber(tostring(state.selectedKey):match("^id:(%d+):"))
        if selID then
            for _, it in ipairs(items) do
                if it.itemID == selID then return it end
            end
        end
    end
    return nil
end

local function verifyLiveSlot(batch)
    if not batch then return nil, "no_batch" end
    local numItems = 0
    if type(_G.GetMerchantNumItems) == "function" then
        local okN, n = pcall(_G.GetMerchantNumItems)
        if okN and not hasSecret(n) then numItems = math.max(0, math.floor(safeNumber(n) or 0)) end
    end
    if batch.slot and batch.slot >= 1 and batch.slot <= numItems then
        local cur = readSingleMerchantSlot(batch.slot)
        if cur and ((not batch.itemID and cur.name == batch.name) or (batch.itemID and cur.itemID == batch.itemID)) then
            return cur, nil
        end
    end
    if batch.itemID or batch.name then
        for slot = 1, numItems do
            local cur = readSingleMerchantSlot(slot)
            if cur and ((batch.itemID and cur.itemID == batch.itemID) or (not batch.itemID and cur.name == batch.name)) then
                batch.slot = cur.slot
                return cur, nil
            end
        end
    end
    return nil, "not_stocked"
end

function VH.IsActive()
    return state.active == true
end

function VH.GetState()
    local items = state.items or {}
    local catCounts = state.catCounts or { all = 0, reagents = 0, consumable = 0, gear = 0, other = 0 }
    local activeCat = getSavedCategory()
    local searchTxt = state.searchText or ""
    local hasSearch = (trimOuter(searchTxt) ~= "")
    local filteredCount = 0
    if not hasSearch then
        filteredCount = (activeCat == "all") and (catCounts.all or 0) or (catCounts[activeCat] or 0)
    else
        for _, entry in ipairs(items) do
            if (activeCat == "all" or entry.category == activeCat) and VH.MatchesSearch(entry, searchTxt) then
                filteredCount = filteredCount + 1
            end
        end
    end
    return {
        merchantOpen = state.merchantOpen == true,
        active = state.active == true,
        waitingStep = state.waitingStep == true,
        clickStepper = state.clickStepper == true,
        category = activeCat,
        searchText = searchTxt,
        page = state.page or 1,
        selectedKey = state.selectedKey,
        customInputText = state.customInputText or "",
        itemCount = #items,
        filteredCount = filteredCount,
        catCounts = catCounts,
        batch = state.batch and {
            name = state.batch.name,
            itemID = state.batch.itemID,
            slot = state.batch.slot,
            stackCount = state.batch.stackCount,
            totalTargetUnits = state.batch.totalTargetUnits,
            boughtUnits = state.batch.boughtUnits,
            remainingChunks = #(state.batch.remainingChunks or {}),
            totalSpentEst = state.batch.totalSpentEst,
        } or nil,
        statusText = state.statusText or "Ready",
        statusKind = state.statusKind or "muted",
    }
end

function VH.Stop(reason, statusKindOverride)
    local b = state.batch
    local wasActive = state.active
    state.active = false
    state.waitingStep = false
    state.clickStepper = false
    state.stepBlockedThisCall = false
    state.serial = (state.serial or 0) + 1
    state.batch = nil

    if reason == "done" and b then
        state.statusText = string.format("Bought %dx %s (%s)",
            b.boughtUnits or 0, tostring(b.name or "item"), formatCopperCompact(b.totalSpentEst or 0))
        state.statusKind = "positive"
    elseif reason == "merchant_closed" then
        state.statusText = "Ready"
        state.statusKind = "muted"
    elseif reason == "no_money" then
        state.statusText = b and string.format("Stopped at %d/%d (not enough gold)", b.boughtUnits or 0, b.totalTargetUnits or 0)
            or "Not enough gold"
        state.statusKind = "danger"
    elseif reason == "bags_full" then
        state.statusText = b and string.format("Stopped at %d/%d (bags full)", b.boughtUnits or 0, b.totalTargetUnits or 0)
            or "Bags are full"
        state.statusKind = "warning"
    elseif reason == "sold_out" then
        state.statusText = b and string.format("Stopped at %d/%d (sold out)", b.boughtUnits or 0, b.totalTargetUnits or 0)
            or "Item sold out"
        state.statusKind = "warning"
    elseif reason == "not_stocked" then
        state.statusText = "Item no longer stocked"
        state.statusKind = "warning"
    elseif reason == "ui_error" then
        state.statusText = (type(state.statusText) == "string" and state.statusText ~= "") and state.statusText or "Purchase stopped by error"
        state.statusKind = statusKindOverride or "danger"
    elseif wasActive then
        state.statusText = (b and (b.boughtUnits or 0) > 0)
            and string.format("Stopped at %d/%d %s", b.boughtUnits or 0, b.totalTargetUnits or 0, tostring(b.name or ""))
            or "Stopped"
        state.statusKind = "warning"
    end

    if reason == "merchant_closed" then
        if state.merchantOpen and VH.RefreshUI then VH.RefreshUI() end
    elseif VH.RefreshUI then
        VH.RefreshUI()
    end
    return true
end

local function armStallWatchdog(stepSerial)
    if not (_G.C_Timer and type(_G.C_Timer.After) == "function") then return end
    _G.C_Timer.After(VH.STALL_WATCHDOG_SEC, function()
        if state.active and state.waitingStep and state.serial == stepSerial then
            local b = state.batch
            if b then
                b.awaitingMoney = false
                b.awaitingBag = false
            end
            state.waitingStep = false
            VH.Step()
        end
    end)
end

local function scheduleSettledNextStep()
    if not (state.active and state.waitingStep and state.batch) then return false end
    local b = state.batch
    b.awaitingMoney = false
    b.awaitingBag = false
    local stepSerial = state.serial
    if _G.C_Timer and type(_G.C_Timer.After) == "function" then
        _G.C_Timer.After(VH.CHUNK_SETTLE_DELAY_SEC, function()
            if state.active and state.waitingStep and state.serial == stepSerial then
                state.waitingStep = false
                VH.Step()
            end
        end)
        return true
    end
    state.waitingStep = false
    VH.Step()
    return true
end

local function isOrderFlowVendorBusy()
    local of = (ns.app and ns.app.orderFlow) or ns.OrderFlow
    if type(of) ~= "table" then return false end
    if type(of.IsVendorBusy) == "function" then
        local okB, busy = pcall(of.IsVendorBusy)
        if okB and busy == true then return true end
    end
    if type(of.GetState) == "function" then
        local okS, st = pcall(of.GetState)
        if okS and type(st) == "table" and type(st.stages) == "table" then
            local now = (type(_G.GetTime) == "function") and (safeNumber(_G.GetTime()) or 0) or 0
            local vSt = st.stages.vendor
            if type(vSt) == "table" and vSt.pendingBuy ~= nil then
                local pb = vSt.pendingBuy
                local ts = (type(pb) == "table") and safeNumber(pb.ts) or nil
                if not (ts and ts > 0 and now > 0 and (now - ts) > 5.0) then
                    return true
                end
            end
            local sSt = st.stages.sell
            if type(sSt) == "table" and sSt.pendingVendorSell ~= nil then
                local pv = sSt.pendingVendorSell
                local ts = (type(pv) == "table") and safeNumber(pv.ts) or nil
                if not (ts and ts > 0 and now > 0 and (now - ts) > 5.0) then
                    return true
                end
            end
        end
    end
    return false
end

local function syncLiveSlotInCache(liveSlot, packsBought)
    if not liveSlot or not state.items then return end
    local hasSlot = (liveSlot.slot ~= nil)
    for i = 1, #state.items do
        local it = state.items[i]
        local matched = it and (
            (hasSlot and it.slot == liveSlot.slot)
            or ((not hasSlot) and liveSlot.itemID and it.itemID == liveSlot.itemID)
        )
        if matched then
            local avail = liveSlot.numAvailable
            if avail and avail > 0 and packsBought and packsBought > 0 then
                avail = math.max(0, avail - packsBought)
            end
            it.numAvailable = avail
            it.canBuy = (not it.hasExtendedCost) and (not it.priceUnknown) and (it.isPurchasable ~= false) and (avail ~= 0)
            break
        end
    end
end

function VH.Step()
    if not state.active or not state.batch then return false, "inactive" end
    if not isMerchantAvailable() then
        VH.Stop("merchant_closed")
        return false, "merchant_closed"
    end
    if isOrderFlowVendorBusy() then
        state.statusText = "Order Flow vendor action in progress"
        VH.Stop("ui_error", "warning")
        return false, "orderflow_busy"
    end
    local b = state.batch
    local chunks = b.remainingChunks or {}
    if #chunks == 0 then
        VH.Stop("done")
        return false, "done"
    end
    if type(_G.BuyMerchantItem) ~= "function" then
        state.statusText = "BuyMerchantItem unavailable"
        VH.Stop("ui_error", "danger")
        return false, "no_api"
    end

    local liveSlot, errSlot = verifyLiveSlot(b)
    if not liveSlot then
        VH.Stop(errSlot or "not_stocked")
        return false, errSlot or "not_stocked"
    end
    if liveSlot.hasExtendedCost then
        state.statusText = "Special currency items are blocked"
        VH.Stop("ui_error", "warning")
        return false, "extended_cost"
    end
    if liveSlot.priceUnknown then
        state.statusText = "Item price unavailable"
        VH.Stop("ui_error", "warning")
        return false, "no_price"
    end
    if not liveSlot.isPurchasable then
        state.statusText = "Item is locked"
        VH.Stop("ui_error", "warning")
        return false, "not_purchasable"
    end
    if liveSlot.numAvailable == 0 then
        VH.Stop("sold_out")
        return false, "sold_out"
    end

    local origChunkUnits = chunks[1]
    local nextUnits = origChunkUnits
    local clampedByLiveStock = false
    local sc = math.max(1, tonumber(liveSlot.stackCount) or b.stackCount or 1)
    if liveSlot.numAvailable and liveSlot.numAvailable > 0 then
        local availUnits = liveSlot.numAvailable * sc
        if nextUnits > availUnits then
            nextUnits = (sc > 1) and (math.floor(availUnits / sc) * sc) or math.floor(availUnits)
            clampedByLiveStock = true
        end
    end
    if nextUnits <= 0 then
        VH.Stop("sold_out")
        return false, "sold_out"
    end

    local packs = (sc > 1) and math.ceil(nextUnits / sc) or nextUnits
    local chunkCost = packs * (liveSlot.price or b.packPrice or 0)
    local money = getPlayerMoney()
    if money ~= nil and chunkCost > 0 and money < chunkCost then
        VH.Stop("no_money")
        return false, "no_money"
    end
    if not hasBagSpaceForItem(liveSlot.itemID or b.itemID, nextUnits, liveSlot.bagMaxStack or b.maxStack, liveSlot.isReagentBagEligible) then
        VH.Stop("bags_full")
        return false, "bags_full"
    end

    state.stepBlockedThisCall = false
    state.serial = (state.serial or 0) + 1
    local stepSerial = state.serial

    local okBuy = pcall(_G.BuyMerchantItem, liveSlot.slot, nextUnits)
    if state.stepBlockedThisCall then
        state.stepBlockedThisCall = false
        if not state.active or state.batch ~= b then
            return false, "stopped"
        end
        state.clickStepper = true
        state.waitingStep = false
        state.statusText = string.format("Click Next to continue (%d/%d)",
            b.boughtUnits or 0, b.totalTargetUnits or 0)
        state.statusKind = "warning"
        syncLiveSlotInCache(liveSlot, 0)
        if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
        return true, "click_stepper"
    end
    if not state.active or state.serial ~= stepSerial or state.batch ~= b then
        return false, "stopped"
    end
    if not okBuy then
        state.statusText = "Purchase failed"
        VH.Stop("ui_error", "danger")
        return false, "buy_failed"
    end

    table.remove(chunks, 1)
    b.boughtUnits = (b.boughtUnits or 0) + nextUnits
    b.totalSpentEst = (b.totalSpentEst or 0) + chunkCost
    syncLiveSlotInCache(liveSlot, packs)

    if clampedByLiveStock then
        b.remainingChunks = {}
        if (b.boughtUnits or 0) < (b.totalTargetUnits or 0) then
            VH.Stop("sold_out")
            return true, "sold_out"
        end
        VH.Stop("done")
        return true, "done"
    end

    if #chunks == 0 then
        if (b.boughtUnits or 0) < (b.totalTargetUnits or 0) then
            VH.Stop("sold_out")
            return true, "sold_out"
        end
        VH.Stop("done")
        return true, "done"
    end

    if state.clickStepper then
        state.waitingStep = false
        state.statusText = string.format("Click Next to continue (%d/%d)",
            b.boughtUnits, b.totalTargetUnits or b.boughtUnits)
        state.statusKind = "warning"
        if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
        return true, "click_stepper"
    end

    b.awaitingMoney = (chunkCost > 0)
    b.awaitingBag = (chunkCost <= 0)
    state.waitingStep = true
    state.statusText = string.format("Buying %d/%d %s...",
        b.boughtUnits, b.totalTargetUnits or b.boughtUnits, tostring(b.name or ""))
    state.statusKind = "blue"
    if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
    armStallWatchdog(stepSerial)
    return true, "stepped"
end

local function startBatch(entry, plan)
    if state.active then return false, "batch_active" end
    if isOrderFlowVendorBusy() then
        state.statusText = "Order Flow vendor action in progress - wait a moment"
        state.statusKind = "warning"
        if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
        return false, "orderflow_busy"
    end
    if not entry then return false, "no_item" end
    if not isMerchantAvailable() then
        state.statusText = "Open a vendor first"
        state.statusKind = "warning"
        if VH.RefreshUI then VH.RefreshUI() end
        return false, "merchant_closed"
    end
    if entry.hasExtendedCost then
        state.statusText = "Special currency items are blocked"
        state.statusKind = "warning"
        if VH.RefreshUI then VH.RefreshUI() end
        return false, "extended_cost"
    end
    if entry.priceUnknown then
        state.statusText = "Item price unavailable"
        state.statusKind = "warning"
        if VH.RefreshUI then VH.RefreshUI() end
        return false, "no_price"
    end
    if not entry.isPurchasable then
        state.statusText = "Item is locked (rep/level)"
        state.statusKind = "warning"
        if VH.RefreshUI then VH.RefreshUI() end
        return false, "not_purchasable"
    end
    if entry.numAvailable == 0 or plan.soldOut then
        state.statusText = "Item is sold out"
        state.statusKind = "warning"
        if VH.RefreshUI then VH.RefreshUI() end
        return false, "sold_out"
    end
    if plan and plan.reason == "too_large" then
        state.statusText = string.format("Batch too large (max %d units / %d stacks)", VH.MAX_CUSTOM_UNITS, VH.MAX_BATCH_CHUNKS)
        state.statusKind = "warning"
        if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
        return false, "too_large"
    end
    if not plan or not plan.valid or #(plan.chunks or {}) == 0 then
        state.statusText = "Enter quantity > 0"
        state.statusKind = "warning"
        if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
        return false, "invalid_qty"
    end

    local sc = math.max(1, plan.stackCount or entry.stackCount or 1)
    local firstChunk = plan.chunks[1]
    local firstPacks = (sc > 1) and math.ceil(firstChunk / sc) or firstChunk
    local firstCost = firstPacks * (entry.price or 0)
    local money = getPlayerMoney()
    if money ~= nil and firstCost > 0 and money < firstCost then
        state.statusText = "Not enough gold"
        state.statusKind = "danger"
        if VH.RefreshUI then VH.RefreshUI() end
        return false, "no_money"
    end
    if not hasBagSpaceForItem(entry.itemID, firstChunk, entry.bagMaxStack or entry.maxStack, entry.isReagentBagEligible) then
        state.statusText = "Bags are full"
        state.statusKind = "warning"
        if VH.RefreshUI then VH.RefreshUI() end
        return false, "bags_full"
    end

    local chunksCopy = {}
    for i, c in ipairs(plan.chunks) do chunksCopy[i] = c end

    state.serial = (state.serial or 0) + 1
    state.active = true
    state.waitingStep = false
    state.clickStepper = false
    state.stepBlockedThisCall = false
    state.batch = {
        slot = entry.slot,
        itemID = entry.itemID,
        name = entry.name,
        stackCount = sc,
        maxStack = entry.bagMaxStack or entry.maxStack or 20,
        packPrice = entry.price or 0,
        totalTargetUnits = plan.buyUnits,
        boughtUnits = 0,
        totalSpentEst = 0,
        remainingChunks = chunksCopy,
        awaitingMoney = false,
        awaitingBag = false,
    }
    return VH.Step()
end

function VH.BuyStack(entryOrSlot)
    if hasSecret(entryOrSlot) then return false, "invalid_arg" end
    local entry = resolveEntryByArg(entryOrSlot)
    if not entry then return false, "no_item" end
    local plan = VH.ComputeStackPurchase(entry)
    return startBatch(entry, plan)
end

function VH.BuyCustom(entryOrSlot, requestedUnits)
    if hasSecret(entryOrSlot, requestedUnits) then return false, "invalid_arg" end
    local entry = resolveEntryByArg(entryOrSlot)
    if not entry then
        state.statusText = "Select an item first"
        state.statusKind = "warning"
        if VH.RefreshUI then VH.RefreshUI() end
        return false, "no_item"
    end
    local req = requestedUnits
    if req == nil then
        req = safeNumber(tonumber(trimOuter(state.customInputText)))
    end
    local plan = VH.ComputeRoundedPurchase(req, entry.stackCount, entry.maxStack, entry.numAvailable, entry.price)
    return startBatch(entry, plan)
end

function VH.SetCategory(catKey)
    if hasSecret(catKey) then return state.category end
    setSavedCategory(catKey)
    state.page = 1
    if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
    return state.category
end

function VH.SetPage(pageNum)
    if hasSecret(pageNum) then return state.page end
    local n = safeNumber(tonumber(pageNum))
    local nextPage = math.max(1, math.floor(n or 1))
    if nextPage ~= state.page then
        state.page = nextPage
        if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
    end
    return state.page
end

function VH.SelectEntry(entryOrKey)
    if hasSecret(entryOrKey) then return nil end
    local entry = resolveEntryByArg(entryOrKey)
    state.selectedKey = entry and entry.key or nil
    if VH.RenderCachedUI then VH.RenderCachedUI() elseif VH.RefreshUI then VH.RefreshUI() end
    return entry
end

function VH.SetCustomQtyText(txt, silent)
    if hasSecret(txt) then return end
    state.customInputText = tostring(txt or "")
    local panel = VH.panel
    if panel and panel.customBox and panel.customBox.GetText and panel.customBox.SetText then
        local okG, cur = pcall(panel.customBox.GetText, panel.customBox)
        if not okG or hasSecret(cur) or cur ~= state.customInputText then
            state.suppressEditChanged = true
            pcall(panel.customBox.SetText, panel.customBox, state.customInputText)
            state.suppressEditChanged = false
        end
    end
    if silent then return end
    if VH.RefreshCustomPreview then
        VH.RefreshCustomPreview()
    elseif VH.RefreshUI then
        VH.RefreshUI()
    end
end

function VH.SetSearchText(txt, silent)
    if hasSecret(txt) then return end
    state.searchText = tostring(txt or "")
    state.page = 1
    local panel = VH.panel
    if panel and panel.searchBox and panel.searchBox.GetText and panel.searchBox.SetText then
        local okG, cur = pcall(panel.searchBox.GetText, panel.searchBox)
        if not okG or hasSecret(cur) or cur ~= state.searchText then
            state.suppressSearchChanged = true
            pcall(panel.searchBox.SetText, panel.searchBox, state.searchText)
            state.suppressSearchChanged = false
        end
    end
    if silent then return end
    if VH.RenderCachedUI then
        VH.RenderCachedUI()
    elseif VH.RefreshUI then
        VH.RefreshUI()
    end
end

local function makeBarButton(parent, label, w, h, variant, onClick, opts)
    opts = opts or {}
    local theme = ns.Theme
    local btn
    if theme and type(theme.CreatePlateButton) == "function" then
        btn = theme.CreatePlateButton(parent, label, w, h, {
            variant = variant or "secondary",
            fontSize = opts.fontSize or 11,
            radius = opts.radius or 8,
            border = opts.border,
            weight = opts.weight,
        })
        btn._usesPlateButton = true
    else
        btn = _G.CreateFrame("Button", nil, parent)
        btn:SetSize(w, h)
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("CENTER", 0, 0)
        fs:SetText(label)
        if btn.SetFontString then btn:SetFontString(fs) end
        btn.fs = fs
    end
    if btn.SetScript then
        btn:SetScript("OnClick", onClick)
    end
    vhAttachPressFeedback(btn, { noShift = btn._usesPlateButton == true })
    return btn
end

local function safeFrameHorizontalBounds(frameObj, fallbackScale)
    if not frameObj or hasSecret(frameObj) then return nil, nil, fallbackScale end
    if type(frameObj.IsShown) == "function" then
        local okS, shown = pcall(frameObj.IsShown, frameObj)
        if not okS or hasSecret(shown) or not shown then return nil, nil, fallbackScale end
    end
    local effScale = fallbackScale or 1
    if type(frameObj.GetEffectiveScale) == "function" then
        local okSc, sc = pcall(frameObj.GetEffectiveScale, frameObj)
        if okSc and not hasSecret(sc) and type(sc) == "number" and sc > 0 then
            effScale = sc
        end
    end
    local left, right
    if type(frameObj.GetLeft) == "function" then
        local okL, rawL = pcall(frameObj.GetLeft, frameObj)
        if okL and not hasSecret(rawL) and safeNumber(rawL, true) then
            left = rawL * effScale
        end
    end
    if type(frameObj.GetRight) == "function" then
        local okR, rawR = pcall(frameObj.GetRight, frameObj)
        if okR and not hasSecret(rawR) and safeNumber(rawR, true) then
            right = rawR * effScale
        end
    end
    if not left and right and type(frameObj.GetWidth) == "function" then
        local okW, rawW = pcall(frameObj.GetWidth, frameObj)
        if okW and not hasSecret(rawW) and safeNumber(rawW) then
            left = right - rawW * effScale
        end
    end
    if not right and left and type(frameObj.GetWidth) == "function" then
        local okW, rawW = pcall(frameObj.GetWidth, frameObj)
        if okW and not hasSecret(rawW) and safeNumber(rawW) then
            right = left + rawW * effScale
        end
    end
    return left, right, effScale
end

function VH.UpdateDockPosition()
    local panel = VH.panel
    local mf = _G.MerchantFrame
    if not (panel and mf and not hasSecret(mf) and panel.ClearAllPoints and panel.SetPoint) then return end
    panel:ClearAllPoints()

    local uiScale = 1
    if _G.UIParent and type(_G.UIParent.GetEffectiveScale) == "function" then
        local okU, us = pcall(_G.UIParent.GetEffectiveScale, _G.UIParent)
        if okU and not hasSecret(us) and type(us) == "number" and us > 0 then
            uiScale = us
        end
    end
    local screenW = 1920
    if _G.UIParent and type(_G.UIParent.GetWidth) == "function" then
        local okW, rw = pcall(_G.UIParent.GetWidth, _G.UIParent)
        if okW and not hasSecret(rw) and safeNumber(rw) and rw > 0 then
            screenW = rw * uiScale
        end
    end
    local panelW = VH.DOCK_PANEL_WIDTH * uiScale
    local gapPx = VH.DOCK_GAP_X * uiScale
    local mfL, mfR = safeFrameHorizontalBounds(mf, uiScale)

    local cbModal = ns.app and ns.app.ui and ns.app.ui.cartBuyerModal
    local cbShown = cbModal and not hasSecret(cbModal) and type(cbModal.IsShown) == "function"
    if cbShown then
        local okS, s = pcall(cbModal.IsShown, cbModal)
        cbShown = (okS and not hasSecret(s) and s == true)
    end

    local cbDockedToMerchant = false
    local cbSide = "right"
    if cbShown then
        local cbL, cbR = safeFrameHorizontalBounds(cbModal, uiScale)
        if mfL and mfR and cbL and cbR then
            local cbCenter = (cbL + cbR) * 0.5
            local mfCenter = (mfL + mfR) * 0.5
            if cbCenter >= mfCenter then
                if cbL <= (mfR + 80 * uiScale) then
                    cbDockedToMerchant = true
                    cbSide = "right"
                end
            else
                if cbR >= (mfL - 80 * uiScale) then
                    cbDockedToMerchant = true
                    cbSide = "left"
                end
            end
        elseif ns.app and ns.app.orderFlow and type(ns.app.orderFlow.GetState) == "function" then
            local okOf, st = pcall(ns.app.orderFlow.GetState)
            if okOf and type(st) == "table" and st.activeStage == "vendor" then
                cbDockedToMerchant = true
                cbSide = "right"
            end
        end
    end

    if cbDockedToMerchant then
        local _, cbR = safeFrameHorizontalBounds(cbModal, uiScale)
        local cbL = select(1, safeFrameHorizontalBounds(cbModal, uiScale))
        if cbSide == "right" then
            if cbR and (cbR + gapPx + panelW) <= screenW then
                panel:SetPoint("TOPLEFT", cbModal, "TOPRIGHT", VH.DOCK_GAP_X, 0)
                return
            elseif mfL and (mfL - gapPx - panelW) >= 0 then
                panel:SetPoint("TOPRIGHT", mf, "TOPLEFT", -VH.DOCK_GAP_X, 0)
                return
            elseif cbR then
                panel:SetPoint("TOPLEFT", cbModal, "TOPRIGHT", VH.DOCK_GAP_X, 0)
                return
            end
            panel:SetPoint("TOPRIGHT", mf, "TOPLEFT", -VH.DOCK_GAP_X, 0)
            return
        else
            if mfR and (mfR + gapPx + panelW) <= screenW then
                panel:SetPoint("TOPLEFT", mf, "TOPRIGHT", VH.DOCK_GAP_X, 0)
                return
            elseif cbL and (cbL - gapPx - panelW) >= 0 then
                panel:SetPoint("TOPRIGHT", cbModal, "TOPLEFT", -VH.DOCK_GAP_X, 0)
                return
            end
            panel:SetPoint("TOPLEFT", mf, "TOPRIGHT", VH.DOCK_GAP_X, 0)
            return
        end
    end

    if mfR and (mfR + gapPx + panelW) > screenW and mfL and (mfL - gapPx - panelW) >= 0 then
        panel:SetPoint("TOPRIGHT", mf, "TOPLEFT", -VH.DOCK_GAP_X, 0)
        return
    end

    panel:SetPoint("TOPLEFT", mf, "TOPRIGHT", VH.DOCK_GAP_X, 0)
end

local function createVendorPanel(mf)
    local panel = _G.CreateFrame("Frame", "MerchantMasterVendorHelperPanel", mf)
    panel:SetWidth(VH.DOCK_PANEL_WIDTH)
    panel:SetHeight(352)
    panel:SetPoint("TOPLEFT", mf, "TOPRIGHT", VH.DOCK_GAP_X, 0)
    panel:Hide()

    local theme = ns.Theme
    if theme and type(theme.NineApple) == "function" then
        panel._bgSurf = theme.NineApple(panel, "glass_r10", "cardBg", "borderStrong", { noSpecular = true })
    end

    local topAccent = panel:CreateTexture(nil, "ARTWORK", nil, 1)
    topAccent:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -1)
    topAccent:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -1)
    topAccent:SetHeight(2)
    do
        local p = getPalette()
        local ac = p.gold or p.accentGold or p.accentBlue or { 0.85, 0.68, 0.28, 0.85 }
        topAccent:SetColorTexture(ac[1], ac[2], ac[3], 0.72)
    end
    panel._topAccent = topAccent

    local titleFs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleFs:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -9)
    if titleFs.SetJustifyH then titleFs:SetJustifyH("LEFT") end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(titleFs, 12, "semibold")
    end
    titleFs:SetText("Vendor Helper")
    panel.titleFs = titleFs

    local stopBtn = makeBarButton(panel, "Stop", 44, 20, "danger", function()
        VH.Stop("user_stop")
    end, { fontSize = 10, radius = 6 })
    stopBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -6)
    if stopBtn.SetMotionScriptsWhileDisabled then stopBtn:SetMotionScriptsWhileDisabled(true) end
    if stopBtn.SetEnabled then stopBtn:SetEnabled(false) end
    attachVendorTooltip(stopBtn, "Stop Buying", {
        "Immediately stops a multi-stack custom purchase.",
        "Disabled when idle.",
    })
    panel.stopBtn = stopBtn
    titleFs:SetPoint("RIGHT", stopBtn, "LEFT", -6, 0)

    -- Category filter pills: All | Reagents | Cons | Gear | Other (264px total across 280px panel)
    panel.catButtons = {}
    local catWidths = { all = 34, reagents = 74, consumable = 46, gear = 48, other = 46 }
    local cx = 8
    for _, cat in ipairs(VH.ITEM_CATEGORIES) do
        local cw = catWidths[cat.key] or 46
        local cb = makeBarButton(panel, cat.label, cw, 18, "secondary", function()
            VH.SetCategory(cat.key)
        end, { fontSize = 9.5, radius = 6 })
        cb:SetPoint("TOPLEFT", panel, "TOPLEFT", cx, -30)
        panel.catButtons[cat.key] = cb
        cx = cx + cw + 4
    end

    -- Multi-token item search box (y = -52, height = 20 -> list starts at VH.LIST_TOP_Y = 78)
    local searchBox = _G.CreateFrame("EditBox", "MerchantMasterVendorSearchBox", panel, "InputBoxTemplate")
    searchBox:SetHeight(20)
    searchBox:SetWidth(VH.DOCK_PANEL_WIDTH - 16)
    searchBox:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -52)
    searchBox:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -52)
    if searchBox.SetAutoFocus then searchBox:SetAutoFocus(false) end
    if searchBox.SetMaxLetters then searchBox:SetMaxLetters(64) end
    if theme and type(theme.StyleEditBox) == "function" then
        theme.StyleEditBox(searchBox, { pill = false, border = true, fontSize = 10.5, leftInset = 7, rightInset = 22 })
    end
    local searchPlaceholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    searchPlaceholder:SetPoint("LEFT", searchBox, "LEFT", 8, 0)
    searchPlaceholder:SetPoint("RIGHT", searchBox, "RIGHT", -22, 0)
    if searchPlaceholder.SetJustifyH then searchPlaceholder:SetJustifyH("LEFT") end
    if searchPlaceholder.SetWordWrap then searchPlaceholder:SetWordWrap(false) end
    if searchPlaceholder.SetMaxLines then searchPlaceholder:SetMaxLines(1) end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(searchPlaceholder, 10, "regular")
    end
    searchPlaceholder:SetText("Search items...")

    local searchClearBtn = makeBarButton(searchBox, "x", 18, 16, "ghost", function()
        VH.SetSearchText("")
        if searchBox.ClearFocus then searchBox:ClearFocus() end
    end, { fontSize = 9.5, radius = 6 })
    if searchClearBtn.ClearAllPoints then searchClearBtn:ClearAllPoints() end
    searchClearBtn:SetPoint("RIGHT", searchBox, "RIGHT", -2, 0)
    searchClearBtn:Hide()
    attachVendorTooltip(searchClearBtn, "Clear Search", {
        "Clears the item search filter.",
    })

    local function syncSearchPlaceholder()
        local focused = false
        if searchBox.HasFocus then
            local okF, f = pcall(searchBox.HasFocus, searchBox)
            if okF and not hasSecret(f) and f == true then focused = true end
        end
        if state.searchText ~= "" or focused then
            safeHide(searchPlaceholder)
        else
            safeShow(searchPlaceholder)
        end
    end
    searchBox:SetScript("OnTextChanged", function(self)
        if state.suppressSearchChanged then return end
        local okT, txt = pcall(self.GetText, self)
        if not okT or hasSecret(txt) then return end
        local nextTxt = tostring(txt or "")
        if nextTxt ~= state.searchText then
            state.searchText = nextTxt
            state.page = 1
            VH.RenderCachedUI()
        else
            syncSearchPlaceholder()
        end
    end)
    searchBox:SetScript("OnEditFocusGained", syncSearchPlaceholder)
    searchBox:SetScript("OnEditFocusLost", syncSearchPlaceholder)
    searchBox:SetScript("OnEnterPressed", function(self)
        if self.ClearFocus then self:ClearFocus() end
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        if state.searchText ~= "" then
            VH.SetSearchText("")
        end
        if self.ClearFocus then self:ClearFocus() end
    end)
    panel.searchBox = searchBox
    panel.searchPlaceholder = searchPlaceholder
    panel.searchClearBtn = searchClearBtn

    local function handleWheel(delta)
        local tp = state.totalPages or 1
        if tp <= 1 then return end
        local cur = state.page or 1
        local nextPage = cur
        if (delta or 0) > 0 then
            nextPage = math.max(1, cur - 1)
        elseif (delta or 0) < 0 then
            nextPage = math.min(tp, cur + 1)
        end
        if nextPage ~= cur then
            state.page = nextPage
            VH.RenderCachedUI()
        end
    end
    local function onSetPageOffset(off)
        local tp = state.totalPages or 1
        if tp <= 1 then return end
        local targetPage = math.max(1, math.min(tp, math.floor((tonumber(off) or 0) + 0.5) + 1))
        if targetPage ~= state.page then
            state.page = targetPage
            VH.RenderCachedUI()
        end
    end

    local listScrollHost = _G.CreateFrame("Frame", nil, panel)
    listScrollHost:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -VH.LIST_TOP_Y)
    listScrollHost:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -VH.LIST_TOP_Y)
    listScrollHost:SetHeight(VH.ITEM_PAGE_SIZE * 28 - 2)
    if listScrollHost.EnableMouse then listScrollHost:EnableMouse(false) end
    panel._listScrollHost = listScrollHost
    if theme and type(theme.CreateLightScrollbar) == "function" then
        panel.scrollBar = theme.CreateLightScrollbar(listScrollHost, handleWheel, onSetPageOffset, {
            rightOffset = -3,
            padY = 1,
            width = 6,
            thumbWidth = 4,
            rowH = 28,
        })
    end

    -- 6 item rows (26px height, 28px pitch)
    panel.rows = {}
    for i = 1, VH.ITEM_PAGE_SIZE do
        local row = _G.CreateFrame("Button", nil, panel)
        row:SetHeight(26)
        row:SetWidth(VH.DOCK_PANEL_WIDTH - 16)
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -(VH.LIST_TOP_Y + (i - 1) * 28))
        row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -(VH.LIST_TOP_Y + (i - 1) * 28))
        if theme and type(theme.NineApple) == "function" then
            row._bgSurf = theme.NineApple(row, "glass_r8", "cardAltBg", "border", { noSpecular = true })
        end
        local selBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        if selBg.SetAllPoints then selBg:SetAllPoints(row) else selBg:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0) end
        selBg:SetColorTexture(0.20, 0.58, 1.00, 0.20)
        selBg:Hide()
        row.selBg = selBg

        local hl = row:CreateTexture(nil, "ARTWORK", nil, 0)
        if hl.SetAllPoints then hl:SetAllPoints(row) else hl:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0) end
        do
            local p = getPalette()
            if p and p.mode == "light" then
                hl:SetColorTexture(0, 0, 0, 0.06)
            else
                hl:SetColorTexture(1, 1, 1, 0.08)
            end
        end
        hl:Hide()
        row.hl = hl

        local ic = row:CreateTexture(nil, "ARTWORK", nil, 1)
        ic:SetSize(18, 18)
        ic:SetPoint("LEFT", row, "LEFT", 6, 0)
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.iconTex = ic

        local stackBtn = makeBarButton(row, "Stack", 46, 20, "secondary", function(self)
            local e = self:GetParent() and self:GetParent()._entry
            if not e then return end
            VH.SelectEntry(e)
            VH.BuyStack(e)
        end, { fontSize = 9.5, radius = 6, weight = "semibold" })
        stackBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        if stackBtn.SetMotionScriptsWhileDisabled then stackBtn:SetMotionScriptsWhileDisabled(true) end
        if stackBtn.EnableMouseWheel then stackBtn:EnableMouseWheel(true) end
        if stackBtn.SetScript then
            stackBtn:SetScript("OnMouseWheel", function(_, delta)
                handleWheel(delta)
            end)
        end
        attachVendorTooltip(stackBtn,
            function(self)
                local e = self:GetParent() and self:GetParent()._entry
                return e and ("Buy Stack: " .. tostring(e.name)) or "Buy Stack"
            end,
            function(self)
                local e = self:GetParent() and self:GetParent()._entry
                if not e then return {} end
                if e.hasExtendedCost then
                    return { "Requires special currency (buy manually)." }
                elseif e.priceUnknown then
                    return { "Price unavailable from vendor API." }
                elseif not e.isPurchasable then
                    return { "Locked by reputation or level requirement." }
                elseif e.numAvailable == 0 then
                    return { "Sold out at this vendor." }
                end
                local plan = VH.ComputeStackPurchase(e)
                local packNote = (e.stackCount > 1) and string.format(" (%dx%d)", plan.packs, e.stackCount) or ""
                return {
                    string.format("Buys %dx%s for %s.", plan.buyUnits, packNote, formatCopperCompact(plan.totalCost)),
                }
            end)
        row.stackBtn = stackBtn

        local priceFs = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        priceFs:SetPoint("RIGHT", stackBtn, "LEFT", -5, 0)
        priceFs:SetHeight(16)
        if priceFs.SetJustifyH then priceFs:SetJustifyH("RIGHT") end
        if priceFs.SetWordWrap then priceFs:SetWordWrap(false) end
        if priceFs.SetMaxLines then priceFs:SetMaxLines(1) end
        if theme and type(theme.ApplyFont) == "function" then
            theme.ApplyFont(priceFs, 9.5, "semibold")
        end
        row.priceFs = priceFs

        local nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        nameFs:SetPoint("LEFT", ic, "RIGHT", 5, 0)
        nameFs:SetPoint("RIGHT", priceFs, "LEFT", -4, 0)
        nameFs:SetHeight(16)
        if nameFs.SetJustifyH then nameFs:SetJustifyH("LEFT") end
        if nameFs.SetWordWrap then nameFs:SetWordWrap(false) end
        if nameFs.SetMaxLines then nameFs:SetMaxLines(1) end
        if theme and type(theme.ApplyFont) == "function" then
            theme.ApplyFont(nameFs, 11, "semibold")
        end
        row.nameFs = nameFs

        row:SetScript("OnClick", function(self)
            local e = self._entry
            if not e then return end
            VH.SelectEntry(e)
            if panel.customBox and panel.customBox.SetFocus then
                pcall(panel.customBox.SetFocus, panel.customBox)
            end
        end)
        if row.EnableMouseWheel then row:EnableMouseWheel(true) end
        if row.SetScript then
            row:SetScript("OnMouseWheel", function(_, delta)
                handleWheel(delta)
            end)
        end
        attachVendorTooltip(row,
            function(self) return self._entry and self._entry.name or "" end,
            function(self)
                local e = self._entry
                if not e then return {} end
                local lines = {}
                local packLabel = e.hasExtendedCost and "Special currency item"
                    or (e.stackCount > 1)
                        and string.format("Sold per %d (%s each pack)", e.stackCount, formatCopperCompact(e.price))
                        or string.format("Sold per 1 (%s)", formatCopperCompact(e.price))
                lines[#lines + 1] = packLabel .. "  |  Stack max: " .. tostring(e.maxStack)
                if e.numAvailable and e.numAvailable > 0 then
                    lines[#lines + 1] = string.format("Vendor stock: %d pack(s) left", e.numAvailable)
                elseif e.numAvailable == 0 then
                    lines[#lines + 1] = "Vendor stock: Sold out"
                end
                if e.itemID then
                    lines[#lines + 1] = "In bags: " .. tostring(getOwnedBagCount(e.itemID))
                end
                lines[#lines + 1] = "Click row to enter custom qty below, or click Stack."
                return lines
            end,
            function(self) return self._entry and self._entry.slot or nil end)
        vhAttachPressFeedback(row, { target = ic, hoverTex = hl, hoverAlpha = 0.12, hoverDur = 0.09 })
        row:Hide()
        panel.rows[i] = row
    end

    local emptyFs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    emptyFs:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -(VH.LIST_TOP_Y + 12))
    emptyFs:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -(VH.LIST_TOP_Y + 12))
    emptyFs:SetHeight(16)
    if emptyFs.SetJustifyH then emptyFs:SetJustifyH("CENTER") end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(emptyFs, 10, "regular")
    end
    emptyFs:SetText("No items at this vendor")
    emptyFs:Hide()
    panel.emptyFs = emptyFs

    local prevBtn = makeBarButton(panel, "<", 26, 20, "secondary", function()
        local nextPage = math.max(1, (state.page or 1) - 1)
        if nextPage ~= state.page then
            state.page = nextPage
            VH.RenderCachedUI()
        end
    end)
    prevBtn:Hide()
    panel.prevBtn = prevBtn

    local nextBtn = makeBarButton(panel, ">", 26, 20, "secondary", function()
        local tp = state.totalPages or 1
        local nextPage = math.min(tp, (state.page or 1) + 1)
        if nextPage ~= state.page then
            state.page = nextPage
            VH.RenderCachedUI()
        end
    end)
    nextBtn:Hide()
    panel.nextBtn = nextBtn

    local pageFs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    if pageFs.SetJustifyH then pageFs:SetJustifyH("CENTER") end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(pageFs, 10, "regular")
    end
    pageFs:Hide()
    panel.pageFs = pageFs

    local moreBadge = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    if moreBadge.SetJustifyH then moreBadge:SetJustifyH("RIGHT") end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(moreBadge, 10, "semibold")
    end
    moreBadge:Hide()
    panel.moreBadge = moreBadge

    -- Custom Buy card footer
    local customCard = _G.CreateFrame("Frame", nil, panel)
    customCard:SetHeight(68)
    customCard:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 8, 22)
    customCard:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -8, 22)
    if theme and type(theme.NineApple) == "function" then
        customCard._bgSurf = theme.NineApple(customCard, "glass_r8", "cardAltBg", "border", { noSpecular = true })
    end
    panel.customCard = customCard

    local selIcon = customCard:CreateTexture(nil, "ARTWORK", nil, 1)
    selIcon:SetSize(14, 14)
    selIcon:SetPoint("TOPLEFT", customCard, "TOPLEFT", 8, -7)
    selIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    selIcon:Hide()
    panel.selIcon = selIcon

    local selPackFs = customCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    selPackFs:SetPoint("TOPRIGHT", customCard, "TOPRIGHT", -8, -8)
    selPackFs:SetHeight(14)
    if selPackFs.SetJustifyH then selPackFs:SetJustifyH("RIGHT") end
    if selPackFs.SetWordWrap then selPackFs:SetWordWrap(false) end
    if selPackFs.SetMaxLines then selPackFs:SetMaxLines(1) end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(selPackFs, 9.5, "regular")
    end
    panel.selPackFs = selPackFs

    local selNameFs = customCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    selNameFs:SetPoint("LEFT", selIcon, "RIGHT", 4, 0)
    selNameFs:SetPoint("RIGHT", selPackFs, "LEFT", -4, 0)
    selNameFs:SetHeight(14)
    if selNameFs.SetJustifyH then selNameFs:SetJustifyH("LEFT") end
    if selNameFs.SetWordWrap then selNameFs:SetWordWrap(false) end
    if selNameFs.SetMaxLines then selNameFs:SetMaxLines(1) end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(selNameFs, 10.5, "semibold")
    end
    panel.selNameFs = selNameFs

    local needLblFs = customCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    needLblFs:SetPoint("TOPLEFT", customCard, "TOPLEFT", 8, -28)
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(needLblFs, 10, "regular")
    end
    needLblFs:SetText("Need:")
    panel.needLblFs = needLblFs

    local customBox = _G.CreateFrame("EditBox", "MerchantMasterVendorCustomQtyBox", customCard, "InputBoxTemplate")
    customBox:SetSize(74, 22)
    customBox:SetPoint("TOPLEFT", customCard, "TOPLEFT", 44, -24)
    if customBox.SetAutoFocus then customBox:SetAutoFocus(false) end
    if customBox.SetNumeric then customBox:SetNumeric(true) end
    if customBox.SetMaxLetters then customBox:SetMaxLetters(5) end
    if theme and type(theme.StyleEditBox) == "function" then
        theme.StyleEditBox(customBox, { pill = false, border = true, fontSize = 11, leftInset = 6, rightInset = 6 })
    end
    customBox:SetScript("OnTextChanged", function(self)
        if state.suppressEditChanged then return end
        local okT, txt = pcall(self.GetText, self)
        if not okT or hasSecret(txt) then return end
        state.customInputText = tostring(txt or "")
        VH.RefreshCustomPreview()
    end)
    customBox:SetScript("OnEnterPressed", function(self)
        if self.ClearFocus then self:ClearFocus() end
        if state.active and state.clickStepper then
            VH.Step()
        elseif not state.active then
            VH.BuyCustom()
        end
    end)
    customBox:SetScript("OnEscapePressed", function(self)
        if self.ClearFocus then self:ClearFocus() end
    end)
    panel.customBox = customBox

    local buyCustomBtn = makeBarButton(customCard, "Buy", 118, 22, "primary", function()
        if state.active and state.clickStepper then
            VH.Step()
        else
            VH.BuyCustom()
        end
    end, { fontSize = 10, radius = 6, weight = "semibold" })
    if buyCustomBtn.ClearAllPoints then buyCustomBtn:ClearAllPoints() end
    buyCustomBtn:SetPoint("TOPLEFT", customBox, "TOPRIGHT", 6, 0)
    buyCustomBtn:SetPoint("TOPRIGHT", customCard, "TOPRIGHT", -8, -24)
    buyCustomBtn:SetHeight(22)
    if buyCustomBtn.SetMotionScriptsWhileDisabled then buyCustomBtn:SetMotionScriptsWhileDisabled(true) end
    attachVendorTooltip(buyCustomBtn,
        function()
            if state.active and state.clickStepper then
                return "Next Purchase Step"
            end
            return "Buy Rounded Custom Quantity"
        end,
        function()
            if state.active and state.clickStepper and state.batch then
                return {
                    string.format("Click to buy the next chunk (%d/%d bought so far).",
                        state.batch.boughtUnits or 0, state.batch.totalTargetUnits or 0),
                    "Required when WoW blocks automatic multi-stack vendor calls.",
                }
            end
            return {
                "Buys the entered quantity rounded up to the vendor's pack size.",
                "For example, 183 vials sold per 5 buys 185 (37 packs).",
            }
        end)
    panel.buyCustomBtn = buyCustomBtn

    local previewFs = customCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    previewFs:SetPoint("BOTTOMLEFT", customCard, "BOTTOMLEFT", 8, 6)
    previewFs:SetPoint("BOTTOMRIGHT", customCard, "BOTTOMRIGHT", -8, 6)
    previewFs:SetHeight(14)
    if previewFs.SetJustifyH then previewFs:SetJustifyH("LEFT") end
    if previewFs.SetWordWrap then previewFs:SetWordWrap(false) end
    if previewFs.SetMaxLines then previewFs:SetMaxLines(1) end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(previewFs, 9.5, "regular")
    end
    panel.previewFs = previewFs

    local statusFs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusFs:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 6)
    statusFs:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 6)
    statusFs:SetHeight(14)
    if statusFs.SetJustifyH then statusFs:SetJustifyH("LEFT") end
    if statusFs.SetWordWrap then statusFs:SetWordWrap(false) end
    if statusFs.SetMaxLines then statusFs:SetMaxLines(1) end
    if theme and type(theme.ApplyFont) == "function" then
        theme.ApplyFont(statusFs, 10, "regular")
    end
    panel.statusFs = statusFs

    if panel.EnableMouseWheel then panel:EnableMouseWheel(true) end
    if panel.SetScript then
        panel:SetScript("OnMouseWheel", function(_, delta)
            handleWheel(delta)
        end)
    end

    local function paintPanel()
        paintSurfaceFallback(panel._bgSurf)
        paintSurfaceFallback(customCard._bgSurf)
        local p = getPalette()
        local ac = p.gold or p.accentGold or p.accentBlue or { 0.85, 0.68, 0.28, 0.85 }
        if topAccent and topAccent.SetColorTexture then
            topAccent:SetColorTexture(ac[1], ac[2], ac[3], 0.72)
        end
        if titleFs.SetTextColor and p.text then
            titleFs:SetTextColor(p.text[1], p.text[2], p.text[3], p.text[4] or 1)
        end
        if selNameFs.SetTextColor and p.text then
            selNameFs:SetTextColor(p.text[1], p.text[2], p.text[3], p.text[4] or 1)
        end
        if emptyFs.SetTextColor and p.textMuted then
            emptyFs:SetTextColor(p.textMuted[1], p.textMuted[2], p.textMuted[3], p.textMuted[4] or 1)
        end
        if pageFs.SetTextColor and p.textMuted then
            pageFs:SetTextColor(p.textMuted[1], p.textMuted[2], p.textMuted[3], p.textMuted[4] or 1)
        end
        if moreBadge.SetTextColor then
            local mc = p.accentBlue or p.gold or p.textSecondary or { 0.35, 0.75, 1.0, 1 }
            moreBadge:SetTextColor(mc[1], mc[2], mc[3], mc[4] or 1)
        end
        if needLblFs.SetTextColor and p.textSecondary then
            needLblFs:SetTextColor(p.textSecondary[1], p.textSecondary[2], p.textSecondary[3], p.textSecondary[4] or 0.8)
        end
        if searchPlaceholder.SetTextColor and p.textMuted then
            searchPlaceholder:SetTextColor(p.textMuted[1], p.textMuted[2], p.textMuted[3], p.textMuted[4] or 0.75)
        end
        if panel.scrollBar and panel.scrollBar.PaintTheme then
            panel.scrollBar:PaintTheme(p and p.mode == "light")
        end
        local hlCol = (p and p.mode == "light") and { 0, 0, 0, 0.06 } or { 1, 1, 1, 0.08 }
        local selCol = p.accentBlue or { 0.20, 0.58, 1.00, 1 }
        for _, row in ipairs(panel.rows or {}) do
            if row.hl and row.hl.SetColorTexture then
                row.hl:SetColorTexture(hlCol[1], hlCol[2], hlCol[3], hlCol[4])
            end
            if row.selBg and row.selBg.SetColorTexture then
                row.selBg:SetColorTexture(selCol[1], selCol[2], selCol[3], 0.22)
            end
        end
        VH.RenderCachedUI()
    end

    if theme and type(theme.RegisterWidget) == "function" then
        theme.RegisterWidget(panel, paintPanel)
    end
    if theme and type(theme.OnCurrencyChanged) == "function" then
        theme.OnCurrencyChanged(function()
            if state.merchantOpen and VH.panel and VH.panel.IsShown and VH.panel:IsShown() then
                VH.RenderCachedUI()
            end
        end)
    end

    return panel
end

local function resolveSelectedEntryFromCache()
    local items = state.items or {}
    if state.selectedKey then
        for _, e in ipairs(items) do
            if e.key == state.selectedKey then
                return e
            end
        end
        local selID = tonumber(tostring(state.selectedKey):match("^id:(%d+):"))
        if selID then
            for _, e in ipairs(items) do
                if e.itemID == selID then
                    state.selectedKey = e.key
                    return e
                end
            end
        end
    end
    return nil
end

function VH.RefreshCustomPreview()
    local panel = VH.panel
    if not panel then return end
    local pal = getPalette()
    local selEntry = resolveSelectedEntryFromCache()
    local money = getPlayerMoney()
    local buyEnabled = false
    local buyLabel = "Buy"
    local previewText = ""
    local previewHex = "hexMuted"

    if state.active and state.clickStepper and state.batch then
        if panel.selIcon then
            if selEntry then
                panel.selIcon:SetTexture(selEntry.icon or 134400)
                safeShow(panel.selIcon)
            else
                safeHide(panel.selIcon)
            end
        end
        if panel.selNameFs then
            panel.selNameFs:SetText(tostring(state.batch.name or "Purchasing..."))
            if panel.selNameFs.SetTextColor and pal.text then
                panel.selNameFs:SetTextColor(pal.text[1], pal.text[2], pal.text[3], pal.text[4] or 1)
            end
        end
        if panel.selPackFs then panel.selPackFs:SetText("") end
        buyLabel = "Next"
        buyEnabled = true
        previewText = string.format("Click Next (%d/%d bought)", state.batch.boughtUnits or 0, state.batch.totalTargetUnits or 0)
        previewHex = "hexWarning"
    elseif not selEntry then
        if panel.selIcon then safeHide(panel.selIcon) end
        if panel.selNameFs then
            panel.selNameFs:SetText("No item selected")
            if panel.selNameFs.SetTextColor and pal.textMuted then
                panel.selNameFs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], pal.textMuted[4] or 1)
            end
        end
        if panel.selPackFs then panel.selPackFs:SetText("") end
        previewText = state.merchantOpen and "No matching item selected" or "Open a vendor with items to custom buy"
    else
        if panel.selIcon then
            panel.selIcon:SetTexture(selEntry.icon or 134400)
            safeShow(panel.selIcon)
        end
        if panel.selNameFs then
            panel.selNameFs:SetText(selEntry.name or "")
            local qc = qualityRGB(selEntry.quality, pal)
            if panel.selNameFs.SetTextColor then
                panel.selNameFs:SetTextColor(qc[1], qc[2], qc[3], 1)
            end
        end
        if panel.selPackFs then
            local pInfo = (selEntry.stackCount > 1)
                and string.format("per %d (stack %d)", selEntry.stackCount, selEntry.maxStack)
                or string.format("stack %d", selEntry.maxStack)
            panel.selPackFs:SetText(pInfo)
            if panel.selPackFs.SetTextColor and pal.textMuted then
                panel.selPackFs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1)
            end
        end

        if selEntry.hasExtendedCost then
            previewText = "Special currency items must be bought manually"
            previewHex = "hexWarning"
        elseif selEntry.priceUnknown then
            previewText = "Item price unavailable"
            previewHex = "hexWarning"
        elseif not selEntry.isPurchasable then
            previewText = "Item locked (reputation or level required)"
            previewHex = "hexWarning"
        elseif selEntry.numAvailable == 0 then
            previewText = "Sold out at this vendor"
            previewHex = "hexWarning"
        else
            local rawReq = safeNumber(tonumber(trimOuter(state.customInputText)))
            local plan = VH.ComputeRoundedPurchase(rawReq, selEntry.stackCount, selEntry.maxStack, selEntry.numAvailable, selEntry.price)
            if plan and plan.reason == "too_large" then
                previewText = string.format("Max %d units / %d stacks per batch", VH.MAX_CUSTOM_UNITS, VH.MAX_BATCH_CHUNKS)
                previewHex = "hexWarning"
                buyEnabled = false
            elseif not rawReq or rawReq <= 0 or not plan.valid then
                previewText = (selEntry.stackCount > 1)
                    and string.format("Sold per %d - enter units needed", selEntry.stackCount)
                    or "Enter quantity needed"
                previewHex = "hexMuted"
            else
                local costStr = formatCopperCompact(plan.totalCost)
                local firstChunk = plan.chunks[1] or plan.buyUnits
                local firstPacks = (plan.stackCount > 1) and math.ceil(firstChunk / plan.stackCount) or firstChunk
                local firstCost = firstPacks * (selEntry.price or 0)

                if money ~= nil and firstCost > 0 and money < firstCost then
                    buyLabel = "Buy " .. tostring(plan.buyUnits)
                    buyEnabled = false
                    previewText = string.format("Need %s (not enough gold)", costStr)
                    previewHex = "hexDanger"
                elseif money ~= nil and plan.totalCost > money then
                    buyLabel = "Buy " .. tostring(plan.buyUnits)
                    buyEnabled = (not state.active)
                    previewText = string.format("Partial gold: total %s (%d%s)", costStr, plan.buyUnits,
                        plan.roundedUp and (" <- " .. tostring(plan.requested)) or "")
                    previewHex = "hexWarning"
                else
                    buyLabel = "Buy " .. tostring(plan.buyUnits)
                    buyEnabled = (not state.active)
                    if plan.cappedByStock then
                        previewText = string.format("Capped %dx in stock (%dx%d) - %s",
                            plan.buyUnits, plan.packs, plan.stackCount, costStr)
                        previewHex = "hexWarning"
                    elseif plan.roundedUp then
                        previewText = string.format("%d -> %dx (%dx%d) - %s",
                            plan.requested, plan.buyUnits, plan.packs, plan.stackCount, costStr)
                        previewHex = "hexPositive"
                    elseif plan.stackCount > 1 then
                        previewText = string.format("%dx (%dx%d) - %s",
                            plan.buyUnits, plan.packs, plan.stackCount, costStr)
                        previewHex = "hexPositive"
                    elseif #(plan.chunks) > 1 then
                        previewText = string.format("%dx (%d stacks) - %s",
                            plan.buyUnits, #(plan.chunks), costStr)
                        previewHex = "hexPositive"
                    else
                        previewText = string.format("%dx - %s", plan.buyUnits, costStr)
                        previewHex = "hexPositive"
                    end
                end
            end
        end
    end

    if panel.buyCustomBtn then
        if panel.buyCustomBtn.SetText then panel.buyCustomBtn:SetText(buyLabel) end
        if panel.buyCustomBtn.SetEnabled then panel.buyCustomBtn:SetEnabled(buyEnabled) end
    end
    if panel.previewFs and panel.previewFs.SetText then
        panel.previewFs:SetText(palHex(previewHex, "98989d") .. previewText .. "|r")
    end
end

local function estimatePriceWidth(txt)
    local plain = stripMoneyTags(txt):gsub("|T.-|t", "  ")
    return #plain * 6
end

function VH.RenderCachedUI()
    local panel = VH.panel
    if not panel then return nil end

    if not state.itemsScanned and isMerchantAvailable() then
        VH.ScanMerchantItems()
    end
    local items = state.items or {}
    local catCounts = state.catCounts or { all = 0, reagents = 0, consumable = 0, gear = 0, other = 0 }
    local activeCat = getSavedCategory()
    local pal = getPalette()

    for _, cat in ipairs(VH.ITEM_CATEGORIES) do
        local cb = panel.catButtons and panel.catButtons[cat.key]
        if cb then
            local cnt = (catCounts and catCounts[cat.key]) or 0
            local baseLbl = cat.label
            if cnt >= 10 then
                if cat.key == "reagents" then baseLbl = "Reag"
                elseif cat.key == "consumable" then baseLbl = "Con"
                elseif cat.key == "other" then baseLbl = "Oth" end
            end
            local lbl = (cnt > 0 and cat.key ~= "all") and string.format("%s %d", baseLbl, cnt) or baseLbl
            if cb.SetText then cb:SetText(lbl) end
            if cb.SetActive then cb:SetActive(activeCat == cat.key) end
        end
    end

    local hasSearch = (trimOuter(state.searchText) ~= "")
    local searchFocused = false
    if panel.searchBox and panel.searchBox.HasFocus then
        local okF, f = pcall(panel.searchBox.HasFocus, panel.searchBox)
        if okF and not hasSecret(f) and f == true then searchFocused = true end
    end
    local hidePlaceholder = (state.searchText ~= "") or searchFocused
    if panel.searchPlaceholder then
        if pal and pal.textMuted and panel.searchPlaceholder.SetTextColor then
            panel.searchPlaceholder:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], pal.textMuted[4] or 0.75)
        end
        if hidePlaceholder then safeHide(panel.searchPlaceholder) else safeShow(panel.searchPlaceholder) end
    end
    if panel.searchClearBtn then
        if state.searchText ~= "" then safeShow(panel.searchClearBtn) else safeHide(panel.searchClearBtn) end
    end

    local filtered = {}
    local allSearchMatches = 0
    for _, entry in ipairs(items) do
        if VH.MatchesSearch(entry, state.searchText) then
            allSearchMatches = allSearchMatches + 1
            if activeCat == "all" or entry.category == activeCat then
                filtered[#filtered + 1] = entry
            end
        end
    end

    -- Preserve or select default entry from filtered list
    local selEntry = resolveSelectedEntryFromCache()
    local selInFiltered = false
    if selEntry then
        for _, fe in ipairs(filtered) do
            if fe.key == selEntry.key then
                selInFiltered = true
                break
            end
        end
    end
    if not state.active and #filtered > 0 and (not selEntry or not selInFiltered) then
        selEntry = filtered[1]
        state.selectedKey = selEntry.key
    elseif not state.active and #filtered == 0 then
        selEntry = nil
        state.selectedKey = nil
    elseif #items == 0 then
        selEntry = nil
        state.selectedKey = nil
    end

    local total = #filtered
    local pageSize = VH.ITEM_PAGE_SIZE
    local totalPages = math.max(1, math.ceil(total / pageSize))
    state.totalPages = totalPages
    state.page = math.max(1, math.min(totalPages, tonumber(state.page) or 1))
    local startIdx = (state.page - 1) * pageSize + 1
    local visibleCount = 0
    local hasPager = (totalPages > 1)
    local rowRightInset = hasPager and -14 or -8
    local rowWidth = VH.DOCK_PANEL_WIDTH - (hasPager and 22 or 16)

    for i = 1, pageSize do
        local row = panel.rows and panel.rows[i]
        if row then
            local entry = filtered[startIdx + i - 1]
            row._entry = entry
            if entry then
                visibleCount = visibleCount + 1
                if row._rightInset ~= rowRightInset then
                    row._rightInset = rowRightInset
                    local rowY = -(VH.LIST_TOP_Y + (i - 1) * 28)
                    if row.ClearAllPoints then row:ClearAllPoints() end
                    row:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, rowY)
                    row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", rowRightInset, rowY)
                    if row.SetWidth then row:SetWidth(rowWidth) end
                end
                row:Show()
                if row._bgSurf and row._bgSurf.UpdateTheme then row._bgSurf:UpdateTheme() end
                if row.selBg then
                    if selEntry and selEntry.key == entry.key then
                        safeShow(row.selBg)
                    else
                        safeHide(row.selBg)
                    end
                end
                if row.iconTex then row.iconTex:SetTexture(entry.icon or 134400) end
                if row.nameFs then
                    row.nameFs:SetText(entry.name or "")
                    local qc = qualityRGB(entry.quality, pal)
                    if row.nameFs.SetTextColor then
                        row.nameFs:SetTextColor(qc[1], qc[2], qc[3], 1)
                    end
                end
                if row.priceFs then
                    local pTxt
                    if entry.hasExtendedCost then
                        pTxt = "Curr"
                    elseif entry.priceUnknown then
                        pTxt = "--"
                    else
                        pTxt = formatCopperSimple(entry.price)
                        if entry.stackCount > 1 then
                            pTxt = pTxt .. string.format(" x%d", entry.stackCount)
                        end
                    end
                    if entry.numAvailable and entry.numAvailable > 0 then
                        pTxt = pTxt .. string.format(" [%d]", entry.numAvailable)
                    end
                    row.priceFs:SetText(pTxt)
                    if row.priceFs.SetWidth then
                        local sw = 0
                        if row.priceFs.GetStringWidth then
                            local okW, rawW = pcall(row.priceFs.GetStringWidth, row.priceFs)
                            if okW and not hasSecret(rawW) and safeNumber(rawW) then
                                sw = math.ceil(rawW) + 2
                            end
                        end
                        if sw <= 0 then
                            sw = estimatePriceWidth(pTxt) + 4
                        end
                        row.priceFs:SetWidth(math.min(104, math.max(28, sw)))
                    end
                    if row.priceFs.SetTextColor then
                        local pc = entry.hasExtendedCost and (pal.textMuted or { 0.68, 0.68, 0.70, 1 })
                            or (pal.textSecondary or { 0.9, 0.9, 0.92, 1 })
                        row.priceFs:SetTextColor(pc[1], pc[2], pc[3], 1)
                    end
                end
                if row.stackBtn then
                    if entry.hasExtendedCost then
                        if row.stackBtn.SetText then row.stackBtn:SetText("Curr") end
                        if row.stackBtn.SetEnabled then row.stackBtn:SetEnabled(false) end
                    elseif entry.priceUnknown then
                        if row.stackBtn.SetText then row.stackBtn:SetText("N/A") end
                        if row.stackBtn.SetEnabled then row.stackBtn:SetEnabled(false) end
                    elseif not entry.isPurchasable then
                        if row.stackBtn.SetText then row.stackBtn:SetText("Lock") end
                        if row.stackBtn.SetEnabled then row.stackBtn:SetEnabled(false) end
                    elseif entry.numAvailable == 0 then
                        if row.stackBtn.SetText then row.stackBtn:SetText("Out") end
                        if row.stackBtn.SetEnabled then row.stackBtn:SetEnabled(false) end
                    else
                        local sPlan = VH.ComputeStackPurchase(entry)
                        if row.stackBtn.SetText then
                            row.stackBtn:SetText((sPlan.buyUnits > 1) and ("x" .. tostring(sPlan.buyUnits)) or "Buy 1")
                        end
                        if row.stackBtn.SetEnabled then row.stackBtn:SetEnabled(not state.active) end
                    end
                end
            else
                row:Hide()
            end
        end
    end

    if panel.emptyFs then
        if visibleCount == 0 then
            if hasSearch then
                if activeCat ~= "all" and allSearchMatches > 0 then
                    local catLbl = activeCat
                    for _, cat in ipairs(VH.ITEM_CATEGORIES) do
                        if cat.key == activeCat then
                            catLbl = cat.label
                            break
                        end
                    end
                    panel.emptyFs:SetText(string.format("No match in %s (%d in All)", catLbl, allSearchMatches))
                else
                    panel.emptyFs:SetText("No items matching search")
                end
            else
                panel.emptyFs:SetText((activeCat == "reagents") and "No reagents at this vendor" or "No items in this filter")
            end
            safeShow(panel.emptyFs)
        else
            safeHide(panel.emptyFs)
        end
    end

    if panel.stopBtn and panel.stopBtn.SetEnabled then
        panel.stopBtn:SetEnabled(state.active == true)
    end

    local hiddenOverflow = math.max(0, total - ((state.page - 1) * pageSize + visibleCount))
    local rowsHeight = hasPager and (pageSize * 28) or ((visibleCount > 0) and (visibleCount * 28) or 36)
    local pagerTopY = -(VH.LIST_TOP_Y + rowsHeight + 2)

    if panel._listScrollHost and panel._listScrollHost.SetHeight then
        panel._listScrollHost:SetHeight(math.max(24, rowsHeight - 2))
    end
    if panel.scrollBar and panel.scrollBar.Update then
        panel.scrollBar:Update(state.page - 1, 1, totalPages, pal and pal.mode == "light")
    end

    if panel.prevBtn then
        if hasPager then
            if panel.prevBtn.ClearAllPoints then panel.prevBtn:ClearAllPoints() end
            panel.prevBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, pagerTopY)
            panel.prevBtn:Show()
            if panel.prevBtn.SetEnabled then panel.prevBtn:SetEnabled(state.page > 1) end
        else
            panel.prevBtn:Hide()
        end
    end
    if panel.nextBtn then
        if hasPager then
            if panel.nextBtn.ClearAllPoints then panel.nextBtn:ClearAllPoints() end
            panel.nextBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, pagerTopY)
            panel.nextBtn:Show()
            if panel.nextBtn.SetEnabled then panel.nextBtn:SetEnabled(state.page < totalPages) end
        else
            panel.nextBtn:Hide()
        end
    end
    if panel.pageFs then
        if hasPager then
            if panel.pageFs.ClearAllPoints then panel.pageFs:ClearAllPoints() end
            panel.pageFs:SetPoint("TOP", panel, "TOP", -14, pagerTopY - 4)
            safeShow(panel.pageFs)
            panel.pageFs:SetText(string.format("%d / %d", state.page, totalPages))
        else
            safeHide(panel.pageFs)
        end
    end
    if panel.moreBadge then
        if hasPager and hiddenOverflow > 0 then
            if panel.moreBadge.ClearAllPoints then panel.moreBadge:ClearAllPoints() end
            panel.moreBadge:SetPoint("RIGHT", panel.nextBtn, "LEFT", -6, 0)
            panel.moreBadge:SetText(string.format("+%d more", hiddenOverflow))
            safeShow(panel.moreBadge)
        else
            safeHide(panel.moreBadge)
        end
    end

    VH.RefreshCustomPreview()

    local statusHex = (state.statusKind == "positive" and "hexPositive")
        or (state.statusKind == "warning" and "hexWarning")
        or (state.statusKind == "danger" and "hexDanger")
        or (state.statusKind == "blue" and "hexBlue")
        or "hexMuted"
    local stText = state.statusText
    if not state.active and (not stText or stText == "Ready") then
        local rCnt = (catCounts and catCounts.reagents) or 0
        local allCnt = (catCounts and catCounts.all) or 0
        if allCnt > 0 then
            stText = string.format("%d reagent%s (%d item%s)",
                rCnt, rCnt == 1 and "" or "s", allCnt, allCnt == 1 and "" or "s")
        else
            stText = "Ready"
        end
    end
    if panel.statusFs and panel.statusFs.SetText then
        panel.statusFs:SetText(palHex(statusHex, "98989d") .. tostring(stText or "Ready") .. "|r")
    end

    local listH = VH.LIST_TOP_Y + rowsHeight + (hasPager and 24 or 4)
    local totalH = listH + 68 + 24
    local heightChanged = (panel._lastHeight ~= totalH)
    panel._lastHeight = totalH
    panel:SetHeight(totalH)
    if heightChanged and VH.UpdateDockPosition then
        VH.UpdateDockPosition()
    end
    return filtered, catCounts
end

function VH.RefreshUI()
    local panel = VH.panel
    if not panel then return nil end
    VH.ScanMerchantItems()
    return VH.RenderCachedUI()
end

local VENDOR_OPEN_EVENTS = {
    "MERCHANT_UPDATE",
    "BAG_UPDATE_DELAYED",
    "PLAYER_MONEY",
    "GET_ITEM_INFO_RECEIVED",
    "UI_ERROR_MESSAGE",
    "ADDON_ACTION_BLOCKED",
}

local function setVendorOpenEventsRegistered(enabled)
    local f = VH.frame
    if not f then return end
    if enabled then
        if state._vendorEventsRegistered then return end
        state._vendorEventsRegistered = true
        if type(f.RegisterEvent) == "function" then
            for _, ev in ipairs(VENDOR_OPEN_EVENTS) do
                pcall(f.RegisterEvent, f, ev)
            end
        end
    else
        if not state._vendorEventsRegistered then return end
        state._vendorEventsRegistered = false
        if type(f.UnregisterEvent) == "function" then
            for _, ev in ipairs(VENDOR_OPEN_EVENTS) do
                pcall(f.UnregisterEvent, f, ev)
            end
        end
    end
end

local function setRegenWatch(enabled)
    local f = VH.frame
    if not f then return end
    if enabled then
        if state._regenWatchRegistered then return end
        state._regenWatchRegistered = true
        if type(f.RegisterEvent) == "function" then
            pcall(f.RegisterEvent, f, "PLAYER_REGEN_ENABLED")
        end
    else
        if not state._regenWatchRegistered then return end
        state._regenWatchRegistered = false
        if type(f.UnregisterEvent) == "function" then
            pcall(f.UnregisterEvent, f, "PLAYER_REGEN_ENABLED")
        end
    end
end

function VH.MountOnMerchantFrame()
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        state.pendingMount = true
        setRegenWatch(true)
        return false, "combat"
    end
    state.pendingMount = false
    setRegenWatch(false)
    setVendorOpenEventsRegistered(true)
    local mf = _G.MerchantFrame
    if not mf or hasSecret(mf) or type(_G.CreateFrame) ~= "function" then
        return false, "no_merchant_frame"
    end
    if not VH.panel then
        VH.panel = createVendorPanel(mf)
    end
    if not mf._mmVendorHideHooked and type(mf.HookScript) == "function" then
        mf._mmVendorHideHooked = true
        mf:HookScript("OnHide", function()
            state.merchantOpen = false
            state.pendingMount = false
            setVendorOpenEventsRegistered(false)
            setRegenWatch(false)
            if state.active then
                VH.Stop("merchant_closed")
            end
            if VH.panel then safeHide(VH.panel) end
        end)
    end
    local cbModal = ns.app and ns.app.ui and ns.app.ui.cartBuyerModal
    if cbModal and not hasSecret(cbModal) and not cbModal._mmVendorDockHooked and type(cbModal.HookScript) == "function" then
        cbModal._mmVendorDockHooked = true
        cbModal:HookScript("OnShow", function() VH.UpdateDockPosition() end)
        cbModal:HookScript("OnHide", function() VH.UpdateDockPosition() end)
    end
    VH.UpdateDockPosition()
    VH.RefreshUI()
    safeShow(VH.panel)
    return true, VH.panel
end

local function isVendorActionBlocked(addonArg, funcName)
    if type(funcName) == "string" and funcName:find("BuyMerchantItem", 1, true) ~= nil then
        return true
    end
    if addonArg == ADDON or addonArg == "MerchantMaster" then
        return true
    end
    return funcName == nil and addonArg == nil
end

local VENDOR_UI_ERROR_GLOBALS = {
    "ERR_NOT_ENOUGH_MONEY",
    "ERR_INV_FULL",
    "ERR_ITEM_MAX_COUNT",
    "ERR_VENDOR_SOLD_OUT",
    "ERR_MERCHANT_UNAVAILABLE",
    "ERR_TOO_FAR_TO_INTERACT",
    "ERR_VENDOR_TOO_FAR",
    "ERR_VENDOR_MISSING_TURNINS",
    "ERR_VENDOR_NOT_INTERESTED",
    "ERR_ITEM_UNIQUE_EQUIPABLE",
    "ERR_CANT_CARRY_MORE_OF_THIS",
    "ERR_NOT_ENOUGH_REPUTATION",
}

local VENDOR_UI_ERROR_TYPES = {
    "LE_GAME_ERR_NOT_ENOUGH_MONEY",
    "LE_GAME_ERR_INV_FULL",
    "LE_GAME_ERR_ITEM_MAX_COUNT",
    "LE_GAME_ERR_VENDOR_SOLD_OUT",
    "LE_GAME_ERR_MERCHANT_UNAVAILABLE",
    "LE_GAME_ERR_TOO_FAR_TO_INTERACT",
    "LE_GAME_ERR_VENDOR_TOO_FAR",
    "LE_GAME_ERR_VENDOR_MISSING_TURNINS",
    "LE_GAME_ERR_VENDOR_NOT_INTERESTED",
    "LE_GAME_ERR_CANT_CARRY_MORE_OF_THIS",
    "LE_GAME_ERR_NOT_ENOUGH_REPUTATION",
}

local VENDOR_UI_ERROR_GLOBAL_SET = {}
for _, gName in ipairs(VENDOR_UI_ERROR_GLOBALS) do
    VENDOR_UI_ERROR_GLOBAL_SET[gName] = true
end

local function isVendorUIError(errorType, msg)
    local errNum = (type(errorType) == "number") and errorType or nil
    if errNum ~= nil then
        for _, tName in ipairs(VENDOR_UI_ERROR_TYPES) do
            local tVal = _G[tName]
            if not hasSecret(tVal) and type(tVal) == "number" and errNum == tVal then
                return true
            end
        end
        if type(_G.GetGameMessageInfo) == "function" then
            local okM, gKey = pcall(_G.GetGameMessageInfo, errNum)
            if okM and not hasSecret(gKey) and type(gKey) == "string" and VENDOR_UI_ERROR_GLOBAL_SET[gKey] then
                return true
            end
        end
    end
    if type(msg) ~= "string" or msg == "" then return false end
    for _, gName in ipairs(VENDOR_UI_ERROR_GLOBALS) do
        local gVal = _G[gName]
        if not hasSecret(gVal) and type(gVal) == "string" and gVal ~= "" and msg == gVal then
            return true
        end
    end
    local low = string.lower(msg)
    return low:find("not enough money", 1, true) ~= nil
        or low:find("don't have enough money", 1, true) ~= nil
        or low:find("cannot afford", 1, true) ~= nil
        or low:find("can't afford", 1, true) ~= nil
        or low:find("inventory is full", 1, true) ~= nil
        or low:find("bags are full", 1, true) ~= nil
        or low:find("bag is full", 1, true) ~= nil
        or low:find("can't carry any more", 1, true) ~= nil
        or low:find("cannot carry any more", 1, true) ~= nil
        or low:find("sold out", 1, true) ~= nil
        or low:find("out of stock", 1, true) ~= nil
        or low:find("merchant", 1, true) ~= nil
        or low:find("vendor", 1, true) ~= nil
        or low:find("too far to interact", 1, true) ~= nil
        or low:find("reputation", 1, true) ~= nil
end

local function isPendingOrListedItem(itemID)
    local id = safeNumber(tonumber(itemID))
    if not id or id <= 0 then return false end
    local items = state.items
    if not items or #items == 0 then return false end
    for i = 1, #items do
        local it = items[i]
        if it and (it.itemID == nil or (it.itemID == id and it._infoPending == true)) then
            return true
        end
    end
    return false
end

function VH.OnEvent(_, event, arg1, arg2)
    if hasSecret(event, arg1, arg2) then return end
    local pit = _G.Enum and _G.Enum.PlayerInteractionType
    local merchantType = pit and pit.Merchant or 5

    if event == "MERCHANT_SHOW"
        or (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and tonumber(arg1) == merchantType) then
        setVendorOpenEventsRegistered(true)
        local sig = currentNpcSignature()
        local sameNpc = (sig == state.merchantNpcSig)
        if state.merchantOpen and state.itemsScanned and not state.pendingMount and sameNpc
            and VH.panel and VH.panel.IsShown and VH.panel:IsShown() then
            return
        end
        if sig and state.merchantNpcSig and sig ~= state.merchantNpcSig then
            VH.SetCustomQtyText("", true)
            VH.SetSearchText("", true)
        end
        state.merchantNpcSig = sig
        state.merchantOpen = true
        state.itemsScanned = false
        if not state.active then
            state.statusText = "Ready"
            state.statusKind = "muted"
            state.page = 1
        end
        VH.MountOnMerchantFrame()
    elseif event == "MERCHANT_UPDATE" then
        if state.merchantOpen or isMerchantFrameShown() then
            state.merchantOpen = true
            if VH.panel then VH.RefreshUI() end
        end
    elseif event == "MERCHANT_CLOSED"
        or (event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE"
            and (tonumber(arg1) == merchantType or (arg1 == nil and not isMerchantFrameShown()))) then
        setVendorOpenEventsRegistered(false)
        setRegenWatch(false)
        local panelShown = (VH.panel and VH.panel.IsShown and VH.panel:IsShown()) == true
        if not state.merchantOpen and not state.active and not state.pendingMount and not panelShown
            and (state.customInputText or "") == "" and (state.searchText or "") == "" then
            return
        end
        state.merchantOpen = false
        state.itemsScanned = false
        state.pendingMount = false
        if state.active then
            VH.Stop("merchant_closed")
        end
        VH.SetCustomQtyText("", true)
        VH.SetSearchText("", true)
        if VH.panel then safeHide(VH.panel) end
    elseif event == "PLAYER_MONEY" then
        if state.active and state.waitingStep and state.batch and state.batch.awaitingMoney then
            scheduleSettledNextStep()
        elseif isMerchantAvailable() and VH.panel and VH.panel.IsShown and VH.panel:IsShown() then
            VH.RenderCachedUI()
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        local b = state.batch
        if state.active and state.waitingStep and b and b.awaitingBag then
            scheduleSettledNextStep()
        elseif state.active and not (b and b.awaitingBag) then
            -- Skip redundant UI refresh while an active batch is awaiting money/step settlement
        elseif isMerchantAvailable() and VH.panel and VH.panel.IsShown and VH.panel:IsShown() then
            VH.RenderCachedUI()
        end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if isMerchantAvailable() and VH.panel and VH.panel.IsShown and VH.panel:IsShown()
            and isPendingOrListedItem(arg1) then
            VH.RefreshUI()
        end
    elseif event == "UI_ERROR_MESSAGE" then
        if state.active then
            local errType = (type(arg1) == "number") and arg1 or nil
            local msg = (type(arg2) == "string" and arg2 ~= "") and arg2 or (type(arg1) == "string" and arg1 or "")
            if isVendorUIError(errType, msg) then
                state.statusText = (msg ~= "") and msg or "Purchase stopped by error"
                VH.Stop("ui_error", "danger")
            end
        end
    elseif event == "ADDON_ACTION_BLOCKED" then
        if state.active and isVendorActionBlocked(arg1, arg2) then
            state.stepBlockedThisCall = true
            state.clickStepper = true
            state.waitingStep = false
            state.serial = (state.serial or 0) + 1
            state.statusText = "Click Next to continue"
            state.statusKind = "warning"
            VH.RenderCachedUI()
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if state.pendingMount and isMerchantFrameShown() then
            state.pendingMount = false
            setRegenWatch(false)
            state.merchantOpen = true
            VH.MountOnMerchantFrame()
        else
            state.pendingMount = false
            setRegenWatch(false)
            if not isMerchantFrameShown() then
                state.merchantOpen = false
                setVendorOpenEventsRegistered(false)
            end
        end
    end
end

if not VH.frame and type(_G.CreateFrame) == "function" then
    local f = _G.CreateFrame("Frame")
    VH.frame = f
    f:SetScript("OnEvent", VH.OnEvent)
    for _, ev in ipairs({
        "MERCHANT_SHOW",
        "MERCHANT_CLOSED",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
        "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    }) do
        pcall(f.RegisterEvent, f, ev)
    end
end
