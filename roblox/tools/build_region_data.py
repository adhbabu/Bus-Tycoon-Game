#!/usr/bin/env python3
"""
Roblox sürümünün bölge (şehirlerarası) haritaları: şehirler durak, otobüsler otoyollarda. Bölge listesi, dünya izdüşümü ve
ölçek seçimi roblox/tools/roblox_regions.py'de. Kaynak: Natural Earth 1:10m (kamu malı, naturalearthdata.com) —
ne_10m_admin_0_countries, ne_10m_admin_0_boundary_lines_land, ne_10m_admin_1_states_provinces, ne_10m_lakes, ne_10m_roads,
ne_10m_populated_places (nvkelso/natural-earth-vector, geojson/). Dosyalar Tools/.cache/naturalearth/ önbelleğine iner
(git'e girmez). Türkçe şehir adları önce Unity oyununun cities.csv'sinden, yoksa Natural Earth'ün NAME_TR alanından.

Kullanım: python3 roblox/tools/build_region_data.py [--preview klasör] [--fetch-only] [bölge ...]   (boşsa beşi birden)
          python3 roblox/tools/build_region_data.py --check   üretilmiş dosyaları çözüp denetler (bütçe, bağlılık, geçitler)
          Bölgeler arası geçitler (ortak sınır kapıları, feribotlar) iki komşu bölge birlikte kurulunca eşleşir; tek bölge
          kurulurken komşusu da hesaplanır ama yazılmaz.
Gereksinim: numpy, scipy, shapely (2.x), Pillow.

=================================================================================================== VERİ BİÇİMİ
Bütün sayılar küçük sonlu (little-endian). Koordinatlar stud; X doğu, Z güney (kuzey −Z). Bütün bölgeler aynı dünya
koordinatında (izdüşüm sabitleri ortak modülde: projection), bölgeler üst üste konunca dikişsiz birleşir.

Yerleşim şehir verisindeki gibi (claude/roblox-cities: src/server/Data/<Şehir>/Meta.luau): her bölgenin bütün modülleri
sunucuda, src/server/RegionData/<Bölge>/ klasöründe (ServerScriptService.Server.RegionData.<Bölge>). Küçük Meta modülü
(7–14 KB) açık bölgeler için ReplicatedStorage'a kopyalanabilir (öneri: ReplicatedStorage.RegionMeta.<Bölge>, şehirdeki
"CityMeta" gibi); Graph/Land/Lines parçaları sunucuda kalır, istemciye gerekirse çözülmüş hâli gönderilir. Açılış sırası order'a
bağlı değil: oyuncu her rebirth'te hangi bölgeyi açacağını seçer; yükleyici açık bölgelerin hepsini aynı dünya
koordinatında üst üste koyar ve ortak geçit düğümlerini (gateways) birleştirir.

1) src/server/RegionData/<Bölge>/Meta.luau  özet (açık bölgede istemci de okur)
   id, nameTr, nameEn, order (1 Avrupa, 2 Doğu Avrupa, 3 Çin, 4 Japonya, 5 Kuzey Amerika)
   projection = { kind = "mercator", studsPerRadian, lon0, lat0 }:
       x = studsPerRadian · rad(boylam − lon0);  z = −studsPerRadian · (ln tan(π/4 + enlem/2) − ln tan(π/4 + lat0/2))
   cell (8), cols, rows, minX, minZ, maxX, maxZ: kırpıntının sınırları; minX/minZ 8'in katı (ızgaralar dünya genelinde
       hizalı: iki bölgenin aynı hücresi aynı yerdedir)
   nodeCount, edgeCount, pointCount, lineCount, graphChunks, landChunks, lineChunks
   countries = { { iso, nameTr, nameEn, owned } … }   arazi ızgarasındaki ülke sırası (1'den); owned: ülke (tamamen ya
       da kısmen) bu bölgenin parçası
   cities = { { id, nameTr, nameEn, country, x, z, pop, weight, capital, node, cityMap } … }
       id: ASCII [a-z0-9_], bütün bölgelerde tek; pop: Natural Earth POP_MAX (metropol nüfusu); weight: log ölçekli 0,1…1
       (100 bin → 0,1, 40 milyon → 1; bölgeler arası karşılaştırılabilir); node: yol ağındaki düğüm (1'den);
       cityMap: sokak ölçeğinde Roblox şehir verisi varsa kimliği (istanbul, berlin, …), yoksa ""
       Şehrin x, z'si düğümünün konumudur (şehir yola bir bağlantı yoluyla bağlanır).
   gateways = { { id, region, node, x, z, kind } … }   komşu bölgeyle ortak düğümler: aynı id iki bölgede de aynı x, z ile
       yer alır; iki bölge birlikte açıkken yükleyici bu düğümleri birleştirir. kind: "road" (sınır kapısı) ya da "ferry"
       (feribot hattının ortası). Komşu bölge kilitliyken geçide giden yol çıkmazdır (çizilmeyebilir).

2) src/server/RegionData/<Bölge>/Graph<n>.luau  otoyol ağı. Parçalar sırayla birleştirilip base64 çözülür:
       u32 düğüm sayısı N, u32 kenar sayısı E
       N × (u16 qx, u16 qz)                         düğüm: x = minX + qx/4, z = minZ + qz/4 (çeyrek stud)
       E × (u16 a, u16 b, u8 bayrak, u16 k, k × (u16 qx, u16 qz))
            a, b: düğüm (0'dan; a ≠ b, aynı iki düğüm arasında birden çok kenar olabilir); k: aradaki kırık çizgi
            noktaları (uçlar hariç, a'dan b'ye sırayla). bayrak: bit 0–1 sınıf (0 otoyol, 1 ana yol, 2 feribot),
            bit 2 şehir bağlantı yolu (şehir merkezinden ağa), bit 3 eklenmiş geçiş (Manş Tüneli, Öresund, bölgeler arası
            feribot gibi Natural Earth'te olmayan), bit 4 ana hat (şehirleri ve geçitleri birbirine bağlayan en kısa
            yolların üstünde; ana hat dışındaki otoyollar ince çizilebilir).
   Her şehir ve geçit aynı bağlı parçada; düğüm ≤ 13 665, kenar ≤ 17 455.
3) src/server/RegionData/<Bölge>/Land<n>.luau  arazi ızgarası (cell = 8 stud), satır satır (satır 0 kuzey, sütun 0 batı) RLE:
       u16 = değer << 8 | uzunluk (1…255); her satırın uzunlukları toplamı cols.
       değer 0 deniz, 1 göl, ≥ 2 kara: ülke = countries[değer % 128 − 1]; değer ≥ 128 ise hücre bu bölgenin parçası
       (kısmen ait ülkelerde — Ukrayna, Türkiye, Kanada, Norveç, İsveç, Çin — sınırın dışında kalan kara < 128).
       Birden çok bölge açıkken: bir hücre herhangi bir açık bölgede ≥ 128 ise "açık kara"dır.
4) src/server/RegionData/<Bölge>/Lines<n>.luau  çizgiler:
       u32 çizgi sayısı L, sonra L × (u8 tür, u8 komşu, u16 k, k × (u16 qx, u16 qz))
       tür: 0 kıyı (deniz), 1 göl kıyısı, 2 ülke sınırı (kara), 3 bölge kesimi (bölgenin bir ülke içinde bittiği yer)
       komşu: tür 2 için sınırın öbür yakası başka bir bölgedeyse o bölgenin order'ı (iki bölgede de aynı çizgi var;
       ikisi birlikte açıksa biri çizilir), değilse 0.
Base64 parçaları ≤ 120 000 karakter (şehir verisiyle aynı).
"""
import argparse
import base64
import collections
import csv
import heapq
import json
import math
import os
import re
import struct
import sys
import unicodedata
import urllib.request

import numpy as np
import shapely
from PIL import Image, ImageDraw, ImageFont
from scipy.spatial import Delaunay, cKDTree
from shapely.geometry import LineString, Point, box, shape
from shapely.ops import unary_union

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import roblox_regions as rr  # noqa: E402

ROBLOX = os.path.join(REPO, "roblox")
NE_DIR = os.path.join(REPO, "Tools", ".cache", "naturalearth")  # git'e girmez (.gitignore: Tools/.cache/)
NE_URL = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/{}.geojson"
NE_FILES = ["ne_10m_admin_0_countries", "ne_10m_admin_0_boundary_lines_land", "ne_10m_admin_1_states_provinces",
            "ne_10m_lakes", "ne_10m_roads", "ne_10m_populated_places"]
UNITY_CITIES = os.path.join(REPO, "Assets", "_Project", "Resources", "BusTycoon", "cities.csv")
ATTRIBUTION = "Harita verisi: Natural Earth (kamu malı, naturalearthdata.com), 1:10m ülkeler, göller, yollar, yerleşimler."

CHUNK = 120000  # modül başına base64 karakteri (4'ün katı)
CELL = rr.CELL
SS = 4  # arazi ızgarası hücre başına 4 × 4 alt piksel çizilip çoğunlukla küçültülür
MARGIN = 48  # bölge karasının çevresinde gösterilen pay (stud)
BUDGET = {"cols": 1260, "rows": 700, "nodes": 13665, "edges": 17455, "graph": 2, "land": 3, "lines": 3}
CITY_RANGE = (25, 40)

# Yol sınıfları (işleme): 0 otoyol, 1 ana yol, 2 tali (yalnız bağlantı için; seçilirse ana yol olur), 3 feribot
MOTORWAY, MAJOR, MINOR, FERRY = 0, 1, 2, 3
OUT_CLASS = {MOTORWAY: 0, MAJOR: 1, MINOR: 1, FERRY: 2}
FLAG_CONNECTOR, FLAG_ADDED, FLAG_TRUNK = 4, 8, 16
COST = {MOTORWAY: 1.0, MAJOR: 1.25, MINOR: 1.6, FERRY: 2.2}
FERRY_PENALTY = 15.0  # stud: feribota binme
MAX_FERRY_KM = 320.0
COAST_BUFFER = 4.0  # yollar kıyıdan bu kadar denize taşabilir (Natural Earth kıyısı ile yolları tam örtüşmez)
SNAP = 1.6  # T kavşak: uç nokta başka bir yola bu kadar yakınsa (stud)
STITCH = 6.0  # çıkmaz uçları bu kadar yakındaki düğüme bağla
BRIDGE = 10.0  # kopuk küçük parçaları ana ağa bağlama
SIMPLIFY = 0.6  # Douglas–Peucker (stud)
LINE_SIMPLIFY = 1.0
PORT = 8.0  # feribot ucu bir bölgenin karasına bu kadar yakınsa o bölgenin limanı
CITY_LAND = 6.0  # şehir noktası (Natural Earth) bölge karasına bu kadar yakın olmalı

S = rr.STUDS_PER_RADIAN
Y0 = math.log(math.tan(math.pi / 4 + math.radians(rr.LAT0) / 2))


