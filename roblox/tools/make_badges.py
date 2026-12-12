#!/usr/bin/env python3
"""Rozet simgeleri: store/badges/<anahtar>.png (512x512) ve store/badges/badges.json (TR/EN ad ve açıklama).

Sade, kalın, düz, yuvarlak amblemler; renkler oyunun hat renklerinden (src/shared/Style.luau ▸ Style.lines). Yazı
yok, dış görsel yok: bütün şekiller burada çizilir. Roblox rozet simgesini daire olarak kırpar: amblem tuvali
doldurur, köşeler saydamdır. Çıktı her çalıştırmada aynıdır.

    python3 tools/make_badges.py          # Pillow gerekir

Rozetler Creator Hub'da (ya da Open Cloud ile) elle oluşturulur; numaraları src/shared/Config.luau ▸ BADGES'e yazılır.
"""

import json
import math
import os

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "store", "badges")
SIZE = 512
SCALE = 4  # büyük çizip küçültülür (yumuşak kenar)
S = SIZE * SCALE
WHITE = (255, 255, 255, 255)
INK = (59, 58, 64, 255)

# Style.lines'tan
COLORS = {
    "welcome": "#F2A60D",  # altın sarı (oyunun kahraman otobüsü)
    "firstLine": "#2D7DD2",  # gök mavi
    "millionaire": "#22A06B",  # yaprak yeşil
    "firstRebirth": "#9A5AE6",  # menekşe
    "worldTraveler": "#0AA6A6",  # deniz yeşili
}

TEXTS = {
    "welcome": {
        "name": {"tr": "Hoş Geldin, Patron!", "en": "Welcome, Boss!"},
        "description": {
            "tr": "Otobüs İmparatoru'na ilk kez geldin. Garajın seni bekliyor!",
            "en": "You arrived in Bus Empire Tycoon. Your garage is waiting!",
        },
    },
    "firstLine": {
        "name": {"tr": "İlk Hat", "en": "First Line"},
        "description": {
            "tr": "İki durağı birleştirip ilk otobüs hattını açtın.",
            "en": "You linked two stops and opened your first bus line.",
        },
    },
    "millionaire": {
        "name": {"tr": "Milyoner", "en": "Millionaire"},
        "description": {
            "tr": "Seferlerden toplam 1.000.000 $ kazandın. Kasa dolup taşıyor!",
            "en": "You earned $1,000,000 in total from trips. The till is overflowing!",
        },
    },
    "firstRebirth": {
        "name": {"tr": "Yeniden Doğuş", "en": "Reborn"},
        "description": {
            "tr": "İlk rebirth'ünü yaptın: kalıcı gelir çarpanı ve yeni bir bölge senin.",
            "en": "You did your first rebirth: a permanent income boost and a new region.",
        },
    },
    "worldTraveler": {
        "name": {"tr": "Dünya Gezgini", "en": "World Traveler"},
        "description": {
            "tr": "Dünya Haritası'na ilk kez çıktın. Şehirler arası yollar seni bekliyor!",
            "en": "You reached the World Map for the first time. The intercity roads await!",
        },
    },
}


def hex_rgba(value, alpha=255):
    value = value.lstrip("#")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4)) + (alpha,)


def mix(color, other, amount):
    return tuple(round(a + (b - a) * amount) for a, b in zip(color[:3], other[:3])) + (255,)


def p(v):
    """Oransal ölçü (0..1) → büyük tuvalde piksel."""
    return v * S


def box(cx, cy, w, h):
    return [p(cx - w / 2), p(cy - h / 2), p(cx + w / 2), p(cy + h / 2)]


def rounded(draw, cx, cy, w, h, r, fill):
    draw.rounded_rectangle(box(cx, cy, w, h), radius=p(r), fill=fill)


def circle(draw, cx, cy, r, fill=None, outline=None, width=0):
    draw.ellipse(box(cx, cy, r * 2, r * 2), fill=fill, outline=outline, width=round(p(width)) if width else 0)


