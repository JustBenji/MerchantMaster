"""Build crisp 32-bit BGRA Goblin Finance .tga assets for MerchantMaster.

Outputs 15 uncompressed 32-bit BGRA .tga files (image_type=2, bpp=32,
descriptor=0x08 bottom-left origin, TGA 2.0 footer, power-of-2 dimensions)
into Assets/goblin_finance/:
  - card_r6_fill.tga      (64x64)   6px rounded 9-slice fill mask (tintable white)
  - card_r6_stroke.tga    (64x64)   1px outer 6px rounded stroke mask (tintable white)
  - pill_r4_fill.tga      (64x32)   4px rounded pill fill mask (tintable white)
  - pill_r4_stroke.tga    (64x32)   1px outer 4px rounded stroke mask (tintable white)
  - gauge_fear_greed.tga  (256x128) 5-zone semi-circular Fear/Greed arc (pivot 128,122)
  - gauge_tech_dial.tga   (256x128) 5-zone TradingView speedometer arc (pivot 128,122)
  - gauge_needle.tga      (128x128) centered upward (0 rad) needle w/ glowing cap (pivot 64,64)
  - dot_node.tga          (32x32)   anti-aliased solid white circle (tintable)
  - ring_node.tga         (32x32)   hollow white circle ring, 2.5px stroke (tintable)
  - arrow_head.tga        (32x32)   right-pointing (0 rad = East) RRG arrowhead (tintable)
  - logo_gf.tga           (64x64)   emerald-obsidian gold-rimmed Goblin Finance GF coin-candle emblem
  - icon_candles.tga      (32x32)   1.8px stroke monochrome white candlestick icon
  - icon_grid_fin.tga     (32x32)   1.8px stroke monochrome white financial treemap grid icon
  - icon_search.tga       (32x32)   1.8px stroke monochrome white magnifying glass icon
  - icon_back.tga         (32x32)   1.8px stroke monochrome white back arrow icon

Usage:
  python tools/build_goblin_finance_assets.py
  python tools/build_goblin_finance_assets.py --verify
"""
from __future__ import annotations

import argparse
import base64
import http.server
import json
import math
import os
import shutil
import struct
import subprocess
import tempfile
import threading
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT_DIR / "Assets" / "goblin_finance"
TGA_FOOTER = b"\x00" * 8 + b"TRUEVISION-XFILE.\x00"

# Gauge arc geometry shared by both 256x128 semi-circular gauges so WoW needle
# placement is identical: pivot at (128, 122) -> normalized (0.5, 0.953125).
GAUGE_CX = 128.0
GAUGE_CY = 122.0
GAUGE_R_OUT = 114.0

# Asset manifest: (filename, width, height, is_white_mask)
ASSET_SPECS: list[tuple[str, int, int, bool]] = [
    ("card_r6_fill.tga", 64, 64, True),
    ("card_r6_stroke.tga", 64, 64, True),
    ("pill_r4_fill.tga", 64, 32, True),
    ("pill_r4_stroke.tga", 64, 32, True),
    ("gauge_fear_greed.tga", 256, 128, False),
    ("gauge_tech_dial.tga", 256, 128, False),
    ("gauge_needle.tga", 128, 128, False),
    ("dot_node.tga", 32, 32, True),
    ("ring_node.tga", 32, 32, True),
    ("arrow_head.tga", 32, 32, True),
    ("logo_gf.tga", 64, 64, False),
    ("icon_candles.tga", 32, 32, True),
    ("icon_grid_fin.tga", 32, 32, True),
    ("icon_search.tga", 32, 32, True),
    ("icon_back.tga", 32, 32, True),
]

# Monochrome white UI icons (viewBox="0 0 24 24", stroke-width=1.8 -> 32x32 TGA)
GF_ICONS: dict[str, str] = {
    "icon_candles": (
        '<path d="M5 8.5V11M5 17.5V20.5"/>'
        '<rect x="3.3" y="11" width="3.4" height="6.5" rx="0.8"/>'
        '<path d="M12 4.5V8M12 15.5V19"/>'
        '<rect x="10.3" y="8" width="3.4" height="7.5" rx="0.8"/>'
        '<path d="M19 3.5V6.5M19 13V16.5"/>'
        '<rect x="17.3" y="6.5" width="3.4" height="6.5" rx="0.8"/>'
    ),
    "icon_grid_fin": (
        '<rect x="3.2" y="3.2" width="7.2" height="9.4" rx="1.6"/>'
        '<rect x="13.6" y="3.2" width="7.2" height="5.0" rx="1.4"/>'
        '<rect x="3.2" y="15.8" width="7.2" height="5.0" rx="1.4"/>'
        '<rect x="13.6" y="11.4" width="7.2" height="9.4" rx="1.6"/>'
    ),
    "icon_search": (
        '<circle cx="10.75" cy="10.75" r="6.25"/>'
        '<path d="M15.4 15.4l4.85 4.85"/>'
    ),
    "icon_back": (
        '<path d="M19 12H5.25"/>'
        '<path d="M11.25 6L5.25 12l6 6"/>'
    ),
}


