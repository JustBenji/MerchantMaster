# MerchantMaster Equipment Flipper

*   **Author:** JustBenji
*   **Status:** Approved for Build
*   **Date:** 2026-12-14

--------------------------------------------------------------------------------

## Overview

MerchantMaster Equipment Flipper is a standalone, clean-room Auction House (AH) Bind-on-Equip (BoE) gear pricing and flipping workspace inside MerchantMaster for WoW: Forever. It helps players identify profitable BoE equipment flips across level brackets, armor and weapon categories, and random item suffixes without third-party addons or using pooled base-item prices as suffix sell estimates.

MerchantMaster already provides character upgrade scoring in Armory (`ArmoryData`, `ArmoryDB`, `ArmoryEngine`, `UI_Armory`), commodity and item deal hunting in Sniper (`SniperEngine`, `UI_Sniper`), and personal ledger accounting in Analytics (`Analytics/Store`, `Analytics/Capture`). Equipment Flipper combines these local stores with a compact 21-day per-variant price history store, a 4-tier Average Sell Price hierarchy, WoW: Forever per-relist deposit-burn screening using Deposit-to-Margin Ratio (DMR), and a `"Test the Market"` experiment tracker that calibrates future price estimates from realized sales.

## The Problem

BoE equipment flipping on WoW: Forever breaks down for players because of four structural blindspots:

1.  **Pooled Base-Item Pricing Hides Suffix Value:** External AH snapshot APIs group all random-suffix variants under one base item ID. High-demand caster, healing, and physical suffixes (`of Shadow Wrath`, `of Fiery Wrath`, `of Magic`, `of the Channeler`, `of Power`, `of the Tiger`) trade at a wide premium over base-item averages, while low-demand suffixes (`of the Boar`, `of Spirit`) sit near NPC vendor value. Pricing flips from a bare base item ID either misses undervalued suffixes or overpays for junk suffixes.
2.  **No Macro View of Best Net Margins:** Browsing individual auction pages gives no aggregate summary showing which level brackets, equipment categories, or random suffixes currently offer the highest net profit, lowest deposit drag, and lowest trap share.
3.  **Hidden Deposit Traps Erode Profit:** On WoW: Forever, AH deposits scale with NPC vendor sell price (`5%` per 2h at faction houses: `5%` for 2h, `20%` for 8h, `60%` for 24h; `25%` per 2h at neutral Blackwater houses: `25%` / `100%` / `300%`, with a 1s = `100` copper floor). High-vendor-sell green weapons and shields with slow suffixes burn more gold in repeated relisting deposits than the entire profit margin.
4.  **Thin Markets Lack Structured Price Discovery:** Many useful suffix variants appear only once or twice a week. Traders either skip them blindly or relist them repeatedly without tracking cumulative deposit spend, stop-loss limits, or realized outcomes.

## Proposed Solution

Add a dedicated **Equipment Flipper** workspace (`equip_flipper` tab, accessible via a shared Sniper Workspace Bar across `UI_Sniper` and `UI_EquipFlipper`, a quick-jump `"Flipper"` button in `UI_Armory`, and `/mm flip` slash commands) backed by a 21-day variant history extension in `ArmoryDB`, a clean-room pricing and risk engine (`EquipFlipperEngine`), and a 3-sub-view UI (`UI_EquipFlipper`):

*   **Market Overview:** Aggregates all live BoE variants by Level Bracket, Equipment Category, or Extension (Suffix) with 1-click drill-down into filtered opportunities.
*   **Flip Opportunities:** Resolves an Average Sell Price for every active variant across 4 explicit confidence tiers, scores buyer breadth by reusing `ArmoryEngine`'s wearability and school-power rules, filters out Deposit Traps (`DMR > 0.35`) and crafted gluts, and hands off live verification/buying to the protected click-only AH flow.
*   **Market Tests:** Persists thin-market `"Test the Market"` positions with buy cost, target price, max-relist stop-loss cap, deposit budget, and automatic reconciliation against personal `Analytics/Store` `AH_POST`, `AH_SELL`, `AH_EXPIRE`, and `AH_CANCEL` events so settled sales calibrate future Tier 1 pricing.

## Goals

*   **Macro Visibility with 1-Click Drill-Down:** Group active BoE variants across 6 Level Brackets (`1-19`, `20-29`, `30-39`, `40-49`, `50-59`, `60`), 9 Equipment Categories (`Cloth`, `Leather`, `Mail`, `Plate`, `Jewelry/Cloak/Held`, `1H Weapon`, `2H Weapon`, `Shield`, `Ranged/Wand`), and all active random Extensions (Suffixes) plus `No Suffix`, displaying active variant count, median ask, average sell price, suffix premium vs base anchor, deposit-trap share, ready flip count, and gold potential.
*   **Backward-Compatible 21-Day Variant History:** Extend `ArmoryDB` with bounded daily variant history (`min`, `count`, plus opportunistic multi-listing `median` and `2nd-cheapest ask` when observed from single-item live AH searches or passive replicate scans) while keeping `armoryMinPrices` byte-identical and frame time `<= 1.5 ms/frame`.
*   **Auditable 4-Tier Average Sell Price Hierarchy:** Price every variant through four explicit tiers (`Personal Realized`, `Variant Ask History`, `Suffix Peer Multiplier`, `Test the Market`), separating realized personal sales from unsold ask history and printing the exact tier, sample counts, and math in every row tooltip.
*   **WoW: Forever Deposit-Burn Protection:** Calculate exact per-relist deposits via `SniperEngine`'s Forever formula and link-verified vendor sell prices, estimate expected relist burn, flag Deposit Traps (`DMR > 0.35`), and hide traps by default.
*   **Closed-Loop Market Test Tracking:** Track `"Test the Market"` flips in `MerchantMasterDB.equipFlipperTests`, preserve suffix metadata on live cancellations and expirations in `Analytics/Capture`, auto-reconcile deposits and realized net profit idempotently, and feed settled tests back into Tier 1 estimates.
*   **Standalone Clean-Room Compliance & Zero Sidebar Cramping:** Keep all 25 existing sidebar navigation buttons and row heights untouched; read zero third-party addon globals; keep `ArmoryData` lazy-decoded at login; emit zero idle `OnUpdate` scripts; and support Apple Dark, Apple Light, and all 5 Warcraft skins.

## Non-Goals

*   **No Automated Purchasing or Posting:** Protected WoW AH APIs (`PlaceBid`, `PostItem`) run strictly synchronously inside an explicit user click. Equipment Flipper never auto-buys, auto-posts, or queues background bids.
*   **No External Snapshot Schema Changes:** `MerchantMaster_Snapshots` continues shipping base-item data only; snapshot liquidity is always labeled `Base-Item Demand` and never presented as suffix-specific volume.
*   **No Third-Party Addon Global Reads:** Equipment Flipper never reads `TSM_API`, `TradeSkillMasterDB`, `Auctionator`, `AucAdvanced`, `Syndicator`, `OneForAllDB`, or `CheapUpgrades` globals, and never copies code or tables from them.
*   **No Character Paper-Doll Duplication:** Comparing gear against worn slots remains owned by Armory (`UI_Armory`); Equipment Flipper provides a cross-link to Armory instead.
*   **No Seller Tracking:** Seller names remain discarded during ingestion and are never stored or displayed.
*   **No Commodity or Consumable Flipping:** Stackable materials remain covered by Gap Sniper, Vendor Sniper, and Realm Market.

## Open Questions

None. Sidebar placement is locked to **Option A** (keeping all 25 sidebar items intact and exposing Equipment Flipper via a 28px Sniper Workspace Bar plus an Armory toolbar quick-jump button), and `"Test the Market"` (`Market Tests`) is locked in v1 scope.

## Critical User Journeys (CUJs)

### CUJ 1: Macro Market Overview and Drill-Down

*   **Given**: The player has scanned the AH at least once via Equipment Browse, Full Market Browse, or passive Replicate so `ArmoryDB` contains variant prices for the active economy.
*   **When**: The player opens **Equipment Flipper** (via the Sniper Workspace Bar, the Armory `"Flipper"` toolbar button, or `/mm flip`), switches Market Overview between `Level Brackets`, `Categories`, and `Extensions`, and clicks a group row such as `40-49`, `Cloth`, or `of Fiery Wrath`.
*   **Then**:
    *   Market Overview displays sortable group metrics: Active Variants, Median Ask, Avg Sell Price, Suffix Premium vs Base Anchor, Trap %, Ready Flips, and Gold Potential.
    *   Clicking a row switches directly to **Flip Opportunities** with that exact Level Bracket, Category, or Suffix filter applied and shows a clearable filter pill.

### CUJ 2: Evaluating Flip Opportunities and Inspecting Pricing Math

*   **Given**: The player is on **Flip Opportunities** with default filters (`Max Buy <= 50g`, `Min Profit >= 1g`, `Min ROI >= 25%`, `Hide Deposit Traps` ON, `Duration = 8h`).
*   **When**: The player hovers over a candidate variant row (such as `Dragon Finger of Frozen Wrath`) and optionally toggles `Hide Deposit Traps` OFF.
*   **Then**:
    *   Each row displays Item + Suffix, Level, Category, Live Ask, Avg Sell Price with a Tier badge (`T1` through `T4`), Demand Score, Base-Item Demand/day, Estimated Deposit Burn, DMR %, Net Profit, and ROI %.
    *   The hover tooltip prints: (a) the exact pricing tier, sample counts, and math (realized sales count, scanned days, live undercut wall when observed, or peer cohort count and multiplier), (b) usable classes and roles derived from `ArmoryEngine`, (c) `Base-Item Demand` explicitly marked as pooled base-item volume, and (d) exact per-relist Forever deposit, expected relists, estimated deposit burn, and DMR.
    *   Toggling `Hide Deposit Traps` OFF reveals filtered high-deposit items (`DMR > 0.35` or uncached `depositUnknown` items) marked with high-contrast badges.

### CUJ 3: Live Equipment Scan and Protected Verify / Buy at the Auction House

*   **Given**: The player is at an Auctioneer with the AH frame open and selects a profitable opportunity row.
*   **When**: The player clicks `Scan Equipment AH` to refresh variant prices, then clicks `Verify / Buy` on an opportunity row.
*   **Then**:
    *   `Scan Equipment AH` runs `StartArmoryEquipmentScan`, updating both `armoryMinPrices` and `armoryVariantHist` without blocking combat or leaving idle scripts.
    *   Clicking `Verify / Buy` synchronously verifies combat lockdown and AH visibility. When the standalone `MM Buy` tab (`AHBuyEngine`) is active, it selects the exact `(itemID, itemLevel, itemSuffix)` key for live lot inspection and manual buyout; otherwise it opens the standard AH Buy view via `app.searchAH` pre-filtered by the exact suffixed item name text (which does not filter by `itemLevel`) so the player verifies the lowest listing and clicks Buyout manually.
    *   Single-item AH search results received during verification also feed exact 2nd-cheapest ask (`secondC`) and listing median (`medC`) passively into `ArmoryDB`.
    *   Away from an Auctioneer, a non-blocking warning toast displays `"Open the Auction House to verify & buy"`. No protected purchase API is ever triggered automatically.

### CUJ 4: Running and Auto-Reconciling a "Test the Market" Position

*   **Given**: A thin-market variant lands in Tier 4 (`Test the Market`), or the player chooses to run a tracked test on any Tier 1-3 opportunity.
*   **When**: The player clicks `Test` on the row, reviews the prefilled buy cost, target price, max-relist stop-loss cap, and deposit burn budget, confirms creation, later posts/relists/cancels/sells the item on the AH, and opens **Market Tests**.
*   **Then**:
    *   The test is saved under `MerchantMasterDB.equipFlipperTests` for the active economy with status `Active`.
    *   When **Market Tests** opens or personal AH ledger versions advance, auto-reconciliation reads personal `AH_POST`, `AH_EXPIRE`, `AH_CANCEL`, and `AH_SELL` events from `Analytics/Store` idempotently (matching by `auctionID` first, then FIFO oldest active test for `(itemID, canonicalSuffixName)`).
    *   Reaching `maxRelists` or `depositBudget` raises a high-contrast `STOP-LOSS` badge advising the player to cut price or exit via vendor/disenchant.
    *   When `AH_SELL` settles the position, status switches to `Sold`, exact net realized profit is computed after AH cut and total deposit spent, and the settled sale calibrates future Tier 1 pricing for that variant.

### CUJ 5: Cross-Workspace Handoff and Visual Parity

*   **Given**: The player uses Apple Dark, Apple Light, or any of the 5 Warcraft skins (`human`, `night_elf`, `orc`, `undead`, `goblin`) and customizes currency formats in Console -> Currency.
*   **When**: The player switches themes, switches across the Sniper Workspace Bar (`Gap | Vendor | Disenchant | Equipment Flipper`), clicks `"Flipper"` from Armory, or opens `Deep Analysis` / `Armory` from a Flipper row.
*   **Then**:
    *   All text, badges, KPI cards, and table rows keep contrast `>= 4.5:1` (text) and `>= 3.0:1` (badges/controls), show zero flat 1px top highlight textures, and obey the `table_equip_flipper` currency format section.
    *   Cross-links jump directly to `Deep Analysis` (base item price/demand history) or `Armory` (filtered to the item name) without double-refreshing.

## Technical Plan (Architecture)

### High-Level Component Architecture

Equipment Flipper introduces two new modules (`EquipFlipperEngine.lua` and `UI_EquipFlipper.lua`) and makes tightly bounded extensions to `ArmoryDB.lua`, `ArmoryData.lua`, `Analytics/Capture.lua`, `SniperEngine.lua`, `UI_Sniper.lua`, `UI_Armory.lua`, `UI_Theme.lua`, and `MerchantMaster.lua`, while leaving `ArmoryEngine.lua`, `Analytics/Store.lua`, `MarketScan.lua`, and `AHBuyEngine.lua` unmodified:

