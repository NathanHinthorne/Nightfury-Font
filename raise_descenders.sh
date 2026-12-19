#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
TARGET_DIR="$SCRIPT_DIR/pngs/lowercase"

if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [pixels]" >&2
    exit 2
fi

if [[ ! -d "$TARGET_DIR" ]]; then
    echo "Lowercase PNG folder does not exist: $TARGET_DIR" >&2
    exit 1
fi
if ! command -v magick >/dev/null 2>&1; then
    echo "ImageMagick 'magick' command was not found." >&2
    exit 1
fi

descenders=(g j p q y)
files=()
widths=()
heights=()
top_margins=()
descender_height=0

for file in "$TARGET_DIR"/*.png; do
    [[ -f "$file" ]] || continue
    read -r width height <<< "$(magick identify -format '%w %h' "$file")"
    if [[ ! "$width" =~ ^[0-9]+$ || ! "$height" =~ ^[0-9]+$ ]]; then
        echo "Could not read PNG dimensions: $file" >&2
        exit 1
    fi

    letter="$(basename "$file" .png)"
    is_descender=false
    for descender in "${descenders[@]}"; do
        if [[ "$letter" == "$descender" ]]; then
            is_descender=true
            break
        fi
    done

    if [[ "$is_descender" == true ]]; then
        if (( height > descender_height )); then
            descender_height="$height"
        fi
    else
        trim_geometry="$(magick "$file" \
            -background white \
            -alpha remove \
            -alpha off \
            -format '%@' info:)"
        if [[ ! "$trim_geometry" =~ ^[0-9]+x[0-9]+\+[0-9]+\+([0-9]+)$ ]]; then
            echo "Could not determine visible glyph bounds: $file" >&2
            exit 1
        fi

        files+=("$file")
        widths+=("$width")
        heights+=("$height")
        top_margins+=("${BASH_REMATCH[1]}")
    fi
done

if [[ ${#files[@]} -eq 0 ]]; then
    echo "No non-descender lowercase PNGs found in $TARGET_DIR" >&2
    exit 1
fi
if (( descender_height == 0 )); then
    echo "No descender PNGs (g, j, p, q, y) found to determine the baseline height." >&2
    exit 1
fi

default_amount=$((descender_height / 10))
if (( default_amount == 0 )); then
    default_amount=1
fi
amount="${1:-$default_amount}"
if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
    echo "Padding amount must be a non-negative integer number of pixels." >&2
    exit 2
fi
amount=$((10#$amount))
for ((index = 0; index < ${#files[@]}; index++)); do
    if (( amount > top_margins[index] )); then
        echo "Cannot remove ${amount}px from the top of ${files[$index]} without cropping visible artwork." >&2
        exit 1
    fi
done

WORK_DIR="$(mktemp -d "$TARGET_DIR/.raise-descenders.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

for ((index = 0; index < ${#files[@]}; index++)); do
    magick "${files[$index]}" \
        -background white \
        -alpha remove \
        -alpha off \
        -crop "${widths[$index]}x$((heights[index] - amount))+0+$amount" \
        +repage \
        -gravity north \
        -extent "${widths[$index]}x${heights[$index]}" \
        "$WORK_DIR/$index.png"
done

BACKUP_DIR="$SCRIPT_DIR/pngs-backup/lowercase"
mkdir -p "$BACKUP_DIR"
for file in "${files[@]}"; do
    backup_file="$BACKUP_DIR/$(basename "$file")"
    if [[ -e "$backup_file" ]]; then
        if [[ ! -f "$backup_file" ]]; then
            echo "Backup path is not a regular file: $backup_file" >&2
            exit 1
        fi
    else
        cp -p "$file" "$backup_file"
    fi
done

for ((index = 0; index < ${#files[@]}; index++)); do
    mv -f "$WORK_DIR/$index.png" "${files[$index]}"
done

echo "Shifted non-descender lowercase glyphs up by ${amount}px, preserving image dimensions in $TARGET_DIR."
