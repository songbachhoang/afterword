#!/usr/bin/env bash
# Copies one screenshot per app into the plugin (afterword/shots/<app>.png) for the store's
# app pages, as small grayscale PNGs. Run scripts/screenshots.sh (every suite) first; the
# pictures come from local/shots-all/, found by name since the numbers follow the run order.
set -euo pipefail
cd "$(dirname "$0")/.."
out=plugins/afterword.koplugin/afterword/shots
mkdir -p "$out"
gray=/System/Library/ColorSync/Profiles/Generic\ Gray\ Profile.icc
missing=0
shots=local/shots-all
while read -r app name; do
    src=$(ls "$shots" 2>/dev/null | grep -E "^([0-9]+-)?$name\.png$" | tail -1 || true)
    if [ -z "$src" ]; then
        echo "missing: $app ($name.png; run scripts/screenshots.sh)"
        missing=1
        continue
    fi
    src=$shots/$src
    sips -s format png -m "$gray" -Z 840 "$src" --out "$out/$app.png" >/dev/null
    echo "$app: $src ($(($(stat -f %z "$out/$app.png") / 1024)) KB)"
done <<'LIST'
planner planner-now
chess chess-reply
sudoku sudoku-pencil
xiangqi xiangqi-lesson-horse
caro caro-win-zoomed
othello othello-hard-midgame
holdem holdem-flop
headsup headsup-word
guess guess-clue
calendar calendar-week
top3 top3-one-done
today today-image-now
LIST
exit $missing
