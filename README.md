![alt text](image.png)
![alt text](image-1.png)

# Nightfury Font

Nightfury Font is a hand-drawn font source repository. It contains PNG
glyphs, traced SVG glyphs, and generated TrueType (`.ttf`) fonts for the
A-Z and a-z alphabet. Inspired by nordic runes, specifically the artwork from
a book that Hiccup reads in *How to Train Your Dragon*.
![alt text](image-2.png)

The repository includes a build script that converts PNG artwork to SVG
paths with VTracer and compiles the paths into a TTF with FontTools.

## Preview and output

A ready-to-use font is available at
[`output/Nightfury Font.ttf`](output/Nightfury%20Font.ttf).

Additional generated fonts are kept in the [`output/`](output/) directory.

## Repository layout

```text
pngs/                         Source glyph images
  uppercase/                  A-Z PNG files
  lowercase/                  a-z PNG files
svgs/                         Traced SVG glyphs
  uppercase/                  A-Z SVG files
  lowercase/                  a-z SVG files
output/                       Generated TrueType fonts
build_font.py                 SVG-to-TTF font compiler
convert.sh                    PNG-to-SVG conversion and font build pipeline
normalize_glyph_pngs.sh       Normalize PNG glyph dimensions
normalize_glyphs_to_min_height.sh
                              Crop glyphs to the shortest image height
raise_descenders.sh           Add baseline space below lowercase glyphs
```

## Quick start

### Use the existing font

Download or copy [`output/Nightfury Font.ttf`](output/Nightfury%20Font.ttf),
then install it with your operating system's font manager.

### Build from the SVGs

Install FontTools:

```bash
python3 -m pip install fonttools
```

Build the default uppercase character set:

```bash
python3 build_font.py \
  --name "Nightfury Font" \
  --output "output/Nightfury Font.ttf"
```

Build uppercase and lowercase glyphs:

```bash
python3 build_font.py \
  --name "Nightfury Font" \
  --input svgs \
  --output "output/Nightfury Font.ttf" \
  --sets uppercase lowercase \
  --overwrite
```

The compiler skips missing glyph files and prints them as warnings.

## Build from PNG artwork

The complete PNG-to-SVG-to-TTF pipeline requires:

- Python 3
- [FontTools](https://pypi.org/project/fonttools/)
- [ImageMagick](https://imagemagick.org/) (`magick`)
- [VTracer](https://github.com/visioncortex/vtracer) (`vtracer`)

Place source images in character-set folders under `pngs/`, using one image
per character:

```text
pngs/
  uppercase/A.png
  lowercase/a.png
```

Run the pipeline:

```bash
./convert.sh "Nightfury Font" --sets uppercase lowercase
```

The generated SVGs are written to `svgs/`, and the TTF is written to:

```text
output/Nightfury Font.ttf
```

## Glyph preparation

Normalize every PNG to the maximum height or width in a folder:

```bash
./normalize_glyph_pngs.sh height pngs/uppercase
./normalize_glyph_pngs.sh height pngs/lowercase
```

Crop glyphs to the height of the shortest image in a folder:

```bash
./normalize_glyphs_to_min_height.sh top pngs/uppercase
./normalize_glyphs_to_min_height.sh bottom pngs/lowercase
```

`top` removes excess from the top and preserves the bottom edge; `bottom`
removes excess from the bottom and preserves the top edge.

For lowercase descender alignment, shift non-descender letters upward by
removing whitespace from the top and adding the same amount at the bottom.
Image dimensions stay unchanged; the script refuses to crop visible artwork.
It handles `g`, `j`, `p`, `q`, and `y` as descenders:

```bash
./raise_descenders.sh
```

You can provide a custom padding amount in pixels:

```bash
./raise_descenders.sh 20
```

The destructive PNG scripts save the original image the first time it is
edited under `pngs-backup/`, preserving the folder structure below `pngs/`.
Existing backups are not overwritten.

## Font builder options

Run `python3 build_font.py --help` for the complete CLI. The main options are:

| Option | Default | Description |
| --- | --- | --- |
| `--name` | Required | Font family name |
| `--input` | `svgs` | SVG character-set root |
| `--output` | `output/font.ttf` | Output TTF path |
| `--sets` | `uppercase` | `uppercase`, `lowercase`, `numbers`, or `punctuation` |
| `--cap-height` | `700` | Target glyph height in font units |
| `--side-bearing` | `50` | Left side bearing in font units |
| `--right-side-bearing` | `50` | Right side bearing in font units |
| `--ascent` | `800` | Font ascent |
| `--descent` | `-200` | Font descent |
| `--overwrite` | Disabled | Replace an existing output file |

Supported character sets are configured in `build_font.py`. SVG glyph files
must use plain `<path>` elements with a valid `viewBox` or numeric width and
height. Transforms, text, masks, clipping, and shapes other than paths are not
fully supported.

## License

Nightfury Font is licensed under the SIL Open Font License 1.1 ([OFL.txt](OFL.txt)).
Each generated TTF embeds its copyright, full OFL text, and license URL in its
name table, alongside the family and full font names. Repository tooling is
also available under the [MIT License](LICENSE).
