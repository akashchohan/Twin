#!/bin/bash
# Installs or updates Twin by Cauta:
#   curl -fsSL https://raw.githubusercontent.com/akashchohan/Twin/main/install.sh | bash
#
# It downloads the latest release from GitHub, checks it, and copies the app into Applications.
# It uses no password, and it does not change any macOS security setting.
set -euo pipefail

REPO="https://github.com/akashchohan/Twin"
APP="Twin by Cauta.app"
BUNDLE_ID="com.twinapp.manager"

fail() { echo "✗ $*" >&2; exit 1; }

# Everything runs from here, so a download cut off halfway does nothing.
main() {
  [[ "$(uname -s)" == "Darwin" ]] || fail "Twin runs on macOS only."
  [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" == "1" ]] || fail "Twin needs a Mac with Apple silicon (M1 or later)."
  [[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ]] || fail "Twin needs macOS 14 or later."

  local folder="${TWIN_INSTALL_DIR:-/Applications}"
  [[ -w "$folder" ]] || folder="$HOME/Applications"
  mkdir -p "$folder"
  local target="$folder/$APP"
  if pgrep -qf "$target/Contents/MacOS/"; then fail "Twin is open. Quit it, then run this again."; fi

  work="$(mktemp -d)"
  trap 'hdiutil detach "$work/disk" -quiet 2>/dev/null || true; rm -rf "$work"' EXIT

  local tag version
  tag="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$REPO/releases/latest")" || fail "Could not reach GitHub."
  version="${tag##*/v}"
  [[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || fail "Could not find the latest version."

  echo "Downloading Twin by Cauta $version…"
  curl -fL --progress-bar -o "$work/twin.dmg" "$REPO/releases/download/v$version/Twin-by-Cauta-$version.dmg" || fail "The download failed."

  mkdir "$work/disk"
  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/disk" "$work/twin.dmg" 2>/dev/null || fail "The download is damaged."
  codesign --verify --deep --strict -R "=identifier \"$BUNDLE_ID\"" "$work/disk/$APP" 2>/dev/null || fail "The app did not pass its signature check."

  # Copy next to the old version first, so a failed copy never leaves you without the app.
  rm -rf "$target.new"
  ditto "$work/disk/$APP" "$target.new"
  rm -rf "$target"
  mv "$target.new" "$target"

  echo "✓ Installed in $folder"
  [[ -n "${TWIN_NO_OPEN:-}" ]] || open "$target"
}

main
