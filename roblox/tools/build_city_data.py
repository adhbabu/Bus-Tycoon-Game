#!/usr/bin/env python3
"""
Roblox sürümünün şehir verisi: şehrin city.bytes dosyasından ve OpenFreeMap vektör döşemelerinden (veri ©
OpenStreetMap katkıcıları, ODbL) Roblox'un okuyacağı Luau modüllerini üretir. Şehir listesi roblox/tools/roblox_cities.py:
Türkiye'nin on şehri gerçek oyunun haritasından (Assets/StreamingAssets/Cities/<kimlik>/city.bytes; durak adlarındaki
birkaç düzeltme roblox_cities.STOP_NAMES'te, 60'ın altında duraklı şehirlerin Roblox'a özel ek durakları
roblox_cities.EXTRA_STOPS), Avrupa ve dünya şehirleri roblox/tools/build_world_city.py'nin önbelleğe
(Tools/.cache/roblox-cities/<kimlik>/city.bytes) ürettiği dosyadan.

Ölçek: 1 stud = 8 metre. Dünya: X doğu, Z güney (kuzey −Z); şehir merkezi (0, 0).

Üretilenler (hepsi sunucuda durur; istemciye yalnız etkin şehrin Meta modülü kopyalanır: server/Lib/CityBoot.luau):
  src/server/Data/<Şehir>/Meta.luau       durak, ünlü mekân, garaj yerleri, sınırlar (etkin şehirde istemci de okur)
  src/server/Data/<Şehir>/Graph<n>.luau   yol ağı (yalnız sunucu): düğümler + kenarlar, base64
  src/server/Data/<Şehir>/Land<n>.luau    arazi sınıfları (4 studluk hücre), satır satır RLE, base64
  src/server/Data/<Şehir>/Build<n>.luau   bina yoğunluğu ve yüksekliği (4 studluk hücre), RLE, base64
Biçimler shared/Util/CityCodec.luau ile aynı (testler: tests/run.luau).

Yol ağı sadeleştirilir: oyunun 128 bin düğümlü ağı (çift şeritli yollar, bağlantı kolları) kalın çizilip inceltilir
(iskelet), tek çizgili ~sade bir ağa döner; kısa çıkmazlar budanır, en büyük bağlı parça kalır. Duraklar en yakın yola
oturtulur (gerekirse kenar bölünür); oturduğu yol noktası suyun üstündeyse (göl kıyısındaki yer adı, iskele) durak
atılır (yeni şehirlerde, roblox_cities.REFINED: en yakın karadaki yol noktasına oturur). Garaj yerleri: ana yol
kenarında, boş arazide, birbirinden uzak noktalar.

Kenar bayrağı: yol sınıfı (0 ana, 1 ara, 2 mahalle) | 4 köprü (ortası suyun üstünde; yeni şehirlerde yola dik iki yanı da
suda) | 8 su altı tüneli (yeni şehirlerde; yol ağında kalır, çizilmez).

Kullanım: python3 roblox/tools/build_city_data.py [--city <kimlik>] [--preview önizleme.png]   (kimlikler: roblox_cities.py;
          varsayılan istanbul)
          (Avrupa ve dünya şehirlerinde önce: python3 roblox/tools/build_world_city.py <kimlik>)
Gereksinim: mapbox-vector-tile, Pillow, numpy, scikit-image; döşemeler Tools/.cache/tiles önbelleğinde yoksa internet.
"""
import argparse
import base64
import collections
import math
import os
import struct
import sys
import unicodedata

import numpy as np
from PIL import Image, ImageDraw
from skimage.morphology import skeletonize

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(REPO, "Tools"))
import build_city as bc  # noqa: E402
import roblox_cities as rc  # noqa: E402

ROBLOX = os.path.join(REPO, "roblox")
SCALE = 8.0  # metre / stud
CELL = 4  # arazi hücresi (stud) = Roblox arazi vokseli
CHUNK = 120000  # modül başına base64 karakteri (4'ün katı; Roblox betik sınırı 200 bin)
DEPOTS = 16
ROAD_WIDTH_PX = {0: 5, 1: 4, 2: 3}  # iskelet öncesi çizim kalınlığı (1 px = 1 stud): çift şeritler birleşsin
SPUR_PX = 12  # bundan kısa çıkmazlar budanır
SIMPLIFY = 2.2  # Douglas–Peucker toleransı (stud)
PLOT_WIDTH, PLOT_DEPTH, PLOT_OFFSET = 32, 46, 27  # garaj arsası (yol boyunca × derinlik) ve merkezinin yola uzaklığı
BRIDGE_SIDE = 6  # köprü yan sınaması: kenarın ortasından yola dik bu kadar (stud) iki yanda da su aranır
TUNNEL_WIDTH_PX = 12  # su altı tüneli çizgisinin kalınlığı (stud): sadeleşmiş yol tünelin birkaç stud yanından geçebilir
LAND_SNAP_MAX = 120  # suyun üstüne düşen durak en çok bu kadar (stud) uzaktaki karadaki yol noktasına taşınır
BRIDGE, TUNNEL = 4, 8  # kenar bayrakları (yol sınıfının üstünde)

