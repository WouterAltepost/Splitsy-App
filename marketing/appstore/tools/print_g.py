"""Prints a plain letter G on the print-free pint photo, so the glass doesn't look blank: our own New York serif,
white like glass print, centred on the glass at the height of the original G (so the app's split lines still run
through its middle). No brand wordmark, harp or logo artwork.
usage: print_g.py cleaned.jpg out.jpg --top 842 --bottom 988 --cx 776 [--font /System/Library/Fonts/NewYork.ttf]"""
import argparse
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ap = argparse.ArgumentParser()
ap.add_argument("src"); ap.add_argument("out")
ap.add_argument("--top", type=int, required=True); ap.add_argument("--bottom", type=int, required=True)
ap.add_argument("--cx", type=int, required=True)
ap.add_argument("--font", default="/System/Library/Fonts/NewYork.ttf")
ap.add_argument("--squeeze", type=float, default=0.86, help="horizontal scale, printed letters are a bit condensed")
a = ap.parse_args()

img = Image.open(a.src).convert("RGB")
height = a.bottom - a.top

# Draw the G big, crop to its ink, scale to the target height.
font = ImageFont.truetype(a.font, 900)
try:
    font.set_variation_by_axes([36, 700, 0])  # optical size for small text (sturdier strokes), bold
except Exception:
    pass
canvas = Image.new("L", (1200, 1200), 0)
ImageDraw.Draw(canvas).text((150, 50), "G", font=font, fill=255)
glyph = canvas.crop(canvas.getbbox())
width = round(glyph.width * height / glyph.height * a.squeeze)
glyph = glyph.resize((width, height), Image.LANCZOS)

left = a.cx - width // 2
mask = Image.new("L", img.size, 0); mask.paste(glyph, (left, a.top))
m = np.asarray(mask, np.float32) / 255

base = np.asarray(img, np.float32)
# A soft dark edge so the white print still reads on the cream head, like the real print does.
shadow = np.asarray(mask.filter(ImageFilter.GaussianBlur(3)), np.float32) / 255
base = base * (1 - 0.22 * shadow[..., None])
ink = np.array([236, 233, 226], np.float32)  # glass print white
out = base * (1 - 0.9 * m[..., None]) + ink * (0.9 * m[..., None])
Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).save(a.out, quality=95)
print("G", width, "x", height, "at", left, a.top)
