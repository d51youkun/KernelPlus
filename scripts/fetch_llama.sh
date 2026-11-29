#!/usr/bin/env bash
# Downloads the pinned llama.cpp prebuilt xcframework (ggml-org official release).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="b10549"
URL="https://github.com/ggml-org/llama.cpp/releases/download/${VERSION}/llama-${VERSION}-xcframework.zip"
SHA256="636709d4a7b49ac7f2ed6dc8a4de3f278c257cac7248fe40d6a513f671e4bff4"
DEST="$ROOT/Frameworks/llama.xcframework"
if [ -d "$DEST" ]; then echo "llama.xcframework already present"; exit 0; fi
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
echo "Downloading $URL"
curl -fL -o "$TMP/llama.zip" "$URL"
echo "$SHA256  $TMP/llama.zip" | shasum -a 256 -c -
unzip -q "$TMP/llama.zip" -d "$TMP/extracted"
mkdir -p "$ROOT/Frameworks"
cp -R "$TMP/extracted/build-apple/llama.xcframework" "$DEST"
echo "Ready: $DEST"
