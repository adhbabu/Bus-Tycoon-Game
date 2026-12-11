#!/usr/bin/env python3
"""Mağaza görselleri: oyun simgesi (EN/TR) ve beş tanıtım görseli (EN/TR), vitrin dökümünden.

    python3 tools/make_store_art.py sim-showcase.txt.gz [--out store] [--cache .art-cache] [--only icon,en-1,…]

Dökümü CI üretir (`roblox-build` dalı):

    git fetch origin roblox-build && git show origin/roblox-build:sim-showcase.txt.gz > sim-showcase.txt.gz

Çıktılar (`--out` altında): icon-512.png, icon-512-tr.png, thumbnails/en-1..5.jpg, thumbnails/tr-1..5.jpg ve
thumbnail-1920x1080.jpg (en-1'in kopyası).

Her şey koddan çizilir, dışarıdan resim kullanılmaz:
  * Arka planlar: render_sim.py'nin aynı dökümden çizdiği gerçek harita görünümleri (hat şeritleri, duraklar,
    otobüsler, köprüler, simge yapılar). Renkler biraz canlandırılır, kenarlara derinlik bulanıklığı eklenir.
  * Büyük otobüsler: src/shared/Models/BusModels.luau'daki altı modelin parça parça Python kopyası (aynı ölçüler;
    Config.BUSES ve Models/Palette). Kendi küçük z-tamponlu çizicisiyle, kalın çizgi ve yumuşak ışıkla çizilir.
    BusModels.luau değişirse aşağıdaki BUS_BUILDERS da güncellenmelidir. Filo sırası (3. görsel) oyundaki renkleri
    gösterir; simgedeki ve kapaklardaki büyük otobüsler daha davetkâr bir renk düzeniyle (LIVERIES) boyanır.
  * Para dolarla gösterilir ($ simgeli altın paralar, "+$2.5K", TR "+$2.500").
  * Yazı: depodaki Inter ExtraBold (Assets/_Project/Resources/BusTycoon/Fonts, SIL OFL). Kalın koyu dış çizgi,
    alttan kabartma gölgesi, renk geçişli dolgu.
  * Görsellerde yalnız oyunda olan şeyler vardır; "yakında" gelecek özellikler açıkça YAKINDA/SOON diye yazılır.
Çıktı her çalıştırmada aynıdır (sabit tohum). Görünüm çizimleri `--cache` klasöründe saklanır (yeniden çizmek için
klasörü silin).
"""
import argparse
import hashlib
import math
import os
import random
import shutil
import sys
import tempfile

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import render_sim  # noqa: E402  (aynı klasördeki harita çizici)

REPO = os.path.dirname(os.path.dirname(HERE))
FONT_FILES = [
    os.path.join(REPO, "Assets/_Project/Resources/BusTycoon/Fonts/Inter-ExtraBold.ttf"),
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]
# Tanıtım görseli 1920×1080. Roblox bazı yüzeylerde 4:3'e yakın kırpar: yazılar ortadaki x 250..1670 bandında kalır.
W, H = 1920, 1080


def hex_rgb(text):
    text = text.lstrip("#")
    return (int(text[0:2], 16), int(text[2:4], 16), int(text[4:6], 16))


# ================================================================ otobüs modelleri (BusModels.luau kopyası)
PAL = {
    "busGlass": hex_rgb("#2E3A44"), "busDoor": hex_rgb("#24303A"), "tire": hex_rgb("#2A2624"),
    "hub": hex_rgb("#C9C4BC"), "bumper": hex_rgb("#3A3A40"), "headlight": hex_rgb("#FFF4D6"),
    "taillight": hex_rgb("#E0453A"), "display": hex_rgb("#FFB347"), "battery": hex_rgb("#E6EEEC"),
    "cream": hex_rgb("#FFF3D6"), "ink": hex_rgb("#3A2A1E"), "metal": hex_rgb("#4A4448"), "trim": hex_rgb("#FFF7E6"),
}
# Config.BUSES: kimlik, boy, gövde rengi (galeri sırası: ucuzdan pahalıya, sonda VIP geçişli altın iki katlı)
BUSES = [
    ("dolmus", 12, "#F2C230"),
    ("midibus", 15, "#4FA3D9"),
    ("sehir", 20, "#E0533D"),
    ("koruklu", 30, "#3FA66B"),
    ("elektrik", 20, "#7FD3C8"),
    ("vip_altin", 22, "#F4B63E"),
]
BUS_WIDTH = 8
BUS_BOTTOM = 0.9
ROT_Y180 = np.array([[-1.0, 0, 0], [0, 1.0, 0], [0, 0, -1.0]])


class Model:
    def __init__(self):
        self.parts = []

    def add(self, name, size, pos, color, material="SmoothPlastic", shape="Block", rot=None):
        self.parts.append({
            "name": name, "shape": shape, "size": np.array(size, dtype=float), "pos": np.array(pos, dtype=float),
            "rot": np.eye(3) if rot is None else rot, "color": tuple(color), "material": material, "alpha": 1.0,
        })

    def pair(self, name, size, x, y, z, color, material="SmoothPlastic"):
        self.add(name, size, (x, y, z), color, material)
        self.add(name, size, (-x, y, z), color, material)


