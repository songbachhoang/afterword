#!/usr/bin/env bash
# Builds dist/carta.koplugin.zip for a release, without the development folder (carta/dev).
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf dist && mkdir -p dist
(cd plugins && zip -qr ../dist/carta.koplugin.zip carta.koplugin \
    -x 'carta.koplugin/carta/dev/*' -x '*/.DS_Store' -x '*/._*')
unzip -l dist/carta.koplugin.zip
