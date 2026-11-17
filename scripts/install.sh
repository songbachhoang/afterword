#!/usr/bin/env bash
# Copies the plugin onto a Kobo that already runs KOReader, then checks every file arrived.
#
#   scripts/install.sh            Kobo connected over USB (macOS or Linux)
#   scripts/install.sh <kobo-ip>  over Wi-Fi, with KOReader's SSH server on (port 2222)
#
# Finder can silently skip files when copying many of them to a Kobo, so this script
# compares every file afterwards instead of trusting the copy. The development folder
# (afterword/dev) is never installed.
set -euo pipefail
cd "$(dirname "$0")/.."
PLUGIN=plugins/afterword.koplugin
NAME=$(basename "$PLUGIN")
# Afterword was called Carta until v1.0.0. Its old folder is removed so KOReader doesn't load
# both; saved games and settings move over by themselves on first start.
OLD_NAME=carta.koplugin

if [ $# -ge 1 ]; then
    host=$1
    # AFTERWORD_SSH and KOBO_PLUGINS exist for tests/install_wifi.sh, which fakes the Kobo.
    plugins=${KOBO_PLUGINS:-/mnt/onboard/.adds/koreader/plugins}
    work=$(mktemp -d)
    # One SSH connection for every step, so a password is asked for at most once.
    ssh_opts=(-p 2222 -o ConnectTimeout=10 -o ControlMaster=auto -o ControlPath="$work/ssh" -o ControlPersist=60)
    kobo() { ${AFTERWORD_SSH:-ssh} "${ssh_opts[@]}" "root@$host" "$@"; }
    trap '${AFTERWORD_SSH:-ssh} "${ssh_opts[@]}" -O exit "root@$host" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

    rsync -r --exclude 'afterword/dev/' --exclude '._*' --exclude '.DS_Store' "$PLUGIN/" "$work/stage/"
    echo "Copying $NAME to $host over Wi-Fi..."
    if ! kobo "test -d '$plugins'"; then
        echo "Can't reach $plugins on $host. On the Kobo: KOReader → Settings → Network →"
        echo "SSH server → Start, and check the address. See docs/kobo-setup.md."
        exit 1
    fi
    # Copy into a side folder first: the installed version stays untouched until the copy
    # is proven complete. KOReader only loads folders ending in .koplugin.
    kobo "rm -rf '$plugins/$NAME.new' && mkdir '$plugins/$NAME.new'"
    tar -C "$work/stage" -cf - . | kobo "tar -xf - -C '$plugins/$NAME.new'"

    # Read the copy back and compare it with what was sent, file by file.
    mkdir "$work/check"
    kobo "tar -C '$plugins/$NAME.new' -cf - ." | tar -xf - -C "$work/check"
    if ! diff -r "$work/stage" "$work/check" >"$work/diff"; then
        sed 's/^/  /' "$work/diff" | head -20
        kobo "rm -rf '$plugins/$NAME.new'"
        echo "The copy on the Kobo doesn't match. The installed version was left as it was;"
        echo "run this again."
        exit 1
    fi
    count=$(find "$work/stage" -type f | wc -l | tr -d ' ')

    # Swap in the new folder. This also removes files that no longer exist in the repo.
    kobo "cd '$plugins' && rm -rf '$NAME.old' && if [ -d '$NAME' ]; then mv '$NAME' '$NAME.old'; fi \
        && mv '$NAME.new' '$NAME' && rm -rf '$NAME.old' '$OLD_NAME' && sync"
    echo "All $count files verified. Restart KOReader to load them (menu → Exit → Restart KOReader)."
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

if [ -d "$dest/$OLD_NAME" ]; then
    echo "Removing the old $OLD_NAME (Afterword was called Carta)..."
    rm -rf "${dest:?}/$OLD_NAME"
fi
echo "Copying $NAME to $dest..."
rsync -rc --delete --exclude 'afterword/dev/' --exclude '._*' --exclude '.DS_Store' "$PLUGIN/" "$dest/$NAME/"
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
done < <(find "$PLUGIN" -type f ! -path '*/afterword/dev/*' ! -name '._*' ! -name '.DS_Store' -print0)
if [ $bad -ne 0 ]; then
    echo "Some files did not copy correctly. Run the script again."
    exit 1
fi

# NickelMenu shortcuts (device/nm/*) let a Kobo home-screen entry open straight into Afterword.
# Only installed when NickelMenu is already on the Kobo (.adds/nm exists); only our own files
# are written, never anyone else's config.
if [ -d device/nm ] && [ -d "$kobo/.adds/nm" ]; then
    for f in device/nm/*; do
        [ -f "$f" ] || continue
        cp "$f" "$kobo/.adds/nm/$(basename "$f")"
    done
    sync
    echo "NickelMenu shortcut installed (Afterword on the home-screen menu)."
fi
echo "All $count files verified. Eject the Kobo, then restart KOReader."
