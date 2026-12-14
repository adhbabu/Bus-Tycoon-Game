#!/usr/bin/env python3
"""
Dünya haritasının doğa ayrıntısı (yalnız dünya sunucusu; server/World/WorldDetail çizer): nehirler, göller, ormanlar,
yükselti renk kuşakları (gölgeli) ve karlı dorukların verisi. Beş bölgenin her biri için ayrı, sıkı bir veri modülü
üretir: src/server/RegionData/<Bölge>/Detail<n>.luau (base64 parçaları). Bölgenin arazi ızgarası ve dünya haritasının
kaba (16 stud) karası bölge verisinden (build_region_data.py çıktısı) okunur: ayrıntı yalnız bölgenin kendi karasının
üstüne düşer, kıyıdan denize ya da yabancı karaya taşmaz.

Kaynaklar (önbellek Tools/.cache/ altında, git'e girmez):
  * Natural Earth 1:10m (kamu malı, naturalearthdata.com; nvkelso/natural-earth-vector geojson):
      ne_10m_rivers_lake_centerlines, ne_10m_rivers_europe, ne_10m_rivers_north_america (nehirler),
      ne_10m_lakes, ne_10m_lakes_europe, ne_10m_lakes_north_america (göller)
  * OpenMapTiles vektör karoları, tiles.openfreemap.org, z7: ormanlar. "landcover" katmanı class = wood; Kuzey
      Amerika'da ayrıca "park" katmanının forest_reserve sınıfı (ulusal ormanlar) ve 50° kuzeyinde wetland (boreal
      bataklık ormanı; Kanada'da wood verisi seyrek).
      Veri © OpenStreetMap katkıcıları (ODbL), şema © OpenMapTiles.
  * Mapzen / Tilezen arazi karoları (Terrarium, s3.amazonaws.com/elevation-tiles-prod), z7: yükselti.
      Kaynakları: SRTM, GMTED2010, ETOPO1 ve öbürleri (bkz. github.com/tilezen/joerd, "Attribution").
Karolar Mercator'dur; dünya izdüşümü de Mercator olduğu için stud ile karo pikseli arasında doğrusal bağ var
(z7'de 1 stud ≈ 0,652 piksel; 8 stud'luk hücre ≈ 5,2 piksel).

Kullanım: python3 roblox/tools/build_world_detail.py [--dry] [--preview klasör] [--dump taban.txt.gz çıktı.txt.gz]
          [bölge …]          --dry: modülleri yazmaz
          python3 roblox/tools/build_world_detail.py --check     üretilmiş Detail modüllerini çözüp denetler
          --dump: CI'nin dünya dökümüne (sim-regions-world.txt.gz) bu verinin parçalarını ekler (tools/render_sim.py
          ile Roblox'a gitmeden bakmak için; parçalar WorldDetail.luau ile aynı hesapla kurulur).
Gereksinim: numpy, scipy, shapely (2.x), Pillow, mapbox-vector-tile; indirme için curl.

=================================================================================================== VERİ BİÇİMİ
Bütün sayılar küçük sonlu (little-endian). Koordinatlar stud; X doğu, Z güney. Parçalar sırayla birleştirilip base64
çözülür (Detail1, Detail2, …; ilk eksik numarada biter). Çözücü: src/shared/Util/WorldDetailCodec.luau.
  başlık : "WDT1" (4 bayt), u8 sürüm (1), u8 hücre (16), i32 minX, i32 minZ, u16 sütun, u16 satır, u32 toplam bayt
           (başlık dahil) — 22 bayt. Pencere, dünya haritasının kaba (16 stud) ızgarasının bölgeyi örten parçasıdır
           (RegionLoader.coarseLand ile aynı hizada; minX/minZ 16'nın katı).
  kümeler: u16 K, K × (u8 sınıf, u16 sütun, u16 satır, u8 en, u8 boy)        7 bayt; en, boy ≤ 120 hücre
           dikdörtgen (kaba hücre biriminde, sütun 0 batı, satır 0 kuzey): x = minX + sütun·16 … + en·16.
           sınıf: 1 yaprak döken, 2 iğne yapraklı orman (Forest, üst 0,03);
                  10 + 3·(kuşak − 1) + gölge: çıplak yükselti kuşağı 1…5 (Relief, üst 0,05);
                  30 + 3·(kuşak − 1) + gölge: ormanlı yükselti kuşağı 1…3 (Relief, üst 0,05);
                  gölge 0 gölgeli, 1 düz, 2 aydınlık (kuzeybatıya bakan yamaç);
                  50 kar (Snow, üst 0,06).
  göller : u16 T, T × (3 × (u16 qx, u16 qz))    üçgen (çeyrek stud: x = minX + qx/4); iki kama parçayla çizilir
           (Lakes, üst 0,08). Üçgenler gölün sadeleşmiş çokgeninin kısıtlı Delaunay üçgenlemesi.
  nehirler: u16 R, R × (u16 k, k × (u16 qx, u16 qz, u8 en·20))   kırık çizgi; noktanın eni (stud = değer/20) akış
           aşağı büyür (kaynağından bu yana toplanan havza uzunluğuyla). Her ardışık iki nokta bir şerit (Rivers, üst
           0,09); şeridin eni iki ucunun ortalaması.
Bütçe (beş bölge toplamı ≤ 12 000 parça; bölge başına sınır BUDGET'ta): bir küme = bir parça, bir üçgen = iki parça,
bir nehir parçası (iki nokta arası) = bir parça.
"""
import argparse
import base64
import collections
import gzip
import json
import math
import os
import re
import struct
import subprocess
import sys

import numpy as np
import shapely
from PIL import Image, ImageDraw
from scipy import ndimage
from shapely.geometry import LineString, MultiPolygon, Polygon, box, shape
from shapely.ops import unary_union

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import roblox_regions as rr  # noqa: E402
import build_region_data as brd  # noqa: E402  (izdüşüm, Meta okuyucu, geometri yardımcıları)

REPO = brd.REPO
ROBLOX = brd.ROBLOX
CACHE = os.path.join(REPO, "Tools", ".cache")
NE_DIR = os.path.join(CACHE, "naturalearth")
OMT_DIR = os.path.join(CACHE, "openmaptiles")
DEM_DIR = os.path.join(CACHE, "terrarium")
NE_URL = brd.NE_URL
NE_FILES = ["ne_10m_rivers_lake_centerlines", "ne_10m_rivers_europe", "ne_10m_rivers_north_america",
            "ne_10m_lakes", "ne_10m_lakes_europe", "ne_10m_lakes_north_america"]
OMT_TILEJSON = "https://tiles.openfreemap.org/planet"
DEM_URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
ZOOM = 7
TILE = 256
ATTRIBUTION = ("Doğa ayrıntısı: Natural Earth (kamu malı), OpenMapTiles / OpenStreetMap katkıcıları (ODbL), "
               "Mapzen arazi karoları (SRTM, GMTED2010, ETOPO1).")

CELL = rr.CELL  # 8 stud
COARSE = 16  # dünya haritasının kaba arazi ızgarası (RegionLoader.COARSE)
CHUNK = brd.CHUNK
MAX_RECT = 120  # kaba hücre: 120 × 16 = 1 920 stud < 2 048 (Roblox parça sınırı)
S = rr.STUDS_PER_RADIAN
WORLD_PX = TILE * 2 ** ZOOM  # z7'de dünyanın piksel eni
PX_PER_STUD = WORLD_PX / (2 * math.pi * S)

# Katman sınıfları
FOREST_BROAD, FOREST_CONIFER = 1, 2
RELIEF0 = 10  # 10 + 3·(kuşak − 1) + gölge: çıplak yükselti
WOODED0 = 30  # 30 + 3·(kuşak − 1) + gölge: ormanlı yükselti (kuşak 1…WOODED_BANDS)
WOODED_BANDS = 3  # 1 700 m'ye (orman sınırına) kadar
SNOW = 50
BANDS = 5

# Bölge başına parça bütçesi (toplam ≤ 12 000) ve bölgeye özgü eşikler
BUDGET = {"europe": 4950, "eastern_europe": 1900, "china": 1520, "japan": 480, "america": 3150}

REGION_DIRS = {r.rid: os.path.join(ROBLOX, "src", "server", "RegionData", r.module) for r in rr.REGIONS}


# =============================================================================== indirme

def curl(url, path):
    """Dosyayı indirir (curl; önbellekteyse dokunmaz). Başarısızlıkta None."""
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return path
    os.makedirs(os.path.dirname(path), exist_ok=True)
    for _attempt in range(4):
        done = subprocess.run(["curl", "-sSfL", "--max-time", "120", "-o", path + ".part", url], capture_output=True)
        if done.returncode == 0:
            os.replace(path + ".part", path)
            return path
        if b"404" in done.stderr or b"403" in done.stderr:
            break
    if os.path.exists(path + ".part"):
        os.remove(path + ".part")
    return None


def fetch_natural_earth():
    for name in NE_FILES:
        path = os.path.join(NE_DIR, name + ".geojson")
        if not curl(NE_URL.format(name), path):
            raise SystemExit(f"indirilemedi: {name}")


def load_ne(name):
    with open(os.path.join(NE_DIR, name + ".geojson"), encoding="utf-8") as f:
        return json.load(f)["features"]


def omt_url():
    path = os.path.join(OMT_DIR, "tilejson.json")
    if not curl(OMT_TILEJSON, path):
        raise SystemExit("OpenMapTiles TileJSON indirilemedi")
    with open(path, encoding="utf-8") as f:
        return json.load(f)["tiles"][0]


