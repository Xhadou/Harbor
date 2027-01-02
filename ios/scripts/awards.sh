#!/bin/sh
# The awards' marks and their wreath for the app's bundle, as the Mac app has them (build-app.sh): awards.sh <to>.
# iOS reads no SVG from a file, so those are drawn as pictures.
set -e
repo="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "$1/awards"
for f in $(grep -o '"logo": "[^"]*"' "$repo/macos/Harbor/Lists/lists.json" | cut -d'"' -f4 | sort -u); do
  from="$repo/public/awards/$f"
  [ -f "$from" ] || continue
  case "$f" in
    *.svg) sips -s format png -Z 480 "$from" --out "$1/awards/${f%.svg}.png" > /dev/null ;;
    *) cp "$from" "$1/awards/" ;;
  esac
done
{
  echo '<svg xmlns="http://www.w3.org/2000/svg" width="2000" height="1682" viewBox="0 0 2000 1682"><g transform="translate(0 -159.2)">'
  grep -o ' d="[^"]*"' "$repo/src/components/icons/laurel.tsx" | sed 's|.*|<path&/>|'
  echo '</g></svg>'
} > "$1/laurel.svg"
sips -s format png -Z 600 "$1/laurel.svg" --out "$1/laurel.png" > /dev/null
rm "$1/laurel.svg"
