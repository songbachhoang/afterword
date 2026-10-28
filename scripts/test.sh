#!/usr/bin/env bash
# Runs every check that needs only LuaJIT: syntax of all Lua files, move generation, notation.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== syntax"
find plugins tools tests -name '*.lua' -print0 | while IFS= read -r -d '' f; do
    luajit -bl "$f" > /dev/null || { echo "syntax error in $f"; exit 1; }
done
echo "all Lua files compile"

echo "== lint"
luacheck --quiet plugins tools tests
# luacheck ignores variables named _, so it can't see a loop variable `_` hiding KOReader's
# translation function `_` (that crashed the launcher once). Forbid it where `_` is in use.
if grep -rln 'require("gettext")' plugins --include='*.lua' | xargs grep -n 'for _, ' ; then
    echo "use another loop variable name (for example _i) in files that use _() for translations"
    exit 1
fi
echo "lint clean"

# Every tests/test_*.lua; each prints its checks and exits non-zero on a failure.
for t in tests/test_*.lua; do
    echo "== $(basename "$t" .lua)"
    luajit "$t"
done
