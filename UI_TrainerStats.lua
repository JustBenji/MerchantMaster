-- Selected profession recipe economics, using the same evaluator as the Super List.
local _, ns = ...
local UI = {}; ns.TrainerStats = UI
local open, pending, getContext, invalidatePending, lastAnchor
local openEventsActive = false
local OPEN_EVENTS = {
    "TRAINER_UPDATE",
    "TRAINER_CLOSED",
    "NEW_RECIPE_LEARNED",
    "SKILL_LINES_CHANGED",
    "SPELLS_CHANGED",
    "TRADE_SKILL_UPDATE",
    "TRAINER_SERVICE_INFO_NAME_UPDATE",
}
local function setOpenEvents(enable)
    local want = (enable == true)
    if openEventsActive == want then return end
    local ev = UI.events
    if not ev then return end
    openEventsActive = want
    local fn = want and ev.RegisterEvent or ev.UnregisterEvent
    if type(fn) ~= "function" then return end
    for i = 1, #OPEN_EVENTS do
        pcall(fn, ev, OPEN_EVENTS[i])
    end
end
local defaultContext = {}
local WIDTH, HEIGHT, GAP = 268, 312, 8
local function readable(v)
    return not (issecretvalue and issecretvalue(v)) and not (type(v)=="table" and issecrettable and issecrettable(v))
end
local function text(v) if readable(v) and type(v)=="string" then return v end end
local function tableValue(v) if readable(v) and type(v)=="table" then return v end end
local function number(v)
    if readable(v) and type(v)=="number" and v==v and v>-math.huge and v<math.huge then return v end
end
local function read(fn,...)
    if type(fn)~="function" then return nil end
    local ok,value=pcall(fn,...); if ok then return value end
end
local function money(v,signed)
    v=number(v); if not v then return "n/a" end
    if type(ns.FormatMoneyCompact)=='function' then return ns.FormatMoneyCompact(v,signed,"table_leveling") end
    local amount=math.floor(math.abs(v)+0.5)
    local sign = v<0 and "-" or ((signed and v>0) and "+" or "")
    return string.format("%s%dg %ds %dc",sign,math.floor(amount/10000),math.floor(amount/100)%100,amount%100)
end
local function getPalette()
    local T = ns.Theme
    local active = T and T.GetActivePalette and T.GetActivePalette()
    if active then return active end
    if T and T.PALETTES and T.GetMode then
        return T.PALETTES[T.GetMode()] or T.PALETTES.dark
    end
    return nil
end

local function resolveFallbackFont(weight)
    local T = ns.Theme
    if type(T) == "table" then
        if type(T.ResolveFontPath) == "function" then
            return T.ResolveFontPath(weight)
        end
        if type(T.FONTS) == "table" then
            local wantBold = (weight == "semibold" or weight == "bold" or weight == "heavy")
            return (wantBold and T.FONTS.semibold) or T.FONTS.regular or T.FONTS.fallback
        end
    end
    return STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF"
end

local function applyFont(fs, size, weight, flags)
    if type(fs) ~= "table" then return end
    local T = ns.Theme
    if T and T.ApplyFont then
        T.ApplyFont(fs, size, weight, flags)
        return
    end
    if fs.SetFont then
        local target = resolveFallbackFont(weight)
        local sz = tonumber(size) or 12
        local fl = flags or ""
        local ok = fs:SetFont(target, sz, fl)
        local loaded = fs.GetFont and select(1, fs:GetFont())
        if ok == false or (ok == nil and loaded ~= target) then
            fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF", sz, fl)
        end
    end
    if fs.SetShadowOffset then fs:SetShadowOffset(0, 0) end
    if fs.SetShadowColor then fs:SetShadowColor(0, 0, 0, 0) end
end

