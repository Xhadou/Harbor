#!/bin/sh
# Builds Harbor.app for the Mac this runs on.
#
# The release pipeline in .github/workflows/tauri-build.yml builds for every Mac
# back to macOS 15, which needs an mpv built against an old SDK. This script is
# the local shortcut: it links whatever mpv Homebrew installed here, so the app
# it produces is only promised to run on this macOS version or newer.
#
# Needs: pnpm, the Rust toolchain, and `brew install mpv pkgconf`.
# To sign with your own certificate instead of an ad-hoc signature:
#   APPLE_SIGNING_IDENTITY="Apple Development: Your Name (TEAMID)" sh scripts/mac-build.sh
set -eu
cd "$(dirname "$0")/.."

TARGET="$(rustc -vV | sed -n 's/^host: //p')"
FRAMEWORKS="$PWD/src-tauri/target/mac-frameworks"
HOST_OS="$(sw_vers -productVersion | cut -d. -f1).0"

# Homebrew's mpv targets the installed macOS, above the ceiling a public
# release accepts. Lifting it is only right for a build that stays on this Mac.
export HARBOR_MACOS_MINIMUM_CEILING=99

rm -rf "$FRAMEWORKS"
# The end of this script leaves the mpv sidecar as a link to the installed mpv
# (that is what `pnpm tauri dev` needs). Staging copies mpv onto that path and
# refuses to copy a file onto itself, so drop the link first.
MPV_SIDECAR="src-tauri/binaries/mpv-$TARGET"
if [ -L "$MPV_SIDECAR" ]; then unlink "$MPV_SIDECAR"; fi
python3 scripts/macos-bundle-libmpv.py prepare \
  --frameworks "$FRAMEWORKS" \
  --config "$FRAMEWORKS/tauri-libmpv.json" \
  --target "$TARGET"

# The full edition stages a Java runtime for Android extensions; the Mac edition skips it. Staged
# here so that a restage during the build can't put read-only files back after the step below.
HARBOR_EDITION="${HARBOR_EDITION:-mac}" node scripts/capstan-stage.mjs

# The fetched sidecars and the staged Java runtime contain read-only files. The
# build copies them next to the binary and cannot overwrite its own earlier
# copies, and the bundler stops at the first one when it clears extended
# attributes. Make the sources and any earlier copies writable.
# A sidecar that is a link to a Homebrew binary is copied read-only as well;
# turn it into a writable copy of its own.
for bin in src-tauri/binaries/*-"$TARGET"; do
  if [ -L "$bin" ]; then
    cp -L "$bin" "$bin.copy" && chmod u+wx "$bin.copy" && mv -f "$bin.copy" "$bin"
  fi
done
OUT="src-tauri/target/$TARGET/release"
chmod -R u+w src-tauri/binaries src-tauri/resources/capstan "$OUT/resources" 2>/dev/null || true
find "$OUT" -maxdepth 1 -type f ! -perm -u+w -exec chmod u+w {} + 2>/dev/null || true
rm -rf "$OUT/bundle/macos"

# The app ships GPL software: write the notices for what this build takes, before the frontend is
# built, so Settings and the app's Resources carry the same file.
python3 scripts/mac-third-party.py notices --frameworks "$FRAMEWORKS" --out src/assets/licenses/mac-app.txt
NOTICES='{"bundle":{"resources":{"THIRD-PARTY-NOTICES.txt":null,"../src/assets/licenses/mac-app.txt":"licenses/THIRD-PARTY-NOTICES.txt"}}}'

export HARBOR_MACOS_FRAMEWORKS_DIR="$FRAMEWORKS"
export HARBOR_MACOS_LIB_DIR="$FRAMEWORKS/link"

# The second config lowers the advertised minimum to this Mac's own release, so
# the app opens here even when a library was built against a newer point SDK.
pnpm tauri build --bundles app --target "$TARGET" \
  --config "$FRAMEWORKS/tauri-libmpv.json" \
  --config "$NOTICES" \
  --config "{\"bundle\":{\"macOS\":{\"minimumSystemVersion\":\"$HOST_OS\"}}}"

# Staging rewrote the mpv sidecar, and Homebrew-built ffmpeg and ffprobe ones, to
# load their libraries from inside the bundle, which `pnpm tauri dev` cannot use.
# Point them back at the installed tools. A static ffmpeg was left as it was.
# mpv stays a link (staging above unlinks it). ffmpeg and ffprobe become writable
# copies: `pnpm tauri dev` copies them next to its binary with the source's
# permissions, and a read-only Homebrew file left it unable to replace its own
# copy on the next run ("Permission denied").
if command -v mpv >/dev/null 2>&1; then
  ln -sf "$(command -v mpv)" "src-tauri/binaries/mpv-$TARGET"
fi
for tool in ffmpeg ffprobe; do
  sidecar="src-tauri/binaries/$tool-$TARGET"
  if otool -l "$sidecar" 2>/dev/null | grep -q "@executable_path/../Frameworks" &&
    command -v "$tool" >/dev/null 2>&1; then
    cp -f "$(command -v "$tool")" "$sidecar.copy" && chmod u+wx "$sidecar.copy" &&
      mv -f "$sidecar.copy" "$sidecar"
  fi
done

echo "Built src-tauri/target/$TARGET/release/bundle/macos/Harbor.app"
echo "Install it with: sh scripts/mac-install.sh"
