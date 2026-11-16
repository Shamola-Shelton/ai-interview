"""Draws the app icon, the adaptive-icon layers and the splash logo.

    python tool/make_icons.py

Writes PNGs to assets/icon/. The mark is a microphone with a voice waveform
inside it and an amber "AI" sparkle, on the app's teal. Needs Pillow and
numpy. Re-run after changing the design, then regenerate the platform icons:

    dart run flutter_launcher_icons
    dart run flutter_native_splash:create
"""

import math
import os

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'icon')
SIZE = 1024
SS = 3  # supersampling for smooth edges

TEAL_DEEP = (9, 84, 92)
TEAL_BRIGHT = (27, 197, 176)
INK = (13, 94, 99)          # waveform bars inside the microphone
AMBER_LIGHT = (254, 240, 160)
AMBER = (245, 158, 11)


def gradient(size, c0, c1, angle_deg=45.0):
    """Linear gradient from c0 to c1 across the square."""
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    a = math.radians(angle_deg)
    t = (x * math.cos(a) + y * math.sin(a)) / (size * (math.cos(a) + math.sin(a)))
    t = np.clip(t, 0, 1)[..., None]
    c0 = np.array(c0, np.float32)
    c1 = np.array(c1, np.float32)
    return Image.fromarray((c0 + (c1 - c0) * t).astype(np.uint8), 'RGB')


def background(size=SIZE):
    img = gradient(size, TEAL_DEEP, TEAL_BRIGHT, 55).convert('RGBA')
    # Soft highlight toward the top left, for depth.
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    d = np.hypot(x - size * 0.28, y - size * 0.22) / (size * 0.75)
    glow = np.clip(1 - d, 0, 1) ** 2 * 0.28
    white = np.zeros((size, size, 4), np.uint8)
    white[..., :3] = (150, 255, 232)
    white[..., 3] = (glow * 255).astype(np.uint8)
    return Image.alpha_composite(img, Image.fromarray(white, 'RGBA'))


def astroid_points(cx, cy, r, steps=160):
    """A four-pointed star with curved sides."""
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        pts.append((cx + r * math.cos(t) ** 3, cy + r * math.sin(t) ** 3))
    return pts


def mark_layers(mono=False):
    """The mark on a transparent SIZE canvas: (body, sparkle) RGBA images."""
    s = SIZE * SS
    k = s / 1024.0

    def sc(v):
        return v * k

    body = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(body)
    white = (255, 255, 255, 255)

    # Microphone capsule.
    d.rounded_rectangle(
        [sc(402), sc(214), sc(622), sc(552)], radius=sc(110), fill=white
    )
    # Holder: a U around the capsule, a stem and a base.
    cx, cy, rad, w = sc(512), sc(452), sc(186), sc(40)
    d.arc([cx - rad, cy - rad, cx + rad, cy + rad], 0, 180, fill=white, width=int(w))
    for ex in (cx - rad + w / 2, cx + rad - w / 2):  # round the open ends
        d.ellipse([ex - w / 2, cy - w / 2, ex + w / 2, cy + w / 2], fill=white)
    d.rectangle([sc(492), sc(640), sc(532), sc(742)], fill=white)
    d.rounded_rectangle([sc(404), sc(728), sc(620), sc(774)], radius=sc(23), fill=white)

    # Voice waveform inside the capsule.
    bars = [(60, 0), (116, 1), (168, 2), (116, 3), (60, 4)]
    bw, gap = 24, 18
    total = len(bars) * bw + (len(bars) - 1) * gap
    x0 = 512 - total / 2
    mid = 383
    if mono:
        cut = ImageDraw.Draw(body)
        fill = (0, 0, 0, 0)
    else:
        cut = d
        fill = INK + (255,)
    for h, i in bars:
        x = x0 + i * (bw + gap)
        cut.rounded_rectangle(
            [sc(x), sc(mid - h / 2), sc(x + bw), sc(mid + h / 2)],
            radius=sc(bw / 2),
            fill=fill,
        )

    # Sparkle ("AI"), a big and a small one.
    spark = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    mask = Image.new('L', (s, s), 0)
    md = ImageDraw.Draw(mask)
    md.polygon(astroid_points(sc(716), sc(262), sc(104)), fill=255)
    md.polygon(astroid_points(sc(800), sc(386), sc(46)), fill=255)
    if mono:
        spark = Image.new('RGBA', (s, s), white)
    else:
        spark = gradient(s, AMBER_LIGHT, AMBER, 60).convert('RGBA')
    spark.putalpha(mask)

    body = body.resize((SIZE, SIZE), Image.LANCZOS)
    spark = spark.resize((SIZE, SIZE), Image.LANCZOS)
    return body, spark


