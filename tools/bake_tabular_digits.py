#!/usr/bin/env python3
"""Bake official Inter tabular digits (zero.tf..nine.tf) into Unicode cmap 0..9.

World of Warcraft ignores OpenType GSUB `tnum` features and reads only the
default Unicode cmap entries for '0'..'9'. Both bundled Inter fonts already
include matching `zero.tf`..`nine.tf` glyphs with identical advance widths and
zero kerning pairs; remapping U+0030..U+0039 across every Unicode cmap
subtable guarantees pixel-locked column alignment for currency and numbers.
"""

from __future__ import annotations

import sys
from pathlib import Path
from fontTools.ttLib import TTFont

FONT_FILES = ("Inter-Regular.ttf", "Inter-SemiBold.ttf")
DIGIT_CPS = tuple(range(0x30, 0x3A))


def extract_tnum_digit_map(tt: TTFont) -> dict[int, str]:
    """Read official GSUB `tnum` SingleSubst mapping for ASCII '0'..'9'."""
    cmap = tt.getBestCmap() or {}
    gsub_table = tt["GSUB"].table if "GSUB" in tt else None
    tnum_lookup: dict[str, str] = {}
    if gsub_table and gsub_table.FeatureList and gsub_table.LookupList:
        for fr in gsub_table.FeatureList.FeatureRecord:
            if fr.FeatureTag == "tnum":
                for li in fr.Feature.LookupListIndex:
                    lk = gsub_table.LookupList.Lookup[li]
                    for raw_st in lk.SubTable:
                        st = raw_st.ExtSubTable if hasattr(raw_st, "ExtSubTable") else raw_st
                        if hasattr(st, "mapping"):
                            tnum_lookup.update(st.mapping)
    mapping: dict[int, str] = {}
    for cp in DIGIT_CPS:
        base_glyph = cmap.get(cp)
        if not base_glyph:
            raise RuntimeError(f"Missing cmap glyph for U+{cp:04X}")
        target = tnum_lookup.get(base_glyph)
        if target and target.endswith(".tf"):
            mapping[cp] = target
        elif base_glyph.endswith(".tf"):
            # Idempotent when already baked into cmap
            mapping[cp] = base_glyph
        else:
            fallback = f"{base_glyph}.tf"
            if fallback not in tt.getGlyphOrder():
                raise RuntimeError(f"Missing tabular glyph for U+{cp:04X}: {base_glyph}")
            mapping[cp] = fallback
    return mapping


def bake_font(font_path: Path) -> str:
    tt = TTFont(str(font_path))
    digit_map = extract_tnum_digit_map(tt)

    remapped_tables = 0
    for table in tt["cmap"].tables:
        if table.isUnicode():
            for cp, target_glyph in digit_map.items():
                table.cmap[cp] = target_glyph
            remapped_tables += 1
    if remapped_tables == 0:
        raise RuntimeError(f"No Unicode cmap subtables found in {font_path.name}")

    tt.save(str(font_path))
    tt.close()

    # Reload and verify saved TTF
    chk = TTFont(str(font_path))
    sfnt = chk.sfntVersion
    if sfnt != "\x00\x01\x00\x00":
        raise RuntimeError(f"{font_path.name}: unexpected sfntVersion={sfnt!r}")
    if "fvar" in chk:
        raise RuntimeError(f"{font_path.name}: unexpected fvar table")

    unicode_tables = [t for t in chk["cmap"].tables if t.isUnicode()]
    if len(unicode_tables) < 1:
        raise RuntimeError(f"{font_path.name}: missing Unicode cmap tables after save")

    for t in unicode_tables:
        for cp, expected in digit_map.items():
            got = t.cmap.get(cp)
            if got != expected:
                raise RuntimeError(
                    f"{font_path.name}: cmap ({t.platformID},{t.platEncID},fmt={t.format}) "
                    f"U+{cp:04X} expected {expected}, got {got}"
                )

    hmtx = chk["hmtx"]
    adv_widths = {chr(cp): hmtx[g][0] for cp, g in digit_map.items()}
    unique_widths = sorted(set(adv_widths.values()))
    if len(unique_widths) != 1 or unique_widths[0] <= 0:
        raise RuntimeError(f"{font_path.name}: non-uniform digit advances: {adv_widths}")
    chk.close()

    px_info = "PIL=skipped"
    try:
        from PIL import ImageFont  # type: ignore

        pairs = ("00", "01", "11", "44", "77", "88", "99")
        for sz in (10, 11, 12, 13, 14, 15, 20):
            pil_font = ImageFont.truetype(str(font_path), sz)
            if hasattr(pil_font, "getlength"):
                lengths = {p: float(pil_font.getlength(p)) for p in pairs}
            else:
                lengths = {p: float(pil_font.getsize(p)[0]) for p in pairs}
            distinct = sorted(set(lengths.values()))
            if len(distinct) != 1:
                raise RuntimeError(f"{font_path.name}@{sz}px: unequal pair widths {lengths}")
        px_info = "PIL=0.0px_variance(10..20pt)"
    except ImportError:
        pass

    return (
        f"{font_path.name}: sfnt=0x00010000 cmaps={len(unicode_tables)} "
        f"adv={unique_widths[0]} {px_info}"
    )


def main() -> int:
    fonts_dir = Path(__file__).resolve().parent.parent / "Assets" / "fonts"
    results = []
    for name in FONT_FILES:
        path = fonts_dir / name
        if not path.is_file():
            print(f"ERROR: missing font file {path}", file=sys.stderr)
            return 1
        results.append(bake_font(path))
    print("TABULAR_DIGITS_OK " + " | ".join(results))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