local function applyTheme()
    local frame = UI.frame
    if not frame then return end
    local pal = getPalette()
    if not pal then
        if frame._mmFallbackFill and frame._mmFallbackFill.SetColorTexture then
            frame._mmFallbackFill:SetColorTexture(0.173, 0.173, 0.180, 0.98)
        end
        return
    end
    if frame._mmGlass then
        local bg = pal.cardBg or pal.winBg or { 0.173, 0.173, 0.180, 0.98 }
        if frame._mmGlass.SetFill then
            frame._mmGlass:SetFill(bg)
        elseif frame._mmGlass.fill and frame._mmGlass.fill.SetColor then
            frame._mmGlass.fill:SetColor(bg[1], bg[2], bg[3], bg[4] or 0.98)
        end
        local stroke = pal.borderStrong or pal.separator
        if stroke and frame._mmGlass.SetStroke then
            frame._mmGlass:SetStroke(stroke)
        end
    end
    if UI.hdrSep and UI.hdrSep.SetColorTexture and pal.separator then
        UI.hdrSep:SetColorTexture(pal.separator[1], pal.separator[2], pal.separator[3], (pal.separator[4] or 0.45) * 0.65)
    end
    if UI.title and UI.title.SetTextColor and pal.text then
        UI.title:SetTextColor(pal.text[1], pal.text[2], pal.text[3], 1)
    end
    if UI.body and UI.body.SetTextColor and pal.textSecondary then
        UI.body:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], 1)
    end
    if UI.subTitle and UI.subTitle.SetTextColor and pal.textMuted then
        UI.subTitle:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], 1)
    end
end

function UI.Clear()
    UI.service,UI.stats=nil,nil
    if UI.frame then
        UI.title:SetText("")
        UI.body:SetText("")
        if UI.learnPill and UI.learnPill.frame and UI.learnPill.frame.Hide then UI.learnPill.frame:Hide() end
        if UI.costPill and UI.costPill.frame and UI.costPill.frame.Hide then UI.costPill.frame:Hide() end
        UI.frame:Hide()
    end
end
local function closed()
    open=false;pending=nil;invalidatePending=nil;lastAnchor=nil;setOpenEvents(false);UI.Clear()
end
local function getIsShownMethod(f) return f.IsShown end
local function getAlphaMethod(f) return f.GetAlpha end
local function getStrataMethod(f) return f.GetFrameStrata end
local function isFrameShown(f)
    if f==nil or not readable(f) then return false end
    local okFn,fn=pcall(getIsShownMethod,f)
    if not okFn or type(fn)~="function" then return false end
    local shown=read(fn,f)
    return readable(shown) and (shown and true or false)
end
local function isDockCandidate(other,parent,frame)
    if other==nil or not readable(other) or rawequal(other,parent) or rawequal(other,frame) then return false end
    if not isFrameShown(other) then return false end
    local okA,alphaFn=pcall(getAlphaMethod,other)
    if okA and type(alphaFn)=="function" then
        local a=number(read(alphaFn,other))
        if a~=nil and a<=0 then return false end
    end
    local okS,strataFn=pcall(getStrataMethod,other)
    if okS and type(strataFn)=="function" then
        local s=text(read(strataFn,other))
        if s=="BACKGROUND" or s=="LOW" then return false end
    end
    return true
end
local function getChildrenList(r) return {r:GetChildren()} end
local function bounds(frame)
    if not frame or not frame.GetLeft or not frame.GetEffectiveScale then return end
    local left,right=number(read(frame.GetLeft,frame)),number(read(frame.GetRight,frame))
    local top,bottom=number(read(frame.GetTop,frame)),number(read(frame.GetBottom,frame))
    local scale=number(read(frame.GetEffectiveScale,frame))
    if left and right and top and bottom and scale and scale>0 then return left*scale,right*scale,top*scale,bottom*scale end
