#!/usr/bin/env bash
# Downloads the pinned sdcpp (stable-diffusion.cpp) xcframework built by
# this repo's build-sdcpp workflow (release tag sdcpp-kp1). It carries the
# KernelPlus bridge with img2img support, and is symbol-localized so it
# can coexist with llama.xcframework's ggml in the same app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TAG="sdcpp-kp1"
URL="https://github.com/d51youkun/KernelPlus/releases/download/${TAG}/sdcpp.xcframework.zip"
SHA256="90f80b931122b23b4646d59ee1745e1dbf362737d8a3507d38f4a53dde19aaec"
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
