# MerchantMaster Design System

Authoritative developer reference for MerchantMaster UI architecture, tokens, typography, controls, skins, window chrome, tables, charts, and tooltips. All rules below reflect the shipped WoW Classic / Forever Lua 5.1 codebase (`UI_Theme.lua`, `UI_Window.lua`, `UI_AHSellTab.lua`, `UI_Sniper.lua`, `MerchantMaster.lua`, `MarketScan.lua`, `Analytics/Chart.lua`, `Analytics/Tooltips.lua`).

---

## 1. Theme Architecture & Palette Tokens (`UI_Theme.lua`)

MerchantMaster supports **Modern Glass** (`standard`, with live `dark` and `light` modes) and **5 Warcraft skins** (`Theme.UI_SKINS`, with `Theme.DEFAULT_SKIN = "goblin"`):

| Key | Label | Mode Behavior | Primary Asset Root |
|---|---|---|---|
| `goblin` | Goblin (Trade Baron) | Always `"dark"` | `Assets\skins\goblin\` |
| `human` | Human (Stormwind) | Always `"dark"` | `Assets\skins\human\` |
| `night_elf` | Night Elf (Kaldorei) | Always `"dark"` | `Assets\skins\night_elf\` |
| `orc` | Orc (Orgrimmar) | Always `"dark"` | `Assets\skins\orc\` |
| `undead` | Undead (Forsaken) | Always `"dark"` | `Assets\skins\undead\` |
| `standard` | Modern Glass | `dark` or `light` | `Assets\apple\` |

### Mode & Skin Lifecycle APIs
- `Theme.GetSkin()` -> active skin key; `Theme.IsCustomSkin()` -> `currentSkin ~= "standard"`.
- `Theme.GetMode()` -> returns `"dark"` or `"light"` on `standard`, and always `"dark"` on Warcraft skins so `mode == "light"` ink branches stay valid.
- `Theme.GetUserMode()` -> returns the player's persisted Dark/Light choice restored when returning to `standard`.
- `Theme.GetActivePalette()` -> returns active palette table (`Theme.SKIN_PALETTES[skin]` or `Theme.PALETTES[mode]`), synced into `Theme.COLORS` and `Theme.PALETTE`.
- `Theme.SetSkin(skinKey, silent)`, `Theme.SetMode(mode, silent)`, `Theme.ToggleMode()`, `Theme.SetTableStyle(styleKey, silent)`.
- `Theme.RegisterWidget(widget, applyFn)` -> registers dynamic theme repaint callbacks; call `Theme.ApplySavedSettings(mode, tableStyle, skinKey, deferRepaint)` at boot and `Theme.FlushPendingRepaint()` when ready.
- `Theme.GetSkinAsset(skinKey, name)` -> resolves `Assets\skins\<skinKey>\<name>` for painted `.blp`/`.tga` skin art (`rail_h`, `rail_v`, `corner`, `crest`, `surface`, `sidebar_bg`, `header_bg`, `header_tile`, `panel_hdr`, `nav_active`, `socket`, `kpi_bg`, `cta_bg`, `cart_medallion`).
- Never hardcode raw `"Assets\\..."` paths in views; resolve through `Theme.ASSETS` or `Theme.GetSkinAsset(...)`.

### Verified Core Palette Tokens

| Token | Modern Glass Dark | Modern Glass Light | Goblin (Trade Baron) | Usage |
|---|---|---|---|---|
| `winBg` | `{0.110, 0.110, 0.118, 0.99}` (`#1C1C1E`) | `{0.949, 0.949, 0.969, 0.99}` (`#F2F2F7`) | `#0d261a` (`0.051, 0.149, 0.102`) | Window backdrop |
| `sidebarBg` | `{0.125, 0.133, 0.160, 0.97}` | `{0.935, 0.938, 0.956, 0.97}` | `#5c0c1c` (`0.361, 0.047, 0.110`) | Left navigation rail |
| `toolbarBg` | `{0.149, 0.149, 0.165, 0.95}` (`#26262A`) | `{0.949, 0.949, 0.969, 0.96}` (`#F2F2F7`) | `#29050c` (`0.161, 0.020, 0.047`) | Header / toolbar substrate |
| `cardBg` | `{0.173, 0.173, 0.180, 1.00}` (`#2C2C2E`) | `{1.000, 1.000, 1.000, 1.00}` (`#FFFFFF`) | `#0d261a` | Primary cards / wells |
| `cardAltBg` | `{0.204, 0.204, 0.220, 1.00}` (`#343438`) | `{0.949, 0.949, 0.969, 1.00}` (`#F2F2F7`) | `#091c13` | Recessed wells / alternating rows |
| `cardHover` | `{0.224, 0.224, 0.239, 1.00}` (`#39393D`) | `{0.898, 0.898, 0.918, 1.00}` (`#E5E5EA`) | `#164029` | Hover elevation |
| `pillTrack` | `{1, 1, 1, 0.08}` | `{0, 0, 0, 0.075}` | `{0, 0, 0, 0.42}` | Unselected track / pill base |
| `pillThumb` | `{1, 1, 1, 0.17}` | `{1, 1, 1, 1.00}` | `#1e7f4b` (`alpha 0.96`) | Active segment / switch thumb |
| `text` | `{1, 1, 1, 1}` (`#FFFFFF`) | `{0, 0, 0, 1}` (`#000000`) | `#f5eedc` | Primary ink |
| `textSecondary` | `{0.922, 0.922, 0.961, 0.62}` | `{0.235, 0.235, 0.263, 0.76}` | `#d3dcd5` | Secondary labels / headers |
| `textMuted` | `{0.682, 0.682, 0.698, 1}` (`#AEAEB2`) | `{0.369, 0.384, 0.416, 1}` (`#5E626A`) | `#a9b8ae` | Muted dashes (`>= 4.5:1`) |
| `accentBlue` | `{0.000, 0.569, 1.000, 1}` (`#0091FF`) | `{0.000, 0.533, 1.000, 1}` (`#0088FF`) | `#4dc6f7` | Primary action / sky series |
| `textBlue` | `{0.361, 0.722, 1.000, 1}` (`#5CB8FF`) | `{0.000, 0.384, 0.800, 1}` (`#0062CC`) | `#4dc6f7` | High-contrast blue text |
| `accentGreen` | `{0.188, 0.820, 0.345, 1}` (`#30D158`) | `{0.000, 0.478, 0.169, 1}` (`#007A2B`) | `#5ff9ad` | Positive P&L / active confirm |
| `accentOrange` | `{1.000, 0.573, 0.188, 1}` (`#FF9230`) | `{0.702, 0.290, 0.000, 1}` (`#B34A00`) | `#f7a93c` | Warnings / craft cost series |
| `accentRed` | `{1.000, 0.380, 0.396, 1}` (`#FF6165`) | `{0.722, 0.078, 0.102, 1}` (`#B8141A`) | `#ff8a9a` | Negative P&L / danger |
| `accentPurple` | `{0.918, 0.553, 1.000, 1}` (`#EA8DFF`) | `{0.620, 0.125, 0.706, 1}` | `#d6a8ff` | Arcane / sub-craft series |
| `gold` / `hexGold` | `{1.0, 0.82, 0.20, 1}` / `ffd60a` | `{0.74, 0.52, 0.04, 1}` / `8a5a00` | `#f7d57c` / `f7d57c` | Gold coin / header ink |
| `frameBorder` | (standard omits) | (standard omits) | `#c0902e` | Warcraft outer brass trim |
| `frameInnerBorder` | (standard omits) | (standard omits) | `#4f370c` | Warcraft inner dark bevel |
| `socketBorder` | (standard omits) | (standard omits) | `#d4a23e` | Item socket trim |

