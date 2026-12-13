local scratch = ((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./")
local addon = (((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../")
local COUNTS = dofile(scratch .. "catalog_counts.lua")
local toc=assert(io.open(addon .. "MerchantMaster.toc","r")); local tocEntries, tocCount = {}, 0
for line in toc:lines() do
    local entry=line:gsub("\r",""):match("^%s*([^#%s].-)%s*$")
    if entry then tocEntries[entry]=true; tocCount = tocCount + 1 end
end
toc:close()
assert(tocCount == COUNTS.tocFiles, "TOC entry count matches catalog_counts: " .. tostring(tocCount))
assert(tocEntries["RecipeStats.lua"] and tocEntries["SuperListModel.lua"], "SuperList TOC entries present")
local ns = dofile(scratch .. "host_fixture.lua")
local TOTAL_RECIPES = #ns.RecipeStats.GetCatalog()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function eq(a, b, message) check(a == b, message .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
check(type(ns.BuildRecipeRow) == "function", "shared single-recipe evaluator exists")
assert(loadfile(addon .. "RecipeStats.lua"))("MerchantMaster", ns)
assert(loadfile(addon .. "SuperListModel.lua"))("MerchantMaster", ns)

-- Verify ns.BuildRecipeRows handles all filter options cleanly and returns 5 values.
for _, opts in ipairs({{}, {profFilter="alchemy"}, {merchantVendorOnly=true},
    {recipeSources={vendor=true, trainer=true}, knownRecipesOnly=true},
    {search="potion", applyAHCut=false}, {sourceFilter="gather"},
    {demandFilter="hot", craftableFilter="yes"}, {sellableFilter="no", bisOnly=true}}) do
    local rows, bestProfitRow, profitableCount, totalMatched, summary = ns.BuildRecipeRows(opts)
    check(type(rows) == "table", "BuildRecipeRows returns rows table")
    check(bestProfitRow == nil or type(bestProfitRow) == "table", "BuildRecipeRows returns optional bestProfitRow")
    check(type(profitableCount) == "number", "BuildRecipeRows returns numeric profitableCount")
    check(type(totalMatched) == "number", "BuildRecipeRows returns numeric totalMatched")
    check(type(summary) == "table", "BuildRecipeRows returns summary table")
end

local complete, progress = nil, 0
local timers = {}
local context = {profMap={}, repState={standing=4}, defer=function(fn) timers[#timers+1]=fn end}
local cancel = ns.SuperListModel.Start(context, function(rows, done, total)
    progress = progress + 1; eq(#rows, done, "progress count"); eq(total, TOTAL_RECIPES, "progress total")
end, function(rows) complete = rows end)
check(type(cancel)=="function", "build returns cancellation")
check(complete == nil, "build yields before completion")
while #timers > 0 do table.remove(timers, 1)() end
eq(#complete, TOTAL_RECIPES, "all recipes without learned professions")
check(progress > 1, "background construction is incremental")
local identities, outputs, duplicate = {}, {}, false
for _, row in ipairs(complete) do
    if row.sourceBucket=='merchant' and row.sourceCost.currencies[ns.FAVOR_CURRENCY_ID] then
        eq(row.sourceCost.copper,nil,'catalog camp Favor has no copper acquisition component')
    end
    check(not identities[row.key], "unique recipe key"); identities[row.key]=true
    eq(row.recipe.spellID, row.spellID, "spell identity")
    eq(row.outputItemID, row.recipe.outputItemID, "output identity")
    eq(row.requiredSkill, row.recipe.skill, "skill identity")
    if row.outputItemID then
        if outputs[row.outputItemID] then duplicate=true end
        outputs[row.outputItemID]=true
    end
end
check(duplicate, "duplicate outputs retained")
local called = false
local cancelContext = {profMap={}, repState={standing=4}, defer=context.defer}
local stop = ns.SuperListModel.Start(cancelContext, function() called=true end, function() called=true end)
stop(); while #timers > 0 do table.remove(timers, 1)() end
check(not called, "cancelled build cannot publish rows")
local ciScale=(os and os.getenv and (os.getenv("CI")=="true" or os.getenv("GITHUB_ACTIONS")=="true")) and 2.5 or 1.0
local originalProfiler=debugprofilestop
debugprofilestop=function() return os.clock()*1000 end
local coldContext={profMap={},repState={standing=4},defer=context.defer}
ns.RecipeStats.Invalidate("catalog")
collectgarbage("collect")
local began=os.clock(); local callbackMax=0
ns.SuperListModel.Start(coldContext,nil,function(rows) complete=rows end)
while #timers>0 do
    local callback=table.remove(timers,1); local before=os.clock(); callback()
    callbackMax=math.max(callbackMax,(os.clock()-before)*1000)
end
local coldMS=(os.clock()-began)*1000
began=os.clock(); ns.SuperListModel.FilterSort(complete); local sortMS=(os.clock()-began)*1000
print(string.format("WP3 MEASURE cold_ms=%.3f callback_max_ms=%.3f filter_sort_ms=%.3f",coldMS,callbackMax,sortMS))
check(callbackMax<=4.000001*ciScale,"build callback budget")
debugprofilestop=originalProfiler

-- Synthetic IDs isolate edge cases while keeping the real shared pricing evaluator.
local save = {}; for _, key in ipairs({"GetDailySold", "GetNumListed", "ComputeSmartCraftCost", "ResolveOutputSaleValuation"}) do save[key]=ns[key] end
ns.GetDailySold = function(id) if id == 80001 then return 14 elseif id == 80002 then return 0 end end
ns.GetNumListed = function() return 10 end
ns.ComputeSmartCraftCost = function(reagents, count) return 600/count, {}, "test premats" end
ns.ResolveOutputSaleValuation = function(id, listed, sellable, cost, cut)
    if not sellable then return {} end
    local price = id == 80001 and 1000 or (id == 80002 and 0 or nil)
    local value = price and price*(cut and .95 or 1)
    return {unitAH=price, ahValue=value, profit=value and value-cost}
end
local rec = {idx=90001, spellID=90001, name="WP3 synthetic", prof="alchemy", skill=20,
    outputItemID=80001, recipeItemID=81001, acqType="camp", source="camp", favorCost=3,
    sellable=true, numMade=2, reagents={},recipeVendorPrice=123456}
local ctx = {profMap={}, repState={standing=4}, ownedCounts={[80001]=8,[81001]=2}, favorCopper=25,
    trainerCosts={}, economy="Normal-Horde", charKey="Normal-Horde-Forever-Test", now=2000000}
local stats = ns.RecipeStats.Get(rec, ctx)
eq(stats.craftCost, 300, "craft cost per output")
eq(stats.profit, 650, "profit per output retains cut and excludes acquisition cost")
eq(stats.ownedOutputQty, 8, "Owned is output count")
eq(stats.ownedScrollQty, 2, "scroll ownership separate")
eq(stats.sourceCost.currencies[ns.FAVOR_CURRENCY_ID], 3, "actual Favor cost")
eq(stats.sourceCost.copper,nil,'generic recipe buy metadata cannot become a camp fee')
eq(stats.buyCostCopper, 75, "Favor copper equivalent")
eq(stats.buyCostEstimated, true, "Favor conversion labelled estimate")
eq(stats.salesPerDay, 14, "AH Snapshots fallback")
eq(stats.salesScope, "AH Snapshots (Est.)", "AH Snapshots scope")
eq(stats.turnoverPerDay, 14000, "estimated gross turnover")
eq(stats.sellerStatus, "unavailable", "unknown sellers distinct from zero")
eq(stats.wowheadURL, ns.GetRecipeWowheadURL(rec), "Wowhead scroll URL")
eq(ns.RecipeStats.Get(rec, ctx), stats, "same context cached")
ns.RecipeStats.Invalidate("prices")
check(ns.RecipeStats.Get(rec,ctx) ~= stats, "explicit invalidation rebuilds")
ctx.favorCopper=nil
local oldCrate=ns.BuildCrateRows
ns.BuildCrateRows=function() return {} end
eq(ns.RecipeStats.Get(rec,ctx).buyCostCopper, nil, "unknown Favor conversion never zero")
ns.BuildCrateRows=function() return {}, {pricePerToken=40} end
ns.RecipeStats.Invalidate("Favor")
eq(ns.RecipeStats.Get(rec,ctx).buyCostCopper,120,"existing crate Favor valuation reused")
ns.BuildCrateRows=oldCrate
rec = {idx=90002, spellID=90002, name="WP3 trainer", prof="alchemy", skill=30, outputItemID=80002,
    acqType="trainer", sellable=true, numMade=1, reagents={}}
ctx.trainerCosts[rec.name]=999
ctx.trainerCosts[rec.spellID]=0
stats=ns.RecipeStats.Get(rec,ctx)
eq(stats.buyCostCopper,0,"known free trainer fee keyed by spellID")
eq(stats.unitAH,0,"zero price is not unknown")
eq(stats.salesPerDay,0,"zero regional velocity preserved")
eq(stats.turnoverPerDay,0,"zero revenue known")
ctx.trainerCosts[rec.spellID]=123; ns.RecipeStats.Invalidate("trainer")
eq(ns.RecipeStats.Get(rec,ctx).buyCostCopper,123,"cached live trainer fee keyed by spellID")
ctx.trainerCosts[rec.spellID]=nil; ns.RecipeStats.Invalidate("trainer")
eq(ns.RecipeStats.Get(rec,ctx).buyCostCopper,nil,"name-keyed trainerCosts does not poison recipe with valid spellID")
local noSpellRec = {idx=90099, name="WP3 trainer", prof="alchemy", skill=30, outputItemID=80002,
    acqType="trainer", sellable=true, numMade=1, reagents={}}
eq(ns.RecipeStats.Get(noSpellRec,ctx).buyCostCopper,999,"name-keyed trainerCosts still works when spellID is missing")
rec.outputItemID=80003; ns.RecipeStats.Invalidate("item")
stats=ns.RecipeStats.Get(rec,ctx)
eq(stats.unitAH,nil,"missing price unknown"); eq(stats.salesPerDay,nil,"missing sales unknown")
eq(stats.turnoverPerDay,nil,"unknown turnover")
rec.sellable=false; ns.RecipeStats.Invalidate("binding")
stats=ns.RecipeStats.Get(rec,ctx)
eq(stats.unitAH,nil,"BoP has no market price"); eq(stats.salesPerDay,nil,"BoP has no sales rate")
rec.outputItemID=nil; rec.isEnchant=true; ns.RecipeStats.Invalidate("enchant")
eq(ns.RecipeStats.Get(rec,ctx).sellable,false,"enchant retained but not tradeable")

-- Analytics is queried once per covered economy, using AH outcomes only.
rec.outputItemID=80001; rec.isEnchant=nil; rec.sellable=true
local originalAnalytics=ns.Analytics
local modelCalls=0
local personalSold80001, personalVel80001 = 14, 2
local ledger={stats={firstLive={[ctx.charKey]=ctx.now-8*86400}}}
ns.Analytics={Store={db=ledger, DayKey=function(t) return math.floor(t/86400) end,
    DeriveEcon=function(c) return c:match("^([^%-]+%-[^%-]+)") end}, Model={Compute=function(view,filters)
        modelCalls=modelCalls+1; eq(view,"items","Analytics items consumer")
        eq(filters.char,"all","all characters"); eq(filters.econ,ctx.economy,"economy scope"); eq(filters.source,"AH","AH-only channel purity")
        return {rows={{itemID=80001,sold=personalSold80001,velocity=personalVel80001,isSlowing=true},{itemID=80002,sold=0,expired=0,velocity=0},{itemID=80004,expired=2,sold=0,velocity=0}}}
    end}}
ns.RecipeStats.Invalidate("ledger")
stats=ns.RecipeStats.Get(rec,ctx)
eq(stats.salesPerDay,14,"lower personal velocity (2/d) preserves realm 14/d")
eq(stats.salesScope,"AH Snapshots (Est.)","lower personal velocity preserves realm scope")
eq(stats.personalSalesPerDay,2,"personal seven-day velocity retained separately")
eq(stats.coverageStart,ledger.stats.firstLive[ctx.charKey],"tracking coverage")
eq(stats.isSlowing,true,"slowing independent of heat")
eq(stats.turnoverPerDay,14000,"turnover uses canonical realm velocity")
local emptyRec={idx=90003,spellID=90003,name="No observed sales",prof="alchemy",skill=1,outputItemID=80002,sellable=true,reagents={}}
stats=ns.RecipeStats.Get(emptyRec,ctx)
eq(stats.salesPerDay,0,"untested item preserves snapshot zero")
eq(stats.salesScope,"AH Snapshots (0 sold)","untested item retains observed-zero scope")
local expiredRec={idx=90004,spellID=90004,name="Expired AH test",prof="alchemy",outputItemID=80004,sellable=true,reagents={}}
stats=ns.RecipeStats.Get(expiredRec,ctx)
eq(stats.salesPerDay,nil,"expired-only item without realm signal stays unknown")
eq(stats.salesScope,nil,"expired-only item without realm signal has no scope")
eq(modelCalls,1,"one ledger computation for multiple recipes")
personalSold80001, personalVel80001 = 140, 20
ns.RecipeStats.Invalidate("personal_floor")
stats=ns.RecipeStats.Get(rec,ctx)
eq(stats.salesPerDay,20,"higher personal 7d velocity (20/d > 14/d) lifts upward floor")
eq(stats.salesScope,"Your AH Sales (Floor)","upward personal floor scope")
eq(stats.salesWindowDays,7,"personal floor window")
eq(stats.turnoverPerDay,20000,"turnover uses floored velocity")
ns.Analytics.Store.readOnly=true; ns.RecipeStats.Invalidate("future schema")
eq(ns.RecipeStats.Get(rec,ctx).salesScope,"AH Snapshots (Est.)","read-only future schema cannot assert coverage")
ns.Analytics.Store.readOnly=false
ledger.stats.disabled={MAIL=true}; ns.RecipeStats.Invalidate("disabled capture")
eq(ns.RecipeStats.Get(rec,ctx).salesScope,"AH Snapshots (Est.)","disabled sale capture cannot assert coverage")
ledger.stats.disabled={}
ctx.charKey="Normal-Horde-Forever-Other"
eq(ns.RecipeStats.Get(rec,ctx).salesScope,"Your AH Sales (Floor)","same economy shares covered AH outcomes")
ctx.charKey="Normal-Horde-Forever-Test"
ledger.stats.firstLive[ctx.charKey]=ctx.now-7*86400+1
ns.RecipeStats.Invalidate("coverage boundary")
eq(ns.RecipeStats.Get(rec,ctx).salesScope,"AH Snapshots (Est.)","one second short of covered week")
ctx.now=ctx.now+1
eq(ns.RecipeStats.Get(rec,ctx).salesScope,"Your AH Sales (Floor)","coverage threshold invalidates cached snapshot rows")
ledger.stats.firstLive[ctx.charKey]=ctx.now-86400; ns.RecipeStats.Invalidate("coverage")
eq(ns.RecipeStats.Get(rec,ctx).salesScope,"AH Snapshots (Est.)","short coverage falls back")
ctx.economy="Hardcore-Horde"
eq(ns.RecipeStats.Get(rec,ctx).salesScope,"AH Snapshots (Est.)","another economy cannot reuse personal sales")
ns.Analytics=originalAnalytics
for k,v in pairs(save) do ns[k]=v end

-- Spell-first Writ membership; output fallback records its evidence and profession.
local catalogRecipes,catalogWrits=ns.RECIPES,ns.WRITS
local r1={idx=1,spellID=1,outputItemID=100,prof="alchemy"}
local r2={idx=2,spellID=2,outputItemID=100,prof="alchemy"}
local r3={idx=3,spellID=3,outputItemID=200,prof="alchemy"}
local r4={idx=4,spellID=4,outputItemID=200,prof="cooking"}
ns.RECIPES={r1,r2,r3,r4}
ns.WRITS={{spellID=1,requiredItemID=100,prof="alchemy"},{spellID=999,requiredItemID=200,prof="alchemy"}}
ns.RecipeStats.Invalidate("catalog")
local catalog=ns.RecipeStats.GetCatalog()
eq(catalog[1].isWrit,true,"exact Writ spell")
eq(catalog[2].isWrit,false,"same output does not override exact Writ spell")
eq(catalog[3].isWrit,true,"documented Writ output fallback")
eq(catalog[3].writMatch,"requiredItemID (no catalog spell match)","fallback provenance")
eq(catalog[4].isWrit,false,"fallback respects profession")
ns.RECIPES=catalogRecipes; ns.WRITS=catalogWrits; ns.RecipeStats.Invalidate("catalog")

local rows={
 {key="a",prof="alchemy",name="Same",profit=10,sourceBucket="vendor",isWrit=true,known=true},
 {key="b",prof="alchemy",name="Same",profit=10,sourceBucket="trainer",known=false},
 {key="c",prof="cooking",name="Cold",profit=nil,sourceBucket="ah",known=false},
 {key="d",prof="alchemy",name="Free",profit=0,sourceBucket="vendor",known=false}}
local model=ns.SuperListModel
local ordered=model.FilterSort(rows)
eq(ordered[1].key,"a","stable profit tie"); eq(ordered[2].key,"b","second stable tie")
eq(ordered[4].key,"c","unknown last descending")
ordered=model.FilterSort(rows,{}, {key="profit",ascending=true})
eq(ordered[1].key,"d","ascending numeric"); eq(ordered[4].key,"c","unknown last ascending")
eq(rows[1].key,"a","sort preserves input")
eq(#model.FilterSort(rows,{sources={vendor=true,writ=true}}),2,"Writ/vendor OR union without duplicates")
eq(#model.FilterSort(rows,{sources={trainer=true,writ=true},known="unknown",search="same"}),1,"source OR combines with known/search AND")
eq(#model.FilterSort(rows,{sources={writ=true}}),1,"Writ only filter")
eq(#model.FilterSort(rows,{sources={writ=true},profFilter="cooking"}),0,"profession AND source")
eq(#model.FilterSort(rows,{sources={all=true}}),4,"all sources")
eq(#model.FilterSort(rows,{sources={},merchantVendorOnly=true}),4,"legacy hidden filter cannot restrict model rows")
eq(#model.FilterSort(rows,{known=false}),3,"boolean unknown status excludes learned recipes")
local secret={}; local originalSecret=issecretvalue
issecretvalue=function(v) return rawequal(v,secret) end
rows[3].profit=secret
eq(model.FilterSort(rows)[4].key,"c","secret numeric sort unknown")
ctx.favorCopper=secret
ns.RecipeStats.Invalidate("secret")
check(pcall(ns.RecipeStats.Get,rec,ctx),"secret optional value guarded")
issecretvalue=originalSecret

-- Priority queue, unlockFilter mine_profs parity, background Tier-1 latch, and VendorCrafterModel contracts.
do
    local catalog = ns.RecipeStats.GetCatalog()
    local mockProfs = { alchemy = 300, enchanting = 300 }
    local alchCount, enchCount, tailCount, anyCharNonMine = 0, 0, 0, 0
    for _, entry in ipairs(catalog) do
        local r = entry.recipe
        if r.prof == "alchemy" then alchCount = alchCount + 1
        elseif r.prof == "enchanting" then enchCount = enchCount + 1
        elseif r.prof == "tailoring" then tailCount = tailCount + 1 end
        if r.anyChar and not mockProfs[r.prof] then anyCharNonMine = anyCharNonMine + 1 end
    end

    -- Normalized profFilter casing & whitespace
    local normOrder = model.BuildPriorityOrder(catalog, { profFilter = "  Tailoring ", profMap = mockProfs, key = "norm_tail" })
    for i = 1, tailCount do
        eq(catalog[normOrder[i]].recipe.prof, "tailoring", "normalized profFilter puts tailoring first at " .. i)
    end
    for i = tailCount + 1, tailCount + alchCount + enchCount do
        local p = catalog[normOrder[i]].recipe.prof
        check(p == "alchemy" or p == "enchanting", "Tier 2 after normalized tailoring is my profs at " .. i)
    end
    eq(#model.FilterSort(rows, { profFilter = "  ALCHEMY " }), 3, "FilterSort normalizes mixed-case profFilter")

    -- Pricing.MatchesGlobalFilters treats unlockFilter == "mine_profs" identically to "applies"
    check(ns.MatchesGlobalFilters("tailoring", { anyProfLearned = true, hasProf = false }, "all", "mine_profs") == false,
        "MatchesGlobalFilters excludes unlearned prof under unlockFilter=mine_profs")
    check(ns.MatchesGlobalFilters("alchemy", { anyProfLearned = true, hasProf = true }, "all", "mine_profs") == true,
        "MatchesGlobalFilters includes learned prof under unlockFilter=mine_profs")
    check(ns.MatchesGlobalFilters("tailoring", { anyProfLearned = false, hasProf = false }, "all", "mine_profs") == true,
        "MatchesGlobalFilters allows all when no profs learned under unlockFilter=mine_profs")

    -- unlockFilter mine_profs / knownRecipesOnly narrows Tier 1 to my profs when profFilter == "all"
    for _, pSpec in ipairs({
        { profFilter = "all", unlockFilter = "mine_profs", profMap = mockProfs, key = "u_mine" },
        { profFilter = "all", unlockFilter = "applies", profMap = mockProfs, key = "u_applies" },
        { profFilter = "all", unlockFilter = "known", knownRecipesOnly = true, profMap = mockProfs, key = "u_known" },
        { profFilter = "all", unlockFilter = "unlocked", profMap = mockProfs, key = "u_unlocked" },
    }) do
        local tQ, readyDone, readyCount = {}, 0, 0
        local _, st = model.Start(
            { dataset = pSpec.key, priority = pSpec, defer = function(fn) tQ[#tQ + 1] = fn end },
            nil, nil, nil,
            function(_, done) readyCount = readyCount + 1; readyDone = done end
        )
        while #tQ > 0 do table.remove(tQ, 1)() end
        eq(readyCount, 1, pSpec.key .. " fires onTierReady once")
        eq(readyDone, alchCount + enchCount + anyCharNonMine, pSpec.key .. " fires onTierReady right after my profs + anyChar")
        check(st.tier1Authoritative == true, pSpec.key .. " marks tier1Authoritative true")
    end

    -- Fallback profMap orders Tier 2 my profs first without marking mine_profs authoritative
    do
        local fbQ, fbReady = {}, 0
        local _, fbState = model.Start(
            {
                dataset = "fb_mine",
                priority = { profFilter = "all", unlockFilter = "mine_profs", profMap = mockProfs, profMapFallback = true, key = "fb_mine" },
                defer = function(fn) fbQ[#fbQ + 1] = fn end,
            },
            nil, nil, nil,
            function() fbReady = fbReady + 1 end
        )
        while #fbQ > 0 do table.remove(fbQ, 1)() end
        eq(fbReady, 0, "fallback profMap does not prematurely declare mine_profs tier1Authoritative")
        for i = 1, alchCount + enchCount do
            local p = catalog[fbState.order[i]].recipe.prof
            check(p == "alchemy" or p == "enchanting", "fallback profMap still evaluates my profs first at " .. i)
        end
    end

    -- Background Tier-1 completion (onTierReady == nil) must NOT swallow tier1Notified when attaching foreground
    do
        local bgQ = {}
        local bgCtx = {
            dataset = "bg_tier1_latch",
            background = true,
            priority = { profFilter = "tailoring", profMap = mockProfs, key = "bg_tail" },
            defer = function(fn) bgQ[#bgQ + 1] = fn end,
        }
        local _, bgState = model.Start(bgCtx, nil, nil, nil, nil)
        while #bgQ > 0 and bgState.index <= bgState.tier1Target + 10 do
            table.remove(bgQ, 1)()
        end
        check(bgState.index > bgState.tier1Target and not bgState.completed, "background progressed past Tier-1 boundary")
        check(bgState.tier1Notified == false, "background run without onTierReady does not latch tier1Notified")
        local fgTierReady = 0
        model.Attach(bgState, false, bgCtx.priority, nil, nil, function() fgTierReady = fgTierReady + 1 end)
        while #bgQ > 0 do table.remove(bgQ, 1)() end
        eq(fgTierReady, 1, "attaching foreground onTierReady after background Tier-1 fires immediately once")
    end

    -- VendorCrafterModel: priority queue, mid-scan reprioritization, signature stability, and RepairItems
    do
        local VC = ns.VendorCrafterModel
        check(type(VC.BuildPriorityOrder) == "function" and type(VC.Reprioritize) == "function"
            and type(VC.Attach) == "function" and type(VC.RepairItems) == "function",
            "VendorCrafterModel exposes priority and RepairItems APIs")

        local vcOrder = VC.BuildPriorityOrder(catalog, { profFilter = "tailoring", profMap = mockProfs, key = "vc_tail" })
        eq(#vcOrder, #catalog, "VC.BuildPriorityOrder covers full catalog")
        for i = 1, tailCount do
            eq(catalog[vcOrder[i]].recipe.prof, "tailoring", "VC Tier 1 is tailoring at " .. i)
        end
        for i = tailCount + 1, tailCount + alchCount + enchCount do
            local p = catalog[vcOrder[i]].recipe.prof
            check(p == "alchemy" or p == "enchanting", "VC Tier 2 is my profs at " .. i)
        end

        -- VC.Start respects priority, fires onTierReady, and reprioritizes mid-scan with 0 duplicates
        local vcSeen, vcEvalOrder = {}, {}
        local origVCEval = VC.EvaluateRecipe
        VC.EvaluateRecipe = function(r, ...)
            vcSeen[r] = (vcSeen[r] or 0) + 1
            vcEvalOrder[#vcEvalOrder + 1] = r.prof
            return origVCEval(r, ...)
        end
        local vcQ, vcTierCount, vcTierScanned, vcDone = {}, 0, 0, nil
        local vcCtx = {
            dataset = "vc_prio_test",
            profMap = { alchemy = 280, enchanting = 300 },
            priority = { profFilter = "alchemy", profMap = { alchemy = 280, enchanting = 300 }, key = "vc_alch" },
            defer = function(fn) vcQ[#vcQ + 1] = fn end,
        }
        local _, vcState = VC.Start(vcCtx, nil, function(r) vcDone = r end, nil, function(_, scanned)
            vcTierCount = vcTierCount + 1
            vcTierScanned = scanned
        end)
        -- Step partially then reprioritize to tailoring
        while #vcQ > 0 and vcState.scanned == 0 do table.remove(vcQ, 1)() end
        check(vcState.scanned > 0 and vcState.scanned < #catalog, "VC partial scan before mid-scan reprioritize")
        for i = 1, #vcEvalOrder do eq(vcEvalOrder[i], "alchemy", "VC initial slice evaluated alchemy first") end
        VC.Reprioritize(vcState, { profFilter = "tailoring", profMap = { alchemy = 280, enchanting = 300 }, key = "vc_tail2" })
        while #vcQ > 0 do table.remove(vcQ, 1)() end
        eq(vcTierCount, 1, "VC fired onTierReady once after reprioritized Tier 1 finished")
        check(vcTierScanned > 0 and vcTierScanned < #catalog, "VC onTierReady fired before full catalog finished")
        check(vcDone ~= nil and vcState.completed == true, "VC completed after reprioritization")
        for _, entry in ipairs(catalog) do
            eq(vcSeen[entry.recipe], 1, "VC evaluated every recipe exactly once after mid-scan reprioritization")
        end

        -- Signature stability: knownRecipesOnly & non-yield accountingVersion do NOT reset buildState;
        -- skill rank bump & new profession & craftYieldVersion DO invalidate cleanly (LIST-006)
        local origStore = ns.Analytics and ns.Analytics.Store
        local mockStore = { accountingVersion = 10, _trackedAccountingVersion = 10, craftYieldVersion = 1 }
        if ns.Analytics then ns.Analytics.Store = mockStore end
        VC.ClearCache()
        local baseCtx = { dataset = "vc_sig", profMap = { alchemy = 280 }, knownRecipesOnly = false, defer = function(fn) vcQ[#vcQ + 1] = fn end }
        local _, st1 = VC.Start(baseCtx)
        while #vcQ > 0 and st1.scanned == 0 do table.remove(vcQ, 1)() end
        local scanned1 = st1.scanned
        -- knownRecipesOnly flip + non-yield accountingVersion (craftYieldVersion unchanged, _trackedAccountingVersion updated)
        mockStore.accountingVersion = 15
        mockStore._trackedAccountingVersion = 15
        local sameCtx = { dataset = "vc_sig", profMap = { alchemy = 280 }, knownRecipesOnly = true, defer = function(fn) vcQ[#vcQ + 1] = fn end }
        local _, st2 = VC.Start(sameCtx, nil, nil, st1)
        check(st2 == st1 and st2.scanned == scanned1, "VC signature ignores knownRecipesOnly and non-yield accountingVersion")
        -- Skill rank bump DOES invalidate so newly eligible sub-crafts recompute cleanly
        local rankUpCtx = { dataset = "vc_sig", profMap = { alchemy = 310 }, knownRecipesOnly = true, defer = function(fn) vcQ[#vcQ + 1] = fn end }
        local _, stRank = VC.Start(rankUpCtx, nil, nil, st1)
        check(stRank ~= st1, "VC signature invalidates when profession skill rank bumps 280->310")
        if stRank.cancel then stRank.cancel() end
        -- Adding a new profession key DOES create a new state
        local newProfCtx = { dataset = "vc_sig", profMap = { alchemy = 310, tailoring = 1 }, defer = function(fn) vcQ[#vcQ + 1] = fn end }
        local _, st3 = VC.Start(newProfCtx, nil, nil, st1)
        check(st3 ~= st1, "VC signature invalidates when a new profession key is learned")
        if st3.cancel then st3.cancel() end
        -- Incrementing craftYieldVersion DOES create a new state
        mockStore.craftYieldVersion = 2
        local _, st4 = VC.Start(sameCtx, nil, nil, st1)
        check(st4 ~= st1, "VC signature invalidates when craftYieldVersion increments")
        if st4.cancel then st4.cancel() end
        vcQ = {}
        if ns.Analytics then ns.Analytics.Store = origStore end
        VC.EvaluateRecipe = origVCEval

        -- VC.RepairItems updates/inserts/removes affected rows in place without full rebuild
        local targetEntry
        for _, entry in ipairs(catalog) do
            local r = entry.recipe
            if r and not r.isEnchant and r.outputItemID and r.outputItemID > 0 and r.reagents and #r.reagents > 0 then
                targetEntry = entry
                break
            end
        end
        check(targetEntry ~= nil, "found real catalog recipe for VC.RepairItems test")
        local outID = targetEntry.recipe.outputItemID
        local origSellFn, origMktFn = ns.GetVendorSellPrice, ns.GetItemMarketPrice
        local mockSell = 500000
        ns.GetVendorSellPrice = function(id) if id == outID then return mockSell end return origSellFn(id) end
        ns.GetItemMarketPrice = function(id) return 10, "mock" end
        local repScratch = {}
        local repCtx = { profMap = mockProfs, economy = "Normal-Horde" }
        local repRows = {}
        local c1 = VC.RepairItems(repRows, repCtx, nil, repScratch, { [outID] = true })
        check(c1 >= 1 and #repRows >= 1, "VC.RepairItems inserts newly profitable row")
        local foundRow
        for _, r in ipairs(repRows) do if r.key == targetEntry.key then foundRow = r; break end end
        check(foundRow ~= nil and foundRow.unitVendorSell == 500000, "VC.RepairItems inserted row with fresh vendorSell")
        mockSell = 1
        local c2 = VC.RepairItems(repRows, repCtx, nil, repScratch, { [outID] = true })
        check(c2 >= 1, "VC.RepairItems detects unprofitable row change")
        local stillThere = false
        for _, r in ipairs(repRows) do if r.key == targetEntry.key then stillThere = true; break end end
        check(not stillThere, "VC.RepairItems removes row that became unprofitable")
        ns.GetVendorSellPrice, ns.GetItemMarketPrice = origSellFn, origMktFn
    end

    -- RecipeStats Y/G/Gr threshold coverage from ns.MP (RECIPE_BY_SPELL / RECIPES_BY_SPELL)
    do
        local statsCtx = {
            economy = "Normal-Horde",
            profMap = { alchemy = 300, engineering = 300 },
            ownedCounts = {},
            ownedCountsByID = {},
            knownSpells = {},
            knownOutputs = {},
            knownNames = {},
            scannedProfs = {},
            repState = {},
            trainerCosts = {},
        }
        local withThresholds, validOrder = 0, 0
        for _, entry in ipairs(catalog) do
            local r = ns.RecipeStats.Get(entry.recipe, statsCtx)
            if type(r.skillYellow) == "number" and type(r.skillGreen) == "number" and type(r.skillGray) == "number" then
                withThresholds = withThresholds + 1
                if r.skillYellow <= r.skillGreen and r.skillGreen <= r.skillGray and r.skillupSort == r.skillGray then
                    validOrder = validOrder + 1
                end
            end
        end
        check(withThresholds >= 2100, "RecipeStats populates Y/G/Gr thresholds across catalog (got " .. tostring(withThresholds) .. ")")
        check(validOrder == withThresholds, "RecipeStats Y <= G <= Gr and skillupSort==Gr holds for all thresholded recipes")
    end

    -- All Recipes _searchBlob invalidates on PatchMeta* mutations (sourceLabel / repLabel / craftAbility.howDetail)
    do
        local metaRow = {
            key = "meta-search-1",
            name = "Greater Arcane Elixir",
            prof = "alchemy",
            sourceBucket = "ah",
            sourceLabel = "AH / World",
            repLabel = "",
            repFactionName = "",
            goodPlain = "",
            craftAbility = { howDetail = "Unlearned scroll" },
            recipe = { name = "Greater Arcane Elixir", prof = "alchemy" },
        }
        local hit1 = ns.SuperListModel.FilterSort({ metaRow }, { search = "argent dawn" }, { key = "name", ascending = true })
        check(#hit1 == 0, "Initial _searchBlob does not match unpatched faction text")
        metaRow.repFactionName = "Argent Dawn"
        metaRow.sourceLabel = "Vendor"
        metaRow.craftAbility = { howDetail = "Buy from Quartermaster Miranda" }
        local hit2 = ns.SuperListModel.FilterSort({ metaRow }, { search = "argent dawn" }, { key = "name", ascending = true })
        local hit3 = ns.SuperListModel.FilterSort({ metaRow }, { search = "quartermaster miranda" }, { key = "name", ascending = true })
        check(#hit2 == 1 and #hit3 == 1, "_searchBlob refreshes after PatchMeta-style mutations to repFactionName/craftAbility")
    end

    -- R2 regressions: yieldable mergesort parity, VC/DC sellable copy & _vc/_dc search blob invalidation
    do
        local synth = {}
        for i = 1, 320 do
            synth[i] = {
                key = "k" .. tostring(i),
                name = "Recipe " .. tostring(400 - i),
                prof = (i % 2 == 0) and "alchemy" or "tailoring",
                skillupSort = (i % 5 == 0) and nil or ((i * 37) % 300),
                profit = (i % 7 == 0) and nil or ((i * 53) % 1000 - 400),
                sourceBucket = "trainer",
            }
        end
        local yieldCount = 0
        local syncSorted = ns.SuperListModel.FilterSort(synth, {}, { key = "skillupSort", ascending = true }, { values = {}, profs = {}, names = {}, keys = {} })
        local yieldSorted = ns.SuperListModel.FilterSort(synth, {}, { key = "skillupSort", ascending = true }, { values = {}, profs = {}, names = {}, keys = {} }, function() yieldCount = yieldCount + 1 end)
        check(yieldCount > 0 and #syncSorted == #yieldSorted, "Model.FilterSort yieldable mergesort runs and yields on >256 rows")
        local sameOrder = true
        for i = 1, #syncSorted do
            if syncSorted[i] ~= yieldSorted[i] then sameOrder = false; break end
        end
        check(sameOrder, "Model.FilterSort yieldable mergesort matches table.sort order on mixed numeric/nil skillupSort")

        local vcRow = {
            key = "vc-meta-1", name = "Vendor Craft", prof = "cooking", avgProfit = 500,
            sourceBucket = "vendor", sourceLabel = "Vendor", repLabel = "", repFactionName = "",
            craftAbility = { howDetail = "Unlearned" }, recipe = { name = "Vendor Craft", prof = "cooking" },
        }
        check(#ns.VendorCrafterModel.FilterSort({ vcRow }, { search = "thorium brotherhood" }, { key = "avgProfit", ascending = false }) == 0,
            "VC initial _vcSearchBlob misses unpatched faction")
        vcRow.repFactionName = "Thorium Brotherhood"
        vcRow.craftAbility = { howDetail = "Buy from Lokhtos" }
        check(#ns.VendorCrafterModel.FilterSort({ vcRow }, { search = "thorium brotherhood" }, { key = "avgProfit", ascending = false }) == 1
            and #ns.VendorCrafterModel.FilterSort({ vcRow }, { search = "lokhtos" }, { key = "avgProfit", ascending = false }) == 1,
            "VC _vcSearchBlob invalidates on repFactionName/craftAbility metadata updates")

        local dcRow = {
            key = "dc-meta-1", name = "DE Craft", prof = "tailoring", avgProfit = 500, deEligible = true,
            deSummary = "Strange Dust", sourceBucket = "trainer", sourceLabel = "Trainer",
            repLabel = "", repFactionName = "", craftAbility = { howDetail = "Trainer" },
            recipe = { name = "DE Craft", prof = "tailoring" },
        }
        check(#ns.DisenchantCrafterModel.FilterSort({ dcRow }, { search = "cenarion circle" }, { key = "avgProfit", ascending = false }) == 0,
            "DC initial _dcSearchBlob misses unpatched faction")
        dcRow.repFactionName = "Cenarion Circle"
        dcRow.deSummary = "Greater Eternal Essence"
        check(#ns.DisenchantCrafterModel.FilterSort({ dcRow }, { search = "cenarion circle" }, { key = "avgProfit", ascending = false }) == 1
            and #ns.DisenchantCrafterModel.FilterSort({ dcRow }, { search = "greater eternal essence" }, { key = "avgProfit", ascending = false }) == 1,
            "DC _dcSearchBlob invalidates on repFactionName/deSummary metadata updates")

        local origSell = ns.GetVendorSellPrice
        ns.GetVendorSellPrice = function() return 999999 end
        local evVC
        for _, ce in ipairs(ns.RecipeStats.GetCatalog()) do
            local r = ce and ce.recipe
            if r and not r.isEnchant and r.outputItemID and type(r.reagents) == "table" and #r.reagents > 0 then
                evVC = ns.VendorCrafterModel.EvaluateRecipe(r, { profMap = {}, repState = { standing = 4 } })
                if evVC then break end
            end
        end
        ns.GetVendorSellPrice = origSell
        check(evVC ~= nil and type(evVC.sellable) == "boolean", "VendorCrafterModel COPY_FIELDS preserves sellable boolean")
    end

    -- Audit #12: Equipment On -> Off reads armoryRec directly with 0 global item table growth & clears equipment pricing caches
    do
        local AI = ns.AllItemsModel
        local function countKeys(t)
            local c = 0
            if type(t) == "table" then
                for _ in pairs(t) do c = c + 1 end
            end
            return c
        end
        AI.SetEquipmentIncluded(false)
        AI.InvalidateCatalog()
        local baseCat = AI.GetCatalog()
        check(#baseCat > 0 and #baseCat < 5000, "Audit #12 baseline lean catalog built with Equipment=OFF")

        local namesBefore = countKeys(ns.ITEM_NAMES_BY_ID)
        local idsBefore = countKeys(ns.ITEM_IDS_BY_NAME)
        local classBefore = countKeys(ns.ITEM_CLASS)

        local clearCalls = 0
        local origClearEquip = ns.ClearEquipmentPricingCaches
        ns.ClearEquipmentPricingCaches = function()
            clearCalls = clearCalls + 1
            if type(origClearEquip) == "function" then origClearEquip() end
        end

        AI.SetEquipmentIncluded(true)
        local equipCat = AI.GetCatalog()
        check(#equipCat >= 10000, "Audit #12 Equipment=ON catalog includes Armory equipment (" .. tostring(#equipCat) .. ")")
        local foundTeebu
        for _, entry in ipairs(equipCat) do
            if entry.itemID == 1728 then foundTeebu = entry; break end
        end
        check(foundTeebu ~= nil and type(foundTeebu.name) == "string" and foundTeebu.name ~= ""
            and foundTeebu.categoryLabel == "Weapon",
            "Audit #12 Equipment=ON reads armoryRec name & cid directly (Teebu=" .. tostring(foundTeebu and foundTeebu.name) .. ")")
        check(countKeys(ns.ITEM_NAMES_BY_ID) == namesBefore,
            "Audit #12 Equipment=ON does not pollute ns.ITEM_NAMES_BY_ID (" .. tostring(countKeys(ns.ITEM_NAMES_BY_ID)) .. " == " .. tostring(namesBefore) .. ")")
        check(countKeys(ns.ITEM_IDS_BY_NAME) == idsBefore,
            "Audit #12 Equipment=ON does not pollute ns.ITEM_IDS_BY_NAME (" .. tostring(countKeys(ns.ITEM_IDS_BY_NAME)) .. " == " .. tostring(idsBefore) .. ")")
        check(countKeys(ns.ITEM_CLASS) == classBefore,
            "Audit #12 Equipment=ON does not pollute ns.ITEM_CLASS (" .. tostring(countKeys(ns.ITEM_CLASS)) .. " == " .. tostring(classBefore) .. ")")
        check(clearCalls == 0, "Audit #12 ClearEquipmentPricingCaches not called on Off->On")

        AI.SetEquipmentIncluded(false)
        local offCat = AI.GetCatalog()
        check(#offCat < 5000, "Audit #12 Equipment=OFF returns to lean catalog (" .. tostring(#offCat) .. ")")
        check(clearCalls >= 1, "Audit #12 Equipment On->Off invokes ns.ClearEquipmentPricingCaches")
        check(countKeys(ns.ITEM_NAMES_BY_ID) == namesBefore
            and countKeys(ns.ITEM_IDS_BY_NAME) == idsBefore
            and countKeys(ns.ITEM_CLASS) == classBefore,
            "Audit #12 On->Off retains zero extra global item table growth")

        ns.ClearEquipmentPricingCaches = origClearEquip
        AI.InvalidateCatalog()
    end

    -- Audit #20: Shared resolveEconKey delegates to ns.ResolveEconKey with safe nil fallback
    do
        local origResolve = ns.ResolveEconKey
        local resolveCalls = 0
        ns.ResolveEconKey = function()
            resolveCalls = resolveCalls + 1
            return "Shared-Econ-Key"
        end
        local rowShared = ns.AllItemsModel.EvaluateItem({ itemID = 7912, name = "Solid Stone", bop = false, usedInCount = 0 }, {}, {})
        check(rowShared ~= nil and resolveCalls >= 1, "Audit #20 SuperListModel delegates econ lookup to ns.ResolveEconKey")
        ns.ResolveEconKey = nil
        local rowFallback = ns.AllItemsModel.EvaluateItem({ itemID = 7912, name = "Solid Stone", bop = false, usedInCount = 0 }, {}, {})
        check(rowFallback ~= nil, "Audit #20 SuperListModel falls back cleanly when ns.ResolveEconKey is nil")
        ns.ResolveEconKey = origResolve
    end

    -- LIST-006 / LIST-012 / LIST-013 regressions
    do
        -- LIST-006: incrementalRepairs=true keeps VC buildState across single-item price revisions & incremental craftYieldVersion
        local VC = ns.VendorCrafterModel
        local origStore = ns.Analytics and ns.Analytics.Store
        local mockStore = { accountingVersion = 10, _trackedAccountingVersion = 10, craftYieldVersion = 1, craftYieldResetVersion = 1 }
        if ns.Analytics then ns.Analytics.Store = mockStore end
        local origPriceRevFn, origEffPriceFn = ns.GetPriceDataRevision, ns.GetEffectivePriceVersion
        local fakePriceRev, fakeEffVer = 100, 10
        ns.GetPriceDataRevision = function() return fakePriceRev end
        ns.GetEffectivePriceVersion = function() return fakeEffVer end
        VC.ClearCache()
        local incQ = {}
        local incCtx = { dataset = "vc_inc_repairs", incrementalRepairs = true, profMap = { alchemy = 280 }, defer = function(fn) incQ[#incQ + 1] = fn end }
        local _, stInc1 = VC.Start(incCtx)
        table.remove(incQ, 1)()
        fakePriceRev = 105
        mockStore.craftYieldVersion = 2
        local _, stInc2 = VC.Start(incCtx, nil, nil, stInc1)
        check(stInc2 == stInc1, "LIST-006: incrementalRepairs=true preserves VC buildState across single-item priceRev and incremental craftYieldVersion")
        if stInc2.cancel then stInc2.cancel() end
        -- Standalone (incrementalRepairs~=true) still invalidates on priceRev/craftYieldVersion
        local stdCtx = { dataset = "vc_std_repairs", profMap = { alchemy = 280 }, defer = function(fn) incQ[#incQ + 1] = fn end }
        local _, stStd1 = VC.Start(stdCtx)
        table.remove(incQ, 1)()
        fakePriceRev = 106
        local _, stStd2 = VC.Start(stdCtx, nil, nil, stStd1)
        check(stStd2 ~= stStd1, "LIST-006: standalone VC.Start still invalidates on GetPriceDataRevision change")
        if stStd2.cancel then stStd2.cancel() end
        ns.GetPriceDataRevision, ns.GetEffectivePriceVersion = origPriceRevFn, origEffPriceFn
        if ns.Analytics then ns.Analytics.Store = origStore end

        -- LIST-006: subCraftOverrides false serializes distinctly from nil/missing and craftableAllChars passes as arg 5
        local origElig = ns.GetRecipeCraftEligibility
        local seenAllChars = {}
        ns.GetRecipeCraftEligibility = function(r, pm, pp, pps, ac)
            seenAllChars[#seenAllChars + 1] = ac
            if origElig then return origElig(r, pm, pp, pps, ac) end
            return false, false
        end
        local subRec = nil
        for _, entry in ipairs(ns.RecipeStats.GetCatalog()) do
            local r = entry.recipe
            if r and not r.isEnchant and r.outputItemID and type(r.reagents) == "table" then
                for _, rg in ipairs(r.reagents) do
                    local rid = rg[1] or rg.itemID
                    if rid and ns.RECIPES_BY_OUTPUT and ns.RECIPES_BY_OUTPUT[rid] then
                        subRec = r; break
                    end
                end
            end
            if subRec then break end
        end
        if subRec then
            local scratch = {}
            VC.EvaluateRecipe(subRec, { profMap = {}, subCraftMode = "smart", craftableAllChars = false }, nil, scratch)
            local firstArg = seenAllChars[1]
            seenAllChars = {}
            VC.EvaluateRecipe(subRec, { profMap = {}, subCraftMode = "smart", craftableAllChars = true }, nil, scratch)
            local secondArg = seenAllChars[1]
            check(firstArg == false and secondArg == true,
                "LIST-006: craftableAllChars keys resolveSubBucket and forwards as 5th arg to GetRecipeCraftEligibility")
        end
        ns.GetRecipeCraftEligibility = origElig

        -- LIST-012: BuildItemQuickLook resolves dynamic reagents via ResolveRecipeReagents even when static recipe.reagents is nil
        local origRes = ns.ResolveRecipeReagents
        local dynRec = { spellID = 991234, outputItemID = 7912, name = "Dynamic Reagent Test", reagents = nil }
        ns.ResolveRecipeReagents = function(r)
            if r == dynRec then return { { 2589, 2 } } end
            return origRes and origRes(r) or r.reagents
        end
        local itemQL = ns.RecipeStats.BuildItemQuickLook({ itemID = 7912, name = "Solid Stone", recipe = dynRec }, { economy = "Normal-Horde", window = "7d" })
        ns.ResolveRecipeReagents = origRes
        local foundDynMover = false
        for _, m in ipairs((itemQL and itemQL.movers) or {}) do
            if m.itemID == 2589 then foundDynMover = true; break end
        end
        check(foundDynMover, "LIST-012: BuildItemQuickLook resolves dynamic ResolveRecipeReagents even when static recipe.reagents is nil")

        -- LIST-024: Data_Recipes coerces empty vA/vH/vAll strings to nil across ns.RECIPES and MP.RECIPES
        do
            local emptyVendorSlots, nonEmptyVendorSlots = 0, 0
            local linenRec = nil
            for _, r in pairs(ns.RECIPES or {}) do
                if type(r) == "table" then
                    if r.vendorA == "" or r.vendorH == "" or r.vendorAll == "" then
                        emptyVendorSlots = emptyVendorSlots + 1
                    end
                    if type(r.vendorA) == "string" and r.vendorA ~= "" then
                        nonEmptyVendorSlots = nonEmptyVendorSlots + 1
                    end
                    if r.spellID == 3275 then linenRec = r end
                end
            end
            eq(emptyVendorSlots, 0, "LIST-024: zero ns.RECIPES entries retain empty-string vendorA/vendorH/vendorAll")
            check(nonEmptyVendorSlots > 50, "LIST-024: non-empty vendor names remain populated (" .. tostring(nonEmptyVendorSlots) .. ")")
            check(linenRec ~= nil and linenRec.vendorA == nil and linenRec.vendorH == nil and linenRec.vendorAll == nil,
                "LIST-024: Linen Bandage (3275) coerces vA/vH/vAll empty strings to nil")
            local emptyMPVn = 0
            for _, list in pairs((ns.MP and ns.MP.RECIPES) or {}) do
                for _, m in pairs(list or {}) do
                    if type(m) == "table" and m.vn == "" then emptyMPVn = emptyMPVn + 1 end
                end
            end
            eq(emptyMPVn, 0, "LIST-024: zero MP.RECIPES entries retain empty-string vn")
        end

        -- LIST-023: RecipeStats.GetMeta parity with Get on COPY_FIELDS, VC.Start WarmStep(skipPersonal=true), and VC.RepairItems eligibility + craftAbility preservation
        do
            local copyFields = VC._shared and VC._shared.C and VC._shared.C.COPY_FIELDS
            check(type(copyFields) == "table" and #copyFields >= 30, "LIST-023: VC._shared.C.COPY_FIELDS exposed")
            local sampleRecs = {}
            local gotCamp, gotTrainer, gotNormal = false, false, false
            for _, entry in ipairs(ns.RecipeStats.GetCatalog()) do
                local r = entry.recipe
                if not gotCamp and (r.favorCost or 0) > 0 then
                    sampleRecs[#sampleRecs + 1] = r; gotCamp = true
                elseif not gotTrainer and r.acqType == "trainer" and (r.trainerCost or 0) > 0 then
                    sampleRecs[#sampleRecs + 1] = r; gotTrainer = true
                elseif not gotNormal and r.outputItemID and not r.isEnchant and (r.favorCost or 0) == 0 then
                    sampleRecs[#sampleRecs + 1] = r; gotNormal = true
                end
                if gotCamp and gotTrainer and gotNormal then break end
            end
            check(#sampleRecs == 3, "LIST-023: found camp, trainer, and normal sample recipes")

            local metaCtx = { profMap = { alchemy = 300, tailoring = 300 }, repState = { standing = 5 }, favorCopper = 50, economy = "Normal-Horde" }
            local fullCtx = { profMap = { alchemy = 300, tailoring = 300 }, repState = { standing = 5 }, favorCopper = 50, economy = "Normal-Horde" }
            local computeCalls = 0
            local origCompute = ns.Analytics and ns.Analytics.Model and ns.Analytics.Model.Compute
            if ns.Analytics and ns.Analytics.Model then
                ns.Analytics.Model.Compute = function(...)
                    computeCalls = computeCalls + 1
                    return origCompute and origCompute(...)
                end
            end
            for _, r in ipairs(sampleRecs) do
                local mRow = ns.RecipeStats.GetMeta(r, metaCtx)
                local fRow = ns.RecipeStats.Get(r, fullCtx)
                for _, k in ipairs(copyFields) do
                    local mv, fv = mRow[k], fRow[k]
                    if type(mv) ~= "table" and type(fv) ~= "table" then
                        eq(mv, fv, "LIST-023: GetMeta matches Get on field '" .. k .. "' for " .. tostring(r.name))
                    else
                        eq(type(mv), type(fv), "LIST-023: GetMeta table field type matches Get for '" .. k .. "'")
                    end
                end
            end
            if ns.Analytics and ns.Analytics.Model then ns.Analytics.Model.Compute = origCompute end
            eq(computeCalls, 0, "LIST-023: GetMeta skips Analytics.Model.Compute (personalSales)")
            -- Calling Get on the same metaCtx must NOT return the meta-only row (must still populate full fields)
            local promoted = ns.RecipeStats.Get(sampleRecs[3], metaCtx)
            check(promoted ~= nil and promoted.sellerStatus == "unavailable",
                "LIST-023: GetMeta does not pollute full RecipeStats.Get cache on same context")

            -- VC.Start invokes RecipeStats.WarmStep(context, budget, true) before evaluating recipes
            local warmArgs, warmBeforeEval = {}, false
            local origWarm = ns.RecipeStats.WarmStep
            local origVCEval2 = VC.EvaluateRecipe
            local evalStarted = false
            ns.RecipeStats.WarmStep = function(c, b, skipP)
                warmArgs[#warmArgs + 1] = { budget = b, skipPersonal = skipP, beforeEval = not evalStarted }
                return #warmArgs < 2
            end
            VC.EvaluateRecipe = function(r, ...)
                evalStarted = true
                return origVCEval2(r, ...)
            end
            local wQ = {}
            VC.ClearCache()
            local _, wState = VC.Start({
                dataset = "vc_warm_test",
                profMap = { alchemy = 300 },
                defer = function(fn) wQ[#wQ + 1] = fn end,
            })
            table.remove(wQ, 1)()
            eq(wState.scanned, 0, "LIST-023: VC.Start yields during WarmStep slice before scanning recipes")
            table.remove(wQ, 1)()
            check(wState.scanned > 0, "LIST-023: VC.Start begins scanning recipes once WarmStep completes")
            if wState.cancel then wState.cancel() end
            ns.RecipeStats.WarmStep = origWarm
            VC.EvaluateRecipe = origVCEval2
            check(#warmArgs == 2 and warmArgs[1].skipPersonal == true and warmArgs[1].beforeEval == true,
                "LIST-023: VC.Start calls WarmStep with skipPersonal=true prior to EvaluateRecipe")

            -- VC.RepairItems pre-filters ineligible recipes (e.g. enchants) and passes existing row with craftAbility
            local origRepairInPlace = ns.RecipeStats.RepairItemsInPlace
            local seenTargetCount, seenFirstTarget, seenMetaOnly, seenRepaired = nil, nil, nil, nil
            ns.RecipeStats.RepairItemsInPlace = function(tRows, c, ids, mOnly)
                seenTargetCount = #tRows
                seenFirstTarget = tRows[1]
                seenMetaOnly = mOnly
                local rep, nf = origRepairInPlace(tRows, c, ids, mOnly)
                seenRepaired = rep
                return rep, nf
            end
            local origCat = ns.RecipeStats.GetCatalog
            local synthEnch = { spellID = 995501, outputItemID = nil, isEnchant = true, name = "Synth Enchant", prof = "enchanting", reagents = { { 995599, 2 } } }
            local synthCD = { spellID = 995502, outputItemID = 995598, cd = 3600, name = "Synth CD", prof = "alchemy", reagents = { { 995599, 1 } } }
            local synthOK = { spellID = 995503, outputItemID = 995597, name = "Synth Valid", prof = "alchemy", reagents = { { 995596, 1 } } }
            ns.RecipeStats.GetCatalog = function()
                return {
                    { recipe = synthEnch, key = "k:ench" },
                    { recipe = synthCD, key = "k:cd" },
                    { recipe = synthOK, key = "k:ok" },
                }
            end
            local origVS = ns.GetVendorSellPrice
            ns.GetVendorSellPrice = function(id)
                if id == 995597 or id == 995598 then return 500 end
                return origVS and origVS(id)
            end
            local cInelig = VC.RepairItems({}, { profMap = {} }, nil, {}, { [995599] = true })
            eq(cInelig, 0, "LIST-023: VC.RepairItems skips ineligible enchant and cooldown recipes")
            check(seenTargetCount == nil, "LIST-023: VC.RepairItems does not invoke RepairItemsInPlace when only ineligible recipes match")

            local existingVCRow = { key = "k:ok", recipe = synthOK, craftAbility = { vendorFavorCost = 10 } }
            local rowsPass = { existingVCRow }
            VC.RepairItems(rowsPass, { profMap = {} }, nil, {}, { [995596] = true })
            check(seenTargetCount == 1 and seenFirstTarget == existingVCRow and seenMetaOnly == true and seenRepaired == 1,
                "LIST-023: VC.RepairItems passes existing row carrying craftAbility with metaOnly=true")
            -- Also verify crate favor input triggers usesCrateFavor repair on existing row carrying craftAbility
            local sampleCrateID = ns.CRATES and ns.CRATES[1] and ns.CRATES[1].itemID
            if sampleCrateID then
                seenTargetCount, seenFirstTarget, seenRepaired = nil, nil, nil
                local rowsFavor = { existingVCRow }
                VC.RepairItems(rowsFavor, { profMap = {} }, nil, {}, { [sampleCrateID] = true })
                check(seenTargetCount == 1 and seenFirstTarget == existingVCRow and seenRepaired == 1,
                    "LIST-023: VC.RepairItems repairs Camp Favor row via usesCrateFavor when crate input changes")
            end
            ns.GetVendorSellPrice = origVS
            ns.RecipeStats.GetCatalog = origCat
            ns.RecipeStats.RepairItemsInPlace = origRepairInPlace
        end
    end

    -- Phase 3 regressions: LIST-025-RS, LIST-026, LIST-027, LIST-030, LIST-031, LIST-032, LIST-036-SLM, LIST-037-SLM, LIST-042-RS, LIST-043
    do
        local VC = ns.VendorCrafterModel
        local DC = ns.DisenchantCrafterModel
        local AI = ns.AllItemsModel

        -- LIST-032: Data_Recipes Distilled Firewater spellID=1244421 + drop_bop, writ backfill numMade=2, Smoking Heart BoP, Razor Arrow 2c parity
        do
            local fwRec
            for _, r in pairs(ns.RECIPES or {}) do
                if type(r) == "table" and r.idx == 315 then fwRec = r; break end
            end
            check(fwRec ~= nil and fwRec.spellID == 1244421 and fwRec.acqType == "drop_bop",
                "LIST-032: Distilled Firewater uses crafting spellID=1244421 and acqType='drop_bop'")
            check(ns.MP and ns.MP.RECIPES_BY_SPELL and ns.MP.RECIPES_BY_SPELL[1244421] ~= nil
                and ns.MP.RECIPES_BY_SPELL[1244421].src == "drop_bop",
                "LIST-032: MP.RECIPES_BY_SPELL[1244421] aligned with Distilled Firewater")
            local fwStats = ns.RecipeStats.Get(fwRec, { economy = "Normal-Horde", profMap = { alchemy = 300 }, repState = {} })
            check(fwStats and fwStats.skillYellow == 260 and fwStats.skillGreen == 265 and fwStats.skillGray == 270,
                "LIST-032: Distilled Firewater resolves Y/G/Gr thresholds (260/265/270)")
            local wFW = ns.WRIT_BY_ITEM_ID and ns.WRIT_BY_ITEM_ID[264124]
            if wFW then
                eq(wFW.spellID, 1244421, "LIST-032: Distilled Firewater writ spellID synced to 1244421")
                check(type(wFW.reagents) == "table" and #wFW.reagents == 3, "LIST-032: Distilled Firewater writ backfilled reagents")
            end
            local wGRF = ns.WRIT_BY_ITEM_ID and ns.WRIT_BY_ITEM_ID[264065]
            local wSO = ns.WRIT_BY_ITEM_ID and ns.WRIT_BY_ITEM_ID[264064]
            if wGRF then eq(wGRF.numMade, 2, "LIST-032: Goblin Rocket Fuel writ backfills numMade=2") end
            if wSO then eq(wSO.numMade, 2, "LIST-032: Shadow Oil writ backfills numMade=2") end
            check(ns.ITEM_BOP and ns.ITEM_BOP[11811] == true and ns.ITEMS and ns.ITEMS[11811] and ns.ITEMS[11811].bop == true,
                "LIST-032: Smoking Heart of the Mountain (11811) marked BoP")
            check(ns.MP and ns.MP.RECIPES_BY_SPELL and ns.MP.RECIPES_BY_SPELL[15596] and ns.MP.RECIPES_BY_SPELL[15596].bop == true,
                "LIST-032: Smoking Heart of the Mountain recipe (15596) marked BoP")
            check(ns.ITEMS and ns.ITEMS[3030] and ns.ITEMS[3030].buy == 2 and ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[3030] == 2,
                "LIST-032: Razor Arrow (3030) buy and vbuy aligned at half-up 2c")
        end

        -- LIST-025-RS: BuildQuickLook per-craft VC/DC rows, normalized per-unit rows, unrounded craftBreakdown sum, live canonical fallback
        do
            local ammoRec = { spellID = 993101, outputItemID = 993102, recipeItemID = 993103, name = "Test Ammo", prof = "engineering", numMade = 200, reagents = {} }
            local origCan = ns.GetCanonicalItemPrice
            local origSellable = ns.IsItemSellable
            ns.IsItemSellable = function() return true end
            ns.GetCanonicalItemPrice = function(id, econ)
                if id == 993102 then return { price = 30, source = "AH", listed = 500, isAbsent = false } end
                if id == 993103 then return { price = 10000, source = "AH", listed = 2, isAbsent = false } end
                return origCan and origCan(id, econ)
            end
            local rawVC = {
                recipe = ammoRec, outputItemID = 993102, numMade = 200, sellable = true,
                avgVendor = 5000, avgProfit = 2000, craftCost = 3000,
                craftAbility = { recipeAHPrice = 10000 },
            }
            local qlRaw = ns.RecipeStats.BuildQuickLook(rawVC, { economy = "Normal-Horde", applyAHCut = true })
            local costRowRaw = qlRaw and qlRaw.overviewRows and qlRaw.overviewRows[3]
            local sellRowRaw = qlRaw and qlRaw.overviewRows and qlRaw.overviewRows[2]
            eq(costRowRaw and costRowRaw.liveValue, 3000, "LIST-025-RS: raw VC per-craft craftCost is not re-multiplied by numMade=200")
            eq(sellRowRaw and sellRowRaw.liveValue, 30, "LIST-025-RS: raw VC resolves live unitAH via GetCanonicalItemPrice")

            -- Normalized row with craftCostIsPerCraft=false + batchCraftCost does not double-divide
            local normVC = {
                recipe = ammoRec, outputItemID = 993102, numMade = 200, sellable = true,
                avgVendor = 5000, avgProfit = 2000, craftCost = 15, batchCraftCost = 3000,
                craftCostIsPerCraft = false, _craftCostBasis = "per_unit",
                craftAbility = { recipeAHPrice = 10000 },
            }
            local qlNorm = ns.RecipeStats.BuildQuickLook(normVC, { economy = "Normal-Horde", applyAHCut = true })
            eq(qlNorm and qlNorm.overviewRows and qlNorm.overviewRows[3].liveValue, 3000,
                "LIST-025-RS: normalized VC row preserves exact 3000c batchCraftCost")

            -- Unrounded craftBreakdown sum eliminates 0.5*made rounding drift (250c vs 1*200=200c)
            local bdRow = {
                recipe = ammoRec, outputItemID = 993102, numMade = 200, sellable = true,
                craftCost = 1, craftBreakdown = { { itemID = 2840, qty = 2, lineCost = 125 }, { itemID = 2835, qty = 1, lineCost = 125 } },
                unitAH = 30, profit = 27,
            }
            local qlBD = ns.RecipeStats.BuildQuickLook(bdRow, { economy = "Normal-Horde", applyAHCut = true })
            eq(qlBD and qlBD.overviewRows and qlBD.overviewRows[3].liveValue, 250,
                "LIST-025-RS: sums unrounded craftBreakdown[i].lineCost (250c) instead of rounded craftCost*made (200c)")

            -- BoP VC/DC row with nil AH profit falls back to row.avgProfit for breakEvenCrafts
            local bopDC = {
                recipe = ammoRec, outputItemID = 993102, numMade = 1, sellable = false,
                avgDE = 5000, avgProfit = 2000, craftCost = 3000,
                craftAbility = { recipeAHPrice = 10000 },
            }
            local qlBop = ns.RecipeStats.BuildQuickLook(bopDC, { economy = "Normal-Horde", applyAHCut = true })
            eq(qlBop and qlBop.breakEvenCrafts, 5, "LIST-025-RS: VC/DC row falls back to avgProfit for breakEvenCrafts (10000/2000=5)")

            ns.GetCanonicalItemPrice = origCan
            ns.IsItemSellable = origSellable
        end

        -- LIST-026 + LIST-036-SLM: Cross-economy isolation in VC, DC, AllItems + GetVendorBuyPrice + Neutral AH cut + db.applyAHCut
        do
            local origCan = ns.GetCanonicalItemPrice
            local origDE = ns.GetItemDEBreakdown
            local origSmart = ns.ComputeSmartCraftCost
            local origVBuy = ns.GetVendorBuyPrice
            local origVSell = ns.GetVendorSellPrice
            local origDB = _G.MerchantMasterDB
            local origCut = ns.GetDynamicAHCut

            local seenDEEcon, seenSmartOpts = nil, nil
            ns.GetCanonicalItemPrice = function(id, econ)
                if id == 993201 then
                    if econ == "EconB" then return { price = 50, source = "AH", listed = 7, isAbsent = false } end
                    return { price = 500, source = "AH", listed = 2, isAbsent = false }
                end
                if id == 993202 then
                    if econ == "Normal-Horde:neutral" then return { price = 10000, source = "AH", listed = 11, isAbsent = false } end
                    return { price = 2000, source = "AH", listed = 3, isAbsent = false }
                end
                return origCan and origCan(id, econ)
            end
            ns.GetVendorSellPrice = function(id)
                if id == 993203 then return 300 end
                return origVSell and origVSell(id)
            end
            local vcCrossRec = { spellID = 993210, outputItemID = 993203, name = "Cross Econ VC", prof = "alchemy", skill = 1, reagents = { { 993201, 1 } } }
            local sharedScratch = {}
            local vcA = VC.EvaluateRecipe(vcCrossRec, { economy = "EconA", subCraftMode = "buy" }, nil, sharedScratch)
            local vcB = VC.EvaluateRecipe(vcCrossRec, { economy = "EconB", subCraftMode = "buy" }, nil, sharedScratch)
            check(vcA == nil and vcB ~= nil and vcB.craftCost == 50 and vcB.avgProfit == 250,
                "LIST-026: VC.EvaluateRecipe isolates reagent prices and directCache by econKey (EconA loss vs EconB +250c)")

            ns.GetItemDEBreakdown = function(id, link, cut, hint, econ)
                seenDEEcon = econ
                return { netCopper = 400, minNetCopper = 500, maxNetCopper = 600, missingPriceCount = 1, outcomes = { { id = 10940 } } }
            end
            local dcCrossRec = { spellID = 993211, outputItemID = 993204, name = "Cross Econ DC", prof = "tailoring", skill = 1, reagents = { { 993201, 1 } } }
            local dcB = DC.EvaluateRecipe(dcCrossRec, { economy = "EconB", subCraftMode = "buy", arcaneSalvager = true }, nil, sharedScratch)
            eq(seenDEEcon, "EconB", "LIST-026: DC.EvaluateRecipe forwards econKey as 5th arg to GetItemDEBreakdown")
            eq(dcB and dcB.minDE, 0, "LIST-037-SLM: DC.EvaluateRecipe sets minDE=0 when missingPriceCount > 0")
            check(dcB and dcB.avgDEAS <= 600 and dcB.avgDEBase == 400,
                "LIST-037-SLM: DC.EvaluateRecipe keeps Arcane Salvager maxNetCopper clamp and distinct avgDEBase")

            -- DC.FilterSort sorts avgDE by avgDEBase while preserving row.avgDE
            local dcSortRows = {
                { key = "dc1", name = "HighBase", prof = "tailoring", avgDEBase = 500, avgDE = 500, deEligible = true },
                { key = "dc2", name = "LowBaseHighAS", prof = "tailoring", avgDEBase = 450, avgDE = 540, deEligible = true },
            }
            local dcSorted = DC.FilterSort(dcSortRows, {}, { key = "avgDE", ascending = false })
            check(dcSorted[1].key == "dc1" and dcSortRows[2].avgDE == 540,
                "LIST-037-SLM: DC.FilterSort sorts avgDE using avgDEBase while preserving row.avgDE")

            -- AllItemsModel: cross-economy pricing, craftableAllChars + economy forwarded, Neutral 15% cut, db.applyAHCut fallback, GetVendorBuyPrice
            ns.ComputeSmartCraftCost = function(reags, nm, oid, opts)
                seenSmartOpts = opts
                return 4000
            end
            ns.GetVendorBuyPrice = function(id, staticV, allowLim)
                if id == 993202 then return 777 end
                return origVBuy and origVBuy(id, staticV, allowLim)
            end
            local aiEntry = {
                itemID = 993202, name = "Neutral Item", bop = false, usedInCount = 0,
                bestRecipe = { spellID = 993212, outputItemID = 993202, prof = "alchemy", numMade = 1, reagents = { { 993201, 1 } } },
            }
            local aiNeu = AI.EvaluateItem(aiEntry, { craftableAllChars = true }, { econ = "Normal-Horde:neutral" })
            check(aiNeu and aiNeu.unitAH == 10000 and aiNeu.listed == 11 and aiNeu.vendorBuy == 777,
                "LIST-026 & LIST-036-SLM: AllItemsModel uses econ-scoped canonical price/listed and GetVendorBuyPrice")
            check(seenSmartOpts and seenSmartOpts.economy == "Normal-Horde:neutral" and seenSmartOpts.craftableAllChars == true,
                "LIST-026: AllItemsModel forwards economy and craftableAllChars to ComputeSmartCraftCost")
            eq(aiNeu.profit, 4500, "LIST-026: AllItemsModel applies 15% Neutral AH cut (10000*0.85 - 4000 = 4500)")

            _G.MerchantMasterDB = { applyAHCut = false }
            local aiNoCut = AI.EvaluateItem(aiEntry, {}, { econ = "Normal-Horde:neutral" })
            eq(aiNoCut and aiNoCut.profit, 6000, "LIST-026: AllItemsModel honors db.applyAHCut == false when context.applyAHCut is nil")

            _G.MerchantMasterDB = origDB
            ns.GetCanonicalItemPrice = origCan
            ns.GetItemDEBreakdown = origDE
            ns.ComputeSmartCraftCost = origSmart
            ns.GetVendorBuyPrice = origVBuy
            ns.GetVendorSellPrice = origVSell
            ns.GetDynamicAHCut = origCut
        end

        -- LIST-030 & LIST-037-SLM: 0x moat tier, capital-constrained ROI, infinite vendor-backstop safeCrafts, hourly vendorUnit cap, recordBought AH/Vendor split
        do
            local origLots = ns.GetSavedItemLots
            local origSnapDepth = ns.Pricing and ns.Pricing.GetItemSnapshotDepth
            local origHeat = ns.Pricing and ns.Pricing.GetItemHeatStrip24h
            local origCan = ns.GetCanonicalItemPrice

            local mockLots = {
                [993301] = { { price = 150, qty = 10 } },
                [993302] = { { price = 80, qty = 5 } },
                [993303] = { { price = 100, qty = 20 } },
                [993304] = { { price = 10000, qty = 20 } },
                [993305] = { { price = 100, qty = 20 } },
            }
            local mockHeats = {
                [993301] = { hourly = { [0] = 500, [1] = 500, [2] = 500, [3] = 500 }, medianPrice = 500 },
            }
            ns.GetSavedItemLots = function(id) return mockLots[id], 1000 end
            if ns.Pricing then
                ns.Pricing.GetItemSnapshotDepth = function() return nil end
                ns.Pricing.GetItemHeatStrip24h = function(id) return mockHeats[id] end
            end
            ns.GetCanonicalItemPrice = function(id)
                local l = mockLots[id]
                if l then return { price = l[1].price, listed = l[1].qty, kind = "live", timestamp = 900 } end
                return origCan and origCan(id)
            end

            -- 0x unprofitable moat returns tier='none', score=0, short='0x'
            local mZero = VC.EvaluateBuyMoat(
                { [993301] = { itemID = 993301, name = "Expensive Mat", qty = 1, unitCost = 100, isVendor = false } },
                100, 120, "TestEcon", {}, 120
            )
            check(mZero.tier == "none" and mZero.short == "0x" and mZero.score == 0 and mZero.badgeKind == "neutral"
                and mZero.label == "0x (Unprofitable)",
                "LIST-030: 0x AH moat returns tier='none', score=0, neutral '0x (Unprofitable)' instead of hot 'Moment (0x)'")

            -- Infinite vendor-backstop fast path computes safeCrafts via AH lots when minVendor <= vendorUnit < avgVendor
            local mBack = VC.EvaluateBuyMoat(
                { [993302] = { itemID = 993302, name = "Backstop Mat", qty = 1, unitCost = 80, isVendor = false, vendorUnit = 100 } },
                80, 120, "TestEcon", {}, 90
            )
            check(mBack.tier == "infinite" and mBack.safeProfitCrafts == 5,
                "LIST-030: infinite vendor-backstop fast path counts 5 safeCrafts from cheaper 80c AH lots (< 90c minVendor)")

            -- 24h stability caps hourly prices at vendorUnit
            local mHr = VC.EvaluateBuyMoat(
                {
                    [993301] = { itemID = 993301, name = "Capped Mat", qty = 1, unitCost = 80, isVendor = false, vendorUnit = 90 },
                    [993303] = { itemID = 993303, name = "Pure AH Mat", qty = 1, unitCost = 100, isVendor = false },
                },
                180, 250, "TestEcon", {}, 250
            )
            -- Give 993303 hourly prices of 100c so 90 (capped from 500) + 100 = 190 < 250 for all 4 observed hours
            mockHeats[993303] = { hourly = { [0] = 100, [1] = 100, [2] = 100, [3] = 100 }, medianPrice = 100 }
            mHr = VC.EvaluateBuyMoat(
                {
                    [993301] = { itemID = 993301, name = "Capped Mat", qty = 1, unitCost = 80, isVendor = false, vendorUnit = 90 },
                    [993303] = { itemID = 993303, name = "Pure AH Mat", qty = 1, unitCost = 100, isVendor = false },
                },
                180, 250, "TestEcon", {}, 250
            )
            check(mHr.observedHours24h == 4 and mHr.profitableHours24h == 4,
                "LIST-030: 24h stability caps hourly prices at vendorUnit (90+100 < 250 across all 4 hours)")

            -- Capital-constrained portfolio ranks by marginalProfit / marginalCost (not / ahSpend)
            local rowMixed = {
                key = "mixed_low_roi", name = "Mixed Low ROI", avgVendor = 10500, minVendor = 10500, maxVendor = 10500,
                avgProfit = 500, craftCost = 10000, moatTier = "steady",
                leafReagents = {
                    [993399] = { itemID = 993399, name = "Vendor Mat", qty = 1, unitCost = 9900, isVendor = true },
                    [993305] = { itemID = 993305, name = "Cheap AH Mat", qty = 1, unitCost = 100, isVendor = false },
                },
            }
            local rowHighROI = {
                key = "pure_high_roi", name = "Pure High ROI", avgVendor = 20000, minVendor = 20000, maxVendor = 20000,
                avgProfit = 10000, craftCost = 10000, moatTier = "steady",
                leafReagents = {
                    [993304] = { itemID = 993304, name = "AH Mat", qty = 1, unitCost = 10000, isVendor = false },
                },
            }
            local planCap = VC.OptimizePortfolio({ rowMixed, rowHighROI }, { budgetCopper = 10000, econKey = "TestEcon" })
            check(planCap.byKey["pure_high_roi"] ~= nil and planCap.byKey["mixed_low_roi"] == nil and planCap.totalProfit == 10000,
                "LIST-030: budget-capped OptimizePortfolio picks 100% ROI pure AH (10g) over 5% ROI mixed (50s)")

            -- LIST-037-SLM: H.recordBought splits AH lots (5 @ 80c) vs Vendor backstop lots (5 @ 100c)
            local rowSplit = {
                key = "split_ah_vendor", name = "Split AH+Vendor", avgVendor = 250, minVendor = 250, maxVendor = 250,
                avgProfit = 90, craftCost = 160, moatTier = "steady",
                leafReagents = {
                    [993302] = { itemID = 993302, name = "Backstop Mat", qty = 2, unitCost = 80, isVendor = false, vendorUnit = 100 },
                },
            }
            local planSplit = VC.OptimizePortfolio({ rowSplit }, { maxCraftsPerRecipe = 5, econKey = "TestEcon" })
            local splitBuy = planSplit.buyList and planSplit.buyList[993302]
            local splitCap = planSplit.buyCapsByItemID and planSplit.buyCapsByItemID[993302]
            check(splitBuy and splitBuy.qty == 10 and splitBuy.ahQty == 5 and splitBuy.vendorQty == 5
                and splitBuy.ahMaxUnit == 80 and splitBuy.vendorMaxUnit == 100 and splitBuy.isVendor == false,
                "LIST-037-SLM: recordBought tracks ahQty=5@80c separately from vendorQty=5@100c across straddling lots")
            check(splitCap and splitCap.totalQty == 5 and splitCap.maxBuyUnit == 80,
                "LIST-037-SLM: buyCapsByItemID includes strictly ahQty=5 and ahMaxUnit=80 (excludes vendor-backstop units)")

            ns.GetSavedItemLots = origLots
            if ns.Pricing then
                ns.Pricing.GetItemSnapshotDepth = origSnapDepth
                ns.Pricing.GetItemHeatStrip24h = origHeat
            end
            ns.GetCanonicalItemPrice = origCan
        end

        -- LIST-027, LIST-031, LIST-042-RS, LIST-043: RecipeStats economy, dynamic AH cut, sourceCostSort, Buy-mode movers, personalSalesSpan, enchant window metadata, qty==0 demand
        do
            -- LIST-042-RS: sourceCostSort sorts Favor-only recipes cleanly ahead of nil
            local favRow = { key = "fav10", name = "Fav10", prof = "alchemy", sourceBucket = "merchant", sourceCost = { currencies = { [ns.FAVOR_CURRENCY_ID or 3402] = 10 } } }
            local favRow50 = { key = "fav50", name = "Fav50", prof = "alchemy", sourceBucket = "merchant", sourceCost = { currencies = { [ns.FAVOR_CURRENCY_ID or 3402] = 50 } } }
            local copRow = { key = "cop500", name = "Cop500", prof = "alchemy", sourceBucket = "vendor", buyCostCopper = 500 }
            local nilRow = { key = "nilcost", name = "NilCost", prof = "alchemy", sourceBucket = "ah" }
            local scAsc = ns.SuperListModel.FilterSort({ nilRow, favRow50, copRow, favRow }, {}, { key = "sourceCostSort", ascending = true })
            check(scAsc[1].key == "cop500" and scAsc[2].key == "fav10" and scAsc[3].key == "fav50" and scAsc[4].key == "nilcost",
                "LIST-042-RS: sourceCostSort orders copper < Favor-only < nil/unknown")

            -- LIST-043: Enchant QuickLook populates window/slotCount/startSlot/startDay even on skipOutputMarket
            local enchRec = { spellID = 993401, outputItemID = nil, isEnchant = true, name = "Synth Ench", prof = "enchanting", reagents = {} }
            local qlEnch = ns.RecipeStats.BuildQuickLook({ recipe = enchRec, name = "Synth Ench" }, { economy = "Normal-Horde", window = "24h", now = 2000000 }, 2000000)
            check(qlEnch and qlEnch.window == "24h" and qlEnch.slotCount == 24 and qlEnch.startSlot ~= nil and qlEnch.startDay ~= nil,
                "LIST-043: BuildQuickLook populates window/slotCount/startSlot/startDay on skipOutputMarket enchants")

            -- LIST-027 + LIST-031: Neutral AH 15% cut in historical BuildQuickLook profits + econKey resolution + qty==0 demand * 2
            local origTrend = ns.MarketScan and ns.MarketScan.GetItemTrend7d
            local origCan = ns.GetCanonicalItemPrice
            local origVBuy = ns.GetVendorBuyPrice
            local origRVBuy = ns.GetRecipeVendorBuyPrice
            local nowT = 2000000
            local curDay = math.floor(nowT / 86400)
            local seenTrendEcon, seenCanEcon, usedUnlimitedVBuy = nil, nil, false
            ns.GetVendorBuyPrice = function(id, sv, allowLim)
                if id == 993411 then usedUnlimitedVBuy = (allowLim == false); return nil end
                return origVBuy and origVBuy(id, sv, allowLim)
            end
            ns.GetRecipeVendorBuyPrice = function(id, sv)
                if id == 993411 then return 5 end
                return origRVBuy and origRVBuy(id, sv)
            end
            ns.GetCanonicalItemPrice = function(id, econ)
                if id == 993410 or id == 993411 then seenCanEcon = econ; return { price = 1000, listed = 0, isAbsent = false } end
                return origCan and origCan(id, econ)
            end
            if ns.MarketScan then
                ns.MarketScan.GetItemTrend7d = function(id, econ)
                    seenTrendEcon = econ
                    if id == 993410 then
                        return { points = { { d = curDay, price = 1000, qty = 0, salesPerDay = 10 } } }
                    elseif id == 993411 then
                        return { points = { { d = curDay, price = 200, qty = 5 } } }
                    end
                    return { points = {} }
                end
            end
            local neuRec = { spellID = 993412, outputItemID = 993410, name = "Neutral Potion", prof = "alchemy", numMade = 2, reagents = { { 993411, 1 } } }
            local qlNeu = ns.RecipeStats.BuildQuickLook(
                { recipe = neuRec, outputItemID = 993410, numMade = 2 },
                { economy = "auto", econKey = "Normal-Horde:neutral", now = nowT },
                nowT
            )
            check(seenTrendEcon == "Normal-Horde:neutral" and seenCanEcon == "Normal-Horde:neutral",
                "LIST-027: quickLookState ignores 'auto' and resolves econKey across trend + canonical lookups")
            check(usedUnlimitedVBuy, "LIST-031: acquisitionQuote uses GetVendorBuyPrice(..., false) instead of GetRecipeVendorBuyPrice")
            -- 1000 * 2 * 0.85 - 200 = 1500
            eq(qlNeu and qlNeu.net and qlNeu.net.values[7], 1500,
                "LIST-031: BuildQuickLook historical profits apply 15% Neutral AH cut with batch rounding (1000*2*0.85 - 200 = 1500)")
            -- qty == 0 with rate = 10 -> min(999, 10 * 2) = 20 (strictly higher than qty == 1 -> 10)
            eq(qlNeu and qlNeu.demand and qlNeu.demand.values[7], 20,
                "LIST-043: setQuickLookMarket sets qty==0 demandValues to min(999, rate*2)")

            -- LIST-042-RS: BuildWritQuickLook skips addCraftMovers when row.mode == 'Buy'
            local writRec = { spellID = 993420, outputItemID = 993421, prof = "alchemy", numMade = 2, reagents = { { 993411, 3 } } }
            local writObj = { itemID = 993422, requiredItemID = 993421, qty = 3, rep = 50, prof = "alchemy", spellID = 993420, numMade = 2, reagents = { { 993411, 3 } } }
            local qlWritBuy = ns.RecipeStats.BuildWritQuickLook({ writ = writObj, writID = 993422, reqItemID = 993421, reqQty = 3, mode = "Buy" }, { economy = "Normal-Horde", now = nowT }, nowT)
            local qlWritCraft = ns.RecipeStats.BuildWritQuickLook({ writ = writObj, writID = 993422, reqItemID = 993421, reqQty = 3, mode = "Craft" }, { economy = "Normal-Horde", now = nowT }, nowT)
            eq(#(qlWritBuy and qlWritBuy.movers or {}), 2, "LIST-042-RS: BuildWritQuickLook in Buy mode omits sub-recipe craft movers")
            eq(#(qlWritCraft and qlWritCraft.movers or {}), 3, "LIST-042-RS: BuildWritQuickLook in Craft mode includes sub-recipe craft movers")

            -- LIST-043: personalSalesSpan honors readOnly/saleDisabled, charKey='all'/nil, and 0-fills covered empty slots when >=1 sale exists
            local origAn = ns.Analytics
            local mockStore = {
                readOnly = false,
                db = { stats = { firstLive = { ["Normal-Horde-Forever-Alt"] = nowT - 10 * 86400 }, disabled = {} } },
                DayKey = function(t) return math.floor(t / 86400) end,
                DeriveEcon = function(c) return c:match("^([^%-]+%-[^%-]+)") end,
                IterDays = function(_, _, visit)
                    visit(nil, {
                        { type = "AH_SELL", itemID = 993430, econ = "Normal-Horde", char = "Normal-Horde-Forever-BankAlt", time = nowT - 86400, qty = 4 },
                    })
                end,
            }
            ns.Analytics = { Store = mockStore }
            if ns.MarketScan then
                ns.MarketScan.GetItemTrend7d = function() return { points = {} } end
            end
            local recPS = { spellID = 993431, outputItemID = 993430, name = "PS Test", prof = "alchemy", reagents = {} }
            local qlPS = ns.RecipeStats.BuildQuickLook({ recipe = recPS, outputItemID = 993430 }, { economy = "Normal-Horde", charKey = "all", now = nowT }, nowT)
            check(qlPS and qlPS.salesSource == "Personal sales" and qlPS.sales.values[6] == 4 and qlPS.sales.values[7] == 0,
                "LIST-043: personalSalesSpan matches bank-alt sales for charKey='all' and 0-fills covered empty day 7")
            mockStore.readOnly = true
            local qlRO = ns.RecipeStats.BuildQuickLook({ recipe = recPS, outputItemID = 993430 }, { economy = "Normal-Horde", charKey = "all", now = nowT }, nowT)
            check(qlRO and qlRO.sales and qlRO.sales.count == 0,
                "LIST-043: personalSalesSpan skips ledger when store.readOnly == true")
            mockStore.readOnly = false
            mockStore.db.stats.disabled.AH_SELL = true
            local qlDis = ns.RecipeStats.BuildQuickLook({ recipe = recPS, outputItemID = 993430 }, { economy = "Normal-Horde", charKey = "all", now = nowT }, nowT)
            check(qlDis and qlDis.sales and qlDis.sales.count == 0,
                "LIST-043: personalSalesSpan skips ledger when AH_SELL capture is disabled")

            ns.Analytics = origAn
            if ns.MarketScan then ns.MarketScan.GetItemTrend7d = origTrend end
            ns.GetCanonicalItemPrice = origCan
            ns.GetVendorBuyPrice = origVBuy
            ns.GetRecipeVendorBuyPrice = origRVBuy
        end
    end
end
print("WP3 model: " .. checks .. " assertions, 0 failures")
