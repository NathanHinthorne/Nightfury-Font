#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 <height|width> <relative-folder>" >&2
    exit 2
fi

DIMENSION="$1"
RELATIVE_FOLDER="$2"
case "$DIMENSION" in
    height|width) ;;
    *)
        echo "Dimension must be 'height' or 'width'." >&2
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
max_dimension=0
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
    if [[ "$DIMENSION" == height ]]; then
        value="$height"
    else
        value="$width"
    fi
    if (( value > max_dimension )); then
        max_dimension="$value"
    fi
done

if [[ ${#files[@]} -eq 0 ]]; then
    echo "No PNG files found in $TARGET_DIR" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d "$TARGET_DIR/.normalize.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

for ((index = 0; index < ${#files[@]}; index++)); do
    if [[ "$DIMENSION" == height ]]; then
        geometry="${widths[$index]}x$max_dimension"
        gravity="south"
    else
        geometry="${max_dimension}x${heights[$index]}"
        gravity="west"
    fi
    magick "${files[$index]}" \
        -background none \
        -gravity "$gravity" \
        -extent "$geometry" \
        "$WORK_DIR/$index.png"
done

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

echo "Normalized ${#files[@]} PNGs in $RELATIVE_FOLDER to maximum $DIMENSION of ${max_dimension}px."
