#!/usr/bin/env bash
# Apply a patch series to a gclient checkout.
# Usage: scripts/apply-patches.sh <series-dir> [checkout-root]
#   series-dir: e.g. patches/m152 (contains `series` + *.patch, and deps/<name>.patch)
#   checkout-root: directory containing src/ (default ~/chromium-build/chromium)
# Also copies overlay/ (brand-new files) into src/.
# Uses `git apply --3way` so conflicts land as merge markers you can resolve, then refresh the patch.
set -euo pipefail

SERIES_DIR="$(cd "$1" && pwd)"
ROOT="${2:-$HOME/chromium-build/chromium}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/src"

# third_party/<dir> for each dep patch (dep patch filename -> checkout path)
dep_path() {
  case "$1" in
    libcxx)    echo "$SRC/third_party/libc++/src" ;;
    boringssl) echo "$SRC/third_party/boringssl/src" ;;
    *)         echo "$SRC/third_party/$1" ;;  # skia, angle, dawn, perfetto, ...
  esac
}

apply_one() {
  local repo="$1" patch="$2"
  if git -C "$repo" apply --check "$patch" 2>/dev/null; then
    git -C "$repo" apply "$patch"
    echo "  ok      $(basename "$patch")"
  elif git -C "$repo" apply --3way "$patch" 2>/dev/null; then
    echo "  3way    $(basename "$patch")"
  else
    echo "  FAILED  $(basename "$patch")"; FAILED+=("$patch")
  fi
}

FAILED=()
echo "overlay/ -> src/"
(cd "$REPO/overlay" && find . -type f ! -name README.md ! -name '*_test.*' -print0 | while IFS= read -r -d '' f; do
  mkdir -p "$SRC/$(dirname "$f")"; cp "$f" "$SRC/$f"; echo "  copied  ${f#./}"; done)

echo "src/:"
while read -r p; do
  [ -z "$p" ] || [[ "$p" == \#* ]] && continue
  apply_one "$SRC" "$SERIES_DIR/$p"
done < "$SERIES_DIR/series"

if [ -d "$SERIES_DIR/deps" ]; then
  echo "deps:"
  for p in "$SERIES_DIR"/deps/*.patch; do
    apply_one "$(dep_path "$(basename "$p" .patch)")" "$p"
  done
fi

if [ ${#FAILED[@]} -gt 0 ]; then
  printf 'Failed to apply:\n'; printf '  %s\n' "${FAILED[@]}"; exit 1
fi
