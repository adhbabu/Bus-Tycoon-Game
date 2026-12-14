#!/usr/bin/env python3
"""
Dünya haritasının şehirleri (yalnız dünya sunucusu): kentsel alan izleri, küçük yapı blokları ve ünlü yapıların
maketleri. Bölge haritaları (roblox/tools/build_region_data.py: kara, yollar, şehirler) hazır olmalı; bu betik onları
okur ve her bölgeye bir veri modülü daha yazar: src/server/RegionData/<Bölge>/Cities<n>.luau (base64 parçalar).
Dünya kurucusu World/WorldLandmarks.luau bu veriyi Util/WorldCities.luau ile çözüp "Cities" klasörünü kurar.

Kaynaklar (lisans: kamu malı):
  * Natural Earth 1:10m ne_10m_urban_areas (naturalearthdata.com; nvkelso/natural-earth-vector, geojson/): kentsel
    alanların çokgenleri (MODIS uydu verisinden genelleştirilmiş). Dosya Tools/.cache/naturalearth/ önbelleğine iner
    (git'e girmez).
  * Bölge verisi (RegionData/<Bölge>/Meta, Land, Graph): şehirler, 8 stud'luk arazi ızgarası ve yol ağı.
  * Simge maketleri: roblox/tools/world_landmark_designs.py, elle tasarlanmış özgün sade parça yapıları.

Kullanım:
  python3 roblox/tools/build_world_cities.py                   veriyi üretir, yazar ve geri çözüp denetler
  python3 roblox/tools/build_world_cities.py --check           yalnız yazılmış veriyi çözüp denetler
  python3 roblox/tools/build_world_cities.py --dump eski.txt.gz yeni.txt.gz
          eski bir dünya dökümüne (CI: sim-regions-world.txt.gz) bu katmanların parçalarını ekler (önizleme:
          tools/render_sim.py yeni.txt.gz klasör ...)
Gereksinim: numpy, scipy, shapely (2.x), Pillow.

=================================================================================================== YERLEŞİM
Katmanların üst yükseklikleri (dünya haritasının ortak sözleşmesi): deniz −0,6, kara 0, sınırlar 0,12, bölge kenarı
0,13, KENTSEL ALAN 0,14, şehir lekesi 0,16, BLOK ve MAKET tabanı 0,16, garaj avlusu 0,22, yollar 0,3.
  * Kentsel alan (Urban): Natural Earth çokgenleri bölgenin 8 stud'luk ızgarasına çizilir (hücrenin en az yarısı);
    yalnız bölgenin kendi karası (değer ≥ 128) ve dünyanın 16 stud'luk kaba karası (RegionLoader.coarseLand: kara
    katmanı bununla çizilir) üstünde kalır, göl hücreleri atlanır. Kapama/açma ile yumuşatılır, tek hücrelik kırıntılar
    düşer. Şehirlerin çevresinde (yarıçap 40 + 50 × ağırlık; ince izler bölgenin iz bütçesinin %80'ini aşarsa küçülür)
    8 stud'luk ince ızgara, uzakta (kasabalar, banliyöler) 16 stud'luk kaba ızgara (dört hücreden en az üçü kentsel;
    büyükten küçüğe, bütçe dolana dek). Dikdörtgenlere "önce en büyük" yöntemiyle bölünür. Kıyıda bölge ızgarası deniz
    ama dünyanın kaba karası kara olan hücreler de kullanılır (orada kara çizilir).
  * Bloklar (Blocks): her şehrin çevresinde tohumlu (şehir kimliği) parsel ızgarası: durak merkezli, şehre özgü açıyla
    dönmüş (New York, Barselona… gerçek sokak açısıyla), parsel aralığı 5,4–7,2 stud. Parseller merkeze yakınlığa göre
    dolar (kenara doğru boş parseller: meydan, bahçe); parselde tek blok, yan yana iki blok ya da (Asya, Amerika) ince
    kule. Yalnız kentsel alanın ya da şehir lekesinin içinde (izi küçük şehirde biraz dışında da). Yükseklik 1–6 stud,
    ağırlıkla ve merkeze yakınlıkla büyür. Blok sayısı ağırlıkla hızla artar (bölgenin ilk üç şehri ve başkentler
    belirgin). Herhangi bir durağın 10 stud'luk dairesi boş; 18 stud'a dek bloklar 1 stud (durak simgesi y = 1,2'nin
    altında). Yollara (WorldMap'in çizdiği şeritler: sadeleşmiş ve ham çizgi, yarım en + 0,8), garaj avlularına
    (+8 stud), maketlere ve birbirine (0,9 stud) değmez: dönmüş dikdörtgenler tam sınanır. Kasabalarda (16 stud'luk
    izler) birkaç alçak blok.
  * Maketler (Landmarks): ünlü şehirlerin yanında 6–14 stud boyunda sade parça yapılar; tercih edilen yön ve
    uzaklıktan başlayıp en yakın uygun yere (yola, durak dairesine, avluya, başka makete değmeyen, karada) konur.
Parça bütçesi: hepsi birlikte en çok 5 000 (BUDGET); bölge başına sayılar çıktıda yazar.

=================================================================================================== VERİ BİÇİMİ
Bütün sayılar küçük sonlu (little-endian). Konumlar bölgenin Meta'sındaki minX/minZ'ye göre: qx = (x − minX) · 4
(çeyrek stud, u16), hücre = (x − minX) / 8.
    u8  sürüm (1)
    u16 R; R × (u16 sütun, u16 satır, u8 en, u8 boy)            kentsel alan dikdörtgenleri, 8 stud'luk hücrelerle
    u8  P; P × (u8 r, u8 g, u8 b)                               renk paleti (bloklar kâğıt tonuna %50 çekilir:
                                                                WorldLandmarks.BLOCK_PAPER; maketler olduğu gibi)
    u16 B; B × (u16 qx, u16 qz, u8 en·8, u8 derinlik·8, u8 boy·8, u8 dönüş, u8 renk)
                                                                blok: taban ortası (y = 0,16); dönüş derece = d · 180 / 256
    u8  L; L × simge:
        u8 n, n bayt şehir kimliği (ASCII); u8 n, n bayt simge kimliği (ASCII); u8 n, n bayt Türkçe ad (UTF-8);
        u8 n, n bayt İngilizce ad; u16 qx, u16 qz (taban ortası), u16 dönüş (derece · 100), u16 K;
        K × (u8 biçim, u8 renk, i16 x, i16 y, i16 z, u16 en, u16 boy, u16 derinlik, i16 rx, i16 ry, i16 rz)
            biçim: 0 blok, 1 kama, 2 silindir (ekseni yerel X), 3 küre; +128: gölge düşürür
            konum ve boy 1/64 stud (yerel: taban ortası, y yukarı, ön cephe +Z/güney); açı derece · 100,
            dönüş = Ry(ry) · Rx(rx) · Rz(rz) (CFrame.fromEulerAnglesYXZ)
Base64 parçaları ≤ 120 000 karakter (bölge verisiyle aynı).
"""
import argparse
import base64
import collections
import gzip
import hashlib
import json
import math
import os
import re
import struct
import sys
import urllib.request

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from shapely.geometry import box, shape

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_region_data as brd  # noqa: E402
import roblox_regions as rr  # noqa: E402
import world_landmark_designs as designs  # noqa: E402

ROBLOX = brd.ROBLOX
REGION_DATA = os.path.join(ROBLOX, "src", "server", "RegionData")
NE_DIR = brd.NE_DIR
URBAN_FILE = "ne_10m_urban_areas"
CHUNK = brd.CHUNK
PREFIX = "Cities"
VERSION = 1

