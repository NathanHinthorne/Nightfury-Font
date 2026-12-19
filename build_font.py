#!/usr/bin/env python3
"""Compile individual SVG glyphs into a TrueType font.

Expected layout: <input>/<character-set>/<glyph>.svg, for example
svgs/uppercase/A.svg and svgs/lowercase/a.svg.
Install dependency: python3 -m pip install fonttools

Edit the character-set strings below to customize the glyphs for any font.
The font family name is required on the command line; there is no default.
"""

from __future__ import annotations

import argparse
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path


# ---------------------------------------------------------------------------
# FONT CONFIGURATION: edit these strings to choose supported characters.
# Each character needs a matching SVG file in its character-set folder.
# ---------------------------------------------------------------------------
UPPERCASE = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
LOWERCASE = "abcdefghijklmnopqrstuvwxyz"
NUMBERS = "0123456789"
PUNCTUATION = r"""!#$%&'()*+,-./:;<=>?@[\]^_`{|}~"""

# Character groups included when --sets is omitted.
DEFAULT_CHARACTER_SETS = ("uppercase",)

CHARACTER_SETS = {
    "uppercase": UPPERCASE,
    "lowercase": LOWERCASE,
    "numbers": NUMBERS,
    "punctuation": PUNCTUATION,
}

UNITS_PER_EM = 1000
LICENSE_URL = "https://openfontlicense.org/"


def parse_length(value: str | None) -> float | None:
    if not value:
        return None
    match = re.match(
        r"^\s*([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)",
        value,
    )
    return float(match.group(1)) if match else None


def local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def get_viewbox(root: ET.Element, svg_path: Path) -> tuple[float, float, float, float]:
    viewbox = root.attrib.get("viewBox") or root.attrib.get("viewbox")
    if viewbox:
        values = [
            float(value)
            for value in re.split(r"[\s,]+", viewbox.strip())
            if value
        ]
        if len(values) == 4 and values[2] > 0 and values[3] > 0:
            return values[0], values[1], values[2], values[3]
        raise ValueError(f"{svg_path}: invalid viewBox: {viewbox!r}")

    width = parse_length(root.attrib.get("width"))
    height = parse_length(root.attrib.get("height"))
    if width and height and width > 0 and height > 0:
        return 0.0, 0.0, width, height

    raise ValueError(
        f"{svg_path}: no usable viewBox or numeric width/height. "
        "Export the SVG with a viewBox."
    )


def glyph_filename(character: str, input_dir: Path) -> Path:
    """Use e.g. A.svg; Unicode fallback e.g. U+003F.svg."""
    direct = input_dir / f"{character}.svg"
    if direct.is_file():
        return direct

    unicode_name = input_dir / f"U+{ord(character):04X}.svg"
    if unicode_name.is_file():
        return unicode_name

    candidates = list(input_dir.glob(f"{character}.[sS][vV][gG]"))
    return candidates[0] if candidates else direct


def load_svg_glyph(
    svg_path: Path,
    cap_height: int,
    side_bearing: int,
    right_side_bearing: int,
) -> tuple[object, int, int]:
    """Convert SVG path elements to a glyph; align viewBox bottom to baseline.

    Best suited to VTracer-style SVGs containing plain <path> elements.
    SVG transforms, CSS, clipping, masks, and non-path shapes are not interpreted.
    """
    try:
        root = ET.parse(svg_path).getroot()
    except ET.ParseError as exc:
        raise ValueError(f"{svg_path}: invalid SVG/XML: {exc}") from exc

    min_x, min_y, view_width, view_height = get_viewbox(root, svg_path)
    scale = cap_height / view_height

    # SVG y increases down; font y increases up.
    transform = (
        scale, 0,
        0, -scale,
        side_bearing - min_x * scale,
        (min_y + view_height) * scale,
    )

    glyph_pen = TTGlyphPen(None)
    transformed_pen = TransformPen(glyph_pen, transform)
    path_count = 0
    unsupported = set()

    for element in root.iter():
        tag = local_name(element.tag)
        if tag == "path":
            data = element.attrib.get("d", "").strip()
            if data:
                if "transform" in element.attrib:
                    unsupported.add("path transform")
                parse_path(data, transformed_pen)
                path_count += 1
        elif tag in {
            "rect", "circle", "ellipse", "polygon",
            "polyline", "line", "text", "image",
        }:
            unsupported.add(tag)

    if path_count == 0:
        extra = f" Unsupported elements: {', '.join(sorted(unsupported))}." if unsupported else ""
        raise ValueError(f"{svg_path}: no SVG <path> elements found.{extra}")

    if unsupported:
        print(
            f"WARNING: {svg_path.name}: elements/transforms not fully supported "
            f"({', '.join(sorted(unsupported))}). Convert artwork to plain paths.",
            file=sys.stderr,
        )

    glyph = glyph_pen.glyph()
    advance = max(
        side_bearing + right_side_bearing + 1,
        round(view_width * scale + side_bearing + right_side_bearing),
    )
    return glyph, advance, side_bearing


def selected_glyphs(set_names: list[str]) -> list[tuple[str, str]]:
    combined = []
    seen = set()
    for set_name in set_names:
        for character in CHARACTER_SETS[set_name]:
            if character not in seen:
                combined.append((character, set_name))
                seen.add(character)
    return combined


def safe_postscript_name(family_name: str) -> str:
    result = re.sub(r"[^A-Za-z0-9-]", "", family_name.replace(" ", "-"))
    if not result:
        raise ValueError("Font name must contain at least one ASCII letter or number.")
    return result[:63]


