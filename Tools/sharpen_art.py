#!/usr/bin/env python3
"""Tools/render_logo_art.js'in 4 kat büyük çizdiği görselleri asıl boyuta küçültür ve hafifçe netleştirir."""
import os
from PIL import Image, ImageFilter

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZES = {
    "Assets/_Project/Art/AppIcon.png": (1024, 1024),
    "store/app-store/AppIcon-1024.png": (1024, 1024),
    "store/google-play/icon-512.png": (512, 512),
    "store/google-play/feature-graphic.png": (1024, 500),
    "Assets/_Project/Resources/BusTycoon/UI/logo_emblem.png": (384, 384),
}
for rel, size in SIZES.items():
    path = os.path.join(REPO, rel)
    image = Image.open(path)
    image = image.convert("RGBA" if rel.endswith("logo_emblem.png") else "RGB")
    if image.size != size:
        image = image.resize(size, Image.LANCZOS)
    image = image.filter(ImageFilter.UnsharpMask(radius=1.2, percent=60, threshold=2))
    image.save(path, optimize=True)
    print(rel, image.size)
