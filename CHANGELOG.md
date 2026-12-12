# Changelog

All notable player-facing changes to **MerchantMaster** are documented in this file.

## [3.7.20] - 2026-12-12

*   **60-Second Visible-Only Minimized Bar Redraw:** Minimizing MerchantMaster now pauses hidden full-window refreshes and ignores passive background update storms while minimized, redrawing only the small visible bar (`Strip` or `Pill`) once every `60` seconds (while keeping clicks, AH scan progress text, drawer toggles, style switches, and restoring the full window instant).
*   **Smooth Crafting & MM Sell Performance (`Dirty-on-Busy` Deferral):** Stopped continuous side-window rebuilds while you are crafting (both during casts and across the short pause between crafts in a batch) or clicking/refreshing/posting in **MM Sell**, deferring background UI refreshes, catalog reconciles, Profit & Wealth redraws, and wealth snapshot valuations until you finish or switch tabs.

## [3.7.19] - 2026-12-12

*   **Heatmap `30 Day Avg` / `Last 24h` Mode, Control Labels & Combined Quantity Chart:** Upgraded both the full Deep Analysis and compact table Heatmap drawers:
    *   Added a **`30 Day Avg` | `Last 24h`** selector next to `24h | 12x2h` so you can switch between 30-day hour-of-week patterns and the actual last 24 hourly snapshots (`Price` & `Quantity`).
    *   Renamed the metric pills and labels for clarity: **Average Price**, **Min Price**, and **Quantity** (with **`30d Avg Qty`** in tooltips).
    *   Fixed hovered Heatmap tooltips so **`Live Listed (Now)`** only appears on the actual `NOW` slot instead of repeating identically across past and future hours, while non-`NOW` hours show that hour's **`Last 24h Qty`** when available.
    *   Redesigned the bottom **Quantity** chart as a combined **Overall Listed Bars (24h)** + **30d Avg Quantity Line** visualization with automatic dual Y-axis scaling whenever total listed quantity dwarfs the hourly average (so neither series gets squashed flat).
*   **Fixed MM Sell Clearing Selected Item Too Early After Posting:** Fixed six interacting post-reconciliation bugs in **MM Sell** so posting partial stacks or repeated individual copies keeps the item selected cleanly with accurate remaining quantities until the last unit leaves your bags:
    *   Captured pre-post bag counts **before** calling `PostCommodity` / `PostItem` so immediate client bag updates no longer double-subtract and falsely wipe out remaining stacks (for example posting 1 of 2 or half a stack).
    *   Matched identical stacked items and unstacked copies (such as bags, writs, or crafted gear) by canonical item variant instead of raw per-instance hyperlink IDs while still keeping different random-suffix / enchant / pet-level variants separate.
    *   Stopped transient locked-stack updates, temporary AH validity flickers, or intermediate bag refreshes from clearing the selected slot or resetting your chosen post quantity to `0`.

## [3.7.18] - 2026-12-12

*   **Fixed Realm Market Mood, AH Action & All 5 Dashboard Views:** Aligned `Market Mood` polarity across the studio, Deep Analysis strip, and KPI cards so low-price / high-stock markets accurately show green **Good to Buy** (`Buyer's Market`) and scarce / high-price markets show red **Good to Sell** (`Seller's Market`), added backwards-compatible `v=3` mood overrides, changed `Total AH Action / Hr` to sum item-unit flows cleanly with outlier price protection, clarified **Active Lots (Listings)** as auction lot counts, anchored **5: Shortages** scarcity to 7-day normal bounds (`25..250`), omitted empty hours in **2: Cycle & Flow** (`resolvedFlow` + Net Stock Flow tooltip), and stopped **3: Compare** from fabricating missing category lines (`No Data` + window-matching `% Chg` column).
*   **Heatmap Live Listed vs 30d Avg Supply & 24h Trend:** Added a live supply comparison strip (`SURGE`, `THIN`, `UNLISTED`, `NORMAL`) to the full Heatmap Timing Drawer (plus compact banner readout and upgraded hover tooltips), separated **Units** vs **Auction Posts** for stacked commodities, and overlaid the trailing 24-hour stocked supply curve (`QTY24`) in **Supply** mode.

## [3.7.17] - 2026-12-11

*   **Fixed Today's Wealth (Intraday) Character Double-Counting:** Deduplicated legacy empty-realm aliases (`Normal-Horde--<Name>`) against canonical `Normal-Horde-Forever-<Name>` entries (and ghost placeholders) across **Profit & Wealth -> Overview -> Today's Wealth (Intraday)** and `PortfolioSeries` so totals match **Stock Portfolio** accurately.
*   **Minimal Sales/Day Tooltip & Disclaimer:** Streamlined **Sales/d** hover tooltips into clean key-value rows (`Source`, `Window`, `Removed from AH`, `Est. Sold (filtered)`, `Calculation`), hides empty personal AH lines when `0` sales are recorded, and shows the concise bottom disclaimer (`Disclaimer: Estimated from Blizzard AH snapshots (no actual sales numbers are available).`).

