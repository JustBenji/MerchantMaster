"""Build crisp 32-bit BGRA Armory stat badge, slot border & enchant socket .tga assets for MerchantMaster.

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

Usage:
  python tools/build_armory_assets.py
  python tools/build_armory_assets.py --verify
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
OUT_DIR = ROOT_DIR / "Assets" / "armory"
TGA_FOOTER = b"\x00" * 8 + b"TRUEVISION-XFILE.\x00"
ICON_SIZE = 128
SLOT_BORDER_SIZE = 64
SLOT_BORDER_PX = 3
ENCHANT_SOCKET_SIZE = 64
ENCHANT_SOCKET_RADIUS = 27.0
ENCHANT_SOCKET_STROKE = 4.5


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


def main() -> int:
    global CHROME_EXE
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--verify", action="store_true", help="Only verify existing Armory TGA assets")
    ap.add_argument("--chrome-exe", type=Path, default=CHROME_EXE, help="Chrome executable for SVG rasterization")
    ap.add_argument("--allow-fallback", action="store_true", help="Allow pure-Python fallback if Chrome is absent")
    args = ap.parse_args()
    CHROME_EXE = find_chrome_exe(args.chrome_exe)

    OUT_DIR.mkdir(parents=True, exist_ok=True)

    if not args.verify:
        if CHROME_EXE is not None and CHROME_EXE.exists():
            icons = rasterize_svgs_via_chrome()
        elif args.allow_fallback:
            icons = rasterize_svgs_fallback()
        else:
            raise FileNotFoundError(
                "Chrome executable not found (pass --chrome-exe, set CHROME_BIN, or pass --allow-fallback)"
            )

        for name, alpha in icons.items():
            write_tga_white_alpha(OUT_DIR / f"{name}.tga", ICON_SIZE, ICON_SIZE, alpha)

        write_tga_white_alpha(
            OUT_DIR / "slot_border.tga",
            SLOT_BORDER_SIZE,
            SLOT_BORDER_SIZE,
            render_slot_border_alphas(),
        )
        write_tga_white_alpha(
            OUT_DIR / "enchant_socket.tga",
            ENCHANT_SOCKET_SIZE,
            ENCHANT_SOCKET_SIZE,
            render_enchant_socket_alphas(),
        )

    for fname, exp_w, exp_h in EXPECTED_FILES:
        p = OUT_DIR / fname
        w, h, max_a, nbytes = verify_tga_file(p, exp_w, exp_h)
        print(f"OK {fname:20s} {w:3d}x{h:<3d} bytes={nbytes:<6d} type=2 bpp=32 desc=0x08 max_a={max_a}")

    actual_files = sorted(f.name for f in OUT_DIR.glob("*.tga"))
    expected_names = sorted(fname for fname, _, _ in EXPECTED_FILES)
    if actual_files != expected_names:
        raise ValueError(f"Unexpected TGA set in Assets/armory: {actual_files} != {expected_names}")

    print(f"VERIFIED_ARMORY_COUNT={len(EXPECTED_FILES)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
