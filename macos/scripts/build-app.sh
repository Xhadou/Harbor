#!/bin/bash
# Builds the native app in release and assembles "Harbor Native.app".
#   macos/scripts/build-app.sh [output folder]     (default: macos/Harbor/.build/app)
# HARBOR_BUNDLE_ID gives a test build an id, storage and keychain service of its own.
# Its own bundle id (app.harbor.mac.native), storage and keychain service, so it never touches the
# released Harbor. libmpv is linked from Homebrew for now (brew install mpv). Signed with an Apple
# Development identity when the keychain has one, which keeps keychain access across rebuilds;
# ad hoc otherwise.
set -euo pipefail

macos="$(cd "$(dirname "$0")/.." && pwd)"
pkg="$macos/Harbor"
repo="$(cd "$macos/.." && pwd)"
out="${1:-$pkg/.build/app}"
bundle="${HARBOR_BUNDLE_ID:-app.harbor.mac.native}"
app="$out/Harbor Native.app"
version="$(git -C "$repo" describe --tags --match 'v*' --abbrev=0 2>/dev/null | sed 's/^v//' || true)"
version="${version:-0.1.0}"
build="$(git -C "$repo" rev-list --count HEAD 2>/dev/null || echo 1)"

# HARBOR_DRIVE=1 lets a test build be driven from a file (Shell/DevDrive.swift).
flags=(-c release --package-path "$pkg")
[ -n "${HARBOR_DRIVE:-}" ] && flags+=(-Xswiftc -DHARBOR_DRIVE)
swift build "${flags[@]}" --product HarborApp
bin="$(swift build "${flags[@]}" --show-bin-path)/HarborApp"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Harbor Native"
[ -f "$repo/src-tauri/icons/icon.icns" ] && cp "$repo/src-tauri/icons/icon.icns" "$app/Contents/Resources/AppIcon.icns"

mkdir "$app/Contents/Resources/Strings"
for f in "$pkg"/Strings/??.json; do cp "$f" "$app/Contents/Resources/Strings/"; done

# Subtitles are drawn in Inter unless the profile picks another face.
mkdir "$app/Contents/Resources/Fonts"
cp "$repo"/android-tv/app/src/main/res/font/inter_{regular,bold}.ttf "$app/Contents/Resources/Fonts/"

# The pictures of televisions and speakers in the cast menu.
cp -R "$repo/src/assets/cast-icons" "$app/Contents/Resources/CastIcons"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$bundle</string>
  <key>CFBundleName</key><string>Harbor Native</string>
  <key>CFBundleDisplayName</key><string>Harbor Native</string>
  <key>CFBundleExecutable</key><string>Harbor Native</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.entertainment</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
</dict>
</plist>
PLIST

identity="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ { print $2; exit }')"
codesign --force --sign "${identity:--}" --timestamp=none "$app"
echo "built $app (signed by ${identity:-ad hoc})"
