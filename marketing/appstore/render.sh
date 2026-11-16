#!/bin/zsh
# Renders the App Store screenshots (src/*.html, 1320 × 2868, iPhone 6.9") to export/ with headless Chrome.
#   marketing/appstore/render.sh [filter]
# Scan screens: screens/scan-*.png, made by tools/clean_screen.py from Wouter's iPhone screenshots (brand print
# removed, see README.md). Other screens come from ../instagram (screens/ and screens-device/).
set -euo pipefail
ROOT=${0:A:h}
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
mkdir -p $ROOT/export
for src in $ROOT/src/*.html; do
  [[ -n ${1:-} && $src != *${1}* ]] && continue
  out=$ROOT/export/${${src:t}%.html}.png
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
    --allow-file-access-from-files --virtual-time-budget=4000 --default-background-color=0E0C0AFF \
    --window-size=1320,2868 --screenshot=$out "file://$src" >/dev/null 2>&1
  echo "rendered ${out#$ROOT/} ($(sips -g pixelWidth -g pixelHeight $out | awk '/pixel/ {printf "%s ", $2}'))"
done
