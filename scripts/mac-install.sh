#!/bin/sh
# Installs the app scripts/mac-build.sh built as /Applications/Loaf.app.
#
# The new build goes into the existing bundle folder rather than replacing it.
# The Dock remembers an app by its file, not its path: moving the old copy aside
# and putting a new one in its place left the pinned icon on the old copy, and
# the running app appeared as a second one beside it, one more per
# install. `rsync --delete` removes files the new build no longer has, so no stale
# file stays inside the signed bundle. An app still called "Harbor.app" or
# "Harbor Mac.app" is renamed first, for the same reason.
#
# The previous build is copied aside only until the new one passes its signature
# check, then removed: no old copy is left behind. If the check fails, the copy stays
# as `Loaf (previous).app`. A Harbor.app of the original project is left alone.
#
# HARBOR_APPLICATIONS names another folder than /Applications.
set -eu
cd "$(dirname "$0")/.."

NAME=Loaf
BUNDLE_ID=app.harbor.mac
TARGET="$(rustc -vV | sed -n 's/^host: //p')"
BUILT="src-tauri/target/$TARGET/release/bundle/macos/$NAME.app"
FOLDER="${HARBOR_APPLICATIONS:-/Applications}"
DEST="$FOLDER/$NAME.app"
OLD="$FOLDER/Harbor Mac.app"
if [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$FOLDER/Harbor.app/Contents/Info.plist" 2>/dev/null || true)" = "$BUNDLE_ID" ]; then
  OLD="$FOLDER/Harbor.app"
fi
PREVIOUS="$FOLDER/$NAME (previous).app"

if [ ! -d "$BUILT" ]; then
  echo "No build at $BUILT; run scripts/mac-build.sh first." >&2
  exit 1
fi
if [ -d "$DEST" ]; then
  ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$DEST/Contents/Info.plist" 2>/dev/null || true)"
  if [ "$ID" != "$BUNDLE_ID" ]; then
    echo "$DEST is another app (${ID:-no id}, not $BUNDLE_ID). Move or rename it and run this again." >&2
    exit 1
  fi
fi
for app in "$DEST" "$OLD"; do
  if pgrep -f "$app/Contents/MacOS/" >/dev/null 2>&1; then
    echo "$app is running. Quit it and run this again." >&2
    exit 1
  fi
done

if [ -d "$OLD" ]; then
  if [ -d "$DEST" ]; then
    echo "$OLD is there as well and stays as it is." >&2
  else
    mv "$OLD" "$DEST"
  fi
fi
if [ -d "$DEST" ]; then
  rm -rf "$PREVIOUS"
  ditto "$DEST" "$PREVIOUS"
  rsync -a --delete "$BUILT/" "$DEST/"
else
  ditto "$BUILT" "$DEST"
fi
codesign --verify --deep --strict "$DEST"
rm -rf "$PREVIOUS"
echo "Installed $DEST"
