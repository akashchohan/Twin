#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}"
TOOLCHAIN="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin"
SDK_PATH="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"

CACHE_DIR="$ROOT_DIR/.build/cache"
mkdir -p "$CACHE_DIR/clang" "$CACHE_DIR/swift" "$CACHE_DIR/swiftpm" "$CACHE_DIR/config" "$CACHE_DIR/security" "$CACHE_DIR/tmp"
export CLANG_MODULE_CACHE_PATH="$CACHE_DIR/clang"
export SWIFT_MODULECACHE_PATH="$CACHE_DIR/swift"
export TMPDIR="$CACHE_DIR/tmp"

BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Twin by Cauta.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "==> Building TwinLauncher (native Objective-C Mach-O)…"
mkdir -p "$BUILD_DIR/helpers"
"$TOOLCHAIN/clang" \
  -isysroot "$SDK_PATH" \
  -arch arm64 \
  -mmacosx-version-min=14.0 \
  -O2 \
  -fobjc-arc \
  -framework Foundation -framework AppKit -framework Security \
  "$ROOT_DIR/Sources/TwinLauncher/main.m" \
  -o "$BUILD_DIR/helpers/TwinLauncher"

echo "==> Building Twin & TwinWebHost (Swift release)…"
cd "$ROOT_DIR"
"$TOOLCHAIN/swift" build -c release --disable-sandbox \
  --cache-path "$CACHE_DIR/swiftpm" \
  --config-path "$CACHE_DIR/config" \
  --security-path "$CACHE_DIR/security" \
  -Xswiftc -module-cache-path -Xswiftc "$CACHE_DIR/swift" \
  -Xcc -fmodules-cache-path="$CACHE_DIR/clang"
BIN_DIR="$("$TOOLCHAIN/swift" build -c release --disable-sandbox \
  --cache-path "$CACHE_DIR/swiftpm" \
  --config-path "$CACHE_DIR/config" \
  --security-path "$CACHE_DIR/security" \
  --show-bin-path)"

echo "==> Generating Twin app icon…"
mkdir -p "$ROOT_DIR/Resources"
"$TOOLCHAIN/swift" -sdk "$SDK_PATH" -module-cache-path "$CACHE_DIR/swift" "$ROOT_DIR/scripts/generate_app_icon.swift" "$ROOT_DIR/Resources/TwinIcon.icns"

echo "==> Assembling Twin by Cauta.app…"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

cp "$BIN_DIR/Twin" "$MACOS/Twin"
chmod 755 "$MACOS/Twin"

cp "$BUILD_DIR/helpers/TwinLauncher" "$RESOURCES/TwinLauncher"
chmod 755 "$RESOURCES/TwinLauncher"

cp "$BIN_DIR/TwinWebHost" "$RESOURCES/TwinWebHost"
chmod 755 "$RESOURCES/TwinWebHost"

# SwiftPM records the minimum macOS version as the SDK version. macOS then assumes an old app and
# draws it without Liquid Glass, so record the SDK that was really used.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
for binary in "$MACOS/Twin" "$RESOURCES/TwinWebHost"; do
  xcrun vtool -set-build-version macos 14.0 "$SDK_VERSION" -replace -output "$binary" "$binary" 2>/dev/null
done

cp "$ROOT_DIR/Resources/TwinIcon.icns" "$RESOURCES/TwinIcon.icns"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS/Info.plist"

# Set SIGN_IDENTITY to a "Developer ID Application" certificate for a build other people can open directly.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  SIGN_FLAGS=(--timestamp=none)
else
  SIGN_FLAGS=(--timestamp --options runtime)
fi
echo "==> Signing Twin by Cauta.app (${SIGN_IDENTITY})…"
for item in "$RESOURCES/TwinLauncher" "$RESOURCES/TwinWebHost" "$APP_BUNDLE"; do
  /usr/bin/codesign --force --sign "$SIGN_IDENTITY" "${SIGN_FLAGS[@]}" "$item"
done

echo "==> Verifying signature…"
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

echo "✅ Built and verified: $APP_BUNDLE"
ls -lh "$MACOS/Twin" "$RESOURCES/TwinLauncher" "$RESOURCES/TwinWebHost" "$RESOURCES/TwinIcon.icns"