# =============================================================================== izdüşüm ve geometri yardımcıları

def project_xy(coords):
    a = np.asarray(coords, dtype=float).reshape(-1, 2)
    lat = np.clip(a[:, 1], -85.0, 85.0)
    x = S * np.radians(a[:, 0] - rr.LON0)
    z = -S * (np.log(np.tan(np.pi / 4 + np.radians(lat) / 2)) - Y0)
    return np.column_stack([x, z])


def project(lon, lat):
    p = project_xy([(lon, lat)])[0]
    return float(p[0]), float(p[1])


def unproject(x, z):
    lon = math.degrees(x / S) + rr.LON0
    lat = math.degrees(2 * math.atan(math.exp(-z / S + Y0)) - math.pi / 2)
    return lon, lat


def project_geom(g):
    return shapely.transform(g, project_xy)


def project_box(bbox):
    x0, z1 = project(bbox[0], bbox[1])
    x1, z0 = project(bbox[2], bbox[3])
    return box(x0, z0, x1, z1)


def iter_lines(g):
    if g is None or g.is_empty:
        return
    if g.geom_type == "LineString":
        yield g
    elif g.geom_type == "LinearRing":
        yield LineString(g.coords)
    elif hasattr(g, "geoms"):
        for sub in g.geoms:
            yield from iter_lines(sub)


def iter_polys(g):
    if g is None or g.is_empty:
        return
    if g.geom_type == "Polygon":
        yield g
    elif hasattr(g, "geoms"):
        for sub in g.geoms:
            yield from iter_polys(sub)


def km(a, b):
    lat1, lat2 = math.radians(a[1]), math.radians(b[1])
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin(math.radians(b[0] - a[0]) / 2) ** 2
    return 2 * 6371.0088 * math.asin(math.sqrt(min(1.0, h)))


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def polyline_length(points):
    return sum(dist(p, q) for p, q in zip(points, points[1:]))


def simplify(points, tolerance):
    """Douglas–Peucker; uç noktalar korunur."""
    if len(points) <= 2:
        return list(points)
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        first, last = stack.pop()
        ax, az = points[first]
        bx, bz = points[last]
        dx, dz = bx - ax, bz - az
        length = math.hypot(dx, dz)
        best, index = 0.0, -1
        for i in range(first + 1, last):
            px, pz = points[i][0] - ax, points[i][1] - az
            d = abs(px * dz - pz * dx) / length if length > 1e-9 else math.hypot(px, pz)
            if d > best:
                best, index = d, i
        if best > tolerance and index > 0:
            keep[index] = True
            stack.append((first, index))
            stack.append((index, last))
    return [p for p, k in zip(points, keep) if k]


def slug(text):
    wide = str.maketrans({"ß": "ss", "æ": "ae", "Æ": "AE", "ø": "o", "Ø": "O", "œ": "oe", "Œ": "OE", "ł": "l", "Ł": "L",
                          "ı": "i", "İ": "I", "đ": "d", "Đ": "D"})
    text = unicodedata.normalize("NFKD", text.translate(wide))
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    out = "".join(ch if ch.isascii() and ch.isalnum() else "_" for ch in text.lower())
    return "_".join(part for part in out.split("_") if part)


# =============================================================================== Natural Earth

def fetch():
    os.makedirs(NE_DIR, exist_ok=True)
    for name in NE_FILES:
        path = os.path.join(NE_DIR, name + ".geojson")
        if os.path.exists(path) and os.path.getsize(path) > 1000:
            continue
        print("indiriliyor:", name)
        for attempt in range(4):
            try:
                with urllib.request.urlopen(NE_URL.format(name), timeout=120) as response:
                    data = response.read()
                break
            except OSError as error:
                if attempt == 3:
                    raise
                print("  yeniden deneniyor:", error)
        with open(path + ".part", "wb") as f:
            f.write(data)
        os.replace(path + ".part", path)


def load(name):
    with open(os.path.join(NE_DIR, name + ".geojson"), encoding="utf-8") as f:
        return json.load(f)["features"]


def lonlat_box(region, pad):
    w, s, e, n = region.clip
    return w - pad, s - pad, e + pad, n + pad


def touches(bounds, boxes):
    x0, y0, x1, y1 = bounds
    return any(x0 <= b[2] and x1 >= b[0] and y0 <= b[3] and y1 >= b[1] for b in boxes)


class World:
    """Bölgelerin çevresindeki Natural Earth verisi, dünya izdüşümünde (stud)."""

    def __init__(self, regions):
        boxes = [lonlat_box(r, 8.0) for r in regions]
        self.countries = {}  # ADM0_A3 → (geometri, Türkçe ad, İngilizce ad)
        for f in load("ne_10m_admin_0_countries"):
            p = f["properties"]
            g = shape(f["geometry"])
            if not touches(g.bounds, boxes):
                continue
            iso = p["ADM0_A3"]
            name_tr = rr.COUNTRY_TR.get(iso, p.get("NAME_TR") or p["NAME"])
            name_en = rr.COUNTRY_EN.get(iso, p.get("NAME_EN") or p["NAME"])
            self.countries[iso] = (project_geom(g.buffer(0)), name_tr, name_en)
        wanted = {code for r in regions for codes in r.admin1.values() for code in codes}
        self.admin1 = {}
        for f in load("ne_10m_admin_1_states_provinces"):
            code = f["properties"]["iso_3166_2"]
            if code in wanted:
                self.admin1[code] = project_geom(shape(f["geometry"]).buffer(0))
        missing = wanted - set(self.admin1)
        assert not missing, f"Natural Earth'te bulunamadı: {sorted(missing)}"
        self.lakes = []
        for f in load("ne_10m_lakes"):
            g = shape(f["geometry"])
            if touches(g.bounds, boxes):
                self.lakes.append(project_geom(g.buffer(0)))
        self.borders = []  # (sol ADM0_A3, sağ ADM0_A3, çizgi)
        for f in load("ne_10m_admin_0_boundary_lines_land"):
            g = shape(f["geometry"])
            if touches(g.bounds, boxes):
                p = f["properties"]
                self.borders.append((p["ADM0_A3_L"], p["ADM0_A3_R"], project_geom(g)))
        self.roads = []  # (sınıf, lon/lat dizisi, km)
        for f in load("ne_10m_roads"):
            p = f["properties"]
            road_class = road_class_of(p)
            if road_class is None or f["geometry"] is None:
                continue
            g = shape(f["geometry"])
            if not touches(g.bounds, boxes):
                continue
            for line in iter_lines(g):
                coords = np.asarray(line.coords)[:, :2]
                if len(coords) >= 2:
                    length = sum(km(a, b) for a, b in zip(coords, coords[1:]))
                    self.roads.append((road_class, coords, length))
        self.places = []
        for f in load("ne_10m_populated_places"):
            p = f["properties"]
            if touches((p["LONGITUDE"], p["LATITUDE"], p["LONGITUDE"], p["LATITUDE"]), boxes):
                self.places.append(p)
        print(f"Natural Earth: {len(self.countries)} ülke, {len(self.lakes)} göl, {len(self.borders)} sınır, "
              f"{len(self.roads)} yol, {len(self.places)} yerleşim")


def road_class_of(p):
    kind = p.get("type")
    if kind in ("Ferry Route", "Ferry, seasonal"):
        return FERRY
    if kind in ("Major Highway", "Beltway", "Bypass"):
        return MOTORWAY if p.get("expressway") == 1 else MAJOR
    if kind == "Secondary Highway":
        return MAJOR
    if kind in ("Road", "Unknown"):
        return MINOR
    return None


# =============================================================================== bölge alanı

class Area:
    """Bir bölgenin karası (owned), yol kırpma alanı ve kırpıntı sınırları."""

    def __init__(self, region, world):
        self.region = region
        clip = project_box(region.clip)
        parts = []
        for iso in region.countries:
            if iso in world.countries:
                parts.append(world.countries[iso][0].intersection(clip))
        for iso, codes in region.admin1.items():
            # Kısmen ait ülke: ülke sınırı (kıyı, komşular) Admin-0'dan, iç kesim il/eyalet sınırından
            provinces = unary_union([world.admin1[c] for c in codes]).buffer(1.5)
            parts.append(world.countries[iso][0].intersection(clip).intersection(provinces))
        self.owned = unary_union(parts).buffer(0)
        shapely.prepare(self.owned)
        self.bounds = self.owned.bounds
        self.owned_isos = set(region.countries) | set(region.admin1)
        x0, z0, x1, z1 = self.owned.bounds
        self.view = (x0 - MARGIN, z0 - MARGIN, x1 + MARGIN, z1 + MARGIN)
        big = box(x0 - 400, z0 - 400, x1 + 400, z1 + 400)
        land = [g.intersection(big) for g, _tr, _en in world.countries.values() if g.intersects(big)]
        self.land = unary_union(land).buffer(0)
        foreign = self.land.difference(self.owned)
        self.road_area = self.owned.buffer(COAST_BUFFER).difference(foreign).simplify(0.2).buffer(0)
        shapely.prepare(self.road_area)

    def distance(self, x, z):
        return self.owned.distance(Point(x, z))


def region_at(areas, x, z, limit):
    best, best_d = None, limit
    for rid, area in areas.items():
        bx0, bz0, bx1, bz1 = area.bounds
        if not (bx0 - limit <= x <= bx1 + limit and bz0 - limit <= z <= bz1 + limit):
            continue
        d = 0.0 if shapely.contains_xy(area.owned, x, z) else area.distance(x, z)
        if d <= best_d:
            best, best_d = rid, d
    return best


# =============================================================================== ham yol ağı

def clip_roads(area, world):
    """Bölgenin kara yolları (feribot hariç), yol kırpma alanına kırpılmış: [(sınıf, [(x, z) …])]."""
    w, s, e, n = lonlat_box(area.region, 0.5)
    candidates = []
    for road_class, coords, _length in world.roads:
        if road_class == FERRY:
            continue
        if coords[:, 0].max() < w or coords[:, 0].min() > e or coords[:, 1].max() < s or coords[:, 1].min() > n:
            continue
        candidates.append((road_class, LineString(project_xy(coords))))
    if not candidates:
        return []
    lines = np.array([g for _c, g in candidates])
    hit = shapely.intersects(area.road_area, lines)
    inside = shapely.contains_properly(area.road_area, lines)
    out = []
    cuts = set()  # kırpma noktaları (sınırda): bunlar uzağa bağlanmaz, komşu bölgenin yol ucuyla eşleşir
    for (road_class, line), h, inner in zip(candidates, hit, inside):
        if not h:
            continue
        pieces = [line] if inner else list(iter_lines(line.intersection(area.road_area)))
        ends = {key(line.coords[0]), key(line.coords[-1])}
        for piece in pieces:
            if piece.length > 0.3:
                pts = [tuple(p) for p in piece.coords]
                out.append([road_class, pts])
                cuts |= {key(q) for q in (pts[0], pts[-1])} - ends
    return out, cuts


