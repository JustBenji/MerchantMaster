-- MerchantMaster UI_Theme.lua (v3.3.0 - Fable 5.2 Design 1 Apple HIG & Liquid Glass)
-- Supports live Dark <-> Light mode switching, concentric Liquid Glass 9-slice surfaces,
-- SF-Symbol white monochrome .tga icons, Apple semantic pills, KPI cards, and full
-- backwards compatibility with all legacy ns.Theme.* APIs.

local ADDON, ns = ...
local unpack = unpack or table.unpack

local Theme = {}
ns.Theme = Theme

Theme.ASSET_ROOT = "Interface\\AddOns\\" .. tostring(ADDON or "MerchantMaster") .. "\\Assets\\"
Theme.PRICE_DISPLAY_MODES = {
	{ key = "compact", short = "Standard", label = "1. Standard (Current)" },
	{ key = "no_copper", short = "Gold/Silver", label = "2. Gold & Silver Rounded (No Copper)" },
	{ key = "full_fixed", short = "00g 00s 00c", label = "3. Full Fixed (00g 00s 00c)" },
}
ns.PRICE_DISPLAY_MODES = Theme.PRICE_DISPLAY_MODES

Theme.CURRENCY_COLOR_MODES = {
	{ key = "market",   short = "Market",   label = "Market (Green / Red)", hint = "Rising or positive prices show in green, falling or negative prices in red, and neutral values in theme text color." },
	{ key = "currency", short = "Currency", label = "Currency Colors",      hint = "Colors gold digits in gold, silver digits in silver, and copper digits in copper." },
	{ key = "mono",     short = "Mono",     label = "White / Black",        hint = "Displays all currency numbers in crisp white (dark/theme skins) or black (light mode)." },
}
ns.CURRENCY_COLOR_MODES = Theme.CURRENCY_COLOR_MODES

Theme.CURRENCY_UNIT_STYLES = {
	{ key = "text",  short = "g s c", label = "Letters (g s c)", hint = "Shows metallic g, s, and c letters next to each number." },
	{ key = "icons", short = "Icons", label = "Coin Icons",      hint = "Shows WoW gold, silver, and copper coin icons next to each number." },
}
ns.CURRENCY_UNIT_STYLES = Theme.CURRENCY_UNIT_STYLES

Theme.CURRENCY_FORMAT_MODES = {
	{ key = "compact",      short = "Standard",     label = "Standard",    hint = "Drops leading zero units and uses compact spacing (e.g. 2g 00s)." },
	{ key = "zero_padded",  short = "0g00s00c",     label = "0g00s00c",    hint = "Always shows gold plus 2-digit silver and copper (e.g. 2g00s00c, 0g05s02c)." },
	{ key = "fixed_4g",     short = "0000g00s00c",  label = "0000g00s00c", hint = "Fixed 4-digit gold and 2-digit silver/copper for aligned columns (e.g. 0002g00s00c)." },
	{ key = "unpadded_all", short = "0g0s0c",       label = "0g0s0c",      hint = "Always shows gold, silver, and copper without leading zeros (e.g. 1g5s10c)." },
	{ key = "no_copper",    short = "Gold/Silver",  label = "Gold & Silver", hint = "Rounds to nearest silver and omits copper." },
	{ key = "full_fixed",   short = "00g 00s 00c",  label = "00g 00s 00c", hint = "Spaced 2-digit gold, silver, and copper (e.g. 02g 05s 00c)." },
	{ key = "custom",       short = "Custom",       label = "Custom",      hint = "Formats using your custom pattern (e.g. 0g 00s 00c, 000g00s00c, 0g)." },
}
ns.CURRENCY_FORMAT_MODES = Theme.CURRENCY_FORMAT_MODES

Theme.CURRENCY_SECTIONS = {
	{ key = "global",                   label = "Global Default",         group = "Global",      isGroup = true,  hint = "Default currency formatting used by every section unless overridden below." },
	{ key = "mm_merchant",              label = "MM Merchant",            group = "Strips & AH", parent = "global", hint = "MerchantMaster top bar wallet, Shopping List, Buyer List, and Merchant steps." },
	{ key = "crafting_strip",           label = "Crafting Strip",         group = "Strips & AH", parent = "global", hint = "Floating AH Trade / Crafting Task Strip costs and budgets." },
	{ key = "mm_sell",                  label = "MM Sell",                group = "Strips & AH", parent = "global", hint = "Auction House MM Sell listings, total value, price/item, and AH cut." },
	{ key = "disenchant",               label = "Disenchant",             group = "Strips & AH", parent = "global", hint = "Disenchant Helper window and Disenchant Sniper EV/profit values." },
	{ key = "overviews",                label = "All Overviews",          group = "Overviews",   parent = "global", isGroup = true, hint = "Shared default for Today's Overview, GoblinTV, and Portfolio & Wealth." },
	{ key = "overview_today",           label = "Today's Overview",       group = "Overviews",   parent = "overviews", hint = "Today's Overview wealth summary, KPIs, and mover/crate rows." },
	{ key = "overview_goblintv",        label = "GoblinTV",               group = "Overviews",   parent = "overviews", hint = "GoblinTV ticker tape, Spotlight metrics, and right-side stock rail." },
	{ key = "overview_portfolio",       label = "Portfolio & Wealth",     group = "Overviews",   parent = "overviews", hint = "Profit & Wealth overview cards, breakdowns, and trend charts." },
	{ key = "tables",                   label = "All Tables",             group = "Tables",      parent = "global", isGroup = true, hint = "Shared default inherited by individual tables (can be applied to all tables)." },
	{ key = "table_watchlist",          label = "Watchlist",              group = "Tables",      parent = "tables", hint = "Watchlist table (defaults to Market colors, Coin Icons, and 0g00s00c)." },
	{ key = "table_recipes",            label = "All Recipes",            group = "Tables",      parent = "tables", hint = "All Recipes table (AH price, craft cost, profit, and turnover)." },
	{ key = "table_all_items",          label = "All Items",              group = "Tables",      parent = "tables", hint = "All Items catalog and market values table." },
	{ key = "table_vendor_crafter",     label = "Vendor Crafter",         group = "Tables",      parent = "tables", hint = "Vendor Crafter cost, vendor value, and profit columns." },
	{ key = "table_disenchant_crafter", label = "Disenchantment Crafter", group = "Tables",      parent = "tables", hint = "Disenchantment Crafter expected DE value, cost, and profit columns." },
	{ key = "table_daily_crafts",       label = "Daily Crafts",           group = "Tables",      parent = "tables", hint = "Daily Profit Spread crafts table." },
	{ key = "table_monopolies",         label = "Monopolies",             group = "Tables",      parent = "tables", hint = "Outliers / Monopolies table." },
	{ key = "table_crates",             label = "Waylaid Crates",         group = "Tables",      parent = "tables", hint = "Waylaid Crates material cost and cost per Favor token." },
	{ key = "table_writs",              label = "Craftsman's Writs",      group = "Tables",      parent = "tables", hint = "Craftsman's Writs cost and reward breakdown." },
	{ key = "table_forged",             label = "Forged Delivery",        group = "Tables",      parent = "tables", hint = "Forged Delivery crate cost and net reputation rate." },
	{ key = "table_sniper",             label = "Sniper Tables",          group = "Tables",      parent = "tables", hint = "Gap Sniper and Vendor Sniper tables." },
	{ key = "table_leveling",           label = "1-300 Leveling",         group = "Tables",      parent = "tables", hint = "Professor 1-300 Leveling step costs and trainer unlock fees." },
	{ key = "table_analytics",          label = "Analytics Tables",       group = "Tables",      parent = "tables", hint = "Analytics Ledger, Items, and Inventory matrix tables." },
	{ key = "table_armory",             label = "Armory",                 group = "Tables",      parent = "tables", hint = "Armory gear upgrades, craft costs, and gold-per-power columns." },
	{ key = "table_equip_flipper",      label = "Equipment Flipper",      group = "Tables",      parent = "tables", hint = "Equipment Flipper ask prices, average sell estimates, deposit burn, and flip profits." },
	{ key = "tooltips",                 label = "Item Tooltips",          group = "Tooltips",    parent = "global", hint = "GameTooltip MerchantMaster price lines." },
}
Theme.CURRENCY_SECTION_BY_KEY = {}
for _, sec in ipairs(Theme.CURRENCY_SECTIONS) do
	Theme.CURRENCY_SECTION_BY_KEY[sec.key] = sec
end
ns.CURRENCY_SECTIONS = Theme.CURRENCY_SECTIONS

Theme.CURRENCY_BUILTIN_DEFAULTS = {
	global = { colorMode = "market", unitStyle = "text", formatMode = "compact", customPattern = "0g00s00c", hideLeadingZeros = false },
	table_watchlist = { colorMode = "market", unitStyle = "icons", formatMode = "zero_padded", customPattern = "0g00s00c", hideLeadingZeros = false },
	mm_sell = { colorMode = "currency", unitStyle = "icons", formatMode = "compact", customPattern = "0g00s00c", hideLeadingZeros = false },
}
local A_ROOT = Theme.ASSET_ROOT
local APPLE_ROOT = A_ROOT .. "apple\\"
Theme.APPLE_ASSET_ROOT = APPLE_ROOT

-- Warcraft skins: painted .tga art lives in Assets\skins\<skinKey>\ (+ shared files in Assets\skins\).
Theme.SKIN_ASSET_ROOT = A_ROOT .. "skins\\"
function Theme.GetSkinAsset(skinKey, name)
	if type(name) ~= "string" or name == "" then return nil end
	if skinKey and skinKey ~= "standard" then
		return Theme.SKIN_ASSET_ROOT .. skinKey .. "\\" .. name
	end
	return Theme.SKIN_ASSET_ROOT .. name
end

function Theme.GetCartMedallionAsset(skinKey)
	local key = skinKey or (Theme.GetSkin and Theme.GetSkin()) or "goblin"
	return Theme.GetSkinAsset(key, "cart_medallion")
end

Theme.UI_SKINS = {
	{ key = "goblin",    label = "Goblin (Trade Baron)",   short = "Goblin" },
	{ key = "human",     label = "Human (Stormwind)",      short = "Human" },
	{ key = "night_elf", label = "Night Elf (Kaldorei)",   short = "Night Elf" },
	{ key = "orc",       label = "Orc (Orgrimmar)",        short = "Orc" },
	{ key = "undead",    label = "Undead (Forsaken)",      short = "Undead" },
	{ key = "standard",  label = "Modern Glass",           short = "Modern Glass" },
}
ns.UI_SKINS = Theme.UI_SKINS

Theme.TABLE_STYLES = {
	{ key = "t5_ruled",  label = "Ruled Lines", short = "Ruled Lines" },
	{ key = "t5_well",   label = "Deep Well",   short = "Deep Well" },
	{ key = "t3_strips", label = "Card Strips", short = "Card Strips" },
	{ key = "classic",   label = "Classic",     short = "Classic" },
}
ns.TABLE_STYLES = Theme.TABLE_STYLES

Theme.ASSETS = {
	glass_r22_fill           = APPLE_ROOT .. "glass_r22_fill",
	glass_r22_stroke         = APPLE_ROOT .. "glass_r22_stroke",
	glass_r22_openright_fill = APPLE_ROOT .. "glass_r22_openright_fill",
	glass_r22_openleft_fill  = APPLE_ROOT .. "glass_r22_openleft_fill",
	glass_r16_fill           = APPLE_ROOT .. "glass_r16_fill",
	glass_r16_stroke         = APPLE_ROOT .. "glass_r16_stroke",
	glass_r12_fill           = APPLE_ROOT .. "glass_r12_fill",
	glass_r12_stroke         = APPLE_ROOT .. "glass_r12_stroke",
	glass_r10_fill           = APPLE_ROOT .. "glass_r10_fill",
	glass_r10_stroke         = APPLE_ROOT .. "glass_r10_stroke",
	glass_r8_fill            = APPLE_ROOT .. "glass_r8_fill",
	glass_r8_stroke          = APPLE_ROOT .. "glass_r8_stroke",
	pill_fill                = APPLE_ROOT .. "pill_fill",
	pill_stroke              = APPLE_ROOT .. "pill_stroke",
	circle_fill              = APPLE_ROOT .. "circle_fill",
	circle_stroke            = APPLE_ROOT .. "circle_stroke",
	meter_track              = APPLE_ROOT .. "meter_track",
	meter_fill               = APPLE_ROOT .. "meter_fill",
	line_soft                = APPLE_ROOT .. "line_soft",
	shadow_r22               = APPLE_ROOT .. "shadow_r22",
	specular_top             = APPLE_ROOT .. "specular_top",

	icon_grid         = APPLE_ROOT .. "icon_grid",
	icon_basket       = APPLE_ROOT .. "icon_basket",
	icon_flask        = APPLE_ROOT .. "icon_flask",
	icon_crown        = APPLE_ROOT .. "icon_crown",
	icon_book         = APPLE_ROOT .. "icon_book",
	icon_crate        = APPLE_ROOT .. "icon_crate",
	icon_doc          = APPLE_ROOT .. "icon_doc",
	icon_shield       = APPLE_ROOT .. "icon_shield",
	icon_bars         = APPLE_ROOT .. "icon_bars",
	icon_trend        = APPLE_ROOT .. "icon_trend",
	icon_search       = APPLE_ROOT .. "icon_search",
	icon_refresh      = APPLE_ROOT .. "icon_refresh",
	icon_sun          = APPLE_ROOT .. "icon_sun",
	icon_moon         = APPLE_ROOT .. "icon_moon",
	icon_check        = APPLE_ROOT .. "icon_check",
	icon_checkcircle  = APPLE_ROOT .. "icon_checkcircle",
	icon_lock         = APPLE_ROOT .. "icon_lock",
	icon_send         = APPLE_ROOT .. "icon_send",
	icon_leaf         = APPLE_ROOT .. "icon_leaf",
	icon_vial         = APPLE_ROOT .. "icon_vial",
	icon_star         = APPLE_ROOT .. "icon_star",
	icon_coins        = APPLE_ROOT .. "icon_coins",
	icon_bolt         = APPLE_ROOT .. "icon_bolt",
	icon_chevron_down = APPLE_ROOT .. "icon_chevron_down",
	icon_close        = APPLE_ROOT .. "icon_close",
	icon_gear         = APPLE_ROOT .. "icon_gear",
}

Theme.ASSETS.icons = {
	grid         = Theme.ASSETS.icon_grid,
	basket       = Theme.ASSETS.icon_basket,
	flask        = Theme.ASSETS.icon_flask,
	crown        = Theme.ASSETS.icon_crown,
	book         = Theme.ASSETS.icon_book,
	crate        = Theme.ASSETS.icon_crate,
	doc          = Theme.ASSETS.icon_doc,
	shield       = Theme.ASSETS.icon_shield,
	bars         = Theme.ASSETS.icon_bars,
	trend        = Theme.ASSETS.icon_trend,
	search       = Theme.ASSETS.icon_search,
	refresh      = Theme.ASSETS.icon_refresh,
	sun          = Theme.ASSETS.icon_sun,
	moon         = Theme.ASSETS.icon_moon,
	check        = Theme.ASSETS.icon_check,
	checkcircle  = Theme.ASSETS.icon_checkcircle,
	lock         = Theme.ASSETS.icon_lock,
	send         = Theme.ASSETS.icon_send,
	leaf         = Theme.ASSETS.icon_leaf,
	vial         = Theme.ASSETS.icon_vial,
	star         = Theme.ASSETS.icon_star,
	coins        = Theme.ASSETS.icon_coins,
	bolt         = Theme.ASSETS.icon_bolt,
	chevron_down = Theme.ASSETS.icon_chevron_down,
	close        = Theme.ASSETS.icon_close,
	gear         = Theme.ASSETS.icon_gear,
}

local RR_TEX   = A_ROOT .. "rr_fill"
local PILL_TEX = Theme.ASSETS.pill_fill

Theme.PALETTES = {
	dark = {
		mode               = "dark",
		winBg              = { 0.110, 0.110, 0.118, 0.99 }, -- #1C1C1E
		sidebarBg          = { 0.125, 0.133, 0.160, 0.97 }, -- Regular-Large dark glass (near-opaque: WoW cannot blur behind it)
		toolbarBg          = { 0.149, 0.149, 0.165, 0.95 }, -- #26262A Regular glass with an opaque backing
		cardBg             = { 0.173, 0.173, 0.180, 1.00 }, -- #2C2C2E
		cardAltBg          = { 0.204, 0.204, 0.220, 1.00 }, -- #343438
		cardHover          = { 0.224, 0.224, 0.239, 1.00 }, -- #39393D
		glassFill          = { 1.000, 1.000, 1.000, 0.07 },
		glassHover         = { 1.000, 1.000, 1.000, 0.05 },
		inputBg            = { 1.000, 1.000, 1.000, 0.075 },
		pillTrack          = { 1.000, 1.000, 1.000, 0.08 },
		pillThumb          = { 1.000, 1.000, 1.000, 0.17 },
		navActiveBg        = { 1.000, 1.000, 1.000, 0.13 },
		border             = { 1.000, 1.000, 1.000, 0.12 },
		borderStrong       = { 1.000, 1.000, 1.000, 0.22 },
		glassBorder        = { 1.000, 1.000, 1.000, 0.22 },
		windowEdge         = { 1.000, 1.000, 1.000, 0.22 },
		windowSpecular     = { 1.000, 1.000, 1.000, 0.26 },
		specular           = { 1.000, 1.000, 1.000, 0.32 },
		separator          = { 0.329, 0.329, 0.345, 0.60 },
		glassSep           = { 1.000, 1.000, 1.000, 0.14 },
		meterTrack         = { 1.000, 1.000, 1.000, 0.14 },
		meterFill          = { 1.000, 1.000, 1.000, 0.90 },
		text               = { 1.000, 1.000, 1.000, 1.00 }, -- #FFFFFF
		textGlass          = { 0.929, 0.929, 0.929, 1.00 }, -- #EDEDED
		textSecondary      = { 0.922, 0.922, 0.961, 0.62 }, -- rgba(235,235,245,0.62)
		textGlassSecondary = { 0.922, 0.922, 0.961, 0.68 }, -- Boosted for the baked sidebar substrate
		textMuted          = { 0.682, 0.682, 0.698, 1.00 }, -- #AEAEB2
		textOnAccent       = { 0.000, 0.000, 0.000, 1.00 }, -- Primary label ink on solid system blue
		accentBlue         = { 0.000, 0.569, 1.000, 1.00 }, -- #0091FF
		textBlue           = { 0.361, 0.722, 1.000, 1.00 }, -- #5CB8FF, increased-contrast system blue
		accentGreen        = { 0.188, 0.820, 0.345, 1.00 }, -- #30D158
		accentOrange       = { 1.000, 0.573, 0.188, 1.00 }, -- #FF9230
		accentRed          = { 1.000, 0.380, 0.396, 1.00 }, -- #FF6165, increased-contrast system red
		accentPurple       = { 0.918, 0.553, 1.000, 1.00 }, -- #EA8DFF, increased-contrast system purple
		gold               = { 1.000, 0.820, 0.200, 1.00 },
		silver             = { 0.780, 0.800, 0.840, 1.00 },
		copper             = { 0.840, 0.540, 0.340, 1.00 },

		-- Theme-safe WoW |cffRRGGBB hex tokens
		hexText            = "ffffff",
		hexSecondary       = "ebebf5",
		hexMuted           = "98989d",
		hexMutedText       = "aeaeb2", -- WCAG AA: 6.30:1 on #2c2c2e, 5.61:1 on #343438
		hexPositive        = "30d158",
		hexGreen           = "30d158",
		hexBlue            = "5ac8fa",
		hexWarning         = "ff9230",
		hexOrange          = "ff9230",
		hexRed             = "ff4245",
		hexDanger          = "ff4245",
		hexDangerText      = "ff7074", -- WCAG AA: 5.19:1 on #2c2c2e, 4.62:1 on #343438
		hexPurple          = "bf5af2",
		hexGold            = "ffd60a", -- luminous gold "g" on dark surfaces
		hexSilver          = "c7c7cc", -- cool metallic silver "s"
		hexCopper          = "e08a5e", -- warm burnished copper "c"
		hexInfo            = "56d4e8", -- crisp cyan info accent on dark surfaces
		hexCartSub         = "d4b3ff", -- arcane violet for nested sub-crafts
		hexCartTeal        = "56d4e8", -- cool teal accent for sub-craft connectors

		-- Online Shopping Cart semantic tokens (Main Gold vs Sub-Craft Arcane/Teal vs Pills)
		cartMainBg         = { 0.831, 0.635, 0.243, 0.14 },
		cartMainAccent     = { 0.969, 0.835, 0.486, 1.00 },
		cartSubBg          = { 0.460, 0.240, 0.820, 0.18 },
		cartSubAccent      = { 0.337, 0.831, 0.910, 1.00 },
		cartSubInk         = { 0.831, 0.702, 1.000, 1.00 },
		pillBuyBg          = { 0.080, 0.460, 0.260, 0.38 },
		pillBuyBorder      = { 0.180, 0.949, 0.561, 0.80 },
		pillCraftBg        = { 0.440, 0.220, 0.780, 0.44 },
		pillCraftBorder    = { 0.788, 0.627, 1.000, 0.85 },
		pillVendorBg       = { 0.640, 0.400, 0.080, 0.36 },
		pillVendorBorder   = { 0.960, 0.702, 0.259, 0.82 },
		pillOwnedBg        = { 0.120, 0.360, 0.220, 0.30 },
		pillOwnedBorder    = { 0.373, 0.976, 0.678, 0.48 },
		dangerBg           = { 0.545, 0.090, 0.161, 0.94 },
		dangerHover        = { 0.671, 0.114, 0.200, 0.98 },
		dangerBorder       = { 0.878, 0.310, 0.373, 0.95 },
		dangerInk          = { 1.000, 0.890, 0.906, 1.00 },
		reloadPlateLeft    = { 0.090, 0.240, 0.440, 0.94 },
		reloadPlateRight   = { 0.140, 0.380, 0.680, 0.94 },
		reloadPlateText    = { 0.960, 0.980, 1.000, 1.00 },

		-- Legacy Theme.COLORS compatibility
		base        = { 0.110, 0.110, 0.118, 0.99 },
		panel       = { 0.173, 0.173, 0.180, 1.00 },
		panelBorder = { 1.000, 1.000, 1.000, 0.14 },
		cardFill    = { 0.173, 0.173, 0.180, 1.00 },
		cardBorder  = { 1.000, 1.000, 1.000, 0.00 },
		perimeter   = { 1.000, 1.000, 1.000, 0.14 },
		cornerAcc   = { 1.000, 1.000, 1.000, 0.26 },
		headGold    = { 1.000, 1.000, 1.000, 1.00 },
		subGold     = { 0.922, 0.922, 0.961, 0.62 },
		titleCream  = { 1.000, 1.000, 1.000, 1.00 },
		btnText     = { 1.000, 1.000, 1.000, 1.00 },
		btnTextOn   = { 1.000, 1.000, 1.000, 1.00 },
		tabText     = { 0.922, 0.922, 0.961, 0.62 },
		tabTextOn   = { 1.000, 1.000, 1.000, 1.00 },
		tabIcon     = { 0.922, 0.922, 0.961, 0.62 },
		tabIconOn   = { 1.000, 1.000, 1.000, 1.00 },
	},
	light = {
		mode               = "light",
		winBg              = { 0.949, 0.949, 0.969, 0.99 }, -- #F2F2F7
		sidebarBg          = { 0.935, 0.938, 0.956, 0.97 }, -- Frosted light glass (near-opaque: WoW cannot blur behind it)
		toolbarBg          = { 0.949, 0.949, 0.969, 0.96 }, -- #F2F2F7 grouped background backing for Regular glass
		cardBg             = { 1.000, 1.000, 1.000, 1.00 }, -- #FFFFFF
		cardAltBg          = { 0.949, 0.949, 0.969, 1.00 }, -- #F2F2F7
		cardHover          = { 0.898, 0.898, 0.918, 1.00 }, -- #E5E5EA
		glassFill          = { 0.000, 0.000, 0.000, 0.045 },
		glassHover         = { 0.000, 0.000, 0.000, 0.045 },
		inputBg            = { 0.000, 0.000, 0.000, 0.06 },
		pillTrack          = { 0.000, 0.000, 0.000, 0.075 },
		pillThumb          = { 1.000, 1.000, 1.000, 1.00 },
		navActiveBg        = { 0.000, 0.000, 0.000, 0.10 },
		border             = { 0.000, 0.000, 0.000, 0.08 },
		borderStrong       = { 0.000, 0.000, 0.000, 0.14 },
		glassBorder        = { 1.000, 1.000, 1.000, 0.78 },
		windowEdge         = { 1.000, 1.000, 1.000, 0.78 },
		windowSpecular     = { 1.000, 1.000, 1.000, 0.90 },
		specular           = { 1.000, 1.000, 1.000, 0.95 },
		separator          = { 0.235, 0.235, 0.263, 0.29 },
		glassSep           = { 0.000, 0.000, 0.000, 0.14 },
		meterTrack         = { 0.000, 0.000, 0.000, 0.12 },
		meterFill          = { 0.110, 0.110, 0.118, 0.90 },
		text               = { 0.000, 0.000, 0.000, 1.00 }, -- #000000
		textGlass          = { 0.102, 0.102, 0.102, 1.00 }, -- #1A1A1A
		textSecondary      = { 0.235, 0.235, 0.263, 0.76 }, -- rgba(60,60,67,0.76)
		textGlassSecondary = { 0.000, 0.000, 0.000, 0.64 }, -- Boosted for the baked sidebar substrate
		textMuted          = { 0.369, 0.384, 0.416, 1.00 }, -- #5E626A (6.2:1 on #FFFFFF)
		textOnAccent       = { 0.000, 0.000, 0.000, 1.00 }, -- Primary label ink on solid system blue
		accentBlue         = { 0.000, 0.533, 1.000, 1.00 }, -- #0088FF
		textBlue           = { 0.000, 0.384, 0.800, 1.00 }, -- #0062CC, contrast-adjusted blue ink
		-- Light semantic accents also serve as ink on grouped surfaces.
		accentGreen        = { 0.000, 0.478, 0.169, 1.00 }, -- #007A2B
		accentOrange       = { 0.702, 0.290, 0.000, 1.00 }, -- #B34A00
		accentRed          = { 0.722, 0.078, 0.102, 1.00 }, -- #B8141A
		accentPurple       = { 0.620, 0.125, 0.706, 1.00 },
		gold               = { 0.740, 0.520, 0.040, 1.00 },
		silver             = { 0.440, 0.460, 0.500, 1.00 },
		copper             = { 0.660, 0.360, 0.160, 1.00 },

		-- Theme-safe WoW |cffRRGGBB hex tokens
		hexText            = "000000",
		hexSecondary       = "3c3c43",
		hexMuted           = "5e626a", -- 6.2:1 on #FFFFFF
		hexMutedText       = "5e626a", -- WCAG AA: 6.12:1 on #FFFFFF, 5.48:1 on #F2F2F7
		hexPositive        = "007a2b", -- 5.4:1 on #FFFFFF
		hexGreen           = "007a2b",
		hexBlue            = "0062cc", -- 6.0:1 on #FFFFFF
		hexWarning         = "9e4b00", -- 6.1:1 on #FFFFFF (never pale yellow)
		hexOrange          = "9e4b00",
		hexRed             = "b8141a", -- 6.6:1 on #FFFFFF
		hexDanger          = "b8141a",
		hexDangerText      = "b8141a", -- WCAG AA: 6.66:1 on #FFFFFF, 5.97:1 on #F2F2F7
		hexPurple          = "8a2fb8", -- 6.6:1 on #FFFFFF
		hexGold            = "8a5a00", -- dark burnished gold "g": 5.9:1 on #FFFFFF
		hexSilver          = "5a606d", -- slate-pewter silver "s": 6.3:1 on #FFFFFF, distinct from hexMuted
		hexCopper          = "9c4616", -- deep burnished copper "c" on white
		hexInfo            = "085a73", -- deep slate-cyan info accent (~7.4:1 on #FFFFFF)
		hexCartSub         = "6b24a8", -- deep arcane violet (>7:1 on #FFFFFF)
		hexCartTeal        = "0a6b82", -- deep cool teal (>5.8:1 on #FFFFFF)

		-- Online Shopping Cart semantic tokens (Light mode: dark high-contrast inks, soft surfaces)
		cartMainBg         = { 0.780, 0.580, 0.080, 0.11 },
		cartMainAccent     = { 0.680, 0.450, 0.020, 1.00 },
		cartSubBg          = { 0.420, 0.160, 0.760, 0.09 },
		cartSubAccent      = { 0.040, 0.460, 0.580, 1.00 },
		cartSubInk         = { 0.420, 0.140, 0.660, 1.00 },
		pillBuyBg          = { 0.000, 0.480, 0.180, 0.12 },
		pillBuyBorder      = { 0.000, 0.480, 0.180, 0.55 },
		pillCraftBg        = { 0.440, 0.160, 0.700, 0.13 },
		pillCraftBorder    = { 0.440, 0.160, 0.700, 0.55 },
		pillVendorBg       = { 0.680, 0.340, 0.000, 0.12 },
		pillVendorBorder   = { 0.680, 0.340, 0.000, 0.55 },
		pillOwnedBg        = { 0.000, 0.460, 0.200, 0.09 },
		pillOwnedBorder    = { 0.000, 0.460, 0.200, 0.40 },
		dangerBg           = { 0.780, 0.110, 0.150, 0.12 },
		dangerHover        = { 0.780, 0.110, 0.150, 0.20 },
		dangerBorder       = { 0.722, 0.078, 0.102, 0.68 },
		dangerInk          = { 0.722, 0.078, 0.102, 1.00 },
		reloadPlateLeft    = { 0.855, 0.922, 0.996, 0.96 },
		reloadPlateRight   = { 0.765, 0.875, 0.996, 0.96 },
		reloadPlateText    = { 0.000, 0.220, 0.560, 1.00 },

		-- Legacy Theme.COLORS compatibility
		base        = { 0.949, 0.949, 0.969, 0.99 },
		panel       = { 1.000, 1.000, 1.000, 1.00 },
		panelBorder = { 0.235, 0.235, 0.263, 0.14 },
		cardFill    = { 1.000, 1.000, 1.000, 1.00 },
		cardBorder  = { 0.000, 0.000, 0.000, 0.00 },
		perimeter   = { 1.000, 1.000, 1.000, 0.55 },
		cornerAcc   = { 1.000, 1.000, 1.000, 0.90 },
		headGold    = { 0.000, 0.000, 0.000, 1.00 },
		subGold     = { 0.235, 0.235, 0.263, 0.76 },
		titleCream  = { 0.000, 0.000, 0.000, 1.00 },
		btnText     = { 0.000, 0.000, 0.000, 1.00 },
		btnTextOn   = { 1.000, 1.000, 1.000, 1.00 },
		tabText     = { 0.235, 0.235, 0.263, 0.76 },
		tabTextOn   = { 0.000, 0.000, 0.000, 1.00 },
		tabIcon     = { 0.235, 0.235, 0.263, 0.76 },
		tabIconOn   = { 0.000, 0.000, 0.000, 1.00 },
	},
}

---------------------------------------------------------------------------------------------------
-- Warcraft skin palettes (never touch PALETTES.dark / PALETTES.light: Standard stays byte-identical).
-- Every skin carries EVERY key of PALETTES.dark (cloned, then overridden) plus the skin-only keys
-- frameBorder, frameInnerBorder, plaqueTitle, meterAccent, socketBorder and headGold (title ink).
-- All text inks are >= 4.5:1 on the surfaces they sit on (sidebar / toolbar / card / window).

local function rgbHex(hex, a)
	return {
		tonumber(hex:sub(1, 2), 16) / 255,
		tonumber(hex:sub(3, 4), 16) / 255,
		tonumber(hex:sub(5, 6), 16) / 255,
		a or 1,
	}
end

local function buildSkinPalette(key, s)
	local p = {}
	for k, v in pairs(Theme.PALETTES.dark) do
		p[k] = (type(v) == "table") and { v[1], v[2], v[3], v[4] } or v
	end
	local accentText = s.accentText or s.accent
	p.skin = key
	p.mode = "dark"
	p.winBg, p.sidebarBg, p.toolbarBg = rgbHex(s.win), rgbHex(s.sidebar), rgbHex(s.toolbar)
	p.cardBg, p.cardAltBg, p.cardHover = rgbHex(s.card), rgbHex(s.cardAlt), rgbHex(s.hover)
	p.glassFill, p.glassHover = { 1, 1, 1, 0.04 }, { 1, 1, 1, 0.07 }
	p.inputBg, p.pillTrack = { 0, 0, 0, 0.38 }, { 0, 0, 0, 0.42 }
	p.pillThumb = rgbHex(s.pillThumb or s.frameInner, s.pillThumb and 0.96 or 0.90)
	p.navActiveBg = rgbHex(s.navActive or s.accent, 0.26)
	p.border, p.borderStrong = rgbHex(s.frameInner, 0.95), rgbHex(s.frameBorder, 0.90)
	p.glassBorder, p.windowEdge = rgbHex(s.frameBorder, 0.55), rgbHex(s.frameBorder, 0.80)
	p.windowSpecular, p.specular = { 1, 1, 1, 0.10 }, { 1, 1, 1, 0.14 }
	p.separator, p.glassSep = rgbHex(s.frameInner, 0.95), rgbHex(s.frameBorder, 0.40)
	p.meterTrack, p.meterFill = { 0, 0, 0, 0.50 }, rgbHex(s.meter)
	p.text, p.textGlass = rgbHex(s.text), rgbHex(s.text)
	p.textSecondary, p.textGlassSecondary = rgbHex(s.sec), rgbHex(s.sec)
	p.textMuted, p.textOnAccent = rgbHex(s.muted), rgbHex(s.onAccent)
	p.accentBlue, p.textBlue = rgbHex(s.accent), rgbHex(accentText)
	p.accentGreen, p.accentOrange = rgbHex(s.green), rgbHex(s.orange)
	p.accentRed, p.accentPurple = rgbHex(s.red), rgbHex(s.purple)
	p.gold, p.silver, p.copper = rgbHex(s.coinGold), rgbHex(s.coinSilver), rgbHex(s.coinCopper)

	p.hexText, p.hexSecondary, p.hexMuted = s.text, s.sec, s.muted
	p.hexMutedText = s.mutedText or s.muted
	p.hexPositive, p.hexGreen = s.green, s.green
	p.hexBlue = accentText
	p.hexWarning, p.hexOrange = s.orange, s.orange
	p.hexRed, p.hexDanger = s.red, s.red
	p.hexDangerText = s.dangerText or s.red
	p.hexPurple = s.purple
	p.hexGold, p.hexSilver, p.hexCopper = s.coinGold, s.coinSilver, s.coinCopper

	p.base, p.panel, p.cardFill = p.winBg, p.cardBg, p.cardBg
	p.panelBorder, p.cardBorder = rgbHex(s.frameInner, 0.95), rgbHex(s.frameInner, 0.80)
	p.perimeter, p.cornerAcc = rgbHex(s.frameBorder, 0.90), rgbHex(s.gold)
	p.headGold, p.subGold, p.titleCream = rgbHex(s.gold), rgbHex(s.sec), rgbHex(s.text)
	p.btnText, p.btnTextOn = rgbHex(s.text), rgbHex(s.text)
	p.tabText, p.tabTextOn = rgbHex(s.sec), rgbHex(s.text)
	p.tabIcon, p.tabIconOn = rgbHex(s.sec), rgbHex(s.text)

	p.frameBorder, p.frameInnerBorder = rgbHex(s.frameBorder), rgbHex(s.frameInner)
	p.plaqueTitle, p.meterAccent = rgbHex(s.plaque), rgbHex(s.meter)
	p.socketBorder = rgbHex(s.socket)
	p.cartMainAccent = rgbHex(s.gold)
	p.cartMainBg = rgbHex(s.frameBorder, 0.18)
	p.cartSubBg = (key == "goblin") and { 0.420, 0.200, 0.740, 0.22 } or { 0.460, 0.240, 0.820, 0.18 }
	p.cartSubAccent = { 0.337, 0.831, 0.910, 1.00 }
	p.cartSubInk = rgbHex(s.purple)
	p.hexCartSub = s.purple
	p.hexCartTeal = "56d4e8"
	p.hexInfo = "56d4e8"
	p.pillCraftBg      = { 0.36, 0.14, 0.72, 0.92 }
	p.pillCraftBorder  = { 0.78, 0.58, 1.00, 0.96 }
	p.pillBuyBg        = { 0.07, 0.36, 0.21, 0.90 }
	p.pillBuyBorder    = { 0.18, 0.95, 0.56, 0.95 }
	p.pillVendorBg     = { 0.46, 0.27, 0.06, 0.88 }
	p.pillVendorBorder = { 0.96, 0.70, 0.26, 0.95 }
	p.pillOwnedBg      = { 0.10, 0.28, 0.18, 0.82 }
	p.pillOwnedBorder  = { 0.37, 0.98, 0.68, 0.72 }
	p.reloadPlateLeft  = s.reloadPlateLeft  or { 0.080, 0.220, 0.420, 0.96 }
	p.reloadPlateRight = s.reloadPlateRight or { 0.130, 0.360, 0.660, 0.96 }
	p.reloadPlateText  = s.reloadPlateText  or { 0.960, 0.980, 1.000, 1.00 }
	return p
end

Theme.SKIN_PALETTES = {
	human = buildSkinPalette("human", {
		win = "232833", sidebar = "161a22", toolbar = "132446", card = "2d3442", cardAlt = "232833", hover = "343c4d",
		text = "f4efe4", sec = "bcc6d8", muted = "aab5c9", accent = "7ab0f5", onAccent = "0b1220",
		green = "45db84", orange = "f5b53c", red = "ff8080", purple = "c9a0ff",
		gold = "fad87a", plaque = "fad87a", meter = "e3b448",
		frameBorder = "b98a2e", frameInner = "4f3a14", socket = "b98a2e",
		coinGold = "fad87a", coinSilver = "cbd5e1", coinCopper = "d98a54",
	}),
	night_elf = buildSkinPalette("night_elf", {
		win = "111e2e", sidebar = "0c1522", toolbar = "211a33", card = "142436", cardAlt = "16283b", hover = "1d354d",
		text = "f1f6fa", sec = "b4c6d8", muted = "93a8be", accent = "67e8f9", onAccent = "06121a",
		green = "4ade80", orange = "f5b85a", red = "ff8a94", purple = "c4a3ff",
		gold = "cfdbe8", plaque = "eef5fc", meter = "67e8f9",
		frameBorder = "7b8ea8", frameInner = "2e2447", socket = "7b8ea8",
		coinGold = "f6d57a", coinSilver = "d6e1ed", coinCopper = "df925d",
	}),
	orc = buildSkinPalette("orc", {
		win = "1a1412", sidebar = "120e0d", toolbar = "2b1b14", card = "271f1c", cardAlt = "1e1410", hover = "3a2d28",
		text = "f3e6d0", sec = "d2c0a6", muted = "ad9a80", accent = "dfa64b", onAccent = "1a0f08",
		green = "4ade80", orange = "f59e0b", red = "ff6b5e", purple = "d29bff",
		gold = "f6c854", plaque = "f6c854", meter = "e5503a",
		frameBorder = "9c6828", frameInner = "5c3b16", socket = "9c6828",
		coinGold = "f6c854", coinSilver = "cbd5e1", coinCopper = "dc8850",
	}),
	undead = buildSkinPalette("undead", {
		win = "141922", sidebar = "0d1117", toolbar = "1c2330", card = "1c2330", cardAlt = "141922", hover = "252d3a",
		text = "e6dcc6", sec = "cfc3aa", muted = "a39d8c", accent = "62cfc8", onAccent = "06100f",
		green = "68f54b", orange = "f0b04a", red = "ff7a7a", purple = "c9a7ff",
		gold = "e6dcc6", plaque = "e6dcc6", meter = "4ad633",
		frameBorder = "647184", frameInner = "3c4656", socket = "8794a8",
		coinGold = "f0c869", coinSilver = "cbd5e1", coinCopper = "d68956",
	}),
	goblin = buildSkinPalette("goblin", {
		win = "0d261a", sidebar = "5c0c1c", toolbar = "29050c", card = "0d261a", cardAlt = "091c13", hover = "164029",
		text = "f5eedc", sec = "d3dcd5", muted = "a9b8ae", accent = "4dc6f7", onAccent = "04120a",
		green = "5ff9ad", orange = "f7a93c", red = "ff8a9a", purple = "d6a8ff",
		gold = "f7d57c", plaque = "f7d57c", meter = "d4a23e", navActive = "d4a23e",
		pillThumb = "1e7f4b",
		frameBorder = "c0902e", frameInner = "4f370c", socket = "d4a23e",
		coinGold = "f7d57c", coinSilver = "d3dde6", coinCopper = "dc8b55",
	}),
}

Theme.COLORS = {}
Theme.PALETTE = {}
local currentMode = "dark"
local currentSkin = "goblin"
local currentTableStyle = "t5_ruled"
local modeCallbacks = {}
local skinCallbacks = {}
local tableStyleCallbacks = {}
local moneyInkByMode = {} -- palette key -> ink table (declared early: Theme.SetSkin resets it)
local themeHexMaps = {}   -- palette key -> legacy-hex translation map
local registeredWidgets = {}
local registeredByWidget = {} -- widget -> entry: O(1) re-registration (table rows register per frame)

-- Palette key: "dark" / "light" for the Standard skin, the skin key itself for a Warcraft skin.
local function paletteByKey(key)
	return (Theme.SKIN_PALETTES and Theme.SKIN_PALETTES[key]) or Theme.PALETTES[key] or Theme.PALETTES.dark
end
local function paletteKey()
	return currentSkin == "standard" and currentMode or currentSkin
end

function Theme.GetActivePalette()
	return paletteByKey(paletteKey())
end

local function syncColorsTable(mode)
	local pal = paletteByKey(mode)
	for k in pairs(Theme.COLORS) do Theme.COLORS[k] = nil end
	for k in pairs(Theme.PALETTE) do Theme.PALETTE[k] = nil end
	for k, v in pairs(pal) do
		if type(v) == "table" then
			Theme.COLORS[k] = { v[1], v[2], v[3], v[4] }
			Theme.PALETTE[k] = { v[1], v[2], v[3], v[4] }
		else
			Theme.COLORS[k] = v
			Theme.PALETTE[k] = v
		end
	end
end
syncColorsTable(paletteKey())
Theme.skin = currentSkin
Theme.mode = currentSkin ~= "standard" and "dark" or currentMode

-- Effective appearance: "dark" / "light" on the Standard skin, always "dark" on a Warcraft skin
-- (every Warcraft palette is a dark one), so legacy `GetMode() == "light"` ink checks stay correct.
function Theme.GetMode()
	if currentSkin ~= "standard" then return "dark" end
	return currentMode
end

-- The Dark / Light choice the player made (persisted; restored when returning to Standard).
function Theme.GetUserMode()
	return currentMode
end

function Theme.GetPriceDisplayMode()
	if Theme._syncLegacyPriceMode then Theme._syncLegacyPriceMode() end
	local db = MerchantMasterDB
	if type(db) == "table" and type(db.currencyDisplay) == "table" and type(db.currencyDisplay.sections) == "table" then
		local gCfg = db.currencyDisplay.sections.global
		if type(gCfg) == "table" and (gCfg.formatMode == "compact" or gCfg.formatMode == "no_copper" or gCfg.formatMode == "full_fixed") then
			return gCfg.formatMode
		end
	end
	local mode = type(db) == "table" and db.priceDisplayMode or nil
	if mode == "no_copper" or mode == "full_fixed" then return mode end
	return "compact"
end

local function markOwnedFrame(f)
	if type(f) ~= "table" then return end
	if issecrettable and issecrettable(f) then return end
	if f == _G.UIParent or f == _G.WorldFrame or f == _G.AuctionHouseFrame or f == _G.MerchantFrame or f == _G.MailFrame then return end
	f._mmOwnedFrame = true
end

local function isWidgetVisible(widget)
	if type(widget) ~= "table" and type(widget) ~= "userdata" then return true end
	if type(widget.IsVisible) == "function" then
		local ok, vis = pcall(widget.IsVisible, widget)
		if ok then return vis == true end
	end
	return true
end

local function setWidgetDirtySig(entry, sig)
	entry.dirtyThemeSig = sig
	local w = entry.widget
	if type(w) == "table" then
		w.dirtyThemeSig = sig
	end
end

local repaintRegistryState = { inRepaint = false, needsCompact = false, deferredByHost = setmetatable({}, { __mode = "k" }) }
do
	local function hookWidgetOnShow(widget, fn)
		if not widget or type(fn) ~= "function" then return false end
		if type(widget.HookScript) == "function" then
			local ok = pcall(widget.HookScript, widget, "OnShow", fn)
			return ok == true
		elseif type(widget.SetScript) == "function" then
			local prev = (type(widget.GetScript) == "function") and widget:GetScript("OnShow") or nil
			local ok = pcall(widget.SetScript, widget, "OnShow", function(...)
				if prev then prev(...) end
				fn(...)
			end)
			return ok == true
		end
		return false
	end

	local function canHostDefer(obj)
		return (type(obj) == "table" or type(obj) == "userdata")
			and type(obj.IsVisible) == "function"
			and (type(obj.HookScript) == "function" or type(obj.SetScript) == "function")
	end

	local function resolveHostFrame(widget, hostFrame)
		if canHostDefer(hostFrame) then return hostFrame end
		if canHostDefer(widget) then return widget end
		if type(widget) == "table" and canHostDefer(widget.frame) then return widget.frame end
		return nil
	end

	local function ensureHostOnShowHook(host)
		local byHost = repaintRegistryState.deferredByHost
		local bucket = byHost[host]
		if bucket then return bucket end
		bucket = {}
		local ok = hookWidgetOnShow(host, function()
			local list = byHost[host]
			if not list or #list == 0 then return end
			local effMode = Theme.GetMode()
			local pal = Theme.GetActivePalette()
			local i = 1
			while i <= #list do
				local entry = list[i]
				if entry and not entry.unregistered and entry.dirtyThemeSig and entry.apply then
					setWidgetDirtySig(entry, nil)
					pcall(entry.apply, effMode, pal)
				end
				i = i + 1
			end
		end)
		if not ok then return nil end
		byHost[host] = bucket
		return bucket
	end

	local function detachEntryFromHost(entry)
		local host = entry.host
		if not host then return end
		local bucket = repaintRegistryState.deferredByHost[host]
		if bucket then
			for i = #bucket, 1, -1 do
				if bucket[i] == entry then
					table.remove(bucket, i)
					break
				end
			end
		end
		entry.host = nil
	end

	function Theme.RegisterWidget(widget, applyFn, hostFrame)
		if not widget or type(applyFn) ~= "function" then return end
		local entry = registeredByWidget[widget]
		if entry then
			entry.apply = applyFn
			if hostFrame ~= nil then
				local nextHost = resolveHostFrame(widget, hostFrame)
				if nextHost and nextHost ~= entry.host then
					detachEntryFromHost(entry)
					local bucket = ensureHostOnShowHook(nextHost)
					if bucket then
						entry.host = nextHost
						entry.canDefer = true
						bucket[#bucket + 1] = entry
						markOwnedFrame(nextHost)
					else
						entry.canDefer = false
					end
				end
			elseif not entry.canDefer then
				local host = resolveHostFrame(widget, nil)
				if host then
					local bucket = ensureHostOnShowHook(host)
					if bucket then
						entry.host = host
						entry.canDefer = true
						bucket[#bucket + 1] = entry
						markOwnedFrame(host)
					end
				end
			end
			return
		end
		local host = resolveHostFrame(widget, hostFrame)
		local canDefer = false
		local bucket = nil
		if host then
			bucket = ensureHostOnShowHook(host)
			canDefer = (bucket ~= nil)
			if canDefer then markOwnedFrame(host) end
		end
		entry = { widget = widget, host = canDefer and host or nil, apply = applyFn, canDefer = canDefer, dirtyThemeSig = nil }
		if canDefer and bucket then
			bucket[#bucket + 1] = entry
		end
		registeredByWidget[widget] = entry
		registeredWidgets[#registeredWidgets + 1] = entry
	end

	function Theme.UnregisterWidget(widget)
		if not widget then return false end
		local entry = registeredByWidget[widget]
		if not entry then return false end
		registeredByWidget[widget] = nil
		entry.unregistered = true
		entry.apply = nil
		setWidgetDirtySig(entry, nil)
		detachEntryFromHost(entry)
		entry.widget = nil
		if repaintRegistryState.inRepaint then
			repaintRegistryState.needsCompact = true
		else
			for i = #registeredWidgets, 1, -1 do
				if registeredWidgets[i] == entry then
					table.remove(registeredWidgets, i)
					break
				end
			end
		end
		return true
	end
end

function Theme.OnModeChanged(fn)
	if type(fn) ~= "function" then return end
	for _, existing in ipairs(modeCallbacks) do
		if existing == fn then return end
	end
	modeCallbacks[#modeCallbacks + 1] = fn
	return function()
		for i = #modeCallbacks, 1, -1 do
			if modeCallbacks[i] == fn then
				table.remove(modeCallbacks, i)
			end
		end
	end
end

local function currentSig()
	return tostring(currentMode) .. "|" .. tostring(currentTableStyle) .. "|" .. tostring(currentSkin)
end
local pendingRepaint = false
local lastPaintedSig = currentSig()

local function repaintAll(effMode, pal, silent)
	local sig = currentSig()
	lastPaintedSig = sig
	pendingRepaint = false
	local prevInRepaint = repaintRegistryState.inRepaint
	repaintRegistryState.inRepaint = true
	local i = 1
	while i <= #registeredWidgets do
		local entry = registeredWidgets[i]
		if entry and not entry.unregistered and entry.apply then
			local target = entry.host or entry.widget
			if entry.canDefer and not isWidgetVisible(target) then
				setWidgetDirtySig(entry, sig)
			else
				if entry.dirtyThemeSig then
					setWidgetDirtySig(entry, nil)
				end
				pcall(entry.apply, effMode, pal)
			end
		end
		i = i + 1
	end
	repaintRegistryState.inRepaint = prevInRepaint
	if not prevInRepaint and repaintRegistryState.needsCompact then
		local write = 0
		for read = 1, #registeredWidgets do
			local e = registeredWidgets[read]
			if e and not e.unregistered then
				write = write + 1
				registeredWidgets[write] = e
			end
		end
		for j = write + 1, #registeredWidgets do
			registeredWidgets[j] = nil
		end
		repaintRegistryState.needsCompact = false
	end
	if not silent then
		for _, fn in ipairs(modeCallbacks) do
			pcall(fn, effMode, pal)
		end
	end
end

function Theme.FlushPendingRepaint()
	if not pendingRepaint then return false end
	pendingRepaint = false
	local effMode = Theme.GetMode()
	repaintAll(effMode, Theme.GetActivePalette(), true)
	return true
end

function Theme.HasPendingRepaint()
	return pendingRepaint == true
end

function Theme.ApplySavedSettings(mode, tableStyle, skinKey, deferRepaint)
	local nextMode = (mode == "light") and "light" or "dark"
	local nextStyle = Theme.IsValidTableStyle(tableStyle) and tableStyle or "t5_ruled"
	local nextSkin = Theme.IsValidSkin(skinKey) and skinKey or "goblin"
	currentMode = nextMode
	currentTableStyle = nextStyle
	currentSkin = nextSkin
	local effMode = Theme.GetMode()
	Theme.mode = effMode
	Theme.tableStyle = nextStyle
	Theme.skin = nextSkin
	moneyInkByMode = {}
	themeHexMaps = {}
	syncColorsTable(paletteKey())
	if Theme._bumpCurrencyRevQuiet then Theme._bumpCurrencyRevQuiet() end
	local nextSig = currentSig()
	if nextSig == lastPaintedSig then
		pendingRepaint = false
		return nextMode, nextStyle, nextSkin
	end
	if deferRepaint then
		pendingRepaint = true
	else
		repaintAll(effMode, Theme.GetActivePalette(), true)
	end
	return nextMode, nextStyle, nextSkin
end

function Theme.SetMode(mode, silent)
	local nextMode = (mode == "light") and "light" or "dark"
	if nextMode == currentMode and not pendingRepaint then
		return nextMode
	end
	local prevPalKey = paletteKey()
	currentMode = nextMode
	local effMode = Theme.GetMode()
	Theme.mode = effMode
	local nextPalKey = paletteKey()
	if nextPalKey == prevPalKey and not pendingRepaint then
		lastPaintedSig = currentSig()
		if not silent then
			local pal = Theme.GetActivePalette()
			for _, fn in ipairs(modeCallbacks) do
				pcall(fn, effMode, pal)
			end
		end
		return nextMode
	end
	syncColorsTable(nextPalKey)
	if Theme._bumpCurrencyRevQuiet then Theme._bumpCurrencyRevQuiet() end

	repaintAll(effMode, Theme.GetActivePalette(), silent)
	return nextMode
end

function Theme.ToggleMode()
	return Theme.SetMode(currentMode == "dark" and "light" or "dark")
end

---------------------------------------------------------------------------------------------------
-- UI Skins (Modern Glass + 5 Warcraft skins)

function Theme.GetSkin()
	return currentSkin
end

function Theme.IsCustomSkin()
	return currentSkin ~= "standard"
end

function Theme.GetSkinInfo(key)
	key = key or currentSkin
	for _, info in ipairs(Theme.UI_SKINS) do
		if info.key == key then return info end
	end
	return Theme.UI_SKINS[1]
end

function Theme.IsValidSkin(key)
	for _, info in ipairs(Theme.UI_SKINS) do
		if info.key == key then return true end
	end
	return false
end

function Theme.OnSkinChanged(fn)
	if type(fn) ~= "function" then return end
	for _, existing in ipairs(skinCallbacks) do
		if existing == fn then return end
	end
	skinCallbacks[#skinCallbacks + 1] = fn
	return function()
		for i = #skinCallbacks, 1, -1 do
			if skinCallbacks[i] == fn then
				table.remove(skinCallbacks, i)
			end
		end
	end
end

-- Switches the whole UI between Modern Glass (keeps the player's Dark / Light choice)
-- and a Warcraft skin. Re-paints every registered widget; `silent` skips the change callbacks.
function Theme.SetSkin(skinKey, silent)
	local nextSkin = Theme.IsValidSkin(skinKey) and skinKey or "goblin"
	local changed = (nextSkin ~= currentSkin)
	if not changed and not pendingRepaint then
		return nextSkin
	end
	currentSkin = nextSkin
	Theme.skin = nextSkin
	local effMode = Theme.GetMode()
	Theme.mode = effMode
	-- Money ink / theme-hex maps are keyed by palette key, so nothing stale survives a switch,
	-- but dropping them keeps memory bounded and guarantees a rebuild from the live palette.
	moneyInkByMode = {}
	themeHexMaps = {}
	syncColorsTable(paletteKey())
	if Theme._bumpCurrencyRevQuiet then Theme._bumpCurrencyRevQuiet() end

	local pal = Theme.GetActivePalette()
	repaintAll(effMode, pal, silent)
	if not silent then
		for _, fn in ipairs(skinCallbacks) do
			pcall(fn, nextSkin, pal, changed)
		end
	end
	return nextSkin
end

function Theme.GetTableStyle()
	return currentTableStyle
end

function Theme.GetTableStyleInfo(key)
	for _, info in ipairs(Theme.TABLE_STYLES) do
		if info.key == key then return info end
	end
	return Theme.TABLE_STYLES[1]
end

function Theme.IsValidTableStyle(key)
	for _, info in ipairs(Theme.TABLE_STYLES) do
		if info.key == key then return true end
	end
	return false
end

function Theme.OnTableStyleChanged(fn)
	if type(fn) ~= "function" then return end
	for _, existing in ipairs(tableStyleCallbacks) do
		if existing == fn then return end
	end
	tableStyleCallbacks[#tableStyleCallbacks + 1] = fn
	return function()
		for i = #tableStyleCallbacks, 1, -1 do
			if tableStyleCallbacks[i] == fn then table.remove(tableStyleCallbacks, i) end
		end
	end
end

function Theme.SetTableStyle(styleKey, silent)
	local nextStyle = Theme.IsValidTableStyle(styleKey) and styleKey or "t5_ruled"
	local changed = (nextStyle ~= currentTableStyle)
	if not changed and not pendingRepaint then
		return nextStyle
	end
	currentTableStyle = nextStyle
	Theme.tableStyle = nextStyle
	local pal = Theme.GetActivePalette()
	repaintAll(Theme.GetMode(), pal, true)
	if not silent then
		for _, fn in ipairs(tableStyleCallbacks) do
			pcall(fn, nextStyle, pal, changed)
		end
	end
	return nextStyle
end

local VALID_FONT_FLAGS = {
	[""] = true, OUTLINE = true, THICKOUTLINE = true, MONOCHROME = true,
	["OUTLINE, MONOCHROME"] = true, ["OUTLINE,MONOCHROME"] = true,
	["THICKOUTLINE, MONOCHROME"] = true, ["THICKOUTLINE,MONOCHROME"] = true,
}

local FONTS_ROOT    = "Interface\\AddOns\\" .. tostring(ADDON or "MerchantMaster") .. "\\Assets\\fonts\\"
local FONT_REGULAR  = FONTS_ROOT .. "Inter-Regular.ttf"
local FONT_SEMIBOLD = FONTS_ROOT .. "Inter-SemiBold.ttf"
local FONT_FALLBACK = "Fonts\\ARIALN.TTF"

Theme.FONTS = {
	regular  = FONT_REGULAR,
	semibold = FONT_SEMIBOLD,
	fallback = FONT_FALLBACK,
}

Theme.TYPE_SCALE = {
	micro   = 10,
	body    = 11,
	title   = 12,
	heading = 15,
	kpi     = 20,
}

Theme.NON_LATIN_LOCALES = {
	ruRU = true,
	koKR = true,
	zhCN = true,
	zhTW = true,
}

function Theme.ShouldUseLocaleFallback(locale)
	local loc = locale
	if loc == nil and type(GetLocale) == "function" then
		loc = GetLocale()
	end
	return (type(loc) == "string" and Theme.NON_LATIN_LOCALES[loc] == true) or false
end

function Theme.ResolveFontPath(weight, locale)
	if Theme.ShouldUseLocaleFallback(locale) then
		return STANDARD_TEXT_FONT or FONT_FALLBACK
	end
	local wLower = type(weight) == "string" and weight:lower() or ""
	return (wLower == "semibold" or wLower == "bold" or wLower == "heavy") and FONT_SEMIBOLD or FONT_REGULAR
end

function Theme.ApplyFont(fs, size, weight, flags)
	if not fs or not fs.SetFont then return end
	local curPath, curSize, curFlags
	if fs.GetFont then
		curPath, curSize, curFlags = fs:GetFont()
	end
	local rawSize = size
	if type(rawSize) == "string" and Theme.TYPE_SCALE[rawSize] then
		rawSize = Theme.TYPE_SCALE[rawSize]
	end
	local n = tonumber(rawSize)
	if rawSize ~= nil then
		if not n or n ~= n or n == math.huge or n == -math.huge or n <= 0 then return end
	elseif fs.GetFont then
		n = tonumber(curSize)
		if not n or n ~= n or n == math.huge or n == -math.huge or n <= 0 then
			n = Theme.TYPE_SCALE.title
		end
	else
		n = Theme.TYPE_SCALE.title
	end
	n = math.max(1, math.floor(n + 0.5))

	local fontPath = Theme.ResolveFontPath(weight)

	local curFlagsStr = curFlags or ""
	local f = (flags ~= nil) and tostring(flags) or curFlagsStr
	if not VALID_FONT_FLAGS[f] then f = "" end

	local curSizeInt = tonumber(curSize)
	local fontUnchanged = (fs.GetFont ~= nil)
		and (curPath == fontPath)
		and (curSizeInt ~= nil and math.floor(curSizeInt + 0.5) == n)
		and (curFlagsStr == f)

	if not fontUnchanged then
		local ok = fs:SetFont(fontPath, n, f)
		local curAfter = fs.GetFont and fs:GetFont()
		if ok == false or (ok == nil and curAfter ~= fontPath) then
			local fb = STANDARD_TEXT_FONT or FONT_FALLBACK
			local okFb = fs:SetFont(fb, n, f)
			if okFb == false and fb ~= FONT_FALLBACK then
				fs:SetFont(FONT_FALLBACK, n, f)
			end
		end
	end
	if fs.SetShadowOffset then
		local skipOff = false
		if fs.GetShadowOffset then
			local sx, sy = fs:GetShadowOffset()
			if sx == 0 and sy == 0 then skipOff = true end
		elseif fontUnchanged and fs._mmShadowZero == true then
			skipOff = true
		end
		if not skipOff then
			fs:SetShadowOffset(0, 0)
		end
	end
	if fs.SetShadowColor then
		local skipCol = false
		if fs.GetShadowColor then
			local sr, sg, sb, sa = fs:GetShadowColor()
			if sr == 0 and sg == 0 and sb == 0 and sa == 0 then skipCol = true end
		elseif fontUnchanged and fs._mmShadowZero == true then
			skipCol = true
		end
		if not skipCol then
			fs:SetShadowColor(0, 0, 0, 0)
		end
	end
	fs._mmShadowZero = true
end

function Theme.SetFont(fs, size, flags)
	return Theme.ApplyFont(fs, size, nil, flags)
end

---------------------------------------------------------------------------------------------------
-- Consistent Sales / Day & Tabular Money Formatting

function Theme.FormatSalesPerDay(val)
	local pal = Theme.GetActivePalette()
	local isLight = (pal.mode == "light")
	local mutedHex = pal.hexMuted or (isLight and "5e626a" or "98989d")
	local isSecret = _G.issecretvalue
	local badVal = false
	if type(isSecret) == "function" then
		local ok, secret = pcall(isSecret, val)
		if not ok or secret then badVal = true end
	end
	if badVal or type(val) ~= "number" or val ~= val or val == math.huge or val == -math.huge then
		return "|cff" .. mutedHex .. "—|r"
	end
	if val <= 0 then
		return "|cff" .. mutedHex .. "0.0|r"
	end
	local colHex = isLight and "0066cc" or "7fd4ff"
	if val >= 999.95 then
		return string.format("|cff%s%.1fk|r", colHex, val / 1000)
	elseif val >= 0.05 then
		return string.format("|cff%s%.1f|r", colHex, val)
	else
		return string.format("|cff%s<0.1|r", colHex)
	end
end

local function commaInt(n)
	n = tonumber(n)
	if not n or n ~= n or n == math.huge or n == -math.huge then return "0" end
	local neg = n < 0
	local absN = math.floor(math.abs(n))
	if absN == 0 then return "0" end
	if absN < 1000 then
		return (neg and "-" or "") .. tostring(absN)
	end
	local s = tostring(absN)
	local pos = #s % 3
	if pos == 0 then pos = 3 end
	local out = { s:sub(1, pos) }
	for i = pos + 1, #s, 3 do
		out[#out + 1] = s:sub(i, i + 2)
	end
	return (neg and "-" or "") .. table.concat(out, ",")
end

function Theme.FormatNumber(n, decimals)
	local isSecret = _G.issecretvalue
	if type(isSecret) == "function" then
		local okN, secN = pcall(isSecret, n)
		if not okN or secN then return "0" end
		if decimals ~= nil then
			local okD, secD = pcall(isSecret, decimals)
			if not okD or secD then decimals = nil end
		end
	end
	local v = tonumber(n)
	if not v or v ~= v or v == math.huge or v == -math.huge then return "0" end
	local d = tonumber(decimals)
	if not d or d ~= d or d == math.huge or d == -math.huge then
		d = 0
	else
		d = math.max(0, math.min(12, math.floor(d)))
	end
	if d > 0 then
		local neg = v < 0
		local formatted = string.format("%." .. d .. "f", math.abs(v))
		if not formatted:find("[1-9]") then
			neg = false
		end
		local intPart, fracPart = formatted:match("^(%d+)(%.%d+)$")
		if intPart then
			local outInt = intPart
			if #intPart > 3 then
				local pos = #intPart % 3
				if pos == 0 then pos = 3 end
				local parts = { intPart:sub(1, pos) }
				for i = pos + 1, #intPart, 3 do
					parts[#parts + 1] = intPart:sub(i, i + 2)
				end
				outInt = table.concat(parts, ",")
			end
			return (neg and "-" or "") .. outInt .. fracPart
		end
		return (neg and "-" or "") .. formatted
	end
	local rounded = (v >= 0) and math.floor(v + 0.5) or -math.floor(-v + 0.5)
	if rounded == 0 then rounded = 0 end
	return commaInt(rounded)
end

function Theme.FormatGold(copper, opts)
	local pal = Theme.GetActivePalette()
	local plain = opts and opts.plain == true
	local signed = opts and opts.signed
	local isSecret = _G.issecretvalue
	local badVal = false
	if type(isSecret) == "function" then
		local ok, secret = pcall(isSecret, copper)
		if not ok or secret then badVal = true end
	end
	if badVal or type(copper) ~= "number" or copper ~= copper or copper == math.huge or copper == -math.huge then
		if plain then return "—" end
		return "|cff" .. (pal.hexMuted or (pal.mode == "light" and "5e626a" or "98989d")) .. "—|r"
	end
	local absVal = math.floor(math.abs(copper) + 0.5)
	local neg = (absVal > 0) and (copper < 0)
	local pos = (absVal > 0) and (signed == true) and (copper > 0)
	local sign = neg and "-" or (pos and "+" or "")
	local g = math.floor(absVal / 10000)
	local s = math.floor((absVal % 10000) / 100)
	local c = absVal % 100
	if plain then
		if g > 0 then
			return sign .. commaInt(g) .. "g"
		elseif s > 0 then
			return sign .. tostring(s) .. "s"
		else
			return sign .. tostring(c) .. "c"
		end
	end
	local numHex = pal.hexText or "ffffff"
	if pos then numHex = pal.hexPositive or "30d158"
	elseif neg then numHex = pal.hexRed or "ff4245" end
	if g > 0 then
		return "|cff" .. numHex .. sign .. commaInt(g) .. "|r|cff" .. (pal.hexGold or "ffd60a") .. "g|r"
	elseif s > 0 then
		return "|cff" .. numHex .. sign .. tostring(s) .. "|r|cff" .. (pal.hexSilver or "c7c7cc") .. "s|r"
	else
		return "|cff" .. numHex .. sign .. tostring(c) .. "|r|cff" .. (pal.hexCopper or "e08a5e") .. "c|r"
	end
end

-- Per-appearance money ink & unified currency formatting engine (scoped in do-block to consume 0 chunk locals).
moneyInkByMode = {}
do
	local VALID_COLOR_MODES = { market = true, currency = true, mono = true }
	local VALID_UNIT_STYLES = { text = true, icons = true }
	local VALID_FORMAT_MODES = {
		compact = true,
		zero_padded = true,
		fixed_4g = true,
		unpadded_all = true,
		no_copper = true,
		full_fixed = true,
		custom = true,
	}
	local FORMAT_LEADING_ZERO_POLICY = {
		compact = "always",
		no_copper = "always",
		fixed_4g = "fixed",
		zero_padded = "toggle",
		full_fixed = "toggle",
		unpadded_all = "toggle",
		custom = "toggle",
	}
	function Theme.GetCurrencyLeadingZeroPolicy(formatMode)
		return FORMAT_LEADING_ZERO_POLICY[formatMode] or "toggle"
	end
	local DEFAULT_PATTERN_SPEC = {
		showG = true, minG = 1, commas = true,
		showS = true, minS = 2,
		showC = true, minC = 2,
		sepGS = "", sepSC = "",
	}
	local patternSpecCache = {}
	local patternSpecCount = 0
	local currencyRev = 0
	local resolvedStyleCache = {}
	local currencyCallbacks = {}
	local lastLegacyMode = nil
	local customInkCache = setmetatable({}, { __mode = "k" })

	local function buildInk(pal)
		local goldHex = pal.hexGold or "ffd60a"
		local silverHex = pal.hexSilver or "c7c7cc"
		local copperHex = pal.hexCopper or "e08a5e"
		return {
			text      = "|cff" .. (pal.hexText or "ffffff"),
			pos       = "|cff" .. (pal.hexPositive or "30d158"),
			neg       = "|cff" .. (pal.hexRed or "ff4245"),
			goldNum   = "|cff" .. goldHex,
			silverNum = "|cff" .. silverHex,
			copperNum = "|cff" .. copperHex,
			g         = "|r|cff" .. goldHex .. "g|r",
			s         = "|r|cff" .. silverHex .. "s|r",
			c         = "|r|cff" .. copperHex .. "c|r",
			gIcon     = "|r|TInterface\\MoneyFrame\\UI-GoldIcon:10:10:0:0|t",
			sIcon     = "|r|TInterface\\MoneyFrame\\UI-SilverIcon:10:10:0:0|t",
			cIcon     = "|r|TInterface\\MoneyFrame\\UI-CopperIcon:10:10:0:0|t",
			dash      = "|cff" .. (pal.hexMuted or "98989d") .. "—|r",
		}
	end

	local function moneyInk(mode)
		local ink = moneyInkByMode[mode]
		if not ink then
			ink = buildInk(paletteByKey(mode))
			moneyInkByMode[mode] = ink
		end
		return ink
	end

	local TWO_DIGITS = {}
	for i = 0, 99 do TWO_DIGITS[i] = string.format("%02d", i) end

	local function commaDigits(s)
		if #s <= 3 then return s end
		local pos = #s % 3
		if pos == 0 then pos = 3 end
		local out = { s:sub(1, pos) }
		for i = pos + 1, #s, 3 do
			out[#out + 1] = s:sub(i, i + 2)
		end
		return table.concat(out, ",")
	end

	local function formatGoldStr(g, minDigits, useCommas)
		local s = tostring(math.floor(math.max(0, tonumber(g) or 0)))
		if minDigits and minDigits > #s then
			s = string.rep("0", minDigits - #s) .. s
		end
		if useCommas then
			return commaDigits(s)
		end
		return s
	end

	local function cachePatternSpec(key, spec, isValid)
		patternSpecCount = patternSpecCount + 1
		if patternSpecCount > 128 then
			patternSpecCache = {}
			patternSpecCount = 1
		end
		patternSpecCache[key] = { spec = spec, valid = isValid }
		return spec, isValid
	end

	local function parseCurrencyPattern(raw)
		if type(raw) ~= "string" then return DEFAULT_PATTERN_SPEC, false end
		local s = raw:match("^%s*(.-)%s*$")
		if s == "" then return DEFAULT_PATTERN_SPEC, false end
		local hit = patternSpecCache[s]
		if hit then
			return hit.spec, hit.valid
		end
		local low = s:lower()
		local gS, gE, gZeros = low:find("([0,]+)g")
		local sS, sE, sZeros = low:find("(0+)s")
		local cS, _, cZeros = low:find("(0+)c")
		if not gS and not sS and not cS then
			return cachePatternSpec(s, DEFAULT_PATTERN_SPEC, false)
		end
		if (gS and sS and sS < gE) or (sS and cS and cS < sE) or (gS and cS and cS < gE) then
			return cachePatternSpec(s, DEFAULT_PATTERN_SPEC, false)
		end
		local showG = (gS ~= nil)
		local showS = (sS ~= nil)
		local showC = (cS ~= nil)
		local rawGD = gZeros and gZeros:gsub(",", "") or "0"
		if rawGD == "" or not rawGD:match("^0+$") then
			return cachePatternSpec(s, DEFAULT_PATTERN_SPEC, false)
		end
		local minG = math.max(1, math.min(6, #rawGD))
		local commas = (gZeros and gZeros:find(",", 1, true) ~= nil) or (minG <= 1)
		local minS = showS and math.max(1, math.min(2, #sZeros)) or 2
		local minC = showC and math.max(1, math.min(2, #cZeros)) or 2
		local sepGS = ""
		if showG and showS then
			sepGS = s:sub(gE + 1, sS - 1):sub(1, 3)
		elseif showG and not showS and showC then
			sepGS = s:sub(gE + 1, cS - 1):sub(1, 3)
		end
		local sepSC = ""
		if showS and showC then
			sepSC = s:sub(sE + 1, cS - 1):sub(1, 3)
		end
		local spec = {
			showG = showG, minG = minG, commas = commas,
			showS = showS, minS = minS,
			showC = showC, minC = minC,
			sepGS = sepGS, sepSC = sepSC,
		}
		return cachePatternSpec(s, spec, true)
	end

	function Theme.ParseCurrencyPattern(pattern)
		return parseCurrencyPattern(pattern)
	end

	local function getSectionsTable(create)
		local db = MerchantMasterDB
		if type(db) ~= "table" then return nil end
		if type(db.currencyDisplay) ~= "table" then
			if not create then return nil end
			db.currencyDisplay = { version = 1, sections = {} }
		end
		if type(db.currencyDisplay.sections) ~= "table" then
			if not create then return nil end
			db.currencyDisplay.sections = {}
		end
		return db.currencyDisplay.sections
	end

	local function syncLegacyMode()
		local db = MerchantMasterDB
		local cur = (type(db) == "table" and db.priceDisplayMode) or false
		local prev = lastLegacyMode
		if cur ~= prev then
			lastLegacyMode = cur
			currencyRev = currencyRev + 1
			resolvedStyleCache = {}
			if prev ~= nil then
				local sections = getSectionsTable(false)
				local gCfg = sections and sections.global
				if type(gCfg) == "table" and (gCfg.formatMode == "compact" or gCfg.formatMode == "no_copper" or gCfg.formatMode == "full_fixed") then
					gCfg.formatMode = (cur == "no_copper" or cur == "full_fixed") and cur or "compact"
				end
			end
		end
	end
	Theme._syncLegacyPriceMode = syncLegacyMode

	function Theme.GetCurrencyRevision()
		syncLegacyMode()
		return currencyRev
	end

	function Theme._bumpCurrencyRevQuiet()
		currencyRev = currencyRev + 1
		resolvedStyleCache = {}
	end

	function Theme.BumpCurrencyRevision()
		currencyRev = currencyRev + 1
		resolvedStyleCache = {}
		for _, fn in ipairs(currencyCallbacks) do
			pcall(fn, currencyRev)
		end
		return currencyRev
	end

	function Theme.OnCurrencyChanged(fn)
		if type(fn) ~= "function" then return nil end
		for _, existing in ipairs(currencyCallbacks) do
			if existing == fn then return nil end
		end
		currencyCallbacks[#currencyCallbacks + 1] = fn
		return function()
			for i = #currencyCallbacks, 1, -1 do
				if currencyCallbacks[i] == fn then
					table.remove(currencyCallbacks, i)
				end
			end
		end
	end

	function Theme.GetCurrencySectionRaw(sectionKey)
		local sections = getSectionsTable(false)
		local key = (type(sectionKey) == "string" and Theme.CURRENCY_SECTION_BY_KEY[sectionKey]) and sectionKey or "global"
		return sections and sections[key] or nil
	end

	local function legacyGlobalFormatMode()
		local db = MerchantMasterDB
		local m = type(db) == "table" and db.priceDisplayMode or nil
		if m == "no_copper" or m == "full_fixed" then return m end
		return nil
	end

	local function resolveCurrencyState(sectionKey)
		local sections = getSectionsTable(false)
		local key = (type(sectionKey) == "string" and Theme.CURRENCY_SECTION_BY_KEY[sectionKey]) and sectionKey or "global"
		local gDef = Theme.CURRENCY_BUILTIN_DEFAULTS.global

		-- Walk up parent chain to determine primary owning tier and source
		local resolved = {}
		local curKey = key
		local source, inheritedFrom = "builtin", nil
		local picked = false

		for _ = 1, 6 do
			local userCfg = sections and type(sections[curKey]) == "table" and sections[curKey] or nil
			local bDef = Theme.CURRENCY_BUILTIN_DEFAULTS[curKey]
			if userCfg and userCfg.inherit ~= true then
				if not resolved.colorMode and userCfg.colorMode and VALID_COLOR_MODES[userCfg.colorMode] then resolved.colorMode = userCfg.colorMode end
				if not resolved.unitStyle and userCfg.unitStyle and VALID_UNIT_STYLES[userCfg.unitStyle] then resolved.unitStyle = userCfg.unitStyle end
				if not resolved.formatMode and userCfg.formatMode and VALID_FORMAT_MODES[userCfg.formatMode] then resolved.formatMode = userCfg.formatMode end
				if not resolved.customPattern and type(userCfg.customPattern) == "string" and userCfg.customPattern ~= "" then resolved.customPattern = userCfg.customPattern end
				if resolved.hideLeadingZeros == nil and type(userCfg.hideLeadingZeros) == "boolean" then resolved.hideLeadingZeros = userCfg.hideLeadingZeros end
				if not picked then
					picked = true
					source = (curKey == key) and "custom" or "inherited"
					inheritedFrom = (curKey ~= key) and curKey or nil
				end
			elseif bDef and (not userCfg or userCfg.inherit ~= true) then
				if curKey == "global" and not resolved.formatMode then
					local legFmt = legacyGlobalFormatMode()
					if legFmt then resolved.formatMode = legFmt end
				end
				if not resolved.colorMode then resolved.colorMode = bDef.colorMode end
				if not resolved.unitStyle then resolved.unitStyle = bDef.unitStyle end
				if not resolved.formatMode then resolved.formatMode = bDef.formatMode end
				if not resolved.customPattern then resolved.customPattern = bDef.customPattern end
				if resolved.hideLeadingZeros == nil and type(bDef.hideLeadingZeros) == "boolean" then resolved.hideLeadingZeros = bDef.hideLeadingZeros end
				if not picked then
					picked = true
					source = (curKey == key) and "builtin" or "inherited"
					inheritedFrom = (curKey ~= key) and curKey or nil
				end
			end
			if curKey == "global" then break end
			local info = Theme.CURRENCY_SECTION_BY_KEY[curKey]
			curKey = (info and info.parent) or "global"
		end

		resolved.colorMode = resolved.colorMode or gDef.colorMode
		resolved.unitStyle = resolved.unitStyle or gDef.unitStyle
		resolved.formatMode = resolved.formatMode or legacyGlobalFormatMode() or gDef.formatMode
		resolved.customPattern = resolved.customPattern or gDef.customPattern
		if resolved.hideLeadingZeros == nil then
			resolved.hideLeadingZeros = (gDef.hideLeadingZeros == true)
		end
		resolved.source = source
		resolved.inheritedFrom = inheritedFrom
		resolved.sectionKey = key
		return resolved
	end

	function Theme.GetCurrencySectionState(sectionKey)
		return resolveCurrencyState(sectionKey)
	end

	function Theme.HasEffectiveCurrencyOverride(sectionKey)
		local sections = getSectionsTable(false)
		local key = (type(sectionKey) == "string" and Theme.CURRENCY_SECTION_BY_KEY[sectionKey]) and sectionKey or "global"
		local gDef = Theme.CURRENCY_BUILTIN_DEFAULTS.global
		local curKey = key
		for _ = 1, 6 do
			local userCfg = sections and type(sections[curKey]) == "table" and sections[curKey] or nil
			if userCfg and userCfg.inherit ~= true then
				if curKey == "global" then
					local cM = userCfg.colorMode or gDef.colorMode
					local uS = userCfg.unitStyle or gDef.unitStyle
					local fM = userCfg.formatMode or gDef.formatMode
					local hZ = (type(userCfg.hideLeadingZeros) == "boolean") and userCfg.hideLeadingZeros or (gDef.hideLeadingZeros == true)
					if cM ~= gDef.colorMode or uS ~= gDef.unitStyle or fM ~= gDef.formatMode or hZ ~= (gDef.hideLeadingZeros == true) then
						return true
					end
				else
					return true
				end
			elseif curKey ~= "global" and Theme.CURRENCY_BUILTIN_DEFAULTS[curKey] and (not userCfg or userCfg.inherit ~= true) then
				return true
			end
			if curKey == "global" then break end
			local info = Theme.CURRENCY_SECTION_BY_KEY[curKey]
			curKey = (info and info.parent) or "global"
		end
		if legacyGlobalFormatMode() ~= nil then
			return true
		end
		return false
	end

	function Theme.SetCurrencySectionConfig(sectionKey, patch)
		local key = (type(sectionKey) == "string" and Theme.CURRENCY_SECTION_BY_KEY[sectionKey]) and sectionKey or "global"
		local sections = getSectionsTable(true)
		if not sections or type(patch) ~= "table" then return nil end
		local base = resolveCurrencyState(key)
		local entry = type(sections[key]) == "table" and sections[key] or {}
		entry.inherit = nil
		if patch.colorMode ~= nil then
			if VALID_COLOR_MODES[patch.colorMode] then entry.colorMode = patch.colorMode end
		elseif entry.colorMode == nil then
			entry.colorMode = base.colorMode
		end
		if patch.unitStyle ~= nil then
			if VALID_UNIT_STYLES[patch.unitStyle] then entry.unitStyle = patch.unitStyle end
		elseif entry.unitStyle == nil then
			entry.unitStyle = base.unitStyle
		end
		if patch.formatMode ~= nil then
			if VALID_FORMAT_MODES[patch.formatMode] then entry.formatMode = patch.formatMode end
		elseif entry.formatMode == nil then
			entry.formatMode = base.formatMode
		end
		if patch.customPattern ~= nil then
			local trimmed = tostring(patch.customPattern):match("^%s*(.-)%s*$")
			if trimmed ~= "" then
				entry.customPattern = trimmed:sub(1, 24)
			end
		elseif entry.customPattern == nil and base.customPattern then
			entry.customPattern = base.customPattern
		end
		if type(patch.hideLeadingZeros) == "boolean" then
			entry.hideLeadingZeros = patch.hideLeadingZeros
		elseif entry.hideLeadingZeros == nil then
			entry.hideLeadingZeros = (base.hideLeadingZeros == true)
		end
		sections[key] = entry
		if key == "global" and entry.formatMode then
			if entry.formatMode == "compact" or entry.formatMode == "no_copper" or entry.formatMode == "full_fixed" then
				MerchantMasterDB.priceDisplayMode = entry.formatMode
				lastLegacyMode = MerchantMasterDB.priceDisplayMode
			else
				MerchantMasterDB.priceDisplayMode = "compact"
				lastLegacyMode = "compact"
			end
		end
		Theme.BumpCurrencyRevision()
		return resolveCurrencyState(key)
	end

	function Theme.ClearCurrencySectionOverride(sectionKey, forceInherit)
		local key = (type(sectionKey) == "string" and Theme.CURRENCY_SECTION_BY_KEY[sectionKey]) and sectionKey or "global"
		local sections = getSectionsTable(forceInherit == true and key ~= "global")
		if sections then
			if forceInherit == true and key ~= "global" and Theme.CURRENCY_BUILTIN_DEFAULTS[key] then
				sections[key] = { inherit = true }
			else
				sections[key] = nil
			end
		end
		if key == "global" and type(MerchantMasterDB) == "table" then
			MerchantMasterDB.priceDisplayMode = "compact"
			lastLegacyMode = "compact"
		end
		Theme.BumpCurrencyRevision()
		return resolveCurrencyState(key)
	end

	function Theme.ApplyCurrencyToGroup(groupKey)
		local gk = (type(groupKey) == "string" and Theme.CURRENCY_SECTION_BY_KEY[groupKey]) and groupKey or "global"
		local sections = getSectionsTable(true)
		if not sections then return end
		local eff = resolveCurrencyState(gk)
		sections[gk] = {
			colorMode = eff.colorMode,
			unitStyle = eff.unitStyle,
			formatMode = eff.formatMode,
			customPattern = eff.customPattern,
			hideLeadingZeros = (eff.hideLeadingZeros == true),
		}
		for _, sec in ipairs(Theme.CURRENCY_SECTIONS) do
			if sec.key ~= gk then
				local match = (gk == "global") or (sec.parent == gk)
				if match then
					if Theme.CURRENCY_BUILTIN_DEFAULTS[sec.key] then
						sections[sec.key] = { inherit = true }
					else
						sections[sec.key] = nil
					end
				end
			end
		end
		if gk == "global" and (eff.formatMode == "compact" or eff.formatMode == "no_copper" or eff.formatMode == "full_fixed") then
			MerchantMasterDB.priceDisplayMode = eff.formatMode
			lastLegacyMode = MerchantMasterDB.priceDisplayMode
		end
		Theme.BumpCurrencyRevision()
	end

	function Theme.ResetAllCurrencyConfig()
		if type(MerchantMasterDB) == "table" then
			MerchantMasterDB.currencyDisplay = nil
			MerchantMasterDB.priceDisplayMode = "compact"
			lastLegacyMode = "compact"
		end
		Theme.BumpCurrencyRevision()
	end

	local function getCachedStyle(sectionKey)
		syncLegacyMode()
		local cacheKey = sectionKey or "global"
		local st = resolvedStyleCache[cacheKey]
		if not st then
			st = resolveCurrencyState(cacheKey)
			resolvedStyleCache[cacheKey] = st
		end
		return st
	end

	local function measureSepWidth(sep)
		if type(sep) ~= "string" or sep == "" then return 0 end
		local w = 0
		for i = 1, #sep do
			local ch = sep:sub(i, i)
			if ch == " " or ch == "." or ch == "," or ch == ":" then
				w = w + 4
			else
				w = w + 7
			end
		end
		return w
	end

	function Theme.GetCurrencyColumnWidth(sectionKey, isSigned)
		local st = getCachedStyle(sectionKey)
		local unitW = (st.unitStyle == "icons") and 11 or 7
		local digitW = 7
		local signW = isSigned and 7 or 0
		local mode = st.formatMode or "compact"
		local showG, showS, showC = true, true, true
		local gDigits, sDigits, cDigits = 4, 2, 2
		local gCommas = true
		local sepGS, sepSC = "", ""

		if mode == "no_copper" then
			showC = false
			sepGS = " "
		elseif mode == "full_fixed" or mode == "compact" then
			sepGS = " "
			sepSC = " "
		elseif mode == "fixed_4g" then
			gDigits = 5
			gCommas = false
		elseif mode == "custom" then
			local patSpec = parseCurrencyPattern(st.customPattern)
			showG = patSpec.showG
			showS = patSpec.showS
			showC = patSpec.showC
			gDigits = math.max(4, patSpec.minG or 1)
			gCommas = (patSpec.commas == true)
			if showG then
				sDigits = 2
			elseif showS then
				sDigits = math.max(4, patSpec.minS or 1)
			end
			if showS then
				cDigits = 2
			elseif showG then
				cDigits = math.max(4, patSpec.minC or 1)
			else
				cDigits = math.max(6, patSpec.minC or 1)
			end
			sepGS = patSpec.sepGS or ""
			sepSC = patSpec.sepSC or ""
		end

		local w = signW
		if showG then
			local commaW = (gCommas and gDigits >= 4) and (math.floor((gDigits - 1) / 3) * 4) or 0
			w = w + gDigits * digitW + commaW + unitW
		end
		if showS then
			if showG and sepGS ~= "" then
				w = w + measureSepWidth(sepGS)
			end
			w = w + sDigits * digitW + unitW
		end
		if showC then
			local sep = showS and sepSC or (showG and sepGS or "")
			if (showG or showS) and sep ~= "" then
				w = w + measureSepWidth(sep)
			end
			w = w + cDigits * digitW + unitW
		end
		return math.ceil(w + 14)
	end

	-- signed: true = +green / -red, "neutral" = signed in text ink,
	-- "cost" = unsigned text ink (a negative cost is a gain: "-" in positive green).
	-- marketDir: > 0 up/green, < 0 down/red when colorMode == "market".
	local function formatMoneyInternal(copper, signed, noCopperWhenGold, modeOverride, sectionKey, marketDir, styleOverride, paletteOverride)
		local ink
		if type(paletteOverride) == "table" then
			ink = customInkCache[paletteOverride]
			if not ink then
				ink = buildInk(paletteOverride)
				customInkCache[paletteOverride] = ink
			end
		else
			ink = moneyInk(paletteKey())
		end
		local isSecret = _G.issecretvalue
		if type(isSecret) == "function" then
			local ok, secret = pcall(isSecret, copper)
			if not ok or secret then return ink.dash, 0, 0, 0 end
		end
		if type(copper) ~= "number" or copper ~= copper or copper == math.huge or copper == -math.huge then
			return ink.dash, 0, 0, 0
		end

		local st = (styleOverride == nil and modeOverride == nil) and getCachedStyle(sectionKey) or nil
		local colorMode, unitStyle, effMode, customPattern, hideLead
		if st then
			colorMode, unitStyle, effMode, customPattern = st.colorMode, st.unitStyle, st.formatMode, st.customPattern
			hideLead = (st.hideLeadingZeros == true)
		else
			local base = getCachedStyle(sectionKey)
			colorMode = (styleOverride and styleOverride.colorMode) or base.colorMode
			unitStyle = (styleOverride and styleOverride.unitStyle) or base.unitStyle
			effMode = modeOverride or (styleOverride and styleOverride.formatMode) or base.formatMode
			customPattern = (styleOverride and styleOverride.customPattern) or base.customPattern
			if styleOverride and type(styleOverride.hideLeadingZeros) == "boolean" then
				hideLead = styleOverride.hideLeadingZeros
			else
				hideLead = (base.hideLeadingZeros == true)
			end
		end

		local neutralSign = (signed == "neutral")
		local absVal = math.floor(math.abs(copper) + 0.5)
		local neg = (absVal > 0) and (copper < 0)
		local pos = (absVal > 0) and (signed == true or neutralSign) and (copper > 0)
		local g = math.floor(absVal / 10000)
		local s = math.floor((absVal % 10000) / 100)
		local c = absVal % 100

		local patSpec = nil
		local customTotalS = nil
		if effMode == "no_copper" then
			local roundedS = math.floor((math.abs(copper) + 50) / 100)
			if roundedS == 0 then
				neg = false
				pos = false
			end
			g = math.floor(roundedS / 100)
			s = roundedS % 100
			c = 0
		elseif effMode == "custom" then
			patSpec = parseCurrencyPattern(customPattern)
			if patSpec.showG and not patSpec.showS and not patSpec.showC then
				local roundedG = math.floor((math.abs(copper) + 5000) / 10000)
				if roundedG == 0 then neg, pos = false, false end
				g, s, c = roundedG, 0, 0
			elseif patSpec.showS and not patSpec.showC then
				local roundedS = math.floor((math.abs(copper) + 50) / 100)
				if roundedS == 0 then neg, pos = false, false end
				customTotalS = roundedS
				g = math.floor(roundedS / 100)
				s = roundedS % 100
				c = 0
			end
		end

		local numG, numS, numC
		if colorMode == "currency" then
			numG, numS, numC = ink.goldNum, ink.silverNum, ink.copperNum
		elseif colorMode == "mono" then
			numG, numS, numC = ink.text, ink.text, ink.text
		else
			local num = ink.text
			local md = (type(marketDir) == "number") and marketDir or nil
			if md and md ~= 0 then
				num = (md > 0) and ink.pos or ink.neg
			elseif signed == "cost" then
				if neg then num = ink.pos end
			elseif not neutralSign then
				if pos then
					num = ink.pos
				elseif neg then
					num = ink.neg
				end
			end
			numG, numS, numC = num, num, num
		end

		local sign = neg and "-" or (pos and "+" or "")
		local gTag = (unitStyle == "icons") and ink.gIcon or ink.g
		local sTag = (unitStyle == "icons") and ink.sIcon or ink.s
		local cTag = (unitStyle == "icons") and ink.cIcon or ink.c

		local text
		if effMode == "no_copper" then
			if g > 0 then
				text = numG .. sign .. commaInt(g) .. gTag .. " " .. numS .. TWO_DIGITS[s] .. sTag
			else
				text = numS .. sign .. s .. sTag
			end
		elseif effMode == "full_fixed" then
			if hideLead then
				if g > 0 then
					text = numG .. sign .. commaInt(g) .. gTag .. " " .. numS .. TWO_DIGITS[s] .. sTag .. " " .. numC .. TWO_DIGITS[c] .. cTag
				elseif s > 0 then
					text = numS .. sign .. tostring(s) .. sTag .. " " .. numC .. TWO_DIGITS[c] .. cTag
				else
					text = numC .. sign .. tostring(c) .. cTag
				end
			else
				local gStr = g < 10 and TWO_DIGITS[g] or commaInt(g)
				text = numG .. sign .. gStr .. gTag .. " " .. numS .. TWO_DIGITS[s] .. sTag .. " " .. numC .. TWO_DIGITS[c] .. cTag
			end
		elseif effMode == "zero_padded" then
			if hideLead then
				if g > 0 then
					text = numG .. sign .. commaInt(g) .. gTag .. numS .. TWO_DIGITS[s] .. sTag .. numC .. TWO_DIGITS[c] .. cTag
				elseif s > 0 then
					text = numS .. sign .. tostring(s) .. sTag .. numC .. TWO_DIGITS[c] .. cTag
				else
					text = numC .. sign .. tostring(c) .. cTag
				end
			else
				text = numG .. sign .. commaInt(g) .. gTag .. numS .. TWO_DIGITS[s] .. sTag .. numC .. TWO_DIGITS[c] .. cTag
			end
		elseif effMode == "fixed_4g" then
			local gStr = string.format("%04d", g)
			text = numG .. sign .. gStr .. gTag .. numS .. TWO_DIGITS[s] .. sTag .. numC .. TWO_DIGITS[c] .. cTag
		elseif effMode == "unpadded_all" then
			if hideLead then
				if g > 0 then
					text = numG .. sign .. commaInt(g) .. gTag .. numS .. tostring(s) .. sTag .. numC .. tostring(c) .. cTag
				elseif s > 0 then
					text = numS .. sign .. tostring(s) .. sTag .. numC .. tostring(c) .. cTag
				else
					text = numC .. sign .. tostring(c) .. cTag
				end
			else
				text = numG .. sign .. commaInt(g) .. gTag .. numS .. tostring(s) .. sTag .. numC .. tostring(c) .. cTag
			end
		elseif effMode == "custom" and patSpec then
			local outParts = {}
			local signUsed = false
			local function emit(prefixInk, str, tag)
				local pfx = (not signUsed) and sign or ""
				signUsed = true
				outParts[#outParts + 1] = prefixInk .. pfx .. str .. tag
			end
			if hideLead then
				local emittedG, emittedS, emittedAny = false, false, false
				if patSpec.showG then
					local gVal = g
					if gVal > 0 or (not patSpec.showS and not patSpec.showC) then
						local gOut = patSpec.commas and commaInt(gVal) or tostring(gVal)
						emit(numG, gOut, gTag)
						emittedG = true
						emittedAny = true
					end
				end
				if patSpec.showS then
					local sVal = patSpec.showG and s or (customTotalS or math.floor(absVal / 100))
					if emittedAny or sVal > 0 or (not patSpec.showC) then
						if emittedG and patSpec.sepGS ~= "" then outParts[#outParts + 1] = patSpec.sepGS end
						local sStr
						if not emittedAny then
							sStr = tostring(sVal)
						else
							sStr = (patSpec.minS >= 2 and sVal < 100) and TWO_DIGITS[sVal] or tostring(sVal)
						end
						emit(numS, sStr, sTag)
						emittedS = true
						emittedAny = true
					end
				end
				if patSpec.showC then
					local cVal
					if patSpec.showS then
						cVal = c
					elseif patSpec.showG then
						cVal = absVal % 10000
					else
						cVal = absVal
					end
					if emittedAny then
						local sep = (emittedS and patSpec.sepSC) or (emittedG and patSpec.sepGS) or ""
						if sep ~= "" then outParts[#outParts + 1] = sep end
					end
					local cStr
					if not emittedAny then
						cStr = tostring(cVal)
					else
						cStr = (patSpec.minC >= 2 and cVal < 100) and TWO_DIGITS[cVal] or tostring(cVal)
					end
					emit(numC, cStr, cTag)
				end
			else
				if patSpec.showG then
					local gVal = g
					emit(numG, formatGoldStr(gVal, patSpec.minG, patSpec.commas), gTag)
				end
				if patSpec.showS then
					if patSpec.showG and patSpec.sepGS ~= "" then outParts[#outParts + 1] = patSpec.sepGS end
					local sVal = patSpec.showG and s or (customTotalS or math.floor(absVal / 100))
					local sStr = (patSpec.minS >= 2 and sVal < 100) and TWO_DIGITS[sVal] or tostring(sVal)
					emit(numS, sStr, sTag)
				end
				if patSpec.showC then
					local sep = patSpec.showS and patSpec.sepSC or (patSpec.showG and patSpec.sepGS or "")
					if sep ~= "" then outParts[#outParts + 1] = sep end
					local cVal
					if patSpec.showS then
						cVal = c
					elseif patSpec.showG then
						cVal = absVal % 10000
					else
						cVal = absVal
					end
					local cStr = (patSpec.minC >= 2 and cVal < 100) and TWO_DIGITS[cVal] or tostring(cVal)
					emit(numC, cStr, cTag)
				end
			end
			text = table.concat(outParts)
		elseif g > 0 then
			if c > 0 and not noCopperWhenGold then
				text = numG .. sign .. commaInt(g) .. gTag .. " " .. numS .. TWO_DIGITS[s] .. sTag .. " " .. numC .. TWO_DIGITS[c] .. cTag
			else
				text = numG .. sign .. commaInt(g) .. gTag .. " " .. numS .. TWO_DIGITS[s] .. sTag
			end
		elseif s > 0 then
			text = numS .. sign .. s .. sTag .. " " .. numC .. TWO_DIGITS[c] .. cTag
		else
			text = numC .. sign .. c .. cTag
		end
		return text, g, s, c
	end

	function Theme.FormatMoneyParts(copper, signed, noCopperWhenGold, modeOverride, sectionKey, marketDir)
		local text, g, s, c = formatMoneyInternal(copper, signed, noCopperWhenGold, modeOverride, sectionKey, marketDir)
		return { text = text, g = g, s = s, c = c }
	end

	-- Same string as Theme.FormatMoneyParts(...).text without the per-call table (hot path for table cells).
	function Theme.FormatMoneyText(copper, signed, noCopperWhenGold, modeOverride, sectionKey, marketDir)
		return (formatMoneyInternal(copper, signed, noCopperWhenGold, modeOverride, sectionKey, marketDir))
	end

	function Theme.FormatCurrency(copper, opts)
		if type(opts) ~= "table" then
			return (formatMoneyInternal(copper))
		end
		local effSigned = opts.neutral and "neutral" or opts.signed
		return (formatMoneyInternal(copper, effSigned, opts.noCopperWhenGold == true, opts.modeOverride, opts.section, opts.marketDir, opts.styleOverride, opts.paletteOverride))
	end

	function Theme.FormatMoneyFable(copper, signed, opts)
		local effSigned = (opts and opts.neutral) and "neutral" or signed
		local sec = opts and opts.section or nil
		local effMode = opts and opts.priceDisplayMode or nil
		local effStyle = opts and opts.styleOverride or nil
		local effPal = opts and opts.paletteOverride or nil
		local mDir = opts and opts.marketDir or nil
		local noCop = (effMode == "compact") and true or false
		if not effMode and not effStyle and sec then
			noCop = (getCachedStyle(sec).formatMode == "compact")
		elseif not effMode and not effStyle then
			noCop = (Theme.GetPriceDisplayMode() == "compact")
		end
		return (formatMoneyInternal(copper, effSigned, noCop, effMode, sec, mDir, effStyle, effPal))
	end
end

---------------------------------------------------------------------------------------------------
-- Theme-Safe |cff Colour Translation (legacy hardcoded hexes + the other appearance's palette)

-- Legacy WoW-style literals still emitted by the data model (Pricing / Calculators) and older views.
local LEGACY_HEX_ROLES = {
	hexText      = { "ffffff" },
	hexSecondary = { "dddddd", "cccccc", "c8c0b0" },
	hexMuted     = { "b0b0b0", "bbbbbb", "aaaaaa", "9d9d9d", "999999", "888888", "777777", "6e6b64", "6e6e73", "555555" },
	hexPositive  = { "1eff00", "00ff00", "33ff33", "33ff66", "55ff55", "66ee66", "66ee88", "88ff88", "44ff88", "44ffaa",
		"44ee66", "99ee99", "88dd88", "55ff88", "55ee88", "44ddaa" },
	hexBlue      = { "44ddff", "66ccff", "77ddff", "88ddff", "88eeff", "66aaff", "88ccff", "66eeff", "0091ff", "0088ff" },
	hexWarning   = { "ffd100", "ffd200", "ffdf7a", "ffe080", "ffcc00", "ffcc44", "ffcc55", "ffb833", "ffaa33", "ffaa44",
		"ffc844", "ffc855", "eecc55", "ffd244", "ff9944", "ff9933", "ff5533", "b34a00" }, -- ff5533 = "Hot" demand
	hexDanger    = { "ff5555", "ff6644", "ff6666", "ff7744", "ff8844", "ff8888", "ff6655", "d62429" },
	hexPurple    = { "cc88ff", "a335ee" },
}
-- Literals that are already appearance-aware pairs (Theme.FormatSalesPerDay): only swap sides.
local MODE_PAIRED_HEX = {
	{ dark = "7fd4ff", light = "0066cc" }, -- Sales / Day value
}
local PALETTE_HEX_KEYS = {
	"hexText", "hexSecondary", "hexMuted", "hexPositive", "hexBlue", "hexWarning", "hexDanger", "hexPurple",
	"hexGold", "hexSilver", "hexCopper", "hexInfo",
}
themeHexMaps = {}

local function themeHexMap(mode)
	local map = themeHexMaps[mode]
	if map then return map end
	local pal = paletteByKey(mode)
	local custom = Theme.SKIN_PALETTES and Theme.SKIN_PALETTES[mode] ~= nil
	local others = { Theme.PALETTES[mode == "light" and "dark" or "light"] }
	if custom then
		-- A Warcraft skin also adopts text baked under Dark, Light and every other Warcraft skin.
		others = { Theme.PALETTES.dark, Theme.PALETTES.light }
		for _, info in ipairs(Theme.UI_SKINS or {}) do
			local sp = Theme.SKIN_PALETTES[info.key]
			if sp and sp ~= pal then others[#others + 1] = sp end
		end
	end
	map = {}
	for role, list in pairs(LEGACY_HEX_ROLES) do
		for _, hex in ipairs(list) do map[hex] = pal[role] end
	end
	-- Text baked while the other appearance was active (cached rows, re-set labels) follows the switch.
	for _, other in ipairs(others) do
		for _, key in ipairs(PALETTE_HEX_KEYS) do
			if other[key] and pal[key] and map[other[key]] == nil then map[other[key]] = pal[key] end
		end
	end
	local otherMode = (mode == "light") and "dark" or "light"
	if custom then otherMode = "light" end
	for _, pair in ipairs(MODE_PAIRED_HEX) do
		map[pair[otherMode]] = pair[custom and "dark" or mode]
	end
	if mode == "light" then map["7a766e"] = pal.hexMuted end -- dark-only Sales / Day zero ink
	-- The active palette always maps onto itself.
	for _, key in ipairs(PALETTE_HEX_KEYS) do
		if pal[key] then map[pal[key]] = pal[key] end
	end
	for _, pair in ipairs(MODE_PAIRED_HEX) do
		local m = custom and "dark" or mode
		map[pair[m]] = pair[m]
	end
	themeHexMaps[mode] = map
	return map
end

-- Cell strings repeat heavily across rows and refreshes: memoize per hex map (bounded, then reset).
local strfind = string.find
local translateMemo = setmetatable({}, { __mode = "k" })
local function translateHex(str, map)
	if type(str) ~= "string" or not strfind(str, "|[cC]", 1) then return str end
	local memo = translateMemo[map]
	if not memo then
		memo = { n = 0 }
		translateMemo[map] = memo
	end
	local hit = memo[str]
	if hit then return hit end
	local out = str:gsub("|[cC][fF][fF](%x%x%x%x%x%x)", function(hex)
		local to = map[hex] or map[hex:lower()]
		if to then return "|cff" .. to end
	end)
	if memo.n >= 4096 then
		memo = { n = 0 }
		translateMemo[map] = memo
	end
	memo[str] = out
	memo.n = memo.n + 1
	return out
end

-- Translate every legacy / other-appearance colour code in `str` to the active palette.
function Theme.ThemeText(str)
	return translateHex(str, themeHexMap(paletteKey()))
end

-- GameTooltip keeps its dark Blizzard backdrop in both appearances, so ink baked from the Light
-- palette is lifted back to the Dark palette there. Light-palette hexes only: LEGACY_HEX_ROLES
-- (1eff00, ffd100, a335ee, ...) are Blizzard's own item-quality / spell / quest tooltip colours and
-- the OnShow hook below sees every tooltip in the game.
local tooltipLiftMap
local function lightToDarkTooltipMap()
	if tooltipLiftMap then return tooltipLiftMap end
	local light, dark = Theme.PALETTES.light, Theme.PALETTES.dark
	local map = {}
	for _, key in ipairs(PALETTE_HEX_KEYS) do
		if light[key] and dark[key] and map[light[key]] == nil then map[light[key]] = dark[key] end
	end
	for _, pair in ipairs(MODE_PAIRED_HEX) do
		map[pair.light] = pair.dark
	end
	tooltipLiftMap = map
	return map
end

function Theme.TooltipText(str)
	if not (currentSkin == "standard" and currentMode == "light") then return str end
	return translateHex(str, lightToDarkTooltipMap())
end

-- Route every later SetText on a FontString through Theme.ThemeText.
-- One shared override (no per-widget closure): table rows create dozens of cells per frame.
local function themedSetText(self, text, alreadyThemed)
	-- Plain strings (most cells) and pre-themed cell strings skip the translator entirely
	if not alreadyThemed and type(text) == "string" and strfind(text, "|c", 1, true) then
		local pk = paletteKey()
		text = translateHex(text, themeHexMaps[pk] or themeHexMap(pk))
	end
	return self._mmRawSetText(self, text)
end
function Theme.AutoThemeText(fs)
	if not fs or fs._mmThemedText or not fs.SetText then return fs end
	fs._mmRawSetText = fs.SetText
	fs._mmThemedText = true
	fs.SetText = themedSetText
	return fs
end

-- Theme-translate every cell of a freshly built table row (cells are FontStrings or { fs = FontString }).
function Theme.AutoThemeCells(row)
	for _, cell in ipairs((row and row.cells) or {}) do
		local fs = (type(cell) == "table" and cell.fs) or cell
		if fs and fs.SetText and not fs._mmThemedText then
			Theme.AutoThemeText(fs)
			-- Re-apply only text that already carries a colour code from the row's first fill
			local txt = fs.GetText and fs:GetText()
			if type(txt) == "string" and strfind(txt, "|c", 1, true) then fs:SetText(txt) end
		end
	end
end

-- Light appearance bakes dark ink (black numerals, burnished g / s / c) into money strings; lift it
-- back to the dark palette whenever those strings land on the always-dark GameTooltip.
do
	local LINE_SIDES = { "TextLeft", "TextRight" }
	local recentLift = setmetatable({}, { __mode = "k" })
	local function lineText(fs) return fs:GetText() end
	local function safeTipRead(v)
		if issecretvalue and issecretvalue(v) then return false end
		if type(v) == "table" and issecrettable and issecrettable(v) then return false end
		return true
	end
	local function nowTick()
		if type(_G.GetTime) == "function" then
			local ok, t = pcall(_G.GetTime)
			if ok and type(t) == "number" then return t end
		end
		return nil
	end
	local function getTipOwner(tip)
		if not tip or type(tip.GetOwner) ~= "function" then return nil end
		local ok, owner = pcall(tip.GetOwner, tip)
		if not ok or owner == nil or not safeTipRead(owner) then return nil end
		if type(owner) == "table" or type(owner) == "userdata" then
			return owner
		end
		return nil
	end
	local function getTipNumLines(tip)
		if not tip or type(tip.NumLines) ~= "function" then return 0 end
		local ok, n = pcall(tip.NumLines, tip)
		if ok and type(n) == "number" then return n end
		return 0
	end
	local function isMerchantMasterOwner(owner)
		local cur = owner
		local panel = ns.app and ns.app.panel or nil
		local minFrame = ns.MinimizedBar and type(ns.MinimizedBar.GetFrame) == "function" and ns.MinimizedBar.GetFrame() or nil
		local hubFrame = ns.AHChrome and ns.AHChrome.hubFrame or nil
		local uiParent = _G.UIParent
		local worldFrame = _G.WorldFrame
		for _ = 1, 24 do
			if not cur or not safeTipRead(cur) or cur == uiParent or cur == worldFrame then
				return false
			end
			if (panel and cur == panel) or (minFrame and cur == minFrame) or (hubFrame and cur == hubFrame) then
				return true
			end
			if type(cur) == "table" and (cur._mmOwnedFrame == true
				or cur._mmPlate ~= nil
				or cur._mmPillSwitch ~= nil
				or cur._mmStyled ~= nil
				or cur._mmFramed ~= nil
				or cur._mmModalChromeToken ~= nil
				or cur._mmCard ~= nil
				or cur._mmOpacityControl ~= nil) then
				return true
			end
			if type(cur.GetName) == "function" then
				local okN, nm = pcall(cur.GetName, cur)
				if okN and safeTipRead(nm) and type(nm) == "string" then
					if strfind(nm, "MerchantMaster", 1, true) or strfind(nm, "MerchantProfessor", 1, true) then
						return true
					end
				end
			end
			if type(cur.GetParent) ~= "function" then return false end
			local okP, parent = pcall(cur.GetParent, cur)
			if not okP or not safeTipRead(parent) then return false end
			cur = parent
		end
		return false
	end
	local function isMerchantMasterTooltip(tip)
		if not tip then return false end
		if type(tip) == "table" and tip._mmAppended == true then return true end
		local owner = getTipOwner(tip)
		if not owner then return false end
		return isMerchantMasterOwner(owner)
	end
	local function liftTooltipCore(tip)
		if (currentSkin ~= "standard" or currentMode ~= "light") or not tip or not tip.GetName or not tip.NumLines then
			return false, 0
		end
		local okName, name = pcall(tip.GetName, tip)
		if not okName or type(name) ~= "string" or name == "" then return false, 0 end
		local map = lightToDarkTooltipMap()
		local nLines = getTipNumLines(tip)
		for i = 1, nLines do
			for s = 1, #LINE_SIDES do
				local fs = _G[name .. LINE_SIDES[s] .. i]
				if fs and fs.GetText then
					local ok, txt = pcall(lineText, fs)
					-- Secret check first: a secret value must not be truth-tested, compared or indexed
					if ok and not (issecretvalue and issecretvalue(txt)) and type(txt) == "string" then
						local lifted = translateHex(txt, map)
						if lifted ~= txt then fs:SetText(lifted) end
					end
				end
			end
		end
		return true, nLines
	end
	local function stampRecentLift(tip, nLines)
		local rec = recentLift[tip]
		if not rec then
			rec = {}
			recentLift[tip] = rec
		end
		rec.active = true
		rec.t = nowTick()
		rec.lines = nLines ~= nil and nLines or getTipNumLines(tip)
		rec.owner = getTipOwner(tip)
	end
	local function clearRecentLift(tip)
		local rec = recentLift[tip]
		if rec then
			rec.active = false
			rec.owner = nil
		end
	end
	local function matchesRecentLift(tip)
		local rec = recentLift[tip]
		if not rec or not rec.active then return false end
		if rec.t ~= nowTick() then return false end
		if rec.lines ~= getTipNumLines(tip) then return false end
		if rec.owner ~= getTipOwner(tip) then return false end
		return true
	end
	local function liftTooltip(tip)
		local ok, nLines = liftTooltipCore(tip)
		if ok then
			stampRecentLift(tip, nLines)
		end
	end
	local function onTipOnShow(tip)
		if currentSkin ~= "standard" or currentMode ~= "light" then return end
		if not isMerchantMasterTooltip(tip) then return end
		if matchesRecentLift(tip) then return end
		local ok, nLines = liftTooltipCore(tip)
		if ok then
			stampRecentLift(tip, nLines)
		end
	end
	local function onTipShow(tip)
		if currentSkin ~= "standard" or currentMode ~= "light" then
			clearRecentLift(tip)
			return
		end
		if matchesRecentLift(tip) then
			clearRecentLift(tip)
			return
		end
		clearRecentLift(tip)
		if not isMerchantMasterTooltip(tip) then return end
		liftTooltipCore(tip)
	end
	local function onTipHide(tip)
		clearRecentLift(tip)
		if type(tip) == "table" then tip._mmAppended = nil end
	end
	Theme.LiftTooltip = liftTooltip
	for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
		if type(tip) == "table" and not tip._mmTooltipLiftHooked then
			tip._mmTooltipLiftHooked = true
			if tip.HookScript then
				tip:HookScript("OnShow", onTipOnShow)
				tip:HookScript("OnHide", onTipHide)
			end
			if type(_G.hooksecurefunc) == "function" and type(tip.Show) == "function" then
				_G.hooksecurefunc(tip, "Show", onTipShow)
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- 9-Slice Rounded Rectangles, Liquid Glass Surfaces, Icons & Cards

local function setTex(tex, path)
	if tex and tex.SetTexture then
		tex:SetTexture(path)
	end
	return tex
end

local function unpackColor(r, g, b, a, fallback)
	if type(r) == "table" then
		return r[1] or 1, r[2] or 1, r[3] or 1, (r[4] ~= nil) and r[4] or 1
	end
	if r ~= nil then
		return r, g or 1, b or 1, (a ~= nil) and a or 1
	end
	if fallback then
		return fallback[1] or 1, fallback[2] or 1, fallback[3] or 1, (fallback[4] ~= nil) and fallback[4] or 1
	end
	return 1, 1, 1, 1
end

local function sliceTex(owner, layer, sub, texPath, l, r, t, b)
	local s = math.max(-8, math.min(7, math.floor(tonumber(sub) or 0)))
	local x = owner:CreateTexture(nil, layer or "BACKGROUND", nil, s)
	setTex(x, texPath)
	if x.SetTexCoord then x:SetTexCoord(l, r, t, b) end
	return x
end

local function resolveIconPath(name)
	if type(name) ~= "string" or name == "" then
		return Theme.ASSETS.icon_grid
	end
	if name:find("\\", 1, true) or name:find("/", 1, true) then
		return name
	end
	if Theme.ASSETS[name] then
		return Theme.ASSETS[name]
	end
	local short = name:gsub("^i%-", ""):gsub("^icon_", "")
	if Theme.ASSETS.icons[short] then
		return Theme.ASSETS.icons[short]
	end
	return APPLE_ROOT .. "icon_" .. short
end

function Theme.AppleIcon(parent, name, size, colorTbl)
	local sz = size or 16
	local ic = parent:CreateTexture(nil, "ARTWORK")
	ic:SetSize(sz, sz)
	setTex(ic, resolveIconPath(name))
	local col = colorTbl or Theme.COLORS.textSecondary
	if ic.SetVertexColor and col then
		ic:SetVertexColor(col[1] or 1, col[2] or 1, col[3] or 1, (col[4] ~= nil) and col[4] or 1)
	end
	return ic
end

local function pill3Slice(owner, anchor, layer, sub, capW, inset, cr, cg, cb, ca, texPath)
	anchor = anchor or owner
	inset = inset or 0
	capW = math.max(4, capW or 16)
	local lef = sliceTex(owner, layer, sub, texPath, 0, 0.5, 0, 1)
	lef:SetWidth(capW)
	lef:SetPoint("TOPLEFT", anchor, "TOPLEFT", inset, -inset)
	lef:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", inset, inset)

	local rig = sliceTex(owner, layer, sub, texPath, 0.5, 1, 0, 1)
	rig:SetWidth(capW)
	rig:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -inset, -inset)
	rig:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -inset, inset)

	local mid = sliceTex(owner, layer, sub, texPath, 0.49, 0.51, 0, 1)
	mid:SetPoint("TOPLEFT", lef, "TOPRIGHT")
	mid:SetPoint("BOTTOMRIGHT", rig, "BOTTOMLEFT")

	local p = { pieces = { lef, mid, rig } }
	function p:SetColor(r, g, b, a)
		local rr, gg, bb, aa = unpackColor(r, g, b, a)
		for _, t in ipairs(self.pieces) do
			if t.SetVertexColor then t:SetVertexColor(rr, gg, bb, aa) end
		end
	end
	function p:SetAlpha(a)
		for _, t in ipairs(self.pieces) do
			if t.SetAlpha then t:SetAlpha(a) end
		end
	end
	function p:SetShown(v)
		for _, t in ipairs(self.pieces) do
			if t.SetShown then t:SetShown(v) elseif v then t:Show() else t:Hide() end
		end
	end
	function p:SetCapWidth(newCapW)
		local w = math.max(4, math.floor((tonumber(newCapW) or capW) + 0.5))
		lef:SetWidth(w)
		rig:SetWidth(w)
	end
	local rr, gg, bb, aa = unpackColor(cr, cg, cb, ca)
	p:SetColor(rr, gg, bb, aa)
	return p
end

function Theme.RoundRect(owner, anchor, layer, sub, c, inset, cr, cg, cb, ca, texPath, opts)
	anchor = anchor or owner
	inset = inset or 0
	local useTex = texPath or RR_TEX
	if useTex == Theme.ASSETS.pill_fill or useTex == Theme.ASSETS.pill_stroke then
		return pill3Slice(owner, anchor, layer, sub, c, inset, cr, cg, cb, ca, useTex)
	end
	local openRight = opts and opts.openRight
	local openLeft = opts and opts.openLeft
	if useTex == Theme.ASSETS.glass_r22_fill then
		if openRight then
			useTex = Theme.ASSETS.glass_r22_openright_fill
		elseif openLeft then
			useTex = Theme.ASSETS.glass_r22_openleft_fill
		end
	end
	local isRing = (type(useTex) == "string" and useTex:find("_stroke", 1, true) ~= nil)
	local A, B = 0.25, 0.75
	local tlU0, tlU1, tlV0, tlV1 = 0, A, 0, A
	local trU0, trU1, trV0, trV1 = B, 1, 0, A
	local blU0, blU1, blV0, blV1 = 0, A, B, 1
	local brU0, brU1, brV0, brV1 = B, 1, B, 1
	local lefU0, lefU1 = 0, A
	local rigU0, rigU1 = B, 1
	if openRight then
		trU0, trU1 = A, B
		brU0, brU1 = A, B
		if not isRing then rigU0, rigU1 = A, B end
	end
	if openLeft then
		tlU0, tlU1 = A, B
		blU0, blU1 = A, B
		if not isRing then lefU0, lefU1 = A, B end
	end

	local tl  = sliceTex(owner, layer, sub, useTex, tlU0, tlU1, tlV0, tlV1); tl:SetSize(c, c); tl:SetPoint("TOPLEFT", anchor, "TOPLEFT", inset, -inset)
	local tr  = sliceTex(owner, layer, sub, useTex, trU0, trU1, trV0, trV1); tr:SetSize(c, c); tr:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -inset, -inset)
	local bl  = sliceTex(owner, layer, sub, useTex, blU0, blU1, blV0, blV1); bl:SetSize(c, c); bl:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", inset, inset)
	local br  = sliceTex(owner, layer, sub, useTex, brU0, brU1, brV0, brV1); br:SetSize(c, c); br:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -inset, inset)
	local top = sliceTex(owner, layer, sub, useTex, A, B, 0, A); top:SetPoint("TOPLEFT", tl, "TOPRIGHT"); top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
	local bot = sliceTex(owner, layer, sub, useTex, A, B, B, 1); bot:SetPoint("TOPLEFT", bl, "TOPRIGHT"); bot:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
	local pieces = { tl, tr, bl, br, top, bot }
	if not (isRing and openLeft) then
		local lef = sliceTex(owner, layer, sub, useTex, lefU0, lefU1, A, B)
		lef:SetPoint("TOPLEFT", tl, "BOTTOMLEFT"); lef:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
		pieces[#pieces + 1] = lef
	end
	if not (isRing and openRight) then
		local rig = sliceTex(owner, layer, sub, useTex, rigU0, rigU1, A, B)
		rig:SetPoint("TOPLEFT", tr, "BOTTOMLEFT"); rig:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
		pieces[#pieces + 1] = rig
	end
	local p = { pieces = pieces }
	if not isRing then
		local mid = sliceTex(owner, layer, sub, useTex, A, B, A, B)
		mid:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT")
		mid:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
		p.pieces[#p.pieces + 1] = mid
	end
	function p:SetColor(r, g, b, a)
		local rr, gg, bb, aa = unpackColor(r, g, b, a)
		for _, t in ipairs(self.pieces) do
			if t.SetVertexColor then t:SetVertexColor(rr, gg, bb, aa) end
		end
	end
	function p:SetAlpha(a)
		for _, t in ipairs(self.pieces) do
			if t.SetAlpha then t:SetAlpha(a) end
		end
	end
	function p:SetShown(v)
		for _, t in ipairs(self.pieces) do
			if t.SetShown then t:SetShown(v) elseif v then t:Show() else t:Hide() end
		end
	end
	function p:SetCornerSize(newC)
		local sz = math.max(1, math.floor((tonumber(newC) or c) + 0.5))
		tl:SetSize(sz, sz)
		tr:SetSize(sz, sz)
		bl:SetSize(sz, sz)
		br:SetSize(sz, sz)
	end
	local rr, gg, bb, aa = unpackColor(cr, cg, cb, ca)
	p:SetColor(rr, gg, bb, aa)
	return p
end

function Theme.Nine(owner, anchor, texPath, c, out, layer, sub, opts)
	anchor = anchor or owner
	out = out or 0
	local openRight = opts and opts.openRight
	local openLeft = opts and opts.openLeft
	local useTex = texPath
	if useTex == Theme.ASSETS.glass_r22_fill then
		if openRight then
			useTex = Theme.ASSETS.glass_r22_openright_fill
		elseif openLeft then
			useTex = Theme.ASSETS.glass_r22_openleft_fill
		end
	end
	local A, B = 0.25, 0.75
	local tl  = sliceTex(owner, layer, sub, useTex, openLeft and A or 0, openLeft and B or A, 0, A); tl:SetSize(c, c); tl:SetPoint("TOPLEFT", anchor, "TOPLEFT", -out, out)
	local tr  = sliceTex(owner, layer, sub, useTex, openRight and A or B, openRight and B or 1, 0, A); tr:SetSize(c, c); tr:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", out, out)
	local bl  = sliceTex(owner, layer, sub, useTex, openLeft and A or 0, openLeft and B or A, B, 1); bl:SetSize(c, c); bl:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", -out, -out)
	local br  = sliceTex(owner, layer, sub, useTex, openRight and A or B, openRight and B or 1, B, 1); br:SetSize(c, c); br:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", out, -out)
	local top = sliceTex(owner, layer, sub, useTex, A, B, 0, A); top:SetPoint("TOPLEFT", tl, "TOPRIGHT"); top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
	local bot = sliceTex(owner, layer, sub, useTex, A, B, B, 1); bot:SetPoint("TOPLEFT", bl, "TOPRIGHT"); bot:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
	local lef = sliceTex(owner, layer, sub, useTex, openLeft and A or 0, openLeft and B or A, A, B); lef:SetPoint("TOPLEFT", tl, "BOTTOMLEFT"); lef:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
	local rig = sliceTex(owner, layer, sub, useTex, openRight and A or B, openRight and B or 1, A, B); rig:SetPoint("TOPLEFT", tr, "BOTTOMLEFT"); rig:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
	local mid = sliceTex(owner, layer, sub, useTex, A, B, A, B); mid:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT"); mid:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
	local o = { pieces = { tl, tr, bl, br, top, bot, lef, rig, mid } }
	function o:SetShown(v)
		for _, t in ipairs(self.pieces) do
			if t.SetShown then t:SetShown(v) elseif v then t:Show() else t:Hide() end
		end
	end
	function o:SetAlpha(a)
		for _, t in ipairs(self.pieces) do if t.SetAlpha then t:SetAlpha(a) end end
	end
	function o:SetColor(r, g, b, a)
		local rr, gg, bb, aa = unpackColor(r, g, b, a)
		for _, t in ipairs(self.pieces) do
			if t.SetVertexColor then t:SetVertexColor(rr, gg, bb, aa) end
		end
	end
	function o:SetDesaturated(v)
		for _, t in ipairs(self.pieces) do
			if t.SetDesaturated then t:SetDesaturated(v and true or false) end
		end
	end
	return o
end

-- Apply a true WoW linear gradient to a Texture:
--   Table form:  Theme.SetGradientFill(tex, orientation, c1, c2 [, fallbackCol])
--   Scalar form: Theme.SetGradientFill(tex, orientation, lr, lg, lb, la, rr, rg, rb, ra)
--   orientation == "HORIZONTAL": first color = LEFT, second color = RIGHT
--   orientation == "VERTICAL":   first color = TOP,  second color = BOTTOM
-- WoW Texture:SetGradient("VERTICAL", minColor, maxColor) treats minColor as BOTTOM (y=0) and maxColor as TOP (y=1).
local gradColA, gradColB, gradColFactory
local function getGradientColors(r1, g1, b1, a1, r2, g2, b2, a2)
	local cc = _G.CreateColor
	if type(cc) ~= "function" then return nil, nil end
	if gradColFactory == cc and gradColA and gradColB and gradColA.SetRGBA and gradColB.SetRGBA then
		gradColA:SetRGBA(r1, g1, b1, a1)
		gradColB:SetRGBA(r2, g2, b2, a2)
		return gradColA, gradColB
	end
	local c1 = cc(r1, g1, b1, a1)
	local c2 = cc(r2, g2, b2, a2)
	if c1 and c1.SetRGBA and c2 and c2.SetRGBA then
		gradColFactory = cc
		gradColA = c1
		gradColB = c2
	end
	return c1, c2
end

function Theme.SetGradientFill(tex, orientation, a1, a2, a3, a4, a5, a6, a7, a8)
	if not tex then return false end
	local dir = (orientation == "VERTICAL") and "VERTICAL" or "HORIZONTAL"
	local c1r, c1g, c1b, c1a, c2r, c2g, c2b, c2a, fb
	if type(a1) == "table" and type(a2) == "table" then
		c1r, c1g, c1b, c1a = a1[1] or 0, a1[2] or 0, a1[3] or 0, (a1[4] ~= nil) and a1[4] or 1
		c2r, c2g, c2b, c2a = a2[1] or 0, a2[2] or 0, a2[3] or 0, (a2[4] ~= nil) and a2[4] or 1
		fb = type(a3) == "table" and a3 or nil
	elseif type(a1) == "number" and type(a2) == "number" and type(a3) == "number" then
		c1r, c1g, c1b, c1a = a1, a2, a3, (a4 ~= nil) and a4 or 1
		c2r, c2g, c2b, c2a = a5 or c1r, a6 or c1g, a7 or c1b, (a8 ~= nil) and a8 or 1
	else
		return false
	end
	local r1, g1, b1, al1, r2, g2, b2, al2
	if dir == "VERTICAL" then
		r1, g1, b1, al1 = c2r, c2g, c2b, c2a
		r2, g2, b2, al2 = c1r, c1g, c1b, c1a
	else
		r1, g1, b1, al1 = c1r, c1g, c1b, c1a
		r2, g2, b2, al2 = c2r, c2g, c2b, c2a
	end
	if tex.SetColorTexture then tex:SetColorTexture(1, 1, 1, 1) end
	if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
	if tex.SetGradient and type(_G.CreateColor) == "function" then
		local colMin, colMax = getGradientColors(r1, g1, b1, al1, r2, g2, b2, al2)
		if colMin and colMax and pcall(tex.SetGradient, tex, dir, colMin, colMax) then
			return true
		end
	elseif tex.SetGradientAlpha then
		if pcall(tex.SetGradientAlpha, tex, dir, r1, g1, b1, al1, r2, g2, b2, al2) then
			return true
		end
	end
	if tex.SetColorTexture then
		if fb then
			tex:SetColorTexture(fb[1] or 0, fb[2] or 0, fb[3] or 0, (fb[4] ~= nil) and fb[4] or 1)
		else
			tex:SetColorTexture((r1 + r2) * 0.5, (g1 + g2) * 0.5, (b1 + b2) * 0.5, (al1 + al2) * 0.5)
		end
	end
	return false
end

local APPLE_SURFACE_META = {
	glass_r22 = { fill = "glass_r22_fill", stroke = "glass_r22_stroke", c = 22, defaultFill = "winBg",     defaultStroke = "windowEdge",  specular = true  },
	glass_r16 = { fill = "glass_r16_fill", stroke = "glass_r16_stroke", c = 16, defaultFill = "toolbarBg", defaultStroke = "glassBorder", specular = true  },
	glass_r12 = { fill = "glass_r12_fill", stroke = "glass_r12_stroke", c = 12, defaultFill = "cardBg",    defaultStroke = false,         specular = false },
	glass_r10 = { fill = "glass_r10_fill", stroke = "glass_r10_stroke", c = 16, defaultFill = "cardBg",    defaultStroke = false,         specular = false },
	glass_r8  = { fill = "glass_r8_fill",  stroke = "glass_r8_stroke",  c = 16, defaultFill = "cardAltBg", defaultStroke = false,         specular = false },
	glass_r4  = { fill = "glass_r8_fill",  stroke = "glass_r8_stroke",  c = 4,  defaultFill = "cardAltBg", defaultStroke = false,         specular = false },
	pill      = { fill = "pill_fill",      stroke = "pill_stroke",      c = 16, defaultFill = "pillTrack", defaultStroke = false,         specular = false },
}

local function normalizeAppleKind(kind)
	if type(kind) ~= "string" then return "glass_r10" end
	if APPLE_SURFACE_META[kind] then return kind end
	if APPLE_SURFACE_META["glass_" .. kind] then return "glass_" .. kind end
	return "glass_r10"
end

function Theme.NineApple(frame, kind, fillColor, strokeColor, inset)
	local k = normalizeAppleKind(kind)
	local meta = APPLE_SURFACE_META[k]
	local opts = type(inset) == "table" and inset or { inset = tonumber(inset) or 0 }
	local pad = opts.inset or 0
	local anchor = opts.anchor or frame
	local layer = opts.layer or "BACKGROUND"
	local sub = opts.sub or 0

	local c = opts.cornerSize or meta.c
	local aw = (anchor.GetWidth and anchor:GetWidth()) or 0
	local ah = (anchor.GetHeight and anchor:GetHeight()) or 0
	if k == "pill" and not opts.cornerSize then
		local h = (ah > 0) and ah or 32
		c = math.max(4, math.min(24, math.floor(h * 0.5)))
	end
	if aw > 0 then c = math.min(c, math.floor(aw * 0.5)) end
	if ah > 0 then c = math.min(c, math.floor(ah * 0.5)) end
	c = math.max(1, c)

	local fillTex = Theme.ASSETS[meta.fill]
	if k == "glass_r22" then
		if opts.openRight then
			fillTex = Theme.ASSETS.glass_r22_openright_fill
		elseif opts.openLeft then
			fillTex = Theme.ASSETS.glass_r22_openleft_fill
		end
	end
	local strokeTex = Theme.ASSETS[meta.stroke]

	local function resolveCol(spec, fallbackKey)
		if spec == false then return nil end
		if spec == nil then
			if fallbackKey == false or fallbackKey == nil then return nil end
			return Theme.COLORS[fallbackKey]
		end
		if type(spec) == "string" then return Theme.COLORS[spec] or (fallbackKey and Theme.COLORS[fallbackKey]) end
		if type(spec) == "table" then return spec end
		return fallbackKey and Theme.COLORS[fallbackKey] or nil
	end

	local fc = resolveCol(fillColor, meta.defaultFill)
	local sc = resolveCol(strokeColor, meta.defaultStroke)
	local wantSpec = opts.specular
	if wantSpec == nil then wantSpec = meta.specular end
	local rimOnly = not sc and wantSpec and not opts.noSpecular
	local sliceOpts = (opts.openRight or opts.openLeft) and { openRight = opts.openRight, openLeft = opts.openLeft } or nil

	local surface = { kind = k }
	if fc then
		surface.fill = Theme.RoundRect(frame, anchor, layer, sub, c, pad, fc[1], fc[2], fc[3], fc[4] or 1, fillTex, sliceOpts)
	end
	if sc or rimOnly then
		local strokeLayer = opts.strokeLayer or ((layer == "BACKGROUND") and "BORDER" or layer)
		local color = sc or Theme.COLORS.glassBorder
		local ring = Theme.RoundRect(frame, anchor, strokeLayer, math.min(7, sub + 1), c, pad, color[1], color[2], color[3], color[4] or 1, strokeTex, sliceOpts)
		if rimOnly then
			-- Borderless controls can refresh their fill and keep the optical rim.
			surface.rim = ring
		else
			surface.stroke = ring
		end
	end

	function surface:SetFill(r, g, b, a)
		if self.fill then self.fill:SetColor(r, g, b, a) end
	end
	function surface:SetStroke(r, g, b, a)
		if self.stroke then self.stroke:SetColor(r, g, b, a) end
	end
	surface.SetBorder = surface.SetStroke
	function surface:SetShown(v)
		if self.fill then self.fill:SetShown(v) end
		local ring = self.stroke or self.rim
		if ring then ring:SetShown(v) end
	end
	function surface:SetAlpha(a)
		if self.fill then self.fill:SetAlpha(a) end
		local ring = self.stroke or self.rim
		if ring then ring:SetAlpha(a) end
	end
	function surface:SetCapWidth(capW)
		if self.fill and self.fill.SetCapWidth then self.fill:SetCapWidth(capW) end
		local ring = self.stroke or self.rim
		if ring and ring.SetCapWidth then ring:SetCapWidth(capW) end
	end
	function surface:UpdateTheme(newFill, newStroke)
		if newFill ~= nil then
			local nf = resolveCol(newFill, meta.defaultFill)
			if self.fill and nf then self.fill:SetColor(nf[1], nf[2], nf[3], nf[4] or 1) end
		elseif fillColor == nil or type(fillColor) == "string" then
			local nf = resolveCol(fillColor, meta.defaultFill)
			if self.fill and nf then self.fill:SetColor(nf[1], nf[2], nf[3], nf[4] or 1) end
		end
		if newStroke ~= nil then
			if newStroke == false then
				if self.stroke then self.stroke:SetShown(false) end
			else
				local nsCol = resolveCol(newStroke, meta.defaultStroke)
				if self.stroke and nsCol then
					self.stroke:SetShown(true)
					self.stroke:SetColor(nsCol[1], nsCol[2], nsCol[3], nsCol[4] or 1)
				end
			end
		elseif strokeColor == nil or type(strokeColor) == "string" then
			local nsCol = resolveCol(strokeColor, meta.defaultStroke)
			if self.stroke and nsCol then self.stroke:SetColor(nsCol[1], nsCol[2], nsCol[3], nsCol[4] or 1) end
		end
		if self.rim then self.rim:SetColor(Theme.COLORS.glassBorder) end
	end

	markOwnedFrame(frame)
	if not opts.noRegister and (fillColor == nil or type(fillColor) == "string" or (strokeColor == nil and meta.defaultStroke) or type(strokeColor) == "string" or surface.rim) then
		Theme.RegisterWidget(surface, function() surface:UpdateTheme() end, frame)
	end

	return surface
end

function Theme.Card(owner, anchor, c, border, fill, layer, sub)
	layer = layer or "BACKGROUND"
	sub = sub or 0
	anchor = anchor or owner
	local radius = c or 10
	local kind = (radius >= 16 and "glass_r16") or (radius >= 12 and "glass_r12") or (radius <= 6 and "glass_r8") or "glass_r10"
	local meta = APPLE_SURFACE_META[kind]
	local autoFill = (fill == nil)
	local fc = fill or Theme.COLORS.cardBg

	local card = {}
	if type(border) == "table" then
		card.border = Theme.RoundRect(owner, anchor, layer, math.min(7, sub + 1), meta.c, 0, border[1], border[2], border[3], border[4] or 1, Theme.ASSETS[meta.stroke])
	end
	card.fill = Theme.RoundRect(owner, anchor, layer, sub, meta.c, 0, fc[1], fc[2], fc[3], fc[4] or 1, Theme.ASSETS[meta.fill])
	function card:SetBorder(r, g, b, a)
		if self.border then self.border:SetColor(r, g, b, a) end
	end
	function card:SetFill(r, g, b, a) self.fill:SetColor(r, g, b, a) end
	function card:SetShown(v)
		if self.border then self.border:SetShown(v) end
		self.fill:SetShown(v)
	end
	markOwnedFrame(owner)
	if autoFill then
		Theme.RegisterWidget(card, function(_, pal)
			if autoFill then card:SetFill(pal.cardBg[1], pal.cardBg[2], pal.cardBg[3], pal.cardBg[4] or 1) end
		end, owner)
	end
	return card
end

local function hideTemplateChrome(f)
	if not f then return end
	if type(f.NineSlice) == "table" and f.NineSlice.SetAlpha then f.NineSlice:SetAlpha(0) end
	if type(f.Bg) == "table" and f.Bg.SetAlpha then f.Bg:SetAlpha(0) end
	for _, k in ipairs({
		"TopLeftCorner", "TopRightCorner", "BotLeftCorner", "BotRightCorner",
		"TopBorder", "BottomBorder", "LeftBorder", "RightBorder",
		"InsetBorderTop", "InsetBorderBottom", "InsetBorderLeft", "InsetBorderRight",
		"InsetBorderTopLeft", "InsetBorderTopRight", "InsetBorderBottomLeft", "InsetBorderBottomRight",
	}) do
		if type(f[k]) == "table" and f[k].SetAlpha then f[k]:SetAlpha(0) end
	end
end

function Theme.FramedPanel(f, fillCol, borderCol)
	if not f or f._mmFramed then return f and f._mmCard end
	f._mmFramed = true
	hideTemplateChrome(f)
	for _, r in ipairs(f.GetRegions and { f:GetRegions() } or {}) do
		if r.GetObjectType and r:GetObjectType() == "Texture" and r.SetAlpha then
			r:SetAlpha(0)
		end
	end
	local autoFill = (fillCol == nil)
	local fc = fillCol or Theme.COLORS.cardBg
	local fill = Theme.RoundRect(f, f, "BACKGROUND", 0, 16, 0, fc[1], fc[2], fc[3], fc[4] or 1, Theme.ASSETS.glass_r10_fill)
	local ring
	if type(borderCol) == "table" then
		ring = Theme.RoundRect(f, f, "OVERLAY", 3, 16, 0, borderCol[1], borderCol[2], borderCol[3], borderCol[4] or 0.85, Theme.ASSETS.glass_r10_stroke)
	end
	f._mmCard = { fill = fill, border = ring }
	markOwnedFrame(f)
	if autoFill then
		Theme.RegisterWidget(f._mmCard, function(_, pal)
			if autoFill then fill:SetColor(pal.cardBg[1], pal.cardBg[2], pal.cardBg[3], pal.cardBg[4] or 1) end
		end, f)
	end
	return f._mmCard
end

function Theme.WindowFrame(deco, frame)
	local pCol = Theme.COLORS.windowEdge or Theme.COLORS.perimeter
	local ring = Theme.RoundRect(deco, frame, "OVERLAY", 0, 22, 0, pCol[1], pCol[2], pCol[3], pCol[4] or 0.14, Theme.ASSETS.glass_r22_stroke)
	local function syncShown()
		local minimized = (frame and frame._mmMinimized == true)
		if ring.SetShown then
			ring:SetShown(not Theme.IsCustomSkin() and not minimized)
		end
		if frame and frame._mmOuterShadow and frame._mmOuterShadow.SetShown then
			frame._mmOuterShadow:SetShown(not minimized)
		end
	end
	ring.SyncShown = syncShown
	if frame then frame._mmWindowFrameRing = ring end
	Theme.RegisterWidget(ring, function(_, pal)
		local pe = pal.windowEdge or pal.perimeter
		ring:SetColor(pe[1], pe[2], pe[3], pe[4] or 0.14)
		-- Warcraft skins draw their own metallic frame chrome; minimized HUD draws its own rounded plate.
		syncShown()
	end, frame or deco)
	if frame and frame.HookScript then
		frame:HookScript("OnSizeChanged", syncShown)
		frame:HookScript("OnShow", syncShown)
	end
	syncShown()
	return ring
end

---------------------------------------------------------------------------------------------------
-- Micro-Animation Engine (Single Shared Ticker, Zero Idle CPU, Combat-Safe, Headless Lua 5.1 Safe)

local function isProtectedInCombat(frame)
	if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() then
		if not frame or not frame.IsProtected or frame:IsProtected() then
			return true
		end
	end
	return false
end

local function hookOrSetScript(frame, eventName, fn)
	if not frame or type(fn) ~= "function" then return end
	if frame.HookScript then
		frame:HookScript(eventName, fn)
	elseif frame.SetScript then
		local prev = frame.GetScript and frame:GetScript(eventName)
		if prev then
			frame:SetScript(eventName, function(...)
				prev(...)
				fn(...)
			end)
		else
			frame:SetScript(eventName, fn)
		end
	end
end

Theme.EASINGS = {
	linear = function(t) return t end,
	easeOut = function(t)
		local u = 1 - t
		return 1 - u * u * u * u
	end,
	easeOutCubic = function(t)
		local u = 1 - t
		return 1 - u * u * u
	end,
	easeOutQuint = function(t)
		local u = 1 - t
		return 1 - u * u * u * u * u
	end,
}

local animFrame = nil
local activeTweens = {}
local activeTweenCount = 0
local animTickerAttached = false
local animLastClock = 0
local animTickKeys = {}

local function resolveEasing(spec)
	if type(spec) == "function" then return spec end
	if type(spec) == "string" and Theme.EASINGS[spec] then return Theme.EASINGS[spec] end
	return Theme.EASINGS.easeOut
end

local function applyTweenValue(tw, eased)
	if tw.mode == "num" then
		tw.setter(tw.from + (tw.to - tw.from) * eased, eased)
	elseif tw.mode == "tbl" then
		local buf, f, t = tw.buf, tw.from, tw.to
		for i = 1, tw.len do
			buf[i] = f[i] + (t[i] - f[i]) * eased
		end
		tw.setter(buf, eased)
	elseif tw.mode == "fn" then
		local v = tw.getter(eased)
		tw.setter(v ~= nil and v or eased, eased)
	else
		tw.setter(eased, eased)
	end
end

local function detachAnimTicker()
	if animFrame and animFrame.SetScript then
		animFrame:SetScript("OnUpdate", nil)
		if animFrame.Hide then animFrame:Hide() end
	end
	animTickerAttached = false
end

local function stepAnimTweens(dt)
	if activeTweenCount <= 0 then
		activeTweenCount = 0
		detachAnimTicker()
		return
	end
	local delta = tonumber(dt) or 0
	if delta ~= delta or delta == math.huge or delta == -math.huge then delta = 0 end
	if delta <= 0 and type(_G.GetTime) == "function" then
		local now = tonumber(_G.GetTime()) or 0
		if animLastClock > 0 and now > animLastClock then
			delta = now - animLastClock
		end
		animLastClock = now
	elseif type(_G.GetTime) == "function" then
		animLastClock = tonumber(_G.GetTime()) or animLastClock
	end
	if delta < 0 then delta = 0 end

	local n = 0
	for k in pairs(activeTweens) do
		n = n + 1
		animTickKeys[n] = k
	end
	for i = 1, n do
		local k = animTickKeys[i]
		animTickKeys[i] = nil
		local tw = activeTweens[k]
		if tw then
			tw.elapsed = tw.elapsed + delta
			local rawP = (tw.duration > 0) and (tw.elapsed / tw.duration) or 1
			if rawP >= 1 then
				activeTweens[k] = nil
				activeTweenCount = activeTweenCount - 1
				pcall(applyTweenValue, tw, 1)
				if tw.done then pcall(tw.done, k) end
			else
				local eased = tw.ease(rawP)
				pcall(applyTweenValue, tw, eased)
			end
		end
	end
	if activeTweenCount <= 0 then
		activeTweenCount = 0
		detachAnimTicker()
	end
end

local function onAnimUpdate(_, elapsed)
	stepAnimTweens(elapsed)
end

local function ensureAnimTicker()
	if not animFrame and type(_G.CreateFrame) == "function" then
		animFrame = _G.CreateFrame("Frame", nil, _G.UIParent)
		if animFrame and animFrame.Hide then animFrame:Hide() end
	end
	if not animFrame or not animFrame.SetScript then return false end
	if not animTickerAttached then
		if type(_G.GetTime) == "function" then
			animLastClock = tonumber(_G.GetTime()) or 0
		end
		if animFrame.Show then animFrame:Show() end
		animFrame:SetScript("OnUpdate", onAnimUpdate)
		animTickerAttached = true
	end
	return true
end

local reducedMotionFallback = false

function Theme.AnimationsDisabled()
	if Theme._animationsDisabled ~= nil then
		return Theme._animationsDisabled == true
	end
	local db = _G.MerchantMasterDB
	if type(db) == "table" and db.reducedMotion ~= nil then
		return db.reducedMotion == true
	end
	return reducedMotionFallback == true
end

function Theme.SetAnimationsDisabled(disabled)
	local on = (disabled == true)
	reducedMotionFallback = on
	Theme._animationsDisabled = nil
	local db = _G.MerchantMasterDB
	if type(db) == "table" then
		db.reducedMotion = on
	end
	if on then
		if activeTweenCount > 0 then
			local keys = {}
			for k in pairs(activeTweens) do keys[#keys + 1] = k end
			for i = 1, #keys do
				Theme.StopAnimation(keys[i], true)
			end
		end
	end
	return on
end

function Theme.GetAnimationTicker()
	return animFrame
end

function Theme.GetActiveTweenCount()
	return activeTweenCount
end

function Theme.StepAnimations(dt)
	stepAnimTweens(dt)
end

function Theme.StopAnimation(keyOrObj, snapToEnd)
	if keyOrObj == nil then return false end
	local tw = activeTweens[keyOrObj]
	if not tw then return false end
	activeTweens[keyOrObj] = nil
	activeTweenCount = math.max(0, activeTweenCount - 1)
	if snapToEnd then
		pcall(applyTweenValue, tw, 1)
		if tw.done then pcall(tw.done, keyOrObj) end
	end
	if activeTweenCount <= 0 then
		activeTweenCount = 0
		detachAnimTicker()
	end
	return true
end

function Theme.Animate(keyOrObj, durationSec, getter, setter, easingOrDone, onDone)
	if keyOrObj == nil or type(setter) ~= "function" then return false end
	local dur = tonumber(durationSec) or 0
	local easeFn, doneFn, forceInstant
	if type(easingOrDone) == "table" then
		easeFn = resolveEasing(easingOrDone.easing)
		doneFn = easingOrDone.onDone or onDone
		forceInstant = (easingOrDone.instant == true)
	elseif type(easingOrDone) == "string" then
		easeFn = resolveEasing(easingOrDone)
		doneFn = (type(onDone) == "function") and onDone or nil
	elseif type(easingOrDone) == "function" then
		if type(onDone) == "function" then
			easeFn = easingOrDone
			doneFn = onDone
		else
			easeFn = Theme.EASINGS.easeOut
			doneFn = easingOrDone
		end
	else
		easeFn = Theme.EASINGS.easeOut
		doneFn = (type(onDone) == "function") and onDone or nil
	end

	local tw = {
		duration = dur,
		elapsed = 0,
		setter = setter,
		ease = easeFn,
		done = doneFn,
		mode = "direct",
	}

	if type(getter) == "function" then
		local ok, a, b = pcall(getter, 0)
		if not ok then return false end
		if b ~= nil and type(a) == "number" and type(b) == "number" then
			tw.mode, tw.from, tw.to = "num", a, b
		elseif b ~= nil and type(a) == "table" and type(b) == "table" then
			local len = math.max(#a, #b)
			local fCopy, tCopy, buf = {}, {}, {}
			for i = 1, len do
				fCopy[i] = tonumber(a[i]) or 0
				tCopy[i] = tonumber(b[i]) or 0
				buf[i] = fCopy[i]
			end
			tw.mode, tw.from, tw.to, tw.buf, tw.len = "tbl", fCopy, tCopy, buf, len
		else
			tw.mode, tw.getter = "fn", getter
		end
	elseif type(getter) == "table" then
		local a = (getter.from ~= nil) and getter.from or getter[1]
		local b = (getter.to ~= nil) and getter.to or getter[2]
		if type(a) == "number" and type(b) == "number" then
			tw.mode, tw.from, tw.to = "num", a, b
		elseif type(a) == "table" and type(b) == "table" then
			local len = math.max(#a, #b)
			local fCopy, tCopy, buf = {}, {}, {}
			for i = 1, len do
				fCopy[i] = tonumber(a[i]) or 0
				tCopy[i] = tonumber(b[i]) or 0
				buf[i] = fCopy[i]
			end
			tw.mode, tw.from, tw.to, tw.buf, tw.len = "tbl", fCopy, tCopy, buf, len
		end
	elseif type(getter) == "number" then
		tw.mode, tw.from, tw.to = "num", getter, 1
	end

	local canTick = (not forceInstant)
		and (not Theme.AnimationsDisabled())
		and dur > 0
		and type(_G.CreateFrame) == "function"
		and type(_G.GetTime) == "function"

	if not canTick or not ensureAnimTicker() then
		if activeTweens[keyOrObj] then
			activeTweens[keyOrObj] = nil
			activeTweenCount = math.max(0, activeTweenCount - 1)
			if activeTweenCount == 0 then detachAnimTicker() end
		end
		pcall(applyTweenValue, tw, 1)
		if doneFn then pcall(doneFn, keyOrObj) end
		return true
	end

	if not activeTweens[keyOrObj] then
		activeTweenCount = activeTweenCount + 1
	end
	activeTweens[keyOrObj] = tw
	return true
end

---------------------------------------------------------------------------------------------------
-- Tactile Button Press & Hover Feedback (1px Down Shift + 80-120ms Hover Ease, Combat Safe)

local function isButtonInteractive(btn)
	if not btn then return false end
	if btn._enabled == false then return false end
	if btn._mmPlate and btn._mmPlate.enabled == false then return false end
	if btn.IsEnabled and not btn:IsEnabled() then return false end
	return true
end

local function collectPressShiftTargets(btn, opts)
	if opts and type(opts.targets) == "table" then return opts.targets end
	if opts and type(opts.shiftRegions) == "table" then return opts.shiftRegions end
	local list = {}
	local seen = {}
	local function add(r)
		if type(r) == "table" and not seen[r] and r.GetNumPoints and r.GetPoint and r.ClearAllPoints and r.SetPoint then
			seen[r] = true
			list[#list + 1] = r
		end
	end
	if opts and opts.target then add(opts.target) end
	add(btn._mmLabel or btn.label or btn.fs or (btn.GetFontString and btn:GetFontString()))
	add(btn._mmIcon or btn.icon or btn.iconTex)
	add(btn._mmDropArrow)
	add(btn.glyph)
	return list
end

local function applyPressHoverVisual(btn, state, t)
	t = math.max(0, math.min(1, tonumber(t) or 0))
	state.hoverProgress = t
	local plate = btn._mmPlate
	if plate and plate.ApplyHover then
		plate:ApplyHover(t, state.pressed)
	elseif btn.plate and btn.plate.SetStroke and state.strokeBase then
		local s = state.strokeBase
		btn.plate:SetStroke(
			math.min(1, s[1] + 0.14 * t),
			math.min(1, s[2] + 0.14 * t),
			math.min(1, s[3] + 0.14 * t),
			math.min(1, (s[4] or 0.80) + (1 - (s[4] or 0.80)) * t)
		)
	end
	if state.onHover then
		state.onHover(btn, t, state.pressed)
	end
end

local function snapshotRegionPoints(r)
	if not (r and r.GetNumPoints and r.GetPoint) then return nil end
	local num = r:GetNumPoints() or 0
	if num <= 0 then return nil end
	local pts = {}
	for p = 1, num do
		local pt, rel, relPt, x, y = r:GetPoint(p)
		if pt then
			pts[#pts + 1] = { pt, rel, relPt, tonumber(x) or 0, tonumber(y) or 0 }
		end
	end
	return (#pts > 0) and pts or nil
end

local function sameAnchorTopology(r, pts)
	if not (r and r.GetNumPoints and r.GetPoint and pts) then return false end
	local num = r:GetNumPoints() or 0
	if num ~= #pts then return false end
	for p = 1, num do
		local pt, rel, relPt = r:GetPoint(p)
		local e = pts[p]
		if pt ~= e[1] or rel ~= e[2] or relPt ~= e[3] then
			return false
		end
	end
	return true
end

local function regionMatchesCanon(r, pts)
	if not (r and r.GetNumPoints and r.GetPoint and pts) then return true end
	local num = r:GetNumPoints() or 0
	if num ~= #pts then return false end
	for p = 1, num do
		local pt, rel, relPt, x, y = r:GetPoint(p)
		local e = pts[p]
		if pt ~= e[1] or rel ~= e[2] or relPt ~= e[3]
			or math.abs((tonumber(x) or 0) - e[4]) > 1e-4
			or math.abs((tonumber(y) or 0) - e[5]) > 1e-4 then
			return false
		end
	end
	return true
end

local function isRegionBlockedInCombat(r, inCombat)
	if inCombat and r and r.IsProtected then
		local ok, prot = pcall(r.IsProtected, r)
		if ok and prot then return true end
	end
	return false
end

local function captureCanonPoints(btn, state)
	local targets = collectPressShiftTargets(btn, state.opts)
	local canon = {}
	local canonSet = {}
	for i = 1, #targets do
		local r = targets[i]
		local pts = snapshotRegionPoints(r)
		if pts then
			canon[#canon + 1] = { region = r, pts = pts }
			canonSet[r] = true
			r._mmCanonPts = pts
		end
	end
	state._mmCanonPts = canon
	state._mmCanonSet = canonSet
	btn._mmCanonPts = canon
	return canon
end

local function setPressShiftState(btn, state, on, forceRestore)
	if on then
		if state.pressed then return end
		if isProtectedInCombat(btn) then return end
		local inCombat = (_G.InCombatLockdown and _G.InCombatLockdown()) and true or false
		if inCombat and state.opts and state.opts.combatSkipPress then return end
		local canon = state._mmCanonPts
		if not canon or #canon == 0 then
			canon = captureCanonPoints(btn, state)
		end
		local canonSet = state._mmCanonSet
		local shiftY = state.pressOffset
		for i = 1, #canon do
			local entry = canon[i]
			local r = entry.region
			local pts = entry.pts
			if not isRegionBlockedInCombat(r, inCombat) and r and r.ClearAllPoints and r.SetPoint then
				if not sameAnchorTopology(r, pts) then
					local fresh = snapshotRegionPoints(r)
					if fresh then
						pts = fresh
						entry.pts = fresh
						r._mmCanonPts = fresh
					end
				end
				if pts and #pts > 0 then
					r:ClearAllPoints()
					for p = 1, #pts do
						local e = pts[p]
						local dy = (canonSet and canonSet[e[2]]) and 0 or -shiftY
						r:SetPoint(e[1], e[2], e[3], e[4], e[5] + dy)
					end
				end
			end
		end
		state.pressed = true
		btn._mmPressed = true
		applyPressHoverVisual(btn, state, state.hoverProgress)
	else
		local wasPressed = state.pressed == true
		if not wasPressed and not forceRestore then return end
		state.pressed = false
		btn._mmPressed = false
		local canon = state._mmCanonPts
		if canon and #canon > 0 then
			local inCombat = (_G.InCombatLockdown and _G.InCombatLockdown()) and true or false
			for i = 1, #canon do
				local entry = canon[i]
				local r = entry.region
				local pts = entry.pts
				if not isRegionBlockedInCombat(r, inCombat) and r and r.ClearAllPoints and r.SetPoint and pts and #pts > 0 then
					if wasPressed or (sameAnchorTopology(r, pts) and not regionMatchesCanon(r, pts)) then
						r:ClearAllPoints()
						for p = 1, #pts do
							local e = pts[p]
							r:SetPoint(e[1], e[2], e[3], e[4], e[5])
						end
					end
				end
			end
		end
		if wasPressed then
			applyPressHoverVisual(btn, state, state.hoverProgress)
		end
	end
end

local function resetPressFeedbackFor(btn)
	local state = btn and btn._mmPressState
	if not state then return end
	if not state.skipPress then
		setPressShiftState(btn, state, false, true)
	end
	state.hovered = false
	Theme.StopAnimation(state)
	if state.hoverProgress ~= 0 then
		applyPressHoverVisual(btn, state, 0)
	end
	if state.hoverTex then
		if Theme.StopFade then Theme.StopFade(state.hoverTex) end
		if state.hoverTex.SetAlpha then state.hoverTex:SetAlpha(0) end
		if state.hoverTex.Hide then state.hoverTex:Hide() end
	end
end

local function releasePressShiftFor(btn)
	local state = btn and btn._mmPressState
	if state and not state.skipPress then setPressShiftState(btn, state, false, true) end
end

local function refreshPressBaseFor(btn)
	local state = btn and btn._mmPressState
	if not state then return end
	if state.pressed then
		setPressShiftState(btn, state, false, true)
	end
	if btn.SetPushedTextOffset then btn:SetPushedTextOffset(0, 0) end
	if isProtectedInCombat(btn) then return end
	captureCanonPoints(btn, state)
end

local function onPressFeedbackMouseDown(self)
	if not isButtonInteractive(self) then return end
	local state = self._mmPressState
	if state and not state.skipPress then setPressShiftState(self, state, true) end
end

local function onPressFeedbackMouseUp(self)
	local state = self._mmPressState
	if state and not state.skipPress then setPressShiftState(self, state, false, true) end
end

local function onPressFeedbackEnter(self)
	if not isButtonInteractive(self) then return end
	local state = self._mmPressState
	if not state then return end
	state.hovered = true
	if state.hoverTex and Theme.FadeAlpha then
		Theme.FadeAlpha(state.hoverTex, state.hoverMax or 0.08, state.hoverInDur or 0.09, false)
	end
	local fromT = state.hoverProgress
	Theme.Animate(state, state.hoverDur, { fromT, 1 }, function(v)
		applyPressHoverVisual(self, state, v)
	end, "easeOut")
end

local function onPressFeedbackLeave(self)
	local state = self._mmPressState
	if not state then return end
	state.hovered = false
	if not state.skipPress then
		setPressShiftState(self, state, false, true)
	end
	if state.hoverTex and Theme.FadeAlpha then
		Theme.FadeAlpha(state.hoverTex, 0, state.hoverOutDur or 0.095, true)
	end
	local fromT = state.hoverProgress
	Theme.Animate(state, state.hoverDur, { fromT, 0 }, function(v)
		applyPressHoverVisual(self, state, v)
	end, "easeOut")
end

local function createButtonHoverTex(btn, opts)
	local hoverTex = opts.hoverTex
	if not hoverTex and opts.addHover and btn.CreateTexture then
		local layer = (type(opts.hoverLayer) == "string" and opts.hoverLayer ~= "") and opts.hoverLayer or "ARTWORK"
		if layer == "HIGHLIGHT" and opts.hoverSubLevel == nil then
			hoverTex = btn:CreateTexture(nil, "HIGHLIGHT")
		else
			hoverTex = btn:CreateTexture(nil, layer, nil, opts.hoverSubLevel or 1)
		end
		if hoverTex.SetAllPoints then hoverTex:SetAllPoints(btn) end
		if hoverTex.SetColorTexture then
			local hc = type(opts.hoverColor) == "table" and opts.hoverColor or nil
			hoverTex:SetColorTexture(
				(hc and hc[1]) or 1,
				(hc and hc[2]) or 1,
				(hc and hc[3]) or 1,
				(hc and hc[4]) or 1
			)
		end
		if hoverTex.SetAlpha then hoverTex:SetAlpha(0) end
		if hoverTex.Hide then hoverTex:Hide() end
	end
	if hoverTex and not btn._mmHoverTint then
		btn._mmHoverTint = hoverTex
	end
	return hoverTex
end

local function isReadablePressVal(v)
	if v == nil then return false end
	if issecretvalue and issecretvalue(v) then return false end
	if type(v) == "table" and issecrettable and issecrettable(v) then return false end
	return true
end

function Theme.AttachButtonPressFeedback(btn, opts)
	if not isReadablePressVal(btn) or (type(btn) ~= "table" and type(btn) ~= "userdata") or not (btn.HookScript or btn.SetScript) then return btn end
	if btn.SetPushedTextOffset then btn:SetPushedTextOffset(0, 0) end
	opts = (isReadablePressVal(opts) and type(opts) == "table") and opts or nil
	if btn._mmPressFeedbackAttached then
		local existing = btn._mmPressState
		if existing and opts and (opts.hoverTex or opts.addHover) and not existing.hoverTex then
			existing.hoverTex = createButtonHoverTex(btn, opts)
			existing.hoverMax = math.max(0, math.min(1, tonumber(opts.hoverAlpha) or 0.08))
			existing.hoverInDur = tonumber(opts.hoverInDur) or 0.09
			existing.hoverOutDur = tonumber(opts.hoverOutDur) or 0.095
			if existing.hoverTex and not existing.hoverHooked then
				existing.hoverHooked = true
				hookOrSetScript(btn, "OnEnter", onPressFeedbackEnter)
				hookOrSetScript(btn, "OnLeave", onPressFeedbackLeave)
			end
		end
		return btn
	end
	btn._mmPressFeedbackAttached = true

	local pressOffset = math.max(1, math.floor((tonumber(opts and opts.pressOffset) or 1) + 0.5))
	local hoverDur = tonumber(opts and opts.hoverDuration) or 0.10
	if hoverDur < 0.08 then hoverDur = 0.08 elseif hoverDur > 0.12 then hoverDur = 0.12 end
	local hoverTex = opts and (opts.hoverTex or opts.addHover) and createButtonHoverTex(btn, opts) or nil
	local skipPress = (opts and opts.skipPress == true) or false
	local hoverHooked = (hoverTex ~= nil) or not (opts and opts.noHoverHook)

	local state = {
		pressed = false,
		hovered = false,
		hoverProgress = 0,
		_mmCanonPts = nil,
		_mmCanonSet = nil,
		pressOffset = pressOffset,
		hoverDur = hoverDur,
		opts = opts,
		skipPress = skipPress,
		hoverHooked = hoverHooked,
		hoverTex = hoverTex,
		hoverMax = opts and math.max(0, math.min(1, tonumber(opts.hoverAlpha) or 0.08)) or 0.08,
		hoverInDur = opts and (tonumber(opts.hoverInDur) or 0.09) or 0.09,
		hoverOutDur = opts and (tonumber(opts.hoverOutDur) or 0.095) or 0.095,
		strokeBase = opts and type(opts.strokeBase) == "table" and opts.strokeBase or nil,
		onHover = opts and type(opts.onHover) == "function" and opts.onHover or nil,
	}
	btn._mmPressState = state
	if not skipPress then
		captureCanonPoints(btn, state)
	end

	btn._mmResetPressFeedback = resetPressFeedbackFor
	btn._mmReleasePressShift = releasePressShiftFor
	btn._mmRefreshPressBase = refreshPressBaseFor

	if not skipPress then
		hookOrSetScript(btn, "OnMouseDown", onPressFeedbackMouseDown)
		hookOrSetScript(btn, "OnMouseUp", onPressFeedbackMouseUp)
	end
	if hoverHooked then
		hookOrSetScript(btn, "OnEnter", onPressFeedbackEnter)
		hookOrSetScript(btn, "OnLeave", onPressFeedbackLeave)
	elseif not skipPress then
		hookOrSetScript(btn, "OnLeave", releasePressShiftFor)
	end
	hookOrSetScript(btn, "OnHide", resetPressFeedbackFor)
	if btn.HasScript and btn:HasScript("OnDisable") then
		hookOrSetScript(btn, "OnDisable", resetPressFeedbackFor)
	end

	return btn
end

---------------------------------------------------------------------------------------------------
-- Apple HIG Buttons, Pill Switches, EditBoxes & Slim Scrollbars

local function resolveButtonVariant(opts)
	if opts.variant then return opts.variant end
	if opts.primary then return "primary" end
	if opts.danger then return "danger" end
	if opts.ghost then return "ghost" end
	return "secondary"
end

local function buttonPalette(variant, active, pal, withBorder)
	if variant == "primary" then
		return pal.accentBlue, withBorder and { 1, 1, 1, 0.30 } or { 0, 0, 0, 0 }, pal.textOnAccent
	elseif variant == "danger" then
		local ar = pal.accentRed
		if pal.mode == "light" then
			return { ar[1], ar[2], ar[3], 0.11 }, withBorder and { ar[1], ar[2], ar[3], 0.32 } or { 0, 0, 0, 0 }, ar
		end
		return { ar[1], ar[2], ar[3], 0.16 }, withBorder and { ar[1], ar[2], ar[3], 0.45 } or { 0, 0, 0, 0 }, pal.textGlass
	elseif variant == "ghost" then
		if active then
			return pal.pillThumb, withBorder and pal.border or { 0, 0, 0, 0 }, pal.text
		end
		return { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, pal.textSecondary
	elseif variant == "badge" then
		return pal.glassFill or pal.pillTrack, { 0, 0, 0, 0 }, pal.textSecondary
	else -- secondary
		if active then
			return pal.pillThumb, withBorder and pal.borderStrong or { 0, 0, 0, 0 }, pal.text
		end
		return pal.pillTrack, withBorder and pal.border or { 0, 0, 0, 0 }, pal.text
	end
end

local function customButtonPalette(variant, active, pal, withBorder)
	local fb = pal.frameBorder or pal.borderStrong or { 0.83, 0.64, 0.24, 1 }
	local fi = pal.frameInnerBorder or pal.border or { 0.31, 0.22, 0.05, 1 }
	if variant == "primary" then
		local ac = pal.accentBlue
		return { ac[1], ac[2], ac[3], 0.96 }, { fb[1], fb[2], fb[3], 0.95 }, pal.textOnAccent, true
	elseif variant == "danger" then
		local bg = pal.dangerBg or { 0.545, 0.090, 0.161, 0.94 }
		local bd = pal.dangerBorder or { 0.878, 0.310, 0.373, 0.95 }
		local ink = pal.dangerInk or pal.text
		return { bg[1], bg[2], bg[3], bg[4] or 0.94 }, { bd[1], bd[2], bd[3], bd[4] or 0.95 }, ink, true
	elseif variant == "ghost" then
		if active then
			local pt = pal.pillThumb
			return { pt[1], pt[2], pt[3], math.max(0.92, pt[4] or 0.94) }, { fb[1], fb[2], fb[3], 0.88 }, pal.text, true
		end
		if withBorder then
			return { 0, 0, 0, 0 }, { fi[1], fi[2], fi[3], 0.85 }, pal.textSecondary, true
		end
		return { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, pal.textSecondary, false
	elseif variant == "badge" then
		return pal.glassFill or pal.pillTrack, { 0, 0, 0, 0 }, pal.textSecondary, false
	else -- secondary (matches MM Sell framed opaque button grammar)
		if active then
			local pt = pal.pillThumb
			return { pt[1], pt[2], pt[3], math.max(0.94, pt[4] or 0.95) }, { fb[1], fb[2], fb[3], 0.92 }, pal.text, true
		end
		local base = pal.cardHover or pal.cardAltBg or pal.cardBg
		local fill = {
			math.max(0.04, (base[1] or 0.1) * 0.78),
			math.max(0.04, (base[2] or 0.1) * 0.78),
			math.max(0.04, (base[3] or 0.1) * 0.78),
			0.94,
		}
		local strokeCol = withBorder and { fb[1], fb[2], fb[3], 0.85 } or { fb[1], fb[2], fb[3], 0.78 }
		return fill, strokeCol, pal.text, true
	end
end

local function makeButtonHighlight(b, isPill, cornerSz)
	if isPill then
		return Theme.RoundRect(b, b, "HIGHLIGHT", 0, cornerSz, 0, 1, 1, 1, 0.08, Theme.ASSETS.pill_fill)
	end
	-- Single inset texture for glass_r8 hover (matches MM Sell; saves 8 textures per button vs 9-slice)
	local tex = b:CreateTexture(nil, "HIGHLIGHT")
	tex:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
	tex:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
	if tex.SetColorTexture then tex:SetColorTexture(1, 1, 1, 0.08) end
	local hObj = { tex = tex }
	function hObj:SetColor(r, g, bCol, a)
		local rr, gg, bb, aa = unpackColor(r, g, bCol, a)
		if self.tex.SetColorTexture then self.tex:SetColorTexture(rr, gg, bb, aa)
		elseif self.tex.SetVertexColor then self.tex:SetVertexColor(rr, gg, bb, aa) end
	end
	function hObj:SetShown(v)
		if self.tex.SetShown then self.tex:SetShown(v) elseif v then self.tex:Show() else self.tex:Hide() end
	end
	return hObj
end

local function makePlateSurf(b, isPill, cornerSz, createFill, createStroke)
	local fillTex = isPill and Theme.ASSETS.pill_fill or Theme.ASSETS.glass_r8_fill
	local strokeTex = isPill and Theme.ASSETS.pill_stroke or Theme.ASSETS.glass_r8_stroke
	local s = {
		hover = makeButtonHighlight(b, isPill, cornerSz),
		isPill = isPill,
		cornerSize = cornerSz,
	}
	if createFill then
		s.normal = Theme.RoundRect(b, b, "BACKGROUND", 0, cornerSz, 0, 1, 1, 1, 1, fillTex)
	end
	if createStroke then
		s.stroke = Theme.RoundRect(b, b, "BORDER", 0, cornerSz, 0, 1, 1, 1, 1, strokeTex)
	end
	return s
end

local function setPlateSurfShown(s, shown, showFill, showStroke, showHover)
	if not s then return end
	if s.normal then s.normal:SetShown(shown and showFill) end
	if s.stroke then s.stroke:SetShown(shown and showStroke) end
	if s.hover then s.hover:SetShown(shown and showHover) end
end

local PlateMethods = {}
function PlateMethods:_applyVisualState()
	local s = self._activeSurf
	if not s then return end
	local fc = self._baseFill
	local sc = self._baseStroke
	local t = self.enabled and (self._hoverT or 0) or 0
	local pressed = self.enabled and (self._pressed == true)
	local isLight = (Theme.GetMode() == "light")
	local alphaMul = self.enabled and 1 or 0.45

	if s.normal then
		local fr, fg, fb, fa = fc[1] or 0, fc[2] or 0, fc[3] or 0, (fc[4] ~= nil and fc[4] or 1) * alphaMul
		if fa > 0 then
			if pressed then
				local dim = isLight and 0.92 or 0.86
				fr, fg, fb = fr * dim, fg * dim, fb * dim
			elseif t > 0 then
				if isLight then
					local lift = 1 - 0.06 * t
					fr, fg, fb = fr * lift, fg * lift, fb * lift
				else
					local lift = 0.06 * t
					fr, fg, fb = math.min(1, fr + lift), math.min(1, fg + lift), math.min(1, fb + lift)
				end
			end
		end
		s.normal:SetColor(fr, fg, fb, fa)
	end

	if s.stroke and self.hasStroke then
		local sr, sg, sb, sa = sc[1] or 0, sc[2] or 0, sc[3] or 0, (sc[4] ~= nil and sc[4] or 1) * alphaMul
		if t > 0 and sa > 0 then
			sr = math.min(1, sr + 0.14 * t)
			sg = math.min(1, sg + 0.14 * t)
			sb = math.min(1, sb + 0.14 * t)
			sa = math.min(1, sa + (1 - sa) * t)
		end
		s.stroke:SetColor(sr, sg, sb, sa)
	end
end

function PlateMethods:_paint()
	local pal = Theme.GetActivePalette()
	local isLight = (pal.mode == "light")
	local isCustom = (not self._isBadge) and Theme.IsCustomSkin()
	local effVariant = self._readableDisabled and not self.enabled and "secondary" or self.variant
	local fc, sc, _, wantStroke

	if self._subTabManaged then
		fc = { 0, 0, 0, 0 }
		sc = { 0, 0, 0, 0 }
		wantStroke = false
	elseif isCustom then
		fc, sc, _, wantStroke = customButtonPalette(effVariant, self.active, pal, self._withBorder)
	else
		wantStroke = self._withBorder or (self._primaryRim and effVariant == "primary")
		fc, sc = buttonPalette(effVariant, self.active, pal, wantStroke)
	end

	local needFill = (fc[4] == nil or fc[4] > 0) and not self._subTabManaged
	local s
	if self._dualShape then
		if isCustom then
			if not self._skinSurf then
				self._skinSurf = makePlateSurf(self._btn, false, self._customC, needFill, wantStroke)
			else
				if needFill and not self._skinSurf.normal then
					self._skinSurf.normal = Theme.RoundRect(self._btn, self._btn, "BACKGROUND", 0, self._customC, 0, 1, 1, 1, 1, Theme.ASSETS.glass_r8_fill)
				end
				if wantStroke and not self._skinSurf.stroke then
					self._skinSurf.stroke = Theme.RoundRect(self._btn, self._btn, "BORDER", 0, self._customC, 0, 1, 1, 1, 1, Theme.ASSETS.glass_r8_stroke)
				end
			end
			s = self._skinSurf
			setPlateSurfShown(self._stdSurf, false, false, false, false)
			setPlateSurfShown(self._skinSurf, true, needFill, wantStroke, self.enabled)
			self.shape = "glass_r8"
			self.cornerSize = self._customC
		else
			if not self._stdSurf then
				self._stdSurf = makePlateSurf(self._btn, true, self._stdC, needFill, wantStroke)
			else
				if needFill and not self._stdSurf.normal then
					self._stdSurf.normal = Theme.RoundRect(self._btn, self._btn, "BACKGROUND", 0, self._stdC, 0, 1, 1, 1, 1, Theme.ASSETS.pill_fill)
				end
				if wantStroke and not self._stdSurf.stroke then
					self._stdSurf.stroke = Theme.RoundRect(self._btn, self._btn, "BORDER", 0, self._stdC, 0, 1, 1, 1, 1, Theme.ASSETS.pill_stroke)
				end
			end
			s = self._stdSurf
			setPlateSurfShown(self._skinSurf, false, false, false, false)
			setPlateSurfShown(self._stdSurf, true, needFill, wantStroke and (self._stdSurf.stroke ~= nil), self.enabled)
			self.shape = "pill"
			self.cornerSize = self._stdC
		end
	else
		local targetC = isCustom and self._customC or self._stdC
		local isPill = self._isBadge and self._wantPillStandard
		if not self._stdSurf then
			self._stdSurf = makePlateSurf(self._btn, isPill, targetC, needFill, wantStroke)
		else
			if needFill and not self._stdSurf.normal then
				local fillTex = isPill and Theme.ASSETS.pill_fill or Theme.ASSETS.glass_r8_fill
				self._stdSurf.normal = Theme.RoundRect(self._btn, self._btn, "BACKGROUND", 0, targetC, 0, 1, 1, 1, 1, fillTex)
			end
			if wantStroke and not self._stdSurf.stroke then
				local strokeTex = isPill and Theme.ASSETS.pill_stroke or Theme.ASSETS.glass_r8_stroke
				self._stdSurf.stroke = Theme.RoundRect(self._btn, self._btn, "BORDER", 0, targetC, 0, 1, 1, 1, 1, strokeTex)
			end
		end
		s = self._stdSurf
		if s.normal and s.normal.SetCornerSize then s.normal:SetCornerSize(targetC) end
		if s.stroke and s.stroke.SetCornerSize then s.stroke:SetCornerSize(targetC) end
		setPlateSurfShown(s, true, needFill, wantStroke and (s.stroke ~= nil), self.enabled)
		self.shape = isPill and "pill" or "glass_r8"
		self.cornerSize = targetC
	end

	self.isCustom = isCustom
	self.hasStroke = wantStroke and (s.stroke ~= nil)
	self._activeSurf = s
	self.normal = s.normal
	self.stroke = self.hasStroke and s.stroke or nil
	self.hover = s.hover
	self._paintedVariant = self.variant
	self._paintedActive = self.active
	self._paintedEnabled = self.enabled
	self._paintedSkin = currentSkin
	self._paintedMode = currentMode
	self._baseFill[1], self._baseFill[2], self._baseFill[3], self._baseFill[4] = fc[1] or 0, fc[2] or 0, fc[3] or 0, (fc[4] ~= nil) and fc[4] or 1
	self._baseStroke[1], self._baseStroke[2], self._baseStroke[3], self._baseStroke[4] = sc[1] or 0, sc[2] or 0, sc[3] or 0, (sc[4] ~= nil) and sc[4] or 1
	self.fillColor = self._baseFill
	self.strokeColor = self._baseStroke

	if s.hover then
		if isLight then
			s.hover:SetColor(0, 0, 0, 0.05)
		else
			s.hover:SetColor(1, 1, 1, 0.08)
		end
		s.hover:SetShown(self.enabled)
	end
	self:_applyVisualState()
end

function PlateMethods:ApplyHover(t, pressed)
	self._hoverT = math.max(0, math.min(1, tonumber(t) or 0))
	self._pressed = pressed and true or false
	self:_applyVisualState()
end
function PlateMethods:SetActive(on)
	self.active = on and true or false
	self:_paint()
end
function PlateMethods:SetEnabledLook(en)
	self.enabled = en and true or false
	if not self.enabled then
		self._hoverT = 0
		self._pressed = false
	end
	self:_paint()
end
function PlateMethods:UpdateTheme()
	self:_paint()
end

local PlateMT = { __index = PlateMethods }

local function attachApplePlate(b, h, opts)
	local variant = resolveButtonVariant(opts)
	local withBorder = opts.border == true
	local primaryRim = variant == "primary" and not opts.noSpecular
	local isBadge = (variant == "badge")
	local subTabManaged = (opts.subTabManaged == true)
	local wantPillStandard = (opts.pill == true) or (variant == "primary" and opts.pill ~= false)
	local btnH = h or 22
	local stdC = wantPillStandard and math.max(6, math.floor((h or 28) * 0.5)) or math.min(16, math.max(6, math.floor(btnH * 0.45)))
	local customC = math.max(2, math.min(6, math.floor(btnH * 0.35)))

	local p = setmetatable({
		_btn = b,
		_withBorder = withBorder,
		_primaryRim = primaryRim,
		_isBadge = isBadge,
		_subTabManaged = subTabManaged,
		_wantPillStandard = wantPillStandard,
		_dualShape = wantPillStandard and not isBadge,
		_readableDisabled = opts.readableDisabled == true,
		_stdC = stdC,
		_customC = customC,
		active = false,
		enabled = true,
		variant = variant,
		isCustom = false,
		shape = "glass_r8",
		cornerSize = customC,
		hasStroke = false,
		_hoverT = 0,
		_pressed = false,
		_baseFill = { 0, 0, 0, 0 },
		_baseStroke = { 0, 0, 0, 0 },
		_activeSurf = nil,
	}, PlateMT)
	p:_paint()
	return p
end

function Theme.SkinButton(b, opts)
	if not b or b._mmSkinned then return b end
	b._mmSkinned = true
	opts = opts or {}
	for _, k in ipairs({ "Left", "Middle", "Right" }) do
		if type(b[k]) == "table" and b[k].SetAlpha then b[k]:SetAlpha(0) end
	end
	for _, fn in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
		local t = b[fn] and b[fn](b)
		if t and t.SetAlpha then t:SetAlpha(0) end
	end
	if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end

	local h = (b.GetHeight and b:GetHeight()) or 22
	local plate = attachApplePlate(b, h, opts)
	b._mmPlate = plate

	local fs = (b.GetFontString and b:GetFontString()) or b.fs
	if not fs then
		fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("CENTER", 0, 0)
		if b.SetFontString then b:SetFontString(fs) end
	end
	if fs.SetWordWrap then fs:SetWordWrap(false) end
	if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
	b._mmLabel = fs
	local weight = opts.weight or (plate.variant == "primary" and "semibold" or "regular")
	Theme.ApplyFont(fs, opts.fontSize or 12, weight)

	local function syncLabelColor()
		local pal = Theme.GetActivePalette()
		local tc
		if plate.variant ~= "badge" and Theme.IsCustomSkin() then
			local _, _, ctc = customButtonPalette(plate.variant, plate.active, pal, opts.border == true)
			tc = ctc
		else
			local _, _, stc = buttonPalette(plate.variant, plate.active, pal, opts.border == true)
			tc = stc
		end
		if not plate.enabled then
			local muted = pal.textMuted
			if fs.SetTextColor then fs:SetTextColor(muted[1], muted[2], muted[3], opts.readableDisabled and 1 or 0.7) end
		else
			if fs.SetTextColor then fs:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1) end
		end
		if b._mmIcon and b._mmIcon.SetVertexColor then
			b._mmIcon:SetVertexColor(tc[1], tc[2], tc[3], plate.enabled and (tc[4] or 1) or 0.5)
		end
		if b._mmDropArrow and b._mmDropArrow.SetVertexColor then
			local sc = pal.textSecondary
			b._mmDropArrow:SetVertexColor(sc[1], sc[2], sc[3], sc[4] or 0.8)
		end
	end

	local iconSize = opts.iconSize or math.max(12, h - 8)
	local function layoutIconAndText()
		if not b._mmIcon then return end
		local ic = b._mmIcon
		ic:ClearAllPoints()
		local txt = fs and fs.GetText and fs:GetText() or ""
		if txt ~= "" and not opts.dropdown then
			local strW = (fs.GetStringWidth and fs:GetStringWidth()) or (#txt * 6)
			local totalW = iconSize + 6 + strW
			ic:SetPoint("LEFT", b, "CENTER", -totalW * 0.5, 0)
			if fs.ClearAllPoints then
				fs:ClearAllPoints()
				fs:SetPoint("LEFT", ic, "RIGHT", 6, 0)
			end
		else
			ic:SetPoint("CENTER", 0, 0)
		end
	end

	if opts.icon then
		local ic = b:CreateTexture(nil, "ARTWORK")
		ic:SetSize(iconSize, iconSize)
		setTex(ic, resolveIconPath(opts.icon))
		b._mmIcon = ic
		layoutIconAndText()
	end

	if opts.dropdown then
		local arrow = b:CreateTexture(nil, "OVERLAY")
		arrow:SetSize(10, 10)
		arrow:SetPoint("RIGHT", b, "RIGHT", -8, 0)
		setTex(arrow, Theme.ASSETS.icon_chevron_down)
		b._mmDropArrow = arrow
		if fs.ClearAllPoints then
			fs:ClearAllPoints()
			fs:SetPoint("LEFT", b, "LEFT", 9, 0)
			fs:SetPoint("RIGHT", arrow, "LEFT", -4, 0)
			fs:SetJustifyH("LEFT")
		end
	end

	syncLabelColor()

	if b.SetText then
		local origSetText = b.SetText
		function b:SetText(t)
			if self._mmReleasePressShift then self._mmReleasePressShift(self) end
			origSetText(self, t)
			if fs and fs.SetText then fs:SetText(t) end
			if b._mmIcon then
				layoutIconAndText()
				if self._mmRefreshPressBase then self._mmRefreshPressBase(self) end
			end
		end
	end

	function b:SetActive(on)
		local wantActive = on and true or false
		if plate.active == wantActive and plate._paintedActive == wantActive and plate._paintedSkin == currentSkin and plate._paintedMode == currentMode then
			return
		end
		plate:SetActive(wantActive)
		syncLabelColor()
	end
	function b:SetVariant(v)
		local nextVar = v or "secondary"
		if self._mmReleasePressShift then self._mmReleasePressShift(self) end
		if plate.variant == nextVar and plate._paintedVariant == nextVar and plate._paintedSkin == currentSkin and plate._paintedMode == currentMode and plate._paintedEnabled == plate.enabled and plate._paintedActive == plate.active then
			return
		end
		plate.variant = nextVar
		Theme.ApplyFont(fs, opts.fontSize or 12, opts.weight or (plate.variant == "primary" and "semibold" or "regular"))
		if b._mmIcon then
			layoutIconAndText()
			if self._mmRefreshPressBase then self._mmRefreshPressBase(self) end
		end
		plate:UpdateTheme()
		syncLabelColor()
	end

	local origSetEnabled = b.SetEnabled
	if origSetEnabled then
		function b:SetEnabled(en)
			local wantEn = en and true or false
			if not wantEn and self._mmResetPressFeedback then
				self._mmResetPressFeedback(self)
			end
			origSetEnabled(self, wantEn)
			if plate.enabled == wantEn and plate._paintedEnabled == wantEn and plate._paintedSkin == currentSkin and plate._paintedMode == currentMode then
				return
			end
			plate:SetEnabledLook(wantEn)
			syncLabelColor()
		end
	end

	local origDisable = b.Disable
	if origDisable then
		function b:Disable()
			if self._mmResetPressFeedback then self._mmResetPressFeedback(self) end
			origDisable(self)
			if plate.enabled ~= false or plate._paintedEnabled ~= false then
				plate:SetEnabledLook(false)
				syncLabelColor()
			end
		end
	end

	local origEnable = b.Enable
	if origEnable then
		function b:Enable()
			origEnable(self)
			if plate.enabled ~= true or plate._paintedEnabled ~= true then
				plate:SetEnabledLook(true)
				syncLabelColor()
			end
		end
	end

	if not opts.noPressFeedback and plate.variant ~= "badge" then
		Theme.AttachButtonPressFeedback(b, {
			hoverDuration = opts.hoverDuration,
			pressOffset = opts.pressOffset,
		})
	end

	Theme.RegisterWidget(b, function()
		plate:UpdateTheme()
		syncLabelColor()
	end)

	return b
end

function Theme.CreatePlateButton(parent, text, w, h, opts)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w or 100, h or 24)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("CENTER", 0, 0)
	fs:SetWordWrap(false)
	fs:SetText(text or "")
	if b.SetFontString then b:SetFontString(fs) end
	if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end
	b.fs = fs
	return Theme.SkinButton(b, opts)
end

-- Apple HIG 34x18 Pill Switch for CheckButtons
local SW_W, SW_H = 34, 18

function Theme.SkinCheckButton(cb, opts)
	if not cb or cb._mmPillSwitch then return cb end
	cb._mmPillSwitch = true
	opts = opts or {}
	for _, fn in ipairs({
		"GetNormalTexture", "GetPushedTexture", "GetHighlightTexture",
		"GetCheckedTexture", "GetDisabledCheckedTexture", "GetDisabledTexture",
	}) do
		local t = cb[fn] and cb[fn](cb)
		if t then
			if t.SetTexture then t:SetTexture(nil) end
			if t.SetAlpha then t:SetAlpha(0) end
		end
	end

	local origSetSize = cb.SetSize
	function cb:SetSize(_, h)
		origSetSize(self, SW_W + 6, math.max(h or SW_H, SW_H))
	end
	cb:SetSize(SW_W, cb.GetHeight and cb:GetHeight() or SW_H)

	local pill = CreateFrame("Frame", nil, cb)
	pill:SetSize(SW_W, SW_H)
	pill:SetPoint("CENTER", 0, 0)
	local track = Theme.RoundRect(cb, pill, "ARTWORK", 0, SW_H / 2, 0, 1, 1, 1, 1, PILL_TEX)
	local trackBorder = Theme.RoundRect(cb, pill, "ARTWORK", 1, SW_H / 2, 0, 1, 1, 1, 0.35, Theme.ASSETS.pill_stroke)
	local hov = Theme.RoundRect(cb, pill, "HIGHLIGHT", 0, SW_H / 2, 0, 1, 1, 1, 0.08, PILL_TEX)
	local knob = cb:CreateTexture(nil, "OVERLAY")
	knob:SetSize(14, 14)
	setTex(knob, Theme.ASSETS.circle_fill)
	cb._mmPill = pill
	cb._mmTrack = track
	cb._mmTrackBorder = trackBorder
	cb._mmKnob = knob

	local KNOB_OFF_X = 2
	local KNOB_ON_X = SW_W - 14 - 2
	local animKey = {}
	local curKnobX = nil
	local curTrackCol = nil
	local curBorderCol = nil
	local lastChecked = nil

	local function hideDuplicateLabels(primaryFs)
		for _, cand in ipairs({ cb.Text, cb.text }) do
			if type(cand) == "table" and cand ~= primaryFs then
				if cand.SetText then cand:SetText("") end
				if cand.Hide then cand:Hide() end
				if cand.SetAlpha then cand:SetAlpha(0) end
			end
		end
		if cb.GetRegions then
			for _, r in ipairs({ cb:GetRegions() }) do
				if r ~= primaryFs and r.GetObjectType and r:GetObjectType() == "FontString" then
					if r.SetText then r:SetText("") end
					if r.Hide then r:Hide() end
					if r.SetAlpha then r:SetAlpha(0) end
				end
			end
		end
	end

	local function resolveSwitchColors(pal, on, readableDisabled)
		local isCustom = Theme.IsCustomSkin()
		local isLight = (pal.mode == "light")
		local alphaMul = readableDisabled and 0.45 or 1
		local tr = on and pal.accentGreen or pal.pillTrack
		local trCol = { tr[1], tr[2], tr[3], (tr[4] or 1) * alphaMul }
		local bdCol
		if isCustom then
			local fb = pal.frameBorder or pal.borderStrong or { 0.83, 0.64, 0.24, 1 }
			bdCol = { fb[1], fb[2], fb[3], (on and 0.88 or 0.72) * alphaMul }
		elseif on then
			local ag = pal.accentGreen
			bdCol = { ag[1], ag[2], ag[3], (isLight and 0.42 or 0.55) * alphaMul }
		else
			local bs = pal.borderStrong or pal.border
			bdCol = { bs[1], bs[2], bs[3], math.max(isLight and 0.24 or 0.30, bs[4] or 0.28) * alphaMul }
		end
		return trCol, bdCol
	end

	local function applySwitchFrame(xPos, trCol, bdCol)
		curKnobX = xPos
		curTrackCol = { trCol[1], trCol[2], trCol[3], trCol[4] }
		curBorderCol = { bdCol[1], bdCol[2], bdCol[3], bdCol[4] }
		track:SetColor(trCol[1], trCol[2], trCol[3], trCol[4])
		trackBorder:SetColor(bdCol[1], bdCol[2], bdCol[3], bdCol[4])
		if not isProtectedInCombat(cb) then
			knob:ClearAllPoints()
			knob:SetPoint("LEFT", pill, "LEFT", xPos, 0)
		end
	end

	local function paint(animate)
		local pal = Theme.GetActivePalette()
		local on = cb.GetChecked and cb:GetChecked() and true or false
		local en = (not cb.IsEnabled) or (cb:IsEnabled() and true or false)
		local readableDisabled = opts.readableDisabled and not en
		local targetTr, targetBd = resolveSwitchColors(pal, on, readableDisabled)
		local targetX = on and KNOB_ON_X or KNOB_OFF_X
		local stateChanged = (lastChecked ~= nil and lastChecked ~= on)
		lastChecked = on

		if knob.SetVertexColor then knob:SetVertexColor(1, 1, 1, readableDisabled and 0.45 or 1) end
		if cb.SetAlpha then cb:SetAlpha((en or readableDisabled) and 1 or 0.45) end
		hov:SetShown(en)
		local lbl = cb.label or cb.Text or cb.text
		hideDuplicateLabels(lbl)
		if lbl and lbl.SetTextColor and not (opts.preserveLabelColor or cb._mmCustomLabelColor) then
			local tc = readableDisabled and pal.textMuted or (on and pal.text or pal.textSecondary)
			lbl:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
		end

		local canAnimate = (animate == true)
			and stateChanged
			and curKnobX ~= nil
			and curTrackCol ~= nil
			and curBorderCol ~= nil
			and (not cb.IsVisible or cb:IsVisible())
			and not isProtectedInCombat(cb)

		if canAnimate then
			local fromX = curKnobX
			local fromTr = { curTrackCol[1], curTrackCol[2], curTrackCol[3], curTrackCol[4] }
			local fromBd = { curBorderCol[1], curBorderCol[2], curBorderCol[3], curBorderCol[4] }
			local trBuf, bdBuf = {}, {}
			Theme.Animate(animKey, 0.12, nil, function(t)
				local x = fromX + (targetX - fromX) * t
				for i = 1, 4 do
					trBuf[i] = fromTr[i] + (targetTr[i] - fromTr[i]) * t
					bdBuf[i] = fromBd[i] + (targetBd[i] - fromBd[i]) * t
				end
				applySwitchFrame(x, trBuf, bdBuf)
			end, "easeOut")
		else
			Theme.StopAnimation(animKey)
			applySwitchFrame(targetX, targetTr, targetBd)
		end
	end

	local origSetChecked = cb.SetChecked
	if origSetChecked then
		function cb:SetChecked(v) origSetChecked(self, v); paint(true) end
	end
	local origSetEnabled = cb.SetEnabled
	if origSetEnabled then
		function cb:SetEnabled(v) origSetEnabled(self, v); paint(false) end
	end
	local origDisable = cb.Disable
	if origDisable then
		function cb:Disable() origDisable(self); paint(false) end
	end
	local origEnable = cb.Enable
	if origEnable then
		function cb:Enable() origEnable(self); paint(false) end
	end
	hookOrSetScript(cb, "PostClick", function() paint(true) end)
	hookOrSetScript(cb, "OnShow", function() paint(false) end)
	hookOrSetScript(cb, "OnHide", function() Theme.StopAnimation(animKey) end)

	local fs = cb.label or cb.Text or cb.text
	hideDuplicateLabels(fs)
	if type(fs) == "table" and fs.ClearAllPoints then
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", cb, "RIGHT", 6, 0)
		if fs.SetWordWrap then fs:SetWordWrap(false) end
		if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
		Theme.ApplyFont(fs, 12, "regular")
	end
	paint(false)
	Theme.RegisterWidget(cb, function() paint(false) end)
	return cb
end

function Theme.StyleEditBox(box, opts)
	if not box or box._mmStyled then return box end
	box._mmStyled = true
	opts = opts or {}
	for _, k in ipairs({ "Left", "Middle", "Right" }) do
		if type(box[k]) == "table" and box[k].SetAlpha then box[k]:SetAlpha(0) end
	end
	for _, r in ipairs(box.GetRegions and { box:GetRegions() } or {}) do
		if r.GetObjectType and r:GetObjectType() == "Texture" and r.SetAlpha then r:SetAlpha(0) end
	end
	local leftPad = opts.leftInset or 10
	local rightPad = opts.rightInset or (opts.withClear and 24 or 10)
	if box.SetTextInsets then box:SetTextInsets(leftPad, rightPad, 0, 0) end
	Theme.ApplyFont(box, opts.fontSize or 12, "regular")

	local kind = (opts.pill == false) and "glass_r8" or "pill"
	local focused = false
	local withBorder = (opts.border == true)
	local card = Theme.NineApple(box, kind, "inputBg", withBorder and "border" or false, { noSpecular = true, noRegister = true })
	box._mmCard = card

	local function syncBoxColors()
		local pal = Theme.GetActivePalette()
		card:SetFill(pal.inputBg[1], pal.inputBg[2], pal.inputBg[3], pal.inputBg[4] or 1)
		if card.stroke then
			local sc = focused and pal.accentBlue or pal.border
			card:SetStroke(sc[1], sc[2], sc[3], sc[4] or 1)
		end
		if box.SetTextColor then
			local tc = pal.text
			box:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
		end
	end
	syncBoxColors()

	if box.HookScript and card.stroke then
		box:HookScript("OnEditFocusGained", function()
			focused = true
			local ac = Theme.GetActivePalette().accentBlue
			card:SetStroke(ac[1], ac[2], ac[3], ac[4] or 1)
		end)
		box:HookScript("OnEditFocusLost", function()
			focused = false
			local bc = Theme.GetActivePalette().border
			card:SetStroke(bc[1], bc[2], bc[3], bc[4] or 1)
		end)
	end

	if opts.withClear then
		local clr = Theme.CreatePlateButton(box, "", 20, 20, { icon = Theme.ASSETS.icon_close, iconSize = 10, variant = "ghost", pill = true })
		clr:SetPoint("RIGHT", box, "RIGHT", -3, 0)
		if box.GetFrameLevel and clr.SetFrameLevel then
			clr:SetFrameLevel((box:GetFrameLevel() or 0) + 2)
		end
		local function syncClearBtn()
			local txt = (box.GetText and box:GetText()) or ""
			if clr.SetShown then
				clr:SetShown(txt ~= "")
			elseif txt ~= "" then
				clr:Show()
			else
				clr:Hide()
			end
		end
		syncClearBtn()
		if box.HookScript then
			box:HookScript("OnTextChanged", syncClearBtn)
		end
		clr:SetScript("OnClick", function()
			box:SetText("")
			syncClearBtn()
			if box.ClearFocus then box:ClearFocus() end
		end)
		box._mmClearBtn = clr
	end

	Theme.RegisterWidget(box, syncBoxColors)
	return box
end

-- 4px Slim ScrollBar (supports MinimalScrollBar, UIPanelScrollFrameTemplate, and bare Sliders)
function Theme.SlimScrollBar(bar)
	if type(bar) ~= "table" or bar._mmSlim then return bar end
	bar._mmSlim = true
	for _, k in ipairs({ "ScrollUpButton", "ScrollDownButton", "Back", "Forward" }) do
		local btn = bar[k]
		if type(btn) == "table" then
			if btn.SetAlpha then btn:SetAlpha(0) end
			if btn.EnableMouse then btn:EnableMouse(false) end
		end
	end

	local trkTex, thTex
	local function paintScroll(_, pal)
		pal = pal or Theme.GetActivePalette()
		local isLight = (pal.mode == "light")
		if trkTex and trkTex.SetColorTexture then
			if isLight then trkTex:SetColorTexture(0, 0, 0, 0.06) else trkTex:SetColorTexture(1, 1, 1, 0.06) end
		end
		if thTex then
			local r, g, b = isLight and 0 or 1, isLight and 0 or 1, isLight and 0 or 1
			if thTex.SetColorTexture then
				thTex:SetColorTexture(r, g, b, 0.45)
			elseif thTex.SetVertexColor then
				thTex:SetVertexColor(r, g, b, 0.45)
			end
		end
	end

	if bar.Track and type(bar.Track) == "table" then
		for _, r in ipairs(bar.Track.GetRegions and { bar.Track:GetRegions() } or {}) do
			if r.SetAlpha then r:SetAlpha(0) end
		end
		trkTex = bar.Track:CreateTexture(nil, "BACKGROUND")
		trkTex:SetPoint("TOP", 0, 0)
		trkTex:SetPoint("BOTTOM", 0, 0)
		trkTex:SetWidth(4)
		local thumb = bar.Track.Thumb
		if type(thumb) == "table" then
			for _, r in ipairs(thumb.GetRegions and { thumb:GetRegions() } or {}) do
				if r.SetAlpha then r:SetAlpha(0) end
			end
			thTex = thumb:CreateTexture(nil, "ARTWORK")
			thTex:SetPoint("TOP", 0, 0)
			thTex:SetPoint("BOTTOM", 0, 0)
			thTex:SetWidth(4)
		end
	elseif bar.GetRegions or bar.GetThumbTexture or bar.SetThumbTexture then
		local thumb = bar.GetThumbTexture and bar:GetThumbTexture()
		if not thumb and bar.SetThumbTexture then
			local created = bar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
			thumb = (bar.GetThumbTexture and bar:GetThumbTexture()) or created
		end
		if bar.GetRegions then
			for _, r in ipairs({ bar:GetRegions() }) do
				if r ~= thumb and r.GetObjectType and r:GetObjectType() == "Texture" and r.SetAlpha then r:SetAlpha(0) end
			end
		end
		if bar.CreateTexture then
			trkTex = bar:CreateTexture(nil, "BACKGROUND")
			trkTex:SetPoint("TOP", 0, 0)
			trkTex:SetPoint("BOTTOM", 0, 0)
			trkTex:SetWidth(4)
		end
		if thumb then
			thTex = thumb
			local curH = (thTex.GetHeight and thTex:GetHeight()) or 0
			if thTex.SetSize then
				thTex:SetSize(4, math.max(28, curH))
			elseif thTex.SetWidth then
				thTex:SetWidth(4)
			end
		end
	end
	bar._mmTrackTex = trkTex
	bar._mmThumbTex = thTex
	paintScroll(Theme.GetMode(), Theme.GetActivePalette())
	Theme.RegisterWidget(bar, paintScroll)
	return bar
end

---------------------------------------------------------------------------------------------------
-- Fable 5.2 Design 1 Apple HIG Components (Section 5 Contracts)

function Theme.CreateSegmentedControl(parent, items, opts)
	opts = opts or {}
	local height = opts.height or 32
	local pad = opts.padding or 2
	local gap = opts.gap or 2
	local fontSize = opts.fontSize or 12
	local cornerSz = math.max(2, math.min(6, math.floor(height * 0.35)))
	local thumbCornerSz = math.max(2, math.min(5, math.floor(math.max(8, height - pad * 2) * 0.35)))

	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(height)
	local withBorder = (opts.border == true)
	local track = Theme.NineApple(frame, "pill", "pillTrack", withBorder and "border" or false, { noSpecular = true, noRegister = true })
	local skinTrack = Theme.NineApple(frame, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = cornerSz, noSpecular = true, noRegister = true })
	skinTrack:SetShown(false)

	local thumb = CreateFrame("Frame", nil, frame)
	if frame.GetFrameLevel and thumb.SetFrameLevel then
		thumb:SetFrameLevel(frame:GetFrameLevel() + 1)
	end
	local thumbBg = Theme.NineApple(thumb, "pill", "pillThumb", false, { noSpecular = true, noRegister = true })
	local skinThumb = Theme.NineApple(thumb, "glass_r8", "pillThumb", "frameBorder", { cornerSize = thumbCornerSz, noSpecular = true, noRegister = true })
	skinThumb:SetShown(false)

	local buttons = {}
	local ordered = {}
	local activeKey = opts.activeKey or (items and items[1] and items[1].key)
	local x = pad
	local thumbAnimKey = {}
	local thumbPos = { x = nil, w = nil }

	local ctrl = {
		frame = frame,
		buttons = buttons,
		track = track,
		thumb = thumb,
		thumbBg = thumbBg,
		skinTrack = skinTrack,
		skinThumb = skinThumb,
		autoFramed = true,
	}

	local function getButtonGeom(item)
		local btn = item.button
		local bx = item.x or pad
		if btn and btn.GetPoint then
			local pt, _, _, px = btn:GetPoint(1)
			if pt and type(px) == "number" then bx = px end
		end
		local bw = (btn and btn.GetWidth and btn:GetWidth()) or item.w or 44
		return bx, bw
	end

	local function snapThumbToButton(item)
		if not item or not item.button then return end
		local bx, bw = getButtonGeom(item)
		thumbPos.x, thumbPos.w = bx, bw
		if not isProtectedInCombat(thumb) then
			thumb:ClearAllPoints()
			thumb:SetPoint("TOPLEFT", item.button, "TOPLEFT", 0, 0)
			thumb:SetPoint("BOTTOMRIGHT", item.button, "BOTTOMRIGHT", 0, 0)
		end
		thumb:Show()
	end

	local function positionThumb(activeItem, animate)
		if not activeItem or not activeItem.button then return end
		local targetX, targetW = getButtonGeom(activeItem)
		local canAnimate = (animate == true)
			and thumbPos.x ~= nil
			and thumbPos.w ~= nil
			and (math.abs(thumbPos.x - targetX) > 0.5 or math.abs(thumbPos.w - targetW) > 0.5)
			and (not frame.IsVisible or frame:IsVisible())
			and not isProtectedInCombat(thumb)

		if canAnimate then
			local fromX, fromW = thumbPos.x, thumbPos.w
			thumb:Show()
			Theme.Animate(thumbAnimKey, 0.13, nil, function(t)
				local cx = fromX + (targetX - fromX) * t
				local cw = fromW + (targetW - fromW) * t
				thumbPos.x, thumbPos.w = cx, cw
				if not isProtectedInCombat(thumb) then
					thumb:ClearAllPoints()
					thumb:SetPoint("TOPLEFT", frame, "TOPLEFT", cx, -pad)
					thumb:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", cx, pad)
					thumb:SetWidth(math.max(1, cw))
				end
			end, "easeOut", function()
				snapThumbToButton(activeItem)
			end)
		else
			Theme.StopAnimation(thumbAnimKey)
			snapThumbToButton(activeItem)
		end
	end

	local function syncVisuals(animate)
		local pal = Theme.GetActivePalette()
		local activeItem
		for _, item in ipairs(ordered) do
			if item.key == activeKey then activeItem = item end
		end

		if frame._mmSkinFramed == true then
			if track and track.SetShown then track:SetShown(false) end
			if thumbBg and thumbBg.SetShown then thumbBg:SetShown(false) end
			if skinTrack and skinTrack.SetShown then skinTrack:SetShown(false) end
			if skinThumb and skinThumb.SetShown then skinThumb:SetShown(false) end
			for _, item in ipairs(ordered) do
				local btn = item.button
				local on = (item.key == activeKey)
				local tc = on and pal.text or pal.textSecondary
				if btn._label and btn._label.SetTextColor then
					btn._label:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
				end
			end
			if activeItem then
				positionThumb(activeItem, animate)
				if thumb.skinFill and thumb.skinFill.SetShown then
					thumb.skinFill:SetShown(true)
				end
			end
			return
		end

		local isCustom = Theme.IsCustomSkin()
		if isCustom then
			if track and track.SetShown then track:SetShown(false) end
			if thumbBg and thumbBg.SetShown then thumbBg:SetShown(false) end
			local fb = pal.frameBorder or pal.borderStrong
			local trFill = (Theme.GetSkin() == "goblin") and { 0.04, 0.11, 0.07, 0.94 } or { pal.cardAltBg[1], pal.cardAltBg[2], pal.cardAltBg[3], 0.94 }
			skinTrack:SetFill(trFill[1], trFill[2], trFill[3], trFill[4])
			skinTrack:SetStroke(fb[1], fb[2], fb[3], 0.85)
			skinTrack:SetShown(true)
			skinThumb:SetFill(pal.pillThumb[1], pal.pillThumb[2], pal.pillThumb[3], math.max(0.94, pal.pillThumb[4] or 0.96))
			skinThumb:SetStroke(fb[1], fb[2], fb[3], 0.92)
			skinThumb:SetShown(true)
		else
			if skinTrack and skinTrack.SetShown then skinTrack:SetShown(false) end
			if skinThumb and skinThumb.SetShown then skinThumb:SetShown(false) end
			if track and track.SetShown then track:SetShown(true) end
			if thumbBg and thumbBg.SetShown then thumbBg:SetShown(true) end
			track:SetFill(pal.pillTrack[1], pal.pillTrack[2], pal.pillTrack[3], pal.pillTrack[4] or 1)
			if track.stroke then
				track:SetStroke(pal.border[1], pal.border[2], pal.border[3], pal.border[4] or 1)
			end
			thumbBg:SetFill(pal.pillThumb[1], pal.pillThumb[2], pal.pillThumb[3], pal.pillThumb[4] or 1)
		end

		for _, item in ipairs(ordered) do
			local btn = item.button
			local on = (item.key == activeKey)
			local tc = on and pal.text or pal.textSecondary
			if btn._label and btn._label.SetTextColor then
				btn._label:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
			end
		end
		if activeItem then
			positionThumb(activeItem, animate)
		end
	end

	function ctrl.SetActive(arg1, arg2, arg3)
		local key, silent
		if arg1 == ctrl then
			key, silent = arg2, arg3
		else
			key, silent = arg1, arg2
		end
		if key == nil then return end
		local changed = (key ~= activeKey)
		activeKey = key
		syncVisuals(changed and not silent)
		if not silent and opts.onChange then
			opts.onChange(key)
		end
	end
	-- Support both dot and colon call syntax safely
	function ctrl:UpdateTheme()
		syncVisuals(false)
	end

	local itemList = items or {}
	local tabPadX = opts.tabPadX or 24
	for i, def in ipairs(itemList) do
		local b = CreateFrame("Button", nil, frame)
		if frame.GetFrameLevel and b.SetFrameLevel then
			b:SetFrameLevel(frame:GetFrameLevel() + 2)
		end
		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetPoint("CENTER", 0, 0)
		fs:SetWordWrap(false)
		Theme.ApplyFont(fs, fontSize, "regular")
		fs:SetText(def.label or tostring(def.key or ""))
		if b.SetFontString then b:SetFontString(fs) end
		if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end
		b._label = fs

		local strW = (fs.GetStringWidth and fs:GetStringWidth()) or (#(def.label or "") * 6.5)
		local measuredW = math.ceil(strW) + (def.width and tabPadX or 28)
		local bw = def.width and math.max(def.width, measuredW) or math.max(48, measuredW)
		b:SetSize(bw, height - pad * 2)
		b:SetPoint("LEFT", frame, "LEFT", x, 0)
		local bx = x
		local key = def.key
		b:SetScript("OnClick", function()
			ctrl.SetActive(key, false)
		end)
		buttons[key] = b
		ordered[#ordered + 1] = { key = key, button = b, x = bx, w = bw }
		x = x + bw + (i < #itemList and gap or 0)
	end

	frame:SetWidth(math.max(48, x + pad))
	if frame.SetFrameLevel then
		local origSetLvl = frame.SetFrameLevel
		frame.SetFrameLevel = function(self, lvl)
			origSetLvl(self, lvl)
			local base = tonumber(lvl) or (self.GetFrameLevel and self:GetFrameLevel()) or 1
			if thumb.SetFrameLevel and not isProtectedInCombat(thumb) then
				thumb:SetFrameLevel(base + 1)
			end
			for _, item in ipairs(ordered) do
				if item.button and item.button.SetFrameLevel and not isProtectedInCombat(item.button) then
					item.button:SetFrameLevel(base + 2)
				end
			end
		end
	end
	hookOrSetScript(frame, "OnHide", function() Theme.StopAnimation(thumbAnimKey, true) end)
	syncVisuals(false)
	Theme.RegisterWidget(ctrl, function() syncVisuals(false) end, frame)
	return ctrl
end

function Theme.CreateAppearanceSwitch(parent, opts)
	opts = opts or {}
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetSize(84, 48)
	local bg = Theme.NineApple(frame, "pill", "toolbarBg", "glassBorder", { cornerSize = 24, noRegister = true })

	local thumb = CreateFrame("Frame", nil, frame)
	thumb:SetSize(32, 32)
	if frame.GetFrameLevel and thumb.SetFrameLevel then
		thumb:SetFrameLevel(frame:GetFrameLevel() + 1)
	end
	local thumbFill = thumb:CreateTexture(nil, "ARTWORK")
	thumbFill:SetAllPoints()
	setTex(thumbFill, Theme.ASSETS.circle_fill)

	local sunBtn = CreateFrame("Button", nil, frame)
	sunBtn:SetSize(32, 32)
	sunBtn:SetPoint("LEFT", frame, "LEFT", 8, 0)
	sunBtn.accessibilityLabel = "Light Mode"
	if frame.GetFrameLevel and sunBtn.SetFrameLevel then
		sunBtn:SetFrameLevel(frame:GetFrameLevel() + 2)
	end
	local sunIcon = Theme.AppleIcon(sunBtn, "sun", 16)
	sunIcon:SetPoint("CENTER", 0, 0)

	local moonBtn = CreateFrame("Button", nil, frame)
	moonBtn:SetSize(32, 32)
	moonBtn:SetPoint("LEFT", frame, "LEFT", 44, 0)
	moonBtn.accessibilityLabel = "Dark Mode"
	if frame.GetFrameLevel and moonBtn.SetFrameLevel then
		moonBtn:SetFrameLevel(frame:GetFrameLevel() + 2)
	end
	local moonIcon = Theme.AppleIcon(moonBtn, "moon", 16)
	moonIcon:SetPoint("CENTER", 0, 0)

	local sw = {
		frame = frame,
		sunBtn = sunBtn,
		moonBtn = moonBtn,
		thumb = thumb,
		sunIcon = sunIcon,
		moonIcon = moonIcon,
	}

	function sw.UpdateTheme()
		local isLight = (Theme.GetMode() == "light")
		local pal = Theme.GetActivePalette()
		bg:SetFill(pal.toolbarBg[1], pal.toolbarBg[2], pal.toolbarBg[3], pal.toolbarBg[4] or (isLight and 0.78 or 0.88))
		local gb = pal.glassBorder or pal.borderStrong
		bg:SetStroke(gb[1], gb[2], gb[3], gb[4] or 0.22)

		thumb:ClearAllPoints()
		thumb:SetPoint("LEFT", frame, "LEFT", isLight and 8 or 44, 0)

		if thumbFill.SetVertexColor then
			if isLight then
				thumbFill:SetVertexColor(1.00, 1.00, 1.00, 0.98)
			else
				thumbFill:SetVertexColor(1.00, 1.00, 1.00, 0.17)
			end
		end

		local activeCol = pal.textGlass or pal.text
		local mutedCol = pal.textGlassSecondary or pal.textSecondary
		if sunIcon.SetVertexColor then
			local c = isLight and activeCol or mutedCol
			sunIcon:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
		end
		if moonIcon.SetVertexColor then
			local c = isLight and mutedCol or activeCol
			moonIcon:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
		end
	end

	sunBtn:SetScript("OnClick", function()
		Theme.SetMode("light")
		if opts.onChange then opts.onChange("light") end
	end)
	moonBtn:SetScript("OnClick", function()
		Theme.SetMode("dark")
		if opts.onChange then opts.onChange("dark") end
	end)

	sw.UpdateTheme()
	Theme.RegisterWidget(sw, function() sw.UpdateTheme() end, frame)
	return sw
end

function Theme.CreateTrafficLights(parent, onClose, onMin, onMax)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetSize(56, 16)
	if frame.EnableMouse then frame:EnableMouse(true) end

	local specs = {
		{ key = "closeBtn", x = 0,  color = { 1.000, 0.373, 0.341 }, fn = onClose, label = "Close", tip = "Close" },             -- #FF5F57
		{ key = "minBtn",   x = 20, color = { 0.996, 0.737, 0.180 }, fn = onMin,   label = "Minimize", tip = "Minimize" },       -- #FEBC2E
		{ key = "maxBtn",   x = 40, color = { 0.157, 0.784, 0.251 }, fn = onMax,   label = "Zoom", tip = "Full Window" },        -- #28C840
	}
	local out = { frame = frame, _hovered = false }

	local function isClusterMouseOver()
		if frame.IsMouseOver and frame:IsMouseOver() then return true end
		for _, k in ipairs({ "closeBtn", "minBtn", "maxBtn" }) do
			local btn = out[k]
			if btn and btn.IsMouseOver and btn:IsMouseOver() then return true end
		end
		return false
	end

	function out.SetHovered(hovered)
		local show = (hovered == true)
		out._hovered = show
		for _, k in ipairs({ "closeBtn", "minBtn", "maxBtn" }) do
			local btn = out[k]
			if btn and btn.glyph and btn.glyph.SetShown then
				btn.glyph:SetShown(show)
			end
		end
	end

	for _, s in ipairs(specs) do
		local b = CreateFrame("Button", nil, frame)
		b:SetSize(14, 14)
		b:SetPoint("LEFT", frame, "LEFT", s.x, 0)
		b.accessibilityLabel = s.label
		local dot = b:CreateTexture(nil, "ARTWORK")
		dot:SetSize(12, 12)
		dot:SetPoint("CENTER", 0, 0)
		setTex(dot, Theme.ASSETS.circle_fill)
		if dot.SetVertexColor then dot:SetVertexColor(s.color[1], s.color[2], s.color[3], 1) end
		local rim = b:CreateTexture(nil, "OVERLAY")
		rim:SetSize(12, 12)
		rim:SetPoint("CENTER", 0, 0)
		setTex(rim, Theme.ASSETS.circle_stroke)
		if rim.SetVertexColor then rim:SetVertexColor(0, 0, 0, 0.18) end

		if s.key == "closeBtn" then
			local g = b:CreateTexture(nil, "OVERLAY", nil, 2)
			g:SetSize(7, 7)
			g:SetPoint("CENTER", 0, 0)
			setTex(g, Theme.ASSETS.icon_close)
			if g.SetVertexColor then g:SetVertexColor(0.28, 0.02, 0.02, 0.82) end
			g:Hide()
			b.glyph = g
		elseif s.key == "minBtn" then
			local g = b:CreateTexture(nil, "OVERLAY", nil, 2)
			g:SetSize(6, 1.5)
			g:SetPoint("CENTER", 0, 0)
			if g.SetColorTexture then g:SetColorTexture(0.36, 0.20, 0.00, 0.82) end
			g:Hide()
			b.glyph = g
		else
			local gf = CreateFrame("Frame", nil, b)
			gf:SetSize(6, 6)
			gf:SetPoint("CENTER", 0, 0)
			local tlH = gf:CreateTexture(nil, "OVERLAY", nil, 2)
			tlH:SetSize(3.5, 1.5); tlH:SetPoint("TOPLEFT", 0, 0)
			if tlH.SetColorTexture then tlH:SetColorTexture(0.02, 0.24, 0.05, 0.82) end
			local tlV = gf:CreateTexture(nil, "OVERLAY", nil, 2)
			tlV:SetSize(1.5, 3.5); tlV:SetPoint("TOPLEFT", 0, 0)
			if tlV.SetColorTexture then tlV:SetColorTexture(0.02, 0.24, 0.05, 0.82) end
			local brH = gf:CreateTexture(nil, "OVERLAY", nil, 2)
			brH:SetSize(3.5, 1.5); brH:SetPoint("BOTTOMRIGHT", 0, 0)
			if brH.SetColorTexture then brH:SetColorTexture(0.02, 0.24, 0.05, 0.82) end
			local brV = gf:CreateTexture(nil, "OVERLAY", nil, 2)
			brV:SetSize(1.5, 3.5); brV:SetPoint("BOTTOMRIGHT", 0, 0)
			if brV.SetColorTexture then brV:SetColorTexture(0.02, 0.24, 0.05, 0.82) end
			gf:Hide()
			b.glyph = gf
		end

		if s.fn then
			b:SetScript("OnClick", s.fn)
		elseif s.key == "closeBtn" and parent then
			b:SetScript("OnClick", function()
				local target = parent.GetParent and parent:GetParent() or parent
				if target and target.Hide then target:Hide() end
			end)
		end
		b:SetScript("OnEnter", function(self)
			out.SetHovered(true)
			if GameTooltip then
				GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
				GameTooltip:SetText(s.tip)
				GameTooltip:Show()
			end
		end)
		b:SetScript("OnLeave", function()
			out.SetHovered(isClusterMouseOver())
			if GameTooltip_Hide then GameTooltip_Hide() end
		end)
		out[s.key] = b
	end

	frame:SetScript("OnEnter", function() out.SetHovered(true) end)
	frame:SetScript("OnLeave", function() out.SetHovered(isClusterMouseOver()) end)
	return out
end

-- Shared 26x26 glass_r8 window control button with vector glyphs (opacity/minimize/maximize) & monochrome icons (close/gear/lock)
function Theme.CreateWindowControlButton(parent, kind, opts)
	opts = opts or {}
	local k = type(kind) == "string" and kind:lower() or "close"
	if k == "min" then k = "minimize"
	elseif k == "max" or k == "zoom" then k = "maximize"
	elseif k == "alpha" or k == "transparency" then k = "opacity"
	elseif k == "gear" then k = "settings"
	elseif k == "lock" then k = "pin" end

	local w = opts.width or opts.size or 26
	local h = opts.height or opts.size or 26
	local cornerSz = math.max(2, math.min(6, math.floor(h * 0.35)))

	local b = CreateFrame("Button", opts.name, parent)
	b:SetSize(w, h)
	if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end
	b.kind = k
	b.accessibilityLabel = opts.label
		or (k == "close" and "Close"
		or (k == "minimize" and "Minimize"
		or (k == "maximize" and "Toggle Full Window"
		or (k == "opacity" and "Window Opacity"
		or k))))

	local plate = Theme.NineApple(b, "glass_r8", "pillTrack", "borderStrong", { cornerSize = cornerSz, noSpecular = true, noRegister = true })
	b.plate = plate

	local glyphParts = {}
	local glyphTex
	local glyphFrame
	if k == "minimize" then
		local bar = b:CreateTexture(nil, "OVERLAY", nil, 2)
		bar:SetSize(10, 2)
		bar:SetPoint("CENTER", b, "CENTER", 0, 0)
		glyphParts[1] = bar
		b.glyph = bar
	elseif k == "maximize" then
		glyphFrame = CreateFrame("Frame", nil, b)
		glyphFrame:SetSize(9, 9)
		glyphFrame:SetPoint("CENTER", b, "CENTER", 0, 0)
		local top = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		top:SetSize(9, 2); top:SetPoint("TOPLEFT", 0, 0)
		local bot = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		bot:SetSize(9, 1.5); bot:SetPoint("BOTTOMLEFT", 0, 0)
		local lef = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		lef:SetSize(1.5, 9); lef:SetPoint("TOPLEFT", 0, 0)
		local rig = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		rig:SetSize(1.5, 9); rig:SetPoint("TOPRIGHT", 0, 0)
		glyphParts = { top, bot, lef, rig }
		b.glyph = glyphFrame
	elseif k == "opacity" then
		glyphFrame = CreateFrame("Frame", nil, b)
		glyphFrame:SetSize(10, 10)
		glyphFrame:SetPoint("CENTER", b, "CENTER", 0, 0)
		local top = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		top:SetSize(10, 1.5); top:SetPoint("TOPLEFT", 0, 0)
		local bot = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		bot:SetSize(10, 1.5); bot:SetPoint("BOTTOMLEFT", 0, 0)
		local lef = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		lef:SetSize(1.5, 10); lef:SetPoint("TOPLEFT", 0, 0)
		local rig = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		rig:SetSize(1.5, 10); rig:SetPoint("TOPRIGHT", 0, 0)
		local leftFill = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		leftFill:SetSize(3.5, 7); leftFill:SetPoint("TOPLEFT", 1.5, -1.5)
		leftFill._alphaMul = 0.92
		local rightTint = glyphFrame:CreateTexture(nil, "OVERLAY", nil, 2)
		rightTint:SetSize(3.5, 7); rightTint:SetPoint("TOPRIGHT", -1.5, -1.5)
		rightTint._alphaMul = 0.28
		glyphParts = { top, bot, lef, rig, leftFill, rightTint }
		b.glyph = glyphFrame
	else
		glyphTex = b:CreateTexture(nil, "OVERLAY", nil, 2)
		local iconSz = opts.iconSize or (k == "close" and 11 or 12)
		glyphTex:SetSize(iconSz, iconSz)
		glyphTex:SetPoint("CENTER", b, "CENTER", 0, 0)
		local iconName = (k == "settings" and "icon_gear") or (k == "pin" and "icon_lock") or "icon_close"
		setTex(glyphTex, resolveIconPath(opts.icon or iconName))
		b.glyph = glyphTex
	end
	b.glyphParts = glyphParts

	local baseFill = { 0.24, 0.04, 0.08, 0.94 }
	local baseStroke = { 0.78, 0.56, 0.20, 0.88 }
	local baseGlyph = { 1, 1, 1, 1 }
	local curHoverT = 0
	local curPressed = false

	local function applyColors()
		local isLight = (Theme.GetMode() == "light")
		local fr, fg, fb, fa = baseFill[1], baseFill[2], baseFill[3], baseFill[4] or 0.94
		local sr, sg, sb, sa = baseStroke[1], baseStroke[2], baseStroke[3], baseStroke[4] or 0.85
		local gr, gg, gb, ga = baseGlyph[1], baseGlyph[2], baseGlyph[3], baseGlyph[4] or 1
		if curPressed then
			local dim = isLight and 0.90 or 0.84
			fr, fg, fb = fr * dim, fg * dim, fb * dim
			ga = ga * 0.85
		elseif curHoverT > 0 then
			if k == "close" then
				fr = math.min(1, fr + (0.68 - fr) * 0.45 * curHoverT)
				fg = fg + (0.12 - fg) * 0.35 * curHoverT
				fb = fb + (0.16 - fb) * 0.35 * curHoverT
			elseif isLight then
				fr, fg, fb = fr * (1 - 0.06 * curHoverT), fg * (1 - 0.06 * curHoverT), fb * (1 - 0.06 * curHoverT)
			else
				fr, fg, fb = math.min(1, fr + 0.08 * curHoverT), math.min(1, fg + 0.08 * curHoverT), math.min(1, fb + 0.08 * curHoverT)
			end
			if not isLight then
				gr = math.min(1, gr + (1 - gr) * 0.20 * curHoverT)
				gg = math.min(1, gg + (1 - gg) * 0.20 * curHoverT)
				gb = math.min(1, gb + (1 - gb) * 0.20 * curHoverT)
			end
		end
		plate:SetFill(fr, fg, fb, fa)
		if curHoverT > 0 then
			sr = math.min(1, sr + 0.14 * curHoverT)
			sg = math.min(1, sg + 0.14 * curHoverT)
			sb = math.min(1, sb + 0.14 * curHoverT)
			sa = math.min(1, sa + (1 - sa) * curHoverT)
		end
		plate:SetStroke(sr, sg, sb, sa)
		if glyphTex and glyphTex.SetVertexColor then
			glyphTex:SetVertexColor(gr, gg, gb, ga)
		end
		for i = 1, #glyphParts do
			local part = glyphParts[i]
			local pa = ga * (part._alphaMul or 1)
			if part.SetColorTexture then
				part:SetColorTexture(gr, gg, gb, pa)
			elseif part.SetVertexColor then
				part:SetVertexColor(gr, gg, gb, pa)
			end
		end
	end

	local function paint()
		local pal = Theme.GetActivePalette()
		local isCustom = Theme.IsCustomSkin()
		local skinKey = Theme.GetSkin()
		if opts.fill then
			baseFill = { opts.fill[1], opts.fill[2], opts.fill[3], opts.fill[4] or 0.94 }
		elseif isCustom then
			if skinKey == "goblin" then
				baseFill = { 0.24, 0.04, 0.08, 0.94 }
			else
				local ca = pal.cardAltBg or pal.toolbarBg
				baseFill = { ca[1], ca[2], ca[3], 0.94 }
			end
		else
			local pt = pal.pillTrack
			baseFill = { pt[1], pt[2], pt[3], pt[4] or 0.12 }
		end
		if opts.stroke then
			baseStroke = { opts.stroke[1], opts.stroke[2], opts.stroke[3], opts.stroke[4] or 0.88 }
		elseif isCustom then
			local fb = pal.frameBorder or pal.borderStrong
			baseStroke = { fb[1], fb[2], fb[3], 0.86 }
		else
			local bs = pal.borderStrong or pal.border
			baseStroke = { bs[1], bs[2], bs[3], bs[4] or 0.25 }
		end
		local gc = opts.glyphColor or pal.text
		baseGlyph = { gc[1] or 1, gc[2] or 1, gc[3] or 1, gc[4] or 1 }
		applyColors()
	end

	function b:UpdateTheme()
		paint()
	end

	if type(opts.onClick) == "function" then
		b:SetScript("OnClick", opts.onClick)
	elseif k == "close" and parent then
		b:SetScript("OnClick", function()
			local target = opts.target or (parent.GetParent and parent:GetParent()) or parent
			if target and target.Hide then target:Hide() end
		end)
	end

	if opts.tooltip ~= false then
		local tipText = (type(opts.tooltip) == "string") and opts.tooltip or b.accessibilityLabel
		hookOrSetScript(b, "OnEnter", function(self)
			if GameTooltip and tipText and tipText ~= "" then
				GameTooltip:SetOwner(self, opts.tooltipAnchor or "ANCHOR_BOTTOM")
				GameTooltip:SetText(tipText)
				if Theme.LiftTooltip then Theme.LiftTooltip(GameTooltip) end
				GameTooltip:Show()
			end
		end)
		hookOrSetScript(b, "OnLeave", function()
			if GameTooltip_Hide then GameTooltip_Hide() elseif GameTooltip then GameTooltip:Hide() end
		end)
	end

	Theme.AttachButtonPressFeedback(b, {
		target = b.glyph,
		hoverDuration = opts.hoverDuration or 0.10,
		pressOffset = opts.pressOffset or 1,
		onHover = function(_, t, pressed)
			curHoverT = t
			curPressed = pressed and true or false
			applyColors()
		end,
	})

	paint()
	Theme.RegisterWidget(b, paint)
	return b
end

local function badgeColors(variant, pal)
	local isLight = (pal.mode == "light")
	if variant == "plain" then
		return { 0, 0, 0, 0 }, pal.textSecondary
	elseif isLight and (variant == "positive" or variant == "green" or variant == "ok") then
		return { 0.000, 0.478, 0.169, 0.11 }, { 0.000, 0.478, 0.169, 1 } -- #007A2B
	elseif isLight and (variant == "hot" or variant == "orange" or variant == "warning") then
		return { 0.878, 0.420, 0.000, 0.11 }, { 0.620, 0.294, 0.000, 1 } -- #9E4B00
	elseif isLight and (variant == "danger" or variant == "red") then
		return { 0.839, 0.141, 0.161, 0.11 }, { 0.722, 0.078, 0.102, 1 } -- #B8141A
	elseif isLight and (variant == "blue" or variant == "info" or variant == "primary") then
		return { 0.000, 0.451, 0.902, 0.11 }, { 0.000, 0.384, 0.800, 1 } -- #0062CC
	elseif variant == "positive" or variant == "green" or variant == "ok" then
		return { isLight and 0.204 or 0.188, isLight and 0.780 or 0.820, isLight and 0.349 or 0.345, 0.16 }, pal.accentGreen
	elseif variant == "hot" or variant == "orange" or variant == "warning" then
		return { 1.000, isLight and 0.553 or 0.573, isLight and 0.157 or 0.188, isLight and 0.18 or 0.16 }, pal.accentOrange
	elseif variant == "danger" or variant == "red" then
		return { 1.000, 0.259, 0.271, 0.16 }, pal.accentRed
	elseif variant == "blue" or variant == "info" or variant == "primary" then
		return { 0.000, 0.533, 1.000, 0.16 }, pal.accentBlue
	elseif variant == "purple" then
		return { 0.800, 0.200, 0.880, 0.16 }, pal.accentPurple
	elseif variant == "strong" then
		-- Light pillThumb is pure white: invisible on a white card, so the capsule uses neutral ink instead
		if isLight then return { 0.000, 0.000, 0.000, 0.085 }, pal.text end
		return pal.pillThumb, pal.text
	else -- neutral / default
		if isLight then
			return { 0.463, 0.463, 0.502, 0.12 }, pal.textSecondary
		else
			return { 0.463, 0.463, 0.502, 0.24 }, pal.textSecondary
		end
	end
end

local KNOWN_BADGE_VARIANTS = {
	neutral = true, default = true, plain = true,
	positive = true, green = true, ok = true,
	hot = true, orange = true, warning = true,
	danger = true, red = true,
	blue = true, info = true, primary = true,
	purple = true, strong = true,
}

function Theme.CreateBadgePill(parent, text, variant, opts)
	opts = opts or {}
	local h = opts.height or 20
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(h)
	local bg = Theme.RoundRect(frame, frame, "BACKGROUND", 0, math.floor(h * 0.5), 0, 1, 1, 1, 0.16, PILL_TEX)
	local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	label:SetPoint("CENTER", 0, 0)
	label:SetWordWrap(false)
	Theme.ApplyFont(label, opts.fontSize or 11, opts.weight or "regular")

	local pill = {
		frame = frame,
		bg = bg,
		label = label,
		variant = variant or "neutral",
	}

	local function apply()
		local pal = Theme.GetActivePalette()
		local fillCol, textCol = badgeColors(pill.variant, pal)
		local isPlain = (pill.variant == "plain")
		bg:SetShown(not isPlain)
		if not isPlain then
			bg:SetColor(fillCol[1], fillCol[2], fillCol[3], fillCol[4] or 0.16)
		end
		if label.SetTextColor then
			label:SetTextColor(textCol[1], textCol[2], textCol[3], textCol[4] or 1)
		end
	end

	function pill.SetVariant(arg1, arg2, arg3)
		local newVariant, newText
		if arg1 == pill then
			newVariant, newText = arg2, arg3
		else
			newVariant, newText = arg1, arg2
		end
		if newVariant ~= nil and not KNOWN_BADGE_VARIANTS[newVariant] then
			if KNOWN_BADGE_VARIANTS[newText] then
				newVariant, newText = newText, newVariant
			elseif newText == nil then
				newText = newVariant
				newVariant = pill.variant
			end
		end
		if newVariant ~= nil then pill.variant = newVariant end
		if newText ~= nil then
			label:SetText(tostring(newText))
		end
		local strW = (label.GetStringWidth and label:GetStringWidth()) or (#(label:GetText() or "") * 5.5)
		local isPlain = (pill.variant == "plain")
		local padX = opts.padX or (isPlain and 4 or 18)
		local minW = opts.minWidth or (isPlain and 16 or 24)
		frame:SetWidth(math.max(minW, math.ceil(strW) + padX))
		apply()
	end

	pill:SetVariant(variant or "neutral", text or "")
	Theme.RegisterWidget(pill, apply, frame)
	return pill
end

function Theme.CreateGlyphBadge(parent, iconName, size, iconSize, opts)
	opts = opts or {}
	local sz = size or 28
	local icSz = iconSize or math.max(10, math.floor(sz * 0.535 + 0.5))
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetSize(sz, sz)

	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	setTex(bg, Theme.ASSETS.circle_fill)

	local icon = frame:CreateTexture(nil, "ARTWORK")
	icon:SetSize(icSz, icSz)
	icon:SetPoint("CENTER", 0, 0)

	local badge = {
		frame = frame,
		bg = bg,
		icon = icon,
		_isCustomTex = false,
		_customBg = opts.bgColor,
		_customIconCol = opts.iconColor,
	}

	local function paint()
		local pal = Theme.GetActivePalette()
		local isLight = (pal.mode == "light")
		local bc = badge._customBg
		if bc then
			if bg.SetVertexColor then bg:SetVertexColor(bc[1], bc[2], bc[3], bc[4] or 0.12) end
		elseif bg.SetVertexColor then
			bg:SetVertexColor(0.463, 0.463, 0.502, isLight and 0.12 or 0.16)
		end
		if icon.SetVertexColor then
			if badge._isCustomTex then
				icon:SetVertexColor(1, 1, 1, 1)
			else
				local ic = badge._customIconCol or pal.textSecondary
				icon:SetVertexColor(ic[1], ic[2], ic[3], ic[4] or 1)
			end
		end
	end

	function badge:SetIcon(nameOrPath)
		if type(nameOrPath) == "number" then
			self._isCustomTex = true
			setTex(icon, nameOrPath)
			if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
		elseif type(nameOrPath) == "string" and (nameOrPath:find("\\", 1, true) or nameOrPath:find("/", 1, true)) and not nameOrPath:find("Assets\\apple\\icon_", 1, true) then
			self._isCustomTex = true
			setTex(icon, nameOrPath)
			if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
		else
			self._isCustomTex = false
			setTex(icon, resolveIconPath(nameOrPath))
			if icon.SetTexCoord then icon:SetTexCoord(0, 1, 0, 1) end
		end
		paint()
	end
	function badge:SetShown(v)
		if frame.SetShown then frame:SetShown(v) elseif v then frame:Show() else frame:Hide() end
	end

	badge:SetIcon(iconName or "flask")
	Theme.RegisterWidget(badge, paint, frame)
	return badge
end

function Theme.CreateProgressBar(parent, h, opts)
	opts = opts or {}
	local barH = h or 6
	local capW = math.max(2, math.floor(barH * 0.5))
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(barH)
	if opts.width then frame:SetWidth(opts.width) end

	local track = pill3Slice(frame, frame, "BACKGROUND", 0, capW, 0, 1, 1, 1, 0.14, Theme.ASSETS.meter_track)
	local fillFrame = CreateFrame("Frame", nil, frame)
	if frame.GetFrameLevel and fillFrame.SetFrameLevel then
		fillFrame:SetFrameLevel(frame:GetFrameLevel() + 1)
	end
	fillFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	fillFrame:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	fillFrame:SetWidth(barH)
	local fill = pill3Slice(fillFrame, fillFrame, "ARTWORK", 2, capW, 0, 1, 1, 1, 0.90, Theme.ASSETS.meter_fill)

	local bar = {
		frame = frame,
		track = track,
		fill = fill,
		fillFrame = fillFrame,
		_frac = 0,
		_color = opts.color,
	}

	local function colorKey(c, fallbackA)
		return string.format("%.3f,%.3f,%.3f,%.3f", tonumber(c[1]) or 0, tonumber(c[2]) or 0, tonumber(c[3]) or 0, tonumber(c[4]) or fallbackA or 1)
	end

	local function layoutFill()
		local frac = math.max(0, math.min(1, tonumber(bar._frac) or 0))
		if frac <= 0 then
			if bar._lastShown ~= false then
				fill:SetShown(false)
				fillFrame:Hide()
				bar._lastShown = false
				bar._lastFw = nil
			end
			return
		end
		if bar._lastShown ~= true then
			fill:SetShown(true)
			fillFrame:Show()
			bar._lastShown = true
		end
		local w = (frame.GetWidth and frame:GetWidth()) or 0
		if w <= 0 then w = opts.width or 160 end
		local fw = math.max(barH, math.min(w, math.floor(w * frac + 0.5)))
		if bar._lastFw ~= fw then
			fillFrame:SetWidth(fw)
			bar._lastFw = fw
		end
	end

	local function paint(skipLayout)
		local pal = Theme.GetActivePalette()
		local isLight = (pal.mode == "light")
		local mt = pal.meterTrack or (isLight and { 0, 0, 0, 0.12 } or { 1, 1, 1, 0.14 })
		local mtK = colorKey(mt, 0.14)
		if bar._lastTrackKey ~= mtK then
			track:SetColor(mt[1], mt[2], mt[3], mt[4] or 0.14)
			bar._lastTrackKey = mtK
		end
		local fc = bar._color or pal.meterFill or (isLight and { 0.110, 0.110, 0.118, 0.90 } or { 1, 1, 1, 0.90 })
		local fcK = colorKey(fc, 0.90)
		if bar._lastFillKey ~= fcK then
			fill:SetColor(fc[1], fc[2], fc[3], fc[4] or 0.90)
			bar._lastFillKey = fcK
		end
		if not skipLayout and (bar._frac or 0) > 0 then
			layoutFill()
		end
	end

	function bar.SetValue(arg1, arg2, arg3)
		local frac, colorTbl
		if arg1 == bar then
			frac, colorTbl = arg2, arg3
		else
			frac, colorTbl = arg1, arg2
		end
		bar._frac = math.max(0, math.min(1, tonumber(frac) or 0))
		if colorTbl ~= nil then
			bar._color = (colorTbl ~= false) and colorTbl or nil
		end
		paint(true)
		layoutFill()
	end
	function bar:SetColor(col)
		self._color = (col ~= false) and col or nil
		paint()
	end

	if frame.HookScript then
		frame:HookScript("OnSizeChanged", layoutFill)
		frame:HookScript("OnShow", layoutFill)
	end
	bar:SetValue(opts.value or 0, opts.color)
	Theme.RegisterWidget(bar, paint, frame)
	return bar
end

function Theme.CreateKpiCard(parent, opts)
	opts = opts or {}
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(opts.height or 104)
	if opts.width then frame:SetWidth(opts.width) end
	local surface = Theme.NineApple(frame, "glass_r10", "cardBg", false, { noSpecular = true, noRegister = true })

	local accentBar = frame:CreateTexture(nil, "ARTWORK")
	accentBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -10)
	accentBar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 10)
	accentBar:SetWidth(3)
	if accentBar.SetAlpha then accentBar:SetAlpha(0) end
	accentBar:Hide()

	-- Warcraft skins: stretched 0..1 surface substrate + translucent kpi_bg plate + 1px metallic perimeter
	-- (shown ONLY on a custom skin, so Standard keeps `surface.stroke == nil` and renders byte-identically).
	local skinTile = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
	skinTile:SetAllPoints(frame)
	skinTile:Hide()
	local skinBg = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
	skinBg:SetAllPoints(frame)
	skinBg:Hide()
	local skinEdges = {}
	for _, e in ipairs({ "top", "bottom", "left", "right" }) do
		local t = frame:CreateTexture(nil, "BORDER", nil, 2)
		if e == "top" then
			t:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0); t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0); t:SetHeight(1)
		elseif e == "bottom" then
			t:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0); t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0); t:SetHeight(1)
		elseif e == "left" then
			t:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0); t:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0); t:SetWidth(1)
		else
			t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0); t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0); t:SetWidth(1)
		end
		t:Hide()
		skinEdges[#skinEdges + 1] = t
	end

	local titleX = 16
	local iconTex
	if opts.icon then
		iconTex = Theme.AppleIcon(frame, opts.icon, 14)
		iconTex:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -15)
		titleX = 36
	end

	local titleFs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	titleFs:SetPoint("TOPLEFT", frame, "TOPLEFT", titleX, -14)
	titleFs:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -14)
	titleFs:SetJustifyH("LEFT")
	titleFs:SetWordWrap(false)
	if titleFs.SetMaxLines then titleFs:SetMaxLines(1) end
	Theme.ApplyFont(titleFs, 12, "regular")

	local valueFs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	valueFs:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -36)
	valueFs:SetJustifyH(opts.alignValue or "LEFT")
	valueFs:SetWordWrap(false)
	if valueFs.SetMaxLines then valueFs:SetMaxLines(1) end
	Theme.ApplyFont(valueFs, 26, "semibold")

	local unitFs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	unitFs:SetPoint("BOTTOMLEFT", valueFs, "BOTTOMRIGHT", 10, 4)
	unitFs:SetJustifyH("LEFT")
	unitFs:SetWordWrap(false)
	if unitFs.SetMaxLines then unitFs:SetMaxLines(1) end
	Theme.ApplyFont(unitFs, 13, "regular")
	unitFs:Hide()

	local tagPill = Theme.CreateBadgePill(frame, "", opts.tagVariant or opts.pillVariant or "positive", { height = 20 })
	tagPill.frame:SetPoint("LEFT", valueFs, "RIGHT", 10, -2)
	tagPill.frame:Hide()

	local subFs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	subFs:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 14)
	subFs:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 14)
	subFs:SetJustifyH("LEFT")
	subFs:SetWordWrap(false)
	if subFs.SetMaxLines then subFs:SetMaxLines(1) end
	Theme.ApplyFont(subFs, 12, "regular")

	local card = {
		frame = frame,
		surface = surface,
		titleFs = titleFs,
		valueFs = valueFs,
		unitFs = unitFs,
		tagPill = tagPill,
		pill = tagPill,
		subFs = subFs,
		accentBar = accentBar,
		skinTile = skinTile,
		skinBg = skinBg,
		skinEdges = skinEdges,
		iconTex = iconTex,
		valueColor = opts.valueColor,
		_alignValue = opts.alignValue or "LEFT",
		_unitText = nil,
		_tagText = nil,
		_tagVariant = opts.tagVariant or opts.pillVariant or "positive",
	}

	local function syncSkinTile()
		if not (Theme.IsCustomSkin and Theme.IsCustomSkin()) then return end
		if skinTile.SetHorizTile then skinTile:SetHorizTile(false) end
		if skinTile.SetVertTile then skinTile:SetVertTile(false) end
		if skinTile.SetTexCoord then skinTile:SetTexCoord(0, 1, 0, 1) end
	end
	card.syncSkinTile = syncSkinTile
	if frame.HookScript then
		frame:HookScript("OnSizeChanged", syncSkinTile)
		frame:HookScript("OnShow", syncSkinTile)
	end

	local function syncInlineLayout()
		local custom = Theme.IsCustomSkin and Theme.IsCustomSkin()
		local hasUnit = (type(card._unitText) == "string" and card._unitText ~= "")
		if hasUnit then
			unitFs:SetText(card._unitText)
			unitFs:Show()
		else
			unitFs:SetText("")
			unitFs:Hide()
		end
		local hasTag = (type(card._tagText) == "string" and card._tagText ~= "")
		if hasTag then
			tagPill:SetVariant(card._tagVariant or "positive", card._tagText)
			tagPill.frame:ClearAllPoints()
			if hasUnit then
				tagPill.frame:SetPoint("LEFT", unitFs, "RIGHT", custom and 8 or 9, custom and 0 or 1)
			else
				tagPill.frame:SetPoint("LEFT", valueFs, "RIGHT", custom and 8 or 10, custom and 0 or -2)
			end
			tagPill.frame:Show()
		else
			tagPill.frame:Hide()
		end
		local unitW = hasUnit and (((unitFs.GetUnboundedStringWidth and unitFs:GetUnboundedStringWidth()) or (unitFs.GetStringWidth and unitFs:GetStringWidth()) or 0) + (custom and 4 or 10)) or 0
		local tagW = hasTag and (((tagPill.frame.GetWidth and tagPill.frame:GetWidth()) or 0) + (custom and 8 or 10)) or 0
		local frameW = (frame.GetWidth and frame:GetWidth()) or 0
		local maxValW = (frameW > 40) and math.max(32, math.floor(frameW - 32 - unitW - tagW)) or 0
		if custom then
			if not card._skinTitle then
				valueFs:ClearAllPoints()
				valueFs:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -36)
			end
			if valueFs.SetWidth then
				if maxValW > 0 then
					local natW = (valueFs.GetUnboundedStringWidth and valueFs:GetUnboundedStringWidth()) or (valueFs.GetStringWidth and valueFs:GetStringWidth()) or 0
					valueFs:SetWidth(natW > maxValW and maxValW or 0)
				else
					valueFs:SetWidth(0)
				end
			end
			unitFs:ClearAllPoints()
			unitFs:SetPoint("BOTTOMLEFT", valueFs, "BOTTOMRIGHT", 4, 1)
		elseif opts.alignValue == "RIGHT" then
			local accessories = unitW + tagW
			valueFs:ClearAllPoints()
			valueFs:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -36)
			valueFs:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16 - accessories, -36)
			unitFs:ClearAllPoints()
			unitFs:SetPoint("BOTTOMLEFT", valueFs, "BOTTOMRIGHT", 10, 4)
		else
			if not card._skinTitle then
				valueFs:ClearAllPoints()
				valueFs:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -36)
			end
			if valueFs.SetWidth then
				if maxValW > 0 then
					local natW = (valueFs.GetUnboundedStringWidth and valueFs:GetUnboundedStringWidth()) or (valueFs.GetStringWidth and valueFs:GetStringWidth()) or 0
					valueFs:SetWidth(natW > maxValW and maxValW or 0)
				else
					valueFs:SetWidth(0)
				end
			end
			unitFs:ClearAllPoints()
			unitFs:SetPoint("BOTTOMLEFT", valueFs, "BOTTOMRIGHT", 10, 4)
		end
	end
	card.syncInlineLayout = syncInlineLayout
	if frame.HookScript then
		frame:HookScript("OnSizeChanged", syncInlineLayout)
	end

	local function paint()
		local pal = Theme.GetActivePalette()
		surface:UpdateTheme()
		if Theme.IsCustomSkin() and pal.frameBorder then
			skinTile:SetTexture(Theme.GetSkinAsset(Theme.GetSkin(), "surface"), "CLAMP", "CLAMP")
			syncSkinTile()
			skinTile:Show()
			skinBg:SetTexture(Theme.GetSkinAsset(Theme.GetSkin(), "kpi_bg"))
			skinBg:Show()
			local fb = pal.frameBorder
			for _, t in ipairs(skinEdges) do
				t:SetColorTexture(fb[1], fb[2], fb[3], 0.85)
				t:Show()
			end
		else
			skinTile:Hide()
			skinBg:Hide()
			for _, t in ipairs(skinEdges) do t:Hide() end
		end
		if card._rawTitle ~= nil then
			if Theme.IsCustomSkin and Theme.IsCustomSkin() then
				card._skinTitle = card._rawTitle
				titleFs:SetText(card._rawTitle:upper())
			else
				card._skinTitle = nil
				titleFs:SetText(card._rawTitle)
			end
		end
		if titleFs.SetTextColor then
			local tc = pal.textSecondary
			titleFs:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
		end
		if iconTex and iconTex.SetVertexColor then
			local ic = pal.textSecondary
			iconTex:SetVertexColor(ic[1], ic[2], ic[3], ic[4] or 1)
		end
		if valueFs.SetTextColor then
			local vc = card.valueColor or pal.text
			valueFs:SetTextColor(vc[1], vc[2], vc[3], vc[4] or 1)
		end
		if unitFs.SetTextColor then
			local uc = pal.textSecondary
			unitFs:SetTextColor(uc[1], uc[2], uc[3], uc[4] or 1)
		end
		if subFs.SetTextColor then
			local sc = pal.textSecondary
			subFs:SetTextColor(sc[1], sc[2], sc[3], sc[4] or 1)
		end
		syncInlineLayout()
	end

	function card.SetData(arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8, arg9)
		local titleOrTbl, value, sub, _, valueColor, unitArg, tagArg, tagVarArg
		if arg1 == card then
			titleOrTbl, value, sub, _, valueColor, unitArg, tagArg, tagVarArg = arg2, arg3, arg4, arg5, arg6, arg7, arg8, arg9
		else
			titleOrTbl, value, sub, _, valueColor, unitArg, tagArg, tagVarArg = arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8
		end
		local t, v, s, vc, u, tg, tgv, ucFlag
		if type(titleOrTbl) == "table" then
			t = titleOrTbl.title
			v = titleOrTbl.value
			s = titleOrTbl.sub
			vc = titleOrTbl.valueColor
			u = titleOrTbl.unit
			if titleOrTbl.tag ~= nil then
				tg = titleOrTbl.tag
			else
				tg = titleOrTbl.pill
			end
			tgv = titleOrTbl.tagVariant or titleOrTbl.pillVariant
			ucFlag = titleOrTbl.uppercase
		else
			t, v, s, vc, u, tg, tgv = titleOrTbl, value, sub, valueColor, unitArg, tagArg, tagVarArg
		end
		if t ~= nil then
			local str = tostring(t)
			local wantUpper
			if ucFlag ~= nil then
				wantUpper = (ucFlag == true)
			else
				wantUpper = (opts.uppercase == true)
			end
			if wantUpper then str = str:upper() end
			card._rawTitle = str
			if Theme.IsCustomSkin and Theme.IsCustomSkin() then
				card._skinTitle = str
				titleFs:SetText(str:upper())
			else
				card._skinTitle = nil
				titleFs:SetText(str)
			end
		end
		if v ~= nil then valueFs:SetText(tostring(v)) end
		if s ~= nil then subFs:SetText(tostring(s)) end
		if vc == false then
			card.valueColor = nil
		elseif vc ~= nil then
			card.valueColor = vc
		end
		if u == false then
			card._unitText = nil
		elseif u ~= nil then
			card._unitText = tostring(u)
		end
		if tg == false then
			card._tagText = nil
		elseif type(tg) == "table" then
			card._tagText = tg.text and tostring(tg.text) or nil
			if tg.variant then card._tagVariant = tg.variant end
		elseif tg ~= nil then
			card._tagText = tostring(tg)
		end
		if tgv ~= nil then
			card._tagVariant = tgv
		end
		paint()
	end

	if opts.title or opts.value or opts.sub or opts.unit or opts.tag or opts.pill or opts.accent then
		card:SetData(opts)
	else
		syncInlineLayout()
		paint()
	end

	Theme.RegisterWidget(card, paint, frame)
	return card
end

function Theme.CreateToast(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetHeight(36)
	frame:SetWidth(240)
	frame:SetPoint("BOTTOM", parent, "BOTTOM", 0, 24)
	if parent.GetFrameLevel and frame.SetFrameLevel then
		frame:SetFrameLevel(parent:GetFrameLevel() + 30)
	end
	frame:Hide()

	local bg = Theme.NineApple(frame, "pill", "toolbarBg", "glassBorder", { cornerSize = 18, noRegister = true })
	local icon = Theme.AppleIcon(frame, "checkcircle", 16, Theme.COLORS.accentGreen)
	icon:SetPoint("LEFT", frame, "LEFT", 12, 0)

	local textFs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	textFs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
	textFs:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
	textFs:SetJustifyH("LEFT")
	textFs:SetWordWrap(false)
	Theme.ApplyFont(textFs, 13, "regular")

	local toast = {
		frame = frame,
		icon = icon,
		textFs = textFs,
		variant = "success",
	}
	local token = 0

	local function paint()
		local pal = Theme.GetActivePalette()
		bg:UpdateTheme()
		if textFs.SetTextColor then
			local tc = pal.text
			textFs:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
		end
		local icCol = pal.accentGreen
		if toast.variant == "error" or toast.variant == "red" or toast.variant == "danger" then
			icCol = pal.accentRed
		elseif toast.variant == "warn" or toast.variant == "orange" or toast.variant == "warning" then
			icCol = pal.accentOrange
		elseif toast.variant == "info" or toast.variant == "blue" then
			icCol = pal.accentBlue
		end
		if icon.SetVertexColor then
			icon:SetVertexColor(icCol[1], icCol[2], icCol[3], icCol[4] or 1)
		end
	end

	function toast.ShowToast(arg1, arg2, arg3, arg4)
		local msg, variant, duration
		if arg1 == toast then
			msg, variant, duration = arg2, arg3, arg4
		else
			msg, variant, duration = arg1, arg2, arg3
		end
		toast.variant = variant or "success"
		textFs:SetText(tostring(msg or ""))
		local strW = (textFs.GetUnboundedStringWidth and textFs:GetUnboundedStringWidth())
			or (textFs.GetStringWidth and textFs:GetStringWidth())
			or (#(tostring(msg or "")) * 6)
		local pW = (parent and parent.GetWidth and parent:GetWidth()) or 560
		local maxW = math.max(240, math.min(560, math.floor(pW) - 32))
		frame:SetWidth(math.min(maxW, math.max(140, math.ceil(strW) + 52)))
		paint()
		frame:Show()
		token = token + 1
		local myToken = token
		local dur = duration or 2.6
		if frame.SetScript then frame:SetScript("OnUpdate", nil) end
		if dur > 0 then
			if C_Timer and type(C_Timer.After) == "function" then
				C_Timer.After(dur, function()
					if token == myToken then frame:Hide() end
				end)
			else
				local elapsed = 0
				frame:SetScript("OnUpdate", function(self, dt)
					elapsed = elapsed + (dt or 0)
					if elapsed >= dur then
						self:SetScript("OnUpdate", nil)
						if token == myToken then self:Hide() end
					end
				end)
			end
		end
	end

	if frame.HookScript then
		frame:HookScript("OnHide", function(self)
			if self.SetScript then self:SetScript("OnUpdate", nil) end
		end)
	elseif frame.SetScript then
		frame:SetScript("OnHide", function(self)
			self:SetScript("OnUpdate", nil)
		end)
	end

	paint()
	Theme.RegisterWidget(toast, paint, frame)
	return toast
end

---------------------------------------------------------------------------------------------------
-- Browser-Style Top Tabs (Updated to Apple HIG Palette)

local function openBottom(rr, anchor, c)
	c = c or 16
	local p = rr.pieces
	p[3]:Hide(); p[4]:Hide(); p[6]:Hide()
	rr.pieces = { p[1], p[2], p[5], p[7], p[8], p[9] }
	p[7]:ClearAllPoints(); p[7]:SetPoint("TOPLEFT", p[1], "BOTTOMLEFT"); p[7]:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", c, 0)
	p[8]:ClearAllPoints(); p[8]:SetPoint("TOPRIGHT", p[2], "BOTTOMRIGHT"); p[8]:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", -c, 0)
	if p[9] then
		p[9]:ClearAllPoints()
		p[9]:SetPoint("TOPLEFT", p[1], "BOTTOMRIGHT")
		p[9]:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -c, 0)
	end
	return rr
end

function Theme.CreateBrowserTab(parent, text, w, h, iconID)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w or 110, (h or 29) + 1)
	if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end

	local inner = CreateFrame("Frame", nil, b)
	inner:SetPoint("TOPLEFT", 0, 0)
	inner:SetPoint("BOTTOMRIGHT", 0, 1)

	local plateOff = openBottom(Theme.RoundRect(b, inner, "BACKGROUND", 0, 16, 0, 1, 1, 1, 0, Theme.ASSETS.glass_r8_fill), inner)
	local edgeOff  = openBottom(Theme.RoundRect(b, inner, "BORDER", 0, 16, 0, 1, 1, 1, 0.1, Theme.ASSETS.glass_r8_stroke), inner)
	local plateOn  = openBottom(Theme.RoundRect(b, b, "BACKGROUND", 1, 16, 0, 1, 1, 1, 0.14, Theme.ASSETS.glass_r8_fill), b)
	local edgeOn   = openBottom(Theme.RoundRect(b, b, "BORDER", 2, 16, 0, 1, 1, 1, 0.25, Theme.ASSETS.glass_r8_stroke), b)
	local hov      = openBottom(Theme.RoundRect(b, inner, "HIGHLIGHT", 0, 16, 0, 1, 1, 1, 0.06, Theme.ASSETS.glass_r8_fill), inner)

	local label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	Theme.ApplyFont(label, 12, "regular")
	label:SetWordWrap(false)
	label:SetText(text or "")

	if iconID then
		local ic = b:CreateTexture(nil, "OVERLAY")
		ic:SetSize(15, 15)
		ic:SetTexture(iconID)
		if ic.SetTexCoord then ic:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
		b.glyph = ic
	end

	local function place(dx, dy)
		label:ClearAllPoints()
		if b.glyph then
			local strW = label.GetStringWidth and label:GetStringWidth() or 60
			local tw = 15 + 5 + strW
			b.glyph:ClearAllPoints()
			b.glyph:SetPoint("LEFT", b, "CENTER", -tw * 0.5 + dx, dy + 1)
			label:SetPoint("LEFT", b.glyph, "RIGHT", 5, 0)
		else
			label:SetPoint("CENTER", dx, dy + 1)
		end
	end
	place(0, 0)

	b._label = label
	local isActive = false
	local function paint()
		local pal = Theme.GetActivePalette()
		plateOff:SetColor(pal.pillTrack)
		edgeOff:SetColor(pal.border)
		plateOn:SetColor(pal.navActiveBg)
		edgeOn:SetColor(pal.borderStrong)
		hov:SetColor(pal.glassHover)
		plateOff:SetShown(not isActive); edgeOff:SetShown(not isActive)
		plateOn:SetShown(isActive); edgeOn:SetShown(isActive)
		local tc = isActive and pal.tabTextOn or pal.tabText
		if label.SetTextColor then label:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1) end
		if b.glyph and b.glyph.SetAlpha then
			b.glyph:SetAlpha(isActive and 1.0 or 0.82)
		end
	end

	local origSetText = b.SetText
	function b:SetText(t)
		if origSetText then origSetText(self, t) end
		label:SetText(t or "")
		place(0, 0)
	end
	function b:SetActive(on)
		isActive = on and true or false
		paint()
	end
	b:SetActive(false)
	b:SetScript("OnMouseDown", function() place(1, -1) end)
	b:SetScript("OnMouseUp", function() place(0, 0) end)
	b:SetScript("OnLeave", function() place(0, 0) end)
	b:SetScript("OnHide", function() place(0, 0) end)
	Theme.RegisterWidget(b, paint)
	return b
end

---------------------------------------------------------------------------------------------------
-- Modern Glass Popup Dropdown Menu (Shared Singleton, Click-Outside Dismissal)

local ddMenu, ddCatcher
function Theme.OpenDropDown(owner, options, currentKey, onPick, minWidth, ddOpts)
	local function isReadableVal(v)
		if type(_G.issecretvalue) == "function" then
			local ok, sec = pcall(_G.issecretvalue, v)
			if not ok or sec then return false end
		end
		if type(v) == "table" and type(_G.issecrettable) == "function" then
			local ok, sec = pcall(_G.issecrettable, v)
			if not ok or sec then return false end
		end
		return true
	end
	ddOpts = (isReadableVal(ddOpts) and type(ddOpts) == "table") and ddOpts or {}
	if not ddMenu then
		ddCatcher = CreateFrame("Button", nil, UIParent)
		ddCatcher:SetAllPoints(UIParent)
		ddCatcher:SetFrameStrata("FULLSCREEN_DIALOG")
		ddCatcher:SetFrameLevel(1)
		ddCatcher:RegisterForClicks("AnyUp")
		ddCatcher:Hide()

		ddMenu = CreateFrame("Frame", nil, UIParent)
		Theme._dropDownMenu = ddMenu
		ddMenu:SetFrameStrata("FULLSCREEN_DIALOG")
		ddMenu:SetFrameLevel(25)
		ddMenu:EnableMouse(true)
		if ddMenu.SetClampedToScreen then ddMenu:SetClampedToScreen(true) end
		ddMenu:Hide()
		ddMenu._appleBg = Theme.NineApple(ddMenu, "glass_r12", "toolbarBg", "borderStrong", { noRegister = true })
		ddMenu.rows = {}

		ddCatcher:SetScript("OnClick", function() ddMenu:Hide() end)
		local function ddInCombat()
			if type(_G.InCombatLockdown) ~= "function" then return false end
			local ok, val = pcall(_G.InCombatLockdown)
			return (not ok) or (not isReadableVal(val)) or val == true
		end
		local function ddEnableEsc()
			if ddInCombat() then return end
			ddMenu._pendingEscDisable = false
			ddMenu._pendingEscPreserve = false
			ddMenu._escConsumed = false
			if ddMenu.SetPropagateKeyboardInput then pcall(ddMenu.SetPropagateKeyboardInput, ddMenu, true) end
			if ddMenu.EnableKeyboard then pcall(ddMenu.EnableKeyboard, ddMenu, true) end
		end
		local function ddDisableEsc(preserveConsume)
			if ddInCombat() then
				ddMenu._pendingEscDisable = true
				ddMenu._pendingEscPreserve = (preserveConsume == true)
				return
			end
			ddMenu._pendingEscDisable = false
			ddMenu._pendingEscPreserve = false
			if ddMenu.EnableKeyboard then pcall(ddMenu.EnableKeyboard, ddMenu, false) end
			if not preserveConsume and ddMenu.SetPropagateKeyboardInput then
				pcall(ddMenu.SetPropagateKeyboardInput, ddMenu, true)
			end
		end
		if ddMenu.RegisterEvent then
			pcall(ddMenu.RegisterEvent, ddMenu, "PLAYER_REGEN_DISABLED")
			pcall(ddMenu.RegisterEvent, ddMenu, "PLAYER_REGEN_ENABLED")
		end
		ddMenu:SetScript("OnEvent", function(self, ev)
			if ev == "PLAYER_REGEN_DISABLED" then
				if ddInCombat() then
					self._pendingEscDisable = true
					self._pendingEscPreserve = false
				else
					if self.EnableKeyboard then pcall(self.EnableKeyboard, self, false) end
					if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, true) end
					self._pendingEscDisable = false
					self._pendingEscPreserve = false
				end
			elseif ev == "PLAYER_REGEN_ENABLED" then
				if self._pendingEscDisable then
					ddDisableEsc(self._pendingEscPreserve)
				elseif self:IsShown() then
					ddEnableEsc()
				end
			end
		end)
		ddMenu:SetScript("OnKeyDown", function(self, key)
			if not isReadableVal(key) or type(key) ~= "string" then return end
			local isEsc = (key == "ESCAPE")
			if not ddInCombat() and self.SetPropagateKeyboardInput then
				pcall(self.SetPropagateKeyboardInput, self, not isEsc)
			end
			if isEsc then
				self._escConsumed = true
				self:Hide()
			end
		end)
		ddMenu:SetScript("OnShow", function()
			ddEnableEsc()
		end)
		ddMenu:SetScript("OnHide", function()
			local consumed = (ddMenu._escConsumed == true)
			ddMenu._escConsumed = false
			ddMenu.owner = nil
			ddDisableEsc(consumed)
			Theme.StopAnimation(ddMenu)
			if ddMenu.SetAlpha then ddMenu:SetAlpha(1) end
			ddCatcher:Hide()
		end)
	end

	if ddMenu:IsShown() and ddMenu.owner == owner then
		ddMenu:Hide()
		return
	end
	if (not isReadableVal(options)) or type(options) ~= "table" or #options == 0 then
		ddMenu:Hide()
		return
	end

	local function isOptSelected(opt)
		if (not isReadableVal(opt)) or type(opt) ~= "table" then return false end
		local okKey = isReadableVal(opt.key) and opt.key or nil
		if type(ddOpts.isSelected) == "function" then
			return ddOpts.isSelected(okKey, opt) == true
		elseif isReadableVal(opt.checked) and type(opt.checked) == "function" then
			return opt.checked(opt) == true
		elseif isReadableVal(opt.checked) and opt.checked ~= nil then
			return opt.checked == true
		end
		return isReadableVal(currentKey) and okKey == currentKey
	end

	local function syncRowStates()
		local pal = Theme.GetActivePalette()
		local selCol = pal.accentBlue
		local txtCol = pal.text
		for idx, o in ipairs(ddMenu.options or {}) do
			local row = ddMenu.rows[idx]
			if row then
				local sel = isOptSelected(o)
				row.check:SetShown(sel)
				if row.check.SetVertexColor then
					row.check:SetVertexColor(selCol[1], selCol[2], selCol[3], 1)
				end
				if row.text.SetTextColor then
					local tc = sel and selCol or txtCol
					row.text:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
				end
				if row.hl and row.hl.SetColorTexture then
					row.hl:SetColorTexture(selCol[1], selCol[2], selCol[3], 0.16)
				end
			end
		end
	end

	local minW = (isReadableVal(minWidth) and tonumber(minWidth)) or 176
	local w = math.max(minW, (owner and owner.GetWidth and owner:GetWidth()) or 176)
	for _, r in ipairs(ddMenu.rows) do r:Hide() end

	for i, opt in ipairs(options or {}) do
		local validOpt = (isReadableVal(opt) and type(opt) == "table") and opt or {}
		local r = ddMenu.rows[i]
		if not r then
			r = CreateFrame("Button", nil, ddMenu)
			r:SetHeight(24)
			local hi = r:CreateTexture(nil, "HIGHLIGHT")
			hi:SetAllPoints()
			r.hl = hi
			r.check = r:CreateTexture(nil, "OVERLAY")
			r.check:SetSize(12, 12)
			r.check:SetPoint("LEFT", 8, 0)
			setTex(r.check, Theme.ASSETS.icon_check)
			r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			Theme.ApplyFont(r.text, 12, "regular")
			r.text:SetPoint("LEFT", 26, 0)
			r.text:SetPoint("RIGHT", -10, 0)
			r.text:SetJustifyH("LEFT")
			r.text:SetWordWrap(false)
			ddMenu.rows[i] = r
		end
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 24)
		local rawLbl = validOpt.label
		local rawKey = validOpt.key
		local lblText = (isReadableVal(rawLbl) and rawLbl ~= nil and tostring(rawLbl))
			or (isReadableVal(rawKey) and rawKey ~= nil and tostring(rawKey))
			or ""
		r.text:SetText(lblText)
		local need = ((r.text.GetUnboundedStringWidth and tonumber(r.text:GetUnboundedStringWidth()))
			or (r.text.GetStringWidth and tonumber(r.text:GetStringWidth())) or 120) + 42
		if need > w then w = math.ceil(need) end
		local pickedKey, pickedIdx = (isReadableVal(rawKey) and rawKey or nil), i
		r:SetScript("OnClick", function()
			local keepOpen = (ddOpts.multiSelect == true or validOpt.keepOpen == true) and (validOpt.closeOnPick ~= true)
			if not keepOpen then
				ddMenu:Hide()
			end
			if onPick then onPick(pickedKey, pickedIdx, validOpt) end
			if keepOpen and ddMenu:IsShown() then
				syncRowStates()
			end
		end)
		r:Show()
	end
	ddMenu.options = options
	syncRowStates()

	for i = 1, #(options or {}) do
		ddMenu.rows[i]:SetWidth(w - 12)
	end
	ddMenu:SetSize(w, #options * 24 + 12)
	ddMenu:ClearAllPoints()
	if owner then
		ddMenu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -4)
	else
		ddMenu:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
	ddMenu.owner = owner
	if isReadableVal(owner) and type(owner) == "table" and not owner._mmDdHideHooked then
		local function onOwnerHide()
			if ddMenu and ddMenu:IsShown() and ddMenu.owner == owner then
				ddMenu:Hide()
			end
		end
		if type(owner.HookScript) == "function" then
			owner._mmDdHideHooked = true
			pcall(owner.HookScript, owner, "OnHide", onOwnerHide)
		elseif type(owner.SetScript) == "function" then
			owner._mmDdHideHooked = true
			local prevHide = owner.GetScript and owner:GetScript("OnHide") or nil
			if type(prevHide) == "function" then
				pcall(owner.SetScript, owner, "OnHide", function(...)
					prevHide(...)
					onOwnerHide(...)
				end)
			else
				pcall(owner.SetScript, owner, "OnHide", onOwnerHide)
			end
		end
	end
	if ddMenu._appleBg then
		local pal = Theme.GetActivePalette()
		if Theme.IsCustomSkin() then
			local bg = pal.cardBg or pal.toolbarBg
			local fb = pal.frameBorder or pal.borderStrong
			ddMenu._appleBg:SetFill(bg[1], bg[2], bg[3], 0.97)
			ddMenu._appleBg:SetStroke(fb[1], fb[2], fb[3], 0.90)
		else
			ddMenu._appleBg:UpdateTheme()
		end
	end
	ddCatcher:Show()
	if ddMenu.SetAlpha then ddMenu:SetAlpha(0) end
	ddMenu:Show()
	Theme.Animate(ddMenu, 0.11, { 0, 1 }, function(alpha)
		if ddMenu.SetAlpha then ddMenu:SetAlpha(alpha) end
	end, "easeOut")
	Theme.RegisterWidget(ddMenu, function()
		if ddMenu._appleBg then
			local pal = Theme.GetActivePalette()
			if Theme.IsCustomSkin() then
				local bg = pal.cardBg or pal.toolbarBg
				local fb = pal.frameBorder or pal.borderStrong
				ddMenu._appleBg:SetFill(bg[1], bg[2], bg[3], 0.97)
				ddMenu._appleBg:SetStroke(fb[1], fb[2], fb[3], 0.90)
			else
				ddMenu._appleBg:UpdateTheme()
			end
		end
		if ddMenu:IsShown() then syncRowStates() end
	end)
end

function Theme.GetDropDownMenu()
	return ddMenu
end

function Theme.IsMouseOverDropDown()
	local function over(f)
		if not (f and f.IsShown and f:IsShown()) then return false end
		if f.IsMouseOver then
			local ok, hit = pcall(f.IsMouseOver, f)
			if ok and hit then return true end
		end
		return false
	end
	if ddMenu and ddMenu:IsShown() then
		if over(ddMenu) or over(ddMenu._appleBg) then return true end
		local rows = ddMenu.rows
		if rows then
			for i = 1, #rows do
				if over(rows[i]) then return true end
			end
		end
	end
	if over(_G.DropDownList1) or over(_G.DropDownList2) then return true end
	return false
end

function Theme.CloseDropDown()
	if ddMenu then ddMenu:Hide() end
end

---------------------------------------------------------------------------------------------------
-- Warcraft Frame Chrome (rails, corners, crest, banners) for the 5 Warcraft skins

-- Native tile sizes (px) of the painted .blp/.tga art and the on-screen dimensions (UI units) per skin.
--   railH / railV : { texW, texH, thick, nativeAspect } on-screen thickness & aspect of rail strip
--   outH / outV   : how far the top+bottom / left+right rails overhang the panel edge
--   railInset     : distance from panel edges where horizontal & vertical rails begin (behind corners)
--   inset         : { left, top, right, bottom } the shell content keeps clear of the chrome
--   corner / cornerOut : { w, h } corner ornament size and { outX, outY } overhang
--   crest         : { w, h, up, vMax } on-screen crest size, rise above panel top, and normalized [0..1] vertical UV crop (resolution-independent for 256x128 / 512x256 crest.blp)
local SKIN_ART = {
	human = {
		railH = { 512, 128, 36, 10.9859 }, railV = { 64, 512, 22, 8.8243 }, outH = 21, outV = 14,
		railInset = 64, inset = { 14, 14, 14, 14 }, corner = { 88, 88 }, cornerOut = { 18, 18 },
		crest = { 266, 98, 79, 0.8125 }, banner = { 128, 256, 54, 88, 181, 75 },
	},
	night_elf = {
		railH = { 512, 64, 34, 6.5581 }, railV = { 64, 512, 34, 6.5581 }, outH = 14, outV = 14,
		railInset = 56, inset = { 16, 16, 16, 16 }, corner = { 124, 129 }, cornerOut = { 25, 25 },
		crest = { 249, 100, 73, 0.800781 },
	},
	orc = {
		railH = { 512, 128, 40, 3.7727 }, railV = { 128, 512, 40, 3.7727 }, outH = 19, outV = 19,
		railInset = 26, inset = { 16, 16, 16, 16 }, corner = { 120, 126 }, cornerOut = { 23, 22 },
		crest = { 290, 99, 65, 0.683594 },
	},
	undead = {
		railH = { 512, 64, 26, 8.5000 }, railV = { 64, 512, 26, 8.5000 }, outH = 6, outV = 6,
		railInset = 28, inset = { 16, 16, 16, 16 }, corner = { 196, 199 }, cornerOut = { 20, 19 },
		crest = { 268, 102, 76, 0.757812 },
	},
	goblin = {
		railH = { 256, 128, 22, 1.9718 }, railV = { 128, 256, 22, 1.9718 }, outH = 0, outV = 0,
		railInset = 14, inset = { 20, 20, 20, 20 }, corner = { 128, 125 }, cornerOut = { 4, 4 },
		crest = { 246, 106, 80, 0.863281 },
	},
}
Theme.SKIN_ART = SKIN_ART

-- Content inset (left, top, right, bottom) a Warcraft skin keeps clear for its frame; zeros on Standard.
function Theme.GetSkinInset(skinKey)
	local art = SKIN_ART[skinKey or currentSkin]
	if not art then return 0, 0, 0, 0 end
	return art.inset[1], art.inset[2], art.inset[3], art.inset[4]
end

local MAX_RAIL_TILES = 96

local function skinTex(skin, name)
	return Theme.GetSkinAsset(skin, name)
end

-- Fills `pool` with exactly the tiles needed to cover `span` px with tiles of `tileLen` px; the final
-- tile is cropped with SetTexCoord (never stretched) so the art stays razor sharp from 1320 to 3840 px.
do
	local CHROME_EDGES = { "top", "bottom", "left", "right" }
	local CHROME_CORNER_KEYS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
	local CHROME_BANNERS = { "bannerL", "bannerR" }

	local function placeCorner(ct, panel, cornerArt, cw, ch, key, x, y, l, r, t, b)
		local tex = ct[key]
		tex:SetTexture(cornerArt)
		tex:ClearAllPoints()
		tex:SetPoint(key, panel, key, x, y)
		tex:SetSize(cw, ch)
		tex:SetTexCoord(l, r, t, b)
		tex:SetShown(true)
	end

	local function layoutTilePool(owner, panel, pool, span, tileLen, thick, texPath, horizontal, flip, anchorPoint, baseX, baseY, stepX, stepY)
		local count = 0
		if span > 0 and tileLen > 0 then count = math.min(MAX_RAIL_TILES, math.ceil(span / tileLen - 0.001)) end
		for i = 1, count do
			local tex = pool[i]
			if not tex then
				tex = owner:CreateTexture(nil, "OVERLAY", nil, 1)
				pool[i] = tex
			end
			tex:SetTexture(texPath)
			local off = (i - 1) * tileLen
			local len = math.min(tileLen, span - off)
			local frac = len / tileLen
			tex:ClearAllPoints()
			tex:SetPoint(anchorPoint, panel, anchorPoint, baseX + off * stepX, baseY + off * stepY)
			if horizontal then
				tex:SetSize(len, thick)
				if flip then tex:SetTexCoord(0, frac, 1, 0) else tex:SetTexCoord(0, frac, 0, 1) end
			else
				tex:SetSize(thick, len)
				if flip then tex:SetTexCoord(1, 0, 0, frac) else tex:SetTexCoord(0, 1, 0, frac) end
			end
			tex:Show()
		end
		for i = count + 1, #pool do pool[i]:Hide() end
		return count
	end

	function Theme.CreateWarcraftFrameChrome(panel)
		local f = CreateFrame("Frame", nil, panel)
		f:SetAllPoints(panel)
		if panel.GetFrameLevel and f.SetFrameLevel then f:SetFrameLevel(panel:GetFrameLevel() + 22) end
		if f.EnableMouse then f:EnableMouse(false) end

		local chrome = {
			frame = f,
			pools = { top = {}, bottom = {}, left = {}, right = {} },
			shell = {}, shellInner = {}, corners = {},
		}

		-- Dark base so the painted shell never lets the game world through.
		chrome.base = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
		chrome.base:SetAllPoints(panel)

		-- Outer metallic shell (2px) + inner dark bevel (1px) on the four panel edges.
		local function edge(list, layer, sub, e)
			local t = f:CreateTexture(nil, layer, nil, sub)
			list[e] = t
			return t
		end
		for i = 1, #CHROME_EDGES do
			local e = CHROME_EDGES[i]
			edge(chrome.shell, "OVERLAY", 0, e)
			edge(chrome.shellInner, "OVERLAY", 0, e)
		end

		for i = 1, #CHROME_CORNER_KEYS do
			local k = CHROME_CORNER_KEYS[i]
			chrome.corners[k] = f:CreateTexture(nil, "OVERLAY", nil, 3)
		end
		chrome.crest = f:CreateTexture(nil, "OVERLAY", nil, 5)
		chrome.bannerL = f:CreateTexture(nil, "OVERLAY", nil, 0)
		chrome.bannerR = f:CreateTexture(nil, "OVERLAY", nil, 0)

		local function allHide()
			f:Hide()
			chrome.base:Hide()
		end

		function chrome:Layout()
			local skin = currentSkin
			local art = SKIN_ART[skin]
			if not art or panel._mmCompactBackdrop then allHide(); return end
			local minimized = panel._mmMinimized == true
			if minimized then
				-- Minimized HUD draws its own rounded skin plate (UI_MinimizedBar); hide all square outer chrome.
				allHide()
				for i = 1, #CHROME_EDGES do
					local e = CHROME_EDGES[i]
					chrome.shell[e]:Hide()
					chrome.shellInner[e]:Hide()
					local pool = chrome.pools[e]
					for j = 1, #pool do pool[j]:Hide() end
				end
				for i = 1, #CHROME_CORNER_KEYS do
					chrome.corners[CHROME_CORNER_KEYS[i]]:Hide()
				end
				chrome.crest:Hide()
				chrome.bannerL:Hide()
				chrome.bannerR:Hide()
				return
			end
			f:Show()
			chrome.base:Show()
			local W = (panel.GetWidth and panel:GetWidth()) or 0
			local H = (panel.GetHeight and panel:GetHeight()) or 0
			if W <= 0 or H <= 0 then return end
			local compact = panel._mmCompactChrome == true

			-- Shell edges
			local s, si = chrome.shell, chrome.shellInner
			s.top:ClearAllPoints();    s.top:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0);       s.top:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0);       s.top:SetHeight(2)
			s.bottom:ClearAllPoints(); s.bottom:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0); s.bottom:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0); s.bottom:SetHeight(2)
			s.left:ClearAllPoints();   s.left:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0);      s.left:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0);   s.left:SetWidth(2)
			s.right:ClearAllPoints();  s.right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0);   s.right:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0); s.right:SetWidth(2)
			si.top:ClearAllPoints();    si.top:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -2);       si.top:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, -2);       si.top:SetHeight(1)
			si.bottom:ClearAllPoints(); si.bottom:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 2, 2); si.bottom:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -2, 2); si.bottom:SetHeight(1)
			si.left:ClearAllPoints();   si.left:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -2);      si.left:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 2, 2);   si.left:SetWidth(1)
			si.right:ClearAllPoints();  si.right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, -2);  si.right:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -2, 2); si.right:SetWidth(1)
			for i = 1, #CHROME_EDGES do
				local e = CHROME_EDGES[i]
				s[e]:SetShown(true); si[e]:SetShown(true)
			end

			-- Corners (OVERLAY sublevel 3, drawn OVER rail joints so corners overlap rails with zero gap)
			local cw = type(art.corner) == "table" and art.corner[1] or art.corner
			local ch = type(art.corner) == "table" and art.corner[2] or art.corner
			local cox = type(art.cornerOut) == "table" and art.cornerOut[1] or art.cornerOut
			local coy = type(art.cornerOut) == "table" and art.cornerOut[2] or art.cornerOut
			if compact then
				local cScale = math.min(1, 64 / math.max(1, cw))
				cw = math.max(36, math.floor(cw * cScale + 0.5))
				ch = math.max(36, math.floor(ch * cScale + 0.5))
				cox = math.min(cox, 2)
				coy = math.min(coy, 2)
			end
			local cornerArt = skinTex(skin, "corner")
			local ct = chrome.corners
			placeCorner(ct, panel, cornerArt, cw, ch, "TOPLEFT", -cox, coy, 0, 1, 0, 1)
			placeCorner(ct, panel, cornerArt, cw, ch, "TOPRIGHT", cox, coy, 1, 0, 0, 1)
			placeCorner(ct, panel, cornerArt, cw, ch, "BOTTOMLEFT", -cox, -coy, 0, 1, 1, 0)
			placeCorner(ct, panel, cornerArt, cw, ch, "BOTTOMRIGHT", cox, -coy, 1, 0, 1, 0)

			-- Rails (OVERLAY sublevel 1, BEHIND corners): tile segments using native asset aspect.
			local rh, rv = art.railH, art.railV
			local rhThick = compact and math.min(rh[3], 15) or rh[3]
			local rvThick = compact and math.min(rv[3], 15) or rv[3]
			local tileHW = rhThick * (rh[4] or (rh[1] / rh[2]))   -- on-screen width of one horizontal tile
			local tileVH = rvThick * (rv[4] or (rv[2] / rv[1]))   -- on-screen height of one vertical tile
			local railTex = skinTex(skin, "rail_h")
			local railVTex = skinTex(skin, "rail_v")
			local x0 = compact and math.min(art.railInset or 14, 10) or (art.railInset or (cw - cox))
			local spanX = math.max(0, W - 2 * x0)
			local outH = compact and math.min(art.outH or 0, 2) or (art.outH or 0)
			local outV = compact and math.min(art.outV or 0, 2) or (art.outV or 0)
			layoutTilePool(f, panel, chrome.pools.top, spanX, tileHW, rhThick, railTex, true, false, "TOPLEFT", x0, outH, 1, 0)
			layoutTilePool(f, panel, chrome.pools.bottom, spanX, tileHW, rhThick, railTex, true, true, "BOTTOMLEFT", x0, -outH, 1, 0)
			local y0 = compact and math.min(art.railInset or 14, 10) or (art.railInset or (ch - coy))
			local spanY = math.max(0, H - 2 * y0)
			layoutTilePool(f, panel, chrome.pools.left, spanY, tileVH, rvThick, railVTex, false, false, "TOPLEFT", -outV, -y0, 0, -1)
			layoutTilePool(f, panel, chrome.pools.right, spanY, tileVH, rvThick, railVTex, false, true, "TOPRIGHT", outV, -y0, 0, -1)

			-- Crest (centered, protruding above the top rail) + skin extras
			local hideCrest = (panel._mmHideCrest == true) or minimized
			if hideCrest then
				chrome.crest:Hide()
			else
				local cr = art.crest
				local crW, crH, crTop = cr[1], cr[2], cr[3]
				if compact then
					local crScale = math.min(1, 168 / math.max(1, crW))
					crW = math.floor(crW * crScale + 0.5)
					crH = math.floor(crH * crScale + 0.5)
					crTop = math.floor(crTop * crScale + 0.5)
				end
				chrome.crest:SetTexture(skinTex(skin, "crest"))
				chrome.crest:ClearAllPoints()
				chrome.crest:SetPoint("TOP", panel, "TOP", 0, crTop)
				chrome.crest:SetSize(crW, crH)
				chrome.crest:SetTexCoord(0, 1, 0, cr[4] or 1)
				chrome.crest:Show()
			end

			local bn = art.banner
			for i = 1, #CHROME_BANNERS do
				local side = CHROME_BANNERS[i]
				local t = chrome[side]
				if bn and not compact and not hideCrest and W > 760 then
					t:SetTexture(skinTex(skin, "banner"))
					t:ClearAllPoints()
					t:SetPoint("TOP", panel, "TOP", (side == "bannerL") and -bn[5] or bn[5], bn[6] + 6)
					t:SetSize(bn[3], bn[4])
					t:Show()
				else
					t:Hide()
				end
			end
		end

		function chrome:Paint(pal)
			pal = pal or Theme.GetActivePalette()
			if not pal.skin then return end
			local b, fb, fi = pal.winBg, pal.frameBorder, pal.frameInnerBorder
			chrome.base:SetColorTexture(b[1], b[2], b[3], 1)
			for i = 1, #CHROME_EDGES do
				local e = CHROME_EDGES[i]
				chrome.shell[e]:SetColorTexture(fb[1], fb[2], fb[3], fb[4] or 1)
				chrome.shellInner[e]:SetColorTexture(fi[1], fi[2], fi[3], fi[4] or 1)
			end
		end

		Theme.RegisterWidget(chrome, function(_, pal)
			if Theme.IsCustomSkin() then
				chrome:Paint(pal)
				chrome:Layout()
			else
				allHide()
			end
		end, panel)
		if panel.HookScript then
			panel:HookScript("OnSizeChanged", function()
				if Theme.IsCustomSkin() then chrome:Layout() end
			end)
			panel:HookScript("OnShow", function()
				if Theme.IsCustomSkin() then chrome:Layout() end
			end)
		end
		if Theme.IsCustomSkin() then
			chrome:Paint(); chrome:Layout()
		else
			allHide()
		end
		return chrome
	end
end

---------------------------------------------------------------------------------------------------
-- Main Window Liquid Glass Shell, Grips & Pixel Snapping

function Theme.DecorateMainWindow(panel, opts)
	opts = opts or {}
	local isFable = opts.fableShell == true

	-- Hide Blizzard template square/portrait borders
	for _, r in ipairs(panel.GetRegions and { panel:GetRegions() } or {}) do
		if r.GetObjectType and r:GetObjectType() == "Texture" and r.SetAlpha then r:SetAlpha(0) end
	end
	hideTemplateChrome(panel)
	if type(panel.TitleBg) == "table" and panel.TitleBg.SetAlpha then panel.TitleBg:SetAlpha(0) end
	if type(panel.TopTileStreaks) == "table" and panel.TopTileStreaks.SetAlpha then panel.TopTileStreaks:SetAlpha(0) end
	if type(panel.PortraitContainer) == "table" and panel.PortraitContainer.Hide then panel.PortraitContainer:Hide() end
	if type(panel.portrait) == "table" and panel.portrait.Hide then panel.portrait:Hide() end
	if type(panel.CloseButton) == "table" and panel.CloseButton.Hide then panel.CloseButton:Hide() end
	local tFs = panel.TitleText or (panel.TitleContainer and panel.TitleContainer.TitleText)
	if tFs and tFs.Hide then tFs:Hide() end
	if type(panel.TitleContainer) == "table" and panel.TitleContainer.Hide then panel.TitleContainer:Hide() end

	-- Soft macOS drop shadow behind outer 22px Liquid Glass frame
	local outerShadow = Theme.Nine(panel, panel, Theme.ASSETS.shadow_r22, 24, 16, "BACKGROUND", -8)
	outerShadow:SetColor(0, 0, 0, 0.45)
	panel._mmOuterShadow = outerShadow

	-- 22px outer Liquid Glass rounded frame (fableShell paints split sidebar/rightPane fills + single WindowFrame perimeter)
	local outerGlass = Theme.NineApple(panel, "glass_r22", "winBg", "windowEdge", { layer = "BACKGROUND", sub = -7, noSpecular = true, noRegister = true })
	if isFable then
		outerGlass:SetAlpha(0)
	end

	local deco = CreateFrame("Frame", nil, panel)
	deco:SetAllPoints(panel)
	if deco.EnableMouse then deco:EnableMouse(false) end
	if panel.GetFrameLevel and deco.SetFrameLevel then
		deco:SetFrameLevel(panel:GetFrameLevel() + 18)
	end
	Theme.WindowFrame(deco, panel)
	-- Warcraft skins: painted rails / corners / crest drawn over the shell (hidden on Standard).
	local warcraftChrome = isFable and Theme.CreateWarcraftFrameChrome(panel) or nil
	panel.warcraftChrome = warcraftChrome

	local crestBox, crestIcon, brandTitle, brandSub, closeBtn, gearBtn, kpiPill, kpiText, verFs
	if not isFable then
		crestBox = CreateFrame("Frame", nil, panel)
		crestBox:SetSize(44, 44)
		crestBox:SetPoint("TOPLEFT", 16, -13)
		Theme.Card(crestBox, crestBox, 10)
		crestIcon = crestBox:CreateTexture(nil, "ARTWORK")
		crestIcon:SetPoint("TOPLEFT", 3, -3)
		crestIcon:SetPoint("BOTTOMRIGHT", -3, 3)
		local crestTex = opts.icon or ns.ADDON_ICON or ns.CRATE_ICON
		if crestIcon.SetTexCoord then
			if crestTex == ns.ADDON_ICON or crestTex == ns.ADDON_ICON_SMALL then
				crestIcon:SetTexCoord(0, 1, 0, 1)
			else
				crestIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			end
		end
		crestIcon:SetTexture(crestTex)

		brandTitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
		brandTitle:SetPoint("TOPLEFT", 70, -15)
		Theme.ApplyFont(brandTitle, 20, "semibold")
		brandTitle:SetText(opts.title or "MerchantMaster")

		brandSub = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		brandSub:SetPoint("TOPLEFT", brandTitle, "BOTTOMLEFT", 1, -3)
		Theme.ApplyFont(brandSub, 10, "regular")
		brandSub:SetText(opts.subtitle or "WOW FOREVER  ·  FAVOR, WRITS & MARKET OPTIMIZER")

		closeBtn = Theme.CreatePlateButton(panel, "", 28, 24, { icon = Theme.ASSETS.icon_close, iconSize = 13, variant = "ghost", pill = true })
		closeBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -12)
		if panel.GetFrameLevel and closeBtn.SetFrameLevel then closeBtn:SetFrameLevel(panel:GetFrameLevel() + 25) end
		closeBtn:SetScript("OnClick", function() panel:Hide() end)
		local function hideWinTooltip()
			if GameTooltip_Hide then GameTooltip_Hide() elseif GameTooltip then GameTooltip:Hide() end
		end
		closeBtn:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(CLOSE or "Close")
			if Theme.LiftTooltip then Theme.LiftTooltip(GameTooltip) end
			GameTooltip:Show()
		end)
		closeBtn:SetScript("OnLeave", hideWinTooltip)

		gearBtn = Theme.CreatePlateButton(panel, "", 28, 24, { icon = Theme.ASSETS.icon_gear, iconSize = 14, variant = "ghost", pill = true })
		gearBtn:SetPoint("RIGHT", closeBtn, "LEFT", -5, 0)
		if panel.GetFrameLevel and gearBtn.SetFrameLevel then gearBtn:SetFrameLevel(panel:GetFrameLevel() + 25) end
		if opts.onSettings then gearBtn:SetScript("OnClick", opts.onSettings) end
		gearBtn:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(opts.settingsTitle or "MerchantMaster Settings", 1, 1, 1)
			GameTooltip:AddLine(opts.settingsDesc or "Open Options (Economy, Price Source, Mail/Bank/Alt Inventory & Minimap).", 0.85, 0.85, 0.88, true)
			if Theme.LiftTooltip then Theme.LiftTooltip(GameTooltip) end
			GameTooltip:Show()
		end)
		gearBtn:SetScript("OnLeave", hideWinTooltip)

		kpiPill = CreateFrame("Frame", nil, panel)
		kpiPill:SetSize(opts.kpiWidth or 330, 24)
		kpiPill:SetPoint("RIGHT", gearBtn, "LEFT", -8, 0)
		Theme.NineApple(kpiPill, "pill", "pillTrack", false, { noSpecular = true })
		kpiText = kpiPill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		kpiText:SetPoint("LEFT", 10, 0)
		kpiText:SetPoint("RIGHT", -10, 0)
		kpiText:SetJustifyH("CENTER")
		kpiText:SetWordWrap(false)
		Theme.ApplyFont(kpiText, 11, "regular")

		verFs = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		verFs:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -34, 4)
		Theme.ApplyFont(verFs, 10, "regular")
		local verLabel = opts.versionText
		if verLabel == nil then
			local v = tostring((ns.GetAddonVersion and ns.GetAddonVersion()) or "dev")
			local prefix = (v:sub(1, 1) == "v" or v:sub(1, 1) == "V") and "" or "v"
			verLabel = prefix .. v .. "  \194\183  /mm"
		end
		verFs:SetText(verLabel)
	else
		-- Preserve lightweight hidden crestIcon/kpiPill/kpiText refs for host compatibility
		kpiPill = CreateFrame("Frame", nil, panel)
		kpiPill:Hide()
		kpiText = kpiPill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		kpiText:Hide()
		crestIcon = kpiPill:CreateTexture(nil, "ARTWORK")
		crestIcon:SetTexture(opts.icon or ns.ADDON_ICON or ns.CRATE_ICON)
		crestIcon:Hide()
	end

	local resizeGrip
	local function paintChrome(_, pal)
		pal = pal or Theme.GetActivePalette()
		outerGlass:UpdateTheme()
		-- The split-pane shell paints its own panes; only the compact (bags) layout needs this backdrop.
		if isFable then outerGlass:SetAlpha((panel._mmCompactBackdrop and not panel._mmMinimized) and 1 or 0) end
		outerShadow:SetColor(0, 0, 0, (pal.mode == "light") and 0.28 or 0.50)
		if outerShadow.SetShown then outerShadow:SetShown(not panel._mmMinimized) end
		if brandTitle and brandTitle.SetTextColor then brandTitle:SetTextColor(pal.text[1], pal.text[2], pal.text[3], pal.text[4] or 1) end
		if brandSub and brandSub.SetTextColor then brandSub:SetTextColor(pal.textSecondary[1], pal.textSecondary[2], pal.textSecondary[3], pal.textSecondary[4] or 1) end
		if not isFable and kpiText and kpiText.SetTextColor then kpiText:SetTextColor(pal.text[1], pal.text[2], pal.text[3], pal.text[4] or 1) end
		if verFs and verFs.SetTextColor then verFs:SetTextColor(pal.textMuted[1], pal.textMuted[2], pal.textMuted[3], pal.textMuted[4] or 1) end
		if resizeGrip then
			local gc = pal.textSecondary or pal.textMuted
			if gc then
				local nt = resizeGrip.GetNormalTexture and resizeGrip:GetNormalTexture()
				if nt and nt.SetVertexColor then nt:SetVertexColor(gc[1], gc[2], gc[3], gc[4] or 1) end
				local ht = resizeGrip.GetHighlightTexture and resizeGrip:GetHighlightTexture()
				if ht and ht.SetVertexColor then ht:SetVertexColor(gc[1], gc[2], gc[3], 0.55) end
			end
			if isFable and resizeGrip.SetAlpha then
				resizeGrip:SetAlpha(resizeGrip._hovered and 0.95 or 0.45)
			end
		end
	end

	local function winDB()
		if opts.getWindowDB then return opts.getWindowDB() end
		if type(_G.MerchantMasterDB) ~= "table" then return {} end
		if type(_G.MerchantMasterDB.window) ~= "table" then _G.MerchantMasterDB.window = {} end
		return _G.MerchantMasterDB.window
	end

	local function snapToPixels()
		if not (panel.GetLeft and panel.GetTop and panel.GetEffectiveScale) then return end
		local left, top = panel:GetLeft(), panel:GetTop()
		local s = panel:GetEffectiveScale()
		if not left or not top or not s or s <= 0 then return end
		local pl, pt = math.floor(left * s + 0.5) / s, math.floor(top * s + 0.5) / s
		if math.abs(pl - left) > 0.001 or math.abs(pt - top) > 0.001 then
			panel:ClearAllPoints()
			panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pl, pt)
		end
	end

	resizeGrip = CreateFrame("Button", nil, panel)
	resizeGrip:SetSize(22, 22)
	resizeGrip:SetPoint("BOTTOMRIGHT", -4, 4)
	resizeGrip:SetFrameLevel(panel:GetFrameLevel() + 30)
	resizeGrip:SetNormalTexture(A_ROOT .. "grip_resize")
	resizeGrip:SetHighlightTexture(A_ROOT .. "grip_resize", "ADD")
	if isFable then
		resizeGrip._hovered = false
		if resizeGrip.SetAlpha then resizeGrip:SetAlpha(0.45) end
		local nt = resizeGrip.GetNormalTexture and resizeGrip:GetNormalTexture()
		if nt and nt.SetDesaturated then nt:SetDesaturated(true) end
		local ht = resizeGrip.GetHighlightTexture and resizeGrip:GetHighlightTexture()
		if ht and ht.SetDesaturated then ht:SetDesaturated(true) end
	end
	paintChrome(Theme.GetMode(), Theme.GetActivePalette())
	Theme.RegisterWidget(panel, paintChrome)
	local heightGrip = CreateFrame("Button", nil, panel)
	heightGrip:SetSize(130, 14)
	heightGrip:SetPoint("CENTER", panel, "BOTTOM", 0, 2)
	heightGrip:SetFrameLevel(panel:GetFrameLevel() + 25)
	local bar = heightGrip:CreateTexture(nil, "ARTWORK")
	bar:SetSize(64, 14); bar:SetPoint("CENTER"); setTex(bar, A_ROOT .. "grip_height")
	if isFable then
		if bar.SetAlpha then bar:SetAlpha(0) end
		bar:Hide()
	else
		if bar.SetAlpha then bar:SetAlpha(0.55) end
	end

	local window = ns.Window.Attach(panel, resizeGrip, heightGrip, {
		getWindowDB = winDB,
		onLayout = opts.onLayout,
		defaultW = opts.defaultW,
		defaultH = opts.defaultH,
		adaptiveLargeDefault = opts.adaptiveLargeDefault,
		comfortableZoom = opts.comfortableZoom,
		positionKey = opts.positionKey,
	})
	if isFable and resizeGrip.HookScript then
		resizeGrip:HookScript("OnEnter", function(self)
			self._hovered = true
			if self.SetAlpha then self:SetAlpha(0.95) end
		end)
		resizeGrip:HookScript("OnLeave", function(self)
			self._hovered = false
			if self.SetAlpha then self:SetAlpha(0.45) end
		end)
	end

	return {
		outerGlass  = outerGlass,
		outerShadow = outerShadow,
		deco        = deco,
		warcraftChrome = warcraftChrome,
		crestBox    = crestBox,
		crestIcon   = crestIcon,
		brandTitle  = brandTitle,
		brandSub    = brandSub,
		kpiPill     = kpiPill,
		kpiText     = kpiText,
		closeBtn    = closeBtn,
		gearBtn     = gearBtn,
		resizeGrip  = resizeGrip,
		heightGrip  = heightGrip,
		verFs       = verFs,
		snapToPixels = snapToPixels,
		window      = window,
	}
end

---------------------------------------------------------------------------------------------------
-- Shared Sub-Panel Switcher & Floating Modal Helpers

function Theme.CreateSubTabBar(parent, defs, onSelect)
	local bar = CreateFrame("Frame", nil, parent)
	local barH = 26
	bar:SetHeight(barH)
	local trackStd = Theme.NineApple(bar, "glass_r8", "pillTrack", false, { cornerSize = 6, noSpecular = true, noRegister = true })
	local trackSkin = Theme.NineApple(bar, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 6, noSpecular = true, noRegister = true })
	trackSkin:SetShown(false)

	local thumb = CreateFrame("Frame", nil, bar)
	if bar.GetFrameLevel and thumb.SetFrameLevel then
		thumb:SetFrameLevel(bar:GetFrameLevel() + 1)
	end
	thumb:Hide()
	local thumbStd = Theme.NineApple(thumb, "pill", "pillThumb", false, { noSpecular = true, noRegister = true })
	local thumbSkin = Theme.NineApple(thumb, "glass_r8", "pillThumb", "frameBorder", { cornerSize = 5, noSpecular = true, noRegister = true })
	thumbSkin:SetShown(false)

	bar.buttons = {}
	bar.trackStd = trackStd
	bar.trackSkin = trackSkin
	bar.thumb = thumb
	bar.thumbStd = thumbStd
	bar.thumbSkin = thumbSkin

	local ordered = {}
	local byKey = {}
	local thumbAnimKey = {}
	local thumbPos = { x = nil, w = nil }
	local thumbAnimating = false
	local x = 4
	local padX = 22
	for _, d in ipairs(defs or {}) do
		local initW = d.width or 118
		local b = Theme.CreatePlateButton(bar, d.label, initW, 20, { fontSize = Theme.TYPE_SCALE.body, variant = "ghost", pill = true, subTabManaged = true })
		if bar.GetFrameLevel and b.SetFrameLevel then
			b:SetFrameLevel(bar:GetFrameLevel() + 2)
		end
		local lbl = b._mmLabel or b.fs
		local strW = (lbl and lbl.GetStringWidth and lbl:GetStringWidth()) or (#(tostring(d.label or "")) * 6)
		local measuredW = math.ceil(strW) + padX
		local w = d.width and math.max(d.width, measuredW) or math.max(60, measuredW)
		b:SetWidth(w)
		b:SetPoint("LEFT", bar, "LEFT", x, 0)
		local bx = x
		local key = d.key
		b:SetScript("OnClick", function()
			if onSelect then onSelect(key) end
		end)
		if d.hint then
			hookOrSetScript(b, "OnEnter", function(self)
				if GameTooltip then
					GameTooltip:SetOwner(self, "ANCHOR_TOP")
					GameTooltip:AddLine(d.label, 1, 1, 1)
					GameTooltip:AddLine(d.hint, 0.85, 0.85, 0.88, true)
					if Theme.LiftTooltip then Theme.LiftTooltip(GameTooltip) end
					GameTooltip:Show()
				end
			end)
			hookOrSetScript(b, "OnLeave", function()
				if GameTooltip_Hide then GameTooltip_Hide() elseif GameTooltip then GameTooltip:Hide() end
			end)
		end
		bar.buttons[key] = b
		local entry = { key = key, button = b, x = bx, w = w }
		ordered[#ordered + 1] = entry
		byKey[key] = entry
		x = x + w + 4
	end
	bar:SetWidth(math.max(48, x))
	bar.rightStart = x + 6

	local function getButtonGeom(entry)
		if not entry then return 0, 0 end
		local btn = entry.button
		local w = (btn and btn.GetWidth and tonumber(btn:GetWidth())) or entry.w or 0
		if w <= 0 then w = entry.w or 0 end
		local bx = nil
		if btn and btn.GetPoint then
			local pt, rel, relPt, ox = btn:GetPoint(1)
			if rel == bar and (pt == "LEFT" or pt == "TOPLEFT" or pt == "BOTTOMLEFT")
				and (relPt == "LEFT" or relPt == "TOPLEFT" or relPt == "BOTTOMLEFT")
				and tonumber(ox) then
				bx = tonumber(ox)
			end
		end
		if bx == nil and btn and btn.GetLeft and bar.GetLeft then
			local bl, barL = tonumber(btn:GetLeft()), tonumber(bar:GetLeft())
			if bl and barL and (bl ~= 0 or barL ~= 0) then
				bx = bl - barL
			end
		end
		if bx == nil then bx = entry.x or 0 end
		return bx, w
	end

	local function snapThumb(entry)
		thumbAnimating = false
		if not entry or not entry.button then
			thumb:Hide()
			return
		end
		thumbPos.x, thumbPos.w = getButtonGeom(entry)
		if not isProtectedInCombat(thumb) then
			thumb:ClearAllPoints()
			thumb:SetPoint("TOPLEFT", entry.button, "TOPLEFT", 0, 0)
			thumb:SetPoint("BOTTOMRIGHT", entry.button, "BOTTOMRIGHT", 0, 0)
		end
		thumb:Show()
	end

	local function paintBar()
		local pal = Theme.GetActivePalette()
		local isCustom = Theme.IsCustomSkin()
		if isCustom then
			trackStd:SetShown(false)
			local fb = pal.frameBorder or pal.borderStrong
			local trFill = (Theme.GetSkin() == "goblin") and { 0.04, 0.11, 0.07, 0.94 } or { pal.cardAltBg[1], pal.cardAltBg[2], pal.cardAltBg[3], 0.94 }
			trackSkin:SetFill(trFill[1], trFill[2], trFill[3], trFill[4])
			trackSkin:SetStroke(fb[1], fb[2], fb[3], 0.85)
			trackSkin:SetShown(true)
			thumbStd:SetShown(false)
			thumbSkin:SetFill(pal.pillThumb[1], pal.pillThumb[2], pal.pillThumb[3], math.max(0.94, pal.pillThumb[4] or 0.96))
			thumbSkin:SetStroke(fb[1], fb[2], fb[3], 0.92)
			thumbSkin:SetShown(true)
		else
			trackSkin:SetShown(false)
			trackStd:SetFill(pal.pillTrack[1], pal.pillTrack[2], pal.pillTrack[3], pal.pillTrack[4] or 1)
			trackStd:SetShown(true)
			thumbSkin:SetShown(false)
			thumbStd:SetFill(pal.pillThumb[1], pal.pillThumb[2], pal.pillThumb[3], pal.pillThumb[4] or 1)
			thumbStd:SetShown(true)
		end
	end

	function bar:SetActiveKey(activeKey)
		local prevKey = self._activeKey
		self._activeKey = activeKey
		for k, btn in pairs(self.buttons) do
			btn:SetActive(k == activeKey)
		end
		local entry = byKey[activeKey]
		if not entry then
			thumbAnimating = false
			Theme.StopAnimation(thumbAnimKey)
			thumb:Hide()
			return
		end
		local targetX, targetW = getButtonGeom(entry)
		local prevEntry = prevKey and byKey[prevKey] or nil
		if prevEntry and not thumbAnimating then
			thumbPos.x, thumbPos.w = getButtonGeom(prevEntry)
		end
		local canAnimate = (prevKey ~= nil and prevKey ~= activeKey)
			and thumbPos.x ~= nil
			and thumbPos.w ~= nil
			and (not bar.IsVisible or bar:IsVisible())
			and not isProtectedInCombat(thumb)
		if canAnimate then
			local fromX, fromW = thumbPos.x, thumbPos.w
			thumbAnimating = true
			thumb:Show()
			Theme.Animate(thumbAnimKey, 0.13, nil, function(t)
				local cx = fromX + (targetX - fromX) * t
				local cw = fromW + (targetW - fromW) * t
				thumbPos.x, thumbPos.w = cx, cw
				if not isProtectedInCombat(thumb) then
					thumb:ClearAllPoints()
					thumb:SetPoint("TOPLEFT", bar, "TOPLEFT", cx, -3)
					thumb:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", cx, 3)
					thumb:SetWidth(math.max(1, cw))
				end
			end, "easeOut", function()
				snapThumb(entry)
			end)
		else
			thumbAnimating = false
			Theme.StopAnimation(thumbAnimKey)
			snapThumb(entry)
		end
	end

	if bar.SetFrameLevel then
		local origSetLvl = bar.SetFrameLevel
		bar.SetFrameLevel = function(self, lvl)
			origSetLvl(self, lvl)
			local base = tonumber(lvl) or (self.GetFrameLevel and self:GetFrameLevel()) or 1
			if thumb.SetFrameLevel and not isProtectedInCombat(thumb) then
				thumb:SetFrameLevel(base + 1)
			end
			for _, entry in ipairs(ordered) do
				if entry.button and entry.button.SetFrameLevel and not isProtectedInCombat(entry.button) then
					entry.button:SetFrameLevel(base + 2)
				end
			end
		end
	end
	hookOrSetScript(bar, "OnHide", function() Theme.StopAnimation(thumbAnimKey, true) end)
	paintBar()
	Theme.RegisterWidget(bar, paintBar)
	return bar
end

function Theme.CreateFloatingWindow(frameName, title, width, height, opts)
	opts = opts or {}
	local defaultW = width or 980
	local defaultH = height or 430
	local f = CreateFrame("Frame", frameName, UIParent)
	f:SetSize(defaultW, defaultH)
	local defaultCenterY = (opts.centerY ~= nil) and opts.centerY or (defaultH >= 600 and 0 or -40)
	f:SetPoint("CENTER", 0, defaultCenterY)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f._mmPositionKey = opts.positionKey
	f._mmCombatSafeDrag = (opts.combatSafeDrag == true)
	if opts.dontSaveLayout or opts.resizable or opts.positionKey then
		if f.SetDontSavePosition then f:SetDontSavePosition(true) end
		if f.SetUserPlaced then f:SetUserPlaced(false) end
	end
	local dragOpts = {
		canDrag = function(win)
			if type(opts.canDrag) == "function" then
				return opts.canDrag(win)
			end
			return true
		end,
		onDragStart = function(win)
			if type(opts.onDragStart) == "function" then
				opts.onDragStart(win)
			end
		end,
	}
	f._mmDragOpts = dragOpts
	f._mmCanDrag = dragOpts.canDrag
	f._mmOnDragStart = dragOpts.onDragStart
	local function startDrag()
		if f._mmCombatSafeDrag and _G.InCombatLockdown and _G.InCombatLockdown() then return end
		if dragOpts.canDrag(f) == false then return end
		dragOpts.onDragStart(f)
		if ns.Window and ns.Window.DetachToUIParent then ns.Window.DetachToUIParent(f) end
		if f.StartMoving then f:StartMoving() end
	end
	local function finishDrag()
		if f.StopMovingOrSizing then f:StopMovingOrSizing() end
		if opts.dontSaveLayout or opts.resizable or opts.positionKey then
			if f.SetUserPlaced then f:SetUserPlaced(false) end
		end
		local locked = (opts.positionKey and ns.Window and ns.Window.GetMode and ns.Window.GetMode(opts.positionKey, opts.defaultMode) == "lock")
		if not locked and opts.positionKey and ns.Window and ns.Window.SavePosition then
			ns.Window.SavePosition(f, opts.positionKey)
		end
		if opts.onDragStop then
			opts.onDragStop(f)
		end
		if opts.onMove then
			local pt, _, relPt, x, y = f:GetPoint(1)
			opts.onMove(pt, relPt, x, y)
		end
	end
	if ns.Window and ns.Window.MakeDragHandle then
		ns.Window.MakeDragHandle(f, f, finishDrag, dragOpts)
	else
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", startDrag)
		f:SetScript("OnDragStop", finishDrag)
	end
	f:Hide()
	if frameName and UISpecialFrames then
		tinsert(UISpecialFrames, frameName)
	end

	local shadow = Theme.Nine(f, f, Theme.ASSETS.shadow_r22, 24, 14, "BACKGROUND", -2)
	shadow:SetColor(0, 0, 0, 0.45)
	local appleGlass = Theme.NineApple(f, "glass_r16", "winBg", "borderStrong", { layer = "BACKGROUND", sub = 0, noRegister = true })

	local wantWarcraft = opts.warcraftChrome == true
	local compactChrome = opts.compactChrome == true
	local hideCrest = opts.hideCrest == true
	local useCartMedallion = opts.useCartMedallion == true
	local customTitleUpper = opts.customTitleUpper == true
	f._mmCompactChrome = compactChrome
	f._mmHideCrest = hideCrest
	f._mmUseCartMedallion = useCartMedallion
	f._mmBaseTitle = tostring(title or "Shopping List")
	local skinBaseBg, skinSurface, hdrSkinTile, hdrSkinBg, warcraftChrome
	if wantWarcraft then
		skinBaseBg = f:CreateTexture(nil, "BACKGROUND", nil, -7)
		skinBaseBg:Hide()
		f.skinBaseBg = skinBaseBg
		skinSurface = f:CreateTexture(nil, "BACKGROUND", nil, -6)
		skinSurface:Hide()
		f.skinSurface = skinSurface
		warcraftChrome = Theme.CreateWarcraftFrameChrome(f)
		f.warcraftChrome = warcraftChrome
	end

	local hdr = CreateFrame("Frame", nil, f)
	hdr:SetPoint("TOPLEFT", 2, -2)
	hdr:SetPoint("TOPRIGHT", -2, -2)
	hdr:SetHeight(opts.headerHeight or (compactChrome and 38 or 42))
	if ns.Window and ns.Window.MakeDragHandle then
		ns.Window.MakeDragHandle(hdr, f, finishDrag, dragOpts)
	else
		if hdr.EnableMouse then hdr:EnableMouse(true) end
		if hdr.RegisterForDrag then hdr:RegisterForDrag("LeftButton") end
		if hdr.SetScript then
			hdr:SetScript("OnDragStart", startDrag)
			hdr:SetScript("OnDragStop", finishDrag)
		end
	end
	local function syncHdrTileCoords(fallbackW, fallbackH)
		if not (hdrSkinTile and wantWarcraft and Theme.IsCustomSkin()) then return end
		local w = (hdr.GetWidth and hdr:GetWidth()) or 0
		local h = (hdr.GetHeight and hdr:GetHeight()) or 0
		if w <= 1 then w = fallbackW or defaultW end
		if h <= 1 then h = fallbackH or (opts.headerHeight or 44) end
		if hdrSkinTile.SetHorizTile then hdrSkinTile:SetHorizTile(false) end
		if hdrSkinTile.SetVertTile then hdrSkinTile:SetVertTile(false) end
		if hdrSkinTile.SetTexCoord then hdrSkinTile:SetTexCoord(0, w / 210, 0, h / 210) end
	end
	if wantWarcraft then
		hdrSkinTile = hdr:CreateTexture(nil, "BACKGROUND", nil, -2)
		hdrSkinTile:SetAllPoints(hdr)
		hdrSkinTile:Hide()
		f.hdrSkinTile = hdrSkinTile
		hdrSkinBg = hdr:CreateTexture(nil, "BACKGROUND", nil, -1)
		hdrSkinBg:SetAllPoints(hdr)
		hdrSkinBg:Hide()
		f.hdrSkinBg = hdrSkinBg
		if hdr.HookScript then
			hdr:HookScript("OnSizeChanged", function() syncHdrTileCoords() end)
		end
	end
	local hdrLine = hdr:CreateTexture(nil, "BORDER")
	hdrLine:SetPoint("BOTTOMLEFT", 12, 0)
	hdrLine:SetPoint("BOTTOMRIGHT", -12, 0)
	hdrLine:SetHeight(1)

	local hdrPortraitWrap, hdrPortraitSocket, hdrPortraitImg, hdrSubFs
	if opts.showPortrait or useCartMedallion then
		hdrPortraitWrap = CreateFrame("Frame", nil, hdr)
		hdrPortraitWrap:SetSize(34, 34)
		hdrPortraitWrap:SetPoint("LEFT", hdr, "LEFT", 36, 0)
		hdrPortraitSocket = hdrPortraitWrap:CreateTexture(nil, "BORDER")
		hdrPortraitSocket:SetAllPoints(hdrPortraitWrap)
		hdrPortraitImg = hdrPortraitWrap:CreateTexture(nil, "ARTWORK")
		hdrPortraitImg:SetPoint("TOPLEFT", 4, -4)
		hdrPortraitImg:SetPoint("BOTTOMRIGHT", -4, 4)
		if hdrPortraitImg.SetTexCoord then hdrPortraitImg:SetTexCoord(0.06, 0.94, 0.06, 0.94) end
		hdrPortraitWrap:Hide()
		f.hdrPortraitWrap = hdrPortraitWrap
		f.hdrPortraitSocket = hdrPortraitSocket
		f.hdrPortraitImg = hdrPortraitImg

		hdrSubFs = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hdrSubFs:SetJustifyH("LEFT")
		hdrSubFs:SetWordWrap(false)
		Theme.ApplyFont(hdrSubFs, 10, "semibold")
		f.hdrSubFs = hdrSubFs
	end

	local titleFs = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	titleFs:SetPoint("LEFT", 16, 0)
	titleFs:SetJustifyH("LEFT")
	Theme.ApplyFont(titleFs, 14, "semibold")
	titleFs:SetText(tostring(title or "Shopping List"))
	f.titleFs = titleFs

	local closeBtn = Theme.CreatePlateButton(hdr, "", 26, 26, { icon = Theme.ASSETS.icon_close, iconSize = 11, variant = "ghost", pill = false })
	closeBtn:SetPoint("RIGHT", -10, 0)
	closeBtn:SetScript("OnClick", function() f:Hide() end)
	local closeSkinFrame = Theme.NineApple(closeBtn, "glass_r8", { 0.28, 0.05, 0.09, 0.94 }, { 0.78, 0.56, 0.20, 0.88 }, { layer = "BACKGROUND", sub = 2, cornerSize = 8, noSpecular = true, noRegister = true })
	closeSkinFrame:SetShown(false)
	closeBtn._skinFrame = closeSkinFrame
	titleFs:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
	titleFs:SetWordWrap(false)
	f.closeBtn = closeBtn
	f.header = hdr

	local body = CreateFrame("Frame", nil, f)
	body:SetPoint("TOPLEFT", 12, -48)
	body:SetPoint("BOTTOMRIGHT", -12, 12)
	f.body = body

	local resizeGrip, resizeSizePill
	local function paintResizeGrip(pal, isCustom)
		if not resizeGrip then return end
		pal = pal or Theme.GetActivePalette()
		local isLight = pal and pal.mode == "light"
		local hovered = resizeGrip._hovered == true or resizeGrip._resizing == true
		if f.GetFrameLevel and resizeGrip.SetFrameLevel then
			local targetLvl = f:GetFrameLevel() + 35
			resizeGrip._mmFrameLevel = targetLvl
			resizeGrip:SetFrameLevel(targetLvl)
		end
		if resizeSizePill and f.GetFrameLevel and resizeSizePill.SetFrameLevel then
			resizeSizePill:SetFrameLevel(f:GetFrameLevel() + 36)
		end
		resizeGrip:ClearAllPoints()
		if isCustom then
			resizeGrip:SetSize(26, 26)
			local gOff = compactChrome and 4 or 6
			resizeGrip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -gOff, gOff)
		else
			resizeGrip:SetSize(24, 24)
			resizeGrip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
		end
		if resizeGrip.plate then
			local bg = isCustom and { 0.08, 0.05, 0.04, hovered and 0.96 or 0.90 }
				or (isLight and { 0.90, 0.91, 0.94, hovered and 0.96 or 0.86 } or { 0.14, 0.16, 0.20, hovered and 0.96 or 0.86 })
			local bd = isCustom and (pal.gold or pal.frameBorder or { 0.95, 0.78, 0.34, 1 })
				or (isLight and (pal.borderStrong or { 0.42, 0.46, 0.54, 0.85 }) or (pal.borderStrong or { 0.62, 0.68, 0.78, 0.85 }))
			resizeGrip.plate:SetFill(bg[1], bg[2], bg[3], bg[4])
			resizeGrip.plate:SetStroke(bd[1], bd[2], bd[3], hovered and 1.0 or (isCustom and 0.92 or 0.75))
		end
		if resizeGrip.gripIcon then
			if resizeGrip.gripIcon.SetDesaturated then
				resizeGrip.gripIcon:SetDesaturated(not isCustom)
			end
			if isCustom then
				local gc = hovered and { 1.0, 0.96, 0.72, 1.0 } or { 0.98, 0.84, 0.44, 0.96 }
				resizeGrip.gripIcon:SetVertexColor(gc[1], gc[2], gc[3], gc[4])
			elseif isLight then
				local gc = hovered and { 0.08, 0.10, 0.14, 1.0 } or { 0.20, 0.24, 0.30, 0.92 }
				resizeGrip.gripIcon:SetVertexColor(gc[1], gc[2], gc[3], gc[4])
			else
				local gc = hovered and { 1.0, 1.0, 1.0, 1.0 } or { 0.82, 0.86, 0.92, 0.90 }
				resizeGrip.gripIcon:SetVertexColor(gc[1], gc[2], gc[3], gc[4])
			end
		end
		if resizeSizePill then
			if resizeSizePill.plate and resizeSizePill.plate.UpdateTheme then
				resizeSizePill.plate:UpdateTheme()
			end
			if resizeSizePill.fs and resizeSizePill.fs.SetTextColor then
				local tc = (isCustom and (pal.headGold or pal.text)) or pal.text
				if tc then resizeSizePill.fs:SetTextColor(tc[1], tc[2], tc[3], 1) end
			end
		end
	end

	if opts.resizable then
		if f.SetResizable then f:SetResizable(true) end
		local minW, minH = opts.minW or 780, opts.minH or 420
		local maxW, maxH = opts.maxW or 1440, opts.maxH or 860
		f._mmDefaultW, f._mmDefaultH = defaultW, defaultH
		f._mmMinW, f._mmMinH = minW, minH
		f._mmMaxW, f._mmMaxH = maxW, maxH
		if f.SetResizeBounds then
			f:SetResizeBounds(minW, minH, maxW, maxH)
		else
			if f.SetMinResize then f:SetMinResize(minW, minH) end
			if f.SetMaxResize then f:SetMaxResize(maxW, maxH) end
		end

		resizeGrip = CreateFrame("Button", nil, f)
		resizeGrip:SetSize(26, 26)
		resizeGrip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
		if f.GetFrameLevel and resizeGrip.SetFrameLevel then
			local targetLvl = f:GetFrameLevel() + 35
			resizeGrip._mmFrameLevel = targetLvl
			resizeGrip:SetFrameLevel(targetLvl)
		end
		resizeGrip:EnableMouse(true)
		if resizeGrip.RegisterForClicks then
			resizeGrip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		end
		resizeGrip.plate = Theme.NineApple(resizeGrip, "glass_r8", "cardAltBg", "frameBorder", { cornerSize = 8, noSpecular = true, noRegister = true })
		resizeGrip.gripIcon = resizeGrip:CreateTexture(nil, "OVERLAY")
		resizeGrip.gripIcon:SetSize(16, 16)
		resizeGrip.gripIcon:SetPoint("CENTER", 0, 0)
		resizeGrip.gripIcon:SetTexture(A_ROOT .. "grip_resize")
		resizeGrip:SetNormalTexture(A_ROOT .. "grip_resize")
		local nt0 = resizeGrip.GetNormalTexture and resizeGrip:GetNormalTexture()
		if nt0 and nt0.SetAlpha then nt0:SetAlpha(0) end
		resizeGrip:SetHighlightTexture(A_ROOT .. "grip_resize", "ADD")
		resizeGrip._hovered = false
		resizeGrip._resizing = false

		resizeSizePill = CreateFrame("Frame", nil, f)
		resizeSizePill:SetSize(96, 22)
		resizeSizePill:SetPoint("BOTTOMRIGHT", resizeGrip, "TOPLEFT", -4, 4)
		if f.GetFrameLevel and resizeSizePill.SetFrameLevel then
			resizeSizePill:SetFrameLevel(f:GetFrameLevel() + 36)
		end
		resizeSizePill.plate = Theme.NineApple(resizeSizePill, "glass_r8", "winBg", "frameBorder", { cornerSize = 8, noSpecular = true, noRegister = true })
		resizeSizePill.fs = resizeSizePill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		resizeSizePill.fs:SetAllPoints(resizeSizePill)
		resizeSizePill.fs:SetJustifyH("CENTER")
		resizeSizePill.fs:SetWordWrap(false)
		Theme.ApplyFont(resizeSizePill.fs, 11, "semibold")
		resizeSizePill:Hide()
		f.resizeSizePill = resizeSizePill

		local function isResizeReadable(v)
			if type(_G.issecretvalue) == "function" then
				local ok, sec = pcall(_G.issecretvalue, v)
				if not ok or sec then return false end
			end
			return true
		end
		local function safeResizeFinite(v, fallback)
			if not isResizeReadable(v) then return fallback end
			local n = tonumber(v)
			if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback end
			return n
		end
		local function isResizeCombatBlocked()
			if not f._mmCombatSafeDrag then return false end
			if type(_G.InCombatLockdown) ~= "function" then return false end
			local ok, val = pcall(_G.InCombatLockdown)
			return (not ok) or (not isResizeReadable(val)) or val == true
		end

		local function updateSizePill(nw, nh)
			if not resizeSizePill then return end
			local fw = safeResizeFinite(nw, 0) or 0
			local fh = safeResizeFinite(nh, 0) or 0
			resizeSizePill.fs:SetText(string.format("%d x %d", math.floor(fw + 0.5), math.floor(fh + 0.5)))
		end

		local function clampDragSize(nw, nh)
			nw = safeResizeFinite(nw, defaultW) or defaultW
			nh = safeResizeFinite(nh, defaultH) or defaultH
			local effMaxW, effMaxH = maxW, maxH
			local sw = _G.UIParent and _G.UIParent.GetWidth and safeResizeFinite(_G.UIParent:GetWidth(), nil) or nil
			local sh = _G.UIParent and _G.UIParent.GetHeight and safeResizeFinite(_G.UIParent:GetHeight(), nil) or nil
			local fScale = (f.GetScale and safeResizeFinite(f:GetScale(), 1)) or 1
			if not fScale or fScale <= 0 then fScale = 1 end
			if sw and sw > 0 then
				local left = f.GetLeft and safeResizeFinite(f:GetLeft(), nil) or nil
				local edgeW = (left and left >= 0) and ((sw - 12) / fScale - left) or ((sw - 24) / fScale)
				effMaxW = math.max(minW, math.min(maxW, (sw - 24) / fScale, edgeW))
			end
			if sh and sh > 0 then
				local top = f.GetTop and safeResizeFinite(f:GetTop(), nil) or nil
				local edgeH = (top and top > 0) and (top - 12 / fScale) or ((sh - 24) / fScale)
				effMaxH = math.max(minH, math.min(maxH, (sh - 24) / fScale, edgeH))
			end
			nw = math.floor(math.max(minW, math.min(effMaxW, nw)) + 0.5)
			nh = math.floor(math.max(minH, math.min(effMaxH, nh)) + 0.5)
			return nw, nh
		end

		local function applyDragSize(nw, nh, isUser)
			if isResizeCombatBlocked() then
				local cw = (f.GetWidth and safeResizeFinite(f:GetWidth(), defaultW)) or defaultW
				local ch = (f.GetHeight and safeResizeFinite(f:GetHeight(), defaultH)) or defaultH
				return cw, ch
			end
			nw, nh = clampDragSize(nw, nh)
			f._mmApplyingSize = true
			f:SetSize(nw, nh)
			f._mmApplyingSize = false
			updateSizePill(nw, nh)
			if opts.onResize then opts.onResize(nw, nh, isUser == true) end
			return nw, nh
		end

		local function stopResize(self)
			if not self._resizing then return end
			self._resizing = false
			self:SetScript("OnUpdate", nil)
			if resizeSizePill then resizeSizePill:Hide() end
			local blocked = isResizeCombatBlocked()
			if not blocked and f.SetUserPlaced then f:SetUserPlaced(false) end
			paintResizeGrip(Theme.GetActivePalette(), wantWarcraft and Theme.IsCustomSkin())
			local cw = (f.GetWidth and safeResizeFinite(f:GetWidth(), defaultW)) or defaultW
			local ch = (f.GetHeight and safeResizeFinite(f:GetHeight(), defaultH)) or defaultH
			if opts.onResize then opts.onResize(cw, ch, true) end
			if not blocked and opts.positionKey and ns.Window and ns.Window.SavePosition and ns.Window.HasSavedPosition
				and ns.Window.HasSavedPosition(opts.positionKey) then
				ns.Window.SavePosition(f, opts.positionKey)
			end
		end

		resizeGrip:SetScript("OnMouseDown", function(self, btn)
			if isResizeCombatBlocked() then
				stopResize(self)
				return
			end
			if btn == "RightButton" then
				stopResize(self)
				local rw, rh = applyDragSize(defaultW, defaultH, true)
				if opts.onResetSize then opts.onResetSize(rw, rh) end
				return
			end
			if btn ~= "LeftButton" or not GetCursorPosition then return end
			local okCur, rawStartX, rawStartY = pcall(GetCursorPosition)
			if not okCur then return end
			local startX = safeResizeFinite(rawStartX, nil)
			local startY = safeResizeFinite(rawStartY, nil)
			if not startX or not startY then return end
			local startW = (f.GetWidth and safeResizeFinite(f:GetWidth(), defaultW)) or defaultW
			local startH = (f.GetHeight and safeResizeFinite(f:GetHeight(), defaultH)) or defaultH
			local effScale = (f.GetEffectiveScale and safeResizeFinite(f:GetEffectiveScale(), nil))
				or (f.GetScale and safeResizeFinite(f:GetScale(), 1)) or 1
			if not effScale or effScale <= 0 then effScale = 1 end
			local left = f.GetLeft and safeResizeFinite(f:GetLeft(), nil) or nil
			local top = f.GetTop and safeResizeFinite(f:GetTop(), nil) or nil
			if left and top then
				f:ClearAllPoints()
				f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
			end
			self._resizing = true
			paintResizeGrip(Theme.GetActivePalette(), wantWarcraft and Theme.IsCustomSkin())
			updateSizePill(startW, startH)
			if resizeSizePill then resizeSizePill:Show() end
			local lastW, lastH = clampDragSize(startW, startH)
			self:SetScript("OnUpdate", function(frame)
				if isResizeCombatBlocked() then
					stopResize(frame)
					return
				end
				if type(_G.IsMouseButtonDown) == "function" then
					local ok, down = pcall(_G.IsMouseButtonDown, "LeftButton")
					if ok and isResizeReadable(down) and down == false then stopResize(frame); return end
				end
				local okC, rawCx, rawCy = pcall(GetCursorPosition)
				if not okC then return end
				local cx = safeResizeFinite(rawCx, nil)
				local cy = safeResizeFinite(rawCy, nil)
				if not cx or not cy then return end
				local nw, nh = clampDragSize(startW + (cx - startX) / effScale, startH + (startY - cy) / effScale)
				if nw == lastW and nh == lastH then return end
				lastW, lastH = nw, nh
				applyDragSize(nw, nh, true)
			end)
		end)
		resizeGrip:SetScript("OnMouseUp", function(self, btn)
			if btn == "LeftButton" or self._resizing then
				stopResize(self)
			end
		end)
		resizeGrip:SetScript("OnHide", stopResize)
		resizeGrip:SetScript("OnEnter", function(self)
			self._hovered = true
			paintResizeGrip(Theme.GetActivePalette(), wantWarcraft and Theme.IsCustomSkin())
			if GameTooltip then
				GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
				GameTooltip:AddLine(opts.resizeTitle or "Resize Window", 1, 0.85, 0.25)
				GameTooltip:AddLine(string.format("Drag to resize · Right-click to reset (%d x %d)", defaultW, defaultH), 0.90, 0.92, 0.96, true)
				if opts.getResizeTooltipInfo then
					local info = opts.getResizeTooltipInfo()
					if info and info ~= "" then
						GameTooltip:AddLine(info, 0.65, 0.88, 1.0, true)
					end
				end
				if Theme.LiftTooltip then Theme.LiftTooltip(GameTooltip) end
				GameTooltip:Show()
			end
		end)
		resizeGrip:SetScript("OnLeave", function(self)
			self._hovered = false
			paintResizeGrip(Theme.GetActivePalette(), wantWarcraft and Theme.IsCustomSkin())
			if GameTooltip_Hide then GameTooltip_Hide() elseif GameTooltip then GameTooltip:Hide() end
		end)
		if f.HookScript then
			f:HookScript("OnHide", function() stopResize(resizeGrip) end)
		end
		f.resizeGrip = resizeGrip
	end

	if f.HookScript then
		f:HookScript("OnSizeChanged", function(_, nw, nh)
			syncHdrTileCoords(nw or (f.GetWidth and f:GetWidth()), nil)
			if f._mmApplyingSize then return end
			if opts.onResize then
				opts.onResize(nw or f:GetWidth(), nh or f:GetHeight(), resizeGrip and resizeGrip._resizing == true)
			end
		end)
	end

	function f:SetWindowTitle(txt)
		self._mmBaseTitle = tostring(txt or "Shopping List")
		local isCustom = wantWarcraft and Theme.IsCustomSkin()
		titleFs:SetText((customTitleUpper and isCustom) and string.upper(self._mmBaseTitle) or self._mmBaseTitle)
	end

	function f:ApplySavedOrDefaultPosition(defaultFn)
		if ns.Window and ns.Window.ApplyPosition then
			return ns.Window.ApplyPosition(self, self._mmPositionKey, defaultFn)
		end
		if type(defaultFn) == "function" then
			defaultFn(self)
		end
		return "default"
	end

	local function paintModal(_, pal)
		pal = pal or Theme.GetActivePalette()
		local isCustom = wantWarcraft and Theme.IsCustomSkin()
		local skinKey = isCustom and Theme.GetSkin() or "standard"
		if appleGlass and appleGlass.UpdateTheme then appleGlass:UpdateTheme() end
		if appleGlass and appleGlass.SetAlpha then appleGlass:SetAlpha(isCustom and 0 or 1) end
		shadow:SetColor(0, 0, 0, (pal.mode == "light") and 0.28 or 0.48)

		local il, it, ir, ib = 0, 0, 0, 0
		if isCustom then
			il, it, ir, ib = Theme.GetSkinInset(skinKey)
			if compactChrome then
				il, it, ir, ib = math.min(il, 12), math.min(it, 12), math.min(ir, 12), math.min(ib, 12)
			end
		end

		if skinBaseBg then
			if isCustom then
				skinBaseBg:ClearAllPoints()
				skinBaseBg:SetPoint("TOPLEFT", f, "TOPLEFT", il, -it)
				skinBaseBg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -ir, ib)
				if skinKey == "goblin" then
					skinBaseBg:SetColorTexture(0.059, 0.169, 0.118, 1.0)
				else
					local wb = pal.winBg or { 0.08, 0.09, 0.11, 1.0 }
					skinBaseBg:SetColorTexture(wb[1], wb[2], wb[3], 1.0)
				end
				skinBaseBg:Show()
			else
				skinBaseBg:Hide()
			end
		end

		if skinSurface then
			if isCustom then
				skinSurface:SetTexture(Theme.GetSkinAsset(skinKey, "surface"), "CLAMP", "CLAMP")
				skinSurface:ClearAllPoints()
				skinSurface:SetPoint("TOPLEFT", f, "TOPLEFT", il, -it)
				skinSurface:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -ir, ib)
				if skinSurface.SetTexCoord then skinSurface:SetTexCoord(0, 1, 0, 1) end
				skinSurface:SetVertexColor(1, 1, 1, skinKey == "goblin" and 0.88 or 0.92)
				skinSurface:Show()
			else
				skinSurface:Hide()
			end
		end

		local hdrH = isCustom and (opts.headerHeight or (compactChrome and 38 or 44)) or (opts.showPortrait and 46 or 36)
		hdr:ClearAllPoints()
		hdr:SetPoint("TOPLEFT", f, "TOPLEFT", isCustom and il or 2, isCustom and -it or -2)
		hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", isCustom and -ir or -2, isCustom and -it or -2)
		hdr:SetHeight(hdrH)

		if hdrSkinTile then
			if isCustom then
				hdrSkinTile:SetTexture(Theme.GetSkinAsset(skinKey, "header_tile"), "REPEAT", "REPEAT")
				hdrSkinTile:SetVertexColor(1, 1, 1, 1)
				hdrSkinTile:Show()
				local fw = (f.GetWidth and f:GetWidth()) or defaultW
				syncHdrTileCoords(math.max(1, fw - il - ir), hdrH)
			else
				hdrSkinTile:Hide()
			end
		end

		if hdrSkinBg then
			if isCustom then
				hdrSkinBg:SetTexture(Theme.GetSkinAsset(skinKey, "header_bg"))
				hdrSkinBg:SetVertexColor(1, 1, 1, skinKey == "goblin" and 0.72 or 0.85)
				hdrSkinBg:Show()
			else
				hdrSkinBg:Hide()
			end
		end

		closeBtn:ClearAllPoints()
		closeBtn:SetPoint("RIGHT", hdr, "RIGHT", isCustom and (compactChrome and -14 or -26) or -10, 0)
		if closeBtn._skinFrame then
			if isCustom then
				local fb = pal.frameBorder or { 0.78, 0.56, 0.20, 0.90 }
				local cFill = (skinKey == "goblin") and { 0.30, 0.05, 0.09, 0.94 } or { pal.toolbarBg[1] * 1.15, pal.toolbarBg[2] * 1.15, pal.toolbarBg[3] * 1.15, 0.92 }
				closeBtn._skinFrame:SetFill(cFill[1], cFill[2], cFill[3], cFill[4])
				closeBtn._skinFrame:SetStroke(fb[1], fb[2], fb[3], 0.85)
				closeBtn._skinFrame:SetShown(true)
			else
				closeBtn._skinFrame:SetShown(false)
			end
		end

		local titleLeft = isCustom and (compactChrome and 22 or 36) or 16
		if hdrPortraitWrap then
			if useCartMedallion then
				hdrPortraitWrap:ClearAllPoints()
				if isCustom then
					hdrPortraitWrap:SetPoint("LEFT", hdr, "LEFT", 36, 0)
					titleLeft = 78
				else
					hdrPortraitWrap:SetPoint("LEFT", hdr, "LEFT", 14, 0)
					titleLeft = 56
				end
				hdrPortraitSocket:Hide()
				hdrPortraitImg:ClearAllPoints()
				hdrPortraitImg:SetAllPoints(hdrPortraitWrap)
				if hdrPortraitImg.SetTexCoord then hdrPortraitImg:SetTexCoord(0, 1, 0, 1) end
				hdrPortraitImg:SetTexture(Theme.GetCartMedallionAsset(skinKey))
				hdrPortraitWrap:Show()
			elseif isCustom then
				hdrPortraitWrap:ClearAllPoints()
				hdrPortraitWrap:SetPoint("LEFT", hdr, "LEFT", 36, 0)
				hdrPortraitSocket:SetTexture(Theme.GetSkinAsset(skinKey, "socket"))
				hdrPortraitSocket:Show()
				hdrPortraitImg:ClearAllPoints()
				hdrPortraitImg:SetPoint("TOPLEFT", 4, -4)
				hdrPortraitImg:SetPoint("BOTTOMRIGHT", -4, 4)
				if hdrPortraitImg.SetTexCoord then hdrPortraitImg:SetTexCoord(0.06, 0.94, 0.06, 0.94) end
				hdrPortraitImg:SetTexture(Theme.GetSkinAsset(skinKey, "portrait"))
				hdrPortraitWrap:Show()
				titleLeft = 78
			else
				hdrPortraitWrap:Hide()
			end
		end

		if customTitleUpper then
			Theme.ApplyFont(titleFs, isCustom and 15 or 14, "semibold")
			titleFs:SetText(isCustom and string.upper(f._mmBaseTitle) or f._mmBaseTitle)
		end

		titleFs:ClearAllPoints()
		local titleRight = f._mmTitleRightAnchor or closeBtn
		if hdrSubFs then
			titleFs:SetPoint("TOPLEFT", hdr, "TOPLEFT", titleLeft, -8)
			if opts.titleMaxWidth then
				titleFs:SetWidth(opts.titleMaxWidth)
			else
				titleFs:SetPoint("RIGHT", titleRight, "LEFT", -8, 0)
			end
			hdrSubFs:ClearAllPoints()
			hdrSubFs:SetPoint("TOPLEFT", titleFs, "BOTTOMLEFT", 0, -2)
			if opts.titleMaxWidth then
				hdrSubFs:SetWidth(opts.titleMaxWidth)
			else
				hdrSubFs:SetPoint("RIGHT", titleRight, "LEFT", -8, 0)
			end
			local subCol = isCustom and (pal.accentGreen or pal.textSecondary) or (pal.textSecondary or pal.textMuted)
			hdrSubFs:SetTextColor(subCol[1], subCol[2], subCol[3], 1)
		else
			titleFs:SetPoint("LEFT", hdr, "LEFT", titleLeft, 0)
			titleFs:SetPoint("RIGHT", titleRight, "LEFT", -8, 0)
		end

		body:ClearAllPoints()
		local bodyPadX = isCustom and (il + (compactChrome and 6 or 14)) or 14
		local bodyPadB = isCustom and (ib + (compactChrome and 8 or 14)) or 14
		body:SetPoint("TOPLEFT", f, "TOPLEFT", bodyPadX, -(isCustom and (it + hdrH + 6) or (hdrH + 8)))
		body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -bodyPadX, bodyPadB)

		if resizeGrip then
			paintResizeGrip(pal, isCustom)
		end

		if hdrLine.SetColorTexture then
			local sep = (isCustom and pal.frameBorder) or pal.separator
			hdrLine:ClearAllPoints()
			hdrLine:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", isCustom and 0 or 12, 0)
			hdrLine:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", isCustom and 0 or -12, 0)
			hdrLine:SetHeight(isCustom and 2 or 1)
			hdrLine:SetColorTexture(sep[1], sep[2], sep[3], isCustom and 0.92 or (sep[4] or 0.45))
		end
		if titleFs.SetTextColor then
			local tc = (isCustom and pal.headGold) or pal.text
			titleFs:SetTextColor(tc[1], tc[2], tc[3], tc[4] or 1)
		end
	end
	paintModal(Theme.GetMode(), Theme.GetActivePalette())
	-- Register modal chrome repaint on a private token so callers using
	-- Theme.RegisterWidget(f, ...) can never clobber floating-window chrome (H-LIST-19).
	f._mmModalChromeToken = {}
	Theme.RegisterWidget(f._mmModalChromeToken, paintModal, f)

	return f
end

---------------------------------------------------------------------------------------------------
-- Shared UI Helpers (#578 / #601): Palette Hex, Zero-Idle Fade, Tactile Micro-UX,
-- Light Scrollbar & Framed Button (scoped in IIFE for 0 chunk-level locals)
---------------------------------------------------------------------------------------------------
(function()
	local function readable(v)
		if type(_G.issecretvalue) == "function" then
			local ok, isSec = pcall(_G.issecretvalue, v)
			if not ok or isSec then return false end
		end
		if type(v) == "table" and type(_G.issecrettable) == "function" then
			local ok, isSec = pcall(_G.issecrettable, v)
			if not ok or isSec then return false end
		end
		return true
	end

	local function safeFinite(v, fallback)
		if not readable(v) then return fallback end
		local n = tonumber(v)
		if n == nil or n ~= n or n == math.huge or n == -math.huge then
			return fallback
		end
		return n
	end

	local function clampNum(v, lo, hi)
		if v < lo then return lo end
		if v > hi then return hi end
		return v
	end

	local function inCombatSafe()
		if type(_G.InCombatLockdown) ~= "function" then return false end
		local ok, val = pcall(_G.InCombatLockdown)
		return (not ok) or (not readable(val)) or val == true
	end

	local function hookScript(frame, scriptName, fn)
		if not (frame and type(fn) == "function") then return end
		if frame.HookScript then
			frame:HookScript(scriptName, fn)
		elseif frame.SetScript then
			local prev = frame.GetScript and frame:GetScript(scriptName)
			if prev then
				frame:SetScript(scriptName, function(...)
					prev(...)
					fn(...)
				end)
			else
				frame:SetScript(scriptName, fn)
			end
		end
	end

	-- 1. Palette & RGB Hex helpers
	function Theme.ColorHex(col, fallback)
		local fb = (type(fallback) == "string" and #fallback == 6) and fallback or "ffffff"
		if not readable(col) or type(col) ~= "table" then return fb end
		local r = clampNum(math.floor((safeFinite(col[1], 1) or 1) * 255 + 0.5), 0, 255)
		local g = clampNum(math.floor((safeFinite(col[2], 1) or 1) * 255 + 0.5), 0, 255)
		local b = clampNum(math.floor((safeFinite(col[3], 1) or 1) * 255 + 0.5), 0, 255)
		return string.format("%02x%02x%02x", r, g, b)
	end
	Theme.RgbToHex = Theme.ColorHex

	function Theme.PalRawHex(key, fallback, pal)
		if type(fallback) == "table" and pal == nil then
			pal = fallback
			fallback = nil
		end
		local p = (readable(pal) and type(pal) == "table" and pal) or Theme.GetActivePalette()
		if readable(p) and type(p) == "table" then
			local v = (key ~= nil) and p[key] or nil
			if readable(v) then
				if type(v) == "string" and #v == 6 then
					return v
				elseif type(v) == "table" then
					return Theme.ColorHex(v, fallback)
				end
			end
		end
		if type(fallback) == "string" and fallback ~= "" then
			local stripped = fallback:gsub("^|cff", "")
			if #stripped == 6 then return stripped end
		end
		if readable(p) and type(p) == "table" and type(p.hexText) == "string" and #p.hexText == 6 then
			return p.hexText
		end
		return "ffffff"
	end

	function Theme.PalHex(key, fallback, pal)
		return "|cff" .. Theme.PalRawHex(key, fallback, pal)
	end

	function Theme.WrapPalColor(key, text, fallback, pal)
		if type(fallback) == "table" and pal == nil then
			pal = fallback
			fallback = nil
		end
		local s = readable(text) and text ~= nil and tostring(text) or ""
		return Theme.PalHex(key, fallback, pal) .. s .. "|r"
	end

	-- 2. Shared Alpha Fade Helper (routed through Theme.Animate)
	local activeFades = {}
	local activeFadeCount = 0

	local function stopFade(target)
		if target ~= nil and readable(target) and activeFades[target] then
			activeFades[target] = nil
			activeFadeCount = math.max(0, activeFadeCount - 1)
			Theme.StopAnimation(target, false)
			return true
		end
		return false
	end

	Theme.StopFade = stopFade

	function Theme.GetActiveFadeCount()
		return activeFadeCount
	end

	function Theme.StepFades(dt, skipClamp)
		if activeFadeCount > 0 then
			local stepDt = safeFinite(dt, 0.016) or 0.016
			if stepDt < 0 then stepDt = 0 elseif not skipClamp and stepDt > 0.1 then stepDt = 0.1 end
			Theme.StepAnimations(stepDt)
		end
	end

	function Theme.FadeAlpha(target, toAlpha, duration, hideAtZeroOrDone, onDone)
		if not readable(target) or (type(target) ~= "table" and type(target) ~= "userdata") or not target.SetAlpha then return end
		local hideAtZero = false
		local doneFn = (readable(onDone) and type(onDone) == "function") and onDone or nil
		if readable(hideAtZeroOrDone) then
			if type(hideAtZeroOrDone) == "function" then
				doneFn = hideAtZeroOrDone
			elseif type(hideAtZeroOrDone) == "table" then
				hideAtZero = (hideAtZeroOrDone.hideAtZero == true or hideAtZeroOrDone.hideAtEnd == true)
				if readable(hideAtZeroOrDone.onDone) and type(hideAtZeroOrDone.onDone) == "function" then
					doneFn = hideAtZeroOrDone.onDone
				end
			else
				hideAtZero = (hideAtZeroOrDone == true)
			end
		end
		local dest = clampNum(safeFinite(toAlpha, 0) or 0, 0, 1)
		local dur = safeFinite(duration, 0.095) or 0.095
		if dest > 0 and target.Show then pcall(target.Show, target) end
		local cur = nil
		if target.GetAlpha then
			local okA, rawA = pcall(target.GetAlpha, target)
			if okA then cur = safeFinite(rawA, nil) end
		end
		cur = cur or (dest > 0 and 0 or 1)
		if Theme.AnimationsDisabled() or dur <= 0 or math.abs(cur - dest) < 0.004 then
			stopFade(target)
			pcall(target.SetAlpha, target, dest)
			if hideAtZero and dest <= 0.001 and target.Hide then pcall(target.Hide, target) end
			if doneFn then pcall(doneFn, target) end
			return
		end
		local immediate = cur + (dest - cur) * 0.30
		pcall(target.SetAlpha, target, immediate)
		local token = {}
		if activeFades[target] == nil then
			activeFadeCount = activeFadeCount + 1
		end
		activeFades[target] = token
		Theme.Animate(target, dur, { immediate, dest }, function(a)
			if target.SetAlpha then pcall(target.SetAlpha, target, a) end
		end, "easeOut", function()
			if activeFades[target] == token then
				activeFades[target] = nil
				activeFadeCount = math.max(0, activeFadeCount - 1)
			end
			if hideAtZero and dest <= 0.001 and target.Hide then
				pcall(target.Hide, target)
			end
			if doneFn then
				pcall(doneFn, target)
			end
		end)
	end

	-- 3. Unified Tactile Micro-UX (delegates to AttachButtonPressFeedback)
	function Theme.AttachTactileMicroUX(btn, opts)
		if not readable(btn) or (type(btn) ~= "table" and type(btn) ~= "userdata") or btn._mmTactileMicroUX or not (btn.HookScript or btn.SetScript) then
			return btn
		end
		btn._mmTactileMicroUX = true
		opts = (readable(opts) and type(opts) == "table") and opts or {}
		local merged = {}
		for k, v in pairs(opts) do merged[k] = v end
		merged.combatSkipPress = true
		if not merged.hoverTex and not merged.addHover then
			merged.noHoverHook = true
		end
		return Theme.AttachButtonPressFeedback(btn, merged)
	end

	-- 4. Shared Scrollbar Drag Binder & Light 2-Texture Scrollbar
	function Theme.BindScrollbarDrag(track, thumb, opts)
		if not (readable(track) and readable(thumb) and (type(track) == "table" or type(track) == "userdata")
			and (type(thumb) == "table" or type(thumb) == "userdata")) then
			return nil
		end
		opts = (readable(opts) and type(opts) == "table") and opts or {}
		local onStep = (readable(opts.onStep) and type(opts.onStep) == "function") and opts.onStep or nil
		local onSetOffset = (readable(opts.onSetOffset) and type(opts.onSetOffset) == "function") and opts.onSetOffset or nil
		local getState = (readable(opts.getState) and type(opts.getState) == "function") and opts.getState or nil
		local onHoverChange = (readable(opts.onHoverChange) and type(opts.onHoverChange) == "function") and opts.onHoverChange or nil

		local hovered, dragging = false, false
		local lastOffset = nil
		local draggedThisPress = false

		local function notifyHover()
			if onHoverChange then
				onHoverChange(hovered, dragging)
			end
		end

		local function stopDrag()
			local changed = dragging or hovered
			dragging = false
			lastOffset = nil
			if track.SetScript then track:SetScript("OnUpdate", nil) end
			if changed then notifyHover() end
		end

		local function cursorToOffset(force)
			if not onSetOffset then return end
			local maxOff, trackH, thumbH = 0, 160, 24
			if getState then
				local okS, m, th, tbh = pcall(getState)
				if okS then maxOff, trackH, thumbH = m, th, tbh end
			end
			maxOff = safeFinite(maxOff, 0) or 0
			if maxOff <= 0 then return end
			local getCur = _G.GetCursorPosition
			if type(getCur) ~= "function" then return end
			local okC, _, cy = pcall(getCur)
			cy = okC and safeFinite(cy, nil) or nil
			if cy == nil then return end
			local scale = 1
			if track.GetEffectiveScale then
				local okSc, rawSc = pcall(track.GetEffectiveScale, track)
				if okSc then scale = safeFinite(rawSc, 1) or 1 end
			end
			if scale <= 0 then scale = 1 end
			cy = cy / scale
			local top = 0
			if track.GetTop then
				local okT, rawT = pcall(track.GetTop, track)
				if okT then top = safeFinite(rawT, 0) or 0 end
			end
			trackH = safeFinite(trackH, 160) or 160
			thumbH = safeFinite(thumbH, 24) or 24
			local travel = math.max(1, (trackH - 2) - thumbH)
			local relY = (top - 1) - cy - (thumbH * 0.5)
			local frac = clampNum(relY / travel, 0, 1)
			local off = math.floor(frac * maxOff + 0.5)
			if (not force) and lastOffset == off then return end
			lastOffset = off
			onSetOffset(off)
		end

		if track.EnableMouseWheel then track:EnableMouseWheel(true) end
		if track.EnableMouse then track:EnableMouse(true) end
		track:SetScript("OnMouseWheel", function(_, delta)
			local d = safeFinite(delta, 0) or 0
			if d ~= 0 and onStep then onStep(d) end
		end)
		track:SetScript("OnMouseDown", function(_, btn)
			if not readable(btn) or btn ~= "LeftButton" then return end
			if onSetOffset and type(_G.GetCursorPosition) == "function" and track.GetTop then
				cursorToOffset(true)
			elseif onStep then
				onStep(-1)
			end
		end)
		thumb:SetScript("OnEnter", function()
			hovered = true
			notifyHover()
		end)
		thumb:SetScript("OnLeave", function()
			hovered = false
			notifyHover()
		end)
		thumb:SetScript("OnMouseDown", function(_, btn)
			if not readable(btn) or btn ~= "LeftButton" then return end
			dragging = true
			draggedThisPress = true
			lastOffset = nil
			notifyHover()
			if track.SetScript then
				track:SetScript("OnUpdate", function()
					if not dragging then
						track:SetScript("OnUpdate", nil)
						return
					end
					if type(_G.IsMouseButtonDown) == "function" then
						local ok, down = pcall(_G.IsMouseButtonDown, "LeftButton")
						if ok and readable(down) and down == false then
							stopDrag()
							return
						end
					end
					cursorToOffset(false)
				end)
			end
		end)
		thumb:SetScript("OnMouseUp", function()
			if dragging then
				dragging = false
				lastOffset = nil
				if track.SetScript then track:SetScript("OnUpdate", nil) end
				notifyHover()
			end
		end)
		thumb:SetScript("OnHide", function()
			hovered = false
			draggedThisPress = false
			stopDrag()
		end)
		track:SetScript("OnHide", function()
			hovered = false
			draggedThisPress = false
			stopDrag()
		end)
		thumb:SetScript("OnClick", function()
			if draggedThisPress then
				draggedThisPress = false
				return
			end
			if (not dragging) and onStep then
				onStep(-1)
			end
		end)

		return {
			StopDrag = stopDrag,
			IsActive = function() return hovered or dragging end,
		}
	end

	function Theme.CreateLightScrollbar(parent, onStep, onSetOffset, opts)
		local rowH = 34
		local width = 6
		local thumbWidth = 4
		local rightOffset = -3
		local padY = 4
		if readable(opts) then
			if type(opts) == "number" then
				rowH = math.max(1, safeFinite(opts, 34) or 34)
			elseif type(opts) == "table" then
				rowH = math.max(1, safeFinite(opts.rowH, 34) or 34)
				width = math.max(2, safeFinite(opts.width, 6) or 6)
				thumbWidth = math.max(2, safeFinite(opts.thumbWidth, 4) or 4)
				rightOffset = safeFinite(opts.rightOffset, -3) or -3
				padY = safeFinite(opts.padY, 4) or 4
			end
		end

		local track = CreateFrame("Frame", nil, parent)
		track:SetWidth(width)
		track:SetPoint("TOPRIGHT", parent, "TOPRIGHT", rightOffset, -padY)
		track:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", rightOffset, padY)
		local trackTex = track:CreateTexture(nil, "BACKGROUND")
		trackTex:SetAllPoints(track)
		track.trackTex = trackTex

		local thumb = CreateFrame("Button", nil, track)
		thumb:SetWidth(thumbWidth)
		thumb:SetPoint("TOP", track, "TOP", 0, -1)
		thumb:SetHeight(24)
		local thumbTex = thumb:CreateTexture(nil, "ARTWORK")
		thumbTex:SetAllPoints(thumb)
		thumb.thumbTex = thumbTex
		track.thumb = thumb

		local curLight, curMaxOff, curThumbH, curTrackH = false, 0, 24, 160
		local lastH, lastTop, lastVisible, lastLight, lastActive = -1, -1, false, nil, nil
		local isActive = false

		local function paintThumb(force)
			if (not force) and lastLight == curLight and lastActive == isActive then return end
			lastLight = curLight
			lastActive = isActive
			if curLight then
				trackTex:SetColorTexture(0.0, 0.0, 0.0, 0.09)
				thumbTex:SetColorTexture(0.18, 0.22, 0.28, isActive and 0.68 or 0.40)
			else
				trackTex:SetColorTexture(1.0, 1.0, 1.0, 0.12)
				thumbTex:SetColorTexture(0.84, 0.86, 0.88, isActive and 0.68 or 0.40)
			end
		end

		local dragCtrl = Theme.BindScrollbarDrag(track, thumb, {
			onStep = onStep,
			onSetOffset = onSetOffset,
			getState = function()
				return curMaxOff, curTrackH, curThumbH
			end,
			onHoverChange = function(hov, drag)
				isActive = (hov or drag) and true or false
				paintThumb(false)
			end,
		})

		function track:Update(offset, visibleCount, totalCount, isLight)
			curLight = (readable(isLight) and isLight == true)
			local tot = safeFinite(totalCount, 0) or 0
			local vis = math.max(1, safeFinite(visibleCount, 1) or 1)
			if tot <= vis then
				curMaxOff = 0
				if dragCtrl and dragCtrl.StopDrag then dragCtrl.StopDrag() end
				if lastVisible then
					lastVisible = false
					self:Hide()
				end
				return false
			end
			curMaxOff = math.max(1, tot - vis)
			if not lastVisible then
				lastVisible = true
				self:Show()
			end
			local th = 0
			if self.GetHeight then
				local okH, rawH = pcall(self.GetHeight, self)
				if okH then th = safeFinite(rawH, 0) or 0 end
			end
			if th < 24 then th = math.max(80, vis * rowH - 8) end
			curTrackH = th
			local usable = math.max(20, th - 2)
			local thumbH = math.max(20, math.floor(usable * (vis / tot) + 0.5))
			if thumbH > usable then thumbH = usable end
			curThumbH = thumbH
			local frac = clampNum((safeFinite(offset, 0) or 0) / curMaxOff, 0, 1)
			local topOff = math.floor(frac * math.max(0, usable - thumbH) + 0.5)
			if lastH ~= thumbH then
				lastH = thumbH
				thumb:SetHeight(thumbH)
			end
			if lastTop ~= topOff then
				lastTop = topOff
				thumb:ClearAllPoints()
				thumb:SetPoint("TOP", self, "TOP", 0, -(1 + topOff))
			end
			paintThumb(false)
			return true
		end

		function track:PaintTheme(isLight)
			curLight = (readable(isLight) and isLight == true)
			paintThumb(true)
		end

		track:Hide()
		return track
	end

	-- 5. Shared Framed Button (supports MerchantMaster & UI_AHSellTab styles)
	function Theme.CreateFramedButton(parent, w, h, label, fontSize, opts)
		opts = (readable(opts) and type(opts) == "table") and opts or {}
		local bw = math.max(1, safeFinite(w, 80) or 80)
		local bh = math.max(1, safeFinite(h, 24) or 24)
		local usePulse = (opts.pulse == true)
		local wantSpecular = (opts.withSpecular == true) or (opts.withSpecular == nil and not usePulse)
		local cornerSize = safeFinite(opts.cornerSize, nil) or math.min(8, math.floor(bh * 0.4))

		local b = CreateFrame("Button", opts.name, parent)
		b:SetSize(bw, bh)
		if b.SetPushedTextOffset then b:SetPushedTextOffset(0, 0) end
		b._enabled = true
		b._hovered = false
		b._pressed = false
		b._pulsing = false
		b._pulseGen = 0
		b._pulsePending = 0
		b._labelDown = false
		b._label = tostring(label or "")

		b.plate = Theme.NineApple(b, "glass_r8",
			{ 0.062, 0.066, 0.074, 0.92 },
			{ 0.725, 0.541, 0.180, 0.78 },
			{ layer = "BACKGROUND", sub = 0, cornerSize = cornerSize, noSpecular = true, noRegister = true })

		if opts.useSkinArt then
			local sa = b:CreateTexture(nil, "ARTWORK", nil, 0)
			local pad = usePulse and 1 or 2
			sa:SetPoint("TOPLEFT", b, "TOPLEFT", pad, -pad)
			sa:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -pad, pad)
			sa:Hide()
			b.skinArt = sa
		end

		if wantSpecular then
			local spec = b:CreateTexture(nil, "ARTWORK", nil, 1)
			if Theme.ASSETS and Theme.ASSETS.specular_top and spec.SetTexture then
				spec:SetTexture(Theme.ASSETS.specular_top)
			elseif spec.SetColorTexture then
				spec:SetColorTexture(1, 0.95, 0.80, 0.22)
			end
			spec:SetPoint("TOPLEFT", b, "TOPLEFT", 4, -1)
			spec:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, -1)
			spec:SetHeight(2)
			if spec.SetVertexColor then spec:SetVertexColor(1, 0.95, 0.80, 0.22) end
			b.spec = spec
		end

		local hoverTex = b:CreateTexture(nil, usePulse and "OVERLAY" or "ARTWORK", nil, usePulse and 1 or 2)
		hoverTex:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
		hoverTex:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
		if (not usePulse) and Theme.ASSETS and Theme.ASSETS.glass_r8_fill and hoverTex.SetTexture then
			hoverTex:SetTexture(Theme.ASSETS.glass_r8_fill)
			if hoverTex.SetVertexColor then hoverTex:SetVertexColor(1, 0.96, 0.85, 1) end
		elseif hoverTex.SetColorTexture then
			hoverTex:SetColorTexture(1.0, 0.98, 0.92, usePulse and 0.12 or 1.0)
		end
		if hoverTex.SetAlpha then hoverTex:SetAlpha(0) end
		hoverTex:Hide()
		b.hoverTex = hoverTex
		b.hov = hoverTex
		b._mmHoverTint = hoverTex

		local pressTex = b:CreateTexture(nil, "OVERLAY", nil, 2)
		pressTex:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
		pressTex:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
		pressTex:SetColorTexture(0.0, 0.0, 0.0, 0.16)
		pressTex:Hide()
		b.pressTex = pressTex

		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetJustifyH("CENTER")
		if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
		if fs.SetWordWrap then fs:SetWordWrap(false) end
		Theme.ApplyFont(fs, fontSize or (usePulse and 10 or 11), "semibold")

		local padL = usePulse and 4 or 6
		local padR = usePulse and -4 or -6
		if opts.withDot then
			local dot = b:CreateTexture(nil, "OVERLAY", nil, 2)
			if Theme.ASSETS and Theme.ASSETS.circle_fill and dot.SetTexture then
				dot:SetTexture(Theme.ASSETS.circle_fill)
			elseif dot.SetColorTexture then
				dot:SetColorTexture(1, 1, 1, 1)
			end
			dot:SetSize(7, 7)
			dot:SetPoint("LEFT", b, "LEFT", 12, 0)
			if dot.SetVertexColor then dot:SetVertexColor(0.18, 0.95, 0.56, 1) end
			b.dot = dot
			fs:SetPoint("LEFT", dot, "RIGHT", 5, 0)
			fs:SetPoint("RIGHT", b, "RIGHT", -8, 0)
		else
			fs:SetPoint("LEFT", b, "LEFT", padL, 0)
			fs:SetPoint("RIGHT", b, "RIGHT", padR, 0)
		end
		fs:SetText(b._label)
		b.fs = fs

		local function setLabelPressed(down)
			if b._labelDown == down then return end
			if inCombatSafe() and down then return end
			b._labelDown = down
			fs:ClearAllPoints()
			if b.dot then
				fs:SetPoint("LEFT", b.dot, "RIGHT", down and 6 or 5, down and -1 or 0)
				fs:SetPoint("RIGHT", b, "RIGHT", down and -7 or -8, down and -1 or 0)
			elseif down then
				fs:SetPoint("LEFT", b, "LEFT", padL + 1, -1)
				fs:SetPoint("RIGHT", b, "RIGHT", padR + 1, -1)
			else
				fs:SetPoint("LEFT", b, "LEFT", padL, 0)
				fs:SetPoint("RIGHT", b, "RIGHT", padR, 0)
			end
		end

		local function applyStyle(self)
			local en = (self._enabled ~= false)
			local f = self._fill or { 0.062, 0.066, 0.074, 0.92 }
			local s = self._stroke or { 0.725, 0.541, 0.180, 0.78 }
			local t = self._textCol or { 0.98, 0.96, 0.90, 1.0 }
			if not en then
				self._hovered = false
				self._pressed = false
				stopFade(hoverTex)
				if hoverTex.SetAlpha then hoverTex:SetAlpha(0) end
				hoverTex:Hide()
				if not self._pulsing then
					pressTex:Hide()
					setLabelPressed(false)
				end
			end
			if en or (not usePulse) then
				self.plate:SetFill(f[1], f[2], f[3], f[4] or (usePulse and 0.92 or 0.95))
				if en and self._hovered and usePulse then
					self.plate:SetStroke(math.min(1, s[1] + 0.14), math.min(1, s[2] + 0.14), math.min(1, s[3] + 0.14), 1.0)
				else
					self.plate:SetStroke(s[1], s[2], s[3], s[4] or (usePulse and 0.78 or 0.88))
				end
				fs:SetTextColor(t[1], t[2], t[3], t[4] or 1.0)
				if self.spec and self.spec.SetVertexColor then
					self.spec:SetVertexColor(1, 0.96, 0.84, self._specAlpha or 0.20)
				end
				if self.skinArt then
					if self._skinTexPath then
						local st = (type(self._skinTint) == "table") and self._skinTint
							or (usePulse and { 1.0, 1.0, 1.0, 0.92 } or { 1.0, 1.0, 1.0, 0.42 })
						self.skinArt:SetTexture(self._skinTexPath)
						if self.skinArt.SetVertexColor then
							self.skinArt:SetVertexColor(st[1], st[2], st[3], st[4] or 0.92)
						end
						self.skinArt:Show()
					else
						self.skinArt:Hide()
					end
				end
				if self.dot and self._dotCol and self.dot.SetVertexColor then
					local dc = self._dotCol
					self.dot:SetVertexColor(dc[1], dc[2], dc[3], dc[4] or 1)
				end
			else
				self.plate:SetFill(f[1] * 0.65, f[2] * 0.65, f[3] * 0.65, 0.60)
				self.plate:SetStroke(s[1], s[2], s[3], 0.34)
				fs:SetTextColor(t[1] * 0.72, t[2] * 0.72, t[3] * 0.72, 0.58)
				if self.skinArt then
					if self._skinTexPath then
						local st = (type(self._skinTint) == "table") and self._skinTint or { 1.0, 1.0, 1.0, 0.92 }
						self.skinArt:SetTexture(self._skinTexPath)
						if self.skinArt.SetVertexColor then
							self.skinArt:SetVertexColor(st[1] * 0.55, st[2] * 0.55, st[3] * 0.55, (st[4] or 0.92) * 0.55)
						end
						self.skinArt:Show()
					else
						self.skinArt:Hide()
					end
				end
			end
		end

		b._usePulse = usePulse
		if usePulse then
			b._pulseRestore = function()
				b._pulsePending = math.max(0, (b._pulsePending or 1) - 1)
				if b._pulsePending > 0 then return end
				b._pulsing = false
				if b._pressed and b._enabled ~= false then
					pressTex:SetColorTexture(0.0, 0.0, 0.0, 0.16)
					pressTex:Show()
					setLabelPressed(true)
				else
					pressTex:Hide()
					setLabelPressed(false)
				end
				applyStyle(b)
			end
		end

		function b:PlayPressPulse()
			if not self._pulseRestore then return end
			self._pulseGen = (self._pulseGen or 0) + 1
			self._pulsePending = (self._pulsePending or 0) + 1
			self._pulsing = true
			setLabelPressed(true)
			pressTex:SetColorTexture(1.0, 0.96, 0.82, 0.18)
			pressTex:Show()
			if _G.C_Timer and type(_G.C_Timer.After) == "function" then
				_G.C_Timer.After(0.09, self._pulseRestore)
			else
				self._pulseRestore()
			end
		end

		function b:PaintStyle(fill, stroke, textCol, opt4, opt5, opt6)
			self._fill = (readable(fill) and type(fill) == "table") and fill or nil
			self._stroke = (readable(stroke) and type(stroke) == "table") and stroke or nil
			self._textCol = (readable(textCol) and type(textCol) == "table") and textCol or nil
			if readable(opt4) and type(opt4) == "table" then
				self._specAlpha = safeFinite(opt4.specAlpha, nil)
				self._skinTexPath = (readable(opt4.skinTexPath) and (type(opt4.skinTexPath) == "string" or type(opt4.skinTexPath) == "number")) and opt4.skinTexPath or nil
				self._skinTint = (readable(opt4.skinTint) and type(opt4.skinTint) == "table") and opt4.skinTint or nil
				self._dotCol = (readable(opt4.dotCol) and type(opt4.dotCol) == "table") and opt4.dotCol or nil
			elseif (readable(opt4) and type(opt4) == "number") or ((not usePulse) and opt4 == nil) then
				self._specAlpha = safeFinite(opt4, nil)
				self._skinTexPath = (readable(opt5) and (type(opt5) == "string" or type(opt5) == "number")) and opt5 or nil
				self._skinTint = nil
				self._dotCol = (readable(opt6) and type(opt6) == "table") and opt6 or nil
			else
				self._skinTexPath = (readable(opt4) and (type(opt4) == "string" or type(opt4) == "number")) and opt4 or nil
				self._skinTint = (readable(opt5) and type(opt5) == "table") and opt5 or nil
			end
			applyStyle(self)
		end

		local origEnable, origDisable, origSetEnabled = b.Enable, b.Disable, b.SetEnabled
		function b:SetEnabled(en)
			local isEn = (readable(en) and en and true) or false
			self._enabled = isEn
			if usePulse then
				if isEn then
					if origEnable then pcall(origEnable, self) end
				else
					if origDisable then pcall(origDisable, self) end
				end
				applyStyle(self)
			else
				if origSetEnabled then pcall(origSetEnabled, self, isEn) end
				if self.SetAlpha then self:SetAlpha(isEn and 1.0 or 0.55) end
				if not isEn then
					if self._mmResetPressFeedback then self._mmResetPressFeedback(self) end
				end
			end
		end
		function b:IsEnabled() return self._enabled ~= false end
		function b:SetText(txt)
			self._label = (readable(txt) and txt ~= nil) and tostring(txt) or ""
			fs:SetText(self._label)
		end
		function b:GetText() return self._label end

		if usePulse then
			local function resetPulseVisual(self)
				self._hovered = false
				self._pressed = false
				stopFade(hoverTex)
				if hoverTex.SetAlpha then hoverTex:SetAlpha(0) end
				hoverTex:Hide()
				if not self._pulsing then
					pressTex:Hide()
					setLabelPressed(false)
				end
			end
			b._mmResetPressFeedback = resetPulseVisual
			b:SetScript("OnEnter", function(self)
				if self._enabled == false then return end
				self._hovered = true
				Theme.FadeAlpha(hoverTex, 1.0, 0.09, false)
				local s = self._stroke or { 0.83, 0.64, 0.24, 0.78 }
				self.plate:SetStroke(math.min(1, s[1] + 0.14), math.min(1, s[2] + 0.14), math.min(1, s[3] + 0.14), 1.0)
			end)
			b:SetScript("OnLeave", function(self)
				resetPulseVisual(self)
				applyStyle(self)
			end)
			b:SetScript("OnHide", resetPulseVisual)
			b:SetScript("OnMouseDown", function(self)
				if self._enabled == false then return end
				self._pressed = true
				setLabelPressed(true)
				pressTex:SetColorTexture(0.0, 0.0, 0.0, 0.16)
				pressTex:Show()
			end)
			b:SetScript("OnMouseUp", function(self)
				self._pressed = false
				if not self._pulsing then
					pressTex:Hide()
					setLabelPressed(false)
				end
				applyStyle(self)
			end)
			b:SetScript("PostClick", function(self)
				self:PlayPressPulse()
			end)
		else
			Theme.AttachTactileMicroUX(b, {
				hoverTex = hoverTex,
				hoverAlpha = 0.14,
				hoverInDur = 0.09,
				targets = { fs },
			})
		end
		return b
	end
end)()

-- Sales/Day v2 shared pure-ASCII formatter and tooltip renderer (0 file-scope locals)
do
	Theme.SALES_COLUMN_HINT = "Estimated daily units sold on your realm from hourly AH snapshots. "
		.. "Under 24h of data builds up toward 1 full day each hour; after 24h it averages across tracked days (up to 7d). "
		.. "Personal sales only raise the floor. Blizzard's API has no sales log; hover for the breakdown."

	local function finiteNum(v)
		if type(v) == "number" and v == v and v >= 0 and v < math.huge then
			return v
		end
		return nil
	end

	local function fmtRate(v)
		local n = tonumber(v)
		if not n or n ~= n or n == math.huge or n == -math.huge or n <= 0 then
			return "0.0"
		end
		if n < 0.05 then
			return "<0.1"
		end
		return string.format("%.1f", n)
	end

	local function fmtObsHoursTag(h)
		local v = finiteNum(h) or 0
		if v < 1 then
			return "<1h"
		end
		return string.format("%dh", math.floor(v + 0.5))
	end

	local function fmtIntComma(n)
		local s = tostring(math.max(0, math.floor((tonumber(n) or 0) + 0.5)))
		local k
		while true do
			s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
			if k == 0 then break end
		end
		return s
	end

	local function fmtRateComma(v)
		local s = fmtRate(v)
		local intPart, fracPart = string.match(s, "^(%-?%d+)(%.%d+)$")
		if intPart then
			return fmtIntComma(tonumber(intPart) or 0) .. fracPart
		end
		return s
	end

	function Theme.FormatAgeShort(ageSec)
		if type(ageSec) ~= "number" or ageSec ~= ageSec or ageSec < 0 or ageSec == math.huge then
			return nil
		end
		local s = math.floor(ageSec + 0.5)
		if s < 60 then
			return "<1m ago"
		end
		local mins = math.floor(s / 60)
		if mins < 60 then
			return string.format("%dm ago", mins)
		end
		local hours = math.floor(mins / 60)
		local remM = mins % 60
		if hours < 24 then
			return string.format("%dh %dm ago", hours, remM)
		end
		local days = math.floor(hours / 24)
		local remH = hours % 24
		return string.format("%dd %dh ago", days, remH)
	end

	local function addDouble(out, left, right, lr, lg, lb, rr, rg, rb)
		out[#out + 1] = {
			kind = "double",
			left = left,
			right = right,
			lr = lr or 0.72, lg = lg or 0.72, lb = lb or 0.76,
			rr = rr or 1.00, rg = rg or 1.00, rb = rb or 1.00,
		}
	end

	local function addLine(out, txt, r, g, b, wrap)
		out[#out + 1] = {
			kind = "line",
			text = txt,
			r = r or 0.80, g = g or 0.86, b = b or 0.94,
			wrap = (wrap ~= false),
		}
	end

	local function resolveInfoForDisplay(itemID, opts)
		local row = (type(opts) == "table" and type(opts.row) == "table") and opts.row or nil
		local econKey = type(opts) == "table" and opts.econKey or nil
		local id = tonumber(itemID)
		local raw = (id and id > 0 and ns.GetSalesDisplayInfo) and ns.GetSalesDisplayInfo(id, econKey) or nil
		local info = {}
		if type(raw) == "table" then
			for k, v in pairs(raw) do info[k] = v end
		else
			local rowSales = row and (finiteNum(row.salesPerDay) or finiteNum(row.dailySold)) or nil
			local rowScope = row and type(row.salesScope) == "string" and row.salesScope ~= "" and row.salesScope or nil
			local rowWinH = row and (finiteNum(row.salesWindowHours)
				or (finiteNum(row.salesWindowDays) and row.salesWindowDays * 24)) or 0
			info.itemID = id
			info.econKey = econKey
			info.salesPerDay = rowSales
			info.marketDailySold = row and finiteNum(row.marketSalesPerDay) or rowSales
			info.personalDailySold = row and finiteNum(row.personalSalesPerDay) or 0
			if rowSales ~= nil then
				if rowScope == "Your AH Sales (Floor)" or rowScope == "Personal" then
					info.sourceKey = "personal_floor"
					info.scopeLabel = "Your AH Sales (Floor)"
					info.shortScopeLabel = "Your Sales Floor"
					info.confidenceLabel = "Medium"
					info.windowTag = "7d personal min"
					info.shortWindowTag = "7d personal"
					info.isPersonalFloored = true
				elseif rowScope == "Local AH Scans (Est.)" or rowScope == "Local Scan" then
					info.sourceKey = "local_scan"
					info.scopeLabel = "Local AH Scans (Est.)"
					info.shortScopeLabel = "Local Scan"
					info.confidenceLabel = "Low"
					info.windowTag = "2 scan pairs"
					info.shortWindowTag = "2 scan pairs"
				else
					info.sourceKey = (rowSales == 0 and rowScope == "AH Snapshots (0 sold)") and "snapshot_zero" or "snapshot"
					info.scopeLabel = rowScope or "AH Snapshots (Est.)"
					info.shortScopeLabel = (info.sourceKey == "snapshot_zero") and "AH Snap 0" or "AH Snap Est."
					info.confidenceLabel = (rowWinH >= 72) and "High" or ((rowWinH >= 24) and "Medium" or "Day 1")
					if rowWinH < 48 then
						local hTag = fmtObsHoursTag(rowWinH)
						info.windowTag = hTag .. " tracked"
						info.shortWindowTag = hTag
					elseif rowWinH < 144 then
						local dStr = string.format("%.1fd", rowWinH / 24)
						info.windowTag = dStr .. " tracked"
						info.shortWindowTag = dStr
					else
						info.windowTag = "7d avg"
						info.shortWindowTag = "7d avg"
					end
				end
			else
				info.sourceKey = "none"
				info.scopeLabel = "No data"
				info.shortScopeLabel = "No data"
				info.confidenceLabel = "None"
				info.windowTag = "No data"
				info.shortWindowTag = "No data"
			end
			info.itemObsHours = rowWinH
			info.snapRaw7d = 0
			info.velocityObsHours = 0
			info.personalSold7d = 0
			info.personalExpired7d = 0
		end
		if row then
			local rSold = finiteNum(row.personalSold7d)
			local rExp = finiteNum(row.personalExpired7d)
			if rSold and rSold > (info.personalSold7d or 0) then info.personalSold7d = rSold end
			if rExp and rExp > (info.personalExpired7d or 0) then info.personalExpired7d = rExp end
			if info.personalSellThrough == nil and finiteNum(row.personalSellThrough) then
				info.personalSellThrough = row.personalSellThrough
			end
			if info.personalCancelChurn == nil and finiteNum(row.personalCancelChurn) then
				info.personalCancelChurn = row.personalCancelChurn
			end
			local rPersonalDaily = finiteNum(row.personalSalesPerDay)
				or ((info.personalSold7d or 0) > 0 and (info.personalSold7d / 7) or nil)
			if rPersonalDaily and rPersonalDaily > (info.personalDailySold or 0) then
				info.personalDailySold = rPersonalDaily
			end
			local rowSales = finiteNum(row.salesPerDay)
			if row.salesScope == "Your AH Sales (Floor)" and rowSales and rowSales > 0
				and (info.salesPerDay == nil or rowSales > info.salesPerDay) then
				info.marketDailySold = info.marketDailySold or info.salesPerDay
				info.salesPerDay = rowSales
				info.sourceKey = "personal_floor"
				info.scopeLabel = "Your AH Sales (Floor)"
				info.shortScopeLabel = "Your Sales Floor"
				info.confidenceLabel = ((info.personalSold7d or 0) >= 5) and "High" or "Medium"
				info.windowTag = "7d personal min"
				info.shortWindowTag = "7d personal"
				info.isPersonalFloored = true
				info.isCollecting = false
			end
		end
		return info
	end

	function Theme.BuildSalesPerDayLines(itemID, opts)
		opts = (type(opts) == "table") and opts or {}
		local mode = (opts.mode == "detailed") and "detailed" or "compact"
		local info = resolveInfoForDisplay(itemID, opts)
		local srcKey = info.sourceKey or "none"
		local sales = finiteNum(info.salesPerDay)
		local scopeLabel = info.scopeLabel or "No data"
		local confLabel = info.confidenceLabel or "None"
		local winTag = info.windowTag or "No data"
		local shortWinTag = info.shortWindowTag or winTag
		local ageStr = (info.snapAgeSec ~= nil) and Theme.FormatAgeShort(info.snapAgeSec) or nil
		local isSnapBacked = (srcKey == "snapshot" or srcKey == "snapshot_zero" or srcKey == "snapshot_stale" or srcKey == "collecting")
		local pSold = finiteNum(info.personalSold7d) or 0
		local pExp = finiteNum(info.personalExpired7d) or 0
		local pST = finiteNum(info.personalSellThrough)
		local pDaily = finiteNum(info.personalDailySold) or (pSold > 0 and (pSold / 7) or 0)
		local numMade = math.max(1, math.floor((tonumber(opts.numMade) or 1) + 0.5))
		local out = {}

		if mode == "compact" then
			local obsH = finiteNum(info.itemObsHours) or 0
			local obsTag = fmtObsHoursTag(obsH)
			local valStr
			local vr, vg, vb = 0.50, 0.90, 1.00
			if sales ~= nil then
				if (srcKey == "snapshot" or srcKey == "snapshot_zero" or srcKey == "snapshot_stale") and obsH < 24 then
					valStr = string.format("%s/d (Last 24h - %s)", fmtRate(sales), obsTag)
				else
					valStr = string.format("%s/d (%s - %s)", fmtRate(sales), confLabel, shortWinTag)
				end
				if numMade > 1 and sales > 0 then
					valStr = valStr .. string.format(" (~%s crafts/d at %dx)", fmtRate(sales / numMade), numMade)
				end
				if srcKey == "snapshot_stale" or srcKey == "local_scan" then
					vr, vg, vb = 1.00, 0.80, 0.35
				end
			elseif srcKey == "collecting" then
				valStr = string.format("Building day 1 (%s)", obsTag)
				vr, vg, vb = 1.00, 0.80, 0.35
			else
				valStr = "No data"
				vr, vg, vb = 0.65, 0.65, 0.70
			end
			addDouble(out, "Est. Sales/Day", valStr, 0.72, 0.72, 0.76, vr, vg, vb)

			local srcRight = scopeLabel
			if isSnapBacked and ageStr then
				srcRight = srcRight .. " (" .. ageStr .. ")"
			end
			if info.has24h and obsH >= 24 and finiteNum(info.est24hSold) ~= nil and (srcKey == "snapshot" or srcKey == "snapshot_stale") then
				srcRight = srcRight .. string.format(" | 24h: %s/d", fmtRate(info.est24hSold))
			end
			addDouble(out, "  Source", srcRight, 0.64, 0.68, 0.74, 0.86, 0.92, 1.00)

			if pSold > 0 or pExp > 0 then
				local pDetail = {}
				if pDaily > 0 then
					pDetail[#pDetail + 1] = fmtRate(pDaily) .. "/d"
				end
				if pST ~= nil then
					local pct = (pST <= 1) and (pST * 100) or pST
					pDetail[#pDetail + 1] = string.format("%.0f%% ST", pct)
				end
				local pStr = string.format("%d sold / %d exp", math.floor(pSold + 0.5), math.floor(pExp + 0.5))
				if #pDetail > 0 then
					pStr = pStr .. " (" .. table.concat(pDetail, ", ") .. ")"
				end
				addDouble(out, "  Your AH (7d)", pStr, 0.64, 0.68, 0.74, 0.82, 0.92, 1.00)
			end

			if opts.shiftHint == "cell" then
				addLine(out, "  Hover Sales/d cell for breakdown", 0.55, 0.78, 0.96, true)
			elseif opts.shiftHint == true then
				addLine(out, "  Hold Shift for Sales/d breakdown", 0.55, 0.78, 0.96, true)
			elseif type(opts.shiftHint) == "string" and opts.shiftHint ~= "" then
				addLine(out, opts.shiftHint, 0.55, 0.78, 0.96, true)
			end
			return out
		end

		-- Detailed mode (minimal key-value layout)
		local headline, hr, hg, hb
		if sales ~= nil then
			headline = string.format("%s / day", fmtRate(sales))
			hr, hg, hb = (srcKey == "snapshot_stale" and 1.00 or 0.50), (srcKey == "snapshot_stale" and 0.78 or 0.92), (srcKey == "snapshot_stale" and 0.35 or 1.00)
		elseif srcKey == "collecting" then
			headline = "Collecting..."
			hr, hg, hb = 1.00, 0.80, 0.35
		else
			headline = "No data"
			hr, hg, hb = 0.65, 0.65, 0.70
		end
		addDouble(out, "Est. Sales / Day", headline, 0.82, 0.86, 0.92, hr, hg, hb)

		if numMade > 1 and sales ~= nil and sales > 0 then
			addDouble(out, "Crafts / Day",
				string.format("~%s / day (%dx output)", fmtRate(sales / numMade), numMade),
				0.72, 0.76, 0.82, 0.85, 0.94, 1.00)
		end

		local srcVal = scopeLabel
		if isSnapBacked and ageStr then
			srcVal = srcVal .. " | " .. ageStr
		end
		addDouble(out, "Source", srcVal, 0.72, 0.76, 0.82, 0.92, 0.96, 1.00)

		local obsH = finiteNum(info.itemObsHours) or 0
		local obsTag = fmtObsHoursTag(obsH)
		local windowVal
		if srcKey == "snapshot" or srcKey == "snapshot_zero" or srcKey == "snapshot_stale" then
			local statusTag = (srcKey == "snapshot_stale") and "Stale" or confLabel
			if obsH < 24 then
				windowVal = string.format("Last 24h (%s collected)", obsTag)
			elseif obsH >= 144 then
				windowVal = string.format("7-day avg | %s", statusTag)
			else
				windowVal = string.format("%.1f-day avg | %s", obsH / 24.0, statusTag)
			end
		elseif srcKey == "local_scan" then
			windowVal = string.format("%s | %s", winTag, confLabel)
		elseif srcKey == "personal_floor" then
			windowVal = string.format("7d personal floor | %s", confLabel)
		elseif srcKey == "tsm" then
			windowVal = "Regional avg | Opt-In"
		elseif srcKey == "collecting" then
			windowVal = string.format("Last 24h (%s collected)", obsTag)
		else
			windowVal = "No data"
		end
		addDouble(out, "Window", windowVal, 0.72, 0.76, 0.82, 0.92, 0.96, 1.00)

		if info.has24h and obsH >= 24 and finiteNum(info.est24hSold) ~= nil and (srcKey == "snapshot" or srcKey == "snapshot_stale") then
			local paceStr
			if sales and sales > 0 then
				local rawPct = ((info.est24hSold - sales) / sales) * 100
				local pct = (rawPct >= 0) and math.floor(rawPct + 0.5) or -math.floor(-rawPct + 0.5)
				if pct == 0 then
					paceStr = string.format("%s / day (0%%)", fmtRate(info.est24hSold))
				else
					paceStr = string.format("%s / day (%+d%%)", fmtRate(info.est24hSold), pct)
				end
			else
				paceStr = string.format("%s / day", fmtRate(info.est24hSold))
			end
			addDouble(out, "Last 24h", paceStr, 0.72, 0.76, 0.82, 0.70, 0.94, 1.00)
		end

		addLine(out, " ", 1, 1, 1, false)
		local raw7d = math.floor((finiteNum(info.snapRaw7d) or 0) + 0.5)
		if srcKey == "snapshot" or srcKey == "snapshot_stale" then
			if srcKey == "snapshot_stale" then
				addDouble(out, "Status", string.format("Snapshot >48h old (%s)", ageStr or ">48h ago"),
					0.72, 0.76, 0.82, 1.00, 0.78, 0.35)
			end
			if finiteNum(info.estSold) ~= nil and finiteNum(info.denomHours) ~= nil and info.denomHours > 0 then
				if obsH < 24 then
					addDouble(out, string.format("Removed from AH (%s)", obsTag), fmtIntComma(raw7d),
						0.72, 0.76, 0.82, 0.92, 0.96, 1.00)
					addDouble(out, "Est. Sold (filtered)", fmtRateComma(info.estSold),
						0.72, 0.76, 0.82, 0.92, 0.96, 1.00)
					addDouble(out, "Calculation",
						string.format("%s / 1 day = %s /day", fmtRateComma(info.estSold), fmtRate(sales or 0)),
						0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
				else
					local daysVal = info.denomHours / 24.0
					local daysTag = (daysVal >= 6.95 and daysVal <= 7.05) and "7d" or string.format("%.1fd", daysVal)
					addDouble(out, string.format("Removed from AH (%s)", daysTag), fmtIntComma(raw7d),
						0.72, 0.76, 0.82, 0.92, 0.96, 1.00)
					addDouble(out, "Est. Sold (filtered)", fmtRateComma(info.estSold),
						0.72, 0.76, 0.82, 0.92, 0.96, 1.00)
					addDouble(out, "Calculation",
						string.format("%s / %.1fd = %s /day", fmtRateComma(info.estSold), daysVal, fmtRate(sales or 0)),
						0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
				end
			else
				addDouble(out, string.format("Removed from AH (%s)", obsTag), fmtIntComma(raw7d),
					0.72, 0.76, 0.82, 0.92, 0.96, 1.00)
				addDouble(out, "Calculation", string.format("Cancel-filtered = %s /day", fmtRate(sales or 0)),
					0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
			end
		elseif srcKey == "snapshot_zero" then
			local zeroTag = (obsH >= 144) and "7d" or (obsH >= 24 and string.format("%.1fd", obsH / 24.0) or obsTag)
			addDouble(out, string.format("Removed from AH (%s)", zeroTag), "0",
				0.72, 0.76, 0.82, 0.92, 0.96, 1.00)
			addDouble(out, "Calculation", "0 sales observed = 0.0 /day",
				0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
		elseif srcKey == "local_scan" then
			addDouble(out, "Calculation", "Supply drops (" .. winTag .. ")",
				0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
		elseif srcKey == "personal_floor" then
			local mkt = finiteNum(info.marketDailySold)
			if mkt ~= nil then
				addDouble(out, "Realm Estimate", fmtRate(mkt) .. " / day",
					0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
			end
			addDouble(out, "Calculation", string.format("Your 7d sales (%s/d) set floor", fmtRate(sales or 0)),
				0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
		elseif srcKey == "tsm" then
			addDouble(out, "Calculation", "Opt-in TSM regional avg",
				0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
		elseif srcKey == "collecting" then
			addDouble(out, "Calculation", string.format("Building day 1 (%s)", obsTag),
				0.72, 0.76, 0.82, 1.00, 0.80, 0.35)
		else
			addDouble(out, "Calculation", "No AH snapshots or scans yet",
				0.72, 0.76, 0.82, 0.74, 0.78, 0.84)
		end

		if pSold > 0 or pExp > 0 then
			addLine(out, " ", 1, 1, 1, false)
			local pDetail = {}
			if pDaily > 0 then
				pDetail[#pDetail + 1] = fmtRate(pDaily) .. "/d"
			end
			if pST ~= nil then
				local pct = (pST <= 1) and (pST * 100) or pST
				pDetail[#pDetail + 1] = string.format("%.0f%%", pct)
			end
			local pStr = string.format("%d sold / %d exp", math.floor(pSold + 0.5), math.floor(pExp + 0.5))
			if #pDetail > 0 then
				pStr = pStr .. " (" .. table.concat(pDetail, ", ") .. ")"
			end
			addDouble(out, "Your AH (7d)", pStr, 0.72, 0.76, 0.82, 0.86, 0.94, 1.00)
			if not info.isPersonalFloored and pDaily > 0 and sales and sales > 0 then
				addDouble(out, "Your Share",
					string.format("%.1f%% realm", math.min(100.0, (pDaily / sales) * 100)),
					0.72, 0.76, 0.82, 0.68, 0.94, 0.78)
			end
		end

		addLine(out, " ", 1, 1, 1, false)
		addLine(out,
			"Disclaimer: Estimated from Blizzard AH snapshots (no actual sales numbers are available).",
			0.64, 0.70, 0.78, true)
		return out
	end

	function Theme.AddSalesPerDayBlock(tip, itemID, opts)
		if not tip then return end
		opts = (type(opts) == "table") and opts or {}
		local standalone = (opts.owner ~= nil)
		if standalone then
			if tip.SetOwner then tip:SetOwner(opts.owner, opts.anchor or "ANCHOR_RIGHT") end
			if tip.ClearLines then tip:ClearLines() end
			local title = (type(opts.title) == "string" and opts.title ~= "" and opts.title)
				or (itemID and ns.ItemName and ns.ItemName(itemID))
				or (itemID and ("Item #" .. tostring(itemID)) or "Estimated Realm Sales")
			if tip.AddLine then tip:AddLine(title, 1.00, 0.82, 0.00) end
		end
		local lines = Theme.BuildSalesPerDayLines(itemID, opts)
		for i = 1, #lines do
			local ln = lines[i]
			if ln.kind == "double" and tip.AddDoubleLine then
				tip:AddDoubleLine(ln.left, ln.right, ln.lr, ln.lg, ln.lb, ln.rr, ln.rg, ln.rb)
			elseif tip.AddLine then
				tip:AddLine(ln.text, ln.r, ln.g, ln.b, ln.wrap)
			end
		end
		if standalone then
			if Theme.LiftTooltip then Theme.LiftTooltip(tip) end
			if tip.Show then tip:Show() end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Unified Cross-Addon Craft-vs-Flip & Risk Badge Spec (ns.BadgeSpec)
-- Pre-allocated once at addon load (+0 top-level locals, OP_SETGLOBAL = 0, +0.000000 KB/lookup).
-- Pure ASCII. WCAG >= 4.5:1 on both Dark (#0E131B / #1C1C1E / #2C2C2E) and Light (#FFFFFF / #F2F2F7 / #E5E5EA).
---------------------------------------------------------------------------------------------------
do
	local TONE_DARK = {
		craft  = { bg = { 0.460, 0.240, 0.820, 0.24 }, brd = { 0.655, 0.545, 0.980, 0.62 }, txt = { 0.867, 0.827, 1.000, 1.00 }, hex = "ddd3ff", cff = "|cffddd3ff" },
		buy    = { bg = { 0.063, 0.725, 0.506, 0.18 }, brd = { 0.063, 0.725, 0.506, 0.55 }, txt = { 0.820, 0.980, 0.898, 1.00 }, hex = "d1fae5", cff = "|cffd1fae5" },
		buymat = { bg = { 0.078, 0.722, 0.651, 0.18 }, brd = { 0.220, 0.741, 0.973, 0.55 }, txt = { 0.800, 0.984, 0.945, 1.00 }, hex = "ccfbf1", cff = "|cffccfbf1" },
		vend   = { bg = { 0.780, 0.560, 0.100, 0.20 }, brd = { 0.988, 0.827, 0.302, 0.56 }, txt = { 1.000, 0.922, 0.620, 1.00 }, hex = "ffeb9e", cff = "|cffffeb9e" },
		info   = { bg = { 0.220, 0.741, 0.973, 0.16 }, brd = { 0.220, 0.741, 0.973, 0.48 }, txt = { 0.878, 0.949, 0.996, 1.00 }, hex = "e0f2fe", cff = "|cffe0f2fe" },
		warn   = { bg = { 0.961, 0.620, 0.043, 0.20 }, brd = { 0.984, 0.749, 0.141, 0.68 }, txt = { 1.000, 0.882, 0.451, 1.00 }, hex = "ffe173", cff = "|cffffe173" },
		danger = { bg = { 0.957, 0.247, 0.369, 0.22 }, brd = { 0.984, 0.443, 0.522, 0.80 }, txt = { 1.000, 0.812, 0.847, 1.00 }, hex = "ffcfd8", cff = "|cffffcfd8" },
		muted  = { bg = { 0.145, 0.188, 0.255, 0.55 }, brd = { 0.337, 0.431, 0.557, 0.60 }, txt = { 0.780, 0.835, 0.902, 1.00 }, hex = "c7d5e6", cff = "|cffc7d5e6" },
	}

	local TONE_LIGHT = {
		craft  = { bg = { 0.440, 0.160, 0.700, 0.13 }, brd = { 0.440, 0.160, 0.700, 0.55 }, txt = { 0.380, 0.110, 0.620, 1.00 }, hex = "611c9e", cff = "|cff611c9e" },
		buy    = { bg = { 0.000, 0.480, 0.180, 0.12 }, brd = { 0.000, 0.480, 0.180, 0.55 }, txt = { 0.000, 0.380, 0.133, 1.00 }, hex = "006122", cff = "|cff006122" },
		buymat = { bg = { 0.030, 0.440, 0.540, 0.12 }, brd = { 0.030, 0.440, 0.540, 0.55 }, txt = { 0.024, 0.333, 0.431, 1.00 }, hex = "06556e", cff = "|cff06556e" },
		vend   = { bg = { 0.680, 0.380, 0.000, 0.12 }, brd = { 0.680, 0.380, 0.000, 0.55 }, txt = { 0.451, 0.282, 0.000, 1.00 }, hex = "734800", cff = "|cff734800" },
		info   = { bg = { 0.000, 0.384, 0.800, 0.11 }, brd = { 0.000, 0.384, 0.800, 0.50 }, txt = { 0.000, 0.302, 0.659, 1.00 }, hex = "004da8", cff = "|cff004da8" },
		warn   = { bg = { 0.740, 0.360, 0.000, 0.13 }, brd = { 0.740, 0.360, 0.000, 0.62 }, txt = { 0.510, 0.231, 0.000, 1.00 }, hex = "823b00", cff = "|cff823b00" },
		danger = { bg = { 0.780, 0.110, 0.150, 0.13 }, brd = { 0.722, 0.078, 0.102, 0.72 }, txt = { 0.620, 0.059, 0.082, 1.00 }, hex = "9e0f15", cff = "|cff9e0f15" },
		muted  = { bg = { 0.235, 0.235, 0.263, 0.09 }, brd = { 0.235, 0.235, 0.263, 0.32 }, txt = { 0.251, 0.267, 0.302, 1.00 }, hex = "40444d", cff = "|cff40444d" },
	}

	local BADGE_TEXT = {
		ACT_CRAFT       = "CRAFT",
		ACT_FLIP        = "FLIP",
		ACT_DIP         = "DIP",
		ACT_BUY_MAT     = "BUY <MAT",
		ACT_VEND        = "VEND",
		ACT_DE          = "DE",
		ACT_EVENT       = "EVENT",
		MOAT_M0         = "M0 OPEN",
		MOAT_M1         = "M1 PAT",
		MOAT_M2_REP     = "M2 REP",
		MOAT_M2_BOP     = "M2 BOP",
		MOAT_M3_CD      = "M3 CD",
		RISK_FEEDER     = "FEEDER",
		RISK_BELOW_BE   = "BELOW BE",
		RISK_DEP_TRAP   = "DEP TRAP",
		RISK_LVL_DUMP   = "LVL DUMP",
		RISK_UNOWNED    = "UNOWNED",
		RISK_REP_LOCK   = "REP LOCK",
		RISK_BAIT_1     = "BAIT #1",
		RISK_WICK_UP    = "WICK UP",
		RISK_WICK_DN    = "WICK DN",
		RISK_MKT_DROP   = "MKT DROP",
		RISK_WAR        = "WAR",
		RISK_CRWD       = "CRWD",
		RISK_WASH       = "WASH",
		RISK_CAP        = "CAP",
		RISK_NO_SUF     = "NO SUF",
		RISK_BASE_PRIOR = "NO SUF",
		RISK_HIGH_UC    = "HIGH UC",
		RISK_WICK       = "WICK",
		RISK_MAT_WICK   = "MAT WICK",
	}

	local BADGE_TEXT_SHORT = {
		ACT_CRAFT       = "CRF",
		ACT_FLIP        = "FLP",
		ACT_DIP         = "DIP",
		ACT_BUY_MAT     = "<MAT",
		ACT_VEND        = "VND",
		ACT_DE          = "DE",
		ACT_EVENT       = "EVT",
		MOAT_M0         = "M0",
		MOAT_M1         = "M1",
		MOAT_M2_REP     = "M2R",
		MOAT_M2_BOP     = "M2B",
		MOAT_M3_CD      = "M3",
		RISK_FEEDER     = "FDR",
		RISK_BELOW_BE   = "<BE",
		RISK_DEP_TRAP   = "DEP",
		RISK_LVL_DUMP   = "LVL",
		RISK_UNOWNED    = "NO RCP",
		RISK_REP_LOCK   = "REP",
		RISK_BAIT_1     = "BAIT",
		RISK_WICK_UP    = "WK+",
		RISK_WICK_DN    = "WK-",
		RISK_MKT_DROP   = "DROP",
		RISK_WAR        = "WAR",
		RISK_CRWD       = "CRWD",
		RISK_WASH       = "WASH",
		RISK_CAP        = "CAP",
		RISK_NO_SUF     = "SUF?",
		RISK_BASE_PRIOR = "SUF?",
		RISK_HIGH_UC    = "UC!",
		RISK_WICK       = "WICK",
		RISK_MAT_WICK   = "MWK",
	}

	local BADGE_TONE_KEY = {
		ACT_CRAFT       = "craft",
		ACT_FLIP        = "buy",
		ACT_DIP         = "buy",
		ACT_BUY_MAT     = "buymat",
		ACT_VEND        = "vend",
		ACT_DE          = "info",
		ACT_EVENT       = "warn",
		MOAT_M0         = "muted",
		MOAT_M1         = "info",
		MOAT_M2_REP     = "craft",
		MOAT_M2_BOP     = "craft",
		MOAT_M3_CD      = "vend",
		RISK_FEEDER     = "danger",
		RISK_BELOW_BE   = "danger",
		RISK_DEP_TRAP   = "danger",
		RISK_LVL_DUMP   = "danger",
		RISK_UNOWNED    = "warn",
		RISK_REP_LOCK   = "warn",
		RISK_BAIT_1     = "warn",
		RISK_WICK_UP    = "warn",
		RISK_WICK_DN    = "warn",
		RISK_MKT_DROP   = "warn",
		RISK_WAR        = "danger",
		RISK_CRWD       = "warn",
		RISK_WASH       = "warn",
		RISK_CAP        = "info",
		RISK_NO_SUF     = "warn",
		RISK_BASE_PRIOR = "warn",
		RISK_HIGH_UC    = "warn",
		RISK_WICK       = "warn",
		RISK_MAT_WICK   = "warn",
	}

	local BADGE_TIP_LINE = {
		ACT_CRAFT       = "Action: Buy mats on AH and craft this item (do NOT buy finished item).",
		ACT_FLIP        = "Action: Buy finished item off AH and relist at target exit.",
		ACT_DIP         = "Action: Buy finished item off AH during a verified dip below clean 7D body.",
		ACT_BUY_MAT     = "Action: Buy finished item off AH (cheaper than crafting mats; verify not Leveling Dump).",
		ACT_VEND        = "Action: Buy finished item off AH and sell to an NPC vendor.",
		ACT_DE          = "Action: Buy finished item off AH and disenchant for mats.",
		ACT_EVENT       = "Action: Buy finished item off AH ahead of scheduled event demand.",
		MOAT_M0         = "Recipe Moat [M0 OPEN]: Trainer or open vendor recipe -- anyone can craft it.",
		MOAT_M1         = "Recipe Moat [M1 PAT]: Tradeable AH/world pattern -- moderate competition.",
		MOAT_M2_REP     = "Recipe Moat [M2 REP]: Reputation-gated recipe -- strong supply moat.",
		MOAT_M2_BOP     = "Recipe Moat [M2 BOP]: BoP drop or quest recipe -- strong supply moat.",
		MOAT_M3_CD      = "Recipe Moat [M3 CD]: Cooldown or BoP-reagent gated -- tightest supply moat.",
		RISK_FEEDER     = "Risk [FEEDER]: Spot/target is at or above open craft cost -- buying feeds rival crafters.",
		RISK_BELOW_BE   = "Risk [BELOW BE]: Net AH payout is below your tracked unit cost.",
		RISK_DEP_TRAP   = "Risk [DEP TRAP]: AH deposit eats >35% of margin (use 2h duration or skip).",
		RISK_LVL_DUMP   = "Risk [LVL DUMP]: Skill-up byproduct chronically dumped below mat cost.",
		RISK_UNOWNED    = "Gate [UNOWNED]: Recipe not learned on this character or tracked alts.",
		RISK_REP_LOCK   = "Gate [REP LOCK]: Unowned recipe requires faction reputation or BoP drop.",
		RISK_BAIT_1     = "Wick [BAIT #1]: Ask #1 is a thin lowball bait listing (<10% depth, <=80% of Ask #2).",
		RISK_WICK_UP    = "Wick [WICK UP]: Ask #1, 7D avg, or key mat is inflated by a thin upward spike.",
		RISK_WICK_DN    = "Wick [WICK DN]: Spot Ask #1 is a thin downward outlier -- real market sits at Ask #2.",
		RISK_MKT_DROP   = "Warn [MKT DROP]: Heavy wall well below 7D body -- real price crash, not 1u bait.",
		RISK_WAR        = "Comp [WAR]: Active undercut war (high 8h undercut rate) -- use 8h duration or skip thin edges.",
		RISK_CRWD       = "Comp [CRWD]: Crowded market with heavy rival supply and slower fill odds.",
		RISK_WASH       = "Warn [WASH]: Suspicious velocity surge vs flat/falling price -- possible cancel/relist noise.",
		RISK_CAP        = "Warn [CAP]: Target price clamped against 30d history or NPC ceiling.",
		RISK_NO_SUF     = "Warn [NO SUF]: Priced from suffix-blind base item history (verify exact suffix).",
		RISK_BASE_PRIOR = "Warn [NO SUF]: Priced from suffix-blind base item history (verify exact suffix).",
		RISK_HIGH_UC    = "Comp [HIGH UC]: Heavy rival seller competition / frequent undercut pressure.",
		RISK_WICK       = "Wick [WICK]: Thin outlier listing filtered by anti-bait shield.",
		RISK_MAT_WICK   = "Wick [MAT WICK]: Key crafting reagent is spiked above its 7D body -- wait before crafting.",
	}

	local function makeDesc(key, prio, tier)
		local txt = BADGE_TEXT[key] or key
		local sht = BADGE_TEXT_SHORT[key] or txt
		return {
			key          = key,
			text         = txt,
			short        = sht,
			bracket      = "[" .. txt .. "]",
			bracketShort = "[" .. sht .. "]",
			tone         = BADGE_TONE_KEY[key] or "muted",
			tip          = BADGE_TIP_LINE[key] or "",
			priority     = prio,
			tier         = tier,
		}
	end

	local D_ACT_CRAFT   = makeDesc("ACT_CRAFT")
	local D_ACT_FLIP    = makeDesc("ACT_FLIP")
	local D_ACT_DIP     = makeDesc("ACT_DIP")
	local D_ACT_BUY_MAT = makeDesc("ACT_BUY_MAT")
	local D_ACT_VEND    = makeDesc("ACT_VEND")
	local D_ACT_DE      = makeDesc("ACT_DE")
	local D_ACT_EVENT   = makeDesc("ACT_EVENT")

	local ACTION_CHIPS = {
		CRAFT       = D_ACT_CRAFT,
		FLIP        = D_ACT_FLIP,
		DIP         = D_ACT_DIP,
		BUY_MAT     = D_ACT_BUY_MAT,
		VEND        = D_ACT_VEND,
		DE          = D_ACT_DE,
		EVENT       = D_ACT_EVENT,
		ACT_CRAFT   = D_ACT_CRAFT,
		ACT_FLIP    = D_ACT_FLIP,
		ACT_DIP     = D_ACT_DIP,
		ACT_BUY_MAT = D_ACT_BUY_MAT,
		ACT_VEND    = D_ACT_VEND,
		ACT_DE      = D_ACT_DE,
		ACT_EVENT   = D_ACT_EVENT,
	}

	local ACTION_LOOKUP = {
		CRAFT       = D_ACT_CRAFT,   Craft       = D_ACT_CRAFT,   craft       = D_ACT_CRAFT,   ACT_CRAFT   = D_ACT_CRAFT,
		FLIP        = D_ACT_FLIP,    Flip        = D_ACT_FLIP,    flip        = D_ACT_FLIP,    ACT_FLIP    = D_ACT_FLIP,
		DIP         = D_ACT_DIP,     Dip         = D_ACT_DIP,     dip         = D_ACT_DIP,     ACT_DIP     = D_ACT_DIP,
		BUY_MAT     = D_ACT_BUY_MAT, buy_mat     = D_ACT_BUY_MAT, ["BUY <MAT"] = D_ACT_BUY_MAT, ACT_BUY_MAT = D_ACT_BUY_MAT, BELOW_MAT = D_ACT_BUY_MAT,
		VEND        = D_ACT_VEND,    VENDOR      = D_ACT_VEND,    vendor      = D_ACT_VEND,    ACT_VEND    = D_ACT_VEND,
		DE          = D_ACT_DE,      de          = D_ACT_DE,      disenchant  = D_ACT_DE,      ACT_DE      = D_ACT_DE,
		EVENT       = D_ACT_EVENT,   CATALYST    = D_ACT_EVENT,   event       = D_ACT_EVENT,   ACT_EVENT   = D_ACT_EVENT,
	}

	local D_MOAT_M0     = makeDesc("MOAT_M0", nil, 0)
	local D_MOAT_M1     = makeDesc("MOAT_M1", nil, 1)
	local D_MOAT_M2_REP = makeDesc("MOAT_M2_REP", nil, 2)
	local D_MOAT_M2_BOP = makeDesc("MOAT_M2_BOP", nil, 2)
	local D_MOAT_M3_CD  = makeDesc("MOAT_M3_CD", nil, 3)

	local MOAT_TAGS = {
		[0]         = D_MOAT_M0,
		[1]         = D_MOAT_M1,
		[2]         = D_MOAT_M2_REP,
		[3]         = D_MOAT_M3_CD,
		M0          = D_MOAT_M0,
		M1          = D_MOAT_M1,
		M2          = D_MOAT_M2_REP,
		M2_REP      = D_MOAT_M2_REP,
		M2_BOP      = D_MOAT_M2_BOP,
		M3          = D_MOAT_M3_CD,
		M3_CD       = D_MOAT_M3_CD,
		MOAT_M0     = D_MOAT_M0,
		MOAT_M1     = D_MOAT_M1,
		MOAT_M2     = D_MOAT_M2_REP,
		MOAT_M2_REP = D_MOAT_M2_REP,
		MOAT_M2_BOP = D_MOAT_M2_BOP,
		MOAT_M3     = D_MOAT_M3_CD,
		MOAT_M3_CD  = D_MOAT_M3_CD,
	}

	-- Exact M4 Priority Risk Hierarchy:
	-- FEEDER > BELOW BE > DEP TRAP > LVL DUMP > UNOWNED > REP LOCK > BAIT #1 > WICK UP > WICK DN > MKT DROP > WAR > CRWD > WASH > CAP > NO SUF
	local RISK_ORDER = {
		"RISK_FEEDER",
		"RISK_BELOW_BE",
		"RISK_DEP_TRAP",
		"RISK_LVL_DUMP",
		"RISK_UNOWNED",
		"RISK_REP_LOCK",
		"RISK_BAIT_1",
		"RISK_WICK_UP",
		"RISK_WICK_DN",
		"RISK_MKT_DROP",
		"RISK_WAR",
		"RISK_CRWD",
		"RISK_WASH",
		"RISK_CAP",
		"RISK_NO_SUF",
	}

	local RISK_PRIORITY = {}
	local RISK_CHIPS = {}
	for idx = 1, #RISK_ORDER do
		local k = RISK_ORDER[idx]
		RISK_PRIORITY[k] = idx
		RISK_CHIPS[k] = makeDesc(k, idx)
	end
	local D_RISK_WICK     = makeDesc("RISK_WICK", 8)
	local D_RISK_MAT_WICK = makeDesc("RISK_MAT_WICK", 8)
	local D_RISK_HIGH_UC  = makeDesc("RISK_HIGH_UC", 12)
	RISK_CHIPS.RISK_BASE_PRIOR = RISK_CHIPS.RISK_NO_SUF
	RISK_CHIPS.RISK_WICK       = D_RISK_WICK
	RISK_CHIPS.RISK_MAT_WICK   = D_RISK_MAT_WICK
	RISK_CHIPS.RISK_HIGH_UC    = D_RISK_HIGH_UC
	RISK_PRIORITY.RISK_BASE_PRIOR = RISK_PRIORITY.RISK_NO_SUF
	RISK_PRIORITY.RISK_WICK       = 8
	RISK_PRIORITY.RISK_MAT_WICK   = 8
	RISK_PRIORITY.RISK_HIGH_UC    = 12

	local RISK_LOOKUP = {
		RISK_FEEDER     = RISK_CHIPS.RISK_FEEDER,   FEEDER        = RISK_CHIPS.RISK_FEEDER,   CRAFT_FEEDER = RISK_CHIPS.RISK_FEEDER,
		RISK_BELOW_BE   = RISK_CHIPS.RISK_BELOW_BE, BELOW_BE      = RISK_CHIPS.RISK_BELOW_BE, ["BELOW BE"] = RISK_CHIPS.RISK_BELOW_BE, below_breakeven = RISK_CHIPS.RISK_BELOW_BE,
		RISK_DEP_TRAP   = RISK_CHIPS.RISK_DEP_TRAP, DEP_TRAP      = RISK_CHIPS.RISK_DEP_TRAP, ["DEP TRAP"] = RISK_CHIPS.RISK_DEP_TRAP, DEPOSIT_TRAP = RISK_CHIPS.RISK_DEP_TRAP,
		RISK_LVL_DUMP   = RISK_CHIPS.RISK_LVL_DUMP, LVL_DUMP      = RISK_CHIPS.RISK_LVL_DUMP, ["LVL DUMP"] = RISK_CHIPS.RISK_LVL_DUMP, LEVELING_DUMP = RISK_CHIPS.RISK_LVL_DUMP, DUD_ROLL_DUMP = RISK_CHIPS.RISK_LVL_DUMP,
		RISK_UNOWNED    = RISK_CHIPS.RISK_UNOWNED,  UNOWNED       = RISK_CHIPS.RISK_UNOWNED,
		RISK_REP_LOCK   = RISK_CHIPS.RISK_REP_LOCK, REP_LOCK      = RISK_CHIPS.RISK_REP_LOCK, ["REP LOCK"] = RISK_CHIPS.RISK_REP_LOCK,
		RISK_BAIT_1     = RISK_CHIPS.RISK_BAIT_1,   BAIT_1        = RISK_CHIPS.RISK_BAIT_1,   ["BAIT #1"]  = RISK_CHIPS.RISK_BAIT_1,   BAIT = RISK_CHIPS.RISK_BAIT_1,
		RISK_WICK_UP    = RISK_CHIPS.RISK_WICK_UP,  WICK_UP       = RISK_CHIPS.RISK_WICK_UP,  ["WICK UP"]  = RISK_CHIPS.RISK_WICK_UP,
		RISK_WICK_DN    = RISK_CHIPS.RISK_WICK_DN,  WICK_DN       = RISK_CHIPS.RISK_WICK_DN,  ["WICK DN"]  = RISK_CHIPS.RISK_WICK_DN,
		RISK_MKT_DROP   = RISK_CHIPS.RISK_MKT_DROP, MKT_DROP      = RISK_CHIPS.RISK_MKT_DROP, ["MKT DROP"] = RISK_CHIPS.RISK_MKT_DROP,
		RISK_WAR        = RISK_CHIPS.RISK_WAR,      WAR           = RISK_CHIPS.RISK_WAR,
		RISK_CRWD       = RISK_CHIPS.RISK_CRWD,     CRWD          = RISK_CHIPS.RISK_CRWD,     CROWD        = RISK_CHIPS.RISK_CRWD,
		RISK_WASH       = RISK_CHIPS.RISK_WASH,     WASH          = RISK_CHIPS.RISK_WASH,
		RISK_CAP        = RISK_CHIPS.RISK_CAP,      CAP           = RISK_CHIPS.RISK_CAP,
		RISK_NO_SUF     = RISK_CHIPS.RISK_NO_SUF,   NO_SUF        = RISK_CHIPS.RISK_NO_SUF,   ["NO SUF"]   = RISK_CHIPS.RISK_NO_SUF,   RISK_BASE_PRIOR = RISK_CHIPS.RISK_NO_SUF, BASE_PRIOR = RISK_CHIPS.RISK_NO_SUF,
		RISK_HIGH_UC    = D_RISK_HIGH_UC,           HIGH_UC       = D_RISK_HIGH_UC,           ["HIGH UC"]  = D_RISK_HIGH_UC,
		RISK_WICK       = D_RISK_WICK,              WICK          = D_RISK_WICK,
		RISK_MAT_WICK   = D_RISK_MAT_WICK,          MAT_WICK      = D_RISK_MAT_WICK,          ["MAT WICK"] = D_RISK_MAT_WICK,
	}

	-- Pre-allocated 1-screen legend lines (mk-19 Sec 5) -> +0.000000 KB per BuildLegendLines() call
	local LEGEND_LINES = {
		{ kind = "section", text = "1. ACTION CHIPS (WHAT YOU DO)" },
		{ kind = "entry",   tag = "[CRAFT]",    tone = "craft",  desc = "Buy mats on AH and craft it. Do NOT buy finished item." },
		{ kind = "entry",   tag = "[FLIP]",     tone = "buy",    desc = "Buy finished item off AH and relist higher for net profit." },
		{ kind = "entry",   tag = "[DIP]",      tone = "buy",    desc = "Buy finished item off AH on a clean pullback below 7D body." },
		{ kind = "entry",   tag = "[BUY <MAT]", tone = "buymat", desc = "Buy finished item off AH (cheaper than crafting its mats)." },
		{ kind = "entry",   tag = "[VEND]",     tone = "vend",   desc = "Buy finished item off AH and sell to an NPC vendor." },
		{ kind = "entry",   tag = "[DE]",       tone = "info",   desc = "Buy finished item off AH and disenchant for mats." },
		{ kind = "section", text = "2. RECIPE MOAT TAGS (HOW HARD FOR RIVALS TO CRAFT)" },
		{ kind = "entry",   tag = "[M0 OPEN]",  tone = "muted",  desc = "Trainer/vendor recipe. Anyone can craft (weakest moat)." },
		{ kind = "entry",   tag = "[M1 PAT]",   tone = "info",   desc = "Tradeable AH/world pattern. Moderate competition." },
		{ kind = "entry",   tag = "[M2 REP]",   tone = "craft",  desc = "Reputation or BoP drop recipe. Strong supply moat." },
		{ kind = "entry",   tag = "[M3 CD]",    tone = "vend",   desc = "Cooldown or BoP-mat gated. Tightest supply moat." },
		{ kind = "section", text = "3. PRIORITY RISK & WICK WARNINGS (HIGHEST WINS)" },
		{ kind = "entry",   tag = "[FEEDER]",   tone = "danger", desc = "Buying/resetting above M0/M1 craft cost feeds rival crafters." },
		{ kind = "entry",   tag = "[BELOW BE]", tone = "danger", desc = "Sell payout is below your tracked unit break-even cost." },
		{ kind = "entry",   tag = "[DEP TRAP]", tone = "danger", desc = "AH deposit eats >35% of margin (use 2h duration or skip)." },
		{ kind = "entry",   tag = "[LVL DUMP]", tone = "danger", desc = "Skill-up byproduct chronically dumped below mat cost." },
		{ kind = "entry",   tag = "[UNOWNED]",  tone = "warn",   desc = "Recipe not learned on this character or tracked alts." },
		{ kind = "entry",   tag = "[REP LOCK]", tone = "warn",   desc = "Unowned recipe gated by faction rep or BoP drop." },
		{ kind = "entry",   tag = "[BAIT #1]",  tone = "warn",   desc = "Ask #1 is thin lowball bait -- real price is Ask #2." },
		{ kind = "entry",   tag = "[WICK UP]",  tone = "warn",   desc = "Ask #1, Next Tier, or mat price is a 1u upward spike." },
		{ kind = "entry",   tag = "[WICK DN]",  tone = "warn",   desc = "Spot price is a 1u downward dip -- do not panic dump." },
		{ kind = "entry",   tag = "[MKT DROP]", tone = "warn",   desc = "Deep lowball wall (>=10% depth) -- real price drop." },
		{ kind = "entry",   tag = "[WAR]",      tone = "danger", desc = "Active undercut war -- use 8h listing or skip thin edges." },
		{ kind = "entry",   tag = "[CRWD]",     tone = "warn",   desc = "Crowded listings / heavy rival seller competition." },
		{ kind = "entry",   tag = "[WASH]",     tone = "warn",   desc = "Suspicious velocity surge vs flat/falling price." },
		{ kind = "entry",   tag = "[CAP]",      tone = "info",   desc = "Target price clamped to 30d history or NPC ceiling." },
		{ kind = "entry",   tag = "[NO SUF]",   tone = "warn",   desc = "Base-item price prior (verify exact random suffix)." },
		{ kind = "note",    text = "Note: Buy Depth (Sniper/SuperList) = AH supply before a price wall; Recipe Moat (M0-M3) = recipe barrier." },
	}

	local function getAction(key)
		if key == nil then return nil end
		return ACTION_LOOKUP[key]
	end

	local function getRisk(key)
		if key == nil then return nil end
		return RISK_LOOKUP[key]
	end

	local function getMoat(tier, mask)
		if tier == nil then return nil end
		if tier == 2 and type(mask) == "number" then
			local hasRep = (math.floor(mask / 128) % 2 == 1) or (math.floor(mask / 64) % 2 == 1)
			local hasBop = (math.floor(mask / 32) % 2 == 1)
			if hasBop and not hasRep then
				return D_MOAT_M2_BOP
			end
			return D_MOAT_M2_REP
		end
		return MOAT_TAGS[tier]
	end

	local function getPalette(toneKey, isLight)
		local lightMode = isLight
		if lightMode == nil then
			lightMode = (Theme.GetMode and Theme.GetMode() == "light")
		end
		local tbl = lightMode and TONE_LIGHT or TONE_DARK
		return tbl[toneKey] or tbl.muted
	end

	local function buildLegendLines()
		return LEGEND_LINES
	end

	local function resolveBadge(key, isLight, compact)
		if key == nil then return nil, nil, nil, nil end
		local desc = ACTION_LOOKUP[key] or RISK_LOOKUP[key] or MOAT_TAGS[key]
		if not desc then
			local txt = compact and BADGE_TEXT_SHORT[key] or BADGE_TEXT[key]
			if not txt then return nil, nil, nil, nil end
			local tone = BADGE_TONE_KEY[key] or "muted"
			return txt, getPalette(tone, isLight), BADGE_TIP_LINE[key], nil
		end
		return compact and desc.short or desc.text, getPalette(desc.tone, isLight), desc.tip, desc
	end

	local BadgeSpec = {
		ACTION_CHIPS     = ACTION_CHIPS,
		MOAT_TAGS        = MOAT_TAGS,
		RISK_CHIPS       = RISK_CHIPS,
		RISK_ORDER       = RISK_ORDER,
		RISK_PRIORITY    = RISK_PRIORITY,
		BADGE_TEXT       = BADGE_TEXT,
		BADGE_TEXT_SHORT = BADGE_TEXT_SHORT,
		BADGE_TONE_KEY   = BADGE_TONE_KEY,
		BADGE_TIP_LINE   = BADGE_TIP_LINE,
		TONE_DARK        = TONE_DARK,
		TONE_LIGHT       = TONE_LIGHT,
		LEGEND_LINES     = LEGEND_LINES,
		GetAction        = getAction,
		GetRisk          = getRisk,
		GetMoat          = getMoat,
		GetPalette       = getPalette,
		BuildLegendLines = buildLegendLines,
		ResolveBadge     = resolveBadge,
	}

	ns.BadgeSpec = BadgeSpec
	Theme.BadgeSpec = BadgeSpec
end