Other Warcraft skin accents (`Theme.SKIN_PALETTES`):
- `human`: win `#232833`, sidebar `#161a22`, toolbar `#132446`, accent `#7ab0f5`, frameBorder `#b98a2e`, gold `#fad87a`.
- `night_elf`: win `#111e2e`, sidebar `#0c1522`, toolbar `#211a33`, accent `#67e8f9`, frameBorder `#7b8ea8`, gold `#cfdbe8`.
- `orc`: win `#1a1412`, sidebar `#120e0d`, toolbar `#2b1b14`, accent `#dfa64b`, frameBorder `#9c6828`, gold `#f6c854`.
- `undead`: win `#141922`, sidebar `#0d1117`, toolbar `#1c2330`, accent `#62cfc8`, frameBorder `#647184`, gold `#e6dcc6`.

### Text & Hex Translation
- Use `Theme.ThemeText(str)` or `Theme.AutoThemeText(fs)` / `Theme.AutoThemeCells(row)` for `|cffRRGGBB...|r` strings so cached or model-generated colors adapt across Light, Dark, and Warcraft skins.
- Always call `Theme.LiftTooltip(GameTooltip)` when populating `GameTooltip` / `ItemRefTooltip` (and after async appends): WoW tooltips retain a dark backdrop even in Light mode, so Light-palette hex inks must be lifted back to Dark-palette inks.

