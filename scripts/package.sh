#!/usr/bin/env bash
# Package a built Chromium.app into a .dmg that OS X 10.10/10.11 can open.
# Usage: scripts/package.sh [checkout-root] [out.dmg]
#
# 10.10-specific details:
#   * The image must be HFS+. 10.10/10.11 can't mount APFS, which is what a
#     modern hdiutil defaults to.
#   * The app is ad-hoc signed. codesign adds the SHA-1 code directory that
#     10.10 needs when the binaries' minimum OS is below 10.11.4, and
#     `codesign -dvvv` below confirms it.
#   * The audit must pass first. A bundle that dyld on 10.10 can't load is
#     worse than no bundle.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="${1:-$HOME/chromium-build/chromium}"
APP="$ROOT/src/out/Release/Chromium.app"
VERSION="$(sed -n 's/^MAJOR=//p;s/^MINOR=//p;s/^BUILD=//p;s/^PATCH=//p' "$ROOT/src/chrome/VERSION" | paste -sd. -)"
# Several OldBrowser builds can share one Chromium version (same tag, new
# patches), so stamp the build date too and never overwrite an earlier image:
# the previous .dmg is the rollback path.
STAMP="$(date +%Y%m%d)"
DMG="${2:-$REPO/dist/OldBrowser-$VERSION-$STAMP.dmg}"
if [ -e "$DMG" ]; then
  n=2; while [ -e "${DMG%.dmg}-$n.dmg" ]; do n=$((n+1)); done
  DMG="${DMG%.dmg}-$n.dmg"
fi

[ -d "$APP" ] || { echo "No app at $APP. Build first."; exit 1; }

echo "== audit"
python3 "$REPO/scripts/audit-binary.py" "$APP" --weak-symbols "${DMG%.dmg}-weak-imports.txt"
# Strong imports vs. the 10.10/10.11 SDK stubs (scripts/fetch-sdk-stubs.sh).
if ls "$HOME/chromium-build/sdk-stubs"/MacOSX10.1*.sdk >/dev/null 2>&1; then
  python3 "$REPO/scripts/strong-import-audit.py" "$APP"
else
  echo "WARNING: no SDK stubs in ~/chromium-build/sdk-stubs; strong-import audit skipped (scripts/fetch-sdk-stubs.sh)"
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/OldBrowser.app"

echo "== ad-hoc sign"
codesign --force --deep --sign - "$STAGE/OldBrowser.app"
codesign -dvvv "$STAGE/OldBrowser.app" 2>&1 | grep -E "Hash type|CandidateCDHash|Signature" || true
if ! codesign -dvvv "$STAGE/OldBrowser.app" 2>&1 | grep -q "sha1"; then
  echo "WARNING: no SHA-1 code directory; 10.10 may reject the signature."
fi

ln -s /Applications "$STAGE/Applications"
mkdir -p "$(dirname "$DMG")"
echo "== dmg (HFS+)"
hdiutil create -volname "OldBrowser $VERSION" -srcfolder "$STAGE" -fs HFS+ \
  -format UDZO -ov "$DMG"
shasum -a 256 "$DMG" > "$DMG.sha256"
echo "Wrote $DMG"
echo "Keep earlier images in dist/: reinstalling one is the rollback path (same Chromium milestone: the profile stays usable)."
