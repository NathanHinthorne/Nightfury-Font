#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 <top|bottom> <relative-folder>" >&2
    exit 2
fi

CROP_EDGE="$1"
RELATIVE_FOLDER="$2"
case "$CROP_EDGE" in
    top|bottom) ;;
    *)
        echo "Crop edge must be 'top' or 'bottom'." >&2
        exit 2
        ;;
esac

if [[ "$RELATIVE_FOLDER" == /* ]]; then
    echo "Folder must be relative to $SCRIPT_DIR" >&2
    exit 2
fi

TARGET_DIR="$SCRIPT_DIR/$RELATIVE_FOLDER"
if [[ ! -d "$TARGET_DIR" ]]; then
    echo "Folder does not exist: $TARGET_DIR" >&2
    exit 1
fi
TARGET_DIR="$(cd -- "$TARGET_DIR" && pwd -P)"
case "$TARGET_DIR/" in
    "$SCRIPT_DIR/"*) ;;
    *)
        echo "Folder must be inside $SCRIPT_DIR" >&2
        exit 2
        ;;
esac

case "$TARGET_DIR/" in
    "$SCRIPT_DIR/pngs/"*)
        BACKUP_RELATIVE="${TARGET_DIR#"$SCRIPT_DIR/pngs/"}"
        ;;
    "$SCRIPT_DIR/"*)
        BACKUP_RELATIVE="${TARGET_DIR#"$SCRIPT_DIR/"}"
        ;;
esac
BACKUP_DIR="$SCRIPT_DIR/pngs-backup/$BACKUP_RELATIVE"

if ! command -v magick >/dev/null 2>&1; then
    echo "ImageMagick 'magick' command was not found." >&2
    exit 1
fi

files=()
widths=()
heights=()
min_height=0
for file in "$TARGET_DIR"/*.png; do
    [[ -f "$file" ]] || continue
    read -r width height <<< "$(magick identify -format '%w %h' "$file")"
    if [[ ! "$width" =~ ^[0-9]+$ || ! "$height" =~ ^[0-9]+$ ]]; then
        echo "Could not read PNG dimensions: $file" >&2
        exit 1
    fi

    files+=("$file")
    widths+=("$width")
    heights+=("$height")
    if (( min_height == 0 || height < min_height )); then
        min_height="$height"
    fi
done

if [[ ${#files[@]} -eq 0 ]]; then
    echo "No PNG files found in $TARGET_DIR" >&2
    exit 1
fi

crop_files=()
crop_widths=()
crop_offsets=()
for ((index = 0; index < ${#files[@]}; index++)); do
    if (( heights[index] > min_height )); then
        crop_files+=("${files[$index]}")
        crop_widths+=("${widths[$index]}")
        if [[ "$CROP_EDGE" == top ]]; then
            crop_offsets+=("$((heights[index] - min_height))")
        else
            crop_offsets+=(0)
        fi
    fi
done

if [[ ${#crop_files[@]} -eq 0 ]]; then
    echo "All PNGs in $RELATIVE_FOLDER already have the minimum height of ${min_height}px."
    exit 0
fi

WORK_DIR="$(mktemp -d "$TARGET_DIR/.normalize-min-height.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

for ((index = 0; index < ${#crop_files[@]}; index++)); do
    magick "${crop_files[$index]}" \
        +repage \
        -crop "${crop_widths[$index]}x${min_height}+0+${crop_offsets[$index]}" \
        +repage \
        "$WORK_DIR/$index.png"
done

mkdir -p "$BACKUP_DIR"
for file in "${crop_files[@]}"; do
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

for ((index = 0; index < ${#crop_files[@]}; index++)); do
    mv -f "$WORK_DIR/$index.png" "${crop_files[$index]}"
done

echo "Cropped ${#crop_files[@]} PNGs to the minimum height of ${min_height}px, removing excess from the $CROP_EDGE."