def fit(layers, radius):
    """Centres the opaque content and scales it to sit inside a circle."""
    merged = Image.alpha_composite(layers[0], layers[1])
    a = np.array(merged.split()[3])
    ys, xs = np.nonzero(a > 8)
    cx, cy = (xs.min() + xs.max()) / 2, (ys.min() + ys.max()) / 2
    dmax = np.hypot(xs - cx, ys - cy).max()
    scale = radius / dmax
    out = []
    for layer in layers:
        big = layer.resize(
            (round(SIZE * scale), round(SIZE * scale)), Image.LANCZOS
        )
        canvas = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
        ox = round(SIZE / 2 - cx * scale)
        oy = round(SIZE / 2 - cy * scale)
        canvas.paste(big, (ox, oy), big)
        out.append(canvas)
    return out


def with_shadow(layers):
    merged = Image.alpha_composite(layers[0], layers[1])
    alpha = merged.split()[3]
    shadow = Image.new('RGBA', merged.size, (4, 40, 46, 0))
    blurred = alpha.filter(ImageFilter.GaussianBlur(SIZE * 0.018))
    blurred = ImageChops.offset(blurred, 0, round(SIZE * 0.014))
    shadow.putalpha(blurred.point(lambda v: int(v * 0.38)))
    return Image.alpha_composite(shadow, merged)


def render_at(size, draw):
    """Runs [draw] with the canvas size set to [size] px, so the result is
    drawn at that resolution instead of being scaled up afterwards."""
    global SIZE
    previous = SIZE
    SIZE = size
    try:
        return draw()
    finally:
        SIZE = previous


def save(img, name, mode=None):
    os.makedirs(OUT, exist_ok=True)
    if mode:
        img = img.convert(mode)
    path = os.path.join(OUT, name)
    img.save(path, optimize=True)
    print('wrote', os.path.relpath(path), img.size, img.mode)


def main():
    colour = mark_layers()
    # Full icon: the system rounds the corners, so no transparency.
    bg = background()
    full = Image.alpha_composite(bg, with_shadow(fit(colour, 360)))
    save(full, 'icon.png', 'RGB')

    # Adaptive icon: the mark must stay inside the 66 dp safe circle (~313 px).
    save(bg, 'background.png', 'RGB')
    save(with_shadow(fit(colour, 296)), 'foreground.png')

    # Android 13 themed icon: a one-colour silhouette.
    mono = mark_layers(mono=True)
    merged = Image.alpha_composite(*fit(mono, 296))
    save(merged, 'monochrome.png')

    # Splash before Android 12 and inside the app: the mark alone, 512 px.
    splash = with_shadow(fit(colour, 300)).resize((512, 512), Image.LANCZOS)
    save(splash, 'splash_logo.png')

    # Android 12 draws its splash icon in a 288 dp box, which is 1152 px on the
    # sharpest screens. A smaller file is scaled up and looks blurry, so draw
    # it at 1152 px. The mark stays inside the 768 px circle the system shows.
    big = render_at(
        1152,
        lambda: with_shadow(fit(mark_layers(), 337)),
    )
    save(big, 'splash_logo_android12.png')


if __name__ == '__main__':
    main()