CITY_MODULE = rc.MODULE  # istanbul → Istanbul, izmir → Izmir, …, berlin → Berlin, new_york → NewYork
# Bütçe: oyunun parça bütçeleri İstanbul ölçeğine göre (aşılırsa uyarı yazılır)
BUDGET = {"cols": 1260, "rows": 700, "nodes": 13665, "edges": 17455, "graph": 2, "land": 3, "build": 4}
STOP_RANGE = (60, 110)
STOP_NAME_MAX = 26
# Ek duraklarda (roblox_cities.EXTRA_STOPS) alınmayan, tek başına genel sözcük olan mahalle adları
# (kurum adı TOKİ de)
GENERIC_EXTRA_NAMES = {"Anadolu", "Aşağı", "Bahar", "Çay", "Eğitim", "Hastane", "Merkez", "Orta", "Okul", "Ova", "Pazar",
                       "Sanayi", "Selamet", "TOKİ", "Ulu", "Yeni", "Yeşil", "Yukarı"}
# Ek durakların seçim turları: (en az aralık m, en büyük yer türü). Önce ilçe ve mahalleler 800, 600, 450 m arayla (Unity:
# 1000 m), hedefe yine varılmadıysa şehrin kenarındaki köyler (village) 800 m arayla.
EXTRA_PASSES = ((800, 3), (600, 3), (450, 3), (800, 4))
MAX_ID = 24  # durak kimliğinin en uzun boyu: sunucunun Guard.MAX_ID_LENGTH'i (daha uzunu hat isteğinde düşer)


def read_city(cid, folder):
    """folder: city.bytes'ın klasörü (roblox_cities.source_dir)."""
    data = open(os.path.join(folder, "city.bytes"), "rb").read()
    offset = 0

    def rd(fmt):
        nonlocal offset
        value = struct.unpack_from("<" + fmt, data, offset)
        offset += struct.calcsize("<" + fmt)
        return value

    def rs():
        nonlocal offset
        (n,) = rd("H")
        text = data[offset:offset + n].decode()
        offset += n
        return text

    assert data[:4] == b"BTCY"
    offset = 4
    rd("H")
    name = rs()
    rd("dd")
    xmin, zmin, xmax, zmax = rd("ffff")
    stops = []
    for _ in range(rd("H")[0]):
        stop_name = rs()
        x, z, weight, _node = rd("fffi")
        stops.append((stop_name, x, z, weight))
    landmarks = []
    for _ in range(rd("H")[0]):
        landmark_name = rs()
        (kind,) = rd("B")
        x, z, fame = rd("fff")
        landmarks.append((landmark_name, kind, x, z, fame))
    nodes = [rd("ff") for _ in range(rd("i")[0])]
    edges = [rd("iiB") for _ in range(rd("i")[0])]
    return name, (xmin, zmin, xmax, zmax), stops, landmarks, nodes, edges


def slug(text):
    table = str.maketrans("çğıöşüâîûÇĞİÖŞÜ", "cgiosuaiuCGIOSU")
    # Avrupa adları: ß/æ/ø/œ açılır, aksanlar atılır (é → e); kimlik yalnız ASCII harf, rakam ve "_"
    wide = str.maketrans({"ß": "ss", "æ": "ae", "Æ": "AE", "ø": "o", "Ø": "O", "œ": "oe", "Œ": "OE", "ł": "l", "Ł": "L"})
    text = unicodedata.normalize("NFKD", text.translate(table).translate(wide))
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    out = "".join(ch if ch.isascii() and ch.isalnum() else "_" for ch in text.lower())
    return "_".join(part for part in out.split("_") if part)


def stop_id(name, used):
    """Durağın tekil kimliği: slug, en çok MAX_ID karakter (sözcük sınırında kısaltılır), çakışırsa _2, _3…"""
    base = slug(name) or "durak"
    if len(base) > MAX_ID:
        cut = base.rfind("_", 0, MAX_ID + 1)
        base = base[:cut] if cut > 0 else base[:MAX_ID]
    sid, n = base, 2
    while sid in used:
        suffix = f"_{n}"
        sid = base[: MAX_ID - len(suffix)].rstrip("_") + suffix
        n += 1
    used.add(sid)
    return sid


class Grid:
    """Dünya (stud) ↔ ızgara. Kökeni hücreye hizalı; satır 0 kuzey (en küçük Z), sütun 0 batı."""

    def __init__(self, bounds_m):
        xmin, zmin, xmax, zmax = bounds_m
        self.x0 = -math.ceil(-xmin / SCALE / CELL) * CELL
        self.x1 = math.ceil(xmax / SCALE / CELL) * CELL
        self.z0 = -math.ceil(zmax / SCALE / CELL) * CELL  # kuzey (metrede +z) → −Z
        self.z1 = math.ceil(-zmin / SCALE / CELL) * CELL
        self.cols = (self.x1 - self.x0) // CELL
        self.rows = (self.z1 - self.z0) // CELL
        self.width = self.x1 - self.x0  # ince ızgara: 1 px = 1 stud
        self.height = self.z1 - self.z0

    def world(self, x_m, z_m):
        return x_m / SCALE, -z_m / SCALE

    def px(self, x_m, z_m):
        wx, wz = self.world(x_m, z_m)
        return wx - self.x0, wz - self.z0


