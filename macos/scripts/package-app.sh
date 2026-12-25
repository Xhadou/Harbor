#!/bin/bash
# Builds the native app as it would be released: Harbor.app, with everything it runs on inside.
#
#   macos/scripts/package-app.sh [output folder]     (default: macos/Harbor/.build/package)
#
# build-app.sh makes the quick build that runs from this Mac's Homebrew. This one takes that same
# app and adds libmpv, FFmpeg and their libraries built for macOS 26 (libraries.py), mpv, ffmpeg,
# ffprobe and yt-dlp, the Dock menu's plug-in and the licence notices, then signs the whole for
# the hardened runtime and checks it. It installs and publishes nothing.
#
#   HARBOR_BUNDLE_ID    app.harbor.mac.native: a copy of its own, beside the released app, named
#                       Harbor Native and opening no links or files. The switch is made with
#                       app.harbor.mac.
#   HARBOR_VERSION      package.json's version
#   HARBOR_UPDATE_URL, HARBOR_UPDATE_KEY, and for the Beta channel and earlier versions
#   HARBOR_UPDATE_LIST, HARBOR_UPDATE_DOWNLOADS, and HARBOR_UPDATE_OTHER for the React edition
#                       other update feeds and another public key, for testing updates
#   HARBOR_TEST_PACKAGE=1
#                       keeps the development switches (HARBOR_DEV_…, HARBOR_SERVICE_URL, HARBOR_DRIVE),
#                       to try the package itself out. Never for a release.
#   APPLE_SIGNING_IDENTITY   the first valid identity in the keychain; ad hoc without one
#
# Needs: Xcode, the Rust toolchain, python3 and node; scripts/fetch-binaries.mjs and
# scripts/fetch-fonts.mjs are run when yt-dlp or the fonts are not there yet.
set -euo pipefail

macos="$(cd "$(dirname "$0")/.." && pwd)"
repo="$(cd "$macos/.." && pwd)"
pkg="$macos/Harbor"
out="${1:-$pkg/.build/package}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
name=Harbor
app="$out/$name.app"
contents="$app/Contents"
minimum=26.0
id="${HARBOR_BUNDLE_ID:-app.harbor.mac.native}"
version="${HARBOR_VERSION:-$(node -p "require('$repo/package.json').version")}"
ytdlp="$repo/src-tauri/binaries/yt-dlp-aarch64-apple-darwin"
fail() { echo "[package] $1" >&2; exit 1; }

