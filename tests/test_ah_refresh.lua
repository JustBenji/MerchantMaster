local S=((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local F=dofile(S..'wp5_fixture.lua'); local check=F.check; local now=10000; time=function() return now end
GameTooltip.owner=nil; GameTooltip.hidden=true
function GameTooltip:SetOwner(owner) self.owner=owner; self.lines={} end
function GameTooltip:GetOwner() return self.owner end
function GameTooltip:Show() self.hidden=false end
function GameTooltip:Hide() self.hidden=true end
local econ='A'; local scans={A={_scannedAt=9401},B={_scannedAt=8000}}
MerchantMasterDB={ahPrices=scans}; local clicks=0; MerchantMasterAPI={RefreshMarket=function() clicks=clicks+1; return false end}
local mockTweens = {}
local ns={CurrentEconomyInfo=function() return {effectiveKey=econ} end,Theme={ASSETS={icon_close='close',icon_refresh='refresh'},
	Animate=function(key, dur, range, setter, _, onDone)
		mockTweens[key] = { dur = dur or 0.09, elapsed = 0, from = range[1], to = range[2], setter = setter, done = onDone }
		return true
	end,
	StopAnimation=function(key, snap)
		local tw = mockTweens[key]
		if not tw then return false end
		mockTweens[key] = nil
		if snap then
			tw.setter(tw.to)
			if tw.done then tw.done(key) end
		end
		return true
	end,
	StepAnimations=function(dt)
		local keys = {}
		for k in pairs(mockTweens) do keys[#keys + 1] = k end
		for i = 1, #keys do
			local k = keys[i]
			local tw = mockTweens[k]
			if tw then
				tw.elapsed = tw.elapsed + (tonumber(dt) or 0)
				local p = (tw.dur > 0) and math.min(1, tw.elapsed / tw.dur) or 1
				if p >= 1 then
					mockTweens[k] = nil
					tw.setter(tw.to)
					if tw.done then tw.done(k) end
				else
					local inv = 1 - p
					tw.setter(tw.from + (tw.to - tw.from) * (1 - inv * inv * inv))
				end
			end
		end
	end,
	CreatePlateButton=function(p)
	local button=F.widget(p)
	function button:CreateTexture()
		local texture=F.widget(self)
		function texture:SetTexture(value) self.texture=value end
		function texture:GetTexture() return self.texture end
		function texture:SetVertexColor(...) self.color={...} end
		function texture:SetRotation(value) self.rotation=value end
		function texture:SetAlpha(a) self.alpha=a end
		function texture:GetAlpha() return self.alpha or 0 end
		return texture
	end
	return button
end}}
assert(loadfile(F.addon..'UI_AHRefresh.lua'))('MerchantMaster',ns)
local state=ns.AHRefresh.GetFreshness(9401,now); check(state.status=='green' and state.age==599,'599 green')
check(ns.AHRefresh.GetFreshness(9400,now).status=='orange','600 orange'); check(ns.AHRefresh.GetFreshness(8200,now).status=='orange','1800 orange')
check(ns.AHRefresh.GetFreshness(8199,now).status=='red','1801 red')
for _,v in ipairs({false,0,-1,'bad',math.huge,0/0}) do check(ns.AHRefresh.GetFreshness(v,now).status=='red','invalid never red') end
check(ns.AHRefresh.GetFreshness(nil,now).status=='red','missing red'); check(ns.AHRefresh.GetFreshness(now+1,now).status=='red','future timestamp invalid')
local p=F.widget(UIParent); p:Hide(); local c=ns.AHRefresh.Create(p,F.widget(p))
AuctionHouseFrame=F.widget(UIParent); AuctionHouseFrame:Hide()
check(c.button.width==24 and c.button.height==24 and c.button.accessibilityLabel=='Refresh AH','square named button')
check(not c.button.scripts.OnUpdate and clicks==0,'hidden no timer or automatic scan'); p:Show()
check(c.state.status=='green' and not c.button.scripts.OnUpdate,'immediate show update with zero idle OnUpdate')
c.button:Fire('OnEnter')
check(type(c.button.scripts.OnUpdate)=='function','hover fade attaches OnUpdate while animating')
c.button:Fire('OnUpdate', 0.2)
check(not c.button.scripts.OnUpdate,'hover fade detaches OnUpdate once settled')
c.button:Fire('OnLeave')
check(type(c.button.scripts.OnUpdate)=='function','hover leave fade attaches OnUpdate while animating')
c.button:Fire('OnUpdate', 0.2)
check(not c.button.scripts.OnUpdate,'hover leave fade detaches OnUpdate once settled')
now=10001; c:Update(); check(c.state.status=='orange','visible second boundary')
econ='B'; c:Update(); check(c.state.status=='red','selected economy')
local stamp=scans.B._scannedAt; c.button:Fire('OnClick'); check(clicks==1 and scans.B._scannedAt==stamp and c.state.status=='red','failed click cannot freshen')
check(c.ahNotOpen and c.button.ahNotOpen and c.icon:GetTexture()==ns.Theme.ASSETS.icon_close,'closed AH marks button and uses close icon')
check(c.icon.color[1]==1 and c.icon.color[2]==0.259 and c.icon.width==14,'closed AH cross is red and 14px')
check(GameTooltip.lines[1]=='AH not open' and GameTooltip:GetOwner()==c.button and not GameTooltip.hidden,'closed AH click immediately shows owned tooltip')
scans.B.partial=true; c:Update(); check(c.state.status=='red','partial metadata cannot freshen')
scans.B._scannedAt=now; c:Update(); check(c.state.status=='green' and not c.ahNotOpen and c.icon:GetTexture()==ns.Theme.ASSETS.icon_refresh,'completed full timestamp clears closed AH state')
check(GameTooltip.hidden,'scan timestamp change hides the owned error tooltip')
scans.B._scannedAt=0/0; c:Update(); c.button:Fire('OnClick'); check(c.ahNotOpen and c.icon:GetTexture()==ns.Theme.ASSETS.icon_close,'invalid scanned timestamp does not clear the closed AH cross')
AuctionHouseFrame:Show(); c:Update(); check(not c.ahNotOpen and GameTooltip.hidden,'AH opening clears cross and owned tooltip with invalid scan timestamp')
c.button:Fire('OnEnter'); check(GameTooltip.lines[1]=='Refresh AH','tooltip title'); check(#GameTooltip.lines>=3,'status and timestamp in tooltip')
AuctionHouseFrame:Hide(); c.button:Fire('OnLeave'); c.button:Fire('OnClick')
check(not GameTooltip.hidden and GameTooltip:GetOwner()==c.button,'unhovered closed-AH click owns visible error tooltip')
p:Hide(); check(not c.button.scripts.OnUpdate and GameTooltip.hidden,'panel hide clears timer and owned error tooltip')
now=now+2000; p:Show(); check(c.state.status=='red','show rechecks age')
AuctionHouseFrame:Hide(); c.button:Fire('OnClick'); local otherOwner=F.widget(UIParent)
GameTooltip:SetOwner(otherOwner); GameTooltip:Show(); AuctionHouseFrame:Show(); c:Update()
check(not GameTooltip.hidden and GameTooltip:GetOwner()==otherOwner,'clearing error leaves another owner tooltip visible')
local callsBeforeMissingApi=clicks; MerchantMasterAPI=nil; c.button:Fire('OnClick'); check(clicks==callsBeforeMissingApi,'optional refresh API absent')
issecretvalue=function(v) return type(v)=='table' end; scans.B._scannedAt={}; c:Update(); check(c.state.status=='red','secret scan time ignored')
econ={}; c:Update(); check(c.state.status=='red','secret economy ignored')
local secretInfo=setmetatable({},{__index=function() error('indexed secret info') end})
ns.CurrentEconomyInfo=function() return secretInfo end
c:Update(); check(c.state.status=='red','secret economy info is guarded before indexing')

-- Scanning state halo alpha (0.16, never 1.0 opaque) + visible rotating icon (texture fallback and NineApple plate)
do
	p:Hide()
	issecretvalue=nil
	ns.CurrentEconomyInfo=function() return {effectiveKey='A'} end
	MerchantMasterAPI={IsScanning=function() return true end,GetScanStatus=function() return 'Scanning page 1' end,RefreshMarket=function() return true end}
	AuctionHouseFrame:Show()
	p:Show()
	local fill=c.button._mmFreshnessFill
	check(fill~=nil,'freshness fill target created')
	local maxAlpha=0
	fill.alpha=fill._mmFadeAlpha or 0
	function fill:GetAlpha() return self.alpha or 0 end
	function fill:SetAlpha(a) self.alpha=a; if a>maxAlpha then maxAlpha=a end end
	c.icon.alpha=1
	function c.icon:GetAlpha() return self.alpha end
	function c.icon:SetAlpha(a) self.alpha=a end

	c:Update()
	for _=1,3 do c.button:Fire('OnUpdate',0.05) end
	check(c.scanning==true,'scanning state active')
	check(maxAlpha<=0.16+1e-6 and maxAlpha<1.0,'fallback fillTarget never set to 1.0 opaque during scan (max='..tostring(maxAlpha)..')')
	check(math.abs(fill:GetAlpha()-0.16)<1e-4,'fallback fillTarget settles at 0.16 alpha during scan, got '..tostring(fill:GetAlpha()))
	check(fill:IsShown(),'fallback fillTarget visible during scan')
	check(c.icon:IsShown() and c.icon:GetAlpha()==1 and c.icon.color[4]==1,'icon remains visible at alpha 1 during scan')
	check(type(c.icon.rotation)=='number' and c.icon.rotation~=0,'icon rotates cleanly during scan OnUpdate')

	-- NineApple plate path
	local plateMaxAlpha,lastFillAlpha,lastFillRGB=0,nil,nil
	local ns2={
		CurrentEconomyInfo=function() return {effectiveKey='A'} end,
		Theme={
			ASSETS={icon_close='close',icon_refresh='refresh'},
			CreatePlateButton=ns.Theme.CreatePlateButton,
			NineApple=function(btn,kind)
				local pl=F.widget(btn); pl.kind=kind; pl.alpha=0; pl.shown=false
				function pl:SetFill(r,g,b,a) lastFillRGB={r,g,b}; lastFillAlpha=a end
				function pl:SetAlpha(a) self.alpha=a; if a>plateMaxAlpha then plateMaxAlpha=a end end
				function pl:GetAlpha() return self.alpha or 0 end
				return pl
			end,
		},
	}
	assert(loadfile(F.addon..'UI_AHRefresh.lua'))('MerchantMaster',ns2)
	local p2=F.widget(UIParent); p2:Hide(); local c2=ns2.AHRefresh.Create(p2,F.widget(p2))
	c2.icon.alpha=1; function c2.icon:GetAlpha() return self.alpha end
	p2:Show()
	c2:Update()
	check(type(c2.button.scripts.OnUpdate)=='function','active scan attaches OnUpdate')
	for _=1,3 do c2.button:Fire('OnUpdate',0.05) end
	local plate=c2.button._mmFreshnessPlate
	check(plate~=nil,'NineApple plate created')
	check(lastFillAlpha==1,'NineApple SetFill uses base alpha 1 so plate SetAlpha controls 0.16')
	check(lastFillRGB and lastFillRGB[1]==0 and math.abs(lastFillRGB[2]-0.569)<1e-3 and lastFillRGB[3]==1,'NineApple SetFill uses scanBlue RGB while scanning')
	check(plateMaxAlpha<=0.16+1e-6 and plateMaxAlpha<1.0,'NineApple plate never set to 1.0 opaque (max='..tostring(plateMaxAlpha)..')')
	check(math.abs(plate:GetAlpha()-0.16)<1e-4,'NineApple plate settles at 0.16 alpha during scan, got '..tostring(plate:GetAlpha()))
	check(plate:IsShown(),'NineApple plate visible during scan')
	check(c2.icon:IsShown() and c2.icon:GetAlpha()==1 and c2.icon.color[4]==1,'NineApple scan icon stays visible at alpha 1')
	check(type(c2.icon.rotation)=='number' and c2.icon.rotation~=0,'NineApple scan icon rotates cleanly')
	p2:Hide()
	check(math.abs(plate:GetAlpha()-0.16)<1e-4 and plate:IsShown(),'hidden panel while scanning snaps plate alpha to 0.16')
	MerchantMasterAPI.IsScanning=function() return false end
	c2:Update()
	check(math.abs(plate:GetAlpha())<1e-4 and not plate:IsShown(),'hidden panel when scan stops snaps plate alpha to 0')

	-- Cycle 1 defensive guards: NaN/negative/inf dt, button OnHide hover reset, huge timestamp tooltip safety
	MerchantMasterAPI.IsScanning=function() return true end
	p2:Show()
	c2:Update()
	c2.button:Fire('OnUpdate', 0/0)
	c2.button:Fire('OnUpdate', -5)
	c2.button:Fire('OnUpdate', math.huge)
	local ang = c2._spinAngle or 0
	check(ang == ang and ang >= 0 and ang < 6.3, 'OnUpdate guards NaN, negative, and infinite dt safely')
	c2.hovered = true
	c2.button:Fire('OnHide')
	check(c2.hovered == false, 'button OnHide clears hovered state')
	MerchantMasterAPI.IsScanning=function() return false end
	c2.state = { status = 'green', text = 'Fresh', at = 1e18 }
	local okTip = pcall(function() c2.button:Fire('OnEnter') end)
	check(okTip == true, 'tooltip safely handles out-of-range huge timestamps without date() error')
	c2.button:Fire('OnLeave')

	-- Cycle 2 UIUX-37: Scan AH cold-start pill requests 11pt semibold font and syncs button.fs color/alpha with iconColor
	local capturedOpts = nil
	local ns3 = {
		CurrentEconomyInfo = function() return { effectiveKey = 'COLD' } end,
		Theme = {
			ASSETS = { icon_close = 'close', icon_refresh = 'refresh' },
			GetMode = function() return 'light' end,
			GetActivePalette = function() return { text = { 0, 0, 0, 1 }, textGlass = { 0.102, 0.102, 0.102, 1 }, accentBlue = { 0, 0.533, 1, 1 } } end,
			CreatePlateButton = function(par, lbl, w, h, opts)
				capturedOpts = opts
				local btn = ns.Theme.CreatePlateButton(par, lbl, w, h, opts)
				btn.fs = F.widget(btn)
				function btn.fs:SetTextColor(r, g, b, a) self.textColor = { r, g, b, a } end
				function btn.fs:SetJustifyH() end
				function btn.fs:SetWordWrap() end
				return btn
			end,
		},
	}
	assert(loadfile(F.addon..'UI_AHRefresh.lua'))('MerchantMaster', ns3)
	local p3 = F.widget(UIParent); p3:Show()
	local c3 = ns3.AHRefresh.Create(p3, F.widget(p3))
	c3:Update()
	check(capturedOpts and capturedOpts.fontSize == 11 and capturedOpts.weight == 'semibold',
		'UIUX-37: AHRefresh requests 11pt semibold font for Scan AH pill clarity')
	check(c3.button.width == 78 and c3._showScanLabel == true,
		'UIUX-37: Cold-start Scan AH keeps stable 78px pill width')
	local fsCol = c3.button.fs and c3.button.fs.textColor
	check(fsCol and fsCol[1] == c3.icon.color[1] and fsCol[2] == c3.icon.color[2] and fsCol[3] == c3.icon.color[3] and fsCol[4] == 1,
		'UIUX-37: Scan AH button.fs text color and alpha=1 sync with iconColor')

	-- Cycle 4 UIUX-52: red-status Scan AH ink stays red on hover (no inversion) + ahNotOpen tooltip gives actionable guidance
	local redBeforeR, redBeforeG, redBeforeB = c3.icon.color[1], c3.icon.color[2], c3.icon.color[3]
	c3.button:Fire('OnEnter')
	check(c3.hovered == true and c3.icon.color[1] == redBeforeR and c3.icon.color[2] == redBeforeG and c3.icon.color[3] == redBeforeB,
		'UIUX-52: Hovering red-status Scan AH keeps red ink stable without inverting to white/black')
	c3.button:Fire('OnLeave')
	AuctionHouseFrame:Hide()
	MerchantMasterAPI = { RefreshMarket = function() return false end }
	c3.button:Fire('OnClick')
	check(c3.ahNotOpen == true and GameTooltip.lines[1] == 'AH not open' and type(GameTooltip.lines[2]) == 'string' and GameTooltip.lines[2]:find('Auctioneer', 1, true) ~= nil,
		'UIUX-52: ahNotOpen tooltip keeps AH not open header and adds Auctioneer guidance line')
end

-- Feature 3: Live Hourly Snapshot Freshness Watcher & 1-Click Safe Reload Flow
do
	local origNow = now
	local origShift = _G.IsShiftKeyDown
	local origCombat = _G.InCombatLockdown
	local origReload = _G.ReloadUI
	local origPrint = _G.print
	local origTimer = _G.C_Timer
	local origApi = _G.MerchantMasterAPI
	local origDB = _G.MerchantMasterDB

	now = 200000
	local snapMetaVal = { updatedAt = now - 64 * 60, source = 'blizzard' }
	local nsF3 = {
		CurrentEconomyInfo = function() return { effectiveKey = 'Normal-Horde', isActive = true } end,
		HasSnapshots = function() return true end,
		Pricing = {
			GetSnapshotMeta = function() return snapMetaVal end,
		},
		Theme = {
			ASSETS = { icon_close = 'close', icon_refresh = 'refresh' },
			CreatePlateButton = ns.Theme.CreatePlateButton,
		},
	}
	assert(loadfile(F.addon .. 'UI_AHRefresh.lua'))('MerchantMaster', nsF3)
	local R = nsF3.AHRefresh
	check(R.HOURLY_RELOAD_THRESHOLD == 3900, 'HOURLY_RELOAD_THRESHOLD is 3900s (65m)')

	-- 1. Boundary checks: 64m vs 65m vs 66m, invalid inputs, and manual scan override
	local s64 = R.GetSnapshotReloadStatus({ updatedAt = now - 64 * 60 }, now, nil)
	check(s64.staleForReload == false and s64.ageMinutes == 64 and s64.nextExpectedIn == 60 and type(s64.reason) == 'string',
		'64m snapshot is not staleForReload (ageMinutes=64, nextExpectedIn=60)')
	local s6459 = R.GetSnapshotReloadStatus({ updatedAt = now - 3899 }, now, nil)
	check(s6459.staleForReload == false and s6459.ageMinutes == 64 and s6459.nextExpectedIn == 1,
		'3899s (64m59s) snapshot is still fresh for reload')
	local s65 = R.GetSnapshotReloadStatus({ updatedAt = now - 3900 }, now, nil)
	check(s65.staleForReload == true and s65.ageMinutes == 65 and s65.nextExpectedIn == 0,
		'3900s (65m exact) snapshot triggers staleForReload')
	local s66 = R.GetSnapshotReloadStatus({ updatedAt = now - 66 * 60 }, now, nil)
	check(s66.staleForReload == true and s66.ageMinutes == 66 and s66.nextExpectedIn == 0,
		'66m snapshot triggers staleForReload (ageMinutes=66, nextExpectedIn=0)')
	local sOlderManual = R.GetSnapshotReloadStatus({ updatedAt = now - 66 * 60 }, now, now - 70 * 60)
	check(sOlderManual.staleForReload == true and sOlderManual.ageMinutes == 66,
		'older manual AH scan (70m) does not clear 66m staleForReload')
	local sNewerManual = R.GetSnapshotReloadStatus({ updatedAt = now - 66 * 60 }, now, now - 120)
	check(sNewerManual.staleForReload == false and sNewerManual.ageMinutes == 66 and sNewerManual.reason == 'manual_scan_newer',
		'newer manual AH scan (2m) clears staleForReload immediately')
	local sNoSnap = R.GetSnapshotReloadStatus(nil, now, nil)
	check(sNoSnap.staleForReload == false and sNoSnap.ageMinutes == 0 and sNoSnap.nextExpectedIn == 0,
		'missing snapMeta returns staleForReload=false')
	local sFuture = R.GetSnapshotReloadStatus({ updatedAt = now + 120 }, now, nil)
	check(sFuture.staleForReload == false and sFuture.ageMinutes == 0,
		'future snapshot timestamp returns staleForReload=false')

	-- 2. Controller Update(): 64m fresh -> 66m stale cue + tooltip -> live AH scan clears staleForReload
	MerchantMasterDB = { ahPrices = { ['Normal-Horde'] = {} } }
	local marketClicks = 0
	MerchantMasterAPI = {
		IsScanning = function() return false end,
		RefreshMarket = function() marketClicks = marketClicks + 1; return true end,
	}
	local pF3 = F.widget(UIParent); pF3:Show()
	local cF3 = R.Create(pF3, F.widget(pF3))

	-- 64m: not stale, compact 24px button
	snapMetaVal = { updatedAt = now - 64 * 60, source = 'blizzard' }
	cF3:Update()
	check(cF3.state.staleForReload == false and cF3.state.snapAgeMin == 64 and cF3.button.width == 24,
		'64m snapshot keeps staleForReload=false and 24px button')

	-- 66m: staleForReload=true, blue cue displayed on status banner + compact 24px button & tooltip
	snapMetaVal = { updatedAt = now - 66 * 60, source = 'blizzard' }
	cF3:Update()
	check(cF3.state.staleForReload == true and cF3.state.snapAgeMin == 66,
		'66m snapshot exposes self.state.staleForReload=true and snapAgeMin=66')
	check(cF3.state.reloadCue == 'Fresh snapshot ready \194\183 Click to refresh',
		'66m snapshot builds clear "Fresh snapshot ready · Click to refresh" cue, got ' .. tostring(cF3.state.reloadCue))
	check(cF3.button.width == 24 and cF3._showReloadLabel == false,
		'66m stale keeps ahRefresh button compact (24px) while banner shows reload prompt')
	cF3.button:Fire('OnEnter')
	local joinedTip = table.concat(GameTooltip.lines or {}, '\n')
	check(joinedTip:find('Fresh snapshot ready (66m old)', 1, true) ~= nil,
		'tooltip includes blue 66m Fresh snapshot ready header')
	check(joinedTip:find('Left-click to reload UI and load fresh data (out of combat), or run /mm reload.', 1, true) ~= nil,
		'tooltip includes Left-click / /mm reload guidance')
	cF3.button:Fire('OnLeave')

	-- Manual live AH scan (_scannedAt) clears staleForReload immediately without /reload
	MerchantMasterDB.ahPrices['Normal-Horde']._scannedAt = now - 30
	cF3:Update()
	check(cF3.state.staleForReload == false and cF3.state.reloadCue == nil and cF3.button.width == 24,
		'manual AH scan (_scannedAt) immediately clears staleForReload and restores 24px button')

	-- Also verify .scannedAt fallback clears staleForReload immediately
	MerchantMasterDB.ahPrices['Normal-Horde'] = { scannedAt = now - 15 }
	cF3:Update()
	check(cF3.state.staleForReload == false and cF3.state.reloadCue == nil,
		'manual AH scan (scannedAt) immediately clears staleForReload')

	-- Restore stale state for Shift-click reload tests
	MerchantMasterDB.ahPrices['Normal-Horde'] = {}
	cF3:Update()
	check(cF3.state.staleForReload == true, 'back to staleForReload=true before Shift-click tests')

	-- 3. Shift-click reload guards: combat blocked, active scan blocked, OrderFlow busy blocked, idle out-of-combat allowed
	local reloadCalls = 0
	local printed = {}
	_G.ReloadUI = function() reloadCalls = reloadCalls + 1 end
	_G.print = function(msg) printed[#printed + 1] = tostring(msg) end
	_G.IsShiftKeyDown = function() return true end

	-- Blocked in combat
	_G.InCombatLockdown = function() return true end
	cF3.button:Fire('OnClick')
	check(reloadCalls == 0 and marketClicks == 0 and #printed >= 1 and printed[#printed]:lower():find('combat', 1, true) ~= nil,
		'Shift-click reload blocked in combat with clear chat message')

	-- Blocked during active browse scan
	_G.InCombatLockdown = function() return false end
	MerchantMasterAPI.IsScanning = function() return true end
	cF3.button:Fire('OnClick')
	check(reloadCalls == 0 and #printed >= 2 and printed[#printed]:lower():find('scan', 1, true) ~= nil,
		'Shift-click reload blocked during active AH scan with clear chat message')

	-- Blocked during deep lot scan
	MerchantMasterAPI.IsScanning = function() return false end
	nsF3.app = { lotScanTotal = 4, lotScanDone = 1 }
	cF3.button:Fire('OnClick')
	check(reloadCalls == 0 and printed[#printed]:lower():find('scan', 1, true) ~= nil,
		'Shift-click reload blocked during active deep lot scan')

	-- Blocked during OrderFlow busy state
	nsF3.app = {
		lotScanTotal = 0,
		orderFlow = {
			IsCollectAllActive = function() return true end,
		},
	}
	local okOf, codeOf = nsF3.TrySafeReload()
	check(okOf == false and codeOf == 'orderflow' and reloadCalls == 0 and printed[#printed]:lower():find('collect', 1, true) ~= nil,
		'TrySafeReload blocked when OrderFlow collect-all is busy')

	-- Blocked during active MarketScan.HasActiveBagScan()
	nsF3.app = { lotScanTotal = 0 }
	nsF3.MarketScan = { HasActiveBagScan = function() return true end }
	local okBag, codeBag = nsF3.TrySafeReload()
	check(okBag == false and codeBag == 'scanning' and reloadCalls == 0,
		'TrySafeReload blocked when MarketScan.HasActiveBagScan() is true')
	nsF3.MarketScan = { HasActiveBagScan = function() return false end }

	-- Blocked during active SniperEngine drill / pendingCheck / purchase
	nsF3.SniperEngine = { scan = { active = true } }
	local okSnScan, codeSnScan = nsF3.TrySafeReload()
	check(okSnScan == false and codeSnScan == 'sniper' and reloadCalls == 0,
		'TrySafeReload blocked during active SniperEngine scan/drill')
	nsF3.SniperEngine = { scan = { active = false }, pendingCheck = { itemID = 123 } }
	local okSnChk, codeSnChk = nsF3.TrySafeReload()
	check(okSnChk == false and codeSnChk == 'sniper' and reloadCalls == 0,
		'TrySafeReload blocked during active SniperEngine pendingCheck')
	nsF3.SniperEngine = { scan = { active = false }, purchase = { state = 'buying' } }
	local okSnBuy, codeSnBuy = nsF3.TrySafeReload()
	check(okSnBuy == false and codeSnBuy == 'sniper' and reloadCalls == 0,
		'TrySafeReload blocked during active SniperEngine purchase')
	nsF3.SniperEngine = { scan = { active = false } }

	-- Allowed out of combat when idle (both Shift-click and plain Left-click when stale & AH closed)
	nsF3.app = { lotScanTotal = 0 }
	cF3.button:Fire('OnClick')
	check(reloadCalls == 1 and marketClicks == 0,
		'Shift-click reload allowed out of combat when idle (calls ReloadUI without triggering AH scan)')

	_G.IsShiftKeyDown = function() return false end
	_G.AuctionHouseFrame = nil
	cF3.button:Fire('OnClick')
	check(reloadCalls == 2 and marketClicks == 0,
		'Plain Left-click on stale button when AH closed triggers ReloadUI without requiring Shift')

	-- When AH IS open, plain Left-click on icon still triggers live AH scan instead of reloading
	_G.AuctionHouseFrame = { IsShown = function() return true end }
	cF3.button:Fire('OnClick')
	check(reloadCalls == 2 and marketClicks == 1,
		'Plain Left-click on icon when AH is open still runs live RefreshMarket scan instead of reloading')
	_G.AuctionHouseFrame = nil

	-- 3b. syncStatusCapsuleLayout preserves Apple 1140px _compactEcon anchor (statusDot, not hidden statusVDiv)
	do
		local capsule = F.widget(pF3); capsule:SetWidth(180); capsule._compactEcon = true
		local dot = F.widget(capsule)
		local vdiv = F.widget(capsule)
		local econFs = F.widget(capsule); econFs:SetText('Normal · Horde')
		local syncFs = F.widget(capsule); syncFs:SetText('AH Ready')
		local syncPoints = {}
		function syncFs:ClearAllPoints() syncPoints = {} end
		function syncFs:SetPoint(pt, rel, rpt, x, y) syncPoints[#syncPoints + 1] = { pt, rel, rpt, x, y } end
		local cCap = R.Create(pF3, nil)
		cCap.button.parent = capsule
		function cCap.button:GetParent() return capsule end
		nsF3.app = {
			lotScanTotal = 0,
			ui = {
				statusCapsule = capsule,
				statusDot = dot,
				statusVDiv = vdiv,
				statusEconFs = econFs,
				statusSyncFs = syncFs,
			},
		}
		cCap._lastVisSig = nil
		cCap:Update()
		local leftPt = syncPoints[1]
		check(leftPt and leftPt[1] == 'LEFT' and leftPt[2] == dot and leftPt[3] == 'RIGHT' and leftPt[4] == 7,
			'syncStatusCapsuleLayout preserves _compactEcon anchor to statusDot (offset 7) instead of clobbering onto statusVDiv')
		capsule._compactEcon = false
		cCap._lastVisSig = nil
		cCap:Update()
		local normLeftPt = syncPoints[1]
		check(normLeftPt and normLeftPt[1] == 'LEFT' and normLeftPt[2] == vdiv and normLeftPt[3] == 'RIGHT' and normLeftPt[4] == 8,
			'syncStatusCapsuleLayout anchors to statusVDiv (offset 8) when _compactEcon is false')
		nsF3.app = { lotScanTotal = 0 }
	end

	-- 3c. button:OnShow re-syncs OnUpdate when scanning after button:Hide() -> button:Show()
	do
		MerchantMasterAPI.IsScanning = function() return true end
		cF3:Update()
		check(type(cF3.button.scripts.OnUpdate) == 'function', 'scanning attaches OnUpdate before button Hide')
		cF3.button:Hide()
		check(cF3.button.scripts.OnUpdate == nil, 'button:Hide detaches OnUpdate')
		cF3.button:Show()
		check(type(cF3.button.scripts.OnUpdate) == 'function', 'button:OnShow re-syncs OnUpdate while scanning')
		MerchantMasterAPI.IsScanning = function() return false end
		cF3:Update()
		check(cF3.button.scripts.OnUpdate == nil, 'stopping scan detaches OnUpdate cleanly')
	end

	-- 4. 60s ticker deduplication (NewTicker primary + NewTimer fallback)
	local createdTickers = {}
	_G.C_Timer = {
		NewTicker = function(interval, fn)
			local h = { interval = interval, fn = fn, cancelled = false }
			function h:Cancel() self.cancelled = true end
			createdTickers[#createdTickers + 1] = h
			return h
		end,
	}
	local tickCount = 0
	local h1, c1 = R.EnsureWatcher(function() tickCount = tickCount + 1 end, 60)
	local h2, c2 = R.EnsureWatcher(function() tickCount = tickCount + 1 end, 60)
	local h3, c3flag = R.EnsureWatcher(function() tickCount = tickCount + 1 end, 60)
	check(c1 == true and c2 == false and c3flag == false and #createdTickers == 1 and h1 == h2 and h2 == h3,
		'60s NewTicker watcher deduplicates repeated EnsureWatcher calls')
	check(createdTickers[1].interval == 60, 'watcher ticker interval is 60s')
	createdTickers[1].fn()
	check(tickCount == 1, 'watcher ticker callback fires cleanly')
	R.StopWatcher()
	check(createdTickers[1].cancelled == true and R._watcherTicker == nil,
		'StopWatcher cancels active ticker and clears handle')

	-- Fallback NewTimer dedup when NewTicker is absent
	local createdTimers = {}
	_G.C_Timer = {
		NewTimer = function(interval, fn)
			local h = { interval = interval, fn = fn, cancelled = false }
			function h:Cancel() self.cancelled = true end
			createdTimers[#createdTimers + 1] = h
			return h
		end,
	}
	local fb1, fbC1 = R.EnsureWatcher(function() tickCount = tickCount + 1 end, 60)
	local fb2, fbC2 = R.EnsureWatcher(function() tickCount = tickCount + 1 end, 60)
	check(fbC1 == true and fbC2 == false and fb1 == fb2 and #createdTimers == 1 and createdTimers[1].interval == 60,
		'60s NewTimer fallback also deduplicates repeated calls')
	R.StopWatcher()
	check(createdTimers[1].cancelled == true and R._watcherTicker == nil,
		'StopWatcher cancels fallback NewTimer cleanly')

	-- 5. #15 60s watcher stops on panel OnHide and restarts on OnShow; explicit StopWatcher stays stopped
	check(R.WATCHER_INTERVAL == nil, '#20: Dead Refresh.WATCHER_INTERVAL field trimmed')
	local lifecycleTickers = {}
	_G.C_Timer = {
		NewTicker = function(interval, fn)
			local h = { interval = interval, fn = fn, cancelled = false }
			function h:Cancel() self.cancelled = true end
			lifecycleTickers[#lifecycleTickers + 1] = h
			return h
		end,
	}
	pF3:Show()
	local lh1, lc1 = R.EnsureWatcher(function() tickCount = tickCount + 1 end, 60)
	check(lc1 == true and #lifecycleTickers == 1 and lifecycleTickers[1].cancelled == false and R._watcherTicker == lh1,
		'#15: Watcher starts while panel is shown')
	pF3:Hide()
	check(lifecycleTickers[1].cancelled == true and R._watcherTicker == nil,
		'#15: Panel OnHide stops active 60s watcher ticker')
	pF3:Show()
	check(#lifecycleTickers == 2 and lifecycleTickers[2].cancelled == false and R._watcherTicker == lifecycleTickers[2],
		'#15: Panel OnShow restarts 60s watcher ticker automatically')
	R.StopWatcher()
	pF3:Hide()
	pF3:Show()
	check(#lifecycleTickers == 2 and R._watcherTicker == nil,
		'#15: Explicit StopWatcher stays stopped across Hide/Show')

	-- 6. #18 Reduced Motion skips hover fade and scan spinner OnUpdate tickers
	local rmEnabled = true
	nsF3.Theme.AnimationsDisabled = function() return rmEnabled end
	pF3:Show()
	MerchantMasterAPI.IsScanning = function() return false end
	cF3:Update()
	cF3.button:Fire('OnEnter')
	check(cF3.button.scripts.OnUpdate == nil, '#18: Reduced Motion snaps hover fade without attaching OnUpdate')
	cF3.button:Fire('OnLeave')
	check(cF3.button.scripts.OnUpdate == nil, '#18: Reduced Motion snaps hover leave without attaching OnUpdate')
	cF3._spinAngle = 1.5
	MerchantMasterAPI.IsScanning = function() return true end
	cF3:Update()
	check(cF3.scanning == true and cF3.button.scripts.OnUpdate == nil and (cF3._spinAngle or 0) == 0,
		'#18: Reduced Motion jumps scanning state without spinner OnUpdate and resets rotation to 0')
	MerchantMasterAPI.IsScanning = function() return false end
	rmEnabled = false
	nsF3.Theme.AnimationsDisabled = nil
	cF3:Update()

	-- 7. Stale-at-login & post-reload unchanged snapshot loop protection
	do
		local snapTs75 = now - 75 * 60
		local staleMeta = { updatedAt = snapTs75, source = 'blizzard' }
		-- 7a. Stale snapshot already on disk at login -> staleForReload=false, diskStale=true, reason='loaded_already_stale'
		local stLogin = R.GetSnapshotReloadStatus(staleMeta, now, nil, now, nil)
		check(stLogin.staleForReload == false and stLogin.diskStale == true
			and stLogin.ageMinutes == 75 and stLogin.nextExpectedIn == 900
			and stLogin.reason == 'loaded_already_stale',
			'stale-at-login snapshot suppresses reload loop (diskStale=true, reason=loaded_already_stale, retry=900s)')

		-- Before retryInterval (14m59s later): still suppressed
		local stWait = R.GetSnapshotReloadStatus(staleMeta, now + 899, nil, now, nil)
		check(stWait.staleForReload == false and stWait.diskStale == true
			and stWait.nextExpectedIn == 1 and stWait.reason == 'loaded_already_stale',
			'stale-at-login stays suppressed until full 15m retryInterval elapses')

		-- After retryInterval (15m later): re-alerts
		local stRetry = R.GetSnapshotReloadStatus(staleMeta, now + 900, nil, now, nil)
		check(stRetry.staleForReload == true and stRetry.diskStale == false
			and stRetry.nextExpectedIn == 0 and stRetry.reason == 'hourly_snapshot_stale',
			'stale-at-login re-alerts after 15m retryInterval passes in-session')

		-- Respects ns.snapshotSystem.intervalMin when > 15m
		nsF3.snapshotSystem = { intervalMin = 20 }
		local stCustomInt = R.GetSnapshotReloadStatus(staleMeta, now + 1199, nil, now, nil)
		check(stCustomInt.staleForReload == false and stCustomInt.diskStale == true and stCustomInt.nextExpectedIn == 1,
			'stale-at-login honors snapshotSystem.intervalMin=20 (1200s)')
		local stCustomDue = R.GetSnapshotReloadStatus(staleMeta, now + 1200, nil, now, nil)
		check(stCustomDue.staleForReload == true, 'stale-at-login re-alerts at custom 20m boundary')
		nsF3.snapshotSystem = nil

		-- 7b. Controller Update() with stale-at-login snapshot: no blue cue, honest diskStale tooltip, plain click does not reload
		snapMetaVal = { updatedAt = snapTs75, source = 'blizzard' }
		nsF3._snapshotLoadedAt = now
		MerchantMasterDB = { ahPrices = { ['Normal-Horde'] = {} } }
		local reloadHits7 = 0
		local printed7 = {}
		_G.ReloadUI = function() reloadHits7 = reloadHits7 + 1 end
		_G.print = function(msg) printed7[#printed7 + 1] = tostring(msg) end
		_G.IsShiftKeyDown = function() return false end
		_G.InCombatLockdown = function() return false end
		_G.AuctionHouseFrame = nil
		cF3:Update()
		check(cF3.state.staleForReload == false and cF3.state.diskStale == true
			and cF3.state.reloadReason == 'loaded_already_stale' and cF3.state.reloadCue == nil,
			'controller exposes diskStale=true, staleForReload=false, reloadCue=nil for stale-at-login snapshot')
		cF3.button:Fire('OnEnter')
		local tipDisk = table.concat(GameTooltip.lines or {}, '\n')
		check(tipDisk:find('Snap 75m (stale on disk)', 1, true) ~= nil
			and tipDisk:find('MerchantMaster Sync App', 1, true) ~= nil
			and tipDisk:find('Fresh snapshot ready', 1, true) == nil,
			'diskStale tooltip explains stale disk file & Sync App without misleading Fresh snapshot ready')
		cF3.button:Fire('OnLeave')

		-- Plain Left-click does NOT reload-loop; Shift-click DOES call TrySafeReload and records _lastSnapshotReload
		cF3.button:Fire('OnClick')
		check(reloadHits7 == 0, 'plain Left-click on diskStale button does not trigger ReloadUI loop')
		_G.IsShiftKeyDown = function() return true end
		cF3.button:Fire('OnClick')
		check(reloadHits7 == 1, 'Shift-click on diskStale button still calls ReloadUI')
		check(type(MerchantMasterDB._lastSnapshotReload) == 'table'
			and MerchantMasterDB._lastSnapshotReload.at == now
			and MerchantMasterDB._lastSnapshotReload.econ == 'Normal-Horde'
			and MerchantMasterDB._lastSnapshotReload.snapAt == snapTs75,
			'TrySafeReload persists _lastSnapshotReload { at, econ, snapAt } before ReloadUI')

		-- 7c. Post-reload with unchanged snapshot: reason='reload_unchanged', 30m cooldown, one-time chat notice fires once
		now = now + 5
		nsF3._snapshotLoadedAt = now
		R._unchangedReloadNotified = nil
		printed7 = {}
		cF3:Update()
		check(cF3.state.staleForReload == false and cF3.state.diskStale == true
			and cF3.state.reloadReason == 'reload_unchanged',
			'post-reload unchanged snapshot sets reloadReason=reload_unchanged and staleForReload=false')
		check(#printed7 == 1
			and printed7[1]:find('Reload complete, but SnapshotData.lua on disk is still 75m old', 1, true) ~= nil
			and printed7[1]:find('MerchantMaster Sync App is running', 1, true) ~= nil,
			'post-reload unchanged snapshot prints one-time chat notice, got: ' .. tostring(printed7[1]))
		-- Second Update() must NOT duplicate the notice
		cF3:Update()
		check(#printed7 == 1, 'post-reload unchanged chat notice fires strictly once per session')

		-- 30m backoff for reload_unchanged (1800s)
		local stUnchg15 = R.GetSnapshotReloadStatus(snapMetaVal, now + 900, nil, now, MerchantMasterDB._lastSnapshotReload)
		check(stUnchg15.staleForReload == false and stUnchg15.diskStale == true
			and stUnchg15.reason == 'reload_unchanged' and stUnchg15.nextExpectedIn == 900,
			'reload_unchanged suppresses re-alert for full 30m (1800s)')
		local stUnchg30 = R.GetSnapshotReloadStatus(snapMetaVal, now + 1800, nil, now, MerchantMasterDB._lastSnapshotReload)
		check(stUnchg30.staleForReload == true and stUnchg30.diskStale == false,
			'reload_unchanged re-alerts after 30m (1800s)')

		-- Newer snapshot after reload clears _lastSnapshotReload
		snapMetaVal = { updatedAt = now - 60, source = 'blizzard' }
		cF3:Update()
		check(MerchantMasterDB._lastSnapshotReload == nil and cF3.state.staleForReload == false and cF3.state.diskStale == false,
			'newer snapshot clears _lastSnapshotReload and restores fresh state')

		-- 7d. Secret intervalMin and secret lastReloadRec fields fall back safely without throwing
		local secretVals = {}
		local secretNum = 42
		local secretEcon = 'Secret-Econ-Token'
		local origIsSecret = _G.issecretvalue
		_G.issecretvalue = function(v) return secretVals[v] == true end
		secretVals[secretNum] = true
		nsF3.snapshotSystem = { intervalMin = secretNum }
		local stSecInt = R.GetSnapshotReloadStatus(staleMeta, now, nil, now, nil)
		check(stSecInt.staleForReload == false and stSecInt.diskStale == true
			and stSecInt.nextExpectedIn == 900 and stSecInt.reason == 'loaded_already_stale',
			'secret snapshotSystem.intervalMin safely falls back to 15m (900s), got ' .. tostring(stSecInt.nextExpectedIn))
		nsF3.snapshotSystem = nil

		secretVals[secretEcon] = true
		MerchantMasterDB._lastSnapshotReload = { at = now, econ = secretEcon, snapAt = snapTs75 }
		snapMetaVal = { updatedAt = snapTs75, source = 'blizzard' }
		nsF3._snapshotLoadedAt = now
		cF3:Update()
		check(cF3.state.diskStale == true and cF3.state.reloadReason == 'loaded_already_stale',
			'secret lastReloadRec.econ safely ignored without throwing or applying reload_unchanged')
		local stSecRec = R.GetSnapshotReloadStatus(staleMeta, now + 5, nil, now + 5, { at = secretNum, snapAt = secretNum })
		check(stSecRec.diskStale == true and stSecRec.reason == 'loaded_already_stale' and stSecRec.nextExpectedIn == 900,
			'secret lastReloadRec.at/snapAt safely ignored without throwing')
		_G.issecretvalue = origIsSecret

		-- 7e. Fresh manual /mm reload earlier (<65m) does NOT stretch a later offline gap from 15m to 30m
		local freshReloadRec = { at = snapTs75 + 600, econ = 'Normal-Horde', snapAt = snapTs75 }
		local stAfterFreshReload = R.GetSnapshotReloadStatus(staleMeta, now, nil, now, freshReloadRec)
		check(stAfterFreshReload.staleForReload == false and stAfterFreshReload.diskStale == true
			and stAfterFreshReload.reason == 'loaded_already_stale' and stAfterFreshReload.nextExpectedIn == 900,
			'fresh reload earlier does not stretch later stale-at-login backoff from 15m to 30m, got ' .. tostring(stAfterFreshReload.reason) .. '/' .. tostring(stAfterFreshReload.nextExpectedIn))

		-- 7f. Controller Update() passes active economy key to ns.GetSnapshotLoadedAt(key)
		local passedEconKey = nil
		nsF3.GetSnapshotLoadedAt = function(ek)
			passedEconKey = ek
			return now
		end
		MerchantMasterDB._lastSnapshotReload = nil
		nsF3._snapshotLoadedAt = nil
		cF3:Update()
		check(passedEconKey == 'Normal-Horde' and cF3.state.diskStale == true and cF3.state.reloadReason == 'loaded_already_stale',
			'controller Update() passes active economy key to ns.GetSnapshotLoadedAt(key), got ' .. tostring(passedEconKey))
		nsF3.GetSnapshotLoadedAt = nil

		nsF3._snapshotLoadedAt = nil
		R._unchangedReloadNotified = nil
	end

	-- Restore globals
	now = origNow
	_G.IsShiftKeyDown = origShift
	_G.InCombatLockdown = origCombat
	_G.ReloadUI = origReload
	_G.print = origPrint
	_G.C_Timer = origTimer
	_G.MerchantMasterAPI = origApi
	_G.MerchantMasterDB = origDB
end

-- UI-028: panel OnHide skips c:Update() and Refresh.Create uses Theme.RegisterWidget instead of OnModeChanged+OnSkinChanged
do
	local econQueries = 0
	local regWidget, regFn, regHost = nil, nil, nil
	local modeHooks, skinHooks = 0, 0
	local ns28 = {
		CurrentEconomyInfo = function()
			econQueries = econQueries + 1
			return { effectiveKey = 'A' }
		end,
		Theme = {
			ASSETS = { icon_close = 'close', icon_refresh = 'refresh' },
			CreatePlateButton = ns.Theme.CreatePlateButton,
			RegisterWidget = function(w, fn, host)
				regWidget, regFn, regHost = w, fn, host
			end,
			OnModeChanged = function() modeHooks = modeHooks + 1 end,
			OnSkinChanged = function() skinHooks = skinHooks + 1 end,
		},
	}
	assert(loadfile(F.addon .. 'UI_AHRefresh.lua'))('MerchantMaster', ns28)
	local p28 = F.widget(UIParent)
	p28:Show()
	local c28 = ns28.AHRefresh.Create(p28, F.widget(p28))
	check(regWidget == c28 and type(regFn) == 'function' and regHost == p28,
		'UI-028: AHRefresh.Create registers controller with panel host via Theme.RegisterWidget')
	check(modeHooks == 0 and skinHooks == 0,
		'UI-028: AHRefresh.Create does not double-subscribe to OnModeChanged / OnSkinChanged')
	econQueries = 0
	p28:Hide()
	check(econQueries == 0,
		'UI-028: panel OnHide does not execute full c:Update() economy query (got ' .. tostring(econQueries) .. ')')
	-- Simulate Theme OnShow flush firing right before AHRefresh OnShow -> single Update total
	econQueries = 0
	p28.shown = true
	regFn()
	p28:Fire('OnShow')
	check(econQueries == 1,
		'UI-028: deferred Theme OnShow flush + panel OnShow runs Update strictly once (got ' .. tostring(econQueries) .. ')')
end

-- UI-094: combat capsule layout deferral + activeColors from Theme.GetActivePalette + merged staleForReload tooltip
do
	local origCombat94 = _G.InCombatLockdown
	local origHook94 = _G.hooksecurefunc
	local inCombat94 = true
	_G.InCombatLockdown = function() return inCombat94 end
	local hookedFns = 0
	_G.hooksecurefunc = function(_, name)
		if name == 'updateScanChrome' then hookedFns = hookedFns + 1 end
	end
	local pal94 = {
		mode = 'dark',
		skin = 'goblin',
		accentRed = { 0.99, 0.41, 0.42 },
		accentOrange = { 0.98, 0.65, 0.21 },
		accentGreen = { 0.25, 0.88, 0.40 },
		accentBlue = { 0.20, 0.65, 1.0 },
		text = { 0.95, 0.95, 0.95 },
	}
	local now94 = 3000000
	local origTime94 = _G.time
	_G.time = function() return now94 end
	local ns94 = {
		CurrentEconomyInfo = function() return { effectiveKey = 'Normal-Horde', isActive = false } end,
		HasSnapshots = function() return false end,
		HasSnapshotExtension = function() return true end,
		Pricing = {
			GetSnapshotMeta = function() return { updatedAt = now94 - 66 * 60, source = 'blizzard' } end,
		},
		Theme = {
			ASSETS = { icon_close = 'close', icon_refresh = 'refresh' },
			CreatePlateButton = ns.Theme.CreatePlateButton,
			GetMode = function() return 'dark' end,
			GetActivePalette = function() return pal94 end,
		},
	}
	assert(loadfile(F.addon .. 'UI_AHRefresh.lua'))('MerchantMaster', ns94)
	local p94 = F.widget(UIParent); p94:Show()
	local cap94 = F.widget(p94); cap94:SetWidth(180)
	local vdiv94 = F.widget(cap94)
	local econ94 = F.widget(cap94); econ94:SetText('Normal')
	local sync94 = F.widget(cap94); sync94:SetText('Never scanned')
	local syncCalls94 = 0
	function sync94:ClearAllPoints() end
	function sync94:SetPoint() syncCalls94 = syncCalls94 + 1 end
	local c94 = ns94.AHRefresh.Create(p94, nil)
	c94.button.parent = cap94
	function c94.button:GetParent() return cap94 end
	ns94.app = {
		lotScanTotal = 0,
		updateScanChrome = function() end,
		ui = {
			statusCapsule = cap94,
			statusVDiv = vdiv94,
			statusEconFs = econ94,
			statusSyncFs = sync94,
		},
	}
	-- Trigger initial Update in combat -> sets _capsuleLayoutDirty without hooking/laying out
	c94._lastVisSig = nil
	c94:Update()
	check(c94._capsuleLayoutDirty == true and hookedFns == 0 and syncCalls94 == 0,
		'UI-094: syncStatusCapsuleLayout sets _capsuleLayoutDirty=true when bailing on inCombat()')
	-- Leave combat and run Update with identical visSig -> flushes layout & hooks updateScanChrome
	inCombat94 = false
	c94:Update()
	check(c94._capsuleLayoutDirty == false and hookedFns == 1 and syncCalls94 > 0,
		'UI-094: Next out-of-combat Update() flushes _capsuleLayoutDirty even when visSig is unchanged')

	-- activeColors() pulls pal.accentRed from Theme.GetActivePalette()
	local vr, vg, vb = nil, nil, nil
	function c94.icon:SetVertexColor(r, g, b) vr, vg, vb = r, g, b end
	c94.ahNotOpen = true
	c94._lastVisSig = nil
	c94:Update()
	check(vr and math.abs(vr - 0.99) < 0.001 and math.abs(vg - 0.41) < 0.001,
		'UI-094: activeColors() reads pal.accentRed from Theme.GetActivePalette()')
	c94.ahNotOpen = false

	-- staleForReload tooltip merges duplicate reload lines (no redundant 'Hourly snapshot on disk may be newer')
	c94._lastVisSig = nil
	c94:Update()
	c94.button:Fire('OnEnter')
	local tip94 = table.concat(GameTooltip.lines or {}, '\n')
	check(tip94:find('Fresh snapshot ready (66m old)', 1, true) ~= nil
		and tip94:find('Hourly snapshot on disk may be newer', 1, true) == nil,
		'UI-094: staleForReload tooltip emits single merged reload prompt without duplicate orange lines')
	c94.button:Fire('OnLeave')

	_G.InCombatLockdown = origCombat94
	_G.hooksecurefunc = origHook94
	_G.time = origTime94
end

print('WP5 freshness: '..F.count..' assertions, 0 failures')
