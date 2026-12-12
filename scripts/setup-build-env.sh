#!/usr/bin/env bash
# One-time setup of the Chromium build host (Apple Silicon Mac, cross-compiling to x64).
# Usage: scripts/setup-build-env.sh [build_root]   (default ~/chromium-build)
set -euo pipefail

BUILD_ROOT="${1:-$HOME/chromium-build}"

if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Full Xcode is required (not just Command Line Tools). Install it from the App Store, then:"
  echo "  sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept"
  exit 1
fi

mkdir -p "$BUILD_ROOT"
cd "$BUILD_ROOT"

if [ ! -d depot_tools ]; then
  git clone https://chromium.googlesource.com/chromium/tools/depot_tools.git
fi
export PATH="$BUILD_ROOT/depot_tools:$PATH"

if [ ! -d src ]; then
  # ~100+ GB and several hours. --no-history keeps it smaller; checkout of a pinned tag happens later.
  fetch --nohooks --no-history chromium
fi

echo "Done. Add to your shell profile:  export PATH=\"$BUILD_ROOT/depot_tools:\$PATH\""