---

## 2. 5-Step Type Scale & Numeric Formatting

All UI typography uses `Theme.TYPE_SCALE` (`UI_Theme.lua`) with bundled `Inter-Regular.ttf` and `Inter-SemiBold.ttf` (`Fonts\ARIALN.TTF` fallback; `STANDARD_TEXT_FONT` automatic fallback for `ruRU`, `koKR`, `zhCN`, `zhTW` via `Theme.ShouldUseLocaleFallback`):

| Scale Token | Size (pt) | Primary Role |
|---|---|---|
| `micro` | `10` | Axis ticks, helper captions, metadata tags, compact badges |
| `body` | `11` | Table cells, column headers, filter pills, sub-tabs, presets |
| `title` | `12` | Default buttons, inputs, card titles, dropdown rows, empty states |
| `heading` | `15` | Panel/chart titles, custom skin window headers |
| `kpi` | `20` | Primary KPI values (`26pt` allowed only on oversized Modern Glass KPI cards) |

### Font Rules
- Always set typography via `Theme.ApplyFont(fs, sizeOrKey, weight, flags)` (supports `"micro"`, `"body"`, `"title"`, `"heading"`, `"kpi"`, rounds fractional numbers to nearest integer >= 1, validates outline flags, and clears shadow via `SetShadowOffset(0, 0)` + `SetShadowColor(0, 0, 0, 0)`).
- Never create local `applyFont` clones that bypass `Theme.ApplyFont` or emit unrounded fractional sizes.
- Format tabular quantities and currency through `Theme.FormatMoneyText(copper, signed, noCopperWhenGold, modeOverride)`, `Theme.FormatMoneyFable`, `Theme.CommaInt`, `Theme.FormatNumber`, `Theme.FormatGold`, and `Theme.FormatSalesPerDay` (supports `"compact"`, `"no_copper"`, `"full_fixed"` price display modes).

---

## 3. Button & Interactive Control Contract (`UI_Theme.lua`, `UI_Sniper.lua`)

### Surface & Shape Grammar
- **Modern Glass (`standard`):** Supports `pill` (`pill_fill` / `pill_stroke` 3-slice capsule) for primary CTAs, switches, and badges, and `glass_r8` / `glass_r10` / `glass_r12` / `glass_r16` / `glass_r22` 9-slice surfaces (`Theme.NineApple`).
- **Custom Skins (`Theme.IsCustomSkin() == true`):** Interactive buttons (`attachApplePlate`, excluding `variant == "badge"`) switch automatically from `pill` to `glass_r8` with clamped corner size:
  - `cornerSize = math.max(2, math.min(6, math.floor(h * 0.35)))`
  - Opaque fill (`0.94..0.96` alpha) and mandatory 1px `frameBorder` / `frameInnerBorder` stroke so buttons never sink into dark textures.
- **Supported Button Variants:** `primary`, `secondary`, `danger`, `ghost`, `badge` (plus `opts.active`, `opts.border`, `opts.readableDisabled`, `opts.noPressFeedback`, `opts.dropdown`, `opts.icon`).

