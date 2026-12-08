#!/usr/bin/env bash
# Builds the two release files, without the development folder (afterword/dev):
#   dist/afterword.koplugin.zip  the plugin alone; KOReader's AppStore plugin installs from it.
#   dist/Afterword-for-Kobo.zip  a folder "Afterword for Kobo" with the plugin and the
#                                double-click installers from installer/, for USB installs.
# DIST=<folder> builds into another folder instead (tests/install_installer.sh uses it).
set -euo pipefail
cd "$(dirname "$0")/.."
dist=${DIST:-dist}
rm -rf "$dist" && mkdir -p "$dist"
dist=$(cd "$dist" && pwd)
(cd plugins && zip -qr "$dist/afterword.koplugin.zip" afterword.koplugin \
    -x 'afterword.koplugin/afterword/dev/*' -x '*/.DS_Store' -x '*/._*')

# The installer zip reuses the plugin zip's contents, so both always hold the same files.
# zip records each file's mode, so the installers stay double-clickable after unzipping.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
top="$stage/Afterword for Kobo"
mkdir "$top"
unzip -q "$dist/afterword.koplugin.zip" -d "$top"
cp -p installer/* "$top/"
(cd "$stage" && zip -qr "$dist/Afterword-for-Kobo.zip" "Afterword for Kobo" -x '*/.DS_Store' -x '*/._*')

unzip -l "$dist/afterword.koplugin.zip"
unzip -l "$dist/Afterword-for-Kobo.zip"
