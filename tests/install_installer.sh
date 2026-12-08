#!/usr/bin/env bash
# Tests the double-click installers in dist/Afterword-for-Kobo.zip against fake Kobos (plain
# folders). Builds the zip, unzips it, and runs the macOS and Linux installers with
# AFTERWORD_KOBO=<folder>, which skips finding and ejecting a real Kobo. The Windows installer
# is only syntax-checked, and only when PowerShell (pwsh) is installed.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "install_installer: FAILED: $*"; exit 1; }

DIST="$tmp/dist" bash scripts/package.sh >/dev/null
unzip -q "$tmp/dist/Afterword-for-Kobo.zip" -d "$tmp/unzipped"
pkg="$tmp/unzipped/Afterword for Kobo"
for f in "Install Afterword.command" install-afterword-linux.sh "Install Afterword.bat" \
    install-afterword.ps1 "READ ME FIRST.txt"; do
    [ -f "$pkg/$f" ] || fail "$f is missing from the zip"
done
for f in "Install Afterword.command" install-afterword-linux.sh; do
    [ -x "$pkg/$f" ] || fail "$f isn't executable after unzipping"
    bash -n "$pkg/$f" || fail "$f has a syntax error"
done
diff -r -x dev -x .DS_Store plugins/afterword.koplugin "$pkg/afterword.koplugin" >/dev/null \
    || fail "the plugin in the zip differs from plugins/afterword.koplugin"
[ ! -e "$pkg/afterword.koplugin/afterword/dev" ] || fail "the dev folder is in the zip"
count=$(find "$pkg/afterword.koplugin" -type f | wc -l | tr -d ' ')
exclude=$(grep -o 'ExcludeSyncFolders=[^`]*' docs/kobo-setup.md)
shortcut=$(grep '^menu_item' device/nm/afterword)

# A Kobo with KOReader, NickelMenu, another plugin, and an older Afterword holding a file that
# the new version no longer has.
make_kobo() {
    mkdir -p "$1/.kobo/Kobo" "$1/.adds/koreader/plugins/afterword.koplugin" \
        "$1/.adds/koreader/plugins/other.koplugin" "$1/.adds/nm"
    printf '[ApplicationPreferences]\nSideloadedMode=true\n\n[FeatureSettings]\nFullBookPageNumbers=true\n\n[PowerOptions]\nAutoOffMinutes=60\n' \
        >"$1/.kobo/Kobo/Kobo eReader.conf"
    echo old >"$1/.adds/koreader/plugins/afterword.koplugin/main.lua"
    echo stale >"$1/.adds/koreader/plugins/afterword.koplugin/stale.lua"
    echo other >"$1/.adds/koreader/plugins/other.koplugin/main.lua"
    echo 'menu_item :main :KOReader :cmd_spawn :quiet :exec /mnt/onboard/.adds/koreader/koreader.sh' \
        >"$1/.adds/nm/koreader"
}

for installer in "Install Afterword.command" install-afterword-linux.sh; do
    kobo="$tmp/kobo $installer"
    make_kobo "$kobo"
    conf="$kobo/.kobo/Kobo/Kobo eReader.conf"
    cp "$conf" "$tmp/conf.orig"
    cp "$kobo/.adds/nm/koreader" "$tmp/nm.orig"
    for run in 1 2; do
        (cd "$tmp" && AFTERWORD_KOBO="$kobo" "$pkg/$installer" </dev/null >"$tmp/out") \
            || { cat "$tmp/out"; fail "$installer: run $run"; }
    done
    installed="$kobo/.adds/koreader/plugins/afterword.koplugin"
    diff -r "$pkg/afterword.koplugin" "$installed" >/dev/null || fail "$installer: installed files differ"
    [ ! -e "$installed/stale.lua" ] || fail "$installer: the old version's extra file is still there"
    [ ! -e "$installed.new" ] || fail "$installer: left a .new folder behind"
    grep -q "All $count files verified" "$tmp/out" || { cat "$tmp/out"; fail "$installer: no 'All $count files verified'"; }
    grep -q '^Done\. Unplug the Kobo' "$tmp/out" || fail "$installer: no Done message"
    grep -qxF "$shortcut" "$kobo/.adds/nm/afterword" || fail "$installer: NickelMenu shortcut missing"
    cmp -s "$tmp/nm.orig" "$kobo/.adds/nm/koreader" || fail "$installer: changed another NickelMenu file"
    [ "$(cat "$kobo/.adds/koreader/plugins/other.koplugin/main.lua")" = other ] \
        || fail "$installer: touched another plugin"
    [ "$(grep -c '^ExcludeSyncFolders=' "$conf")" -eq 1 ] || fail "$installer: ExcludeSyncFolders not there exactly once"
    [ "$(grep -A1 '^\[FeatureSettings\]' "$conf" | tail -1)" = "$exclude" ] \
        || fail "$installer: ExcludeSyncFolders isn't the docs line, right under [FeatureSettings]"
    grep -v '^ExcludeSyncFolders=' "$conf" | cmp -s - "$tmp/conf.orig" || fail "$installer: other conf lines changed"
done

# A conf without [FeatureSettings] and without a final newline gets the section added at the end.
kobo="$tmp/kobo-no-section"
make_kobo "$kobo"
printf '[PowerOptions]\nAutoOffMinutes=60' >"$kobo/.kobo/Kobo/Kobo eReader.conf"
AFTERWORD_KOBO="$kobo" "$pkg/install-afterword-linux.sh" </dev/null >"$tmp/out" || { cat "$tmp/out"; fail "conf without [FeatureSettings]"; }
printf '[PowerOptions]\nAutoOffMinutes=60\n\n[FeatureSettings]\n%s\n' "$exclude" >"$tmp/conf.want"
cmp -s "$tmp/conf.want" "$kobo/.kobo/Kobo/Kobo eReader.conf" || fail "[FeatureSettings] wasn't added cleanly"

# A Kobo without KOReader: explain, link the KOReader guide, change nothing, exit non-zero.
for installer in "Install Afterword.command" install-afterword-linux.sh; do
    kobo="$tmp/bare $installer"
    mkdir -p "$kobo/.kobo/Kobo"
    if AFTERWORD_KOBO="$kobo" "$pkg/$installer" </dev/null >"$tmp/out"; then fail "$installer: succeeded without KOReader"; fi
    grep -q "KOReader isn't installed" "$tmp/out" || fail "$installer: no KOReader message"
    grep -q 'github.com/koreader/koreader/wiki/Installation-on-Kobo-devices' "$tmp/out" || fail "$installer: no KOReader link"
    [ ! -e "$kobo/.adds" ] || fail "$installer: wrote to a Kobo without KOReader"
done

if command -v pwsh >/dev/null; then
    AFTERWORD_PS1="$pkg/install-afterword.ps1" pwsh -NoProfile -NonInteractive -Command '
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($env:AFTERWORD_PS1, [ref]$null, [ref]$errors)
        if ($errors) { $errors | ForEach-Object { $_.ToString() }; exit 1 }' || fail "install-afterword.ps1 has a syntax error"
    ps1="install-afterword.ps1 syntax ok"
else
    ps1="install-afterword.ps1 not checked: pwsh isn't installed"
fi
echo "install_installer: ok (macOS and Linux installers, $count files; $ps1)"
