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

# Each screenshot on a white card with a thin dark frame, like the device's screen.
card() { magick "$shots/$1" -resize "$2" -bordercolor '#222' -border 2 "$work/$(basename "$1")"; }

# README hero: two rows of four apps under the title.
apps=(05-planner-now 12-chess-reply 16-sudoku-pencil 31-xiangqi-lesson-horse
      58-holdem-flop 63-headsup-word-en 40-caro-middle 49-othello-reply)
for a in "${apps[@]}"; do card "$a.png" 356x; done
magick montage $(for a in "${apps[@]}"; do echo "$work/$a.png"; done) -tile 4x2 -geometry +18+18 \
    -background "$paper" "$work/grid.png"
magick -size 1600x230 xc:"$paper" \
    -font "$serif" -pointsize 76 -fill '#1b1813' -gravity north -annotate +0+34 'Afterword' \
    -font "$sans" -pointsize 34 -fill '#1b1813' -annotate +0+138 'The apps your Kobo left out.' \
    -pointsize 22 -fill '#5a5347' -annotate +0+190 \
    'A reading planner with a Dropbox inbox, a 2,200 Elo chess engine, cờ tướng, sudoku and party games. Made for e-ink, inside KOReader.' \
    "$work/head.png"
magick "$work/head.png" \( "$work/grid.png" -gravity center -background "$paper" -extent 1600x \) \
    -append +repage -bordercolor "$paper" -border 0x24 -depth 8 docs/images/hero.png

# Social preview (1280x640): four apps beside the title.
four=(05-planner-now 12-chess-reply 31-xiangqi-lesson-horse 16-sudoku-pencil)
for a in "${four[@]}"; do card "$a.png" 196x; done
magick montage $(for a in "${four[@]}"; do echo "$work/$a.png"; done) -tile 2x2 -geometry +12+12 \
    -background "$paper" "$work/four.png"
magick -size 1280x640 xc:"$paper" \
    -font "$serif" -pointsize 96 -fill '#1b1813' -gravity west -annotate +70-120 'Afterword' \
    -font "$sans" -pointsize 40 -annotate +72-10 'The apps your Kobo' -annotate +72+42 'left out.' \
    -pointsize 24 -fill '#5a5347' -annotate +72+130 'Planner · Dropbox inbox · chess · cờ tướng' \
    -annotate +72+166 'sudoku · party games · for KOReader' \
    \( "$work/four.png" \) -gravity east -geometry +60+0 -composite -depth 8 docs/images/social.png
magick identify docs/images/hero.png docs/images/social.png