def land_classes(city, grid, layers):
    """Sınıf haritası (hücre): 0 kara 1 konut 2 çim 3 park 4 orman 5 kamu 6 su 7 kum."""
    scale = 2  # iki kat çözünürlükte çizilip çoğunlukla küçültülür: kıyılar daha doğru
    w, h = grid.cols * scale, grid.rows * scale
    image = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(image)

    def p(g):
        mx, mz = city.meters(g)
        x, y = grid.px(mx, mz)
        return x / CELL * scale, y / CELL * scale

    def polygons(layer, predicate, value):
        for kind, parts, props in layers.get(layer, []):
            if not kind.endswith("Polygon") or not predicate(props):
                continue
            for polygon in parts:
                outer = [p(q) for q in polygon[0]]
                xs = [q[0] for q in outer]
                ys = [q[1] for q in outer]
                if max(xs) < 0 or min(xs) > w or max(ys) < 0 or min(ys) > h:
                    continue
                if value == 6 and (max(xs) - min(xs)) * (max(ys) - min(ys)) < 6:
                    continue  # havuz, çeşme
                draw.polygon(outer, fill=value)
                for hole in polygon[1:]:
                    draw.polygon([p(q) for q in hole], fill=0)

    polygons("landuse", lambda q: q.get("class") in ("residential", "suburb", "neighbourhood"), 1)
    polygons("landcover", lambda q: q.get("class") in ("grass", "farmland", "wetland"), 2)
    polygons("landcover", lambda q: q.get("class") == "wood", 4)
    polygons("park", lambda q: True, 3)
    polygons("landuse", lambda q: q.get("class") in ("cemetery", "stadium", "pitch", "university", "school", "hospital"), 5)
    polygons("water", lambda q: True, 6)
    fine = np.array(image).reshape(grid.rows, scale, grid.cols, scale).transpose(0, 2, 1, 3).reshape(grid.rows, grid.cols, -1)
    # Çoğunluk; su en az yarısını kaplıyorsa su
    land = np.zeros((grid.rows, grid.cols), np.uint8)
    for value in range(7):
        count = (fine == value).sum(axis=2)
        land[count >= 2] = value
    water = (fine == 6).sum(axis=2) >= 2
    land[water] = 6
    # Kum: denize komşu boş kara / çim
    sea = land == 6
    near = np.zeros_like(sea)
    near[1:, :] |= sea[:-1, :]
    near[:-1, :] |= sea[1:, :]
    near[:, 1:] |= sea[:, :-1]
    near[:, :-1] |= sea[:, 1:]
    land[near & ((land == 0) | (land == 2))] = 7
    return land


def building_cells(city, grid, layers):
    """Bina yoğunluğu (0..3) ve yüksekliği (0..3), hücre başına: değer = yoğunluk | yükseklik << 2."""
    cover = Image.new("L", (grid.width, grid.height), 0)
    height = Image.new("L", (grid.width, grid.height), 0)
    draw_cover, draw_height = ImageDraw.Draw(cover), ImageDraw.Draw(height)
    count = 0
    for kind, parts, props in layers.get("building", []):
        if not kind.endswith("Polygon"):
            continue
        tall = props.get("render_height") or 8
        try:
            tall = float(tall)
        except (TypeError, ValueError):
            tall = 8.0
        for polygon in parts:
            outer = [grid.px(*city.meters(q)) for q in polygon[0]]
            if len(outer) < 3:
                continue
            draw_cover.polygon(outer, fill=1)
            draw_height.polygon(outer, fill=int(max(1, min(255, tall))))
            count += 1
    cov = np.array(cover, np.float32).reshape(grid.rows, CELL, grid.cols, CELL).mean(axis=(1, 3))
    hgt = np.array(height).reshape(grid.rows, CELL, grid.cols, CELL).max(axis=(1, 3))
    density = np.digitize(cov, [0.08, 0.25, 0.5]).astype(np.uint8)
    level = np.digitize(hgt, [10, 20, 40]).astype(np.uint8)
    level[density == 0] = 0
    return (density | (level << 2)).astype(np.uint8), count


def road_rasters(grid, nodes, edges):
    mask = Image.new("L", (grid.width, grid.height), 0)
    klass = Image.new("L", (grid.width, grid.height), 0)
    draw_mask, draw_class = ImageDraw.Draw(mask), ImageDraw.Draw(klass)
    pts = [grid.px(x, z) for x, z in nodes]
    for wanted in (2, 1, 0):
        width = ROAD_WIDTH_PX[wanted]
        r = width / 2
        for a, b, k in edges:
            if k != wanted:
                continue
            pa, pb = pts[a], pts[b]
            draw_mask.line([pa, pb], fill=1, width=width)
            draw_class.line([pa, pb], fill=wanted + 1, width=width)
            for q in (pa, pb):
                draw_mask.ellipse([q[0] - r, q[1] - r, q[0] + r, q[1] + r], fill=1)
                draw_class.ellipse([q[0] - r, q[1] - r, q[0] + r, q[1] + r], fill=wanted + 1)
    return np.array(mask, bool), np.array(klass)