def arc(draw, cx, cy, r, start, end, width, fill):
    draw.arc(box(cx, cy, r * 2, r * 2), start, end, fill=fill, width=round(p(width)))


# ---------------------------------------------------------------- simgeler (beyaz, kalın)


def draw_bus(draw, base):
    """Önden otobüs: gövde, büyük ön cam, farlar, tampon, tekerler, ayna kolları."""
    rounded(draw, 0.5, 0.5, 0.46, 0.5, 0.07, WHITE)  # gövde
    rounded(draw, 0.5, 0.42, 0.36, 0.2, 0.035, base)  # ön cam
    rounded(draw, 0.5, 0.29, 0.22, 0.045, 0.02, base)  # hat tabelası
    for x in (0.37, 0.63):
        circle(draw, x, 0.63, 0.035, fill=base)  # farlar
    rounded(draw, 0.5, 0.715, 0.3, 0.03, 0.015, base)  # tampon çizgisi
    for x in (0.355, 0.645):
        rounded(draw, x, 0.775, 0.085, 0.08, 0.025, WHITE)  # tekerler
    for x, d in ((0.255, -1), (0.745, 1)):
        rounded(draw, x + d * 0.02, 0.37, 0.025, 0.1, 0.012, WHITE)  # ayna kolları


def draw_line(draw, base):
    """Hat: iki durak arasında kıvrımlı kalın şerit (haritadaki gibi açık daire, kalın halka)."""
    points = [(0.27, 0.66), (0.4, 0.66), (0.6, 0.38), (0.73, 0.38)]
    width = 0.085
    draw.line([(p(x), p(y)) for x, y in points], fill=WHITE, width=round(p(width)), joint="curve")
    for x, y in points[1:3]:
        circle(draw, x, y, width / 2, fill=WHITE)
    for x, y in (points[0], points[-1]):
        circle(draw, x, y, 0.105, fill=base)
        circle(draw, x, y, 0.105, outline=WHITE, width=0.055)
        circle(draw, x, y, 0.04, fill=WHITE)


def draw_coin(draw, base):
    """Dolar sikkesi: kalın kenarlı para, ortada yazısız "$" biçimi (iki yay ve dikey çubuk)."""
    circle(draw, 0.5, 0.5, 0.27, fill=WHITE)
    circle(draw, 0.5, 0.5, 0.215, outline=base, width=0.028)
    w = 0.05
    r = 0.072
    # S (açılar saat yönünde, 3'ten): üst yay sağ üstten tepeye, sola, ortaya; alt yay ortadan sağa, dibe, sol alta
    arc(draw, 0.5, 0.5 - r, r, 90, 330, w, base)
    arc(draw, 0.5, 0.5 + r, r, 270, 510, w, base)
    for angle, cy in ((330, 0.5 - r), (150, 0.5 + r)):  # uçlar yuvarlak
        a = math.radians(angle)
        circle(draw, 0.5 + (r - w / 2) * math.cos(a), cy + (r - w / 2) * math.sin(a), w / 2, fill=base)
    rounded(draw, 0.5, 0.5, 0.032, 0.39, 0.016, base)  # dikey çubuk


def draw_rebirth(draw, base):
    """Rebirth: iki ok yayı birbirini kovalıyor (döngü), ortada küçük yıldız gibi nokta."""
    r = 0.2
    w = 0.075
    arc(draw, 0.5, 0.5, r, 200, 340, w, WHITE)
    arc(draw, 0.5, 0.5, r, 20, 160, w, WHITE)
    rr = r - w / 2
    for tip in (340, 160):
        a = math.radians(tip)
        x, y = 0.5 + rr * math.cos(a), 0.5 + rr * math.sin(a)
        # okun başı: yay yönünde (saat yönü) üçgen
        t = a + math.pi / 2
        n = a
        head = 0.085
        pts = [
            (x + math.cos(t) * head, y + math.sin(t) * head),
            (x + math.cos(n) * head, y + math.sin(n) * head),
            (x - math.cos(n) * head, y - math.sin(n) * head),
        ]
        draw.polygon([(p(px), p(py)) for px, py in pts], fill=WHITE)
    for start in (200, 20):
        a = math.radians(start)
        circle(draw, 0.5 + rr * math.cos(a), 0.5 + rr * math.sin(a), w / 2, fill=WHITE)
    circle(draw, 0.5, 0.5, 0.055, fill=WHITE)


