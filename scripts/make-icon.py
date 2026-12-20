#!/usr/bin/env python3
# Draws the app icon (gauge split harness / you / system) and writes the AppIcon set.
# Usage: python3 scripts/make-icon.py App/Assets.xcassets/AppIcon.appiconset   (needs Pillow)
import math, os, sys, json
from PIL import Image, ImageDraw, ImageFilter
S = 2048  # draw at 2x, then downsample
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
k = S / 1024
# macOS icon grid: 824x824 rounded square centred, corner radius ~185
x0, y0, x1, y1 = [v * k for v in (100, 100, 924, 924)]
r = 185 * k
# soft drop shadow
sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(sh).rounded_rectangle((x0, y0 + 14 * k, x1, y1 + 14 * k), r, fill=(0, 0, 0, 110))
sh = sh.filter(ImageFilter.GaussianBlur(18 * k))
img.alpha_composite(sh)
# vertical gradient body
body = Image.new("RGBA", (S, S))
top, bot = (40, 48, 66), (14, 18, 28)
bd = ImageDraw.Draw(body)
for y in range(S):
    t = min(max((y - y0) / (y1 - y0), 0), 1)
    bd.line([(0, y), (S, y)], fill=tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)) + (255,))
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle((x0, y0, x1, y1), r, fill=255)
img.paste(body, (0, 0), mask)
d = ImageDraw.Draw(img)
# subtle top highlight edge


cx, cy = 512 * k, 560 * k
R = 268 * k
w = 76 * k
start, sweep = 135, 270  # gauge opens at the bottom (PIL angles: clockwise from 3 o'clock)
def layer():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))
def sector(dr, a0, a1, col, cap0=False, cap1=False):
    pts = []
    n = max(int((a1 - a0) * 2), 2)
    for i in range(n + 1):
        a = math.radians(a0 + (a1 - a0) * i / n)
        pts.append((cx + (R + w / 2) * math.cos(a), cy + (R + w / 2) * math.sin(a)))
    for i in range(n, -1, -1):
        a = math.radians(a0 + (a1 - a0) * i / n)
        pts.append((cx + (R - w / 2) * math.cos(a), cy + (R - w / 2) * math.sin(a)))
    dr.polygon(pts, fill=col)
    for a, cap in ((a0, cap0), (a1, cap1)):
        if cap:
            rad = math.radians(a)
            px, py = cx + R * math.cos(rad), cy + R * math.sin(rad)
            dr.ellipse((px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=col)
L1 = layer(); sector(ImageDraw.Draw(L1), start, start + sweep, (58, 66, 86, 255), True, True); img.alpha_composite(L1)
gap = 2.2
segs = [(0.00, 0.42, (255, 159, 10, 255)),   # harness orange
        (0.42, 0.68, (10, 132, 255, 255)),   # you blue
        (0.68, 0.80, (152, 152, 158, 255))]  # system grey
for i, (f0, f1, col) in enumerate(segs):
    L2 = layer()
    sector(ImageDraw.Draw(L2), start + sweep * f0 + (gap if i else 0), start + sweep * f1 - (0 if i == 2 else gap),
           col, cap0=(i == 0), cap1=(i == 2))
    img.alpha_composite(L2)
d = ImageDraw.Draw(img)
# needle pointing at the end of the used part
na = math.radians(start + sweep * 0.80)
Ln = 200 * k
tip = (cx + Ln * math.cos(na), cy + Ln * math.sin(na))
d.line([(cx, cy), tip], fill=(245, 245, 247, 255), width=int(26 * k))
d.ellipse((tip[0] - 13 * k, tip[1] - 13 * k, tip[0] + 13 * k, tip[1] + 13 * k), fill=(245, 245, 247, 255))
d.ellipse((cx - 50 * k, cy - 50 * k, cx + 50 * k, cy + 50 * k), fill=(245, 245, 247, 255))
d.ellipse((cx - 22 * k, cy - 22 * k, cx + 22 * k, cy + 22 * k), fill=(28, 34, 48, 255))

big = img.resize((1024, 1024), Image.LANCZOS)
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
images = []
for size in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        px = size * scale
        name = f"icon_{size}x{size}{'@2x' if scale == 2 else ''}.png"
        big.resize((px, px), Image.LANCZOS).save(os.path.join(out, name))
        images.append({"idiom": "mac", "size": f"{size}x{size}", "scale": f"{scale}x", "filename": name})
json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, open(os.path.join(out, "Contents.json"), "w"), indent=2)
pass
