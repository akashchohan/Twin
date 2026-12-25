#!/usr/bin/env bash
# Arranges the DMG window in Finder and saves the result to Resources/dmg/DS_Store, which make_dmg.sh reuses.
# Run it only after changing the background or the volume name. It needs build/Twin by Cauta.app.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VOLUME="Install Twin by Cauta"
WORK="$(mktemp -d)"
trap 'hdiutil detach "/Volumes/$VOLUME" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT
[[ ! -e "/Volumes/$VOLUME" ]] || { echo "Eject \"$VOLUME\" first." >&2; trap - EXIT; exit 1; }

swift "$ROOT_DIR/scripts/generate_dmg_background.swift" "$WORK/large.tiff"
tiffutil -lzw "$WORK/large.tiff" -out "$ROOT_DIR/Resources/dmg/background.tiff" 2>/dev/null

mkdir -p "$WORK/stage/.background"
cp -R "$ROOT_DIR/build/Twin by Cauta.app" "$WORK/stage/"
ln -s /Applications "$WORK/stage/Applications"
cp "$ROOT_DIR/Resources/dmg/background.tiff" "$WORK/stage/.background/"
hdiutil create -quiet -volname "$VOLUME" -srcfolder "$WORK/stage" -fs HFS+ -format UDRW "$WORK/layout.dmg"
hdiutil attach -quiet -noautoopen "$WORK/layout.dmg" 2>/dev/null

osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOLUME"
    open
    set theWindow to container window
    set current view of theWindow to icon view
    set toolbar visible of theWindow to false
    set statusbar visible of theWindow to false
    set bounds of theWindow to {300, 200, 940, 692}
    set theOptions to icon view options of theWindow
    set arrangement of theOptions to not arranged
    set icon size of theOptions to 104
    set text size of theOptions to 13
    set background picture of theOptions to file ".background:background.tiff"
    set position of item "Twin by Cauta.app" to {170, 126}
    set position of item "Applications" to {470, 126}
    update without registering applications
    delay 1
    close
    open
    delay 1
    close
  end tell
end tell
APPLESCRIPT
# Finder writes the window size only when the disk is ejected.
hdiutil detach "/Volumes/$VOLUME" -quiet
hdiutil attach -quiet -noautoopen "$WORK/layout.dmg" 2>/dev/null
grep -q bwsp "/Volumes/$VOLUME/.DS_Store" || { echo "Finder did not save the window size. Run this again." >&2; exit 1; }
cp "/Volumes/$VOLUME/.DS_Store" "$ROOT_DIR/Resources/dmg/DS_Store"
echo "Saved Resources/dmg/DS_Store"
