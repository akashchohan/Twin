#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
TOOLCHAIN="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin"
SDK_PATH="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"

CACHE_DIR="/tmp/twin-swift-cache"
mkdir -p "$CACHE_DIR/clang" "$CACHE_DIR/swift" "$CACHE_DIR/swiftpm" "$CACHE_DIR/config" "$CACHE_DIR/security" "$CACHE_DIR/tmp"
export CLANG_MODULE_CACHE_PATH="$CACHE_DIR/clang"
export SWIFT_MODULECACHE_PATH="$CACHE_DIR/swift"
export TMPDIR="$CACHE_DIR/tmp"

BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Twin.app"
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
  -framework Foundation \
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

echo "==> Assembling Twin.app…"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

cp "$BIN_DIR/Twin" "$MACOS/Twin"
chmod 755 "$MACOS/Twin"

cp "$BUILD_DIR/helpers/TwinLauncher" "$RESOURCES/TwinLauncher"
chmod 755 "$RESOURCES/TwinLauncher"

cp "$BIN_DIR/TwinWebHost" "$RESOURCES/TwinWebHost"
chmod 755 "$RESOURCES/TwinWebHost"

cp "$ROOT_DIR/Resources/TwinIcon.icns" "$RESOURCES/TwinIcon.icns"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS/Info.plist"

echo "==> Ad-hoc signing Twin.app…"
/usr/bin/codesign --force --sign - --timestamp=none "$RESOURCES/TwinLauncher"
/usr/bin/codesign --force --sign - --timestamp=none "$RESOURCES/TwinWebHost"
/usr/bin/codesign --force --sign - --timestamp=none "$APP_BUNDLE"

echo "==> Verifying signature…"
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

echo "✅ Built and verified: $APP_BUNDLE"
ls -lh "$MACOS/Twin" "$RESOURCES/TwinLauncher" "$RESOURCES/TwinWebHost" "$RESOURCES/TwinIcon.icns"
