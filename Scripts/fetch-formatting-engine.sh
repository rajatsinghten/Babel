#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
TAG="b12655"
ARCHIVE="llama-$TAG-bin-macos-arm64.tar.gz"
DIGEST="03278e8ea62d83d89c9be49f7058d4dbc8a73948a94b77ef6f489e246cba2ae0"
CACHE="$PWD/.build/utter/llama-$TAG"
DEST="$1"

if [[ ! -x "$CACHE/llama-server" ]]; then
    mkdir -p "$(dirname "$CACHE")"
    STAGING="$(mktemp -d "$(dirname "$CACHE")/llama.XXXXXX")"
    trap 'rm -rf "$STAGING"' EXIT
    curl --fail --location --silent --show-error --retry 2 --connect-timeout 15 --max-time 180 \
        "https://github.com/ggml-org/llama.cpp/releases/download/$TAG/$ARCHIVE" -o "$STAGING/$ARCHIVE"
    printf '%s  %s\n' "$DIGEST" "$STAGING/$ARCHIVE" | shasum -a 256 --check
    tar -xzf "$STAGING/$ARCHIVE" -C "$STAGING"
    mv "$STAGING/llama-$TAG" "$CACHE"
fi

mkdir -p "$DEST"
cp "$CACHE/llama-server" "$DEST/"
# Preserve both the runtime dylibs and the relative symlinks in their install names.
for library in "$CACHE"/libggml*.dylib "$CACHE"/libllama.*.dylib "$CACHE"/libllama.dylib \
    "$CACHE"/libmtmd*.dylib "$CACHE"/libllama-common*.dylib "$CACHE"/libllama-server-impl.dylib; do
    cp -P "$library" "$DEST/"
done
for executable in "$DEST"/llama-server "$DEST"/*.dylib; do
    if [[ ! -L "$executable" ]]; then
        codesign --force --sign - "$executable"
    fi
done
