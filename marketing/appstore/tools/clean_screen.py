"""Carries the print removal of a pint photo (instagram/tools/retouch/clean_pint.py) into a screenshot that shows
that photo (the scanner's analysing or result screen), so no brand print reaches store material.
Finds the photo in the screenshot (SIFT + homography), then changes only the pixels the retouch changed,
leaving the app's overlay (scan lines, frame, text) as it is.
usage: clean_screen.py original.jpg cleaned.jpg screenshot.png out.png [--debug dbg.png]"""
import argparse, cv2, numpy as np
ap = argparse.ArgumentParser()
ap.add_argument("orig"); ap.add_argument("clean"); ap.add_argument("shot"); ap.add_argument("out"); ap.add_argument("--debug")
a = ap.parse_args()
O = cv2.imread(a.orig); C = cv2.imread(a.clean); S = cv2.imread(a.shot)
assert O.shape == C.shape, "original and cleaned photo must match"

sift = cv2.SIFT_create(6000)
g = lambda im: cv2.cvtColor(im, cv2.COLOR_BGR2GRAY)
# The analysing screen dims the photo: equalise both before matching.
eq = cv2.createCLAHE(3.0, (8, 8))
k1, d1 = sift.detectAndCompute(eq.apply(g(O)), None)
k2, d2 = sift.detectAndCompute(eq.apply(g(S)), None)
matches = cv2.BFMatcher().knnMatch(d1, d2, k=2)
good = [m for m, n in matches if m.distance < 0.7 * n.distance]
src = np.float32([k1[m.queryIdx].pt for m in good]); dst = np.float32([k2[m.trainIdx].pt for m in good])
Hm, inl = cv2.findHomography(src, dst, cv2.RANSAC, 3.0)
print(f"matches {len(good)}, inliers {int(inl.sum())}")
assert inl.sum() > 60, "photo not found reliably in the screenshot"

h, w = S.shape[:2]
Ow = cv2.warpPerspective(O, Hm, (w, h)).astype(np.float32)
Cw = cv2.warpPerspective(C, Hm, (w, h)).astype(np.float32)
inside = cv2.warpPerspective(np.full(O.shape[:2], 255, np.uint8), Hm, (w, h)) > 0
Sf = S.astype(np.float32)

# Where the retouch changed the photo.
changed = (np.abs(Cw - Ow).max(axis=2) > 6) & inside
changed = cv2.dilate(changed.astype(np.uint8), np.ones((5, 5), np.uint8)) > 0

# How the screen shows the photo (dimming) per channel, from unchanged photo pixels.
ref = inside & ~changed & (Ow.min(axis=2) > 25)
k = np.median(Sf[ref] / np.maximum(Ow[ref], 1), axis=0)
print("screen/photo brightness factor", np.round(k, 3))

# The app's overlay: pixels that don't look like the (dimmed) original photo.
overlay = (np.abs(Sf - Ow * k).max(axis=2) > 45) & inside
overlay = cv2.dilate(overlay.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0

target = Cw * k
mask = (changed & ~overlay).astype(np.float32)
mask = cv2.GaussianBlur(mask, (0, 0), 1.2)[..., None]
out = Sf * (1 - mask) + target * mask
cv2.imwrite(a.out, np.clip(out, 0, 255).astype(np.uint8))
if a.debug:
    dbg = S.copy(); dbg[changed] = (0, 0, 255); dbg[overlay & changed] = (0, 255, 0); cv2.imwrite(a.debug, dbg)
print("wrote", a.out)
