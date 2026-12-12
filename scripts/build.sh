#!/usr/bin/env bash
# Configure and build Heirloom.
# Usage: scripts/build.sh [checkout-root] [ninja target...]   (default root ~/chromium-build/chromium, target chrome)
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="${1:-$HOME/chromium-build/chromium}"; shift || true
TARGETS=("${@:-chrome}")
OUT="$ROOT/src/out/Release"

export PATH="$HOME/chromium-build/depot_tools:$PATH"
# Use full Xcode even if xcode-select still points at the Command Line Tools.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# M152 targets SDK 26.5, which the Command Line Tools ship. gn wants it under the build dir.
SDK_SRC="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
[ -d "$SDK_SRC" ] || { echo "Missing $SDK_SRC (install Command Line Tools for Xcode 26.5+)"; exit 1; }
# Directory name kept from before the rename: see mac_sdk_path in build/args.release.gn.
mkdir -p "$OUT/sdk/oldbrowser"
ln -sfn "$SDK_SRC" "$OUT/sdk/oldbrowser/MacOSX26.5.sdk"
cp "$REPO/build/args.release.gn" "$OUT/args.gn"
cd "$ROOT/src"
gn gen "$OUT"
# -k 0: keep going past failures so one run reports every error.
autoninja -C "$OUT" -k 0 "${TARGETS[@]}"
