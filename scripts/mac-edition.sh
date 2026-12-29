# Read by mac-dmg.sh and mac-update-artifacts.sh as `. scripts/mac-edition.sh`, from the
# repository's folder with EDITION set to swift or react: where that edition's app was built and
# what its release files are called. scripts/mac-release-check.mjs holds a release to the same names.
#
#   HARBOR_APP   another app to pack than the last one built
#   HARBOR_OUT   another folder for the files than src-tauri/target/mac-release
APP_NAME=Harbor
BUNDLE_ID=app.harbor.mac
VERSION="$(node -p 'require("./package.json").version')"
OUT="${HARBOR_OUT:-src-tauri/target/mac-release}"

case "$EDITION" in
  swift)
    APP="macos/Harbor/.build/package/$APP_NAME.app"
    IMAGE="$APP_NAME.dmg"
    ARCHIVE="$APP_NAME.app.tar.gz"
    FEED=latest-swift.json
    SOURCE="$APP_NAME-source.tar"
    ;;
  react)
    APP="src-tauri/target/$(rustc -vV | sed -n 's/^host: //p')/release/bundle/macos/$APP_NAME.app"
    # The apps already out look only at files that begin with `harbor-`, and at latest.json: these
    # names stay as they are whatever the app is called.
    IMAGE="harbor-react-v$VERSION-macos-arm64.dmg"
    ARCHIVE="harbor-react-v$VERSION-macos-arm64.app.tar.gz"
    FEED=latest.json
    SOURCE="harbor-react-v$VERSION-macos-source.tar"
    ;;
  *)
    echo "Which edition? swift or react" >&2
    exit 1
    ;;
esac
APP="${HARBOR_APP:-$APP}"

[ -d "$APP" ] || { echo "No $EDITION build at $APP" >&2; exit 1; }
# Under another id it would replace the installed app with one that has none of its settings.
for want in "CFBundleIdentifier $BUNDLE_ID" "CFBundleShortVersionString $VERSION" "HarborEdition $EDITION"; do
  key="${want%% *}"
  is="$(/usr/libexec/PlistBuddy -c "Print $key" "$APP/Contents/Info.plist" 2>/dev/null || true)"
  [ "$is" = "${want#* }" ] || { echo "$APP: $key is ${is:-missing}, not ${want#* }; build it again" >&2; exit 1; }
done
mkdir -p "$OUT"