def fetch_many(jobs, label):
    """[(url, yol)] paralel indirme (8 curl); önbellekte olanlar atlanır."""
    todo = [(u, p) for u, p in jobs if not (os.path.exists(p) and os.path.getsize(p) > 0)]
    if not todo:
        return
    print(f"{label}: {len(todo)} karo indiriliyor")
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(8) as pool:
        list(pool.map(lambda job: curl(*job), todo))


# =============================================================================== bölge verisi

class Region:
    """Bölgenin Meta'sı ve 8 stud'luk arazi ızgarası (build_region_data.py çıktısından)."""

    def __init__(self, spec):
        self.spec = spec
        self.rid = spec.rid
        self.folder = REGION_DIRS[spec.rid]
        self.meta = brd.read_meta(os.path.join(self.folder, "Meta.luau"))
        m = self.meta
        self.order = int(m["order"])
        self.cols, self.rows = int(m["cols"]), int(m["rows"])
        self.min_x, self.min_z = int(m["minX"]), int(m["minZ"])
        self.max_x, self.max_z = int(m["maxX"]), int(m["maxZ"])
        assert int(m["cell"]) == CELL
        data = brd.read_chunks(self.folder, "Land", m["landChunks"])
        runs = struct.unpack(f"<{len(data) // 2}H", data)
        values = np.repeat(np.array([r >> 8 for r in runs], np.uint8), [r & 255 for r in runs])
        self.land = values.reshape(self.rows, self.cols)

    def cell_centres(self):
        xs = self.min_x + (np.arange(self.cols) + 0.5) * CELL
        zs = self.min_z + (np.arange(self.rows) + 0.5) * CELL
        return xs, zs


class WorldGrid:
    """Dünya haritasının kaba arazi ızgarası: RegionLoader.world + RegionLoader.coarseLand'in aynısı.
    Değer 0 deniz / göl, 1 bölgelere ait olmayan kara, 1 + order bölgenin karası."""

    def __init__(self, regions):
        min_x = min(r.min_x for r in regions)
        min_z = min(r.min_z for r in regions)
        max_x = max(r.max_x for r in regions)
        max_z = max(r.max_z for r in regions)
        self.min_x = math.floor(min_x / COARSE) * COARSE
        self.min_z = math.floor(min_z / COARSE) * COARSE
        self.cols = math.ceil((max_x - self.min_x) / COARSE)
        self.rows = math.ceil((max_z - self.min_z) / COARSE)
        out = np.zeros((self.rows, self.cols), np.uint8)
        scale = COARSE // CELL
        half = scale * scale / 2
        for r in regions:  # Cities.REGIONS sırası
            owned = 1 + r.order
            c0 = max(0, math.floor((r.min_x - self.min_x) / COARSE))
            r0 = max(0, math.floor((r.min_z - self.min_z) / COARSE))
            c1 = min(self.cols - 1, math.ceil((r.max_x - self.min_x) / COARSE) - 1)
            r1 = min(self.rows - 1, math.ceil((r.max_z - self.min_z) / COARSE) - 1)
            for row in range(r0, r1 + 1):
                fine_row = math.floor((self.min_z + row * COARSE - r.min_z) / CELL)
                for col in range(c0, c1 + 1):
                    fine_col = math.floor((self.min_x + col * COARSE - r.min_x) / CELL)
                    land = own = 0
                    for dr in range(scale):
                        fr = fine_row + dr
                        if 0 <= fr < r.rows:
                            for dc in range(scale):
                                fc = fine_col + dc
                                if 0 <= fc < r.cols:
                                    v = r.land[fr, fc]
                                    if v >= 2:
                                        land += 1
                                        if v >= 128:
                                            own += 1
                    if land > half or (land == half and land > 0):
                        value = owned if own * 2 >= land else 1
                        current = out[row, col]
                        if current == 0 or (current == 1 and value != 1):
                            out[row, col] = value
        self.grid = out
        self.rids = {r.order: r.rid for r in regions}

    def fine_view(self, region):
        """Bölgenin 8 stud'luk hücreleri için kaba ızgaranın değeri (dışarısı 0)."""
        xs, zs = region.cell_centres()
        cols = np.floor((xs - self.min_x) / COARSE).astype(int)
        rows = np.floor((zs - self.min_z) / COARSE).astype(int)
        inside = (cols[None, :] >= 0) & (cols[None, :] < self.cols) & (rows[:, None] >= 0) & (rows[:, None] < self.rows)
        values = np.zeros((region.rows, region.cols), np.uint8)
        cc = np.clip(cols, 0, self.cols - 1)
        rc = np.clip(rows, 0, self.rows - 1)
        values[:] = self.grid[rc[:, None], cc[None, :]]
        values[~inside] = 0
        return values




class Window:
    """Bölgenin dünya kaba ızgarasındaki penceresi (16 stud'luk hücreler; RegionLoader.coarseLand'in aralığı). Ayrıntı
    yalnız bu bölgenin kaba karasına (değer 1 + order) düşer: hücreleri dünya haritasının kara hücreleriyle çakışır."""

    def __init__(self, region, world):
        self.region = region
        self.c0 = max(0, math.floor((region.min_x - world.min_x) / COARSE))
        self.r0 = max(0, math.floor((region.min_z - world.min_z) / COARSE))
        c1 = min(world.cols - 1, math.ceil((region.max_x - world.min_x) / COARSE) - 1)
        r1 = min(world.rows - 1, math.ceil((region.max_z - world.min_z) / COARSE) - 1)
        self.cols, self.rows = c1 - self.c0 + 1, r1 - self.r0 + 1
        self.min_x = world.min_x + self.c0 * COARSE
        self.min_z = world.min_z + self.r0 * COARSE
        self.max_x = self.min_x + self.cols * COARSE
        self.max_z = self.min_z + self.rows * COARSE
        self.values = world.grid[self.r0:self.r0 + self.rows, self.c0:self.c0 + self.cols]
        self.own = self.values == 1 + region.order
        self.world = world

    def centres(self):
        xs = self.min_x + (np.arange(self.cols) + 0.5) * COARSE
        zs = self.min_z + (np.arange(self.rows) + 0.5) * COARSE
        return xs, zs

    def lonlat(self):
        xs, zs = self.centres()
        lon = np.degrees(xs / S) + rr.LON0
        y0 = math.log(math.tan(math.pi / 4 + math.radians(rr.LAT0) / 2))
        lat = np.degrees(2 * np.arctan(np.exp(-zs / S + y0)) - math.pi / 2)
        return lon, lat


# =============================================================================== karo yardımcıları

def stud_to_px(x, z):
    """Dünya stud'u → z7 dünya pikseli (Mercator: doğrusal)."""
    lon = math.degrees(x / S) + rr.LON0
    px = (lon + 180.0) / 360.0 * WORLD_PX
    y0 = math.log(math.tan(math.pi / 4 + math.radians(rr.LAT0) / 2))
    merc = -z / S + y0
    py = (1 - merc / math.pi) / 2 * WORLD_PX
    return px, py


