#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE_BASE="/tmp/vikunja-test-cache"
mkdir -p "$CACHE_BASE/tmp" "$CACHE_BASE/clang" "$CACHE_BASE/swiftpm"

export TMPDIR="$CACHE_BASE/tmp"
export CLANG_MODULE_CACHE_PATH="$CACHE_BASE/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$CACHE_BASE/swiftpm"

if [[ -z "${SDKROOT:-}" ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]] && [[ ! -d "/Applications/Xcode.app" ]]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi

EXTRA_FLAGS=()
TESTING_PLUGIN="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [[ -f "$TESTING_PLUGIN" ]]; then
    EXTRA_FLAGS+=(-Xswiftc -load-plugin-library -Xswiftc "$TESTING_PLUGIN")
fi

cd "$ROOT_DIR"
swift test --disable-sandbox "${EXTRA_FLAGS[@]}"