def find_chrome_exe(override: Path | None = None) -> Path | None:
    if override is not None:
        return override
    for env_key in ("MM_CHROME_EXE", "CHROME_BIN"):
        val = os.environ.get(env_key, "").strip()
        if val:
            return Path(val)
    for name in ("chrome", "google-chrome", "chromium", "chromium-browser"):
        found = shutil.which(name)
        if found:
            return Path(found)
    candidates: list[Path] = []
    for env_dir in ("PROGRAMFILES", "PROGRAMFILES(X86)", "LOCALAPPDATA"):
        base = os.environ.get(env_dir, "").strip()
        if base:
            candidates.append(Path(base) / "Google" / "Chrome" / "Application" / "chrome.exe")
    candidates.append(Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"))
    for cand in candidates:
        if cand.is_file():
            return cand
    return None


CHROME_EXE: Path | None = find_chrome_exe()


def is_power_of_two(n: int) -> bool:
    return n > 0 and (n & (n - 1)) == 0


def sd_rounded_box(px: float, py: float, cx: float, cy: float, hx: float, hy: float, r: float) -> float:
    qx = abs(px - cx) - (hx - r)
    qy = abs(py - cy) - (hy - r)
    return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r


def sd_triangle(
    px: float,
    py: float,
    ax: float,
    ay: float,
    bx: float,
    by: float,
    cx: float,
    cy: float,
) -> float:
    """Exact signed distance (negative inside) to triangle (a, b, c)."""
    e0x, e0y = bx - ax, by - ay
    e1x, e1y = cx - bx, cy - by
    e2x, e2y = ax - cx, ay - cy

    v0x, v0y = px - ax, py - ay
    v1x, v1y = px - bx, py - by
    v2x, v2y = px - cx, py - cy

    def clamp01(t: float) -> float:
        return 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)

    t0 = clamp01((v0x * e0x + v0y * e0y) / (e0x * e0x + e0y * e0y))
    t1 = clamp01((v1x * e1x + v1y * e1y) / (e1x * e1x + e1y * e1y))
    t2 = clamp01((v2x * e2x + v2y * e2y) / (e2x * e2x + e2y * e2y))

    p0x, p0y = v0x - e0x * t0, v0y - e0y * t0
    p1x, p1y = v1x - e1x * t1, v1y - e1y * t1
    p2x, p2y = v2x - e2x * t2, v2y - e2y * t2

    d2 = min(p0x * p0x + p0y * p0y, p1x * p1x + p1y * p1y, p2x * p2x + p2y * p2y)

    s = 1.0 if (e0x * e2y - e0y * e2x) > 0.0 else -1.0
    c0 = s * (v0x * e0y - v0y * e0x)
    c1 = s * (v1x * e1y - v1y * e1x)
    c2 = s * (v2x * e2y - v2y * e2x)
    inside = min(c0, c1, c2) >= 0.0
    return -math.sqrt(d2) if inside else math.sqrt(d2)


def write_tga_white_alpha(path: Path, width: int, height: int, top_down_alphas: list[int]) -> None:
    """Write uncompressed 32-bit BGRA TGA (type=2, bpp=32, desc=0x08 bottom-left)."""
    if not (is_power_of_two(width) and is_power_of_two(height)):
        raise ValueError(f"Non-power-of-2 dimensions for {path.name}: {width}x{height}")
    if len(top_down_alphas) != width * height:
        raise ValueError(f"Pixel count mismatch for {path.name}: {len(top_down_alphas)} != {width * height}")
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x08)
    buf = bytearray(width * height * 4)
    for y_tga in range(height):
        y_src = height - 1 - y_tga
        src_off = y_src * width
        dst_off = y_tga * width * 4
        for x in range(width):
            a = top_down_alphas[src_off + x]
            idx = dst_off + x * 4
            buf[idx] = 255      # B
            buf[idx + 1] = 255  # G
            buf[idx + 2] = 255  # R
            buf[idx + 3] = a    # A
    path.write_bytes(header + bytes(buf) + TGA_FOOTER)


def write_tga_bgra(path: Path, width: int, height: int, rgba_rows: list[list[tuple[int, int, int, int]]]) -> None:
    """Write uncompressed 32-bit BGRA TGA (type=2, bpp=32, desc=0x08 bottom-left) from top-down RGBA rows."""
    if not (is_power_of_two(width) and is_power_of_two(height)):
        raise ValueError(f"Non-power-of-2 dimensions for {path.name}: {width}x{height}")
    if len(rgba_rows) != height or any(len(row) != width for row in rgba_rows):
        raise ValueError(f"Pixel grid mismatch for {path.name}: expected {width}x{height}")
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x08)
    buf = bytearray(width * height * 4)
    for y_tga in range(height):
        row = rgba_rows[height - 1 - y_tga]
        dst_off = y_tga * width * 4
        for x in range(width):
            r, g, b, a = row[x]
            idx = dst_off + x * 4
            buf[idx] = b
            buf[idx + 1] = g
            buf[idx + 2] = r
            buf[idx + 3] = a
    path.write_bytes(header + bytes(buf) + TGA_FOOTER)


def bleed_transparent_rgb(
    rgba_rows: list[list[tuple[int, int, int, int]]],
    passes: int = 3,
) -> list[list[tuple[int, int, int, int]]]:
    """Dilate visible edge RGB into adjacent alpha=0 pixels to prevent dark bilinear halos in WoW."""
    h = len(rgba_rows)
    w = len(rgba_rows[0])
    # Track which pixels carry valid color (initially any pixel with alpha > 0).
    valid = [[rgba_rows[y][x][3] > 0 for x in range(w)] for y in range(h)]
    cur = [list(row) for row in rgba_rows]
    neighbors = ((-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1))

    for _ in range(passes):
        nxt = [list(row) for row in cur]
        nxt_valid = [list(row) for row in valid]
        for y in range(h):
            for x in range(w):
                if valid[y][x]:
                    continue
                rs = gs = bs = cnt = 0
                for dx, dy in neighbors:
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and valid[ny][nx]:
                        pr, pg, pb, _ = cur[ny][nx]
                        rs += pr
                        gs += pg
                        bs += pb
                        cnt += 1
                if cnt > 0:
                    nxt[y][x] = (round(rs / cnt), round(gs / cnt), round(bs / cnt), 0)
                    nxt_valid[y][x] = True
        cur = nxt
        valid = nxt_valid
    return cur


