-- Freshness tracks the selected economy's last successful full scan or fresher Local Snapshot.
local ADDON, ns = ...
local Refresh = {}
ns.AHRefresh = Refresh
local darkColors = { red = { 1, 0.259, 0.271 }, orange = { 1, 0.573, 0.188 }, green = { 0.188, 0.820, 0.345 } }
local lightColors = { red = { 0.839, 0.141, 0.161 }, orange = { 0.702, 0.290, 0.000 }, green = { 0.000, 0.478, 0.169 } }
local SCAN_LABEL_WIDTH = 78
local ICON_ONLY_WIDTH = 24
local HOURLY_RELOAD_THRESHOLD = 3900
local DEFAULT_WATCHER_INTERVAL = 60
Refresh.HOURLY_RELOAD_THRESHOLD = HOURLY_RELOAD_THRESHOLD
Refresh._watcherTicker = nil
Refresh._watcherCallback = nil
Refresh._watcherInterval = nil
local trackedControllers = {}

local function isReducedMotion()
    return ns.Theme and type(ns.Theme.AnimationsDisabled) == 'function' and ns.Theme.AnimationsDisabled() == true
end

-- Hover fade helper (routed through shared ns.Theme.Animate; snaps immediately when hidden/reduced motion)
local function setTargetShown(target, shown)
    if not target then return end
    if target.SetShown then
        target:SetShown(shown and true or false)
    elseif shown and target.Show then
        target:Show()
    elseif (not shown) and target.Hide then
        target:Hide()
    end
end
local function stopHoverFade(target)
    if not target then return end
    target._mmHoverFadeActive = nil
    target._mmHoverFadeTo = nil
    target._mmHoverFadeHide = nil
    if ns.Theme and type(ns.Theme.StopAnimation) == 'function' then
        ns.Theme.StopAnimation(target, false)
    end
end
local function fadeHoverTarget(target, toAlpha, dur, hideAtEnd, canAnimate)
    if not target then return end
    local hideFlag = hideAtEnd == true
    if not canAnimate or not target.SetAlpha or not (ns.Theme and type(ns.Theme.Animate) == 'function') then
        stopHoverFade(target)
        if target.SetAlpha then target:SetAlpha(toAlpha) end
        target._mmFadeAlpha = toAlpha
        if toAlpha > 0 then
            setTargetShown(target, true)
        elseif hideFlag and toAlpha <= 0.001 then
            setTargetShown(target, false)
        end
        return
    end
    local cur = target._mmFadeAlpha
    if cur == nil then
        cur = (target.GetAlpha and target:GetAlpha()) or (toAlpha > 0 and 0 or 1)
    end
    if math.abs(cur - toAlpha) < 0.004 then
        stopHoverFade(target)
        target:SetAlpha(toAlpha)
        target._mmFadeAlpha = toAlpha
        if toAlpha > 0 then
            setTargetShown(target, true)
        elseif hideFlag and toAlpha <= 0.001 then
            setTargetShown(target, false)
        end
        return
    end
    target:SetAlpha(cur)
    target._mmFadeAlpha = cur
    if toAlpha > 0 then setTargetShown(target, true) end
    if target._mmHoverFadeActive and target._mmHoverFadeTo ~= nil
        and math.abs(target._mmHoverFadeTo - toAlpha) < 0.004
        and target._mmHoverFadeHide == hideFlag then
        return
    end
    local token = {}
    target._mmHoverFadeActive = token
    target._mmHoverFadeTo = toAlpha
    target._mmHoverFadeHide = hideFlag
    ns.Theme.Animate(target, dur or 0.09, { cur, toAlpha }, function(a)
        if target.SetAlpha then target:SetAlpha(a) end
        target._mmFadeAlpha = a
    end, 'easeOut', function()
        if target._mmHoverFadeActive == token then
            target._mmHoverFadeActive = nil
            target._mmHoverFadeTo = nil
            target._mmHoverFadeHide = nil
        end
        if hideFlag and toAlpha <= 0.001 then
            setTargetShown(target, false)
        end
    end)
end
local function inCombat()
    if type(_G.InCombatLockdown) ~= 'function' then return false end
    local ok, v = pcall(_G.InCombatLockdown)
    return ok and v == true
end
local function isShiftDown()
    if type(_G.IsShiftKeyDown) ~= 'function' then return false end
    local ok, v = pcall(_G.IsShiftKeyDown)
    return ok and v == true
end
local function safe(value)
    return not (issecretvalue and issecretvalue(value))
        and not (type(value) == 'table' and issecrettable and issecrettable(value))
end
local function valid(value)
    return safe(value) and type(value) == 'number' and value == value and value > 0 and value < math.huge
end
local function isAHOpen()
    local ah = _G.AuctionHouseFrame
    if not safe(ah) or type(ah) ~= 'table' or not safe(ah.IsShown) or type(ah.IsShown) ~= 'function' then return false end
    local ok, shown = pcall(ah.IsShown, ah)
    return ok and safe(shown) and shown == true
end
local function rawScannedAt(economy)
    if not safe(economy) or type(economy) ~= 'table' then return nil end
    local primary = economy._scannedAt
    local alt = economy.scannedAt
    local pValid = valid(primary)
    local aValid = valid(alt)
    if pValid and aValid then return math.max(primary, alt) end
    if pValid then return primary end
    if aValid then return alt end
    if safe(primary) and type(primary) == 'number' then return primary end
    if safe(alt) and type(alt) == 'number' then return alt end
end
local function fmtTimestamp(ts)
    if not valid(ts) then return 'unavailable' end
    if type(date) == 'function' then
        local ok, str = pcall(date, '%Y-%m-%d %H:%M:%S', ts)
        if ok and type(str) == 'string' then return str end
    end
    return tostring(ts)
end
local function fmtHourMin(ts)
    if not valid(ts) then return '??:??' end
    if type(date) == 'function' then
        local ok, str = pcall(date, '%H:%M', ts)
        if ok and type(str) == 'string' then return str end
    end
    return tostring(ts)
end
-- A live browse scan or a deep order-book lot scan is running right now.
-- knownActive / knownText: browse-scan state the caller already read (skips the API round trip).
local function scanStatus(knownActive, knownText)
    local api = _G.MerchantMasterAPI
    local isApiScanning, text = false, nil
    if knownActive ~= nil then
        isApiScanning = knownActive == true
        if isApiScanning and type(knownText) == 'string' then text = knownText end
    elseif safe(api) and type(api) == 'table' then
        if type(api.IsScanning) == 'function' then
            local ok, active = pcall(api.IsScanning)
            isApiScanning = ok and safe(active) and active == true
        end
        if isApiScanning and type(api.GetScanStatus) == 'function' then
            local ok, status = pcall(api.GetScanStatus)
            if ok and safe(status) and type(status) == 'string' then text = status end
        end
    end
    local app = ns.app
    local lots = safe(app) and type(app) == 'table' and safe(app.lotScanTotal) and type(app.lotScanTotal) == 'number' and app.lotScanTotal or 0
    if not text and lots > 0 then
        local done = safe(app.lotScanDone) and type(app.lotScanDone) == 'number' and app.lotScanDone or 0
        text = string.format('Deep scanning order-book lots %d/%d', done, lots)
    end
    return (isApiScanning == true) or lots > 0, text, (isApiScanning ~= true) and lots > 0
