#!/usr/bin/env python3
"""Canlandırma denemesinin dökümünden (tests/sim → sim-world.txt.gz) resim üretir.

Roblox'un kendi görüntüsü değildir: parçaların konumu, boyutu, rengi ve arazi ızgarası basit bir ışıkla çizilir.
Amaç, oyunu açmadan şehrin nasıl göründüğünü ve bir şeyin yanlış yerde olup olmadığını görmek.

    python3 tools/render_sim.py sim-world.txt.gz cikti_klasoru [--views genel,merkez,…]

Çıktılar: overview.png (tam harita, tepeden) ve view-<ad>.png (oyun kamerasına benzer eğik bakışlar).
"""
import argparse
import gzip
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

# Roblox'un varsayılan arazi renkleri (oyun SetMaterialColor ile değiştirirse dökümdeki renk kullanılır)
TERRAIN_COLORS = {
    "Grass": (106, 127, 63), "LeafyGrass": (115, 132, 74), "Sand": (143, 126, 95), "Ground": (102, 92, 59),
    "Mud": (58, 46, 36), "Rock": (102, 108, 111), "Slate": (63, 127, 107), "Concrete": (127, 102, 63),
    "Asphalt": (115, 123, 107), "Pavement": (148, 148, 140), "Sandstone": (137, 90, 71),
    "Limestone": (206, 173, 148), "Snow": (195, 199, 218), "Brick": (138, 86, 62), "Cobblestone": (132, 123, 90),
    "Salt": (198, 189, 181), "Basalt": (30, 30, 37), "CrackedLava": (232, 156, 74), "Glacier": (101, 176, 234),
    "Ice": (129, 194, 224), "WoodPlanks": (139, 109, 79), "Water": (12, 84, 91), "Air": (20, 20, 24),
}
SUN = np.array([0.45, 0.78, 0.44])
SUN = SUN / np.linalg.norm(SUN)
AMBIENT = 0.58
DIFFUSE = 0.50


def hex_rgb(text):
    return (int(text[0:2], 16), int(text[2:4], 16), int(text[4:6], 16))


class World:
    def __init__(self):
        self.parts = []  # sözlükler
        self.grid = None  # (minX, minZ, cols, rows, cell)
        self.rows = {}  # satır → [(malzeme no, adet)]
        self.materials = {}  # no → (ad, renk, enAlçak, enYüksek)
        self.water = None  # (renk, saydamlık)
        self.stops, self.depots, self.landmarks = [], [], []

    def material_color(self, ident):
        name, color, _low, _high = self.materials.get(ident, ("Air", None, 0, 0))
        if name == "Water" and self.water:
            base = np.array(self.water[0], dtype=float)
            # su saydam: altındaki kumla karışmış gibi biraz açılır
            return tuple(int(v) for v in base * 0.75 + np.array([150, 190, 200]) * 0.25)
        if color:
            return color
        return TERRAIN_COLORS.get(name, (128, 128, 128))

    def material_top(self, ident):
        return self.materials.get(ident, ("Air", None, 0, 0))[3]


def rotation_matrix(text):
    if text == "0":
        return np.eye(3)
    if text.startswith("y"):
        angle = math.radians(float(text[1:]))
        c, s = math.cos(angle), math.sin(angle)
        return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    return np.array([float(v) for v in text.split(",")]).reshape(3, 3)