## [3.7.16] - 2026-12-11

*   **Simple Hourly Day-1 Sales/Day Build-Up (No 3h Limit):** Removed the 3-hour hiding gate (`Collecting`), launch cushions, and short-window multipliers across all addon modules and tooltips. Under `24` hours of data, **Sales/d** now builds up straight toward `1` full day every hour (`estimated_sales / max(1 day, tracked_days)`), and after `24` hours averages across tracked days (up to `7` days) with plain-English hover tooltips.

## [3.7.15] - 2026-12-11

*   **Sales/Day v2 Engine & Unified Realm Velocity:** Upgraded the hourly AH snapshot velocity decoder (`7-field` v2 format with full `4-field` backwards compatibility) to track per-item post-launch windows, 24-hour pace, and formula reconciliation (`estSold / denomHours x 24h`). Fresh (`<=48h`) hourly snapshots are no longer diluted by 2-scan local diffs, `collecting` (`<3` diffs / `confidence = 0`) items display cleanly without fake zeros, and confirmed personal 7-day AH sales now act strictly as a one-way upward floor (`Your AH Sales (Floor)`) so selling 1 unit personally never overwrites higher realm market volume downward.
*   **Transparent Sales/Day Tooltips Across All 14 UI Surfaces:** Replaced the ambiguous `"Blizzard"` label with `"AH Snapshots (Est.)"` and wired a shared pure-ASCII Sales/Day tooltip block (`compact` on row hover, `detailed` formula + Blizzard API note on `Sales/d` cell hover or `Shift` hold) across Super List (Recipes, Quick Look, All Items), Watchlist, Profit Spread, Outliers, Waylaid Crates, Writs, Reputation Unlocks, Favor Plan, Shopping Cart, Dashboard cards, Deep Analysis (`compCard`), Professor (`PATH`, `SHOP`, `BROWSE`), Goblin Finance (`View1`, `DeepDive`, `Top20` — never printing supply-ranking proxies as observed `/day` sales), Stock Book (with `<24h` launch-window warnings), Trainer Stats (hourly `%dh` formatting under `24h`), and Realm Market.

## [3.7.14] - 2026-12-11

