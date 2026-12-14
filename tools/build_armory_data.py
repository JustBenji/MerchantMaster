"""Generate ArmoryData.lua (static Forever 1.60.1.71037 Armory & Spell-School DB).

Clean-room generator built strictly from WoW: Forever DB2 CSV exports (via
wago.tools cache) and MerchantMaster's Data_Recipes.lua. Zero third-party
dependencies; Python 3.9+ stdlib only.

Outputs chunked newline-delimited string tables in ArmoryData.lua that decode
lazily once in ns.ArmoryData.EnsureLoaded(), keeping Lua 5.1 constant counts low
and addon boot overhead < 1 ms.
"""

from __future__ import annotations

import argparse
from collections import defaultdict
import csv
import io
import json
import os
from pathlib import Path
import re
import sys
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple
import unicodedata
import urllib.error
import urllib.request

TOOLS_DIR = Path(__file__).resolve().parent
MM_ROOT = TOOLS_DIR.parent
if str(MM_ROOT) not in sys.path:
    sys.path.insert(0, str(MM_ROOT))

from tools.audit_catalog_blizzard import parse_data_recipes  # noqa: E402
from tools.build_de_catalog import INVENTORY_TYPE_TO_EQUIPLOC  # noqa: E402
from tools.enrich_cast_times import (  # noqa: E402
    DEFAULT_BUILD,
    WAGO_CSV_URL,
    default_cache_dir,
    fetch_or_load_csv,
)

DEFAULT_OUTPUT_PATH = MM_ROOT / "ArmoryData.lua"
USER_AGENT = "MerchantMaster-ArmoryDataBuilder/1.0"
CHUNK_SIZE = 150

# Non-stat / non-equipment inventory types excluded from Armory item catalog:
# 0=NonEquip, 4=Shirt, 18=Bag, 19=Tabard, 24=Ammo, 27=Quiver
EXCLUDED_INVENTORY_TYPES: Set[int] = {0, 4, 18, 19, 24, 27}

# RandPropPoints slot budget column index by WoW Enum.InventoryType
INVTYPE_TO_RPP_SLOT: Dict[int, int] = {
    1: 0,   # HEAD
    5: 0,   # CHEST
    7: 0,   # LEGS
    17: 0,  # 2HWEAPON
    20: 0,  # ROBE
    3: 1,   # SHOULDER
    6: 1,   # WAIST
    8: 1,   # FEET
    10: 1,  # HAND
    12: 1,  # TRINKET
    2: 2,   # NECK
    9: 2,   # WRIST
    11: 2,  # FINGER
    14: 2,  # SHIELD
    16: 2,  # CLOAK
    23: 2,  # HOLDABLE
    13: 3,  # WEAPON
    15: 3,  # RANGED
    21: 3,  # WEAPONMAINHAND
    22: 3,  # WEAPONOFFHAND
    26: 3,  # RANGEDRIGHT (Wand / Gun / Crossbow)
    25: 4,  # THROWN
    28: 4,  # RELIC
}

# WoW ITEM_MOD_* stat ID -> Armory stat key
# Note: 41 (healing) & 42 (spell damage) are normalized so sp += raw42 and
# heal += max(0, raw41 - raw42), matching ArmoryEngine's totalPower = sp + heal.
STAT_ID_TO_KEY: Dict[int, str] = {
    3: "agi",
    4: "str",
    5: "int",
    6: "spi",
    7: "sta",
    12: "def",
    13: "dodge",
    14: "parry",
    15: "block",
    31: "hit",
    32: "crit",
    36: "haste",
    37: "expertise",
    38: "ap",
    39: "rap",
    43: "mp5",
    45: "sp",
    47: "spPen",
    84: "holy",
    85: "fire",
    86: "nature",
    87: "frost",
    88: "shadow",
    89: "arcane",
    127: "undeadAp",
    128: "undeadAp",
    135: "undeadSp",
    136: "undeadSp",
}

STAT_KEY_ORDER: Tuple[str, ...] = (
    "sp",
    "shadow",
    "fire",
    "frost",
    "arcane",
    "nature",
    "holy",
    "heal",
    "int",
    "sta",
    "spi",
    "str",
    "agi",
    "hit",
    "crit",
    "haste",
    "expertise",
    "ap",
    "rap",
    "def",
    "dodge",
    "parry",
    "block",
    "mp5",
    "spPen",
    "undeadSp",
    "undeadAp",
    "dps",
    "wandDps",
)

# Verified Forever override for hotfixed craft item absent from ItemSparse DB2:
# 280309 Serrated Strap (Engineering 175 cloth waist, Q=2 ilvl=35, sibling of 280306-280308)
VERIFIED_SPARSE_OVERRIDES: Dict[int, Dict[str, Any]] = {
    280309: {
        "name": "Serrated Strap",
        "q": 2,
        "ilvl": 35,
        "reqLv": 30,
        "bop": 1,
        "allowClass": -1,
        "setID": 0,
        "profSkill": 202,
        "profReq": 175,
    },
}

# Tier 3 Naxxramas setID -> strict single-class bitmask (ItemSparse carries 32767/1535)
TIER3_SET_CLASS_MASK: Dict[int, int] = {
    523: 1,     # Warrior (Dreadnaught)
    528: 2,     # Paladin (Redemption)
    530: 4,     # Hunter (Cryptstalker)
    524: 8,     # Rogue (Bonescythe)
    525: 16,    # Priest (Vestments of Faith)
    527: 64,    # Shaman (The Earthshatterer)
    526: 128,   # Mage (Frostfire)
    529: 256,   # Warlock (Plagueheart)
    521: 1024,  # Druid (Dreamwalker)
}

# Atiesh class-specific quest turn-in staves (ItemSparse carries AllowableClass = -1)
ATIESH_CLASS_MASK: Dict[int, int] = {
    22589: 128,   # Mage
    22630: 256,   # Warlock
    22631: 16,    # Priest
    22632: 1024,  # Druid
}

# Forever crafted epic armor set prefix -> class bitmask
CRAFTED_SET_CLASS_MASK: Tuple[Tuple[str, int], ...] = (
    ("Demonheart ", 256),       # Warlock
    ("Manaflare ", 128),        # Mage
    ("of Conviction", 16),      # Priest
    ("Justice ", 2),            # Paladin
    ("of Glory", 1),            # Warrior
    ("Grovekeeper ", 1024),     # Druid
    ("Wildstalker ", 4),        # Hunter
    ("Grimstitch ", 8),         # Rogue
    ("Spiritcaller ", 64),      # Shaman
)

PROF_KEY_TO_SKILLLINE: Dict[str, int] = {
    "alchemy": 171,
    "blacksmithing": 164,
    "enchanting": 333,
    "engineering": 202,
    "leatherworking": 165,
    "tailoring": 197,
    "mining": 186,
    "cooking": 185,
    "firstaid": 129,
}

EXPLICIT_JUNK_ITEM_IDS: Set[int] = {12947, 24358, 20370}
CLASSIC_ERA_FALLBACK_BUILD = "1.15.9.70576"
CLASSIC_ERA_MAX_ID = 24999

# Forever Level 60 combat rating divisors (used when converting Aura % to rating)
RATING_PER_PCT = {
    "crit": 14,
    "hit": 10,
    "haste": 10,
    "dodge": 12,
    "parry": 15,
    "block": 5,
}


def _to_ascii(text: str) -> str:
    """Normalize text to strict printable ASCII safe for pipe-delimited chunks."""
    if not text:
        return ""
    s = (
        text.replace("\u2019", "'")
        .replace("\u2018", "'")
        .replace("\u201c", '"')
        .replace("\u201d", '"')
        .replace("\u2013", "-")
        .replace("\u2014", "-")
        .replace("\u2026", "...")
        .replace("\u00d7", "x")
        .replace("\u00b7", "-")
        .replace("\r", " ")
        .replace("\n", " ")
    )
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode("ascii")
    s = re.sub(r"\s+", " ", s).strip()
    return s


def _clean_field(text: str, forbid: str = "|") -> str:
    s = _to_ascii(text)
    for ch in forbid:
        s = s.replace(ch, "/")
    return s


def _safe_int(val: Any, default: int = 0) -> int:
    if val is None or val == "":
        return default
    try:
        return int(float(val))
    except (ValueError, TypeError):
        return default


def _safe_float(val: Any, default: float = 0.0) -> float:
    if val is None or val == "":
        return default
    try:
        return float(val)
    except (ValueError, TypeError):
        return default


def _parse_sell_price(row: Optional[Dict[str, str]]) -> Optional[int]:
    """Parse DB2 ItemSparse SellPrice: None if absent/blank, 0 if explicitly 0, >0 otherwise."""
    if not row:
        return None
    raw = row.get("SellPrice")
    if raw is None:
        return None
    s = str(raw).strip()
    if s == "":
        return None
    val = _safe_int(s, -1)
    if val < 0:
        return None
    return val


SELL_PRICE_BRACKETS: Tuple[str, ...] = (
    "1_19",
    "20_29",
    "30_39",
    "40_49",
    "50_59",
    "60",
)

SELL_PRICE_KINDS: Tuple[str, ...] = (
    "weapon_2h",
    "weapon_1h",
    "armor_heavy",
    "jewelry",
    "armor_std",
)


def _sell_price_bracket(req_lv: int, ilvl: int) -> str:
    eff_lv = req_lv if req_lv > 0 else max(1, ilvl - 5)
    if eff_lv <= 19:
        return "1_19"
    if eff_lv <= 29:
        return "20_29"
    if eff_lv <= 39:
        return "30_39"
    if eff_lv <= 49:
        return "40_49"
    if eff_lv <= 59:
        return "50_59"
    return "60"


def _sell_price_kind(cid: int, sub: int, inv: int) -> str:
    if inv == 17:  # INVTYPE_2HWEAPON
        return "weapon_2h"
    if cid == 2 or inv in (14, 23):  # other weapons + SHIELD + HOLDABLE
        return "weapon_1h"
    if cid == 4 and sub in (3, 4) and inv in (1, 5, 7, 20):  # Mail/Plate Head/Chest/Legs/Robe
        return "armor_heavy"
    if inv in (2, 11, 12):  # NECK, FINGER, TRINKET
        return "jewelry"
    return "armor_std"


