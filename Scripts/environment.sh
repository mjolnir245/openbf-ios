#!/bin/bash
# Keep the cross compiler and its cache isolated from the user's Rust setup.
PHONE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export CARGO_HOME="$PHONE_ROOT/.build/toolchain/cargo"
export RUSTUP_HOME="$PHONE_ROOT/.build/toolchain/rustup"
export CARGO_TARGET_DIR="$PHONE_ROOT/.build/cargo"
export PATH="$CARGO_HOME/bin:/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
export RUSTUP_TOOLCHAIN=1.100.0
export IPHONEOS_DEPLOYMENT_TARGET=17.0
export CARGO_PROFILE_RELEASE_DEBUG=0
export CARGO_INCREMENTAL=0
export CARGO_BUILD_JOBS=6
