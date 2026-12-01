"""Enrich Data_Recipes.lua with authoritative WoW: Forever station & tool requirements.

Reads cached (or fetches from wago.tools) DB2 CSV exports for the target
WoW: Forever build (`SpellCastingRequirements` and `SpellTotems`), resolves
`RequiresSpellFocus` -> `sf=<id>` and `RequiredTotemCategoryID_{0,1}` ->
`tcat=<id>` or `tcat={<id1>,<id2>}` for every `R({...})` recipe entry by `s=`
(with `mpS=` fallback), and idempotently updates `Data_Recipes.lua`.

Pure Python 3.11 stdlib only. Zero third-party dependencies.
"""

from __future__ import annotations

import argparse
from collections import Counter
import csv
import io
import os
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
import urllib.error
import urllib.request

DEFAULT_BUILD = "1.60.1.71037"
WAGO_CSV_URL = "https://wago.tools/db2/{table}/csv?build={build}"
USER_AGENT = "MerchantMaster-RequirementsEnricher/1.0 (+https://wago.tools)"

TOOLS_DIR = Path(__file__).resolve().parent
MM_ROOT = TOOLS_DIR.parent
DEFAULT_CATALOG_PATH = MM_ROOT / "Data_Recipes.lua"


def default_cache_dir() -> Path:
    local_app_data = os.environ.get("LOCALAPPDATA", "").strip()
    base = Path(local_app_data) if local_app_data else Path.home()
    return base / "MerchantMaster" / "wago_db2_cache"


def fetch_or_load_csv(
    table: str,
    build: str,
    cache_dir: Path,
    refresh: bool = False,
    timeout: float = 60.0,
) -> str:
    cache_dir.mkdir(parents=True, exist_ok=True)
    safe_build = "".join(ch if (ch.isalnum() or ch in "._-") else "_" for ch in build)
    cache_file = cache_dir / f"{table}_{safe_build}.csv"
    if cache_file.exists() and not refresh:
        return cache_file.read_text(encoding="utf-8-sig")

    url = WAGO_CSV_URL.format(table=table, build=build)
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw_bytes = resp.read()
    except urllib.error.URLError as exc:
        raise RuntimeError(f"Failed to fetch {url}: {exc}") from exc

    text = raw_bytes.decode("utf-8-sig")
    tmp_file = cache_file.with_suffix(".csv.tmp")
    tmp_file.write_text(text, encoding="utf-8", newline="")
    tmp_file.replace(cache_file)
    return text


def parse_spell_casting_requirements(csv_text: str) -> Dict[int, int]:
    """Return mapping of SpellID -> RequiresSpellFocus (> 0)."""
    out: Dict[int, int] = {}
    reader = csv.DictReader(io.StringIO(csv_text))
    for row in reader:
        raw_spell = row.get("SpellID")
        raw_focus = row.get("RequiresSpellFocus")
        if raw_spell is None or raw_focus is None:
            continue
        try:
            spell_id = int(raw_spell)
            focus_id = int(raw_focus)
        except ValueError:
            continue
        if spell_id > 0 and focus_id > 0:
            out[spell_id] = focus_id
    return out


def parse_spell_totems(csv_text: str) -> Dict[int, List[int]]:
    """Return mapping of SpellID -> sorted deduped list of RequiredTotemCategoryIDs (> 0)."""
    out: Dict[int, List[int]] = {}
    reader = csv.DictReader(io.StringIO(csv_text))
    for row in reader:
        raw_spell = row.get("SpellID")
        if raw_spell is None:
            continue
        try:
            spell_id = int(raw_spell)
        except ValueError:
            continue
        if spell_id <= 0:
            continue
        cats: List[int] = []
        for col in ("RequiredTotemCategoryID_0", "RequiredTotemCategoryID_1"):
            raw_cat = row.get(col)
            if not raw_cat:
                continue
            try:
                cid = int(raw_cat)
            except ValueError:
                continue
            if cid > 0 and cid not in cats:
                cats.append(cid)
        if cats:
            cats.sort()
            out[spell_id] = cats
    return out