end
local function anchor()
    local frame,parent=UI.frame,ClassTrainerFrame
    local left,right,top,_=bounds(parent)
    local screenLeft,screenRight=bounds(UIParent)
    local scale=number(read(frame.GetEffectiveScale,frame)) or 1
    local cardH=number(read(frame.GetHeight,frame)) or number(UI.height) or HEIGHT
    if cardH<HEIGHT then cardH=HEIGHT end
    local uiKidsFn=UIParent and readable(UIParent) and UIParent.GetChildren or nil
    local pKidsFn=parent and readable(parent) and parent.GetChildren or nil
    local prev=lastAnchor
    if prev and prev.parent==parent and prev.left==left and prev.right==right and prev.top==top
        and prev.screenLeft==screenLeft and prev.screenRight==screenRight
        and prev.scale==scale and prev.cardH==cardH
        and prev.uiKidsFn==uiKidsFn and prev.pKidsFn==pKidsFn then
        return
    end
    local width,height,gap=WIDTH*scale,cardH*scale,GAP*scale
    local candidateBounds
    local function collectCandidateBounds()
        if candidateBounds then return candidateBounds end
        candidateBounds={}
        local roots={UIParent,parent}
        for ri=1,2 do
            local root=roots[ri]
            if root and readable(root) and type(root.GetChildren)=="function" then
                local okKids,kids=pcall(getChildrenList,root)
                if okKids and type(kids)=="table" then
                    for i=1,#kids do
                        local other=kids[i]
                        if isDockCandidate(other,parent,frame) then
                            local l,r,t,b=bounds(other)
                            -- UIParent has full-screen layout containers, not just visible docks.
                            if l and not (l<=left and r>=right) then
                                local n=#candidateBounds
                                candidateBounds[n+1]=l
                                candidateBounds[n+2]=r
                                candidateBounds[n+3]=t
                                candidateBounds[n+4]=b
                            end
                        end
                    end
                end
            end
        end
        return candidateBounds
    end
    local function occupied(x1,x2)
        local list=collectCandidateBounds()
        local minT=top-height
        for i=1,#list,4 do
            if list[i]<x2 and list[i+1]>x1 and list[i+3]<top and list[i+2]>minT then return true end
        end
        return false
    end
    frame:ClearAllPoints()
    if left and screenLeft then
        if right+gap+width<=screenRight and not occupied(right+gap,right+gap+width) then
            frame:SetPoint("TOPLEFT",parent,"TOPRIGHT",GAP,-24)
        elseif left-gap-width>=screenLeft and not occupied(left-gap-width,left-gap) then
            frame:SetPoint("TOPRIGHT",parent,"TOPLEFT",-GAP,-24)
        else frame:SetPoint("TOPLEFT",parent,"BOTTOMLEFT",0,-GAP) end
    else frame:SetPoint("TOPLEFT",parent,"TOPRIGHT",GAP,-24) end
    lastAnchor={
        parent=parent,left=left,right=right,top=top,
        screenLeft=screenLeft,screenRight=screenRight,
        scale=scale,cardH=cardH,uiKidsFn=uiKidsFn,pKidsFn=pKidsFn,
    }