*   **Craftsman's Writ Delivery Locations Expanded (`148/150` Confirmed):** Mined local Forever/Questie/cache databases and upstream Forever addon catalogs to confirm `15` previously unmapped Artisan writ turn-in destinations (`43/45` Artisan, `148/150` total), including **Mount Hyjal** (`Field Repair Bot 74A` -> `Kaylaena Springwhisper`), two interactive object turn-ins (`Volcanic Breastplate` -> `Scorched Dwarf`, `Ghostweave Vest` -> `An Old Tombstone`), and in-game sighted customer `Ziv'al` (`Wicked Leather Pants` in Azshara). Updated the remaining `2` unconfirmed Slot 6 writs (`Darkrune Gauntlets`, `Cenarion Herb Bag`) to `Mount Hyjal (likely)` hints and harmonized `Mukomonji`'s coordinates (`62.39, 52.85`).

## [3.7.13] - 2026-12-11

*   **Persistent Top Header Bar & Docked Writ Dump Strip:** Kept the **Mail Items** header and `[Items] [Recipients]` tab bar consistently docked at the top (`56px` compact strip on **Send Mail**; clicking **Items** switches back to Inbox cleanly). Moved **Writ Dump** and **Auto Send** out of **Mail Recipients** into their own compact bar (`MerchantMasterWritDumpBar`) docked directly underneath whichever panel is at the bottom whenever your configured **Writ Dump** character is selected in **Send Mail**.

## [3.7.12] - 2026-12-11

*   **Writ Dump Auto Send Toggle & Recipient-Scoped Visibility:** Added a saved **Auto Send** checkbox next to **Writ Dump** (when **Auto Send** is ON, clicking **Writ Dump** attaches up to `7` writs and sends immediately; when OFF, it attaches up to `7` writs and sets the `Writ Dump` subject without sending so you can review first). Both **Writ Dump** and **Auto Send** now appear only while composing mail to your configured **Writ Dump** character.

## [3.7.11] - 2026-12-11

*   **Writ Dump Recipient & 1-Click Mailbox Batch Sender:** Added a **Writ Dump** character preset under **Console -> Mail** and a **Writ Dump** button right at the mailbox (on both the Send Mail panel and the Inbox header bar when writs are in your bags). Clicking **Writ Dump** selects your configured Writ Dump character, attaches up to **7** mailable Craftsman's or Sealed Writs from your bags without using `UseContainerItem` (skipping soulbound/locked writs cleanly), sets a `Writ Dump` subject if blank, and sends the mail immediately (or shows remaining writs so you can click again for the next batch).

## [3.7.10] - 2026-12-10

*   **Auction House Tabs Mode (Console -> Settings):** Added a new **Auction House Tabs** selector in **Console -> Settings** with three options: **Fully Show** (default, keeps separate **MM Sell**, **MM Buy**, **MM Cancel**, and **Buying List** bottom tabs), **Short (1x MM)** (replaces them with a single compact **MM** tab), and **None** (hides all MerchantMaster Auction House bottom tabs cleanly).
*   **New Single "MM" Auction Hub Screen (Short Mode):** Clicking the compact **MM** tab in **Short (1x MM)** mode opens the new **MerchantMaster Auction Hub** screen with clear cards to open **MM Buy**, **MM Sell**, or **MM Cancel** (plus **Buying List** and **AH Tab Settings** shortcuts), and a top switcher bar so you can jump between **MM Buy**, **MM Sell**, **MM Cancel**, and **< Hub** without leaving the tab.

## [3.7.9] - 2026-12-10

*   **Sell Cost & Break-Even Readout (MM Sell + Tooltips):** Added your item cost basis and minimum Auction House break-even price (factoring in the dynamic AH cut) directly inside **MM Sell** and item hover tooltips so you can spot sales below cost before posting, without blocking manual undercuts or liquidation.
*   **Craft, Flip, Manual & Loot Source Clarity:** **Analytics Store** now tracks basis origin tags (`craft`, `buy`, `de`, `destroy`, `favor`, `loot`, `mixed`), **Stock Portfolio** `manualGAK` overrides keep priority, 0-cost looted stock is flagged clearly instead of triggering false craft-loss warnings, and **MM Sell** / tooltips include **Craft / Buy Cost**, **Break-Even (excl. deposit)**, per-item & batch **Est. Profit/Loss**, and below-break-even starting-bid hints.

## [3.7.8] - 2026-12-10

*   **Anti-Fake Conservative AH Wealth Valuation:** **Portfolio** (`Listed AH Value`, **Wealth Breakdown**, **Characters**, **Item Inventory**, and Dashboard **Total Portfolio Wealth**) no longer counts inflated auction listing buyouts ("fake walls") as portfolio wealth. Posted auctions are now valued at current conservative market price (capped to historical market value from Snapshot / TSM / prior-day local scan history when available, floored at vendor price, and protected against sole-seller self-echoes, absent rare BoEs, and bid-only buyouts), while keeping your raw buyout ask visible under **Your Listed Ask** in Portfolio tooltips.

## [3.7.7] - 2026-12-09

*   **Live AH Refresh Sync for Top 20 & Goblin Finance:** Fixed live Auction House refreshes (single-item refreshes and full AH scans) not updating **Goblin Finance** and **Top 20** when an older hourly `SnapshotData` entry existed (for example, showing a stale `47s` snapshot price instead of a freshly scanned `75s` price). Strictly newer live AH scans now override hourly snapshot spots, hide newly sold-out (`absent`) items, skip stale snapshot depth tiers, update the Goblin Finance header freshness badge when `_scannedAt` is newer, and refresh an open Goblin Finance / Top 20 window automatically on single-item scans.

## [3.7.6] - 2026-12-09

*   **Stock Book & Catalog Tradeable Recipe Fixes:** Fixed `8` tradeable Engineering recipes incorrectly flagged `sell=false` or `bop=true` in `Data_Recipes.lua` (**Stealthman 52**, **Ultrasafe Rechargeable Battery**, **Ultralight Goblin Glider**, **Loot-A-Rang**, **Gnomish Army Knife**, **Compact Critter Carrier**, **Swiftfeather Arrow**, and **Swiftstrike Shot**), restored live `IsItemSellable` (`bindType`) precedence in Stock Book and Goblin Finance Top 20, included recipe scroll names in Stock Book picker search, and raised the picker limit from `120` to `2500`.

## [3.7.5] - 2026-12-09

*   **Dec 8 Crafting Cost Nerfs (Wowhead 384156):** Updated all 191 affected recipes (`391` reagent updates: `350` decreased, `37` removed, `3` added, `1` increased) in `Data_Recipes.lua` across Blacksmithing (`32`), Enchanting (`18`), Engineering (`5`), Leatherworking (`35`), and Tailoring (`101`), including **Stealthman 52**, **Truesilver Conduit**, **Unsanctified Grenade**, and **Runecloth Bag** (shared with Artisan Writ `94353`).

## [3.7.4] - 2026-12-09

*   **Dec 8 Craftsman's Writ Rewards & Intro Quests:** Updated all 150 Craftsman's Writs for the Dec 8 WoW Forever patch - Journeyman (`+175` Rep, Lv 10+, up to `1g` Coin Pouch / `~75s` est.), Expert (`+225` Rep, Lv 20+, up to `2g 50s` Coin Pouch / `~1g 87s 50c` est.), and Artisan (`+300` Rep, Lv 35+, up to `6g` Coin Pouch / `~4g 50s` est.), plus `REP_ONE_TIME_QUESTS` metadata for **You're Hired!** (`+3,000` Rep, `25` Favor) and **Special Deliveries** (`+4,000` Rep, `30` Favor). Coin Pouch copper averages are 75%-cap estimates pending live in-game verification.
*   **One-Time Completion Tracking (1x/Char):** Replaced daily Writ cooldowns with permanent per-character completion tracking (`Done` column showing `Open` / `Done`, `Status: All Writs / Open Only / Done Only` sidebar filter, `C_QuestLog.IsQuestFlaggedCompleted` login sync, `QUEST_TURNED_IN` persistence, 1x/char Reputation Calculator cap, and global hover tooltip status).
*   **My Writs Inventory (`Owned` + `My Writs (N)` / `/mm mywrits`):** Added a numeric `Owned` column in the Writs table and a `My Writs (N)` top-bar toggle summing owned Writ scrolls across Bags, Bank, Mail, AH, Guild Bank, and Alts.

## [3.7.3] - 2026-12-08

*   **Permanent Anti-Lag Event & Cache Architecture:** Replaced ad-hoc opt-out filters with a complete 46-tab opt-in `TAB_EVENT_POLICY` (`SAFE_DEFAULT_TAB_POLICY` fallback), decoupled item/currency/cooldown/rep invalidation channels, made `scanGear()` skip `ownershipRev` bumps when equipped gear is unchanged, removed speculative warmer cascades outside active crafting tabs, made Goblin Finance child `Invalidate()` pure dirty-flag setters and fixed its `GetPriceDataRevision()` key and day-bucket cache keys, debounced bank-slot, Goblin Finance resize, Armory unit-stat, and Disenchant Helper refreshes, and added an all-tab CI performance invariant gate (`tests/test_perf_invariants.lua`).

## [3.7.2] - 2026-12-08

*   **Open-Window Lag Spike Hotfix:** Stopped passive `GET_ITEM_INFO_RECEIVED`, `CURRENCY_DISPLAY_UPDATE`, `SPELL_UPDATE_COOLDOWN`, and non-market bag/ownership events from wiping Goblin Finance and Stock Book caches, redrawing idle market charts, or re-triggering background cache warm cascades while MerchantMaster is open.

## [3.7.1] - 2026-12-08

*   **Darkmoon Tickets Rep-Cap Disclaimer:** Added an always-visible single-character reputation lockout disclaimer inside the Ticket Calculator and row tooltips explaining that Tier 1-4 turn-ins lock out at Neutral 500-2,500 rep (max 5-300 tickets per character) and cannot complete 1,200 tickets with one item alone on a single character (finish past cap with Tier 5 items or split across alts).

## [3.7.0] - 2026-12-08

*   **Darkmoon Faire Prize Tickets (`/mm darkmoon` / `/mm dmf`):** Added a Craftsman's-Writs-style overview comparing side-by-side **Buy AH** vs **Craft Cost**, **Prof / Skill**, **Tier** (T1-T4 Neutral rep lockout caps and unlimited T5 repeats), **c/Tix** efficiency ranking, **+ Craft** / **+ Buy** Unified Shopping List integration, and a built-in Selected-Item Ticket Calculator (`50` / `1,200` / custom targets).
*   **Goblin Finance & Stock Book (`/mm finance` / `/mm stockbook`):** Added the multi-view market terminal (**View 1** market overview, **View 2** 2x2 grid, **Top 20** movers, and **Deep Dive** candles, technical indicators, and AH ask ladder) scaled for widescreen displays, alongside the **Stock Book** holdings ledger.
*   **Buying Owned Scope (`Owned ALL` / `Owned This Char` / `Owned No`) & Refresh:** Added per-character bank and mail filtering when calculating buying quantities, plus in-page item and reagent refresh buttons.
*   **AH Cancel Performance & Payout Fixes:** Eliminated Auction House cancel lag while MerchantMaster is open, fixed the 50x sold payout bug, and streamlined the cancel table layout.

## [3.6.0] - 2026-12-04

*   **MerchantMaster Armory & Spell-School Optimizer:** Added the interactive **Armory** tab (`/mm armory`, now under **Progress & Ledger**) with a 3D dressed paper-doll panel (grounded character, separate weapon shelf, compact stats), live Forever stat hydration, Wishlist stars, and balanced **Min Cost** / **Item** comparison columns.
*   **Full 7x24 Heatmaps, Deep Analysis Navigation & Fast Equipment Toggle:** Fixed truncated 7x24 heatmap exports (`Elixir of Ferocity` and full equipment coverage), enlarged compact heatmap popovers (`280px`) with mouse-wheel zoom and `HEAT24` fallback, added **Deep Analysis** to the sidebar (`#21`) with a live header item search bar and Right-Click shortcuts across all item tables, and added an **Equipment: Off / On** toggle in **All Items** and **Console -> Settings** (off by default to skip loading ~13,000 equipment items unless needed).
*   **Baron Stock Portfolio, Docked Vendor Helper & Craft Speed:** Added GAK / 5% AH break-even Portfolio tracking (`/mm stocks`), a docked Vendor Helper beside Blizzard merchants, Craft Speed & Profit/hr cards in Deep Analysis, 7-day snapshot trend charts, and a compact circular Minimized HUD.
*   **Sidebar Cleanup:** Removed **Shopping Basket** from the **Overview** sidebar rail while keeping the header shopping cart button intact.