def render_box_pair(
    width: int,
    height: int,
    radius: float,
    margin: float,
    stroke_w: float,
) -> tuple[list[int], list[int]]:
    """Compute top-down alpha maps for crisp rounded (fill, 1px stroke) via 8x8 supersampled SDF."""
    cx = width / 2.0
    cy = height / 2.0
    hx = cx - margin
    hy = cy - margin
    fill_alphas = [0] * (width * height)
    stroke_alphas = [0] * (width * height)
    sub = 8
    inv_sub = 1.0 / sub
    inv_total = 1.0 / (sub * sub)

    for y in range(height):
        row_off = y * width
        for x in range(width):
            sd_c = sd_rounded_box(x + 0.5, y + 0.5, cx, cy, hx, hy, radius)
            if sd_c < -(stroke_w + 1.5):
                fill_alphas[row_off + x] = 255
                stroke_alphas[row_off + x] = 0
                continue
            if sd_c > 1.5:
                fill_alphas[row_off + x] = 0
                stroke_alphas[row_off + x] = 0
                continue

            f_acc = 0
            s_acc = 0
            for sy in range(sub):
                py = y + (sy + 0.5) * inv_sub
                for sx in range(sub):
                    px = x + (sx + 0.5) * inv_sub
                    sd = sd_rounded_box(px, py, cx, cy, hx, hy, radius)
                    if sd <= 0.0:
                        f_acc += 1
                    if -stroke_w <= sd <= 0.0:
                        s_acc += 1
            fill_alphas[row_off + x] = round(f_acc * inv_total * 255.0)
            stroke_alphas[row_off + x] = round(s_acc * inv_total * 255.0)

    return fill_alphas, stroke_alphas


def render_dot_and_ring(size: int = 32, r_outer: float = 14.0, stroke_w: float = 2.5) -> tuple[list[int], list[int]]:
    """Render 32x32 anti-aliased solid dot and crisp hollow ring (2.5px stroke)."""
    cx = cy = size / 2.0
    r_inner = r_outer - stroke_w
    dot_a = [0] * (size * size)
    ring_a = [0] * (size * size)
    sub = 8
    inv_sub = 1.0 / sub
    inv_total = 1.0 / (sub * sub)

    for y in range(size):
        row_off = y * size
        for x in range(size):
            dc = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
            if dc < r_inner - 1.5:
                dot_a[row_off + x] = 255
                ring_a[row_off + x] = 0
                continue
            if dc > r_outer + 1.5:
                dot_a[row_off + x] = 0
                ring_a[row_off + x] = 0
                continue

            d_acc = 0
            r_acc = 0
            for sy in range(sub):
                py = y + (sy + 0.5) * inv_sub
                for sx in range(sub):
                    px = x + (sx + 0.5) * inv_sub
                    dist = math.hypot(px - cx, py - cy)
                    if dist <= r_outer:
                        d_acc += 1
                        if dist >= r_inner:
                            r_acc += 1
            dot_a[row_off + x] = round(d_acc * inv_total * 255.0)
            ring_a[row_off + x] = round(r_acc * inv_total * 255.0)

    return dot_a, ring_a


def render_arrow_head(size: int = 32) -> list[int]:
    """Render crisp right-pointing (0 rad = East) triangular RRG arrowhead in 32x32."""
    # Balanced around (16, 16) with all vertices inside radius 12.5px for clip-free 360 deg rotation.
    ax, ay = 28.0, 16.0
    bx, by = 8.0, 6.5
    cx, cy = 8.0, 25.5
    alphas = [0] * (size * size)
    sub = 8
    inv_sub = 1.0 / sub
    inv_total = 1.0 / (sub * sub)

    for y in range(size):
        row_off = y * size
        for x in range(size):
            sc = sd_triangle(x + 0.5, y + 0.5, ax, ay, bx, by, cx, cy)
            if sc < -1.5:
                alphas[row_off + x] = 255
                continue
            if sc > 1.5:
                alphas[row_off + x] = 0
                continue
            acc = 0
            for sy in range(sub):
                py = y + (sy + 0.5) * inv_sub
                for sx in range(sub):
                    px = x + (sx + 0.5) * inv_sub
                    if sd_triangle(px, py, ax, ay, bx, by, cx, cy) <= 0.0:
                        acc += 1
            alphas[row_off + x] = round(acc * inv_total * 255.0)

    return alphas


def _polar(cx: float, cy: float, deg: float, r: float) -> tuple[float, float]:
    rad = math.radians(deg)
    return cx + r * math.cos(rad), cy - r * math.sin(rad)


def _arc_sector_path(cx: float, cy: float, a_start: float, a_end: float, r_out: float, r_in: float) -> str:
    """SVG path for an annular arc sector from a_start deg to a_end deg (CCW from East)."""
    x1, y1 = _polar(cx, cy, a_start, r_out)
    x2, y2 = _polar(cx, cy, a_end, r_out)
    x3, y3 = _polar(cx, cy, a_end, r_in)
    x4, y4 = _polar(cx, cy, a_start, r_in)
    large_arc = 1 if abs(a_start - a_end) > 180.0 else 0
    return (
        f"M {x1:.3f} {y1:.3f} "
        f"A {r_out:.3f} {r_out:.3f} 0 {large_arc} 1 {x2:.3f} {y2:.3f} "
        f"L {x3:.3f} {y3:.3f} "
        f"A {r_in:.3f} {r_in:.3f} 0 {large_arc} 0 {x4:.3f} {y4:.3f} Z"
    )


