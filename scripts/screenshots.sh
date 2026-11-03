#!/usr/bin/env bash
# Runs the real KOReader (macOS build) without a window, plays the self-test suites in
# plugins/afterword.koplugin/afterword/dev/suites/, and saves a screenshot after each step.
#
#   scripts/screenshots.sh                 every suite; output in local/shots-all/
#   scripts/screenshots.sh sudoku          one suite;   output in local/shots-sudoku/
#   scripts/screenshots.sh hub,chess       several;     output in local/shots-hub-chess/
#
# Each run gets its own folders, so several runs can go at once.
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

suites=${1:-}
name=${suites:-all}
name=${name//,/-}
home=$root/local/kohome-$name
shots=$root/local/shots-$name
# A fresh KOReader home every run, so no setting from an earlier run (such as a stale
# plugin path) can leak in.
rm -rf "$shots" "$home"
mkdir -p "$home/plugins" "$shots"
ln -sfn "$root/plugins/afterword.koplugin" "$home/plugins/afterword.koplugin"

# A fake Dropbox for the planner's inbox (tools/mock_dropbox.py).
python3 "$root/tools/mock_dropbox.py" --port-file "$shots/mock.port" &
mock_pid=$!
trap 'kill $mock_pid 2>/dev/null || true' EXIT
for _ in $(seq 1 50); do [ -s "$shots/mock.port" ] && break; sleep 0.1; done
export AFTERWORD_DROPBOX_MOCK="http://127.0.0.1:$(cat "$shots/mock.port")"

cd "$app/Contents/MacOS"
KO_HOME="$home" AFTERWORD_AUTOTEST="$shots" AFTERWORD_AUTOTEST_SUITES="$suites" \
EMULATE_READER_W=632 EMULATE_READER_H=840 EMULATE_READER_DPI=150 \
SDL_VIDEO_DRIVER=offscreen ./koreader > "$shots/koreader.log" 2>&1 &
pid=$!
for _ in $(seq 1 240); do
    sleep 1
    kill -0 $pid 2>/dev/null || break
done
kill $pid 2>/dev/null || true

if grep -E " ERROR|failed to run lua chunk|stack traceback" "$shots/koreader.log"; then
    echo "KOReader reported an error (full log: $shots/koreader.log)"
    exit 1
fi
cat "$shots/log.txt"
if ! grep -q "^done$" "$shots/log.txt" || grep -q "failed:\|: FAILED" "$shots/log.txt"; then
    echo "The self-test did not finish cleanly."
    exit 1
fi
echo "Screenshots in $shots"