def parse_top_level_recipe_fields(line: str) -> Optional[Tuple[Dict[str, Tuple[str, int, int]], int]]:
    """Parse top-level key=value fields of an `R({...})` line."""
    stripped = line.lstrip(" \t")
    if not stripped.startswith("R({"):
        return None
    open_brace = line.find("R({") + 2
    n = len(line)
    pos = open_brace + 1
    fields: Dict[str, Tuple[str, int, int]] = {}

    def skip_ws(i: int) -> int:
        while i < n and line[i] in " \t":
            i += 1
        return i

    def scan_string(i: int) -> int:
        quote = line[i]
        i += 1
        while i < n:
            ch = line[i]
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                return i + 1
            i += 1
        return n

    def scan_nested_table(i: int) -> int:
        depth = 1
        i += 1
        while i < n and depth > 0:
            ch = line[i]
            if ch in ('"', "'"):
                i = scan_string(i)
            elif ch == "{":
                depth += 1
                i += 1
            elif ch == "}":
                depth -= 1
                i += 1
            else:
                i += 1
        return i

    while pos < n:
        pos = skip_ws(pos)
        if pos >= n:
            return None
        if line[pos] == "}":
            return fields, pos

        if line[pos] == "[":
            k_start = pos
            pos += 1
            while pos < n and line[pos] != "]":
                if line[pos] in ('"', "'"):
                    pos = scan_string(pos)
                else:
                    pos += 1
            pos += 1
            key = line[k_start:pos]
        else:
            k_start = pos
            while pos < n and (line[pos].isalnum() or line[pos] == "_"):
                pos += 1
            key = line[k_start:pos]
        pos = skip_ws(pos)
        if pos >= n or line[pos] != "=":
            return None
        pos += 1
        pos = skip_ws(pos)
        if pos >= n:
            return None

        val_start = pos
        ch = line[pos]
        if ch in ('"', "'"):
            pos = scan_string(pos)
        elif ch == "{":
            pos = scan_nested_table(pos)
        else:
            while pos < n and line[pos] not in ",}":
                pos += 1
            while pos > val_start and line[pos - 1] in " \t":
                pos -= 1
        val_end = pos
        fields[key] = (line[val_start:val_end], val_start, val_end)

        pos = skip_ws(pos)
        if pos < n and line[pos] in (",", ";"):
            pos += 1

    return None


def _parse_int_literal(raw: Optional[str]) -> Optional[int]:
    if raw is None:
        return None
    raw = raw.strip()
    if not raw:
        return None
    try:
        return int(raw)
    except ValueError:
        return None


def _format_tcat(cats: List[int]) -> str:
    if len(cats) == 1:
        return str(cats[0])
    return "{" + ",".join(str(c) for c in cats) + "}"


def _upsert_fields(line: str, fields: Dict[str, Tuple[str, int, int]], close_brace: int, updates: List[Tuple[str, str]]) -> str:
    replacements: List[Tuple[int, int, str]] = []
    appends: List[str] = []
    for key, raw_val in updates:
        if key in fields:
            old_val, v_start, v_end = fields[key]
            if old_val != raw_val:
                replacements.append((v_start, v_end, raw_val))
        else:
            appends.append(f",{key}={raw_val}")

    if appends:
        replacements.append((close_brace, close_brace, "".join(appends)))

    if not replacements:
        return line

    replacements.sort(key=lambda item: (item[0], item[1]), reverse=True)
    out = line
    for start, end, text in replacements:
        out = f"{out[:start]}{text}{out[end:]}"
    return out


