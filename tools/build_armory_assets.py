"""Build crisp Armory stat badge/socket .tga icons and Concept J wardrobe .blp textures for MerchantMaster.

Copyright (c) MerchantMaster Contributors. All Rights Reserved.

Outputs 13 uncompressed 32-bit BGRA .tga files (image_type=2, bpp=32,
descriptor=0x08 bottom-left origin, TGA 2.0 footer) into Assets/armory/:
  - 11 monochrome white (#FFFFFF, transparent outside) 128x128 vector icons
    rasterized from clean-room SVG via headless Google Chrome <canvas>:
      stat_frame.tga, stat_heart.tga, stat_mana.tga, stat_rage.tga,
      stat_energy.tga, stat_str.tga, stat_int.tga, stat_agi.tga,
      stat_sta.tga, stat_crit.tga, stat_spi.tga
  - 1 pure white 64x64 crisp 3px outer square border (pixel-exact procedural):
      slot_border.tga
  - 1 pure white 64x64 crisp thin circular ring (r=27, stroke=4.5, supersampled):
      enchant_socket.tga

And 4 native WoW BLP2 textures with full mipmap chains into Assets/armory/:
  - wardrobe_bg.blp      (512x1024, DXT1 opaque, 11 mips)
  - wardrobe_frame.blp   (512x1024, DXT5 RGBA,   11 mips)
  - wardrobe_slot.blp    (64x64,    DXT5 RGBA,    7 mips)
  - wardrobe_divider.blp (512x32,   DXT5 RGBA,   10 mips)

Usage:
  python tools/build_armory_assets.py --verify
  python tools/build_armory_assets.py --source-dir path/to/wardrobe_src --wardrobe-only
  python tools/build_armory_assets.py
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
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT_DIR / "Assets" / "armory"
TGA_FOOTER = b"\x00" * 8 + b"TRUEVISION-XFILE.\x00"
ICON_SIZE = 128
SLOT_BORDER_SIZE = 64
SLOT_BORDER_PX = 3
ENCHANT_SOCKET_SIZE = 64
ENCHANT_SOCKET_RADIUS = 27.0
ENCHANT_SOCKET_STROKE = 4.5

BLP2_MAGIC = b"BLP2"
BLP2_HEADER_SIZE = 148
BLP2_PALETTE_SIZE = 1024
BLP2_DATA_OFFSET = BLP2_HEADER_SIZE + BLP2_PALETTE_SIZE

# (filename, width, height, opaque_dxt1)
EXPECTED_BLP_FILES: list[tuple[str, int, int, bool]] = [
    ("wardrobe_bg.blp", 512, 1024, True),
    ("wardrobe_frame.blp", 512, 1024, False),
    ("wardrobe_slot.blp", 64, 64, False),
    ("wardrobe_divider.blp", 512, 32, False),
]

WARDROBE_SOURCE_NAMES: dict[str, str] = {
    "wardrobe_bg.blp": "wardrobe_bg_src.png",
    "wardrobe_frame.blp": "wardrobe_frame_src.png",
    "wardrobe_slot.blp": "wardrobe_slot_src.png",
    "wardrobe_divider.blp": "wardrobe_divider_src.png",
}

# WCAG relative luminance ceilings (fraction 0..1)
BG_WELL_CLAMP_LUM = 0.085
BG_WELL_VERIFY_MAX_LUM = 0.090
SLOT_WELL_CLAMP_LUM = 0.090
SLOT_WELL_VERIFY_MAX_LUM = 0.120

# Precomputed sRGB byte (0..255) -> linear light lookup table for fast pure-Python luminance checks
_SRGB_TO_LIN_LUT: tuple[float, ...] = tuple(
    (c / 255.0) / 12.92 if (c / 255.0) <= 0.03928 else (((c / 255.0) + 0.055) / 1.055) ** 2.4
    for c in range(256)
)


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


# Clean-room 128x128 monochrome white SVG glyphs (tinted via SetVertexColor in Lua).
# All glyphs fill ~86-94% of the 128x128 viewBox so they stay crisp and well-proportioned
# when rendered at 34-38px (stat_frame) and 22x22px (stat glyphs) in-game.
ARMORY_SVGS: dict[str, str] = {
    # Geometric circle (r=57) + outer square corners (half-side=53, intersection offset=20.98)
    # with uniform 4.6px (~3.6%) stroke weight (~1.35px at 38px) and zero chord overlap inside the ring.
    "stat_frame": (
        '<g fill="none" stroke="#FFFFFF" stroke-width="4.6" stroke-linejoin="miter" stroke-linecap="butt">'
        '<circle cx="64" cy="64" r="57"/>'
        '<path d="M43.02 11 L11 11 L11 43.02"/>'
        '<path d="M84.98 11 L117 11 L117 43.02"/>'
        '<path d="M117 84.98 L117 117 L84.98 117"/>'
        '<path d="M43.02 117 L11 117 L11 84.98"/>'
        "</g>"
    ),
    # Bold symmetrical solid heart silhouette (Health)
    "stat_heart": (
        '<path fill="#FFFFFF" d="M64 115 '
        "C64 115 11 84 11 46 "
        "C11 25 26 15 42 15 "
        "C53 15 60 21 64 29 "
        "C68 21 75 15 86 15 "
        "C102 15 117 25 117 46 "
        'C117 84 64 115 64 115 Z"/>'
    ),
    # Conical potion flask with rim, hollow neck/upper chamber, and solid liquid base (Mana)
    "stat_mana": (
        '<rect x="33" y="10" width="62" height="12" rx="6" fill="#FFFFFF"/>'
        '<path fill="none" stroke="#FFFFFF" stroke-width="11" stroke-linejoin="round" stroke-linecap="round" '
        'd="M48 21 L48 48 L18 108 L110 108 L80 48 L80 21"/>'
        '<path fill="#FFFFFF" d="M35 72 L93 72 L111 108 L17 108 Z"/>'
    ),
    # Crisp dynamic flame silhouette with inner negative-space flame core (Rage)
    "stat_rage": (
        '<path fill="#FFFFFF" fill-rule="evenodd" d="'
        "M64 120 "
        "C34 120 17 100 17 75 "
        "C17 55 28 40 37 29 "
        "C37 40 42 46 47 48 "
        "C45 30 55 15 68 6 "
        "C67 21 75 30 82 39 "
        "C87 35 92 29 94 22 "
        "C105 37 111 55 111 75 "
        "C111 100 94 120 64 120 Z "
        "M64 106 "
        "C76 106 83 97 83 86 "
        "C83 76 75 68 66 57 "
        "C56 68 47 76 47 86 "
        'C47 97 53 106 64 106 Z"/>'
    ),
    # Crisp sharp lightning bolt silhouette (Energy)
    "stat_energy": (
        '<path fill="#FFFFFF" d="M76 6 L22 71 L58 71 L46 122 L106 53 L69 53 Z"/>'
    ),
    # Horizontal barbell with double weight plates per side and end caps (Strength)
    "stat_str": (
        '<g fill="#FFFFFF">'
        '<rect x="8" y="57" width="112" height="14" rx="4"/>'
        '<rect x="16" y="34" width="14" height="60" rx="4"/>'
        '<rect x="35" y="22" width="15" height="84" rx="4"/>'
        '<rect x="78" y="22" width="15" height="84" rx="4"/>'
        '<rect x="98" y="34" width="14" height="60" rx="4"/>'
        "</g>"
    ),
    # Solid lightbulb dome with flat screw-base ribs (Intellect)
    "stat_int": (
        '<g fill="#FFFFFF">'
        '<path d="M64 10 '
        "C44 10 29 25 29 45 "
        "C29 59 37 68 43 77 "
        "C46 82 47 86 47 91 "
        "L81 91 "
        "C81 86 82 82 85 77 "
        "C91 68 99 59 99 45 "
        'C99 25 84 10 64 10 Z"/>'
        '<rect x="47" y="98" width="34" height="8" rx="4"/>'
        '<rect x="53" y="111" width="22" height="8" rx="4"/>'
        "</g>"
    ),
    # Dynamic paw print: big main pad + 4 toe beans tilted slightly clockwise, optically centered (Agility)
    "stat_agi": (
        '<g fill="#FFFFFF" transform="translate(-4.5 2.5) rotate(22 64 64)">'
        '<path d="M64 56 '
        "C48 56 32 72 31 87 "
        "C30 100 41 106 51 102 "
        "C57 100 61 98 64 98 "
        "C67 98 71 100 77 102 "
        "C87 106 98 100 97 87 "
        'C96 72 80 56 64 56 Z"/>'
        '<ellipse cx="26" cy="56" rx="10.5" ry="15" transform="rotate(-26 26 56)"/>'
        '<ellipse cx="49" cy="34" rx="11" ry="16" transform="rotate(-10 49 34)"/>'
        '<ellipse cx="79" cy="34" rx="11" ry="16" transform="rotate(10 79 34)"/>'
        '<ellipse cx="102" cy="56" rx="10.5" ry="15" transform="rotate(26 102 56)"/>'
        "</g>"
    ),
    # Rotated 45-degree diamond outline + centered thick plus (Stamina)
    "stat_sta": (
        '<polygon points="64,13 115,64 64,115 13,64" fill="none" stroke="#FFFFFF" '
        'stroke-width="11" stroke-linejoin="miter"/>'
        '<g fill="#FFFFFF">'
        '<rect x="43" y="59" width="42" height="10" rx="1.5"/>'
        '<rect x="59" y="43" width="10" height="42" rx="1.5"/>'
        "</g>"
    ),
    # Target crosshair: bold circular ring + 4 tapered reticle spikes + center dot (Critical Strike)
    "stat_crit": (
        '<circle cx="64" cy="64" r="33" fill="none" stroke="#FFFFFF" stroke-width="8.5"/>'
        '<g fill="#FFFFFF">'
        '<circle cx="64" cy="64" r="12.5"/>'
        '<path d="M64 4 L69.5 31 L64 44 L58.5 31 Z"/>'
        '<path d="M64 124 L69.5 97 L64 84 L58.5 97 Z"/>'
        '<path d="M4 64 L31 58.5 L44 64 L31 69.5 Z"/>'
        '<path d="M124 64 L97 58.5 L84 64 L97 69.5 Z"/>'
        "</g>"
    ),
    # 4-point luminous concave sparkle star + 2 crisp diagonal accent sparkles (Spirit)
    "stat_spi": (
        '<g fill="#FFFFFF">'
        '<path d="M64 10 Q74 54 112 64 Q74 74 64 118 Q54 74 16 64 Q54 54 64 10 Z"/>'
        '<path d="M99 15 Q101.5 26.5 111 29 Q101.5 31.5 99 43 Q96.5 31.5 87 29 Q96.5 26.5 99 15 Z"/>'
        '<path d="M31 87 Q33 97 41.5 99 Q33 101 31 111 Q29 101 20.5 99 Q29 97 31 87 Z"/>'
        "</g>"
    ),
}

EXPECTED_FILES: list[tuple[str, int, int]] = [
    (f"{name}.tga", ICON_SIZE, ICON_SIZE) for name in ARMORY_SVGS
] + [
    ("slot_border.tga", SLOT_BORDER_SIZE, SLOT_BORDER_SIZE),
    ("enchant_socket.tga", ENCHANT_SOCKET_SIZE, ENCHANT_SOCKET_SIZE),
]


# ---------------------------------------------------------------------------
# TGA Writers, Generators & Verifier (13 Armory monochrome icons)
# ---------------------------------------------------------------------------
def write_tga_white_alpha(path: Path, width: int, height: int, top_down_alphas: list[int]) -> None:
    """Write uncompressed 32-bit BGRA TGA (type=2, bpp=32, desc=0x08 bottom-left)."""
    if len(top_down_alphas) != width * height:
        raise ValueError(f"Pixel count mismatch for {path.name}: {len(top_down_alphas)} != {width * height}")
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x08)
    buf = bytearray(width * height * 4)
    for y_tga in range(height):
        # descriptor=0x08 stores bottom-most row first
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


def render_slot_border_alphas() -> list[int]:
    """64x64 pure white crisp 3px outer square border (alpha=255 on outer 3px, 0 inside)."""
    size = SLOT_BORDER_SIZE
    b = SLOT_BORDER_PX
    alphas = [0] * (size * size)
    for y in range(size):
        row_off = y * size
        edge_y = y < b or y >= size - b
        for x in range(size):
            if edge_y or x < b or x >= size - b:
                alphas[row_off + x] = 255
    return alphas


def render_enchant_socket_alphas() -> list[int]:
    """64x64 crisp monochrome white thin circular ring (r=27, stroke=4.5, 16x16 supersampled).

    alpha=0 outside the ring and inside the circular cutout; alpha=255 along the
    ring core with smooth subpixel anti-aliased edges and exact 8-way symmetry.
    """
    size = ENCHANT_SOCKET_SIZE
    cx = cy = size / 2.0
    half_sw = ENCHANT_SOCKET_STROKE / 2.0
    r_in = ENCHANT_SOCKET_RADIUS - half_sw
    r_out = ENCHANT_SOCKET_RADIUS + half_sw
    r_in_sq = r_in * r_in
    r_out_sq = r_out * r_out
    sub = 16
    inv_sub = 1.0 / sub
    inv_samples = 1.0 / (sub * sub)
    sub_offsets = [(i + 0.5) * inv_sub for i in range(sub)]

    alphas = [0] * (size * size)
    for y in range(size):
        row_off = y * size
        dy_c = y + 0.5 - cy
        for x in range(size):
            dx_c = x + 0.5 - cx
            dist_c = math.hypot(dx_c, dy_c)
            if dist_c <= r_in - 1.0 or dist_c >= r_out + 1.0:
                continue
            if r_in + 1.0 <= dist_c <= r_out - 1.0:
                alphas[row_off + x] = 255
                continue
            hits = 0
            for oy in sub_offsets:
                sy = y + oy - cy
                sy2 = sy * sy
                for ox in sub_offsets:
                    sx = x + ox - cx
                    d2 = sx * sx + sy2
                    if r_in_sq <= d2 <= r_out_sq:
                        hits += 1
            if hits:
                alphas[row_off + x] = round(hits * inv_samples * 255.0)
    return alphas


def build_rasterizer_html() -> str:
    payload = json.dumps(ARMORY_SVGS)
    size = ICON_SIZE
    return f"""<!DOCTYPE html>
