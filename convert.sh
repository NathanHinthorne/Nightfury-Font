#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
INPUT_DIR="$SCRIPT_DIR/pngs"
OUTPUT_DIR="$SCRIPT_DIR/svgs"
FONT_NAME="${1:-}"
if [[ -z "$FONT_NAME" ]]; then
    echo "Usage: $0 <font-family-name> [build_font.py options]" >&2
    exit 2
fi
FONT_FILE_NAME="${FONT_NAME//\//-}"
FONT_OUTPUT="$SCRIPT_DIR/output/$FONT_FILE_NAME.ttf"
shift

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

if [[ ! -d "$INPUT_DIR" ]]; then
    echo "Input directory does not exist: $INPUT_DIR" >&2
    exit 1
fi

mkdir -p "$OUTPUT_DIR" "$(dirname "$FONT_OUTPUT")"
converted=0
available_sets=()
for set_name in uppercase lowercase numbers punctuation; do
    if [[ -d "$INPUT_DIR/$set_name" ]]; then
        available_sets+=("$set_name")
    fi
done

if [[ ${#available_sets[@]} -eq 0 ]]; then
    echo "No character-set folders found in $INPUT_DIR" >&2
    exit 1
fi

selected_sets=()
build_args=()
while [[ $# -gt 0 ]]; do
    if [[ "$1" == "--sets" ]]; then
        shift
        while [[ $# -gt 0 && "$1" != --* ]]; do
            selected_sets+=("$1")
            shift
        done
        if [[ ${#selected_sets[@]} -eq 0 ]]; then
            echo "--sets requires at least one set name" >&2
            exit 2
        fi
    else
        build_args+=("$1")
        shift
    fi
done

if [[ ${#selected_sets[@]} -eq 0 ]]; then
    selected_sets=("${available_sets[@]}")
fi

for set_name in "${selected_sets[@]}"; do
    case "$set_name" in
        uppercase|lowercase|numbers|punctuation) ;;
        *)
            echo "Unknown character set: $set_name" >&2
            exit 2
            ;;
    esac
    if [[ ! -d "$INPUT_DIR/$set_name" ]]; then
        echo "Character set folder does not exist: $INPUT_DIR/$set_name" >&2
        exit 1
    fi

    set_dir="$INPUT_DIR/$set_name"
    set_output_dir="$OUTPUT_DIR/$set_name"
    set_temp_dir="$TEMP_DIR/$set_name"
    mkdir -p "$set_output_dir" "$set_temp_dir"

    for file in "$set_dir"/*.png; do
        [[ -f "$file" ]] || continue

        filename=$(basename "$file" .png)
        echo "Converting: $set_name/$filename.png"

        # Flatten transparent padding onto white before tracing dark glyphs.
        magick "$file" \
            -background white \
            -alpha remove \
            -alpha off \
            -colorspace Gray \
            -threshold 90% \
            "$set_temp_dir/$filename.png"

        # Trace the resulting letter silhouette.
        vtracer "$set_temp_dir/$filename.png" "$set_output_dir/$filename.svg" \
            --preset bw \
            --mode polygon \
            --filter-speckle 2 \
            --path-precision 3

        converted=$((converted + 1))
    done
done

if [[ "$converted" -eq 0 ]]; then
    echo "No PNG files found in character-set folders under $INPUT_DIR" >&2
    exit 1
fi

echo "Converted $converted PNG files to SVG."
build_command=(
    python3 "$SCRIPT_DIR/build_font.py"
    --name "$FONT_NAME"
    --input "$OUTPUT_DIR"
    --output "$FONT_OUTPUT"
    --sets "${selected_sets[@]}"
)
if [[ ${#build_args[@]} -gt 0 ]]; then
    build_command+=("${build_args[@]}")
fi
"${build_command[@]}"
