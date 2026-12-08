#!/usr/bin/env bash
# Tests the double-click installers in Afterword-for-Kobo.zip against fake Kobos (plain
# folders). Builds the zip with a tiny fake kobo-files folder (a few-file KOReader and a fake
# KoboRoot.tgz), so the test stays fast and offline, unzips it, and runs the macOS and Linux
# installers with AFTERWORD_KOBO=<folder>, which skips finding and ejecting a real Kobo.
# The Windows installer is only syntax-checked, and only when PowerShell (pwsh) is installed.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'chmod -R u+rwX "$tmp"; rm -rf "$tmp"' EXIT
fail() { echo "install_installer: FAILED: $*"; exit 1; }

fake="$tmp/fake-kobo-files"
mkdir -p "$fake/koreader/frontend" "$fake/koreader/plugins/hello.koplugin"
echo v9.9-fake >"$fake/koreader/git-rev"
echo 'echo KOReader' >"$fake/koreader/koreader.sh"
echo 'return {}' >"$fake/koreader/frontend/ui.lua"
echo 'return {}' >"$fake/koreader/plugins/hello.koplugin/main.lua"
head -c 2048 /dev/urandom >"$fake/KoboRoot.tgz"
echo 'fake third-party notes' >"$fake/THIRD-PARTY.txt"

DIST="$tmp/dist" AFTERWORD_KOBO_FILES="$fake" bash scripts/package.sh >/dev/null
unzip -q "$tmp/dist/Afterword-for-Kobo.zip" -d "$tmp/unzipped"
pkg="$tmp/unzipped/Afterword for Kobo"
for f in "Install Afterword.command" install-afterword-linux.sh "Install Afterword.bat" \
    install-afterword.ps1 "READ ME FIRST.txt" kobo-files/KoboRoot.tgz kobo-files/koreader/koreader.sh; do
    [ -f "$pkg/$f" ] || fail "$f is missing from the zip"
done
[ ! -e "$pkg/vendor.txt" ] || fail "vendor.txt is in the zip"
for f in "Install Afterword.command" install-afterword-linux.sh; do
    [ -x "$pkg/$f" ] || fail "$f isn't executable after unzipping"
    bash -n "$pkg/$f" || fail "$f has a syntax error"
done
diff -r -x dev -x .DS_Store plugins/afterword.koplugin "$pkg/afterword.koplugin" >/dev/null \
    || fail "the plugin in the zip differs from plugins/afterword.koplugin"
[ ! -e "$pkg/afterword.koplugin/afterword/dev" ] || fail "the dev folder is in the zip"
count=$(find "$pkg/afterword.koplugin" -type f | wc -l | tr -d ' ')
exclude=$(grep -o 'ExcludeSyncFolders=[^`]*' docs/kobo-setup.md)
afterword_entry=$(grep '^menu_item' device/nm/afterword)
koreader_entry=$(grep -o 'menu_item :main :KOReader [^`]*' docs/kobo-setup.md)

# make_kobo <folder> <firmware> [koreader] [nm]: a Kobo with that firmware and, if asked, an
# installed KOReader (with a marker file, another plugin and an older Afterword holding a file
# the new version no longer has) and NickelMenu (with its own KOReader entry).
make_kobo() {
    mkdir -p "$1/.kobo/Kobo"
    echo "N418180056973,4.1.15,$2,4.1.15,4.1.15,00000000-0000-0000-0000-000000000388" >"$1/.kobo/version"
    printf '[ApplicationPreferences]\nSideloadedMode=true\n\n[FeatureSettings]\nFullBookPageNumbers=true\n\n[PowerOptions]\nAutoOffMinutes=60\n' \
        >"$1/.kobo/Kobo/Kobo eReader.conf"
    if [[ " $* " == *" koreader "* ]]; then
        mkdir -p "$1/.adds/koreader/plugins/afterword.koplugin" "$1/.adds/koreader/plugins/other.koplugin"
        echo mine >"$1/.adds/koreader/marker"
        echo old >"$1/.adds/koreader/plugins/afterword.koplugin/main.lua"
        echo stale >"$1/.adds/koreader/plugins/afterword.koplugin/stale.lua"
        echo other >"$1/.adds/koreader/plugins/other.koplugin/main.lua"
    fi
    if [[ " $* " == *" nm "* ]]; then
        mkdir -p "$1/.adds/nm"
        echo 'menu_item :main :My KOReader :cmd_spawn :quiet :exec /mnt/onboard/.adds/koreader/koreader.sh' \
            >"$1/.adds/nm/launchers"
    fi
}
# Every path and checksum under a folder, to prove nothing changed.
snapshot() { (cd "$1" && find . | sort && find . -type f -exec cksum {} + | sort); }
# run <installer> <kobo>: installs, failing the test if the installer fails.
run() {
    (cd "$tmp" && AFTERWORD_KOBO="$2" "$pkg/$1" </dev/null >"$tmp/out" 2>&1) \
        || { cat "$tmp/out"; fail "$1 on $(basename "$2")"; }
}
# check_afterword <installer> <kobo>: the plugin, its home-screen entry and the conf line.
check_afterword() {
    local installed="$2/.adds/koreader/plugins/afterword.koplugin" conf="$2/.kobo/Kobo/Kobo eReader.conf"
    diff -r "$pkg/afterword.koplugin" "$installed" >/dev/null || fail "$1: installed Afterword differs"
    [ ! -e "$installed.new" ] || fail "$1: left an afterword.koplugin.new folder behind"
    grep -q "All $count files verified" "$tmp/out" || { cat "$tmp/out"; fail "$1: no 'All $count files verified'"; }
    grep -q '^Done\. Unplug the Kobo' "$tmp/out" || fail "$1: no Done message"
    [ "$(grep -c '^ExcludeSyncFolders=' "$conf")" -eq 1 ] || fail "$1: ExcludeSyncFolders not there exactly once"
    [ "$(grep -A1 '^\[FeatureSettings\]' "$conf" | tail -1)" = "$exclude" ] \
        || fail "$1: ExcludeSyncFolders isn't the docs line, right under [FeatureSettings]"
    grep -v '^ExcludeSyncFolders=' "$conf" | cmp -s - "$tmp/conf.orig" || fail "$1: other conf lines changed"
}