def key(p):
    return (round(p[0] * 256), round(p[1] * 256))


class Graph:
    """Düğümler (x, z) ve kenarlar [a, b, sınıf, kırık çizgi (uçlar dahil), bayrak]."""

    def __init__(self):
        self.nodes = []
        self.edges = []
        self.index = {}

    def node(self, p):
        k = key(p)
        if k not in self.index:
            self.index[k] = len(self.nodes)
            self.nodes.append((float(p[0]), float(p[1])))
        return self.index[k]

    def add_node(self, p):
        self.nodes.append((float(p[0]), float(p[1])))
        return len(self.nodes) - 1

    def incident(self):
        inc = collections.defaultdict(list)
        for i, (a, b, _c, _p, _f) in enumerate(self.edges):
            inc[a].append(i)
            inc[b].append(i)
        return inc

    def split(self, index, seg, point):
        """Kenarı seg. parçasının üstündeki noktadan böler; o noktadaki düğümü döndürür."""
        a, b, road_class, points, flag = self.edges[index]
        if dist(point, points[seg]) < 1e-6:
            k = seg
        elif dist(point, points[seg + 1]) < 1e-6:
            k = seg + 1
        else:
            points = points[:seg + 1] + [tuple(point)] + points[seg + 1:]
            k = seg + 1
        if k == 0:
            return a
        if k == len(points) - 1:
            return b
        middle = self.add_node(points[k])
        self.edges[index] = [a, middle, road_class, points[:k + 1], flag]
        self.edges.append([middle, b, road_class, points[k:], flag])
        return middle

    def nearest_on_edges(self, p, classes, limit, allowed=None):
        """En yakın kenar noktası: (uzaklık, kenar, parça, nokta) ya da None. allowed: yalnız bu düğümlerden çıkan kenarlar."""
        best = None
        for index, (a, _b, road_class, points, _flag) in enumerate(self.edges):
            if road_class not in classes or (allowed is not None and a not in allowed):
                continue
            xs = [q[0] for q in points]
            zs = [q[1] for q in points]
            if min(xs) - limit > p[0] or max(xs) + limit < p[0] or min(zs) - limit > p[1] or max(zs) + limit < p[1]:
                continue
            for seg in range(len(points) - 1):
                q = closest_on_segment(p, points[seg], points[seg + 1])
                d = dist(p, q)
                if d < limit and (best is None or d < best[0]):
                    best = (d, index, seg, q)
        return best


def closest_on_segment(p, a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    length2 = dx * dx + dz * dz
    t = 0.0 if length2 < 1e-12 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / length2))
    return (a[0] + dx * t, a[1] + dz * t)


def build_topology(raw, protected, cuts):
    """Natural Earth parçalarından yol ağı (Tools/build_map.py'deki yöntem, stud ölçeğinde): ortak noktalar ve T
    kavşaklar düğüm olur; çıkmaz uçlar STITCH'e kadar yakındaki yola uzatılır, kopuk parçalar ana ağa bağlanır.
    protected: dokunulmayacak uçlar (feribot geçitleri); cuts: kırpma noktaları (yalnız SNAP kadar oturtulur)."""
    usage = collections.Counter()
    for _c, piece in raw:
        for k in {key(q) for q in piece}:
            usage[k] += 1
    junctions = {k for k, n in usage.items() if n > 1}
    cell = STITCH
    grid = collections.defaultdict(list)
    for li, (_c, piece) in enumerate(raw):
        for si in range(len(piece) - 1):
            (ax, az), (bx, bz) = piece[si], piece[si + 1]
            for cx in range(int(math.floor(min(ax, bx) / cell)) - 1, int(math.floor(max(ax, bx) / cell)) + 2):
                for cz in range(int(math.floor(min(az, bz) / cell)) - 1, int(math.floor(max(az, bz) / cell)) + 2):
                    grid[(cx, cz)].append((li, si))
    inserts = collections.defaultdict(list)
    extend = []
    for li, (road_class, piece) in enumerate(raw):
        for end in (0, -1):
            p = piece[end]
            k = key(p)
            if k in junctions:
                continue
            if k in protected:
                junctions.add(k)
                continue
            limit = SNAP if k in cuts else STITCH
            best, best_d = None, limit
            for lj, sj in grid.get((int(math.floor(p[0] / cell)), int(math.floor(p[1] / cell))), ()):
                if lj == li and (sj == 0 if end == 0 else sj == len(piece) - 2):
                    continue
                if lj == li and len(piece) < 4:
                    continue
                if raw[lj][0] == FERRY and road_class != FERRY:
                    continue  # yol ucu feribot çizgisinin ortasına oturmasın
                q = closest_on_segment(p, raw[lj][1][sj], raw[lj][1][sj + 1])
                d = dist(p, q)
                if d < best_d:
                    best, best_d = (lj, sj, q), d
            if best is None:
                junctions.add(k)
                continue
            lj, sj, q = best
            a, b = raw[lj][1][sj], raw[lj][1][sj + 1]
            if dist(q, a) < 1e-6:
                q = a
            elif dist(q, b) < 1e-6:
                q = b
            else:
                inserts[(lj, sj)].append(q)
            if best_d <= SNAP:
                piece[end] = q  # kavşağa oturt
            else:
                extend.append((li, end, q))  # yolu kavşağa kadar uzat
            junctions.add(key(q))
    for (lj, sj), points in sorted(inserts.items(), key=lambda item: (item[0][0], -item[0][1])):
        piece = raw[lj][1]
        a = piece[sj]
        for q in sorted(points, key=lambda q: -dist(q, a)):
            piece.insert(sj + 1, q)
    for li, end, q in extend:
        if end == 0:
            raw[li][1].insert(0, q)
        else:
            raw[li][1].append(q)

    graph = Graph()
    for road_class, piece in raw:
        start = 0
        for i in range(1, len(piece)):
            if key(piece[i]) in junctions or i == len(piece) - 1:
                segment = [tuple(q) for q in piece[start:i + 1]]
                a, b = graph.node(segment[0]), graph.node(segment[-1])
                if (a != b or len(segment) > 2) and polyline_length(segment) > 1e-6:
                    graph.edges.append([a, b, road_class, segment, 0])
                start = i
    bridge_components(graph, protected, BRIDGE)
    return graph


def components(count, edges):
    parent = list(range(count))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for a, b, *_rest in edges:
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[ra] = rb
    return [find(i) for i in range(count)]


def bridge_components(graph, protected, limit, wanted=None, main_node=None):
    """Kopuk parçaları (en yakın düğümlerinden) ana ağın en yakın yol noktasına bağlar. wanted: yalnız bu düğümlerin
    parçaları; main_node: ana ağın bir düğümü (yoksa en büyük parça)."""
    for _ in range(8):
        roots = components(len(graph.nodes), graph.edges)
        used = {n for e in graph.edges for n in e[:2]}
        sizes = collections.Counter(roots[n] for n in used)
        if len(sizes) < 2:
            return
        main = roots[main_node] if main_node is not None else sizes.most_common(1)[0][0]
        targets = None if wanted is None else {roots[n] for n in wanted} - {main}
        if targets is not None and not targets:
            return
        samples, owners = [], []
        for i, (a, _b, road_class, points, _f) in enumerate(graph.edges):
            if roots[a] != main or road_class == FERRY:
                continue
            for seg in range(len(points) - 1):
                (ax, az), (bx, bz) = points[seg], points[seg + 1]
                steps = max(1, int(math.hypot(bx - ax, bz - az) / 2))
                for t in range(steps):
                    samples.append((ax + (bx - ax) * t / steps, az + (bz - az) * t / steps))
                    owners.append((i, seg))
        tree = cKDTree(np.array(samples))
        best_link = {}
        for n in used:
            r = roots[n]
            if r == main or key(graph.nodes[n]) in protected or (targets is not None and r not in targets):
                continue
            d, j = tree.query(graph.nodes[n], distance_upper_bound=limit + 2)
            if d < limit + 2 and d < best_link.get(r, (1e9,))[0]:
                best_link[r] = (d, n, owners[j])
        split_edges = set()
        added = 0
        for d, n, (i, seg) in sorted(best_link.values()):
            if i in split_edges:
                continue
            points = graph.edges[i][3]
            q = closest_on_segment(graph.nodes[n], points[seg], points[seg + 1])
            if dist(q, graph.nodes[n]) > limit:
                continue
            split_edges.add(i)
            m = graph.split(i, seg, q)
            graph.edges.append([n, m, MINOR, [graph.nodes[n], graph.nodes[m]], 0])
            added += 1
        if not added:
            return


def add_crossing(graph, name, points, road_class, limit=15.0):
    """Natural Earth'te olmayan geçiş: uçlar en yakın yol noktasına bağlanır (kenar gerekirse bölünür)."""
    ends = []
    for p in (points[0], points[-1]):
        found = graph.nearest_on_edges(p, (MOTORWAY, MAJOR, MINOR), limit)
        if found is None:
            print(f"  uyarı: {name} ucu yola {limit:.0f} stud'dan uzak, eklenmedi")
            return False
        _d, index, seg, q = found
        ends.append(graph.split(index, seg, q))
    line = [graph.nodes[ends[0]]] + list(points) + [graph.nodes[ends[1]]]
    graph.edges.append([ends[0], ends[1], road_class, line, FLAG_ADDED])
    print(f"  {name} eklendi")
    return True


# =============================================================================== bölgeler arası: feribot ve sınır kapıları

def inter_region_ferries(world, areas, regions):
    """Feribot hatlarını bölgelere dağıtır. Dönüş: bölge → [(sınıf, nokta listesi, bayrak)], geçitler [(a, b, nokta, tür)]."""
    lines = collections.defaultdict(list)
    gateways = []
    for road_class, coords, length in world.roads:
        if road_class != FERRY or length > MAX_FERRY_KM:
            continue
        pts = [tuple(p) for p in project_xy(coords)]
        ra = region_at(areas, *pts[0], PORT)
        rb = region_at(areas, *pts[-1], PORT)
        if ra is None or rb is None:
            continue
        if ra == rb:
            lines[ra].append((FERRY, pts, 0))
            continue
        half = polyline_length(pts) / 2
        walked = 0.0
        for i in range(len(pts) - 1):
            step = dist(pts[i], pts[i + 1])
            if walked + step >= half:
                t = (half - walked) / step if step > 0 else 0.0
                g = (pts[i][0] + (pts[i + 1][0] - pts[i][0]) * t, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * t)
                lines[ra].append((FERRY, pts[:i + 1] + [g], 0))
                lines[rb].append((FERRY, [g] + pts[i + 1:], 0))
                gateways.append((ra, rb, g, "ferry"))
                break
            walked += step
    for ra, rb, name, path, split_at, kind in rr.LINKS:
        if ra not in areas or rb not in areas:
            continue
        pts = [project(*p) for p in path]
        g = pts[split_at]
        lines[ra].append((FERRY if kind == "ferry" else MOTORWAY, pts[:split_at + 1], FLAG_ADDED))
        lines[rb].append((FERRY if kind == "ferry" else MOTORWAY, pts[split_at:], FLAG_ADDED))
        gateways.append((ra, rb, g, kind))
    order = {r.rid: r.order for r in regions}
    return lines, [(a, b, g, kind) if order[a] < order[b] else (b, a, g, kind) for a, b, g, kind in gateways]


