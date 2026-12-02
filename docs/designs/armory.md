# MerchantMaster Armory & Spell-School Optimizer (v2 Design Spec)

* **Author:** JustBenji
* **Status:** Approved for Build
* **Date:** 2026-12-02
* **Clean-Room License Notice:** 100% original MerchantMaster code (`X-License: All Rights Reserved`). Zero code, data tables, or textures copied from GPL (`OneForAll`) or proprietary (`CheapUpgrades`) addons. All static item, suffix, set, and enchant tables are generated cleanly by `tools/build_armory_data.py` from WoW: Forever `1.60.1.71037` DB2 exports and `Data_Recipes.lua`.

---

## 1. Goals & Scope

1. **Responsive 3D Character Paper-Doll & Upgrades Workspace (`Armory`, `/mm armory`, `/mm gear`):**
   - Left Paper-Doll pane (`320px` wide at `mainArea >= 980px`; collapses to `56px` horizontal strip `< 980px`): character/level header, **Spell School selector**, live **Equipped School Total** (`Base SP + Matching School SP`), interactive 3D `PlayerModel` (method-guarded for headless tests) framed by 17 stat slots + greyed Shirt/Tabard + `Reset`, and **clickable Enchant / Armor Kit slot badges** that toggle the table into slot-specific Enchant & Armor Kit recommendations.
   - Right workspace with 4 segmented tabs: `Upgrades` | `Cheap AH` | `BiS & Sets` | `Wishlist`, plus `Scan AH` (isolated equipment browse), `Last Scan` indicator, `Cols` customizer popover, `All Slots` / active slot pill, `Level [min]-[max]` + `My Lvl` / `All`, `Source` filter, `Upgrades Only` & `Usable` toggles, and mode-specific controls (`Max Price` on `Cheap AH`; `Items | Gear Sets` on `BiS & Sets`; `Clear` on `Wishlist`).
2. **Explicit Spell-School Component Math:**
   - Breaks out `Base SP`, `Matching School SP`, `Total Power = Base SP + School SP`, `+/- Delta vs. Equipped`, and `Gold / Pwr` ROI for `Shadow`, `Fire`, `Frost`, `Arcane`, `Nature`, `Holy`, `Healing`, `All SP`, plus `Melee`, `Ranged`, and `Tank`.
   - Exposes off-school traps via `Other Schools` (e.g., `Felcloth Boots` with `+17 Fire SP` yields `Base SP = 0`, `Shadow = 0`, `Total = 0`, `Other Schools = +17 Fire`).
   - Handles `Unique-Equipped` dual slots (`Ring` / `Trinket`) and `2H` vs `1H + Off-Hand` comparisons, plus enchant-loss notices when replacing an enchanted slot.
3. **Incremental Minimum-Price Variant Catalog (`MerchantMasterDB.armoryMinPrices`):**
   - Grows across every Equipment Browse, Full Market Browse, and passive `REPLICATE_ITEM_LIST_UPDATE` scan.
   - Keys by `econKey` -> `variantKey` (`tostring(itemID)` or `"itemID:itemLevel:suffixID"`), storing ONLY `<minCopper>:<seenSeq>:<dayNum>` (zero quantities, zero lots, zero sellers), resolving `(itemID, itemLevel, suffixID)` deterministically across Browse and Replicate links, grouping by base `itemID` in memory (`Similar Variants`), marking unseen stale keys via `seenSeq < completeSeq`, and pruning keys older than `14` days.
4. **Crafted Gear, `1/N Roll` Random-Suffix Crafts & Merchant's Favor (`camp`):**
   - Joins all `1,344` equippable recipes in `ns.RECIPES` (iterated with `pairs()` due to `t.mpOnly` gaps), `ns.ITEM_BOP`, `Pricing.lua` live reagent craft costs (`ns.BeginEval`/`ns.EndEval`), `ns.BuildCrateRows({ bestOnly = true })` (`local _, bestCrate = ...`) Favor valuation, and expected `1/N Roll` craft projections for all `17` random-suffix crafts (`Green Lens [10504]`, `Wild Leather Cloak [8215]`, `Floppy Goggles [280310]`, etc.).