for installer in "Install Afterword.command" install-afterword-linux.sh; do
    k="$tmp/k"
    # A stock Kobo on firmware 4.x: KOReader, Afterword and NickelMenu all get installed.
    rm -rf "$k" && make_kobo "$k" 4.38.23684
    cp "$k/.kobo/Kobo/Kobo eReader.conf" "$tmp/conf.orig"
    run "$installer" "$k"
    diff -r -x afterword.koplugin "$fake/koreader" "$k/.adds/koreader" >/dev/null || fail "$installer: KOReader differs"
    [ ! -e "$k/.adds/koreader.new" ] || fail "$installer: left a koreader.new folder behind"
    grep -q 'Installed KOReader v9.9-fake. All 4 files verified' "$tmp/out" || { cat "$tmp/out"; fail "$installer: no KOReader message"; }
    cmp -s "$fake/KoboRoot.tgz" "$k/.kobo/KoboRoot.tgz" || fail "$installer: KoboRoot.tgz not in .kobo"
    grep -q 'NickelMenu will install when you unplug' "$tmp/out" || fail "$installer: no NickelMenu message"
    [ "$(cat "$k/.adds/nm/koreader")" = "$koreader_entry" ] || fail "$installer: KOReader entry missing"
    grep -qxF "$afterword_entry" "$k/.adds/nm/afterword" || fail "$installer: Afterword entry missing"
    grep -q 'It shows an update screen and restarts once' "$tmp/out" || fail "$installer: no restart message"
    check_afterword "$installer" "$k"
    # Again before unplugging: nothing new is installed, the conf line stays single.
    snapshot "$k/.adds/koreader" | grep -v afterword.koplugin >"$tmp/before"
    run "$installer" "$k"
    snapshot "$k/.adds/koreader" | grep -v afterword.koplugin | cmp -s - "$tmp/before" || fail "$installer: rerun changed KOReader"
    grep -q 'It shows an update screen' "$tmp/out" || fail "$installer: rerun lost the restart message"
    check_afterword "$installer" "$k"

    # KOReader already there, no NickelMenu: KOReader untouched, NickelMenu added.
    rm -rf "$k" && make_kobo "$k" 4.38.23684 koreader
    run "$installer" "$k"
    [ "$(cat "$k/.adds/koreader/marker")" = mine ] && [ ! -e "$k/.adds/koreader/koreader.sh" ] \
        || fail "$installer: touched the KOReader that was there"
    [ "$(cat "$k/.adds/koreader/plugins/other.koplugin/main.lua")" = other ] || fail "$installer: touched another plugin"
    [ ! -e "$k/.adds/koreader/plugins/afterword.koplugin/stale.lua" ] || fail "$installer: old Afterword file still there"
    cmp -s "$fake/KoboRoot.tgz" "$k/.kobo/KoboRoot.tgz" || fail "$installer: KoboRoot.tgz not added"
    [ -f "$k/.adds/nm/koreader" ] && [ -f "$k/.adds/nm/afterword" ] || fail "$installer: NickelMenu entries missing"
    check_afterword "$installer" "$k"

    # Both there: only Afterword changes; the Kobo's own KOReader entry isn't duplicated.
    rm -rf "$k" && make_kobo "$k" 4.38.23684 koreader nm
    cp "$k/.adds/nm/launchers" "$tmp/launchers"
    run "$installer" "$k"
    [ "$(cat "$k/.adds/koreader/marker")" = mine ] || fail "$installer: touched KOReader"
    [ ! -e "$k/.kobo/KoboRoot.tgz" ] || fail "$installer: added NickelMenu again"
    cmp -s "$tmp/launchers" "$k/.adds/nm/launchers" || fail "$installer: changed another NickelMenu file"
    [ ! -e "$k/.adds/nm/koreader" ] || fail "$installer: added a second KOReader entry"
    grep -qxF "$afterword_entry" "$k/.adds/nm/afterword" || fail "$installer: Afterword entry missing"
    grep -q 'tap More at the bottom right' "$tmp/out" || fail "$installer: final message doesn't point at More"
    check_afterword "$installer" "$k"

    # Firmware 5.x without KOReader: stop, change nothing.
    rm -rf "$k" && make_kobo "$k" 5.2.11111
    snapshot "$k" >"$tmp/before"
    if (AFTERWORD_KOBO="$k" "$pkg/$installer" </dev/null >"$tmp/out" 2>&1); then fail "$installer: installed on firmware 5.x"; fi
    grep -q 'This Kobo runs firmware 5.2.11111' "$tmp/out" && grep -q 'firmware 4.x' "$tmp/out" \
        && grep -q 'github.com/koreader/koreader/wiki/Installation-on-Kobo-devices' "$tmp/out" \
        || { cat "$tmp/out"; fail "$installer: unclear firmware message"; }
    snapshot "$k" | cmp -s - "$tmp/before" || fail "$installer: changed a firmware 5.x Kobo"

    # Firmware 5.x with KOReader and NickelMenu already there: just Afterword, no firmware stop.
    rm -rf "$k" && make_kobo "$k" 5.2.11111 koreader nm
    run "$installer" "$k"
    [ ! -e "$k/.kobo/KoboRoot.tgz" ] || fail "$installer: added NickelMenu on firmware 5.x"
    check_afterword "$installer" "$k"

    # Firmware 5.x with KOReader but no NickelMenu: Afterword installs, NickelMenu is skipped.
    rm -rf "$k" && make_kobo "$k" 5.2.11111 koreader
    run "$installer" "$k"
    [ ! -e "$k/.kobo/KoboRoot.tgz" ] && [ ! -e "$k/.adds/nm" ] || fail "$installer: added NickelMenu on firmware 5.x"
    grep -q 'so it was skipped' "$tmp/out" || fail "$installer: didn't say NickelMenu was skipped"
    grep -q 'open KOReader, then Tools' "$tmp/out" || fail "$installer: final message doesn't point into KOReader"
    check_afterword "$installer" "$k"

    # KOReader fails to copy (a file can't be read): no KoboRoot.tgz, no menu entries, no KOReader.
    rm -rf "$k" && make_kobo "$k" 4.38.23684
    chmod 000 "$pkg/kobo-files/koreader/frontend/ui.lua"
    if (AFTERWORD_KOBO="$k" "$pkg/$installer" </dev/null >"$tmp/out" 2>&1); then fail "$installer: a failed KOReader copy passed"; fi
    chmod 644 "$pkg/kobo-files/koreader/frontend/ui.lua"
    grep -q "KOReader didn't copy correctly" "$tmp/out" || { cat "$tmp/out"; fail "$installer: no copy-failure message"; }
    [ ! -e "$k/.kobo/KoboRoot.tgz" ] && [ ! -e "$k/.adds/nm" ] || fail "$installer: NickelMenu added after KOReader failed"
    [ ! -e "$k/.adds/koreader" ] && [ ! -e "$k/.adds/koreader.new" ] || fail "$installer: half a KOReader left behind"
