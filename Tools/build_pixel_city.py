#!/usr/bin/env python3
"""
Steam (piksel-art) sürümünün şehir haritaları: build_city.py'nin aynı vektör döşemelerinden, aynı sınırlarla, yumuşatmasız
piksel çizim. İki palet: gündüz (krem-yeşil, mavi deniz) ve akşam (mor-lacivert, sıcak ışıklı evler). Oyun saatine göre
ikisi arasında geçilir (Game/CityView.cs, BusTycoon/PixelMap gölgelendiricisi).

Çıktı (Assets/StreamingAssets/PixelCities/<kimlik>/):
  day.png   gündüz haritası (uzun kenar 2048 px, paletli PNG; map.jpg ile aynı alan)
  dusk.png  akşam haritası

Çizim: kara, konut, çim, park, orman, kamu alanı, su → kıyıda kum ve köpük şeridi, açıkta koyu su ve dalga çizgileri;
ana yollar 1-2 piksel; parklara ve ormanlara piksel ağaçlar, konut alanlarına kırmızı çatılı küçük evler serpilir
(şehre göre sabit tohum: her derlemede aynı harita).

Kullanım: python3 Tools/build_pixel_city.py [şehir kimliği ...]   (boşsa hepsi)
Gereksinim: build_city.py ile aynı (mapbox-vector-tile, cairosvg, Pillow) + numpy; internet (tiles.openfreemap.org)
"""
import os
import random
import sys
import time

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_city as bc  # noqa: E402

OUT = os.path.join(bc.REPO, "Assets", "StreamingAssets", "PixelCities")
LONG_SIDE = 2048


def hexrgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))


PALETTES = {
    "day": dict(
        land="#D6D29C", resid="#E2D6AB", grass="#AFC872", park="#97BE62", wood="#86B358", civic="#CBD68F",
        water="#6CB6D0", deep="#5EA6C4", foam="#B5E3E8", sand="#EFE0A6", wave="#8FCFE0",
        road="#FAF2DA", major="#F4CB72", major_edge="#C99A52", minor="#ECE2C2",
        tree_o="#3E6B3A", tree_d="#5B8C3E", tree_m="#77A84A", tree_l="#9CCB62", trunk="#7A5233",
        roof=["#D46A4C", "#C9573F", "#E08A50", "#B8674A"], roof_l="#F09A72", wall="#F7EBD0", dark_wall=None,
        door="#7A5233", shadow="#B7AE7E"),
    "dusk": dict(
        land="#4C4A6E", resid="#565078", grass="#4D6466", park="#4A6B62", wood="#425F5A", civic="#525A76",
        water="#2E4A78", deep="#29426C", foam="#5E7FB0", sand="#6E6488", wave="#4A68A0",
        road="#9C8FB0", major="#F3B866", major_edge="#9A6A48", minor="#6A6488",
        tree_o="#24363A", tree_d="#2F4A48", tree_m="#3D5E55", tree_l="#4F7466", trunk="#3F3045",
        roof=["#8E5A6E", "#7D4E66", "#9C6672", "#6F4A64"], roof_l="#B07A86", wall="#FFD98A", dark_wall="#5E567C",
        door="#3F3045", shadow="#3A3858"),
}

# Sınıf haritası: 0 kara 1 konut 2 çim 3 park 4 orman 5 kamu 6 su
CLASS_KEYS = ["land", "resid", "grass", "park", "wood", "civic", "water"]

TREE = ["..o..", ".oLo.", "oLLMo", "oMMDo", ".oDo.", "..t.."]
TREE_SMALL = [".oo.", "oLMo", "oMDo", ".oo.", ".t.."]
HOUSE = [".rrr.", "rRRrr", "rrrrr", ".www.", ".wdw."]
HOUSE_FLAT = ["rrrr", "RRrr", "wwww", "wdww"]


class View:
    """Küresel Mercator pikseli → harita pikseli (build_city'nin map.jpg'siyle aynı alan)."""

    def __init__(self, city):
        w = city.gx1 - city.gx0
        h = city.gy1 - city.gy0
        if w >= h:
            self.W, self.H = LONG_SIDE, round(LONG_SIDE * h / w)
        else:
            self.W, self.H = round(LONG_SIDE * w / h), LONG_SIDE
        self.k = self.W / w
        self.ox, self.oy = city.gx0, city.gy0

    def p(self, g):
        return (g[0] - self.ox) * self.k, (g[1] - self.oy) * self.k


