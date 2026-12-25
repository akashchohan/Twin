#!/usr/bin/env bash
# Builds the app and packs it into build/Twin-by-Cauta-<version>.dmg
#
# With a paid Apple Developer account, this also has Apple notarize it, so it opens without a warning.
# Once: create a "Developer ID Application" certificate in Xcode, then save your sign-in with
#   xcrun notarytool store-credentials twin
# Then: SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=twin scripts/make_dmg.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT_DIR/build/Twin by Cauta.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")"
DMG="$ROOT_DIR/build/Twin-by-Cauta-$VERSION.dmg"
STAGE="$(mktemp -d)"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
if [[ -n "$NOTARY_PROFILE" && "$SIGN_IDENTITY" != "Developer ID Application:"* ]]; then
  echo "Notarizing needs SIGN_IDENTITY set to a Developer ID Application certificate." >&2
  exit 1
fi
trap 'rm -rf "$STAGE"' EXIT

"$ROOT_DIR/scripts/build_app.sh"

cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
if [[ -z "$NOTARY_PROFILE" ]]; then
  # The window picture explains Open Anyway, which a notarized build does not need.
  mkdir "$STAGE/.background"
  cp "$ROOT_DIR/Resources/dmg/background.tiff" "$STAGE/.background/"
  cp "$ROOT_DIR/Resources/dmg/DS_Store" "$STAGE/.DS_Store"
fi

echo "==> Packing $(basename "$DMG")…"
rm -f "$DMG"
hdiutil create -quiet -volname "Install Twin by Cauta" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$DMG"
hdiutil verify -quiet "$DMG"

if [[ -n "$NOTARY_PROFILE" ]]; then
  echo "==> Sending to Apple for notarization…"
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG"
fi
# The same file under a name without a version, for the download button in the README. Upload both to each release.
cp -f "$DMG" "$ROOT_DIR/build/Twin-by-Cauta.dmg"
echo "✅ $DMG"
shasum -a 256 "$DMG"
