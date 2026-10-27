#!/usr/bin/env bash
# Copies the plugin onto a Kobo that already runs KOReader, then checks every file arrived.
#
#   scripts/install.sh            Kobo connected over USB (macOS or Linux)
#   scripts/install.sh <kobo-ip>  over Wi-Fi, with KOReader's SSH server on (port 2222)
#
# Finder can silently skip files when copying many of them to a Kobo, so this script
# compares every file afterwards instead of trusting the copy. The development folder
# (carta/dev) is never installed.
set -euo pipefail
cd "$(dirname "$0")/.."
PLUGIN=plugins/carta.koplugin
NAME=$(basename "$PLUGIN")

if [ $# -ge 1 ]; then
    host=$1
    stage=$(mktemp -d)
    rsync -r --exclude 'carta/dev/' --exclude '._*' --exclude '.DS_Store' "$PLUGIN" "$stage/"
    echo "Copying $NAME to $host over SSH..."
    # -O uses the classic scp protocol, which works with every dropbear setup.
    scp -O -P 2222 -r "$stage/$NAME" "root@$host:/mnt/onboard/.adds/koreader/plugins/" \
        || scp -P 2222 -r "$stage/$NAME" "root@$host:/mnt/onboard/.adds/koreader/plugins/"
    rm -rf "$stage"
    echo "Done. Restart KOReader to load it."
    exit 0
fi

kobo=""
for candidate in /Volumes/KOBOeReader /media/*/KOBOeReader /run/media/*/KOBOeReader; do
    [ -d "$candidate/.adds" ] && kobo=$candidate && break
done
if [ -z "$kobo" ]; then
    echo "No Kobo found. Connect it over USB, tap Connect on the Kobo, and run this again."
    exit 1
fi
dest="$kobo/.adds/koreader/plugins"
if [ ! -d "$dest" ]; then
    echo "KOReader is not installed on this Kobo ($dest is missing). See docs/kobo-setup.md."
    exit 1
fi

echo "Copying $NAME to $dest..."
rsync -rc --delete --exclude 'carta/dev/' --exclude '._*' --exclude '.DS_Store' "$PLUGIN/" "$dest/$NAME/"
sync

bad=0
count=0
while IFS= read -r -d '' f; do
    rel=${f#"$PLUGIN/"}
    count=$((count + 1))
    if ! cmp -s "$f" "$dest/$NAME/$rel"; then
        echo "MISMATCH: $rel"
        bad=1
    fi
done < <(find "$PLUGIN" -type f ! -path '*/carta/dev/*' ! -name '._*' ! -name '.DS_Store' -print0)
if [ $bad -ne 0 ]; then
    echo "Some files did not copy correctly. Run the script again."
    exit 1
fi
echo "All $count files verified. Eject the Kobo, then restart KOReader."