def border_candidates(graph, area_self, area_other):
    """Komşu bölgenin karasına değen yol uçları (otoyol ve ana yol)."""
    inc = graph.incident()
    out = []
    bx0, bz0, bx1, bz1 = area_other.bounds
    for n, edge_ids in inc.items():
        if not any(graph.edges[i][2] in (MOTORWAY, MAJOR) for i in edge_ids):
            continue
        x, z = graph.nodes[n]
        if not (bx0 - 1 <= x <= bx1 + 1 and bz0 - 1 <= z <= bz1 + 1):
            continue
        if area_other.distance(x, z) < 0.6:
            out.append(n)
    return out


# =============================================================================== şehirler

def unity_names():
    rows = []
    with open(UNITY_CITIES, encoding="utf-8") as f:
        for row in csv.DictReader(f):
            rows.append((row["city"], row["iso2"], float(row["lng"]), float(row["lat"])))
    return rows


def name_tr(p, unity):
    iso, name = p["ADM0_A3"], p["NAME"]
    if (iso, name) in rr.NAME_TR:
        return rr.NAME_TR[(iso, name)]
    here = (p["LONGITUDE"], p["LATITUDE"])
    best = None
    for city, iso2, lon, lat in unity:
        if iso2 == p["ISO_A2"]:
            d = km(here, (lon, lat))
            if d < 25 and (best is None or d < best[0]):
                best = (d, city)
    if best:
        return best[1]
    text = (p.get("NAME_TR") or p.get("NAME_EN") or name).strip()
    text = text.replace("ș", "ş").replace("Ș", "Ş")  # Rumence ș ile Türkçe ş aynı harf; ț olduğu gibi kalır
    if iso == "JPN":
        text = text.translate(str.maketrans("ōūŌŪ", "ouOU"))
    return " ".join(text.split())


def name_en(p):
    iso, name = p["ADM0_A3"], p["NAME"]
    if (iso, name) in rr.NAME_EN:
        return rr.NAME_EN[(iso, name)]
    text = (p.get("NAME_EN") or name).strip()
    if iso == "JPN":
        text = text.translate(str.maketrans("ōūŌŪ", "ouOU"))
    return " ".join(text.split())


def matches(p, spec):
    name, _, lon = spec.partition("@")
    if name not in (p["NAME"], p.get("NAME_EN"), p.get("NAMEASCII")):
        return False
    return not lon or abs(p["LONGITUDE"] - float(lon)) < 0.5


def select_cities(region, world, areas):
    """Nüfusa göre, birbirinden uzak şehirler; region.must hep seçilir."""
    candidates = []
    for p in world.places:
        x, z = project(p["LONGITUDE"], p["LATITUDE"])
        if region_at(areas, x, z, CITY_LAND) != region.rid:
            continue
        if any(matches(p, spec) for spec in region.exclude):
            continue
        candidates.append(p)
    picked = []
    for spec in region.must:
        found = [p for p in candidates if matches(p, spec)]
        if not found:
            print(f"  uyarı: {spec} bulunamadı")
            continue
        best = max(found, key=lambda p: p["POP_MAX"])
        if best not in picked:
            picked.append(best)
    # Kalan yerler: nüfus × uzaklık çarpanı (seçilmiş şehirlere yakın olan geri düşer, boş bölgeler öne çıkar)
    rest = [p for p in candidates if p not in picked]
    nearest = [min([km((p["LONGITUDE"], p["LATITUDE"]), (q["LONGITUDE"], q["LATITUDE"])) for q in picked] or [1e9])
               for p in rest]
    reach = region.spacing_km * 2.5
    while len(picked) < region.count:
        best, best_score = None, 0.0
        for i, p in enumerate(rest):
            if nearest[i] < region.spacing_km:
                continue
            score = p["POP_MAX"] * min(1.0, nearest[i] / reach) ** 1.5
            if score > best_score:
                best, best_score = i, score
        if best is None:
            break
        chosen = rest[best]
        picked.append(chosen)
        here = (chosen["LONGITUDE"], chosen["LATITUDE"])
        nearest = [min(d, km(here, (p["LONGITUDE"], p["LATITUDE"]))) for d, p in zip(nearest, rest)]
    return picked


def city_weight(pop):
    return max(0.1, min(1.0, 0.1 + 0.9 * (math.log10(max(pop, 1e5)) - 5) / (math.log10(4e7) - 5)))


def roblox_city_links():
    sys.dont_write_bytecode = True  # Tools/__pycache__ (git'te) değişmesin
    try:
        import roblox_cities as rc
    except ImportError as error:  # build_city'nin gereksinimleri yoksa bağlantı kurulmaz
        print("  uyarı: roblox_cities yüklenemedi, cityMap boş:", error)
        return []
    return [(city.cid, ((city.bbox[0] + city.bbox[2]) / 2, (city.bbox[1] + city.bbox[3]) / 2)) for city in rc.CITIES]


# =============================================================================== bölge ağı (budama, sadeleştirme)

def edge_cost(edge):
    a, b, road_class, points, _flag = edge
    cost = polyline_length(points) * COST[road_class]
    return cost + (FERRY_PENALTY if road_class == FERRY else 0.0)


def attach_city(graph, p, main):
    """Şehri ana ağa bağlar: şehir merkezinde düğüm + en yakın yol noktasına bağlantı yolu. main: ana ağın düğümleri
    (güncellenir). Dönüş: (düğüm, uzaklık)."""
    found = graph.nearest_on_edges(p, (MOTORWAY, MAJOR, MINOR), 60.0, main)
    if found is None:
        raise SystemExit(f"şehir yola 60 stud'dan uzak: {p}")
    d, index, seg, q = found
    target = graph.split(index, seg, q)
    main.add(target)
    if d < 1.0:
        return target, d
    city = graph.add_node(p)
    main.add(city)
    graph.edges.append([city, target, MAJOR, [p, graph.nodes[target]], FLAG_CONNECTOR])
    return city, d


def shortest_paths(graph, terminals, pairs):
    adjacency = collections.defaultdict(list)
    for i, edge in enumerate(graph.edges):
        cost = edge_cost(edge)
        adjacency[edge[0]].append((edge[1], cost, i))
        adjacency[edge[1]].append((edge[0], cost, i))
    targets_of = collections.defaultdict(set)
    for u, v in pairs:
        targets_of[u].add(v)
    used = set()
    missing = []
    for u, targets in targets_of.items():
        source = terminals[u]
        goal = {terminals[v]: v for v in targets}
        best = {source: 0.0}
        via = {}
        heap = [(0.0, source)]
        remaining = set(goal)
        while heap and remaining:
            d, n = heapq.heappop(heap)
            if d > best.get(n, 1e18):
                continue
            remaining.discard(n)
            for m, cost, i in adjacency[n]:
                nd = d + cost
                if nd < best.get(m, 1e18):
                    best[m] = nd
                    via[m] = (n, i)
                    heapq.heappush(heap, (nd, m))
        for node, v in goal.items():
            if node not in best:
                missing.append((u, v))
                continue
            while node != source:
                node, i = via[node]
                used.add(i)
    return used, missing


def contract(graph, keep):
    """Ara düğümleri (derece 2, aynı sınıf ve bayrak) birleştirir: kenarlar kırık çizgi olur."""
    inc = graph.incident()

    def mergeable(n):
        ids = inc.get(n, [])
        if n in keep or len(ids) != 2 or ids[0] == ids[1]:
            return False
        e1, e2 = graph.edges[ids[0]], graph.edges[ids[1]]
        return e1[2] == e2[2] and e1[4] == e2[4]

    done = set()
    out = []
    for start in range(len(graph.nodes)):
        if start not in inc or mergeable(start):
            continue
        for first in inc[start]:
            if first in done:
                continue
            a, b, road_class, points, flag = graph.edges[first]
            line = list(points) if a == start else list(reversed(points))
            current = b if a == start else a
            done.add(first)
            while mergeable(current):
                nxt = [i for i in inc[current] if i not in done]
                if not nxt:
                    break
                i = nxt[0]
                done.add(i)
                ea, eb, _c, epoints, _f = graph.edges[i]
                seg = list(epoints) if ea == current else list(reversed(epoints))
                line += seg[1:]
                current = eb if ea == current else ea
            out.append([start, current, road_class, line, flag])
    # Yalnız ara düğümlerden oluşan halka (nadir): bir düğüm sabitlenir
    for i, edge in enumerate(graph.edges):
        if i not in done:
            out.append(list(edge))
    graph.edges = out


def split_loops(graph):
    edges = []
    for a, b, road_class, points, flag in graph.edges:
        if a == b:
            if len(points) < 4:
                continue
            k = len(points) // 2
            middle = graph.add_node(points[k])
            edges.append([a, middle, road_class, points[:k + 1], flag])
            edges.append([middle, b, road_class, points[k:], flag])
        else:
            edges.append([a, b, road_class, points, flag])
    graph.edges = edges


def compact(graph, keep):
    """Kullanılmayan düğümleri atar; eski → yeni düğüm eşlemesini döndürür."""
    used = sorted({n for e in graph.edges for n in e[:2]} | set(keep))
    remap = {old: new for new, old in enumerate(used)}
    graph.nodes = [graph.nodes[old] for old in used]
    graph.edges = [[remap[a], remap[b], c, p, f] for a, b, c, p, f in graph.edges]
    graph.index = {}
    return remap


# =============================================================================== ızgara ve çizgiler

class Frame:
    """Kırpıntı: minX/minZ 8'in katı, çeyrek stud'luk u16 koordinat."""

    def __init__(self, x0, z0, x1, z1):
        self.min_x = int(math.floor(x0 / CELL)) * CELL
        self.min_z = int(math.floor(z0 / CELL)) * CELL
        self.max_x = int(math.ceil(x1 / CELL)) * CELL
        self.max_z = int(math.ceil(z1 / CELL)) * CELL
        self.cols = (self.max_x - self.min_x) // CELL
        self.rows = (self.max_z - self.min_z) // CELL
        assert self.max_x - self.min_x < 16383 and self.max_z - self.min_z < 16383

    def box(self):
        return box(self.min_x, self.min_z, self.max_x, self.max_z)

    def q(self, p):
        qx = round((p[0] - self.min_x) * 4)
        qz = round((p[1] - self.min_z) * 4)
        assert 0 <= qx <= 65535 and 0 <= qz <= 65535, p
        return qx, qz

    def world(self, p):
        qx, qz = self.q(p)
        return self.min_x + qx / 4, self.min_z + qz / 4