def build_fear_greed_svg() -> str:
    """256x128 semi-circular 5-zone Fear/Greed arc synced to 25/42/58/75 cutoffs."""
    cx, cy = GAUGE_CX, GAUGE_CY
    r_out = GAUGE_R_OUT
    r_in = 84.0

    # Score-to-angle mapping: 0 -> 180 deg, 100 -> 0 deg.
    # Regime cutoffs: 25 (135.0 deg), 42 (104.4 deg), 58 (75.6 deg), 75 (45.0 deg) with 2.4 deg dark gaps.
    zones = [
        (180.0, 136.2, "#B91C3C"),  # Deep Crimson Extreme Fear (0..25)
        (133.8, 105.6, "#F6465D"),  # Crimson Fear (25..42)
        (103.2, 76.8, "#F0B90B"),   # Amber Neutral (42..58)
        (74.4, 46.2, "#00C087"),    # Emerald Greed (58..75)
        (43.8, 0.0, "#2EE5B5"),     # Bright Teal Extreme Greed (75..100)
    ]
    gaps = [
        (136.2, 133.8),
        (105.6, 103.2),
        (76.8, 74.4),
        (46.2, 43.8),
    ]

    parts: list[str] = [
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 128" width="256" height="128">',
        "<defs>",
        f'<radialGradient id="fgBevel" cx="{cx}" cy="{cy}" r="{r_out}" gradientUnits="userSpaceOnUse">',
        '<stop offset="73%" stop-color="#000000" stop-opacity="0.16"/>',
        '<stop offset="86%" stop-color="#FFFFFF" stop-opacity="0.03"/>',
        '<stop offset="97%" stop-color="#FFFFFF" stop-opacity="0.12"/>',
        '<stop offset="100%" stop-color="#FFFFFF" stop-opacity="0.22"/>',
        "</radialGradient>",
        f'<clipPath id="fgRingClip"><path d="{_arc_sector_path(cx, cy, 180.0, 0.0, r_out, r_in)}"/></clipPath>',
        "</defs>",
    ]
    # Thin crisp dark gap backing strictly inside gap sectors
    for g0, g1 in gaps:
        parts.append(f'<path d="{_arc_sector_path(cx, cy, g0, g1, r_out, r_in)}" fill="#0B0F17" fill-opacity="0.96"/>')
    # Colored zones
    for a0, a1, col in zones:
        parts.append(f'<path d="{_arc_sector_path(cx, cy, a0, a1, r_out, r_in)}" fill="{col}"/>')
    # Subtle depth/catchlight bevel over colored zones only
    parts.append('<g clip-path="url(#fgRingClip)">')
    for a0, a1, _ in zones:
        parts.append(f'<path d="{_arc_sector_path(cx, cy, a0, a1, r_out, r_in)}" fill="url(#fgBevel)"/>')
    parts.append("</g>")
    parts.append("</svg>")
    return "".join(parts)


def build_tech_dial_svg() -> str:
    """256x128 TradingView 5-zone semi-circular speedometer arc + crisp inner ticks."""
    cx, cy = GAUGE_CX, GAUGE_CY
    r_out = GAUGE_R_OUT
    r_in = 88.0

    zones = [
        (180.0, 145.0, "#F6465D"),  # Strong Sell crimson
        (143.0, 109.0, "#EA6A6A"),  # Sell coral red
        (107.0, 73.0, "#788496"),   # Neutral slate
        (71.0, 37.0, "#26A69A"),    # Buy teal (synced to Model/DeepDive)
        (35.0, 0.0, "#00C087"),     # Strong Buy emerald
    ]
    gaps = [
        (145.0, 143.0),
        (109.0, 107.0),
        (73.0, 71.0),
        (37.0, 35.0),
    ]

    parts: list[str] = [
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 128" width="256" height="128">',
        "<defs>",
        f'<radialGradient id="tdBevel" cx="{cx}" cy="{cy}" r="{r_out}" gradientUnits="userSpaceOnUse">',
        '<stop offset="76%" stop-color="#000000" stop-opacity="0.16"/>',
        '<stop offset="88%" stop-color="#FFFFFF" stop-opacity="0.03"/>',
        '<stop offset="97%" stop-color="#FFFFFF" stop-opacity="0.13"/>',
        '<stop offset="100%" stop-color="#FFFFFF" stop-opacity="0.22"/>',
        "</radialGradient>",
        "</defs>",
    ]
    # Subtle inner recessed dark scale track inside the colored band
    parts.append(f'<path d="{_arc_sector_path(cx, cy, 180.0, 0.0, 83.5, 77.5)}" fill="#1B2233" fill-opacity="0.82"/>')

    # Crisp thin dark gaps between the 5 colored zones
    for g0, g1 in gaps:
        parts.append(f'<path d="{_arc_sector_path(cx, cy, g0, g1, r_out, r_in)}" fill="#0B0F17" fill-opacity="0.96"/>')

    # 5 colored speedometer zones + subtle bevel sheen
    for a0, a1, col in zones:
        d = _arc_sector_path(cx, cy, a0, a1, r_out, r_in)
        parts.append(f'<path d="{d}" fill="{col}"/>')
        parts.append(f'<path d="{d}" fill="url(#tdBevel)"/>')

    # Crisp radial speedometer ticks inside the inner ring (major every 36 deg on zone boundaries, minor every 18 deg)
    for deg in range(180, -1, -18):
        major = (deg % 36) == 0
        x1, y1 = _polar(cx, cy, float(deg), 84.0)
        x2, y2 = _polar(cx, cy, float(deg), 71.0 if major else 76.5)
        col = "#7C88A0" if major else "#465066"
        sw = "2.1" if major else "1.4"
        parts.append(
            f'<line x1="{x1:.2f}" y1="{y1:.2f}" x2="{x2:.2f}" y2="{y2:.2f}" '
            f'stroke="{col}" stroke-width="{sw}" stroke-linecap="round"/>'
        )

    parts.append("</svg>")
    return "".join(parts)


