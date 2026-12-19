#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../lib/common.sh"
OUT="$VZ_BUILD_ROOT/guest-store"
mkdir -p "$OUT"
for arch in x86_64 arm64 arm64e; do
    xcrun --sdk macosx clang -arch "$arch" -dynamiclib -fobjc-arc -fblocks \
        -Wall -Wextra -Werror -Wno-unused-function -mmacosx-version-min=12.0 \
        -framework Foundation "$VZ_REPO_ROOT/vz/guest/AMSStoreCompat.m" \
        -o "$OUT/AMSStoreCompat.$arch.dylib"
done
xcrun lipo -create "$OUT/AMSStoreCompat.x86_64.dylib" \
    "$OUT/AMSStoreCompat.arm64.dylib" "$OUT/AMSStoreCompat.arm64e.dylib" \
    -output "$OUT/AMSStoreCompat.dylib"
codesign --force --sign - "$OUT/AMSStoreCompat.dylib"
codesign --verify --strict "$OUT/AMSStoreCompat.dylib"
