#!/usr/bin/env bash
# Builds the app and packs it into build/Twin-by-Cauta-<version>.dmg
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT_DIR/build/Twin by Cauta.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")"
DMG="$ROOT_DIR/build/Twin-by-Cauta-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

"$ROOT_DIR/scripts/build_app.sh"

cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/How to open Twin.txt" <<TEXT
1. Drag "Twin by Cauta" onto the Applications folder.
2. Open it from Applications. macOS will say it could not check the app, because it is not notarized by Apple. Click Done.
3. Open System Settings > Privacy & Security, scroll down, and click Open Anyway next to Twin by Cauta.

You only do this once. The source code is at https://github.com/akashchohan/Twin
TEXT

echo "==> Packing $(basename "$DMG")…"
rm -f "$DMG"
hdiutil create -quiet -volname "Twin by Cauta" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$DMG"
hdiutil verify -quiet "$DMG"
echo "✅ $DMG"
shasum -a 256 "$DMG"
