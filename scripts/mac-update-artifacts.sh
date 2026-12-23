#!/bin/sh
# The in-app update for a Mac release: the built app packed as a .app.tar.gz, its updater
# signature and latest.json, which the app reads from
# https://github.com/Xhadou/Harbor/releases/latest/download/latest.json (tauri.macos.conf.json).
# Upload all three to the release beside the DMG.
#
#   sh scripts/mac-update-artifacts.sh [notes.md]
#
# For the native app, HARBOR_NATIVE_APP names the Harbor.app macos/scripts/package-app.sh made.
#
# Signs with ~/.tauri/harbor-mac-updater.key (override with HARBOR_UPDATER_KEY). Its public
# half is in tauri.macos.conf.json; an app only installs archives signed by that key.
set -eu
cd "$(dirname "$0")/.."

NOTES_FILE="${1:-}"
KEY="${HARBOR_UPDATER_KEY:-$HOME/.tauri/harbor-mac-updater.key}"
TARGET="$(rustc -vV | sed -n 's/^host: //p')"
VERSION="$(node -p "require('./package.json').version")"
APP="${HARBOR_NATIVE_APP:-src-tauri/target/$TARGET/release/bundle/macos/Harbor.app}"
OUT="src-tauri/target/$TARGET/release/bundle/updater"
NAME="harbor-v$VERSION-macos-arm64.app.tar.gz"

[ -d "$APP" ] || { echo "No build at $APP: run scripts/mac-build.sh first" >&2; exit 1; }
if [ -n "${HARBOR_NATIVE_APP:-}" ]; then
  # The released id, or it would replace the installed app with one that has none of its settings.
  ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist")"
  [ "$ID" = app.harbor.mac ] || { echo "$APP is $ID, not app.harbor.mac: package it with HARBOR_BUNDLE_ID=app.harbor.mac" >&2; exit 1; }
fi
[ -f "$KEY" ] || { echo "No updater key at $KEY" >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT"
# The updater drops the archive's top folder and fills the installed app's own folder with
# the rest, so the bundle's name inside does not matter. No AppleDouble files or xattrs.
COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata -czf "$OUT/$NAME" \
  -C "$(dirname "$APP")" "$(basename "$APP")"
pnpm -s tauri signer sign -f "$KEY" -p "" "$OUT/$NAME" >/dev/null

node - "$OUT" "$NAME" "$VERSION" "$NOTES_FILE" <<'EOF'
const fs = require("node:fs");
const path = require("node:path");
const [out, name, version, notesFile] = process.argv.slice(2);
const signature = fs.readFileSync(path.join(out, `${name}.sig`), "utf8").trim();
const url = `https://github.com/Xhadou/Harbor/releases/download/v${version}/${name}`;
const entry = { signature, url };
const manifest = {
  version,
  notes: notesFile ? fs.readFileSync(notesFile, "utf8").trim() : "",
  pub_date: new Date().toISOString(),
  // The plugin asks for "<os>-<arch>-<bundle>" first and falls back to "<os>-<arch>".
  platforms: { "darwin-aarch64-app": entry, "darwin-aarch64": entry },
};
fs.writeFileSync(path.join(out, "latest.json"), `${JSON.stringify(manifest, null, 2)}\n`);
EOF

# GPL: the source goes out beside every download (scripts/mac-third-party.py). The name does not
# end in .app.tar.gz or .dmg, so the app's update check passes over it.
SOURCE="$OUT/harbor-v$VERSION-macos-source.tar"
if [ -n "${HARBOR_NATIVE_APP:-}" ]; then
  python3 scripts/mac-third-party.py source --native --homebrew "$(python3 macos/scripts/libraries.py fetch)" \
    --frameworks "$APP/Contents/Frameworks" --out "$SOURCE"
else
  python3 scripts/mac-third-party.py source --frameworks src-tauri/target/mac-frameworks --out "$SOURCE"
fi

echo "$OUT/$NAME"
echo "$OUT/$NAME.sig"
echo "$OUT/latest.json"
echo "$SOURCE"
