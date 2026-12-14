"""Generate Data_BoECatalog.lua (static standalone BoE Equipment Flipper DB).

Clean-room offline generator built strictly from ArmoryData.lua using Python stdlib
only (zero network calls). Pre-filters strictly to flippable Uncommon+ (q >= 2)
BoE armor/weapons/jewelry/ranged/shields, pre-bakes categories, brackets,
comparable slots, backfilled vendor-sell prices, craft pool counts, 9-bit
wearable class masks, and static demand for fixed-stat BoEs so EquipFlipperEngine
never needs to decode the 10,195-item ArmoryData catalog or invoke ArmoryEngine.
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path
import re
import sys
from typing import Any, Dict, List, Optional, Tuple

TOOLS_DIR = Path(__file__).resolve().parent
MM_ROOT = TOOLS_DIR.parent
DEFAULT_INPUT_PATH = MM_ROOT / "ArmoryData.lua"
DEFAULT_OUTPUT_PATH = MM_ROOT / "Data_BoECatalog.lua"
CHUNK_SIZE = 150

INV_TO_EQUIPLOC: Dict[int, str] = {
    1: "INVTYPE_HEAD",
    2: "INVTYPE_NECK",
    3: "INVTYPE_SHOULDER",
    5: "INVTYPE_CHEST",
    6: "INVTYPE_WAIST",
    7: "INVTYPE_LEGS",
    8: "INVTYPE_FEET",
    9: "INVTYPE_WRIST",
    10: "INVTYPE_HAND",
    11: "INVTYPE_FINGER",
    12: "INVTYPE_TRINKET",
    13: "INVTYPE_WEAPON",
    14: "INVTYPE_SHIELD",
    15: "INVTYPE_RANGED",
    16: "INVTYPE_CLOAK",
    17: "INVTYPE_2HWEAPON",
    20: "INVTYPE_ROBE",
    21: "INVTYPE_WEAPONMAINHAND",
    22: "INVTYPE_WEAPONOFFHAND",
    23: "INVTYPE_HOLDABLE",
    25: "INVTYPE_THROWN",
    26: "INVTYPE_RANGEDRIGHT",
    28: "INVTYPE_RELIC",
}

COSMETIC_EQUIPLOCS = {
    "INVTYPE_BAG",
    "INVTYPE_BODY",
    "INVTYPE_TABARD",
    "INVTYPE_AMMO",
    "INVTYPE_QUIVER",
}

JEWELRY_EQUIPLOCS = {
    "INVTYPE_NECK",
    "INVTYPE_FINGER",
    "INVTYPE_TRINKET",
    "INVTYPE_CLOAK",
    "INVTYPE_HOLDABLE",
}

RANGED_EQUIPLOCS = {
    "INVTYPE_RANGED",
    "INVTYPE_RANGEDRIGHT",
    "INVTYPE_THROWN",
    "INVTYPE_RELIC",
}

WEAPON_1H_EQUIPLOCS = {
    "INVTYPE_WEAPON",
    "INVTYPE_WEAPONMAINHAND",
    "INVTYPE_WEAPONOFFHAND",
}

ARMOR_SUB_TO_CAT = {
    1: "cloth",
    2: "leather",
    3: "mail",
    4: "plate",
}

COMP_SLOT_MAP = {
    "INVTYPE_HEAD": "Head",
    "INVTYPE_NECK": "Neck",
    "INVTYPE_SHOULDER": "Shoulder",
    "INVTYPE_CHEST": "Chest",
    "INVTYPE_ROBE": "Chest",
    "INVTYPE_WAIST": "Waist",
    "INVTYPE_LEGS": "Legs",
    "INVTYPE_FEET": "Feet",
    "INVTYPE_WRIST": "Wrist",
    "INVTYPE_HAND": "Hands",
    "INVTYPE_FINGER": "Finger",
    "INVTYPE_TRINKET": "Trinket",
    "INVTYPE_CLOAK": "Back",
    "INVTYPE_WEAPON": "1H_MH",
    "INVTYPE_WEAPONMAINHAND": "1H_MH",
    "INVTYPE_WEAPONOFFHAND": "Weapon_OH",
    "INVTYPE_2HWEAPON": "2H",
    "INVTYPE_SHIELD": "Shield",
    "INVTYPE_HOLDABLE": "Holdable",
    "INVTYPE_RANGED": "Bow",
    "INVTYPE_THROWN": "Thrown",
    "INVTYPE_RELIC": "Relic",
}

RANGEDRIGHT_COMP_SLOTS = {
    3: "Gun",
    18: "Crossbow",
    19: "Wand",
}

# Fallback median vendor sell prices (matches ArmoryData.SELL_PRICE_MEDIANS)
SELL_PRICE_MEDIANS: Dict[str, Dict[str, int]] = {
    "1_19": {"weapon_2h": 1578, "weapon_1h": 917, "armor_heavy": 512, "jewelry": 1075, "armor_std": 358},
    "20_29": {"weapon_2h": 4963, "weapon_1h": 3450, "armor_heavy": 2634, "jewelry": 1632, "armor_std": 1372},
    "30_39": {"weapon_2h": 14577, "weapon_1h": 8725, "armor_heavy": 5915, "jewelry": 3675, "armor_std": 3424},
    "40_49": {"weapon_2h": 31725, "weapon_1h": 17892, "armor_heavy": 9558, "jewelry": 6322, "armor_std": 6434},
    "50_59": {"weapon_2h": 54578, "weapon_1h": 31412, "armor_heavy": 19888, "jewelry": 8988, "armor_std": 12813},
    "60": {"weapon_2h": 96066, "weapon_1h": 53222, "armor_heavy": 31983, "jewelry": 7735, "armor_std": 21248},
}

CLASS_ORDER = (
    "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
    "SHAMAN", "MAGE", "WARLOCK", "DRUID",
)
CLASS_BITS = (1, 2, 4, 8, 16, 32, 64, 128, 256)
ROLE_ORDER = ("caster", "healer", "physical", "tank")
ROLE_BITS = {"caster": 1, "healer": 2, "physical": 4, "tank": 8}

CLASS_FILE_TO_ID = {
    "WARRIOR": 1,
    "PALADIN": 2,
    "HUNTER": 3,
    "ROGUE": 4,
    "PRIEST": 5,
    "SHAMAN": 7,
    "MAGE": 8,
    "WARLOCK": 9,
    "DRUID": 11,
}

DUAL_WIELD_CLASSES = {"WARRIOR", "ROGUE", "HUNTER"}
DUAL_WIELD_REQ_LV = {"ROGUE": 10, "WARRIOR": 20, "HUNTER": 20}

ARMOR_SUB_CLASSES = {
    2: {"DRUID", "ROGUE", "HUNTER", "SHAMAN", "PALADIN", "WARRIOR"},
    3: {"HUNTER", "SHAMAN", "PALADIN", "WARRIOR"},
    4: {"WARRIOR", "PALADIN"},
    6: {"WARRIOR", "PALADIN", "SHAMAN"},
    7: {"PALADIN"},
    8: {"DRUID"},
    9: {"SHAMAN"},
}

CLASS_WEAPON_SUBS = {
    "WARRIOR": {0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18},
    "PALADIN": {0, 1, 4, 5, 6, 7, 8},
    "HUNTER":  {0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18},
    "ROGUE":   {0, 2, 3, 4, 7, 13, 15, 16, 18},
    "PRIEST":  {4, 10, 15, 19},
    "SHAMAN":  {0, 1, 4, 5, 10, 13, 15},
    "MAGE":    {7, 10, 15, 19},
    "WARLOCK": {7, 10, 15, 19},
    "DRUID":   {4, 5, 6, 10, 13, 15},
}

CLASS_SCHOOL_ROLES = {
    "WARRIOR": (("melee", "physical"), ("tank", "tank")),
    "PALADIN": (("holy", "caster"), ("healing", "healer"), ("melee", "physical"), ("tank", "tank")),
    "HUNTER":  (("ranged", "physical"), ("melee", "physical")),
    "ROGUE":   (("melee", "physical"),),
    "PRIEST":  (("shadow", "caster"), ("holy", "caster"), ("healing", "healer")),
    "SHAMAN":  (("nature", "caster"), ("fire", "caster"), ("healing", "healer"), ("melee", "physical")),
    "MAGE":    (("frost", "caster"), ("fire", "caster"), ("arcane", "caster")),
    "WARLOCK": (("shadow", "caster"), ("fire", "caster")),
    "DRUID":   (("nature", "caster"), ("arcane", "caster"), ("healing", "healer"), ("melee", "physical"), ("tank", "tank")),
}

TANK_DEF_GUARD_CATS = {"jewelry", "weapon_1h", "weapon_2h", "ranged"}
ROLE_NORM_SCALE = {"caster": 0.65, "healer": 0.65, "physical": 1.10, "tank": 4.0}
SPELL_SCHOOL_SET = {"shadow", "fire", "frost", "arcane", "nature", "holy"}
MELEE_WEAPON_EQUIPLOCS = {
    "INVTYPE_WEAPON", "INVTYPE_2HWEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPONOFFHAND",
}
RANGED_WEAPON_EQUIPLOCS = {
    "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN",
}

ALL_MAX_PROFS_SKILLLINES = {
    171, 164, 333, 202, 165, 197, 186, 185, 129, 40,
    20219, 20222, 9788, 9787, 10656, 10658, 10660,
}

SKILLLINE_TO_PARENT = {
    20219: "engineering",
    20222: "engineering",
    9788: "blacksmithing",
    9787: "blacksmithing",
    10656: "leatherworking",
    10658: "leatherworking",
    10660: "leatherworking",
}


def extract_lua_string_array(text: str, var_name: str) -> List[str]:
    pattern = re.compile(rf"local\s+{re.escape(var_name)}\s*=\s*\{{(.*?)\n\}}", re.DOTALL)
    m = pattern.search(text)
    if not m:
        raise ValueError(f"Could not find {var_name} in {DEFAULT_INPUT_PATH}")
    body = m.group(1)
    chunks: List[str] = []
    for cm in re.finditer(r"(\[=*\[)(.*?)(\]=*\])", body, re.DOTALL):
        chunks.append(cm.group(2))
    if not chunks:
        raise ValueError(f"No long string chunks parsed for {var_name}")
    return chunks


def extract_sell_price_medians(text: str) -> Dict[str, Dict[str, int]]:
    m = re.search(r"ArmoryData\.SELL_PRICE_MEDIANS\s*=\s*\{(.*?)\n\}", text, re.DOTALL)
    if not m:
        return SELL_PRICE_MEDIANS
    out: Dict[str, Dict[str, int]] = {}
    for line in m.group(1).splitlines():
        bm = re.search(r'\["([^"]+)"\]\s*=\s*\{([^}]+)\}', line)
        if not bm:
            continue
        bkey = bm.group(1)
        row: Dict[str, int] = {}
        for kv in bm.group(2).split(","):
            km = re.match(r"\s*([a-zA-Z0-9_]+)\s*=\s*(\d+)\s*", kv)
            if km:
                row[km.group(1)] = int(km.group(2))
        if row:
            out[bkey] = row
    return out or SELL_PRICE_MEDIANS


def get_category(bop: bool, q: int, cid: int, sub: int, equip_loc: str) -> Optional[str]:
    if bop:
        return None
    if q < 2:
        return None
    if equip_loc in COSMETIC_EQUIPLOCS:
        return None
    if cid != 2 and cid != 4:
        return None
    if cid == 2 and sub in (14, 20):
        return None
    if cid == 4 and sub == 5:
        return None
    if equip_loc in JEWELRY_EQUIPLOCS:
        return "jewelry"
    if equip_loc == "INVTYPE_SHIELD" or (cid == 4 and sub == 6):
        return "shield"
    if equip_loc in RANGED_EQUIPLOCS or (cid == 4 and sub in (7, 8, 9)):
        return "ranged"
    if cid == 2 and equip_loc == "INVTYPE_2HWEAPON":
        return "weapon_2h"
    if cid == 2 and equip_loc in WEAPON_1H_EQUIPLOCS:
        return "weapon_1h"
    if cid == 4:
        return ARMOR_SUB_TO_CAT.get(sub)
    return None


def get_comp_slot(equip_loc: str, sub: int) -> str:
    if not equip_loc:
        return ""
    if equip_loc == "INVTYPE_RANGEDRIGHT":
        return RANGEDRIGHT_COMP_SLOTS.get(sub, "RangedRight")
    return COMP_SLOT_MAP.get(equip_loc, "")


def get_effective_req_level(req_lv: int, ilvl: int) -> int:
    if req_lv > 0:
        return req_lv
    if ilvl > 5:
        return max(1, min(60, ilvl - 5))
    return 1


def get_level_bracket(eff_lv: int) -> Tuple[str, str]:
    if eff_lv <= 19:
        return "1_19", "1-19"
    if eff_lv <= 29:
        return "20_29", "20-29"
    if eff_lv <= 39:
        return "30_39", "30-39"
    if eff_lv <= 49:
        return "40_49", "40-49"
    if eff_lv <= 59:
        return "50_59", "50-59"
    return "60", "60"


def get_sell_price_kind(cid: int, sub: int, equip_loc: str) -> str:
    if equip_loc == "INVTYPE_2HWEAPON":
        return "weapon_2h"
    if cid == 2 or equip_loc in ("INVTYPE_SHIELD", "INVTYPE_HOLDABLE"):
        return "weapon_1h"
    if cid == 4 and sub in (3, 4) and equip_loc in (
        "INVTYPE_HEAD", "INVTYPE_CHEST", "INVTYPE_LEGS", "INVTYPE_ROBE",
    ):
        return "armor_heavy"
    if equip_loc in ("INVTYPE_NECK", "INVTYPE_FINGER", "INVTYPE_TRINKET"):
        return "jewelry"
    return "armor_std"


def parse_stats_str(stat_s: str) -> Dict[str, float]:
    out: Dict[str, float] = {}
    if not stat_s:
        return out
    for seg in stat_s.split(","):
        if "=" not in seg:
            continue
        k, v_str = seg.split("=", 1)
        try:
            v = float(v_str)
        except ValueError:
            continue
        if v != 0:
            out[k] = v
    return out


def has_bit(mask: int, bit_idx: int) -> bool:
    if mask <= 0 or bit_idx < 0:
        return False
    return ((mask // (1 << bit_idx)) % 2) == 1


def is_wearable_for_static_demand(
    cf: str,
    eff_lv: int,
    allow_class: int,
    cid: int,
    sub: int,
    equip_loc: str,
    prof_skill: int,
) -> bool:
    class_id = CLASS_FILE_TO_ID[cf]
    if allow_class not in (0, -1):
        mask = allow_class
        if mask < 0:
            mask = (65536 + mask) if mask >= -65536 else (4294967296 + mask)
        if mask > 0 and not has_bit(mask, class_id - 1):
            return False
    if equip_loc == "INVTYPE_WEAPONOFFHAND" and cf not in DUAL_WIELD_CLASSES:
        return False
    if cid == 4:
        if equip_loc == "INVTYPE_CLOAK":
            if sub not in (0, 1, 5):
                return False
        elif sub in (0, 1):
            pass
        elif sub == 5:
            return False
        else:
            allowed = ARMOR_SUB_CLASSES.get(sub)
            if allowed is not None and cf not in allowed:
                return False
    elif cid == 2:
        allowed_w = CLASS_WEAPON_SUBS.get(cf)
        if allowed_w is not None and sub not in allowed_w:
            return False

    if cid == 4:
        if sub == 3 and cf in ("HUNTER", "SHAMAN") and eff_lv < 40:
            return False
        if sub == 4 and cf in ("WARRIOR", "PALADIN") and eff_lv < 40:
            return False
    if equip_loc == "INVTYPE_WEAPONOFFHAND":
        dw_req = DUAL_WIELD_REQ_LV.get(cf)
        if dw_req is not None and eff_lv < dw_req:
            return False
    if prof_skill > 0:
        if prof_skill not in ALL_MAX_PROFS_SKILLLINES and prof_skill not in SKILLLINE_TO_PARENT:
            return False
    return True


def compute_wearable_class_mask(
    eff_lv: int,
    allow_class: int,
    cid: int,
    sub: int,
    equip_loc: str,
    prof_skill: int,
) -> int:
    mask = 0
    for idx, cf in enumerate(CLASS_ORDER):
        if is_wearable_for_static_demand(cf, eff_lv, allow_class, cid, sub, equip_loc, prof_skill):
            mask |= CLASS_BITS[idx]
    return mask


def compute_school_power(
    stats: Dict[str, float],
    sk: str,
    equip_loc: str,
    sub: int,
) -> float:
    if sk in SPELL_SCHOOL_SET:
        return stats.get("sp", 0.0) + stats.get(sk, 0.0)
    if sk == "healing":
        return stats.get("sp", 0.0) + stats.get("heal", 0.0)
    if sk == "melee":
        base_pwr = stats.get("ap", 0.0) + 2.0 * stats.get("str", 0.0) + stats.get("agi", 0.0)
        allow_dps = (sub != 19) and (not equip_loc or equip_loc in MELEE_WEAPON_EQUIPLOCS)
        dps_mult = 7 if equip_loc == "INVTYPE_WEAPONOFFHAND" else 14
        school_pwr = math.floor(stats.get("dps", 0.0) * dps_mult) if allow_dps else 0
        return base_pwr + school_pwr
    if sk == "ranged":
        base_pwr = stats.get("rap", 0.0) + stats.get("ap", 0.0) + 2.0 * stats.get("agi", 0.0)
        allow_dps = (sub != 19) and (not equip_loc or equip_loc in RANGED_WEAPON_EQUIPLOCS)
        school_pwr = math.floor(stats.get("dps", 0.0) * 14) if allow_dps else 0
        return base_pwr + school_pwr
    if sk == "tank":
        base_pwr = stats.get("sta", 0.0) * 10.0
        school_pwr = (
            stats.get("def", 0.0) * 3.0
            + stats.get("dodge", 0.0) * 2.0
            + stats.get("parry", 0.0) * 2.0
            + stats.get("block", 0.0)
        )
        return base_pwr + school_pwr
    return stats.get("sp", 0.0)


def compute_static_demand_zero_suffix(
    eff_lv: int,
    cat: str,
    equip_loc: str,
    sub: int,
    wearable_mask: int,
    stats: Dict[str, float],
) -> Dict[str, Any]:
    has_def = (
        stats.get("def", 0.0)
        + stats.get("dodge", 0.0)
        + stats.get("parry", 0.0)
        + stats.get("block", 0.0)
    ) > 0
    has_special = (
        stats.get("hit", 0.0)
        + stats.get("spellHit", 0.0)
        + stats.get("crit", 0.0)
        + stats.get("spellCrit", 0.0)
        + stats.get("haste", 0.0)
        + stats.get("spellHaste", 0.0)
        + stats.get("mp5", 0.0)
    ) > 0

    min_power = max(3, math.floor(eff_lv * 0.25))
    min_tank_power = max(20, math.floor(eff_lv * 1.5))

    class_mask = 0
    role_mask = 0
    matched_classes_cnt = 0
    matched_role_set = set()
    school_powers: Dict[str, float] = {}
    matched_school_powers: Dict[str, float] = {}
    peak_ratio = 0.0
    peak_school = ""
    peak_role = ""
    is_cloth = cat == "cloth"
    needs_def_for_tank = cat in TANK_DEF_GUARD_CATS

    for ci, cf in enumerate(CLASS_ORDER):
        if (wearable_mask & CLASS_BITS[ci]) != 0:
            class_matched = False
            for sk, role in CLASS_SCHOOL_ROLES[cf]:
                if is_cloth and role in ("tank", "physical"):
                    continue
                if needs_def_for_tank and role == "tank" and not has_def:
                    continue
                pwr = school_powers.get(sk)
                if pwr is None:
                    pwr = compute_school_power(stats, sk, equip_loc, sub)
                    school_powers[sk] = pwr
                thresh = min_tank_power if role == "tank" else min_power
                if pwr >= thresh:
                    class_matched = True
                    matched_role_set.add(role)
                    prev_m = matched_school_powers.get(sk)
                    if prev_m is None or pwr > prev_m:
                        matched_school_powers[sk] = pwr
                    ratio = pwr / max(1.0, eff_lv * ROLE_NORM_SCALE[role])
                    if ratio > peak_ratio:
                        peak_ratio = ratio
                        peak_school = sk
                        peak_role = role
            if class_matched:
                class_mask |= CLASS_BITS[ci]
                matched_classes_cnt += 1

    matched_roles_cnt = 0
    for rname in ROLE_ORDER:
        if rname in matched_role_set:
            role_mask |= ROLE_BITS[rname]
            matched_roles_cnt += 1

    breadth_pts = min(40, matched_classes_cnt * 5 + matched_roles_cnt * 2)
    stat_pts = min(30, math.floor(peak_ratio * 20))
    return {
        "breadthPts": breadth_pts,
        "statPts": stat_pts,
        "matchedClasses": matched_classes_cnt,
        "matchedRoles": matched_roles_cnt,
        "classMask": class_mask,
        "roleMask": role_mask,
        "hasSpecialStats": has_special,
        "isPhysicalOrTank": ("physical" in matched_role_set or "tank" in matched_role_set),
        "peakRatio": peak_ratio,
        "peakSchool": peak_school,
        "peakRole": peak_role,
        "schoolPowers": school_powers,
        "matchedSchoolPowers": matched_school_powers,
    }


def format_num(val: float) -> str:
    if abs(val - round(val)) < 1e-9:
        return str(int(round(val)))
    return f"{val:.6g}"


def encode_kv_map(m: Dict[str, float]) -> str:
    if not m:
        return ""
    parts: List[str] = []
    for k in sorted(m.keys()):
        v = m[k]
        if v != 0:
            parts.append(f"{k}={format_num(v)}")
    return ",".join(parts)


def encode_sd0(sd: Dict[str, Any]) -> str:
    sp_str = encode_kv_map(sd["schoolPowers"])
    msp_str = encode_kv_map(sd["matchedSchoolPowers"])
    ratio_s = "0" if sd["peakRatio"] == 0 else f"{sd['peakRatio']:.7g}"
    if (
        sd["breadthPts"] == 0
        and sd["statPts"] == 0
        and sd["classMask"] == 0
        and sd["roleMask"] == 0
        and not sd["hasSpecialStats"]
        and not sd["isPhysicalOrTank"]
        and sp_str == ""
        and msp_str == ""
    ):
        return ""
    return ";".join([
        str(sd["breadthPts"]),
        str(sd["statPts"]),
        str(sd["matchedClasses"]),
        str(sd["matchedRoles"]),
        str(sd["classMask"]),
        str(sd["roleMask"]),
        "1" if sd["hasSpecialStats"] else "0",
        "1" if sd["isPhysicalOrTank"] else "0",
        ratio_s,
        sd["peakSchool"],
        sd["peakRole"],
        sp_str,
        msp_str,
    ])


def chunk_lua_lines(var_name: str, lines: List[str], chunk_size: int = CHUNK_SIZE) -> List[str]:
    out = [f"local {var_name} = {{"]
    for i in range(0, len(lines), chunk_size):
        chunk = "\n".join(lines[i : i + chunk_size])
        # Use [====[ ... ]====] delimiters cleanly unless sequence appears
        delim_open, delim_close = "[[", "]]"
        while delim_close in chunk or (chunk.endswith("]") and delim_close == "]]"):
            eqs = "=" * (len(delim_open) - 1)
            delim_open = f"[{eqs}["
            delim_close = f"]{eqs}]"
        out.append(f"{delim_open}{chunk}{delim_close},")
    out.append("}")
    return out


def build_boe_catalog(input_path: Path, output_path: Path) -> Dict[str, int]:
    src = input_path.read_text(encoding="ascii")
    raw_rpp = extract_lua_string_array(src, "RAW_RPP")
    raw_items = extract_lua_string_array(src, "RAW_ITEMS")
    raw_suffixes = extract_lua_string_array(src, "RAW_SUFFIXES")
    raw_item_suffixes = extract_lua_string_array(src, "RAW_ITEM_SUFFIXES")
    raw_craft_pools = extract_lua_string_array(src, "RAW_CRAFT_POOLS")
    medians = extract_sell_price_medians(src)

    craft_pool_counts: Dict[int, int] = {}
    for chunk in raw_craft_pools:
        for line in chunk.splitlines():
            if not line:
                continue
            parts = line.split("|")
            if len(parts) >= 2:
                try:
                    iid = int(parts[0])
                    cnt = int(parts[1])
                except ValueError:
                    continue
                if cnt > 1:
                    craft_pool_counts[iid] = cnt

    boe_lines: List[str] = []
    counts = {"total_in": 0, "boe_kept": 0, "fixed_sd": 0, "est_sell": 0}
    seen_ids = set()

    for chunk in raw_items:
        for line in chunk.splitlines():
            if not line:
                continue
            counts["total_in"] += 1
            parts = line.split("|")
            if len(parts) < 17:
                continue
            id_num = int(parts[0])
            name = parts[1]
            req_lv = int(parts[2] or "0")
            ilvl = int(parts[3] or "0")
            q = int(parts[4] or "0")
            cid = int(parts[5] or "0")
            sub = int(parts[6] or "0")
            inv = int(parts[7] or "0")
            bop = parts[8] == "1"
            allow_class = int(parts[9] or "-1")
            icon = int(parts[10] or "0")
            set_id = int(parts[11] or "0")
            prof_skill = int(parts[12] or "0")
            prof_req = int(parts[13] or "0")
            dyn_flags = int(parts[14] or "0")
            stat_s = parts[15]
            use_text = parts[16]
            sell_raw = int(parts[17]) if len(parts) > 17 and parts[17] != "" else 0

            equip_loc = INV_TO_EQUIPLOC.get(inv, "")
            cat = get_category(bop, q, cid, sub, equip_loc)
            if not cat or id_num in seen_ids:
                continue
            seen_ids.add(id_num)

            eff_lv = get_effective_req_level(req_lv, ilvl)
            bracket_key, _ = get_level_bracket(eff_lv)
            comp_slot = get_comp_slot(equip_loc, sub)
            pool_cnt = craft_pool_counts.get(id_num, 1)

            sell_is_est = 0
            sell_price = sell_raw
            if sell_price <= 0 and not (len(parts) > 17 and parts[17] == "0"):
                kind = get_sell_price_kind(cid, sub, equip_loc)
                est = medians.get(bracket_key, {}).get(kind, 0)
                if est > 0:
                    sell_price = est
                    sell_is_est = 1
                    counts["est_sell"] += 1
            if sell_is_est:
                sell_src_code = "1"
            elif len(parts) > 17 and parts[17] != "":
                sell_src_code = "0"
            else:
                sell_src_code = "2"

            wearable_mask = compute_wearable_class_mask(
                eff_lv, allow_class, cid, sub, equip_loc, prof_skill,
            )
            stats_map = parse_stats_str(stat_s)
            sd0 = compute_static_demand_zero_suffix(
                eff_lv, cat, equip_loc, sub, wearable_mask, stats_map,
            )
            sd0_str = encode_sd0(sd0)
            if sd0_str:
                counts["fixed_sd"] += 1

            counts["boe_kept"] += 1
            # Use "^" delimiter cleanly after verifying none of these fields contain "^"
            if use_text and "|" in use_text:
                use_text = use_text.replace("|", "/")
            fields = [
                str(id_num),
                name,
                str(req_lv),
                str(ilvl),
                str(q),
                str(cid),
                str(sub),
                str(inv),
                str(allow_class),
                str(icon),
                str(set_id),
                str(prof_skill),
                str(prof_req),
                str(dyn_flags),
                str(sell_price),
                sell_src_code,
                cat,
                comp_slot,
                str(eff_lv),
                bracket_key,
                str(pool_cnt),
                str(wearable_mask),
                stat_s,
                use_text,
                sd0_str,
            ]
            boe_lines.append("|".join(fields))

    rpp_lines = "\n".join(raw_rpp).splitlines()
    suf_lines = "\n".join(raw_suffixes).splitlines()
    # Filter item suffix pool links strictly to kept BoE IDs to shrink table further!
    kept_item_suf_lines: List[str] = []
    used_pool_idxs = set()
    parsed_item_pools: List[Tuple[int, int]] = []
    pool_defs: List[str] = []
    for chunk in raw_item_suffixes:
        for line in chunk.splitlines():
            if not line:
                continue
            if line.startswith("P|"):
                pool_defs.append(line)
            elif line.startswith("I|"):
                _, iid_s, pidx_s = line.split("|", 2)
                iid = int(iid_s)
                pidx = int(pidx_s)
                if iid in seen_ids:
                    used_pool_idxs.add(pidx)
                    parsed_item_pools.append((iid, pidx))
    for pl in pool_defs:
        pidx = int(pl.split("|", 2)[1])
        if pidx in used_pool_idxs:
            kept_item_suf_lines.append(pl)
    for iid, pidx in parsed_item_pools:
        kept_item_suf_lines.append(f"I|{iid}|{pidx}")

    lua_parts: List[str] = [
        "-- MerchantMaster: Standalone Flippable BoE Catalog & Pre-Baked Static Demand",
        f"-- Auto-generated by tools/build_boe_catalog.py from ArmoryData.lua ({counts['boe_kept']} q>=2 BoEs).",
        "-- Zero ArmoryData/ArmoryEngine coupling at runtime; lazy-decoded once on Equipment Flipper open.",
        "",
        "local _, ns = ...",
        "",
        "local BoECatalog = {}",
        "ns.BoECatalog = BoECatalog",
        "",
    ]
    lua_parts.extend(chunk_lua_lines("RAW_RPP", rpp_lines, CHUNK_SIZE))
    lua_parts.append("")
    lua_parts.extend(chunk_lua_lines("RAW_SUFFIXES", suf_lines, CHUNK_SIZE))
    lua_parts.append("")
    lua_parts.extend(chunk_lua_lines("RAW_ITEM_SUFFIXES", kept_item_suf_lines, CHUNK_SIZE))
    lua_parts.append("")
    lua_parts.extend(chunk_lua_lines("RAW_BOE_ITEMS", boe_lines, CHUNK_SIZE))
    lua_parts.append("")
    lua_parts.append(LUA_RUNTIME_CODE.lstrip("\n"))

    rendered = "\n".join(lua_parts)
    bad = [(i, ord(ch)) for i, ch in enumerate(rendered) if ord(ch) > 127]
    if bad:
        raise RuntimeError(f"Non-ASCII byte(s) in generated Data_BoECatalog.lua: {bad[:5]}")

    output_path.write_text(rendered, encoding="ascii")
    return counts


LUA_RUNTIME_CODE = r"""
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

