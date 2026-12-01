"""Enrich Data_Recipes.lua `I(...)` item catalog entries with WoW: Forever ClassIDs.

Reads cached (or fetches from wago.tools) DB2 `Item` CSV for the target
WoW: Forever build, resolves `ID -> ClassID` (`0..16`), and idempotently
sets the 8th positional argument on every `I(...)` call in `Data_Recipes.lua`.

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
USER_AGENT = "MerchantMaster-ItemClassEnricher/1.0 (+https://wago.tools)"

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


def parse_item_classes(csv_text: str) -> Dict[int, int]:
    """Return mapping of ItemID -> ClassID (>= 0)."""
    out: Dict[int, int] = {}
    reader = csv.DictReader(io.StringIO(csv_text))
    for row in reader:
        raw_id = row.get("ID")
        raw_cls = row.get("ClassID")
        if raw_id is None or raw_cls is None:
            continue
        try:
            item_id = int(raw_id)
            cls_id = int(raw_cls)
        except ValueError:
            continue
        if item_id > 0 and cls_id >= 0:
            out[item_id] = cls_id
    return out


def parse_item_call_args(line: str) -> Optional[Tuple[int, int, List[str]]]:
    """Parse top-level positional arguments of an `I(...)` call line.

    Returns `(open_paren_pos, close_paren_pos, raw_args)` or None.
    """
    stripped = line.lstrip(" \t")
    if not stripped.startswith("I("):
        return None
    open_paren = line.find("I(") + 1
    n = len(line)
    pos = open_paren + 1
    args: List[str] = []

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

    def scan_nested(i: int) -> int:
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

    arg_start = pos
    while pos < n:
        ch = line[pos]
        if ch in ('"', "'"):
            pos = scan_string(pos)
        elif ch == "{":
            pos = scan_nested(pos)
        elif ch == ",":
            args.append(line[arg_start:pos].strip())
            pos += 1
            arg_start = pos
        elif ch == ")":
            args.append(line[arg_start:pos].strip())
            return open_paren, pos, args
        else:
            pos += 1
    return None


def _parse_int_literal(raw: str) -> Optional[int]:
    s = raw.strip()
    if not s:
        return None
    try:
        return int(s)
    except ValueError:
        return None


def enrich_catalog(
    catalog_path: Path,
    item_classes: Dict[int, int],
    write: bool = True,
) -> Dict[str, Any]:
    raw_bytes = catalog_path.read_bytes()
    if raw_bytes.startswith(b"\xef\xbb\xbf"):
        raw_bytes = raw_bytes[3:]
    text = raw_bytes.decode("utf-8")
    line_ending = "\r\n" if "\r\n" in text else "\n"
    has_trailing_nl = text.endswith("\n")
    lines = text.splitlines()

    total_items = 0
    matched = 0
    changed_lines = 0
    class_hist: Counter[int] = Counter()
    missing_samples: List[Tuple[int, str]] = []
    new_lines: List[str] = []

    for line_no, line in enumerate(lines, 1):
        parsed = parse_item_call_args(line)
        if parsed is None:
            new_lines.append(line)
            continue

        total_items += 1
        open_paren, close_paren, args = parsed
        if len(args) < 1 or len(args) > 8:
            raise ValueError(f"Unexpected arg count ({len(args)}) on I(...) at line {line_no}: {line}")

        item_id = _parse_int_literal(args[0])
        cls_id = item_classes.get(item_id) if item_id is not None else None
        if cls_id is not None:
            matched += 1
            class_hist[cls_id] += 1
            padded = list(args[:7])
            while len(padded) < 7:
                padded.append("nil")
            padded.append(str(cls_id))
            updated = f"{line[:open_paren + 1]}{', '.join(padded)}{line[close_paren:]}"
            if updated != line:
                changed_lines += 1
            new_lines.append(updated)
        else:
            if len(missing_samples) < 20:
                missing_samples.append((line_no, line.strip()))
            new_lines.append(line)

    if write and changed_lines > 0:
        out_text = line_ending.join(new_lines)
        if has_trailing_nl:
            out_text += line_ending
        tmp_path = catalog_path.with_suffix(".lua.tmp")
        tmp_path.write_bytes(out_text.encode("utf-8"))
        tmp_path.replace(catalog_path)

    return {
        "total_items": total_items,
        "matched": matched,
        "missing": total_items - matched,
        "changed_lines": changed_lines,
        "wrote": bool(write and changed_lines > 0),
        "class_hist": class_hist.most_common(20),
        "missing_samples": missing_samples,
    }


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Enrich Data_Recipes.lua I(...) calls with Wago DB2 ClassIDs.")
    ap.add_argument("--build", default=DEFAULT_BUILD, help=f"Wago DB2 build string (default: {DEFAULT_BUILD})")
    ap.add_argument("--catalog", type=Path, default=DEFAULT_CATALOG_PATH, help="Path to Data_Recipes.lua")
    ap.add_argument("--cache-dir", type=Path, default=default_cache_dir(), help="Local CSV cache directory")
    ap.add_argument("--refresh", action="store_true", help="Re-download CSVs from wago.tools ignoring cache")
    ap.add_argument("--check", action="store_true", help="Verify Data_Recipes.lua is already up to date without writing")
    args = ap.parse_args(argv)

    item_csv = fetch_or_load_csv("Item", args.build, args.cache_dir, refresh=args.refresh)
    item_classes = parse_item_classes(item_csv)
    stats = enrich_catalog(args.catalog, item_classes, write=(not args.check))

    mode = "CHECK" if args.check else "WRITE"
    print(f"[{mode}] build={args.build} ItemCSV={len(item_classes)}")
    print(
        f"COVERAGE: items={stats['total_items']} matched={stats['matched']} "
        f"missing={stats['missing']} changed_lines={stats['changed_lines']}"
    )
    print("CLASS_HIST:", ", ".join(f"{cid}={cnt}" for cid, cnt in stats["class_hist"]))
    if stats["missing"] > 0:
        for ln, txt in stats["missing_samples"]:
            print(f"  MISSING L{ln}: {txt}")
    if args.check and stats["changed_lines"] > 0:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
