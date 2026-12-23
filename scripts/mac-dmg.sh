#!/bin/sh
# Packs the app scripts/mac-build.sh built into a disk image for a GitHub release.
#
# The name, harbor-v<version>-macos-<arch>.dmg, is what the in-app update check
# looks for (src/lib/updater/github-update.ts): a `harbor-` asset ending in .dmg
# with the architecture in its name. Inside, the app is "Harbor Mac.app" beside a
# link to /Applications, so a drag installs it under the name the Dock knows. The window's
# layout is in mac-dmg/settings.py and its picture in mac-dmg/background.swift.
#
# For the native app, HARBOR_NATIVE_APP names the Harbor.app macos/scripts/package-app.sh made.
#
# Prints the path of the image. Set APPLE_SIGNING_IDENTITY to sign it as well.
set -eu
cd "$(dirname "$0")/.."

TARGET="$(rustc -vV | sed -n 's/^host: //p')"
BUILT="${HARBOR_NATIVE_APP:-src-tauri/target/$TARGET/release/bundle/macos/Harbor.app}"
VERSION="$(node -p 'require("./src-tauri/tauri.conf.json").version')"
case "$TARGET" in
  aarch64-*) ARCH=arm64 ;;
  x86_64-*) ARCH=x64 ;;
  *) echo "Unknown target $TARGET" >&2; exit 1 ;;
esac
OUT_DIR="src-tauri/target/$TARGET/release/bundle/dmg"
DMG="$OUT_DIR/harbor-v$VERSION-macos-$ARCH.dmg"

if [ ! -d "$BUILT" ]; then
  echo "No build at $BUILT; run scripts/mac-build.sh first." >&2
  exit 1
fi
BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$BUILT/Contents/Info.plist")"
if [ "$BUILT_VERSION" != "$VERSION" ]; then
  echo "The build is $BUILT_VERSION but tauri.conf.json says $VERSION; rebuild first." >&2
  exit 1
fi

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

mkdir -p "$OUT_DIR"
# Older images are already on their GitHub releases; only this one is kept here.
rm -f "$OUT_DIR"/harbor-v*-macos-"$ARCH".dmg
# The volume, and so the window's title, carries no version number.
"$VENV/bin/dmgbuild" -s scripts/mac-dmg/settings.py \
  -D app="$BUILT" -D volicon="src-tauri/icons/icon.icns" -D background="$ART/background.png" \
  Harbor "$DMG" >&2
if [ -n "${APPLE_SIGNING_IDENTITY:-}" ]; then
  codesign --sign "$APPLE_SIGNING_IDENTITY" --timestamp "$DMG"
fi
hdiutil verify -quiet "$DMG"
echo "$DMG"
