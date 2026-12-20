-- Goblin Finance Core Quantitative & Market Data Engine (Pure ASCII Lua 5.1)
-- 100% Real-Data-First MerchantMaster adapter (real SnapshotData h24/h7d/depth/vel + RealmMarketModel
-- macro + MerchantMasterDB ahDaily/ahSnapshots) with graceful offline anchored fallback, adaptive
-- technical indicator suite, true JdK RRG, Squarified Treemap, 8x8 Pearson Correlation + Jacobi PCA
-- + Meucci Eff. Bets, Stepped Pivots, 15-Signal Rating, Ask-Only AH Depth, and WoW: Forever Calendar.
local _, ns = ...

local M = {}
ns.GoblinFinanceModel = M

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
local sqrt, log, exp, sin, cos, pi = math.sqrt, math.log, math.exp, math.sin, math.cos, math.pi
local format, tostring, tonumber, type = string.format, tostring, tonumber, type
local ipairs, pairs, pcall, tsort = ipairs, pairs, pcall, table.sort

local C = {
    WARMUP_BARS = 50,
    DEEP_WARMUP_BARS = 60,
    VISIBLE_BARS = 65,
    AH_NET = 0.95,
    TECH_MA_DEADBAND = 0.0065,
    TECH_MACD_DEADBAND_RATIO = 0.0008,
    TECH_HIST_DEADBAND_RATIO = 0.0004,
    FOREVER_VENDOR_CAP_G = {
        [13468]  = 50.0, -- Black Lotus (Mister Graphed)
        [12363]  = 50.0, -- Arcane Crystal (Mister Graphed)
        [248819] = 50.0, -- Fel Crystal (Mister Graphed)
        [248822] = 50.0, -- Death Lotus (Mister Graphed)
    },
    COOLDOWN_RECIPE_IDS = {
        [14342] = true, -- Mooncloth
        [12360] = true, -- Arcanite Bar
        [15409] = true, -- Refined Deeprock Salt
    },
    MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" },
    DAYS_SHORT = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" },
    SECTOR_ORDER = { "Consumables", "Equipment", "Ores", "Skins", "Herbs", "Cloth", "Enchanting", "Elementals" },
    SECTOR_META = {
        Consumables = { name = "Consumables", fullName = "Consumables & Food", short = "CONS", macroSeg = "consumables", color = { 0.063, 0.725, 0.506, 1.0 }, hex = "10B981" },
        Equipment   = { name = "Equipment",   fullName = "Equipment & Gear",   short = "EQUP", macroSeg = "equipment",   color = { 0.388, 0.400, 0.945, 1.0 }, hex = "6366F1" },
        Ores        = { name = "Ores",        fullName = "Ores & Bars",        short = "ORES", macroSeg = "ores",        color = { 0.961, 0.620, 0.043, 1.0 }, hex = "F59E0B" },
        Skins       = { name = "Skins",       fullName = "Skins & Leather",    short = "SKIN", macroSeg = nil,           color = { 0.918, 0.345, 0.047, 1.0 }, hex = "EA580C" },
        Herbs       = { name = "Herbs",       fullName = "Herbs & Botanicals", short = "HERB", macroSeg = "herbs",       color = { 0.518, 0.800, 0.086, 1.0 }, hex = "84CC16" },
        Cloth       = { name = "Cloth",       fullName = "Cloth & Bags",       short = "CLTH", macroSeg = nil,           color = { 0.659, 0.333, 0.969, 1.0 }, hex = "A855F7" },
        Enchanting  = { name = "Enchanting",  fullName = "Enchanting & Orbs",  short = "ENCH", macroSeg = "enchanting",  color = { 0.220, 0.741, 0.973, 1.0 }, hex = "38BDF8" },
        Elementals  = { name = "Elementals",  fullName = "Elementals & Mats",  short = "ELEM", macroSeg = nil,           color = { 0.957, 0.247, 0.369, 1.0 }, hex = "F43F5E" },
    },
    VIEW1_TF = {
        ["24H"] = { key = "24H", label = "24H Real Hourly", vwapName = "VWAP(24H)", stepSec = 3600,  spanDays = 1,  maxBars = 65, isHourly = true,  volMult = 0.17, volDiv = 24.0, seedOff = 17 },
        ["7D"]  = { key = "7D",  label = "7D Real Daily",   vwapName = "VWAP(7D)",  stepSec = 86400, spanDays = 8,  maxBars = 8,  isHourly = false, volMult = 0.34, volDiv = 1.0,  seedOff = 33 },
        ["1M"]  = { key = "1M",  label = "1M Real Daily",   vwapName = "AVWAP",     stepSec = 86400, spanDays = 30, maxBars = 30, isHourly = false, volMult = 0.62, volDiv = 1.0,  seedOff = 51 },
        ["3M"]  = { key = "3M",  label = "3M Real Daily",   vwapName = "AVWAP",     stepSec = 86400, spanDays = 65, maxBars = 65, isHourly = false, volMult = 1.00, volDiv = 1.0,  seedOff = 0  },
        ["ALL"] = { key = "ALL", label = "ALL Real Daily",  vwapName = "AVWAP",     stepSec = 86400, spanDays = 65, maxBars = 65, isHourly = false, volMult = 1.00, volDiv = 1.0,  seedOff = 0  },
        -- Legacy aliases
        ["1D"]  = { key = "1D",  label = "24H Real Hourly", vwapName = "VWAP(24H)", stepSec = 3600,  spanDays = 1,  maxBars = 65, isHourly = true,  volMult = 0.17, volDiv = 24.0, seedOff = 17 },
        ["5D"]  = { key = "5D",  label = "7D Real Daily",   vwapName = "VWAP(7D)",  stepSec = 86400, spanDays = 7,  maxBars = 8,  isHourly = false, volMult = 0.34, volDiv = 1.0,  seedOff = 33 },
    },
    DEEP_TF = {
        ["15m"] = { key = "15m", stepSec = 900,    volScale = 0.42, volQtyScale = 0.14, seedOff = 101, pivLen = 24, activeLen = 4, refLbl = "PRIOR 24H H/L/C" },
        ["1H"]  = { key = "1H",  stepSec = 3600,   volScale = 0.65, volQtyScale = 0.34, seedOff = 202, pivLen = 24, activeLen = 4, refLbl = "PRIOR 24H H/L/C" },
        ["4H"]  = { key = "4H",  stepSec = 14400,  volScale = 1.00, volQtyScale = 1.00, seedOff = 0,   pivLen = 6,  activeLen = 3, refLbl = "PRIOR 24H H/L/C" },
        ["1D"]  = { key = "1D",  stepSec = 86400,  volScale = 1.55, volQtyScale = 4.80, seedOff = 303, pivLen = 7,  activeLen = 2, refLbl = "PRIOR 7D H/L/C" },
        ["1W"]  = { key = "1W",  stepSec = 604800, volScale = 2.25, volQtyScale = 26.0, seedOff = 404, pivLen = 7,  activeLen = 2, refLbl = "PRIOR 7D H/L/C" },
    },
    OFFLINE_EPOCH = 1796572800, -- 2026-12-06 16:00:00 UTC
    TIER1_LAUNCH_UTC = 1796857200, -- 2026-12-09 23:00:00 UTC (Dec 10 00:00 CET)
    DMF_FIRST_MON_DAY = { [1] = 9, [2] = 8, [3] = 7, [4] = 6, [5] = 5, [6] = 4, [7] = 10 },
    REGION_CFG = {
        EU = { utcOffset = 3600,   dstOffset = 7200,   resetUtcWday = 4, resetUtcHr = 4,  resetUtcMn = 0, primeWday = 4 },
        US = { utcOffset = -28800, dstOffset = -25200, resetUtcWday = 3, resetUtcHr = 15, resetUtcMn = 0, primeWday = 3 },
        KR = { utcOffset = 32400,  dstOffset = 32400,  resetUtcWday = 4, resetUtcHr = 23, resetUtcMn = 0, primeWday = 5 },
        TW = { utcOffset = 28800,  dstOffset = 28800,  resetUtcWday = 4, resetUtcHr = 23, resetUtcMn = 0, primeWday = 5 },
        CN = { utcOffset = 28800,  dstOffset = 28800,  resetUtcWday = 4, resetUtcHr = 23, resetUtcMn = 0, primeWday = 5 },
    },
    CORR_TICKERS = { "TITAN", "LOTUS", "ARCN", "HIDE", "PARM", "MOON", "GEE", "EWAT" },
    CORR_CLUSTER_SPLITS = { 2, 4, 6, 7 },
    RRG_KEY_TICKERS = {
        { sym = "LOTUS", color = { 0.753, 0.518, 0.988, 1.0 }, hex = "C084FC" },
        { sym = "ARCN",  color = { 0.984, 0.573, 0.235, 1.0 }, hex = "FB923C" },
        { sym = "PARM",  color = { 0.388, 0.702, 0.980, 1.0 }, hex = "63B3FA" },
    },
    FLAGSHIPS = {
        -- 1. Herbs (5)
        {
            sym = "LOTUS", itemID = 13468, name = "Black Lotus", sector = "Herbs",
            exchange = "AZX | Herbalism Reagent", craftLabel = "Flask Craft ROI",
            targetLast = 28.50, baseVol = 365, lastVolMult = 1.46,
            tick = 0.10, seed = 7319,
            primary = true, regime = "trend_up", drift = 0.0052, vol = 0.025, lastDayBias = 0.045,
            load = { raid = 0.76, herb = 0.50, craft = 0.04, ench = 0.04, elem = -0.22, equip = 0.06, idio = 0.34 },
        },
        {
            sym = "DRMF", itemID = 13463, name = "Dreamfoil", sector = "Herbs",
            exchange = "AZX | Herbalism Reagent", craftLabel = "Elixir Craft ROI",
            targetLast = 0.87, baseVol = 29600, lastVolMult = 0.86,
            tick = 0.01, seed = 8811,
            primary = true, regime = "range", drift = -0.0022, vol = 0.019, lastDayBias = -0.009,
            load = { raid = 0.28, herb = 0.80, craft = 0.02, ench = 0.04, elem = -0.16, equip = 0.04, idio = 0.38 },
        },
        {
            sym = "GROM", itemID = 8846, name = "Gromsblood", sector = "Herbs",
            exchange = "AZX | Herbalism Reagent", craftLabel = "Flask Craft ROI",
            targetLast = 0.42, baseVol = 28500, lastVolMult = 1.18,
            tick = 0.01, seed = 8846,
            primary = false, regime = "trend_up", drift = 0.0018, vol = 0.021, lastDayBias = 0.021,
            load = { raid = 0.44, herb = 0.72, craft = 0.04, ench = 0.04, elem = -0.18, equip = 0.04, idio = 0.36 },
        },
        {
            sym = "PLAG", itemID = 13466, name = "Plaguebloom", sector = "Herbs",
            exchange = "AZX | Herbalism Reagent", craftLabel = "Mongoose ROI",
            targetLast = 1.59, baseVol = 16400, lastVolMult = 1.27,
            tick = 0.01, seed = 9103,
            primary = false, regime = "breakout", drift = -0.0014, vol = 0.020, lastDayBias = 0.017,
            load = { raid = 0.32, herb = 0.78, craft = 0.04, ench = 0.04, elem = -0.16, equip = 0.04, idio = 0.38 },
        },
        {
            sym = "MSLV", itemID = 13465, name = "Mountain Silversage", sector = "Herbs",
            exchange = "AZX | Herbalism Reagent", craftLabel = "Elixir Craft ROI",
            targetLast = 1.06, baseVol = 20400, lastVolMult = 0.78,
            tick = 0.01, seed = 2749,
            primary = false, regime = "pullback", drift = -0.0020, vol = 0.018, lastDayBias = 0.000,
            load = { raid = 0.24, herb = 0.72, craft = 0.04, ench = 0.06, elem = -0.10, equip = 0.04, idio = 0.44 },
        },
        -- 2. Consumables & Food (5)
        {
            sym = "TITAN", itemID = 13510, name = "Flask of the Titans", sector = "Consumables",
            exchange = "AZX | Raid Consumable", craftLabel = "Flask Craft ROI",
            targetLast = 48.50, baseVol = 320, lastVolMult = 1.28,
            tick = 0.10, seed = 4219,
            primary = true, regime = "breakout", drift = 0.0035, vol = 0.023, lastDayBias = 0.036,
            load = { raid = 0.80, herb = 0.34, craft = 0.06, ench = 0.05, elem = -0.20, equip = 0.08, idio = 0.36 },
        },
        {
            sym = "SUPRM", itemID = 13512, name = "Flask of Supreme Power", sector = "Consumables",
            exchange = "AZX | Raid Consumable", craftLabel = "Flask Craft ROI",
            targetLast = 29.00, baseVol = 1650, lastVolMult = 1.34,
            tick = 0.10, seed = 3512,
            primary = false, regime = "trend_up", drift = 0.0032, vol = 0.022, lastDayBias = 0.028,
            load = { raid = 0.78, herb = 0.40, craft = 0.06, ench = 0.06, elem = -0.18, equip = 0.08, idio = 0.34 },
        },
        {
            sym = "MANA", itemID = 13444, name = "Major Mana Potion", sector = "Consumables",
            exchange = "AZX | Raid Consumable", craftLabel = "Brew Spread ROI",
            targetLast = 4.96, baseVol = 10750, lastVolMult = 1.26,
            tick = 0.01, seed = 6421,
            primary = false, regime = "range", drift = 0.0010, vol = 0.021, lastDayBias = 0.020,
            load = { raid = 0.68, herb = 0.38, craft = 0.04, ench = 0.08, elem = -0.14, equip = 0.06, idio = 0.44 },
        },
        {
            sym = "MONG", itemID = 13452, name = "Elixir of the Mongoose", sector = "Consumables",
            exchange = "AZX | Raid Consumable", craftLabel = "Elixir Craft ROI",
            targetLast = 1.85, baseVol = 14800, lastVolMult = 1.15,
            tick = 0.01, seed = 3452,
            primary = false, regime = "trend_up", drift = 0.0016, vol = 0.020, lastDayBias = 0.014,
            load = { raid = 0.66, herb = 0.44, craft = 0.04, ench = 0.06, elem = -0.16, equip = 0.06, idio = 0.38 },
        },
        {
            sym = "FOOD", itemID = 12217, name = "Dragonbreath Chili", sector = "Consumables",
            subCategory = "Cooking", displayLabel = "Cooking",
            exchange = "AZX | Raid Food", craftLabel = "Cook Craft ROI",
            targetLast = 0.35, baseVol = 62000, lastVolMult = 1.08,
            tick = 0.01, seed = 2217,
            primary = false, regime = "range", drift = 0.0008, vol = 0.018, lastDayBias = 0.009,
            load = { raid = 0.56, herb = 0.14, craft = 0.06, ench = 0.06, elem = -0.10, equip = 0.08, idio = 0.52 },
        },
        -- 3. Ores & Bars (4)
        {
            sym = "ARCN", itemID = 12360, name = "Arcanite Bar", sector = "Ores",
            exchange = "AZX | Mining & Bars", craftLabel = "Xmute Spread ROI",
            targetLast = 38.50, baseVol = 580, lastVolMult = 1.28,
            tick = 0.05, seed = 1943,
            primary = true, regime = "pullback", drift = 0.0012, vol = 0.021, lastDayBias = 0.023,
            load = { raid = 0.10, herb = 0.04, craft = 0.84, ench = 0.14, elem = 0.04, equip = 0.46, idio = 0.32 },
        },
        {
            sym = "ACRY", itemID = 12363, name = "Arcane Crystal", sector = "Ores",
            exchange = "AZX | Mining Gem", craftLabel = "Smelt / Xmute ROI",
            targetLast = 14.66, baseVol = 2150, lastVolMult = 1.32,
            tick = 0.05, seed = 2363,
            primary = false, regime = "breakout", drift = 0.0020, vol = 0.022, lastDayBias = 0.026,
            load = { raid = 0.12, herb = 0.02, craft = 0.82, ench = 0.12, elem = 0.02, equip = 0.42, idio = 0.34 },
        },
        {
            sym = "THOR", itemID = 10620, name = "Thorium Ore", sector = "Ores",
            exchange = "AZX | Mining Ore", craftLabel = "Smelt Bar ROI",
            targetLast = 0.24, baseVol = 92000, lastVolMult = 0.96,
            tick = 0.01, seed = 1620,
            primary = false, regime = "range", drift = -0.0006, vol = 0.019, lastDayBias = -0.008,
            load = { raid = 0.08, herb = 0.04, craft = 0.72, ench = 0.10, elem = 0.04, equip = 0.38, idio = 0.40 },
        },
        {
            sym = "DIBR", itemID = 11371, name = "Dark Iron Bar", sector = "Ores",
            exchange = "AZX | Raid Smelting", craftLabel = "Dark Iron Forge ROI",
            targetLast = 3.25, baseVol = 6800, lastVolMult = 1.12,
            tick = 0.02, seed = 1371,
            primary = false, regime = "range", drift = 0.0005, vol = 0.020, lastDayBias = 0.011,
            load = { raid = 0.14, herb = 0.02, craft = 0.68, ench = 0.08, elem = 0.08, equip = 0.48, idio = 0.38 },
        },
        -- 4. Skins & Leather (4)
        {
            sym = "SALT", itemID = 15409, name = "Refined Deeprock Salt", sector = "Skins",
            exchange = "AZX | Salt Shaker", craftLabel = "Salt CD ROI",
            targetLast = 41.00, baseVol = 620, lastVolMult = 1.18,
            tick = 0.05, seed = 5409,
            primary = false, regime = "trend_up", drift = 0.0010, vol = 0.021, lastDayBias = 0.016,
            load = { raid = 0.08, herb = 0.02, craft = 0.74, ench = 0.08, elem = 0.10, equip = 0.44, idio = 0.36 },
        },
        {
            sym = "HIDE", itemID = 15407, name = "Cured Rugged Hide", sector = "Skins",
            exchange = "AZX | Cooldown Hide", craftLabel = "Salt Cure ROI",
            targetLast = 29.15, baseVol = 960, lastVolMult = 0.78,
            tick = 0.05, seed = 5167,
            primary = false, regime = "pullback", drift = -0.0003, vol = 0.020, lastDayBias = -0.011,
            load = { raid = 0.08, herb = 0.02, craft = 0.78, ench = 0.08, elem = 0.06, equip = 0.46, idio = 0.38 },
        },
        {
            sym = "RUGL", itemID = 8170, name = "Rugged Leather", sector = "Skins",
            exchange = "AZX | Skinning Mat", craftLabel = "Armor Kit ROI",
            targetLast = 0.18, baseVol = 115000, lastVolMult = 0.92,
            tick = 0.01, seed = 8170,
            primary = false, regime = "range", drift = -0.0009, vol = 0.018, lastDayBias = -0.006,
            load = { raid = 0.06, herb = 0.02, craft = 0.64, ench = 0.08, elem = 0.04, equip = 0.42, idio = 0.42 },
        },
        {
            sym = "DEVL", itemID = 15417, name = "Devilsaur Leather", sector = "Skins",
            exchange = "AZX | Un'Goro Scale", craftLabel = "Devilsaur Set ROI",
            targetLast = 0.75, baseVol = 22500, lastVolMult = 1.04,
            tick = 0.01, seed = 5417,
            primary = false, regime = "range", drift = 0.0004, vol = 0.022, lastDayBias = 0.007,
            load = { raid = 0.14, herb = 0.04, craft = 0.56, ench = 0.06, elem = 0.02, equip = 0.58, idio = 0.38 },
        },
        -- 5. Cloth & Bags (4)
        {
            sym = "MOON", itemID = 14342, name = "Mooncloth", sector = "Cloth",
            exchange = "AZX | Cooldown Craft", craftLabel = "Mooncloth CD ROI",
            targetLast = 31.80, baseVol = 740, lastVolMult = 0.74,
            tick = 0.05, seed = 4481,
            primary = false, regime = "range", drift = -0.0008, vol = 0.019, lastDayBias = 0.006,
            load = { raid = 0.10, herb = 0.06, craft = 0.68, ench = 0.16, elem = 0.06, equip = 0.40, idio = 0.40 },
        },
        {
            sym = "MBAG", itemID = 14155, name = "Mooncloth Bag", sector = "Cloth",
            exchange = "AZX | 16-Slot Container", craftLabel = "Tailoring Bag ROI",
            targetLast = 78.90, baseVol = 240, lastVolMult = 1.05,
            tick = 0.10, seed = 4155,
            primary = false, regime = "trend_up", drift = 0.0009, vol = 0.020, lastDayBias = 0.012,
            load = { raid = 0.12, herb = 0.04, craft = 0.64, ench = 0.14, elem = 0.04, equip = 0.38, idio = 0.42 },
        },
        {
            sym = "RUNE", itemID = 14047, name = "Runecloth", sector = "Cloth",
            exchange = "AZX | Tailoring Cloth", craftLabel = "Bolt / Bandage ROI",
            targetLast = 0.08, baseVol = 195000, lastVolMult = 0.88,
            tick = 0.01, seed = 4047,
            primary = false, regime = "range", drift = -0.0012, vol = 0.017, lastDayBias = -0.014,
            load = { raid = 0.06, herb = 0.04, craft = 0.56, ench = 0.18, elem = 0.04, equip = 0.34, idio = 0.44 },
        },
        {
            sym = "FELC", itemID = 14256, name = "Felcloth", sector = "Cloth",
            exchange = "AZX | Mooncloth Input", craftLabel = "Mooncloth CD ROI",
            targetLast = 0.92, baseVol = 18500, lastVolMult = 0.95,
            tick = 0.01, seed = 4256,
            primary = false, regime = "range", drift = -0.0004, vol = 0.020, lastDayBias = 0.004,
            load = { raid = 0.08, herb = 0.04, craft = 0.66, ench = 0.14, elem = 0.06, equip = 0.36, idio = 0.40 },
        },
        -- 6. Equipment & Gear (5 Sub-Markets: Weapons, Cloth, Leather, Mail, Plate)
        {
            sym = "WEAP", itemID = 7961, name = "Phantom Blade", sector = "Equipment",
            equipSub = "weapon", displayLabel = "Weapons",
            exchange = "AZX | Weapons Gear", craftLabel = "Weapon Craft ROI",
            targetLast = 8.91, baseVol = 45, lastVolMult = 1.24,
            tick = 0.05, seed = 7961,
            primary = false, regime = "breakout", drift = 0.0018, vol = 0.024, lastDayBias = 0.022,
            load = { raid = 0.18, herb = 0.02, craft = 0.44, ench = 0.22, elem = -0.06, equip = 0.78, idio = 0.34 },
        },
        {
            sym = "CARM", itemID = 18510, name = "Hide of the Wild", sector = "Equipment",
            equipSub = "cloth", displayLabel = "Cloth",
            exchange = "AZX | Cloth & Cloaks", craftLabel = "Tailor Gear ROI",
            targetLast = 195.80, baseVol = 210, lastVolMult = 1.12,
            tick = 0.25, seed = 8510,
            primary = false, regime = "trend_up", drift = 0.0012, vol = 0.021, lastDayBias = 0.015,
            load = { raid = 0.16, herb = 0.04, craft = 0.46, ench = 0.20, elem = -0.04, equip = 0.74, idio = 0.36 },
        },
        {
            sym = "LARM", itemID = 15062, name = "Devilsaur Leggings", sector = "Equipment",
            equipSub = "leather", displayLabel = "Leather",
            exchange = "AZX | Leather Armor", craftLabel = "LW Gear ROI",
            targetLast = 42.50, baseVol = 920, lastVolMult = 1.08,
            tick = 0.10, seed = 5062,
            primary = false, regime = "range", drift = 0.0008, vol = 0.020, lastDayBias = -0.007,
            load = { raid = 0.14, herb = 0.02, craft = 0.48, ench = 0.18, elem = -0.04, equip = 0.76, idio = 0.36 },
        },
        {
            sym = "MARM", itemID = 15052, name = "Black Dragonscale", sector = "Equipment",
            equipSub = "mail", displayLabel = "Mail",
            exchange = "AZX | Mail Armor", craftLabel = "Mail Gear ROI",
            targetLast = 85.00, baseVol = 380, lastVolMult = 0.90,
            tick = 0.10, seed = 5052,
            primary = false, regime = "pullback", drift = -0.0005, vol = 0.021, lastDayBias = -0.012,
            load = { raid = 0.12, herb = 0.02, craft = 0.44, ench = 0.16, elem = -0.02, equip = 0.72, idio = 0.38 },
        },
        {
            sym = "PARM", itemID = 12640, name = "Lionheart Helm", sector = "Equipment",
            equipSub = "plate", displayLabel = "Plate",
            exchange = "AZX | Plate Armor", craftLabel = "BS Plate ROI",
            targetLast = 550.00, baseVol = 78, lastVolMult = 1.38,
            tick = 0.50, seed = 2640,
            primary = false, regime = "breakout", drift = 0.0022, vol = 0.023, lastDayBias = 0.029,
            load = { raid = 0.20, herb = 0.02, craft = 0.50, ench = 0.18, elem = -0.06, equip = 0.78, idio = 0.32 },
        },
        -- 7. Enchanting & Orbs (4)
        {
            sym = "GEE", itemID = 16203, name = "Greater Eternal Essence", sector = "Enchanting",
            exchange = "AZX | Disenchant Mat", craftLabel = "DE Shuffle ROI",
            targetLast = 3.96, baseVol = 6800, lastVolMult = 1.36,
            tick = 0.02, seed = 6203,
            primary = false, regime = "trend_up", drift = 0.0018, vol = 0.021, lastDayBias = 0.024,
            load = { raid = 0.14, herb = 0.04, craft = 0.18, ench = 0.80, elem = -0.14, equip = 0.28, idio = 0.34 },
        },
        {
            sym = "NEXU", itemID = 20725, name = "Nexus Crystal", sector = "Enchanting",
            exchange = "AZX | Raid Disenchant", craftLabel = "Epic DE ROI",
            targetLast = 63.00, baseVol = 340, lastVolMult = 1.22,
            tick = 0.10, seed = 7250,
            primary = false, regime = "squeeze", drift = 0.0016, vol = 0.022, lastDayBias = 0.019,
            load = { raid = 0.18, herb = 0.04, craft = 0.14, ench = 0.78, elem = -0.16, equip = 0.26, idio = 0.36 },
        },
        {
            sym = "LBRD", itemID = 14344, name = "Large Brilliant Shard", sector = "Enchanting",
            exchange = "AZX | Enchanting Mat", craftLabel = "Wizard Oil ROI",
            targetLast = 6.55, baseVol = 2950, lastVolMult = 0.92,
            tick = 0.02, seed = 6217,
            primary = false, regime = "trend_up", drift = 0.0004, vol = 0.019, lastDayBias = 0.014,
            load = { raid = 0.14, herb = 0.08, craft = 0.16, ench = 0.76, elem = -0.14, equip = 0.24, idio = 0.42 },
        },
        {
            sym = "RORB", itemID = 12811, name = "Righteous Orb", sector = "Enchanting",
            exchange = "AZX | Enchanting Mat", craftLabel = "Crusader ROI",
            targetLast = 47.40, baseVol = 720, lastVolMult = 1.44,
            tick = 0.05, seed = 5527,
            primary = true, regime = "squeeze", drift = 0.0014, vol = 0.022, lastDayBias = 0.031,
            load = { raid = 0.16, herb = 0.06, craft = 0.18, ench = 0.80, elem = -0.18, equip = 0.22, idio = 0.38 },
        },
        -- 8. Elementals & Mats (4)
        {
            sym = "EWAT", itemID = 7080, name = "Essence of Water", sector = "Elementals",
            exchange = "AZX | Raid Material", craftLabel = "Essence Craft ROI",
            targetLast = 13.90, baseVol = 1580, lastVolMult = 0.94,
            tick = 0.05, seed = 3253,
            primary = false, regime = "range", drift = -0.0019, vol = 0.021, lastDayBias = -0.016,
            load = { raid = -0.36, herb = -0.16, craft = 0.04, ench = -0.08, elem = 0.68, equip = -0.08, idio = 0.44 },
        },
        {
            sym = "LIVE", itemID = 12803, name = "Living Essence", sector = "Elementals",
            exchange = "AZX | Hide of Wild Mat", craftLabel = "Wild Cloak ROI",
            targetLast = 3.32, baseVol = 4800, lastVolMult = 1.08,
            tick = 0.02, seed = 2803,
            primary = false, regime = "range", drift = -0.0012, vol = 0.020, lastDayBias = -0.009,
            load = { raid = -0.28, herb = -0.12, craft = 0.06, ench = -0.06, elem = 0.64, equip = 0.06, idio = 0.42 },
        },
        {
            sym = "EEAR", itemID = 7067, name = "Elemental Earth", sector = "Elementals",
            exchange = "AZX | Raid Material", craftLabel = "GNPP Craft ROI",
            targetLast = 8.45, baseVol = 2280, lastVolMult = 1.44,
            tick = 0.02, seed = 3107,
            primary = false, regime = "pullback", drift = -0.0066, vol = 0.025, lastDayBias = -0.041,
            load = { raid = -0.54, herb = -0.26, craft = 0.04, ench = -0.14, elem = 0.70, equip = -0.12, idio = 0.36 },
        },
        {
            sym = "EFIR", itemID = 7078, name = "Essence of Fire", sector = "Elementals",
            exchange = "AZX | Raid Material", craftLabel = "Essence Craft ROI",
            targetLast = 18.85, baseVol = 1320, lastVolMult = 1.10,
            tick = 0.05, seed = 3191,
            primary = false, regime = "pullback", drift = -0.0034, vol = 0.023, lastDayBias = -0.024,
            load = { raid = -0.44, herb = -0.20, craft = 0.06, ench = -0.10, elem = 0.72, equip = -0.10, idio = 0.38 },
        },
    },
}

C.FLAGSHIP_BY_SYM = {}
C.FLAGSHIP_BY_ID = {}
for i = 1, #C.FLAGSHIPS do
    local sp = C.FLAGSHIPS[i]
    C.FLAGSHIP_BY_SYM[sp.sym] = sp
    C.FLAGSHIP_BY_ID[sp.itemID] = sp
end

local CACHE = {
    sig = nil,
    universe = nil,
    realmStats = nil,
    realmStatsSig = nil,
    customSec = {},
    view1 = {},
    view2 = {},
    deepDive = {},
    searchCatalog = nil,
    searchSig = nil,
    recipesByOut = nil,
    recipesRef = nil,
    recipesLen = 0,
}

local H = {}
H._mdBuf = {}
H._mdOut = {}
H._mdDepthOpts = { listedQty = 0, maxTipQty = 5, refHistC = nil }
H._hampelPool = {}
H._hampelBars = {}

-- Robust 7-day price center: returns Log-IQR/MAD body median whenever an outlier wick exists,
-- preserving exact arithmetic mean on clean wick-free series (zero steady-state allocs).
function H.robustMean7d(vals, n, isGold)
    if not vals or n <= 0 then return nil end
    if n == 1 then return vals[1] end
    local sum = 0.0
    local buf = H._mdBuf
    local scale = isGold and 10000.0 or 1.0
    local minV, maxV = vals[1], vals[1]
    for i = 1, n do
        local v = vals[i]
        sum = sum + v
        if v < minV then minV = v end
        if v > maxV then maxV = v end
        if isGold then
            buf[i] = max(1, floor(v * scale + 0.5))
        else
            buf[i] = v
        end
    end
    local md = ns.MarketDefense
    if md and type(md.NormalizeSeriesInto) == "function" then
        local out = H._mdOut
        md.NormalizeSeriesInto(out, buf, n, false, true)
        if out.bodyMid and out.bodyMid > 0 then
            local mid = out.bodyMid / scale
            if (out.upperWicks or 0) > 0 or (out.lowerWicks or 0) > 0 or (out.flags or 0) > 0
                or maxV > mid * 1.50 or minV < mid * 0.65 then
                return mid
            end
        end
        return sum / n
    end
    if minV > 0 and maxV > minV * 1.35 then
        local trim = n + 1
        while buf[trim] ~= nil do buf[trim] = nil; trim = trim + 1 end
        tsort(buf)
        local mid = floor(n / 2)
        local med = ((n % 2) == 1) and buf[mid + 1] or ((buf[mid] + buf[mid + 1]) * 0.5)
        return med / scale
    end
    return sum / n
end

-- 3-bar Hampel spike clamp (including endpoints i=1 and i=vis) on a reusable scratch copy (+0 steady allocs)
function H.clampHourlyBarsHampel(useBars, offset, vis)
    if type(useBars) ~= "table" or vis < 3 then
        return useBars, offset, vis
    end
    local function endpointRef(cCur, cA, cB)
        if cCur and cA and cB and cCur > 0 and cA > 0 and cB > 0 then
            local hi, lo = (cA >= cB) and cA or cB, (cA <= cB) and cA or cB
            if hi <= lo * 1.35 then
                local ref = 0.5 * (cA + cB)
                if cCur > ref * 1.45 or cCur < ref * 0.65 then
                    return ref
                end
            end
        end
        return nil
    end
    local endFirstRef = endpointRef(useBars[offset + 1].close, useBars[offset + 2].close, useBars[offset + 3].close)
    local endLastRef = endpointRef(useBars[offset + vis].close, useBars[offset + vis - 1].close, useBars[offset + vis - 2].close)
    local hasSpike = (endFirstRef ~= nil) or (endLastRef ~= nil)
    if not hasSpike then
        for i = 2, vis - 1 do
            local a = useBars[offset + i - 1].close
            local b = useBars[offset + i].close
            local c = useBars[offset + i + 1].close
            if a and b and c and a > 0 and b > 0 and c > 0 then
                local med3
                if a <= b then
                    if b <= c then med3 = b
                    elseif a <= c then med3 = c
                    else med3 = a end
                else
                    if a <= c then med3 = a
                    elseif b <= c then med3 = c
                    else med3 = b end
                end
                if med3 > 0 and (b > med3 * 1.45 or b < med3 * 0.65) then
                    hasSpike = true
                    break
                end
            end
        end
    end
    if not hasSpike then
        return useBars, offset, vis
    end
    local dst = H._hampelBars
    local pool = H._hampelPool
    for i = 1, vis do
        local src = useBars[offset + i]
        local slot = pool[i]
        if not slot then
            slot = {}
            pool[i] = slot
        end
        slot.open = src.open
        slot.high = src.high
        slot.low = src.low
        slot.close = src.close
        slot.volume = src.volume
        slot.ts = src.ts
        slot.isReal = src.isReal
        dst[i] = slot
    end
    local trim = vis + 1
    while dst[trim] ~= nil do
        dst[trim] = nil
        trim = trim + 1
    end
    local function clampSlotTo(slot, ref)
        slot.close = ref
        if slot.open and (slot.open > ref * 1.45 or slot.open < ref * 0.65) then
            slot.open = ref
        end
        if slot.high and slot.high > ref * 1.45 then
            slot.high = ref
        elseif slot.high and slot.high < ref then
            slot.high = ref
        end
        if slot.low and slot.low < ref * 0.65 then
            slot.low = ref
        elseif slot.low and slot.low > ref then
            slot.low = ref
        end
    end
    if endFirstRef then clampSlotTo(dst[1], endFirstRef) end
    if endLastRef then clampSlotTo(dst[vis], endLastRef) end
    for i = 2, vis - 1 do
        local a = useBars[offset + i - 1].close
        local b = useBars[offset + i].close
        local c = useBars[offset + i + 1].close
        if a and b and c and a > 0 and b > 0 and c > 0 then
            local med3
            if a <= b then
                if b <= c then med3 = b
                elseif a <= c then med3 = c
                else med3 = a end
            else
                if a <= c then med3 = a
                elseif b <= c then med3 = c
                else med3 = b end
            end
            if med3 > 0 and (b > med3 * 1.45 or b < med3 * 0.65) then
                clampSlotTo(dst[i], med3)
            end
        end
    end
    return dst, 0, vis
end

---------------------------------------------------------------------------------------------------
-- 1. Safe Primitives, Clock, Realm & Deterministic Pure-Lua PRNG
---------------------------------------------------------------------------------------------------
function H.isSecret(v)
    return (_G.issecretvalue and _G.issecretvalue(v))
        or (type(v) == "table" and _G.issecrettable and _G.issecrettable(v))
end

function H.safeNum(v, fb)
    if H.isSecret(v) then return fb end
    local n = tonumber(v)
    if not n or n ~= n or n == math.huge or n == -math.huge then return fb end
    return n
end

function H.posInt(v)
    local n = H.safeNum(v, nil)
    if not n or n <= 0 then return nil end
    local r = floor(n)
    if r >= 1 then return r end
    return nil
end

function H.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function H.round(v, decimals)
    local mult = 10 ^ (decimals or 2)
    return floor(v * mult + 0.5) / mult
end

function H.roundTick(v, tick)
    local t = tick or 0.01
    if t <= 0 then t = 0.01 end
    return H.round(floor(v / t + 0.5) * t, 2)
end

function H.nowSec(override)
    local ov = H.safeNum(override, nil)
    if ov and ov > 0 then return floor(ov) end
    if type(_G.GetServerTime) == "function" then
        local ok, t = pcall(_G.GetServerTime)
        local nt = ok and H.safeNum(t, nil) or nil
        if nt and nt > 0 then return floor(nt) end
    end
    if type(_G.time) == "function" then
        local ok, t = pcall(_G.time)
        local nt = ok and H.safeNum(t, nil) or nil
        if nt and nt > 0 then return floor(nt) end
    end
    if os and os.time then
        return floor(H.safeNum(os.time(), C.OFFLINE_EPOCH) or C.OFFLINE_EPOCH)
    end
    return C.OFFLINE_EPOCH
end

-- Timezone-independent civil-date to UTC epoch seconds (Howard Hinnant algorithm)
function H.utcEpoch(y, m, d, hr, mn, sc)
    local yr = (m <= 2) and (y - 1) or y
    local era = floor(yr / 400)
    local yoe = yr - era * 400
    local doy = floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    return days * 86400 + (hr or 0) * 3600 + (mn or 0) * 60 + (sc or 0)
end

-- Pure-Lua UTC epoch seconds to civil date table (matches os.date("!*t") with wday 1=Sun..7=Sat)
function H.dateTable(ts)
    local t = floor(H.safeNum(ts, C.OFFLINE_EPOCH) or C.OFFLINE_EPOCH)
    local z = floor(t / 86400)
    local rem = t - z * 86400
    local hr = floor(rem / 3600)
    local mn = floor((rem - hr * 3600) / 60)
    local sc = rem - hr * 3600 - mn * 60
    local wday = ((z + 4) % 7) + 1
    local zz = z + 719468
    local era = floor(zz / 146097)
    local doe = zz - era * 146097
    local yoe = floor((doe - floor(doe / 1460) + floor(doe / 36524) - floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + floor(yoe / 4) - floor(yoe / 100))
    local mp = floor((5 * doy + 2) / 153)
    local day = doy - floor((153 * mp + 2) / 5) + 1
    local mon = mp + (mp < 10 and 3 or -9)
    if mon <= 2 then y = y + 1 end
    return { year = y, month = mon, day = day, hour = hr, min = mn, sec = sc, wday = wday }
end

function H.detectRegion()
    if type(_G.GetCurrentRegion) == "function" then
        local ok, rId = pcall(_G.GetCurrentRegion)
        local n = ok and H.safeNum(rId, nil) or nil
        if n == 1 then return "US"
        elseif n == 2 then return "KR"
        elseif n == 3 then return "EU"
        elseif n == 4 then return "TW"
        elseif n == 5 then return "CN" end
    end
    if type(_G.GetCVar) == "function" then
        local ok, portal = pcall(_G.GetCVar, "Portal")
        if ok and type(portal) == "string" and not H.isSecret(portal) then
            local up = portal:upper()
            if up:find("US", 1, true) then return "US"
            elseif up:find("EU", 1, true) then return "EU"
            elseif up:find("KR", 1, true) then return "KR"
            elseif up:find("TW", 1, true) then return "TW"
            elseif up:find("CN", 1, true) then return "CN" end
        end
    end
    if type(_G.GetCurrentRegionName) == "function" then
        local ok, rName = pcall(_G.GetCurrentRegionName)
        if ok and type(rName) == "string" and not H.isSecret(rName) then
            local up = rName:upper()
            if C.REGION_CFG[up] then return up end
        end
    end
    return "EU"
end

function H.regionFallbackOffset(region, tsUtc)
    local reg = C.REGION_CFG[region] and region or "EU"
    local cfg = C.REGION_CFG[reg] or C.REGION_CFG.EU
    local ts = H.safeNum(tsUtc, nil)
    if not ts or ts <= 0 then return cfg.utcOffset end
    if reg == "EU" then
        local y = H.dateTable(ts).year or 2026
        local wMar31 = H.dateTable(H.utcEpoch(y, 3, 31, 0, 0, 0)).wday or 1
        local lastSunMar = 31 - (wMar31 - 1)
        local wOct31 = H.dateTable(H.utcEpoch(y, 10, 31, 0, 0, 0)).wday or 1
        local lastSunOct = 31 - (wOct31 - 1)
        local dstStart = H.utcEpoch(y, 3, lastSunMar, 1, 0, 0)
        local dstEnd = H.utcEpoch(y, 10, lastSunOct, 1, 0, 0)
        if ts >= dstStart and ts < dstEnd then
            return cfg.dstOffset or 7200
        end
        return cfg.utcOffset
    elseif reg == "US" then
        local y = H.dateTable(ts).year or 2026
        local wMar1 = H.dateTable(H.utcEpoch(y, 3, 1, 0, 0, 0)).wday or 1
        local secondSunMar = 1 + ((8 - wMar1) % 7) + 7
        local wNov1 = H.dateTable(H.utcEpoch(y, 11, 1, 0, 0, 0)).wday or 1
        local firstSunNov = 1 + ((8 - wNov1) % 7)
        local dstStart = H.utcEpoch(y, 3, secondSunMar, 10, 0, 0) -- 02:00 PST = 10:00 UTC
        local dstEnd = H.utcEpoch(y, 11, firstSunNov, 9, 0, 0) -- 02:00 PDT = 09:00 UTC
        if ts >= dstStart and ts < dstEnd then
            return cfg.dstOffset or -25200
        end
        return cfg.utcOffset
    end
    return cfg.utcOffset
end

function H.realmUtcOffsetSec(now, region, hasNowOverride)
    local reg = C.REGION_CFG[region] and region or H.detectRegion()
    local liveNow = H.nowSec(nil)
    local reqNow = H.safeNum(now, nil) or liveNow
    local isHistoricalReplay = (hasNowOverride == true) and (abs(reqNow - liveNow) > 300)
    if (not isHistoricalReplay) and _G.C_DateAndTime and type(_G.C_DateAndTime.GetCurrentCalendarTime) == "function" then
        local ok, ct = pcall(_G.C_DateAndTime.GetCurrentCalendarTime)
        if ok and type(ct) == "table" and not H.isSecret(ct) then
            local y = H.safeNum(ct.year, nil)
            local m = H.safeNum(ct.month, nil)
            local d = H.safeNum(ct.monthDay, nil)
            local hr = H.safeNum(ct.hour, nil)
            local mn = H.safeNum(ct.minute, nil)
            if y and m and d and hr and mn and y >= 2020 and m >= 1 and m <= 12 and d >= 1 and d <= 31 then
                local realmAsUtc = H.utcEpoch(floor(y), floor(m), floor(d), floor(hr), floor(mn), 0)
                local diff = realmAsUtc - liveNow
                if abs(diff) <= 50400 then
                    local rounded = floor((diff + 450) / 900) * 900
                    return rounded, "calendar_api"
                end
            end
        end
    end
    return H.regionFallbackOffset(reg, reqNow), "region_fallback"
end

function H.isPlaceholderEconKey(s)
    if type(s) ~= "string" or s == "" or H.isSecret(s) then return true end
    local lo = s:lower()
    return lo == "auto" or lo == "tsm_alt" or lo == "region"
end

function H.extractEconOpt(opts)
    if type(opts) ~= "table" or H.isSecret(opts) then return nil end
    return opts.econKey or opts.econ or opts.economy
end

function H.canonicalizeEconKey(ek)
    if H.isPlaceholderEconKey(ek) then return nil end
    local parsed = type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed) and ns.snapshotParsed or nil
    if parsed and parsed[ek] ~= nil then return ek end
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    local ahPrices = db and type(db.ahPrices) == "table" and not H.isSecret(db.ahPrices) and db.ahPrices or nil
    if ahPrices and ahPrices[ek] ~= nil then return ek end
    local want = ek:lower()
    if parsed then
        for k in pairs(parsed) do
            if type(k) == "string" and not H.isSecret(k) and k:lower() == want then
                return k
            end
        end
    end
    local raw = type(ns.snapshotRaw) == "table" and not H.isSecret(ns.snapshotRaw) and ns.snapshotRaw or nil
    if raw then
        for k in pairs(raw) do
            if type(k) == "string" and not H.isSecret(k) and k:lower() == want then
                return k
            end
        end
    end
    if ahPrices then
        for k in pairs(ahPrices) do
            if type(k) == "string" and not H.isSecret(k) and k:lower() == want then
                return k
            end
        end
    end
    return ek
end

function H.isNeutralEcon(econKey, ahNet)
    if type(ahNet) == "number" and ahNet == ahNet and ahNet <= 0.851 then
        return true
    end
    local ek = (type(econKey) == "string" and not H.isSecret(econKey)) and econKey:lower() or ""
    if ek:find(":neutral", 1, true) or ek:find("-neutral", 1, true) or ek == "neutral" then
        return true
    end
    if type(ns.IsNeutralAHActive) == "function" then
        local ok, isN = pcall(ns.IsNeutralAHActive, econKey)
        if ok and isN == true then return true end
    end
    return false
end

function H.resolveAhNet(econKey)
    local ek = (type(econKey) == "string" and not H.isSecret(econKey)) and econKey:lower() or ""
    if ek:find(":neutral", 1, true) or ek:find("-neutral", 1, true) or ek == "neutral" then
        return 0.85
    end
    if type(ns.GetDynamicAHCut) == "function" then
        local ok, cut = pcall(ns.GetDynamicAHCut, econKey)
        local nCut = ok and H.safeNum(cut, nil) or nil
        if nCut and nCut >= 0 and nCut < 1 then
            return 1.0 - nCut
        end
    end
    return C.AH_NET or 0.95
end

function H.resolveEconKey(override)
    local req = override
    if H.isSecret(req) then
        req = nil
    elseif type(req) == "string" and H.isPlaceholderEconKey(req) then
        req = nil
    end
    if type(ns.ResolveEconKey) == "function" then
        local ok, ek = pcall(ns.ResolveEconKey, req)
        if ok and not H.isPlaceholderEconKey(ek) then
            return H.canonicalizeEconKey(ek)
        end
    end
    if type(req) == "string" and not H.isPlaceholderEconKey(req) then
        return H.canonicalizeEconKey(req)
    end
    if type(ns.CurrentEconomyInfo) == "function" then
        local ok, info = pcall(ns.CurrentEconomyInfo)
        if ok and type(info) == "table" and not H.isSecret(info) and not H.isPlaceholderEconKey(info.effectiveKey) then
            return H.canonicalizeEconKey(info.effectiveKey)
        end
    end
    if type(ns.DetectActiveEconomy) == "function" then
        local ok, ek = pcall(ns.DetectActiveEconomy)
        if ok and not H.isPlaceholderEconKey(ek) then
            return H.canonicalizeEconKey(ek)
        end
    end
    return H.canonicalizeEconKey("Normal-Horde") or "Normal-Horde"
end

function H.resolveRealmName()
    if type(_G.GetRealmName) == "function" then
        local ok, r = pcall(_G.GetRealmName)
        if ok and type(r) == "string" and r ~= "" and not H.isSecret(r) then
            return r
        end
    end
    return "Azeroth"
end

-- Exact IEEE-754 double-safe Lehmer PRNG with seed avalanche warmup (no bitops needed in Lua 5.1)
function H.makeRng(seed)
    local s = floor(abs(tonumber(seed) or 1)) % 2147483647
    if s <= 0 then s = 1234567 end
    s = (s * 16807 + 1013904223) % 2147483647
    if s <= 0 then s = 1234567 end
    for _ = 1, 16 do
        s = (s * 48271) % 2147483647
    end
    return function()
        s = (s * 48271) % 2147483647
        return s / 2147483647
    end
end

function H.gaussian(rng)
    local u = rng()
    local v = rng()
    if u < 1e-7 then u = 1e-7 end
    return sqrt(-2.0 * log(u)) * cos(2.0 * pi * v)
end

function H.gaussBell(x, mu, sig)
    local u = (x - mu) / sig
    return exp(-(u * u))
end

function H.formatBarDate(ts, tfKey, isLast, utcOffset)
    local off = (utcOffset ~= nil) and utcOffset or H.realmUtcOffsetSec(ts, nil, true)
    local dt = H.dateTable((H.safeNum(ts, C.OFFLINE_EPOCH) or C.OFFLINE_EPOCH) + off)
    local mon = C.MONTHS[dt.month or 1] or "Jan"
    local dd = format("%02d", dt.day or 1)
    local hh = format("%02d", dt.hour or 0)
    local mm = format("%02d", dt.min or 0)
    local wd = C.DAYS_SHORT[dt.wday or 1] or "Mon"
    if tfKey == "15m" then
        return format("%s:%s", hh, mm)
    elseif tfKey == "1H" or tfKey == "24H" then
        return isLast and format("%s %s %sh", mon, dd, hh) or format("%s:00", hh)
    elseif tfKey == "5D" then
        return format("%s %sh", wd, hh)
    elseif tfKey == "4H" then
        return isLast and format("%s %s %sh", mon, dd, hh) or format("%s %s", mon, dd)
    end
    return format("%s %s", mon, dd)
end

function H.formatLiveRemaining(diffSec)
    local totalMins = max(0, floor((diffSec or 0) / 60 + 0.5))
    local days = floor(totalMins / 1440)
    local hrs = floor((totalMins % 1440) / 60)
    if days >= 1 then
        return format("LIVE %dd %02dh left", days, hrs)
    end
    if hrs >= 1 then
        return format("LIVE %dh left", hrs)
    end
    return format("LIVE %dm left", max(1, totalMins))
end

function H.formatShortCountdown(diffSec)
    local totalMins = max(0, floor((diffSec or 0) / 60 + 0.5))
    local days = floor(totalMins / 1440)
    local hrs = floor((totalMins % 1440) / 60)
    if days >= 1 then return format("T-%dd", days) end
    if hrs >= 1 then return format("T-%dh", hrs) end
    return format("T-%dm", max(1, totalMins))
end

function H.formatCountdown(diffSec)
    local totalMins = max(0, floor((diffSec or 0) / 60 + 0.5))
    local days = floor(totalMins / 1440)
    local hrs = floor((totalMins % 1440) / 60)
    local mins = totalMins % 60
    if days >= 1 then
        return format("T-%dd %02dh %02dm", days, hrs, mins)
    end
    return format("T-%dh %02dm", hrs, mins)
end

---------------------------------------------------------------------------------------------------
-- 2. MerchantMaster Live Data Adapters (Prices, History, Volume, Items, Recipes, Depth)
---------------------------------------------------------------------------------------------------
function H.resolveItemName(itemID, fallback)
    if type(fallback) == "string" and fallback ~= "" and not H.isSecret(fallback) then
        return fallback
    end
    local id = H.posInt(itemID)
    if not id then return "Unknown Item" end
    if C.FLAGSHIP_BY_ID[id] then return C.FLAGSHIP_BY_ID[id].name end
    if type(ns.ITEMS) == "table" and type(ns.ITEMS[id]) == "table" and type(ns.ITEMS[id].name) == "string" and ns.ITEMS[id].name ~= "" then
        return ns.ITEMS[id].name
    end
    if type(ns.ITEM_NAMES_BY_ID) == "table" and type(ns.ITEM_NAMES_BY_ID[id]) == "string" and ns.ITEM_NAMES_BY_ID[id] ~= "" then
        return ns.ITEM_NAMES_BY_ID[id]
    end
    if _G.C_Item and type(_G.C_Item.GetItemNameByID) == "function" then
        local ok, nm = pcall(_G.C_Item.GetItemNameByID, id)
        if ok and type(nm) == "string" and nm ~= "" and not H.isSecret(nm) then return nm end
    end
    if type(_G.GetItemInfo) == "function" then
        local ok, nm = pcall(_G.GetItemInfo, id)
        if ok and type(nm) == "string" and nm ~= "" and not H.isSecret(nm) then return nm end
    end
    return "Item #" .. tostring(id)
end

function H.resolveItemIcon(itemID)
    local id = H.posInt(itemID)
    if not id then return ns.QUESTION_ICON or 134400 end
    if _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
        local ok, ic = pcall(_G.C_Item.GetItemIconByID, id)
        if ok and ic and not H.isSecret(ic) then return ic end
    end
    if type(_G.GetItemIcon) == "function" then
        local ok, ic = pcall(_G.GetItemIcon, id)
        if ok and ic and not H.isSecret(ic) then return ic end
    end
    return ns.QUESTION_ICON or 134400
end

function H.resolveVendorSellG(itemID)
    local id = H.posInt(itemID)
    if not id then return 0 end
    local vSell = nil
    if type(ns.GetVendorSellPrice) == "function" then
        local ok, sp = pcall(ns.GetVendorSellPrice, id)
        if ok then vSell = H.safeNum(sp, nil) end
    end
    if vSell == nil then
        vSell = (type(ns.ITEM_VENDOR_SELL) == "table" and H.safeNum(ns.ITEM_VENDOR_SELL[id], nil))
            or (type(ns.ITEMS) == "table" and type(ns.ITEMS[id]) == "table" and H.safeNum(ns.ITEMS[id].sell, nil))
            or nil
        if (not vSell or vSell <= 0) and type(_G.GetItemInfo) == "function" then
            local ok, _, _, _, _, _, _, _, _, _, _, sellPrice = pcall(_G.GetItemInfo, id)
            if ok then vSell = H.safeNum(sellPrice, nil) end
        end
    end
    return (vSell and vSell > 0) and H.round(vSell / 10000.0, 4) or 0
end

function H.getLivePriceSnapshot(itemID, econKey)
    local id = H.posInt(itemID)
    if not id then return nil end
    local priceCopper, source, listed, timestamp = nil, nil, nil, 0
    local snapMarketC, snapHistC = nil, nil
    local snapPrice, snapSource, snapListed, snapAt = nil, nil, nil, 0
    local isLiveScanOverride = false
    local liveMarkedAbsent = false

    local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource()) or "auto"
    local suppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)

    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotLatest) == "function" then
        local okL, rec, val = pcall(ns.Pricing.GetItemSnapshotLatest, id, econKey)
        if okL and type(rec) == "table" then
            local mb = H.safeNum(rec.minBuyout, nil)
            local mv = H.safeNum(rec.marketValue, nil)
            local hv = H.safeNum(rec.historical, nil)
            if mv and mv > 0 then snapMarketC = mv end
            if hv and hv > 0 then snapHistC = hv end
            snapAt = H.safeNum(rec.updatedAt, 0) or 0
            local p = (mb and mb > 0 and mb) or H.safeNum(val, nil) or mv or hv
            if p and p > 0 then
                snapPrice = floor(p + 0.5)
                snapSource = type(rec.source) == "string" and rec.source or "Snapshot"
                snapListed = H.safeNum(rec.qty or rec.listed, nil)
            end
        end
    end

    if priceMode ~= "snapshot" and type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB)
        and type(_G.MerchantMasterDB.ahPrices) == "table" and econKey then
        local liveBank = _G.MerchantMasterDB.ahPrices[econKey]
        if type(liveBank) == "table" and not H.isSecret(liveBank) then
            local lrec = liveBank[id] or liveBank[tostring(id)]
            if type(lrec) == "table" and not H.isSecret(lrec) then
                local liveAt = H.safeNum(lrec.at or lrec.timestamp or lrec.updatedAt or liveBank._scannedAt, 0) or 0
                if priceMode == "live_ah" or liveAt > snapAt or (not snapPrice and liveAt >= snapAt) then
                    local lp = H.safeNum(lrec.price or lrec.minBuyout, nil)
                    local lq = H.safeNum(lrec.listed or lrec.qty, nil)
                    if (not lrec.absent) and lp and lp > 0 and (lq == nil or lq > 0) then
                        priceCopper = floor(lp + 0.5)
                        source = "Live AH"
                        listed = lq
                        timestamp = liveAt
                        isLiveScanOverride = true
                    elseif lrec.absent == true or (lq ~= nil and lq <= 0) then
                        liveMarkedAbsent = true
                        listed = 0
                        timestamp = liveAt
                        isLiveScanOverride = true
                        if priceMode ~= "live_ah" then
                            local fb = snapMarketC or snapHistC
                            if fb and fb > 0 then
                                priceCopper = floor(fb + 0.5)
                                source = "Not listed (Live AH)"
                            end
                        end
                    end
                end
            end
        end
    end

    if (not priceCopper) and (not liveMarkedAbsent) and snapPrice and priceMode ~= "live_ah" then
        priceCopper = snapPrice
        source = snapSource
        listed = snapListed
        timestamp = snapAt
    end

    if (not priceCopper) and (not liveMarkedAbsent) and (not suppressed) and priceMode ~= "live_ah"
        and ns.Pricing and type(ns.Pricing.GetPriceSnapshot) == "function" then
        local ok, snap = pcall(ns.Pricing.GetPriceSnapshot, id, econKey)
        if ok and type(snap) == "table" then
            local p = H.safeNum(snap.price or snap.minBuyout or snap.marketValue, nil)
            if p and p > 0 then
                priceCopper = floor(p + 0.5)
                source = type(snap.source) == "string" and snap.source or "Snapshot"
                listed = H.safeNum(snap.listed or snap.quantity or snap.numAuctions, nil)
                timestamp = H.safeNum(snap.timestamp or snap.updatedAt, 0) or 0
            end
            if not snapMarketC then snapMarketC = H.safeNum(snap.marketValue, nil) end
            if not snapHistC then snapHistC = H.safeNum(snap.historical, nil) end
        end
    end

    if (not priceCopper) and (not liveMarkedAbsent) and type(ns.GetCanonicalItemPrice) == "function" then
        local ok, can = pcall(ns.GetCanonicalItemPrice, id, econKey)
        if ok and type(can) == "table" then
            local p = H.safeNum(can.price, nil)
            if p and p > 0 then
                priceCopper = floor(p + 0.5)
                source = type(can.source) == "string" and can.source or "Canonical"
                listed = H.safeNum(can.listed, nil)
                timestamp = H.safeNum(can.timestamp, 0) or 0
            end
        end
    end

    local estDailyVol = nil
    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocity) == "function" then
        local ok, vel = pcall(ns.Pricing.GetItemSnapshotVelocity, id, econKey)
        if ok and type(vel) == "table" then
            local obsH = H.safeNum(vel.obsHours, nil)
            local conf = H.safeNum(vel.confidence, nil)
            local ed = H.safeNum(vel.estDailySold, nil)
            if ed and ed >= 0 and (obsH == nil or obsH >= 1) and (conf == nil or conf > 0) then
                estDailyVol = ed
            end
        end
    end
    if estDailyVol == nil and ns.MarketScan and type(ns.MarketScan.GetLocalVelocity) == "function" then
        local okL, lv = pcall(ns.MarketScan.GetLocalVelocity, id, econKey)
        if okL and type(lv) == "table" then
            local pairsCount = H.safeNum(lv.scanPairs, 0) or 0
            local lEst = H.safeNum(lv.clearsPerDay, nil)
            if pairsCount >= 2 and lEst and lEst >= 0 then
                estDailyVol = lEst
            end
        end
    end

    if not priceCopper then return nil end
    return {
        priceCopper = priceCopper,
        priceGold = priceCopper / 10000.0,
        marketValueGold = (snapMarketC and snapMarketC > 0) and (snapMarketC / 10000.0) or nil,
        historicalGold = (snapHistC and snapHistC > 0) and (snapHistC / 10000.0) or nil,
        source = source or "Live AH",
        listed = (listed and listed >= 0) and floor(listed + 0.5) or nil,
        timestamp = timestamp,
        estDailyVol = estDailyVol,
        isLiveScanOverride = (isLiveScanOverride == true),
    }
end

function H.roundPrice(g)
    if not g or g <= 0 then return 0.01 end
    if g < 0.25 then return H.round(g, 4) end
    return H.round(g, 2)
end

function H.readRealHourlyHistory(itemID, econKey, now, liveSnap, skipDateFmt)
    local id = H.posInt(itemID)
    if not id then return {}, 0 end
    local byHr = {}
    local minHr, maxHr = nil, nil
    local suppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)

    local q24Map = nil
    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotQty24) == "function" then
        local okQ, q24 = pcall(ns.Pricing.GetItemSnapshotQty24, id, econKey)
        if okQ and type(q24) == "table" then
            local tbl = (type(q24.qtys) == "table" and q24.qtys) or (type(q24.prices) == "table" and q24.prices) or nil
            if tbl then q24Map = tbl end
        end
    end

    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotHist24) == "function" then
        local okH, h24 = pcall(ns.Pricing.GetItemSnapshotHist24, id, econKey)
        if okH and type(h24) == "table" and type(h24.prices) == "table" then
            for hr, p in pairs(h24.prices) do
                local nh = (type(hr) == "number" and hr == hr and hr > 0) and hr or H.safeNum(hr, nil)
                local np = (type(p) == "number" and p == p and p > 0) and p or H.safeNum(p, nil)
                if nh and nh > 0 and np and np > 0 then
                    nh = floor(nh)
                    local g = np / 10000.0
                    local nq = q24Map and H.safeNum(q24Map[nh], nil) or nil
                    local hasQ = (nq ~= nil and nq > 0)
                    byHr[nh] = {
                        hr = nh, open = g, high = g, low = g, close = g,
                        firstTs = nh * 3600, lastTs = nh * 3600 + 1800,
                        qtySum = hasQ and nq or 0, qtyCnt = hasQ and 1 or 0,
                        ts = nh * 3600,
                    }
                    if not minHr or nh < minHr then minHr = nh end
                    if not maxHr or nh > maxHr then maxHr = nh end
                end
            end
        end
    end

    local db = _G.MerchantMasterDB
    local MS = ns.MarketScan
    if type(db) == "table" and not H.isSecret(db) and type(db.ahSnapshots) == "table"
        and type(db.ahSnapshots[econKey]) == "table" and MS and type(MS.ReadSnapshots) == "function" then
        local okS, trips = pcall(MS.ReadSnapshots, db.ahSnapshots[econKey][id])
        if okS and type(trips) == "table" and #trips >= 3 then
            local cutoffTs = (minHr and (minHr * 3600 - 144 * 3600)) or (now - 168 * 3600)
            for i = 1, #trips - 2, 3 do
                local t = H.safeNum(trips[i], nil)
                local p = H.safeNum(trips[i + 1], nil)
                local q = H.safeNum(trips[i + 2], 0) or 0
                if t and p and p > 0 and t >= cutoffTs and t <= now + 3600 then
                    local hr = floor(t / 3600)
                    local g = p / 10000.0
                    local b = byHr[hr]
                    if not b then
                        b = {
                            hr = hr, open = g, high = g, low = g, close = g,
                            firstTs = t, lastTs = t, qtySum = max(0, q), qtyCnt = (q > 0) and 1 or 0,
                            ts = hr * 3600,
                        }
                        byHr[hr] = b
                        if not minHr or hr < minHr then minHr = hr end
                        if not maxHr or hr > maxHr then maxHr = hr end
                    else
                        if g > b.high then b.high = g end
                        if g < b.low then b.low = g end
                        if t < b.firstTs then b.open = g; b.firstTs = t end
                        if t >= b.lastTs then b.close = g; b.lastTs = t end
                        if q > 0 then b.qtySum = b.qtySum + q; b.qtyCnt = b.qtyCnt + 1 end
                    end
                end
            end
        end
    end

    if not minHr or not maxHr then return {}, 0 end

    local hrs = {}
    for hr in pairs(byHr) do hrs[#hrs + 1] = hr end
    tsort(hrs)

    -- Anchor latest hourly bucket to live spot if within same hour or next hour
    if liveSnap and liveSnap.priceGold and liveSnap.priceGold > 0 and #hrs > 0 then
        local spotG = liveSnap.priceGold
        local spotTs = (liveSnap.timestamp and liveSnap.timestamp > 0) and liveSnap.timestamp or now
        local spotHr = floor(spotTs / 3600)
        local lastHr = hrs[#hrs]
        local liveListed = (liveSnap.listed and liveSnap.listed > 0) and liveSnap.listed or nil
        if spotHr == lastHr then
            local lb = byHr[lastHr]
            lb.close = spotG
            if spotG > lb.high then lb.high = spotG end
            if spotG < lb.low then lb.low = spotG end
            if liveListed and (lb.qtyCnt or 0) == 0 then
                lb.qtySum = liveListed
                lb.qtyCnt = 1
            end
        elseif spotHr > lastHr and (spotHr <= lastHr + 1 or (liveSnap.isLiveScanOverride and spotHr <= lastHr + 48)) then
            local prevC = byHr[lastHr].close
            byHr[spotHr] = {
                hr = spotHr, open = prevC, high = max(prevC, spotG), low = min(prevC, spotG),
                close = spotG,
                qtySum = liveListed or 0, qtyCnt = liveListed and 1 or 0,
                ts = spotHr * 3600,
            }
            hrs[#hrs + 1] = spotHr
        end
    end

    -- Enforce one uniform physical volume unit across all hourly bars:
    -- when any bar has real listed stock (qty24 / ahSnapshots / liveSnap.listed), fill missing hours
    -- from the series' own listed-stock mean (NEVER mix with estDailyVol sold velocity!).
    local n = #hrs
    local realVolSum, realVolBars = 0, 0
    for i = 1, n do
        local b = byHr[hrs[i]]
        if (b.qtyCnt or 0) > 0 then
            realVolSum = realVolSum + (b.qtySum / b.qtyCnt)
            realVolBars = realVolBars + 1
        end
    end
    local estHrVol = 1
    if realVolBars > 0 then
        estHrVol = max(1, floor((realVolSum / realVolBars) + 0.5))
    elseif liveSnap and liveSnap.estDailyVol and liveSnap.estDailyVol > 0 then
        estHrVol = max(1, floor(liveSnap.estDailyVol / 24.0 + 0.5))
    elseif liveSnap and liveSnap.listed and liveSnap.listed > 0 then
        estHrVol = max(1, floor(liveSnap.listed / 24.0 + 0.5))
    end

    local ordered = {}
    local prevC = nil
    local barUtcOff = (not skipDateFmt) and H.realmUtcOffsetSec(now, nil, true) or nil
    for i = 1, n do
        local b = byHr[hrs[i]]
        local o = prevC or b.open
        local c = b.close
        local hi = max(b.high, o, c)
        local lo = min(b.low, o, c)
        local hasRealVol = (b.qtyCnt or 0) > 0
        local vol = hasRealVol and max(1, floor((b.qtySum / b.qtyCnt) + 0.5)) or estHrVol
        local ro = (o <= 0) and 0.01 or ((o < 0.25) and (floor(o * 10000 + 0.5) / 10000) or (floor(o * 100 + 0.5) / 100))
        local rh = (hi <= 0) and 0.01 or ((hi < 0.25) and (floor(hi * 10000 + 0.5) / 10000) or (floor(hi * 100 + 0.5) / 100))
        local rl = (lo <= 0) and 0.01 or ((lo < 0.25) and (floor(lo * 10000 + 0.5) / 10000) or (floor(lo * 100 + 0.5) / 100))
        local rc = (c <= 0) and 0.01 or ((c < 0.25) and (floor(c * 10000 + 0.5) / 10000) or (floor(c * 100 + 0.5) / 100))
        local bh = max(rh, ro, rc)
        local bl = min(rl, ro, rc)
        local ds = (not skipDateFmt) and H.formatBarDate(b.ts, "1H", i == n, barUtcOff) or ""
        ordered[i] = {
            hr = b.hr, open = ro, high = bh, low = bl, close = rc,
            volume = vol, o = ro, h = bh, l = bl, c = rc, v = vol,
            ts = b.ts, date = ds, axisLabel = ds, isReal = true, hasRealVol = hasRealVol,
            volUnit = (realVolBars > 0) and "listed" or "est",
        }
        prevC = c
    end
    return ordered, n
end

function H.readRealDailyHistory(itemID, econKey, now, liveSnap, hourlyBars, skipDateFmt)
    local id = H.posInt(itemID)
    if not id then return {}, 0 end
    local byDay = {}
    local db = _G.MerchantMasterDB
    local MS = ns.MarketScan
    local curDay = floor(now / 86400)
    local fromDay = curDay - 180
    local suppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)

    if type(db) == "table" and not H.isSecret(db) and MS then
        if type(db.ahDaily) == "table" and type(db.ahDaily[econKey]) == "table" and type(MS.ReadDaily) == "function" then
            local ok, buckets = pcall(MS.ReadDaily, db.ahDaily[econKey][id])
            if ok and type(buckets) == "table" then
                for i = 1, #buckets do
                    local b = buckets[i]
                    local d = type(b) == "table" and H.safeNum(b.d, nil) or nil
                    local p = type(b) == "table" and (H.safeNum(b.lastP, nil) or H.safeNum(b.price, nil) or H.safeNum(b.obsP, nil)) or nil
                    if d and d >= fromDay and d <= curDay + 1 and p and p > 0 then
                        d = floor(d)
                        local openP = H.safeNum(b.openP, nil) or p
                        local loP = H.safeNum(b.minP, nil) or min(openP, p)
                        local hiP = H.safeNum(b.maxP, nil) or max(openP, p)
                        local listedQ = H.safeNum(b.lastQ, nil) or H.safeNum(b.qty, nil)
                        local scanQ = H.safeNum(b.scanUnits, nil)
                        byDay[d] = {
                            d = d,
                            open = openP / 10000.0,
                            high = max(hiP, openP, p) / 10000.0,
                            low = min(loP, openP, p) / 10000.0,
                            close = p / 10000.0,
                            listedVol = (listedQ and listedQ > 0) and floor(listedQ + 0.5) or nil,
                            scanUnitsVol = (scanQ and scanQ > 0) and floor(scanQ + 0.5) or nil,
                            hasRealOpen = (H.safeNum(b.openP, nil) ~= nil),
                            ts = H.safeNum(b.at, nil) or (d * 86400 + 43200),
                        }
                    end
                end
            end
        end
    end

    local q7Map = nil
    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotQty7d) == "function" then
        local okQ, q7 = pcall(ns.Pricing.GetItemSnapshotQty7d, id, econKey)
        if okQ and type(q7) == "table" then
            local tbl = (type(q7.qtys) == "table" and q7.qtys) or (type(q7.prices) == "table" and q7.prices) or nil
            if tbl then q7Map = tbl end
        end
    end

    if (not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotHist7d) == "function" then
        local okH, h7 = pcall(ns.Pricing.GetItemSnapshotHist7d, id, econKey)
        if okH and type(h7) == "table" and type(h7.prices) == "table" then
            for d, p in pairs(h7.prices) do
                local nd = H.safeNum(d, nil)
                local np = H.safeNum(p, nil)
                if nd and nd > 0 and np and np > 0 then
                    nd = floor(nd)
                    local nq = q7Map and H.safeNum(q7Map[nd], nil) or nil
                    local lVol = (nq and nq > 0) and floor(nq + 0.5) or nil
                    if not byDay[nd] then
                        local g = np / 10000.0
                        byDay[nd] = {
                            d = nd, open = g, high = g, low = g, close = g,
                            listedVol = lVol, scanUnitsVol = nil, hasRealOpen = false,
                            fromHist7dPrior = (nd < floor(now / 86400)),
                            ts = min(now, nd * 86400 + 43200),
                        }
                    elseif byDay[nd].listedVol == nil and lVol ~= nil then
                        byDay[nd].listedVol = lVol
                    end
                end
            end
        end
    end

    -- Fold real intraday hourlyBars into matching daily bars (update close/ts whenever hb.ts >= dbEntry.ts,
    -- preserving completed prior-day HIST7D daily closes while aggregating listed-stock hourly volumes).
    if type(hourlyBars) == "table" and #hourlyBars > 0 then
        for i = 1, #hourlyBars do
            local hb = hourlyBars[i]
            local hbTs = H.safeNum(hb.ts, nil) or now
            local hd = floor(hbTs / 86400)
            local dbEntry = byDay[hd]
            local hasListedHrVol = (hb.hasRealVol == true) and (hb.volUnit == nil or hb.volUnit == "listed") and hb.volume and hb.volume > 0
            if dbEntry then
                if hb.high > dbEntry.high then dbEntry.high = hb.high end
                if hb.low < dbEntry.low then dbEntry.low = hb.low end
                if (not dbEntry.fromHist7dPrior) and hbTs >= (dbEntry.ts or 0) then
                    dbEntry.close = hb.close
                    dbEntry.ts = hbTs
                end
                if hasListedHrVol then
                    dbEntry.hrVolSum = (dbEntry.hrVolSum or 0) + hb.volume
                    dbEntry.hrVolCnt = (dbEntry.hrVolCnt or 0) + 1
                end
            else
                byDay[hd] = {
                    d = hd, open = hb.open, high = hb.high, low = hb.low, close = hb.close,
                    listedVol = nil, scanUnitsVol = nil,
                    hrVolSum = hasListedHrVol and hb.volume or 0,
                    hrVolCnt = hasListedHrVol and 1 or 0,
                    hasRealOpen = true, ts = hbTs,
                }
            end
        end
        for _, entry in pairs(byDay) do
            if entry.listedVol == nil and (entry.hrVolCnt or 0) > 0 then
                entry.listedVol = max(1, floor((entry.hrVolSum / entry.hrVolCnt) + 0.5))
            end
        end
    end

    -- Merge live spot price onto latest day only when spotDay == lastDay and spotTs >= lb.ts;
    -- require dated liveSnap.timestamp > 0 before appending a new spotDay > lastDay bar.
    local days = {}
    for d in pairs(byDay) do days[#days + 1] = d end
    tsort(days)

    if liveSnap and liveSnap.priceGold and liveSnap.priceGold > 0 and #days > 0 then
        local spotG = liveSnap.priceGold
        local rawSpotTs = H.safeNum(liveSnap.timestamp, 0) or 0
        local hasSpotTs = (rawSpotTs > 0)
        local spotTs = hasSpotTs and rawSpotTs or now
        local spotDay = floor(spotTs / 86400)
        local lastDay = days[#days]
        local liveListed = (liveSnap.listed and liveSnap.listed > 0) and floor(liveSnap.listed + 0.5) or nil
        if spotDay == lastDay then
            local lb = byDay[lastDay]
            if spotTs >= (lb.ts or 0) then
                lb.close = spotG
                lb.ts = spotTs
                if spotG > lb.high then lb.high = spotG end
                if spotG < lb.low then lb.low = spotG end
                if lb.listedVol == nil and liveListed then
                    lb.listedVol = liveListed
                end
            end
        elseif spotDay > lastDay and hasSpotTs then
            local prevC = byDay[lastDay].close
            byDay[spotDay] = {
                d = spotDay, open = prevC, high = max(prevC, spotG), low = min(prevC, spotG),
                close = spotG, listedVol = liveListed, scanUnitsVol = nil,
                hasRealOpen = false, ts = spotTs,
            }
            days[#days + 1] = spotDay
        end
    end

    -- Enforce one uniform physical volume unit across all daily bars:
    -- Prefer listed stock (lastQ/qty/qty7d/hourly listed/liveSnap.listed) if present anywhere;
    -- else scanUnits if present anywhere; else flat estDayVol fallback. Never mix units!
    local n = #days
    local listedSum, listedCnt = 0, 0
    local scanSum, scanCnt = 0, 0
    for i = 1, n do
        local b = byDay[days[i]]
        if b.listedVol and b.listedVol > 0 then
            listedSum = listedSum + b.listedVol
            listedCnt = listedCnt + 1
        end
        if b.scanUnitsVol and b.scanUnitsVol > 0 then
            scanSum = scanSum + b.scanUnitsVol
            scanCnt = scanCnt + 1
        end
    end

    local volUnit = "est"
    local estDayVol = 1
    if listedCnt > 0 then
        volUnit = "listed"
        estDayVol = max(1, floor((listedSum / listedCnt) + 0.5))
    elseif scanCnt > 0 then
        volUnit = "scanUnits"
        estDayVol = max(1, floor((scanSum / scanCnt) + 0.5))
    elseif liveSnap and liveSnap.estDailyVol and liveSnap.estDailyVol > 0 then
        estDayVol = max(1, floor(liveSnap.estDailyVol + 0.5))
    elseif liveSnap and liveSnap.listed and liveSnap.listed > 0 then
        estDayVol = max(1, floor(liveSnap.listed + 0.5))
    end

    local ordered = {}
    local prevC = nil
    local barUtcOff = (not skipDateFmt) and H.realmUtcOffsetSec(now, nil, true) or nil
    for i = 1, n do
        local b = byDay[days[i]]
        local o = (b.hasRealOpen and b.open) or prevC or b.open
        local c = b.close
        local hi = max(b.high, o, c)
        local lo = min(b.low, o, c)
        local realV = nil
        if volUnit == "listed" then
            realV = b.listedVol
        elseif volUnit == "scanUnits" then
            realV = b.scanUnitsVol
        end
        local hasRealVol = (realV ~= nil and realV > 0)
        local vol = hasRealVol and realV or estDayVol
        local ro, rh, rl, rc = H.roundPrice(o), H.roundPrice(hi), H.roundPrice(lo), H.roundPrice(c)
        local ds = (not skipDateFmt) and H.formatBarDate(b.ts, "3M", i == n, barUtcOff) or ""
        ordered[i] = {
            d = b.d, open = ro, high = max(rh, ro, rc), low = min(rl, ro, rc), close = rc,
            volume = vol, o = ro, h = max(rh, ro, rc), l = min(rl, ro, rc), c = rc, v = vol,
            ts = b.ts, date = ds, axisLabel = ds, isReal = true, hasRealVol = hasRealVol,
            volUnit = volUnit,
        }
        prevC = c
    end
    return ordered, n
end

function H.lookupRecipesForItem(itemID)
    local id = H.posInt(itemID)
    if not id then return nil end
    local byOut = type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT or nil
    if byOut and next(byOut) ~= nil then
        local entry = byOut[id]
        if type(entry) ~= "table" then return nil end
        local out, seen = {}, {}
        if entry.reagents then
            if not entry.isEnchant and type(entry.reagents) == "table" and #entry.reagents > 0 then
                out[1] = entry
            end
        else
            for i = 1, #entry do
                local r = entry[i]
                if type(r) == "table" and not r.isEnchant and type(r.reagents) == "table" and #r.reagents > 0 and not seen[r] then
                    seen[r] = true
                    out[#out + 1] = r
                end
            end
        end
        return (#out > 0) and out or nil
    end
    local recs = type(ns.RECIPES) == "table" and ns.RECIPES or nil
    if not recs or #recs == 0 then return nil end
    if CACHE.recipesByOut == nil or CACHE.recipesRef ~= recs or CACHE.recipesLen ~= #recs then
        local idx = {}
        for i = 1, #recs do
            local r = recs[i]
            if type(r) == "table" and not r.isEnchant and type(r.reagents) == "table" and #r.reagents > 0 then
                local oid = H.posInt(r.outputItemID)
                if oid then
                    local list = idx[oid]
                    if not list then
                        list = {}
                        idx[oid] = list
                    end
                    list[#list + 1] = r
                end
            end
        end
        CACHE.recipesByOut = idx
        CACHE.recipesRef = recs
        CACHE.recipesLen = #recs
    end
    local hit = CACHE.recipesByOut[id]
    return (type(hit) == "table" and #hit > 0) and hit or nil
end

function H.evalRecipeUnitCostG(rec, econKey, requireListed)
    if requireListed and (H.safeNum(rec.favorCost, 0) or 0) > 0 then
        return nil
    end
    local parsedItems, snapUpdatedAt = nil, 0
    if requireListed and econKey and type(ns.snapshotParsed) == "table" then
        local suppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)
        if not suppressed then
            local sp = ns.snapshotParsed[econKey]
            if type(sp) == "table" and type(sp.items) == "table" then
                parsedItems = sp.items
                snapUpdatedAt = H.safeNum((type(sp.meta) == "table" and sp.meta.updatedAt) or sp.updatedAt or sp.ts, 0) or 0
            end
        end
    end
    local costCopper = 0
    for i = 1, #rec.reagents do
        local rg = rec.reagents[i]
        local rgID = H.posInt(rg.itemID or rg.id or rg[1])
        local qty = H.safeNum(rg.qty or rg.count or rg[2], 1) or 1
        if not rgID then return nil end
        local staticVendC = (type(ns.VENDOR_REAGENTS) == "table") and H.safeNum(ns.VENDOR_REAGENTS[rgID], nil) or nil
        local vendC = staticVendC
        if type(ns.GetVendorBuyPrice) == "function" then
            local okV, vb = pcall(ns.GetVendorBuyPrice, rgID, staticVendC, false)
            if okV then
                local nvb = H.safeNum(vb, nil)
                if nvb and nvb > 0 then vendC = nvb end
            end
        end
        local lp = H.getLivePriceSnapshot(rgID, econKey)
        local ahC = nil
        if lp and lp.priceCopper and lp.priceCopper > 0 then
            if requireListed then
                local listedOk = (lp.source ~= "Not listed (Live AH)") and (lp.listed == nil or lp.listed > 0)
                if listedOk and parsedItems then
                    local spRec = parsedItems[rgID]
                    local snapListed = (type(spRec) == "table")
                        and (H.safeNum(spRec.qty, 0) or 0) > 0
                        and (H.safeNum(spRec.minBuyout, 0) or 0) > 0
                    if lp.isLiveScanOverride == true then
                        -- Stale Live AH SV older than current snapshot cannot resurrect an unlisted reagent
                        if (not snapListed) and snapUpdatedAt > 0 and (H.safeNum(lp.timestamp, 0) or 0) < snapUpdatedAt then
                            listedOk = false
                        end
                    elseif not snapListed then
                        listedOk = false
                    end
                end
                if listedOk then ahC = lp.priceCopper end
            else
                ahC = lp.priceCopper
            end
            if ahC and ahC > 0 and (not vendC or vendC <= 0 or ahC < vendC) then
                local histRefC = (lp.historicalGold and lp.historicalGold > 0) and floor(lp.historicalGold * 10000.0 + 0.5) or nil
                local d = nil
                if lp.isLiveScanOverride == true then
                    if type(ns.GetSavedItemLots) == "function" then
                        local okL, lots, lotAt = pcall(ns.GetSavedItemLots, rgID, econKey)
                        local lts = H.safeNum(lotAt, 0) or 0
                        local lpTs = H.safeNum(lp.timestamp, 0) or 0
                        if okL and type(lots) == "table" and #lots >= 2 and (lts <= 0 or lpTs <= 0 or lts >= lpTs) then
                            d = lots
                        end
                    end
                elseif ns.Pricing then
                    local dFn = (type(ns.Pricing.GetItemSnapshotDepthRaw) == "function") and ns.Pricing.GetItemSnapshotDepthRaw
                        or ((type(ns.Pricing.GetItemSnapshotDepth) == "function") and ns.Pricing.GetItemSnapshotDepth or nil)
                    if dFn then
                        local okD, tiers = pcall(dFn, rgID, econKey, true)
                        if okD and type(tiers) == "table" and #tiers >= 2 then
                            d = tiers
                        end
                    end
                end
                if d then
                    local r1, r2 = d[1], d[2]
                    local p1 = type(r1) == "table" and (r1.price or r1[1]) or nil
                    local q1 = type(r1) == "table" and (r1.qty or r1[2]) or nil
                    local p2 = type(r2) == "table" and (r2.price or r2[1]) or nil
                    local q2 = type(r2) == "table" and (r2.qty or r2[2]) or nil
                    local needDustStrip = not (p1 and p1 > 0 and q1 and q1 > 0 and p2 and p2 > 0 and q2 and q2 > 0
                        and (q1 > 5 or p1 > p2 * 0.80))
                    if needDustStrip then
                        local md = ns.MarketDefense
                        if md and type(md.EvalDepthBodyFloor) == "function" then
                            local dOpts = H._mdDepthOpts
                            dOpts.listedQty = H.safeNum(lp.listed, 0) or 0
                            dOpts.maxTipQty = 5
                            dOpts.refHistC = histRefC
                            local _, _, _, _, rStart = md.EvalDepthBodyFloor(d, nil, dOpts)
                            if rStart and rStart > 1 and type(d[rStart]) == "table" then
                                local bodyP = H.safeNum(d[rStart].price or d[rStart][1], nil)
                                if bodyP and bodyP > ahC then
                                    ahC = bodyP
                                end
                            end
                        elseif q1 and q1 <= 2 and q2 and q2 >= 2 and p1 and p2 and p1 <= p2 * 0.80 then
                            ahC = p2
                        end
                    end
                end
                -- Upward thin-reagent spike guard using historical anchor (never marketValue alone per M3)
                if (lp.listed ~= nil and lp.listed <= 2) and histRefC and histRefC > 0 and ahC > histRefC * 1.35 then
                    ahC = floor(histRefC * 1.15)
                end
            end
        end
        local unitC
        if vendC and vendC > 0 and ahC and ahC > 0 then
            unitC = min(vendC, ahC)
        elseif vendC and vendC > 0 then
            unitC = vendC
        else
            unitC = ahC
        end
        if not unitC or unitC <= 0 then return nil end
        costCopper = costCopper + unitC * qty
    end
    local yields = max(1, H.safeNum(rec.yield or rec.yieldMin or rec.numMade, 1) or 1)
    local unitCostG = (costCopper / yields) / 10000.0
    if unitCostG <= 0 or unitCostG > 25000.0 then return nil end
    return unitCostG
end

function H.computeLiveRecipeCraft(itemID, sellGold, econKey, opts)
    if itemID == 8170 then return nil end -- skip raw-leather Heavy->Rugged upcycle
    if not sellGold or sellGold <= 0 then return nil end
    local recs = H.lookupRecipesForItem(itemID)
    if not recs then return nil end
    local requireListed = (type(opts) == "table" and opts.requireListed == true)
    local preferNonCd = (type(opts) ~= "table" or opts.preferNonCd ~= false)
    local bestNonCdRec, bestNonCdCostG = nil, nil
    local bestCdRec, bestCdCostG = nil, nil
    for i = 1, #recs do
        local r = recs[i]
        local cg = H.evalRecipeUnitCostG(r, econKey, requireListed)
        if cg then
            local rCd = H.safeNum(r.cd, 0) or 0
            local rNm = tostring(r.name or "Craft")
            local rIsCd = (rCd > 0) or (C.COOLDOWN_RECIPE_IDS[itemID] == true)
                or (r.prof == "alchemy" and rNm:find("Transmute:", 1, true) == 1)
            if rIsCd then
                if (not bestCdCostG) or cg < bestCdCostG then
                    bestCdRec, bestCdCostG = r, cg
                end
            else
                if (not bestNonCdCostG) or cg < bestNonCdCostG then
                    bestNonCdRec, bestNonCdCostG = r, cg
                end
            end
        end
    end
    local bestRec, bestCostG
    if preferNonCd and bestNonCdRec then
        bestRec, bestCostG = bestNonCdRec, bestNonCdCostG
    elseif bestNonCdRec and (not bestCdCostG or bestNonCdCostG <= bestCdCostG) then
        bestRec, bestCostG = bestNonCdRec, bestNonCdCostG
    else
        bestRec, bestCostG = bestCdRec, bestCdCostG
    end
    if not bestRec or not bestCostG then return nil end
    local ahNet = H.resolveAhNet(econKey)
    local netRevG = sellGold * ahNet
    local profitG = netRevG - bestCostG
    local roiPct = (profitG / bestCostG) * 100.0
    local cdSec = H.safeNum(bestRec.cd, 0) or 0
    local recName = tostring(bestRec.name or "Craft")
    local isXmute = (bestRec.prof == "alchemy") and (recName:find("Transmute:", 1, true) == 1)
    local isCd = (cdSec > 0) or (C.COOLDOWN_RECIPE_IDS[itemID] == true) or isXmute
    local cdHours = (cdSec > 0) and H.round(cdSec / 3600.0, 1) or nil
    local cdTag = isCd and (cdHours and format(" %.0fh CD", cdHours) or " CD") or ""
    local dispLabel
    if itemID == 15409 then
        dispLabel = "Salt CD ROI"
    elseif itemID == 14342 then
        dispLabel = "Mooncloth CD ROI"
    elseif itemID == 12360 then
        dispLabel = "Arcanite CD ROI"
    elseif isCd then
        dispLabel = recName:lower():find("transmute", 1, true) and "Xmute CD ROI" or "Craft ROI (CD)"
    else
        local flagSpec = C.FLAGSHIP_BY_ID[itemID]
        dispLabel = (flagSpec and flagSpec.craftLabel) or "Craft Net ROI"
    end
    return {
        costG = bestCostG,
        revenueG = netRevG,
        netProfitG = profitG,
        craftNetGold = profitG,
        roiPct = roiPct,
        isCooldown = isCd,
        cdHours = cdHours,
        displayLabel = dispLabel,
        recipeName = recName,
        formula = format("Live Recipe (%s%s) | %.2fx %.2fg vs %.2fg cost",
            recName, cdTag, ahNet, sellGold, bestCostG),
        isLiveRecipe = true,
    }
end

function H.classifyItemMarket(id)
    local gather = type(ns.GATHER_BY_ITEM) == "table" and ns.GATHER_BY_ITEM[id] or nil
    local it = type(ns.ITEMS) == "table" and ns.ITEMS[id] or nil
    local dm = type(ns.DE_ITEM_META) == "table" and ns.DE_ITEM_META[id] or nil
    local pk = type(ns.DE_EQUIP_PACKED) == "table" and ns.DE_EQUIP_PACKED[id] or nil
    local recEntry = type(ns.RECIPES_BY_OUTPUT) == "table" and ns.RECIPES_BY_OUTPUT[id] or nil
    local rprof = type(recEntry) == "table" and (recEntry.prof or (recEntry[1] and recEntry[1].prof)) or nil

    local cls = (dm and dm.c)
        or (it and it.classID)
        or (pk and ((floor(pk / 4096) % 2 == 1) and 4 or 2))
        or (type(ns.ITEM_CLASS) == "table" and ns.ITEM_CLASS[id])
        or nil
    local sub = (dm and dm.sc) or (pk and (floor(pk / 8192) % 32)) or nil

    if cls == nil then
        local instFn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
        if type(instFn) == "function" then
            local okI, _, _, _, _, _, infoCls, infoSub = pcall(instFn, id)
            if okI then
                cls = tonumber(infoCls)
                sub = tonumber(infoSub)
            end
        end
    end

    if cls == 2 then return "Equipment", "weapon" end
    if cls == 4 then
        if sub == 1 then return "Equipment", "cloth"
        elseif sub == 2 then return "Equipment", "leather"
        elseif sub == 3 then return "Equipment", "mail"
        elseif sub == 4 then return "Equipment", "plate"
        else return "Equipment", "misc" end
    end
    if cls == 1 then return "Cloth", "bags" end
    if cls == 0 then
        if sub == 5 or rprof == "cooking" then return "Consumables", "cooking" end
        return "Consumables", "alchemy"
    end
    if cls == 7 then
        if (gather and gather.prof == "herbalism") or sub == 9 then return "Herbs", nil end
        if (gather and gather.prof == "mining") or sub == 7 or rprof == "mining" then return "Ores", nil end
        if (gather and gather.prof == "skinning") or sub == 6 then return "Skins", nil end
        if sub == 5 or rprof == "tailoring" then return "Cloth", nil end
        if sub == 12 or rprof == "enchanting" then return "Enchanting", nil end
        if sub == 10 then return "Elementals", nil end
        if sub == 8 then return "Consumables", "cooking" end
        return "Ores", nil
    end
    if gather then
        if gather.prof == "herbalism" then return "Herbs", nil
        elseif gather.prof == "mining" then return "Ores", nil
        elseif gather.prof == "skinning" then return "Skins", nil end
    end
    if rprof == "alchemy" then return "Consumables", "alchemy"
    elseif rprof == "cooking" then return "Consumables", "cooking"
    elseif rprof == "enchanting" then return "Enchanting", nil
    elseif rprof == "tailoring" then return "Cloth", nil
    elseif rprof == "leatherworking" then return "Equipment", "leather"
    elseif rprof == "blacksmithing" then return "Equipment", "plate" end
    return nil, nil
end

function H.inferSectorForItem(itemID)
    local id = H.posInt(itemID)
    if not id then return "Consumables" end
    if C.FLAGSHIP_BY_ID[id] then return C.FLAGSHIP_BY_ID[id].sector end
    local sec = H.classifyItemMarket(id)
    if sec then return sec end
    if ns.Pricing and type(ns.Pricing.GetItemSegmentKey) == "function" then
        local seg = ns.Pricing.GetItemSegmentKey(id)
        if type(seg) == "string" then
            if seg == "herbs" then return "Herbs" end
            if seg == "enchanting" then return "Enchanting" end
            if seg == "ores" then return "Ores" end
            if seg == "bags" then return "Cloth" end
            if seg == "equipment" then return "Equipment" end
            if seg == "consumables" then return "Consumables" end
        end
    end
    return "Consumables"
end

function H.scanRealmSnapshotSectors(econKey, now)
    local suppressed = (type(ns.IsLocalSnapshotSuppressed) == "function" and ns.IsLocalSnapshotSuppressed() == true)
    local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource()) or "auto"
    local useSnapshot = (not suppressed) and (priceMode ~= "live_ah")
    local snapParsedTbl = (useSnapshot and type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed)) and ns.snapshotParsed or nil
    if useSnapshot and econKey and (not snapParsedTbl or snapParsedTbl[econKey] == nil) and ns.QueryLocalSnapshot then
        pcall(ns.QueryLocalSnapshot, 13468, econKey)
        snapParsedTbl = (type(ns.snapshotParsed) == "table" and not H.isSecret(ns.snapshotParsed)) and ns.snapshotParsed or nil
    end
    local parsed = (useSnapshot and snapParsedTbl and econKey) and snapParsedTbl[econKey] or nil
    local items = (type(parsed) == "table" and type(parsed.items) == "table") and parsed.items or nil
    local db = type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB) and _G.MerchantMasterDB or nil
    local ahPrices = db and type(db.ahPrices) == "table" and not H.isSecret(db.ahPrices) and db.ahPrices or nil
    local liveBank = (ahPrices and econKey and type(ahPrices[econKey]) == "table" and not H.isSecret(ahPrices[econKey]))
        and ahPrices[econKey] or nil
    local snapMeta = nil
    local metaFn = ns.Pricing and (
        (type(ns.Pricing.GetSnapshotMetaRaw) == "function" and ns.Pricing.GetSnapshotMetaRaw)
        or (type(ns.Pricing.GetSnapshotMeta) == "function" and ns.Pricing.GetSnapshotMeta)
        or nil)
    if useSnapshot and econKey and metaFn then
        local okM, sm = pcall(metaFn, econKey)
        if okM and type(sm) == "table" then snapMeta = sm end
    end
    local snapUpd = (snapMeta and H.safeNum(snapMeta.updatedAt, 0))
        or (type(parsed) == "table" and type(parsed.meta) == "table" and H.safeNum(parsed.meta.updatedAt, 0))
        or 0
    local liveAt = (type(liveBank) == "table" and H.safeNum(liveBank._scannedAt, 0)) or 0
    local curDay = floor((H.safeNum(now, nil) or H.nowSec(nil)) / 86400)
    local rsSig = format("%s|%s|%s|%s|%s|%s|%d|%d",
        tostring(econKey or ""), tostring(snapUpd), tostring(liveAt), tostring(priceMode),
        tostring(items or ""), tostring(liveBank or ""), suppressed and 1 or 0, curDay)
    if CACHE.realmStatsSig == rsSig and CACHE.realmStats ~= nil then
        return CACHE.realmStats
    end

    local stats = {
        totalCount = 0,
        totalTracked = 0,
        totalTurnover = 0,
        totalListed = 0,
        advCount = 0,
        flatCount = 0,
        decCount = 0,
        upVol = 0,
        downVol = 0,
        flatVol = 0,
        newHighCount = 0,
        newLowCount = 0,
        aboveSma20 = 0,
        aboveSma20Base = 0,
        aboveSma50 = 0,
        aboveSma50Base = 0,
        sectors = {},
        subBuckets = {},
    }
    for i = 1, #C.SECTOR_ORDER do
        stats.sectors[C.SECTOR_ORDER[i]] = { count = 0, turnover = 0, prevTurnover = 0, listed = 0, wChgSum = 0, wChg1d = 0 }
    end

    if not items and not liveBank then
        CACHE.realmStatsSig = rsSig
        CACHE.realmStats = stats
        return stats
    end

    local velFn = nil
    if (not suppressed) and ns.Pricing then
        if type(ns.Pricing.GetItemSnapshotVelocityRaw) == "function" then
            velFn = ns.Pricing.GetItemSnapshotVelocityRaw
        elseif type(ns.Pricing.GetItemSnapshotVelocity) == "function" then
            velFn = ns.Pricing.GetItemSnapshotVelocity
        end
    end
    local h7Fn = ((not suppressed) and ns.Pricing and type(ns.Pricing.GetItemSnapshotHist7d) == "function") and ns.Pricing.GetItemSnapshotHist7d or nil
    local segFn = (ns.Pricing and type(ns.Pricing.GetItemSegmentKey) == "function") and ns.Pricing.GetItemSegmentKey or nil
    local hasRealmVel = false
    if snapMeta
        and (tonumber(snapMeta.velocityCount) or 0) > 0
        and (tonumber(snapMeta.velocityObsHours) or 0) >= 3 then
        hasRealmVel = true
    end

    local function accumItem(id, minBuyC, mktValC, histC, qty)
        local pxC = (minBuyC and minBuyC > 0 and minBuyC) or (mktValC and mktValC > 0 and mktValC) or histC
        if not id or not pxC or pxC <= 0 then return end
        local pxG = pxC / 10000.0
        if pxG > 25000.0 then return end

        local soldPerDay = hasRealmVel and 0.0 or max(0.5, (qty or 0) * 0.25)
        if velFn then
            local vel = velFn(id, econKey)
            if type(vel) == "table" then
                local obsH = H.safeNum(vel.obsHours, nil)
                local conf = H.safeNum(vel.confidence, nil)
                local ed = H.safeNum(vel.estDailySold, nil)
                if ed and ed >= 0 and (obsH == nil or obsH >= 1) and (conf == nil or conf > 0) then
                    soldPerDay = max(0.0, ed)
                end
            end
        end
        local turnG = min(25000.0, pxG * soldPerDay)

        -- Real 7D history stats (fix maxD < curDay 2D lag bug; symmetric [-35%, +35%] sector winsorization)
        local chgPct = nil
        local refPrevC = nil
        local mktAvg7C = nil
        local isHi7, isLo7 = false, false
        if h7Fn then
            local h7 = h7Fn(id, econKey)
            if type(h7) == "table" and type(h7.prices) == "table" then
                local maxD, prevD = -1, -1
                local cntP, hi7, lo7 = 0, -1, 1e18
                local pBuf = H._mdBuf
                for d, p in pairs(h7.prices) do
                    if type(d) == "number" and type(p) == "number" and p > 0 then
                        cntP = cntP + 1
                        pBuf[cntP] = p
                        if p > hi7 then hi7 = p end
                        if p < lo7 then lo7 = p end
                        if d > maxD then prevD = maxD; maxD = d
                        elseif d > prevD then prevD = d end
                    end
                end
                if cntP >= 1 then mktAvg7C = H.robustMean7d(pBuf, cntP, false) end
                local prevP = nil
                if maxD > 0 and maxD < curDay then
                    prevP = h7.prices[maxD]
                elseif prevD > 0 then
                    prevP = h7.prices[prevD]
                end
                if prevP and prevP > 0 then
                    local curP = (minBuyC and minBuyC > 0 and minBuyC) or h7.prices[maxD] or pxC
                    refPrevC = prevP
                    chgPct = ((curP - prevP) / prevP) * 100.0
                    if cntP >= 3 and hi7 > lo7 then
                        if curP >= hi7 * 0.999 and chgPct > 0.5 then isHi7 = true end
                        if curP <= lo7 * 1.001 and chgPct < -0.5 then isLo7 = true end
                    end
                end
            end
        end
        if not mktAvg7C and mktValC and mktValC > 0 then mktAvg7C = mktValC end
        if chgPct == nil and minBuyC and minBuyC > 0 and mktAvg7C and mktAvg7C > 0 then
            refPrevC = mktAvg7C
            chgPct = ((minBuyC - mktAvg7C) / mktAvg7C) * 100.0
        end
        chgPct = chgPct or 0
        local winChgPct = H.clamp(chgPct, -35.0, 35.0)
        local prevPxG = (refPrevC and refPrevC > 0) and (refPrevC / 10000.0) or pxG
        local prevTurnG = min(25000.0, prevPxG * soldPerDay)

        stats.totalTracked = stats.totalTracked + 1
        stats.totalCount = stats.totalTracked
        stats.totalTurnover = stats.totalTurnover + turnG
        stats.totalListed = stats.totalListed + (qty or 0)

        if chgPct > 0.5 then
            stats.advCount = stats.advCount + 1
            stats.upVol = stats.upVol + turnG
        elseif chgPct < -0.5 then
            stats.decCount = stats.decCount + 1
            stats.downVol = stats.downVol + turnG
        else
            stats.flatCount = stats.flatCount + 1
            stats.flatVol = stats.flatVol + turnG
        end
        if isHi7 then stats.newHighCount = stats.newHighCount + 1 end
        if isLo7 then stats.newLowCount = stats.newLowCount + 1 end

        if minBuyC and minBuyC > 0 and mktAvg7C and mktAvg7C > 0 then
            stats.aboveSma20Base = stats.aboveSma20Base + 1
            if minBuyC > mktAvg7C then stats.aboveSma20 = stats.aboveSma20 + 1 end
        end
        if minBuyC and minBuyC > 0 and histC and histC > 0 then
            stats.aboveSma50Base = stats.aboveSma50Base + 1
            if minBuyC > histC then stats.aboveSma50 = stats.aboveSma50 + 1 end
        end

        local secName, subName = H.classifyItemMarket(id)
        if not secName and segFn then
            local seg = segFn(id)
            if type(seg) == "string" then
                if seg == "herbs" then secName = "Herbs"
                elseif seg == "enchanting" then secName = "Enchanting"
                elseif seg == "ores" then secName = "Ores"
                elseif seg == "bags" or seg == "cloth" then secName = "Cloth"
                elseif seg == "equipment" then secName = "Equipment"
                elseif seg == "consumables" then secName = "Consumables"
                elseif seg == "skins" or seg == "leather" then secName = "Skins"
                elseif seg == "elementals" then secName = "Elementals" end
            end
        end
        if secName then
            local sb = stats.sectors[secName]
            if sb then
                sb.count = sb.count + 1
                sb.turnover = sb.turnover + turnG
                sb.prevTurnover = sb.prevTurnover + prevTurnG
                sb.listed = sb.listed + (qty or 0)
                sb.wChgSum = sb.wChgSum + winChgPct * prevTurnG
            end
            if subName then
                local sk = secName .. ":" .. subName
                local b = stats.subBuckets[sk]
                if not b then b = { count = 0, turnover = 0 }; stats.subBuckets[sk] = b end
                b.count = b.count + 1
                b.turnover = b.turnover + turnG
            end
        end
    end

    local allowLive = (priceMode ~= "snapshot") and type(liveBank) == "table"
    local seen = {}
    if items then
        for id, rec in pairs(items) do
            local numId = H.posInt(id)
            if numId and (not seen[numId]) and type(rec) == "table" then
                seen[numId] = true
                local minB = H.safeNum(rec.minBuyout, nil)
                local mktV = H.safeNum(rec.marketValue, nil)
                local histV = H.safeNum(rec.historical, nil)
                local qtyV = H.safeNum(rec.qty, 0) or 0
                local skipItem = false
                if allowLive then
                    local lrec = liveBank[numId] or liveBank[tostring(numId)]
                    if type(lrec) == "table" and not H.isSecret(lrec) then
                        local snapAt = H.safeNum(rec.updatedAt, nil) or snapUpd or 0
                        local itemLiveAt = H.safeNum(lrec.at or lrec.timestamp or lrec.updatedAt or liveBank._scannedAt, 0) or 0
                        if priceMode == "live_ah" or itemLiveAt > snapAt then
                            local lq = H.safeNum(lrec.listed or lrec.qty, 0) or 0
                            local lp = H.safeNum(lrec.price or lrec.minBuyout, nil)
                            if lrec.absent == true or lq <= 0 or not lp or lp <= 0 then
                                skipItem = true
                            else
                                minB = lp
                                qtyV = lq
                            end
                        end
                    end
                end
                if not skipItem then
                    accumItem(numId, minB, mktV, histV, qtyV)
                end
            end
        end
    end
    if allowLive then
        for k, rec in pairs(liveBank) do
            local id = H.posInt(k)
            if id and (not seen[id]) and type(rec) == "table" and not H.isSecret(rec) then
                seen[id] = true
                if not rec.absent then
                    local lq = H.safeNum(rec.listed or rec.qty, 0) or 0
                    local lp = H.safeNum(rec.price or rec.minBuyout, nil)
                    if lp and lp > 0 and lq > 0 then
                        accumItem(id, lp, H.safeNum(rec.marketValue, nil), H.safeNum(rec.historical, nil), lq)
                    end
                end
            end
        end
    end

    for i = 1, #C.SECTOR_ORDER do
        local sb = stats.sectors[C.SECTOR_ORDER[i]]
        if sb and sb.prevTurnover > 0 then
            sb.wChg1d = sb.wChgSum / sb.prevTurnover
        end
    end
    CACHE.realmStatsSig = rsSig
    CACHE.realmStats = stats
    return stats
end

function H.makeSyntheticTicker(name, itemID)
    local id = H.posInt(itemID)
    if id and C.FLAGSHIP_BY_ID[id] then
        return C.FLAGSHIP_BY_ID[id].sym
    end
    local s = type(name) == "string" and name:upper():gsub("[^A-Z]", "") or ""
    local cand
    if #s >= 4 then
        cand = s:sub(1, 4)
    elseif #s > 0 then
        cand = s
    else
        return "I" .. tostring(itemID or 0)
    end
    -- Prevent collision with flagship tickers (e.g. #248819 Fel Crystal vs #14256 FELC Felcloth)
    if C.FLAGSHIP_BY_SYM[cand] and (not id or C.FLAGSHIP_BY_SYM[cand].itemID ~= id) then
        local words = {}
        if type(name) == "string" then
            for w in name:upper():gmatch("[A-Z]+") do words[#words + 1] = w end
        end
        if #words >= 2 then
            local alt1 = words[1]:sub(1, 2) .. words[2]:sub(1, 2)
            if #alt1 >= 3 and not C.FLAGSHIP_BY_SYM[alt1] then return alt1 end
            local alt2 = words[1]:sub(1, 1) .. words[2]:sub(1, 3)
            if #alt2 >= 3 and not C.FLAGSHIP_BY_SYM[alt2] then return alt2 end
        end
        local suffix = tostring((id or 0) % 100)
        return cand:sub(1, max(1, 4 - #suffix)) .. suffix
    end
    return cand
end

---------------------------------------------------------------------------------------------------
-- 3. Pure-Lua Technical Indicator Engine (100% Parity with Bakeoff Math)
---------------------------------------------------------------------------------------------------
function H.maxIndex(t)
    local m = 0
    if type(t) ~= "table" then return 0 end
    for k in pairs(t) do
        if type(k) == "number" and k > m and k == floor(k) then
            m = k
        end
    end
    return m
end

function H.calcSMA(vals, period)
    local n = max(#vals, H.maxIndex(vals))
    local out = {}
    local sum, valid = 0, 0
    for i = 1, n do
        local v = vals[i]
        if v == nil then
            sum, valid = 0, 0
            out[i] = nil
        else
            sum = sum + v
            valid = valid + 1
            if valid > period then
                sum = sum - (vals[i - period] or 0)
                valid = period
            end
            if valid == period then
                out[i] = sum / period
            else
                out[i] = nil
            end
        end
    end
    return out
end

function H.calcEMA(vals, period)
    local n = max(#vals, H.maxIndex(vals))
    local out = {}
    local k = 2.0 / (period + 1)
    local seedSum, count, started = 0, 0, false
    for i = 1, n do
        local v = vals[i]
        if v == nil then
            out[i] = nil
            if not started then seedSum, count = 0, 0 end
        elseif not started then
            seedSum = seedSum + v
            count = count + 1
            if count == period then
                out[i] = seedSum / period
                started = true
            else
                out[i] = nil
            end
        elseif out[i - 1] == nil then
            out[i] = v
        else
            out[i] = v * k + out[i - 1] * (1.0 - k)
        end
    end
    return out
end

function H.calcEMAUnseeded(vals, span)
    local n = max(#vals, H.maxIndex(vals))
    local out = {}
    if n == 0 then return out end
    local k = 2.0 / (span + 1)
    local prev = nil
    for i = 1, n do
        local v = vals[i]
        if v ~= nil then
            prev = (prev == nil) and v or (v * k + prev * (1.0 - k))
            out[i] = prev
        end
    end
    return out
end

function H.calcVWMA(bars, period)
    local n = max(#bars, H.maxIndex(bars))
    local out = {}
    for i = period, n do
        local pv, vs, cnt = 0, 0, 0
        for j = i - period + 1, i do
            local b = bars[j]
            if b then
                pv = pv + b.close * b.volume
                vs = vs + b.volume
                cnt = cnt + 1
            end
        end
        if cnt == period and bars[i] then
            out[i] = vs > 0 and (pv / vs) or bars[i].close
        end
    end
    return out
end

function H.calcBollinger(closes, period, mult)
    period = period or 20
    mult = mult or 2.0
    local mid = H.calcSMA(closes, period)
    local upper, lower, pctB = {}, {}, {}
    local n = max(#closes, H.maxIndex(closes))
    for i = period, n do
        local m = mid[i]
        if m ~= nil and closes[i] ~= nil then
            local sq = 0
            for j = i - period + 1, i do
                local d = (closes[j] or m) - m
                sq = sq + d * d
            end
            local sd = sqrt(sq / period)
            local u = m + mult * sd
            local lo = m - mult * sd
            local bw = u - lo
            upper[i] = u
            lower[i] = lo
            pctB[i] = bw > 0 and ((closes[i] - lo) / bw) or 0.5
        end
    end
    return { mid = mid, upper = upper, lower = lower, pctB = pctB }
end

function H.calcVWAP(bars)
    local out = {}
    local cumPV, cumV = 0, 0
    for i = 1, #bars do
        local b = bars[i]
        local tp = (b.high + b.low + b.close) / 3.0
        cumPV = cumPV + tp * b.volume
        cumV = cumV + b.volume
        out[i] = cumV > 0 and (cumPV / cumV) or b.close
    end
    return out
end

function H.calcWilderRSI(closes, period)
    period = period or 14
    local n = max(#closes, H.maxIndex(closes))
    local out = {}
    if n <= period then return out end
    local avgGain, avgLoss = 0, 0
    for i = 2, period + 1 do
        local c0, c1 = closes[i - 1], closes[i]
        if c0 ~= nil and c1 ~= nil then
            local diff = c1 - c0
            if diff >= 0 then avgGain = avgGain + diff else avgLoss = avgLoss - diff end
        end
    end
    avgGain = avgGain / period
    avgLoss = avgLoss / period
    if avgGain == 0 and avgLoss == 0 then
        out[period + 1] = 50.0
    elseif avgLoss == 0 then
        out[period + 1] = 100.0
    else
        out[period + 1] = 100.0 - 100.0 / (1.0 + avgGain / avgLoss)
    end
    for i = period + 2, n do
        local c0, c1 = closes[i - 1], closes[i]
        if c0 ~= nil and c1 ~= nil then
            local diff = c1 - c0
            local gain = diff > 0 and diff or 0
            local loss = diff < 0 and -diff or 0
            avgGain = (avgGain * (period - 1) + gain) / period
            avgLoss = (avgLoss * (period - 1) + loss) / period
            if avgGain == 0 and avgLoss == 0 then
                out[i] = 50.0
            elseif avgLoss == 0 then
                out[i] = 100.0
            else
                out[i] = 100.0 - 100.0 / (1.0 + avgGain / avgLoss)
            end
        end
    end
    return out
end

function H.calcStochastic(bars, kPeriod, smoothK, dPeriod)
    kPeriod = kPeriod or 14
    smoothK = smoothK or 3
    dPeriod = dPeriod or 3
    local n = max(#bars, H.maxIndex(bars))
    local rawK, k, d = {}, {}, {}
    for i = kPeriod, n do
        if bars[i] then
            local hh, ll, cnt = -1e18, 1e18, 0
            for j = i - kPeriod + 1, i do
                local bj = bars[j]
                if bj then
                    if bj.high > hh then hh = bj.high end
                    if bj.low < ll then ll = bj.low end
                    cnt = cnt + 1
                end
            end
            if cnt == kPeriod then
                rawK[i] = (hh == ll) and 50.0 or (((bars[i].close - ll) / (hh - ll)) * 100.0)
            end
        end
    end
    for i = kPeriod + smoothK - 1, n do
        local s, cnt = 0, 0
        for j = i - smoothK + 1, i do
            if rawK[j] ~= nil then
                s = s + rawK[j]
                cnt = cnt + 1
            end
        end
        if cnt == smoothK then
            k[i] = s / smoothK
        end
    end
    for i = kPeriod + smoothK + dPeriod - 2, n do
        local s, cnt = 0, 0
        for j = i - dPeriod + 1, i do
            if k[j] ~= nil then
                s = s + k[j]
                cnt = cnt + 1
            end
        end
        if cnt == dPeriod then
            d[i] = s / dPeriod
        end
    end
    return { k = k, d = d }
end

function H.calcMACD(closes, fast, slow, sigPeriod)
    fast = fast or 12
    slow = slow or 26
    sigPeriod = sigPeriod or 9
    local emaFast = H.calcEMA(closes, fast)
    local emaSlow = H.calcEMA(closes, slow)
    local macdLine = {}
    local n = max(#closes, H.maxIndex(closes))
    for i = 1, n do
        if emaFast[i] ~= nil and emaSlow[i] ~= nil then
            macdLine[i] = emaFast[i] - emaSlow[i]
        end
    end
    local signalLine = H.calcEMA(macdLine, sigPeriod)
    local hist = {}
    for i = 1, n do
        if macdLine[i] ~= nil and signalLine[i] ~= nil then
            hist[i] = macdLine[i] - signalLine[i]
        end
    end
    return { macd = macdLine, signal = signalLine, hist = hist }
end

function H.findMacdCrosses(macdArr, sigArr, minIdx)
    local n = max(H.maxIndex(macdArr), H.maxIndex(sigArr))
    local startIdx = max(2, floor(H.safeNum(minIdx, 2) or 2))
    local crosses = {}
    local lastCross = nil
    local lastSign = 0
    local eps = 1e-12
    local initIdx = startIdx - 1
    if initIdx >= 1 and initIdx <= n and macdArr[initIdx] ~= nil and sigArr[initIdx] ~= nil then
        local dInit = macdArr[initIdx] - sigArr[initIdx]
        if dInit > eps then lastSign = 1
        elseif dInit < -eps then lastSign = -1 end
    end
    for i = startIdx, n do
        local m0, s0 = macdArr[i - 1], sigArr[i - 1]
        local m1, s1 = macdArr[i], sigArr[i]
        if m1 ~= nil and s1 ~= nil then
            local d1 = m1 - s1
            local curSign = (d1 > eps) and 1 or ((d1 < -eps) and -1 or 0)
            if curSign ~= 0 then
                if lastSign ~= 0 and curSign ~= lastSign and m0 ~= nil and s0 ~= nil then
                    local d0 = m0 - s0
                    local span = abs(d1 - d0)
                    local t = span > 1e-9 and H.clamp(abs(d0) / span, 0, 1) or 0.5
                    local isBull = curSign > 0
                    local c = {
                        idx = i,
                        fracIdx = (i - 1) + t,
                        value = m0 + t * (m1 - m0),
                        isBull = isBull,
                        kind = isBull and "bull" or "bear",
                        barsAgo = n - i,
                    }
                    crosses[#crosses + 1] = c
                    lastCross = c
                end
                lastSign = curSign
            end
        end
    end
    return crosses, lastCross
end

function H.calcCCI(bars, period)
    period = period or 20
    local n = max(#bars, H.maxIndex(bars))
    local tp = {}
    for i = 1, n do
        local b = bars[i]
        if b then tp[i] = (b.high + b.low + b.close) / 3.0 end
    end
    local sma = H.calcSMA(tp, period)
    local out = {}
    for i = period, n do
        local m = sma[i]
        if m ~= nil and tp[i] ~= nil then
            local md = 0
            for j = i - period + 1, i do md = md + abs((tp[j] or m) - m) end
            md = md / period
            local mdFloor = max(1e-4, abs(m) * 0.001)
            out[i] = (md < mdFloor) and 0 or ((tp[i] - m) / (0.015 * md))
        end
    end
    return out
end

function H.calcWilliamsR(bars, period)
    period = period or 14
    local n = max(#bars, H.maxIndex(bars))
    local out = {}
    for i = period, n do
        if bars[i] then
            local hh, ll, cnt = -1e18, 1e18, 0
            for j = i - period + 1, i do
                local bj = bars[j]
                if bj then
                    if bj.high > hh then hh = bj.high end
                    if bj.low < ll then ll = bj.low end
                    cnt = cnt + 1
                end
            end
            if cnt == period then
                out[i] = (hh == ll) and -50.0 or (-100.0 * (hh - bars[i].close) / (hh - ll))
            end
        end
    end
    return out
end

function H.calcBeta(assetCloses, benchCloses)
    local nA = type(assetCloses) == "table" and #assetCloses or 0
    local nB = type(benchCloses) == "table" and #benchCloses or 0
    local m = min(nA, nB)
    if m < 3 then return 1.0, nil, 0 end
    local ra, rb = {}, {}
    local offA, offB = nA - m, nB - m
    for i = 2, m do
        local a0, a1 = assetCloses[offA + i - 1], assetCloses[offA + i]
        local b0, b1 = benchCloses[offB + i - 1], benchCloses[offB + i]
        if a0 and a0 > 0 and a1 and a1 > 0 and b0 and b0 > 0 and b1 and b1 > 0 then
            ra[#ra + 1] = H.clamp(log(a1 / a0), -0.35, 0.35)
            rb[#rb + 1] = H.clamp(log(b1 / b0), -0.35, 0.35)
        end
    end
    local n = #ra
    if n < 2 then return 1.0, nil, n end
    local ma, mb = 0, 0
    for i = 1, n do ma = ma + ra[i]; mb = mb + rb[i] end
    ma = ma / n; mb = mb / n
    local cov, varB = 0, 0
    for i = 1, n do
        local da = ra[i] - ma
        local db = rb[i] - mb
        cov = cov + da * db
        varB = varB + db * db
    end
    if varB <= 1e-12 then return 1.0, nil, n end
    local beta = cov / varB
    local se = nil
    if n > 2 then
        local alpha = ma - beta * mb
        local rss = 0
        for i = 1, n do
            local err = ra[i] - (alpha + beta * rb[i])
            rss = rss + err * err
        end
        se = sqrt(max(0, rss / (n - 2)) / varB)
    end
    return beta, se, n
end

function H.calcRealizedVol(closes, periodsPerYear, lookback, winCap)
    local n = #closes
    local lb = lookback or 30
    local ppy = periodsPerYear or 365.0
    local cap = winCap or (ppy >= 4000 and 0.20 or 0.35)
    local startI = max(1, n - lb)
    local rets = {}
    for i = startI + 1, n do
        local p0, p1 = closes[i - 1], closes[i]
        if p0 and p0 > 0 and p1 and p1 > 0 then
            rets[#rets + 1] = H.clamp(log(p1 / p0), -cap, cap)
        end
    end
    local m = #rets
    if m < 2 then return 0 end
    local mean = 0
    for i = 1, m do mean = mean + rets[i] end
    mean = mean / m
    local varSum = 0
    for i = 1, m do
        local d = rets[i] - mean
        varSum = varSum + d * d
    end
    local vol = sqrt(max(0, varSum / (m - 1))) * sqrt(ppy) * 100.0
    if vol ~= vol or vol == math.huge then return 0 end
    return vol
end

function H.calcVol30D(closes, periodsPerYear)
    return H.calcRealizedVol(closes, periodsPerYear or 365.0, 30)
end

function H.calcPearson(x, y)
    local n = min(#x, #y)
    if n < 2 then return 0 end
    local mx, my = 0, 0
    for i = 1, n do
        mx = mx + (x[i] or 0)
        my = my + (y[i] or 0)
    end
    mx = mx / n; my = my / n
    local num, dx, dy = 0, 0, 0
    for i = 1, n do
        local ax = (x[i] or 0) - mx
        local ay = (y[i] or 0) - my
        num = num + ax * ay
        dx = dx + ax * ax
        dy = dy + ay * ay
    end
    if dx <= 1e-12 or dy <= 1e-12 then return 0 end
    local den = sqrt(dx * dy)
    if den <= 1e-12 or den ~= den then return 0 end
    local r = num / den
    if r ~= r or r == math.huge or r == -math.huge then return 0 end
    return H.clamp(r, -1.0, 1.0)
end

function H.jacobiEigenvalues(mat)
    local n = #mat
    local A = {}
    for i = 1, n do
        A[i] = {}
        for j = 1, n do A[i][j] = mat[i][j] end
    end
    for _ = 1, 120 do
        local p, q, maxOff = 1, 2, 0
        for i = 1, n do
            for j = i + 1, n do
                local v = abs(A[i][j])
                if v > maxOff then maxOff = v; p = i; q = j end
            end
        end
        if maxOff < 1e-10 then break end
        local app, aqq, apq = A[p][p], A[q][q], A[p][q]
        local tau = (aqq - app) / (2.0 * apq)
        local t = tau >= 0 and (1.0 / (tau + sqrt(1.0 + tau * tau))) or (-1.0 / (-tau + sqrt(1.0 + tau * tau)))
        local c = 1.0 / sqrt(1.0 + t * t)
        local s = t * c
        A[p][p] = app - t * apq
        A[q][q] = aqq + t * apq
        A[p][q] = 0
        A[q][p] = 0
        for k = 1, n do
            if k ~= p and k ~= q then
                local akp, akq = A[k][p], A[k][q]
                local nkp = c * akp - s * akq
                local nkq = s * akp + c * akq
                A[k][p] = nkp; A[p][k] = nkp
                A[k][q] = nkq; A[q][k] = nkq
            end
        end
    end
    local eigs = {}
    for i = 1, n do eigs[i] = max(0, A[i][i]) end
    tsort(eigs, function(a, b) return a > b end)
    return eigs
end

function H.rollingZScore(arr, win, minStart)
    local n = #arr
    local out = {}
    local floorStart = max(1, minStart or 1)
    for i = 1, n do
        if i < floorStart then
            out[i] = 0
        else
            local sIdx = max(floorStart, i - win + 1)
            local cnt = i - sIdx + 1
            local sum = 0
            for j = sIdx, i do sum = sum + arr[j] end
            local mean = sum / max(1, cnt)
            local vSum = 0
            for j = sIdx, i do
                local d = arr[j] - mean
                vSum = vSum + d * d
            end
            local sd = sqrt(vSum / max(1, cnt - 1))
            out[i] = sd > 1e-6 and ((arr[i] - mean) / sd) or 0
        end
    end
    return out
end

function H.computeRRGTrail(priceSeries, benchSeries, tailLen, step)
    tailLen = tailLen or 6
    step = step or 2
    local n = min(#priceSeries, #benchSeries)
    if n < 4 then return {} end
    local p0 = max(1e-6, priceSeries[1])
    local b0 = max(1e-6, benchSeries[1])
    local rs = {}
    for i = 1, n do
        rs[i] = 100.0 * (priceSeries[i] / p0) / max(1e-6, benchSeries[i] / b0)
    end
    local smoothSpan = (n >= 40) and 10 or min(10, max(3, floor(n / 3)))
    local zWin = (n >= 40) and 34 or min(34, max(6, floor(n * 0.65)))
    local rocLag = 1
    local effTail = min(tailLen, n)
    local effStep = (n >= (effTail - 1) * step + 1) and step or max(1, floor((n - 1) / max(1, effTail - 1)))

    local rsSmooth = H.calcEMAUnseeded(rs, smoothSpan)
    local rsZ = H.rollingZScore(rsSmooth, zWin, 1)
    local rsRatioRaw = {}
    for i = 1, n do rsRatioRaw[i] = 100.0 + rsZ[i] * 2.10 end
    local rsRatio = H.calcEMAUnseeded(rsRatioRaw, min(6, smoothSpan))

    local roc = {}
    for i = 1, n do
        if i > rocLag and rsRatio[i - rocLag] > 1e-6 then
            roc[i] = ((rsRatio[i] / rsRatio[i - rocLag]) - 1.0) * 100.0
        else
            roc[i] = 0
        end
    end
    local rocSmooth = H.calcEMAUnseeded(roc, min(6, smoothSpan))
    local momZ = H.rollingZScore(rocSmooth, zWin, rocLag + 1)
    local rsMomRaw = {}
    for i = 1, n do rsMomRaw[i] = 100.0 + momZ[i] * 2.00 end
    local rsMom = H.calcEMAUnseeded(rsMomRaw, min(6, smoothSpan))

    local pts = {}
    for k = effTail - 1, 0, -1 do
        local idx = max(1, n - k * effStep)
        local x = H.safeNum(rsRatio[idx], 100.0) or 100.0
        local y = H.safeNum(rsMom[idx], 100.0) or 100.0
        pts[#pts + 1] = { x = x, y = y }
    end
    return pts
end

function H.getQuadrant(x, y)
    if x >= 100 and y >= 100 then return { name = "LEADING",   short = "LEAD", color = { 0.204, 0.827, 0.600, 1.0 }, hex = "34D399" } end
    if x >= 100 and y <  100 then return { name = "WEAKENING", short = "WEAK", color = { 0.984, 0.749, 0.141, 1.0 }, hex = "FBBF24" } end
    if x <  100 and y <  100 then return { name = "LAGGING",   short = "LAGG", color = { 0.984, 0.443, 0.522, 1.0 }, hex = "FB7185" } end
    return { name = "IMPROVING", short = "IMPR", color = { 0.220, 0.741, 0.973, 1.0 }, hex = "38BDF8" }
end

function H.squarify(items, x, y, w, h)
    local total = 0
    for i = 1, #items do total = total + (items[i].value or 0) end
    if total <= 0 or #items == 0 then return {} end

    local sorted = {}
    for i = 1, #items do sorted[i] = items[i] end
    tsort(sorted, function(a, b) return (a.value or 0) > (b.value or 0) end)

    local rects = {}
    local rx, ry, rw, rh = x, y, w, h
    local remTotal = total

    local function worstAspect(row, shortSide, totalVal, totalArea)
        local sum = 0
        for j = 1, #row do sum = sum + row[j].value end
        local rowArea = (sum / max(1e-9, totalVal)) * totalArea
        local strip = rowArea / max(1e-9, shortSide)
        if strip <= 0 then return 1e18 end
        local worst = 0
        for j = 1, #row do
            local itemLen = (row[j].value / max(1e-9, sum)) * shortSide
            local aspect = max(strip / max(1e-9, itemLen), itemLen / max(1e-9, strip))
            if aspect > worst then worst = aspect end
        end
        return worst
    end

    local i = 1
    while i <= #sorted do
        local horizontal = rw >= rh
        local shortSide = horizontal and rh or rw
        local row = { sorted[i] }
        i = i + 1
        while i <= #sorted do
            local curW = worstAspect(row, shortSide, remTotal, rw * rh)
            row[#row + 1] = sorted[i]
            local nextW = worstAspect(row, shortSide, remTotal, rw * rh)
            if nextW <= curW then
                i = i + 1
            else
                row[#row] = nil
                break
            end
        end
        local rowSum = 0
        for j = 1, #row do rowSum = rowSum + row[j].value end
        local rowArea = (rowSum / max(1e-9, remTotal)) * (rw * rh)
        if horizontal then
            local stripW = rowArea / max(1e-9, rh)
            local cy = ry
            for j = 1, #row do
                local ih = (row[j].value / max(1e-9, rowSum)) * rh
                rects[#rects + 1] = { item = row[j], x = rx, y = cy, w = stripW, h = ih }
                cy = cy + ih
            end
            rx = rx + stripW
            rw = max(0, rw - stripW)
        else
            local stripH = rowArea / max(1e-9, rw)
            local cx = rx
            for j = 1, #row do
                local iw = (row[j].value / max(1e-9, rowSum)) * rw
                rects[#rects + 1] = { item = row[j], x = cx, y = ry, w = iw, h = stripH }
                cx = cx + iw
            end
            ry = ry + stripH
            rh = max(0, rh - stripH)
        end
        remTotal = max(0, remTotal - rowSum)
    end
    return rects
end

function H.calcPivotSet(bars, iStart, iEnd, floorG)
    if type(bars) ~= "table" or #bars == 0 then return nil end
    local s = max(1, iStart or 1)
    local e = min(#bars, iEnd or #bars)
    if s > e or not bars[e] then return nil end
    local refH, refL = -1e18, 1e18
    for i = s, e do
        if bars[i].high > refH then refH = bars[i].high end
        if bars[i].low < refL then refL = bars[i].low end
    end
    local refC = bars[e].close
    local rng = max(0, refH - refL)
    local P = (refH + refL + refC) / 3.0
    local cS1 = 2.0 * P - refH
    local cS2 = P - rng
    local cS3 = refL - 2.0 * (refH - P)
    local fS1 = P - 0.382 * rng
    local fS2 = P - 0.618 * rng
    local fS3 = P - 1.000 * rng
    local fl = (floorG ~= nil) and min(max(0.0001, floorG), max(0.0001, refL)) or nil
    local cValid = { R3 = true, R2 = true, R1 = true, P = true, S1 = true, S2 = true, S3 = true }
    if fl then
        cValid.S1 = (cS1 >= fl); if not cValid.S1 then cS1 = fl end
        cValid.S2 = (cS2 >= fl); if not cValid.S2 then cS2 = fl end
        cValid.S3 = (cS3 >= fl); if not cValid.S3 then cS3 = fl end
        if fS1 < fl then fS1 = fl end
        if fS2 < fl then fS2 = fl end
        if fS3 < fl then fS3 = fl end
    end
    return {
        classic = {
            R3 = refH + 2.0 * (P - refL),
            R2 = P + rng,
            R1 = 2.0 * P - refL,
            P  = P,
            S1 = cS1,
            S2 = cS2,
            S3 = cS3,
        },
        classicValid = cValid,
        fib = {
            R3 = P + 1.000 * rng,
            R2 = P + 0.618 * rng,
            R1 = P + 0.382 * rng,
            P  = P,
            S1 = fS1,
            S2 = fS2,
            S3 = fS3,
        },
        refCount = e - s + 1,
    }
end

function H.buildSteppedSessionPivots(fullBars, pivLen, activeLen, warmup, visible, floorG, activeRefOverride)
    local blocks = {}
    local nFull = type(fullBars) == "table" and #fullBars or 0
    if nFull == 0 or (visible or 0) <= 0 then return blocks, 0 end
    local effAct = min(activeLen or 4, max(1, floor(visible / 3)))
    local effPiv = max(2, min(pivLen or 24, max(2, nFull - 1)))
    local activeStartVis = max(1, visible - effAct + 1)
    local activeSet = activeRefOverride
    if not activeSet then
        local activeRefEnd = max(1, warmup + activeStartVis - 1)
        local activeRefStart = max(1, activeRefEnd - effPiv + 1)
        if nFull >= 2 and activeRefEnd <= activeRefStart then
            if activeRefStart > 1 then activeRefStart = activeRefEnd - 1
            else activeRefEnd = min(nFull, activeRefStart + 1) end
        end
        activeSet = H.calcPivotSet(fullBars, activeRefStart, activeRefEnd, floorG) or H.calcPivotSet(fullBars, 1, nFull, floorG)
    end
    if not activeSet then return blocks, 0 end
    blocks[1] = {
        startIdx = activeStartVis,
        endIdx = visible,
        active = true,
        classic = activeSet.classic,
        classicValid = activeSet.classicValid,
        fib = activeSet.fib,
    }

    local segEndVis = activeStartVis - 1
    while segEndVis >= 1 do
        local segStartVis = segEndVis - effPiv + 1
        local fullRefEnd = max(1, warmup + max(1, segStartVis) - 1)
        local fullRefStart = max(1, fullRefEnd - effPiv + 1)
        if fullRefEnd > fullRefStart then
            local pset = H.calcPivotSet(fullBars, fullRefStart, fullRefEnd, floorG)
            if pset then
                table.insert(blocks, 1, {
                    startIdx = max(1, segStartVis),
                    endIdx = segEndVis,
                    active = false,
                    classic = pset.classic,
                    classicValid = pset.classicValid,
                    fib = pset.fib,
                })
            end
        end
        segEndVis = segStartVis - 1
    end
    return blocks, activeSet.refCount or 0
end

-- Adaptive/expanding indicator suite for short real-history windows so chart lines stay finite
-- while preserving exact standard formulas for every index >= period.
function H.calcExpandingSMA(vals, period)
    local n = max(#vals, H.maxIndex(vals))
    local out = {}
    local sum, cnt = 0, 0
    for i = 1, n do
        local v = vals[i]
        if v ~= nil then
            sum = sum + v
            cnt = cnt + 1
            if i > period and vals[i - period] ~= nil then
                sum = sum - vals[i - period]
                cnt = cnt - 1
            end
            out[i] = sum / max(1, cnt)
        end
    end
    return out
end

function H.calcAdaptiveBB(closes, period, mult)
    period = period or 20
    mult = mult or 2.0
    local n = #closes
    local mid = H.calcExpandingSMA(closes, period)
    local upper, lower, pctB = {}, {}, {}
    for i = 1, n do
        local s = max(1, i - period + 1)
        local cnt = i - s + 1
        local m = mid[i]
        local sq = 0
        for j = s, i do
            local d = closes[j] - m
            sq = sq + d * d
        end
        local sd = sqrt(sq / max(1, cnt))
        local u = m + mult * sd
        local lo = m - mult * sd
        local bw = u - lo
        upper[i] = u
        lower[i] = lo
        pctB[i] = bw > 1e-9 and ((closes[i] - lo) / bw) or 0.5
    end
    return { mid = mid, upper = upper, lower = lower, pctB = pctB }
end

function H.calcAdaptiveRSI(closes, period)
    period = period or 14
    local n = #closes
    local out = {}
    if n == 0 then return out end
    local stdRsi = (n > period) and H.calcWilderRSI(closes, period) or nil
    out[1] = 50.0
    local sumG, sumL = 0, 0
    for i = 2, n do
        if stdRsi and stdRsi[i] ~= nil then
            out[i] = stdRsi[i]
        else
            local diff = closes[i] - closes[i - 1]
            if diff > 0 then sumG = sumG + diff elseif diff < 0 then sumL = sumL - diff end
            local k = i - 1
            local ag = sumG / k
            local al = sumL / k
            if ag == 0 and al == 0 then out[i] = 50.0
            elseif al == 0 then out[i] = 100.0
            else out[i] = 100.0 - 100.0 / (1.0 + ag / al) end
        end
    end
    return out
end

function H.calcAdaptiveMACD(closes, fast, slow, sigPeriod)
    fast = fast or 12; slow = slow or 26; sigPeriod = sigPeriod or 9
    local ef = H.calcEMAUnseeded(closes, fast)
    local es = H.calcEMAUnseeded(closes, slow)
    local macdLine = {}
    for i = 1, #closes do macdLine[i] = (ef[i] or 0) - (es[i] or 0) end
    local signalLine = H.calcEMAUnseeded(macdLine, sigPeriod)
    local hist = {}
    for i = 1, #closes do hist[i] = macdLine[i] - (signalLine[i] or 0) end
    return { macd = macdLine, signal = signalLine, hist = hist }
end

function H.calcAdaptiveDeepOsc(bars)
    local n = #bars
    local vwma, rawK, sk, sd, cci, wr = {}, {}, {}, {}, {}, {}
    local tp = {}
    for i = 1, n do
        local b = bars[i]
        tp[i] = (b.high + b.low + b.close) / 3.0
        local s20 = max(1, i - 19)
        local pv, vs = 0, 0
        for j = s20, i do pv = pv + bars[j].close * bars[j].volume; vs = vs + bars[j].volume end
        vwma[i] = vs > 0 and (pv / vs) or b.close
        local s14 = max(1, i - 13)
        local hh, ll = -1e18, 1e18
        for j = s14, i do
            if bars[j].high > hh then hh = bars[j].high end
            if bars[j].low < ll then ll = bars[j].low end
        end
        rawK[i] = (hh == ll) and 50.0 or (((b.close - ll) / (hh - ll)) * 100.0)
        wr[i] = (hh == ll) and -50.0 or (-100.0 * (hh - b.close) / (hh - ll))
    end
    local tpSma = H.calcExpandingSMA(tp, 20)
    for i = 1, n do
        local sK = max(1, i - 2)
        local sumK = 0
        for j = sK, i do sumK = sumK + rawK[j] end
        sk[i] = sumK / (i - sK + 1)
        local s20 = max(1, i - 19)
        local m = tpSma[i]
        local md = 0
        for j = s20, i do md = md + abs(tp[j] - m) end
        md = md / (i - s20 + 1)
        local mdFloor = max(1e-4, abs(m) * 0.001)
        cci[i] = (md < mdFloor) and 0 or ((tp[i] - m) / (0.015 * md))
    end
    for i = 1, n do
        local sD = max(1, i - 2)
        local sumD = 0
        for j = sD, i do sumD = sumD + sk[j] end
        sd[i] = sumD / (i - sD + 1)
    end
    return vwma, sk, sd, cci, wr
end

function H.mergeStdWithFill(stdArr, fillArr, n)
    local out = {}
    for i = 1, n do
        out[i] = (stdArr and stdArr[i] ~= nil) and stdArr[i] or (fillArr and fillArr[i])
    end
    return out
end

function H.barsHaveRealVarVol(bars)
    local n = type(bars) == "table" and #bars or 0
    if n < 2 then return false end
    local minV, maxV = 1e18, -1e18
    local anyReal, realVolCnt = false, 0
    for i = 1, n do
        local b = bars[i]
        local v = (b and b.volume) or 0
        if v < minV then minV = v end
        if v > maxV then maxV = v end
        if b and b.isReal then
            anyReal = true
            if b.hasRealVol then realVolCnt = realVolCnt + 1 end
        end
    end
    if (maxV - minV) <= 1e-4 then return false end
    if anyReal then
        return realVolCnt >= max(2, ceil(n * 0.5))
    end
    return true
end

function H.computeChartIndicators(fullBars, offset, visCount, includeDeep)
    local nFull = #fullBars
    local closes, vols = {}, {}
    for i = 1, nFull do
        closes[i] = fullBars[i].close
        vols[i] = fullBars[i].volume
    end
    -- Eliminate unseeded->seeded EMA cliffs; gate EMA50/SMA50 on nFull >= 50 and MACD on nFull >= 34
    local sma50Warmed = (nFull >= 50)
    local ema50Warmed = (nFull >= 50)
    local macdIsWarmed = (nFull >= 34)
    local bbPeriod = min(20, max(1, nFull))

    local sma20F = H.calcExpandingSMA(closes, 20)
    local ema50F = ema50Warmed and H.calcEMA(closes, 50) or {}
    local bbF = H.calcAdaptiveBB(closes, 20, 2.0)
    local volMaF = H.calcExpandingSMA(vols, 20)
    local rsiF = H.calcAdaptiveRSI(closes, 14)
    local rsiSmaF = H.calcExpandingSMA(rsiF, 14)
    local macdF
    if macdIsWarmed then
        local mStd = H.calcMACD(closes, 12, 26, 9)
        local mLine, sLine, hLine = {}, {}, {}
        for i = 1, nFull do
            if mStd.macd[i] ~= nil and mStd.signal[i] ~= nil then
                mLine[i] = mStd.macd[i]
                sLine[i] = mStd.signal[i]
                hLine[i] = mStd.hist[i] or (mLine[i] - sLine[i])
            else
                mLine[i] = 0
                sLine[i] = 0
                hLine[i] = 0
            end
        end
        macdF = { macd = mLine, signal = sLine, hist = hLine }
    else
        macdF = H.calcAdaptiveMACD(closes, 12, 26, 9)
    end

    local function sl(arr, fallbackArr)
        local out = {}
        for k = 1, visCount do
            local idx = offset + k
            local v = arr[idx]
            if v == nil and fallbackArr then v = fallbackArr[idx] end
            out[k] = v
        end
        return out
    end

    local bars = sl(fullBars)
    local hasRealVarVol = H.barsHaveRealVarVol(bars)
    local ind = {
        sma20 = sl(sma20F, closes),
        ema50 = ema50Warmed and sl(ema50F) or {},
        bbUpper = sl(bbF.upper, closes),
        bbMid = sl(bbF.mid, closes),
        bbLower = sl(bbF.lower, closes),
        bbPctB = sl(bbF.pctB),
        bbPeriod = bbPeriod,
        vwap = H.calcVWAP(bars),
        vwapIsReal = hasRealVarVol,
        hasRealVarVol = hasRealVarVol,
        hasVarVol = hasRealVarVol,
        sma50Warmed = sma50Warmed,
        ema50Warmed = ema50Warmed,
        macdIsWarmed = macdIsWarmed,
        macdBarsHave = nFull,
        macdBarsNeed = 34,
        volMa20 = sl(volMaF, vols),
        rsi14 = sl(rsiF),
        rsiSma14 = sl(rsiSmaF),
        macd = sl(macdF.macd),
        macdSig = sl(macdF.signal),
        macdHist = sl(macdF.hist),
    }
    for k = 1, visCount do
        if ind.bbPctB[k] == nil then ind.bbPctB[k] = 0.5 end
        if ind.rsi14[k] == nil then ind.rsi14[k] = 50.0 end
        if ind.rsiSma14[k] == nil then ind.rsiSma14[k] = ind.rsi14[k] end
        if ind.macd[k] == nil then ind.macd[k] = 0 end
        if ind.macdSig[k] == nil then ind.macdSig[k] = 0 end
        if ind.macdHist[k] == nil then ind.macdHist[k] = 0 end
    end

    if includeDeep then
        local function cleanEma(p)
            if nFull >= p then return H.calcEMA(closes, p) end
            return H.calcEMAUnseeded(closes, p)
        end
        local vwmaF, skF, sdF, cciF, wrF = H.calcAdaptiveDeepOsc(fullBars)
        if nFull >= 18 then
            local stStd = H.calcStochastic(fullBars, 14, 3, 3)
            skF = H.mergeStdWithFill(stStd.k, skF, nFull)
            sdF = H.mergeStdWithFill(stStd.d, sdF, nFull)
        end
        ind.ema9 = sl(cleanEma(9))
        ind.ema12 = sl(cleanEma(12))
        ind.ema21 = sl(cleanEma(21))
        ind.ema26 = sl(cleanEma(26))
        ind.sma10 = sl(H.calcExpandingSMA(closes, 10), closes)
        ind.sma50 = sma50Warmed and sl(H.calcSMA(closes, 50)) or {}
        ind.vwma20 = sl(vwmaF, closes)
        ind.stochK = sl(skF)
        ind.stochD = sl(sdF)
        ind.cci20 = sl(cciF)
        ind.willR = sl(wrF)
        for k = 1, visCount do
            if ind.stochK[k] == nil then ind.stochK[k] = 50.0 end
            if ind.stochD[k] == nil then ind.stochD[k] = 50.0 end
            if ind.cci20[k] == nil then ind.cci20[k] = 0 end
            if ind.willR[k] == nil then ind.willR[k] = -50.0 end
        end
    end

    return bars, ind
end

function H.ratingVerdict(sc)
    if sc >= 0.50 then return { text = "STRONG BUY",  color = { 0.000, 0.831, 0.612, 1.0 }, hex = "00D49C", zoneIdx = 4 } end
    if sc >= 0.15 then return { text = "BUY",         color = { 0.149, 0.651, 0.604, 1.0 }, hex = "26A69A", zoneIdx = 3 } end
    if sc > -0.15 then return { text = "NEUTRAL",     color = { 0.604, 0.639, 0.710, 1.0 }, hex = "9AA3B5", zoneIdx = 2 } end
    if sc > -0.50 then return { text = "SELL",        color = { 0.937, 0.325, 0.314, 1.0 }, hex = "EF5350", zoneIdx = 1 } end
    return { text = "STRONG SELL", color = { 0.949, 0.212, 0.271, 1.0 }, hex = "F23645", zoneIdx = 0 }
end

function H.noDataVerdict()
    return { text = "NO DATA", color = { 0.498, 0.549, 0.635, 1.0 }, hex = "7F8CA2", zoneIdx = 2, isWarmingUp = true }
end

function H.cleanZero(v, tol)
    if not v or abs(v) < (tol or 0.00005) then return 0.0 end
    return v
end

function H.computeTechnicalRating(bars, ind, fullBarCount)
    local idx = type(bars) == "table" and #bars or 0
    local prevIdx = max(1, idx - 1)
    local n = fullBarCount or idx
    local lastC = (idx >= 1 and bars[idx] and bars[idx].close) or 0
    local prevC = (idx >= 1 and bars[prevIdx] and bars[prevIdx].close) or lastC
    local hasVarVol = H.barsHaveRealVarVol(bars)
    local pFmt = (lastC < 1.0) and "%.4f" or "%.2f"
    local mFmt = (lastC < 1.0) and "%+.4f" or "%+.2f"
    local mTol = (lastC < 1.0) and 0.00005 or 0.005
    local db = C.TECH_MA_DEADBAND

    local maList = {
        { name = "EMA(9)",   req = 9,  val = ind.ema9 and ind.ema9[idx] },
        { name = "EMA(12)",  req = 12, val = ind.ema12 and ind.ema12[idx] },
        { name = "SMA(10)",  req = 10, val = ind.sma10 and ind.sma10[idx] },
        { name = "EMA(21)",  req = 21, val = ind.ema21 and ind.ema21[idx] },
        { name = "SMA(20)",  req = 20, val = ind.sma20 and ind.sma20[idx] },
        { name = "VWMA(20)", req = 20, val = ind.vwma20 and ind.vwma20[idx], needVarVol = true },
        { name = "EMA(26)",  req = 26, val = ind.ema26 and ind.ema26[idx] },
        { name = "SMA(50)",  req = 50, val = ind.sma50 and ind.sma50[idx] },
    }
    local maBuy, maNeut, maSell = 0, 0, 0
    local maDetails = {}
    for i = 1, #maList do
        local m = maList[i]
        if n < m.req or not m.val then
            maDetails[i] = {
                name = m.name, value = nil, valStr = "N/A", vote = nil,
                reason = format("Needs %d bars (have %d)", m.req, n),
            }
        elseif m.needVarVol and not hasVarVol then
            maDetails[i] = {
                name = m.name, value = nil, valStr = "N/A", vote = nil,
                reason = "Flat bar volume (requires variable volume)",
            }
        else
            local mv = m.val
            local pctDiff = mv > 0 and (((lastC - mv) / mv) * 100.0) or 0
            local vote, rsn = 0, nil
            if lastC > mv * (1.0 + db) then
                vote = 1; maBuy = maBuy + 1
                rsn = format("Spot " .. pFmt .. "g is %+.1f%% above %s (" .. pFmt .. "g)", lastC, pctDiff, m.name, mv)
            elseif lastC < mv * (1.0 - db) then
                vote = -1; maSell = maSell + 1
                rsn = format("Spot " .. pFmt .. "g is %+.1f%% below %s (" .. pFmt .. "g)", lastC, pctDiff, m.name, mv)
            else
                maNeut = maNeut + 1
                rsn = format("Spot " .. pFmt .. "g is %+.1f%% vs %s (within +-0.65%% band)", lastC, pctDiff, m.name)
            end
            maDetails[i] = { name = m.name, value = mv, valStr = format(pFmt, mv), vote = vote, reason = rsn }
        end
    end

    local oscBuy, oscNeut, oscSell = 0, 0, 0
    local oscDetails = {}
    local function addOsc(name, val, valStr, vote, reason)
        if vote ~= nil then
            if vote > 0 then oscBuy = oscBuy + 1
            elseif vote < 0 then oscSell = oscSell + 1
            else oscNeut = oscNeut + 1 end
        end
        oscDetails[#oscDetails + 1] = { name = name, value = val, valStr = valStr, vote = vote, reason = reason }
    end

    -- 1. RSI(14): requires n >= 15; price-turn confirmation on <=30 / >=70; zero 30..34/66..70 dead-zone
    if n < 15 or not ind.rsi14 or ind.rsi14[idx] == nil then
        addOsc("RSI(14)", nil, "N/A", nil, format("Needs 15 bars (have %d)", n))
    else
        local rNow = H.cleanZero(ind.rsi14[idx] or 50, 0.005)
        local rPrev = ind.rsi14[prevIdx] or rNow
        local vRsi, rsn = 0, format("RSI %.1f in neutral range", rNow)
        if rNow >= 70 then
            if rNow < rPrev and lastC < prevC then
                vRsi = -1
                rsn = format("RSI %.1f turning down from overbought (>=70)", rNow)
            else
                vRsi = 0
                rsn = format("RSI %.1f stretched (>=70), waiting for price turn", rNow)
            end
        elseif rNow <= 30 then
            if rNow > rPrev and lastC > prevC then
                vRsi = 1
                rsn = format("RSI %.1f bouncing up from oversold (<=30)", rNow)
            else
                vRsi = 0
                rsn = format("RSI %.1f oversold (<=30), waiting for price turn", rNow)
            end
        elseif rNow > 52 and rNow >= rPrev then
            vRsi = 1; rsn = format("RSI %.1f rising in bullish momentum (>52)", rNow)
        elseif rNow < 48 and rNow <= rPrev then
            vRsi = -1; rsn = format("RSI %.1f slipping in bearish momentum (<48)", rNow)
        end
        addOsc("RSI(14)", rNow, format("%.2f", rNow), vRsi, rsn)
    end

    -- 2. Stoch %K(14,3,3): requires n >= 18; price-turn + %K slope confirmation on <=20 / >=80
    if n < 18 or not ind.stochK or ind.stochK[idx] == nil or not ind.stochD or ind.stochD[idx] == nil then
        addOsc("Stoch %K", nil, "N/A", nil, format("Needs 18 bars (have %d)", n))
    else
        local sk = H.cleanZero(ind.stochK[idx], 0.05)
        local sd = ind.stochD[idx]
        local skPrev = ind.stochK[prevIdx] or sk
        local vStoch, rsn = 0, format("Stoch %%K %.1f near %%D %.1f", sk, sd)
        if sk >= 80 then
            vStoch = (lastC < prevC and sk < skPrev) and -1 or 0
            rsn = (vStoch < 0) and format("Stoch %.1f rolling over from overbought (>=80)", sk)
                or format("Stoch %.1f stretched (>=80), awaiting turn", sk)
        elseif sk <= 20 then
            vStoch = (lastC > prevC and sk > skPrev) and 1 or 0
            rsn = (vStoch > 0) and format("Stoch %.1f turning up from oversold (<=20)", sk)
                or format("Stoch %.1f oversold (falling - wait for bounce)", sk)
        elseif sk > sd then vStoch = 1; rsn = format("Stoch %%K %.1f above signal %%D %.1f", sk, sd)
        elseif sk < sd then vStoch = -1; rsn = format("Stoch %%K %.1f below signal %%D %.1f", sk, sd) end
        addOsc("Stoch %K", sk, format("%.1f", sk), vStoch, rsn)
    end

    -- 3. MACD(12,26,9): requires n >= 34 (signal EMA(9) seeded at 26+9-1=34)
    if n < 34 or not ind.macd or ind.macd[idx] == nil then
        addOsc("MACD", nil, "N/A", nil, format("Needs 34 bars (have %d)", n))
    else
        local mNow = H.cleanZero(ind.macd[idx] or 0, mTol)
        local sNow = H.cleanZero((ind.macdSig and ind.macdSig[idx]) or 0, mTol)
        local mDiff = mNow - sNow
        local mBand = max(1e-4, lastC * C.TECH_MACD_DEADBAND_RATIO)
        local vMacd = (mDiff > mBand) and 1 or ((mDiff < -mBand) and -1 or 0)
        local rsn = (vMacd > 0) and format("MACD " .. mFmt .. " above signal " .. mFmt, mNow, sNow)
            or ((vMacd < 0) and format("MACD " .. mFmt .. " below signal " .. mFmt, mNow, sNow)
            or format("MACD " .. mFmt .. " flat vs signal (within deadband)", mNow))
        addOsc("MACD", mNow, format(mFmt, mNow), vMacd, rsn)
    end

    -- 4. MACD Hist: requires n >= 34
    if n < 34 or not ind.macdHist or ind.macdHist[idx] == nil then
        addOsc("MACD Hist", nil, "N/A", nil, format("Needs 34 bars (have %d)", n))
    else
        local hNow = H.cleanZero(ind.macdHist[idx] or 0, mTol)
        local hPrev = H.cleanZero(ind.macdHist[prevIdx] or hNow, mTol)
        local hBand = max(1e-4, lastC * C.TECH_HIST_DEADBAND_RATIO)
        local vHist = (hNow > hBand and hNow >= hPrev) and 1 or ((hNow < -hBand and hNow <= hPrev) and -1 or 0)
        local rsn = (vHist > 0) and format("Histogram " .. mFmt .. " positive & expanding", hNow)
            or ((vHist < 0) and format("Histogram " .. mFmt .. " negative & expanding", hNow)
            or format("Histogram " .. mFmt .. " flat or fading", hNow))
        addOsc("MACD Hist", hNow, format(mFmt, hNow), vHist, rsn)
    end

    -- 5. CCI(20): requires n >= 20; price-turn confirmation on <-100 / >100
    if n < 20 or not ind.cci20 or ind.cci20[idx] == nil then
        addOsc("CCI(20)", nil, "N/A", nil, format("Needs 20 bars (have %d)", n))
    else
        local cciNow = H.cleanZero(ind.cci20[idx] or 0, 0.5)
        local cciPrev = ind.cci20[prevIdx] or cciNow
        local vCci, rsn = 0, format("CCI %.0f in neutral band (-30..+30)", cciNow)
        if cciNow > 100 then
            vCci = (cciNow < cciPrev and lastC < prevC) and -1 or 0
            rsn = (vCci < 0) and format("CCI %.0f reversing down from overbought (>100)", cciNow)
                or format("CCI %.0f extended (>100), awaiting price turn", cciNow)
        elseif cciNow < -100 then
            vCci = (cciNow > cciPrev and lastC > prevC) and 1 or 0
            rsn = (vCci > 0) and format("CCI %.0f reversing up from oversold (<-100)", cciNow)
                or format("CCI %.0f depressed (<-100), awaiting price turn", cciNow)
        elseif cciNow > 30 then vCci = 1; rsn = format("CCI %.0f in positive trend (+30..+100)", cciNow)
        elseif cciNow < -30 then vCci = -1; rsn = format("CCI %.0f in negative trend (-100..-30)", cciNow) end
        addOsc("CCI(20)", cciNow, format("%d", floor(cciNow + 0.5)), vCci, rsn)
    end

    -- 6. Mom(10) / ROC(10): requires n >= 11; +-1.5% deadband avoids 1-silver jitter on cheap mats
    if n < 11 or idx <= 10 then
        addOsc("Mom(10)", nil, "N/A", nil, format("Needs 11 bars (have %d)", n))
    else
        local momBase = bars[idx - 10].close
        local mom10 = H.cleanZero(momBase > 0 and (((lastC - momBase) / momBase) * 100.0) or 0, 0.05)
        local vMom = (mom10 > 1.5) and 1 or ((mom10 < -1.5) and -1 or 0)
        local rsn = format("10-bar %% change (ROC) is %+.1f%% (deadband +-1.5%%)", mom10)
        addOsc("Mom(10)", mom10, format("%+.1f%%", mom10), vMom, rsn)
    end

    -- 7. Will %R(14): requires n >= 14; price-turn confirmation on <=-80 / >=-20
    if n < 14 or not ind.willR or ind.willR[idx] == nil then
        addOsc("Will %R", nil, "N/A", nil, format("Needs 14 bars (have %d)", n))
    else
        local wr = H.cleanZero(ind.willR[idx] or -50, 0.05)
        local wrPrev = ind.willR[prevIdx] or wr
        local vWr, rsn = 0, format("Williams %%R %.1f in mid-range (unsmoothed 14-bar range pos)", wr)
        if wr >= -20 then
            vWr = (wr < wrPrev and lastC < prevC) and -1 or 0
            rsn = (vWr < 0) and format("Will %%R %.1f turning down from overbought (>=-20)", wr)
                or format("Will %%R %.1f near 14-bar highs (>=-20), awaiting turn", wr)
        elseif wr <= -80 then
            vWr = (wr > wrPrev and lastC > prevC) and 1 or 0
            rsn = (vWr > 0) and format("Will %%R %.1f bouncing from oversold (<=-80)", wr)
                or format("Will %%R %.1f near 14-bar lows (<=-80), awaiting turn", wr)
        elseif wr > -45 then vWr = 1; rsn = format("Will %%R %.1f in upper bullish half (unsmoothed range pos)", wr)
        elseif wr < -55 then vWr = -1; rsn = format("Will %%R %.1f in lower bearish half (unsmoothed range pos)", wr) end
        addOsc("Will %R", wr, format("%.1f", wr), vWr, rsn)
    end

    local maActive = maBuy + maNeut + maSell
    local oscActive = oscBuy + oscNeut + oscSell
    local totalBuy = maBuy + oscBuy
    local totalNeut = maNeut + oscNeut
    local totalSell = maSell + oscSell
    local totalSignals = maActive + oscActive
    local maScore = maActive > 0 and ((maBuy - maSell) / maActive) or 0
    local oscScore = oscActive > 0 and ((oscBuy - oscSell) / oscActive) or 0
    local score = 0
    if maActive > 0 and oscActive > 0 then
        score = 0.5 * maScore + 0.5 * oscScore
    elseif maActive > 0 then
        score = maScore
    elseif oscActive > 0 then
        score = oscScore
    end
    local isWarmingUp = (totalSignals < 3)
    local verdictObj = isWarmingUp and H.noDataVerdict() or H.ratingVerdict(score)
    local maVerdict = (maActive == 0) and H.noDataVerdict() or H.ratingVerdict(maScore)
    local oscVerdict = (oscActive == 0) and H.noDataVerdict() or H.ratingVerdict(oscScore)

    return {
        score = score,
        verdict = verdictObj,
        isWarmingUp = isWarmingUp,
        maActive = maActive,
        oscActive = oscActive,
        totalBuy = totalBuy,
        totalNeut = totalNeut,
        totalSell = totalSell,
        totalSignals = totalSignals,
        maxSignals = 15,
        ma  = { buy = maBuy,  neut = maNeut,  sell = maSell,  active = maActive,  score = maScore,  verdict = maVerdict,  details = maDetails },
        osc = { buy = oscBuy, neut = oscNeut, sell = oscSell, active = oscActive, score = oscScore, verdict = oscVerdict, details = oscDetails },
    }
end

function H.computeRatingOnlyIndicators(fullBars, offset, visCount)
    local nFull = #fullBars
    local closes = {}
    for i = 1, nFull do
        closes[i] = fullBars[i].close
    end
    local bars = {}
    for k = 1, visCount do
        bars[k] = fullBars[offset + k]
    end
    local hasRealVarVol = H.barsHaveRealVarVol(bars)
    local idx = visCount
    local prevIdx = max(1, idx - 1)
    local fIdx = offset + idx
    local fPrev = offset + prevIdx

    local function tailSma(period)
        if nFull < period then return nil end
        local s = 0
        for i = fIdx - period + 1, fIdx do s = s + closes[i] end
        return s / period
    end
    local function tailEma(period)
        if nFull < period then return nil end
        local arr = H.calcEMA(closes, period)
        return arr[fIdx]
    end

    local ind = {
        hasRealVarVol = hasRealVarVol,
        ema9  = (nFull >= 9)  and { [idx] = tailEma(9) }  or nil,
        ema12 = (nFull >= 12) and { [idx] = tailEma(12) } or nil,
        sma10 = (nFull >= 10) and { [idx] = tailSma(10) } or nil,
        ema21 = (nFull >= 21) and { [idx] = tailEma(21) } or nil,
        sma20 = (nFull >= 20) and { [idx] = tailSma(20) } or nil,
        ema26 = (nFull >= 26) and { [idx] = tailEma(26) } or nil,
        sma50 = (nFull >= 50) and { [idx] = tailSma(50) } or nil,
    }
    if nFull >= 20 and hasRealVarVol then
        local pv, vs = 0, 0
        for j = fIdx - 19, fIdx do
            local bj = fullBars[j]
            pv = pv + bj.close * bj.volume
            vs = vs + bj.volume
        end
        ind.vwma20 = { [idx] = vs > 0 and (pv / vs) or fullBars[fIdx].close }
    end
    if nFull >= 15 then
        local rArr = H.calcAdaptiveRSI(closes, 14)
        ind.rsi14 = { [prevIdx] = rArr[fPrev] or 50.0, [idx] = rArr[fIdx] or 50.0 }
    end
    if nFull >= 18 then
        local st = H.calcStochastic(fullBars, 14, 3, 3)
        ind.stochK = { [prevIdx] = st.k[fPrev] or 50.0, [idx] = st.k[fIdx] or 50.0 }
        ind.stochD = { [idx] = st.d[fIdx] or 50.0 }
    end
    if nFull >= 34 then
        local mStd = H.calcMACD(closes, 12, 26, 9)
        local mNow = (mStd.macd[fIdx] ~= nil and mStd.signal[fIdx] ~= nil) and mStd.macd[fIdx] or 0
        local sNow = (mStd.macd[fIdx] ~= nil and mStd.signal[fIdx] ~= nil) and mStd.signal[fIdx] or 0
        local hNow = (mStd.macd[fIdx] ~= nil and mStd.signal[fIdx] ~= nil) and (mStd.hist[fIdx] or (mNow - sNow)) or 0
        local hPrev = (mStd.macd[fPrev] ~= nil and mStd.signal[fPrev] ~= nil) and (mStd.hist[fPrev] or (mStd.macd[fPrev] - mStd.signal[fPrev])) or 0
        ind.macd = { [idx] = mNow }
        ind.macdSig = { [idx] = sNow }
        ind.macdHist = { [prevIdx] = hPrev, [idx] = hNow }
    end
    if nFull >= 20 then
        local function cciAt(fi)
            local s20 = max(1, fi - 19)
            local cnt = fi - s20 + 1
            local sumTp = 0
            local tps = {}
            for j = s20, fi do
                local bj = fullBars[j]
                local t = (bj.high + bj.low + bj.close) / 3.0
                tps[j] = t
                sumTp = sumTp + t
            end
            local m = sumTp / cnt
            local md = 0
            for j = s20, fi do md = md + abs(tps[j] - m) end
            md = md / cnt
            local mdFloor = max(1e-4, abs(m) * 0.001)
            return (md < mdFloor) and 0 or ((tps[fi] - m) / (0.015 * md))
        end
        ind.cci20 = { [prevIdx] = cciAt(fPrev), [idx] = cciAt(fIdx) }
    end
    if nFull >= 14 then
        local function wrAt(fi)
            local s14 = max(1, fi - 13)
            local hh, ll = -1e18, 1e18
            for j = s14, fi do
                local bj = fullBars[j]
                if bj.high > hh then hh = bj.high end
                if bj.low < ll then ll = bj.low end
            end
            return (hh == ll) and -50.0 or (-100.0 * (hh - fullBars[fi].close) / (hh - ll))
        end
        ind.willR = { [prevIdx] = wrAt(fPrev), [idx] = wrAt(fIdx) }
    end
    return bars, ind
end

function H.computeTechnicalRatingScoreOnly(bars, ind, fullBarCount)
    local idx = type(bars) == "table" and #bars or 0
    local prevIdx = max(1, idx - 1)
    local n = fullBarCount or idx
    local lastC = (idx >= 1 and bars[idx] and bars[idx].close) or 0
    local prevC = (idx >= 1 and bars[prevIdx] and bars[prevIdx].close) or lastC
    local hasVarVol = (ind.hasRealVarVol ~= nil) and ind.hasRealVarVol or H.barsHaveRealVarVol(bars)
    local mTol = (lastC < 1.0) and 0.00005 or 0.005
    local db = C.TECH_MA_DEADBAND
    local upMul = 1.0 + db
    local dnMul = 1.0 - db

    local maBuy, maNeut, maSell = 0, 0, 0
    local function voteMa(req, val, needVarVol)
        if n < req or not val or (needVarVol and not hasVarVol) then return end
        if lastC > val * upMul then maBuy = maBuy + 1
        elseif lastC < val * dnMul then maSell = maSell + 1
        else maNeut = maNeut + 1 end
    end
    voteMa(9,  ind.ema9 and ind.ema9[idx], false)
    voteMa(12, ind.ema12 and ind.ema12[idx], false)
    voteMa(10, ind.sma10 and ind.sma10[idx], false)
    voteMa(21, ind.ema21 and ind.ema21[idx], false)
    voteMa(20, ind.sma20 and ind.sma20[idx], false)
    voteMa(20, ind.vwma20 and ind.vwma20[idx], true)
    voteMa(26, ind.ema26 and ind.ema26[idx], false)
    voteMa(50, ind.sma50 and ind.sma50[idx], false)

    local oscBuy, oscNeut, oscSell = 0, 0, 0
    local function tallyOsc(vote)
        if vote > 0 then oscBuy = oscBuy + 1
        elseif vote < 0 then oscSell = oscSell + 1
        else oscNeut = oscNeut + 1 end
    end

    local oscRsi = nil
    if n >= 15 and ind.rsi14 and ind.rsi14[idx] ~= nil then
        local rNow = H.cleanZero(ind.rsi14[idx] or 50, 0.005)
        oscRsi = rNow
        local rPrev = ind.rsi14[prevIdx] or rNow
        local vRsi = 0
        if rNow >= 70 then
            if rNow < rPrev and lastC < prevC then vRsi = -1 end
        elseif rNow <= 30 then
            if rNow > rPrev and lastC > prevC then vRsi = 1 end
        elseif rNow > 52 and rNow >= rPrev then vRsi = 1
        elseif rNow < 48 and rNow <= rPrev then vRsi = -1 end
        tallyOsc(vRsi)
    end
    if n >= 18 and ind.stochK and ind.stochK[idx] ~= nil and ind.stochD and ind.stochD[idx] ~= nil then
        local sk = H.cleanZero(ind.stochK[idx], 0.05)
        local sd = ind.stochD[idx]
        local skPrev = ind.stochK[prevIdx] or sk
        local vStoch = 0
        if sk >= 80 then vStoch = (lastC < prevC and sk < skPrev) and -1 or 0
        elseif sk <= 20 then vStoch = (lastC > prevC and sk > skPrev) and 1 or 0
        elseif sk > sd then vStoch = 1
        elseif sk < sd then vStoch = -1 end
        tallyOsc(vStoch)
    end
    if n >= 34 and ind.macd and ind.macd[idx] ~= nil then
        local mNow = H.cleanZero(ind.macd[idx] or 0, mTol)
        local sNow = H.cleanZero((ind.macdSig and ind.macdSig[idx]) or 0, mTol)
        local mDiff = mNow - sNow
        local mBand = max(1e-4, lastC * C.TECH_MACD_DEADBAND_RATIO)
        tallyOsc((mDiff > mBand) and 1 or ((mDiff < -mBand) and -1 or 0))
    end
    if n >= 34 and ind.macdHist and ind.macdHist[idx] ~= nil then
        local hNow = H.cleanZero(ind.macdHist[idx] or 0, mTol)
        local hPrev = H.cleanZero(ind.macdHist[prevIdx] or hNow, mTol)
        local hBand = max(1e-4, lastC * C.TECH_HIST_DEADBAND_RATIO)
        tallyOsc((hNow > hBand and hNow >= hPrev) and 1 or ((hNow < -hBand and hNow <= hPrev) and -1 or 0))
    end
    if n >= 20 and ind.cci20 and ind.cci20[idx] ~= nil then
        local cciNow = H.cleanZero(ind.cci20[idx] or 0, 0.5)
        local cciPrev = ind.cci20[prevIdx] or cciNow
        local vCci = 0
        if cciNow > 100 then vCci = (cciNow < cciPrev and lastC < prevC) and -1 or 0
        elseif cciNow < -100 then vCci = (cciNow > cciPrev and lastC > prevC) and 1 or 0
        elseif cciNow > 30 then vCci = 1
        elseif cciNow < -30 then vCci = -1 end
        tallyOsc(vCci)
    end
    if n >= 11 and idx > 10 then
        local momBase = bars[idx - 10].close
        local mom10 = H.cleanZero(momBase > 0 and (((lastC - momBase) / momBase) * 100.0) or 0, 0.05)
        tallyOsc((mom10 > 1.5) and 1 or ((mom10 < -1.5) and -1 or 0))
    end
    if n >= 14 and ind.willR and ind.willR[idx] ~= nil then
        local wr = H.cleanZero(ind.willR[idx] or -50, 0.05)
        local wrPrev = ind.willR[prevIdx] or wr
        local vWr = 0
        if wr >= -20 then vWr = (wr < wrPrev and lastC < prevC) and -1 or 0
        elseif wr <= -80 then vWr = (wr > wrPrev and lastC > prevC) and 1 or 0
        elseif wr > -45 then vWr = 1
        elseif wr < -55 then vWr = -1 end
        tallyOsc(vWr)
    end

    local maActive = maBuy + maNeut + maSell
    local oscActive = oscBuy + oscNeut + oscSell
    local totalSignals = maActive + oscActive
    local maScore = maActive > 0 and ((maBuy - maSell) / maActive) or 0
    local oscScore = oscActive > 0 and ((oscBuy - oscSell) / oscActive) or 0
    local score = 0
    if maActive > 0 and oscActive > 0 then
        score = 0.5 * maScore + 0.5 * oscScore
    elseif maActive > 0 then
        score = maScore
    elseif oscActive > 0 then
        score = oscScore
    end
    local isWarmingUp = (totalSignals < 3)
    local verdictObj = isWarmingUp and H.noDataVerdict() or H.ratingVerdict(score)
    return {
        verdictText = (verdictObj and verdictObj.text) or "NO DATA",
        score = score,
        barCount = n,
        isWarmingUp = isWarmingUp,
        oscRsi = oscRsi,
    }
end

function H.computeRealHourlyTech(itemID, econKey, now, liveSnap)
    local id = H.posInt(itemID)
    if not id then
        return { verdictText = "NO DATA", score = 0, barCount = 0, isWarmingUp = true }
    end
    local effNow = H.nowSec(now)
    local ls = liveSnap
    if ls == nil then
        ls = H.getLivePriceSnapshot(id, econKey)
    end
    local bars = H.readRealHourlyHistory(id, econKey, effNow, ls, true)
    local useBars = nil
    if type(bars) == "table" and #bars >= 2 then
        useBars = bars
    else
        local dBars = H.readRealDailyHistory(id, econKey, effNow, ls, bars, true)
        if type(dBars) == "table" and #dBars >= 2 then
            useBars = dBars
        end
    end
    if not useBars then
        return { verdictText = "NO DATA", score = 0, barCount = 0, isWarmingUp = true }
    end
    local nFull = #useBars
    local vis = min(nFull, C.VISIBLE_BARS)
    local offset = max(0, nFull - vis)
    local cleanBars, cleanOff, cleanVis = H.clampHourlyBarsHampel(useBars, offset, vis)
    local visBars, ind = H.computeRatingOnlyIndicators(cleanBars, cleanOff, cleanVis)
    return H.computeTechnicalRatingScoreOnly(visBars, ind, nFull)
end

M.Indicators = {
    SMA = H.calcSMA,
    EMA = H.calcEMA,
    VWMA = H.calcVWMA,
    BollingerBands = H.calcBollinger,
    VWAP = H.calcVWAP,
    WilderRSI = H.calcWilderRSI,
    Stochastic = H.calcStochastic,
    MACD = H.calcMACD,
    FindMacdCrosses = H.findMacdCrosses,
    CCI = H.calcCCI,
    WilliamsR = H.calcWilliamsR,
    Beta = H.calcBeta,
    Vol30D = H.calcVol30D,
    Pearson = H.calcPearson,
    JacobiEigenvalues = H.jacobiEigenvalues,
    Squarify = H.squarify,
    RRGTrail = H.computeRRGTrail,
    PivotSet = H.calcPivotSet,
    SteppedSessionPivots = H.buildSteppedSessionPivots,
    TechnicalRating = H.computeTechnicalRating,
}

---------------------------------------------------------------------------------------------------
-- 4. Factor-Correlated Universe & Live-Anchored Series Generation
---------------------------------------------------------------------------------------------------
function H.buildFactors(totalDays)
    local rng = H.makeRng(91357)
    local nRet = totalDays - 1
    local factors = { raid = {}, herb = {}, craft = {}, ench = {}, elem = {}, equip = {} }
    for d = 1, nRet do
        factors.raid[d] = H.gaussian(rng)
        factors.herb[d] = H.gaussian(rng)
        factors.craft[d] = H.gaussian(rng)
        factors.ench[d] = H.gaussian(rng)
        factors.elem[d] = H.gaussian(rng)
        factors.equip[d] = H.gaussian(rng)
    end
    local offset = nRet - 64
    for d = 1, nRet do
        local gIdx = d - offset - 1 -- maps visible tail onto 0..63
        if gIdx >= 0 then
            factors.raid[d]  = factors.raid[d]  + 0.80 * H.gaussBell(gIdx, 35, 1.4) - 0.80 * H.gaussBell(gIdx, 40, 1.4)
            factors.herb[d]  = factors.herb[d]  + 1.05 * H.gaussBell(gIdx, 37, 1.4) - 1.05 * H.gaussBell(gIdx, 42, 1.4)
            factors.craft[d] = factors.craft[d] + 1.10 * H.gaussBell(gIdx, 40, 1.4) - 1.10 * H.gaussBell(gIdx, 45, 1.4)
            factors.elem[d]  = factors.elem[d]  - 1.05 * H.gaussBell(gIdx, 42, 1.4) + 1.05 * H.gaussBell(gIdx, 47, 1.4)
            factors.equip[d] = factors.equip[d] + 0.90 * H.gaussBell(gIdx, 39, 1.5) - 0.85 * H.gaussBell(gIdx, 44, 1.5)
        end
    end
    local function zeroSlice(arr, sIdx, eIdx)
        if eIdx < sIdx then return end
        local sum = 0
        for i = sIdx, eIdx do sum = sum + arr[i] end
        local m = sum / (eIdx - sIdx + 1)
        for i = sIdx, eIdx do arr[i] = arr[i] - m end
    end
    for _, arr in pairs(factors) do
        zeroSlice(arr, 1, max(1, offset + 34))
        zeroSlice(arr, max(1, offset + 35), nRet)
    end
    return factors
end

function H.buildAnchoredDailyBars(spec, factors, econKey, now)
    local liveSnap = H.getLivePriceSnapshot(spec.itemID, econKey)
    local hourlyReal, hourlyCount = H.readRealHourlyHistory(spec.itemID, econKey, now, liveSnap)
    local dailyReal, dailyCount = H.readRealDailyHistory(spec.itemID, econKey, now, liveSnap, hourlyReal)

    -- 100% REAL PATH: ZERO PRNG bars whenever real snapshot/DB history exists!
    if dailyCount >= 2 or hourlyCount >= 2 then
        return dailyReal, "live", liveSnap, dailyCount, hourlyReal, hourlyCount
    end

    -- LIVE SPOT ONLY PATH: ZERO PRNG bars when live snapshot price exists without 24H/7D history!
    if liveSnap ~= nil and liveSnap.priceGold and liveSnap.priceGold > 0 then
        local spotG = H.roundPrice(liveSnap.priceGold)
        local spotTs = (liveSnap.timestamp and liveSnap.timestamp > 0) and liveSnap.timestamp or now
        local vol = 1
        if liveSnap.estDailyVol and liveSnap.estDailyVol > 0 then
            vol = max(1, floor(liveSnap.estDailyVol + 0.5))
        elseif liveSnap.listed and liveSnap.listed > 0 then
            vol = max(1, floor(liveSnap.listed + 0.5))
        end
        local barUtcOff = H.realmUtcOffsetSec(now, nil, true)
        local ds = H.formatBarDate(spotTs, "3M", true, barUtcOff)
        local spotBar = {
            d = floor(spotTs / 86400),
            open = spotG, high = spotG, low = spotG, close = spotG, volume = vol,
            o = spotG, h = spotG, l = spotG, c = spotG, v = vol,
            ts = spotTs, date = ds, axisLabel = ds, isReal = true, hasRealVol = false,
        }
        return { spotBar }, "spot_only", liveSnap, 1, {}, 0
    end

    -- Offline fallback ONLY when liveSnap == nil and neither real daily nor real hourly history exists
    local warmup = C.WARMUP_BARS
    local visCount = C.VISIBLE_BARS
    local total = warmup + visCount
    local targetLast = max(0.05, spec.targetLast)
    local baseVol = spec.baseVol

    local rng = H.makeRng(spec.seed + 131)
    local ld = spec.load
    local logRets = {}
    for d = 1, total - 1 do
        local z = ld.raid * factors.raid[d]
            + ld.herb * factors.herb[d]
            + ld.craft * factors.craft[d]
            + ld.ench * factors.ench[d]
            + ld.elem * factors.elem[d]
            + (ld.equip or 0) * (factors.equip and factors.equip[d] or 0)
            + ld.idio * H.gaussian(rng)
        local r = (d == total - 1) and (spec.lastDayBias + 0.0015 * z) or (spec.drift + z * spec.vol * 0.90)
        if spec.sym == "MSLV" and d == total - 1 then r = 0.0 end
        logRets[d] = H.clamp(r, -0.085, 0.085)
    end

    local closes = {}
    closes[total] = targetLast
    for d = total - 1, 1, -1 do
        closes[d] = max(0.02, closes[d + 1] / exp(logRets[d]))
    end

    local bars = {}
    local curDayStart = floor(now / 86400) * 86400 + 43200
    local barUtcOff = H.realmUtcOffsetSec(now, nil, true)
    for d = 1, total do
        local ts = curDayStart - (total - d) * 86400
        local prevC = d == 1 and closes[1] or closes[d - 1]
        local close = H.roundPrice(closes[d])
        local open = H.roundPrice(max(0.01, prevC * (1.0 + (rng() - 0.5) * spec.vol * 0.35)))
        local bodyHi, bodyLo = max(open, close), min(open, close)
        local high = H.roundPrice(bodyHi * (1.0 + 0.003 + rng() * spec.vol * 0.62))
        local low = H.roundPrice(max(0.01, bodyLo * (1.0 - 0.003 - rng() * spec.vol * 0.62)))
        local weeklyCycle = 1.0 + 0.14 * sin((((d - 1) % 7) / 7.0) * pi * 2.0 - 0.5)
        local absRet = d > 1 and abs(logRets[d - 1]) or 0.014
        local v = baseVol * weeklyCycle * (1.0 + min(0.75, absRet * 12.0)) * exp(H.gaussian(rng) * 0.13)
        if d == total and d > 21 then
            local p20 = 0
            for j = d - 20, d - 1 do p20 = p20 + bars[j].volume end
            v = (p20 / 20.0) * spec.lastVolMult
        end
        local vol = max(12, floor(v + 0.5))
        local dateStr = H.formatBarDate(ts, "3M", d == total, barUtcOff)
        bars[d] = {
            open = open, high = max(high, open, close), low = min(low, open, close), close = close, volume = vol,
            o = open, h = max(high, open, close), l = min(low, open, close), c = close, v = vol,
            ts = ts, date = dateStr, axisLabel = dateStr, isReal = false,
        }
    end
    return bars, "anchored", nil, 0, {}, 0
end

function H.buildReal4HBars(hourlyReal, utcOffset)
    -- Uniform 4H buckets aggregated strictly from real hourly bars (ZERO daily-bar splicing!)
    local b4Map, b4Keys = {}, {}
    if type(hourlyReal) == "table" and #hourlyReal > 0 then
        for i = 1, #hourlyReal do
            local hb = hourlyReal[i]
            local bk = floor((hb.ts or 0) / 14400)
            local e = b4Map[bk]
            local hasRV = (hb.hasRealVol == true) and 1 or 0
            if not e then
                e = {
                    bk = bk, open = hb.open, high = hb.high, low = hb.low, close = hb.close,
                    volume = hb.volume or 1, ts = hb.ts, hoursCount = 1, realVolHours = hasRV,
                }
                b4Map[bk] = e
                b4Keys[#b4Keys + 1] = bk
            else
                if hb.high > e.high then e.high = hb.high end
                if hb.low < e.low then e.low = hb.low end
                e.close = hb.close
                e.volume = e.volume + (hb.volume or 0)
                e.hoursCount = e.hoursCount + 1
                e.realVolHours = e.realVolHours + hasRV
                if (hb.ts or 0) > (e.ts or 0) then e.ts = hb.ts end
            end
        end
        tsort(b4Keys)
    end

    local out = {}
    for i = 1, #b4Keys do
        local e = b4Map[b4Keys[i]]
        out[#out + 1] = {
            open = e.open, high = e.high, low = e.low, close = e.close,
            volume = max(1, floor(e.volume + 0.5)), ts = e.ts,
            hoursCount = e.hoursCount,
            hasRealVol = (e.hoursCount > 0 and e.realVolHours == e.hoursCount),
        }
    end

    local n = #out
    if n > C.VISIBLE_BARS then
        local trimmed = {}
        for i = n - C.VISIBLE_BARS + 1, n do trimmed[#trimmed + 1] = out[i] end
        out = trimmed
        n = #out
    end
    local barUtcOff = utcOffset
    if barUtcOff == nil then
        barUtcOff = H.realmUtcOffsetSec(n > 0 and out[n].ts or nil, nil, true)
    end
    local prevC = nil
    for i = 1, n do
        local b = out[i]
        local o = prevC or b.open
        local c = b.close
        local hi = max(b.high, o, c)
        local lo = min(b.low, o, c)
        local ds = H.formatBarDate(b.ts, "4H", i == n, barUtcOff)
        b.open, b.high, b.low, b.close = o, hi, lo, c
        b.o, b.h, b.l, b.c, b.v = o, hi, lo, c, b.volume
        b.date, b.axisLabel, b.isReal = ds, ds, true
        b.isForming = (i == n and (b.hoursCount or 4) < 4)
        prevC = c
    end
    return out
end

function H.buildDeepDiveBars(sec, tfKey, now, utcOffset, skipDateFmt)
    -- LIVE SPOT ONLY: return 1 real spot bar with ZERO PRNG bars!
    if sec and sec.dataMode == "spot_only" then
        local spotSeries = (type(sec.dailyFull) == "table" and #sec.dailyFull >= 1) and sec.dailyFull or {}
        return spotSeries, 0, #spotSeries, true, nil
    end

    local hasHourly = type(sec.hourlyReal) == "table" and #sec.hourlyReal >= 2
    local hasDaily = type(sec.dailyReal) == "table" and #sec.dailyReal >= 2
    local effUtcOff = utcOffset
    if effUtcOff == nil then
        effUtcOff = H.realmUtcOffsetSec(now, nil, true)
    end

    -- 100% REAL PATH: ZERO PRNG when real snapshot/DB data exists!
    if hasHourly or hasDaily then
        local realSeries
        local tfFallbackFrom = nil
        if (tfKey == "1H" or tfKey == "15m") and hasHourly then
            realSeries = sec.hourlyReal
        elseif tfKey == "4H" then
            realSeries = H.buildReal4HBars(sec.hourlyReal, effUtcOff)
            if #realSeries < 4 then
                realSeries = hasHourly and sec.hourlyReal or sec.dailyReal
                tfFallbackFrom = "4H"
            end
        elseif (tfKey == "1D" or tfKey == "1W") and hasDaily then
            realSeries = sec.dailyReal
        else
            realSeries = hasHourly and sec.hourlyReal or sec.dailyReal
            tfFallbackFrom = tfKey
        end
        local n = #realSeries
        local vis = min(n, C.VISIBLE_BARS)
        local warmup = max(0, n - vis)
        return realSeries, warmup, vis, true, tfFallbackFrom
    end

    -- Offline anchored fallback ONLY when zero real history exists
    local tf = C.DEEP_TF[tfKey] or C.DEEP_TF["4H"]
    local warmup = C.DEEP_WARMUP_BARS
    local visible = C.VISIBLE_BARS
    local total = warmup + visible
    local rng = H.makeRng((sec.seed or 4201) + tf.seedOff)
    local effVol = (sec.vol or 0.018) * tf.volScale
    local effDrift = (sec.drift or 0.001) * tf.volScale
    local regime = sec.regime or "range"
    local tick = sec.tick or 0.05
    local price = sec.lastPrice * (regime == "pullback" and 1.07 or 0.94)
    local raw = {}

    for i = 1, total do
        local visIdx = i - warmup - 1
        local bias, vMult = effDrift, 1.0
        if regime == "breakout" then
            if visIdx < 0 then bias = 0.0008 * tf.volScale; vMult = 0.80
            elseif visIdx < 16 then bias = 0.0022 * tf.volScale; vMult = 0.90
            elseif visIdx < 27 then bias = -0.0038 * tf.volScale; vMult = 0.95
            elseif visIdx < 40 then bias = 0.0008 * tf.volScale; vMult = 0.50
            elseif visIdx < 54 then bias = 0.0085 * tf.volScale; vMult = 1.05
            elseif visIdx < 60 then bias = -0.0012 * tf.volScale; vMult = 0.65
            else bias = 0.0095 * tf.volScale; vMult = 0.95 end
        elseif regime == "trend_up" then
            bias = ((visIdx > 25 and visIdx < 36) and -0.003 or 0.0022) * tf.volScale
            vMult = visIdx > 45 and 1.15 or 0.90
        elseif regime == "pullback" then
            bias = (visIdx < 25 and 0.0012 or (visIdx < 52 and -0.0038 or -0.0015)) * tf.volScale
        elseif regime == "squeeze" then
            bias = (visIdx < 48 and 0.0004 or 0.0052) * tf.volScale
            vMult = (visIdx > 20 and visIdx < 48) and 0.55 or 1.20
        else
            bias = sin(visIdx / 7.0) * 0.0032 * tf.volScale
            vMult = 0.85
        end
        local open = price
        local ret = bias + H.gaussian(rng) * effVol * vMult
        local close = max(tick * 5, open * (1.0 + ret))
        local bHi, bLo = max(open, close), min(open, close)
        local high = bHi + abs(H.gaussian(rng)) * effVol * vMult * 0.58 * open
        local low = max(tick * 3, bLo - abs(H.gaussian(rng)) * effVol * vMult * 0.58 * open)
        local ts = now - (total - i) * tf.stepSec
        local dt = H.dateTable(ts)
        local hr = dt.hour or 18
        local raidBoost = (hr == 16 or hr == 19 or hr == 20) and 1.32 or (hr == 4 and 0.72 or 1.0)
        local moveBoost = 1.0 + min(2.4, abs(ret) / max(1e-4, effVol * 0.65))
        local vol = max(5, floor((sec.baseVol or 300) * tf.volQtyScale * raidBoost * moveBoost * (0.68 + rng() * 0.68) + 0.5))
        raw[i] = { open = open, high = high, low = low, close = close, volume = vol, ts = ts }
        price = close
    end

    local ratio = sec.lastPrice / max(0.01, raw[total].close)
    local barUtcOff = effUtcOff
    local out = {}
    for i = 1, total do
        local b = raw[i]
        local o = H.roundTick(b.open * ratio, tick)
        local c = (i == total) and H.roundPrice(sec.lastPrice) or H.roundTick(b.close * ratio, tick)
        local h = max(o, c, H.roundTick(b.high * ratio, tick))
        local l = min(o, c, H.roundTick(b.low * ratio, tick))
        local ds = skipDateFmt and "" or H.formatBarDate(b.ts, tfKey, i == total, barUtcOff)
        out[i] = {
            open = o, high = h, low = l, close = c, volume = b.volume,
            o = o, h = h, l = l, c = c, v = b.volume,
            ts = b.ts, date = ds, axisLabel = ds, isReal = false,
        }
    end
    return out, warmup, visible, false, nil
end

function H.bucketAskPrice(rawPx)
    if rawPx < 0.25 then return H.round(rawPx, 4) end
    return H.round(rawPx, 2)
end

function H.bucketDepthTiers(tiers)
    local src = {}
    if type(tiers) == "table" then
        local maxLv = min(10, #tiers)
        for lv = 1, maxLv do
            local t = tiers[lv]
            local rPx = H.round((H.safeNum(t.price, 0) or 0) / 10000.0, 4)
            local qty = max(1, floor((H.safeNum(t.qty, 1) or 1) + 0.5))
            if rPx > 0 then
                src[#src + 1] = { rawPx = rPx, px = H.bucketAskPrice(rPx), qty = qty }
            end
        end
        tsort(src, function(a, b) return a.rawPx < b.rawPx end)
    end
    local merged = {}
    for i = 1, #src do
        local s = src[i]
        local prev = merged[#merged]
        local tol = (prev and prev.px < 0.25) and 0.00005 or 0.005
        if prev and abs(prev.px - s.px) < tol then
            local newQty = prev.qty + s.qty
            prev._notRaw = prev._notRaw + (s.qty * s.rawPx)
            prev.qty = newQty
            prev.rawPx = H.round(prev._notRaw / max(1, newQty), 4)
        else
            merged[#merged + 1] = {
                px = s.px, rawPx = s.rawPx, qty = s.qty, _notRaw = s.qty * s.rawPx,
            }
        end
    end
    return merged
end

H._cdOut = H._cdOut or {}
H._cdMemo = H._cdMemo or {}
H._cdMemoSig = nil
H._rgSigBuf = H._rgSigBuf or {}

function H.collectCraftReagentIds(itemID, singleRec)
    local rbo = (type(ns.RECIPES_BY_OUTPUT) == "table") and ns.RECIPES_BY_OUTPUT or nil
    local seen, out = {}, {}
    local function visit(id, recOv, depth)
        if not id or depth > 3 then return end
        local list = nil
        if recOv ~= nil then
            list = { recOv }
        elseif rbo and type(rbo[id]) == "table" then
            local raw = rbo[id]
            list = (raw[1] ~= nil) and raw or { raw }
        end
        if not list then return end
        for i = 1, #list do
            local r = list[i]
            local rgs = type(r) == "table" and (r.reagents or r.r) or nil
            if type(rgs) == "table" then
                for k = 1, #rgs do
                    local rg = rgs[k]
                    local rid = type(rg) == "table" and (rg[1] or rg.itemID or rg.id) or nil
                    if rid and rid ~= id and not seen[rid] then
                        seen[rid] = true
                        out[#out + 1] = rid
                        if depth < 3 and rbo and rbo[rid] ~= nil then
                            visit(rid, nil, depth + 1)
                        end
                    end
                end
            end
        end
    end
    visit(itemID, singleRec, 1)
    return out
end

function H.computeReagentLiveSig(rgIds, liveBank)
    if type(rgIds) ~= "table" or #rgIds == 0 or type(liveBank) ~= "table" then
        return ""
    end
    local buf = H._rgSigBuf
    local n = 0
    for i = 1, #rgIds do
        local rid = rgIds[i]
        local e = liveBank[rid]
        if type(e) == "table" then
            n = n + 1
            buf[n] = format("%d:%s:%s", rid, tostring(e.price or e.minBuyout or ""), tostring(e.qty or ""))
        elseif type(e) == "number" then
            n = n + 1
            buf[n] = format("%d:%s", rid, tostring(e))
        end
    end
    if n == 0 then return "" end
    return table.concat(buf, ";", 1, n)
end

function H.getCraftDefenseMemoSig(econKey)
    local sp = (type(ns.snapshotParsed) == "table" and econKey) and ns.snapshotParsed[econKey] or nil
    local snapUpd = (type(sp) == "table" and type(sp.meta) == "table" and H.safeNum(sp.meta.updatedAt, 0)) or 0
    local db = _G.MerchantMasterDB
    local ahPrices = (type(db) == "table" and type(db.ahPrices) == "table") and db.ahPrices or nil
    local liveBank = (ahPrices and econKey and type(ahPrices[econKey]) == "table") and ahPrices[econKey] or nil
    local liveAt = (type(liveBank) == "table" and H.safeNum(liveBank._scannedAt, 0)) or 0
    local itemRev = (type(ns.priceItemRevision) == "number") and ns.priceItemRevision or 0
    local pRev = (type(ns.GetPriceDataRevision) == "function" and ns.GetPriceDataRevision())
        or (ns.priceCacheEpoch or 0)
    local priceMode = (type(ns.GetEffectivePriceSource) == "function" and ns.GetEffectivePriceSource())
        or (type(db) == "table" and db.priceSource) or "auto"
    local barterRank = (type(ns.GetBarteringRank) == "function" and ns.GetBarteringRank()) or 0
    local dbBarter = (type(db) == "table" and db.superListBartering) or "auto"
    local subMode = (type(db) == "table" and db.subCraftMode) or "smart"
    local baseSig = format("%s|%s|%s|%s|%s|%s|%s|%s|%s|%s",
        tostring(econKey or ""), tostring(snapUpd), tostring(liveAt),
        tostring(sp or ""), tostring(liveBank or ""),
        tostring(itemRev), tostring(priceMode), tostring(barterRank), tostring(dbBarter), tostring(subMode))
    return baseSig, pRev, liveBank
end

function H.resolveCraftDefenseProfile(sec, econKey)
    if type(sec) ~= "table" or not sec.itemID then return end
    if econKey == nil then econKey = sec._craftDefenseEcon end
    if sec._craftDefenseResolved and sec._craftDefenseEcon == econKey then return end
    sec._craftDefenseResolved = true
    sec._craftDefenseEcon = econKey
    local cd = ns.CraftDefense
    if not cd or type(cd.GetItemMoatTier) ~= "function" then return end

    local id = sec.itemID
    -- Cooldown (M3) recipes are exempt from elastic ceilings & below-mat floors (saves Hist7d reads)
    if sec.craftIsCooldown == true then
        sec.isCrafted = true
        sec.craftMoatTier = 3
        sec.craftMoatMask = 512
        sec.craftMoatLabel = (cd.MOAT_TIER_LABELS and cd.MOAT_TIER_LABELS[3]) or "M3 CAP"
        sec.craftIsLevelingRisk = false
        sec.craftElasticCeilG = nil
        return
    end

    local sig, pRev, liveBank = H.getCraftDefenseMemoSig(econKey)
    if H._cdMemoSig ~= sig then
        H._cdMemo = {}
        H._cdMemoSig = sig
    end
    local rawRecPtr = (type(ns.RECIPES_BY_OUTPUT) == "table") and ns.RECIPES_BY_OUTPUT[id] or nil
    local rec = H._cdMemo[id]
    if rec ~= nil and type(rec) == "table" and rec.rawRecPtr ~= rawRecPtr then
        rec = nil
    elseif rec == false and rawRecPtr ~= nil then
        rec = nil
    elseif rec ~= nil and type(rec) == "table" and rec.notCrafted ~= true and rec.pRev ~= pRev then
        -- When only priceCacheEpoch changed (e.g. unrelated item / UI-037 tick), re-evaluate ONLY if
        -- one of this craft's reagents actually changed in liveBank (preserves <=35 Hist7d invariant).
        local curRgSig = H.computeReagentLiveSig(rec.rgIds, liveBank)
        if curRgSig ~= rec.rgLiveSig then
            rec = nil
        else
            rec.pRev = pRev
        end
    end
    if rec == nil then
        -- Raw DE materials (Lesser/Greater Essences, Dusts, Shards) have 3:1 split/merge recipes
        -- but are finite raw enchanting reagents, NOT elastic crafted goods.
        if type(ns.DE_MAT_INFO) == "table" and ns.DE_MAT_INFO[id] ~= nil then
            rec = { notCrafted = true, rawRecPtr = rawRecPtr }
        else
            local mt, mm = cd.GetItemMoatTier(id)
            local singleRec = nil
            if mt == nil and rawRecPtr ~= nil then
                if type(rawRecPtr) == "table" and rawRecPtr[1] == nil and (rawRecPtr.reagents ~= nil or rawRecPtr.r ~= nil) then
                    singleRec = rawRecPtr
                    if type(cd.GetRecipeMoatTier) == "function" then
                        mt, mm = cd.GetRecipeMoatTier(rawRecPtr)
                    else
                        mt, mm = 0, 0
                    end
                end
            end
            if mt == nil then
                rec = { notCrafted = true, rawRecPtr = rawRecPtr }
            elseif mt >= 3 then
                rec = {
                    notCrafted = false,
                    rawRecPtr = rawRecPtr,
                    pRev = pRev,
                    rgIds = nil,
                    rgLiveSig = "",
                    mt = mt,
                    mm = mm or 0,
                    moatLabel = (cd.MOAT_TIER_LABELS and cd.MOAT_TIER_LABELS[mt]) or ("M" .. tostring(mt)),
                    isLvl = false,
                    isChronicBelow = false,
                    singleRec = singleRec,
                    normC = nil,
                    hasHighWick = false,
                    hasLowWick = false,
                    hasThinMajor = false,
                    hasCrashReagent = false,
                }
            else
                local isLvl, lvlReason = false, nil
                if type(cd.ClassifyLevelingByproduct) == "function" then
                    if singleRec ~= nil then
                        isLvl, lvlReason = cd.ClassifyLevelingByproduct(id, singleRec, econKey)
                    else
                        isLvl, lvlReason = cd.ClassifyLevelingByproduct(id, econKey)
                    end
                end
                if lvlReason == "STRUCTURAL_RAW_UPCYCLE" then
                    rec = { notCrafted = true, rawRecPtr = rawRecPtr }
                else
                    -- HYBRID_MOAT_OVERRIDE (sc < 0 endgame items trading below mat cost) blocks BUY <MAT
                    -- via IsVerifiedBelowMatBargain Gate 2, but is NOT a skill-up leveling dump.
                    local isSkillDump = (mt < 3) and (isLvl == true) and (lvlReason ~= "HYBRID_MOAT_OVERRIDE")
                    local rgIds = H.collectCraftReagentIds(id, singleRec)
                    rec = {
                        notCrafted = false,
                        rawRecPtr = rawRecPtr,
                        pRev = pRev,
                        rgIds = rgIds,
                        rgLiveSig = H.computeReagentLiveSig(rgIds, liveBank),
                        mt = mt,
                        mm = mm or 0,
                        moatLabel = (cd.MOAT_TIER_LABELS and cd.MOAT_TIER_LABELS[mt]) or ("M" .. tostring(mt)),
                        isLvl = isSkillDump,
                        isChronicBelow = (isLvl == true),
                        singleRec = singleRec,
                        normC = nil,
                        hasHighWick = false,
                        hasLowWick = false,
                        hasThinMajor = false,
                        hasCrashReagent = false,
                    }
                    if mt < 3 and type(cd.GetNormalizedCraftCost) == "function" then
                        local out = H._cdOut
                        local normC = cd.GetNormalizedCraftCost(id, econKey, {
                            role = "floor",
                            allowSubCraft = true,
                            rec = singleRec,
                            out = out,
                        })
                        if type(normC) == "number" and normC > 0 then
                            rec.normC = normC
                            rec.hasHighWick = (out.hasHighWick == true)
                            rec.hasLowWick = (out.hasLowWick == true)
                            rec.hasThinMajor = (out.hasThinMajor == true)
                            rec.hasCrashReagent = (out.hasCrashReagent == true)
                        end
                    end
                end
            end
        end
        H._cdMemo[id] = rec
    end

    if rec == false or rec.notCrafted == true then
        sec.isCrafted = false
        return
    end

    sec.isCrafted = true
    sec.craftMoatTier = rec.mt
    sec.craftMoatMask = rec.mm
    sec.craftMoatLabel = rec.moatLabel
    sec.craftIsLevelingRisk = rec.isLvl
    sec.craftSingleRec = rec.singleRec
    if rec.normC and rec.normC > 0 then
        sec.normCraftCostG = rec.normC / 10000.0
        sec.craftHasHighWick = rec.hasHighWick
        sec.craftHasLowWick = rec.hasLowWick
        sec.craftHasThinMajor = rec.hasThinMajor
        sec.craftHasCrashReagent = rec.hasCrashReagent
        if rec.mt < 3 then
            local mult = (type(cd.GetElasticCeilingMult) == "function")
                and cd.GetElasticCeilingMult(rec.mt, rec.mm, sec.numAuctions or sec.listedQty)
                or 0
            if mult and mult > 0 then
                sec.craftElasticCeilG = (rec.normC * mult) / 10000.0
            else
                sec.craftElasticCeilG = nil
            end
        else
            sec.craftElasticCeilG = nil
        end
    end
end

function H.buildOrderBook(sec, econKey, preloadedDepth)
    H.resolveCraftDefenseProfile(sec, econKey)
    local spot = max(0.0001, sec.rawMinAskPx or sec.minAskPx or sec.lastPrice or 1.0)
    local mktAvg7d = (sec.marketAvg7d and sec.marketAvg7d > 0) and sec.marketAvg7d or spot
    local histAvg30d = (sec.histAvg30d and sec.histAvg30d > 0) and H.roundPrice(sec.histAvg30d) or nil
    local craftCostG = (sec.craftIsLive and (not sec.craftIsCooldown) and sec.craftCostG and sec.craftCostG > 0) and sec.craftCostG or 0
    local normCraftG = (not sec.craftIsCooldown and sec.normCraftCostG and sec.normCraftCostG > 0) and sec.normCraftCostG or craftCostG
    local cdCraftCostG = (sec.craftIsLive and sec.craftIsCooldown and sec.craftCostG and sec.craftCostG > 0) and sec.craftCostG or 0
    local elasticCeilG = (not sec.craftIsCooldown and sec.craftElasticCeilG and sec.craftElasticCeilG > 0) and sec.craftElasticCeilG or nil
    local isLvlRisk = (sec.craftIsLevelingRisk == true) and (not sec.craftIsCooldown)
    local vendorSellG = sec.vendorSellG or H.resolveVendorSellG(sec.itemID)
    local vendorCapG = C.FOREVER_VENDOR_CAP_G[sec.itemID]

    local liveDepth = nil
    if preloadedDepth ~= nil then
        if type(preloadedDepth) == "table" and #preloadedDepth >= 1 then
            liveDepth = preloadedDepth
        end
    elseif (not sec.isLiveScanOverride) and ns.Pricing and type(ns.Pricing.GetItemSnapshotDepth) == "function" and sec.itemID then
        local ok, tiers = pcall(ns.Pricing.GetItemSnapshotDepth, sec.itemID, econKey)
        if ok and type(tiers) == "table" and #tiers >= 1 then
            liveDepth = tiers
        end
    end

    local rawAsks, dataMode
    if liveDepth then
        dataMode = "live"
        rawAsks = H.bucketDepthTiers(liveDepth)
    elseif sec.hasLivePrice then
        dataMode = "live"
        local rPx = H.round(spot, 4)
        local qty = max(1, floor((sec.listedQty or 1) + 0.5))
        rawAsks = { { rawPx = rPx, px = H.bucketAskPrice(rPx), qty = qty, _notRaw = qty * rPx } }
    else
        dataMode = "anchored"
        rawAsks = {}
        local tick = sec.tick or (spot >= 100 and 0.10 or (spot >= 10 and 0.05 or 0.01))
        local step = max(tick * 2, H.roundTick(spot * 0.0045, tick))
        local baseQ = max(5, floor((sec.baseVol or 100) * 0.12 + 0.5))
        for lv = 0, 4 do
            local aPx = H.bucketAskPrice(spot + lv * step)
            local aQty = max(2, floor(baseQ * (1.0 + lv * 0.35) + 0.5))
            rawAsks[lv + 1] = { rawPx = aPx, px = aPx, qty = aQty, _notRaw = aQty * aPx }
        end
    end

    local cumA, cumANot, maxQty = 0, 0, 1
    local belowQty, aboveQty, belowNot, aboveNot = 0, 0, 0, 0
    local flipQty, flipNot = 0, 0
    local ahNet = (sec and H.safeNum(sec.ahNet, nil)) or H.resolveAhNet(econKey)
    local ahCut = 1.0 - ahNet
    local ahCutPct = floor(ahCut * 100.0 + 0.5)
    local resetTargetG = (elasticCeilG and elasticCeilG > 0) and min(mktAvg7d, elasticCeilG) or mktAvg7d
    local netMktCeil = resetTargetG * ahNet
    local resetCraftTrap = isLvlRisk
        or (elasticCeilG ~= nil and elasticCeilG > 0 and mktAvg7d > elasticCeilG * 1.02)
    for i = 1, #rawAsks do
        local a = rawAsks[i]
        local rowNot = a._notRaw or (a.qty * a.rawPx)
        a._notRaw = nil
        cumA = cumA + a.qty
        a.notional = H.round(rowNot, 2)
        cumANot = cumANot + rowNot
        a.cum = cumA
        a.cumNotional = H.round(cumANot, 2)
        a.isBelowMkt = (a.rawPx <= mktAvg7d + 1e-6)
        a.isFlipProfitable = (not isLvlRisk) and (a.rawPx <= netMktCeil + 1e-6)
        a.isNetProfitBelowMkt = a.isFlipProfitable
        if a.isBelowMkt then
            belowQty = belowQty + a.qty
            belowNot = belowNot + rowNot
        else
            aboveQty = aboveQty + a.qty
            aboveNot = aboveNot + rowNot
        end
        if a.isFlipProfitable then
            flipQty = flipQty + a.qty
            flipNot = flipNot + rowNot
        end
        if a.qty > maxQty then maxQty = a.qty end
    end

    local minAsk = rawAsks[1] and rawAsks[1].px or H.bucketAskPrice(spot)
    local rawMinAsk = rawAsks[1] and rawAsks[1].rawPx or spot
    local maxAsk = rawAsks[#rawAsks] and rawAsks[#rawAsks].px or minAsk
    local totNot = cumANot
    local belowPct = totNot > 1e-6 and ((belowNot / totNot) * 100.0) or 0
    local abovePct = totNot > 1e-6 and max(0, 100.0 - belowPct) or 0
    local totalListed = max(cumA, floor((sec.listedQty or 0) + 0.5))
    local isTopTiersOnly = (cumA < totalListed)
    local isResetTruncated = (isTopTiersOnly and aboveQty == 0)
    local depRate = (ahCut >= 0.14) and 1.00 or 0.20
    local resetDepG = (elasticCeilG and vendorSellG > 0 and belowQty > 0) and max(0.01, belowQty * vendorSellG * depRate) or 0
    local flipDepG = (elasticCeilG and vendorSellG > 0 and flipQty > 0) and max(0.01, flipQty * vendorSellG * depRate) or 0
    local resetNetProfitG = (not isLvlRisk and belowQty > 0) and H.round((belowQty * netMktCeil) - belowNot - resetDepG, 2) or 0
    local flipNetProfitG = (not isLvlRisk and flipQty > 0) and H.round((flipQty * netMktCeil) - flipNot - flipDepG, 2) or 0

    -- 6-Tier Dynamic Box 3 priority: Near Cap (>=70%) > Craft (non-CD) > CD Mats > Vendor Cap > Vendor Floor (>=5%) > Dynamic BE Resale
    local box3Mode, box3Label, box3ValueG, box3Sub
    if vendorCapG and vendorCapG > 0 and rawMinAsk >= 0.70 * vendorCapG then
        box3Mode = "VENDOR_CAP"
        box3Label = "NPC CAP (GRAPHED)"
        box3ValueG = H.roundPrice(vendorCapG)
        box3Sub = format("%.2fg net ceil", vendorCapG * ahNet)
    elseif craftCostG > 0 then
        box3Mode = "CRAFT_COST"
        box3Label = "CRAFT COST"
        box3ValueG = H.roundPrice(craftCostG)
        box3Sub = (sec.craftNetProfitG ~= nil)
            and format("%+.2fg (%+.0f%%)", sec.craftNetProfitG, sec.craftArbPct or 0)
            or "Live reagents"
    elseif cdCraftCostG > 0 then
        box3Mode = "CD_MATS"
        box3Label = "CD MATS"
        box3ValueG = H.roundPrice(cdCraftCostG)
        box3Sub = sec.craftCdHours
            and format("%.0fh CD (%+.2fg)", sec.craftCdHours, sec.craftNetProfitG or 0)
            or "Cooldown mats"
    elseif vendorCapG and vendorCapG > 0 then
        box3Mode = "VENDOR_CAP"
        box3Label = "NPC CAP"
        box3ValueG = H.roundPrice(vendorCapG)
        box3Sub = format("%.2fg net ceil", vendorCapG * ahNet)
    elseif vendorSellG > 0 and vendorSellG >= 0.05 * rawMinAsk then
        box3Mode = "VENDOR_FLOOR"
        box3Label = "VENDOR FLOOR"
        box3ValueG = H.roundPrice(vendorSellG)
        box3Sub = format("%.0f%% of spot", (vendorSellG / max(0.0001, rawMinAsk)) * 100.0)
    else
        box3Mode = "BE_RESALE"
        box3Label = format("%d%% BE RESALE", ahCutPct)
        box3ValueG = H.roundPrice(rawMinAsk / ahNet)
        box3Sub = format("Min resale vs %d%% cut", ahCutPct)
    end

    return {
        isAskOnly = true,
        ahNet = ahNet,
        ahCut = ahCut,
        asks = rawAsks,
        bids = {},
        minAsk = minAsk,
        rawMinAsk = rawMinAsk,
        maxAsk = maxAsk,
        bestAsk = minAsk,
        marketAvg7d = H.roundPrice(mktAvg7d),
        histAvg30d = histAvg30d,
        craftCostG = H.round(craftCostG, 2),
        normCraftCostG = normCraftG > 0 and H.round(normCraftG, 2) or 0,
        cdCraftCostG = H.round(cdCraftCostG, 2),
        craftElasticCeilG = elasticCeilG and H.roundPrice(elasticCeilG) or nil,
        craftMoatTier = sec.craftMoatTier,
        craftMoatLabel = sec.craftMoatLabel,
        craftIsLevelingRisk = isLvlRisk,
        resetCraftTrap = resetCraftTrap,
        resetTargetG = H.roundPrice(resetTargetG),
        vendorSellG = vendorSellG,
        vendorCapG = vendorCapG,
        box3Mode = box3Mode,
        box3Label = box3Label,
        box3ValueG = box3ValueG,
        box3Sub = box3Sub,
        totalAskQty = cumA,
        totalAskNotional = H.round(cumANot, 2),
        totalListed = totalListed,
        isTopTiersOnly = isTopTiersOnly,
        isResetTruncated = isResetTruncated,
        belowMktQty = belowQty,
        aboveMktQty = aboveQty,
        belowMktNotional = H.round(belowNot, 2),
        aboveMktNotional = H.round(aboveNot, 2),
        belowMktPct = H.round(belowPct, 1),
        aboveMktPct = H.round(abovePct, 1),
        belowNetProfitQty = flipQty,
        flipResetCostG = H.round(flipNot, 2),
        flipNetProfitG = flipNetProfitG,
        resetNetProfitG = resetNetProfitG,
        maxCum = max(1, cumA),
        maxQty = maxQty,
        resetToMktCostG = H.round(belowNot, 2),
        dataMode = dataMode,
    }
end

function H.readDepthSummary(itemID, econKey, spotPx, listedQty)
    local rawMinAskPx = spotPx
    local minAskPx = H.bucketAskPrice(spotPx)
    local minAskQty = 0
    local askWallPx = minAskPx
    local supplyValG = (listedQty or 0) * spotPx
    if ns.Pricing and type(ns.Pricing.GetItemSnapshotDepth) == "function" and itemID then
        local ok, tiers = pcall(ns.Pricing.GetItemSnapshotDepth, itemID, econKey)
        if ok and type(tiers) == "table" and #tiers >= 1 then
            local merged = H.bucketDepthTiers(tiers)
            if #merged >= 1 then
                local wallNot, wallP = -1, merged[1].rawPx
                local wallCapPx = merged[1].rawPx * 3.0
                local totQty, totNot = 0, 0
                for i = 1, #merged do
                    local b = merged[i]
                    local nt = b._notRaw or (b.qty * b.rawPx)
                    totQty = totQty + b.qty
                    totNot = totNot + nt
                    if b.rawPx <= wallCapPx and nt > wallNot then wallNot = nt; wallP = b.rawPx end
                end
                rawMinAskPx = merged[1].rawPx
                minAskPx = merged[1].px
                minAskQty = merged[1].qty
                askWallPx = H.bucketAskPrice(wallP)
                local remQty = max(0, (listedQty or 0) - totQty)
                supplyValG = totNot + remQty * wallP
            end
        end
    end
    return minAskPx, minAskQty, askWallPx, H.round(supplyValG, 2), rawMinAskPx
end

function H.computeDailySwingAndSpread(dailyBars, isSpotOnly)
    if isSpotOnly or type(dailyBars) ~= "table" or #dailyBars < 2 then
        return nil, nil
    end
    local n = #dailyBars
    local sIdx = max(1, n - 7)
    local absPcts = {}
    local lo7, hi7 = 1e18, -1e18
    for i = sIdx, n do
        local b = dailyBars[i]
        if b then
            if b.low and b.low < lo7 then lo7 = b.low end
            if b.high and b.high > hi7 then hi7 = b.high end
            if i > sIdx and dailyBars[i - 1] then
                local p0, p1 = dailyBars[i - 1].close, b.close
                if p0 and p0 > 0 and p1 and p1 > 0 then
                    absPcts[#absPcts + 1] = abs((p1 - p0) / p0) * 100.0
                end
            end
        end
    end
    local dailySwingPct = nil
    if #absPcts >= 1 then
        tsort(absPcts)
        dailySwingPct = H.round(H.linearQuantile(absPcts, 0.5), 1)
    end
    local range7dSpreadPct = (lo7 < 1e17 and lo7 > 0 and hi7 >= lo7)
        and H.round(((hi7 - lo7) / lo7) * 100.0, 1) or nil
    return dailySwingPct, range7dSpreadPct
end

function H.finalizeSecurityObject(spec, dailyBars, dataMode, liveSnap, realDailyCount, hourlyReal, hourlyCount, econKey, now)
    local isSpotOnly = (dataMode == "spot_only")
    local isRealDaily = (not isSpotOnly) and ((realDailyCount or 0) >= 2)
    local isRealHourly = (not isSpotOnly) and ((hourlyCount or 0) >= 2)
    local isReal = isRealDaily or isRealHourly or isSpotOnly
    local primaryBars = isSpotOnly and dailyBars or (isRealDaily and dailyBars or (isRealHourly and hourlyReal or dailyBars))
    local total = #primaryBars
    local lastBar = primaryBars[total]
    local prevBar = primaryBars[max(1, total - 1)]
    local last = lastBar.close
    local prev, prevCloseLabel
    if isRealHourly and #hourlyReal >= 12 then
        local hRefIdx = max(1, #hourlyReal - 23)
        prev = hourlyReal[hRefIdx].close
        prevCloseLabel = "24H Ago"
    else
        prev = prevBar.close
        prevCloseLabel = "Prior Day"
    end
    local rawChg = isSpotOnly and 0 or (last - prev)
    local chg = (abs(last) < 1.0) and H.round(rawChg, 4) or H.round(rawChg, 2)
    local pct = (not isSpotOnly and prev > 0) and ((rawChg / prev) * 100.0) or 0

    -- Real 7D Market Avg (exact 7 days of real h7d daily prices, Log-IQR wick-shielded) & honest 30D Hist Avg
    local marketAvg7d = nil
    if isRealDaily then
        local c7 = 0
        local p7 = H._mdBuf
        for i = max(1, #dailyBars - 6), #dailyBars do
            local cl = dailyBars[i].close
            if cl and cl > 0 then
                c7 = c7 + 1
                p7[c7] = cl
            end
        end
        if c7 > 0 then marketAvg7d = H.roundPrice(H.robustMean7d(p7, c7, true)) end
    end
    if not marketAvg7d and liveSnap and liveSnap.marketValueGold and liveSnap.marketValueGold > 0 then
        marketAvg7d = H.roundPrice(liveSnap.marketValueGold)
    end
    local histAvg30d = (liveSnap and liveSnap.historicalGold and liveSnap.historicalGold > 0)
        and H.roundPrice(liveSnap.historicalGold) or nil

    -- Real technical indicators (no PRNG contamination when real history exists!)
    local closesFull = {}
    for i = 1, total do closesFull[i] = primaryBars[i].close end
    local sma20Arr = (total >= 20) and H.calcSMA(closesFull, 20) or H.calcExpandingSMA(closesFull, 20)
    local sma50Arr = (total >= 50) and H.calcSMA(closesFull, 50) or H.calcExpandingSMA(closesFull, 50)
    local sma20 = (total >= 20 and sma20Arr[total]) or marketAvg7d or sma20Arr[total] or last
    local sma50 = (total >= 50 and sma50Arr[total]) or histAvg30d or sma50Arr[total] or sma20
    marketAvg7d = marketAvg7d or H.roundPrice(sma20)
    if not histAvg30d and (not isReal or total >= 50) and sma50Arr[total] then
        histAvg30d = H.roundPrice(sma50Arr[total])
    end

    -- Consistent timeframe separation: rsi14 strictly on daily bars; rsi14Hourly strictly on hourly bars
    local rsiArr = (#closesFull > 14) and H.calcWilderRSI(closesFull, 14) or H.calcAdaptiveRSI(closesFull, 14)
    local rsi14 = rsiArr[#closesFull] or 50.0
    local rsi14Hourly = nil
    if isRealHourly and #hourlyReal >= 2 then
        local hrCloses = {}
        for i = 1, #hourlyReal do hrCloses[i] = hourlyReal[i].close end
        local hrRsiArr = (#hrCloses > 14) and H.calcWilderRSI(hrCloses, 14) or H.calcAdaptiveRSI(hrCloses, 14)
        rsi14Hourly = hrRsiArr[#hrCloses] or 50.0
    end
    local rsiDailyWarmed = (not isSpotOnly) and (#closesFull >= 15)
    local rsiHourlyWarmed = isRealHourly and (#hourlyReal >= 15)

    local vsSma20 = sma20 > 0 and (((last - sma20) / sma20) * 100.0) or 0
    local vsSma50 = (histAvg30d and histAvg30d > 0) and (((last - histAvg30d) / histAvg30d) * 100.0) or 0

    local estDailySold = (liveSnap and liveSnap.estDailyVol and liveSnap.estDailyVol > 0)
        and H.round(liveSnap.estDailyVol, 1) or lastBar.volume
    local listedQty = (liveSnap and liveSnap.listed ~= nil) and liveSnap.listed or 0
    local rawSpotG = (liveSnap and liveSnap.priceGold and liveSnap.priceGold > 0) and liveSnap.priceGold or last
    local minAskPx, minAskQty, askWallPx, supplyValueG, rawMinAskPx
    if liveSnap and liveSnap.isLiveScanOverride == true then
        rawMinAskPx = rawSpotG
        minAskPx = H.bucketAskPrice(rawSpotG)
        minAskQty = listedQty
        askWallPx = minAskPx
        supplyValueG = H.round((listedQty or 0) * rawSpotG, 2)
    else
        minAskPx, minAskQty, askWallPx, supplyValueG, rawMinAskPx = H.readDepthSummary(spec.itemID, econKey, rawSpotG, listedQty)
    end
    if listedQty == 0 and minAskQty > 0 then listedQty = minAskQty end
    -- Compute vsMarketPct strictly from raw copper rawMinAskPx (parity with isFlipProfitable)
    local vsMarketPct = marketAvg7d > 0 and (((rawMinAskPx - marketAvg7d) / marketAvg7d) * 100.0) or 0
    local ahNet = H.resolveAhNet(econKey)
    local vendorSellG = H.resolveVendorSellG(spec.itemID)
    local vendorCapG = C.FOREVER_VENDOR_CAP_G[spec.itemID]
    local flipBreakevenG = H.roundPrice(rawMinAskPx / ahNet)
    local rawSellThrough = (listedQty > 0 and estDailySold > 0) and (estDailySold / max(1, listedQty)) or 0
    local isThinStock = (estDailySold > 0) and (listedQty < max(5, 0.1 * estDailySold))
    local sellThroughCapped = (rawSellThrough > 10.0) or (isThinStock and rawSellThrough > 0)
    local sellThrough = (rawSellThrough > 0) and H.round(min(10.01, rawSellThrough), 2) or 0
    local dailySwingPct, range7dSpreadPct = H.computeDailySwingAndSpread(
        isRealDaily and dailyBars or ((not isSpotOnly) and dailyBars or nil),
        isSpotOnly
    )
    local hasRealVarVol = H.barsHaveRealVarVol(isRealHourly and hourlyReal or primaryBars)

    -- Real relative volume vs turnover_ratio disclosure
    local relVol, relVolMode = 1.0, "bar_volume"
    if not isReal and total > 20 then
        local sumVol20 = 0
        for i = total - 20, total - 1 do sumVol20 = sumVol20 + primaryBars[i].volume end
        relVol = lastBar.volume / max(1, sumVol20 / 20.0)
    elseif isRealDaily and total >= 3 then
        local sV, cV = 0, 0
        for i = max(1, total - 20), total - 1 do sV = sV + dailyBars[i].volume; cV = cV + 1 end
        local avgV = cV > 0 and (sV / cV) or lastBar.volume
        if avgV > 0 and abs(lastBar.volume - avgV) > 1e-4 then
            relVol = lastBar.volume / avgV
        elseif listedQty > 0 and estDailySold > 0 then
            relVol = H.clamp(estDailySold / max(1, listedQty), 0.1, 10.0)
            relVolMode = "turnover_ratio"
        end
    elseif listedQty > 0 and estDailySold > 0 then
        relVol = H.clamp(estDailySold / max(1, listedQty), 0.1, 10.0)
        relVolMode = "turnover_ratio"
    end

    -- Build sparkline + daily/visible series arrays cleanly (real-first)
    local spark30 = {}
    local sparkUseHourly = isReal and (not isRealDaily or total < 10) and isRealHourly
    local sparkSrc = sparkUseHourly and hourlyReal or primaryBars
    local spStart = max(1, #sparkSrc - 29)
    for k = spStart, #sparkSrc do spark30[#spark30 + 1] = sparkSrc[k].close end
    local sparkSource = isSpotOnly and "SPOT" or (sparkUseHourly and "24H" or format("%dD", #spark30))

    local prices65, vols65, turnovers65, allLogRets = {}, {}, {}, {}
    local hi30, lo30 = -1e18, 1e18
    local visStart = (not isReal and total > C.VISIBLE_BARS) and (C.WARMUP_BARS + 1) or max(1, total - C.VISIBLE_BARS + 1)
    for k = visStart, total do
        local b = primaryBars[k]
        local idx = #prices65 + 1
        prices65[idx] = b.close
        vols65[idx] = b.volume
        turnovers65[idx] = b.volume * b.close
        if idx > 1 then
            allLogRets[idx - 1] = log(max(1e-6, prices65[idx]) / max(1e-6, prices65[idx - 1]))
        end
        if b.high > hi30 then hi30 = b.high end
        if b.low < lo30 then lo30 = b.low end
    end

    -- Real day/hourly keyed maps for exact aligned RRG & Correlation
    local realByDay, realByHour = {}, {}
    if isRealDaily then
        for i = 1, #dailyBars do
            local db = dailyBars[i]
            local dk = db.d or floor((db.ts or 0) / 86400)
            realByDay[dk] = db.close
        end
    end
    if isRealHourly then
        for i = 1, #hourlyReal do
            local hb = hourlyReal[i]
            local hk = hb.hr or floor((hb.ts or 0) / 3600)
            realByHour[hk] = hb.close
        end
    end

    -- Honest Price Setup tag (gate RSI trigger strictly on warmed RSI n >= 15!)
    local setupRsi = nil
    if rsiDailyWarmed then
        setupRsi = H.round(rsi14, 1)
    elseif rsiHourlyWarmed and rsi14Hourly then
        setupRsi = H.round(rsi14Hourly, 1)
    end
    local rvolDisp = H.round(relVol, 2)
    local cheapDipThresh = -((1.0 - ahNet) * 100.0)
    local setupTag = "NORMAL"
    if vsMarketPct <= cheapDipThresh then
        setupTag = "CHEAP DIP"
    elseif vsMarketPct >= 9.0 or (setupRsi ~= nil and setupRsi >= 70.0) then
        setupTag = "PRICY / HOT"
    elseif vsMarketPct >= 1.5 and (setupRsi ~= nil and setupRsi >= 50.0) and rvolDisp >= 1.25 then
        setupTag = "SURGING"
    end

    local turnoverG = floor(max(1, estDailySold) * last + 0.5)
    local prevTurnG = floor(max(1, estDailySold) * prev + 0.5)

    return {
        sym = spec.sym,
        displayLabel = spec.displayLabel,
        subCategory = spec.subCategory,
        equipSub = spec.equipSub,
        itemID = spec.itemID,
        name = H.resolveItemName(spec.itemID, spec.name),
        icon = H.resolveItemIcon(spec.itemID),
        sector = spec.sector,
        sectorFull = (C.SECTOR_META[spec.sector] and C.SECTOR_META[spec.sector].fullName) or spec.sector,
        sectorShort = (C.SECTOR_META[spec.sector] and C.SECTOR_META[spec.sector].short) or "OTH",
        sectorColor = (C.SECTOR_META[spec.sector] and C.SECTOR_META[spec.sector].color) or { 0.5, 0.6, 0.7, 1.0 },
        exchange = spec.exchange or "AZX | Commodity",
        craftLabel = spec.craftLabel or "Craft Net ROI",
        craftDisplayLabel = spec.craftLabel or "Craft Net ROI",
        tick = spec.tick or 0.05,
        seed = spec.seed or 4001,
        vol = spec.vol or 0.020,
        drift = spec.drift or 0.0005,
        regime = spec.regime or "range",
        primary = spec.primary == true,
        baseVol = spec.baseVol or lastBar.volume,
        -- Real AH Ask & Supply fields (ZERO fake bids!)
        minAskPx = minAskPx,
        rawMinAskPx = rawMinAskPx,
        minAskQty = minAskQty,
        listedQty = listedQty,
        marketAvg7d = marketAvg7d,
        histAvg30d = histAvg30d,
        vsMarketPct = H.round(vsMarketPct, 2),
        askWallPx = askWallPx,
        supplyValueG = supplyValueG,
        estDailySold = estDailySold,
        sellThrough = sellThrough,
        sellThroughRaw = H.round(rawSellThrough, 2),
        sellThroughCapped = sellThroughCapped,
        isThinStock = isThinStock,
        ahNet = ahNet,
        flipBreakevenG = flipBreakevenG,
        dailySwingPct = dailySwingPct,
        range7dSpreadPct = range7dSpreadPct,
        beta65 = nil,
        vendorSellG = vendorSellG,
        vendorCapG = vendorCapG,
        hasRealVarVol = hasRealVarVol,
        hasHistory = not isSpotOnly,
        -- Series storage
        dailyFull = dailyBars,
        dailyReal = isRealDaily and dailyBars or {},
        hourlyReal = isRealHourly and hourlyReal or {},
        realByDay = realByDay,
        realByHour = realByHour,
        prices65 = prices65,
        vols65 = vols65,
        turnovers65 = turnovers65,
        allLogRets = allLogRets,
        spark30 = spark30,
        sparkSource = sparkSource,
        lastPrice = last,
        prevClose = prev,
        prevCloseLabel = prevCloseLabel,
        dayChg = chg,
        dayPct = H.round(pct, 2),
        lastVol = floor(estDailySold + 0.5),
        relVol = relVol,
        relVolMode = relVolMode,
        turnoverG = turnoverG,
        supplyCapG = supplyValueG,
        prevCapG = prevTurnG,
        sma20 = sma20,
        sma50 = sma50,
        vsSma20 = vsSma20,
        vsSma50 = vsSma50,
        rsi14 = rsi14,
        rsi14Hourly = rsi14Hourly,
        rsiDailyWarmed = rsiDailyWarmed,
        rsiHourlyWarmed = rsiHourlyWarmed,
        aboveSma20 = rawMinAskPx > marketAvg7d,
        aboveSma50 = (histAvg30d ~= nil) and (rawMinAskPx > histAvg30d) or false,
        at30DHigh = (not isSpotOnly) and (last >= hi30 * 0.999 and pct > 0.5),
        at30DLow = (not isSpotOnly) and (last <= lo30 * 1.001 and pct < -0.5),
        setupTag = setupTag,
        priceSetup = setupTag,
        signal = "NEUTRAL",
        dataMode = dataMode,
        hasLivePrice = (liveSnap ~= nil) or isReal,
        isLiveScanOverride = (liveSnap ~= nil and liveSnap.isLiveScanOverride == true),
        liveDays = realDailyCount or 0,
        liveHours = hourlyCount or 0,
        priceSource = (liveSnap and liveSnap.source) or (isReal and "Snapshot" or "Anchored"),
        now = now,
    }
end

function H.readRealmMacro(econKey)
    if ns.RealmMarketModel and type(ns.RealmMarketModel.GetData) == "function" then
        local ok, m = pcall(ns.RealmMarketModel.GetData, econKey)
        if ok and type(m) == "table" and type(m.d) == "table" and type(m.ts) == "table" and #m.ts >= 2 then
            return m
        end
    end
    return nil
end

function H.extractMacroSegment(macro, segKey)
    if not macro or type(macro.d) ~= "table" then return nil end
    local seg = macro.d[segKey]
    if type(seg) ~= "table" or type(seg.idx10) ~= "table" then return nil end
    local tsArr = macro.ts
    local idxArr = seg.idx10
    local n = min(#tsArr, #idxArr)
    if n < 2 then return nil end
    local byDay, dayKeys, dayCounts, byHour, hourKeys = {}, {}, {}, {}, {}
    for i = 1, n do
        local ts = H.safeNum(tsArr[i], nil)
        local v = H.safeNum(idxArr[i], nil)
        if ts and ts > 0 and v and v > 0 then
            local d = floor(ts / 86400)
            local hr = floor(ts / 3600)
            if byDay[d] == nil then dayKeys[#dayKeys + 1] = d end
            byDay[d] = v
            dayCounts[d] = (dayCounts[d] or 0) + 1
            if byHour[hr] == nil then hourKeys[#hourKeys + 1] = hr end
            byHour[hr] = v
        end
    end
    tsort(dayKeys)
    tsort(hourKeys)
    local dailyVals = {}
    for i = 1, #dayKeys do dailyVals[i] = H.round(byDay[dayKeys[i]], 2) end
    local hourlyVals = {}
    for i = 1, #hourKeys do hourlyVals[i] = H.round(byHour[hourKeys[i]], 2) end
    local mood1000 = (type(seg.cur) == "table" and H.safeNum(seg.cur.mood1000, nil)) or nil
    if mood1000 == nil and type(seg.mood1000) == "table" and #seg.mood1000 > 0 then
        mood1000 = H.safeNum(seg.mood1000[#seg.mood1000], nil)
    end
    -- Note: seg.idx10 is intentionally base-1000 (matching buildFlagshipBasketSeries and test_goblin_finance.lua:832).
    -- Real 24h sold / newQ demand ratio and trailing 14D rolling demand score (never pegged at 100!)
    local sold24, new24 = 0, 0
    local soldArr, newArr = seg.sold, seg.newQ
    local soldByDay, newByDay = {}, {}
    local lastTs = H.safeNum(tsArr[n], nil)
    local cutoff24 = (lastTs and lastTs > 0) and (lastTs - 86400) or nil
    if type(soldArr) == "table" then
        local start24 = max(1, n - 23)
        for i = 1, n do
            local ts = H.safeNum(tsArr[i], nil)
            local sv = H.safeNum(soldArr[i], 0) or 0
            local nv = (type(newArr) == "table" and (H.safeNum(newArr[i], 0) or 0)) or 0
            local in24
            if cutoff24 ~= nil and ts ~= nil then
                in24 = (ts >= cutoff24)
            else
                in24 = (i >= start24)
            end
            if in24 then sold24 = sold24 + sv; new24 = new24 + nv end
            if ts and ts > 0 then
                local d = floor(ts / 86400)
                soldByDay[d] = (soldByDay[d] or 0) + sv
                newByDay[d] = (newByDay[d] or 0) + nv
            end
        end
    end
    local demandRatio = (new24 > 0) and (sold24 / new24) or nil
    local pureDemandFlow = ((sold24 + new24) > 0) and (sold24 / (sold24 + new24)) or nil
    local demandScore14d = nil
    if demandRatio ~= nil then
        local drList = {}
        local dStart = max(1, #dayKeys - 13)
        for i = dStart, #dayKeys do
            local dk = dayKeys[i]
            local sd = soldByDay[dk] or 0
            local nd = newByDay[dk] or 0
            if nd > 0 and (dayCounts[dk] or 0) >= 6 then
                drList[#drList + 1] = sd / nd
            end
        end
        if #drList >= 4 then
            local mean = 0
            for i = 1, #drList do mean = mean + drList[i] end
            mean = mean / #drList
            local vSum = 0
            for i = 1, #drList do
                local dd = drList[i] - mean
                vSum = vSum + dd * dd
            end
            local sd = sqrt(max(0, vSum / (#drList - 1)))
            if sd > 1e-4 then
                local z = (demandRatio - mean) / sd
                demandScore14d = H.clamp(50.0 + z * 25.0, 5.0, 95.0)
            else
                demandScore14d = H.clamp((demandRatio / max(0.05, mean)) * 50.0, 5.0, 95.0)
            end
        else
            demandScore14d = H.clamp(demandRatio * 100.0, 5.0, 95.0)
        end
    end
    return {
        dayKeys = dayKeys, dayCounts = dayCounts, dailyVals = dailyVals, byDay = byDay,
        hourKeys = hourKeys, hourlyVals = hourlyVals, byHour = byHour,
        mood1000 = mood1000, demandRatio = demandRatio, pureDemandFlow = pureDemandFlow,
        demandScore14d = demandScore14d,
        soldByDay = soldByDay, newByDay = newByDay, sold24 = sold24, new24 = new24,
    }
end

function H.buildFlagshipBasketSeries(list, sectorName, useHourly)
    -- Build real turnover-weighted chain-linked index (base 1000) from matching flagships
    local gridSet, grid = {}, {}
    local members = {}
    for i = 1, #list do
        local s = list[i]
        if not sectorName or s.sector == sectorName then
            members[#members + 1] = s
            local mp = useHourly and s.realByHour or s.realByDay
            if type(mp) == "table" then
                for k in pairs(mp) do
                    if not gridSet[k] then gridSet[k] = true; grid[#grid + 1] = k end
                end
            end
        end
    end
    tsort(grid)
    if #grid >= 2 and #members > 0 then
        local retCap = useHourly and 0.20 or 0.35
        local series = { 1000.0 }
        local byKey = { [grid[1]] = 1000.0 }
        for g = 2, #grid do
            local k0, k1 = grid[g - 1], grid[g]
            local wRet, wSum = 0, 0
            for i = 1, #members do
                local m = members[i]
                local mp = useHourly and m.realByHour or m.realByDay
                local p0, p1 = mp[k0], mp[k1]
                if p0 and p0 > 0 and p1 and p1 > 0 then
                    local w = max(1, m.turnoverG or 1)
                    local r = H.clamp((p1 - p0) / p0, -retCap, retCap)
                    wRet = wRet + w * r
                    wSum = wSum + w
                end
            end
            local nxt = series[g - 1] * (1.0 + (wSum > 0 and (wRet / wSum) or 0))
            series[g] = H.round(nxt, 2)
            byKey[k1] = series[g]
        end
        return series, grid, byKey
    end

    -- Offline anchored fallback
    local vis = (#members > 0 and #members[1].prices65) or 0
    if vis < 2 then return { 1000.0, 1000.0 }, {}, {} end
    local series = { 1000.0 }
    for d = 2, vis do
        local wRet, wSum = 0, 0
        for i = 1, #members do
            local m = members[i]
            local p0, p1 = m.prices65[d - 1], m.prices65[d]
            if p0 and p0 > 0 and p1 and p1 > 0 then
                local w = max(1, (m.turnovers65[d - 1] or m.turnoverG or 1))
                local r = H.clamp((p1 - p0) / p0, -0.35, 0.35)
                wRet = wRet + w * r
                wSum = wSum + w
            end
        end
        series[d] = H.round(series[d - 1] * (1.0 + (wSum > 0 and (wRet / wSum) or 0)), 2)
    end
    return series, {}, {}
end

function H.vixRegimeInfo(vix)
    local v = H.safeNum(vix, 0) or 0
    if v < 16.0 then return "CALM", "34D399" end
    if v < 28.0 then return "NORMAL", "38BDF8" end
    if v < 40.0 then return "ELEVATED", "FBBF24" end
    return "SPIKE", "FB7185"
end

function H.buildRealVixSeries(series, periodsPerYear)
    local n = #series
    local ppy = periodsPerYear or 365.0
    local cap = (ppy >= 4000) and 0.20 or 0.35
    local ann = sqrt(ppy) * 100.0
    local out = {}
    if n < 3 then return { 0, 0 } end
    -- Fixed rolling window (no expanding m=5..13 ramp distortion!)
    local win = (n >= 20) and 14 or 7
    if n < win + 1 then win = max(2, n - 1) end
    local startIdx = max(win + 1, n - 29)
    for e = startIdx, n do
        local lr = {}
        for i = e - win + 1, e do
            local p0, p1 = series[i - 1], series[i]
            if p0 and p0 > 0 and p1 and p1 > 0 then
                lr[#lr + 1] = H.clamp(log(p1 / p0), -cap, cap)
            end
        end
        local m = #lr
        if m >= 2 then
            local mean = 0
            for j = 1, m do mean = mean + lr[j] end
            mean = mean / m
            local vSum = 0
            for j = 1, m do local dd = lr[j] - mean; vSum = vSum + dd * dd end
            local v = sqrt(max(0, vSum / (m - 1))) * ann
            out[#out + 1] = H.round((v == v and v < 1e6) and v or 0, 2)
        else
            out[#out + 1] = out[#out] or 0
        end
    end
    if #out == 0 then return { 0, 0 } end
    if #out == 1 then out[2] = out[1] end
    return out
end

function H.computeSecurityTechForTF(sec, tfKey, now, utcOffset)
    local fullBars, warmup, vis = H.buildDeepDiveBars(sec, tfKey, now, utcOffset, true)
    local bars, ind = H.computeRatingOnlyIndicators(fullBars, warmup, vis)
    local r = H.computeTechnicalRating(bars, ind, #fullBars)
    return {
        tfKey = tfKey,
        score = r.score,
        verdict = (r.verdict and r.verdict.text) or "NO DATA",
        verdictObj = r.verdict,
        isWarmingUp = r.isWarmingUp == true,
        maActive = r.maActive or 0,
        oscActive = r.oscActive or 0,
        totalBuy = r.totalBuy,
        totalNeut = r.totalNeut,
        totalSell = r.totalSell,
        totalSignals = r.totalSignals,
        maxSignals = r.maxSignals,
        ma = r.ma,
        osc = r.osc,
    }
end

function H.matchCalendarCatalyst(sec, calendar)
    local matches = {}
    if type(calendar) == "table" and sec then
        for i = 1, #calendar do
            local ev = calendar[i]
            if type(ev) == "table" then
                local id = ev.id or ""
                local diff = ev.diffSec or 1e18
                local isLive = ev.isLive == true
                local tier = 0
                -- Tier 3 (highest): HIGH LIVE or imminent (launch<=7d, reset<=72h, prime LIVE/<=24h)
                if id == "tier1_launch" and (isLive or diff <= 7 * 86400) then
                    tier = 3
                elseif id == "weekly_reset" and (isLive or diff <= 72 * 3600) then
                    tier = 3
                elseif id == "prime_raid_night" and (isLive or diff <= 24 * 3600) then
                    tier = 3
                -- Tier 2: MED LIVE (darkmoon_faire, winter_veil)
                elseif isLive then
                    tier = 2
                -- Tier 1: MED Upcoming (darkmoon_faire<=48h, winter_veil<=5d, stv/wknd<=48h)
                elseif id == "darkmoon_faire" and diff <= 48 * 3600 then
                    tier = 1
                elseif id == "winter_veil" and diff <= 5 * 86400 then
                    tier = 1
                elseif (id == "stv_fishing" or id == "weekend_raid_writ") and diff <= 48 * 3600 then
                    tier = 1
                end
                if tier > 0 then
                    local mk = nil
                    if type(ev.tickers) == "table" then
                        for j = 1, #ev.tickers do
                            if ev.tickers[j] == sec.sym then mk = "DIRECT"; break end
                        end
                    end
                    if not mk and type(ev.sectorList) == "table" then
                        for j = 1, #ev.sectorList do
                            if ev.sectorList[j] == sec.sector then mk = "SECTOR"; break end
                        end
                    end
                    if mk then
                        matches[#matches + 1] = {
                            ev = ev,
                            mk = mk,
                            mkRank = (mk == "DIRECT") and 2 or 1,
                            tier = tier,
                            isLive = isLive,
                            diff = diff,
                        }
                    end
                end
            end
        end
    end
    if #matches == 0 then
        return {
            catalystBias = "NONE", catalystBiasLabel = "None",
            catalystTag = "Event: None", catalystBadge = nil,
            eventId = nil, eventTitle = nil, countdown = nil, shortCountdown = nil,
            matchKind = "NONE", alsoActive = nil, isLive = false,
        }
    end
    tsort(matches, function(a, b)
        if a.tier ~= b.tier then return a.tier > b.tier end
        if a.mkRank ~= b.mkRank then return a.mkRank > b.mkRank end
        if a.isLive ~= b.isLive then return a.isLive end
        if a.diff ~= b.diff then return a.diff < b.diff end
        return tostring(a.ev.id or "") < tostring(b.ev.id or "")
    end)

    local best = matches[1]
    local bestEv = best.ev
    local id = bestEv.id or ""
    local bias, biasLabel, prefix = "WEEKEND_DEMAND", "Weekend Demand", "WKND"
    if id == "tier1_launch" then
        bias, biasLabel, prefix = "RAID_DEMAND", "Raid Demand", "LAUNCH"
    elseif id == "prime_raid_night" then
        bias, biasLabel, prefix = "RAID_DEMAND", "Raid Demand", "PRIME"
    elseif id == "weekly_reset" then
        bias, biasLabel, prefix = "RAID_DEMAND", "Raid Demand", "RESET"
    elseif id == "darkmoon_faire" then
        bias, biasLabel, prefix = "DMF_DEMAND", "DMF Turn-In Demand", "DMF"
    elseif id == "winter_veil" then
        bias, biasLabel, prefix = "SEASONAL_DEMAND", "Holiday Demand", "W.VEIL"
    elseif id == "stv_fishing" then
        bias, biasLabel, prefix = "WEEKEND_DEMAND", "Weekend Demand", "STV"
    end

    local shortCd = bestEv.isLive and "LIVE" or H.formatShortCountdown(bestEv.diffSec or 0)
    local badge = format("%s %s", prefix, shortCd)
    local tag
    if bestEv.isLive then
        tag = format("%s LIVE", prefix)
    elseif bias == "RAID_DEMAND" and (bestEv.diffSec or 1e18) <= 43200 then
        tag = format("%s %s: WATCH WALLS", prefix, shortCd)
    else
        tag = format("%s %s: HOLD STOCK", prefix, shortCd)
    end

    local alsoActive = nil
    if #matches > 1 then
        local secParts = {}
        for i = 2, min(3, #matches) do
            local mev = matches[i].ev
            local mCd = mev.isLive and "LIVE" or H.formatShortCountdown(mev.diffSec or 0)
            secParts[#secParts + 1] = format("%s (%s)", tostring(mev.title or mev.id or "Event"), mCd)
        end
        alsoActive = table.concat(secParts, ", ")
    end

    return {
        catalystBias = bias,
        catalystBiasLabel = biasLabel,
        catalystTag = tag,
        catalystBadge = badge,
        eventId = id,
        eventTitle = bestEv.title,
        countdown = bestEv.isLive and "LIVE" or (bestEv.countdown or shortCd),
        shortCountdown = shortCd,
        matchKind = best.mk,
        alsoActive = alsoActive,
        isLive = bestEv.isLive == true,
    }
end

function H.buildEconomicGuard(sec, ob, econKey)
    H.resolveCraftDefenseProfile(sec, econKey)
    local minAsk = max(0.0001, (sec and (sec.rawMinAskPx or sec.minAskPx or sec.lastPrice)) or 0.01)
    local mkt7d = (sec and sec.marketAvg7d and sec.marketAvg7d > 0) and sec.marketAvg7d or minAsk
    local vendorCapG = sec and (sec.vendorCapG or C.FOREVER_VENDOR_CAP_G[sec.itemID]) or nil
    local craftCostG = (sec and sec.craftIsLive and (not sec.craftIsCooldown) and sec.craftCostG and sec.craftCostG > 0) and sec.craftCostG or 0
    local normCraftG = (sec and (not sec.craftIsCooldown) and sec.normCraftCostG and sec.normCraftCostG > 0) and sec.normCraftCostG or craftCostG
    local elasticCeilG = (sec and (not sec.craftIsCooldown) and sec.craftElasticCeilG and sec.craftElasticCeilG > 0) and sec.craftElasticCeilG or nil
    local isLvlDump = (sec ~= nil and sec.craftIsLevelingRisk == true and not sec.craftIsCooldown)
    local vendorSellG = (sec and sec.vendorSellG) or 0
    local ahNet = (ob and H.safeNum(ob.ahNet, nil))
        or (sec and H.safeNum(sec.ahNet, nil))
        or H.resolveAhNet(econKey)
    local ahCut = 1.0 - ahNet
    local ahCutPct = floor(ahCut * 100.0 + 0.5)
    local feeTrapLo = -(ahCut * 100.0)
    local breakEvenSellG = H.roundPrice(minAsk / ahNet)

    local primary, flags = nil, {}
    local capNetCeilG, capHeadroomNetPct, belowCraftPct, aboveCraftPct = nil, nil, nil, nil
    local rawBelowCraftPct = nil
    local belowMatVerified, belowMatReason = false, nil
    local atVendorFloor = false

    if vendorCapG and vendorCapG > 0 then
        capNetCeilG = H.round(vendorCapG * ahNet, 2)
        capHeadroomNetPct = H.round(((capNetCeilG - minAsk) / minAsk) * 100.0, 1)
        if minAsk >= capNetCeilG then
            local lbl = format("ABOVE %dg CAP", floor(vendorCapG + 0.5))
            flags[#flags + 1] = lbl
            primary = primary or lbl
        elseif minAsk >= vendorCapG * 0.85 then
            local lbl = format("NEAR %dg CAP", floor(vendorCapG + 0.5))
            flags[#flags + 1] = lbl
            primary = primary or lbl
        end
    end

    if sec and (not sec.craftIsCooldown) and normCraftG > 0 then
        if minAsk < normCraftG then
            rawBelowCraftPct = H.round(((minAsk - normCraftG) / normCraftG) * 100.0, 1)
        end
        local cd = ns.CraftDefense
        local bmThresh = (ahCut >= 0.14) and 0.70 or 0.80
        if sec._preBelowMatSpotC ~= nil and sec._preBelowMatSpotC == floor(minAsk * 10000.0 + 0.5) then
            belowMatVerified = (sec._preBelowMatVerified == true)
            belowMatReason = sec._preBelowMatReason
        elseif (not isLvlDump) and minAsk <= (normCraftG * bmThresh + 1e-6)
            and cd and type(cd.IsVerifiedBelowMatBargain) == "function" and sec.itemID then
            local bmDs7d = H.safeNum(sec.estDailySold or sec.dailySold, nil)
            if bmDs7d == nil and ns.Pricing and type(ns.Pricing.GetItemSnapshotVelocity) == "function" then
                local okV, vRec = pcall(ns.Pricing.GetItemSnapshotVelocity, sec.itemID, econKey)
                if okV and type(vRec) == "table" then
                    bmDs7d = H.safeNum(vRec.estDailySold, nil)
                end
            end
            local okBM, bmReason = cd.IsVerifiedBelowMatBargain(sec.itemID, floor(minAsk * 10000.0 + 0.5), econKey, {
                ahCutRate = ahCut,
                rec = sec.craftSingleRec,
                ds7d = bmDs7d,
            })
            belowMatVerified = (okBM == true)
            belowMatReason = bmReason
        end
        if isLvlDump and minAsk < normCraftG * 0.98 then
            flags[#flags + 1] = "LEVELING DUMP"
            primary = primary or "LEVELING DUMP"
        elseif belowMatVerified then
            belowCraftPct = H.round(((minAsk - normCraftG) / normCraftG) * 100.0, 1)
            flags[#flags + 1] = "BUY <MAT"
            primary = primary or "BUY <MAT"
        elseif elasticCeilG and minAsk > elasticCeilG * 1.05 then
            aboveCraftPct = H.round(((minAsk - normCraftG) / normCraftG) * 100.0, 1)
            flags[#flags + 1] = "CRAFT FEEDER"
            primary = primary or "CRAFT FEEDER"
        end
    end

    if vendorSellG > 0 and minAsk <= vendorSellG * 1.08 then
        atVendorFloor = true
        flags[#flags + 1] = "AT VENDOR FLOOR"
        primary = primary or "AT VENDOR FLOOR"
    end

    -- Strict unified dynamic FEE TRAP: vsMkt in (-ahCut%, -0.5%) AND belowNetProfitQty == 0 when book present
    local vsMkt = (sec and sec.vsMarketPct) or (mkt7d > 0 and (((minAsk - mkt7d) / mkt7d) * 100.0) or 0)
    local isFeeTrap = (vsMkt < -0.5 and vsMkt > feeTrapLo)
    if ob and (ob.belowNetProfitQty or 0) > 0 then
        isFeeTrap = false
    end
    local resetFeeTrap = (ob ~= nil and (ob.belowMktQty or 0) > 0 and (ob.belowNetProfitQty or 0) > 0 and (ob.resetNetProfitG or 0) <= 0)
    local resetCraftTrap = (ob ~= nil and ob.resetCraftTrap == true)
        or (isLvlDump and (ob ~= nil and (ob.belowMktQty or 0) > 0))
        or (elasticCeilG ~= nil and mkt7d > elasticCeilG * 1.02)
    if isFeeTrap then
        local feeLbl = format("%d%% FEE TRAP", ahCutPct)
        flags[#flags + 1] = feeLbl
        primary = primary or feeLbl
    end

    return {
        primary = primary,
        flags = flags,
        isFeeTrap = isFeeTrap,
        ahNet = ahNet,
        ahCut = ahCut,
        ahCutPct = ahCutPct,
        vendorCapG = vendorCapG,
        capNetCeilG = capNetCeilG,
        capHeadroomNetPct = capHeadroomNetPct,
        ahBreakevenPxG = breakEvenSellG,
        belowCraftPct = belowCraftPct,
        rawBelowCraftPct = rawBelowCraftPct,
        aboveCraftPct = aboveCraftPct,
        belowMatVerified = belowMatVerified,
        belowMatReason = belowMatReason,
        isLevelingDump = isLvlDump,
        resetCraftTrap = resetCraftTrap,
        normCraftCostG = (normCraftG > 0) and H.round(normCraftG, 2) or nil,
        craftElasticCeilG = elasticCeilG and H.roundPrice(elasticCeilG) or nil,
        craftMoatTier = sec and sec.craftMoatTier or nil,
        craftMoatLabel = sec and sec.craftMoatLabel or nil,
        craftHasHighWick = (sec ~= nil and sec.craftHasHighWick == true),
        craftHasThinMajor = (sec ~= nil and sec.craftHasThinMajor == true),
        craftHasCrashReagent = (sec ~= nil and sec.craftHasCrashReagent == true),
        atVendorFloor = atVendorFloor,
        resetFeeTrap = resetFeeTrap,
    }
end

function H.buildVerdictContext(sec, calendar, activeTech, altTech, ob)
    local aScore = (activeTech and activeTech.score) or 0
    local aSigs = (activeTech and activeTech.totalSignals) or 0
    local aTf = (activeTech and activeTech.tfKey) or "1H"
    local altScore = (altTech and altTech.score) or 0
    local altSigs = (altTech and altTech.totalSignals) or 0
    local altTf = (altTech and altTech.tfKey) or ((aTf == "1H") and "1D" or "1H")
    local altRaw = altTech and altTech.verdict
    local altVerdict = (type(altRaw) == "table") and (altRaw.text or "NO DATA") or (altRaw or "NO DATA")
    local tfDiverges = (aSigs >= 3 and altSigs >= 3)
        and ((aScore >= 0.15 and altScore <= -0.15) or (aScore <= -0.15 and altScore >= 0.15))

    local cat = H.matchCalendarCatalyst(sec, calendar)
    local eg = H.buildEconomicGuard(sec, ob, sec and sec._craftDefenseEcon or nil)
    local cutPct = eg.ahCutPct or floor((1.0 - (eg.ahNet or (sec and sec.ahNet) or C.AH_NET)) * 100.0 + 0.5)
    local conflictsWithTech = (cat.catalystBias ~= "NONE") and (aSigs >= 3) and (aScore <= -0.15)

    -- Hard bounds ranked FIRST; nil when empty (NEVER "")!
    local caveat = nil
    if eg.vendorCapG and eg.capHeadroomNetPct and eg.capHeadroomNetPct <= 0 then
        caveat = format("Spot exceeds Mister Graphed's %.0fg NPC cap (%.2fg net after %d%% AH cut).", eg.vendorCapG, eg.capNetCeilG or 0, cutPct)
    elseif eg.vendorCapG and type(eg.primary) == "string" and eg.primary:find("NEAR", 1, true) then
        caveat = format("Near Mister Graphed's %.0fg NPC cap (%.1f%% net headroom after %d%% AH cut).", eg.vendorCapG, eg.capHeadroomNetPct or 0, cutPct)
    elseif eg.atVendorFloor then
        caveat = format("Spot sits near NPC vendor floor (%.2fg) -- minimal downside risk.", sec.vendorSellG or 0)
    elseif conflictsWithTech then
        local stockNoun = (cat.catalystBias == "RAID_DEMAND") and "raid stock"
            or ((cat.catalystBias == "DMF_DEMAND") and "Faire stock"
            or ((cat.catalystBias == "SEASONAL_DEMAND") and "holiday stock" or "stock"))
        caveat = format(
            "Short-term %s chart is weak, but %s (%s) supports %s demand -- avoid panic-dumping %s.",
            aTf, tostring(cat.eventTitle or "event"), tostring(cat.countdown or "soon"),
            (cat.matchKind == "DIRECT") and tostring(sec.sym) or tostring(sec.sector), stockNoun
        )
    elseif eg.isLevelingDump and eg.normCraftCostG and eg.normCraftCostG > 0 then
        caveat = format("Skill-up byproduct chronically dumped below mat cost (%.2fg) -- NOT craft-floor support.", eg.normCraftCostG)
    elseif eg.belowMatVerified and eg.belowCraftPct then
        caveat = format("Verified BUY <MAT: %.1f%% below normalized craft cost (%.2fg) -- passed all 6 arbitrage gates.", abs(eg.belowCraftPct), eg.normCraftCostG or sec.craftCostG or 0)
    elseif eg.aboveCraftPct and eg.normCraftCostG then
        caveat = format("Spot sits +%.1f%% above %s craft cost (%.2fg) -- buying finished stock feeds rival crafters; craft instead.",
            eg.aboveCraftPct, tostring(eg.craftMoatLabel or "open"), eg.normCraftCostG)
    elseif eg.isFeeTrap or (type(eg.primary) == "string" and eg.primary:find("FEE TRAP", 1, true) ~= nil) then
        caveat = format("Discount vs 7D Avg is smaller than the %d%% AH cut (needs >= %.2fg to break even).", cutPct, eg.ahBreakevenPxG or 0)
    elseif tfDiverges then
        caveat = format("%s trend disagrees with %s (%s) -- confirm direction before sizing up.", aTf, altTf, altVerdict)
    end

    local sumParts = { format("%d%% AH cut breakeven: %.2fg.", cutPct, eg.ahBreakevenPxG or 0) }
    if eg.vendorCapG then
        sumParts[#sumParts + 1] = format("NPC cap %.0fg (%.2fg net, %+.1f%% headroom).", eg.vendorCapG, eg.capNetCeilG or 0, eg.capHeadroomNetPct or 0)
    elseif sec and sec.craftIsLive and (not sec.craftIsCooldown) and (sec.craftCostG or 0) > 0 then
        sumParts[#sumParts + 1] = format("Live craft floor: %.2fg.", sec.craftCostG)
    elseif sec and sec.craftIsLive and sec.craftIsCooldown and (sec.craftCostG or 0) > 0 and (sec.craftNetProfitG or 0) > 0 then
        sumParts[#sumParts + 1] = format("CD craft (%dh CD): %.2fg mats (not a price floor).", floor((sec.craftCdHours or 24) + 0.5), sec.craftCostG)
    end
    if cat.catalystBias ~= "NONE" and cat.eventTitle then
        sumParts[#sumParts + 1] = format("Catalyst: %s (%s).", cat.eventTitle, tostring(cat.countdown or ""))
    end

    return {
        catalystBias = cat.catalystBias,
        catalystBiasLabel = cat.catalystBiasLabel,
        catalystTag = cat.catalystTag,
        catalystBadge = cat.catalystBadge,
        eventId = cat.eventId,
        eventTitle = cat.eventTitle,
        countdown = cat.countdown,
        shortCountdown = cat.shortCountdown,
        matchKind = cat.matchKind,
        alsoActive = cat.alsoActive,
        conflictsWithTech = conflictsWithTech,
        altTfKey = altTf,
        altVerdict = altVerdict,
        altScore = altScore,
        tfDiverges = tfDiverges,
        breakEvenSellG = eg.ahBreakevenPxG,
        economicGuard = eg,
        econGuard = eg,
        caveat = caveat,
        tooltipSummary = table.concat(sumParts, " "),
    }
end

function H.computeSessionStatus(now, region, calendar, hasNowOverride)
    local utcOffset = H.realmUtcOffsetSec(now, region, hasNowOverride)
    local dt = H.dateTable(now + utcOffset)
    local dayName = C.DAYS_SHORT[dt.wday or 1] or "Sun"
    local hh, mm = dt.hour or 0, dt.min or 0
    local serverTimeStr = format("%s %02d:%02d ST", dayName, hh, mm)
    local liveEv = nil
    if type(calendar) == "table" then
        -- Prioritize prime_raid_night.isLive over multi-week DMF / Winter Veil
        for i = 1, #calendar do
            local ev = calendar[i]
            if ev and ev.isLive and ev.id == "prime_raid_night" then liveEv = ev; break end
        end
        if not liveEv then
            for i = 1, #calendar do
                local ev = calendar[i]
                if ev and ev.isLive then liveEv = ev; break end
            end
        end
    end
    local sessionTag, statusBadge
    if liveEv then
        local lid = liveEv.id or ""
        local lTitle = tostring(liveEv.title or "Event")
        if lid == "prime_raid_night" then
            sessionTag = "PRIME LIVE"
            statusBadge = format("PRIME RAID LIVE | %02d:%02d ST", hh, mm)
        elseif lid == "darkmoon_faire" then
            local zone = lTitle:match("%(([^%)]+)%)") or "DMF"
            sessionTag = "LIVE: " .. lTitle
            statusBadge = format("LIVE: DMF (%s) | %02d:%02d ST", zone, hh, mm)
        elseif lid == "winter_veil" then
            sessionTag = "LIVE: Winter Veil"
            statusBadge = format("LIVE: Winter Veil | %02d:%02d ST", hh, mm)
        else
            sessionTag = "LIVE: " .. lTitle
            statusBadge = format("LIVE: %s | %02d:%02d ST", lTitle:sub(1, 13), hh, mm)
        end
    elseif now >= C.TIER1_LAUNCH_UTC and hh >= 19 and hh < 23 then
        sessionTag = "EVENING AH"
        statusBadge = format("%s %02d:%02d ST | EVENING AH", region, hh, mm)
    else
        sessionTag = "LIVE AH"
        statusBadge = format("%s %02d:%02d ST | LIVE AH", region, hh, mm)
    end
    return utcOffset, serverTimeStr, sessionTag, statusBadge
end

function H.enrichSecurityCraftAndVerdict(sec, bySym, econKey, calendar, now, utcOffset)
    local arb = H.computeLiveRecipeCraft(sec.itemID, sec.lastPrice, econKey)
    if arb then
        sec.craftArbPct = arb.roiPct
        sec.craftNetProfitG = arb.netProfitG
        sec.craftNetGold = arb.netProfitG
        sec.craftCostG = arb.isLiveRecipe and arb.costG or 0
        sec.craftFormula = arb.formula
        sec.craftDisplayLabel = arb.displayLabel or sec.craftLabel
        sec.craftIsLive = arb.isLiveRecipe == true
        sec.craftIsCooldown = arb.isCooldown == true
        sec.isCooldown = sec.craftIsCooldown
        sec.craftCdHours = arb.cdHours
        sec.craftCooldownHrs = arb.cdHours
    else
        sec.craftArbPct = nil
        sec.craftNetProfitG = nil
        sec.craftNetGold = nil
        sec.craftCostG = 0
        sec.craftFormula = "No live craft recipe"
        sec.craftDisplayLabel = sec.craftLabel
        sec.craftIsLive = false
        sec.craftIsCooldown = false
        sec.isCooldown = false
        sec.craftCdHours = nil
        sec.craftCooldownHrs = nil
    end

    sec._craftDefenseResolved = false
    H.resolveCraftDefenseProfile(sec, econKey)
    sec.tech1H = H.computeSecurityTechForTF(sec, "1H", now, utcOffset)
    sec.tech1D = H.computeSecurityTechForTF(sec, "1D", now, utcOffset)
    local defTech = (#sec.hourlyReal >= 12 and #sec.dailyReal < 14) and sec.tech1H or sec.tech1D
    local altTech = (defTech == sec.tech1H) and sec.tech1D or sec.tech1H
    sec.signal = defTech.verdict
    sec.verdictCtx = H.buildVerdictContext(sec, calendar, defTech, altTech, nil)
end

function H.beginEval()
    if type(ns.BeginEval) == "function" then
        local bank = (ns.app and type(ns.app.getUIPriceBank) == "function") and ns.app.getUIPriceBank() or nil
        ns.BeginEval(bank)
        return true
    end
    return false
end

function H.endEval(active)
    if active and type(ns.EndEval) == "function" then
        ns.EndEval()
    end
end

function H.clearUniverseCaches()
    CACHE.sig = nil
    CACHE.universe = nil
    CACHE.customSec = {}
    CACHE.view1 = {}
    CACHE.view2 = {}
    CACHE.deepDive = {}
end

function H.cacheSignature(econKey, now, region, hasNowOverride, ahNet)
    local pRev = (type(ns.GetPriceDataRevision) == "function" and H.safeNum(ns.GetPriceDataRevision(), 0))
        or (type(ns.GetEffectivePriceVersion) == "function" and H.safeNum(ns.GetEffectivePriceVersion(), 0))
        or (ns.priceCacheEpoch or 0)
    local timePart = hasNowOverride and floor(now) or floor(now / 60)
    local netPart = floor(((ahNet or C.AH_NET or 0.95) * 1000) + 0.5)
    return format("%s|%s|%s|%d|%d", tostring(econKey), tostring(region or "EU"), tostring(pRev), timePart, netPart)
end

function H.getUniverse(econOverride, nowOverride)
    local econKey = H.resolveEconKey(econOverride)
    local now = H.nowSec(nowOverride)
    local region = H.detectRegion()
    local ahNet = H.resolveAhNet(econKey)
    local sig = H.cacheSignature(econKey, now, region, nowOverride ~= nil, ahNet)
    if CACHE.sig == sig and CACHE.universe then
        return CACHE.universe
    end

    H.clearUniverseCaches()
    local evalActive = H.beginEval()
    local hasNowOverride = (nowOverride ~= nil)
    local total = C.WARMUP_BARS + C.VISIBLE_BARS
    local factors = H.buildFactors(total)
    local realmStats = H.scanRealmSnapshotSectors(econKey, now)
    local macro = H.readRealmMacro(econKey)
    local list, bySym, byID = {}, {}, {}
    local liveCount = 0

    for i = 1, #C.FLAGSHIPS do
        local sp = C.FLAGSHIPS[i]
        local dailyBars, dMode, liveSnap, realDailyCnt, hourlyReal, hourlyCnt = H.buildAnchoredDailyBars(sp, factors, econKey, now)
        local sec = H.finalizeSecurityObject(sp, dailyBars, dMode, liveSnap, realDailyCnt, hourlyReal, hourlyCnt, econKey, now)
        if realmStats.totalTracked >= 40 and sp.equipSub then
            local b = realmStats.subBuckets["Equipment:" .. sp.equipSub]
            if b and b.turnover > 10 then sec.marketTurnoverG = b.turnover end
        elseif realmStats.totalTracked >= 40 and sp.subCategory == "Cooking" then
            local b = realmStats.subBuckets["Consumables:cooking"]
            if b and b.turnover > 10 then sec.marketTurnoverG = b.turnover end
        end
        if dMode == "live" or dMode == "spot_only" then liveCount = liveCount + 1 end
        list[i] = sec
        bySym[sec.sym] = sec
        byID[sec.itemID] = sec
    end

    local calendar, calRegion, calSub = H.buildRaidCalendar(now, hasNowOverride)
    local utcOffset, serverTimeStr, sessionTag, statusBadge = H.computeSessionStatus(now, calRegion, calendar, hasNowOverride)

    for i = 1, #list do
        H.enrichSecurityCraftAndVerdict(list[i], bySym, econKey, calendar, now, utcOffset)
    end

    -- 100% REAL Macro Indices (RealmMarketModel.GetData first, fallback real snapshot baskets)
    local macroSegs = {}
    local segKeys = { "all", "consumables", "herbs", "ores", "equipment", "enchanting", "bags" }
    for i = 1, #segKeys do
        local sk = segKeys[i]
        macroSegs[sk] = H.extractMacroSegment(macro, sk)
    end

    local mAll = macroSegs.all
    local azxDaily, azxDayKeys, azxByDay
    if mAll and #mAll.dailyVals >= 2 then
        azxDaily, azxDayKeys, azxByDay = mAll.dailyVals, mAll.dayKeys, mAll.byDay
    else
        azxDaily, azxDayKeys, azxByDay = H.buildFlagshipBasketSeries(list, nil, false)
    end
    local azxHourly = (mAll and #mAll.hourlyVals >= 2) and mAll.hourlyVals or nil
    local azxByHour = (mAll and mAll.byHour) or nil

    local ahVixSeries
    if #azxDaily >= 6 then
        ahVixSeries = H.buildRealVixSeries(azxDaily, 365.0)
    elseif azxHourly and #azxHourly >= 6 then
        ahVixSeries = H.buildRealVixSeries(azxHourly, 8760.0)
    else
        ahVixSeries = H.buildRealVixSeries(azxDaily, 365.0)
    end

    -- Real daily turnover history (filters partial non-trailing days < 12h & normalizes trailing day)
    local curRealmTurn = (realmStats.totalTracked >= 40 and realmStats.totalTurnover > 0) and realmStats.totalTurnover or 0
    if curRealmTurn <= 0 then
        for i = 1, #list do curRealmTurn = curRealmTurn + list[i].turnoverG end
    end
    local totalTurnoverSeries = {}
    if mAll and mAll.soldByDay and #mAll.dayKeys >= 2 then
        local lastKey = mAll.dayKeys[#mAll.dayKeys]
        local lastDaySold = max(1, mAll.soldByDay[lastKey] or 1)
        local refSold24 = max(1, (mAll.sold24 and mAll.sold24 > 0) and mAll.sold24 or lastDaySold)
        local goldPerUnit = curRealmTurn / refSold24
        local dayCounts = mAll.dayCounts or {}
        for i = 1, #mAll.dayKeys do
            local dk = mAll.dayKeys[i]
            local isTrailing = (i == #mAll.dayKeys)
            local cnt = dayCounts[dk] or 24
            local sv = mAll.soldByDay[dk] or 0
            if isTrailing then
                local scaled = (cnt > 0 and cnt < 24) and (sv * (24.0 / cnt)) or sv
                totalTurnoverSeries[#totalTurnoverSeries + 1] = H.round(max(1, scaled * goldPerUnit), 2)
            elseif cnt >= 12 then
                totalTurnoverSeries[#totalTurnoverSeries + 1] = H.round(max(1, sv * goldPerUnit), 2)
            end
        end
        if #totalTurnoverSeries > 0 then
            totalTurnoverSeries[#totalTurnoverSeries] = H.round(curRealmTurn, 2)
        end
    else
        local maxLen = 0
        for i = 1, #list do if #list[i].turnovers65 > maxLen then maxLen = #list[i].turnovers65 end end
        for d = 1, max(1, maxLen) do
            local tSum = 0
            for i = 1, #list do
                local arr = list[i].turnovers65
                tSum = tSum + (arr[min(d, #arr)] or list[i].turnoverG or 0)
            end
            totalTurnoverSeries[d] = H.round(tSum, 2)
        end
    end

    local universe = {
        econKey = econKey,
        ahNet = ahNet,
        realm = H.resolveRealmName(),
        region = calRegion,
        calendar = calendar,
        calendarSubtitle = calSub,
        utcOffset = utcOffset,
        serverTimeStr = serverTimeStr,
        sessionTag = sessionTag,
        statusBadge = statusBadge,
        now = now,
        factors = factors,
        realmStats = realmStats,
        macro = macro,
        macroSegs = macroSegs,
        list = list,
        bySym = bySym,
        byID = byID,
        compSeries = azxDaily,
        azx65 = azxDaily,
        azxDayKeys = azxDayKeys,
        azxByDay = azxByDay,
        azxByHour = azxByHour,
        totalTurnoverSeries = totalTurnoverSeries,
        ahVixSeries = ahVixSeries,
        ahVix = ahVixSeries[#ahVixSeries] or 0,
        ahVixPrev = ahVixSeries[max(1, #ahVixSeries - 1)] or 0,
        liveFlagshipCount = liveCount,
        dataMode = (liveCount > 0 or realmStats.totalTracked > 0) and "live" or "anchored",
    }
    for i = 1, #list do
        local bVal, vVal = H.computeRealBetaAndVol(list[i], universe)
        list[i].beta65 = bVal
        list[i].vol30d = vVal
    end
    CACHE.sig = sig
    CACHE.universe = universe
    H.endEval(evalActive)
    return universe
end

function H.resolveSecurity(u, tickerOrItemID)
    if type(tickerOrItemID) == "string" then
        local up = tickerOrItemID:upper():gsub("^%s+", ""):gsub("%s+$", "")
        if u.bySym[up] then return u.bySym[up] end
        local asNum = H.posInt(up)
        if asNum then tickerOrItemID = asNum end
    end
    local id = H.posInt(tickerOrItemID)
    if id then
        if u.byID[id] then return u.byID[id] end
        if CACHE.customSec[id] then return CACHE.customSec[id] end
        local liveSnap = H.getLivePriceSnapshot(id, u.econKey)
        local itemName = H.resolveItemName(id, nil)
        local sector = H.inferSectorForItem(id)
        local vSellG = H.resolveVendorSellG(id)
        local fallbackG = (liveSnap and liveSnap.priceGold)
            or (vSellG and vSellG > 0 and max(0.50, vSellG * 4.0))
            or 12.50
        local spec = {
            sym = H.makeSyntheticTicker(itemName, id),
            itemID = id,
            name = itemName,
            sector = sector,
            exchange = "AZX | Realm Item",
            craftLabel = "Craft Net ROI",
            targetLast = fallbackG,
            baseVol = max(25, (liveSnap and liveSnap.listed and liveSnap.listed * 3) or 140),
            lastVolMult = 1.12,
            tick = fallbackG >= 50 and 0.10 or (fallbackG >= 5 and 0.05 or 0.01),
            seed = (id * 2654435) % 2147483647,
            primary = false,
            regime = "range",
            drift = 0.0004,
            vol = 0.022,
            lastDayBias = 0.008,
            load = { raid = 0.40, herb = 0.15, craft = 0.25, ench = 0.15, elem = 0.05, equip = 0.20, idio = 0.55 },
        }
        local dailyBars, dMode, lSnap, rDailyCnt, hrReal, hrCnt = H.buildAnchoredDailyBars(spec, u.factors, u.econKey, u.now)
        local sec = H.finalizeSecurityObject(spec, dailyBars, dMode, lSnap, rDailyCnt, hrReal, hrCnt, u.econKey, u.now)
        local bVal, vVal = H.computeRealBetaAndVol(sec, u)
        sec.beta65 = bVal
        sec.vol30d = vVal
        H.enrichSecurityCraftAndVerdict(sec, u.bySym, u.econKey, u.calendar, u.now, u.utcOffset)
        CACHE.customSec[id] = sec
        return sec
    end
    return u.bySym.LOTUS or u.list[1]
end

---------------------------------------------------------------------------------------------------
-- 5. Verified Auto-Repeating WoW: Forever Economic Calendar & Market News Briefs
---------------------------------------------------------------------------------------------------
function H.nextWeeklyOccurrence(nowRealmSec, targetWday, targetHour, targetMin)
    -- targetWday: Lua wday (1=Sun, 2=Mon, 3=Tue, 4=Wed, 5=Thu, 6=Fri, 7=Sat)
    local dt = H.dateTable(nowRealmSec)
    local curSecOfDay = (dt.hour or 0) * 3600 + (dt.min or 0) * 60 + (dt.sec or 0)
    local targetSecOfDay = targetHour * 3600 + targetMin * 60
    local dayDiff = (targetWday - (dt.wday or 1)) % 7
    local delta = dayDiff * 86400 + (targetSecOfDay - curSecOfDay)
    if delta <= 0 then delta = delta + 7 * 86400 end
    return nowRealmSec + delta, delta
end

function H.computeDmfWindow(year, month, utcOffset)
    local firstEpoch = H.utcEpoch(year, month, 1, 0, 0, 0)
    local firstWday = H.dateTable(firstEpoch).wday
    local openDay = C.DMF_FIRST_MON_DAY[firstWday] or 7
    local openUtc = H.utcEpoch(year, month, openDay, 4, 0, 0) - utcOffset
    local closeUtc = openUtc + 7 * 86400
    local zone = (month % 2 == 0) and "Mulgore" or "Elwynn"
    return openUtc, closeUtc, openDay, zone
end

function H.checkSavedForeverLockout()
    if type(_G.GetNumSavedInstances) ~= "function" or type(_G.GetSavedInstanceInfo) ~= "function" then
        return nil
    end
    local okN, count = pcall(_G.GetNumSavedInstances)
    local n = okN and H.safeNum(count, 0) or 0
    local lockedNames = {}
    for i = 1, min(20, floor(n)) do
        local okI, name, _, resetSec, _, locked = pcall(_G.GetSavedInstanceInfo, i)
        if okI and locked and type(name) == "string" and not H.isSecret(name) then
            local low = name:lower()
            if low:find("barrow", 1, true) or low:find("hyjal", 1, true) or low:find("onyxia", 1, true) then
                lockedNames[#lockedNames + 1] = name
            end
        end
    end
    return (#lockedNames > 0) and table.concat(lockedNames, ", ") or nil
end

function H.buildRaidCalendar(now, hasNowOverride)
    local region = H.detectRegion()
    local regCfg = C.REGION_CFG[region] or C.REGION_CFG.EU
    local utcOffset, clockSource = H.realmUtcOffsetSec(now, region, hasNowOverride)
    local nowRealm = now + utcOffset
    local dtRealm = H.dateTable(nowRealm)
    local lockedRaidStr = H.checkSavedForeverLockout()
    local liveNow = H.nowSec(nil)
    local isHistoricalReplay = (hasNowOverride == true) and (abs(now - liveNow) > 300)

    -- Compute fixed-UTC weekly reset & derive realm-local reset day/time + primeWday (DST & Oceanic safe!)
    local resetTs, resetDiff, resetSrc = nil, nil, clockSource
    if (not isHistoricalReplay) and _G.C_DateAndTime and type(_G.C_DateAndTime.GetSecondsUntilWeeklyReset) == "function" then
        local okR, secRem = pcall(_G.C_DateAndTime.GetSecondsUntilWeeklyReset)
        local sr = okR and H.safeNum(secRem, nil) or nil
        if sr and sr > 0 and sr <= 604800 then
            resetDiff = floor(sr)
            resetTs = now + resetDiff
            resetSrc = "wow_reset_api"
        end
    end
    if not resetTs then
        local rUtcTs, dSec = H.nextWeeklyOccurrence(
            now,
            regCfg.resetUtcWday or 4,
            regCfg.resetUtcHr or 4,
            regCfg.resetUtcMn or 0
        )
        resetTs = rUtcTs
        resetDiff = dSec
    end
    local resetRealmDt = H.dateTable(resetTs + utcOffset)
    local resetDayStr = format("%s %02d:%02d",
        (C.DAYS_SHORT[resetRealmDt.wday or 4] or "WED"):upper(),
        resetRealmDt.hour or 0, resetRealmDt.min or 0)
    local primeWday = resetRealmDt.wday or regCfg.primeWday or 4
    local primeDayStr = format("%s 19:30", (C.DAYS_SHORT[primeWday] or "WED"):upper())

    -- Slot 1: Pre-launch Tier 1 Raids Launch -> auto-transitions forever to Regional Weekly Reset
    local slot1
    if now < C.TIER1_LAUNCH_UTC then
        local launchRealmDt = H.dateTable(C.TIER1_LAUNCH_UTC + utcOffset)
        local launchMon = C.MONTHS[launchRealmDt.month or 12] or "Dec"
        local launchDay = format("%s %02d %02d:%02d", launchMon:upper(), launchRealmDt.day or 10, launchRealmDt.hour or 0, launchRealmDt.min or 0)
        local diff1 = max(0, C.TIER1_LAUNCH_UTC - now)
        local s1Sectors = { "Consumables", "Herbs", "Enchanting", "Elementals", "Equipment", "Ores" }
        slot1 = {
            id = "tier1_launch",
            ts = C.TIER1_LAUNCH_UTC,
            diffSec = diff1,
            day = launchDay,
            countdown = H.formatCountdown(diff1),
            title = "Tier 1 Raids Launch (BD/HS/Ony)",
            note = "Barrow Deeps, Hyjal & Onyxia unlock",
            impact = "high",
            isNext = false,
            isLive = false,
            region = region,
            clockSource = clockSource,
            tickers = { "TITAN", "SUPRM", "LOTUS", "MONG" },
            sectorList = s1Sectors,
            newsBrief = {
                headline = "WoW: Forever Tier 1 Raid Launch (Dec 9/10)",
                whyItMoves = "Barrow Deeps, Hyjal Summit and Onyxia open together, driving peak guild flask, elixir, pre-BiS gear and enchant stockpiling.",
                sectors = table.concat(s1Sectors, ", "),
                foreverAlert = format("Global raid unlock hits Dec 9 23:00 UTC (%s %02d %02d:%02d %s ST). Watch ask walls on TITAN, SUPRM and LOTUS.",
                    launchMon, launchRealmDt.day or 10, launchRealmDt.hour or 0, launchRealmDt.min or 0, region),
            },
        }
    else
        local lockNote = lockedRaidStr and ("Saved: " .. lockedRaidStr .. ". ") or ""
        local rSectors = { "Consumables", "Herbs", "Enchanting" }
        slot1 = {
            id = "weekly_reset",
            ts = resetTs,
            diffSec = resetDiff,
            day = resetDayStr,
            countdown = H.formatCountdown(resetDiff),
            title = format("%s Weekly Raid & Quest Reset", region),
            note = "Barrow/Hyjal/Ony 7d lockout + Pix",
            impact = "high",
            isNext = false,
            isLive = false,
            region = region,
            clockSource = resetSrc,
            tickers = { "TITAN", "SUPRM", "LOTUS", "MONG", "FOOD", "GEE" },
            sectorList = rSectors,
            newsBrief = {
                headline = format("%s Weekly Raid Lockout & Pix Reset", region),
                whyItMoves = "Barrow Deeps, Hyjal Summit and Onyxia 7-day lockouts plus Pix Xizzix weekly dungeon quests reset, lifting raid consumable demand.",
                sectors = table.concat(rSectors, ", "),
                foreverAlert = format("%sRepeats every week at %s %s Server Time. Restock bids build 12-18h ahead of reset.", lockNote, resetDayStr, region),
            },
        }
    end

    -- Slot 2: Weekly Prime Raid Night (reset evening 19:30-23:00 ST 3.5h LIVE window; never before Tier 1 launch)
    local primeIsLive = false
    local primeUtc, diff2
    local curSecOfDay = (dtRealm.hour or 0) * 3600 + (dtRealm.min or 0) * 60 + (dtRealm.sec or 0)
    if now >= C.TIER1_LAUNCH_UTC and dtRealm.wday == primeWday and curSecOfDay >= 70200 and curSecOfDay < 82800 then
        primeIsLive = true
        diff2 = 82800 - curSecOfDay
        primeUtc = now + diff2
    else
        local primeRealmTs, d2 = H.nextWeeklyOccurrence(nowRealm, primeWday, 19, 30)
        primeUtc = primeRealmTs - utcOffset
        diff2 = d2
        if now < C.TIER1_LAUNCH_UTC and primeUtc < C.TIER1_LAUNCH_UTC then
            primeUtc = primeUtc + 7 * 86400
            diff2 = max(0, primeUtc - now)
        end
    end
    local primeDayLabel = primeDayStr
    if (not primeIsLive) and diff2 > 7 * 86400 then
        local pDt = H.dateTable(primeUtc + utcOffset)
        local pMon = (C.MONTHS[pDt.month or 12] or "Dec"):upper()
        primeDayLabel = format("%s %02d 19:30", pMon, pDt.day or 1)
    end
    local pSectors = { "Consumables", "Herbs", "Enchanting", "Elementals" }
    local slot2 = {
        id = "prime_raid_night",
        ts = primeUtc,
        diffSec = diff2,
        day = primeDayLabel,
        countdown = primeIsLive and H.formatLiveRemaining(diff2) or H.formatCountdown(diff2),
        title = "Hyjal & Barrow Prime Raid Night",
        note = "TITAN, SUPRM, LOTUS, MONG & FOOD",
        impact = "high",
        isNext = false,
        isLive = primeIsLive,
        region = region,
        clockSource = clockSource,
        tickers = { "TITAN", "SUPRM", "LOTUS", "MONG", "FOOD" },
        sectorList = pSectors,
        newsBrief = {
            headline = "Prime Raid Night: Hyjal Summit & Barrow Deeps",
            whyItMoves = "Peak guild pull hours (19:30-23:00 ST) burn flasks, mana potions, mongoose elixirs, enchants and raid food across lower ask tiers.",
            sectors = table.concat(pSectors, ", "),
            foreverAlert = format("Main guild raid wave runs %s-23:00 %s Server Time. Check Ask Ladder reset cost before undercut waves.", primeDayStr, region),
        },
    }

    -- Slot 3: Monthly Darkmoon Faire (Questie firstWeekday rule, Mulgore even / Elwynn odd; NO raid Sayge buffs in Forever!)
    local dmfYr, dmfMo = dtRealm.year, dtRealm.month
    local dmfOpen, dmfClose, dmfDay, dmfZone = H.computeDmfWindow(dmfYr, dmfMo, utcOffset)
    if now >= dmfClose then
        dmfMo = dmfMo + 1
        if dmfMo > 12 then dmfMo = 1; dmfYr = dmfYr + 1 end
        dmfOpen, dmfClose, dmfDay, dmfZone = H.computeDmfWindow(dmfYr, dmfMo, utcOffset)
    end
    local dmfLive = (now >= dmfOpen and now < dmfClose)
    local dmfTargetTs = dmfLive and dmfClose or dmfOpen
    local diff3 = max(0, dmfTargetTs - now)
    local dmfCloseDt = H.dateTable(dmfClose + utcOffset)
    local dmfMonName = C.MONTHS[dmfMo] or "Dec"
    local dmfSectors = { "Skins", "Ores", "Cloth" }
    local slot3 = {
        id = "darkmoon_faire",
        ts = dmfTargetTs,
        diffSec = diff3,
        day = format("%s %02d", dmfMonName:upper(), dmfDay),
        countdown = dmfLive and H.formatLiveRemaining(diff3) or H.formatCountdown(diff3),
        title = format("Darkmoon Faire (%s)", dmfZone),
        note = "Decks, 14-slot bag & ticket mats",
        impact = "med",
        isNext = false,
        isLive = dmfLive,
        region = region,
        clockSource = clockSource,
        tickers = { "RUGL", "THOR", "RUNE", "MBAG" },
        sectorList = dmfSectors,
        newsBrief = {
            headline = format("Darkmoon Faire (%s) - %s %02d-%02d (04:00 ST)", dmfZone, dmfMonName, dmfDay, dmfCloseDt.day or (dmfDay + 7)),
            whyItMoves = "Ticket turn-ins (50 tickets = 14-slot bag) lift Rugged Leather, Thorium and Cloth mats while Darkmoon Decks drive trinket demand. Sayge buffs apply outdoors/dungeons only (disabled in raids).",
            sectors = table.concat(dmfSectors, ", "),
            foreverAlert = format("Mon 04:00 to Mon 04:00 %s ST. Alternates Mulgore (even months) and Elwynn (odd months).", region),
        },
    }

    -- Slot 4: Self-rotating seasonal / weekend event (Dec 1-Jan 2 Winter Veil; Jan 3-Nov 30 STV Fishing / Weekend Raid)
    local slot4
    local mo, dy = dtRealm.month or 12, dtRealm.day or 6
    if mo == 12 or (mo == 1 and dy <= 2) then
        local wvYear = (mo == 12) and dtRealm.year or (dtRealm.year - 1)
        local wvStart = H.utcEpoch(wvYear, 12, 15, 0, 0, 0) - utcOffset
        local wvEnd = H.utcEpoch(wvYear + 1, 1, 2, 23, 59, 59) - utcOffset
        local wvLive = (now >= wvStart and now <= wvEnd)
        local wvTarget = wvLive and wvEnd or wvStart
        local diff4 = max(0, wvTarget - now)
        local wvSectors = { "Cloth", "Skins" }
        slot4 = {
            id = "winter_veil",
            ts = wvTarget,
            diffSec = diff4,
            day = wvLive and "THRU JAN 2" or "DEC 15",
            countdown = wvLive and H.formatLiveRemaining(diff4) or H.formatCountdown(diff4),
            title = "Feast of Winter Veil",
            note = "FOOD cooking & holiday mat bid",
            impact = "med",
            isNext = false,
            isLive = wvLive,
            region = region,
            clockSource = clockSource,
            tickers = { "FOOD", "RUNE", "RUGL" },
            sectorList = wvSectors,
            newsBrief = {
                headline = "Feast of Winter Veil (Dec 15 - Jan 2)",
                whyItMoves = "Holiday cooking quests, spices and festive tailoring patterns trigger sharp spikes across Cooking, Cloth and Leather mats.",
                sectors = table.concat(wvSectors, ", "),
                foreverAlert = wvLive and "Winter Veil is LIVE through Jan 2. Watch Cooking mats and gift-craft inputs for fast restock flips."
                    or "Opens Dec 15 Server Time through Jan 2. Accumulating holiday cooking and cloth inputs early beats launch-day spikes.",
            },
        }
    else
        local stvRealm, diffStv = H.nextWeeklyOccurrence(nowRealm, 1, 14, 0) -- Sun 14:00 ST
        local wkndRealm, diffWknd = H.nextWeeklyOccurrence(nowRealm, 6, 18, 0) -- Fri 18:00 ST
        if diffStv <= diffWknd then
            local stvSectors = { "Consumables", "Herbs" }
            slot4 = {
                id = "stv_fishing",
                ts = stvRealm - utcOffset,
                diffSec = diffStv,
                day = "SUN 14:00",
                countdown = H.formatCountdown(diffStv),
                title = "STV Fishing & Sun Raid Restock",
                note = "FOOD fish & Sun night raid restock",
                impact = "med",
                isNext = false,
                isLive = false,
                region = region,
                clockSource = clockSource,
                tickers = { "FOOD", "MANA", "MONG", "DRMF" },
                sectorList = stvSectors,
                newsBrief = {
                    headline = "Stranglethorn Fishing Extravaganza & Sunday Raid Wave",
                    whyItMoves = "Sunday fishing tournament draws gatherers to STV waters while evening raid teams restock food, potions and flasks.",
                    sectors = table.concat(stvSectors, ", "),
                    foreverAlert = format("STV Fishing opens Sunday 14:00 %s Server Time, right before Sunday evening raid restock bids.", region),
                },
            }
        else
            local wkSectors = { "Consumables", "Enchanting", "Ores" }
            slot4 = {
                id = "weekend_raid_writ",
                ts = wkndRealm - utcOffset,
                diffSec = diffWknd,
                day = "FRI 18:00",
                countdown = H.formatCountdown(diffWknd),
                title = "Weekend Raid & Writ Demand",
                note = "Weekend consumables & writ demand",
                impact = "med",
                isNext = false,
                isLive = false,
                region = region,
                clockSource = clockSource,
                tickers = { "TITAN", "MONG", "ARCN", "GEE" },
                sectorList = wkSectors,
                newsBrief = {
                    headline = "Weekend Raid Wave & Writ Restock",
                    whyItMoves = "Friday evening raid teams and weekend crafters accelerate turnover on consumables, enchants and transmute mats.",
                    sectors = table.concat(wkSectors, ", "),
                    foreverAlert = format("Weekend activity picks up Friday 18:00 %s Server Time; thin low ask tiers clear fastest Fri-Sun.", region),
                },
            }
        end
    end

    local events = { slot1, slot2, slot3, slot4 }
    -- Sort chronologically: LIVE events first, then ascending time-to-event (nearest NEXT at Row 1)
    tsort(events, function(a, b)
        local aLive = a.isLive == true
        local bLive = b.isLive == true
        if aLive ~= bLive then return aLive end
        local ad, bd = a.diffSec or 1e18, b.diffSec or 1e18
        if ad ~= bd then return ad < bd end
        return tostring(a.id or "") < tostring(b.id or "")
    end)
    for i = 1, #events do
        events[i].isNext = false
        events[i].utcOffset = utcOffset
    end
    for i = 1, #events do
        if not events[i].isLive then
            events[i].isNext = true
            break
        end
    end
    return events, region, region .. " Server Time"
end

---------------------------------------------------------------------------------------------------
-- 6. Public View 1 Builder: Yahoo Finance Market Overview & Tearsheet
---------------------------------------------------------------------------------------------------
function H.generateBridgedSeries(seed, startAnchor, endAnchor, stepVol, barBaseVol, stepSec, tfKey, endTs, utcOffset)
    local rng = H.makeRng(seed)
    local warmup, visCount = C.WARMUP_BARS, C.VISIBLE_BARS
    local total = warmup + visCount
    local closes = {}
    closes[warmup + 1] = max(0.02, startAnchor)
    for i = warmup, 1, -1 do
        closes[i] = max(0.02, closes[i + 1] / max(0.5, 1.0 + H.gaussian(rng) * stepVol))
    end
    local rawWalk = { 0 }
    for k = 2, visCount do rawWalk[k] = rawWalk[k - 1] + H.gaussian(rng) * stepVol end
    local logStart, logEnd = log(max(0.02, startAnchor)), log(max(0.02, endAnchor))
    local driftAdj = (logEnd - logStart - rawWalk[visCount]) / max(1, visCount - 1)
    for k = 1, visCount do closes[warmup + k] = exp(logStart + rawWalk[k] + driftAdj * (k - 1)) end
    local bars = {}
    local barUtcOff = utcOffset
    if barUtcOff == nil then
        barUtcOff = H.realmUtcOffsetSec(endTs, nil, true)
    end
    for i = 1, total do
        local prevC = i == 1 and closes[1] or closes[i - 1]
        local close = (i == total) and H.roundPrice(endAnchor) or H.roundPrice(closes[i])
        local open = H.roundPrice(max(0.01, prevC * (1.0 + (rng() - 0.5) * stepVol * 0.25)))
        local bodyHi, bodyLo = max(open, close), min(open, close)
        local high = H.roundPrice(bodyHi * (1.0 + 0.001 + rng() * stepVol * 0.55))
        local low = H.roundPrice(max(0.01, bodyLo * (1.0 - 0.001 - rng() * stepVol * 0.55)))
        local retAbs = abs((close - prevC) / max(0.01, prevC))
        local vol = max(4, floor(barBaseVol * (0.65 + (retAbs / (stepVol + 1e-4)) * 0.45 + rng() * 0.40) + 0.5))
        local ts = endTs - (total - i) * stepSec
        local ds = H.formatBarDate(ts, tfKey, i == total, barUtcOff)
        bars[i] = {
            open = open, high = max(high, open, close), low = min(low, open, close), close = close, volume = vol,
            o = open, h = max(high, open, close), l = min(low, open, close), c = close, v = vol,
            ts = ts, date = ds, axisLabel = ds, isReal = false,
        }
    end
    return bars
end

function H.buildIndexCard(sym, name, series, decimals)
    local n = #series
    local first = series[1] or 1
    local last = series[n] or first
    local prev = series[max(1, n - 1)] or last
    local chg = last - prev
    local pct = prev > 0 and ((chg / prev) * 100.0) or 0
    local pct30 = first > 0 and (((last - first) / first) * 100.0) or 0
    local dec = (decimals ~= nil) and decimals or 2
    return {
        sym = sym,
        name = name,
        last = H.round(last, dec),
        prev = H.round(prev, dec),
        change = H.round(chg, dec),
        changePct = H.round(pct, 2),
        pct30 = H.round(pct30, 2),
        spanLabel = format("%dD", max(1, n)),
        isUp = chg >= 0,
        isUp30 = pct30 >= 0,
        decimals = dec,
        series = series,
    }
end

function H.buildView1Indices(u)
    local function getSegSeries(macroKey, sectorName)
        local ms = u.macroSegs and u.macroSegs[macroKey]
        if ms and #ms.dailyVals >= 2 then return ms.dailyVals end
        local bSeries = H.buildFlagshipBasketSeries(u.list, sectorName, false)
        return bSeries
    end
    local vixCard = H.buildIndexCard("AH-VIX", "AH Volatility Index", u.ahVixSeries, 2)
    local vReg, vHex = H.vixRegimeInfo(vixCard.last)
    vixCard.isVolIndex = true
    vixCard.vixRegime = vReg
    vixCard.vixRegHex = vHex
    vixCard.deltaPts = vixCard.change
    return {
        H.buildIndexCard("AZX-500", "Azeroth Market Index", u.azx65, 0),
        H.buildIndexCard("CONS-30", "Consumables & Food",   getSegSeries("consumables", "Consumables"), 0),
        H.buildIndexCard("HERB-20", "Herbs & Botanicals",   getSegSeries("herbs", "Herbs"), 0),
        H.buildIndexCard("ORES-40", "Ores & Bars",          getSegSeries("ores", "Ores"), 0),
        vixCard,
    }
end

function H.buildView1Sectors(u)
    local sectors = {}
    local maxSecAbs = 6
    local useRealm = (u.realmStats and u.realmStats.totalTracked >= 40)
    for i = 1, #C.SECTOR_ORDER do
        local sName = C.SECTOR_ORDER[i]
        local sm = C.SECTOR_META[sName]
        local rs = useRealm and u.realmStats.sectors[sName] or nil
        local cnt, spct, curTurn, prevTurn = 0, 0, 0, 0
        if rs and rs.count > 0 then
            cnt = rs.count
            curTurn = rs.turnover
            spct = rs.wChg1d or 0
            prevTurn = (rs.prevTurnover and rs.prevTurnover > 0) and rs.prevTurnover or curTurn
        else
            local wChg, wSum = 0, 0
            for j = 1, #u.list do
                local m = u.list[j]
                if m.sector == sName then
                    local w = max(1, m.turnoverG or 1)
                    wChg = wChg + (m.dayPct or 0) * w
                    wSum = wSum + w
                    curTurn = curTurn + w
                    prevTurn = prevTurn + (m.prevCapG or w)
                    cnt = cnt + 1
                end
            end
            spct = wSum > 0 and (wChg / wSum) or 0
        end
        if abs(spct) > maxSecAbs then maxSecAbs = ceil(abs(spct)) end
        sectors[i] = {
            name = sName, fullName = sm.fullName, short = sm.short, color = sm.color,
            count = cnt, pct = H.round(spct, 2), curCap = curTurn, prevCap = prevTurn,
            turnover = curTurn,
        }
    end
    tsort(sectors, function(a, b) return a.pct > b.pct end)
    return sectors, maxSecAbs
end

function H.buildView1Breadth(u)
    local coreAdv, coreDec, coreFlat, coreAbove20, coreAbove50, coreHi, coreLo, coreTurn = 0, 0, 0, 0, 0, 0, 0, 0
    for i = 1, #u.list do
        local s = u.list[i]
        if s.dayPct > 0.5 then coreAdv = coreAdv + 1
        elseif s.dayPct < -0.5 then coreDec = coreDec + 1
        else coreFlat = coreFlat + 1 end
        if s.aboveSma20 then coreAbove20 = coreAbove20 + 1 end
        if s.aboveSma50 then coreAbove50 = coreAbove50 + 1 end
        if s.at30DHigh then coreHi = coreHi + 1 end
        if s.at30DLow then coreLo = coreLo + 1 end
        coreTurn = coreTurn + (s.turnoverG or 0)
    end

    local rs = u.realmStats
    local useRealm = (rs and rs.totalTracked >= 40)
    local totalTracked = useRealm and rs.totalTracked or #u.list
    local adv = useRealm and rs.advCount or coreAdv
    local unch = useRealm and rs.flatCount or coreFlat
    local dec = useRealm and rs.decCount or coreDec
    local denom = max(1, adv + unch + dec)
    local advPct = (adv / denom) * 100.0
    local unchPct = (unch / denom) * 100.0
    local decPct = max(0, 100.0 - advPct - unchPct)
    local highs = useRealm and rs.newHighCount or coreHi
    local lows = useRealm and rs.newLowCount or coreLo
    local abv20 = useRealm and rs.aboveSma20 or coreAbove20
    local abv50 = useRealm and rs.aboveSma50 or coreAbove50
    local pctAbv20 = useRealm and ((abv20 / max(1, rs.aboveSma20Base)) * 100.0) or ((coreAbove20 / max(1, #u.list)) * 100.0)
    local pctAbv50 = useRealm and ((abv50 / max(1, rs.aboveSma50Base)) * 100.0) or ((coreAbove50 / max(1, #u.list)) * 100.0)
    local totTurn = useRealm and rs.totalTurnover or coreTurn

    return {
        totalTracked = totalTracked,
        adv = adv, unch = unch, dec = dec,
        advCount = adv, flatCount = unch, decCount = dec,
        advPct = H.round(advPct, 1), unchPct = H.round(unchPct, 1), flatPct = H.round(unchPct, 1), decPct = H.round(decPct, 1),
        adRatio = adv / max(1, dec),
        coreAdv = coreAdv, coreDec = coreDec, coreFlat = coreFlat, coreTotal = #u.list,
        highs30d = highs, lows30d = lows,
        newHighCount = highs, newLowCount = lows,
        windowDays = useRealm and 7 or 30,
        maLabel1 = "> 7D AVG",
        aboveSma20 = abv20, aboveSma50 = abv50,
        pctAboveSma20 = H.round(pctAbv20, 1),
        pctAboveSma50 = H.round(pctAbv50, 1),
        coreTurnover24h = coreTurn,
        azxTurnover24h = totTurn,
    }
end

function H.computeRealBetaAndVol(sec, u)
    if sec and sec.dataMode == "spot_only" then
        return nil, 0
    end
    -- Gate beta65 = nil for <14 aligned daily returns; Vasicek-shrink to [-3, 3] for >=14D
    local hasDaily = type(sec.dailyReal) == "table" and #sec.dailyReal >= 4
    local hasHourly = type(sec.hourlyReal) == "table" and #sec.hourlyReal >= 6
    local betaVal = nil
    local volVal = 0

    local function shrinkBeta(aPts, bPts)
        local rawB, se, nRet = H.calcBeta(aPts, bPts)
        if not nRet or nRet < 14 or rawB == nil then return nil end
        local seSq = (se ~= nil and se >= 0) and (se * se) or 0.25
        local w = 0.25 / (0.25 + seSq)
        return H.round(H.clamp(w * rawB + (1.0 - w) * 1.0, -3.0, 3.0), 2)
    end

    if hasDaily and u.azxByDay then
        local aPts, bPts = {}, {}
        for i = 1, #sec.dailyReal do
            local db = sec.dailyReal[i]
            local dk = db.d or floor((db.ts or 0) / 86400)
            local bv = u.azxByDay[dk]
            if bv and bv > 0 and db.close and db.close > 0 then
                aPts[#aPts + 1] = db.close
                bPts[#bPts + 1] = bv
            end
        end
        if #aPts >= 15 then
            betaVal = shrinkBeta(aPts, bPts)
        end
    elseif not hasDaily and not hasHourly and type(sec.prices65) == "table" and #sec.prices65 >= 15 then
        betaVal = shrinkBeta(sec.prices65, u.azx65)
    end

    if hasDaily then
        local cl = {}
        for i = 1, #sec.dailyReal do cl[i] = sec.dailyReal[i].close end
        volVal = H.calcRealizedVol(cl, 365.0, 30)
    elseif hasHourly then
        local cl = {}
        for i = 1, #sec.hourlyReal do cl[i] = sec.hourlyReal[i].close end
        volVal = H.calcRealizedVol(cl, 8760.0, 48)
    else
        volVal = H.calcVol30D(sec.prices65, 365.0)
    end
    return betaVal, H.round(H.safeNum(volVal, 0) or 0, 1)
end

function M.BuildView1Snapshot(tickerOrItemID, tfKey, opts)
    opts = type(opts) == "table" and opts or {}
    local u = H.getUniverse(H.extractEconOpt(opts), opts.now)
    local sec = H.resolveSecurity(u, tickerOrItemID or "LOTUS")

    -- Default View 1 tfKey: "24H" when < 14 real daily bars & >= 12 real hourly bars exist
    local effKey = tfKey
    if effKey == nil or effKey == "" then
        if #sec.dailyReal < 14 and #sec.hourlyReal >= 12 then
            effKey = "24H"
        elseif #sec.dailyReal >= 2 and #sec.dailyReal < 25 then
            effKey = "7D"
        else
            effKey = "3M"
        end
    end
    local tfCfg = C.VIEW1_TF[effKey] or C.VIEW1_TF["3M"]

    local cacheKey = format("%s|%s", tostring(sec.itemID), tfCfg.key)
    if CACHE.view1[cacheKey] then
        return CACHE.view1[cacheKey]
    end

    -- 100% REAL timeframe OHLCV series (ZERO PRNG bars whenever real snapshot/DB history or spot_only exists!)
    local fullBars, offset, visCount, tfLabel
    local hasHourly = (#sec.hourlyReal >= 2)
    local hasDaily = (#sec.dailyReal >= 2)
    if sec.dataMode == "spot_only" then
        fullBars = sec.dailyFull
        visCount = #fullBars
        offset = 0
        tfLabel = "Live Spot Only"
    elseif hasHourly or hasDaily then
        if tfCfg.isHourly and hasHourly then
            fullBars = sec.hourlyReal
            visCount = min(#fullBars, C.VISIBLE_BARS)
            offset = max(0, #fullBars - visCount)
            tfLabel = format("%dH Real Hourly", visCount)
        elseif hasDaily then
            fullBars = sec.dailyReal
            local want = min(#fullBars, tfCfg.maxBars or C.VISIBLE_BARS)
            visCount = max(2, want)
            offset = max(0, #fullBars - visCount)
            tfLabel = format("%dD Real Daily", visCount)
        else
            fullBars = sec.hourlyReal
            visCount = min(#fullBars, C.VISIBLE_BARS)
            offset = max(0, #fullBars - visCount)
            tfLabel = format("%dH Real Hourly", visCount)
        end
    else
        -- Offline anchored fallback ONLY when zero real history and zero live spot exists
        if tfCfg.key == "3M" or tfCfg.key == "ALL" then
            fullBars = sec.dailyFull
        else
            local daily = sec.dailyFull
            local nD = #daily
            local startIdx = max(1, nD - tfCfg.spanDays)
            local barBaseVol = max(8, floor(daily[nD].volume / max(1, tfCfg.volDiv) + 0.5))
            fullBars = H.generateBridgedSeries(sec.seed + tfCfg.seedOff, daily[startIdx].close, daily[nD].close, sec.vol * tfCfg.volMult, barBaseVol, tfCfg.stepSec, tfCfg.key, u.now, u.utcOffset)
        end
        offset = max(0, #fullBars - C.VISIBLE_BARS)
        visCount = #fullBars - offset
        tfLabel = format("%d Bars | %s", visCount, tfCfg.key)
    end

    local bars, ind = H.computeChartIndicators(fullBars, offset, visCount, false)
    local hiVal, loVal, hiIdx, loIdx = -1e18, 1e18, 1, 1
    for k = 1, visCount do
        local b = bars[k]
        if b.high > hiVal then hiVal = b.high; hiIdx = k end
        if b.low < loVal then loVal = b.low; loIdx = k end
    end
    local macdCrosses, macdLastCross = {}, nil
    if ind.macdIsWarmed then
        macdCrosses, macdLastCross = H.findMacdCrosses(ind.macd, ind.macdSig, max(2, 35 - offset))
    end

    -- Quote Summary Stats (real daily/hourly first)
    local dFull = hasDaily and sec.dailyReal or (hasHourly and sec.hourlyReal or sec.dailyFull)
    local dN = #dFull
    local dLast = dFull[dN]
    local r30Lo, r30Hi, sumV30, cntV30 = 1e18, -1e18, 0, 0
    for k = max(1, dN - 29), dN do
        local db = dFull[k]
        if db.low < r30Lo then r30Lo = db.low end
        if db.high > r30Hi then r30Hi = db.high end
        sumV30 = sumV30 + db.volume
        cntV30 = cntV30 + 1
    end
    local dayLo, dayHi, dayOp = dLast.low, dLast.high, dLast.open
    if hasHourly then
        local hN = #sec.hourlyReal
        local hStart = max(1, hN - 23)
        dayOp = sec.hourlyReal[hStart].open
        for k = hStart, hN do
            local hb = sec.hourlyReal[k]
            if hb.low < dayLo then dayLo = hb.low end
            if hb.high > dayHi then dayHi = hb.high end
        end
    end
    local isHourlyOnlyRange = (not hasDaily) and hasHourly
    local rangeUnitVal = isHourlyOnlyRange and "H" or "D"
    local rangeDaysVal = isHourlyOnlyRange and max(1, ceil(cntV30 / 24.0)) or cntV30
    local rangeCountVal = cntV30
    local rangeHoursVal = isHourlyOnlyRange and cntV30 or nil
    local avgVol30 = max(1, floor(((sumV30 / max(1, cntV30)) * (isHourlyOnlyRange and 24.0 or 1.0)) + 0.5))
    local daySpan = max(1e-6, dayHi - dayLo)
    local dayRangePct = H.clamp(((dLast.close - dayLo) / daySpan) * 100.0, 0, 100)
    local dayOpenPosPct = H.clamp(((dayOp - dayLo) / daySpan) * 100.0, 2, 98)
    local r30Span = max(1e-6, r30Hi - r30Lo)
    local range30Pct = H.clamp(((dLast.close - r30Lo) / r30Span) * 100.0, 0, 100)
    local r30SmaPosPct = H.clamp(((sec.marketAvg7d - r30Lo) / r30Span) * 100.0, 2, 98)
    local beta65, vol30d = H.computeRealBetaAndVol(sec, u)

    local function copySort(cmp)
        local arr = {}
        for i = 1, #u.list do arr[i] = u.list[i] end
        tsort(arr, cmp)
        local top = {}
        for i = 1, min(6, #arr) do
            local s = arr[i]
            top[i] = {
                sym = s.sym, itemID = s.itemID, name = s.name, sector = s.sector,
                sectorFull = s.sectorFull, lastPrice = s.lastPrice, dayChg = s.dayChg,
                dayPct = s.dayPct, chgPct = s.dayPct, lastVol = s.lastVol, turnoverG = s.turnoverG,
                spark30 = s.spark30, sparkSource = s.sparkSource,
                up30 = (s.dayPct or 0) >= 0,
            }
        end
        return top
    end
    local movers = {
        gainers = copySort(function(a, b) return a.dayPct > b.dayPct end),
        losers  = copySort(function(a, b) return a.dayPct < b.dayPct end),
        active  = copySort(function(a, b) return a.turnoverG > b.turnoverG end),
        all     = u.list,
    }

    local sectors, maxSecAbs = H.buildView1Sectors(u)
    local breadth = H.buildView1Breadth(u)
    local calendar = u.calendar
    local activeTech = tfCfg.isHourly and sec.tech1H or sec.tech1D
    local altTech = (activeTech == sec.tech1H) and sec.tech1D or sec.tech1H
    local verdictCtx = H.buildVerdictContext(sec, calendar, activeTech, altTech, nil)

    local nextResetCd = "T-0h 00m"
    for i = 1, #calendar do
        local ev = calendar[i]
        if ev and (ev.id == "weekly_reset" or ev.id == "tier1_launch") then
            nextResetCd = ev.countdown or nextResetCd
            break
        end
    end
    local effVwapName = tfCfg.vwapName
    if not ind.vwapIsReal then
        if tfCfg.isHourly then effVwapName = "TYP AVG(24H)"
        elseif tfCfg.key == "7D" or tfCfg.key == "5D" then effVwapName = "TYP AVG(7D)"
        else effVwapName = "TYP AVG" end
    end

    local v1Panes = {
        hasVarVol = ind.hasRealVarVol,
        macd = {
            isWarmed = ind.macdIsWarmed,
            barsHave = ind.macdBarsHave,
            barsNeed = 34,
            lastCross = ind.macdIsWarmed and macdLastCross or nil,
        },
    }
    local snap = {
        econKey = u.econKey,
        meta = {
            realm = u.realm,
            econKey = u.econKey,
            region = u.region,
            utcOffset = u.utcOffset,
            ahNet = u.ahNet,
            ahCut = 1.0 - u.ahNet,
            liveFlagshipCount = u.liveFlagshipCount,
            calendarSubtitle = u.calendarSubtitle,
            dataMode = sec.dataMode,
            updatedAt = u.now,
            serverTimeStr = u.serverTimeStr,
            sessionTag = u.sessionTag,
            statusBadge = u.statusBadge,
            nextResetCountdown = nextResetCd,
            tfKey = tfCfg.key,
            tfLabel = tfLabel,
            vwapName = effVwapName,
            barCount = visCount,
            fullBarCount = #fullBars,
            rangeDays = rangeDaysVal,
            rangeUnit = rangeUnitVal,
            rangeCount = rangeCountVal,
            rangeHours = rangeHoursVal,
            moverSparkLabel = (movers.gainers[1] and movers.gainers[1].sparkSource) or sec.sparkSource or "24H",
        },
        indices = H.buildView1Indices(u),
        security = sec,
        technicalRating = activeTech,
        verdictCtx = verdictCtx,
        panes = v1Panes,
        chart = {
            bars = bars,
            hasVarVol = ind.hasRealVarVol,
            panes = v1Panes,
            overlays = {
                sma20 = ind.sma20, ema50 = ind.ema50,
                sma50Warmed = ind.sma50Warmed, ema50Warmed = ind.ema50Warmed,
                bbUpper = ind.bbUpper, bbMid = ind.bbMid, bbLower = ind.bbLower, bbPctB = ind.bbPctB,
                bbPeriod = ind.bbPeriod,
                vwap = ind.vwap, vwapIsReal = ind.vwapIsReal, hasRealVarVol = ind.hasRealVarVol,
            },
            volMa20 = ind.volMa20,
            rsi14 = ind.rsi14,
            rsiSma14 = ind.rsiSma14,
            macd = ind.macd,
            macdSignal = ind.macdSig,
            macdHist = ind.macdHist,
            macdCrosses = macdCrosses,
            macdLastCross = macdLastCross,
            macdIsWarmed = ind.macdIsWarmed,
            macdBarsHave = ind.macdBarsHave,
            macdBarsNeed = 34,
            swingHigh = { idx = hiIdx, value = hiVal },
            swingLow = { idx = loIdx, value = loVal },
        },
        summary = {
            prevClose = sec.prevClose,
            prevCloseLabel = sec.prevCloseLabel,
            open = dayOp,
            minAskPx = sec.minAskPx,
            rawMinAskPx = sec.rawMinAskPx,
            minAskQty = sec.minAskQty,
            listedQty = sec.listedQty,
            marketAvg7d = sec.marketAvg7d,
            histAvg30d = sec.histAvg30d,
            vsMarketPct = sec.vsMarketPct,
            askWallPx = sec.askWallPx,
            supplyValueG = sec.supplyValueG,
            estDailySold = sec.estDailySold,
            sellThrough = sec.sellThrough,
            sellThroughCapped = sec.sellThroughCapped,
            isThinStock = sec.isThinStock,
            flipBreakevenG = sec.flipBreakevenG,
            dailySwingPct = sec.dailySwingPct,
            range7dSpreadPct = sec.range7dSpreadPct,
            vendorSellG = sec.vendorSellG,
            vendorCapG = sec.vendorCapG,
            volume = sec.lastVol,
            avgVol30 = avgVol30,
            relVol30 = sec.relVol,
            turnover24h = sec.turnoverG,
            supplyCapG = sec.supplyValueG,
            beta65 = beta65,
            vol30d = vol30d,
            sma20 = sec.marketAvg7d,
            vsSma20Pct = sec.vsMarketPct,
            dayLow = dayLo,
            dayHigh = dayHi,
            dayRangePct = dayRangePct,
            dayOpenPosPct = dayOpenPosPct,
            rangeDays = rangeDaysVal,
            rangeUnit = rangeUnitVal,
            rangeCount = rangeCountVal,
            rangeHours = rangeHoursVal,
            range30Low = r30Lo,
            range30High = r30Hi,
            range30Pct = range30Pct,
            range30Sma20PosPct = r30SmaPosPct,
            range30MktAvgPosPct = r30SmaPosPct,
            craftLabel = sec.craftDisplayLabel or sec.craftLabel,
            craftDisplayLabel = sec.craftDisplayLabel or sec.craftLabel,
            craftNetProfitG = sec.craftNetProfitG,
            craftNetGold = sec.craftNetGold,
            craftCdHours = sec.craftCdHours,
            craftCooldownHrs = sec.craftCooldownHrs,
            craftRoiPct = sec.craftArbPct,
            craftFormula = sec.craftFormula,
            craftIsLive = sec.craftIsLive,
            craftIsCooldown = sec.craftIsCooldown,
            isCooldown = sec.craftIsCooldown,
        },
        movers = movers,
        sectors = sectors,
        sectorMaxAbsPct = maxSecAbs,
        breadth = breadth,
        calendar = calendar,
    }
    CACHE.view1[cacheKey] = snap
    return snap
end

---------------------------------------------------------------------------------------------------
-- 7. Public View 2 Builder: Finviz Pro Market Breadth, Treemap, RRG, Screener & 8x8 PCA Corr
---------------------------------------------------------------------------------------------------
function H.parseCorrWindow(winKey)
    if winKey == nil or winKey == "" then return 1, "24H" end
    if type(winKey) == "number" then
        if winKey <= 1 then return 1, "24H"
        elseif winKey <= 14 then return 7, "7D"
        else return 30, "ALL" end
    end
    local s = tostring(winKey):upper()
    if s == "24H" or s == "1D" or s == "1" then return 1, "24H" end
    if s == "7D" or s == "14D" or s == "7" or s == "14" then return 7, "7D" end
    return 30, "ALL"
end

function H.treemapColorForPct(pct)
    if pct >=  10.0 then return { 0.051, 0.580, 0.408, 1.0 } end
    if pct >=   5.0 then return { 0.067, 0.478, 0.345, 1.0 } end
    if pct >=   2.5 then return { 0.078, 0.365, 0.275, 1.0 } end
    if pct >    0.5 then return { 0.086, 0.259, 0.212, 1.0 } end
    if pct >=  -0.5 then return { 0.141, 0.188, 0.251, 1.0 } end
    if pct >   -2.5 then return { 0.224, 0.125, 0.169, 1.0 } end
    if pct >   -5.0 then return { 0.322, 0.125, 0.180, 1.0 } end
    if pct >  -10.0 then return { 0.490, 0.129, 0.204, 1.0 } end
    return { 0.651, 0.118, 0.212, 1.0 }
end

function H.buildSharedTimeGrid(u, useHourly)
    local counts = {}
    local nFlag = #u.list
    for i = 1, nFlag do
        local mp = useHourly and u.list[i].realByHour or u.list[i].realByDay
        if type(mp) == "table" then
            for k in pairs(mp) do counts[k] = (counts[k] or 0) + 1 end
        end
    end
    local minReq = max(2, floor(nFlag * 0.5))
    local keys = {}
    for k, c in pairs(counts) do
        if c >= minReq then keys[#keys + 1] = k end
    end
    tsort(keys)
    return keys
end

function H.sampleSeriesOnGrid(mp, grid)
    local out = {}
    local lastValid = nil
    for i = 1, #grid do
        local v = mp and mp[grid[i]] or nil
        if v and v > 0 then lastValid = v end
        out[i] = lastValid
    end
    local firstValid = nil
    for i = 1, #out do if out[i] then firstValid = out[i]; break end end
    if not firstValid then return nil end
    for i = 1, #out do if not out[i] then out[i] = firstValid end end
    return out
end

function H.buildSectorSeriesOnGrid(u, sName, grid, useHourly)
    local sm = C.SECTOR_META[sName]
    local mSeg = sm and sm.macroSeg and u.macroSegs and u.macroSegs[sm.macroSeg] or nil
    if mSeg then
        local mMap = useHourly and mSeg.byHour or mSeg.byDay
        local sampled = H.sampleSeriesOnGrid(mMap, grid)
        if sampled and #sampled >= 2 then
            local hasVar = false
            for i = 2, #sampled do if abs(sampled[i] - sampled[1]) > 1e-6 then hasVar = true; break end end
            if hasVar then return sampled end
        end
    end
    -- Build real turnover-weighted chain-linked flagship basket on the exact shared grid
    local members = {}
    for i = 1, #u.list do
        if u.list[i].sector == sName then members[#members + 1] = u.list[i] end
    end
    local retCap = useHourly and 0.20 or 0.35
    local series = { 100.0 }
    for g = 2, #grid do
        local k0, k1 = grid[g - 1], grid[g]
        local wRet, wSum = 0, 0
        for i = 1, #members do
            local m = members[i]
            local mp = useHourly and m.realByHour or m.realByDay
            local p0, p1 = mp and mp[k0], mp and mp[k1]
            if p0 and p0 > 0 and p1 and p1 > 0 then
                local w = max(1, m.turnoverG or 1)
                local r = H.clamp((p1 - p0) / p0, -retCap, retCap)
                wRet = wRet + w * r
                wSum = wSum + w
            end
        end
        series[g] = series[g - 1] * (1.0 + (wSum > 0 and (wRet / wSum) or 0))
    end
    return series
end

function H.buildView2Treemap(u)
    local secs = u.list
    local nSec = #secs
    local useRealm = (u.realmStats and u.realmStats.totalTracked >= 40)
    local sectorNodes = {}
    for i = 1, #C.SECTOR_ORDER do
        local sName = C.SECTOR_ORDER[i]
        local sm = C.SECTOR_META[sName]
        local mems, valSum, wChgSum = {}, 0, 0
        for j = 1, nSec do
            local s = secs[j]
            if s.sector == sName then
                local tileVal = max(1, s.marketTurnoverG or s.turnoverG)
                mems[#mems + 1] = { sec = s, value = tileVal }
                valSum = valSum + tileVal
                wChgSum = wChgSum + s.dayPct * tileVal
            end
        end
        local rs = useRealm and u.realmStats.sectors[sName] or nil
        local secTurn = (rs and rs.turnover > valSum) and rs.turnover or valSum
        local secWChg = (rs and rs.count > 0) and rs.wChg1d or (wChgSum / max(1, valSum))
        sectorNodes[i] = {
            name = sName, short = sm.short, color = sm.color,
            realmCount = (rs and rs.count) or #mems,
            value = max(1, secTurn), wChg = secWChg, members = mems,
        }
    end
    local secRects = H.squarify(sectorNodes, 0, 0, 1, 1)
    local tmSectors = {}
    for i = 1, #secRects do
        local sr = secRects[i]
        local sn = sr.item
        local tileRects = H.squarify(sn.members, 0, 0, 1, 1)
        local tiles = {}
        for j = 1, #tileRects do
            local tr = tileRects[j]
            local m = tr.item.sec
            tiles[j] = {
                sym = m.sym, itemID = m.itemID, name = m.name, sector = m.sector,
                displayLabel = m.displayLabel, subCategory = m.subCategory, equipSub = m.equipSub,
                last = m.lastPrice, chg1d = m.dayPct, turnover24h = m.marketTurnoverG or m.turnoverG,
                lots24h = m.lastVol, relVol = m.relVol, craftArbPct = m.craftArbPct,
                x = tr.x, y = tr.y, w = tr.w, h = tr.h,
                fillRgb = H.treemapColorForPct(m.dayPct),
            }
        end
        tmSectors[i] = {
            name = sn.name, short = sn.short, fullName = (C.SECTOR_META[sn.name] and C.SECTOR_META[sn.name].fullName) or sn.name,
            color = sn.color, realmCount = sn.realmCount or #tiles,
            value = sn.value, wChg = sn.wChg,
            x = sr.x, y = sr.y, w = sr.w, h = sr.h,
            tiles = tiles,
        }
    end
    return tmSectors
end

function H.buildView2RRG(u, showTickers)
    local dailyGrid = H.buildSharedTimeGrid(u, false)
    local hourlyGrid = H.buildSharedTimeGrid(u, true)
    local useReal, useHourly, grid = false, false, nil
    -- Prefer >= 7D Daily over 24H Hourly for smoother multi-day sector rotation
    if #dailyGrid >= 7 then
        useReal, useHourly, grid = true, false, dailyGrid
    elseif #hourlyGrid >= 8 then
        useReal, useHourly, grid = true, true, hourlyGrid
    elseif #dailyGrid >= 6 then
        useReal, useHourly, grid = true, false, dailyGrid
    end

    local secSeries = {}
    local nSectors = #C.SECTOR_ORDER
    local minLen = 1e9
    for i = 1, nSectors do
        local sName = C.SECTOR_ORDER[i]
        local ss = useReal and H.buildSectorSeriesOnGrid(u, sName, grid, useHourly)
            or H.buildFlagshipBasketSeries(u.list, sName, false)
        secSeries[i] = ss
        if #ss < minLen then minLen = #ss end
    end

    -- Equal-log-return geometric 8-sector benchmark (keeps RS-Ratio & RS-Momentum mutually consistent around 100)
    local benchSeries = {}
    if minLen >= 4 and minLen < 1e8 then
        benchSeries[1] = 100.0
        for t = 2, minLen do
            local sumLogRet, cntRet = 0, 0
            for i = 1, nSectors do
                local ss = secSeries[i]
                local p0, p1 = ss[t - 1], ss[t]
                if p0 and p0 > 0 and p1 and p1 > 0 then
                    sumLogRet = sumLogRet + log(p1 / p0)
                    cntRet = cntRet + 1
                end
            end
            local avgLogRet = (cntRet > 0) and (sumLogRet / cntRet) or 0
            benchSeries[t] = benchSeries[t - 1] * exp(avgLogRet)
        end
    else
        benchSeries = u.compSeries
    end

    local useRealm = (u.realmStats and u.realmStats.totalTracked >= 40)
    local rrgSectors = {}
    local regimeMap = { LEADING = {}, IMPROVING = {}, WEAKENING = {}, LAGGING = {} }
    for i = 1, nSectors do
        local sName = C.SECTOR_ORDER[i]
        local sm = C.SECTOR_META[sName]
        local pts = H.computeRRGTrail(secSeries[i], benchSeries, 6, 2)
        local dayChg = 0
        if useRealm and u.realmStats.sectors[sName] and u.realmStats.sectors[sName].count > 0 then
            dayChg = u.realmStats.sectors[sName].wChg1d or 0
        else
            local wC, wT = 0, 0
            for j = 1, #u.list do
                local m = u.list[j]
                if m.sector == sName then wC = wC + m.dayPct * max(1, m.turnoverG); wT = wT + max(1, m.turnoverG) end
            end
            dayChg = wC / max(1, wT)
        end
        local head = pts[#pts] or { x = 100, y = 100 }
        local startP = pts[1] or head
        local quad = H.getQuadrant(head.x, head.y)
        regimeMap[quad.name][#regimeMap[quad.name] + 1] = sm.short
        rrgSectors[i] = {
            id = sName:upper(), label = sName, short = sm.short, kind = "sector",
            sector = sName, color = sm.color, pts = pts, head = head,
            rsRatio = head.x, rsMom = head.y,
            dRS = head.x - startP.x, dMom = head.y - startP.y,
            quadrant = quad, dayChg = H.round(dayChg, 2),
        }
    end

    local rrgTickers = {}
    for i = 1, #C.RRG_KEY_TICKERS do
        local kt = C.RRG_KEY_TICKERS[i]
        local m = u.bySym[kt.sym]
        if m then
            local tSeries
            if useReal then
                tSeries = H.sampleSeriesOnGrid(useHourly and m.realByHour or m.realByDay, grid)
            else
                tSeries = m.prices65
            end
            if type(tSeries) == "table" and #tSeries >= 4 then
                local pts = H.computeRRGTrail(tSeries, benchSeries, 6, 2)
                local head = pts[#pts] or { x = 100, y = 100 }
                local startP = pts[1] or head
                rrgTickers[#rrgTickers + 1] = {
                    id = m.sym, label = m.sym, short = m.sym, kind = "ticker",
                    sector = m.sector, color = kt.color, pts = pts, head = head,
                    rsRatio = head.x, rsMom = head.y,
                    dRS = head.x - startP.x, dMom = head.y - startP.y,
                    quadrant = H.getQuadrant(head.x, head.y), dayChg = m.dayPct,
                }
            end
        end
    end

    local rrgEntities = {}
    for i = 1, #rrgSectors do rrgEntities[#rrgEntities + 1] = rrgSectors[i] end
    if showTickers then
        for i = 1, #rrgTickers do rrgEntities[#rrgEntities + 1] = rrgTickers[i] end
    end
    local maxDevX, maxDevY = 3.8, 3.8
    for i = 1, #rrgEntities do
        local pts = rrgEntities[i].pts
        for j = 1, #pts do
            maxDevX = max(maxDevX, abs(pts[j].x - 100) + 1.65)
            maxDevY = max(maxDevY, abs(pts[j].y - 100) + 1.55)
        end
    end
    local spanX = max(4, ceil(maxDevX / 2.0) * 2)
    local spanY = max(4, ceil(maxDevY / 2.0) * 2)
    local rrgTf = useReal and (useHourly and "24H" or format("%dD", #grid)) or "65D"
    local rrgTfLabel = useReal and (useHourly and format("%dH Hourly", #grid) or format("%dD Daily", #grid)) or "65D Anchored"
    return {
        showTickers = showTickers,
        timeframe = rrgTf,
        tfLabel = rrgTfLabel,
        spanX = spanX, spanY = spanY,
        minX = 100 - spanX, maxX = 100 + spanX,
        minY = 100 - spanY, maxY = 100 + spanY,
        sectors = rrgSectors,
        tickers = rrgTickers,
        entities = rrgEntities,
        regimeMap = regimeMap,
    }
end

function H.seriesToLogRets(series, winCap)
    local out = {}
    for i = 2, #series do
        local p0, p1 = series[i - 1], series[i]
        local r = (p0 and p0 > 0 and p1 and p1 > 0) and log(p1 / p0) or 0
        if winCap and winCap > 0 then r = H.clamp(r, -winCap, winCap) end
        out[i - 1] = r
    end
    return out
end

function H.buildView2Correlation(u, winDays, winLabel, corrMode)
    local hourlyGrid = H.buildSharedTimeGrid(u, true)
    local dailyGrid = H.buildSharedTimeGrid(u, false)

    -- Common valid date grid ONLY (ZERO leading zero-padding on SECTORS ALL / ITEMS ALL; exact PSD!)
    local useReal, useHourly, grid = false, false, nil
    if winLabel == "24H" and #hourlyGrid >= 4 then
        useReal, useHourly, grid = true, true, hourlyGrid
    elseif (winLabel == "7D" or winLabel == "ALL") and #dailyGrid >= 4 then
        useReal, useHourly = true, false
        if winLabel == "7D" and #dailyGrid > 8 then
            grid = {}
            for k = #dailyGrid - 7, #dailyGrid do grid[#grid + 1] = dailyGrid[k] end
        else
            grid = dailyGrid
        end
    elseif #hourlyGrid >= 4 then
        useReal, useHourly, grid = true, true, hourlyGrid
    elseif #dailyGrid >= 4 then
        useReal, useHourly, grid = true, false, dailyGrid
    end

    local allDupOf7d = (useReal and #dailyGrid <= 8) == true
    local annFactor = useHourly and sqrt(8760.0) * 100.0 or sqrt(365.0) * 100.0
    local volCap = useHourly and 0.20 or 0.35
    local corrTkrs, corrSeries, annVols, corrMeta = {}, {}, {}, {}
    local corrN = 8

    local function calcAnnVol(rets)
        local m = #rets
        if m < 2 then return 0 end
        local mean = 0
        for k = 1, m do mean = mean + rets[k] end
        mean = mean / m
        local vSum = 0
        for k = 1, m do local dd = rets[k] - mean; vSum = vSum + dd * dd end
        local av = sqrt(max(0, vSum / (m - 1))) * annFactor
        return H.round((av == av and av < 1e6) and av or 0, 1)
    end

    local clusterSplits = nil
    if corrMode == "sectors" then
        for i = 1, min(corrN, #C.SECTOR_ORDER) do
            local sName = C.SECTOR_ORDER[i]
            local sm = C.SECTOR_META[sName]
            local rets
            if useReal then
                rets = H.seriesToLogRets(H.buildSectorSeriesOnGrid(u, sName, grid, useHourly), volCap)
            else
                local base = H.buildFlagshipBasketSeries(u.list, sName, false)
                local allR = H.seriesToLogRets(base, volCap)
                rets = {}
                for k = max(1, #allR - winDays + 1), #allR do rets[#rets + 1] = allR[k] end
            end
            corrTkrs[i] = sm.short
            corrSeries[i] = rets
            annVols[i] = calcAnnVol(rets)
            corrMeta[i] = { sym = sm.short, sector = sName, fullName = sm.fullName, color = sm.color }
        end
        clusterSplits = { 2, 4, 6 }
    else
        local baseTkrs = C.CORR_TICKERS
        local keptIdxMap = {}
        for i = 1, #baseTkrs do
            local sym = baseTkrs[i]
            local m = u.bySym[sym]
            local rets
            if useReal then
                if m then
                    local pSer = H.sampleSeriesOnGrid(useHourly and m.realByHour or m.realByDay, grid)
                    rets = pSer and H.seriesToLogRets(pSer, volCap) or {}
                else
                    rets = {}
                end
            else
                local allR = (m and m.allLogRets) or {}
                rets = {}
                for k = max(1, #allR - winDays + 1), #allR do
                    rets[#rets + 1] = H.clamp(allR[k] or 0, -volCap, volCap)
                end
            end
            if #rets >= 2 then
                local ni = #corrTkrs + 1
                corrTkrs[ni] = sym
                corrSeries[ni] = rets
                annVols[ni] = calcAnnVol(rets)
                corrMeta[ni] = {
                    sym = (m and m.sym) or sym,
                    sector = (m and m.sector) or "Consumables",
                    color = (m and m.sectorColor) or { 0.5, 0.6, 0.7, 1.0 },
                }
                keptIdxMap[i] = ni
            end
        end
        corrN = #corrTkrs
        clusterSplits = {}
        local lastSplit = 0
        for si = 1, #C.CORR_CLUSTER_SPLITS do
            local origSplit = C.CORR_CLUSTER_SPLITS[si]
            local mapped = 0
            for oi = 1, origSplit do
                if keptIdxMap[oi] then mapped = keptIdxMap[oi] end
            end
            if mapped > lastSplit and mapped < corrN then
                clusterSplits[#clusterSplits + 1] = mapped
                lastSplit = mapped
            end
        end
    end

    local sampleT = 0
    for i = 1, corrN do
        local nR = (corrSeries[i] and #corrSeries[i]) or 0
        if nR > 0 and (sampleT == 0 or nR < sampleT) then
            sampleT = nR
        end
    end
    local shrinkFactor = (sampleT > 0 and sampleT < 2 * corrN) and (sampleT / (sampleT + 2.0)) or 1.0
    local corrMatrix, offDiag = {}, {}
    for i = 1, corrN do
        corrMatrix[i] = {}
        for j = 1, corrN do
            local r = (i == j) and 1.0 or (H.calcPearson(corrSeries[i], corrSeries[j]) * shrinkFactor)
            corrMatrix[i][j] = r
            if j > i then
                offDiag[#offDiag + 1] = { a = corrTkrs[i], b = corrTkrs[j], r = r }
            end
        end
    end

    local eigs = (corrN >= 1) and H.jacobiEigenvalues(corrMatrix) or {}
    local eigSum = 0
    for i = 1, #eigs do eigSum = eigSum + eigs[i] end
    local pc1VarPct = eigSum > 0 and ((eigs[1] / eigSum) * 100.0) or 0
    local entropy = 0
    for i = 1, #eigs do
        local p = eigs[i] / max(1e-9, eigSum)
        if p > 1e-9 then entropy = entropy - p * log(p) end
    end
    local effBets = (#eigs > 0) and exp(entropy) or 0

    local sumRho = 0
    for i = 1, #offDiag do sumRho = sumRho + offDiag[i].r end
    local avgRho = sumRho / max(1, #offDiag)

    local posPairs, negPairs = {}, {}
    for i = 1, #offDiag do posPairs[i] = offDiag[i]; negPairs[i] = offDiag[i] end
    tsort(posPairs, function(a, b) return a.r > b.r end)
    tsort(negPairs, function(a, b) return a.r < b.r end)
    local topPos = { posPairs[1], posPairs[2], posPairs[3] }
    local topNeg = { negPairs[1], negPairs[2], negPairs[3] }

    local topSecA = topPos[1] and ((corrMode == "sectors" and topPos[1].a) or (u.bySym[topPos[1].a] and u.bySym[topPos[1].a].sector)) or "Consumables"
    local topSecB = topPos[1] and ((corrMode == "sectors" and topPos[1].b) or (u.bySym[topPos[1].b] and u.bySym[topPos[1].b].sector)) or "Herbs"
    if corrMode == "sectors" and topPos[1] then
        for mi = 1, #corrMeta do
            if corrMeta[mi].sym == topPos[1].a then topSecA = corrMeta[mi].sector end
            if corrMeta[mi].sym == topPos[1].b then topSecB = corrMeta[mi].sector end
        end
    end
    local topCluster = (topSecA == topSecB) and topSecA or (topSecA .. " / " .. topSecB)

    return {
        mode = corrMode,
        windowDays = winDays,
        windowKey = winLabel,
        isHourly = useHourly == true,
        allDupOf7d = allDupOf7d,
        sampleReturns = sampleT,
        rankDeficient = (sampleT <= corrN),
        shrinkageApplied = (sampleT > 0 and sampleT < 2 * corrN),
        tickers = corrTkrs,
        tickerMeta = corrMeta,
        clusterSplits = clusterSplits,
        matrix = corrMatrix,
        annVols = annVols,
        eigenvalues = eigs,
        avgRho = avgRho,
        pc1VarPct = pc1VarPct,
        effBets = effBets,
        topPos = topPos,
        topNeg = topNeg,
        topClusterLabel = topCluster,
        riskSignalText = format("%s lead co-movement (%s-%s %+.2f); %s-%s (%.2f) is top hedge.",
            topCluster,
            topPos[1] and topPos[1].a or "TITAN", topPos[1] and topPos[1].b or "LOTUS", topPos[1] and topPos[1].r or 0,
            topNeg[1] and topNeg[1].a or "LOTUS", topNeg[1] and topNeg[1].b or "EEAR", topNeg[1] and topNeg[1].r or 0),
    }
end

function H.linearQuantile(sorted, q)
    local m = #sorted
    if m == 0 then return 0 end
    if m == 1 then return sorted[1] end
    local pos = 1.0 + (m - 1) * q
    local lo = floor(pos)
    local hi = min(m, lo + 1)
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - lo)
end

function M.BuildView2Snapshot(corrWinKey, showTickersInRRG, opts)
    opts = type(opts) == "table" and opts or {}
    local u = H.getUniverse(H.extractEconOpt(opts), opts.now)
    local winDays, winLabel = H.parseCorrWindow(corrWinKey)
    local showTickers = showTickersInRRG == true
    local corrMode = (tostring(opts.corrMode or "sectors"):lower() == "items") and "items" or "sectors"
    local cacheKey = format("%s|%s|%s", winLabel, showTickers and "1" or "0", corrMode)
    if CACHE.view2[cacheKey] then
        return CACHE.view2[cacheKey]
    end

    local secs = u.list
    local nSec = #secs
    local rs = u.realmStats
    local useRealm = (rs and rs.totalTracked >= 40)
    local hlWinDays = useRealm and 7 or (winLabel == "24H" and 1 or (winLabel == "7D" and 7 or max(7, (secs[1] and #secs[1].dailyReal) or 30)))
    local activeTechTf = (winLabel == "24H") and "1H" or "1D"
    local totalLots, sumRsi, sumChg, sumRvol, sumArb, arbCnt = 0, 0, 0, 0, 0, 0
    local coreAdv, coreDec, coreFlat, coreUpT, coreDnT, coreFlT, coreAbv20, coreAbv50 = 0, 0, 0, 0, 0, 0, 0, 0
    local newHighs, newLows, screenerRows = {}, {}, {}
    local chg1dVals, roiVals = {}, {}
    local sigCounts = { ALL = nSec, BUY = 0, NEUT = 0, SELL = 0, NODATA = 0, EVENT = 0 }

    for i = 1, nSec do
        local s = secs[i]
        local rowRsi = (activeTechTf == "1H" and s.rsi14Hourly) or s.rsi14
        totalLots = totalLots + s.lastVol
        sumRsi = sumRsi + rowRsi
        sumChg = sumChg + s.dayPct
        chg1dVals[#chg1dVals + 1] = s.dayPct
        sumRvol = sumRvol + s.relVol
        if s.craftIsLive and (not s.craftIsCooldown) and s.craftArbPct ~= nil then
            sumArb = sumArb + s.craftArbPct
            roiVals[#roiVals + 1] = s.craftArbPct
            arbCnt = arbCnt + 1
        end

        if s.dayPct > 0.5 then coreAdv = coreAdv + 1; coreUpT = coreUpT + s.turnoverG
        elseif s.dayPct < -0.5 then coreDec = coreDec + 1; coreDnT = coreDnT + s.turnoverG
        else coreFlat = coreFlat + 1; coreFlT = coreFlT + s.turnoverG end
        if s.aboveSma20 then coreAbv20 = coreAbv20 + 1 end
        if s.aboveSma50 then coreAbv50 = coreAbv50 + 1 end

        -- Real range stats aligned directly to hlWinDays with linear quartile interpolation
        local pSrc = (#s.dailyReal >= 2) and s.dailyReal or ((#s.hourlyReal >= 2) and s.hourlyReal or s.dailyFull)
        local pN = #pSrc
        local winBars
        if pSrc == s.hourlyReal then
            winBars = 24
        elseif hlWinDays <= 7 then
            winBars = 8
        else
            winBars = min(30, hlWinDays + 1)
        end
        local pStart = max(1, pN - winBars + 1)
        local lowW, highW, priorMin, priorMax = 1e18, -1e18, 1e18, -1e18
        local sliceW = {}
        for k = pStart, pN do
            local p = pSrc[k].close
            sliceW[#sliceW + 1] = p
            if p < lowW then lowW = p end
            if p > highW then highW = p end
            if k < pN then
                if p < priorMin then priorMin = p end
                if p > priorMax then priorMax = p end
            end
        end
        tsort(sliceW)
        local spanW = max(1e-4, highW - lowW)
        local rangePct = H.clamp(((s.lastPrice - lowW) / spanW) * 100.0, 0, 100)
        local q25Pct = H.clamp(((H.linearQuantile(sliceW, 0.25) - lowW) / spanW) * 100.0, 0, 100)
        local q75Pct = H.clamp(((H.linearQuantile(sliceW, 0.75) - lowW) / spanW) * 100.0, 0, 100)
        local sma20InRange = (s.marketAvg7d >= lowW and s.marketAvg7d <= highW)
        local sma20PosPct = H.clamp(((s.marketAvg7d - lowW) / spanW) * 100.0, 0, 100)
        local isNewHi = (pN >= 2 and s.lastPrice >= priorMax * 0.999 and s.dayPct > 0.5)
        local isNewLo = (pN >= 2 and s.lastPrice <= priorMin * 1.001 and s.dayPct < -0.5)
        if isNewHi then newHighs[#newHighs + 1] = { sym = s.sym, chg1d = s.dayPct } end
        if isNewLo then newLows[#newLows + 1] = { sym = s.sym, chg1d = s.dayPct } end

        -- Sync TECH column directly to pure technical rating for active window (0 click-through clashes!)
        local activeTech = (activeTechTf == "1H") and s.tech1H or s.tech1D
        local altTech = (activeTechTf == "1H") and s.tech1D or s.tech1H
        local verdictStr = (activeTech and activeTech.verdict) or "NO DATA"
        local rowCtx = H.buildVerdictContext(s, u.calendar, activeTech, altTech, nil)

        if verdictStr == "STRONG BUY" or verdictStr == "BUY" then
            sigCounts.BUY = sigCounts.BUY + 1
        elseif verdictStr == "STRONG SELL" or verdictStr == "SELL" then
            sigCounts.SELL = sigCounts.SELL + 1
        elseif verdictStr == "NO DATA" then
            sigCounts.NODATA = sigCounts.NODATA + 1
        else
            sigCounts.NEUT = sigCounts.NEUT + 1
        end
        if rowCtx.catalystBias and rowCtx.catalystBias ~= "NONE" then
            sigCounts.EVENT = sigCounts.EVENT + 1
        end

        screenerRows[i] = {
            sym = s.sym, itemID = s.itemID, name = s.name, icon = s.icon,
            displayLabel = s.displayLabel,
            sector = s.sector, sectorShort = s.sectorShort, sectorColor = s.sectorColor,
            last = s.lastPrice, chg1d = s.dayPct, relVol = s.relVol, relVolMode = s.relVolMode,
            sellThrough = s.sellThrough, sellThroughRaw = s.sellThroughRaw,
            sellThroughCapped = s.sellThroughCapped, isThinStock = s.isThinStock,
            rsi14 = rowRsi,
            sma20 = s.marketAvg7d, sma50 = s.histAvg30d,
            vsSma20 = s.vsMarketPct, vsMarketPct = s.vsMarketPct, vsSma50 = s.vsSma50,
            lowW = lowW, highW = highW, rangePct = rangePct, range30Pct = rangePct,
            sma20InRange = sma20InRange, sma20PosPct = sma20PosPct,
            q25Pct = q25Pct, q75Pct = q75Pct,
            isNewHigh = isNewHi, isNewLow = isNewLo,
            craftArbPct = s.craftArbPct, craftNetProfitG = s.craftNetProfitG,
            craftNetGold = s.craftNetGold, craftCdHours = s.craftCdHours,
            craftCooldownHrs = s.craftCooldownHrs, craftDisplayLabel = s.craftDisplayLabel,
            craftFormula = s.craftFormula, craftIsLive = s.craftIsLive,
            craftIsCooldown = s.craftIsCooldown, isCooldown = s.craftIsCooldown,
            vendorCapG = s.vendorCapG,
            flipBreakevenG = s.flipBreakevenG, dailySwingPct = s.dailySwingPct,
            setupTag = s.setupTag,
            signal = verdictStr,
            tech1H = s.tech1H, tech1D = s.tech1D,
            activeTech = activeTech, activeTechTf = activeTechTf,
            verdictCtx = rowCtx,
            turnover24h = s.turnoverG, lots24h = s.lastVol,
            dataMode = s.dataMode,
        }
    end
    tsort(chg1dVals)
    tsort(roiVals)
    local medianChg1d = (#chg1dVals > 0) and H.round(H.linearQuantile(chg1dVals, 0.5), 2) or 0
    local medianRoi = (#roiVals > 0) and H.round(H.linearQuantile(roiVals, 0.5), 2) or nil
    tsort(newHighs, function(a, b) return a.chg1d > b.chg1d end)
    tsort(newLows, function(a, b) return a.chg1d < b.chg1d end)
    tsort(screenerRows, function(a, b) return a.chg1d > b.chg1d end)

    -- Whole-realm breadth (100% real snapshot counts when loaded; flagship counts offline)
    local totalTracked = useRealm and rs.totalTracked or nSec
    local advCnt = useRealm and rs.advCount or coreAdv
    local flatCnt = useRealm and rs.flatCount or coreFlat
    local decCnt = useRealm and rs.decCount or coreDec
    local denom = max(1, advCnt + flatCnt + decCnt)
    local advPct = (advCnt / denom) * 100.0
    local decPct = (decCnt / denom) * 100.0
    local flatPct = max(0, 100.0 - advPct - decPct)
    local fgAdvPct = (advCnt + decCnt > 0) and ((advCnt / (advCnt + decCnt)) * 100.0) or 50.0

    local upTurn = useRealm and rs.upVol or coreUpT
    local dnTurn = useRealm and rs.downVol or coreDnT
    local flTurn = useRealm and rs.flatVol or coreFlT
    local totalTurn = max(1, upTurn + dnTurn + flTurn)
    local upVolPct = (upTurn / totalTurn) * 100.0
    local downVolPct = (dnTurn / totalTurn) * 100.0
    local flatVolPct = max(0, 100.0 - upVolPct - downVolPct)

    local hiCnt = useRealm and rs.newHighCount or #newHighs
    local loCnt = useRealm and rs.newLowCount or #newLows
    local above20 = useRealm and rs.aboveSma20 or coreAbv20
    local above50 = useRealm and rs.aboveSma50 or coreAbv50
    local pctSma20 = useRealm and ((above20 / max(1, rs.aboveSma20Base)) * 100.0) or ((coreAbv20 / max(1, nSec)) * 100.0)
    local pctSma50 = useRealm and ((above50 / max(1, rs.aboveSma50Base)) * 100.0) or ((coreAbv50 / max(1, nSec)) * 100.0)
    local avgRsi = sumRsi / max(1, nSec)

    -- Real Fear & Greed: 0.35 mood + 0.30 Adv/(Adv+Dec) + 0.15 14D rolling demand + 0.20 vixScore
    local ahVix = u.ahVix
    local ahVixDelta = H.round(ahVix - u.ahVixPrev, 2)
    local volRegime, volRegHex = H.vixRegimeInfo(ahVix)
    local vixScore = H.clamp(100.0 - ((ahVix - 10.0) / 30.0) * 100.0, 0, 100)
    local mAll = u.macroSegs and u.macroSegs.all or nil
    local fgScore, moodScore, demandScore, demandRatio
    if mAll and mAll.mood1000 ~= nil then
        moodScore = H.clamp(50.0 + mAll.mood1000 * 0.05, 0, 100)
        demandRatio = mAll.demandRatio or 0.25
        demandScore = (mAll.demandScore14d ~= nil) and mAll.demandScore14d or H.clamp(demandRatio * 100.0, 5, 95)
        fgScore = floor(H.clamp(0.35 * moodScore + 0.30 * fgAdvPct + 0.15 * demandScore + 0.20 * vixScore, 5, 95) + 0.5)
    else
        moodScore = fgAdvPct
        demandRatio = 0
        demandScore = pctSma20
        fgScore = floor(H.clamp(0.32 * fgAdvPct + 0.24 * pctSma20 + 0.22 * avgRsi + 0.22 * vixScore, 5, 95) + 0.5)
    end
    local fgLabel = fgScore >= 75 and "EXTREME GREED"
        or (fgScore >= 58 and "GREED"
        or (fgScore >= 42 and "NEUTRAL"
        or (fgScore >= 25 and "FEAR" or "EXTREME FEAR")))

    local tSer = u.totalTurnoverSeries
    local tN = #tSer
    local sum7, cnt7 = 0, 0
    for d = max(1, tN - 7), max(1, tN - 1) do sum7 = sum7 + (tSer[d] or 0); cnt7 = cnt7 + 1 end
    local avg7d = max(1, sum7 / max(1, cnt7))
    local bars12 = {}
    for d = max(1, tN - 11), tN do bars12[#bars12 + 1] = tSer[d] or 0 end

    local compN = #u.compSeries
    local compLast = u.compSeries[compN] or 1000.0
    local compPrev = u.compSeries[max(1, compN - 1)] or compLast
    local compChg1d = ((compLast - compPrev) / max(1e-6, compPrev)) * 100.0
    -- Ask-Only Breadth Card 3 calibration: real AH minBuyout floor sits structurally around 32-45% above 7D avg
    local maStatus
    if useRealm then
        maStatus = (pctSma20 > 45.0) and "BULLISH" or ((pctSma20 < 32.0) and "BEARISH" or "MIXED")
    else
        maStatus = (pctSma20 > 50 and pctSma50 > 50) and "BULLISH" or ((pctSma20 < 50 and pctSma50 < 50) and "BEARISH" or "MIXED")
    end
    local listedUnitsVal = useRealm and rs.totalListed or totalLots

    local snap = {
        econKey = u.econKey,
        meta = {
            realm = u.realm,
            econKey = u.econKey,
            region = u.region,
            utcOffset = u.utcOffset,
            ahNet = u.ahNet,
            ahCut = 1.0 - u.ahNet,
            liveFlagshipCount = u.liveFlagshipCount,
            serverTimeStr = u.serverTimeStr,
            sessionTag = u.sessionTag,
            statusBadge = u.statusBadge,
            dataMode = u.dataMode,
            realmItemsTracked = totalTracked,
            realmTurnover24h = totalTurn,
            sectorCount = #C.SECTOR_ORDER,
            leaderCount = nSec,
            windowDays = hlWinDays,
            windowKey = winLabel,
            activeTechTf = activeTechTf,
            ahx14Last = compLast,
            ahx14Chg1d = H.round(compChg1d, 2),
            ahVix = ahVix,
            ahVixDelta = ahVixDelta,
            volRegime = volRegime,
            volRegHex = volRegHex,
            vixRegime = volRegime,
            vixRegHex = volRegHex,
            upVolPct = H.round(upVolPct, 1),
            totalTurnover24h = totalTurn,
            listedUnits = listedUnitsVal,
            totalLots24h = listedUnitsVal,
        },
        breadth = {
            totalTracked = totalTracked,
            advCount = advCnt, decCount = decCnt, flatCount = flatCnt, totalCount = totalTracked,
            adv = advCnt, unch = flatCnt, dec = decCnt,
            advPct = H.round(advPct, 1), decPct = H.round(decPct, 1), flatPct = H.round(flatPct, 1), unchPct = H.round(flatPct, 1),
            advDecPct = H.round(fgAdvPct, 1),
            adRatio = advCnt / max(1, decCnt),
            upVolPct = H.round(upVolPct, 1), downVolPct = H.round(downVolPct, 1), flatVolPct = H.round(flatVolPct, 1),
            newHighs = newHighs, newLows = newLows,
            newHighCount = hiCnt, newLowCount = loCnt,
            highs30d = hiCnt, lows30d = loCnt,
            netBreakouts = hiCnt - loCnt, windowDays = hlWinDays,
            aboveSma20 = above20, pctAboveSma20 = H.round(pctSma20, 1),
            aboveSma50 = above50, pctAboveSma50 = H.round(pctSma50, 1),
            maLabel1 = "> 7D MKT AVG",
            maLabel2 = "> 30D HIST",
            maNormalRange = "Ask Floor Normal: 32-45%",
            maTrendStatus = maStatus,
            fearGreed = {
                score = fgScore, label = fgLabel, ahVix = ahVix, ahVixDelta = ahVixDelta,
                volRegime = volRegime, volRegHex = volRegHex, vixRegime = volRegime, vixRegHex = volRegHex,
                factors = {
                    moodScore = H.round(moodScore, 1), advPct = H.round(fgAdvPct, 1),
                    advDecPct = H.round(fgAdvPct, 1),
                    demandScore = H.round(demandScore, 1), demandRatio = H.round(demandRatio, 4),
                    pctSma20 = H.round(pctSma20, 1), avgRsi = H.round(avgRsi, 1), vixScore = H.round(vixScore, 1),
                },
            },
            turnover = {
                total24h = totalTurn, avg7d = avg7d,
                delta7dPct = ((totalTurn - avg7d) / avg7d) * 100.0,
                diff7dGold = totalTurn - avg7d,
                listedUnits = listedUnitsVal,
                totalLots24h = listedUnitsVal,
                bars12 = bars12,
            },
        },
        treemap = { sectors = H.buildView2Treemap(u) },
        rrg = H.buildView2RRG(u, showTickers),
        screener = {
            rows = screenerRows,
            signalCounts = sigCounts,
            activeTechTf = activeTechTf,
            medianChg1d = medianChg1d,
            medianRoi = medianRoi,
            summary = {
                avgChg1d = sumChg / max(1, nSec),
                medianChg1d = medianChg1d,
                avgRsi = avgRsi,
                avgRelVol = sumRvol / max(1, nSec),
                avgCraftArb = (arbCnt > 0) and (sumArb / arbCnt) or nil,
                medianRoi = medianRoi,
                liveCraftCount = arbCnt,
            },
        },
        correlation = H.buildView2Correlation(u, winDays, winLabel, corrMode),
    }
    CACHE.view2[cacheKey] = snap
    return snap
end

---------------------------------------------------------------------------------------------------
-- 8. Public Deep Dive Builder: TradingView Multi-Pane Technical Desk
---------------------------------------------------------------------------------------------------
function M.BuildDeepDiveSnapshot(tickerOrItemID, tfKey, opts)
    opts = type(opts) == "table" and opts or {}
    local u = H.getUniverse(H.extractEconOpt(opts), opts.now)
    local sec = H.resolveSecurity(u, tickerOrItemID or "TITAN")

    local effTf = tfKey
    if effTf == nil or effTf == "" then
        effTf = (#sec.hourlyReal >= 2) and "1H" or "4H"
    end
    local tf = C.DEEP_TF[effTf] or C.DEEP_TF["1H"]

    local cacheKey = format("%s|%s", tostring(sec.itemID), tf.key)
    if CACHE.deepDive[cacheKey] then
        return CACHE.deepDive[cacheKey]
    end

    local fullBars, warmup, vis, isReal, tfFallbackFrom = H.buildDeepDiveBars(sec, tf.key, u.now, u.utcOffset)
    local bars, ind = H.computeChartIndicators(fullBars, warmup, vis, true)

    local hiVal, loVal, hiIdx, loIdx = -1e18, 1e18, 1, 1
    for k = 1, vis do
        if bars[k].high > hiVal then hiVal = bars[k].high; hiIdx = k end
        if bars[k].low < loVal then loVal = bars[k].low; loIdx = k end
    end

    local floorG = max(0.0001, sec.vendorSellG or 0)
    local fbKey = tfFallbackFrom and ((type(sec.hourlyReal) == "table" and #sec.hourlyReal >= 2) and "1H" or "1D") or nil
    local effKey = fbKey or tf.key
    local isIntradayTf = (effKey == "15m" or effKey == "1H" or effKey == "4H")

    -- Decouple floor(vis/2): intraday uses PRIOR 24H H/L/C, daily uses PRIOR 7D H/L/C!
    local activeRefOverride = nil
    if isReal and sec.dataMode ~= "spot_only" then
        if isIntradayTf and type(sec.hourlyReal) == "table" and #sec.hourlyReal >= 2 then
            local hN = #sec.hourlyReal
            local hEnd = max(1, hN - 1)
            local hStart = max(1, hN - 24)
            activeRefOverride = H.calcPivotSet(sec.hourlyReal, hStart, hEnd, floorG)
        elseif type(sec.dailyReal) == "table" and #sec.dailyReal >= 2 then
            local dN = #sec.dailyReal
            local dEnd = max(1, dN - 1)
            local dStart = max(1, dN - 7)
            activeRefOverride = H.calcPivotSet(sec.dailyReal, dStart, dEnd, floorG)
        end
    end
    local sessionPivots = H.buildSteppedSessionPivots(fullBars, tf.pivLen, tf.activeLen, warmup, vis, floorG, activeRefOverride)
    local activePivots = sessionPivots[#sessionPivots] or H.calcPivotSet(fullBars, 1, #fullBars, floorG)
    local pivC = activePivots.classic
    local pivF = activePivots.fib
    local pivValid = activePivots.classicValid
    local lastC = (vis >= 1 and bars[vis] and bars[vis].close) or sec.lastPrice or 0
    local pivSpreadPct = (pivC.P and pivC.P > 0) and H.round(((pivC.R1 - pivC.S1) / pivC.P) * 100.0, 2) or 0
    local showR2 = lastC > pivC.R1
    local showS1 = (pivValid == nil) or (pivValid.S1 ~= false)
    local showS2 = lastC < pivC.S1 and ((pivValid == nil) or (pivValid.S2 ~= false))
    local dynRefLbl = isIntradayTf and "PRIOR 24H H/L/C" or "PRIOR 7D H/L/C"

    local pivRowsSpec = {
        { key = "R3", label = "R3",    kind = "R", plotted = false,  color = { 0.937, 0.325, 0.314, 1.0 } },
        { key = "R2", label = "R2",    kind = "R", plotted = showR2, color = { 1.000, 0.439, 0.263, 1.0 } },
        { key = "R1", label = "R1",    kind = "R", plotted = true,   color = { 0.937, 0.325, 0.314, 1.0 } },
        { key = "P",  label = "PIVOT", kind = "P", plotted = true,   color = { 0.965, 0.765, 0.263, 1.0 } },
        { key = "S1", label = "S1",    kind = "S", plotted = showS1, color = { 0.149, 0.651, 0.604, 1.0 } },
        { key = "S2", label = "S2",    kind = "S", plotted = showS2, color = { 0.149, 0.651, 0.604, 1.0 } },
        { key = "S3", label = "S3",    kind = "S", plotted = false,  color = { 0.149, 0.651, 0.604, 1.0 } },
    }
    local pivotRows = {}
    for i = 1, #pivRowsSpec do
        local r = pivRowsSpec[i]
        local cv, fv = pivC[r.key], pivF[r.key]
        local cvValid = (pivValid == nil) or (pivValid[r.key] ~= false)
        pivotRows[i] = {
            key = r.key, label = r.label, kind = r.kind,
            classic = cv, fib = fv,
            classicValid = cvValid, floorClamped = (not cvValid),
            distPct = lastC > 0 and (((cv - lastC) / lastC) * 100.0) or 0,
            netFlipPct = lastC > 0 and H.round((((cv * u.ahNet) - lastC) / lastC) * 100.0, 2) or 0,
            plotted = r.plotted and cvValid, color = r.color,
        }
    end

    local macdCrosses, macdLastCross = {}, nil
    if ind.macdIsWarmed then
        macdCrosses, macdLastCross = H.findMacdCrosses(ind.macd, ind.macdSig, max(2, 35 - warmup))
    end
    local rating = H.computeTechnicalRating(bars, ind, #fullBars)
    local orderBook = H.buildOrderBook(sec, u.econKey)
    local altTech = (effKey == "1D") and sec.tech1H or sec.tech1D
    rating.tfKey = effKey
    rating.altTfKey = altTech and altTech.tfKey or nil
    rating.altVerdict = altTech and altTech.verdict or nil
    rating.altScore = altTech and altTech.score or nil
    local verdictCtx = H.buildVerdictContext(sec, u.calendar, rating, altTech, orderBook)
    rating.tfDiverges = verdictCtx.tfDiverges

    -- Normalize partial leading/trailing 4H buckets to full 4H rate so flat-vol rvol == 1.00x
    local lastBar = bars[vis] or { volume = 1 }
    local lastVol = lastBar.volume or 1
    local lastVolMa = max(1, floor((ind.volMa20[vis] or lastVol) + 0.5))
    local volRvol, volPctVsMa
    if tf.key == "4H" and (not tfFallbackFrom) and isReal and vis >= 2 then
        local normSum, normCnt = 0, 0
        for k = max(1, vis - 20), vis - 1 do
            local bk = bars[k]
            local hc = max(1, bk.hoursCount or 4)
            normSum = normSum + (bk.volume * (4.0 / hc))
            normCnt = normCnt + 1
        end
        local lastRate = lastVol * (4.0 / max(1, lastBar.hoursCount or 4))
        local refMa = max(1, normCnt > 0 and (normSum / normCnt) or lastRate)
        volRvol = lastRate / refMa
        volPctVsMa = ((lastRate - refMa) / refMa) * 100.0
    elseif lastBar.isForming and (lastBar.hoursCount or 4) < 4 then
        local normVol = lastVol * (4.0 / max(1, lastBar.hoursCount))
        local refMa = max(1, (vis > 1 and ind.volMa20[vis - 1]) or lastVolMa)
        volRvol = normVol / refMa
        volPctVsMa = ((normVol - refMa) / refMa) * 100.0
    else
        volRvol = lastVol / lastVolMa
        volPctVsMa = ((lastVol - lastVolMa) / lastVolMa) * 100.0
    end

    local watchlist = {}
    for i = 1, #u.list do
        local s = u.list[i]
        watchlist[i] = {
            sym = s.sym, itemID = s.itemID, name = s.name, primary = s.primary,
            lastPrice = s.lastPrice, dayChg = s.dayChg, dayPct = s.dayPct,
        }
    end

    local tfLabel = (sec.dataMode == "spot_only") and "Live Spot Only"
        or (isReal and format("%d Bars | Real %s", vis, fbKey or tf.key)
        or format("%d Bars | %s", vis, tf.key))
    local pivotTableObj = {
        refLbl = dynRefLbl,
        spreadPct = pivSpreadPct,
        lastPrice = lastC,
        showR2 = showR2,
        showS1 = showS1,
        showS2 = showS2,
        classic = pivC,
        fib = pivF,
        rows = pivotRows,
        levels = pivotRows,
    }
    local snap = {
        econKey = u.econKey,
        meta = {
            realm = u.realm,
            econKey = u.econKey,
            region = u.region,
            utcOffset = u.utcOffset,
            ahNet = u.ahNet,
            ahCut = 1.0 - u.ahNet,
            calendarSubtitle = u.calendarSubtitle,
            serverTimeStr = u.serverTimeStr,
            sessionTag = u.sessionTag,
            statusBadge = u.statusBadge,
            dataMode = sec.dataMode,
            tfKey = tf.key,
            effTfKey = effKey,
            tfFallbackFrom = tfFallbackFrom,
            tfFallbackKey = fbKey,
            tfLabel = tfLabel,
            refLbl = dynRefLbl,
            countdown = nil,
            barCount = vis,
        },
        security = sec,
        calendar = u.calendar,
        verdictCtx = verdictCtx,
        watchlist = watchlist,
        bars = bars,
        ind = ind,
        overlays = {
            sma50Warmed = ind.sma50Warmed,
            ema50Warmed = ind.ema50Warmed,
            bbPeriod = ind.bbPeriod,
            vwapIsReal = ind.vwapIsReal,
            hasRealVarVol = ind.hasRealVarVol,
        },
        panes = {
            hasVarVol = ind.hasRealVarVol,
            price = {
                bars = bars, ema9 = ind.ema9, ema21 = ind.ema21, sma50 = ind.sma50,
                sma50Warmed = ind.sma50Warmed, ema50Warmed = ind.ema50Warmed,
                bbUpper = ind.bbUpper, bbMid = ind.bbMid, bbLower = ind.bbLower, bbPctB = ind.bbPctB,
                bbPeriod = ind.bbPeriod,
                vwap = ind.vwap, vwapIsReal = ind.vwapIsReal, hasRealVarVol = ind.hasRealVarVol,
                sessionPivots = sessionPivots, activePivots = activePivots,
                spreadPct = pivSpreadPct,
                showR2 = showR2, showS1 = showS1, showS2 = showS2,
                swingHigh = { idx = hiIdx, value = hiVal },
                swingLow = { idx = loIdx, value = loVal },
                countdown = nil,
            },
            volume = {
                bars = bars, volMa20 = ind.volMa20, lastVol = lastVol, lastVolMa = lastVolMa,
                hasVarVol = ind.hasRealVarVol,
                rvol = volRvol,
                volPctVsMa = volPctVsMa,
                isForming = lastBar.isForming == true,
                hoursCount = lastBar.hoursCount,
            },
            rsi = {
                rsi14 = ind.rsi14, rsiSma14 = ind.rsiSma14,
                isWarmed = (#fullBars >= 15),
                barsHave = #fullBars,
                lastRsi = ind.rsi14[vis] or 50, lastRsiSma = ind.rsiSma14[vis] or 50,
            },
            stoch = {
                stochK = ind.stochK, stochD = ind.stochD,
                isWarmed = (#fullBars >= 18),
                barsHave = #fullBars,
                lastK = ind.stochK[vis] or 50, lastD = ind.stochD[vis] or 50,
            },
            macd = {
                macd = ind.macd, signal = ind.macdSig, hist = ind.macdHist,
                isWarmed = ind.macdIsWarmed,
                barsHave = ind.macdBarsHave,
                barsNeed = 34,
                crosses = macdCrosses, lastCross = ind.macdIsWarmed and macdLastCross or nil,
                lastMacd = ind.macd[vis] or 0, lastSignal = ind.macdSig[vis] or 0, lastHist = ind.macdHist[vis] or 0,
            },
        },
        technicalRating = rating,
        pivotTable = pivotTableObj,
        pivots = pivotTableObj,
        orderBook = orderBook,
    }
    CACHE.deepDive[cacheKey] = snap
    return snap
end

---------------------------------------------------------------------------------------------------
-- 9. Search API & Cache Invalidation
---------------------------------------------------------------------------------------------------
function H.getSearchCatalog()
    local itemsTbl = (type(ns.ITEMS) == "table" and not H.isSecret(ns.ITEMS)) and ns.ITEMS or nil
    local namesTbl = (type(ns.ITEM_NAMES_BY_ID) == "table" and not H.isSecret(ns.ITEM_NAMES_BY_ID)) and ns.ITEM_NAMES_BY_ID or nil
    local sig = tostring(itemsTbl or "") .. "|" .. tostring(namesTbl or "")
    if CACHE.searchCatalog and CACHE.searchSig == sig then
        return CACHE.searchCatalog
    end
    local ids, names, lowers, sells = {}, {}, {}, {}
    local seen = {}
    local n = 0
    if itemsTbl then
        for id, rec in pairs(itemsTbl) do
            if type(rec) == "table" and type(rec.name) == "string" and rec.name ~= "" and not H.isSecret(rec.name) and not seen[id] then
                seen[id] = true
                n = n + 1
                ids[n] = id
                names[n] = rec.name
                lowers[n] = rec.name:lower()
                sells[n] = H.safeNum(rec.sell, 0) or 0
            end
        end
    end
    if namesTbl then
        for id, nm in pairs(namesTbl) do
            if type(nm) == "string" and nm ~= "" and not H.isSecret(nm) and not seen[id] then
                seen[id] = true
                n = n + 1
                ids[n] = id
                names[n] = nm
                lowers[n] = nm:lower()
                sells[n] = 0
            end
        end
    end
    local cat = { n = n, ids = ids, names = names, lowers = lowers, sells = sells }
    CACHE.searchCatalog = cat
    CACHE.searchSig = sig
    return cat
end

function M.SearchSecurities(query, limit, opts)
    opts = type(opts) == "table" and opts or {}
    local evalActive = H.beginEval()
    local u = H.getUniverse(H.extractEconOpt(opts), opts.now)
    local maxRes = max(1, min(30, floor(H.safeNum(limit, 12) or 12)))
    local q = type(query) == "string" and query:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    local qNum = H.posInt(q)

    local results, seen = {}, {}
    local function pushSec(sym, itemID, name, sector, lastPrice, dayPct, isFlag, dMode)
        if seen[itemID] then return end
        seen[itemID] = true
        results[#results + 1] = {
            sym = sym, itemID = itemID, name = name, icon = H.resolveItemIcon(itemID),
            sector = sector, lastPrice = lastPrice, dayPct = dayPct,
            isFlagship = isFlag, dataMode = dMode,
        }
    end

    -- 1. Flagships always searched first
    for i = 1, #u.list do
        local s = u.list[i]
        local hit = (q == "")
            or (qNum and s.itemID == qNum)
            or (s.sym:lower():find(q, 1, true) ~= nil)
            or (s.name:lower():find(q, 1, true) ~= nil)
            or (s.sector:lower():find(q, 1, true) ~= nil)
            or (s.sectorFull:lower():find(q, 1, true) ~= nil)
        if hit then
            pushSec(s.sym, s.itemID, s.name, s.sector, s.lastPrice, s.dayPct, true, s.dataMode)
            if #results >= maxRes then break end
        end
    end

    -- 2. Direct itemID lookup even if not in catalog
    if #results < maxRes and qNum and not seen[qNum] then
        local custom = H.resolveSecurity(u, qNum)
        if custom then
            pushSec(custom.sym, custom.itemID, custom.name, custom.sector, custom.lastPrice, custom.dayPct, false, custom.dataMode)
        end
    end

    -- 3. Cached pre-lowercased MerchantMaster item catalog lookup (ns.ITEMS / ns.ITEM_NAMES_BY_ID)
    if #results < maxRes and q ~= "" then
        local cat = H.getSearchCatalog()
        local ids, names, lowers, sells = cat.ids, cat.names, cat.lowers, cat.sells
        for i = 1, cat.n do
            local id = ids[i]
            if not seen[id] and lowers[i]:find(q, 1, true) ~= nil then
                local nm = names[i]
                local lp = H.getLivePriceSnapshot(id, u.econKey)
                local px = (lp and lp.priceGold) or ((sells[i] or 0) * 4.0 / 10000.0)
                if px <= 0 then px = 1.0 end
                pushSec(H.makeSyntheticTicker(nm, id), id, nm, H.inferSectorForItem(id), H.roundPrice(px), nil, false, lp and "live" or "anchored")
                if #results >= maxRes then break end
            end
        end
    end

    H.endEval(evalActive)
    return results
end

function M.GetSnapshotFreshnessMeta(opts)
    opts = type(opts) == "table" and opts or {}
    local econKey = H.resolveEconKey(H.extractEconOpt(opts))
    local now = H.nowSec(opts.now)
    local updatedAt = nil
    local itemCount = 0

    if ns.Pricing and type(ns.Pricing.GetSnapshotMeta) == "function" and econKey then
        local ok, sm = pcall(ns.Pricing.GetSnapshotMeta, econKey)
        if ok and type(sm) == "table" and not H.isSecret(sm) then
            local ts = H.safeNum(sm.updatedAt, nil)
            if ts and ts > 0 then updatedAt = floor(ts) end
            local cnt = H.safeNum(sm.itemCount, nil)
            if cnt and cnt > 0 then itemCount = floor(cnt) end
        end
    end

    if type(_G.MerchantMasterDB) == "table" and not H.isSecret(_G.MerchantMasterDB)
        and type(_G.MerchantMasterDB.ahPrices) == "table" and not H.isSecret(_G.MerchantMasterDB.ahPrices)
        and econKey then
        local bank = _G.MerchantMasterDB.ahPrices[econKey]
        if type(bank) == "table" and not H.isSecret(bank) then
            local ts = H.safeNum(bank._scannedAt, nil)
            if ts and ts > 0 and (not updatedAt or floor(ts) > updatedAt) then
                updatedAt = floor(ts)
            end
            if itemCount == 0 then
                local n = 0
                for k in pairs(bank) do
                    if type(k) == "number" or tonumber(k) then n = n + 1 end
                end
                itemCount = n
            end
        end
    end

    local cachedU = CACHE.universe
    if cachedU and cachedU.econKey == econKey and itemCount == 0
        and cachedU.realmStats and (cachedU.realmStats.totalTracked or 0) > 0 then
        itemCount = cachedU.realmStats.totalTracked
    end

    local dataMode = (updatedAt ~= nil or itemCount > 0) and "live" or "anchored"
    if cachedU and cachedU.econKey == econKey and cachedU.dataMode == "live" then
        dataMode = "live"
    end

    local ageSec = nil
    local ageStr = (dataMode == "live") and "Live" or "Anchored"
    if updatedAt and updatedAt > 0 then
        ageSec = max(0, floor(now - updatedAt))
        if ageSec < 90 then
            ageStr = "Live"
        elseif ageSec < 3600 then
            ageStr = format("%dm ago", floor(ageSec / 60))
        elseif ageSec < 86400 then
            ageStr = format("%dh ago", floor(ageSec / 3600))
        else
            ageStr = format("%dd ago", floor(ageSec / 86400))
        end
    end

    return {
        dataMode = dataMode,
        ageSec = ageSec,
        ageStr = ageStr,
        econKey = econKey,
        itemCount = itemCount,
        updatedAt = updatedAt,
        realm = H.resolveRealmName(),
    }
end

function M.GetFlagships(opts)
    opts = type(opts) == "table" and opts or {}
    local u = H.getUniverse(H.extractEconOpt(opts), opts.now)
    return u.list
end

function M.GetSecurityQuote(tickerOrItemID, opts)
    opts = type(opts) == "table" and opts or {}
    local u = H.getUniverse(H.extractEconOpt(opts), opts.now)
    return H.resolveSecurity(u, tickerOrItemID)
end

function M.Invalidate()
    H.clearUniverseCaches()
    H._cdMemo = {}
    H._cdMemoSig = nil
    CACHE.realmStats = nil
    CACHE.realmStatsSig = nil
    CACHE.searchCatalog = nil
    CACHE.searchSig = nil
    if CACHE.recipesByOut ~= nil and (CACHE.recipesRef ~= ns.RECIPES or CACHE.recipesLen ~= (type(ns.RECIPES) == "table" and #ns.RECIPES or 0)) then
        CACHE.recipesByOut = nil
        CACHE.recipesRef = nil
        CACHE.recipesLen = 0
    end
end
M.InvalidateCache = M.Invalidate

M._top20Helpers = {
    AH_NET = C.AH_NET,
    FOREVER_VENDOR_CAP_G = C.FOREVER_VENDOR_CAP_G,
    COOLDOWN_RECIPE_IDS = C.COOLDOWN_RECIPE_IDS,
    FLAGSHIP_BY_ID = C.FLAGSHIP_BY_ID,
    resolveEconKey = H.resolveEconKey,
    resolveAhNet = H.resolveAhNet,
    isNeutralEcon = H.isNeutralEcon,
    nowSec = H.nowSec,
    getUniverse = H.getUniverse,
    inferSectorForItem = H.inferSectorForItem,
    getLivePriceSnapshot = H.getLivePriceSnapshot,
    readRealHourlyHistory = H.readRealHourlyHistory,
    readRealDailyHistory = H.readRealDailyHistory,
    computeRealHourlyTech = H.computeRealHourlyTech,
    computeLiveRecipeCraft = H.computeLiveRecipeCraft,
    buildOrderBook = H.buildOrderBook,
    buildEconomicGuard = H.buildEconomicGuard,
    matchCalendarCatalyst = H.matchCalendarCatalyst,
    resolveVendorSellG = H.resolveVendorSellG,
    resolveItemName = H.resolveItemName,
    resolveItemIcon = H.resolveItemIcon,
    buildRaidCalendar = H.buildRaidCalendar,
    round = H.round,
    roundPrice = H.roundPrice,
    clamp = H.clamp,
    safeNum = H.safeNum,
    posInt = H.posInt,
    resolveRealmName = H.resolveRealmName,
    isSecret = H.isSecret,
    makeSyntheticTicker = H.makeSyntheticTicker,
    robustMean7d = H.robustMean7d,
    clampHourlyBarsHampel = H.clampHourlyBarsHampel,
    readDepthSummary = H.readDepthSummary,
    evalRecipeUnitCostG = H.evalRecipeUnitCostG,
}

return M
