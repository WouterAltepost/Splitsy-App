#!/bin/zsh
# Copies Wouter's iPhone screenshots into screens-device/ exactly as taken (no edits), and makes the
# print-free pint photo used on the hero post and the poll story (clean_pint.py).
#
#   marketing/instagram/tools/retouch/device-screens.sh [<folder with the originals>]
#
# Default folder: <repo>/prototype-screenshots (not in git).
# Needs OpenCV once for the photo:  python3 -m venv marketing/instagram/.venv && marketing/instagram/.venv/bin/pip install opencv-python-headless numpy
set -euo pipefail
HERE=${0:A:h}; IG=${HERE:h:h}; SRC=${1:-${IG:h:h}/prototype-screenshots}
OUT=$IG/screens-device; PHOTOS=$IG/photos
mkdir -p $OUT $PHOTOS

cp $SRC/IMG_8308.PNG $OUT/scan-use-photo.png
cp $SRC/IMG_8300.PNG $OUT/scan-analysing.png
cp $SRC/IMG_8301.PNG $OUT/scan-score.png
cp $SRC/IMG_8302.PNG $OUT/map-europe.png
cp $SRC/IMG_8304.PNG $OUT/map-amsterdam.png
cp $SRC/IMG_8306.PNG $OUT/bar-page.png
cp $SRC/IMG_8307.PNG $OUT/filters.png

# pint photo: rectangles and the foam line are measured on stout-1.jpg (1536 × 2048)
$IG/.venv/bin/python $HERE/clean_pint.py $SRC/stout-1.jpg $PHOTOS/pint-1.jpg \
  --foam 686,626,890,848 664,798,914,848 --band 490,838,1062,994 \
  --edge 490:910,580:916,670:919,710:919,810:916,835:917,895:912,958:907,1050:896 \
  --plain 920,700,1010,760 --plain-stout 600,1010,700,1100
ls -1 $OUT $PHOTOS
