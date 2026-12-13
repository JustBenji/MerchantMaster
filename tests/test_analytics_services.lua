-- End-to-end and safety test suite for MerchantMaster Analytics Player Services.
-- Pure ASCII only; all character names, realms, items, and gold amounts are synthetic.

local _srcInfo = debug and debug.getinfo(1, "S").source or ""
local testsDir = (_srcInfo:sub(1, 1) == "@" and _srcInfo:sub(2):match("^(.*[/\\])")) or "./"
local root = testsDir .. "../"

local assertions = 0
local scenarios = 0

local function check(cond, msg)
    assertions = assertions + 1
    if not cond then
        error("ASSERTION FAILED [" .. assertions .. "]: " .. tostring(msg), 2)
    end
end

local function eq(got, expected, msg)
    check(got == expected, (msg or "value") .. ": got " .. tostring(got) .. ", expected " .. tostring(expected))
end

local function stripColor(s)
    return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
end

---------------------------------------------------------------------------------------------------
-- Part 1: Deterministic Capture + Store + Transfer + Inventory + Model Harness (Scenarios 1-14)
---------------------------------------------------------------------------------------------------
local savedGlobals = {}
for k, v in pairs(_G) do savedGlobals[k] = v end

do
    local now = 1794500000
    _G.time = function(t)
        if type(t) == "table" then return os.time(t) end
        return now
    end
    _G.date = os.date
    _G.GetTime = function() return now end
    _G.GetRealmName = function() return "RealmOne" end
    _G.GetRealZoneText = function() return "Orgrimmar" end
    _G.GetSubZoneText = function() return "Valley of Strength" end
    _G.CreateFrame = function()
        return {
            SetScript = function() end,
            RegisterEvent = function() end,
            UnregisterEvent = function() end,
        }
    end
    _G.hooksecurefunc = function(tblOrName, nameOrFn, maybeFn)
        if type(tblOrName) == "string" then
            local orig = _G[tblOrName]
            local hook = nameOrFn
            _G[tblOrName] = function(...)
                local r1, r2, r3, r4
                if orig then r1, r2, r3, r4 = orig(...) end
                hook(...)
                return r1, r2, r3, r4
            end
        elseif type(tblOrName) == "table" and type(nameOrFn) == "string" and type(maybeFn) == "function" then
            local orig = tblOrName[nameOrFn]
            tblOrName[nameOrFn] = function(...)
                local r1, r2, r3, r4
                if orig then r1, r2, r3, r4 = orig(...) end
                maybeFn(...)
                return r1, r2, r3, r4
            end
        end
    end

    local charKey = "Normal-Horde-RealmOne-CrafterOne"
    local altKey = "Normal-Horde-RealmOne-AltBank"
    local econKey = "Normal-Horde"

    local ITEM_NAMES = {
        [12363] = "Arcane Crystal",
        [12359] = "Thorium Bar",
        [12360] = "Arcanite Bar",
        [16006] = "Delicate Arcanite Converter",
        [2001] = "Customer Herb",
        [2002] = "Crafter Vial",
        [2003] = "Service Elixir",
        [3001] = "Raw Crystal",
        [3002] = "Refined Bar",
        [3003] = "Final Converter",
        [4001] = "Enchant Dust",
        [5001] = "Swap Give Item",
        [5002] = "Swap Take Item",
        [6001] = "Teardown Blade",
        [7001] = "Mob Loot Gem",
        [8001] = "Mail Guard Ore",
        [9001] = "Kept Output Flask",
    }

    local RECIPE_BY_SPELL = {
        [17187] = {
            name = "Transmute: Arcanite",
            prof = "Alchemy",
            outputItemID = 12360,
            reagents = { { itemID = 12363, qty = 1 }, { itemID = 12359, qty = 1 } },
        },
        [20030] = {
            name = "Craft Service Elixir",
            prof = "Alchemy",
            outputItemID = 2003,
            reagents = { { itemID = 2001, qty = 1 }, { itemID = 2002, qty = 1 } },
        },
        [30020] = {
            name = "Smelt Refined Bar",
            prof = "Alchemy",
            outputItemID = 3002,
            reagents = { { itemID = 3001, qty = 2 } },
        },
        [30030] = {
            name = "Assemble Final Converter",
            prof = "Engineering",
            outputItemID = 3003,
            reagents = { { itemID = 3002, qty = 1 } },
        },
        [13898] = {
            name = "Enchant Weapon - Fiery Weapon",
            prof = "Enchanting",
            reagents = { { itemID = 4001, qty = 2 } },
        },
    }

    local host = {
        Analytics = {},
        app = { charKey = charKey },
        DetectActiveEconomy = function() return econKey end,
        GetItemMarketPrice = function() return 0 end,
        GetVendorSellPrice = function() return 10 end,
        ItemName = function(id) return ITEM_NAMES[id] or ("Item " .. tostring(id)) end,
        ITEM_IDS_BY_NAME = {},
        RECIPES_BY_OUTPUT = {},
    }
    for id, nm in pairs(ITEM_NAMES) do
        host.ITEM_IDS_BY_NAME[nm] = id
    end

    _G.MerchantMasterAPI = { API_VERSION = 1, ns = host }
    _G.MerchantMasterDB = {
        chars = {
            [charKey] = { name = "CrafterOne", faction = "Horde", economy = econKey },
            [altKey] = { name = "AltBank", faction = "Horde", economy = econKey },
        },
        itemIDs = host.ITEM_IDS_BY_NAME,
    }
    _G.MerchantMasterLedgerDB = {}

    assert(loadfile(root .. "Analytics/Store.lua"))("MerchantMaster", host)
    assert(loadfile(root .. "Analytics/Inventory.lua"))("MerchantMaster", host)
    assert(loadfile(root .. "Analytics/Transfer.lua"))("MerchantMaster", host)
    assert(loadfile(root .. "Analytics/Model.lua"))("MerchantMaster", host)

    local S = assert(host.Analytics.Store)
    local Inv = assert(host.Analytics.Inventory)
    local T = assert(host.Analytics.Transfer)
    local M = assert(host.Analytics.Model)

    -- Inject synthetic spell recipes into Model.GetIndexes() for Capture craft/enchant paths
    local origGetIndexes = M.GetIndexes
    M.GetIndexes = function()
        local idx = origGetIndexes()
        idx.RECIPE_BY_SPELL = idx.RECIPE_BY_SPELL or {}
        for sp, rec in pairs(RECIPE_BY_SPELL) do
            idx.RECIPE_BY_SPELL[sp] = rec
        end
        return idx
    end

    -- Mock state variables
    local moneyVal = 100000
    local bagCounts = {}
    local tradeState = {
        partner = "",
        playerGold = 0,
        targetGold = 0,
        playerItems = {},
        targetItems = {},
        playerSlot7 = nil,
        targetSlot7 = nil,
    }
    local composeState = {
        money = 0,
        cod = 0,
        postage = 0,
        items = {},
    }
    local inboxState = {
        items = {},
    }
    local lootState = {
        slots = {},
    }
    local mailFrameOpen = false

    _G.GetMoney = function() return moneyVal end
    _G.GetItemCount = function(id) return bagCounts[id] or 0 end
    _G.UnitName = function(unit)
        if unit == "player" then return "CrafterOne" end
        if unit == "NPC" then return tradeState.partner end
        return nil
    end
    _G.C_Container = {
        GetContainerNumSlots = function(bag)
            if bag == 0 then return 16 end
            return 0
        end,
        GetContainerItemInfo = function(bag, slot)
            if bag ~= 0 then return nil end
            local ordered = {}
            for id, qty in pairs(bagCounts) do
                if qty and qty > 0 then ordered[#ordered + 1] = id end
            end
            table.sort(ordered)
            local id = ordered[slot]
            if id then return { itemID = id, stackCount = bagCounts[id] } end
            return nil
        end,
    }
    _G.GetNumTradeSlots = function() return 6 end
    _G.GetTradePlayerItemInfo = function(slot)
        if slot == 7 and tradeState.playerSlot7 then
            local e = tradeState.playerSlot7
            return e.name, nil, e.qty or 1, 3, true, e.enchant
        end
        local it = tradeState.playerItems[slot]
        if not it then return nil end
        return ITEM_NAMES[it.itemID] or ("Item " .. it.itemID), nil, it.qty or 1, 3, true
    end
    _G.GetTradePlayerItemLink = function(slot)
        if slot == 7 and tradeState.playerSlot7 and tradeState.playerSlot7.itemID then
            return "|Hitem:" .. tradeState.playerSlot7.itemID .. "::::::::|h[" .. (tradeState.playerSlot7.name or "Item") .. "]|h"
        end
        local it = tradeState.playerItems[slot]
        if not it then return nil end
        return "|Hitem:" .. it.itemID .. "::::::::|h[" .. (ITEM_NAMES[it.itemID] or "Item") .. "]|h"
    end
    _G.GetTradeTargetItemInfo = function(slot)
        if slot == 7 and tradeState.targetSlot7 then
            local e = tradeState.targetSlot7
            return e.name, nil, e.qty or 1, 3, e.enchant
        end
        local it = tradeState.targetItems[slot]
        if not it then return nil end
        return ITEM_NAMES[it.itemID] or ("Item " .. it.itemID), nil, it.qty or 1, 3, true
    end
    _G.GetTradeTargetItemLink = function(slot)
        if slot == 7 and tradeState.targetSlot7 and tradeState.targetSlot7.itemID then
            return "|Hitem:" .. tradeState.targetSlot7.itemID .. "::::::::|h[" .. (tradeState.targetSlot7.name or "Item") .. "]|h"
        end
        local it = tradeState.targetItems[slot]
        if not it then return nil end
        return "|Hitem:" .. it.itemID .. "::::::::|h[" .. (ITEM_NAMES[it.itemID] or "Item") .. "]|h"
    end
    _G.GetPlayerTradeMoney = function() return tradeState.playerGold end
    _G.GetTargetTradeMoney = function() return tradeState.targetGold end

    _G.ATTACHMENTS_MAX_SEND = 12
    _G.ATTACHMENTS_MAX_RECEIVE = 12
    _G.GetSendMailMoney = function() return composeState.money end
    _G.GetSendMailCOD = function() return composeState.cod end
    _G.SetSendMailMoney = function(v) composeState.money = v or 0 end
    _G.SetSendMailCOD = function(v) composeState.cod = v or 0 end
    _G.GetSendMailPrice = function() return composeState.postage end
    _G.GetSendMailItem = function(slot)
        local it = composeState.items[slot]
        if not it then return nil end
        return ITEM_NAMES[it.itemID] or ("Item " .. it.itemID), it.itemID, nil, it.qty or 1
    end
    _G.GetSendMailItemLink = function(slot)
        local it = composeState.items[slot]
        if not it then return nil end
        return "|Hitem:" .. it.itemID .. "::::::::|h[" .. (ITEM_NAMES[it.itemID] or "Item") .. "]|h"
    end
    _G.SendMail = function(recipient, subject, body)
        -- Real WoW deducts postage + attached gold on send
        moneyVal = moneyVal - (composeState.postage or 0) - (composeState.money or 0)
        for _, it in ipairs(composeState.items) do
            if it and it.itemID and (it.qty or 0) > 0 then
                bagCounts[it.itemID] = math.max(0, (bagCounts[it.itemID] or 0) - it.qty)
            end
        end
        composeState.money = 0
        composeState.cod = 0
        composeState.postage = 0
        composeState.items = {}
    end

    _G.GetInboxNumItems = function() return #inboxState.items end
    _G.GetInboxHeaderInfo = function(index)
        local m = inboxState.items[index]
        if not m then return nil end
        local hasItem = m.hasItem
        if hasItem == nil then hasItem = m.attachments and #m.attachments or 0 end
        return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, m.daysLeft or 30,
            hasItem, m.wasRead == true, m.wasReturned == true, false,
            (m.canReply ~= false), m.isGM == true
    end
    _G.GetInboxInvoiceInfo = function(index)
        local m = inboxState.items[index]
        if not m or not m.invoice then return nil end
        local iv = m.invoice
        return iv.typ, iv.name, iv.player, iv.bid, iv.buyout, iv.deposit, iv.fee, iv.delay, iv.hour, iv.minute, iv.count, iv.commerce
    end
    _G.GetInboxItem = function(index, slot)
        local m = inboxState.items[index]
        if not m or not m.attachments then return nil end
        local att = m.attachments[slot]
        if not att then return nil end
        return att.name or ITEM_NAMES[att.itemID] or ("Item " .. att.itemID), att.itemID, nil, att.qty or 1
    end
    _G.GetInboxItemLink = function(index, slot)
        local m = inboxState.items[index]
        if not m or not m.attachments then return nil end
        local att = m.attachments[slot]
        if not att then return nil end
        return "|Hitem:" .. att.itemID .. "::::::::|h[" .. (att.name or ITEM_NAMES[att.itemID] or "Item") .. "]|h"
    end
    _G.TakeInboxMoney = function() end
    _G.TakeInboxItem = function() end
    _G.AutoLootMailItem = function() end
    _G.MailFrame = { IsShown = function() return mailFrameOpen end }

    _G.LOOT_SLOT_ITEM = 1
    _G.LOOT_SLOT_MONEY = 2
    _G.GetNumLootItems = function() return #lootState.slots end
    _G.GetLootSlotType = function(slot)
        local s = lootState.slots[slot]
        return s and s.typ or nil
    end
    _G.GetLootSlotLink = function(slot)
        local s = lootState.slots[slot]
        if not s or not s.itemID then return nil end
        return "|Hitem:" .. s.itemID .. "::::::::|h[" .. (ITEM_NAMES[s.itemID] or "Item") .. "]|h"
    end
    _G.GetLootSlotInfo = function(slot)
        local s = lootState.slots[slot]
        if not s then return nil end
        return nil, s.name or (s.itemID and ITEM_NAMES[s.itemID]) or "Loot", s.qty or 1, nil, nil, nil, nil, nil, nil, s.isCoin == true
    end

    assert(loadfile(root .. "Analytics/Capture.lua"))("MerchantMaster", host)
    local Cap = assert(host.Analytics.Capture)
    Cap._testReady = true
    Cap.InstallHooks()

    local function allRows()
        local out = {}
        S.IterDays(nil, nil, function(_, list)
            for _, r in ipairs(list) do out[#out + 1] = r end
        end)
        return out
    end

    local function resetState(startMoney)
        now = 1794500000
        moneyVal = startMoney or 100000
        bagCounts = {}
        tradeState = { partner = "", playerGold = 0, targetGold = 0, playerItems = {}, targetItems = {}, playerSlot7 = nil, targetSlot7 = nil }
        composeState = { money = 0, cod = 0, postage = 0, items = {} }
        inboxState = { items = {} }
        lootState = { slots = {} }
        mailFrameOpen = false
        _G.MerchantMasterDB.chars = {
            [charKey] = { name = "CrafterOne", faction = "Horde", economy = econKey },
            [altKey] = { name = "AltBank", faction = "Horde", economy = econKey },
        }
        _G.MerchantMasterLedgerDB = {}
        S.Init()
        S.InitRecon(charKey, moneyVal)
        Cap.OnEvent(nil, "PLAYER_MONEY")
        M.Invalidate()
    end

    local function assertZeroReconDrift(label)
        local recon = S.db.stats.recon[charKey]
        check(recon ~= nil and recon.gold ~= nil, label .. ": recon state initialized")
        eq(recon.gold + (recon.recorded or 0), moneyVal, label .. ": recon gold + recorded matches live gold")
        local adj = S.ReconcileGold(charKey, moneyVal, "Check " .. label)
        eq(adj, nil, label .. ": zero reconciliation adjustment expected")
    end

    local function doTrade(partner, giveItems, takeItems, playerGold, targetGold)
        tradeState.partner = partner
        tradeState.playerItems = giveItems or {}
        tradeState.targetItems = takeItems or {}
        tradeState.playerGold = playerGold or 0
        tradeState.targetGold = targetGold or 0
        tradeState.playerSlot7 = nil
        tradeState.targetSlot7 = nil
        Cap.OnEvent(nil, "TRADE_SHOW")
        Cap.OnEvent(nil, "TRADE_ACCEPT_UPDATE", 1, 1)
        for _, it in ipairs(giveItems or {}) do
            bagCounts[it.itemID] = math.max(0, (bagCounts[it.itemID] or 0) - it.qty)
        end
        for _, it in ipairs(takeItems or {}) do
            bagCounts[it.itemID] = (bagCounts[it.itemID] or 0) + it.qty
        end
        moneyVal = moneyVal - (playerGold or 0) + (targetGold or 0)
        Cap.OnEvent(nil, "UI_INFO_MESSAGE", 0, "Trade complete.")
        Cap.OnEvent(nil, "TRADE_CLOSED")
        Cap.OnEvent(nil, "PLAYER_MONEY")
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")
    end

    local function doCraft(spellID, casts)
        casts = casts or 1
        local rec = RECIPE_BY_SPELL[spellID]
        assert(rec, "unknown test recipe " .. tostring(spellID))
        for _ = 1, casts do
            Cap.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-" .. tostring(now), spellID)
            for _, rg in ipairs(rec.reagents or {}) do
                bagCounts[rg.itemID] = math.max(0, (bagCounts[rg.itemID] or 0) - rg.qty)
            end
            if rec.outputItemID and rec.outputItemID > 0 then
                bagCounts[rec.outputItemID] = (bagCounts[rec.outputItemID] or 0) + 1
                Cap.OnEvent(nil, "CHAT_MSG_LOOT", "You create: |Hitem:" .. rec.outputItemID .. "::::::::|h[" .. (ITEM_NAMES[rec.outputItemID] or "Item") .. "]|h.")
            end
        end
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")
    end

    local function runScenario(name, fn)
        resetState(100000)
        fn()
        scenarios = scenarios + 1
        print("PASS scenario " .. scenarios .. ": " .. name)
    end

    -----------------------------------------------------------------------------------------------
    -- Scenario 1: Trade Service end-to-end
    -- Mats in 0c + craft + output out with 1g50s fee -> exact +1g50s profit, 0c basis leak, 0c drift
    -----------------------------------------------------------------------------------------------
    runScenario("Trade Service end-to-end", function()
        doTrade("CustomerA", {}, { { itemID = 12363, qty = 2 }, { itemID = 12359, qty = 2 } }, 0, 0)
        now = now + 15
        doCraft(17187, 2)
        now = now + 20
        doTrade("CustomerA", { { itemID = 12360, qty = 2 } }, {}, 0, 15000)

        local pending = M.FindPendingServices()
        eq(#pending, 1, "S1 pending service count")
        eq(pending[1].counterparty, "CustomerA", "S1 counterparty")
        eq(pending[1].feeCopper, 15000, "S1 pending feeCopper")
        eq(pending[1].ownCogsCopper, 0, "S1 pending ownCogsCopper")
        eq(pending[1].netProfitCopper, 15000, "S1 pending netProfitCopper")

        local linkRes = S.LinkServiceGroup(pending[1].entries)
        check(linkRes and linkRes.ok and type(linkRes.groupID) == "string", "S1 LinkServiceGroup succeeded")
        eq(#M.FindPendingServices(), 0, "S1 linked candidate removed from pending list")

        local ov = M.Compute("overview", { period = "all", knownCostOnly = false })
        eq(ov.kpis.profit, 15000, "S1 overview profit == +1g50s")
        local svcLed = M.QueryLedger({ period = "all", ledgerPreset = "services" }, 0, 500)
        eq(svcLed.totals.profit, 15000, "S1 services ledger profit == +1g50s")
        eq(svcLed.totals.cogs, 0, "S1 services ledger cogs == 0c")

        eq(S.Basis(econKey, 12363), 0, "S1 Arcane Crystal basis qty == 0")
        eq(S.Basis(econKey, 12359), 0, "S1 Thorium Bar basis qty == 0")
        eq(S.Basis(econKey, 12360), 0, "S1 Arcanite Bar basis qty == 0")
        assertZeroReconDrift("S1")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 2: Mail Service end-to-end across 60+ minute gap
    -- Multi-attachment MAIL_ITEM in (2 items) -> craft -> MAIL_ITEM out -> +24g fee
    -----------------------------------------------------------------------------------------------
    runScenario("Mail Service end-to-end across 60+ minute gap", function()
        -- Incoming 2-attachment mail from CustomerA
        mailFrameOpen = true
        inboxState.items = {
            {
                sender = "CustomerA",
                subject = "Please transmute arcanite",
                money = 0,
                cod = 0,
                attachments = {
                    { itemID = 12363, qty = 4 },
                    { itemID = 12359, qty = 4 },
                },
            },
        }
        Cap.OnEvent(nil, "MAIL_SHOW")
        Cap._preTakeMail(1)
        bagCounts[12363] = (bagCounts[12363] or 0) + 4
        bagCounts[12359] = (bagCounts[12359] or 0) + 4
        inboxState.items = {}
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")
        Cap.OnEvent(nil, "MAIL_INBOX_UPDATE")
        mailFrameOpen = false

        local inMailCount = 0
        for _, r in ipairs(allRows()) do
            if r.type == "MAIL_ITEM" and r.extra.direction == "in" then
                inMailCount = inMailCount + 1
                eq(r.total, 0, "S2 incoming MAIL_ITEM is 0c")
                eq(r.extra.mailSubject, "Please transmute arcanite", "S2 incoming mailSubject preserved")
            end
        end
        eq(inMailCount, 2, "S2 multi-attachment mail emitted 2 MAIL_ITEM in rows")
        eq(S.db.roll[S.DayKey(now)], nil, "S2 MAIL_ITEM does not allocate DB.roll")

        -- 75-minute gap before crafting
        now = now + 4500
        doCraft(17187, 4)

        -- Mail crafted output back to CustomerA (postage 0 so pure +24g service fee check stays exact,
        -- plus test non-zero postage tracking separately via recon)
        now = now + 300
        mailFrameOpen = true
        composeState.money = 0
        composeState.cod = 0
        composeState.postage = 0
        composeState.items = { { itemID = 12360, qty = 4 } }
        Cap.OnEvent(nil, "MAIL_SEND_INFO_UPDATE")
        _G.SendMail("CustomerA", "Your Arcanite Bars", "Enjoy")
        Cap.OnEvent(nil, "MAIL_SEND_SUCCESS")
        mailFrameOpen = false

        -- 20-minute gap, then CustomerA mails +24g (240000c) fee
        now = now + 1200
        mailFrameOpen = true
        inboxState.items = {
            {
                sender = "CustomerA",
                subject = "Tip for craft",
                money = 240000,
                cod = 0,
                attachments = {},
            },
        }
        Cap.OnEvent(nil, "MAIL_SHOW")
        Cap._preTakeMail(1)
        moneyVal = moneyVal + 240000
        inboxState.items = {}
        Cap.OnEvent(nil, "PLAYER_MONEY")
        Cap.OnEvent(nil, "MAIL_INBOX_UPDATE")
        mailFrameOpen = false

        local pending = M.FindPendingServices()
        eq(#pending, 1, "S2 pending mail service detected across 95m gap")
        eq(pending[1].channel, "Mail", "S2 channel == Mail")
        eq(pending[1].feeCopper, 240000, "S2 pending fee == 24g")
        eq(pending[1].ownCogsCopper, 0, "S2 pending ownCogs == 0c")
        eq(pending[1].netProfitCopper, 240000, "S2 pending netProfit == 24g")
        eq(#pending[1].entries, 5, "S2 all 5 legs (2 mat_in, 1 craft, 1 output_out, 1 fee) correlated")

        local linkRes = S.LinkServiceGroup(pending[1].entries)
        check(linkRes and linkRes.ok, "S2 LinkServiceGroup ok")

        local ov = M.Compute("overview", { period = "all", knownCostOnly = false })
        eq(ov.kpis.profit, 240000, "S2 overview profit == +24g")
        local svcLed = M.QueryLedger({ period = "all", ledgerPreset = "services" }, 0, 500)
        eq(svcLed.totals.profit, 240000, "S2 services ledger profit == +24g")
        eq(S.Basis(econKey, 12363), 0, "S2 mat 12363 basis == 0")
        eq(S.Basis(econKey, 12359), 0, "S2 mat 12359 basis == 0")
        eq(S.Basis(econKey, 12360), 0, "S2 output 12360 basis == 0")
        assertZeroReconDrift("S2")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 3: Partial crafter-supplied mats COGS + zero double-counting in All & Services
    -- Also verifies kept-output craft (no double-count) and MAIL_ITEM output_out excess COGS
    -----------------------------------------------------------------------------------------------
    runScenario("Partial crafter-supplied mats COGS", function()
        -- Crafter buys 1x Crafter Vial (2002) for 50s (5000c)
        S.Append({ type = "AH_BUY", itemID = 2002, qty = 1, unit = 5000, total = -5000, time = now - 600, where = "Auction House", extra = { seller = "HerbSeller" } })
        moneyVal = moneyVal - 5000
        bagCounts[2002] = 1
        Cap.OnEvent(nil, "PLAYER_MONEY")

        -- CustomerA supplies 1x Customer Herb (2001) at 0c
        doTrade("CustomerA", {}, { { itemID = 2001, qty = 1 } }, 0, 0)
        now = now + 10
        doCraft(20030, 1)
        now = now + 10
        -- Return 1x Service Elixir (2003) at 0c + receive 2g (20000c) fee
        doTrade("CustomerA", { { itemID = 2003, qty = 1 } }, {}, 0, 0)
        now = now + 5
        doTrade("CustomerA", {}, {}, 0, 20000)

        local pending = M.FindPendingServices()
        eq(#pending, 1, "S3 pending candidate found")
        eq(pending[1].feeCopper, 20000, "S3 pending fee == 2g")
        eq(pending[1].ownCogsCopper, 5000, "S3 pending ownCogs == 50s")
        eq(pending[1].netProfitCopper, 15000, "S3 pending netProfit == +1g50s")

        local res = S.LinkServiceGroup(pending[1].entries)
        check(res and res.ok, "S3 LinkServiceGroup ok")

        local svcLed = M.QueryLedger({ period = "all", ledgerPreset = "services" }, 0, 500)
        local allLed = M.QueryLedger({ period = "all", ledgerPreset = "all" }, 0, 500)
        local ov = M.Compute("overview", { period = "all", knownCostOnly = false })
        eq(svcLed.totals.profit, 15000, "S3 Services preset profit == +1g50s")
        eq(allLed.totals.profit, 15000, "S3 All preset profit == +1g50s (zero double-counting)")
        eq(ov.kpis.profit, 15000, "S3 overview profit == +1g50s")
        eq(S.Basis(econKey, 2001), 0, "S3 customer mat basis == 0")
        eq(S.Basis(econKey, 2002), 0, "S3 crafter mat basis consumed == 0")
        eq(S.Basis(econKey, 2003), 0, "S3 returned output basis == 0")
        assertZeroReconDrift("S3-partial")

        -- Kept-output safety check (no output_out -> craft cost enters DB.basis, not expensed twice)
        resetState(100000)
        S.Append({ type = "AH_BUY", itemID = 2002, qty = 1, unit = 5000, total = -5000, time = now - 200, where = "Auction House", extra = {} })
        moneyVal = moneyVal - 5000
        local rMat = S.Append({ type = "TRADE_BUY", itemID = 2001, qty = 1, unit = 0, total = 0, time = now - 100, where = "Trade", extra = { counterparty = "CustomerA" } })
        local rCraft = S.Append({ type = "CRAFT", itemID = 9001, qty = 1, unit = 0, total = 0, time = now - 90, where = "Alchemy", extra = { reagents = { { itemID = 2001, qty = 1 }, { itemID = 2002, qty = 1 } } } })
        local rFee = S.Append({ type = "MONEY_TRANSFER", itemID = 0, qty = 0, unit = 0, total = 2000, time = now - 80, where = "Trade", extra = { counterparty = "CustomerA", direction = "in" } })
        moneyVal = moneyVal + 2000
        S.Append({ type = "AH_SELL", itemID = 9001, qty = 1, unit = 10000, total = 10000, time = now - 10, where = "Auction House", extra = { gross = 10000, fee = 0, buyer = "BuyerZ" } })
        moneyVal = moneyVal + 10000
        local lr = S.LinkServiceGroup({
            { eid = rMat.extra.eid, role = "mat_in" },
            { eid = rCraft.extra.eid, role = "craft" },
            { eid = rFee.extra.eid, role = "fee" },
        })
        check(lr and lr.ok, "S3 kept-output link ok")
        local keptOv = M.Compute("overview", { period = "all", knownCostOnly = false })
        -- Fee +2000 + AH_SELL (10000 - 5000 cogs) = +7000 (not +2000 double-counted)
        eq(keptOv.kpis.profit, 7000, "S3 kept-output profit == +7000 (zero double-count)")
        assertZeroReconDrift("S3-kept")

        -- MAIL_ITEM output_out consuming pre-bought crafter basis
        resetState(100000)
        S.Append({ type = "AH_BUY", itemID = 12360, qty = 1, unit = 3000, total = -3000, time = now - 200, where = "Auction House", extra = {} })
        moneyVal = moneyVal - 3000
        local rOut = S.Append({ type = "MAIL_ITEM", itemID = 12360, qty = 1, unit = 0, total = 0, time = now - 50, where = "Mail", extra = { counterparty = "CustomerA", direction = "out", nonCash = true } })
        local rMailFee = S.Append({ type = "MONEY_TRANSFER", itemID = 0, qty = 0, unit = 0, total = 24000, time = now - 40, where = "Mail", extra = { counterparty = "CustomerA", direction = "in" } })
        moneyVal = moneyVal + 24000
        local mlr = S.LinkServiceGroup({
            { eid = rOut.extra.eid, role = "output_out" },
            { eid = rMailFee.extra.eid, role = "fee" },
        })
        check(mlr and mlr.ok, "S3 MAIL_ITEM excess COGS link ok")
        eq(M.Compute("overview", { period = "all", knownCostOnly = false }).kpis.profit, 21000, "S3 MAIL_ITEM output_out excess COGS booked (24000 - 3000 = 21000)")
        eq(M.QueryLedger({ period = "all", ledgerPreset = "services" }, 0, 500).totals.profit, 21000, "S3 MAIL_ITEM output_out ledger profit == 21000")
        eq(S.Basis(econKey, 12360), 0, "S3 MAIL_ITEM output_out consumed basis == 0")
        assertZeroReconDrift("S3-mail-excess")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 4: Upfront fee ordering
    -- Fee arrives BEFORE mats & craft -> replay custody still computes exact profit
    -----------------------------------------------------------------------------------------------
    runScenario("Upfront fee ordering", function()
        S.Append({ type = "AH_BUY", itemID = 2002, qty = 1, unit = 4000, total = -4000, time = now - 600, where = "Auction House", extra = {} })
        moneyVal = moneyVal - 4000
        bagCounts[2002] = 1
        Cap.OnEvent(nil, "PLAYER_MONEY")

        -- 1. CustomerA pays 3g (30000c) upfront fee FIRST
        doTrade("CustomerA", {}, {}, 0, 30000)
        now = now + 10
        -- 2. CustomerA trades 1x Customer Herb (2001)
        doTrade("CustomerA", {}, { { itemID = 2001, qty = 1 } }, 0, 0)
        now = now + 10
        -- 3. Crafter crafts Service Elixir (2003) using customer 2001 + crafter 2002 (4000c)
        doCraft(20030, 1)
        now = now + 10
        -- 4. Crafter hands Service Elixir back at 0c
        doTrade("CustomerA", { { itemID = 2003, qty = 1 } }, {}, 0, 0)

        local pending = M.FindPendingServices()
        eq(#pending, 1, "S4 upfront fee candidate detected")
        eq(pending[1].feeCopper, 30000, "S4 pending upfront fee == 3g")
        eq(pending[1].ownCogsCopper, 4000, "S4 pending ownCogs == 40s")
        eq(pending[1].netProfitCopper, 26000, "S4 pending netProfit == +2g60s")

        local res = S.LinkServiceGroup(pending[1].entries)
        check(res and res.ok, "S4 LinkServiceGroup ok")
        eq(M.Compute("overview", { period = "all", knownCostOnly = false }).kpis.profit, 26000, "S4 overview profit == +2g60s")
        eq(M.QueryLedger({ period = "all", ledgerPreset = "services" }, 0, 500).totals.profit, 26000, "S4 services ledger profit == +2g60s")
        eq(S.Basis(econKey, 2001), 0, "S4 customer mat basis == 0")
        eq(S.Basis(econKey, 2002), 0, "S4 crafter mat basis == 0")
        eq(S.Basis(econKey, 2003), 0, "S4 output basis == 0")
        assertZeroReconDrift("S4")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 5: Multi-stage craft chain
    -- Mat A (3001) -> Intermediate B (3002) -> Final C (3003) handed back -> zero crafter basis leak
    -----------------------------------------------------------------------------------------------
    runScenario("Multi-stage craft chain", function()
        doTrade("CustomerA", {}, { { itemID = 3001, qty = 2 } }, 0, 0)
        now = now + 10
        doCraft(30020, 1) -- 2x 3001 -> 1x 3002
        now = now + 10
        doCraft(30030, 1) -- 1x 3002 -> 1x 3003
        now = now + 10
        doTrade("CustomerA", { { itemID = 3003, qty = 1 } }, {}, 0, 50000)

        local pending = M.FindPendingServices()
        eq(#pending, 1, "S5 multi-stage chain correlated into 1 candidate")
        eq(#pending[1].entries, 4, "S5 candidate includes mat_in + craft1 + craft2 + output_out")
        eq(pending[1].feeCopper, 50000, "S5 fee == 5g")
        eq(pending[1].ownCogsCopper, 0, "S5 ownCogs == 0c")
        eq(pending[1].netProfitCopper, 50000, "S5 netProfit == +5g")

        local res = S.LinkServiceGroup(pending[1].entries)
        check(res and res.ok, "S5 LinkServiceGroup ok")
        eq(M.Compute("overview", { period = "all", knownCostOnly = false }).kpis.profit, 50000, "S5 overview profit == +5g")
        eq(S.Basis(econKey, 3001), 0, "S5 Mat A basis == 0")
        eq(S.Basis(econKey, 3002), 0, "S5 Intermediate B basis == 0 (zero leak)")
        eq(S.Basis(econKey, 3003), 0, "S5 Final C basis == 0")
        assertZeroReconDrift("S5")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 6: Slot 7 Enchant (made == 0) + Rogue Pick Lock (1804) during Trade + fee
    -----------------------------------------------------------------------------------------------
    runScenario("Slot 7 Enchant and Rogue Pick Lock during Trade", function()
        -- Crafter buys 2x Enchant Dust (4001) at 1g each (20000c total)
        S.Append({ type = "AH_BUY", itemID = 4001, qty = 2, unit = 10000, total = -20000, time = now - 600, where = "Auction House", extra = {} })
        moneyVal = moneyVal - 20000
        bagCounts[4001] = 2
        Cap.OnEvent(nil, "PLAYER_MONEY")

        -- 6a: Slot 7 Enchant during Trade with CustomerA (5g fee)
        tradeState.partner = "CustomerA"
        tradeState.playerItems = {}
        tradeState.targetItems = {}
        tradeState.playerGold = 0
        tradeState.targetGold = 50000
        tradeState.targetSlot7 = { itemID = 12345, name = "Runeblade", qty = 1, enchant = "Fiery Weapon" }
        Cap.OnEvent(nil, "TRADE_SHOW")
        -- Cast Fiery Weapon enchant (spell 13898, made == 0) while trade is open
        Cap.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "ench-1", 13898)
        bagCounts[4001] = 0
        Cap.OnEvent(nil, "TRADE_ACCEPT_UPDATE", 1, 1)
        moneyVal = moneyVal + 50000
        Cap.OnEvent(nil, "UI_INFO_MESSAGE", 0, "Trade complete.")
        Cap.OnEvent(nil, "TRADE_CLOSED")
        Cap.OnEvent(nil, "PLAYER_MONEY")
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")

        -- 6b: Rogue Pick Lock (1804) during Trade with CustomerB (1g fee)
        now = now + 30
        tradeState.partner = "CustomerB"
        tradeState.playerItems = {}
        tradeState.targetItems = {}
        tradeState.playerGold = 0
        tradeState.targetGold = 10000
        tradeState.targetSlot7 = { itemID = 16885, name = "Heavy Junkbox", qty = 1 }
        Cap.OnEvent(nil, "TRADE_SHOW")
        Cap.OnEvent(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "pick-1", 1804)
        Cap.OnEvent(nil, "TRADE_ACCEPT_UPDATE", 1, 1)
        moneyVal = moneyVal + 10000
        Cap.OnEvent(nil, "UI_INFO_MESSAGE", 0, "Trade complete.")
        Cap.OnEvent(nil, "TRADE_CLOSED")
        Cap.OnEvent(nil, "PLAYER_MONEY")
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")

        local pending = M.FindPendingServices()
        eq(#pending, 2, "S6 both Slot 7 Enchant and Pick Lock detected as pending services")
        local candA, candB
        for _, c in ipairs(pending) do
            if c.counterparty == "CustomerA" then candA = c
            elseif c.counterparty == "CustomerB" then candB = c end
        end
        check(candA ~= nil and candB ~= nil, "S6 candidates exist for CustomerA and CustomerB")
        eq(candA.feeCopper, 50000, "S6 Enchant fee == 5g")
        eq(candA.ownCogsCopper, 20000, "S6 Enchant ownCogs == 2g")
        eq(candA.netProfitCopper, 30000, "S6 Enchant netProfit == +3g")
        eq(candB.feeCopper, 10000, "S6 Pick Lock fee == 1g")
        eq(candB.ownCogsCopper, 0, "S6 Pick Lock ownCogs == 0c")
        eq(candB.netProfitCopper, 10000, "S6 Pick Lock netProfit == +1g")

        check(S.LinkServiceGroup(candA.entries).ok, "S6 Enchant link ok")
        check(S.LinkServiceGroup(candB.entries).ok, "S6 Pick Lock link ok")
        eq(S.Basis(econKey, 4001), 0, "S6 Enchant Dust basis consumed == 0")
        eq(M.Compute("overview", { period = "all", knownCostOnly = false }).kpis.profit, 40000, "S6 combined profit == +4g (+3g enchant + +1g lockpick)")
        eq(M.QueryLedger({ period = "all", ledgerPreset = "services" }, 0, 500).totals.profit, 40000, "S6 services ledger profit == +4g")
        assertZeroReconDrift("S6")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 7: Two-sided Trade swap (#p.give > 0 and #p.take > 0) emits BOTH TRADE_BUY and TRADE_SELL
    -----------------------------------------------------------------------------------------------
    runScenario("Two-sided Trade swap emits both TRADE_BUY and TRADE_SELL", function()
        bagCounts[5001] = 2
        doTrade("CustomerA", { { itemID = 5001, qty = 2 } }, { { itemID = 5002, qty = 3 } }, 0, 10000)

        local sawBuy, sawSell = nil, nil
        for _, r in ipairs(allRows()) do
            if r.type == "TRADE_BUY" and r.itemID == 5002 then sawBuy = r
            elseif r.type == "TRADE_SELL" and r.itemID == 5001 then sawSell = r end
        end
        check(sawBuy ~= nil, "S7 TRADE_BUY emitted for taken item 5002")
        check(sawSell ~= nil, "S7 TRADE_SELL emitted for given item 5001")
        eq(sawBuy.qty, 3, "S7 TRADE_BUY qty == 3")
        eq(sawBuy.total, 0, "S7 TRADE_BUY netSpend == 0")
        eq(sawSell.qty, 2, "S7 TRADE_SELL qty == 2")
        eq(sawSell.total, 10000, "S7 TRADE_SELL netReceive == 1g")
        assertZeroReconDrift("S7")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 8: Trade teardown race preserves frozen items & gold
    -- TRADE_ACCEPT_UPDATE(1,1) -> wipe to empty/0 + CHANGED + ACCEPT(0,0) -> UI_INFO_MESSAGE("Trade complete.")
    -----------------------------------------------------------------------------------------------
    runScenario("Trade teardown race preserves frozen items and gold", function()
        bagCounts[6001] = 1
        tradeState.partner = "CustomerA"
        tradeState.playerItems = { { itemID = 6001, qty = 1 } }
        tradeState.targetItems = {}
        tradeState.playerGold = 0
        tradeState.targetGold = 25000
        tradeState.playerSlot7 = nil
        tradeState.targetSlot7 = nil

        Cap.OnEvent(nil, "TRADE_SHOW")
        Cap.OnEvent(nil, "TRADE_ACCEPT_UPDATE", 1, 1)

        -- Teardown wipe BEFORE Trade complete arrives!
        tradeState.playerItems = {}
        tradeState.targetItems = {}
        tradeState.playerGold = 0
        tradeState.targetGold = 0
        tradeState.partner = ""
        Cap.OnEvent(nil, "TRADE_PLAYER_ITEM_CHANGED", 1)
        Cap.OnEvent(nil, "TRADE_MONEY_CHANGED")
        Cap.OnEvent(nil, "TRADE_ACCEPT_UPDATE", 0, 0)

        -- Actual transfer lands
        bagCounts[6001] = 0
        moneyVal = moneyVal + 25000
        Cap.OnEvent(nil, "UI_INFO_MESSAGE", 0, "Trade complete.")
        Cap.OnEvent(nil, "TRADE_CLOSED")
        Cap.OnEvent(nil, "PLAYER_MONEY")
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")

        local found = nil
        for _, r in ipairs(allRows()) do
            if r.type == "TRADE_SELL" and r.itemID == 6001 then found = r end
        end
        check(found ~= nil, "S8 frozen TRADE_SELL survived teardown wipe")
        eq(found.qty, 1, "S8 frozen qty == 1")
        eq(found.total, 25000, "S8 frozen gold == 2g50s")
        eq(found.extra.counterparty, "CustomerA", "S8 frozen partner preserved")
        assertZeroReconDrift("S8")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 9: Mail false-positive guard
    -- AH expired, AH cancelled, Retrieving data (subjectPending), wasReturned, isGM, canReply=false, own-alt
    -----------------------------------------------------------------------------------------------
    runScenario("Mail false-positive guard emits zero MAIL_ITEM rows", function()
        mailFrameOpen = true
        local blockedMails = {
            {
                label = "AH expired return",
                mail = { sender = "Auction House", subject = "Auction expired: Mail Guard Ore", money = 0, cod = 0, attachments = { { itemID = 8001, qty = 1 } } },
            },
            {
                label = "AH cancelled return",
                mail = { sender = "Auction House", subject = "Auction cancelled: Mail Guard Ore", money = 0, cod = 0, attachments = { { itemID = 8001, qty = 1 } } },
            },
            {
                label = "Retrieving data (subjectPending)",
                mail = { sender = "CustomerA", subject = "Retrieving data", money = 0, cod = 0, attachments = { { itemID = 8001, qty = 1 } } },
            },
            {
                label = "wasReturned=true",
                mail = { sender = "CustomerA", subject = "Returned: mats", money = 0, cod = 0, wasReturned = true, attachments = { { itemID = 8001, qty = 1 } } },
            },
            {
                label = "isGM=true",
                mail = { sender = "GameMaster", subject = "Item restoration", money = 0, cod = 0, isGM = true, attachments = { { itemID = 8001, qty = 1 } } },
            },
            {
                label = "canReply=false",
                mail = { sender = "Brewmaster", subject = "Monthly gift", money = 0, cod = 0, canReply = false, attachments = { { itemID = 8001, qty = 1 } } },
            },
            {
                label = "own-alt mail",
                mail = { sender = "AltBank", subject = "Bank transfer", money = 0, cod = 0, attachments = { { itemID = 8001, qty = 1 } } },
            },
        }

        for i, tc in ipairs(blockedMails) do
            inboxState.items = { tc.mail }
            Cap.OnEvent(nil, "MAIL_SHOW")
            Cap._preTakeMail(1)
            bagCounts[8001] = (bagCounts[8001] or 0) + 1
            inboxState.items = {}
            Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")
            Cap.OnEvent(nil, "MAIL_INBOX_UPDATE")
            local mailItemCount = 0
            for _, r in ipairs(allRows()) do
                if r.type == "MAIL_ITEM" then mailItemCount = mailItemCount + 1 end
            end
            eq(mailItemCount, 0, "S9 blocked case [" .. tc.label .. "] emitted 0 MAIL_ITEM rows")
            now = now + 20
        end

        -- Control check: genuine external player item mail DOES emit MAIL_ITEM
        inboxState.items = {
            { sender = "CustomerA", subject = "Real mats", money = 0, cod = 0, attachments = { { itemID = 8001, qty = 2 } } },
        }
        Cap.OnEvent(nil, "MAIL_SHOW")
        Cap._preTakeMail(1)
        bagCounts[8001] = (bagCounts[8001] or 0) + 2
        inboxState.items = {}
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")
        Cap.OnEvent(nil, "MAIL_INBOX_UPDATE")
        mailFrameOpen = false

        local validCount = 0
        for _, r in ipairs(allRows()) do
            if r.type == "MAIL_ITEM" and r.itemID == 8001 and r.qty == 2 then validCount = validCount + 1 end
        end
        eq(validCount, 1, "S9 valid external player mail emitted 1 MAIL_ITEM row")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 10: lastMoney / LOOT_CLOSED race
    -- 24g Mail or Trade gold while lootSession open does NOT emit MONEY_LOOT; mob-loot items still record
    -----------------------------------------------------------------------------------------------
    runScenario("lastMoney and LOOT_CLOSED race blocks false MONEY_LOOT", function()
        -- 10a: Mail +24g while lootSession open with a real mob-loot item 7001
        lootState.slots = {
            { typ = 1, itemID = 7001, qty = 2, isCoin = false },
        }
        Cap.OnEvent(nil, "LOOT_OPENED")

        -- Receive 24g via Mail while lootSession is active (MailFrame closed right as LOOT_CLOSED fires)
        mailFrameOpen = true
        inboxState.items = {
            { sender = "CustomerA", subject = "Service fee", money = 240000, cod = 0, attachments = {} },
        }
        Cap.OnEvent(nil, "MAIL_SHOW")
        Cap._preTakeMail(1)
        moneyVal = moneyVal + 240000
        inboxState.items = {}
        Cap.OnEvent(nil, "PLAYER_MONEY")
        Cap.OnEvent(nil, "MAIL_INBOX_UPDATE")
        mailFrameOpen = false

        -- Real mob-loot item collected
        bagCounts[7001] = (bagCounts[7001] or 0) + 2
        lootState.slots = {}
        Cap.OnEvent(nil, "LOOT_SLOT_CLEARED", 1)
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")
        Cap.OnEvent(nil, "LOOT_CLOSED")

        -- 10b: Trade +24g while another lootSession is open
        now = now + 5
        lootState.slots = {
            { typ = 1, itemID = 7001, qty = 1, isCoin = false },
        }
        Cap.OnEvent(nil, "LOOT_OPENED")
        doTrade("CustomerB", {}, {}, 0, 240000)
        bagCounts[7001] = (bagCounts[7001] or 0) + 1
        lootState.slots = {}
        Cap.OnEvent(nil, "LOOT_SLOT_CLEARED", 1)
        Cap.OnEvent(nil, "BAG_UPDATE_DELAYED")
        Cap.OnEvent(nil, "LOOT_CLOSED")

        local moneyLootRows, transferRows = 0, 0
        for _, r in ipairs(allRows()) do
            if r.type == "MONEY_LOOT" then moneyLootRows = moneyLootRows + 1 end
            if r.type == "MONEY_TRANSFER" and r.total == 240000 then transferRows = transferRows + 1 end
        end
        eq(moneyLootRows, 0, "S10 zero MONEY_LOOT rows from Mail/Trade gold during open lootSession")
        eq(transferRows, 2, "S10 both 24g transfers recorded cleanly as MONEY_TRANSFER")

        local dayLoot = S.db.loot[S.DayKey(now)] and S.db.loot[S.DayKey(now)][charKey] or {}
        local mobItemQty = 0
        for k, qty in pairs(dayLoot) do
            if k:match("^7001|") then mobItemQty = mobItemQty + qty end
        end
        eq(mobItemQty, 3, "S10 real mob-loot item 7001 still recorded (2 + 1 == 3)")
        assertZeroReconDrift("S10")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 11: MM1 PackRows / UnpackDayString & Transfer.ExportBundle / Transfer.Import round-trip
    -- Preserves MAIL_ITEM, serviceGroup, serviceRole, mailSubject + cross-device salt collision safety
    -----------------------------------------------------------------------------------------------
    runScenario("MM1 packing and Transfer Export/Import round-trip", function()
        local day = S.DayKey(now)
        local rIn = S.Append({ type = "MAIL_ITEM", itemID = 12363, qty = 1, unit = 0, total = 0, time = now, where = "Mail", extra = { counterparty = "CustomerA", direction = "in", mailSubject = "Pls craft | special:1", nonCash = true } })
        local rCraft = S.Append({ type = "CRAFT", itemID = 12360, qty = 1, unit = 0, total = 0, time = now + 10, where = "Alchemy", extra = { reagents = { { itemID = 12363, qty = 1 } } } })
        local rOut = S.Append({ type = "MAIL_ITEM", itemID = 12360, qty = 1, unit = 0, total = 0, time = now + 20, where = "Mail", extra = { counterparty = "CustomerA", direction = "out", mailSubject = "Done | enjoy", nonCash = true } })
        local rFee = S.Append({ type = "MONEY_TRANSFER", itemID = 0, qty = 0, unit = 0, total = 240000, time = now + 30, where = "Mail", extra = { counterparty = "CustomerA", direction = "in", mailSubject = "Thanks!" } })

        local lr = S.LinkServiceGroup({
            { eid = rIn.extra.eid, role = "mat_in" },
            { eid = rCraft.extra.eid, role = "craft" },
            { eid = rOut.extra.eid, role = "output_out" },
            { eid = rFee.extra.eid, role = "fee" },
        })
        check(lr and lr.ok, "S11 LinkServiceGroup ok")
        local origGroup = lr.groupID

        -- PackRows / UnpackDayString round-trip
        local packed = S.PackDay(day)
        check(type(packed) == "string" and packed:sub(1, 4) == "MM1:", "S11 PackDay produces MM1 string")
        local unpacked = S.UnpackDayString(packed)
        eq(#unpacked, 4, "S11 UnpackDayString preserves all 4 rows")
        eq(unpacked[1].type, "MAIL_ITEM", "S11 unpacked row 1 is MAIL_ITEM")
        eq(unpacked[1].extra.serviceGroup, origGroup, "S11 unpacked serviceGroup preserved")
        eq(unpacked[1].extra.serviceRole, "mat_in", "S11 unpacked serviceRole preserved")
        eq(unpacked[1].extra.mailSubject, "Pls craft | special:1", "S11 unpacked mailSubject preserved")
        eq(unpacked[2].extra.serviceExpensed, true, "S11 unpacked serviceExpensed preserved")
        eq(unpacked[3].type, "MAIL_ITEM", "S11 unpacked row 3 is MAIL_ITEM")
        eq(unpacked[3].extra.serviceRole, "output_out", "S11 unpacked output_out role preserved")
        eq(unpacked[4].extra.serviceRole, "fee", "S11 unpacked fee role preserved")
        eq(unpacked[4].extra.mailSubject, "Thanks!", "S11 unpacked fee mailSubject preserved")

        -- Transfer.ExportBundle / Transfer.Import into a fresh device DB that ALREADY has a local service group
        local bundle = T.ExportBundle({})
        check(type(bundle) == "string" and bundle:sub(1, 5) == "MMX1:", "S11 Transfer.ExportBundle produces MMX1 payload")

        resetState(100000)
        local locMat = S.Append({ type = "TRADE_BUY", itemID = 12363, qty = 1, unit = 0, total = 0, time = now + 50, where = "Trade", extra = { counterparty = "CustomerB" } })
        local locFee = S.Append({ type = "MONEY_TRANSFER", itemID = 0, qty = 0, unit = 0, total = 5000, time = now + 60, where = "Trade", extra = { counterparty = "CustomerB", direction = "in" } })
        local locLink = S.LinkServiceGroup({ { eid = locMat.extra.eid, role = "mat_in" }, { eid = locFee.extra.eid, role = "fee" } })
        check(locLink and locLink.ok, "S11 device-2 local group created")

        local imp = T.Import(bundle)
        check(imp and imp.ok and imp.imported == 4 and imp.skipped == 0, "S11 Transfer.Import succeeded for all 4 rows")

        local importedGroups = {}
        local mailItemsImported, feeImported = 0, nil
        for _, r in ipairs(allRows()) do
            if r.extra and r.extra.counterparty == "CustomerA" then
                importedGroups[r.extra.serviceGroup] = true
                if r.type == "MAIL_ITEM" then mailItemsImported = mailItemsImported + 1 end
                if r.type == "MONEY_TRANSFER" and r.extra.serviceRole == "fee" then feeImported = r end
            end
        end
        eq(mailItemsImported, 2, "S11 both MAIL_ITEM rows imported")
        check(feeImported ~= nil and feeImported.extra.mailSubject == "Thanks!", "S11 imported fee retains mailSubject")
        local importedGroupID
        local groupCount = 0
        for g in pairs(importedGroups) do importedGroupID = g; groupCount = groupCount + 1 end
        eq(groupCount, 1, "S11 all imported CustomerA rows share 1 serviceGroup")
        check(importedGroupID ~= locLink.groupID, "S11 imported serviceGroup does not collide with device-2 local group")
        eq(M.Compute("overview", { period = "all", knownCostOnly = false }).kpis.profit, 245000, "S11 combined overview profit == 240000 + 5000")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 12: Store.UnlinkServiceGroup + Store.Correct("delete") + Store.Rebuild() idempotency
    -- + PruneBefore split-group safety
    -----------------------------------------------------------------------------------------------
    runScenario("UnlinkServiceGroup, Correct delete, Rebuild idempotency, and PruneBefore guard", function()
        S.Append({ type = "AH_BUY", itemID = 2002, qty = 1, unit = 5000, total = -5000, time = now - 86400, where = "Auction House", extra = {} })
        moneyVal = moneyVal - 5000
        local rMat = S.Append({ type = "TRADE_BUY", itemID = 2001, qty = 1, unit = 0, total = 0, time = now - 86400, where = "Trade", extra = { counterparty = "CustomerA" } })
        local rCraft = S.Append({ type = "CRAFT", itemID = 2003, qty = 1, unit = 0, total = 0, time = now, where = "Alchemy", extra = { reagents = { { itemID = 2001, qty = 1 }, { itemID = 2002, qty = 1 } } } })
        local rOut = S.Append({ type = "TRADE_SELL", itemID = 2003, qty = 1, unit = 0, total = 0, time = now + 10, where = "Trade", extra = { buyer = "CustomerA", counterparty = "CustomerA" } })
        local rFee = S.Append({ type = "MONEY_TRANSFER", itemID = 0, qty = 0, unit = 0, total = 20000, time = now + 20, where = "Trade", extra = { counterparty = "CustomerA", direction = "in" } })
        moneyVal = moneyVal + 20000

        local lr = S.LinkServiceGroup({
            { eid = rMat.extra.eid, role = "mat_in" },
            { eid = rCraft.extra.eid, role = "craft" },
            { eid = rOut.extra.eid, role = "output_out" },
            { eid = rFee.extra.eid, role = "fee" },
        })
        check(lr and lr.ok, "S12 initial link ok")

        -- PruneBefore refuses a cutoff splitting an active service group across days
        local splitPrune = S.PruneBefore(S.DayKey(now))
        check(splitPrune and splitPrune.ok == false, "S12 PruneBefore rejects cutoff splitting active serviceGroup")

        -- Rebuild idempotency (run twice)
        local snapProfit = M.Compute("overview", { period = "all", knownCostOnly = false }).kpis.profit
        local snapRecon = S.db.stats.recon[charKey].recorded
        eq(snapProfit, 15000, "S12 initial service profit == +1g50s")
        for i = 1, 2 do
            check(S.Rebuild().ok, "S12 Rebuild #" .. i .. " ok")
            eq(M.Compute("overview", { period = "all", knownCostOnly = false }).kpis.profit, snapProfit, "S12 Rebuild #" .. i .. " preserves profit")
            eq(S.db.stats.recon[charKey].recorded, snapRecon, "S12 Rebuild #" .. i .. " preserves recon")
            eq(S.Basis(econKey, 2001), 0, "S12 Rebuild #" .. i .. " keeps mat 2001 basis == 0")
            eq(S.Basis(econKey, 2002), 0, "S12 Rebuild #" .. i .. " keeps mat 2002 basis == 0")
            eq(S.Basis(econKey, 2003), 0, "S12 Rebuild #" .. i .. " keeps output 2003 basis == 0")
        end

        -- UnlinkServiceGroup clears tags cleanly and restores non-service replay (without shifting recon checkpoint)
        local unRes = S.UnlinkServiceGroup(lr.groupID)
        check(unRes and unRes.ok and unRes.count == 4, "S12 UnlinkServiceGroup cleared 4 rows")
        for _, r in ipairs(allRows()) do
            eq(r.extra.serviceGroup, nil, "S12 row unlinked: no serviceGroup")
            eq(r.extra.serviceRole, nil, "S12 row unlinked: no serviceRole")
            eq(r.extra.serviceExpensed, nil, "S12 row unlinked: no serviceExpensed")
        end
        eq(S.db.stats.recon[charKey].gold + (S.db.stats.recon[charKey].recorded or 0), moneyVal, "S12-after-unlink: recon matches live gold with 0c drift")

        -- Re-link 2-row group (mat_in + fee), then Correct("delete") on linked fee -> orphan mat_in auto-unlinked!
        local lr2 = S.LinkServiceGroup({
            { eid = rMat.extra.eid, role = "mat_in" },
            { eid = rFee.extra.eid, role = "fee" },
        })
        check(lr2 and lr2.ok, "S12 2-row relink ok")
        local delRes = S.Correct(rFee.extra.eid, { action = "delete" })
        check(delRes and delRes.ok, "S12 Correct(delete) on linked row succeeded")
        moneyVal = moneyVal - 20000 -- deleted unsettled fee cash removed from ledger
        for _, r in ipairs(allRows()) do
            if r.extra.eid == rMat.extra.eid then
                eq(r.extra.serviceGroup, nil, "S12 orphan mat_in automatically unlinked on anchor delete")
                eq(r.extra.serviceRole, nil, "S12 orphan mat_in role cleared")
            end
        end
        check(S.Rebuild().ok, "S12 Rebuild after delete ok")
        assertZeroReconDrift("S12-after-delete")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 13: Model.overview() day-union includes a day that ONLY has a service fee
    -----------------------------------------------------------------------------------------------
    runScenario("Model.overview day-union includes service-fee-only day", function()
        local day1Ts = now - 2 * 86400
        local day2Ts = now
        local day2Key = S.DayKey(day2Ts)

        -- Day 1: regular AH trade (creates DB.roll[day1])
        S.Append({ type = "AH_BUY", itemID = 12363, qty = 1, unit = 10000, total = -10000, time = day1Ts, where = "Auction House", extra = {} })
        S.Append({ type = "AH_SELL", itemID = 12363, qty = 1, unit = 15000, total = 15000, time = day1Ts + 100, where = "Auction House", extra = { gross = 15000, fee = 0, buyer = "BuyerOne" } })

        -- Day 2: ONLY MAIL_ITEM + MONEY_TRANSFER service fee
        local rIn = S.Append({ type = "MAIL_ITEM", itemID = 12359, qty = 2, unit = 0, total = 0, time = day2Ts - 120, where = "Mail", extra = { counterparty = "CustomerA", direction = "in", nonCash = true } })
        eq(S.db.roll[day2Key], nil, "S13 MAIL_ITEM alone does not allocate DB.roll[day2]")
        local rFee = S.Append({ type = "MONEY_TRANSFER", itemID = 0, qty = 0, unit = 0, total = 50000, time = day2Ts, where = "Mail", extra = { counterparty = "CustomerA", direction = "in", mailSubject = "Fee" } })
        check(S.LinkServiceGroup({ { eid = rIn.extra.eid, role = "mat_in" }, { eid = rFee.extra.eid, role = "fee" } }).ok, "S13 service link ok")

        eq(S.db.dayStats[day2Key][charKey].serviceFee, 50000, "S13 dayStats has 5g serviceFee on day2")
        -- Explicitly verify Model.overview() day-union when DB.roll[day2Key] is completely absent
        S.db.roll[day2Key] = nil
        M.Invalidate()
        eq(S.db.roll[day2Key], nil, "S13 day2 has nil DB.roll entry before overview union check")

        local todayOv = M.Compute("overview", { period = "today", knownCostOnly = false })
        eq(todayOv.kpis.profit, 50000, "S13 today overview includes service-only day profit == +5g")
        eq(todayOv.kpis.sales, 50000, "S13 today overview includes service-only day sales == 5g")
        local foundDay2Bar = false
        for _, pt in ipairs(todayOv.profitByDay or {}) do
            if pt.day == day2Key and pt.value == 50000 then foundDay2Bar = true end
        end
        check(foundDay2Bar, "S13 profitByDay contains service-only day bar (+5g)")

        local weekOv = M.Compute("overview", { period = "7d", knownCostOnly = false })
        eq(weekOv.kpis.profit, 55000, "S13 7d overview sums Day 1 (+5000) + Day 2 service-only (+50000) == 55000")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 14: Concurrent 2-customer correlation + dismissed persistence + own-alt exclusion
    -- + Inventory DUP_LEDGER audit guard
    -----------------------------------------------------------------------------------------------
    runScenario("Concurrent 2-customer correlation, dismiss persistence, own-alt exclusion, and DUP_LEDGER guard", function()
        -- Interleave CustomerA and CustomerB crafting the same item (12360)
        doTrade("CustomerA", {}, { { itemID = 12363, qty = 1 }, { itemID = 12359, qty = 1 } }, 0, 0)
        now = now + 5
        doTrade("CustomerB", {}, { { itemID = 12363, qty = 1 }, { itemID = 12359, qty = 1 } }, 0, 0)
        now = now + 5
        doCraft(17187, 1) -- Craft #1
        now = now + 5
        doTrade("CustomerA", { { itemID = 12360, qty = 1 } }, {}, 0, 10000)
        now = now + 5
        doCraft(17187, 1) -- Craft #2
        now = now + 5
        doTrade("CustomerB", { { itemID = 12360, qty = 1 } }, {}, 0, 20000)

        -- Add own-alt (AltBank) mats + gold transfer -> MUST be excluded from pending services
        now = now + 5
        doTrade("AltBank", {}, { { itemID = 12363, qty = 1 } }, 0, 0)
        now = now + 5
        doTrade("AltBank", {}, {}, 0, 50000)

        -- Add Auction House mail row -> MUST be excluded
        S.Append({ type = "MONEY_TRANSFER", itemID = 0, qty = 0, unit = 0, total = 5000, time = now + 10, where = "Mail", extra = { counterparty = "Auction House", direction = "in" } })

        local pending = M.FindPendingServices()
        eq(#pending, 2, "S14 exactly 2 candidates (CustomerA and CustomerB; own-alt and AH excluded)")
        local cA, cB
        for _, c in ipairs(pending) do
            if c.counterparty == "CustomerA" then cA = c
            elseif c.counterparty == "CustomerB" then cB = c end
        end
        check(cA ~= nil and cB ~= nil, "S14 both CustomerA and CustomerB correlated")
        eq(cA.feeCopper, 10000, "S14 CustomerA fee == 1g")
        eq(cB.feeCopper, 20000, "S14 CustomerB fee == 2g")

        -- Verify zero cross-contamination: no shared EIDs and each has its own distinct CRAFT
        local eidsA, craftA, craftB = {}, nil, nil
        for _, e in ipairs(cA.entries) do
            eidsA[e.eid] = true
            if e.role == "craft" then craftA = e.eid end
            if e.row and e.row.type ~= "CRAFT" then
                eq(M.NormalizeCounterparty(e.row.extra.counterparty or e.row.extra.buyer or e.row.extra.seller), "customera", "S14 CustomerA leg belongs only to CustomerA")
            end
        end
        for _, e in ipairs(cB.entries) do
            check(not eidsA[e.eid], "S14 zero EID overlap between CustomerA and CustomerB (" .. tostring(e.eid) .. ")")
            if e.role == "craft" then craftB = e.eid end
            if e.row and e.row.type ~= "CRAFT" then
                eq(M.NormalizeCounterparty(e.row.extra.counterparty or e.row.extra.buyer or e.row.extra.seller), "customerb", "S14 CustomerB leg belongs only to CustomerB")
            end
        end
        check(craftA ~= nil and craftB ~= nil and craftA ~= craftB, "S14 each customer claimed a distinct CRAFT row")

        -- Dismiss persistence across simulated /reload (Store.Init)
        check(S.DismissServiceCandidate(cB.sig), "S14 DismissServiceCandidate returned true")
        local afterDismiss = M.FindPendingServices()
        eq(#afterDismiss, 1, "S14 dismissed candidate hidden immediately")
        eq(afterDismiss[1].counterparty, "CustomerA", "S14 remaining candidate is CustomerA")

        S.Init() -- simulates /reload
        M.Invalidate()
        local afterReload = M.FindPendingServices()
        eq(#afterReload, 1, "S14 dismissed candidate stays hidden after /reload")
        eq(afterReload[1].counterparty, "CustomerA", "S14 CustomerA remains pending after /reload")

        check(S.ClearDismissedServices(), "S14 ClearDismissedServices ok")
        eq(#M.FindPendingServices(), 2, "S14 cleared dismissals restore both candidates")

        -- Verify Inventory.AnalyzePortfolio DUP_LEDGER skips MAIL_ITEM & separates serviceRole/direction
        S.Append({ type = "MAIL_ITEM", itemID = 12363, qty = 1, unit = 0, total = 0, time = now + 20, where = "Mail", extra = { counterparty = "CustomerA", direction = "in", nonCash = true } })
        S.Append({ type = "MAIL_ITEM", itemID = 12363, qty = 1, unit = 0, total = 0, time = now + 20, where = "Mail", extra = { counterparty = "CustomerA", direction = "in", nonCash = true } })
        S.Append({ type = "MAIL_ITEM", itemID = 12363, qty = 1, unit = 0, total = 0, time = now + 20, where = "Mail", extra = { counterparty = "CustomerA", direction = "out", nonCash = true } })
        local report = Inv.AnalyzePortfolio({ bankOpen = false })
        local dupFound = false
        for _, f in ipairs((report and report.findings) or {}) do
            if f.code == "DUP_LEDGER" then dupFound = true end
        end
        check(not dupFound, "S14 Inventory DUP_LEDGER does not false-flag MAIL_ITEM custody rows")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 15: Cycle 2 Hardening Regressions (H-ANA-12, 15, 16, 17, 18, 19, 20)
    -----------------------------------------------------------------------------------------------
    runScenario("Cycle 2 Hardening: H-ANA-12, 15, 16, 17, 18, 19, 20", function()
        -- H-ANA-15: DST-safe PeriodBounds at 00:30 post-DST & overview daysInPeriod across spring-forward
        local tPostDst = os.time({ year = 2026, month = 3, day = 30, hour = 0, min = 30, sec = 0 })
        local f7, t7 = M.PeriodBounds("7d", tPostDst)
        eq(f7, "2026-03-24", "H-ANA-15 PeriodBounds('7d', 2026-03-30 00:30) starts 2026-03-24")
        eq(t7, "2026-03-30", "H-ANA-15 PeriodBounds('7d', 2026-03-30 00:30) ends 2026-03-30")
        local f2, t2 = M.PeriodBounds("2d", tPostDst)
        eq(f2, "2026-03-29", "H-ANA-15 PeriodBounds('2d', 2026-03-30 00:30) starts 2026-03-29")
        eq(t2, "2026-03-30", "H-ANA-15 PeriodBounds('2d', 2026-03-30 00:30) ends 2026-03-30")

        local savedNow = now
        now = os.time({ year = 2026, month = 3, day = 29, hour = 14, min = 0, sec = 0 })
        S.Append({ type = "AH_SELL", itemID = 12363, qty = 1, unit = 1000, total = 950, time = os.time({ year = 2026, month = 3, day = 28, hour = 10, min = 0, sec = 0 }), where = "AH", extra = { gross = 1000, fee = 50 } })
        S.Append({ type = "AH_SELL", itemID = 12363, qty = 1, unit = 1000, total = 950, time = os.time({ year = 2026, month = 3, day = 29, hour = 10, min = 0, sec = 0 }), where = "AH", extra = { gross = 1000, fee = 50 } })
        M.Invalidate()
        local ov7 = M.Compute("overview", { char = "all", period = "7d" })
        eq(ov7.kpis.daysInPeriod, 7, "H-ANA-15 overview 7d across spring-forward DST counts 7 days")
        local ovAll = M.Compute("overview", { char = "all", period = "all" })
        eq(ovAll.kpis.daysInPeriod, 2, "H-ANA-15 overview all (2026-03-28..29) across spring-forward DST counts 2 days")
        now = savedNow

        -- H-ANA-16: overview (seriesOnly=true) vs portfolio (seriesOnly=false) DB.wealth parity
        resetState()
        local dk = S.DayKey(now)
        S.SaveSnapshot(charKey, dk, { gold = 1000, items = 500, listed = 0, econ = econKey, time = now })
        S.db.lots = { [charKey] = { [12363] = { { qty = 1, unit = 1200, postedAt = now } } } }
        S.db.wealth = {
            [charKey] = {
                at = now,
                econ = econKey,
                cats = {
                    bags = { { id = 12363, qty = 2, unit = 1500, total = 3000, name = "Arcane Crystal" } },
                    bank = {}, mail = {}, gear = {},
                },
            },
        }
        M.Invalidate()
        local pf1 = M.Compute("portfolio", { char = "all", econ = econKey, period = "30d" })
        local ov1 = M.Compute("overview", { char = "all", econ = econKey, period = "30d" })
        eq(pf1.latestTotal, ov1.wealth[#ov1.wealth].total, "H-ANA-16 snaps+wealth+lots overview matches portfolio latestTotal")

        -- Wealth-only character (empty DB.snaps & DB.lots)
        S.db.snaps = {}
        S.db.lots = {}
        M.Invalidate()
        local pf2 = M.Compute("portfolio", { char = "all", econ = econKey, period = "30d" })
        local ov2 = M.Compute("overview", { char = "all", econ = econKey, period = "30d" })
        eq(#pf2.byChar, 1, "H-ANA-16 wealth-only char included in portfolio.byChar")
        check(pf2.latestTotal > 0, "H-ANA-16 wealth-only char has positive latestTotal")
        eq(pf2.latestTotal, ov2.wealth[#ov2.wealth].total, "H-ANA-16 wealth-only overview matches portfolio latestTotal")

        -- H-ANA-12, H-ANA-17, H-ANA-18: corrupt scalar SV sub-tables survive Inventory + Model without error
        S.db.snaps = { [charKey] = "bad_snaps" }
        S.db.lots = { [charKey] = "bad_char_lots", [altKey] = { [12363] = "bad_item_lots" } }
        S.db.wealth = { [charKey] = { at = now, econ = econKey, cats = { bags = "bad_bags", bank = 1, mail = false, gear = "g" } } }
        S.db.inventory = { [charKey] = { econ = econKey, updatedAt = now, mailAt = now + 10, bags = "b", bank = 7, mail = 42, gear = "g", boundBags = "bad_bb", boundBank = 42 } }
        S.db.basis = { [econKey] = { [12363] = "bad_basis" } }
        S.db.dayStats = { [dk] = { [charKey] = { tiers = { Apprentice = "bad_tier_string" } } } }
        S.db.loot = { ["1234-bad"] = { [charKey] = { ["12363|Mob|Orgrimmar"] = 2 } } }
        M.Invalidate()
        local okBd = pcall(Inv.GetItemBreakdown, 12363, econKey)
        check(okBd, "H-ANA-12 Inventory.GetItemBreakdown survives scalar bags/bank/mail/gear")
        local okAn = pcall(Inv.AnalyzePortfolio, { char = charKey, econ = econKey, bankOpen = false })
        check(okAn, "H-ANA-12 Inventory.AnalyzePortfolio survives corrupt scalar wealth/lots/inventory/basis")
        local okSy = pcall(Inv.SyncPortfolio, { char = charKey, econ = econKey, bankOpen = false, liveBags = { [12363] = 1 } })
        check(okSy, "H-ANA-12 Inventory.SyncPortfolio survives corrupt scalar wealth/lots/inventory/basis")
        local okOv = pcall(M.Compute, "overview", { char = "all", period = "30d" })
        local okPf = pcall(M.Compute, "portfolio", { char = "all", period = "30d" })
        local okAv = pcall(M.Compute, "averages", { char = "all", period = "30d" })
        local okLd = pcall(M.Compute, "ledger", { char = "all", period = "all" })
        local okQl = pcall(M.QueryLedger, { char = "all", period = "all" }, 0, 50)
        local okMx = pcall(M.GetInventoryMatrix, { wealthMode = true })
        check(okOv and okPf and okAv and okLd and okQl, "H-ANA-17 Model.Compute/QueryLedger survive scalar snaps/wealth/tiers & bad loot day key")
        check(okMx, "H-ANA-18 Model.GetInventoryMatrix(wealthMode=true) survives scalar boundBags/boundBank")

        -- H-ANA-19: CaptureGuildSnapshot rejects NaN/Inf/fractional/negative IDs, qtys & gold
        local gSnap = Inv.CaptureGuildSnapshot("TestGuild", econKey, {
            [1] = { [12363] = 5, [math.huge] = 2, ["nan"] = 3, [12.5] = 1, [-1] = 1, [12359] = math.huge, [12360] = 0/0, [16006] = -4 },
            [2] = "bad_tab",
        }, 0/0)
        check(type(gSnap) == "table", "H-ANA-19 CaptureGuildSnapshot returns snapshot table")
        eq(gSnap.gold, 0, "H-ANA-19 CaptureGuildSnapshot sanitizes NaN gold to 0")
        eq(gSnap.tabItems[12363], 5, "H-ANA-19 CaptureGuildSnapshot retains valid positive integer item")
        check(gSnap.tabItems[math.huge] == nil and gSnap.tabItems[12.5] == nil and gSnap.tabItems[12359] == nil and gSnap.tabItems[12360] == nil and gSnap.tabItems[16006] == nil,
            "H-ANA-19 CaptureGuildSnapshot drops Inf/NaN/fractional/negative entries")
        local gSnapInf = Inv.CaptureGuildSnapshot("TestGuild", econKey, {}, math.huge)
        eq(gSnapInf.gold, 0, "H-ANA-19 CaptureGuildSnapshot sanitizes Inf gold to 0")

        -- H-ANA-20: Store.CoalesceRows survives scalar rows, missing fields & NaN/Inf windowSec
        local cScalar = S.CoalesceRows("bad_scalar_rows", 300)
        eq(type(cScalar) == "table" and #cScalar, 0, "H-ANA-20 CoalesceRows returns {} on scalar rows")
        local cMissing = S.CoalesceRows({
            "bad_row",
            { char = charKey, type = "AH_SELL", itemID = 12363, unit = 100, qty = 1, total = 95, time = now },
            { char = charKey, type = "AH_SELL", itemID = 12363, unit = 100 },
        }, 0/0)
        eq(#cMissing, 2, "H-ANA-20 CoalesceRows handles missing time/qty/total and NaN windowSec without error")

        -- H-ANA-21: canonicalInventoryChars & transitFor survive scalar DB.inventory / DB.inventory[c] / DB.inTransitMail
        S.db.inventory = { [charKey] = 42 }
        S.db.inTransitMail = { "bad_entry", { toChar = charKey, expiresAt = now + 3600, items = "bad_items" } }
        M.Invalidate()
        local okH21a = pcall(Inv.GetItemBreakdown, 12363, econKey)
        local okH21b = pcall(Inv.GetAllItems, { econ = econKey })
        local okH21c = pcall(M.GetInventoryMatrix, { wealthMode = true })
        check(okH21a and okH21b and okH21c, "H-ANA-21 DB.inventory[c]=42 & corrupt inTransitMail survive Inventory + Model")
        S.db.inventory = 42
        _G.MerchantMasterDB = _G.MerchantMasterDB or {}
        _G.MerchantMasterDB.chars = { [charKey] = { name = "CrafterOne", bags = { ["Arcane Crystal"] = 2 } } }
        M.Invalidate()
        local okH21d = pcall(Inv.GetItemBreakdown, 12363, econKey)
        local okH21e = pcall(Inv.GetAllItems, { econ = econKey })
        local okH21f = pcall(M.GetInventoryMatrix, { wealthMode = true })
        check(okH21d and okH21e and okH21f, "H-ANA-21 scalar DB.inventory=42 with host chars survives Inventory + Model")
    end)

    -----------------------------------------------------------------------------------------------
    -- Scenario 16: Cycle 4 Hardening Regressions (H-ANA-22, H-ANA-23, H-PERF-18)
    -----------------------------------------------------------------------------------------------
    runScenario("Cycle 4 Hardening: H-ANA-22, H-ANA-23, H-PERF-18", function()
        -- H-ANA-22: Scalar row.extra in Store/Transfer export/import never crashes
        local dk = S.DayKey(now)
        S.Append({ type = "AH_SELL", itemID = 12363, qty = 1, unit = 1000, total = 950, time = now - 10, where = "AH", extra = { gross = 1000, fee = 50 } })
        S.db.days[dk] = S.db.days[dk] or { r = {} }
        local scalarExtraRow = { char = charKey, econ = econKey, type = "AH_SELL", itemID = 12363, qty = 1, unit = 500, total = 475, time = now, where = "AH", extra = 42 }
        S.db.days[dk].r[#S.db.days[dk].r + 1] = scalarExtraRow
        local okEid, eidVal = pcall(S.EventID, scalarExtraRow)
        check(okEid and type(eidVal) == "string", "H-ANA-22 Store.EventID survives scalar row.extra")
        local okSel, selRows = pcall(S.SelectRows, { char = "all", period = "all" })
        check(okSel and type(selRows) == "table" and #selRows >= 2, "H-ANA-22 Store.SelectRows survives scalar row.extra")
        local okExp, expText = pcall(S.Export, { period = "all" })
        check(okExp and type(expText) == "string" and #expText > 0, "H-ANA-22 Store.Export survives scalar row.extra")
        local okBun, bunText = pcall(T.ExportBundle, {})
        check(okBun and type(bunText) == "string" and bunText:sub(1, 5) == "MMX1:", "H-ANA-22 Transfer.ExportBundle survives scalar row.extra")
        resetState(100000)
        local okImp, impRes = pcall(T.Import, bunText)
        check(okImp and type(impRes) == "table" and impRes.ok, "H-ANA-22 Transfer.Import cleanly imports bundle exported with scalar row.extra")

        -- H-ANA-23: Capture auctionCache cap + AUCTION_HOUSE_CLOSED wipe, liveSoldNoticeTime cap, pendingCancels TTL & close retention
        resetState(100000)
        local origAH = _G.C_AuctionHouse
        _G.C_AuctionHouse = {
            GetNumItemSearchResults = function() return 5000 end,
            GetItemSearchResultInfo = function(ik, idx)
                return { auctionID = idx, itemKey = ik, buyoutAmount = 1000 }
            end,
            GetOwnedAuctionInfo = function(id)
                return { auctionID = id, itemKey = { itemID = 12363 }, quantity = 1, buyoutAmount = 2000 }
            end,
            GetCancelCost = function() return 50 end,
            CancelAuction = function() end,
        }
        Cap.InstallHooks()
        local origCacheRef = Cap.auctionCache
        Cap.OnEvent(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 12363 })
        local cacheCount = 0
        for _ in pairs(Cap.auctionCache) do cacheCount = cacheCount + 1 end
        check(cacheCount > 0 and cacheCount <= 4000, "H-ANA-23 auctionCache capped <= 4000 after 5000 results (got " .. tostring(cacheCount) .. ")")
        Cap.pendingCancels[999901] = { auctionID = 999901, itemID = 12363, qty = 1, unitPrice = 1000, cost = 50, at = now - 60 }
        _G.C_AuctionHouse.CancelAuction(999902)
        eq(Cap.pendingCancels[999901], nil, "H-ANA-23 stale pendingCancel (>30s) pruned on CancelAuction insert")
        check(Cap.pendingCancels[999902] ~= nil, "H-ANA-23 fresh pendingCancel queued")
        Cap.pendingCancels[999903] = { auctionID = 999903, itemID = 12363, qty = 1, unitPrice = 1000, cost = 50, at = now - 60 }
        Cap.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
        eq(Cap.auctionCache, origCacheRef, "H-ANA-23 AUCTION_HOUSE_CLOSED wipes auctionCache in-place (preserves reference)")
        eq(next(Cap.auctionCache), nil, "H-ANA-23 AUCTION_HOUSE_CLOSED empties auctionCache")
        eq(Cap.pendingCancels[999903], nil, "H-ANA-23 AUCTION_HOUSE_CLOSED prunes stale >30s pendingCancel")
        check(Cap.pendingCancels[999902] ~= nil, "H-ANA-23 AUCTION_HOUSE_CLOSED preserves fresh <=30s pendingCancel")
        Cap.OnEvent(nil, "AUCTION_CANCELED", 999902)
        local sawCancel = false
        for _, r in ipairs(allRows()) do
            if r.type == "AH_CANCEL" and r.extra and r.extra.auctionID == 999902 then sawCancel = true end
        end
        check(sawCancel, "H-ANA-23 trailing AUCTION_CANCELED after AUCTION_HOUSE_CLOSED still records AH_CANCEL")
        for k in pairs(Cap.liveSoldNoticeTime) do Cap.liveSoldNoticeTime[k] = nil end
        for i = 1, 500 do
            Cap.OnEvent(nil, "CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Synthetic Sold Item " .. i .. ".")
        end
        local soldCount = 0
        for _ in pairs(Cap.liveSoldNoticeTime) do soldCount = soldCount + 1 end
        check(soldCount > 0 and soldCount <= 256, "H-ANA-23 liveSoldNoticeTime capped <= 256 after 500 notices (got " .. tostring(soldCount) .. ")")
        _G.C_AuctionHouse = origAH

        -- H-PERF-18: Model.Invalidate("snapshot") filters dead cacheOrder entries so items cache is never evicted
        resetState(100000)
        S.Append({ type = "AH_SELL", itemID = 12363, qty = 1, unit = 1000, total = 950, time = now, where = "AH", extra = { gross = 1000, fee = 50 } })
        M.Invalidate()
        local items1 = M.Compute("items", { period = "all" })
        for _ = 1, 35 do
            M.Compute("overview", { period = "30d" })
            M.Invalidate("snapshot")
        end
        local items2 = M.Compute("items", { period = "all" })
        eq(items1, items2, "H-PERF-18 items cache reference preserved across 35 overview + snapshot invalidations")
        local savedMMDB = _G.MerchantMasterDB
        _G.MerchantMasterDB = 42
        local okScalarDB = pcall(M.Compute, "overview", { period = "30d" })
        local okScalarItems = pcall(M.Compute, "items", { period = "all" })
        local okScalarMatrix = pcall(M.GetInventoryMatrix, { wealthMode = true })
        local okScalarBd = pcall(Inv.GetItemBreakdown, 12363, econKey)
        local okScalarAll = pcall(Inv.GetAllItems, { econ = econKey })
        local okScalarAudit = pcall(Inv.AnalyzePortfolio, { char = charKey, econ = econKey, bankOpen = false })
        local okScalarSync = pcall(Inv.SyncPortfolio, { char = charKey, econ = econKey, bankOpen = false, liveBags = { [12363] = 1 } })
        _G.MerchantMasterDB = { chars = 42, itemIDs = 42 }
        local okScalarSub = pcall(M.Compute, "items", { period = "all" }) and pcall(Inv.GetItemBreakdown, 12363, econKey) and pcall(Inv.GetAllItems, { econ = econKey })
        _G.MerchantMasterDB = { chars = { [charKey] = { name = "CrafterOne", bags = { ["Arcane Crystal"] = 2 } } }, itemIDs = 42 }
        local okScalarItemIDs = pcall(Inv.GetItemBreakdown, 12363, econKey) and pcall(Inv.AnalyzePortfolio, { char = charKey, econ = econKey, bankOpen = false })
        _G.MerchantMasterDB = savedMMDB
        check(okScalarDB, "H-PERF-18 Model.Compute overview survives scalar _G.MerchantMasterDB")
        check(okScalarItems and okScalarMatrix and okScalarBd and okScalarAll and okScalarAudit and okScalarSync,
            "H-ANA-24 Inventory + Model items/matrix/audit/sync survive scalar _G.MerchantMasterDB = 42")
        check(okScalarSub and okScalarItemIDs,
            "H-ANA-24 Inventory survives scalar _G.MerchantMasterDB.chars / .itemIDs")
    end)

    runScenario("AN-042 live serviceGroup custody parity and qty==0 serviceSpell guard", function()
        resetState(500000)
        S.Append({ type = "AH_BUY", char = charKey, econ = econKey, itemID = 12363, qty = 5, unit = 1000, total = -5000, time = now - 500, where = "AH" })
        -- Customer sends 2 Arcane Crystals (mat_in), crafter crafts item 12655 using those 2, then mails 12655 back (output_out)
        S.Append({ type = "MAIL_ITEM", char = charKey, econ = econKey, itemID = 12363, qty = 2, unit = 0, total = 0, time = now - 400, where = "Mail",
            extra = { serviceGroup = "svc:an042:1", serviceRole = "mat_in", direction = "in", counterparty = "ClientA" } })
        S.Append({ type = "CRAFT", char = charKey, econ = econKey, itemID = 12655, qty = 1, unit = 0, total = 0, time = now - 350, where = "Blacksmithing",
            extra = { serviceGroup = "svc:an042:1", serviceRole = "craft", reagents = { { 12363, 2 } } } })
        eq(S.Basis(econKey, 12363), 5, "AN-042: live service craft uses live custody pool instead of crafter's own Arcane Crystal basis")
        local liveOut = S.Append({ type = "MAIL_ITEM", char = charKey, econ = econKey, itemID = 12655, qty = 1, unit = 0, total = 0, time = now - 300, where = "Mail",
            extra = { serviceGroup = "svc:an042:1", serviceRole = "output_out", direction = "out", counterparty = "ClientA" } })
        eq(liveOut.cogs, 0, "AN-042: live output_out draws crafted item from custody with 0 excess COGS")
        eq(S.Basis(econKey, 12655), 0, "AN-042: customer crafted output does not remain in crafter basis")
        -- Service CRAFT with qty==0 and serviceSpell (e.g. Enchanting) must NEVER create phantom 1-unit output basis
        local svcEnchant = S.Append({ type = "CRAFT", char = charKey, econ = econKey, itemID = 12655, qty = 0, unit = 0, total = 0, time = now - 200, where = "Enchanting",
            extra = { serviceGroup = "svc:an042:2", serviceRole = "craft", serviceSpell = "Enchant Weapon", reagents = { { 12363, 1 } } } })
        check(svcEnchant ~= nil and svcEnchant.extra.serviceExpensed == true and svcEnchant.cogs == 1000,
            "AN-042: qty==0 serviceSpell CRAFT expenses own reagents cleanly")
        eq(S.Basis(econKey, 12655), 0, "AN-042: qty==0 serviceSpell CRAFT creates zero phantom output basis")
        eq(S.Basis(econKey, 12363), 4, "AN-042: qty==0 serviceSpell CRAFT consumes exact 1 own reagent")
    end)
end

-- Restore pristine global table before loading the full test_analytics.lua UI harness in Part 2
for k in pairs(_G) do
    if savedGlobals[k] == nil then _G[k] = nil end
end
for k, v in pairs(savedGlobals) do
    _G[k] = v
end

---------------------------------------------------------------------------------------------------
-- Part 2: Live UI Integration Tests (Scenario 15)
-- Uses the standard test_analytics.lua WoW UI harness (matching test_accounting_ui.lua)
---------------------------------------------------------------------------------------------------
do
    local harness = assert(io.open(testsDir .. "test_analytics.lua", "rb"))
    local harnessSource = harness:read("*a")
    harness:close()
    harnessSource = harnessSource:gsub("if #failures > 0 then error%(table%.concat%(failures,.*", "return #failures")
    local priorFailures = assert(loadstring(harnessSource, "@" .. testsDir .. "test_analytics.lua"))()
    eq(priorFailures, 0, "S15 base analytics UI harness loaded with 0 failures")

    local ns = assert(_G.MerchantMasterAnalytics)
    local hostNS = assert(_G._MM_TEST_HOST)
    local ui = assert(ns.UI)
    local S = assert(ns.Store)
    local M = assert(ns.Model)

    local oldLedgerDB = _G.MerchantMasterLedgerDB
    local oldPreset = _G.MerchantMasterDB.anLedgerPreset
    local oldType = _G.MerchantMasterDB.anType
    local oldTab = hostNS.app.activeTab

    hostNS.app.activeTab = "an_ledger"
    _G.MerchantMasterDB.anLedgerPreset = "all"
    _G.MerchantMasterDB.anType = "all"
    _G.MerchantMasterDB.anLedgerOffset = 0
    _G.MerchantMasterLedgerDB = {}
    S.Init()
    M.Invalidate()

    local char, econ = S.CurrentCharAndEcon()
    local t0 = S.Now()

    -- Verify 9 quick preset buttons preserved
    ui.Refresh("an_ledger", ui.content)
    local led = ui.views.an_ledger
    check(led and led.presetBtns and #led.presetBtns == 9, "S15 #led.presetBtns == 9 preserved")
    check(led.servicesBtn ~= nil and led.pendingServicesBtn ~= nil, "S15 Services and Pending Services buttons exist on toolbar")
    eq(led.pendingServicesBtn:GetText(), "Pending Services (0)", "S15 empty DB shows Pending Services (0)")

    -- Seed 2 pending service candidates (CustomerA Trade + CustomerB Mail)
    S.Append({ type = "AH_BUY", char = char, econ = econ, itemID = 2002, qty = 1, unit = 5000, total = -5000, time = t0 - 600, where = "Auction House", extra = {} })
    S.Append({ type = "TRADE_BUY", char = char, econ = econ, itemID = 2001, qty = 1, unit = 0, total = 0, time = t0 - 120, where = "Trade", extra = { seller = "CustomerA", counterparty = "CustomerA" } })
    S.Append({ type = "CRAFT", char = char, econ = econ, itemID = 2003, qty = 1, unit = 0, total = 0, time = t0 - 110, where = "Alchemy", extra = { reagents = { { itemID = 2001, qty = 1 }, { itemID = 2002, qty = 1 } } } })
    S.Append({ type = "TRADE_SELL", char = char, econ = econ, itemID = 2003, qty = 1, unit = 0, total = 0, time = t0 - 100, where = "Trade", extra = { buyer = "CustomerA", counterparty = "CustomerA" } })
    S.Append({ type = "MONEY_TRANSFER", char = char, econ = econ, itemID = 0, qty = 0, unit = 0, total = 20000, time = t0 - 95, where = "Trade", extra = { counterparty = "CustomerA", direction = "in" } })

    S.Append({ type = "MAIL_ITEM", char = char, econ = econ, itemID = 12363, qty = 2, unit = 0, total = 0, time = t0 - 60, where = "Mail", extra = { counterparty = "CustomerB", direction = "in", mailSubject = "Mats", nonCash = true } })
    S.Append({ type = "MAIL_ITEM", char = char, econ = econ, itemID = 12360, qty = 2, unit = 0, total = 0, time = t0 - 30, where = "Mail", extra = { counterparty = "CustomerB", direction = "out", mailSubject = "Out", nonCash = true } })
    S.Append({ type = "MONEY_TRANSFER", char = char, econ = econ, itemID = 0, qty = 0, unit = 0, total = 30000, time = t0 - 10, where = "Mail", extra = { counterparty = "CustomerB", direction = "in", mailSubject = "Tip" } })

    M.Invalidate()
    ui.Refresh("an_ledger", ui.content)
    eq(led.pendingServicesBtn:GetText(), "Pending Services (2)", "S15 Pending Services (2) badge count")

    -- Open Pending Services modal -> verify 2 rows -> Confirm first, Dismiss second
    local modal, cands = ui.ShowPendingServices()
    check(modal ~= nil and modal == ui.pendingServiceModal and modal:IsShown(), "S15 ShowPendingServices opens modal")
    eq(#cands, 2, "S15 ShowPendingServices returns 2 candidates")
    eq(#modal.rows, 2, "S15 modal renders 2 candidate rows")
    check(modal.confirmAllBtn and modal.confirmAllBtn:IsEnabled(), "S15 Confirm All button enabled")

    -- Click Confirm Service on row 1 (newest = CustomerB Mail)
    modal.rows[1].confirmBtn:Click("LeftButton")
    eq(#modal.rows, 1, "S15 confirming row 1 leaves 1 remaining candidate")
    eq(led.pendingServicesBtn:GetText(), "Pending Services (1)", "S15 badge updates to Pending Services (1)")

    -- Click Dismiss on remaining row (CustomerA Trade)
    modal.rows[1].dismissBtn:Click("LeftButton")
    eq(#modal.rows, 0, "S15 dismissing final candidate leaves 0 rows")
    check(modal.emptyFs:IsShown(), "S15 empty state shown when no pending candidates remain")
    eq(led.pendingServicesBtn:GetText(), "Pending Services (0)", "S15 badge updates to Pending Services (0)")
    modal.closeBtn:Click("LeftButton")
    check(not modal:IsShown(), "S15 Close button hides pending service modal")

    -- Click Services toolbar filter pill -> verify filter, footer, and [Service] / Custody rendering
    led.servicesBtn:Click("LeftButton")
    eq(_G.MerchantMasterDB.anLedgerPreset, "services", "S15 clicking Services button sets anLedgerPreset = services")
    local filters = ui.Filters()
    eq(filters.ledgerPreset, "services", "S15 UI.Filters returns ledgerPreset = services")
    eq(filters.types, nil, "S15 UI.Filters leaves types = nil for services preset")
    ui.Refresh("an_ledger", ui.content)
    local footerText = stripColor(led.footer:GetText())
    check(footerText:find("Services: 3", 1, true) ~= nil, "S15 Services footer shows 3 linked rows (got: " .. footerText .. ")")
    check(footerText:find("Fees:", 1, true) ~= nil and footerText:find("Profit:", 1, true) ~= nil, "S15 Services footer displays Fees and Profit")

    -- Verify column renderers for MAIL_ITEM Custody and [Service] tag
    local totalCol, whereCol
    for _, col in ipairs(ui.Columns.an_ledger or {}) do
        if col.key == "total" then totalCol = col
        elseif col.key == "where" then whereCol = col end
    end
    check(totalCol ~= nil and whereCol ~= nil, "S15 ledger total and where columns exist")
    local svcRows = M.QueryLedger({ period = "all", ledgerPreset = "services" }, 0, 500).rows
    eq(#svcRows, 3, "S15 Services preset queries 3 linked rows")
    local linkedMailIn, linkedMailOut = nil, nil
    for _, r in ipairs(svcRows) do
        if r.type == "MAIL_ITEM" and r.extra and r.extra.direction == "in" then linkedMailIn = r
        elseif r.type == "MAIL_ITEM" and r.extra and r.extra.direction == "out" then linkedMailOut = r end
    end
    check(linkedMailIn ~= nil and linkedMailOut ~= nil, "S15 linked MAIL_ITEM in and out rows present in Services preset")
    check(stripColor(totalCol.render(linkedMailIn)):find("Custody", 1, true) ~= nil, "S15 0-cogs MAIL_ITEM mat_in renders Custody")
    check(stripColor(whereCol.render(linkedMailIn)):find("[Service]", 1, true) ~= nil, "S15 linked row Where column renders [Service]")
    if (tonumber(linkedMailOut.cogs) or 0) > 0 then
        check(stripColor(totalCol.render(linkedMailOut)):find("Cost", 1, true) ~= nil, "S15 non-zero cogs MAIL_ITEM output_out renders Cost")
    else
        check(stripColor(totalCol.render(linkedMailOut)):find("Custody", 1, true) ~= nil, "S15 zero-cogs MAIL_ITEM output_out renders Custody")
    end

    -- UI.ShowCorrection on linked row exposes Unlink Service button and unlinks cleanly
    ui.ShowCorrection(linkedMailIn)
    check(ui.modal and ui.modal:IsShown(), "S15 ShowCorrection opens modal for linked row")
    check(ui.correctionConfirm and ui.correctionConfirm:IsEnabled(), "S15 ShowCorrection keeps correctionConfirm intact")
    check(ui.correctionCancel and ui.correctionCancel:IsEnabled(), "S15 ShowCorrection keeps correctionCancel intact")
    check(ui.correctionUnlinkService ~= nil and ui.correctionUnlinkService:GetText() == "Unlink Service", "S15 ShowCorrection exposes Unlink Service button")
    ui.correctionUnlinkService:Click("LeftButton")
    check(not ui.modal:IsShown(), "S15 clicking Unlink Service hides correction modal")
    eq(M.QueryLedger({ period = "all", ledgerPreset = "services" }, 0, 500).totalMatched, 0, "S15 Unlink Service cleared linked group in Store")

    -- UI.ShowCorrection on unlinked row exposes Link as Service -> opens manual link modal
    local unlinkedRows = M.QueryLedger({ period = "all" }, 0, 500).rows
    local unlinkedRow = unlinkedRows[1]
    check(unlinkedRow ~= nil, "S15 unlinked row available")
    ui.ShowCorrection(unlinkedRow)
    check(ui.correctionLinkService ~= nil and ui.correctionLinkService:GetText() == "Link as Service", "S15 ShowCorrection exposes Link as Service on unlinked row")
    ui.correctionLinkService:Click("LeftButton")
    check(ui.manualServiceModal ~= nil and ui.manualServiceModal:IsShown(), "S15 Link as Service opens manualServiceModal")
    ui.ApplyTheme()
    ui.manualServiceModal.closeBtn:Click("LeftButton")
    check(not ui.manualServiceModal:IsShown(), "S15 manualServiceModal closes cleanly")

    -- H-ANA-14: UI.ShowCorrection guards nil / non-table row safely
    local okCorrNil = pcall(ui.ShowCorrection, nil)
    local okCorrStr = pcall(ui.ShowCorrection, "bad_row")
    check(okCorrNil and okCorrStr, "C2 H-ANA-14 UI.ShowCorrection safely ignores nil and scalar inputs")

    -- H-ANA-13: Ledger pagination clamps stale offset when final row is removed & resets on limit change
    local oldLimit = _G.MerchantMasterDB.anLedgerLimit
    local oldOffset = _G.MerchantMasterDB.anLedgerOffset
    _G.MerchantMasterDB.anLedgerPreset = "all"
    _G.MerchantMasterDB.anType = "all"
    _G.MerchantMasterLedgerDB = nil
    S.Init()
    local tBase = (_G.time and _G.time()) or os.time()
    for i = 1, 51 do
        S.Append({ type = "AH_SELL", itemID = 12363, qty = 1, unit = 100, total = 95, time = tBase - i, where = "AH", extra = { gross = 100, fee = 5 } })
    end
    M.Invalidate()
    _G.MerchantMasterDB.anLedgerLimit = 25
    ui.Refresh("an_ledger", ui.content)
    _G.MerchantMasterDB.anLedgerOffset = 50
    ui.Refresh("an_ledger", ui.content)
    eq(#(ui.lastLedgerRows or {}), 1, "C2 H-ANA-13 Page 3 of 3 starts with 1 row")
    local lastEid = ui.lastLedgerRows[1] and (ui.lastLedgerRows[1].eid or (ui.lastLedgerRows[1].extra and ui.lastLedgerRows[1].extra.eid))
    check(lastEid ~= nil, "C2 H-ANA-13 Page 3 row has eid")
    S.Correct(lastEid, { action = "delete" })
    M.Invalidate()
    ui.Refresh("an_ledger", ui.content)
    eq(_G.MerchantMasterDB.anLedgerOffset, 25, "C2 H-ANA-13 deleting final row on Page 3 clamps offset to Page 2 (25)")
    eq(#(ui.lastLedgerRows or {}), 25, "C2 H-ANA-13 clamped Page 2 renders 25 rows")
    check(stripColor(led.pageLabel:GetText()):find("Page 2 of 2", 1, true) ~= nil, "C2 H-ANA-13 pageLabel updates to Page 2 of 2")
    _G.MerchantMasterDB.anLedgerLimit = 50
    ui.Refresh("an_ledger", ui.content)
    eq(_G.MerchantMasterDB.anLedgerOffset, 0, "C2 H-ANA-13 changing anLedgerLimit resets offset to 0")
    eq(#(ui.lastLedgerRows or {}), 50, "C2 H-ANA-13 limit 50 renders all 50 rows")
    _G.MerchantMasterDB.anLedgerLimit = oldLimit
    _G.MerchantMasterDB.anLedgerOffset = oldOffset

    -- UIUX-24: an_ledger Row 2 wraps cleanly at narrow width (720px) & stays 1 row wide (1000px)
    ui.Layout(720, 560)
    check(led.toolbar:GetHeight() >= 86, "C2 UIUX-24 an_ledger toolbar grows to >=86px at 720px width")
    check(led.table.analyticsY <= -182, "C2 UIUX-24 an_ledger table shifts down to <=-182 at 720px width")
    ui.Layout(1000, 560)
    eq(led.toolbar:GetHeight(), 58, "C2 UIUX-24 an_ledger toolbar restores to 58px at 1000px width")
    eq(led.table.analyticsY, -154, "C2 UIUX-24 an_ledger table restores to -154 at 1000px width")

    -- UIUX-24: an_overview wealth chart title anchors to seriesButton & shortens below 420px
    hostNS.app.activeTab = "an_overview"
    ui.Refresh("an_overview", ui.content)
    ui.Layout(716, 540)
    local ovView = ui.views.an_overview
    check(ovView and ovView.wealth and ovView.wealth.title, "C2 UIUX-24 an_overview wealth chart exists")
    eq(ovView.wealth.title:GetText(), "Wealth", "C2 UIUX-24 narrow wealth chart shortens Total Wealth -> Wealth")
    local hasRightToSeries = false
    for _, pt in ipairs(ovView.wealth.title._points or {}) do
        if pt[1] == "TOPRIGHT" and pt[2] == ovView.seriesButton then hasRightToSeries = true end
    end
    check(hasRightToSeries, "C2 UIUX-24 wealth chart title anchors TOPRIGHT to seriesButton")

    -- UIUX-26: renderWealthLabel crops child item icon texcoords
    local wealthLabelCol = ui.Columns.an_wealth and ui.Columns.an_wealth[1]
    check(wealthLabelCol ~= nil, "C2 UIUX-26 wealth label column exists")
    local renderedChild = wealthLabelCol.render({ isCategory = false, icon = 134400, label = "Arcane Crystal" })
    check(renderedChild:find(":15:15:0:0:64:64:4:60:4:60|t", 1, true) ~= nil, "C2 UIUX-26 renderWealthLabel crops icon texcoords")

    -- Cycle 3 polish: UI.Slash non-string/secret safety + modal clamping & charPicker ESC dismissal
    local okSlashNum = pcall(ui.Slash, 12345)
    local okSlashNil = pcall(ui.Slash, nil)
    check(okSlashNum and okSlashNil, "C3 UI.Slash safely handles non-string and nil inputs")
    ui.ShowCharPicker()
    local cpMenu = ui._charPickerMenu
    check(cpMenu ~= nil and cpMenu:IsShown(), "C3 ShowCharPicker opens charPicker menu")
    local cpKeyDown = cpMenu.GetScript and cpMenu:GetScript("OnKeyDown")
    if cpKeyDown then
        cpKeyDown(cpMenu, "ESCAPE")
        check(not cpMenu:IsShown(), "C3 charPicker menu dismisses cleanly on ESCAPE")
    else
        cpMenu:Hide()
    end

    -- Cycle 4 UIUX-50: Item Detail alt cap (+N more alts), ESC dismissal (normal + combat/secret-safe), and OnCurrencyChanged refresh
    local econKeyUI = select(2, S.CurrentCharAndEcon())
    local savedInvUI = S.db.inventory
    local savedAnChar = _G.MerchantMasterDB.anChar
    _G.MerchantMasterDB.anChar = "all"
    S.db.inventory = {}
    for idx = 1, 5 do
        S.db.inventory[econKeyUI .. "-RealmOne-AltCap" .. idx] = {
            econ = econKeyUI, updatedAt = S.Now(),
            bags = { [12363] = idx }, bank = {}, mail = {}, gear = {},
        }
    end
    M.Invalidate()
    hostNS.app.activeTab = "an_items"
    ui.Refresh("an_items", ui.content)
    ui.ShowItemDetail(12363)
    local itView = ui.views.an_items
    check(itView and itView.detail and itView.detail:IsShown(), "C4 UIUX-50 ShowItemDetail opens view.detail")
    local detailBodyText = stripColor(itView.detail.body:GetText())
    check(detailBodyText:find("%+%d+ more alts") ~= nil, "C4 UIUX-50 view.detail caps byChar to 3 alts + '+N more alts' (got: " .. detailBodyText .. ")")
    local prevCurCfg = hostNS.Theme and hostNS.Theme.GetCurrencySectionState and hostNS.Theme.GetCurrencySectionState("table_analytics")
    if hostNS.Theme and hostNS.Theme.SetCurrencySectionConfig then
        local okCurDet = pcall(hostNS.Theme.SetCurrencySectionConfig, "table_analytics", { formatMode = "zero_padded", unitStyle = "text" })
        check(okCurDet and itView.detail:IsShown(), "C4 UIUX-50 OnCurrencyChanged refreshes open view.detail without error")
        local updatedDetailText = stripColor(itView.detail.body:GetText())
        check(updatedDetailText:find("00s 00c", 1, true) ~= nil or updatedDetailText ~= detailBodyText, "C4 UIUX-50 view.detail live-updates formatting on currency change")
    end
    local detKeyDown = itView.detail.GetScript and itView.detail:GetScript("OnKeyDown")
    check(type(detKeyDown) == "function", "C4 UIUX-50 view.detail has OnKeyDown ESC handler")
    if detKeyDown then
        local prevCombat = _G.InCombatLockdown
        _G.InCombatLockdown = function() return true end
        local okCombatEsc = pcall(detKeyDown, itView.detail, "ESCAPE")
        _G.InCombatLockdown = prevCombat
        check(okCombatEsc and not itView.detail:IsShown(), "C4 UIUX-50 view.detail dismisses cleanly on ESCAPE even in combat")
    end
    local pendModal = ui.ShowPendingServices()
    if pendModal and pendModal.GetScript and pendModal:GetScript("OnKeyDown") then
        pendModal:GetScript("OnKeyDown")(pendModal, "ESCAPE")
        check(not pendModal:IsShown(), "C4 UIUX-50 pendingServiceModal dismisses on ESCAPE")
    end
    local auditModal = ui.ShowPortfolioAudit and ui.ShowPortfolioAudit()
    if auditModal and auditModal.GetScript and auditModal:GetScript("OnKeyDown") then
        auditModal:GetScript("OnKeyDown")(auditModal, "ESCAPE")
        check(not auditModal:IsShown(), "C4 UIUX-50 portfolioAuditModal dismisses on ESCAPE")
    end
    hostNS.app.activeTab = "an_ledger"
    ui.Refresh("an_ledger", ui.content)
    local anyRow = M.QueryLedger({ period = "all" }, 0, 10).rows[1]
    if anyRow and ui.ShowManualServiceLink then
        ui.ShowManualServiceLink(anyRow)
        local msm = ui.manualServiceModal
        check(msm and msm:IsShown(), "C4 UIUX-50 ShowManualServiceLink opens manualServiceModal")
        if hostNS.Theme and hostNS.Theme.SetCurrencySectionConfig then
            local okCurMsm = pcall(hostNS.Theme.SetCurrencySectionConfig, "table_analytics", { formatMode = "compact", unitStyle = "text" })
            check(okCurMsm and msm:IsShown(), "C4 UIUX-50 OnCurrencyChanged refreshes open manualServiceModal without error")
        end
        if msm.GetScript and msm:GetScript("OnKeyDown") then
            msm:GetScript("OnKeyDown")(msm, "ESCAPE")
            check(not msm:IsShown(), "C4 UIUX-50 manualServiceModal dismisses on ESCAPE")
        end
    end
    if prevCurCfg and hostNS.Theme and hostNS.Theme.SetCurrencySectionConfig then
        pcall(hostNS.Theme.SetCurrencySectionConfig, "table_analytics", {
            formatMode = prevCurCfg.formatMode,
            unitStyle = prevCurCfg.unitStyle,
            colorMode = prevCurCfg.colorMode,
        })
    end
    S.db.inventory = savedInvUI
    _G.MerchantMasterDB.anChar = savedAnChar

    -- Restore globals cleanly
    _G.MerchantMasterLedgerDB = oldLedgerDB
    _G.MerchantMasterDB.anLedgerPreset = oldPreset
    _G.MerchantMasterDB.anType = oldType
    hostNS.app.activeTab = oldTab
    S.Init()

    scenarios = scenarios + 1
    print("PASS scenario " .. scenarios .. ": UI Pending Services, Services preset, Correction Unlink/Link, and 9 preset pills")
end

print("PASS test_analytics_services: " .. scenarios .. " scenarios, " .. assertions .. " assertions, 0 failures")
