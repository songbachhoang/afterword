#!/usr/bin/env bash
# Builds the two release files, without the development folder (afterword/dev):
#   dist/afterword.koplugin.zip  the plugin alone; KOReader's AppStore plugin installs from it.
#   dist/Afterword-for-Kobo.zip  a folder "Afterword for Kobo" with the plugin, the double-click
#                                installers from installer/, and kobo-files/: KOReader and
#                                NickelMenu, so the installers can set up a stock Kobo.
# KOReader and NickelMenu are downloaded from the releases pinned in installer/vendor.txt, into
# local/vendor/ when it exists (else a temporary folder), and every download is checked against
# its sha256.
# DIST=<folder> builds into another folder instead. AFTERWORD_KOBO_FILES=<folder> uses a ready
# kobo-files folder instead of downloading. tests/install_installer.sh uses both.
set -euo pipefail
cd "$(dirname "$0")/.."
dist=${DIST:-dist}
rm -rf "$dist" && mkdir -p "$dist"
dist=$(cd "$dist" && pwd)
(cd plugins && zip -qr "$dist/afterword.koplugin.zip" afterword.koplugin \
    -x 'afterword.koplugin/afterword/dev/*' -x '*/.DS_Store' -x '*/._*')

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cache=local/vendor
if [ ! -d "$cache" ]; then cache=$stage/vendor; mkdir "$cache"; fi

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
# vendor <name>: downloads the file installer/vendor.txt pins under that name, unless the cache
# already holds the right one, and checks it. Sets $version, $sum, $url and $path.
vendor() {
    read -r _ version file sum url < <(awk -v n="$1" '$1 == n' installer/vendor.txt)
    path=$cache/$file
    if [ ! -f "$path" ] || [ "$(sha256 "$path")" != "$sum" ]; then
        echo "Downloading $1 $version from $url"
        curl -fsSL --retry 3 -o "$path" "$url"
    fi
    if [ "$(sha256 "$path")" != "$sum" ]; then
        rm -f "$path"
        echo "CHECKSUM MISMATCH: $1 $version from $url" >&2
        echo "  expected sha256 $sum, got something else. Nothing was packaged." >&2
        exit 1
    fi
    echo "$1 $version: sha256 verified"
}

# The installer zip reuses the plugin zip's contents, so both always hold the same files.
# zip records each file's mode, so the installers stay double-clickable after unzipping.
top="$stage/Afterword for Kobo"
mkdir "$top"
unzip -q "$dist/afterword.koplugin.zip" -d "$top"
cp -p "installer/Install Afterword.command" installer/install-afterword-linux.sh \
    "installer/Install Afterword.bat" installer/install-afterword.ps1 "installer/READ ME FIRST.txt" "$top/"
kobo_files="$top/kobo-files"
if [ -n "${AFTERWORD_KOBO_FILES:-}" ]; then
    cp -Rp "$AFTERWORD_KOBO_FILES" "$kobo_files"
else
    mkdir "$kobo_files"
    vendor koreader
    koreader_version=$version koreader_sum=$sum
    unzip -q "$path" 'koreader/*' -d "$kobo_files"
    [ "$(head -n 1 "$kobo_files/koreader/git-rev")" = "$koreader_version" ] \
        || { echo "The KOReader zip isn't version $koreader_version (see koreader/git-rev)." >&2; exit 1; }
    vendor nickelmenu
    nickelmenu_version=$version nickelmenu_sum=$sum
    cp "$path" "$kobo_files/KoboRoot.tgz"
    vendor nickelmenu-license
    cat >"$kobo_files/THIRD-PARTY.txt" <<EOF
Afterword for Kobo includes two programs by other people, unchanged, so that the installer can
set up a Kobo that doesn't have them yet.

KOReader $koreader_version
  The reading app Afterword runs inside. Licence: GNU Affero General Public License v3.0
  (AGPL-3.0); the full text is in koreader/COPYING.
  Source code of this exact version: https://github.com/koreader/koreader/tree/$koreader_version
  Release: https://github.com/koreader/koreader/releases/tag/$koreader_version
  Packaged from koreader-kobo-$koreader_version.zip, sha256 $koreader_sum

NickelMenu $nickelmenu_version, by Patrick Gaskin
  Adds the KOReader and Afterword entries to the Kobo home screen's More menu.
  Licence: MIT (below).
  Source code of this exact version: https://github.com/pgaskin/NickelMenu/tree/$nickelmenu_version
  Release: https://github.com/pgaskin/NickelMenu/releases/tag/$nickelmenu_version
  KoboRoot.tgz, sha256 $nickelmenu_sum

---- NickelMenu licence ----

EOF
    cat "$path" >>"$kobo_files/THIRD-PARTY.txt"
fi
(cd "$stage" && zip -qr "$dist/Afterword-for-Kobo.zip" "Afterword for Kobo" -x '*/.DS_Store' -x '*/._*')

unzip -l "$dist/afterword.koplugin.zip"
unzip -l "$dist/Afterword-for-Kobo.zip" | grep -v '/kobo-files/koreader/.'
echo "Afterword-for-Kobo.zip: $(unzip -l "$dist/Afterword-for-Kobo.zip" | grep -c '/kobo-files/koreader/.*[^/]$') KOReader files (not listed)," \
    "$(du -h "$dist/Afterword-for-Kobo.zip" | cut -f1)"