done

# A conf without [FeatureSettings] and without a final newline gets the section added at the end.
k="$tmp/k" && rm -rf "$k" && make_kobo "$k" 4.38.23684 koreader nm
printf '[PowerOptions]\nAutoOffMinutes=60' >"$k/.kobo/Kobo/Kobo eReader.conf"
run install-afterword-linux.sh "$k"
printf '[PowerOptions]\nAutoOffMinutes=60\n\n[FeatureSettings]\n%s\n' "$exclude" >"$tmp/conf.want"
cmp -s "$tmp/conf.want" "$k/.kobo/Kobo/Kobo eReader.conf" || fail "[FeatureSettings] wasn't added cleanly"

if command -v pwsh >/dev/null; then
    AFTERWORD_PS1="$pkg/install-afterword.ps1" pwsh -NoProfile -NonInteractive -Command '
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($env:AFTERWORD_PS1, [ref]$null, [ref]$errors)
        if ($errors) { $errors | ForEach-Object { $_.ToString() }; exit 1 }' || fail "install-afterword.ps1 has a syntax error"
    ps1="install-afterword.ps1 syntax ok"
else
    ps1="install-afterword.ps1 not checked: pwsh isn't installed"
fi
echo "install_installer: ok (macOS and Linux installers, 7 Kobo setups each, $count plugin files; $ps1)"
