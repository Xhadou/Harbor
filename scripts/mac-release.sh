#!/bin/sh
# Builds both editions of the Mac app from this checkout and makes every file of a release.
# It publishes nothing: the files are checked and listed, ready to be uploaded to the tag v<version>.
#
#   APPLE_SIGNING_IDENTITY="…" sh scripts/mac-release.sh [output folder] [notes.md]
#
#   output folder            src-tauri/target/mac-release; has to be empty or not there yet
#   notes.md                 what the in-app update says has changed; the same in both feeds
#   APPLE_SIGNING_IDENTITY   the certificate's name as `security find-identity -v` shows it
#   HARBOR_UPDATER_KEY       ~/.tauri/harbor-mac-updater.key; its public half is in
#                            tauri.macos.conf.json
#   HARBOR_MAL_CLIENT_ID     the public id MyAnimeList signs in with; otherwise VITE_MAL_CLIENT_ID
#                            in .env.local. Both editions get the same one.
#
# Needs what mac-build.sh and package-app.sh need, `pnpm install` and `pnpm run setup:binaries`.
#
# WHEN ONLY ONE EDITION HAS CHANGED, a release still needs both, so run this all the same: it
# builds the other one again under the new number. Every app reads its feed from
# releases/latest/download/, which is the newest release alone. Without latest.json there the React
# apps find no updates, without latest-swift.json the Swift ones don't. The feed of the release
# before, copied over, is no way out: it names an older version, which switching editions refuses
# and Swift's list of versions takes for a forgery. And if React's image were missing, React's list
# of earlier versions would offer Harbor.dmg in its place.
#
# Releases of the iPhone, Windows and TV apps are published with --latest=false. A newest release
# without these feeds would cut every Mac off from updates.
set -eu
cd "$(dirname "$0")/.."
fail() { echo "[release] $1" >&2; exit 1; }

OUT="${1:-src-tauri/target/mac-release}"
NOTES="${2:-}"
VERSION="$(node -p 'require("./package.json").version')"

# ---------------------------------------------------------------- before anything is built

[ -n "${APPLE_SIGNING_IDENTITY:-}" ] || fail "set APPLE_SIGNING_IDENTITY"
export APPLE_SIGNING_IDENTITY
security find-identity -v -p codesigning | grep -qF "\"$APPLE_SIGNING_IDENTITY\"" || fail "the keychain has no such identity"
[ -f "${HARBOR_UPDATER_KEY:-$HOME/.tauri/harbor-mac-updater.key}" ] || fail "no updater key"
[ -z "$NOTES" ] || [ -f "$NOTES" ] || fail "no notes at $NOTES"
[ "$(node -p 'require("./src-tauri/tauri.conf.json").version')" = "$VERSION" ] ||
  fail "package.json and tauri.conf.json have different versions"
clean() { [ -z "$(git status --porcelain)" ] || fail "$1"; }
clean "this checkout has changes or files that aren't committed"
# The notices send people to this tag for the source.
if TAGGED="$(git rev-parse --verify --quiet "v$VERSION^{commit}")"; then
  [ "$TAGGED" = "$(git rev-parse HEAD)" ] || fail "v$VERSION is already the tag of another commit"
fi
# setup:binaries fetches an ffmpeg for Intel, which doesn't start here without Rosetta. Homebrew's
# is the one to ship: mac-build.sh gives it the libraries that are in the app anyway.
for tool in ffmpeg ffprobe yt-dlp; do
  sidecar="src-tauri/binaries/$tool-aarch64-apple-darwin"
  lipo "$sidecar" -verify_arch arm64 2>/dev/null ||
    fail "$sidecar is missing or not made for Apple Silicon (for ffmpeg and ffprobe, copy Homebrew's)"
done
mkdir -p "$OUT"
[ -z "$(ls -A "$OUT")" ] || fail "$OUT is not empty"
OUT="$(cd "$OUT" && pwd)"

# What would make a test build of either edition, or pack something else.
unset HARBOR_TEST_PACKAGE HARBOR_DRIVE HARBOR_BUILD HARBOR_VERSION HARBOR_EDITION HARBOR_APP \
  HARBOR_UPDATE_URL HARBOR_UPDATE_KEY HARBOR_UPDATE_LIST HARBOR_UPDATE_DOWNLOADS HARBOR_UPDATE_OTHER
if { env; cat .env .env.local .env.production .env.production.local 2>/dev/null; } |
  grep -qE '^VITE_[A-Z_]+=.*(localhost|127\.0\.0\.1)'; then
  fail "a VITE_ setting points at this Mac (the environment or a .env file)"
fi
MAL="${HARBOR_MAL_CLIENT_ID:-$(sed -n 's/^VITE_MAL_CLIENT_ID=//p' .env.local 2>/dev/null | tr -d "\"'" | tail -1)}"
if [ -n "$MAL" ]; then
  export HARBOR_MAL_CLIENT_ID="$MAL" VITE_MAL_CLIENT_ID="$MAL"
else
  echo "[release] no MyAnimeList client id: neither edition will offer that sign-in" >&2
fi

# ---------------------------------------------------------------- both editions

HARBOR_BUNDLE_ID=app.harbor.mac macos/scripts/package-app.sh
sh scripts/mac-build.sh
clean "building changed files of this checkout, so its source is not the app's"

export HARBOR_OUT="$OUT"
for edition in swift react; do
  sh scripts/mac-dmg.sh "$edition"
  sh scripts/mac-update-artifacts.sh "$edition" "$NOTES"
done

# ---------------------------------------------------------------- check and list

node scripts/mac-release-check.mjs "$OUT"
echo "[release] v$VERSION, from $(git rev-parse --short HEAD), in $OUT:"
(cd "$OUT" && for file in *; do
  printf '%s  %6s  %s\n' "$(shasum -a 256 "$file" | cut -d' ' -f1)" "$(du -h "$file" | cut -f1 | tr -d ' ')" "$file"
done)
