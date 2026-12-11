#!/usr/bin/env python3
"""Mağaza kapak görseli: render_sim.py'nin bir görünüm resminin üstüne sade başlık kartı koyar.

Kullanım:
    python3 tools/make_thumbnail.py view-merkez.png store/thumbnail-1920x1080.jpg

Resim 1920x1080'e kırpılıp ölçeklenir; sol üstte beyaz, yuvarlak köşeli bir kart (oyun adı, alt yazı ve
hat renklerinde kısa bir şerit) çizilir. Renkler src/shared/Style.luau ile aynıdır.
"""

import argparse
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

WIDTH, HEIGHT = 1920, 1080
INK = (0x3B, 0x3A, 0x40)
INK_SOFT = (0x6B, 0x6A, 0x70)
WHITE = (255, 255, 255)
LINES = [(0xE8, 0x50, 0x5B), (0x2D, 0x7D, 0xD2), (0xF5, 0xB3, 0x23), (0x22, 0xA0, 0x6B)]

FONT_DIRS = ["/usr/share/fonts/opentype/inter", "/usr/share/fonts/truetype/dejavu"]


def font(names, size):
    for folder in FONT_DIRS:
        for name in names:
            path = os.path.join(folder, name)
            if os.path.exists(path):
                return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def cover(image):
    """Resmi oranını bozmadan 1920x1080'i dolduracak şekilde ölçekle ve ortadan kırp."""
    scale = max(WIDTH / image.width, HEIGHT / image.height)
    resized = image.resize((round(image.width * scale), round(image.height * scale)), Image.LANCZOS)
    left = (resized.width - WIDTH) // 2
    top = (resized.height - HEIGHT) // 2
    return resized.crop((left, top, left + WIDTH, top + HEIGHT))


def stop(draw, x, y, radius, ring):
    draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=WHITE, outline=ring, width=max(3, radius // 3))


def card(base, title, subtitle):
    title_font = font(["InterDisplay-Bold.otf", "Inter-Bold.otf", "DejaVuSans-Bold.ttf"], 92)
    sub_font = font(["Inter-SemiBold.otf", "Inter-Medium.otf", "DejaVuSans.ttf"], 38)
    probe = ImageDraw.Draw(base)
    title_box = probe.textbbox((0, 0), title, font=title_font)
    sub_box = probe.textbbox((0, 0), subtitle, font=sub_font)
    pad = 56
    inner = max(title_box[2] - title_box[0], sub_box[2] - sub_box[0])
    width = inner + pad * 2
    x0, y0 = 72, 72
    strip_y = y0 + pad + (title_box[3] - title_box[1]) + 26 + (sub_box[3] - sub_box[1]) + 56
    height = strip_y - y0 + 16 + pad - 8

    # yumuşak gölge
    shadow = Image.new("RGBA", base.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((x0, y0 + 10, x0 + width, y0 + height + 10), 40, fill=(40, 40, 50, 60))
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    base.alpha_composite(shadow)

    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    draw.rounded_rectangle((x0, y0, x0 + width, y0 + height), 40, fill=WHITE + (246,))
    y = y0 + pad - title_box[1]
    draw.text((x0 + pad, y), title, font=title_font, fill=INK)
    y = y0 + pad + (title_box[3] - title_box[1]) + 26 - sub_box[1]
    draw.text((x0 + pad, y), subtitle, font=sub_font, fill=INK_SOFT)

    # hat renklerinde kısa şerit: dört renk, aralarda beyaz durak simgeleri
    left, right = x0 + pad, x0 + pad + min(inner, 520)
    step = (right - left) / len(LINES)
    for i, color in enumerate(LINES):
        draw.line((left + step * i, strip_y, left + step * (i + 1), strip_y), fill=color, width=14)
    for i in range(len(LINES) + 1):
        stop(draw, round(left + step * i), strip_y, 16, INK)
    base.alpha_composite(layer)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("render")
    parser.add_argument("out")
    parser.add_argument("--title", default="BUS EMPIRE TYCOON")
    parser.add_argument("--subtitle", default="Draw bus lines across a real city")
    args = parser.parse_args()
    base = cover(Image.open(args.render).convert("RGB")).convert("RGBA")
    card(base, args.title, args.subtitle)
    out = base.convert("RGB")
    if args.out.lower().endswith((".jpg", ".jpeg")):
        out.save(args.out, quality=90, optimize=True)
    else:
        out.save(args.out)
    print("%s %dx%d" % (args.out, out.width, out.height))


if __name__ == "__main__":
    main()
