#!/usr/bin/env bash
# Installs Afterword on a Kobo plugged into this Linux computer. Run it from a terminal:
#   bash install-afterword-linux.sh
# (or double-click it, if your file manager offers "Run").
#
# It copies the afterword.koplugin folder that sits next to this file into KOReader's plugins
# folder on the Kobo, checks every file arrived intact, adds an Afterword entry to the Kobo's
# home-screen menu when NickelMenu is installed, keeps KOReader's files out of the Kobo
# library, and ejects the Kobo. Nothing else on the Kobo is touched.
#
# AFTERWORD_KOBO=<folder> skips finding and ejecting the Kobo and installs into that folder
# instead. tests/install_installer.sh uses it to install into a fake Kobo.
cd "$(dirname "$0")" || exit 1
PLUGIN=afterword.koplugin
KOREADER_HELP=https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices
# The same line docs/kobo-setup.md describes: Kobo's own library skips hidden folders, so it
# stops listing KOReader's icons and licences as books.
EXCLUDE='ExcludeSyncFolders=(\\.(?!kobo|adobe).+|([^.][^/]*/)+\\..+)'
# The same entry as device/nm/afterword: opens KOReader straight into Afterword.
SHORTCUT='menu_item :main :Afterword :cmd_spawn :quiet :exec env AFTERWORD_OPEN=1 /mnt/onboard/.adds/koreader/koreader.sh'

stop() { echo; printf '%s\n' "$@"; exit 1; }
plugin_files() { (cd "$PLUGIN" && find . -type f ! -name '.DS_Store' ! -name '._*' -print0); }

[ -f "$PLUGIN/main.lua" ] || stop "The $PLUGIN folder isn't next to this file." \
    "Unzip the whole Afterword-for-Kobo.zip first, then run this file from the unzipped folder."

kobo=${AFTERWORD_KOBO:-}
me=${USER:-$(id -un)}
while [ -z "$kobo" ]; do
    kobos=()
    for v in "/media/$me"/* "/run/media/$me"/*; do
        if [ "$(basename "$v")" = KOBOeReader ] || [ -d "$v/.kobo" ]; then kobos+=("$v"); fi
    done
    if [ ${#kobos[@]} -eq 1 ]; then
        kobo=${kobos[0]}
    elif [ ${#kobos[@]} -gt 1 ]; then
        echo "More than one Kobo is plugged in. Which one should get Afterword?"
        PS3="Type its number and press Enter: "
        select kobo in "${kobos[@]}"; do [ -n "$kobo" ] && break; done
        [ -n "$kobo" ] || exit 1
    else
        echo "No Kobo found. Plug the Kobo into this computer with its USB cable, then tap Connect"
        echo "on the Kobo's screen. Open KOBOeReader in your file manager so it's mounted, then"
        echo "press Enter here to try again."
        read -r || exit 1
    fi
done
echo "Installing Afterword on $kobo"

[ -d "$kobo/.adds/koreader" ] || stop "KOReader isn't installed on this Kobo yet, and Afterword runs inside KOReader." \
    "Install KOReader first, following $KOREADER_HELP" \
    "then run this file again."

# Copy into a side folder first, so the Afterword already on the Kobo stays usable until the
# new copy is proven complete. cat copies only the contents, so macOS adds no ._ files.
dest=$kobo/.adds/koreader/plugins
new=$dest/$PLUGIN.new
echo "Copying Afterword to the Kobo..."
mkdir -p "$dest" && rm -rf "$new" && mkdir "$new" && plugin_files | while IFS= read -r -d '' f; do
    mkdir -p "$new/$(dirname "$f")" && cat "$PLUGIN/$f" >"$new/$f" || exit 1
done || stop "Copying stopped partway. Check the Kobo is still plugged in and has free space," \
    "then run this file again."
sync

# Copies to a Kobo can skip files without any error (docs/kobo-setup.md), so compare every file.
count=0
bad=0
while IFS= read -r -d '' f; do
    count=$((count + 1))
    cmp -s "$PLUGIN/$f" "$new/$f" || { echo "  Didn't copy correctly: ${f#./}"; bad=1; }
done < <(plugin_files)
[ "$(find "$new" -type f | wc -l | tr -d ' ')" -eq "$count" ] || bad=1
if [ $bad -ne 0 ]; then
    rm -rf "$new"
    stop "Some files didn't copy correctly, so nothing was changed on the Kobo." \
        "Unplug the Kobo, plug it back in, tap Connect, then run this file again."
fi

# Swap in the new copy. Removing the old folder first means files from an older version don't
# linger. Afterword was called Carta before v1.0.0; that old folder goes too.
rm -rf "${dest:?}/$PLUGIN" "${dest:?}/carta.koplugin" && mv "$new" "$dest/$PLUGIN" \
    || stop "Couldn't finish replacing the old Afterword. Double-click this file again."
echo "All $count files verified."

if [ -d "$kobo/.adds/nm" ]; then
    printf '%s\n' "# NickelMenu entry: open KOReader straight into the Afterword hub." "$SHORTCUT" \
        >"$kobo/.adds/nm/afterword" && echo "Added Afterword to the Kobo's home-screen menu."
fi

# Add the line under [FeatureSettings] (or add that section), leaving every other byte as it was.
conf="$kobo/.kobo/Kobo/Kobo eReader.conf"
if [ -f "$conf" ] && ! grep -q '^ExcludeSyncFolders=' "$conf"; then
    n=$(grep -n -m1 '^\[FeatureSettings\]' "$conf" | cut -d: -f1)
    if [ -n "$n" ]; then
        { head -n "$n" "$conf"; printf '%s\n' "$EXCLUDE"; tail -n +"$((n + 1))" "$conf"; } >"$conf.new"
    else
        { cat "$conf"; [ -n "$(tail -c1 "$conf")" ] && echo; printf '\n[FeatureSettings]\n%s\n' "$EXCLUDE"; } >"$conf.new"
    fi
    mv "$conf.new" "$conf" && echo "Told the Kobo library to skip KOReader's files."
fi
sync

if [ -z "${AFTERWORD_KOBO:-}" ]; then
    dev=$(findmnt -n -o SOURCE --target "$kobo" 2>/dev/null)
    if [ -n "$dev" ] && udisksctl unmount -b "$dev" >/dev/null 2>&1; then
        udisksctl power-off -b "$dev" >/dev/null 2>&1
        echo "Ejected the Kobo."
    else
        echo "Couldn't eject the Kobo by itself. Eject KOBOeReader in your file manager before"
        echo "you unplug it."
    fi
fi
echo
echo "Done. Unplug the Kobo, open KOReader, then Afterword (home screen menu, or Tools → More tools → Afterword)."
