#!/bin/sh
# Packs one edition of the app into the disk image of a GitHub release.
#
#   sh scripts/mac-dmg.sh swift|react
#
# swift is what macos/scripts/package-app.sh built, react what scripts/mac-build.sh did; the names
# are in mac-edition.sh. Inside, the app lies under its plain name beside a link to /Applications.
# The window's layout is in mac-dmg/settings.py and its picture in mac-dmg/background.swift.
#
# Prints the path of the image. Set APPLE_SIGNING_IDENTITY to sign it as well.
set -eu
cd "$(dirname "$0")/.."
EDITION="${1:-}"
. scripts/mac-edition.sh
DMG="$OUT/$IMAGE"

# dmgbuild writes the window layout (.DS_Store) itself, without scripting Finder. It lives
# in a virtual environment under target/ so nothing is installed system-wide.
VENV="src-tauri/target/dmgbuild-venv"
if [ ! -x "$VENV/bin/dmgbuild" ]; then
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --disable-pip-version-check \
    dmgbuild==2.0.0 ds_store==1.3.4 mac_alias==2.2.4
fi

ART="$(mktemp -d)"
trap 'rm -rf "$ART"' EXIT
swift scripts/mac-dmg/background.swift "$ART"

if [ -f "$DMG" ]; then unlink "$DMG"; fi
# The volume, and so the window's title, carries no version number.
"$VENV/bin/dmgbuild" -s scripts/mac-dmg/settings.py \
  -D app="$APP" -D name="$APP_NAME.app" \
  -D volicon="src-tauri/icons/icon.icns" -D background="$ART/background.png" \
  "$APP_NAME" "$DMG" >&2
if [ -n "${APPLE_SIGNING_IDENTITY:-}" ]; then
  codesign --sign "$APPLE_SIGNING_IDENTITY" --timestamp "$DMG"
fi
hdiutil verify -quiet "$DMG"
echo "$DMG"
