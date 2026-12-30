# Read by mac-dmg.sh and mac-update-artifacts.sh as `. scripts/mac-edition.sh`, from the
# repository's folder: where macos/scripts/package-app.sh put the app and what its release files are
# called. scripts/mac-release-check.mjs holds a release to the same names.
#
#   HARBOR_APP   another app to pack than the last one built
#   HARBOR_OUT   another folder for the files than src-tauri/target/mac-release
APP_NAME=Harbor
BUNDLE_ID=app.harbor.mac
VERSION="$(node -p 'require("./package.json").version')"
OUT="${HARBOR_OUT:-src-tauri/target/mac-release}"

APP="macos/Harbor/.build/package/$APP_NAME.app"
IMAGE="$APP_NAME.dmg"
# The React app, which ended with 1.1.4, takes a release for an update only if it holds an archive
# whose name begins with `harbor-`.
ARCHIVE="harbor-v$VERSION-macos-arm64.app.tar.gz"
SOURCE="$APP_NAME-source.tar"
APP="${HARBOR_APP:-$APP}"

[ -d "$APP" ] || { echo "No app at $APP" >&2; exit 1; }
# Under another id it would replace the installed app with one that has none of its settings.
for want in "CFBundleIdentifier $BUNDLE_ID" "CFBundleShortVersionString $VERSION" "HarborEdition swift"; do
  key="${want%% *}"
  is="$(/usr/libexec/PlistBuddy -c "Print $key" "$APP/Contents/Info.plist" 2>/dev/null || true)"
  [ "$is" = "${want#* }" ] || { echo "$APP: $key is ${is:-missing}, not ${want#* }; build it again" >&2; exit 1; }
done
mkdir -p "$OUT"
