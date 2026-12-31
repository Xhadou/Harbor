#!/bin/bash
# Builds the native app in release and assembles "Harbor Native.app".
#   macos/scripts/build-app.sh [output folder]     (default: macos/Harbor/.build/app)
# Its own bundle id (app.harbor.mac.native; HARBOR_BUNDLE_ID makes a separate test copy), storage and keychain service, so it never touches the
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

# Test builds read the HARBOR_… switches (HarborEnvironment.current); package-app.sh asks for one
# that doesn't. HARBOR_DRIVE=1 lets a test build be driven from a file (Shell/DevDrive.swift).
# HARBOR_BUILD=debug builds in seconds after a small change; only for looking at it here.
flags=(-c "${HARBOR_BUILD:-release}" --package-path "$pkg")
[ -n "${HARBOR_SHIPPING:-}" ] || flags+=(-Xswiftc -DHARBOR_DEV)
[ -z "${HARBOR_SHIPPING:-}" ] && [ -n "${HARBOR_DRIVE:-}" ] && flags+=(-Xswiftc -DHARBOR_DRIVE)
swift build "${flags[@]}" --product HarborApp
bin="$(swift build "${flags[@]}" --show-bin-path)/HarborApp"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Harbor Native"
# The Dock's icon follows light and dark by itself; the icns is for the places that know one icon only.
xcrun actool "$macos/icon/AppIcon.icon" --compile "$app/Contents/Resources" --app-icon AppIcon --platform macosx --target-device mac \
  --minimum-deployment-target 26.0 --output-partial-info-plist /dev/null --output-format human-readable-text > /dev/null
[ -f "$app/Contents/Resources/Assets.car" ] || { echo "[build] no icon was made" >&2; exit 1; }
cp "$macos/icon/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"

mkdir "$app/Contents/Resources/Strings"
for f in "$pkg"/Strings/??.json; do cp "$f" "$app/Contents/Resources/Strings/"; done

# The pictures of televisions and speakers in the cast menu.
cp -R "$repo/src/assets/cast-icons" "$app/Contents/Resources/CastIcons"

# What is heard as a profile opens.
cp -R "$pkg/Sounds" "$app/Contents/Resources/Sounds"