## [3.5.2] - 2026-11-29

*   **Watchlist Portfolio Columns:** Added **Portfolio Amount**, **Portfolio**, and **Portfolio Change** columns directly after **AH Price** on the Watchlist table and in row tooltips, tracking total units held across your portfolio (bags, bank, mail, in-transit alt mail, open AH lots, gear, and guild bank), total current AH holding value, and the 24-hour percentage impact on your overall Portfolio value in green/red.

## [3.5.1] - 2026-11-29

*   **Watchlist Price Direction Colors:** Standardized Watchlist price colors across both items and recipes so rising prices show in green and falling prices show in red on `AH Price`, `24h Chg`, `24h Trend`, `7d Trend`, `7d Chg`, and hover tooltips.
*   **GoblinTV Staggered Stock Rail Transitions:** Added a zero-`OnUpdate`, native C++ `AnimationGroup` 50ms staggered ladder slide-out (right) and slide-in (left) transition to GoblinTV's right-hand stocks rail on auto-page rotation (`8s`) and filter switches, clipped cleanly to the rail frame and automatically paused while hovered.

## [3.5.0] - 2026-11-29

*   **Ledger Services Tracking (Trades, Enchants/Lockpicking & Material Mail):** Tracks crafting, enchanting, and lockpicking services across player trades (including two-sided swaps and Slot 7 Will Not Be Traded enchants/Pick Lock) and customer material mail (`MAIL_ITEM`), with dynamic custody-pool cost accounting, automatic **Pending Services** detection and confirmation modal, manual **Link / Unlink Service** controls, and a dedicated **Services** Ledger filter.
*   **MM Sell Polish, Orderbook Depth & Independent Status Bar:** Added subtle orderbook depth shading on the live listings table, gold/silver/copper coin icons on Unit Price and Starting Bid inputs, cleaner Price/Item summaries without redundant net labels, and separate status bars so MM Sell post confirmations and Buyer List alerts stay independent when switching tabs.
*   **Window Opacity Control:** Added a live opacity slider and preset popover in the header bar with reliable click handling so you can adjust window transparency without losing focus.
*   **Disenchant Sniper Reliability & Button Press Stability:** Improved Disenchant Sniper multi-lot buying, instant `UI_ERROR_MESSAGE` recovery, live-check refreshes, and browse throughput, and eliminated button label/icon drift across themes.
*   **Orc Peon Crafting Task Sounds & Streamlined Sound Console:** Added Orc Peon voice lines for the Crafting Task List (open, craft start, and `"Work complete"` on finishing the final craft, with an independent cooldown) and streamlined **Console -> Sounds** to Race, Gender, Sound Channel, and the 3-button Live Soundboard.

