#!/usr/bin/env python3
"""
Steam (piksel-art) sürümünün yazı tipleri: Jersey 10 (kalın başlıklar, rakamlar) ve Jersey 15 (metin), SIL OFL 1.1.
Google Fonts deposundan indirilir; Türkçe harfler yazı tipinde var, eksik olan ₺ (U+20BA) piksel ızgarasında çizilip
eklenir. Harfler Inter'den küçük durduğu için em kutusu küçültülür (glifler %30 büyük görünür, satır yüksekliği Inter'e
yakın kalır): arayüz stilleri (App.uss) iki yazı tipinde aynı ölçülerle çalışır.

Çıktı: Assets/_Project/Resources/BusTycoon/Fonts/Jersey10-TR.ttf, Jersey15-TR.ttf, OFL-Jersey.txt
Kullanım: python3 Tools/make_pixel_fonts.py
Gereksinim: fontTools (pip); internet (raw.githubusercontent.com)
"""
import io
import os
import urllib.request

from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(REPO, "Assets", "_Project", "Resources", "BusTycoon", "Fonts")
SOURCE = "https://raw.githubusercontent.com/google/fonts/main/ofl/"
SCALE = 1.3            # glifler Inter'in büyük harf boyuna yaklaşsın
ASCENT, DESCENT = 0.96, 0.32  # yeni em'e göre satır kutusu (Inter: 0,97 / 0,24)

# ₺ — üstten alta piksel ızgarası; hücre boyu yazı tipinin piksel birimi (Jersey 10: 75, Jersey 15: 50)
LIRA = {
    75: [".XX....", ".XX....", ".XX.XXX", "XXXXX..", ".XX....", ".XX.XXX", "XXXXX.X", ".XX...X", ".XXXXXX", ".XXXXX."],
    50: [".XXX.....", ".XXX.....", ".XXX.....", ".XXX..XXX", ".XXXXXX..", "XXXXX....", ".XXX.....", ".XXX..XXX", ".XXXXXX..",
         "XXXXX...X", ".XXX....X", ".XXX....X", ".XXXXXXXX", ".XXXXXXX.", ".XXXXXX.."],
}

FONTS = [
    # (kaynak, çıktı, piksel birimi, sol boşluk)
    ("jersey10/Jersey10-Regular.ttf", "Jersey10-TR.ttf", 75, 0),
    ("jersey15/Jersey15-Regular.ttf", "Jersey15-TR.ttf", 50, 50),
]


def download(path):
    with urllib.request.urlopen(SOURCE + path, timeout=60) as response:
        return response.read()


def add_lira(font, cell, lsb):
    grid = LIRA[cell]
    pen = TTGlyphPen(None)
    rows = len(grid)
    for r, line in enumerate(grid):
        y0 = (rows - 1 - r) * cell
        for c, ch in enumerate(line):
            if ch != "X":
                continue
            x0 = lsb + c * cell
            pen.moveTo((x0, y0))
            pen.lineTo((x0, y0 + cell))
            pen.lineTo((x0 + cell, y0 + cell))
            pen.lineTo((x0 + cell, y0))
            pen.closePath()
    name = "uni20BA"
    order = font.getGlyphOrder()
    if name not in order:
        font.setGlyphOrder(order + [name])
    font["glyf"][name] = pen.glyph()
    font["hmtx"][name] = (lsb + len(grid[0]) * cell + 2 * cell, lsb)
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap[0x20BA] = name
    font["maxp"].numGlyphs = len(font.getGlyphOrder())


def rescale(font):
    """Em kutusunu küçültür: glif koordinatları aynı kalır, aynı punto boyunda %30 büyük çizilir."""
    upm = round(font["head"].unitsPerEm / SCALE)
    font["head"].unitsPerEm = upm
    ascent, descent = round(ASCENT * upm), round(DESCENT * upm)
    font["hhea"].ascent, font["hhea"].descent, font["hhea"].lineGap = ascent, -descent, 0
    os2 = font["OS/2"]
    os2.sTypoAscender, os2.sTypoDescender, os2.sTypoLineGap = ascent, -descent, 0
    os2.usWinAscent, os2.usWinDescent = ascent, descent


def main():
    os.makedirs(OUT, exist_ok=True)
    for source, output, cell, lsb in FONTS:
        font = TTFont(io.BytesIO(download(source)))
        missing = [c for c in "ğĞşŞıİçÇöÖüÜ" if ord(c) not in font.getBestCmap()]
        assert not missing, f"{source}: eksik harf {missing}"
        add_lira(font, cell, lsb)
        rescale(font)
        path = os.path.join(OUT, output)
        font.save(path)
        print(f"{output}: {os.path.getsize(path) // 1024} KB")
    with open(os.path.join(OUT, "OFL-Jersey.txt"), "wb") as f:
        f.write(download("jersey10/OFL.txt"))


if __name__ == "__main__":
    main()
