local S=((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local F=dofile(S..'wp5_fixture.lua'); local check=F.check; local now=10000; time=function() return now end
GameTooltip.owner=nil; GameTooltip.hidden=true
function GameTooltip:SetOwner(owner) self.owner=owner; self.lines={} end
function GameTooltip:GetOwner() return self.owner end
function GameTooltip:Show() self.hidden=false end
function GameTooltip:Hide() self.hidden=true end
local econ='A'; local scans={A={_scannedAt=9401},B={_scannedAt=8000}}
MerchantMasterDB={ahPrices=scans}; local clicks=0; MerchantMasterAPI={RefreshMarket=function() clicks=clicks+1; return false end}
local ns={CurrentEconomyInfo=function() return {effectiveKey=econ} end,Theme={ASSETS={icon_close='close',icon_refresh='refresh'},CreatePlateButton=function(p)
	local button=F.widget(p)
	function button:CreateTexture()
		local texture=F.widget(self)
		function texture:SetTexture(value) self.texture=value end
		function texture:GetTexture() return self.texture end
		function texture:SetVertexColor(...) self.color={...} end
		function texture:SetRotation(value) self.rotation=value end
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
check(c.state.status=='green' and c.button.scripts.OnUpdate,'immediate show update')
now=10001; c.button:Fire('OnUpdate',1); check(c.state.status=='orange','visible second boundary')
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
	local plateMaxAlpha,lastFillAlpha=0,nil
	local ns2={
		CurrentEconomyInfo=function() return {effectiveKey='A'} end,
		Theme={
			ASSETS={icon_close='close',icon_refresh='refresh'},
			CreatePlateButton=ns.Theme.CreatePlateButton,
			NineApple=function(btn,kind)
				local pl=F.widget(btn); pl.kind=kind; pl.alpha=0; pl.shown=false
				function pl:SetFill(r,g,b,a) lastFillAlpha=a end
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
	for _=1,3 do c2.button:Fire('OnUpdate',0.05) end
	local plate=c2.button._mmFreshnessPlate
	check(plate~=nil,'NineApple plate created')
	check(lastFillAlpha==1,'NineApple SetFill uses base alpha 1 so plate SetAlpha controls 0.16')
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

print('WP5 freshness: '..F.count..' assertions, 0 failures')