def classes(view, layers):
    W, H = view.W, view.H
    image = Image.new("L", (W, H), 0)
    draw = ImageDraw.Draw(image)

    def polygons(layer, predicate, value):
        for kind, parts, props in layers.get(layer, []):
            if not kind.endswith("Polygon") or not predicate(props):
                continue
            for polygon in parts:
                outer = [view.p(q) for q in polygon[0]]
                xs = [q[0] for q in outer]
                ys = [q[1] for q in outer]
                if max(xs) < 0 or min(xs) > W or max(ys) < 0 or min(ys) > H:
                    continue
                # Havuz, çeşme gibi tek piksellik su lekeleri haritayı kirletir
                if value == 6 and (max(xs) - min(xs)) * (max(ys) - min(ys)) < 30:
                    continue
                draw.polygon(outer, fill=value)
                for hole in polygon[1:]:
                    draw.polygon([view.p(q) for q in hole], fill=0)

    polygons("landuse", lambda p: p.get("class") in ("residential", "suburb", "neighbourhood"), 1)
    polygons("landcover", lambda p: p.get("class") in ("grass", "farmland", "wetland"), 2)
    polygons("landcover", lambda p: p.get("class") == "wood", 4)
    polygons("park", lambda p: True, 3)
    polygons("landuse", lambda p: p.get("class") in ("cemetery", "stadium", "pitch", "university", "school", "hospital"), 5)
    polygons("water", lambda p: True, 6)
    for kind, parts, props in layers.get("waterway", []):
        if props.get("class") in ("river", "canal") and kind.endswith("LineString"):
            for line in parts:
                draw.line([view.p(q) for q in line], fill=6, width=2 if props.get("class") == "river" else 1)
    return np.array(image)


def shifted(mask, dy, dx):
    out = np.zeros_like(mask)
    H, W = mask.shape
    out[max(dy, 0):H + min(dy, 0), max(dx, 0):W + min(dx, 0)] = mask[max(-dy, 0):H + min(-dy, 0), max(-dx, 0):W + min(-dx, 0)]
    return out


def colorize(cm, pal, rng):
    H, W = cm.shape
    img = np.zeros((H, W, 3), np.uint8)
    for i, key in enumerate(CLASS_KEYS):
        img[cm == i] = hexrgb(pal[key])
    water = cm == 6
    land = ~water
    near_water = np.zeros_like(water)
    near_land = np.zeros_like(water)
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        near_water |= shifted(water, dy, dx)
        near_land |= shifted(land, dy, dx)
    coast = land.copy()  # kıyıdan 5 piksel içeri: sığ su
    for _ in range(5):
        grown = coast.copy()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            grown |= shifted(coast, dy, dx)
        coast = grown
    img[water & ~coast] = hexrgb(pal["deep"])
    img[water & near_land] = hexrgb(pal["foam"])
    img[land & near_water] = hexrgb(pal["sand"])
    wave = hexrgb(pal["wave"])
    for _ in range(int(W * H / 900)):
        x, y = rng.randrange(2, W - 4), rng.randrange(2, H - 2)
        if water[y, x - 2:x + 3].all() and not coast[y, x]:
            img[y, x - 1:x + 2] = wave
            if water[y - 1, x - 2]:
                img[y - 1, x - 2] = wave
    return img


def roads(img, view, layers, pal):
    image = Image.fromarray(img)
    draw = ImageDraw.Draw(image)
    order = [("tertiary", "minor", 1), ("secondary", "road", 1), ("primary", "road", 1), ("trunk", "major", 1), ("motorway", "major", 2)]
    for cls, color, width in order:
        lines = [[view.p(q) for q in line] for kind, parts, props in layers.get("transportation", [])
                 if props.get("class") == cls and kind.endswith("LineString") and props.get("brunnel") != "tunnel"
                 for line in parts]
        if width == 2:
            for line in lines:
                draw.line(line, fill=hexrgb(pal["major_edge"]), width=3)
        for line in lines:
            draw.line(line, fill=hexrgb(pal[color]), width=width)
    return np.array(image)


def stamp(img, x, y, sprite, colors):
    H, W = img.shape[:2]
    for j, row in enumerate(sprite):
        for i, ch in enumerate(row):
            if ch == ".":
                continue
            yy, xx = y + j, x + i
            if 0 <= yy < H and 0 <= xx < W:
                img[yy, xx] = colors[ch]


