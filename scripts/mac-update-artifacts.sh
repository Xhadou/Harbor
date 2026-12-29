#!/bin/sh
# The in-app update of one edition: the built app packed as a .app.tar.gz, its updater signature,
# and the feed the app reads from https://github.com/Xhadou/Harbor/releases/latest/download/
# (tauri.macos.conf.json). Upload them to the release beside the image, with the source archive
# this makes as well.
#
#   sh scripts/mac-update-artifacts.sh swift|react [notes.md]
#
# swift is what macos/scripts/package-app.sh built, react what scripts/mac-build.sh did; the names
# are in mac-edition.sh.
#
# Signs with ~/.tauri/harbor-mac-updater.key (override with HARBOR_UPDATER_KEY). Its public
# half is in tauri.macos.conf.json; an app only installs archives signed by that key.
set -eu
cd "$(dirname "$0")/.."

EDITION="${1:-}"
NOTES_FILE="${2:-}"
KEY="${HARBOR_UPDATER_KEY:-$HOME/.tauri/harbor-mac-updater.key}"
. scripts/mac-edition.sh
[ -f "$KEY" ] || { echo "No updater key at $KEY" >&2; exit 1; }

# The updater drops the archive's top folder and fills the installed app's own folder with
# the rest, so the bundle's name inside does not matter. No AppleDouble files or xattrs.
COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata -czf "$OUT/$ARCHIVE" \
  -C "$(dirname "$APP")" "$(basename "$APP")"
pnpm -s tauri signer sign -f "$KEY" -p "" "$OUT/$ARCHIVE" >/dev/null

node - "$OUT" "$ARCHIVE" "$FEED" "$VERSION" "$NOTES_FILE" <<'EOF'
const fs = require("node:fs");
const path = require("node:path");
const [out, name, feed, version, notesFile] = process.argv.slice(2);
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
fs.writeFileSync(path.join(out, feed), `${JSON.stringify(manifest, null, 2)}\n`);
EOF

# GPL: the source goes out beside every download (scripts/mac-third-party.py). The name does not
# end in .app.tar.gz or .dmg, so the app's update check passes over it.
if [ "$EDITION" = swift ]; then
  python3 scripts/mac-third-party.py source --native --homebrew "$(python3 macos/scripts/libraries.py fetch)" \
    --frameworks "$APP/Contents/Frameworks" --out "$OUT/$SOURCE"
else
  python3 scripts/mac-third-party.py source --frameworks src-tauri/target/mac-frameworks --out "$OUT/$SOURCE"
fi

for file in "$ARCHIVE" "$ARCHIVE.sig" "$FEED" "$SOURCE"; do
  echo "$OUT/$file"
done