end
local function activeColors()
    local isLight = ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() == 'light'
    local fallback = isLight and lightColors or darkColors
    local pal = ns.Theme and type(ns.Theme.GetActivePalette) == 'function' and ns.Theme.GetActivePalette() or nil
    if type(pal) == 'table' then
        return {
            red = pal.accentRed or fallback.red,
            orange = pal.accentOrange or fallback.orange,
            green = pal.accentGreen or fallback.green,
        }
    end
    return fallback
end
local function hasSnapshotsActive()
    if safe(ns.HasSnapshots) and type(ns.HasSnapshots) == 'function' then
        local ok, has = pcall(ns.HasSnapshots)
        if ok and safe(has) and has == true then return true end
    end
    return false
end
local function hasSnapshotCapability()
    if hasSnapshotsActive() then return true end
    if safe(ns.HasSnapshotExtension) and type(ns.HasSnapshotExtension) == 'function' then
        local ok, has = pcall(ns.HasSnapshotExtension)
        if ok and safe(has) and has == true then return true end
    end
    if safe(ns.app) and type(ns.app) == 'table' and ns.app.snapshotExtension ~= nil then
        return true
    end
    return false
end
function Refresh.GetFreshness(stamp, now)
    if not valid(stamp) or not valid(now) or stamp > now then
        return { status = 'red', text = valid(stamp) and 'Invalid scan timestamp' or 'Never scanned' }
    end
    local age = now - stamp
    local status = age < 600 and 'green' or (age <= 1800 and 'orange' or 'red')
    return { status = status, age = age, at = stamp,
        text = (status == 'green' and 'Fresh' or (status == 'orange' and 'Aging' or 'Stale')) .. ' (' .. math.floor(age) .. 's ago)' }
end
function Refresh.GetSnapshotFreshness(meta, now, manualAt)
    local stamp = safe(meta) and type(meta) == 'table' and meta.updatedAt or nil
    if not valid(stamp) or not valid(now) or stamp > now then
        return { status = 'red', text = valid(stamp) and 'Invalid snapshot timestamp' or 'No snapshot', isSnapshot = true }
    end
    local age = now - stamp
    local status = age < 4500 and 'green' or (age <= 10800 and 'orange' or 'red')
    local rawSrc = safe(meta.source) and type(meta.source) == 'string' and meta.source or ''
    local tag = rawSrc:lower():find('blizzard', 1, true) and 'Blizz' or 'Snap'
    local mins = math.floor(age / 60)
    return {
        status = status,
        age = age,
        at = stamp,
        isSnapshot = true,
        source = rawSrc,
        manualAt = manualAt,
        text = string.format('%s %dm', tag, mins),
    }
end
function Refresh.GetSnapshotReloadStatus(snapMeta, now, manualScanAt, sessionLoadedAt, lastReloadRec)
    if now == nil and type(time) == 'function' then
        now = time()
    end
    local stamp = safe(snapMeta) and type(snapMeta) == 'table' and snapMeta.updatedAt or nil
    if not valid(stamp) or not valid(now) or stamp > now then
        return {
            staleForReload = false,
            diskStale = false,
            ageMinutes = 0,
            nextExpectedIn = 0,
            reason = valid(stamp) and 'invalid_timestamp' or 'no_snapshot',
        }
    end
    local age = now - stamp
    local ageMinutes = math.floor(age / 60)
    local nextExpectedIn = math.max(0, math.floor(HOURLY_RELOAD_THRESHOLD - age))
    local hasManual = valid(manualScanAt) and manualScanAt <= now
    if hasManual and manualScanAt >= stamp then
        return {
            staleForReload = false,
            diskStale = false,
            ageMinutes = ageMinutes,
            nextExpectedIn = nextExpectedIn,
            reason = 'manual_scan_newer',
        }
    end
    if age >= HOURLY_RELOAD_THRESHOLD then
        local recOk = safe(lastReloadRec) and type(lastReloadRec) == 'table'
        local recSnapAt = recOk and safe(lastReloadRec.snapAt) and tonumber(lastReloadRec.snapAt) or nil
        local recAt = recOk and safe(lastReloadRec.at) and tonumber(lastReloadRec.at) or nil
        local sameSnapAfterReload = valid(recSnapAt) and recSnapAt == stamp
            and valid(recAt) and recAt <= now
            and recAt >= stamp + HOURLY_RELOAD_THRESHOLD
        local rawIntervalField = safe(ns.snapshotSystem) and type(ns.snapshotSystem) == 'table'
            and ns.snapshotSystem.intervalMin or nil
        local rawInterval = safe(rawIntervalField) and tonumber(rawIntervalField) or nil
        local intervalMin = (rawInterval and rawInterval == rawInterval and rawInterval > 0 and rawInterval < math.huge)
            and rawInterval or 15
        local retryInterval = math.max(900, math.floor(intervalMin * 60))
        if sameSnapAfterReload then
            retryInterval = math.max(retryInterval, 1800)
        end
        if valid(sessionLoadedAt) and sessionLoadedAt >= stamp + HOURLY_RELOAD_THRESHOLD then
            local sinceSession = math.max(0, now - sessionLoadedAt)
            if sinceSession < retryInterval then
                return {
                    staleForReload = false,
                    diskStale = true,
                    ageMinutes = ageMinutes,
                    nextExpectedIn = math.max(0, math.floor(retryInterval - sinceSession)),
                    reason = sameSnapAfterReload and 'reload_unchanged' or 'loaded_already_stale',
                }
            end
        end
        return {
            staleForReload = true,
            diskStale = false,
            ageMinutes = ageMinutes,
            nextExpectedIn = 0,
            reason = 'hourly_snapshot_stale',
        }
    end
    return {
        staleForReload = false,
        diskStale = false,
        ageMinutes = ageMinutes,
        nextExpectedIn = nextExpectedIn,
        reason = 'snapshot_fresh',
    }
end
local function isScanBusy()
    if scanStatus() then return true end
    local ms = safe(ns.MarketScan) and type(ns.MarketScan) == 'table' and ns.MarketScan or nil
    if ms then
        if type(ms.GetState) == 'function' then
            local ok, st = pcall(ms.GetState)
            if ok and safe(st) and type(st) == 'table' and st.active == true then return true end
        end
        if type(ms.GetQuickRefreshState) == 'function' then
            local ok, qr = pcall(ms.GetQuickRefreshState, 'cart')
            if ok and safe(qr) and type(qr) == 'table' and qr.active == true then return true end
        end
        if type(ms.HasActiveBagScan) == 'function' then
            local ok, active = pcall(ms.HasActiveBagScan)
            if ok and safe(active) and active == true then return true end
        end
    end
    local ch = safe(ns.AHChannel) and type(ns.AHChannel) == 'table' and ns.AHChannel or nil
    if ch and type(ch.IsBusy) == 'function' then
        local ok, busy = pcall(ch.IsBusy)
        if ok and safe(busy) and busy == true then return true end
    end
    return false
