#!/usr/bin/env bash
# End-to-end smoke test of the built x86_64 app under Rosetta, with the
# 10.10/10.11 runtime paths forced on (HEIRLOOM_FAKE_MACOS_VERSION: kqueue
# Mach port sets, WaitableEvent slow watch list, WaitMany, the sandbox
# profiles' 10.10 branches).
# Usage: scripts/smoke-test.sh [fake-version, default 101006]
#
# Rosetta-only flags (they don't apply on a real Intel Mac):
#   --js-flags=--jitless     Rosetta wedges on V8's JIT code
#   --disable-stack-profiler Rosetta asserts when the sampler reads thread state
#   --use-mock-keychain     headless can't answer the Keychain prompt for the
#                           "Heirloom Safe Storage" item; without it every
#                           cookie-bearing navigation hangs in the network service
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
APP="$HOME/chromium-build/chromium/src/out/Release/Heirloom.app/Contents/MacOS/Heirloom"
VERSION="${1:-101006}"
PORT=9350
FAIL=0
if lsof -nP -iTCP:$PORT >/dev/null 2>&1; then echo "port $PORT is in use (a leftover browser?); kill it first: lsof -nP -iTCP:$PORT"; exit 2; fi

# GPU_FLAGS: the default run disables the GPU process (the paths under test are
# in the browser and renderers). The "gpu" checks below use ANGLE's OpenGL
# (CGL) backend instead, the one 10.10/10.11 end up on (driver bug list entry
# 9001 disables Metal there; on this host it has to be requested explicitly).
GPU_FLAGS="--disable-gpu"

launch() {  # url -> pid; stderr in $dir/stderr.txt
  HEIRLOOM_FAKE_MACOS_VERSION="$VERSION" arch -x86_64 "$APP" --headless=new \
    --no-first-run $GPU_FLAGS --disable-stack-profiler --js-flags=--jitless --use-mock-keychain \
    --autoplay-policy=no-user-gesture-required --remote-debugging-port=$PORT \
    --user-data-dir="$dir" "$1" >/dev/null 2>"$dir/stderr.txt" &
  echo $!
}

cdp() {  # script [args] -> output; retries while DevTools isn't accepting yet
  local out try
  for try in 1 2 3 4; do
    out="$(node "$1" $PORT "${@:2}" 2>&1)" && [[ "$out" != *"fetch failed"* && "$out" != *ECONNREFUSED* ]] && break
    sleep 5
  done
  echo "$out"
}

check() {  # url expression expected-substring
  local url="$1" expr="$2" want="$3" dir out pid
  dir="$(mktemp -d)"
  pid=$(launch "$url")
  sleep 35
  out="$(cdp "$REPO/scripts/cdp-eval.mjs" "$expr")"
  kill $pid 2>/dev/null; pkill -f "$APP" 2>/dev/null; sleep 2; pkill -9 -f "$APP" 2>/dev/null
  if [[ "$out" == *"$want"* ]]; then echo "PASS $url  $out"; else echo "FAIL $url  $out"; FAIL=1; fi
}

check_gpu() {  # expected-substring in the SystemInfo.getInfo summary
  local want="$1" dir out pid
  dir="$(mktemp -d)"
  pid=$(launch "about:blank")
  sleep 25
  out="$(cdp "$REPO/scripts/cdp-gpu-info.mjs")"
  kill $pid 2>/dev/null; pkill -f "$APP" 2>/dev/null; sleep 2; pkill -9 -f "$APP" 2>/dev/null
  if [[ "$out" == *"$want"* ]]; then echo "PASS gpu  $out"; else echo "FAIL gpu  $out"; FAIL=1; fi
}

check 'data:text/html,<title>t</title><script>document.title="JS "+(2+2)</script>' \
  '(async()=>{const w=new Worker(URL.createObjectURL(new Blob(["onmessage=e=>postMessage(e.data*2)"])));return document.title+" worker="+await new Promise(r=>{w.onmessage=e=>r(e.data);w.postMessage(21)})})()' \
  'JS 4 worker=42'
check 'https://example.com' 'document.title' 'Example Domain'
check 'https://mail.google.com' 'location.host' 'accounts.google.com'
YT='(async()=>{const v=document.querySelector("video");v.muted=true;try{await v.play()}catch(e){};await new Promise(r=>setTimeout(r,8000));let c="";try{c=document.querySelector("#movie_player").getStatsForNerds().codecs}catch(e){};return "playing="+!v.paused+" codecs="+c})()'
check 'https://www.youtube.com/watch?v=jNQXAC9IVRw' "$YT" 'avc1'

# GPU process on ANGLE OpenGL: hardware compositing, WebGL, and video still
# plays. --disable-gpu-rasterization is host-only: Apple's OpenGL-on-Metal
# layer under Rosetta aborts ("buildPipelineState failed", a Metal assertion
# in getBuiltinRenderPipelineStateFromDescriptor) as soon as Ganesh rasters a
# tile into a rectangle-textured IOSurface; compositing into the same kind of
# IOSurface works. Real 10.10/10.11 drivers are different code, so the shipped
# build keeps GPU raster on (see docs/port-status.md).
GPU_FLAGS="--use-gl=angle --use-angle=gl --disable-gpu-rasterization"
check_gpu '"gl_renderer":"ANGLE ('
check_gpu '"gpu_compositing":"enabled"'
check 'data:text/html,<canvas id=c></canvas><script>const g=document.getElementById("c").getContext("webgl");document.title=g?"webgl "+g.getParameter(g.VERSION):"no webgl"</script>' \
  'document.title' 'webgl WebGL 1.0'
check 'https://www.youtube.com/watch?v=jNQXAC9IVRw' "$YT" 'playing=true'
exit $FAIL