CELL = 8  # bölge ızgarası
COARSE = 16  # dünyanın kaba arazi ızgarası (RegionLoader.COARSE)
SS = 4  # çizimde hücre başına 4 × 4 alt piksel
URBAN_SHARE = 0.5  # hücrenin bu kesri kentselse hücre kentsel
NEAR_BASE, NEAR_PER_WEIGHT = 40.0, 50.0  # ince ızgaralı bölge: şehirden bu kadar (stud)
FAR_MIN_CELLS = 2  # uzaktaki kaba izlerin en küçüğü (16 stud'luk hücre)
FAR_SHARE = 3  # kaba hücrede en az bu kadar ince kentsel hücre (4'ten)

URBAN_TOP = 0.14
BLOCK_BASE = 0.16
STOP_CLEAR = 10.0  # durak simgesinin boş dairesi
LOW_RING = 18.0  # bu yarıçapa dek bloklar alçak (simgenin altında)
LOW_HEIGHT = 1.0
ROAD_MARGIN = 0.8  # yol şeridinin yarım eninin dışında bırakılan pay
YARD_MARGIN = 8.0
BLOCK_GAP = 0.9  # iki blok arası en az boşluk
LANDMARK_GAP = 2.0  # maketin çevresinde bloksuz pay

# Parça bütçesi (sim denetimi de 5 000'i denetler). Bölgelerin payı: Avrupa önce ve en ayrıntılı.
BUDGET = 5000
RECT_BUDGET = {"europe": 760, "eastern_europe": 220, "china": 280, "japan": 220, "america": 300}
BLOCK_BUDGET = {"europe": 1040, "eastern_europe": 330, "china": 400, "japan": 300, "america": 500}
TOWN_BLOCK_SHARE = 0.1  # blok bütçesinin kasabalara (durak dışı izler) ayrılan payı

# Bölgelerin blok renkleri (ham; oyunda Style.buildingTint ile kâğıt tonuna %60 çekilir) ve ağırlıkları
BLOCK_COLORS = {
    "europe": [("D46A4C", 30), ("C9573F", 12), ("E08A50", 10), ("6F7C8A", 18), ("F2E6CC", 20), ("A9A39A", 10)],
    "eastern_europe": [("D46A4C", 22), ("E08A50", 8), ("F2DFA0", 14), ("6F7C8A", 16), ("ECE8E0", 26), ("A9A39A", 14)],
    "china": [("E6E3DC", 30), ("A8B4C0", 22), ("8FA5B8", 18), ("E3D4B8", 18), ("4E9F9A", 6), ("C9573F", 6)],
    "japan": [("ECEAE4", 34), ("A8ADB3", 24), ("8FA5B8", 18), ("E3D4B8", 14), ("6F7C8A", 10)],
    "america": [("E3D2B4", 26), ("A0A4AA", 22), ("B9705A", 16), ("7F9BB5", 22), ("ECE8E0", 14)],
}
# Bölgenin bina karakteri: boy çarpanı, şehir ızgarasından sapma (derece), kule payı, parsel aralığı çarpanı
CHARACTER = {
    "europe": (0.72, 9.0, 0.04, 1.0),
    "eastern_europe": (0.8, 7.0, 0.08, 1.0),
    "china": (1.05, 3.0, 0.22, 1.08),
    "japan": (0.92, 4.0, 0.14, 1.0),
    "america": (1.0, 0.0, 0.2, 1.18),
}
CITY_YAW = {"new_york": 29.0, "chicago": 0.0, "barcelona": 45.0, "washington_d_c": 0.0, "toronto": 17.0}
# Bölge içinde payı ayrıca büyütülen şehirler (Amerika'nın blokları 40 şehre dağılır; Manhattan seyrek kalmasın)
CITY_BOOST = {"new_york": 2.0}

STYLE_PAPER = (0xE6, 0xE0, 0xD5)  # Style.map.building (önizleme: Style.buildingTint)
STYLE_PAPER_SHARE = 0.5  # WorldLandmarks.BLOCK_PAPER (Style.BUILDING_PAPER 0,6'dan biraz canlı)
STYLE_LAND = (0xF1, 0xEC, 0xE2)  # Style.world.land
STYLE_URBAN = (0xE4, 0xDB, 0xCB)  # Style.world.urban
URBAN_TONE = 1.0  # önizleme: World/WorldLandmarks ile aynı (kara → şehir lekesi rengi)
URBAN_DEEPEN = 0.26  # izin rengi lekeye göre bu kadar koyu (Style.world.regionEdge'e doğru)
STYLE_EDGE = (0x8F, 0x87, 0x79)


# =============================================================================== bölge verisi

class RegionInfo:
    pass


def decode_graph(data, meta):
    n, e = struct.unpack_from("<II", data, 0)
    pos = 8
    min_x, min_z = meta["minX"], meta["minZ"]
    nodes = []
    for i in range(n):
        qx, qz = struct.unpack_from("<HH", data, pos)
        nodes.append((min_x + qx / 4, min_z + qz / 4))
        pos += 4
    edges = []
    for _ in range(e):
        a, b, flag, k = struct.unpack_from("<HHBH", data, pos)
        pos += 7
        pts = []
        for i in range(k):
            qx, qz = struct.unpack_from("<HH", data, pos)
            pts.append((min_x + qx / 4, min_z + qz / 4))
            pos += 4
        edges.append((a, b, flag, pts))
    assert pos == len(data)
    return nodes, edges


def load_regions():
    regions = []
    for region in rr.REGIONS:
        folder = os.path.join(REGION_DATA, region.module)
        meta = brd.read_meta(os.path.join(folder, "Meta.luau"))
        info = RegionInfo()
        info.region = region
        info.rid = region.rid
        info.folder = folder
        info.meta = meta
        info.min_x, info.min_z = meta["minX"], meta["minZ"]
        info.cols, info.rows = int(meta["cols"]), int(meta["rows"])
        data = brd.read_chunks(folder, "Land", meta["landChunks"])
        runs = struct.unpack(f"<{len(data) // 2}H", data)
        info.land = np.repeat(np.array([r >> 8 for r in runs], np.uint8),
                              [r & 255 for r in runs]).reshape(info.rows, info.cols)
        info.nodes, info.edges = decode_graph(brd.read_chunks(folder, "Graph", meta["graphChunks"]), meta)
        info.cities = meta["cities"]
        regions.append(info)
    return regions