local CLASS_ORDER = {
	"WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
	"SHAMAN", "MAGE", "WARLOCK", "DRUID",
}
local CLASS_BITS = { 1, 2, 4, 8, 16, 32, 64, 128, 256 }
local ROLE_ORDER = { "caster", "healer", "physical", "tank" }
local ROLE_BITS = { 1, 2, 4, 8 }
local ROLE_BIT_BY_NAME = { caster = 1, healer = 2, physical = 4, tank = 8 }
local ROLE_NORM_SCALE = { caster = 0.65, healer = 0.65, physical = 1.10, tank = 4.0 }
local TANK_DEF_GUARD_CATS = { jewelry = true, weapon_1h = true, weapon_2h = true, ranged = true }
local SPELL_SCHOOL_SET = { shadow = true, fire = true, frost = true, arcane = true, nature = true, holy = true }
local MELEE_WEAPON_EQUIPLOCS = {
	INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true,
}
local RANGED_WEAPON_EQUIPLOCS = {
	INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true,
}
local CLASS_SCHOOL_ROLES = {
	{ { "melee", "physical" }, { "tank", "tank" } },
	{ { "holy", "caster" }, { "healing", "healer" }, { "melee", "physical" }, { "tank", "tank" } },
	{ { "ranged", "physical" }, { "melee", "physical" } },
	{ { "melee", "physical" } },
	{ { "shadow", "caster" }, { "holy", "caster" }, { "healing", "healer" } },
	{ { "nature", "caster" }, { "fire", "caster" }, { "healing", "healer" }, { "melee", "physical" } },
	{ { "frost", "caster" }, { "fire", "caster" }, { "arcane", "caster" } },
	{ { "shadow", "caster" }, { "fire", "caster" } },
	{ { "nature", "caster" }, { "arcane", "caster" }, { "healing", "healer" }, { "melee", "physical" }, { "tank", "tank" } },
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
	__newindex = function() error("BoECatalog: EMPTY_STATS is read-only", 2) end,
})
local EMPTY_TABLE = {}

