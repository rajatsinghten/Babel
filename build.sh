#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

CONFIGURATION="${1:-release}"
[[ "$(uname -m)" == arm64 ]] || { echo "Babble requires an Apple Silicon Mac and a native shell." >&2; exit 1; }

bash Scripts/build-speech-engine.sh

NATIVE="$PWD/.build/utter/native"
swift build -c "$CONFIGURATION" \
    -Xcc "-I$PWD/.build/utter/transcribe.cpp/include" \
    -Xlinker "$NATIVE/src/libtranscribe.a" \
    -Xlinker "$NATIVE/ggml/src/libggml.a" \
    -Xlinker "$NATIVE/ggml/src/libggml-cpu.a" \
    -Xlinker "$NATIVE/ggml/src/ggml-metal/libggml-metal.a" \
    -Xlinker "$NATIVE/ggml/src/libggml-base.a" \
    -Xlinker -lc++ \
    -Xlinker -framework -Xlinker Accelerate \
    -Xlinker -framework -Xlinker Metal \
    -Xlinker -framework -Xlinker MetalKit
BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"
BIN="$BIN_DIR/Babble"

APP="build/Babble.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/Babble"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/Licenses "$APP/Contents/Resources/"

# Build an .icns app icon from the Babble.png at the repo root.
ICONSET="build/Babble.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"

sips -z 16 16     Babble.png --out "$ICONSET/icon_16x16.png"       >/dev/null
sips -z 32 32     Babble.png --out "$ICONSET/icon_16x16@2x.png"    >/dev/null
sips -z 32 32     Babble.png --out "$ICONSET/icon_32x32.png"       >/dev/null
sips -z 64 64     Babble.png --out "$ICONSET/icon_32x32@2x.png"    >/dev/null
sips -z 128 128   Babble.png --out "$ICONSET/icon_128x128.png"     >/dev/null
sips -z 256 256   Babble.png --out "$ICONSET/icon_128x128@2x.png"  >/dev/null
sips -z 256 256   Babble.png --out "$ICONSET/icon_256x256.png"     >/dev/null
sips -z 512 512   Babble.png --out "$ICONSET/icon_256x256@2x.png"  >/dev/null
sips -z 512 512   Babble.png --out "$ICONSET/icon_512x512.png"     >/dev/null
sips -z 1024 1024 Babble.png --out "$ICONSET/icon_512x512@2x.png"  >/dev/null

iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

bash Scripts/fetch-formatting-engine.sh "$PWD/$APP/Contents/Helpers/llama"

# Ad-hoc sign the assembled bundle so Info.plist, the icon and the executable
# are bound together. This keeps Gatekeeper from reporting the app as "damaged".
codesign --force --sign - "$APP"

echo "Built $APP"
