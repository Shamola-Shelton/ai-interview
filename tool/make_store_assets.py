"""Draws the Google Play listing graphics that need no phone.

    python tool/make_store_assets.py

Writes to assets/store/:
  icon_512.png               the 512 x 512 app icon Play asks for
  feature_graphic_1024x500.png  the banner shown at the top of the listing

Phone screenshots are taken from a real device (see docs/play-store-listing.md).
Needs Pillow and numpy, and assets/icon/ from tool/make_icons.py.
"""

import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_icons  # noqa: E402

ICONS = os.path.join(HERE, '..', 'assets', 'icon')
OUT = os.path.join(HERE, '..', 'assets', 'store')

FONT_BOLD = [r'C:\Windows\Fonts\segoeuib.ttf', r'C:\Windows\Fonts\arialbd.ttf']
FONT_REG = [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\arial.ttf']


def font(candidates, size):
    for path in candidates:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def main():
    os.makedirs(OUT, exist_ok=True)

    icon = Image.open(os.path.join(ICONS, 'icon.png')).convert('RGB')
    icon.resize((512, 512), Image.LANCZOS).save(os.path.join(OUT, 'icon_512.png'))

    w, h = 1024, 500
    banner = make_icons.gradient(max(w, h), make_icons.TEAL_DEEP, make_icons.TEAL_BRIGHT, 20)
    banner = banner.crop((0, 0, w, h)).convert('RGBA')

    # The mark on the left, with a soft shadow.
    fg = Image.open(os.path.join(ICONS, 'foreground.png')).convert('RGBA')
    size = 430
    banner.alpha_composite(fg.resize((size, size), Image.LANCZOS), (40, (h - size) // 2))

    d = ImageDraw.Draw(banner)
    title = font(FONT_BOLD, 88)
    tag = font(FONT_REG, 36)
    x = 450
    d.text((x, 150), 'AI Interview', font=title, fill=(255, 255, 255, 255))
    d.text((x, 262), 'Practise out loud.', font=tag, fill=(255, 255, 255, 235))
    d.text((x, 308), 'Walk in ready.', font=tag, fill=(254, 240, 160, 255))
    banner.convert('RGB').save(os.path.join(OUT, 'feature_graphic_1024x500.png'), optimize=True)
    print('wrote assets/store/icon_512.png and feature_graphic_1024x500.png')


if __name__ == '__main__':
    main()
