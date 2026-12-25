#!/bin/sh
# Builds Harbor for a real iPhone and packs it for sideloading (SideStore, AltStore, Sideloadly):
#   ios/scripts/ipa.sh [output folder]
# It is left unsigned on purpose: the sideloading app signs it with its owner's own Apple ID.
set -e
cd "$(dirname "$0")/.."
out="${1:-build}"; mkdir -p "$out"; out="$(cd "$out" && pwd)"
xcodebuild -project HarborPhone.xcodeproj -scheme Harbor -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= build > "$out/build.log" 2>&1 \
  || { grep -E 'error:' "$out/build.log" | sort -u | head -20; exit 1; }
app=DerivedData/Build/Products/Release-iphoneos/Harbor.app
# A released app must not have the switches that stand in for the service and its sign-ins.
if strings - "$app/Harbor" | grep -q HARBOR_DEVELOPMENT_BUILD; then echo "this build still has its test switches" >&2; exit 1; fi
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Info.plist")
work=$(mktemp -d); mkdir "$work/Payload"; cp -R "$app" "$work/Payload/"
# The film engine is linked into the app; what Xcode leaves in Frameworks are empty shells that say
# they need iOS 100, each of which would have to be signed.
if otool -L "$app/Harbor" | grep -q @rpath; then echo "the app needs a library from its Frameworks folder" >&2; exit 1; fi
rm -rf "$work/Payload/Harbor.app/Frameworks"
(cd "$work" && zip -qry "Harbor-$version.ipa" Payload); mv "$work/Harbor-$version.ipa" "$out/"
echo "$out/Harbor-$version.ipa"