### Zero-Drift Anchor & Click Contract (CRITICAL)
WoW's C++ `CSimpleButton` natively shifts a bound FontString by `PushedTextOffset` (`+1.565, -1.565`) when pressed and subtracts it on release. If Lua also shifts `SetPoint` on `OnMouseDown` or re-reads `GetPoint()` while shifted, button labels walk diagonally up and left across clicks and pooled row recycles.

Every custom/skinned button MUST enforce ALL four rules:
1. **Zero Native Push Offset:** Call `if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end` at creation and inside `Theme.AttachButtonPressFeedback`, `Theme.SkinButton`, `Theme.CreatePlateButton`, `Theme.CreateWindowControlButton`, `Theme.CreateSegmentedControl`, `Theme.CreateBrowserTab`, and any standalone framed button (`UI_AHSellTab.makeFramedBtn`, `UI_Window` presets, `UI_Sniper` controls).
2. **Immutable Canonical Anchors (`_mmCanonPts`):** `Theme.AttachButtonPressFeedback` snapshots un-shifted anchors ONCE (`state._mmCanonPts`, `btn._mmCanonPts`, `r._mmCanonPts`), never re-sampling shifted `GetPoint()` inside `OnMouseDown`. Relative icon+text targets are tracked in `_mmCanonSet` so chained regions move in lockstep without double-shifting. Legitimate external anchor topology edits (`sameAnchorTopology`) are preserved while pixel drift self-heals (`regionMatchesCanon`) with zero `SetPoint` churn at rest.
3. **Combat-Safe Per-Region Restoration & Pooled Row Reset:** Release paths check `IsProtected` per region (allowing unprotected FontStrings to restore even if combat begins mid-click). Pooled tables (`UI_Sniper.createPooledTable`) MUST call `btn._mmResetPressFeedback(btn)` whenever a row hides, disables (`not enabled`), or rebinds to a different deal key (`row._boundDealKey ~= dealKey`), and NEVER double-hook `CreatePlateButton` with custom press-shift hooks.
4. **Scroll/Update No-Op Guards:** In `Theme.SkinButton`, `b:SetText(t)` releases press shift first and calls `self._mmRefreshPressBase(self)` when an icon re-layouts; `b:SetVariant(v)`, `b:SetActive(on)`, and `b:SetEnabled(en)` / `Disable()` / `Enable()` early-return when state and painted skin/mode match (`Disable` / `SetEnabled(false)` calls `_mmResetPressFeedback` before disabling).

### Window Control Buttons (`Theme.CreateWindowControlButton`)
Shared `26x26` `glass_r8` header controls (`cornerSize = math.max(2, math.min(6, math.floor(h * 0.35)))`):
- `opacity` (aliases `alpha`, `transparency`, tooltip `"Window Opacity"`): `10x10` 6-part vector frame (`1.5px` border + solid left fill `_alphaMul = 0.92` + translucent right half `_alphaMul = 0.28`, zero FontStrings).
- `minimize` (alias `min`): `10x2` vector bar.
- `maximize` (aliases `max`, `zoom`): `9x9` hollow vector box (`2px` top bar, `1.5px` side/bottom strokes).
- `close`: `11x11` `icon_close` texture with crimson hover interpolation.
- `settings` (`gear`) / `pin` (`lock`): `12x12` `icon_gear` / `icon_lock`.
- All vector `glyphParts` tint cleanly in `applyColors()` alongside press/hover states and skin switches.

### Other Core Primitives (`UI_Theme.lua`)
- `Theme.SkinCheckButton(cb, opts)`: `34x18` Apple pill switch (`pill_fill` track + mandatory `pill_stroke` track border + `14x14` `circle_fill` knob, `0.12s` ease).
- `Theme.StyleEditBox(box, opts)`: `pill` (or `glass_r8` when `pill = false`), `accentBlue` focus ring, optional clear button.
- `Theme.CreateSegmentedControl` / `Theme.CreateSubTabBar`: auto-switches between `pill` (`standard`) and `glass_r8` + `frameBorder` (`IsCustomSkin()`), measuring label widths via `GetStringWidth`.
- `Theme.OpenDropDown`: pooled singleton `FULLSCREEN_DIALOG` menu (`glass_r12`) with click-outside `ddCatcher`, multi-select support, and skin-aware fills.
- `Theme.CreateKpiCard`: `glass_r10` surface; on custom skins layers `surface` + `kpi_bg` + 1px `frameBorder` edges with uppercase title.

