#!/usr/bin/env bash
# Builds the README hero image (docs/images/hero.png) and GitHub's social preview
# (docs/images/social.png) from self-test screenshots. Run scripts/screenshots.sh first.
# Needs ImageMagick; fonts come from the local KOReader for macOS (local/KOReader.app).
set -euo pipefail
cd "$(dirname "$0")/.."
shots=local/shots-all
fonts=local/KOReader.app/Contents/koreader/fonts/noto
serif=$fonts/NotoSerif-Bold.ttf
sans=$fonts/NotoSans-Regular.ttf
paper='#f4f1ea'
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Screenshots are numbered in run order, so they're found by name: NN-$1.png (or $1.png).
pick() {
    local f
    f=$(ls "$shots" | grep -E "^([0-9]+-)?$1\.png$" | tail -1)
    [ -n "$f" ] && f=$shots/$f
    [ -n "$f" ] || { echo "no screenshot *$1.png in $shots: run scripts/screenshots.sh" >&2; exit 1; }
    echo "$f"
}
# Each screenshot on a white card with a thin dark frame, like the device's screen.
card() { magick "$(pick "$1")" -resize "$2" -bordercolor '#222' -border 2 "$work/$1.png"; }

# README hero: two rows of four screens under the title.
apps=(store planner-now calendar-week today-image-now
      chess-reply sudoku-pencil caro-win-zoomed phone-setup)
for a in "${apps[@]}"; do card "$a" 356x; done
magick montage $(for a in "${apps[@]}"; do echo "$work/$a.png"; done) -tile 4x2 -geometry +18+18 \
    -background "$paper" "$work/grid.png"
magick -size 1600x230 xc:"$paper" \
    -font "$serif" -pointsize 76 -fill '#1b1813' -gravity north -annotate +0+34 'Afterword' \
    -font "$sans" -pointsize 34 -fill '#1b1813' -annotate +0+138 'The apps your Kobo left out.' \
    -pointsize 22 -fill '#5a5347' -annotate +0+190 \
    'Twelve apps for e-ink: a reading planner, a family calendar, chess, sudoku, party games. Pick them in a store, set them up from your phone.' \
    "$work/head.png"
magick "$work/head.png" \( "$work/grid.png" -gravity center -background "$paper" -extent 1600x \) \
    -append +repage -bordercolor "$paper" -border 0x24 -depth 8 docs/images/hero.png

# Social preview (1280x640): four apps beside the title.
four=(store calendar-week chess-reply today-image-now)
for a in "${four[@]}"; do card "$a" 196x; done
magick montage $(for a in "${four[@]}"; do echo "$work/$a.png"; done) -tile 2x2 -geometry +12+12 \
    -background "$paper" "$work/four.png"
magick -size 1280x640 xc:"$paper" \
    -font "$serif" -pointsize 96 -fill '#1b1813' -gravity west -annotate +70-120 'Afterword' \
    -font "$sans" -pointsize 40 -annotate +72-10 'The apps your Kobo' -annotate +72+42 'left out.' \
    -pointsize 24 -fill '#5a5347' -annotate +72+130 'Twelve apps · a store · phone setup' \
    -annotate +72+166 'planner · calendar · chess · for KOReader' \
    \( "$work/four.png" \) -gravity east -geometry +60+0 -composite -depth 8 docs/images/social.png
magick identify docs/images/hero.png docs/images/social.png