```text
  [Equipment Browse]   [Full Market Browse]   [Single-Item Live Search / Passive Replicate]
          \                     |                                  /
           +--------------------+---------------------------------+
                                v
                     +---------------------+
                     |     ArmoryDB.lua    |
                     +---------------------+
                     | armoryMinPrices     |  (unchanged "<copper>:<seq>:<day>")
                     | armoryVariantHist   |  (new bounded 21d daily variant history)
                     +----------+----------+
                                |
      +-------------------------+-------------------------+
      |                         |                         |
      v                         v                         v
+------------+       +--------------------+     +-----------------------+
| ArmoryData |       | Analytics/Store &  |     | Pricing / Calculators |
| &          |       | Capture (personal  |     | & SniperEngine        |
| ArmoryEng  |       | AH_POST/SELL/      |     | (Base-Item Demand,    |
| (items,    |       | EXPIRE/CANCEL with |     | link-verified vendor  |
| suffixes,  |       | suffix metadata)   |     | sell, Forever deposit)|
| wearable,  |       +---------+----------+     +-----------+-----------+
| school pwr)|                 |                            |
+-----+------+                 |                            |
      +------------------------+----------------------------+
                               v
                  +-------------------------+
                  |  EquipFlipperEngine.lua |
                  +-------------------------+
                  | - Effective-Lvl & Cat   |
                  | - 4-Tier Avg Sell Math  |
                  | - Acyclic Demand & DMR  |
                  | - Crafted Glut (1/N)    |
                  | - Market Test Reconciler|
                  +------------+------------+
                               |
                               v
                  +-------------------------+
                  |    UI_EquipFlipper.lua  |
                  +-------------------------+
                  | [Sniper Workspace Bar]  |
                  | 1. Market Overview      |
                  | 2. Flip Opportunities   |
                  | 3. Market Tests         |
                  +-----+-------------+-----+
                        |             |
        (Protected Click|             |(Cross-Links)
         Verify / Buy)  v             v
            +------------------+  +------------------------+
            | AHBuyEngine /    |  | UI_Armory &            |
            | app.searchAH     |  | Deep Analysis          |
            +------------------+  +------------------------+
```

### Glossary & Host Contracts

| Term / Subsystem | Definition & Contract | Source Reference |
|---|---|---|
| **BoE / BoP** | Bind-on-Equip (tradeable on AH) vs Bind-on-Pickup (soulbound, excluded from flipping). | [ArmoryData.lua](../../ArmoryData.lua) |
| **WoW: Forever** | Custom Classic ruleset featuring unified crit/hit/haste ratings, custom suffixes (`of Magic`, `of the Channeler`, `of the Prophet`, `of the Elder`), and `5%/20%/60%` faction (`25%/100%/300%` neutral) AH deposits. | [armory.md](armory.md), [SniperEngine.lua](../../SniperEngine.lua) |
| **Currency Scale** | All internal prices are integer copper: `1g = 100s = 10,000 copper`; `1s = 100 copper`. | [Pricing.lua](../../Pricing.lua) |
| **DMR** | Deposit-to-Margin Ratio: `expDepositBurn / grossMargin`. Values `> 0.35` flag a Deposit Trap. | [EquipFlipperEngine.lua](../../EquipFlipperEngine.lua) |
| **`econKey`** | Active AH economy identifier (`"<Ruleset>-<House>"`, e.g. `"Normal-Horde"`, `"Normal-Blackwater"`). Neutral Blackwater houses carry 5x deposits and 15% AH cut. | [Pricing.lua](../../Pricing.lua) |
| **`variantKey`** | Variant identifier in `ArmoryDB`: bare `"<itemID>"` when `itemLevel` equals base and `suffixID == 0`, else `"<itemID>:<itemLevel>:<suffixID>"` (`itemLevel = 0` denotes base DB2 item level). | [ArmoryDB.lua](../../ArmoryDB.lua) |
| **AH Scan Modes** | **Equipment Browse** (`StartArmoryEquipmentScan`) and **Full Market Browse** use `C_AuctionHouse.SendBrowseQuery` (1 aggregate `{minPrice, totalQuantity}` row per `itemKey`). **Single-Item Live Search** (`ITEM_SEARCH_RESULTS_UPDATED` during `Verify / Buy` or `AHBuyEngine`) and **Passive Replicate** (`REPLICATE_ITEM_LIST_UPDATE` when triggered externally) expose individual listing prices (`secondC`, `medC`). | [MarketScan.lua](../../MarketScan.lua), [ArmoryDB.lua](../../ArmoryDB.lua) |
| **Base-Item Demand** | Pooled daily sales velocity and listed quantity for a base `itemID` across all suffixes, read from `Pricing.lua` / `MerchantMaster_Snapshots`. Always labeled as base-item pooled demand. | [Pricing.lua](../../Pricing.lua) |
| **Secret-Value Guards** | WoW 16001+ runtime checks (`issecretvalue` / `issecrettable`) preventing tainted/secret API values from throwing Lua comparison or arithmetic errors. | [ArmoryDB.lua](../../ArmoryDB.lua) |
| **Core Host Systems** | `ArmoryEngine` (wearability & school power), `Calculators` (recipe-by-output index, craft cost, money parsing), `SniperEngine` (Forever deposits & link-verified vendor sell), `Analytics/Store` & `Capture` (personal AH ledger), `AHBuyEngine` (standalone `MM Buy` tab), `AHChannel` (shared AH query lease), `UI_Theme` (Apple/Baron palettes, `NineApple` chrome, currency sections). | [armory.md](armory.md), [UI_Theme.lua](../../UI_Theme.lua) |
| **WoW Addon Platform** | `SavedVariables` (persisted Lua tables written across `/reload`), `TOC` (load-order manifest; zero `OptionalDeps`), `OnUpdate` (per-frame script, must be `0` while idle), `InCombatLockdown()` (blocks protected actions during combat), `OP_SETGLOBAL == 0` (Lua 5.1 bytecode check banning accidental global variable writes). | [MerchantMaster.toc](../../MerchantMaster.toc) |

### Variant History Store (`ArmoryDB`)

To preserve backward compatibility with Armory and existing SavedVariables, `MerchantMasterDB.armoryMinPrices[econKey][variantKey]` remains untouched (`"<copper>:<seenSeq>:<dayNum>"`). A sibling table `MerchantMasterDB.armoryVariantHist[econKey][variantKey]` stores up to 21 daily observations per variant, bounded to `10,000` variant keys per economy:

*   **Browse-Native Storage vs Multi-Listing Depth:** Because MerchantMaster runs standalone without calling `C_AuctionHouse.ReplicateItems()`, browse scans record only `(day, minC, count)` with `medC = 0` and `secondC = 0` (never duplicating `minC` into `medC` or fabricating `secondC` from aggregate `totalQuantity >= 2`).
*   **Opportunistic Multi-Listing Capture:** `ArmoryDB`'s existing AH event frame passively listens to `ITEM_SEARCH_RESULTS_UPDATED` (already emitted whenever the player clicks `Verify / Buy`, uses `MM Buy`, or inspects an equipment item at the AH) as well as passive `REPLICATE_ITEM_LIST_UPDATE`. When `>= 2` distinct individual auction listings are observed for a trackable equipment variant, `ArmoryDB` records the real `secondC` (2nd-cheapest distinct listing) and multi-listing `medC` alongside a scan-provenance flag bit so same-day merges never overwrite multi-listing depth with a single aggregate browse price.
*   **Bounded Eviction & Rollback:** Deferred chunked pruning runs within the `1.5 ms/frame` budget using `O(N)` 22-day bucketed eviction (zero `table.sort` frame spikes). Async commits retain previous history sentinels so combat or AH closure rolls back without corrupting stored entries.

### Macro Market Grouping Taxonomy

Every trackable BoE variant (`itemRec` in `ArmoryData`, `bop == false`, `q >= 1`, non-cosmetic slot, excluding non-combat weapon tools and Fishing Poles) maps deterministically along three axes:

#### Axis A: Level Brackets (by `ArmoryEngine.GetEffectiveReqLevel(itemRec)`)

Using `GetEffectiveReqLevel` (which derives `clamp(ilvl - 5, 1, 60)` when `reqLv == 0`) ensures high-level zero-requirement BoE items (such as Engineering goggles like `Green Lens`) bucket accurately instead of collapsing into `1-19`.

| Bracket Key | Label | Effective Level Rule |
|---|---|---|
| `1_19` | `1-19` | `effLv <= 19` |
| `20_29` | `20-29` | `20 <= effLv <= 29` |
| `30_39` | `30-39` | `30 <= effLv <= 39` |
| `40_49` | `40-49` | `40 <= effLv <= 49` |
| `50_59` | `50-59` | `50 <= effLv <= 59` |
| `60` | `60` | `effLv >= 60` |

#### Axis B: Equipment Categories (by Item Class, Subclass, and Equip Slot)

| Category Key | Label | Mapping Rule |
|---|---|---|
| `jewelry` | `Jewelry/Cloak/Held` | Neck, Finger, Trinket, Cloak, or Held-in-Off-Hand slots |
| `shield` | `Shield` | Shield slot or Armor/Shield subclass |
| `ranged` | `Ranged/Wand` | Ranged, Wand, Thrown, or Relic slots |
| `weapon_2h` | `2H Weapon` | Two-Hand weapons (excluding Misc tools and Fishing Poles) |
| `weapon_1h` | `1H Weapon` | One-Hand / Main-Hand / Off-Hand weapons (excluding Misc tools) |
| `cloth` | `Cloth` | Cloth armor not matched above |
| `leather` | `Leather` | Leather armor |
| `mail` | `Mail` | Mail armor |
| `plate` | `Plate` | Plate armor |

Cosmetic/non-flippable slots (Bags, Shirts, Tabards, Ammo, Quivers), `bop == true` items, poor quality (`q == 0`), non-combat weapon tools/Fishing Poles, and misc/cosmetic armor subclasses are excluded.

#### Axis C: Extensions (Suffixes)

| Extension Key | Label | Grouping Rule |
|---|---|---|
| `no_suffix` | `No Suffix` | Items with `suffixID == 0` (fixed-stat BoEs) |
| `<canonicalSuffixName>` | Suffix display name (e.g. `of Shadow Wrath`, `of Magic`, `of the Channeler`) | Grouped by canonical `ArmoryData.GetSuffixName(suffixID)` so duplicate DB2 suffix IDs sharing a name aggregate into one overview row while preserving exact `suffixID` on every opportunity row; DB2 debug entries are excluded |

#### Overview Group Metrics

For each Bracket, Category, or Extension row:

*   **Active Variants (`activeVariants`):** Count of live-priced variants (`isLive == true`) in the group for the active economy.
*   **Median Ask:** Median live `minC` across active variants in the group.
*   **Avg Sell Price:** Median resolved `avgSellCopper` across active Tier 1-3 variants in the group. Strictly numeric; displays `"-"` (sorted last) when all variants in the group are Tier 4 (with Tier 4 count shown in the row tooltip).
*   **Suffix Premium:** Median ratio `avgSellCopper / baseAnchorCopper` across suffixed Tier 1-3 variants in the group (`1.0x` for `No Suffix`), where `baseAnchorCopper` follows one shared precedence: (1) `No Suffix` live ask for the base item, else (2) median live ask across other variants of that base item strictly excluding the candidate variant, else (3) `Pricing` base market value.
*   **Trap %:** Share of active variants in the group flagged as Deposit Traps (`DMR > 0.35` or `depositUnknown == true`).
*   **Ready Flips:** Count of active variants passing the flip gate (`priceTier <= 3`, `depositUnknown == false`, `isDepositTrap == false`, `isCraftedGlut == false`, `buyCopper <= maxBuyCopper`, `netProfit >= minProfitCopper`, `roiPct >= minRoiPct`). Toggling `Hide Deposit Traps` OFF in Overview adjusts only whether trapped rows are counted in Ready Flips / Gold Potential.
*   **Gold Potential:** Sum of `netProfit` across Ready Flips in the group (counted at 1 unit per variant key so multiple listings per variant key do not inflate totals).

### Data Joins: Personal Ledger and Base-Item Demand