[ "$(uname -m)" = arm64 ] || fail "only Apple silicon is built for"
[ -f "$ytdlp" ] || node "$repo/scripts/fetch-binaries.mjs"
[ -f "$ytdlp" ] || fail "yt-dlp is missing: $ytdlp"
ls "$repo"/src-tauri/fonts/*.ttf >/dev/null 2>&1 || node "$repo/scripts/fetch-fonts.mjs"

# ---------------------------------------------------------------- build

export MACOSX_DEPLOYMENT_TARGET="$minimum"
libraries="$(python3 "$macos/scripts/libraries.py" fetch)"
"$macos/scripts/build-engine.sh"
# A build folder of its own: the everyday one links Homebrew's libmpv.
export PKG_CONFIG_PATH="$libraries/link" SWIFTPM_BUILD_DIR="$pkg/.build/shipping"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
shipping=1
[ -n "${HARBOR_TEST_PACKAGE:-}" ] && shipping=
HARBOR_SHIPPING="$shipping" HARBOR_BUNDLE_ID="$id" "$macos/scripts/build-app.sh" "$work"
rm -rf "$app"
mv "$work/Harbor Native.app" "$app"
rm -rf "$contents/_CodeSignature"

# ---------------------------------------------------------------- what goes in it

# The released app's own file name, so an update leaves nothing of the old one running or behind.
mv "$contents/MacOS/Harbor Native" "$contents/MacOS/harbor"
strip -S -x "$contents/MacOS/harbor" 2>/dev/null
for path in $(otool -l "$contents/MacOS/harbor" | awk '/cmd LC_RPATH/ { r = 1 } r && $1 == "path" { print $2; r = 0 }'); do
  install_name_tool -delete_rpath "$path" "$contents/MacOS/harbor" 2>/dev/null
done
install_name_tool -add_rpath "@executable_path/../Frameworks" "$contents/MacOS/harbor" 2>/dev/null

python3 "$macos/scripts/libraries.py" stage --app "$app"
cp "$ytdlp" "$contents/Helpers/yt-dlp"
chmod 755 "$contents/Helpers/yt-dlp"

plugin="$contents/PlugIns/HarborDockTile.docktileplugin"
mkdir -p "$plugin/Contents/MacOS"
swiftc -O -parse-as-library -emit-library -Xlinker -bundle -module-name HarborDockTile \
  -target "arm64-apple-macos$minimum" "$macos/HarborDockTile/DockTilePlugin.swift" \
  -o "$plugin/Contents/MacOS/HarborDockTile"

python3 "$repo/scripts/mac-third-party.py" notices --native --homebrew "$libraries" \
  --frameworks "$contents/Frameworks" --out "$contents/Resources/licenses/THIRD-PARTY-NOTICES.txt"

python3 - "$app" "$name" "$id" "$version" "$minimum" <<'PY'
import os, plistlib, sys
from pathlib import Path

app, name, bundle_id, version, minimum = Path(sys.argv[1]), *sys.argv[2:]
file = app / "Contents/Info.plist"
info = plistlib.loads(file.read_bytes())
switch = bundle_id == "app.harbor.mac"
shown = name if switch else f"{name} Native"
info |= {
    "CFBundleIdentifier": bundle_id,
    "CFBundleName": shown,
    "CFBundleDisplayName": shown,
    "CFBundleExecutable": "harbor",
    "CFBundleShortVersionString": version,
    "CFBundleVersion": version,
    "LSMinimumSystemVersion": minimum,
    "LSApplicationCategoryType": "public.app-category.video",
    # The other edition is the React app (src-tauri); each can put the other in its place.
    "HarborEdition": "swift",
    "NSDockTilePlugIn": "HarborDockTile.docktileplugin",
    # Addons may be on plain http, which macOS otherwise refuses an app for names on the internet.
    "NSAppTransportSecurity": {"NSAllowsArbitraryLoads": True},
    # The reason macOS gives when it asks whether Harbor may look around the network.
    "NSLocalNetworkUsageDescription": f"{name} looks for TVs, speakers and media servers at home, and plays from and to them.",
    # What the released app opens (tauri.conf.json). A copy beside the released app claims none of
    # it, or macOS might hand that one's links and films to it.
    **({} if os.environ.get("HARBOR_TEST_PACKAGE") or not switch else {
        "CFBundleURLTypes": [{
            "CFBundleTypeRole": "Editor",
            "CFBundleURLName": f"{bundle_id} harbor",
            "CFBundleURLSchemes": ["harbor", "harbor-mac", "stremio"],
        }],
        "CFBundleDocumentTypes": [{
            "CFBundleTypeName": "HarborVideo",
            "CFBundleTypeRole": "Viewer",
            "CFBundleTypeExtensions": ["mkv", "mp4", "avi", "mov", "webm", "m4v"],
            "LSHandlerRank": "Default",
        }],
    }),
}
for key, variable in (("HarborUpdateFeed", "HARBOR_UPDATE_URL"), ("HarborUpdateKey", "HARBOR_UPDATE_KEY"),
                      ("HarborUpdateList", "HARBOR_UPDATE_LIST"), ("HarborUpdateDownloads", "HARBOR_UPDATE_DOWNLOADS"),
                      ("HarborUpdateOther", "HARBOR_UPDATE_OTHER")):
    if os.environ.get(variable):
        info[key] = os.environ[variable]
file.write_bytes(plistlib.dumps(info))

(app / "Contents/PlugIns/HarborDockTile.docktileplugin/Contents/Info.plist").write_bytes(plistlib.dumps({
    "CFBundleExecutable": "HarborDockTile",
    "CFBundleIdentifier": f"{bundle_id}.docktile",
    "CFBundleName": "HarborDockTile",
    "CFBundlePackageType": "BNDL",
    "CFBundleVersion": "1",
    "NSPrincipalClass": "HarborDockTilePlugin",
}))
PY

# ---------------------------------------------------------------- sign, from the inside out

identity="${APPLE_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/"/ { print $2; exit }')}"
timestamp=--timestamp
[ -n "$identity" ] || { identity=-; timestamp=--timestamp=none; }
sign() { codesign --force --options runtime "$timestamp" --sign "$identity" "$@" 2>/dev/null || codesign --force --options runtime "$timestamp" --sign "$identity" "$@"; }
entitlements="$repo/src-tauri/Entitlements.plist"
xattr -cr "$app"
sign "$contents"/Frameworks/*.dylib
sign "$plugin"
sign --entitlements "$entitlements" "$contents/Helpers/mpv" "$contents/Helpers/yt-dlp" "$contents/MacOS/ffmpeg" "$contents/MacOS/ffprobe"
sign --entitlements "$entitlements" "$app"

# ---------------------------------------------------------------- check

python3 "$macos/scripts/check-package.py" "$app" --sdk-minimum "$minimum" ${HARBOR_TEST_PACKAGE:+--test-package}
if [ "$identity" = - ]; then
  echo "[package] signed ad hoc: no identity in the keychain. Every build asks for keychain access anew."
fi
echo "$app"
