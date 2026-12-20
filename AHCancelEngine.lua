local ADDON, ns = ...
local AHCancelEngine = {}
ns.AHCancelEngine = AHCancelEngine

;(function()
	local WOW_TOKEN_ID = 122270
	local MAX_MARKET_RUNGS = 50
	local MAX_SCAN_RUNGS = 2000
	local QUERY_WATCHDOG_SEC = 10.0
	local CANCEL_ROLLBACK_SEC = 8.0
	local CANCEL_ROLLBACK_EXTEND_SEC = 3.0
	local POST_CANCEL_REFRESH_SEC = 1.5
	local RECENT_CANCEL_TTL_SEC = 12.0
	local EXTERNAL_CANCEL_INTENT_TTL_SEC = 15.0
	local CONFIRM_COST_TTL_SEC = 4.0
	local AUTO_REFRESH_COOLDOWN_SEC = 1.5
	local MAX_BIDDER_REQUESTS_PER_REFRESH = 40
	local MAX_CANCELED_SESSION = 200
	local EMPTY_TBL = {}

	local SCAN_EVENTS = {
		"COMMODITY_SEARCH_RESULTS_UPDATED",
		"COMMODITY_SEARCH_RESULTS_RECEIVED",
		"ITEM_SEARCH_RESULTS_UPDATED",
		"AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
		"AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
		"AUCTION_HOUSE_BROWSE_FAILURE",
		"UI_ERROR_MESSAGE",
	}

	local VALID_FILTERS = {
		all = true,
		undercut = true,
		open = true,
		sold = true,
		canceled = true,
		own_alt = true,
		safe = true,
		has_bid = true,
	}

	local function isSecretVal(v)
		return _G.issecretvalue ~= nil and _G.issecretvalue(v) == true
	end

	local function isSecretTbl(v)
		return type(v) == "table" and _G.issecrettable ~= nil and _G.issecrettable(v) == true
	end

	local function readable(v)
		return not isSecretVal(v) and not isSecretTbl(v)
	end

	local function safeNum(v)
		if not readable(v) or type(v) ~= "number" then return nil end
		if v ~= v or v == math.huge or v == -math.huge then return nil end
		return v
	end

	local function safeInt(v)
		local n = safeNum(v)
		if not n then return nil end
		return math.floor(n + 0.5)
	end

	local function nowMono()
		if type(_G.GetTime) == "function" then
			local ok, t = pcall(_G.GetTime)
			if ok and safeNum(t) then return t end
		end
		if type(_G.time) == "function" then
			local ok, t = pcall(_G.time)
			if ok and safeNum(t) then return t end
		end
		return 0
	end

	local function nowWall()
		if type(_G.time) == "function" then
			local ok, t = pcall(_G.time)
			if ok and safeNum(t) then return math.floor(t) end
		end
		return 0
	end

	local function getOrderFlow()
		return ns.OrderFlow or (ns.MarketScan and ns.MarketScan.OrderFlow)
	end

	local function ensureOptionsDB()
		local db = _G.MerchantMasterDB
		if type(db) ~= "table" or isSecretTbl(db) then return nil end
		if type(db.ahCancel) ~= "table" or isSecretTbl(db.ahCancel) then
			db.ahCancel = {}
		end
		local cfg = db.ahCancel
		if cfg.skipOwnAlts == nil then cfg.skipOwnAlts = true end
		if cfg.skipEstimatedAlts == nil then cfg.skipEstimatedAlts = true end
		return cfg
	end

	local function readPersistedOptions()
		local cfg = ensureOptionsDB()
		return {
			skipOwnAlts = (cfg == nil) and true or (cfg.skipOwnAlts ~= false),
			skipEstimatedAlts = (cfg == nil) and true or (cfg.skipEstimatedAlts ~= false),
			oneClickRowCancel = false,
		}
	end

	local function makeEmptyCounts()
		return {
			total = 0,
			active = 0,
			cancelable = 0,
			undercut = 0,
			cachedUndercut = 0,
			ownAlt = 0,
			ownAltEst = 0,
			safe = 0,
			cachedSafe = 0,
			hasBid = 0,
			pendingCancel = 0,
			sold = 0,
			canceled = 0,
			unknown = 0,
		}
	end

	local function makeEmptyTotals()
		return {
			totalOnSale = 0,
			totalCancelable = 0,
			totalPending = 0,
			goldAtRisk = 0,
			undercutGoldAtRisk = 0,
			canceledGoldSession = 0,
			canceledCountSession = 0,
		}
	end

	-- Consolidated engine state (single upvalue table keeps Lua 5.1 upvalues minimal)
	local S = {
		ownedRows = {},
		activeSortedRows = {},
		soldRows = {},
		canceledRows = {},
		canceledByAuctionID = {},
		canceledByItemID = {},
		itemGroups = {},
		itemGroupPool = {},
		itemGroupByID = {},
		itemGroupsDirty = false,
		selectedItemGroupKey = nil,
		selectedItemGroupID = nil,
		filteredRows = {},
		undercutQueue = {},
		rowsByAuctionID = {},
		rowsByItemID = {},
		rowsByItemKey = {},
		rowsByQueryKey = {},
		marketByQuerySig = {},
		preservedVerdicts = {},
		pendingCancel = {},
		recentlyCanceledIDs = {},
		externalCancelIntent = {},
		cancelHookInstalled = false,
		bidderNameCache = {},
		requestedBidderIDs = {},
		ownAltLabelCache = {},
		sellKeyCache = {},
		sellKeyCacheCount = 0,
		cancelConfirm = nil,
		cancelConfirmTimer = nil,
		postCancelRefreshTimer = nil,
		lastCancelAttemptAt = 0,
		selectedAuctionID = nil,
		selectedRow = nil,
		filter = "all",
		searchText = "",
		parsedSearchRaw = "",
		parsedSearchNeedle = "",
		parsedSearchExact = nil,
		options = readPersistedOptions(),
		v8Cfg = {
			enabled = true,
			minCommExternalAhead = 2,
			commDailySoldShare = 0.05,
			commStackShare = 0.15,
			minItemMicroGapCopper = 10,
			minItemMicroGapPct = 0.005,
			depositRoiMult = 2.0,
			griefDepositFloorC = 1000,
			depositProceedsFloorPct = 0.25,
		},
		scanning = false,
		paused = false,
		scanStatus = "idle",
		scanGeneration = 0,
		scanQueue = {},
		scanQueueHead = 1,
		scanQueueTail = 0,
		scanQueuedSet = {},
		activeQuery = nil,
		waitingThrottleReady = false,
		pendingOwnedRefresh = false,
		pendingPreserveScan = false,
		startScanAfterOwned = false,
		lastOwnedQueryAt = 0,
		ownedStale = false,
		canceledSeq = 0,
		scanTotal = 0,
		scanDone = 0,
		scanProgress = 0,
		ownedLoaded = false,
		ownedEconKey = nil,
		ownedRefreshGen = 0,
		canonicalSuffixMap = nil,
		ownAltSet = {},
		counts = makeEmptyCounts(),
		totals = makeEmptyTotals(),
		notice = nil,
		noticeKind = "info",
		version = 1,
		listeners = {},
		notifyScheduled = false,
		viewsDirty = false,
		filteredDirty = false,
		eventsRegistered = false,
		ownedEventsRegistered = false,
		itemInfoRegistered = false,
		bidderInfoRegistered = false,
	}

	-- Forward declarations for internal helpers
	local dispatchNextQuery
	local finishScan
	local rebuildDerivedViews
	local recalculateSiblingsAfterCancel
	local recordCanceledSessionRow

	local function syncOptionsFromDBOnce()
		if S.optionsSyncedFromDB then return end
		local db = _G.MerchantMasterDB
		if type(db) ~= "table" or isSecretTbl(db) then return end
		S.optionsSyncedFromDB = true
		local cfg = ensureOptionsDB()
		if cfg then
			S.options.skipOwnAlts = (cfg.skipOwnAlts ~= false)
			S.options.skipEstimatedAlts = (cfg.skipEstimatedAlts ~= false)
		end
	end

	local function noteHostCancelActivity()
		if ns.app and type(ns.app.noteAuctionCancelActivity) == "function" then
			ns.app.noteAuctionCancelActivity()
		end
	end

	local function installExternalCancelHook()
		if S.cancelHookInstalled then return end
		local hookFn = _G.hooksecurefunc
		local ah = _G.C_AuctionHouse
		if type(hookFn) ~= "function" or type(ah) ~= "table" or type(ah.CancelAuction) ~= "function" then
			return
		end
		local ok = pcall(hookFn, ah, "CancelAuction", function(auctionID)
			local aid = safeInt(auctionID)
			if aid and aid > 0 and S.pendingCancel[aid] == nil then
				S.externalCancelIntent[aid] = nowMono()
				noteHostCancelActivity()
			end
		end)
		if ok then
			S.cancelHookInstalled = true
		end
	end
	installExternalCancelHook()

	local eventFrame = _G.CreateFrame and _G.CreateFrame("Frame", "MerchantMasterAHCancelEventFrame", _G.UIParent) or nil
	if eventFrame and eventFrame.SetScript then
		eventFrame:SetScript("OnEvent", function(_, ev, a1, a2)
			AHCancelEngine.HandleEvent(ev, a1, a2)
		end)
	end
	if eventFrame and eventFrame.RegisterEvent then
		pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_HOUSE_CLOSED")
	end
	AHCancelEngine.eventFrame = eventFrame

	local function syncEventRegistration()
		if not eventFrame then return end
		local need = S.scanning or S.waitingThrottleReady or S.pendingOwnedRefresh or (next(S.pendingCancel) ~= nil)
		if need and not S.eventsRegistered then
			S.eventsRegistered = true
			if eventFrame.RegisterEvent then
				for i = 1, #SCAN_EVENTS do
					pcall(eventFrame.RegisterEvent, eventFrame, SCAN_EVENTS[i])
				end
			end
		elseif (not need) and S.eventsRegistered then
			S.eventsRegistered = false
			if eventFrame.UnregisterEvent then
				for i = 1, #SCAN_EVENTS do
					pcall(eventFrame.UnregisterEvent, eventFrame, SCAN_EVENTS[i])
				end
			elseif eventFrame.UnregisterAllEvents then
				pcall(eventFrame.UnregisterAllEvents, eventFrame)
				if eventFrame.RegisterEvent then
					pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_HOUSE_CLOSED")
				end
				S.ownedEventsRegistered = false
				S.itemInfoRegistered = false
				S.bidderInfoRegistered = false
			end
		end
		local needOwnedEvents = need or S.ownedLoaded or ((S.lastOwnedQueryAt or 0) > 0)
		if needOwnedEvents and not S.ownedEventsRegistered then
			S.ownedEventsRegistered = true
			if eventFrame.RegisterEvent then
				pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_CANCELED")
				pcall(eventFrame.RegisterEvent, eventFrame, "OWNED_AUCTIONS_UPDATED")
				pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_HOUSE_AUCTION_CREATED")
			end
		elseif (not needOwnedEvents) and S.ownedEventsRegistered then
			S.ownedEventsRegistered = false
			if eventFrame.UnregisterEvent then
				pcall(eventFrame.UnregisterEvent, eventFrame, "AUCTION_CANCELED")
				pcall(eventFrame.UnregisterEvent, eventFrame, "OWNED_AUCTIONS_UPDATED")
				pcall(eventFrame.UnregisterEvent, eventFrame, "AUCTION_HOUSE_AUCTION_CREATED")
			end
		end
		local needItemInfo = need or (S.ownedLoaded and (#S.ownedRows > 0 or #S.canceledRows > 0))
		if needItemInfo and not S.itemInfoRegistered then
			S.itemInfoRegistered = true
			if eventFrame.RegisterEvent then
				pcall(eventFrame.RegisterEvent, eventFrame, "ITEM_KEY_ITEM_INFO_RECEIVED")
			end
		elseif (not needItemInfo) and S.itemInfoRegistered then
			S.itemInfoRegistered = false
			if eventFrame.UnregisterEvent then
				pcall(eventFrame.UnregisterEvent, eventFrame, "ITEM_KEY_ITEM_INFO_RECEIVED")
			end
		end
		local needBidderInfo = S.ownedLoaded and ((S.counts.sold or 0) > 0 or (S.counts.hasBid or 0) > 0)
		if needBidderInfo and not S.bidderInfoRegistered then
			S.bidderInfoRegistered = true
			if eventFrame.RegisterEvent then
				pcall(eventFrame.RegisterEvent, eventFrame, "OWNED_AUCTION_BIDDER_INFO_RECEIVED")
			end
		elseif (not needBidderInfo) and S.bidderInfoRegistered then
			S.bidderInfoRegistered = false
			if eventFrame.UnregisterEvent then
				pcall(eventFrame.UnregisterEvent, eventFrame, "OWNED_AUCTION_BIDDER_INFO_RECEIVED")
			end
		end
	end

	local function flushNotify(fromTimer)
		if fromTimer and not S.notifyScheduled then return end
		S.notifyScheduled = false
		if S.viewsDirty then
			S.viewsDirty = false
			S.filteredDirty = false
			rebuildDerivedViews()
		elseif S.filteredDirty then
			S.filteredDirty = false
			rebuildFilteredOnly()
		end
		for i = 1, #S.listeners do
			local fn = S.listeners[i]
			if type(fn) == "function" then
				pcall(fn, S)
			end
		end
		if ns.AHCancelTab and type(ns.AHCancelTab.OnStateUpdated) == "function" then
			pcall(ns.AHCancelTab.OnStateUpdated)
		end
	end

	local function flushNotifyTimer()
		flushNotify(true)
	end

	local function markDirty(immediate)
		S.version = (S.version or 0) + 1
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

	local function setNotice(msg, kind)
		S.notice = msg
		S.noticeKind = kind or "info"
	end

	local function cancelTimerObj(t)
		if type(t) == "table" and type(t.Cancel) == "function" then
			pcall(t.Cancel, t)
		end
	end

	local function clearActiveQueryTimer()
		if S.activeQuery then
			if S.activeQuery.watchdogTimer then
				cancelTimerObj(S.activeQuery.watchdogTimer)
				S.activeQuery.watchdogTimer = nil
			end
			if S.activeQuery.retryTimer then
				cancelTimerObj(S.activeQuery.retryTimer)
				S.activeQuery.retryTimer = nil
			end
		end
	end

	local function clearCancelConfirm()
		cancelTimerObj(S.cancelConfirmTimer)
		S.cancelConfirmTimer = nil
		S.cancelConfirm = nil
	end

	local function formatNoticePrice(copper)
		local c = safeInt(copper) or 0
		if c <= 0 then return "0c" end
		local g = math.floor(c / 10000)
		local s = math.floor((c % 10000) / 100)
		local rem = c % 100
		if g > 0 then
			if s > 0 then
				return string.format("%dg %ds", g, s)
			end
			return string.format("%dg", g)
		elseif s > 0 then
			if rem > 0 then
				return string.format("%ds %dc", s, rem)
			end
			return string.format("%ds", s)
		end
		return string.format("%dc", rem)
	end

	local function isAuctionCancelErrorMessage(msg)
		if type(msg) ~= "string" or msg == "" then return false end
		if (_G.ERR_NOT_ENOUGH_MONEY and msg == _G.ERR_NOT_ENOUGH_MONEY)
			or (_G.ERR_AUCTION_HIGHER_BID and msg == _G.ERR_AUCTION_HIGHER_BID)
			or (_G.ERR_AUCTION_REMOVED and msg == _G.ERR_AUCTION_REMOVED)
			or (_G.ERR_AUCTION_DATABASE_ERROR and msg == _G.ERR_AUCTION_DATABASE_ERROR)
			or (_G.ERR_AUCTION_HOUSE_UNAVAILABLE and msg == _G.ERR_AUCTION_HOUSE_UNAVAILABLE)
			or (_G.ERR_AUCTION_HOUSE_BUSY and msg == _G.ERR_AUCTION_HOUSE_BUSY)
			or (_G.ERR_AUCTION_HOUSE_THROTTLED and msg == _G.ERR_AUCTION_HOUSE_THROTTLED)
			or (_G.ERR_AUCTION_ITEM_NOT_FOUND and msg == _G.ERR_AUCTION_ITEM_NOT_FOUND)
			or (_G.ERR_AUCTION_EXPIRED and msg == _G.ERR_AUCTION_EXPIRED)
			or (_G.ERR_AUCTION_OUTBID and msg == _G.ERR_AUCTION_OUTBID) then
			return true
		end
		local low = msg:lower()
		return (low:find("cancel auction", 1, true) ~= nil)
			or (low:find("cancel fee", 1, true) ~= nil)
			or (low:find("auction is no longer", 1, true) ~= nil)
			or (low:find("auction not found", 1, true) ~= nil)
			or (low:find("auction has expired", 1, true) ~= nil)
			or (low:find("auction was removed", 1, true) ~= nil)
			or (low:find("auction house is busy", 1, true) ~= nil)
			or (low:find("auction house is throttled", 1, true) ~= nil)
			or (low:find("auction house unavailable", 1, true) ~= nil)
			or (low:find("not enough money", 1, true) ~= nil)
			or (low:find("throttled", 1, true) ~= nil)
	end

	local function cancelPostCancelRefreshTimer()
		if S.postCancelRefreshTimer then
			cancelTimerObj(S.postCancelRefreshTimer)
			S.postCancelRefreshTimer = nil
		end
	end

	local function schedulePostCancelRefresh(delaySec)
		cancelPostCancelRefreshTimer()
		if not (_G.C_Timer and type(_G.C_Timer.NewTimer) == "function") then
			return
		end
		local delay = safeNum(delaySec)
		if not delay or delay < 0 then delay = POST_CANCEL_REFRESH_SEC end
		local timerRef
		timerRef = _G.C_Timer.NewTimer(delay, function()
			if S.postCancelRefreshTimer ~= timerRef then return end
			S.postCancelRefreshTimer = nil
			if S.ownedStale or next(S.pendingCancel) ~= nil then
				local _, reason = AHCancelEngine.RefreshOwned(true)
				if reason == "scanning" and (S.ownedStale or next(S.pendingCancel) ~= nil) then
					schedulePostCancelRefresh(POST_CANCEL_REFRESH_SEC)
				end
			end
		end)
		S.postCancelRefreshTimer = timerRef
	end

	local function itemKeySig(k)
		local of = getOrderFlow()
		if of and type(of.SellItemKeySig) == "function" then
			local sig = of.SellItemKeySig(k)
			if type(sig) == "string" and sig ~= "" then return sig end
		end
		if type(k) ~= "table" or isSecretTbl(k) then return "" end
		return tostring(safeInt(k.itemID) or 0) .. ":"
			.. tostring(safeInt(k.itemLevel) or 0) .. ":"
			.. tostring(safeInt(k.itemSuffix) or 0) .. ":"
			.. tostring(safeInt(k.battlePetSpeciesID) or 0)
	end

	local function isEquipmentClass(classID)
		local ic = _G.Enum and _G.Enum.ItemClass
		local weaponID = (type(ic) == "table" and ic.Weapon) or 2
		local armorID = (type(ic) == "table" and ic.Armor) or 4
		return classID == weaponID or classID == armorID
	end

	local SORT_COMM = { { sortOrder = 0, reverseSort = false } }
	local SORT_ITEM = { { sortOrder = 4, reverseSort = false } }

	local function getSortSpec(isCommodity)
		local enum = _G.Enum and _G.Enum.AuctionHouseSortOrder
		if isCommodity then
			SORT_COMM[1].sortOrder = (type(enum) == "table" and enum.Price ~= nil) and enum.Price or 0
			return SORT_COMM
		end
		SORT_ITEM[1].sortOrder = (type(enum) == "table" and enum.Buyout ~= nil) and enum.Buyout or 4
		return SORT_ITEM
	end

	local function flushUndercutMarketCache()
		if ns.MarketScan and type(ns.MarketScan.FlushUndercutRefresh) == "function" then
			pcall(ns.MarketScan.FlushUndercutRefresh)
		end
	end

	local function releaseChannel()
		if ns.AHChannel and type(ns.AHChannel.Release) == "function" then
			pcall(ns.AHChannel.Release, "ah_undercut")
		end
	end

	local function acquireChannel()
		if not (ns.AHChannel and type(ns.AHChannel.TryAcquire) == "function") then
			return true, nil
		end
		return ns.AHChannel.TryAcquire("ah_undercut", { kind = "cancel_scan", preemptScan = true })
	end

	local function isThrottledReady()
		local ah = _G.C_AuctionHouse
		if not (ah and type(ah.IsThrottledMessageSystemReady) == "function") then
			return true
		end
		local ok, ready = pcall(ah.IsThrottledMessageSystemReady)
		return (not ok) or (readable(ready) and ready == true)
	end

	local function getCachedPricesBucket()
		local db = _G.MerchantMasterDB
		if type(db) ~= "table" or isSecretTbl(db) then return nil end
		local ahp = db.ahPrices
		if type(ahp) ~= "table" or isSecretTbl(ahp) then return nil end
		local econ = nil
		if type(ns.DetectActiveEconomy) == "function" then
			local ok, ec = pcall(ns.DetectActiveEconomy)
			if ok and readable(ec) and type(ec) == "string" and ec ~= "" then
				econ = ec
			end
		end
		if econ then
			return (type(ahp[econ]) == "table" and not isSecretTbl(ahp[econ])) and ahp[econ] or nil
		end
		return ahp
	end

	local function lookupCachedMinPrice(itemID, bucket)
		local b = bucket or getCachedPricesBucket()
		if not b then return nil end
		local rec = b[itemID]
		if type(rec) == "number" and safeNum(rec) and rec > 0 then
			return rec
		end
		if type(rec) == "table" and not isSecretTbl(rec) then
			local p = safeNum(rec.price) or safeNum(rec.minBuyout) or safeNum(rec.lastPrice) or safeNum(rec.lastPositive)
			if p and p > 0 then return p end
		end
		return nil
	end

	local function resolveItemMetadata(itemKey, itemLink)
		local iid = safeInt(itemKey and itemKey.itemID) or 0
		local ah = _G.C_AuctionHouse
		local name, quality, icon, classID, isCommodity, isEquipment = nil, 1, nil, nil, nil, false

		if ah and type(ah.GetItemKeyInfo) == "function" and itemKey then
			local ok, ki = pcall(ah.GetItemKeyInfo, itemKey)
			if ok and type(ki) == "table" and not isSecretTbl(ki) then
				if readable(ki.itemName) and type(ki.itemName) == "string" and ki.itemName ~= "" then
					name = ki.itemName
				end
				if safeInt(ki.quality) then quality = safeInt(ki.quality) end
				if readable(ki.iconFileID) and ki.iconFileID ~= nil then icon = ki.iconFileID end
				if readable(ki.isCommodity) and type(ki.isCommodity) == "boolean" then
					isCommodity = ki.isCommodity
				end
				if readable(ki.isEquipment) and type(ki.isEquipment) == "boolean" then
					isEquipment = ki.isEquipment
				end
			end
		end

		local ci = _G.C_Item
		if ci and type(ci.GetItemInfoInstant) == "function" and iid > 0 then
			local okI, _, _, _, _, icInst, cid = pcall(ci.GetItemInfoInstant, itemLink or iid)
			if okI then
				if icon == nil and readable(icInst) then icon = icInst end
				if safeInt(cid) then classID = safeInt(cid) end
			end
		end

		local getInfo = (ci and ci.GetItemInfo) or _G.GetItemInfo
		if type(getInfo) == "function" and (name == nil or icon == nil or classID == nil) and iid > 0 then
			local okG, nm, _, q, _, _, _, _, _, _, ic, _, cid = pcall(getInfo, itemLink or iid)
			if okG then
				if name == nil and readable(nm) and type(nm) == "string" and nm ~= "" then name = nm end
				if safeInt(q) and quality == 1 then quality = safeInt(q) end
				if icon == nil and readable(ic) then icon = ic end
				if classID == nil and safeInt(cid) then classID = safeInt(cid) end
			end
		end

		if isCommodity == nil and ah and type(ah.GetItemCommodityStatus) == "function" and itemKey then
			local okS, st = pcall(ah.GetItemCommodityStatus, itemKey)
			local commVal = (_G.Enum and _G.Enum.ItemCommodityStatus and _G.Enum.ItemCommodityStatus.Commodity) or 2
			local itemVal = (_G.Enum and _G.Enum.ItemCommodityStatus and _G.Enum.ItemCommodityStatus.Item) or 1
			if okS and safeInt(st) == commVal then
				isCommodity = true
			elseif okS and safeInt(st) == itemVal then
				isCommodity = false
			end
		end

		if classID ~= nil and isEquipmentClass(classID) then
			isEquipment = true
			if isCommodity == nil then isCommodity = false end
		end
		if isCommodity == nil then
			local petSp = safeInt(itemKey and itemKey.battlePetSpeciesID) or 0
			local ilvl = safeInt(itemKey and itemKey.itemLevel) or 0
			local suf = safeInt(itemKey and itemKey.itemSuffix) or 0
			if petSp > 0 or ilvl > 0 or suf ~= 0 or isEquipment then
				isCommodity = false
			else
				isCommodity = true
			end
		end
		if isCommodity then
			isEquipment = false
		end

		if name == nil then
			if type(itemLink) == "string" then
				local bracket = itemLink:match("%[(.-)%]")
				if bracket and bracket ~= "" then name = bracket end
			end
			if name == nil and ns.ITEM_NAMES_BY_ID and ns.ITEM_NAMES_BY_ID[iid] then
				name = tostring(ns.ITEM_NAMES_BY_ID[iid])
			end
			if name == nil then
				name = "Item #" .. tostring(iid)
			end
		end
		if icon == nil and ns.AHChrome and type(ns.AHChrome.ResolveIconTex) == "function" then
			icon = ns.AHChrome.ResolveIconTex(iid)
		end

		return name, quality, icon, classID, isCommodity, isEquipment
	end

	local function resolveActiveEconomy()
		if type(ns.DetectActiveEconomy) == "function" then
			local okEc, ec = pcall(ns.DetectActiveEconomy)
			if okEc and readable(ec) and type(ec) == "string" and ec ~= "" then
				return ec
			end
		end
		if ns.Store and type(ns.Store.CurrentCharAndEcon) == "function" then
			local okCh, _, ec = pcall(ns.Store.CurrentCharAndEcon)
			if okCh and readable(ec) and type(ec) == "string" and ec ~= "" then
				return ec
			end
		end
		return nil
	end

	local function resolveSuffixFromLink(itemLink)
		if not readable(itemLink) or type(itemLink) ~= "string" or itemLink == "" then
			return 0
		end
		local ad = ns.ArmoryData
		if ad and type(ad.ResolveSuffixFromLink) == "function" then
			local ok, _, _, suf = pcall(ad.ResolveSuffixFromLink, itemLink)
			local s = ok and safeInt(suf) or nil
			if s and s ~= 0 then
				return s
			end
		end
		return 0
	end

	local function resolveRowSuffixID(rawKey, itemLink, compareKey)
		local linkSuf = resolveSuffixFromLink(itemLink)
		if linkSuf ~= 0 then
			return linkSuf
		end
		local rawSuf = safeInt(rawKey and rawKey.itemSuffix) or 0
		if rawSuf ~= 0 then
			return rawSuf
		end
		local cmpSuf = safeInt(compareKey and compareKey.itemSuffix) or 0
		if cmpSuf ~= 0 then
			return cmpSuf
		end
		return 0
	end

	local function resolveCanonicalSuffixName(itemID, resolvedSuf, itemName)
		local sid = safeInt(resolvedSuf) or 0
		if sid ~= 0 then
			local efe = ns.EquipFlipperEngine
			if efe and type(efe.GetCanonicalSuffixName) == "function" then
				local ok, nm = pcall(efe.GetCanonicalSuffixName, sid)
				if ok and readable(nm) and type(nm) == "string" then
					local t = nm:match("^%s*(.-)%s*$") or ""
					if t ~= "" then return t, false end
				end
			end
			local ad = ns.ArmoryData
			if sid ~= 14454 and ad and type(ad.GetSuffixName) == "function" then
				local ok, nm = pcall(ad.GetSuffixName, sid)
				if ok and readable(nm) and type(nm) == "string" then
					local t = nm:match("^%s*(.-)%s*$") or ""
					if t ~= "" then return t, false end
				end
			end
		end

		if readable(itemName) and type(itemName) == "string" and itemName ~= "" then
			local trimmed = itemName:match("^%s*(.-)%s*$") or ""
			if trimmed ~= "" and not trimmed:match("^Item #%d+$") then
				local ad = ns.ArmoryData
				local smap = S.canonicalSuffixMap
				if not smap and ad and type(ad.GetCanonicalSuffixes) == "function" then
					local okList, list = pcall(ad.GetCanonicalSuffixes)
					if okList and type(list) == "table" and not isSecretTbl(list) then
						local byExact, byLower = {}, {}
						local hasAny = false
						for i = 1, #list do
							local sn = list[i]
							if readable(sn) and type(sn) == "string" and sn ~= "" then
								byExact[sn] = sn
								byLower[sn:lower()] = sn
								hasAny = true
							end
						end
						if hasAny then
							smap = { byExact = byExact, byLower = byLower }
							S.canonicalSuffixMap = smap
						end
					end
				end

				if ad and type(ad.IsLoaded) == "function" and ad.IsLoaded() and type(ad.GetItem) == "function" then
					local okRec, rec = pcall(ad.GetItem, itemID)
					if okRec and type(rec) == "table" and not isSecretTbl(rec) and readable(rec.name) and type(rec.name) == "string" then
						local baseName = rec.name:match("^%s*(.-)%s*$") or ""
						if baseName ~= "" then
							if trimmed == baseName then
								return nil, (sid ~= 0)
							end
							local baseLen = #baseName
							if #trimmed > baseLen + 1 and trimmed:sub(1, baseLen + 1) == (baseName .. " ") then
								local tail = trimmed:sub(baseLen + 2):match("^%s*(.-)%s*$") or ""
								if tail ~= "" then
									local canon = smap and (smap.byExact[tail] or smap.byLower[tail:lower()]) or nil
									if canon then return canon, false end
									if tail:lower():find("^of%s+") then return tail, false end
								end
							end
						end
					end
				end

				local lower = trimmed:lower()
				local positions = nil
				local pos = 1
				while true do
					local p = lower:find(" of ", pos, true)
					if not p then break end
					if not positions then positions = {} end
					positions[#positions + 1] = p
					pos = p + 1
				end
				if positions then
					if smap then
						for i = #positions, 1, -1 do
							local tail = trimmed:sub(positions[i] + 1):match("^%s*(.-)%s*$") or ""
							local canon = smap.byExact[tail] or smap.byLower[tail:lower()]
							if canon then return canon, false end
						end
					elseif sid ~= 0 then
						local tail = trimmed:sub(positions[#positions] + 1):match("^%s*(.-)%s*$") or ""
						if tail ~= "" then return tail, false end
					end
				end
			end
		end

		return nil, (sid ~= 0)
	end

	local function makeVariantPersonalKey(itemID, resolvedSuf, itemName)
		local iid = safeInt(itemID)
		if not iid or iid <= 0 then return nil, nil end
		local canonSuffix, unresolvedSuffix = resolveCanonicalSuffixName(iid, resolvedSuf, itemName)
		if unresolvedSuffix then
			return nil, nil
		end
		local efe = ns.EquipFlipperEngine
		if efe and type(efe.MakePersonalKey) == "function" then
			local ok, pKey = pcall(efe.MakePersonalKey, iid, canonSuffix)
			if ok and readable(pKey) and type(pKey) == "string" and pKey ~= "" then
				return pKey, canonSuffix
			end
		end
		return tostring(iid) .. "|" .. ((type(canonSuffix) == "string" and canonSuffix ~= "") and canonSuffix or ""), canonSuffix
	end

	local function buildRowKeys(rawKey, itemLink, isCommodity, isEquipment)
		local iid = safeInt(rawKey and rawKey.itemID) or 0
		local rawLvl = safeInt(rawKey and rawKey.itemLevel) or 0
		local rawPet = safeInt(rawKey and rawKey.battlePetSpeciesID) or 0
		local resolvedSuf = isCommodity and 0 or resolveRowSuffixID(rawKey, itemLink)

		local cacheKey = tostring(iid) .. ":" .. tostring(rawLvl) .. ":" .. tostring(resolvedSuf) .. ":" .. tostring(rawPet)
			.. "|" .. (isCommodity and "1" or "0") .. (isEquipment and "1" or "0")
			.. (itemLink and ("|" .. itemLink) or "")
		local cached = S.sellKeyCache[cacheKey]
		if cached then
			return cached.queryKey, cached.compareKey, cached.queryKeySig, cached.itemKeyString
		end

		local queryKey, compareKey = nil, nil
		local of = getOrderFlow()
		if of and type(of.MakeSellItemKeys) == "function" then
			local ok, qk, ck = pcall(of.MakeSellItemKeys, iid, nil, isCommodity, itemLink, isEquipment, rawLvl)
			if ok and type(qk) == "table" and type(ck) == "table" then
				queryKey = qk
				compareKey = ck
			end
		end

		if not compareKey then
			compareKey = {
				itemID = iid,
				itemLevel = isCommodity and 0 or rawLvl,
				itemSuffix = isCommodity and 0 or resolvedSuf,
				battlePetSpeciesID = rawPet,
			}
		else
			-- Preserve exact owned variant fields (suffix / pet species / itemLevel) on compareKey
			if not isCommodity then
				if rawLvl > 0 then compareKey.itemLevel = rawLvl end
				if resolvedSuf ~= 0 then compareKey.itemSuffix = resolvedSuf end
			end
			if rawPet > 0 then compareKey.battlePetSpeciesID = rawPet end
		end

		if not queryKey then
			if isCommodity or isEquipment then
				queryKey = { itemID = iid, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
			else
				queryKey = {
					itemID = compareKey.itemID,
					itemLevel = compareKey.itemLevel or 0,
					itemSuffix = compareKey.itemSuffix or 0,
					battlePetSpeciesID = compareKey.battlePetSpeciesID or 0,
				}
			end
		end

		local qSig = itemKeySig(queryKey)
		local cSig = itemKeySig(compareKey)
		if S.sellKeyCacheCount >= 512 then
			for k in pairs(S.sellKeyCache) do S.sellKeyCache[k] = nil end
			S.sellKeyCacheCount = 0
		end
		S.sellKeyCache[cacheKey] = {
			queryKey = queryKey,
			compareKey = compareKey,
			queryKeySig = qSig,
			itemKeyString = cSig,
		}
		S.sellKeyCacheCount = S.sellKeyCacheCount + 1

		return queryKey, compareKey, qSig, cSig
	end

	local function isRowActionableForCancelNext(row)
		if not row then return false end
		if row.status == 1 or row.isSold then return false end
		if row.bidder ~= nil or row.hasBid then return false end
		if row.pendingCancel or S.pendingCancel[row.auctionID] ~= nil then return false end
		if not row.liveScanned then return false end
		local raw = row.rawLiveStatus
		if raw == "undercut" then return true end
		if raw == "own_alt" and not S.options.skipOwnAlts then return true end
		if raw == "own_alt_est" and not S.options.skipEstimatedAlts then return true end
		return false
	end

	local function computeSortRank(row)
		if row.pendingCancel then return 6 end
		local st = row.status
		if st == "undercut" then return 1 end
		if st == "cached_undercut" then return 2 end
		if st == "own_alt" or st == "own_alt_est" then return 3 end
		if row.hasBid then return 4 end
		if st == "unknown" or st == "ambiguous" then return 5 end
		return 7
	end

	local function getOwnAltLabel(altName)
		local key = (type(altName) == "string" and altName ~= "") and altName or "Alt"
		local cached = S.ownAltLabelCache[key]
		if not cached then
			cached = "Own Alt (" .. key .. ")"
			S.ownAltLabelCache[key] = cached
		end
		return cached
	end

	local function applyEffectiveStatus(row)
		if not row then return end
		if row.isCanceled then
			row.status = "canceled"
			row.statusLabel = "Canceled"
			row.isActionable = false
			row._sortRank = 9
			return
		end
		if row.isSold then
			row.status = "sold"
			row.statusLabel = "Sold"
			row.isActionable = false
			row._sortRank = 8
			return
		end
		if row.hasBid then
			row.status = "has_bid"
			row.statusLabel = "Has Bid"
			row.isActionable = false
			row._sortRank = row.pendingCancel and 6 or 4
			return
		end
		if row.liveScanned then
			local raw = row.rawLiveStatus or "safe"
			if raw == "undercut" then
				row.status = "undercut"
				row.statusLabel = "Undercut"
			elseif raw == "own_alt" then
				row.status = "own_alt"
				row.statusLabel = getOwnAltLabel(row.altName)
			elseif raw == "own_alt_est" then
				row.status = "own_alt_est"
				row.statusLabel = "Own Alt (Est.)"
			elseif raw == "safe" then
				row.status = "safe"
				row.statusLabel = "Safe"
			elseif raw == "hold_micro_grief" then
				row.status = "hold_micro_grief"
				row.statusLabel = "1u Grief - Hold"
			elseif raw == "hold_below_cost" then
				row.status = "hold_below_cost"
				row.statusLabel = "Below Cost - Hold"
			elseif raw == "hold_deposit_roi" then
				row.status = "hold_deposit_roi"
				row.statusLabel = "High Dep - Hold"
			elseif raw == "no_results" then
				row.status = "no_results"
				row.statusLabel = "No Results"
			elseif raw == "ambiguous" then
				row.status = "ambiguous"
				row.statusLabel = "Ambiguous"
			elseif raw == "timeout" then
				row.status = "timeout"
				row.statusLabel = "Timed Out"
			elseif raw == "error" then
				row.status = "error"
				row.statusLabel = "Error"
			else
				row.status = "safe"
				row.statusLabel = "Safe"
			end
			row.isActionable = isRowActionableForCancelNext(row)
			row._sortRank = computeSortRank(row)
			return
		end

		-- Pre-triage status before live scan completes
		local tri = row.triageStatus
		if tri == "cached_undercut" then
			row.status = "cached_undercut"
			row.statusLabel = "~Undercut"
		elseif tri == "cached_own_alt" then
			if S.options.skipEstimatedAlts then
				row.status = "cached_safe"
				row.statusLabel = "Cached Safe"
			else
				row.status = "cached_undercut"
				row.statusLabel = "~Undercut"
			end
		elseif tri == "cached_safe" then
			row.status = "cached_safe"
			row.statusLabel = "Cached Safe"
		else
			row.status = "unknown"
			row.statusLabel = "Unscanned"
		end
		row.isActionable = false
		row._sortRank = computeSortRank(row)
	end

	S._isHoldStatus = function(st)
		return st == "hold_micro_grief" or st == "hold_below_cost" or st == "hold_deposit_roi"
	end

	local function matchesItemGroup(row)
		local gKey = S.selectedItemGroupKey
		if not gKey or gKey == "" then return true end
		local gID = S.selectedItemGroupID
		if gID ~= nil then
			return (row.itemID or 0) == gID
		end
		return tostring(row.itemID or 0) == gKey
	end

	local function matchesFilter(row, filterKey)
		if filterKey == "all" then return true end
		if filterKey == "sold" then return row.isSold == true end
		if filterKey == "canceled" then return row.isCanceled == true end
		if row.isSold or row.isCanceled then return false end
		if filterKey == "open" then return true end
		if filterKey == "undercut" then
			if row.status == "undercut" or row.status == "cached_undercut" then return true end
			if row.status == "own_alt" and not S.options.skipOwnAlts then return true end
			if row.status == "own_alt_est" and not S.options.skipEstimatedAlts then return true end
			return false
		end
		if filterKey == "own_alt" then
			return row.status == "own_alt" or row.status == "own_alt_est"
		end
		if filterKey == "safe" then
			return row.status == "safe" or row.status == "cached_safe" or S._isHoldStatus(row.status)
		end
		if filterKey == "has_bid" then
			return row.hasBid == true or row.status == "has_bid"
		end
		return true
	end

	local function matchesSearch(row, needleLower, exactNeedle)
		if needleLower == "" then return true end
		local hay = row.searchNameLower or ""
		local buyerHay = row.searchBuyerLower or ""
		if exactNeedle then
			return hay == exactNeedle or (buyerHay ~= "" and buyerHay == exactNeedle)
		end
		if string.find(hay, needleLower, 1, true) ~= nil then
			return true
		end
		if buyerHay ~= "" and string.find(buyerHay, needleLower, 1, true) ~= nil then
			return true
		end
		return false
	end

	local function sortRowsForDisplay(a, b)
		local ra, rb = a._sortRank or 7, b._sortRank or 7
		if ra ~= rb then return ra < rb end
		if ra == 8 then
			local ta, tb = a.timeLeftSeconds or 999999, b.timeLeftSeconds or 999999
			if ta ~= tb then return ta < tb end
			local va, vb = a.totalValue or 0, b.totalValue or 0
			if va ~= vb then return va > vb end
			return (a.auctionID or 0) < (b.auctionID or 0)
		elseif ra == 9 then
			local sa, sb = a.canceledSeq or 0, b.canceledSeq or 0
			if sa ~= sb then return sa > sb end
			return (a.auctionID or 0) > (b.auctionID or 0)
		end
		local ga, gb = a.goldAtRisk or 0, b.goldAtRisk or 0
		if ga ~= gb then return ga > gb end
		return (a.auctionID or 0) < (b.auctionID or 0)
	end

	local function sortSoldRows(a, b)
		local ta, tb = a.timeLeftSeconds or 999999, b.timeLeftSeconds or 999999
		if ta ~= tb then return ta < tb end
		local va, vb = a.totalValue or 0, b.totalValue or 0
		if va ~= vb then return va > vb end
		return (a.auctionID or 0) < (b.auctionID or 0)
	end

	local function sortItemGroups(a, b)
		if a.sortRank ~= b.sortRank then return a.sortRank < b.sortRank end
		local va = (a.goldAtRisk or 0) + (a.totalPending or 0)
		local vb = (b.goldAtRisk or 0) + (b.totalPending or 0)
		if va ~= vb then return va > vb end
		if (a.totalOnSale or 0) ~= (b.totalOnSale or 0) then
			return (a.totalOnSale or 0) > (b.totalOnSale or 0)
		end
		local na, nb = a.searchNameLower or "", b.searchNameLower or ""
		if na ~= nb then return na < nb end
		return a.groupKey < b.groupKey
	end

	local function sortUndercutQueue(a, b)
		local ga, gb = a.goldAtRisk or 0, b.goldAtRisk or 0
		if ga ~= gb then return ga > gb end
		local ua, ub = a.unitPrice or 0, b.unitPrice or 0
		if ua ~= ub then return ua > ub end
		return (a.auctionID or 0) < (b.auctionID or 0)
	end

	local function sortPriorityQueue(a, b)
		if a.tier ~= b.tier then return a.tier < b.tier end
		if a.score ~= b.score then return a.score > b.score end
		if a.totalValue ~= b.totalValue then return a.totalValue > b.totalValue end
		return a.querySig < b.querySig
	end

	local function ensureParsedSearch()
		local rawSearch = type(S.searchText) == "string" and S.searchText or ""
		if S.parsedSearchRaw ~= rawSearch then
			S.parsedSearchRaw = rawSearch
			local trimSearch = rawSearch:match("^%s*(.-)%s*$") or ""
			local exactMatch = trimSearch:match('^"(.*)"$')
			S.parsedSearchExact = exactMatch and exactMatch:lower() or nil
			S.parsedSearchNeedle = trimSearch:lower()
		end
		return S.parsedSearchNeedle, S.parsedSearchExact
	end

	local function removeFirstRef(arr, target)
		local n = #arr
		for i = 1, n do
			if arr[i] == target then
				table.remove(arr, i)
				return true
			end
		end
		return false
	end

	local function binaryInsertSorted(arr, row, cmp)
		local lo, hi = 1, #arr + 1
		while lo < hi do
			local mid = math.floor((lo + hi) * 0.5)
			if cmp(row, arr[mid]) then
				hi = mid
			else
				lo = mid + 1
			end
		end
		table.insert(arr, lo, row)
	end

	local function computeRowStatContribution(row)
		if row.isSold then
			return "sold", 0, 0, false, 0
		end
		if row.isCanceled then
			return "canceled", 0, 0, false, 0
		end
		if row.pendingCancel then
			return nil, 0, 0, false, 0
		end
		local isCancelable = (not row.hasBid) and (not row.pendingCancel)
		local canVal = isCancelable and (row.totalValue or 0) or 0
		local risk = row.goldAtRisk or 0
		if row.hasBid then
			return "hasBid", 0, 0, false, 0
		elseif row.status == "undercut" then
			return "undercut", risk, risk, isCancelable, canVal
		elseif row.status == "cached_undercut" then
			return "cachedUndercut", risk, 0, isCancelable, canVal
		elseif row.status == "own_alt" then
			if not S.options.skipOwnAlts then
				return "ownAlt", risk, risk, isCancelable, canVal
			end
			return "ownAlt", 0, 0, isCancelable, canVal
		elseif row.status == "own_alt_est" then
			if not S.options.skipEstimatedAlts then
				return "ownAltEst", risk, risk, isCancelable, canVal
			end
			return "ownAltEst", 0, 0, isCancelable, canVal
		elseif row.status == "safe" or S._isHoldStatus(row.status) then
			return "safe", 0, 0, isCancelable, canVal
		elseif row.status == "cached_safe" then
			return "cachedSafe", 0, 0, isCancelable, canVal
		end
		return "unknown", 0, 0, isCancelable, canVal
	end

	local function lookupAnyRowByID(aid)
		if not aid then return nil end
		return S.rowsByAuctionID[aid] or S.canceledByAuctionID[aid]
	end

	local function findBestVisibleUndercut()
		local best = nil
		local fRows = S.filteredRows
		for i = 1, #fRows do
			local r = fRows[i]
			if r.isActionable and S.pendingCancel[r.auctionID] == nil then
				if best == nil or sortUndercutQueue(r, best) then
					best = r
				end
			end
		end
		return best
	end

	local function advanceSelectionAfterCancel(canceledAid)
		if S.selectedAuctionID ~= nil and S.selectedAuctionID ~= canceledAid then
			local cur = lookupAnyRowByID(S.selectedAuctionID)
			if cur and (not cur.isCanceled) and (not cur.pendingCancel) and cur._inFiltered then
				S.selectedRow = cur
				return
			end
		end
		local nextPick = findBestVisibleUndercut()
		if not nextPick then
			local fRows = S.filteredRows
			for i = 1, #fRows do
				local r = fRows[i]
				if (not r.isCanceled) and (not r.isSold) and (not r.pendingCancel) then
					nextPick = r
					break
				end
			end
		end
		if not nextPick then
			nextPick = S.undercutQueue[1] or S.filteredRows[1] or S.activeSortedRows[1] or S.soldRows[1]
		end
		if nextPick then
			S.selectedAuctionID = nextPick.auctionID
			S.selectedRow = nextPick
		else
			S.selectedAuctionID = nil
			S.selectedRow = nil
		end
	end

	local function syncSelectionAfterUpdate()
		if S.selectedAuctionID ~= nil then
			local sel = lookupAnyRowByID(S.selectedAuctionID)
			if sel then
				S.selectedRow = sel
			else
				S.selectedAuctionID = nil
				S.selectedRow = nil
			end
		end
		if S.selectedRow == nil then
			local firstPick = S.undercutQueue[1] or S.filteredRows[1] or S.activeSortedRows[1] or S.soldRows[1]
			if firstPick then
				S.selectedAuctionID = firstPick.auctionID
				S.selectedRow = firstPick
			end
		end
	end

	local function resetGroupStats(g, row)
		g.openCount = 0
		g.soldCount = 0
		g.canceledCount = 0
		g.undercutCount = 0
		g.cachedUndercutCount = 0
		g.pendingCount = 0
		g.ownAltCount = 0
		g.hasBidCount = 0
		g.safeCount = 0
		g.totalOnSale = 0
		g.totalPending = 0
		g.goldAtRisk = 0
		g.primaryAuctionID = row and row.auctionID or nil
		g.cancelableAuctionID = nil
		g._ucCanSet = false
		g._ucCanRisk = -1
		g.sortRank = 9
		g._ver = (g._ver or 0) + 1
	end

	local function applyRowToGroup(g, row)
		if (not g.icon or g.icon == ns.QUESTION_ICON) and row.icon then g.icon = row.icon end
		if (row.quality or 1) > (g.quality or 1) then g.quality = row.quality or 1 end
		if row.isCanceled then
			g.canceledCount = g.canceledCount + 1
			if g.sortRank > 5 then g.sortRank = 5 end
		elseif row.isSold then
			g.soldCount = g.soldCount + 1
			g.totalPending = g.totalPending + (row.totalValue or 0)
			if g.sortRank > 4 then
				g.sortRank = 4
				g.primaryAuctionID = row.auctionID
			end
		else
			g.openCount = g.openCount + 1
			g.totalOnSale = g.totalOnSale + (row.totalValue or 0)
			if (not g.cancelableAuctionID) and (not row.hasBid) and (not row.pendingCancel) then
				g.cancelableAuctionID = row.auctionID
			end
			if row.pendingCancel then
				g.pendingCount = (g.pendingCount or 0) + 1
				if g.sortRank > 3 then
					g.sortRank = 3
					g.primaryAuctionID = row.auctionID
				end
			elseif row.status == "undercut" then
				g.undercutCount = g.undercutCount + 1
				g.goldAtRisk = g.goldAtRisk + (row.goldAtRisk or 0)
				if g.sortRank > 1 then
					g.sortRank = 1
					g.primaryAuctionID = row.auctionID
				end
				if (not row.hasBid) and (not row.pendingCancel) then
					local rr = row.goldAtRisk or 0
					if (not g._ucCanSet) or rr > (g._ucCanRisk or -1) then
						g.cancelableAuctionID = row.auctionID
						g._ucCanSet = true
						g._ucCanRisk = rr
					end
				end
			elseif row.status == "cached_undercut" then
				g.cachedUndercutCount = g.cachedUndercutCount + 1
				g.goldAtRisk = g.goldAtRisk + (row.goldAtRisk or 0)
				if g.sortRank > 2 then
					g.sortRank = 2
					g.primaryAuctionID = row.auctionID
				end
				if (not g._ucCanSet) and (not row.hasBid) and (not row.pendingCancel) then
					g.cancelableAuctionID = row.auctionID
				end
			elseif row.status == "own_alt" or row.status == "own_alt_est" then
				g.ownAltCount = g.ownAltCount + 1
				if g.sortRank > 3 then
					g.sortRank = 3
					g.primaryAuctionID = row.auctionID
				end
			elseif row.hasBid then
				g.hasBidCount = g.hasBidCount + 1
				if g.sortRank > 3 then
					g.sortRank = 3
					g.primaryAuctionID = row.auctionID
				end
			else
				if row.status == "safe" or row.status == "cached_safe" or S._isHoldStatus(row.status) then
					g.safeCount = g.safeCount + 1
				end
				if g.sortRank > 3 then
					g.sortRank = 3
					g.primaryAuctionID = row.auctionID
				end
			end
		end
	end

	local function accumulateItemGroupRow(row, groups, pool, byID, n)
		local iid = row.itemID or 0
		local g = byID[iid]
		if not g then
			g = pool[iid]
			if not g then
				local gKey = tostring(iid)
				g = {
					groupKey = gKey,
					itemID = iid,
					name = row.name or ("Item #" .. gKey),
					searchNameLower = row.searchNameLower or "",
					icon = row.icon,
					quality = row.quality or 1,
				}
				pool[iid] = g
			else
				g.name = row.name or g.name
				g.searchNameLower = row.searchNameLower or g.searchNameLower
				if row.icon then g.icon = row.icon end
				g.quality = row.quality or 1
			end
			resetGroupStats(g, row)
			byID[iid] = g
			n = n + 1
			groups[n] = g
		end
		applyRowToGroup(g, row)
		return n
	end

	local function rebuildItemGroups()
		S.itemGroupsDirty = false
		local groups = S.itemGroups
		local pool = S.itemGroupPool
		local byID = S.itemGroupByID
		local oldLen = #groups
		for k in pairs(byID) do
			byID[k] = nil
		end
		local n = 0

		local aRows = S.activeSortedRows
		for i = 1, #aRows do n = accumulateItemGroupRow(aRows[i], groups, pool, byID, n) end
		local sRows = S.soldRows
		for i = 1, #sRows do n = accumulateItemGroupRow(sRows[i], groups, pool, byID, n) end
		local cRows = S.canceledRows
		for i = #cRows, 1, -1 do n = accumulateItemGroupRow(cRows[i], groups, pool, byID, n) end

		for i = n + 1, oldLen do
			groups[i] = nil
		end
		table.sort(groups, sortItemGroups)

		if S.selectedItemGroupKey and not byID[S.selectedItemGroupID or tonumber(S.selectedItemGroupKey) or -1] then
			S.selectedItemGroupKey = nil
			S.selectedItemGroupID = nil
		end
	end

	local function updateSingleItemGroup(iid)
		if not iid then return end
		local rows = S.rowsByItemID[iid]
		local cRows = S.canceledByItemID[iid]
		local hasOwned = (rows ~= nil and #rows > 0)
		local hasCanc = (cRows ~= nil and #cRows > 0)
		local groups = S.itemGroups
		local g = S.itemGroupByID[iid] or S.itemGroupPool[iid]

		if not hasOwned and not hasCanc then
			if g and S.itemGroupByID[iid] then
				S.itemGroupByID[iid] = nil
				removeFirstRef(groups, g)
				if S.selectedItemGroupKey and not S.itemGroupByID[S.selectedItemGroupID or tonumber(S.selectedItemGroupKey) or -1] then
					S.selectedItemGroupKey = nil
					S.selectedItemGroupID = nil
					rebuildFilteredOnly()
				end
			end
			return
		end

		local firstRow = hasOwned and rows[1] or cRows[#cRows]
		if not g then
			local gKey = tostring(iid)
			g = {
				groupKey = gKey,
				itemID = iid,
				name = firstRow.name or ("Item #" .. gKey),
				searchNameLower = firstRow.searchNameLower or "",
				icon = firstRow.icon,
				quality = firstRow.quality or 1,
			}
			S.itemGroupPool[iid] = g
		else
			g.name = firstRow.name or g.name
			g.searchNameLower = firstRow.searchNameLower or g.searchNameLower
			if firstRow.icon then g.icon = firstRow.icon end
			g.quality = firstRow.quality or 1
		end

		resetGroupStats(g, firstRow)
		if hasOwned then
			for i = 1, #rows do
				applyRowToGroup(g, rows[i])
			end
		end
		if hasCanc then
			for i = #cRows, 1, -1 do
				applyRowToGroup(g, cRows[i])
			end
		end

		local wasActive = (S.itemGroupByID[iid] ~= nil)
		S.itemGroupByID[iid] = g
		local pos = nil
		if wasActive then
			for i = 1, #groups do
				if groups[i] == g then
					pos = i
					break
				end
			end
		end
		if pos then
			while pos > 1 and sortItemGroups(groups[pos], groups[pos - 1]) do
				groups[pos], groups[pos - 1] = groups[pos - 1], groups[pos]
				pos = pos - 1
			end
			while pos < #groups and sortItemGroups(groups[pos + 1], groups[pos]) do
				groups[pos], groups[pos + 1] = groups[pos + 1], groups[pos]
				pos = pos + 1
			end
		else
			binaryInsertSorted(groups, g, sortItemGroups)
		end
		S.itemGroupsDirty = false
	end

	local function ensureItemGroupsFresh(force)
		if S.viewsDirty then
			rebuildDerivedViews()
		elseif S.itemGroupsDirty and (force or not S.scanning) then
			rebuildItemGroups()
		end
		return S.itemGroups
	end
	AHCancelEngine.GetItemGroups = ensureItemGroupsFresh

	local function rebuildFilteredOnly()
		if S.viewsDirty then
			rebuildDerivedViews()
			return
		end
		S.filteredDirty = false
		local needleLower, exactLower = ensureParsedSearch()
		local aList = S.activeSortedRows
		local sList = S.soldRows
		local cList = S.canceledRows
		local fList = S.filteredRows
		local oldFLen = #fList
		local fLen = 0
		local filterKey = S.filter

		for i = 1, #aList do
			local row = aList[i]
			if matchesItemGroup(row) and matchesFilter(row, filterKey) and matchesSearch(row, needleLower, exactLower) then
				fLen = fLen + 1
				fList[fLen] = row
				row._inFiltered = true
			else
				row._inFiltered = false
			end
		end
		for i = 1, #sList do
			local row = sList[i]
			if matchesItemGroup(row) and matchesFilter(row, filterKey) and matchesSearch(row, needleLower, exactLower) then
				fLen = fLen + 1
				fList[fLen] = row
				row._inFiltered = true
			else
				row._inFiltered = false
			end
		end
		for i = #cList, 1, -1 do
			local row = cList[i]
			if matchesItemGroup(row) and matchesFilter(row, filterKey) and matchesSearch(row, needleLower, exactLower) then
				fLen = fLen + 1
				fList[fLen] = row
				row._inFiltered = true
			else
				row._inFiltered = false
			end
		end
		for i = fLen + 1, oldFLen do
			fList[i] = nil
		end
		syncSelectionAfterUpdate()
	end

	local function updateRowIncremental(row)
		if not row or row.isSold or row.isCanceled then return end
		local counts = S.counts
		local totals = S.totals

		local oldBucket = row._statBucket
		if oldBucket then
			counts[oldBucket] = (counts[oldBucket] or 0) - 1
		end
		if row._statPend then
			counts.pendingCancel = (counts.pendingCancel or 0) - 1
		end
		if row._statCanCount then
			counts.cancelable = math.max(0, (counts.cancelable or 0) - 1)
		end
		totals.totalCancelable = math.max(0, (totals.totalCancelable or 0) - (row._statCanVal or 0))
		totals.goldAtRisk = (totals.goldAtRisk or 0) - (row._statRisk or 0)
		totals.undercutGoldAtRisk = (totals.undercutGoldAtRisk or 0) - (row._statUcRisk or 0)

		local oldRank = row._sortRank
		local oldAct = row._statActionable == true
		local oldInFilt = row._inFiltered == true

		row.pendingCancel = (S.pendingCancel[row.auctionID] ~= nil)
		applyEffectiveStatus(row)

		local newBucket, newRisk, newUcRisk, newCanCount, newCanVal = computeRowStatContribution(row)
		if newBucket then
			counts[newBucket] = (counts[newBucket] or 0) + 1
		end
		if row.pendingCancel then
			counts.pendingCancel = (counts.pendingCancel or 0) + 1
		end
		if newCanCount then
			counts.cancelable = (counts.cancelable or 0) + 1
		end
		totals.totalCancelable = (totals.totalCancelable or 0) + newCanVal
		totals.goldAtRisk = (totals.goldAtRisk or 0) + newRisk
		totals.undercutGoldAtRisk = (totals.undercutGoldAtRisk or 0) + newUcRisk

		row._statBucket = newBucket
		row._statPend = row.pendingCancel == true
		row._statCanCount = newCanCount == true
		row._statCanVal = newCanVal
		row._statRisk = newRisk
		row._statUcRisk = newUcRisk

		local newAct = row.isActionable == true
		if oldAct ~= newAct then
			if oldAct then
				removeFirstRef(S.undercutQueue, row)
			else
				binaryInsertSorted(S.undercutQueue, row, sortUndercutQueue)
			end
			row._statActionable = newAct
		end

		local rankChanged = (oldRank ~= row._sortRank)
		if rankChanged then
			removeFirstRef(S.activeSortedRows, row)
			binaryInsertSorted(S.activeSortedRows, row, sortRowsForDisplay)
		end

		local needleLower, exactLower = ensureParsedSearch()
		local newInFilt = matchesItemGroup(row) and matchesFilter(row, S.filter) and matchesSearch(row, needleLower, exactLower)
		if oldInFilt and not newInFilt then
			removeFirstRef(S.filteredRows, row)
			row._inFiltered = false
		elseif (not oldInFilt) and newInFilt then
			binaryInsertSorted(S.filteredRows, row, sortRowsForDisplay)
			row._inFiltered = true
		elseif oldInFilt and newInFilt and rankChanged then
			removeFirstRef(S.filteredRows, row)
			binaryInsertSorted(S.filteredRows, row, sortRowsForDisplay)
		end
	end

	local function removeRowIncremental(row)
		if not row then return end
		local counts = S.counts
		local totals = S.totals
		counts.total = math.max(0, (counts.total or 0) - 1)
		if row.isSold then
			counts.sold = math.max(0, (counts.sold or 0) - 1)
			totals.totalPending = math.max(0, (totals.totalPending or 0) - (row.totalValue or 0))
			removeFirstRef(S.soldRows, row)
			if row._inFiltered then
				removeFirstRef(S.filteredRows, row)
				row._inFiltered = false
			end
			return
		end
		counts.active = math.max(0, (counts.active or 0) - 1)
		totals.totalOnSale = math.max(0, (totals.totalOnSale or 0) - (row.totalValue or 0))
		if row._statBucket then
			counts[row._statBucket] = math.max(0, (counts[row._statBucket] or 0) - 1)
		end
		if row._statPend then
			counts.pendingCancel = math.max(0, (counts.pendingCancel or 0) - 1)
		end
		if row._statCanCount then
			counts.cancelable = math.max(0, (counts.cancelable or 0) - 1)
		end
		totals.totalCancelable = math.max(0, (totals.totalCancelable or 0) - (row._statCanVal or 0))
		totals.goldAtRisk = math.max(0, (totals.goldAtRisk or 0) - (row._statRisk or 0))
		totals.undercutGoldAtRisk = math.max(0, (totals.undercutGoldAtRisk or 0) - (row._statUcRisk or 0))
		if row._statActionable then
			removeFirstRef(S.undercutQueue, row)
			row._statActionable = false
		end
		removeFirstRef(S.activeSortedRows, row)
		if row._inFiltered then
			removeFirstRef(S.filteredRows, row)
			row._inFiltered = false
		end
	end

	rebuildDerivedViews = function()
		S.viewsDirty = false
		S.filteredDirty = false
		local counts = S.counts
		counts.total = 0
		counts.active = 0
		counts.cancelable = 0
		counts.undercut = 0
		counts.cachedUndercut = 0
		counts.ownAlt = 0
		counts.ownAltEst = 0
		counts.safe = 0
		counts.cachedSafe = 0
		counts.hasBid = 0
		counts.pendingCancel = 0
		counts.sold = 0
		counts.canceled = #S.canceledRows
		counts.unknown = 0

		local totals = S.totals
		totals.totalOnSale = 0
		totals.totalCancelable = 0
		totals.totalPending = 0
		totals.goldAtRisk = 0
		totals.undercutGoldAtRisk = 0

		local qList = S.undercutQueue
		local aList = S.activeSortedRows
		local sList = S.soldRows
		local oldQLen = #qList
		local oldALen = #aList
		local oldSLen = #sList
		local qLen, aLen, sLen = 0, 0, 0

		for i = 1, #S.ownedRows do
			local row = S.ownedRows[i]
			row.pendingCancel = (S.pendingCancel[row.auctionID] ~= nil)
			applyEffectiveStatus(row)
			counts.total = counts.total + 1

			if row.isSold then
				counts.sold = counts.sold + 1
				totals.totalPending = totals.totalPending + (row.totalValue or 0)
				row._statBucket = "sold"
				row._statPend = false
				row._statCanCount = false
				row._statCanVal = 0
				row._statRisk = 0
				row._statUcRisk = 0
				row._statActionable = false
				sLen = sLen + 1
				sList[sLen] = row
			else
				counts.active = counts.active + 1
				totals.totalOnSale = totals.totalOnSale + (row.totalValue or 0)

				if row.pendingCancel then
					counts.pendingCancel = counts.pendingCancel + 1
				end

				local bucket, addRisk, addUcRisk, addCanCount, addCanVal = computeRowStatContribution(row)
				if bucket then
					counts[bucket] = (counts[bucket] or 0) + 1
				end
				if addCanCount then
					counts.cancelable = counts.cancelable + 1
				end
				totals.totalCancelable = totals.totalCancelable + addCanVal
				totals.goldAtRisk = totals.goldAtRisk + addRisk
				totals.undercutGoldAtRisk = totals.undercutGoldAtRisk + addUcRisk
				row._statBucket = bucket
				row._statPend = row.pendingCancel == true
				row._statCanCount = addCanCount == true
				row._statCanVal = addCanVal
				row._statRisk = addRisk
				row._statUcRisk = addUcRisk

				aLen = aLen + 1
				aList[aLen] = row

				if row.isActionable then
					qLen = qLen + 1
					qList[qLen] = row
					row._statActionable = true
				else
					row._statActionable = false
				end
			end
		end

		for i = qLen + 1, oldQLen do qList[i] = nil end
		for i = aLen + 1, oldALen do aList[i] = nil end
		for i = sLen + 1, oldSLen do sList[i] = nil end

		table.sort(qList, sortUndercutQueue)
		table.sort(aList, sortRowsForDisplay)
		table.sort(sList, sortSoldRows)

		rebuildItemGroups()
		rebuildFilteredOnly()
	end

	local function pruneRecentlyCanceled()
		local now = nowMono()
		for aid, ts in pairs(S.recentlyCanceledIDs) do
			if (now - (tonumber(ts) or 0)) > RECENT_CANCEL_TTL_SEC then
				S.recentlyCanceledIDs[aid] = nil
			end
		end
		for aid, ts in pairs(S.externalCancelIntent) do
			if (now - (tonumber(ts) or 0)) > EXTERNAL_CANCEL_INTENT_TTL_SEC then
				S.externalCancelIntent[aid] = nil
			end
		end
	end

	local function indexRowIntoMaps(row)
		S.rowsByAuctionID[row.auctionID] = row
		local byId = S.rowsByItemID[row.itemID]
		if not byId then
			byId = {}
			S.rowsByItemID[row.itemID] = byId
		end
		byId[#byId + 1] = row

		local byItem = S.rowsByItemKey[row.itemKeyString]
		if not byItem then
			byItem = {}
			S.rowsByItemKey[row.itemKeyString] = byItem
		end
		byItem[#byItem + 1] = row

		local byQuery = S.rowsByQueryKey[row.queryKeySig]
		if not byQuery then
			byQuery = {}
			S.rowsByQueryKey[row.queryKeySig] = byQuery
		end
		byQuery[#byQuery + 1] = row
	end

	local function sortDesc(a, b)
		return a > b
	end

	local function getRecentDayStrings(wallNow)
		if not (wallNow and wallNow > 0) then return nil, nil, nil end
		local dateFn = _G.date or os.date
		if type(dateFn) ~= "function" then return nil, nil, nil end
		local okT, today = pcall(dateFn, "%Y-%m-%d", wallNow)
		if not (okT and type(today) == "string") then return nil, nil, nil end
		local okY, yest = pcall(dateFn, "%Y-%m-%d", wallNow - 86400)
		local okT2, twoAgo = pcall(dateFn, "%Y-%m-%d", wallNow - 172800)
		return today, (okY and yest or nil), (okT2 and twoAgo or nil)
	end

	local function isRecentDayKey(dKey, today, yest, twoAgo)
		if type(dKey) ~= "string" then return false end
		if today then
			return dKey == today or (yest ~= nil and dKey == yest) or (twoAgo ~= nil and dKey == twoAgo)
		end
		return dKey:match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil
	end

	local function buildRecentLedgerBuyerIndex()
		local db = _G.MerchantMasterLedgerDB
		if type(db) ~= "table" or isSecretTbl(db) then return nil end
		local days = db.days
		if type(days) ~= "table" or isSecretTbl(days) then return nil end

		local activeEcon = nil
		if type(ns.DetectActiveEconomy) == "function" then
			local okEc, ec = pcall(ns.DetectActiveEconomy)
			if okEc and readable(ec) and type(ec) == "string" and ec ~= "" then
				activeEcon = ec
			end
		end
		local activeChar = nil
		if ns.Store and type(ns.Store.CurrentCharAndEcon) == "function" then
			local okCh, ch, ec = pcall(ns.Store.CurrentCharAndEcon)
			if okCh then
				if readable(ch) and type(ch) == "string" and ch ~= "" then
					activeChar = ch
				end
				if (not activeEcon) and readable(ec) and type(ec) == "string" and ec ~= "" then
					activeEcon = ec
				end
			end
		end
		local wallNow = nowWall()
		local today, yest, twoAgo = getRecentDayStrings(wallNow)

		local dayKeys = {}
		for dKey, dVal in pairs(days) do
			if readable(dKey) and isRecentDayKey(dKey, today, yest, twoAgo) and type(dVal) == "table" and not isSecretTbl(dVal) and type(dVal.r) == "table" and not isSecretTbl(dVal.r) then
				dayKeys[#dayKeys + 1] = dKey
			end
		end
		if #dayKeys == 0 then return nil end
		table.sort(dayKeys, sortDesc)

		local byAid = {}
		local bySig = {}
		local byTotal = {}
		local scanned = 0
		local maxDays = math.min(3, #dayKeys)
		for di = 1, maxDays do
			local rows = days[dayKeys[di]].r
			for ri = #rows, 1, -1 do
				local ev = rows[ri]
				if type(ev) == "table" and not isSecretTbl(ev) and readable(ev.type) and ev.type == "AH_SELL" then
					local econOk = true
					if activeEcon and readable(ev.econ) and type(ev.econ) == "string" and ev.econ ~= "" and ev.econ ~= activeEcon then
						econOk = false
					end
					if econOk and activeChar and readable(ev.char) and type(ev.char) == "string" and ev.char ~= "" and ev.char ~= activeChar then
						econOk = false
					end
					local ageOk = true
					local evTs = safeNum(ev.time)
					if evTs and wallNow > 0 and (wallNow - evTs) > 172800 then
						ageOk = false
					end
					if econOk and ageOk then
						scanned = scanned + 1
						local extra = (type(ev.extra) == "table" and not isSecretTbl(ev.extra)) and ev.extra or nil
						local bName = extra and ((readable(extra.buyer) and type(extra.buyer) == "string" and extra.buyer ~= "" and extra.buyer)
							or (readable(extra.counterparty) and type(extra.counterparty) == "string" and extra.counterparty ~= "" and extra.counterparty))
						if bName then
							local evAid = extra and safeInt(extra.auctionID)
							if evAid and evAid > 0 and not byAid[evAid] then
								byAid[evAid] = bName
							end
							local evIid = safeInt(ev.itemID)
							local evQty = math.max(1, safeInt(ev.qty) or 1)
							local evUnit = safeInt(ev.unit) or 0
							if evIid and evIid > 0 then
								if evUnit > 0 then
									local sig = tostring(evIid) .. ":" .. tostring(evQty) .. ":" .. tostring(evUnit)
									if not bySig[sig] then
										bySig[sig] = bName
									end
								end
								local evTotal = safeInt(ev.total) or 0
								if evTotal > 0 then
									local tSig = tostring(evIid) .. ":" .. tostring(evQty) .. ":" .. tostring(evTotal)
									if not byTotal[tSig] then
										byTotal[tSig] = bName
									end
								end
								local evGross = extra and (safeInt(extra.gross) or 0) or 0
								if evGross > 0 and evGross ~= evTotal then
									local gSig = tostring(evIid) .. ":" .. tostring(evQty) .. ":" .. tostring(evGross)
									if not byTotal[gSig] then
										byTotal[gSig] = bName
									end
								end
							end
						end
						if scanned >= 200 then
							return { byAid = byAid, bySig = bySig, byTotal = byTotal }
						end
					end
				end
			end
		end
		if next(byAid) == nil and next(bySig) == nil and next(byTotal) == nil then return nil end
		return { byAid = byAid, bySig = bySig, byTotal = byTotal }
	end

	local function resolveMissingBidders(rows)
		local needLedger = false
		for i = 1, #rows do
			local r = rows[i]
			if r.isSold and not r.buyer then
				needLedger = true
				break
			end
		end
		local ah = _G.C_AuctionHouse
		local hasReqApi = (ah and type(ah.RequestOwnedAuctionBidderInfo) == "function")
		local ledgerIdx = needLedger and buildRecentLedgerBuyerIndex() or nil
		local reqCount = 0
		local changed = false

		for i = 1, #rows do
			local r = rows[i]
			local aid = r.auctionID
			if r.isSold then
				if not r.buyer and S.bidderNameCache[aid] then
					r.buyer = S.bidderNameCache[aid]
					r.buyerSource = "cache"
					changed = true
				end
				if (not r.buyer) and hasReqApi and (not S.requestedBidderIDs[aid]) and reqCount < MAX_BIDDER_REQUESTS_PER_REFRESH then
					S.requestedBidderIDs[aid] = true
					reqCount = reqCount + 1
					local okB, bName = pcall(ah.RequestOwnedAuctionBidderInfo, aid)
					if okB and readable(bName) and type(bName) == "string" and bName ~= "" then
						S.bidderNameCache[aid] = bName
						r.buyer = bName
						r.buyerSource = "api"
						changed = true
					end
				end
				if (not r.buyer) and ledgerIdx then
					local lName = ledgerIdx.byAid[aid]
					if not lName then
						local sig = tostring(r.itemID or 0) .. ":" .. tostring(r.quantity or 1) .. ":" .. tostring(safeInt(r.unitPrice) or 0)
						lName = ledgerIdx.bySig[sig]
					end
					if (not lName) and ledgerIdx.byTotal then
						local tSig = tostring(r.itemID or 0) .. ":" .. tostring(r.quantity or 1) .. ":" .. tostring(safeInt(r.totalValue) or 0)
						lName = ledgerIdx.byTotal[tSig]
					end
					if lName then
						r.buyer = lName
						r.buyerSource = "ledger"
						changed = true
					end
				end
				r.searchBuyerLower = (type(r.buyer) == "string" and r.buyer ~= "") and r.buyer:lower() or ""
			elseif r.hasBid then
				if (not r.bidder) and S.bidderNameCache[aid] then
					r.bidder = S.bidderNameCache[aid]
					changed = true
				end
				if (not r.bidder) and hasReqApi and (not S.requestedBidderIDs[aid]) and reqCount < MAX_BIDDER_REQUESTS_PER_REFRESH then
					S.requestedBidderIDs[aid] = true
					reqCount = reqCount + 1
					local okB, bName = pcall(ah.RequestOwnedAuctionBidderInfo, aid)
					if okB and readable(bName) and type(bName) == "string" and bName ~= "" then
						S.bidderNameCache[aid] = bName
						r.bidder = bName
						changed = true
					end
				end
				r.searchBuyerLower = (type(r.bidder) == "string" and r.bidder ~= "") and r.bidder:lower() or ""
			else
				r.searchBuyerLower = ""
			end
		end
		return changed
	end

	local function ingestOwnedAuctions()
		local ah = _G.C_AuctionHouse
		if not (ah and type(ah.GetNumOwnedAuctions) == "function" and type(ah.GetOwnedAuctionInfo) == "function") then
			return false
		end

		-- Build Own-Alt lookup set ONCE per OWNED_AUCTIONS_UPDATED
		if ns.AHChrome and type(ns.AHChrome.BuildOwnAltSet) == "function" then
			S.ownAltSet = ns.AHChrome.BuildOwnAltSet()
		else
			S.ownAltSet = {}
		end

		pruneRecentlyCanceled()

		local okN, rawN = pcall(ah.GetNumOwnedAuctions)
		local numOwned = (okN and safeInt(rawN)) or 0
		if numOwned < 0 then numOwned = 0 end

		local rows = {}
		S.rowsByAuctionID = {}
		S.rowsByItemID = {}
		S.rowsByItemKey = {}
		S.rowsByQueryKey = {}
		local wallNow = nowWall()
		local findEstAlt = ns.AHChrome and ns.AHChrome.FindEstimatedAltLot
		local priceBucket = getCachedPricesBucket()
		local metaCache = {}
		local minPriceCache = {}
		local soldReclaimedName = nil
		installExternalCancelHook()

		for i = 1, numOwned do
			local okI, info = pcall(ah.GetOwnedAuctionInfo, i)
			if okI and type(info) == "table" and not isSecretTbl(info) then
				local aid = safeInt(info.auctionID)
				local rawKey = (type(info.itemKey) == "table" and not isSecretTbl(info.itemKey)) and info.itemKey or nil
				local iid = rawKey and safeInt(rawKey.itemID) or nil

				if aid and aid > 0 and iid and iid > 0 and iid ~= WOW_TOKEN_ID then
					local statusCode = safeInt(info.status) or 0
					local isSold = (statusCode == 1)
					if isSold then
						S.recentlyCanceledIDs[aid] = nil
						S.externalCancelIntent[aid] = nil
						local prevCanc = S.canceledByAuctionID[aid]
						if prevCanc then
							S.canceledByAuctionID[aid] = nil
							removeFirstRef(S.canceledRows, prevCanc)
							local prevBucket = prevCanc.itemID and S.canceledByItemID[prevCanc.itemID] or nil
							if prevBucket then
								removeFirstRef(prevBucket, prevCanc)
								if #prevBucket == 0 then S.canceledByItemID[prevCanc.itemID] = nil end
							end
							S.counts.canceled = #S.canceledRows
							S.totals.canceledCountSession = math.max(0, (S.totals.canceledCountSession or 0) - 1)
							S.totals.canceledGoldSession = math.max(0, (S.totals.canceledGoldSession or 0) - (prevCanc.totalValue or 0))
							if not soldReclaimedName then
								soldReclaimedName = prevCanc.name
							end
						end
					end
					if isSold or S.recentlyCanceledIDs[aid] == nil then
						local qty = math.max(1, safeInt(info.quantity) or 1)
						local buyout = safeNum(info.buyoutAmount)
						local bid = safeNum(info.bidAmount)
						local rawBidder = (readable(info.bidder) and type(info.bidder) == "string" and info.bidder ~= "") and info.bidder or nil
						local itemLink = (readable(info.itemLink) and type(info.itemLink) == "string") and info.itemLink or nil
						local timeLeftSec = safeNum(info.timeLeftSeconds)
						local timeLeftBand = safeInt(info.timeLeft)

						if rawBidder and not S.bidderNameCache[aid] then
							S.bidderNameCache[aid] = rawBidder
						end

						local mKey = tostring(iid) .. ":" .. tostring(safeInt(rawKey.itemLevel) or 0) .. ":" .. tostring(safeInt(rawKey.itemSuffix) or 0) .. ":" .. tostring(safeInt(rawKey.battlePetSpeciesID) or 0) .. (itemLink and ("|" .. itemLink) or "")
						local mRec = metaCache[mKey]
						local name, quality, icon, classID, isCommodity, isEquipment
						if mRec then
							name, quality, icon, classID, isCommodity, isEquipment = mRec[1], mRec[2], mRec[3], mRec[4], mRec[5], mRec[6]
						else
							name, quality, icon, classID, isCommodity, isEquipment = resolveItemMetadata(rawKey, itemLink)
							metaCache[mKey] = { name, quality, icon, classID, isCommodity, isEquipment, tostring(name or ""):lower() }
							mRec = metaCache[mKey]
						end
						local queryKey, compareKey, queryKeySig, itemKeyString = buildRowKeys(rawKey, itemLink, isCommodity, isEquipment)

						local rawAmount = (buyout and buyout > 0) and buyout or ((bid and bid > 0) and bid or 0)
						local unitPrice
						local totalValue
						if isSold then
							-- WoW GetOwnedAuctionInfo reports total stack payout on sold auctions (status == 1), never per-unit
							totalValue = rawAmount
							unitPrice = (qty > 0) and math.floor((totalValue / qty) + 0.5) or totalValue
						else
							unitPrice = rawAmount
							totalValue = isCommodity and (unitPrice * qty) or unitPrice
						end

						local resolvedName = rawBidder or S.bidderNameCache[aid]
						local hasRawBidderKey = (not isSold) and ((resolvedName ~= nil) or (readable(info.bidder) and info.bidder ~= nil) or (readable(info.hasBid) and info.hasBid == true))
						local row = {
							auctionID = aid,
							itemID = iid,
							itemKey = rawKey,
							queryKey = queryKey,
							compareKey = compareKey,
							queryKeySig = queryKeySig,
							itemKeyString = itemKeyString,
							itemLink = itemLink,
							name = name,
							searchNameLower = mRec[7],
							searchBuyerLower = resolvedName and resolvedName:lower() or "",
							quality = quality or 1,
							icon = icon,
							classID = classID,
							isCommodity = isCommodity and true or false,
							isEquipment = isEquipment and true or false,
							quantity = qty,
							buyoutAmount = buyout,
							bidAmount = bid,
							unitPrice = unitPrice,
							totalValue = totalValue,
							goldAtRisk = isSold and 0 or totalValue,
							bidder = (not isSold) and resolvedName or nil,
							buyer = isSold and resolvedName or nil,
							buyerSource = (isSold and resolvedName) and (rawBidder and "owned" or "cache") or nil,
							hasBid = hasRawBidderKey,
							isSold = isSold,
							isCanceled = false,
							rowKind = isSold and "sold" or "open",
							statusCode = statusCode,
							timeLeftSeconds = timeLeftSec,
							timeLeft = timeLeftBand,
							pendingCancel = (not isSold) and (S.pendingCancel[aid] ~= nil),
							liveScanned = false,
							rawLiveStatus = nil,
							triageStatus = "unknown",
							status = "unknown",
							statusLabel = "Unscanned",
							minPrice = nil,
							cachedMinPrice = nil,
							itemsAhead = nil,
							altName = nil,
							truncatedFallback = false,
						}

						-- Preserve live scan verdict if already scanned in this AH session
						local prev = S.preservedVerdicts[aid]
						if prev and prev.unitPrice == row.unitPrice and prev.quantity == row.quantity and not row.isSold then
							row.liveScanned = true
							row.rawLiveStatus = prev.rawLiveStatus
							row.minPrice = prev.minPrice
							row.itemsAhead = prev.itemsAhead
							row.altName = prev.altName
							row.truncatedFallback = prev.truncatedFallback
						elseif (not isSold) and (not row.hasBid) and buyout and buyout > 0 then
							-- <1ms warm-cache pre-triage via MerchantMasterDB.ahPrices + MerchantMasterLedgerDB.lots
							local cachedPrice = minPriceCache[iid]
							if cachedPrice == nil then
								cachedPrice = lookupCachedMinPrice(iid, priceBucket) or false
								minPriceCache[iid] = cachedPrice
							end
							if cachedPrice and cachedPrice > 0 then
								row.cachedMinPrice = cachedPrice
								row.minPrice = cachedPrice
								if cachedPrice < unitPrice then
									local estAlt = (type(findEstAlt) == "function")
										and findEstAlt(iid, cachedPrice, math.max(qty, 999999), S.ownAltSet, wallNow)
										or nil
									if estAlt then
										row.triageStatus = "cached_own_alt"
										row.altName = estAlt
									else
										row.triageStatus = "cached_undercut"
									end
								else
									row.triageStatus = "cached_safe"
								end
							end
						end

						rows[#rows + 1] = row
						indexRowIntoMaps(row)
					end
				end
			end
		end

		S.ownedRows = rows
		S.ownedLoaded = true
		S.ownedEconKey = resolveActiveEconomy()
		S.ownedStale = false
		S.ownedRefreshGen = (S.ownedRefreshGen or 0) + 1
		syncOptionsFromDBOnce()
		local confirmedCount = 0
		local lastConfirmedRow = nil
		local soldBeforeCancelRow = nil
		local stillLiveRow = nil
		if next(S.pendingCancel) ~= nil then
			local now = nowMono()
			for aid, pend in pairs(S.pendingCancel) do
				local liveRow = S.rowsByAuctionID[aid]
				if liveRow == nil then
					cancelTimerObj(pend.timer)
					S.pendingCancel[aid] = nil
					S.externalCancelIntent[aid] = nil
					S.recentlyCanceledIDs[aid] = now
					S.preservedVerdicts[aid] = nil
					if S.cancelConfirm and S.cancelConfirm.auctionID == aid then
						clearCancelConfirm()
					end
					local pRow = pend.row
					if pRow and not S.canceledByAuctionID[aid] then
						S.totals.canceledCountSession = (S.totals.canceledCountSession or 0) + 1
						S.totals.canceledGoldSession = (S.totals.canceledGoldSession or 0) + (pRow.totalValue or 0)
						recordCanceledSessionRow(pRow, aid)
						recalculateSiblingsAfterCancel(pRow)
						confirmedCount = confirmedCount + 1
						lastConfirmedRow = pRow
					end
				elseif liveRow.isSold then
					cancelTimerObj(pend.timer)
					S.pendingCancel[aid] = nil
					liveRow.pendingCancel = false
					S.recentlyCanceledIDs[aid] = nil
					S.externalCancelIntent[aid] = nil
					if S.cancelConfirm and S.cancelConfirm.auctionID == aid then
						clearCancelConfirm()
					end
					soldBeforeCancelRow = liveRow
				elseif (now - (pend.at or 0)) >= 1.4 then
					cancelTimerObj(pend.timer)
					S.pendingCancel[aid] = nil
					S.externalCancelIntent[aid] = nil
					liveRow.pendingCancel = false
					stillLiveRow = liveRow
				end
			end
			if next(S.pendingCancel) ~= nil and S.postCancelRefreshTimer == nil then
				schedulePostCancelRefresh(POST_CANCEL_REFRESH_SEC)
			end
		end
		rebuildDerivedViews()
		if confirmedCount > 1 then
			local leftUc = #S.undercutQueue
			local tail = (leftUc > 0) and string.format(" | %d undercut left", leftUc) or ""
			setNotice(string.format("Canceled %d auctions.%s", confirmedCount, tail), "positive")
		elseif confirmedCount == 1 and lastConfirmedRow then
			local leftUc = #S.undercutQueue
			setNotice(string.format("Canceled %s x%d (%s) | %d undercut left",
				tostring(lastConfirmedRow.name or "auction"),
				lastConfirmedRow.quantity or 1,
				formatNoticePrice(lastConfirmedRow.unitPrice),
				leftUc), "positive")
		elseif soldBeforeCancelRow then
			setNotice(tostring(soldBeforeCancelRow.name or "Auction") .. " sold before cancel completed.", "positive")
		elseif soldReclaimedName then
			setNotice(tostring(soldReclaimedName) .. " sold before cancel completed.", "positive")
		elseif stillLiveRow then
			setNotice(tostring(stillLiveRow.name or "Auction") .. " still listed - cancel may not have completed.", "warning")
		end
		syncEventRegistration()
		if resolveMissingBidders(rows) and S.searchText ~= "" then
			rebuildFilteredOnly()
		end
		return true
	end

	local function buildPriorityQueue(onlyUnscanned)
		local queue = {}
		local queuedSet = {}
		local selectedSig = S.selectedRow and S.selectedRow.queryKeySig or nil

		for qSig, group in pairs(S.rowsByQueryKey) do
			local sample = nil
			local hasWarmUndercut = false
			local hasUnscanned = false
			local warmRisk = 0
			local totalVal = 0
			local needsScan = false

			for i = 1, #group do
				local r = group[i]
				if (not r.isSold) and (not r.hasBid) and (not r.pendingCancel)
					and r.buyoutAmount and r.buyoutAmount > 0 then
					if (not onlyUnscanned) or (not r.liveScanned) then
						needsScan = true
						if not sample then sample = r end
						totalVal = totalVal + (r.totalValue or 0)
						if r.triageStatus == "cached_undercut" then
							hasWarmUndercut = true
							warmRisk = warmRisk + (r.goldAtRisk or 0)
						elseif r.triageStatus == "unknown" then
							hasUnscanned = true
						end
					end
				end
			end

			if needsScan and sample then
				local isSel = (selectedSig ~= nil and qSig == selectedSig)
				local tier = isSel and 1 or (hasWarmUndercut and 2 or (hasUnscanned and 3 or 4))
				local score = (tier == 2) and warmRisk or totalVal
				queue[#queue + 1] = {
					querySig = qSig,
					queryKey = sample.queryKey,
					itemID = sample.itemID,
					isCommodity = sample.isCommodity,
					isEquipment = sample.isEquipment,
					tier = tier,
					score = score,
					totalValue = totalVal,
					warmRisk = warmRisk,
				}
				queuedSet[qSig] = true
			end
		end

		table.sort(queue, sortPriorityQueue)

		S.scanQueue = queue
		S.scanQueueHead = 1
		S.scanQueueTail = #queue
		S.scanQueuedSet = queuedSet
		S.scanTotal = #queue
		S.scanDone = 0
		S.scanProgress = (#queue == 0) and 1 or 0
	end

	local function updateProgress()
		if S.scanTotal <= 0 then
			S.scanProgress = S.scanning and 0 or 1
		else
			S.scanProgress = math.max(0, math.min(1, S.scanDone / S.scanTotal))
		end
	end

	local function isPlayerOwnerName(nameStr, ownAltSet)
		if type(nameStr) ~= "string" or nameStr == "" then return false end
		if nameStr == "player" then return true end
		local b1, bN = nameStr:byte(1), nameStr:byte(#nameStr)
		local trimmed = (b1 <= 32 or bN <= 32) and (nameStr:match("^%s*(.-)%s*$") or "") or nameStr
		local low = trimmed:lower()
		if low == "player" then return true end
		local dashPos = low:find("-", 1, true)
		local bare = dashPos and low:sub(1, dashPos - 1) or low
		if ownAltSet then
			if type(ownAltSet.currentFullLower) == "string" and ownAltSet.currentFullLower ~= ""
				and (low == ownAltSet.currentFullLower or bare == ownAltSet.currentFullLower) then
				return true
			end
			if type(ownAltSet.currentPlayerLower) == "string" and ownAltSet.currentPlayerLower ~= ""
				and (low == ownAltSet.currentPlayerLower or bare == ownAltSet.currentPlayerLower) then
				return true
			end
		end
		return false
	end

	local function classifyTierOwnership(itemID, unitPrice, quantity, containsOwnerItem, numOwnerItems, owners, totalNumberOfOwners, wallNow, isOwnAltFn, findEstAltFn)
		local ownAltSet = S.ownAltSet
		if isOwnAltFn == nil then isOwnAltFn = ns.AHChrome and ns.AHChrome.IsOwnAltOwner end
		if findEstAltFn == nil then findEstAltFn = ns.AHChrome and ns.AHChrome.FindEstimatedAltLot end

		local ownCnt = numOwnerItems or 0
		local isSelfExclusive = (containsOwnerItem == true) and (quantity > 0) and (ownCnt >= quantity)
		if isSelfExclusive then
			return "self", nil
		end

		-- Strict Verified Own Alt check: totalNumberOfOwners > 0, #owners == totalNumberOfOwners,
		-- and 100% of owners are "player" (self) or in BuildOwnAltSet().
		local ownerList = (type(owners) == "table" and not isSecretTbl(owners)) and owners or EMPTY_TBL
		local numListedOwners = #ownerList
		local totalOwners = safeInt(totalNumberOfOwners) or 0

		if totalOwners > 0 and numListedOwners == totalOwners then
			local allKnown = true
			local firstAlt = nil
			for i = 1, numListedOwners do
				local oName = ownerList[i]
				if not readable(oName) or type(oName) ~= "string" or oName == "" then
					allKnown = false
					break
				end
				if not isPlayerOwnerName(oName, ownAltSet) then
					local alt = (type(isOwnAltFn) == "function") and isOwnAltFn(oName, ownAltSet) or nil
					if alt then
						firstAlt = firstAlt or alt
					else
						allKnown = false
						break
					end
				end
			end
			if allKnown then
				if firstAlt then
					return "own_alt", firstAlt
				end
				if containsOwnerItem then
					return "self", nil
				end
			end
			-- Full non-truncated owner list included an external competitor
			return "external", nil
		end

		-- Check visible owners[] on truncated tiers BEFORE ledger estimation:
		-- if a known external competitor is already visible, classify immediately as "external".
		if numListedOwners > 0 then
			for i = 1, numListedOwners do
				local oName = ownerList[i]
				if readable(oName) and type(oName) == "string" and oName ~= "" then
					if not isPlayerOwnerName(oName, ownAltSet) then
						local alt = (type(isOwnAltFn) == "function") and isOwnAltFn(oName, ownAltSet) or nil
						if not alt then
							return "external", nil
						end
					end
				end
			end
		end

		-- Truncated or empty commodity owner list -> try Estimated Own Alt via ledger lots
		local nonSelfQty = containsOwnerItem and math.max(0, quantity - ownCnt) or quantity
		local nonSelfOwners = (totalOwners > 0 and containsOwnerItem) and math.max(0, totalOwners - 1) or totalOwners
		if nonSelfQty > 0 and type(findEstAltFn) == "function" then
			local estAlt, matchedQty, matchedCount = findEstAltFn(itemID, unitPrice, nonSelfQty, ownAltSet, wallNow or nowWall(), nonSelfOwners)
			if estAlt then
				if nonSelfOwners > 1 then
					if (tonumber(matchedCount) or 0) >= nonSelfOwners and (tonumber(matchedQty) or 0) >= nonSelfQty then
						return "own_alt_est", estAlt
					end
				else
					return "own_alt_est", estAlt
				end
			end
		end

		return "external", nil
	end

	local function savePreservedVerdict(row, rawStatus, minPrice, itemsAhead, altName, truncFallback)
		local v = S.preservedVerdicts[row.auctionID]
		if not v then
			v = {}
			S.preservedVerdicts[row.auctionID] = v
		end
		v.unitPrice = row.unitPrice
		v.quantity = row.quantity
		v.rawLiveStatus = rawStatus
		v.minPrice = minPrice
		v.itemsAhead = itemsAhead
		v.altName = altName
		v.truncatedFallback = truncFallback and true or false
	end

	-- V8 Anti-1u-Grief, Below-Cost Hold & Deposit-ROI Floor (mk-1 V8)
	local function estimateRowRelistDeposit(row)
		if not row then return 0 end
		local iid = row.itemID
		local qty = math.max(1, safeInt(row.quantity) or 1)
		local vs = 0
		if iid and iid > 0 and type(ns.GetVendorSellPrice) == "function" then
			local okV, v = pcall(ns.GetVendorSellPrice, iid)
			if okV and safeNum(v) and v > 0 then vs = math.floor(v + 0.5) end
		end
		if vs <= 0 then return 0 end
		local cut = (type(ns.GetDynamicAHCut) == "function" and safeNum(ns.GetDynamicAHCut())) or 0.05
		local rate = (cut >= 0.14) and 25 or 5
		local tl = safeNum(row.timeLeftSeconds) or 0
		local durH = (tl > 28800) and 24 or 8
		return math.max(100, math.floor(vs * qty * rate * durH / 200))
	end

	local function evaluateV8HoldStatus(row, isComm, externalAhead, minExternalPrice, myPrice, foundOwn)
		local cfg = S.v8Cfg
		if not (cfg and cfg.enabled ~= false) then
			return nil, 0
		end
		local qty = math.max(1, safeInt(row.quantity) or 1)
		local relistDep = estimateRowRelistDeposit(row)
		local newPrice = (minExternalPrice and minExternalPrice > 0) and minExternalPrice or (myPrice or 0)
		local priceGap = (myPrice and myPrice > newPrice) and (myPrice - newPrice) or 0

		-- 1. Anti-1u LIFO / -1c griefing guard
		if isComm then
			local minExt = cfg.minCommExternalAhead or 2
			local microGapMax = math.max(cfg.minItemMicroGapCopper or 10, math.floor((myPrice or 0) * (cfg.minItemMicroGapPct or 0.005)))
			if externalAhead < minExt then
				-- Block 1u LIFO/micro-gap grief on any listing, or any 1u bait/troll ahead of a multi-unit stack or high-deposit lot
				if priceGap <= microGapMax or qty >= minExt or relistDep >= (cfg.griefDepositFloorC or 1000) then
					return "hold_micro_grief", relistDep
				end
			end
			local dailySold = 0
			if row.itemID and row.itemID > 0 and type(ns.GetDailySold) == "function" then
				local okD, ds = pcall(ns.GetDailySold, row.itemID)
				if okD and safeNum(ds) and ds > 0 then dailySold = ds end
			end
			local dustCap = math.max(minExt - 1, math.floor(dailySold * (cfg.commDailySoldShare or 0.05)))
			if dailySold > 0 and externalAhead <= dustCap
				and externalAhead < qty * (cfg.commStackShare or 0.15)
				and priceGap <= microGapMax then
				return "hold_micro_grief", relistDep
			end
		elseif foundOwn == true then
			local microCopper = cfg.minItemMicroGapCopper or 10
			local microPct = cfg.minItemMicroGapPct or 0.005
			if externalAhead <= 1 and priceGap > 0 and priceGap <= microCopper
				and ((myPrice or 0) >= 2000 or relistDep >= (cfg.griefDepositFloorC or 1000)) then
				return "hold_micro_grief", relistDep
			end
			if externalAhead <= 1 and relistDep >= (cfg.griefDepositFloorC or 1000)
				and (myPrice or 0) > 0 and priceGap <= math.floor(myPrice * microPct) then
				return "hold_micro_grief", relistDep
			end
		end

		-- 2. Below-cost hold floor & Deposit-ROI gate
		local cutRate = (type(ns.GetDynamicAHCut) == "function" and safeNum(ns.GetDynamicAHCut())) or 0.05
		if cutRate < 0 or cutRate >= 1 then cutRate = 0.05 end
		local netAtNew = (newPrice > 0) and math.floor(newPrice * (1.0 - cutRate) + 1e-9) or 0
		local unitCost = 0
		local isSharedRandomSuffix = false
		if (not isComm) and row.itemID and row.itemID > 0 then
			if resolveRowSuffixID(row.compareKey or row.itemKey, row.itemLink) ~= 0 then
				isSharedRandomSuffix = true
			else
				local ad = ns.ArmoryData
				if type(ad) == "table" then
					local df = nil
					if type(ad.GetSellPriceIfLoaded) == "function" then
						local okD, _, dVal = pcall(ad.GetSellPriceIfLoaded, row.itemID)
						if okD and safeNum(dVal) then df = safeNum(dVal) end
					end
					if df == nil and type(ad.GetItem) == "function"
						and (type(ad.IsLoaded) ~= "function" or ad.IsLoaded() == true) then
						local okI, rec = pcall(ad.GetItem, row.itemID)
						if okI and type(rec) == "table" then df = safeNum(rec.dynFlags) or 0 end
					end
					if df == nil and type(ad.GetItemSuffixPool) == "function" then
						local okP, pool = pcall(ad.GetItemSuffixPool, row.itemID)
						if okP and type(pool) == "table" and next(pool) ~= nil then df = 1 end
					end
					if (df or 0) > 0 then isSharedRandomSuffix = true end
				end
			end
		end
		if (not isSharedRandomSuffix) and row.itemID and row.itemID > 0 and type(ns.GetItemCostBasis) == "function" then
			local okC, rawU, kind = pcall(ns.GetItemCostBasis, row.itemID)
			if okC and safeNum(rawU) and rawU > 0 and kind ~= "loot" then
				unitCost = math.floor(rawU + 0.5)
			end
		end
		if unitCost > 0 and newPrice > 0 then
			local unitDep = (relistDep > 0) and math.ceil(relistDep / qty) or 0
			if netAtNew < (unitCost + unitDep) then
				return "hold_below_cost", relistDep
			end
			if relistDep > 0 then
				local remTotalProfit = (netAtNew - unitCost) * qty
				if remTotalProfit < (cfg.depositRoiMult or 2.0) * relistDep then
					return "hold_deposit_roi", relistDep
				end
			end
		elseif relistDep > 0 and newPrice > 0 then
			local netProceeds = math.floor(newPrice * qty * (1.0 - cutRate) + 1e-9)
			if netProceeds > 0 and relistDep >= math.floor(netProceeds * (cfg.depositProceedsFloorPct or 0.25))
				and externalAhead <= math.max(2, math.floor(qty * 0.25)) then
				return "hold_deposit_roi", relistDep
			end
		end

		return nil, relistDep
	end

	local function evaluateCommodityRungsForRow(row, rungs)
		local externalAhead = 0
		local altAhead = 0
		local totalAhead = 0
		local notFoundAhead = 0
		local foundOwn = false
		local hasLotIDs = (rungs._hasAuctionIDs == true)
		local myAid = row.auctionID
		local altName = nil
		local altKind = nil
		local minPrice = rungs[1] and rungs[1].price or nil
		local minExternalPrice = nil
		local minAltPrice = nil
		local myPrice = row.unitPrice or 0

		for i = 1, #rungs do
			local rg = rungs[i]
			if rg.auctionID ~= nil then
				hasLotIDs = true
			end
			if myAid ~= nil and rg.auctionID ~= nil and rg.auctionID == myAid then
				foundOwn = true
				break
			end
			if rg.price < myPrice then
				local q = rg.quantity or 0
				totalAhead = totalAhead + q
				notFoundAhead = notFoundAhead + q
				if rg.ownerKind == "self" then
					-- Own cheaper tier sits ahead in price priority
				elseif rg.ownerKind == "own_alt" then
					local nonSelf = rg.containsOwnerItem and math.max(0, q - (rg.numOwnerItems or 0)) or q
					altAhead = altAhead + nonSelf
					altName = altName or rg.altName
					altKind = altKind or "own_alt"
					minAltPrice = minAltPrice or rg.price
				elseif rg.ownerKind == "own_alt_est" then
					local nonSelf = rg.containsOwnerItem and math.max(0, q - (rg.numOwnerItems or 0)) or q
					altAhead = altAhead + nonSelf
					altName = altName or rg.altName
					if altKind ~= "own_alt" then altKind = "own_alt_est" end
					minAltPrice = minAltPrice or rg.price
				else
					local extQty = rg.containsOwnerItem and math.max(0, q - (rg.numOwnerItems or 0)) or q
					if extQty > 0 then
						externalAhead = externalAhead + extQty
						minExternalPrice = minExternalPrice or rg.price
					end
				end
			elseif rg.price == myPrice then
				local q = rg.quantity or 0
				local nonSelf = rg.containsOwnerItem and math.max(0, q - (rg.numOwnerItems or 0)) or q
				totalAhead = totalAhead + q
				if rg.ownerKind ~= "self" then
					notFoundAhead = notFoundAhead + nonSelf
				end
				if rg.ownerKind == "self" then
					-- Own tied-price lot: included in exact queue-order totalAhead when foundOwn==true, excluded when not foundOwn
				elseif rg.ownerKind == "own_alt" or rg.ownerKind == "own_alt_est" then
					if nonSelf > 0 then
						altAhead = altAhead + nonSelf
						altName = altName or rg.altName
						if rg.ownerKind == "own_alt" then
							altKind = "own_alt"
						elseif not altKind then
							altKind = "own_alt_est"
						end
						minAltPrice = minAltPrice or rg.price
					end
				else
					-- Partial tier: adds quantity - numOwnerItems to externalAhead
					if nonSelf > 0 then
						externalAhead = externalAhead + nonSelf
						minExternalPrice = minExternalPrice or rg.price
					end
				end
			else
				break
			end
		end

		local aheadCount = foundOwn and totalAhead or notFoundAhead
		row.liveScanned = true
		row.truncatedFallback = (hasLotIDs and not foundOwn) and true or false
		row.externalAhead = externalAhead
		row.holdReason = nil
		if externalAhead > 0 then
			local holdStatus, relDep = evaluateV8HoldStatus(row, true, externalAhead, minExternalPrice or minPrice, myPrice, foundOwn)
			row.relistDeposit = relDep
			if holdStatus then
				row.rawLiveStatus = holdStatus
				row.holdReason = holdStatus
			else
				row.rawLiveStatus = "undercut"
			end
			row.itemsAhead = aheadCount
			row.minPrice = minExternalPrice or minPrice
			row.altName = nil
		elseif altAhead > 0 then
			row.rawLiveStatus = altKind or "own_alt"
			row.itemsAhead = aheadCount
			row.minPrice = minAltPrice or minPrice
			row.altName = altName
		else
			row.rawLiveStatus = "safe"
			row.itemsAhead = 0
			row.minPrice = minPrice
			row.altName = nil
		end

		savePreservedVerdict(row, row.rawLiveStatus, row.minPrice, row.itemsAhead, row.altName, row.truncatedFallback)
	end

	local function doesItemVariantMatch(row, rung)
		local oSuf = resolveRowSuffixID(row.compareKey or row.itemKey, row.itemLink)
		local tSuf = resolveRowSuffixID(rung.itemKey, rung.itemLink)
		if (oSuf ~= 0 or tSuf ~= 0) and oSuf ~= tSuf then
			return false
		end
		local of = getOrderFlow()
		if of and type(of.DoesSellItemMatchFromKey) == "function" then
			local oKey = row.compareKey
			local tKey = rung.itemKey
			if oSuf ~= 0 and type(oKey) == "table" and (safeInt(oKey.itemSuffix) or 0) ~= oSuf then
				oKey = {
					itemID = oKey.itemID,
					itemLevel = oKey.itemLevel,
					itemSuffix = oSuf,
					battlePetSpeciesID = oKey.battlePetSpeciesID,
				}
			end
			if tSuf ~= 0 and type(tKey) == "table" and (safeInt(tKey.itemSuffix) or 0) ~= tSuf then
				tKey = {
					itemID = tKey.itemID,
					itemLevel = tKey.itemLevel,
					itemSuffix = tSuf,
					battlePetSpeciesID = tKey.battlePetSpeciesID,
				}
			end
			return of.DoesSellItemMatchFromKey(oKey, row.itemLink, tKey, rung.itemLink) == true
		end
		local rk = rung.itemKey
		local ok = row.compareKey
		if type(ok) ~= "table" or type(rk) ~= "table" then return true end
		local oLvl, tLvl = safeInt(ok.itemLevel) or 0, safeInt(rk.itemLevel) or 0
		if oLvl > 0 and tLvl > 0 and oLvl ~= tLvl then return false end
		return true
	end
	AHCancelEngine.DoesItemVariantMatch = doesItemVariantMatch

	local function evaluateItemRungsForRow(row, rungs)
		local externalAhead = 0
		local altAhead = 0
		local totalAhead = 0
		local altName = nil
		local altKind = nil
		local minPrice = nil
		local minExternalPrice = nil
		local minAltPrice = nil
		local foundOwn = false
		local matchedCount = 0
		local myBuyout = row.buyoutAmount or 0

		for i = 1, #rungs do
			local rg = rungs[i]
			if doesItemVariantMatch(row, rg) then
				local p = rg.price
				if p and p > 0 then
					matchedCount = matchedCount + 1
					if minPrice == nil or p < minPrice then
						minPrice = p
					end
					if rg.auctionID ~= nil and rg.auctionID == row.auctionID then
						foundOwn = true
						break
					end
					if p <= myBuyout then
						totalAhead = totalAhead + (rg.quantity or 1)
						if rg.ownerKind == "self" then
							-- Own cheaper listing on same char
						elseif rg.ownerKind == "own_alt" then
							altAhead = altAhead + (rg.quantity or 1)
							altName = altName or rg.altName
							altKind = altKind or "own_alt"
							if minAltPrice == nil or p < minAltPrice then minAltPrice = p end
						elseif rg.ownerKind == "own_alt_est" then
							altAhead = altAhead + (rg.quantity or 1)
							altName = altName or rg.altName
							if altKind ~= "own_alt" then altKind = "own_alt_est" end
							if minAltPrice == nil or p < minAltPrice then minAltPrice = p end
						else
							externalAhead = externalAhead + (rg.quantity or 1)
							if minExternalPrice == nil or p < minExternalPrice then minExternalPrice = p end
						end
					end
				end
			end
		end

		row.liveScanned = true
		row.truncatedFallback = false
		row.externalAhead = externalAhead
		row.holdReason = nil

		if not foundOwn then
			-- Base-key truncation fallback when own auctionID is absent on page 1
			if minExternalPrice and myBuyout > 0 and minExternalPrice <= myBuyout then
				local effExt = math.max(1, externalAhead)
				local holdStatus, relDep = evaluateV8HoldStatus(row, false, effExt, minExternalPrice, myBuyout, false)
				row.relistDeposit = relDep
				if holdStatus then
					row.rawLiveStatus = holdStatus
					row.holdReason = holdStatus
				else
					row.rawLiveStatus = "undercut"
				end
				row.itemsAhead = effExt
				row.minPrice = minExternalPrice
				row.altName = nil
				row.truncatedFallback = true
			elseif minAltPrice and myBuyout > 0 and minAltPrice <= myBuyout then
				row.rawLiveStatus = altKind or "own_alt"
				row.itemsAhead = math.max(1, altAhead)
				row.minPrice = minAltPrice
				row.altName = altName
				row.truncatedFallback = true
			elseif matchedCount == 0 and (rungs._truncated == true or (rungs._skippedNonMatching or 0) >= MAX_MARKET_RUNGS) then
				row.rawLiveStatus = "ambiguous"
				row.itemsAhead = 0
				row.minPrice = nil
				row.altName = nil
				row.truncatedFallback = true
			else
				row.rawLiveStatus = "safe"
				row.itemsAhead = 0
				row.minPrice = minPrice
				row.altName = nil
			end
		elseif externalAhead > 0 then
			local holdStatus, relDep = evaluateV8HoldStatus(row, false, externalAhead, minExternalPrice or minPrice, myBuyout, true)
			row.relistDeposit = relDep
			if holdStatus then
				row.rawLiveStatus = holdStatus
				row.holdReason = holdStatus
			else
				row.rawLiveStatus = "undercut"
			end
			row.itemsAhead = totalAhead
			row.minPrice = minExternalPrice or minPrice
			row.altName = nil
		elseif altAhead > 0 then
			row.rawLiveStatus = altKind or "own_alt"
			row.itemsAhead = totalAhead
			row.minPrice = minAltPrice or minPrice
			row.altName = altName
		else
			row.rawLiveStatus = "safe"
			row.itemsAhead = 0
			row.minPrice = minPrice
			row.altName = nil
		end

		savePreservedVerdict(row, row.rawLiveStatus, row.minPrice, row.itemsAhead, row.altName, row.truncatedFallback)
	end

	local function markQueryRowsTerminal(querySig, rawStatus)
		local group = S.rowsByQueryKey[querySig]
		if not group then return end
		for i = 1, #group do
			local r = group[i]
			if not r.isSold and not r.hasBid then
				r.liveScanned = true
				r.rawLiveStatus = rawStatus
				r.itemsAhead = 0
				savePreservedVerdict(r, rawStatus, r.minPrice, 0, nil, false)
			end
		end
	end

	finishScan = function(statusKey, noticeText, noticeKind)
		clearActiveQueryTimer()
		S.activeQuery = nil
		S.scanning = false
		S.paused = (statusKey == "paused")
		S.waitingThrottleReady = false
		S.scanStatus = statusKey or "complete"
		if statusKey == "complete" then
			S.scanDone = S.scanTotal
			S.scanProgress = 1
		end
		releaseChannel()
		flushUndercutMarketCache()
		rebuildDerivedViews()
		if noticeText then
			setNotice(noticeText, noticeKind or "info")
		elseif statusKey == "complete" then
			local ucCount = #S.undercutQueue
			if ucCount > 0 then
				setNotice(string.format("Scan complete: %d undercut auction(s) ready to cancel.", ucCount), "warning")
			else
				setNotice("Scan complete: all active auctions are top or covered by own alts.", "positive")
			end
		end
		syncEventRegistration()
		markDirty(statusKey == "complete")
	end

	local function advanceAfterActiveQuery(changedQuerySig)
		clearActiveQueryTimer()
		local sig = changedQuerySig or (S.activeQuery and S.activeQuery.querySig)
		S.activeQuery = nil
		S.scanDone = math.min(S.scanTotal, (S.scanDone or 0) + 1)
		updateProgress()
		local group = sig and S.rowsByQueryKey[sig] or nil
		if group then
			for i = 1, #group do
				updateRowIncremental(group[i])
			end
			if group[1] and group[1].itemID then
				updateSingleItemGroup(group[1].itemID)
			end
			syncSelectionAfterUpdate()
		else
			rebuildDerivedViews()
		end
		markDirty()
		if S.scanning then
			dispatchNextQuery()
		end
	end

	local function armQueryWatchdog(q)
		clearActiveQueryTimer()
		local gen = q.generation
		local function onWatchdog()
			if not S.scanning or S.activeQuery ~= q or S.scanGeneration ~= gen then
				return
			end
			markQueryRowsTerminal(q.querySig, "timeout")
			setNotice("Search timed out for " .. tostring(q.itemID) .. " - continuing scan.", "warning")
			advanceAfterActiveQuery()
		end
		if _G.C_Timer and type(_G.C_Timer.NewTimer) == "function" then
			q.watchdogTimer = _G.C_Timer.NewTimer(QUERY_WATCHDOG_SEC, onWatchdog)
		end
	end

	local function sendActiveQuery(q)
		local ah = _G.C_AuctionHouse
		if not ah then
			finishScan("idle", "Auction House API unavailable.", "danger")
			return false
		end
		if not isThrottledReady() then
			S.waitingThrottleReady = true
			armQueryWatchdog(q)
			syncEventRegistration()
			return false
		end
		S.waitingThrottleReady = false
		q.sentAt = nowMono()
		armQueryWatchdog(q)

		local sorts = getSortSpec(q.isCommodity)
		local ok = false
		if q.isEquipment and not q.isCommodity then
			if type(ah.SendSellSearchQuery) == "function" then
				ok = pcall(ah.SendSellSearchQuery, q.queryKey, sorts, true)
			end
			if not ok and type(ah.SendSearchQuery) == "function" then
				ok = pcall(ah.SendSearchQuery, q.queryKey, sorts, true)
			end
		else
			if type(ah.SendSearchQuery) == "function" then
				ok = pcall(ah.SendSearchQuery, q.queryKey, sorts, true)
			end
			if not ok and type(ah.SendSellSearchQuery) == "function" then
				ok = pcall(ah.SendSellSearchQuery, q.queryKey, sorts, true)
			end
		end

		if not ok then
			markQueryRowsTerminal(q.querySig, "error")
			advanceAfterActiveQuery()
			return false
		end
		return true
	end

	dispatchNextQuery = function()
		if not S.scanning then return false end
		if S.activeQuery ~= nil then
			return sendActiveQuery(S.activeQuery)
		end
		if S.scanQueueHead > S.scanQueueTail then
			S.scanQueue = {}
			S.scanQueueHead = 1
			S.scanQueueTail = 0
			finishScan("complete")
			return false
		end
		local nextItem = S.scanQueue[S.scanQueueHead]
		S.scanQueue[S.scanQueueHead] = nil
		S.scanQueueHead = S.scanQueueHead + 1
		if S.scanQueueHead > S.scanQueueTail then
			S.scanQueue = {}
			S.scanQueueHead = 1
			S.scanQueueTail = 0
		end
		S.scanQueuedSet[nextItem.querySig] = nil
		nextItem.generation = S.scanGeneration
		nextItem.zeroRetried = false
		nextItem.throttleRetries = 0
		S.activeQuery = nextItem
		return sendActiveQuery(nextItem)
	end

	local function handleSearchPayload(isCommodity, arg1)
		if not S.scanning or S.activeQuery == nil then return false end
		local q = S.activeQuery
		if q.generation ~= S.scanGeneration then return false end
		if (q.isCommodity == true) ~= (isCommodity == true) then return false end

		if isCommodity then
			local evItemID = safeInt(arg1)
			if evItemID == nil or evItemID ~= q.itemID then
				return false
			end
		else
			if type(arg1) ~= "table" or isSecretTbl(arg1) then return false end
			local evItemID = safeInt(arg1.itemID)
			if evItemID == nil or evItemID ~= q.itemID then return false end
			local qk = q.queryKey
			if (safeInt(arg1.itemLevel) or 0) ~= (safeInt(qk.itemLevel) or 0) then return false end
			if (safeInt(arg1.itemSuffix) or 0) ~= (safeInt(qk.itemSuffix) or 0) then return false end
			if (safeInt(arg1.battlePetSpeciesID) or 0) ~= (safeInt(qk.battlePetSpeciesID) or 0) then return false end
		end

		local ah = _G.C_AuctionHouse
		if not ah then return false end

		local resultCount = 0
		if isCommodity then
			if type(ah.GetNumCommoditySearchResults) == "function" then
				local okC, n = pcall(ah.GetNumCommoditySearchResults, q.itemID)
				resultCount = (okC and safeInt(n)) or 0
			end
		else
			if type(ah.GetNumItemSearchResults) == "function" then
				local okC, n = pcall(ah.GetNumItemSearchResults, q.queryKey)
				resultCount = (okC and safeInt(n)) or 0
			end
		end

		-- Fix Auctionator UndercutScan.lua:248 deadlock on resultCount == 0
		if resultCount <= 0 then
			local hasRes = false
			if type(ah.HasSearchResults) == "function" then
				local okH, hr = pcall(ah.HasSearchResults, q.queryKey)
				hasRes = (okH and readable(hr) and hr == true)
			end
			if isCommodity and hasRes and type(ah.HasFullCommoditySearchResults) == "function" then
				local okF, isFull = pcall(ah.HasFullCommoditySearchResults, q.itemID)
				if okF and readable(isFull) and isFull == false then
					hasRes = false
				end
			end
			if (not hasRes) and (not q.zeroRetried) then
				q.zeroRetried = true
				sendActiveQuery(q)
				return true
			end
			S.marketByQuerySig[q.querySig] = {}
			markQueryRowsTerminal(q.querySig, "no_results")
			advanceAfterActiveQuery()
			return true
		end

		local group = S.rowsByQueryKey[q.querySig] or EMPTY_TBL
		local rungs = {}
		local wallNow = nowWall()
		local isOwnAltFn = ns.AHChrome and ns.AHChrome.IsOwnAltOwner
		local findEstAltFn = ns.AHChrome and ns.AHChrome.FindEstimatedAltLot
		if isCommodity then
			local maxOwnPrice = 0
			for i = 1, #group do
				local r = group[i]
				if not r.isSold and not r.hasBid then
					local p = r.unitPrice or 0
					if p > maxOwnPrice then maxOwnPrice = p end
				end
			end
			for idx = 1, resultCount do
				if #rungs >= MAX_SCAN_RUNGS then break end
				local okR, r = pcall(ah.GetCommoditySearchResultInfo, q.itemID, idx)
				if okR and type(r) == "table" and not isSecretTbl(r) then
					local uPrice = safeNum(r.unitPrice)
					local qty = math.max(0, safeInt(r.quantity) or 0)
					if uPrice and uPrice > 0 and qty > 0 then
						if maxOwnPrice > 0 and uPrice > maxOwnPrice and #rungs >= MAX_MARKET_RUNGS then
							break
						end
						local aid = safeInt(r.auctionID)
						local owners = (type(r.owners) == "table" and not isSecretTbl(r.owners)) and r.owners or EMPTY_TBL
						local totalOwners = safeInt(r.totalNumberOfOwners) or #owners
						local containsOwn = (readable(r.containsOwnerItem) and r.containsOwnerItem == true)
						if (not containsOwn) and #owners == 1 and isPlayerOwnerName(owners[1], S.ownAltSet) then
							containsOwn = true
						end
						local numOwn = (r.numOwnerItems ~= nil and safeInt(r.numOwnerItems))
							or (containsOwn and qty or 0)
						if aid and aid > 0 and containsOwn and numOwn == 0 then
							numOwn = qty
						end
						local ownerKind, altName = classifyTierOwnership(q.itemID, uPrice, qty, containsOwn, numOwn, owners, totalOwners, wallNow, isOwnAltFn, findEstAltFn)
						local rung = {
							price = uPrice,
							quantity = qty,
							owners = owners,
							totalNumberOfOwners = totalOwners,
							ownerKind = ownerKind,
						}
						if aid and aid > 0 then
							rung.auctionID = aid
							rungs._hasAuctionIDs = true
						end
						if containsOwn then rung.containsOwnerItem = true end
						if numOwn > 0 then rung.numOwnerItems = numOwn end
						if altName ~= nil then rung.altName = altName end
						rungs[#rungs + 1] = rung
					end
				end
			end
			S.marketByQuerySig[q.querySig] = rungs
			for i = 1, #group do
				local row = group[i]
				if not row.isSold and not row.hasBid then
					evaluateCommodityRungsForRow(row, rungs)
				end
			end
		else
			local maxOwnBuyout = 0
			for i = 1, #group do
				local r = group[i]
				if not r.isSold and not r.hasBid then
					local p = r.buyoutAmount or 0
					if p > maxOwnBuyout then maxOwnBuyout = p end
				end
			end
			local scanLimit = math.min(resultCount, MAX_SCAN_RUNGS)
			local hitScanCap = (resultCount > MAX_SCAN_RUNGS)
			if not hitScanCap and type(ah.HasFullItemSearchResults) == "function" then
				local okF, isFull = pcall(ah.HasFullItemSearchResults, q.queryKey)
				if okF and readable(isFull) and isFull == false then
					hitScanCap = true
				end
			end
			local skippedNonMatching = 0
			local probe = { itemKey = nil, itemLink = nil }
			for idx = 1, scanLimit do
				if #rungs >= MAX_SCAN_RUNGS then
					hitScanCap = true
					break
				end
				local okR, r = pcall(ah.GetItemSearchResultInfo, q.queryKey, idx)
				if okR and type(r) == "table" and not isSecretTbl(r) then
					local bPrice = safeNum(r.buyoutAmount)
					if bPrice and bPrice > 0 then
						if maxOwnBuyout > 0 and bPrice > maxOwnBuyout and #rungs >= MAX_MARKET_RUNGS then
							break
						end
						local rk = (type(r.itemKey) == "table" and not isSecretTbl(r.itemKey)) and r.itemKey or q.queryKey
						local rLink = (readable(r.itemLink) and type(r.itemLink) == "string") and r.itemLink or nil
						local rLinkSuf = resolveSuffixFromLink(rLink)
						if rLinkSuf ~= 0 and (safeInt(rk.itemSuffix) or 0) ~= rLinkSuf then
							rk = {
								itemID = safeInt(rk.itemID) or q.itemID,
								itemLevel = safeInt(rk.itemLevel) or 0,
								itemSuffix = rLinkSuf,
								battlePetSpeciesID = safeInt(rk.battlePetSpeciesID) or 0,
							}
						end
						local matched = (#group == 0)
						if not matched then
							probe.itemKey = rk
							probe.itemLink = rLink
							for gi = 1, #group do
								if doesItemVariantMatch(group[gi], probe) then
									matched = true
									break
								end
							end
						end
						if matched then
							local bidPrice = safeNum(r.bidAmount)
							local qty = math.max(1, safeInt(r.quantity) or 1)
							local aid = safeInt(r.auctionID)
							local containsOwn = (readable(r.containsOwnerItem) and r.containsOwnerItem == true)
							local owners = (type(r.owners) == "table" and not isSecretTbl(r.owners)) and r.owners or EMPTY_TBL
							local totalOwners = safeInt(r.totalNumberOfOwners) or #owners
							if (not containsOwn) and #owners == 1 and isPlayerOwnerName(owners[1], S.ownAltSet) then
								containsOwn = true
							end
							local numOwn = containsOwn and qty or 0
							local ownerKind, altName = classifyTierOwnership(q.itemID, bPrice, qty, containsOwn, numOwn, owners, totalOwners, wallNow, isOwnAltFn, findEstAltFn)
							rungs[#rungs + 1] = {
								auctionID = aid,
								itemKey = rk,
								itemLink = rLink,
								itemLevel = safeInt(rk and rk.itemLevel) or 0,
								price = bPrice,
								bidPrice = bidPrice,
								quantity = qty,
								containsOwnerItem = containsOwn,
								numOwnerItems = numOwn,
								owners = owners,
								totalNumberOfOwners = totalOwners,
								ownerKind = ownerKind,
								altName = altName,
								isCommodity = false,
							}
						else
							skippedNonMatching = skippedNonMatching + 1
						end
					end
				end
			end
			if hitScanCap then
				rungs._truncated = true
			end
			if skippedNonMatching > 0 then
				rungs._skippedNonMatching = skippedNonMatching
			end
			S.marketByQuerySig[q.querySig] = rungs
			for i = 1, #group do
				local row = group[i]
				if not row.isSold and not row.hasBid then
					evaluateItemRungsForRow(row, rungs)
				end
			end
		end

		advanceAfterActiveQuery(q.querySig)
		return true
	end

	local function rollbackPendingCancel(auctionID, reasonText, restoreStaleIfEmpty)
		local rec = S.pendingCancel[auctionID]
		if not rec then return false end
		cancelTimerObj(rec.timer)
		S.pendingCancel[auctionID] = nil
		S.externalCancelIntent[auctionID] = nil
		if restoreStaleIfEmpty and next(S.pendingCancel) == nil and not rec.prevOwnedStale then
			S.ownedStale = false
			cancelPostCancelRefreshTimer()
		end
		local row = S.rowsByAuctionID[auctionID] or rec.row
		if row then
			row.pendingCancel = false
		end
		if reasonText then
			setNotice(reasonText, "danger")
		end
		rebuildDerivedViews()
		syncEventRegistration()
		markDirty()
		return true
	end

	local function removeRowFromArray(arr, targetRow)
		if not arr then return end
		for i = #arr, 1, -1 do
			if arr[i] == targetRow then
				table.remove(arr, i)
			end
		end
	end

	recalculateSiblingsAfterCancel = function(canceledRow)
		local rungs = S.marketByQuerySig[canceledRow.queryKeySig]
		if type(rungs) == "table" and #rungs > 0 then
			if canceledRow.isCommodity then
				local removedExact = false
				if canceledRow.auctionID ~= nil then
					for i = #rungs, 1, -1 do
						local rg = rungs[i]
						if rg.auctionID ~= nil and rg.auctionID == canceledRow.auctionID then
							table.remove(rungs, i)
							rungs._ver = (rungs._ver or 0) + 1
							removedExact = true
							break
						end
					end
				end
				if not removedExact then
					for i = #rungs, 1, -1 do
						local rg = rungs[i]
						if rg.price == canceledRow.unitPrice and rg.containsOwnerItem then
							local dec = math.min(rg.numOwnerItems or 0, canceledRow.quantity or 1)
							rg.numOwnerItems = math.max(0, (rg.numOwnerItems or 0) - dec)
							rg.quantity = math.max(0, (rg.quantity or 0) - dec)
							rg.containsOwnerItem = (rg.numOwnerItems > 0)
							if rg.quantity <= 0 then
								table.remove(rungs, i)
							else
								rg.ownerKind, rg.altName = classifyTierOwnership(
									canceledRow.itemID, rg.price, rg.quantity,
									rg.containsOwnerItem, rg.numOwnerItems, rg.owners, rg.totalNumberOfOwners)
							end
							rungs._ver = (rungs._ver or 0) + 1
							break
						end
					end
				end
			else
				for i = #rungs, 1, -1 do
					if rungs[i].auctionID == canceledRow.auctionID then
						table.remove(rungs, i)
						rungs._ver = (rungs._ver or 0) + 1
						break
					end
				end
			end
		end

		local siblings = S.rowsByItemKey[canceledRow.itemKeyString]
		if type(siblings) == "table" and #siblings > 0 and type(rungs) == "table" then
			for i = 1, #siblings do
				local sib = siblings[i]
				if sib.liveScanned and not sib.isSold and not sib.hasBid then
					if sib.isCommodity then
						evaluateCommodityRungsForRow(sib, rungs)
					else
						evaluateItemRungsForRow(sib, rungs)
					end
				end
			end
		end
		return siblings
	end

	recordCanceledSessionRow = function(row, aid)
		if not (row and aid and aid > 0) or S.canceledByAuctionID[aid] then return end
		S.canceledSeq = (S.canceledSeq or 0) + 1
		local rec = {
			auctionID = aid,
			itemID = row.itemID,
			itemKey = row.itemKey,
			queryKey = row.queryKey,
			compareKey = row.compareKey,
			queryKeySig = row.queryKeySig,
			itemKeyString = row.itemKeyString,
			itemLink = row.itemLink,
			name = row.name,
			searchNameLower = row.searchNameLower or "",
			searchBuyerLower = "",
			quality = row.quality or 1,
			icon = row.icon,
			classID = row.classID,
			isCommodity = row.isCommodity == true,
			isEquipment = row.isEquipment == true,
			quantity = row.quantity or 1,
			unitPrice = row.unitPrice or 0,
			totalValue = row.totalValue or 0,
			goldAtRisk = 0,
			hasBid = false,
			isSold = false,
			isCanceled = true,
			rowKind = "canceled",
			pendingCancel = false,
			status = "canceled",
			statusLabel = "Canceled",
			canceledAt = nowWall(),
			canceledSeq = S.canceledSeq,
			_sortRank = 9,
		}
		S.canceledByAuctionID[aid] = rec
		S.canceledRows[#S.canceledRows + 1] = rec
		local ciid = rec.itemID
		if ciid then
			local cb = S.canceledByItemID[ciid]
			if not cb then
				cb = {}
				S.canceledByItemID[ciid] = cb
			end
			cb[#cb + 1] = rec
		end
		local evicted = nil
		while #S.canceledRows > MAX_CANCELED_SESSION do
			local oldest = table.remove(S.canceledRows, 1)
			if oldest then
				if oldest.auctionID then
					S.canceledByAuctionID[oldest.auctionID] = nil
				end
				local ob = oldest.itemID and S.canceledByItemID[oldest.itemID] or nil
				if ob then
					removeFirstRef(ob, oldest)
					if #ob == 0 then S.canceledByItemID[oldest.itemID] = nil end
				end
				evicted = oldest
			end
		end
		S.counts.canceled = #S.canceledRows
		return rec, evicted
	end

	local function handleAuctionCanceled(auctionID)
		local aid = safeInt(auctionID)
		if not aid or aid <= 0 then return false end
		noteHostCancelActivity()

		local now = nowMono()
		local pend = S.pendingCancel[aid]
		local ownedRow = S.rowsByAuctionID[aid]
		if ownedRow == nil and pend == nil and (S.canceledByAuctionID[aid] ~= nil or S.recentlyCanceledIDs[aid] ~= nil) then
			S.recentlyCanceledIDs[aid] = now
			S.externalCancelIntent[aid] = nil
			return true
		end

		if ownedRow and ownedRow.isSold then
			if pend then
				cancelTimerObj(pend.timer)
				S.pendingCancel[aid] = nil
				ownedRow.pendingCancel = false
			end
			S.externalCancelIntent[aid] = nil
			S.recentlyCanceledIDs[aid] = nil
			if S.cancelConfirm and S.cancelConfirm.auctionID == aid then
				clearCancelConfirm()
			end
			setNotice(tostring(ownedRow.name or "Auction") .. " sold before cancel completed.", "positive")
			rebuildDerivedViews()
			syncEventRegistration()
			markDirty(true)
			return true
		end

		local extTs = S.externalCancelIntent[aid]
		local hasExternalIntent = (extTs ~= nil) and ((now - (tonumber(extTs) or 0)) <= EXTERNAL_CANCEL_INTENT_TTL_SEC)
		if extTs ~= nil then
			S.externalCancelIntent[aid] = nil
		end
		if pend == nil and not hasExternalIntent then
			-- Unsolicited AUCTION_CANCELED (e.g., buyer purchase or expiry on Forever 1.60.1):
			-- Never misclassify as Canceled; refresh authoritative owned state from server,
			-- but defer while actively canceling so rapid cancel bursts are not interrupted.
			if S.cancelConfirm and S.cancelConfirm.auctionID == aid then
				clearCancelConfirm()
			end
			S.ownedStale = true
			local midCancelBurst = (next(S.pendingCancel) ~= nil)
				or ((now - (S.lastCancelAttemptAt or 0)) < POST_CANCEL_REFRESH_SEC)
			if S.scanning or midCancelBurst then
				schedulePostCancelRefresh(POST_CANCEL_REFRESH_SEC)
			else
				local _, reason = AHCancelEngine.RefreshOwned(true)
				if reason == "scanning" or reason == "cooldown" then
					schedulePostCancelRefresh(0.25)
				end
			end
			markDirty()
			return true
		end

		S.recentlyCanceledIDs[aid] = now
		if pend then
			cancelTimerObj(pend.timer)
			S.pendingCancel[aid] = nil
		end
		if next(S.pendingCancel) == nil then
			cancelPostCancelRefreshTimer()
			if S.pendingOwnedRefresh and S.pendingPreserveScan and not S.startScanAfterOwned then
				S.pendingOwnedRefresh = false
				S.pendingPreserveScan = false
			end
		elseif S.postCancelRefreshTimer ~= nil then
			schedulePostCancelRefresh(POST_CANCEL_REFRESH_SEC)
		end
		if S.cancelConfirm and S.cancelConfirm.auctionID == aid then
			clearCancelConfirm()
		end

		local inOwned = (ownedRow ~= nil)
		local row = ownedRow or (pend and pend.row) or nil
		if row then
			local alreadyRecorded = (S.canceledByAuctionID[aid] ~= nil)
			if not alreadyRecorded then
				S.totals.canceledCountSession = (S.totals.canceledCountSession or 0) + 1
				S.totals.canceledGoldSession = (S.totals.canceledGoldSession or 0) + (row.totalValue or 0)
			end
			S.rowsByAuctionID[aid] = nil
			S.preservedVerdicts[aid] = nil
			if inOwned then
				removeRowFromArray(S.ownedRows, row)
				local byIdList = S.rowsByItemID[row.itemID]
				removeRowFromArray(byIdList, row)
				if byIdList and #byIdList == 0 then S.rowsByItemID[row.itemID] = nil end
				removeRowFromArray(S.rowsByItemKey[row.itemKeyString], row)
				removeRowFromArray(S.rowsByQueryKey[row.queryKeySig], row)
				removeRowIncremental(row)
			end
			local cancRec, evictedRec = nil, nil
			if not alreadyRecorded then
				cancRec, evictedRec = recordCanceledSessionRow(row, aid)
				local siblings = recalculateSiblingsAfterCancel(row)
				if type(siblings) == "table" then
					for i = 1, #siblings do
						updateRowIncremental(siblings[i])
					end
				end
			end
			if S.viewsDirty then
				rebuildDerivedViews()
			else
				if S.filteredDirty then
					rebuildFilteredOnly()
				else
					if evictedRec and evictedRec._inFiltered then
						removeFirstRef(S.filteredRows, evictedRec)
						evictedRec._inFiltered = false
					end
					if cancRec then
						local needleLower, exactLower = ensureParsedSearch()
						if matchesItemGroup(cancRec) and matchesFilter(cancRec, S.filter) and matchesSearch(cancRec, needleLower, exactLower) then
							binaryInsertSorted(S.filteredRows, cancRec, sortRowsForDisplay)
							cancRec._inFiltered = true
						else
							cancRec._inFiltered = false
						end
					end
				end
				updateSingleItemGroup(row.itemID)
				if evictedRec and evictedRec.itemID and evictedRec.itemID ~= row.itemID then
					updateSingleItemGroup(evictedRec.itemID)
				end
			end
			advanceSelectionAfterCancel(aid)
			local leftUc = #S.undercutQueue
			setNotice(string.format("Canceled %s x%d (%s) | %d undercut left",
				tostring(row.name or "auction"),
				row.quantity or 1,
				formatNoticePrice(row.unitPrice),
				leftUc), "positive")
		else
			rebuildDerivedViews()
			advanceSelectionAfterCancel(aid)
		end

		syncEventRegistration()
		markDirty(true)
		return true
	end

	-----------------------------------------------------------------------------------------------
	-- Public API
	-----------------------------------------------------------------------------------------------

	function AHCancelEngine.HasPendingCancels()
		return next(S.pendingCancel) ~= nil
	end

	function AHCancelEngine.RegisterListener(fn)
		if type(fn) ~= "function" then return false end
		for i = 1, #S.listeners do
			if S.listeners[i] == fn then return false end
		end
		S.listeners[#S.listeners + 1] = fn
		return true
	end

	function AHCancelEngine.UnregisterListener(fn)
		for i = #S.listeners, 1, -1 do
			if S.listeners[i] == fn then
				table.remove(S.listeners, i)
				return true
			end
		end
		return false
	end

	function AHCancelEngine.GetState()
		return S
	end

	function AHCancelEngine.GetV8Config()
		return S.v8Cfg
	end

	function AHCancelEngine.SetV8Config(key, value)
		if type(key) ~= "string" or S.v8Cfg[key] == nil then return false end
		S.v8Cfg[key] = value
		return true
	end

	function AHCancelEngine.GetVariantUndercutMap(econKey)
		if (not S.ownedLoaded) or type(S.ownedRows) ~= "table" or #S.ownedRows == 0 then
			return {}
		end
		local activeEcon = resolveActiveEconomy()
		local ownedEcon = S.ownedEconKey or activeEcon
		if readable(econKey) and type(econKey) == "string" and econKey ~= "" then
			if ownedEcon and econKey ~= ownedEcon then
				return {}
			end
		elseif S.ownedEconKey and activeEcon and S.ownedEconKey ~= activeEcon then
			return {}
		end

		local out = {}
		local rows = S.ownedRows
		for i = 1, #rows do
			local row = rows[i]
			if row and (not row.isSold) and (not row.isCanceled) and (not row.hasBid) and (not row.pendingCancel)
				and row.liveScanned == true and row.status == "undercut" then
				local resolvedSuf = row.isCommodity and 0 or resolveRowSuffixID(row.itemKey, row.itemLink, row.compareKey)
				local pKey, canonSuffix = makeVariantPersonalKey(row.itemID, resolvedSuf, row.name)
				if pKey then
					local myBuyout = safeNum(row.buyoutAmount) or safeNum(row.unitPrice) or 0
					local marketMin = safeNum(row.minPrice) or 0
					local undercutBy = (marketMin > 0 and myBuyout >= marketMin) and (myBuyout - marketMin) or 0
					local prev = out[pKey]
					if not prev then
						out[pKey] = {
							itemID = row.itemID,
							suffixID = resolvedSuf,
							canonicalSuffixName = canonSuffix,
							name = row.name,
							itemLink = row.itemLink,
							auctionID = row.auctionID,
							myBuyout = myBuyout,
							marketMin = marketMin,
							undercutBy = undercutBy,
							econKey = ownedEcon,
							count = 1,
						}
					else
						prev.count = (prev.count or 1) + 1
						if marketMin > 0 and ((prev.marketMin or 0) <= 0 or marketMin < prev.marketMin) then
							prev.marketMin = marketMin
						end
						if undercutBy > (prev.undercutBy or 0)
							or (undercutBy == (prev.undercutBy or 0) and myBuyout > (prev.myBuyout or 0)) then
							prev.auctionID = row.auctionID
							prev.myBuyout = myBuyout
							prev.undercutBy = undercutBy
							if row.itemLink then prev.itemLink = row.itemLink end
							if row.name then prev.name = row.name end
						elseif (prev.marketMin or 0) > 0 and (prev.myBuyout or 0) >= prev.marketMin then
							prev.undercutBy = prev.myBuyout - prev.marketMin
						end
					end
				end
			end
		end
		return out
	end

	function AHCancelEngine.MarkOwnedStale()
		S.ownedStale = true
	end

	function AHCancelEngine.RefreshOwned(preserveScan)
		installExternalCancelHook()
		local ah = _G.C_AuctionHouse
		local keepScan = (preserveScan == true)
		if keepScan and S.scanning then
			return true, "scanning"
		end
		cancelPostCancelRefreshTimer()
		if keepScan then
			if S.pendingOwnedRefresh then return true, "already_pending" end
			local elapsed = nowMono() - (S.lastOwnedQueryAt or 0)
			if S.ownedLoaded and (not S.ownedStale) and (next(S.pendingCancel) == nil) and elapsed < AUTO_REFRESH_COOLDOWN_SEC then
				return true, "cooldown"
			end
		else
			-- Explicit hard refresh resets scan queue & cached verdicts cleanly
			S.scanGeneration = (S.scanGeneration or 0) + 1
			clearActiveQueryTimer()
			S.activeQuery = nil
			S.scanning = false
			S.paused = false
			S.scanStatus = "idle"
			S.scanQueue = {}
			S.scanQueueHead = 1
			S.scanQueueTail = 0
			S.scanQueuedSet = {}
			S.scanTotal = 0
			S.scanDone = 0
			S.scanProgress = 0
			S.preservedVerdicts = {}
			S.marketByQuerySig = {}
			clearCancelConfirm()
			releaseChannel()
		end

		if not (ah and type(ah.QueryOwnedAuctions) == "function") then
			return false, "no_api"
		end

		if not isThrottledReady() then
			S.pendingOwnedRefresh = true
			S.pendingPreserveScan = keepScan
			setNotice("Waiting for AH throttle to refresh owned auctions...", "warning")
			syncEventRegistration()
			markDirty()
			return true, "queued_throttle"
		end

		local wasStale = S.ownedStale
		local prevLastQueryAt = S.lastOwnedQueryAt
		S.pendingOwnedRefresh = false
		S.pendingPreserveScan = false
		S.lastOwnedQueryAt = nowMono()
		S.ownedStale = false
		setNotice("Refreshing owned auctions...", "info")
		syncEventRegistration()
		local sorts = getSortSpec(false)
		local ok = pcall(ah.QueryOwnedAuctions, sorts)
		if not ok then
			S.ownedStale = wasStale
			S.lastOwnedQueryAt = prevLastQueryAt
			syncEventRegistration()
			setNotice("Failed to query owned auctions.", "danger")
			markDirty()
			return false, "query_failed"
		end
		markDirty()
		return true, nil
	end

	function AHCancelEngine.StartScan(skipOwnedRefresh)
		if S.scanning then return true, nil end

		if (not S.ownedLoaded) or ((not skipOwnedRefresh) and (S.ownedStale or (next(S.pendingCancel) ~= nil))) then
			S.startScanAfterOwned = true
			local okR, errR = AHCancelEngine.RefreshOwned(true)
			if not okR then
				S.startScanAfterOwned = false
			end
			return okR, errR
		end

		local okCh, errCh = acquireChannel()
		if not okCh then
			setNotice("Auction House channel busy (" .. tostring(errCh or "busy") .. ").", "warning")
			markDirty()
			return false, errCh or "channel_busy"
		end

		S.scanGeneration = (S.scanGeneration or 0) + 1
		if S.paused and S.scanQueueHead <= S.scanQueueTail and S.pausedOwnedGen == S.ownedRefreshGen then
			S.paused = false
		elseif S.paused and S.pausedOwnedGen ~= S.ownedRefreshGen then
			S.paused = false
			buildPriorityQueue(true)
		else
			S.paused = false
			buildPriorityQueue(false)
		end

		if S.scanQueueHead > S.scanQueueTail then
			S.scanning = false
			finishScan("complete")
			return true, "empty"
		end

		S.scanning = true
		S.scanStatus = "scanning"
		setNotice(string.format("Scanning %d unique item(s) for undercuts...", S.scanTotal), "info")
		syncEventRegistration()
		markDirty()
		dispatchNextQuery()
		return true, nil
	end

	function AHCancelEngine.StopScan(reason)
		S.scanGeneration = (S.scanGeneration or 0) + 1
		S.startScanAfterOwned = false
		S.scanQueue = {}
		S.scanQueueHead = 1
		S.scanQueueTail = 0
		S.scanQueuedSet = {}
		finishScan("idle", reason or "Undercut scan stopped.", "info")
		return true
	end

	function AHCancelEngine.PauseScan()
		S.startScanAfterOwned = false
		if not S.scanning then return false end
		S.scanGeneration = (S.scanGeneration or 0) + 1
		clearActiveQueryTimer()
		if S.activeQuery ~= nil then
			local reQ = S.activeQuery
			S.activeQuery = nil
			if S.scanQueueHead > S.scanQueueTail then
				S.scanQueue[1] = reQ
				S.scanQueueHead = 1
				S.scanQueueTail = 1
			elseif S.scanQueueHead > 1 then
				S.scanQueueHead = S.scanQueueHead - 1
				S.scanQueue[S.scanQueueHead] = reQ
			else
				table.insert(S.scanQueue, 1, reQ)
				S.scanQueueTail = S.scanQueueTail + 1
			end
			S.scanQueuedSet[reQ.querySig] = true
		end
		S.pausedOwnedGen = S.ownedRefreshGen
		finishScan("paused", "Undercut scan paused.", "info")
		return true
	end

	function AHCancelEngine.PromoteItemKey(querySig)
		if type(querySig) ~= "string" or querySig == "" then return false end
		if not S.scanQueuedSet[querySig] then return false end
		local head, tail = S.scanQueueHead, S.scanQueueTail
		for i = head, tail do
			if S.scanQueue[i] and S.scanQueue[i].querySig == querySig then
				if i == head then return true end
				local entry = S.scanQueue[i]
				entry.tier = 1
				for j = i, head + 1, -1 do
					S.scanQueue[j] = S.scanQueue[j - 1]
				end
				S.scanQueue[head] = entry
				return true
			end
		end
		return false
	end

	function AHCancelEngine.SelectItemGroup(groupKey, immediate)
		ensureItemGroupsFresh(true)
		local norm = (groupKey ~= nil and tostring(groupKey) ~= "") and tostring(groupKey) or nil
		if S.selectedItemGroupKey == norm then return false end
		clearCancelConfirm()
		S.selectedItemGroupKey = norm
		S.selectedItemGroupID = norm and tonumber(norm) or nil
		if norm then
			for i = 1, #S.itemGroups do
				local g = S.itemGroups[i]
				if g.groupKey == norm and g.primaryAuctionID then
					local pr = lookupAnyRowByID(g.primaryAuctionID)
					if pr then
						S.selectedAuctionID = pr.auctionID
						S.selectedRow = pr
						if (S.scanning or S.paused) and (not pr.isSold) and (not pr.isCanceled) and (not pr.liveScanned) and pr.queryKeySig then
							AHCancelEngine.PromoteItemKey(pr.queryKeySig)
						end
					end
					break
				end
			end
		end
		rebuildFilteredOnly()
		markDirty(immediate == nil or immediate == true)
		return true
	end

	function AHCancelEngine.SelectAuction(auctionID, immediate)
		local aid = safeInt(auctionID)
		local row = aid and lookupAnyRowByID(aid) or nil
		if not row then return false end
		if S.cancelConfirm and S.cancelConfirm.auctionID ~= row.auctionID then
			clearCancelConfirm()
		end
		S.selectedAuctionID = row.auctionID
		S.selectedRow = row
		if (S.scanning or S.paused) and (not row.isSold) and (not row.isCanceled) and (not row.liveScanned) and row.queryKeySig then
			AHCancelEngine.PromoteItemKey(row.queryKeySig)
		end
		markDirty(immediate == true)
		return true
	end

	function AHCancelEngine.RequestCancel(auctionID, confirmedCost)
		local aid = safeInt(auctionID)
		local row = aid and S.rowsByAuctionID[aid] or nil
		if not row or row.isSold or row.isCanceled then
			return false, "not_found"
		end
		if S.pendingCancel[aid] ~= nil then
			return false, "already_pending"
		end

		local ah = _G.C_AuctionHouse
		if not (ah and type(ah.CancelAuction) == "function") then
			return false, "no_api"
		end

		if type(ah.CanCancelAuction) == "function" then
			local okCan, canCancel = pcall(ah.CanCancelAuction, aid)
			if okCan and readable(canCancel) and canCancel == false then
				setNotice("Cannot cancel this auction right now.", "warning")
				markDirty()
				return false, "cannot_cancel"
			end
		end

		local cancelCost = 0
		if type(ah.GetCancelCost) == "function" then
			local okCost, rawCost = pcall(ah.GetCancelCost, aid)
			if okCost and safeNum(rawCost) and rawCost > 0 then
				cancelCost = math.floor(rawCost + 0.5)
			end
		end

		if cancelCost > 0 then
			local confirmed = (confirmedCost == true)
				or (type(confirmedCost) == "number" and confirmedCost >= cancelCost)
			if not confirmed then
				clearCancelConfirm()
				local expiresAt = nowMono() + CONFIRM_COST_TTL_SEC
				local confirmRec = {
					auctionID = aid,
					cancelCost = cancelCost,
					expiresAt = expiresAt,
				}
				S.cancelConfirm = confirmRec
				local function onExpire()
					if S.cancelConfirm == confirmRec then
						clearCancelConfirm()
						markDirty()
					end
				end
				if _G.C_Timer and type(_G.C_Timer.NewTimer) == "function" then
					S.cancelConfirmTimer = _G.C_Timer.NewTimer(CONFIRM_COST_TTL_SEC, onExpire)
				end
				local feeG = math.floor(cancelCost / 10000)
				local feeS = math.floor((cancelCost % 10000) / 100)
				local feeC = cancelCost % 100
				local feeStr
				if feeG > 0 then
					feeStr = (feeS > 0 or feeC > 0)
						and string.format("%dg %ds %dc", feeG, feeS, feeC)
						or string.format("%dg", feeG)
				elseif feeS > 0 then
					feeStr = (feeC > 0) and string.format("%ds %dc", feeS, feeC) or string.format("%ds", feeS)
				else
					feeStr = string.format("%dc", feeC)
				end
				setNotice(string.format("Active bid on auction: click Confirm to cancel (%s fee applies).", feeStr), "warning")
				markDirty()
				return false, "confirm_cancel_cost", cancelCost
			end
		end

		if S.pendingOwnedRefresh and S.pendingPreserveScan and not S.startScanAfterOwned then
			S.pendingOwnedRefresh = false
			S.pendingPreserveScan = false
			S.ownedStale = true
		end
		if S.postCancelRefreshTimer ~= nil then
			schedulePostCancelRefresh(POST_CANCEL_REFRESH_SEC)
		end

		if not isThrottledReady() then
			setNotice("Auction House throttled - wait a moment before canceling.", "warning")
			markDirty()
			return false, "throttled"
		end

		S.lastCancelAttemptAt = nowMono()
		noteHostCancelActivity()

		if S.cancelConfirm then
			clearCancelConfirm()
		end

		-- Optimistic 0ms cancel
		local pendRec = {
			at = nowMono(),
			row = row,
			auctionID = aid,
			prevOwnedStale = (S.ownedStale == true),
			retriedRefresh = false,
		}
		local function onRollbackTimeout()
			if S.pendingCancel[aid] ~= pendRec then return end
			if not pendRec.retriedRefresh then
				pendRec.retriedRefresh = true
				S.ownedStale = true
				AHCancelEngine.RefreshOwned(true)
				if S.pendingCancel[aid] == pendRec then
					cancelTimerObj(pendRec.timer)
					pendRec.timer = nil
					if _G.C_Timer and type(_G.C_Timer.NewTimer) == "function" then
						pendRec.timer = _G.C_Timer.NewTimer(CANCEL_ROLLBACK_EXTEND_SEC, onRollbackTimeout)
					else
						rollbackPendingCancel(aid, "Cancel timed out - restored auction row.")
					end
				end
				return
			end
			S.ownedStale = true
			rollbackPendingCancel(aid, "Cancel timed out - restored auction row.")
		end
		if _G.C_Timer and type(_G.C_Timer.NewTimer) == "function" then
			pendRec.timer = _G.C_Timer.NewTimer(CANCEL_ROLLBACK_SEC, onRollbackTimeout)
		end

		S.pendingCancel[aid] = pendRec
		row.pendingCancel = true
		installExternalCancelHook()
		updateRowIncremental(row)
		updateSingleItemGroup(row.itemID)
		advanceSelectionAfterCancel(aid)
		syncEventRegistration()
		local depLoss = safeNum(row.relistDeposit) or estimateRowRelistDeposit(row)
		local depSuffix = (depLoss and depLoss > 0)
			and (" [Dep: -" .. formatNoticePrice(depLoss) .. "]")
			or ""
		setNotice(string.format("Canceling %s x%d (%s)%s...",
			tostring(row.name or "auction"),
			row.quantity or 1,
			formatNoticePrice(row.unitPrice),
			depSuffix), "info")

		local okCall = pcall(ah.CancelAuction, aid)
		if not okCall then
			rollbackPendingCancel(aid, "CancelAuction failed - restored auction row.", true)
			return false, "cancel_error"
		end

		if S.pendingCancel[aid] == pendRec or S.recentlyCanceledIDs[aid] ~= nil then
			S.ownedStale = true
			if next(S.pendingCancel) ~= nil then
				schedulePostCancelRefresh(POST_CANCEL_REFRESH_SEC)
			end
		end

		markDirty(true)
		return true, nil
	end

	function AHCancelEngine.CancelNext()
		if S.viewsDirty then
			rebuildDerivedViews()
		elseif S.filteredDirty then
			rebuildFilteredOnly()
		end
		local target = findBestVisibleUndercut()
		if not target then
			target = S.undercutQueue[1]
			if not target then
				return false, "queue_empty"
			end
			if S.selectedItemGroupKey ~= nil and not matchesItemGroup(target) then
				S.selectedItemGroupKey = nil
				S.selectedItemGroupID = nil
				rebuildFilteredOnly()
			end
		end
		return AHCancelEngine.RequestCancel(target.auctionID)
	end

	function AHCancelEngine.SetFilter(key)
		local k = VALID_FILTERS[key] and key or "all"
		if S.filter == k then return false end
		clearCancelConfirm()
		S.filter = k
		rebuildFilteredOnly()
		markDirty()
		return true
	end

	function AHCancelEngine.SetSearchText(txt)
		local s = (readable(txt) and type(txt) == "string") and txt or ""
		if S.searchText == s then return false end
		clearCancelConfirm()
		S.searchText = s
		rebuildFilteredOnly()
		markDirty()
		return true
	end

	function AHCancelEngine.SetOption(key, val)
		if key == "skipOwnAlts" then
			local b = (val == true)
			S.options.skipOwnAlts = b
			local cfg = ensureOptionsDB()
			if cfg then cfg.skipOwnAlts = b end
			rebuildDerivedViews()
			markDirty()
			return true
		elseif key == "skipEstimatedAlts" then
			local b = (val == true)
			S.options.skipEstimatedAlts = b
			local cfg = ensureOptionsDB()
			if cfg then cfg.skipEstimatedAlts = b end
			rebuildDerivedViews()
			markDirty()
			return true
		elseif key == "oneClickRowCancel" then
			-- Session-only toggle; always resets OFF on AH close
			S.options.oneClickRowCancel = (val == true)
			markDirty()
			return true
		end
		return false
	end

	function AHCancelEngine.OnAuctionHouseClosed()
		S.scanGeneration = (S.scanGeneration or 0) + 1
		clearActiveQueryTimer()
		clearCancelConfirm()
		cancelPostCancelRefreshTimer()
		for aid, rec in pairs(S.pendingCancel) do
			cancelTimerObj(rec.timer)
			S.pendingCancel[aid] = nil
		end
		S.activeQuery = nil
		S.scanning = false
		S.paused = false
		S.pausedOwnedGen = 0
		S.scanStatus = "idle"
		S.waitingThrottleReady = false
		S.pendingOwnedRefresh = false
		S.pendingPreserveScan = false
		S.startScanAfterOwned = false
		S.lastOwnedQueryAt = 0
		S.lastCancelAttemptAt = 0
		S.ownedStale = false
		S.canceledSeq = 0
		S.scanQueue = {}
		S.scanQueueHead = 1
		S.scanQueueTail = 0
		S.scanQueuedSet = {}
		S.scanTotal = 0
		S.scanDone = 0
		S.scanProgress = 0
		S.ownedRows = {}
		S.activeSortedRows = {}
		S.soldRows = {}
		S.canceledRows = {}
		S.canceledByAuctionID = {}
		S.canceledByItemID = {}
		S.viewsDirty = false
		S.filteredDirty = false
		S.itemGroups = {}
		S.itemGroupPool = {}
		S.itemGroupByID = {}
		S.itemGroupsDirty = false
		S.selectedItemGroupKey = nil
		S.selectedItemGroupID = nil
		S.filteredRows = {}
		S.undercutQueue = {}
		S.rowsByAuctionID = {}
		S.rowsByItemID = {}
		S.rowsByItemKey = {}
		S.rowsByQueryKey = {}
		S.marketByQuerySig = {}
		S.preservedVerdicts = {}
		S.recentlyCanceledIDs = {}
		S.externalCancelIntent = {}
		S.bidderNameCache = {}
		S.requestedBidderIDs = {}
		S.ownAltLabelCache = {}
		S.sellKeyCache = {}
		S.sellKeyCacheCount = 0
		S.parsedSearchRaw = ""
		S.parsedSearchNeedle = ""
		S.parsedSearchExact = nil
		S.selectedAuctionID = nil
		S.selectedRow = nil
		S.ownedLoaded = false
		S.ownedEconKey = nil
		S.canonicalSuffixMap = nil
		S.options.oneClickRowCancel = false
		S.counts = makeEmptyCounts()
		S.totals = makeEmptyTotals()
		S.notice = nil
		S.noticeKind = "info"
		releaseChannel()
		flushUndercutMarketCache()
		syncEventRegistration()
		markDirty(true)
	end

	local function armThrottleRetry(q, noticeMsg)
		S.waitingThrottleReady = true
		armQueryWatchdog(q)
		setNotice(noticeMsg, "warning")
		syncEventRegistration()
		markDirty()
		if isThrottledReady() then
			local gen = q.generation
			local function onShortRetry()
				if S.scanning and S.activeQuery == q and S.scanGeneration == gen and S.waitingThrottleReady then
					S.waitingThrottleReady = false
					sendActiveQuery(q)
				end
			end
			if _G.C_Timer and type(_G.C_Timer.NewTimer) == "function" then
				q.retryTimer = _G.C_Timer.NewTimer(0.25, onShortRetry)
			elseif _G.C_Timer and type(_G.C_Timer.After) == "function" then
				_G.C_Timer.After(0.25, onShortRetry)
			end
		end
	end

	function AHCancelEngine.HandleEvent(event, arg1, arg2)
		if not readable(event) or type(event) ~= "string" then return false end

		if event == "AUCTION_HOUSE_CLOSED" then
			AHCancelEngine.OnAuctionHouseClosed()
			return true
		elseif event == "OWNED_AUCTIONS_UPDATED" then
			S.pendingOwnedRefresh = false
			S.pendingPreserveScan = false
			ingestOwnedAuctions()
			syncEventRegistration()
			if S.startScanAfterOwned then
				S.startScanAfterOwned = false
				AHCancelEngine.StartScan(true)
			else
				if S.notice == "Refreshing owned auctions..." or S.notice == "Waiting for AH throttle to refresh owned auctions..." then
					setNotice(string.format("Loaded %d open, %d sold auction(s).", S.counts.active or 0, S.counts.sold or 0), "info")
				end
				markDirty()
			end
			return true
		elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
			S.ownedStale = true
			if (not S.scanning) and ns.AHCancelTab and type(ns.AHCancelTab.IsShown) == "function" and ns.AHCancelTab.IsShown() then
				AHCancelEngine.RefreshOwned(true)
			end
			return true
		elseif event == "OWNED_AUCTION_BIDDER_INFO_RECEIVED" then
			local aid = safeInt(arg1)
			local bName = (readable(arg2) and type(arg2) == "string" and arg2 ~= "") and arg2 or nil
			if aid and aid > 0 and bName then
				S.bidderNameCache[aid] = bName
				local r = S.rowsByAuctionID[aid]
				if r then
					local changed = false
					local viewsDirty = false
					if r.isSold then
						if r.buyer ~= bName then
							r.buyer = bName
							r.buyerSource = "event"
							r.searchBuyerLower = bName:lower()
							changed = true
						end
					else
						if not r.hasBid then
							r.hasBid = true
							r.status = "has_bid"
							r.rawLiveStatus = "has_bid"
							r.statusLabel = "Has Bid"
							viewsDirty = true
							changed = true
						end
						if r.bidder ~= bName then
							r.bidder = bName
							r.searchBuyerLower = bName:lower()
							changed = true
						end
					end
					if viewsDirty then
						S.viewsDirty = true
						markDirty()
					elseif changed then
						if S.searchText ~= "" then
							S.filteredDirty = true
						end
						markDirty()
					end
				end
				return true
			end
			return false
		elseif event == "AUCTION_CANCELED" then
			local aid = safeInt(arg1)
			if aid and aid > 0 then
				return handleAuctionCanceled(aid)
			end
			if next(S.pendingCancel) ~= nil then
				local onlyAid = nil
				local count = 0
				for pAid in pairs(S.pendingCancel) do
					count = count + 1
					onlyAid = pAid
					if count > 1 then break end
				end
				if count == 1 and onlyAid then
					return handleAuctionCanceled(onlyAid)
				end
				S.ownedStale = true
				schedulePostCancelRefresh(0.35)
				return true
			end
			return false
		elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
			return handleSearchPayload(true, arg1)
		elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
			return handleSearchPayload(false, arg1)
		elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
			if S.pendingOwnedRefresh then
				local keep = (S.pendingPreserveScan == true)
				S.pendingOwnedRefresh = false
				S.pendingPreserveScan = false
				AHCancelEngine.RefreshOwned(keep)
				return true
			end
			if S.waitingThrottleReady and S.scanning and S.activeQuery then
				S.waitingThrottleReady = false
				sendActiveQuery(S.activeQuery)
				return true
			end
			return false
		elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
			local now = nowMono()
			if next(S.pendingCancel) ~= nil then
				local latestID, latestAt = nil, -1
				for aid, rec in pairs(S.pendingCancel) do
					if (rec.at or 0) >= latestAt then
						latestAt = rec.at or 0
						latestID = aid
					end
				end
				if latestID ~= nil and (now - latestAt) <= 0.75
					and ((not S.scanning) or (not S.activeQuery) or latestAt >= (S.activeQuery.sentAt or S.activeQuery.startedAt or 0)) then
					rollbackPendingCancel(latestID, "Auction House throttled - cancel dropped. Please retry.", true)
					return true
				end
			end
			if S.scanning and S.activeQuery then
				local q = S.activeQuery
				clearActiveQueryTimer()
				q.throttleRetries = (q.throttleRetries or 0) + 1
				if q.throttleRetries <= 2 then
					armThrottleRetry(q, "AH throttled - retrying item " .. tostring(q.itemID) .. "...")
				else
					markQueryRowsTerminal(q.querySig, "error")
					setNotice("Skipped throttled item " .. tostring(q.itemID) .. ".", "warning")
					advanceAfterActiveQuery()
				end
				return true
			end
			return false
		elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
			if S.scanning and S.activeQuery then
				local q = S.activeQuery
				clearActiveQueryTimer()
				q.throttleRetries = (q.throttleRetries or 0) + 1
				if q.throttleRetries <= 1 then
					armThrottleRetry(q, "AH search error - retrying item " .. tostring(q.itemID) .. "...")
				else
					markQueryRowsTerminal(q.querySig, "error")
					setNotice("Search failed for item " .. tostring(q.itemID) .. " - continuing.", "warning")
					advanceAfterActiveQuery()
				end
				return true
			end
			return false
		elseif event == "UI_ERROR_MESSAGE" then
			local msg = (readable(arg2) and type(arg2) == "string") and arg2
				or ((readable(arg1) and type(arg1) == "string") and arg1 or nil)
			local now = nowMono()
			if next(S.pendingCancel) ~= nil
				and (now - (S.lastCancelAttemptAt or 0)) <= 1.5
				and isAuctionCancelErrorMessage(msg) then
				-- Roll back most recent pending cancel within 1.5s window on narrow cancel-failure UI error
				local latestID, latestAt = nil, -1
				for aid, rec in pairs(S.pendingCancel) do
					if (rec.at or 0) >= latestAt then
						latestAt = rec.at or 0
						latestID = aid
					end
				end
				if latestID ~= nil and (now - latestAt) <= 1.5 then
					rollbackPendingCancel(latestID, msg or "Auction cancel failed.", true)
					return true
				end
			elseif S.scanning and S.activeQuery then
				local lowMsg = type(msg) == "string" and msg:lower() or ""
				if lowMsg:find("auction", 1, true) or lowMsg:find("throttl", 1, true) then
					local q = S.activeQuery
					clearActiveQueryTimer()
					q.throttleRetries = (q.throttleRetries or 0) + 1
					if q.throttleRetries <= 1 then
						armThrottleRetry(q, "AH error (" .. tostring(msg) .. ") - retrying...")
					else
						markQueryRowsTerminal(q.querySig, "error")
						setNotice("AH error (" .. tostring(msg) .. ") - skipped item.", "warning")
						advanceAfterActiveQuery()
					end
					return true
				end
			end
			return false
		elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
			local iid = safeInt(arg1)
			if iid and iid > 0 and (#S.ownedRows > 0 or #S.canceledRows > 0) then
				local idRows = S.rowsByItemID[iid]
				local cancRows = S.canceledByItemID[iid]
				if idRows or cancRows then
					local changed = false
					local firstKey, firstNm, firstNmLow, firstQ, firstIc = nil, nil, nil, nil, nil
					local metaByKey = nil
					for pass = 1, 2 do
						local list = (pass == 1) and idRows or cancRows
						if list then
							for i = 1, #list do
								local r = list[i]
								local mKey = r.itemLink or r.itemKeyString or iid
								local nm, nmLow, q, ic
								if firstKey == mKey then
									nm, nmLow, q, ic = firstNm, firstNmLow, firstQ, firstIc
								elseif metaByKey and metaByKey[mKey] then
									local m = metaByKey[mKey]
									nm, nmLow, q, ic = m[1], m[2], m[3], m[4]
								else
									nm, q, ic = resolveItemMetadata(r.itemKey, r.itemLink)
									nmLow = nm and nm:lower() or nil
									if firstKey == nil then
										firstKey, firstNm, firstNmLow, firstQ, firstIc = mKey, nm, nmLow, q, ic
									else
										if not metaByKey then metaByKey = {} end
										metaByKey[mKey] = { nm, nmLow, q, ic }
									end
								end
								if nm and nm ~= r.name then
									r.name = nm
									r.searchNameLower = nmLow or ""
									changed = true
								end
								if q and q ~= r.quality then r.quality = q; changed = true end
								if ic and ic ~= r.icon then r.icon = ic; changed = true end
							end
						end
					end
					if changed then
						S.viewsDirty = true
						markDirty()
						return true
					end
				end
			end
			return false
		end
		return false
	end
end)()
