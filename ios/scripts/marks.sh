#!/bin/sh
# The streaming services' marks for the app's bundle, as the Mac app has them (build-app.sh): marks.sh <kept> <to>.
# iOS reads no SVG from a file, so each is drawn once, at three times the size it is shown at, and kept till it changes.
set -e
from="$(cd "$(dirname "$0")/../../public/services" && pwd)"
mkdir -p "$1" "$2"
for f in "$from"/*.svg "$from"/hidive.png "$from"/kanopy.png; do
  name=$(basename "${f%.*}"); to="$1/$name.png"
  [ "$to" -nt "$f" ] && [ "$to" -nt "$0" ] && continue
  copy="$1/part.${f##*.}"
  # BritBox's clip cuts all but its first letter off here; no other mark has one.
  case "$f" in *.svg) sed 's/clip-path="[^"]*"//' "$f" > "$copy" ;; *) cp "$f" "$copy" ;; esac
  sips -s format png -Z 480 "$copy" --out "$to" > /dev/null
  # The one with an empty edge around it.
  [ "$name" = hidive ] && sips -c 124 480 "$to" > /dev/null
  rm "$copy"
done
for f in "$1"/*.png; do name=$(basename "$f" .png); [ -e "$from/$name.svg" ] || [ -e "$from/$name.png" ] || rm "$f"; done
rsync -a --delete --exclude "part.*" "$1/" "$2/"