def load(path):
    world = World()
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf-8") as handle:
        for line in handle:
            line = line.rstrip("\n")
            if line.startswith("P|"):
                f = line.split("|")
                world.parts.append({
                    "group": f[1], "class": f[2], "shape": f[3],
                    "pos": np.array([float(f[4]), float(f[5]), float(f[6])]),
                    "size": np.array([float(f[7]), float(f[8]), float(f[9])]),
                    "rot": rotation_matrix(f[10]), "color": hex_rgb(f[11]), "alpha": 1.0 - float(f[12]),
                    "material": f[13], "flags": f[14] if len(f) > 14 else "",
                })
            elif line.startswith("TG|"):
                f = line.split("|")
                world.grid = (float(f[1]), float(f[2]), int(f[3]), int(f[4]), float(f[5]))
            elif line.startswith("TR|"):
                f = line.split("|")
                runs = []
                if f[2]:
                    for item in f[2].split(","):
                        ident, count = item.split("*")
                        runs.append((int(ident), int(count)))
                world.rows[int(f[1])] = runs
            elif line.startswith("TM|"):
                f = line.split("|")
                world.materials[int(f[1])] = (f[2], hex_rgb(f[3]) if f[3] else None, float(f[4]), float(f[5]))
            elif line.startswith("TW|"):
                f = line.split("|")
                world.water = (hex_rgb(f[1]), float(f[2]))
            elif line.startswith("CS|"):
                f = line.split("|")
                world.stops.append({"id": f[1], "name": f[2], "x": float(f[3]), "z": float(f[4]), "w": float(f[5])})
            elif line.startswith("CD|"):
                f = line.split("|")
                world.depots.append({"index": int(f[1]), "x": float(f[2]), "z": float(f[3]),
                                     "plotX": float(f[4]), "plotZ": float(f[5])})
            elif line.startswith("CL|"):
                f = line.split("|")
                world.landmarks.append({"name": f[1], "kind": int(f[2]), "x": float(f[3]), "z": float(f[4]),
                                        "fame": float(f[5])})
    return world


# ---------------------------------------------------------------- geometri
def unit_prism(sides):
    """Y ekseni boyunca birim prizma (yarıçap 0.5, yükseklik 1): yüzler köşe dizileri olarak."""
    ring = [(0.5 * math.cos(2 * math.pi * i / sides), 0.5 * math.sin(2 * math.pi * i / sides)) for i in range(sides)]
    faces = [[(x, 0.5, z) for x, z in ring], [(x, -0.5, z) for x, z in reversed(ring)]]
    for i in range(sides):
        (x0, z0), (x1, z1) = ring[i], ring[(i + 1) % sides]
        faces.append([(x0, -0.5, z0), (x0, 0.5, z0), (x1, 0.5, z1), (x1, -0.5, z1)])
    return faces


BLOCK = [
    [(-.5, .5, -.5), (.5, .5, -.5), (.5, .5, .5), (-.5, .5, .5)],  # üst
    [(-.5, -.5, .5), (.5, -.5, .5), (.5, -.5, -.5), (-.5, -.5, -.5)],  # alt
    [(-.5, -.5, -.5), (.5, -.5, -.5), (.5, .5, -.5), (-.5, .5, -.5)],  # ön (−Z)
    [(.5, -.5, .5), (-.5, -.5, .5), (-.5, .5, .5), (.5, .5, .5)],  # arka (+Z)
    [(.5, -.5, -.5), (.5, -.5, .5), (.5, .5, .5), (.5, .5, -.5)],  # sağ (+X)
    [(-.5, -.5, .5), (-.5, -.5, -.5), (-.5, .5, -.5), (-.5, .5, .5)],  # sol (−X)
]
# Kama: yüksek kenar arkada (+Z), eğim öne (−Z) iner
WEDGE = [
    [(-.5, -.5, -.5), (.5, -.5, -.5), (.5, .5, .5), (-.5, .5, .5)],  # eğim
    [(-.5, -.5, .5), (.5, -.5, .5), (.5, -.5, -.5), (-.5, -.5, -.5)],  # alt
    [(.5, -.5, .5), (-.5, -.5, .5), (-.5, .5, .5), (.5, .5, .5)],  # arka
    [(.5, -.5, -.5), (.5, -.5, .5), (.5, .5, .5)],  # sağ üçgen
    [(-.5, -.5, .5), (-.5, -.5, -.5), (-.5, .5, .5)],  # sol üçgen
]
# Köşe kaması: tepe bir köşede (yaklaşık)
CORNER = [
    [(-.5, -.5, .5), (.5, -.5, .5), (.5, -.5, -.5), (-.5, -.5, -.5)],
    [(-.5, -.5, -.5), (.5, -.5, -.5), (.5, .5, -.5)],
    [(.5, -.5, -.5), (.5, -.5, .5), (.5, .5, -.5)],
    [(.5, -.5, .5), (-.5, -.5, .5), (.5, .5, -.5)],
    [(-.5, -.5, .5), (-.5, -.5, -.5), (.5, .5, -.5)],
]
PRISM_Y = unit_prism(12)
# Roblox silindiri X ekseni boyunca uzanır
PRISM_X = [[(y, x, z) for x, y, z in face] for face in PRISM_Y]
BALL = unit_prism(10)