# The profile pictures the other apps offer, by the paths the roster stores.
mkdir -p "$app/Contents/Resources/avatars" "$app/Contents/Resources/kids/avatars"
cp "$repo"/public/avatars/*.webp "$app/Contents/Resources/avatars/"
cp "$repo"/public/kids/avatars/kid-*.webp "$app/Contents/Resources/kids/avatars/"

# The icons the Dock can wear.
cp -R "$repo/src/assets/app-icons" "$app/Contents/Resources/app-icons"

# The pictures of well-known addons, at the largest size they are shown in; Harbor's coast stands behind an addon without one.
mkdir "$app/Contents/Resources/addon-logos"
for f in torrentio torbox realdebrid alldebrid premiumize debridlink comet mediafusion aiostreams opensubtitles anime-kitsu streaming-catalogs easynews local-files; do
  sips -s format png -Z 256 "$repo"/src/assets/addon-logos/$f.* --out "$app/Contents/Resources/addon-logos/$f.png" >/dev/null
done
cp "$repo"/src/assets/{coastline,elfhosted}.svg "$app/Contents/Resources/addon-logos/"

# The marks of the subtitle sources.
mkdir "$app/Contents/Resources/sources"
cp "$repo"/src/assets/{opensubtitles,wyzie,stremio-wordmark}.png "$repo"/src/assets/service-logos/{subdl,subsource}.png "$app/Contents/Resources/sources/"
# The lists, awards, studios and networks Discover shows: the released app's own files.
lists="$app/Contents/Resources/Lists"
mkdir -p "$lists/logos" "$lists/awards"
# Anime's mark in the sidebar, by Three musketeers from Flaticon (credited in Settings, Licenses).
cp "$repo"/src/assets/service-logos/anime-flaticon.png "$lists/"
cp "$pkg"/Lists/{lists,sports}.json "$repo"/src/data/curated/*.json "$repo"/src/data/film-registry/*.json "$repo"/src/data/awards.json "$repo"/src/data/criterion-spine.json \
  "$repo"/src/lib/providers/tmdb/brand-index.json "$repo"/src/lib/providers/tmdb/brand-index-top.json "$lists/"
cp "$repo"/src/data/{crunchyroll-awards,taaf-awards,japan-media-arts-awards,r-anime-awards,animation-kobe-awards,anime-award-ids}.json "$lists/"
# Sports: Harbor's own neutral pictures. League and team marks are loaded, never packed.
mkdir -p "$lists/sports"
cp "$repo"/public/sports/hero-photos/*.webp "$lists/sports/"
# The marks of the streaming services, and of the ones Kitsu links to (AnimeDetails.mark).
mkdir -p "$lists/services"
cp "$repo"/public/services/*.{svg,png} "$repo"/src/assets/{mal,anilist,simkl,trakt}.png "$repo"/src/assets/trakt.svg "$lists/services/"
cp "$repo"/src/assets/publicmetadb.svg "$repo"/src/assets/addon-logos/letterboxd.png "$lists/services/"
cp "$repo/src/assets/snip404.svg" "$lists/"
# The pictures of the steps to a TMDB and a TheTVDB key.
mkdir -p "$lists/guides"
cp "$repo"/src/assets/tmdb-guide/*.png "$repo"/src/assets/tvdb-guide/*.png "$lists/guides/"
sips -s format png "$repo/src/assets/tmdb-guide/tmdbfinal.gif" --out "$lists/guides/tmdbfinal.png" > /dev/null
# The marks of the services that rate titles (icons/rt-fresh.tsx, rt-rotten.tsx, mal-logo.tsx).
cp -R "$pkg/Lists/scores" "$lists/"
cp "$repo"/src/assets/addon-logos/{letterboxd,mdblist,tmdb}.png "$repo"/src/assets/service-logos/metacritic.png "$repo"/src/assets/{simkl,stremio}.png "$repo"/src/assets/trakt.svg "$lists/scores/"
mkdir -p "$lists/ai"
cp "$repo"/src/assets/ai-logos/* "$lists/ai/"
cp "$repo"/src/assets/curated/* "$repo"/src/assets/awards/nyt-logo.svg "$lists/logos/"
for f in $(grep -o '"logo": "[^"]*"' "$pkg/Lists/lists.json" | cut -d'"' -f4 | sort -u); do
  [ -f "$repo/public/awards/$f" ] && cp "$repo/public/awards/$f" "$lists/awards/"
done
# The wreath around an award's mark is drawn in the page there; here it is a picture in one colour.
{
  echo '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 2000 1682"><g transform="translate(0 -159.2)">'
  grep -o ' d="[^"]*"' "$repo/src/components/icons/laurel.tsx" | sed 's|.*|<path&/>|'
  echo '</g></svg>'
} > "$lists/laurel.svg"

# What Settings compares: a frame with each shader and without, and the pan motion smoothing is shown on.
cp -R "$repo/public/shader-demos" "$app/Contents/Resources/shader-demos"
sips -s format jpeg -s formatOptions 82 "$repo/src/assets/settings-preview/harbor-coast-anime.png" --out "$app/Contents/Resources/shader-demos/harbor-coast-anime.jpg" > /dev/null

# A voyage's boat, and the course it draws.
mkdir "$lists/voyage"
cp "$repo/src/assets/lottie/voyage-boat.json" "$repo/src/assets/voyage/course.svg" "$lists/voyage/"

# The marks beside the names in Settings, Licenses, and the pictures its samples stand on.
mkdir "$lists/credits" "$lists/samples"
cp "$repo"/src/assets/{crowdin-mark,stremio-addons-net,simkl,anilist,mal,opensubtitles,wyzie,stremio,cloudflare}.png "$repo"/src/assets/{trakt,publicmetadb}.svg \
  "$repo"/src/assets/addon-logos/{tmdb,anime-kitsu,omdb,rpdb,mdblist,letterboxd,realdebrid,premiumize,torbox,debridlink,easynews,aiostreams}.png "$repo"/src/assets/addon-logos/{tvdb,fanarttv}.svg \
  "$repo"/src/assets/addon-logos/alldebrid.webp "$repo"/src/assets/ai-logos/{openrouter,groq,jina}.png "$repo"/src/assets/oss-logos/{mpv,ffmpeg,rust}.png \
  "$repo"/src/assets/service-logos/{anime-flaticon,imdb,rottentomatoes,metacritic,espn,subdl,subsource,gestdown,aniskip,theintrodb,introdb,skipdb,plex,jellyfin,emby,roku,discord,telegram}.png \
  "$repo"/src/assets/service-logos/{chromecast,airplayvideo,dlna}.svg "$lists/credits/"
cp "$repo"/src/assets/settings-preview/{the-general-poster,the-general-still,namakura-gatana}.webp "$lists/samples/"

# Subtitle fonts (scripts/fetch-fonts.mjs); without them the system's stand in.
mkdir "$app/Contents/Resources/Fonts"
for f in "$repo"/src-tauri/fonts/*.ttf "$repo"/src-tauri/fonts/*.otf "$repo"/src-tauri/fonts/LICENSE*; do
  [ -f "$f" ] && cp "$f" "$app/Contents/Resources/Fonts/"
done

# What plugins run inside (scripts/native-plugins.mjs).
cp -R "$pkg/Plugins" "$app/Contents/Resources/Plugins"

# The texts Settings shows; the notices of what a release holds come with it (package-app.sh).
mkdir "$app/Contents/Resources/licenses"
for l in Harbor GPL-3.0-or-later GPL-2.0-or-later LGPL-2.1-or-later Apache-2.0 MIT BSD-2-Clause BSD-3-Clause ISC settings-artwork; do
  cp "$repo/src/assets/licenses/$l.txt" "$app/Contents/Resources/licenses/"
done

# MyAnimeList signs in with an app of the build's own; its public id comes from the environment.
mal=""
[ -n "${HARBOR_MAL_CLIENT_ID:-}" ] && mal="<key>HarborMalClientId</key><string>$HARBOR_MAL_CLIENT_ID</string>"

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
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.entertainment</string>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  $mal
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
</dict>
</plist>
PLIST

identity="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ { print $2; exit }')"
codesign --force --sign "${identity:--}" --timestamp=none "$app"
echo "built $app (signed by ${identity:-ad hoc})"