## [3.4.1] - 2026-11-28

*   **Internal Alt-to-Alt Mail in Portfolio & Wealth:** Items and gold mailed between your own characters (including saved **Mail Recipients** and returned alt mail via `ReturnInboxItem`) stay tracked under Portfolio Mail and Liquid Gold until the recipient opens their mailbox, with exact wealth conservation and zero double-counting.
*   **Deep Analysis Full-Width Initial Open:** Fixed first-open viewport sizing so **Deep Analysis** cards, 24h/7d trend charts, and heatmap timing drawers render across the full window width on 1440p and wide displays without needing to navigate back and forth.
*   **Watchlist Recipe vs Standalone Item Separation:** Starring a craftable item from **All Items** now tracks the standalone item (market price, AH deals, and buy dips), while starring from recipes tracks the recipe (craft cost and net profit), so both can coexist and be searched by output item name.

## [3.4.0] - 2026-11-28

*   **Goblin Baron Visual Overhaul & Smooth Charts:** Polished window chrome, typography, button skins, subtle micro-animations, smooth monotone price/profit curves with area gradients, 7x24 heatmaps, full-height sidebar vignette with gold section dividers, translucent Auction House scan halo, streamlined 6-tab Console layout, and compact tooltips by default.
*   **WoW Classic Race Voices & UI Sound System:** Added classic race voice greetings and theme-matched UI sound feedback.
*   **Multi-View Performance & Memory Overhaul:** Eliminated render bottlenecks across Pricing, Console, Today's Overview, Analytics, and 1-300 Leveling; added lazy Console loading, 60-second memory-usage throttling, bounded table sizing, bounded 7x24 heatmap caching, and lossless seller-stats compaction.
*   **MM Sell & OrderFlow Workflow Upgrades:** `MM Sell` now clears the top-left slot cleanly, refreshes the active item in place, and shows an **All Posted!** state when finished; OrderFlow adds a **Collect Refresh** button with tighter Buy, Collect, and Inventory synchronization.
*   **WoW Forever 16-Slot Mailbox Sync, Wealth Lock & `/mm mergechar`:** Upgraded all mailbox scanners for WoW Forever's 16-slot attachments, partially looted multi-item mails, and loaded `"Retrieving data"` item mails; wired `Mail Items -> Refresh` to update Portfolio ownership and retired stale `>= 1h` AH transit entries; locked daily and 24-hour intraday net-worth history; and added `/mm mergechar` to merge legacy single-word character keys into full `First Surname` entries.