def decorate(img, cm, pal, rng, road_mask):
    """Ağaçlar (park, orman, çim) ve evler (konut alanı); üstten alta çizilir ki öndekiler arkadakini örtsün."""
    H, W = cm.shape
    items = []
    for y in range(0, H - 6, 3):
        for x in range(0, W - 5, 3):
            jx, jy = x + rng.randrange(3), y + rng.randrange(3)
            if jy + 6 >= H or jx + 5 >= W:
                continue
            block = cm[jy:jy + 6, jx:jx + 5]
            density = 0.8 if (block == 4).all() else 0.6 if (block == 3).all() else 0.12 if (block == 2).all() \
                else 0.05 if (block == 5).all() else 0
            if density and rng.random() < density and not road_mask[jy:jy + 6, jx:jx + 5].any():
                items.append((jy, jx, "tree", rng.random()))
    for y in range(0, H - 5, 4):
        for x in range(0, W - 6, 4):
            jx, jy = x + rng.randrange(2), y + rng.randrange(2)
            if jy + 6 >= H or jx + 6 >= W:
                continue
            block = cm[jy:jy + 6, jx:jx + 6]
            density = 0.5 if (block == 1).all() else 0.3 if (block <= 1).all() else 0
            if density and not road_mask[jy:jy + 6, jx:jx + 6].any() and rng.random() < density:
                items.append((jy, jx, "house", rng.random()))
    items.sort()
    tree_colors = {"o": hexrgb(pal["tree_o"]), "L": hexrgb(pal["tree_l"]), "M": hexrgb(pal["tree_m"]),
                   "D": hexrgb(pal["tree_d"]), "t": hexrgb(pal["trunk"])}
    shadow = hexrgb(pal["shadow"])
    for y, x, kind, r in items:
        if kind == "tree":
            if y + 6 < H:
                img[y + 6, x + 1:x + 4] = shadow
            stamp(img, x, y, TREE if r < 0.7 else TREE_SMALL, tree_colors)
        else:
            roof = hexrgb(pal["roof"][int(r * 997) % len(pal["roof"])])
            lit = pal["dark_wall"] is None or (r * 31) % 1 < 0.6  # akşam: evlerin çoğunun ışığı yanık
            wall = hexrgb(pal["wall"] if lit else pal["dark_wall"])
            if y + 5 < H:
                img[y + 5, x + 1:x + 5] = shadow
            stamp(img, x, y, HOUSE if (r * 7) % 1 < 0.6 else HOUSE_FLAT,
                  {"r": roof, "R": hexrgb(pal["roof_l"]), "w": wall, "d": hexrgb(pal["door"])})
    return img


def render(view, layers, pal, seed, path):
    rng = random.Random(seed)
    cm = classes(view, layers)
    img = colorize(cm, pal, rng)
    before = img.copy()
    img = roads(img, view, layers, pal)
    road_mask = (img != before).any(axis=2)
    road_mask |= np.roll(road_mask, 1, 0) | np.roll(road_mask, 1, 1)
    img = decorate(img, cm, pal, rng, road_mask)
    # Paletli PNG (renkler birebir korunur; ~40 renk): dosya küçük, tarayıcı ve Unity RGB'ye açar
    colors, index = np.unique(img.reshape(-1, 3), axis=0, return_inverse=True)
    assert len(colors) <= 256, len(colors)
    out = Image.fromarray(index.reshape(img.shape[:2]).astype(np.uint8), "P")
    out.putpalette(colors.astype(np.uint8).flatten().tolist())
    out.save(path, optimize=True)


def fetch(template, bbox):
    for attempt in range(6):
        try:
            return bc.fetch_tiles(template, bbox)
        except Exception as e:  # ağ yarıda kesildi: inen döşemeler önbellekte, kalanı yeniden denenir
            print(f"  döşeme indirme hatası ({e.__class__.__name__}), yeniden deneniyor…")
            time.sleep(2 + attempt * 3)
    return bc.fetch_tiles(template, bbox)


def main():
    wanted = set(sys.argv[1:])
    template = bc.tile_url_template()
    for cid, name, bbox in bc.CITIES:
        if wanted and cid not in wanted:
            continue
        city = bc.City(cid, name, bbox)
        layers = bc.load_layers(city, fetch(template, bbox))
        view = View(city)
        folder = os.path.join(OUT, cid)
        os.makedirs(folder, exist_ok=True)
        seed = sum(ord(c) for c in cid)
        for key in ("day", "dusk"):
            render(view, layers, PALETTES[key], seed, os.path.join(folder, f"{key}.png"))
        size = sum(os.path.getsize(os.path.join(folder, f)) for f in os.listdir(folder)) // 1024
        print(f"{name}: {view.W}×{view.H} piksel, {size} KB")


if __name__ == "__main__":
    main()
