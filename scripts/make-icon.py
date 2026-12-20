#!/usr/bin/env python3
"""Draws the app icon: a gauge split harness (orange) / you (blue) / system (grey).

Writes both formats, named AppIcon so Xcode picks the right one:
  App/AppIcon.icon                          Icon Composer icon (macOS 26 and later: Liquid Glass layers)
  App/Assets.xcassets/AppIcon.appiconset    classic PNG set (macOS 14 and 15)

Usage: python3 scripts/make-icon.py   (from the repository root; needs Pillow)
"""
import json
import math
import os

from PIL import Image, ImageDraw, ImageFilter

S = 2048          # drawing size; everything below is in 1024-point units scaled by K
K = S / 1024
NAVY_TOP, NAVY_BOTTOM = (40, 48, 66), (14, 18, 28)
TRACK = (58, 66, 86, 255)
SEGMENTS = [(0.00, 0.42, (255, 159, 10, 255)),   # harness orange
            (0.42, 0.68, (10, 132, 255, 255)),   # you blue
            (0.68, 0.80, (152, 152, 158, 255))]  # system grey
NEEDLE = (245, 245, 247, 255)
START, SWEEP = 135, 270  # gauge opens at the bottom (PIL angles: clockwise from 3 o'clock)


def layer():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def sector(img, cx, cy, R, w, a0, a1, col, cap0=False, cap1=False):
    d = ImageDraw.Draw(img)
    n = max(int((a1 - a0) * 2), 2)
    outer = [(cx + (R + w / 2) * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
              cy + (R + w / 2) * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]
    inner = [(cx + (R - w / 2) * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
              cy + (R - w / 2) * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n, -1, -1)]
    d.polygon(outer + inner, fill=col)
    for a, cap in ((a0, cap0), (a1, cap1)):
        if cap:
            px, py = cx + R * math.cos(math.radians(a)), cy + R * math.sin(math.radians(a))
            d.ellipse((px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=col)


def draw_arcs(img, cx, cy, R, w, gap=2.2):
    sector(img, cx, cy, R, w, START, START + SWEEP, TRACK, True, True)
    for i, (f0, f1, col) in enumerate(SEGMENTS):
        tmp = layer()
        sector(tmp, cx, cy, R, w, START + SWEEP * f0 + (gap if i else 0),
               START + SWEEP * f1 - (0 if i == len(SEGMENTS) - 1 else gap), col,
               cap0=(i == 0), cap1=(i == len(SEGMENTS) - 1))
        img.alpha_composite(tmp)


def draw_needle(img, cx, cy, length, width, hub):
    d = ImageDraw.Draw(img)
    a = math.radians(START + SWEEP * SEGMENTS[-1][1])
    tip = (cx + length * math.cos(a), cy + length * math.sin(a))
    d.line([(cx, cy), tip], fill=NEEDLE, width=int(width))
    d.ellipse((tip[0] - width / 2, tip[1] - width / 2, tip[0] + width / 2, tip[1] + width / 2), fill=NEEDLE)
    d.ellipse((cx - hub, cy - hub, cx + hub, cy + hub), fill=NEEDLE)
    d.ellipse((cx - hub * 0.44, cy - hub * 0.44, cx + hub * 0.44, cy + hub * 0.44), fill=(0, 0, 0, 0))


def classic_icon():
    """Pre-rendered icon on the macOS grid: 824-point rounded square with a soft shadow."""
    img = layer()
    x0, y0, x1, y1 = [v * K for v in (100, 100, 924, 924)]
    r = 185 * K
    shadow = layer()
    ImageDraw.Draw(shadow).rounded_rectangle((x0, y0 + 14 * K, x1, y1 + 14 * K), r, fill=(0, 0, 0, 110))
    img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(18 * K)))
    body = Image.new("RGBA", (S, S))
    bd = ImageDraw.Draw(body)
    for y in range(S):
        t = min(max((y - y0) / (y1 - y0), 0), 1)
        bd.line([(0, y), (S, y)], fill=tuple(int(NAVY_TOP[i] + (NAVY_BOTTOM[i] - NAVY_TOP[i]) * t) for i in range(3)) + (255,))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((x0, y0, x1, y1), r, fill=255)
    img.paste(body, (0, 0), mask)
    cx, cy = 512 * K, 560 * K
    draw_arcs(img, cx, cy, 268 * K, 76 * K)
    needle = layer()
    draw_needle(needle, cx, cy, 200 * K, 26 * K, 50 * K)
    # The classic icon's hub hole shows the navy body.
    ImageDraw.Draw(needle).ellipse((cx - 22 * K, cy - 22 * K, cx + 22 * K, cy + 22 * K), fill=(28, 34, 48, 255))
    img.alpha_composite(needle)
    return img.resize((1024, 1024), Image.LANCZOS)


def write_appiconset(out, big):
    os.makedirs(out, exist_ok=True)
    images = []
    for size in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            name = f"icon_{size}x{size}{'@2x' if scale == 2 else ''}.png"
            big.resize((size * scale, size * scale), Image.LANCZOS).save(os.path.join(out, name))
            images.append({"idiom": "mac", "size": f"{size}x{size}", "scale": f"{scale}x", "filename": name})
    with open(os.path.join(out, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, f, indent=2)


def write_icon_composer(out):
    """Icon Composer bundle: the system draws the shape, glass and shadow; we supply a gradient fill
    and two transparent full-canvas layers (gauge arcs, needle)."""
    os.makedirs(os.path.join(out, "Assets"), exist_ok=True)
    cx, cy = 512 * K, 548 * K   # the full 1024 canvas is the icon shape here
    arcs = layer()
    draw_arcs(arcs, cx, cy, 318 * K, 92 * K, gap=2.0)
    arcs.resize((1024, 1024), Image.LANCZOS).save(os.path.join(out, "Assets", "gauge.png"))
    needle = layer()
    draw_needle(needle, cx, cy, 238 * K, 31 * K, 60 * K)
    needle.resize((1024, 1024), Image.LANCZOS).save(os.path.join(out, "Assets", "needle.png"))

    def srgb(rgb):
        return "srgb:" + ",".join(f"{c / 255:.5f}" for c in rgb) + ",1.00000"

    spec = {
        "fill": {
            "linear-gradient": [srgb(NAVY_TOP), srgb(NAVY_BOTTOM)],
            "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}},
        },
        "groups": [
            {"layers": [{"image-name": "needle.png", "name": "needle"}],
             "shadow": {"kind": "neutral", "opacity": 0.5},
             "translucency": {"enabled": False, "value": 0}},
            {"layers": [{"image-name": "gauge.png", "name": "gauge"}],
             "shadow": {"kind": "neutral", "opacity": 0.5},
             "translucency": {"enabled": True, "value": 0.2}},
        ],
        "supported-platforms": {"squares": "shared"},
    }
    with open(os.path.join(out, "icon.json"), "w") as f:
        json.dump(spec, f, indent=2)


if __name__ == "__main__":
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    write_appiconset(os.path.join(root, "App", "Assets.xcassets", "AppIcon.appiconset"), classic_icon())
    write_icon_composer(os.path.join(root, "App", "AppIcon.icon"))
    print("wrote App/Assets.xcassets/AppIcon.appiconset and App/AppIcon.icon")