def faces_of(part):
    shape = part["shape"]
    size = part["size"].copy()
    if shape in ("Block", "Mesh", "Mesh:Brick", "Mesh:FileMesh", "Mesh:Head", "Mesh:Torso"):
        template = BLOCK
    elif shape in ("Wedge", "Mesh:Wedge"):
        template = WEDGE
    elif shape == "CornerWedge":
        template = CORNER
    elif shape == "Cylinder":
        template = PRISM_X
        d = min(size[1], size[2])
        size[1] = size[2] = d
    elif shape in ("CylinderY", "Mesh:Cylinder"):
        template = PRISM_Y
    elif shape in ("Ball", "Mesh:Sphere"):
        template = BALL
        d = min(size) if shape == "Ball" else None
        if d:
            size[:] = d
    else:
        template = BLOCK
    rot, pos = part["rot"], part["pos"]
    out = []
    for face in template:
        local = np.array(face) * size
        out.append(local @ rot.T + pos)
    return out


def shade(color, normal, material):
    if material == "Neon":
        return tuple(min(255, int(c * 1.08 + 12)) for c in color)
    light = AMBIENT + DIFFUSE * max(0.0, float(normal @ SUN))
    return tuple(max(0, min(255, int(c * light))) for c in color)


def face_normal(points):
    a, b, c = points[0], points[1], points[2]
    n = np.cross(b - a, c - a)
    length = np.linalg.norm(n)
    return n / length if length > 1e-12 else np.array([0.0, 1.0, 0.0])


# ---------------------------------------------------------------- zemin dokusu
TEXTURE_SCALE = 3  # hücre başına doku pikseli
EMPTY = (40, 40, 46)
FLAT_TOP = 0.75  # üstü bundan alçak parçalar yere yatık sayılır: yalnız üst yüzleri çizilir


def ground_texture(world):
    """Arazi ızgarasından yumuşatılmış zemin dokusu. Roblox arazisi voksel köşelerini yuvarlar ve malzemeleri
    birbirine geçirir; burada her malzemenin maskesi bulanıklaştırılıp keskinleştirilerek aynı etki taklit
    edilir (kare kare değil, yuvarlak sınırlar)."""
    if getattr(world, "_texture", None) is not None:
        return world._texture
    _min_x, _min_z, cols, rows, _cell = world.grid
    ids = np.zeros((rows, cols), dtype=np.uint8)
    for row, runs in world.rows.items():
        col = 0
        for ident, count in runs:
            ids[row, col:col + count] = ident
            col += count
    size = (cols * TEXTURE_SCALE, rows * TEXTURE_SCALE)
    total = np.zeros((size[1], size[0], 3), dtype=np.float32)
    weight = np.zeros((size[1], size[0]), dtype=np.float32)
    for ident in np.unique(ids):
        empty = world.water[0] if world.water else EMPTY
        color = np.array(empty if ident == 0 else world.material_color(int(ident)), dtype=np.float32)
        mask = Image.fromarray(((ids == ident) * 255).astype(np.uint8), "L").resize(size, Image.NEAREST)
        mask = mask.filter(ImageFilter.GaussianBlur(radius=TEXTURE_SCALE * 0.62))
        share = (np.asarray(mask, dtype=np.float32) / 255.0) ** 5
        total += share[..., None] * color
        weight += share
    texture = (total / np.maximum(weight, 1e-6)[..., None]).astype(np.uint8)
    world._texture = texture
    return texture


