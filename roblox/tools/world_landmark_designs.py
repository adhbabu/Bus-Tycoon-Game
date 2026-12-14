"""
Dünya haritasındaki simge maketlerinin tasarımları (roblox/tools/build_world_cities.py okur, veriye yazar). Her maket
gerçek bir yapının özgün, sade, düşük poligonlu parça yorumudur: 6–14 stud boy, 10–40 parça, soluk "maket" renkleri,
yer yer küçük bir vurgu rengi (altın, mercan, bakır yeşili). Parlak / cam / neon malzeme yok.

Yerel çerçeve: taban ortası (0, 0, 0), y yukarı (dünyada taban y = 0,16), ön cephe +Z (güney: oyun kamerası yaw = 0'da
güneyden bakar). Parça: (biçim, renk, orta, boy, (rx, ry, rz) derece, gölge). Biçim 0 blok, 1 kama (eğik yüz yerel
−Z'ye iner, yüksek kenar +Z), 2 silindir (ekseni yerel X), 3 küre. Dönüş Ry · Rx · Rz.

LANDMARKS: şehir kimliği (RegionData Meta), simge kimliği, Türkçe / İngilizce ad, tercih edilen yön (derece; 0 kuzey,
90 doğu) ve uzaklık (stud), kurucu işlev. Yerleştirici tercih edilen yerden başlayıp yola, durak dairesine, garaj
avlusuna ve başka maketlere değmeyen en yakın kara noktasını seçer.
"""
import math

import numpy as np

BLOCK, WEDGE, CYLINDER, BALL = 0, 1, 2, 3

# ---------------------------------------------------------------- soluk maket renkleri
STONE = "D8CDB6"
STONE_WARM = "D6C7A3"
STONE_DARK = "B4A68C"
CATHEDRAL = "9C968C"
MARBLE = "EEEAE2"
WHITE = "F1EEE8"
CREAM = "EDE3CC"
TRAVERTINE = "D9C7A4"
TRAV_SHADE = "C2AE8A"
ARENA = "CDB58C"
BRONZE = "9C8468"
BRONZE_DARK = "86725A"
SLATE = "7E8A92"
SLATE_GREEN = "6E7E7A"
ROOF_GREY = "8E969C"
COPPER = "8DB0A2"
GOLD = "D6B86C"
TERRACOTTA = "C98466"
BRICK = "B98472"
BRICK_DARK = "A86F5E"
RED = "B8685B"
RED_DARK = "A85C50"
CORAL = "D47F6C"
LEAD = "A3B1BA"
WATER = "A6C6D8"
LAWN = "B6D19C"
TREE = "9DBB86"
GREY = "A9ADB1"
DARK = "6E7378"
STEEL = "C6CCD2"
STEEL_DARK = "B2BAC2"
PINK = "D59FB2"
GLASS = "A3B7C6"
GLASS_DARK = "8EA4B6"
ORANGE = "C4704F"
OCHRE = "C8AC80"
OCHRE_DARK = "B39670"
ROCK = "A39B8E"
ROOF_GOLD = "CBA85E"
WOOD = "8B6E5A"
ROOF_DARK = "62605C"
SAND = "D8C59E"


def _rot(rx, ry, rz):
    a, b, c = math.radians(rx), math.radians(ry), math.radians(rz)
    Rx = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
    Ry = np.array([[math.cos(b), 0, math.sin(b)], [0, 1, 0], [-math.sin(b), 0, math.cos(b)]])
    Rz = np.array([[math.cos(c), -math.sin(c), 0], [math.sin(c), math.cos(c), 0], [0, 0, 1]])
    return Ry @ Rx @ Rz


def euler(R):
    """R = Ry(b) · Rx(a) · Rz(c) → (a, b, c) derece."""
    s = -R[1, 2]
    if abs(s) > 0.99999:
        a = math.copysign(math.pi / 2, s)
        c = 0.0
        b = math.atan2(-R[2, 0], R[0, 0])
    else:
        a = math.asin(max(-1.0, min(1.0, s)))
        b = math.atan2(R[0, 2], R[2, 2])
        c = math.atan2(R[1, 0], R[1, 1])
    out = (math.degrees(a), math.degrees(b), math.degrees(c))
    assert np.allclose(_rot(*out), R, atol=1e-6), R
    return out


