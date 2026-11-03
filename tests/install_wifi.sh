#!/usr/bin/env bash
# Tests scripts/install.sh's Wi-Fi mode against a fake Kobo: a folder on this computer and a
# fake ssh that runs each command locally. Checks a fresh install, that files removed from
# the repo disappear on reinstall, and that a damaged copy leaves the old install alone.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
plugins="$tmp/plugins"
mkdir "$plugins"

# The fake ssh skips options up to user@host, ignores control commands (-O exit) and runs
# the rest with sh. FAKE_DAMAGE=1 truncates a file right after it lands on the "Kobo".
cat >"$tmp/ssh" <<'FAKE'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
    case $1 in
        -O) exit 0 ;;
        -p|-o) shift 2 ;;
        *@*) shift; break ;;
        *) shift ;;
    esac
done
sh -c "$*"
status=$?
if [ "${FAKE_DAMAGE:-}" = 1 ] && [[ "$*" == "tar -xf - -C"* ]]; then
    : >"$(find "$KOBO_PLUGINS" -path '*.new/main.lua')"
fi
exit $status
FAKE
chmod +x "$tmp/ssh"
export AFTERWORD_SSH="$tmp/ssh" KOBO_PLUGINS="$plugins"

fail() { echo "install_wifi: FAILED: $*"; exit 1; }

mkdir -p "$plugins/carta.koplugin" && touch "$plugins/carta.koplugin/main.lua"
bash scripts/install.sh kobo.test >"$tmp/out1" || { cat "$tmp/out1"; fail "fresh install"; }
[ ! -e "$plugins/carta.koplugin" ] || fail "the old carta.koplugin is still installed"
diff -rq plugins/afterword.koplugin/main.lua "$plugins/afterword.koplugin/main.lua" >/dev/null || fail "main.lua differs"
[ ! -e "$plugins/afterword.koplugin/afterword/dev" ] || fail "dev folder was installed"
[ ! -e "$plugins/afterword.koplugin.new" ] && [ ! -e "$plugins/afterword.koplugin.old" ] || fail "leftover folders"

touch "$plugins/afterword.koplugin/afterword/stale.lua"
bash scripts/install.sh kobo.test >"$tmp/out2" || { cat "$tmp/out2"; fail "reinstall"; }
[ ! -e "$plugins/afterword.koplugin/afterword/stale.lua" ] || fail "file removed from the repo stayed on the Kobo"

echo "-- marker" >>"$plugins/afterword.koplugin/hub-marker.lua"
if FAKE_DAMAGE=1 bash scripts/install.sh kobo.test >"$tmp/out3"; then fail "damaged copy was accepted"; fi
grep -q "doesn't match" "$tmp/out3" || fail "no mismatch message"
[ -e "$plugins/afterword.koplugin/hub-marker.lua" ] || fail "installed version was touched"
[ ! -e "$plugins/afterword.koplugin.new" ] || fail "damaged copy left behind"

echo "install_wifi: ok ($(tail -1 "$tmp/out2"))"