end
local function render(service,stats)
    local velocity=number(stats.salesPerDay)
    local scope=text(stats.salesScope)
    local window=number(stats.salesWindowDays)
    local sales="n/a (unknown)"
    if velocity and velocity>=0 then
        sales=string.format("%.2f",velocity) .. " (" .. (scope or "Unknown")
        local hours=number(stats.salesWindowHours) or (window and window*24) or nil
        if hours and hours>0 and hours<24 then
            sales=sales .. string.format(", %dh",math.max(1,math.floor(hours+0.5)))
        elseif window and window>0 then
            sales=sales .. string.format(", %dd",math.max(1,math.floor(window+0.5)))
        end
        sales=sales .. ")"
    end
    local demand=tableValue(stats.demand)
    local heat=demand and (text(demand.heatShort) or text(demand.label) or text(demand.tierKey)) or "n/a"
    local lines={"Profit / output: " .. money(stats.profit),"Craft cost / output: " .. money(stats.craftCost),
        "AH / output: " .. money(stats.unitAH),"Sales/day: " .. sales,"Heat: " .. heat}
    if number(stats.turnoverPerDay) then lines[#lines+1]="Turnover/day: " .. money(stats.turnoverPerDay) end
    local bis=tableValue(stats.bisInfo)
    if bis and readable(bis.hasEval) and bis.hasEval and text(bis.cellText) and bis.cellText~="" then
        lines[#lines+1]="Best in class: " .. bis.cellText
    end
    if number(stats.ownedOutputQty) then lines[#lines+1]="Owned output: " .. tostring(stats.ownedOutputQty) end
    local cost,profit=number(service.cost),number(stats.profit)
    if cost and cost>0 and profit and profit>0 then
        local statsRec=tableValue(service.statsRecipe)
        local statsMade=number(stats.numMade)
        local recMade=statsRec and number(statsRec.numMade) or nil
        local numMade=math.max(1,(statsMade and statsMade>0 and statsMade) or (recMade and recMade>0 and recMade) or 1)
        local profitPerCraft=profit*numMade
        lines[#lines+1]="Payback: " .. math.ceil(cost/profitPerCraft) .. " crafts"
    end
    lines[#lines+1]="";lines[#lines+1]="Learning cost: " .. ((cost and cost>=0) and money(cost) or "n/a")
    local note
    if not number(stats.outputItemID) then note="No sellable item output"
    elseif readable(stats.sellable) and stats.sellable==false then note="Output is not tradeable"
    elseif not number(stats.unitAH) then note="Market data unavailable"
    elseif not number(stats.craftCost) then note="Reagent prices unavailable" end
    if note then lines[#lines+1]="";lines[#lines+1]=note end
    UI.title:SetText(text(service.statsRecipe.name) or text(service.name) or "Recipe economics")
    UI.body:SetText(table.concat(lines,"\n"))
    local st = text(service.category) or text(service.status)
    if not st and type(GetTrainerServiceInfo) == "function" then
        local idx = number(read(GetTrainerSelectionIndex))
        if idx then
            local ok, _, _, sType = pcall(GetTrainerServiceInfo, idx)
            if ok then st = text(sType) end
        end
    end
    if UI.learnPill and UI.learnPill.SetVariant then
        if st == "used" then
            UI.learnPill.SetVariant("info", "Learned")
        elseif st == "unavailable" then
            UI.learnPill.SetVariant("danger", "Locked")
        else
            UI.learnPill.SetVariant("positive", "Learnable")
        end
        if UI.learnPill.frame and UI.learnPill.frame.Show then UI.learnPill.frame:Show() end
    end
    local costWrapped = false
    if UI.costPill and UI.costPill.SetVariant then
        if st == "used" then
            if UI.costPill.frame and UI.costPill.frame.Hide then UI.costPill.frame:Hide() end
        else
            local c = number(service.cost)
            local costLbl, cVar
            if c == nil or c < 0 then
                costLbl = "Cost: n/a"
                cVar = "neutral"
            elseif c > 0 then
                costLbl = "Cost: " .. money(c)
                cVar = "warning"
            else
                costLbl = "Cost: Free"
                cVar = "neutral"
            end
            UI.costPill.SetVariant(cVar, costLbl)
            local cf = UI.costPill.frame
            local lf = UI.learnPill and UI.learnPill.frame
            if cf then
                local maxInner = WIDTH - 28
                local lw = (lf and lf.GetWidth and number(read(lf.GetWidth, lf))) or 0
                local cw = (cf.GetWidth and number(read(cf.GetWidth, cf))) or 0
                if cf.ClearAllPoints and cf.SetPoint then
                    cf:ClearAllPoints()
                    if lf and lw > 0 and cw > 0 and (lw + 6 + cw) > maxInner then
                        cf:SetPoint("TOPLEFT", lf, "BOTTOMLEFT", 0, -4)
                        costWrapped = true
                    elseif lf then
                        cf:SetPoint("LEFT", lf, "RIGHT", 6, 0)
                    else
                        cf:SetPoint("TOPLEFT", UI.title, "BOTTOMLEFT", 0, -6)
                    end
                end
                if cw > maxInner and cf.SetWidth then cf:SetWidth(maxInner) end
                if cf.Show then cf:Show() end
            end
        end
    end
    local anchorEl = UI.title
    if costWrapped and UI.costPill and UI.costPill.frame then
        anchorEl = UI.costPill.frame
    elseif UI.learnPill and UI.learnPill.frame then
        anchorEl = UI.learnPill.frame
    elseif UI.costPill and UI.costPill.frame and st ~= "used" then
        anchorEl = UI.costPill.frame
    end
    if UI.hdrSep and UI.hdrSep.ClearAllPoints and UI.hdrSep.SetPoint then
        UI.hdrSep:ClearAllPoints()
        UI.hdrSep:SetPoint("TOPLEFT", anchorEl, "BOTTOMLEFT", 0, -8)
        UI.hdrSep:SetPoint("RIGHT", UI.frame, "RIGHT", -14, 0)
    end
    if UI.body and UI.body.ClearAllPoints and UI.body.SetPoint then
        UI.body:ClearAllPoints()
        if UI.hdrSep then
            UI.body:SetPoint("TOPLEFT", UI.hdrSep, "BOTTOMLEFT", 0, -8)
        else
            UI.body:SetPoint("TOPLEFT", anchorEl, "BOTTOMLEFT", 0, -10)
        end
    end
    local titleH = (UI.title and UI.title.GetStringHeight and number(read(UI.title.GetStringHeight, UI.title))) or 18
    if titleH < 16 then titleH = 16 end
    local pillsH = (UI.learnPill and UI.learnPill.frame) and (costWrapped and 54 or 28) or 0
    local bodyH = (UI.body and UI.body.GetStringHeight and number(read(UI.body.GetStringHeight, UI.body))) or (#lines * 14)
    local dynH = math.max(HEIGHT, math.ceil(27 + titleH + pillsH + 18 + bodyH + 16))
    UI.height = dynH
    if UI.frame and UI.frame.SetHeight then
        UI.frame:SetHeight(dynH)
    end
end
function UI.Refresh()
    if not UI.frame or not open or not ClassTrainerFrame:IsShown() then UI.Clear(); return end
    local services,stats=ns.TrainerServices,ns.RecipeStats
    if not services or not services.Resolve or not stats or not stats.Get then UI.Clear(); return end
    if services.IsScanning and services.IsScanning() then UI.Clear(); return end
    local trade=read(IsTradeskillTrainer)
    if not readable(trade) or not (trade==true or trade==1) then UI.Clear(); return end
    local selected=number(read(GetTrainerSelectionIndex))
    if not selected or selected<1 or selected~=math.floor(selected) then UI.Clear(); return end
    local service=tableValue(read(services.Resolve,selected))
    if not service or not tableValue(service.statsRecipe) then UI.Clear(); return end
    local context=defaultContext
    if getContext then
        context=tableValue(read(getContext))
        if not context then UI.Clear(); return end
    end
    local row=tableValue(read(stats.Get,service.statsRecipe,context))
    if not row then UI.Clear(); return end
    UI.frame:Show()
    render(service,row)
    UI.service,UI.stats=service,row
    anchor()
end
local function queue()
    if pending or not open then return end
    local token={};pending=token
    local function finish()
        if pending~=token then return end
        pending=nil
        if invalidatePending and ns.RecipeStats and ns.RecipeStats.Invalidate then ns.RecipeStats.Invalidate('skills') end
        invalidatePending=nil;UI.Refresh()
    end
    if C_Timer and type(C_Timer.After)=="function" then C_Timer.After(0,finish) else finish() end
end
local function attach()
    if UI.frame or not ClassTrainerFrame then return end
    local frame=CreateFrame("Frame",nil,ClassTrainerFrame)
    UI.frame=frame;frame:SetSize(WIDTH,HEIGHT);frame:SetClampedToScreen(true);frame:Hide()
    local T=ns.Theme
    local pal=getPalette()
    if T and T.NineApple and pal then
        local bg=pal.cardBg or pal.winBg or {0.173,0.173,0.180,0.98}
        local stroke=pal.borderStrong or pal.separator or false
        frame._mmGlass=T.NineApple(frame,"glass_r12",bg,stroke,{noSpecular=true})
    else
        local fill=frame:CreateTexture(nil,"BACKGROUND");fill:SetAllPoints()
        fill:SetColorTexture(0.173,0.173,0.180,0.98)
        frame._mmFallbackFill=fill
    end
    local subTitle=frame:CreateFontString(nil,"OVERLAY")
    applyFont(subTitle,11,"regular")
    if subTitle.SetPoint then subTitle:SetPoint("TOPLEFT",14,-12) end
    if subTitle.SetWidth then subTitle:SetWidth(WIDTH-28) end
    if subTitle.SetJustifyH then subTitle:SetJustifyH("LEFT") end
    if subTitle.SetText then subTitle:SetText("Recipe Economics") end
    UI.subTitle=subTitle

    local title=frame:CreateFontString(nil,"OVERLAY")
    applyFont(title,14,"semibold")
    title:SetPoint("TOPLEFT",14,-27);title:SetWidth(WIDTH-28);title:SetJustifyH("LEFT")
    if title.SetMaxLines then title:SetMaxLines(2) end
    local colors=T and T.COLORS
    local gold=(pal and pal.text) or (colors and colors.titleCream) or {1,1,1};title:SetTextColor(unpack(gold))

    if T and T.CreateBadgePill then
        local learnPill=T.CreateBadgePill(frame,"Learnable","positive")
        if learnPill and learnPill.frame then
            learnPill.frame:SetPoint("TOPLEFT",title,"BOTTOMLEFT",0,-6)
            learnPill.frame:Hide()
        end
        UI.learnPill=learnPill

        local costPill=T.CreateBadgePill(frame,"Cost: Free","warning")
        if costPill and costPill.frame then
            if learnPill and learnPill.frame then
                costPill.frame:SetPoint("LEFT",learnPill.frame,"RIGHT",6,0)
            else
                costPill.frame:SetPoint("TOPLEFT",title,"BOTTOMLEFT",0,-6)
            end
            costPill.frame:Hide()
        end
        UI.costPill=costPill
    end

    if pal and frame.CreateTexture then
        local sep=frame:CreateTexture(nil,"BORDER")
        local sepAnchor=(UI.learnPill and UI.learnPill.frame) or title
        if sep.SetPoint then sep:SetPoint("TOPLEFT",sepAnchor,"BOTTOMLEFT",0,-8); sep:SetPoint("RIGHT",frame,"RIGHT",-14,0) end
        if sep.SetHeight then sep:SetHeight(1) end
        if sep.SetColorTexture and pal.separator then
            sep:SetColorTexture(pal.separator[1],pal.separator[2],pal.separator[3],(pal.separator[4] or 0.45)*0.65)
        end
        UI.hdrSep=sep
    end

    local body=frame:CreateFontString(nil,"OVERLAY")
    applyFont(body,12,"regular")
    if UI.hdrSep then
        body:SetPoint("TOPLEFT",UI.hdrSep,"BOTTOMLEFT",0,-8)
    else
        body:SetPoint("TOPLEFT",(UI.learnPill and UI.learnPill.frame) or title,"BOTTOMLEFT",0,-10)
    end
    body:SetWidth(WIDTH-28);body:SetJustifyH("LEFT")
    body:SetTextColor(0.922,0.922,0.961)
    if T and T.AutoThemeText then T.AutoThemeText(body) end
    UI.title,UI.body=title,body
    if T and T.RegisterWidget then
        T.RegisterWidget(frame, applyTheme)
    elseif T and T.OnModeChanged then
        T.OnModeChanged(applyTheme)
    end
    if T and T.OnCurrencyChanged then
        T.OnCurrencyChanged(function()
            if UI.frame and UI.frame.IsShown and UI.frame:IsShown() then
                UI.Refresh()
            end
        end)
    end
    applyTheme()
    if UI.events and UI.events.UnregisterEvent then
        pcall(UI.events.UnregisterEvent, UI.events, "ADDON_LOADED")
    end
    if ClassTrainerFrame.HookScript then
        ClassTrainerFrame:HookScript("OnHide",closed)
        ClassTrainerFrame:HookScript("OnShow",function() open=true;setOpenEvents(true);queue() end)
    end
    if hooksecurefunc then
        if type(_G.ClassTrainerFrame_Update)=="function" then hooksecurefunc("ClassTrainerFrame_Update",queue) end
        for _,name in ipairs({"SelectTrainerService","ClassTrainer_SetSelection"}) do
            if type(_G[name])=="function" then hooksecurefunc(name,queue) end
        end
    end
    if open==nil then open=ClassTrainerFrame:IsShown() end
    if open then setOpenEvents(true); queue() end
end
function UI.Initialize(contextProvider)
    if UI.initialized then return end
    UI.initialized=true;getContext=contextProvider
    local events=CreateFrame("Frame");UI.events=events
    pcall(events.RegisterEvent,events,"ADDON_LOADED")
    pcall(events.RegisterEvent,events,"TRAINER_SHOW")
    events:SetScript("OnEvent",function(_,event,name)
        if event=="ADDON_LOADED" then
            if text(name)=="Blizzard_TrainerUI" then attach() end
        elseif event=="TRAINER_CLOSED" then closed()
        else
            if event=="TRAINER_SHOW" then open=true;setOpenEvents(true);attach() end
            -- The host already accepts skill/cost changes; display notifications add no version.
            if not (ns.app and ns.app.invalidateRecipeStats) and
                (event=='NEW_RECIPE_LEARNED' or event=='SKILL_LINES_CHANGED' or event=='SPELLS_CHANGED' or event=='TRADE_SKILL_UPDATE') then
                invalidatePending=true
            end
            if open then queue() end
        end
    end)
    attach()
end
