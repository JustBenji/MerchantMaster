"""Shared stdlib helpers for MerchantMaster Python tooling scripts.

Consolidates Wago DB2 CSV fetching/caching, `R({...})` recipe line scanning,
and Lua 5.1 / headless Chrome binary discovery (CORE-075).
"""

from __future__ import annotations

import os
from pathlib import Path
import shutil
from typing import Dict, List, Optional, Tuple
import urllib.error
import urllib.request


DEFAULT_BUILD = "1.60.1.71037"
WAGO_CSV_URL = "https://wago.tools/db2/{table}/csv?build={build}"
USER_AGENT = "MerchantMaster-Tools/1.0 (+https://wago.tools)"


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
    user_agent: str = USER_AGENT,
) -> str:
    cache_dir.mkdir(parents=True, exist_ok=True)
    safe_build = "".join(ch if (ch.isalnum() or ch in "._-") else "_" for ch in build)
    cache_file = cache_dir / f"{table}_{safe_build}.csv"
    if cache_file.exists() and not refresh:
        return cache_file.read_text(encoding="utf-8-sig")

    url = WAGO_CSV_URL.format(table=table, build=build)
    req = urllib.request.Request(url, headers={"User-Agent": user_agent})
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


def parse_top_level_recipe_fields(line: str) -> Optional[Tuple[Dict[str, Tuple[str, int, int]], int]]:
    """Parse top-level key=value fields of an `R({...})` line.

    Returns `(fields, close_brace_pos)` where `fields[key] = (raw_value, val_start, val_end)`,
    and `close_brace_pos` is the index of the matching `}` in `R({...})`.
    Returns None if the line is not an `R({...})` recipe call.
    """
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


def find_lua() -> str:
    env_bin = os.environ.get("LUA_BIN", "").strip()
    if env_bin:
        return env_bin
    for name in ("lua5.1", "lua51", "lua"):
        found = shutil.which(name)
        if found:
            return found
    for candidate in sorted(
        Path.home().glob(".vscode/extensions/actboy168.lua-debug-*/runtime/**/lua51/lua.exe"),
        reverse=True,
    ):
        if candidate.is_file():
            return str(candidate)
    return "lua5.1"


find_lua_exe = find_lua


def find_chrome_exe(override: Optional[Path] = None) -> str:
    if override is not None:
        return str(override)
    for env_key in ("MM_CHROME_EXE", "CHROME_BIN"):
        val = os.environ.get(env_key, "").strip()
        if val:
            return val
    for name in ("chrome", "google-chrome", "chromium", "chromium-browser"):
        found = shutil.which(name)
        if found:
            return found
    candidates: List[Path] = []
    for env_dir in ("PROGRAMFILES", "PROGRAMFILES(X86)", "LOCALAPPDATA"):
        base = os.environ.get(env_dir, "").strip()
        if base:
            candidates.append(Path(base) / "Google" / "Chrome" / "Application" / "chrome.exe")
    candidates.append(Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"))
    for cand in candidates:
        if cand.is_file():
            return str(cand)
    return "chrome"