end
local function isSniperBusy()
    local se = safe(ns.SniperEngine) and type(ns.SniperEngine) == 'table' and ns.SniperEngine or nil
    if not se then return false, nil end
    if safe(se.purchase) and se.purchase ~= nil then
        return true, 'a Sniper purchase is in progress'
    end
    if type(se.GetActivePurchase) == 'function' then
        local ok, p = pcall(se.GetActivePurchase)
        if ok and safe(p) and p ~= nil then
            return true, 'a Sniper purchase is in progress'
        end
    end
    if safe(se.pendingCheck) and se.pendingCheck ~= nil then
        return true, 'a Sniper live item check is in progress'
    end
    if safe(se.scan) and type(se.scan) == 'table' and safe(se.scan.active) and se.scan.active == true then
        return true, 'a Sniper scan is in progress'
    end
    if type(se.GetScanProgress) == 'function' then
        local ok, prog = pcall(se.GetScanProgress)
        if ok and safe(prog) and type(prog) == 'table' and safe(prog.active) and prog.active == true then
            return true, 'a Sniper scan is in progress'
        end
    end
    return false, nil
end
local function isOrderFlowBusy()
    local app = safe(ns.app) and type(ns.app) == 'table' and ns.app or nil
    local of = (app and safe(app.orderFlow) and type(app.orderFlow) == 'table' and app.orderFlow)
        or (safe(ns.MarketScan) and type(ns.MarketScan) == 'table' and safe(ns.MarketScan.OrderFlow) and type(ns.MarketScan.OrderFlow) == 'table' and ns.MarketScan.OrderFlow)
        or nil
    if not of then return false, nil end
    if type(of.IsCollectAllActive) == 'function' then
        local ok, active = pcall(of.IsCollectAllActive)
        if ok and safe(active) and active == true then return true, 'mail/bank collect-all is in progress' end
    end
    if type(of.GetState) == 'function' then
        local ok, st = pcall(of.GetState)
        if ok and safe(st) and type(st) == 'table' then
            local stages = safe(st.stages) and type(st.stages) == 'table' and st.stages or nil
            if stages then
                local ah = safe(stages.ah) and type(stages.ah) == 'table' and stages.ah or nil
                if ah and (ah.selfBidInFlight == true or ah.directBuy ~= nil) then
                    return true, 'an Auction House purchase is in progress'
                end
                local vendor = safe(stages.vendor) and type(stages.vendor) == 'table' and stages.vendor or nil
                if vendor and vendor.pendingBuy ~= nil then
                    return true, 'a vendor purchase is in progress'
                end
                local collect = safe(stages.collect) and type(stages.collect) == 'table' and stages.collect or nil
                if collect and (collect.pendingTake ~= nil or collect.collectAll ~= nil) then
                    return true, 'item collection is in progress'
                end
                local craft = safe(stages.craft) and type(stages.craft) == 'table' and stages.craft or nil
                if craft and (craft.pendingCraft ~= nil or craft.activeCast ~= nil or craft.craftingBatch ~= nil) then
                    return true, 'crafting is in progress'
                end
                local sell = safe(stages.sell) and type(stages.sell) == 'table' and stages.sell or nil
                if sell and (sell.pendingPost ~= nil or sell.pendingSearch ~= nil or sell.pendingVendorSell ~= nil) then
                    return true, 'Auction House posting is in progress'
                end
            end
        end
    end
    return false, nil
end
local function printReloadMsg(msg)
    if type(_G.print) == 'function' then
        _G.print('|cffffd200MerchantMaster|r: ' .. tostring(msg))
    end
end
function Refresh.CheckPostReloadNotice(snapMeta, now, sessionLoadedAt, lastReloadRec, reloadStatus)
    if Refresh._unchangedReloadNotified then return false end
    if now == nil and type(time) == 'function' then now = time() end
    if not (safe(lastReloadRec) and type(lastReloadRec) == 'table') then return false end
    if not (valid(lastReloadRec.at) and valid(lastReloadRec.snapAt) and valid(now)) then return false end
    if not (safe(snapMeta) and type(snapMeta) == 'table' and valid(snapMeta.updatedAt)) then return false end
    if snapMeta.updatedAt ~= lastReloadRec.snapAt then return false end
    if valid(sessionLoadedAt) and sessionLoadedAt < lastReloadRec.at then return false end
    local elapsed = now - lastReloadRec.at
    if elapsed < 0 or elapsed > 60 then return false end
    Refresh._unchangedReloadNotified = true
    local ageMin = (safe(reloadStatus) and type(reloadStatus) == 'table'
        and safe(reloadStatus.ageMinutes) and tonumber(reloadStatus.ageMinutes))
        or math.floor(math.max(0, now - snapMeta.updatedAt) / 60)
    printReloadMsg(string.format(
        'Reload complete, but SnapshotData.lua on disk is still %dm old (%s). Check that the MerchantMaster Sync App is running.',
        ageMin,
        fmtHourMin(snapMeta.updatedAt)
    ))
    return true
end
function ns.TrySafeReload()
    if inCombat() then
        local reason = 'Cannot reload UI while in combat. Wait until combat ends, then Shift-click or run /mm reload.'
        printReloadMsg(reason)
        return false, 'combat', reason
    end
    if isScanBusy() then
        local reason = 'Reload deferred: an Auction House scan is currently running. Wait for it to finish or stop it first.'
        printReloadMsg(reason)
        return false, 'scanning', reason
    end
    local ofBusy, ofDetail = isOrderFlowBusy()
    if ofBusy then
        local reason = 'Reload deferred: ' .. (ofDetail or 'OrderFlow is busy') .. '. Finish that step first.'
        printReloadMsg(reason)
        return false, 'orderflow', reason
    end
    local sniperBusy, sniperDetail = isSniperBusy()
    if sniperBusy then
        local reason = 'Reload deferred: ' .. (sniperDetail or 'Sniper is busy') .. '. Finish or stop it first.'
        printReloadMsg(reason)
        return false, 'sniper', reason
    end
    if safe(ns.MailHelper) and type(ns.MailHelper) == 'table' and type(ns.MailHelper.IsActive) == 'function' then
        local ok, active = pcall(ns.MailHelper.IsActive)
        if ok and safe(active) and active == true then
            local reason = 'Reload deferred: Mail Helper is actively sending or collecting mail.'
            printReloadMsg(reason)
            return false, 'mail', reason
        end
    end
    if type(_G.ReloadUI) == 'function' then
        if safe(MerchantMasterDB) and type(MerchantMasterDB) == 'table' then
            local now = type(time) == 'function' and time() or nil
            local info = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo()
            local key = safe(info) and type(info) == 'table' and safe(info.effectiveKey)
                and type(info.effectiveKey) == 'string' and info.effectiveKey or nil
            local curSnapAt = nil
            if key and key ~= '' and safe(ns.Pricing) and type(ns.Pricing) == 'table'
                and safe(ns.Pricing.GetSnapshotMeta) and type(ns.Pricing.GetSnapshotMeta) == 'function' then
                local okM, meta = pcall(ns.Pricing.GetSnapshotMeta, key)
                if okM and safe(meta) and type(meta) == 'table' and valid(meta.updatedAt) then
                    curSnapAt = meta.updatedAt
                end
            end
            if valid(now) then
                MerchantMasterDB._lastSnapshotReload = {
                    at = now,
                    econ = key,
                    snapAt = curSnapAt,
                }
            end
        end
        _G.ReloadUI()
        return true, 'reloading', nil
    end
    local reason = 'ReloadUI is unavailable in this environment.'
    printReloadMsg(reason)
    return false, 'unavailable', reason