def skeleton_chains(mask):
    """İskelet pikselleri → (kavşak kümeleri, zincirler). Zincir: (kümeA, kümeB, [(x, y) …])."""
    skeleton = skeletonize(mask)
    h, w = skeleton.shape
    index = -np.ones((h + 2, w + 2), np.int32)
    ys, xs = np.nonzero(skeleton)
    index[ys + 1, xs + 1] = np.arange(len(ys))
    n = len(ys)
    neighbours = [None] * n
    for i in range(n):
        y, x = int(ys[i]) + 1, int(xs[i]) + 1
        found = []
        for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
            j = index[y + dy, x + dx]
            if j >= 0:
                found.append(int(j))
        for dy, dx in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            j = index[y + dy, x + dx]
            # çapraz komşu yalnız dik komşu üzerinden bağlı değilse (küçük üçgenler oluşmasın)
            if j >= 0 and index[y + dy, x] < 0 and index[y, x + dx] < 0:
                found.append(int(j))
        neighbours[i] = found
    junction = [len(neighbours[i]) != 2 for i in range(n)]

    parent = list(range(n))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for i in range(n):
        if junction[i]:
            for j in neighbours[i]:
                if junction[j]:
                    ra, rb = find(i), find(j)
                    if ra != rb:
                        parent[ra] = rb
    members = collections.defaultdict(list)
    for i in range(n):
        if junction[i]:
            members[find(i)].append(i)
    cluster_of = {}
    centroids = []
    for root, items in members.items():
        cid = len(centroids)
        centroids.append((float(np.mean([xs[i] for i in items])) + 0.5, float(np.mean([ys[i] for i in items])) + 0.5))
        for i in items:
            cluster_of[i] = cid

    chains = []
    visited = set()
    for start in range(n):
        if not junction[start]:
            continue
        for first in neighbours[start]:
            if (start, first) in visited:
                continue
            path = [start, first]
            previous, current = start, first
            while not junction[current]:
                nxt = neighbours[current][0] if neighbours[current][0] != previous else neighbours[current][1]
                previous, current = current, nxt
                path.append(current)
            visited.add((start, first))
            visited.add((path[-1], path[-2]))
            a, b = cluster_of[start], cluster_of[path[-1]]
            if a == b and len(path) < 10:
                continue  # kavşak içi küçük ilmek
            interior = [(float(xs[i]) + 0.5, float(ys[i]) + 0.5) for i in path[1:-1]]
            chains.append((a, b, interior))
    return centroids, chains


def prune(centroids, chains):
    """Kısa çıkmazları buda, en büyük bağlı parçayı tut."""
    for _ in range(4):
        degree = collections.Counter()
        for a, b, _interior in chains:
            degree[a] += 1
            degree[b] += 1
        kept = []
        for a, b, interior in chains:
            dead_end = degree[a] == 1 or degree[b] == 1
            if dead_end and len(interior) + 1 < SPUR_PX:
                continue
            kept.append((a, b, interior))
        if len(kept) == len(chains):
            break
        chains = kept
    adjacency = collections.defaultdict(list)
    for i, (a, b, _interior) in enumerate(chains):
        adjacency[a].append(b)
        adjacency[b].append(a)
    seen = {}
    best = None
    for start in adjacency:
        if start in seen:
            continue
        queue, component = [start], [start]
        seen[start] = start
        while queue:
            node = queue.pop()
            for other in adjacency[node]:
                if other not in seen:
                    seen[other] = start
                    queue.append(other)
                    component.append(other)
        if best is None or len(component) > len(best):
            best = component
    keep = set(best)
    return [chain for chain in chains if chain[0] in keep and chain[1] in keep]


def simplify(points, tolerance):
    if len(points) < 3:
        return points
    stack = [(0, len(points) - 1)]
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    while stack:
        i, j = stack.pop()
        ax, ay = points[i]
        bx, by = points[j]
        dx, dy = bx - ax, by - ay
        length = math.hypot(dx, dy)
        worst, at = -1.0, -1
        for k in range(i + 1, j):
            px, py = points[k][0] - ax, points[k][1] - ay
            d = abs(px * dy - py * dx) / length if length > 1e-9 else math.hypot(px, py)
            if d > worst:
                worst, at = d, k
        if worst > tolerance:
            keep[at] = True
            stack.append((i, at))
            stack.append((at, j))
    return [p for p, flag in zip(points, keep) if flag]


def build_graph(grid, nodes, edges, land):
    mask, klass = road_rasters(grid, nodes, edges)
    centroids, chains = skeleton_chains(mask)
    chains = prune(centroids, chains)
    out_nodes, out_edges = [], []
    node_of_cluster = {}

    def cluster_node(cid):
        if cid not in node_of_cluster:
            node_of_cluster[cid] = len(out_nodes)
            out_nodes.append(centroids[cid])
        return node_of_cluster[cid]

    for a, b, interior in chains:
        votes = collections.Counter()
        for x, y in interior:
            value = klass[min(grid.height - 1, int(y)), min(grid.width - 1, int(x))]
            if value:
                votes[int(value) - 1] += 1
        road_class = votes.most_common(1)[0][0] if votes else 2
        points = simplify([centroids[a]] + interior + [centroids[b]], SIMPLIFY)
        ids = [cluster_node(a)]
        for point in points[1:-1]:
            ids.append(len(out_nodes))
            out_nodes.append(point)
        ids.append(cluster_node(b))
        for i in range(len(ids) - 1):
            if ids[i] != ids[i + 1]:
                out_edges.append([ids[i], ids[i + 1], road_class])
    # px → dünya (stud)
    world_nodes = [(x + grid.x0, y + grid.z0) for x, y in out_nodes]
    return world_nodes, out_edges, klass


