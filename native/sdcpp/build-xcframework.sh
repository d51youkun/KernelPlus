#!/usr/bin/env bash
# Build stable-diffusion.cpp + the KernelPlus bridge (KPImageC.cpp) into
# Frameworks/sdcpp.xcframework (iOS device arm64 slice only — the app is
# iPad-only and CI builds for generic iOS devices).
#
# All ggml/stable-diffusion symbols are localized in a partial link; only
# the mirage_* C ABI stays global, so this ggml copy cannot collide with
# the llama.cpp ggml the app links separately.
#
# Expects the pinned fork checked out at native/sdcpp/vendor/sd-cpp.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WRAP_DIR="$ROOT/native/sdcpp"
SD_DIR="$WRAP_DIR/vendor/sd-cpp"
OUT_DIR="$ROOT/Frameworks"
BUILD_DIR="$ROOT/.build/sdcpp-ios-arm64"
DEPLOYMENT_TARGET="17.0"

[ -d "$SD_DIR" ] || { echo "vendor/sd-cpp missing"; exit 1; }
mkdir -p "$OUT_DIR"
rm -rf "$BUILD_DIR"; mkdir -p "$BUILD_DIR"

echo "==> Configuring sd.cpp (iOS arm64)"
cmake -S "$SD_DIR" -B "$BUILD_DIR" \
    -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DSD_METAL=ON \
    -DGGML_METAL=ON \
    -DGGML_METAL_EMBED_LIBRARY=ON \
    -DSD_BUILD_EXAMPLES=OFF \
    -DSD_BUILD_SERVER=OFF \
    -DSD_BUILD_SHARED_LIBS=OFF \
    -DSD_WEBP=OFF \
    -DSD_WEBM=OFF \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT="$(xcrun -sdk iphoneos --show-sdk-path)" \
    -DCMAKE_OSX_ARCHITECTURES="arm64" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"

echo "==> Building sd.cpp"
ninja -C "$BUILD_DIR" stable-diffusion

echo "==> Compiling the bridge"
SDK_PATH="$(xcrun -sdk iphoneos --show-sdk-path)"
clang++ -c -std=c++17 -O2 \
    -isysroot "$SDK_PATH" \
    -target "arm64-apple-ios$DEPLOYMENT_TARGET" \
    -I"$WRAP_DIR/include" \
    -I"$SD_DIR/include" \
    -I"$SD_DIR/ggml/include" \
    "$WRAP_DIR/KPImageC.cpp" \
    -o "$BUILD_DIR/KPImageC.o"

echo "==> Partial link with symbol localization"
SD_LIB="$(find "$BUILD_DIR" -name 'libstable-diffusion.a' | head -1)"
[ -n "$SD_LIB" ] || { echo "libstable-diffusion.a not found"; exit 1; }
FORCE_LOAD_ARGS=(-force_load "$SD_LIB")
while IFS= read -r lib; do FORCE_LOAD_ARGS+=(-force_load "$lib"); done < <(find "$BUILD_DIR" -name 'libggml*.a' | sort)
echo "force-loading: ${FORCE_LOAD_ARGS[*]}"

PRELINK="$BUILD_DIR/libkpimg-prelinked.o"
ld -r -arch arm64 \
    -platform_version ios "$DEPLOYMENT_TARGET" "$DEPLOYMENT_TARGET" \
    -exported_symbols_list "$WRAP_DIR/exported-symbols.txt" \
    "${FORCE_LOAD_ARGS[@]}" \
    "$BUILD_DIR/KPImageC.o" \
    -o "$PRELINK"

set +e
EXPORTED=$(nm -gU "$PRELINK" 2>/dev/null | grep -cE " T _mirage_")
LEAKED=$(nm -gU "$PRELINK" 2>/dev/null | grep -cE " T _ggml")
set -e
echo "==> exported mirage_* = $EXPORTED, leaked ggml = $LEAKED"
[ "$EXPORTED" -ge 7 ] || { echo "ERROR: mirage_* exports missing"; exit 1; }
[ "$LEAKED" = "0" ] || { echo "ERROR: ggml symbols leaked"; exit 1; }

OUT_LIB="$BUILD_DIR/libkpimg.a"
rm -f "$OUT_LIB"
libtool -static -o "$OUT_LIB" "$PRELINK"

echo "==> Assembling sdcpp.xcframework"
rm -rf "$OUT_DIR/sdcpp.xcframework"
xcodebuild -create-xcframework \
    -library "$OUT_LIB" -headers "$WRAP_DIR/include" \
    -output "$OUT_DIR/sdcpp.xcframework"

echo "==> Done: $OUT_DIR/sdcpp.xcframework"
