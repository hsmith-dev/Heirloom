#!/usr/bin/env bash
# Run Chromium's own base tests for the code paths OldBrowser rewrote for
# 10.10/10.11 (kqueue Mach port sets, WaitableEvent slow watch list, WaitMany
# via port sets or dispatch), under Rosetta, with those paths forced on.
# Usage: scripts/test-legacy-modes.sh [checkout-root]
set -euo pipefail
ROOT="${1:-$HOME/chromium-build/chromium}"
export PATH="$HOME/chromium-build/depot_tools:$PATH"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$ROOT/src"
autoninja -C out/Release base_unittests

FILTER='MessagePumpKqueue*:MessagePumpTest*:WaitableEvent*:WaitableEventWatcher*:*MessageLoop*:*TaskEnvironment*'
for version in 101006 101106; do
  echo "== pretending to be macOS $version"
  OLDBROWSER_FAKE_MACOS_VERSION=$version OLDBROWSER_FORCE_MACH_PORT_SET=1 \
    arch -x86_64 out/Release/base_unittests --gtest_filter="$FILTER" \
    --test-launcher-jobs=8 2>&1 | tail -15
done