<html>
<head><meta charset="utf-8" /></head>
<body>
<script>
const ICONS = {payload};
const SIZE = {size};
async function run() {{
  const results = {{}};
  const canvas = document.createElement('canvas');
  canvas.width = SIZE;
  canvas.height = SIZE;
  const ctx = canvas.getContext('2d', {{ willReadFrequently: true }});

  for (const [name, body] of Object.entries(ICONS)) {{
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${{SIZE}} ${{SIZE}}" width="${{SIZE}}" height="${{SIZE}}">${{body}}</svg>`;
    const url = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
    const img = new Image();
    img.src = url;
    await img.decode();
    ctx.clearRect(0, 0, SIZE, SIZE);
    ctx.drawImage(img, 0, 0, SIZE, SIZE);
    const data = ctx.getImageData(0, 0, SIZE, SIZE).data;
    const alpha = new Uint8Array(SIZE * SIZE);
    for (let i = 0; i < SIZE * SIZE; i++) {{
      alpha[i] = data[i * 4 + 3];
    }}
    let bin = '';
    for (let i = 0; i < alpha.length; i++) {{
      bin += String.fromCharCode(alpha[i]);
    }}
    results[name] = btoa(bin);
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


def rasterize_svgs_via_chrome() -> dict[str, list[int]]:
    if CHROME_EXE is None or not CHROME_EXE.exists():
        raise FileNotFoundError("Chrome executable not found (pass --chrome-exe or set CHROME_BIN)")

    html_content = build_rasterizer_html()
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

    with tempfile.TemporaryDirectory(prefix="mm_armory_chrome_") as tmp_profile:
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

    expected_bytes = ICON_SIZE * ICON_SIZE
    out: dict[str, list[int]] = {}
    for name in ARMORY_SVGS:
        if name not in captured:
            raise KeyError(f"Missing Armory icon output from Chrome: {name}")
        raw_bytes = base64.b64decode(captured[name])
        if len(raw_bytes) != expected_bytes:
            raise ValueError(f"Unexpected icon byte length for {name}: {len(raw_bytes)} != {expected_bytes}")
        out[name] = list(raw_bytes)
    return out


def _render_fallback_frame() -> list[int]:
    """Pure-Python supersampled fallback for stat_frame when Chrome is unavailable."""
    size = ICON_SIZE
    cx = cy = size / 2.0
    r = 57.0
    s = 53.0
    half_sw = 2.3
    alphas = [0] * (size * size)
    for y in range(size):
        for x in range(size):
            px = x + 0.5 - cx
            py = y + 0.5 - cy
            d_circ = abs(math.hypot(px, py) - r)
            in_circle = math.hypot(px, py) < r
            d_sq = abs(max(abs(px), abs(py)) - s)
            d = d_circ if in_circle else min(d_circ, d_sq)
            cov = max(0.0, min(1.0, (half_sw + 0.6 - d) / 1.2))
            alphas[y * size + x] = round(cov * 255.0)
    return alphas


def rasterize_svgs_fallback() -> dict[str, list[int]]:
    """Pure-Python fallback rasterizer if headless Chrome is unavailable."""
    out: dict[str, list[int]] = {"stat_frame": _render_fallback_frame()}
    size = ICON_SIZE
    cx = cy = size / 2.0
    for name in ARMORY_SVGS:
        if name in out:
            continue
        alphas = [0] * (size * size)
        for y in range(size):
            for x in range(size):
                dist = math.hypot(x + 0.5 - cx, y + 0.5 - cy)
                cov = max(0.0, min(1.0, (38.0 - dist) / 1.2))
                alphas[y * size + x] = round(cov * 255.0)
        out[name] = alphas
    return out


def verify_tga_file(path: Path, expected_w: int, expected_h: int) -> tuple[int, int, int, int]:
    """Verify TGA 2.0 header, footer, dimensions, RGB=255 invariant, and non-empty alpha."""
    if not path.is_file():
        raise FileNotFoundError(f"Missing Armory asset: {path}")
    data = path.read_bytes()
    if len(data) < 44:
        raise ValueError(f"{path.name}: file too short ({len(data)} bytes)")
    id_len, cmap_type, img_type, _, _, _, _, _, w, h, bpp, desc = struct.unpack("<BBBHHBHHHHBB", data[:18])
    if id_len != 0 or cmap_type != 0 or img_type != 2 or bpp != 32 or desc != 0x08:
        raise ValueError(
            f"{path.name}: bad TGA header (type={img_type}, bpp={bpp}, desc=0x{desc:02x})"
        )
    if (w, h) != (expected_w, expected_h):
        raise ValueError(f"{path.name}: dimensions {w}x{h} != expected {expected_w}x{expected_h}")
    expected_len = 18 + w * h * 4 + 26
    if len(data) != expected_len:
        raise ValueError(f"{path.name}: size {len(data)} != expected {expected_len}")
    if data[-26:] != TGA_FOOTER:
        raise ValueError(f"{path.name}: missing TGA 2.0 footer")

    px = data[18 : 18 + w * h * 4]
    max_alpha = 0
    nonzero = 0
    for i in range(w * h):
        off = i * 4
        b, g, r, a = px[off], px[off + 1], px[off + 2], px[off + 3]
        if (b, g, r) != (255, 255, 255):
            raise ValueError(f"{path.name}: non-white RGB ({r},{g},{b}) at pixel {i}")
        if a > 0:
            nonzero += 1
            if a > max_alpha:
                max_alpha = a
    if max_alpha == 0:
        raise ValueError(f"{path.name}: completely empty alpha channel")

    # Verify slot_border exact 3px border & transparent interior invariant
    if path.name == "slot_border.tga":
        for y_tga in range(h):
            y_src = h - 1 - y_tga
            edge_y = y_src < SLOT_BORDER_PX or y_src >= h - SLOT_BORDER_PX
            row_off = y_tga * w * 4
            for x in range(w):
                a = px[row_off + x * 4 + 3]
                expected_a = 255 if (edge_y or x < SLOT_BORDER_PX or x >= w - SLOT_BORDER_PX) else 0
                if a != expected_a:
                    raise ValueError(
                        f"{path.name}: border pixel mismatch at ({x},{y_src}): alpha={a} != {expected_a}"
                    )

    # Verify enchant_socket circular ring invariants (transparent outer/inner, solid ring, 4-way symmetry)
    if path.name == "enchant_socket.tga":
        def alpha_at(x: int, y_src: int) -> int:
            y_tga = h - 1 - y_src
            return px[(y_tga * w + x) * 4 + 3]

        cx = w / 2.0
        cy = h / 2.0
        for y_src in range(h):
            for x in range(w):
                a = alpha_at(x, y_src)
                if x == 0 or x == w - 1 or y_src == 0 or y_src == h - 1:
                    if a != 0:
                        raise ValueError(f"{path.name}: non-zero outer edge pixel at ({x},{y_src}): alpha={a}")
                d = math.hypot(x + 0.5 - cx, y_src + 0.5 - cy)
                if d <= 20.0 and a != 0:
                    raise ValueError(f"{path.name}: non-zero inner cutout pixel at ({x},{y_src}): alpha={a}")
                if a != alpha_at(w - 1 - x, y_src) or a != alpha_at(x, h - 1 - y_src):
                    raise ValueError(f"{path.name}: symmetry mismatch at ({x},{y_src})")

        for sx, sy in ((32, 5), (32, 58), (5, 32), (58, 32)):
            if alpha_at(sx, sy) != 255:
                raise ValueError(
                    f"{path.name}: cardinal ring pixel ({sx},{sy}) alpha={alpha_at(sx, sy)} != 255"
                )

    return w, h, max_alpha, len(data)


# ---------------------------------------------------------------------------
# Native WoW BLP2 Reader & Verifier (pure Python stdlib, zero PIL/numpy req)
# ---------------------------------------------------------------------------
def expected_blp2_mip_specs(width: int, height: int, opaque: bool) -> list[tuple[int, int, int]]:
    """Return expected [(mip_w, mip_h, byte_len), ...] down to 1x1."""
    bpb = 8 if opaque else 16
    specs: list[tuple[int, int, int]] = []
    mw, mh = width, height
    while True:
        blocks = max(1, (mw + 3) // 4) * max(1, (mh + 3) // 4)
        specs.append((mw, mh, blocks * bpb))
        if mw == 1 and mh == 1:
            break
        mw = max(1, mw // 2)
        mh = max(1, mh // 2)
    return specs


def _decode_dxt_mip0_pure(data: bytes, mip0_off: int, width: int, height: int, is_dxt5: bool) -> bytearray:
    """Pure-Python BC1 (DXT1 opaque) or BC3 (DXT5 RGBA) mip-0 decoder -> top-down RGBA."""
    raw = bytearray(width * height * 4)
    bw = max(1, (width + 3) // 4)
    bh = max(1, (height + 3) // 4)
    pos = mip0_off
    unpack_c = struct.Struct("<HHI").unpack_from

    for by in range(bh):
        y0 = by * 4
        for bx in range(bw):
            if is_dxt5:
                a0 = data[pos]
                a1 = data[pos + 1]
                abits = int.from_bytes(data[pos + 2 : pos + 8], "little")
                if a0 > a1:
                    apal = (
                        a0, a1,
                        (6 * a0 + 1 * a1) // 7, (5 * a0 + 2 * a1) // 7,
                        (4 * a0 + 3 * a1) // 7, (3 * a0 + 4 * a1) // 7,
                        (2 * a0 + 5 * a1) // 7, (1 * a0 + 6 * a1) // 7,
                    )
                else:
                    apal = (
                        a0, a1,
                        (4 * a0 + 1 * a1) // 5, (3 * a0 + 2 * a1) // 5,
                        (2 * a0 + 3 * a1) // 5, (1 * a0 + 4 * a1) // 5,
                        0, 255,
                    )
                pos += 8
            c0, c1, cbits = unpack_c(data, pos)
            pos += 8
            r0 = ((c0 >> 11) & 31) * 255 // 31
            g0 = ((c0 >> 5) & 63) * 255 // 63
            b0 = (c0 & 31) * 255 // 31
            r1 = ((c1 >> 11) & 31) * 255 // 31
            g1 = ((c1 >> 5) & 63) * 255 // 63
            b1 = (c1 & 31) * 255 // 31
            if c0 > c1 or is_dxt5:
                cpal = (
                    (r0, g0, b0),
                    (r1, g1, b1),
                    ((2 * r0 + r1) // 3, (2 * g0 + g1) // 3, (2 * b0 + b1) // 3),
                    ((r0 + 2 * r1) // 3, (g0 + 2 * g1) // 3, (b0 + 2 * b1) // 3),
                )
            else:
                cpal = (
                    (r0, g0, b0),
                    (r1, g1, b1),
                    ((r0 + r1) // 2, (g0 + g1) // 2, (b0 + b1) // 2),
                    (0, 0, 0),
                )
            x0 = bx * 4
            for py in range(4):
                yy = y0 + py
                if yy >= height:
                    continue
                row_base = (yy * width + x0) * 4
                pi_row = py * 4
                for px_i in range(4):
                    if x0 + px_i >= width:
                        continue
                    pi = pi_row + px_i
                    r, g, b = cpal[(cbits >> (2 * pi)) & 3]
                    a = apal[(abits >> (3 * pi)) & 7] if is_dxt5 else 255
                    o = row_base + px_i * 4
                    raw[o] = r
                    raw[o + 1] = g
                    raw[o + 2] = b
                    raw[o + 3] = a
    return raw


def read_blp2(path: Path) -> tuple[int, int, dict[str, int], bytearray]:
    """Validate BLP2 header + full mipmap chain and decode mip 0 into top-down RGBA."""
    if not path.is_file():
        raise FileNotFoundError(f"Missing BLP2 asset: {path}")
    data = path.read_bytes()
    if len(data) < BLP2_DATA_OFFSET or data[:4] != BLP2_MAGIC:
        raise ValueError(f"{path.name}: bad BLP2 magic or short file ({len(data)} bytes)")
    btype, enc, adepth, aenc, has_mips, w, h = struct.unpack_from("<IBBBBII", data, 4)
    offsets = struct.unpack_from("<16I", data, 20)
    lengths = struct.unpack_from("<16I", data, 84)
    if btype != 1 or enc != 2 or has_mips != 1:
        raise ValueError(
            f"{path.name}: bad BLP2 header (type={btype}, enc={enc}, adepth={adepth}, aenc={aenc}, mips={has_mips})"
        )
    if (adepth, aenc) not in ((0, 0), (8, 7)):
        raise ValueError(f"{path.name}: unsupported BLP2 alpha mode (adepth={adepth}, aenc={aenc})")
    if w < 1 or h < 1 or (w & (w - 1)) or (h & (h - 1)) or w > 1024 or h > 1024:
        raise ValueError(f"{path.name}: {w}x{h} is not power-of-2 <= 1024")

    is_dxt5 = aenc == 7
    expected_mips = expected_blp2_mip_specs(w, h, opaque=(not is_dxt5))
    mip_count = sum(1 for ln in lengths if ln > 0)
    if mip_count != len(expected_mips):
        raise ValueError(f"{path.name}: mip count {mip_count} != expected {len(expected_mips)}")

    running_off = BLP2_DATA_OFFSET
    for i, (mw, mh, exp_len) in enumerate(expected_mips):
        if offsets[i] != running_off or lengths[i] != exp_len:
            raise ValueError(
                f"{path.name}: mip {i} ({mw}x{mh}) off/len ({offsets[i]},{lengths[i]}) "
                f"!= expected ({running_off},{exp_len})"
            )
        running_off += exp_len
    for i in range(len(expected_mips), 16):
        if offsets[i] != 0 or lengths[i] != 0:
            raise ValueError(f"{path.name}: stray mip entry at slot {i}: ({offsets[i]},{lengths[i]})")
    if len(data) != running_off:
        raise ValueError(f"{path.name}: size {len(data)} != expected {running_off}")

    rgba = _decode_dxt_mip0_pure(data, offsets[0], w, h, is_dxt5=is_dxt5)
    meta = {
        "type": btype,
        "encoding": enc,
        "alpha_depth": adepth,
        "alpha_encoding": aenc,
        "has_mips": has_mips,
        "mip_count": mip_count,
        "bytes": len(data),
        "opaque": 0 if is_dxt5 else 1,
    }
    return w, h, meta, rgba


def _box_lum_stats(rgba: bytearray, w: int, x0: int, y0: int, x1: int, y1: int) -> tuple[float, float]:
    """Return (mean_wcag_lum, max_wcag_lum) over [x0, x1) x [y0, y1)."""
    lut = _SRGB_TO_LIN_LUT
    total = 0.0
    peak = 0.0
    count = (x1 - x0) * (y1 - y0)
    for y in range(y0, y1):
        row = y * w * 4
        for x in range(x0, x1):
            o = row + x * 4
            lum = 0.2126 * lut[rgba[o]] + 0.7152 * lut[rgba[o + 1]] + 0.0722 * lut[rgba[o + 2]]
            total += lum
            if lum > peak:
                peak = lum
    return (total / count if count else 0.0), peak


def _box_alpha_minmax(rgba: bytearray, w: int, x0: int, y0: int, x1: int, y1: int) -> tuple[int, int]:
    """Return (min_alpha, max_alpha) over [x0, x1) x [y0, y1)."""
    amin = 255
    amax = 0
    for y in range(y0, y1):
        row = y * w * 4
        for x in range(x0, x1):
            a = rgba[row + x * 4 + 3]
            if a < amin:
                amin = a
            if a > amax:
                amax = a
    return amin, amax


def verify_blp2_file(path: Path, expected_w: int, expected_h: int, expected_opaque: bool) -> dict[str, Any]:
    """Verify BLP2 header, full mipmap chain, format, luminance wells, alpha cutouts, and symmetry."""
    w, h, meta, rgba = read_blp2(path)
    if (w, h) != (expected_w, expected_h):
        raise ValueError(f"{path.name}: dimensions {w}x{h} != expected {expected_w}x{expected_h}")
    if bool(meta["opaque"]) != expected_opaque:
        want = "DXT1 opaque" if expected_opaque else "DXT5 RGBA"
        got = "DXT1 opaque" if meta["opaque"] else "DXT5 RGBA"
        raise ValueError(f"{path.name}: format {got} != expected {want}")

    notes: list[str] = []
    if path.name == "wardrobe_bg.blp":
        min_a, _ = _box_alpha_minmax(rgba, w, 0, 0, w, h)
        if min_a != 255:
            raise ValueError(f"{path.name}: expected opaque DXT1 alpha=255, got min_alpha={min_a}")
        hdr_mean, hdr_max = _box_lum_stats(rgba, w, 20, 4, 492, 100)
        mir_mean, mir_max = _box_lum_stats(rgba, w, 140, 165, 372, 595)
        st_mean, st_max = _box_lum_stats(rgba, w, 24, 635, 488, 965)
        if hdr_max > BG_WELL_VERIFY_MAX_LUM:
            raise ValueError(f"{path.name}: header well max_lum={hdr_max * 100:.2f}% > 9.0%")
        if mir_max > BG_WELL_VERIFY_MAX_LUM:
            raise ValueError(f"{path.name}: mirror well max_lum={mir_max * 100:.2f}% > 9.0%")
        if st_max > BG_WELL_VERIFY_MAX_LUM:
            raise ValueError(f"{path.name}: stats well max_lum={st_max * 100:.2f}% > 9.0%")

        # Interior L/R symmetry check across x=28..484 (excluding intentional crimson/emerald outer curtains)
        sym_sum = 0
        sym_n = 0
        for y in range(0, h, 4):
            row = y * w * 4
            for x in range(28, 256, 2):
                o1 = row + x * 4
                o2 = row + (w - 1 - x) * 4
                sym_sum += abs(rgba[o1] - rgba[o2]) + abs(rgba[o1 + 1] - rgba[o2 + 1]) + abs(rgba[o1 + 2] - rgba[o2 + 2])
                sym_n += 3
        sym_mae = sym_sum / float(sym_n) if sym_n else 0.0
        if sym_mae > 4.5:
            raise ValueError(f"{path.name}: interior L/R symmetry MAE={sym_mae:.2f}/255 > 4.5")
        notes.append(
            f"mirror_lum={mir_mean * 100:.2f}%/{mir_max * 100:.2f}% "
            f"stats_lum={st_mean * 100:.2f}%/{st_max * 100:.2f}% sym_mae={sym_mae:.2f}"
        )

    elif path.name == "wardrobe_frame.blp":
        _, full_max_a = _box_alpha_minmax(rgba, w, 0, 0, w, h)
        if full_max_a < 250:
            raise ValueError(f"{path.name}: frame rim not opaque (max_alpha={full_max_a})")
        _, hdr_a = _box_alpha_minmax(rgba, w, 20, 14, 492, 103)
        _, body_a = _box_alpha_minmax(rgba, w, 14, 104, 498, 990)
        _, pill_a = _box_alpha_minmax(rgba, w, 28, 996, 484, 1011)
        _, cornice_a = _box_alpha_minmax(rgba, w, 156, 12, 356, 103)
        if hdr_a != 0 or body_a != 0 or pill_a != 0 or cornice_a != 0:
            raise ValueError(
                f"{path.name}: non-zero interior alpha (hdr={hdr_a}, body={body_a}, pill={pill_a}, cornice={cornice_a})"
            )
        zero_px = sum(1 for i in range(3, len(rgba), 4) if rgba[i] == 0)
        pct_clear = 100.0 * zero_px / float(w * h)
        if pct_clear < 80.0:
            raise ValueError(f"{path.name}: interior transparent fraction {pct_clear:.1f}% < 80%")
        notes.append(f"clear={pct_clear:.1f}% interior_max_a=0")

    elif path.name == "wardrobe_slot.blp":
        c_min_a, _ = _box_alpha_minmax(rgba, w, 16, 16, 48, 48)
        if c_min_a < 250:
            raise ValueError(f"{path.name}: slot center not opaque (min_alpha={c_min_a})")
        corners = [
            rgba[(0 * w + 0) * 4 + 3],
            rgba[(0 * w + (w - 1)) * 4 + 3],
            rgba[((h - 1) * w + 0) * 4 + 3],
            rgba[((h - 1) * w + (w - 1)) * 4 + 3],
        ]
        if any(a != 0 for a in corners):
            raise ValueError(f"{path.name}: outer chamfer corners not transparent ({corners})")
        well_mean, well_max = _box_lum_stats(rgba, w, 10, 10, 54, 54)
        if well_max > SLOT_WELL_VERIFY_MAX_LUM:
            raise ValueError(f"{path.name}: inner well max_lum={well_max * 100:.2f}% > 12.0%")
        notes.append(f"well_lum={well_mean * 100:.2f}%/{well_max * 100:.2f}% corners_a=0")

    elif path.name == "wardrobe_divider.blp":
        c_min_a, _ = _box_alpha_minmax(rgba, w, 244, 8, 268, 24)
        if c_min_a < 245:
            raise ValueError(f"{path.name}: center keyhole plate not opaque (min_alpha={c_min_a})")
        _, top_a = _box_alpha_minmax(rgba, w, 0, 0, w, 1)
        _, bot_a = _box_alpha_minmax(rgba, w, 0, h - 1, w, h)
        if top_a != 0 or bot_a != 0:
            raise ValueError(f"{path.name}: top/bottom outer edge rows not transparent (top={top_a}, bot={bot_a})")
        notes.append(f"keyhole_min_a={c_min_a} edge_a=0")

    return {
        "width": w,
        "height": h,
        "bytes": meta["bytes"],
        "format": "DXT1" if expected_opaque else "DXT5",
        "mip_count": meta["mip_count"],
        "notes": "; ".join(notes),
    }


# ---------------------------------------------------------------------------
# BLP2 Encoder, Anti-Halo Cleanup & Painterly Synthesis (lazy numpy + Pillow)
# ---------------------------------------------------------------------------
def _import_imaging() -> tuple[Any, Any]:
    try:
        import numpy as np
        from PIL import Image
    except ImportError as exc:
        raise RuntimeError(
            "Building BLP2 textures requires Pillow and numpy "
            "(run with a Python environment that has PIL + numpy, or pass --verify / --tga-only)."
        ) from exc
    return np, Image


def _to_pil(arr: Any) -> Any:
    np, Image = _import_imaging()
    return Image.fromarray(np.clip(np.rint(arr * 255.0), 0, 255).astype(np.uint8), "RGBA")


def _resize_rgba_premul(arr: Any, w: int, h: int) -> Any:
    """Alpha-correct premultiplied Lanczos resize (zero dark/white fringe ringing)."""
    np, Image = _import_imaging()
    resample = getattr(Image, "Resampling", Image).LANCZOS
    im = _to_pil(arr).convert("RGBa").resize((w, h), resample).convert("RGBA")
    return np.asarray(im, dtype=np.float32) / 255.0


def bleed_rgb(arr: Any, iters: int = 12, fill_rgb: tuple[float, float, float] = (0.14, 0.09, 0.06)) -> Any:
    """Spread RGB of visible pixels into transparent pixels (anti-halo for DXT5 & WoW bilinear)."""
    np, _ = _import_imaging()
    out = arr.astype(np.float32, copy=True)
    valid = out[..., 3] > 0.015
    if bool(valid.all()) or not bool(valid.any()):
        return out
    rgb = np.where(valid[..., None], out[..., :3], 0.0)
    for _ in range(iters):
        p_rgb = np.pad(rgb, ((1, 1), (1, 1), (0, 0)), mode="edge")
        p_val = np.pad(valid, ((1, 1), (1, 1)), mode="edge").astype(np.float32)
        acc = np.zeros_like(rgb)
        cnt = np.zeros(valid.shape, dtype=np.float32)
        for dy in (-1, 0, 1):
            y0, y1 = 1 + dy, 1 + dy + rgb.shape[0]
            for dx in (-1, 0, 1):
                if dy == 0 and dx == 0:
                    continue
                x0, x1 = 1 + dx, 1 + dx + rgb.shape[1]
                w_n = p_val[y0:y1, x0:x1]
                acc += p_rgb[y0:y1, x0:x1] * w_n[..., None]
                cnt += w_n
        fill = (~valid) & (cnt > 0.0)
        if not bool(fill.any()):
            break
        rgb = np.where(fill[..., None], acc / np.maximum(cnt[..., None], 1.0), rgb)
        valid = valid | fill
    if not bool(valid.all()):
        fallback = np.array(fill_rgb, dtype=np.float32)[None, None, :]
        rgb = np.where(valid[..., None], rgb, fallback)
    out[..., :3] = np.clip(rgb, 0.0, 1.0)
    return out


def _srgb_to_linear(rgb: Any) -> Any:
    np, _ = _import_imaging()
    return np.where(rgb <= 0.03928, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)


def _linear_to_srgb(lin: Any) -> Any:
    np, _ = _import_imaging()
    lin_c = np.clip(lin, 0.0, 1.0)
    return np.where(lin_c <= 0.0031308, lin_c * 12.92, 1.055 * (lin_c ** (1.0 / 2.4)) - 0.055)


def _clamp_box_wcag_lum(
    arr: Any,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    max_lum: float,
    feather: int = 6,
) -> Any:
    """Hue-preserving WCAG relative luminance clamp inside [x0, x1) x [y0, y1) with smooth edge feather."""
    np, _ = _import_imaging()
    out = arr.copy()
    h, w = out.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = np.minimum(xx - float(x0), float(x1 - 1) - xx)
    dy = np.minimum(yy - float(y0), float(y1 - 1) - yy)
    f = float(max(1, feather))
    mask = np.clip(np.minimum(dx, dy) / f + 1.0, 0.0, 1.0)
    lin = _srgb_to_linear(out[..., :3])
    lum = 0.2126 * lin[..., 0] + 0.7152 * lin[..., 1] + 0.0722 * lin[..., 2]
    over_mask = (lum > max_lum) & (mask > 0.0)
    if not bool(over_mask.any()):
        return out
    target_scale = np.where(lum > max_lum, max_lum / np.maximum(lum, 1e-6), 1.0)
    eff_scale = 1.0 - mask * (1.0 - target_scale)
    out[..., :3] = np.clip(_linear_to_srgb(lin * eff_scale[..., None]), 0.0, 1.0)
    return out


def _rgb888_to_565(rgb: Any) -> Any:
    np, _ = _import_imaging()
    r = (rgb[..., 0].astype(np.uint16) * 31 + 127) // 255
    g = (rgb[..., 1].astype(np.uint16) * 63 + 127) // 255
    b = (rgb[..., 2].astype(np.uint16) * 31 + 127) // 255
    return (r << 11) | (g << 5) | b


def _rgb565_to_888(c565: Any) -> Any:
    np, _ = _import_imaging()
    r = np.floor(((c565 >> 11) & 31).astype(np.float32) * 255.0 / 31.0 + 0.5)
    g = np.floor(((c565 >> 5) & 63).astype(np.float32) * 255.0 / 63.0 + 0.5)
    b = np.floor((c565 & 31).astype(np.float32) * 255.0 / 31.0 + 0.5)
    return np.stack([r, g, b], axis=-1)


def _encode_dxt_blocks(rgba: Any, with_alpha: bool) -> bytes:
    """Vectorized BC1 (DXT1 opaque, 8B/block) or BC3 (DXT5 RGBA, 16B/block) encoder."""
    np, _ = _import_imaging()
    h, w, _ = rgba.shape
    ph = max(4, ((h + 3) // 4) * 4)
    pw = max(4, ((w + 3) // 4) * 4)
    if ph != h or pw != w:
        rgba = np.pad(rgba, ((0, ph - h), (0, pw - w), (0, 0)), mode="edge")
    bh, bw = ph // 4, pw // 4
    blocks = rgba.reshape(bh, 4, bw, 4, 4).transpose(0, 2, 1, 3, 4).reshape(-1, 16, 4)
    n_blk = blocks.shape[0]

    rgb = blocks[..., :3].astype(np.float32)
    if with_alpha:
        vis = blocks[..., 3] > 0
        any_vis = vis.any(axis=1)
        rgb_for_min = np.where(vis[..., None], rgb, 255.0)
        rgb_for_max = np.where(vis[..., None], rgb, 0.0)
        cmin = np.where(any_vis[:, None], rgb_for_min.min(axis=1), rgb.min(axis=1))
        cmax = np.where(any_vis[:, None], rgb_for_max.max(axis=1), rgb.max(axis=1))
    else:
        cmin = rgb.min(axis=1)
        cmax = rgb.max(axis=1)

    inset = (cmax - cmin) * (1.0 / 16.0)
    ep0 = np.clip(np.rint(cmax - inset), 0, 255).astype(np.uint8)
    ep1 = np.clip(np.rint(cmin + inset), 0, 255).astype(np.uint8)
    c0 = _rgb888_to_565(ep0)
    c1 = _rgb888_to_565(ep1)
    swap = c0 < c1
    c0, c1 = np.where(swap, c1, c0), np.where(swap, c0, c1)
    same = c0 == c1
    p0 = _rgb565_to_888(c0)
    p1 = _rgb565_to_888(c1)
    p2 = (2.0 * p0 + p1) / 3.0
    p3 = (p0 + 2.0 * p1) / 3.0
    pal = np.stack([p0, p1, p2, p3], axis=1)
    diff = rgb[:, :, None, :] - pal[:, None, :, :]
    idx = np.argmin((diff * diff).sum(axis=-1), axis=-1).astype(np.uint32)
    idx[same] = 0
    shifts = (np.arange(16, dtype=np.uint32) * 2)[None, :]
    bits = np.bitwise_or.reduce(idx << shifts, axis=1)

    rgb_out = np.empty((n_blk, 8), dtype=np.uint8)
    rgb_out[:, 0] = c0 & 0xFF
    rgb_out[:, 1] = (c0 >> 8) & 0xFF
    rgb_out[:, 2] = c1 & 0xFF
    rgb_out[:, 3] = (c1 >> 8) & 0xFF
    rgb_out[:, 4] = bits & 0xFF
    rgb_out[:, 5] = (bits >> 8) & 0xFF
    rgb_out[:, 6] = (bits >> 16) & 0xFF
    rgb_out[:, 7] = (bits >> 24) & 0xFF

    if not with_alpha:
        return rgb_out.tobytes()

    a = blocks[..., 3].astype(np.uint8)
    a0 = a.max(axis=1)
    a1 = a.min(axis=1)
    a_same = a0 == a1
    a0f = a0.astype(np.float32)
    a1f = a1.astype(np.float32)
    apal = np.stack(
        [
            a0f,
            a1f,
            (6.0 * a0f + 1.0 * a1f) / 7.0,
            (5.0 * a0f + 2.0 * a1f) / 7.0,
            (4.0 * a0f + 3.0 * a1f) / 7.0,
            (3.0 * a0f + 4.0 * a1f) / 7.0,
            (2.0 * a0f + 5.0 * a1f) / 7.0,
            (1.0 * a0f + 6.0 * a1f) / 7.0,
        ],
        axis=1,
    )
    aidx = np.argmin(np.abs(a[:, :, None].astype(np.float32) - apal[:, None, :]), axis=-1).astype(np.uint64)
    aidx[a_same] = 0
    ashifts = (np.arange(16, dtype=np.uint64) * 3)[None, :]
    abits = np.bitwise_or.reduce(aidx << ashifts, axis=1)

    out = np.empty((n_blk, 16), dtype=np.uint8)
    out[:, 0] = a0
    out[:, 1] = a1
    for b_i in range(6):
        out[:, 2 + b_i] = ((abits >> np.uint64(8 * b_i)) & np.uint64(0xFF)).astype(np.uint8)
    out[:, 8:] = rgb_out
    return out.tobytes()


def write_blp2(path: Path, arr: Any, opaque: bool = False) -> None:
    """Write WoW-native BLP2 (DXT1 opaque or DXT5 RGBA) with full mipmap chain down to 1x1."""
    np, Image = _import_imaging()
    resample = getattr(Image, "Resampling", Image).LANCZOS
    h, w = arr.shape[:2]
    if w < 1 or h < 1 or (w & (w - 1)) or (h & (h - 1)) or w > 1024 or h > 1024:
        raise ValueError(f"{path.name}: {w}x{h} is not power-of-2 <= 1024")

    work = arr.astype(np.float32, copy=True)
    if opaque:
        work[..., 3] = 1.0
    else:
        work = bleed_rgb(work, iters=12)

    px0 = np.clip(np.rint(work * 255.0), 0, 255).astype(np.uint8)
    im0 = Image.fromarray(px0, "RGBA")
    im0_pm = None if opaque else im0.convert("RGBa")

    mips: list[bytes] = []
    mw, mh = w, h
    while True:
        if mw == w and mh == h:
            cur = px0
        elif opaque:
            cur = np.asarray(im0.resize((mw, mh), resample), dtype=np.uint8)
        else:
            mip_rgba = np.asarray(im0_pm.resize((mw, mh), resample).convert("RGBA"), dtype=np.float32) / 255.0
            mip_rgba = bleed_rgb(mip_rgba, iters=6)
            cur = np.clip(np.rint(mip_rgba * 255.0), 0, 255).astype(np.uint8)
        mips.append(_encode_dxt_blocks(cur, with_alpha=(not opaque)))
        if mw == 1 and mh == 1:
            break
        mw = max(1, mw // 2)
        mh = max(1, mh // 2)

    offsets = [0] * 16
    lengths = [0] * 16
    cur_off = BLP2_DATA_OFFSET
    for i, mdata in enumerate(mips[:16]):
        offsets[i] = cur_off
        lengths[i] = len(mdata)
        cur_off += len(mdata)

    alpha_depth = 0 if opaque else 8
    alpha_enc = 0 if opaque else 7
    header = struct.pack(
        "<4sIBBBBII16I16I",
        BLP2_MAGIC,
        1,
        2,
        alpha_depth,
        alpha_enc,
        1,
        w,
        h,
        *offsets,
        *lengths,
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + (b"\x00" * BLP2_PALETTE_SIZE) + b"".join(mips[:16]))


# ---------------------------------------------------------------------------
# Deterministic Clean-Room Concept J Painterly Synthesis Fallback (Offline)
# ---------------------------------------------------------------------------
def _smoothstep_arr(e0: float, e1: float, x: Any) -> Any:
    np, _ = _import_imaging()
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _wood_grain_field(xx: Any, yy: Any, vertical: bool = True) -> Any:
    """Deterministic multi-octave carved walnut grain pattern in [-1, 1]."""
    np, _ = _import_imaging()
    u, v = (xx, yy) if vertical else (yy, xx)
    warp = 2.6 * np.sin(v * 0.022 + 0.5) + 1.4 * np.cos(v * 0.058 + u * 0.015)
    g1 = np.sin((u + warp) * 0.36)
    g2 = 0.55 * np.sin((u - 0.6 * warp) * 0.88 + 1.1)
    g3 = 0.30 * np.cos(u * 1.95 + v * 0.04)
    return (g1 + g2 + g3) / 1.85


def synthesize_wardrobe_bg() -> Any:
    """Clean-room deterministic painterly 512x1024 Concept J wardrobe background."""
    np, _ = _import_imaging()
    w, h = 512, 1024
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    grain_v = _wood_grain_field(xx, yy, vertical=True)
    grain_h = _wood_grain_field(xx, yy, vertical=False)

    # Base dark walnut cabinet paneling
    base_dark = np.array([31, 20, 14], dtype=np.float32) / 255.0
    base_mid = np.array([50, 32, 21], dtype=np.float32) / 255.0
    rgb = base_dark[None, None, :] + (base_mid - base_dark)[None, None, :] * (0.45 + 0.25 * grain_v)[..., None]

    # 1. Top header paneling (y 0..104): vertical planks + carved lintel rail
    hdr = yy < 104.0
    plank_seam = np.exp(-((np.mod(xx + 18.0, 58.0) - 29.0) ** 2) / 2.2)
    hdr_rgb = np.array([34, 22, 16], dtype=np.float32) / 255.0 + (
        np.array([18, 12, 8], dtype=np.float32) / 255.0
    ) * (0.45 + 0.30 * grain_v)[..., None]
    hdr_rgb *= (1.0 - 0.45 * plank_seam)[..., None]
    lintel = (yy >= 94.0) & (yy < 106.0)
    lintel_bevel = np.sin(np.clip((yy - 94.0) / 12.0, 0.0, 1.0) * math.pi)
    rgb = np.where(hdr[..., None], hdr_rgb, rgb)
    rgb = np.where(
        lintel[..., None],
        (np.array([36, 22, 14], dtype=np.float32) + np.array([34, 21, 12], dtype=np.float32) * lintel_bevel[..., None]) / 255.0,
        rgb,
    )

    # 2. Outer crimson (left x 0..22) and emerald-teal (right x 490..512) velvet drape folds
    stage_y = (yy >= 106.0) & (yy < 616.0)
    left_curt = stage_y & (xx < 22.0)
    right_curt = stage_y & (xx >= 490.0)
    fold_l = 0.55 + 0.45 * np.sin(xx * 0.62)
    fold_r = 0.55 + 0.45 * np.sin((w - 1.0 - xx) * 0.62)
    crim = (np.array([38, 10, 12], dtype=np.float32) + np.array([42, 12, 14], dtype=np.float32) * fold_l[..., None]) / 255.0
    emer = (np.array([10, 32, 28], dtype=np.float32) + np.array([14, 42, 36], dtype=np.float32) * fold_r[..., None]) / 255.0
    rgb = np.where(left_curt[..., None], crim, rgb)
    rgb = np.where(right_curt[..., None], emer, rgb)

    # 3. Carved walnut mirror pillars (x 88..120 and 392..424, y 106..610)
    pil_l = stage_y & (xx >= 88.0) & (xx <= 120.0)
    pil_r = stage_y & (xx >= 392.0) & (xx <= 424.0)
    pil = pil_l | pil_r
    pil_u = np.where(pil_l, (xx - 88.0) / 32.0, (424.0 - xx) / 32.0)
    pil_arch = np.sin(np.clip(pil_u, 0.0, 1.0) * math.pi)
    pil_rgb = (
        np.array([42, 25, 15], dtype=np.float32)
        + np.array([40, 25, 14], dtype=np.float32) * (0.55 * pil_arch + 0.25 * (0.5 + 0.5 * grain_v))[..., None]
    ) / 255.0
    rgb = np.where(pil[..., None], pil_rgb, rgb)

    # 4. Arched beveled obsidian dressing mirror (centered x=256, arch center y=296, rx=116, ry=134)
    cx = 256.0
    arch_cy = 296.0
    dx_m = (xx - cx) / 116.0
    dy_m = np.minimum(0.0, (yy - arch_cy) / 134.0)
    arch_r = np.sqrt(dx_m * dx_m + dy_m * dy_m)
    in_arch_box = (yy >= 134.0) & (yy <= 604.0) & (np.abs(xx - cx) <= 136.0)
    molding = in_arch_box & (arch_r >= 0.96) & (arch_r <= 1.16)
    mold_t = np.sin(np.clip((arch_r - 0.96) / 0.20, 0.0, 1.0) * math.pi)
    mold_rgb = (
        np.array([44, 26, 16], dtype=np.float32)
        + np.array([46, 29, 17], dtype=np.float32) * mold_t[..., None]
    ) / 255.0
    rgb = np.where(molding[..., None], mold_rgb, rgb)

    glass = (yy >= 158.0) & (yy <= 596.0) & (arch_r < 0.96)
    vign = np.clip(arch_r / 0.96, 0.0, 1.0)
    sheen = np.exp(-(((xx - 292.0) / 86.0) ** 2 + ((yy - 410.0) / 170.0) ** 2))
    glass_rgb = (
        np.array([15, 19, 24], dtype=np.float32)
        + np.array([14, 17, 21], dtype=np.float32) * (0.35 * sheen + 0.35 * (vign ** 2))[..., None]
    ) / 255.0
    rgb = np.where(glass[..., None], glass_rgb, rgb)

    # 5. Warm cream-gold teardrop candle sconces on upper wooden piers (x=103 & 409, y=223)
    # plus subtle warm amber bounce kissing the adjacent carved inner arch bevel (zero mirror glass spillover).
    for sx, bounce_x in ((103.0, 127.0), (409.0, 385.0)):
        dist_s = np.sqrt((xx - sx) ** 2 + (yy - 226.0) ** 2)
        dist_tip = np.sqrt(((xx - sx) / 3.2) ** 2 + ((yy - 223.0) / 4.8) ** 2)
        halo_outer = np.exp(-(dist_s ** 2) / (2.0 * 14.5 * 14.5)) * (1.0 - _smoothstep_arr(20.0, 32.0, dist_s))
        halo_inner = np.exp(-(dist_s ** 2) / (2.0 * 7.2 * 7.2))
        core = np.exp(-(dist_tip ** 2) / 1.4)
        amber_out = np.array([0.71, 0.35, 0.09], dtype=np.float32)[None, None, :]
        amber_in = np.array([0.96, 0.65, 0.22], dtype=np.float32)[None, None, :]
        flame = np.array([1.00, 0.96, 0.75], dtype=np.float32)[None, None, :]
        # Clamp strictly outside mirror glass
        halo_outer = np.where(glass, 0.0, halo_outer)
        halo_inner = np.where(glass, 0.0, halo_inner)
        core = np.where(glass, 0.0, core)
        rgb = np.clip(
            rgb + amber_out * (0.42 * halo_outer[..., None]) + amber_in * (0.48 * halo_inner[..., None]) + flame * (0.72 * core[..., None]),
            0.0,
            1.0,
        )
        # Warm bounce kissing adjacent inner arch molding without touching glass
        dist_b = np.sqrt(((xx - bounce_x) / 9.0) ** 2 + ((yy - 228.0) / 34.0) ** 2)
        bounce = np.exp(-(dist_b ** 2)) * molding.astype(np.float32)
        bounce_tint = np.array([18.0 / 255.0, 10.0 / 255.0, 2.0 / 255.0], dtype=np.float32)[None, None, :]
        rgb = np.clip(rgb + bounce_tint * bounce[..., None], 0.0, 1.0)

    # 6. Bottom tailor's drawer plinth (y 620..1024): two recessed matte espresso-walnut drawers
    # Mid-drawer split dead-centered at y=808..818 (crease at y=813); uniform espresso over y=930..970;
    # slim carved plinth lip at y=971..977 hugging combatStatsBtn.
    drawer = yy >= 620.0
    dr_rgb = (
        np.array([28, 19, 13], dtype=np.float32)
        + np.array([10, 7, 5], dtype=np.float32) * (0.45 + 0.22 * grain_h)[..., None]
    ) / 255.0
    split_d = np.exp(-((yy - 813.0) ** 2) / 4.2)
    plinth_lip = np.exp(-((yy - 974.0) ** 2) / 3.2)
    dr_rgb *= (1.0 - 0.52 * split_d)[..., None]
    dr_rgb = np.clip(dr_rgb + (np.array([12, 8, 5], dtype=np.float32)[None, None, :] / 255.0) * plinth_lip[..., None], 0.0, 1.0)
    # Subtle outer vertical drawer panel stiles (keep y=930..970 completely uniform behind CRITICAL STRIKE)
    bevel_x = np.minimum(np.abs(xx - 22.0), np.abs(xx - 490.0))
    in_dr_sides = (xx >= 20.0) & (xx <= 492.0) & (yy >= 638.0) & (yy <= 972.0) & (bevel_x < 2.0)
    dr_rgb = np.where(in_dr_sides[..., None], dr_rgb * 1.18, dr_rgb)
    rgb = np.where(drawer[..., None], dr_rgb, rgb)

    out = np.concatenate([np.clip(rgb, 0.0, 1.0), np.ones((h, w, 1), dtype=np.float32)], axis=-1)
    return out


def synthesize_wardrobe_frame() -> Any:
    """Clean-room deterministic painterly 512x1024 RGBA armoire border frame with alpha=0 cutout."""
    np, _ = _import_imaging()
    w, h = 512, 1024
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    grain_v = _wood_grain_field(xx, yy, vertical=True)
    grain_h = _wood_grain_field(xx, yy, vertical=False)

    dx = np.minimum(xx, float(w - 1) - xx)
    dy = np.minimum(yy, float(h - 1) - yy)
    # 10px L/R/B rails, 9.5px top rail
    in_lr = dx < 10.0
    in_top = yy < 9.5
    in_bot = yy >= float(h - 10)
    is_rail = in_lr | in_top | in_bot

    # Normalized rail profile 0 (outer) -> 1 (inner edge)
    horiz_dom = (dy / 9.5) < (dx / 10.0)
    u = np.where(horiz_dom, np.where(yy < h / 2.0, yy / 9.5, (h - 1.0 - yy) / 10.0), dx / 10.0)
    u = np.clip(u, 0.0, 1.0)
    bevel = np.sin(u * math.pi)
    grain = np.where(horiz_dom, grain_h, grain_v)

    walnut = (
        np.array([28, 17, 10], dtype=np.float32)
        + np.array([62, 41, 24], dtype=np.float32) * (0.65 * bevel + 0.18 * (0.5 + 0.5 * grain))[..., None]
    ) / 255.0
    # Deeper carved walnut molding groove + bolder antique-gold inner fillet bead
    groove = np.exp(-((u - 0.28) ** 2) / 0.008)
    walnut *= (1.0 - 0.42 * groove)[..., None]
    fillet = np.exp(-((u - 0.78) ** 2) / 0.009)
    gold = np.array([196, 160, 94], dtype=np.float32) / 255.0
    rgb = walnut * (1.0 - 0.72 * fillet[..., None]) + gold[None, None, :] * (0.72 * fillet[..., None])
    alpha = np.where(is_rail, 1.0, 0.0).astype(np.float32)

    # Chunkier ~40% bolder tarnished-gold corner brackets & baroque rosettes strictly in corners
    for cx, cy, sx_dir, sy_dir in (
        (8.0, 8.0, 1.0, 1.0),
        (w - 9.0, 8.0, -1.0, 1.0),
        (8.0, h - 9.0, 1.0, -1.0),
        (w - 9.0, h - 9.0, -1.0, -1.0),
    ):
        d_c = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
        rosette = np.clip((8.2 - d_c) / 1.4, 0.0, 1.0)
        arm_h = np.clip((3.8 - np.abs(yy - (cy - 2.0 * sy_dir))) / 1.2, 0.0, 1.0) * _smoothstep_arr(4.0, 12.0, (xx - cx) * sx_dir) * _smoothstep_arr(72.0, 52.0, (xx - cx) * sx_dir)
        arm_v = np.clip((3.8 - np.abs(xx - (cx - 2.0 * sx_dir))) / 1.2, 0.0, 1.0) * _smoothstep_arr(4.0, 12.0, (yy - cy) * sy_dir) * _smoothstep_arr(88.0, 62.0, (yy - cy) * sy_dir)
        orn = np.maximum(rosette, np.maximum(arm_h, arm_v))
        shine = np.clip(1.0 - np.minimum(d_c / 9.0, 0.85), 0.0, 1.0)
        orn_rgb = (
            np.array([124, 94, 50], dtype=np.float32)
            + np.array([86, 82, 60], dtype=np.float32) * shine[..., None]
        ) / 255.0
        rgb = rgb * (1.0 - orn[..., None]) + orn_rgb * orn[..., None]
        alpha = np.maximum(alpha, orn)

    # Widened 3-lobed sculptural top cornice finial (x=136..376, strictly y<=10) + bottom baroque clasp
    fin_d = np.sqrt(((xx - 256.0) / 92.0) ** 2 + ((yy - 4.8) / 4.8) ** 2)
    fin = np.clip((1.0 - fin_d) * 4.5, 0.0, 1.0) * (yy <= 10.0)
    fin_rgb = (
        np.array([138, 106, 58], dtype=np.float32)
        + np.array([72, 70, 52], dtype=np.float32) * np.clip(1.0 - fin_d, 0.0, 1.0)[..., None]
    ) / 255.0
    rgb = rgb * (1.0 - fin[..., None]) + fin_rgb * fin[..., None]
    alpha = np.maximum(alpha, fin)

    clasp_d = np.sqrt(((xx - 256.0) / 64.0) ** 2 + ((yy - (h - 5.2)) / 4.6) ** 2)
    clasp = np.clip((1.0 - clasp_d) * 4.5, 0.0, 1.0) * (yy >= h - 11.0)
    clasp_rgb = (
        np.array([134, 102, 54], dtype=np.float32)
        + np.array([70, 66, 48], dtype=np.float32) * np.clip(1.0 - clasp_d, 0.0, 1.0)[..., None]
    ) / 255.0
    rgb = rgb * (1.0 - clasp[..., None]) + clasp_rgb * clasp[..., None]
    alpha = np.maximum(alpha, clasp)

    # Guarantee razor-clean alpha=0 interior cutout
    alpha[14:103, 20:492] = 0.0
    alpha[104:990, 14:498] = 0.0
    alpha[996:1011, 28:484] = 0.0
    return np.concatenate([np.clip(rgb, 0.0, 1.0), np.clip(alpha, 0.0, 1.0)[..., None]], axis=-1)


def synthesize_wardrobe_slot() -> Any:
    """Clean-room deterministic painterly 64x64 RGBA jewel-box dark-walnut equipment socket."""
    np, _ = _import_imaging()
    s = 128  # 2x supersample then premultiplied-Lanczos downsample to 64x64
    yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
    dx = np.minimum(xx, float(s - 1) - xx)
    dy = np.minimum(yy, float(s - 1) - yy)
    edge = np.minimum(dx, dy)
    # Clean chamfered outer silhouette (zero corner alpha at 64x64)
    chamfer = dx + dy
    alpha = np.clip((chamfer - 3.6) / 1.4, 0.0, 1.0)

    # Round 2 outer bevel crest shifted into outermost 0..7px (0..3.5px at 64x64) with +18% specular lift
    # so equipped 32x32 quality borders leave carved walnut + 4 brass pinheads gleaming cleanly!
    grain = _wood_grain_field(xx, yy, vertical=True)
    tl_light = np.clip(1.0 - (xx + yy) / float(2 * s), 0.0, 1.0)
    outer_t = np.sin(np.clip(edge / 6.2, 0.0, 1.0) * math.pi)
    outer_spec = np.exp(-((edge - 2.4) ** 2) / 1.6)
    outer_rgb = (
        np.array([44, 28, 17], dtype=np.float32)
        + np.array([76, 51, 31], dtype=np.float32) * (0.62 * outer_t + 0.32 * outer_spec + 0.22 * tl_light + 0.10 * grain)[..., None]
    ) / 255.0
    groove_rgb = np.array([22, 14, 10], dtype=np.float32)[None, None, :] / 255.0
    inner_t = np.sin(np.clip((edge - 6.8) / 3.6, 0.0, 1.0) * math.pi)
    inner_rgb = (
        np.array([34, 22, 14], dtype=np.float32)
        + np.array([38, 25, 16], dtype=np.float32) * (0.70 * inner_t + 0.20 * tl_light)[..., None]
    ) / 255.0
    trench_rgb = np.array([9, 8, 9], dtype=np.float32)[None, None, :] / 255.0
    well_ao = _smoothstep_arr(14.0, 26.0, edge)
    well_rgb = (
        np.array([15, 11, 9], dtype=np.float32)
        + np.array([16, 11, 8], dtype=np.float32) * (0.65 * well_ao + 0.15 * (0.5 + 0.5 * grain))[..., None]
    ) / 255.0

    rgb = np.where(
        (edge < 5.8)[..., None],
        outer_rgb,
        np.where(
            (edge < 6.8)[..., None],
            groove_rgb,
            np.where((edge < 10.4)[..., None], inner_rgb, np.where((edge < 14.0)[..., None], trench_rgb, well_rgb)),
        ),
    )

    # 4 sculpted 3D tarnished-brass corner pinheads strictly inside outer 0..7px corner clasps
    for rx, ry in ((4.25, 4.25), (s - 5.25, 4.25), (4.25, s - 5.25), (s - 5.25, s - 5.25)):
        dr = np.sqrt((xx - rx) ** 2 + (yy - ry) ** 2)
        riv = np.clip((2.5 - dr) / 0.85, 0.0, 1.0)
        spec = np.exp(-(((xx - (rx - 0.6)) ** 2 + (yy - (ry - 0.6)) ** 2) / 1.9))
        riv_rgb = (np.array([146, 112, 54], dtype=np.float32) + np.array([108, 128, 86], dtype=np.float32) * spec[..., None]) / 255.0
        rgb = rgb * (1.0 - riv[..., None]) + riv_rgb * riv[..., None]

    hi = np.concatenate([np.clip(rgb, 0.0, 1.0), np.clip(alpha, 0.0, 1.0)[..., None]], axis=-1)
    return _resize_rgba_premul(hi, 64, 64)


def synthesize_wardrobe_divider() -> Any:
    """Clean-room deterministic painterly 512x32 RGBA walnut drawer rail with brass keyhole escutcheon."""
    np, _ = _import_imaging()
    w, h = 512, 32
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    grain_h = _wood_grain_field(xx, yy, vertical=False)

    # Chunky walnut rail y=5..27 with crisp feathered alpha at top/bottom
    rail_a = _smoothstep_arr(3.0, 6.0, yy) * _smoothstep_arr(28.5, 25.5, yy)
    rail_a = np.where((yy <= 1.0) | (yy >= 30.0), 0.0, rail_a)
    u_y = np.clip((yy - 5.0) / 21.0, 0.0, 1.0)
    bevel = np.sin(u_y * math.pi)
    rgb = (
        np.array([38, 24, 15], dtype=np.float32)
        + np.array([56, 36, 22], dtype=np.float32) * (0.68 * bevel + 0.16 * (0.5 + 0.5 * grain_h))[..., None]
    ) / 255.0

    # Recessed tarnished-gold inlay strip along center y=16
    inlay = np.exp(-((yy - 16.0) ** 2) / 2.2) * _smoothstep_arr(36.0, 52.0, xx) * _smoothstep_arr(476.0, 460.0, xx)
    gold_mid = np.array([156, 122, 68], dtype=np.float32) / 255.0
    rgb = rgb * (1.0 - 0.65 * inlay[..., None]) + gold_mid[None, None, :] * (0.65 * inlay[..., None])

    # Brass end-clasps with paired pinheads at x=21 and x=491
    for ex in (21.0, 491.0):
        clasp = (np.abs(xx - ex) <= 7.0) & (yy >= 6.0) & (yy <= 26.0)
        cl_rgb = np.array([138, 106, 58], dtype=np.float32)[None, None, :] / 255.0
        rgb = np.where(clasp[..., None], cl_rgb, rgb)
        for py in (10.5, 21.5):
            dp = np.sqrt((xx - ex) ** 2 + (yy - py) ** 2)
            pin = np.clip((2.4 - dp) / 0.8, 0.0, 1.0)
            pin_rgb = np.array([204, 168, 102], dtype=np.float32)[None, None, :] / 255.0
            rgb = rgb * (1.0 - pin[..., None]) + pin_rgb * pin[..., None]

    # Centered 28x24 heraldic shield brass keyhole escutcheon (x=242..270, y=4..28)
    dx_k = np.abs(xx - 256.0)
    shield_t = np.maximum(0.0, yy - 16.0) / 13.0
    shield_w = np.where(yy < 16.0, 14.0, np.maximum(0.0, 14.0 * (1.0 - (shield_t ** 1.6))))
    shield = np.clip((shield_w - dx_k) / 1.2, 0.0, 1.0) * _smoothstep_arr(3.0, 5.0, yy) * _smoothstep_arr(29.0, 26.5, yy)
    brass_hi = np.clip(1.0 - np.abs(yy - 8.0) / 18.0, 0.0, 1.0)
    esc_rgb = (
        np.array([132, 100, 54], dtype=np.float32)
        + np.array([74, 62, 36], dtype=np.float32) * brass_hi[..., None]
    ) / 255.0
    rgb = rgb * (1.0 - shield[..., None]) + esc_rgb * shield[..., None]
    alpha = np.maximum(rail_a, shield)

    # Dark keyhole bore (circle r=3.3 at (256, 12.5) + tapered slot y=14..22)
    bore_circ = np.sqrt((xx - 256.0) ** 2 + (yy - 12.5) ** 2) <= 3.2
    bore_slot = (yy >= 14.0) & (yy <= 22.0) & (dx_k <= (1.6 + 1.0 * (yy - 14.0) / 8.0))
    bore = bore_circ | bore_slot
    rgb = np.where(bore[..., None], np.array([12, 8, 6], dtype=np.float32)[None, None, :] / 255.0, rgb)
    alpha[0, :] = 0.0
    alpha[-1, :] = 0.0
    return np.concatenate([np.clip(rgb, 0.0, 1.0), np.clip(alpha, 0.0, 1.0)[..., None]], axis=-1)


# ---------------------------------------------------------------------------
# Wardrobe Source Loader & Post-Processing Pipeline
# ---------------------------------------------------------------------------
def _prepare_wardrobe_asset(
    blp_name: str,
    width: int,
    height: int,
    opaque: bool,
    source_dir: Path | None,
    allow_fallback: bool,
) -> tuple[Any, str]:
    """Load plate from --source-dir or synthesize offline, then apply symmetry/luminance/anti-halo cleanup."""
    np, Image = _import_imaging()
    resample = getattr(Image, "Resampling", Image).LANCZOS
    src_label = "synthesized"

    if source_dir is not None:
        src_path = source_dir / WARDROBE_SOURCE_NAMES[blp_name]
        if src_path.is_file():
            im = Image.open(src_path).convert("RGBA")
            arr = np.asarray(im, dtype=np.float32) / 255.0
            if (arr.shape[1], arr.shape[0]) != (width, height):
                if opaque:
                    arr = np.asarray(im.convert("RGB").resize((width, height), resample).convert("RGBA"), dtype=np.float32) / 255.0
                else:
                    arr = _resize_rgba_premul(arr, width, height)
            src_label = src_path.name
        elif not allow_fallback:
            raise FileNotFoundError(f"Missing wardrobe source plate: {src_path}")
        else:
            arr = _synthesize_wardrobe_by_name(blp_name)
    else:
        arr = _synthesize_wardrobe_by_name(blp_name)

    if blp_name == "wardrobe_bg.blp":
        arr[..., 3] = 1.0
        # Preserve intentional crimson-left / emerald-right outer curtains (x < 24 and x >= 488);
        # enforce interior L/R symmetry if asymmetry exceeds threshold.
        mid = arr[:, 24:488, :3]
        mae = float(np.abs(mid - mid[:, ::-1, :]).mean() * 255.0)
        if mae > 1.8:
            sym = 0.5 * (mid + mid[:, ::-1, :])
            arr[:, 24:488, :3] = sym
        # Enforce strict <= 8.5% WCAG relative luminance across header, mirror glass, and stats wells
        arr = _clamp_box_wcag_lum(arr, 20, 0, 492, 100, BG_WELL_CLAMP_LUM, feather=4)
        arr = _clamp_box_wcag_lum(arr, 128, 150, 384, 595, BG_WELL_CLAMP_LUM, feather=6)
        arr = _clamp_box_wcag_lum(arr, 20, 630, 492, 1016, BG_WELL_CLAMP_LUM, feather=6)

    elif blp_name == "wardrobe_frame.blp":
        arr[..., 3] = np.where(arr[..., 3] < (3.0 / 255.0), 0.0, arr[..., 3])
        # Guarantee zero haze across UI content zones
        arr[14:103, 20:492, 3] = 0.0
        arr[104:990, 14:498, 3] = 0.0
        arr[996:1011, 28:484, 3] = 0.0
        arr = bleed_rgb(arr, iters=12, fill_rgb=(36.0 / 255.0, 22.0 / 255.0, 14.0 / 255.0))

    elif blp_name == "wardrobe_slot.blp":
        arr[..., 3] = np.where(arr[..., 3] < (3.0 / 255.0), 0.0, arr[..., 3])
        # Preserve crisp chamfered outer corners
        arr[0, 0, 3] = 0.0
        arr[0, -1, 3] = 0.0
        arr[-1, 0, 3] = 0.0
        arr[-1, -1, 3] = 0.0
        arr = _clamp_box_wcag_lum(arr, 10, 10, 54, 54, SLOT_WELL_CLAMP_LUM, feather=3)
        arr = bleed_rgb(arr, iters=8, fill_rgb=(28.0 / 255.0, 18.0 / 255.0, 12.0 / 255.0))

    elif blp_name == "wardrobe_divider.blp":
        arr[..., 3] = np.where(arr[..., 3] < (3.0 / 255.0), 0.0, arr[..., 3])
        arr[0, :, 3] = 0.0
        arr[-1, :, 3] = 0.0
        arr = bleed_rgb(arr, iters=8, fill_rgb=(36.0 / 255.0, 22.0 / 255.0, 14.0 / 255.0))

    return arr, src_label


def _synthesize_wardrobe_by_name(blp_name: str) -> Any:
    if blp_name == "wardrobe_bg.blp":
        return synthesize_wardrobe_bg()
    if blp_name == "wardrobe_frame.blp":
        return synthesize_wardrobe_frame()
    if blp_name == "wardrobe_slot.blp":
        return synthesize_wardrobe_slot()
    if blp_name == "wardrobe_divider.blp":
        return synthesize_wardrobe_divider()
    raise KeyError(f"Unknown wardrobe BLP asset: {blp_name}")


def build_wardrobe_blps(out_dir: Path, source_dir: Path | None, allow_fallback: bool) -> None:
    """Pack all 4 Concept J wardrobe BLP2 textures into out_dir."""
    if source_dir is not None and not source_dir.is_dir() and not allow_fallback:
        raise FileNotFoundError(f"Wardrobe --source-dir does not exist: {source_dir}")
    for blp_name, w, h, opaque in EXPECTED_BLP_FILES:
        arr, src_label = _prepare_wardrobe_asset(blp_name, w, h, opaque, source_dir, allow_fallback)
        write_blp2(out_dir / blp_name, arr, opaque=opaque)
        fmt = "DXT1" if opaque else "DXT5"
        print(f"PACKED {blp_name:22s} {w:3d}x{h:<4d} fmt={fmt} src={src_label}")


# ---------------------------------------------------------------------------
# Main CLI Entry Point
# ---------------------------------------------------------------------------
def main() -> int:
    global CHROME_EXE
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--verify", action="store_true", help="Only verify existing Armory TGA & BLP2 assets")
    ap.add_argument("--source-dir", type=Path, default=None, help="Directory with wardrobe_*_src.png source plates")
    ap.add_argument("--out-dir", type=Path, default=OUT_DIR, help="Output directory (default: Assets/armory)")
    ap.add_argument("--wardrobe-only", action="store_true", help="Only build the 4 wardrobe_*.blp files (keep TGAs untouched)")
    ap.add_argument("--tga-only", action="store_true", help="Only build the 13 *.tga icon files (keep BLPs untouched)")
    ap.add_argument("--chrome-exe", type=Path, default=CHROME_EXE, help="Chrome executable for SVG rasterization")
    ap.add_argument("--allow-fallback", action="store_true", help="Allow pure-Python SVG / offline synthesis fallbacks")
    args = ap.parse_args()
    CHROME_EXE = find_chrome_exe(args.chrome_exe)
    out_dir = args.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    if args.wardrobe_only and args.tga_only:
        raise ValueError("Cannot pass both --wardrobe-only and --tga-only")

    if not args.verify:
        if not args.wardrobe_only:
            if CHROME_EXE is not None and CHROME_EXE.exists():
                icons = rasterize_svgs_via_chrome()
            elif args.allow_fallback:
                icons = rasterize_svgs_fallback()
            else:
                raise FileNotFoundError(
                    "Chrome executable not found (pass --chrome-exe, set CHROME_BIN, or pass --allow-fallback)"
                )

            for name, alpha in icons.items():
                write_tga_white_alpha(out_dir / f"{name}.tga", ICON_SIZE, ICON_SIZE, alpha)

            write_tga_white_alpha(
                out_dir / "slot_border.tga",
                SLOT_BORDER_SIZE,
                SLOT_BORDER_SIZE,
                render_slot_border_alphas(),
            )
            write_tga_white_alpha(
                out_dir / "enchant_socket.tga",
                ENCHANT_SOCKET_SIZE,
                ENCHANT_SOCKET_SIZE,
                render_enchant_socket_alphas(),
            )

        if not args.tga_only:
            build_wardrobe_blps(out_dir, args.source_dir, args.allow_fallback)

    # Verify all 13 TGA icons (skip only when --wardrobe-only targets a custom scratch --out-dir without TGAs)
    verify_tgas = not (args.wardrobe_only and out_dir.resolve() != OUT_DIR.resolve())
    if verify_tgas:
        for fname, exp_w, exp_h in EXPECTED_FILES:
            p = out_dir / fname
            w, h, max_a, nbytes = verify_tga_file(p, exp_w, exp_h)
            print(f"OK {fname:22s} {w:4d}x{h:<4d} bytes={nbytes:<7d} type=2 bpp=32 desc=0x08 max_a={max_a}")

        actual_tgas = sorted(f.name for f in out_dir.glob("*.tga"))
        expected_tgas = sorted(fname for fname, _, _ in EXPECTED_FILES)
        if actual_tgas != expected_tgas:
            raise ValueError(f"Unexpected TGA set in {out_dir}: {actual_tgas} != {expected_tgas}")
        print(f"VERIFIED_ARMORY_COUNT={len(EXPECTED_FILES)}")

    # Verify all 4 Wardrobe BLP2 textures
    verify_blps = not (args.tga_only and out_dir.resolve() != OUT_DIR.resolve())
    if verify_blps:
        for fname, exp_w, exp_h, exp_opaque in EXPECTED_BLP_FILES:
            p = out_dir / fname
            info = verify_blp2_file(p, exp_w, exp_h, exp_opaque)
            print(
                f"OK {fname:22s} {info['width']:4d}x{info['height']:<4d} bytes={info['bytes']:<7d} "
                f"fmt={info['format']} mips={info['mip_count']:<2d} {info['notes']}"
            )

        actual_blps = sorted(f.name for f in out_dir.glob("*.blp"))
        expected_blps = sorted(fname for fname, _, _, _ in EXPECTED_BLP_FILES)
        if actual_blps != expected_blps:
            raise ValueError(f"Unexpected BLP set in {out_dir}: {actual_blps} != {expected_blps}")
        print(f"VERIFIED_WARDROBE_BLP_COUNT={len(EXPECTED_BLP_FILES)}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