5. **Forever Gear Sets, Enchants / Armor Kits & BiS Discovery:**
   - Pre-bakes Forever `1.60.1.71037` equippable items (`7,781` items via chunked string tables decoded lazily in `EnsureLoaded()` to stay under Lua 5.1 constant limits and preserve boot speed), DB2 `RandPropPoints` + `ItemBonus` suffix stats, `ItemSet` + `ItemSetSpell` sets, and `SpellItemEnchantment` permanent enchants/kits.

---

## 2. Frozen Cross-Module Interfaces

### Module 1: `tools/build_armory_data.py` & `ArmoryData.lua` (`ns.ArmoryData`)
- Fetches/caches from `wago.tools/db2/<Table>/csv?build=1.60.1.71037` via `tools/enrich_cast_times.py` (`DEFAULT_BUILD`, `default_cache_dir`, `fetch_or_load_csv`): `RandPropPoints`, `ItemXBonusTree`, `ItemBonusTreeNode`, `ItemBonus`, `ItemNameDescription`; reads existing cached `Item`, `ItemSparse`, `ItemSet`, `ItemSetSpell`, `SpellItemEnchantment`, `SpellEffect`, `SpellEquippedItems`, `SpellName`, `Spell`. Reuses `tools/audit_catalog_blizzard.py` (`parse_data_recipes`) and `tools/build_de_catalog.py` (`INVENTORY_TYPE_TO_EQUIPLOC`).
- `--check` validates `10025` (`int=10, shadow=24`), `10504` (`sta=10`, suffix count `10`, `14340` -> `shadow=34`), `8215` (suffix count `41`, `14340` -> `shadow=17`), `14136` (`int=12, shadow=40, frost=40`), `18407` (`sta=9, shadow=33`), `253981` (`sta=12, shadow=14`), and `280310` (suffix count `24`, includes `14340`).
- Public methods on `ns.ArmoryData`:
  - `EnsureLoaded()`
  - `GetItem(itemID)` -> `{ id, name, reqLv, ilvl, q, cid, sub, equipLoc, bop, allowClass, icon, setID, profSkill, profReq, stats }`
  - `GetAllItems()` -> `[itemID] = itemRecord`
  - `GetSuffixName(suffixID)` -> string or `nil`
  - `GetSuffixStats(itemID, suffixID, overrideIlvl)` -> stats table or `nil`
  - `GetCraftSuffixPool(itemID)` -> `{ count = N, suffixes = { { suffixID, bonusListID, stats }, ... } }` or `nil`
  - `BuildLink(itemID, itemLevel, suffixID)` -> itemString
  - `ResolveSuffixFromLink(link)` -> `itemID, itemLevel, suffixID`
  - `GetSets()` -> map `[setID] = setRecord`
  - `GetSetForItem(itemID)` -> setRecord or `nil`
  - `GetEnchantsForSlot(equipLoc, classID, subClassID)` -> list of enchant/kit records
  - `GetEnchantByID(enchantID)` -> enchant record or `nil`

### Module 2: `ArmoryDB.lua` (`ns.ArmoryDB`)
- Public methods:
  - `Init(db)`
  - `MakeKey(itemID, itemLevel, suffixID)` / `ParseKey(key)` / `KeyFromLink(link)`
  - `BeginScanSession(econKey)` / `IngestBrowseBatch(batchRows, econKey)` / `FinishBrowseScan(econKey, isPartial)`
  - `IngestReplicateRow(link, buyout, _owner, econKey)`
  - `InstallPassiveReplicateListener()` (`debugprofilestop()` `<= 1.5 ms/frame`, `issecretvalue` guarded, `AUCTION_HOUSE_CLOSED` cleanup)
  - `GetPrice(variantKey, econKey)` -> `copper, isLive, seenSeq, dayNum`
  - `GetAllPrices(econKey)` -> `[variantKey] = { key, itemID, itemLevel, suffixID, price, isLive, seenSeq, dayNum }`
  - `GetVariants(itemID, econKey)` -> list `{ key, itemID, itemLevel, suffixID, price, isLive }`
  - `GetStatsSummary(econKey)` -> `{ totalVariants, uniqueItems, lastScanAt, isPartial, completeSeq }`
  - `PruneStale(econKey, maxAgeDays)`
  - `IsWishlisted(key, charKey)` / `ToggleWishlist(key, charKey)` / `ClearWishlist(charKey)` / `GetWishlist(charKey)`
  - `RegisterOnChange(fn)`