end
local function cancelWatcherHandle()
    local t = Refresh._watcherTicker
    Refresh._watcherTicker = nil
    if safe(ns.app) and type(ns.app) == 'table' and ns.app._snapshotWatcherTicker == t then
        ns.app._snapshotWatcherTicker = nil
    end
    if t and type(t.Cancel) == 'function' then
        pcall(t.Cancel, t)
    end
end
local function anyTrackedPanelVisible()
    for _, ctrl in ipairs(trackedControllers) do
        if ctrl and ctrl._panelVisible == true then
            return true
        end
    end
    return false
end
local function pauseWatcher()
    cancelWatcherHandle()
end
local function resumeWatcher()
    if Refresh._watcherTicker or type(Refresh._watcherCallback) ~= 'function' then return end
    local handle = Refresh.EnsureWatcher(Refresh._watcherCallback, Refresh._watcherInterval)
    if handle and safe(ns.app) and type(ns.app) == 'table' then
        ns.app._snapshotWatcherTicker = handle
    end
end
function Refresh.StopWatcher()
    Refresh._watcherCallback = nil
    Refresh._watcherInterval = nil
    cancelWatcherHandle()
end
function Refresh.EnsureWatcher(onTick, intervalSec)
    if type(onTick) == 'function' then
        local sec = tonumber(intervalSec) or DEFAULT_WATCHER_INTERVAL
        if sec ~= sec or sec <= 0 or sec == math.huge then sec = DEFAULT_WATCHER_INTERVAL end
        Refresh._watcherCallback = onTick
        Refresh._watcherInterval = sec
    end
    if Refresh._watcherTicker then
        return Refresh._watcherTicker, false
    end
    local cb = (type(onTick) == 'function') and onTick or Refresh._watcherCallback
    if not cb then return nil, false end
    local sec = tonumber(intervalSec) or Refresh._watcherInterval or DEFAULT_WATCHER_INTERVAL
    if sec ~= sec or sec <= 0 or sec == math.huge then sec = DEFAULT_WATCHER_INTERVAL end
    local timerApi = _G.C_Timer
    if safe(timerApi) and type(timerApi) == 'table' and type(timerApi.NewTicker) == 'function' then
        local handle = timerApi.NewTicker(sec, cb)
        Refresh._watcherTicker = handle or { Cancel = function() Refresh._watcherTicker = nil end }
        return Refresh._watcherTicker, true
    elseif safe(timerApi) and type(timerApi) == 'table' and type(timerApi.NewTimer) == 'function' then
        local handle = { _cancelled = false }
        local function arm()
            if handle._cancelled then return end
            handle._timer = timerApi.NewTimer(sec, function()
                if handle._cancelled then return end
                pcall(cb)
                arm()
            end)
        end
        function handle:Cancel()
            self._cancelled = true
            if self._timer and type(self._timer.Cancel) == 'function' then
                pcall(self._timer.Cancel, self._timer)
            end
            self._timer = nil
            if Refresh._watcherTicker == self then
                Refresh._watcherTicker = nil
            end
        end
        Refresh._watcherTicker = handle
        arm()
        return handle, true
    end
    return nil, false
