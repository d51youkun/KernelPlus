#!/usr/bin/env bash
# Downloads the pinned sdcpp (stable-diffusion.cpp) prebuilt xcframework
# from haplollc/Mirage releases. The framework exposes the small MirageC
# shim API and is built symbol-isolated so it can coexist with
# llama.xcframework's ggml in the same app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TAG="sdcpp-2026-08-27"
URL="https://github.com/haplollc/Mirage/releases/download/${TAG}/sdcpp.xcframework.zip"
SHA256="f56d84fa1d15baaa440507a7905f00fed28e7683ecf47b3af0aa05f53d4c0b94"
DEST="$ROOT/Frameworks/sdcpp.xcframework"
if [ -d "$DEST" ]; then echo "sdcpp.xcframework already present"; exit 0; fi
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
echo "Downloading $URL"
curl -fL -o "$TMP/sdcpp.zip" "$URL"
echo "$SHA256  $TMP/sdcpp.zip" | shasum -a 256 -c -
unzip -q "$TMP/sdcpp.zip" -d "$TMP/extracted"
mkdir -p "$ROOT/Frameworks"
cp -R "$TMP/extracted/sdcpp.xcframework" "$DEST"
echo "Ready: $DEST"
