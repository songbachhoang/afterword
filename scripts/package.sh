#!/usr/bin/env bash
# Builds dist/afterword.koplugin.zip for a release, without the development folder (afterword/dev).
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf dist && mkdir -p dist
(cd plugins && zip -qr ../dist/afterword.koplugin.zip afterword.koplugin \
    -x 'afterword.koplugin/afterword/dev/*' -x '*/.DS_Store' -x '*/._*')
unzip -l dist/afterword.koplugin.zip