end
function Refresh.Create(panel, anchor)
    local c = {}
    local button = ns.Theme.CreatePlateButton(panel, 'AH', 24, 24, { variant = 'ghost', pill = true, fontSize = 11, weight = 'semibold' })
    c.button = button
    button:SetSize(24, 24)
    if anchor then button:SetPoint('RIGHT', anchor, 'LEFT', -6, 0) end
    button.accessibilityLabel = 'Refresh AH'
    if panel.GetFrameLevel and button.SetFrameLevel then button:SetFrameLevel(panel:GetFrameLevel() + 25) end

    local addonRoot = 'Interface\\AddOns\\' .. tostring(ADDON or 'MerchantMaster')
    local iconPath = (ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.icon_refresh)
        or (addonRoot .. '\\Assets\\apple\\icon_refresh')
    local closeIconPath = (ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.icon_close)
        or (addonRoot .. '\\Assets\\apple\\icon_close')
    local pillPath = (ns.Theme and ns.Theme.ASSETS and ns.Theme.ASSETS.circle_fill)
        or (addonRoot .. '\\Assets\\apple\\circle_fill')

    local icon = button:CreateTexture(nil, 'OVERLAY')
    icon:SetSize(15, 15); icon:SetPoint('CENTER')
    if icon.SetTexture then icon:SetTexture(iconPath) end
    c.icon = icon
    button:SetText('')
    local function liftTooltip()
        if ns.Theme and type(ns.Theme.LiftTooltip) == 'function' then
            pcall(ns.Theme.LiftTooltip, GameTooltip)
        end
    end
    local function tooltip()
        if not GameTooltip then return end
        GameTooltip:SetOwner(button, 'ANCHOR_TOP')
        if c.ahNotOpen and not c.scanning then
            local red = activeColors().red
            GameTooltip:AddLine('AH not open', red[1], red[2], red[3])
            GameTooltip:AddLine('Open the Auction House at an Auctioneer, then click to scan.', 0.75, 0.76, 0.80, true)
            liftTooltip()
            GameTooltip:Show()
            return
        end
        GameTooltip:AddLine('Refresh AH', 1, 1, 1)
        local state = c.state or { text = 'Never scanned' }
        if c.scanning then
            GameTooltip:AddLine(c.scanText or 'Scanning the Auction House...', 0.35, 0.78, 0.98)
        else
            GameTooltip:AddLine(state.text or 'Never scanned', 0.90, 0.90, 0.94)
        end
        local stamp = state.at
        local suppressed = safe(ns.IsLocalSnapshotSuppressed) and type(ns.IsLocalSnapshotSuppressed) == 'function' and ns.IsLocalSnapshotSuppressed()
        local showSnapInfo = hasSnapshotCapability() and not suppressed
        if state.isTSM then
            GameTooltip:AddLine('Last TSM update: ' .. fmtTimestamp(stamp), 0.75, 0.76, 0.80)
            if state.manualAt then
                GameTooltip:AddLine('Last full scan: ' .. fmtTimestamp(state.manualAt), 0.75, 0.76, 0.80)
            end
            if showSnapInfo and state.snapAt then
                GameTooltip:AddLine('Last snapshot: ' .. fmtTimestamp(state.snapAt), 0.75, 0.76, 0.80)
            end
        elseif showSnapInfo and state.isSnapshot then
            GameTooltip:AddLine('Last snapshot: ' .. fmtTimestamp(stamp), 0.75, 0.76, 0.80)
            if state.manualAt then
                GameTooltip:AddLine('Last full scan: ' .. fmtTimestamp(state.manualAt), 0.75, 0.76, 0.80)
            end
        else
            GameTooltip:AddLine('Last full scan: ' .. fmtTimestamp(stamp), 0.75, 0.76, 0.80)
            if showSnapInfo and state.snapAt then
                GameTooltip:AddLine('Last snapshot: ' .. fmtTimestamp(state.snapAt), 0.75, 0.76, 0.80)
            end
        end
        if state.diskStale and not state.staleForReload and not c.scanning then
            local orange = activeColors().orange
            local ageStr = tostring(state.snapAgeMin or '65+')
            GameTooltip:AddLine(string.format('Snap %sm (stale on disk)', ageStr), orange[1], orange[2], orange[3])
            GameTooltip:AddLine(string.format('Snapshot on disk is %sm old (no newer file was present at login/reload). Run the MerchantMaster Sync App to fetch a newer snapshot, or Shift-click to reload UI.', ageStr), 0.96, 0.80, 0.42, true)
        end
        if c.scanning then
            GameTooltip:AddLine('Click to stop AH scan', 0.75, 0.76, 0.80, true)
        elseif state.staleForReload then
            GameTooltip:AddLine(string.format('Fresh snapshot ready (%sm old)', tostring(state.snapAgeMin or '65+')), 0.35, 0.76, 1.0)
            if isAHOpen() then
                GameTooltip:AddLine('Click this icon to scan live AH, or Shift-click / run /mm reload (out of combat) to load fresh data.', 0.82, 0.92, 1.0, true)
            else
                GameTooltip:AddLine('Left-click to reload UI and load fresh data (out of combat), or run /mm reload.', 0.82, 0.92, 1.0, true)
            end
        else
            GameTooltip:AddLine('Click to refresh. The Auction House must be open.', 0.75, 0.76, 0.80, true)
        end
        liftTooltip()
        GameTooltip:Show()
    end
    local function hideOwnedTooltip()
        local tip = GameTooltip
        local tipType = type(tip)
        if not safe(tip) or (tipType ~= 'table' and tipType ~= 'userdata')
            or not safe(tip.GetOwner) or type(tip.GetOwner) ~= 'function' then return end
        local ok, owner = pcall(tip.GetOwner, tip)
        if ok and safe(owner) and owner == button and safe(tip.Hide) and type(tip.Hide) == 'function' then
            pcall(tip.Hide, tip)
        end
    end
    local function applyContentLayout(showLabel, pressed)
        local dy = (pressed and not inCombat()) and -1 or 0
        if showLabel then
            if icon.ClearAllPoints then icon:ClearAllPoints() end
            if icon.SetPoint then icon:SetPoint('LEFT', button, 'LEFT', 7, dy) end
            if button.fs and button.fs.ClearAllPoints and button.fs.SetPoint then
                button.fs:ClearAllPoints()
                button.fs:SetPoint('LEFT', icon, 'RIGHT', 4, 0)
                button.fs:SetPoint('RIGHT', button, 'RIGHT', -4, 0)
                if button.fs.SetJustifyH then button.fs:SetJustifyH('LEFT') end
                if button.fs.SetWordWrap then button.fs:SetWordWrap(false) end
            end
        else
            if icon.ClearAllPoints then icon:ClearAllPoints() end
            if icon.SetPoint then icon:SetPoint('CENTER', button, 'CENTER', 0, dy) end
            if button.fs and button.fs.ClearAllPoints and button.fs.SetPoint then
                button.fs:ClearAllPoints()
                button.fs:SetPoint('CENTER', button, 'CENTER', 0, dy)
            end
        end
    end

    local function isDockedInStatusCapsule(capsule)
        if not capsule then return false end
        if button.GetParent and button:GetParent() == capsule then return true end
        if button.GetNumPoints and button.GetPoint then
            local n = button:GetNumPoints() or 0
            for idx = 1, n do
                local _, rel = button:GetPoint(idx)
                if rel == capsule then return true end
            end
        end
        return false
    end

    local function measureLabelWidth(fs)
        if not fs then return 0 end
        local txt = (fs.GetText and fs:GetText()) or ''
        local mw = (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth())
            or (fs.GetStringWidth and fs:GetStringWidth())
            or 0
        if mw < 16 and type(txt) == 'string' and #txt > 0 then
            local plain = txt:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', ''):gsub('|T.-|t', '')
            mw = 7.2 * #plain
        end
        return mw
    end

    local function syncStatusCapsuleLayout(btnW)
        if c._syncingCapsule then return end
        if inCombat() then
            c._capsuleLayoutDirty = true
            return
        end
        c._capsuleLayoutDirty = false
        local app = safe(ns.app) and type(ns.app) == 'table' and ns.app or nil
        local ui = app and safe(app.ui) and type(app.ui) == 'table' and app.ui or nil
        if not (ui and ui.statusCapsule and ui.statusSyncFs and ui.statusVDiv) then return end
        local capsule = ui.statusCapsule
        if not isDockedInStatusCapsule(capsule) then return end
        local syncFs = ui.statusSyncFs
        local vdiv = ui.statusVDiv

        c._syncingCapsule = true
        local compactEcon = (capsule._compactEcon == true)
        local leftAnchor = (compactEcon and ui.statusDot) or vdiv
        local leftGap = (compactEcon and ui.statusDot) and 7 or 8
        -- Detach RIGHT before measuring syncFs width so dual-anchor clamping never under-measures
        if type(capsule._detachSyncRight) == 'function' then
            pcall(capsule._detachSyncRight)
        elseif syncFs.ClearAllPoints and syncFs.SetPoint then
            syncFs:ClearAllPoints()
            syncFs:SetPoint('LEFT', leftAnchor, 'RIGHT', leftGap, 0)
        end
        local econW = compactEcon and 0 or measureLabelWidth(ui.statusEconFs)
        local syncW = measureLabelWidth(syncFs)
        -- Anchor statusSyncFs cleanly with 8px clearance left of ahRefresh.button (anchored RIGHT -5)
        local w = tonumber(btnW) or ICON_ONLY_WIDTH
        local rightOff = -(w + 13)
        if type(capsule._attachSyncRight) == 'function' then
            pcall(capsule._attachSyncRight, w)
        elseif syncFs.SetPoint then
            syncFs:SetPoint('RIGHT', capsule, 'RIGHT', rightOff, 0)
        end
        syncFs._rightClearance = -rightOff
        syncFs._rightAnchorBtn = button
        syncFs._rightGap = -8

        -- Ensure capsule width accommodates the active button width (24px icon or 78px Scan AH)
        if type(ui._updateStatusCapsuleWidth) ~= 'function' then
            local leadW = 12 + 6 + 7
            local midW = compactEcon and 0 or (8 + 1 + 8)
            local tailW = 8 + w + 5
            local neededW = math.max(176, math.ceil(leadW + econW + midW + syncW + tailW) + 8)
            local maxW = 460
            if neededW > maxW then neededW = maxW end
            local curW = (capsule.GetWidth and capsule:GetWidth()) or 0
            if w > ICON_ONLY_WIDTH then
                if curW < neededW and capsule.SetWidth then
                    capsule:SetWidth(neededW)
                end
                c._expandedCapsule = true
            elseif c._expandedCapsule then
                if capsule.SetWidth then
                    capsule:SetWidth(neededW)
                end
                c._expandedCapsule = false
            end
        elseif c._lastCapsuleBtnW ~= w then
            c._lastCapsuleBtnW = w
            pcall(ui._updateStatusCapsuleWidth)
        end

        -- Hook app.updateScanChrome once so capsule width & syncFs anchor stay aligned after scan chrome updates
        if not c._scanChromeHooked and type(app.updateScanChrome) == 'function' and type(_G.hooksecurefunc) == 'function' then
            c._scanChromeHooked = true
            _G.hooksecurefunc(app, 'updateScanChrome', function()
                syncStatusCapsuleLayout(c._btnWidth or ICON_ONLY_WIDTH)
            end)
        end
        c._syncingCapsule = false
    end

    function c:Update(scanActive, scanText)
        local info = ns.CurrentEconomyInfo and ns.CurrentEconomyInfo()
        local key = safe(info) and type(info) == 'table' and info.effectiveKey
        local prices = safe(MerchantMasterDB) and type(MerchantMasterDB) == 'table' and MerchantMasterDB.ahPrices
        local economy = safe(key) and type(key) == 'string' and safe(prices) and type(prices) == 'table' and prices[key]
        local scanning, lotScanOnly
        scanning, scanText, lotScanOnly = scanStatus(scanActive, scanText)
        local stamp = rawScannedAt(economy)
        local now = time and time()
        local curStamp = valid(stamp) and valid(now) and stamp <= now and stamp or nil
        self._manualStamp = curStamp
        local wasAhNotOpen = self.ahNotOpen == true
        if scanning or isAHOpen() or curStamp ~= self._ahNotOpenStamp then self.ahNotOpen = false end
        local suppressed = safe(ns.IsLocalSnapshotSuppressed) and type(ns.IsLocalSnapshotSuppressed) == 'function' and ns.IsLocalSnapshotSuppressed()
        local snapCapable = (not suppressed) and hasSnapshotCapability()
        local snapActive = (not suppressed) and hasSnapshotsActive()
        local snapMeta = nil
        if snapCapable and safe(key) and type(key) == 'string' and key ~= ''
            and safe(ns.Pricing) and type(ns.Pricing) == 'table'
            and safe(ns.Pricing.GetSnapshotMeta) and type(ns.Pricing.GetSnapshotMeta) == 'function' then
            local ok, meta = pcall(ns.Pricing.GetSnapshotMeta, key)
            if ok and safe(meta) and type(meta) == 'table' then
                local upd = meta.updatedAt
                if valid(upd) and valid(now) and upd <= now then
                    snapMeta = meta
                end
            end
        end
        local tsmAvail = safe(info) and type(info) == 'table' and info.isActive
            and safe(ns.IsTSMAvailable) and type(ns.IsTSMAvailable) == 'function' and ns.IsTSMAvailable()
        local tsmAt = nil
        if tsmAvail then
            local rawTsm = (safe(ns.GetTSMRealUpdateTime) and type(ns.GetTSMRealUpdateTime) == 'function' and ns.GetTSMRealUpdateTime())
                or ns._tsmLastSeenAt
            if valid(rawTsm) and valid(now) and rawTsm <= now then
                tsmAt = rawTsm
            end
        end
        local snapAtVal = (snapMeta and valid(snapMeta.updatedAt)) and snapMeta.updatedAt or nil
        if tsmAt and tsmAt > (curStamp or 0) and tsmAt > (snapAtVal or 0) then
            local age = now - tsmAt
            local status = age < 4500 and 'green' or (age <= 10800 and 'orange' or 'red')
            self.state = {
                status = status,
                age = age,
                at = tsmAt,
                isTSM = true,
                manualAt = curStamp,
                snapAt = snapAtVal,
                text = string.format('TSM %dm', math.floor(age / 60)),
            }
        elseif snapCapable and snapMeta and (not curStamp or snapMeta.updatedAt > curStamp) then
            self.state = Refresh.GetSnapshotFreshness(snapMeta, now, curStamp)
        else
            self.state = Refresh.GetFreshness(curStamp, now)
            if snapCapable and snapMeta and valid(snapMeta.updatedAt) then
                self.state.snapAt = snapMeta.updatedAt
            end
        end
        local safeKey = (safe(key) and type(key) == 'string' and key ~= '') and key or nil
        local snapLoadedAt = (safe(ns.GetSnapshotLoadedAt) and type(ns.GetSnapshotLoadedAt) == 'function'
            and ns.GetSnapshotLoadedAt(safeKey))
            or ns._snapshotLoadedAt
        local sessionLoadedAt = (valid(snapLoadedAt) and snapLoadedAt)
            or (valid(ns._sessionLoadedAt) and ns._sessionLoadedAt)
            or nil
        local rawLastReload = safe(MerchantMasterDB) and type(MerchantMasterDB) == 'table' and MerchantMasterDB._lastSnapshotReload or nil
        local rawRecEcon = safe(rawLastReload) and type(rawLastReload) == 'table' and rawLastReload.econ or nil
        local econMatches = safe(rawRecEcon) and (rawRecEcon == nil or safeKey == nil or (type(rawRecEcon) == 'string' and rawRecEcon == safeKey))
        local lastReloadRec = (safe(rawLastReload) and type(rawLastReload) == 'table' and econMatches) and rawLastReload or nil
        local recSnapAt = lastReloadRec and safe(lastReloadRec.snapAt) and lastReloadRec.snapAt or nil
        if lastReloadRec and snapMeta and valid(snapMeta.updatedAt) and valid(recSnapAt)
            and snapMeta.updatedAt ~= recSnapAt then
            MerchantMasterDB._lastSnapshotReload = nil
            lastReloadRec = nil
        end
        local reloadStatus = snapCapable and Refresh.GetSnapshotReloadStatus(snapMeta, now, curStamp, sessionLoadedAt, lastReloadRec) or nil
        local isStaleForReload = (not (self.state and self.state.isTSM))
            and (reloadStatus and reloadStatus.staleForReload == true) or false
        local isDiskStale = (not (self.state and self.state.isTSM))
            and (reloadStatus and reloadStatus.diskStale == true) or false
        local snapAgeMin = (snapMeta and reloadStatus and reloadStatus.ageMinutes) or nil
        local reloadCue = nil
        if isStaleForReload and not scanning then
            reloadCue = 'Fresh snapshot ready \194\183 Click to refresh'
        end
        self.state.staleForReload = isStaleForReload
        self.state.diskStale = isDiskStale
        self.state.reloadReason = reloadStatus and reloadStatus.reason or nil
        self.state.snapAgeMin = snapAgeMin
        self.state.reloadCue = reloadCue
        self.staleForReload = isStaleForReload
        self.diskStale = isDiskStale
        self.reloadCue = reloadCue
        if snapCapable and reloadStatus and reloadStatus.reason == 'reload_unchanged' then
            Refresh.CheckPostReloadNotice(snapMeta, now, sessionLoadedAt, lastReloadRec, reloadStatus)
        end
        local showScanLabel = (curStamp == nil)
            and (not snapActive)
            and (not (self.state and self.state.isSnapshot))
            and (not (self.state and self.state.isTSM))
            and (not scanning)
            and (not self.ahNotOpen)
        local btnW = showScanLabel and SCAN_LABEL_WIDTH or ICON_ONLY_WIDTH
        self._showScanLabel = showScanLabel
        self._showReloadLabel = false
        local isLight = ns.Theme and ns.Theme.GetMode and ns.Theme.GetMode() == 'light'
        local pal = (ns.Theme and ns.Theme.GetActivePalette and ns.Theme.GetActivePalette()) or (ns.Theme and ns.Theme.PALETTES and ns.Theme.PALETTES[isLight and 'light' or 'dark'])
        local statusColor = activeColors()[self.state.status]
        local scanBlue = (pal and pal.accentBlue) or (isLight and { 0, 0.533, 1 } or { 0, 0.569, 1 })
        self.scanning, self.scanText, self.lotScanOnly = scanning, scanText, lotScanOnly
        local useCloseIcon = (self.ahNotOpen and not scanning) and true or false
        local visSig = table.concat({
            showScanLabel and '1' or '0',
            isStaleForReload and '1' or '0',
            self._pressed and '1' or '0',
            tostring(btnW),
            useCloseIcon and '1' or '0',
            scanning and '1' or '0',
            tostring(self.state and self.state.status or ''),
            isLight and '1' or '0',
            tostring(pal and pal.skin or ''),
        }, '|')
        if self._lastVisSig ~= visSig then
            self._lastVisSig = visSig
            if self._btnWidth ~= btnW then
                self._btnWidth = btnW
                if button.SetSize then button:SetSize(btnW, 24) end
            end
            if showScanLabel then
                if button.SetText then button:SetText('Scan AH') end
                button.accessibilityLabel = 'Scan AH'
            else
                if button.SetText then button:SetText('') end
                button.accessibilityLabel = isStaleForReload and 'Refresh snapshot (Reload UI)' or 'Refresh AH'
            end
            applyContentLayout(showScanLabel, self._pressed == true)
            syncStatusCapsuleLayout(btnW)
            local neutral = (pal and (pal.textGlass or pal.text)) or (isLight and { 0.102, 0.102, 0.102 } or { 0.929, 0.929, 0.929 })
            local iconColor = useCloseIcon and activeColors().red
                or ((scanning or isStaleForReload) and scanBlue
                    or ((self.state.status == 'red') and statusColor or neutral))
            if useCloseIcon then
                if icon.SetTexture then icon:SetTexture(closeIconPath) end
                if icon.SetSize then icon:SetSize(14, 14) end
            else
                if icon.SetTexture then icon:SetTexture(iconPath) end
                if icon.SetSize then icon:SetSize(15, 15) end
            end
            if icon.SetVertexColor then icon:SetVertexColor(iconColor[1], iconColor[2], iconColor[3], 1) end
            if button.fs and button.fs.SetTextColor then
                button.fs:SetTextColor(iconColor[1], iconColor[2], iconColor[3], 1)
            end
        elseif self._capsuleLayoutDirty and not inCombat() then
            syncStatusCapsuleLayout(btnW)
        end
        local reducedMotion = isReducedMotion()
        if (not scanning or reducedMotion) and (self._spinAngle or 0) ~= 0 then
            self._spinAngle = 0
            if icon.SetRotation then icon:SetRotation(0) end
        end
        if button._mmFreshnessPlate == nil and button._mmFreshnessFill == nil then
            if ns.Theme and type(ns.Theme.NineApple) == 'function' then
                local okPlate, plate = pcall(ns.Theme.NineApple, button, 'pill', { 0, 0, 0, 0 }, false, { noSpecular = true, cornerSize = 12, noRegister = true })
                if okPlate and plate then
                    button._mmFreshnessPlate = plate
                    button._mmFreshnessFill = plate
                    if plate.GetAlpha == nil then
                        function plate:GetAlpha() return self._mmFadeAlpha or 0 end
                    end
                    if plate.SetAlpha then plate:SetAlpha(0) end
                    plate._mmFadeAlpha = 0
                    setTargetShown(plate, false)
                end
            end
            if button._mmFreshnessFill == nil then
                button._mmFreshnessFill = button:CreateTexture(nil, 'BACKGROUND')
                button._mmFreshnessFill:SetAllPoints()
                if button._mmFreshnessFill.SetTexture then
                    button._mmFreshnessFill:SetTexture(pillPath)
                end
                if button._mmFreshnessFill.SetAlpha then button._mmFreshnessFill:SetAlpha(0) end
                button._mmFreshnessFill._mmFadeAlpha = 0
                setTargetShown(button._mmFreshnessFill, false)
            end
        end
        local fillTarget = button._mmFreshnessPlate or button._mmFreshnessFill
        local canAnimate = (not reducedMotion)
            and (self._panelVisible == true)
            and (not button.IsShown or button:IsShown())
        if self.hovered or scanning then
            local hCol = (self.ahNotOpen and not scanning) and activeColors().red
                or ((scanning or isStaleForReload) and scanBlue
                    or ((self.state.status == 'red') and statusColor or (isLight and { 0, 0, 0 } or { 1, 1, 1 })))
            local hAlpha = (self.ahNotOpen and not scanning) and 0.14
                or (scanning and 0.16
                    or ((self.state.status == 'red' or isStaleForReload) and 0.14 or (isLight and 0.08 or 0.10)))
            if button._mmFreshnessPlate and button._mmFreshnessPlate.SetFill then
                local plate = button._mmFreshnessPlate
                local plateAlpha = plate.SetAlpha and 1 or hAlpha
                if plate._mmFillR ~= hCol[1] or plate._mmFillG ~= hCol[2] or plate._mmFillB ~= hCol[3] or plate._mmFillA ~= plateAlpha then
                    plate:SetFill(hCol[1], hCol[2], hCol[3], plateAlpha)
                    plate._mmFillR, plate._mmFillG, plate._mmFillB, plate._mmFillA = hCol[1], hCol[2], hCol[3], plateAlpha
                end
                fadeHoverTarget(plate, hAlpha, 0.09, false, canAnimate)
            elseif fillTarget then
                local fillAlpha = fillTarget.SetAlpha and 1 or hAlpha
                if fillTarget._mmFillR ~= hCol[1] or fillTarget._mmFillG ~= hCol[2] or fillTarget._mmFillB ~= hCol[3] or fillTarget._mmFillA ~= fillAlpha then
                    if fillTarget.SetTexture and fillTarget.SetVertexColor then
                        fillTarget:SetVertexColor(hCol[1], hCol[2], hCol[3], fillAlpha)
                    elseif fillTarget.SetColorTexture then
                        fillTarget:SetColorTexture(hCol[1], hCol[2], hCol[3], fillAlpha)
                    end
                    fillTarget._mmFillR, fillTarget._mmFillG, fillTarget._mmFillB, fillTarget._mmFillA = hCol[1], hCol[2], hCol[3], fillAlpha
                end
                fadeHoverTarget(fillTarget, hAlpha, 0.09, false, canAnimate)
            end
        elseif fillTarget then
            if fillTarget.SetAlpha then
                fadeHoverTarget(fillTarget, 0, 0.095, true, canAnimate)
            else
                stopHoverFade(fillTarget)
                fillTarget._mmFadeAlpha = 0
                setTargetShown(fillTarget, false)
                if fillTarget.SetVertexColor then
                    fillTarget:SetVertexColor(0, 0, 0, 0)
                    fillTarget._mmFillR, fillTarget._mmFillG, fillTarget._mmFillB, fillTarget._mmFillA = 0, 0, 0, 0
                end
            end
        end
        button.scanning = scanning
        button.ahNotOpen = self.ahNotOpen == true
        c.iconPath = self.ahNotOpen and closeIconPath or iconPath
        if c._syncOnUpdate then c._syncOnUpdate() end
        if wasAhNotOpen and not self.ahNotOpen and not self.hovered then hideOwnedTooltip() end
        if self.hovered then tooltip() end
    end
    local function setPressed(down)
        if c._pressed == down then return end
        c._pressed = down
        applyContentLayout((c._showScanLabel == true) or (c._showReloadLabel == true), down)
    end
    local attachScript = button.HookScript or button.SetScript
    if attachScript then
        attachScript(button, 'OnMouseDown', function() setPressed(true) end)
        attachScript(button, 'OnMouseUp', function() setPressed(false) end)
        attachScript(button, 'OnShow', function()
            if c._syncOnUpdate then c._syncOnUpdate() end
        end)
        attachScript(button, 'OnHide', function()
            setPressed(false)
            c.hovered = false
            hideOwnedTooltip()
            local fillTarget = button._mmFreshnessPlate or button._mmFreshnessFill
            if fillTarget then
                stopHoverFade(fillTarget)
                if fillTarget.SetAlpha then fillTarget:SetAlpha(0) end
                fillTarget._mmFadeAlpha = 0
                setTargetShown(fillTarget, false)
            end
            if c._syncOnUpdate then c._syncOnUpdate() end
        end)
    end
    button:SetScript('OnClick', function()
        if isShiftDown() then
            if type(ns.TrySafeReload) == 'function' then
                ns.TrySafeReload()
            end
            return
        end
        if c.state and c.state.staleForReload and not c.scanning and not isAHOpen() then
            if type(ns.TrySafeReload) == 'function' then
                ns.TrySafeReload()
            end
            return
        end
        local api = _G.MerchantMasterAPI
        local app = ns.app
        if c.lotScanOnly and safe(app) and type(app) == 'table' and type(app.cancelOrderBookScan) == 'function' then
            c.ahNotOpen = false
            app.cancelOrderBookScan() -- "Click to stop AH scan" must stop a deep lot scan, not start a browse scan
        elseif c.scanning then
            c.ahNotOpen = false
            if safe(api) and type(api) == 'table' and safe(api.RefreshMarket) and type(api.RefreshMarket) == 'function' then api.RefreshMarket() end
        elseif safe(api) and type(api) == 'table' and safe(api.RefreshMarket) and type(api.RefreshMarket) == 'function' then
            local ok = api.RefreshMarket()
            if safe(ok) and ok == false and not scanStatus() then
                c.ahNotOpen = true
                c._ahNotOpenStamp = c._manualStamp
            else
                c.ahNotOpen = false
            end
        end
        c:Update()
        if c.ahNotOpen and not c.scanning then tooltip() end
    end)
    button:SetScript('OnEnter', function() c.hovered = true; c:Update() end)
    button:SetScript('OnLeave', function()
        c.hovered = false
        c:Update()
        if GameTooltip_Hide then GameTooltip_Hide() else hideOwnedTooltip() end
    end)
    if ns.Theme and type(ns.Theme.RegisterWidget) == 'function' then
        ns.Theme.RegisterWidget(c, function()
            if c._panelVisible then
                c:Update()
            else
                c._flushedThemeOnShow = true
                c._panelVisible = (panel.IsShown and panel:IsShown()) == true
                c:Update()
            end
        end, panel)
    end
    local onUpdateElapsed = 0
    local onButtonUpdate
    local function hasActiveFade()
        local fillTarget = button._mmFreshnessPlate or button._mmFreshnessFill
        return fillTarget ~= nil and fillTarget._mmHoverFadeActive ~= nil
    end
    local function syncOnUpdate()
        local reduced = isReducedMotion()
        if reduced and (c._spinAngle or 0) ~= 0 then
            c._spinAngle = 0
            if icon.SetRotation then icon:SetRotation(0) end
        end
        local want = (not reduced)
            and (c._panelVisible == true)
            and (not button.IsShown or button:IsShown())
            and (c.scanning == true or hasActiveFade())
        if want then
            if not c._onUpdateActive then
                c._onUpdateActive = true
                onUpdateElapsed = 0
                button:SetScript('OnUpdate', onButtonUpdate)
            end
        elseif c._onUpdateActive or (button.GetScript and button:GetScript('OnUpdate') == onButtonUpdate) then
            c._onUpdateActive = false
            onUpdateElapsed = 0
            button:SetScript('OnUpdate', nil)
        end
    end
    c._syncOnUpdate = syncOnUpdate
    onButtonUpdate = function(_, dt)
        if isReducedMotion() then
            local activeFill = button._mmFreshnessPlate or button._mmFreshnessFill
            if activeFill and activeFill._mmHoverFadeActive and ns.Theme and type(ns.Theme.StopAnimation) == 'function' then
                ns.Theme.StopAnimation(activeFill, true)
            end
            if (c._spinAngle or 0) ~= 0 then
                c._spinAngle = 0
                if icon.SetRotation then icon:SetRotation(0) end
            end
            syncOnUpdate()
            return
        end
        dt = tonumber(dt) or 0
        if dt ~= dt or dt < 0 or dt == math.huge then dt = 0 end
        local activeFill = button._mmFreshnessPlate or button._mmFreshnessFill
        if activeFill and activeFill._mmHoverFadeActive and ns.Theme and type(ns.Theme.StepAnimations) == 'function' then
            ns.Theme.StepAnimations(dt)
        end
        if c.scanning then
            c._spinAngle = ((c._spinAngle or 0) - dt * 6.2831853) % 6.2831853
            if icon.SetRotation then icon:SetRotation(c._spinAngle) end
            local app = ns.app
            if type(app) == 'table' and type(app.stepScanShuttle) == 'function' then app.stepScanShuttle(dt) end
            onUpdateElapsed = onUpdateElapsed + dt
            if onUpdateElapsed >= 1 then
                onUpdateElapsed = onUpdateElapsed % 1
                c:Update()
            end
        elseif not hasActiveFade() then
            syncOnUpdate()
        end
    end
    trackedControllers[#trackedControllers + 1] = c
    panel:HookScript('OnShow', function()
        c._panelVisible = true
        resumeWatcher()
        if c._flushedThemeOnShow then
            c._flushedThemeOnShow = false
            if c._syncOnUpdate then c._syncOnUpdate() end
        else
            c:Update()
        end
    end)
    panel:HookScript('OnHide', function()
        c._panelVisible = false
        c._flushedThemeOnShow = false
        c._onUpdateActive = false
        onUpdateElapsed = 0
        button:SetScript('OnUpdate', nil)
        c.hovered = false
        local wasAhNotOpen = c.ahNotOpen == true
        c.ahNotOpen = false
        button.ahNotOpen = false
        if wasAhNotOpen then hideOwnedTooltip() end
        local fillTarget = button._mmFreshnessPlate or button._mmFreshnessFill
        if fillTarget then
            if c.scanning then
                if fillTarget._mmHoverFadeActive and ns.Theme and type(ns.Theme.StopAnimation) == 'function' then
                    ns.Theme.StopAnimation(fillTarget, true)
                end
            else
                stopHoverFade(fillTarget)
                if fillTarget.SetAlpha then fillTarget:SetAlpha(0) end
                fillTarget._mmFadeAlpha = 0
                setTargetShown(fillTarget, false)
            end
        end
        if not anyTrackedPanelVisible() then
            pauseWatcher()
        end
    end)
    c._panelVisible = (panel.IsShown and panel:IsShown()) == true
    c:Update()
    return c
end
