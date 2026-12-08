#!/usr/bin/env bash
# Installs Afterword on a Kobo plugged into this Linux computer. Run it from a terminal:
#   bash install-afterword-linux.sh
# (or double-click it, if your file manager offers "Run").
#
# What it does, in this order, stopping at the first problem:
# 1. If KOReader is missing, copies it from kobo-files/koreader (firmware 4.x only).
# 2. Copies the afterword.koplugin folder next to this file into KOReader's plugins folder.
# 3. If NickelMenu is missing, puts its KoboRoot.tgz in .kobo/ (firmware 4.x only); the Kobo
#    installs it after the eject. NickelMenu last, so its menu never points at a KOReader
#    that failed to copy.
# 4. Adds the KOReader and Afterword entries to the home-screen menu (More), keeps KOReader's
#    files out of the Kobo library, and ejects the Kobo.
# Every copy goes to a side folder first and is compared file by file before it's used.
# KOReader and NickelMenu are left alone when they're already there.
#
# AFTERWORD_KOBO=<folder> skips finding and ejecting the Kobo and installs into that folder
# instead. tests/install_installer.sh uses it to install into fake Kobos.
cd "$(dirname "$0")" || exit 1
PLUGIN=afterword.koplugin
FILES=kobo-files
KOREADER_HELP=https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices
# The same line docs/kobo-setup.md describes: Kobo's own library skips hidden folders, so it
# stops listing KOReader's icons and licences as books.
EXCLUDE='ExcludeSyncFolders=(\\.(?!kobo|adobe).+|([^.][^/]*/)+\\..+)'
# The same entries as docs/kobo-setup.md and device/nm/afterword.
KOREADER_ENTRY='menu_item :main :KOReader :cmd_spawn :quiet :exec /mnt/onboard/.adds/koreader/koreader.sh'
AFTERWORD_ENTRY='menu_item :main :Afterword :cmd_spawn :quiet :exec env AFTERWORD_OPEN=1 /mnt/onboard/.adds/koreader/koreader.sh'

stop() { echo; printf '%s\n' "$@"; exit 1; }
tree_files() { (cd "$1" && find . -type f ! -name '.DS_Store' ! -name '._*' -print0); }
# copy_verified <folder> <new folder>: copies every file, then compares each one, because
# copies to a Kobo can skip files without any error (docs/kobo-setup.md). Sets $count.
copy_verified() {
    rm -rf "$2" && mkdir -p "$2" || return 1
    tree_files "$1" | while IFS= read -r -d '' f; do
        mkdir -p "$2/${f%/*}" && cat "$1/$f" >"$2/$f" || exit 1
    done || return 1
    sync
    count=0
    local bad=0
    while IFS= read -r -d '' f; do
        count=$((count + 1))
        cmp -s "$1/$f" "$2/$f" || { echo "  Didn't copy correctly: ${f#./}"; bad=1; }
    done < <(tree_files "$1")
    [ $bad -eq 0 ] && [ "$(find "$2" -type f | wc -l | tr -d ' ')" -eq "$count" ]
}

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

ls "$kobo" >/dev/null 2>&1 || stop "Couldn't open the Kobo at $kobo. Unplug it, plug it back in, tap Connect," \
    "then run this file again."

# KOReader and NickelMenu need Kobo firmware 4.x. Check once, before anything is changed.
need_koreader=0; [ -d "$kobo/.adds/koreader" ] || need_koreader=1
need_nm=0; [ -d "$kobo/.adds/nm" ] || need_nm=1
if [ $need_koreader -eq 1 ] || [ $need_nm -eq 1 ]; then
    [ -f "$FILES/KoboRoot.tgz" ] && [ -f "$FILES/koreader/koreader.sh" ] || stop "The $FILES folder isn't next to this file." \
        "Unzip the whole Afterword-for-Kobo.zip first, then run this file from the unzipped folder."
    firmware=$(head -n 1 "$kobo/.kobo/version" 2>/dev/null | cut -d, -f3 | tr -d '\r ')
    case $firmware in
        4.*) ;;
        *)
            if [ -n "$firmware" ]; then about="This Kobo runs firmware $firmware."
            else about="Couldn't read which firmware this Kobo runs."; fi
            [ $need_koreader -eq 1 ] && stop "$about" \
                "Afterword opens from the Kobo's home screen through NickelMenu, which only works on" \
                "Kobo firmware 4.x so far, so nothing was changed. KOReader's own guide covers other" \
                "ways to set up this Kobo: $KOREADER_HELP" \
                "Once KOReader is on the Kobo, run this file again to add Afterword."
            echo "$about NickelMenu, the home-screen launcher, only works on firmware 4.x so far,"
            echo "so it was skipped. Open Afterword from KOReader instead."
            need_nm=0 ;;
    esac