## [3.3.7] - 2026-11-28

*   **Accurate `Restart WoW to Load` & `Database Cleared` Status Detection:** **MerchantMasterSync** and **Console -> Database** now check whether `MerchantMaster_Snapshots` is already enabled in `Esc -> AddOns` before warning that it is unchecked, telling players clearly when a full game restart is needed to pick up a restored add-on folder, and showing **Database Cleared** cleanly whenever data was cleared via **MerchantMasterSync**.

## [3.3.6] - 2026-11-28

*   **Fixed `MerchantMasterSync` Early-Load `In-Sync` Detection:** Fixed a load-order issue where synced snapshots loaded in WoW (showing `Snap <age>` in the top capsule) while Console -> **MerchantMasterSync** still showed **Install**. The **MerchantMasterSync** tab now detects loaded snapshot data reliably and displays green **In-Sync** immediately.
*   **Moved Price Refresh Mode to `Console -> Settings -> Database Price Information`:** Simplified **MerchantMasterSync** to focus solely on sync status (`Install` / `In-Sync`) and moved the 3-way price source selector into a dedicated **Database Price Information** section inside **Console -> Settings** (`Manual`, `TSM Tool Sync`, and `MerchantMasterSync`), blocking **TSM Tool Sync** with a clear error if TSM is not installed and referring players to **MerchantMasterSync** if data is not synced yet.

## [3.3.5] - 2026-11-28

*   **MerchantMasterSync Apple-Style Tab (`/mm snapshots`):** Replaced the CLI wall on Console's **Snapshot Sync** tab with the clean **MerchantMasterSync** experience featuring a centered status orb (**Install** before setup, glowing green **In Sync** once active), a one-click **Install** release link for the new portable **MerchantMasterSync** desktop tray app (Windows, Linux, and macOS), the compact 3-way **Price Refresh Mode** bar (`Local Snapshot` | `TSM Light` | `None (Manual AH)`), and a collapsed-by-default **Terminal / Advanced** drawer for command-line power users.

## [3.3.4] - 2026-11-27

*   **GoblinTV Broadcast Overview & Neutral Volume Bars:** Added the multi-pane **GoblinTV** overview (`Today's Overview`), unified `GoblinTV | Morning Brief | Market Pulse` switcher, and neutral-blue volume histogram bars across price and profit charts (reserving green/red strictly for price direction).
*   **Unified Canonical Market Pricing Across Every Page:** Synchronized `Pricing.lua` so Today's Overview, Portfolio, Deep Analysis, Watchlist, All Items, SuperList, Crafting, Sniper, MM Sell, and Hover Tooltips all display one canonical latest-scan AH price across Manual AH, Snapshot Sync, and TSM Light.
*   **MM Sell Redesign & Auction House Buy List Banner:** Moved **Deposit** into its own frame underneath duration matching vendor value, standardized font sizes across **Deposit**, **Price per Item**, **Auction House Cut**, and **Total Price**, added card contrast/dividers in **MM Sell**, and mounted a quick **Buy List** extension banner beside **MM Sell** on the Auction House frame.
*   **Zero-API-Key Snapshot Sync (Windows, Linux / Steam Deck & macOS):** Replaced the old per-user Battle.net API builder tab inside Console with **Snapshot Sync** (`/mm snapshots`) and the 3-way **Price Refresh Mode** (`Local Snapshot` | `TSM Light` | `None (Manual AH)`). Players install **Snapshot Sync** with zero Battle.net API keys to pull incremental updates automatically from the public GitHub feed (`JustBenji/MerchantMaster-SnapshotData`), with preview (`--check-only`), rebuild (`--force`), and turn-off (`uninstall-task`) commands.
*   **Console Tooltip Setup, Enhanced Mail Safety & Disenchant Catalog Expansion:** Expanded WoW Forever Disenchant metadata, added **Console -> Tooltip Setup** (`/mm tooltips`) with live item preview, and upgraded Mail Helper and Sniper workflows.

## [3.3.3] - 2026-11-27

