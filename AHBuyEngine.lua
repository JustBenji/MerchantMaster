-- Standalone Auction House "MM Buy" Engine (Commodity 2-Step & Non-Commodity Buyout)
-- Strictly isolated on AHChannel("ah_buy"); never mutates orderFlow.stages.ah or CartBuyer state.
local ADDON, ns = ...
if type(ns) ~= "table" then
	ADDON = ADDON or "MerchantMaster"
	ns = (type(_G.MerchantMasterNS) == "table" and _G.MerchantMasterNS) or {}
end

local AHBuyEngine = {}
ns.AHBuyEngine = AHBuyEngine

;(function()
	local RECENT_CAP = 25
	local SPIKE_THRESHOLD_RATIO = 1.5 -- >= 50% spread (Auctionator parity)
	local SPIKE_CONFIRM_TTL = 8.0
	local OWN_ALT_CONFIRM_TTL = 4.0
	local WATCHDOG_SEARCH_SEC = 15.0
	local WATCHDOG_BUY_SEC = 15.0
	local WATCHDOG_QUOTE_DEFAULT_SEC = 30.0
	local KEY_PRIME_TIMEOUT_SEC = 1.5
	local MAX_BROWSE_ITEMS = 500

	local function isSecretVal(v)
		return _G.issecretvalue ~= nil and _G.issecretvalue(v) == true
	end

	local function isSecretTbl(v)
		return type(v) == "table" and _G.issecrettable ~= nil and _G.issecrettable(v) == true
	end

	local function readable(v)
		return not isSecretVal(v) and not isSecretTbl(v)
	end

	local function safeNum(v, signed)
		if not readable(v) or type(v) ~= "number" then return nil end
		if v ~= v or v == math.huge or v == -math.huge then return nil end
		if not signed and v < 0 then return nil end
		return v
	end

	local function safeInt(v)
		local n = safeNum(v, false)
		return n and math.floor(n + 0.5) or nil
	end

	local function trimStr(s)
		if not readable(s) or type(s) ~= "string" then return "" end
		return s:match("^%s*(.-)%s*$") or ""
	end

	local function nowMono()
		if type(_G.GetTime) == "function" then
			local ok, t = pcall(_G.GetTime)
			if ok and safeNum(t, false) then return t end
		end
		if type(_G.time) == "function" then
			local ok, t = pcall(_G.time)
			if ok and safeNum(t, false) then return t end
		end
		return 0
	end

	local function nowEpoch()
		if type(_G.time) == "function" then
			local ok, t = pcall(_G.time)
			if ok and safeNum(t, false) then return math.floor(t) end
		end
		return 0
	end

	local function getPlayerMoney()
		if type(_G.GetMoney) ~= "function" then return nil end
		local ok, m = pcall(_G.GetMoney)
		return ok and safeNum(m, false) or nil
	end

	local function isAHOpen()
		local ahf = _G.AuctionHouseFrame
		if ahf and type(ahf.IsShown) == "function" then
			local ok, shown = pcall(ahf.IsShown, ahf)
			return ok and shown == true
		end
		return false
	end

	local function isLegacyAH()
		if type(_G.IsUsingLegacyAuctionClient) == "function" then
			local ok, leg = pcall(_G.IsUsingLegacyAuctionClient)
			if ok and leg == true then return true end
		end
		local ah = _G.C_AuctionHouse
		if type(ah) == "table" and type(ah.IsUsingLegacyAuctionClient) == "function" then
			local ok, leg = pcall(ah.IsUsingLegacyAuctionClient)
			if ok and leg == true then return true end
		end
		return false
	end

	local function makeItemKey(itemID, itemLevel, itemSuffix, battlePetSpeciesID)
		local id = safeInt(itemID)
		if not id or id <= 0 then return nil end
		local ilvl = safeInt(itemLevel) or 0
		local suf = safeInt(itemSuffix) or 0
		local pet = safeInt(battlePetSpeciesID) or 0
		local ah = _G.C_AuctionHouse
		if type(ah) == "table" and type(ah.MakeItemKey) == "function" then
			local ok, key = pcall(ah.MakeItemKey, id, ilvl, suf)
			if ok and readable(key) and type(key) == "table" then
				if pet > 0 and key.battlePetSpeciesID == nil then
					key.battlePetSpeciesID = pet
				end
				return key
			end
		end
		return {
			itemID = id,
			itemLevel = ilvl,
			itemSuffix = suf,
			battlePetSpeciesID = pet,
		}
	end

	local function fastItemKeySig(k)
		if not readable(k) or type(k) ~= "table" then return "" end
		return tostring(safeInt(k.itemID) or 0) .. ":"
			.. tostring(safeInt(k.itemLevel) or 0) .. ":"
			.. tostring(safeInt(k.itemSuffix) or 0) .. ":"
			.. tostring(safeInt(k.battlePetSpeciesID) or 0)
	end

	local function itemKeySig(k)
		if not readable(k) or type(k) ~= "table" then return "" end
		local of = ns.MarketScan and ns.MarketScan.OrderFlow
		if of and type(of.SellItemKeySig) == "function" then
			local ok, sig = pcall(of.SellItemKeySig, k)
			if ok and type(sig) == "string" and sig ~= "" then return sig end
		end
		return fastItemKeySig(k)
	end

	local function formatMoneyPlain(copper)
		if ns.FormatMoneyCompact then
			local ok, s = pcall(ns.FormatMoneyCompact, copper)
			if ok and type(s) == "string" then return s end
		end
		local v = math.floor(math.abs(tonumber(copper) or 0) + 0.5)
		local g = math.floor(v / 10000)
		local s = math.floor((v % 10000) / 100)
		local c = v % 100
		if g > 0 then
			return string.format("%dg %02ds %02dc", g, s, c)
		elseif s > 0 then
			return string.format("%ds %02dc", s, c)
		end
		return string.format("%dc", c)
	end

	local function resolveItemMetaInto(target, itemID, itemKey, fallbackName)
		local id = safeInt(itemID) or (type(itemKey) == "table" and safeInt(itemKey.itemID)) or 0
		local name = (type(fallbackName) == "string" and fallbackName ~= "" and not fallbackName:match("^Item #%d+$")) and fallbackName or nil
		local quality = nil
		local icon = nil
		local itemLevel = (type(itemKey) == "table" and safeInt(itemKey.itemLevel)) or 0
		local maxStack = nil
		local isCommodity = nil
		local link = nil

		local ah = _G.C_AuctionHouse
		if type(ah) == "table" and type(ah.GetItemKeyInfo) == "function" and itemKey then
			local okK, ki = pcall(ah.GetItemKeyInfo, itemKey)
			if okK and readable(ki) and type(ki) == "table" then
				if readable(ki.itemName) and type(ki.itemName) == "string" and ki.itemName ~= "" then
					name = ki.itemName
				end
				if safeInt(ki.quality) then quality = safeInt(ki.quality) end
				if readable(ki.iconFileID) and ki.iconFileID ~= nil then icon = ki.iconFileID end
				if readable(ki.isCommodity) and type(ki.isCommodity) == "boolean" then
					isCommodity = ki.isCommodity
				end
			end
		end

		if id > 0 and isCommodity == nil and type(ah) == "table" and type(ah.GetItemCommodityStatus) == "function" then
			local okC, st = pcall(ah.GetItemCommodityStatus, id)
			if okC and safeInt(st) then
				local commEnum = (_G.Enum and _G.Enum.ItemCommodityStatus and _G.Enum.ItemCommodityStatus.Commodity) or 2
				local itemEnum = (_G.Enum and _G.Enum.ItemCommodityStatus and _G.Enum.ItemCommodityStatus.Item) or 1
				if st == commEnum then
					isCommodity = true
				elseif st == itemEnum then
					isCommodity = false
				end
			end
		end

		local needFullInfo = (name == nil or icon == nil or quality == nil or maxStack == nil or itemLevel <= 0 or target == nil)
		local getInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
		if id > 0 and needFullInfo and type(getInfo) == "function" then
			local okI, nm, lnk, q, ilvl, _, _, _, ms, _, ic = pcall(getInfo, id)
			if okI then
				if (not name or name == "") and readable(nm) and type(nm) == "string" and nm ~= "" then
					name = nm
				end
				if readable(lnk) and type(lnk) == "string" and lnk ~= "" then link = lnk end
				if quality == nil and safeInt(q) then quality = safeInt(q) end
				if itemLevel <= 0 and safeInt(ilvl) then itemLevel = safeInt(ilvl) end
				if safeInt(ms) and safeInt(ms) >= 1 then maxStack = safeInt(ms) end
				if icon == nil and readable(ic) and ic ~= nil then icon = ic end
			end
		end

		if id > 0 and maxStack == nil and _G.C_Item and type(_G.C_Item.GetItemMaxStackSizeByID) == "function" then
			local okS, ms = pcall(_G.C_Item.GetItemMaxStackSizeByID, id)
			if okS and safeInt(ms) and safeInt(ms) >= 1 then maxStack = safeInt(ms) end
		end

		if (not name or name == "") and id > 0 then
			if ns.ITEM_NAMES_BY_ID and type(ns.ITEM_NAMES_BY_ID[id]) == "string" then
				name = ns.ITEM_NAMES_BY_ID[id]
			elseif type(ns.ItemName) == "function" then
				local okN, nm = pcall(ns.ItemName, id)
				if okN and readable(nm) and type(nm) == "string" and nm ~= "" then name = nm end
			end
		end
		if icon == nil and id > 0 then
			if ns.AHChrome and type(ns.AHChrome.ResolveIconTex) == "function" then
				icon = ns.AHChrome.ResolveIconTex(id)
			elseif _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
				local okIc, ic = pcall(_G.C_Item.GetItemIconByID, id)
				if okIc and readable(ic) then icon = ic end
			end
		end

		if isCommodity == nil and maxStack ~= nil then
			isCommodity = (maxStack > 1)
		end

		local out = target or {}
		out.itemID = id
		out.name = name or (id > 0 and ("Item #" .. tostring(id)) or "Unknown Item")
		out.quality = quality or 1
		out.icon = icon or ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark"
		out.itemLevel = itemLevel or 0
		out.maxStack = maxStack or (isCommodity and 20 or 1)
		out.isCommodity = isCommodity
		if link ~= nil then out.itemLink = link end
		out._metaResolved = true
		return out
	end

	local function resolveItemMeta(itemID, itemKey, fallbackName)
		return resolveItemMetaInto(nil, itemID, itemKey, fallbackName)
	end

	local function resolveCrossAltStock(itemID, itemName, target)
		local id = safeInt(itemID) or 0
		local bags, bank, mail, altsTotal = 0, 0, 0, 0
		local out = type(target) == "table" and target or {}
		local altList = type(out.alts) == "table" and out.alts or {}
		local oldAltLen = #altList
		local altLen = 0
		local app = ns.app
		local usedApp = false
		if app and type(app.getItemOwnershipBreakdown) == "function" and (id > 0 or (type(itemName) == "string" and itemName ~= "")) then
			local ok, bd = pcall(app.getItemOwnershipBreakdown, id > 0 and id or nil, itemName)
			if ok and readable(bd) and type(bd) == "table" then
				usedApp = true
				bags = safeInt(bd.bags) or 0
				bank = safeInt(bd.bank) or 0
				mail = safeInt(bd.mail) or 0
				if type(bd.alts) == "table" then
					for i = 1, #bd.alts do
						local e = bd.alts[i]
						if type(e) == "table" then
							local q = safeInt(e.qty) or 0
							if q > 0 then
								altsTotal = altsTotal + q
								altLen = altLen + 1
								altList[altLen] = e
							end
						end
					end
				end
			end
		end
		if (not usedApp) and id > 0 then
			local getCnt = (_G.C_Item and _G.C_Item.GetItemCount) or _G.GetItemCount
			if type(getCnt) == "function" then
				local okB, b = pcall(getCnt, id, false)
				if okB and safeInt(b) then bags = safeInt(b) end
				local okT, t = pcall(getCnt, id, true)
				if okT and safeInt(t) and safeInt(t) >= bags then
					bank = safeInt(t) - bags
				end
			end
		end
		for i = altLen + 1, oldAltLen do
			altList[i] = nil
		end
		out.bags = bags
		out.bank = bank
		out.mail = mail
		out.altsTotal = altsTotal
		out.total = bags + bank + mail + altsTotal
		out.alts = altList
		return out
	end

	local function ensureRecentStore()
		if type(_G.MerchantMasterDB) ~= "table" or isSecretTbl(_G.MerchantMasterDB) then
			_G.MerchantMasterDB = {}
		end
		local db = _G.MerchantMasterDB
		if type(db.ahBuy) ~= "table" or isSecretTbl(db.ahBuy) then
			db.ahBuy = {}
		end
		if type(db.ahBuy.recent) ~= "table" or isSecretTbl(db.ahBuy.recent) then
			db.ahBuy.recent = {}
		end
		return db.ahBuy.recent
	end

	-----------------------------------------------------------------------------------------------
	-- Engine State (Strictly Isolated from orderFlow.stages.ah & CartBuyer)
	-----------------------------------------------------------------------------------------------
	local S = {
		active = false,
		source = "search", -- "search" | "cart" | "watchlist" | "recent"
		searchText = "",
		queryGen = 0,
		browsePending = false,
		browseLoadingMore = false,
		browseHasMore = false,
		browseResults = {},
		browseByItemID = {},
		selectedItem = nil,
		selectedItemKey = nil,
		selectedItemKeySig = "",
		pendingSearch = nil,
		pendingKeyPrime = nil,
		browseWatchdogSerial = 0,
		quoteSerial = 0,
		itemBuySerial = 0,
		commodityListings = {},
		itemListings = {},
		commRowPool = {},
		itemRowPool = {},
		listingsScanned = false,
		selectedQty = 1,
		selectedAuctionID = nil,
		totalBuyableQty = 0,
		marketRef = nil,
		marketRefSource = nil,
		marketValue7d = nil,
		dailySold = nil,
		numListed = nil,
		trend7d = nil,
		stock = nil,
		vendorAlert = nil,
		quote = nil,
		spikeConfirm = nil,
		ownAltConfirm = nil,
		pendingItemBuy = nil,
		queuedThrottledAction = nil,
		notice = nil,
		noticeKind = "info",
		dataVer = 1,
		listeners = {},
		notifyScheduled = false,
		pendingNotifyReason = nil,
		eventFrame = nil,
		eventsRegistered = false,
		ownAltSet = nil,
		ownAltDbRef = nil,
		ownAltCharsRef = nil,
		costCache = nil,
		costCacheVer = -1,
		costCacheQty = -1,
		recentCache = nil,
		recentCacheDirty = true,
		recentCacheIDs = nil,
		cartCache = nil,
		cartCacheDirty = true,
		cartCacheByID = nil,
		cartCachePriceRev = nil,
		cartCacheEcon = nil,
		cartCacheAhRef = nil,
		cartCacheShopRef = nil,
		cartCacheCartSig = nil,
		cartCacheShopSig = nil,
		cartCacheAhCount = nil,
		cartCacheShopCount = nil,
		cartCacheHash = nil,
		watchlistCache = nil,
		watchlistCacheDirty = true,
		watchlistCacheByID = nil,
		watchlistCacheWlRef = nil,
		watchlistCacheVer = nil,
		watchlistCachePriceRev = nil,
		watchlistCacheEcon = nil,
		watchlistCacheEntriesRef = nil,
		watchlistCacheEntriesCount = nil,
		watchlistCacheHash = nil,
		watchlistListenerReg = nil,
	}

	local PRIVATE_EVENTS = {
		"AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
		"AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
		"AUCTION_HOUSE_BROWSE_FAILURE",
		"COMMODITY_SEARCH_RESULTS_UPDATED",
		"COMMODITY_SEARCH_RESULTS_ADDED",
		"COMMODITY_SEARCH_RESULTS_RECEIVED",
		"ITEM_SEARCH_RESULTS_UPDATED",
		"ITEM_SEARCH_RESULTS_ADDED",
		"ITEM_KEY_ITEM_INFO_RECEIVED",
		"OWNED_AUCTIONS_UPDATED",
		"AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
		"AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
		"UI_ERROR_MESSAGE",
		"PLAYER_MONEY",
	}

	local function countTableKeys(tbl)
		if not readable(tbl) or type(tbl) ~= "table" then return 0 end
		local n = 0
		for _ in pairs(tbl) do n = n + 1 end
		return n
	end

	local function buildOwnAltCacheSig(db, chars, ledgerDb, econ, charKey)
		local store = ns.Analytics and ns.Analytics.Store
		local inv = ns.Analytics and ns.Analytics.Inventory
		local mh = ns.MailHelper
		local storeVer = (store and tonumber(store.version)) or 0
		local invVer = (inv and tonumber(inv.version)) or 0
		local presetRev = (mh and type(mh.GetPresetsRevision) == "function" and tonumber(mh.GetPresetsRevision()))
			or (mh and tonumber(mh._presetsRev)) or 0
		local charNamesSig = ""
		if readable(chars) and type(chars) == "table" then
			local parts = {}
			for ck, rec in pairs(chars) do
				if type(ck) == "string" then
					local nm = (type(rec) == "table" and readable(rec.name) and type(rec.name) == "string") and rec.name or ""
					parts[#parts + 1] = ck .. "=" .. nm
				end
			end
			table.sort(parts)
			charNamesSig = table.concat(parts, "|")
		end
		local mpSig = ""
		local mp = (readable(db) and type(db) == "table" and readable(db.mailPresets) and type(db.mailPresets) == "table") and db.mailPresets or nil
		if mp then
			local mpParts = {}
			for k, v in pairs(mp) do
				if k == "byEcon" and readable(v) and type(v) == "table" then
					for ek, et in pairs(v) do
						if readable(et) and type(et) == "table" then
							for pk, pv in pairs(et) do
								if pk == "professions" and readable(pv) and type(pv) == "table" then
									for prk, prv in pairs(pv) do
										mpParts[#mpParts + 1] = tostring(ek) .. ":p:" .. tostring(prk) .. "=" .. tostring(prv)
									end
								elseif type(pv) == "string" then
									mpParts[#mpParts + 1] = tostring(ek) .. ":" .. tostring(pk) .. "=" .. pv
								end
							end
						end
					end
				elseif readable(v) and type(v) == "table" then
					mpParts[#mpParts + 1] = tostring(k) .. "=" .. tostring(v.recipient or v.char or v.target or v.to or v.name or "")
				end
			end
			table.sort(mpParts)
			mpSig = table.concat(mpParts, "|")
		end
		local wCnt = (readable(ledgerDb) and type(ledgerDb) == "table") and countTableKeys(ledgerDb.wealth) or 0
		local iCnt = (readable(ledgerDb) and type(ledgerDb) == "table") and countTableKeys(ledgerDb.inventory) or 0
		return tostring(econ) .. "#" .. tostring(charKey)
			.. "#" .. tostring(storeVer) .. ":" .. tostring(invVer) .. ":" .. tostring(presetRev)
			.. "#" .. tostring(wCnt) .. ":" .. tostring(iCnt)
			.. "#" .. charNamesSig .. "#" .. mpSig
	end

	local function getOwnAltSet()
		local db = _G.MerchantMasterDB
		local chars = (type(db) == "table" and not isSecretTbl(db)) and db.chars or nil
		local ledgerDb = _G.MerchantMasterLedgerDB
		local econ = (type(ns.DetectActiveEconomy) == "function" and ns.DetectActiveEconomy()) or ""
		local charKey = (ns.app and readable(ns.app.charKey) and type(ns.app.charKey) == "string" and ns.app.charKey ~= "") and ns.app.charKey or nil
		if not charKey then
			local store = ns.Analytics and ns.Analytics.Store
			if store and type(store.CurrentCharAndEcon) == "function" then
				local okK, ck = pcall(store.CurrentCharAndEcon)
				if okK and readable(ck) and type(ck) == "string" and ck ~= "" then
					charKey = ck
				end
			end
		end
		if not charKey then
			charKey = tostring((_G.UnitName and _G.UnitName("player")) or "") .. "@" .. tostring((_G.GetRealmName and _G.GetRealmName()) or "")
		end
		local sig = buildOwnAltCacheSig(db, chars, ledgerDb, econ, charKey)
		if S.ownAltSet ~= nil
			and S.ownAltDbRef == db
			and S.ownAltCharsRef == chars
			and S.ownAltLedgerRef == ledgerDb
			and S.ownAltSig == sig then
			return S.ownAltSet
		end
		if ns.AHChrome and type(ns.AHChrome.BuildOwnAltSet) == "function" then
			S.ownAltSet = ns.AHChrome.BuildOwnAltSet()
		else
			S.ownAltSet = nil
		end
		S.ownAltDbRef = db
		S.ownAltCharsRef = chars
		S.ownAltLedgerRef = ledgerDb
		S.ownAltEcon = econ
		S.ownAltCharKey = charKey
		S.ownAltSig = sig
		return S.ownAltSet
	end

	local function bumpVer()
		S.dataVer = S.dataVer + 1
	end

	local function setNotice(text, kind)
		S.notice = text
		S.noticeKind = kind or "info"
	end

	local function flushNotify(fromTimer)
		if fromTimer and not S.notifyScheduled then return end
		S.notifyScheduled = false
		local reason = S.pendingNotifyReason or "update"
		S.pendingNotifyReason = nil
		for i = 1, #S.listeners do
			local fn = S.listeners[i]
			if type(fn) == "function" then
				pcall(fn, reason)
			end
		end
		if ns.AHBuyTab and type(ns.AHBuyTab.OnStateUpdated) == "function" then
			pcall(ns.AHBuyTab.OnStateUpdated, reason)
		end
	end

	local function flushNotifyTimer()
		flushNotify(true)
	end

	local function notify(reason, immediate)
		bumpVer()
		S.pendingNotifyReason = reason or "update"
		if immediate then
			S.notifyScheduled = false
			flushNotify(false)
			return
		end
		if S.notifyScheduled then return end
		S.notifyScheduled = true
		if _G.C_Timer and type(_G.C_Timer.After) == "function" then
			_G.C_Timer.After(0, flushNotifyTimer)
		else
			flushNotify(false)
		end
	end

	local function isForeignChannelOwner()
		if not (ns.AHChannel and type(ns.AHChannel.GetOwner) == "function") then return false end
		local owner = ns.AHChannel.GetOwner()
		return owner ~= nil and owner ~= "ah_buy"
	end

	local function isAHThrottledReady(ah)
		if type(ah) == "table" and type(ah.IsThrottledMessageSystemReady) == "function" then
			local okR, r = pcall(ah.IsThrottledMessageSystemReady)
			if okR and r == false then return false end
		end
		return true
	end

	local function armDelayedTimer(delay, fn)
		if not (_G.C_Timer and type(_G.C_Timer.After) == "function" and type(fn) == "function") then return end
		local arming = true
		_G.C_Timer.After(delay, function()
			if arming then return end
			fn()
		end)
		arming = false
	end

	local function acquireChannel()
		if ns.AHChannel and type(ns.AHChannel.TryAcquire) == "function" then
			return ns.AHChannel.TryAcquire("ah_buy", { kind = "ah_buy", preemptScan = true })
		end
		return true, nil
	end

	local function hasInFlightWork()
		return (S.browsePending == true)
			or (S.browseLoadingMore == true)
			or (S.pendingSearch ~= nil)
			or (S.quote ~= nil)
			or (S.pendingItemBuy ~= nil)
	end

	local function releaseChannelIfIdle(force)
		if force or not hasInFlightWork() then
			if ns.AHChannel and type(ns.AHChannel.Release) == "function" then
				ns.AHChannel.Release("ah_buy")
			end
		end
	end

	local function armQuoteWatchdog(q, timeoutSec, isExpiry)
		if not q then return end
		q.watchdogSerial = (q.watchdogSerial or 0) + 1
		local wdSerial = q.watchdogSerial
		local waitSec = math.max(0.25, tonumber(timeoutSec) or WATCHDOG_QUOTE_DEFAULT_SEC)
		armDelayedTimer(waitSec, function()
			if S.quote ~= q or q.watchdogSerial ~= wdSerial then return end
			local expiredState = isExpiry or (q.state == "awaiting_confirm" or q.state == "price_jump")
			local cancelServer = expiredState or (q.state == "quoting")
			S.quote = nil
			if cancelServer then
				local ah = _G.C_AuctionHouse
				if type(ah) == "table" and type(ah.CancelCommoditiesPurchase) == "function" then
					pcall(ah.CancelCommoditiesPurchase)
				end
			end
			releaseChannelIfIdle(false)
			if expiredState then
				setNotice("Commodity quote expired - click Buy to request a new quote.", "warning")
				notify("quote_expired")
			else
				setNotice("Commodity purchase timed out - please retry.", "warning")
				notify("quote_timeout")
			end
		end)
	end

	local function cancelCommodityQuote(callApi)
		local hadQuote = (S.quote ~= nil)
		S.quote = nil
		if callApi and hadQuote then
			local ah = _G.C_AuctionHouse
			if type(ah) == "table" and type(ah.CancelCommoditiesPurchase) == "function" then
				pcall(ah.CancelCommoditiesPurchase)
			end
		end
		return hadQuote
	end

	local function clearConfirmations()
		S.spikeConfirm = nil
		S.ownAltConfirm = nil
	end

	local function recordRecent(entry)
		if type(entry) ~= "table" then return end
		local id = safeInt(entry.itemID)
		if not id or id <= 0 then return end
		local recList = ensureRecentStore()
		local key = entry.itemKey or makeItemKey(id, entry.itemLevel, entry.itemSuffix, entry.battlePetSpeciesID)
		local sig = (type(entry.sig) == "string" and entry.sig ~= "") and entry.sig or itemKeySig(key)
		for i = #recList, 1, -1 do
			local r = recList[i]
			if type(r) ~= "table" then
				table.remove(recList, i)
			else
				local rSig = r.sig or (tostring(safeInt(r.itemID) or 0) .. ":0:0:0")
				if rSig == sig or (safeInt(r.itemID) == id and (safeInt(r.itemLevel) or 0) == (safeInt(entry.itemLevel) or 0) and (safeInt(r.itemSuffix) or 0) == (safeInt(entry.itemSuffix) or 0)) then
					table.remove(recList, i)
				end
			end
		end
		table.insert(recList, 1, {
			itemID = id,
			itemLevel = safeInt(entry.itemLevel) or (key and safeInt(key.itemLevel)) or 0,
			itemSuffix = safeInt(entry.itemSuffix) or (key and safeInt(key.itemSuffix)) or 0,
			battlePetSpeciesID = safeInt(entry.battlePetSpeciesID) or (key and safeInt(key.battlePetSpeciesID)) or 0,
			sig = sig,
			name = tostring(entry.name or ("Item #" .. tostring(id))),
			quality = safeInt(entry.quality) or 1,
			icon = entry.icon,
			isCommodity = entry.isCommodity,
			seenAt = nowEpoch(),
		})
		while #recList > RECENT_CAP do
			table.remove(recList)
		end
		S.recentCacheDirty = true
	end

	local function refreshMarketIntel(itemID, liveUnit)
		local id = safeInt(itemID)
		S.marketRef = nil
		S.marketRefSource = nil
		S.marketValue7d = nil
		S.dailySold = nil
		S.numListed = nil
		S.trend7d = nil
		S.vendorAlert = nil
		if not id or id <= 0 then
			S.stock = nil
			return
		end
		if type(ns.GetCanonicalItemPrice) == "function" then
			local ok, can = pcall(ns.GetCanonicalItemPrice, id)
			if ok and readable(can) and type(can) == "table" then
				if safeNum(can.price, false) and can.price > 0 then
					S.marketRef = math.floor(can.price + 0.5)
					S.marketRefSource = can.source or can.kind
				end
				if safeInt(can.listed) then
					S.numListed = safeInt(can.listed)
				end
			end
		end
		if type(ns.GetItemMarketValue7d) == "function" then
			local ok, mv7 = pcall(ns.GetItemMarketValue7d, id)
			if ok and safeNum(mv7, false) and mv7 > 0 then
				S.marketValue7d = math.floor(mv7 + 0.5)
				if not S.marketRef then
					S.marketRef = S.marketValue7d
					S.marketRefSource = "7d Market"
				end
			end
		end
		if type(ns.GetDailySold) == "function" then
			local ok, ds = pcall(ns.GetDailySold, id)
			if ok and safeNum(ds, false) then S.dailySold = ds end
		end
		if S.numListed == nil and type(ns.GetNumListed) == "function" then
			local ok, nl = pcall(ns.GetNumListed, id)
			if ok and safeInt(nl) then S.numListed = safeInt(nl) end
		end
		if ns.MarketScan and type(ns.MarketScan.GetItemTrend7d) == "function" then
			local ok, tr = pcall(ns.MarketScan.GetItemTrend7d, id)
			if ok and readable(tr) and type(tr) == "table" then S.trend7d = tr end
		end
		local selName = S.selectedItem and S.selectedItem.name or nil
		S.stock = resolveCrossAltStock(id, selName, S.stock)

		local evalPrice = safeNum(liveUnit, false) or S.marketRef
		local of = ns.MarketScan and ns.MarketScan.OrderFlow
		if evalPrice and evalPrice > 0 and of and type(of.EvaluateVendorCheaperAlert) == "function" then
			local probe = S.vendorProbe
			if not probe then
				probe = {}
				S.vendorProbe = probe
			end
			probe.itemID = id
			probe.name = selName
			probe.liveUnit = evalPrice
			probe.vendorUnitPrice = nil
			probe.vendorOverpayCopper = nil
			probe.vendorDiscountLabel = nil
			local okV, isCheaper, choice = pcall(of.EvaluateVendorCheaperAlert, probe, evalPrice)
			if okV and isCheaper == true and safeNum(probe.vendorUnitPrice, false) then
				local va = S.vendorAlertObj
				if not va then
					va = {}
					S.vendorAlertObj = va
				end
				va.isCheaper = true
				va.vendorUnit = probe.vendorUnitPrice
				va.liveUnit = evalPrice
				va.overpayCopper = probe.vendorOverpayCopper or math.max(0, evalPrice - probe.vendorUnitPrice)
				va.discountLabel = probe.vendorDiscountLabel or (choice and choice.discountLabel) or "Base"
				S.vendorAlert = va
			end
		end
	end

	local function updateVendorNoticeIfApplicable(liveUnit, suppressNotice)
		if not (S.selectedItem and S.selectedItem.itemID) then
			S.vendorAlert = nil
			return false
		end
		local evalPrice = safeNum(liveUnit, false)
		if not evalPrice or evalPrice <= 0 then
			S.vendorAlert = nil
			return false
		end
		local of = ns.MarketScan and ns.MarketScan.OrderFlow
		if not (of and type(of.EvaluateVendorCheaperAlert) == "function") then
			S.vendorAlert = nil
			return false
		end
		local probe = S.vendorProbe
		if not probe then
			probe = {}
			S.vendorProbe = probe
		end
		probe.itemID = S.selectedItem.itemID
		probe.name = S.selectedItem.name
		probe.liveUnit = evalPrice
		probe.vendorUnitPrice = nil
		probe.vendorOverpayCopper = nil
		probe.vendorDiscountLabel = nil
		local okV, isCheaper, choice = pcall(of.EvaluateVendorCheaperAlert, probe, evalPrice)
		if okV and isCheaper == true and safeNum(probe.vendorUnitPrice, false) then
			local va = S.vendorAlertObj
			if not va then
				va = {}
				S.vendorAlertObj = va
			end
			va.isCheaper = true
			va.vendorUnit = probe.vendorUnitPrice
			va.liveUnit = evalPrice
			va.overpayCopper = probe.vendorOverpayCopper or math.max(0, evalPrice - probe.vendorUnitPrice)
			va.discountLabel = probe.vendorDiscountLabel or (choice and choice.discountLabel) or "Base"
			S.vendorAlert = va
			if not suppressNotice then
				setNotice(string.format(
					"VENDOR CHEAPER! Live AH %s ea vs Vendor %s ea (%s) - save %s/ea at NPC!",
					formatMoneyPlain(evalPrice),
					formatMoneyPlain(S.vendorAlert.vendorUnit),
					tostring(S.vendorAlert.discountLabel),
					formatMoneyPlain(S.vendorAlert.overpayCopper)
				), "danger")
			end
			return true
		end
		S.vendorAlert = nil
		return false
	end

	-----------------------------------------------------------------------------------------------
	-- Commodity Pricing & Tier Math (WoW Forever 1c Precision)
	-----------------------------------------------------------------------------------------------
	local function sortCommodityEntries(a, b)
		if a.unitPrice ~= b.unitPrice then return a.unitPrice < b.unitPrice end
		return a.rowIndex < b.rowIndex
	end

	local function sortItemEntries(a, b)
		local aHas = a.buyoutAmount > 0
		local bHas = b.buyoutAmount > 0
		if aHas ~= bHas then return aHas end
		if aHas then
			local au = (a.unitPrice and a.unitPrice > 0) and a.unitPrice or a.buyoutAmount
			local bu = (b.unitPrice and b.unitPrice > 0) and b.unitPrice or b.buyoutAmount
			if au ~= bu then
				return au < bu
			end
			if a.buyoutAmount ~= b.buyoutAmount then
				return a.buyoutAmount < b.buyoutAmount
			end
		end
		if a.bidAmount ~= b.bidAmount then
			return a.bidAmount < b.bidAmount
		end
		return a.auctionID < b.auctionID
	end

	local function computeCommodityCost(qty)
		local targetQty = math.max(0, math.floor(tonumber(qty) or 0))
		if S.costCache and S.costCacheVer == S.dataVer and S.costCacheQty == targetQty then
			return S.costCache
		end
		local left = targetQty
		local total = 0
		local filled = 0
		local minUnit = nil
		local maxUnit = nil
		local tiersUsed = 0
		local listings = S.commodityListings
		for i = 1, #listings do
			local r = listings[i]
			local buyQ = r.buyableQty or 0
			local u = r.unitPrice or 0
			if left <= 0 then break end
			if buyQ > 0 and u > 0 then
				local take = math.min(left, buyQ)
				total = total + take * u
				filled = filled + take
				left = left - take
				tiersUsed = tiersUsed + 1
				if minUnit == nil or u < minUnit then minUnit = u end
				if maxUnit == nil or u > maxUnit then maxUnit = u end
			end
		end
		local avgUnit = (filled > 0) and math.ceil(total / filled) or 0
		local spreadRatio = (minUnit and minUnit > 0 and maxUnit) and (maxUnit / minUnit) or 1.0
		local spreadPct = (spreadRatio - 1.0) * 100
		local hasWideSpread = (minUnit ~= nil and minUnit > 0 and maxUnit ~= nil and (maxUnit / minUnit) >= SPIKE_THRESHOLD_RATIO)
		local res = S.costCache
		if not res then
			res = {}
			S.costCache = res
		end
		res.requestedQty = targetQty
		res.filledQty = filled
		res.unitPrice = avgUnit
		res.totalPrice = total
		res.minUnitPrice = minUnit or 0
		res.maxUnitPrice = maxUnit or 0
		res.spreadRatio = spreadRatio
		res.spreadPct = spreadPct
		res.hasWideSpread = hasWideSpread
		res.tiersUsed = tiersUsed
		S.costCacheVer = S.dataVer
		S.costCacheQty = targetQty
		return res
	end

	local function refreshCommoditySelectionFlags()
		local running = 0
		local target = math.max(0, math.floor(tonumber(S.selectedQty) or 0))
		for i = 1, #S.commodityListings do
			local r = S.commodityListings[i]
			local buyQ = r.buyableQty or 0
			if target > 0 and buyQ > 0 and running < target then
				r.selected = true
				running = running + buyQ
			else
				r.selected = false
			end
		end
	end

	local function wipePooledRows(arr, pool)
		if type(arr) ~= "table" then return end
		for i = #arr, 1, -1 do
			local row = arr[i]
			arr[i] = nil
			if pool and type(row) == "table" and #pool < 200 then
				row.rawInfo = nil
				row.itemKey = nil
				row.owners = nil
				pool[#pool + 1] = row
			end
		end
	end

	local function processCommodityResults(itemID, preserveNotice)
		local ah = _G.C_AuctionHouse
		local entries = S.commodityListings
		if type(entries) ~= "table" then
			entries = {}
			S.commodityListings = entries
		end
		local commPool = S.commRowPool
		if type(commPool) ~= "table" then
			commPool = {}
			S.commRowPool = commPool
		end
		local oldLen = #entries
		local outIdx = 0
		local num = (type(ah) == "table" and type(ah.GetNumCommoditySearchResults) == "function")
			and safeInt(ah.GetNumCommoditySearchResults(itemID)) or 0
		local ownAltSet = getOwnAltSet()
		local isOwnAltFn = ns.AHChrome and type(ns.AHChrome.IsOwnAltOwner) == "function" and ns.AHChrome.IsOwnAltOwner or nil
		local findEstAltFn = ns.AHChrome and type(ns.AHChrome.FindEstimatedAltLot) == "function" and ns.AHChrome.FindEstimatedAltLot or nil
		local mktRef = S.marketRef
		local cumBuyable = 0
		local cumTotal = 0
		local cheapestBuyable = nil
		local firstUnit = nil
		local nowSec = nowEpoch()
		local getInfoFn = (type(ah) == "table" and type(ah.GetCommoditySearchResultInfo) == "function") and ah.GetCommoditySearchResultInfo or nil
		local prevUnit = -1
		local needSort = false

		for idx = 1, num do
			local info = getInfoFn and getInfoFn(itemID, idx) or nil
			if readable(info) and type(info) == "table" then
				local unitPrice = safeInt(info.unitPrice) or 0
				local qty = safeInt(info.quantity) or 0
				local numOwn = safeInt(info.numOwnerItems) or 0
				local hasOwnFlag = readable(info.containsOwnerItem) and (info.containsOwnerItem == true)
				local isOwn = hasOwnFlag or (numOwn > 0)
				if isOwn and numOwn == 0 and hasOwnFlag then
					numOwn = qty
				end
				local buyableQty = math.max(0, qty - numOwn)
				if unitPrice > 0 and qty > 0 then
					if unitPrice < prevUnit then needSort = true end
					prevUnit = unitPrice
					if firstUnit == nil or unitPrice < firstUnit then firstUnit = unitPrice end
					if buyableQty > 0 and (cheapestBuyable == nil or unitPrice < cheapestBuyable) then
						cheapestBuyable = unitPrice
					end
					cumBuyable = cumBuyable + buyableQty
					cumTotal = cumTotal + qty
					local ownAltName = nil
					if not isOwn and (isOwnAltFn or findEstAltFn) then
						local owners = (type(info.owners) == "table" and not isSecretTbl(info.owners)) and info.owners or nil
						local numListed = owners and #owners or 0
						local totalOwners = safeInt(info.totalNumberOfOwners) or 0
						if owners and numListed > 0 and isOwnAltFn then
							for oi = 1, numListed do
								local hit = isOwnAltFn(owners[oi], ownAltSet)
								if hit then ownAltName = hit; break end
							end
						end
						if not ownAltName and not (totalOwners > 0 and numListed >= totalOwners) and findEstAltFn then
							ownAltName = findEstAltFn(itemID, unitPrice, qty, ownAltSet, nowSec)
						end
					end
					local pct = (mktRef and mktRef > 0) and math.floor((unitPrice / mktRef) * 100 + 0.5) or nil
					outIdx = outIdx + 1
					local e = entries[outIdx]
					if not e then
						local pn = #commPool
						if pn > 0 then
							e = commPool[pn]
							commPool[pn] = nil
						else
							e = {}
						end
						entries[outIdx] = e
					end
					e.rowIndex = outIdx
					e.unitPrice = unitPrice
					e.price = unitPrice
					e.quantity = qty
					e.numOwnerItems = numOwn
					e.buyableQty = buyableQty
					e.containsOwnerItem = isOwn
					e.ownAltName = ownAltName
					e.cumBuyableQty = cumBuyable
					e.cumTotalQty = cumTotal
					e.marketPct = pct
					e.selected = false
				end
			end
		end

		for i = outIdx + 1, oldLen do
			local stale = entries[i]
			entries[i] = nil
			if type(stale) == "table" and #commPool < 200 then
				commPool[#commPool + 1] = stale
			end
		end

		local rBuy, rTot = cumBuyable, cumTotal
		if needSort then
			table.sort(entries, sortCommodityEntries)
			rBuy, rTot = 0, 0
			for i = 1, outIdx do
				local e = entries[i]
				e.rowIndex = i
				rBuy = rBuy + e.buyableQty
				rTot = rTot + e.quantity
				e.cumBuyableQty = rBuy
				e.cumTotalQty = rTot
			end
		end

		S.commodityListings = entries
		wipePooledRows(S.itemListings, S.itemRowPool)
		S.totalBuyableQty = rBuy
		S.listingsScanned = true

		if S.selectedQty <= 0 then
			S.selectedQty = (rBuy > 0) and 1 or 0
		elseif rBuy > 0 and S.selectedQty > rBuy then
			S.selectedQty = rBuy
		elseif rBuy == 0 then
			S.selectedQty = 0
		end
		refreshCommoditySelectionFlags()

		local checkUnit = cheapestBuyable or firstUnit
		if checkUnit and checkUnit > 0 then
			if not updateVendorNoticeIfApplicable(checkUnit) then
				if not preserveNotice then
					if rBuy > 0 then
						setNotice(string.format("%d tiers (%d buyable) starting at %s ea.", outIdx, rBuy, formatMoneyPlain(checkUnit)), "info")
					else
						setNotice("Only your own auctions are listed for this commodity.", "warning")
					end
				end
			end
		else
			S.vendorAlert = nil
			if not preserveNotice then
				setNotice("No live listings found for this commodity.", "warning")
			end
		end
	end

	-----------------------------------------------------------------------------------------------
	-- Non-Commodity Gear/Item Listings Processing
	-----------------------------------------------------------------------------------------------
	local function extractSuffixText(itemLink, itemSuffix, itemKeyInfo)
		if readable(itemKeyInfo) and type(itemKeyInfo) == "table" and readable(itemKeyInfo.itemName) and type(itemKeyInfo.itemName) == "string" then
			local ofPart = itemKeyInfo.itemName:match("%s+(of%s+.+)$")
			if ofPart and ofPart ~= "" then return ofPart end
		end
		if readable(itemLink) and type(itemLink) == "string" then
			local bracket = itemLink:match("%[(.-)%]")
			if bracket then
				local ofPart = bracket:match("%s+(of%s+.+)$")
				if ofPart and ofPart ~= "" then return ofPart end
			end
		end
		if safeInt(itemSuffix) and safeInt(itemSuffix) ~= 0 then
			return "Suffix #" .. tostring(safeInt(itemSuffix))
		end
		return ""
	end

	local function formatSellerText(owners, totalOwners, isOwn, ownAltName)
		if readable(owners) and type(owners) == "table" then
			local n = #owners
			if n == 1 then
				local o = owners[1]
				if readable(o) and type(o) == "string" and o ~= "" then
					local txt = (o == "player") and "You" or o
					local tot = safeInt(totalOwners) or 1
					if tot > 1 then
						return txt .. string.format(" (+%d)", tot - 1)
					end
					return txt
				end
			elseif n > 1 then
				local list = {}
				for i = 1, n do
					local o = owners[i]
					if readable(o) and type(o) == "string" and o ~= "" then
						list[#list + 1] = (o == "player") and "You" or o
					end
				end
				if #list > 0 then
					local txt = table.concat(list, ", ")
					local tot = safeInt(totalOwners) or #list
					if tot > #list then
						txt = txt .. string.format(" (+%d)", tot - #list)
					end
					return txt
				end
			end
		end
		if isOwn then return "You" end
		if ownAltName then return tostring(ownAltName) end
		return "-"
	end

	local function resolveItemLotQty(itemID, info, auctionID)
		local ms = ns.MarketScan
		local fn = (ms and ms.CartBuyer and type(ms.CartBuyer._ResolveItemAuctionLotQty) == "function" and ms.CartBuyer._ResolveItemAuctionLotQty)
			or (ms and type(ms._ResolveItemAuctionLotQty) == "function" and ms._ResolveItemAuctionLotQty)
			or (ns.CartBuyer and type(ns.CartBuyer._ResolveItemAuctionLotQty) == "function" and ns.CartBuyer._ResolveItemAuctionLotQty)
			or nil
		if fn then
			local ok, lotQty, bucketQty = pcall(fn, itemID, info, auctionID)
			if ok and safeInt(lotQty) and safeInt(lotQty) >= 1 then
				local lq = safeInt(lotQty)
				local bq = math.max(lq, safeInt(bucketQty) or safeInt(info and info.quantity) or lq)
				return lq, bq
			end
		end
		local rawQty = math.max(1, safeInt(info and info.quantity) or 1)
		local maxStack = nil
		local id = safeInt(itemID)
		if rawQty > 1 and id and id > 0 and _G.C_Item and type(_G.C_Item.GetItemMaxStackSizeByID) == "function" then
			local okMS, msVal = pcall(_G.C_Item.GetItemMaxStackSizeByID, id)
			local msNum = okMS and safeInt(msVal) or nil
			if msNum and msNum >= 1 then maxStack = msNum end
		end
		local lotQty = maxStack and math.min(rawQty, maxStack) or rawQty
		local owners = (type(info) == "table" and readable(info.owners) and type(info.owners) == "table") and info.owners or nil
		local ownerCount = math.max(safeInt(info and info.totalNumberOfOwners) or 0, owners and #owners or 0)
		if lotQty > 1 and ownerCount > 1 then
			lotQty = maxStack and math.max(1, math.min(lotQty, math.floor(rawQty / ownerCount))) or 1
		end
		return math.max(1, lotQty), rawQty
	end

	local function processItemResults(itemKey, preserveNotice)
		local ah = _G.C_AuctionHouse
		local entries = S.itemListings
		if type(entries) ~= "table" then
			entries = {}
			S.itemListings = entries
		end
		local itemPool = S.itemRowPool
		if type(itemPool) ~= "table" then
			itemPool = {}
			S.itemRowPool = itemPool
		end
		local oldLen = #entries
		local outIdx = 0
		local num = (type(ah) == "table" and type(ah.GetNumItemSearchResults) == "function")
			and safeInt(ah.GetNumItemSearchResults(itemKey)) or 0
		local ownAltSet = getOwnAltSet()
		local keyInfo = (type(ah) == "table" and type(ah.GetItemKeyInfo) == "function")
			and ah.GetItemKeyInfo(itemKey) or nil
		local mktRef = S.marketRef
		local cheapestBuyable = nil
		local prevSelID = S.selectedAuctionID
		local prevStillExists = false

		for idx = 1, num do
			local info = (type(ah.GetItemSearchResultInfo) == "function")
				and ah.GetItemSearchResultInfo(itemKey, idx) or nil
			if readable(info) and type(info) == "table" then
				local aid = safeInt(info.auctionID)
				if aid and aid > 0 then
					local buyout = safeInt(info.buyoutAmount) or 0
					local bid = safeInt(info.bidAmount) or safeInt(info.minBid) or 0
					local rKey = (readable(info.itemKey) and type(info.itemKey) == "table") and info.itemKey or itemKey
					local itemIDForLot = (rKey and safeInt(rKey.itemID)) or (S.selectedItem and S.selectedItem.itemID)
					local lotQty, bucketCount = resolveItemLotQty(itemIDForLot, info, aid)
					local isOwn = readable(info.containsOwnerItem) and (info.containsOwnerItem == true)
					local isAcct = readable(info.containsAccountItem) and (info.containsAccountItem == true)
					local ownAltName = nil
					if not isOwn and ns.AHChrome and type(ns.AHChrome.IsOwnAltOwner) == "function" then
						if readable(info.owners) and type(info.owners) == "table" then
							for oi = 1, #info.owners do
								local hit = ns.AHChrome.IsOwnAltOwner(info.owners[oi], ownAltSet)
								if hit then ownAltName = hit; break end
							end
						end
					end
					if (not isOwn) and (not ownAltName) and isAcct then
						ownAltName = "Own Alt"
					end
					local ilvl = (rKey and safeInt(rKey.itemLevel)) or 0
					if ilvl <= 0 and readable(info.itemLink) and type(info.itemLink) == "string" then
						if _G.C_Item and type(_G.C_Item.GetDetailedItemLevelInfo) == "function" then
							local okL, dl = pcall(_G.C_Item.GetDetailedItemLevelInfo, info.itemLink)
							if okL and safeInt(dl) then ilvl = safeInt(dl) end
						end
					end
					if ilvl <= 0 and S.selectedItem then
						ilvl = safeInt(S.selectedItem.itemLevel) or 0
					end
					local suffix = extractSuffixText(info.itemLink, rKey and rKey.itemSuffix, keyInfo)
					local unitBuyout = (buyout > 0) and math.ceil(buyout / lotQty) or nil
					local pct = (unitBuyout and mktRef and mktRef > 0)
						and math.floor((unitBuyout / mktRef) * 100 + 0.5) or nil
					if (not isOwn) and unitBuyout and unitBuyout > 0 then
						if cheapestBuyable == nil or unitBuyout < cheapestBuyable then
							cheapestBuyable = unitBuyout
						end
					end
					if prevSelID and aid == prevSelID then
						prevStillExists = true
					end
					outIdx = outIdx + 1
					local e = entries[outIdx]
					if not e then
						local pn = #itemPool
						if pn > 0 then
							e = itemPool[pn]
							itemPool[pn] = nil
						else
							e = {}
						end
						entries[outIdx] = e
					end
					e.auctionID = aid
					e.itemKey = rKey
					e.itemLink = readable(info.itemLink) and info.itemLink or nil
					e.buyoutAmount = buyout
					e.bidAmount = bid
					e.unitPrice = unitBuyout or 0
					e.quantity = lotQty
					e.lotQty = lotQty
					e.bucketCount = bucketCount
					e.itemLevel = ilvl
					e.suffix = suffix
					e.owners = readable(info.owners) and info.owners or nil
					e.totalNumberOfOwners = safeInt(info.totalNumberOfOwners) or 0
					e.sellerText = formatSellerText(info.owners, info.totalNumberOfOwners, isOwn, ownAltName)
					e.containsOwnerItem = isOwn
					e.containsAccountItem = isAcct
					e.ownAltName = ownAltName
					e.timeLeft = safeInt(info.timeLeft)
					e.marketPct = pct
					e.rawInfo = info
				end
			end
		end

		for i = outIdx + 1, oldLen do
			local stale = entries[i]
			entries[i] = nil
			if type(stale) == "table" and #itemPool < 200 then
				stale.rawInfo = nil
				stale.itemKey = nil
				stale.owners = nil
				itemPool[#itemPool + 1] = stale
			end
		end

		if outIdx > 1 then
			table.sort(entries, sortItemEntries)
		end

		S.itemListings = entries
		wipePooledRows(S.commodityListings, S.commRowPool)
		S.totalBuyableQty = outIdx
		S.listingsScanned = true

		if not prevStillExists then
			S.selectedAuctionID = nil
			for i = 1, #entries do
				if (not entries[i].containsOwnerItem) and entries[i].buyoutAmount > 0 then
					S.selectedAuctionID = entries[i].auctionID
					break
				end
			end
			if not S.selectedAuctionID and entries[1] then
				S.selectedAuctionID = entries[1].auctionID
			end
		end

		if cheapestBuyable and cheapestBuyable > 0 then
			if not updateVendorNoticeIfApplicable(cheapestBuyable) then
				if not preserveNotice then
					setNotice(string.format("%d auctions found (lowest buyout %s).", #entries, formatMoneyPlain(cheapestBuyable)), "info")
				end
			end
		elseif #entries > 0 then
			S.vendorAlert = nil
			if not preserveNotice then
				setNotice(string.format("%d auctions found (own or bid-only).", #entries), "info")
			end
		else
			S.vendorAlert = nil
			if not preserveNotice then
				setNotice("No live auctions found for this item.", "warning")
			end
		end
	end

	-----------------------------------------------------------------------------------------------
	-- Browse Search & Pagination
	-----------------------------------------------------------------------------------------------
	local function normalizeBrowseRow(br)
		if not readable(br) or type(br) ~= "table" then return nil end
		local key = br.itemKey
		if not readable(key) or type(key) ~= "table" then return nil end
		local id = safeInt(key.itemID)
		if not id or id <= 0 then return nil end
		local ilvl = safeInt(key.itemLevel) or 0
		local suf = safeInt(key.itemSuffix) or 0
		local pet = safeInt(key.battlePetSpeciesID) or 0
		local sig = (ilvl == 0 and suf == 0 and pet == 0)
			and (tostring(id) .. ":0:0:0")
			or (tostring(id) .. ":" .. tostring(ilvl) .. ":" .. tostring(suf) .. ":" .. tostring(pet))
		local row = {
			itemID = id,
			itemKey = key,
			sig = sig,
			minPrice = safeInt(br.minPrice) or 0,
			totalQuantity = safeInt(br.totalQuantity) or 0,
			sourceTag = "search",
			rawBrowse = br,
		}
		if readable(br.containsOwnerItem) and br.containsOwnerItem == true then
			row.containsOwnerItem = true
		end
		return row
	end

	function AHBuyEngine.EnsureRowMeta(entry)
		if type(entry) ~= "table" or entry._metaResolved == true then return entry end
		local id = safeInt(entry.itemID) or (type(entry.itemKey) == "table" and safeInt(entry.itemKey.itemID)) or 0
		if id <= 0 then
			entry._metaResolved = true
			return entry
		end
		if entry._needCanonicalPrice then
			local can = type(ns.GetCanonicalItemPrice) == "function" and ns.GetCanonicalItemPrice(id) or nil
			entry.minPrice = (can and safeInt(can.price)) or entry._fallbackUnitAH or 0
			entry.totalQuantity = (can and safeInt(can.listed)) or 0
			entry._needCanonicalPrice = nil
		end
		-- Fast lightweight resolution for browse/cart/watchlist display rows: GetItemKeyInfo first, fallback only if missing
		local ah = _G.C_AuctionHouse
		local name, quality, icon, isCommodity = entry.name, entry.quality, entry.icon, entry.isCommodity
		local itemLevel = entry.itemLevel or (type(entry.itemKey) == "table" and safeInt(entry.itemKey.itemLevel)) or 0
		if type(ah) == "table" and type(ah.GetItemKeyInfo) == "function" and entry.itemKey then
			local okK, ki = pcall(ah.GetItemKeyInfo, entry.itemKey)
			if okK and readable(ki) and type(ki) == "table" then
				if readable(ki.itemName) and type(ki.itemName) == "string" and ki.itemName ~= "" then
					name = ki.itemName
				end
				if safeInt(ki.quality) then quality = safeInt(ki.quality) end
				if readable(ki.iconFileID) and ki.iconFileID ~= nil then icon = ki.iconFileID end
				if readable(ki.isCommodity) and type(ki.isCommodity) == "boolean" then
					isCommodity = ki.isCommodity
				end
			end
		end
		if name == nil or icon == nil or quality == nil then
			resolveItemMetaInto(entry, id, entry.itemKey, name)
			return entry
		end
		entry.name = name
		entry.quality = quality or 1
		entry.icon = icon or ns.QUESTION_ICON or "Interface\\Icons\\INV_Misc_QuestionMark"
		entry.itemLevel = itemLevel
		entry.isCommodity = isCommodity
		entry._metaResolved = true
		return entry
	end

	local function hasBrowseSig(byID, id, sig)
		local cur = byID[id]
		if cur == nil then return false end
		if cur._isBucket then
			for j = 1, #cur do
				if cur[j].sig == sig then return true end
			end
			return false
		end
		return cur.sig == sig
	end

	local function ingestBrowseRows(rows, append)
		if not append then
			S.browseResults = {}
			S.browseByItemID = {}
		end
		if not readable(rows) or type(rows) ~= "table" then return end
		local browseRes = S.browseResults
		local byID = S.browseByItemID
		for i = 1, #rows do
			if #browseRes >= MAX_BROWSE_ITEMS then break end
			local norm = normalizeBrowseRow(rows[i])
			if norm and not hasBrowseSig(byID, norm.itemID, norm.sig) then
				browseRes[#browseRes + 1] = norm
				local cur = byID[norm.itemID]
				if cur == nil then
					byID[norm.itemID] = norm
				elseif cur._isBucket then
					cur[#cur + 1] = norm
				else
					byID[norm.itemID] = { _isBucket = true, cur, norm }
				end
			end
		end
		local ah = _G.C_AuctionHouse
		local hasFull = true
		if type(ah) == "table" and type(ah.HasFullBrowseResults) == "function" then
			local okF, full = pcall(ah.HasFullBrowseResults)
			if okF and full == false then hasFull = false end
		end
		S.browseHasMore = (not hasFull) and (#browseRes < MAX_BROWSE_ITEMS)
	end

	local SORT_COMM_SPEC = { { sortOrder = 0, reverseSort = false } }
	local SORT_ITEM_SPEC = { { sortOrder = 1, reverseSort = false } }

	function AHBuyEngine.SearchBrowse(queryText, opts)
		opts = type(opts) == "table" and opts or {}
		local imm = (opts.immediate == true)
		local raw = trimStr(tostring(queryText or ""))
		S.searchText = raw
		S.source = "search"

		if not isAHOpen() then
			setNotice("Open the Auction House to search.", "warning")
			notify("browse_blocked", imm)
			return false, "ah_closed"
		end
		if isLegacyAH() then
			setNotice("Modern Auction House API required.", "danger")
			notify("browse_blocked", imm)
			return false, "legacy_ah"
		end
		local ah = _G.C_AuctionHouse
		if type(ah) ~= "table" or type(ah.SendBrowseQuery) ~= "function" then
			setNotice("Auction House browse API unavailable.", "danger")
			notify("browse_blocked", imm)
			return false, "no_api"
		end

		-- If numeric itemID passed, resolve display name for browse or select directly when uncached
		local numID = tonumber(raw)
		local searchStr = raw
		if numID and numID > 0 and math.floor(numID) == numID then
			local meta = resolveItemMeta(numID, makeItemKey(numID))
			if meta.name and not meta.name:match("^Item #%d+$") then
				searchStr = meta.name
			else
				return AHBuyEngine.SelectItem(numID, opts)
			end
		end

		S.queryGen = S.queryGen + 1
		S.pendingSearch = nil
		S.pendingKeyPrime = nil
		S.browsePending = false
		S.browseLoadingMore = false
		S.queuedThrottledAction = nil

		if not isAHThrottledReady(ah) then
			releaseChannelIfIdle(false)
			local expectedGen = S.queryGen
			S.queuedThrottledAction = function()
				if S.queryGen ~= expectedGen then return end
				AHBuyEngine.SearchBrowse(raw, opts)
			end
			setNotice("AH throttled - waiting to send search...", "warning")
			notify("browse_throttled", imm)
			return false, "throttled"
		end

		local okCh, chErr = acquireChannel()
		if not okCh then
			setNotice("Auction House busy (" .. tostring(chErr or "busy") .. "). Wait a moment.", "warning")
			notify("channel_busy", imm)
			return false, chErr or "channel_busy"
		end

		S.browseWatchdogSerial = (S.browseWatchdogSerial or 0) + 1
		local wdSerial = S.browseWatchdogSerial
		S.browsePending = true
		S.browseLoadingMore = false
		S.browseHasMore = false
		S.browseResults = {}
		S.browseByItemID = {}

		local priceSort = (_G.Enum and _G.Enum.AuctionHouseSortOrder and _G.Enum.AuctionHouseSortOrder.Price) or 0
		SORT_COMM_SPEC[1].sortOrder = priceSort
		local query = {
			searchString = searchStr,
			sorts = SORT_COMM_SPEC,
			filters = opts.filters or {},
			minLevel = opts.minLevel,
			maxLevel = opts.maxLevel,
			itemClassFilters = opts.itemClassFilters,
		}

		local okSend, sendErr = pcall(ah.SendBrowseQuery, query)
		if not okSend then
			S.browsePending = false
			releaseChannelIfIdle(false)
			setNotice("Search failed: " .. tostring(sendErr or "unknown"), "danger")
			notify("browse_error")
			return false, "send_failed"
		end

		armDelayedTimer(WATCHDOG_SEARCH_SEC, function()
			if S.browseWatchdogSerial == wdSerial and S.browsePending then
				S.browsePending = false
				releaseChannelIfIdle(false)
				setNotice("Browse search timed out - please retry.", "warning")
				notify("browse_timeout")
			end
		end)

		setNotice(searchStr ~= "" and ("Searching AH for \"" .. searchStr .. "\"...") or "Browsing Auction House...", "info")
		notify("browse_started", opts.immediate == true)
		return true
	end

	function AHBuyEngine.LoadMoreBrowseResults()
		if not S.browseHasMore or S.browseLoadingMore or S.browsePending then
			return false, "no_more"
		end
		local ah = _G.C_AuctionHouse
		if not isAHOpen() or type(ah) ~= "table" or type(ah.RequestMoreBrowseResults) ~= "function" then
			return false, "no_api"
		end
		if not isAHThrottledReady(ah) then
			releaseChannelIfIdle(false)
			local expectedGen = S.queryGen
			S.queuedThrottledAction = function()
				if S.queryGen ~= expectedGen then return end
				AHBuyEngine.LoadMoreBrowseResults()
			end
			setNotice("AH throttled - waiting to load more results...", "warning")
			notify("browse_throttled")
			return false, "throttled"
		end
		local okCh, chErr = acquireChannel()
		if not okCh then return false, chErr or "channel_busy" end
		S.browseWatchdogSerial = (S.browseWatchdogSerial or 0) + 1
		local wdSerial = S.browseWatchdogSerial
		S.browseLoadingMore = true
		local okReq = pcall(ah.RequestMoreBrowseResults)
		if not okReq then
			S.browseLoadingMore = false
			releaseChannelIfIdle(false)
			return false, "request_failed"
		end
		armDelayedTimer(WATCHDOG_SEARCH_SEC, function()
			if S.browseWatchdogSerial == wdSerial and S.browseLoadingMore then
				S.browseLoadingMore = false
				releaseChannelIfIdle(false)
				setNotice("Loading more browse results timed out - please retry.", "warning")
				notify("browse_timeout")
			end
		end)
		setNotice("Loading more browse results...", "info")
		notify("browse_more")
		return true
	end

	function AHBuyEngine.HasMoreBrowseResults()
		return S.browseHasMore == true
	end

	-----------------------------------------------------------------------------------------------
	-- Left-Pane Source Lists (Read-Only Cart, Watchlist, Recent, Search)
	-----------------------------------------------------------------------------------------------
	local function computeCartFingerprint(ahItems, shopRows)
		local h = 17
		local ahN = (type(ahItems) == "table") and #ahItems or 0
		local shN = (type(shopRows) == "table") and #shopRows or 0
		for i = 1, ahN do
			local it = ahItems[i]
			if readable(it) and type(it) == "table" then
				local id = safeInt(it.itemID) or 0
				local rem = safeInt(it.remaining) or safeInt(it.needed) or 0
				local need = safeInt(it.needed) or rem
				local lu = safeInt(it.liveUnit) or 0
				local tu = safeInt(it.targetUnit) or safeInt(it.unitPrice) or 0
				local ilvl = safeInt(it.itemLevel) or 0
				local suf = safeInt(it.itemSuffix) or 0
				h = (h * 31 + id * 7 + rem * 13 + need * 3 + lu * 5 + tu * 11 + ilvl * 17 + suf * 19 + i) % 2147483647
			end
		end
		h = (h * 37 + ahN) % 2147483647
		for i = 1, shN do
			local row = shopRows[i]
			if readable(row) and type(row) == "table" then
				local skip = (row.isVendor or row.makeMyself) and 1 or 0
				local id = safeInt(row.itemID) or 0
				local qty = safeInt(row.qty) or safeInt(row.needed) or 1
				local up = safeInt(row.ahUnitPrice) or safeInt(row.unitPrice) or 0
				h = (h * 31 + id * 7 + qty * 13 + up * 5 + skip * 23 + i) % 2147483647
			end
		end
		return ahN, shN, (h * 41 + shN) % 2147483647
	end

	local function buildCartSourceList()
		local of = ns.MarketScan and ns.MarketScan.OrderFlow
		local st = of and type(of.GetState) == "function" and of.GetState() or nil
		local ahItems = st and st.stages and st.stages.ah and st.stages.ah.items
		local app = ns.app
		local shopRows = app and (app.rawUnifiedShoppingRows or app.activeShoppingRows)
		local priceRev = (ns.GetPriceDataRevision and tonumber(ns.GetPriceDataRevision())) or tonumber(ns.priceCacheEpoch) or 0
		local econ = (type(ns.DetectActiveEconomy) == "function" and ns.DetectActiveEconomy()) or ""
		local cartSig = st and st.cartSig or nil
		local shopSig = app and app._shoppingSyncSig or nil
		local ahN, shN, fpHash = computeCartFingerprint(ahItems, shopRows)

		if S.cartCache ~= nil and not S.cartCacheDirty
			and S.cartCachePriceRev == priceRev
			and S.cartCacheEcon == econ
			and S.cartCacheAhRef == ahItems
			and S.cartCacheShopRef == shopRows
			and S.cartCacheCartSig == cartSig
			and S.cartCacheShopSig == shopSig
			and S.cartCacheAhCount == ahN
			and S.cartCacheShopCount == shN
			and S.cartCacheHash == fpHash then
			return S.cartCache
		end

		local out = {}
		local seen = {}
		local byID = {}
		if type(ahItems) == "table" and ahN > 0 then
			for i = 1, ahN do
				local it = ahItems[i]
				if readable(it) and type(it) == "table" then
					local id = safeInt(it.itemID)
					local rem = safeInt(it.remaining) or safeInt(it.needed) or 0
					if id and id > 0 and rem > 0 and not seen[id] then
						seen[id] = true
						local key = makeItemKey(id, it.itemLevel, it.itemSuffix)
						local row = {
							itemID = id,
							itemKey = key,
							sig = itemKeySig(key),
							name = (readable(it.name) and type(it.name) == "string" and it.name ~= "") and it.name or nil,
							quality = safeInt(it.quality),
							icon = nil,
							itemLevel = safeInt(it.itemLevel) or 0,
							isCommodity = (type(it.isCommodity) == "boolean") and it.isCommodity or nil,
							needed = safeInt(it.needed) or rem,
							remaining = rem,
							targetUnit = safeInt(it.targetUnit) or safeInt(it.unitPrice) or 0,
							minPrice = safeInt(it.liveUnit) or safeInt(it.targetUnit) or 0,
							totalQuantity = rem,
							sourceTag = "cart",
							_metaResolved = false,
						}
						out[#out + 1] = row
						byID[id] = row
					end
				end
			end
		end
		if type(shopRows) == "table" and shN > 0 then
			for i = 1, shN do
				local row = shopRows[i]
				if readable(row) and type(row) == "table" and not row.isVendor and not row.makeMyself then
					local id = safeInt(row.itemID)
					local qty = safeInt(row.qty) or safeInt(row.needed) or 1
					if id and id > 0 and qty > 0 and not seen[id] then
						seen[id] = true
						local key = makeItemKey(id)
						local entry = {
							itemID = id,
							itemKey = key,
							sig = itemKeySig(key),
							name = (readable(row.name) and type(row.name) == "string" and row.name ~= "") and row.name or nil,
							quality = safeInt(row.quality),
							icon = nil,
							itemLevel = 0,
							isCommodity = nil,
							needed = qty,
							remaining = qty,
							targetUnit = safeInt(row.ahUnitPrice) or safeInt(row.unitPrice) or 0,
							minPrice = safeInt(row.ahUnitPrice) or safeInt(row.unitPrice) or 0,
							totalQuantity = qty,
							sourceTag = "cart",
							_metaResolved = false,
						}
						out[#out + 1] = entry
						byID[id] = entry
					end
				end
			end
		end
		S.cartCache = out
		S.cartCacheByID = byID
		S.cartCacheDirty = false
		S.cartCachePriceRev = priceRev
		S.cartCacheEcon = econ
		S.cartCacheAhRef = ahItems
		S.cartCacheShopRef = shopRows
		S.cartCacheCartSig = cartSig
		S.cartCacheShopSig = shopSig
		S.cartCacheAhCount = ahN
		S.cartCacheShopCount = shN
		S.cartCacheHash = fpHash
		return out
	end

	local function onWatchlistChanged()
		S.watchlistCacheDirty = true
	end

	local function buildWatchlistSourceList()
		local wl = ns.Watchlist
		local priceRev = (ns.GetPriceDataRevision and tonumber(ns.GetPriceDataRevision())) or tonumber(ns.priceCacheEpoch) or 0
		local econ = (type(ns.DetectActiveEconomy) == "function" and ns.DetectActiveEconomy()) or ""
		if type(wl) ~= "table" then
			if S.watchlistCache ~= nil and S.watchlistCacheWlRef == nil and not S.watchlistCacheDirty then
				return S.watchlistCache
			end
			S.watchlistCache = {}
			S.watchlistCacheByID = nil
			S.watchlistCacheDirty = false
			S.watchlistCacheWlRef = nil
			S.watchlistCacheVer = nil
			S.watchlistCachePriceRev = priceRev
			S.watchlistCacheEcon = econ
			return S.watchlistCache
		end
		if type(wl.RegisterListener) == "function" and S.watchlistListenerReg ~= wl.RegisterListener then
			S.watchlistListenerReg = wl.RegisterListener
			pcall(wl.RegisterListener, onWatchlistChanged)
		end
		local wlVer = (type(wl.GetVersion) == "function" and wl.GetVersion()) or nil
		if wlVer ~= nil and S.watchlistCache ~= nil and not S.watchlistCacheDirty
			and S.watchlistCacheWlRef == wl
			and S.watchlistCacheVer == wlVer
			and S.watchlistCachePriceRev == priceRev
			and S.watchlistCacheEcon == econ then
			return S.watchlistCache
		end

		local entries = nil
		if type(wl.GetEntries) == "function" then
			local ok, list = pcall(wl.GetEntries)
			if ok and type(list) == "table" then entries = list end
		end
		if (not entries or #entries == 0) and type(wl.GetRows) == "function" then
			local ok, list = pcall(wl.GetRows)
			if ok and type(list) == "table" then entries = list end
		end

		local entN = (type(entries) == "table") and #entries or 0
		local entHash = 19
		if wlVer == nil and type(entries) == "table" then
			for i = 1, entN do
				local e = entries[i]
				if readable(e) and type(e) == "table" then
					local id = safeInt(e.itemID) or safeInt(e.outputItemID) or safeInt(e.resultItemID) or 0
					local uah = safeInt(e.unitAH) or 0
					entHash = (entHash * 31 + id * 7 + uah * 13 + i) % 2147483647
				end
			end
			if S.watchlistCache ~= nil and not S.watchlistCacheDirty
				and S.watchlistCacheWlRef == wl
				and S.watchlistCacheVer == nil
				and S.watchlistCachePriceRev == priceRev
				and S.watchlistCacheEcon == econ
				and S.watchlistCacheEntriesRef == entries
				and S.watchlistCacheEntriesCount == entN
				and S.watchlistCacheHash == entHash then
				return S.watchlistCache
			end
		end

		local out = {}
		local seen = {}
		local byID = {}
		if type(entries) == "table" then
			for i = 1, entN do
				local e = entries[i]
				if readable(e) and type(e) == "table" then
					local id = safeInt(e.itemID) or safeInt(e.outputItemID) or safeInt(e.resultItemID)
					if id and id > 0 and not seen[id] then
						seen[id] = true
						local key = makeItemKey(id)
						local fallbackUAH = safeInt(e.unitAH) or 0
						local row = {
							itemID = id,
							itemKey = key,
							sig = itemKeySig(key),
							name = (readable(e.name) and type(e.name) == "string" and e.name ~= "") and e.name or nil,
							quality = safeInt(e.quality),
							icon = nil,
							itemLevel = 0,
							isCommodity = nil,
							minPrice = fallbackUAH,
							totalQuantity = 0,
							sourceTag = "watchlist",
							_fallbackUnitAH = fallbackUAH,
							_needCanonicalPrice = true,
							_metaResolved = false,
						}
						out[#out + 1] = row
						byID[id] = row
					end
				end
			end
		end
		S.watchlistCache = out
		S.watchlistCacheByID = byID
		S.watchlistCacheDirty = false
		S.watchlistCacheWlRef = wl
		S.watchlistCacheVer = wlVer
		S.watchlistCachePriceRev = priceRev
		S.watchlistCacheEcon = econ
		S.watchlistCacheEntriesRef = entries
		S.watchlistCacheEntriesCount = entN
		S.watchlistCacheHash = entHash
		return out
	end

	local function buildRecentSourceList()
		local recList = ensureRecentStore()
		local priceRev = (ns.GetPriceDataRevision and tonumber(ns.GetPriceDataRevision())) or tonumber(ns.priceCacheEpoch) or 0
		local econ = (type(ns.DetectActiveEconomy) == "function" and ns.DetectActiveEconomy()) or ""
		if S.recentCache and not S.recentCacheDirty
			and S.recentCachePriceRev == priceRev
			and S.recentCacheEcon == econ
			and S.recentCacheStoreRef == recList then
			return S.recentCache
		end
		local out = {}
		local ids = S.recentCacheIDs
		if type(ids) ~= "table" then
			ids = {}
			S.recentCacheIDs = ids
		else
			for k in pairs(ids) do ids[k] = nil end
		end
		for i = 1, #recList do
			local r = recList[i]
			if type(r) == "table" and safeInt(r.itemID) and safeInt(r.itemID) > 0 then
				local key = makeItemKey(r.itemID, r.itemLevel, r.itemSuffix, r.battlePetSpeciesID)
				local meta = resolveItemMeta(r.itemID, key, r.name)
				local can = type(ns.GetCanonicalItemPrice) == "function" and ns.GetCanonicalItemPrice(r.itemID) or nil
				ids[r.itemID] = true
				out[#out + 1] = {
					itemID = r.itemID,
					itemKey = key,
					sig = itemKeySig(key),
					name = meta.name,
					quality = safeInt(r.quality) or meta.quality,
					icon = r.icon or meta.icon,
					itemLevel = safeInt(r.itemLevel) or meta.itemLevel,
					itemSuffix = safeInt(r.itemSuffix) or 0,
					isCommodity = (r.isCommodity ~= nil) and (r.isCommodity == true) or meta.isCommodity,
					maxStack = meta.maxStack,
					minPrice = (can and safeInt(can.price)) or 0,
					totalQuantity = (can and safeInt(can.listed)) or 0,
					sourceTag = "recent",
					_metaResolved = true,
				}
			end
		end
		S.recentCache = out
		S.recentCacheDirty = false
		S.recentCachePriceRev = priceRev
		S.recentCacheEcon = econ
		S.recentCacheStoreRef = recList
		return out
	end

	function AHBuyEngine.SetSource(src)
		if src ~= "search" and src ~= "cart" and src ~= "watchlist" and src ~= "recent" then
			return false
		end
		S.source = src
		notify("source_changed")
		return true
	end

	function AHBuyEngine.GetSourceItems(src)
		local which = src or S.source
		if which == "search" then
			return S.browseResults
		elseif which == "cart" then
			return buildCartSourceList()
		elseif which == "watchlist" then
			return buildWatchlistSourceList()
		elseif which == "recent" then
			return buildRecentSourceList()
		end
		return S.browseResults
	end

	-----------------------------------------------------------------------------------------------
	-- Selecting an Item & Running Live Search Query
	-----------------------------------------------------------------------------------------------
	local function sendSelectedItemQuery(immediate, reuseQueryGen, opts)
		local preserveNotice = (type(opts) == "table" and opts.preserveNotice == true)
		if not (S.selectedItem and S.selectedItemKey) then return false, "no_item" end
		if not isAHOpen() then
			setNotice("Open the Auction House to scan listings.", "warning")
			notify("search_blocked", immediate == true)
			return false, "ah_closed"
		end
		if isLegacyAH() then
			setNotice("Modern Auction House API required.", "danger")
			notify("search_blocked", immediate == true)
			return false, "legacy_ah"
		end
		local ah = _G.C_AuctionHouse
		if type(ah) ~= "table" or type(ah.SendSearchQuery) ~= "function" then
			setNotice("Auction House search API unavailable.", "danger")
			notify("search_blocked", immediate == true)
			return false, "no_api"
		end

		-- Defer SendSearchQuery for cold items whose commodity status is unknown until ITEM_KEY_ITEM_INFO_RECEIVED (or 1.5s fallback)
		if S.selectedItem.isCommodityUnknown == true then
			local refreshed = resolveItemMeta(S.selectedItem.itemID, S.selectedItemKey, S.selectedItem.name)
			if refreshed.isCommodity ~= nil then
				S.selectedItem.isCommodity = (refreshed.isCommodity == true)
				S.selectedItem.isCommodityUnknown = false
				S.selectedItem.name = refreshed.name
				S.selectedItem.quality = refreshed.quality
				S.selectedItem.icon = refreshed.icon
				if refreshed.itemLevel > 0 then S.selectedItem.itemLevel = refreshed.itemLevel end
				S.selectedItem.maxStack = refreshed.maxStack
			else
				if not reuseQueryGen then
					S.queryGen = S.queryGen + 1
				end
				local primeRec = {
					gen = S.queryGen,
					itemID = S.selectedItem.itemID,
					sig = S.selectedItemKeySig,
					startedAt = nowMono(),
				}
				S.pendingKeyPrime = primeRec
				if type(ah.GetItemKeyInfo) == "function" then
					pcall(ah.GetItemKeyInfo, S.selectedItemKey)
				end
				if _G.C_Item and type(_G.C_Item.RequestLoadItemDataByID) == "function" then
					pcall(_G.C_Item.RequestLoadItemDataByID, S.selectedItem.itemID)
				end
				armDelayedTimer(KEY_PRIME_TIMEOUT_SEC, function()
					if S.pendingKeyPrime ~= primeRec or S.queryGen ~= primeRec.gen then return end
					S.pendingKeyPrime = nil
					if not (S.selectedItem and S.selectedItem.itemID == primeRec.itemID) then return end
					local afterMeta = resolveItemMeta(S.selectedItem.itemID, S.selectedItemKey, S.selectedItem.name)
					S.selectedItem.isCommodityUnknown = false
					if afterMeta.isCommodity ~= nil then
						S.selectedItem.isCommodity = (afterMeta.isCommodity == true)
					end
					S.selectedItem.name = afterMeta.name
					if S.active and isAHOpen() then
						sendSelectedItemQuery(false, true, opts)
					end
				end)
				if not preserveNotice then
					setNotice("Loading item info for " .. tostring(S.selectedItem.name) .. "...", "info")
				end
				notify("search_priming", immediate == true)
				return true
			end
		end

		if not isAHThrottledReady(ah) then
			S.pendingSearch = nil
			releaseChannelIfIdle(false)
			local expectedGen = S.queryGen
			local expectedSig = S.selectedItemKeySig
			S.queuedThrottledAction = function()
				if S.queryGen ~= expectedGen or S.selectedItemKeySig ~= expectedSig then return end
				sendSelectedItemQuery(false, true, opts)
			end
			if not preserveNotice then
				setNotice("AH throttled - waiting to scan listings...", "warning")
			end
			notify("search_throttled", immediate == true)
			return false, "throttled"
		end

		local okCh, chErr = acquireChannel()
		if not okCh then
			if not preserveNotice then
				setNotice("Auction House busy (" .. tostring(chErr or "busy") .. "). Wait a moment.", "warning")
			end
			notify("channel_busy", immediate == true)
			return false, chErr or "channel_busy"
		end

		if not reuseQueryGen then
			S.queryGen = S.queryGen + 1
		end
		local isComm = (S.selectedItem.isCommodity == true)
		local sorts
		if isComm then
			SORT_COMM_SPEC[1].sortOrder = (_G.Enum and _G.Enum.AuctionHouseSortOrder and _G.Enum.AuctionHouseSortOrder.Price) or 0
			sorts = SORT_COMM_SPEC
		else
			SORT_ITEM_SPEC[1].sortOrder = (_G.Enum and _G.Enum.AuctionHouseSortOrder and _G.Enum.AuctionHouseSortOrder.Buyout) or 1
			sorts = SORT_ITEM_SPEC
		end

		local ps = {
			gen = S.queryGen,
			itemID = S.selectedItem.itemID,
			itemKey = S.selectedItemKey,
			sig = S.selectedItemKeySig,
			isCommodity = isComm,
			retriedEmpty = false,
			preserveNotice = preserveNotice,
			startedAt = nowMono(),
		}
		S.pendingSearch = ps

		local okSend, sendErr = pcall(ah.SendSearchQuery, S.selectedItemKey, sorts, true)
		if not okSend then
			if S.pendingSearch == ps then S.pendingSearch = nil end
			releaseChannelIfIdle(false)
			setNotice("Item query failed: " .. tostring(sendErr or "unknown"), "danger")
			notify("search_error", immediate == true)
			return false, "send_failed"
		end

		if S.pendingSearch == ps then
			armDelayedTimer(WATCHDOG_SEARCH_SEC, function()
				if S.pendingSearch == ps then
					S.pendingSearch = nil
					releaseChannelIfIdle(false)
					setNotice("Item search timed out - please retry.", "warning")
					notify("search_timeout")
				end
			end)
			if not preserveNotice then
				setNotice("Scanning live AH for " .. tostring(S.selectedItem.name) .. "...", "info")
			end
			notify("search_started", immediate == true)
		end
		return true
	end

	function AHBuyEngine.SelectItem(itemOrKey, opts)
		opts = type(opts) == "table" and opts or {}
		cancelCommodityQuote(true)
		clearConfirmations()
		S.pendingItemBuy = nil
		S.queryGen = S.queryGen + 1
		S.pendingSearch = nil
		S.pendingKeyPrime = nil
		S.browsePending = false
		S.browseLoadingMore = false
		S.queuedThrottledAction = nil
		releaseChannelIfIdle(false)

		local id, key, fallbackName, explicitComm, preferredQty = nil, nil, nil, nil, nil
		if type(itemOrKey) == "number" then
			id = safeInt(itemOrKey)
			key = makeItemKey(id)
		elseif readable(itemOrKey) and type(itemOrKey) == "table" then
			if type(itemOrKey.itemKey) == "table" then
				key = itemOrKey.itemKey
				id = safeInt(key.itemID) or safeInt(itemOrKey.itemID)
			else
				id = safeInt(itemOrKey.itemID)
				key = makeItemKey(id, itemOrKey.itemLevel, itemOrKey.itemSuffix, itemOrKey.battlePetSpeciesID)
			end
			fallbackName = readable(itemOrKey.name) and itemOrKey.name or nil
			if type(itemOrKey.isCommodity) == "boolean" then explicitComm = itemOrKey.isCommodity end
			preferredQty = safeInt(itemOrKey.remaining) or safeInt(itemOrKey.needed)
		end

		if not id or id <= 0 or not key then
			return false, "invalid_item"
		end

		local meta = resolveItemMeta(id, key, fallbackName)
		local isComm = explicitComm
		if isComm == nil then isComm = meta.isCommodity end
		local isCommUnknown = (isComm == nil)
		if isComm == nil then isComm = false end

		-- Strictly copy into isolated state; never hold reference to Cart items
		S.selectedItem = {
			itemID = id,
			itemKey = key,
			sig = itemKeySig(key),
			name = meta.name,
			quality = (type(itemOrKey) == "table" and safeInt(itemOrKey.quality)) or meta.quality,
			icon = (type(itemOrKey) == "table" and itemOrKey.icon) or meta.icon,
			itemLevel = (type(itemOrKey) == "table" and safeInt(itemOrKey.itemLevel)) or meta.itemLevel,
			itemSuffix = safeInt(key.itemSuffix) or 0,
			maxStack = meta.maxStack or (isComm and 20 or 1),
			isCommodity = isComm,
			isCommodityUnknown = isCommUnknown,
			itemLink = meta.itemLink,
			cartRemaining = preferredQty,
		}
		S.selectedItemKey = key
		S.selectedItemKeySig = S.selectedItem.sig
		wipePooledRows(S.commodityListings, S.commRowPool)
		wipePooledRows(S.itemListings, S.itemRowPool)
		S.listingsScanned = false
		S.totalBuyableQty = 0
		S.selectedAuctionID = nil
		S.selectedQty = math.max(1, safeInt(opts.qty) or preferredQty or 1)

		recordRecent(S.selectedItem)
		refreshMarketIntel(id, nil)

		if opts.noQuery then
			notify("item_selected", opts.immediate == true)
			return true
		end
		return sendSelectedItemQuery(opts.immediate == true, true)
	end

	function AHBuyEngine.RefreshSelected()
		if not S.selectedItem then return false, "no_item" end
		cancelCommodityQuote(true)
		clearConfirmations()
		return sendSelectedItemQuery()
	end

	-----------------------------------------------------------------------------------------------
	-- Quantity Selection & Tier Clicks
	-----------------------------------------------------------------------------------------------
	function AHBuyEngine.SetQuantity(qty)
		local q = math.max(0, math.floor(tonumber(qty) or 0))
		if S.listingsScanned and S.totalBuyableQty > 0 and q > S.totalBuyableQty then
			q = S.totalBuyableQty
		end
		local changed = (q ~= S.selectedQty)
		S.selectedQty = q
		if changed then
			cancelCommodityQuote(true)
			S.spikeConfirm = nil
		end
		refreshCommoditySelectionFlags()
		if changed then
			releaseChannelIfIdle(false)
			notify("qty_changed")
		end
		return S.selectedQty
	end

	function AHBuyEngine.SelectCommodityTier(tierIndex)
		local idx = safeInt(tierIndex)
		if not idx or idx < 1 or idx > #S.commodityListings then return false end
		local cum = 0
		for i = 1, idx do
			cum = cum + (S.commodityListings[i].buyableQty or 0)
		end
		if cum <= 0 then
			setNotice("Selected tier contains only your own auctions.", "warning")
			notify("tier_own_only")
			return false
		end
		cancelCommodityQuote(true)
		S.spikeConfirm = nil
		S.selectedQty = cum
		refreshCommoditySelectionFlags()
		releaseChannelIfIdle(false)
		notify("tier_selected")
		return true
	end

	function AHBuyEngine.SetQuickQuantity(preset)
		if not (S.selectedItem and S.selectedItem.isCommodity) then return 0 end
		local maxBuy = S.totalBuyableQty
		local target = 1
		if preset == "1" or preset == 1 then
			target = 1
		elseif preset == "5" or preset == 5 then
			target = 5
		elseif preset == "20" or preset == 20 then
			target = 20
		elseif preset == "stack" then
			target = math.max(1, safeInt(S.selectedItem.maxStack) or 20)
		elseif preset == "all_cheap" then
			local cheapest = nil
			for i = 1, #S.commodityListings do
				local r = S.commodityListings[i]
				if r.buyableQty > 0 and r.unitPrice > 0 then
					cheapest = r.unitPrice
					break
				end
			end
			if cheapest then
				local cap = math.floor(cheapest * 1.10 + 0.5)
				if S.marketRef and S.marketRef > 0 and cheapest <= S.marketRef then
					cap = math.max(cap, S.marketRef)
				end
				local sum = 0
				for i = 1, #S.commodityListings do
					local r = S.commodityListings[i]
					if r.buyableQty > 0 and r.unitPrice <= cap then
						sum = sum + r.buyableQty
					end
				end
				target = math.max(1, sum)
			else
				target = 0
			end
		else
			target = safeInt(preset) or 1
		end
		if maxBuy > 0 then
			target = math.min(target, maxBuy)
		elseif S.listingsScanned then
			target = 0
		end
		return AHBuyEngine.SetQuantity(target)
	end

	function AHBuyEngine.SelectItemAuction(auctionID)
		local aid = safeInt(auctionID)
		if not aid then return false end
		for i = 1, #S.itemListings do
			local rec = S.itemListings[i]
			if rec.auctionID == aid then
				S.selectedAuctionID = aid
				S.ownAltConfirm = nil
				if (not rec.containsOwnerItem) and (rec.unitPrice or 0) > 0 then
					updateVendorNoticeIfApplicable(rec.unitPrice, true)
				else
					S.vendorAlert = nil
				end
				notify("auction_selected")
				return true
			end
		end
		return false
	end

	local function getSelectedItemAuction()
		if not S.selectedAuctionID then return nil end
		for i = 1, #S.itemListings do
			if S.itemListings[i].auctionID == S.selectedAuctionID then
				return S.itemListings[i]
			end
		end
		return nil
	end

	-----------------------------------------------------------------------------------------------
	-- Commodity 2-Step Buy & Non-Commodity Buyout
	-----------------------------------------------------------------------------------------------
	function AHBuyEngine.StartCommodityBuy()
		if not isAHOpen() then return false, "ah_closed" end
		if isLegacyAH() then return false, "legacy_ah" end
		if not (S.selectedItem and S.selectedItem.isCommodity) then return false, "not_commodity" end
		if S.quote ~= nil then return false, "quote_active" end

		local qty = safeInt(S.selectedQty) or 0
		if qty <= 0 then
			setNotice("Enter a quantity greater than 0.", "warning")
			notify("buy_blocked")
			return false, "invalid_qty"
		end
		local cost = computeCommodityCost(qty)
		if cost.filledQty < qty then
			setNotice("Not enough buyable units listed for that quantity.", "warning")
			notify("buy_blocked")
			return false, "insufficient_stock"
		end
		local money = getPlayerMoney()
		if money ~= nil and cost.totalPrice > money then
			setNotice("Not enough gold for this purchase.", "danger")
			notify("buy_blocked")
			return false, "insufficient_money"
		end

		-- Auctionator >= 50% pre-quote spread guard -> inline confirmation morph on Buy button
		if cost.hasWideSpread then
			local now = nowMono()
			local sc = S.spikeConfirm
			local confirmed = (sc ~= nil and sc.itemID == S.selectedItem.itemID and sc.qty == qty and now <= (sc.expiresAt or 0))
			if not confirmed then
				local newSc = {
					itemID = S.selectedItem.itemID,
					qty = qty,
					minUnit = cost.minUnitPrice,
					maxUnit = cost.maxUnitPrice,
					spreadPct = cost.spreadPct,
					expiresAt = now + SPIKE_CONFIRM_TTL,
				}
				S.spikeConfirm = newSc
				armDelayedTimer(SPIKE_CONFIRM_TTL + 0.05, function()
					if S.spikeConfirm == newSc then
						S.spikeConfirm = nil
						notify("confirm_expired")
					end
				end)
				setNotice(string.format(
					"Wide price spread (+%d%%: %s to %s ea)! Click Buy again to confirm.",
					math.floor(cost.spreadPct + 0.5),
					formatMoneyPlain(cost.minUnitPrice),
					formatMoneyPlain(cost.maxUnitPrice)
				), "warning")
				notify("spike_confirm_armed")
				return false, "confirm_spike"
			end
			S.spikeConfirm = nil
		end

		local ah = _G.C_AuctionHouse
		if type(ah) ~= "table" or type(ah.StartCommoditiesPurchase) ~= "function" then
			return false, "no_api"
		end
		local okCh, chErr = acquireChannel()
		if not okCh then
			setNotice("Auction House busy (" .. tostring(chErr or "busy") .. ").", "warning")
			notify("channel_busy")
			return false, chErr or "channel_busy"
		end

		S.quoteSerial = (S.quoteSerial or 0) + 1
		local q = {
			serial = S.quoteSerial,
			watchdogSerial = 0,
			state = "quoting",
			itemID = S.selectedItem.itemID,
			qty = qty,
			expectedUnitPrice = cost.unitPrice,
			expectedMaxUnit = cost.maxUnitPrice,
			expectedTotal = cost.totalPrice,
			quotedUnit = nil,
			quotedAvgUnit = nil,
			quotedTotal = nil,
			priceJumped = false,
			startedAt = nowMono(),
		}
		S.quote = q
		armQuoteWatchdog(q, WATCHDOG_BUY_SEC, false)

		local okStart, errStart = pcall(ah.StartCommoditiesPurchase, q.itemID, qty)
		if not okStart then
			if S.quote == q then S.quote = nil end
			releaseChannelIfIdle(false)
			setNotice("Start purchase failed: " .. tostring(errStart or "unknown"), "danger")
			notify("buy_error")
			return false, "start_failed"
		end

		if S.quote ~= q or q.state ~= "quoting" then
			return true
		end

		setNotice(string.format("Requesting quote for %dx %s...", qty, tostring(S.selectedItem and S.selectedItem.name or "Item")), "info")
		notify("quote_started")
		return true
	end

	function AHBuyEngine.ConfirmCommodityBuy()
		if not isAHOpen() then
			cancelCommodityQuote(true)
			releaseChannelIfIdle(false)
			return false, "ah_closed"
		end
		local q = S.quote
		if not (q and (q.state == "awaiting_confirm" or q.state == "price_jump")) then
			return false, "no_quote"
		end
		local ah = _G.C_AuctionHouse
		if type(ah) ~= "table" or type(ah.ConfirmCommoditiesPurchase) ~= "function" then
			return false, "no_api"
		end

		-- Re-check server quote duration right before ConfirmCommoditiesPurchase
		if type(ah.GetQuoteDurationRemaining) == "function" then
			local okR, rem = pcall(ah.GetQuoteDurationRemaining)
			local remNum = okR and safeNum(rem, true) or nil
			if remNum ~= nil and remNum <= 0 then
				cancelCommodityQuote(true)
				releaseChannelIfIdle(false)
				setNotice("Commodity quote expired - click Buy to request a new quote.", "warning")
				notify("quote_expired")
				return false, "quote_expired"
			end
		end

		local money = getPlayerMoney()
		if money ~= nil and q.quotedTotal and q.quotedTotal > money then
			cancelCommodityQuote(true)
			releaseChannelIfIdle(false)
			setNotice("Not enough gold to confirm purchase.", "danger")
			notify("insufficient_money")
			return false, "insufficient_money"
		end

		-- Guarantee AHChannel owner is "ah_buy" so CartBuyer hooks ignore this purchase
		local okCh, chErr = acquireChannel()
		if not okCh then
			return false, chErr or "channel_busy"
		end

		q.state = "confirming"
		armQuoteWatchdog(q, WATCHDOG_BUY_SEC, false)
		local okConf, errConf = pcall(ah.ConfirmCommoditiesPurchase, q.itemID, q.qty)
		if not okConf then
			if S.quote == q then S.quote = nil end
			releaseChannelIfIdle(false)
			setNotice("Confirm purchase failed: " .. tostring(errConf or "unknown"), "danger")
			notify("confirm_error")
			return false, "confirm_failed"
		end

		if S.quote ~= q or q.state ~= "confirming" then
			return true
		end

		setNotice(string.format("Confirming purchase of %dx %s...", q.qty, tostring(S.selectedItem and S.selectedItem.name or "Item")), "info")
		notify("commodity_confirming")
		return true
	end

	function AHBuyEngine.BuyItemAuction(auctionID)
		if not isAHOpen() then return false, "ah_closed" end
		if isLegacyAH() then return false, "legacy_ah" end
		if S.pendingItemBuy ~= nil then return false, "buy_in_flight" end

		local target = nil
		if auctionID ~= nil then
			local aid = safeInt(auctionID)
			for i = 1, #S.itemListings do
				if S.itemListings[i].auctionID == aid then
					target = S.itemListings[i]
					S.selectedAuctionID = aid
					break
				end
			end
		else
			target = getSelectedItemAuction()
		end
		if not target then
			setNotice("Select an auction to buy.", "warning")
			notify("buy_blocked")
			return false, "no_auction"
		end

		-- Block self-purchase unconditionally
		if target.containsOwnerItem == true then
			setNotice("Blocked: cannot purchase your own auction.", "danger")
			notify("self_buy_blocked")
			return false, "own_auction"
		end

		local buyout = safeInt(target.buyoutAmount) or 0
		if buyout <= 0 then
			setNotice("Selected auction has no Buyout price.", "warning")
			notify("no_buyout")
			return false, "no_buyout"
		end

		local money = getPlayerMoney()
		if money ~= nil and buyout > money then
			setNotice("Not enough gold for this buyout.", "danger")
			notify("insufficient_money")
			return false, "insufficient_money"
		end

		-- Own-alt 4s inline confirmation morph
		if target.ownAltName ~= nil or target.containsAccountItem == true then
			local now = nowMono()
			local ac = S.ownAltConfirm
			local confirmed = (ac ~= nil and ac.auctionID == target.auctionID and now <= (ac.expiresAt or 0))
			if not confirmed then
				local altLabel = tostring(target.ownAltName or "Own Alt")
				local newAc = {
					auctionID = target.auctionID,
					altName = altLabel,
					expiresAt = now + OWN_ALT_CONFIRM_TTL,
				}
				S.ownAltConfirm = newAc
				armDelayedTimer(OWN_ALT_CONFIRM_TTL + 0.05, function()
					if S.ownAltConfirm == newAc then
						S.ownAltConfirm = nil
						notify("confirm_expired")
					end
				end)
				setNotice(string.format("Own alt listing (%s)! Click Buyout again within 4s to confirm.", altLabel), "warning")
				notify("own_alt_confirm_armed")
				return false, "confirm_own_alt"
			end
			S.ownAltConfirm = nil
		end

		local ah = _G.C_AuctionHouse
		if type(ah) ~= "table" or type(ah.PlaceBid) ~= "function" then
			return false, "no_api"
		end

		-- Seed Analytics.Capture cache BEFORE hardware-click PlaceBid so AH_BUY ledger never loses rows
		local cap = ns.Analytics and ns.Analytics.Capture
		if cap and type(cap.CacheAuctionInfo) == "function" then
			local lotQty = math.max(1, safeInt(target.lotQty) or safeInt(target.quantity) or 1)
			local seedInfo = {}
			if readable(target.rawInfo) and type(target.rawInfo) == "table" then
				for k, v in pairs(target.rawInfo) do
					seedInfo[k] = v
				end
			else
				seedInfo.auctionID = target.auctionID
				seedInfo.itemKey = target.itemKey or S.selectedItemKey
				seedInfo.itemLink = target.itemLink
				seedInfo.buyoutAmount = buyout
				seedInfo.bidAmount = target.bidAmount
				seedInfo.owners = target.owners
			end
			seedInfo.auctionID = seedInfo.auctionID or target.auctionID
			seedInfo.itemKey = seedInfo.itemKey or target.itemKey or S.selectedItemKey
			seedInfo.quantity = lotQty
			pcall(cap.CacheAuctionInfo, seedInfo, S.selectedItemKey)
		end

		-- Guarantee AHChannel owner is "ah_buy" so CartBuyer hooks ignore this PlaceBid
		local okCh, chErr = acquireChannel()
		if not okCh then
			setNotice("Auction House busy (" .. tostring(chErr or "busy") .. ").", "warning")
			notify("channel_busy")
			return false, chErr or "channel_busy"
		end

		S.itemBuySerial = (S.itemBuySerial or 0) + 1
		local pb = {
			serial = S.itemBuySerial,
			auctionID = target.auctionID,
			buyoutAmount = buyout,
			itemID = S.selectedItem and S.selectedItem.itemID or (target.itemKey and target.itemKey.itemID),
			name = S.selectedItem and S.selectedItem.name or "Item",
			startedAt = nowMono(),
		}
		S.pendingItemBuy = pb
		armDelayedTimer(WATCHDOG_BUY_SEC, function()
			if S.pendingItemBuy == pb then
				S.pendingItemBuy = nil
				S.ownAltConfirm = nil
				releaseChannelIfIdle(false)
				setNotice("Auction buyout timed out - please check listings.", "warning")
				notify("item_buy_timeout")
			end
		end)

		local okBid, errBid = pcall(ah.PlaceBid, target.auctionID, buyout)
		if not okBid then
			if S.pendingItemBuy == pb then S.pendingItemBuy = nil end
			releaseChannelIfIdle(false)
			setNotice("Buyout failed: " .. tostring(errBid or "unknown"), "danger")
			notify("buyout_error")
			return false, "place_bid_failed"
		end

		if S.pendingItemBuy ~= pb then
			return true
		end

		setNotice(string.format("Buying %s for %s...", tostring(pb.name), formatMoneyPlain(buyout)), "info")
		notify("item_buying")
		return true
	end

	function AHBuyEngine.ExecutePrimaryAction()
		local pa = AHBuyEngine.GetPrimaryAction()
		if not (pa and pa.enabled) then
			return false, pa and pa.reason or "disabled"
		end
		if pa.action == "confirm_commodity" then
			return AHBuyEngine.ConfirmCommodityBuy()
		elseif pa.action == "buy_commodity" then
			return AHBuyEngine.StartCommodityBuy()
		elseif pa.action == "buy_item" then
			return AHBuyEngine.BuyItemAuction()
		end
		return false, "no_action"
	end

	function AHBuyEngine.CancelPending(reason)
		local hadQuote = cancelCommodityQuote(true)
		local hadConf = (S.spikeConfirm ~= nil or S.ownAltConfirm ~= nil)
		local hadSearch = (S.pendingSearch ~= nil or S.pendingKeyPrime ~= nil or S.browsePending or S.browseLoadingMore or S.queuedThrottledAction ~= nil)
		clearConfirmations()
		S.queryGen = S.queryGen + 1
		S.pendingSearch = nil
		S.pendingKeyPrime = nil
		S.browsePending = false
		S.browseLoadingMore = false
		S.queuedThrottledAction = nil
		if S.pendingItemBuy ~= nil and reason == "force" then
			S.pendingItemBuy = nil
		end
		releaseChannelIfIdle(false)
		if hadQuote or hadConf or hadSearch then
			setNotice("Purchase cancelled.", "info")
			notify("cancelled")
			return true
		end
		return false
	end

	local function setPrimaryAction(action, label, enabled, style, reason)
		local pa = S.primaryAction
		if not pa then
			pa = {}
			S.primaryAction = pa
		end
		pa.action = action
		pa.label = label
		pa.enabled = enabled
		pa.style = style
		pa.reason = reason
		return pa
	end

	function AHBuyEngine.GetPrimaryAction(precomputedCost)
		if not isAHOpen() then
			return setPrimaryAction("none", "Buy", false, "disabled", "ah_closed")
		end
		if isLegacyAH() then
			return setPrimaryAction("none", "Buy", false, "disabled", "legacy_ah")
		end
		if not S.selectedItem then
			return setPrimaryAction("none", "Buy", false, "disabled", "no_item")
		end
		if (S.pendingSearch ~= nil or S.pendingKeyPrime ~= nil) and not S.listingsScanned then
			return setPrimaryAction("none", "Scanning...", false, "disabled", "scanning")
		end

		local now = nowMono()
		if S.selectedItem.isCommodity then
			if S.quote then
				if S.quote.state == "confirming" then
					return setPrimaryAction("none", "Buying...", false, "disabled", "confirming")
				elseif S.quote.state == "quoting" then
					return setPrimaryAction("none", "Quoting...", false, "disabled", "quoting")
				elseif S.quote.state == "price_jump" then
					return setPrimaryAction("confirm_commodity", "Price Jump! Confirm?", true, "warning", nil)
				elseif S.quote.state == "awaiting_confirm" then
					return setPrimaryAction("confirm_commodity", "Confirm Buy [Space]", true, "confirm", nil)
				end
			end
			local qty = safeInt(S.selectedQty) or 0
			if qty <= 0 then
				return setPrimaryAction("buy_commodity", "Buy", false, "disabled", "invalid_qty")
			end
			local cost = (type(precomputedCost) == "table" and precomputedCost.requestedQty == qty)
				and precomputedCost or computeCommodityCost(qty)
			if cost.filledQty < qty then
				return setPrimaryAction("buy_commodity", "Buy", false, "disabled", "insufficient_stock")
			end
			local money = getPlayerMoney()
			if money ~= nil and cost.totalPrice > money then
				return setPrimaryAction("buy_commodity", "Not Enough Gold", false, "disabled", "insufficient_money")
			end
			local sc = S.spikeConfirm
			if sc and sc.itemID == S.selectedItem.itemID and sc.qty == qty and now <= (sc.expiresAt or 0) then
				return setPrimaryAction(
					"buy_commodity",
					string.format(">50%% Spike (+%d%%)! Confirm?", math.floor((sc.spreadPct or 50) + 0.5)),
					true,
					"warning",
					nil
				)
			end
			return setPrimaryAction("buy_commodity", "Buy", true, "buy", nil)
		end

		-- Non-commodity gear/item
		if S.pendingItemBuy ~= nil then
			return setPrimaryAction("none", "Buying...", false, "disabled", "buying")
		end
		local sel = getSelectedItemAuction()
		if not sel then
			return setPrimaryAction("buy_item", "Buyout", false, "disabled", "no_auction")
		end
		if sel.containsOwnerItem then
			return setPrimaryAction("none", "Own Auction", false, "disabled", "own_auction")
		end
		if (sel.buyoutAmount or 0) <= 0 then
			return setPrimaryAction("none", "Bid Only", false, "disabled", "no_buyout")
		end
		local money = getPlayerMoney()
		if money ~= nil and sel.buyoutAmount > money then
			return setPrimaryAction("buy_item", "Not Enough Gold", false, "disabled", "insufficient_money")
		end
		local ac = S.ownAltConfirm
		if ac and ac.auctionID == sel.auctionID and now <= (ac.expiresAt or 0) then
			return setPrimaryAction("buy_item", "Own Alt! Confirm?", true, "warning", nil)
		end
		return setPrimaryAction("buy_item", "Buyout [Space]", true, "buy", nil)
	end

	local BUY_AH_UI_ERROR_GLOBALS = {
		"ERR_AUCTION_DATABASE_ERROR",
		"ERR_AUCTION_HOUSE_UNAVAILABLE",
		"ERR_AUCTION_HOUSE_BUSY",
		"ERR_AUCTION_HOUSE_THROTTLED",
		"ERR_AUCTION_REMOVED",
		"ERR_AUCTION_HIGHER_BID",
		"ERR_AUCTION_MIN_BID",
		"ERR_AUCTION_BID_OWN",
		"ERR_AUCTION_OUTBID",
		"ERR_AUCTION_EXPIRED",
		"ERR_AUCTION_COMMODITY_PURCHASE_FAILED",
		"ERR_AUCTION_ITEM_NOT_FOUND",
		"ERR_AUCTION_BID_INCREMENT",
		"ERR_NOT_ENOUGH_MONEY",
		"ERR_ITEM_NOT_FOUND",
		"ERR_INV_FULL",
	}

	local function isBuyAHUIError(msg)
		if not readable(msg) or type(msg) ~= "string" or msg == "" then return false end
		for i = 1, #BUY_AH_UI_ERROR_GLOBALS do
			local val = _G[BUY_AH_UI_ERROR_GLOBALS[i]]
			if readable(val) and type(val) == "string" and val ~= "" and msg == val then
				return true
			end
		end
		local lower = msg:lower()
		return lower:find("%f[%a]auction%f[%A]") ~= nil
			or lower:find("%f[%a]commodity%f[%A]") ~= nil
			or lower:find("%f[%a]commodities%f[%A]") ~= nil
			or lower:find("%f[%a]buyout%f[%A]") ~= nil
			or lower:find("%f[%a]outbid%f[%A]") ~= nil
			or lower:find("higher bid", 1, true) ~= nil
			or lower:find("minimum bid", 1, true) ~= nil
			or lower:find("bid on your own", 1, true) ~= nil
			or lower:find("not enough money", 1, true) ~= nil
			or lower:find("item not found", 1, true) ~= nil
			or lower:find("inventory is full", 1, true) ~= nil
			or lower:find("auction house is throttled", 1, true) ~= nil
			or lower:find("auction house is busy", 1, true) ~= nil
	end

	local function pruneItemListingByID(auctionID, isPurchase)
		local removed = false
		local bucketNeedsRefresh = false
		for i = #S.itemListings, 1, -1 do
			local rec = S.itemListings[i]
			if rec.auctionID == auctionID then
				local lotQty = math.max(1, safeInt(rec.lotQty) or safeInt(rec.quantity) or 1)
				local bCount = math.max(lotQty, safeInt(rec.bucketCount) or lotQty)
				if isPurchase and bCount > lotQty then
					rec.bucketCount = math.max(0, bCount - lotQty)
					bucketNeedsRefresh = true
				else
					local pruned = table.remove(S.itemListings, i)
					if type(pruned) == "table" and type(S.itemRowPool) == "table" and #S.itemRowPool < 200 then
						pruned.rawInfo = nil
						pruned.itemKey = nil
						pruned.owners = nil
						S.itemRowPool[#S.itemRowPool + 1] = pruned
					end
					removed = true
				end
				break
			end
		end
		S.totalBuyableQty = #S.itemListings
		if removed and S.selectedAuctionID == auctionID then
			S.selectedAuctionID = nil
			for i = 1, #S.itemListings do
				if (not S.itemListings[i].containsOwnerItem) and S.itemListings[i].buyoutAmount > 0 then
					S.selectedAuctionID = S.itemListings[i].auctionID
					break
				end
			end
			if not S.selectedAuctionID and S.itemListings[1] then
				S.selectedAuctionID = S.itemListings[1].auctionID
			end
		end
		-- Re-evaluate or clear S.vendorAlert against remaining selected/cheapest buyable listing
		local evalUnit = nil
		local sel = getSelectedItemAuction()
		if sel and (not sel.containsOwnerItem) and (sel.unitPrice or 0) > 0 then
			evalUnit = sel.unitPrice
		else
			for i = 1, #S.itemListings do
				local r = S.itemListings[i]
				if (not r.containsOwnerItem) and (r.unitPrice or 0) > 0 then
					if evalUnit == nil or r.unitPrice < evalUnit then
						evalUnit = r.unitPrice
					end
				end
			end
		end
		if evalUnit and evalUnit > 0 then
			updateVendorNoticeIfApplicable(evalUnit, true)
		else
			S.vendorAlert = nil
		end
		return removed, bucketNeedsRefresh
	end

	-----------------------------------------------------------------------------------------------
	-- Event Handling (Browse, Search, Commodity Quote/Confirm, Item Buyout, Errors)
	-----------------------------------------------------------------------------------------------
	function AHBuyEngine.HandleEvent(event, arg1, arg2)
		if not readable(event) or type(event) ~= "string" then return false end

		if event == "AUCTION_HOUSE_CLOSED" then
			AHBuyEngine.OnAuctionHouseClosed()
			return true
		elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
			if not S.browsePending then return false end
			if isForeignChannelOwner() then return false end
			S.browsePending = false
			S.browseLoadingMore = false
			local ah = _G.C_AuctionHouse
			local rows = (type(ah) == "table" and type(ah.GetBrowseResults) == "function")
				and ah.GetBrowseResults() or {}
			ingestBrowseRows(rows, false)
			releaseChannelIfIdle(false)
			setNotice(string.format("Found %d matching items%s.", #S.browseResults, S.browseHasMore and " (more available)" or ""), "info")
			notify("browse_updated")
			return true
		elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
			if not S.browseLoadingMore and not S.browsePending then return false end
			if isForeignChannelOwner() then return false end
			S.browsePending = false
			S.browseLoadingMore = false
			ingestBrowseRows(arg1, true)
			releaseChannelIfIdle(false)
			setNotice(string.format("Loaded %d matching items%s.", #S.browseResults, S.browseHasMore and " (more available)" or ""), "info")
			notify("browse_added")
			return true
		elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
			if not S.browsePending and not S.browseLoadingMore then return false end
			if isForeignChannelOwner() then return false end
			S.browsePending = false
			S.browseLoadingMore = false
			releaseChannelIfIdle(false)
			setNotice("Auction House search failed - try again.", "warning")
			notify("browse_failed")
			return true
		elseif event == "OWNED_AUCTIONS_UPDATED" then
			S.ownAltSet = nil
			return false
		elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
			local id = safeInt(arg1)
			if not id or id <= 0 then return false end
			local updated = false
			if S.recentCacheIDs and S.recentCacheIDs[id] then
				S.recentCacheDirty = true
				updated = true
			end
			local cartRow = S.cartCacheByID and S.cartCacheByID[id] or nil
			if type(cartRow) == "table" and cartRow._metaResolved then
				resolveItemMetaInto(cartRow, id, cartRow.itemKey, cartRow.name)
				updated = true
			end
			local wlRow = S.watchlistCacheByID and S.watchlistCacheByID[id] or nil
			if type(wlRow) == "table" and wlRow._metaResolved then
				resolveItemMetaInto(wlRow, id, wlRow.itemKey, wlRow.name)
				updated = true
			end
			local bucket = S.browseByItemID[id]
			if type(bucket) == "table" then
				if bucket._isBucket then
					for i = 1, #bucket do
						local row = bucket[i]
						resolveItemMetaInto(row, id, row.itemKey, row.name)
						updated = true
					end
				else
					resolveItemMetaInto(bucket, id, bucket.itemKey, bucket.name)
					updated = true
				end
			end
			local shouldDispatchPrimed = false
			local shouldRequeryFlip = false
			if S.selectedItem and S.selectedItem.itemID == id then
				local prevIsComm = S.selectedItem.isCommodity
				local meta = resolveItemMeta(id, S.selectedItemKey, S.selectedItem.name)
				S.selectedItem.name = meta.name
				S.selectedItem.quality = meta.quality
				S.selectedItem.icon = meta.icon
				if meta.itemLevel > 0 then S.selectedItem.itemLevel = meta.itemLevel end
				if meta.isCommodity ~= nil then
					S.selectedItem.isCommodity = meta.isCommodity
					S.selectedItem.isCommodityUnknown = false
				end
				S.selectedItem.maxStack = meta.maxStack
				updated = true
				if S.pendingKeyPrime and S.pendingKeyPrime.itemID == id and S.pendingKeyPrime.gen == S.queryGen then
					S.pendingKeyPrime = nil
					S.selectedItem.isCommodityUnknown = false
					shouldDispatchPrimed = true
				elseif meta.isCommodity ~= nil and prevIsComm ~= meta.isCommodity
					and S.active and isAHOpen() and S.quote == nil and S.pendingItemBuy == nil
					and (not S.listingsScanned or (#S.itemListings == 0 and #S.commodityListings == 0)) then
					shouldRequeryFlip = true
				end
			end
			if updated then
				notify("item_key_info")
			end
			if shouldDispatchPrimed and isAHOpen() then
				sendSelectedItemQuery(false, true)
			elseif shouldRequeryFlip then
				S.pendingSearch = nil
				releaseChannelIfIdle(false)
				sendSelectedItemQuery(false, false)
			end
			return updated
		elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" or event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
			if isForeignChannelOwner() then return false end
			local id = safeInt(arg1)
			if not id or id <= 0 then return false end
			local ps = S.pendingSearch
			if ps then
				if ps.itemID ~= id or ps.gen ~= S.queryGen then
					return false
				end
				local ah = _G.C_AuctionHouse
				if not ps.retriedEmpty and type(ah) == "table" and type(ah.HasFullCommoditySearchResults) == "function" then
					local cnt = (type(ah.GetNumCommoditySearchResults) == "function")
						and (safeInt(ah.GetNumCommoditySearchResults(id)) or 0) or 0
					local okF, full = pcall(ah.HasFullCommoditySearchResults, id)
					if cnt == 0 and okF and readable(full) and full == false then
						ps.retriedEmpty = true
						if type(ah.SendSearchQuery) == "function" then
							SORT_COMM_SPEC[1].sortOrder = (_G.Enum and _G.Enum.AuctionHouseSortOrder and _G.Enum.AuctionHouseSortOrder.Price) or 0
							local okRetry = pcall(ah.SendSearchQuery, ps.itemKey, SORT_COMM_SPEC, true)
							if okRetry then
								return true
							end
						end
					end
				end
				S.pendingSearch = nil
				if S.selectedItem and S.selectedItem.itemID == id then
					S.selectedItem.isCommodity = true
					S.selectedItem.isCommodityUnknown = false
				end
			else
				if not (S.active and S.selectedItem and S.selectedItem.itemID == id and S.selectedItem.isCommodity
					and S.quote == nil and S.pendingItemBuy == nil) then
					return false
				end
			end
			processCommodityResults(id, ps and ps.preserveNotice == true)
			releaseChannelIfIdle(false)
			notify("commodity_results")
			return true
		elseif event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
			if isForeignChannelOwner() then return false end
			if not readable(arg1) or type(arg1) ~= "table" then return false end
			local key = arg1
			local id = safeInt(key.itemID)
			if not id or id <= 0 then return false end
			local ps = S.pendingSearch
			if ps then
				local reqLvl = safeInt(ps.itemKey and ps.itemKey.itemLevel) or 0
				local reqSuf = safeInt(ps.itemKey and ps.itemKey.itemSuffix) or 0
				local retLvl = safeInt(key.itemLevel) or 0
				local retSuf = safeInt(key.itemSuffix) or 0
				local lvlMismatch = (reqLvl > 0 and retLvl > 0 and reqLvl ~= retLvl)
				local sufMismatch = (reqSuf ~= 0 and retSuf ~= 0 and reqSuf ~= retSuf)
				if ps.gen ~= S.queryGen or ps.itemID ~= id or lvlMismatch or sufMismatch then
					return false
				end
				local ah = _G.C_AuctionHouse
				if not ps.retriedEmpty and type(ah) == "table" and type(ah.HasFullItemSearchResults) == "function" then
					local cnt = (type(ah.GetNumItemSearchResults) == "function")
						and (safeInt(ah.GetNumItemSearchResults(key)) or 0) or 0
					local okF, full = pcall(ah.HasFullItemSearchResults, key)
					if cnt == 0 and okF and readable(full) and full == false then
						ps.retriedEmpty = true
						if type(ah.SendSearchQuery) == "function" then
							SORT_ITEM_SPEC[1].sortOrder = (_G.Enum and _G.Enum.AuctionHouseSortOrder and _G.Enum.AuctionHouseSortOrder.Buyout) or 1
							local okRetry = pcall(ah.SendSearchQuery, ps.itemKey, SORT_ITEM_SPEC, true)
							if okRetry then
								return true
							end
						end
					end
				end
				S.pendingSearch = nil
				if S.selectedItem and S.selectedItem.itemID == id then
					S.selectedItem.isCommodity = false
					S.selectedItem.isCommodityUnknown = false
				end
			else
				if not (S.active and S.selectedItem and S.selectedItem.itemID == id and not S.selectedItem.isCommodity
					and S.quote == nil and S.pendingItemBuy == nil) then
					return false
				end
				local selLvl = safeInt(S.selectedItemKey and S.selectedItemKey.itemLevel) or 0
				local selSuf = safeInt(S.selectedItemKey and S.selectedItemKey.itemSuffix) or 0
				local retLvl = safeInt(key.itemLevel) or 0
				local retSuf = safeInt(key.itemSuffix) or 0
				if (selLvl > 0 and retLvl > 0 and selLvl ~= retLvl) or (selSuf ~= retSuf) then
					return false
				end
			end
			processItemResults(key, ps and ps.preserveNotice == true)
			releaseChannelIfIdle(false)
			notify("item_results")
			return true
		elseif event == "COMMODITY_PRICE_UPDATED" then
			if isForeignChannelOwner() then return false end
			local q = S.quote
			if not (q and (q.state == "quoting" or q.state == "awaiting_confirm" or q.state == "price_jump")) then
				return false
			end
			local unit = safeInt(arg1)
			local total = safeInt(arg2)
			if not unit or unit <= 0 or not total or total <= 0 then
				cancelCommodityQuote(true)
				releaseChannelIfIdle(false)
				setNotice("Invalid commodity quote received - cancelled.", "danger")
				notify("quote_invalid")
				return true
			end
			local money = getPlayerMoney()
			if money ~= nil and total > money then
				cancelCommodityQuote(true)
				releaseChannelIfIdle(false)
				setNotice("Quote exceeds your available gold - cancelled.", "danger")
				notify("quote_over_money")
				return true
			end
			local ah = _G.C_AuctionHouse
			local remNum = nil
			if type(ah) == "table" and type(ah.GetQuoteDurationRemaining) == "function" then
				local okR, rem = pcall(ah.GetQuoteDurationRemaining)
				remNum = okR and safeNum(rem, true) or nil
				if remNum ~= nil and remNum <= 0 then
					cancelCommodityQuote(true)
					releaseChannelIfIdle(false)
					setNotice("Commodity quote expired immediately - retry.", "warning")
					notify("quote_expired")
					return true
				end
			end

			local avgUnit = (q.qty and q.qty > 1) and math.ceil(total / q.qty) or unit
			q.quotedUnit = unit
			q.quotedAvgUnit = avgUnit
			q.quotedTotal = total
			local jumped
			if q.expectedTotal and q.expectedTotal > 0 then
				jumped = (total > q.expectedTotal)
			else
				local expectedCeiling = math.max(q.expectedUnitPrice or 0, q.expectedMaxUnit or 0)
				jumped = (expectedCeiling > 0 and unit > expectedCeiling)
			end
			q.priceJumped = jumped == true
			local vendCheaper = updateVendorNoticeIfApplicable(avgUnit)
			if jumped then
				q.state = "price_jump"
				if not vendCheaper then
					setNotice(string.format(
						"PRICE JUMP! Expected %s ea, quoted %s ea (%s total). Click Confirm to buy.",
						formatMoneyPlain(q.expectedUnitPrice),
						formatMoneyPlain(avgUnit),
						formatMoneyPlain(total)
					), "warning")
				end
			else
				q.state = "awaiting_confirm"
				if not vendCheaper then
					setNotice(string.format(
						"Quote locked: %dx %s for %s (%s ea). Press [Space] or click Confirm.",
						q.qty,
						tostring(S.selectedItem and S.selectedItem.name or "Item"),
						formatMoneyPlain(total),
						formatMoneyPlain(avgUnit)
					), "positive")
				end
			end
			local quoteTtl = (remNum and remNum > 0) and (remNum + 0.1) or WATCHDOG_QUOTE_DEFAULT_SEC
			armQuoteWatchdog(q, quoteTtl, true)
			notify("quote_updated")
			return true
		elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
			if isForeignChannelOwner() then return false end
			if S.quote == nil then return false end
			cancelCommodityQuote(true)
			releaseChannelIfIdle(false)
			setNotice("Commodity unavailable at requested quantity - quote cancelled.", "warning")
			notify("quote_unavailable")
			return true
		elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
			if isForeignChannelOwner() then return false end
			local q = S.quote
			if not q then return false end
			local boughtQty = q.qty
			local boughtTotal = q.quotedTotal or q.expectedTotal or 0
			local boughtName = (S.selectedItem and S.selectedItem.name) or "Item"
			S.quote = nil
			S.spikeConfirm = nil
			if S.selectedItem then
				S.stock = resolveCrossAltStock(S.selectedItem.itemID, S.selectedItem.name, S.stock)
			end
			setNotice(string.format("Bought %dx %s for %s.", boughtQty, tostring(boughtName), formatMoneyPlain(boughtTotal)), "positive")
			releaseChannelIfIdle(false)
			notify("commodity_purchased")
			if S.active and S.selectedItem and isAHOpen() then
				sendSelectedItemQuery(false, false, { preserveNotice = true })
			end
			return true
		elseif event == "COMMODITY_PURCHASE_FAILED" then
			if isForeignChannelOwner() then return false end
			if S.quote == nil then return false end
			S.quote = nil
			S.spikeConfirm = nil
			releaseChannelIfIdle(false)
			setNotice("Commodity purchase failed - listings moved. Refreshing...", "danger")
			notify("commodity_failed")
			if S.active and S.selectedItem and isAHOpen() then
				sendSelectedItemQuery(false, false, { preserveNotice = true })
			end
			return true
		elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
			if isForeignChannelOwner() then return false end
			local pb = S.pendingItemBuy
			if not pb then return false end
			local aid = safeInt(arg1)
			if arg1 ~= nil and aid ~= nil and aid ~= pb.auctionID then
				return false
			end
			S.pendingItemBuy = nil
			S.ownAltConfirm = nil
			-- Remove purchased auction (or decrement remaining bucketCount), recompute count/vendorAlert, advance selection
			local _, bucketNeedsRefresh = pruneItemListingByID(pb.auctionID, true)
			if S.selectedItem then
				S.stock = resolveCrossAltStock(S.selectedItem.itemID, S.selectedItem.name, S.stock)
			end
			setNotice(string.format("Purchased %s for %s.", tostring(pb.name), formatMoneyPlain(pb.buyoutAmount)), "positive")
			releaseChannelIfIdle(false)
			notify("item_purchased")
			if bucketNeedsRefresh and S.active and S.selectedItem and isAHOpen() then
				sendSelectedItemQuery(false, false, { preserveNotice = true })
			end
			return true
		elseif event == "UI_ERROR_MESSAGE" then
			if isForeignChannelOwner() then return false end
			local msg = readable(arg2) and type(arg2) == "string" and arg2 or (readable(arg1) and type(arg1) == "string" and arg1 or nil)
			if not isBuyAHUIError(msg) then
				return false
			end
			if S.pendingItemBuy ~= nil then
				local failedID = S.pendingItemBuy.auctionID
				S.pendingItemBuy = nil
				S.ownAltConfirm = nil
				-- Remove stale listing if auction is gone and advance selection + totalBuyableQty
				local low = msg:lower()
				if low:find("no longer", 1, true) or low:find("not found", 1, true) or low:find("already", 1, true) then
					pruneItemListingByID(failedID, false)
				end
				releaseChannelIfIdle(false)
				setNotice(msg or "Auction buyout failed.", "danger")
				notify("item_buy_error")
				return true
			elseif S.quote ~= nil then
				cancelCommodityQuote(true)
				releaseChannelIfIdle(false)
				setNotice(msg or "Commodity purchase error.", "danger")
				notify("commodity_error")
				return true
			elseif S.pendingSearch ~= nil or S.browsePending or S.browseLoadingMore then
				S.pendingSearch = nil
				S.pendingKeyPrime = nil
				S.browsePending = false
				S.browseLoadingMore = false
				releaseChannelIfIdle(false)
				setNotice(msg or "Auction House search error.", "danger")
				notify("search_error")
				return true
			end
			return false
		elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
			if S.queuedThrottledAction then
				local fn = S.queuedThrottledAction
				S.queuedThrottledAction = nil
				pcall(fn)
				return true
			end
			return false
		elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
			if isForeignChannelOwner() then return false end
			local changed = false
			if S.browsePending or S.browseLoadingMore or S.pendingSearch then
				S.browsePending = false
				S.browseLoadingMore = false
				S.pendingSearch = nil
				changed = true
			end
			if S.quote and (S.quote.state == "quoting" or S.quote.state == "confirming") then
				cancelCommodityQuote(true)
				changed = true
			end
			if S.pendingItemBuy ~= nil then
				S.pendingItemBuy = nil
				S.ownAltConfirm = nil
				changed = true
			end
			if changed then
				releaseChannelIfIdle(false)
				setNotice("AH throttled - please retry.", "warning")
				notify("throttled_dropped")
				return true
			end
			return false
		elseif event == "PLAYER_MONEY" then
			if S.active then
				notify("money_changed")
				return true
			end
			return false
		end
		return false
	end

	-----------------------------------------------------------------------------------------------
	-- Event Frame Activation / Cleanup Lifecycle
	-----------------------------------------------------------------------------------------------
	local function syncPrivateEvents(enable)
		if not S.eventFrame and type(_G.CreateFrame) == "function" then
			local f = _G.CreateFrame("Frame", nil, _G.UIParent)
			f:SetScript("OnEvent", function(_, ev, a1, a2)
				AHBuyEngine.HandleEvent(ev, a1, a2)
			end)
			S.eventFrame = f
		end
		local f = S.eventFrame
		if not f then return end
		if enable and not S.eventsRegistered then
			S.eventsRegistered = true
			if type(f.RegisterEvent) == "function" then
				for i = 1, #PRIVATE_EVENTS do
					pcall(f.RegisterEvent, f, PRIVATE_EVENTS[i])
				end
			end
		elseif (not enable) and S.eventsRegistered then
			S.eventsRegistered = false
			if type(f.UnregisterEvent) == "function" then
				for i = 1, #PRIVATE_EVENTS do
					pcall(f.UnregisterEvent, f, PRIVATE_EVENTS[i])
				end
			elseif type(f.UnregisterAllEvents) == "function" then
				pcall(f.UnregisterAllEvents, f)
			end
		end
	end

	function AHBuyEngine.Activate(immediate)
		S.active = true
		syncPrivateEvents(true)
		if S.selectedItem then
			S.stock = resolveCrossAltStock(S.selectedItem.itemID, S.selectedItem.name, S.stock)
		end
		notify("activated", immediate == true)
		return true
	end

	function AHBuyEngine.Deactivate()
		S.active = false
		S.queryGen = S.queryGen + 1
		S.browsePending = false
		S.browseLoadingMore = false
		S.pendingSearch = nil
		S.pendingKeyPrime = nil
		S.pendingItemBuy = nil
		S.queuedThrottledAction = nil
		S.ownAltSet = nil
		S.ownAltSig = nil
		S.costCacheVer = -1
		cancelCommodityQuote(true)
		clearConfirmations()
		syncPrivateEvents(false)
		releaseChannelIfIdle(true)
		notify("deactivated")
		return true
	end

	function AHBuyEngine.OnAuctionHouseClosed()
		S.active = false
		S.queryGen = S.queryGen + 1
		S.browsePending = false
		S.browseLoadingMore = false
		S.pendingSearch = nil
		S.pendingKeyPrime = nil
		S.pendingItemBuy = nil
		S.queuedThrottledAction = nil
		S.ownAltSet = nil
		S.ownAltSig = nil
		S.costCacheVer = -1
		S.recentCacheDirty = true
		S.cartCacheDirty = true
		S.watchlistCacheDirty = true
		cancelCommodityQuote(true)
		clearConfirmations()
		syncPrivateEvents(false)
		releaseChannelIfIdle(true)
		notify("ah_closed")
		return true
	end

	-----------------------------------------------------------------------------------------------
	-- Read-Only Accessors & Listeners
	-----------------------------------------------------------------------------------------------
	function AHBuyEngine.GetState()
		return S
	end

	function AHBuyEngine.GetCommodityCost(qty)
		return computeCommodityCost(qty ~= nil and qty or S.selectedQty)
	end

	function AHBuyEngine.GetSelectedItemAuction()
		return getSelectedItemAuction()
	end

	function AHBuyEngine.GetPlayerMoney()
		return getPlayerMoney()
	end

	function AHBuyEngine.RegisterListener(fn)
		if type(fn) ~= "function" then return false end
		for i = 1, #S.listeners do
			if S.listeners[i] == fn then return false end
		end
		S.listeners[#S.listeners + 1] = fn
		return true
	end

	function AHBuyEngine.ResetForTest()
		AHBuyEngine.Deactivate()
		S.source = "search"
		S.searchText = ""
		S.browseResults = {}
		S.browseByItemID = {}
		S.browseHasMore = false
		S.selectedItem = nil
		S.selectedItemKey = nil
		S.selectedItemKeySig = ""
		wipePooledRows(S.commodityListings, S.commRowPool)
		wipePooledRows(S.itemListings, S.itemRowPool)
		S.listingsScanned = false
		S.selectedQty = 1
		S.selectedAuctionID = nil
		S.totalBuyableQty = 0
		S.marketRef = nil
		S.marketRefSource = nil
		S.marketValue7d = nil
		S.dailySold = nil
		S.numListed = nil
		S.trend7d = nil
		S.stock = nil
		S.vendorAlert = nil
		S.notice = nil
		S.noticeKind = "info"
		S.dataVer = 1
		S.ownAltSet = nil
		S.ownAltDbRef = nil
		S.ownAltCharsRef = nil
		S.ownAltLedgerRef = nil
		S.ownAltEcon = nil
		S.ownAltCharKey = nil
		S.ownAltSig = nil
		S.pendingKeyPrime = nil
		S.costCacheVer = -1
		S.recentCache = nil
		S.recentCacheDirty = true
		S.recentCacheIDs = nil
		S.recentCachePriceRev = nil
		S.recentCacheEcon = nil
		S.recentCacheStoreRef = nil
		S.cartCache = nil
		S.cartCacheDirty = true
		S.cartCacheByID = nil
		S.cartCachePriceRev = nil
		S.cartCacheEcon = nil
		S.cartCacheAhRef = nil
		S.cartCacheShopRef = nil
		S.cartCacheCartSig = nil
		S.cartCacheShopSig = nil
		S.cartCacheAhCount = nil
		S.cartCacheShopCount = nil
		S.cartCacheHash = nil
		S.watchlistCache = nil
		S.watchlistCacheDirty = true
		S.watchlistCacheByID = nil
		S.watchlistCacheWlRef = nil
		S.watchlistCacheVer = nil
		S.watchlistCachePriceRev = nil
		S.watchlistCacheEcon = nil
		S.watchlistCacheEntriesRef = nil
		S.watchlistCacheEntriesCount = nil
		S.watchlistCacheHash = nil
	end
end)()
