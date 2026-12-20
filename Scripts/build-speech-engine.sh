#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD/.build/utter"
SOURCE="$ROOT/transcribe.cpp"
REVISION="fcdf11ce393741db1bf7a84c9d3b6d74c6684866"

command -v cmake >/dev/null || { echo "Building the speech engine requires CMake." >&2; exit 1; }
mkdir -p "$ROOT"
if [[ ! -d "$SOURCE/.git" ]]; then
    CLONE="$(mktemp -d "$ROOT/clone.XXXXXX")"
    trap 'rm -rf "$CLONE"' EXIT
    git clone --quiet --depth 1 --branch v0.6.0 https://github.com/handy-computer/transcribe.cpp.git "$CLONE"
    [[ "$(git -C "$CLONE" rev-parse HEAD)" == "$REVISION" ]]
    mv "$CLONE" "$SOURCE"
fi
[[ "$(git -C "$SOURCE" rev-parse HEAD)" == "$REVISION" ]]

cmake -S "$SOURCE" -B "$ROOT/native" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
    -DTRANSCRIBE_BUILD_TESTS=OFF -DTRANSCRIBE_BUILD_EXAMPLES=OFF \
    -DTRANSCRIBE_BUILD_SHARED=OFF -DGGML_NATIVE=OFF
cmake --build "$ROOT/native" --parallel "$(sysctl -n hw.logicalcpu)"