*   **Personal Realized History (`Analytics/Store` & `Analytics/Capture`):** Reads the last `21` days of personal `AH_SELL`, `AH_EXPIRE`, and `AH_CANCEL` events via `Store.IterDays` (fitting strictly inside `Store.lua`'s 24-day shared `unpackedCache` with zero LRU thrashing) using an in-memory incremental watermark on `Store.ahSalesVersion`. Suffix matching requires exact `itemID` plus canonical suffix name match (never falling back to base-item matching for suffixed items, and requiring a non-empty recorded item name for `No Suffix`). `Analytics/Capture.lua` is updated to preserve `name` and `variant` on live in-AH `AH_CANCEL` and mailbox `AH_EXPIRE`/`AH_CANCEL` rows. Settled `equipFlipperTests` merge into this index, deduplicated by ledger event ID.
*   **Base-Item Demand (`Pricing` / `SnapshotData`):** Reads pooled base-item daily velocity, listed supply, and base market value from `Pricing.lua` / `SniperEngine.GetItemDemand`. Everywhere in the UI and tooltips, this is labeled **`Base-Item Demand`** with a note stating that AH snapshots pool all suffixes of a base item ID together.

### 4-Tier Average Sell Price Hierarchy

Every active variant runs through four ordered confidence tiers that keep realized sales strictly separate from ask-only observations and protect against survivor bias and live seller walls:

1.  **Tier 1 - `Personal Realized` (`T1`):** Requires `personalSoldCount >= 1` realized personal sales of that exact variant (blended with the 21-day trimmed ask median when `>= 3` scanned days exist). When live multi-listing depth shows `>= 3` listings and a lower 2nd-cheapest ask (`liveSecondC`), clamps downward directly to the live wall (`min(rawSell, floor(liveSecondC * 0.98))`) with no artificial floor.
2.  **Tier 2 - `Variant Ask History` (`T2`):** Ask-only estimate requiring either `>= 3` scanned days or `>= 2` scanned days with multi-listing confirmation (`count >= 2` or observed `liveSecondC > liveMinC`). Uses a conservative `0.90x` ask-only haircut on the historical ask median (to offset unsold-ask survivor bias), clamps directly to any live undercut wall, and flags `maxDailyCount == 1` history with a `"Single-Seller Ask"` low-confidence badge against single-seller price baiting.
3.  **Tier 3 - `Suffix Peer Multiplier` (`T3`):** Inferred estimate for suffixed variants lacking Tier 1-2 history when `baseAnchorCopper > 0` and at least `5` peer variants exist (from Tier 1-2 peers or live multi-listing `count >= 2` peers so Days 0-2 cold-start economies still yield peer estimates). Looks up Cohort 1 `(canonicalSuffixName, levelBracket, category)` with `0.85x` inference haircut, falling back to Cohort 2 `(canonicalSuffixName, levelBracket)` with `0.75x` haircut (no cross-bracket Cohort 3 fallback). Peer multiplier is clamped to `[0.20, 12.0]` so junk suffixes are priced down below base value instead of inflated.
4.  **Tier 4 - `Test the Market` (`T4`):** Exploratory mode for thin or unproven variants. Never reports a proven `avgSellCopper`; instead calculates a bounded `testTargetCopper` (capped by the level bracket's 75th-percentile ask), a `maxRelists` stop-loss cap (`0..8`, allowing `0` when a single relist already breaches the 35% DMR gate), and a `depositBudget` so players can launch a controlled Market Test.

Row hover tooltips always display the winning tier, exact sample sizes, competition wall clamps, and arithmetic breakdown.

### Acyclic Demand Score, Buyer Breadth, Crafted Glut & Forever Deposit Math

Evaluation runs in a strict acyclic sequence so Demand and DMR never form a circular dependency:

1.  **Vendor Sell & Exact Per-Relist Deposit:** Queries `SniperEngine`'s link-verified vendor-sell lookup without triggering bulk uncached item-load storms (bounded lazy load runs only for visible or hovered rows). Uncached items flag `depositUnknown` and are excluded from Ready Flips so missing vendor prices never fail open to `0c`. Per-relist deposit uses the exact WoW: Forever duration rate (`5%` at 2h, `20%` at 8h, `60%` at 24h at faction AH; neutral `-Blackwater` economies use neutral deposit and `15%` AH cut rates derived deterministically from the active economy key).
2.  **Average Sell Resolution:** Runs the 4-tier hierarchy above (Tier 1-2 first, building peer tables, then Tier 3-4).
3.  **Crafted Glut Screening:** Reuses MerchantMaster's existing recipe-by-output index and smart craft-cost evaluator (excluding enchants). For random-suffix craftables (such as `Green Lens` `1/10` or `Wild Leather Cloak` `1/41`), multiplies single-craft cost by the suffix pool size (expected `1/N` roll cost) so rare rolled suffixes are not falsely flagged as gluts. Flags Crafted Glut when a recipe exists and either pooled supply is at least `10` or expected craft cost is below `70%` of resolved average sell price.
4.  **Pre-Deposit Demand Score (`0-90` pts -> `expRelists`):**
    *   **Class & Role Breadth (`0-40` pts):** Evaluates all 9 classes for level/armor/weapon wearability (including profession-equippable BoEs such as Engineering goggles by assuming eligible professions) and scores each class's valid combat roles via Armory's school-power math (`+Spell Power` serves both Caster DPS and Healers; pure `+Healing` serves Healers only; Cloth body armor evaluates caster/healer roles only so stamina cloth never matches tanks; jewelry and weapons match Tank only when defensive avoidance/defense stats are present).
    *   **Stat Strength vs Level (`0-30` pts):** Compares peak matching school power against a deterministic level-scaled role budget (zero 10,195-item percentile cache).
    *   **Liquidity & Competition (`0-20` pts):** Combines `Base-Item Demand` daily velocity (`0-12` pts) and active variant listing count (`0-8` pts; zeroed if Crafted Glut).
    *   **Expected Relists (`expRelists`):** Uses the player's own historical relists-per-sale when at least `3` settled personal events exist for the variant; otherwise maps strictly from the pre-deposit demand score (`0-90`), adjusted by `Base-Item Demand` and clamped to `[1.0, 12.0]`.
5.  **Estimated Deposit Burn, Net Profit, DMR & Final Demand (`0-100`):** Combines expected deposit burn (`per-relist deposit * expRelists`), gross margin after AH cut, net profit, ROI, and Deposit-to-Margin Ratio (`DMR = expected deposit burn / gross margin`). Flags Deposit Traps when `DMR > 35%`, gross margin is non-positive, a single relist exceeds `25%` of gross margin, or vendor sell is uncached. Finally adds `0-10` Deposit Efficiency points (`DMR <= 10% -> 10`, linear taper to `0` at `>= 35%`) to produce the displayed `Demand` score (`0-100`).

Default listing duration is `8h` (`20%` vendor sell at faction AH), with a toolbar toggle for `2h` (`5%`), `8h` (`20%`), and `24h` (`60%`) to compare net profit and DMR across posting durations.

### UI Workspace Design & Sniper Workspace Bar

To avoid compressing the 25-item sidebar, Equipment Flipper shares a compact **28px Sniper Workspace Bar** at the top of both `UI_Sniper.lua` and `UI_EquipFlipper.lua` (plus a compact `"Flipper"` quick-jump button in `UI_Armory.lua`'s top toolbar):

```text
+------------------------------------------------------------------------------+
| [ Gap Sniper | Vendor Sniper | Disenchant Sniper | Equipment Flipper ]       |
+------------------------------------------------------------------------------+
| [Market Overview | Flip Opportunities | Market Tests]  [Scan AH] [8h]  Scan  |
+------------------------------------------------------------------------------+
| [Active Vars] [Ready Flips] [Deposit Traps] [Active Tests] [Gold Potential]  |
+------------------------------------------------------------------------------+
| Cold-Start Banner (shown when scan days < 3) / Sub-view Filter Strip         |
+------------------------------------------------------------------------------+
| Sortable Table via ctx.createSortableTable (zero idle OnUpdate)              |
|   Hover -> Tier Math, Breadth, Base-Item Demand, Deposit & DMR Tooltip       |
|   Click -> Drill-Down (Overview) | Verify/Buy / Test / Armory / Deep Analysis|
+------------------------------------------------------------------------------+
```

*   **Sub-view 1 (`Market Overview`):** Group-By selector (`Level Brackets` | `Categories` | `Extensions`), `Hide Deposit Traps` summary toggle, `Reset` button, and 8-column sortable table with 1-click drill-down.
*   **Sub-view 2 (`Flip Opportunities`):** Filters (`Bracket`, `Category`, `Extension`, `Max Buy` default `50g`, `Min Profit` default `1g`, `Min ROI` default `25%`, `Tier`, `Hide Deposit Traps` default ON, `Reset`, plus shared sidebar search box), 12-column sortable table, and inline row actions (`Verify/Buy`, `Test`, plus Right-click/Alt+Click `Deep Analysis` and `Armory` cross-link).
*   **Sub-view 3 (`Market Tests`):** Status filter (`All` | `Active` | `Sold` | `Stopped`), `Reconcile Now` button, portfolio summary strip (`Active Capital`, `Deposit Spent`, `Realized Net P/L`), and 8-column sortable table with `STOP-LOSS` warning badge and row actions (`+Relist`, `Sold`, `Stop`, `Delete`).

### Market Tests Persistence & Auto-Reconciliation

Up to `200` Market Tests are persisted per economy alongside an economy-wide claimed-event registry so no ledger event can ever be credited to two concurrent active tests. When all `200` slots are active, new test creation is rejected with a warning toast instead of silently evicting active experiments.

Reconciliation runs lazily on tab open, manual `Reconcile Now`, or personal ledger updates while the tab is shown:

*   Scans at most the last `21` days of initialized `Analytics/Store` ledger history (staying strictly inside the shared 24-day unpacked cache window) and claims each ledger event once across the economy in oldest-active-test FIFO order.
*   Links auction postings to the active test (incrementing relist counts and cumulative deposit spent), tracks expirations and cancellations (matching recorded auction IDs before falling back to item plus exact suffix name, incrementing failed cycles, and tripping the `STOP-LOSS` warning once the relist cap or deposit budget is reached), and closes tests as `Sold` on matching sales occurring at or after test start.
*   Auto-reconciled sale net profit subtracts buy cost and cumulative deposit spent directly from the mail payout (which already includes the returned winning deposit, avoiding double-crediting); manual sale entry deducts the economy's AH cut and returns one relist's deposit against cumulative deposit spent.
*   Manual `+Relist` adjustments are stored separately from auto-reconciled auction postings so offline relist tracking is never double-counted when ledger events arrive.

## Alternatives Considered

### Alternative A: Extend `MerchantMaster_Snapshots` Backend With Suffix-Split Histories

*   **Pros**: Would supply multi-day suffix prices immediately for players who have never scanned the AH.
*   **Cons**: Blizzard's AH snapshot API aggregates Classic equipment by base `itemID` without random-suffix bonus lists, and bundling tens of thousands of suffix time-series into hourly Base32 snapshot files would add tens of megabytes of addon memory and desktop sync payload.
*   **Reason for Rejection**: Not supported by Blizzard's base-item snapshot schema and exceeds MerchantMaster's memory budget. Recording compact local 21-day histories in `ArmoryDB` during scans players already run requires zero backend changes.

### Alternative B: Read Third-Party Addon Globals (`TSM_API`, `Auctionator`, `CheapUpgrades`)

*   **Pros**: Immediate access to external price caches on workstations that run those addons.
*   **Cons**: Violates MerchantMaster's standalone independence gate (`test_standalone_gates.lua` fails on any third-party global access) and clean-room license (`X-License: All Rights Reserved`). In addition, TSM pools all random suffixes under bare item IDs.
*   **Reason for Rejection**: Conflicts with strict standalone architecture and clean-room ownership.

### Alternative C: Expand `armoryMinPrices` In-Place Instead of Adding `armoryVariantHist`

*   **Pros**: Single SavedVariables table per economy instead of two.
*   **Cons**: Mutating `"<copper>:<seenSeq>:<dayNum>"` breaks existing `ArmoryDB.UnpackEntry` callers, saved user data from prior releases, and Armory's fast single-field price path.
*   **Reason for Rejection**: A sibling `armoryVariantHist` table maintains full backward compatibility with `armoryMinPrices` and avoids multi-day parsing on Armory's `GetPrice` lookups.

### Alternative D: Add a 26th Top-Level Sidebar Button vs Shared Sniper Workspace Bar

*   **Pros**: Dedicated permanent sidebar button directly under `Disenchant Sniper`.
*   **Cons**: Fitting 26 buttons above `walletCard` in `goblin` skin requires crushing all 26 custom-skin nav buttons from `13px` down to `12px` (`0px` vertical padding for a `12px` font), breaks 3 existing UI test suites, and leaves only `18px` before exhausting sidebar capacity entirely. Building a full scrollable sidebar rail inside the main host module expands blast radius unnecessarily.
*   **Reason for Rejection**: Hosting Equipment Flipper in a shared 28px Sniper Workspace Bar across `UI_Sniper` and `UI_EquipFlipper` (plus a toolbar `"Flipper"` button in `UI_Armory` and `/mm flip`) preserves all 25 sidebar items and `13px` geometry untouched with zero UI suite churn.

### Alternative E: Realized-Only or EWMA Pricing Estimator vs 4-Tier Hierarchy

*   **Pros**: Realized-only eliminates ask-price survivor bias entirely; single-formula EWMA eliminates tier branching.
*   **Cons**: Realized-only leaves 99%+ of BoE variants unpriced until the player has personally sold each exact suffix; single-formula EWMA hides whether an estimate came from a real sale, multi-day asks, or peer inference.
*   **Reason for Rejection**: The 4-tier hierarchy explicitly separates realized sales (`T1`), discounted ask history (`T2`), peer inference (`T3`), and exploratory tests (`T4`), surfacing provenance in every row badge and tooltip.

### Alternative F: Custom 10,195-Item Stat-Percentile Breadth Engine vs Reusing `ArmoryEngine`

*   **Pros**: Produces slot/bracket percentile ranks across the full DB2 catalog.
*   **Cons**: Duplicates `ArmoryEngine`'s wearability and school-power logic, requires caching distributions over 10,195 items, and creates a second divergent definition of WoW: Forever wearability and stat weights.
*   **Reason for Rejection**: Reusing `ArmoryEngine`'s exported helpers keeps a single source of truth for wearability and school power with zero baseline cache overhead.

### Alternative G: Active Stage-2 `SendSearchQuery` Batch Driller or Opt-In `ReplicateItems()` vs Opportunistic Depth Capture

*   **Pros**: Populates `secondC` and `medC` across shortlisted items automatically on Day 1.
*   **Cons**: Adds `AHChannel` contention against `SniperEngine` and `CartBuyer`, introduces AH throttle latency (~0.10-0.35s per item) or full-AH replicate freezes, and duplicates `SniperEngine`'s drill state machine.
*   **Reason for Rejection**: Storing browse-native `(day, minC, count)` while passively capturing `ITEM_SEARCH_RESULTS_UPDATED` depth whenever the player checks or verifies an item provides real `secondC`/`medC` with zero extra AH queries or channel contention.

## Risks & Mitigations

*   **Auction Baiting / Inflated Single-Seller Asks:** A seller could list an obscure suffix at an inflated ask for 3 days and then post a bait undercut. *Mitigation:* Ask-only history is capped at Tier 2 with a `0.90x` haircut, never labeled `"Personal Realized"`, and any history whose max daily count is `1` displays a `"Single-Seller Ask"` caution badge.
*   **Days 0-2 Cold-Start Experience:** On a brand-new economy with 1 scan day, no variant has 3-day ask history yet. *Mitigation:* Tier 3 peer cohorts allow bootstrapping from `>= 5` live multi-listing (`count >= 2`) peers labeled `"Peer Estimate"`, and a visible Cold-Start banner explains how 2-3 daily scans upgrade variants to Tier 2/1.
*   **Stale Variant Prices:** `ArmoryDB` retains `armoryMinPrices` entries for 14 days after a variant stops appearing on the AH. *Mitigation:* Only live variants (`isLive == true`, `seenSeq == completeSeq`) qualify as Ready Flips or Active Variants; stale entries are excluded from Ready Flips and the header displays scan age (`Last Scan`).
*   **`AHChannel` Contention:** Clicking `Scan Equipment AH` or `Verify / Buy` while `SniperEngine`, `CartBuyer`, or `AHBuyEngine` owns `ns.AHChannel` could fail silently. *Mitigation:* All AH triggers check return status and display explicit non-blocking toasts (`"AH busy with another scan/purchase"`, `"Open the Auction House to verify & buy"`, `"Cannot buy at AH while in combat"`).
*   **English-Client Suffix Matching Scope:** Personal ledger reconciliation matches suffix names parsed from English `" of "` item strings against `ArmoryData` English DB2 suffix names. *Mitigation:* Document English-client (`enUS`/`enGB`) scope explicitly; prioritize `auctionID` matching for `AH_CANCEL` so live cancellations work regardless of name parsing.

## Non-Functional Requirements

*   **Standalone & Clean-Room Isolation:** Zero references to third-party addon globals (`TSM_API`, `TradeSkillMasterDB`, `Auctionator`, `AucAdvanced`, `Syndicator`, `OneForAllDB`, `CheapUpgrades`), zero `OptionalDeps` in `MerchantMaster.toc`, and original MerchantMaster code (`X-License: All Rights Reserved`).
*   **Secret-Value & Combat Safety:** Every WoW API return passes through `issecretvalue` / `issecrettable` and finite-number guards. Protected AH purchase calls run strictly synchronously inside button `OnClick` handlers and abort under `InCombatLockdown()`.
*   **Performance & Memory Budgets:**
    *   Zero login decode: `ArmoryData.IsLoaded()` remains `false` after `ADDON_LOADED` and `PLAYER_LOGIN` until Armory or Equipment Flipper opens.
    *   Zero idle `OnUpdate` scripts across `UI_EquipFlipper` and the Sniper Workspace Bar.
    *   `ArmoryDB` replicate drain, async commit, and deferred 22-bucket history prune remain bounded at `<= 1.5 ms/frame`.
    *   While `equip_flipper` is open, the passive event-storm suite (`test_perf_invariants.lua`) must trigger `0` refreshes, `0` frame/region allocations, `<= 250 ms` CPU, and `<= 1024 KB` gross Lua allocation.
    *   SavedVariables caps: `armoryVariantHist` capped at 21 days and `10,000` variant keys per economy; `equipFlipperTests` capped at `200` records per economy; personal ledger scan capped at `21` days (within `Store.lua`'s 24-day `unpackedCache`).
*   **Lua 5.1 & Repo Hygiene:**
    *   Host wiring in `MerchantMaster.lua` adds **`0` new file-scope locals** so the host stays strictly within Lua 5.1's `200`-local and `60`-upvalue compiler limits.
    *   Bytecode `OP_SETGLOBAL == 0` enforced on `EquipFlipperEngine.lua`, `UI_EquipFlipper.lua`, `ArmoryDB.lua`, and `ArmoryData.lua`.
    *   New source files stay pure ASCII and pass repository glyph and release-hygiene checks with `0` violations.
*   **Visual Contrast & Theme Parity:** Full support for Apple Dark, Apple Light, and all 5 Warcraft skins via `ns.Theme.GetActivePalette()` and `ns.Theme.RegisterWidget`, contrast `>= 4.5:1` on text and `>= 3.0:1` on controls/badges, zero flat 1px top highlight textures, and `table_equip_flipper` currency formatting via `Theme.FormatMoneyText` / `ns.FormatMoneyCompact`.
*   **Rollout & Rollback:**
    *   Modified core files: `ArmoryData.lua` (plus `tools/build_armory_data.py`), `ArmoryDB.lua`, `Analytics/Capture.lua`, `SniperEngine.lua`, `UI_Sniper.lua`, `UI_Armory.lua`, `UI_Theme.lua`, `MerchantMaster.lua`, `MerchantMaster.toc`.
    *   Explicitly untouched core files: `ArmoryEngine.lua`, `Analytics/Store.lua`, `MarketScan.lua`, `AHBuyEngine.lua`.
    *   All new SavedVariables keys (`armoryVariantHist`, `equipFlipperTests`, `equipFlipperReconciledEids`, `equipFlipperPrefs`) are strictly additive. Reverting the git commits removes the feature completely; orphaned SavedVariables keys are ignored by prior versions and `armoryMinPrices` remains byte-identical.

## Additional Resources

*   [armory.md](armory.md) (Armory v2 design spec and frozen `ArmoryData` / `ArmoryDB` contracts)
*   [ArmoryData.lua](../../ArmoryData.lua), [ArmoryDB.lua](../../ArmoryDB.lua), [ArmoryEngine.lua](../../ArmoryEngine.lua), [UI_Armory.lua](../../UI_Armory.lua)
*   [SniperEngine.lua](../../SniperEngine.lua), [UI_Sniper.lua](../../UI_Sniper.lua) (Forever deposits, link-verified vendor sell, Sniper Workspace host)
*   [Analytics/Store.lua](../../Analytics/Store.lua), [Analytics/Capture.lua](../../Analytics/Capture.lua) (ledger event storage and suffix metadata capture)
*   [Pricing.lua](../../Pricing.lua), [Calculators.lua](../../Calculators.lua), [MarketScan.lua](../../MarketScan.lua), [AHBuyEngine.lua](../../AHBuyEngine.lua)
*   [UI_Theme.lua](../../UI_Theme.lua), [MerchantMaster.lua](../../MerchantMaster.lua)

## Future Improvements

*   **Cross-Character Test Portfolio View:** Surface which linked faction alt holds each active Market Test auction lot using existing `Analytics/Store` custody records.
*   **Intraday Buy-Window Hints:** Display economy-specific low-ask vs peak-sell hour hints from `Pricing` heatmap overlays when snapshot heatmaps are loaded.

--------------------------------------------------------------------------------

## Detailed Implementation Plan

Implementation is partitioned into three incremental, independently testable phases.

### Bounded File Impact Summary

*   **Create (`3` files):** `EquipFlipperEngine.lua`, `UI_EquipFlipper.lua`, `tests/test_equip_flipper.lua`.
*   **Modify (`14` files):** `ArmoryData.lua`, `tools/build_armory_data.py`, `ArmoryDB.lua`, `Analytics/Capture.lua`, `SniperEngine.lua`, `UI_Sniper.lua`, `UI_Armory.lua`, `UI_Theme.lua`, `MerchantMaster.lua`, `MerchantMaster.toc`, `tests/catalog_counts.lua`, `tests/test_armory.lua`, `tests/test_perf_invariants.lua`, `tools/run_all_checks.py`.
*   **Explicitly Unmodified:** `ArmoryEngine.lua`, `Analytics/Store.lua`, `MarketScan.lua`, `AHBuyEngine.lua`, `tests/test_warcraft_skins.lua`, `tests/test_fable_apple_hig.lua`, `tests/test_ui_host_mail_polish.lua`.

---

### Phase 1: Data, Storage & Ledger Capture

#### 1. `ArmoryData.lua` & `tools/build_armory_data.py` (Modify)

*   **Type / Scope**: Static DB2 suffix helper & generator template
*   **Proposed Changes**:
    *   Add constant `local DEBUG_SUFFIX_IDS = { [14454] = true }` (excluding DB2 debug sentinel `"Test"`) and one read-only public helper on `ns.ArmoryData` (mirrored in `tools/build_armory_data.py` right after `ArmoryData.GetSuffixName`):
        ```lua
        function ArmoryData.GetCanonicalSuffixes()
            ArmoryData.EnsureSuffixesLoaded()
            -- Builds lazily cached sorted array of unique canonical suffix names
            -- (deduplicating legacy/modern IDs such as 14296/14309 "of Intellect",
            -- skipping DEBUG_SUFFIX_IDS). Returns a shallow copy to prevent mutation.
        end
        ```
    *   Do NOT add `GetAllSuffixes()` (avoid exposing mutable internal `suffixNames`). Calling `GetCanonicalSuffixes()` calls ONLY `EnsureSuffixesLoaded()`, keeping `ArmoryData.IsLoaded() == false`.

#### 2. `ArmoryDB.lua` (Modify)

*   **Type / Scope**: Bounded 21-day variant history persistence, opportunistic `ITEM_SEARCH_RESULTS_UPDATED` depth capture, chunked 22-bucket prune
*   **Proposed Changes**:
    *   **Preserve `armoryMinPrices` untouched:** Do not alter `packEntry`, `unpackEntry`, `GetPrice`, `GetVariants`, or `"<copper>:<seenSeq>:<dayNum>"`.
    *   **SavedVariables & Bounds:** Ensure `db.armoryVariantHist = db.armoryVariantHist or {}` and `db.armoryVariantHist[econKey] = db.armoryVariantHist[econKey] or {}` in `getDB()` and `ensureEconTables(econKey)`. Constants:
        *   `VARIANT_HIST_PRUNE_DAYS = 21`
        *   `VARIANT_HIST_MAX_KEYS = 10000`
        *   `VARIANT_HIST_SAMPLE_CAP = 32`
        *   `SINGLE_ITEM_DEPTH_CAP = 64`
        *   Do NOT add a premature `HIST_CACHE_MAX` LRU decode cache (`EquipFlipperEngine.BuildDataset` already caches per `armoryPricesEpoch`).
    *   **Packed Wire Format:**
        ```text
        "v1:<day>,<minC>,<medC>,<secondC>,<count>,<flags>;..."
        ```
        *   Sorted ascending by `day`, max 21 daily segments.
        *   `flags` bitmask: `bit 0 (1) = multi-listing depth observed (medC/secondC valid)`, `bit 1 (2) = complete scan`.
        *   Browse-only scans write `medC = 0, secondC = 0` (`flags = 2` for complete browse, `0` for partial).
        *   `ArmoryDB.UnpackVariantHistory(raw)` parses via pure `string.find`/`string.sub` into `{ { day, minC, medC, secondC, count, flags }, ... }` (tolerating 5-field legacy strings with `flags = 0`).
    *   **Per-Scan Stats Accumulator (`recordVariantSample(statsMap, vKey, copper, qty, isMultiListing)`):**
        *   Tracks `minC`, `secondC`, `count`, `obsCount`, `seenSamples`, `samples` (array capped at `32`), `hasDepth`.
        *   Updates `secondC` ONLY when `isMultiListing == true` and `obsCount >= 1` distinct price observations occur (never from browse `qty >= 2`!): if `copper < minC`, shift `secondC = minC`, `minC = copper`; else if `secondC == 0 or copper < secondC`, set `secondC = copper`.
        *   When `isMultiListing == true`, populates `samples` up to `32` entries; beyond `32`, uses deterministic stride thinning (`keep every k-th sample by replacing slot ((seenSamples - 1) % 32) + 1` only when `(seenSamples % stride) == 0`, with `stride = max(2, floor(seenSamples / 16))` so retained samples span the full auction order rather than only the last 32 entries). Even-length median uses `floor((s[n/2] + s[n/2+1]) / 2)`.
        *   Call in `IngestBrowseBatch` (`qty = safeNumber(row.totalQuantity) or 1`, `isMultiListing = false`), `IngestReplicateRow` (`qty = 1`, `isMultiListing = true`), and `recordDirectBasePrice` (`qty = 1`, `isMultiListing = true`).
        *   Out-of-session `IngestBrowseBatch` AND out-of-drain `IngestReplicateRow` update today's `armoryVariantHist[econ][vKey]` bucket directly.
    *   **Same-Day Merge Rules (deterministic via `flags`):**
        *   `minC = min(old.minC, new.minC)`.
        *   `count`: `new.count` when `new` is complete (`bit 1`), else `max(old.count, new.count)`.
        *   `medC` / `secondC`: if `new` has `bit 0` (multi-listing depth), write `new.medC`, `new.secondC`, and set `bit 0`; else preserve `old.medC`, `old.secondC`, and `old`'s `bit 0` untouched so a browse scan never erases multi-listing depth captured earlier the same day.
    *   **Passive `ITEM_SEARCH_RESULTS_UPDATED` Depth Listener (inside existing `replicateFrame`):**
        *   Register `ITEM_SEARCH_RESULTS_UPDATED` on `replicateFrame` in `InstallPassiveReplicateListener()` (zero edits to `MarketScan.lua` or `AHBuyEngine.lua`).
        *   Handler guards `ahOpen` (tracked via `AUCTION_HOUSE_SHOW` / `AUCTION_HOUSE_CLOSED`), `not inCombat()`, `itemKey` readable, `isTrackableEquipment(itemKey.itemID)`.
        *   Reads `C_AuctionHouse.GetNumItemSearchResults(itemKey)` capped at `SINGLE_ITEM_DEPTH_CAP = 64`; iterates `C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)`, collecting positive `buyoutAmount` values via `recordVariantSample(..., 1, true)`, and merges directly into today's `armoryVariantHist[econ][vKey]` bucket + updates `armoryMinPrices[econ][vKey]` if cheaper (bumping epoch only if changed).
    *   **Commit, Rollback & Chunked 22-Bucket Prune:**
        *   `commitMinMap` and `commitMinMapAsync` merge `statsByKey` into `db.armoryVariantHist[econ][vKey]` inside the existing `COMMIT_CHUNK_SIZE = 250` / `REPLICATE_FRAME_BUDGET_MS = 1.5` loop.
        *   Store `commitRec.hist = hist` and `commitRec.prevHistEntries[vKey] = (oldRaw ~= nil) and oldRaw or false` so `rollbackActiveCommit()` restores both `armoryMinPrices` and `armoryVariantHist`.
        *   Extend `scheduleDeferredPrune` with a second chunked `C_Timer.After(0, ...)` pass over `armoryVariantHist[econ]` (`PRUNE_CHUNK_SIZE = 250`, `<= 1.5 ms/frame` via `debugprofilestop()`) pruning daily segments `< currentDayNum() - 21`, deleting empty keys, and bucketing surviving keys into 22 age buckets (`bucket[age] = { vKey, ... }`) so if total keys `> 10000`, oldest-day buckets are evicted in `O(N)` time (zero `table.sort` spike) before setting `sessionPruned[econ] = true`.
        *   `ArmoryDB.PruneStale(econKey, maxAgeDays)` prunes `armoryMinPrices` at `maxAgeDays or 14` and `armoryVariantHist` at `max(maxAgeDays or 14, VARIANT_HIST_PRUNE_DAYS)` (returning `pricePruned, histPruned` so existing single-return callers reading the 1st value remain backward-compatible). Because `armoryMinPrices` prunes at 14 days while `armoryVariantHist` retains 21 days, days 15-21 history-only keys intentionally remain in `armoryVariantHist` outside `GetRawPriceCursor` so returning items retain their 21-day pricing history the moment they are relisted.
    *   **New Public APIs on `ns.ArmoryDB`:**
        ```lua
        function ArmoryDB.UnpackVariantHistory(raw)                -- -> array of { day, minC, medC, secondC, count, flags } or nil
        function ArmoryDB.GetVariantHistory(variantKey, econKey)   -- normalizes itemLevel via normalizeItemLevel; -> { days, latest, dayCount } or nil
        function ArmoryDB.GetVariantLiveStats(variantKey, econKey) -- normalizes itemLevel; falls back to armoryMinPrices ({ minC=price, medC=0, secondC=0, count=1, dayNum=dayNum, isLive=isLive, hasDepth=false }) when pre-upgrade
        function ArmoryDB.GetAllVariantHistory(econKey)            -- -> raw [variantKey] = packedString table or nil
        ```

#### 3. `Analytics/Capture.lua` (Modify)

*   **Type / Scope**: Preserve suffix `name` and `variant` on live `AH_CANCEL` and mailbox `AH_CANCEL`/`AH_EXPIRE`
*   **Proposed Changes**:
    *   Hoist existing `local function ownedAuctionName(info)` (currently defined near the owned-auctions handler) above the `CancelAuction` hook (or forward-declare it inside the same closure).
    *   In `hook(ah, "CancelAuction", "AH_CANCEL", ...)`: resolve `nm = ownedAuctionName(info)` and `baseName = Model and Model.ItemName and Model.ItemName(iid) or nil`; derive `variant = (nm and nm ~= "" and nm:find("%s+of%s+") and nm ~= baseName) and nm or nil`; store `name = nm, variant = variant` on `ws3.pendingCancels[id]`.
    *   In `handlers.AUCTION_CANCELED`: pass `name = p.name, variant = p.variant` inside the `extra` table of `append("AH_CANCEL", ...)`.
    *   In mailbox `AH_CANCEL` and `AH_EXPIRE` fallback (`m.attachedName`): compute `baseName = (id and id > 0 and Model and Model.ItemName) and Model.ItemName(id) or nil` and `variant = (m.attachedName and m.attachedName ~= "" and m.attachedName:find("%s+of%s+") and m.attachedName ~= baseName) and m.attachedName or nil`, and include `variant = variant` alongside `name = m.attachedName, mailFallback = true`.

#### 4. `SniperEngine.lua` (Modify - 1 Export Line)

*   **Type / Scope**: Export existing bounded link-verified vendor-sell helper
*   **Proposed Changes**:
    *   Export `SE.GetLinkVerifiedVendorSell = getLinkVerifiedVendorSell` (and `ns.GetLinkVerifiedVendorSell = getLinkVerifiedVendorSell`) immediately after `getLinkVerifiedVendorSell` so `EquipFlipperEngine` reuses the exact link-verified vendor-sell logic without triggering uncached item-load storms.

#### 5. `tests/test_armory.lua` (Modify)

*   **Type / Scope**: Phase 1 backward-compatibility & suffix helper regression assertions
*   **Proposed Changes**:
    *   Assert `ArmoryData.GetCanonicalSuffixes()` returns sorted unique suffix names (excluding `14454 "Test"`, deduplicating `14296`/`14309 "of Intellect"`), returns a defensive copy, and keeps `ArmoryData.IsLoaded() == false`.
    *   Assert `ArmoryDB` browse, replicate, and `ITEM_SEARCH_RESULTS_UPDATED` ingestion keep `armoryMinPrices` `"<copper>:<seenSeq>:<dayNum>"` byte-identical while populating `armoryVariantHist` `"v1:..."`.

*   **Phase 1 Verification Gate:**
    ```text
    python tools/run_all_checks.py --only glyphs,test_armory,standalone_gates,wp10_accounting_capture,sniper
    ```

---

### Phase 2: Equipment Flipper Engine (`EquipFlipperEngine.lua`)

#### 6. `EquipFlipperEngine.lua` (Create)

*   **Type / Scope**: Clean-room grouping, 4-tier pricing, acyclic demand/deposit scoring, crafted-glut check, and Market Tests engine
*   **Proposed Changes**:
    *   Pure Lua 5.1, `OP_SETGLOBAL == 0`, pure ASCII, `local ADDON, ns = ...`, `local EFE = {}`, `ns.EquipFlipperEngine = EFE`. Zero `ArmoryData.EnsureLoaded()` calls at file load.
    *   Constants:
        *   `EFE.LEVEL_BRACKETS` (`1_19`, `20_29`, `30_39`, `40_49`, `50_59`, `60`)
        *   `EFE.CATEGORIES` (`cloth`, `leather`, `mail`, `plate`, `jewelry`, `weapon_1h`, `weapon_2h`, `shield`, `ranged`)
        *   `EFE.DEFAULTS`:
            ```lua
            {
                maxBuyCopper = 500000,      -- 50g
                minProfitCopper = 10000,    -- 1g
                minRoiPct = 25,             -- 25%
                hideDepositTraps = true,
                durationHours = 8,          -- 2 | 8 | 24
                tierFilter = "all",         -- "all" | "proven" | "ask" | "peer" | "test"
                bracketFilter = "all",
                categoryFilter = "all",
                extensionFilter = "all",
                groupBy = "brackets",       -- "brackets" | "categories" | "extensions"
                dmrTrapThreshold = 0.35,
            }
            ```
    *   **Exact Schema for `MerchantMasterDB.equipFlipperTests[econKey]`:**
        ```lua
        {
            id = "ef_1797200100_1",          -- /reload-safe monotonic seq initialized above max existing suffix
            econKey = "Normal-Horde",
            variantKey = "15282:0:14337",
            itemID = 15282,
            itemLevel = 0,
            suffixID = 14337,
            name = "Dragon Finger of Frozen Wrath",
            startedAt = 1797200100,
            buyCopper = 82100,
            targetCopper = 220000,
            durationHours = 8,
            depPerRelist = 6133,
            relistCount = 0,                 -- auto-reconciled AH_POST count
            manualRelists = 0,               -- manual +Relist count (kept separate from AH_POST)
            failedCycles = 0,                -- auto-reconciled AH_EXPIRE + AH_CANCEL count
            depositSpent = 0,
            maxRelists = 5,
            depositBudget = 30665,
            status = "active",               -- "active" | "sold" | "stopped"
            stopLossHit = false,
            soldCopper = nil,
            soldAt = nil,
            netRealized = nil,
            postedAuctionIDs = {},           -- [auctionID] = true for live AH_CANCEL matching
        }
        ```
        Economy-wide claimed event map: `MerchantMasterDB.equipFlipperReconciledEids[econKey] = { [eid] = testID }` (pruned when referencing deleted tests or days older than 30d).
    *   **Exact Closed-Form Formulas & Live API Joins:**
        *   **Effective Level & Category:**
            *   `effLv = ns.ArmoryEngine.GetEffectiveReqLevel(itemRec)` -> `EFE.GetLevelBracket(effLv)`.
            *   `EFE.GetCategory(itemRec)`:
                1. Reject upfront (`return nil`): `itemRec.bop == true`, `(itemRec.q or 0) == 0`, cosmetic equipLoc (`INVTYPE_BAG`, `INVTYPE_BODY`, `INVTYPE_TABARD`, `INVTYPE_AMMO`, `INVTYPE_QUIVER`), `cid == 2` and (`sub == 14` or `sub == 20`) [Misc weapon tools and Fishing Poles], or `cid == 4 and sub == 5` [Cosmetic armor].
                2. Map slot/weapon categories FIRST (so Necklaces, Rings like `15282 Dragon Finger`, Trinkets, Cloaks, and Held-in-Off-Hand with `cid == 4, sub == 0` map to `jewelry` before misc armor is rejected):
                    *   `jewelry`: `equipLoc` in `{ INVTYPE_NECK, INVTYPE_FINGER, INVTYPE_TRINKET, INVTYPE_CLOAK, INVTYPE_HOLDABLE }`
                    *   `shield`: `equipLoc == "INVTYPE_SHIELD"` or (`cid == 4 and sub == 6`)
                    *   `ranged`: `equipLoc` in `{ INVTYPE_RANGED, INVTYPE_RANGEDRIGHT, INVTYPE_THROWN, INVTYPE_RELIC }` or (`cid == 4 and (sub == 7 or sub == 8 or sub == 9)`)
                    *   `weapon_2h`: `cid == 2` and `equipLoc == "INVTYPE_2HWEAPON"`
                    *   `weapon_1h`: `cid == 2` and `equipLoc` in `{ INVTYPE_WEAPON, INVTYPE_WEAPONMAINHAND, INVTYPE_WEAPONOFFHAND }`
                3. Map remaining `cid == 4` body armor slots: `sub == 1 -> "cloth"`, `sub == 2 -> "leather"`, `sub == 3 -> "mail"`, `sub == 4 -> "plate"`.
                4. Return `nil` for any remaining unmatched `cid == 4 and sub == 0` (non-jewelry misc armor) or unknown class/slot.
        *   **Base-Item Demand & Snapshot Join (verified live fields):**
            *   `local msd = ns.GetMultiSourceDemand and ns.GetMultiSourceDemand(itemID, econKey)`
            *   `local salesPerDay = (msd and (msd.effectiveDailySold or msd.dailySold)) or (ns.SniperEngine and select(1, ns.SniperEngine.GetItemDemand(itemID, econKey))) or 0`
            *   `local mktPrice, _, mktListed = ns.GetItemMarketPrice(itemID, econKey)`
            *   `local snapRec = ns.Pricing and ns.Pricing.GetItemSnapshotLatest and ns.Pricing.GetItemSnapshotLatest(itemID, econKey)`
            *   `local baseListed = mktListed or (snapRec and snapRec.qty) or 0`
            *   `local baseMarketValue = (snapRec and snapRec.marketValue) or mktPrice or 0`
        *   **Personal History Index (`EFE.BuildPersonalHistoryIndex(econKey)`):**
            *   Guards `Store and Store.initialized and Store.db`. Lookback strictly `21` days (`Store.DayKey(now - 20 * 86400)` to `Store.DayKey(now)`), staying within `Store.lua`'s `UNPACKED_CACHE_MAX = 24`.
            *   Maintains in-memory incremental watermark `(econKey, lastScannedDay, lastSalesVersion, lastTestRev)` so `Store.ahSalesVersion` bumps scan only today's/unscanned days.
            *   Matches `AH_SELL`, `AH_EXPIRE`, `AH_CANCEL` strictly by `(itemID, canonicalSuffixName)` (requiring non-empty `name` for `suffixID == 0`).
            *   Returns per-variant `{ soldCount, avgGross, medianGross, avgNet, expireCount, cancelCount, personalRelistsPerSale, lastSoldAt }` where `personalRelistsPerSale = (soldCount == 0 and (expireCount + cancelCount) >= 3) and 12.0 or clamp((soldCount + expireCount + cancelCount) / max(1, soldCount), 1.0, 12.0)`.
        *   **Acyclic Evaluation Order in `EFE.BuildDataset(ctx)`:**
            *   Cache key: `(econKey, ArmoryDB.GetPricesEpoch(econKey), ns.GetPriceDataRevision(), Store.ahSalesVersion, durationHours, testRev, minProfitCopper)`.
            *   Iterates live variants via `ArmoryDB.GetRawPriceCursor(econKey)` joined with `ArmoryDB.GetVariantHistory` and `ArmoryDB.GetVariantLiveStats` (`isLive = (seenSeq == cursor.completeSeq)`; days 15-21 history-only keys in `armoryVariantHist` are skipped until relisted in `armoryMinPrices`, preserving their prior history on return).
            *   **Pass 1 (Vendor Sell & Exact Per-Relist Deposit):** Calls `ns.GetLinkVerifiedVendorSell(itemID, ArmoryData.BuildLink(itemID, itemLevel, suffixID), false)`. If `nil`, sets `depositUnknown = true`, `vendorSell = nil`, `depPerRelist = nil`. Derives `isNeutral = (econKey:find("Blackwater", 1, true) ~= nil)` (falling back to `SE.IsNeutralAH()` only if `econKey` has no `"-"` house suffix) and `ahCutRate = isNeutral and SE.NEUTRAL_AH_CUT or SE.FACTION_AH_CUT`. When `vendorSell ~= nil`, `depPerRelist = ns.GetForeverAuctionDeposit(vendorSell, 1, durationHours, isNeutral)`.
            *   **Pass 2 (Tier 1 & Tier 2 Average Sell Price + Peer Tables):**
                *   `TrimmedMedian(vals)`: sort ascending; if `n >= 5`, `trim = max(1, floor(n * 0.10))`, slice `[trim + 1 .. n - trim]`; median of slice (`floor((s[m/2] + s[m/2+1]) / 2)` for even `m`).
                *   Daily representative ask = `(d.hasDepth and d.medC > 0) and d.medC or d.minC`.
                *   `Tier 1 (Personal Realized)`: `personalSoldCount >= 1`. Blend `0.65 * personalMedianGross + 0.35 * histMed` (`soldCount >= 2, histDays >= 3`), `0.40 * personalMedianGross + 0.60 * histMed` (`soldCount == 1, histDays >= 3`), or `personalMedianGross` (`histDays < 3`). Live wall clamp: if `liveCount >= 3 and liveSecondC > 0`, `avgSellCopper = min(floor(rawSell), floor(liveSecondC * 0.98))`.
                *   `Tier 2 (Variant Ask History)`: not Tier 1 AND (`histDays >= 3` OR (`histDays >= 2` and (`liveCount >= 2` or (`liveSecondC > liveMinC`)))). Base `rawAsk = (liveSecondC > liveMinC and histDays < 3) and min(liveMedC > 0 and liveMedC or liveSecondC, liveSecondC) or histMed`. Apply ask-only haircut `floor(rawAsk * 0.90)` and live wall clamp when `liveCount >= 3 and liveSecondC > 0`. Set `singleSellerAsk = (maxDailyCount <= 1)`.
                *   Build `baseAnchorCopper` per candidate (`No Suffix` live ask -> median live ask of other variants of `itemID` excluding candidate `variantKey` -> `baseMarketValue`).
                *   Build peer multiplier tables (`EFE.ComputeSuffixPeerMultipliers`) from Tier 1-2 peers AND live multi-listing (`count >= 2`) peers for Cohort 1 `(canonicalSuffixName|bracket|cat)` and Cohort 2 `(canonicalSuffixName|bracket)` requiring `count >= 5`, clamped `[0.20, 12.0]`.
                *   Build `bracketP75Ask[bracketKey] = sortedLiveAsks[ceil(0.75 * n)]` (fallback `nil` when `n < 4`).
            *   **Pass 3 (Tier 3 & Tier 4 Resolution):**
                *   `Tier 3 (Suffix Peer Multiplier)`: not Tier 1-2, `suffixID ~= 0`, `baseAnchorCopper > 0`, peer cohort `>= 5`: Cohort 1 -> `floor(baseAnchorCopper * peerMult * 0.85)`, Cohort 2 -> `floor(baseAnchorCopper * peerMult * 0.75)`.
                *   `Tier 4 (Test the Market)`: `avgSellCopper = nil`; `bracketCeiling = max(floor(buyCopper * 2.5), bracketP75Ask[bracketKey] or floor(buyCopper * 2.5))`; `depForTarget = depPerRelist or 100`; `rawTarget = max(floor(buyCopper * 1.45), floor((buyCopper + 3 * depForTarget + minProfitCopper) / (1 - ahCutRate)))`; `testTargetCopper = min(rawTarget, bracketCeiling)`; `estGross = floor(testTargetCopper * (1 - ahCutRate)) - buyCopper`; `maxRelists = (estGross <= 0 or depForTarget > estGross * 0.35) and 0 or clamp(floor(0.35 * estGross / max(1, depForTarget)), 1, 8)`; `depositBudget = maxRelists * depForTarget`.
            *   **Pass 4 (Crafted Glut):** Reuse `ns.RECIPES_BY_OUTPUT[itemID]`. Wrapped once per `BuildDataset` in `ns.BeginEval(ctx.priceBank)` / `ns.EndEval()`. Compute minimum positive `craftCost` across non-enchant recipes via `ns.ComputeSmartCraftCost(rec.reagents, rec.numMade, itemID, { subCraftMode = "buy_only", econKey = econKey })`. If `ArmoryData.GetCraftSuffixPool(itemID)` exists with `pool.count > 1`, `craftCost = craftCost * pool.count`. `isCraftedGlut = hasRecipe and (baseListed >= 10 or (craftCost > 0 and avgSellCopper ~= nil and avgSellCopper > 0 and craftCost < avgSellCopper * 0.70))`.
            *   **Pass 5 (Pre-Deposit Demand `0-90` -> `expRelists` -> Deposit Metrics -> Final Demand `0-100`):**
                *   `ALL_MAX_PROFS` static table passed as the 4th argument to `ArmoryEngine.IsWearableNow(itemRec, effLv, classFile, ALL_MAX_PROFS)` so profession-equippable BoEs (such as `10504 Green Lens`, Engineering 245) do not fail closed when `playerProfs` is omitted:
                    ```lua
                    local ALL_MAX_PROFS = {
                        [171] = 999, [164] = 999, [333] = 999, [202] = 999, [165] = 999,
                        [197] = 999, [186] = 999, [185] = 999, [129] = 999, [40] = 999,
                        [20219] = 999, [20222] = 999, [9788] = 999, [9787] = 999,
                        [10656] = 999, [10658] = 999, [10660] = 999,
                        alchemy = 999, blacksmithing = 999, enchanting = 999, engineering = 999,
                        leatherworking = 999, tailoring = 999, mining = 999, cooking = 999,
                        firstaid = 999, poisons = 999,
                    }
                    ```
                *   Enumerated `CLASS_SCHOOL_ROLES` lookup table (4 canonical roles: `"caster"`, `"healer"`, `"physical"`, `"tank"`):
                    ```lua
                    local CLASS_SCHOOL_ROLES = {
                        WARRIOR = { { "melee", "physical" }, { "tank", "tank" } },
                        PALADIN = { { "holy", "caster" }, { "healing", "healer" }, { "melee", "physical" }, { "tank", "tank" } },
                        HUNTER  = { { "ranged", "physical" }, { "melee", "physical" } },
                        ROGUE   = { { "melee", "physical" } },
                        PRIEST  = { { "shadow", "caster" }, { "holy", "caster" }, { "healing", "healer" } },
                        SHAMAN  = { { "nature", "caster" }, { "fire", "caster" }, { "healing", "healer" }, { "melee", "physical" } },
                        MAGE    = { { "frost", "caster" }, { "fire", "caster" }, { "arcane", "caster" } },
                        WARLOCK = { { "shadow", "caster" }, { "fire", "caster" } },
                        DRUID   = { { "nature", "caster" }, { "arcane", "caster" }, { "healing", "healer" }, { "melee", "physical" }, { "tank", "tank" } },
                    }
                    ```
                *   `Breadth (0-40)`: Loop all 9 classes in `CLASS_SCHOOL_ROLES`; call `ArmoryEngine.IsWearableNow(itemRec, effLv, classFile, ALL_MAX_PROFS)`. For wearable classes, evaluate each `{ schoolKey, role }` pair via `ArmoryEngine.ComputeSchoolPowerValues(mergedStats, schoolKey, equipLoc, sub, false)` subject to strict role guards:
                    *   When `cat == "cloth"` (Cloth body armor, `cid == 4 and sub == 1` excluding Cloaks which map to `jewelry`), skip `"tank"` and `"physical"` completely so `+Stamina` or `+Strength` Cloth never falsely matches Warriors, Paladins, Rogues, Hunters, or Bear Tanks.
                    *   When `cat` is `jewelry`, `weapon_1h`, `weapon_2h`, or `ranged`, evaluate `"tank"` ONLY if explicit defensive avoidance/defense stats exist (`(mergedStats.def or 0) + (mergedStats.dodge or 0) + (mergedStats.parry or 0) + (mergedStats.block or 0) > 0`).
                    *   Note on WoW: Forever spell stats: `ArmoryEngine.ComputeSchoolPowerValues` adds `stats.sp` to every spell school and `"healing"`, so `+Spell Power` automatically matches all 6 caster classes (`"caster"`) and all 4 healer classes (`"healer"`), while pure `+Healing` (`stats.heal`) matches only the 4 healer classes (`"healer"`).
                    *   Threshold: `minPower = max(3, floor(effLv * 0.25))` (for `"tank"`, `minTankPower = max(20, floor(effLv * 1.5))` because `ArmoryEngine` scales `sta * 10`). Count distinct `matchedClasses` (`0..9`) and distinct `matchedRoles` (`0..4`). `breadthPts = min(40, matchedClasses * 5 + matchedRoles * 2)`.
                *   `StatStrength (0-30)`: Track `peakRatio = max(totalPower / max(1, effLv * roleNormScale))` across matched `{ schoolKey, role }` pairs where `roleNormScale` = `0.65` (`"caster"`/`"healer"`), `1.10` (`"physical"`), `4.0` (`"tank"`, calibrated to `ArmoryEngine`'s `sta * 10` scale). `statPts = min(30, floor(peakRatio * 20))`.
                *   `Liquidity (0-20)`: `velPts` (`salesPerDay >= 5 -> 12 | >= 2 -> 9 | >= 0.5 -> 6 | > 0 -> 3 | 0 -> 0`) + `supplyPts` (`count <= 3 -> 8 | <= 6 -> 5 | <= 9 -> 2 | >= 10 -> 0`); zeroed when `isCraftedGlut`.
                *   `demandBase = breadthPts + statPts + liqPts` (`0-90`).
                *   `expRelists`: if personal settled events `(soldCount + expireCount + cancelCount) >= 3`, use `personalRelistsPerSale`; else `demandBase >= 68 -> 1.5 | 50..67 -> 2.5 | 32..49 -> 4.0 | < 32 -> 6.5`, adjusted `+1.0` if `salesPerDay < 0.5`, `-0.5` if `salesPerDay >= 5`, clamped `[1.0, 12.0]`.
                *   `targetEvalPrice = avgSellCopper or testTargetCopper`. Compute `grossMargin = floor(targetEvalPrice * (1 - ahCutRate)) - buyCopper`. When `depositUnknown`, `isDepositTrap = true`, `dmr = nil`, `netProfit = nil`, `roiPct = nil`. Otherwise `expDepositBurn = floor(depPerRelist * expRelists)`, `netProfit = grossMargin - expDepositBurn`, `roiPct = (buyCopper > 0) and (netProfit / buyCopper * 100) or 0`, `dmr = (grossMargin > 0) and (expDepositBurn / grossMargin) or 9.99`, `isDepositTrap = (dmr > 0.35) or (grossMargin <= 0) or (depPerRelist > grossMargin * 0.25)`.
                *   `depositBonus (0-10)`: `depositUnknown` -> `0`; `dmr <= 0.10` -> `10`; `dmr >= 0.35` -> `0`; else `floor((0.35 - dmr) / 0.25 * 10 + 0.5)`. Final `demandScore = demandBase + depositBonus` (`0-100`).
        *   **Market Test Reconciliation (`EFE.ReconcileTests`) & Manual Settlement (`EFE.MarkTestSold`):**
            *   `EFE.ReconcileTests(econKey)` guards `Store and Store.initialized and Store.db`, iterates the last `21` days via `Store.IterDays(Store.DayKey(now - 20 * 86400), Store.DayKey(now), econKey)`, identifies every row via `eid = Store.EventID(row, day, idx)` (`"YYYY-MM-DD:eN"`), and skips any `eid` already present in `MerchantMasterDB.equipFlipperReconciledEids[econKey]`.
            *   Claims each unclaimed event to at most one active test (for `AH_CANCEL`, matches `test.postedAuctionIDs[row.extra.auctionID]` first, then oldest active test matching `(itemID, canonicalSuffixName)`; for `AH_POST`/`AH_EXPIRE`/`AH_SELL`, oldest active test matching `(itemID, canonicalSuffixName)` requiring non-empty recorded item name when `suffixID == 0`):
                *   `AH_POST` (`row.time >= test.startedAt`): stores `test.postedAuctionIDs[row.extra.auctionID] = true`, increments `test.relistCount`, adds `abs(row.total)` to `test.depositSpent`.
                *   `AH_CANCEL` / `AH_EXPIRE` (`row.time >= test.startedAt`): increments `test.failedCycles`; sets `test.stopLossHit = ((test.relistCount + test.manualRelists) >= test.maxRelists) or (test.depositSpent >= test.depositBudget)`.
                *   `AH_SELL` (`(row.extra.saleAt or row.time) >= test.startedAt`): sets `test.status = "sold"`, `test.soldCopper = row.extra.gross or row.unit`, `test.soldAt = row.extra.saleAt or row.time`, and **`test.netRealized = row.total - test.buyCopper - test.depositSpent`** (no double-crediting `depositReturned`, because `Analytics/Capture.lua` already writes `row.total = gross - fee + depositReturned`).
                *   Records `MerchantMasterDB.equipFlipperReconciledEids[econKey][eid] = test.id` immediately on claim.
            *   `EFE.MarkTestSold(econKey, testID, soldCopper, soldAt)` resolves `isNeutral` and `ahCutRate` deterministically from `econKey` (`-Blackwater` -> `SE.NEUTRAL_AH_CUT`, else `SE.FACTION_AH_CUT`), marks `test.status = "sold"`, sets `test.soldCopper = soldCopper`, `test.soldAt = soldAt or time()`, and computes **`test.netRealized = floor(soldCopper * (1 - ahCutRate)) - test.buyCopper - max(0, test.depositSpent - test.depPerRelist)`** (deducting the AH cut and returning the winning auction's single deposit against cumulative `depositSpent`).
            *   `EFE.StartTest(econKey, spec)` initializes the monotonic `/reload`-safe ID counter strictly above the max numeric suffix found in `MerchantMasterDB.equipFlipperTests[econKey]`. When `200` tests exist for `econKey`, evicts the oldest non-active (`sold`/`stopped`) test first; if all `200` are `active`, returns `nil, "cap_reached"`.
    *   **Public APIs on `ns.EquipFlipperEngine`:**
        ```lua
        function EFE.GetLevelBracket(effLv)
        function EFE.GetCategory(itemRec)
        function EFE.GetCanonicalSuffixName(suffixID)
        function EFE.ComputeDemandBase(itemRec, suffixID, mergedStats, salesPerDay, activeCount, isCraftedGlut)
        function EFE.ComputeDepositMetrics(vendorSell, buyCopper, targetPrice, durationHours, expRelists, isNeutral)
        function EFE.BuildPersonalHistoryIndex(econKey)
        function EFE.ComputeSuffixPeerMultipliers(peerRows)
        function EFE.ResolveAverageSellPrice(variantCtx, peerTables, personalRec, bracketP75ByKey, minProfitCopper)
        function EFE.BuildDataset(ctx)
        function EFE.BuildOverviewGroups(dataset, groupBy, filterOpts)
        function EFE.FilterAndSortOpportunities(dataset, filterOpts, sortOpts)
        function EFE.GetTests(econKey, statusFilter)
        function EFE.StartTest(econKey, spec)                  -- -> testRec, nil | nil, err ("invalid" | "cap_reached")
        function EFE.RecordRelist(econKey, testID, depOverride)-- increments manualRelists + depositSpent -> testRec
        function EFE.MarkTestSold(econKey, testID, soldCopper, soldAt) -- -> testRec
        function EFE.StopTest(econKey, testID, reason)         -- -> testRec
        function EFE.DeleteTest(econKey, testID)               -- -> boolean
        function EFE.ReconcileTests(econKey)                   -- -> { updatedCount, soldCount, stoppedWarnCount }
        function EFE.Invalidate()
        ```

*   **Phase 2 Verification Gate:**
    ```text
    python tools/run_all_checks.py --only glyphs,equip_flipper
    ```
    *(Engine test groups + `OP_SETGLOBAL == 0` bytecode check pass before UI wiring.)*

---

### Phase 3: UI, Shared Sniper Workspace Bar, Host Wiring & Full Regression

#### 7. `UI_EquipFlipper.lua` (Create)

*   **Type / Scope**: UI provider for `equip_flipper` tab
*   **Proposed Changes**:
    *   Idempotent reload guard; pure Lua 5.1; `OP_SETGLOBAL == 0`; pure ASCII; `0` idle `OnUpdate`.
    *   **Shared 28px Sniper Workspace Bar** at `TOPLEFT (0, 0)` -> `TOPRIGHT (0, 0)`, height `28px`: `[ Gap Sniper | Vendor Sniper | Disenchant Sniper | Equipment Flipper ]`, switching tabs via `ns.app.setTab(tabKey)` with `Equipment Flipper` active. Workspace body anchored below at `TOPLEFT (0, -34)` -> `BOTTOMRIGHT (0, 0)`.
    *   **Table Architecture:** Instantiate 3 dedicated virtualized tables via `ctx.createSortableTable` (matching `UI_Armory.lua`; zero bespoke `ROW_POOL_SIZE` duplication), storing per-sub-view sort state in `MerchantMasterDB.equipFlipperPrefs`:
        *   Overview table (`8` cols, default `{ col = "goldPotential", asc = false }`):
            `label` (`"Group"`, `w=180, min=120, grow=1.5, LEFT`), `activeVariants` (`"Vars"`, `w=58, min=48, grow=0, RIGHT`), `medianAsk` (`"Med Ask"`, `w=96, min=82, grow=0.4, RIGHT`), `avgSellCopper` (`"Avg Sell"`, `w=96, min=82, grow=0.4, RIGHT`), `suffixPremium` (`"Suffix x"`, `w=68, min=58, grow=0, RIGHT`), `trapSharePct` (`"Trap %"`, `w=64, min=54, grow=0, RIGHT`), `readyFlips` (`"Ready"`, `w=58, min=48, grow=0, RIGHT`), `goldPotential` (`"Gold Potential"`, `w=112, min=96, grow=0.6, RIGHT`).
        *   Opportunities table (`12` cols, default `{ col = "netProfit", asc = false }`):
            `name` (`"Item"`, `w=185, min=135, grow=1.6, LEFT`), `effLv` (`"Lv"`, `w=34, min=32, grow=0, RIGHT`), `catLabel` (`"Cat"`, `w=66, min=56, grow=0, LEFT`), `buyCopper` (`"Min Ask"`, `w=84, min=74, grow=0.35, RIGHT`), `avgSellCopper` (`"Avg Sell"`, `w=94, min=82, grow=0.4, RIGHT`), `demandScore` (`"Demand"`, `w=58, min=50, grow=0, RIGHT`), `baseSalesPerDay` (`"Base/d"`, `w=56, min=48, grow=0, RIGHT`), `expDepositBurn` (`"Dep Burn"`, `w=78, min=68, grow=0.25, RIGHT`), `dmr` (`"DMR"`, `w=54, min=46, grow=0, RIGHT`), `netProfit` (`"Net Profit"`, `w=90, min=78, grow=0.4, RIGHT`), `roiPct` (`"ROI"`, `w=56, min=48, grow=0, RIGHT`), `actions` (`"Actions"`, `w=116, min=108, grow=0, CENTER, noSort=true`).
        *   Market Tests table (`8` cols, default `{ col = "startedAt", asc = false }`):
            `name` (`"Item"`, `w=195, min=140, grow=1.5, LEFT`), `status` (`"Status"`, `w=88, min=74, grow=0, CENTER`), `buyCopper` (`"Buy Cost"`, `w=88, min=76, grow=0.35, RIGHT`), `targetCopper` (`"Target"`, `w=88, min=76, grow=0.35, RIGHT`), `relistsText` (`"Relists"`, `w=68, min=58, grow=0, RIGHT`), `depositText` (`"Dep / Budget"`, `w=104, min=88, grow=0.4, RIGHT`), `netRealized` (`"Net P/L"`, `w=96, min=82, grow=0.4, RIGHT`), `actions` (`"Actions"`, `w=148, min=136, grow=0, CENTER, noSort=true`).
    *   **Theme, Money & Toast Contracts:**
        *   Resolve palette via `ns.Theme.GetActivePalette()` (fallback `ns.Theme.PALETTE`); register live theme callback via `ns.Theme.RegisterWidget(rootFrame, applyTheme)`.
        *   Format all copper values via `Theme.FormatMoneyText(val, signed, true, nil, "table_equip_flipper")` with fallback to `ns.FormatMoneyCompact(val, signed, "table_equip_flipper")`.
        *   Show all toasts via `ns.app.ui.toast:ShowToast(msg, level)` (`"info" | "warning" | "error" | "success"`).
        *   Parse money edit boxes (`Max Buy`, `Min Profit`, popover `buyCopper` / `targetCopper` / `soldCopper`) via `ns.ParseMoneyInput`.
        *   Zero flat 1px top highlight textures (`noSpecular = true` on `Theme.NineApple`).
    *   **Protected `Verify / Buy` Flow (`EFUI.TriggerVerifyBuy(row)`):**
        *   Runs strictly synchronously from button `OnClick`.
        *   If `InCombatLockdown()` -> toast `"Cannot buy at AH while in combat"`, return `false, "combat"`.
        *   If AH closed (`not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) and not (AuctionFrame and AuctionFrame:IsShown())`) -> toast `"Open the Auction House to verify & buy"`, return `false, "ah_closed"`.
        *   Dynamically resolve `local buyEng = ns.AHBuyEngine` at click time (never cache at file load, since `AHBuyEngine.lua` loads later in `MerchantMaster.toc`). Check `local st = buyEng and buyEng.GetState and buyEng.GetState()`.
        *   If `st and st.active == true`: call `buyEng.SelectItem({ itemID = row.itemID, itemLevel = row.itemLevel or 0, itemSuffix = row.suffixID or 0, name = row.name, isCommodity = false })`.
        *   Else: call `ctx.searchAH(row.name, 1, row.itemID, { suffixID = row.suffixID, fallbackName = row.name, fromArmory = true })`.
        *   Map `false, reason` (`"busy"`, `"combat"`, `"legacy_ah"`, `"ah_closed"`) to explicit warning toasts.
    *   **Test Creation & `Sold` Popovers:**
        *   `Test` button opens compact combat-safe popover prefilled with `buyCopper = row.buyCopper`, `targetCopper = row.avgSellCopper or row.testTargetCopper`, `maxRelists` (from 35% DMR budget), and `durationHours`; confirming calls `EFE.StartTest(econKey, spec)` and shows success or `"cap_reached"` toast.
        *   `Sold` button on active test opens compact popover prefilled with `targetCopper` for `soldCopper` entry, calling `EFE.MarkTestSold(econKey, testID, soldCopper)`.
        *   `+Relist` increments `manualRelists` and adds `depPerRelist` via `EFE.RecordRelist`.
    *   **Provider Contract & Test Hooks:** `Create`, `Refresh`, `Layout`, `GetSidebarControls` (`{}`), `CloseModals`, `Invalidate`, `OnScanStateChanged`, `ReloadSavedPrefs`, `ResetFilters`, `GetView`, plus deterministic hooks `SetSubView`, `SetOverviewGroupBy`, `DrilldownFromOverview`, `SetFilterOption`, `GetDisplayedRows`, `TriggerVerifyBuy`, `StartTestFromRow`. Self-registers via `_G.MerchantMasterAPI.RegisterEquipFlipper(EFUI)` at EOF.

#### 8. `UI_Sniper.lua` (Modify)

*   **Type / Scope**: Add lazy-built 28px Sniper Workspace Bar (Option A - zero sidebar cramping)
*   **Proposed Changes**:
    *   Inside `ensureRootInitialized()` (so zero child frames are allocated before first `Show()`): create `state.workspaceBar` (`TOPLEFT (0, 0)` -> `TOPRIGHT (0, 0)`, height `28px`) with 4 segmented buttons `[ Gap Sniper | Vendor Sniper | Disenchant Sniper | Equipment Flipper ]` routing via `ns.app.setTab(tabKey)`, and create `state.contentHost` (`TOPLEFT (0, -34)` -> `BOTTOMRIGHT (0, 0)`).
    *   In `ensureSubTabBuilt(subTab)`: parent `buildGapView`, `buildVendorView`, and `buildDEView` into `state.contentHost` instead of `state.root` so all existing `gv.filterCard`, `dv.filterCard`, and `dv.topCard` heights and layouts remain unchanged.
    *   Sync active button styling inside `UI.Show(subTab)` and `UI.ApplyTheme()`.

#### 9. `UI_Armory.lua` (Modify)

*   **Type / Scope**: Compact `"Flipper"` toolbar quick-jump button with conflict-free compact/wide layout math
*   **Proposed Changes**:
    *   In `row1` immediately after `v.enchantsQuickBtn`: create `v.flipperQuickBtn = H.makeBtn(row1, "Flipper", 56, 24, "secondary", function() if ns.app and ns.app.setTab then ns.app.setTab("equip_flipper") end end, { pill = true, fontSize = 10 })` with tooltip `"Open Equipment Flipper workspace (/mm flip)"`.
    *   In `layout(w, h, deferScrollRefresh)` (preventing both hidden-anchor floating in compact mode and `v.scanAgePill` collision across `680 <= rightW < 710`):
        *   When `compact` (`width < C.SPLIT_BREAKPOINT`, where `v.row1NavSep` and `v.enchantsQuickBtn` are hidden and `rightW = width`): re-anchor `v.flipperQuickBtn` (`ClearAllPoints(); SetPoint("LEFT", v.modeTabs.wishlist, "RIGHT", 6, 0)`, right edge `358px`) and set `v.flipperQuickBtn:SetShown(rightW >= 520)` (`358 + 134 = 492 <= 520`, leaving `>= 28px` clearance from `scanBtn`, and `358 + 258 = 616 < 710` when `scanAgePill` shows).
        *   When not `compact` (`width >= 980`, `rightW = max(360, width - 348)`): anchor `v.flipperQuickBtn` (`ClearAllPoints(); SetPoint("LEFT", v.enchantsQuickBtn, "RIGHT", 6, 0)`, right edge `435px`) and set `v.flipperQuickBtn:SetShown(rightW >= 580)` (`435 + 134 = 569 <= 632` at `width = 980`).
        *   Raise `v.scanAgePill.frame:SetShown(rightW >= 710)` (from `680` to `710`, giving `435 + 258 = 693 <= 710` = `>= 17px` clearance while preserving both `test_armory.lua` `AH-064b` checks: hidden at `width = 980` (`rightW = 632 < 710`) and shown at `width = 1080` (`rightW = 732 >= 710`)).

#### 10. `UI_Theme.lua` (Modify)

*   **Type / Scope**: Currency section registration
*   **Proposed Changes**:
    *   Add to `Theme.CURRENCY_SECTIONS` immediately after `table_armory`:
        ```lua
        { key = "table_equip_flipper", label = "Equipment Flipper", group = "Tables", parent = "tables", hint = "Equipment Flipper ask prices, average sell estimates, deposit burn, and flip profits." },
        ```

#### 11. `MerchantMaster.lua` (Modify - Strictly `0` New Top-Level Locals!)

*   **Type / Scope**: Host tab registration, policies, invalidation, slash commands, API registration (ZERO sidebar geometry edits!)
*   **Critical Lua 5.1 Budget Rule**: Currently `191` `^local` lines (`145` peak active bytecode locals, `49` peak upvalues). Add **`0` new file-scope `local` statements**; attach all helpers on `app`, `ns`, or existing tables.
*   **Proposed Changes**:
    1.  **Zero Sidebar Changes:** Do NOT modify `navGroups`, `customSectionY`, `customNavY`, `SB_SIDEBAR_W`, or Standard/Custom nav button heights (`25` sidebar items, `13px` custom / `16px` Standard remain untouched).
    2.  `app.sortState.equip_flipper = { col = "netProfit", asc = false }` and `app._currencySectionByTab.equip_flipper = "table_equip_flipper"`.
    3.  `tabUsesGlobalProfFilters`: exclude `tab == "equip_flipper"`.
    4.  `resolveMenuForTab`: `if t == "equip_flipper" then return "equip_flipper" end`.
    5.  `VIEW_TITLES.equip_flipper = "Equipment Flipper"` and `VALID_LEAF_TABS.equip_flipper = true` (`46 -> 47` leaf tabs).
    6.  `POLICIES.equip_flipper`:
        ```lua
        equip_flipper = makePolicy({
            refreshOn = {
                armory_db = true, economy = true, snapshot = true,
                ah_scan = true, prices = true, item_prices = true,
            },
        }),
        ```
    7.  `applyPanelLayout`: map `elseif navTab == "equip_flipper" then activeNav = "sniper_gap"` (highlights the `SNIPER` section nav without adding a 26th button); include `(t == "equip_flipper" and app.equipFlipperProvider)` in `provRef`; toggle `app.ui.equipFlipperView:SetShown(t == "equip_flipper")`; call `app.layoutSidebarOptions({})`.
    8.  `app._closeSubViewModals(exceptTab)`: close `app.equipFlipperProvider.CloseModals()` when `exceptTab ~= "equip_flipper"`.
    9.  **Dedicated Invalidation & Scan Forwarding:**
        *   Add `app.isEquipFlipperInvalidationReason(reason, itemIDs)` matching ONLY `POLICIES.equip_flipper.refreshOn` (excluding `"equipment"` and `"tsm"`, guarding `"item_prices"` behind `ArmoryData.IsLoaded()`).
        *   Wire `app.equipFlipperProvider` + `app.activeTab == "equip_flipper"` into `bindRecipeStatsInvalidation`, the `not ns.RecipeStats` fallback in `app.invalidateRecipeStats` (right after `app.armoryProvider`), `RegisterPriceChangeListener`, `ArmoryDB.RegisterOnChange`, `OnScanStateChanged`, `ReloadSavedPrefs`, and panel `Layout`.
    10. **Filter Reset & Armory Jump Helpers:**
        *   Add `app.resetEquipFlipperFilters()` (clearing `searchBox`, calling `app.equipFlipperProvider.ResetFilters()`, calling `app.refresh()`) and register `equip_flipper = "resetEquipFlipperFilters"` in `app.resetCurrentViewFilters()`.
        *   Add `app.openArmoryItem(spec)`: resolve base item name, set `app.ui.searchBox._lastSearchText = baseName` before `SetText(baseName)` (updating placeholder and `_mmClearBtn` identically to `app.openArmoryRecipeTab`), preserve Armory's `wearScope`, and call `app.setTab("armory")`.
    11. **Context Builder & Refresh Dispatch:**
        *   `app.buildEquipFlipperContext(opts)`: supplies `econInfo`, `search`, `priceBank`, `charKey`, `startArmoryScan`, `searchAH`, `openArmoryItem`, `openDeepAnalysis`, `createSortableTable`, `isActive`.
        *   In `app.refresh`: `elseif t == "equip_flipper" then app.equipFlipperProvider.Refresh(app.buildEquipFlipperContext(...))` and update `statusText` to `scanBanner or (syncStr and ("Equipment Flipper - " .. econInfo.label .. " - " .. syncStr) or ("Equipment Flipper - " .. econInfo.label))`.
    12. **Slash Commands:**
        *   Add `{ cmd = "/mm flip", desc = "open Equipment Flipper market overview & flip desk (/mm flipper)" }` to `app.PUBLIC_SLASH_COMMANDS`.
        *   In `SlashCmdList.MERCHANTMASTER`: `elseif msg == "flip" or msg == "flipper" or msg == "equipflip" or msg == "equip" or msg == "equip_flipper" then app.togglePanel("equip_flipper")`.
    13. **API Registration:**
        *   Add `RegisterEquipFlipper = function(provider) ... end` on `_G.MerchantMasterAPI`, cloning `superListContext` and explicitly attaching `getCharKey`, `isActive`, `startArmoryScan`, and `openArmoryItem`.

#### 12. `MerchantMaster.toc`, `tests/catalog_counts.lua`, `tests/test_perf_invariants.lua`, `tools/run_all_checks.py` (Modify)

*   **`MerchantMaster.toc`:** Append `EquipFlipperEngine.lua` and `UI_EquipFlipper.lua` immediately after `UI_Sniper.lua`.
*   **`tests/catalog_counts.lua`:** Update `tocFiles = 70 -> 72`.
*   **`tests/test_perf_invariants.lua`:** Update policy bijection `46 -> 47`; add `equip_flipper = true` to `quietNoWarmTabs`, and `"equip_flipper"` to `bagSilentTabs` and `cancelSilentTabs`.
*   **`tools/run_all_checks.py`:** Register `("equip_flipper", [LUA, str(TESTS / "test_equip_flipper.lua")], TESTS)` immediately after `"test_armory"` (`SUMMARY_TAGS` already matches `"PASS:"`, no redundant tag needed).

#### 13. `tests/test_equip_flipper.lua` (Create)

*   **Type / Scope**: Comprehensive offline Lua 5.1 suite (`host_fixture.lua`)
*   **Proposed Changes** (10 test groups):
    1.  **Host Wiring, Lazy Boot & Zero Sidebar Cramping:** `72` TOC files, `ArmoryData.IsLoaded() == false` at boot, `MerchantMasterAPI.RegisterEquipFlipper`, 25 sidebar items untouched, Sniper Workspace Bar + Armory `"Flipper"` button switching (compact re-anchor to `modeTabs.wishlist` at `< 980px`, `scanAgePill` non-overlap at `680`/`710`/`980`/`1080px`), `/mm flip`, `/mm flipper`, `/mm equipflip`, `/mm equip`, `table_equip_flipper` currency section.
    2.  **`ArmoryDB` Variant History & Passive Depth:** Browse (`medC=0, secondC=0`, `qty>=2` never poisons `secondC`), `ITEM_SEARCH_RESULTS_UPDATED` & Replicate depth capture (`minC/medC/secondC/count/flags`), same-day merge preserving multi-listing depth, out-of-drain `IngestReplicateRow`, 21-day prune + 10k `O(N)` 22-bucket eviction, rollback `false` sentinel, `armoryMinPrices` byte-immutability, pre-upgrade `GetVariantLiveStats` fallback.
    3.  **4-Tier Pricing Hierarchy & Cold-Start:** Tier 1 realized + direct live-wall clamp (`min(rawSell, floor(liveSecondC * 0.98))`), Tier 2 ask-only `0.90x` haircut + `"Single-Seller Ask"` badge, Tier 3 `[0.20, 12.0]` multiplier + self-excluded `baseAnchorCopper` + Cohort 1/2 haircuts + Days 0-2 cold-start peer bootstrap, Tier 4 `testTargetCopper` + `maxRelists = 0` trap protection, exact tooltip lines.
    4.  **Acyclic Demand/Breadth & `1/N` Crafted Glut:** `GetEffectiveReqLevel` (`10504 Green Lens` -> `40-49`, not `1-19`), `GetCategory` mapping Neck/Ring (`15282 Dragon Finger` `cid=4,sub=0`)/Trinket/Cloak/Held -> `jewelry` before rejecting non-jewelry `cid=4,sub=0`, cosmetic `cid=4,sub=5`, and Fishing Pole/Misc tools, `ArmoryEngine.IsWearableNow(..., ALL_MAX_PROFS)` (`10504 Green Lens` wearable by all classes), Cloth `+Stamina`/`+Strength` never matching Tank or Physical roles, jewelry Tank requiring defensive stats, SP vs Healing separation, `1/10` Green Lens not falsely glutted vs unlimited crafted glut, `DemandBase -> expRelists -> DMR -> Demand` acyclic math.
    5.  **Forever Deposit Burn & Neutral Economy:** `SniperEngine.GetLinkVerifiedVendorSell` (`nil` -> `depositUnknown = true`, excluded from Ready Flips), `2h/8h/24h` Faction vs `-Blackwater` Neutral rates + `1s` floor, `DMR > 0.35` Trap flag & `Hide Deposit Traps` toggle.
    6.  **Macro Overview & Drill-Down:** 6 Brackets, 9 Categories, Extensions + `No Suffix`, strictly numeric `Avg Sell` (`nil` sorted last), Suffix Premium ratio, Trap %, Ready Flips, Gold Potential, 1-click drill-down into Sub-view 2.
    7.  **Market Tests & `Analytics/Store` + `Capture` Reconciliation:** `StartTest` (plus `cap_reached` at 200 active), `/reload`-safe `testID`, `AH_POST` (`postedAuctionIDs`), live `AH_CANCEL` preserving `name`/`variant` + `auctionID` match, `failedCycles`, stop-loss badge, `AH_SELL` `saleAt` check, exact auto-reconciled `netRealized = row.total - buyCopper - depositSpent` (zero `depositReturned` double-credit), manual `MarkTestSold` (`floor(soldCopper * (1 - ahCutRate)) - buyCopper - max(0, depositSpent - depPerRelist)`) & `+Relist` separation, economy-wide FIFO claiming across 2 active tests, Tier 1 calibration after settlement.
    8.  **Protected `Verify / Buy` & Cross-Links:** Combat block, AH-closed toast, dynamic `AHBuyEngine.GetState().active` -> `SelectItem({ ..., name = row.name })`, standard `ctx.searchAH` fallback, `busy` toast, `Open Armory` (no double-refresh) & `Deep Analysis` handoffs.
    9.  **Themes, Contrast & Performance Hygiene:** Apple Dark, Apple Light, and all 5 Warcraft skins via `Theme.GetActivePalette()` + `Theme.RegisterWidget`, contrast `>= 4.5:1` text / `>= 3.0:1` badges, zero flat 1px top highlights, `0` idle `OnUpdate`.
    10. **Bytecode `OP_SETGLOBAL == 0` Scanner:** Verify zero `OP_SETGLOBAL` (opcode 7) across `EquipFlipperEngine.lua`, `UI_EquipFlipper.lua`, `ArmoryDB.lua`, and `ArmoryData.lua`.

### Verification Plan

Prerequisites: Python 3 and a Lua 5.1 binary discoverable on `PATH` or via `LUA_BIN` (`tools/run_all_checks.py` auto-discovers `lua5.1` / `lua51` / `lua`). Run all commands from the `MerchantMaster/` repo root:

*   **Phase 1 Gate:**
    ```text
    python tools/run_all_checks.py --only glyphs,test_armory,standalone_gates,wp10_accounting_capture,sniper
    ```
*   **Phase 2 Gate:**
    ```text
    python tools/run_all_checks.py --only glyphs,equip_flipper
    ```
*   **Phase 3 Targeted Regression Gate:**
    ```text
    python tools/run_all_checks.py --only glyphs,repo_hygiene,equip_flipper,test_armory,standalone_gates,warcraft_skins,fable_apple_hig,ui_host_mail_polish,perf_invariants,sniper,ah_buy,currency_display,wp10_accounting_capture
    ```
*   **Full Repository Gate (All Suites, Zero Skips):**
    ```text
    python tools/run_all_checks.py
    ```
*   **Required Acceptance Metrics:**
    *   `tools/check_glyphs.py`: `BAD_GLYPHS=0`
    *   `tools/build_release_zip.py repo-hygiene`: `REPO_HYGIENE_OK ... violations=0`
    *   `tests/test_standalone_gates.lua`: `0` third-party global accesses, `72` TOC Lua files, `0` `OptionalDeps`
    *   `tests/test_equip_flipper.lua`: 100% assertions passing, `OP_SETGLOBAL == 0` on `EquipFlipperEngine.lua`, `UI_EquipFlipper.lua`, `ArmoryDB.lua`, `ArmoryData.lua`
    *   `tests/test_perf_invariants.lua`: `47:47` tab policy bijection, `0` unexpected refreshes, `0` frame/region leaks, `0` idle `OnUpdate` scripts, passive storm `<= 250 ms` and `<= 1024 KB`
    *   `tests/test_warcraft_skins.lua`, `tests/test_fable_apple_hig.lua`, `tests/test_ui_host_mail_polish.lua`: 100% passing with zero edits (`25` sidebar items, `13px` custom / `16px` Standard heights preserved)
    *   `MerchantMaster.lua` local budget: unchanged (`191` `^local` lines, `145` peak bytecode locals, `49` peak upvalues; `+0` new file-scope locals)
*   **In-Game Manual Smoke Check (WoW: Forever):**
    1.  `/reload` and verify zero Lua errors and lazy `ArmoryData` state while the main panel stays closed.
    2.  Open `/mm flip` -> verify the Sniper Workspace Bar, Market Overview (Brackets / Categories / Extensions), and theme parity across Dark, Light, and a Warcraft skin.
    3.  Open Armory -> verify the compact `"Flipper"` toolbar button jumps straight to Equipment Flipper without hiding `scanAgePill` at wide widths.
    4.  At an Auctioneer, run `Scan Equipment AH`, verify live variants populate, hover tooltips print tier math + deposit burn, and click `Verify / Buy` to verify manual AH selection and passive `secondC` depth capture.
    5.  Launch a Market Test, `/reload` to verify persistence, post/cancel/sell one item, and verify `Market Tests` auto-reconciles deposits, `failedCycles`, stop-loss badge, and exact `netRealized`.

--------------------------------------------------------------------------------

*Drafted with EGM*
