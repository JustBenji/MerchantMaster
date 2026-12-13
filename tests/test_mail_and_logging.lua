-- Workstream 3 Unit Tests: Native Personal-Gold Logging, Analytics TSM Gating & MailHelper.lua
local root = (((debug and debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")) or "./") .. "../")

local assertions = 0
local function check(cond, msg)
    assertions = assertions + 1
    if not cond then
        error("ASSERTION FAILED #" .. assertions .. ": " .. tostring(msg), 2)
    end
end
local function eq(a, b, msg)
    check(a == b, (msg or "value") .. ": got " .. tostring(a) .. ", expected " .. tostring(b))
end

-- Mock clock & deferred timer queue
local mockNow = 1700000000
local mockGetTime = 1000
local timers = {}
_G.time = function() return mockNow end
_G.GetTime = function() return mockGetTime end
_G.date = os.date
_G.C_Timer = {
    After = function(delay, fn)
        timers[#timers + 1] = { at = mockGetTime + (tonumber(delay) or 0), fn = fn }
    end,
}
local function advanceTimers(dt)
    mockNow = mockNow + dt
    mockGetTime = mockGetTime + dt
    local i = 1
    while i <= #timers do
        if timers[i].at <= mockGetTime then
            local fn = table.remove(timers, i).fn
            fn()
        else
            i = i + 1
        end
    end
end
local function clearTimers()
    timers = {}
end

-- Minimal UI frame mock for Capture, Model, UI, MailHelper
local function makeFrame(frameType, name, parent)
    local f = {
        _type = frameType,
        _name = name,
        _parent = parent,
        _shown = true,
        _enabled = true,
        _scripts = {},
        _events = {},
        _points = {},
        _w = 338,
        _h = 62,
        _text = "",
        SetScript = function(self, ev, fn) self._scripts[ev] = fn end,
        GetScript = function(self, ev) return self._scripts[ev] end,
        HookScript = function(self, ev, fn)
            local prev = self._scripts[ev]
            self._scripts[ev] = function(...) if prev then prev(...) end; fn(...) end
        end,
        RegisterEvent = function(self, ev) self._events[ev] = true end,
        UnregisterEvent = function(self, ev) self._events[ev] = nil end,
        SetPoint = function(self, ...) self._points[#self._points + 1] = { ... } end,
        ClearAllPoints = function(self) self._points = {} end,
        SetSize = function(self, w, h) self._w = w; self._h = h end,
        SetWidth = function(self, w) self._w = w end,
        SetHeight = function(self, h) self._h = h end,
        GetWidth = function(self) return self._w end,
        GetHeight = function(self) return self._h end,
        GetParent = function(self) return self._parent end,
        Show = function(self) self._shown = true end,
        Hide = function(self) self._shown = false end,
        IsShown = function(self) return self._shown end,
        SetEnabled = function(self, v) self._enabled = v and true or false end,
        IsEnabled = function(self) return self._enabled end,
        SetText = function(self, t) self._text = tostring(t or "") end,
        GetText = function(self) return self._text end,
        Click = function(self)
            if self._enabled and self._scripts.OnClick then self._scripts.OnClick(self) end
        end,
        SetFontString = function(self, fs) self._fs = fs end,
        CreateFontString = function(self)
            local fs = {
                _text = "",
                _shown = true,
                _points = {},
                _wordWrap = true,
                _maxLines = nil,
                SetPoint = function(s, ...) s._points[#s._points + 1] = { ... } end,
                ClearAllPoints = function(s) s._points = {} end,
                SetHeight = function(s, h) s._h = h end,
                SetJustifyH = function(s, j) s._justifyH = j end,
                SetJustifyV = function(s, j) s._justifyV = j end,
                SetWordWrap = function(s, w) s._wordWrap = w and true or false end,
                SetMaxLines = function(s, n) s._maxLines = n end,
                GetStringWidth = function(s) return #(s._text or "") * 6 end,
                GetUnboundedStringWidth = function(s) return #(s._text or "") * 6 end,
                SetText = function(s, t) s._text = tostring(t or "") end,
                GetText = function(s) return s._text end,
                SetTextColor = function(s, r, g, b, a) s._color = { r, g, b, a } end,
                SetFont = function() return true end,
                Show = function(s) s._shown = true end,
                Hide = function(s) s._shown = false end,
                IsShown = function(s) return s._shown end,
            }
            return fs
        end,
        CreateTexture = function(self)
            return {
                _texture = nil,
                _color = nil,
                SetPoint = function() end,
                SetSize = function() end,
                SetHeight = function() end,
                SetTexture = function(s, t) s._texture = t end,
                GetTexture = function(s) return s._texture end,
                SetColorTexture = function(s, r, g, b, a) s._color = { r, g, b, a } end,
                SetVertexColor = function() end,
                SetTexCoord = function() end,
                SetAlpha = function() end,
                Show = function() end,
                Hide = function() end,
            }
        end,
    }
    return f
end
_G.CreateFrame = makeFrame

-- Host environment setup
local legacyEnabled = false
local scanCalls = 0
local lastScanReason = nil
local scanReasons = {}
local host
host = {
    Analytics = {},
    UseLegacyPriceAddons = function() return legacyEnabled end,
    DetectActiveEconomy = function() return "Normal-Horde" end,
    ItemName = function(id) return "Item " .. tostring(id) end,
    ItemIcon = function() return 134400 end,
    ITEM_IDS_BY_NAME = { ["Arcane Crystal"] = 12363, ["Black Lotus"] = 13468 },
    Theme = {
        ASSETS = {
            icon_gear = "Interface\\AddOns\\MerchantMaster\\Assets\\Apple\\icon_gear",
        },
        GetActivePalette = function()
            return {
                mode = "dark",
                cardBg = { 0.15, 0.15, 0.16, 0.96 },
                borderStrong = { 1, 1, 1, 0.22 },
                hexText = "ffffff", hexMuted = "98989d", hexGreen = "30d158",
                hexPositive = "30d158", hexRed = "ff4245", hexDanger = "ff4245",
                hexOrange = "ff9230", hexWarning = "ff9230", hexBlue = "5ac8fa",
            }
        end,
        RegisterWidget = function() end,
        NineApple = function()
            return { SetFill = function() end, SetBorder = function() end, SetColors = function() end }
        end,
        ApplyFont = function() end,
        CreatePlateButton = function(parent, text, w, h, opts)
            local b = makeFrame("Button", nil, parent)
            b:SetSize(w, h)
            b:SetText(text)
            b._opts = opts
            b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            b.fs:SetText(text or "")
            if opts and opts.icon then
                local ic = b:CreateTexture(nil, "ARTWORK")
                ic:SetTexture(opts.icon)
                b._mmIcon = ic
            end
            b.SetActive = function(self, on) self._active = on and true or false end
            return b
        end,
        CreateBadgePill = function(parent, text, variant, opts)
            opts = opts or {}
            local frame = makeFrame("Frame", nil, parent)
            frame:SetHeight(opts.height or 20)
            local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            label:SetPoint("CENTER", 0, 0)
            label:SetWordWrap(false)
            local pill = {
                frame = frame,
                label = label,
                variant = variant or "neutral",
            }
            function pill.SetVariant(selfOrVar, varOrText, maybeText)
                local v, t
                if selfOrVar == pill then
                    v, t = varOrText, maybeText
                else
                    v, t = selfOrVar, varOrText
                end
                if v ~= nil then pill.variant = v end
                if t ~= nil then label:SetText(tostring(t)) end
                local strW = label:GetStringWidth()
                local padX = opts.padX or 18
                local minW = opts.minWidth or 24
                -- Intentionally mirror UI_Theme.CreateBadgePill auto-expansion so tests catch overflow
                frame:SetWidth(math.max(minW, math.ceil(strW) + padX))
            end
            pill:SetVariant(variant or "neutral", text or "")
            return pill
        end,
    },
    app = {
        charKey = "Normal-Horde-Forever-Hero",
        QueueMailboxScan = function(reason)
            scanCalls = scanCalls + 1
            lastScanReason = reason
            scanReasons[#scanReasons + 1] = reason
        end,
        orderFlow = {
            _paused = false,
            _state = { stages = { collect = { pendingTake = { source = "mail", itemID = 12363 } } } },
            GetState = function(self) return host.app.orderFlow._state end,
        },
        ui = {},
    },
}
_G.MerchantMasterAPI = { ns = host }
_G.MerchantMasterDB = { enableLegacyPriceAddons = false, chars = { ["Normal-Horde-Forever-Hero"] = { name = "Hero", economy = "Normal-Horde" } } }
_G.MerchantMasterLedgerDB = {}

-- Load Analytics modules + MailHelper
assert(loadfile(root .. "Analytics/Store.lua"))("MerchantMaster", host)
assert(loadfile(root .. "Analytics/Model.lua"))("MerchantMaster", host)
assert(loadfile(root .. "Analytics/Capture.lua"))("MerchantMaster", host)
assert(loadfile(root .. "MailHelper.lua"))("MerchantMaster", host)

local Store = host.Analytics.Store
local Model = host.Analytics.Model
local Capture = host.Analytics.Capture
local MH = host.MailHelper

Store.Init()
Capture._testReady = true

local function todayRows()
    local d = Store.db.days[Store.DayKey()]
    return (d and d.r) or {}
end
local function findRows(typ)
    local out = {}
    for _, r in ipairs(todayRows()) do
        if r.type == typ then out[#out + 1] = r end
    end
    return out
end

-- =========================================================================
-- 1. WS1 Pure Standalone Analytics (Store + Capture - zero TSM reads)
-- =========================================================================
_G.TradeSkillMasterDB = {
    ["r@Normal@internalData@auctionSaleHints"] = { ["TSM Exclusive Item\001i:99901"] = true },
    ["r@Normal@internalData@csvSales"] = "itemString,stackSize,quantity,price,otherPlayer,player,time,source\ni:12363,1,1,100000,Buyer,Hero," .. tostring(mockNow - 60) .. ",Trade",
}
Store.db.stats.firstLive["Normal-Horde-Forever-Hero"] = mockNow - 3600

eq(Store.ResolveItemIDByName("Normal-Horde-Forever-Hero", "TSM Exclusive Item"), 0, "ResolveItemIDByName never reads TradeSkillMasterDB")
check(Store.SeedTSM == nil and Store.ReconcileTSMSales == nil, "SeedTSM and ReconcileTSMSales are removed")

_G.GetMoney = function() return 500000 end
clearTimers()
Capture.loggedIn = false
Capture.OnEvent(nil, "PLAYER_LOGIN")
advanceTimers(4)
eq(#todayRows(), 0, "3s PLAYER_LOGIN maintenance does not import any rows from TradeSkillMasterDB")

-- =========================================================================
-- 2. Capture.GetCapabilities().warbank fix
-- =========================================================================
_G.C_Bank = {}
_G.Enum = { BankType = {} }
eq(Capture.GetCapabilities().warbank, false, "warbank is false on Forever 16001 when Enum.BankType.Account is nil")
_G.Enum.BankType.Account = 2
eq(Capture.GetCapabilities().warbank, true, "warbank is true when C_Bank and numeric Enum.BankType.Account exist")
_G.Enum.BankType.Account = nil
_G.C_Bank = nil

-- =========================================================================
-- 3. 5 New Personal-Gold Types in Store, Model, Capture
-- =========================================================================
for _, typ in ipairs({ "TRAINER_FEE", "GUILD_DEPOSIT", "GUILD_WITHDRAW", "AH_BID", "AH_OUTBID" }) do
    check(Store.TYPES[typ] == true, typ .. " registered in Store.TYPES")
    check(Store.TYPE_GROUPS.all[typ] == true, typ .. " registered in Store.TYPE_GROUPS.all")
    check(Store.MatchesTypeGroup(typ, typ), typ .. " matches individual type filter")
    check(type(Model.TYPE_LABELS[typ]) == "string", typ .. " has Model.TYPE_LABELS entry")
end
check(Store.MatchesTypeGroup("TRAINER_FEE", "expenses") and Store.MatchesTypeGroup("TRAINER_FEE", "vendor"), "TRAINER_FEE in expenses & vendor groups")
check(Store.MatchesTypeGroup("GUILD_DEPOSIT", "transfers") and Store.MatchesTypeGroup("GUILD_DEPOSIT", "other"), "GUILD_DEPOSIT in transfers & other groups")
check(Store.MatchesTypeGroup("GUILD_WITHDRAW", "transfers") and Store.MatchesTypeGroup("GUILD_WITHDRAW", "other"), "GUILD_WITHDRAW in transfers & other groups")
check(Store.MatchesTypeGroup("AH_BID", "auctions") and not Store.MatchesTypeGroup("AH_BID", "buys"), "AH_BID in auctions and NOT in buys")
check(Store.MatchesTypeGroup("AH_OUTBID", "auctions") and Store.MatchesTypeGroup("AH_OUTBID", "mail"), "AH_OUTBID in auctions & mail groups")

-- Reset clean store for capture hook tests
_G.MerchantMasterLedgerDB = {}
Store.Init()
local cash = 500000
local bagQty = {}
_G.GetMoney = function() return cash end
_G.GetItemCount = function(id) return bagQty[id] or 0 end
_G.GetGuildInfo = function() return "Ironforge Traders" end
_G.GetRealZoneText = function() return "Orgrimmar" end

-- Mock trainer, guild bank, and AH APIs
local trainerList = {
    { name = "Artisan Alchemy", cost = 50000 },
    { name = "Flask of the Titans", cost = 12000 },
}
_G.GetNumTrainerServices = function() return #trainerList end
_G.GetTrainerServiceInfo = function(i) return trainerList[i] and trainerList[i].name end
_G.GetTrainerServiceCost = function(i) return trainerList[i] and trainerList[i].cost end
_G.BuyTrainerService = function(i)
    -- Simulate Blizzard mutating trainer list immediately on purchase
    local cost = trainerList[i] and trainerList[i].cost or 0
    table.remove(trainerList, i)
    cash = cash - cost
end
_G.DepositGuildBankMoney = function(amt) cash = cash - amt end
_G.WithdrawGuildBankMoney = function(amt) cash = cash + amt end

local mockNeedsConfirm = false
local auctionRows = {
    [401] = { auctionID = 401, itemID = 12363, quantity = 2, buyoutAmount = 100000, itemName = "Arcane Crystal" },
    [402] = { auctionID = 402, itemID = 13468, quantity = 1, buyoutAmount = 200000, itemName = "Black Lotus" },
}
_G.C_AuctionHouse = {
    GetBrowseResults = function()
        local res = {}
        for _, v in pairs(auctionRows) do res[#res + 1] = v end
        return res
    end,
    PlaceBid = function() end,
    PostItem = function() return mockNeedsConfirm end,
    PostCommodity = function() return mockNeedsConfirm end,
    ConfirmPostItem = function() end,
    ConfirmPostCommodity = function() end,
    CalculateCommodityDeposit = function() return 250 end,
    CalculateItemDeposit = function() return 300 end,
    CancelAuction = function() end,
}

Capture.InstallHooks()
Store.InitRecon("Normal-Horde-Forever-Hero", cash)
Capture.OnEvent(nil, "PLAYER_MONEY") -- sync baseline lastMoney

-- 3a. TRAINER_FEE (uses trainerCache captured on TRAINER_SHOW before BuyTrainerService mutates list)
Capture.OnEvent(nil, "TRAINER_SHOW")
_G.BuyTrainerService(1)
Capture.OnEvent(nil, "PLAYER_MONEY")
local trainerRows = findRows("TRAINER_FEE")
eq(#trainerRows, 1, "TRAINER_FEE recorded once")
eq(trainerRows[1].total, -50000, "TRAINER_FEE exact copper spent")
eq(trainerRows[1].extra.name, "Artisan Alchemy", "TRAINER_FEE preserves cached spell name after trainer list mutation")

-- 3b. GUILD_DEPOSIT & GUILD_WITHDRAW
_G.DepositGuildBankMoney(25000)
Capture.OnEvent(nil, "PLAYER_MONEY")
local depRows = findRows("GUILD_DEPOSIT")
eq(#depRows, 1, "GUILD_DEPOSIT recorded")
eq(depRows[1].total, -25000, "GUILD_DEPOSIT negative total")
eq(depRows[1].extra.guild, "Ironforge Traders", "GUILD_DEPOSIT stores guild name")

_G.WithdrawGuildBankMoney(15000)
Capture.OnEvent(nil, "PLAYER_MONEY")
local wdrRows = findRows("GUILD_WITHDRAW")
eq(#wdrRows, 1, "GUILD_WITHDRAW recorded")
eq(wdrRows[1].total, 15000, "GUILD_WITHDRAW positive total")

-- 3c. UI_ERROR_MESSAGE clears pendingMoneyQueue
_G.DepositGuildBankMoney(999999)
cash = cash + 999999 -- undo mock deduction since deposit failed
check(#Capture._pendingMoneyQueue == 1, "pendingMoneyQueue holds staged deposit")
Capture.OnEvent(nil, "UI_ERROR_MESSAGE", 1, "You don't have enough money.")
eq(#Capture._pendingMoneyQueue, 0, "UI_ERROR_MESSAGE clears pendingMoneyQueue")

-- 3d. AH_BID (non-buyout bid excluded from AddBasis) -> Win invoice -> AH_BUY (skipRecon=true, AddBasis updated, zero double recon)
local reconBeforeBid = Store.db.stats.recon["Normal-Horde-Forever-Hero"].recorded
_G.C_AuctionHouse.PlaceBid(401, 60000) -- buyout is 100000, so 60000 is a non-buyout bid!
-- Even if AUCTION_HOUSE_PURCHASE_COMPLETED fired spuriously, isBuyout=false gates it
Capture.OnEvent(nil, "AUCTION_HOUSE_PURCHASE_COMPLETED", 401)
eq(#findRows("AH_BUY"), 0, "AUCTION_HOUSE_PURCHASE_COMPLETED ignored for non-buyout bid")
cash = cash - 60000
Capture.OnEvent(nil, "PLAYER_MONEY")
local bidRows = findRows("AH_BID")
eq(#bidRows, 1, "AH_BID logged on PLAYER_MONEY")
eq(bidRows[1].total, -60000, "AH_BID deducts exact bid copper")
eq(bidRows[1].itemID, 12363, "AH_BID stores itemID")
local basisQtyAfterBid, basisAvgAfterBid = Store.Basis("Normal-Horde", 12363)
eq(basisQtyAfterBid, 0, "AH_BID does NOT pollute Store.AddBasis")
eq(Store.db.stats.recon["Normal-Horde-Forever-Hero"].recorded, reconBeforeBid - 60000, "AH_BID updates recon.recorded once")

-- Nil-guard on unknown auctionID in PlaceBid
_G.C_AuctionHouse.PlaceBid(99999, 5000)
eq(#Capture._pendingMoneyQueue, 0, "PlaceBid nil-guards unknown auction info without crashing or queueing")

-- Now win the bid via buyer invoice mail!
_G.ATTACHMENTS_MAX_RECEIVE = 1
_G.GetInboxNumItems = function() return 1 end
_G.GetInboxHeaderInfo = function(i)
    return nil, nil, "Auction House", "Auction won: Arcane Crystal", 0, 0, 30, 1, false, false
end
_G.GetInboxInvoiceInfo = function()
    return "buyer", "Arcane Crystal", "CrystalSeller", 60000, 100000, 0, 0, 0, 0, 0, 2
end
_G.GetInboxItem = function(_, slot) if slot == 1 then return "Arcane Crystal", 12363, nil, 2 end end
_G.GetInboxItemLink = function(_, slot) if slot == 1 then return "|Hitem:12363|h[Arcane Crystal]|h" end end

Capture._preTakeMail(1)
bagQty[12363] = 2
Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
local buyRows = findRows("AH_BUY")
eq(#buyRows, 1, "Winning bid invoice creates AH_BUY row")
eq(buyRows[1].total, -60000, "Winning AH_BUY has winning price")
check(buyRows[1].extra.reconSkip == true and buyRows[1].extra.fromBid == true, "Winning AH_BUY sets reconSkip & fromBid")
eq(Store.db.stats.recon["Normal-Horde-Forever-Hero"].recorded, reconBeforeBid - 60000, "Winning AH_BUY does NOT double-deduct recon.recorded")
local basisQtyAfterWin, basisAvgAfterWin = Store.Basis("Normal-Horde", 12363)
eq(basisQtyAfterWin, 2, "Winning AH_BUY updates Store.AddBasis qty")
eq(basisAvgAfterWin, 30000, "Winning AH_BUY updates Store.AddBasis avg unit cost")

-- ReconcileGold produces ZERO ADJUST drift across Trainer, Guild, and Bid->Win!
local adj = Store.ReconcileGold("Normal-Horde-Forever-Hero", cash, "Logout Reconciliation")
eq(adj, nil, "Zero ADJUST drift after Trainer, Guild Deposit/Withdraw, and AH_BID -> AH_BUY win")

-- 3e. AH_OUTBID detection (localized AUCTION_OUTBID_MAIL_SUBJECT + fallback) & pendingMailTake FIFO queue
_G.AUCTION_OUTBID_MAIL_SUBJECT = "Auction outbid: %s"
local rapidMails = {
    [1] = { sender = "Auction House", subject = "Auction outbid: Black Lotus", money = 80000, cod = 0, hasItem = 0 },
    [2] = { sender = "Friend", subject = "Gift Gold", money = 10000, cod = 0, hasItem = 0 },
}
_G.GetInboxNumItems = function() return 2 end
_G.GetInboxHeaderInfo = function(i)
    local m = rapidMails[i]
    if not m then return end
    return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
end
_G.GetInboxInvoiceInfo = function() return nil end
_G.GetInboxItem = function() return nil end
_G.GetInboxItemLink = function() return nil end

-- Rapidly take mail #2 then mail #1 before PLAYER_MONEY fires!
Capture._preTakeMail(2)
Capture._preTakeMail(1)
eq(#Capture._pendingMailTakeQueue, 2, "pendingMailTake FIFO queues both rapid takes without dropping")
cash = cash + 10000 + 80000
Capture.OnEvent(nil, "PLAYER_MONEY")
eq(#Capture._pendingMailTakeQueue, 0, "pendingMailTake FIFO drains both confirmed mails in one tick")
local outbidRows = findRows("AH_OUTBID")
eq(#outbidRows, 1, "AH_OUTBID logged instead of MONEY_TRANSFER")
eq(outbidRows[1].total, 80000, "AH_OUTBID positive refund total")
eq(outbidRows[1].itemID, 13468, "AH_OUTBID resolves itemID from subject")
local xferRows = findRows("MONEY_TRANSFER")
eq(#xferRows, 1, "Second queued mail still logged as MONEY_TRANSFER")
eq(xferRows[1].total, 10000, "Second queued mail preserves exact gold")

-- 3f. Abandoned needsConfirmation AH post NEVER logs phantom AH_POST on 30s timeout!
clearTimers()
mockNeedsConfirm = true
_G.C_AuctionHouse.PostCommodity({ itemID = 12363 }, 1, 5, 50000)
advanceTimers(35)
eq(#findRows("AH_POST"), 0, "Abandoned needsConfirmation post does NOT write phantom AH_POST on 30s timeout")

-- Confirming a needsConfirmation post DOES log AH_POST when created
mockNeedsConfirm = true
_G.C_AuctionHouse.PostCommodity({ itemID = 12363 }, 1, 5, 50000)
_G.C_AuctionHouse.ConfirmPostCommodity({ itemID = 12363 }, 1, 5, 50000)
cash = cash - 250
Capture.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 555)
eq(#findRows("AH_POST"), 1, "Confirmed post logs AH_POST once")

-- Verify Model source filter buckets for Guild, AH, Vendor/Other
local guildRes = Model.QueryLedger({ period = "all", source = "Guild" }, 0, 500)
eq(guildRes.totalMatched, 2, "Model source='Guild' matches GUILD_DEPOSIT and GUILD_WITHDRAW")
local ahRes = Model.QueryLedger({ period = "all", source = "AH" }, 0, 500)
local sawBid, sawOutbid = false, false
for _, r in ipairs(ahRes.rows) do
    if r.type == "AH_BID" then sawBid = true end
    if r.type == "AH_OUTBID" then sawOutbid = true end
end
check(sawBid and sawOutbid, "Model source='AH' includes AH_BID and AH_OUTBID")
local trainerRes = Model.QueryLedger({ period = "all", source = "Vendor/Other" }, 0, 500)
local sawTrainer = false
for _, r in ipairs(trainerRes.rows) do
    if r.type == "TRAINER_FEE" and r.typeLabel == "Trainer Fee" then sawTrainer = true end
end
check(sawTrainer, "Model source='Vendor/Other' includes TRAINER_FEE with typeLabel='Trainer Fee'")

-- =========================================================================
-- 4. MailHelper.lua Tests
-- =========================================================================
clearTimers()
local freeBagSlots = 10
_G.NUM_BAG_SLOTS = 4
_G.C_Container = {
    GetContainerNumFreeSlots = function(bag)
        if bag == 0 then return freeBagSlots, 0 end
        if bag == 1 then return 8, 32 end -- herb bag (non-zero family) must NOT count as general slots!
        return 0, 0
    end,
}
eq(MH.GetFreeBagSlots(), 10, "GetFreeBagSlots counts general bag slots only")

-- 4a. Fail-CLOSED COD guard & slot classification
local secretSentinel = "__SECRET__"
_G.issecretvalue = function(v) return v == secretSentinel end
_G.RETRIEVING_DATA = "Retrieving data..."
_G.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
_G.AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"
_G.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"

local inbox = {
    [1] = { sender = "Scammer", subject = "Free Gift", money = 0, cod = 50000, hasItem = 1 },
    [2] = { sender = "Lag", subject = "Loading", money = 0, cod = nil, hasItem = 1 },
    [3] = { sender = "Lag2", subject = nil, money = 100, cod = 0, hasItem = 0 },
    [4] = { sender = "Lag3", subject = "Retrieving data...", money = 100, cod = 0, hasItem = 0 },
    [5] = { sender = secretSentinel, subject = "Secret", money = 100, cod = 0, hasItem = 0 },
    [6] = { sender = "Auction House", subject = "Auction outbid: Black Lotus", money = 40000, cod = 0, hasItem = 0 },
    [7] = { sender = "Auction House", subject = "Auction successful: Arcane Crystal", money = 95000, cod = 0, hasItem = 0, inv = "seller" },
    [8] = { sender = "Auction House", subject = "Auction expired: Peacebloom", money = 0, cod = 0, hasItem = true },
    [9] = { sender = "Auction House", subject = "Auction won: Silverleaf", money = 0, cod = 0, hasItem = 1, inv = "buyer" },
    [10] = { sender = "Alt", subject = "Hybrid Mail", money = 5000, cod = 0, hasItem = 2 },
}
_G.GetInboxNumItems = function() return #inbox, #inbox end
_G.GetInboxHeaderInfo = function(i)
    local m = inbox[i]
    if not m then return end
    return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
end
_G.GetInboxInvoiceInfo = function(i)
    local m = inbox[i]
    return m and m.inv or nil
end

eq(MH.ClassifySlot(1), "cod", "COD mail (codAmount > 0) classified as cod")
eq(MH.ClassifySlot(2), "skip_unloaded", "nil codAmount fails CLOSED as skip_unloaded")
eq(MH.ClassifySlot(3), "skip_unloaded", "nil subject fails CLOSED as skip_unloaded")
eq(MH.ClassifySlot(4), "skip_unloaded", "RETRIEVING_DATA subject fails CLOSED as skip_unloaded")
eq(MH.ClassifySlot(5), "skip_unloaded", "secret value fails CLOSED as skip_unloaded")
eq(MH.ClassifySlot(6), "ah_outbid", "outbid mail classified as ah_outbid")
eq(MH.ClassifySlot(7), "ah_sale", "seller invoice classified as ah_sale")
local expKind, expInfo = MH.ClassifySlot(8)
eq(expKind, "ah_expired", "expired mail classified as ah_expired")
eq(expInfo.itemCount, 1, "boolean hasItem=true normalized to itemCount=1")
eq(MH.ClassifySlot(9), "ah_won", "buyer invoice classified as ah_won")

-- 4b. Hybrid mail loots gold FIRST when freeSlots == 0, skips COD & unloaded, continues pure gold!
local lootLog = {}
_G.TakeInboxMoney = function(i)
    lootLog[#lootLog + 1] = { fn = "TakeInboxMoney", idx = i }
    if inbox[i] then
        inbox[i].money = 0
        if (inbox[i].hasItem == 0 or inbox[i].hasItem == false) then
            table.remove(inbox, i)
        end
    end
end
_G.AutoLootMailItem = function(i)
    lootLog[#lootLog + 1] = { fn = "AutoLootMailItem", idx = i }
    table.remove(inbox, i)
end

freeBagSlots = 0
_G.MailFrame = makeFrame("Frame", "MailFrame", nil)
scanCalls = 0
MH.OnEvent(nil, "MAIL_SHOW")
eq(MH.bar, nil, "Legacy green Mail Helper bar is removed from MailFrame")
check(MH.itemPickerPanel ~= nil and MH.itemPickerPanel:GetWidth() == 280,
    "MailHelper mounts 280px Mail Items picker panel onto MailFrame")
check(MH.itemPickerPanel._points[1] and MH.itemPickerPanel._points[1][1] == "TOPLEFT"
    and MH.itemPickerPanel._points[1][2] == _G.MailFrame
    and MH.itemPickerPanel._points[1][3] == "TOPRIGHT"
    and MH.itemPickerPanel._points[1][4] == 6 and MH.itemPickerPanel._points[1][5] == 0,
    "Mail Items picker anchors to MailFrame TOPRIGHT (6, 0), never below MailFrame")
MH.Start("all")
-- Step through inbox updates until batch completes
local guard = 0
while MH.IsActive() and guard < 20 do
    guard = guard + 1
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
end
eq(MH.IsActive(), false, "Batch finishes cleanly")
eq(scanCalls, 1, "Triggers exactly 1 consolidated ownership scan when batch stops")
eq(host.app.orderFlow._state.stages.collect.pendingTake, nil, "Pauses OrderFlow mail collection when MailHelper starts")

-- Verify hybrid mail (#10) used TakeInboxMoney (NOT AutoLootMailItem) when freeSlots == 0,
-- pure-gold AH sale (#7) and AH outbid (#6) were looted, and COD (#1) was NEVER touched!
local tookHybridGold, tookSale, tookOutbid, touchedCOD, usedAutoLoot = false, false, false, false, false
for _, ev in ipairs(lootLog) do
    if ev.fn == "AutoLootMailItem" then usedAutoLoot = true end
    if ev.fn == "TakeInboxMoney" and ev.idx == 10 then tookHybridGold = true end
    if ev.fn == "TakeInboxMoney" and ev.idx == 7 then tookSale = true end
    if ev.fn == "TakeInboxMoney" and ev.idx == 6 then tookOutbid = true end
    if ev.idx == 1 then touchedCOD = true end
end
check(tookHybridGold, "Hybrid mail loots gold via TakeInboxMoney when bags are full")
check(not usedAutoLoot, "AutoLootMailItem is NOT called when freeSlots == 0")
check(tookSale and tookOutbid, "Pure-gold AH sale and outbid mails are looted while bags are full")
check(not touchedCOD, "COD mail is NEVER looted")
local st = MH.GetState()
eq(st.skippedCOD, 1, "skippedCOD deduplicated to exactly 1")
eq(st.skippedBagsFull, true, "skippedBagsFull flagged")
eq(st.skippedBlocked, 4, "skippedBlocked deduplicated across 4 unloaded slots")
_G.issecretvalue = nil

-- 4c. MAX_SLOT_RETRIES = 2 + 1.2s stall watchdog
clearTimers()
freeBagSlots = 5
inbox = {
    [1] = { sender = "Stuck", subject = "Stuck Gold", money = 100, cod = 0, hasItem = 0 },
}
local stuckAttempts = 0
_G.TakeInboxMoney = function() stuckAttempts = stuckAttempts + 1 end -- server drops response; mail stays!
MH.Start("all")
eq(stuckAttempts, 1, "Initial attempt 1 fires")
advanceTimers(1.25) -- watchdog 1 triggers retry 2
eq(stuckAttempts, 2, "1.2s watchdog triggers retry 2")
advanceTimers(1.25) -- watchdog 2 hits MAX_SLOT_RETRIES=2 and stops
eq(stuckAttempts, 2, "MAX_SLOT_RETRIES=2 stops retrying stuck slot")
eq(MH.IsActive(), false, "Batch stops after stuck slot hits retry cap")
eq(MH.GetState().skippedBlocked, 1, "Stuck slot counted once in skippedBlocked")

-- 4d. ADDON_ACTION_BLOCKED degrades to click-stepper mode
clearTimers()
inbox = {
    [1] = { sender = "A", subject = "Gold 1", money = 100, cod = 0, hasItem = 0 },
    [2] = { sender = "B", subject = "Gold 2", money = 200, cod = 0, hasItem = 0 },
}
local stepped = 0
_G.TakeInboxMoney = function(i) stepped = stepped + 1; table.remove(inbox, i) end
MH.Start("all")
eq(stepped, 1, "First mail taken before action blocked")
MH.OnEvent(nil, "ADDON_ACTION_BLOCKED", "MerchantMaster", "TakeInboxMoney")
check(MH.GetState().clickStepper == true, "ADDON_ACTION_BLOCKED switches to clickStepper mode")
eq(MH.itemPickerPanel.refreshBtn:GetText(), "Next", "Mail Items Refresh button relabels to Next in clickStepper mode")
-- MAIL_INBOX_UPDATE must NOT auto-advance in clickStepper mode
MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
eq(stepped, 1, "MAIL_INBOX_UPDATE waits for manual click in clickStepper mode")
-- Clicking Next advances manually
MH.itemPickerPanel.refreshBtn:Click()
eq(stepped, 2, "Clicking Next advances clickStepper manually")

-- 4e. MAIL_CLOSED aborts active batch immediately
MH.OnEvent(nil, "MAIL_CLOSED")
eq(MH.IsActive(), false, "MAIL_CLOSED aborts active batch")

-- 4f. lastCheckInboxAt 60s throttle
local checkInboxCalls = 0
_G.CheckInbox = function() checkInboxCalls = checkInboxCalls + 1 end
local ok1 = MH.RequestRefresh()
eq(ok1, true, "First RequestRefresh calls CheckInbox")
eq(checkInboxCalls, 1, "CheckInbox called once")
local ok2, reason2 = MH.RequestRefresh()
eq(ok2, false, "Immediate second RequestRefresh throttled")
eq(reason2, "cooldown", "Throttle returns cooldown reason")
eq(checkInboxCalls, 1, "CheckInbox not called during 60s cooldown")
advanceTimers(61)
local ok3 = MH.RequestRefresh()
eq(ok3, true, "RequestRefresh succeeds after 60s cooldown")
eq(checkInboxCalls, 2, "CheckInbox called second time after 60s")

-- 4g. InCombatLockdown defers mounting until PLAYER_REGEN_ENABLED
MH.bar = nil
MH.itemPickerPanel = nil
MH.presetsPanel = nil
local inCombat = true
_G.InCombatLockdown = function() return inCombat end
MH.OnEvent(nil, "MAIL_SHOW")
eq(MH.itemPickerPanel, nil, "MountOnMailFrame defers itemPickerPanel during InCombatLockdown")
eq(MH.presetsPanel, nil, "MountOnMailFrame defers presetsPanel during InCombatLockdown")
inCombat = false
MH.OnEvent(nil, "PLAYER_REGEN_ENABLED")
check(MH.itemPickerPanel ~= nil and MH.presetsPanel ~= nil,
    "PLAYER_REGEN_ENABLED mounts deferred Mail Items and Mail Recipients panels")
eq(MH.bar, nil, "PLAYER_REGEN_ENABLED does not mount removed MailHelper bar")

-- 5. Analytics\UI.lua checks (seedTsmBtn legacy gate, TYPES dropdown, other preset, badge colors)
_G.SlashCmdList = _G.SlashCmdList or {}
host.app.activeTab = "an_ledger"
host.app.ui.makeSidebarDrop = function(opts)
    local b = makeFrame("Button")
    b._opts = opts
    return b
end
host.app.ui.makeSidebarCheck = function()
    local b = makeFrame("CheckButton")
    b.SetChecked = function(self, v) self._checked = v end
    b.GetChecked = function(self) return self._checked end
    return b
end
host.app.ui.makeSidebarBtn = function(label)
    local b = makeFrame("Button")
    b:SetText(label)
    return b
end
assert(loadfile(root .. "Analytics/UI.lua"))("MerchantMaster", host)
local UI = host.Analytics.UI
-- Ensure controls exist (normally built on first Register/Mount; build via UI.GetSidebarControls check)
-- Trigger UI control creation if needed via exposed columns / Filters / GetSidebarControls
local origPreset = _G.MerchantMasterDB.anLedgerPreset
_G.MerchantMasterDB.anLedgerPreset = "other"
local otherF = UI.Filters()
check(otherF.types and otherF.types.TRAINER_FEE and otherF.types.GUILD_DEPOSIT and otherF.types.GUILD_WITHDRAW and otherF.types.AH_OUTBID,
    "UI.Filters preset='other' includes TRAINER_FEE, GUILD_DEPOSIT, GUILD_WITHDRAW, AH_OUTBID")
_G.MerchantMasterDB.anLedgerPreset = origPreset

-- Check ledgerTypeBadge colors via UI.Columns.an_ledger type column renderer
local typeCol
for _, col in ipairs(UI.Columns.an_ledger) do
    if col.key == "type" then typeCol = col; break end
end
check(typeCol and type(typeCol.render) == "function", "an_ledger type column renderer exists")
check(typeCol.render({ type = "TRAINER_FEE", total = -500 }):find("ff4245", 1, true) and typeCol.render({ type = "TRAINER_FEE", total = -500 }):find("Trainer Fee", 1, true),
    "TRAINER_FEE badge renders red with Trainer Fee label")
check(typeCol.render({ type = "GUILD_DEPOSIT", total = -1000 }):find("ff4245", 1, true), "GUILD_DEPOSIT badge renders red")
check(typeCol.render({ type = "AH_BID", total = -2000 }):find("ff4245", 1, true), "AH_BID badge renders red")
check(typeCol.render({ type = "GUILD_WITHDRAW", total = 1000 }):find("30d158", 1, true), "GUILD_WITHDRAW badge renders green")
check(typeCol.render({ type = "AH_OUTBID", total = 2000 }):find("30d158", 1, true), "AH_OUTBID badge renders green")

-- Verify UI.GetSidebarControls omits removed seedTsmBtn in pure standalone mode
UI.charBtn = makeFrame("Button")
UI.periodBtn = makeFrame("Button")
UI.typeBtn = makeFrame("Button")
UI.zoneBtn = makeFrame("Button")
UI.itemModeBtn = makeFrame("Button")
UI.portfolioViewBtn = makeFrame("Button")
UI.knownCostCheck = host.app.ui.makeSidebarCheck()
UI.resetFiltersBtn = makeFrame("Button")
_G.TradeSkillMasterDB = { dummy = true }
_G.MerchantMasterLedgerDB.seed = {}
eq(UI.seedTsmBtn, nil, "UI.seedTsmBtn is removed in pure standalone mode")
eq(#UI.GetSidebarControls("an_ledger"), 5, "UI.GetSidebarControls returns 5 standalone ledger controls")

-- =========================================================================
-- 6. Review Fix Regression Tests (BLOCKER #1, #2, #3 & MAJOR #4)
-- =========================================================================

-- 6a. BLOCKER #3: Model.QueryLedger does NOT double-count cash outflow for AH_BID + won AH_BUY(fromBid)
do
    _G.MerchantMasterLedgerDB = {}
    Store.Init()
    local char = "Normal-Horde-Forever-Hero"
    Store.Append({ type = "AH_BID", char = char, itemID = 12363, qty = 2, unit = 30000, total = -60000, time = mockNow, where = "Auction House", extra = { auctionID = 901, isBid = true } })
    Store.Append({ type = "AH_BUY", char = char, itemID = 12363, qty = 2, unit = 30000, total = -60000, time = mockNow + 60, where = "Auction House Mail", extra = { seller = "SellerX", fromBid = true, auctionID = 901 }, skipRecon = true })
    local q = Model.QueryLedger({ period = "all" }, 0, 500)
    eq(q.totals.outflow, 60000, "QueryLedger counts AH_BID + won AH_BUY(fromBid) outflow once (60000, not 120000)")
    eq(q.totals.net, -60000, "QueryLedger net cashflow counts AH_BID + won AH_BUY(fromBid) once (-60000)")
    local bQty, bAvg = Store.Basis("Normal-Horde", 12363)
    eq(bQty, 2, "Won AH_BUY(fromBid) preserves basis qty=2")
    eq(bAvg, 30000, "Won AH_BUY(fromBid) preserves basis avg=30000")
end

-- 6b. BLOCKER #2: Two identical won-auction mails collected before BAG_UPDATE_DELAYED preserve both invoices & full basis qty=2
do
    _G.MerchantMasterLedgerDB = {}
    Store.Init()
    cash = 500000
    bagQty = { [13468] = 0 }
    local winMails = {
        [1] = { sender = "Auction House", subject = "Auction won: Black Lotus", inv = "buyer", name = "Black Lotus", seller = "LotusSeller", bid = 45000, buyout = 45000, count = 1, id = 13468 },
        [2] = { sender = "Auction House", subject = "Auction won: Black Lotus", inv = "buyer", name = "Black Lotus", seller = "LotusSeller", bid = 45000, buyout = 45000, count = 1, id = 13468 },
    }
    _G.ATTACHMENTS_MAX_RECEIVE = 1
    _G.GetInboxNumItems = function() return #winMails end
    _G.GetInboxHeaderInfo = function(i)
        local m = winMails[i]; if not m then return end
        return nil, nil, m.sender, m.subject, 0, 0, 30, 1, false, false
    end
    _G.GetInboxInvoiceInfo = function(i)
        local m = winMails[i]; if not m then return end
        return m.inv, m.name, m.seller, m.bid, m.buyout, 0, 0, 0, 0, 0, m.count
    end
    _G.GetInboxItem = function(i, slot)
        local m = winMails[i]; if not m or slot ~= 1 then return end
        return m.name, m.id, nil, m.count
    end
    _G.GetInboxItemLink = function(i, slot)
        local m = winMails[i]; if not m or slot ~= 1 then return end
        return "|Hitem:" .. tostring(m.id) .. "|h[" .. m.name .. "]|h"
    end

    -- Collect both identical mails before BAG_UPDATE_DELAYED fires (and verify retrying exact same slot 2 dedupes)
    Capture._preTakeMail(2)
    Capture._preTakeMail(2) -- retry of exact same uncollected instance -> deduped
    Capture._preTakeMail(1) -- distinct second identical won-auction mail -> queued!
    bagQty[13468] = 2
    Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local bQty, bAvg = Store.Basis("Normal-Horde", 13468)
    eq(bQty, 2, "Two identical won-auction mails record full basis qty=2 (no collapse)")
    eq(bAvg, 45000, "Two identical won-auction mails record exact avg unit cost=45000")
    eq(#findRows("AH_BUY"), 2, "Two identical won-auction mails append 2 AH_BUY rows")
end

-- 6c. BLOCKER #1: Live hooksecurefunc PostCommodity/PostItem stays unverified & discards on timeout or replacement; confirms on AUCTION_HOUSE_AUCTION_CREATED / OWNED_AUCTIONS_UPDATED
do
    clearTimers()
    _G.MerchantMasterLedgerDB = {}
    Store.Init()
    local ownedCnt = 1
    local secureAH = {
        PostCommodity = function() return true end, -- return value is invisible to hooksecurefunc!
        PostItem = function() return true end,
        ConfirmPostCommodity = function() end,
        ConfirmPostItem = function() end,
        CalculateCommodityDeposit = function() return 200 end,
        CalculateItemDeposit = function() return 200 end,
        GetNumOwnedAuctions = function() return ownedCnt end,
        GetOwnedAuctionInfo = function(idx) return { auctionID = 7700 + idx, itemID = 12363, quantity = 5 } end,
        CancelAuction = function() end,
    }
    local savedAH = _G.C_AuctionHouse
    local savedHook = _G.hooksecurefunc
    _G.C_AuctionHouse = secureAH
    _G.hooksecurefunc = function(tblOrName, keyOrFn, fn)
        if type(tblOrName) == "table" and type(keyOrFn) == "string" and type(fn) == "function" then
            local orig = tblOrName[keyOrFn]
            tblOrName[keyOrFn] = function(...)
                local r1 = orig(...)
                fn(...) -- secure hook does NOT pass return value r1!
                return r1
            end
        end
    end
    Capture.InstallHooks()

    -- Cancelled confirmation dialog under hooksecurefunc -> 30s timeout discards (0 phantom AH_POST)
    secureAH.PostCommodity({ itemID = 12363 }, 1, 5, 50000)
    advanceTimers(35)
    eq(#findRows("AH_POST"), 0, "Secure-hook unverified post discarded on 30s timeout (no phantom AH_POST)")

    -- Replaced unverified post discards previous instead of flushing phantom AH_POST
    secureAH.PostCommodity({ itemID = 12363 }, 1, 5, 50000)
    secureAH.PostItem({ itemID = 13468 }, 1, 1, 80000, 80000)
    eq(#findRows("AH_POST"), 0, "Replacing unverified secure-hook post does not flush phantom AH_POST")

    -- Confirming via AUCTION_HOUSE_AUCTION_CREATED records exactly 1 AH_POST
    Capture.OnEvent(nil, "AUCTION_HOUSE_AUCTION_CREATED", 7702)
    eq(#findRows("AH_POST"), 1, "AUCTION_HOUSE_AUCTION_CREATED confirms secure-hook post")

    -- Confirming via OWNED_AUCTIONS_UPDATED (owned count increased) records AH_POST
    secureAH.PostCommodity({ itemID = 12363 }, 1, 5, 50000)
    ownedCnt = 2
    Capture.OnEvent(nil, "OWNED_AUCTIONS_UPDATED")
    eq(#findRows("AH_POST"), 2, "Matching OWNED_AUCTIONS_UPDATED count increase confirms secure-hook post")

    _G.hooksecurefunc = savedHook
    _G.C_AuctionHouse = savedAH
end

-- 6d. MAJOR #4: MailHelper loots 4 identical auction-sale mails cleanly without hitting MAX_SLOT_RETRIES=2
do
    clearTimers()
    freeBagSlots = 10
    inbox = {}
    for k = 1, 4 do
        inbox[k] = { sender = "Auction House", subject = "Auction successful: Runecloth", money = 5000, cod = 0, hasItem = 0, inv = "seller" }
    end
    _G.GetInboxNumItems = function() return #inbox, #inbox end
    _G.GetInboxHeaderInfo = function(i)
        local m = inbox[i]; if not m then return end
        return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
    end
    _G.GetInboxInvoiceInfo = function(i)
        local m = inbox[i]; return m and m.inv or nil
    end
    local lootedIdentical = 0
    _G.TakeInboxMoney = function(i)
        lootedIdentical = lootedIdentical + 1
        table.remove(inbox, i)
    end

    MH.OnEvent(nil, "MAIL_SHOW")
    MH.Start("ah_sales")
    local steps = 0
    while MH.IsActive() and steps < 20 do
        steps = steps + 1
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(MH.IsActive(), false, "4 identical AH sales batch finishes")
    eq(lootedIdentical, 4, "All 4 identical AH sale mails looted without false MAX_SLOT_RETRIES block")
    eq(#inbox, 0, "Inbox emptied of all 4 identical AH sale mails")
    eq(MH.GetState().skippedBlocked, 0, "0 identical AH sale mails falsely marked blocked")
    eq(MH.GetState().lootedCount, 4, "lootedCount equals 4 for 4 identical AH sale mails")
end

-- 6e. Re-review BLOCKER: Retrying a 45,000c buyer invoice after wasRead/daysLeft flip dedupes cleanly;
--     a second 90,000c invoice for the same item before BAG_UPDATE_DELAYED yields qty=2, avg=67,500c!
do
    _G.MerchantMasterLedgerDB = {}
    Store.Init()
    cash = 500000
    bagQty = { [13468] = 0 }
    local winMails = {
        [1] = { sender = "Auction House", subject = "Auction won: Black Lotus", inv = "buyer", name = "Black Lotus", seller = "SellerB", bid = 90000, buyout = 90000, count = 1, id = 13468, wasRead = false, daysLeft = 30 },
        [2] = { sender = "Auction House", subject = "Auction won: Black Lotus", inv = "buyer", name = "Black Lotus", seller = "SellerA", bid = 45000, buyout = 45000, count = 1, id = 13468, wasRead = false, daysLeft = 30 },
    }
    _G.ATTACHMENTS_MAX_RECEIVE = 1
    _G.GetInboxNumItems = function() return #winMails end
    _G.GetInboxHeaderInfo = function(i)
        local m = winMails[i]; if not m then return end
        return nil, nil, m.sender, m.subject, 0, 0, m.daysLeft, 1, m.wasRead, false
    end
    _G.GetInboxInvoiceInfo = function(i)
        local m = winMails[i]; if not m then return end
        return m.inv, m.name, m.seller, m.bid, m.buyout, 0, 0, 0, 0, 0, m.count
    end
    _G.GetInboxItem = function(i, slot)
        local m = winMails[i]; if not m or slot ~= 1 then return end
        return m.name, m.id, nil, m.count
    end
    _G.GetInboxItemLink = function(i, slot)
        local m = winMails[i]; if not m or slot ~= 1 then return end
        return "|Hitem:" .. tostring(m.id) .. "|h[" .. m.name .. "]|h"
    end

    Capture._preTakeMail(2)
    -- Mutate wasRead & daysLeft on slot 2, then retry slot 2 before staging slot 1 (90,000c)
    winMails[2].wasRead = true
    winMails[2].daysLeft = 29.99
    Capture._preTakeMail(2)
    Capture._preTakeMail(1)
    bagQty[13468] = 2
    Capture.OnEvent(nil, "BAG_UPDATE_DELAYED")
    local bQty, bAvg = Store.Basis("Normal-Horde", 13468)
    eq(bQty, 2, "45,000c (retried after wasRead/daysLeft flip) + 90,000c records basis qty=2")
    eq(bAvg, 67500, "45,000c + 90,000c records exact avg basis 67,500c (not 45,000c)")
    eq(#findRows("AH_BUY"), 2, "Exactly 2 AH_BUY rows recorded (retry deduped)")
end

-- 6f. Re-review MINOR: Shifted blocked mail does not retry again or inflate skippedBlocked when lower slot is looted
do
    clearTimers()
    freeBagSlots = 10
    inbox = {
        [1] = { sender = "Friend", subject = "Healthy Gold", money = 1000, cod = 0, hasItem = 0 },
        [2] = { sender = "Stuck", subject = "Stuck Mail", money = 5000, cod = 0, hasItem = 0 },
    }
    _G.GetInboxNumItems = function() return #inbox, #inbox end
    _G.GetInboxHeaderInfo = function(i)
        local m = inbox[i]; if not m then return end
        return nil, nil, m.sender, m.subject, m.money, m.cod, 30, m.hasItem, false, false
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    local stuckTries, healthyTries = 0, 0
    _G.TakeInboxMoney = function(i)
        local m = inbox[i]
        if m and m.sender == "Stuck" then
            stuckTries = stuckTries + 1
            -- Stuck mail remains in inbox!
        elseif m then
            healthyTries = healthyTries + 1
            table.remove(inbox, i)
        end
    end

    MH.OnEvent(nil, "MAIL_SHOW")
    MH.Start("all")
    -- Attempt 1 on slot 2 (Stuck) -> watchdog -> Attempt 2 on slot 2 (Stuck) -> watchdog -> skips slot 2 & loots slot 1 (Healthy)!
    advanceTimers(1.25)
    advanceTimers(1.25)
    -- Slot 1 was looted and removed; Stuck shifted from index 2 -> index 1. Fire MAIL_INBOX_UPDATE!
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(MH.IsActive(), false, "Batch finishes cleanly after looting lower healthy slot")
    eq(healthyTries, 1, "Healthy slot 1 looted once")
    eq(stuckTries, 2, "Shifted blocked mail is NOT retried after shifting down from index 2 to 1")
    eq(MH.GetState().skippedBlocked, 1, "skippedBlocked stays 1 (not inflated to 2 after shift)")
    eq(MH.GetState().lootedCount, 1, "lootedCount reflects only the 1 healthy mail looted")
end

-- =========================================================================
-- 7. Feature D: Mail Presets Data Model, Surname Normalization & Deduplication
-- =========================================================================
do
    local savedGetRealm = _G.GetRealmName
    local savedGetPlayer = host.GetPlayerFullName
    local savedDBChars = _G.MerchantMasterDB.chars
    local savedMailPresets = _G.MerchantMasterDB.mailPresets

    _G.GetRealmName = function() return "Wild Growth" end
    host.GetPlayerFullName = function() return "Hero Lightbringer", "Hero" end
    _G.MerchantMasterDB.mailPresets = nil
    _G.MerchantMasterDB.chars = {
        ["Normal-Horde-Wild Growth-Hero Lightbringer"] = { name = "Hero Lightbringer", realm = "Wild Growth", economy = "Normal-Horde" },
        ["Normal-Horde-Wild Growth-Elara Vance"] = { name = "Elara Vance", realm = "Wild Growth", economy = "Normal-Horde" },
        ["Normal-Horde-Wild Growth-Goldbank"] = { name = "Goldbank", realm = "Wild Growth", economy = "Normal-Horde" },
        ["PvP-Alliance-Wild Growth-OtherEcon"] = { name = "OtherEcon", realm = "Wild Growth", economy = "PvP-Alliance" },
    }

    local cfg = MH.GetMailPresetsConfig()
    check(type(cfg) == "table" and type(cfg.display) == "table" and type(cfg.byEcon) == "table",
        "GetMailPresetsConfig initializes MerchantMasterDB.mailPresets")
    eq(cfg.display.showIcon, true, "display.showIcon defaults to true")
    eq(cfg.display.showName, true, "display.showName defaults to true")
    eq(cfg.display.showRole, true, "display.showRole defaults to true")
    eq(cfg.display.warnUnsaved, true, "display.warnUnsaved defaults to true")

    -- WoW Forever surname-safe normalization & realm stripping
    eq(MH.SetPresetCharacter("bank", "  Goldbank-WildGrowth  "), "Goldbank", "Strips compact -CurrentRealm and trims outer spaces")
    eq(MH.SetPresetCharacter("auction", "goldbank-Wild Growth"), "goldbank", "Strips spaced -CurrentRealm case-insensitively")
    eq(MH.SetPresetCharacter("alchemy", "  Goldbank "), "Goldbank", "Same char stored under alchemy")
    eq(MH.SetPresetCharacter("cooking", "Goldbank"), "Goldbank", "Same char stored under cooking")
    eq(MH.SetPresetCharacter("mainCrafter", "  Elara Vance-wildgrowth  "), "Elara Vance", "Preserves internal WoW Forever surname space while stripping realm")
    eq(MH.SetPresetCharacter("enchanting", "Elara Vance"), "Elara Vance", "Deduplicates surname character across roles")
    eq(MH.SetPresetCharacter("tailoring", "Hero Lightbringer-WildGrowth"), "Hero Lightbringer", "Stores current player as tailoring alt")
    eq(MH.SetPresetCharacter("engineering", "CrossAlt-OtherRealm"), "CrossAlt-OtherRealm", "Preserves foreign -OtherRealm suffix")

    -- Investment Storage role preset works alongside Bank, Auction, Main Crafter
    eq(MH.SetPresetCharacter("investmentStorage", "  VaultHold-WildGrowth  "), "VaultHold",
        "Investment Storage normalizes character name and strips current realm")
    local okInv, invRec = MH.IsSavedMailRecipient("vaulthold")
    check(okInv == true and invRec and invRec.roleLabel == "Investment Storage" and invRec.icon == 133786,
        "Investment Storage appears cleanly in quick-pick recipient entries")
    MH.SetPresetCharacter("investmentStorage", "")

    -- Economy isolation
    MH.SetPresetCharacter("bank", "AllyBank", "PvP-Alliance")
    local hordeEntries = MH.BuildPresetRecipientEntries("Normal-Horde")
    local allyEntries = MH.BuildPresetRecipientEntries("PvP-Alliance")
    eq(#allyEntries, 1, "PvP-Alliance economy isolated with 1 entry")
    eq(allyEntries[1].name, "AllyBank", "PvP-Alliance entry preserves its own bank")

    -- Deduplication, priority icon, 2-role cap + (+N more), and isSelf
    eq(#hordeEntries, 4, "Normal-Horde deduplicates 8 role assignments into 4 unique characters")
    eq(hordeEntries[1].name, "Goldbank", "First entry is bank priority")
    eq(hordeEntries[1].icon, 133784, "Bank role wins priority icon 133784")
    eq(hordeEntries[1].roleLabel, "Bank / Auction (+2 more)", "Role label caps at 2 roles + (+N more)")
    eq(hordeEntries[1].allRolesText, "Bank, Auction, Alchemy, Cooking", "Full roles preserved for tooltip")
    eq(hordeEntries[1].isSelf, false, "Bank alt is not marked isSelf")

    eq(hordeEntries[2].name, "Elara Vance", "Second entry preserves surname")
    eq(hordeEntries[2].icon, 136241, "Main Crafter role icon 136241")
    eq(hordeEntries[2].roleLabel, "Main Crafter / Enchanting", "2 roles combined cleanly")
    eq(hordeEntries[2].initials, "EV", "2-letter initials use first+last surname initials")

    eq(hordeEntries[3].name, "CrossAlt-OtherRealm", "Engineering entry keeps foreign realm")
    eq(hordeEntries[3].icon, 136243, "Engineering role icon 136243")

    eq(hordeEntries[4].name, "Hero Lightbringer", "Tailoring entry matches self")
    eq(hordeEntries[4].isSelf, true, "Current player entry marked isSelf = true")

    -- IsSavedMailRecipient checks
    local okSaved1, rec1 = MH.IsSavedMailRecipient("elara vance-WildGrowth")
    check(okSaved1 == true and rec1 and rec1.name == "Elara Vance", "IsSavedMailRecipient matches surname + compact realm case-insensitively")
    local okSaved2 = MH.IsSavedMailRecipient("CrossAlt-OtherRealm")
    eq(okSaved2, true, "IsSavedMailRecipient matches foreign realm exact char")
    local okUnsaved = MH.IsSavedMailRecipient("Random Stranger")
    eq(okUnsaved, false, "IsSavedMailRecipient returns false for unsaved recipient")

    -- Known economy characters
    local known = MH.GetKnownEconomyCharacters("Normal-Horde")
    check(#known >= 4 and known[1].isSelf == true and known[1].name == "Hero Lightbringer",
        "GetKnownEconomyCharacters puts self first and filters by economy")
    local sawOtherEcon = false
    for _, k in ipairs(known) do
        if k.name == "OtherEcon" then sawOtherEcon = true end
    end
    eq(sawOtherEcon, false, "GetKnownEconomyCharacters excludes other economies")

    _G.GetRealmName = savedGetRealm
    host.GetPlayerFullName = savedGetPlayer
    _G.MerchantMasterDB.chars = savedDBChars
    _G.MerchantMasterDB.mailPresets = savedMailPresets
end

-- =========================================================================
-- 8 & 9. Feature D: Mailbox Quick-Pick Panels + Unsaved-Recipient Safety Net
-- =========================================================================
do
    -- Save all globals we mock locally
    local savedMailFrame = _G.MailFrame
    local savedSendMailFrame = _G.SendMailFrame
    local savedInboxFrame = _G.InboxFrame
    local savedOpenMailFrame = _G.OpenMailFrame
    local savedNameBox = _G.SendMailNameEditBox
    local savedSubjBox = _G.SendMailSubjectEditBox
    local savedSendBtn = _G.SendMailMailButton
    local savedTab1 = _G.MailFrameTab1
    local savedTab2 = _G.MailFrameTab2
    local savedCanSend = _G.SendMailFrame_CanSend
    local savedGetSendItem = _G.GetSendMailItem
    local savedGetSendLink = _G.GetSendMailItemLink
    local savedSendMail = _G.SendMail
    local savedPopups = _G.StaticPopupDialogs
    local savedPopupShow = _G.StaticPopup_Show
    local savedPopupHide = _G.StaticPopup_Hide
    local savedGetRealm = _G.GetRealmName
    local savedGetPlayer = host.GetPlayerFullName
    local savedMailPresets = _G.MerchantMasterDB.mailPresets
    local savedBar = MH.bar
    local savedPresetsPanel = MH.presetsPanel
    local savedInboxStrip = MH.inboxQuickStrip
    local savedItemPicker = MH.itemPickerPanel
    local savedOpenMailBtn = MH.openMailBtn
    local savedGetInboxNum = _G.GetInboxNumItems
    local savedGetInboxHeader = _G.GetInboxHeaderInfo
    local savedGetInboxItem = _G.GetInboxItem
    local savedGetInboxLink = _G.GetInboxItemLink
    local savedTakeInboxItem = _G.TakeInboxItem
    local savedGetInboxInvoice = _G.GetInboxInvoiceInfo
    local savedCItem = _G.C_Item
    local savedAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
    local savedOpenMailReplyBtn = _G.OpenMailReplyButton

    _G.GetRealmName = function() return "Forever" end
    host.GetPlayerFullName = function() return "Hero", "Hero" end
    _G.MerchantMasterDB.mailPresets = nil
    MH.bar = nil
    MH.presetsPanel = nil
    MH.inboxQuickStrip = nil
    MH.itemPickerPanel = nil
    MH.openMailBtn = nil

    -- Build local Blizzard MailFrame mocks
    local mailFrame = makeFrame("Frame", "MailFrame", nil)
    local sendFrame = makeFrame("Frame", "SendMailFrame", mailFrame)
    local inboxFrame = makeFrame("Frame", "InboxFrame", mailFrame)
    local openMailFrame = makeFrame("Frame", "OpenMailFrame", mailFrame)
    sendFrame:Hide()
    inboxFrame:Show()
    openMailFrame:Hide()

    local nameBox = makeFrame("EditBox", "SendMailNameEditBox", sendFrame)
    local origSetText = nameBox.SetText
    nameBox.SetText = function(self, t)
        origSetText(self, t)
        if self._scripts.OnTextChanged then
            self._scripts.OnTextChanged(self, false)
        end
    end

    local subjFocusCount = 0
    local subjBox = makeFrame("EditBox", "SendMailSubjectEditBox", sendFrame)
    subjBox.SetFocus = function() subjFocusCount = subjFocusCount + 1 end

    local sendMailCalls = {}
    local sendMailFn = function(recipient, subject, body)
        sendMailCalls[#sendMailCalls + 1] = { recipient = recipient, subject = subject, body = body }
    end
    _G.SendMail = sendMailFn

    local sendBtn = makeFrame("Button", "SendMailMailButton", sendFrame)
    sendBtn:SetScript("OnClick", function()
        _G.SendMail(nameBox:GetText(), subjBox:GetText(), "")
    end)

    local tab2Clicks = 0
    local tab1 = makeFrame("Button", "MailFrameTab1", mailFrame)
    local tab2 = makeFrame("Button", "MailFrameTab2", mailFrame)
    tab2:SetScript("OnClick", function()
        tab2Clicks = tab2Clicks + 1
        inboxFrame:Hide()
        sendFrame:Show()
    end)

    local canSendCalls = 0
    _G.SendMailFrame_CanSend = function() canSendCalls = canSendCalls + 1 end

    local sendAttachments = {}
    _G.GetSendMailItem = function(slot)
        local it = sendAttachments[slot]
        if it then return it.name, it.id, 134400, it.count end
    end
    _G.GetSendMailItemLink = function(slot)
        local it = sendAttachments[slot]
        if it then return "|Hitem:" .. tostring(it.id) .. "|h[" .. it.name .. "]|h" end
    end

    local shownPopups = {}
    local hiddenPopups = {}
    _G.StaticPopupDialogs = {}
    _G.StaticPopup_Show = function(which, textArg1)
        shownPopups[#shownPopups + 1] = { which = which, arg1 = textArg1 }
        return { which = which }
    end
    _G.StaticPopup_Hide = function(which)
        hiddenPopups[#hiddenPopups + 1] = which
    end

    _G.MailFrame = mailFrame
    _G.SendMailFrame = sendFrame
    _G.InboxFrame = inboxFrame
    _G.OpenMailFrame = openMailFrame
    openMailFrame.GetLeft = function() return 0 end
    local openMailReplyBtn = makeFrame("Button", "OpenMailReplyButton", openMailFrame)
    openMailReplyBtn.GetLeft = function() return 84 end
    _G.OpenMailReplyButton = openMailReplyBtn
    _G.SendMailNameEditBox = nameBox
    _G.SendMailSubjectEditBox = subjBox
    _G.SendMailMailButton = sendBtn
    _G.MailFrameTab1 = tab1
    _G.MailFrameTab2 = tab2

    -- Configure presets (2 non-self + 1 self)
    MH.SetPresetCharacter("bank", "Goldbank")
    MH.SetPresetCharacter("auction", "Elara Vance")
    MH.SetPresetCharacter("alchemy", "Hero")

    local function hasPoint(widget, pt, relFrame, relPt, x, y)
        for _, p in ipairs((widget and widget._points) or {}) do
            if p[1] == pt and p[2] == relFrame and p[3] == relPt and p[4] == x and p[5] == y then
                return true
            end
        end
        return false
    end
    local function hasBottomMailAnchor(widget)
        for _, p in ipairs((widget and widget._points) or {}) do
            if p[2] == mailFrame and (p[3] == "BOTTOMLEFT" or p[3] == "BOTTOMRIGHT") then
                return true
            end
        end
        return false
    end

    -- Open Mailbox (Inbox visible, SendMail hidden)
    MH.OnEvent(nil, "MAIL_SHOW")
    eq(_G.SendMail, sendMailFn, "MailHelper NEVER wraps _G.SendMail (keeps Analytics Capture hook clean)")
    eq(MH.bar, nil, "Legacy green Mail Helper panel is removed (Open All / AH Sales / Expired / Won not shown)")
    check(MH.itemPickerPanel ~= nil and MH.itemPickerPanel._name == "MerchantMasterMailItemsPanel",
        "Mail Items picker panel created with name MerchantMasterMailItemsPanel")
    eq(MH.itemPickerPanel:GetWidth(), 280, "Mail Items picker width is 280px")
    eq(MH.itemPickerPanel.refreshBtn:GetWidth(), 54, "Mail Items Refresh button width is 54px")
    eq(MH.itemPickerPanel.stopBtn:GetWidth(), 44, "Mail Items Stop button width is 44px")
    check(not hasBottomMailAnchor(MH.itemPickerPanel), "Mail Items picker NEVER anchors below MailFrame")

    check(MH.presetsPanel ~= nil and MH.presetsPanel._name == "MerchantMasterMailPresetsPanel",
        "Send Mail presets panel created with name MerchantMasterMailPresetsPanel")
    eq(MH.presetsPanel:GetWidth(), 280, "Mail Recipients presets panel width is 280px")
    check(MH.presetsPanel.statusPill ~= nil and MH.presetsPanel.statusPill.frame:GetWidth() <= 260,
        "Mail Recipients statusPill width is strictly <= 260px")
    eq(MH.presetsPanel.statusPill.label._wordWrap, false, "statusPill label disables word wrap")
    check(hasPoint(MH.presetsPanel.statusPill.label, "LEFT", MH.presetsPanel.statusPill.frame, "LEFT", 10, 0)
        and hasPoint(MH.presetsPanel.statusPill.label, "RIGHT", MH.presetsPanel.statusPill.frame, "RIGHT", -10, 0),
        "statusPill label is strictly clamped inside pill (+10 LEFT .. -10 RIGHT)")
    eq(MH.inboxQuickStrip, nil, "AH-055: Dead inboxQuickStrip frame is not allocated")
    eq(MH.GetState().inboxQuickStripShown, false, "AH-055: GetState().inboxQuickStripShown stays false")

    -- InboxFrame stacking: MH.itemPickerPanel on top (MailFrame TOPRIGHT 6,0), MH.presetsPanel cleanly underneath
    eq(MH.itemPickerPanel:IsShown(), true, "Mail Items picker shown on InboxFrame")
    eq(MH.presetsPanel:IsShown(), true, "Mail Recipients shown below Mail Items on InboxFrame when presets exist")
    check(hasPoint(MH.itemPickerPanel, "TOPLEFT", mailFrame, "TOPRIGHT", 6, 0),
        "On InboxFrame, MH.itemPickerPanel anchors at TOPLEFT -> MailFrame TOPRIGHT (6, 0)")
    check(hasPoint(MH.presetsPanel, "TOPLEFT", MH.itemPickerPanel, "BOTTOMLEFT", 0, -6),
        "On InboxFrame, MH.presetsPanel stacks under MH.itemPickerPanel at BOTTOMLEFT (0, -6)")

    -- Opening an inbox mail hides BOTH MH.itemPickerPanel and MH.presetsPanel
    openMailFrame:Show()
    MH.RefreshPresetsUI()
    eq(MH.itemPickerPanel:IsShown(), false, "OpenMailFrame shown hides MH.itemPickerPanel")
    eq(MH.presetsPanel:IsShown(), false, "OpenMailFrame shown hides MH.presetsPanel")
    eq(MH.GetState().inboxQuickStripShown, false, "OpenMailFrame shown keeps inboxQuickStripShown false")
    openMailFrame:Hide()
    MH.RefreshPresetsUI()
    eq(MH.itemPickerPanel:IsShown(), true, "Closing OpenMailFrame restores MH.itemPickerPanel on InboxFrame")
    eq(MH.presetsPanel:IsShown(), true, "Closing OpenMailFrame restores MH.presetsPanel on InboxFrame")

    -- Clicking preset row from Inbox switches to SendMail tab, hides itemPickerPanel, and anchors presetsPanel at top
    MH.presetsPanel.buttons[2]:Click()
    eq(tab2Clicks, 1, "Clicking recipient row from Inbox switches to Send Mail tab via MailFrameTab2:Click()")
    eq(nameBox:GetText(), "Elara Vance", "Clicking recipient row fills SendMailNameEditBox")
    check(canSendCalls >= 1, "Clicking recipient row triggers SendMailFrame_CanSend()")
    eq(subjFocusCount, 1, "Clicking recipient row from Inbox focuses SendMailSubjectEditBox")
    eq(MH.presetsPanel:IsShown(), true, "Presets panel shows when SendMailFrame is active")
    eq(MH.itemPickerPanel:IsShown(), true, "Mail Items top bar stays visible when SendMailFrame is active")
    eq(MH.itemPickerPanel:GetHeight(), 56, "Mail Items top bar collapses to 56px header+tabs on SendMailFrame")
    check(hasPoint(MH.itemPickerPanel, "TOPLEFT", mailFrame, "TOPRIGHT", 6, 0),
        "On SendMailFrame, MH.itemPickerPanel anchors at TOPLEFT -> MailFrame TOPRIGHT (6, 0)")
    check(hasPoint(MH.presetsPanel, "TOPLEFT", MH.itemPickerPanel, "BOTTOMLEFT", 0, -6),
        "On SendMailFrame with presets, MH.presetsPanel stacks underneath MH.itemPickerPanel")
    check(not hasBottomMailAnchor(MH.presetsPanel), "On SendMailFrame, MH.presetsPanel NEVER anchors below MailFrame")
    check((MH.presetsPanel.statusFs:GetText() or ""):find("Saved: Auction", 1, true) ~= nil,
        "Status pill shows Saved: Auction for Elara Vance")
    check(MH.presetsPanel.statusPill.frame:GetWidth() <= 260,
        "Saved status pill stays <= 260px wide")

    -- Verify long multi-role Saved pill clamps cleanly inside 260px without overflowing
    MH.SetPresetCharacter("mainCrafter", "Grommash Hellscream")
    MH.SetPresetCharacter("leatherworking", "Grommash Hellscream")
    MH.SetPresetCharacter("blacksmithing", "Grommash Hellscream")
    MH.SetPresetCharacter("engineering", "Grommash Hellscream")
    nameBox:SetText("Grommash Hellscream")
    check(MH.presetsPanel.statusPill.frame:GetWidth() <= 260,
        "Long multi-role Saved status pill stays strictly <= 260px wide")
    check(MH.presetsPanel.statusPill.label:GetStringWidth() <= 240,
        "Long multi-role Saved status pill text fits within 240px inner bounds without overflowing")
    -- Reset test multi-role character so subsequent index assertions stay clean
    MH.SetPresetCharacter("mainCrafter", "")
    MH.SetPresetCharacter("leatherworking", "")
    MH.SetPresetCharacter("blacksmithing", "")
    MH.SetPresetCharacter("engineering", "")
    nameBox:SetText("Elara Vance")

    -- Verify SendMailFrame and InboxFrame visibility when 0 presets are saved
    local savedPresetsBackup = _G.MerchantMasterDB.mailPresets
    _G.MerchantMasterDB.mailPresets = nil
    MH.RefreshPresetsUI()
    eq(MH.presetsPanel:IsShown(), false, "On SendMailFrame with 0 presets, MH.presetsPanel hides")
    eq(MH.itemPickerPanel:IsShown(), true, "On SendMailFrame with 0 presets, MH.itemPickerPanel stays visible on top")
    eq(MH.itemPickerPanel:GetHeight(), 56, "On SendMailFrame with 0 presets, MH.itemPickerPanel stays at 56px")
    sendFrame:Hide()
    inboxFrame:Show()
    MH.RefreshPresetsUI()
    eq(MH.presetsPanel:IsShown(), false, "On InboxFrame with 0 presets, MH.presetsPanel hides")
    eq(MH.itemPickerPanel:IsShown(), true, "On InboxFrame with 0 presets, MH.itemPickerPanel stays visible")
    check(hasPoint(MH.itemPickerPanel, "TOPLEFT", mailFrame, "TOPRIGHT", 6, 0),
        "On InboxFrame with 0 presets, MH.itemPickerPanel anchors directly at MailFrame TOPRIGHT (6, 0)")
    _G.MerchantMasterDB.mailPresets = savedPresetsBackup
    inboxFrame:Hide()
    sendFrame:Show()
    MH.RefreshPresetsUI()

    -- Display option toggles & 2-letter initials fallback when all 3 unchecked
    MH.SetDisplayOption("showIcon", false)
    MH.SetDisplayOption("showName", false)
    MH.SetDisplayOption("showRole", false)
    eq(MH.presetsPanel.buttons[2].initFs:IsShown(), true, "All 3 display toggles off falls back to 2-letter initials")
    eq(MH.presetsPanel.buttons[2].initFs:GetText(), "EV", "Initials fallback renders EV for Elara Vance")
    MH.SetDisplayOption("showIcon", true)
    MH.SetDisplayOption("showName", true)
    MH.SetDisplayOption("showRole", true)
    eq(MH.presetsPanel.buttons[2].initFs:IsShown(), false, "Re-enabling display toggles hides initials fallback")

    -- Clicking preset panel button fills recipient
    MH.presetsPanel.buttons[1]:Click()
    eq(nameBox:GetText(), "Goldbank", "Clicking Send Mail preset panel button fills Goldbank")

    -- Pagination when > 8 unique characters saved
    MH.SetPresetCharacter("mainCrafter", "AltThree")
    MH.SetPresetCharacter("blacksmithing", "AltFour")
    MH.SetPresetCharacter("enchanting", "AltFive")
    MH.SetPresetCharacter("engineering", "AltSix")
    MH.SetPresetCharacter("leatherworking", "AltSeven")
    MH.SetPresetCharacter("tailoring", "AltEight")
    MH.SetPresetCharacter("cooking", "AltNine")
    eq(MH.presetsPanel.nextBtn:IsShown(), true, "Pagination next button shown when > 8 presets")
    eq(MH.presetsPanel.pageFs:GetText(), "1 / 2", "Pagination displays page 1 / 2")
    MH.presetsPanel.nextBtn:Click()
    eq(MH.presetsPanel.pageFs:GetText(), "2 / 2", "Clicking next advances to page 2 / 2")
    MH.presetsPanel.prevBtn:Click()
    eq(MH.presetsPanel.pageFs:GetText(), "1 / 2", "Clicking prev returns to page 1 / 2")

    -- Safety Net Test 1: Gold-only / text-only mail to unsaved recipient sends WITHOUT popup
    sendAttachments = {}
    nameBox:SetText("Stranger One")
    check((MH.presetsPanel.statusFs:GetText() or ""):find("Unsaved recipient", 1, true) ~= nil,
        "Status pill shows Unsaved recipient for Stranger One")
    shownPopups = {}
    sendMailCalls = {}
    sendBtn:Click()
    eq(#shownPopups, 0, "Gold-only/text-only mail to unsaved recipient does NOT show popup")
    eq(#sendMailCalls, 1, "Gold-only/text-only mail sends immediately")

    -- Safety Net Test 2: Items mailed to SAVED recipient sends WITHOUT popup
    sendAttachments = { [1] = { name = "Black Lotus", id = 13468, count = 2 } }
    eq(MH.HasSendMailItems(), true, "HasSendMailItems returns true when attachment slot 1 has an item")
    nameBox:SetText("Elara Vance-Forever")
    shownPopups = {}
    sendMailCalls = {}
    sendBtn:Click()
    eq(#shownPopups, 0, "Mailing items to saved surname+realm recipient does NOT show popup")
    eq(#sendMailCalls, 1, "Saved recipient item mail sends immediately")

    -- Safety Net Test 3: Items mailed to UNSAVED recipient intercepts & shows confirmation popup
    nameBox:SetText("Random Buyer")
    shownPopups = {}
    hiddenPopups = {}
    sendMailCalls = {}
    sendBtn:Click()
    eq(#sendMailCalls, 0, "Unsaved item mail is suppressed before SendMail runs (zero phantom Capture records)")
    eq(#shownPopups, 1, "Unsaved item mail shows confirmation StaticPopup")
    eq(shownPopups[1].which, "MERCHANTMASTER_CONFIRM_UNSAVED_MAIL", "Popup key is MERCHANTMASTER_CONFIRM_UNSAVED_MAIL")
    eq(shownPopups[1].arg1, "Random Buyer", "Popup formats recipient name")
    local dlg = _G.StaticPopupDialogs["MERCHANTMASTER_CONFIRM_UNSAVED_MAIL"]
    check(type(dlg) == "table" and dlg.button1 == "I am aware" and dlg.button2 == "No",
        "Popup buttons are 'I am aware' and 'No'")
    check(dlg.text == "Are you sure you want to send items towards this character?\n\nRecipient: %s\n(Not in your saved Mail Recipients list)",
        "Popup dialog text matches specification exactly")
    eq(MH.GetState().pendingConfirm, "Random Buyer", "pendingConfirm tracks unsaved recipient")

    -- Clicking "No" (OnCancel) aborts cleanly
    dlg.OnCancel()
    eq(MH.GetState().pendingConfirm, nil, "OnCancel clears pendingConfirm")
    eq(#sendMailCalls, 0, "Cancelling popup sends 0 mails")

    -- Editing recipient name auto-hides popup and clears pendingConfirm
    sendBtn:Click()
    eq(MH.GetState().pendingConfirm, "Random Buyer", "pendingConfirm set before text edit")
    hiddenPopups = {}
    nameBox:SetText("Other Stranger")
    eq(MH.GetState().pendingConfirm, nil, "Editing SendMailNameEditBox clears pendingConfirm")
    eq(hiddenPopups[#hiddenPopups], "MERCHANTMASTER_CONFIRM_UNSAVED_MAIL", "Editing recipient auto-hides popup")

    -- MAIL_SEND_INFO_UPDATE and MAIL_FAILED auto-hide popup
    sendBtn:Click()
    eq(MH.GetState().pendingConfirm, "Other Stranger", "pendingConfirm set for Other Stranger")
    MH.OnEvent(nil, "MAIL_SEND_INFO_UPDATE")
    eq(MH.GetState().pendingConfirm, nil, "MAIL_SEND_INFO_UPDATE clears pendingConfirm")

    -- Clicking "I am aware" (OnAccept) sends ONCE with one-shot bypass and clears bypass immediately
    sendBtn:Click()
    eq(MH.GetState().pendingConfirm, "Other Stranger", "pendingConfirm armed for OnAccept")
    sendMailCalls = {}
    dlg.OnAccept()
    eq(#sendMailCalls, 1, "OnAccept invokes original SendMail button handler once")
    eq(sendMailCalls[1].recipient, "Other Stranger", "OnAccept sends to confirmed unsaved recipient")
    eq(MH.GetState().bypassConfirmRecipient, nil, "One-shot bypassConfirmRecipient cleared immediately after send")
    eq(MH.GetState().pendingConfirm, nil, "pendingConfirm cleared after OnAccept")

    -- Subsequent click to same unsaved recipient still prompts again (bypass was strictly one-shot)
    shownPopups = {}
    sendBtn:Click()
    eq(#shownPopups, 1, "Second send to same unsaved recipient prompts again (one-shot bypass)")

    -- If items removed before OnAccept, OnAccept refuses to send
    sendAttachments = {}
    sendMailCalls = {}
    dlg.OnAccept()
    eq(#sendMailCalls, 0, "OnAccept refuses if attachments were removed before confirm")

    -- Disabling warnUnsaved allows unsaved item mail to send without popup
    sendAttachments = { [1] = { name = "Black Lotus", id = 13468, count = 1 } }
    MH.SetDisplayOption("warnUnsaved", false)
    shownPopups = {}
    sendMailCalls = {}
    sendBtn:Click()
    eq(#shownPopups, 0, "warnUnsaved = false disables unsaved recipient popup")
    eq(#sendMailCalls, 1, "warnUnsaved = false sends item mail immediately")

    -- Mail Items categorized scanner/fetcher + OpenMailFrame "Get all items" button tests
    sendFrame:Hide()
    inboxFrame:Show()
    MH.RefreshPresetsUI()
    local mockInbox = {
        [1] = {
            sender = "The Endboss", subject = "Leather & Herbs", money = 0, cod = 0, hasItem = 2,
            atts = {
                [1] = { name = "Thick Leather", id = 4304, icon = 134254, count = 20, quality = 1, classID = 7 },
                [2] = { name = "Wildvine", id = 8153, icon = 134187, count = 20, quality = 1, classID = 7 },
            },
        },
        [2] = {
            sender = "The Endboss", subject = "Lens + More Leather", money = 0, cod = 0, hasItem = 2,
            atts = {
                [1] = { name = "Green Lens", id = 10504, icon = 133022, count = 1, quality = 3, classID = 4 },
                [2] = { name = "Thick Leather", id = 4304, icon = 134254, count = 10, quality = 1, classID = 7 },
            },
        },
        [3] = {
            sender = "Alchemist", subject = "Potions", money = 0, cod = 0, hasItem = 1,
            atts = {
                [1] = { name = "Major Healing Potion", id = 13446, icon = 134834, count = 5, quality = 1, classID = 0 },
            },
        },
        [4] = {
            sender = "Scammer", subject = "COD Trap", money = 0, cod = 50000, hasItem = 1,
            atts = {
                [1] = { name = "Thick Leather", id = 4304, icon = 134254, count = 5, quality = 1, classID = 7 },
            },
        },
    }
    local classByID = {
        [4304] = 7, -- Trade Goods -> mats
        [8153] = 7, -- Trade Goods -> mats
        [10504] = 4, -- Armor -> gear
        [13446] = 0, -- Consumable -> consumable
    }
    _G.C_Item = _G.C_Item or {}
    _G.C_Item.GetItemInfoInstant = function(spec)
        local id = tonumber(spec)
        if not id and type(spec) == "string" then
            id = tonumber(spec:match("item:(%d+)"))
        end
        if not id or not classByID[id] then return nil end
        return id, "Item", "Sub", "", 134400, classByID[id], 0
    end
    _G.ATTACHMENTS_MAX_RECEIVE = 12
    _G.GetInboxNumItems = function() return #mockInbox, #mockInbox end
    _G.GetInboxHeaderInfo = function(i)
        local m = mockInbox[i]
        if not m then return end
        local count = 0
        for _ in pairs(m.atts or {}) do count = count + 1 end
        return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 30, count, false, false
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(i, att)
        local m = mockInbox[i]
        local a = m and m.atts and m.atts[att]
        if not a then return end
        return a.name, a.id, a.icon, a.count, a.quality or 1, true
    end
    _G.GetInboxItemLink = function(i, att)
        local m = mockInbox[i]
        local a = m and m.atts and m.atts[att]
        if not a then return end
        return "|Hitem:" .. tostring(a.id) .. "|h[" .. a.name .. "]|h"
    end
    local takenLog = {}
    _G.TakeInboxItem = function(mailID, attIndex)
        local m = mockInbox[mailID]
        local a = m and m.atts and m.atts[attIndex]
        if a then
            takenLog[#takenLog + 1] = { mailID = mailID, attIndex = attIndex, itemID = a.id, count = a.count }
            m.atts[attIndex] = nil
            local left = false
            for _ in pairs(m.atts) do left = true break end
            if not left and (m.money or 0) == 0 then
                table.remove(mockInbox, mailID)
            end
        end
    end

    -- ScanInboxItems categorizes Mats / Gear / Cons and ignores COD attachments
    local groups, catCounts = MH.ScanInboxItems()
    eq(#groups, 4, "ScanInboxItems finds 4 distinct non-COD items across inbox")
    eq(catCounts.all, 4, "ScanInboxItems All count is 4")
    eq(catCounts.mats, 2, "ScanInboxItems Mats count is 2 (Thick Leather + Wildvine)")
    eq(catCounts.gear, 1, "ScanInboxItems Gear count is 1 (Green Lens)")
    eq(catCounts.consumable, 1, "ScanInboxItems Cons count is 1 (Major Healing Potion)")
    local leatherGrp
    for _, g in ipairs(groups) do
        if g.itemID == 4304 then leatherGrp = g break end
    end
    check(leatherGrp ~= nil and leatherGrp.totalQty == 30 and leatherGrp.stackCount == 2 and leatherGrp.mailCount == 2,
        "ScanInboxItems aggregates Thick Leather totalQty=30 across 2 non-COD mails (ignoring COD mail)")

    MH.SetItemCategory("mats")
    eq(MH.GetState().itemCategory, "mats", "MH.SetItemCategory switches Mail Items category to mats")
    MH.SetItemCategory("all")
    MH.RefreshItemPickerUI()

    -- Clicking Mail Items row collects ONLY 1 stack; clicking per-row "Get All" fetches all stacks
    local leatherRow = nil
    for _, r in ipairs((MH.itemPickerPanel and MH.itemPickerPanel.rows) or {}) do
        if r._group and r._group.itemID == 4304 then leatherRow = r break end
    end
    check(leatherRow ~= nil and leatherRow.getAllBtn ~= nil and leatherRow.getAllBtn:GetText() == "Get All",
        "Mail Items Thick Leather row mounts per-row 'Get All' button")
    takenLog = {}
    freeBagSlots = 10
    leatherRow:Click()
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(MH.IsActive(), false, "Clicking Mail Items row stops after taking 1 stack")
    eq(#takenLog, 1, "Single row click took exactly 1 stack")
    eq(MH.GetState().fetchedUnits, 10, "Single row click fetched only 10 units from 1 stack")
    check(mockInbox[1].atts[1] ~= nil and mockInbox[1].atts[1].count == 20,
        "Remaining Thick Leather stack (20x) on Mail 1 was left untouched after 1-stack click")

    -- Restore Mail 2 Thick Leather stack and test clicking per-row "Get All" button
    mockInbox[2].atts[2] = { name = "Thick Leather", id = 4304, icon = 134254, count = 10, quality = 1, classID = 7 }
    MH.RefreshItemPickerUI()
    leatherRow = nil
    for _, r in ipairs((MH.itemPickerPanel and MH.itemPickerPanel.rows) or {}) do
        if r._group and r._group.itemID == 4304 then leatherRow = r break end
    end
    takenLog = {}
    leatherRow.getAllBtn:Click()
    local fGuard = 0
    while MH.IsActive() and fGuard < 20 do
        fGuard = fGuard + 1
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(MH.IsActive(), false, "Row Get All button fetch finishes cleanly")
    eq(#takenLog, 2, "Row Get All looted both non-COD Thick Leather attachments")
    eq(MH.GetState().fetchedUnits, 30, "Row Get All fetched all 30 units across stacks")
    -- Mail 4 (COD) and non-matching items remained untouched
    check(mockInbox[#mockInbox].sender == "Scammer", "COD mail remained untouched during item fetch")

    -- OpenMailFrame compact square Baron crimson "Get All" button mounts left of OpenMailReplyButton
    inboxFrame:Show()
    sendFrame:Hide()
    openMailFrame:Show()
    inboxFrame.openMailID = 2
    MH.MountOpenMailButton()
    MH.UpdateOpenMailButton()
    check(MH.openMailBtn ~= nil and MH.openMailBtn:GetText() == "Get All",
        "OpenMailFrame mounts square crimson 'Get All' button")
    eq(MH.openMailBtn:GetHeight(), 21, "OpenMail Get All button height is compact 21px")
    check(MH.openMailBtn:GetWidth() <= 68, "OpenMail Get All button width fits compact <= 68px")
    check(MH.openMailBtn._cushionTex ~= nil, "OpenMail Get All button carries Baron cushion texture layer")
    check(hasPoint(MH.openMailBtn, "RIGHT", openMailReplyBtn, "LEFT", -4, 0),
        "OpenMail Get All button anchors immediately left of OpenMailReplyButton")
    eq(MH.openMailBtn:IsShown(), true, "Get All button shows when open mail has attachments")
    local openSlots, openUnits = MH.CountOpenMailItems(2)
    eq(openSlots, 1, "Mail 2 now has 1 remaining attachment slot (Green Lens)")
    eq(openUnits, 1, "Mail 2 now has 1 remaining attachment unit")

    takenLog = {}
    MH.openMailBtn:Click()
    local omGuard = 0
    while MH.IsActive() and omGuard < 10 do
        omGuard = omGuard + 1
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(#takenLog, 1, "Clicking Get All looted the remaining attachment on open mail")
    eq(takenLog[1].itemID, 10504, "Get All looted Green Lens from open mail")

    openMailFrame:Hide()
    inboxFrame.openMailID = nil

    -- MAIL_CLOSED clears confirmation and hides panels
    MH.OnEvent(nil, "MAIL_CLOSED")
    eq(MH.bar, nil, "MAIL_CLOSED keeps removed Mail Helper bar nil")
    eq(MH.itemPickerPanel:IsShown(), false, "MAIL_CLOSED hides Mail Items picker panel")
    eq(MH.presetsPanel:IsShown(), false, "MAIL_CLOSED hides presets panel")
    eq(MH.GetState().inboxQuickStripShown, false, "MAIL_CLOSED keeps inboxQuickStripShown false")
    if MH.openMailBtn then
        eq(MH.openMailBtn:IsShown(), false, "MAIL_CLOSED hides OpenMail Get all items button")
    end

    -- Restore all mocked globals cleanly
    _G.MailFrame = savedMailFrame
    _G.SendMailFrame = savedSendMailFrame
    _G.InboxFrame = savedInboxFrame
    _G.OpenMailFrame = savedOpenMailFrame
    _G.SendMailNameEditBox = savedNameBox
    _G.SendMailSubjectEditBox = savedSubjBox
    _G.SendMailMailButton = savedSendBtn
    _G.MailFrameTab1 = savedTab1
    _G.MailFrameTab2 = savedTab2
    _G.SendMailFrame_CanSend = savedCanSend
    _G.GetSendMailItem = savedGetSendItem
    _G.GetSendMailItemLink = savedGetSendLink
    _G.SendMail = savedSendMail
    _G.StaticPopupDialogs = savedPopups
    _G.StaticPopup_Show = savedPopupShow
    _G.StaticPopup_Hide = savedPopupHide
    _G.GetRealmName = savedGetRealm
    host.GetPlayerFullName = savedGetPlayer
    _G.MerchantMasterDB.mailPresets = savedMailPresets
    _G.GetInboxNumItems = savedGetInboxNum
    _G.GetInboxHeaderInfo = savedGetInboxHeader
    _G.GetInboxItem = savedGetInboxItem
    _G.GetInboxItemLink = savedGetInboxLink
    _G.TakeInboxItem = savedTakeInboxItem
    _G.GetInboxInvoiceInfo = savedGetInboxInvoice
    _G.C_Item = savedCItem
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttachMax
    _G.OpenMailReplyButton = savedOpenMailReplyBtn
    MH.bar = savedBar
    MH.presetsPanel = savedPresetsPanel
    MH.inboxQuickStrip = savedInboxStrip
    MH.itemPickerPanel = savedItemPicker
    MH.openMailBtn = savedOpenMailBtn
end

-- =========================================================================
-- 10. Mailbox Fixes: Settings Gear Icon, Refresh Timeout/Reset & Gold Row
-- =========================================================================
do
    local savedMailFrame = _G.MailFrame
    local savedSendMailFrame = _G.SendMailFrame
    local savedInboxFrame = _G.InboxFrame
    local savedOpenMailFrame = _G.OpenMailFrame
    local savedGetInboxNum = _G.GetInboxNumItems
    local savedGetInboxHeader = _G.GetInboxHeaderInfo
    local savedGetInboxItem = _G.GetInboxItem
    local savedGetInboxLink = _G.GetInboxItemLink
    local savedGetInboxInvoice = _G.GetInboxInvoiceInfo
    local savedTakeInboxMoney = _G.TakeInboxMoney
    local savedTakeInboxItem = _G.TakeInboxItem
    local savedCheckInbox = _G.CheckInbox
    local savedCItem = _G.C_Item
    local savedAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
    local savedContainer = _G.C_Container
    local savedNumBagSlots = _G.NUM_BAG_SLOTS
    local savedBar = MH.bar
    local savedPresetsPanel = MH.presetsPanel
    local savedInboxStrip = MH.inboxQuickStrip
    local savedItemPicker = MH.itemPickerPanel
    local savedOpenMailBtn = MH.openMailBtn

    clearTimers()
    advanceTimers(120) -- ensure RequestRefresh 60s cooldown is clear

    local mailFrame = makeFrame("Frame", "MailFrame", nil)
    local inboxFrame = makeFrame("Frame", "InboxFrame", mailFrame)
    local sendFrame = makeFrame("Frame", "SendMailFrame", mailFrame)
    local openMailFrame = makeFrame("Frame", "OpenMailFrame", mailFrame)
    inboxFrame:Show()
    sendFrame:Hide()
    openMailFrame:Hide()
    _G.MailFrame = mailFrame
    _G.InboxFrame = inboxFrame
    _G.SendMailFrame = sendFrame
    _G.OpenMailFrame = openMailFrame

    MH.bar = nil
    MH.presetsPanel = nil
    MH.inboxQuickStrip = nil
    MH.itemPickerPanel = nil
    MH.openMailBtn = nil

    local bagFree = 10
    _G.NUM_BAG_SLOTS = 4
    _G.C_Container = {
        GetContainerNumFreeSlots = function(bag)
            if bag == 0 then return bagFree, 0 end
            return 0, 0
        end,
    }
    _G.ATTACHMENTS_MAX_RECEIVE = 12
    _G.C_Item = {
        GetItemInfoInstant = function(spec)
            local id = tonumber(spec) or (type(spec) == "string" and tonumber(spec:match("item:(%d+)")))
            if id == 4304 or id == 8153 then return id, "Item", "Sub", "", 134400, 7, 0 end
            if id == 10504 then return id, "Item", "Sub", "", 134400, 4, 0 end
            if id == 13446 then return id, "Item", "Sub", "", 134400, 0, 0 end
            return nil
        end,
    }

    -- Item-only inbox still produces #groups == 4 unchanged
    local box = {
        [1] = {
            sender = "The Endboss", subject = "Mats", money = 0, cod = 0,
            atts = {
                [1] = { name = "Thick Leather", id = 4304, icon = 134254, count = 20, quality = 1 },
                [2] = { name = "Wildvine", id = 8153, icon = 134187, count = 10, quality = 1 },
            },
        },
        [2] = {
            sender = "Armorer", subject = "Gear", money = 0, cod = 0,
            atts = {
                [1] = { name = "Green Lens", id = 10504, icon = 133022, count = 1, quality = 3 },
            },
        },
        [3] = {
            sender = "Alchemist", subject = "Pots", money = 0, cod = 0,
            atts = {
                [1] = { name = "Major Healing Potion", id = 13446, icon = 134834, count = 5, quality = 1 },
            },
        },
    }
    _G.GetInboxNumItems = function() return #box, #box end
    _G.GetInboxHeaderInfo = function(i)
        local m = box[i]
        if not m then return end
        local cnt = 0
        for _ in pairs(m.atts or {}) do cnt = cnt + 1 end
        return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 30, cnt, false, false
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(i, att)
        local m = box[i]
        local a = m and m.atts and m.atts[att]
        if not a then return end
        return a.name, a.id, a.icon, a.count, a.quality or 1, true
    end
    _G.GetInboxItemLink = function(i, att)
        local m = box[i]
        local a = m and m.atts and m.atts[att]
        if not a then return end
        return "|Hitem:" .. tostring(a.id) .. "|h[" .. a.name .. "]|h"
    end

    local checkCalls = 0
    _G.CheckInbox = function() checkCalls = checkCalls + 1 end

    MH.OnEvent(nil, "MAIL_SHOW")

    -- 10.1. MH.presetsPanel.settingsBtn uses icon_gear (not "*" fallback)
    local gearBtn = MH.presetsPanel and MH.presetsPanel.settingsBtn
    check(gearBtn ~= nil, "presetsPanel.settingsBtn exists")
    eq(gearBtn._opts and gearBtn._opts.icon, host.Theme.ASSETS.icon_gear,
        "presetsPanel.settingsBtn icon option equals ns.Theme.ASSETS.icon_gear")
    check(gearBtn._mmIcon ~= nil and gearBtn._mmIcon:GetTexture() == host.Theme.ASSETS.icon_gear,
        "presetsPanel.settingsBtn._mmIcon texture equals ns.Theme.ASSETS.icon_gear")
    check((gearBtn.fs and gearBtn.fs:GetText() or "") ~= "*",
        "presetsPanel.settingsBtn does NOT fall back to '*' text")

    -- 10.2. RequestRefresh() clears "Refreshing inbox..." on MAIL_INBOX_UPDATE AND on 2.1s timer fallback
    local itemOnlyGroups = MH.ScanInboxItems()
    eq(#itemOnlyGroups, 4, "Item-only inbox keeps ScanInboxItems returning #groups == 4 unchanged")

    scanCalls = 0
    lastScanReason = nil
    scanReasons = {}
    local r1 = MH.RequestRefresh()
    eq(r1, true, "RequestRefresh succeeds")
    eq(MH.GetState().refreshPending, true, "RequestRefresh arms state.refreshPending")
    eq(MH.GetState().statusText, "Refreshing inbox...", "RequestRefresh sets 'Refreshing inbox...' status")
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(MH.GetState().refreshPending, false, "MAIL_INBOX_UPDATE clears state.refreshPending")
    check(MH.GetState().statusText ~= "Refreshing inbox...",
        "MAIL_INBOX_UPDATE clears 'Refreshing inbox...' status")
    check((MH.GetState().statusText or ""):find("4 items ready", 1, true) ~= nil,
        "MAIL_INBOX_UPDATE restores ready item summary")
    eq(scanCalls, 1, "finishPendingRefresh(false) calls app.QueueMailboxScan once")
    eq(lastScanReason, "sync", "finishPendingRefresh(false) passes 'sync' to app.QueueMailboxScan")
    eq(checkCalls, 1, "finishPendingRefresh(false) does not recurse back into CheckInbox")

    advanceTimers(65)
    scanCalls = 0
    lastScanReason = nil
    local r2 = MH.RequestRefresh()
    eq(r2, true, "Second RequestRefresh after 60s succeeds")
    eq(MH.GetState().refreshPending, true, "Second RequestRefresh arms state.refreshPending")
    eq(MH.GetState().statusText, "Refreshing inbox...", "Second RequestRefresh shows 'Refreshing inbox...'")
    -- Blizzard never fires MAIL_INBOX_UPDATE -> 2.1s watchdog clears it cleanly!
    advanceTimers(2.1)
    eq(MH.GetState().refreshPending, false, "2.1s fallback timer clears state.refreshPending when MAIL_INBOX_UPDATE never fires")
    check(MH.GetState().statusText ~= "Refreshing inbox...",
        "2.1s fallback timer clears 'Refreshing inbox...' (never stuck)")
    check((MH.GetState().statusText or ""):find("4 items ready", 1, true) ~= nil,
        "2.1s fallback timer restores ready summary")
    eq(scanCalls, 1, "finishPendingRefresh(true) calls app.QueueMailboxScan once")
    eq(lastScanReason, "sync", "finishPendingRefresh(true) passes 'sync' to app.QueueMailboxScan")
    eq(checkCalls, 2, "finishPendingRefresh(true) does not recurse back into CheckInbox")

    -- Empty inbox timeout also clears "Refreshing inbox..." to "Inbox up to date"
    local savedBoxBackup = box
    box = {}
    advanceTimers(65)
    scanCalls = 0
    lastScanReason = nil
    MH.RequestRefresh()
    eq(MH.GetState().statusText, "Refreshing inbox...", "Empty inbox RequestRefresh starts with 'Refreshing inbox...'")
    advanceTimers(2.1)
    eq(MH.GetState().refreshPending, false, "Empty inbox 2.1s timer clears refreshPending")
    eq(MH.GetState().statusText, "Inbox up to date", "Empty inbox 2.1s timer sets 'Inbox up to date'")
    eq(scanCalls, 1, "Empty inbox finishPendingRefresh(true) calls app.QueueMailboxScan('sync')")
    eq(lastScanReason, "sync", "Empty inbox finishPendingRefresh(true) passes 'sync' reason")
    eq(MH.itemPickerPanel.emptyFs:GetText(), "No items or gold in inbox",
        "Empty inbox label reads 'No items or gold in inbox'")
    box = savedBoxBackup

    -- MAIL_CLOSED clears refreshPending
    advanceTimers(65)
    scanCalls = 0
    lastScanReason = nil
    MH.RequestRefresh()
    eq(MH.GetState().refreshPending, true, "refreshPending armed before MAIL_CLOSED")
    MH.OnEvent(nil, "MAIL_CLOSED")
    eq(MH.GetState().refreshPending, false, "MAIL_CLOSED clears state.refreshPending")
    eq(scanCalls, 0, "MAIL_CLOSED clears refreshPending without calling QueueMailboxScan('sync')")

    -- 10.3. ScanInboxItems detects non-COD gold-only + hybrid mail, ignores COD gold, prepends Gold row
    box = {
        [1] = {
            sender = "Buyer", subject = "Gold Only", money = 123400, cod = 0, -- 12g 34s
            atts = {},
        },
        [2] = {
            sender = "Alt", subject = "Hybrid Mail", money = 50000, cod = 0, -- 5g 00s + Thick Leather
            atts = {
                [1] = { name = "Thick Leather", id = 4304, icon = 134254, count = 20, quality = 1 },
            },
        },
        [3] = {
            sender = "Scammer", subject = "COD Trap", money = 999900, cod = 50000,
            atts = {
                [1] = { name = "Wildvine", id = 8153, icon = 134187, count = 5, quality = 1 },
            },
        },
    }

    MH.OnEvent(nil, "MAIL_SHOW")
    MH.SetItemCategory("all")
    local mixedGroups, mixedCounts, mixedMeta = MH.ScanInboxItems()
    eq(#mixedGroups, 2, "Mixed inbox produces 2 groups (Gold + Thick Leather, ignoring COD mail)")
    eq(mixedGroups[1].isGold, true, "ScanInboxItems prepends Gold row at index 1 under All")
    eq(mixedGroups[1].name, "Gold", "Gold group name is 'Gold'")
    eq(mixedGroups[1].category, "other", "Gold group category is 'other'")
    eq(mixedGroups[1].totalCopper, 173400, "Gold group sums non-COD gold-only + hybrid mail (173400c, ignoring COD)")
    eq(mixedGroups[1].mailCount, 2, "Gold group mailCount is 2 (gold-only + hybrid)")
    eq(mixedCounts.all, 2, "catCounts.all includes Gold + Thick Leather")
    eq(mixedCounts.other, 1, "catCounts.other includes Gold")
    eq(mixedCounts.mats, 1, "catCounts.mats includes Thick Leather")
    eq(mixedMeta.totalGoldCopper, 173400, "meta.totalGoldCopper is 173400")
    eq(mixedMeta.codSkipped, 1, "meta.codSkipped counts 1 COD mail")

    -- Verify Gold row UI styling + mixed Ready status summary
    MH.RefreshItemPickerUI()
    local goldRow = MH.itemPickerPanel.rows[1]
    check(goldRow ~= nil and goldRow._group and goldRow._group.isGold, "Row 1 in picker is Gold row")
    eq(goldRow.iconTex:GetTexture(), 133784, "Gold row icon texture is 133784")
    eq(goldRow.nameFs:GetText(), "Gold", "Gold row name text is 'Gold'")
    check(goldRow.nameFs._color and goldRow.nameFs._color[1] == 1.0 and goldRow.nameFs._color[2] == 0.82,
        "Gold row name colored gold")
    eq(goldRow.qtyFs:GetText(), "17g 34s (2m)", "Gold row qtyFs formats copper + mail count '(2m)'")
    check(goldRow.qtyFs._color and goldRow.qtyFs._color[1] == 1.0 and goldRow.qtyFs._color[2] == 0.82,
        "Gold row qtyFs colored gold")
    check((MH.GetState().statusText or ""):find("1 item + 17g 34s ready", 1, true) ~= nil,
        "Ready status shows mixed '1 item + 17g 34s ready'")

    -- Gold appears under Other category filter too
    MH.SetItemCategory("other")
    local otherRow = MH.itemPickerPanel.rows[1]
    check(otherRow ~= nil and otherRow._group and otherRow._group.isGold,
        "Gold row appears at index 1 under 'Other' category")
    eq(MH.itemPickerPanel.rows[2]:IsShown(), false, "Only Gold row shown under 'Other' category")
    MH.SetItemCategory("all")

    -- 10.4. Clicking Gold row calls TakeInboxMoney ONCE & leaves attached items untouched;
    --       Clicking Gold Get All collects all non-COD gold even when freeBagSlots = 0, leaving items & COD untouched
    local moneyTakeLog, itemTakeLog = {}, {}
    _G.TakeInboxMoney = function(mailID)
        local m = box[mailID]
        moneyTakeLog[#moneyTakeLog + 1] = { mailID = mailID, money = m and m.money or 0 }
        if m then
            m.money = 0
            local hasAtt = false
            for _ in pairs(m.atts or {}) do hasAtt = true break end
            if not hasAtt then
                table.remove(box, mailID)
            end
        end
    end
    _G.TakeInboxItem = function(mailID, attIndex)
        itemTakeLog[#itemTakeLog + 1] = { mailID = mailID, attIndex = attIndex }
    end

    bagFree = 0
    goldRow = MH.itemPickerPanel.rows[1]
    check(goldRow._group and goldRow._group.isGold, "Gold row armed for single-click test")
    goldRow:Click()
    eq(#moneyTakeLog, 1, "Clicking Gold row calls TakeInboxMoney ONCE before MAIL_INBOX_UPDATE")
    eq(#itemTakeLog, 0, "Clicking Gold row NEVER calls TakeInboxItem")
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(MH.IsActive(), false, "Clicking Gold row stops after taking gold from 1 mail")
    eq(#moneyTakeLog, 1, "Clicking Gold row took gold from only 1 mail")
    eq(#itemTakeLog, 0, "Clicking Gold row left all item attachments untouched")

    -- Remaining non-COD mail still has its 50,000c (or 123,400c depending on reverse order) + items intact;
    -- test Gold-only ready status and Gold Get All with 2 remaining non-COD gold mails & freeBagSlots = 0!
    box = {
        [1] = {
            sender = "Buyer1", subject = "Gold 1", money = 25000, cod = 0, atts = {},
        },
        [2] = {
            sender = "Alt", subject = "Hybrid Mail", money = 50000, cod = 0,
            atts = {
                [1] = { name = "Thick Leather", id = 4304, icon = 134254, count = 20, quality = 1 },
            },
        },
        [3] = {
            sender = "Scammer", subject = "COD Trap", money = 999900, cod = 50000,
            atts = {
                [1] = { name = "Wildvine", id = 8153, icon = 134187, count = 5, quality = 1 },
            },
        },
    }
    MH.OnEvent(nil, "MAIL_SHOW")
    MH.RefreshItemPickerUI()

    moneyTakeLog, itemTakeLog = {}, {}
    bagFree = 0
    goldRow = MH.itemPickerPanel.rows[1]
    goldRow.getAllBtn:Click()
    local gGuard = 0
    while MH.IsActive() and gGuard < 20 do
        gGuard = gGuard + 1
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(MH.IsActive(), false, "Gold Get All finishes cleanly with freeBagSlots = 0")
    eq(#moneyTakeLog, 2, "Gold Get All collected gold from both non-COD mails (gold-only + hybrid) with freeBagSlots = 0")
    eq(#itemTakeLog, 0, "Gold Get All NEVER called TakeInboxItem")
    eq(MH.GetState().lootedCopper, 75000, "Gold Get All looted exact 75,000c (2g 50s + 5g)")
    -- Both Thick Leather on hybrid mail and COD trap mail remain completely untouched!
    eq(#box, 2, "Gold-only mail removed; hybrid mail and COD mail remain in inbox")
    check(box[1].sender == "Alt" and box[1].money == 0 and box[1].atts[1].count == 20,
        "Hybrid mail had its gold collected and its 20x Thick Leather left untouched")
    check(box[2].sender == "Scammer" and box[2].money == 999900 and box[2].cod == 50000,
        "COD mail gold and items left completely untouched")

    -- Gold-only ready status check (when inbox has only non-COD gold, no items)
    box = {
        [1] = { sender = "Buyer1", subject = "Gold A", money = 30000, cod = 0, atts = {} },
        [2] = { sender = "Buyer2", subject = "Gold B", money = 20000, cod = 0, atts = {} },
    }
    MH.OnEvent(nil, "MAIL_SHOW")
    MH.RefreshItemPickerUI()
    eq(MH.GetState().statusText, "5g 00s in 2 mails ready",
        "Gold-only inbox shows '5g 00s in 2 mails ready'")

    -- Clicking Gold Get All a second time while already active stops via MH.Stop("user_stop")
    goldRow = MH.itemPickerPanel.rows[1]
    goldRow.getAllBtn:Click()
    eq(MH.IsActive(), true, "Gold Get All starts active fetch")
    eq(goldRow.getAllBtn:GetText(), "Stop", "Active Gold Get All button relabels to Stop")
    goldRow.getAllBtn:Click()
    eq(MH.IsActive(), false, "Clicking Gold Stop button cancels active gold_only fetch")

    MH.OnEvent(nil, "MAIL_CLOSED")

    _G.MailFrame = savedMailFrame
    _G.SendMailFrame = savedSendMailFrame
    _G.InboxFrame = savedInboxFrame
    _G.OpenMailFrame = savedOpenMailFrame
    _G.GetInboxNumItems = savedGetInboxNum
    _G.GetInboxHeaderInfo = savedGetInboxHeader
    _G.GetInboxItem = savedGetInboxItem
    _G.GetInboxItemLink = savedGetInboxLink
    _G.GetInboxInvoiceInfo = savedGetInboxInvoice
    _G.TakeInboxMoney = savedTakeInboxMoney
    _G.TakeInboxItem = savedTakeInboxItem
    _G.CheckInbox = savedCheckInbox
    _G.C_Item = savedCItem
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttachMax
    _G.C_Container = savedContainer
    _G.NUM_BAG_SLOTS = savedNumBagSlots
    MH.bar = savedBar
    MH.presetsPanel = savedPresetsPanel
    MH.inboxQuickStrip = savedInboxStrip
    MH.itemPickerPanel = savedItemPicker
    MH.openMailBtn = savedOpenMailBtn
end

-- Section 11: Mail GetAll per-line efficiency & zero-slow-start regression tests
do
    local savedMailFrame = _G.MailFrame
    local savedInboxFrame = _G.InboxFrame
    local savedSendFrame = _G.SendMailFrame
    local savedOpenFrame = _G.OpenMailFrame
    local savedGetNum = _G.GetInboxNumItems
    local savedGetHdr = _G.GetInboxHeaderInfo
    local savedGetInv = _G.GetInboxInvoiceInfo
    local savedGetItem = _G.GetInboxItem
    local savedGetLink = _G.GetInboxItemLink
    local savedGetText = _G.GetInboxText
    local savedTakeItem = _G.TakeInboxItem
    local savedTakeMoney = _G.TakeInboxMoney
    local savedCont = _G.C_Container
    local savedCItem = _G.C_Item
    local savedAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
    local savedPickerFn = MH.RefreshItemPickerUI
    local savedPresetsFn = MH.RefreshPresetsUI

    local function runGetAllPerfCase(buildInbox, mode)
        local inbox = buildInbox()
        local counters = { hdr = 0, inv = 0, item = 0, link = 0, text = 0, picker = 0, presets = 0, looted = 0 }
        MH.RefreshItemPickerUI = function(...)
            counters.picker = counters.picker + 1
            return savedPickerFn(...)
        end
        MH.RefreshPresetsUI = function(...)
            counters.presets = counters.presets + 1
            return savedPresetsFn(...)
        end
        _G.MailFrame = { IsShown = function() return true end }
        _G.InboxFrame = { IsShown = function() return true end }
        _G.SendMailFrame = { IsShown = function() return false end }
        _G.OpenMailFrame = { IsShown = function() return false end }
        _G.ATTACHMENTS_MAX_RECEIVE = 12
        _G.C_Item = {
            GetItemInfoInstant = function(x)
                local id = (type(x) == "number" and x) or (type(x) == "string" and tonumber(x:match("item:(%d+)"))) or 13463
                return id, "Trade Goods", "Herb", "", 134400, 7, 9
            end,
        }
        _G.C_Container = { GetContainerNumFreeSlots = function() return 24, 0 end }
        _G.GetInboxNumItems = function() return #inbox, #inbox end
        _G.GetInboxHeaderInfo = function(i)
            counters.hdr = counters.hdr + 1
            local m = inbox[i]
            if not m then return end
            local c = 0
            for _ in pairs(m.atts or {}) do c = c + 1 end
            return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, c, false, false
        end
        _G.GetInboxInvoiceInfo = function(i)
            counters.inv = counters.inv + 1
            local m = inbox[i]
            return m and m.invoiceType or nil
        end
        _G.GetInboxItem = function(i, s)
            counters.item = counters.item + 1
            local m = inbox[i]
            local a = m and m.atts and m.atts[s]
            if not a then return end
            return a.name, a.itemID, 134400, a.count, 1, true
        end
        _G.GetInboxItemLink = function(i, s)
            counters.link = counters.link + 1
            local m = inbox[i]
            local a = m and m.atts and m.atts[s]
            if not a then return end
            return "|cffffffff|Hitem:" .. tostring(a.itemID) .. "::::::::60:::::|h[" .. a.name .. "]|h|r"
        end
        _G.GetInboxText = function()
            counters.text = counters.text + 1
            return "Body text"
        end
        _G.TakeInboxItem = function(mailIdx, attIdx)
            local m = inbox[mailIdx]
            if m and m.atts and m.atts[attIdx] then
                counters.looted = counters.looted + 1
                m.atts[attIdx] = nil
                local hasLeft = false
                for _ in pairs(m.atts) do hasLeft = true break end
                if not hasLeft and (m.money or 0) <= 0 then table.remove(inbox, mailIdx) end
            end
        end
        _G.TakeInboxMoney = function(mailIdx)
            local m = inbox[mailIdx]
            if m and (m.money or 0) > 0 then
                counters.looted = counters.looted + 1
                m.money = 0
                local hasLeft = false
                for _ in pairs(m.atts) do hasLeft = true break end
                if not hasLeft then table.remove(inbox, mailIdx) end
            end
        end

        clearTimers()
        MH.OnEvent(nil, "MAIL_SHOW")
        for k in pairs(counters) do counters[k] = 0 end
        if mode == "gold" then
            MH.StartGoldFetch()
        else
            MH.StartItemFetch(13463, "Dreamfoil", { totalUnits = 400 })
        end
        local guard = 0
        while MH.IsActive() and guard < 120 do
            guard = guard + 1
            MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
            MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
        end
        counters.rem = #inbox
        clearTimers()
        MH.OnEvent(nil, "MAIL_CLOSED")
        MH.RefreshItemPickerUI = savedPickerFn
        MH.RefreshPresetsUI = savedPresetsFn
        return counters
    end

    local c1 = runGetAllPerfCase(function()
        local t = {}
        for i = 1, 50 do
            t[i] = {
                sender = "Auction House",
                subject = "Auction expired: Dreamfoil (20)",
                money = 0, cod = 0,
                atts = { [1] = { name = "Dreamfoil", itemID = 13463, count = 20 } },
            }
        end
        return t
    end, "item")
    eq(c1.looted, 50, "GetAll perf 50_expired_Dreamfoil looted all 50")
    eq(c1.text, 0, "GetAll perf 50_expired_Dreamfoil makes 0 GetInboxText calls")
    check(c1.picker <= 2, "GetAll perf 50_expired_Dreamfoil refreshes picker <= 2 times, got " .. tostring(c1.picker))
    check(c1.presets <= 1, "GetAll perf 50_expired_Dreamfoil refreshes presets <= 1 time during batch, got " .. tostring(c1.presets))

    local c2 = runGetAllPerfCase(function()
        local t = {}
        for i = 1, 20 do
            t[i] = {
                sender = "Auction House",
                subject = "Auction expired: Dreamfoil (20)",
                money = 0, cod = 0,
                atts = { [1] = { name = "Dreamfoil", itemID = 13463, count = 20 } },
            }
        end
        for i = 21, 50 do
            t[i] = {
                sender = "Auction House",
                subject = "Auction successful: Copper Bar (20)",
                invoiceType = "seller", money = 4750, cod = 0, atts = {},
            }
        end
        return t
    end, "item")
    eq(c2.looted, 20, "GetAll perf 20_Dreamfoil_behind_30_other looted all 20 Dreamfoil")
    eq(c2.rem, 30, "GetAll perf 20_Dreamfoil_behind_30_other left 30 other mails untouched")
    eq(c2.text, 0, "GetAll perf 20_Dreamfoil_behind_30_other makes 0 GetInboxText calls")
    check(c2.hdr < 200, "GetAll perf 20_Dreamfoil_behind_30_other scanCursor keeps headers < 200, got " .. tostring(c2.hdr))
    check(c2.item <= 260, "GetAll perf 20_Dreamfoil_behind_30_other scanCursor keeps item reads <= 260, got " .. tostring(c2.item))
    check(c2.picker <= 2, "GetAll perf 20_Dreamfoil_behind_30_other refreshes picker <= 2 times, got " .. tostring(c2.picker))

    local c3 = runGetAllPerfCase(function()
        local t = {}
        for i = 1, 50 do
            t[i] = {
                sender = "Auction House",
                subject = "Auction successful: Copper Bar (20)",
                invoiceType = "seller", money = 4750, cod = 0, atts = {},
            }
        end
        return t
    end, "gold")
    eq(c3.looted, 50, "GetAll perf 50_gold_only_mails looted all 50 gold mails")
    eq(c3.item, 0, "GetAll perf 50_gold_only_mails makes 0 GetInboxItem calls")
    eq(c3.text, 0, "GetAll perf 50_gold_only_mails makes 0 GetInboxText calls")
    check(c3.picker <= 2, "GetAll perf 50_gold_only_mails refreshes picker <= 2 times, got " .. tostring(c3.picker))

    _G.MailFrame = savedMailFrame
    _G.InboxFrame = savedInboxFrame
    _G.SendMailFrame = savedSendFrame
    _G.OpenMailFrame = savedOpenFrame
    _G.GetInboxNumItems = savedGetNum
    _G.GetInboxHeaderInfo = savedGetHdr
    _G.GetInboxInvoiceInfo = savedGetInv
    _G.GetInboxItem = savedGetItem
    _G.GetInboxItemLink = savedGetLink
    _G.GetInboxText = savedGetText
    _G.TakeInboxItem = savedTakeItem
    _G.TakeInboxMoney = savedTakeMoney
    _G.C_Container = savedCont
    _G.C_Item = savedCItem
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttachMax
end

-- Section 12: Track D partial multi-item mail (slot 1 nil, slots 2-3 Heart of the Wild x20, stale Thick Leather subject)
do
    local savedMailFrame = _G.MailFrame
    local savedInboxFrame = _G.InboxFrame
    local savedSendFrame = _G.SendMailFrame
    local savedOpenFrame = _G.OpenMailFrame
    local savedGetNum = _G.GetInboxNumItems
    local savedGetHdr = _G.GetInboxHeaderInfo
    local savedGetInv = _G.GetInboxInvoiceInfo
    local savedGetItem = _G.GetInboxItem
    local savedGetLink = _G.GetInboxItemLink
    local savedGetText = _G.GetInboxText
    local savedTakeItem = _G.TakeInboxItem
    local savedAutoLoot = _G.AutoLootMailItem
    local savedCont = _G.C_Container
    local savedCItem = _G.C_Item
    local savedAttachMax = _G.ATTACHMENTS_MAX_RECEIVE

    _G.MailFrame = { IsShown = function() return true end }
    _G.InboxFrame = { IsShown = function() return true end }
    _G.SendMailFrame = { IsShown = function() return false end }
    _G.OpenMailFrame = { IsShown = function() return false end }
    _G.ATTACHMENTS_MAX_RECEIVE = 12
    _G.C_Container = { GetContainerNumFreeSlots = function() return 24, 0 end }
    _G.C_Item = {
        GetItemInfoInstant = function(spec)
            local id = tonumber(spec) or (type(spec) == "string" and tonumber(spec:match("item:(%d+)")))
            if id == 8140 or spec == "Heart of the Wild" then return 8140, "Trade Goods", "Other", "", 134334, 7, 0 end
            if id == 4304 or spec == "Thick Leather" then return 4304, "Trade Goods", "Leather", "", 134254, 7, 0 end
            return nil
        end,
    }
    _G.GetInboxText = function() return "Auction expired" end

    local modes = {
        { label = "5-return", sig5 = true, useLink = true, tex = 134334 },
        { label = "5-return-nolink", sig5 = true, useLink = false, tex = "Interface\\Icons\\INV_Misc_Organ_03" },
        { label = "6-return", sig5 = false, useLink = true, tex = 134334 },
        { label = "6-return-nolink", sig5 = false, useLink = false, tex = 134334 },
    }
    local hasCases = { 2, 1, 3, true }

    for _, mode in ipairs(modes) do
        for _, hasVal in ipairs(hasCases) do
            local inbox = {
                [1] = {
                    sender = "Auction House",
                    subject = "Thick Leather (20)",
                    money = 0,
                    cod = 0,
                    hasItem = hasVal,
                    atts = {
                        [1] = nil,
                        [2] = { name = "Heart of the Wild", id = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
                        [3] = { name = "Heart of the Wild", id = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
                    },
                },
            }
            _G.GetInboxNumItems = function() return #inbox, #inbox end
            _G.GetInboxHeaderInfo = function(i)
                local m = inbox[i]
                if not m then return end
                return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, m.hasItem, false, false
            end
            _G.GetInboxInvoiceInfo = function() return nil end
            _G.GetInboxItem = function(i, slot)
                local m = inbox[i]
                local a = m and m.atts and m.atts[slot]
                if not a then return nil end
                if mode.sig5 then return a.name, a.tex, a.count, a.quality, a.canUse end
                return a.name, a.id, a.tex, a.count, a.quality, a.canUse
            end
            _G.GetInboxItemLink = function(i, slot)
                if not mode.useLink then return nil end
                local m = inbox[i]
                local a = m and m.atts and m.atts[slot]
                return a and ("|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
            end

            local groups, catCounts, meta = MH.ScanInboxItems()
            eq(#groups, 1, "TrackD ScanInboxItems returns 1 item group (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(groups[1].itemID, 8140, "TrackD ScanInboxItems group is Heart of the Wild (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(groups[1].totalQty, 40, "TrackD ScanInboxItems Heart of the Wild totalQty=40 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(groups[1].stackCount, 2, "TrackD ScanInboxItems Heart stackCount=2 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(groups[1].mailCount, 1, "TrackD ScanInboxItems Heart mailCount=1 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(catCounts.mats, 1, "TrackD ScanInboxItems mats count=1 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
            eq(meta.totalUnits, 40, "TrackD ScanInboxItems meta totalUnits=40 (" .. mode.label .. ", hasItem=" .. tostring(hasVal) .. ")")
        end

        -- Verify StartItemFetch loots both remaining slots (2 and 3) even when stale hasItem=1 never changes mid-loot
        local fetchInbox = {
            [1] = {
                sender = "Auction House",
                subject = "Thick Leather (20)",
                money = 0,
                cod = 0,
                hasItem = 1,
                atts = {
                    [1] = nil,
                    [2] = { name = "Heart of the Wild", id = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
                    [3] = { name = "Heart of the Wild", id = 8140, tex = mode.tex, count = 20, quality = 2, canUse = true },
                },
            },
        }
        local looted = {}
        _G.GetInboxNumItems = function() return #fetchInbox, #fetchInbox end
        _G.GetInboxHeaderInfo = function(i)
            local m = fetchInbox[i]
            if not m then return end
            return nil, nil, m.sender, m.subject, 0, 0, 29, m.hasItem, false, false
        end
        _G.GetInboxInvoiceInfo = function() return nil end
        _G.GetInboxItem = function(i, slot)
            local m = fetchInbox[i]
            local a = m and m.atts and m.atts[slot]
            if not a then return nil end
            if mode.sig5 then return a.name, a.tex, a.count, a.quality, a.canUse end
            return a.name, a.id, a.tex, a.count, a.quality, a.canUse
        end
        _G.GetInboxItemLink = function(i, slot)
            if not mode.useLink then return nil end
            local m = fetchInbox[i]
            local a = m and m.atts and m.atts[slot]
            return a and ("|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
        end
        _G.TakeInboxItem = function(mailIdx, attIdx)
            local m = fetchInbox[mailIdx]
            local a = m and m.atts and m.atts[attIdx]
            if a then
                looted[#looted + 1] = { slot = attIdx, id = a.id, count = a.count }
                m.atts[attIdx] = nil
                local hasLeft = false
                for _ in pairs(m.atts) do hasLeft = true break end
                if not hasLeft then table.remove(fetchInbox, mailIdx) end
            end
        end
        _G.AutoLootMailItem = function(mailIdx)
            local m = fetchInbox[mailIdx]
            if not m or not m.atts then return end
            for slot = 16, 1, -1 do
                local a = m.atts[slot]
                if a then
                    looted[#looted + 1] = { slot = slot, id = a.id, count = a.count }
                    m.atts[slot] = nil
                end
            end
            table.remove(fetchInbox, mailIdx)
        end
        clearTimers()
        MH.OnEvent(nil, "MAIL_SHOW")
        MH.StartItemFetch(8140, "Heart of the Wild", { totalUnits = 40 })
        local guard = 0
        while MH.IsActive() and guard < 20 do
            guard = guard + 1
            MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
            MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
        end
        clearTimers()
        MH.OnEvent(nil, "MAIL_CLOSED")
        eq(#looted, 2, "TrackD StartItemFetch looted both slots 2 & 3 (" .. mode.label .. ")")
        eq(MH.GetState().fetchedUnits, 40, "TrackD StartItemFetch fetched 40x Heart of the Wild (" .. mode.label .. ")")
        eq(#fetchInbox, 0, "TrackD StartItemFetch emptied partial multi-item mail (" .. mode.label .. ")")
    end

    -- Wave 3: Classic 5-return a2 == linkID collision (textureFileID == 8140, count = 20, quality = 2, canUse = true)
    do
        local colBox = {
            [1] = {
                sender = "Auction House", subject = "Thick Leather (20)", money = 0, cod = 0, hasItem = 2,
                atts = {
                    [2] = { name = "Heart of the Wild", id = 8140, tex = 8140, count = 20, quality = 2, canUse = true },
                    [3] = { name = "Heart of the Wild", id = 8140, tex = 8140, count = 20, quality = 2, canUse = true },
                },
            },
        }
        _G.GetInboxNumItems = function() return #colBox, #colBox end
        _G.GetInboxHeaderInfo = function(i)
            local m = colBox[i]; if not m then return end
            return nil, nil, m.sender, m.subject, 0, 0, 29, m.hasItem, false, false
        end
        _G.GetInboxInvoiceInfo = function() return nil end
        _G.GetInboxItem = function(i, slot)
            local m = colBox[i]; local a = m and m.atts and m.atts[slot]
            if not a then return nil end
            return a.name, a.tex, a.count, a.quality, a.canUse
        end
        _G.GetInboxItemLink = function(i, slot)
            local m = colBox[i]; local a = m and m.atts and m.atts[slot]
            return a and ("|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
        end
        local gCol = MH.ScanInboxItems()
        eq(#gCol, 1, "Wave3 MailHelper 5-return a2==linkID collision returns 1 group")
        eq(gCol[1].totalQty, 40, "Wave3 MailHelper 5-return a2==linkID collision reads count=20 (40 total), not quality=2")

        -- Wave 3: item:0 / a2 == 0 guard never sets itemID=0
        colBox[1].hasItem = 1
        colBox[1].atts = {
            [1] = { name = "Mystery", id = 0, tex = 134400, count = 5, quality = 1, canUse = true },
        }
        _G.GetInboxItem = function(i, slot)
            local m = colBox[i]; local a = m and m.atts and m.atts[slot]
            if not a then return nil end
            return a.name, 0, a.tex, a.count, a.quality, a.canUse
        end
        local gZero = MH.ScanInboxItems()
        eq(#gZero, 1, "Wave3 MailHelper item:0/a2=0 keeps group by name fallback")
        check(gZero[1].itemID == nil and gZero[1].key == "name:mystery",
            "Wave3 MailHelper item:0/a2=0 normalizes itemID=nil instead of 0")

        -- Wave 3: reconcileLastAttTake distinct itemID (8140 vs 9999) with identical display name & count
        local shiftBox = {
            [1] = {
                sender = "Bankalt", subject = "Mixed Hearts", money = 0, cod = 0, hasItem = 2,
                atts = {
                    [1] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true },
                    [2] = { name = "Heart of the Wild", id = 9999, tex = 134334, count = 20, quality = 2, canUse = true },
                },
            },
        }
        local shiftLooted = {}
        _G.GetInboxNumItems = function() return #shiftBox, #shiftBox end
        _G.GetInboxHeaderInfo = function(i)
            local m = shiftBox[i]; if not m then return end
            return nil, nil, m.sender, m.subject, 0, 0, 29, m.hasItem, false, false
        end
        _G.GetInboxItem = function(i, slot)
            local m = shiftBox[i]; local a = m and m.atts and m.atts[slot]
            if not a then return nil end
            return a.name, a.id, a.tex, a.count, a.quality, a.canUse
        end
        _G.GetInboxItemLink = function(i, slot)
            local m = shiftBox[i]; local a = m and m.atts and m.atts[slot]
            return a and ("|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r") or nil
        end
        _G.TakeInboxItem = function(mailIdx, attIdx)
            local m = shiftBox[mailIdx]
            local a = m and m.atts and m.atts[attIdx]
            if a then
                shiftLooted[#shiftLooted + 1] = { slot = attIdx, id = a.id, count = a.count }
                -- Shift slot 2 (itemID 9999, same name & count) into slot 1 immediately!
                table.remove(m.atts, attIdx)
                m.hasItem = #m.atts
            end
        end
        clearTimers()
        MH.OnEvent(nil, "MAIL_SHOW")
        MH.StartItemFetch(8140, "Heart of the Wild", { totalUnits = 20 })
        local guard = 0
        while MH.IsActive() and guard < 10 do
            guard = guard + 1
            MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
            MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
        end
        clearTimers()
        MH.OnEvent(nil, "MAIL_CLOSED")
        eq(#shiftLooted, 1, "Wave3 reconcileLastAttTake took only slot 1 (itemID=8140), not shifted 9999")
        eq(shiftLooted[1].id, 8140, "Wave3 reconcileLastAttTake looted itemID=8140")
        eq(MH.GetState().fetchedUnits, 20, "Wave3 reconcileLastAttTake credited 20x despite shifted slot having identical name & count")
        eq(shiftBox[1].atts[1].id, 9999, "Wave3 reconcileLastAttTake left distinct itemID=9999 untouched")
    end

    _G.MailFrame = savedMailFrame
    _G.InboxFrame = savedInboxFrame
    _G.SendMailFrame = savedSendFrame
    _G.OpenMailFrame = savedOpenFrame
    _G.GetInboxNumItems = savedGetNum
    _G.GetInboxHeaderInfo = savedGetHdr
    _G.GetInboxInvoiceInfo = savedGetInv
    _G.GetInboxItem = savedGetItem
    _G.GetInboxItemLink = savedGetLink
    _G.GetInboxText = savedGetText
    _G.TakeInboxItem = savedTakeItem
    _G.AutoLootMailItem = savedAutoLoot
    _G.C_Container = savedCont
    _G.C_Item = savedCItem
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttachMax
end

-- Section 13: WoW Forever 1.60.1 16-slot "Retrieving data" (Mail #18) & Orin Vale sparse multi-mail
do
    local savedMailFrame = _G.MailFrame
    local savedInboxFrame = _G.InboxFrame
    local savedSendFrame = _G.SendMailFrame
    local savedOpenFrame = _G.OpenMailFrame
    local savedGetNum = _G.GetInboxNumItems
    local savedGetHdr = _G.GetInboxHeaderInfo
    local savedGetInv = _G.GetInboxInvoiceInfo
    local savedGetItem = _G.GetInboxItem
    local savedGetLink = _G.GetInboxItemLink
    local savedGetText = _G.GetInboxText
    local savedTakeItem = _G.TakeInboxItem
    local savedAutoLoot13 = _G.AutoLootMailItem
    local savedAutoLoot = _G.AutoLootMailItem
    local savedCont = _G.C_Container
    local savedCItem = _G.C_Item
    local savedAttachMax = _G.ATTACHMENTS_MAX_RECEIVE
    local savedRetrieving = _G.RETRIEVING_DATA

    _G.MailFrame = { IsShown = function() return true end }
    _G.InboxFrame = { IsShown = function() return true end }
    _G.SendMailFrame = { IsShown = function() return false end }
    _G.OpenMailFrame = { IsShown = function() return false end }
    _G.RETRIEVING_DATA = "Retrieving data"
    _G.C_Container = { GetContainerNumFreeSlots = function() return 32, 0 end }
    _G.C_Item = {
        GetItemInfoInstant = function(spec)
            local id = tonumber(spec) or (type(spec) == "string" and tonumber(spec:match("item:(%d+)")))
            if id == 8153 or spec == "Wildvine" then return 8153, "Trade Goods", "Herb", "", 134187, 7, 0 end
            if id == 8140 or spec == "Heart of the Wild" then return 8140, "Trade Goods", "Other", "", 134334, 7, 0 end
            if id == 4304 or spec == "Thick Leather" then return 4304, "Trade Goods", "Leather", "", 134254, 7, 0 end
            return nil
        end,
    }
    _G.GetInboxText = function() return "Auction expired" end

    -- 13.1: Mail #18 16-slot "Retrieving data" (default 16 via nil + explicit 16, 7-return GetInboxItem)
    local function makeWildvineSlots(fromSlot, toSlot)
        local t = {}
        for s = fromSlot, toSlot do
            t[s] = { name = "Wildvine", id = 8153, tex = 134187, count = 20, quality = 1, canUse = true, isBound = false }
        end
        return t
    end
    for _, maxSetting in ipairs({ false, 16 }) do
        _G.ATTACHMENTS_MAX_RECEIVE = maxSetting and maxSetting or nil
        local slots16 = makeWildvineSlots(1, 16)
        local slots16Cod = makeWildvineSlots(1, 16)
        local slots12Only = makeWildvineSlots(1, 12)
        local slotsBad16 = makeWildvineSlots(1, 15)
        slotsBad16[16] = { name = "Retrieving data", id = nil, tex = 134400, count = 1, quality = 1, canUse = true, isBound = false }

        local box18 = {
            [1] = { sender = "Auction House", subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, atts = slots16 },
            [2] = { sender = "Auction House", subject = "Retrieving data", money = 50000, cod = 0, hasItem = 0, atts = {} },
            [3] = { sender = "Scammer", subject = "Retrieving data", money = 0, cod = 5000, hasItem = 16, atts = slots16Cod },
            [4] = { sender = "Auction House", subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, atts = slots12Only },
            [5] = { sender = "Auction House", subject = "Retrieving data", money = 0, cod = 0, hasItem = 16, atts = slotsBad16 },
        }
        _G.GetInboxNumItems = function() return #box18, #box18 end
        _G.GetInboxHeaderInfo = function(i)
            local m = box18[i]
            if not m then return end
            return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, m.hasItem, false, false
        end
        _G.GetInboxInvoiceInfo = function() return nil end
        _G.GetInboxItem = function(i, slot)
            local m = box18[i]
            local a = m and m.atts and m.atts[slot]
            if not a then return nil end
            return a.name, a.id, a.tex, a.count, a.quality, a.canUse, a.isBound
        end
        _G.GetInboxItemLink = function(i, slot)
            local m = box18[i]
            local a = m and m.atts and m.atts[slot]
            if not a or not a.id then return nil end
            return "|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r"
        end
        local looted18 = {}
        _G.TakeInboxItem = function(mailIdx, attIdx)
            local m = box18[mailIdx]
            local a = m and m.atts and m.atts[attIdx]
            if a then
                looted18[#looted18 + 1] = { mailIdx = mailIdx, slot = attIdx, id = a.id, count = a.count }
                m.atts[attIdx] = nil
                if type(m.hasItem) == "number" then
                    m.hasItem = math.max(0, m.hasItem - 1)
                end
                local hasLeft = false
                for _ in pairs(m.atts) do hasLeft = true break end
                if not hasLeft then table.remove(box18, mailIdx) end
            end
        end

        local lbl = maxSetting and "max16" or "default16"
        local k1, info1 = MH.ClassifySlot(1)
        eq(k1, "items", "13.1 Mail #18 ClassifySlot returns 'items' (" .. lbl .. ")")
        eq(info1 and info1.subjectPending, true, "13.1 Mail #18 ClassifySlot sets subjectPending=true (" .. lbl .. ")")
        eq(MH.ClassifySlot(2), "skip_unloaded", "13.1 Cash-only Retrieving data fails closed as skip_unloaded (" .. lbl .. ")")
        eq(MH.ClassifySlot(3), "skip_unloaded", "13.1 COD Retrieving data fails closed as skip_unloaded (" .. lbl .. ")")
        eq(MH.ClassifySlot(4), "skip_unloaded", "13.1 Incomplete 12/16 Retrieving data fails closed as skip_unloaded (" .. lbl .. ")")
        eq(MH.ClassifySlot(5), "skip_unloaded", "13.1 Slot-16 name=Retrieving data fails closed as skip_unloaded (" .. lbl .. ")")

        local g18 = MH.ScanInboxItems()
        eq(#g18, 1, "13.1 ScanInboxItems returns 1 group from valid Mail #18 only (" .. lbl .. ")")
        eq(g18[1].itemID, 8153, "13.1 ScanInboxItems identifies Wildvine (" .. lbl .. ")")
        eq(g18[1].totalQty, 320, "13.1 ScanInboxItems totals all 16 slots = 320 (" .. lbl .. ")")
        eq(g18[1].stackCount, 16, "13.1 ScanInboxItems stackCount = 16 (" .. lbl .. ")")

        clearTimers()
        MH.OnEvent(nil, "MAIL_SHOW")
        MH.StartItemFetch(8153, "Wildvine", { totalUnits = 320 })
        local guard = 0
        while MH.IsActive() and guard < 40 do
            guard = guard + 1
            MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
            MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
        end
        clearTimers()
        MH.OnEvent(nil, "MAIL_CLOSED")
        eq(#looted18, 16, "13.1 StartItemFetch loots all 16 slots of Mail #18 (" .. lbl .. ")")
        eq(MH.GetState().fetchedUnits, 320, "13.1 StartItemFetch fetches 320 Wildvine (" .. lbl .. ")")
        eq(#box18, 4, "13.1 StartItemFetch leaves cash/COD/incomplete Retrieving mails untouched (" .. lbl .. ")")
    end

    -- 13.2: Orin Vale sparse multi-mail scenario (slots 10..12, 4..7, 1,2,8, 3,4 under stale Thick Leather subject)
    _G.ATTACHMENTS_MAX_RECEIVE = nil
    local sparseBox = {
        [1] = {
            sender = "Auction House", subject = "Auction won: Wildvine (60)", money = 0, cod = 0, hasItem = 3,
            atts = {
                [10] = { name = "Wildvine", id = 8153, tex = 134187, count = 20, quality = 1, canUse = true, isBound = false },
                [11] = { name = "Wildvine", id = 8153, tex = 134187, count = 20, quality = 1, canUse = true, isBound = false },
                [12] = { name = "Wildvine", id = 8153, tex = 134187, count = 20, quality = 1, canUse = true, isBound = false },
            },
        },
        [2] = {
            sender = "Auction House", subject = "Auction won: Wildvine (80)", money = 0, cod = 0, hasItem = 4,
            atts = {
                [4] = { name = "Wildvine", id = 8153, tex = 134187, count = 20, quality = 1, canUse = true, isBound = false },
                [5] = { name = "Wildvine", id = 8153, tex = 134187, count = 20, quality = 1, canUse = true, isBound = false },
                [6] = { name = "Wildvine", id = 8153, tex = 134187, count = 20, quality = 1, canUse = true, isBound = false },
                [7] = { name = "Wildvine", id = 8153, tex = 134187, count = 20, quality = 1, canUse = true, isBound = false },
            },
        },
        [3] = {
            sender = "Auction House", subject = "Auction won: Heart of the Wild (60)", money = 0, cod = 0, hasItem = 3,
            atts = {
                [10] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true, isBound = false },
                [11] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true, isBound = false },
                [12] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true, isBound = false },
            },
        },
        [4] = {
            sender = "Auction House", subject = "Auction won: Heart of the Wild (60)", money = 0, cod = 0, hasItem = 3,
            atts = {
                [1] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true, isBound = false },
                [2] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true, isBound = false },
                [8] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true, isBound = false },
            },
        },
        [5] = {
            sender = "Auction House", subject = "Thick Leather (20)", money = 0, cod = 0, hasItem = 2,
            atts = {
                [3] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true, isBound = false },
                [4] = { name = "Heart of the Wild", id = 8140, tex = 134334, count = 20, quality = 2, canUse = true, isBound = false },
            },
        },
    }
    _G.GetInboxNumItems = function() return #sparseBox, #sparseBox end
    _G.GetInboxHeaderInfo = function(i)
        local m = sparseBox[i]
        if not m then return end
        return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, m.hasItem, false, false
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(i, slot)
        local m = sparseBox[i]
        local a = m and m.atts and m.atts[slot]
        if not a then return nil end
        return a.name, a.id, a.tex, a.count, a.quality, a.canUse, a.isBound
    end
    _G.GetInboxItemLink = function(i, slot)
        local m = sparseBox[i]
        local a = m and m.atts and m.atts[slot]
        if not a then return nil end
        return "|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r"
    end
    local sparseLooted = {}
    _G.TakeInboxItem = function(mailIdx, attIdx)
        local m = sparseBox[mailIdx]
        local a = m and m.atts and m.atts[attIdx]
        if a then
            sparseLooted[#sparseLooted + 1] = { id = a.id, count = a.count, slot = attIdx }
            m.atts[attIdx] = nil
            if type(m.hasItem) == "number" then
                m.hasItem = math.max(0, m.hasItem - 1)
            end
            local hasLeft = false
            for _ in pairs(m.atts) do hasLeft = true break end
            if not hasLeft then table.remove(sparseBox, mailIdx) end
        end
    end
    _G.AutoLootMailItem = function(mailIdx)
        local m = sparseBox[mailIdx]
        if not m or not m.atts then return end
        for slot = 16, 1, -1 do
            local a = m.atts[slot]
            if a then
                sparseLooted[#sparseLooted + 1] = { id = a.id, count = a.count, slot = slot }
                m.atts[slot] = nil
            end
        end
        table.remove(sparseBox, mailIdx)
    end

    local bGroups, bCats, bMeta = MH.ScanInboxItems()
    local bHeart, bWild
    for _, g in ipairs(bGroups) do
        if g.itemID == 8140 then bHeart = g elseif g.itemID == 8153 then bWild = g end
    end
    eq(#bGroups, 2, "13.2 Orin ScanInboxItems returns 2 groups (no Thick Leather)")
    check(bHeart and bHeart.totalQty == 160 and bHeart.stackCount == 8 and bHeart.mailCount == 3,
        "13.2 Orin Heart of the Wild aggregates 160 across 8 sparse slots / 3 mails")
    check(bWild and bWild.totalQty == 140 and bWild.stackCount == 7 and bWild.mailCount == 2,
        "13.2 Orin Wildvine aggregates 140 across 7 sparse slots / 2 mails")
    eq(bCats.mats, 2, "13.2 Orin mats category count is 2")
    eq(bMeta.totalUnits, 300, "13.2 Orin totalUnits = 300")

    clearTimers()
    MH.OnEvent(nil, "MAIL_SHOW")
    MH.StartItemFetch(8140, "Heart of the Wild", { totalUnits = 160 })
    local guardH = 0
    while MH.IsActive() and guardH < 30 do
        guardH = guardH + 1
        MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    clearTimers()
    MH.OnEvent(nil, "MAIL_CLOSED")
    eq(#sparseLooted, 8, "13.2 Orin StartItemFetch Heart loots all 8 sparse slots")
    eq(MH.GetState().fetchedUnits, 160, "13.2 Orin StartItemFetch Heart fetches 160 units")
    eq(#sparseBox, 2, "13.2 Orin StartItemFetch Heart leaves 2 Wildvine mails untouched")

    clearTimers()
    MH.OnEvent(nil, "MAIL_SHOW")
    MH.StartItemFetch(8153, "Wildvine", { totalUnits = 140 })
    local guardW = 0
    while MH.IsActive() and guardW < 30 do
        guardW = guardW + 1
        MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    clearTimers()
    MH.OnEvent(nil, "MAIL_CLOSED")
    eq(#sparseLooted, 15, "13.2 Orin StartItemFetch Wildvine loots remaining 7 sparse slots (15 total)")
    eq(MH.GetState().fetchedUnits, 140, "13.2 Orin StartItemFetch Wildvine fetches 140 units")
    eq(#sparseBox, 0, "13.2 Orin inbox completely emptied across sparse slots")

    _G.MailFrame = savedMailFrame
    _G.InboxFrame = savedInboxFrame
    _G.SendMailFrame = savedSendFrame
    _G.OpenMailFrame = savedOpenFrame
    _G.GetInboxNumItems = savedGetNum
    _G.GetInboxHeaderInfo = savedGetHdr
    _G.GetInboxInvoiceInfo = savedGetInv
    _G.GetInboxItem = savedGetItem
    _G.GetInboxItemLink = savedGetLink
    _G.GetInboxText = savedGetText
    _G.TakeInboxItem = savedTakeItem
    _G.AutoLootMailItem = savedAutoLoot13
    _G.C_Container = savedCont
    _G.C_Item = savedCItem
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttachMax
    _G.RETRIEVING_DATA = savedRetrieving
end

-- Section 14: MailHelper speed optimization (AutoLootMailItem on homogeneous mails & BAG_UPDATE_DELAYED early wake)
do
    local savedMailFrame = _G.MailFrame
    local savedInboxFrame = _G.InboxFrame
    local savedSendFrame = _G.SendMailFrame
    local savedOpenFrame = _G.OpenMailFrame
    local savedGetNum = _G.GetInboxNumItems
    local savedGetHdr = _G.GetInboxHeaderInfo
    local savedGetInv = _G.GetInboxInvoiceInfo
    local savedGetItem = _G.GetInboxItem
    local savedGetLink = _G.GetInboxItemLink
    local savedTakeItem = _G.TakeInboxItem
    local savedAutoLoot = _G.AutoLootMailItem
    local savedCont = _G.C_Container
    local savedCItem = _G.C_Item
    local savedTimer = _G.C_Timer
    local savedAttachMax14 = _G.ATTACHMENTS_MAX_RECEIVE

    _G.ATTACHMENTS_MAX_RECEIVE = 16
    local scheduledPolls = {}
    _G.C_Timer = {
        After = function(sec, fn)
            scheduledPolls[#scheduledPolls + 1] = { sec = sec, fn = fn }
        end,
    }
    _G.MailFrame = { IsShown = function() return true end }
    _G.InboxFrame = { IsShown = function() return true end }
    _G.SendMailFrame = { IsShown = function() return false end }
    _G.OpenMailFrame = { IsShown = function() return false end }
    _G.C_Container = { GetContainerNumFreeSlots = function() return 24, 0 end }
    _G.C_Item = {
        GetItemInfoInstant = function(spec)
            local id = tonumber(spec) or (type(spec) == "string" and tonumber(spec:match("item:(%d+)")))
            if id == 4291 or spec == "Silken Thread" then return 4291, "Trade Goods", "Cloth", "", 132903, 7, 0 end
            if id == 14047 or spec == "Runecloth" then return 14047, "Trade Goods", "Cloth", "", 132903, 7, 0 end
            return nil
        end,
    }

    local fastBox = {}
    local autoCalls, takeCalls = {}, {}
    _G.GetInboxNumItems = function() return #fastBox, #fastBox end
    _G.GetInboxHeaderInfo = function(i)
        local m = fastBox[i]
        if not m then return end
        return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, m.hasItem, false, false
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(i, slot)
        local m = fastBox[i]
        local a = m and m.atts and m.atts[slot]
        if not a then return nil end
        return a.name, a.id, 132903, a.count, 1, true, false
    end
    _G.GetInboxItemLink = function(i, slot)
        local m = fastBox[i]
        local a = m and m.atts and m.atts[slot]
        if not a then return nil end
        return "|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r"
    end
    _G.AutoLootMailItem = function(i)
        autoCalls[#autoCalls + 1] = i
        local m = fastBox[i]
        if not m then return end
        m.atts = {}
        table.remove(fastBox, i)
    end
    _G.TakeInboxItem = function(i, slot)
        takeCalls[#takeCalls + 1] = { mailIdx = i, slot = slot }
        local m = fastBox[i]
        if not m or not m.atts then return end
        m.atts[slot] = nil
        local hasLeft = false
        for _ in pairs(m.atts) do hasLeft = true break end
        if not hasLeft and (m.money or 0) == 0 then table.remove(fastBox, i) end
    end

    -- 14.1: Homogeneous 6-slot mail uses 1 AutoLootMailItem call (0 TakeInboxItem calls)
    local atts6 = {}
    for s = 1, 6 do atts6[s] = { name = "Silken Thread", id = 4291, count = 20 } end
    fastBox = {
        { sender = "Auction House", subject = "Auction won: Silken Thread", money = 0, cod = 0, hasItem = 6, atts = atts6 },
    }
    autoCalls, takeCalls, scheduledPolls = {}, {}, {}
    MH.OnEvent(nil, "MAIL_SHOW")
    MH.StartItemFetch(4291, "Silken Thread", { totalUnits = 120 })
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(#autoCalls, 1, "14.1 Homogeneous 6-slot mail uses single AutoLootMailItem call")
    eq(#takeCalls, 0, "14.1 Homogeneous 6-slot mail skips slot-by-slot TakeInboxItem")
    eq(MH.GetState().fetchedUnits, 120, "14.1 Homogeneous AutoLootMailItem credits all 120 units")
    eq(MH.IsActive(), false, "14.1 Fetch finishes cleanly after single homogeneous mail")

    -- 14.2: Mixed mail, gold mail, and TakeOne (maxStacks=1) strictly use TakeInboxItem (never AutoLootMailItem)
    fastBox = {
        { sender = "Alt", subject = "Mixed mats", money = 0, cod = 0, hasItem = 2, atts = {
            [1] = { name = "Silken Thread", id = 4291, count = 20 },
            [2] = { name = "Runecloth", id = 14047, count = 20 },
        } },
        { sender = "Alt", subject = "Thread + Gold", money = 5000, cod = 0, hasItem = 2, atts = {
            [1] = { name = "Silken Thread", id = 4291, count = 20 },
            [2] = { name = "Silken Thread", id = 4291, count = 20 },
        } },
    }
    autoCalls, takeCalls, scheduledPolls = {}, {}, {}
    MH.StartItemFetch(4291, "Silken Thread", { totalUnits = 60 })
    local guardMix = 0
    while MH.IsActive() and guardMix < 10 do
        guardMix = guardMix + 1
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(#autoCalls, 0, "14.2 Mixed and gold-attached mails NEVER call AutoLootMailItem")
    eq(#takeCalls, 3, "14.2 Mixed + gold-attached mails loot all 3 Silken Thread slots via TakeInboxItem")
    eq(MH.GetState().fetchedUnits, 60, "14.2 Mixed + gold-attached mails fetch 60x Silken Thread cleanly")

    -- TakeOne (maxStacks=1) on homogeneous mail only takes 1 stack via TakeInboxItem
    fastBox = {
        { sender = "Alt", subject = "Stacks", money = 0, cod = 0, hasItem = 2, atts = {
            [1] = { name = "Silken Thread", id = 4291, count = 20 },
            [2] = { name = "Silken Thread", id = 4291, count = 20 },
        } },
    }
    autoCalls, takeCalls, scheduledPolls = {}, {}, {}
    MH.TakeOneItemStack(4291, "Silken Thread", { totalUnits = 40 })
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(#autoCalls, 0, "14.2 TakeOneItem never auto-loots extra stacks via AutoLootMailItem")
    eq(#takeCalls, 1, "14.2 TakeOneItem takes strictly 1 stack via TakeInboxItem")

    -- 14.3: BAG_UPDATE_DELAYED wakes immediately when attachment disappears (without MAIL_INBOX_UPDATE),
    -- and never double-takes if attachment is still present when BAG_UPDATE_DELAYED fires early.
    local deferRemove = true
    fastBox = {
        { sender = "Alt", subject = "Mixed lag test", money = 0, cod = 0, hasItem = 2, atts = {
            [1] = { name = "Silken Thread", id = 4291, count = 20 },
            [2] = { name = "Silken Thread", id = 4291, count = 20 },
            [3] = { name = "Runecloth", id = 14047, count = 5 },
        } },
    }
    _G.TakeInboxItem = function(i, slot)
        takeCalls[#takeCalls + 1] = { mailIdx = i, slot = slot }
        if not deferRemove then
            local m = fastBox[i]
            if m and m.atts then m.atts[slot] = nil end
        end
    end
    autoCalls, takeCalls, scheduledPolls = {}, {}, {}
    MH.StartItemFetch(4291, "Silken Thread", { totalUnits = 40 })
    eq(#takeCalls, 1, "14.3 Initial TakeInboxItem issues slot 2")
    -- Fire BAG_UPDATE_DELAYED while slot 2 is STILL attached -> must NOT double-take, arms 0.15s poll!
    MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
    eq(#takeCalls, 1, "14.3 BAG_UPDATE_DELAYED does NOT double-take when attachment is still present")
    local has015Poll = false
    for _, t in ipairs(scheduledPolls) do
        if math.abs((t.sec or 0) - 0.15) < 0.01 then has015Poll = true end
    end
    check(has015Poll, "14.3 BAG_UPDATE_DELAYED arms 0.15s fallback verification poll when slot still present")

    -- Now simulate server removing slot 2 before MAIL_INBOX_UPDATE -> immediate BAG_UPDATE_DELAYED wakes Step!
    fastBox[1].atts[2] = nil
    deferRemove = false
    MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
    eq(#takeCalls, 2, "14.3 BAG_UPDATE_DELAYED immediately wakes Step for slot 1 when slot 2 clears (no 1.2s stall)")
    MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
    eq(MH.IsActive(), false, "14.3 Fetch completes cleanly via BAG_UPDATE_DELAYED alone")

    MH.OnEvent(nil, "MAIL_CLOSED")
    _G.MailFrame = savedMailFrame
    _G.InboxFrame = savedInboxFrame
    _G.SendMailFrame = savedSendFrame
    _G.OpenMailFrame = savedOpenFrame
    _G.GetInboxNumItems = savedGetNum
    _G.GetInboxHeaderInfo = savedGetHdr
    _G.GetInboxInvoiceInfo = savedGetInv
    _G.GetInboxItem = savedGetItem
    _G.GetInboxItemLink = savedGetLink
    _G.TakeInboxItem = savedTakeItem
    _G.AutoLootMailItem = savedAutoLoot
    _G.C_Container = savedCont
    _G.C_Item = savedCItem
    _G.C_Timer = savedTimer
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttachMax14
end

-- Section 15: Secret-value inbox guards, blocked completion message, More waiting suffix, and overlap guard
do
    local savedSecret = _G.issecretvalue
    local savedMF, savedIF = _G.MailFrame, _G.InboxFrame
    local savedSF, savedOF = _G.SendMailFrame, _G.OpenMailFrame
    local savedCont, savedAttach = _G.C_Container, _G.ATTACHMENTS_MAX_RECEIVE
    local savedGetNum, savedGetHdr, savedGetInv = _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxInvoiceInfo
    local savedGetItem, savedGetLink, savedTakeItem = _G.GetInboxItem, _G.GetInboxItemLink, _G.TakeInboxItem
    local savedTimer = _G.C_Timer

    _G.MailFrame = { IsShown = function() return true end }
    _G.InboxFrame = { IsShown = function() return true end }
    _G.SendMailFrame = { IsShown = function() return false end }
    _G.OpenMailFrame = { IsShown = function() return false end }
    _G.C_Container = { GetContainerNumFreeSlots = function() return 24, 0 end }
    _G.ATTACHMENTS_MAX_RECEIVE = 16
    _G.C_Timer = { After = function(_, fn) end }

    local SECRET = { __secret = true }
    _G.issecretvalue = function(v) return v == SECRET end
    local numShown, totalServer = 1, 3
    _G.GetInboxNumItems = function() return numShown, totalServer end
    _G.GetInboxHeaderInfo = function(idx)
        if idx == 1 then return nil, nil, SECRET, "Auction House", 0, 0, 10, 1, false, false, false, false, 1 end
        return nil
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function() return nil end
    _G.GetInboxItemLink = function() return nil end

    local kind, info = MH.ClassifySlot(1)
    eq(kind, "skip_unloaded", "15.1 MH.ClassifySlot returns skip_unloaded cleanly when subject is a secret value")

    -- Overlap guard while active + blocked status message + More waiting suffix
    _G.issecretvalue = savedSecret
    _G.GetInboxHeaderInfo = function(idx)
        if idx == 1 then
            return nil, nil, "Someone", "COD Mail", 0, 5000, 10, 1, false, false, false, false, 1
        end
        return nil
    end
    _G.GetInboxItem = function(_, slot)
        if slot == 1 then return "Silken Thread", 4291, 132903, 10, 1, true, false end
        return nil
    end
    _G.GetInboxItemLink = function(_, slot)
        if slot == 1 then return "|cffffffff|Hitem:4291|h[Silken Thread]|h|r" end
        return nil
    end
    _G.TakeInboxItem = function() end

    local okCod = MH.StartItemFetch(4291, "Silken Thread", { totalUnits = 10 })
    check(okCod == false, "15.2 Blocked COD-only item fetch returns false cleanly")
    local blockedMsg = tostring((MH.GetState() and MH.GetState().statusText) or "")
    check(blockedMsg ~= "" and blockedMsg:find("No matching items", 1, true) == nil and blockedMsg:find("No items to loot", 1, true) == nil,
        "15.2 Blocked summary omits contradictory No matching/loot text (got: " .. blockedMsg .. ")")

    -- Active overlap returns false, 'busy' and More waiting appends when totalServer > numShown
    numShown, totalServer = 1, 5
    _G.GetInboxHeaderInfo = function(idx)
        if idx == 1 then
            return nil, nil, "Blackwater", "Auction", 0, 0, 10, 1, false, false, false, false, 1
        end
        return nil
    end
    local started = MH.StartItemFetch(4291, "Silken Thread", { totalUnits = 20 })
    eq(started, true, "15.3 Item fetch starts cleanly with active slot")
    local overlapOk, overlapReason = MH.StartGoldFetch()
    check(overlapOk == false and overlapReason == "busy", "15.3 Second StartGoldFetch while active returns false, busy")
    local overlapOpenOk, overlapOpenReason = MH.StartOpenMailLoot()
    check(overlapOpenOk == false and overlapOpenReason == "busy", "15.3 StartOpenMailLoot while active returns false, busy")
    numShown = 0
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    local doneMsg = tostring((MH.GetState() and MH.GetState().statusText) or "")
    check(doneMsg:find("More waiting", 1, true) ~= nil,
        "15.4 Done status appends ' | More waiting' when server totalItems > numItems (got: " .. doneMsg .. ")")

    MH.OnEvent(nil, "MAIL_CLOSED")
    _G.issecretvalue = savedSecret
    _G.MailFrame = savedMF
    _G.InboxFrame = savedIF
    _G.SendMailFrame = savedSF
    _G.OpenMailFrame = savedOF
    _G.C_Container = savedCont
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttach
    _G.GetInboxNumItems = savedGetNum
    _G.GetInboxHeaderInfo = savedGetHdr
    _G.GetInboxInvoiceInfo = savedGetInv
    _G.GetInboxItem = savedGetItem
    _G.GetInboxItemLink = savedGetLink
    _G.TakeInboxItem = savedTakeItem
    _G.C_Timer = savedTimer
end

-- =============================================================================
-- Section 16: Wave 1 idle MAIL_INBOX_UPDATE header-sig guard, paintPicker closed skip,
--             single MAIL_SHOW refresh, auto-summary filtered units + >50 queued suffix
-- =============================================================================
do
    local savedMF = _G.MailFrame
    local savedIF = _G.InboxFrame
    local savedSF = _G.SendMailFrame
    local savedOF = _G.OpenMailFrame
    local savedGetNum = _G.GetInboxNumItems
    local savedGetHdr = _G.GetInboxHeaderInfo
    local savedGetInv = _G.GetInboxInvoiceInfo
    local savedGetItem = _G.GetInboxItem
    local savedGetLink = _G.GetInboxItemLink
    local savedCItem = _G.C_Item
    local savedTimer = _G.C_Timer
    local savedAttach = _G.ATTACHMENTS_MAX_RECEIVE
    local savedRefreshPresets = MH.RefreshPresetsUI
    local savedPickerPanel = MH.itemPickerPanel
    local savedRegWidget = host.Theme.RegisterWidget
    local capturedPaintPicker = nil
    MH.itemPickerPanel = nil
    host.Theme.RegisterWidget = function(widget, fn)
        if widget and widget._name == "MerchantMasterMailItemsPanel" then
            capturedPaintPicker = fn
        end
        if savedRegWidget then return savedRegWidget(widget, fn) end
    end

    local box = {
        {
            sender = "AH", subject = "Auction won: Dreamfoil (20)", money = 0, cod = 0,
            atts = { [1] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1, classID = 7 } },
        },
        {
            sender = "AH", subject = "Auction won: Potion (5)", money = 0, cod = 0,
            atts = { [1] = { name = "Major Healing Potion", id = 13446, icon = 134834, count = 5, quality = 1, classID = 0 } },
        },
    }
    local totalOnServer = 2
    local itemApiCalls, presetsCalls = 0, 0
    _G.C_Timer = nil
    _G.ATTACHMENTS_MAX_RECEIVE = 12
    _G.MailFrame = makeFrame("Frame", "Wave1MailFrame", nil)
    _G.InboxFrame = makeFrame("Frame", "Wave1InboxFrame", _G.MailFrame)
    _G.SendMailFrame = makeFrame("Frame", "Wave1SendFrame", _G.MailFrame); _G.SendMailFrame:Hide()
    _G.OpenMailFrame = makeFrame("Frame", "Wave1OpenFrame", _G.MailFrame); _G.OpenMailFrame:Hide()
    _G.GetInboxNumItems = function() return #box, totalOnServer end
    _G.GetInboxHeaderInfo = function(i)
        local m = box[i]
        if not m then return end
        local c = 0
        for _ in pairs(m.atts or {}) do c = c + 1 end
        return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, c, false, false
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(i, s)
        itemApiCalls = itemApiCalls + 1
        local m = box[i]
        local a = m and m.atts and m.atts[s]
        if not a then return end
        return a.name, a.id, a.icon, a.count, a.quality, true
    end
    _G.GetInboxItemLink = function(i, s)
        local m = box[i]
        local a = m and m.atts and m.atts[s]
        if not a then return end
        return "|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r"
    end
    _G.C_Item = {
        GetItemInfoInstant = function(x)
            local id = (type(x) == "number" and x) or (type(x) == "string" and tonumber(x:match("item:(%d+)"))) or 0
            if id == 13446 then return id, "Consumable", "Potion", "", 134834, 0, 1 end
            return id, "Trade Goods", "Herb", "", 134187, 7, 9
        end,
    }
    MH.RefreshPresetsUI = function(...)
        presetsCalls = presetsCalls + 1
        return savedRefreshPresets(...)
    end

    -- 16.1 MAIL_SHOW calls RefreshPresetsUI once (no duplicate call after MountOnMailFrame)
    presetsCalls = 0
    MH.OnEvent(nil, "MAIL_SHOW")
    eq(presetsCalls, 1, "16.1 MAIL_SHOW runs RefreshPresetsUI exactly once via MountOnMailFrame")

    -- 16.2 Idle MAIL_INBOX_UPDATE storm with unchanged headers skips ScanInboxItems (0 GetInboxItem calls)
    itemApiCalls = 0
    for _ = 1, 10 do
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(itemApiCalls, 0, "16.2 Idle MAIL_INBOX_UPDATE storm with unchanged headers makes 0 GetInboxItem calls")

    -- 16.3 Filtered category status updates dynamically and sums filtered units only (20, not 25)
    MH.SetItemCategory("mats")
    eq(MH.GetState().statusText, "1 item ready (20 units)",
        "16.3 Filtered Mats category shows filtered unit count (20 units, not 25)")
    MH.SetItemCategory("consumable")
    eq(MH.GetState().statusText, "1 item ready (5 units)",
        "16.3 Switching to Consumable updates auto-summary dynamically to 5 units")
    MH.SetItemCategory("all")
    eq(MH.GetState().statusText, "2 items ready (25 units)",
        "16.3 Switching back to All restores 2 items ready (25 units)")

    -- 16.4 Server totalItems > 50 appends (+N queued) and header change triggers idle rescan
    totalOnServer = 64
    itemApiCalls = 0
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    check(itemApiCalls > 0, "16.4 Header signature change (totalItems) triggers idle rescan")
    eq(MH.GetState().statusText, "2 items ready (25 units) (+62 queued)",
        "16.4 Auto-summary appends (+N queued) when server totalItems > 50")

    -- 16.5 Closing mailbox causes paintPicker (via theme widget callback) to skip ScanInboxItems
    check(type(capturedPaintPicker) == "function", "16.5 itemPickerPanel registered paintPicker with Theme.RegisterWidget")
    MH.OnEvent(nil, "MAIL_CLOSED")
    itemApiCalls = 0
    capturedPaintPicker()
    eq(itemApiCalls, 0, "16.5 paintPicker while mailbox is closed makes 0 GetInboxItem calls")

    -- 16.6 Idle MAIL_INBOX_UPDATE when itemPickerPanel is nil or hidden makes 0 scans / 0 timers / 0 RefreshPresetsUI
    local hdrApiCalls, timerArmed = 0, 0
    local origHdr16 = _G.GetInboxHeaderInfo
    _G.GetInboxHeaderInfo = function(i)
        hdrApiCalls = hdrApiCalls + 1
        return origHdr16(i)
    end
    local queued16 = {}
    _G.C_Timer = {
        After = function(delay, fn)
            timerArmed = timerArmed + 1
            queued16[#queued16 + 1] = fn
        end,
    }
    -- Case A: MH.itemPickerPanel == nil (e.g. MailFrame nil / unmounted)
    local mountedPicker16 = MH.itemPickerPanel
    MH.itemPickerPanel = nil
    local savedMF16 = _G.MailFrame
    _G.MailFrame = nil
    MH.OnEvent(nil, "MAIL_SHOW")
    hdrApiCalls, itemApiCalls, presetsCalls, timerArmed = 0, 0, 0, 0
    for _ = 1, 20 do
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(timerArmed, 0, "16.6a MAIL_INBOX_UPDATE with nil itemPickerPanel queues 0 timers")
    eq(hdrApiCalls, 0, "16.6a MAIL_INBOX_UPDATE with nil itemPickerPanel makes 0 GetInboxHeaderInfo calls")
    eq(itemApiCalls, 0, "16.6a MAIL_INBOX_UPDATE with nil itemPickerPanel makes 0 GetInboxItem calls")
    eq(presetsCalls, 0, "16.6a MAIL_INBOX_UPDATE with nil itemPickerPanel makes 0 RefreshPresetsUI calls")
    MH.OnEvent(nil, "MAIL_CLOSED")
    _G.MailFrame = savedMF16
    MH.itemPickerPanel = mountedPicker16

    -- Case B: SendMail tab active (56px top bar remains visible, zero inbox polling)
    MH.OnEvent(nil, "MAIL_SHOW")
    _G.InboxFrame:Hide()
    _G.SendMailFrame:Show()
    MH.RefreshPresetsUI()
    eq(MH.itemPickerPanel:IsShown(), true, "16.6b itemPickerPanel stays visible as 56px top bar on SendMail tab")
    eq(MH.itemPickerPanel:GetHeight(), 56, "16.6b itemPickerPanel collapses to 56px on SendMail tab")
    hdrApiCalls, itemApiCalls, presetsCalls, timerArmed = 0, 0, 0, 0
    for _ = 1, 10 do
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(timerArmed, 0, "16.6b MAIL_INBOX_UPDATE on SendMail tab queues 0 timers")
    eq(hdrApiCalls, 0, "16.6b MAIL_INBOX_UPDATE on SendMail tab makes 0 GetInboxHeaderInfo calls")
    eq(itemApiCalls, 0, "16.6b MAIL_INBOX_UPDATE on SendMail tab makes 0 GetInboxItem calls")

    -- Case C: Empty unchanged inbox (0, 0) with shown picker fast-skips without arming timer
    _G.SendMailFrame:Hide()
    _G.InboxFrame:Show()
    local savedBox16 = box
    box = {}
    totalOnServer = 0
    MH.RefreshPresetsUI()
    eq(MH.itemPickerPanel:IsShown(), true, "16.6c itemPickerPanel shown back on Inbox tab")
    hdrApiCalls, itemApiCalls, timerArmed = 0, 0, 0
    for _ = 1, 10 do
        MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    end
    eq(timerArmed, 0, "16.6c Empty unchanged inbox fast-skips MAIL_INBOX_UPDATE with 0 timers")
    eq(hdrApiCalls, 0, "16.6c Empty unchanged inbox makes 0 GetInboxHeaderInfo calls")
    -- Adding a mail to empty inbox triggers timer + refresh accurately
    box = savedBox16
    totalOnServer = #box
    queued16 = {}
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(timerArmed, 1, "16.6c New mail in inbox arms 1 coalesced timer")
    for _, fn in ipairs(queued16) do fn() end
    check(itemApiCalls > 0, "16.6c New mail triggers ScanInboxItems when picker is shown")
    MH.OnEvent(nil, "MAIL_CLOSED")
    _G.GetInboxHeaderInfo = origHdr16

    host.Theme.RegisterWidget = savedRegWidget
    MH.itemPickerPanel = savedPickerPanel
    MH.RefreshPresetsUI = savedRefreshPresets
    _G.MailFrame = savedMF
    _G.InboxFrame = savedIF
    _G.SendMailFrame = savedSF
    _G.OpenMailFrame = savedOF
    _G.GetInboxNumItems = savedGetNum
    _G.GetInboxHeaderInfo = savedGetHdr
    _G.GetInboxInvoiceInfo = savedGetInv
    _G.GetInboxItem = savedGetItem
    _G.GetInboxItemLink = savedGetLink
    _G.C_Item = savedCItem
    _G.C_Timer = savedTimer
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttach
end

-- =============================================================================
-- Section 17: Mailbox Open-Order, Post-Collect Pop-Back, #15 Lifecycle & #20 Reuse
-- =============================================================================
do
    local savedMF = _G.MailFrame
    local savedIF = _G.InboxFrame
    local savedSF = _G.SendMailFrame
    local savedOF = _G.OpenMailFrame
    local savedTab1 = _G.MailFrameTab1
    local savedTab2 = _G.MailFrameTab2
    local savedTabClick = _G.MailFrameTab_OnClick
    local savedHookSecure = _G.hooksecurefunc
    local savedGetNum = _G.GetInboxNumItems
    local savedGetHdr = _G.GetInboxHeaderInfo
    local savedGetInv = _G.GetInboxInvoiceInfo
    local savedGetItem = _G.GetInboxItem
    local savedGetLink = _G.GetInboxItemLink
    local savedTakeItem = _G.TakeInboxItem
    local savedAutoLoot = _G.AutoLootMailItem
    local savedCont = _G.C_Container
    local savedCItem = _G.C_Item
    local savedAttach = _G.ATTACHMENTS_MAX_RECEIVE
    local savedMailPresets = _G.MerchantMasterDB.mailPresets
    local savedPicker = MH.itemPickerPanel
    local savedPresets = MH.presetsPanel
    local savedOpenBtn = MH.openMailBtn
    local savedStrip = MH.inboxQuickStrip
    local savedResolveEcon = host.ResolveEconKey
    local savedSetGrad = host.Theme.SetGradientFill
    local savedRegWidget = host.Theme.RegisterWidget

    local function makeLiveFrame(frameType, name, parent)
        local f = makeFrame(frameType, name, parent)
        f.Show = function(self)
            local was = self._shown
            self._shown = true
            if not was and self._scripts.OnShow then
                self._scripts.OnShow(self)
            end
        end
        f.Hide = function(self)
            local was = self._shown
            self._shown = false
            if was and self._scripts.OnHide then
                self._scripts.OnHide(self)
            end
        end
        return f
    end

    _G.hooksecurefunc = function(tblOrName, keyOrFn, fn)
        if type(tblOrName) == "string" and type(keyOrFn) == "function" then
            local orig = _G[tblOrName]
            if type(orig) == "function" then
                _G[tblOrName] = function(...)
                    local r1 = orig(...)
                    keyOrFn(...)
                    return r1
                end
            end
        elseif type(tblOrName) == "table" and type(keyOrFn) == "string" and type(fn) == "function" then
            local orig = tblOrName[keyOrFn]
            if type(orig) == "function" then
                tblOrName[keyOrFn] = function(...)
                    local r1 = orig(...)
                    fn(...)
                    return r1
                end
            end
        end
    end

    local capturedPaintPanel = nil
    host.Theme.RegisterWidget = function(widget, fn)
        if widget and widget._name == "MerchantMasterMailPresetsPanel" then
            capturedPaintPanel = fn
        end
        if savedRegWidget then return savedRegWidget(widget, fn) end
    end

    local gradCalls = 0
    host.Theme.SetGradientFill = function(tex, orient, c1, c2)
        gradCalls = gradCalls + 1
        if tex and tex.SetColorTexture and type(c1) == "table" then
            tex:SetColorTexture(c1[1], c1[2], c1[3], c1[4])
        end
        return true
    end

    local mf17 = makeLiveFrame("Frame", "BugMailFrame17", nil)
    local if17 = makeLiveFrame("Frame", "BugInboxFrame17", mf17)
    local sf17 = makeLiveFrame("Frame", "BugSendFrame17", mf17)
    local of17 = makeLiveFrame("Frame", "BugOpenFrame17", mf17)
    local tab1 = makeFrame("Button", "MailFrameTab1", mf17)
    local tab2 = makeFrame("Button", "MailFrameTab2", mf17)
    mf17._shown = false -- starts HIDDEN before MAIL_SHOW!
    if17._shown = true
    sf17._shown = false
    of17._shown = false

    _G.MailFrame = mf17
    _G.InboxFrame = if17
    _G.SendMailFrame = sf17
    _G.OpenMailFrame = of17
    _G.MailFrameTab1 = tab1
    _G.MailFrameTab2 = tab2
    _G.MailFrameTab_OnClick = function(_, tabID)
        if tabID == 2 then
            if17._shown = false
            sf17._shown = true
        else
            sf17._shown = false
            if17._shown = true
        end
    end

    _G.ATTACHMENTS_MAX_RECEIVE = 12
    _G.C_Container = { GetContainerNumFreeSlots = function() return 24, 0 end }
    _G.C_Item = {
        GetItemInfoInstant = function(spec)
            local id = tonumber(spec) or (type(spec) == "string" and tonumber(spec:match("item:(%d+)")))
            if id == 13463 then return 13463, "Trade Goods", "Herb", "", 134187, 7, 9 end
            return nil
        end,
    }

    local box17 = {
        {
            sender = "Auction House", subject = "Auction won: Dreamfoil (40)", money = 0, cod = 0, hasItem = 2,
            atts = {
                [1] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
                [2] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
            },
        },
    }
    _G.GetInboxNumItems = function() return #box17, #box17 end
    _G.GetInboxHeaderInfo = function(i)
        local m = box17[i]
        if not m then return end
        local cnt = 0
        for _ in pairs(m.atts or {}) do cnt = cnt + 1 end
        return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 29, cnt, false, false
    end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxItem = function(i, slot)
        local m = box17[i]
        local a = m and m.atts and m.atts[slot]
        if not a then return nil end
        return a.name, a.id, a.icon, a.count, a.quality, true
    end
    _G.GetInboxItemLink = function(i, slot)
        local m = box17[i]
        local a = m and m.atts and m.atts[slot]
        if not a then return nil end
        return "|cffffffff|Hitem:" .. tostring(a.id) .. "::::::::60:::::|h[" .. a.name .. "]|h|r"
    end
    _G.AutoLootMailItem = function(i)
        table.remove(box17, i)
    end
    _G.TakeInboxItem = function(i, slot)
        local m = box17[i]
        if m and m.atts then
            m.atts[slot] = nil
            local left = false
            for _ in pairs(m.atts) do left = true break end
            if not left then table.remove(box17, i) end
        end
    end

    MH.itemPickerPanel = nil
    MH.presetsPanel = nil
    MH.openMailBtn = nil
    MH.inboxQuickStrip = nil
    _G.MerchantMasterDB.mailPresets = nil
    MH.SetPresetCharacter("bank", "VaultAlt")
    MH.SetInboxTab("items")

    -- 17.1 Bug 1: MAIL_SHOW fires BEFORE MailFrame:Show(); MailFrame OnShow docks & shows panels immediately
    clearTimers()
    MH.OnEvent(nil, "MAIL_SHOW")
    check(MH.itemPickerPanel ~= nil and MH.presetsPanel ~= nil, "17.1 Panels mounted during early MAIL_SHOW")
    eq(MH.itemPickerPanel:IsShown(), false, "17.1 itemPickerPanel stays hidden while MailFrame is not yet shown")
    eq(MH.presetsPanel:IsShown(), false, "17.1 presetsPanel stays hidden while MailFrame is not yet shown")
    eq(MH.GetState().pendingInitialDock, true, "17.1 pendingInitialDock armed when MAIL_SHOW precedes MailFrame:Show()")
    check(gradCalls > 0, "17.1 (#20) Theme.SetGradientFill used for MailHelper accent/cushion textures")

    mf17:Show()
    eq(MH.itemPickerPanel:IsShown(), true, "17.1 MailFrame:Show() OnShow hook immediately shows itemPickerPanel")
    eq(MH.presetsPanel:IsShown(), true, "17.1 MailFrame:Show() OnShow hook immediately shows presetsPanel")
    eq(MH.GetState().pendingInitialDock, false, "17.1 pendingInitialDock clears after MailFrame:Show() docks picker")

    -- 17.2 Bug 1: MailFrameTab_OnClick hook toggles between SendMail and Inbox even when frames don't fire OnShow/OnHide
    _G.MailFrameTab_OnClick(tab2, 2)
    eq(MH.itemPickerPanel:IsShown(), true, "17.2 MailFrameTab_OnClick(2) keeps itemPickerPanel bar on top in SendMail tab")
    eq(MH.itemPickerPanel:GetHeight(), 56, "17.2 MailFrameTab_OnClick(2) collapses itemPickerPanel to 56px on SendMail tab")
    eq(MH.presetsPanel:IsShown(), true, "17.2 MailFrameTab_OnClick(2) keeps presetsPanel shown underneath itemPickerPanel")
    _G.MailFrameTab_OnClick(tab1, 1)
    eq(MH.itemPickerPanel:IsShown(), true, "17.2 MailFrameTab_OnClick(1) restores itemPickerPanel on Inbox tab")

    -- 17.3 Bug 1: Recovery via MAIL_INBOX_UPDATE & BAG_UPDATE_DELAYED when MailFrame flips visible without OnShow
    MH.OnEvent(nil, "MAIL_CLOSED")
    mf17._shown = false
    clearTimers()
    MH.OnEvent(nil, "MAIL_SHOW")
    eq(MH.itemPickerPanel:IsShown(), false, "17.3a Hidden before MailFrame flips visible")
    mf17._shown = true -- simulate frame becoming shown without OnShow script firing
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(MH.itemPickerPanel:IsShown(), true, "17.3a MAIL_INBOX_UPDATE recovers missing itemPickerPanel when pendingInitialDock")
    eq(MH.GetState().pendingInitialDock, false, "17.3a MAIL_INBOX_UPDATE recovery clears pendingInitialDock")

    MH.OnEvent(nil, "MAIL_CLOSED")
    mf17._shown = false
    clearTimers()
    MH.OnEvent(nil, "MAIL_SHOW")
    mf17._shown = true
    MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
    eq(MH.itemPickerPanel:IsShown(), true, "17.3b BAG_UPDATE_DELAYED recovers missing itemPickerPanel when pendingInitialDock")

    -- 17.4 Bug 2: Post-collect Stop() 0.05s settle callback NEVER pops a hidden itemPickerPanel back out
    -- Case 17.4a: Hidden without OnHide firing (tests skipItemPicker=true guard directly)
    clearTimers()
    box17 = {
        {
            sender = "Auction House", subject = "Auction won: Dreamfoil (40)", money = 0, cod = 0, hasItem = 2,
            atts = {
                [1] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
                [2] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
            },
        },
    }
    MH.itemPickerPanel._shown = false -- simulate hidden picker even without OnHide firing
    MH.StartItemFetch(13463, "Dreamfoil", { totalUnits = 40 })
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    eq(MH.IsActive(), false, "17.4a AutoLootMailItem batch finishes cleanly")
    advanceTimers(0.06) -- fires Stop() 0.05s settle callback calling RefreshPresetsUI({ skipItemPicker = true })
    eq(MH.itemPickerPanel:IsShown(), false, "17.4a Stop() 0.05s settle NEVER pops hidden itemPickerPanel back out")
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
    advanceTimers(0.20)
    eq(MH.itemPickerPanel:IsShown(), false, "17.4a Subsequent MAIL_INBOX_UPDATE/BAG_UPDATE_DELAYED never pop hidden picker out")

    -- Case 17.4b: Manually hidden via OnHide -> pickerHiddenManually stays true across settle & OpenMail_Update
    MH.OnEvent(nil, "MAIL_CLOSED")
    mf17._shown = true
    MH.OnEvent(nil, "MAIL_SHOW")
    eq(MH.itemPickerPanel:IsShown(), true, "17.4b Fresh MAIL_SHOW resets manual hide and shows itemPickerPanel")
    MH.itemPickerPanel:Hide()
    if MH.itemPickerPanel._scripts.OnHide then MH.itemPickerPanel._scripts.OnHide(MH.itemPickerPanel) end
    eq(MH.GetState().pickerHiddenManually, true, "17.4b External Hide() marks pickerHiddenManually=true")
    box17 = {
        {
            sender = "Auction House", subject = "Auction won: Dreamfoil (40)", money = 0, cod = 0, hasItem = 2,
            atts = {
                [1] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
                [2] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
            },
        },
    }
    MH.StartItemFetch(13463, "Dreamfoil", { totalUnits = 40 })
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    advanceTimers(0.20)
    MH.RefreshPresetsUI()
    eq(MH.itemPickerPanel:IsShown(), false, "17.4b Manual hide persists across collect settle and RefreshPresetsUI")

    -- 17.5 Bug 2: Collecting mail on 'recipients' tab preserves collapsed 56px picker and expanded presets
    MH.OnEvent(nil, "MAIL_CLOSED")
    mf17._shown = true
    MH.OnEvent(nil, "MAIL_SHOW")
    MH.SetInboxTab("recipients")
    eq(MH.GetInboxTab(), "recipients", "17.5 Switched to recipients tab")
    eq(MH.itemPickerPanel:GetHeight(), 56, "17.5 itemPickerPanel collapsed to 56px on recipients tab")
    box17 = {
        {
            sender = "Auction House", subject = "Auction won: Dreamfoil (40)", money = 0, cod = 0, hasItem = 2,
            atts = {
                [1] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
                [2] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
            },
        },
    }
    MH.StartItemFetch(13463, "Dreamfoil", { totalUnits = 40 })
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    advanceTimers(0.20)
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
    advanceTimers(0.20)
    eq(MH.GetInboxTab(), "recipients", "17.5 Collecting mail preserves inboxTab='recipients'")
    eq(MH.itemPickerPanel:GetHeight(), 56, "17.5 Collecting mail keeps itemPickerPanel collapsed at 56px")
    eq(MH.itemPickerPanel.rows[1]:IsShown(), false, "17.5 Collecting mail keeps picker item rows hidden while collapsed")
    eq(MH.presetsPanel:IsShown(), true, "17.5 Presets panel stays expanded under collapsed picker")
    MH.SetInboxTab("items")

    -- 17.6 Bug 2 + #15: MailFrame:Hide() before MAIL_CLOSED cancels pending settle timers and unregisters open-only events
    box17 = {
        {
            sender = "Auction House", subject = "Auction won: Dreamfoil (40)", money = 0, cod = 0, hasItem = 2,
            atts = {
                [1] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
                [2] = { name = "Dreamfoil", id = 13463, icon = 134187, count = 20, quality = 1 },
            },
        },
    }
    check(MH.frame._events["BAG_UPDATE_DELAYED"] == true and MH.frame._events["MAIL_INBOX_UPDATE"] == true,
        "17.6 (#15) Mail-open events registered while MailFrame is open")
    MH.StartItemFetch(13463, "Dreamfoil", { totalUnits = 40 })
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE") -- Stop() arms 0.05s settle timer
    mf17:Hide() -- closes MailFrame BEFORE 0.05s timer fires!
    advanceTimers(0.20)
    eq(MH.itemPickerPanel:IsShown(), false, "17.6 MailFrame:Hide() cancels settle timer and keeps itemPickerPanel hidden")
    eq(MH.presetsPanel:IsShown(), false, "17.6 MailFrame:Hide() hides presetsPanel")
    eq(MH.frame._events["BAG_UPDATE_DELAYED"], nil, "17.6 (#15) BAG_UPDATE_DELAYED unregistered when MailFrame hidden")
    eq(MH.frame._events["MAIL_INBOX_UPDATE"], nil, "17.6 (#15) MAIL_INBOX_UPDATE unregistered when MailFrame hidden")
    eq(MH.frame._events["ADDON_ACTION_BLOCKED"], nil, "17.6 (#15) ADDON_ACTION_BLOCKED unregistered when MailFrame hidden")
    eq(MH.frame._events["MAIL_SHOW"], true, "17.6 (#15) MAIL_SHOW remains registered for next open")
    if capturedPaintPanel then
        capturedPaintPanel()
        eq(MH.itemPickerPanel:IsShown(), false, "17.6 (#15) Theme repaint while MailFrame hidden never pops itemPickerPanel out")
        eq(MH.presetsPanel:IsShown(), false, "17.6 (#15) Theme repaint while MailFrame hidden never pops presetsPanel out")
    end

    -- 17.7 (#20) resolveEconKey delegates to ns.ResolveEconKey with safe nil fallback
    local econDelegated = 0
    host.ResolveEconKey = function()
        econDelegated = econDelegated + 1
        return "Custom-Realm-Econ"
    end
    local _, resolved1 = MH.GetActiveEconPresets()
    eq(resolved1, "Custom-Realm-Econ", "17.7 (#20) GetActiveEconPresets delegates to ns.ResolveEconKey when present")
    check(econDelegated >= 1, "17.7 (#20) ns.ResolveEconKey was invoked")
    host.ResolveEconKey = nil
    local _, resolved2 = MH.GetActiveEconPresets()
    eq(resolved2, "Normal-Horde", "17.7 (#20) GetActiveEconPresets falls back cleanly when ns.ResolveEconKey is nil")

    -- 17.8 Vendor->Mailbox PLAYER_INTERACTION_MANAGER_FRAME_HIDE race does not wipe early MAIL_SHOW
    MH.OnEvent(nil, "MAIL_CLOSED")
    mf17._shown = false
    if17._shown = true
    sf17._shown = false
    _G.OpenMailFrame._shown = false
    MH.OnEvent(nil, "MAIL_SHOW")
    MH.OnEvent(nil, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
    mf17:Show()
    advanceTimers(0.02)
    eq(MH.itemPickerPanel:IsShown(), true, "17.8 Non-Mail interaction hide while MailFrame unshown does not abort recovery")
    eq(MH.presetsPanel:IsShown(), true, "17.8 Presets panel recovers after non-Mail interaction hide")

    -- 17.9 Combat MailFrame:OnHide clears pendingMount and PLAYER_REGEN_ENABLED listener cleanly
    MH.OnEvent(nil, "MAIL_CLOSED")
    local origCombatFn = _G.InCombatLockdown
    local combatState = true
    _G.InCombatLockdown = function() return combatState end
    mf17._shown = true
    MH.OnEvent(nil, "MAIL_SHOW")
    mf17:Hide()
    combatState = false
    MH.OnEvent(nil, "PLAYER_REGEN_ENABLED")
    eq(MH.frame._events["PLAYER_REGEN_ENABLED"], nil, "17.9 PLAYER_REGEN_ENABLED unregisters cleanly after combat close")
    _G.InCombatLockdown = origCombatFn

    -- Restore globals cleanly
    host.ResolveEconKey = savedResolveEcon
    host.Theme.SetGradientFill = savedSetGrad
    host.Theme.RegisterWidget = savedRegWidget
    _G.MailFrame = savedMF
    _G.InboxFrame = savedIF
    _G.SendMailFrame = savedSF
    _G.OpenMailFrame = savedOF
    _G.MailFrameTab1 = savedTab1
    _G.MailFrameTab2 = savedTab2
    _G.MailFrameTab_OnClick = savedTabClick
    _G.hooksecurefunc = savedHookSecure
    _G.GetInboxNumItems = savedGetNum
    _G.GetInboxHeaderInfo = savedGetHdr
    _G.GetInboxInvoiceInfo = savedGetInv
    _G.GetInboxItem = savedGetItem
    _G.GetInboxItemLink = savedGetLink
    _G.TakeInboxItem = savedTakeItem
    _G.AutoLootMailItem = savedAutoLoot
    _G.C_Container = savedCont
    _G.C_Item = savedCItem
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttach
    _G.MerchantMasterDB.mailPresets = savedMailPresets
    MH.itemPickerPanel = savedPicker
    MH.presetsPanel = savedPresets
    MH.openMailBtn = savedOpenBtn
    MH.inboxQuickStrip = savedStrip
end

-- Section 18: Two-phase AH gold deletion & new mail arrival never double-count lootedCopper
do
    local savedMF = _G.MailFrame
    local savedIF = _G.InboxFrame
    local savedSF = _G.SendMailFrame
    local savedOF = _G.OpenMailFrame
    local savedMoney = _G.GetMoney
    local savedGetNum = _G.GetInboxNumItems
    local savedGetHdr = _G.GetInboxHeaderInfo
    local savedGetInv = _G.GetInboxInvoiceInfo
    local savedGetItem = _G.GetInboxItem
    local savedGetLink = _G.GetInboxItemLink
    local savedTakeItem = _G.TakeInboxItem
    local savedTakeMoney = _G.TakeInboxMoney
    local savedAutoLoot = _G.AutoLootMailItem
    local savedCont = _G.C_Container
    local savedCItem = _G.C_Item
    local savedAttach = _G.ATTACHMENTS_MAX_RECEIVE

    local box = {}
    local playerCash = 500000
    local dynamicCash = true
    local inFlightTake = nil
    local pendingEmptySlot = nil

    _G.ATTACHMENTS_MAX_RECEIVE = 12
    _G.MailFrame = { IsShown = function() return true end }
    _G.InboxFrame = { IsShown = function() return true end }
    _G.SendMailFrame = { IsShown = function() return false end }
    _G.OpenMailFrame = { IsShown = function() return false end }
    _G.GetMoney = function() return playerCash end
    _G.GetInboxNumItems = function() return #box, #box end
    _G.GetInboxHeaderInfo = function(i)
        local m = box[i]
        if not m then return end
        return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 30, 0, true, false, false, true, false
    end
    _G.GetInboxInvoiceInfo = function(i)
        local m = box[i]
        return m and m.invoiceType or nil
    end
    _G.GetInboxItem = function() return nil end
    _G.GetInboxItemLink = function() return nil end
    _G.TakeInboxItem = function() end
    _G.AutoLootMailItem = function() end
    _G.TakeInboxMoney = function(i)
        inFlightTake = i
    end
    _G.C_Container = {
        GetContainerNumFreeSlots = function(bag) return (bag == 0) and 16 or 0, 0 end,
    }
    _G.C_Item = { GetItemInfoInstant = function() return nil end }

    local function runTwoPhaseCase(mode, useDynamicMoney, injectArrivalAtStep)
        box = {}
        for i = 1, 10 do
            box[i] = {
                sender = "Auction House",
                subject = "Auction successful: Crafter Alpha",
                invoiceType = "seller",
                money = 21000,
                cod = 0,
            }
        end
        playerCash = 500000
        dynamicCash = useDynamicMoney
        inFlightTake = nil
        pendingEmptySlot = nil

        MH.OnEvent(nil, "MAIL_SHOW")
        if mode == "gold_only" then
            MH.StartGoldFetch()
        else
            MH.Start("all")
        end

        local arrived = false
        local guard = 0
        while MH.IsActive() and guard < 80 do
            guard = guard + 1
            if injectArrivalAtStep and (not arrived) and guard == injectArrivalAtStep and inFlightTake ~= nil then
                arrived = true
                -- New mail arrives at bottom (index 1) BEFORE in-flight TakeInboxMoney finishes;
                -- wait: AH mail also shifts existing slots up by 1, OR test slot-10 stays identical after Phase 2 delete + new mail!
                -- Add new mail at end (index #box + 1) while inFlightTake stays untouched at same index!
                box[#box + 1] = {
                    sender = "Auction House",
                    subject = "Auction successful: Late Sale",
                    invoiceType = "seller",
                    money = 21000,
                    cod = 0,
                }
                MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
            elseif pendingEmptySlot ~= nil then
                -- Phase 2: server deletes emptied mail BEFORE the next in-flight TakeInboxMoney completes
                local delIdx = pendingEmptySlot
                pendingEmptySlot = nil
                table.remove(box, delIdx)
                MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
            elseif inFlightTake ~= nil then
                -- Phase 1: server zeroes money on mail (mail briefly remains empty) and credits money
                local idx = inFlightTake
                inFlightTake = nil
                local m = box[idx]
                if m and (m.money or 0) > 0 then
                    if dynamicCash then
                        playerCash = playerCash + m.money
                    end
                    m.money = 0
                    pendingEmptySlot = idx
                end
                MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
            else
                break
            end
        end
        local snap = MH.GetState()
        local out = {
            active = snap.active,
            lootedCopper = snap.lootedCopper,
            lootedCount = snap.lootedCount,
            skippedBlocked = snap.skippedBlocked,
            statusText = snap.statusText,
            rem = #box,
        }
        MH.OnEvent(nil, "MAIL_CLOSED")
        return out
    end

    local cDynGold = runTwoPhaseCase("gold_only", true)
    eq(cDynGold.active, false, "18.1a Two-phase gold_only (dynamic GetMoney) finishes")
    eq(cDynGold.lootedCopper, 210000, "18.1b Exact 21g 00s (210,000c) collected, zero double-count (got " .. tostring(cDynGold.lootedCopper) .. ")")
    eq(cDynGold.lootedCount, 10, "18.1c Exact 10 mails counted (got " .. tostring(cDynGold.lootedCount) .. ")")
    eq(cDynGold.skippedBlocked, 0, "18.1d No phantom retries/skips across two-phase deletes")
    eq(cDynGold.statusText, "Collected 21g 00s (10 mails)", "18.1e Status displays 'Collected 21g 00s (10 mails)' (got '" .. tostring(cDynGold.statusText) .. "')")

    local cStatGold = runTwoPhaseCase("gold_only", false)
    eq(cStatGold.lootedCopper, 210000, "18.2a Static GetMoney two-phase gold_only collects exact 210,000c (got " .. tostring(cStatGold.lootedCopper) .. ")")
    eq(cStatGold.lootedCount, 10, "18.2b Static GetMoney gold_only counts exact 10 mails")
    eq(cStatGold.skippedBlocked, 0, "18.2c Static GetMoney gold_only skips 0")

    local cDynAll = runTwoPhaseCase("all", true)
    eq(cDynAll.lootedCopper, 210000, "18.3a Collect All ('all') two-phase collects exact 210,000c (got " .. tostring(cDynAll.lootedCopper) .. ")")
    eq(cDynAll.lootedCount, 10, "18.3b Collect All ('all') counts exact 10 mails")
    eq(cDynAll.skippedBlocked, 0, "18.3c Collect All ('all') skips 0")

    local cArr = runTwoPhaseCase("gold_only", true, 3)
    eq(cArr.lootedCopper, 231000, "18.4a New mail arrival mid-take collects exact 11*21,000=231,000c with zero double-count (got " .. tostring(cArr.lootedCopper) .. ")")
    eq(cArr.lootedCount, 11, "18.4b New mail arrival mid-take counts exact 11 mails")
    eq(cArr.skippedBlocked, 0, "18.4c New mail arrival mid-take skips 0")

    _G.MailFrame = savedMF
    _G.InboxFrame = savedIF
    _G.SendMailFrame = savedSF
    _G.OpenMailFrame = savedOF
    _G.GetMoney = savedMoney
    _G.GetInboxNumItems = savedGetNum
    _G.GetInboxHeaderInfo = savedGetHdr
    _G.GetInboxInvoiceInfo = savedGetInv
    _G.GetInboxItem = savedGetItem
    _G.GetInboxItemLink = savedGetLink
    _G.TakeInboxItem = savedTakeItem
    _G.TakeInboxMoney = savedTakeMoney
    _G.AutoLootMailItem = savedAutoLoot
    _G.C_Container = savedCont
    _G.C_Item = savedCItem
    _G.ATTACHMENTS_MAX_RECEIVE = savedAttach
end

-- =========================================================================
-- 19. Writ Dump Preset Role, Bag Scanner, Max-7 Auto-Attach & Safety Guards
-- =========================================================================
do
    local savedMF = _G.MailFrame
    local savedIF = _G.InboxFrame
    local savedSF = _G.SendMailFrame
    local savedTab2 = _G.MailFrameTab2
    local savedNameBox = _G.SendMailNameEditBox
    local savedSubjBox = _G.SendMailSubjectEditBox
    local savedBodyBox = _G.SendMailBodyEditBox
    local savedSendBtn = _G.SendMailMailButton
    local savedCanSend = _G.SendMailFrame_CanSend
    local savedGetSendItem = _G.GetSendMailItem
    local savedGetSendLink = _G.GetSendMailItemLink
    local savedGetSendPrice = _G.GetSendMailPrice
    local savedSendMail = _G.SendMail
    local savedClickSend = _G.ClickSendMailItemButton
    local savedUseItem = _G.UseContainerItem
    local savedCursorHas = _G.CursorHasItem
    local savedClearCursor = _G.ClearCursor
    local savedGetMoney = _G.GetMoney
    local savedInCombat = _G.InCombatLockdown
    local savedCont = _G.C_Container
    local savedCItem = _G.C_Item
    local savedNumBags = _G.NUM_BAG_SLOTS
    local savedMaxSend = _G.ATTACHMENTS_MAX_SEND
    local savedGetPlayer = host.GetPlayerFullName
    local savedGetRealm = _G.GetRealmName
    local savedWritMap = host.WRIT_BY_ITEM_ID
    local savedMailPresets = _G.MerchantMasterDB.mailPresets
    local savedPresetsPanel = MH.presetsPanel
    local savedItemPicker = MH.itemPickerPanel
    local savedWritDumpBar = MH.writDumpBar
    local savedTab1 = _G.MailFrameTab1
    local savedPopups = _G.StaticPopupDialogs
    local savedPopupShow = _G.StaticPopup_Show
    local savedPopupHide = _G.StaticPopup_Hide

    _G.StaticPopupDialogs = _G.StaticPopupDialogs or {}
    local shownPopups = {}
    _G.StaticPopup_Show = function(which, a1)
        shownPopups[#shownPopups + 1] = { which = which, arg1 = a1 }
    end
    _G.StaticPopup_Hide = function() end
    _G.MerchantMasterDB.mailPresets = nil
    _G.GetRealmName = function() return "Forever" end
    host.GetPlayerFullName = function() return "TestSender" end
    host.WRIT_BY_ITEM_ID = {
        [264011] = { itemID = 264011, name = "Craftsman's Writ: Elixir of Ogre's Strength" },
        [264027] = { itemID = 264027, name = "Craftsman's Writ: Big Bronze Knife" },
    }

    -- Role definition + IsWritItem + Auto Send default checks
    eq(MH.WRIT_DUMP_MAX_ATTACH, 7, "19.1 WRIT_DUMP_MAX_ATTACH defaults to 7")
    eq(MH.IsWritDumpAutoSend(), true, "19.1b Auto Send defaults to true")
    check(MH.IsWritItem(264011, nil) == true, "19.2a IsWritItem matches catalog WRIT_BY_ITEM_ID")
    check(MH.IsWritItem(999001, "Craftsman's Writ: Runecloth Bag") == true, "19.2b IsWritItem matches 'Craftsman's Writ: ...' name fallback")
    check(MH.IsWritItem(248766, "Sealed Journeyman Writ") == true, "19.2c IsWritItem matches 'Sealed ... Writ' name fallback")
    check(MH.IsWritItem(13468, "Black Lotus") == false, "19.2d IsWritItem rejects non-writ items")

    local mailFrame = makeFrame("Frame", "MailFrame", nil)
    local inboxFrame = makeFrame("Frame", "InboxFrame", mailFrame)
    local sendFrame = makeFrame("Frame", "SendMailFrame", mailFrame)
    inboxFrame:Show()
    sendFrame:Hide()
    local tab1 = makeFrame("Button", "MailFrameTab1", mailFrame)
    tab1:SetScript("OnClick", function()
        sendFrame:Hide()
        inboxFrame:Show()
        if MH.RefreshPresetsUI then MH.RefreshPresetsUI() end
    end)
    local tab2 = makeFrame("Button", "MailFrameTab2", mailFrame)
    tab2:SetScript("OnClick", function()
        inboxFrame:Hide()
        sendFrame:Show()
        if MH.RefreshPresetsUI then MH.RefreshPresetsUI({ skipItemPicker = true }) end
    end)

    local nameBox = makeFrame("EditBox", "SendMailNameEditBox", sendFrame)
    local origNameSetText = nameBox.SetText
    nameBox.SetText = function(self, t)
        origNameSetText(self, t)
        if self._scripts.OnTextChanged then
            self._scripts.OnTextChanged(self, false)
        end
    end
    local subjBox = makeFrame("EditBox", "SendMailSubjectEditBox", sendFrame)
    local bodyBox = makeFrame("EditBox", "SendMailBodyEditBox", sendFrame)
    local sendBtn = makeFrame("Button", "SendMailMailButton", sendFrame)
    local sentMails = {}
    sendBtn:SetScript("OnClick", function()
        if _G.SendMail then
            _G.SendMail(nameBox:GetText(), subjBox:GetText(), bodyBox:GetText())
        end
    end)

    local bags = {
        [0] = {
            [1] = { itemID = 264011, hyperlink = "|Hitem:264011::::::::|h[Craftsman's Writ: Elixir of Ogre's Strength]|h", stackCount = 1, isBound = false, isLocked = false },
            [2] = { itemID = 264011, hyperlink = "|Hitem:264011::::::::|h[Craftsman's Writ: Elixir of Ogre's Strength]|h", stackCount = 1, isBound = true,  isLocked = false }, -- soulbound -> skipped
            [3] = { itemID = 13468,  hyperlink = "|Hitem:13468::::::::|h[Black Lotus]|h", stackCount = 5, isBound = false, isLocked = false },
            [4] = { itemID = 264027, hyperlink = "|Hitem:264027::::::::|h[Craftsman's Writ: Big Bronze Knife]|h", stackCount = 1, isBound = false, isLocked = true }, -- locked -> skipped
            [5] = { itemID = 264027, hyperlink = "|Hitem:264027::::::::|h[Craftsman's Writ: Big Bronze Knife]|h", stackCount = 1, isBound = false, isLocked = false },
            [6] = { itemID = 248766, hyperlink = "|Hitem:248766::::::::|h[Sealed Journeyman Writ]|h", itemName = "Sealed Journeyman Writ", stackCount = 1, isBound = false, isLocked = false },
            [7] = { itemID = 264011, hyperlink = "|Hitem:264011::::::::|h[Craftsman's Writ: Elixir of Ogre's Strength]|h", stackCount = 1, isBound = false, isLocked = false },
            [8] = { itemID = 264011, hyperlink = "|Hitem:264011::::::::|h[Craftsman's Writ: Elixir of Ogre's Strength]|h", stackCount = 1, isBound = false, isLocked = false },
        },
        [1] = {
            [1] = { itemID = 264011, stackCount = 1, isBound = false, isLocked = false },
            [2] = { itemID = 264027, stackCount = 1, isBound = false, isLocked = false },
            [3] = { itemID = 264011, stackCount = 1, isBound = false, isLocked = false },
            [4] = { itemID = 264027, stackCount = 1, isBound = false, isLocked = false },
            [5] = { itemID = 264011, stackCount = 1, isBound = false, isLocked = false },
        },
    }

    local sendSlots = {}
    local cursorItem = nil
    local useContainerCalls = 0
    local canSendCalls = 0
    local playerCopper = 50000
    local inCombatFlag = false

    _G.NUM_BAG_SLOTS = 1
    _G.ATTACHMENTS_MAX_SEND = 12
    _G.InCombatLockdown = function() return inCombatFlag end
    _G.GetMoney = function() return playerCopper end
    _G.GetSendMailPrice = function()
        local cnt = 0
        for s = 1, 12 do if sendSlots[s] then cnt = cnt + 1 end end
        return math.max(30, cnt * 30)
    end
    _G.SendMailFrame_CanSend = function() canSendCalls = canSendCalls + 1 end
    _G.GetSendMailItem = function(slot)
        local it = sendSlots[slot]
        if not it then return nil end
        return it.itemName or "Craftsman's Writ", it.itemID, 134939, it.stackCount or 1
    end
    _G.GetSendMailItemLink = function(slot)
        local it = sendSlots[slot]
        return it and it.hyperlink or nil
    end
    _G.UseContainerItem = function() useContainerCalls = useContainerCalls + 1 end
    _G.CursorHasItem = function() return cursorItem ~= nil end
    _G.ClearCursor = function() cursorItem = nil end
    _G.ClickSendMailItemButton = function(slot)
        if cursorItem and not sendSlots[slot] then
            local srcBag = bags[cursorItem.bag]
            sendSlots[slot] = cursorItem.info
            srcBag[cursorItem.slot] = nil
            cursorItem = nil
        end
    end
    _G.C_Container = {
        GetContainerNumSlots = function(b) return b == 0 and 8 or (b == 1 and 5 or 0) end,
        GetContainerItemInfo = function(b, s) return bags[b] and bags[b][s] or nil end,
        PickupContainerItem = function(b, s)
            local info = bags[b] and bags[b][s]
            if info then cursorItem = { bag = b, slot = s, info = info } end
        end,
    }
    _G.SendMail = function(recip, subj, body)
        local attached = {}
        for s = 1, 12 do
            if sendSlots[s] then attached[#attached + 1] = { slot = s, id = sendSlots[s].itemID } end
        end
        sentMails[#sentMails + 1] = { recipient = recip, subject = subj, body = body, attached = attached }
        sendSlots = {}
        subjBox:SetText("")
    end

    _G.MailFrame = mailFrame
    _G.InboxFrame = inboxFrame
    _G.SendMailFrame = sendFrame
    _G.MailFrameTab1 = tab1
    _G.MailFrameTab2 = tab2
    _G.SendMailNameEditBox = nameBox
    _G.SendMailSubjectEditBox = subjBox
    _G.SendMailBodyEditBox = bodyBox
    _G.SendMailMailButton = sendBtn
    MH.presetsPanel = nil
    MH.itemPickerPanel = nil
    MH.writDumpBar = nil

    -- ScanBagWrits finds exact 10 mailable writs (skipping locked, soulbound, and Black Lotus)
    local scanned = MH.ScanBagWrits()
    eq(#scanned, 10, "19.3 ScanBagWrits collects 10 mailable writs and skips soulbound/locked/non-writ items")

    -- Preset configuration + zero popup on Writ Dump recipient
    MH.SetPresetCharacter("bank", "Goldbank")
    eq(MH.SetPresetCharacter("writDump", "WritBanker-Forever"), "WritBanker", "19.4a writDump normalizes realm suffix")
    eq(MH.IsSavedMailRecipient("WritBanker"), true, "19.4b Writ Dump character is recognized as a saved recipient")

    -- Open MailFrame (Inbox view initially): top bar shown, Writ Dump bar stays hidden until Writ Dump recipient is selected in Send Mail
    MH.OnEvent(nil, "MAIL_SHOW")
    check(MH.itemPickerPanel and MH.itemPickerPanel:IsShown() and MH.itemPickerPanel:GetHeight() > 56,
        "19.5a Inbox picker is shown on top")
    check(not (MH.presetsPanel and MH.presetsPanel.writDumpBtn),
        "19.5b Presets panel no longer embeds writDumpBtn")
    check(MH.writDumpBar ~= nil and (not MH.writDumpBar:IsShown()),
        "19.5c Separate writDumpBar stays hidden on Inbox")

    -- Switch to Send Mail with blank recipient and non-WritDump recipient ("Goldbank"): 56px top bar stays on top, writDumpBar stays hidden!
    tab2:Click()
    check(sendFrame:IsShown() and MH.itemPickerPanel:IsShown() and MH.itemPickerPanel:GetHeight() == 56,
        "19.5d Send Mail keeps 56px Mail Items + Recipients bar visible on top")
    check(MH.writDumpBar and (not MH.writDumpBar:IsShown()),
        "19.5d2 Blank recipient on Send Mail hides writDumpBar")
    nameBox:SetText("Goldbank")
    check(MH.writDumpBar and (not MH.writDumpBar:IsShown()),
        "19.5e Non-WritDump recipient (Goldbank) keeps writDumpBar hidden")

    -- Selecting the Writ Dump recipient reveals separate writDumpBar docked underneath presetsPanel!
    nameBox:SetText("WritBanker-Forever")
    check(MH.writDumpBar and MH.writDumpBar:IsShown() and MH.writDumpBar.writDumpBtn:IsShown() and MH.writDumpBar.writDumpAutoSendCheck:IsShown(),
        "19.5f Selecting Writ Dump recipient shows docked writDumpBar with Writ Dump button and Auto Send toggle")
    local dumpPt = MH.writDumpBar and MH.writDumpBar._points and MH.writDumpBar._points[1]
    check(dumpPt and dumpPt[1] == "TOPLEFT" and dumpPt[2] == MH.presetsPanel and dumpPt[3] == "BOTTOMLEFT" and dumpPt[4] == 0 and dumpPt[5] == -MH.DOCK_GAP_Y,
        "19.5f2 writDumpBar anchors directly underneath MH.presetsPanel")
    eq(MH.writDumpBar.writDumpBtn:GetText(), "Writ Dump (10)", "19.5g Writ Dump button displays bag count 'Writ Dump (10)'")
    eq(MH.writDumpBar.writDumpAutoSendCheck:GetChecked(), true, "19.5h Auto Send checkbox starts checked (true)")

    -- Clicking Items tab on top bar from Send Mail switches cleanly back to Inbox, then tab2 returns with WritBanker still ready
    MH.itemPickerPanel.tabItemsBtn:Click()
    check(inboxFrame:IsShown() and (not sendFrame:IsShown()), "19.5i Clicking Items tab in persistent top bar returns to Inbox")
    check((not MH.writDumpBar:IsShown()) and MH.itemPickerPanel:GetHeight() > 56,
        "19.5j Switching back to Inbox hides writDumpBar and expands Mail Items")
    tab2:Click()
    check(sendFrame:IsShown() and MH.writDumpBar:IsShown(), "19.5k Switching back to Send Mail restores docked writDumpBar below presetsPanel")

    -- Turn Auto Send OFF -> clicking Writ Dump attaches 7 writs + sets subject WITHOUT sending!
    MH.writDumpBar.writDumpAutoSendCheck:Click()
    eq(MH.IsWritDumpAutoSend(), false, "19.6a Unchecking Auto Send toggle persists writDumpAutoSend=false")
    MH.writDumpBar.writDumpBtn:Click()
    eq(#sentMails, 0, "19.6b Auto Send OFF does NOT send the mail automatically")
    eq(nameBox:GetText(), "WritBanker", "19.6c Recipient filled cleanly to WritBanker")
    eq(subjBox:GetText(), "Writ Dump", "19.6d Blank subject auto-filled to 'Writ Dump'")
    eq(useContainerCalls, 0, "19.6e Writ Dump NEVER calls UseContainerItem (zero accidental quest triggers)")
    eq(#shownPopups, 0, "19.6f Zero unsaved recipient popup shown")
    local stagedCnt = 0
    for s = 1, 12 do if sendSlots[s] then stagedCnt = stagedCnt + 1 end end
    eq(stagedCnt, 7, "19.6g Auto Send OFF staged strictly 7 writs into Send Mail")
    eq(#MH.ScanBagWrits(), 3, "19.6h 3 writs remain in bags after staging 7")
    check((MH.presetsPanel.statusFs:GetText() or ""):find("Staged 7 for WritBanker (3 left)", 1, true) ~= nil,
        "19.6i Status pill reports staged writs without sending")

    -- Turn Auto Send back ON -> clicking Writ Dump immediately sends those 7 staged writs, then batch 2 sends remaining 3!
    MH.writDumpBar.writDumpAutoSendCheck:Click()
    eq(MH.IsWritDumpAutoSend(), true, "19.6j Re-checking Auto Send toggle persists writDumpAutoSend=true")
    MH.writDumpBar.writDumpBtn:Click()
    eq(#sentMails, 1, "19.6k Auto Send ON sends the 7 staged writs immediately")
    eq(#sentMails[1].attached, 7, "19.6l Sent mail contains all 7 attached writs")
    eq(MH.writDumpBar.writDumpBtn:GetText(), "Sending...", "19.6m Button shows Sending... while in flight")

    -- Server confirms batch 1 send -> unlocks & updates count to Writ Dump (3), then click sends remaining 3!
    MH.OnEvent(nil, "MAIL_SEND_SUCCESS")
    eq(MH.writDumpBar.writDumpBtn:GetText(), "Writ Dump (3)", "19.7a MAIL_SEND_SUCCESS refreshes button to Writ Dump (3)")
    MH.writDumpBar.writDumpBtn:Click()
    eq(#sentMails, 2, "19.7b Clicking Send Mail Writ Dump button sends batch 2")
    eq(#sentMails[2].attached, 3, "19.7c Batch 2 attaches remaining 3 writs")
    eq(#MH.ScanBagWrits(), 0, "19.7d All 10 mailable writs dumped (0 remaining)")
    MH.OnEvent(nil, "MAIL_SEND_SUCCESS")
    eq(MH.writDumpBar.writDumpBtn:GetText(), "Writ Dump (0)", "19.7e Button updates to Writ Dump (0)")

    -- Switching recipient away from Writ Dump hides writDumpBar immediately
    nameBox:SetText("Goldbank")
    check(not MH.writDumpBar:IsShown(),
        "19.7f Switching recipient away from Writ Dump hides writDumpBar")
    nameBox:SetText("WritBanker")
    check(MH.writDumpBar:IsShown() and MH.writDumpBar.writDumpBtn:IsShown() and MH.writDumpBar.writDumpAutoSendCheck:IsShown(),
        "19.7g Switching back to WritBanker reveals writDumpBar underneath presetsPanel again")

    -- Clicking WritDump with 0 writs left cleanly returns no_writs and sends 0 extra mails
    local okEmpty, errEmpty = MH.WritDump()
    eq(okEmpty, false, "19.8a WritDump returns false when no mailable writs remain")
    eq(errEmpty, "no_writs", "19.8b WritDump reason is no_writs")
    eq(#sentMails, 2, "19.8c Zero extra mails sent when no writs remain")

    -- Guard: Non-writ attachment already in Send Mail blocks dump safely
    bags[1][1] = { itemID = 264011, stackCount = 1, isBound = false, isLocked = false }
    sendSlots[1] = { itemID = 13468, itemName = "Black Lotus", stackCount = 1 }
    local okNonW, errNonW = MH.WritDump()
    eq(okNonW, false, "19.9a Non-writ attachment blocks WritDump")
    eq(errNonW, "non_writ_attached", "19.9b Reason is non_writ_attached")
    sendSlots = {}

    -- Guard: Insufficient postage blocks send cleanly
    playerCopper = 10
    local okPost, errPost = MH.WritDump()
    eq(okPost, false, "19.10a Low copper blocks WritDump before sending")
    eq(errPost, "no_postage", "19.10b Reason is no_postage")
    sendSlots = {}
    playerCopper = 50000

    -- Guard: InCombatLockdown blocks WritDump
    inCombatFlag = true
    local okCbt, errCbt = MH.WritDump()
    eq(okCbt, false, "19.11a Combat blocks WritDump")
    eq(errCbt, "combat", "19.11b Reason is combat")
    inCombatFlag = false

    -- Guard: Self recipient blocked
    MH.SetPresetCharacter("writDump", "TestSender")
    local okSelf, errSelf = MH.WritDump()
    eq(okSelf, false, "19.12a Self recipient blocks WritDump")
    eq(errSelf, "self_recipient", "19.12b Reason is self_recipient")

    -- Guard: Unconfigured writDump returns no_recipient
    MH.SetPresetCharacter("writDump", "")
    local okNoR, errNoR = MH.WritDump()
    eq(okNoR, false, "19.13a Missing writDump target returns false")
    eq(errNoR, "no_recipient", "19.13b Reason is no_recipient")

    -- Guard: Cursor still holds item after ClickSendMailItemButton -> clears cursor and aborts safely
    bags[1][1] = { itemID = 264011, stackCount = 1, isBound = false, isLocked = false }
    MH.SetPresetCharacter("writDump", "WritBanker")
    local origClickSend = _G.ClickSendMailItemButton
    _G.ClickSendMailItemButton = function() end -- drop fails, cursorItem stays non-nil
    local okFailAtt, errFailAtt = MH.WritDump()
    eq(okFailAtt, false, "19.14a Failed attach aborts WritDump safely")
    eq(errFailAtt, "attach_failed", "19.14b Reason is attach_failed")
    eq(cursorItem, nil, "19.14c Cursor cleared on attach failure")
    _G.ClickSendMailItemButton = origClickSend

    MH.OnEvent(nil, "MAIL_CLOSED")

    -- Restore globals cleanly
    _G.MailFrame = savedMF
    _G.InboxFrame = savedIF
    _G.SendMailFrame = savedSF
    _G.MailFrameTab2 = savedTab2
    _G.SendMailNameEditBox = savedNameBox
    _G.SendMailSubjectEditBox = savedSubjBox
    _G.SendMailBodyEditBox = savedBodyBox
    _G.SendMailMailButton = savedSendBtn
    _G.SendMailFrame_CanSend = savedCanSend
    _G.GetSendMailItem = savedGetSendItem
    _G.GetSendMailItemLink = savedGetSendLink
    _G.GetSendMailPrice = savedGetSendPrice
    _G.SendMail = savedSendMail
    _G.ClickSendMailItemButton = savedClickSend
    _G.UseContainerItem = savedUseItem
    _G.CursorHasItem = savedCursorHas
    _G.ClearCursor = savedClearCursor
    _G.GetMoney = savedGetMoney
    _G.InCombatLockdown = savedInCombat
    _G.C_Container = savedCont
    _G.C_Item = savedCItem
    _G.NUM_BAG_SLOTS = savedNumBags
    _G.ATTACHMENTS_MAX_SEND = savedMaxSend
    host.GetPlayerFullName = savedGetPlayer
    _G.GetRealmName = savedGetRealm
    host.WRIT_BY_ITEM_ID = savedWritMap
    _G.MerchantMasterDB.mailPresets = savedMailPresets
    MH.presetsPanel = savedPresetsPanel
    MH.itemPickerPanel = savedItemPicker
    MH.writDumpBar = savedWritDumpBar
    _G.MailFrameTab1 = savedTab1
    _G.StaticPopupDialogs = savedPopups
    _G.StaticPopup_Show = savedPopupShow
    _G.StaticPopup_Hide = savedPopupHide
end

-- 20. Phase-1 AH-022 Regressions: WritDump autoSend=false ternary, CanSend order, MAIL_FAILED/missing-API false-success, hybrid double-count, PauseMailCollect, Crate guardrail
do
    -- Guardrail: Sealed Waylaid Crates (248765..248772) must NEVER match IsWritItem or ns.WRIT_BY_ITEM_ID
    for _, crateID in ipairs({ 248765, 248766, 248767, 248770, 248771, 248772 }) do
        check(not (host.WRIT_BY_ITEM_ID and host.WRIT_BY_ITEM_ID[crateID]),
            "AH-022 Guardrail: Sealed Waylaid Crate " .. tostring(crateID) .. " is NOT in WRIT_BY_ITEM_ID")
        eq(MH.IsWritItem(crateID, "Sealed Waylaid Crate"), false,
            "AH-022 Guardrail: IsWritItem rejects Sealed Waylaid Crate " .. tostring(crateID))
    end

    -- (a)+(b) WritDump({ autoSend = false }) overrides writDumpAutoSend=true; SendMailFrame_CanSend runs AFTER subject set; MAIL_FAILED & missing send API fail cleanly
    local savedMF, savedSF, savedTab2 = _G.MailFrame, _G.SendMailFrame, _G.MailFrameTab2
    local savedNameBox, savedSubjBox, savedBodyBox, savedSendBtn = _G.SendMailNameEditBox, _G.SendMailSubjectEditBox, _G.SendMailBodyEditBox, _G.SendMailMailButton
    local savedCanSend, savedGetSendItem, savedGetSendLink, savedGetSendPrice = _G.SendMailFrame_CanSend, _G.GetSendMailItem, _G.GetSendMailItemLink, _G.GetSendMailPrice
    local savedSendMail, savedClickSend, savedCursorHas, savedClearCursor = _G.SendMail, _G.ClickSendMailItemButton, _G.CursorHasItem, _G.ClearCursor
    local savedGetMoney, savedInCombat, savedCont, savedNumBags, savedMaxSend = _G.GetMoney, _G.InCombatLockdown, _G.C_Container, _G.NUM_BAG_SLOTS, _G.ATTACHMENTS_MAX_SEND
    local savedGetPlayer, savedGetRealm, savedWritMap, savedPresets = host.GetPlayerFullName, _G.GetRealmName, host.WRIT_BY_ITEM_ID, _G.MerchantMasterDB.mailPresets

    _G.MerchantMasterDB.mailPresets = nil
    _G.GetRealmName = function() return "Forever" end
    host.GetPlayerFullName = function() return "TestSender22" end
    host.WRIT_BY_ITEM_ID = { [264011] = { itemID = 264011, name = "Craftsman's Writ: Elixir" } }
    MH.SetPresetCharacter("writDump", "WritAlt")
    MH.SetWritDumpAutoSend(true)

    local mf22 = makeFrame("Frame", "MailFrame22", nil); mf22:Show()
    local sf22 = makeFrame("Frame", "SendMailFrame22", mf22); sf22:Show()
    local nb22 = makeFrame("EditBox", "SendMailName22", sf22)
    local sb22 = makeFrame("EditBox", "SendMailSubj22", sf22)
    local bb22 = makeFrame("EditBox", "SendMailBody22", sf22)
    local btn22 = makeFrame("Button", "SendMailBtn22", sf22)
    local sendSlots22, cursor22, sentCount22 = {}, nil, 0
    local bags22 = {
        [0] = {
            [1] = { itemID = 264011, stackCount = 1, isBound = false, isLocked = false },
            [2] = { itemID = 264011, stackCount = 1, isBound = false, isLocked = false },
        },
    }
    local canSendSawSubject = false
    _G.SendMailFrame_CanSend = function()
        if sb22:GetText() == "Writ Dump" then canSendSawSubject = true end
    end
    _G.GetSendMailItem = function(s)
        local it = sendSlots22[s]
        if not it then return nil end
        return it.itemName or "Craftsman's Writ", it.itemID, 134939, it.stackCount or 1
    end
    _G.GetSendMailItemLink = function(s) return sendSlots22[s] and "|Hitem:264011::::::::|h[Writ]|h" or nil end
    _G.GetSendMailPrice = function() return 30 end
    _G.GetMoney = function() return 50000 end
    _G.InCombatLockdown = function() return false end
    _G.CursorHasItem = function() return cursor22 ~= nil end
    _G.ClearCursor = function() cursor22 = nil end
    _G.NUM_BAG_SLOTS = 0
    _G.ATTACHMENTS_MAX_SEND = 12
    _G.C_Container = {
        GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end,
        GetContainerItemInfo = function(b, s) return bags22[b] and bags22[b][s] or nil end,
        PickupContainerItem = function(b, s)
            if bags22[b] and bags22[b][s] then cursor22 = { b = b, s = s, info = bags22[b][s] } end
        end,
    }
    _G.ClickSendMailItemButton = function(s)
        if cursor22 and not sendSlots22[s] then
            sendSlots22[s] = cursor22.info
            bags22[cursor22.b][cursor22.s] = nil
            cursor22 = nil
        end
    end
    local sendBehavior = "normal"
    _G.SendMail = function()
        if sendBehavior == "fail" then
            MH.OnEvent(nil, "MAIL_FAILED")
            return
        end
        sentCount22 = sentCount22 + 1
    end
    btn22:SetScript("OnClick", function()
        if _G.SendMail then _G.SendMail() end
    end)
    _G.MailFrame = mf22
    _G.SendMailFrame = sf22
    _G.MailFrameTab2 = makeFrame("Button", "Tab2_22", mf22)
    _G.SendMailNameEditBox = nb22
    _G.SendMailSubjectEditBox = sb22
    _G.SendMailBodyEditBox = bb22
    _G.SendMailMailButton = btn22

    -- Explicit autoSend = false must NOT send even when writDumpAutoSend == true!
    local okStg, resStg = MH.WritDump({ autoSend = false })
    eq(okStg, true, "AH-022a: WritDump({ autoSend = false }) succeeds in staging mode")
    eq(sentCount22, 0, "AH-022a: Explicit autoSend=false overrides writDumpAutoSend=true and sends 0 mails")
    eq(type(resStg) == "table" and resStg.autoSent, false, "AH-022a: Result marks autoSent=false")
    eq(canSendSawSubject, true, "AH-022b: SendMailFrame_CanSend() runs AFTER subjBox:SetText('Writ Dump')")

    -- Synchronous MAIL_FAILED inside SendMail must return false, "mail_failed" (never green false success)
    sendBehavior = "fail"
    local okFail, errFail = MH.WritDump({ autoSend = true })
    eq(okFail, false, "AH-022b: Synchronous MAIL_FAILED returns false")
    eq(errFail, "mail_failed", "AH-022b: Synchronous MAIL_FAILED returns 'mail_failed'")

    -- Missing SendMail & disabled/absent SendMailMailButton must return false, "send_api_missing"
    _G.SendMail = nil
    _G.SendMailMailButton = nil
    local okNoApi, errNoApi = MH.WritDump({ autoSend = true })
    eq(okNoApi, false, "AH-022b: Missing send API returns false")
    eq(errNoApi, "send_api_missing", "AH-022b: Missing send API returns 'send_api_missing'")

    -- (c) Hybrid mail (money + 2 items with 1 free bag slot): AutoLootMailItem then TakeInboxMoney counts lootedCount == 1 (not 2)
    local savedGetNum, savedGetHdr, savedGetInv, savedAutoLoot, savedTakeMoney, savedFree =
        _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxInvoiceInfo, _G.AutoLootMailItem, _G.TakeInboxMoney, MH.GetFreeBagSlots
    local savedOF = host.app and host.app.orderFlow
    local pauseCalls, stopCollectCalls = 0, 0
    host.app = host.app or {}
    host.app.orderFlow = {
        PauseMailCollect = function() pauseCalls = pauseCalls + 1 end,
    }
    local hybridMail = { sender = "Friend", subject = "Hybrid Pack", money = 5000, itemCount = 2, daysLeft = 29 }
    local hybridFree = 1
    MH.GetFreeBagSlots = function() return hybridFree end
    _G.GetInboxNumItems = function() return 1, 1 end
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxHeaderInfo = function(idx)
        if idx ~= 1 then return nil end
        return nil, nil, hybridMail.sender, hybridMail.subject, hybridMail.money, 0, hybridMail.daysLeft, hybridMail.itemCount, false, false, false, true, false
    end
    _G.AutoLootMailItem = function()
        -- Partial bag loot: takes 1 stack, leaves 1 stack + 5000c money, fills last free bag slot
        hybridMail.itemCount = 1
        hybridFree = 0
    end
    _G.TakeInboxMoney = function()
        hybridMail.money = 0
    end
    MH.Start("all")
    eq(pauseCalls, 1, "AH-022d: MH.Start invokes OrderFlow.PauseMailCollect()")
    -- Step 1 took 1 item (waiting server), now fire MAIL_INBOX_UPDATE -> Step 2 takes money -> fire MAIL_INBOX_UPDATE -> done
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    MH.OnEvent(nil, "MAIL_INBOX_UPDATE")
    local st22 = MH.GetState()
    eq(st22.active, false, "AH-022c: Hybrid mail sequence finishes cleanly when bags full and gold taken")
    eq(st22.lootedCount, 1, "AH-022c: Hybrid mail counted once across AutoLootMailItem + TakeInboxMoney (got " .. tostring(st22.lootedCount) .. ")")
    eq(st22.lootedCopper, 5000, "AH-022c: Hybrid mail copper equals 5000c without double-counting")

    -- Fallback: OrderFlow without PauseMailCollect invokes StopCollectAll('mail_helper_active')
    host.app.orderFlow = {
        StopCollectAll = function(reason) if reason == "mail_helper_active" then stopCollectCalls = stopCollectCalls + 1 end end,
    }
    hybridMail.money = 100
    MH.Start("all")
    eq(stopCollectCalls, 1, "AH-022d: Fallback pauseOrderFlowMail invokes OrderFlow.StopCollectAll('mail_helper_active')")
    MH.Stop("user_stop")

    host.app.orderFlow = savedOF
    _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxInvoiceInfo, _G.AutoLootMailItem, _G.TakeInboxMoney, MH.GetFreeBagSlots =
        savedGetNum, savedGetHdr, savedGetInv, savedAutoLoot, savedTakeMoney, savedFree
    _G.MailFrame, _G.SendMailFrame, _G.MailFrameTab2 = savedMF, savedSF, savedTab2
    _G.SendMailNameEditBox, _G.SendMailSubjectEditBox, _G.SendMailBodyEditBox, _G.SendMailMailButton = savedNameBox, savedSubjBox, savedBodyBox, savedSendBtn
    _G.SendMailFrame_CanSend, _G.GetSendMailItem, _G.GetSendMailItemLink, _G.GetSendMailPrice = savedCanSend, savedGetSendItem, savedGetSendLink, savedGetSendPrice
    _G.SendMail, _G.ClickSendMailItemButton, _G.CursorHasItem, _G.ClearCursor = savedSendMail, savedClickSend, savedCursorHas, savedClearCursor
    _G.GetMoney, _G.InCombatLockdown, _G.C_Container, _G.NUM_BAG_SLOTS, _G.ATTACHMENTS_MAX_SEND = savedGetMoney, savedInCombat, savedCont, savedNumBags, savedMaxSend
    host.GetPlayerFullName, _G.GetRealmName, host.WRIT_BY_ITEM_ID, _G.MerchantMasterDB.mailPresets = savedGetPlayer, savedGetRealm, savedWritMap, savedPresets
end

-- ============================================================================
-- 21. AH-034: Coalesce MailHelper tab/recipient/writ scans & guard 1-page wheel ticks
-- ============================================================================
do
    local function hasPoint(widget, pt, relFrame, relPt, x, y)
        for _, p in ipairs((widget and widget._points) or {}) do
            if p[1] == pt and p[2] == relFrame and p[3] == relPt and p[4] == x and p[5] == y then
                return true
            end
        end
        return false
    end
    local savedMF, savedIF, savedSF, savedOF = _G.MailFrame, _G.InboxFrame, _G.SendMailFrame, _G.OpenMailFrame
    local savedTab1, savedTab2 = _G.MailFrameTab1, _G.MailFrameTab2
    local savedTabFn, savedOpenMailUpd = _G.MailFrameTab_OnClick, _G.OpenMail_Update
    local savedNameBox = _G.SendMailNameEditBox
    local savedCCont, savedNumBags = _G.C_Container, _G.NUM_BAG_SLOTS
    local savedGetNum, savedGetHdr, savedGetItem, savedGetLink =
        _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxItem, _G.GetInboxItemLink
    local savedPresets = _G.MerchantMasterDB.mailPresets
    local savedWritMap = host.WRIT_BY_ITEM_ID

    host.WRIT_BY_ITEM_ID = { [264011] = { itemID = 264011, name = "Craftsman's Writ: Elixir of Ogre's Strength" } }
    -- Guardrail: Sealed Waylaid Crate IDs 248765..248772 must NOT match IsWritItem by ID alone
    for _, crateId in ipairs({ 248765, 248766, 248767, 248770, 248771, 248772 }) do
        eq(MH.IsWritItem(crateId, nil), false, "AH-034 guardrail: Waylaid Crate ID " .. tostring(crateId) .. " is not a Writ")
    end

    _G.MerchantMasterDB.mailPresets = nil
    MH.SetPresetCharacter("bank", "Goldbank")
    MH.SetPresetCharacter("auction", "Auctionalt")
    MH.SetPresetCharacter("writDump", "WritBanker")

    local mf34 = makeFrame("Frame", "MailFrame34", nil)
    local if34 = makeFrame("Frame", "InboxFrame34", mf34)
    local sf34 = makeFrame("Frame", "SendMailFrame34", mf34)
    local of34 = makeFrame("Frame", "OpenMailFrame34", mf34)
    if34:Show(); sf34:Hide(); of34:Hide()
    local tab1_34 = makeFrame("Button", "MailFrameTab1_34", mf34)
    local tab2_34 = makeFrame("Button", "MailFrameTab2_34", mf34)
    local nb34 = makeFrame("EditBox", "SendMailNameEditBox34", sf34)
    local origNBSetText = nb34.SetText
    nb34.SetText = function(self, t)
        origNBSetText(self, t)
        if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, false) end
    end

    _G.MailFrameTab_OnClick = function(_, tabId)
        if tabId == 2 then
            if34:Hide()
            if if34._scripts.OnHide then if34._scripts.OnHide(if34) end
            sf34:Show()
            if sf34._scripts.OnShow then sf34._scripts.OnShow(sf34) end
        else
            sf34:Hide()
            if sf34._scripts.OnHide then sf34._scripts.OnHide(sf34) end
            if34:Show()
            if if34._scripts.OnShow then if34._scripts.OnShow(if34) end
        end
    end
    _G.OpenMail_Update = function() end
    tab1_34:SetScript("OnClick", function(self) _G.MailFrameTab_OnClick(self, 1) end)
    tab2_34:SetScript("OnClick", function(self) _G.MailFrameTab_OnClick(self, 2) end)

    _G.MailFrame, _G.InboxFrame, _G.SendMailFrame, _G.OpenMailFrame = mf34, if34, sf34, of34
    _G.MailFrameTab1, _G.MailFrameTab2, _G.SendMailNameEditBox = tab1_34, tab2_34, nb34
    MH.presetsPanel = nil
    MH.itemPickerPanel = nil
    MH.writDumpBar = nil

    local bagScanCalls = 0
    _G.NUM_BAG_SLOTS = 0
    _G.C_Container = {
        GetContainerNumSlots = function(b)
            if b == 0 then bagScanCalls = bagScanCalls + 1; return 2 end
            return 0
        end,
        GetContainerItemInfo = function(b, s)
            if b == 0 and s == 1 then
                return { itemID = 264011, stackCount = 1, isBound = false, isLocked = false }
            end
            return nil
        end,
    }

    local inboxScanCalls = 0
    _G.GetInboxNumItems = function() return 1, 1 end
    _G.GetInboxHeaderInfo = function(idx)
        if idx ~= 1 then return nil end
        return nil, nil, "Sender", "Subj", 0, 0, 29, 1, false, false, false, true, false
    end
    _G.GetInboxItem = function(idx, slot)
        if idx == 1 and slot == 1 then return "Peacebloom", 2447, 134187, 5, 1, true end
        return nil
    end
    _G.GetInboxItemLink = function(idx, slot)
        if idx == 1 and slot == 1 then return "|Hitem:2447::::::::|h[Peacebloom]|h" end
        return nil
    end

    MH.OnEvent(nil, "MAIL_SHOW")

    -- (a) Switching tab2 fires Inbox:OnHide + SendMail:OnShow + MailFrameTab_OnClick + Tab2:OnClick -> coalesced to 1 RefreshPresetsUI & 1 BuildPresetRecipientEntries!
    local refreshCalls, buildEntriesCalls = 0, 0
    local origRefreshP = MH.RefreshPresetsUI
    local origBuildE = MH.BuildPresetRecipientEntries
    local origScanInbox = MH.ScanInboxItems
    MH.RefreshPresetsUI = function(...) refreshCalls = refreshCalls + 1; return origRefreshP(...) end
    MH.BuildPresetRecipientEntries = function(...) buildEntriesCalls = buildEntriesCalls + 1; return origBuildE(...) end
    MH.ScanInboxItems = function(...) inboxScanCalls = inboxScanCalls + 1; return origScanInbox(...) end

    tab2_34:Click()
    eq(refreshCalls, 1, "AH-034a: Switching MailFrameTab2 coalesces 4 visibility hooks into 1 RefreshPresetsUI")
    eq(buildEntriesCalls, 1, "AH-034b: Single RefreshPresetsUI calls BuildPresetRecipientEntries once (not 3x)")

    -- Switching back to tab1 (Inbox) also coalesces to 1 RefreshPresetsUI and 1 BuildPresetRecipientEntries
    refreshCalls, buildEntriesCalls, inboxScanCalls = 0, 0, 0
    tab1_34:Click()
    eq(refreshCalls, 1, "AH-034a: Switching MailFrameTab1 coalesces 4 visibility hooks into 1 RefreshPresetsUI")
    eq(buildEntriesCalls, 1, "AH-034b: Inbox RefreshPresetsUI reuses entries across RefreshItemPickerUI (1 call, not 3)")
    eq(inboxScanCalls, 1, "AH-034a: Inbox switch runs ScanInboxItems once")

    -- (c) 1-page OnMouseWheel on itemPickerPanel and presetsPanel performs 0 inbox scans / 0 preset refreshes
    refreshCalls, inboxScanCalls = 0, 0
    local ipWheel = MH.itemPickerPanel:GetScript("OnMouseWheel")
    local prWheel = MH.presetsPanel:GetScript("OnMouseWheel")
    ipWheel(MH.itemPickerPanel, -1)
    ipWheel(MH.itemPickerPanel, 1)
    prWheel(MH.presetsPanel, -1)
    prWheel(MH.presetsPanel, 1)
    eq(inboxScanCalls, 0, "AH-034d: 1-page itemPickerPanel OnMouseWheel does 0 inbox scans")
    eq(refreshCalls, 0, "AH-034d: 1-page presetsPanel OnMouseWheel does 0 preset refreshes")

    -- (d) Typing in SendMailNameEditBox matching writDump recipient caches ScanBagWrits until BAG_UPDATE_DELAYED
    tab2_34:Click()
    bagScanCalls = 0
    nb34:SetText("WritBanker")
    eq(bagScanCalls, 1, "AH-034c: First match on WritBanker scans bags once")
    nb34:SetText("WritBanker-Forever")
    nb34:SetText("writbanker")
    eq(bagScanCalls, 1, "AH-034c: Subsequent keystrokes reuse cached ScanBagWrits (0 extra bag scans)")
    MH.OnEvent(nil, "BAG_UPDATE_DELAYED")
    eq(bagScanCalls, 2, "AH-034c: BAG_UPDATE_DELAYED invalidates writ cache and refreshes count once")

    -- (e) Blizzard SendMailFrame_Reset firing OnTextChanged/MAIL_SEND_INFO_UPDATE ({ skipItemPicker = true })
    -- BEFORE SendMailFrame:OnHide on Tab 2 -> Tab 1 switch must NOT poison _lastVisSig or trap itemPickerPanel at 56px
    inboxScanCalls = 0
    if34:Show()
    if if34._scripts.OnShow then if34._scripts.OnShow(if34) end
    sf34:Hide()
    nb34:SetText("") -- simulates SendMailFrame_Reset clearing nameBox before HookScript("OnHide")
    MH.OnEvent(nil, "MAIL_SEND_INFO_UPDATE")
    if sf34._scripts.OnHide then sf34._scripts.OnHide(sf34) end
    check(MH.itemPickerPanel:IsShown() and MH.itemPickerPanel:GetHeight() > 56,
        "AH-034e: Tab 2 -> Tab 1 switch expands itemPickerPanel (>56px) even when SendMailFrame_Reset fires skipItemPicker first")
    eq(inboxScanCalls, 1, "AH-034e: Expanded Tab 2 -> Tab 1 switch scans inbox once")

    -- And Inbox -> Send Mail where OnTextChanged fires skipItemPicker before SendMailFrame:OnShow still shows 56px itemPickerPanel
    if34:Hide()
    if if34._scripts.OnHide then if34._scripts.OnHide(if34) end
    sf34:Show()
    nb34:SetText("Goldbank") -- triggers RefreshPresetsUI({ skipItemPicker = true }) while picker is hidden
    if sf34._scripts.OnShow then sf34._scripts.OnShow(sf34) end
    check(MH.itemPickerPanel:IsShown() and MH.itemPickerPanel:GetHeight() == 56,
        "AH-034e: Tab 1 -> Tab 2 switch shows 56px itemPickerPanel even when OnTextChanged fires skipItemPicker before OnShow")

    MH.RefreshPresetsUI = origRefreshP
    MH.BuildPresetRecipientEntries = origBuildE
    MH.ScanInboxItems = origScanInbox
    MH.OnEvent(nil, "MAIL_CLOSED")
    _G.MailFrame, _G.InboxFrame, _G.SendMailFrame, _G.OpenMailFrame = savedMF, savedIF, savedSF, savedOF
    _G.MailFrameTab1, _G.MailFrameTab2 = savedTab1, savedTab2
    _G.MailFrameTab_OnClick, _G.OpenMail_Update = savedTabFn, savedOpenMailUpd
    _G.SendMailNameEditBox = savedNameBox
    _G.C_Container, _G.NUM_BAG_SLOTS = savedCCont, savedNumBags
    _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxItem, _G.GetInboxItemLink = savedGetNum, savedGetHdr, savedGetItem, savedGetLink
    _G.MerchantMasterDB.mailPresets = savedPresets
    host.WRIT_BY_ITEM_ID = savedWritMap
end

-- =========================================================================
-- AH-065: MailHelper pagination hiddenOverflow, pageFs X shift, & right-edge dock flip
-- =========================================================================
do
    local function hasPoint(widget, pt, relFrame, relPt, x, y)
        for _, p in ipairs((widget and widget._points) or {}) do
            if p[1] == pt and p[2] == relFrame and p[3] == relPt and p[4] == x and p[5] == y then
                return true
            end
        end
        return false
    end
    local savedMF, savedIF, savedSF, savedOF = _G.MailFrame, _G.InboxFrame, _G.SendMailFrame, _G.OpenMailFrame
    local savedUIParent = _G.UIParent
    local savedGetNum, savedGetHdr, savedGetItem, savedGetLink = _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxItem, _G.GetInboxItemLink
    local savedPresets = _G.MerchantMasterDB.mailPresets

    local mf65 = makeFrame("MailFrame")
    mf65._left, mf65._right = 100, 450
    mf65.GetLeft = function(self) return self._left end
    mf65.GetRight = function(self) return self._right end
    mf65.GetEffectiveScale = function() return 1 end
    local if65 = makeFrame("InboxFrame")
    local sf65 = makeFrame("SendMailFrame")
    local of65 = makeFrame("OpenMailFrame")
    mf65:Show(); if65:Show(); sf65:Hide(); of65:Hide()
    _G.MailFrame, _G.InboxFrame, _G.SendMailFrame, _G.OpenMailFrame = mf65, if65, sf65, of65
    _G.UIParent = {
        GetWidth = function() return 1200 end,
        GetEffectiveScale = function() return 1 end,
    }

    -- 8 distinct items in inbox (page size 6 -> page 1 shows 6 with "+2 more", page 2 shows 2 with hiddenOverflow=0)
    local mockInbox65 = {}
    for idx = 1, 8 do
        mockInbox65[idx] = {
            sender = "Sender", subject = "Item " .. idx, money = 0, cod = 0,
            atts = { [1] = { name = "Ore " .. idx, id = 9000 + idx, icon = 134400, count = 1, quality = 1 } },
        }
    end
    _G.GetInboxNumItems = function() return #mockInbox65, #mockInbox65 end
    _G.GetInboxHeaderInfo = function(i)
        local m = mockInbox65[i]
        if not m then return end
        return nil, nil, m.sender, m.subject, 0, 0, 30, 1, false, false
    end
    _G.GetInboxItem = function(i, att)
        local a = mockInbox65[i] and mockInbox65[i].atts[att]
        if not a then return end
        return a.name, a.id, a.icon, a.count, a.quality, true
    end
    _G.GetInboxItemLink = function(i, att)
        local a = mockInbox65[i] and mockInbox65[i].atts[att]
        if not a then return end
        return "|cffffffff|Hitem:" .. a.id .. "::::::::60:::::|h[" .. a.name .. "]|h|r"
    end

    -- 9 saved recipients (Send Mail page size 8 -> page 1 shows 8 with "+1 more", page 2 shows 1 with hiddenOverflow=0)
    _G.MerchantMasterDB.mailPresets = nil
    MH.SetPresetCharacter("bank", "RecipOne")
    MH.SetPresetCharacter("alchemy", "RecipTwo")
    MH.SetPresetCharacter("mainCrafter", "RecipThree")
    MH.SetPresetCharacter("blacksmithing", "RecipFour")
    MH.SetPresetCharacter("enchanting", "RecipFive")
    MH.SetPresetCharacter("engineering", "RecipSix")
    MH.SetPresetCharacter("leatherworking", "RecipSeven")
    MH.SetPresetCharacter("tailoring", "RecipEight")
    MH.SetPresetCharacter("cooking", "RecipNine")

    MH.presetsPanel, MH.itemPickerPanel, MH.writDumpBar = nil, nil, nil
    MH.OnEvent(nil, "MAIL_SHOW")
    MH.SetInboxTab("items")

    -- Mail Items page 1: +2 more shown, pageFs shifted X=-14
    eq(MH.itemPickerPanel.moreBadge:IsShown(), true, "AH-065: Mail Items page 1 shows moreBadge")
    eq(MH.itemPickerPanel.moreBadge:GetText(), "+2 more", "AH-065: Mail Items page 1 shows '+2 more'")
    check(hasPoint(MH.itemPickerPanel.pageFs, "CENTER", MH.itemPickerPanel, "BOTTOM", -14, 32),
        "AH-065: Mail Items pageFs shifts X by -14 when moreBadge is shown")
    -- Mail Items page 2 (final page): hiddenOverflow = 0 -> moreBadge hidden, pageFs X=0
    MH.itemPickerPanel.nextBtn:Click()
    eq(MH.itemPickerPanel.pageFs:GetText(), "2 / 2", "AH-065: Mail Items advances to page 2 / 2")
    eq(MH.itemPickerPanel.moreBadge:IsShown(), false, "AH-065: Mail Items final page hides moreBadge (hiddenOverflow=0)")
    check(hasPoint(MH.itemPickerPanel.pageFs, "CENTER", MH.itemPickerPanel, "BOTTOM", 0, 32),
        "AH-065: Mail Items pageFs centers at X=0 when moreBadge is hidden")

    -- Mail Recipients in Send Mail mode: page 1 -> +1 more & X=-14; page 2 -> hidden & X=0
    if65:Hide(); sf65:Show()
    MH.RefreshPresetsUI()
    eq(MH.presetsPanel.moreBadge:IsShown(), true, "AH-065: Mail Recipients page 1 shows moreBadge")
    eq(MH.presetsPanel.moreBadge:GetText(), "+1 more", "AH-065: Mail Recipients page 1 shows '+1 more'")
    check(hasPoint(MH.presetsPanel.pageFs, "CENTER", MH.presetsPanel, "BOTTOM", -14, 36),
        "AH-065: Mail Recipients pageFs shifts X by -14 when moreBadge is shown")
    MH.presetsPanel.nextBtn:Click()
    eq(MH.presetsPanel.pageFs:GetText(), "2 / 2", "AH-065: Mail Recipients advances to page 2 / 2")
    eq(MH.presetsPanel.moreBadge:IsShown(), false, "AH-065: Mail Recipients final page hides moreBadge (hiddenOverflow=0)")
    check(hasPoint(MH.presetsPanel.pageFs, "CENTER", MH.presetsPanel, "BOTTOM", 0, 36),
        "AH-065: Mail Recipients pageFs centers at X=0 when moreBadge is hidden")

    -- Right-edge dock flip: when MailFrame is near right edge (right=1000, screenW=1200, panelW=280), dock flips to TOPRIGHT -> MailFrame TOPLEFT (-6, 0)
    mf65._left, mf65._right = 650, 1000
    MH.RefreshPresetsUI()
    check(hasPoint(MH.itemPickerPanel, "TOPRIGHT", mf65, "TOPLEFT", -6, 0),
        "AH-065: Right-edge bounds flip docks MailHelper to TOPRIGHT -> MailFrame TOPLEFT (-6, 0)")
    -- Restoring MailFrame to left side returns dock to TOPLEFT -> MailFrame TOPRIGHT (6, 0)
    mf65._left, mf65._right = 100, 450
    MH.RefreshPresetsUI()
    check(hasPoint(MH.itemPickerPanel, "TOPLEFT", mf65, "TOPRIGHT", 6, 0),
        "AH-065: Normal MailFrame position docks MailHelper to TOPLEFT -> MailFrame TOPRIGHT (6, 0)")

    MH.OnEvent(nil, "MAIL_CLOSED")
    _G.MailFrame, _G.InboxFrame, _G.SendMailFrame, _G.OpenMailFrame = savedMF, savedIF, savedSF, savedOF
    _G.UIParent = savedUIParent
    _G.GetInboxNumItems, _G.GetInboxHeaderInfo, _G.GetInboxItem, _G.GetInboxItemLink = savedGetNum, savedGetHdr, savedGetItem, savedGetLink
    _G.MerchantMasterDB.mailPresets = savedPresets
end

print(string.format("PASS test_mail_and_logging (%d assertions)", assertions))
