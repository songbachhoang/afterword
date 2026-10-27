#!/usr/bin/env bash
# Runs the real KOReader (macOS build) without a window, plays a scripted game through the
# chess screen, and saves a screenshot after each step to local/shots/.
#
# Screen size: half a Libra 2 (632x840 at 150 dpi), which keeps its proportions.
# Needs KOReader.app; set KOREADER_APP, or put it at local/KOReader.app. macOS builds:
# https://github.com/koreader/koreader/releases (the "ota" release has nightly macOS builds).
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(pwd)
app=${KOREADER_APP:-$root/local/KOReader.app}
if [ ! -x "$app/Contents/MacOS/koreader" ]; then
    echo "KOReader.app not found at $app. Download a macOS build and set KOREADER_APP."
    exit 1
fi

home=$root/local/kohome
shots=$root/local/shots
rm -rf "$shots" "$home/settings/carta.lua"
mkdir -p "$home/plugins" "$shots"
ln -sfn "$root/plugins/carta.koplugin" "$home/plugins/carta.koplugin"

cd "$app/Contents/MacOS"
KO_HOME="$home" CARTA_AUTOTEST="$shots" \
EMULATE_READER_W=632 EMULATE_READER_H=840 EMULATE_READER_DPI=150 \
SDL_VIDEO_DRIVER=offscreen ./koreader > "$shots/koreader.log" 2>&1 &
pid=$!
for _ in $(seq 1 120); do
    sleep 1
    kill -0 $pid 2>/dev/null || break
done
kill $pid 2>/dev/null || true

if grep -q " ERROR" "$shots/koreader.log"; then
    grep " ERROR" "$shots/koreader.log"
    exit 1
fi
cat "$shots/log.txt"
echo "Screenshots in $shots"
