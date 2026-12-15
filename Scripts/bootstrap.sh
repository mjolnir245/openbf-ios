#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/environment.sh"
mkdir -p "$PHONE_ROOT/.build"/{toolchain,logs}
cd "$PHONE_ROOT/.build/toolchain"
if [[ ! -x "$CARGO_HOME/bin/rustup" ]]; then
    [[ "$(uname -m)" == arm64 ]] || { echo "Run on Apple silicon." >&2; exit 1; }
    url=https://static.rust-lang.org/rustup/archive/1.29.3/aarch64-apple-darwin/rustup-init
    curl --proto '=https' -fsSL --retry 3 "$url" -o rustup-init
    echo '63752a1919a3a4793173ec70f8f212621a7ce38ba6a246095984482f4de20f9f  rustup-init' | shasum -a 256 -c -
    chmod +x rustup-init
    ./rustup-init -y --no-modify-path --profile minimal --default-toolchain none
fi
cd "$PHONE_ROOT/.build/OpenBF/engine"
if rustup toolchain list | grep -q "^$RUSTUP_TOOLCHAIN-" &&
   rustup target list --installed | grep -qx aarch64-apple-ios &&
   rustup target list --installed | grep -qx aarch64-apple-ios-sim &&
   cargo fetch --frozen --target aarch64-apple-darwin --target aarch64-apple-ios-sim --target aarch64-apple-ios; then
    exit 0
fi
rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal --component rustfmt \
    --target aarch64-apple-ios-sim --target aarch64-apple-ios --no-self-update
cargo fetch --locked --target aarch64-apple-darwin --target aarch64-apple-ios-sim --target aarch64-apple-ios
