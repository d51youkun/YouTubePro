#!/bin/bash
# Canonical build for YouTubeProAddOn.dylib. Used by the auto-update
# workflow (macOS + iPhoneOS SDK) and for local builds (Linux + the
# .tbd stubs in tools/stubs). Do not compile the add-on with ad-hoc
# flags or ad-hoc stubs: 1.9.4 shipped with _NSTemporaryDirectory
# attributed to libSystem because a hand-written stub listed it there,
# and the app crashed at launch. The stubs in tools/stubs are the only
# sanctioned local ones, and tools/verify_addon.py runs on the result
# either way.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-YouTubeProAddOn.dylib}"

COMMON=(-arch arm64 -miphoneos-version-min=15.0 -dynamiclib -O2
        -fstack-protector-strong
        -install_name @rpath/YouTubeProAddOn.dylib
        -o "$OUT" src/YouTubeProAddOn.c
        -framework Foundation -framework UIKit)

SDK=""
if command -v xcrun >/dev/null 2>&1; then
    SDK="$(xcrun --sdk iphoneos --show-sdk-path 2>/dev/null || true)"
fi

if [ -n "$SDK" ] && [ -d "$SDK" ]; then
    echo "compiling add-on with iPhoneOS SDK: $SDK"
    clang "${COMMON[@]}" -isysroot "$SDK"
else
    echo "compiling add-on with local stubs: tools/stubs"
    clang -target arm64-apple-ios15.0 -fuse-ld=lld "${COMMON[@]}" \
        -F tools/stubs -L tools/stubs -lobjc -lSystem
fi

python3 tools/verify_addon.py "$OUT"
