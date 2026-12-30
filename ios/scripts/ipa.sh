#!/bin/sh
# Builds Harbor for a real iPhone and packs it for sideloading (SideStore, AltStore, Sideloadly):
#   ios/scripts/ipa.sh [output folder]
# It is left unsigned on purpose: the sideloading app signs it with its owner's own Apple ID.
# HARBOR_MAL_CLIENT_ID is the public id MyAnimeList signs in with; otherwise VITE_MAL_CLIENT_ID in .env.local.
# A release also takes `ios/scripts/third-party.py source`, the source it is offered with.
set -e
cd "$(dirname "$0")/.."
out="${1:-build}"; mkdir -p "$out"; out="$(cd "$out" && pwd)"
python3 scripts/third-party.py check
mal=${HARBOR_MAL_CLIENT_ID:-$(sed -n 's/^VITE_MAL_CLIENT_ID=//p' ../.env.local 2>/dev/null | tr -d "\"'" | tail -1)}
[ -n "$mal" ] || echo "no MyAnimeList client id: the app will not offer that sign-in" >&2
xcodebuild -project HarborPhone.xcodeproj -scheme Harbor -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= HARBOR_MAL_CLIENT_ID="$mal" build > "$out/build.log" 2>&1 \
  || { grep -E 'error:' "$out/build.log" | sort -u | head -20; exit 1; }
app=DerivedData/Build/Products/Release-iphoneos/Harbor.app
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Info.plist")
work=$(mktemp -d); mkdir "$work/Payload"; cp -R "$app" "$work/Payload/"
# The film engine is linked into the app; what Xcode leaves in Frameworks are empty shells that say
# they need iOS 100, each of which would have to be signed.
if otool -L "$app/Harbor" | grep -q @rpath; then echo "the app needs a library from its Frameworks folder" >&2; exit 1; fi
rm -rf "$work/Payload/Harbor.app/Frameworks"
# The names for a debugger, and with them the folders it was built in. The one in DerivedData keeps them.
xcrun strip -Sx "$work/Payload/Harbor.app/Harbor"
python3 scripts/check-ipa.py "$work/Payload/Harbor.app"
name="Harbor-iPhone-$version.ipa"; rm -f "$out/$name"
(cd "$work" && zip -qryX "$name" Payload); mv "$work/$name" "$out/"; rm -rf "$work"
echo "$out/$name"
