"""Remove the printed brand (wordmark, harp, small print) from a stout photo, keeping a sharp foam/stout line.
Foam: harmonic (Laplace) fill from the surrounding foam, with the stout side as a free edge, then the meniscus shade.
Stout: normalized-convolution fill from the dark pixels between the letters. Both get matched grain.
usage: clean_pint.py in out  --foam x0,y0,x1,y1 ...  --band x0,y0,x1,y1  --edge x:y,x:y,...  [--stout-std s]"""
import cv2, sys, argparse, numpy as np
ap = argparse.ArgumentParser(); ap.add_argument("src"); ap.add_argument("out")
ap.add_argument("--foam", nargs="+", default=[]); ap.add_argument("--band", required=True); ap.add_argument("--edge", required=True)
ap.add_argument("--plain", required=True, help="x0,y0,x1,y1 of plain foam, for grain")
ap.add_argument("--plain-stout", required=True); ap.add_argument("--keep", nargs="*", default=[], help="rects to leave untouched")
ap.add_argument("--debug")
a = ap.parse_args()
R = lambda s: tuple(int(v) for v in s.split(","))
img = cv2.imread(a.src).astype(np.float32); H, W = img.shape[:2]
L = cv2.cvtColor(img.astype(np.uint8), cv2.COLOR_BGR2GRAY).astype(np.float32)
rng = np.random.default_rng(7)

pts = np.array([tuple(map(float, p.split(":"))) for p in a.edge.split(",")])
edge = np.poly1d(np.polyfit(pts[:, 0], pts[:, 1], 2 if len(pts) > 3 else 1))
YY, XX = np.mgrid[0:H, 0:W]
bx0, by0, bx1, by1 = R(a.band)
inband = (XX >= bx0) & (XX < bx1) & (YY >= by0) & (YY < by1)
D = YY - edge(XX)                         # signed distance to the line, negative = foam side

hole_foam = inband & (D < 2)
for r in a.foam:
    x0, y0, x1, y1 = R(r); hole_foam[y0:y1, x0:x1] = True
hole_st = inband & (D >= -2)
keep = np.zeros((H, W), bool)
for r in a.keep:
    x0, y0, x1, y1 = R(r); keep[y0:y1, x0:x1] = True

def grain(std, blur=0.8):
    n = cv2.GaussianBlur(rng.normal(0, 1, (H, W)).astype(np.float32), (0, 0), blur); n *= std / n.std()
    return n[..., None]

def resid_std(r):
    x0, y0, x1, y1 = R(r); p = img[y0:y1, x0:x1]
    return float((p - cv2.GaussianBlur(p, (0, 0), 2.5)).std())

# --- foam: harmonic fill, stout side excluded from the stencil (free edge)
ys, xs = np.where(hole_foam); Y0, Y1, X0, X1 = ys.min()-2, ys.max()+3, xs.min()-2, xs.max()+3
sub = img[Y0:Y1, X0:X1].copy(); U = hole_foam[Y0:Y1, X0:X1]; allowed = (D[Y0:Y1, X0:X1] < 2) | ~inband[Y0:Y1, X0:X1]
# initial guess: heavy normalized blur of known foam
k = (~U & allowed).astype(np.float32)
guess = cv2.GaussianBlur(sub * k[..., None], (0, 0), 40) / np.maximum(cv2.GaussianBlur(k, (0, 0), 40), 1e-4)[..., None]
sub[U] = guess[U]
A = allowed.astype(np.float32)
def shift(arr, dy, dx):
    o = np.zeros_like(arr); hs, ws = arr.shape[:2]
    o[max(dy,0):hs+min(dy,0), max(dx,0):ws+min(dx,0)] = arr[max(-dy,0):hs+min(-dy,0), max(-dx,0):ws+min(-dx,0)]
    return o
nb = [(-1,0),(1,0),(0,-1),(0,1)]
wsum = sum(shift(A, dy, dx) for dy, dx in nb); wsum = np.maximum(wsum, 1e-4)
for scale in (8, 4, 2, 1):   # coarse-to-fine so big holes converge
    if scale > 1:
        small = cv2.resize(sub, None, fx=1/scale, fy=1/scale, interpolation=cv2.INTER_AREA)
        Us = cv2.resize(U.astype(np.uint8), (small.shape[1], small.shape[0]), interpolation=cv2.INTER_NEAREST).astype(bool)
        As = cv2.resize(A, (small.shape[1], small.shape[0]), interpolation=cv2.INTER_NEAREST)
        ws_ = np.maximum(sum(shift(As, dy, dx) for dy, dx in nb), 1e-4)
        for _ in range(400):
            avg = sum(shift(small * As[..., None], dy, dx) for dy, dx in nb) / ws_[..., None]
            small[Us] = avg[Us]
        up = cv2.resize(small, (sub.shape[1], sub.shape[0]), interpolation=cv2.INTER_LINEAR)
        sub[U] = up[U]
    else:
        for _ in range(600):
            avg = sum(shift(sub * A[..., None], dy, dx) for dy, dx in nb) / wsum[..., None]
            sub[U] = avg[U]
foam = img.copy(); foam[Y0:Y1, X0:X1] = sub
# meniscus: the foam darkens over the last ~10px before the line
shade = np.clip(1 - 0.24 * np.exp((D + 1) / 5.0), 0.5, 1.0)[..., None]
foam = foam * np.where(inband[..., None], shade, 1.0)
foam += grain(resid_std(a.plain))

# --- stout: fill from dark pixels between/below the letters
known_st = (L < 42) & (D > 6) & ~keep
known_st = cv2.erode(known_st.astype(np.uint8), np.ones((5, 5), np.uint8)).astype(bool) | ((D > 6) & ~inband & (L < 60))
st = img.copy(); done = ~hole_st.copy()
for s in (3, 6, 12, 24, 48, 96, 192):
    num = cv2.GaussianBlur(img * known_st[..., None], (0, 0), s); den = cv2.GaussianBlur(known_st.astype(np.float32), (0, 0), s)
    ok = (den > (0.2 if s < 96 else 1e-3)) & ~done; st[ok] = num[ok] / den[ok][:, None]; done |= ok
st += grain(resid_std(a.plain_stout))

# --- compose: soft 3px line between foam and stout inside the band, untouched elsewhere
t = np.clip((D + 1.5) / 3.0, 0, 1)[..., None]
outp = img.copy()
fmask = hole_foam & ~inband
outp[fmask] = foam[fmask]
band = foam * (1 - t) + st * t
outp[inband] = band[inband]
outp[keep] = img[keep]
cv2.imwrite(a.out, np.clip(outp, 0, 255).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 94] if a.out.endswith("jpg") else [])
if a.debug:
    v = img.copy(); v[hole_foam] = v[hole_foam]*.5 + np.array([0,0,255])*.5; v[hole_st & ~hole_foam] = v[hole_st & ~hole_foam]*.5 + np.array([255,0,0])*.5
    cv2.imwrite(a.debug, v.astype(np.uint8))