*   **Disenchant 1-to-1 Cost Carryover & Indirect Profit Tracking:** Disenchanting now transfers the broken item's cost directly onto its output shards, dust, or essence instead of stamping market value and recording false losses when you sell those materials. On load, MerchantMaster automatically replays legacy `v3.3.2` ledgers to repair past sales, tags entries with `via DE: <Item>` in the Ledger and Recent AH Sales feed, and reports indirect disenchant profits in **Deep Analysis** and Item details without double-counting.
*   **24-Hour Ledger Total Wealth Chart:** Computes all 24 rolling hourly wealth points directly from timestamped ledger cashflows (`AH_SELL`, AH fees, lost deposits, writ and crate turn-ins, quest and loot gold, repairs, and postage) while keeping buys, crafts, and disenchants wealth-neutral, showing a full 24-hour curve even right after midnight or across quiet hours.
*   **Unified 280px Right-Side Mailbox Dock:** Removed the obstructed bottom bar below `MailFrame`'s tabs, widened **Mail Recipients** to `280px` with a strictly bounded `Saved:` pill, and docked **Mail Helper** right alongside the Mailbox on both **Send Mail** and **Inbox**.
*   **WoW Forever Professions Disenchant Helper Icon:** Anchored the **Disenchant Helper** launcher directly onto `ProfessionsFrame.BookPage` beside **Disenchant** at a high frame level so it renders visibly on top of Blizzard's Professions window.
*   **Top Header Refresh Pill (`TSM` / `Snap` / `AH` + Age):** Widened the Goblin Baron header status capsule so full refresh tags (`TSM <age>`, `Snap <age>`, `AH <age>`) never truncate, and added both Snapshot and Manual AH timestamps to its hover tooltip.
*   **TSM Light Mode Clarity & Local App Note:** Clarified the **TSM Light Mode** note to highlight its hourly table-refresh benefit with zero local snapshot files and to state that enabling it requires both the **TradeSkillMaster** addon and the **TSM Desktop App** installed locally (per TSM's setup guide).
*   **Deep Analysis Hot/Cold Sales Heat Strip:** Displays a color-graded hot/cold sales heat line right above the fold inside the **Competition** card in both Snapshot mode (`24h` hourly strip) and Standalone / TSM mode (`Cold -> Hot` spectrum bar).
*   **Auto-Refreshing `MM Sell` Workstation & Crafter `Collect All`:** `MM Sell` now refreshes live AH prices whenever you open the tab or load an item (with guarded retry if the AH is throttled or busy) and aligns its top panel into 3 balanced zones with larger `Deposit` and `Total Price` metrics plus side-by-side `[Match] [-1c] [-1s] [-1%]` rule toggles. **Crafter Helper** adds a **Collect All** / **Stop** workflow for batch looting needed craft items at the Bank and Mailbox.

## [3.3.2] - 2026-11-26

*   **Morning Brief Dashboard, Hourly Wealth & 1440p Scaling:** Rebuilt Today's Overview around side-by-side Profit and Hourly/Daily Wealth charts (`24h`, `7d`, `14d`, `30d`), strict `AH_SELL` KPIs, Reagent Price-Drop Alerts (10%+ dips on reagents for your top crafts), a scrollable recent AH sales feed, and automatic wide-window scaling (`2240x1300`) on 1440p displays while keeping 1080p dimensions unchanged.
*   **Favorites Watchlist & Star Toggles:** Added a dedicated **Watchlist** view (`/mm watchlist`, `/mm fav`, `/mm favorites`) tracking starred recipes and standalone items side by side with `All`, `Recipes`, `Items`, `Profitable`, and `Price Drop` filters, live profit/margin columns, and synced star toggles in **Quick Look** and **Deep Analysis**.
*   **Visual-First Deep Analysis:** Upgraded Deep Analysis with dual `24h` and `7d` trend charts (collapsing to a 44px Vendor Floor / Live AH / 24h Deposit strip when fewer than 2 scans exist), a 3-bar **Profit Waterfall** (`Craft Cost`, `Net AH Sale`, `Net Profit`) for recipes, **Reagent Cost Share** percentage bars with clickable drill-down, a 4-tier **Demand Heat** bar, and **Personal Ledger** horizon bars with cross-alt stock chips (`Bags`, `Bank`, `Mail`, `AH`).
*   **All Items Visual Polish:** Added subtle horizontal row separators, a lighter top filter card, aligned header and filter pill rows across 14 profession/category pills, and Quick Look favorite star integration.
*   **Enchanting Disenchant Helper Launcher:** Mounted a direct **Disenchant Helper** button onto Blizzard's Enchanting Professions book and Craft windows (combat-safe and secret-value-safe) so enchanters can open the bag disenchant queue without typing `/mm dehelper`.
*   **Mailbox Preset Recipients, `Console -> Mail` & Send Safety Net:** Added saved recipient presets (`Bank`, `Auction`, `Main Crafter`, and profession alts) with WoW Forever `First Surname` normalization, quick-pick buttons docked to the Send Mail tab, a dedicated **Console -> Mail** (`/mm mail`) configuration view, and an unsaved-recipient confirmation dialog before mailing items to an address outside your saved list (gold-only mail continues using Blizzard's built-in confirmation).
*   **Split Snapshot Settings & On-Disk Database Storage:** Split **Console -> Snapshot Settings** (`/mm snapshots`) into side-by-side **Windows** (PowerShell) and **Linux / Steam Deck** (`install_linux.py`) / macOS panels, added an **AH Snapshot Storage (On Disk)** card inside **Console -> Database** (`SQLite DB`, `WAL`, `SHM`, `Sync Log`, row counts, active DB path, and combined Disk + SavedVariables total), and added clear detection when `MerchantMaster_Snapshots` is installed on disk but unchecked in **Esc -> AddOns**.
*   **Optional TSM Light Mode Toggle (`Console -> Snapshot Settings`):** Added an opt-in **TSM Light Mode** switch (off by default; MerchantMaster remains 100% standalone) so players who already run the TSM app can pull hourly refreshed "recent" prices without local snapshot files, while 7x24 heatmaps, 24h hourly curves, and 6-tier buyout depth remain exclusive to `MerchantMaster_Snapshots`.
*   **Market Data Analyzer Positioning & Goblin Baron Visual Showcase:** Updated `MerchantMaster.toc` notes and rewrote `README.md` to focus on MerchantMaster's market data analysis, five core everyday helpers, niche/power tools, and a 17-screenshot Goblin Baron visual walkthrough.

## v3.3.1 — Always-Visible Snapshot Settings & Cross-Platform Helper Setup

*   **Always-Visible Console -> Snapshot Settings (`/mm snapshots`):** Renamed Console's **Setup** sub-tab to **Snapshot Settings** and made it always accessible (including via `/mm snapshots`, `/mm snapshot`, and `/mm setup`), even when playing 100% standalone.
*   **Standalone Cross-Platform Setup Guide:** When the optional Snapshot Helper is not installed, **Snapshot Settings** displays clear 3-step instructions and copyable 1-line install commands for **Windows**, **Linux / Steam Deck** (`install_linux.py`), and **macOS**, while continuing to keep Snapshot Storage KPI, SQLite Database rows, and `[Scan Snapshot]` buttons cleanly hidden standalone.
*   **OS-Aware Command Builder & Live Folder Summary:** When the Snapshot Helper is installed, **Snapshot Settings** displays the active **Database Folder** and **WoW AddOn Folder** paths and adds an **OS** selector (`Windows`, `Linux`, `macOS`) to generate OS-accurate GUI, config, and masked API key commands.
*   **Built-In WoW Forever Server Presets:** Added all 13 WoW Forever server presets directly in `ConsoleEngine.lua` as a standalone and older-companion fallback.

## v3.3.0 — Initial Standalone Public Release (WoW Forever `16001`)

### Standalone Live Auction House & First-Run Experience
*   **Full Standalone Mode:** All headline views—**Dashboard (Daily Velocity Crafts)**, **Profit Spread**, **Gap Sniper**, **Vendor Sniper**, **Outliers**, **All Recipes**, **Craftsman's Writs**, **Waylaid Crates**, **Professor 1-300 Leveling**, **MM Sell**, and **Analytics Ledger**—work directly from in-game Live AH scans with zero external setup or third-party addon dependencies.
*   **Live AH Velocity & Baseline Pricing:** Added local scan-pair velocity (`Sales / Day` from scans spaced 15+ minutes apart) feeding **Profit Spread**, Dashboard daily profit estimates, and **Professor** Smart Mode, plus median historical reference pricing (`ahDaily` / `ahHistory`) powering **Gap Sniper**.
*   **Clear Cold-Start & First-Scan Guidance:** Replaced misleading ready indicators on empty profiles with an amber **No AH Scan Yet** header status, an explicit **Scan AH** button, a dismissible 2-step Dashboard onboarding card (including an option to disable auto-opening at the Auction House), and clear warm-up guidance in **Gap Sniper** and **Profit Spread** until 2+ scans are recorded.
*   **Slash Help & Blizzard Settings:** Added `/mm help` (and `/mm ?`), helpful usage hints on unknown `/mm` arguments, and updated Blizzard **Options > AddOns > MerchantMaster** controls and command reference.

### Visual Polish, Fonts & Localization
*   **Bundled Static `Inter` Font (`SIL OFL 1.1`):** Unified typography across all panels on unmodified official `Inter-Regular.ttf` and `Inter-SemiBold.ttf`, with automatic `STANDARD_TEXT_FONT` fallback on non-Latin game clients (`ruRU`, `koKR`, `zhCN`, `zhTW`) and refined spacing across **Goblin Baron** KPI cards and table headers.
*   **UI Skins & Table Styles:** Set **Goblin Baron** as the default skin and signature style, with **Human**, **Night Elf**, **Orc**, **Undead**, and **Modern Glass** (Dark/Light) available as extra optional themes alongside table styles (**Ruled Lines**, **Deep Well**, and **Card Strips**) and optimized textures for faster loading and smaller downloads.

### Privacy, Performance & Extensibility
*   **Privacy-Safe Debug Bundle:** **Console -> Perf & Debug -> Generate Debug Bundle** now enables **Redact Names** by default, masking character and realm names for safe sharing in bug reports while reporting live addon version and WoW Forever build metadata.
*   **Clean SavedVariables & Reduced Reload Overhead:** Simplified SavedVariables to `MerchantMasterDB` and `MerchantMasterLedgerDB` (with lossless one-time migration of existing Professor leveling settings), ensuring fresh installs start completely empty.
*   **Versioned Companion API (`MerchantMasterAPI` v1):** Added clean, opt-in extension hooks (`RegisterSnapshotExtension`, `RegisterMapPins`) so optional local companions stay cleanly decoupled while standalone players see zero inactive clutter.
