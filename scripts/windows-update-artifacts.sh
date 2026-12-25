#!/bin/sh
# The files of a Windows release, made on the Mac from what GitHub's Windows machine built: the
# installer under its release name, its update signature and latest.json, which the app reads
# from https://github.com/Xhadou/Harbor/releases/download/win-feed/latest.json. Publishes
# nothing; docs/windows/RELEASING.md has the steps around it.
#
#   sh scripts/windows-update-artifacts.sh <unpacked harbor-windows download> [notes.md]
#
# Signs with ~/.tauri/harbor-windows-updater.key (override with HARBOR_WINDOWS_UPDATER_KEY). Its
# public half is in tauri.windows.conf.json; an app only installs what that key signed.
set -eu
FOLDER="${1:?usage: windows-update-artifacts.sh <unpacked harbor-windows download> [notes.md]}"
FOLDER="$(cd "$FOLDER" && pwd)"
NOTES="${2:-}"
[ -z "$NOTES" ] || NOTES="$(cd "$(dirname "$NOTES")" && pwd)/$(basename "$NOTES")"
cd "$(dirname "$0")/.."

fail() { echo "$1" >&2; exit 1; }
one() {
  found="$(find "$FOLDER" -type f -name "$1")"
  [ -n "$found" ] || fail "No $1 in $FOLDER"
  [ "$(printf '%s\n' "$found" | wc -l)" -eq 1 ] || fail "More than one $1 in $FOLDER"
  printf '%s' "$found"
}

KEY="${HARBOR_WINDOWS_UPDATER_KEY:-$HOME/.tauri/harbor-windows-updater.key}"
CONFIG="${HARBOR_WINDOWS_CONFIG:-src-tauri/tauri.windows.conf.json}"
MANIFEST=scripts/windows-update-manifest.mjs
read_config() {
  node -p "JSON.parse(require('node:fs').readFileSync(process.argv[1], 'utf8')).plugins.updater.$1" "$CONFIG"
}

[ -f "$KEY" ] || fail "No Windows update key at $KEY (docs/windows/RELEASING.md)"
PUBLIC="$(read_config pubkey)"
[ -n "$PUBLIC" ] || fail "tauri.windows.conf.json has no update key yet (docs/windows/RELEASING.md)"
SETUP="$(one '*-setup.exe')"
PROGRAM="$(one 'harbor-windows.exe')"
[ -z "$NOTES" ] || [ -f "$NOTES" ] || fail "No notes at $NOTES"

VERSION="$(node "$MANIFEST" installer "$SETUP")"
WANTED="$(node -p "require('./package.json').version")"
[ "$VERSION" = "$WANTED" ] || fail "The installer is version $VERSION, this checkout is $WANTED"
node "$MANIFEST" program "$PROGRAM" "$PUBLIC" "$(read_config 'endpoints[0]')"

OUT="${HARBOR_WINDOWS_OUT:-src-tauri/target/windows-release}"
NAME="harbor-v$VERSION-windows-x64.exe"
rm -rf "$OUT"
mkdir -p "$OUT"
cp "$SETUP" "$OUT/$NAME"
pnpm -s tauri signer sign -f "$KEY" -p "" "$OUT/$NAME" >/dev/null
URL="https://github.com/Xhadou/Harbor/releases/download/win-v$VERSION/$NAME"
node "$MANIFEST" write "$OUT/$NAME" "$OUT/$NAME.sig" "$PUBLIC" "$URL" "$OUT/latest.json" ${NOTES:+"$NOTES"}

echo "$OUT/$NAME"
echo "$OUT/$NAME.sig"
shasum -a 256 "$OUT/$NAME"