---

## 4. MM Sell Concept 4 ("Carved Stone & Gold Filigree") Fusion Rules

Implemented in `UI_AHSellTab.lua` and `MarketScan.lua`, Concept 4 pairs Blizzard's native Auction House mottled rock with MerchantMaster's Goblin Baron metallic plaques:

1. **Open Blizzard Rock (`tabFrame.bgPlate` & `topBar`):**
   - In Dark / custom skin mode (`not isLightTheme()`), set `tabFrame.bgPlate` completely transparent (`SetFill(0,0,0,0)`, `SetStroke(0,0,0,0)`, `SetAlpha(0)`, `SetShown(false)`) so `AuctionHouseFrame`'s `UI-Background-Rock` shows in all margins, gutters, and behind Zone 2 inputs.
   - `topBar.plate` uses a subtle low-opacity wash (`{0.020, 0.018, 0.016, 0.22}`) with `#b98a2e` (`{0.725, 0.541, 0.180, 0.72}`) brass filigree border; `topBarTopAccent`, `topDiv1`, and `topDiv2` stay hidden in Dark mode.
2. **Smoky-Obsidian Wells (`decorateObsidianWell` / `paintObsidianWell`):**
   - Applied to `sellZone1`, `sellBagPane`, `sellPricesBox`, `sellVendorRow`, `sellDepRow`, and `noticeBar`.
   - Stack: `{0.045, 0.045, 0.048, 0.94}` obsidian base + vertical obsidian depth gradient (`WELL_GRAD_TOP` `{0.068, 0.070, 0.076, 0.44}` -> `WELL_GRAD_BOT` `{0.022, 0.023, 0.026, 0.70}` via `ns.Theme.SetGradientFill`) + tiled `Interface\FrameGeneral\UI-Background-Marble` (`0.22, 0.22, 0.24, 0.34`) + 1px inset concentric `#44474d` (`{0.267, 0.278, 0.302, 0.60}`) silver-iron inner rim + `#b98a2e` / `#8a7340` brass filigree outer border.
   - Memoize well state via `frame._obsWellKey` and static gradient color tables so live keystrokes and `Render()` allocate zero tables.
   - EditBoxes (`makeSellEditBox`) and inactive buttons (`makeFramedBtn`) use neutral dark obsidian (`{0.042..0.062, 0.042..0.066, 0.046..0.074}`) + brass stroke; active `Rule`, `Duration`, and bottom sub-tab buttons use emerald highlight (`{0.09, 0.36, 0.21, 0.98}`, stroke `{0.24, 0.92, 0.54, 0.95}`).
3. **Silver-Iron Metallic Header Bands:**
   - `BAGS`, `Current Prices`, `Sell Queue`, and `Price History` headers use `22px` vertical metallic bevels (`#2a2e36` `{0.165, 0.180, 0.212, 0.96}` -> `#1b1e24` `{0.106, 0.118, 0.141, 0.96}`) + 1px top sheen (`1, 1, 1, 0.09`) + 1px `#a88236` (`{0.659, 0.510, 0.212, 0.85}`) brass bottom rule.