def lerp_color(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def _wheel(m, x, z, radius, tire):
    d = radius * 2
    m.add("Wheel", (tire, d, d), (x, radius, z), PAL["tire"], shape="Cylinder")
    side = 1 if x > 0 else -1
    m.add("Hub", (0.15, d * 0.55, d * 0.55), (x + side * (tire / 2 + 0.05), radius, z), PAL["hub"], shape="Cylinder")


def _axles(m, positions, radius, tire, half_width):
    x = half_width - tire / 2 + 0.15
    for z in positions:
        _wheel(m, x, z, radius, tire)
        _wheel(m, -x, z, radius, tire)


def _right_door(m, z0, z1, y0, y1, half_width):
    m.add("Door", (0.14, y1 - y0, z1 - z0), (half_width + 0.09, (y0 + y1) / 2, (z0 + z1) / 2), PAL["busDoor"])


def _pillars(m, positions, y0, y1, color):
    for z in positions:
        m.pair("Pillar", (0.14, y1 - y0, 0.45), BUS_WIDTH / 2 + 0.07, (y0 + y1) / 2, z, color)


def _pillar_spots(start, stop, step, doors):
    spots, z = [], start
    while z <= stop + 1e-6:
        if all(not (door[0] - 0.6 < z < door[1] + 0.6) for door in doors):
            spots.append(z)
        z += step
    return spots


def _section(m, color, z0, z1, top):
    length, mid = z1 - z0, (z0 + z1) / 2
    m.add("Body", (BUS_WIDTH, top - BUS_BOTTOM, length), (0, (top + BUS_BOTTOM) / 2, mid), color)
    m.add("Roof", (BUS_WIDTH - 0.6, 0.5, length - 0.8), (0, top + 0.25, mid), color)
    g0, g1 = top - 4.1, top - 1.0
    m.pair("Window", (0.12, g1 - g0, length - 2.2), BUS_WIDTH / 2 + 0.04, (g0 + g1) / 2, mid, PAL["busGlass"])
    m.pair("Stripe", (0.12, 0.5, length - 0.4), BUS_WIDTH / 2 + 0.05, BUS_BOTTOM + 1.65, mid, PAL["cream"])


def _front_end(m, front, top):
    z = front - 0.06
    m.add("Windshield", (BUS_WIDTH - 1, top - 3.7, 0.12), (0, (2.6 + top - 1.1) / 2, z), PAL["busGlass"])
    m.add("Display", (BUS_WIDTH - 2.4, 0.6, 0.14), (0, top - 0.65, z), PAL["display"], "Neon")
    m.pair("Headlight", (1.3, 0.6, 0.14), BUS_WIDTH / 2 - 1.2, BUS_BOTTOM + 1.0, z, PAL["headlight"], "Neon")
    m.add("Bumper", (BUS_WIDTH + 0.1, 0.7, 0.5), (0, BUS_BOTTOM + 0.25, front - 0.1), PAL["bumper"])
    m.pair("Mirror", (0.25, 1.0, 0.5), BUS_WIDTH / 2 + 0.35, top - 1.8, front + 0.6, PAL["ink"])


def _rear_end(m, rear, top):
    z = rear + 0.06
    m.add("RearWindow", (BUS_WIDTH - 2, 2.2, 0.12), (0, top - 2.2, z), PAL["busGlass"])
    m.pair("Taillight", (0.8, 1.4, 0.14), BUS_WIDTH / 2 - 0.7, BUS_BOTTOM + 1.7, z, PAL["taillight"], "Neon")
    m.add("Bumper", (BUS_WIDTH + 0.1, 0.7, 0.5), (0, BUS_BOTTOM + 0.25, rear + 0.1), PAL["bumper"])


def _roof_unit(m, top, z, length):
    m.add("RoofUnit", (BUS_WIDTH - 3, 0.7, length), (0, top + 0.85, z), PAL["trim"])


def build_city_bus(m, length, color):
    half, top = length / 2, 7.6
    _section(m, color, -half, half, top)
    doors = [(-half + 0.6, -half + 2.6), (0.2, 2.4)]
    for door in doors:
        _right_door(m, door[0], door[1], BUS_BOTTOM + 0.3, top - 1.0, BUS_WIDTH / 2)
    _pillars(m, _pillar_spots(-half + 5.6, half - 2, 3, doors), top - 4.1, top - 1.0, color)
    _front_end(m, -half, top)
    _rear_end(m, half, top)
    _roof_unit(m, top, 2, 4)
    _axles(m, [-half + 4.4, half - 4.6], 1.4, 1.2, BUS_WIDTH / 2)


def build_midibus(m, length, color):
    half, top = length / 2, 7.2
    _section(m, color, -half, half, top)
    doors = [(-half + 0.5, -half + 2.5), (-0.4, 1.8)]
    for door in doors:
        _right_door(m, door[0], door[1], BUS_BOTTOM + 0.3, top - 1.0, BUS_WIDTH / 2)
    _pillars(m, _pillar_spots(-half + 4.4, half - 2, 3, doors), top - 4.1, top - 1.0, color)
    _front_end(m, -half, top)
    _rear_end(m, half, top)
    _roof_unit(m, top, 1, 3)
    _axles(m, [-half + 3.5, half - 3.3], 1.25, 1.1, BUS_WIDTH / 2)


def build_dolmus(m, length, color):
    half, hw = length / 2, 3.7
    top, bottom, nose = 6.4, 0.8, 2.6
    cabin_front = -half + nose
    cabin_length = half - cabin_front
    cabin_mid = (cabin_front + half) / 2
    m.add("Body", (hw * 2, top - bottom, cabin_length), (0, (top + bottom) / 2, cabin_mid), color)
    m.add("Hood", (hw * 2, 2.4, nose), (0, bottom + 1.2, -half + nose / 2), color)
    shield_bottom = bottom + 2.4
    m.add("Windshield", (hw * 2 - 0.4, top - 0.2 - shield_bottom, 1.8),
          (0, (shield_bottom + top - 0.2) / 2, cabin_front - 0.9), PAL["busGlass"], shape="Wedge")
    m.add("Roof", (hw * 2 - 0.4, 0.4, cabin_length - 0.4), (0, top + 0.2, cabin_mid), color)
    m.add("RoofSign", (2.4, 0.8, 1.0), (0, top + 0.8, cabin_front + 1.0), PAL["cream"])
    g0, g1 = 3.6, 5.9
    m.pair("Window", (0.12, g1 - g0, cabin_length - 1.0), hw + 0.04, (g0 + g1) / 2, cabin_mid + 0.2,
           PAL["busGlass"])
    for z in (cabin_front + 3.0, cabin_front + 6.0):
        m.pair("Pillar", (0.14, g1 - g0, 0.5), hw + 0.07, (g0 + g1) / 2, z, color)
    _right_door(m, cabin_front + 0.6, cabin_front + 2.8, bottom + 0.3, g1, hw)
    m.pair("Stripe", (0.12, 0.5, length - 0.3), hw + 0.05, bottom + 1.7, 0, PAL["ink"])
    front = -half - 0.06
    m.pair("Headlight", (1.1, 0.6, 0.14), hw - 1.0, bottom + 1.5, front, PAL["headlight"], "Neon")
    m.add("Grille", (2.6, 0.8, 0.12), (0, bottom + 1.1, front), PAL["metal"])
    m.add("Bumper", (hw * 2 + 0.2, 0.6, 0.4), (0, bottom + 0.2, -half - 0.1), PAL["bumper"])
    m.pair("Mirror", (0.25, 0.8, 0.4), hw + 0.3, bottom + 3.2, cabin_front - 0.2, PAL["ink"])
    rear = half + 0.06
    m.add("RearWindow", (hw * 2 - 1.6, 2.0, 0.12), (0, top - 1.6, rear), PAL["busGlass"])
    m.pair("Taillight", (0.7, 1.2, 0.14), hw - 0.5, bottom + 1.8, rear, PAL["taillight"], "Neon")
    m.add("Bumper", (hw * 2 + 0.2, 0.6, 0.4), (0, bottom + 0.2, half + 0.1), PAL["bumper"])
    _axles(m, [-half + 2.0, half - 2.2], 1.15, 1.0, hw)


def build_koruklu(m, length, color):
    half, top = length / 2, 7.6
    joint = half * 0.17
    j0, j1 = joint - 0.8, joint + 0.8
    _section(m, color, -half, j0, top)
    _section(m, color, j1, half, top)
    for k in range(3):
        shade = PAL["metal"] if k == 1 else PAL["ink"]
        m.add("Bellow", (BUS_WIDTH - 0.6, top - BUS_BOTTOM - 0.4, 0.45),
              (0, (top + BUS_BOTTOM) / 2, j0 + 0.27 + k * 0.53), shade)
    door_mid = -half * 0.33
    doors = [(-half + 0.6, -half + 2.6), (door_mid, door_mid + 2.2), (j1 + 2.6, j1 + 4.8)]
    for door in doors:
        _right_door(m, door[0], door[1], BUS_BOTTOM + 0.3, top - 1.0, BUS_WIDTH / 2)
    _pillars(m, _pillar_spots(-half + 5.6, j0 - 1.2, 2.8, doors), top - 4.1, top - 1.0, color)
    _pillars(m, _pillar_spots(j1 + 1.0, half - 2, 3, doors), top - 4.1, top - 1.0, color)
    _front_end(m, -half, top)
    _rear_end(m, half, top)
    _roof_unit(m, top, (-half + j0) / 2, 4)
    _roof_unit(m, top, (j1 + half) / 2, 3)
    _axles(m, [-half + 4.6, j0 - 2.2, half - 3.4], 1.4, 1.2, BUS_WIDTH / 2)


def build_elektrik(m, length, color):
    half, top = length / 2, 7.4
    m.add("Body", (BUS_WIDTH, top - BUS_BOTTOM, length), (0, (top + BUS_BOTTOM) / 2, 0), color)
    m.add("Roof", (BUS_WIDTH - 0.4, 0.5, length - 0.8), (0, top + 0.25, 0), color)
    skirt = lerp_color(color, PAL["ink"], 0.45)
    m.add("Skirt", (BUS_WIDTH + 0.12, 1.3, length + 0.12), (0, BUS_BOTTOM + 0.65, 0), skirt)
    m.pair("Line", (0.12, 0.25, length - 0.6), BUS_WIDTH / 2 + 0.07, BUS_BOTTOM + 1.45, 0, PAL["trim"])
    g0, g1 = top - 4.2, top - 0.8
    m.pair("Window", (0.12, g1 - g0, length - 2), BUS_WIDTH / 2 + 0.04, (g0 + g1) / 2, 0, PAL["busGlass"])
    _pillars(m, [-half * 0.3, half * 0.4], g0, g1, color)
    _right_door(m, -half + 1.2, -half + 3.2, BUS_BOTTOM + 0.3, g1, BUS_WIDTH / 2)
    _right_door(m, -0.6, 1.6, BUS_BOTTOM + 0.3, g1, BUS_WIDTH / 2)
    front = -half - 0.06
    m.add("Windshield", (BUS_WIDTH - 0.4, 4.4, 0.12), (0, 4.8, front), PAL["busGlass"])
    m.add("Display", (BUS_WIDTH - 3, 0.5, 0.16), (0, top - 0.75, front - 0.02), PAL["display"], "Neon")
    m.add("LightBar", (BUS_WIDTH - 1.4, 0.25, 0.14), (0, BUS_BOTTOM + 1.35, front - 0.01), PAL["headlight"], "Neon")
    m.pair("Headlight", (1.2, 0.5, 0.16), BUS_WIDTH / 2 - 1.0, BUS_BOTTOM + 0.85, front - 0.02, PAL["headlight"],
           "Neon")
    m.add("Bumper", (BUS_WIDTH + 0.1, 0.6, 0.4), (0, BUS_BOTTOM + 0.2, -half - 0.12), PAL["bumper"])
    m.pair("Mirror", (0.2, 0.7, 0.6), BUS_WIDTH / 2 + 0.3, top - 1.6, -half + 0.5, PAL["ink"])
    rear = half + 0.06
    m.add("RearWindow", (BUS_WIDTH - 1.6, 2.6, 0.12), (0, top - 2.0, rear), PAL["busGlass"])
    m.pair("Taillight", (0.5, 2.4, 0.14), BUS_WIDTH / 2 - 0.5, BUS_BOTTOM + 2.6, rear + 0.01, PAL["taillight"], "Neon")
    m.add("Bumper", (BUS_WIDTH + 0.1, 0.6, 0.4), (0, BUS_BOTTOM + 0.2, half + 0.12), PAL["bumper"])
    battery_y, battery_length, battery_z = top + 1.0, length * 0.45, 0.5
    m.add("Battery", (6.4, 1.0, battery_length), (0, battery_y, battery_z), PAL["battery"])
    m.add("BatteryNose", (6.4, 1.0, 2.4), (0, battery_y, battery_z - battery_length / 2 - 1.2), PAL["battery"],
          shape="Wedge")
    m.add("BatteryTail", (6.4, 1.0, 1.6), (0, battery_y, battery_z + battery_length / 2 + 0.8), PAL["battery"],
          shape="Wedge", rot=ROT_Y180)
    _axles(m, [-half + 4.2, half - 4.4], 1.3, 1.1, BUS_WIDTH / 2)


def build_vip(m, length, color):
    half, top = length / 2, 11.6
    m.add("Body", (BUS_WIDTH, top - BUS_BOTTOM, length), (0, (top + BUS_BOTTOM) / 2, 0), color)
    m.add("Roof", (BUS_WIDTH - 0.6, 0.5, length - 0.8), (0, top + 0.25, 0), color)
    side = BUS_WIDTH / 2
    m.pair("Window", (0.12, 2.6, length - 2.6), side + 0.04, 4.7, 0.3, PAL["busGlass"])
    m.pair("UpperWindow", (0.12, 3.0, length - 1.6), side + 0.04, 9.1, 0, PAL["busGlass"])
    m.pair("VipStripe", (0.12, 0.9, length - 0.2), side + 0.05, 6.75, 0, PAL["ink"])
    m.pair("Pinstripe", (0.12, 0.2, length - 0.2), side + 0.06, 7.35, 0, PAL["cream"])
    _pillars(m, [-half * 0.36, half * 0.35, half * 0.65], 3.4, 6.0, color)
    _pillars(m, [-half * 0.5, -half * 0.05, half * 0.4], 7.6, 10.6, color)
    _right_door(m, -half + 0.6, -half + 2.6, BUS_BOTTOM + 0.3, 6.0, side)
    _right_door(m, -1.4, 0.8, BUS_BOTTOM + 0.3, 6.0, side)
    front = -half - 0.06
    m.add("Windshield", (BUS_WIDTH - 0.8, 3.2, 0.12), (0, 4.4, front), PAL["busGlass"])
    m.add("UpperWindshield", (BUS_WIDTH - 0.8, 3.0, 0.12), (0, 9.2, front), PAL["busGlass"])
    m.add("Display", (BUS_WIDTH - 2.4, 0.6, 0.14), (0, 6.85, front), PAL["display"], "Neon")
    m.pair("Headlight", (1.3, 0.6, 0.14), side - 1.2, BUS_BOTTOM + 1.0, front, PAL["headlight"], "Neon")
    m.add("Bumper", (BUS_WIDTH + 0.1, 0.7, 0.5), (0, BUS_BOTTOM + 0.25, -half - 0.1), PAL["bumper"])
    m.pair("Mirror", (0.25, 1.0, 0.5), side + 0.35, 5.0, -half + 0.6, PAL["ink"])
    rear = half + 0.06
    m.add("RearWindow", (BUS_WIDTH - 2, 2.2, 0.12), (0, 4.6, rear), PAL["busGlass"])
    m.add("UpperRearWindow", (BUS_WIDTH - 1.6, 2.6, 0.12), (0, 9.2, rear), PAL["busGlass"])
    m.pair("Taillight", (0.8, 1.4, 0.14), side - 0.7, BUS_BOTTOM + 1.7, rear, PAL["taillight"], "Neon")
    m.add("Bumper", (BUS_WIDTH + 0.1, 0.7, 0.5), (0, BUS_BOTTOM + 0.25, half + 0.1), PAL["bumper"])
    for k in (-1, 0, 1):
        m.add("Marker", (0.6, 0.3, 0.3), (k * 1.6, top + 0.65, -half + 0.6), PAL["display"], "Neon")
    _axles(m, [-half + 4.2, half - 6.4, half - 3.2], 1.4, 1.2, side)


BUS_BUILDERS = {"dolmus": build_dolmus, "midibus": build_midibus, "sehir": build_city_bus,
                "koruklu": build_koruklu, "elektrik": build_elektrik, "vip_altin": build_vip}


# Kapaktaki büyük otobüslerin renk düzenleri (oyundaki gövde renginin yerine): güneşli sarı-turuncu gövde,
# altta sıcak turuncu bant, beyaz şerit ve beyaz tavan ünitesi; küçük otobüs için turkuaz.
LIVERIES = {
    "sunny": {"body": "#FFB81C", "band": "#F07A1E", "stripe": "#FFFFFF", "roof": "#FFFFFF"},
    "teal": {"body": "#1FC3B4"},
}


def _lower_band(m, length, color, height=1.45):
    """Gövdenin alt kısmına (tekerlek hizası) yanlarda ve önde/arkada renkli bant."""
    half, y = length / 2, BUS_BOTTOM + height / 2
    m.pair("Band", (0.1, height, length - 0.2), BUS_WIDTH / 2 + 0.03, y, 0, color)
    for z in (-half - 0.03, half + 0.03):
        m.add("Band", (BUS_WIDTH - 0.1, height, 0.06), (0, y, z), color)


def build_bus(model_id, livery=None):
    for ident, length, color in BUSES:
        if ident == model_id:
            m = Model()
            scheme = LIVERIES[livery] if livery else {}
            BUS_BUILDERS[ident](m, length, hex_rgb(scheme.get("body", color)))
            recolor = {"Stripe": scheme.get("stripe"), "RoofUnit": scheme.get("roof")}
            for part in m.parts:
                if recolor.get(part["name"]):
                    part["color"] = hex_rgb(recolor[part["name"]])
            if "band" in scheme:
                _lower_band(m, length, hex_rgb(scheme["band"]))
            return m
    raise KeyError(model_id)


# ================================================================ otobüs çizici (z-tamponlu, kalın çizgili)
def _cylinder_faces(part, sides=40):
    """Roblox silindiri X ekseni boyunca uzanır; büyük çizimde yuvarlak görünsün diye çok yüzlü."""
    size, rot, pos = part["size"], part["rot"], part["pos"]
    length, radius = size[0], min(size[1], size[2]) / 2
    ring = [(radius * math.cos(2 * math.pi * i / sides), radius * math.sin(2 * math.pi * i / sides))
            for i in range(sides)]
    faces = [[(length / 2, y, z) for y, z in ring], [(-length / 2, y, z) for y, z in reversed(ring)]]
    for i in range(sides):
        (y0, z0), (y1, z1) = ring[i], ring[(i + 1) % sides]
        faces.append([(-length / 2, y0, z0), (-length / 2, y1, z1), (length / 2, y1, z1), (length / 2, y0, z0)])
    return [np.array(face) @ rot.T + pos for face in faces]


def _part_faces(part):
    if part["shape"] == "Cylinder":
        faces = _cylinder_faces(part)
    else:
        faces = render_sim.faces_of(part)
    out = []
    for face in faces:
        normal = render_sim.face_normal(face)
        # render_sim'deki bazı yüzlerin köşe sırası ters: yönü parçanın merkezinden dışarı çevir
        if normal @ (face.mean(axis=0) - part["pos"]) < 0:
            normal = -normal
        out.append((face, normal))
    return out


class LookCamera:
    def __init__(self, eye, target, fov_deg, size):
        self.width, self.height = size
        self.position = np.array(eye, dtype=float)
        forward = np.array(target, dtype=float) - self.position
        forward /= np.linalg.norm(forward)
        right = np.cross(forward, np.array([0.0, 1.0, 0.0]))
        right /= np.linalg.norm(right)
        up = np.cross(right, forward)
        self.basis = np.array([right, up, forward])
        self.tan = math.tan(math.radians(fov_deg) / 2)
        self.aspect = self.width / self.height

    def project(self, points):
        rel = (np.asarray(points) - self.position) @ self.basis.T
        depth = np.maximum(rel[:, 2], 1e-3)
        x = (rel[:, 0] / (depth * self.tan * self.aspect) + 1) / 2 * self.width
        y = (1 - rel[:, 1] / (depth * self.tan)) / 2 * self.height
        return np.stack([x, y], axis=1), depth


def _smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def footprint(model):
    xs = [p["pos"][0] + s * p["size"][0] / 2 for p in model.parts for s in (-1, 1)]
    zs = [p["pos"][2] + s * p["size"][2] / 2 for p in model.parts for s in (-1, 1)]
    return (min(xs), min(zs), max(xs), max(zs))


def lineup(items):
    """Birden çok modeli tek sahnede topla: items = [(model, dx, dz)]. Gölge için taban izleri saklanır."""
    scene = Model()
    scene.footprints = []
    for model, dx, dz in items:
        for part in model.parts:
            moved = dict(part)
            moved["pos"] = part["pos"] + np.array([dx, 0.0, dz])
            scene.parts.append(moved)
        x0, z0, x1, z1 = footprint(model)
        scene.footprints.append((x0 + dx, z0 + dz, x1 + dx, z1 + dz))
    return scene


def render_model(model, yaw=35.0, pitch=16.0, fov=30.0, size=(1200, 900), ss=3, line=1.0, outline=4.0,
                 distance_scale=1.0, shadow=0.0):
    """Modeli 3/4 bakışla çizer, sıkıca kırpılmış RGBA döner. yaw: önden sağa dönüş (derece), pitch: yukarıdan.
    shadow > 0: model.footprints'teki taban izlerinin altına yumuşak gölge."""
    faces = []  # (noktalar, normal, parça no, renk, malzeme)
    for index, part in enumerate(model.parts):
        for face, normal in _part_faces(part):
            faces.append((face, normal, index, part["color"], part["material"], part["name"]))
    points = np.concatenate([f[0] for f in faces])
    low, high = points.min(axis=0), points.max(axis=0)
    centre = (low + high) / 2
    radius = float(np.linalg.norm(high - low)) / 2
    yaw_r, pitch_r = math.radians(yaw), math.radians(pitch)
    # ön yüz −Z: kamera önde (−Z) ve sağda (+X), yukarıda
    direction = np.array([math.sin(yaw_r) * math.cos(pitch_r), math.sin(pitch_r), -math.cos(yaw_r) * math.cos(pitch_r)])
    distance = radius / math.tan(math.radians(fov) / 2) * 1.08 * distance_scale
    width, height = size[0] * ss, size[1] * ss
    camera = LookCamera(centre + direction * distance, centre, fov, (width, height))

    # ışık: kameranın sağ üstünden ve önden (büyük yan yüz aydınlık kalsın)
    light = camera.basis[0] * 0.45 + np.array([0, 1.0, 0]) * 0.9 - camera.basis[2] * 0.75
    light /= np.linalg.norm(light)

    zbuf = np.full((height, width), np.inf, dtype=np.float32)
    fbuf = np.full((height, width), -1, dtype=np.int32)
    ybuf = np.zeros((height, width), dtype=np.float32)
    for fi, (face, normal, _pi, _c, _m, _n) in enumerate(faces):
        if normal @ (camera.position - face.mean(axis=0)) <= 0:
            continue
        xy, depth = camera.project(face)
        for k in range(1, len(face) - 1):
            tri = np.array([xy[0], xy[k], xy[k + 1]])
            dz = np.array([depth[0], depth[k], depth[k + 1]])
            wy = np.array([face[0][1], face[k][1], face[k + 1][1]])
            x0, y0 = max(int(math.floor(tri[:, 0].min())), 0), max(int(math.floor(tri[:, 1].min())), 0)
            x1, y1 = min(int(math.ceil(tri[:, 0].max())), width - 1), min(int(math.ceil(tri[:, 1].max())), height - 1)
            if x1 < x0 or y1 < y0:
                continue
            area = (tri[1, 0] - tri[0, 0]) * (tri[2, 1] - tri[0, 1]) - (tri[1, 1] - tri[0, 1]) * (tri[2, 0] - tri[0, 0])
            if abs(area) < 1e-9:
                continue
            gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
            w0 = ((tri[1, 0] - gx) * (tri[2, 1] - gy) - (tri[1, 1] - gy) * (tri[2, 0] - gx)) / area
            w1 = ((tri[2, 0] - gx) * (tri[0, 1] - gy) - (tri[2, 1] - gy) * (tri[0, 0] - gx)) / area
            w2 = 1 - w0 - w1
            inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
            if not inside.any():
                continue
            inv = w0 / dz[0] + w1 / dz[1] + w2 / dz[2]
            z = 1 / np.maximum(inv, 1e-9)
            wyv = (w0 * wy[0] / dz[0] + w1 * wy[1] / dz[1] + w2 * wy[2] / dz[2]) * z
            region = zbuf[y0:y1 + 1, x0:x1 + 1]
            closer = inside & (z < region)
            region[closer] = z[closer]
            fbuf[y0:y1 + 1, x0:x1 + 1][closer] = fi
            ybuf[y0:y1 + 1, x0:x1 + 1][closer] = wyv[closer]

    covered = fbuf >= 0
    fidx = np.where(covered, fbuf, 0)
    shade_mask = None
    if shadow and getattr(model, "footprints", None):
        shade_img = Image.new("L", (width, height), 0)
        draw = ImageDraw.Draw(shade_img)
        for x0, z0, x1, z1 in model.footprints:
            ground = np.array([[x0 - 0.6, 0, z0 - 0.4], [x1 + 0.6, 0, z0 - 0.4], [x1 + 1.8, 0, z1 + 1.2],
                               [x0 - 0.2, 0, z1 + 1.2]])
            xy, _depth = camera.project(ground)
            draw.polygon([tuple(v) for v in xy], fill=255)
        shade_img = shade_img.filter(ImageFilter.GaussianBlur(ss * 9))
        shade_mask = np.asarray(shade_img, dtype=np.float32) / 255 * shadow
    normals = np.array([f[1] for f in faces])
    colors = np.array([f[3] for f in faces], dtype=np.float32)
    part_of = np.array([f[2] for f in faces])
    neon = np.array([f[4] == "Neon" for f in faces])
    glass = np.array([f[3] in (PAL["busGlass"], PAL["busDoor"]) for f in faces])
    n = normals[fidx]
    diffuse = np.clip(n @ light, 0, 1)
    lit = 0.60 + 0.52 * diffuse + 0.10 * n[..., 1]
    top = float(high[1])
    ao = 0.80 + 0.20 * _smoothstep(0.0, top * 0.45, ybuf)
    base = colors[fidx]
    shade = (lit * ao)[..., None]
    rgb = base * shade
    # gölgedeki yüzler yalnız kararmasın, doygunlaşsın: sarı gövde gölgede hardal değil altın-turuncu kalır
    grey = rgb.mean(axis=-1, keepdims=True)
    rgb = grey + (rgb - grey) * (1.0 + 1.3 * np.clip(1.0 - shade, 0, 1))
    # cam: gökyüzü yansıması ve çapraz parıltı şeritleri
    is_glass = glass[fidx] & covered
    sky = np.array([120, 170, 205], dtype=np.float32)
    up_mix = (0.10 + 0.30 * _smoothstep(top * 0.2, top, ybuf))[..., None]
    rgb = np.where(is_glass[..., None], base * (1 - up_mix) + sky * up_mix, rgb)
    gy, gx = np.mgrid[0:height, 0:width]
    band = ((gx * 0.82 + gy * 0.57) / (width * 0.11)) % 1.0
    streak = ((band > 0.08) & (band < 0.20)) | ((band > 0.26) & (band < 0.30))
    rgb = np.where((is_glass & streak)[..., None], rgb * 0.55 + 255 * 0.45, rgb)
    is_neon = neon[fidx] & covered
    rgb = np.where(is_neon[..., None], np.minimum(base * 1.08 + 20, 255), rgb)
    rgb = np.clip(rgb, 0, 255)

    # iç çizgiler: komşu pikselde başka parça ya da keskin yüz kırığı
    edge = np.zeros_like(covered)
    pid = np.where(covered, part_of[fidx], -1)
    for dy, dx in ((0, 1), (1, 0)):
        a_pid, b_pid = pid[: height - dy, : width - dx], pid[dy:, dx:]
        a_n, b_n = n[: height - dy, : width - dx], n[dy:, dx:]
        both = (a_pid >= 0) & (b_pid >= 0)
        sharp = (a_n * b_n).sum(axis=-1) < 0.8
        hit = both & ((a_pid != b_pid) | sharp)
        edge[: height - dy, : width - dx] |= hit
        edge[dy:, dx:] |= hit
    ink = np.array([46, 34, 40], dtype=np.float32)
    edge_img = Image.fromarray((edge * 255).astype(np.uint8), "L")
    thick = max(1, int(round(line * ss)))
    edge_img = edge_img.filter(ImageFilter.GaussianBlur(thick * 0.55))
    edge_alpha = np.clip(np.asarray(edge_img, dtype=np.float32) / 255 * 2.6, 0, 1) * 0.85
    rgb = rgb * (1 - edge_alpha[..., None]) + ink * edge_alpha[..., None]

    # dış çizgi (yuvarlak genişletme) ve far parıltısı
    mask = Image.fromarray((covered * 255).astype(np.uint8), "L")
    grow = outline * ss
    ring = np.asarray(mask.filter(ImageFilter.GaussianBlur(grow * 0.5)), dtype=np.float32) / 255
    outer = np.clip((ring - 0.02) * 6, 0, 1)
    outer = np.maximum(outer, covered.astype(np.float32))
    alpha = outer.copy()
    rgb = np.where(covered[..., None], rgb, ink)
    glow_src = Image.fromarray((is_neon * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(ss * 9))
    glow = np.clip(np.asarray(glow_src, dtype=np.float32) / 255 * 2.2, 0, 1) * 0.75
    glow_col = np.array([255, 236, 170], dtype=np.float32)
    rgb = rgb * (1 - glow[..., None] * 0.6) + glow_col * glow[..., None] * 0.6
    alpha = np.maximum(alpha, glow)
    if shade_mask is not None:
        rgb = np.where((alpha < 0.01)[..., None], np.array(INK_DEEP, dtype=np.float32), rgb)
        alpha = np.maximum(alpha, shade_mask)
    out = np.dstack([np.clip(rgb, 0, 255), alpha * 255]).astype(np.uint8)
    image = Image.fromarray(out, "RGBA")
    box = image.getbbox()
    image = image.crop(box)
    return image.resize((max(1, image.width // ss), max(1, image.height // ss)), Image.LANCZOS)


# ================================================================ yazı ve süsler
INK = (28, 22, 48)  # başlık dış çizgisi (koyu mor-lacivert)
INK_DEEP = (14, 10, 30)
WHITE = (255, 255, 255)
GOLD_TOP, GOLD_BOTTOM = (255, 240, 110), (255, 150, 20)
LINE_COLORS = [hex_rgb(c) for c in ("#E8505B", "#2D7DD2", "#F5B323", "#22A06B", "#8E5CD9", "#F07D2E", "#14A3A3",
                                     "#D9468F")]
_fonts = {}


def font(size):
    size = int(round(size))
    if size not in _fonts:
        for path in FONT_FILES:
            if os.path.exists(path):
                _fonts[size] = ImageFont.truetype(path, size)
                break
        else:
            raise SystemExit("yazı tipi bulunamadı: " + FONT_FILES[0])
    return _fonts[size]


def gradient(size, top, bottom, horizontal=False):
    w, h = size
    t = np.linspace(0, 1, w if horizontal else h, dtype=np.float32)
    a, b = np.array(top, dtype=np.float32), np.array(bottom, dtype=np.float32)
    col = a[None, :] * (1 - t[:, None]) + b[None, :] * t[:, None]
    arr = np.broadcast_to(col[None, :, :], (h, w, 3)) if horizontal else np.broadcast_to(col[:, None, :], (h, w, 3))
    return Image.fromarray(arr.astype(np.uint8), "RGB")


def chunky(text, size, top=GOLD_TOP, bottom=GOLD_BOTTOM, outline=INK, inner=None, ow=0.11, depth=0.075,
           shadow=0.45, bold=0.025):
    """Roblox kapaklarındaki gibi kalın başlık: renk geçişli dolgu, (isteğe bağlı) ince beyaz iç çizgi, kalın koyu
    dış çizgi, alttan kabartma ve yumuşak gölge. RGBA döner."""
    fnt = font(size)
    b = max(1, round(size * bold))
    o = b + max(2, round(size * ow))
    d = max(1, round(size * depth))
    blur = max(2, round(size * 0.06))
    box = ImageDraw.Draw(Image.new("L", (1, 1))).textbbox((0, 0), text, font=fnt, stroke_width=o)
    pad = o + blur * 2
    canvas = (box[2] - box[0] + pad * 2 + d, box[3] - box[1] + pad * 2 + d * 2 + blur)
    origin = pad - box[0] + o
    shift_y = -box[1] + o
    def m(stroke):
        mask = Image.new("L", canvas, 0)
        ImageDraw.Draw(mask).text((origin - o, pad + shift_y - o), text, font=fnt, fill=255, stroke_width=stroke,
                                  stroke_fill=255)
        return mask
    body, rim = m(b), m(o)
    out = Image.new("RGBA", canvas, (0, 0, 0, 0))
    if shadow:
        soft = Image.new("L", canvas, 0)
        soft.paste(rim, (round(d * 0.4), round(d * 1.6)))
        soft = soft.filter(ImageFilter.GaussianBlur(blur))
        out.paste(Image.new("RGBA", canvas, INK_DEEP + (0,)), (0, 0))
        out.putalpha(soft.point(lambda v: int(v * shadow)))
    extrude = Image.new("L", canvas, 0)
    for k in range(1, d + 1):
        extrude = ImageChops.lighter(extrude, ImageChops.offset(rim, 0, k))
    deep = tuple(max(0, int(c * 0.55)) for c in outline)
    out.alpha_composite(Image.merge("RGBA", (*Image.new("RGB", canvas, deep).split(), extrude)))
    out.alpha_composite(Image.merge("RGBA", (*Image.new("RGB", canvas, outline).split(), rim)))
    if inner:
        ring = m(b + max(1, round(size * 0.035)))
        out.alpha_composite(Image.merge("RGBA", (*Image.new("RGB", canvas, inner).split(), ring)))
    gbox = body.getbbox() or (0, 0, canvas[0], canvas[1])
    fill = Image.new("RGB", canvas, bottom)
    gh = max(1, gbox[3] - gbox[1])
    fill.paste(gradient((canvas[0], gh), top, bottom), (0, gbox[1]))
    # üst yarıda parlak bant
    gloss = Image.new("L", canvas, 0)
    ImageDraw.Draw(gloss).rectangle((0, gbox[1], canvas[0], gbox[1] + int(gh * 0.42)), fill=70)
    fill = Image.composite(Image.new("RGB", canvas, WHITE), fill, gloss)
    out.alpha_composite(Image.merge("RGBA", (*fill.split(), body)))
    return out.crop(out.getbbox())


def stack(images, gap=0, align="center"):
    width = max(i.width for i in images)
    height = sum(i.height for i in images) + gap * (len(images) - 1)
    out = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    y = 0
    for img in images:
        x = (width - img.width) // 2 if align == "center" else (0 if align == "left" else width - img.width)
        out.alpha_composite(img, (x, y))
        y += img.height + gap
    return out


def tilt(img, degrees):
    return img.rotate(degrees, resample=Image.BICUBIC, expand=True)


def fit(img, max_w, max_h=10 ** 6):
    scale = min(1.0, max_w / img.width, max_h / img.height)
    if scale >= 1.0:
        return img
    return img.resize((max(1, round(img.width * scale)), max(1, round(img.height * scale))), Image.LANCZOS)


def put(base, img, cx, cy):
    """img'i merkezi (cx, cy) olacak şekilde koy."""
    base.alpha_composite(img, (int(round(cx - img.width / 2)), int(round(cy - img.height / 2))))


def star_points(cx, cy, r_out, r_in, n, rot=0.0):
    pts = []
    for i in range(n * 2):
        r = r_out if i % 2 == 0 else r_in
        a = rot + math.pi * i / n - math.pi / 2
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def starburst(lines, radius, top=(255, 92, 92), bottom=(214, 30, 72), angle=12, points=16, text_size=None):
    """'NEW!' rozeti: dişli yıldız, beyaz ve koyu kenar, içinde kalın yazı."""
    s = 3
    R = radius * s
    size = int(R * 2 + 40 * s)
    c = size / 2
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon(star_points(c, c + 10 * s, R, R * 0.80, points), fill=INK_DEEP + (110,))
    d.polygon(star_points(c, c, R, R * 0.80, points), fill=INK + (255,))
    d.polygon(star_points(c, c, R - 9 * s, R * 0.80 - 9 * s, points), fill=WHITE + (255,))
    inner = Image.new("L", (size, size), 0)
    ImageDraw.Draw(inner).polygon(star_points(c, c, R - 16 * s, R * 0.80 - 16 * s, points), fill=255)
    img.paste(gradient((size, size), top, bottom), (0, 0), inner)
    gloss = Image.new("L", (size, size), 0)
    ImageDraw.Draw(gloss).ellipse((c - R * 0.62, c - R * 0.72, c + R * 0.62, c - R * 0.05), fill=60)
    img.paste(Image.new("RGB", (size, size), WHITE), (0, 0), ImageChops.multiply(gloss, inner))
    img = img.resize((size // s, size // s), Image.LANCZOS)
    # satır boyu: 1'den küçükse yarıçapın kesri
    words = [chunky(t, (sz * radius * 1.7 if sz and sz <= 1 else sz) or text_size or radius * 0.42, top=WHITE,
                    bottom=(255, 236, 200), ow=0.10, depth=0.05, shadow=0.0) for t, sz in lines]
    block = fit(stack(words, gap=-int(radius * 0.06)), radius * 1.38, radius * 1.2)
    put(img, block, img.width / 2, img.height / 2)
    return tilt(img, angle)


def ribbon(text, size, top=(70, 200, 110), bottom=(24, 140, 72), text_top=WHITE, text_bottom=(236, 255, 240),
           pad_x=None):
    """Kalın kenarlı, iki ucu çentikli şerit; içinde beyaz yazı."""
    label = chunky(text, size, top=text_top, bottom=text_bottom, ow=0.10, depth=0.05, shadow=0.0)
    pad_x = pad_x or int(size * 0.7)
    h = int(label.height * 1.12)
    w = label.width + pad_x * 2
    notch = int(h * 0.32)
    tail = int(h * 0.55)
    s = 2
    full = (w + tail * 2) * s, (h + 16) * s
    img = Image.new("RGBA", full, (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    def shape(o):
        x0, y0, x1, y1 = tail * s - o, 4 * s - o, (tail + w) * s + o, (4 + h) * s + o
        return [(x0 - tail * s, y0), (x1 + tail * s, y0), (x1 + tail * s - notch * s, (y0 + y1) / 2),
                (x1 + tail * s, y1), (x0 - tail * s, y1), (x0 - tail * s + notch * s, (y0 + y1) / 2)]
    d.polygon([(x, y + 8 * s) for x, y in shape(0)], fill=INK_DEEP + (120,))
    d.polygon(shape(0), fill=INK + (255,))
    inner = Image.new("L", full, 0)
    ImageDraw.Draw(inner).polygon(shape(-6 * s), fill=255)
    img.paste(gradient(full, top, bottom), (0, 0), inner)
    gloss = Image.new("L", full, 0)
    ImageDraw.Draw(gloss).rectangle((0, 0, full[0], (4 + h * 0.45) * s), fill=50)
    img.paste(Image.new("RGB", full, WHITE), (0, 0), ImageChops.multiply(gloss, inner))
    img = img.resize((full[0] // s, full[1] // s), Image.LANCZOS)
    put(img, label, img.width / 2, 4 + h / 2 + 1)
    return img


def sparkle(r, color=(255, 252, 230), glow=(255, 220, 90)):
    size = int(r * 4)
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    c = size / 2
    halo = Image.new("L", (size, size), 0)
    ImageDraw.Draw(halo).ellipse((c - r * 0.9, c - r * 0.9, c + r * 0.9, c + r * 0.9), fill=150)
    halo = halo.filter(ImageFilter.GaussianBlur(r * 0.45))
    img.paste(Image.new("RGB", (size, size), glow), (0, 0), halo)
    d = ImageDraw.Draw(img)
    d.polygon(star_points(c, c, r, r * 0.22, 4), fill=color + (255,))
    d.polygon(star_points(c, c, r * 0.55, r * 0.14, 4, rot=math.pi / 4), fill=color + (230,))
    return img


def coin(r, squash=1.0, angle=0.0):
    """Altın para: kalın kenar, iç halka, ortada $ (mağaza görsellerinde para dolarla gösterilir)."""
    s = 3
    R = r * s
    size = int(R * 2.6)
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = size / 2
    ry = R * squash
    thick = R * 0.22 * (1.15 - squash * 0.5)
    d.ellipse((c - R - 3 * s, c - ry - 3 * s, c + R + 3 * s, c + ry + thick + 3 * s), fill=INK + (255,))
    d.ellipse((c - R, c - ry + thick, c + R, c + ry + thick), fill=(196, 110, 10, 255))
    d.rectangle((c - R, c, c + R, c + thick), fill=(196, 110, 10, 255))
    face = Image.new("L", (size, size), 0)
    ImageDraw.Draw(face).ellipse((c - R, c - ry, c + R, c + ry), fill=255)
    img.paste(gradient((size, size), (255, 236, 120), (240, 160, 20)), (0, 0), face)
    d.ellipse((c - R * 0.74, c - ry * 0.74, c + R * 0.74, c + ry * 0.74), outline=(214, 128, 12, 255),
              width=max(2, int(R * 0.09)))
    glyph = Image.new("L", (size, size), 0)
    fnt = font(R * 1.0)
    ImageDraw.Draw(glyph).text((c, c + R * 0.02), "$", font=fnt, fill=255, anchor="mm")
    glyph = glyph.resize((size, max(1, int(size * squash))), Image.LANCZOS)
    g2 = Image.new("L", (size, size), 0)
    g2.paste(glyph, (0, int((size - glyph.height) / 2)))
    img.paste(Image.new("RGB", (size, size), (205, 118, 8)), (0, 0), g2)
    hl = Image.new("L", (size, size), 0)
    ImageDraw.Draw(hl).ellipse((c - R * 0.55, c - ry * 0.85, c - R * 0.05, c - ry * 0.45), fill=120)
    img.paste(Image.new("RGB", (size, size), WHITE), (0, 0), hl.filter(ImageFilter.GaussianBlur(R * 0.08)))
    img = img.resize((size // s, size // s), Image.LANCZOS)
    return img.rotate(angle, resample=Image.BICUBIC, expand=True) if angle else img


def banknote(w, angle):
    s = 2
    W_, H_ = int(w * s), int(w * 0.48 * s)
    img = Image.new("RGBA", (W_ + 12 * s, H_ + 12 * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    o = 6 * s
    d.rounded_rectangle((o - 4 * s, o - 4 * s, o + W_ + 4 * s, o + H_ + 4 * s), radius=8 * s, fill=INK + (255,))
    d.rounded_rectangle((o, o, o + W_, o + H_), radius=6 * s, fill=(96, 196, 110, 255))
    d.rounded_rectangle((o + 7 * s, o + 7 * s, o + W_ - 7 * s, o + H_ - 7 * s), radius=4 * s,
                        outline=(206, 246, 196, 255), width=3 * s)
    cx, cy, rr = o + W_ / 2, o + H_ / 2, H_ * 0.28
    d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=(206, 246, 196, 255))
    d.text((cx, cy), "$", font=font(rr * 1.4), fill=(48, 140, 70, 255), anchor="mm")
    img = img.resize((img.width // s, img.height // s), Image.LANCZOS)
    return img.rotate(angle, resample=Image.BICUBIC, expand=True)


def money_pop(text, size, color):
    """Oyundaki kazanç yazısı gibi (+$2.5K): hat renginde, beyaz kalın kenarlı."""
    light = tuple(min(255, int(c * 0.75 + 255 * 0.25)) for c in color)
    return chunky(text, size, top=light, bottom=color, outline=INK, inner=WHITE, ow=0.12, depth=0.06, shadow=0.35)


# ================================================================ harita görünümleri (render_sim) ve renk ayarı
# ad: (odak x, odak z, uzaklık, eğim, yön, görüş açısı)
VIEWS = {
    "title": (800.0, 560.0, 1000, 50, 75, 34),  # Anadolu yakası: hatların kesiştiği merkez, arkada deniz
    "city": (-280.0, 180.0, 1250, 50, -20, 36),  # tarihi yarımada, Haliç, Boğaz ve köprüler
    "together": (1180.0, 720.0, 1450, 52, 10, 38),  # bütün hatlar
    "garage": (60.0, 150.0, 420, 50, 30, 38),  # garaj ve mavi hat
}
LINE_WIDTH_PER_STUD = 0.0034  # Style.LINE_WIDTH_PER_STUD: oyun şerit enini kamera uzaklığıyla büyütür
LINE_WIDTH_MAX = 24
# Oyunda şerit ekranda hep ~7 piksel kalınlığındadır; 1920 genişliğinde bir görsel telefonda küçülerek görüleceği
# için uzak görünümlerde şerit, telefonda oyunda görüldüğü kalınlığa yakın olsun diye bu kat kadar kalın çizilir.
LINE_BOOST = {"together": 2.2}


# "Birlikte oyna" görünümünde bu hatlar başka oyuncunun hattı gibi çizilir: oyundaki kuralla (Style.mute,
# Style.LINE_OTHER_SCALE) soluk, %55 ince ve kendi hatlarının altında; üstlerindeki otobüsler de soluk.
OTHER_LINES = {"together": {"h7", "h9", "h2"}}
LINE_OTHER_SCALE = 0.55


def mute(color):
    """Style.mute: tonu korur, doygunluğu azaltır, beyaza açar."""
    grey = color[0] * 0.3 + color[1] * 0.59 + color[2] * 0.11
    out = []
    for v in color:
        flat = grey + (v - grey) * 0.45
        out.append(int(round(min(255, max(0, flat + (255 - flat) * 0.5)))))
    return tuple(out)


def line_parts(world, line_id):
    return [p for p in world.parts if p["group"] == "ClientLines/" + line_id]


def render_background(world, name, cache, size=(W, H)):
    path = os.path.join(cache, "view-%s-%dx%d.png" % (name, size[0], size[1]))
    if not os.path.exists(path):
        x, z, distance, pitch, yaw, fov = VIEWS[name]
        # şerit eni oyundaki gibi kamera uzaklığına göre (dökümdekinden ince olmaz)
        width = min(distance * LINE_WIDTH_PER_STUD * LINE_BOOST.get(name, 1.0), LINE_WIDTH_MAX)
        saved = []
        for part in world.parts:
            if part["group"].startswith("ClientLines/") and part["size"][0] < width:
                saved.append((part, part["size"]))
                part["size"] = part["size"].copy()
                part["size"][0] = width
            elif part["group"] == "City/Ground" and part["shape"] == "Block":
                # yan yana zemin levhaları eğik bakışta kılcal boşluk bırakmasın (altlarında deniz rengi var)
                saved.append((part, part["size"]))
                part["size"] = part["size"] + np.array([1.2, 0.0, 1.2])
        others = OTHER_LINES.get(name, set())
        other_colors = set()
        for part in world.parts:
            if part["group"][len("ClientLines/"):] in others and part["group"].startswith("ClientLines/"):
                other_colors.add(part["color"])
        for part in world.parts:
            group = part["group"]
            if group.startswith("ClientLines/") and group[len("ClientLines/"):] in others:
                saved.append((part, part["size"], part["color"], part["pos"]))
                part["size"] = part["size"].copy()
                part["size"][0] *= LINE_OTHER_SCALE
                part["color"] = mute(part["color"])
                part["pos"] = part["pos"] - np.array([0.0, 0.12, 0.0])
            elif group.startswith("ClientBuses/") and part["color"] in other_colors:
                saved.append((part, part["size"], part["color"], part["pos"]))
                part["color"] = mute(part["color"])
        try:
            render_sim.render_view(world, path, (x, 0.0, z), distance, pitch, yaw, fov=fov, size=size, supersample=2)
        finally:
            for item in saved:
                item[0]["size"] = item[1]
                if len(item) > 2:
                    item[0]["color"], item[0]["pos"] = item[2], item[3]
        print("  görünüm çizildi:", os.path.basename(path))
    return Image.open(path).convert("RGB")


def project_point(name, point, size=(W, H)):
    """Bir dünya noktasının görünümdeki ekran konumu (render_sim kamerasıyla aynı)."""
    x, z, distance, pitch, yaw, fov = VIEWS[name]
    camera = render_sim.Camera((x, 0.0, z), distance, pitch, yaw, fov, size)
    xy, depth = camera.project(np.array([point], dtype=float))
    return float(xy[0][0]), float(xy[0][1])


def grade(img, saturation=1.6, contrast=1.07, brightness=1.02):
    img = ImageEnhance.Color(img).enhance(saturation)
    img = ImageEnhance.Contrast(img).enhance(contrast)
    return ImageEnhance.Brightness(img).enhance(brightness)


def depth_blur(img, top=0.30, bottom=0.12, radius=7):
    """Minyatür etkisi: üst ve alt kenara doğru artan bulanıklık."""
    blurred = img.filter(ImageFilter.GaussianBlur(radius))
    h = img.height
    y = np.arange(h, dtype=np.float32) / h
    weight = np.clip((top - y) / top, 0, 1) ** 1.3
    if bottom:
        weight = weight + np.clip((y - (1 - bottom)) / bottom, 0, 1) ** 1.5
    mask = Image.fromarray((np.clip(weight, 0, 1)[:, None] * np.ones((1, img.width)) * 255).astype(np.uint8), "L")
    return Image.composite(blurred, img, mask)


def vignette(img, strength=0.35, color=(20, 18, 50)):
    w, h = img.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((xx - w / 2) / (w * 0.62)) ** 2 + ((yy - h / 2) / (h * 0.62)) ** 2)
    a = np.clip((d - 0.55) / 0.75, 0, 1) ** 1.6 * strength
    layer = Image.new("RGB", img.size, color)
    return Image.composite(layer, img, Image.fromarray((a * 255).astype(np.uint8), "L"))


def light_burst(size, cx, cy, radius, color=(255, 246, 200), alpha=0.55, rays=18, ray_alpha=0.16, spin=0.0):
    """Kahraman nesnenin arkasındaki parlama: yumuşak ışık halesi ve ışınlar."""
    w, h = size
    layer = Image.new("RGBA", size, color + (0,))
    a = Image.new("L", size, 0)
    d = ImageDraw.Draw(a)
    reach = max(w, h) * 1.5
    for i in range(rays):
        a0 = spin + 2 * math.pi * i / rays
        a1 = a0 + math.pi / rays * 0.9
        d.polygon([(cx, cy), (cx + reach * math.cos(a0), cy + reach * math.sin(a0)),
                   (cx + reach * math.cos(a1), cy + reach * math.sin(a1))], fill=int(255 * ray_alpha))
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / radius
    fade = np.clip(1.25 - dist * 0.55, 0, 1)
    halo = np.clip(1 - dist, 0, 1) ** 1.8 * alpha
    combined = np.asarray(a, dtype=np.float32) / 255 * fade + halo
    layer.putalpha(Image.fromarray((np.clip(combined, 0, 1) * 255).astype(np.uint8), "L"))
    return layer


def sky_haze(size, height, top=(70, 160, 245), alpha=0.9):
    """Üstte maviden saydama geçen pus: başlığın arkası renkli olsun, harita alta doğru görünsün."""
    w, h = size
    layer = gradient((w, height), top, tuple(min(255, c + 60) for c in top)).convert("RGBA")
    t = np.linspace(0, 1, height, dtype=np.float32)
    a = (np.clip(1 - t, 0, 1) ** 1.4 * alpha * 255).astype(np.uint8)
    layer.putalpha(Image.fromarray(np.repeat(a[:, None], w, axis=1), "L"))
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.paste(layer, (0, 0))
    return out


def contact_shadow(width, height=None, alpha=0.55):
    height = height or width * 0.16
    pad = int(height)
    img = Image.new("RGBA", (int(width + pad * 2), int(height + pad * 2)), INK_DEEP + (0,))
    m = Image.new("L", img.size, 0)
    ImageDraw.Draw(m).ellipse((pad, pad, pad + width, pad + height), fill=int(255 * alpha))
    img.putalpha(m.filter(ImageFilter.GaussianBlur(height * 0.35)))
    return img


_bus_cache = {}


def hero_bus(model_id, width, yaw=38.0, pitch=13.0, fov=32.0, outline=5.0, line=1.1, flip=False, livery=None):
    key = (model_id, livery, yaw, pitch, fov, outline, line)
    if key not in _bus_cache:
        _bus_cache[key] = render_model(build_bus(model_id, livery), yaw=yaw, pitch=pitch, fov=fov, size=(1500, 1100),
                                       ss=2, line=line, outline=outline)
    img = _bus_cache[key]
    img = img.resize((int(width), int(img.height * width / img.width)), Image.LANCZOS)
    return img.transpose(Image.FLIP_LEFT_RIGHT) if flip else img


def place_bus(base, bus, cx, bottom, shadow=0.55):
    """Otobüsü tekerlekleri 'bottom' çizgisine basacak şekilde koy; altına yumuşak gölge."""
    sh = contact_shadow(bus.width * 0.92, bus.width * 0.12, shadow)
    put(base, sh, cx + bus.width * 0.02, bottom - bus.width * 0.015)
    base.alpha_composite(bus, (int(cx - bus.width / 2), int(bottom - bus.height)))


def scatter(base, items):
    """Para, banknot ve parıltıları sabit tohumla dağıt. items: [(tür, cx, cy, boyut, açı)]."""
    for kind, cx, cy, size, angle in items:
        if kind == "coin":
            img = coin(size, squash=max(0.3, abs(math.cos(math.radians(angle)))), angle=angle * 0.3)
        elif kind == "note":
            img = banknote(size, angle)
        else:
            img = sparkle(size)
        put(base, img, cx, cy)


def check_mark(size, color=(34, 160, 107)):
    s = 3
    img = Image.new("RGBA", (size * s, size * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse((0, 0, size * s - 1, size * s - 1), fill=color + (255,))
    pts = [(size * s * 0.27, size * s * 0.52), (size * s * 0.44, size * s * 0.68), (size * s * 0.74, size * s * 0.34)]
    d.line(pts, fill=WHITE + (255,), width=int(size * s * 0.14), joint="curve")
    return img.resize((size, size), Image.LANCZOS)


def save(img, path):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    img = img.convert("RGB")
    if path.lower().endswith((".jpg", ".jpeg")):
        img.save(path, quality=90, optimize=True, subsampling=0)
    else:
        img.save(path, optimize=True)
    print("  " + path)


# ================================================================ metinler
TEXT = {
    "en": {
        "icon": ["BUS", "EMPIRE"],
        "t1_small": "BUILD YOUR", "t1_big": "BUS EMPIRE!", "t1_badge": [("NEW", 0.30), ("UPDATE!", 0.24)],
        "pops": ["+$2.5K", "+$850", "+$1.2K", "+$640", "+$3K"],
        "t2": ["REAL CITY MAP!"], "t2_ribbon": "ISTANBUL",
        "t2_chip": "110 STOPS · BRIDGES · LANDMARKS",
        "landmarks": {"Galata Kulesi": "Galata Tower", "Ayasofya": "Hagia Sophia", "Kız Kulesi": "Maiden's Tower",
                      "Topkapı Sarayı": "Topkapı Palace", "Dolmabahçe Sarayı": "Dolmabahçe Palace"},
        "water": {"bosphorus": "BOSPHORUS", "horn": "GOLDEN HORN"},
        "t3": ["UPGRADE", "YOUR FLEET!"], "t3_ribbon": "6 BUSES · BIGGER GARAGE",
        "t4": ["PLAY TOGETHER!"], "t4_ribbon": "ONE SHARED CITY",
        "t4_tags": ["YOUR LINES", "OTHER PLAYERS' LINES"],
        "t5": ["DAILY REWARDS", "& GOALS!"],
        "daily_title": "Daily reward", "daily_streak": "Streak: 7/7", "day": "Day {n}",
        "goals_title": "Goals", "goals_done": "Completed: 2/12",
        "goals": [("Buy your first bus", None, "+$500"), ("Open your first line", None, "+$500"),
                  ("Carry 100 passengers", (72, 100), "+$1,000"), ("Run 3 lines", (2, 3), "+$2,500")],
        "soon_badge": [("SOON!", 0.34)], "soon": "REBIRTH +50% · NEW CITIES",
        "thousands": ",",
    },
    "tr": {
        "icon": ["OTOBÜS", "İMPARATORU"],
        "t1_small": "OTOBÜS", "t1_big": "İMPARATORU OL!", "t1_badge": [("YENİ!", 0.40)],
        "pops": ["+$2.500", "+$850", "+$1.200", "+$640", "+$3.000"],
        "t2": ["GERÇEK ŞEHİR", "HARİTASI!"], "t2_ribbon": "İSTANBUL",
        "t2_chip": "110 DURAK · KÖPRÜLER · ÜNLÜ YAPILAR",
        "landmarks": {"Galata Kulesi": "Galata Kulesi", "Ayasofya": "Ayasofya", "Kız Kulesi": "Kız Kulesi",
                      "Topkapı Sarayı": "Topkapı Sarayı", "Dolmabahçe Sarayı": "Dolmabahçe Sarayı"},
        "water": {"bosphorus": "BOĞAZ", "horn": "HALİÇ"},
        "t3": ["FİLONU", "BÜYÜT!"], "t3_ribbon": "6 OTOBÜS · DAHA BÜYÜK GARAJ",
        "t4": ["BİRLİKTE OYNA!"], "t4_ribbon": "HERKES AYNI ŞEHİRDE",
        "t4_tags": ["SENİN HATLARIN", "DİĞER OYUNCULARIN HATLARI"],
        "t5": ["GÜNLÜK ÖDÜLLER", "VE HEDEFLER!"],
        "daily_title": "Günlük ödül", "daily_streak": "Seri: 7/7", "day": "{n}. gün",
        "goals_title": "Hedefler", "goals_done": "Tamamlanan: 2/12",
        "goals": [("İlk otobüsünü al", None, "+$500"), ("İlk hattını aç", None, "+$500"),
                  ("100 yolcu taşı", (72, 100), "+$1.000"), ("3 hat aç", (2, 3), "+$2.500")],
        "soon_badge": [("YAKINDA!", 0.30)], "soon": "REBIRTH +%50 · YENİ ŞEHİRLER",
        "thousands": ".",
    },
}
DAILY_REWARDS = [500, 750, 1000, 1500, 2000, 3000, 6000]  # Config.DAILY_REWARDS (taban tutarlar)
WHITE_TOP, WHITE_BOTTOM = (255, 255, 255), (206, 228, 255)


def title_block(lines, max_w, max_h, angle=-4):
    return tilt(fit(stack(lines, gap=-10), max_w, max_h), angle)


# ================================================================ 1: başlık görseli
def bus_box(bus, cx, bottom, pad=20):
    return (cx - bus.width / 2 - pad, bottom - bus.height - pad, cx + bus.width / 2 + pad, bottom + pad)


def thumb_title(world, cache, lang):
    t = TEXT[lang]
    base = render_background(world, "title", cache)
    base = vignette(depth_blur(grade(base), top=0.30, bottom=0.0, radius=5), 0.55, (24, 34, 110)).convert("RGBA")
    base.alpha_composite(sky_haze(base.size, 470, alpha=0.88))
    dolmus = hero_bus("dolmus", 450, yaw=30, pitch=12, livery="teal")
    city = hero_bus("sehir", 920, yaw=40, pitch=12, livery="sunny")
    spots = [(dolmus, 400, 1015), (city, 1420, 1040)]
    title_box = (250, 30, 1720, 440)
    # kazanç yazıları haritada çalışan otobüslerin üstünde (oyundaki gibi hat renginde)
    money_pops(base, world, "title", t["pops"], avoid=[title_box] + [bus_box(b, x, y) for b, x, y in spots])
    base.alpha_composite(light_burst(base.size, 1420, 760, 520, alpha=0.50, ray_alpha=0.10, spin=0.1))
    scatter(base, [("coin", 1760, 470, 40, 30), ("coin", 1580, 420, 34, -40), ("note", 1840, 640, 120, 25),
                   ("coin", 1200, 470, 30, 60), ("spark", 1660, 380, 30, 0), ("note", 1080, 560, 110, -25),
                   ("spark", 1260, 400, 22, 0)])
    for bus, x, y in spots:
        place_bus(base, bus, x, y)
    scatter(base, [("coin", 960, 790, 36, 20), ("spark", 1850, 560, 26, 0), ("note", 1790, 1000, 120, -20),
                   ("spark", 990, 660, 20, 0), ("coin", 170, 840, 32, -50), ("spark", 640, 700, 22, 0)])
    small = chunky(t["t1_small"], 120 if lang == "en" else 150, top=WHITE_TOP, bottom=WHITE_BOTTOM)
    big = chunky(t["t1_big"], 210)
    block = title_block([small, big], 1180, 420, angle=-4)
    put(base, block, 860, 250)
    put(base, starburst(t["t1_badge"], 130), 1555, 215)
    return base


def bus_spots(world, view, avoid=(), margin=60, gap=(300, 95), skip_colors=()):
    """Görünümdeki haritada çalışan otobüslerin ekran konumu ve hat rengi (kazanç yazısı oralarda çıkar)."""
    groups = {}
    for part in world.parts:
        if part["group"].startswith("ClientBuses/"):
            groups.setdefault(part["group"], []).append(part)
    spots = []
    for name in sorted(groups):
        parts = groups[name]
        centre = np.mean([p["pos"] for p in parts], axis=0)
        colors = {}
        for p in parts:
            c = p["color"]
            if max(c) - min(c) > 60:  # gövde: hat renginde (siyah/gri ayrıntılar sayılmaz)
                colors[c] = colors.get(c, 0) + 1
        if not colors:
            continue
        color = max(colors, key=colors.get)
        if color in skip_colors:
            continue
        x, y = project_point(view, centre)
        if not (margin < x < W - margin and margin < y < H - margin):
            continue
        if any(a[0] < x < a[2] and a[1] < y < a[3] for a in avoid):
            continue
        # yazılar geniş: yatayda ve dikeyde ayrı ara bırak, üst üste binmesinler
        if any(abs(x - sx) < gap[0] and abs(y - sy) < gap[1] for sx, sy, _ in spots):
            continue
        spots.append((x, y, color))
    return spots


def money_pops(base, world, view, texts, avoid, size=50, lift=46, skip_colors=()):
    spots = bus_spots(world, view, avoid, skip_colors=skip_colors)
    for (x, y, color), text in zip(spots, texts):
        put(base, money_pop(text, size, color), x, y - lift)


# ================================================================ 2: gerçek şehir haritası
LANDMARK_PINS = ["Galata Kulesi", "Ayasofya", "Kız Kulesi", "Topkapı Sarayı"]
# su adları (dünya x, z, yazı açısı): Boğaz'ın güney ağzı ve Haliç
WATER_LABELS = {"bosphorus": (-150.0, 385.0, 52), "horn": (-600.0, 212.0, -14)}


def pin_label(text, size=40, color=(232, 80, 91)):
    """Harita iğnesi: renkli damla ve beyaz, kalın kenarlı etiket."""
    label = chunky(text, size, top=WHITE, bottom=(236, 240, 250), ow=0.12, depth=0.05, shadow=0.3)
    s = 3
    r = int(size * 0.55)
    pin = Image.new("RGBA", (r * 2 * s + 12 * s, int(r * 2.9 * s) + 12 * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(pin)
    cx, cy = pin.width / 2, r * s + 6 * s
    tip = (cx, cy + r * 1.75 * s)
    d.polygon([(cx - r * 0.8 * s, cy + r * 0.55 * s), (cx + r * 0.8 * s, cy + r * 0.55 * s), tip], fill=INK + (255,))
    d.ellipse((cx - r * s - 5 * s, cy - r * s - 5 * s, cx + r * s + 5 * s, cy + r * s + 5 * s), fill=INK + (255,))
    d.polygon([(cx - r * 0.62 * s, cy + r * 0.5 * s), (cx + r * 0.62 * s, cy + r * 0.5 * s),
               (tip[0], tip[1] - 6 * s)], fill=color + (255,))
    d.ellipse((cx - r * s, cy - r * s, cx + r * s, cy + r * s), fill=color + (255,))
    d.ellipse((cx - r * 0.4 * s, cy - r * 0.4 * s, cx + r * 0.4 * s, cy + r * 0.4 * s), fill=WHITE + (255,))
    pin = pin.resize((pin.width // s, pin.height // s), Image.LANCZOS)
    w = max(label.width, pin.width)
    out = Image.new("RGBA", (w, label.height + pin.height - 6), (0, 0, 0, 0))
    out.alpha_composite(label, ((w - label.width) // 2, 0))
    out.alpha_composite(pin, ((w - pin.width) // 2, label.height - 6))
    return out  # ucu alt kenarın ortasında


def thumb_city(world, cache, lang):
    t = TEXT[lang]
    base = render_background(world, "city", cache)
    base = vignette(grade(base, saturation=1.9, contrast=1.08), 0.55, (24, 34, 110)).convert("RGBA")
    base.alpha_composite(sky_haze(base.size, 380, alpha=0.75))
    for key, (x, z, angle) in WATER_LABELS.items():
        sx, sy = project_point("city", (x, 0.0, z))
        label = chunky(t["water"][key], 46, top=(225, 244, 255), bottom=(170, 215, 250), outline=(24, 70, 140),
                       ow=0.10, depth=0.04, shadow=0.2)
        put(base, tilt(label, angle), sx, sy)
    landmarks = {l["name"]: l for l in world.landmarks}
    colors = [LINE_COLORS[0], LINE_COLORS[1], LINE_COLORS[3], LINE_COLORS[4], LINE_COLORS[5]]
    for name, color in zip(LANDMARK_PINS, colors):
        if name not in landmarks:
            continue
        l = landmarks[name]
        sx, sy = project_point("city", (l["x"], 0.0, l["z"]))
        pin = pin_label(t["landmarks"][name], 36, color)
        base.alpha_composite(pin, (int(sx - pin.width / 2), int(sy - pin.height + 4)))
    midi = hero_bus("midibus", 400, yaw=-36, pitch=12)
    place_bus(base, midi, 1690, 1035)
    scatter(base, [("spark", 1460, 860, 26, 0), ("spark", 300, 420, 22, 0), ("spark", 1700, 520, 24, 0),
                   ("coin", 1480, 990, 30, 30)])
    rib = ribbon(t["t2_ribbon"], 62, top=(255, 110, 110), bottom=(214, 40, 70))
    put(base, tilt(rib, -3), 960, 105)
    title = [chunky(line, 190 if len(t["t2"]) == 1 else 150) for line in t["t2"]]
    block = title_block(title, 1250, 320, angle=-3)
    put(base, block, 960, 145 + block.height / 2)
    chip = ribbon(t["t2_chip"], 40, top=(90, 170, 255), bottom=(40, 110, 220))
    put(base, chip, 960, 975)
    return base


# ================================================================ 3: filo
BUS_PRICES = {"dolmus": 2500, "midibus": 9000, "sehir": 30000, "koruklu": 90000, "elektrik": 220000}  # Config.BUSES


def money_text(value, lang):
    sep = TEXT[lang]["thousands"]
    return "$" + "{:,}".format(value).replace(",", sep)  # EN "$2,500", TR "$2.500"


def price_tag(text, size=34, top=(255, 255, 255), bottom=(232, 238, 248), fill=(34, 160, 107)):
    label = chunky(text, size, top=top, bottom=bottom, ow=0.12, depth=0.04, shadow=0.0)
    s = 2
    w, h = label.width + int(size * 0.9), label.height + int(size * 0.35)
    img = Image.new("RGBA", ((w + 10) * s, (h + 16) * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((5 * s, 9 * s, (w + 5) * s, (h + 9) * s), radius=h * s // 2, fill=INK_DEEP + (110,))
    d.rounded_rectangle((5 * s, 3 * s, (w + 5) * s, (h + 3) * s), radius=h * s // 2, fill=INK + (255,))
    d.rounded_rectangle((9 * s, 7 * s, (w + 1) * s, (h - 1) * s), radius=(h - 8) * s // 2, fill=fill + (255,))
    img = img.resize((img.width // s, img.height // s), Image.LANCZOS)
    put(img, label, (w + 10) / 2, h / 2 + 3)
    return img


_fleet_cache = {}


def fleet_lineup(width):
    if "img" not in _fleet_cache:
        items = []
        for i, (ident, length, _color) in enumerate(BUSES):
            items.append((build_bus(ident), (5 - i) * 13.0, length / 2))
        scene = lineup(items)
        _fleet_cache["img"] = render_model(scene, yaw=-28, pitch=14, fov=30, size=(2600, 1300), ss=2, line=1.0,
                                           outline=4.5, distance_scale=0.62, shadow=0.55)
        # her otobüsün ekrandaki üst orta noktası (etiketler için), aynı kamerayla
        _fleet_cache["scene"] = scene
    img = _fleet_cache["img"]
    scale = width / img.width
    return img.resize((int(width), int(img.height * scale)), Image.LANCZOS)


def thumb_fleet(world, cache, lang):
    t = TEXT[lang]
    base = render_background(world, "garage", cache)
    base = grade(base, saturation=1.7).filter(ImageFilter.GaussianBlur(5))
    base = vignette(base, 0.75, (20, 30, 110)).convert("RGBA")
    base.alpha_composite(sky_haze(base.size, 520, alpha=0.9))
    base.alpha_composite(light_burst(base.size, 1500, 640, 620, color=(255, 240, 190), alpha=0.55, ray_alpha=0.16))
    fleet = fleet_lineup(1660)
    fx, fy = 960 - fleet.width / 2 + 20, 1050 - fleet.height
    base.alpha_composite(fleet, (int(fx), int(fy)))
    # fiyat etiketleri: otobüslerin üstünde, soldan sağa (Config.BUSES fiyatları; altın iki katlı VIP geçişiyle)
    tag_x = [0.085, 0.215, 0.36, 0.52, 0.685, 0.875]
    tag_y = [0.06, 0.04, 0.03, 0.0, 0.08, -0.04]
    for i, (ident, _length, _color) in enumerate(BUSES):
        if ident in BUS_PRICES:
            tag = price_tag(money_text(BUS_PRICES[ident], lang), 30)
        else:
            tag = price_tag("VIP", 34, fill=(240, 160, 20))
        put(base, tag, fx + fleet.width * tag_x[i], fy + fleet.height * tag_y[i] - 10)
    scatter(base, [("spark", 1840, 520, 30, 0), ("spark", 1290, 470, 22, 0), ("coin", 1800, 860, 34, 20),
                   ("spark", 140, 640, 24, 0), ("coin", 120, 900, 30, -40)])
    title = [chunky(line, 170) for line in t["t3"]]
    title[0] = chunky(t["t3"][0], 130, top=WHITE_TOP, bottom=WHITE_BOTTOM)
    block = title_block(title, 1100, 330, angle=-3)
    put(base, block, 960, 30 + block.height / 2)
    rib = ribbon(t["t3_ribbon"], 44, top=(70, 200, 110), bottom=(24, 140, 72))
    put(base, rib, 960, 1020)
    return base


# ================================================================ 4: birlikte oyna
def callout(text, size, color, tx, ty, from_x, from_y):
    """Etiket ve hedefe inen kalın ok çizgisi (etiket from_x, from_y merkezinde)."""
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.line([(from_x, from_y), (tx, ty)], fill=INK + (255,), width=12)
    d.line([(from_x, from_y), (tx, ty)], fill=WHITE + (255,), width=6)
    d.ellipse((tx - 14, ty - 14, tx + 14, ty + 14), fill=INK + (255,))
    d.ellipse((tx - 9, ty - 9, tx + 9, ty + 9), fill=color + (255,))
    tag = price_tag(text, size, fill=color)
    put(layer, tag, from_x, from_y)
    return layer


def line_point(world, view, line_id, target):
    """Hattın ekranda hedef noktaya en yakın yeri."""
    best = None
    for p in line_parts(world, line_id):
        x, y = project_point(view, p["pos"])
        d = math.hypot(x - target[0], y - target[1])
        if best is None or d < best[0]:
            best = (d, x, y)
    return (best[1], best[2]) if best else None


def thumb_together(world, cache, lang):
    t = TEXT[lang]
    base = render_background(world, "together", cache)
    base = vignette(depth_blur(grade(base, saturation=1.7), top=0.26, bottom=0.0, radius=4), 0.6,
                    (24, 34, 110)).convert("RGBA")
    base.alpha_composite(sky_haze(base.size, 420, alpha=0.85))
    other = {p["color"] for lid in OTHER_LINES["together"] for p in line_parts(world, lid)}
    title_box = (250, 20, 1670, 500)  # başlık + kurdele (kazanç yazısı 46 px yukarı çıkar)
    city = hero_bus("sehir", 520, yaw=34, pitch=12, livery="sunny")
    elec = hero_bus("elektrik", 520, yaw=-34, pitch=12)
    spots = [(city, 330, 1040), (elec, 1590, 1040)]
    money_pops(base, world, "together", t["pops"], avoid=[title_box] + [bus_box(b, x, y) for b, x, y in spots],
               size=46, skip_colors=other)
    own = line_point(world, "together", "h8", (960, 600))
    theirs = line_point(world, "together", "h7", (420, 380))
    if own:
        base.alpha_composite(callout(t["t4_tags"][0], 36, LINE_COLORS[7], own[0], own[1], own[0] + 260, own[1] - 20))
    if theirs:
        base.alpha_composite(callout(t["t4_tags"][1], 32, (120, 130, 150), theirs[0], theirs[1], theirs[0] + 40,
                                     theirs[1] + 150))
    for bus, x, y in spots:
        place_bus(base, bus, x, y)
    scatter(base, [("spark", 640, 700, 24, 0), ("spark", 1300, 760, 26, 0), ("coin", 720, 960, 32, 20),
                   ("coin", 1220, 980, 30, -30)])
    title = [chunky(line, 190) for line in t["t4"]]
    block = title_block(title, 1300, 300, angle=-3)
    put(base, block, 960, 40 + block.height / 2)
    rib = ribbon(t["t4_ribbon"], 54, top=(150, 110, 255), bottom=(96, 60, 214))
    put(base, tilt(rib, -3), 960, 40 + block.height + rib.height / 2 - 14)
    return base


# ================================================================ 5: günlük ödül ve hedefler
def plain_text(draw, xy, text, size, fill, anchor="la"):
    draw.text(xy, text, font=font(size), fill=fill, anchor=anchor)


def card(width, height, header, header_top, header_bottom, title_size=52):
    """Beyaz kart: kalın koyu kenar, renkli başlık bandı ve içinde kalın beyaz yazı."""
    s = 2
    img = Image.new("RGBA", ((width + 24) * s, (height + 30) * s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = 34 * s
    d.rounded_rectangle((12 * s, 22 * s, (width + 12) * s, (height + 22) * s), radius=r, fill=INK_DEEP + (90,))
    d.rounded_rectangle((12 * s, 12 * s, (width + 12) * s, (height + 12) * s), radius=r, fill=INK + (255,))
    d.rounded_rectangle((19 * s, 19 * s, (width + 5) * s, (height + 5) * s), radius=r - 7 * s, fill=WHITE + (255,))
    band = Image.new("L", img.size, 0)
    ImageDraw.Draw(band).rounded_rectangle((19 * s, 19 * s, (width + 5) * s, (19 + 96) * s), radius=r - 7 * s, fill=255)
    ImageDraw.Draw(band).rectangle((19 * s, (19 + 60) * s, (width + 5) * s, (19 + 96) * s), fill=255)
    img.paste(gradient(img.size, header_top, header_bottom), (0, 0), band)
    d.line((19 * s, (19 + 96) * s, (width + 5) * s, (19 + 96) * s), fill=INK + (255,), width=5 * s)
    img = img.resize((img.width // s, img.height // s), Image.LANCZOS)
    label = fit(chunky(header, title_size, top=WHITE, bottom=(255, 246, 225), ow=0.11, depth=0.05, shadow=0.0),
                width * 0.62)
    img.alpha_composite(label, (40, int(19 + 50 - label.height / 2)))
    return img


def daily_card(lang, width=700, height=430):
    t = TEXT[lang]
    img = card(width, height, t["daily_title"].upper(), (255, 196, 60), (240, 120, 20))
    d = ImageDraw.Draw(img)
    gap, x0, y0 = 10, 40, 150
    tile_w = (width - 56 - gap * 6) / 7
    tile_h = 150
    today = 5
    for i, amount in enumerate(DAILY_REWARDS):
        day = i + 1
        x = x0 + i * (tile_w + gap)
        box = (x, y0, x + tile_w, y0 + tile_h)
        if day < today:
            fill, edge, text_col = (222, 244, 232), (34, 160, 107), (24, 110, 74)
        elif day == today:
            fill, edge, text_col = (255, 247, 222), INK, INK
        elif day == 7:
            fill, edge, text_col = (255, 236, 170), (240, 150, 20), (150, 80, 0)
        else:
            fill, edge, text_col = (243, 241, 236), (210, 205, 196), (140, 136, 146)
        d.rounded_rectangle(box, radius=16, fill=fill, outline=edge, width=5 if day in (today, 7) else 3)
        plain_text(d, (x + tile_w / 2, y0 + 22), t["day"].format(n=day), 21, text_col, anchor="mm")
        if day < today:
            img.alpha_composite(check_mark(40), (int(x + tile_w / 2 - 20), y0 + 46))
        else:
            c = coin(17 if day < 7 else 23, 1.0)
            put(img, c, x + tile_w / 2, y0 + 68)
        amount_text = money_text(amount, lang)
        amount_size = 22
        while amount_size > 14 and d.textlength(amount_text, font=font(amount_size)) > tile_w - 14:
            amount_size -= 1  # "$6,000" dar kutuya sığsın
        plain_text(d, (x + tile_w / 2, y0 + 122), amount_text, amount_size, text_col, anchor="mm")
    # bugün: ödülü al düğmesi (oyundaki "Ödülü al · +tutar")
    claim = ("Claim · +" if lang == "en" else "Ödülü al · +") + money_text(DAILY_REWARDS[today - 1], lang)
    btn = price_tag(claim, 36, fill=(34, 160, 107))
    put(img, btn, 12 + width / 2, y0 + tile_h + 72)
    streak = price_tag(t["daily_streak"].replace("7/7", "%d/7" % today), 22, fill=(214, 100, 10))
    img.alpha_composite(streak, (int(width - streak.width - 14), int(69 - streak.height / 2)))
    return img


def goals_card(lang, width=640, height=430):
    t = TEXT[lang]
    img = card(width, height, t["goals_title"].upper(), (90, 170, 255), (40, 100, 220))
    d = ImageDraw.Draw(img)
    y = 140
    for name, progress, reward in t["goals"]:
        x = 40
        if progress is None:
            img.alpha_composite(check_mark(46), (x, y + 2))
            plain_text(d, (x + 62, y + 12), name, 26, (60, 58, 66))
            pill = price_tag(reward, 22, fill=(170, 176, 186))
        else:
            d.ellipse((x, y + 2, x + 46, y + 48), fill=(243, 241, 236), outline=(210, 205, 196), width=3)
            plain_text(d, (x + 62, y + 2), name, 26, (60, 58, 66))
            bar = (x + 62, y + 38, x + 62 + 250, y + 54)
            d.rounded_rectangle(bar, radius=8, fill=(232, 229, 222))
            share = progress[0] / progress[1]
            d.rounded_rectangle((bar[0], bar[1], bar[0] + (bar[2] - bar[0]) * share, bar[3]), radius=8,
                                fill=(34, 160, 107))
            plain_text(d, (bar[2] + 12, y + 46), "%d/%d" % progress, 20, (120, 116, 128), anchor="lm")
            pill = price_tag(reward, 22, fill=(240, 150, 20))
        img.alpha_composite(pill, (int(width - pill.width - 14), int(y + 2)))
        y += 70
    counter = price_tag(t["goals_done"], 22, fill=(30, 80, 190))
    img.alpha_composite(counter, (int(width - counter.width - 14), int(69 - counter.height / 2)))
    return img


def thumb_daily(world, cache, lang):
    t = TEXT[lang]
    base = render_background(world, "city", cache)
    base = grade(base, saturation=1.8).filter(ImageFilter.GaussianBlur(7)).convert("RGBA")
    wash = gradient(base.size, (50, 150, 255), (110, 60, 220)).convert("RGBA")
    wash.putalpha(150)
    base.alpha_composite(wash)
    base = vignette(base.convert("RGB"), 0.7, (24, 16, 80)).convert("RGBA")
    base.alpha_composite(light_burst(base.size, 960, 600, 700, color=(255, 236, 170), alpha=0.35, ray_alpha=0.15,
                                     rays=22))
    rng = random.Random(21)
    for _ in range(36):  # konfeti
        x, y = rng.uniform(40, W - 40), rng.uniform(300, H - 40)
        c = rng.choice(LINE_COLORS)
        piece = Image.new("RGBA", (24, 12), c + (255,))
        put(base, piece.rotate(rng.uniform(0, 180), expand=True, resample=Image.BICUBIC), x, y)
    daily = tilt(daily_card(lang), 2)
    goals = tilt(goals_card(lang), -2)
    put(base, daily, 615, 630)
    put(base, goals, 1330, 630)
    scatter(base, [("coin", 290, 400, 40, 20), ("coin", 1660, 410, 36, -30), ("note", 220, 860, 130, -25),
                   ("coin", 1700, 860, 40, 40), ("spark", 960, 430, 30, 0), ("spark", 1010, 860, 26, 0),
                   ("note", 1760, 640, 120, 30), ("coin", 170, 620, 30, -10)])
    title = [chunky(line, 150) for line in t["t5"]]
    block = title_block(title, 1250, 330, angle=-3)
    put(base, block, 960, 30 + block.height / 2)
    badge = starburst(t["soon_badge"], 92, top=(160, 110, 255), bottom=(96, 50, 214), angle=-10)
    rib = ribbon(t["soon"], 46, top=(160, 110, 255), bottom=(96, 50, 214))
    put(base, rib, 1000, 985)
    put(base, badge, 1000 - rib.width / 2 - 40, 970)
    return base


# ================================================================ simge (512×512)
def ribbon_path(draw, points, color, width, ink=INK):
    draw.line(points, fill=ink + (255,), width=width + 10, joint="curve")
    draw.line(points, fill=color + (255,), width=width, joint="curve")


def icon(lang, model_id="sehir", livery="sunny", size=512, yaw=36, bus_width=440, bus_cx=None, bus_bottom=490):
    t = TEXT[lang]
    s = 2
    S = size * s
    img = Image.new("RGBA", (S, S), (0, 0, 0, 255))
    # arka plan: açık gök mavisinden koyuya ışınsal geçiş ve ışınlar
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    d = np.sqrt((xx - S * 0.5) ** 2 + (yy - S * 0.55) ** 2) / (S * 0.75)
    inner, outer = np.array([110, 214, 255], np.float32), np.array([22, 92, 214], np.float32)
    bg = inner * (1 - np.clip(d, 0, 1)[..., None]) + outer * np.clip(d, 0, 1)[..., None]
    img = Image.fromarray(bg.astype(np.uint8), "RGB").convert("RGBA")
    img.alpha_composite(light_burst((S, S), S * 0.5, S * 0.6, S * 0.5, color=(255, 255, 255), alpha=0.35,
                                    ray_alpha=0.13, rays=16))
    # hat şeritleri ve duraklar (oyundaki harita görünümü gibi), alt yarıda
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    dr = ImageDraw.Draw(layer)
    paths = [
        ([(-40, 720), (200, 690), (420, 760), (640, 700), (1100, 760)], LINE_COLORS[0]),
        ([(-40, 880), (260, 860), (520, 930), (760, 880), (1100, 900)], LINE_COLORS[2]),
        ([(160, 1100), (240, 900), (330, 700), (520, 560), (700, 420)], LINE_COLORS[3]),
    ]
    for pts, color in paths:
        ribbon_path(dr, pts, color, 34)
    for x, y in [(200, 690), (420, 760), (260, 860), (760, 880), (330, 700)]:
        dr.ellipse((x - 26, y - 26, x + 26, y + 26), fill=WHITE + (255,), outline=INK + (255,), width=10)
    img.alpha_composite(layer)
    img = img.resize((size, size), Image.LANCZOS)
    # para ve parıltılar
    scatter(img, [("coin", 58, 262, 24, 20), ("coin", 462, 228, 22, -30), ("spark", 470, 300, 15, 0),
                  ("spark", 44, 190, 13, 0), ("coin", 40, 470, 20, 50), ("coin", 476, 470, 20, -20)])
    bus = hero_bus(model_id, bus_width, yaw=yaw, pitch=13, outline=6.0, line=1.2, livery=livery)
    place_bus(img, bus, bus_cx or size / 2 + 8, bus_bottom, shadow=0.6)
    # başlık: iki satır, üstte
    lines = t["icon"]
    first = chunky(lines[0], 120, top=WHITE_TOP, bottom=WHITE_BOTTOM, ow=0.12)
    second = chunky(lines[1], 120, ow=0.12)
    block = tilt(fit(stack([first, second], gap=-14), size - 70, 215), -4)
    put(img, block, size / 2, 22 + block.height / 2)
    return img


# ================================================================ ana akış
THUMBS = [("1", thumb_title), ("2", thumb_city), ("3", thumb_fleet), ("4", thumb_together), ("5", thumb_daily)]


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("dump", help="sim-showcase.txt.gz (roblox-build dalından)")
    parser.add_argument("--out", default=os.path.join(os.path.dirname(HERE), "store"))
    parser.add_argument("--cache", default="", help="harita görünümlerinin saklandığı klasör")
    parser.add_argument("--only", default="", help="yalnız bunlar (virgülle): icon, en-1, tr-3, …")
    args = parser.parse_args()
    with open(args.dump, "rb") as handle:
        digest = hashlib.sha1(handle.read()).hexdigest()[:10]
    cache = args.cache or os.path.join(tempfile.gettempdir(), "bus-empire-store-art-" + digest)
    os.makedirs(cache, exist_ok=True)
    wanted = set(filter(None, args.only.split(",")))
    world = render_sim.load(args.dump)
    print("döküm: %d parça · görünüm önbelleği: %s" % (len(world.parts), cache))
    if not wanted or "icon" in wanted:
        save(icon("en"), os.path.join(args.out, "icon-512.png"))
        save(icon("tr"), os.path.join(args.out, "icon-512-tr.png"))
    for number, make in THUMBS:
        for lang in ("en", "tr"):
            name = "%s-%s" % (lang, number)
            if wanted and name not in wanted:
                continue
            save(make(world, cache, lang), os.path.join(args.out, "thumbnails", name + ".jpg"))
    first = os.path.join(args.out, "thumbnails", "en-1.jpg")
    if os.path.exists(first) and (not wanted or "en-1" in wanted):
        shutil.copyfile(first, os.path.join(args.out, "thumbnail-1920x1080.jpg"))
        print("  " + os.path.join(args.out, "thumbnail-1920x1080.jpg") + " (en-1)")


if __name__ == "__main__":
    main()
