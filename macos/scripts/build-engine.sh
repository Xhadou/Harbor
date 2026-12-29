#!/bin/bash
# Builds the Rust helpers (macos/HarborEngine) into the static library the HarborEngine target of
# macos/Harbor links: macos/HarborEngine/lib/libharbor_engine.a.
#
#   build-engine.sh           the library
#   build-engine.sh --tests   also the torrent seeder HarborEngineTests plays from
#
# HARBOR_ENGINE_JOBS sets how many jobs cargo runs (6).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
jobs="${HARBOR_ENGINE_JOBS:-6}"
lib="$here/HarborEngine/lib"
cd "$here/HarborEngine"

cargo rustc --release --locked -j "$jobs" --lib --crate-type staticlib
mkdir -p "$lib"
cp target/release/libharbor_engine.a "$lib/new.a"
mv "$lib/new.a" "$lib/libharbor_engine.a"

if [ "${1:-}" = "--tests" ]; then
  cargo build --locked -j "$jobs" --example loopback_seed
  cp target/debug/examples/loopback_seed "$lib/loopback_seed"
fi

# SwiftPM does not notice a changed library. Compiling this file again makes it link again.
touch "$here/Harbor/Sources/CHarborEngine/link.c"
ls -lh "$lib/libharbor_engine.a" | awk '{ print $9 ": " $5 }'
