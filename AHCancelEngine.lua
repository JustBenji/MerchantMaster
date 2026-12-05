local ADDON, ns = ...
local AHCancelEngine = {}
ns.AHCancelEngine = AHCancelEngine

;(function()
	local WOW_TOKEN_ID = 122270
	local MAX_MARKET_RUNGS = 50
	local QUERY_WATCHDOG_SEC = 10.0
	local CANCEL_ROLLBACK_SEC = 8.0
	local RECENT_CANCEL_TTL_SEC = 12.0
	local CONFIRM_COST_TTL_SEC = 4.0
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
			undercut = 0,
			cachedUndercut = 0,
			ownAlt = 0,
			ownAltEst = 0,
			safe = 0,
			cachedSafe = 0,
			hasBid = 0,
			pendingCancel = 0,
			sold = 0,
			unknown = 0,
		}
	end

	local function makeEmptyTotals()
		return {
			totalOnSale = 0,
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
		filteredRows = {},
		undercutQueue = {},
		rowsByAuctionID = {},
		rowsByItemKey = {},
		rowsByQueryKey = {},
		marketByQuerySig = {},
		preservedVerdicts = {},
		pendingCancel = {},
		recentlyCanceledIDs = {},
		ownAltLabelCache = {},
		sellKeyCache = {},
		sellKeyCacheCount = 0,
		cancelConfirm = nil,
		cancelConfirmTimer = nil,
		selectedAuctionID = nil,
		selectedRow = nil,
		filter = "all",
		searchText = "",
		parsedSearchRaw = "",
		parsedSearchNeedle = "",
		parsedSearchExact = nil,
		options = readPersistedOptions(),
		scanning = false,
		paused = false,
		scanStatus = "idle",
		scanGeneration = 0,
		scanQueue = {},
		scanQueuedSet = {},
		activeQuery = nil,
		waitingThrottleReady = false,
		pendingOwnedRefresh = false,
		startScanAfterOwned = false,
		scanTotal = 0,
		scanDone = 0,
		scanProgress = 0,
		ownedLoaded = false,
		ownedRefreshGen = 0,
		ownAltSet = {},
		counts = makeEmptyCounts(),
		totals = makeEmptyTotals(),
		notice = nil,
		noticeKind = "info",
		version = 1,
		listeners = {},
		notifyScheduled = false,
		eventsRegistered = false,
		itemInfoRegistered = false,
	}

	-- Forward declarations for internal helpers
	local dispatchNextQuery
	local finishScan
	local rebuildDerivedViews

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

	local eventFrame = _G.CreateFrame and _G.CreateFrame("Frame", "MerchantMasterAHCancelEventFrame", _G.UIParent) or nil
	if eventFrame and eventFrame.SetScript then
		eventFrame:SetScript("OnEvent", function(_, ev, a1, a2)
			AHCancelEngine.HandleEvent(ev, a1, a2)
		end)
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
				S.itemInfoRegistered = false
			end
		end
		local needItemInfo = need or (S.ownedLoaded and #S.ownedRows > 0)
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
	end

	local function flushNotify(fromTimer)
		if fromTimer and not S.notifyScheduled then return end
		S.notifyScheduled = false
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
		return (econ and type(ahp[econ]) == "table") and ahp[econ] or ahp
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

	local function buildRowKeys(rawKey, itemLink, isCommodity, isEquipment)
		local iid = safeInt(rawKey and rawKey.itemID) or 0
		local rawLvl = safeInt(rawKey and rawKey.itemLevel) or 0
		local rawSuf = safeInt(rawKey and rawKey.itemSuffix) or 0
		local rawPet = safeInt(rawKey and rawKey.battlePetSpeciesID) or 0

		local cacheKey = tostring(iid) .. ":" .. tostring(rawLvl) .. ":" .. tostring(rawSuf) .. ":" .. tostring(rawPet)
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
				itemSuffix = isCommodity and 0 or rawSuf,
				battlePetSpeciesID = rawPet,
			}
		else
			-- Preserve exact owned variant fields (suffix / pet species / itemLevel) on compareKey
			if not isCommodity then
				if rawLvl > 0 then compareKey.itemLevel = rawLvl end
				if rawSuf ~= 0 then compareKey.itemSuffix = rawSuf end
			end
			if rawPet > 0 then compareKey.battlePetSpeciesID = rawPet end
		end

		if not queryKey then
			if isEquipment and not isCommodity then
				queryKey = { itemID = iid, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
			elseif isCommodity then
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
		if st == "unknown" then return 5 end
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
		if row.isSold then
			row.status = "sold"
			row.statusLabel = "Sold"
			row.isActionable = false
			row._sortRank = 7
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
			elseif raw == "no_results" then
				row.status = "no_results"
				row.statusLabel = "No Results"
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

	local function matchesFilter(row, filterKey)
		if row.isSold then return false end
		if filterKey == "all" then return true end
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
			return row.status == "safe" or row.status == "cached_safe"
		end
		if filterKey == "has_bid" then
			return row.hasBid == true or row.status == "has_bid"
		end
		return true
	end

	local function matchesSearch(row, needleLower, exactNeedle)
		if needleLower == "" then return true end
		local hay = row.searchNameLower or ""
		if exactNeedle then
			return hay == exactNeedle
		end
		return string.find(hay, needleLower, 1, true) ~= nil
	end

	local function sortRowsForDisplay(a, b)
		local ra, rb = a._sortRank or 7, b._sortRank or 7
		if ra ~= rb then return ra < rb end
		local ga, gb = a.goldAtRisk or 0, b.goldAtRisk or 0
		if ga ~= gb then return ga > gb end
		return (a.auctionID or 0) < (b.auctionID or 0)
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
			return "sold", 0, 0
		end
		local risk = row.goldAtRisk or 0
		if row.hasBid then
			return "hasBid", 0, 0
		elseif row.status == "undercut" then
			return "undercut", risk, risk
		elseif row.status == "cached_undercut" then
			return "cachedUndercut", risk, 0
		elseif row.status == "own_alt" then
			if not S.options.skipOwnAlts then
				return "ownAlt", risk, risk
			end
			return "ownAlt", 0, 0
		elseif row.status == "own_alt_est" then
			if not S.options.skipEstimatedAlts then
				return "ownAltEst", risk, risk
			end
			return "ownAltEst", 0, 0
		elseif row.status == "safe" then
			return "safe", 0, 0
		elseif row.status == "cached_safe" then
			return "cachedSafe", 0, 0
		end
		return "unknown", 0, 0
	end

	local function syncSelectionAfterUpdate()
		if S.selectedAuctionID ~= nil then
			local sel = S.rowsByAuctionID[S.selectedAuctionID]
			if sel and not sel.isSold then
				S.selectedRow = sel
			else
				S.selectedAuctionID = nil
				S.selectedRow = nil
			end
		end
		if S.selectedRow == nil then
			local firstPick = S.undercutQueue[1] or S.filteredRows[1]
			if firstPick then
				S.selectedAuctionID = firstPick.auctionID
				S.selectedRow = firstPick
			end
		end
	end

	local function rebuildFilteredOnly()
		local needleLower, exactLower = ensureParsedSearch()
		local aList = S.activeSortedRows
		local fList = S.filteredRows
		local oldFLen = #fList
		local fLen = 0
		local filterKey = S.filter
		for i = 1, #aList do
			local row = aList[i]
			if matchesFilter(row, filterKey) and matchesSearch(row, needleLower, exactLower) then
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
		if not row or row.isSold then return end
		local counts = S.counts
		local totals = S.totals

		local oldBucket = row._statBucket
		if oldBucket then
			counts[oldBucket] = (counts[oldBucket] or 0) - 1
		end
		if row._statPend then
			counts.pendingCancel = (counts.pendingCancel or 0) - 1
		end
		totals.goldAtRisk = (totals.goldAtRisk or 0) - (row._statRisk or 0)
		totals.undercutGoldAtRisk = (totals.undercutGoldAtRisk or 0) - (row._statUcRisk or 0)

		local oldRank = row._sortRank
		local oldAct = row._statActionable == true
		local oldInFilt = row._inFiltered == true

		row.pendingCancel = (S.pendingCancel[row.auctionID] ~= nil)
		applyEffectiveStatus(row)

		local newBucket, newRisk, newUcRisk = computeRowStatContribution(row)
		counts[newBucket] = (counts[newBucket] or 0) + 1
		if row.pendingCancel then
			counts.pendingCancel = (counts.pendingCancel or 0) + 1
		end
		totals.goldAtRisk = (totals.goldAtRisk or 0) + newRisk
		totals.undercutGoldAtRisk = (totals.undercutGoldAtRisk or 0) + newUcRisk

		row._statBucket = newBucket
		row._statPend = row.pendingCancel == true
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
		local newInFilt = matchesFilter(row, S.filter) and matchesSearch(row, needleLower, exactLower)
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
		local counts = S.counts
		counts.total = 0
		counts.active = 0
		counts.undercut = 0
		counts.cachedUndercut = 0
		counts.ownAlt = 0
		counts.ownAltEst = 0
		counts.safe = 0
		counts.cachedSafe = 0
		counts.hasBid = 0
		counts.pendingCancel = 0
		counts.sold = 0
		counts.unknown = 0

		local totals = S.totals
		totals.totalOnSale = 0
		totals.totalPending = 0
		totals.goldAtRisk = 0
		totals.undercutGoldAtRisk = 0

		local qList = S.undercutQueue
		local aList = S.activeSortedRows
		local fList = S.filteredRows
		local oldQLen = #qList
		local oldALen = #aList
		local oldFLen = #fList
		local qLen, aLen, fLen = 0, 0, 0
		local needleLower, exactLower = ensureParsedSearch()
		local filterKey = S.filter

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
				row._statRisk = 0
				row._statUcRisk = 0
				row._statActionable = false
				row._inFiltered = false
			else
				counts.active = counts.active + 1
				totals.totalOnSale = totals.totalOnSale + (row.totalValue or 0)

				if row.pendingCancel then
					counts.pendingCancel = counts.pendingCancel + 1
				end

				local bucket, addRisk, addUcRisk = computeRowStatContribution(row)
				counts[bucket] = (counts[bucket] or 0) + 1
				totals.goldAtRisk = totals.goldAtRisk + addRisk
				totals.undercutGoldAtRisk = totals.undercutGoldAtRisk + addUcRisk
				row._statBucket = bucket
				row._statPend = row.pendingCancel == true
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

		table.sort(qList, sortUndercutQueue)
		table.sort(aList, sortRowsForDisplay)

		for i = 1, aLen do
			local row = aList[i]
			if matchesFilter(row, filterKey) and matchesSearch(row, needleLower, exactLower) then
				fLen = fLen + 1
				fList[fLen] = row
				row._inFiltered = true
			else
				row._inFiltered = false
			end
		end
		for i = fLen + 1, oldFLen do fList[i] = nil end

		syncSelectionAfterUpdate()
	end

	local function pruneRecentlyCanceled()
		local now = nowMono()
		for aid, ts in pairs(S.recentlyCanceledIDs) do
			if (now - (tonumber(ts) or 0)) > RECENT_CANCEL_TTL_SEC then
				S.recentlyCanceledIDs[aid] = nil
			end
		end
	end

	local function indexRowIntoMaps(row)
		S.rowsByAuctionID[row.auctionID] = row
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
		S.rowsByItemKey = {}
		S.rowsByQueryKey = {}
		local wallNow = nowWall()
		local findEstAlt = ns.AHChrome and ns.AHChrome.FindEstimatedAltLot
		local priceBucket = getCachedPricesBucket()
		local metaCache = {}
		local minPriceCache = {}

		for i = 1, numOwned do
			local okI, info = pcall(ah.GetOwnedAuctionInfo, i)
			if okI and type(info) == "table" and not isSecretTbl(info) then
				local aid = safeInt(info.auctionID)
				local rawKey = (type(info.itemKey) == "table" and not isSecretTbl(info.itemKey)) and info.itemKey or nil
				local iid = rawKey and safeInt(rawKey.itemID) or nil

				if aid and aid > 0 and iid and iid > 0 and iid ~= WOW_TOKEN_ID and S.recentlyCanceledIDs[aid] == nil then
					local statusCode = safeInt(info.status) or 0
					local isSold = (statusCode == 1)
					local qty = math.max(1, safeInt(info.quantity) or 1)
					local buyout = safeNum(info.buyoutAmount)
					local bid = safeNum(info.bidAmount)
					local bidder = (readable(info.bidder) and type(info.bidder) == "string" and info.bidder ~= "") and info.bidder or nil
					local itemLink = (readable(info.itemLink) and type(info.itemLink) == "string") and info.itemLink or nil
					local timeLeftSec = safeNum(info.timeLeftSeconds)
					local timeLeftBand = safeInt(info.timeLeft)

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

					local unitPrice = buyout or bid or 0
					local totalValue
					if isCommodity then
						totalValue = unitPrice * qty
					else
						totalValue = buyout or bid or 0
					end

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
						goldAtRisk = totalValue,
						bidder = bidder,
						hasBid = (bidder ~= nil),
						isSold = isSold,
						statusCode = statusCode,
						timeLeftSeconds = timeLeftSec,
						timeLeft = timeLeftBand,
						pendingCancel = (S.pendingCancel[aid] ~= nil),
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

		S.ownedRows = rows
		S.ownedLoaded = true
		S.ownedRefreshGen = (S.ownedRefreshGen or 0) + 1
		syncOptionsFromDBOnce()
		rebuildDerivedViews()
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
		local low = nameStr:match("^%s*(.-)%s*$"):lower()
		if low == "player" then return true end
		local bare = low:match("^([^%-]+)%-") or low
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
		if nonSelfQty > 0 and type(findEstAltFn) == "function" then
			local estAlt = findEstAltFn(itemID, unitPrice, nonSelfQty, ownAltSet, wallNow or nowWall())
			if estAlt then
				return "own_alt_est", estAlt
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

	local function evaluateCommodityRungsForRow(row, rungs)
		local externalAhead = 0
		local altAhead = 0
		local altName = nil
		local altKind = nil
		local minPrice = rungs[1] and rungs[1].price or nil
		local minExternalPrice = nil
		local minAltPrice = nil
		local myPrice = row.unitPrice or 0

		for i = 1, #rungs do
			local rg = rungs[i]
			if rg.price < myPrice then
				if rg.ownerKind == "self" then
					-- Own cheaper listing on same character: not external undercut
				elseif rg.ownerKind == "own_alt" then
					local nonSelf = rg.containsOwnerItem and math.max(0, rg.quantity - (rg.numOwnerItems or 0)) or rg.quantity
					altAhead = altAhead + nonSelf
					altName = altName or rg.altName
					altKind = altKind or "own_alt"
					minAltPrice = minAltPrice or rg.price
				elseif rg.ownerKind == "own_alt_est" then
					local nonSelf = rg.containsOwnerItem and math.max(0, rg.quantity - (rg.numOwnerItems or 0)) or rg.quantity
					altAhead = altAhead + nonSelf
					altName = altName or rg.altName
					if altKind ~= "own_alt" then altKind = "own_alt_est" end
					minAltPrice = minAltPrice or rg.price
				else
					local extQty = rg.containsOwnerItem and math.max(0, rg.quantity - (rg.numOwnerItems or 0)) or rg.quantity
					if extQty > 0 then
						externalAhead = externalAhead + extQty
						minExternalPrice = minExternalPrice or rg.price
					end
				end
			elseif rg.price == myPrice then
				if rg.ownerKind == "self" then
					-- Exclusive self ownership at this price tier
				elseif rg.ownerKind == "own_alt" or rg.ownerKind == "own_alt_est" then
					local nonSelf = rg.containsOwnerItem and math.max(0, rg.quantity - (rg.numOwnerItems or 0)) or rg.quantity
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
					local extQty = rg.containsOwnerItem and math.max(0, rg.quantity - (rg.numOwnerItems or 0)) or rg.quantity
					if extQty > 0 then
						externalAhead = externalAhead + extQty
						minExternalPrice = minExternalPrice or rg.price
					end
				end
			else
				break
			end
		end

		row.liveScanned = true
		row.truncatedFallback = false
		if externalAhead > 0 then
			row.rawLiveStatus = "undercut"
			row.itemsAhead = externalAhead
			row.minPrice = minExternalPrice or minPrice
			row.altName = nil
		elseif altAhead > 0 then
			row.rawLiveStatus = altKind or "own_alt"
			row.itemsAhead = altAhead
			row.minPrice = minAltPrice or minPrice
			row.altName = altName
		else
			row.rawLiveStatus = "safe"
			row.itemsAhead = 0
			row.minPrice = minPrice
			row.altName = nil
		end

		savePreservedVerdict(row, row.rawLiveStatus, row.minPrice, row.itemsAhead, row.altName, false)
	end

	local function doesItemVariantMatch(row, rung)
		local of = getOrderFlow()
		if of and type(of.DoesSellItemMatchFromKey) == "function" then
			return of.DoesSellItemMatchFromKey(row.compareKey, row.itemLink, rung.itemKey, rung.itemLink) == true
		end
		local rk = rung.itemKey
		local ok = row.compareKey
		if type(ok) ~= "table" or type(rk) ~= "table" then return true end
		local oLvl, tLvl = safeInt(ok.itemLevel) or 0, safeInt(rk.itemLevel) or 0
		local oSuf, tSuf = safeInt(ok.itemSuffix) or 0, safeInt(rk.itemSuffix) or 0
		if oLvl > 0 and tLvl > 0 and oLvl ~= tLvl then return false end
		if (oSuf ~= 0 or tSuf ~= 0) and oSuf ~= tSuf then return false end
		return true
	end
	AHCancelEngine.DoesItemVariantMatch = doesItemVariantMatch

	local function evaluateItemRungsForRow(row, rungs)
		local externalAhead = 0
		local altAhead = 0
		local altName = nil
		local altKind = nil
		local minPrice = nil
		local minExternalPrice = nil
		local minAltPrice = nil
		local foundOwn = false
		local myBuyout = row.buyoutAmount or row.unitPrice or 0

		for i = 1, #rungs do
			local rg = rungs[i]
			if doesItemVariantMatch(row, rg) then
				local p = rg.price
				if p and p > 0 then
					if minPrice == nil or p < minPrice then
						minPrice = p
					end
					if rg.auctionID ~= nil and rg.auctionID == row.auctionID then
						foundOwn = true
						break
					end
					if p <= myBuyout then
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

		if not foundOwn then
			-- Base-key truncation fallback when own auctionID is absent on page 1
			if minExternalPrice and myBuyout > 0 and minExternalPrice < myBuyout then
				row.rawLiveStatus = "undercut"
				row.itemsAhead = math.max(1, externalAhead)
				row.minPrice = minExternalPrice
				row.altName = nil
				row.truncatedFallback = true
			elseif minAltPrice and myBuyout > 0 and minAltPrice < myBuyout then
				row.rawLiveStatus = altKind or "own_alt"
				row.itemsAhead = math.max(1, altAhead)
				row.minPrice = minAltPrice
				row.altName = altName
				row.truncatedFallback = true
			else
				row.rawLiveStatus = "safe"
				row.itemsAhead = 0
				row.minPrice = minPrice
				row.altName = nil
			end
		elseif externalAhead > 0 then
			row.rawLiveStatus = "undercut"
			row.itemsAhead = externalAhead
			row.minPrice = minExternalPrice or minPrice
			row.altName = nil
		elseif altAhead > 0 then
			row.rawLiveStatus = altKind or "own_alt"
			row.itemsAhead = altAhead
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
		markDirty()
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
			setNotice("Search timed out for " .. tostring(q.itemID) .. " — continuing scan.", "warning")
			advanceAfterActiveQuery()
		end
		q.watchdogCb = onWatchdog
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
		if #S.scanQueue == 0 then
			finishScan("complete")
			return false
		end
		local nextItem = table.remove(S.scanQueue, 1)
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

		local rungs = {}
		local cap = math.min(resultCount, MAX_MARKET_RUNGS)
		local wallNow = nowWall()
		local isOwnAltFn = ns.AHChrome and ns.AHChrome.IsOwnAltOwner
		local findEstAltFn = ns.AHChrome and ns.AHChrome.FindEstimatedAltLot
		if isCommodity then
			for idx = 1, resultCount do
				if #rungs >= cap then break end
				local okR, r = pcall(ah.GetCommoditySearchResultInfo, q.itemID, idx)
				if okR and type(r) == "table" and not isSecretTbl(r) then
					local uPrice = safeNum(r.unitPrice)
					local qty = math.max(0, safeInt(r.quantity) or 0)
					if uPrice and uPrice > 0 and qty > 0 then
						local containsOwn = (readable(r.containsOwnerItem) and r.containsOwnerItem == true)
						local numOwn = (r.numOwnerItems ~= nil and safeInt(r.numOwnerItems))
							or (containsOwn and qty or 0)
						local owners = (type(r.owners) == "table" and not isSecretTbl(r.owners)) and r.owners or EMPTY_TBL
						local totalOwners = safeInt(r.totalNumberOfOwners) or #owners
						local ownerKind, altName = classifyTierOwnership(q.itemID, uPrice, qty, containsOwn, numOwn, owners, totalOwners, wallNow, isOwnAltFn, findEstAltFn)
						local rung = {
							price = uPrice,
							quantity = qty,
							owners = owners,
							totalNumberOfOwners = totalOwners,
							ownerKind = ownerKind,
						}
						if containsOwn then rung.containsOwnerItem = true end
						if numOwn > 0 then rung.numOwnerItems = numOwn end
						if altName ~= nil then rung.altName = altName end
						rungs[#rungs + 1] = rung
					end
				end
			end
			S.marketByQuerySig[q.querySig] = rungs
			local group = S.rowsByQueryKey[q.querySig] or EMPTY_TBL
			for i = 1, #group do
				local row = group[i]
				if not row.isSold and not row.hasBid then
					evaluateCommodityRungsForRow(row, rungs)
				end
			end
		else
			for idx = 1, resultCount do
				if #rungs >= cap then break end
				local okR, r = pcall(ah.GetItemSearchResultInfo, q.queryKey, idx)
				if okR and type(r) == "table" and not isSecretTbl(r) then
					local bPrice = safeNum(r.buyoutAmount)
					if bPrice and bPrice > 0 then
						local bidPrice = safeNum(r.bidAmount)
						local qty = math.max(1, safeInt(r.quantity) or 1)
						local aid = safeInt(r.auctionID)
						local rk = (type(r.itemKey) == "table" and not isSecretTbl(r.itemKey)) and r.itemKey or q.queryKey
						local rLink = (readable(r.itemLink) and type(r.itemLink) == "string") and r.itemLink or nil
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
					end
				end
			end
			S.marketByQuerySig[q.querySig] = rungs
			local group = S.rowsByQueryKey[q.querySig] or EMPTY_TBL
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

	local function rollbackPendingCancel(auctionID, reasonText)
		local rec = S.pendingCancel[auctionID]
		if not rec then return false end
		cancelTimerObj(rec.timer)
		S.pendingCancel[auctionID] = nil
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

	local function recalculateSiblingsAfterCancel(canceledRow)
		local rungs = S.marketByQuerySig[canceledRow.queryKeySig]
		if type(rungs) == "table" and #rungs > 0 then
			if canceledRow.isCommodity then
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

	local function handleAuctionCanceled(auctionID)
		local aid = safeInt(auctionID)
		if not aid or aid <= 0 then return false end

		S.recentlyCanceledIDs[aid] = nowMono()
		local pend = S.pendingCancel[aid]
		if pend then
			cancelTimerObj(pend.timer)
			S.pendingCancel[aid] = nil
		end
		if S.cancelConfirm and S.cancelConfirm.auctionID == aid then
			clearCancelConfirm()
		end

		local ownedRow = S.rowsByAuctionID[aid]
		local inOwned = (ownedRow ~= nil)
		local row = ownedRow or (pend and pend.row) or nil
		if row then
			S.totals.canceledCountSession = (S.totals.canceledCountSession or 0) + 1
			S.totals.canceledGoldSession = (S.totals.canceledGoldSession or 0) + (row.totalValue or 0)
			S.rowsByAuctionID[aid] = nil
			S.preservedVerdicts[aid] = nil
			if inOwned then
				removeRowFromArray(S.ownedRows, row)
				removeRowFromArray(S.rowsByItemKey[row.itemKeyString], row)
				removeRowFromArray(S.rowsByQueryKey[row.queryKeySig], row)
				removeRowIncremental(row)
			end
			local siblings = recalculateSiblingsAfterCancel(row)
			if type(siblings) == "table" then
				for i = 1, #siblings do
					updateRowIncremental(siblings[i])
				end
			end
			syncSelectionAfterUpdate()
			setNotice("Canceled " .. tostring(row.name or "auction") .. " (x" .. tostring(row.quantity or 1) .. ").", "positive")
		else
			rebuildDerivedViews()
		end

		syncEventRegistration()
		markDirty()
		return true
	end

	-----------------------------------------------------------------------------------------------
	-- Public API
	-----------------------------------------------------------------------------------------------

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

	function AHCancelEngine.RefreshOwned()
		local ah = _G.C_AuctionHouse
		-- Explicit refresh resets scan queue & cached verdicts cleanly
		S.scanGeneration = (S.scanGeneration or 0) + 1
		clearActiveQueryTimer()
		S.activeQuery = nil
		S.scanning = false
		S.paused = false
		S.scanStatus = "idle"
		S.scanQueue = {}
		S.scanQueuedSet = {}
		S.scanTotal = 0
		S.scanDone = 0
		S.scanProgress = 0
		S.preservedVerdicts = {}
		S.marketByQuerySig = {}
		clearCancelConfirm()
		releaseChannel()

		if not (ah and type(ah.QueryOwnedAuctions) == "function") then
			return false, "no_api"
		end

		if not isThrottledReady() then
			S.pendingOwnedRefresh = true
			setNotice("Waiting for AH throttle to refresh owned auctions...", "warning")
			syncEventRegistration()
			markDirty()
			return true, "queued_throttle"
		end

		S.pendingOwnedRefresh = false
		local sorts = getSortSpec(false)
		local ok = pcall(ah.QueryOwnedAuctions, sorts)
		if not ok then
			setNotice("Failed to query owned auctions.", "danger")
			markDirty()
			return false, "query_failed"
		end
		setNotice("Refreshing owned auctions...", "info")
		syncEventRegistration()
		markDirty()
		return true, nil
	end

	function AHCancelEngine.StartScan()
		if S.scanning then return true, nil end

		if not S.ownedLoaded then
			S.startScanAfterOwned = true
			local okR, errR = AHCancelEngine.RefreshOwned()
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
		if S.paused and #S.scanQueue > 0 then
			S.paused = false
		else
			S.paused = false
			buildPriorityQueue(false)
		end

		if #S.scanQueue == 0 then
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
		S.scanQueuedSet = {}
		finishScan("idle", reason or "Undercut scan stopped.", "info")
		return true
	end

	function AHCancelEngine.PauseScan()
		if not S.scanning then return false end
		S.scanGeneration = (S.scanGeneration or 0) + 1
		clearActiveQueryTimer()
		if S.activeQuery ~= nil then
			local reQ = S.activeQuery
			S.activeQuery = nil
			table.insert(S.scanQueue, 1, reQ)
			S.scanQueuedSet[reQ.querySig] = true
		end
		finishScan("paused", "Undercut scan paused.", "info")
		return true
	end

	function AHCancelEngine.PromoteItemKey(querySig)
		if type(querySig) ~= "string" or querySig == "" then return false end
		if not S.scanQueuedSet[querySig] then return false end
		for i = 1, #S.scanQueue do
			if S.scanQueue[i].querySig == querySig then
				if i == 1 then return true end
				local entry = table.remove(S.scanQueue, i)
				entry.tier = 1
				table.insert(S.scanQueue, 1, entry)
				return true
			end
		end
		return false
	end

	function AHCancelEngine.SelectAuction(auctionID, immediate)
		local aid = safeInt(auctionID)
		local row = aid and S.rowsByAuctionID[aid] or nil
		if not row then return false end
		S.selectedAuctionID = row.auctionID
		S.selectedRow = row
		if (S.scanning or S.paused) and (not row.liveScanned) and row.queryKeySig then
			AHCancelEngine.PromoteItemKey(row.queryKeySig)
		end
		markDirty(immediate == true)
		return true
	end

	function AHCancelEngine.RequestCancel(auctionID, confirmedCost)
		local aid = safeInt(auctionID)
		local row = aid and S.rowsByAuctionID[aid] or nil
		if not row or row.isSold then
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
				confirmRec.expireCb = onExpire
				if _G.C_Timer and type(_G.C_Timer.NewTimer) == "function" then
					S.cancelConfirmTimer = _G.C_Timer.NewTimer(CONFIRM_COST_TTL_SEC, onExpire)
				end
				setNotice("Active bid on auction: click Confirm to cancel (5% fee applies).", "warning")
				markDirty()
				return false, "confirm_cancel_cost", cancelCost
			end
		end

		if not isThrottledReady() then
			setNotice("Auction House throttled — wait a moment before canceling.", "warning")
			markDirty()
			return false, "throttled"
		end

		if S.cancelConfirm and S.cancelConfirm.auctionID == aid then
			clearCancelConfirm()
		end

		-- Optimistic 0ms cancel
		local pendRec = {
			at = nowMono(),
			row = row,
			auctionID = aid,
		}
		local function onRollbackTimeout()
			if S.pendingCancel[aid] == pendRec then
				rollbackPendingCancel(aid, "Cancel timed out — restored auction row.")
			end
		end
		pendRec.rollbackCb = onRollbackTimeout
		if _G.C_Timer and type(_G.C_Timer.NewTimer) == "function" then
			pendRec.timer = _G.C_Timer.NewTimer(CANCEL_ROLLBACK_SEC, onRollbackTimeout)
		end

		S.pendingCancel[aid] = pendRec
		row.pendingCancel = true
		updateRowIncremental(row)
		syncSelectionAfterUpdate()
		syncEventRegistration()

		local okCall = pcall(ah.CancelAuction, aid)
		if not okCall then
			rollbackPendingCancel(aid, "CancelAuction failed — restored auction row.")
			return false, "cancel_error"
		end

		setNotice("Canceling " .. tostring(row.name or "auction") .. "...", "info")
		markDirty()
		return true, nil
	end

	function AHCancelEngine.CancelNext()
		local target = S.undercutQueue[1]
		if not target then
			return false, "queue_empty"
		end
		return AHCancelEngine.RequestCancel(target.auctionID)
	end

	function AHCancelEngine.SetFilter(key)
		local k = VALID_FILTERS[key] and key or "all"
		if S.filter == k then return false end
		S.filter = k
		rebuildFilteredOnly()
		markDirty()
		return true
	end

	function AHCancelEngine.SetSearchText(txt)
		local s = (readable(txt) and type(txt) == "string") and txt or ""
		if S.searchText == s then return false end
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
		for aid, rec in pairs(S.pendingCancel) do
			cancelTimerObj(rec.timer)
			S.pendingCancel[aid] = nil
		end
		S.activeQuery = nil
		S.scanning = false
		S.paused = false
		S.scanStatus = "idle"
		S.waitingThrottleReady = false
		S.pendingOwnedRefresh = false
		S.startScanAfterOwned = false
		S.scanQueue = {}
		S.scanQueuedSet = {}
		S.scanTotal = 0
		S.scanDone = 0
		S.scanProgress = 0
		S.ownedRows = {}
		S.activeSortedRows = {}
		S.filteredRows = {}
		S.undercutQueue = {}
		S.rowsByAuctionID = {}
		S.rowsByItemKey = {}
		S.rowsByQueryKey = {}
		S.marketByQuerySig = {}
		S.preservedVerdicts = {}
		S.recentlyCanceledIDs = {}
		S.ownAltLabelCache = {}
		S.sellKeyCache = {}
		S.sellKeyCacheCount = 0
		S.parsedSearchRaw = ""
		S.parsedSearchNeedle = ""
		S.parsedSearchExact = nil
		S.selectedAuctionID = nil
		S.selectedRow = nil
		S.ownedLoaded = false
		S.options.oneClickRowCancel = false
		S.counts = makeEmptyCounts()
		S.totals = makeEmptyTotals()
		S.notice = nil
		S.noticeKind = "info"
		releaseChannel()
		flushUndercutMarketCache()
		syncEventRegistration()
		markDirty()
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
			ingestOwnedAuctions()
			syncEventRegistration()
			if S.startScanAfterOwned then
				S.startScanAfterOwned = false
				AHCancelEngine.StartScan()
			else
				markDirty()
			end
			return true
		elseif event == "AUCTION_CANCELED" then
			return handleAuctionCanceled(arg1)
		elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
			return handleSearchPayload(true, arg1)
		elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
			return handleSearchPayload(false, arg1)
		elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
			if S.pendingOwnedRefresh then
				AHCancelEngine.RefreshOwned()
				return true
			end
			if S.waitingThrottleReady and S.scanning and S.activeQuery then
				S.waitingThrottleReady = false
				sendActiveQuery(S.activeQuery)
				return true
			end
			return false
		elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
			if S.scanning and S.activeQuery then
				local q = S.activeQuery
				clearActiveQueryTimer()
				q.throttleRetries = (q.throttleRetries or 0) + 1
				if q.throttleRetries <= 2 then
					armThrottleRetry(q, "AH throttled — retrying item " .. tostring(q.itemID) .. "...")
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
					armThrottleRetry(q, "AH search error — retrying item " .. tostring(q.itemID) .. "...")
				else
					markQueryRowsTerminal(q.querySig, "error")
					setNotice("Search failed for item " .. tostring(q.itemID) .. " — continuing.", "warning")
					advanceAfterActiveQuery()
				end
				return true
			end
			return false
		elseif event == "UI_ERROR_MESSAGE" then
			local msg = (readable(arg2) and type(arg2) == "string") and arg2
				or ((readable(arg1) and type(arg1) == "string") and arg1 or nil)
			if next(S.pendingCancel) ~= nil then
				-- Roll back most recent pending cancel on UI error
				local latestID, latestAt = nil, -1
				for aid, rec in pairs(S.pendingCancel) do
					if (rec.at or 0) >= latestAt then
						latestAt = rec.at or 0
						latestID = aid
					end
				end
				if latestID ~= nil then
					rollbackPendingCancel(latestID, msg or "Auction cancel failed.")
					return true
				end
			elseif S.scanning and S.activeQuery then
				local lowMsg = type(msg) == "string" and msg:lower() or ""
				if lowMsg:find("auction", 1, true) or lowMsg:find("throttl", 1, true) then
					local q = S.activeQuery
					clearActiveQueryTimer()
					q.throttleRetries = (q.throttleRetries or 0) + 1
					if q.throttleRetries <= 1 then
						armThrottleRetry(q, "AH error (" .. tostring(msg) .. ") — retrying...")
					else
						markQueryRowsTerminal(q.querySig, "error")
						setNotice("AH error (" .. tostring(msg) .. ") — skipped item.", "warning")
						advanceAfterActiveQuery()
					end
					return true
				end
			end
			return false
		elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
			local iid = safeInt(arg1)
			if iid and iid > 0 and #S.ownedRows > 0 then
				local changed = false
				for i = 1, #S.ownedRows do
					local r = S.ownedRows[i]
					if r.itemID == iid then
						local nm, q, ic = resolveItemMetadata(r.itemKey, r.itemLink)
						if nm and nm ~= r.name then
							r.name = nm
							r.searchNameLower = nm:lower()
							changed = true
						end
						if q and q ~= r.quality then r.quality = q; changed = true end
						if ic and ic ~= r.icon then r.icon = ic; changed = true end
					end
				end
				if changed then
					rebuildDerivedViews()
					markDirty()
					return true
				end
			end
			return false
		end
		return false
	end
end)()
