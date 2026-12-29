#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail

cd "$(dirname "$0")"

./build.sh release

# Write Finder layout directly so the packaged design is independent of Apple Events permission.
TOOLS="$PWD/.build/dmg-tools"
if [[ ! -x "$TOOLS/bin/dmgbuild" ]]; then
    python3 -m venv "$TOOLS"
    "$TOOLS/bin/python" -m pip --disable-pip-version-check install 'dmgbuild==1.6.7'
fi

BACKGROUND="$PWD/build/Babble-installer.png"
swift Scripts/draw-installer.swift "$BACKGROUND"

DMG="$PWD/build/Babble.dmg"
TEMP_DMG="$PWD/build/.Babble-staged.dmg"
trap 'rm -f "$TEMP_DMG"' EXIT
"$TOOLS/bin/dmgbuild" -s Scripts/dmg-settings.py \
    -D "app=$PWD/build/Babble.app" -D "background=$BACKGROUND" Babble "$TEMP_DMG"
mv -f "$TEMP_DMG" "$DMG"
echo "Built $DMG"