def build_font(
    input_dir: Path,
    output_path: Path,
    family_name: str,
    glyphs_to_load: list[tuple[str, str]],
    cap_height: int,
    side_bearing: int,
    right_side_bearing: int,
    ascent: int,
    descent: int,
    overwrite: bool,
) -> None:
    if not family_name.strip():
        raise ValueError("A font family name is required.")
    if not input_dir.is_dir():
        raise FileNotFoundError(f"Input directory does not exist: {input_dir}")
    if output_path.exists() and not overwrite:
        raise FileExistsError(f"{output_path} exists. Use --overwrite to replace it.")

    set_directories = {
        set_name: input_dir / set_name
        for _, set_name in glyphs_to_load
    }
    for set_name, set_directory in set_directories.items():
        if not set_directory.is_dir():
            raise FileNotFoundError(
                f"Character set folder does not exist: {set_directory}"
            )

    glyph_order = [".notdef"]
    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    metrics = {".notdef": (600, 50)}
    cmap = {}
    missing = []

    for character, set_name in glyphs_to_load:
        svg_path = glyph_filename(character, set_directories[set_name])
        if not svg_path.is_file():
            missing.append((set_name, character))
            continue

        glyph_name = f"uni{ord(character):04X}"
        glyph, advance, lsb = load_svg_glyph(
            svg_path, cap_height, side_bearing, right_side_bearing
        )
        glyph_order.append(glyph_name)
        glyphs[glyph_name] = glyph
        metrics[glyph_name] = (advance, lsb)
        cmap[ord(character)] = glyph_name
        print(f"Loaded {character!r}: {svg_path.name} (advance width {advance})")

    if not cmap:
        raise RuntimeError(
            f"No matching SVGs found in {input_dir}. Expected files inside "
            "character-set folders, e.g. uppercase/A.svg."
        )

    if missing:
        print(
            "Missing SVGs (skipped): "
            + " ".join(f"{set_name}/{character}.svg" for set_name, character in missing),
            file=sys.stderr,
        )

    license_path = Path(__file__).with_name("OFL.txt")
    license_text = license_path.read_text(encoding="utf-8").strip()
    if not license_text:
        raise ValueError(f"License file is empty: {license_path}")

    fb = FontBuilder(UNITS_PER_EM, isTTF=True)
    fb.setupGlyphOrder(glyph_order)
    fb.setupCharacterMap(cmap)
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=ascent, descent=descent)
    fb.setupNameTable({
        "copyright": "Copyright (c) 2026, Nathan Hinthorne",
        "familyName": family_name,
        "styleName": "Regular",
        "uniqueFontIdentifier": f"{family_name} Regular",
        "fullName": f"{family_name} Regular",
        "psName": safe_postscript_name(family_name) + "-Regular",
        "version": "Version 1.0",
        "licenseDescription": license_text,
        "licenseInfoURL": LICENSE_URL,
    })
    fb.setupOS2(
        sTypoAscender=ascent,
        sTypoDescender=descent,
        usWinAscent=max(ascent, cap_height),
        usWinDescent=abs(descent),
        sxHeight=round(cap_height * 0.70),
        sCapHeight=cap_height,
    )
    fb.setupPost()
    fb.setupMaxp()

    output_path.parent.mkdir(parents=True, exist_ok=True)
    fb.save(output_path)
    print(f"\nCreated font: {output_path}")
    print(f"Family name: {family_name}")
    print(f"Included {len(cmap)} of {len(glyphs_to_load)} requested characters.")
    print("No kerning pairs are generated; spacing uses the configured bearings.")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Compile individual SVG glyphs into a TrueType font."
    )
    parser.add_argument(
        "--name", required=True,
        help="Font family name (required; no default name is used).",
    )
    parser.add_argument(
        "--input", type=Path, default=Path("svgs"),
        help="Root folder containing character-set subfolders (default: svgs).",
    )
    parser.add_argument(
        "--output", type=Path, default=Path("output/font.ttf"),
        help="Output TTF path (default: output/font.ttf).",
    )
    parser.add_argument(
        "--sets", nargs="+", choices=tuple(CHARACTER_SETS),
        default=list(DEFAULT_CHARACTER_SETS),
        help="Character groups to include. Default: uppercase.",
    )
    parser.add_argument(
        "--cap-height", type=int, default=700,
        help="Target glyph viewBox height in font units (default: 700).",
    )
    parser.add_argument(
        "--side-bearing", type=int, default=50,
        help="Left side bearing in font units (default: 50).",
    )
    parser.add_argument(
        "--right-side-bearing", type=int, default=50,
        help="Right side bearing in font units (default: 50).",
    )
    parser.add_argument(
        "--ascent", type=int, default=800,
        help="Font ascent in font units (default: 800).",
    )
    parser.add_argument(
        "--descent", type=int, default=-200,
        help="Font descent in font units (default: -200).",
    )
    parser.add_argument(
        "--overwrite", action="store_true",
        help="Allow replacing an existing output font.",
    )
    args = parser.parse_args()

    if not 0 < args.cap_height < UNITS_PER_EM:
        parser.error("--cap-height must be between 1 and 999.")
    if args.side_bearing < 0 or args.right_side_bearing < 0:
        parser.error("Side bearings cannot be negative.")
    if args.ascent <= 0 or args.descent >= 0:
        parser.error("--ascent must be positive and --descent must be negative.")

    try:
        glyphs_to_load = selected_glyphs(args.sets)
        build_font(
            input_dir=args.input,
            output_path=args.output,
            family_name=args.name,
            glyphs_to_load=glyphs_to_load,
            cap_height=args.cap_height,
            side_bearing=args.side_bearing,
            right_side_bearing=args.right_side_bearing,
            ascent=args.ascent,
            descent=args.descent,
            overwrite=args.overwrite,
        )
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())