def draw_globe(draw, base):
    """Küre: daire, iki paralel, bir meridyen ve dışında ince yörünge yayı (ufak otobüs noktasıyla)."""
    r = 0.22
    w = 0.04
    circle(draw, 0.5, 0.5, r, outline=WHITE, width=w)
    rounded(draw, 0.5, 0.5, 2 * r - 0.01, w, w / 2, WHITE)  # ekvator
    for dy in (-0.105, 0.105):
        half = math.sqrt(max(r * r - dy * dy, 0)) - 0.025
        rounded(draw, 0.5, 0.5 + dy, 2 * half, w * 0.85, w / 2, WHITE)
    draw.ellipse(box(0.5, 0.5, 0.2, 2 * r), outline=WHITE, width=round(p(w)))  # meridyen
    rounded(draw, 0.5, 0.5, w, 2 * r - 0.01, w / 2, WHITE)
    arc(draw, 0.5, 0.5, r + 0.085, 300, 350, 0.03, WHITE)  # yörünge
    a = math.radians(350)
    circle(draw, 0.5 + (r + 0.085 - 0.015) * math.cos(a), 0.5 + (r + 0.085 - 0.015) * math.sin(a), 0.032, fill=WHITE)


DRAW = {
    "welcome": draw_bus,
    "firstLine": draw_line,
    "millionaire": draw_coin,
    "firstRebirth": draw_rebirth,
    "worldTraveler": draw_globe,
}


def emblem(key):
    base = hex_rgba(COLORS[key])
    dark = mix(base, (0, 0, 0), 0.18)
    light = mix(base, (255, 255, 255), 0.22)
    image = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    circle(draw, 0.5, 0.5, 0.5, fill=dark)  # dış kenar
    circle(draw, 0.5, 0.5, 0.455, fill=base)
    circle(draw, 0.5, 0.5, 0.415, outline=light, width=0.012)  # ince iç halka

    # simge ayrı katmanda: altına yumuşak, hafif koyu bir gölge
    icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    DRAW[key](ImageDraw.Draw(icon), base)
    alpha = icon.split()[3]
    shadow = Image.new("RGBA", (S, S), mix(base, (0, 0, 0), 0.45)[:3] + (0,))
    shadow.putalpha(alpha.point(lambda v: v * 0.35))
    shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.012))
    image.alpha_composite(shadow, (0, round(S * 0.014)))
    # simgenin içindeki "base" renkli oyuklar zeminle aynı kalsın: simge doğrudan konur
    image.alpha_composite(icon)
    return image.resize((SIZE, SIZE), Image.LANCZOS)


def main():
    os.makedirs(OUT, exist_ok=True)
    manifest = []
    for key in DRAW:
        path = os.path.join(OUT, f"{key}.png")
        emblem(key).save(path, optimize=True)
        entry = {"key": key, "file": f"{key}.png", "color": COLORS[key], "configKey": f"Config.BADGES.{key}"}
        entry.update(TEXTS[key])
        manifest.append(entry)
        print(f"rozet: {os.path.relpath(path, ROOT)}")
    with open(os.path.join(OUT, "badges.json"), "w", encoding="utf-8") as handle:
        json.dump({"badges": manifest}, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    print(f"rozet listesi: {os.path.relpath(os.path.join(OUT, 'badges.json'), ROOT)}")


if __name__ == "__main__":
    main()
