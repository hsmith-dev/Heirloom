#!/usr/bin/env bash
# Package a built Heirloom.app into a .dmg that OS X 10.10/10.11 can open.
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
APP="$ROOT/src/out/Release/Heirloom.app"
VERSION="$(sed -n 's/^MAJOR=//p;s/^MINOR=//p;s/^BUILD=//p;s/^PATCH=//p' "$ROOT/src/chrome/VERSION" | paste -sd. -)"
# Several Heirloom builds can share one Chromium version (same tag, new
# patches), so stamp the build date too and never overwrite an earlier image:
# the previous .dmg is the rollback path.
STAMP="$(date +%Y%m%d)"
DMG="${2:-$REPO/dist/Heirloom-$VERSION-$STAMP.dmg}"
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
ditto "$APP" "$STAGE/Heirloom.app"
# Chromium's asset catalog is no longer part of the bundle (0021-branding.patch),
# but ninja never deletes files from an existing out/Release bundle.
rm -f "$STAGE/Heirloom.app/Contents/Resources/Assets.car"

# Sign with the self-signed "Heirloom Code Signing" identity (docs/updates.md,
# ~/chromium-build/heirloom-codesign/). It is not an Apple identity, so
# Gatekeeper still needs right-click > Open on first launch, but its designated
# requirement is stable across builds, so the Keychain ACL on the
# "Heirloom Safe Storage" item (the cookie encryption key) keeps trusting the
# app after updates. An ad-hoc signature changes with every build and would
# re-prompt ("Heirloom wants to use your confidential information...") after
# each update, and a Deny there logs the user out of everything.
# sha1 is the only code-directory hash 10.10 and 10.11.0-10.11.3 understand.
echo "== sign"
IDENTITY="Heirloom Code Signing"
SIGN_KEYCHAIN="$HOME/Library/Keychains/heirloom-codesign.keychain-db"
if [ -f "$SIGN_KEYCHAIN" ] && security find-certificate -c "$IDENTITY" "$SIGN_KEYCHAIN" >/dev/null 2>&1; then
  security unlock-keychain -p "" "$SIGN_KEYCHAIN"
  codesign --force --deep --digest-algorithm=sha1,sha256 --sign "$IDENTITY" --keychain "$SIGN_KEYCHAIN" "$STAGE/Heirloom.app"
else
  echo "WARNING: '$IDENTITY' not found; signing ad hoc. Updates will re-trigger the Keychain prompt."
  codesign --force --deep --digest-algorithm=sha1,sha256 --sign - "$STAGE/Heirloom.app"
fi
codesign --verify --deep --strict "$STAGE/Heirloom.app" && echo "signature verifies"
codesign -dvvv "$STAGE/Heirloom.app" 2>&1 | grep -E "^Authority|Hash choices|CandidateCDHash" || true
# (grep without -q: under pipefail, -q closing the pipe early fails the pipeline.)
if ! codesign -dvvv "$STAGE/Heirloom.app" 2>&1 | grep "CandidateCDHash sha1" >/dev/null; then
  echo "WARNING: no SHA-1 code directory; 10.10 may reject the signature."
fi
echo "designated requirement: $(codesign -d -r- "$STAGE/Heirloom.app" 2>&1 | sed -n 's/^designated => //p')"

ln -s /Applications "$STAGE/Applications"
mkdir -p "$(dirname "$DMG")"
echo "== dmg (HFS+)"
hdiutil create -volname "Heirloom $VERSION" -srcfolder "$STAGE" -fs HFS+ \
  -format UDZO -ov "$DMG"
shasum -a 256 "$DMG" > "$DMG.sha256"
echo "Wrote $DMG"
echo "Keep earlier images in dist/: reinstalling one is the rollback path (same Chromium milestone: the profile stays usable)."