local pairs, type, tonumber, tostring = pairs, type, tonumber, tostring
local setmetatable, rawget, rawset = setmetatable, rawget, rawset
local sfind, ssub, sbyte = string.find, string.sub, string.byte
local mfloor, mmin, mmax = math.floor, math.min, math.max

local ITEM_DEFAULTS = {
	reqLv = 0, ilvl = 0, q = 0, cid = 0, sub = 0, _inv = 0, equipLoc = "",
	bop = false, allowClass = -1, icon = 0, setID = 0, profSkill = 0, profReq = 0, dynFlags = 0,
	craftPoolCount = 1, wearableClassMask = 0, stats = EMPTY_STATS,
}
local ITEM_STATIC_MT = { __index = ITEM_DEFAULTS }

local parseStatsRange
local ITEM_LAZY_MT = {
	__index = function(t, k)
		if k == "stats" then
			local raw = rawget(t, "_statS")
			local s = (raw and raw ~= "") and parseStatsRange(raw, 1, #raw) or EMPTY_STATS
			rawset(t, "stats", s)
			rawset(t, "_statS", nil)
			setmetatable(t, ITEM_STATIC_MT)
			return s
		end
		return ITEM_DEFAULTS[k]
	end,
}

local loaded = false
local suffixesLoaded = false
local itemCount = 0
local stepStage = 1
local stepChunkIdx = 1
local stepArrLen = nil
local stepTotalChunks = 0
local stepDoneChunks = 0

local rppByIlvl = {}
local suffixNames = {}
local suffixDefaultBL = {}
local blToSuffix = {}
local blStatPairs = {}
local suffixPools = {}
local itemPoolIdx = {}
local itemsByID = {}
local sd0ByID = {}
local staticCache = {}
local emptyStaticByItem = {}
local scratchFields = {}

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
	if v >= 0 then return mfloor(v + 0.5) end
	return -mfloor((-v) + 0.5)
end

local function splitCSVNums(str)
	local out = {}
	if not str or str == "" then return out end
	local len, pos, nOut = #str, 1, 0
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

parseStatsRange = function(str, startPos, endPos)
	if not str or startPos > endPos then return EMPTY_STATS end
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
	if not stats then return EMPTY_STATS end
	return setmetatable(stats, STATS_MT)
end

local function parseStatsMap(str)
	if not str or str == "" then return {} end
	local out = {}
	local len, pos = #str, 1
	while pos <= len do
		local comma = sfind(str, ",", pos, true)
		local segEnd = comma and (comma - 1) or len
		local eq = sfind(str, "=", pos, true)
		if eq and eq > pos and eq < segEnd then
			local n = tonumber(ssub(str, eq + 1, segEnd))
			if n and n ~= 0 then
				out[ssub(str, pos, eq - 1)] = n
			end
		end
		if not comma then break end
		pos = comma + 1
	end
	return out
end

local function decodeMasks(classMask, roleMask)
	local classes, cn = {}, 0
	for i = 1, 9 do
		local b = CLASS_BITS[i]
		if mfloor(classMask / b) % 2 == 1 then
			cn = cn + 1
			classes[cn] = CLASS_ORDER[i]
		end
	end
	local roles, rn = {}, 0
	for i = 1, 4 do
		local b = ROLE_BITS[i]
		if mfloor(roleMask / b) % 2 == 1 then
			rn = rn + 1
			roles[rn] = ROLE_ORDER[i]
		end
	end
	return classes, roles
end

local function ensureSuffixesLoaded()
	if suffixesLoaded then return true end
	suffixesLoaded = true
	if RAW_SUFFIXES then
		for c = 1, #RAW_SUFFIXES do
			local chunk = RAW_SUFFIXES[c]
			local len, pos = #chunk, 1
			while pos <= len do
				local nl = sfind(chunk, "\n", pos, true)
				local lineEnd = nl and (nl - 1) or len
				if lineEnd > pos then
					local kind = sbyte(chunk, pos)
					if kind == 83 then
						local p1 = sfind(chunk, "|", pos + 2, true)
						local p2 = p1 and sfind(chunk, "|", p1 + 1, true)
						if p2 and p2 <= lineEnd then
							local suf = tonumber(ssub(chunk, pos + 2, p1 - 1))
							if suf then
								suffixNames[suf] = ssub(chunk, p1 + 1, p2 - 1)
								suffixDefaultBL[suf] = tonumber(ssub(chunk, p2 + 1, lineEnd))
							end
						end
					elseif kind == 66 then
						local p1 = sfind(chunk, "|", pos + 2, true)
						local p2 = p1 and sfind(chunk, "|", p1 + 1, true)
						if p2 and p2 <= lineEnd then
							local bl = tonumber(ssub(chunk, pos + 2, p1 - 1))
							local suf = tonumber(ssub(chunk, p1 + 1, p2 - 1))
							if bl and suf then
								blToSuffix[bl] = suf
								local list, nList, sp = {}, 0, p2 + 1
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
		RAW_SUFFIXES = nil
	end
	if RAW_ITEM_SUFFIXES then
		for c = 1, #RAW_ITEM_SUFFIXES do
			local chunk = RAW_ITEM_SUFFIXES[c]
			local len, pos = #chunk, 1
			while pos <= len do
				local nl = sfind(chunk, "\n", pos, true)
				local lineEnd = nl and (nl - 1) or len
				if lineEnd > pos then
					local kind = sbyte(chunk, pos)
					if kind == 80 then
						local p1 = sfind(chunk, "|", pos + 2, true)
						if p1 and p1 <= lineEnd then
							local pIdx = tonumber(ssub(chunk, pos + 2, p1 - 1))
							if pIdx then
								local map, sp = {}, p1 + 1
								while sp <= lineEnd do
									local comma = sfind(chunk, ",", sp, true)
									local segEnd = (comma and comma <= lineEnd) and (comma - 1) or lineEnd
									local bl = tonumber(ssub(chunk, sp, segEnd))
									if bl then
										local suf = blToSuffix[bl]
										if suf then map[suf] = bl end
									end
									if not comma or comma > lineEnd then break end
									sp = comma + 1
								end
								suffixPools[pIdx] = map
							end
						end
					elseif kind == 73 then
						local p1 = sfind(chunk, "|", pos + 2, true)
						if p1 and p1 <= lineEnd then
							local id = tonumber(ssub(chunk, pos + 2, p1 - 1))
							local pIdx = tonumber(ssub(chunk, p1 + 1, lineEnd))
							if id and pIdx then itemPoolIdx[id] = pIdx end
						end
					end
				end
				if not nl then break end
				pos = nl + 1
			end
		end
		RAW_ITEM_SUFFIXES = nil
	end
	return true
end

local function decodeRppChunk(chunk)
	local len, pos = #chunk, 1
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

local function decodeOneBoELine(line)
	local p1 = sfind(line, "|", 1, true)
	if not p1 then return end
	local id = tonumber(ssub(line, 1, p1 - 1))
	if not id then return end
	local f = scratchFields
	local nF, pos, len = 1, p1 + 1, #line
	f[1] = ssub(line, 1, p1 - 1)
	while pos <= len + 1 and nF < 25 do
		local sep = sfind(line, "|", pos, true)
		nF = nF + 1
		if sep then
			f[nF] = ssub(line, pos, sep - 1)
			pos = sep + 1
		else
			f[nF] = ssub(line, pos, len)
			break
		end
	end
	for k = nF + 1, 25 do
		f[k] = ""
	end
	local reqLv = tonumber(f[3]) or 0
	local inv = tonumber(f[8]) or 0
	local allowClass = tonumber(f[9]) or -1
	local setID = tonumber(f[11]) or 0
	local profSkill = tonumber(f[12]) or 0
	local profReq = tonumber(f[13]) or 0
	local dynFlags = tonumber(f[14]) or 0
	local sellPrice = tonumber(f[15]) or 0
	local sellCode = f[16] or "0"
	local poolCnt = tonumber(f[21]) or 1
	local statS = f[23] or ""
	local useText = f[24] or ""
	local sd0Str = f[25] or ""

	local rec = {
		id = id,
		name = f[2] or "",
		reqLv = (reqLv > 0) and reqLv or nil,
		ilvl = tonumber(f[4]) or 0,
		q = tonumber(f[5]) or 2,
		cid = tonumber(f[6]) or 0,
		sub = tonumber(f[7]) or 0,
		_inv = inv,
		equipLoc = INV_TO_EQUIPLOC[inv] or "",
		icon = tonumber(f[10]) or 0,
		cat = f[17] or "",
		compSlot = (f[18] ~= "") and f[18] or nil,
		effLv = tonumber(f[19]) or 1,
		bracket = f[20] or "1_19",
		wearableClassMask = tonumber(f[22]) or 0,
	}
	if allowClass ~= -1 then rec.allowClass = allowClass end
	if setID > 0 then rec.setID = setID end
	if profSkill > 0 then rec.profSkill = profSkill end
	if profReq > 0 then rec.profReq = profReq end
	if dynFlags > 0 then rec.dynFlags = dynFlags end
	if sellCode == "0" then
		rec.sellPrice = sellPrice
		rec.sellSource = "db2"
	elseif sellCode == "1" then
		rec.sellPrice = sellPrice
		rec.sellSource = "est"
	end
	if poolCnt > 1 then rec.craftPoolCount = poolCnt end
	if useText ~= "" then rec.useText = useText end
	if statS ~= "" then
		rec._statS = statS
		setmetatable(rec, ITEM_LAZY_MT)
	else
		setmetatable(rec, ITEM_STATIC_MT)
	end
	itemsByID[id] = rec
	itemCount = itemCount + 1
	if sd0Str ~= "" then
		sd0ByID[id] = sd0Str
	end
end

local function decodeBoEChunk(chunk)
	local len, pos = #chunk, 1
	while pos <= len do
		local nl = sfind(chunk, "\n", pos, true)
		local lineEnd = nl and (nl - 1) or len
		if lineEnd >= pos then
			decodeOneBoELine(ssub(chunk, pos, lineEnd))
		end
		if not nl then break end
		pos = nl + 1
	end
end

local function decodeStep(budgetMs, syncAll)
	if loaded then return true, 1 end
	ensureSuffixesLoaded()
	if stepTotalChunks == 0 then
		stepTotalChunks = (RAW_RPP and #RAW_RPP or 0) + (RAW_BOE_ITEMS and #RAW_BOE_ITEMS or 0)
		if stepTotalChunks == 0 then stepTotalChunks = 1 end
	end
	local hasProfiler = (not syncAll) and readable(_G.debugprofilestop) and type(_G.debugprofilestop) == "function"
	local startMs = hasProfiler and _G.debugprofilestop() or 0
	local chunksThisStep = 0
	local maxNoProfChunks = (not syncAll) and mmax(1, mfloor(budgetMs * 2)) or 0
	while stepStage <= 2 do
		local arr, fn
		if stepStage == 1 then
			arr, fn = RAW_RPP, decodeRppChunk
		else
			arr, fn = RAW_BOE_ITEMS, decodeBoEChunk
		end
		if not arr then
			stepArrLen = nil
			stepStage = stepStage + 1
			stepChunkIdx = 1
		else
			if stepArrLen == nil then stepArrLen = #arr end
			if stepChunkIdx > stepArrLen then
				if stepStage == 1 then RAW_RPP = nil else RAW_BOE_ITEMS = nil end
				stepArrLen = nil
				stepStage = stepStage + 1
				stepChunkIdx = 1
			else
				local chunk = arr[stepChunkIdx]
				arr[stepChunkIdx] = nil
				stepChunkIdx = stepChunkIdx + 1
				if chunk then fn(chunk) end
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

local function parseSd0Record(rec, sd0Str)
	local p = {}
	local nP, pos, len = 0, 1, #sd0Str
	while pos <= len + 1 do
		local sep = sfind(sd0Str, ";", pos, true)
		nP = nP + 1
		if sep then
			p[nP] = ssub(sd0Str, pos, sep - 1)
			pos = sep + 1
		else
			p[nP] = ssub(sd0Str, pos, len)
			break
		end
	end
	local classMask = tonumber(p[5]) or 0
	local roleMask = tonumber(p[6]) or 0
	local classes, roles = decodeMasks(classMask, roleMask)
	return {
		breadthPts = tonumber(p[1]) or 0,
		statPts = tonumber(p[2]) or 0,
		matchedClasses = tonumber(p[3]) or 0,
		matchedRoles = tonumber(p[4]) or 0,
		classes = classes,
		roles = roles,
		classMask = classMask,
		schoolPowers = parseStatsMap(p[12] or ""),
		matchedSchoolPowers = parseStatsMap(p[13] or ""),
		hasSpecialStats = (p[7] == "1"),
		isPhysicalOrTank = (p[8] == "1"),
		peakRatio = tonumber(p[9]) or 0,
		peakSchool = (p[10] ~= "") and p[10] or nil,
		peakRole = (p[11] ~= "") and p[11] or nil,
		effLv = rec.effLv,
		category = rec.cat,
	}
end

local function computeSchoolPower(stats, sk, equipLoc, sub)
	if SPELL_SCHOOL_SET[sk] then
		return (stats.sp or 0) + (stats[sk] or 0)
	elseif sk == "healing" then
		return (stats.sp or 0) + (stats.heal or 0)
	elseif sk == "melee" then
		local basePwr = (stats.ap or 0) + (2 * (stats.str or 0)) + (stats.agi or 0)
		local allowDps = (sub ~= 19) and (equipLoc == "" or MELEE_WEAPON_EQUIPLOCS[equipLoc] == true)
		local dpsMult = (equipLoc == "INVTYPE_WEAPONOFFHAND") and 7 or 14
		local scPwr = allowDps and mfloor((stats.dps or 0) * dpsMult) or 0
		return basePwr + scPwr
	elseif sk == "ranged" then
		local basePwr = (stats.rap or 0) + (stats.ap or 0) + (2 * (stats.agi or 0))
		local allowDps = (sub ~= 19) and (equipLoc == "" or RANGED_WEAPON_EQUIPLOCS[equipLoc] == true)
		local scPwr = allowDps and mfloor((stats.dps or 0) * 14) or 0
		return basePwr + scPwr
	elseif sk == "tank" then
		return ((stats.sta or 0) * 10)
			+ ((stats.def or 0) * 3)
			+ ((stats.dodge or 0) * 2)
			+ ((stats.parry or 0) * 2)
			+ (stats.block or 0)
	end
	return stats.sp or 0
end

local function computeSuffixMergedStats(rec, suf, ovIlvl)
	local pIdx = itemPoolIdx[rec.id]
	local pool = pIdx and suffixPools[pIdx] or nil
	local blID = (pool and pool[suf]) or suffixDefaultBL[suf]
	local pairsList = blID and blStatPairs[blID] or nil
	local baseStats = rec.stats
	if not pairsList then return baseStats end
	local merged = {}
	for k, v in pairs(baseStats) do
		if type(v) == "number" and v ~= 0 then
			merged[k] = v
		end
	end
	local ilvl = (ovIlvl and ovIlvl > 0) and ovIlvl or rec.ilvl
	local row = rppByIlvl[ilvl]
	local slotIdx = INV_TO_RPP_SLOT[rec._inv] or 3
	local budget = 0
	if row then
		if rec.q >= 4 then
			budget = row.e[slotIdx] or 0
		elseif rec.q == 3 then
			budget = row.s[slotIdx] or 0
		else
			budget = row.g[slotIdx] or 0
		end
	end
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
					merged[k] = (merged[k] or 0) + val
				end
			end
		end
	end
	if rawDmg > 0 then merged.sp = (merged.sp or 0) + rawDmg end
	if rawHeal > 0 then
		local extra = (rawDmg > 0) and (rawHeal - rawDmg) or rawHeal
		if extra > 0 then merged.heal = (merged.heal or 0) + extra end
	end
	return merged
end

local function computeDynamicStaticDemand(rec, ilv, suf)
	local stats = computeSuffixMergedStats(rec, suf, ilv > 0 and ilv or nil)
	local effLv = rec.effLv
	local cat = rec.cat
	local equipLoc = rec.equipLoc
	local sub = rec.sub
	local hasDef = ((stats.def or 0) + (stats.dodge or 0) + (stats.parry or 0) + (stats.block or 0)) > 0
	local hasSpec = ((stats.hit or 0) + (stats.spellHit or 0) + (stats.crit or 0)
		+ (stats.spellCrit or 0) + (stats.haste or 0) + (stats.spellHaste or 0) + (stats.mp5 or 0)) > 0
	local minPwr = mmax(3, mfloor(effLv * 0.25))
	local minTankPwr = mmax(20, mfloor(effLv * 1.5))
	local isCloth = (cat == "cloth")
	local needsDef = (TANK_DEF_GUARD_CATS[cat] == true)
	local wearableMask = rec.wearableClassMask or 0

	local classMask, roleMask, nCls, nRole = 0, 0, 0, 0
	local schoolPowers, matchedSchoolPowers = {}, {}
	local peakRatio, peakSchool, peakRole = 0, nil, nil
	for ci = 1, 9 do
		local cBit = CLASS_BITS[ci]
		if mfloor(wearableMask / cBit) % 2 == 1 then
			local matchedC = false
			local pairsList = CLASS_SCHOOL_ROLES[ci]
			for pi = 1, #pairsList do
				local pair = pairsList[pi]
				local sk, role = pair[1], pair[2]
				local skip = (isCloth and (role == "tank" or role == "physical"))
					or (needsDef and role == "tank" and not hasDef)
				if not skip then
					local pwr = schoolPowers[sk]
					if pwr == nil then
						pwr = computeSchoolPower(stats, sk, equipLoc, sub)
						schoolPowers[sk] = pwr
					end
					local thresh = (role == "tank") and minTankPwr or minPwr
					if pwr >= thresh then
						matchedC = true
						local rb = ROLE_BIT_BY_NAME[role]
						if mfloor(roleMask / rb) % 2 == 0 then
							roleMask = roleMask + rb
							nRole = nRole + 1
						end
						local prevM = matchedSchoolPowers[sk]
						if not prevM or pwr > prevM then matchedSchoolPowers[sk] = pwr end
						local ratio = pwr / mmax(1, effLv * (ROLE_NORM_SCALE[role] or 1.0))
						if ratio > peakRatio then
							peakRatio, peakSchool, peakRole = ratio, sk, role
						end
					end
				end
			end
			if matchedC then
				classMask = classMask + cBit
				nCls = nCls + 1
			end
		end
	end
	local classes, roles = decodeMasks(classMask, roleMask)
	return {
		breadthPts = mmin(40, nCls * 5 + nRole * 2),
		statPts = mmin(30, mfloor(peakRatio * 20)),
		matchedClasses = nCls,
		matchedRoles = nRole,
		classes = classes,
		roles = roles,
		classMask = classMask,
		schoolPowers = schoolPowers,
		matchedSchoolPowers = matchedSchoolPowers,
		hasSpecialStats = hasSpec,
		isPhysicalOrTank = (mfloor(roleMask / 4) % 2 == 1 or mfloor(roleMask / 8) % 2 == 1),
		peakRatio = peakRatio,
		peakSchool = peakSchool,
		peakRole = peakRole,
		effLv = effLv,
		category = cat,
	}
end

function BoECatalog.IsLoaded()
	return loaded
end

function BoECatalog.EnsureLoadedStep(budgetMs)
	if loaded then return true, 1 end
	local b = (readable(budgetMs) and type(budgetMs) == "number" and budgetMs > 0) and budgetMs or 4.0
	return decodeStep(b, false)
end

function BoECatalog.EnsureLoaded()
	if loaded then return true end
	decodeStep(0, true)
	return true
end

function BoECatalog.GetCount()
	BoECatalog.EnsureLoaded()
	return itemCount
end

function BoECatalog.GetItemIfLoaded(itemID)
	if not loaded then return nil end
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
	return itemsByID[mfloor(itemID)]
end

function BoECatalog.GetItem(itemID)
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
	BoECatalog.EnsureLoaded()
	return itemsByID[mfloor(itemID)]
end

function BoECatalog.GetBaseItemLevel(itemID)
	if not loaded then return nil end
	local rec = BoECatalog.GetItemIfLoaded(itemID)
	return rec and rec.ilvl or nil
end

function BoECatalog.GetStaticDemand(itemID, itemLevel, suffixID)
	if not readable(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
	BoECatalog.EnsureLoaded()
	local id = mfloor(itemID)
	local rec = itemsByID[id]
	if not rec then return nil end
	local suf = (readable(suffixID) and type(suffixID) == "number") and mfloor(suffixID) or 0
	if suf == 0 then
		local cacheKey = tostring(id) .. ":0:0"
		local cached = staticCache[cacheKey]
		if cached then return cached end
		local sd0 = sd0ByID[id]
		if sd0 then
			sd0ByID[id] = nil
			local parsed = parseSd0Record(rec, sd0)
			staticCache[cacheKey] = parsed
			return parsed
		end
		local emptySd = emptyStaticByItem[id]
		if not emptySd then
			emptySd = {
				breadthPts = 0, statPts = 0, matchedClasses = 0, matchedRoles = 0,
				classes = EMPTY_TABLE, roles = EMPTY_TABLE, classMask = 0,
				schoolPowers = EMPTY_TABLE, matchedSchoolPowers = EMPTY_TABLE,
				hasSpecialStats = false, isPhysicalOrTank = false,
				peakRatio = 0, peakSchool = nil, peakRole = nil,
				effLv = rec.effLv, category = rec.cat,
			}
			emptyStaticByItem[id] = emptySd
		end
		return emptySd
	end
	local ilv = (readable(itemLevel) and type(itemLevel) == "number" and itemLevel > 0) and mfloor(itemLevel) or rec.ilvl
	local cacheKey = tostring(id) .. ":" .. tostring(ilv) .. ":" .. tostring(suf)
	local cached = staticCache[cacheKey]
	if cached then return cached end
	local computed = computeDynamicStaticDemand(rec, ilv, suf)
	staticCache[cacheKey] = computed
	return computed
end
"""


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Build MerchantMaster Data_BoECatalog.lua from ArmoryData.lua")
    parser.add_argument("--input", type=Path, default=DEFAULT_INPUT_PATH)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT_PATH)
    args = parser.parse_args(argv)
    counts = build_boe_catalog(args.input, args.output)
    size_kb = args.output.stat().st_size / 1024.0
    print(
        f"BOE_CATALOG_BUILT total_in={counts['total_in']} boe_kept={counts['boe_kept']} "
        f"fixed_sd={counts['fixed_sd']} est_sell={counts['est_sell']} size_kb={size_kb:.1f}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