def _int_median(values: List[int]) -> int:
    if not values:
        return 0
    s = sorted(values)
    n = len(s)
    mid = n // 2
    if n % 2 == 1:
        return int(s[mid])
    return int((s[mid - 1] + s[mid]) // 2)


def compute_sell_price_medians(
    armory_items: Dict[int, Dict[str, Any]],
) -> Dict[str, Dict[str, int]]:
    """Compute DB2 ItemSparse median vendor sell prices by [levelBracket][kind]."""
    boe_buckets: Dict[Tuple[str, str], List[int]] = defaultdict(list)
    all_buckets: Dict[Tuple[str, str], List[int]] = defaultdict(list)

    for it in armory_items.values():
        sp = it.get("sellPrice")
        if sp is None or sp <= 0:
            continue
        if it.get("q", 0) < 2:
            continue
        brk = _sell_price_bracket(it.get("reqLv", 0), it.get("ilvl", 0))
        kind = _sell_price_kind(it.get("cid", 0), it.get("sub", 0), it.get("inv", 0))
        key = (brk, kind)
        all_buckets[key].append(int(sp))
        if it.get("bop", 0) == 0:
            boe_buckets[key].append(int(sp))

    out: Dict[str, Dict[str, int]] = {}
    for brk in SELL_PRICE_BRACKETS:
        row: Dict[str, int] = {}
        for kind in SELL_PRICE_KINDS:
            vals = boe_buckets.get((brk, kind)) or all_buckets.get((brk, kind)) or []
            row[kind] = _int_median(vals)
        out[brk] = row

    # Backfill any empty cell (if DB2 lacks a bracket/kind) from adjacent brackets or armor_std
    for b_idx, brk in enumerate(SELL_PRICE_BRACKETS):
        for kind in SELL_PRICE_KINDS:
            if out[brk][kind] > 0:
                continue
            fallback = 0
            for delta in range(1, len(SELL_PRICE_BRACKETS)):
                for cand_idx in (b_idx - delta, b_idx + delta):
                    if 0 <= cand_idx < len(SELL_PRICE_BRACKETS):
                        v = out[SELL_PRICE_BRACKETS[cand_idx]][kind]
                        if v > 0:
                            fallback = v
                            break
                if fallback > 0:
                    break
            if fallback <= 0:
                fallback = out[brk].get("armor_std", 0) or 100
            out[brk][kind] = fallback

    return out


def _round_half_up(value: float) -> int:
    if value >= 0:
        return int(value + 0.5)
    return -int((-value) + 0.5)


def load_csv_table(
    table: str,
    build: str,
    cache_dir: Path,
    refresh: bool = False,
    offline: bool = False,
    optional: bool = False,
) -> Optional[str]:
    """Load DB2 CSV via enrich_cast_times.fetch_or_load_csv with Py3.9-safe write fallback."""
    safe_build = "".join(ch if (ch.isalnum() or ch in "._-") else "_" for ch in build)
    cache_file = cache_dir / f"{table}_{safe_build}.csv"
    if offline:
        if not cache_file.exists():
            if optional:
                return None
            raise FileNotFoundError(f"Offline mode: missing cached DB2 table {table} ({cache_file.name})")
        return cache_file.read_text(encoding="utf-8-sig")

    try:
        return fetch_or_load_csv(table, build, cache_dir, refresh=refresh)
    except TypeError:
        # Python 3.9 Path.write_text does not accept newline=""; write atomically directly.
        url = WAGO_CSV_URL.format(table=table, build=build)
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        try:
            with urllib.request.urlopen(req, timeout=60.0) as resp:
                raw_bytes = resp.read()
        except urllib.error.URLError as exc:
            if optional:
                return None
            raise RuntimeError(f"Failed to fetch {table} from wago.tools: {exc}") from exc
        text = raw_bytes.decode("utf-8-sig")
        cache_dir.mkdir(parents=True, exist_ok=True)
        tmp_file = cache_file.with_suffix(".csv.tmp")
        with open(tmp_file, "w", encoding="utf-8", newline="") as fh:
            fh.write(text)
        os.replace(tmp_file, cache_file)
        return text
    except RuntimeError:
        if optional:
            return None
        raise


def parse_csv_rows(csv_text: Optional[str]) -> List[Dict[str, str]]:
    if not csv_text:
        return []
    return list(csv.DictReader(io.StringIO(csv_text)))


def get_rpp_budget(
    rpp_map: Dict[int, Tuple[List[float], List[float], List[float]]],
    ilvl: int,
    quality: int,
    inv_type: int,
) -> float:
    entry = rpp_map.get(ilvl)
    if entry is None:
        return 0.0
    slot_idx = INVTYPE_TO_RPP_SLOT.get(inv_type, 2)
    good, sup, epic = entry
    if quality >= 4:
        return epic[slot_idx]
    if quality == 3:
        return sup[slot_idx]
    return good[slot_idx]


def apply_stat_pairs(pairs: Sequence[Tuple[int, int]], budget: float, out: Dict[str, Any]) -> None:
    """Apply (statID, pctEditor) pairs using RandPropPoints budget into stats dict."""
    raw_heal = 0
    raw_dmg = 0
    for stat_id, pct in pairs:
        if stat_id < 0 or pct == 0:
            continue
        val = _round_half_up(budget * pct / 10000.0)
        if val == 0:
            continue
        if stat_id == 41:
            raw_heal += val
        elif stat_id == 42:
            raw_dmg += val
        else:
            key = STAT_ID_TO_KEY.get(stat_id)
            if key:
                if key in ("undeadSp", "undeadAp"):
                    out[key] = max(out.get(key, 0), val)
                else:
                    out[key] = out.get(key, 0) + val

    if raw_dmg > 0:
        out["sp"] = out.get("sp", 0) + raw_dmg
    if raw_heal > 0:
        extra_heal = raw_heal - raw_dmg if raw_dmg > 0 else raw_heal
        if extra_heal > 0:
            out["heal"] = out.get("heal", 0) + extra_heal


def apply_direct_stat_pairs(pairs: Sequence[Tuple[int, int]], out: Dict[str, Any]) -> None:
    """Apply direct integer (statID, value) pairs (e.g., SpellItemEnchantment Effect=5)."""
    raw_heal = 0
    raw_dmg = 0
    for stat_id, val in pairs:
        if stat_id < 0 or val == 0:
            continue
        if stat_id == 41:
            raw_heal += val
        elif stat_id == 42:
            raw_dmg += val
        else:
            key = STAT_ID_TO_KEY.get(stat_id)
            if key:
                if key in ("undeadSp", "undeadAp"):
                    out[key] = max(out.get(key, 0), val)
                else:
                    out[key] = out.get(key, 0) + val

    if raw_dmg > 0:
        out["sp"] = out.get("sp", 0) + raw_dmg
    if raw_heal > 0:
        extra_heal = raw_heal - raw_dmg if raw_dmg > 0 else raw_heal
        if extra_heal > 0:
            out["heal"] = out.get("heal", 0) + extra_heal


def apply_spell_auras(
    spell_id: int,
    spell_effects_by_spell: Dict[int, List[Dict[str, str]]],
    out: Dict[str, Any],
) -> None:
    """Extract passive stat auras from SpellEffect rows for an equip/enchant spell."""
    effs = spell_effects_by_spell.get(spell_id)
    if not effs:
        return

    raw_sp_all = 0
    raw_heal = 0
    raw_ap = 0
    raw_rap = 0
    raw_crit_pct = 0
    raw_hit_pct = 0
    raw_haste_pct = 0
    school_dmg: Dict[str, int] = {}

    for row in effs:
        if _safe_int(row.get("Effect")) != 6:  # SPELL_EFFECT_APPLY_AURA
            continue
        aura = _safe_int(row.get("EffectAura"))
        misc0 = _safe_int(row.get("EffectMiscValue_0"))
        pts = _round_half_up(_safe_float(row.get("EffectBasePointsF")))
        if pts == 0:
            continue

        if aura == 29:  # MOD_STAT
            if misc0 == -1:
                for k in ("str", "agi", "sta", "int", "spi"):
                    out[k] = out.get(k, 0) + pts
            elif misc0 == 0:
                out["str"] = out.get("str", 0) + pts
            elif misc0 == 1:
                out["agi"] = out.get("agi", 0) + pts
            elif misc0 == 2:
                out["sta"] = out.get("sta", 0) + pts
            elif misc0 == 3:
                out["int"] = out.get("int", 0) + pts
            elif misc0 == 4:
                out["spi"] = out.get("spi", 0) + pts
        elif aura == 13:  # MOD_DAMAGE_DONE
            if (misc0 & 126) == 126:
                raw_sp_all = max(raw_sp_all, pts)
            else:
                if misc0 & 2:
                    school_dmg["holy"] = school_dmg.get("holy", 0) + pts
                if misc0 & 4:
                    school_dmg["fire"] = school_dmg.get("fire", 0) + pts
                if misc0 & 8:
                    school_dmg["nature"] = school_dmg.get("nature", 0) + pts
                if misc0 & 16:
                    school_dmg["frost"] = school_dmg.get("frost", 0) + pts
                if misc0 & 32:
                    school_dmg["shadow"] = school_dmg.get("shadow", 0) + pts
                if misc0 & 64:
                    school_dmg["arcane"] = school_dmg.get("arcane", 0) + pts
        elif aura == 135:  # MOD_HEALING_DONE
            raw_heal = max(raw_heal, pts)
        elif aura == 99:  # MOD_ATTACK_POWER
            raw_ap = max(raw_ap, pts)
        elif aura == 124:  # MOD_RANGED_ATTACK_POWER
            raw_rap = max(raw_rap, pts)
        elif aura == 85:  # MOD_POWER_REGEN (MP5)
            out["mp5"] = out.get("mp5", 0) + pts
        elif aura == 30 and misc0 == 95:  # MOD_SKILL Defense
            out["def"] = out.get("def", 0) + pts
        elif aura == 123 and (misc0 & 126):  # MOD_TARGET_RESISTANCE (Spell Pen)
            out["spPen"] = out.get("spPen", 0) + abs(pts)
        elif aura in (52, 57, 290):  # MOD_CRIT_PERCENT / MOD_SPELL_CRIT_CHANCE / MOD_RANGED_CRIT_CHANCE
            if pts > raw_crit_pct:
                raw_crit_pct = pts
        elif aura in (54, 55):  # MOD_HIT_CHANCE / MOD_SPELL_HIT_CHANCE (take max to avoid doubling)
            if pts > raw_hit_pct:
                raw_hit_pct = pts
        elif aura in (138, 319, 140, 342, 65):  # Melee / Ranged / Spell haste (take max to avoid doubling)
            if pts > raw_haste_pct:
                raw_haste_pct = pts
        elif aura == 49:  # MOD_DODGE_PERCENT
            out["dodge"] = out.get("dodge", 0) + pts * RATING_PER_PCT["dodge"]
        elif aura == 47:  # MOD_PARRY_PERCENT
            out["parry"] = out.get("parry", 0) + pts * RATING_PER_PCT["parry"]
        elif aura == 51:  # MOD_BLOCK_PERCENT
            out["block"] = out.get("block", 0) + pts * RATING_PER_PCT["block"]

    if raw_crit_pct > 0:
        out["crit"] = out.get("crit", 0) + raw_crit_pct * RATING_PER_PCT["crit"]
    if raw_hit_pct > 0:
        out["hit"] = out.get("hit", 0) + raw_hit_pct * RATING_PER_PCT["hit"]
    if raw_haste_pct > 0:
        out["haste"] = out.get("haste", 0) + raw_haste_pct * RATING_PER_PCT["haste"]

    if raw_sp_all > 0:
        out["sp"] = out.get("sp", 0) + raw_sp_all
    if raw_heal > 0:
        extra_heal = raw_heal - raw_sp_all if raw_sp_all > 0 else raw_heal
        if extra_heal > 0:
            out["heal"] = out.get("heal", 0) + extra_heal
    for sk, sv in school_dmg.items():
        if sv > 0:
            out[sk] = out.get(sk, 0) + sv
    # Avoid double-counting ap into rap (ArmoryEngine ranged uses rap + ap + 2*agi)
    if raw_ap > 0:
        out["ap"] = out.get("ap", 0) + raw_ap
        if raw_rap > raw_ap:
            out["rap"] = out.get("rap", 0) + (raw_rap - raw_ap)
    elif raw_rap > 0:
        out["rap"] = out.get("rap", 0) + raw_rap


def format_stats_str(stats: Dict[str, Any]) -> str:
    parts: List[str] = []
    for k in STAT_KEY_ORDER:
        v = stats.get(k)
        if not v:
            continue
        if k in ("dps", "wandDps"):
            parts.append(f"{k}={v:.1f}")
        else:
            iv = int(v)
            if iv != 0:
                parts.append(f"{k}={iv}")
    return ",".join(parts)


def format_spell_desc(
    spell_id: int,
    raw_desc: str,
    spell_effects_by_spell: Dict[int, List[Dict[str, str]]],
    spell_duration_ms_by_spell: Optional[Dict[int, int]] = None,
) -> str:
    """Resolve simple WoW spell description tokens ($s1, $m1, $d, ${$s1}.1, $/1000;s1)."""
    if not raw_desc:
        return ""

    def get_pts(target_sid: int, idx1: int) -> Optional[float]:
        for e in spell_effects_by_spell.get(target_sid, []):
            if _safe_int(e.get("EffectIndex")) == idx1 - 1:
                return _safe_float(e.get("EffectBasePointsF"))
        return None

    def fmt_num(val: float) -> str:
        if abs(val - round(val)) < 1e-6:
            return str(int(round(val)))
        return f"{val:.1f}"

    def fmt_dur(ms: int) -> str:
        if ms <= 0:
            return ""
        sec = ms / 1000.0
        if sec >= 60.0 and abs(sec % 60.0) < 1e-6:
            return f"{int(round(sec / 60.0))} min"
        return f"{fmt_num(sec)} sec"

    text = raw_desc

    # ${$s1}.1 or ${$m1/-1000}
    def repl_brace(m: re.Match) -> str:
        expr = m.group(1)
        m_div = re.match(r"^\$(?:(\d+))?[sSmM](\d+)\s*/\s*(-?\d+(?:\.\d+)?)$", expr)
        if m_div:
            tsid = int(m_div.group(1)) if m_div.group(1) else spell_id
            pts = get_pts(tsid, int(m_div.group(2)))
            div = float(m_div.group(3))
            if pts is not None and div != 0:
                return fmt_num(pts / div)
        m_simple = re.match(r"^\$(?:(\d+))?[sSmM](\d+)$", expr)
        if m_simple:
            tsid = int(m_simple.group(1)) if m_simple.group(1) else spell_id
            pts = get_pts(tsid, int(m_simple.group(2)))
            if pts is not None:
                return fmt_num(abs(pts))
        return ""

    text = re.sub(r"\$\{([^}]+)\}(?:\.\d+)?", repl_brace, text)

    # $/1000;s1 or $/10;S1
    def repl_div(m: re.Match) -> str:
        div = float(m.group(1))
        tsid = int(m.group(2)) if m.group(2) else spell_id
        pts = get_pts(tsid, int(m.group(3)))
        if pts is not None and div != 0:
            return fmt_num(abs(pts / div))
        return ""

    text = re.sub(r"\$/(\d+);(?:(\d+))?[sSmM](\d+)", repl_div, text)

    # $12345s1 or $s1 / $m1 / $S1
    def repl_var(m: re.Match) -> str:
        tsid = int(m.group(1)) if m.group(1) else spell_id
        pts = get_pts(tsid, int(m.group(2)))
        if pts is not None:
            return fmt_num(abs(pts))
        return ""

    text = re.sub(r"\$(?:(\d+))?[sSmM](\d+)", repl_var, text)

    # $d / $d1 / $20007d duration tokens
    if spell_duration_ms_by_spell:
        def repl_dur(m: re.Match) -> str:
            tsid = int(m.group(1)) if m.group(1) else spell_id
            ms = spell_duration_ms_by_spell.get(tsid, 0)
            return fmt_dur(ms)

        text = re.sub(r"\$(?:(\d+))?[dD]\d*", repl_dur, text)

    # Clean leftover unresolved tokens ($h, $d, $proccooldown, etc.)
    text = re.sub(r"\$[0-9A-Za-z_]+", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    return _clean_field(text, "|~^")


def format_enchant_text(
    er: Dict[str, str],
    spell_effects_by_spell: Optional[Dict[int, List[Dict[str, str]]]] = None,
) -> str:
    """Resolve $k1/$k2/$k3 and $spellIDM1/$s1 placeholders in SpellItemEnchantment.Name_lang."""
    name = er.get("Name_lang") or ""
    for i in range(3):
        pts = _safe_int(er.get(f"EffectPointsMin_{i}"))
        name = name.replace(f"$k{i + 1}", str(pts))
        name = name.replace(f"$K{i + 1}", str(pts))
    if "$" in name and spell_effects_by_spell is not None:
        return format_spell_desc(0, name, spell_effects_by_spell)
    return _clean_field(name, "|")


def build_armory_data(
    build: str = DEFAULT_BUILD,
    output_path: Path = DEFAULT_OUTPUT_PATH,
    cache_dir: Optional[Path] = None,
    offline: bool = False,
    refresh: bool = False,
    write: bool = True,
) -> Dict[str, Any]:
    cdir = cache_dir or default_cache_dir()

    # Load required DB2 tables
    rpp_rows = parse_csv_rows(load_csv_table("RandPropPoints", build, cdir, refresh=refresh, offline=offline))
    x_bt_rows = parse_csv_rows(load_csv_table("ItemXBonusTree", build, cdir, refresh=refresh, offline=offline))
    bt_node_rows = parse_csv_rows(load_csv_table("ItemBonusTreeNode", build, cdir, refresh=refresh, offline=offline))
    bonus_rows = parse_csv_rows(load_csv_table("ItemBonus", build, cdir, refresh=refresh, offline=offline))
    name_desc_rows = parse_csv_rows(load_csv_table("ItemNameDescription", build, cdir, refresh=refresh, offline=offline))

    item_rows = parse_csv_rows(load_csv_table("Item", build, cdir, refresh=refresh, offline=offline))
    sparse_rows = parse_csv_rows(load_csv_table("ItemSparse", build, cdir, refresh=refresh, offline=offline))
    set_rows = parse_csv_rows(load_csv_table("ItemSet", build, cdir, refresh=refresh, offline=offline))
    set_spell_rows = parse_csv_rows(load_csv_table("ItemSetSpell", build, cdir, refresh=refresh, offline=offline))

    ench_rows = parse_csv_rows(load_csv_table("SpellItemEnchantment", build, cdir, refresh=refresh, offline=offline))
    spell_eff_rows = parse_csv_rows(load_csv_table("SpellEffect", build, cdir, refresh=refresh, offline=offline))
    spell_eq_rows = parse_csv_rows(load_csv_table("SpellEquippedItems", build, cdir, refresh=refresh, offline=offline))
    spell_name_rows = parse_csv_rows(load_csv_table("SpellName", build, cdir, refresh=refresh, offline=offline))
    spell_rows = parse_csv_rows(load_csv_table("Spell", build, cdir, refresh=refresh, offline=offline))
    spell_misc_rows = parse_csv_rows(load_csv_table("SpellMisc", build, cdir, refresh=refresh, offline=offline, optional=True))
    spell_dur_rows = parse_csv_rows(load_csv_table("SpellDuration", build, cdir, refresh=refresh, offline=offline, optional=True))
    sla_rows = parse_csv_rows(load_csv_table("SkillLineAbility", build, cdir, refresh=refresh, offline=offline, optional=True))

    item_x_eff_rows = parse_csv_rows(load_csv_table("ItemXItemEffect", build, cdir, refresh=refresh, offline=offline, optional=True))
    item_eff_rows = parse_csv_rows(load_csv_table("ItemEffect", build, cdir, refresh=refresh, offline=offline, optional=True))

    # Official Classic Era (1.15.9.70576) fallback DB2 tables for untouched Classic items (ID < 25,000)
    # omitted from Forever's sparse export; optional on disk for offline checks once cached.
    era_sparse_rows = parse_csv_rows(
        load_csv_table("ItemSparse", CLASSIC_ERA_FALLBACK_BUILD, cdir, refresh=refresh, offline=offline, optional=True)
    )
    era_eff_rows = parse_csv_rows(
        load_csv_table("ItemEffect", CLASSIC_ERA_FALLBACK_BUILD, cdir, refresh=refresh, offline=offline, optional=True)
    )

    # Optional weapon DPS & stat scaling tables (graceful fallback if offline & uncached)
    dmg_1h_rows = parse_csv_rows(load_csv_table("ItemDamageOneHand", build, cdir, refresh=refresh, offline=offline, optional=True))
    dmg_1hc_rows = parse_csv_rows(load_csv_table("ItemDamageOneHandCaster", build, cdir, refresh=refresh, offline=offline, optional=True))
    dmg_2h_rows = parse_csv_rows(load_csv_table("ItemDamageTwoHand", build, cdir, refresh=refresh, offline=offline, optional=True))
    dmg_2hc_rows = parse_csv_rows(load_csv_table("ItemDamageTwoHandCaster", build, cdir, refresh=refresh, offline=offline, optional=True))
    dmg_ranged_rows = parse_csv_rows(load_csv_table("ItemDamageRanged", build, cdir, refresh=refresh, offline=offline, optional=True))
    dmg_thrown_rows = parse_csv_rows(load_csv_table("ItemDamageThrown", build, cdir, refresh=refresh, offline=offline, optional=True))
    dmg_wand_rows = parse_csv_rows(load_csv_table("ItemDamageWand", build, cdir, refresh=refresh, offline=offline, optional=True))
    # Load ExpectedStat / ExpectedStatMod so cache stays populated alongside RandPropPoints
    load_csv_table("ExpectedStat", build, cdir, refresh=refresh, offline=offline, optional=True)
    load_csv_table("ExpectedStatMod", build, cdir, refresh=refresh, offline=offline, optional=True)

    wh_missing_path = cdir / "wowhead_missing_items.json"
    wh_missing_items: Dict[str, Dict[str, Any]] = {}
    if wh_missing_path.exists():
        wh_missing_items = json.loads(wh_missing_path.read_text(encoding="utf-8"))

    # Parse Data_Recipes.lua for crafted suffix pools, missing crafts & enchant recipes
    catalog = parse_data_recipes(MM_ROOT / "Data_Recipes.lua")

    # Index RandPropPoints
    rpp_map: Dict[int, Tuple[List[float], List[float], List[float]]] = {}
    for row in rpp_rows:
        ilvl = _safe_int(row.get("ID"))
        if ilvl <= 0:
            continue
        good = [_safe_float(row.get(f"GoodF_{i}") or row.get(f"Good_{i}")) for i in range(5)]
        sup = [_safe_float(row.get(f"SuperiorF_{i}") or row.get(f"Superior_{i}")) for i in range(5)]
        epic = [_safe_float(row.get(f"EpicF_{i}") or row.get(f"Epic_{i}")) for i in range(5)]
        rpp_map[ilvl] = (good, sup, epic)

    # Index weapon DPS tables by (ilvl, quality)
    def index_dmg_table(rows: List[Dict[str, str]]) -> Dict[int, List[float]]:
        out: Dict[int, List[float]] = {}
        for row in rows:
            ilvl = _safe_int(row.get("ItemLevel") or row.get("ID"))
            if ilvl > 0:
                out[ilvl] = [_safe_float(row.get(f"Quality_{q}")) for q in range(7)]
        return out

    dps_1h = index_dmg_table(dmg_1h_rows)
    dps_1hc = index_dmg_table(dmg_1hc_rows)
    dps_2h = index_dmg_table(dmg_2h_rows)
    dps_2hc = index_dmg_table(dmg_2hc_rows)
    dps_ranged = index_dmg_table(dmg_ranged_rows)
    dps_thrown = index_dmg_table(dmg_thrown_rows)
    dps_wand = index_dmg_table(dmg_wand_rows)

    # Index SpellEffect / Spell / SpellName / SpellDuration / SkillLineAbility / SpellEquippedItems / ItemEffect
    spell_effects_by_spell: Dict[int, List[Dict[str, str]]] = defaultdict(list)
    for row in spell_eff_rows:
        sid = _safe_int(row.get("SpellID"))
        if sid > 0:
            spell_effects_by_spell[sid].append(row)

    spell_desc_map: Dict[int, str] = {
        _safe_int(r.get("ID")): (r.get("Description_lang") or "") for r in spell_rows
    }
    spell_name_map: Dict[int, str] = {
        _safe_int(r.get("ID")): (r.get("Name_lang") or "") for r in spell_name_rows
    }
    dur_ms_by_id: Dict[int, int] = {
        _safe_int(r.get("ID")): _safe_int(r.get("Duration")) for r in spell_dur_rows if _safe_int(r.get("ID")) > 0
    }
    spell_duration_ms_by_spell: Dict[int, int] = {}
    for r in spell_misc_rows:
        sid = _safe_int(r.get("SpellID"))
        did = _safe_int(r.get("DurationIndex"))
        if sid > 0 and did > 0 and did in dur_ms_by_id:
            if sid not in spell_duration_ms_by_spell or _safe_int(r.get("DifficultyID")) == 0:
                spell_duration_ms_by_spell[sid] = dur_ms_by_id[did]

    sla_ench_by_spell: Dict[int, int] = {}
    for r in sla_rows:
        if _safe_int(r.get("SkillLine")) == 333:
            spid = _safe_int(r.get("Spell"))
            if spid > 0:
                min_sk = _safe_int(r.get("MinSkillLineRank"), 1)
                triv_lo = _safe_int(r.get("TrivialSkillLineRankLow"))
                req_sk = min(300, max(min_sk, triv_lo)) if triv_lo > 0 else min_sk
                sla_ench_by_spell[spid] = req_sk
    spell_eq_map: Dict[int, Dict[str, str]] = {
        _safe_int(r.get("SpellID")): r for r in spell_eq_rows
    }
    ench_map: Dict[int, Dict[str, str]] = {
        _safe_int(r.get("ID")): r for r in ench_rows
    }
    item_x_eff_map: Dict[int, List[int]] = defaultdict(list)
    for r in item_x_eff_rows:
        iid = _safe_int(r.get("ItemID"))
        eid = _safe_int(r.get("ItemEffectID"))
        if iid > 0 and eid > 0:
            item_x_eff_map[iid].append(eid)
    item_eff_map: Dict[int, Dict[str, str]] = {
        _safe_int(r.get("ID")): r for r in item_eff_rows
    }
    sparse_era_db2: Dict[int, Dict[str, str]] = {
        _safe_int(r.get("ID")): r for r in era_sparse_rows if _safe_int(r.get("ID")) > 0
    }
    eff_era_by_item: Dict[int, List[Dict[str, str]]] = defaultdict(list)
    for r in era_eff_rows:
        pid = _safe_int(r.get("ParentItemID"))
        if pid > 0:
            eff_era_by_item[pid].append(r)

    # Index ItemNameDescription & ItemBonus
    name_desc_map: Dict[int, str] = {
        _safe_int(r.get("ID")): _clean_field(r.get("Description_lang") or "", "|")
        for r in name_desc_rows
    }

    bonus_by_list: Dict[int, List[Dict[str, str]]] = defaultdict(list)
    for r in bonus_rows:
        bl_id = _safe_int(r.get("ParentItemBonusListID"))
        if bl_id > 0:
            bonus_by_list[bl_id].append(r)

    bl_to_suffix: Dict[int, int] = {}
    bl_to_stat_pairs: Dict[int, List[Tuple[int, int]]] = {}
    suffix_to_bls: Dict[int, List[int]] = defaultdict(list)

    for bl_id in sorted(bonus_by_list):
        suf_id: Optional[int] = None
        stat_pairs: List[Tuple[int, int]] = []
        for b in bonus_by_list[bl_id]:
            btype = _safe_int(b.get("Type"))
            if btype == 5:
                suf_id = _safe_int(b.get("Value_0"))
            elif btype == 2:
                stat_pairs.append((_safe_int(b.get("Value_0")), _safe_int(b.get("Value_1"))))
        if suf_id is not None and suf_id > 0:
            bl_to_suffix[bl_id] = suf_id
            bl_to_stat_pairs[bl_id] = stat_pairs
            suffix_to_bls[suf_id].append(bl_id)

    # Index ItemBonusTree
    x_bt_map: Dict[int, List[int]] = defaultdict(list)
    for r in x_bt_rows:
        iid = _safe_int(r.get("ItemID"))
        tid = _safe_int(r.get("ItemBonusTreeID"))
        if iid > 0 and tid > 0:
            x_bt_map[iid].append(tid)

    bt_node_map: Dict[int, List[Dict[str, str]]] = defaultdict(list)
    for r in bt_node_rows:
        pid = _safe_int(r.get("ParentItemBonusTreeID"))
        if pid > 0:
            bt_node_map[pid].append(r)

    def resolve_item_suffix_bonus_lists(item_id: int) -> List[int]:
        trees = x_bt_map.get(item_id)
        if not trees:
            return []
        visited_trees: Set[int] = set()
        seen_bls: Set[int] = set()
        out_bls: List[int] = []
        stack = list(trees)
        while stack:
            tid = stack.pop()
            if tid in visited_trees:
                continue
            visited_trees.add(tid)
            for node in bt_node_map.get(tid, []):
                ct = _safe_int(node.get("ChildItemBonusTreeID"))
                cl = _safe_int(node.get("ChildItemBonusListID"))
                if ct > 0:
                    stack.append(ct)
                if cl > 0 and cl in bl_to_suffix and cl not in seen_bls:
                    seen_bls.add(cl)
                    out_bls.append(cl)
        # Sort deterministically by (suffixID, bonusListID)
        out_bls.sort(key=lambda b: (bl_to_suffix[b], b))
        return out_bls

    # Index Item & ItemSparse
    items_db2: Dict[int, Dict[str, str]] = {
        _safe_int(r.get("ID")): r for r in item_rows if _safe_int(r.get("ID")) > 0
    }
    sparse_db2: Dict[int, Dict[str, str]] = {
        _safe_int(r.get("ID")): r for r in sparse_rows if _safe_int(r.get("ID")) > 0
    }

    junk_test_re = re.compile(r"\bTEST(ING)?\b")
    junk_tier_re = re.compile(r"^(77|90) (EPIC|GREEN|BLUE)\b")

    def is_junk_name(name: str) -> bool:
        if not name:
            return True
        up = name.upper()
        return (
            up.startswith("QA")
            or "QATEST" in up
            or "[PH]" in up
            or "[DNT]" in up
            or "ZZOLD" in up
            or "(OLD)" in up
            or "DEPRECATED" in up
            or "DEBUG" in up
            or up.startswith("MONSTER -")
            or up.startswith("MONSTER_")
            or up.startswith("MONSTER ")
            or bool(junk_test_re.search(up))
            or bool(junk_tier_re.match(up))
        )

    def extract_item_use_text(item_id: int) -> str:
        for ie_id in item_x_eff_map.get(item_id, []):
            ie = item_eff_map.get(ie_id)
            if ie and _safe_int(ie.get("TriggerType")) == 0:  # ON_USE
                sid = _safe_int(ie.get("SpellID"))
                if sid > 0:
                    desc = format_spell_desc(
                        sid, spell_desc_map.get(sid, ""), spell_effects_by_spell, spell_duration_ms_by_spell
                    )
                    if desc:
                        return desc if desc.lower().startswith("use:") else f"Use: {desc}"
        return ""

    def infer_crafted_allow_class(name: str) -> int:
        for prefix, mask in CRAFTED_SET_CLASS_MASK:
            if name.startswith(prefix) or prefix in name:
                return mask
        return -1

    # Classic non-ItemSparse trinkets cleanly exposed via Item.csv + ItemXItemEffect
    classic_effect_trinkets: Dict[int, Dict[str, int]] = {
        12930: {"q": 3, "ilvl": 60, "reqLv": 55, "bop": 1},  # Briarwood Reed
        13968: {"q": 3, "ilvl": 60, "reqLv": 55, "bop": 1},  # Eye of the Beast
        11815: {"q": 3, "ilvl": 60, "reqLv": 53, "bop": 1},  # Hand of Justice
        13965: {"q": 3, "ilvl": 60, "reqLv": 55, "bop": 1},  # Blackhand's Breadth
    }

    # Index non-mpOnly equippable recipes from Data_Recipes.lua for missing crafted items
    craft_recipe_by_out: Dict[int, Any] = {}
    for rec in catalog.recipes:
        if (not rec.mp_only) and (not rec.is_enchant) and rec.output_item_id and rec.output_item_id > 0:
            if rec.output_item_id not in craft_recipe_by_out:
                craft_recipe_by_out[rec.output_item_id] = rec

    # Build equippable items catalog
    armory_items: Dict[int, Dict[str, Any]] = {}
    for iid in sorted(items_db2):
        it = items_db2[iid]
        cid = _safe_int(it.get("ClassID"))
        sub = _safe_int(it.get("SubclassID"))
        inv = _safe_int(it.get("InventoryType"))
        icon = _safe_int(it.get("IconFileDataID"))
        if cid not in (2, 4) or inv in EXCLUDED_INVENTORY_TYPES:
            continue
        if iid in EXPLICIT_JUNK_ITEM_IDS:
            continue

        sp = sparse_db2.get(iid)
        if sp is not None:
            flags0 = _safe_int(sp.get("Flags_0"))
            flags4 = _safe_int(sp.get("Flags_4"))
            q = _safe_int(sp.get("OverallQualityID"))
            if (flags0 & 0x10) != 0 or q >= 6:
                continue
            name = _clean_field(sp.get("Display_lang") or "", "|")
            if is_junk_name(name):
                continue
            ilvl = _safe_int(sp.get("ItemLevel"))
            req_lv = _safe_int(sp.get("RequiredLevel"))
            bonding = _safe_int(sp.get("Bonding"))
            bop = 1 if bonding == 1 else 0
            allow_class = _safe_int(sp.get("AllowableClass"), -1)
            set_id = _safe_int(sp.get("ItemSet"))
            prof_skill = _safe_int(sp.get("RequiredSkill"))
            prof_req = _safe_int(sp.get("RequiredSkillRank"))
            delay = _safe_int(sp.get("ItemDelay"))
            qmod = _safe_float(sp.get("QualityModifier"))

            if iid in ATIESH_CLASS_MASK:
                allow_class = ATIESH_CLASS_MASK[iid]
            elif set_id in TIER3_SET_CLASS_MASK:
                allow_class = TIER3_SET_CLASS_MASK[set_id]

            stats: Dict[str, Any] = {}
            budget = get_rpp_budget(rpp_map, ilvl, q, inv)
            stat_pairs: List[Tuple[int, int]] = []
            for i in range(10):
                st = _safe_int(sp.get(f"StatModifier_bonusStat_{i}"), -1)
                pe = _safe_int(sp.get(f"StatPercentEditor_{i}"))
                if st >= 0 and pe != 0:
                    stat_pairs.append((st, pe))
            if stat_pairs and budget > 0:
                apply_stat_pairs(stat_pairs, budget, stats)

            # Fold passive ON_EQUIP stat auras (TriggerType == 1).
            # Skip secondary zone-restricted spells (empty Description_lang) when
            # the item already carries a described ON_EQUIP spell (e.g. 19120, 270225).
            equip_spells: List[int] = []
            has_described_equip = False
            for ie_id in item_x_eff_map.get(iid, []):
                ie = item_eff_map.get(ie_id)
                if ie and _safe_int(ie.get("TriggerType")) == 1:
                    eff_sid = _safe_int(ie.get("SpellID"))
                    if eff_sid > 0:
                        equip_spells.append(eff_sid)
                        if (spell_desc_map.get(eff_sid) or "").strip():
                            has_described_equip = True
            for eff_sid in equip_spells:
                if has_described_equip and not (spell_desc_map.get(eff_sid) or "").strip():
                    continue
                apply_spell_auras(eff_sid, spell_effects_by_spell, stats)

            # Flags_4 (0x300 = 768 caster SP, 0x500 = 1280 healer SP+Heal) intrinsic Forever weapon SP
            dyn_flags = 0
            if cid == 2 and (flags4 & 0x600) != 0 and ilvl > 0 and ilvl in rpp_map:
                good_row, sup_row, epic_row = rpp_map[ilvl]
                rpp0 = epic_row[0] if q >= 4 else (sup_row[0] if q == 3 else good_row[0])
                if (flags4 & 0x400) != 0:
                    dyn_flags = 2
                    if rpp0 > 0:
                        tot_heal = _round_half_up(rpp0 * 3.75)
                        sp_part = _round_half_up(rpp0 * 1.25)
                        extra_heal = max(0, tot_heal - sp_part)
                        if sp_part > 0:
                            stats["sp"] = max(stats.get("sp", 0), sp_part)
                        if extra_heal > 0:
                            stats["heal"] = max(stats.get("heal", 0), extra_heal)
                elif (flags4 & 0x200) != 0:
                    dyn_flags = 1
                    if rpp0 > 0:
                        sp_part = _round_half_up(rpp0 * 2.0)
                        if sp_part > 0:
                            stats["sp"] = max(stats.get("sp", 0), sp_part)

            # Guard against bogus QA stats > 500
            if any(
                k not in ("dps", "wandDps") and isinstance(v, (int, float)) and v > 500
                for k, v in stats.items()
            ):
                continue

            # Weapon DPS: separate melee, ranged, thrown, and wand cleanly with QualityModifier
            if cid == 2 and delay > 0 and ilvl > 0 and 0 <= q <= 6:
                if sub == 19:
                    row_dps = dps_wand.get(ilvl)
                    if row_dps and row_dps[q] > 0:
                        val = max(0.0, row_dps[q] + qmod)
                        if val > 0:
                            stats["wandDps"] = round(val, 1)
                elif inv == 25:
                    row_dps = dps_thrown.get(ilvl)
                    if row_dps and row_dps[q] > 0:
                        val = max(0.0, row_dps[q] + qmod)
                        if val > 0:
                            stats["dps"] = round(val, 1)
                elif inv in (15, 26):
                    row_dps = dps_ranged.get(ilvl)
                    if row_dps and row_dps[q] > 0:
                        val = max(0.0, row_dps[q] + qmod)
                        if val > 0:
                            stats["dps"] = round(val, 1)
                else:
                    if inv == 17:
                        tbl = dps_2hc if (dyn_flags > 0 and ilvl in dps_2hc) else dps_2h
                    else:
                        tbl = dps_1hc if (dyn_flags > 0 and ilvl in dps_1hc) else dps_1h
                    row_dps = tbl.get(ilvl)
                    if row_dps and row_dps[q] > 0:
                        val = max(0.0, row_dps[q] + qmod)
                        if val > 0:
                            stats["dps"] = round(val, 1)

            use_text = extract_item_use_text(iid)
            sell_price = _parse_sell_price(sp)

            armory_items[iid] = {
                "id": iid,
                "name": name,
                "reqLv": req_lv,
                "ilvl": ilvl,
                "q": q,
                "cid": cid,
                "sub": sub,
                "inv": inv,
                "equipLoc": INVENTORY_TYPE_TO_EQUIPLOC.get(inv, ""),
                "bop": bop,
                "allowClass": allow_class,
                "icon": icon,
                "setID": set_id,
                "profSkill": prof_skill,
                "profReq": prof_req,
                "dynFlags": dyn_flags,
                "useText": use_text,
                "sellPrice": sell_price,
                "stats": stats,
            }
        elif iid in VERIFIED_SPARSE_OVERRIDES:
            ov = VERIFIED_SPARSE_OVERRIDES[iid]
            armory_items[iid] = {
                "id": iid,
                "name": _clean_field(ov["name"], "|"),
                "reqLv": ov["reqLv"],
                "ilvl": ov["ilvl"],
                "q": ov["q"],
                "cid": cid,
                "sub": sub,
                "inv": inv,
                "equipLoc": INVENTORY_TYPE_TO_EQUIPLOC.get(inv, ""),
                "bop": ov["bop"],
                "allowClass": ov["allowClass"],
                "icon": icon,
                "setID": ov["setID"],
                "profSkill": ov["profSkill"],
                "profReq": ov["profReq"],
                "dynFlags": 0,
                "useText": "",
                "sellPrice": None,
                "stats": {},
            }
        elif iid in craft_recipe_by_out:
            crec = craft_recipe_by_out[iid]
            wh = wh_missing_items.get(str(iid), {})
            cname = _clean_field((wh.get("name") or crec.name or ""), "|")
            if is_junk_name(cname):
                continue
            cq = _safe_int(wh.get("q"), 3)
            cilvl = _safe_int(wh.get("ilvl"), 60)
            creq_lv = _safe_int(crec.fields.get("mpRlv"))
            if creq_lv <= 0:
                if iid == 11811:
                    creq_lv = 50
                elif iid == 12628:
                    creq_lv = 52
                elif cilvl >= 60:
                    creq_lv = 60
            cprof_skill = PROF_KEY_TO_SKILLLINE.get((crec.prof or "").lower(), 0)
            cprof_req = _safe_int(crec.fields.get("skill") or crec.fields.get("sk"))
            cbop = 1 if iid == 11811 else 0
            cuse = extract_item_use_text(iid)
            if not cuse:
                raw_eff = _clean_field(str(crec.fields.get("eff") or ""), "|~^")
                if raw_eff:
                    cuse = raw_eff
            cstats: Dict[str, Any] = {}
            for ie_id in item_x_eff_map.get(iid, []):
                ie = item_eff_map.get(ie_id)
                if ie and _safe_int(ie.get("TriggerType")) == 1:
                    eff_sid = _safe_int(ie.get("SpellID"))
                    if eff_sid > 0:
                        apply_spell_auras(eff_sid, spell_effects_by_spell, cstats)
            armory_items[iid] = {
                "id": iid,
                "name": cname,
                "reqLv": creq_lv,
                "ilvl": cilvl,
                "q": cq,
                "cid": cid,
                "sub": sub,
                "inv": inv,
                "equipLoc": INVENTORY_TYPE_TO_EQUIPLOC.get(inv, ""),
                "bop": cbop,
                "allowClass": infer_crafted_allow_class(cname),
                "icon": icon,
                "setID": 0,
                "profSkill": cprof_skill,
                "profReq": cprof_req,
                "dynFlags": 1,
                "useText": cuse,
                "sellPrice": _parse_sell_price(sparse_era_db2.get(iid)) if iid <= CLASSIC_ERA_MAX_ID else None,
                "stats": cstats,
            }
        elif iid in classic_effect_trinkets:
            meta = classic_effect_trinkets[iid]
            tstats: Dict[str, Any] = {}
            tuse_parts: List[str] = []
            tname = ""
            equip_spells: List[int] = []
            has_described_equip = False
            for ie_id in item_x_eff_map.get(iid, []):
                ie = item_eff_map.get(ie_id)
                if not ie:
                    continue
                tr = _safe_int(ie.get("TriggerType"))
                sid = _safe_int(ie.get("SpellID"))
                if sid <= 0:
                    continue
                sname = _clean_field(spell_name_map.get(sid, ""), "|")
                if tr == 0:
                    if sname and not sname.startswith("Increased "):
                        tname = sname
                    desc = format_spell_desc(
                        sid, spell_desc_map.get(sid, ""), spell_effects_by_spell, spell_duration_ms_by_spell
                    )
                    if desc:
                        tuse_parts.append(desc if desc.lower().startswith("use:") else f"Use: {desc}")
                elif tr == 1:
                    equip_spells.append(sid)
                    sdesc = (spell_desc_map.get(sid) or "").strip()
                    if sdesc:
                        has_described_equip = True
                    if not tname and sname and not sname.startswith("Increased "):
                        tname = sname
            for sid in equip_spells:
                if has_described_equip and not (spell_desc_map.get(sid) or "").strip():
                    continue
                before_keys = set(tstats.keys())
                apply_spell_auras(sid, spell_effects_by_spell, tstats)
                if set(tstats.keys()) == before_keys:
                    desc = format_spell_desc(
                        sid, spell_desc_map.get(sid, ""), spell_effects_by_spell, spell_duration_ms_by_spell
                    )
                    if desc and "Unable to be tracked" not in desc:
                        tuse_parts.append(desc if desc.lower().startswith("equip:") else f"Equip: {desc}")
            if tname:
                armory_items[iid] = {
                    "id": iid,
                    "name": tname,
                    "reqLv": meta["reqLv"],
                    "ilvl": meta["ilvl"],
                    "q": meta["q"],
                    "cid": cid,
                    "sub": sub,
                    "inv": inv,
                    "equipLoc": INVENTORY_TYPE_TO_EQUIPLOC.get(inv, ""),
                    "bop": meta["bop"],
                    "allowClass": -1,
                    "icon": icon,
                    "setID": 0,
                    "profSkill": 0,
                    "profReq": 0,
                    "dynFlags": 1,
                    "useText": "; ".join(tuse_parts),
                    "sellPrice": _parse_sell_price(sparse_era_db2.get(iid)),
                    "stats": tstats,
                }
        elif iid <= CLASSIC_ERA_MAX_ID and iid in sparse_era_db2:
            esp = sparse_era_db2[iid]
            flags0 = _safe_int(esp.get("Flags_0"))
            q = _safe_int(esp.get("OverallQualityID"))
            if (flags0 & 0x10) != 0 or q >= 6:
                continue
            name = _clean_field(esp.get("Display_lang") or "", "|")
            if is_junk_name(name):
                continue
            ilvl = _safe_int(esp.get("ItemLevel"))
            req_lv = _safe_int(esp.get("RequiredLevel"))
            bonding = _safe_int(esp.get("Bonding"))
            bop = 1 if bonding == 1 else 0
            allow_class = _safe_int(esp.get("AllowableClass"), -1)
            set_id = _safe_int(esp.get("ItemSet"))
            prof_skill = _safe_int(esp.get("RequiredSkill"))
            prof_req = _safe_int(esp.get("RequiredSkillRank"))
            delay = _safe_int(esp.get("ItemDelay"))

            if iid in ATIESH_CLASS_MASK:
                allow_class = ATIESH_CLASS_MASK[iid]
            elif set_id in TIER3_SET_CLASS_MASK:
                allow_class = TIER3_SET_CLASS_MASK[set_id]

            estats: Dict[str, Any] = {}
            direct_pairs: List[Tuple[int, int]] = []
            for i in range(10):
                st_id = _safe_int(esp.get(f"StatModifier_bonusStat_{i}"), -1)
                amt = _safe_int(esp.get(f"StatModifier_bonusAmount_{i}"))
                if st_id >= 0 and amt != 0:
                    direct_pairs.append((st_id, amt))
            if direct_pairs:
                apply_direct_stat_pairs(direct_pairs, estats)

            era_equip_spells: List[int] = []
            has_desc_eq = False
            era_use_parts: List[str] = []
            for er in eff_era_by_item.get(iid, []):
                tr = _safe_int(er.get("TriggerType"))
                esid = _safe_int(er.get("SpellID"))
                if esid <= 0:
                    continue
                if tr == 1:  # ON_EQUIP
                    era_equip_spells.append(esid)
                    if (spell_desc_map.get(esid) or "").strip():
                        has_desc_eq = True
                elif tr == 0 and not era_use_parts:  # ON_USE
                    desc = format_spell_desc(
                        esid, spell_desc_map.get(esid, ""), spell_effects_by_spell, spell_duration_ms_by_spell
                    )
                    if desc:
                        era_use_parts.append(desc if desc.lower().startswith("use:") else f"Use: {desc}")

            for esid in era_equip_spells:
                if has_desc_eq and not (spell_desc_map.get(esid) or "").strip():
                    continue
                apply_spell_auras(esid, spell_effects_by_spell, estats)

            # Weapon DPS from Classic Era min/max/delay
            if cid == 2 and delay > 0:
                min_dmg = _safe_float(esp.get("MinDamage_0"))
                max_dmg = _safe_float(esp.get("MaxDamage_0"))
                if max_dmg > 0:
                    avg_dps = ((min_dmg + max_dmg) / 2.0) / (delay / 1000.0)
                    if avg_dps > 0:
                        dps_key = "wandDps" if sub == 19 else "dps"
                        estats[dps_key] = round(avg_dps, 1)

            # Guard against bogus QA stats > 500
            if any(
                k not in ("dps", "wandDps") and isinstance(v, (int, float)) and v > 500
                for k, v in estats.items()
            ):
                continue

            use_text = "; ".join(era_use_parts) if era_use_parts else extract_item_use_text(iid)
            if q < 2 and not estats and not use_text and set_id == 0:
                continue

            armory_items[iid] = {
                "id": iid,
                "name": name,
                "reqLv": req_lv,
                "ilvl": ilvl,
                "q": q,
                "cid": cid,
                "sub": sub,
                "inv": inv,
                "equipLoc": INVENTORY_TYPE_TO_EQUIPLOC.get(inv, ""),
                "bop": bop,
                "allowClass": allow_class,
                "icon": icon,
                "setID": set_id,
                "profSkill": prof_skill,
                "profReq": prof_req,
                "dynFlags": 3,
                "useText": use_text,
                "sellPrice": _parse_sell_price(esp),
                "stats": estats,
            }

    # Build item -> suffix pool map (deduped by unique pool tuples)
    pool_index_by_tuple: Dict[Tuple[int, ...], int] = {}
    pools_ordered: List[Tuple[int, ...]] = []
    item_pool_idx: Dict[int, int] = {}

    for iid in sorted(armory_items):
        bls = resolve_item_suffix_bonus_lists(iid)
        if not bls:
            continue
        key = tuple(bls)
        pidx = pool_index_by_tuple.get(key)
        if pidx is None:
            pidx = len(pools_ordered) + 1
            pool_index_by_tuple[key] = pidx
            pools_ordered.append(key)
        item_pool_idx[iid] = pidx

    # AH-032: Strip statless Poor/Common (q <= 1) items that have no use effect,
    # no set membership, no random-suffix pool, and no crafting recipe output.
    for iid in list(armory_items):
        it = armory_items[iid]
        if (
            it["q"] <= 1
            and not it["stats"]
            and not it["useText"]
            and it["setID"] == 0
            and iid not in item_pool_idx
            and iid not in craft_recipe_by_out
        ):
            del armory_items[iid]

    # Identify crafted random-suffix items from Data_Recipes.lua
    craft_out_ids = sorted(
        {
            r.output_item_id
            for r in catalog.recipes
            if (not r.mp_only) and (not r.is_enchant) and r.output_item_id and r.output_item_id > 0
        }
    )
    craft_pools: Dict[int, List[int]] = {}
    for iid in craft_out_ids:
        pidx = item_pool_idx.get(iid)
        if pidx:
            craft_pools[iid] = list(pools_ordered[pidx - 1])

    # Build ItemSet + ItemSetSpell catalog
    set_spells_by_set: Dict[int, List[Dict[str, str]]] = defaultdict(list)
    for r in set_spell_rows:
        sid = _safe_int(r.get("ItemSetID"))
        if sid > 0:
            set_spells_by_set[sid].append(r)

    sparse_items_by_set: Dict[int, List[int]] = defaultdict(list)
    for iid, sp in sparse_db2.items():
        if iid in armory_items:
            sid = _safe_int(sp.get("ItemSet"))
            if sid > 0:
                sparse_items_by_set[sid].append(iid)

    armory_sets: List[Dict[str, Any]] = []
    for s in sorted(set_rows, key=lambda r: _safe_int(r.get("ID"))):
        set_id = _safe_int(s.get("ID"))
        if set_id <= 0:
            continue
        name = _clean_field(s.get("Name_lang") or "", "|~^")
        if is_junk_name(name):
            continue
        raw_s_items = [
            _safe_int(s.get(f"ItemID_{i}"))
            for i in range(17)
            if _safe_int(s.get(f"ItemID_{i}")) > 0
        ]
        # Union ItemSparse.ItemSet items (recovers e.g. 2111 The Spiritcaller's Storm)
        seen_set_item: Set[int] = set()
        s_items: List[int] = []
        for x in raw_s_items + sorted(sparse_items_by_set.get(set_id, [])):
            if x not in seen_set_item and x in armory_items:
                seen_set_item.add(x)
                s_items.append(x)
        # Retain only sets with at least one member item present in armory_items (AH-062)
        if not s_items:
            continue
        bonuses_raw = set_spells_by_set.get(set_id, [])
        if not bonuses_raw:
            continue
        bonuses: List[Tuple[int, int, str]] = []
        seen_bonus: Set[Tuple[int, int]] = set()
        for b in sorted(bonuses_raw, key=lambda r: (_safe_int(r.get("Threshold")), _safe_int(r.get("SpellID")))):
            thresh = _safe_int(b.get("Threshold"))
            spid = _safe_int(b.get("SpellID"))
            if thresh <= 0 or spid <= 0 or (thresh, spid) in seen_bonus:
                continue
            seen_bonus.add((thresh, spid))
            desc = format_spell_desc(
                spid, spell_desc_map.get(spid, ""), spell_effects_by_spell, spell_duration_ms_by_spell
            )
            if not desc:
                desc = _clean_field(spell_name_map.get(spid, ""), "|~^")
            bonuses.append((thresh, spid, desc))
        if bonuses:
            armory_sets.append(
                {
                    "setID": set_id,
                    "name": name,
                    "items": s_items,
                    "bonuses": bonuses,
                }
            )

    # Build Permanent Enchants & Armor Kits catalog
    def extract_enchant_stats(er: Dict[str, str]) -> Dict[str, Any]:
        stats: Dict[str, Any] = {}
        direct_pairs: List[Tuple[int, int]] = []
        for i in range(3):
            et = _safe_int(er.get(f"Effect_{i}"))
            pts = _safe_int(er.get(f"EffectPointsMin_{i}"))
            arg = _safe_int(er.get(f"EffectArg_{i}"))
            if et == 5:  # ITEM_ENCHANTMENT_TYPE_STAT
                direct_pairs.append((arg, pts))
            elif et == 3 and arg > 0:  # ITEM_ENCHANTMENT_TYPE_EQUIP_SPELL
                apply_spell_auras(arg, spell_effects_by_spell, stats)
            elif et == 2 and pts > 0:  # ITEM_ENCHANTMENT_TYPE_DAMAGE (Scopes / Striking / Impact)
                dps_equiv = round(pts / 2.5, 1)
                if dps_equiv > 0:
                    stats["dps"] = round(stats.get("dps", 0.0) + dps_equiv, 1)
        if direct_pairs:
            apply_direct_stat_pairs(direct_pairs, stats)
        return stats

    def build_enchant_text(er: Dict[str, str]) -> str:
        base = format_enchant_text(er, spell_effects_by_spell)
        for i in range(3):
            et = _safe_int(er.get(f"Effect_{i}"))
            arg = _safe_int(er.get(f"EffectArg_{i}"))
            if et == 1 and arg > 0:  # ITEM_ENCHANTMENT_TYPE_COMBAT_SPELL (e.g. Crusader 1900)
                proc_desc = format_spell_desc(
                    arg, spell_desc_map.get(arg, ""), spell_effects_by_spell, spell_duration_ms_by_spell
                )
                if proc_desc:
                    return f"Proc: {proc_desc}"
        return base

    def recipe_req_skill(rec: Any) -> int:
        if rec is None:
            return 0
        raw = rec.fields.get("skill")
        if raw is None:
            raw = rec.fields.get("sk")
        return _safe_int(raw)

    armory_enchants: List[Dict[str, Any]] = []
    ench_by_slot_key: Dict[Tuple[int, int, int, int], Dict[str, Any]] = {}
    ench_by_inv_key: Dict[Tuple[int, int, int], Dict[str, Any]] = {}

    # 1. Enchanting recipes from Data_Recipes.lua
    for rec in catalog.recipes:
        if rec.mp_only or not rec.is_enchant:
            continue
        spid = rec.spell_id or rec.mp_spell_id
        if not spid or spid <= 0:
            continue
        for se in spell_effects_by_spell.get(spid, []):
            if _safe_int(se.get("Effect")) != 53:  # SPELL_EFFECT_ENCHANT_ITEM
                continue
            eid = _safe_int(se.get("EffectMiscValue_0"))
            er = ench_map.get(eid)
            if not er or _safe_int(er.get("Duration")) > 0:
                continue
            eq = spell_eq_map.get(spid)
            if not eq:
                continue
            name = _clean_field(rec.name or spell_name_map.get(spid, ""), "|")
            if is_junk_name(name):
                continue
            cid_e = _safe_int(eq.get("EquippedItemClass"), -1)
            inv_m = _safe_int(eq.get("EquippedItemInvTypes"))
            sub_m = _safe_int(eq.get("EquippedItemSubclass"))
            slot_key = (eid, cid_e, inv_m, sub_m)
            if slot_key in ench_by_slot_key:
                continue
            entry = {
                "enchantID": eid,
                "name": name,
                "classID": cid_e,
                "invTypeMask": inv_m,
                "subClassMask": sub_m,
                "recipeSpellID": spid,
                "itemID": 0,
                "reqSkill": recipe_req_skill(rec),
                "prof": _clean_field(rec.prof or "enchanting", "|"),
                "bop": 1,
                "stats": extract_enchant_stats(er),
                "text": build_enchant_text(er),
            }
            ench_by_slot_key[slot_key] = entry
            inv_key = (eid, cid_e, inv_m)
            if inv_key not in ench_by_inv_key:
                ench_by_inv_key[inv_key] = entry
            armory_enchants.append(entry)

    # 2. Permanent enchant consumable items (Scrolls, Armor Kits, Scopes, Shield Spikes, ZG/Naxx/Arcanums).
    # Merge Forever enchant scrolls into matching recipe records so both recipeSpellID and itemID survive!
    recipe_by_output: Dict[int, Any] = {}
    for rec in catalog.recipes:
        if (not rec.mp_only) and (not rec.is_enchant) and rec.output_item_id:
            recipe_by_output[rec.output_item_id] = rec

    for iid in sorted(item_x_eff_map):
        it = items_db2.get(iid)
        sp = sparse_db2.get(iid)
        if not it or not sp:
            continue
        if _safe_int(it.get("ClassID")) == 9:  # Skip Recipe/Formula scrolls
            continue
        if (_safe_int(sp.get("Flags_0")) & 0x10) != 0:
            continue
        item_name = _clean_field(sp.get("Display_lang") or "", "|")
        if is_junk_name(item_name):
            continue
        item_bop = 1 if _safe_int(sp.get("Bonding")) in (1, 4, 5) else 0
        for ie_id in item_x_eff_map[iid]:
            ie = item_eff_map.get(ie_id)
            if not ie or _safe_int(ie.get("TriggerType")) != 0:  # ON_USE
                continue
            spid = _safe_int(ie.get("SpellID"))
            if spid <= 0:
                continue
            for se in spell_effects_by_spell.get(spid, []):
                if _safe_int(se.get("Effect")) != 53:  # permanent enchant only
                    continue
                eid = _safe_int(se.get("EffectMiscValue_0"))
                er = ench_map.get(eid)
                if not er or _safe_int(er.get("Duration")) > 0:
                    continue
                eq = spell_eq_map.get(spid)
                if not eq:
                    continue
                cid_e = _safe_int(eq.get("EquippedItemClass"), -1)
                inv_m = _safe_int(eq.get("EquippedItemInvTypes"))
                sub_m = _safe_int(eq.get("EquippedItemSubclass"))
                slot_key = (eid, cid_e, inv_m, sub_m)
                inv_key = (eid, cid_e, inv_m)
                rec = recipe_by_output.get(iid)
                sla_req = sla_ench_by_spell.get(spid)

                existing = ench_by_slot_key.get(slot_key)
                if existing is None and rec is None and sla_req is None:
                    existing = ench_by_inv_key.get(inv_key)
                if existing is not None:
                    if existing["itemID"] == 0:
                        existing["itemID"] = iid
                        existing["bop"] = item_bop
                    if rec is not None:
                        rec_sp = rec.spell_id or rec.mp_spell_id or 0
                        if existing["recipeSpellID"] == 0 and rec_sp > 0:
                            existing["recipeSpellID"] = rec_sp
                        if not existing["prof"] and rec.prof:
                            existing["prof"] = _clean_field(rec.prof, "|")
                        if existing["reqSkill"] == 0:
                            existing["reqSkill"] = recipe_req_skill(rec)
                    elif sla_req is not None:
                        if existing["recipeSpellID"] == 0:
                            existing["recipeSpellID"] = spid
                        if not existing["prof"]:
                            existing["prof"] = "enchanting"
                        if existing["reqSkill"] == 0:
                            existing["reqSkill"] = sla_req
                    continue

                entry_rec_sp = (rec.spell_id or rec.mp_spell_id or 0) if rec else (spid if sla_req is not None else 0)
                entry_prof = _clean_field(rec.prof, "|") if rec else ("enchanting" if sla_req is not None else "")
                entry_req_sk = recipe_req_skill(rec) if rec else (sla_req if sla_req is not None else 0)
                entry = {
                    "enchantID": eid,
                    "name": item_name,
                    "classID": cid_e,
                    "invTypeMask": inv_m,
                    "subClassMask": sub_m,
                    "recipeSpellID": entry_rec_sp,
                    "itemID": iid,
                    "reqSkill": entry_req_sk,
                    "prof": entry_prof,
                    "bop": item_bop,
                    "stats": extract_enchant_stats(er),
                    "text": build_enchant_text(er),
                }
                ench_by_slot_key[slot_key] = entry
                if inv_key not in ench_by_inv_key:
                    ench_by_inv_key[inv_key] = entry
                armory_enchants.append(entry)

    # Sort deterministically, placing recipe-backed entries first for enchantsByID
    armory_enchants.sort(
        key=lambda e: (e["enchantID"], 0 if e["recipeSpellID"] > 0 else 1, e["recipeSpellID"], e["itemID"])
    )

    sell_price_medians = compute_sell_price_medians(armory_items)

    # Run built-in verification checks before writing!
    check_results = verify_armory_data(
        armory_items=armory_items,
        rpp_map=rpp_map,
        bl_to_suffix=bl_to_suffix,
        bl_to_stat_pairs=bl_to_stat_pairs,
        name_desc_map=name_desc_map,
        craft_pools=craft_pools,
        armory_sets=armory_sets,
        armory_enchants=armory_enchants,
        sell_price_medians=sell_price_medians,
    )

    lua_text = render_armory_lua(
        build=build,
        rpp_map=rpp_map,
        armory_items=armory_items,
        name_desc_map=name_desc_map,
        suffix_to_bls=suffix_to_bls,
        bl_to_suffix=bl_to_suffix,
        bl_to_stat_pairs=bl_to_stat_pairs,
        pools_ordered=pools_ordered,
        item_pool_idx=item_pool_idx,
        craft_pools=craft_pools,
        armory_sets=armory_sets,
        armory_enchants=armory_enchants,
        sell_price_medians=sell_price_medians,
    )

    if write:
        tmp = output_path.with_suffix(".lua.tmp")
        with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(lua_text)
        os.replace(tmp, output_path)

    return {
        "build": build,
        "items": len(armory_items),
        "suffixes": len(suffix_to_bls),
        "bonus_lists": len(bl_to_suffix),
        "items_with_suffixes": len(item_pool_idx),
        "distinct_pools": len(pools_ordered),
        "craft_suffix_items": len(craft_pools),
        "sets": len(armory_sets),
        "enchants": len(armory_enchants),
        "bytes": len(lua_text.encode("utf-8")),
        "wrote": bool(write),
        "checks": check_results,
    }


def compute_suffix_stats_py(
    item: Dict[str, Any],
    bonus_list_id: int,
    rpp_map: Dict[int, Tuple[List[float], List[float], List[float]]],
    bl_to_stat_pairs: Dict[int, List[Tuple[int, int]]],
    override_ilvl: Optional[int] = None,
) -> Dict[str, Any]:
    ilvl = override_ilvl if (override_ilvl and override_ilvl > 0) else item["ilvl"]
    budget = get_rpp_budget(rpp_map, ilvl, item["q"], item["inv"])
    stats: Dict[str, Any] = {}
    apply_stat_pairs(bl_to_stat_pairs.get(bonus_list_id, []), budget, stats)
    return stats


def verify_armory_data(
    armory_items: Dict[int, Dict[str, Any]],
    rpp_map: Dict[int, Tuple[List[float], List[float], List[float]]],
    bl_to_suffix: Dict[int, int],
    bl_to_stat_pairs: Dict[int, List[Tuple[int, int]]],
    name_desc_map: Dict[int, str],
    craft_pools: Dict[int, List[int]],
    armory_sets: List[Dict[str, Any]],
    armory_enchants: List[Dict[str, Any]],
    sell_price_medians: Optional[Dict[str, Dict[str, int]]] = None,
) -> Dict[str, Any]:
    """Validate anchor items, suffix pools, Cycle 3 clean-ups, sets, and enchants."""
    failures: List[str] = []

    def expect(cond: bool, msg: str) -> None:
        if not cond:
            failures.append(msg)

    # 1. 10025 Shadoweave Mask -> int=10, shadow=24
    it_10025 = armory_items.get(10025)
    expect(it_10025 is not None, "Missing 10025 Shadoweave Mask")
    if it_10025:
        expect(it_10025["stats"].get("int") == 10, f"10025 int={it_10025['stats'].get('int')} != 10")
        expect(it_10025["stats"].get("shadow") == 24, f"10025 shadow={it_10025['stats'].get('shadow')} != 24")

    # 2. 10504 Green Lens -> base sta=10, suffix pool N=10, suffix 14340 (bonus 13062) -> shadow >= 34
    it_10504 = armory_items.get(10504)
    expect(it_10504 is not None, "Missing 10504 Green Lens")
    gl_shadow = 0
    if it_10504:
        expect(it_10504["stats"].get("sta") == 10, f"10504 sta={it_10504['stats'].get('sta')} != 10")
        pool_10504 = craft_pools.get(10504, [])
        expect(len(pool_10504) == 10, f"10504 pool N={len(pool_10504)} != 10")
        bl_map_10504 = {bl_to_suffix[b]: b for b in pool_10504}
        expect(bl_map_10504.get(14340) == 13062, f"10504 suffix 14340 bl={bl_map_10504.get(14340)} != 13062")
        if 14340 in bl_map_10504:
            st = compute_suffix_stats_py(it_10504, bl_map_10504[14340], rpp_map, bl_to_stat_pairs)
            gl_shadow = st.get("shadow", 0)
            expect(gl_shadow >= 34, f"10504 suffix 14340 shadow={gl_shadow} < 34")
    expect(name_desc_map.get(14340) == "of Shadow Wrath", f"suffix 14340 name={name_desc_map.get(14340)!r}")

    # 3. 8215 Wild Leather Cloak -> suffix pool N=41, suffix 14340 (bonus 12761) -> shadow=17
    it_8215 = armory_items.get(8215)
    expect(it_8215 is not None, "Missing 8215 Wild Leather Cloak")
    wlc_shadow = 0
    if it_8215:
        pool_8215 = craft_pools.get(8215, [])
        expect(len(pool_8215) == 41, f"8215 pool N={len(pool_8215)} != 41")
        bl_map_8215 = {bl_to_suffix[b]: b for b in pool_8215}
        expect(bl_map_8215.get(14340) == 12761, f"8215 suffix 14340 bl={bl_map_8215.get(14340)} != 12761")
        if 14340 in bl_map_8215:
            st = compute_suffix_stats_py(it_8215, bl_map_8215[14340], rpp_map, bl_to_stat_pairs)
            wlc_shadow = st.get("shadow", 0)
            expect(wlc_shadow == 17, f"8215 suffix 14340 shadow={wlc_shadow} != 17")

    # 4. 14136 Robe of Winter Night -> int=12, shadow=40, frost=40
    it_14136 = armory_items.get(14136)
    expect(it_14136 is not None, "Missing 14136 Robe of Winter Night")
    if it_14136:
        expect(it_14136["stats"].get("int") == 12, f"14136 int={it_14136['stats'].get('int')} != 12")
        expect(it_14136["stats"].get("shadow") == 40, f"14136 shadow={it_14136['stats'].get('shadow')} != 40")
        expect(it_14136["stats"].get("frost") == 40, f"14136 frost={it_14136['stats'].get('frost')} != 40")

    # 5. 18407 Felcloth Gloves -> sta=9, shadow=33
    it_18407 = armory_items.get(18407)
    expect(it_18407 is not None, "Missing 18407 Felcloth Gloves")
    if it_18407:
        expect(it_18407["stats"].get("sta") == 9, f"18407 sta={it_18407['stats'].get('sta')} != 9")
        expect(it_18407["stats"].get("shadow") == 33, f"18407 shadow={it_18407['stats'].get('shadow')} != 33")

    # 6. 253981 Filigreed Shadow Circlet -> sta=12, shadow=14
    it_253981 = armory_items.get(253981)
    expect(it_253981 is not None, "Missing 253981 Filigreed Shadow Circlet")
    if it_253981:
        expect(it_253981["stats"].get("sta") == 12, f"253981 sta={it_253981['stats'].get('sta')} != 12")
        expect(it_253981["stats"].get("shadow") == 14, f"253981 shadow={it_253981['stats'].get('shadow')} != 14")

    # 7. 280310 Floppy Goggles -> suffix pool N=24, includes suffix 14340
    it_280310 = armory_items.get(280310)
    expect(it_280310 is not None, "Missing 280310 Floppy Goggles")
    if it_280310:
        pool_280310 = craft_pools.get(280310, [])
        expect(len(pool_280310) == 24, f"280310 pool N={len(pool_280310)} != 24")
        sufs_280310 = {bl_to_suffix[b] for b in pool_280310}
        expect(14340 in sufs_280310, "280310 pool missing suffix 14340")

    # Sanity checks on sets, enchants & regression guards
    expect(len(armory_sets) > 50, f"Too few ItemSets: {len(armory_sets)}")
    expect(len(armory_enchants) > 150, f"Too few permanent enchants: {len(armory_enchants)}")

    # Regression check: zone-restricted secondary ON_EQUIP spells excluded
    it_19120 = armory_items.get(19120)
    if it_19120:
        expect(it_19120["stats"].get("ap") == 14, f"19120 ap={it_19120['stats'].get('ap')} != 14")
    it_270225 = armory_items.get(270225)
    if it_270225:
        expect(it_270225["stats"].get("sp") == 8, f"270225 sp={it_270225['stats'].get('sp')} != 8")
    # Regression check: Expertise (bonusStat 37) mapped
    it_2907 = armory_items.get(2907)
    if it_2907:
        expect((it_2907["stats"].get("expertise") or 0) > 0, "2907 missing expertise stat")
    # Regression check: Enchants merged (recipeSpellID + reqSkill + scroll itemID), Crit/Hit not doubled, QA filtered, $token resolved
    ench_by_id = {e["enchantID"]: e for e in armory_enchants}
    e_2504 = ench_by_id.get(2504)
    expect(e_2504 is not None and e_2504["recipeSpellID"] > 0 and e_2504["reqSkill"] > 0,
           f"2504 Spell Power enchant missing recipe/skill: {e_2504}")
    e_7664 = ench_by_id.get(7664)
    if e_7664:
        expect(e_7664["stats"].get("crit") == 14, f"7664 crit={e_7664['stats'].get('crit')} != 14")
        expect("$" not in e_7664["text"], f"7664 unresolved token in text={e_7664['text']!r}")
    expect(not any(e["name"].upper().startswith("QA") for e in armory_enchants), "QA enchant leaked into RAW_ENCHANTS")
    expect(not any("[PH]" in e["name"].upper() for e in armory_enchants), "[PH] enchant leaked into RAW_ENCHANTS")

    # Cycle 3: Junk filter on RAW_ITEMS
    for bad_id in (12947, 24358, 20370, 18801, 13716, 5828):
        expect(bad_id not in armory_items, f"Junk item {bad_id} leaked into RAW_ITEMS")

    # Cycle 3: QualityModifier & separate ranged/wand DPS
    it_19019 = armory_items.get(19019)
    expect(it_19019 is not None and 40.0 <= it_19019["stats"].get("dps", 0) <= 44.0,
           f"19019 Thunderfury dps={it_19019['stats'].get('dps') if it_19019 else None}")
    it_18608 = armory_items.get(18608)
    expect(it_18608 is not None and 58.0 <= it_18608["stats"].get("dps", 0) <= 61.0,
           f"18608 Benediction dps={it_18608['stats'].get('dps') if it_18608 else None}")
    it_22589 = armory_items.get(22589)
    expect(it_22589 is not None and 63.0 <= it_22589["stats"].get("dps", 0) <= 66.0,
           f"22589 Atiesh dps={it_22589['stats'].get('dps') if it_22589 else None}")
    it_18713 = armory_items.get(18713)
    expect(it_18713 is not None and 42.0 <= it_18713["stats"].get("dps", 0) <= 46.0,
           f"18713 Rhok'delar dps={it_18713['stats'].get('dps') if it_18713 else None}")
    for wid in (11287, 11288):
        wit = armory_items.get(wid)
        expect(wit is not None and wit["stats"].get("wandDps", 0) > 0 and wit["stats"].get("dps", 0) == 0,
               f"Wand {wid} stats={wit['stats'] if wit else None}")

    # Cycle 3: Flags_4 caster/healer weapons & dynFlags
    for cid_check, exp_sp, exp_heal, exp_dyn in (
        (22383, 94, 0, 1),
        (21622, 106, 0, 1),
        (21273, 108, 0, 1),
        (21521, 104, 0, 1),
        (19884, 94, 0, 1),
        (23451, 106, 0, 1),
        (249392, 34, 0, 1),
        (249453, 56, 0, 1),
        (18608, 65, 130, 2),
        (21839, 70, 140, 2),
        (249454, 35, 70, 2),
    ):
        cit = armory_items.get(cid_check)
        expect(cit is not None, f"Missing Flags_4 weapon {cid_check}")
        if cit:
            expect(cit["dynFlags"] == exp_dyn, f"{cid_check} dynFlags={cit['dynFlags']} != {exp_dyn}")
            expect(cit["stats"].get("sp", 0) == exp_sp, f"{cid_check} sp={cit['stats'].get('sp')} != {exp_sp}")
            expect(cit["stats"].get("heal", 0) == exp_heal, f"{cid_check} heal={cit['stats'].get('heal')} != {exp_heal}")
    zero_f4 = [
        iid for iid, it in armory_items.items()
        if it.get("dynFlags") in (1, 2) and it["cid"] == 2
        and it["stats"].get("sp", 0) == 0 and it["stats"].get("heal", 0) == 0
    ]
    expect(not zero_f4, f"Flags_4 weapons with 0 SP/Heal: {zero_f4[:10]}")

    # Cycle 3: Missing crafted items & Raid trinkets & Passive ItemXItemEffect
    for cid_req in (11811, 12628, 22762, 22763, 22764, 273904, 273940):
        expect(cid_req in armory_items, f"Missing crafted item {cid_req}")
    for tid_use in (18820, 19950, 19339, 21180, 22954, 23027):
        tit = armory_items.get(tid_use)
        expect(tit is not None and bool(tit.get("useText")), f"Trinket {tid_use} missing useText")
    expect(armory_items.get(23206, {}).get("stats", {}).get("undeadAp") == 150, "23206 missing undeadAp=150")
    expect(armory_items.get(23207, {}).get("stats", {}).get("undeadSp") == 85, "23207 missing undeadSp=85")
    expect(armory_items.get(12930, {}).get("stats", {}).get("sp") == 15, "12930 Briarwood Reed missing sp=15")
    expect(armory_items.get(13968, {}).get("stats", {}).get("crit") == 14, "13968 Eye of the Beast missing crit=14")
    expect(bool(armory_items.get(11815, {}).get("useText")), "11815 Hand of Justice missing useText")
    expect(armory_items.get(13965, {}).get("stats", {}).get("crit") == 14, "13965 Blackhand's Breadth missing crit=14")

    # Cycle 3: Sets & Class Masks
    sets_by_id = {s["setID"]: s for s in armory_sets}
    expect(2111 in sets_by_id and 276538 in sets_by_id[2111]["items"], "Set 2111 missing ItemSparse union items")
    for req_set in (203, 212, 183, 421, 526, 529):
        expect(req_set in sets_by_id, f"Missing Classic/Raid set {req_set}")
    dead_set_refs = [
        (s["setID"], x)
        for s in armory_sets
        for x in s["items"]
        if x not in armory_items
    ]
    expect(not dead_set_refs, f"AH-062: RAW_SETS contains item refs absent from armory_items: {dead_set_refs[:10]}")
    expect(armory_items.get(22498, {}).get("allowClass") == 128, "22498 Frostfire T3 allowClass != 128")
    expect(armory_items.get(22506, {}).get("allowClass") == 256, "22506 Plagueheart T3 allowClass != 256")
    for aid, amask in ATIESH_CLASS_MASK.items():
        expect(armory_items.get(aid, {}).get("allowClass") == amask, f"Atiesh {aid} allowClass != {amask}")

    # Cycle 3: Enchants (BoP, Crit/Haste/Dmg, Crusader, SkillLineAbility 333)
    ench_by_item = {e["itemID"]: e for e in armory_enchants if e["itemID"] > 0}
    for bop_item in (19782, 20076, 23545, 11622):
        expect(ench_by_item.get(bop_item, {}).get("bop") == 1, f"BoP enchant item {bop_item} missing bop=1")
    for boe_item in (273596, 15564, 18283):
        expect(ench_by_item.get(boe_item, {}).get("bop") == 0, f"BoE enchant item {boe_item} has bop!=0")
    expect(ench_by_id.get(8720, {}).get("stats", {}).get("crit") == 28, "8720 Scope +2% Crit missing crit=28")
    expect(ench_by_id.get(2543, {}).get("stats", {}).get("haste") == 10, "2543 Arcanum of Rapidity haste != 10")
    expect(ench_by_id.get(931, {}).get("stats", {}).get("haste") == 10, "931 Minor Haste != 10")
    expect(ench_by_id.get(34, {}).get("stats", {}).get("haste") == 30, "34 Counterweight haste != 30")
    expect((ench_by_id.get(664, {}).get("stats", {}).get("dps") or 0) > 0, "664 Sniper Scope missing dps")
    expect((ench_by_id.get(1897, {}).get("stats", {}).get("dps") or 0) > 0, "1897 Superior Striking missing dps")
    expect("Proc:" in (ench_by_id.get(1900, {}).get("text") or ""), "1900 Crusader missing Proc text")
    for f_eid in (7655, 7645, 7940, 7941, 7942, 7943):
        expect(ench_by_id.get(f_eid, {}).get("prof") == "enchanting", f"Forever enchant {f_eid} missing prof=enchanting")

    # Classic Era (1.15.9.70576) fallback coverage for untouched Classic epics & SoD exclusion
    it_873 = armory_items.get(873)
    expect(it_873 is not None, "Missing 873 Staff of Jordan")
    if it_873:
        expect(it_873["name"] == "Staff of Jordan", f"873 name={it_873['name']!r}")
        expect(it_873["q"] == 4 and it_873["reqLv"] == 35 and it_873["ilvl"] == 40, f"873 meta={it_873}")
        expect(it_873["bop"] == 0 and it_873["dynFlags"] == 3, f"873 flags={it_873}")
        expect(it_873["stats"].get("sp", 0) >= 26, f"873 sp={it_873['stats'].get('sp')} < 26")
    for era_id in (18842, 19356, 1980, 942, 2244, 14551):
        expect(era_id in armory_items and armory_items[era_id]["dynFlags"] == 3,
               f"Missing Classic Era fallback item {era_id}")
    sod_leaks = [iid for iid, it in armory_items.items() if 200000 <= iid <= 249999 and it.get("dynFlags") == 3]
    expect(not sod_leaks, f"SoD items leaked into Classic Era fallback: {sod_leaks[:10]}")

    # F18: DB2 SellPrice baking & SELL_PRICE_MEDIANS coverage
    boe_q2 = [it for it in armory_items.values() if it.get("bop", 0) == 0 and it.get("q", 0) >= 2]
    boe_pos = sum(1 for it in boe_q2 if isinstance(it.get("sellPrice"), int) and it["sellPrice"] > 0)
    boe_zero = sum(1 for it in boe_q2 if it.get("sellPrice") == 0)
    boe_none = sum(1 for it in boe_q2 if it.get("sellPrice") is None)
    expect(boe_pos >= 4000, f"F18: Expected >=4000 BoE q>=2 items with SellPrice>0, got {boe_pos}")
    expect(boe_zero >= 100, f"F18: Expected >=100 BoE q>=2 items with genuine SellPrice==0, got {boe_zero}")
    expect(boe_none >= 60, f"F18: Expected >=60 Forever crafted BoEs absent from ItemSparse (sellPrice=None), got {boe_none}")
    expect(it_10504 is not None and isinstance(it_10504.get("sellPrice"), int) and it_10504["sellPrice"] > 0,
           f"F18: 10504 Green Lens missing positive DB2 sellPrice: {it_10504.get('sellPrice') if it_10504 else None}")
    it_273884 = armory_items.get(273884)
    expect(it_273884 is not None and it_273884.get("sellPrice") is None,
           f"F18: 273884 Forever custom BoE must have sellPrice=None, got {it_273884.get('sellPrice') if it_273884 else None}")
    if sell_price_medians is not None:
        for brk in SELL_PRICE_BRACKETS:
            row = sell_price_medians.get(brk)
            expect(isinstance(row, dict), f"F18: Missing SELL_PRICE_MEDIANS bracket {brk}")
            if isinstance(row, dict):
                for kind in SELL_PRICE_KINDS:
                    expect(isinstance(row.get(kind), int) and row[kind] > 0,
                           f"F18: Invalid SELL_PRICE_MEDIANS[{brk}][{kind}]={row.get(kind)}")

    if failures:
        raise RuntimeError("ArmoryData verification FAILED:\n  - " + "\n  - ".join(failures))

    return {
        "10025_shadoweave_mask": it_10025["stats"] if it_10025 else {},
        "10504_green_lens": {"sta": it_10504["stats"].get("sta") if it_10504 else 0, "pool": len(craft_pools.get(10504, [])), "shadow_14340": gl_shadow, "sellPrice": it_10504.get("sellPrice") if it_10504 else None},
        "8215_wild_leather_cloak": {"pool": len(craft_pools.get(8215, [])), "shadow_14340": wlc_shadow},
        "14136_robe_winter_night": it_14136["stats"] if it_14136 else {},
        "18407_felcloth_gloves": it_18407["stats"] if it_18407 else {},
        "253981_filigreed_shadow_circlet": it_253981["stats"] if it_253981 else {},
        "280310_floppy_goggles": {"pool": len(craft_pools.get(280310, [])), "has_14340": True},
        "boe_q2_sell_price": {"total": len(boe_q2), "positive": boe_pos, "zero": boe_zero, "absent_nil": boe_none},
        "sell_price_medians": sell_price_medians or {},
        "passed": True,
    }


def _lua_long_string(text: str) -> str:
    """Wrap text in a Lua long bracket string avoiding collision with ]=*]."""
    eq = 0
    while True:
        delim = "=" * eq
        close = f"]{delim}]"
        if close not in text and not text.endswith(f"]{delim}"):
            open_tok = f"[{delim}["
            # Avoid leading newline strip by Lua long strings
            prefix = "\n" if text.startswith("\n") else ""
            return f"{open_tok}{prefix}{text}{close}"
        eq += 1


def _emit_chunked_array(var_name: str, lines: List[str], chunk_size: int = CHUNK_SIZE) -> List[str]:
    out = [f"local {var_name} = {{"]
    for i in range(0, len(lines), chunk_size):
        chunk_text = "\n".join(lines[i : i + chunk_size])
        out.append(_lua_long_string(chunk_text) + ",")
    out.append("}")
    return out


def render_armory_lua(
    build: str,
    rpp_map: Dict[int, Tuple[List[float], List[float], List[float]]],
    armory_items: Dict[int, Dict[str, Any]],
    name_desc_map: Dict[int, str],
    suffix_to_bls: Dict[int, List[int]],
    bl_to_suffix: Dict[int, int],
    bl_to_stat_pairs: Dict[int, List[Tuple[int, int]]],
    pools_ordered: List[Tuple[int, ...]],
    item_pool_idx: Dict[int, int],
    craft_pools: Dict[int, List[int]],
    armory_sets: List[Dict[str, Any]],
    armory_enchants: List[Dict[str, Any]],
    sell_price_medians: Optional[Dict[str, Dict[str, int]]] = None,
) -> str:
    # Build raw line arrays
    rpp_lines: List[str] = []
    for ilvl in sorted(rpp_map):
        g, s, e = rpp_map[ilvl]
        g_s = ",".join(f"{x:g}" for x in g)
        s_s = ",".join(f"{x:g}" for x in s)
        e_s = ",".join(f"{x:g}" for x in e)
        rpp_lines.append(f"{ilvl}|{g_s}|{s_s}|{e_s}")

    item_lines: List[str] = []
    for iid in sorted(armory_items):
        it = armory_items[iid]
        st = format_stats_str(it["stats"])
        sp_val = it.get("sellPrice")
        sp_str = "" if sp_val is None else str(int(sp_val))
        item_lines.append(
            f"{it['id']}|{it['name']}|{it['reqLv']}|{it['ilvl']}|{it['q']}|"
            f"{it['cid']}|{it['sub']}|{it['inv']}|{it['bop']}|{it['allowClass']}|"
            f"{it['icon']}|{it['setID']}|{it['profSkill']}|{it['profReq']}|"
            f"{it.get('dynFlags', 0)}|{st}|{it.get('useText', '')}|{sp_str}"
        )

    suffix_lines: List[str] = []
    for suf_id in sorted(suffix_to_bls):
        nm = name_desc_map.get(suf_id, "")
        default_bl = suffix_to_bls[suf_id][0]
        suffix_lines.append(f"S|{suf_id}|{nm}|{default_bl}")
    for bl_id in sorted(bl_to_suffix):
        suf_id = bl_to_suffix[bl_id]
        pairs = ",".join(f"{st}:{pe}" for st, pe in bl_to_stat_pairs.get(bl_id, []))
        suffix_lines.append(f"B|{bl_id}|{suf_id}|{pairs}")

    item_suffix_lines: List[str] = []
    for pidx, pool in enumerate(pools_ordered, 1):
        bls_s = ",".join(str(b) for b in pool)
        item_suffix_lines.append(f"P|{pidx}|{bls_s}")
    for iid in sorted(item_pool_idx):
        item_suffix_lines.append(f"I|{iid}|{item_pool_idx[iid]}")

    craft_pool_lines: List[str] = []
    for iid in sorted(craft_pools):
        bls = craft_pools[iid]
        bls_s = ",".join(str(b) for b in bls)
        craft_pool_lines.append(f"{iid}|{len(bls)}|{bls_s}")

    set_lines: List[str] = []
    for s in armory_sets:
        items_s = ",".join(str(x) for x in s["items"])
        bonuses_s = "~".join(f"{th}^{spid}^{txt}" for th, spid, txt in s["bonuses"])
        set_lines.append(f"{s['setID']}|{s['name']}|{items_s}|{bonuses_s}")

    ench_lines: List[str] = []
    for e in armory_enchants:
        st = format_stats_str(e["stats"])
        ench_lines.append(
            f"{e['enchantID']}|{e['name']}|{e['classID']}|{e['invTypeMask']}|"
            f"{e['subClassMask']}|{e['recipeSpellID']}|{e['itemID']}|"
            f"{e['reqSkill']}|{e['prof']}|{e.get('bop', 0)}|{st}|{e['text']}"
        )

    out: List[str] = [
        "-- MerchantMaster: Static Forever Armory & Spell-School Catalog",
        f"-- Auto-generated by tools/build_armory_data.py (WoW: Forever DB2 build {build})",
        f"-- Items: {len(armory_items)} | Suffixes: {len(suffix_to_bls)} | BonusLists: {len(bl_to_suffix)} | CraftPools: {len(craft_pools)} | Sets: {len(armory_sets)} | Enchants: {len(armory_enchants)}",
        "-- Clean-room data generated from WoW: Forever DB2 exports and Data_Recipes.lua.",
        "",
        "local _, ns = ...",
        "",
        "local ArmoryData = {}",
        "ns.ArmoryData = ArmoryData",
        "",
    ]

    out.extend(_emit_chunked_array("RAW_RPP", rpp_lines, chunk_size=300))
    out.append("")
    out.extend(_emit_chunked_array("RAW_ITEMS", item_lines, chunk_size=CHUNK_SIZE))
    out.append("")
    out.extend(_emit_chunked_array("RAW_SUFFIXES", suffix_lines, chunk_size=200))
    out.append("")
    out.extend(_emit_chunked_array("RAW_ITEM_SUFFIXES", item_suffix_lines, chunk_size=250))
    out.append("")
    out.extend(_emit_chunked_array("RAW_CRAFT_POOLS", craft_pool_lines, chunk_size=100))
    out.append("")
    out.extend(_emit_chunked_array("RAW_SETS", set_lines, chunk_size=100))
    out.append("")
    out.extend(_emit_chunked_array("RAW_ENCHANTS", ench_lines, chunk_size=100))
    out.append("")

    # Auto-generated DB2 ItemSparse median vendor sell prices (copper) by [levelBracket][kind]
    medians = sell_price_medians or compute_sell_price_medians(armory_items)
    out.append("ArmoryData.SELL_PRICE_MEDIANS = {")
    for brk in SELL_PRICE_BRACKETS:
        row = medians.get(brk, {})
        parts = ", ".join(f"{kind} = {int(row.get(kind, 0))}" for kind in SELL_PRICE_KINDS)
        out.append(f'\t["{brk}"] = {{ {parts} }},')
    out.append("}")
    out.append("")

    # Runtime lazy decoder & public API (pure Lua 5.1, ASCII-only)
    out.append(LUA_RUNTIME_FOOTER.strip())
    out.append("")

    text = "\n".join(out)
    # Final ASCII enforcement
    bad = [ord(ch) for ch in text if ord(ch) >= 128]
    if bad:
        raise RuntimeError(f"Non-ASCII byte(s) detected in generated ArmoryData.lua: {bad[:10]}")
    return text


LUA_RUNTIME_FOOTER = r'''
local INV_TO_EQUIPLOC = {
	[1] = "INVTYPE_HEAD",
	[2] = "INVTYPE_NECK",
	[3] = "INVTYPE_SHOULDER",
	[5] = "INVTYPE_CHEST",
	[6] = "INVTYPE_WAIST",
	[7] = "INVTYPE_LEGS",
	[8] = "INVTYPE_FEET",
	[9] = "INVTYPE_WRIST",
	[10] = "INVTYPE_HAND",
	[11] = "INVTYPE_FINGER",
	[12] = "INVTYPE_TRINKET",
	[13] = "INVTYPE_WEAPON",
	[14] = "INVTYPE_SHIELD",
	[15] = "INVTYPE_RANGED",
	[16] = "INVTYPE_CLOAK",
	[17] = "INVTYPE_2HWEAPON",
	[20] = "INVTYPE_ROBE",
	[21] = "INVTYPE_WEAPONMAINHAND",
	[22] = "INVTYPE_WEAPONOFFHAND",
	[23] = "INVTYPE_HOLDABLE",
	[25] = "INVTYPE_THROWN",
	[26] = "INVTYPE_RANGEDRIGHT",
	[28] = "INVTYPE_RELIC",
}

local EQUIPLOC_TO_INV = {}
for inv, loc in pairs(INV_TO_EQUIPLOC) do
	EQUIPLOC_TO_INV[loc] = inv
end

local INV_TO_RPP_SLOT = {
	[1] = 1, [5] = 1, [7] = 1, [17] = 1, [20] = 1,
	[3] = 2, [6] = 2, [8] = 2, [10] = 2, [12] = 2,
	[2] = 3, [9] = 3, [11] = 3, [14] = 3, [16] = 3, [23] = 3,
	[13] = 4, [15] = 4, [21] = 4, [22] = 4, [26] = 4,
	[25] = 5, [28] = 5,
}

local STAT_ID_TO_KEY = {
	[3] = "agi", [4] = "str", [5] = "int", [6] = "spi", [7] = "sta",
	[12] = "def", [13] = "dodge", [14] = "parry", [15] = "block",
	[31] = "hit", [32] = "crit", [36] = "haste", [37] = "expertise", [38] = "ap", [39] = "rap",
	[43] = "mp5", [45] = "sp", [46] = "hp5", [47] = "spPen",
	[51] = "fireRes", [52] = "frostRes", [54] = "shadowRes", [55] = "natureRes", [56] = "arcaneRes",
	[84] = "holy", [85] = "fire", [86] = "nature", [87] = "frost", [88] = "shadow", [89] = "arcane",
	[127] = "undeadAp", [128] = "undeadAp", [135] = "undeadSp", [136] = "undeadSp",
}

local ZERO_STATS = {
	sp = 0, shadow = 0, fire = 0, frost = 0, arcane = 0, nature = 0, holy = 0, heal = 0,
	int = 0, sta = 0, spi = 0, str = 0, agi = 0,
	hit = 0, crit = 0, haste = 0, expertise = 0, ap = 0, rap = 0,
	def = 0, dodge = 0, parry = 0, block = 0,
	mp5 = 0, hp5 = 0, spPen = 0, undeadSp = 0, undeadAp = 0, dps = 0, wandDps = 0,
	fireRes = 0, frostRes = 0, shadowRes = 0, natureRes = 0, arcaneRes = 0,
}
local STATS_MT = { __index = ZERO_STATS }
local EMPTY_STATS = setmetatable({}, {
	__index = ZERO_STATS,
	__newindex = function()
		error("ArmoryData: EMPTY_STATS is read-only", 2)
	end,
})

local WEAPON_EQUIPLOCS = {
	INVTYPE_WEAPON = true,
	INVTYPE_2HWEAPON = true,
	INVTYPE_WEAPONMAINHAND = true,
	INVTYPE_WEAPONOFFHAND = true,
	INVTYPE_RANGED = true,
	INVTYPE_RANGEDRIGHT = true,
	INVTYPE_THROWN = true,
}

local FALLBACK_SUBCLASSES = {
	INVTYPE_SHIELD = { 6 },
	INVTYPE_2HWEAPON = { 1, 5, 6, 8, 10 },
	INVTYPE_WEAPON = { 0, 4, 7, 13, 15 },
	INVTYPE_WEAPONMAINHAND = { 0, 4, 7, 13, 15 },
	INVTYPE_WEAPONOFFHAND = { 0, 4, 7, 13, 15 },
	INVTYPE_RANGED = { 2, 3, 18 },
	INVTYPE_RANGEDRIGHT = { 3, 18, 19 },
}

local pairs = pairs
local type = type
local tonumber = tonumber
local tostring = tostring
local setmetatable = setmetatable
local rawget = rawget
local rawset = rawset
local error = error
local sfind = string.find
local ssub = string.sub
local sbyte = string.byte
local mfloor = math.floor
local mmin = math.min
local mmax = math.max

local loaded = false
local suffixesLoaded = false
local setsLoaded = false
local enchantsLoaded = false
local stepStage = 1
local stepChunkIdx = 1
local stepArrLen = nil
local stepTotalChunks = 0
local stepDoneChunks = 0
local rppByIlvl = {}
local itemsByID = {}
local suffixNames = {}
local suffixDefaultBL = {}
local blToSuffix = {}
local blStatPairs = {}
local suffixPools = {}
local itemPoolIdx = {}
local craftPoolRaw = {}
local craftPoolCache = {}
local setsByID = {}
local setByItemID = {}
local enchantsList = {}
local enchantsByID = {}
local enchantsByEIDList = {}

local function readable(v)
	local isSec = _G.issecretvalue
	if isSec and isSec(v) then return false end
	if type(v) == "table" then
		local isSecTbl = _G.issecrettable
		if isSecTbl and isSecTbl(v) then return false end
	end
	return true
end

local function roundHalfUp(v)
	if v >= 0 then
		return mfloor(v + 0.5)
	end
	return -mfloor((-v) + 0.5)
end

local function hasBit(mask, bitIdx)
	if not mask or mask <= 0 or not bitIdx or bitIdx < 0 then
		return false
	end
	local p = 2 ^ bitIdx
	return mfloor(mask / p) % 2 == 1
end

local function splitCSVNums(str)
	local out = {}
	if not str or str == "" then return out end
	local len = #str
	local pos = 1
	local nOut = 0
	while pos <= len do
		local comma = sfind(str, ",", pos, true)
		local segEnd = comma and (comma - 1) or len
		local n = tonumber(ssub(str, pos, segEnd))
		if n then
			nOut = nOut + 1
			out[nOut] = n
		end
		if not comma then break end
		pos = comma + 1
	end
	return out
end

local function parseStatsRange(str, startPos, endPos)
	if not str or startPos > endPos then
		return EMPTY_STATS
	end
	local stats = nil
	local pos = startPos
	while pos <= endPos do
		local comma = sfind(str, ",", pos, true)
		local segEnd = (comma and comma <= endPos) and (comma - 1) or endPos
		local eq = sfind(str, "=", pos, true)
		if eq and eq > pos and eq < segEnd then
			local n = tonumber(ssub(str, eq + 1, segEnd))
			if n and n ~= 0 then
				if not stats then stats = {} end
				stats[ssub(str, pos, eq - 1)] = n
			end
		end
		if not comma or comma > endPos then break end
		pos = comma + 1
	end
	if not stats then
		return EMPTY_STATS
	end
	return setmetatable(stats, STATS_MT)
end

local function parseStatsStr(str)
	if not str or str == "" then
		return EMPTY_STATS
	end
	return parseStatsRange(str, 1, #str)
end

local function computeBudget(ilvl, quality, invType)
	local row = rppByIlvl[ilvl]
	if not row then return 0 end
	local slotIdx = INV_TO_RPP_SLOT[invType] or 3
	if quality >= 4 then
		return row.e[slotIdx] or 0
	elseif quality == 3 then
		return row.s[slotIdx] or 0
	end
	return row.g[slotIdx] or 0
end

local function computeBonusStats(item, blID, overrideIlvl)
	local pairsList = blStatPairs[blID]
	if not pairsList then return nil end
	local ilvl = (overrideIlvl and overrideIlvl > 0) and overrideIlvl or item.ilvl
	local budget = computeBudget(ilvl, item.q, item._inv)
	local stats = {}
	local rawHeal, rawDmg = 0, 0
	for i = 1, #pairsList, 2 do
		local stID = pairsList[i]
		local pct = pairsList[i + 1]
		local val = roundHalfUp(budget * pct / 10000)
		if val ~= 0 then
			if stID == 41 then
				rawHeal = rawHeal + val
			elseif stID == 42 then
				rawDmg = rawDmg + val
			else
				local k = STAT_ID_TO_KEY[stID]
				if k then
					stats[k] = (stats[k] or 0) + val
				end
			end
		end
	end
	if rawDmg > 0 then
		stats.sp = (stats.sp or 0) + rawDmg
	end
	if rawHeal > 0 then
		local extra = rawDmg > 0 and (rawHeal - rawDmg) or rawHeal
		if extra > 0 then
			stats.heal = (stats.heal or 0) + extra
		end
	end
	return setmetatable(stats, STATS_MT)
end

function ArmoryData.IsLoaded()
	return loaded
end

function ArmoryData.EnsureSuffixesLoaded()
	if suffixesLoaded then return true end
	suffixesLoaded = true

	-- Suffixes & BonusLists (~0.5 ms lightweight decode for AH scan link resolution)
	if RAW_SUFFIXES then
		for c = 1, #RAW_SUFFIXES do
			local chunk = RAW_SUFFIXES[c]
			local len = #chunk
			local pos = 1
			while pos <= len do
				local nl = sfind(chunk, "\n", pos, true)
				local lineEnd = nl and (nl - 1) or len
				if lineEnd > pos then
					local kind = sbyte(chunk, pos)
					if kind == 83 then -- "S"
						local p1 = sfind(chunk, "|", pos + 2, true)
						local p2 = p1 and sfind(chunk, "|", p1 + 1, true)
						if p2 and p2 <= lineEnd then
							local suf = tonumber(ssub(chunk, pos + 2, p1 - 1))
							if suf then
								suffixNames[suf] = ssub(chunk, p1 + 1, p2 - 1)
								suffixDefaultBL[suf] = tonumber(ssub(chunk, p2 + 1, lineEnd))
							end
						end
					elseif kind == 66 then -- "B"
						local p1 = sfind(chunk, "|", pos + 2, true)
						local p2 = p1 and sfind(chunk, "|", p1 + 1, true)
						if p2 and p2 <= lineEnd then
							local bl = tonumber(ssub(chunk, pos + 2, p1 - 1))
							local suf = tonumber(ssub(chunk, p1 + 1, p2 - 1))
							if bl and suf then
								blToSuffix[bl] = suf
								local list = {}
								local nList = 0
								local sp = p2 + 1
								while sp <= lineEnd do
									local comma = sfind(chunk, ",", sp, true)
									local segEnd = (comma and comma <= lineEnd) and (comma - 1) or lineEnd
									local colon = sfind(chunk, ":", sp, true)
									if colon and colon > sp and colon < segEnd then
										local st = tonumber(ssub(chunk, sp, colon - 1))
										local pe = tonumber(ssub(chunk, colon + 1, segEnd))
										if st and pe then
											nList = nList + 1
											list[nList] = st
											nList = nList + 1
											list[nList] = pe
										end
									end
									if not comma or comma > lineEnd then break end
									sp = comma + 1
								end
								blStatPairs[bl] = list
							end
						end
					end
				end
				if not nl then break end
				pos = nl + 1
			end
		end
	end

	if RAW_ITEM_SUFFIXES then
		for c = 1, #RAW_ITEM_SUFFIXES do
			local chunk = RAW_ITEM_SUFFIXES[c]
			local len = #chunk
			local pos = 1
			while pos <= len do
				local nl = sfind(chunk, "\n", pos, true)
				local lineEnd = nl and (nl - 1) or len
				if lineEnd > pos then
					local kind = sbyte(chunk, pos)
					if kind == 80 then -- "P"
						local p1 = sfind(chunk, "|", pos + 2, true)
						if p1 and p1 <= lineEnd then
							local pIdx = tonumber(ssub(chunk, pos + 2, p1 - 1))
							if pIdx then
								local map = {}
								local sp = p1 + 1
								while sp <= lineEnd do
									local comma = sfind(chunk, ",", sp, true)
									local segEnd = (comma and comma <= lineEnd) and (comma - 1) or lineEnd
									local bl = tonumber(ssub(chunk, sp, segEnd))
									if bl then
										local suf = blToSuffix[bl]
										if suf then
											map[suf] = bl
										end
									end
									if not comma or comma > lineEnd then break end
									sp = comma + 1
								end
								suffixPools[pIdx] = map
							end
						end
					elseif kind == 73 then -- "I"
						local p1 = sfind(chunk, "|", pos + 2, true)
						if p1 and p1 <= lineEnd then
							local id = tonumber(ssub(chunk, pos + 2, p1 - 1))
							local pIdx = tonumber(ssub(chunk, p1 + 1, lineEnd))
							if id and pIdx then
								itemPoolIdx[id] = pIdx
							end
						end
					end
				end
				if not nl then break end
				pos = nl + 1
			end
		end
	end

	RAW_SUFFIXES = nil
	RAW_ITEM_SUFFIXES = nil
	return true
end

local function decodeRppChunk(chunk)
	local len = #chunk
	local pos = 1
	while pos <= len do
		local nl = sfind(chunk, "\n", pos, true)
		local lineEnd = nl and (nl - 1) or len
		if lineEnd >= pos then
			local p1 = sfind(chunk, "|", pos, true)
			local p2 = p1 and sfind(chunk, "|", p1 + 1, true)
			local p3 = p2 and sfind(chunk, "|", p2 + 1, true)
			if p3 and p3 <= lineEnd then
				local ilvl = tonumber(ssub(chunk, pos, p1 - 1))
				if ilvl then
					rppByIlvl[ilvl] = {
						g = splitCSVNums(ssub(chunk, p1 + 1, p2 - 1)),
						s = splitCSVNums(ssub(chunk, p2 + 1, p3 - 1)),
						e = splitCSVNums(ssub(chunk, p3 + 1, lineEnd)),
					}
				end
			end
		end
		if not nl then break end
		pos = nl + 1
	end
end

local ITEM_DEFAULTS = {
	reqLv = 0,
	ilvl = 0,
	q = 0,
	cid = 0,
	sub = 0,
	_inv = 0,
	equipLoc = "",
	bop = false,
	allowClass = -1,
	icon = 0,
	setID = 0,
	profSkill = 0,
	profReq = 0,
	dynFlags = 0,
	stats = EMPTY_STATS,
}
local ITEM_STATIC_MT = { __index = ITEM_DEFAULTS }
local ITEM_LAZY_MT = {
	__index = function(t, k)
		if k == "stats" then
			local raw = rawget(t, "_statS")
			local s = raw and parseStatsStr(raw) or EMPTY_STATS
			rawset(t, "stats", s)
			rawset(t, "_statS", nil)
			setmetatable(t, ITEM_STATIC_MT)
			return s
		end
		return ITEM_DEFAULTS[k]
	end,
}

local function decodeItemChunk(chunk)
	local items = itemsByID
	local invMap = INV_TO_EQUIPLOC
	local staticMT = ITEM_STATIC_MT
	local lazyMT = ITEM_LAZY_MT
	local len = #chunk
	local pos = 1
	while pos <= len do
		local nl = sfind(chunk, "\n", pos, true)
		local lineEnd = nl and (nl - 1) or len
		if lineEnd >= pos then
			local p1 = sfind(chunk, "|", pos, true)
			if p1 and p1 <= lineEnd then
				local id
				local idLen = p1 - pos
				if idLen == 5 then
					local d1, d2, d3, d4, d5 = sbyte(chunk, pos, p1 - 1)
					id = (d1 - 48) * 10000 + (d2 - 48) * 1000 + (d3 - 48) * 100 + (d4 - 48) * 10 + (d5 - 48)
				elseif idLen == 4 then
					local d1, d2, d3, d4 = sbyte(chunk, pos, p1 - 1)
					id = (d1 - 48) * 1000 + (d2 - 48) * 100 + (d3 - 48) * 10 + (d4 - 48)
				elseif idLen == 6 then
					local d1, d2, d3, d4, d5, d6 = sbyte(chunk, pos, p1 - 1)
					id = (d1 - 48) * 100000 + (d2 - 48) * 10000 + (d3 - 48) * 1000 + (d4 - 48) * 100 + (d5 - 48) * 10 + (d6 - 48)
				else
					id = tonumber(ssub(chunk, pos, p1 - 1))
				end
				if id then
					local p2 = sfind(chunk, "|", p1 + 1, true)
					local p3 = p2 and sfind(chunk, "|", p2 + 1, true)
					local p4 = p3 and sfind(chunk, "|", p3 + 1, true)
					if p4 and p4 <= lineEnd then
						local q, cid, p5, p6
						local qb, pb5, cb, pb6 = sbyte(chunk, p4 + 1, p4 + 4)
						if pb5 == 124 and pb6 == 124 then
							q = qb - 48
							cid = cb - 48
							p5 = p4 + 2
							p6 = p4 + 4
						else
							p5 = sfind(chunk, "|", p4 + 1, true)
							p6 = p5 and sfind(chunk, "|", p5 + 1, true)
							q = p5 and (tonumber(ssub(chunk, p4 + 1, p5 - 1)) or 0) or 0
							cid = p6 and (tonumber(ssub(chunk, p5 + 1, p6 - 1)) or 0) or 0
						end
						local p7 = p6 and sfind(chunk, "|", p6 + 1, true)
						local p8 = p7 and sfind(chunk, "|", p7 + 1, true)
						if p8 and p8 <= lineEnd then
							local bop, p9
							local bopb, pb9 = sbyte(chunk, p8 + 1, p8 + 2)
							if pb9 == 124 then
								bop = (bopb == 49)
								p9 = p8 + 2
							else
								p9 = sfind(chunk, "|", p8 + 1, true)
								bop = p9 and (ssub(chunk, p8 + 1, p9 - 1) == "1") or false
							end
							local allowClass, p10
							if p9 then
								local ac1, ac2, ac3 = sbyte(chunk, p9 + 1, p9 + 3)
								if ac1 == 45 and ac2 == 49 and ac3 == 124 then
									allowClass = -1
									p10 = p9 + 3
								else
									p10 = sfind(chunk, "|", p9 + 1, true)
									allowClass = p10 and (tonumber(ssub(chunk, p9 + 1, p10 - 1)) or -1) or -1
								end
							end
							local p11 = p10 and sfind(chunk, "|", p10 + 1, true)
							if p11 and p11 <= lineEnd then
								local p15, setID, profSkill, profReq, dynFlags
								local t1, t2, t3, t4, t5, t6, t7, t8 = sbyte(chunk, p11 + 1, p11 + 8)
								if t1 == 48 and t2 == 124 and t3 == 48 and t4 == 124 and t5 == 48 and t6 == 124 and t7 == 48 and t8 == 124 then
									p15 = p11 + 8
								else
									local p12 = sfind(chunk, "|", p11 + 1, true)
									local p13 = p12 and sfind(chunk, "|", p12 + 1, true)
									local p14 = p13 and sfind(chunk, "|", p13 + 1, true)
									p15 = p14 and sfind(chunk, "|", p14 + 1, true)
									if p15 then
										if not (p12 - p11 == 2 and sbyte(chunk, p11 + 1) == 48) then
											setID = tonumber(ssub(chunk, p11 + 1, p12 - 1))
										end
										if not (p13 - p12 == 2 and sbyte(chunk, p12 + 1) == 48) then
											profSkill = tonumber(ssub(chunk, p12 + 1, p13 - 1))
										end
										if not (p14 - p13 == 2 and sbyte(chunk, p13 + 1) == 48) then
											profReq = tonumber(ssub(chunk, p13 + 1, p14 - 1))
										end
										if not (p15 - p14 == 2 and sbyte(chunk, p14 + 1) == 48) then
											dynFlags = tonumber(ssub(chunk, p14 + 1, p15 - 1))
										end
									end
								end
								local p16 = p15 and sfind(chunk, "|", p15 + 1, true)
								if p16 and p16 <= lineEnd then
									local sub = (p7 - p6 == 2) and (sbyte(chunk, p6 + 1) - 48) or (tonumber(ssub(chunk, p6 + 1, p7 - 1)) or 0)
									local inv = (p8 - p7 == 2) and (sbyte(chunk, p7 + 1) - 48) or (tonumber(ssub(chunk, p7 + 1, p8 - 1)) or 0)
									local reqLv
									if p3 - p2 == 3 then
										local r1, r2 = sbyte(chunk, p2 + 1, p2 + 2)
										reqLv = (r1 - 48) * 10 + (r2 - 48)
									elseif not (p3 - p2 == 2 and sbyte(chunk, p2 + 1) == 48) then
										reqLv = tonumber(ssub(chunk, p2 + 1, p3 - 1))
									end
									local ilvl
									if p4 - p3 == 3 then
										local i1, i2 = sbyte(chunk, p3 + 1, p3 + 2)
										ilvl = (i1 - 48) * 10 + (i2 - 48)
									else
										ilvl = tonumber(ssub(chunk, p3 + 1, p4 - 1)) or 0
									end
									local icon
									local icLen = p11 - p10 - 1
									if icLen == 6 then
										local c1, c2, c3, c4, c5, c6 = sbyte(chunk, p10 + 1, p11 - 1)
										icon = (c1 - 48) * 100000 + (c2 - 48) * 10000 + (c3 - 48) * 1000 + (c4 - 48) * 100 + (c5 - 48) * 10 + (c6 - 48)
									elseif icLen == 7 then
										local c1, c2, c3, c4, c5, c6, c7 = sbyte(chunk, p10 + 1, p11 - 1)
										icon = (c1 - 48) * 1000000 + (c2 - 48) * 100000 + (c3 - 48) * 10000 + (c4 - 48) * 1000 + (c5 - 48) * 100 + (c6 - 48) * 10 + (c7 - 48)
									else
										icon = tonumber(ssub(chunk, p10 + 1, p11 - 1)) or 0
									end
									local rawS = (p16 > p15 + 1) and ssub(chunk, p15 + 1, p16 - 1) or nil
									local rec = {
										id = id,
										name = ssub(chunk, p1 + 1, p2 - 1),
										reqLv = reqLv,
										ilvl = ilvl,
										q = q,
										cid = cid,
										sub = sub,
										_inv = inv,
										equipLoc = invMap[inv] or "",
										allowClass = allowClass,
										icon = icon,
										_statS = rawS,
									}
									if bop then rec.bop = true end
									if setID then rec.setID = setID end
									if profSkill then rec.profSkill = profSkill end
									if profReq then rec.profReq = profReq end
									if dynFlags then rec.dynFlags = dynFlags end
									local p17 = sfind(chunk, "|", p16 + 1, true)
									if p17 and p17 <= lineEnd then
										if p17 > p16 + 1 then rec.useText = ssub(chunk, p16 + 1, p17 - 1) end
										if p17 < lineEnd then
											local spv = tonumber(ssub(chunk, p17 + 1, lineEnd))
											if spv then rec.sellPrice = spv end
										end
									elseif p16 < lineEnd then
										rec.useText = ssub(chunk, p16 + 1, lineEnd)
									end
									if rawS then
										if cid == 2 and sub == 19 then
											local ps = parseStatsRange(chunk, p15 + 1, p16 - 1)
											rec.stats = ps
											rec._statS = nil
											local wd = ps.wandDps
											if wd and wd > 0 then rec.wandDps = wd end
											setmetatable(rec, staticMT)
										else
											setmetatable(rec, lazyMT)
										end
									else
										setmetatable(rec, staticMT)
									end
									items[id] = rec
								end
							end
						end
					end
				end
			end
		end
		if not nl then break end
		pos = nl + 1
	end
end

local function decodeCraftPoolChunk(chunk)
	for line in string.gmatch(chunk, "[^\n]+") do
		local idS, cntS, blsS = string.match(line, "^([^|]+)|([^|]+)|(.*)$")
		local id = tonumber(idS)
		if id then
			craftPoolRaw[id] = {
				count = tonumber(cntS) or 0,
				bls = splitCSVNums(blsS),
			}
		end
	end
end

local function decodeSetChunk(chunk)
	for line in string.gmatch(chunk, "[^\n]+") do
		local setS, name, itemsS, bonusesS = string.match(line, "^([^|]+)|([^|]*)|([^|]*)|(.*)$")
		local setID = tonumber(setS)
		if setID then
			local sItems = splitCSVNums(itemsS)
			local bonuses = {}
			if bonusesS and bonusesS ~= "" then
				for seg in string.gmatch(bonusesS, "[^~]+") do
					local thS, spS, txt = string.match(seg, "^([^%^]+)%^([^%^]+)%^(.*)$")
					local th = tonumber(thS)
					local spid = tonumber(spS)
					if th and spid then
						bonuses[#bonuses + 1] = {
							threshold = th,
							spellID = spid,
							text = txt or "",
						}
					end
				end
			end
			local rec = {
				setID = setID,
				name = name,
				items = sItems,
				bonuses = bonuses,
			}
			setsByID[setID] = rec
			for i = 1, #sItems do
				setByItemID[sItems[i]] = rec
			end
		end
	end
end

local function decodeEnchantChunk(chunk)
	for line in string.gmatch(chunk, "[^\n]+") do
		local eidS, name, cidS, invMS, subMS, recS, itemS, reqSkS, prof, bopS, statS, text =
			string.match(line, "^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|(.*)$")
		local eid = tonumber(eidS)
		if eid then
			local txt = text or ""
			local rec = {
				enchantID = eid,
				name = name,
				classID = tonumber(cidS) or -1,
				invTypeMask = tonumber(invMS) or 0,
				subClassMask = tonumber(subMS) or 0,
				recipeSpellID = tonumber(recS) or 0,
				itemID = tonumber(itemS) or 0,
				reqSkill = tonumber(reqSkS) or 0,
				prof = prof or "",
				bop = (bopS == "1"),
				stats = parseStatsStr(statS),
				text = txt,
				useText = (string.sub(txt, 1, 5) == "Proc:") and txt or nil,
			}
			enchantsList[#enchantsList + 1] = rec
			if not enchantsByID[eid] then
				enchantsByID[eid] = rec
			end
			local bucket = enchantsByEIDList[eid]
			if not bucket then
				bucket = {}
				enchantsByEIDList[eid] = bucket
			end
			bucket[#bucket + 1] = rec
		end
	end
end

local function ensureSetsLoaded()
	if setsLoaded then return true end
	setsLoaded = true
	if RAW_SETS then
		for c = 1, #RAW_SETS do
			local chunk = RAW_SETS[c]
			RAW_SETS[c] = nil
			if chunk then
				decodeSetChunk(chunk)
			end
		end
		RAW_SETS = nil
	end
	return true
end

local function ensureEnchantsLoaded()
	if enchantsLoaded then return true end
	enchantsLoaded = true
	if RAW_ENCHANTS then
		for c = 1, #RAW_ENCHANTS do
			local chunk = RAW_ENCHANTS[c]
			RAW_ENCHANTS[c] = nil
			if chunk then
				decodeEnchantChunk(chunk)
			end
		end
		RAW_ENCHANTS = nil
	end
	return true
end

local function decodeStep(budgetMs, syncAll)
	if loaded then return true, 1 end
	ArmoryData.EnsureSuffixesLoaded()

	if stepTotalChunks == 0 then
		stepTotalChunks = (RAW_RPP and #RAW_RPP or 0)
			+ (RAW_ITEMS and #RAW_ITEMS or 0)
			+ (RAW_CRAFT_POOLS and #RAW_CRAFT_POOLS or 0)
		if stepTotalChunks == 0 then
			stepTotalChunks = 1
		end
	end

	local hasProfiler = (not syncAll) and readable(_G.debugprofilestop) and type(_G.debugprofilestop) == "function"
	local startMs = hasProfiler and _G.debugprofilestop() or 0
	local chunksThisStep = 0
	local maxNoProfChunks = (not syncAll) and mmax(1, mfloor(budgetMs * 2)) or 0

	while stepStage <= 3 do
		local arr, fn
		if stepStage == 1 then
			arr, fn = RAW_RPP, decodeRppChunk
		elseif stepStage == 2 then
			arr, fn = RAW_ITEMS, decodeItemChunk
		else
			arr, fn = RAW_CRAFT_POOLS, decodeCraftPoolChunk
		end

		if not arr then
			stepArrLen = nil
			stepStage = stepStage + 1
			stepChunkIdx = 1
		else
			if stepArrLen == nil then
				stepArrLen = #arr
			end
			if stepChunkIdx > stepArrLen then
				if stepStage == 1 then RAW_RPP = nil
				elseif stepStage == 2 then RAW_ITEMS = nil
				elseif stepStage == 3 then RAW_CRAFT_POOLS = nil
				end
				stepArrLen = nil
				stepStage = stepStage + 1
				stepChunkIdx = 1
			else
				local chunk = arr[stepChunkIdx]
				arr[stepChunkIdx] = nil
				stepChunkIdx = stepChunkIdx + 1
				if chunk then
					fn(chunk)
				end
				stepDoneChunks = stepDoneChunks + 1
				chunksThisStep = chunksThisStep + 1

				if not syncAll then
					if hasProfiler then
						if (_G.debugprofilestop() - startMs) >= budgetMs then
							return false, mmin(0.99, stepDoneChunks / stepTotalChunks)
						end
					elseif chunksThisStep >= maxNoProfChunks then
						return false, mmin(0.99, stepDoneChunks / stepTotalChunks)
					end
				end
			end
		end
	end

	loaded = true
	return true, 1
end

function ArmoryData.EnsureLoadedStep(budgetMs)
	if loaded then return true, 1 end
	local b = (readable(budgetMs) and type(budgetMs) == "number" and budgetMs > 0) and budgetMs or 3.5
	return decodeStep(b, false)
end

function ArmoryData.EnsureLoaded()
	if loaded then return true end
	decodeStep(0, true)
	return true
end

function ArmoryData.GetBaseItemLevel(itemID)
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
	local id = math.floor(itemID)
	if loaded then
		local rec = itemsByID[id]
		return rec and rec.ilvl or nil
	end
	local deMeta = ns.DE_ITEM_META
	if type(deMeta) == "table" then
		local m = deMeta[id]
		if type(m) == "table" and type(m.ilvl) == "number" and m.ilvl > 0 then
			return m.ilvl
		end
	end
	local packed = ns.DE_EQUIP_PACKED
	if type(packed) == "table" then
		local p = packed[id]
		if type(p) == "number" and p > 0 then
			return math.floor(p / 8) % 512
		end
	end
	return nil
end

function ArmoryData.GetSellPriceIfLoaded(itemID)
	if not loaded then return nil, nil end
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil, nil end
	local rec = itemsByID[mfloor(itemID)]
	if not rec then return nil, nil end
	return rec.sellPrice, rec.dynFlags or 0
end

function ArmoryData.GetItem(itemID)
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
	ArmoryData.EnsureLoaded()
	return itemsByID[math.floor(itemID)]
end

function ArmoryData.GetAllItems()
	ArmoryData.EnsureLoaded()
	return itemsByID
end

function ArmoryData.GetSuffixName(suffixID)
	if not readable(suffixID) or type(suffixID) ~= "number" or suffixID == 0 then return nil end
	ArmoryData.EnsureSuffixesLoaded()
	return suffixNames[math.floor(suffixID)]
end

local DEBUG_SUFFIX_IDS = { [14454] = true }
local canonicalSuffixesCache = nil

function ArmoryData.GetCanonicalSuffixes()
	ArmoryData.EnsureSuffixesLoaded()
	if not canonicalSuffixesCache then
		local seen = {}
		local list = {}
		local n = 0
		for sufID, name in pairs(suffixNames) do
			if not DEBUG_SUFFIX_IDS[sufID] and type(name) == "string" and name ~= "" and not seen[name] then
				seen[name] = true
				n = n + 1
				list[n] = name
			end
		end
		table.sort(list)
		canonicalSuffixesCache = list
	end
	local copy = {}
	for i = 1, #canonicalSuffixesCache do
		copy[i] = canonicalSuffixesCache[i]
	end
	return copy
end

function ArmoryData.GetItemSuffixPool(itemID)
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
	ArmoryData.EnsureSuffixesLoaded()
	local pIdx = itemPoolIdx[mfloor(itemID)]
	return pIdx and suffixPools[pIdx] or nil
end

local function lookupBonusListID(itemID, suffixID)
	if not suffixID or suffixID == 0 then return nil end
	local pIdx = itemID and itemPoolIdx[itemID]
	if pIdx then
		local pool = suffixPools[pIdx]
		if pool and pool[suffixID] then
			return pool[suffixID]
		end
	end
	return suffixDefaultBL[suffixID]
end

function ArmoryData.GetSuffixStats(itemID, suffixID, overrideIlvl)
	if not readable(itemID) or not readable(suffixID) or not readable(overrideIlvl) then return nil end
	if type(itemID) ~= "number" or itemID <= 0 or type(suffixID) ~= "number" or suffixID == 0 then return nil end
	ArmoryData.EnsureLoaded()
	local id = math.floor(itemID)
	local suf = math.floor(suffixID)
	local item = itemsByID[id]
	if not item then return nil end
	local blID = lookupBonusListID(id, suf)
	if not blID then return nil end
	local ov = (type(overrideIlvl) == "number" and overrideIlvl > 0) and math.floor(overrideIlvl) or nil
	return computeBonusStats(item, blID, ov)
end

function ArmoryData.GetCraftSuffixPool(itemID)
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
	ArmoryData.EnsureLoaded()
	local id = math.floor(itemID)
	local cached = craftPoolCache[id]
	if cached ~= nil then
		return cached or nil
	end
	local raw = craftPoolRaw[id]
	local item = itemsByID[id]
	if not raw or not item then
		craftPoolCache[id] = false
		return nil
	end
	local list = {}
	for i = 1, #raw.bls do
		local blID = raw.bls[i]
		local sufID = blToSuffix[blID]
		if sufID then
			list[#list + 1] = {
				suffixID = sufID,
				bonusListID = blID,
				stats = computeBonusStats(item, blID, nil),
			}
		end
	end
	local pool = {
		count = raw.count,
		suffixes = list,
	}
	craftPoolCache[id] = pool
	return pool
end

function ArmoryData.BuildLink(itemID, itemLevel, suffixID)
	if not readable(itemID) or not readable(itemLevel) or not readable(suffixID) then return nil end
	if type(itemID) ~= "number" or itemID <= 0 then return nil end
	ArmoryData.EnsureSuffixesLoaded()
	local id = math.floor(itemID)
	local suf = (type(suffixID) == "number") and math.floor(suffixID) or 0
	if suf == 0 then
		return "item:" .. tostring(id)
	end
	local blID = lookupBonusListID(id, suf)
	if blID then
		return "item:" .. tostring(id) .. "::::::::::::1:" .. tostring(blID)
	end
	return "item:" .. tostring(id) .. "::::::" .. tostring(suf)
end

function ArmoryData.ResolveSuffixFromLink(link)
	if not readable(link) then return nil, nil, nil end
	if type(link) ~= "string" or link == "" then return nil, nil, nil end
	ArmoryData.EnsureSuffixesLoaded()
	local payload = string.match(link, "|Hitem:([^|]+)|h") or string.match(link, "^item:(.+)$")
	if not payload then return nil, nil, nil end

	local pos = 1
	local len = #payload
	local fieldIdx = 0
	local itemID = nil
	local legSuf = nil
	local numBonus = 0
	local bonusSuf = 0
	while pos <= len + 1 do
		local sep = string.find(payload, ":", pos, true)
		local fStart = pos
		local fEnd
		if sep then
			fEnd = sep - 1
			pos = sep + 1
		else
			fEnd = len
			pos = len + 2
		end
		fieldIdx = fieldIdx + 1
		if fieldIdx == 1 then
			itemID = tonumber(string.sub(payload, fStart, fEnd))
			if not itemID or itemID <= 0 then return nil, nil, nil end
		elseif fieldIdx == 7 then
			legSuf = tonumber(string.sub(payload, fStart, fEnd))
		elseif fieldIdx == 13 then
			numBonus = tonumber(string.sub(payload, fStart, fEnd)) or 0
			if numBonus <= 0 then
				break
			end
		elseif fieldIdx > 13 then
			local bl = tonumber(string.sub(payload, fStart, fEnd))
			if bl and blToSuffix[bl] then
				bonusSuf = blToSuffix[bl]
				break
			end
			if fieldIdx >= 13 + numBonus then
				break
			end
		end
	end

	local suffixID = (bonusSuf ~= 0) and bonusSuf or ((legSuf and legSuf ~= 0) and legSuf or 0)
	return itemID, 0, suffixID
end

function ArmoryData.GetSets()
	ensureSetsLoaded()
	return setsByID
end

function ArmoryData.GetSetForItem(itemID)
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
	ensureSetsLoaded()
	local id = mfloor(itemID)
	local rec = setByItemID[id]
	if rec then return rec end
	if not loaded then
		ArmoryData.EnsureLoaded()
	end
	local item = itemsByID[id]
	if item and item.setID and item.setID > 0 then
		return setsByID[item.setID]
	end
	return nil
end

local function enchantMatchesSlot(e, inv, targetClass, subNum, fallbackSubs)
	if e.classID ~= -1 and e.classID ~= targetClass then
		return false
	end
	if e.invTypeMask > 0 then
		local slotOK
		if inv == 5 or inv == 20 then
			slotOK = hasBit(e.invTypeMask, 5) or hasBit(e.invTypeMask, 20)
		else
			slotOK = hasBit(e.invTypeMask, inv)
		end
		if slotOK and subNum ~= nil and e.subClassMask > 0 then
			if inv == 16 and subNum == 5 then
				slotOK = hasBit(e.subClassMask, 5) or hasBit(e.subClassMask, 1) or hasBit(e.subClassMask, 0)
			else
				slotOK = hasBit(e.subClassMask, subNum)
			end
		end
		return slotOK
	elseif e.subClassMask > 0 then
		if subNum ~= nil then
			if inv == 16 and subNum == 5 then
				return hasBit(e.subClassMask, 1)
			end
			return hasBit(e.subClassMask, subNum)
		elseif fallbackSubs then
			for j = 1, #fallbackSubs do
				if hasBit(e.subClassMask, fallbackSubs[j]) then
					return true
				end
			end
		end
	end
	return false
end

function ArmoryData.GetEnchantByID(enchantID, equipLoc)
	if not readable(enchantID) or type(enchantID) ~= "number" or enchantID <= 0 then return nil end
	if not readable(equipLoc) then equipLoc = nil end
	ensureEnchantsLoaded()
	local eid = mfloor(enchantID)
	if type(equipLoc) == "string" and equipLoc ~= "" then
		local inv = EQUIPLOC_TO_INV[equipLoc]
		local bucket = inv and enchantsByEIDList[eid] or nil
		if bucket and #bucket > 1 then
			local targetClass = WEAPON_EQUIPLOCS[equipLoc] and 2 or 4
			local fallbackSubs = FALLBACK_SUBCLASSES[equipLoc]
			for i = 1, #bucket do
				if enchantMatchesSlot(bucket[i], inv, targetClass, nil, fallbackSubs) then
					return bucket[i]
				end
			end
		end
	end
	return enchantsByID[eid]
end

function ArmoryData.GetEnchantsForSlot(equipLoc, classID, subClassID)
	local out = {}
	if not readable(equipLoc) or not readable(classID) or not readable(subClassID) then return out end
	if type(equipLoc) ~= "string" or equipLoc == "" then return out end
	ensureEnchantsLoaded()
	local inv = EQUIPLOC_TO_INV[equipLoc]
	if not inv then return out end

	local targetClass = (type(classID) == "number") and classID or nil
	if targetClass == nil then
		targetClass = WEAPON_EQUIPLOCS[equipLoc] and 2 or 4
	end
	local subNum = (type(subClassID) == "number") and subClassID or nil
	local fallbackSubs = (subNum == nil) and FALLBACK_SUBCLASSES[equipLoc] or nil

	for i = 1, #enchantsList do
		local e = enchantsList[i]
		if enchantMatchesSlot(e, inv, targetClass, subNum, fallbackSubs) then
			out[#out + 1] = e
		end
	end
	return out
end
'''


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Build MerchantMaster ArmoryData.lua from Forever DB2 CSVs.")
    parser.add_argument("--build", default=DEFAULT_BUILD, help=f"Wago DB2 build (default {DEFAULT_BUILD})")
    parser.add_argument("--output", default=str(DEFAULT_OUTPUT_PATH), help="Output Lua file path")
    parser.add_argument("--cache-dir", default="", help="Optional local DB2 CSV cache directory")
    parser.add_argument("--offline", action="store_true", help="Use cached DB2 CSVs only (no network)")
    parser.add_argument("--refresh", action="store_true", help="Re-fetch DB2 CSVs from wago.tools")
    parser.add_argument("--check", action="store_true", help="Run verification checks without writing output")
    args = parser.parse_args(argv)

    cdir = Path(args.cache_dir) if args.cache_dir else default_cache_dir()
    summary = build_armory_data(
        build=args.build,
        output_path=Path(args.output),
        cache_dir=cdir,
        offline=args.offline,
        refresh=args.refresh,
        write=not args.check,
    )
    print(json.dumps(summary, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