def rasterize(frame, area, world, countries):
    """Ülke ızgarası: 0 deniz, 1 göl, ülke sırası + 1 (+128 bölgeye ait)."""
    w, h = frame.cols * SS, frame.rows * SS
    view = frame.box().buffer(CELL)

    def ring(coords):
        return [((x - frame.min_x) / CELL * SS, (z - frame.min_z) / CELL * SS) for x, z in coords]

    image = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(image)
    order = sorted(countries, key=lambda c: -world.countries[c][0].intersection(view).area)
    for iso in order:
        value = countries.index(iso) + 2
        for poly in iter_polys(world.countries[iso][0].intersection(view)):
            draw.polygon(ring(poly.exterior.coords), fill=value)
    for lake in world.lakes:
        if lake.intersects(view):
            for poly in iter_polys(lake.intersection(view)):
                draw.polygon(ring(poly.exterior.coords), fill=1)
                for hole in poly.interiors:
                    draw.polygon(ring(hole.coords), fill=0)  # göl adası (kara ülkesi bilinmez; deniz sayılmaz)
    owned_image = Image.new("L", (w, h), 0)
    owned_draw = ImageDraw.Draw(owned_image)
    for poly in iter_polys(area.owned.intersection(view)):
        owned_draw.polygon(ring(poly.exterior.coords), fill=1)
        for hole in poly.interiors:
            owned_draw.polygon(ring(hole.coords), fill=0)
    fine = np.array(image).reshape(frame.rows, SS, frame.cols, SS).transpose(0, 2, 1, 3).reshape(frame.rows, frame.cols, -1)
    owned_fine = np.array(owned_image).reshape(frame.rows, SS, frame.cols, SS).sum(axis=(1, 3))
    land_count = (fine >= 2).sum(axis=2)
    best = np.zeros((frame.rows, frame.cols), np.uint8)
    best_count = np.zeros((frame.rows, frame.cols), np.int32)
    for value in range(2, len(countries) + 2):
        count = (fine == value).sum(axis=2)
        better = count > best_count
        best[better] = value
        best_count[better] = count[better]
    lake = (fine == 1).sum(axis=2) > (fine == 0).sum(axis=2)
    out = np.where(land_count * 2 >= SS * SS, best, np.where(lake, 1, 0)).astype(np.uint8)
    owned = (owned_fine * 2 >= SS * SS) & (out >= 2)
    out[owned] += 128
    return out


def rle_rows(array):
    out = bytearray()
    for row in array:
        start, n = 0, len(row)
        while start < n:
            value = int(row[start])
            end = start + 1
            while end < n and row[end] == value and end - start < 255:
                end += 1
            out += struct.pack("<H", (value << 8) | (end - start))
            start = end
    return bytes(out)


def build_lines(frame, area, areas, world, regions):
    """[(tür, komşu, [(x, z) …])]"""
    view = frame.box()
    order = {r.rid: r.order for r in regions}
    lines = []
    # 2) ülke sınırları
    border_geoms = []
    for left, right, g in world.borders:
        if not g.intersects(view):
            continue
        for part in iter_lines(shapely.line_merge(g.intersection(view))):
            pts = simplify([tuple(p) for p in part.coords], LINE_SIMPLIFY)
            if polyline_length(pts) < 2:
                continue
            border_geoms.append(part)
            mid = part.interpolate(0.5, normalized=True)
            other = 0
            if area.owned.distance(mid) < 0.5:
                for rid, a in areas.items():
                    if rid != area.region.rid and a.owned.distance(mid) < 0.5:
                        other = order[rid]
            lines.append((2, other, pts))
    # 0) kıyı
    coast = area.land.boundary.intersection(view)
    for part in iter_lines(coast):
        if part.length < 12:
            continue
        pts = simplify([tuple(p) for p in part.coords], LINE_SIMPLIFY)
        if len(pts) >= 2:
            lines.append((0, 0, pts))
    # 1) göl kıyıları (~100 km²'den büyük göller)
    for lake in world.lakes:
        if lake.area < 500 or not lake.intersects(view):
            continue
        for part in iter_lines(lake.boundary.intersection(view)):
            pts = simplify([tuple(p) for p in part.coords], LINE_SIMPLIFY)
            if len(pts) >= 2 and polyline_length(pts) >= 4:
                lines.append((1, 0, pts))
    # 3) bölge kesimi: bölge karasının sınırı, kıyı ve ülke sınırı olmayan yerde
    edge = area.owned.boundary.difference(area.land.boundary.buffer(0.75))
    if border_geoms:
        edge = edge.difference(unary_union(border_geoms).buffer(0.75))
    for part in iter_lines(edge.intersection(view)):
        if part.length < 3:
            continue
        pts = simplify([tuple(p) for p in part.coords], LINE_SIMPLIFY)
        lines.append((3, 0, pts))
    return lines


# =============================================================================== çıktı

def write_chunks(folder, prefix, payload, note):
    text = base64.b64encode(payload).decode()
    count = 0
    for i in range(0, len(text), CHUNK):
        count += 1
        with open(os.path.join(folder, f"{prefix}{count}.luau"), "w", encoding="utf-8", newline="\n") as f:
            f.write("--!strict\n")
            f.write(f"-- ÜRETİLMİŞ DOSYA (roblox/tools/build_region_data.py) — elle değiştirmeyin. {note}\n")
            f.write("-- Kaynak: Natural Earth (kamu malı, naturalearthdata.com).\n")
            f.write(f'return "{text[i:i + CHUNK]}"\n')
    return count


def lua_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def num(value):
    text = f"{value:.2f}".rstrip("0").rstrip(".")
    return "0" if text in ("-0", "") else text


# =============================================================================== bölge kurulumu

class Built:
    pass


def build_region(region, world, areas, ferry_lines, gateway_points):
    """Ham ağ: kırpılmış yollar + feribotlar + eklenmiş geçişler."""
    area = areas[region.rid]
    raw, cuts = clip_roads(area, world)
    added = []
    for road_class, pts, flag in ferry_lines.get(region.rid, []):
        if flag:
            added.append((road_class, pts))
        else:
            raw.append([road_class, list(pts)])
    protected = {key(g) for g in gateway_points}
    graph = build_topology(raw, protected, cuts)
    for rid, name, points, kind in rr.CROSSINGS:
        if rid == region.rid:
            add_crossing(graph, name, [project(*p) for p in points], FERRY if kind == "ferry" else MOTORWAY)
    for road_class, pts in added:
        # bölgeler arası hat: kara ucu yola bağlanır, geçit ucu (deniz ortası) düğüm olarak kalır
        land_end, sea_end = (pts[0], pts[-1]) if key(pts[-1]) in protected else (pts[-1], pts[0])
        found = graph.nearest_on_edges(land_end, (MOTORWAY, MAJOR, MINOR), 15.0)
        if found is None:
            print("  uyarı: bölgeler arası hattın ucu yola uzak")
            continue
        _d, index, seg, q = found
        start = graph.split(index, seg, q)
        gate = graph.node(sea_end)
        line = [graph.nodes[start]] + (list(pts) if pts[0] == land_end else list(reversed(pts)))
        graph.edges.append([start, gate, road_class, line, FLAG_ADDED])
    return graph


def prepare_region(region, world, areas, graph, gateways):
    """Şehirleri seçip ağa bağlar, geçitlerin ağa bağlandığını denetler. gateways: [(id, komşu bölge, (x, z), tür)].
    Dönüş: Built (cities, gate_nodes, lost: ağa bağlanamayan geçitler — iki bölgeden de atılır)."""
    built = Built()
    built.region = region
    places = select_cities(region, world, areas)
    cities = []
    worst = 0.0
    roots = components(len(graph.nodes), graph.edges)
    biggest = collections.Counter(roots[n] for e in graph.edges for n in e[:2]).most_common(1)[0][0]
    main = {n for n in range(len(graph.nodes)) if roots[n] == biggest}
    for p in places:
        x, z = project(p["LONGITUDE"], p["LATITUDE"])
        node, d = attach_city(graph, (x, z), main)
        worst = max(worst, d)
        cities.append({"p": p, "node": node})
    print(f"  {len(cities)} şehir; şehir merkezinin yola uzaklığı en çok {worst:.1f} stud")
    gate_nodes = []
    for gid, other, point, kind in gateways:
        n = graph.index.get(key(point))
        if n is None:
            print(f"  uyarı: geçit {gid} ağda yok")
            continue
        gate_nodes.append((gid, other, n, kind))
    # geçitlerin (kopuk kalmış sınır yolları, uzak limanlı feribotlar) parçaları şehirlerin ağına bağlanır
    # (yalnız geçit düğümlerinden oluşan kısa sınır parçaları da köprülenebilsin diye korunan düğüm yok)
    bridge_components(graph, set(), 30.0, [n for _g, _o, n, _k in gate_nodes], cities[0]["node"])
    roots = components(len(graph.nodes), graph.edges)
    far_ports = [n for _g, _o, n, kind in gate_nodes if kind == "ferry" and roots[n] != roots[cities[0]["node"]]]
    if far_ports:  # limanı yollardan uzak feribot (ör. Oxelösund): liman yolu daha uzun olabilir
        bridge_components(graph, set(), 70.0, far_ports, cities[0]["node"])
        roots = components(len(graph.nodes), graph.edges)
    lost = {gid for gid, _o, n, _k in gate_nodes if roots[n] != roots[cities[0]["node"]]}
    if lost:
        print("  uyarı: ağa bağlanamayan geçitler (iki bölgeden de atılır):",
              [(gid, kind, [round(v, 2) for v in unproject(*graph.nodes[n])]) for gid, _o, n, kind in gate_nodes if gid in lost])
    built.cities_raw, built.gate_nodes, built.lost = cities, gate_nodes, lost
    return built


