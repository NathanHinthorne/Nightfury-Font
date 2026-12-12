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
        files+=("$file")
        widths+=("$width")
        heights+=("$height")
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
target_height=$((descender_height + amount))

WORK_DIR="$(mktemp -d "$TARGET_DIR/.raise-descenders.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

for ((index = 0; index < ${#files[@]}; index++)); do
    new_height="$target_height"
    if (( heights[index] > new_height )); then
        new_height="${heights[index]}"
    fi
    magick "${files[$index]}" \
        -background white \
        -alpha remove \
        -alpha off \
        -gravity north \
        -extent "${widths[$index]}x$new_height" \
        "$WORK_DIR/$index.png"
done

for ((index = 0; index < ${#files[@]}; index++)); do
    mv -f "$WORK_DIR/$index.png" "${files[$index]}"
done

echo "Added up to ${amount}px of white space below non-descender lowercase letters in $TARGET_DIR."