4. **Goblin Baron `.blp` Accents (`ns.Theme.GetSkinAsset("goblin", ...)`):**
   - `iconDropBtn`: `socket.blp` (`ARTWORK` sub 3) + `#b98a2e` (`{0.725, 0.541, 0.180, 0.88}`) brass outer stroke in Dark mode; inner `qualRing` (`inset = 5`, `alpha = 0.72`) shown only for `quality >= 2` so Common items never render a white outer halo.
   - `sellSummaryCard`: warm dark-bronze plaque (`{0.120, 0.086, 0.038, 0.96}`) + `kpi_bg.blp` (`SetVertexColor(1.0, 0.90, 0.68, 0.92)`) + `bronzeGrad` (`{0.220, 0.152, 0.060, 0.54}` -> `{0.105, 0.072, 0.028, 0.50}` from `y = -4`) + `#c0902e` (`{0.753, 0.565, 0.180, 0.92}`) brass border.
   - `postBtn`: sculpted crimson `cta_bg.blp` (`useSkinArt = true`; amber tint `{1.0, 0.80, 0.32, 0.48}` on `confirm` / `confirm_warning`; dimmed when disabled).
5. **Light Mode Preservation (`isLightTheme() == true`):**
   - Hides all `.blp` skin overlays, marble/obsidian layers, and dark metallic header bands while restoring opaque light `tabFrame.bgPlate` (`{0.91, 0.93, 0.96, 0.96}`), light cards, vertical zone dividers, and dark high-contrast ink.
6. **Partial-Batch Keep & Grayscale Cleared-Slot Pattern:**
   - **Data rule (`MarketScan.lua`):** Capture `beforeBags` via `getSellableBagCount(..., includeLocked = true)` so split-locked stacks (`isLocked = true`) and WoW async bag-update lag never cause false clears. When `remainingBags > 0` after `completePendingSellPost`, keep the item staged with updated `inBags`, `remaining`, `postQty`, and `_bagLagCap`. Mark `status = "done"` ONLY when `remainingBags <= 0` (preserving legacy `p.beforeBags == nil` direct-post test paths).
   - **Visual rule (`UI_AHSellTab.lua` `postedCleared`):** When `slotCur == nil` after posting the last item (`remaining <= 0` or `status == "done"`), keep `Current Prices` on that item and keep the slot logically empty (`countFs = ""`, `Post` disabled) while displaying the **real posted item texture and name in muted grayscale**:
     * `iconTex:SetDesaturated(true)` + `iconTex:SetVertexColor(0.62, 0.62, 0.62, 0.72)`
     * `socketTex:SetDesaturated(true)` + `socketTex:SetVertexColor(0.58, 0.58, 0.62, 0.78)`
     * Muted stroke `{0.42, 0.43, 0.46, 0.68}`, `qualRing` hidden
     * Strip embedded `|c...|r` from `FormatSellItemTitle(cur)` before wrapping in `|cff8e9299` (Dark) / `|cff5e626a` (Light); show `SELECTED ITEM (EMPTY)` and `In Bags: 0  |  Empty (All Posted)`
     * Reset `SetDesaturated(false)` and `SetVertexColor(1, 1, 1, 1)` on both active staging (`slotCur ~= nil`) and queue clear (`cur == nil`, which reverts to `QUESTION_ICON`).
7. **Order-Book Depth & Bag Scrollbar Fit:**
   - Commodity `Unit Price` (`c1`) stays `RIGHT`-justified and capped to `math.min(136, math.max(114, x3 - 15))` with subtle `0.12`-alpha cumulative depth bars (`{0.28, 0.25, 0.19, 1}` base, `{0.08, 0.26, 0.16, 1}` owned in Dark mode).
   - `getBagVisibleLayoutCount` sums actual `bagLayoutCache` row/header heights so `sellBagScroll` stays hidden whenever all items fit inside `gridH`.

---

## 5. Window Chrome & `5%-100%` Opacity Control (`UI_Window.lua`, `MerchantMaster.lua`)