# ---------------------------------------------------------------- tepeden genel görünüm
def render_overview(world, path, scale, pad=0.0):
    """Tepeden genel görünüm. pad > 0 ise harita sınırının dışında her yönde bu kadar stud daha çizilir (harita
    dışındaki parçalar, ör. deniz ve istemcinin kenar halkası, görünsün)."""
    min_x, min_z, cols, rows, cell = world.grid if world.grid else (-2520, -1256, 1260, 627, 4)
    inner = (int(cols * cell * scale), int(rows * cell * scale))
    offset = int(round(pad * scale))
    width, height = inner[0] + 2 * offset, inner[1] + 2 * offset
    image = Image.new("RGB", (width, height), EMPTY)
    if world.grid:
        image.paste(Image.fromarray(ground_texture(world), "RGB").resize(inner, Image.LANCZOS), (offset, offset))
    draw = ImageDraw.Draw(image, "RGBA")
    min_x, min_z = min_x - offset / scale, min_z - offset / scale

    def to_px(x, z):
        return ((x - min_x) * scale, (z - min_z) * scale)

    # gölgeler (basit: üst yüzün güneş yönünde yere izdüşümü)
    order = sorted(world.parts, key=lambda p: p["pos"][1] + p["size"][1] / 2)
    for part in order:
        if part["alpha"] < 0.3 or "S" not in part["flags"]:
            continue
        top = part["pos"][1] + part["size"][1] / 2
        if top < 1.2:
            continue
        faces = faces_of(part)
        shadow = faces[0] - np.outer(faces[0][:, 1] / SUN[1], SUN)
        draw.polygon([to_px(p[0], p[2]) for p in shadow], fill=(30, 26, 40, 60))
    for part in order:
        if part["alpha"] < 0.05:
            continue
        alpha = int(255 * part["alpha"])
        for face in faces_of(part):
            normal = face_normal(face)
            if normal[1] <= 0.05:
                continue
            color = shade(part["color"], normal, part["material"])
            draw.polygon([to_px(p[0], p[2]) for p in face], fill=color + (alpha,))
    image.save(path)
    return image.size


# ---------------------------------------------------------------- eğik bakış (oyun kamerası gibi)
class Camera:
    def __init__(self, focus, distance, pitch_deg, yaw_deg, fov_deg, size):
        self.width, self.height = size
        pitch, yaw = math.radians(pitch_deg), math.radians(yaw_deg)
        # odak noktasından geriye ve yukarıya
        back = np.array([math.sin(yaw) * math.cos(pitch), math.sin(pitch), math.cos(yaw) * math.cos(pitch)])
        self.position = np.array(focus, dtype=float) + back * distance
        forward = -back
        right = np.cross(forward, np.array([0.0, 1.0, 0.0]))
        right /= np.linalg.norm(right)
        up = np.cross(right, forward)
        self.basis = np.array([right, up, forward])
        self.tan = math.tan(math.radians(fov_deg) / 2)
        self.aspect = self.width / self.height

    def project(self, points):
        relative = (points - self.position) @ self.basis.T
        depth = relative[:, 2]
        safe = np.where(depth < 0.5, 0.5, depth)
        x = (relative[:, 0] / (safe * self.tan * self.aspect) + 1) / 2 * self.width
        y = (1 - relative[:, 1] / (safe * self.tan)) / 2 * self.height
        return np.stack([x, y], axis=1), depth

    def ground_ray(self, sx, sy, level=0.0):
        nx = (2 * sx / self.width - 1) * self.tan * self.aspect
        ny = (1 - 2 * sy / self.height) * self.tan
        direction = self.basis[0] * nx + self.basis[1] * ny + self.basis[2]
        if direction[1] >= -1e-6:
            return None
        t = (level - self.position[1]) / direction[1]
        return self.position + direction * t


