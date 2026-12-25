#!/bin/sh
# Checks the Windows build's Rust code from a Mac, with the features it ships with.
#   sh scripts/windows-check.sh [cargo arguments, for example --tests]
#
# Needs `rustup target add x86_64-pc-windows-msvc`, `cargo install cargo-xwin` and
# `brew install llvm`. The first run downloads Microsoft's headers and libraries, about 1 GB.
set -eu
cd "$(dirname "$0")/.."
PATH="/opt/homebrew/opt/llvm/bin:$PATH"
export PATH XWIN_ARCH=x86_64
# A check bundles nothing, so the files a bundle carries need not be there.
export TAURI_CONFIG='{"bundle":{"externalBin":[],"resources":[]}}'
exec cargo xwin check --manifest-path src-tauri/Cargo.toml --target x86_64-pc-windows-msvc \
  --no-default-features --features plugins,silero-vad "$@"