def build_gauge_needle_svg() -> str:
    """128x128 high-contrast tapering needle pointing STRAIGHT UP (0 rad), pivot at (64,64)."""
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">'
        "<defs>"
        '<radialGradient id="capGlow" cx="64" cy="64" r="15" gradientUnits="userSpaceOnUse">'
        '<stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.42"/>'
        '<stop offset="48%" stop-color="#93C5FD" stop-opacity="0.18"/>'
        '<stop offset="80%" stop-color="#38BDF8" stop-opacity="0.05"/>'
        '<stop offset="100%" stop-color="#38BDF8" stop-opacity="0.0"/>'
        "</radialGradient>"
        '<linearGradient id="bladeL" x1="59" y1="10" x2="64" y2="76" gradientUnits="userSpaceOnUse">'
        '<stop offset="0%" stop-color="#FFFFFF"/>'
        '<stop offset="100%" stop-color="#E8EFF9"/>'
        "</linearGradient>"
        '<linearGradient id="bladeR" x1="64" y1="10" x2="69" y2="76" gradientUnits="userSpaceOnUse">'
        '<stop offset="0%" stop-color="#F0F5FC"/>'
        '<stop offset="100%" stop-color="#C8D5E8"/>'
        "</linearGradient>"
        "</defs>"
        # Subtle glowing pivot cap halo
        '<circle cx="64" cy="64" r="15" fill="url(#capGlow)"/>'
        # Dark contrast backing contour so needle pops cleanly against bright or dark zones
        '<polygon points="64,9.0 69.2,64 66.2,76.0 61.8,76.0 58.8,64" '
        'fill="#0B0F17" fill-opacity="0.88" stroke="#0B0F17" stroke-width="1.1" stroke-linejoin="round"/>'
        # Split-facet metallic blade (tip at 64,10.5; counterweight tail at 64,74.8)
        '<polygon points="64,10.5 64,74.8 62.2,74.8 59.8,64" fill="url(#bladeL)"/>'
        '<polygon points="64,10.5 68.2,64 65.8,74.8 64,74.8" fill="url(#bladeR)"/>'
        # Centered sleek pivot cap at (64,64)
        '<circle cx="64" cy="64" r="7.8" fill="#0D121C" stroke="#E6EEF8" stroke-width="1.9"/>'
        '<circle cx="64" cy="64" r="4.9" fill="#1C2538"/>'
        '<circle cx="64" cy="64" r="2.7" fill="#FFFFFF"/>'
        "</svg>"
    )