def render_view(world, path, focus, distance, pitch=55, yaw=0, fov=50, size=(1600, 900), supersample=2):
    width, height = size[0] * supersample, size[1] * supersample
    camera = Camera(focus, distance, pitch, yaw, fov, (width, height))
    image = Image.new("RGB", (width, height), (188, 214, 232))
    draw = ImageDraw.Draw(image, "RGBA")

    # görünen zemin alanı (ekranın köşelerinden yere inen ışınlar)
    corners = [camera.ground_ray(x, y) for x, y in ((0, 0), (width, 0), (width, height), (0, height))]
    corners = [c for c in corners if c is not None]
    reach = distance * 6
    if len(corners) == 4:
        xs, zs = [c[0] for c in corners], [c[2] for c in corners]
        view = (max(min(xs), focus[0] - reach), max(min(zs), focus[2] - reach),
                min(max(xs), focus[0] + reach), min(max(zs), focus[2] + reach))
    else:
        view = (focus[0] - reach, focus[2] - reach, focus[0] + reach, focus[2] + reach)

    # zemin: her ekran pikselinden yere ışın atılır, renk yumuşatılmış dokudan okunur (uzakta hafif pus)
    if world.grid:
        min_x, min_z, cols, rows, cell = world.grid
        texture = ground_texture(world)
        sea = np.array(world.water[0] if world.water else (94, 166, 196), dtype=np.float32)
        sky = np.array((188, 214, 232), dtype=np.float32)
        pixels = np.asarray(image, dtype=np.uint8).copy()
        per_stud = TEXTURE_SCALE / cell
        columns = (np.arange(width, dtype=np.float32) + 0.5) / width * 2 - 1
        nx = columns * camera.tan * camera.aspect
        for y0 in range(0, height, 256):
            y1 = min(height, y0 + 256)
            ny = (1 - (np.arange(y0, y1, dtype=np.float32) + 0.5) / height * 2) * camera.tan
            dx = camera.basis[0][0] * nx[None, :] + camera.basis[1][0] * ny[:, None] + camera.basis[2][0]
            dy = camera.basis[0][1] * nx[None, :] + camera.basis[1][1] * ny[:, None] + camera.basis[2][1]
            dz = camera.basis[0][2] * nx[None, :] + camera.basis[1][2] * ny[:, None] + camera.basis[2][2]
            down = dy < -1e-4
            t = np.where(down, -camera.position[1] / np.where(down, dy, -1.0), 0.0)
            gx, gz = camera.position[0] + dx * t, camera.position[2] + dz * t
            u = np.floor((gx - min_x) * per_stud).astype(np.int64)
            v = np.floor((gz - min_z) * per_stud).astype(np.int64)
            inside = down & (u >= 0) & (u < texture.shape[1]) & (v >= 0) & (v < texture.shape[0])
            colors = np.empty((y1 - y0, width, 3), dtype=np.float32)
            colors[:] = sea
            colors[inside] = texture[v[inside], u[inside]]
            reach_to = np.sqrt(dx * dx + dy * dy + dz * dz) * t
            haze = np.clip((reach_to - distance * 2.5) / (distance * 9), 0, 0.55)[..., None]
            colors = colors * (1 - haze) + sky * haze
            block = pixels[y0:y1]
            block[down] = colors[down].astype(np.uint8)
        image = Image.fromarray(pixels, "RGB")
        draw = ImageDraw.Draw(image, "RGBA")

    margin = 60
    def reach_of(p):
        return margin + float(max(p["size"][0], p["size"][2])) / 2

    visible = [p for p in world.parts
               if view[0] - reach_of(p) <= p["pos"][0] <= view[2] + reach_of(p)
               and view[1] - reach_of(p) <= p["pos"][2] <= view[3] + reach_of(p) and p["alpha"] >= 0.05]

    # gölgeler
    shadow_layer = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow_layer)
    for part in visible:
        if "S" not in part["flags"] or part["alpha"] < 0.3:
            continue
        top = part["pos"][1] + part["size"][1] / 2
        if top < 0.9:
            continue
        for face in faces_of(part):
            if face_normal(face)[1] < 0.3:
                continue
            ground = face - np.outer((face[:, 1] - 0.32) / SUN[1], SUN)
            points, depth = camera.project(ground)
            if depth.min() < 1:
                continue
            shadow_draw.polygon([tuple(p) for p in points], fill=(38, 32, 52, 255))
    alpha = shadow_layer.split()[3].point(lambda v: 70 if v else 0)
    shadow_layer.putalpha(alpha)
    image.paste(shadow_layer, (0, 0), shadow_layer)
    draw = ImageDraw.Draw(image, "RGBA")

    # parçalar: yüzler uzaktan yakına
    # Yere yatık ince parçalar (yollar, diskler, zemin levhaları) önce ve alçaktan yükseğe çizilir, yalnız üst
    # yüzleriyle: gerçek motorda iç içe geçen uçlar görünmez, alt sınıf yol üsttekinin altında kalır.
    faces = []
    for part in visible:
        top = part["pos"][1] + abs(part["rot"][1] @ part["size"]) / 2
        flat = top <= FLAT_TOP
        for face in faces_of(part):
            normal = face_normal(face)
            if flat and normal[1] < 0.5:
                continue
            centre = face.mean(axis=0)
            if normal @ (camera.position - centre) <= 0:
                continue
            points, depth = camera.project(face)
            if depth.min() < 1:
                continue
            if points[:, 0].max() < 0 or points[:, 0].min() > width or points[:, 1].max() < 0 \
                    or points[:, 1].min() > height:
                continue
            distance_to = float(np.linalg.norm(camera.position - centre))
            key = (0, top, -distance_to) if flat else (1, -distance_to, 0.0)
            faces.append((key, points, shade(part["color"], normal, part["material"]),
                          int(255 * part["alpha"])))
    faces.sort(key=lambda item: item[0])
    for _key, points, color, alpha_value in faces:
        draw.polygon([tuple(p) for p in points], fill=color + (alpha_value,))

    if supersample > 1:
        image = image.resize(size, Image.LANCZOS)
    image.save(path)
    return len(visible), len(faces)