class Coarse:
    """Dünyanın kaba arazi ızgarası (RegionLoader.world sınırları + RegionLoader.coarseLand'in kara/deniz kararı)."""

    def __init__(self, regions):
        min_x = min(r.min_x for r in regions)
        min_z = min(r.min_z for r in regions)
        max_x = max(r.meta["maxX"] for r in regions)
        max_z = max(r.meta["maxZ"] for r in regions)
        self.min_x = math.floor(min_x / COARSE) * COARSE
        self.min_z = math.floor(min_z / COARSE) * COARSE
        self.cols = math.ceil((max_x - self.min_x) / COARSE)
        self.rows = math.ceil((max_z - self.min_z) / COARSE)
        self.land = np.zeros((self.rows, self.cols), bool)
        for r in regions:
            # kaba hücrenin 2 × 2 ince hücresinden en az ikisi karaysa (≥ 2) kara
            ox = int((r.min_x - self.min_x) // CELL)
            oz = int((r.min_z - self.min_z) // CELL)
            fine = np.zeros((self.rows * 2, self.cols * 2), np.int32)
            is_land = (r.land >= 2).astype(np.int32)
            fine[oz:oz + r.rows, ox:ox + r.cols] = is_land
            count = fine.reshape(self.rows, 2, self.cols, 2).sum(axis=(1, 3))
            self.land |= count >= 2

    def at(self, x, z):
        c = math.floor((x - self.min_x) / COARSE)
        r = math.floor((z - self.min_z) / COARSE)
        if c < 0 or r < 0 or c >= self.cols or r >= self.rows:
            return False
        return bool(self.land[r, c])


# =============================================================================== yollar (WorldMap'in çizdiği şeritler)

def worldmap_constants():
    """World/WorldMap.luau'daki şerit enleri ve sadeleştirme payları (değişirse burası da izler)."""
    path = os.path.join(ROBLOX, "src", "server", "World", "WorldMap.luau")
    text = open(path, encoding="utf-8").read()
    values = {"TRUNK_WIDTH": 5.0, "MOTORWAY_WIDTH": 3.2, "MAJOR_WIDTH": 3.2, "FERRY_WIDTH": 2.2,
              "TRUNK_TOLERANCE": 2.5, "OTHER_TOLERANCE": 5.0}
    for name in values:
        m = re.search(rf"^local {name} = ([\d.]+)", text, re.M)
        if m:
            values[name] = float(m.group(1))
    return values


class Roads:
    """Yol şeritleri: (ax, az, bx, bz, yarım en). Şerit uçları yarım enin yarısı kadar uzar (WorldMap.strip)."""

    GRID = 32.0

    def __init__(self, regions):
        c = worldmap_constants()
        self.segments = []
        for r in regions:
            for a, b, flag, pts in r.edges:
                line = [r.nodes[a]] + list(pts) + [r.nodes[b]]
                road_class = flag % 4
                trunk = (flag // 16) % 2 == 1
                if road_class == 2:
                    width = c["FERRY_WIDTH"]
                elif road_class == 1:
                    width = c["MAJOR_WIDTH"]
                else:
                    width = c["TRUNK_WIDTH"] if trunk else c["MOTORWAY_WIDTH"]
                tolerance = c["TRUNK_TOLERANCE"] if trunk else c["OTHER_TOLERANCE"]
                drawn = brd.simplify(line, tolerance)
                for poly in (drawn, line):
                    for p, q in zip(poly, poly[1:]):
                        self.add(p, q, width)
        self.index = collections.defaultdict(list)
        for i, (ax, az, bx, bz, half) in enumerate(self.segments):
            reach = half + 2
            for gx in range(int(math.floor((min(ax, bx) - reach) / self.GRID)),
                            int(math.floor((max(ax, bx) + reach) / self.GRID)) + 1):
                for gz in range(int(math.floor((min(az, bz) - reach) / self.GRID)),
                                int(math.floor((max(az, bz) + reach) / self.GRID)) + 1):
                    self.index[(gx, gz)].append(i)

    def add(self, p, q, width):
        dx, dz = q[0] - p[0], q[1] - p[1]
        length = math.hypot(dx, dz)
        if length < 0.05:
            return
        ext = width * 0.25 / length
        self.segments.append((p[0] - dx * ext, p[1] - dz * ext, q[0] + dx * ext, q[1] + dz * ext, width / 2))

    def points_clear(self, pts, x, z, radius, gap):
        """Bütün noktalar her şeridin kenarından en az gap uzakta mı (şeritler yarım en yarıçaplı kapsül)."""
        reach = radius + gap + 1
        ids = set()
        for gx in range(int(math.floor((x - reach) / self.GRID)), int(math.floor((x + reach) / self.GRID)) + 1):
            for gz in range(int(math.floor((z - reach) / self.GRID)), int(math.floor((z + reach) / self.GRID)) + 1):
                ids.update(self.index.get((gx, gz), ()))
        if not ids:
            return True
        seg = np.array([self.segments[i] for i in ids])
        ax, az, bx, bz, half = seg[:, 0], seg[:, 1], seg[:, 2], seg[:, 3], seg[:, 4]
        dx, dz = bx - ax, bz - az
        length2 = np.maximum(dx * dx + dz * dz, 1e-9)
        px, pz = pts[:, 0:1], pts[:, 1:2]
        t = np.clip(((px - ax) * dx + (pz - az) * dz) / length2, 0, 1)
        dist = np.hypot(px - (ax + t * dx), pz - (az + t * dz)) - half
        return bool(dist.min() >= gap)

    def clearance(self, x, z, reach=12.0):
        """Noktanın en yakın şerit kenarına uzaklığı (şeridin içinde negatif); reach'ten uzaksa reach."""
        best = reach
        cells = set()
        for gx in range(int(math.floor((x - reach) / self.GRID)), int(math.floor((x + reach) / self.GRID)) + 1):
            for gz in range(int(math.floor((z - reach) / self.GRID)), int(math.floor((z + reach) / self.GRID)) + 1):
                cells.add((gx, gz))
        seen = set()
        for cell in cells:
            for i in self.index.get(cell, ()):
                if i in seen:
                    continue
                seen.add(i)
                ax, az, bx, bz, half = self.segments[i]
                qx, qz = brd.closest_on_segment((x, z), (ax, az), (bx, bz))
                d = math.hypot(x - qx, z - qz) - half
                if d < best:
                    best = d
        return best


# =============================================================================== garajlar ve duraklar

def depot_yards(stops):
    """Garaj avluları (World/WorldDepots): döndürülmüş dikdörtgen (orta x, z, birim u, yarım boy, yarım en)."""
    text = open(os.path.join(ROBLOX, "src", "shared", "Util", "RegionLoader.luau"), encoding="utf-8").read()
    plot = float(re.search(r"PLOT_DISTANCE = (\d+)", text).group(1))
    yards = []
    for city, dx, dz in re.findall(r'\{ city = "(\w+)", dx = (-?\d+), dz = (-?\d+) \}', text):
        stop = stops.get(city)
        if not stop:
            continue
        length = math.hypot(float(dx), float(dz))
        ux, uz = float(dx) / length, float(dz) / length
        middle = plot + 54.0  # WorldDepots: avlunun ortası arsanın 54 stud gerisinde
        yards.append((stop["x"] + ux * middle, stop["z"] + uz * middle, ux, uz, 72.0, 26.5))
    return yards


def in_yard(yards, x, z, margin):
    for cx, cz, ux, uz, half_long, half_wide in yards:
        dx, dz = x - cx, z - cz
        along = dx * ux + dz * uz
        across = -dx * uz + dz * ux
        if abs(along) <= half_long + margin and abs(across) <= half_wide + margin:
            return True
    return False


class StopIndex:
    def __init__(self, stops):
        self.stops = list(stops.values())

    def nearest(self, x, z):
        best, best_d = None, 1e18
        for s in self.stops:
            d = math.hypot(s["x"] - x, s["z"] - z)
            if d < best_d:
                best, best_d = s, d
        return best, best_d


def urban_radius(weight):
    """World/WorldMap: şehir lekesinin yarıçapı (ağırlık 0,1 → 7, 1 → 22)."""
    return 7 + 15 * min(1.0, max(0.0, (weight - 0.1) / 0.9))


# =============================================================================== kentsel alanlar

def fetch_urban():
    os.makedirs(NE_DIR, exist_ok=True)
    path = os.path.join(NE_DIR, URBAN_FILE + ".geojson")
    if os.path.exists(path) and os.path.getsize(path) > 1000:
        return path
    print("indiriliyor:", URBAN_FILE)
    with urllib.request.urlopen(brd.NE_URL.format(URBAN_FILE), timeout=180) as response:
        data = response.read()
    with open(path + ".part", "wb") as f:
        f.write(data)
    os.replace(path + ".part", path)
    return path


def urban_share(info, features):
    """Bölgenin 8 stud'luk ızgarasında her hücrenin kentsel kesri (0..1)."""
    w, s, e, n = info.region.clip
    view = box(info.min_x, info.min_z, info.min_x + info.cols * CELL, info.min_z + info.rows * CELL)
    image = Image.new("L", (info.cols * SS, info.rows * SS), 0)
    draw = ImageDraw.Draw(image)

    def ring(coords):
        return [((x - info.min_x) / CELL * SS, (z - info.min_z) / CELL * SS) for x, z in coords]

    for f in features:
        bounds = f["_bounds"]
        if bounds[2] < w - 1 or bounds[0] > e + 1 or bounds[3] < s - 1 or bounds[1] > n + 1:
            continue
        g = brd.project_geom(shape(f["geometry"]))
        if not g.intersects(view):
            continue
        for poly in brd.iter_polys(g.intersection(view)):
            draw.polygon(ring(poly.exterior.coords), fill=1)
            for hole in poly.interiors:
                draw.polygon(ring(hole.coords), fill=0)
    fine = np.array(image, np.float32).reshape(info.rows, SS, info.cols, SS).sum(axis=(1, 3))
    return fine / (SS * SS)


def max_rectangle(mask):
    """En büyük dolu dikdörtgen (sütun, satır, en, boy): histogram yöntemi."""
    rows, cols = mask.shape
    heights = np.zeros(cols, np.int32)
    best = (0, None)
    for r in range(rows):
        heights = np.where(mask[r], heights + 1, 0)
        stack = []
        for c in range(cols + 1):
            current = int(heights[c]) if c < cols else 0
            start = c
            while stack and stack[-1][1] >= current:
                s, h = stack.pop()
                area = h * (c - s)
                if area > best[0]:
                    best = (area, (s, r - h + 1, c - s, h))
                start = s
            stack.append((start, current))
    return best[1]


def decompose(mask, limit=255):
    """Maskeyi dikdörtgenlere böler: her adımda kalanın en büyük dikdörtgeni (en ve boy ≤ limit)."""
    mask = mask.copy()
    out = []
    while mask.any():
        c, r, w, h = max_rectangle(mask)
        w, h = min(w, limit), min(h, limit)
        mask[r:r + h, c:c + w] = False
        out.append((c, r, w, h))
    return out


class Footprint:
    """Bir bölgenin kentsel izi: ince (8 stud) maske, dikdörtgenler ve hücre → şehir eşlemesi."""
    pass


def build_footprint(info, share, coarse):
    rows, cols = info.rows, info.cols
    own = info.land >= 128
    # kaba kara: ince hücrenin ortası kaba kara hücresinde mi
    xs = info.min_x + (np.arange(cols) + 0.5) * CELL
    zs = info.min_z + (np.arange(rows) + 0.5) * CELL
    cc = np.floor((xs - coarse.min_x) / COARSE).astype(int)
    cr = np.floor((zs - coarse.min_z) / COARSE).astype(int)
    valid_c = (cc >= 0) & (cc < coarse.cols)
    valid_r = (cr >= 0) & (cr < coarse.rows)
    coarse_land = np.zeros((rows, cols), bool)
    sub = coarse.land[np.clip(cr, 0, coarse.rows - 1)][:, np.clip(cc, 0, coarse.cols - 1)]
    coarse_land[:] = sub & valid_r[:, None] & valid_c[None, :]
    # kendi karası; ya da bölge ızgarasında deniz ama dünyanın kaba karası (kıyı: orada kara çizilir)
    allowed = (own | (info.land == 0)) & coarse_land
    urban = (share >= URBAN_SHARE) & allowed
    cross = ndimage.generate_binary_structure(2, 1)
    smooth = ndimage.binary_closing(urban, structure=cross) & allowed
    smooth = ndimage.binary_opening(smooth, structure=cross) | (urban & ndimage.binary_opening(urban, np.ones((2, 2))))
    smooth &= allowed

    # kaba ızgara hizası: ince hücre (sütun c) dünyanın kaba hücresinin içinde (ox = 0 ya da 1 kayma)
    ox = int((info.min_x - coarse.min_x) // CELL) % 2
    oz = int((info.min_z - coarse.min_z) // CELL) % 2
    prows, pcols = (rows + oz + 1) // 2 * 2, (cols + ox + 1) // 2 * 2
    padded = np.zeros((prows, pcols), bool)
    padded[oz:oz + rows, ox:ox + cols] = smooth
    lake = np.zeros((prows, pcols), bool)
    lake[oz:oz + rows, ox:ox + cols] = info.land == 1
    crow, ccol = prows // 2, pcols // 2
    count = padded.reshape(crow, 2, ccol, 2).sum(axis=(1, 3))
    has_lake = lake.reshape(crow, 2, ccol, 2).any(axis=(1, 3))
    # kaba hücrenin dünya ortası
    cx = info.min_x - ox * CELL + (np.arange(ccol) + 0.5) * COARSE
    cz = info.min_z - oz * CELL + (np.arange(crow) + 0.5) * COARSE
    gx, gz = np.meshgrid(cx, cz)
    # ince ızgaralı bölge: ince dikdörtgenler bütçenin %80'ini aşarsa yarıçap küçülür (sık şehirli kıyılar)
    for near_scale in (1.0, 0.85, 0.72, 0.6, 0.5):
        near = np.zeros((crow, ccol), bool)
        for city in info.cities:
            radius = (NEAR_BASE + NEAR_PER_WEIGHT * city["weight"]) * near_scale
            near |= (gx - city["x"]) ** 2 + (gz - city["z"]) ** 2 <= radius * radius
        near_fine = np.repeat(np.repeat(near, 2, 0), 2, 1)[oz:oz + rows, ox:ox + cols]
        fine = smooth & near_fine
        flabels, fn = ndimage.label(fine, structure=cross)
        fsizes = ndimage.sum(fine, flabels, range(1, fn + 1)) if fn else []
        fine = np.isin(flabels, [i + 1 for i, s in enumerate(fsizes) if s >= 2])
        fine_rects = sum(len(decompose(fine[sl])) for sl in ndimage.find_objects(ndimage.label(fine, structure=cross)[0]))
        if fine_rects <= RECT_BUDGET[info.rid] * 0.8:
            break
    coarse_cells = (count >= FAR_SHARE) & ~has_lake & ~near
    labels, n = ndimage.label(coarse_cells)
    sizes = ndimage.sum(coarse_cells, labels, range(1, n + 1)) if n else []

    rects = []  # (sütun, satır, en, boy) ince hücreyle
    for sl in ndimage.find_objects(ndimage.label(fine, structure=cross)[0]):
        for c, r, w, h in decompose(fine[sl]):
            rects.append((c + sl[1].start, r + sl[0].start, w, h, "fine", w * h))
    far = []
    for i, sl in enumerate(ndimage.find_objects(labels)):
        if sizes[i] < FAR_MIN_CELLS:
            continue
        part = []
        for c, r, w, h in decompose(labels[sl] == i + 1, limit=127):
            c0, r0 = (c + sl[1].start) * 2 - ox, (r + sl[0].start) * 2 - oz
            part.append((c0, r0, w * 2, h * 2))
        far.append((float(sizes[i]), part))
    far.sort(key=lambda item: -item[0])
    budget = RECT_BUDGET[info.rid] - len(rects)
    kept_far = []
    for size, part in far:
        if len(part) > budget:
            continue
        budget -= len(part)
        kept_far.append(part)
    mask = fine.copy()
    town = np.zeros((rows, cols), bool)
    for part in kept_far:
        for c, r, w, h in part:
            # kaba dikdörtgenin bölge dışına taşan kenarı kırpılır
            c0, r0, c1, r1 = max(0, c), max(0, r), min(cols, c + w), min(rows, r + h)
            if c1 <= c0 or r1 <= r0:
                continue
            rects.append((c0, r0, c1 - c0, r1 - r0, "coarse", (c1 - c0) * (r1 - r0)))
            mask[r0:r1, c0:c1] = True
            town[r0:r1, c0:c1] = True
    fp = Footprint()
    fp.rects = [(c, r, w, h) for c, r, w, h, _kind, _a in rects]
    fp.mask = mask
    fp.town = town
    fp.fine_count = sum(1 for item in rects if item[4] == "fine")
    fp.coarse_count = len(rects) - fp.fine_count
    fp.town_parts = kept_far
    fp.allowed = allowed
    return fp


# =============================================================================== yerleştirme yardımcıları

def rng_for(key):
    seed = int.from_bytes(hashlib.sha256(key.encode("utf-8")).digest()[:8], "little")
    return np.random.default_rng(seed)


def rect_axes(yaw):
    """Ry(yaw) ile dönmüş dikdörtgenin yerel X ve Z eksenleri (dünya x, z)."""
    c, sn = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    return (c, -sn), (sn, c)


def rect_points(x, z, w, d, yaw, step=1.0):
    """Dikdörtgenin (orta, en, derinlik, dönüş) içini ve kenarını ≤ step aralıkla örnekleyen noktalar (N × 2)."""
    (ux, uz), (vx, vz) = rect_axes(yaw)
    nx, nz = max(2, int(math.ceil(w / step)) + 1), max(2, int(math.ceil(d / step)) + 1)
    a, b = np.meshgrid(np.linspace(-w / 2, w / 2, nx), np.linspace(-d / 2, d / 2, nz))
    a, b = a.ravel(), b.ravel()
    return np.stack([x + a * ux + b * vx, z + a * uz + b * vz], axis=1)


def rect_point_distance(rect, px, pz):
    """Noktanın dönmüş dikdörtgene uzaklığı (içindeyse 0)."""
    x, z, hw, hd, (ux, uz), (vx, vz) = rect
    dx, dz = px - x, pz - z
    a, b = abs(dx * ux + dz * uz) - hw, abs(dx * vx + dz * vz) - hd
    return math.hypot(max(a, 0.0), max(b, 0.0))


def rects_apart(r1, r2, gap):
    """İki dönmüş dikdörtgen arasında en az gap boşluk var mı (ayırma ekseni sınaması, dikdörtgenler gap/2 şişer)."""
    for rect in (r1, r2):
        for ax in (rect[4], rect[5]):
            lo1, hi1 = project_rect(r1, ax, gap / 2)
            lo2, hi2 = project_rect(r2, ax, gap / 2)
            if hi1 <= lo2 or hi2 <= lo1:
                return True
    return False


def project_rect(rect, axis, grow):
    x, z, hw, hd, (ux, uz), (vx, vz) = rect
    centre = x * axis[0] + z * axis[1]
    extent = (hw + grow) * abs(ux * axis[0] + uz * axis[1]) + (hd + grow) * abs(vx * axis[0] + vz * axis[1])
    return centre - extent, centre + extent


class Occupancy:
    """Konmuş maketlerin daireleri ve blokların dönmüş dikdörtgenleri (ızgaralı)."""

    GRID = 16.0

    def __init__(self):
        self.cells = collections.defaultdict(list)

    def _cells(self, x, z, reach):
        for gx in range(int(math.floor((x - reach) / self.GRID)), int(math.floor((x + reach) / self.GRID)) + 1):
            for gz in range(int(math.floor((z - reach) / self.GRID)), int(math.floor((z + reach) / self.GRID)) + 1):
                yield (gx, gz)

    def add(self, x, z, radius):
        item = ("circle", x, z, radius)
        for cell in self._cells(x, z, radius):
            self.cells[cell].append(item)

    def add_rect(self, x, z, w, d, yaw):
        u, v = rect_axes(yaw)
        item = ("rect", (x, z, w / 2, d / 2, u, v))
        for cell in self._cells(x, z, math.hypot(w, d) / 2):
            self.cells[cell].append(item)

    def free(self, x, z, radius, gap):
        for cell in self._cells(x, z, radius + gap):
            for item in self.cells.get(cell, ()):
                if item[0] == "circle":
                    if math.hypot(item[1] - x, item[2] - z) < radius + item[3] + gap:
                        return False
                elif rect_point_distance(item[1], x, z) < radius + gap:
                    return False
        return True

    def free_rect(self, x, z, w, d, yaw, gap):
        u, v = rect_axes(yaw)
        mine = (x, z, w / 2, d / 2, u, v)
        for cell in self._cells(x, z, math.hypot(w, d) / 2 + gap):
            for item in self.cells.get(cell, ()):
                if item[0] == "circle":
                    if rect_point_distance(mine, item[1], item[2]) < item[3] + gap:
                        return False
                elif not rects_apart(mine, item[1], gap):
                    return False
        return True


class Place:
    """Bir bölgede bir noktanın kullanılabilirliği: kendi karası, kaba kara, durak daireleri, avlular, yollar."""

    def __init__(self, info, coarse, roads, yards, all_stops):
        self.info = info
        self.coarse = coarse
        self.roads = roads
        self.yards = yards
        self.stops = all_stops

    def own_land(self, x, z):
        c = int(math.floor((x - self.info.min_x) / CELL))
        r = int(math.floor((z - self.info.min_z) / CELL))
        if c < 0 or r < 0 or c >= self.info.cols or r >= self.info.rows:
            return False
        return self.info.land[r, c] >= 128 and self.coarse.at(x, z)

    def stop_distance(self, x, z):
        best = 1e18
        for s in self.stops:
            d = math.hypot(s["x"] - x, s["z"] - z)
            if d < best:
                best = d
        return best

    def ok(self, x, z, radius, road_gap=ROAD_MARGIN):
        if not self.own_land(x, z):
            return False
        if self.stop_distance(x, z) < STOP_CLEAR + radius:
            return False
        if in_yard(self.yards, x, z, YARD_MARGIN + radius):
            return False
        return self.roads.clearance(x, z, radius + road_gap + 1) >= radius + road_gap

    def ok_rect(self, x, z, w, d, yaw, road_gap=ROAD_MARGIN):
        """Dönmüş dikdörtgen blok: köşeleri ve içi karada, durak dairesinin, avluların ve yolların dışında."""
        pts = rect_points(x, z, w, d, yaw)
        corners = rect_points(x, z, w, d, yaw, step=max(w, d))
        for px, pz in corners:
            if not self.own_land(px, pz):
                return False
        for px, pz in corners:
            if in_yard(self.yards, px, pz, YARD_MARGIN):
                return False
        if self.stop_rect_distance(x, z, w, d, yaw) < STOP_CLEAR:
            return False
        return self.roads.points_clear(pts, x, z, math.hypot(w, d) / 2, road_gap)

    def stop_rect_distance(self, x, z, w, d, yaw):
        """Dikdörtgenin en yakın durağa tam uzaklığı (içindeyse 0)."""
        u, v = rect_axes(yaw)
        rect = (x, z, w / 2, d / 2, u, v)
        reach = math.hypot(w, d) / 2
        best = 1e18
        for s in self.stops:
            if abs(s["x"] - x) > best + reach or abs(s["z"] - z) > best + reach:
                continue
            best = min(best, rect_point_distance(rect, s["x"], s["z"]))
        return best


# =============================================================================== maketler

def place_landmarks(info, place, occupancy, stops_by_id, report):
    """Bölgenin şehirlerindeki maketleri yerleştirir: [(tasarım, x, z, dönüş)]."""
    out = []
    for spec in designs.LANDMARKS:
        city = stops_by_id.get(spec["city"])
        if not city or city["region"] != info.rid:
            continue
        prims = spec["build"]()
        yaw = spec.get("yaw", 0.0)
        samples, radius = footprint_samples(prims, yaw)
        bearing0 = spec.get("bearing", 135.0)
        distance0 = spec.get("distance", 26.0)
        best = None
        r_min = STOP_CLEAR + radius + 1.0
        for r in np.arange(max(r_min, distance0 - 10), distance0 + 60, 1.5):
            for k in range(0, 49):
                delta = (k + 1) // 2 * 7.5 * (1 if k % 2 else -1)
                bearing = math.radians(bearing0 + delta)
                x = city["x"] + math.sin(bearing) * r
                z = city["z"] - math.cos(bearing) * r
                cost = abs(r - distance0) + abs(delta) * 0.18
                if best and cost >= best[0]:
                    continue
                if landmark_fits(place, occupancy, x, z, samples, radius):
                    best = (cost, x, z)
            if best and best[0] < abs(r - distance0):
                break
        if not best:
            report.append(f"  uyarı: {spec['id']} için yer bulunamadı")
            continue
        _cost, x, z = best
        x, z = round(x * 4) / 4, round(z * 4) / 4
        occupancy.add(x, z, radius + LANDMARK_GAP)
        out.append((spec, prims, x, z, yaw))
        report.append(f"  {spec['id']:24} {len(prims):3} parça, şehre {math.hypot(x - city['x'], z - city['z']):5.1f} stud"
                      f" ({x:.0f}, {z:.0f})")
    return out


def footprint_samples(prims, yaw):
    """Maketin yerdeki izinin örnek noktaları (yerel, dönmüş) ve kapsayan yarıçap."""
    corners = []
    for prim in prims:
        for p in prim_corners(prim):
            corners.append(p)
    pts = np.array(corners)
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    x = pts[:, 0] * c + pts[:, 2] * s
    z = -pts[:, 0] * s + pts[:, 2] * c
    x0, x1, z0, z1 = x.min(), x.max(), z.min(), z.max()
    samples = []
    for sx in np.linspace(x0, x1, max(2, int(math.ceil((x1 - x0) / 1.0)) + 1)):
        for sz in np.linspace(z0, z1, max(2, int(math.ceil((z1 - z0) / 1.0)) + 1)):
            samples.append((float(sx), float(sz)))
    radius = max(math.hypot(a, b) for a, b in samples)
    return samples, radius


def landmark_fits(place, occupancy, x, z, samples, radius):
    if not occupancy.free(x, z, radius, LANDMARK_GAP):
        return False
    if place.stop_distance(x, z) < STOP_CLEAR + radius + 0.5:
        return False
    for sx, sz in samples:
        px, pz = x + sx, z + sz
        if not place.own_land(px, pz) or in_yard(place.yards, px, pz, YARD_MARGIN):
            return False
        if place.roads.clearance(px, pz, 4) < ROAD_MARGIN + 0.75:
            return False
    return True


def rotation(rx, ry, rz):
    """Ry · Rx · Rz (derece)."""
    a, b, c = math.radians(rx), math.radians(ry), math.radians(rz)
    Rx = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
    Ry = np.array([[math.cos(b), 0, math.sin(b)], [0, 1, 0], [-math.sin(b), 0, math.cos(b)]])
    Rz = np.array([[math.cos(c), -math.sin(c), 0], [math.sin(c), math.cos(c), 0], [0, 0, 1]])
    return Ry @ Rx @ Rz


def prim_corners(prim):
    shape_id, _color, pos, size, rot, _shadow = prim
    R = rotation(*rot)
    hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
    out = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                local = np.array([sx * hx, sy * hy, sz * hz])
                out.append(np.array(pos) + R @ local)
    return out


# =============================================================================== bloklar

def city_blocks(info, place, occupancy, footprint, city, count, palette_index, report_stats):
    """Bir şehrin blok kümesi: [(x, z, en, derinlik, boy, dönüş, renk)].

    Şehrin çevresine (durak merkezli, şehre özgü açıyla dönmüş) bir parsel ızgarası serilir; parseller merkeze
    yakınlığa (biraz da tohumlu rastgeleliğe) göre sıralanır ve sırayla doldurulur: merkez sık ve yüksek, kenarlar
    seyrek ve alçak. Bir parselde ya tek blok ya da yan yana iki blok durur; yola, durak dairesine, avluya
    değen parsel önce küçültülür, yine sığmazsa atlanır.
    """
    rid = info.rid
    rng = rng_for("blok:" + city["id"])
    weight = city["weight"]
    height_scale, jitter, tower_share, pitch_scale = CHARACTER[rid]
    reach = (18 + 62 * weight) * CITY_BOOST.get(city["id"], 1.0) ** 0.5  # daha çok blok, daha geniş alan
    blob = urban_radius(weight)
    pitch = (5.4 + 1.8 * weight) * pitch_scale  # parsel aralığı (stud)
    yaw0 = CITY_YAW.get(city["id"], float(rng.uniform(0, 90)) if rid != "america" else 0.0)
    cy, sy = math.cos(math.radians(yaw0)), math.sin(math.radians(yaw0))
    colors, weights = palette_index
    # kentsel izi küçük (ya da hiç olmayan) şehirde parseller lekenin biraz dışına da taşabilir
    c0 = int(math.floor((city["x"] - reach - info.min_x) / CELL))
    r0 = int(math.floor((city["z"] - reach - info.min_z) / CELL))
    span = int(2 * reach / CELL) + 2
    window = footprint.mask[max(0, r0):max(0, r0 + span), max(0, c0):max(0, c0 + span)]
    spill = blob if window.sum() * CELL * CELL >= 1200 else max(blob, 0.55 * reach)
    lots = []
    n = int(reach / pitch) + 1
    for i in range(-n, n):
        for j in range(-n, n):
            lx, lz = (i + 0.5) * pitch, (j + 0.5) * pitch
            r = math.hypot(lx, lz)
            if r > reach or r < STOP_CLEAR + 1.5:
                continue
            x = city["x"] + cy * lx + sy * lz
            z = city["z"] - sy * lx + cy * lz
            c = int(math.floor((x - info.min_x) / CELL))
            row = int(math.floor((z - info.min_z) / CELL))
            inside = 0 <= c < info.cols and 0 <= row < info.rows and footprint.mask[row, c]
            if not inside and r > spill:
                continue
            lots.append((r / reach + float(rng.uniform(0, 0.45)), r, x, z))
    lots.sort()
    # kenarlara doğru boş parseller (bahçe, meydan); sayı dolmazsa ikinci geçişte onlar da denenir
    first = [lot for lot in lots if rng.random() >= 0.3 * lot[1] / reach]
    second = [lot for lot in lots if lot not in first]
    out = []
    for _prio, r, x, z in first + second:
        if len(out) >= count:
            break
        fall = 1 - 0.75 * min(1.0, max(0.0, r - LOW_RING) / max(1.0, reach - LOW_RING))
        tower = r >= LOW_RING and rng.random() < tower_share * fall
        split = (not tower) and len(out) + 2 <= count and rng.random() < 0.18 + 0.22 * fall
        yaw = (yaw0 + float(rng.uniform(-jitter, jitter)) * 0.35) % 180
        pieces = []
        for shrink in (1.0, 0.8, 0.62):
            if split:
                w = pitch * float(rng.uniform(0.38, 0.44)) * shrink
                d = pitch * float(rng.uniform(0.7, 0.86)) * shrink
                off = pitch * 0.23 * shrink
                cand = [(x + cy * off, z - sy * off, w, d), (x - cy * off, z + sy * off, w, d * float(rng.uniform(0.8, 1.0)))]
            elif tower:
                w = pitch * float(rng.uniform(0.42, 0.52)) * shrink
                cand = [(x, z, w, w * float(rng.uniform(0.9, 1.1)))]
            else:
                w = pitch * float(rng.uniform(0.7, 0.88)) * shrink
                d = pitch * float(rng.uniform(0.64, 0.86)) * shrink
                cand = [(x, z, w, d)]
            if all(place.ok_rect(px, pz, w, d, yaw) and occupancy.free_rect(px, pz, w, d, yaw, BLOCK_GAP)
                   for px, pz, w, d in cand):
                pieces = cand
                break
        for px, pz, w, d in pieces:
            # herhangi bir durağa LOW_RING'den yakınsa blok alçak kalır (durak simgesinin altında)
            if place.stop_rect_distance(px, pz, w, d, yaw) < LOW_RING:
                h = LOW_HEIGHT
            else:
                top = 1 + 5 * height_scale * weight ** 1.15 * fall
                if tower:
                    top = max(top, 2.5 + 3.5 * weight * height_scale) * 1.25
                h = max(1.0, min(6.0, top * float(rng.uniform(0.55, 1.05))))
            color = int(rng.choice(colors, p=weights))
            if tower and rid in ("america", "china", "japan"):
                color = int(rng.choice(colors[-3:]))
            occupancy.add_rect(px, pz, w, d, yaw)
            out.append((px, pz, w, d, h, yaw, color))
    report_stats.append((city["id"], len(out), count))
    return out


def town_blocks(info, place, occupancy, footprint, count):
    """Durak dışındaki kasaba izlerinde birkaç alçak blok (büyük izlerden başlayarak)."""
    rng = rng_for("kasaba:" + info.rid)
    colors, weights = block_palette(info.rid)
    parts = sorted(footprint.town_parts, key=lambda part: -sum(w * h for _c, _r, w, h in part))
    out = []
    for part in parts:
        if len(out) >= count:
            break
        cells = sum(w * h for _c, _r, w, h in part)
        want = max(1, min(6, int(cells // 14)))
        got = 0
        for _ in range(want * 12):
            if got >= want or len(out) >= count:
                break
            c, r, w, h = part[int(rng.integers(len(part)))]
            x = info.min_x + (c + float(rng.uniform(0.2, w - 0.2))) * CELL
            z = info.min_z + (r + float(rng.uniform(0.2, h - 0.2))) * CELL
            bw, bd = float(rng.uniform(2.6, 4.2)), float(rng.uniform(2.4, 3.8))
            yaw = float(rng.uniform(0, 180))
            if not place.ok_rect(x, z, bw, bd, yaw) or not occupancy.free_rect(x, z, bw, bd, yaw, BLOCK_GAP):
                continue
            bh = float(rng.uniform(1.0, 1.8))
            if place.stop_rect_distance(x, z, bw, bd, yaw) < LOW_RING:
                bh = LOW_HEIGHT
            occupancy.add_rect(x, z, bw, bd, yaw)
            out.append((x, z, bw, bd, bh, yaw, int(rng.choice(colors, p=weights))))
            got += 1
    return out


def block_palette(rid):
    """Bölgenin blok renkleri: (palet sıraları, olasılıklar); palet sırası = PALETTE'teki yer."""
    entries = BLOCK_COLORS[rid]
    total = sum(w for _c, w in entries)
    return [palette_slot(c) for c, _w in entries], [w / total for _c, w in entries]


PALETTE = []  # (r, g, b): bölge veri modülü başına yeniden kurulur


def palette_slot(hex_color):
    rgb = (int(hex_color[0:2], 16), int(hex_color[2:4], 16), int(hex_color[4:6], 16))
    if rgb not in PALETTE:
        PALETTE.append(rgb)
    return PALETTE.index(rgb)


# =============================================================================== bölge kurulumu

class Built:
    pass


def build_region(info, coarse, roads, yards, all_stops, stops_by_id, features):
    PALETTE.clear()
    share = urban_share(info, features)
    fp = build_footprint(info, share, coarse)
    place = Place(info, coarse, roads, yards, all_stops)
    occupancy = Occupancy()
    report = []
    landmarks = place_landmarks(info, place, occupancy, stops_by_id, report)
    for spec, prims, _x, _z, _yaw in landmarks:
        for prim in prims:
            palette_slot(prim[1])
    palette = block_palette(info.rid)
    cities = sorted(info.cities, key=lambda c: -c["weight"])
    budget = BLOCK_BUDGET[info.rid]
    town_budget = int(budget * TOWN_BLOCK_SHARE) if fp.town_parts else 0
    # büyük şehirler belirgin: bölgenin ilk üçü ×1,6, sonraki beşi ×1,25; başkentler ×1,25; CITY_BOOST ayrıca
    raw = [(3 + 130 * c["weight"] ** 2.6 * (1.25 if c.get("capital") else 1.0)
            * (1.6 if i < 3 else 1.25 if i < 8 else 1.0) * CITY_BOOST.get(c["id"], 1.0)) for i, c in enumerate(cities)]
    scale = (budget - town_budget) / sum(raw)
    blocks, stats = [], []
    for city, want in zip(cities, raw):
        blocks += city_blocks(info, place, occupancy, fp, city, max(2, int(round(want * scale))), palette, stats)
    blocks += town_blocks(info, place, occupancy, fp, budget - len(blocks))
    b = Built()
    b.info, b.footprint, b.blocks, b.landmarks = info, fp, blocks, landmarks
    b.palette = list(PALETTE)
    b.report = report
    b.stats = stats
    return b


# =============================================================================== çıktı

def encode(b):
    info = b.info
    out = bytearray()
    out += struct.pack("<B", VERSION)
    out += struct.pack("<H", len(b.footprint.rects))
    for c, r, w, h in b.footprint.rects:
        assert 0 <= c < 65536 and 0 <= r < 65536 and 1 <= w <= 255 and 1 <= h <= 255
        out += struct.pack("<HHBB", c, r, w, h)
    out += struct.pack("<B", len(b.palette))
    for rgb in b.palette:
        out += struct.pack("<BBB", *rgb)
    out += struct.pack("<H", len(b.blocks))
    for x, z, w, d, h, yaw, color in b.blocks:
        qx, qz = round((x - info.min_x) * 4), round((z - info.min_z) * 4)
        out += struct.pack("<HHBBBBB", qx, qz, round(w * 8), round(d * 8), round(h * 8),
                           round(yaw / 180 * 256) % 256, color)
    out += struct.pack("<B", len(b.landmarks))
    for spec, prims, x, z, yaw in b.landmarks:
        for text in (spec["city"], spec["id"], spec["tr"], spec["en"]):
            raw = text.encode("utf-8")
            out += struct.pack("<B", len(raw)) + raw
        qx, qz = round((x - info.min_x) * 4), round((z - info.min_z) * 4)
        out += struct.pack("<HHHH", qx, qz, round(yaw * 100) % 36000, len(prims))
        for shape_id, color, pos, size, rot, shadow in prims:
            slot = b.palette.index(hex_rgb(color))
            out += struct.pack("<BB", shape_id + (128 if shadow else 0), slot)
            out += struct.pack("<hhh", *[round(v * 64) for v in pos])
            out += struct.pack("<HHH", *[round(v * 64) for v in size])
            out += struct.pack("<hhh", *[round(v * 100) for v in rot])
    return bytes(out)


def hex_rgb(text):
    return (int(text[0:2], 16), int(text[2:4], 16), int(text[4:6], 16))


def write_region(b, payload):
    folder = b.info.folder
    for name in os.listdir(folder):
        if re.fullmatch(PREFIX + r"\d+\.luau", name):
            os.remove(os.path.join(folder, name))
    text = base64.b64encode(payload).decode()
    count = 0
    for i in range(0, len(text), CHUNK):
        count += 1
        with open(os.path.join(folder, f"{PREFIX}{count}.luau"), "w", encoding="utf-8", newline="\n") as f:
            f.write("--!strict\n")
            f.write("-- ÜRETİLMİŞ DOSYA (roblox/tools/build_world_cities.py) — elle değiştirmeyin. Biçim: o dosyanın "
                    "başı.\n")
            f.write(f"-- {b.info.region.name_tr}: kentsel alan izleri, yapı blokları, simge maketleri. Kaynak: Natural "
                    "Earth (kamu malı, naturalearthdata.com), 1:10m kentsel alanlar.\n")
            f.write(f'return "{text[i:i + CHUNK]}"\n')
    return count


# =============================================================================== geri çözme ve denetim

def decode(payload):
    pos = 0

    def take(fmt):
        nonlocal pos
        values = struct.unpack_from(fmt, payload, pos)
        pos += struct.calcsize(fmt)
        return values

    (version,) = take("<B")
    (count,) = take("<H")
    rects = [take("<HHBB") for _ in range(count)]
    (count,) = take("<B")
    palette = [take("<BBB") for _ in range(count)]
    (count,) = take("<H")
    blocks = [take("<HHBBBBB") for _ in range(count)]
    (count,) = take("<B")
    landmarks = []
    for _ in range(count):
        texts = []
        for _k in range(4):
            (n,) = take("<B")
            texts.append(payload[pos:pos + n].decode("utf-8"))
            pos += n
        qx, qz, yaw, k = take("<HHHH")
        prims = [take("<BBhhhHHHhhh") for _ in range(k)]
        landmarks.append((texts, qx, qz, yaw, prims))
    assert pos == len(payload), "veri boyu tutmuyor"
    return {"version": version, "rects": rects, "palette": palette, "blocks": blocks, "landmarks": landmarks}


def check_outputs(regions=None):
    regions = regions or load_regions()
    ids = {c["id"] for r in regions for c in r.cities}
    total, problems = 0, []
    for info in regions:
        files = sorted(n for n in os.listdir(info.folder) if re.fullmatch(PREFIX + r"\d+\.luau", n))
        if not files:
            problems.append(f"{info.rid}: veri yok")
            continue
        payload = brd.read_chunks(info.folder, PREFIX, len(files))
        data = decode(payload)
        parts = len(data["rects"]) + len(data["blocks"]) + sum(len(lm[4]) for lm in data["landmarks"])
        total += parts
        bad = []
        if data["version"] != VERSION:
            bad.append("sürüm")
        for c, r, w, h in data["rects"]:
            if c + w > info.cols or r + h > info.rows or w < 1 or h < 1:
                bad.append(f"dikdörtgen {c},{r} {w}×{h} ızgara dışında")
                break
        for qx, qz, w, d, h, _yaw, color in data["blocks"]:
            if not (8 <= h <= 48 and w >= 8 and d >= 8 and color < len(data["palette"])):
                bad.append(f"blok {qx},{qz}: boy {h / 8}")
                break
        for texts, _qx, _qz, _yaw, prims in data["landmarks"]:
            if texts[0] not in ids:
                bad.append(f"simge {texts[1]}: şehir {texts[0]} yok")
            if not 10 <= len(prims) <= 60:
                bad.append(f"simge {texts[1]}: {len(prims)} parça")
            top = max(p[3] / 64 + p[6] / 128 for p in prims)
            if not 6 <= top <= 14.5:
                bad.append(f"simge {texts[1]}: boy {top:.1f}")
        print(f"{info.rid:15} {len(data['rects']):5} iz, {len(data['blocks']):5} blok, {len(data['landmarks']):2} maket "
              f"({sum(len(lm[4]) for lm in data['landmarks']):4} parça) = {parts:5} parça, {len(files)} modül: "
              + ("UYGUN" if not bad else "; ".join(bad[:5])))
        problems += bad
    print(f"toplam {total} parça (bütçe {BUDGET})")
    if total > BUDGET:
        problems.append("bütçe aşıldı")
    print("DENETİM: " + ("UYGUN" if not problems else f"{len(problems)} sorun"))
    return not problems


# =============================================================================== önizleme dökümü

def tint(rgb):
    return tuple(round(a + (b - a) * STYLE_PAPER_SHARE) for a, b in zip(rgb, STYLE_PAPER))


def urban_color():
    base = tuple(a + (b - a) * URBAN_TONE for a, b in zip(STYLE_LAND, STYLE_URBAN))
    return tuple(round(a + (b - a) * URBAN_DEEPEN) for a, b in zip(base, STYLE_EDGE))


def rot_text(R):
    return ",".join(f"{v:.4f}" for v in R.reshape(-1))


def part_line(group, shape_name, pos, size, R, rgb, shadow):
    color = "%02x%02x%02x" % rgb
    flags = "A" + ("S" if shadow else "")
    return (f"P|{group}|Part|{shape_name}|{pos[0]:.2f}|{pos[1]:.2f}|{pos[2]:.2f}|{size[0]:.2f}|{size[1]:.2f}|"
            f"{size[2]:.2f}|{rot_text(R)}|{color}|0.00|SmoothPlastic|{flags}")


SHAPES = {0: "Block", 1: "Wedge", 2: "Cylinder", 3: "Ball"}


def preview_lines(b):
    info = b.info
    lines = []
    urban = urban_color()
    for c, r, w, h in b.footprint.rects:
        x = info.min_x + (c + w / 2) * CELL
        z = info.min_z + (r + h / 2) * CELL
        lines.append(part_line("City/Cities", "Block", (x, URBAN_TOP - 0.05, z), (w * CELL, 0.1, h * CELL),
                               np.eye(3), urban, False))
    for x, z, w, d, h, yaw, color in b.blocks:
        R = rotation(0, yaw, 0)
        lines.append(part_line("City/Cities", "Block", (x, BLOCK_BASE + h / 2, z), (w, h, d), R,
                               tint(b.palette[color]), True))
    for spec, prims, x, z, yaw in b.landmarks:
        Ry = rotation(0, yaw, 0)
        for shape_id, color, pos, size, rot, shadow in prims:
            p = np.array([x, BLOCK_BASE, z]) + Ry @ np.array(pos)
            R = Ry @ rotation(*rot)
            lines.append(part_line("City/Cities", SHAPES[shape_id], p, size, R, hex_rgb(color), shadow))
    return lines


def merge_dump(builts, source, target):
    opener = gzip.open if source.endswith(".gz") else open
    with opener(source, "rt", encoding="utf-8") as f:
        base = [line for line in f if not line.startswith("P|City/Cities|")]
    extra = []
    for b in builts:
        extra += preview_lines(b)
    out_open = gzip.open if target.endswith(".gz") else open
    with out_open(target, "wt", encoding="utf-8") as f:
        f.writelines(base)
        f.write("\n".join(extra) + "\n")
    print(f"döküm: {len(extra)} parça eklendi → {target}")


# =============================================================================== ana akış

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="yalnız yazılmış veriyi denetle")
    parser.add_argument("--dump", nargs=2, metavar=("KAYNAK", "HEDEF"), help="önizleme dökümü (yazmaz)")
    args = parser.parse_args()
    if args.check:
        sys.exit(0 if check_outputs() else 1)
    regions = load_regions()
    coarse = Coarse(regions)
    roads = Roads(regions)
    stops_by_id = {}
    for info in regions:
        for city in info.cities:
            stops_by_id[city["id"]] = dict(city, region=info.rid)
    all_stops = list(stops_by_id.values())
    yards = depot_yards(stops_by_id)
    with open(fetch_urban(), encoding="utf-8") as f:
        features = json.load(f)["features"]
    for feature in features:
        feature["_bounds"] = shape(feature["geometry"]).bounds
    builts = []
    for info in regions:
        b = build_region(info, coarse, roads, yards, all_stops, stops_by_id, features)
        builts.append(b)
        lm_parts = sum(len(p) for _s, p, _x, _z, _y in b.landmarks)
        print(f"{info.rid}: {len(b.footprint.rects)} iz ({b.footprint.fine_count} ince, {b.footprint.coarse_count} "
              f"kaba), {len(b.blocks)} blok, {len(b.landmarks)} maket ({lm_parts} parça)")
        for line in b.report:
            print(line)
        print("  en büyükler: " + ", ".join(f"{cid} {got}" for cid, got, _want in b.stats[:5]))
        short = [f"{cid} {got}/{want}" for cid, got, want in b.stats if got < want]
        if short:
            print("  eksik blok: " + ", ".join(short))
    if args.dump:
        merge_dump(builts, args.dump[0], args.dump[1])
        return
    for b in builts:
        payload = encode(b)
        count = write_region(b, payload)
        print(f"{b.info.rid}: {len(payload)} bayt, {count} modül")
    sys.exit(0 if check_outputs(regions) else 1)


if __name__ == "__main__":
    main()