def tile_range(x0, z0, x1, z1):
    px0, py0 = stud_to_px(x0, z0)
    px1, py1 = stud_to_px(x1, z1)
    return int(px0 // TILE), int(py0 // TILE), int(px1 // TILE), int(py1 // TILE)


class Dem:
    """Terrarium yükselti karoları (z7, gerektikçe iner ve belleğe alınır). Yükseklik = R·256 + G + B/256 − 32 768."""

    def __init__(self):
        self.tiles = {}

    def tile(self, tx, ty):
        key = (tx, ty)
        if key not in self.tiles:
            path = os.path.join(DEM_DIR, str(ZOOM), str(tx), f"{ty}.png")
            if not curl(DEM_URL.format(z=ZOOM, x=tx, y=ty), path):
                self.tiles[key] = np.zeros((TILE, TILE), np.float32)
            else:
                rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
                self.tiles[key] = np.maximum(rgb[..., 0] * 256 + rgb[..., 1] + rgb[..., 2] / 256 - 32768, 0)
        return self.tiles[key]

    def prefetch(self, x0, z0, x1, z1):
        tx0, ty0, tx1, ty1 = tile_range(x0, z0, x1, z1)
        jobs = [(DEM_URL.format(z=ZOOM, x=tx, y=ty), os.path.join(DEM_DIR, str(ZOOM), str(tx), f"{ty}.png"))
                for ty in range(ty0, ty1 + 1) for tx in range(tx0, tx1 + 1)]
        fetch_many(jobs, "yükselti")

    def mosaic(self, x0, z0, x1, z1):
        self.prefetch(x0, z0, x1, z1)
        tx0, ty0, tx1, ty1 = tile_range(x0, z0, x1, z1)
        out = np.zeros(((ty1 - ty0 + 1) * TILE, (tx1 - tx0 + 1) * TILE), np.float32)
        for ty in range(ty0, ty1 + 1):
            for tx in range(tx0, tx1 + 1):
                out[(ty - ty0) * TILE:(ty - ty0 + 1) * TILE, (tx - tx0) * TILE:(tx - tx0 + 1) * TILE] = self.tile(tx, ty)
        return out, tx0 * TILE, ty0 * TILE

    def at(self, x, z):
        px, py = stud_to_px(x, z)
        tx, ty = int(px // TILE), int(py // TILE)
        return float(self.tile(tx, ty)[min(TILE - 1, int(py - ty * TILE)), min(TILE - 1, int(px - tx * TILE))])

    def valley(self, x, z, radius=2.5):
        """Noktanın çevresindeki en alçak yükselti (nehir vadisinin tabanı)."""
        return min(self.at(x + dx * radius, z + dz * radius)
                   for dx, dz in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (0.7, 0.7), (-0.7, 0.7), (0.7, -0.7),
                                  (-0.7, -0.7)))


def cell_samples(window, mosaic, ox, oy, sub=8):
    """Her kaba hücrede sub × sub yükselti örneği (çift doğrusal): dizi (satır, sütun, sub²)."""
    x0, _ = stud_to_px(window.min_x, 0)
    x1, _ = stud_to_px(window.max_x, 0)
    fx = x0 + (np.arange(window.cols * sub) + 0.5) / (window.cols * sub) * (x1 - x0) - ox
    ys = [stud_to_px(0, window.min_z + r * COARSE)[1] for r in range(window.rows + 1)]
    fy = np.array([ys[r] + (k + 0.5) / sub * (ys[r + 1] - ys[r]) for r in range(window.rows) for k in range(sub)]) - oy
    gy, gx = np.meshgrid(fy, fx, indexing="ij")
    samples = ndimage.map_coordinates(mosaic, [gy - 0.5, gx - 0.5], order=1, mode="nearest")
    return samples.reshape(window.rows, sub, window.cols, sub).transpose(0, 2, 1, 3).reshape(window.rows, window.cols, -1)


# =============================================================================== orman (OpenMapTiles landcover)

def forest_fraction(window, url):
    """Hücre başına orman payı (0…1): z7 landcover class=wood çokgenleri (Kuzey Amerika'da ayrıca park katmanının
    forest_reserve sınıfı: ABD'nin ulusal ormanları; OSM'de ABD'nin orman örtüsü seyrek) hücre başına 8 × 8 alt
    piksele çizilir. Her karo yalnız kendi alanına çizilir (karoların taşma payı birbirini bozmasın)."""
    import mapbox_vector_tile as mvt
    tx0, ty0, tx1, ty1 = tile_range(window.min_x, window.min_z, window.max_x, window.max_z)
    jobs = [(url.format(z=ZOOM, x=tx, y=ty), os.path.join(OMT_DIR, str(ZOOM), str(tx), f"{ty}.pbf"))
            for ty in range(ty0, ty1 + 1) for tx in range(tx0, tx1 + 1)]
    fetch_many(jobs, f"{window.region.rid} orman")
    sub = 8
    width, height = window.cols * sub, window.rows * sub
    out = np.zeros((height, width), np.uint8)
    boreal = np.zeros((height, width), np.uint8)  # kuzeyde ağaçlı bataklık (Kanada'nın tayga turbalığı)
    ox, oy = stud_to_px(window.min_x, window.min_z)
    scale = sub / COARSE / PX_PER_STUD  # alt piksel / dünya pikseli
    parks = SETTINGS[window.region.rid].get("forest_parks", ())
    for ty in range(ty0, ty1 + 1):
        for tx in range(tx0, tx1 + 1):
            path = os.path.join(OMT_DIR, str(ZOOM), str(tx), f"{ty}.pbf")
            if not os.path.exists(path):
                continue
            # karonun kendi alanı (alt piksel)
            x0 = max(0, int(math.floor((tx * TILE - ox) * scale)))
            x1 = min(width, int(math.ceil(((tx + 1) * TILE - ox) * scale)))
            y0 = max(0, int(math.floor((ty * TILE - oy) * scale)))
            y1 = min(height, int(math.ceil(((ty + 1) * TILE - oy) * scale)))
            if x1 <= x0 or y1 <= y0:
                continue
            with open(path, "rb") as f:
                data = f.read()
            if data[:2] == b"\x1f\x8b":
                data = gzip.decompress(data)
            tile = mvt.decode(data)
            images = {"forest": Image.new("L", (x1 - x0, y1 - y0), 0), "boreal": Image.new("L", (x1 - x0, y1 - y0), 0)}
            sources = [("landcover", ("wood",), "forest"), ("park", parks, "forest")]
            if "boreal_wetland" in SETTINGS[window.region.rid]:
                sources.append(("landcover", ("wetland",), "boreal"))
            for layer_name, wanted, target in sources:
                image = images[target]
                layer = tile.get(layer_name)
                if not layer or not wanted:
                    continue
                extent = layer["extent"]

                def ring(coords):
                    return [((tx * TILE + x / extent * TILE - ox) * scale - x0,
                             (ty * TILE + (extent - y) / extent * TILE - oy) * scale - y0) for x, y in coords]

                for feature in layer["features"]:
                    if feature["properties"].get("class") not in wanted:
                        continue
                    geom = feature["geometry"]
                    if geom["type"] not in ("Polygon", "MultiPolygon"):
                        continue
                    polys = geom["coordinates"] if geom["type"] == "MultiPolygon" else [geom["coordinates"]]
                    for poly in polys:
                        mask = Image.new("L", image.size, 0)
                        mask_draw = ImageDraw.Draw(mask)
                        if len(poly[0]) >= 3:
                            mask_draw.polygon(ring(poly[0]), fill=255)
                        for hole in poly[1:]:
                            if len(hole) >= 3:
                                mask_draw.polygon(ring(hole), fill=0)
                        image.paste(255, mask=mask)
            out[y0:y1, x0:x1] = np.maximum(out[y0:y1, x0:x1], np.asarray(images["forest"]))
            boreal[y0:y1, x0:x1] = np.maximum(boreal[y0:y1, x0:x1], np.asarray(images["boreal"]))
    if "boreal_wetland" in SETTINGS[window.region.rid]:
        _, lat = window.lonlat()
        north = np.repeat(lat >= SETTINGS[window.region.rid]["boreal_wetland"], sub)[:, None]
        out = np.where(north, np.maximum(out, boreal), out)
    fine = out.astype(np.float32) / 255.0
    return fine.reshape(window.rows, sub, window.cols, sub).mean(axis=(1, 3))


# =============================================================================== sınıflandırma

# Bölgeye özgü ayarlar. bands: (alt sınır m, renk kuşağı 1…5) — hücre ortalaması bu sınırın üstündeyse o kuşak; büyük
# ve dağlık bölgelerde (Kuzey Amerika, Çin) kuşaklar daha seyrek (parça bütçesi; renkler yine aynı yükseltiyi anlatır).
# snow: hücrenin üst %85'lik yükseltisi bundan büyükse kar (m). conifer_lat: kuzeyi iğne yapraklı orman. sigma: yükselti
# ve orman payının yumuşatılması (hücre); mode: çoğunluk süzgeci; speck: bundan küçük öbekler komşusuna katılır.
EUROPE_BANDS = [(500, 1), (800, 2), (1200, 3), (1700, 4), (2300, 5)]
SETTINGS = {
    "europe": {"bands": EUROPE_BANDS, "snow": 2850, "conifer_lat": 57.5, "sigma": 1.0, "mode": 5, "speck": 5},
    "eastern_europe": {"bands": EUROPE_BANDS, "snow": 2150, "conifer_lat": 57.0, "sigma": 1.0, "mode": 5, "speck": 5},
    "china": {"bands": [(800, 1), (1500, 3), (2600, 4), (4000, 5)], "snow": 4300, "conifer_lat": 44.5,
              "sigma": 1.5, "mode": 5, "speck": 8},
    "japan": {"bands": EUROPE_BANDS, "snow": 2250, "conifer_lat": 41.6, "sigma": 1.0, "mode": 5, "speck": 5},
    "america": {"bands": [(1000, 2), (2000, 4), (3000, 5)], "snow": 3400, "conifer_lat": 46.5,
                "conifer_west": -100.0, "sigma": 1.5, "mode": 5, "speck": 8, "forest_parks": ("forest_reserve",),
                "boreal_wetland": 50.0},
}
SHADE_DARK, SHADE_FLAT, SHADE_LIGHT = 0, 1, 2
FOREST_SHARE = 0.42  # yumuşatılmış orman payı bundan büyükse orman
CONIFER_HEIGHT = 900  # bu yükseltinin üstündeki orman iğne yapraklı
EXAGGERATION = 8.0  # gölgede yükseklik abartısı
# Ayrıntı basamakları: bölgenin küme sayısı hedefini (RECT_TARGET) aşarsa bir sonraki basamak denenir.
# (gölgelenen en düşük kuşak, dağ sayılan yerel yükselti farkı m, aydınlık/gölgeli eşiği, gölge öbeği en az hücre,
#  kuşak öbeği çarpanı, ormanlı yamaçlar); gölgelenen kuşak 9 ise gölge yok.
LADDER = [(2, 260, 0.045, 3, 1, True), (2, 350, 0.055, 4, 1, True), (3, 400, 0.06, 5, 1, True),
          (3, 500, 0.07, 6, 1, True), (4, 600, 0.08, 8, 1, True), (3, 450, 0.065, 6, 2, True),
          (4, 600, 0.08, 8, 2, True), (9, 0, 0, 0, 2, True), (9, 0, 0, 0, 3, True), (4, 600, 0.08, 8, 2, False),
          (9, 0, 0, 0, 3, False), (9, 0, 0, 0, 5, False)]
RECT_TARGET = {"europe": 2300, "eastern_europe": 1250, "china": 1200, "japan": 420, "america": 2300}
LAKE_BUDGET = {"europe": 1050, "eastern_europe": 280, "china": 160, "japan": 110, "america": 330}


def mode_filter(classes, mask, size=3):
    """Maske içinde çoğunluk süzgeci (en sık sınıf); maske dışı 0."""
    best = np.full(classes.shape, -1.0, np.float32)
    out = classes.copy()
    for value in np.unique(classes[mask]):
        count = ndimage.uniform_filter((classes == value).astype(np.float32), size, mode="constant")
        better = count > best + 1e-6
        out[better] = value
        best[better] = count[better]
    out[~mask] = 0
    return out


def drop_specks(classes, mask, min_size):
    """min_size hücreden küçük öbekleri komşularının en sık sınıfına katar (sınıf 0 da öbek sayılır)."""
    out = classes.copy()
    for _ in range(3):
        changed = False
        for value in np.unique(out[mask]):
            labels, count = ndimage.label((out == value) & mask)
            if not count:
                continue
            sizes = ndimage.sum(np.ones_like(labels), labels, index=np.arange(1, count + 1))
            for index in np.nonzero(sizes < min_size)[0]:
                blob = labels == index + 1
                ring = ndimage.binary_dilation(blob) & ~blob & mask
                around = out[ring]
                if around.size:
                    values, counts = np.unique(around, return_counts=True)
                    out[blob] = values[np.argmax(counts)]
                    changed = True
        if not changed:
            break
    out[~mask] = 0
    return out


class Classes:
    """Bir bölgenin kaba hücre sınıfları: orman (0 yok, 1 yaprak döken, 2 iğne yapraklı), yükselti (0 ya da
    10 + 3·(kuşak − 1) + gölge), kar (bool)."""

    def __init__(self, window, samples, forest_share, level=0):
        setting = SETTINGS[window.region.rid]
        shade_band, mountain_relief, shade_step, shade_speck, speck_scale, wooded_slopes = LADDER[level]
        self.level = level
        sigma, mode, speck = setting["sigma"], setting["mode"], setting["speck"] * speck_scale
        own = window.own
        mean = samples.mean(axis=2)
        high = np.percentile(samples, 85, axis=2)
        self.mean = mean
        # kuşaklar: yumuşatılmış ortalamadan; kıyıdaki deniz hücreleri ortalamayı düşürmesin diye yalnız kara
        weight = np.maximum(ndimage.gaussian_filter(own.astype(np.float32), sigma), 1e-3)
        smooth = ndimage.gaussian_filter(np.where(own, mean, 0), sigma) / weight
        band = np.zeros(own.shape, np.int32)
        for limit, colour in setting["bands"]:
            band[smooth >= limit] = colour
        band[~own] = 0
        band = drop_specks(mode_filter(band, own, mode), own, speck)
        # gölge: kuzeybatıdan 45° ışık; yalnız dağlık hücrelerde (kuşak ≥ 2 ve yerel yükselti farkı büyük)
        relief = ndimage.maximum_filter(mean, 3) - ndimage.minimum_filter(mean, 3)
        mountain = own & (band >= shade_band) & (ndimage.gaussian_filter(relief, 0.8) >= mountain_relief)
        lon, lat = window.lonlat()
        metres = COARSE * 6371000.0 / S * np.cos(np.radians(lat))[:, None]  # hücrenin gerçek eni (m)
        surface = ndimage.gaussian_filter(np.where(own, mean, smooth), 0.8)
        gz, gx = np.gradient(surface)
        nx, nz = -EXAGGERATION * gx / metres, -EXAGGERATION * gz / metres
        flat = math.sqrt(0.5)
        lit = (-0.5 * nx - 0.5 * nz + flat) / np.sqrt(nx * nx + nz * nz + 1)  # ışık (x doğu, z güney, y): (−½, −½, √½)
        shade = np.full(band.shape, SHADE_FLAT, np.int32)
        shade[lit > flat + shade_step] = SHADE_LIGHT
        shade[lit < flat - shade_step] = SHADE_DARK
        if mountain.any():
            shade = np.where(mountain, mode_filter(shade + 1, mountain, 3) - 1, SHADE_FLAT)
            shade = np.where(mountain, drop_specks(shade + 1, mountain, shade_speck) - 1, SHADE_FLAT)
        else:
            shade[:] = SHADE_FLAT
        self.band = band
        self.shade = shade
        self.relief_base = np.where(band > 0, RELIEF0 + 3 * (band - 1) + shade, 0).astype(np.int32)
        # kar: üst dilim eşiğin üstünde, en az 2 hücrelik öbekler
        snow = own & (ndimage.gaussian_filter(high, 0.5) >= setting["snow"]) & (band >= 3)
        labels, count = ndimage.label(snow)
        if count:
            sizes = ndimage.sum(np.ones_like(labels), labels, index=np.arange(1, count + 1))
            snow &= np.isin(labels, 1 + np.nonzero(sizes >= 2)[0])
        self.snow = snow
        # orman: yumuşatılmış pay eşiğin üstünde; iğne yapraklı kuzeyde, yüksekte (ve Kuzey Amerika'nın batısında)
        share = ndimage.gaussian_filter(np.where(own, forest_share, 0), sigma) / weight
        forest = own & (share >= FOREST_SHARE)
        conifer = (lat[:, None] >= setting["conifer_lat"]) | (mean >= CONIFER_HEIGHT)
        if "conifer_west" in setting:
            conifer |= (lon[None, :] <= setting["conifer_west"]) & (mean >= 300)
        kind = drop_specks(mode_filter(forest.astype(np.int32), own, mode), own, speck)
        # tür öbek öbek: her orman öbeği çoğunluğuna göre iğne ya da yaprak (düz enlem çizgisi oluşmasın)
        labels, count = ndimage.label(kind > 0)
        if count:
            votes = ndimage.mean(conifer.astype(np.float32), labels, index=np.arange(1, count + 1))
            table = np.concatenate([[0], np.where(np.asarray(votes) >= 0.5, FOREST_CONIFER, FOREST_BROAD)])
            kind = table[labels].astype(np.int32)
        self.forest = kind
        # ormanlı yamaçlar: alçak kuşaklarda orman yükselti renginin yeşilimsi türüyle görünür
        wooded = (kind > 0) & (band >= 1) & (band <= WOODED_BANDS) & wooded_slopes
        self.relief = np.where(wooded, self.relief_base - RELIEF0 + WOODED0, self.relief_base).astype(np.int32)


# =============================================================================== dikdörtgenler

def cover(must, allowed, max_size):
    """İki yönde de dener (satır satır ve sütun sütun), azını döndürür."""
    rows = cover_rows(must, allowed, max_size)
    cols = [(r, c, h, w) for c, r, w, h in cover_rows(must.T, allowed.T, max_size)]
    return rows if len(rows) <= len(cols) else cols


def cover_rows(must, allowed, max_size):
    """must hücrelerini (bool) yalnız allowed hücrelerini kullanan dikdörtgenlerle örter (must ⊆ allowed). Açgözlü:
    satır satır, ilk örtülmemiş hücreden sağa olabildiğince, sonra aşağı. Dikdörtgenler aynı sınıfta üst üste
    binebilir; allowed'ın must dışındaki hücreleri üst katmanın örttüğü yerlerdir (görünmez)."""
    rows, cols = must.shape
    covered = np.zeros_like(must)
    rects = []
    for row, col in zip(*np.nonzero(must)):
        if covered[row, col]:
            continue
        width = 1
        while col + width < cols and width < max_size and allowed[row, col + width]:
            width += 1
        need = must[row, col:col + width] & ~covered[row, col:col + width]
        width = int(np.nonzero(need)[0][-1]) + 1
        height = 1
        while row + height < rows and height < max_size and allowed[row + height, col:col + width].all():
            height += 1
        block = must[row:row + height, col:col + width] & ~covered[row:row + height, col:col + width]
        height = int(np.nonzero(block.any(axis=1))[0][-1]) + 1
        covered[row:row + height, col:col + width] |= must[row:row + height, col:col + width]
        rects.append((int(col), int(row), int(width), int(height)))
    return rects


def layer_rects(classes, window):
    """[(sınıf, sütun, satır, en, boy)]: kar, yükselti, orman (alttaki katman üsttekilerin altına uzayabilir)."""
    own = window.own
    out = []
    snow = classes.snow
    out += [(SNOW,) + r for r in cover(snow, snow, MAX_RECT)]
    relief = classes.relief
    for value in np.unique(relief[relief > 0]):
        must = (relief == value) & ~snow
        if must.any():
            out += [(int(value),) + r for r in cover(must, must | snow, MAX_RECT)]
    above = (relief > 0) | snow
    for value in (FOREST_BROAD, FOREST_CONIFER):
        must = (classes.forest == value) & ~above
        if must.any():
            out += [(value,) + r for r in cover(must, (must | above) & own, MAX_RECT)]
    return out


# =============================================================================== göller

LAKE_FILES = ["ne_10m_lakes", "ne_10m_lakes_europe", "ne_10m_lakes_north_america"]
LAKE_MIN_AREA = 40.0  # stud² (~13 km²): daha küçük göl çizilmez


def lonlat_bounds(window, pad):
    lon0 = math.degrees(window.min_x / S) + rr.LON0
    lon1 = math.degrees(window.max_x / S) + rr.LON0
    _, lat1 = brd.unproject(0, window.min_z)
    _, lat0 = brd.unproject(0, window.max_z)
    return lon0 - pad, lat0 - pad, lon1 + pad, lat1 + pad


def load_lakes(windows):
    """Bütün göl dosyalarının birleşimi (dünya izdüşümünde), bölge pencerelerine değenler: [(çokgen, önem)].
    Önem, birleşen kaynak göllerin en küçük scalerank'idir (Natural Earth: küçük = küçük ölçekli haritada da
    çizilen, yani tanınmış göl; ek dosyalarda 10–12)."""
    boxes = [lonlat_bounds(w, 1.0) for w in windows]
    polys, ranks = [], []
    for name in LAKE_FILES:
        for f in load_ne(name):
            if f["geometry"] is None:
                continue
            g = shape(f["geometry"])
            if not brd.touches(g.bounds, boxes):
                continue
            polys.append(brd.project_geom(g.buffer(0)))
            rank = f["properties"].get("scalerank")
            ranks.append(12 if rank is None else int(rank))
    tree = shapely.STRtree(polys)
    out = []
    for merged in brd.iter_polys(unary_union(polys)):
        hits = tree.query(merged, predicate="intersects")
        out.append((merged, min((ranks[i] for i in hits), default=12)))
    return out


FAMOUS_RANK = 7  # Natural Earth scalerank ≤ 7: 1:10m'den küçük ölçeklerde de çizilen göller
FAMOUS_GAIN = 300.0  # stud²: kaba ızgarada zaten görünmeyen alan en az bu kadarsa


CITY_REACH = 220.0  # stud: oyuncunun yakından baktığı şehirlerin çevresi


def city_weight(geom, cities):
    """Oyundaki bir şehre yakın göller (Como–Milano, Zürih, Cenevre…) öne geçer: 1 (uzak) … 2.5 (dibinde)."""
    if not len(cities):
        return 1.0
    d = shapely.distance(geom, shapely.points(cities)).min()
    return 1.0 + 1.5 * math.exp(-(d / CITY_REACH) ** 2)


def lake_weight(rank):
    """Tanınmış göller öne geçer (Como, Garda, Cenevre…); İskandinavya'nın sayısız küçük gölü bütçeyi yemez."""
    return float(np.clip(1.4 ** (8 - rank), 0.4, 2.0))


def owner_of(polygon, world, reach=20.0):
    """Gölün çevresindeki (reach stud'luk halka) kaba karanın en sık sahibi: bölgenin order'ı ya da 0."""
    ring = polygon.buffer(reach).difference(polygon)
    x0, z0, x1, z1 = ring.bounds
    c0 = max(0, int((x0 - world.min_x) // COARSE))
    c1 = min(world.cols - 1, int((x1 - world.min_x) // COARSE))
    r0 = max(0, int((z0 - world.min_z) // COARSE))
    r1 = min(world.rows - 1, int((z1 - world.min_z) // COARSE))
    if c1 < c0 or r1 < r0:
        return 0
    xs = world.min_x + (np.arange(c0, c1 + 1) + 0.5) * COARSE
    zs = world.min_z + (np.arange(r0, r1 + 1) + 0.5) * COARSE
    gx, gz = np.meshgrid(xs, zs)
    inside = shapely.contains_xy(ring, gx, gz)
    values = world.grid[r0:r1 + 1, c0:c1 + 1][inside]
    values = values[values >= 2]
    if values.size == 0:
        return 0
    counts = np.bincount(values)
    foreign = int(np.sum(world.grid[r0:r1 + 1, c0:c1 + 1][inside] == 1))
    best = int(np.argmax(counts))
    return best - 1 if counts[best] >= foreign else 0


def triangulate(polygon):
    """Kısıtlı Delaunay üçgenleri [(a, b, c)]: yalnız çokgenin içindekiler."""
    tris = []
    for tri in shapely.constrained_delaunay_triangles(polygon).geoms:
        coords = list(tri.exterior.coords)[:3]
        if Polygon(coords).area > 1e-4:
            tris.append(tuple((float(x), float(z)) for x, z in coords))
    return tris


def hole_cells(window):
    """Pencerede kaba ızgarada su (0) olan ama denize değil göle ait hücreler: bölgenin 8 stud'luk ızgarasında
    çoğunluğu göl (1). Dünya haritasında bu hücrelerden deniz levhası görünür (göl rengi denizle aynı)."""
    region = window.region
    holes = np.zeros((window.rows, window.cols), bool)
    for row in range(window.rows):
        fine_row = int(math.floor((window.min_z + row * COARSE - region.min_z) / CELL))
        for col in range(window.cols):
            if window.values[row, col] != 0:
                continue
            fine_col = int(math.floor((window.min_x + col * COARSE - region.min_x) / CELL))
            block = region.land[max(0, fine_row):max(0, fine_row + 2), max(0, fine_col):max(0, fine_col + 2)]
            if block.size and np.sum(block == 1) > np.sum(block == 0):
                holes[row, col] = True
    return holes


def select_lakes(lakes, window, world, budget):
    """Bölgenin gölleri: [(çokgen, üçgenler)], görünürlük kazancı / parça sırasıyla, parça bütçesi içinde. Her göl sadeleşir (büyük gölde
    daha kaba) ve bölgenin sınırlarına kırpılır; küçük adalar atılır."""
    region = window.region
    bounds = box(region.min_x, region.min_z, region.max_x, region.max_z)
    frame = box(window.min_x, window.min_z, window.max_x, window.max_z).intersection(bounds)
    holes = hole_cells(window)
    hole_geom = unary_union([box(window.min_x + c * COARSE, window.min_z + r * COARSE,
                                 window.min_x + (c + 1) * COARSE, window.min_z + (r + 1) * COARSE)
                             for r, c in zip(*np.nonzero(holes))]) if holes.any() else Polygon()
    cities = np.array([(c["x"], c["z"]) for c in region.meta["cities"]], float).reshape(-1, 2)
    chosen = []
    for lake, rank in lakes:
        if lake.area < LAKE_MIN_AREA or not lake.intersects(frame):
            continue
        if owner_of(lake, world) != region.order:
            continue
        tolerance = min(8.0, max(0.8, math.sqrt(lake.area) / 18, (math.sqrt(lake.area) - 60) / 12))
        clipped = lake.intersection(frame)
        for poly in brd.iter_polys(clipped):
            poly = poly.simplify(tolerance, preserve_topology=True)
            if poly.is_empty or poly.area < LAKE_MIN_AREA * 0.5:
                continue
            keep = [h for h in poly.interiors if Polygon(h).area >= 30]
            poly = Polygon(poly.exterior, keep).buffer(0)
            for part in brd.iter_polys(poly):
                tris = triangulate(part)
                if not tris:
                    continue
                # dünya haritasında zaten görünen kısım (kaba ızgaranın göl delikleri) çıkarılınca kalan alan: değer
                gain = part.area - part.intersection(hole_geom).area
                # dev göllerin kazancı çoğunlukla kıyı düzeltmesidir: 500 stud²'nin üstü az sayılır
                value = min(gain, 500.0) + 0.2 * max(0.0, gain - 500.0)
                near = city_weight(part, cities)
                # öncelik: 0 bir oyun şehrinin dibindeki, kaba ızgarada pek görünmeyen göl; 1 tanınmış göl; 2 öteki
                tier = 2
                if gain >= FAMOUS_GAIN:
                    tier = 0 if near >= 2.0 and gain >= 0.2 * part.area else 1 if rank <= FAMOUS_RANK else 2
                score = value * lake_weight(rank) * near / math.sqrt(2 * len(tris))
                chosen.append((tier, -score, part, tris))
    # öncelik sırasıyla (kendi aralarında değer/parça sırasıyla), bütçe dolana dek
    chosen.sort(key=lambda item: item[:2])
    out, parts = [], 0
    for _tier, _value, part, tris in chosen:
        if parts + 2 * len(tris) > budget:
            continue
        out.append((part, tris))
        parts += 2 * len(tris)
    return out


# =============================================================================== nehirler

RIVER_FILES = ["ne_10m_rivers_lake_centerlines", "ne_10m_rivers_europe", "ne_10m_rivers_north_america"]
JOIN = 1.2  # stud: bir kolun ağzı başka bir nehre bu kadar yakınsa ona katılır
WIDTH_MIN, WIDTH_MAX = 0.9, 4.0
# Douglas–Peucker (stud); geniş bölgeler uzaktan bakılır, nehirleri daha kaba (bütçe daha çok nehre yetsin)
RIVER_TOLERANCE = {"europe": 1.2, "eastern_europe": 1.6, "china": 2.4, "japan": 1.2, "america": 3.0}


def river_width(acc):
    """Kaynaktan bu yana toplanan havza uzunluğu (stud) → şerit eni (stud): akış aşağı büyür."""
    return float(np.clip(0.75 + 0.42 * np.log2(1 + acc / 110.0), WIDTH_MIN, WIDTH_MAX))


class Piece:
    def __init__(self, points, rank, name):
        self.points = np.asarray(points, float)
        self.rank = rank
        self.name = name
        self.line = LineString(self.points)
        self.length = self.line.length
        self.joins = []  # (s, kol)
        self.split_from = None  # (nehir, s): çatallanma (Ren deltası gibi)
        self.total = None


def load_rivers(windows, dem):
    """Nehir parçaları (dünya izdüşümünde), akış yönünde (kaynaktan ağza): yön yükseltiden (vadi tabanı), eşitse
    Natural Earth'ün sırası."""
    boxes = [lonlat_bounds(w, 2.0) for w in windows]
    pieces = []
    for name in RIVER_FILES:
        for f in load_ne(name):
            if f["geometry"] is None:
                continue
            p = f["properties"]
            if "Canal" in (p.get("featurecla") or ""):
                continue
            g = shape(f["geometry"])
            if not brd.touches(g.bounds, boxes):
                continue
            for line in brd.iter_lines(g):
                coords = np.asarray(line.coords)[:, :2]
                if len(coords) < 2:
                    continue
                pts = brd.project_xy(coords)
                pts = np.array(brd.simplify([tuple(q) for q in pts], 0.25))
                if len(pts) < 2 or LineString(pts).length < 1.0:
                    continue
                pieces.append(Piece(pts, float(p.get("scalerank") or 10), p.get("name") or ""))
    for piece in pieces:
        a, b = piece.points[0], piece.points[-1]
        ha, hb = dem.valley(a[0], a[1]), dem.valley(b[0], b[1])
        if ha < hb - 3:
            piece.points = piece.points[::-1].copy()
            piece.line = LineString(piece.points)
    return pieces


def build_network(pieces):
    """Kolların ağızlarını nehirlere bağlar, havza uzunluğunu toplar (Piece.total, Piece.acc)."""
    tree = shapely.STRtree([p.line for p in pieces])
    for i, piece in enumerate(pieces):
        mouth = shapely.Point(piece.points[-1])
        best, best_d = None, JOIN
        for j in tree.query(mouth.buffer(JOIN)):
            if j == i:
                continue
            d = pieces[j].line.distance(mouth)
            if d < best_d:
                best, best_d = j, d
        if best is not None:
            pieces[best].joins.append((pieces[best].line.project(mouth), i))
    for i, piece in enumerate(pieces):
        source = shapely.Point(piece.points[0])
        fed = any(np.hypot(*(pieces[j].points[-1] - piece.points[0])) < JOIN for _, j in piece.joins)
        if fed:
            continue
        for j in tree.query(source.buffer(JOIN)):
            if j != i and pieces[j].line.distance(source) < JOIN * 0.5:
                s = pieces[j].line.project(source)
                if 1.0 < s < pieces[j].length - 1.0:
                    piece.split_from = (j, s)
                    break
    state = {}

    def acc_at(index, s):
        piece = pieces[index]
        base = inflow(index)
        return base + s + sum(total(j) for sj, j in piece.joins if sj <= s)

    def inflow(index):
        piece = pieces[index]
        if piece.split_from is None:
            return 0.0
        j, s = piece.split_from
        if state.get(j) == "busy":
            return 0.0
        return 0.5 * acc_at(j, s)

    def total(index):
        if state.get(index) == "done":
            return pieces[index].total
        if state.get(index) == "busy":
            return 0.0  # döngü (veri hatası): kesilir
        state[index] = "busy"
        piece = pieces[index]
        value = inflow(index) + piece.length + sum(total(j) for _, j in piece.joins)
        piece.total = value
        state[index] = "done"
        return value

    sys.setrecursionlimit(20000)
    for i in range(len(pieces)):
        total(i)
    for i, piece in enumerate(pieces):
        seg = np.hypot(*np.diff(piece.points, axis=0).T)
        along = np.concatenate([[0.0], np.cumsum(seg)])
        piece.along = along
        piece.acc = np.array([acc_at(i, s) for s in along])
    return pieces


def dp_indices(points, tolerance):
    """Douglas–Peucker: tutulan noktaların sırası (uçlar dahil)."""
    n = len(points)
    if n <= 2:
        return list(range(n))
    keep = np.zeros(n, bool)
    keep[0] = keep[-1] = True
    stack = [(0, n - 1)]
    while stack:
        first, last = stack.pop()
        if last - first < 2:
            continue
        a, b = points[first], points[last]
        d = b - a
        length = math.hypot(*d)
        rel = points[first + 1:last] - a
        dist = np.abs(rel[:, 0] * d[1] - rel[:, 1] * d[0]) / length if length > 1e-9 else np.hypot(*rel.T)
        k = int(np.argmax(dist))
        if dist[k] > tolerance:
            keep[first + 1 + k] = True
            stack.append((first, first + 1 + k))
            stack.append((first + 1 + k, last))
    return list(np.nonzero(keep)[0])


def mask_polygon(mask, min_x, min_z, cell):
    """Bool ızgaranın hücrelerinin birleşimi (çokgen)."""
    boxes = [box(min_x + c * cell, min_z + r * cell, min_x + (c + w) * cell, min_z + (r + h) * cell)
             for c, r, w, h in cover(mask, mask, 10 ** 6)]
    return unary_union(boxes) if boxes else Polygon()


def river_polylines(pieces, world, lake_geoms, budgets):
    """Bölge başına nehir kırık çizgileri {order: [(xs, zs, enler)]}: bütün bölgelerin karasına kırpılır (göl ve
    deniz dışı), her şerit ortasının düştüğü hücrenin bölgesine gider. Önemliden (havzası büyük) başlanır; bölgenin
    nehir bütçesi dolunca küçükler atlanır."""
    land = mask_polygon(world.grid >= 2, world.min_x, world.min_z, COARSE)
    water = unary_union(lake_geoms).buffer(0.4) if lake_geoms else Polygon()
    area = land.difference(water)
    boundary = area.boundary
    used = collections.Counter()
    out = collections.defaultdict(list)
    order = sorted(range(len(pieces)), key=lambda i: -pieces[i].total)
    for index in order:
        piece = pieces[index]
        if piece.total < 70:
            break
        clipped = piece.line.intersection(area)
        runs = collections.defaultdict(list)
        tolerance = min(RIVER_TOLERANCE.values())
        middle = piece.line.interpolate(0.5, normalized=True)
        col = int((middle.x - world.min_x) // COARSE)
        row = int((middle.y - world.min_z) // COARSE)
        if 0 <= row < world.rows and 0 <= col < world.cols and world.grid[row, col] >= 2:
            tolerance = RIVER_TOLERANCE[world.rids[int(world.grid[row, col]) - 1]]
        for part in brd.iter_lines(clipped):
            pts = np.asarray(part.coords)[:, :2]
            if len(pts) < 2 or part.length < 3:
                continue
            s = np.array([piece.line.project(shapely.Point(q)) for q in pts])
            acc = np.interp(s, piece.along, piece.acc)
            idx = dp_indices(pts, tolerance if piece.total >= 3000 else tolerance * 1.5)
            pts, acc = pts[idx], acc[idx]
            widths = np.array([river_width(a) for a in acc])
            # kırpılmış uçlar (kıyı, göl, yabancı kara) şeridin uzantısı kadar içeri çekilir: denize taşmaz
            pts = pts.copy()
            for end, nxt in ((0, 1), (len(pts) - 1, len(pts) - 2)):
                if boundary.distance(shapely.Point(pts[end])) < 0.05:
                    d = pts[nxt] - pts[end]
                    length = math.hypot(*d)
                    pull = widths[end] * 0.25 + 0.1
                    if length > pull + 0.5:
                        pts[end] = pts[end] + d / length * pull
            # şerit şerit bölgeye ayır
            current, run = None, None
            for k in range(len(pts) - 1):
                mx, mz = (pts[k] + pts[k + 1]) / 2
                col = int((mx - world.min_x) // COARSE)
                row = int((mz - world.min_z) // COARSE)
                value = int(world.grid[row, col]) if 0 <= row < world.rows and 0 <= col < world.cols else 0
                owner = value - 1 if value >= 2 else None
                if owner != current or run is None:
                    if run and current:
                        runs[current].append((pts[run], widths[run]))
                    current = owner
                    run = [k]
                run.append(k + 1)
            if run and current:
                runs[current].append((pts[run], widths[run]))
        for owner, lists in runs.items():
            cost = sum(len(p) - 1 for p, _ in lists)
            if used[owner] + cost > budgets.get(owner, 0):
                continue
            used[owner] += cost
            if VERBOSE:
                print(f"  nehir {owner} {piece.name or '?':20} havza {piece.total:7.0f} parça {cost:4} → {used[owner]}")
            for p, w in lists:
                out[owner].append((p[:, 0].tolist(), p[:, 1].tolist(), w.tolist()))
    return out


# =============================================================================== kodlama

def encode(window, rects, triangles, rivers):
    out = bytearray()
    out += b"WDT1" + struct.pack("<BBiiHHI", 1, COARSE, window.min_x, window.min_z, window.cols, window.rows, 0)
    out += struct.pack("<H", len(rects))
    for cls, col, row, w, h in rects:
        assert 1 <= w <= MAX_RECT and 1 <= h <= MAX_RECT and col + w <= window.cols and row + h <= window.rows
        out += struct.pack("<BHHBB", cls, col, row, w, h)

    def q(x, z):
        qx, qz = round((x - window.min_x) * 4), round((z - window.min_z) * 4)
        assert 0 <= qx <= 65535 and 0 <= qz <= 65535, (x, z)
        return qx, qz

    out += struct.pack("<H", len(triangles))
    for tri in triangles:
        for x, z in tri:
            out += struct.pack("<HH", *q(x, z))
    out += struct.pack("<H", len(rivers))
    for xs, zs, ws in rivers:
        out += struct.pack("<H", len(xs))
        for x, z, w in zip(xs, zs, ws):
            out += struct.pack("<HHB", *q(x, z), max(1, min(255, round(w * 20))))
    struct.pack_into("<I", out, 18, len(out))
    return bytes(out)


def decode(data):
    """encode'un tersi (denetim ve döküm için): (başlık, kümeler, üçgenler, nehirler) — koordinatlar stud."""
    assert data[:4] == b"WDT1", "imza"
    version, cell, min_x, min_z, cols, rows, size = struct.unpack_from("<BBiiHHI", data, 4)
    assert version == 1 and size == len(data), "sürüm/boy"
    pos = 22
    (count,) = struct.unpack_from("<H", data, pos)
    pos += 2
    rects = []
    for _ in range(count):
        rects.append(struct.unpack_from("<BHHBB", data, pos))
        pos += 7
    (count,) = struct.unpack_from("<H", data, pos)
    pos += 2
    tris = []
    for _ in range(count):
        v = struct.unpack_from("<6H", data, pos)
        pos += 12
        tris.append([(min_x + v[0] / 4, min_z + v[1] / 4), (min_x + v[2] / 4, min_z + v[3] / 4),
                     (min_x + v[4] / 4, min_z + v[5] / 4)])
    (count,) = struct.unpack_from("<H", data, pos)
    pos += 2
    rivers = []
    for _ in range(count):
        (k,) = struct.unpack_from("<H", data, pos)
        pos += 2
        xs, zs, ws = [], [], []
        for _ in range(k):
            qx, qz, w = struct.unpack_from("<HHB", data, pos)
            pos += 5
            xs.append(min_x + qx / 4)
            zs.append(min_z + qz / 4)
            ws.append(w / 20)
        rivers.append((xs, zs, ws))
    assert pos == len(data), "artık bayt"
    header = {"cell": cell, "minX": min_x, "minZ": min_z, "cols": cols, "rows": rows}
    return header, rects, tris, rivers


def write_modules(region, payload, note):
    for name in os.listdir(region.folder):
        if re.fullmatch(r"Detail\d+\.luau", name):
            os.remove(os.path.join(region.folder, name))
    text = base64.b64encode(payload).decode()
    count = 0
    for i in range(0, len(text), CHUNK):
        count += 1
        with open(os.path.join(region.folder, f"Detail{count}.luau"), "w", encoding="utf-8", newline="\n") as f:
            f.write("--!strict\n")
            f.write(f"-- ÜRETİLMİŞ DOSYA (roblox/tools/build_world_detail.py) — elle değiştirmeyin. {note}\n")
            f.write(f"-- {ATTRIBUTION}\n")
            f.write(f'return "{text[i:i + CHUNK]}"\n')
    return count


def read_modules(region):
    parts, n = [], 1
    while os.path.exists(os.path.join(region.folder, f"Detail{n}.luau")):
        text = open(os.path.join(region.folder, f"Detail{n}.luau"), encoding="utf-8").read()
        body = re.search(r'^return "([A-Za-z0-9+/=]*)"$', text, re.M).group(1)
        assert len(body) <= CHUNK
        parts.append(body)
        n += 1
    return base64.b64decode("".join(parts)) if parts else None


# =============================================================================== çizim (WorldDetail.luau'nun aynısı)

TOPS = {"Forest": 0.03, "Relief": 0.05, "Snow": 0.06, "Lakes": 0.08, "Rivers": 0.09}
THICK = 0.1


def style_colors():
    """Style.world'den kara ve deniz rengi (WorldDetail renkleri bunlardan türer)."""
    text = open(os.path.join(ROBLOX, "src", "shared", "Style.luau"), encoding="utf-8").read()
    body = text.split("Style.world = table.freeze({", 1)[1].split("})", 1)[0]
    found = dict(re.findall(r'(\w+) = hex\("#([0-9A-Fa-f]{6})"\)', body))
    return brd_rgb(found["land"]), brd_rgb(found["sea"])


def brd_rgb(text):
    return tuple(int(text[i:i + 2], 16) / 255 for i in (0, 2, 4))


def hexc(text):
    return brd_rgb(text.lstrip("#"))


def lerp(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


# src/shared/Util/WorldDetailCodec.luau'daki renklerle aynı (değişirse ikisi birlikte)
FOREST_TINT = {FOREST_BROAD: ("#A3C890", 0.6), FOREST_CONIFER: ("#7FAE98", 0.62)}
BAND_COLORS = ["#E6E1CA", "#DCD3B8", "#D1C3A5", "#C4B498", "#B7A997"]
LIGHT, LIGHT_T = "#FFFFFF", 0.38
DARK, DARK_T = "#5C5046", 0.17
SNOW_COLOR = "#EEF3F9"
WOODED_MIX = [0.25, 0.4, 0.55]  # ormanlı yükseltide kuşak renginin payı (yükseldikçe yeşil solar)
RIVER_TINT = ("#6E9EC2", 0.45)


def palette():
    land, sea = style_colors()
    colors = {}
    for cls, (target, t) in FOREST_TINT.items():
        colors[cls] = lerp(land, hexc(target), t)
    for band in range(1, BANDS + 1):
        flat = hexc(BAND_COLORS[band - 1])
        colors[RELIEF0 + 3 * (band - 1) + SHADE_DARK] = lerp(flat, hexc(DARK), DARK_T)
        colors[RELIEF0 + 3 * (band - 1) + SHADE_FLAT] = flat
        colors[RELIEF0 + 3 * (band - 1) + SHADE_LIGHT] = lerp(flat, hexc(LIGHT), LIGHT_T)
        if band <= WOODED_BANDS:
            green = lerp(colors[FOREST_BROAD], colors[FOREST_CONIFER], 0.5)
            wood = lerp(green, hexc(BAND_COLORS[band - 1]), WOODED_MIX[band - 1])
            colors[WOODED0 + 3 * (band - 1) + SHADE_DARK] = lerp(wood, hexc(DARK), DARK_T)
            colors[WOODED0 + 3 * (band - 1) + SHADE_FLAT] = wood
            colors[WOODED0 + 3 * (band - 1) + SHADE_LIGHT] = lerp(wood, hexc(LIGHT), LIGHT_T)
    colors[SNOW] = hexc(SNOW_COLOR)
    colors["lake"] = sea
    colors["river"] = lerp(sea, hexc(RIVER_TINT[0]), RIVER_TINT[1])
    return colors


def layer_of(cls):
    if cls in (FOREST_BROAD, FOREST_CONIFER):
        return "Forest"
    if cls == SNOW:
        return "Snow"
    if RELIEF0 <= cls < RELIEF0 + 3 * BANDS or WOODED0 <= cls < WOODED0 + 3 * WOODED_BANDS:
        return "Relief"
    return None


def wedge_pair(a, b, c, y):
    """Üçgeni iki kamayla çizer (yatay düzlemde, üstü y + THICK/2): [(konum, boyut, dönüş 3×3)]."""
    a, b, c = (np.array([p[0], y, p[1]], float) for p in (a, b, c))
    ab, ac, bc = b - a, c - a, c - b
    abd, acd, bcd = ab @ ab, ac @ ac, bc @ bc
    if abd > acd and abd > bcd:
        c, a = a, c
    elif acd > bcd and acd > abd:
        a, b = b, a
    ab, ac, bc = b - a, c - a, c - b
    right = np.cross(ac, ab)
    right /= np.linalg.norm(right)
    up = np.cross(bc, right)
    up /= np.linalg.norm(up)
    back = bc / np.linalg.norm(bc)
    height = abs(ab @ up)
    out = []
    out.append(((a + b) / 2, (THICK, height, abs(ab @ back)), np.column_stack([right, up, back])))
    out.append(((a + c) / 2, (THICK, height, abs(ac @ back)), np.column_stack([-right, up, -back])))
    return out


def region_parts(rid, window, rects, tris, rivers, colors):
    """Bölgenin parçaları: (katman, biçim, konum, boyut, dönüş, renk). Luau kurucusuyla aynı hesap."""
    parts = []
    for cls, col, row, w, h in rects:
        layer = layer_of(cls)
        top = TOPS[layer]
        x = window["minX"] + (col + w / 2) * window["cell"]
        z = window["minZ"] + (row + h / 2) * window["cell"]
        parts.append((layer, "Block", (x, top - THICK / 2, z), (w * window["cell"], THICK, h * window["cell"]),
                      None, colors[cls]))
    for tri in tris:
        for pos, size, rot in wedge_pair(*tri, TOPS["Lakes"] - THICK / 2):
            parts.append(("Lakes", "Wedge", tuple(pos), size, rot, colors["lake"]))
    for xs, zs, ws in rivers:
        for k in range(len(xs) - 1):
            dx, dz = xs[k + 1] - xs[k], zs[k + 1] - zs[k]
            length = math.hypot(dx, dz)
            if length < 0.05:
                continue
            width = (ws[k] + ws[k + 1]) / 2
            pos = ((xs[k] + xs[k + 1]) / 2, TOPS["Rivers"] - THICK / 2, (zs[k] + zs[k + 1]) / 2)
            angle = math.degrees(math.atan2(-dx / length, -dz / length))
            parts.append(("Rivers", "Block", pos, (width, THICK, length + width * 0.5), angle, colors["river"]))
    return parts


def dump_lines(parts):
    lines = []
    for layer, shape_name, pos, size, rot, color in parts:
        if rot is None:
            rot_text = "0"
        elif isinstance(rot, float):
            rot_text = f"y{rot:.2f}"
        else:
            rot_text = ",".join(f"{v:.4f}" for v in rot.reshape(-1))
        hexcol = "".join(f"{min(255, max(0, int(v * 255 + 0.5))):02x}" for v in color)
        klass = "WedgePart" if shape_name == "Wedge" else "Part"
        lines.append(f"P|City/Detail|{klass}|{shape_name}|{pos[0]:.2f}|{pos[1]:.3f}|{pos[2]:.2f}|{size[0]:.2f}|"
                     f"{size[1]:.2f}|{size[2]:.2f}|{rot_text}|{hexcol}|0.00|SmoothPlastic|A")
    return lines


# =============================================================================== ana akış

VERBOSE = False


def build(selected, preview=None, dump=None, write=True):
    fetch_natural_earth()
    regions = [Region(spec) for spec in rr.REGIONS]
    world = WorldGrid(regions)
    windows = {r.rid: Window(r, world) for r in regions}
    url = omt_url()
    dem = Dem()
    colors = palette()
    results = {}
    for rid, window in windows.items():
        if selected and rid not in selected:
            continue
        mosaic, ox, oy = dem.mosaic(window.min_x, window.min_z, window.max_x, window.max_z)
        samples = cell_samples(window, mosaic, ox, oy)
        del mosaic
        share = forest_fraction(window, url)
        for level in range(len(LADDER)):
            classes = Classes(window, samples, share, level)
            rects = layer_rects(classes, window)
            if len(rects) <= RECT_TARGET[rid]:
                break
        results[rid] = {"window": window, "classes": classes, "rects": rects}
        print(f"{rid:15} {window.cols:4} × {window.rows:3} kaba hücre, kara {int(window.own.sum())}: "
              f"{len(rects)} küme (basamak {level})")
    lakes = load_lakes([windows[rid] for rid in results])
    for rid, res in results.items():
        spare = max(0, BUDGET[rid] - len(res["rects"]))
        res["lakes"] = select_lakes(lakes, res["window"], world, min(spare, LAKE_BUDGET[rid]))
    pieces = build_network(load_rivers([windows[rid] for rid in results], dem))
    budgets = {}
    lake_geoms = []
    for rid, res in results.items():
        used = len(res["rects"]) + 2 * sum(len(t) for _, t in res["lakes"])
        budgets[windows[rid].region.order] = max(0, BUDGET[rid] - used)
        lake_geoms += [poly for poly, _ in res["lakes"]]
    rivers = river_polylines(pieces, world, lake_geoms, budgets)
    all_lines, total = [], 0
    for rid, res in results.items():
        window = res["window"]
        tris = [t for _, ts in res["lakes"] for t in ts]
        river_list = rivers.get(window.region.order, [])
        payload = encode(window, res["rects"], tris, river_list)
        header, rects, tris2, rivers2 = decode(payload)
        counts = collections.Counter(layer_of(r[0]) for r in rects)
        counts["Lakes"] = 2 * len(tris2)
        counts["Rivers"] = sum(len(xs) - 1 for xs, _, _ in rivers2)
        parts = sum(counts.values())
        total += parts
        print(f"{rid:15} parça {parts:5} / {BUDGET[rid]}: " + ", ".join(f"{k} {counts[k]}" for k in TOPS) +
              f"  ({len(res['lakes'])} göl, {len(rivers2)} nehir çizgisi, {len(payload)} bayt)")
        if write:
            chunks = write_modules(window.region, payload, "Doğa ayrıntısı (nehir, göl, orman, yükselti, kar).")
            print(f"  yazıldı: {chunks} parça modülü")
        if dump or preview:
            all_lines += dump_lines(region_parts(rid, header, rects, tris2, rivers2, colors))
        res["payload"] = payload
    print(f"toplam parça: {total} (sınır 12 000)")
    if dump:
        base, out = dump
        with gzip.open(base, "rt", encoding="utf-8") as f:
            lines = [line.rstrip("\n") for line in f if not line.startswith("P|City/Detail|")]
        with gzip.open(out, "wt", encoding="utf-8") as f:
            for line in lines + all_lines:
                f.write(line + "\n")
        print(f"döküm: {out} ({len(all_lines)} ayrıntı parçası)")
    if preview:
        os.makedirs(preview, exist_ok=True)
        for rid, res in results.items():
            preview_region(res, colors, os.path.join(preview, f"detail-{rid}.png"))
    return results


def preview_region(res, colors, path):
    """Tepeden küçük resim: kaba kara, ayrıntı kümeleri, göller ve nehirler (piksel = 4 stud)."""
    window = res["window"]
    scale = 4
    land, sea = style_colors()
    img = Image.new("RGB", (window.cols * scale, window.rows * scale), tuple(int(v * 255) for v in sea))
    draw = ImageDraw.Draw(img)
    for row, col in zip(*np.nonzero(window.values >= 1)):
        color = land if window.own[row, col] else lerp(land, (0.5, 0.5, 0.5), 0.12)
        draw.rectangle([col * scale, row * scale, col * scale + scale - 1, row * scale + scale - 1],
                       fill=tuple(int(v * 255) for v in color))
    order = sorted(res["rects"], key=lambda r: TOPS[layer_of(r[0])])
    for cls, col, row, w, h in order:
        draw.rectangle([col * scale, row * scale, (col + w) * scale - 1, (row + h) * scale - 1],
                       fill=tuple(int(v * 255) for v in colors[cls]))
    k = scale / COARSE
    for _, tris in res["lakes"]:
        for tri in tris:
            draw.polygon([((x - window.min_x) * k, (z - window.min_z) * k) for x, z in tri],
                         fill=tuple(int(v * 255) for v in colors["lake"]))
    img.save(path)


def check():
    """Üretilmiş Detail modüllerini çözer ve denetler: biçim, kara üstünde mi, bölge sınırında mı, bütçe."""
    regions = [Region(spec) for spec in rr.REGIONS]
    world = WorldGrid(regions)
    problems, total = [], 0
    for region in regions:
        window = Window(region, world)
        bad = []
        data = read_modules(region)
        if data is None:
            print(f"{region.rid:15} Detail modülü yok")
            problems.append(f"{region.rid}: veri yok")
            continue
        try:
            header, rects, tris, rivers = decode(data)
        except (AssertionError, struct.error) as error:
            problems.append(f"{region.rid}: çözülemedi ({error})")
            continue
        if (header["cell"], header["minX"], header["minZ"], header["cols"], header["rows"]) != \
                (COARSE, window.min_x, window.min_z, window.cols, window.rows):
            bad.append("başlık pencereyle tutmuyor")
        counts = collections.Counter()
        for cls, col, row, w, h in rects:
            layer = layer_of(cls)
            if layer is None or not (1 <= w <= MAX_RECT and 1 <= h <= MAX_RECT):
                bad.append(f"küme sınıfı/boyu {cls} {w}×{h}")
                break
            if col + w > window.cols or row + h > window.rows or not window.own[row:row + h, col:col + w].all():
                bad.append(f"küme bölgenin karası dışında ({layer} {col},{row} {w}×{h})")
                break
            counts[layer] += 1
        x0, z0, x1, z1 = region.min_x - 1, region.min_z - 1, region.max_x + 1, region.max_z + 1
        for tri in tris:
            if any(not (x0 <= x <= x1 and z0 <= z <= z1) for x, z in tri) or Polygon(tri).area < 1e-4:
                bad.append("göl üçgeni sınır dışında ya da yassı")
                break
        counts["Lakes"] = 2 * len(tris)
        for xs, zs, ws in rivers:
            if len(xs) < 2 or any(not (WIDTH_MIN - 0.05 <= w <= WIDTH_MAX + 0.05) for w in ws):
                bad.append("nehir noktası ya da eni")
                break
            for k in range(len(xs) - 1):
                mx, mz = (xs[k] + xs[k + 1]) / 2, (zs[k] + zs[k + 1]) / 2
                col = int((mx - world.min_x) // COARSE)
                row = int((mz - world.min_z) // COARSE)
                if not (0 <= row < world.rows and 0 <= col < world.cols) or world.grid[row, col] != 1 + region.order:
                    bad.append(f"nehir şeridi bölgenin karası dışında ({mx:.0f}, {mz:.0f})")
                    break
            if bad:
                break
            counts["Rivers"] += len(xs) - 1
        parts = sum(counts.values())
        total += parts
        if parts > BUDGET[region.rid]:
            bad.append(f"parça {parts} > {BUDGET[region.rid]}")
        print(f"{region.rid:15} {parts:5} parça (" + ", ".join(f"{k} {counts[k]}" for k in TOPS) + "): " +
              ("UYGUN" if not bad else "; ".join(bad[:4])))
        problems += [f"{region.rid}: {b}" for b in bad]
    if total > 12000:
        problems.append(f"toplam {total} > 12 000")
    print(f"toplam {total} parça; DENETİM: " + ("UYGUN" if not problems else f"{len(problems)} sorun"))
    return not problems


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[1])
    parser.add_argument("regions", nargs="*")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--preview")
    parser.add_argument("--dump", nargs=2, metavar=("TABAN", "ÇIKTI"))
    parser.add_argument("--dry", action="store_true", help="modülleri yazma")
    args = parser.parse_args()
    if args.check:
        sys.exit(0 if check() else 1)
    unknown = set(args.regions) - set(rr.BY_ID)
    if unknown:
        raise SystemExit(f"bilinmeyen bölge: {sorted(unknown)}")
    build(set(args.regions), args.preview, args.dump, not args.dry)


if __name__ == "__main__":
    main()