def finish_region(built, world, areas, graph, drop, links):
    """Yol seçimi, sadeleştirme, ızgara, çizgiler. drop: atılan geçitler (bütün bölgelerde)."""
    region = built.region
    area = areas[region.rid]
    unity = unity_names()
    cities = built.cities_raw
    gate_nodes = [g for g in built.gate_nodes if g[0] not in drop]
    terminals = [c["node"] for c in cities] + [n for _g, _o, n, _k in gate_nodes]
    points = np.array([graph.nodes[n] for n in terminals])
    pairs = set()
    tri = Delaunay(points)
    for simplex in tri.simplices:
        for i in range(3):
            u, v = int(simplex[i]), int(simplex[(i + 1) % 3])
            pairs.add((min(u, v), max(u, v)))
    # her geçit en yakın iki şehre de bağlansın
    city_tree = cKDTree(points[:len(cities)])
    for k in range(len(cities), len(terminals)):
        _d, near = city_tree.query(points[k], k=min(2, len(cities)))
        for j in np.atleast_1d(near):
            pairs.add((int(j), k))
    used, missing = shortest_paths(graph, terminals, pairs)
    for u, v in missing:
        print(f"  uyarı: yol yok: {u} → {v}")
    for i in used:
        graph.edges[i][4] |= FLAG_TRUNK
    keep_edges = [e for i, e in enumerate(graph.edges) if i in used or e[2] == MOTORWAY]
    graph.edges = keep_edges
    keep = set(terminals)
    # terminal içermeyen parçaları at
    roots = components(len(graph.nodes), graph.edges)
    good = {roots[n] for n in keep}
    graph.edges = [e for e in graph.edges if roots[e[0]] in good]
    # kısa çıkmazları buda (otoyol uçları): 25 stud'dan kısa, ucu terminal olmayan
    for _ in range(6):
        inc = graph.incident()
        drop = set()
        for n, ids in inc.items():
            if len(ids) == 1 and n not in keep and polyline_length(graph.edges[ids[0]][3]) < 25:
                drop.add(ids[0])
        if not drop:
            break
        graph.edges = [e for i, e in enumerate(graph.edges) if i not in drop]
    contract(graph, keep)
    split_loops(graph)
    for edge in graph.edges:
        edge[3] = simplify(edge[3], SIMPLIFY)
    remap = compact(graph, keep)
    for c in cities:
        c["node"] = remap[c["node"]]
    gate_nodes = [(gid, other, remap[n], kind) for gid, other, n, kind in gate_nodes]
    # bağlılık
    roots = components(len(graph.nodes), graph.edges)
    city_roots = collections.Counter(roots[c["node"]] for c in cities)
    if len(city_roots) > 1:
        print("  UYARI: şehirler tek parça değil:", [name_en(c["p"]) for c in cities if roots[c["node"]] != city_roots.most_common(1)[0][0]])
    built.connected = len(city_roots) == 1 and all(roots[n] in city_roots for _g, _o, n, _k in gate_nodes)

    # kırpıntı
    x0, z0, x1, z1 = area.owned.bounds
    xs = [p[0] for e in graph.edges for p in e[3]]
    zs = [p[1] for e in graph.edges for p in e[3]]
    margin = MARGIN
    while True:
        frame = Frame(min(x0 - margin, min(xs) - 2), min(z0 - margin, min(zs) - 2),
                      max(x1 + margin, max(xs) + 2), max(z1 + margin, max(zs) + 2))
        if (frame.rows <= BUDGET["rows"] and frame.cols <= BUDGET["cols"]) or margin <= 0:
            break
        margin -= 8
    built.frame = frame
    # ülkeler: önce bölgeninkiler
    view = frame.box()
    present = [iso for iso, (g, _tr, _en) in world.countries.items() if g.intersects(view) and g.intersection(view).area > 4]
    owned_isos = [iso for iso in present if area.owned.intersection(world.countries[iso][0]).area > 4]
    foreign_isos = [iso for iso in present if iso not in owned_isos]
    countries = sorted(owned_isos, key=lambda c: -world.countries[c][0].intersection(view).area) + \
        sorted(foreign_isos, key=lambda c: -world.countries[c][0].intersection(view).area)
    assert len(countries) <= 126, len(countries)
    built.countries = [(iso, world.countries[iso][1], world.countries[iso][2], iso in owned_isos) for iso in countries]
    built.raster = rasterize(frame, area, world, countries)
    built.lines = build_lines(frame, area, areas, world, rr.REGIONS)

    # şehir kayıtları
    built.cities = []
    for c in cities:
        p = c["p"]
        x, z = frame.world(graph.nodes[c["node"]])
        here = (p["LONGITUDE"], p["LATITUDE"])
        city_map = next((cid for cid, centre in links if km(here, centre) < 30), "")
        built.cities.append({
            "id": slug(name_en(p)), "nameTr": name_tr(p, unity), "nameEn": name_en(p), "country": p["ADM0_A3"],
            "x": x, "z": z, "pop": int(p["POP_MAX"]), "weight": city_weight(p["POP_MAX"]),
            "capital": p["FEATURECLA"] == "Admin-0 capital", "node": c["node"], "cityMap": city_map,
        })
    # Şehrin düğümünün hücresi kara olsun: kıyı şehirlerinin (Napoli, Venedik, Xiamen) merkezi 8 stud'luk (~5 km)
    # ızgarada denize düşebilir; o hücre şehrin ülkesine (bölgenin parçası) verilir.
    for c in built.cities:
        col, row = int((c["x"] - frame.min_x) // CELL), int((c["z"] - frame.min_z) // CELL)
        if built.raster[row, col] < 2 and c["country"] in countries:
            built.raster[row, col] = countries.index(c["country"]) + 2 + 128
            print(f"  {c['id']}: düğümün hücresi denizdeydi, kara yapıldı")
    built.cities.sort(key=lambda c: -c["pop"])
    built.gateways = [{"id": gid, "region": other, "node": n, "x": frame.world(graph.nodes[n])[0],
                       "z": frame.world(graph.nodes[n])[1], "kind": kind} for gid, other, n, kind in gate_nodes]
    built.graph = graph
    return built


def encode_graph(built):
    frame, graph = built.frame, built.graph
    out = bytearray(struct.pack("<II", len(graph.nodes), len(graph.edges)))
    for p in graph.nodes:
        out += struct.pack("<HH", *frame.q(p))
    points = 0
    for a, b, road_class, line, flag in graph.edges:
        inner = line[1:-1]
        points += len(inner)
        out += struct.pack("<HHBH", a, b, OUT_CLASS[road_class] | flag, len(inner))
        for p in inner:
            out += struct.pack("<HH", *frame.q(p))
    return bytes(out), points


def encode_lines(built):
    frame = built.frame
    out = bytearray(struct.pack("<I", len(built.lines)))
    for kind, other, pts in built.lines:
        out += struct.pack("<BBH", kind, other, len(pts))
        for p in pts:
            out += struct.pack("<HH", *frame.q(p))
    return bytes(out)


def write_region(built):
    region, frame = built.region, built.frame
    server_dir = os.path.join(ROBLOX, "src", "server", "RegionData", region.module)
    os.makedirs(server_dir, exist_ok=True)
    for old in os.listdir(server_dir):
        os.remove(os.path.join(server_dir, old))
    graph_bytes, point_count = encode_graph(built)
    built.point_count = point_count
    built.graph_chunks = write_chunks(server_dir, "Graph", graph_bytes,
                                      "Otoyol ağı: u32 N, u32 E; düğüm u16 qx, u16 qz; kenar u16 a, u16 b, u8 bayrak, u16 k, k × nokta.")
    land = rle_rows(built.raster)
    built.land_runs = len(land) // 2
    built.land_chunks = write_chunks(server_dir, "Land", land, "Arazi: satır satır RLE, u16 = değer<<8 | uzunluk.")
    built.line_chunks = write_chunks(server_dir, "Lines", encode_lines(built),
                                     "Çizgiler: u32 L; u8 tür, u8 komşu, u16 k, k × (u16 qx, u16 qz).")
    graph = built.graph
    lines = [
        "--!strict",
        "-- ÜRETİLMİŞ DOSYA (roblox/tools/build_region_data.py) — elle değiştirmeyin. Biçim: o dosyanın başı.",
        f"-- {region.name_tr} bölge haritası: şehirler durak, otobüsler otoyollarda. {ATTRIBUTION}",
        "-- Koordinatlar stud: X doğu, Z güney; bütün bölgeler aynı dünya izdüşümünde (projection). node: yol ağındaki düğüm (1'den).",
        "",
        "return table.freeze({",
        f'\tid = "{region.rid}",',
        f"\tnameTr = {lua_string(region.name_tr)},",
        f"\tnameEn = {lua_string(region.name_en)},",
        f"\torder = {region.order},",
        f'\tprojection = {{ kind = "mercator", studsPerRadian = {num(rr.STUDS_PER_RADIAN)}, lon0 = {num(rr.LON0)}, lat0 = {num(rr.LAT0)} }},',
        f"\tcell = {CELL},",
        f"\tcols = {frame.cols},",
        f"\trows = {frame.rows},",
        f"\tminX = {frame.min_x},",
        f"\tminZ = {frame.min_z},",
        f"\tmaxX = {frame.max_x},",
        f"\tmaxZ = {frame.max_z},",
        f"\tnodeCount = {len(graph.nodes)},",
        f"\tedgeCount = {len(graph.edges)},",
        f"\tpointCount = {point_count},",
        f"\tlineCount = {len(built.lines)},",
        f"\tgraphChunks = {built.graph_chunks},",
        f"\tlandChunks = {built.land_chunks},",
        f"\tlineChunks = {built.line_chunks},",
        "\tcountries = {",
    ]
    for iso, tr, en, owned in built.countries:
        lines.append(f'\t\t{{ iso = "{iso}", nameTr = {lua_string(tr)}, nameEn = {lua_string(en)}, owned = {"true" if owned else "false"} }},')
    lines.append("\t},")
    lines.append("\tcities = {")
    for c in built.cities:
        lines.append(
            f'\t\t{{ id = "{c["id"]}", nameTr = {lua_string(c["nameTr"])}, nameEn = {lua_string(c["nameEn"])}, '
            f'country = "{c["country"]}", x = {num(c["x"])}, z = {num(c["z"])}, pop = {c["pop"]}, '
            f'weight = {num(c["weight"])}, capital = {"true" if c["capital"] else "false"}, node = {c["node"] + 1}, '
            f'cityMap = "{c["cityMap"]}" }},'
        )
    lines.append("\t},")
    lines.append("\tgateways = {")
    for g in built.gateways:
        lines.append(
            f'\t\t{{ id = "{g["id"]}", region = "{g["region"]}", node = {g["node"] + 1}, x = {num(g["x"])}, '
            f'z = {num(g["z"])}, kind = "{g["kind"]}" }},'
        )
    # boş liste de (Kuzey Amerika) katı türde aynı biçimde görünsün
    lines.append("\t} :: { { id: string, region: string, node: number, x: number, z: number, kind: string } },")
    lines.append("})")
    with open(os.path.join(server_dir, "Meta.luau"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


# =============================================================================== önizleme

SEA = (150, 202, 222)
LAKE = (165, 212, 230)
FOREIGN = (214, 210, 202)
PALETTE = [(246, 239, 222), (234, 241, 222), (247, 230, 218), (229, 238, 233), (242, 232, 242), (239, 235, 214)]
ROAD_COLOUR = {0: (232, 140, 48), 1: (120, 100, 86), 2: (60, 120, 200)}


def font(size):
    for path in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def land_rgb(built):
    raster = built.raster
    n = len(built.countries)
    # komşu ülkelere farklı renk (açgözlü boyama)
    pairs = set()
    base = raster % 128
    for a, b in ((base[:, :-1], base[:, 1:]), (base[:-1, :], base[1:, :])):
        mask = (a != b) & (a >= 2) & (b >= 2)
        pairs |= set(zip(a[mask].tolist(), b[mask].tolist()))
    neighbours = collections.defaultdict(set)
    for a, b in pairs:
        neighbours[a].add(b)
        neighbours[b].add(a)
    colour = {}
    for v in sorted(range(2, n + 2), key=lambda v: -len(neighbours[v])):
        taken = {colour[m] for m in neighbours[v] if m in colour}
        colour[v] = next((i for i in range(len(PALETTE)) if i not in taken), 0)
    rgb = np.zeros(raster.shape + (3,), np.uint8)
    rgb[:] = SEA
    rgb[raster == 1] = LAKE
    for v in range(2, n + 2):
        rgb[raster == v] = FOREIGN
        rgb[raster == v + 128] = PALETTE[colour[v]]
    return rgb


def preview_region(built, path):
    frame = built.frame
    k = 0.25  # px / stud
    rgb = land_rgb(built)
    image = Image.fromarray(rgb).resize((int(frame.cols * CELL * k), int(frame.rows * CELL * k)), Image.NEAREST)
    draw = ImageDraw.Draw(image, "RGBA")

    def q(p):
        return (p[0] - frame.min_x) * k, (p[1] - frame.min_z) * k

    styles = {0: ((88, 150, 180, 255), 1), 1: ((88, 150, 180, 255), 1), 2: ((150, 130, 110, 220), 1), 3: ((200, 60, 60, 200), 1)}
    for kind, _other, pts in built.lines:
        colour, width = styles[kind]
        draw.line([q(p) for p in pts], fill=colour, width=width)
    graph = built.graph
    for wanted in (1, 0, 2):
        for a, b, road_class, line, flag in graph.edges:
            if OUT_CLASS[road_class] != wanted:
                continue
            colour = ROAD_COLOUR[wanted]
            width = 3 if wanted == 0 else 2 if wanted == 1 else 2
            draw.line([q(p) for p in line], fill=colour, width=width)
    label = font(13)
    for g in built.gateways:
        x, y = q((g["x"], g["z"]))
        draw.polygon([(x, y - 6), (x + 6, y), (x, y + 6), (x - 6, y)], fill=(200, 60, 160), outline=(40, 20, 40))
    for c in built.cities:
        x, y = q((c["x"], c["z"]))
        r = 3 + 5 * c["weight"]
        draw.ellipse([x - r, y - r, x + r, y + r], fill=(244, 182, 62) if not c["capital"] else (226, 90, 70),
                     outline=(58, 42, 30), width=2)
        draw.text((x + r + 2, y - 8), c["nameTr"], fill=(40, 30, 25), font=label, stroke_width=2, stroke_fill=(255, 255, 255))
    title = font(22)
    draw.text((12, 10), f"{built.region.name_tr} / {built.region.name_en}", fill=(40, 30, 25), font=title,
              stroke_width=3, stroke_fill=(255, 255, 255))
    image.save(path)


def preview_world(builts, world, path):
    k = 0.06
    x0 = min(b.frame.min_x for b in builts) - 600
    x1 = max(b.frame.max_x for b in builts) + 600
    z0 = min(b.frame.min_z for b in builts) - 600
    z1 = max(b.frame.max_z for b in builts) + 600
    width, height = int((x1 - x0) * k), int((z1 - z0) * k)
    image = Image.new("RGB", (width, height), SEA)
    draw = ImageDraw.Draw(image, "RGBA")

    def q(p):
        return (p[0] - x0) * k, (p[1] - z0) * k

    view = box(x0, z0, x1, z1)
    for g, _tr, _en in world.countries.values():
        for poly in iter_polys(g.intersection(view)):
            draw.polygon([q(p) for p in poly.exterior.coords], fill=(226, 222, 214))
    # bölge ızgaraları: bölgeye ait kara üstte (başka bölgenin yabancı karasını örter)
    for b in builts:
        rgb = land_rgb(b)
        mask = (b.raster >= 128).astype(np.uint8) * 255
        size = (max(1, int(b.frame.cols * CELL * k)), max(1, int(b.frame.rows * CELL * k)))
        tile = Image.fromarray(rgb).resize(size, Image.BOX)
        alpha = Image.fromarray(mask).resize(size, Image.BOX)
        image.paste(tile, (int((b.frame.min_x - x0) * k), int((b.frame.min_z - z0) * k)), alpha)
    for b in builts:
        for a_, b_, road_class, line, _flag in b.graph.edges:
            draw.line([q(p) for p in line], fill=ROAD_COLOUR[OUT_CLASS[road_class]] + (255,), width=1)
    label = font(11)
    for b in builts:
        draw.rectangle([q((b.frame.min_x, b.frame.min_z)), q((b.frame.max_x, b.frame.max_z))], outline=(60, 60, 60, 160))
        draw.text(q((b.frame.min_x + 40, b.frame.min_z + 40)), b.region.name_tr, fill=(30, 30, 30), font=font(16))
        for c in b.cities:
            x, y = q((c["x"], c["z"]))
            draw.ellipse([x - 2, y - 2, x + 2, y + 2], fill=(226, 90, 70))
            if c["weight"] >= 0.62:
                draw.text((x + 3, y - 6), c["nameTr"], fill=(30, 30, 30), font=label)
    # dünya kökeni ve ±25 000 stud sınırı
    ox, oy = q((0, 0))
    draw.line([(ox - 6, oy), (ox + 6, oy)], fill=(0, 0, 0))
    draw.line([(ox, oy - 6), (ox, oy + 6)], fill=(0, 0, 0))
    image.save(path)


# =============================================================================== ana akış

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--preview", help="önizleme resimlerinin klasörü")
    parser.add_argument("--fetch-only", action="store_true")
    parser.add_argument("--check", action="store_true", help="yalnız üretilmiş dosyaları denetle")
    parser.add_argument("regions", nargs="*")
    args = parser.parse_args()
    if args.check:
        raise SystemExit(0 if check_outputs() else 1)
    fetch()
    if args.fetch_only:
        return
    wanted = args.regions or [r.rid for r in rr.REGIONS]
    for rid in wanted:
        if rid not in rr.BY_ID:
            raise SystemExit(f"bilinmeyen bölge: {rid}")
    # komşu bölgeler de hesaplanır (geçitler iki yandan eşleşsin)
    involved = set(wanted)
    for ra, rb, *_rest in rr.LINKS:
        if ra in wanted or rb in wanted:
            involved |= {ra, rb}
    if "europe" in involved or "eastern_europe" in involved:
        involved |= {"europe", "eastern_europe"}
    regions = [r for r in rr.REGIONS if r.rid in involved]
    world = World(regions)
    areas = {r.rid: Area(r, world) for r in regions}
    for r in regions:
        a = areas[r.rid]
        print(f"{r.name_tr}: kara {a.owned.area / 1e6:.1f} M stud², sınırlar {[round(v) for v in a.owned.bounds]}")
    ferry_lines, ferry_gates = inter_region_ferries(world, areas, regions)
    gateway_points = collections.defaultdict(list)
    for a, b, g, _kind in ferry_gates:
        gateway_points[a].append(g)
        gateway_points[b].append(g)
    graphs = {}
    for r in regions:
        print(f"{r.name_tr}: ham ağ")
        graphs[r.rid] = build_region(r, world, areas, ferry_lines, gateway_points[r.rid])
        g = graphs[r.rid]
        print(f"  {len(g.nodes)} düğüm, {len(g.edges)} kenar")
    # sınır kapıları: iki bölgenin yol uçları eşleşir, ortak noktaya taşınır
    gateways = collections.defaultdict(list)
    order = {r.rid: r.order for r in regions}
    pairs = sorted({(a, b) for a, b, _g, _k in ferry_gates} | {("europe", "eastern_europe")} & {(a, b) for a in areas for b in areas})
    for ra, rb in pairs:
        found = []
        if ra in areas and rb in areas and areas[ra].owned.distance(areas[rb].owned) < 1.0:
            ga, gb = graphs[ra], graphs[rb]
            ca = border_candidates(ga, areas[ra], areas[rb])
            cb = border_candidates(gb, areas[rb], areas[ra])
            if ca and cb:
                tree = cKDTree(np.array([gb.nodes[n] for n in cb]))
                taken = set()
                for n in ca:
                    d, j = tree.query(ga.nodes[n])
                    if d < 1.5 and j not in taken:
                        taken.add(j)
                        point = ga.nodes[n]
                        m = cb[j]
                        move_node(gb, m, point)
                        found.append((point, "road"))
            print(f"{ra}–{rb}: {len(found)} sınır kapısı ({len(ca)} / {len(cb)} aday)")
        for a, b, g, kind in ferry_gates:
            if (a, b) == (ra, rb):
                found.append((g, kind))
        found.sort(key=lambda item: (round(item[0][1], 3), round(item[0][0], 3)))
        kept = []  # birbirine çok yakın sınır kapılarından biri (sınır boyunca kıvrılan yollar)
        for point, kind in found:
            if kind == "road" and any(k == "road" and dist(point, q) < 6 for q, k in kept):
                continue
            kept.append((point, kind))
        found = kept
        for i, (point, kind) in enumerate(found, 1):
            gid = f"{ra}_{rb}_{i:02d}"
            gateways[ra].append((gid, rb, point, kind))
            gateways[rb].append((gid, ra, point, kind))
    for g in graphs.values():
        g.index = {key(p): i for i, p in enumerate(g.nodes)}
    links = roblox_city_links()
    states = []
    for r in regions:
        print(f"{r.name_tr}: şehirler")
        states.append(prepare_region(r, world, areas, graphs[r.rid], gateways[r.rid]))
    drop = set().union(*(state.lost for state in states))
    builts = []
    for state in states:
        print(f"{state.region.name_tr}: ağ")
        builts.append(finish_region(state, world, areas, graphs[state.region.rid], drop, links))
    # şehir kimlikleri bütün bölgelerde tek
    seen = set()
    for b in builts:
        for c in b.cities:
            while c["id"] in seen:
                c["id"] += "_" + b.region.rid[:2]
            seen.add(c["id"])
    for b in builts:
        if b.region.rid not in wanted:
            continue
        write_region(b)
        report(b)
        if args.preview:
            os.makedirs(args.preview, exist_ok=True)
            path = os.path.join(args.preview, f"region_{b.region.rid}.png")
            preview_region(b, path)
            print("  önizleme:", path)
    if args.preview and len(builts) > 1:
        path = os.path.join(args.preview, "region_world.png")
        preview_world(builts, world, path)
        print("dünya önizlemesi:", path)


def move_node(graph, n, point):
    old = graph.nodes[n]
    graph.nodes[n] = (float(point[0]), float(point[1]))
    for edge in graph.edges:
        if edge[0] == n:
            edge[3][0] = graph.nodes[n]
        if edge[1] == n:
            edge[3][-1] = graph.nodes[n]
    graph.index.pop(key(old), None)
    graph.index[key(point)] = n


def report(b):
    f = b.frame
    graph = b.graph
    names = [c["nameTr"] for c in b.cities]
    print(f"{b.region.name_tr}: {f.max_x - f.min_x} × {f.max_z - f.min_z} stud ({f.cols} × {f.rows} hücre), "
          f"x {f.min_x}…{f.max_x}, z {f.min_z}…{f.max_z}")
    print(f"  ağ: {len(graph.nodes)} düğüm, {len(graph.edges)} kenar, {b.point_count} ara nokta; "
          f"sınıflar {dict(collections.Counter(OUT_CLASS[e[2]] for e in graph.edges))}")
    print(f"  arazi: {b.land_runs} RLE koşusu, {len(b.countries)} ülke; çizgi {len(b.lines)} "
          f"({dict(collections.Counter(kind for kind, _o, _p in b.lines))})")
    print(f"  modüller: {b.graph_chunks} yol + {b.land_chunks} arazi + {b.line_chunks} çizgi; geçit {len(b.gateways)}")
    print(f"  şehirler ({len(b.cities)}): {', '.join(names)}")
    checks = [("cols", f.cols, BUDGET["cols"]), ("rows", f.rows, BUDGET["rows"]), ("nodes", len(graph.nodes), BUDGET["nodes"]),
              ("edges", len(graph.edges), BUDGET["edges"]), ("graphChunks", b.graph_chunks, BUDGET["graph"]),
              ("landChunks", b.land_chunks, BUDGET["land"]), ("lineChunks", b.line_chunks, BUDGET["lines"])]
    over = [f"{label} {value} > {limit}" for label, value, limit in checks if value > limit]
    if not CITY_RANGE[0] <= len(b.cities) <= CITY_RANGE[1]:
        over.append(f"şehir {len(b.cities)} ∉ {CITY_RANGE}")
    bad = [c["nameTr"] for c in b.cities if not 1 <= len(c["nameTr"]) <= 26 or not 1 <= len(c["nameEn"]) <= 26]
    if bad:
        over.append(f"ad uzunluğu: {bad}")
    if not b.connected:
        over.append("ağ bağlı değil")
    print("  bütçe: " + ("UYGUN" if not over else "AŞILDI: " + ", ".join(over)))


# =============================================================================== denetim (--check)

def read_meta(path):
    """Meta.luau'nun düz alanları, ülkeler, şehirler ve geçitler (üretici biçimine göre)."""
    text = open(path, encoding="utf-8").read()
    meta = {}
    for k, v in re.findall(r"^\t(\w+) = (-?[\d.]+|\"[^\"]*\"),$", text, re.M):
        meta[k] = v.strip('"') if v.startswith('"') else float(v)
    def records(section):
        body = text.split(f"\t{section} = {{", 1)[1].split("\n\t}", 1)[0]
        out = []
        for line in re.findall(r"\{ (.*) \},", body):
            rec = {}
            for k, v in re.findall(r"(\w+) = (\"(?:[^\"\\]|\\.)*\"|true|false|-?[\d.]+)", line):
                rec[k] = v[1:-1] if v.startswith('"') else (v == "true") if v in ("true", "false") else float(v)
            out.append(rec)
        return out
    meta["countries"], meta["cities"], meta["gateways"] = records("countries"), records("cities"), records("gateways")
    return meta


def read_chunks(folder, prefix, count):
    parts = []
    for i in range(1, int(count) + 1):
        text = open(os.path.join(folder, f"{prefix}{i}.luau"), encoding="utf-8").read()
        body = re.search(r'^return "([A-Za-z0-9+/=]*)"$', text, re.M).group(1)
        assert len(body) <= CHUNK, f"{prefix}{i}: {len(body)} karakter"
        parts.append(body)
    assert not os.path.exists(os.path.join(folder, f"{prefix}{int(count) + 1}.luau")), f"fazla {prefix} parçası"
    return base64.b64decode("".join(parts))


def check_outputs():
    """Üretilmiş bölge verisini baştan çözer: biçim, bütçe, bağlılık, bölgeler arası geçitlerin eşleşmesi."""
    problems, gates, ids = [], collections.defaultdict(list), set()
    for region in rr.REGIONS:
        folder = os.path.join(ROBLOX, "src", "server", "RegionData", region.module)
        meta = read_meta(os.path.join(folder, "Meta.luau"))
        bad = []
        cols, rows, cell = int(meta["cols"]), int(meta["rows"]), int(meta["cell"])
        min_x, min_z = meta["minX"], meta["minZ"]
        span = (cols * cell * 4, rows * cell * 4)
        if meta["id"] != region.rid or min_x % CELL or min_z % CELL:
            bad.append("kimlik ya da hizalama")
        if max(abs(min_x), abs(min_z), abs(meta["maxX"]), abs(meta["maxZ"])) > 25000:
            bad.append("±25 000 stud dışında")
        # yol ağı
        data = read_chunks(folder, "Graph", meta["graphChunks"])
        n, e = struct.unpack_from("<II", data, 0)
        pos = 8
        nodes = [struct.unpack_from("<HH", data, pos + 4 * i) for i in range(n)]
        pos += 4 * n
        edges, points = [], 0
        for _ in range(e):
            a, b, flag, k = struct.unpack_from("<HHBH", data, pos)
            pos += 7
            pts = [struct.unpack_from("<HH", data, pos + 4 * i) for i in range(k)]
            pos += 4 * k
            points += k
            if a >= n or b >= n or a == b or flag & 3 == 3 or flag >= 32:
                bad.append(f"kenar {a}-{b} bayrak {flag}")
            if any(qx > span[0] or qz > span[1] for qx, qz in pts):
                bad.append("kenar noktası kırpıntı dışında")
            edges.append((a, b))
        if pos != len(data) or n != meta["nodeCount"] or e != meta["edgeCount"] or points != meta["pointCount"]:
            bad.append("yol ağı sayıları/uzunluğu tutmuyor")
        if any(qx > span[0] or qz > span[1] for qx, qz in nodes):
            bad.append("düğüm kırpıntı dışında")
        roots = components(n, edges)
        terminals = [int(c["node"]) - 1 for c in meta["cities"]] + [int(g["node"]) - 1 for g in meta["gateways"]]
        if len({roots[t] for t in terminals}) != 1:
            bad.append("şehirler/geçitler tek parça değil")
        for rec in meta["cities"] + meta["gateways"]:
            qx, qz = nodes[int(rec["node"]) - 1]
            if abs(min_x + qx / 4 - rec["x"]) > 0.01 or abs(min_z + qz / 4 - rec["z"]) > 0.01:
                bad.append(f"{rec['id']}: x, z düğümde değil")
        for c in meta["cities"]:
            if not re.fullmatch(r"[a-z0-9_]+", c["id"]) or c["id"] in ids:
                bad.append(f"şehir kimliği {c['id']}")
            ids.add(c["id"])
            if not (1 <= len(c["nameTr"]) <= 26 and 1 <= len(c["nameEn"]) <= 26) or not 0.1 <= c["weight"] <= 1:
                bad.append(f"şehir {c['id']}: ad ya da ağırlık")
        if not CITY_RANGE[0] <= len(meta["cities"]) <= CITY_RANGE[1]:
            bad.append(f"{len(meta['cities'])} şehir")
        for g in meta["gateways"]:
            gates[g["id"]].append((region.rid, g["region"], g["x"], g["z"], g["kind"]))
        # arazi
        data = read_chunks(folder, "Land", meta["landChunks"])
        runs = struct.unpack(f"<{len(data) // 2}H", data)
        row_sum, row_count, top = 0, 0, len(meta["countries"]) + 1
        for run in runs:
            value, length = run >> 8, run & 255
            if length == 0 or value % 128 > top or (value >= 128 and value % 128 < 2):
                bad.append(f"arazi değeri {value}/{length}")
                break
            row_sum += length
            if row_sum == cols:
                row_sum, row_count = 0, row_count + 1
            elif row_sum > cols:
                bad.append("arazi satırı taşıyor")
                break
        if row_count != rows or row_sum or len(data) % 2:
            bad.append(f"arazi {row_count} satır (beklenen {rows})")
        else:
            cells = np.repeat(np.array([run >> 8 for run in runs], np.uint8), [run & 255 for run in runs]).reshape(rows, cols)
            for c in meta["cities"]:
                if cells[int((c["z"] - meta["minZ"]) // meta["cell"]), int((c["x"] - meta["minX"]) // meta["cell"])] < 2:
                    bad.append(f"şehir {c['id']} denizde")
        # çizgiler
        data = read_chunks(folder, "Lines", meta["lineChunks"])
        count, pos = struct.unpack_from("<I", data, 0)[0], 4
        for _ in range(count):
            kind, other, k = struct.unpack_from("<BBH", data, pos)
            pos += 4 + 4 * k
            if kind > 3 or other > len(rr.REGIONS) or k < 2:
                bad.append(f"çizgi {kind}/{other}/{k}")
                break
        if pos != len(data) or count != meta["lineCount"]:
            bad.append("çizgi sayısı/uzunluğu tutmuyor")
        limits = [("cols", cols), ("rows", rows), ("nodes", n), ("edges", e), ("graph", meta["graphChunks"]),
                  ("land", meta["landChunks"]), ("lines", meta["lineChunks"])]
        bad += [f"{label} {int(v)} > {BUDGET[label]}" for label, v in limits if v > BUDGET[label]]
        print(f"{region.rid:15} {cols:4} × {rows:3} hücre, {n:5} düğüm, {e:5} kenar, {len(runs):6} RLE, "
              f"{len(meta['cities'])} şehir, {len(meta['gateways'])} geçit: " + ("UYGUN" if not bad else "; ".join(bad[:6])))
        problems += bad
    for gid, sides in gates.items():
        ok = len(sides) == 2 and sides[0][0] == sides[1][1] and sides[0][1] == sides[1][0] and \
            abs(sides[0][2] - sides[1][2]) < 0.01 and abs(sides[0][3] - sides[1][3]) < 0.01 and sides[0][4] == sides[1][4]
        if not ok:
            problems.append(f"geçit {gid} iki bölgede eşleşmiyor: {sides}")
    print(f"geçitler: {len(gates)}; " + ("hepsi eşleşiyor" if not any(p.startswith("geçit") for p in problems) else ""))
    print("DENETİM: " + ("UYGUN" if not problems else f"{len(problems)} sorun"))
    return not problems


if __name__ == "__main__":
    main()
