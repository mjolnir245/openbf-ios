#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/environment.sh"
case "${1:-iphonesimulator}" in
    iphonesimulator) target=aarch64-apple-ios-sim ;;
    iphoneos) target=aarch64-apple-ios ;;
    *) echo "Select an iPhone or Apple silicon iPhone simulator." >&2; exit 1 ;;
esac
cd "$PHONE_ROOT/.build/OpenBF/engine"
if [[ ! -x "$CARGO_HOME/bin/cargo" ]]; then
    echo "error: Run bash Setup.command in the project folder once." >&2
    exit 1
fi
# Build scripts and proc macros run on the Mac. The target selects the iOS
# SDK for the engine and its C dependencies. Do not leak Xcode linker flags.
unset SDKROOT TOOLCHAINS CFLAGS CXXFLAGS CPPFLAGS LDFLAGS MACOSX_DEPLOYMENT_TARGET
unset ARCHS CC CXX LD AR RANLIB
cargo rustc --frozen -p openbf_ios --lib --target "$target" --release -- --print native-static-libs
