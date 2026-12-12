#!/usr/bin/env bash
# Download the OS X 10.10 and 10.11 SDK stub libraries (.tbd files) used by
# scripts/strong-import-audit.py. They come from the community archive of
# Apple's SDKs (Xcode 6.4 / 7.3). About 34 MB each; kept outside the repo.
# Usage: scripts/fetch-sdk-stubs.sh [dest, default ~/chromium-build/sdk-stubs]
set -euo pipefail
DEST="${1:-$HOME/chromium-build/sdk-stubs}"
BASE="https://github.com/phracker/MacOSX-SDKs/releases/download/11.3"
mkdir -p "$DEST"
for v in 10.10 10.11; do
  if [ -d "$DEST/MacOSX$v.sdk" ]; then echo "have MacOSX$v.sdk"; continue; fi
  echo "fetching MacOSX$v.sdk ..."
  curl -fL "$BASE/MacOSX$v.sdk.tar.xz" -o "$DEST/MacOSX$v.sdk.tar.xz"
  tar -xJf "$DEST/MacOSX$v.sdk.tar.xz" -C "$DEST"
  rm "$DEST/MacOSX$v.sdk.tar.xz"
done
# Only the stubs are needed; drop headers and docs to save space.
for v in 10.10 10.11; do
  find "$DEST/MacOSX$v.sdk" -type f ! -name '*.tbd' -delete 2>/dev/null || true
  find "$DEST/MacOSX$v.sdk" -type d -empty -delete 2>/dev/null || true
done
echo "stubs in $DEST"
