#!/usr/bin/env bash
# Builds dist/carta.koplugin.zip for a GitHub release (without the development self-test).
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf dist && mkdir -p dist
(cd plugins && zip -qr ../dist/carta.koplugin.zip carta.koplugin -x 'carta.koplugin/carta_autotest.lua' -x '*/.DS_Store' -x '*/._*')
unzip -l dist/carta.koplugin.zip
