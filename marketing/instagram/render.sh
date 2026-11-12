#!/bin/zsh
# Renders every slide in src/ to a PNG in export/, with headless Chrome.
#
#   marketing/instagram/render.sh            all slides
#   marketing/instagram/render.sh 05-crew    only slides whose path contains "05-crew"
#   REVIEW=1 marketing/instagram/render.sh   outline sticker slots in stories; writes to review/ instead of export/
#
# src/posts/<post>/<n>.html  ->  export/posts/<post>/<n>.png   (1080 × 1350)
# src/stories/<story>.html   ->  export/stories/<story>.png    (1080 × 1920)
#
# Each slide is rendered at 2× and downscaled to the exact Instagram size (sharper text and screenshots, and
# Instagram doesn't resample a 1080-wide upload). Uses the OpenCV venv if present, else macOS sips.
set -euo pipefail

ROOT=${0:A:h}
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
FILTER=${1:-}

render() {
  local src=$1 rel=${1#$ROOT/src/}
  local dir=export; [[ -n ${REVIEW:-} ]] && dir=review
  local out=$ROOT/$dir/${rel%.html}.png
  local height=1350
  grep -q 'class="story' $src && height=1920
  mkdir -p ${out:h}
  local url="file://$src"
  [[ -n ${REVIEW:-} ]] && url="$url?review"
  local big=$(mktemp -t slide).png
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
    --allow-file-access-from-files --virtual-time-budget=4000 --default-background-color=0E0C0AFF \
    --window-size=1080,$height --screenshot=$big "$url" >/dev/null 2>&1
  if [[ -x $ROOT/.venv/bin/python ]]; then
    $ROOT/.venv/bin/python $ROOT/tools/downscale.py $big $out 1080 $height
  else
    sips -z $height 1080 $big --out $out >/dev/null
  fi
  rm -f $big
  echo "rendered ${out#$ROOT/}"
}

for f in $ROOT/src/posts/*/*.html(N) $ROOT/src/stories/*.html(N); do
  [[ -n $FILTER && $f != *$FILTER* ]] && continue
  render $f
done