### Window Shell & Titlebar Placement
- `Theme.DecorateMainWindow` + `Theme.CreateWarcraftFrameChrome` manage outer drop shadows, `glass_r22` frame (Standard), and tiled `SKIN_ART` rails, corners, crests, and banners (Warcraft skins, using `Theme.GetSkinInset(skinKey)`).
- `UI_Window.lua` enforces real window sizing (`MIN_W = 1320`, `MIN_H = 730`, `MAX_W = 3840`, `MAX_H = 2160`), drag clamping (`Window.MakeDragHandle`), and `Window.CreateFloatingWindow` modal chrome.
- **Titlebar Window Controls:**
  - **Custom Skins (`on == true`):** `app.ui.skinControls` (`116x36` at `TOPRIGHT headerFrame -42, -9`) arranges four `26x26` `CreateWindowControlButton`s at `x = 0, 30, 60, 90`: `opacity` strictly LEFT of `minimize`, `maximize`, `close`; `topTaskListBtn` anchors `-10px` left of `skinControls`.
  - **Modern Glass (`on == false`, Dark & Light):** `app.ui.skinControls` remains hidden (preserving Standard layout contracts), while `controls.opacity` (`app.ui.topOpacityBtn`) re-parents to `rightPane` at `TOPRIGHT -12, -23` (hidden on `bags` tab) with `8px` clearance right of `topTaskListBtn` (`-46, -12`) and `Theme.CreateTrafficLights` on the top-left sidebar.

### Window Opacity Slider Contract (`UI_Window.lua`)
- **Bounds & Persistence:** `MIN_OPACITY = 5`, `MAX_OPACITY = 100`, `DEFAULT_OPACITY = 100`.
  - `Window.GetSavedOpacity(opts)` reads `MerchantMasterDB.window.opacity`, defaults `100`, rounds and clamps `5..100` (safe against nil/NaN/Inf/`issecretvalue`).
  - `Window.ApplyOpacity(panel, pct, persist, opts)` clamps `5..100`, persists integer to `MerchantMasterDB.window.opacity` when `persist ~= false`, and calls `panel:SetAlpha(pct / 100)`.
  - Restored automatically on `ADDON_LOADED` (`MerchantMaster.lua`) and inside `Window.Attach`'s `c:ApplyFull()` (`persist = false`).
- **Popover Controller (`Window.CreateOpacityControl(panel, anchorBtn, opts)`):**
  - Pooled per-panel singleton (`panel._mmOpacityControl`) with `:Toggle()`, `:Show()`, `:Hide()`, `:IsShown()`, `:SyncTheme()`, `:RefreshValue()`, `:SetOpacity(pct, persist)`, `:GetOpacity()`, `:SetAnchor(btn)`.
  - Popover (`216x108`, `FULLSCREEN_DIALOG` level `30` above click-outside `catcher` level `1`, `SetClampedToScreen(true)`): MUST call **`popover:SetIgnoreParentAlpha(true)`** and `popover:SetAlpha(1)` at creation and in `:Show()` so lowering window opacity to `5%` keeps the slider popover 100% opaque and recoverable.
  - Controls: horizontal `Slider` (`5..100`, step `1`, `SetObeyStepOnDrag(true)`), live `"Opacity: XX%"` readout + `"5% - 100%"` label, `+/-5%` mousewheel on both popover and slider, `25%` / `50%` / `100%` preset pills (`SetPushedTextOffset(0, 0)`), combat-safe `ESCAPE` (`OnKeyDown`), click-outside `catcher`, `panel` `OnHide`, `bags` tab, and minimize auto-close. Zero `OnUpdate` scripts.

---

## 6. Pooled Tables, Scrollbars, Charts & Tooltip Standards

### Pooled Tables
- **Host Tables (`MerchantMaster.lua`):** `WowScrollBoxList` + `MinimalScrollBar` + `CreateScrollBoxListLinearView`. Always place `wellBgFrame` below `headerBar` (`baseLvl + 1` vs `baseLvl + 2`) and `skinFrame` overlay above (`baseLvl + 6`). Declare explicit `col.groupBreak = true` on columns to drive `t5_ruled` vertical dividers (`t5_ruled`, `t5_well`, `t3_strips`, `classic`). Right-aligned numeric cells receive `+3/-3px` horizontal inset (`applyNumericCellInset`) matching header alignment.
- **Sniper Tables (`UI_Sniper.lua:createPooledTable`):** Fixed `ROW_POOL_SIZE` frame pool, dirty-checked `tbl:Layout(force)`, lightweight `tbl:RenderRows(fromSlider)` on scroll ticks (skipping layout/header churn), cached cell state, and mandatory `row.actionBtn._mmResetPressFeedback` on hide/empty/deal-change/disable.