def cell_class(grid, land, x, z):
    c = min(grid.cols - 1, max(0, int((x - grid.x0) // CELL)))
    r = min(grid.rows - 1, max(0, int((z - grid.z0) // CELL)))
    return int(land[r, c])


def snap_stops(grid, stops, nodes, edges, land=None):
    """Durakları en yakın yola oturt: uç 5 studdan yakınsa o düğüm, değilse kenarı böl. land verilirse (yeni şehirler)
    oturduğu nokta suyun üstüne düşen durak en yakın karadaki yol noktasına (en çok LAND_SNAP_MAX stud) taşınır."""
    result = []
    worst = 0.0
    for name, x_m, z_m, weight in stops:
        sx, sz = grid.world(x_m, z_m)
        found = []
        for index, (a, b, _k) in enumerate(edges):
            ax, az = nodes[a]
            bx, bz = nodes[b]
            dx, dz = bx - ax, bz - az
            length2 = dx * dx + dz * dz
            t = 0.0 if length2 < 1e-9 else max(0.0, min(1.0, ((sx - ax) * dx + (sz - az) * dz) / length2))
            px, pz = ax + dx * t, az + dz * t
            found.append((math.hypot(sx - px, sz - pz), index, t, px, pz))
        best = min(found)
        if land is not None and cell_class(grid, land, best[3], best[4]) == 6:
            dry = [entry for entry in sorted(found) if entry[0] <= LAND_SNAP_MAX and cell_class(grid, land, entry[3], entry[4]) != 6]
            if dry:
                print(f"  durak karaya taşındı: {name} ({best[0]:.0f} → {dry[0][0]:.0f} stud)")
                best = dry[0]
        d, index, t, px, pz = best
        worst = max(worst, d)
        a, b, k = edges[index]

        def usable(end):  # yakındaki uç düğüm (yeni şehirlerde: suyun üstünde değilse)
            close = math.hypot(px - nodes[end][0], pz - nodes[end][1]) < 5
            return close and (land is None or cell_class(grid, land, *nodes[end]) != 6)

        if usable(a):
            node = a
        elif usable(b):
            node = b
        else:
            node = len(nodes)
            nodes.append((px, pz))
            edges[index] = [a, node, k]
            edges.append([node, b, k])
        result.append((name, weight, node))
    return result, worst


def extra_stops(cid, city, grid, land, layers, stops, nodes, target):
    """Roblox'a özel ek duraklar (roblox_cities.EXTRA_STOPS): döşemelerdeki yer adlarından, Unity'nin seçimiyle aynı yer
    türleri ve sırayla (build_city.build_stops), ama daha sık aralıkla; suyun üstündekiler, kenar payındakiler, yola
    900 m'den uzak olanlar, durak adıyla çakışanlar ve tek başına genel sözcük olan adlar alınmaz."""
    fixes = rc.STOP_NAMES.get(cid, {})
    x0, z0, x1, z1 = city.bounds_m()
    order_of = {"town": 0, "suburb": 1, "quarter": 2, "neighbourhood": 3, "village": 4}
    road = np.array(nodes, np.float64)
    names = {stop[0] for stop in stops}
    candidates = []
    for kind, parts, props in layers.get("place", []):
        if kind != "Point" or props.get("class") not in order_of:
            continue
        name = props.get("name:tr") or props.get("name")
        name = bc.NAME_FIXES.get(name, name)
        name = fixes.get(name, name)
        if not name or len(name) > STOP_NAME_MAX or name in GENERIC_EXTRA_NAMES:
            continue
        x, z = city.meters(parts[0])
        if not (x0 + 600 < x < x1 - 600 and z0 + 600 < z < z1 - 600):
            continue
        if cell_class(grid, land, *grid.world(x, z)) == 6:
            continue
        if float(np.min(np.hypot(road[:, 0] - x, road[:, 1] - z))) > 900:
            continue
        candidates.append((order_of[props["class"]], props.get("rank", 30), name, x, z))
    candidates.sort()
    added = []
    for spacing, max_order in EXTRA_PASSES:
        for order, rank, name, x, z in candidates:
            if len(stops) + len(added) >= target:
                break
            if order > max_order or name in names or any(math.hypot(x - s[1], z - s[2]) < spacing for s in stops + added):
                continue
            weight = (1.0, 0.65, 0.5, 0.4, 0.3)[order] * (1.0 - min(rank, 30) / 90)
            added.append((name, x, z, round(weight, 3)))
            names.add(name)
    print(f"ek durak: {len(added)} ({', '.join(entry[0] for entry in added)})")
    return stops + added


def tunnel_mask(city, grid, layers):
    """Tünel (OSM brunnel=tunnel) olan ana, ara ve mahalle yolları, 1 px = 1 stud."""
    mask = Image.new("L", (grid.width, grid.height), 0)
    draw = ImageDraw.Draw(mask)
    for kind, parts, props in layers.get("transportation", []):
        if props.get("brunnel") != "tunnel" or props.get("class") not in bc.GRAPH_CLASSES or not kind.endswith("LineString"):
            continue
        for line in parts:
            draw.line([grid.px(*city.meters(g)) for g in line], fill=1, width=TUNNEL_WIDTH_PX)
    return np.array(mask, bool)


def pick_depots(grid, land, klass, nodes, edges, stop_nodes):
    incident = collections.defaultdict(list)
    for a, b, k in edges:
        incident[a].append((b, k))
        incident[b].append((a, k))
    stop_points = [nodes[n] for n in stop_nodes]
    min_x = min(p[0] for p in stop_points) - 80
    max_x = max(p[0] for p in stop_points) + 80
    min_z = min(p[1] for p in stop_points) - 80
    max_z = max(p[1] for p in stop_points) + 80
    candidates = []
    for node, links in incident.items():
        if len(links) != 2 or min(k for _o, k in links) > 1:
            continue
        x, z = nodes[node]
        if not (min_x <= x <= max_x and min_z <= z <= max_z):
            continue
        nearest_stop = min(math.hypot(x - sx, z - sz) for sx, sz in stop_points)
        if nearest_stop < 45 or nearest_stop > 320:
            continue  # durağa çok yakın olmasın, ama duraklardan da kopmasın
        (o1, _k1), (o2, _k2) = links
        dx, dz = nodes[o2][0] - nodes[o1][0], nodes[o2][1] - nodes[o1][1]
        length = math.hypot(dx, dz)
        if length < 6:
            continue
        dx, dz = dx / length, dz / length
        for side in (1, -1):
            nx, nz = -dz * side, dx * side  # yoldan arsaya
            cx, cz = x + nx * PLOT_OFFSET, z + nz * PLOT_OFFSET
            blocked = False
            for along in range(-PLOT_WIDTH // 2, PLOT_WIDTH // 2 + 1, 2):
                for across in range(-PLOT_DEPTH // 2, PLOT_DEPTH // 2 + 1, 2):
                    px, pz = cx + dx * along + nx * across, cz + dz * along + nz * across
                    ix, iz = int(px - grid.x0), int(pz - grid.z0)
                    if not (4 <= ix < grid.width - 4 and 4 <= iz < grid.height - 4):
                        blocked = True
                    elif cell_class(grid, land, px, pz) == 6 or klass[iz, ix] in (1, 2):
                        blocked = True
                    if blocked:
                        break
                if blocked:
                    break
            if not blocked:
                candidates.append((node, x, z, cx, cz, -nx, -nz))
                break
    assert len(candidates) >= DEPOTS, f"garaj adayı az: {len(candidates)}"
    centre_x = sum(p[0] for p in stop_points) / len(stop_points)
    centre_z = sum(p[1] for p in stop_points) / len(stop_points)
    chosen = [min(candidates, key=lambda c: math.hypot(c[1] - centre_x, c[2] - centre_z))]
    while len(chosen) < DEPOTS:
        chosen.append(max(candidates, key=lambda c: min(math.hypot(c[1] - o[1], c[2] - o[2]) for o in chosen)))
    # merkeze yakın garajlar önce: ilk gelen oyuncular şehrin ortasında başlar
    chosen.sort(key=lambda c: math.hypot(c[1] - centre_x, c[2] - centre_z))
    return chosen


def rle_rows(array, bits):
    """Satır satır RLE: u16 = değer << (16 − bits) | uzunluk."""
    limit = (1 << (16 - bits)) - 1
    out = bytearray()
    for row in array:
        start = 0
        n = len(row)
        while start < n:
            value = int(row[start])
            end = start + 1
            while end < n and row[end] == value and end - start < limit:
                end += 1
            out += struct.pack("<H", (value << (16 - bits)) | (end - start))
            start = end
    return bytes(out)


def write_chunks(folder, prefix, payload, note):
    text = base64.b64encode(payload).decode()
    count = 0
    for i in range(0, len(text), CHUNK):
        count += 1
        with open(os.path.join(folder, f"{prefix}{count}.luau"), "w", encoding="utf-8", newline="\n") as f:
            f.write("--!strict\n")
            f.write(f"-- ÜRETİLMİŞ DOSYA (roblox/tools/build_city_data.py) — elle değiştirmeyin. {note}\n")
            f.write(f'return "{text[i:i + CHUNK]}"\n')
    return count


def lua_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def num(value):
    text = f"{value:.2f}".rstrip("0").rstrip(".")
    return "0" if text in ("-0", "") else text


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--city", default="istanbul")
    parser.add_argument("--preview")
    args = parser.parse_args()
    cid = args.city
    module = CITY_MODULE[cid]

    name, bounds_m, stops, landmarks, nodes, edges = read_city(cid, rc.source_dir(cid))
    fixes = rc.STOP_NAMES.get(cid, {})  # Unity verisindeki durak adı düzeltmeleri (None: durak atılır)
    stops = [(fixes.get(stop[0], stop[0]),) + tuple(stop[1:]) for stop in stops if fixes.get(stop[0], stop[0])]
    refined = cid in rc.REFINED
    grid = Grid(bounds_m)
    print(f"{name}: {grid.width}×{grid.height} stud, {grid.cols}×{grid.rows} hücre")

    city = bc.City(*rc.spec(cid))
    tiles = bc.fetch_tiles("", city.bbox)
    layers = bc.load_layers(city, tiles)
    land = land_classes(city, grid, layers)
    buildings, building_count = building_cells(city, grid, layers)
    buildings[land == 6] = 0
    print(f"arazi: su %{100 * (land == 6).mean():.0f}, konut %{100 * (land == 1).mean():.0f}; bina {building_count}")

    if cid in rc.EXTRA_STOPS:
        stops = extra_stops(cid, city, grid, land, layers, stops, nodes, rc.EXTRA_STOPS[cid])

    graph_nodes, graph_edges, klass = build_graph(grid, nodes, edges, land)
    snapped, worst = snap_stops(grid, stops, graph_nodes, graph_edges, land if refined else None)
    print(f"yol ağı: {len(graph_nodes)} düğüm, {len(graph_edges)} kenar; durak oturtma en çok {worst:.1f} stud")
    # suyun üstündeki durak atılır (oyuncu orada platformu ve yolcuyu denizde görür)
    wet = [entry for entry in snapped if cell_class(grid, land, *graph_nodes[entry[2]]) == 6]
    for stop_name, _w, node in wet:
        x, z = graph_nodes[node]
        print(f"  durak atıldı (su üstünde): {stop_name} ({x:.0f}, {z:.0f})")
    snapped = [entry for entry in snapped if entry not in wet]
    assert len(graph_nodes) < 65536

    # köprü: ortası suyun üstünde; yeni şehirlerde yola dik iki yanı da suda olmalı, su altı tüneli köprü sayılmaz
    tunnels = tunnel_mask(city, grid, layers) if refined else None
    flags = []
    for a, b, k in graph_edges:
        ax, az = graph_nodes[a]
        bx, bz = graph_nodes[b]
        mx, mz = (ax + bx) / 2, (az + bz) / 2
        over = cell_class(grid, land, mx, mz) == 6
        if over and refined:
            ix, iz = int(mx - grid.x0), int(mz - grid.z0)
            if 0 <= ix < grid.width and 0 <= iz < grid.height and tunnels[iz, ix]:
                flags.append(k | TUNNEL)
                continue
            length = math.hypot(bx - ax, bz - az) or 1.0
            nx, nz = -(bz - az) / length * BRIDGE_SIDE, (bx - ax) / length * BRIDGE_SIDE
            over = cell_class(grid, land, mx + nx, mz + nz) == 6 and cell_class(grid, land, mx - nx, mz - nz) == 6
        flags.append(k | (BRIDGE if over else 0))
    by_class = collections.Counter(k for _a, _b, k in graph_edges)
    print("kenar sınıfları:", dict(by_class), "köprü:", sum(1 for f in flags if f & BRIDGE), "tünel:", sum(1 for f in flags if f & TUNNEL))

    depots = pick_depots(grid, land, klass, graph_nodes, graph_edges, [n for _name, _w, n in snapped])

    # ---- sunucu verisi
    server_dir = os.path.join(ROBLOX, "src", "server", "Data", module)
    os.makedirs(server_dir, exist_ok=True)
    for old in os.listdir(server_dir):
        os.remove(os.path.join(server_dir, old))
    graph = bytearray(struct.pack("<II", len(graph_nodes), len(graph_edges)))
    for x, z in graph_nodes:
        graph += struct.pack("<hh", round(x * 4), round(z * 4))
    for (a, b, _k), flag in zip(graph_edges, flags):
        graph += struct.pack("<HHB", a, b, flag)
    graph_chunks = write_chunks(server_dir, "Graph", bytes(graph), "Yol ağı: u32 düğüm, u32 kenar; düğüm i16 x4, i16 z4; kenar u16 a, u16 b, u8 sınıf|köprü<<2" + ("|tünel<<3." if refined else "."))
    land_chunks = write_chunks(server_dir, "Land", rle_rows(land, 3), "Arazi sınıfları: satır satır RLE, u16 = sınıf<<13 | uzunluk.")
    build_chunks = write_chunks(server_dir, "Build", rle_rows(buildings, 4), "Binalar: satır satır RLE, u16 = (yoğunluk | yükseklik<<2)<<12 | uzunluk.")

    # ---- şehrin özeti (durak, mekân, garaj, sınırlar): sunucuda durur, etkin şehrinki istemciye kopyalanır
    used = set()
    source = "gerçek oyunun şehir haritasından" if rc.get(cid).unity else "OpenStreetMap verisinden (roblox/tools/build_world_city.py)"
    lines = [
        "--!strict",
        "-- ÜRETİLMİŞ DOSYA (roblox/tools/build_city_data.py) — elle değiştirmeyin.",
        f"-- {name}: {source}. Harita verisi © OpenStreetMap katkıcıları (ODbL), OpenFreeMap.",
        "-- Koordinatlar stud (1 stud = 8 m): X doğu, Z güney. node: yol ağındaki düğüm (1'den başlar).",
        "",
        "return table.freeze({",
        f'\tid = "{cid}",',
        f"\tname = {lua_string(name)},",
        f"\tmetersPerStud = {num(SCALE)},",
        f"\tcell = {CELL},",
        f"\tcols = {grid.cols},",
        f"\trows = {grid.rows},",
        f"\tminX = {grid.x0},",
        f"\tminZ = {grid.z0},",
        f"\tmaxX = {grid.x1},",
        f"\tmaxZ = {grid.z1},",
        f"\tnodeCount = {len(graph_nodes)},",
        f"\tedgeCount = {len(graph_edges)},",
        f"\tgraphChunks = {graph_chunks},",
        f"\tlandChunks = {land_chunks},",
        f"\tbuildChunks = {build_chunks},",
        "\tstops = {",
    ]
    for stop_name, weight, node in snapped:
        sid = stop_id(stop_name, used)
        x, z = graph_nodes[node]
        lines.append(f'\t\t{{ id = "{sid}", name = {lua_string(stop_name)}, x = {num(x)}, z = {num(z)}, weight = {num(weight)}, node = {node + 1} }},')
    lines.append("\t},")
    lines.append("\tlandmarks = {")
    for landmark_name, kind, x_m, z_m, fame in landmarks:
        x, z = grid.world(x_m, z_m)
        lines.append(f"\t\t{{ name = {lua_string(landmark_name)}, kind = {kind}, x = {num(x)}, z = {num(z)}, fame = {num(fame)} }},")
    lines.append("\t},")
    lines.append("\tdepots = {")
    stop_points = [(graph_nodes[n], stop_name) for stop_name, _w, n in snapped]
    depot_names = set()
    for index, (node, x, z, cx, cz, dx, dz) in enumerate(depots, 1):
        # yeni şehirlerde iki garaj aynı durağın adını almaz (sonraki en yakın durak)
        free = [s for s in stop_points if s[1] not in depot_names] if refined else stop_points
        near = min(free or stop_points, key=lambda s: math.hypot(s[0][0] - x, s[0][1] - z))[1]
        depot_names.add(near)
        lines.append(
            f"\t\t{{ index = {index}, name = {lua_string(near)}, node = {node + 1}, x = {num(x)}, z = {num(z)}, "
            f"plotX = {num(cx)}, plotZ = {num(cz)}, dirX = {num(dx)}, dirZ = {num(dz)} }},"
        )
    lines.append("\t},")
    lines.append("})")
    meta_path = os.path.join(server_dir, "Meta.luau")
    with open(meta_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    size = sum(os.path.getsize(os.path.join(server_dir, f)) for f in os.listdir(server_dir) if f != "Meta.luau") // 1024
    print(f"Meta.luau: {os.path.getsize(meta_path) / 1024:.1f} KB (istemciye yalnız etkin şehrinki gider)")
    print(f"yazıldı: {graph_chunks} yol + {land_chunks} arazi + {build_chunks} bina modülü ({size} KB), {len(snapped)} durak, {len(depots)} garaj")
    built = int(((buildings & 3) > 0).sum())
    print(f"bina hücresi: {built}; mekân: {len(landmarks)}")
    checks = [
        ("cols", grid.cols, BUDGET["cols"]), ("rows", grid.rows, BUDGET["rows"]), ("nodeCount", len(graph_nodes), BUDGET["nodes"]),
        ("edgeCount", len(graph_edges), BUDGET["edges"]), ("graphChunks", graph_chunks, BUDGET["graph"]),
        ("landChunks", land_chunks, BUDGET["land"]), ("buildChunks", build_chunks, BUDGET["build"]),
    ]
    over = [f"{label} {value} > {limit}" for label, value, limit in checks if value > limit]
    if not STOP_RANGE[0] <= len(snapped) <= STOP_RANGE[1]:
        over.append(f"durak {len(snapped)} ∉ {STOP_RANGE}")
    if len(depots) != DEPOTS:
        over.append(f"garaj {len(depots)} ≠ {DEPOTS}")
    over += [f"durak adı {stop_name!r}" for stop_name, _w, _n in snapped if not 1 <= len(stop_name) <= STOP_NAME_MAX]
    print("bütçe: " + ("UYGUN" if not over else "AŞILDI: " + ", ".join(over)))

    if args.preview:
        colours = {0: (226, 214, 171), 1: (233, 222, 190), 2: (175, 200, 114), 3: (151, 190, 98), 4: (134, 179, 88),
                   5: (203, 214, 143), 6: (94, 166, 196), 7: (239, 224, 166)}
        rgb = np.zeros((grid.rows, grid.cols, 3), np.uint8)
        for value, colour in colours.items():
            rgb[land == value] = colour
        density = buildings & 3
        rgb[density >= 2] = (rgb[density >= 2] * 0.86).astype(np.uint8)
        k = 2  # px / stud ölçeği: hücre 4 stud → 2 px/stud'da 8 px… önizleme 0,5 px/stud
        image = Image.fromarray(rgb).resize((grid.width // k, grid.height // k), Image.NEAREST)
        draw = ImageDraw.Draw(image)

        def q(x, z):
            return (x - grid.x0) / k, (z - grid.z0) / k

        for wanted, colour, width in ((2, (250, 244, 224), 1), (1, (250, 244, 224), 2), (0, (244, 203, 114), 3)):
            for (a, b, road_class), flag in zip(graph_edges, flags):
                if road_class == wanted:
                    fill = (200, 120, 90) if flag & BRIDGE else (150, 150, 160) if flag & TUNNEL else colour
                    draw.line([q(*graph_nodes[a]), q(*graph_nodes[b])], fill=fill, width=width)
        for _n, _w, node in snapped:
            x, y = q(*graph_nodes[node])
            draw.ellipse([x - 4, y - 4, x + 4, y + 4], fill=(244, 182, 62), outline=(58, 42, 30))
        for _node, _x, _z, cx, cz, _dx, _dz in depots:
            x, y = q(cx, cz)
            draw.rectangle([x - 6, y - 5, x + 6, y + 5], fill=(212, 106, 76), outline=(58, 42, 30))
        for _name, _kind, x_m, z_m, _fame in landmarks:
            x, y = q(*grid.world(x_m, z_m))
            draw.polygon([(x, y - 6), (x + 5, y + 4), (x - 5, y + 4)], fill=(142, 99, 184), outline=(58, 42, 30))
        image.save(args.preview)
        print("önizleme:", args.preview)


if __name__ == "__main__":
    main()
