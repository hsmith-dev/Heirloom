#!/usr/bin/env bash
# Test of the self-updater's staging half on the build host (under Rosetta):
#   1. serve a signed manifest (build N+1) and the image over local https,
#   2. let a copy of the packaged app, opened on chrome://settings/help, fetch
#      and verify the manifest, download and checksum the image, mount it and
#      stage the bundle (ready.json + Updates/staged/Heirloom.app).
# The other half, install-on-relaunch (relauncher.mm -> InstallStagedUpdate),
# can't be driven headless (the About page's Relaunch is a no-op there), so it
# is checked on the iMacs: docs/visit-day-test-plan.md.
# Usage: scripts/test-update.sh [dist/Heirloom-<ver>-<date>.dmg]  (default: newest)
# Needs: node, openssl, python3, the signing key (see docs/updates.md).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DMG="${1:-$(ls -t "$REPO"/dist/*.dmg | head -1)}"
PORT=8443; CDP=9398
BUILD="$(sed -n 's/^heirloom_build_number *= *//p' "$REPO/build/args.release.gn")"
APPSUPPORT="$HOME/Library/Application Support/Heirloom Updater"
WORK="$(mktemp -d)"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

if [ -e "$APPSUPPORT" ]; then
  echo "$APPSUPPORT exists; this test creates and deletes it. Move it aside first."; exit 2
fi
cleanup() {
  kill "${SERVER:-}" 2>/dev/null; pkill -f "$WORK/installed" 2>/dev/null; sleep 1; pkill -9 -f "$WORK/installed" 2>/dev/null
  hdiutil detach "$WORK/mnt" -quiet 2>/dev/null
  rm -rf "$APPSUPPORT" "$WORK"
}
trap cleanup EXIT

echo "== image: $DMG (build $BUILD, test manifest says build $((BUILD + 1)))"
mkdir -p "$WORK/mnt" "$WORK/www" "$WORK/installed"
hdiutil attach -nobrowse -readonly -quiet -mountpoint "$WORK/mnt" "$DMG" || { echo "can't mount $DMG"; exit 2; }
SRC_APP="$(ls -d "$WORK"/mnt/*.app | head -1)"
ditto "$SRC_APP" "$WORK/installed/$(basename "$SRC_APP")"
hdiutil detach "$WORK/mnt" -quiet
APP="$WORK/installed/$(basename "$SRC_APP")"
EXE="$(ls "$APP"/Contents/MacOS/* | head -1)"

echo "== local https server"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -days 2 \
  -subj "/CN=127.0.0.1" -addext "subjectAltName=IP:127.0.0.1" >/dev/null 2>&1
ln -s "$DMG" "$WORK/www/$(basename "$DMG")"
python3 "$REPO/scripts/publish-update.py" "$DMG" --url "https://127.0.0.1:$PORT/$(basename "$DMG")" \
  --build $((BUILD + 1)) --notes "build host test" --out "$WORK/www/appcast.json" >/dev/null || { echo "signing failed"; exit 2; }
cat > "$WORK/serve.py" <<'EOF'
import http.server, ssl, os, sys
os.chdir(sys.argv[1])
srv = http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[4])), http.server.SimpleHTTPRequestHandler)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(sys.argv[2], sys.argv[3])
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
srv.serve_forever()
EOF
python3 -I "$WORK/serve.py" "$WORK/www" "$WORK/cert.pem" "$WORK/key.pem" "$PORT" >"$WORK/server.log" 2>&1 &
SERVER=$!
sleep 1

# Rosetta/headless-only flags as in smoke-test.sh (incl. --use-mock-keychain); --allow-chrome-scheme-url lets headless
# open the About page, whose load triggers an immediate update check.
launch() {
  HEIRLOOM_FAKE_MACOS_VERSION="${FAKE_VERSION:-101006}" arch -x86_64 "$EXE" --headless=new --no-first-run \
    --disable-gpu --disable-stack-profiler --js-flags=--jitless --use-mock-keychain --ignore-certificate-errors \
    --allow-chrome-scheme-url --heirloom-update-url="https://127.0.0.1:$PORT/appcast.json" \
    --remote-debugging-port=$CDP --user-data-dir="$WORK/profile" --enable-logging=stderr --v=0 \
    "chrome://settings/help" >/dev/null 2>>"$WORK/app-stderr.txt" &
  echo $!
}
ABOUT_STATUS='(()=>{const q=(r,s)=>r&&r.querySelector(s);const ui=document.querySelector("settings-ui");const main=q(ui.shadowRoot,"settings-main");const page=q(main.shadowRoot,"settings-about-page")||q(q(main.shadowRoot,"settings-basic-page")?.shadowRoot,"settings-about-page");return page?page.shadowRoot.textContent.replace(/\s+/g," ").slice(0,160):"no about page"})()'

echo "== stage"
PID=$(launch)
READY="$APPSUPPORT/Updates/ready.json"
for i in $(seq 1 60); do sleep 5; [ -f "$READY" ] && break; done
if [ -f "$READY" ]; then
  echo "PASS staged after ~$((i * 5))s: $(cat "$READY")"
else
  fail "nothing staged after 300s"; echo "About page: $(node "$REPO/scripts/cdp-eval.mjs" $CDP "$ABOUT_STATUS" 2>&1 | head -c 300)"
  grep -i "heirloom/updater\|hdiutil\|ditto" "$WORK/app-stderr.txt" | tail -5; exit 1
fi
STAGED_APP="$(ls -d "$APPSUPPORT"/Updates/staged/*.app | head -1)"
[ -d "$STAGED_APP/Contents/MacOS" ] || fail "staged bundle incomplete"
xattr -p com.apple.quarantine "$STAGED_APP" >/dev/null 2>&1 && fail "staged bundle still quarantined"
sleep 5
echo "About page: $(node "$REPO/scripts/cdp-eval.mjs" $CDP "$ABOUT_STATUS" 2>&1 | head -c 200)"
kill "$SERVER" 2>/dev/null  # the relaunched app must not stage again

echo "== not tested here: install on relaunch (see docs/visit-day-test-plan.md)"
exit $FAIL