def build_logo_gf_svg() -> str:
    """64x64 custom Goblin Finance emerald-obsidian badge with gold-white GF monogram and rising candle-coin mark."""
    # Bold geometric G (x=11..32, y=16..48) in goblin gold; crisp geometric F (x=36..53, y=16..48) in white,
    # paired with an ascending emerald candlestick duo tucked beneath F's crossbar and a subtle coin ring.
    g_path = (
        "M 31.5 23.0 L 31.5 16.5 L 18.0 16.5 "
        "C 13.6 16.5 11.0 19.2 11.0 23.6 L 11.0 40.4 "
        "C 11.0 44.8 13.6 47.5 18.0 47.5 L 31.5 47.5 "
        "L 31.5 30.2 L 21.5 30.2 L 21.5 35.4 L 26.0 35.4 "
        "L 26.0 41.8 L 18.6 41.8 C 17.2 41.8 16.6 41.1 16.6 39.8 "
        "L 16.6 24.2 C 16.6 22.9 17.2 22.2 18.6 22.2 L 31.5 22.2 Z"
    )
    f_path = (
        "M 36.0 16.5 L 53.0 16.5 L 53.0 22.2 L 41.8 22.2 "
        "L 41.8 29.4 L 50.8 29.4 L 50.8 34.8 L 41.8 34.8 "
        "L 41.8 47.5 L 36.0 47.5 Z"
    )
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">'
        "<defs>"
        '<linearGradient id="gfBg" x1="2" y1="2" x2="62" y2="62" gradientUnits="userSpaceOnUse">'
        '<stop offset="0%" stop-color="#124538"/>'
        '<stop offset="48%" stop-color="#0B2220"/>'
        '<stop offset="100%" stop-color="#09131C"/>'
        "</linearGradient>"
        '<linearGradient id="gfRim" x1="4" y1="2" x2="60" y2="62" gradientUnits="userSpaceOnUse">'
        '<stop offset="0%" stop-color="#FDE68A" stop-opacity="0.95"/>'
        '<stop offset="52%" stop-color="#F59E0B" stop-opacity="0.88"/>'
        '<stop offset="100%" stop-color="#00C087" stop-opacity="0.90"/>'
        "</linearGradient>"
        '<linearGradient id="gfSheen" x1="32" y1="2" x2="32" y2="62" gradientUnits="userSpaceOnUse">'
        '<stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.16"/>'
        '<stop offset="46%" stop-color="#FFFFFF" stop-opacity="0.0"/>'
        '<stop offset="100%" stop-color="#000000" stop-opacity="0.14"/>'
        "</linearGradient>"
        '<linearGradient id="gfGold" x1="11" y1="16" x2="32" y2="48" gradientUnits="userSpaceOnUse">'
        '<stop offset="0%" stop-color="#FEF08A"/>'
        '<stop offset="48%" stop-color="#F6C343"/>'
        '<stop offset="100%" stop-color="#D97706"/>'
        "</linearGradient>"
        '<linearGradient id="gfCandle" x1="45" y1="36" x2="53" y2="48" gradientUnits="userSpaceOnUse">'
        '<stop offset="0%" stop-color="#2EE5B5"/>'
        '<stop offset="100%" stop-color="#00C087"/>'
        "</linearGradient>"
        "</defs>"
        # Rounded badge (60x60 centered in 64x64 -> crisp 2px transparent outer margin)
        '<rect x="2" y="2" width="60" height="60" rx="14" ry="14" fill="url(#gfBg)"/>'
        '<rect x="2" y="2" width="60" height="60" rx="14" ry="14" fill="url(#gfSheen)"/>'
        # Subtle goblin coin ring motif inside badge
        '<circle cx="32" cy="32" r="24.2" fill="none" stroke="#F6C343" stroke-opacity="0.20" stroke-width="1.3"/>'
        '<rect x="2.9" y="2.9" width="58.2" height="58.2" rx="13.1" ry="13.1" '
        'fill="none" stroke="url(#gfRim)" stroke-width="1.8"/>'
        # Subtle drop shadows for crisp contrast at 24x24
        f'<path d="{g_path}" transform="translate(0 1.4)" fill="#040A0E" fill-opacity="0.52"/>'
        f'<path d="{f_path}" transform="translate(0 1.4)" fill="#040A0E" fill-opacity="0.52"/>'
        # Gold G + crisp White F
        f'<path d="{g_path}" fill="url(#gfGold)"/>'
        f'<path d="{f_path}" fill="#F8FAFC"/>'
        # Ascending emerald candlestick accent tucked in bottom-right pocket under F
        '<line x1="46.2" y1="39.2" x2="46.2" y2="48.2" stroke="#2EE5B5" stroke-width="1.4" stroke-linecap="round"/>'
        '<rect x="44.3" y="41.4" width="3.8" height="5.2" rx="0.9" fill="url(#gfCandle)"/>'
        '<line x1="51.8" y1="35.6" x2="51.8" y2="47.8" stroke="#2EE5B5" stroke-width="1.4" stroke-linecap="round"/>'
        '<rect x="49.9" y="37.6" width="3.8" height="8.2" rx="0.9" fill="url(#gfCandle)"/>'
        "</svg>"
    )


def build_rasterizer_html(jobs: list[dict[str, object]]) -> str:
    payload = json.dumps(jobs)
    return f"""<!DOCTYPE html>
<html>
<head><meta charset="utf-8" /></head>
<body>
<script>
const JOBS = {payload};
function bytesToBase64(bytes) {{
  let out = '';
  const chunk = 8192;
  for (let i = 0; i < bytes.length; i += chunk) {{
    const slice = bytes.subarray(i, Math.min(i + chunk, bytes.length));
    let s = '';
    for (let j = 0; j < slice.length; j++) s += String.fromCharCode(slice[j]);
    out += s;
  }}
  return btoa(out);
}}
async function run() {{
  const results = {{}};
  const canvas = document.createElement('canvas');
  const ctx = canvas.getContext('2d', {{ willReadFrequently: true }});

  for (const job of JOBS) {{
    canvas.width = job.width;
    canvas.height = job.height;
    const url = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(job.svg);
    const img = new Image();
    img.src = url;
    await img.decode();
    ctx.clearRect(0, 0, job.width, job.height);
    ctx.drawImage(img, 0, 0, job.width, job.height);
    const data = ctx.getImageData(0, 0, job.width, job.height).data;
    if (job.mode === 'alpha') {{
      const alpha = new Uint8Array(job.width * job.height);
      for (let i = 0; i < alpha.length; i++) {{
        alpha[i] = data[i * 4 + 3];
      }}
      results[job.name] = bytesToBase64(alpha);
    }} else {{
      results[job.name] = bytesToBase64(data);
    }}
  }}

  await fetch('/submit', {{
    method: 'POST',
    headers: {{ 'Content-Type': 'application/json' }},
    body: JSON.stringify(results)
  }});
}}
run();
</script>
</body>
</html>
"""


