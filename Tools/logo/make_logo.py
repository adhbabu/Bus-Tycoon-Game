#!/usr/bin/env python3
"""Ana logodan (Tools/logo/logo.webp + simge.webp) oyun ve mağaza görsellerini üretir.

  Assets/_Project/Art/AppIcon.png                            1024×1024  uygulama simgesi
  Assets/_Project/Resources/BusTycoon/UI/logo_emblem.png      384×384   giriş ekranı rozeti (yuvarlak köşe, saydam)
  Assets/_Project/Resources/BusTycoon/UI/logo_wordmark.png   1000×434   giriş ekranı yazısı (saydam)
  store/app-store/AppIcon-1024.png                           1024×1024  App Store simgesi
  store/google-play/icon-512.png                              512×512   Google Play simgesi
  store/google-play/feature-graphic.png                      1024×500   Google Play öne çıkan görsel

Kullanım: python3 Tools/logo/make_logo.py   (Pillow ve numpy gerekir)
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
UI = "Assets/_Project/Resources/BusTycoon/UI/"
K = 2720 / 1400  # aşağıdaki logo koordinatları 1400 piksel genişliğe göre


def save(image, rel):
    image.save(REPO / rel, optimize=True)
    print(rel, image.size)


def mask(size, draw, scale=4):
    """Kenarı yumuşak maske: büyük çizip küçültür."""
    big = Image.new("L", (size[0] * scale, size[1] * scale), 0)
    draw(ImageDraw.Draw(big), scale)
    return big.resize(size, Image.LANCZOS)


icon = Image.open(HERE / "simge.webp").convert("RGB")
full = icon.resize((1024, 1024), Image.LANCZOS)
save(full, "Assets/_Project/Art/AppIcon.png")
save(full, "store/app-store/AppIcon-1024.png")
save(icon.resize((512, 512), Image.LANCZOS), "store/google-play/icon-512.png")

emblem = icon.resize((384, 384), Image.LANCZOS).convert("RGBA")
emblem.putalpha(mask((384, 384), lambda d, s: d.rounded_rectangle((6 * s, 6 * s, 378 * s, 378 * s), 88 * s, fill=255)))
save(emblem, UI + "logo_emblem.png")

logo = Image.open(HERE / "logo.webp").convert("RGB")
save(logo.crop((0, 84, 2720, 84 + 1328)).resize((1024, 500), Image.LANCZOS), "store/google-play/feature-graphic.png")

# Yazı: otobüsün altındaki iki satır. Zemin koyu olduğu için harfler parlaklıktan ayrılır, alt şerit olduğu gibi kalır.
pixels = np.asarray(logo).astype(float)
letters = np.clip((pixels.max(axis=2) - 62) / 50, 0, 1)
area = mask(logo.size, lambda d, s: [
    d.polygon([(x * K * s, y * K * s) for x, y in p], fill=255)
    for p in ([(280, 404), (1120, 404), (1120, 556), (280, 556)], [(872, 372), (966, 372), (966, 410), (872, 410)])], 1)
bar = mask(logo.size, lambda d, s: d.polygon(
    [(x * K * s, y * K * s) for x, y in [(308.5, 562.5), (1082.5, 562.5), (1068, 650), (293.5, 650)]], fill=255), 2)
alpha = np.maximum(letters * np.asarray(area) / 255, np.asarray(bar) / 255)
word = Image.fromarray(np.dstack([pixels, alpha * 255]).round().astype("uint8"), "RGBA")
word = word.crop(tuple(round(v * K) for v in (290, 372, 1102, 653)))
word = word.resize((1000, round(word.height * 1000 / word.width)), Image.LANCZOS)
canvas = Image.new("RGBA", (1000, 434), (0, 0, 0, 0))
canvas.paste(word, (0, (434 - word.height) // 2))
save(canvas, UI + "logo_wordmark.png")