### Module 3: `ArmoryEngine.lua` (`ns.ArmoryEngine`)
- Public constants & methods:
  - `SCHOOLS` (ordered table `{ key, label, short }`)
  - `GetDefaultSchool(classFile)`
  - `ComputeSchoolPower(stats, schoolKey)` -> `{ basePower, schoolPower, totalPower, otherSchoolsText }`
  - `ParseItemStats(link, itemID, suffixID, overrideIlvl)` -> `{ stats, spellPen, armor, dps }` (static DB2 first; guarded live tooltip/stats fallback; strips `:enchantID:` when inspecting worn items)
  - `ReadEquippedGear(schoolKey)` -> `{ totalBase, totalSchool, totalPower, slots = { [slotID] = ... } }`
  - `ComputeSlotDelta(equipLoc, candTotal, equippedState, candidateItemID)` -> `{ delta, targetSlotID, replacedName, enchantLoss }`
  - `BuildCatalog(ctx)` -> list of unified candidate rows (`kind = "ah" | "crafted" | "craft_roll" | "favor" | "db_item"`, with `basePower`, `schoolPower`, `totalPower`, `delta`, `costCopper`, `costSource`, `costPerPower`, `favorCost`, `estFavorGold`, `craftCost`, `rollChanceText`, `ahPrice`, `otherSchoolsText`, `setID`, `substatsText`, etc.)
  - `FilterAndSort(catalogRows, filterOpts, sortOpts)` -> filtered, sorted row array + summary stats
  - `BuildSetRows(schoolKey, equippedState, ctx)` -> Forever `ItemSet` rows with piece power/cost & bonus descriptions
  - `BuildEnchantRows(slotID, schoolKey, equippedState, ctx)` -> permanent enchants & armor kits with power/delta/cost

### Module 4: `UI_Armory.lua` & `UI_Theme.lua` (`ns.ArmoryUI`, `"table_armory"`)
- Provider contract: `{ Create, Refresh, Layout, GetSidebarControls, CloseModals }`, registered via `_G.MerchantMasterAPI.RegisterArmory(ns.ArmoryUI)`.
- Registers `table_armory` in `Theme.CURRENCY_SECTIONS` (`UI_Theme.lua`).
- Responsive `< 980px` / `>= 980px` Paper-Doll + `PlayerModel` + Enchant badge mode + 4 sub-tabs (`Upgrades`, `Cheap AH`, `BiS & Sets`, `Wishlist`) + lazy combat-safe `Cols` popover + `Buy AH` / `View Recipe` actions.

### Module 5: Host Wiring & Verification (`MerchantMaster.toc`, `MarketScan.lua`, `MerchantMaster.lua`, Tests)
- `MerchantMaster.toc`: `47 -> 51` Lua files (`ArmoryData.lua`, `ArmoryDB.lua`, `ArmoryEngine.lua`, `UI_Armory.lua`).
- `MarketScan.lua`: `StartArmoryEquipmentScan()`, isolated `armoryEquipmentOnly` scan state, batch ingestion for all scans, `FinishBrowseScan` before `app.refresh()` and in `cancelMarketScan`.
- `MerchantMaster.lua`: `armory` tab registration, `/mm armory` + `/mm gear`, `RegisterArmory`, `PLAYER_EQUIPMENT_CHANGED`, price listener, `tabUsesGlobalProfFilters` exclusion, and updated 20-button custom-skin geometry (`customSectionY = { -67, -163, -271, -349, -397, -460 }`, `customNavY` 20 entries ending at `-475`, `basketNav` `y = -143`).
- `tests/catalog_counts.lua`, `tests/test_fable_apple_hig.lua`, `tests/test_warcraft_skins.lua`, `tests/test_armory.lua`, `tools/run_all_checks.py`.
