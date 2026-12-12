#!/usr/bin/env bash
# Build overlay/oldbrowser/compat with Chromium's own clang + lld for x86_64 / OS X 10.10,
# run its test under Rosetta, and audit the resulting binary's load commands.
# Usage: scripts/test-compat.sh [checkout-root]
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="${1:-$HOME/chromium-build/chromium}"
CLANG="$ROOT/src/third_party/llvm-build/Release+Asserts/bin/clang"
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
OUT="$(mktemp -d)"
C="$REPO/overlay/oldbrowser/compat"

"$CLANG" -target x86_64-apple-macos10.10 -isysroot "$SDK" -fuse-ld=lld -O2 -Wall \
  -Wno-unguarded-availability -Wno-unguarded-availability-new \
  -framework IOKit -framework Foundation -framework CoreFoundation \
  -o "$OUT/compat_test" "$C/compat_mac.c" "$C/compat_constants.c" "$C/compat_constants_objc.m" \
  "$C/compat_mac_test.c"

# The test binary must not import the shimmed symbols from libSystem.
if dyld_info -imports "$OUT/compat_test" | grep -E '\b_(clock_gettime|getentropy|os_unfair_lock_lock|kIOMainPortDefault|__ulock_wait|__ulock_wake|task_create_identity_token)\b'; then
  echo "FAIL: shimmed symbol still imported from libSystem"; exit 1
fi
arch -x86_64 "$OUT/compat_test"
# ObjC backfill: force our implementations over Apple's and exercise them.
# Compile and link separately, as Chromium does (a combined ARC compile+link
# below 10.11 makes the driver ask for libarclite).
for f in compat_objc compat_objc_test; do
  "$CLANG" -target x86_64-apple-macos10.10 -isysroot "$SDK" -fobjc-arc -O1 -c \
    "$C/$f.m" -o "$OUT/$f.o"
done
"$CLANG" -target x86_64-apple-macos10.10 -isysroot "$SDK" -fuse-ld=lld \
  -framework AppKit -framework QuartzCore -framework CoreServices \
  -framework AVFoundation -o "$OUT/compat_objc_test" \
  "$OUT/compat_objc.o" "$OUT/compat_objc_test.o"
OLDBROWSER_FORCE_BACKFILL=1 arch -x86_64 "$OUT/compat_objc_test" 2> "$OUT/objc_stderr.txt"
cat "$OUT/objc_stderr.txt"
# On a macOS 11+ host the runtime must not see our UTType beside Apple's (the
# class is registered as OBUTType; only the linker symbols are named UTType).
if grep -q "implemented in both" "$OUT/objc_stderr.txt"; then
  echo "FAIL: duplicate ObjC class registered"; exit 1
fi
# The UTType class and constants must come from our image, not the framework.
if dyld_info -imports "$OUT/compat_objc_test" | grep -E '\b_(OBJC_CLASS_\$_UTType|UTTypeUTF8PlainText|UTTagClassMIMEType)\b'; then
  echo "FAIL: UTType still imported from UniformTypeIdentifiers"; exit 1
fi
nm "$OUT/compat_objc.o" | grep ' S _OBJC_CLASS_[$]_UTType$' >/dev/null || {
  echo "FAIL: _OBJC_CLASS_\$_UTType alias not defined in compat_objc.o"; exit 1; }

# C framework shims must at least compile and link for 10.10.
"$CLANG" -target x86_64-apple-macos10.10 -isysroot "$SDK" -c -Wall \
  -Wno-unguarded-availability -Wno-unguarded-availability-new \
  "$C/compat_frameworks.c" -o "$OUT/compat_frameworks.o"

python3 "$REPO/scripts/audit-binary.py" "$OUT"
