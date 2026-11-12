"""Downscale a 2× render to Instagram's exact size with area averaging, and save it as an 8-bit RGB PNG (no alpha).
usage: downscale.py in.png out.png width height"""
import cv2, sys
im = cv2.imread(sys.argv[1], cv2.IMREAD_COLOR)
w, h = int(sys.argv[3]), int(sys.argv[4])
cv2.imwrite(sys.argv[2], cv2.resize(im, (w, h), interpolation=cv2.INTER_AREA), [cv2.IMWRITE_PNG_COMPRESSION, 6])