def _basis(axis, d):
    """Yerel `axis` eksenini (0 = X, 1 = Y) d yönüne çeviren dönüş matrisi."""
    d = np.asarray(d, float)
    d = d / np.linalg.norm(d)
    helper = np.array([0.0, 0.0, 1.0]) if abs(d[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    if axis == 1:
        x = np.cross(d, helper)
        x /= np.linalg.norm(x)
        z = np.cross(x, d)
        return np.column_stack([x, d, z])
    helper = np.array([0.0, 1.0, 0.0]) if abs(d[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    z = np.cross(d, helper)
    z /= np.linalg.norm(z)
    y = np.cross(z, d)
    return np.column_stack([d, y, z])


class Kit:
    def __init__(self):
        self.prims = []

    def _add(self, shape, color, centre, size, rot=(0.0, 0.0, 0.0), shadow=True):
        self.prims.append((shape, color, tuple(float(v) for v in centre), tuple(float(v) for v in size),
                           tuple(float(v) for v in rot), shadow))

    def box(self, color, cx, cy, cz, sx, sy, sz, rot=(0, 0, 0), shadow=True):
        self._add(BLOCK, color, (cx, cy, cz), (sx, sy, sz), rot, shadow)

    def block(self, color, x, y0, z, sx, sy, sz, ry=0.0, shadow=True):
        """Tabanı y0'da duran blok."""
        self._add(BLOCK, color, (x, y0 + sy / 2, z), (sx, sy, sz), (0, ry, 0), shadow)

    def flat(self, color, x, z, sx, sz, ry=0.0, y0=0.0, thick=0.06):
        """Yere yatık ince levha (su, çim, meydan): gölge yok."""
        self._add(BLOCK, color, (x, y0 + thick / 2, z), (sx, thick, sz), (0, ry, 0), False)

    def cyl(self, color, x, y0, z, h, d, shadow=True):
        """Dik silindir (taban y0)."""
        self._add(CYLINDER, color, (x, y0 + h / 2, z), (h, d, d), (0, 0, 90), shadow)

    def ball(self, color, x, y, z, d, shadow=True):
        self._add(BALL, color, (x, y, z), (d, d, d), (0, 0, 0), shadow)

    def wedge(self, color, cx, cy, cz, sx, sy, sz, ry=0.0, shadow=True):
        self._add(WEDGE, color, (cx, cy, cz), (sx, sy, sz), (0, ry, 0), shadow)

    def gable(self, color, x, y0, z, length, depth, h, ry=0.0):
        """Beşik çatı: mahya yerel X boyunca (ry ile döner), iki kama."""
        s, c = math.sin(math.radians(ry)), math.cos(math.radians(ry))
        for side in (-1, 1):
            off = side * depth / 4
            self.wedge(color, x + s * off, y0 + h / 2, z + c * off, length, h, depth / 2, ry + (180 if side > 0 else 0))

    def spire(self, color, x, y0, z, w, h, ry=0.0):
        """Sivri kule ucu: iki beşik çatı çaprazlanır (dört kama)."""
        self.gable(color, x, y0, z, w, w, h, ry)
        self.gable(color, x, y0, z, w, w, h, ry + 90)

    def beam(self, color, p, q, thick, depth=None, shadow=True):
        """p'den q'ya kare kesitli çubuk (yerel Y boyunca)."""
        p, q = np.asarray(p, float), np.asarray(q, float)
        d = q - p
        R = _basis(1, d)
        self._add(BLOCK, color, (p + q) / 2, (thick, float(np.linalg.norm(d)), depth or thick), euler(R), shadow)

    def tube(self, color, p, q, d, shadow=True):
        """p'den q'ya silindir."""
        p, q = np.asarray(p, float), np.asarray(q, float)
        v = q - p
        R = _basis(0, v)
        self._add(CYLINDER, color, (p + q) / 2, (float(np.linalg.norm(v)), d, d), euler(R), shadow)

    def shifted(self, dx, dz):
        """Bütün parçaları kaydırır (tasarımı ortalamak için)."""
        out = []
        for shape, color, (x, y, z), size, rot, shadow in self.prims:
            out.append((shape, color, (x + dx, y, z + dz), size, rot, shadow))
        self.prims = out
        return self

    def centred(self):
        """Yerdeki izin ortası (0, 0) olacak biçimde kaydırır."""
        xs, zs = [], []
        for shape, _color, centre, size, rot, _shadow in self.prims:
            R = _rot(*rot)
            for sx in (-0.5, 0.5):
                for sy in (-0.5, 0.5):
                    for sz in (-0.5, 0.5):
                        p = np.asarray(centre) + R @ (np.asarray(size) * np.array([sx, sy, sz]))
                        xs.append(p[0])
                        zs.append(p[2])
        return self.shifted(-(min(xs) + max(xs)) / 2, -(min(zs) + max(zs)) / 2).prims


# =============================================================================== Avrupa

def eiffel():
    k = Kit()
    k.flat(LAWN, 2.2, 6.4, 3.0, 8.5, ry=-28)  # Champ-de-Mars
    for sx in (-1, 1):
        for sz in (-1, 1):
            k.beam(BRONZE, (sx * 2.55, 0, sz * 2.55), (sx * 1.0, 4.35, sz * 1.0), 0.62)
            k.beam(BRONZE, (sx * 0.98, 4.5, sz * 0.98), (sx * 0.42, 8.45, sz * 0.42), 0.4)
    for side in (-1, 1):
        k.box(BRONZE_DARK, 0, 1.75, side * 1.95, 3.2, 0.3, 0.32)
        k.box(BRONZE_DARK, side * 1.95, 1.75, 0, 0.32, 0.3, 3.2)
    k.box(BRONZE_DARK, 0, 4.42, 0, 2.95, 0.36, 2.95)
    k.box(BRONZE_DARK, 0, 8.55, 0, 1.4, 0.28, 1.4)
    k.block(BRONZE, 0, 8.6, 0, 0.82, 2.4, 0.82)
    k.block(BRONZE, 0, 11.0, 0, 0.52, 1.45, 0.52)
    k.block(BRONZE_DARK, 0, 12.45, 0, 0.66, 0.34, 0.66)
    k.cyl(STONE, 0, 12.79, 0, 0.95, 0.16)
    return k.centred()


def london():
    k = Kit()
    k.flat(WATER, 3.2, -3.7, 19.0, 3.0)  # Thames
    # Westminster: uzun saray, Victoria Kulesi
    k.block(STONE_WARM, 1.6, 0, -0.9, 8.6, 2.1, 1.9)
    k.gable(ROOF_GREY, 1.6, 2.1, -0.9, 8.6, 1.9, 0.6)
    k.block(STONE_WARM, 6.2, 0, -0.9, 1.8, 5.0, 1.8)
    k.block(STONE_DARK, 6.2, 5.0, -0.9, 1.95, 0.32, 1.95)
    k.block(STONE_DARK, 2.4, 2.1, -0.9, 0.55, 1.7, 0.55)
    # Saat kulesi
    bx, bz = -3.6, -0.9
    k.block(STONE_WARM, bx, 0, bz, 1.3, 7.2, 1.3)
    k.block(CREAM, bx, 7.2, bz, 1.55, 1.5, 1.55)
    k.box(WHITE, bx, 7.95, bz + 0.79, 0.08, 1.05, 1.05, rot=(0, 90, 0))
    k.box(WHITE, bx + 0.79, 7.95, bz, 0.08, 1.05, 1.05)
    k.block(STONE_WARM, bx, 8.7, bz, 1.22, 0.9, 1.22)
    k.spire(SLATE_GREEN, bx, 9.6, bz, 1.3, 2.7)
    k.ball(GOLD, bx, 12.35, bz, 0.3)
    # Kule Köprüsü: nehrin üstünde iki kule, yürüyüş yolu, köprü güvertesi
    tx = 10.0
    k.block(GLASS_DARK, tx, 0.9, -3.7, 1.3, 0.26, 6.6)
    for tz in (-4.6, -2.8):
        k.block(STONE, tx, 0, tz, 1.25, 4.6, 1.25)
        k.gable(SLATE, tx, 4.6, tz, 1.35, 1.35, 1.05)
    k.block(GLASS_DARK, tx, 3.75, -3.7, 0.55, 0.36, 2.2)
    return k.centred()


def berlin():
    k = Kit()
    k.flat(STONE, 0, 1.6, 10.0, 2.4)  # Pariser Platz
    k.block(STONE_WARM, 0, 0, 0, 9.0, 0.25, 2.4)
    for i in range(6):
        k.block(STONE_WARM, -3.75 + i * 1.5, 0.25, 0, 0.55, 3.6, 1.7)
    k.block(STONE_WARM, 0, 3.85, 0, 8.6, 0.9, 2.0)
    k.block(STONE, 0, 4.75, 0, 4.0, 0.6, 1.6)
    k.block(COPPER, 0, 5.35, 0, 1.3, 0.85, 0.8)
    k.block(COPPER, 0, 6.2, 0, 0.3, 0.7, 0.3)
    for side in (-1, 1):
        k.block(STONE, side * 5.6, 0, 0, 1.6, 2.4, 2.0)
    # Televizyon kulesi
    tx, tz = 9.0, -2.5
    k.block(STONE, tx, 0, tz, 1.7, 0.6, 1.7)
    k.cyl(STEEL, tx, 0.6, tz, 9.2, 0.62)
    k.ball(STEEL_DARK, tx, 10.0, tz, 2.3)
    k.cyl(STEEL, tx, 11.1, tz, 1.0, 0.34)
    k.cyl(CORAL, tx, 12.1, tz, 1.7, 0.18)
    return k.centred()


def rome():
    k = Kit()
    k.flat(SAND, 0, 0, 13.0, 11.0, thick=0.05)
    a, b, n = 5.2, 4.2, 16
    for i in range(n):
        t0, t1 = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n
        p0 = (a * math.cos(t0), b * math.sin(t0))
        p1 = (a * math.cos(t1), b * math.sin(t1))
        mid_t = (t0 + t1) / 2
        length = math.hypot(p1[0] - p0[0], p1[1] - p0[1]) * 1.1
        ry = math.degrees(math.atan2(-(p1[1] - p0[1]), p1[0] - p0[0]))
        south = math.sin(mid_t) > 0.35 and math.cos(mid_t) > -0.3  # güneydoğusu yıkık: ikinci halka görünür
        h = 4.1 if south else 6.2
        x, z = a * math.cos(mid_t), b * math.sin(mid_t)
        k.block(TRAVERTINE, x, 0, z, length, h, 0.85, ry=ry)
    a2, b2, n2 = 3.9, 2.9, 12
    for i in range(n2):
        t0, t1 = 2 * math.pi * i / n2, 2 * math.pi * (i + 1) / n2
        p0 = (a2 * math.cos(t0), b2 * math.sin(t0))
        p1 = (a2 * math.cos(t1), b2 * math.sin(t1))
        mid_t = (t0 + t1) / 2
        length = math.hypot(p1[0] - p0[0], p1[1] - p0[1]) * 1.1
        ry = math.degrees(math.atan2(-(p1[1] - p0[1]), p1[0] - p0[0]))
        k.block(TRAV_SHADE, a2 * math.cos(mid_t), 0, b2 * math.sin(mid_t), length, 3.4, 0.75, ry=ry)
    k.flat(ARENA, 0, 0, 6.2, 3.4, y0=0.05, thick=0.1)
    return k.centred()


def amsterdam():
    k = Kit()
    k.flat(WATER, 0, 0, 12.5, 1.8)
    colors = [BRICK_DARK, "C9A56E", CREAM, "6F6A66", "B88A6B", "8E9C8E", RED]
    heights = [3.9, 3.4, 4.4, 3.6, 4.1, 3.3, 3.8]
    for i, (c, h) in enumerate(zip(colors, heights)):
        x = -4.5 + i * 1.5
        k.block(c, x, 0, -2.2, 1.35, h, 2.4)
        k.block(c, x, h, -1.5, 0.75, 0.75, 0.6)  # basamaklı alın
    for i, h in enumerate([2.8, 3.2, 2.6, 3.0, 2.9]):
        x = -3.6 + i * 1.75
        k.block([CREAM, "B88A6B", BRICK_DARK, "C9A56E", "8E9C8E"][i], x, 0, 2.3, 1.55, h, 2.2)
    k.block(BRICK, 1.5, 0.1, 0, 1.3, 0.35, 2.6)
    for x in (-2.8, 3.8):
        k.ball(TREE, x, 1.2, 1.05, 1.1)
    # Westerkerk kulesi (kanalın arkasında)
    wx, wz = 5.6, -3.0
    k.block(BRICK_DARK, wx, 0, wz, 1.6, 4.6, 1.6)
    k.block(STONE, wx, 4.6, wz, 1.25, 1.3, 1.25)
    k.block(COPPER, wx, 5.9, wz, 0.95, 1.0, 0.95)
    k.spire(COPPER, wx, 6.9, wz, 0.8, 1.6)
    return k.centred()


def barcelona():
    k = Kit()
    k.block(OCHRE_DARK, 0, 0, 0, 3.2, 3.6, 6.4)
    k.gable(OCHRE, 0, 3.6, 0, 6.4, 3.2, 1.3, ry=90)
    for i, x in enumerate((-1.5, -0.5, 0.5, 1.5)):
        h = 6.6 if i in (1, 2) else 5.9
        k.cyl(OCHRE, x, 0, 3.6, h, 0.78)
        k.cyl(OCHRE_DARK, x, h, 3.6, 1.6, 0.46)
        k.ball(CORAL if i % 2 else GOLD, x, h + 1.75, 3.6, 0.42)
    for x in (-1.4, -0.45, 0.45, 1.4):
        k.cyl(OCHRE, x, 0, -3.5, 5.4, 0.7)
        k.cyl(OCHRE_DARK, x, 5.4, -3.5, 1.3, 0.42)
    k.cyl(OCHRE, 0, 0, 0, 10.8, 1.35)
    k.cyl(OCHRE_DARK, 0, 10.8, 0, 1.9, 0.82)
    k.ball(GOLD, 0, 12.95, 0, 0.55)
    return k.centred()


def madrid():
    k = Kit()
    k.flat(STONE, 0, 5.4, 8.0, 2.6)  # Plaza de la Armería
    w = WHITE
    k.block(w, 0, 0, -3.2, 7.2, 3.4, 1.4)
    k.block(w, 0, 0, 3.2, 7.2, 3.4, 1.4)
    k.block(w, -3.0, 0, 0, 1.4, 3.4, 5.0)
    k.block(w, 3.0, 0, 0, 1.4, 3.4, 5.0)
    for sx in (-1, 1):
        for sz in (-1, 1):
            k.block(CREAM, sx * 3.1, 0, sz * 3.3, 1.8, 4.0, 1.8)
    k.block(STONE, 0, 0, 0, 4.4, 0.2, 4.8)
    k.block(CREAM, 0, 3.4, 3.4, 2.4, 0.7, 0.9)  # cephenin ortası (saat, arma)
    # Almudena Katedrali (güneyde): nef, iki kule, kasnak, kubbe, fener
    ax, az = 0, 9.4
    k.block(STONE, ax, 0, az, 2.6, 3.0, 3.6)
    k.gable(SLATE, ax, 3.0, az, 3.6, 2.6, 0.7, ry=90)
    for sx in (-1, 1):
        k.block(STONE, ax + sx * 1.05, 0, az + 1.75, 0.9, 4.2, 0.9)
        k.block(SLATE, ax + sx * 1.05, 4.2, az + 1.75, 0.6, 0.5, 0.6)
    k.cyl(STONE, ax, 3.0, az - 0.6, 1.4, 1.9)
    k.ball(SLATE, ax, 4.4, az - 0.6, 2.0)
    k.cyl(STONE, ax, 5.35, az - 0.6, 0.6, 0.45)
    k.ball(GOLD, ax, 6.1, az - 0.6, 0.3)
    return k.centred()


def vienna():
    k = Kit()
    # Stephansdom: nave doğu–batı, desenli yüksek çatı, güneyde tek sivri kule
    k.block(CATHEDRAL, 0, 0, 0, 6.4, 3.0, 2.4)
    k.gable(ROOF_GOLD, 0, 3.0, 0, 6.4, 2.4, 2.6)
    k.block(CATHEDRAL, -1.2, 0, 1.6, 1.4, 6.0, 1.4)
    k.block(CATHEDRAL, -1.2, 6.0, 1.6, 1.1, 2.4, 1.1)
    k.spire(STONE_DARK, -1.2, 8.4, 1.6, 1.0, 4.3)
    k.ball(GOLD, -1.2, 12.8, 1.6, 0.28)
    k.block(CATHEDRAL, -1.2, 0, -1.6, 1.3, 4.3, 1.3)
    k.ball(COPPER, -1.2, 4.6, -1.6, 1.05)
    # Riesenrad (Prater dönme dolabı)
    wx, wz, r, cy = 7.6, 0.6, 2.45, 3.05
    for i in range(8):
        t0, t1 = 2 * math.pi * i / 8, 2 * math.pi * (i + 1) / 8
        p = (wx + r * math.cos(t0), cy + r * math.sin(t0), wz)
        q = (wx + r * math.cos(t1), cy + r * math.sin(t1), wz)
        k.beam(RED, p, q, 0.2, 0.2)
    for side in (-1, 1):
        k.beam(RED_DARK, (wx + side * 1.4, 0, wz), (wx, cy, wz), 0.22)
    k.ball(RED_DARK, wx, cy, wz, 0.45)
    return k.centred()


def brussels():
    k = Kit()
    k.flat(STONE, 0, 0, 7.5, 7.5, ry=45)
    e = 4.0
    d = np.array([1.0, 1.0, 1.0]) / math.sqrt(3)
    # küpü bir köşesi üstüne dik çevir: (1, 1, 1) köşegeni Y eksenine
    axis = np.cross(d, [0, 1, 0])
    axis /= np.linalg.norm(axis)
    angle = math.acos(float(d @ np.array([0, 1, 0])))
    K = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    R = np.eye(3) + math.sin(angle) * K + (1 - math.cos(angle)) * K @ K
    spin = np.array([[math.cos(0.3), 0, math.sin(0.3)], [0, 1, 0], [-math.sin(0.3), 0, math.cos(0.3)]])
    centre = np.array([0, 1.7 + e * math.sqrt(3) / 2, 0])
    corners = {}
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                corners[(sx, sy, sz)] = centre + spin @ R @ (np.array([sx, sy, sz]) * e / 2)
    for key, p in corners.items():
        k.ball(STEEL, *p, 1.45)
    k.ball(STEEL, *centre, 1.45)
    for key, p in corners.items():
        for axis_i in range(3):
            if key[axis_i] < 0:
                other = list(key)
                other[axis_i] = 1
                k.tube(STEEL_DARK, p, corners[tuple(other)], 0.3)
    low = corners[(-1, -1, -1)]
    k.tube(STEEL_DARK, (low[0], 0, low[2]), low, 0.5)
    lower = [p for key, p in corners.items() if sum(key) == -1]
    for p in lower:
        foot = (p[0] * 1.35, 0, p[2] * 1.35)
        k.beam(STEEL_DARK, foot, p, 0.24)
    return k.centred()


def venice():
    k = Kit()
    k.flat(STONE, 0, 1.0, 6.5, 5.0)  # San Marco meydanı
    k.flat(WATER, 0, 4.4, 9.0, 1.6)
    k.block(BRICK, 2.4, 0, 1.6, 1.1, 6.0, 1.1)
    k.block(CREAM, 2.4, 6.0, 1.6, 1.22, 1.0, 1.22)
    k.block(BRICK, 2.4, 7.0, 1.6, 1.0, 0.6, 1.0)
    k.spire(COPPER, 2.4, 7.6, 1.6, 1.0, 1.7)
    k.ball(GOLD, 2.4, 9.45, 1.6, 0.25)
    k.block(CREAM, -1.6, 0, -1.4, 3.6, 2.0, 2.8)
    for dx, dz, dd in ((0, 0, 1.35), (-1.2, 0, 1.0), (1.2, 0, 1.0), (0, -1.0, 1.0), (0, 1.0, 1.0)):
        k.ball(LEAD, -1.6 + dx, 2.0, -1.4 + dz, dd)
    return k.centred()


def florence():
    k = Kit()
    k.flat(STONE, 0.6, 0.6, 9.0, 10.0)  # Piazza del Duomo
    k.block(MARBLE, 0, 0, 1.2, 3.2, 2.6, 5.2)
    k.gable(TERRACOTTA, 0, 2.6, 1.2, 5.2, 3.2, 0.9, ry=90)
    k.cyl(MARBLE, 0, 0, -2.0, 3.8, 3.3)
    k.ball(TERRACOTTA, 0, 3.6, -2.0, 3.5)
    k.cyl(WHITE, 0, 5.2, -2.0, 0.9, 0.5)
    k.ball(GOLD, 0, 6.25, -2.0, 0.32)
    # Giotto'nun çan kulesi
    k.block(MARBLE, 2.8, 0, 3.0, 1.0, 6.2, 1.0)
    k.block(STONE, 2.8, 6.2, 3.0, 1.12, 0.3, 1.12)
    # Vaftizhane (sekizgen gövde, alçak çatı)
    k.cyl(MARBLE, -0.2, 0, 5.4, 1.6, 2.2)
    k.cyl(STONE_WARM, -0.2, 1.6, 5.4, 0.5, 1.7)
    k.ball(WHITE, -0.2, 2.15, 5.4, 0.45)
    return k.centred()


def munich():
    k = Kit()
    k.block(BRICK, 1.0, 0, 0, 5.6, 3.2, 2.6)
    k.gable(BRICK_DARK, 1.0, 3.2, 0, 5.6, 2.6, 2.4)
    for z in (-0.7, 0.7):
        k.block(BRICK, -2.6, 0, z, 1.25, 7.4, 1.25)
        k.cyl(COPPER, -2.6, 7.4, z, 0.5, 1.05)
        k.ball(COPPER, -2.6, 8.15, z, 1.15)
    # Marienplatz ve Yeni Belediye Sarayı (güneyde)
    k.flat(STONE, 0.2, 3.6, 7.0, 2.6)
    k.block(STONE_DARK, 0.8, 0, 5.8, 5.0, 2.4, 1.6)
    k.gable(SLATE, 0.8, 2.4, 5.8, 5.0, 1.6, 0.9)
    k.block(STONE_DARK, -1.0, 0, 5.8, 0.9, 6.0, 0.9)
    k.spire(SLATE, -1.0, 6.0, 5.8, 0.9, 1.4)
    return k.centred()


def edinburgh():
    k = Kit()
    k.block(ROCK, 0, 0, 0, 8.0, 2.2, 4.6, ry=8)
    k.block(ROCK, -0.8, 2.2, -0.2, 5.6, 1.2, 3.4, ry=-6)
    k.block(STONE_DARK, 0.4, 3.4, -0.3, 4.6, 1.5, 2.2)
    k.gable(ROOF_GREY, 0.4, 4.9, -0.3, 4.6, 2.2, 0.8)
    k.block(STONE_DARK, -1.9, 3.4, 0.9, 1.6, 2.8, 1.4)  # kapı kulesi
    for dx in (-0.55, 0.55):
        k.block(STONE_DARK, -1.9 + dx, 6.2, 0.9, 0.45, 0.45, 1.4)  # mazgallar
    k.block(STONE, 1.9, 3.4, 0.7, 1.2, 1.9, 1.2)
    k.block(STONE_DARK, 2.9, 3.4, -0.5, 1.0, 2.6, 1.0)
    k.block(STONE, 2.9, 6.0, -0.5, 1.15, 0.3, 1.15)
    k.flat(LAWN, -0.8, 4.6, 8.0, 2.4, thick=0.06)  # Princes Street bahçeleri
    return k.centred()


def milan():
    k = Kit()
    k.flat(STONE, 0, 3.6, 7.0, 3.0)
    k.block(MARBLE, 0, 0, 0, 4.6, 3.0, 4.2)
    k.gable(WHITE, 0, 3.0, 0, 4.2, 4.6, 1.3, ry=90)
    k.block(MARBLE, 0, 0, 2.2, 4.6, 3.6, 0.4)
    for x in (-2.2, -1.1, 0, 1.1, 2.2):
        k.cyl(WHITE, x, 3.6, 2.2, 1.5, 0.24)
    k.cyl(WHITE, 0, 4.0, -0.4, 3.6, 0.45)
    k.ball(GOLD, 0, 7.75, -0.4, 0.35)
    return k.centred()


# =============================================================================== Doğu Avrupa

def istanbul():
    k = Kit()
    k.flat(STONE, 0, 1.6, 8.6, 11.2)
    k.block(MARBLE, 0, 0, -1.6, 5.0, 2.0, 5.0)
    k.cyl(MARBLE, 0, 2.0, -1.6, 0.55, 3.0)
    k.ball(LEAD, 0, 2.55, -1.6, 3.9)
    for dx, dz in ((1.85, 0), (-1.85, 0), (0, 1.85), (0, -1.85)):
        k.ball(LEAD, dx, 2.05, -1.6 + dz, 2.1)
    k.block(MARBLE, 0, 0, 3.3, 5.0, 1.1, 3.2)
    for x, z, h in ((-3.1, -4.7, 7.4), (3.1, -4.7, 7.4), (-3.1, 1.5, 7.8), (3.1, 1.5, 7.8), (-3.1, 4.9, 6.6),
                    (3.1, 4.9, 6.6)):
        k.cyl(WHITE, x, 0, z, h, 0.34)
        k.cyl(LEAD, x, h, z, 0.9, 0.22)
    return k.centred()


def athens():
    k = Kit()
    k.block(ROCK, 0, 0, 0, 9.2, 1.8, 5.6, ry=4)
    k.block(ROCK, 0.4, 0, 0.2, 7.2, 2.4, 4.2, ry=-10)
    k.block(MARBLE, 0, 2.4, 0, 6.2, 0.3, 3.0)
    k.block(STONE, 0, 2.7, 0, 4.6, 2.2, 1.5)
    for i in range(6):
        x = -2.6 + i * 1.04
        for z in (1.25, -1.25):
            k.cyl(MARBLE, x, 2.7, z, 2.5, 0.38)
    k.block(MARBLE, 0, 5.2, 0, 6.2, 0.45, 3.0)
    k.gable(MARBLE, 0, 5.65, 0, 6.2, 3.0, 0.65)
    return k.centred()


def prague():
    k = Kit()
    k.block(ROCK, 0, 0, 0, 11.0, 0.6, 6.4)
    k.block(CREAM, 0, 0.6, 1.8, 9.0, 2.0, 1.8)
    k.gable(TERRACOTTA, 0, 2.6, 1.8, 9.0, 1.8, 0.8)
    k.block(CREAM, -4.4, 0.6, -0.6, 1.8, 2.0, 4.0)
    k.gable(TERRACOTTA, -4.4, 2.6, -0.6, 4.0, 1.8, 0.8, ry=90)
    # Aziz Vitus Katedrali
    k.block(CATHEDRAL, 0.6, 0.6, -1.6, 5.6, 3.4, 1.9)
    k.gable(SLATE_GREEN, 0.6, 4.0, -1.6, 5.6, 1.9, 1.3)
    for z in (-2.15, -1.05):
        k.block(CATHEDRAL, -2.6, 0.6, z, 0.7, 5.6, 0.7)
        k.gable(SLATE, -2.6, 6.2, z, 0.75, 0.75, 1.9, ry=90)
    k.block(CATHEDRAL, 1.4, 0.6, -0.4, 1.3, 6.4, 1.3)
    k.ball(COPPER, 1.4, 7.3, -0.4, 1.25)
    k.ball(COPPER, 1.4, 8.1, -0.4, 0.6)
    k.cyl(GOLD, 1.4, 8.35, -0.4, 0.75, 0.14)
    return k.centred()


def warsaw():
    k = Kit()
    k.flat(STONE, 0, 0, 10.0, 7.0)
    k.block(STONE_WARM, 0, 0, 0, 7.2, 2.0, 4.0)
    k.block(STONE_WARM, 0, 2.0, 0, 4.0, 3.0, 3.0)
    k.block(STONE_WARM, 0, 5.0, 0, 2.8, 2.6, 2.2)
    k.block(STONE_WARM, 0, 7.6, 0, 2.0, 2.0, 1.6)
    k.block(STONE, 0, 9.6, 0, 1.3, 1.4, 1.1)
    k.cyl(GOLD, 0, 11.0, 0, 2.3, 0.28)
    for sx in (-1, 1):
        for sz in (-1, 1):
            k.block(STONE, sx * 1.75, 5.0, sz * 1.25, 0.4, 0.9, 0.4)
    return k.centred()


def kyiv():
    k = Kit()
    k.flat(STONE, 0, 0.6, 11.0, 6.0)
    k.block(WHITE, -1.6, 0, 0, 4.2, 2.4, 3.2)
    k.cyl(WHITE, -1.6, 2.4, 0, 1.3, 1.3)
    k.ball(GOLD, -1.6, 4.0, 0, 1.55)
    for dx, dz in ((-1.3, -0.9), (1.3, -0.9), (-1.3, 0.9), (1.3, 0.9)):
        k.cyl(WHITE, -1.6 + dx, 2.4, dz, 0.7, 0.85)
        k.ball(GOLD, -1.6 + dx, 3.35, dz, 1.0)
    # Lavra çan kulesi
    bx = 3.6
    k.block(WHITE, bx, 0, 0.6, 1.8, 3.0, 1.8)
    k.block(COPPER, bx, 3.0, 0.6, 1.45, 2.4, 1.45)
    k.block(WHITE, bx, 5.4, 0.6, 1.1, 2.0, 1.1)
    k.ball(GOLD, bx, 7.85, 0.6, 1.0)
    k.cyl(GOLD, bx, 8.3, 0.6, 1.2, 0.14)
    return k.centred()


def budapest():
    k = Kit()
    k.flat(WATER, 0, 2.9, 14.0, 2.6)
    k.block(CREAM, 0, 0, 0, 10.4, 2.2, 2.4)
    k.gable(RED, 0, 2.2, 0, 10.4, 2.4, 0.95)
    k.cyl(CREAM, 0, 2.2, 0, 1.7, 2.3)
    k.ball(RED, 0, 3.9, 0, 2.6)
    k.cyl(CREAM, 0, 5.15, 0, 1.6, 0.3)
    for x in (-4.6, -2.3, 2.3, 4.6):
        k.cyl(CREAM, x, 2.2, 1.05, 1.9, 0.34)
    return k.centred()


# =============================================================================== Çin

def beijing():
    k = Kit()
    k.flat(STONE, 0, 3.4, 10.5, 3.2)
    # Tiananmen
    k.block(RED, 0, 0, 0, 9.0, 2.9, 3.0)
    for x in (-2.6, 0, 2.6):
        k.block(RED_DARK, x, 0, 1.52, 1.0, 1.6, 0.06, shadow=False)
    k.block(WHITE, 0, 2.9, 0, 7.6, 0.25, 2.6)
    k.block(RED, 0, 3.15, 0, 6.6, 1.6, 2.0)
    k.block(ROOF_GOLD, 0, 4.75, 0, 8.0, 0.25, 3.2)
    k.gable(ROOF_GOLD, 0, 5.0, 0, 7.0, 2.6, 1.15)
    # Gök Tapınağı
    tx, tz = 8.2, -1.2
    k.cyl(WHITE, tx, 0, tz, 0.5, 4.4)
    k.cyl(WHITE, tx, 0.5, tz, 0.5, 3.6)
    k.cyl(RED, tx, 1.0, tz, 1.3, 2.5)
    k.cyl("6F8FA8", tx, 2.3, tz, 0.4, 3.2)
    k.cyl(RED, tx, 2.7, tz, 1.0, 2.0)
    k.cyl("6F8FA8", tx, 3.7, tz, 0.38, 2.6)
    k.cyl(RED, tx, 4.08, tz, 0.9, 1.4)
    k.cyl("6F8FA8", tx, 4.98, tz, 0.38, 1.95)
    k.ball(GOLD, tx, 5.55, tz, 0.75)
    return k.centred()


def shanghai():
    k = Kit()
    # Doğu İncisi kulesi
    for i in range(3):
        t = math.radians(90 + i * 120)
        k.cyl(STEEL, 0.6 * math.cos(t), 0, 0.6 * math.sin(t), 8.8, 0.42)
        k.beam(STEEL_DARK, (2.4 * math.cos(t), 0, 2.4 * math.sin(t)), (0.5 * math.cos(t), 3.0, 0.5 * math.sin(t)),
               0.34)
    k.ball(PINK, 0, 3.2, 0, 2.6)
    k.ball(PINK, 0, 8.7, 0, 1.9)
    k.cyl(STEEL, 0, 9.6, 0, 1.6, 0.48)
    k.ball(PINK, 0, 11.35, 0, 0.8)
    k.cyl(STEEL, 0, 11.7, 0, 2.0, 0.2)
    # Lujiazui kuleleri
    sx = 5.6
    k.block(GLASS, sx, 0, -1.4, 1.9, 5.2, 1.9)
    k.block(GLASS, sx, 5.2, -1.4, 1.62, 4.0, 1.62, ry=18)
    k.block(GLASS, sx, 9.2, -1.4, 1.3, 3.2, 1.3, ry=36)
    k.block(GLASS_DARK, sx, 12.4, -1.4, 0.9, 0.6, 0.9, ry=50)
    k.block(STEEL, sx + 2.6, 0, 0.3, 1.7, 11.0, 1.25)
    k.block(STEEL_DARK, sx + 2.6, 11.0, 0.3, 1.2, 0.6, 1.0)
    jx = sx - 0.2
    k.block(STONE, jx, 0, 2.0, 1.6, 6.0, 1.6)
    k.block(STONE, jx, 6.0, 2.0, 1.2, 2.8, 1.2)
    k.block(STONE, jx, 8.8, 2.0, 0.8, 1.4, 0.8)
    k.cyl(GOLD, jx, 10.2, 2.0, 1.0, 0.18)
    return k.centred()


def hong_kong():
    k = Kit()
    k.flat(WATER, 0, 3.2, 11.0, 2.2)
    k.block(ROCK, 0.6, 0, -3.4, 10.4, 1.4, 2.6)  # Victoria Tepesi'nin eteği
    k.block(TREE, 0.2, 1.4, -3.6, 6.4, 1.0, 1.8)
    k.block(GLASS, -2.4, 0, 0, 1.6, 12.0, 1.6)
    k.block(GLASS_DARK, -2.4, 12.0, 0, 1.0, 0.8, 1.0)
    k.block(STEEL, 0, 0, -0.6, 1.6, 9.2, 1.6)
    k.wedge(STEEL, 0, 10.45, -0.6, 1.6, 2.5, 1.6, ry=45)
    k.block(GLASS_DARK, 2.1, 0, 0.4, 1.4, 7.0, 1.4)
    k.block(STONE, 3.9, 0, -0.4, 1.3, 5.6, 1.3)
    k.block(GLASS, -4.1, 0, -0.6, 1.4, 6.2, 1.4)
    k.block(STEEL_DARK, 1.2, 0, 1.4, 1.1, 4.2, 1.1)
    k.block(GLASS, -0.9, 0, 1.3, 1.0, 3.4, 1.0)
    k.block(WHITE, 4.6, 0, 3.4, 2.2, 0.5, 1.1)  # Yıldız feribotu iskelesi
    return k.centred()


def guangzhou():
    k = Kit()
    k.flat(STONE, 0, 0, 5.4, 5.4)
    n = 8
    for i in range(n):
        t0 = 2 * math.pi * i / n
        t1 = t0 + math.radians(130)
        k.beam(STEEL, (1.9 * math.cos(t0), 0, 1.9 * math.sin(t0)), (1.2 * math.cos(t1), 10.2, 1.2 * math.sin(t1)),
               0.2)
    k.cyl(STEEL_DARK, 0, 0, 0, 10.4, 0.6)
    k.cyl(CORAL, 0, 10.2, 0, 0.3, 2.6)
    k.cyl(STEEL, 0, 10.5, 0, 3.0, 0.24)
    return k.centred()


def xian():
    k = Kit()
    k.block("9C958C", 0, 0, 0, 4.2, 1.8, 4.2)
    k.block(RED, 0, 1.8, 0, 2.6, 1.3, 2.6)
    k.block("7E9C8A", 0, 3.1, 0, 3.8, 0.28, 3.8)
    k.block(RED, 0, 3.38, 0, 2.0, 0.9, 2.0)
    k.block("7E9C8A", 0, 4.28, 0, 3.0, 0.28, 3.0)
    k.spire("7E9C8A", 0, 4.56, 0, 2.0, 1.3)
    k.ball(GOLD, 0, 5.95, 0, 0.45)
    return k.centred()


# =============================================================================== Japonya

def tokyo():
    k = Kit()
    k.block(WHITE, 0, 0, 0, 3.4, 0.9, 3.0)
    for sx in (-1, 1):
        for sz in (-1, 1):
            k.beam(CORAL, (sx * 2.3, 0.9, sz * 2.3), (sx * 0.9, 4.6, sz * 0.9), 0.55)
            k.beam(CORAL, (sx * 0.88, 4.9, sz * 0.88), (sx * 0.42, 9.0, sz * 0.42), 0.36)
    k.block(WHITE, 0, 4.5, 0, 2.35, 0.55, 2.35)
    k.block(WHITE, 0, 9.0, 0, 1.25, 0.5, 1.25)
    k.block(CORAL, 0, 9.5, 0, 0.6, 2.2, 0.6)
    k.block(WHITE, 0, 11.7, 0, 0.5, 0.45, 0.5)
    k.cyl(WHITE, 0, 12.15, 0, 1.7, 0.18)
    return k.centred()


def kyoto():
    k = Kit()
    k.flat(SAND, 0, 1.8, 6.0, 8.6)
    y = 0.0
    for i in range(5):
        body = 2.0 - 0.24 * i
        roof = 3.2 - 0.34 * i
        k.block(WOOD, 0, y, 0, body, 1.1, body)
        k.block(ROOF_DARK, 0, y + 1.1, 0, roof, 0.24, roof)
        y += 1.34
    k.cyl(BRONZE, 0, y, 0, 2.1, 0.18)
    # torii
    for x in (-1.4, 1.4):
        k.cyl(CORAL, x, 0, 4.9, 3.0, 0.32)
    k.block(DARK, 0, 3.0, 4.9, 3.8, 0.3, 0.42)
    k.block(CORAL, 0, 2.35, 4.9, 3.0, 0.22, 0.28)
    return k.centred()


def osaka():
    k = Kit()
    k.block("B5ADA2", 0, 0, 0, 5.2, 1.6, 5.2)
    k.block("C2BBB1", 0, 1.6, 0, 4.3, 0.35, 4.3)
    y = 1.95
    for body_w, body_d, h in ((3.4, 3.0, 1.25), (2.8, 2.4, 1.1), (2.2, 1.9, 1.0)):
        k.block(WHITE, 0, y, 0, body_w, h, body_d)
        k.block("86A398", 0, y + h, 0, body_w + 0.7, 0.24, body_d + 0.6)
        y += h + 0.24
    k.block(WHITE, 0, y, 0, 1.6, 0.9, 1.3)
    k.gable("86A398", 0, y + 0.9, 0, 2.0, 1.7, 0.75)
    for x in (-0.85, 0.85):
        k.ball(GOLD, x, y + 1.62, 0, 0.26)
    return k.centred()


# =============================================================================== Kuzey Amerika

def new_york():
    k = Kit()
    # Özgürlük heykeli: sudaki yıldız kale adacığı
    lx, lz = -5.4, 2.6
    k.flat(WATER, lx, lz, 5.4, 5.4)
    k.block(STONE, lx, 0, lz, 2.9, 0.3, 2.9)
    k.block(STONE, lx, 0, lz, 2.9, 0.3, 2.9, ry=45)
    k.block(STONE_WARM, lx, 0.3, lz, 1.3, 2.0, 1.3)
    k.block(COPPER, lx, 2.3, lz, 0.8, 2.4, 0.7)
    k.ball(COPPER, lx, 4.95, lz, 0.55)
    k.beam(COPPER, (lx + 0.28, 4.3, lz), (lx + 0.5, 5.65, lz), 0.22)
    k.ball(GOLD, lx + 0.52, 5.8, lz, 0.34)
    # Manhattan kuleleri
    k.block(STONE_WARM, 0.4, 0, -0.6, 1.7, 7.6, 1.5)
    k.block(STONE_WARM, 0.4, 7.6, -0.6, 1.15, 2.4, 1.05)
    k.block(STONE, 0.4, 10.0, -0.6, 0.7, 1.2, 0.65)
    k.cyl(STONE, 0.4, 11.2, -0.6, 1.7, 0.22)
    k.block(GLASS, 3.2, 0, 1.2, 1.7, 9.6, 1.7, ry=45)
    k.block(GLASS_DARK, 3.2, 9.6, 1.2, 1.1, 1.0, 1.1)
    k.cyl(WHITE, 3.2, 10.6, 1.2, 2.8, 0.15)
    k.block(STEEL, 2.4, 0, -2.6, 1.25, 6.6, 1.25)
    k.block(STEEL, 2.4, 6.6, -2.6, 0.9, 1.0, 0.9)
    k.block(STEEL, 2.4, 7.6, -2.6, 0.6, 0.9, 0.6)
    k.cyl(STEEL, 2.4, 8.5, -2.6, 1.5, 0.15)
    k.block(STONE, -1.6, 0, -2.0, 1.5, 6.0, 1.4)
    k.block(GLASS_DARK, 4.6, 0, -1.0, 1.3, 5.2, 1.3)
    return k.centred()


def washington():
    k = Kit()
    k.flat(LAWN, 2.4, 0, 9.4, 2.2)
    k.flat(WATER, 4.0, 0, 3.0, 0.9, y0=0.06)
    # Kongre binası
    cx = -4.2
    k.block(WHITE, cx, 0, 0, 2.6, 2.0, 3.0)
    for z in (-3.1, 3.1):
        k.block(WHITE, cx, 0, z, 2.2, 1.6, 3.2)
    k.cyl(WHITE, cx, 2.0, 0, 1.3, 2.0)
    k.ball(WHITE, cx, 3.3, 0, 2.2)
    k.cyl(WHITE, cx, 4.3, 0, 0.75, 0.4)
    k.ball(STONE, cx, 5.15, 0, 0.26)
    # Anıt (dikilitaş)
    k.block(WHITE, 7.6, 0, 0, 0.9, 10.4, 0.9)
    k.spire(STONE, 7.6, 10.4, 0, 0.9, 0.9)
    return k.centred()


def chicago():
    k = Kit()
    heights = {(-1, -1): 6.2, (0, -1): 10.6, (1, -1): 8.2, (-1, 0): 10.6, (0, 0): 12.4, (1, 0): 12.4,
               (-1, 1): 8.2, (0, 1): 10.6, (1, 1): 6.2}
    for (gx, gz), h in heights.items():
        k.block(DARK, gx * 0.78, 0, gz * 0.78, 0.8, h, 0.8)
    for gx in (0, 1):
        k.cyl(WHITE, gx * 0.78, 12.4, 0, 1.6, 0.15)
    hx = 4.4
    k.block(DARK, hx, 0, 1.4, 1.5, 10.6, 1.2)
    k.block("7C8186", hx, 10.6, 1.4, 1.2, 0.4, 0.9)
    for dz in (-0.25, 0.25):
        k.cyl(WHITE, hx, 11.0, 1.4 + dz, 1.8, 0.14)
    k.block(STONE, -3.0, 0, 1.6, 1.6, 6.4, 1.4)
    return k.centred()


def toronto():
    k = Kit()
    for i in range(3):
        t = math.radians(90 + i * 120)
        k.beam(STONE, (1.6 * math.cos(t), 0, 1.6 * math.sin(t)), (0.2 * math.cos(t), 3.4, 0.2 * math.sin(t)), 0.45)
    k.cyl(STONE, 0, 0, 0, 8.6, 0.66)
    k.cyl(STONE, 0, 8.4, 0, 0.8, 1.9)
    k.cyl(GLASS_DARK, 0, 8.6, 0, 0.3, 2.2)
    k.cyl(STONE, 0, 9.2, 0, 1.9, 0.38)
    k.ball(STONE, 0, 11.15, 0, 0.55)
    k.cyl(CORAL, 0, 11.4, 0, 2.2, 0.18)
    k.cyl(WHITE, 4.6, 0, 1.4, 1.0, 3.8)
    k.ball(WHITE, 4.6, 0.6, 1.4, 3.0)
    return k.centred()


def san_francisco():
    k = Kit()
    k.flat(WATER, 0, 0, 7.5, 5.4)
    k.block(ORANGE, 0, 1.75, 0, 0.95, 0.26, 13.2)
    towers = (-3.3, 3.3)
    for tz in towers:
        for x in (-0.42, 0.42):
            k.block(ORANGE, x, 0, tz, 0.34, 6.1, 0.4)
        for y in (3.3, 5.7):
            k.block(ORANGE, 0, y, tz, 1.1, 0.24, 0.3)
    top = 6.0

    def cable_y(z):
        return 2.25 + (top - 2.25) * (z / 3.3) ** 2

    zs = [-3.3, -1.65, 0.0, 1.65, 3.3]
    for z0, z1 in zip(zs, zs[1:]):
        k.beam(ORANGE, (0, cable_y(z0), z0), (0, cable_y(z1), z1), 0.14)
    for tz, end in ((-3.3, -6.5), (3.3, 6.5)):
        k.beam(ORANGE, (0, top, tz), (0, 1.95, end), 0.14)
    return k.centred()


def seattle():
    k = Kit()
    k.flat(LAWN, 0, 0, 5.6, 5.6, ry=15)
    for i in range(3):
        t = math.radians(90 + i * 120)
        waist = (0.45 * math.cos(t + 0.6), 4.2, 0.45 * math.sin(t + 0.6))
        k.beam(WHITE, (1.5 * math.cos(t), 0, 1.5 * math.sin(t)), waist, 0.26)
        k.beam(WHITE, waist, (0.95 * math.cos(t), 8.2, 0.95 * math.sin(t)), 0.26)
    k.cyl(WHITE, 0, 0, 0, 8.4, 0.42)
    k.cyl(ROOF_GOLD, 0, 8.2, 0, 0.5, 3.1)
    k.cyl(WHITE, 0, 8.7, 0, 0.45, 2.2)
    k.cyl(WHITE, 0, 9.15, 0, 2.6, 0.16)
    return k.centred()


def st_louis():
    k = Kit()
    k.flat(LAWN, 0, 0, 10.0, 4.0)
    span, height, n = 4.6, 9.6, 10
    a = 1.6  # katener eğriliği
    cosh_max = math.cosh(span / a)
    pts = []
    for i in range(n + 1):
        x = -span + 2 * span * i / n
        y = height * (cosh_max - math.cosh(x / a)) / (cosh_max - 1)
        pts.append((x, y, 0))
    for p, q in zip(pts, pts[1:]):
        k.beam(STEEL, p, q, 0.46, 0.46)
    return k.centred()


# =============================================================================== katalog

LANDMARKS = [
    # Avrupa
    {"city": "paris", "id": "paris_eiffel", "tr": "Eyfel Kulesi", "en": "Eiffel Tower", "build": eiffel,
     "bearing": 235, "distance": 24},
    {"city": "london", "id": "london_westminster", "tr": "Westminster ve Kule Köprüsü",
     "en": "Westminster and Tower Bridge", "build": london, "bearing": 200, "distance": 26},
    {"city": "berlin", "id": "berlin_gate", "tr": "Brandenburg Kapısı", "en": "Brandenburg Gate", "build": berlin,
     "bearing": 250, "distance": 24},
    {"city": "rome", "id": "rome_colosseum", "tr": "Kolezyum", "en": "Colosseum", "build": rome, "bearing": 150,
     "distance": 24},
    {"city": "amsterdam", "id": "amsterdam_canals", "tr": "Kanal evleri", "en": "Canal houses", "build": amsterdam,
     "bearing": 200, "distance": 22},
    {"city": "barcelona", "id": "barcelona_basilica", "tr": "Sagrada Família", "en": "Sagrada Família",
     "build": barcelona, "bearing": 330, "distance": 22},
    {"city": "madrid", "id": "madrid_palace", "tr": "Kraliyet Sarayı", "en": "Royal Palace", "build": madrid,
     "bearing": 260, "distance": 24},
    {"city": "vienna", "id": "vienna_stephansdom", "tr": "Stephansdom ve Prater", "en": "St. Stephen's and Prater",
     "build": vienna, "bearing": 200, "distance": 24},
    {"city": "brussels", "id": "brussels_atomium", "tr": "Atomium", "en": "Atomium", "build": brussels,
     "bearing": 330, "distance": 22},
    {"city": "venice", "id": "venice_san_marco", "tr": "San Marco", "en": "St Mark's", "build": venice,
     "bearing": 160, "distance": 18},
    {"city": "florence", "id": "florence_duomo", "tr": "Floransa Katedrali", "en": "Florence Cathedral",
     "build": florence, "bearing": 200, "distance": 19},
    {"city": "milan", "id": "milan_duomo", "tr": "Milano Katedrali", "en": "Milan Cathedral", "build": milan,
     "bearing": 200, "distance": 20},
    {"city": "munich", "id": "munich_frauenkirche", "tr": "Frauenkirche", "en": "Frauenkirche", "build": munich,
     "bearing": 200, "distance": 19},
    {"city": "edinburgh", "id": "edinburgh_castle", "tr": "Edinburgh Kalesi", "en": "Edinburgh Castle",
     "build": edinburgh, "bearing": 250, "distance": 19},
    # Doğu Avrupa
    {"city": "istanbul", "id": "istanbul_mosque", "tr": "Sultanahmet Camii", "en": "Blue Mosque", "build": istanbul,
     "bearing": 200, "distance": 22},
    {"city": "athens", "id": "athens_acropolis", "tr": "Akropolis", "en": "Acropolis", "build": athens,
     "bearing": 220, "distance": 21},
    {"city": "prague", "id": "prague_castle", "tr": "Prag Kalesi", "en": "Prague Castle", "build": prague,
     "bearing": 290, "distance": 22},
    {"city": "warsaw", "id": "warsaw_palace", "tr": "Kültür ve Bilim Sarayı", "en": "Palace of Culture",
     "build": warsaw, "bearing": 220, "distance": 20},
    {"city": "kyiv", "id": "kyiv_sophia", "tr": "Ayasofya ve Lavra", "en": "St Sophia and Lavra", "build": kyiv,
     "bearing": 200, "distance": 21},
    {"city": "budapest", "id": "budapest_parliament", "tr": "Parlamento", "en": "Parliament", "build": budapest,
     "bearing": 270, "distance": 21},
    # Çin
    {"city": "beijing", "id": "beijing_tiananmen", "tr": "Tiananmen ve Gök Tapınağı",
     "en": "Tiananmen and Temple of Heaven", "build": beijing, "bearing": 200, "distance": 24},
    {"city": "shanghai", "id": "shanghai_pearl", "tr": "Doğu İncisi ve Lujiazui", "en": "Pearl Tower and Lujiazui",
     "build": shanghai, "bearing": 90, "distance": 22},
    {"city": "hong_kong", "id": "hong_kong_skyline", "tr": "Victoria Limanı", "en": "Victoria Harbour",
     "build": hong_kong, "bearing": 180, "distance": 18},
    {"city": "guangzhou", "id": "guangzhou_tower", "tr": "Kanton Kulesi", "en": "Canton Tower", "build": guangzhou,
     "bearing": 160, "distance": 18},
    {"city": "xi_an", "id": "xian_bell_tower", "tr": "Çan Kulesi", "en": "Bell Tower", "build": xian,
     "bearing": 200, "distance": 17},
    # Japonya
    {"city": "tokyo", "id": "tokyo_tower", "tr": "Tokyo Kulesi", "en": "Tokyo Tower", "build": tokyo,
     "bearing": 220, "distance": 20},
    {"city": "kyoto", "id": "kyoto_pagoda", "tr": "Beş katlı pagoda", "en": "Five-storey pagoda", "build": kyoto,
     "bearing": 200, "distance": 17},
    {"city": "osaka", "id": "osaka_castle", "tr": "Osaka Kalesi", "en": "Osaka Castle", "build": osaka,
     "bearing": 60, "distance": 18},
    # Kuzey Amerika
    {"city": "new_york", "id": "new_york_harbor", "tr": "Özgürlük Heykeli ve Manhattan",
     "en": "Liberty and Manhattan", "build": new_york, "bearing": 220, "distance": 22},
    {"city": "washington_d_c", "id": "washington_mall", "tr": "Kongre ve Anıt", "en": "Capitol and Monument",
     "build": washington, "bearing": 200, "distance": 22},
    {"city": "chicago", "id": "chicago_towers", "tr": "Chicago kuleleri", "en": "Chicago towers", "build": chicago,
     "bearing": 250, "distance": 18},
    {"city": "toronto", "id": "toronto_tower", "tr": "CN Kulesi", "en": "CN Tower", "build": toronto,
     "bearing": 200, "distance": 18},
    {"city": "san_francisco", "id": "san_francisco_bridge", "tr": "Golden Gate Köprüsü", "en": "Golden Gate Bridge",
     "build": san_francisco, "bearing": 330, "distance": 20},
    {"city": "seattle", "id": "seattle_needle", "tr": "Space Needle", "en": "Space Needle", "build": seattle,
     "bearing": 320, "distance": 17},
    {"city": "st_louis", "id": "st_louis_arch", "tr": "Gateway Kemeri", "en": "Gateway Arch", "build": st_louis,
     "bearing": 90, "distance": 17},
]
