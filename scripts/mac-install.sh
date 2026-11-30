#!/bin/sh
# Installs the app scripts/mac-build.sh built as /Applications/Harbor Mac.app.
#
# The new build goes into the existing bundle folder rather than replacing it.
# The Dock remembers an app by its file, not its path: moving the old copy aside
# and putting a new one in its place left the pinned icon on the old copy, and
# the running app appeared as a second "Harbor Mac" beside it, one more per
# install. `rsync --delete` removes files the new build no longer has, so no stale
# file stays inside the signed bundle.
#
# The previous build is kept as a copy, `Harbor Mac (previous).app`, replaced on
# each install. Never touches /Applications/Harbor.app (the upstream app).
set -eu
cd "$(dirname "$0")/.."

TARGET="$(rustc -vV | sed -n 's/^host: //p')"
BUILT="src-tauri/target/$TARGET/release/bundle/macos/Harbor.app"
DEST="/Applications/Harbor Mac.app"
PREVIOUS="/Applications/Harbor Mac (previous).app"

if [ ! -d "$BUILT" ]; then
  echo "No build at $BUILT; run scripts/mac-build.sh first." >&2
  exit 1
fi
if pgrep -f "$DEST/Contents/MacOS/" >/dev/null 2>&1; then
  echo "Harbor Mac is running. Quit it (Harbor > Quit) and run this again." >&2
  exit 1
fi

if [ -d "$DEST" ]; then
  rm -rf "$PREVIOUS"
  ditto "$DEST" "$PREVIOUS"
  rsync -a --delete "$BUILT/" "$DEST/"
else
  ditto "$BUILT" "$DEST"
fi
codesign --verify --deep --strict "$DEST"
echo "Installed $DEST (previous build kept as $PREVIOUS)"
