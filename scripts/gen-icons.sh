#!/usr/bin/env bash
# Render the Heirloom icon set from branding/*.svg into overlay/ (new files the
# build picks up through 0021-branding.patch):
#   overlay/chrome/app/theme/heirloom/mac/app.icns          Dock/Finder icon
#   overlay/chrome/app/theme/default_{100,200}_percent/heirloom/
#       product_logo_16.png, product_logo_32.png            About page, app menu
#       product_logo_name_22(.png|_white.png)               wordmark
# The .icns is written by hand with the icon types OS X 10.10 understands
# (icp4/icp5/icp6 PNG for 16/32/64, ic07-ic14 for 128-1024); iconutil on a
# modern macOS emits newer types for the small sizes.
# Needs Xcode's swiftc (NSImage renders the SVG) and Pillow (wordmark).
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
swiftc -O "$REPO/scripts/svg2png.swift" -o "$WORK/svg2png" 2>/dev/null
render() { "$WORK/svg2png" "$REPO/branding/$1.svg" "$2" "$3"; }

ICNS_DIR="$REPO/overlay/chrome/app/theme/heirloom/mac"
P100="$REPO/overlay/chrome/app/theme/default_100_percent/heirloom"
P200="$REPO/overlay/chrome/app/theme/default_200_percent/heirloom"
mkdir -p "$ICNS_DIR" "$P100" "$P200"

for sz in 16 32 64 128 256 512 1024; do render heirloom-app "$WORK/app_$sz.png" $sz; done
python3 - "$WORK" "$ICNS_DIR/app.icns" <<'PY'
import struct, sys, os
work, out = sys.argv[1], sys.argv[2]
# (type, pixel size): PNG payload for each
entries = [(b'icp4',16),(b'icp5',32),(b'icp6',64),(b'ic07',128),(b'ic08',256),(b'ic09',512),(b'ic10',1024),
           (b'ic11',32),(b'ic12',64),(b'ic13',256),(b'ic14',512)]
body = b''
for t, sz in entries:
    data = open(os.path.join(work, f'app_{sz}.png'), 'rb').read()
    body += t + struct.pack('>I', 8 + len(data)) + data
open(out, 'wb').write(b'icns' + struct.pack('>I', 8 + len(body)) + body)
print(f"wrote {out} ({8+len(body)} bytes, {len(entries)} images)")
PY

render heirloom-mark "$P100/product_logo_16.png" 16
render heirloom-mark "$P100/product_logo_32.png" 32
render heirloom-mark "$P200/product_logo_16.png" 32
render heirloom-mark "$P200/product_logo_32.png" 64

python3 - "$P100" "$P200" <<'PY'
import sys
from PIL import Image, ImageDraw, ImageFont
p100, p200 = sys.argv[1], sys.argv[2]
font_path = "/System/Library/Fonts/Supplemental/Georgia.ttf"
def wordmark(path, scale, color):
    w, h = 97*scale, 22*scale
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    font = ImageFont.truetype(font_path, 19*scale)
    box = d.textbbox((0, 0), "Heirloom", font=font)
    tw, th = box[2]-box[0], box[3]-box[1]
    d.text(((w-tw)//2 - box[0], (h-th)//2 - box[1]), "Heirloom", font=font, fill=color)
    im.save(path)
for base, scale in ((p100, 1), (p200, 2)):
    wordmark(f"{base}/product_logo_name_22.png", scale, (60, 64, 67, 255))
    wordmark(f"{base}/product_logo_name_22_white.png", scale, (255, 255, 255, 255))
print("wordmarks ok")
PY
ls -la "$ICNS_DIR" "$P100" "$P200"