# Oyun kamerası (Shared/Style): dar görüş açısı, dik bakış. Uzaklıklar bu açıya göre.
GAME_FOV = 24
GAME_PITCH = 72


def default_views(world):
    views = [("genel", (0.0, 0.0, 0.0), 6200, GAME_PITCH, 0)]
    if world.stops:
        busiest = max(world.stops, key=lambda s: s["w"])
        views.append(("merkez", (busiest["x"], 0.0, busiest["z"]), 1500, GAME_PITCH, 0))
        views.append(("merkez-yakin", (busiest["x"], 0.0, busiest["z"]), 520, 62, 20))
    if world.depots:
        depot = world.depots[0]
        views.append(("garaj", (depot["plotX"], 0.0, depot["plotZ"]), 380, 62, 20))
    if world.landmarks:
        famous = max(world.landmarks, key=lambda l: l["fame"])
        views.append(("simge", (famous["x"], 0.0, famous["z"]), 700, 62, -25))
    bridges = [p for p in world.parts if p["group"].endswith("Bridges")]
    if bridges:
        longest = max(bridges, key=lambda p: max(p["size"]))
        views.append(("kopru", (longest["pos"][0], 0.0, longest["pos"][2]), 1100, 60, 35))
    return views


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("dump")
    parser.add_argument("out")
    parser.add_argument("--scale", type=float, default=0.6, help="genel görünümde piksel/birim")
    parser.add_argument("--pad", type=float, default=0.0, help="genel görünümde harita dışına taşma (stud)")
    parser.add_argument("--views", default="", help="yalnız bu görünümler (virgülle)")
    parser.add_argument("--at", default="", help="ek görünüm: ad:x:z:uzaklık[:eğim[:yön]]")
    parser.add_argument("--size", default="1600x900", help="görünüm resmi boyutu (GENxYÜK)")
    args = parser.parse_args()
    view_size = tuple(int(v) for v in args.size.lower().split("x"))
    world = load(args.dump)
    os.makedirs(args.out, exist_ok=True)
    print("parça: %d, arazi satırı: %d, durak: %d" % (len(world.parts), len(world.rows), len(world.stops)))
    wanted = set(filter(None, args.views.split(",")))
    if not wanted or "overview" in wanted:
        size = render_overview(world, os.path.join(args.out, "overview.png"), args.scale, args.pad)
        print("overview.png %dx%d" % size)
    views = default_views(world)
    for item in filter(None, args.at.split(",")):
        f = item.split(":")
        views.append((f[0], (float(f[1]), 0.0, float(f[2])), float(f[3]),
                      float(f[4]) if len(f) > 4 else 55, float(f[5]) if len(f) > 5 else 0))
    for name, focus, distance, pitch, yaw in views:
        if wanted and name not in wanted:
            continue
        count, faces = render_view(world, os.path.join(args.out, "view-%s.png" % name), focus, distance, pitch, yaw,
                                   fov=GAME_FOV, size=view_size)
        print("view-%s.png: %d parça, %d yüz" % (name, count, faces))


if __name__ == "__main__":
    main()