def enrich_catalog(
    catalog_path: Path,
    spell_focus: Dict[int, int],
    spell_totems: Dict[int, List[int]],
    write: bool = True,
) -> Dict[str, Any]:
    raw_bytes = catalog_path.read_bytes()
    if raw_bytes.startswith(b"\xef\xbb\xbf"):
        raw_bytes = raw_bytes[3:]
    text = raw_bytes.decode("utf-8")
    line_ending = "\r\n" if "\r\n" in text else "\n"
    has_trailing_nl = text.endswith("\n")
    lines = text.splitlines()

    total_recipes = 0
    focus_matched = 0
    tool_matched = 0
    changed_lines = 0
    focus_hist: Counter[int] = Counter()
    tool_hist: Counter[int] = Counter()
    new_lines: List[str] = []

    for line in lines:
        parsed = parse_top_level_recipe_fields(line)
        if parsed is None:
            new_lines.append(line)
            continue

        total_recipes += 1
        fields, close_brace = parsed
        s_id = _parse_int_literal(fields["s"][0]) if "s" in fields else None
        mp_s_id = _parse_int_literal(fields["mpS"][0]) if "mpS" in fields else None
        candidates = [sid for sid in (s_id, mp_s_id) if sid is not None and sid > 0]

        resolved_focus: Optional[int] = None
        resolved_tools: Optional[List[int]] = None
        for sid in candidates:
            if resolved_focus is None and sid in spell_focus:
                resolved_focus = spell_focus[sid]
            if resolved_tools is None and sid in spell_totems:
                resolved_tools = spell_totems[sid]

        updates: List[Tuple[str, str]] = []
        if resolved_focus is not None:
            focus_matched += 1
            focus_hist[resolved_focus] += 1
            updates.append(("sf", str(resolved_focus)))
        if resolved_tools:
            tool_matched += 1
            for cid in resolved_tools:
                tool_hist[cid] += 1
            updates.append(("tcat", _format_tcat(resolved_tools)))

        updated = _upsert_fields(line, fields, close_brace, updates) if updates else line
        if updated != line:
            changed_lines += 1
        new_lines.append(updated)

    if write and changed_lines > 0:
        out_text = line_ending.join(new_lines)
        if has_trailing_nl:
            out_text += line_ending
        tmp_path = catalog_path.with_suffix(".lua.tmp")
        tmp_path.write_bytes(out_text.encode("utf-8"))
        tmp_path.replace(catalog_path)

    return {
        "total_recipes": total_recipes,
        "focus_matched": focus_matched,
        "tool_matched": tool_matched,
        "changed_lines": changed_lines,
        "wrote": bool(write and changed_lines > 0),
        "focus_hist": focus_hist.most_common(25),
        "tool_hist": tool_hist.most_common(15),
    }


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Enrich Data_Recipes.lua with Wago DB2 station & tool requirements.")
    ap.add_argument("--build", default=DEFAULT_BUILD, help=f"Wago DB2 build string (default: {DEFAULT_BUILD})")
    ap.add_argument("--catalog", type=Path, default=DEFAULT_CATALOG_PATH, help="Path to Data_Recipes.lua")
    ap.add_argument("--cache-dir", type=Path, default=default_cache_dir(), help="Local CSV cache directory")
    ap.add_argument("--refresh", action="store_true", help="Re-download CSVs from wago.tools ignoring cache")
    ap.add_argument("--check", action="store_true", help="Verify Data_Recipes.lua is already up to date without writing")
    args = ap.parse_args(argv)

    req_csv = fetch_or_load_csv("SpellCastingRequirements", args.build, args.cache_dir, refresh=args.refresh)
    totem_csv = fetch_or_load_csv("SpellTotems", args.build, args.cache_dir, refresh=args.refresh)

    spell_focus = parse_spell_casting_requirements(req_csv)
    spell_totems = parse_spell_totems(totem_csv)

    stats = enrich_catalog(args.catalog, spell_focus, spell_totems, write=(not args.check))
    mode = "CHECK" if args.check else "WRITE"
    print(
        f"[{mode}] build={args.build} SpellCastingRequirements={len(spell_focus)} SpellTotems={len(spell_totems)}"
    )
    print(
        f"COVERAGE: recipes={stats['total_recipes']} focus={stats['focus_matched']} "
        f"tools={stats['tool_matched']} changed_lines={stats['changed_lines']}"
    )
    print("FOCUS_HIST:", ", ".join(f"{fid}={cnt}" for fid, cnt in stats["focus_hist"]))
    print("TOOL_HIST:", ", ".join(f"{cid}={cnt}" for cid, cnt in stats["tool_hist"]))
    if args.check and stats["changed_lines"] > 0:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