fi

if [ $need_koreader -eq 1 ]; then
    version=$(head -n 1 "$FILES/koreader/git-rev" 2>/dev/null)
    bytes=$(find "$FILES/koreader" -type f -exec cat {} + | wc -c | tr -d ' ')
    files=$(find "$FILES/koreader" -type f | wc -l | tr -d ' ')
    need=$((bytes / 1048576 + files / 32 + 10))  # contents, plus up to 32 KB of slack per file
    free=$(df -Pk "$kobo" | awk 'NR == 2 { print int($4 / 1024) }')
    [ "$free" -ge "$need" ] || stop "KOReader needs about $need MB free on the Kobo, but it only has $free MB." \
        "Remove a few books from the Kobo to make room, then run this file again."
    echo "Copying KOReader $version to the Kobo (about $files files, this takes a minute)..."
    if ! copy_verified "$FILES/koreader" "$kobo/.adds/koreader.new"; then
        rm -rf "$kobo/.adds/koreader.new"
        stop "KOReader didn't copy correctly, so it wasn't installed and nothing else was changed." \
            "Unplug the Kobo, plug it back in, tap Connect, then run this file again."
    fi
    mv "$kobo/.adds/koreader.new" "$kobo/.adds/koreader" || stop "Couldn't finish installing KOReader. Double-click this file again."
    echo "Installed KOReader $version. All $count files verified."
fi

# The Afterword already on the Kobo stays usable until the new copy is proven complete.
dest=$kobo/.adds/koreader/plugins
echo "Copying Afterword to the Kobo..."
if ! copy_verified "$PLUGIN" "$dest/$PLUGIN.new"; then
    rm -rf "$dest/$PLUGIN.new"
    stop "Some Afterword files didn't copy correctly, so Afterword wasn't changed." \
        "Unplug the Kobo, plug it back in, tap Connect, then run this file again."
fi
# Removing the old folder first means files from an older version don't linger. Afterword was
# called Carta before v1.0.0; that old folder goes too.
rm -rf "${dest:?}/$PLUGIN" "${dest:?}/carta.koplugin" && mv "$dest/$PLUGIN.new" "$dest/$PLUGIN" \
    || stop "Couldn't finish replacing the old Afterword. Double-click this file again."
echo "All $count files verified."

nm_added=0
root=$kobo/.kobo/KoboRoot.tgz
if [ $need_nm -eq 1 ]; then
    # A KoboRoot.tgz that's already there is a Kobo update waiting to install: don't replace it.
    [ ! -f "$root" ] || cmp -s "$FILES/KoboRoot.tgz" "$root" || stop "The Kobo has an update waiting to install." \
        "Unplug it, let it finish and restart, then plug it back in and run this file again."
    cat "$FILES/KoboRoot.tgz" >"$root" && sync && cmp -s "$FILES/KoboRoot.tgz" "$root" || {
        rm -f "$root"
        stop "NickelMenu didn't copy correctly. Unplug the Kobo, plug it back in, tap Connect, then" \
            "run this file again."
    }
    mkdir -p "$kobo/.adds/nm" && nm_added=1
    echo "NickelMenu will install when you unplug: the Kobo restarts once by itself."
fi

# Run again before unplugging: NickelMenu is still waiting to install.
cmp -s "$FILES/KoboRoot.tgz" "$root" 2>/dev/null && nm_added=1
has_nm=0
if [ -d "$kobo/.adds/nm" ]; then
    has_nm=1
    # Add a KOReader entry only if no other NickelMenu file already opens KOReader.
    if ! grep -ls 'koreader/koreader.sh' "$kobo/.adds/nm"/* 2>/dev/null | grep -qv '/afterword$'; then
        printf '%s\n' "$KOREADER_ENTRY" >"$kobo/.adds/nm/koreader"
    fi
    printf '%s\n' "# NickelMenu entry: open KOReader straight into the Afterword hub." "$AFTERWORD_ENTRY" \
        >"$kobo/.adds/nm/afterword" && echo "Added Afterword to the Kobo's home-screen menu (More)."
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
if [ $nm_added -eq 1 ]; then
    echo "Done. Unplug the Kobo. It shows an update screen and restarts once (about a minute)."
    echo "Then tap More at the bottom right of the home screen and choose Afterword."
    echo "(Inside KOReader, it's also under Tools → More tools → Afterword.)"
elif [ $has_nm -eq 1 ]; then
    echo "Done. Unplug the Kobo, tap More at the bottom right of the home screen, and choose Afterword."
    echo "(Inside KOReader, it's also under Tools → More tools → Afterword.)"
else
    echo "Done. Unplug the Kobo, open KOReader, then Tools → More tools → Afterword."
fi