def rasterize_svgs_via_chrome(jobs: list[dict[str, object]]) -> dict[str, bytes]:
    if CHROME_EXE is None or not CHROME_EXE.exists():
        raise FileNotFoundError("Chrome executable not found (pass --chrome-exe or set CHROME_BIN)")

    html_content = build_rasterizer_html(jobs)
    captured: dict[str, str] = {}
    done_event = threading.Event()

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, format: str, *args) -> None:
            pass

        def do_GET(self) -> None:
            body = html_content.encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_POST(self) -> None:
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length)
            captured.update(json.loads(raw.decode("utf-8")))
            self.send_response(200)
            self.end_headers()
            done_event.set()

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    srv_thread = threading.Thread(target=server.serve_forever, daemon=True)
    srv_thread.start()

    with tempfile.TemporaryDirectory(prefix="mm_gf_chrome_") as tmp_profile:
        proc = subprocess.Popen(
            [
                str(CHROME_EXE),
                "--headless=new",
                "--disable-gpu",
                "--no-sandbox",
                "--no-first-run",
                "--disable-extensions",
                f"--user-data-dir={tmp_profile}",
                f"http://127.0.0.1:{port}/",
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            if not done_event.wait(timeout=30.0):
                raise TimeoutError("Timed out waiting for headless Chrome SVG rasterization")
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5.0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=5.0)
            server.shutdown()
            server.server_close()

    out: dict[str, bytes] = {}
    for job in jobs:
        name = str(job["name"])
        w = int(job["width"])
        h = int(job["height"])
        mode = str(job["mode"])
        if name not in captured:
            raise KeyError(f"Missing SVG output from Chrome: {name}")
        raw_bytes = base64.b64decode(captured[name])
        expected = w * h if mode == "alpha" else w * h * 4
        if len(raw_bytes) != expected:
            raise ValueError(f"Unexpected byte length for {name}: {len(raw_bytes)} != {expected}")
        out[name] = raw_bytes
    return out


def unpack_rgba_rows(raw: bytes, width: int, height: int) -> list[list[tuple[int, int, int, int]]]:
    rows: list[list[tuple[int, int, int, int]]] = []
    for y in range(height):
        row: list[tuple[int, int, int, int]] = []
        base = y * width * 4
        for x in range(width):
            i = base + x * 4
            row.append((raw[i], raw[i + 1], raw[i + 2], raw[i + 3]))
        rows.append(row)
    return rows


def verify_tga_asset(
    path: Path,
    expected_w: int,
    expected_h: int,
    white_mask: bool,
) -> tuple[int, int, int, int]:
    """Verify TGA 2.0 header, footer, power-of-2 dimensions, color contract, and shape invariants."""
    if not path.is_file():
        raise FileNotFoundError(f"Missing asset: {path}")
    data = path.read_bytes()
    if len(data) < 44:
        raise ValueError(f"{path.name}: file too short ({len(data)} bytes)")

    id_len, cmap_type, img_type, _, _, _, _, _, w, h, bpp, desc = struct.unpack("<BBBHHBHHHHBB", data[:18])
    if id_len != 0 or cmap_type != 0 or img_type != 2 or bpp != 32 or desc != 0x08:
        raise ValueError(
            f"{path.name}: bad TGA header (type={img_type}, bpp={bpp}, desc=0x{desc:02x})"
        )
    if not (is_power_of_two(w) and is_power_of_two(h)):
        raise ValueError(f"{path.name}: {w}x{h} is not power-of-2")
    if (w, h) != (expected_w, expected_h):
        raise ValueError(f"{path.name}: {w}x{h} != expected {expected_w}x{expected_h}")
    expected_len = 18 + w * h * 4 + 26
    if len(data) != expected_len:
        raise ValueError(f"{path.name}: size {len(data)} != expected {expected_len}")
    if data[-26:] != TGA_FOOTER:
        raise ValueError(f"{path.name}: missing TGA 2.0 footer")

    px = data[18 : 18 + w * h * 4]

    def pixel_top_down(x: int, y: int) -> tuple[int, int, int, int]:
        y_tga = h - 1 - y
        off = (y_tga * w + x) * 4
        return px[off + 2], px[off + 1], px[off], px[off + 3]

    max_alpha = 0
    min_alpha = 255
    opaque_count = 0
    colors: set[tuple[int, int, int]] = set()
    for i in range(w * h):
        off = i * 4
        b, g, r, a = px[off], px[off + 1], px[off + 2], px[off + 3]
        if white_mask and (r, g, b) != (255, 255, 255):
            raise ValueError(f"{path.name}: non-white RGB ({r},{g},{b}) at pixel {i}")
        if a > max_alpha:
            max_alpha = a
        if a < min_alpha:
            min_alpha = a
        if a >= 128:
            opaque_count += 1
            if not white_mask:
                colors.add((r, g, b))

    if max_alpha < 200:
        raise ValueError(f"{path.name}: weak or empty alpha channel (max_alpha={max_alpha})")
    if min_alpha != 0:
        raise ValueError(f"{path.name}: expected transparent outer pixels (min_alpha={min_alpha})")
    if not white_mask and len(colors) < 12:
        raise ValueError(f"{path.name}: insufficient color variation ({len(colors)} colors)")

    # Shape-specific invariants (top-down coordinates)
    name = path.name
    if name in ("card_r6_fill.tga", "pill_r4_fill.tga"):
        if pixel_top_down(0, 0)[3] != 0 or pixel_top_down(w // 2, h // 2)[3] != 255:
            raise ValueError(f"{name}: corner transparency or center fill invariant failed")
    elif name in ("card_r6_stroke.tga", "pill_r4_stroke.tga"):
        if pixel_top_down(0, 0)[3] != 0 or pixel_top_down(w // 2, h // 2)[3] != 0:
            raise ValueError(f"{name}: transparent corner/interior invariant failed")
        if pixel_top_down(w // 2, 0)[3] < 240:
            raise ValueError(f"{name}: top border stroke missing")
    elif name == "ring_node.tga":
        if pixel_top_down(16, 16)[3] != 0:
            raise ValueError(f"{name}: hollow center invariant failed")
    elif name == "dot_node.tga":
        if pixel_top_down(16, 16)[3] != 255 or pixel_top_down(0, 0)[3] != 0:
            raise ValueError(f"{name}: circle fill/margin invariant failed")
    elif name == "arrow_head.tga":
        if pixel_top_down(25, 16)[3] < 200 or pixel_top_down(2, 16)[3] != 0:
            raise ValueError(f"{name}: East-pointing arrowhead invariant failed")
    elif name in ("gauge_fear_greed.tga", "gauge_tech_dial.tga"):
        if pixel_top_down(0, 0)[3] != 0 or pixel_top_down(w - 1, 0)[3] != 0:
            raise ValueError(f"{name}: transparent outside-arc corner invariant failed")
        if pixel_top_down(128, 122)[3] != 0:
            raise ValueError(f"{name}: transparent interior pivot invariant failed")
        if pixel_top_down(128, 20)[3] < 240:
            raise ValueError(f"{name}: top arc apex opaque invariant failed")
    elif name == "gauge_needle.tga":
        if pixel_top_down(64, 64)[3] != 255:
            raise ValueError(f"{name}: centered pivot opaque invariant failed")
        if pixel_top_down(64, 24)[3] < 240 or pixel_top_down(64, 118)[3] != 0:
            raise ValueError(f"{name}: straight-up (0 rad) needle orientation invariant failed")
    elif name == "logo_gf.tga":
        if pixel_top_down(0, 0)[3] != 0 or pixel_top_down(32, 32)[3] != 255:
            raise ValueError(f"{name}: badge margin/center opaque invariant failed")

    return w, h, max_alpha, opaque_count


def build_all() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    # 1. 9-slice card masks (64x64, r=6px, 1px stroke)
    card_fill, card_stroke = render_box_pair(64, 64, radius=6.0, margin=0.0, stroke_w=1.15)
    write_tga_white_alpha(OUT_DIR / "card_r6_fill.tga", 64, 64, card_fill)
    write_tga_white_alpha(OUT_DIR / "card_r6_stroke.tga", 64, 64, card_stroke)

    # 2. Pill masks (64x32, r=4px, 1px stroke)
    pill_fill, pill_stroke = render_box_pair(64, 32, radius=4.0, margin=0.0, stroke_w=1.15)
    write_tga_white_alpha(OUT_DIR / "pill_r4_fill.tga", 64, 32, pill_fill)
    write_tga_white_alpha(OUT_DIR / "pill_r4_stroke.tga", 64, 32, pill_stroke)

    # 3. Plot markers: dot_node, ring_node (2.5px stroke), arrow_head (32x32)
    dot_a, ring_a = render_dot_and_ring(size=32, r_outer=14.0, stroke_w=2.5)
    write_tga_white_alpha(OUT_DIR / "dot_node.tga", 32, 32, dot_a)
    write_tga_white_alpha(OUT_DIR / "ring_node.tga", 32, 32, ring_a)
    write_tga_white_alpha(OUT_DIR / "arrow_head.tga", 32, 32, render_arrow_head(size=32))

    # 4. Headless Chrome SVG rasterization for full-color gauges, needle, logo, and 4 UI icons
    jobs: list[dict[str, object]] = [
        {"name": "gauge_fear_greed", "width": 256, "height": 128, "mode": "rgba", "svg": build_fear_greed_svg()},
        {"name": "gauge_tech_dial", "width": 256, "height": 128, "mode": "rgba", "svg": build_tech_dial_svg()},
        {"name": "gauge_needle", "width": 128, "height": 128, "mode": "rgba", "svg": build_gauge_needle_svg()},
        {"name": "logo_gf", "width": 64, "height": 64, "mode": "rgba", "svg": build_logo_gf_svg()},
    ]
    for icon_name, body in GF_ICONS.items():
        svg = (
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="32" height="32" '
            'fill="none" stroke="#FFFFFF" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">'
            f"{body}</svg>"
        )
        jobs.append({"name": icon_name, "width": 32, "height": 32, "mode": "alpha", "svg": svg})

    rasterized = rasterize_svgs_via_chrome(jobs)

    for name, w, h in (
        ("gauge_fear_greed", 256, 128),
        ("gauge_tech_dial", 256, 128),
        ("gauge_needle", 128, 128),
        ("logo_gf", 64, 64),
    ):
        rows = unpack_rgba_rows(rasterized[name], w, h)
        rows = bleed_transparent_rgb(rows, passes=3)
        write_tga_bgra(OUT_DIR / f"{name}.tga", w, h, rows)

    for icon_name in GF_ICONS:
        write_tga_white_alpha(OUT_DIR / f"{icon_name}.tga", 32, 32, list(rasterized[icon_name]))


def main() -> int:
    global CHROME_EXE
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--verify", action="store_true", help="Only verify existing Goblin Finance TGA assets")
    ap.add_argument("--chrome-exe", type=Path, default=CHROME_EXE, help="Chrome executable for SVG rasterization")
    args = ap.parse_args()
    CHROME_EXE = find_chrome_exe(args.chrome_exe)

    if not args.verify:
        build_all()

    for fname, exp_w, exp_h, white_mask in ASSET_SPECS:
        p = OUT_DIR / fname
        w, h, max_a, opaque_n = verify_tga_asset(p, exp_w, exp_h, white_mask)
        kind = "white-mask" if white_mask else "rgba-color"
        print(f"OK {fname:24s} {w:3d}x{h:<3d} {kind:10s} type=2 bpp=32 desc=0x08 max_a={max_a:3d} px={opaque_n}")

    print(f"VERIFIED_COUNT={len(ASSET_SPECS)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