### Scrollbars
- **Shared Standard (`Theme.SlimScrollBar`):** `4px` track/thumb supporting `MinimalScrollBar`, `UIPanelScrollFrameTemplate`, and bare `Slider`s (`0.06` track alpha, `0.45` thumb alpha). Automatically calls `SetThumbTexture("Interface\\Buttons\\WHITE8X8")` if a bare `Slider` has no thumb texture.
- **Custom Panel Scrollbars (`UI_AHSellTab.makeLightScrollbar`):** `6px` interactive track + proportional `4px` thumb (min height `18px`), supporting wheel scroll, track click-to-jump (`cursorToOffset`), drag `OnUpdate` detached cleanly on `OnMouseUp`, and auto-hide when total rows <= visible rows.

### Charts (`Analytics/Chart.lua` & `UI_DashboardBloomberg.lua`)
- **Smooth Curves:** Subdivide series via `Chart.SubdivideMonotoneCubic(points, stepsPerSeg, minY, maxY)` (Fritsch-Carlson 1980 monotone cubic Hermite with `alpha^2 + beta^2 <= 9` clamping; 4 steps/seg for `<= 24` points else 3 steps/seg) rendered over `Assets\apple\line_soft.tga` (`2.5px` line + `5.8px` glow).
- **Two-Tone Splitting:** Split threshold/zero crossings at exact intersection coordinates via `Chart.SplitSegmentAtThreshold(x1, y1, x2, y2, thresholdY)`.
- **Gradient Double-Tint Prevention:** Always set `tex:SetColorTexture(1, 1, 1, 1)` and `tex:SetVertexColor(1, 1, 1, 1)` BEFORE calling `SetGradient("VERTICAL", minColor, maxColor)` (use `Theme.SetGradientFill` or `Chart.lua`'s `applyVerticalGradient`, which handles `CreateColor` and `SetGradientAlpha` fallback). Used on pooled `_areaStrips` (`0.01` bottom -> `0.15` Light / `0.22` Dark top) and profit bar charts.
- **Axes & Ticks:** Reserve `BOTTOM_AXIS_PAD = 26` for X-axis labels (`10pt`), select uniform integer ticks via `Chart.ComputeXAxisIndices` (guaranteeing the final point never drops), compute nice Y intervals via `computeNiceYAxis`, and format money ticks via `Chart.FormatAxisMoney` (`4,000g`, `10k g`, `1.2M g`).
- **Heatmaps:** Use pooled `SetColorTexture` quads (`Chart.HeatmapCellColor`) with smooth multi-stop interpolation across `DARK_HEAT_STOPS` / `LIGHT_HEAT_STOPS`, skin-tinted neutral slate, and weekend tint. Hover reveals use zero-idle native `AnimationGroup` fades (`attachAlphaEase`, `0.085s`).

### Tooltips (`Analytics/Tooltips.lua`)
- **Compact Default:** `TooltipPrefs.EnsureNewInstallDefaults` (`ttDefaultsVersion = 2`) seeds unconfigured installs with `COMPACT_PRESET` (`ttShiftDetails = true`, prompting `"Hold Shift for details"` for `Avg Buy`, `Current Basis`, `Last Sold`, `Sale Rate / Expires`, and per-character `ttInvByChar` rows). Full expansion remains available via `"all"` preset (`TooltipPrefs.ApplyPreset`).
- **Buffered Headers & Secret Safety:** Buffer `accLines` and `invLines` before emitting `"MerchantMaster Accounting"` / `"MerchantMaster Inventory"` section headers so empty sections never emit orphan titles. Always guard Blizzard/DB inputs with `issecretvalue` / `issecrettable`.
- **Dark-Backdrop Contrast Lift:** Call `Theme.LiftTooltip(tooltip)` after custom `OnEnter` or async tooltip appends (`liftAndRevealTooltip`) so Light-mode color strings remain legible on dark Blizzard tooltip frames.
