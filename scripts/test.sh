#!/usr/bin/env bash
# Runs every check that needs only LuaJIT: syntax of all plugin files, move generation, notation.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== syntax"
for f in plugins/*/*.lua tools/engine/*.lua tests/*.lua; do
    luajit -bl "$f" > /dev/null || { echo "syntax error in $f"; exit 1; }
done
echo "all Lua files compile"

echo "== perft"
luajit tests/test_perft.lua
echo "== notation"
luajit tests/test_san.lua
