#!/usr/bin/env python3
"""
Roblox sürümünün Avrupa şehirleri (roblox/tools/roblox_cities.py) için city.bytes üretir. Unity oyununun şehir
kurucusu Tools/build_city.py modül olarak kullanılır; Unity oyununa ve onun şehir listesine dokunulmaz:
  - çıktı klasörü (build_city.OUT) Tools/.cache/roblox-cities/<kimlik>/ olur (git'e girmez),
  - ünlü mekânlar Tools/city_landmarks.json yerine roblox/tools/europe_landmarks.json'dan okunur ve yalnız mekân
    türündeki OpenStreetMap noktalarına oturtulur (Avrupa'da durak, istasyon, taksi durağı çoğu kez simgenin adını taşır),
  - durak adları tek biçime getirilir: Paris'in belediye bölgeleri OSM'de karışık adlıdır ("15. arrondissement",
    "Paris'in 7. bölgesi", "Paris 5. bölge"); hepsi "15e arrondissement" olur, "Centre-Ville", "Église" gibi genel adlar atılır,
  - elle seçilmiş duraklar (europe_landmarks.json "_duraklar"): OSM'de yer adı noktası seyrek olan tarihî merkezlere
    gerçek adlı duraklar eklenir; yanındaki (CURATED_CLEAR m) kendiliğinden durak atılır,
  - harita resmi (map.jpg) çizilmez: Roblox verisi yalnız city.bytes'ı ve vektör döşemelerini okur.
Döşemeler Tools/.cache/tiles önbelleğine iner (tiles.openfreemap.org; veri © OpenStreetMap katkıcıları, ODbL).

Sonra Luau verisi: python3 roblox/tools/build_city_data.py --city <kimlik>

Kullanım: python3 roblox/tools/build_world_city.py [--fetch-only] [kimlik ...]   (boşsa bütün Avrupa şehirleri)
"""
import argparse
import builtins
import json
import math
import os
import re

import roblox_cities as rc

bc = rc.bc

LANDMARKS = os.path.join(rc.HERE, "europe_landmarks.json")
UNITY_LANDMARKS = os.path.abspath(os.path.join(bc.REPO, "Tools", "city_landmarks.json"))


def _open(path, *args, **kwargs):
    """build_city.build_landmarks'ın açtığı Unity mekân listesini Roblox'un Avrupa listesine çevirir."""
    if isinstance(path, str) and os.path.abspath(path) == UNITY_LANDMARKS:
        path = LANDMARKS
    return builtins.open(path, *args, **kwargs)


bc.OUT = rc.CACHE
bc.open = _open  # modül içindeki open() önce modülün kendi adına bakar; öteki dosyalar olduğu gibi açılır

# Oturtmada kullanılan POI sınıfları (OpenMapTiles): simgenin kendisi olabilecekler. Seyir noktası (viewpoint) simgeye
# bakan tepedir, simge değil.
LANDMARK_POI_CLASSES = {"attraction", "castle", "college", "monument", "museum", "park", "place_of_worship", "stadium", "theatre"}
LANDMARK_POI_SUBCLASSES = {"marketplace", "university"}

# Elle seçilen durağın çevresinde kendiliğinden gelen yer adı durağı tutulmaz (iki durak üst üste binmesin).
CURATED_CLEAR = 550
MAX_STOPS = 110

ARRONDISSEMENT = re.compile(r"^(\d{1,2})(?:e|er) Arrondissement$")
GENERIC_STOP_NAMES = {"Centre", "Centre-Ville", "City Centre", "Église", "Gare", "Mairie", "Town Centre", "Université"}


def landmark_layers(layers):
    """build_city.build_landmarks'a giden katmanlar: durak, istasyon, taksi, bilgi panosu gibi aynı adlı noktalar atılır."""
    poi = [f for f in layers.get("poi", [])
           if (f[2].get("class") in LANDMARK_POI_CLASSES or f[2].get("subclass") in LANDMARK_POI_SUBCLASSES)
           and f[2].get("subclass") != "viewpoint"]
    return dict(layers, poi=poi)


def stop_layers(layers):
    """build_city.build_stops'a giden yer adları (bkz. üstteki açıklama)."""
    places = []
    for kind, parts, props in layers.get("place", []):
        match = ARRONDISSEMENT.match(props.get("name") or "")
        if match:
            number = int(match.group(1))
            name = f"{number}{'er' if number == 1 else 'e'} arrondissement"
            props = dict(props, name=name, **{"name:tr": name})
        elif (props.get("name:tr") or props.get("name")) in GENERIC_STOP_NAMES:
            continue
        places.append((kind, parts, props))
    return dict(layers, place=places)


def curated_stops(city, rows, stops, nodes):
    """Elle seçilmiş durakları (ad, enlem, boylam, ağırlık) en yakın yol düğümüne oturtup başa koyar."""
    picked = []
    for name, lat, lon, weight in rows:
        x, z = city.meters(city.gp(lon, lat))
        node, dist = bc.nearest_node(nodes, x, z)
        if dist > 900:
            print(f"  uyarı: durak {name} yola çok uzak ({dist:.0f} m), atlandı")
            continue
        picked.append((name, x, z, round(float(weight), 3), node))
    names = {stop[0] for stop in picked}
    kept = [stop for stop in stops
            if stop[0] not in names and all(math.hypot(stop[1] - c[1], stop[2] - c[2]) >= CURATED_CLEAR for c in picked)]
    for stop in stops:
        if stop not in kept:
            print(f"  durak {stop[0]} elle seçilen bir durağın yanında, atıldı")
    return (picked + kept)[:MAX_STOPS]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fetch-only", action="store_true", help="yalnız döşemeleri indir")
    parser.add_argument("cities", nargs="*")
    args = parser.parse_args()
    europe = [city.cid for city in rc.CITIES if not city.unity]
    wanted = args.cities or europe
    for cid in wanted:
        if cid not in europe:
            raise SystemExit(f"{cid}: Avrupa şehri değil (İstanbul'un verisi Unity oyunundan gelir)")
    curated = json.load(open(LANDMARKS, encoding="utf-8"))
    template = bc.tile_url_template()
    for cid in wanted:
        city = bc.City(*rc.spec(cid))
        tiles = bc.fetch_tiles(template, city.bbox)
        if args.fetch_only:
            print(f"{city.name}: {len(tiles)} döşeme")
            continue
        layers = bc.load_layers(city, tiles)
        folder = os.path.join(bc.OUT, cid)
        os.makedirs(folder, exist_ok=True)
        nodes, edges = bc.build_graph(city, layers)
        stops = bc.build_stops(city, stop_layers(layers), nodes)
        stops = curated_stops(city, curated.get("_duraklar", {}).get(cid, []), stops, nodes)
        landmarks = bc.build_landmarks(city, landmark_layers(layers))
        bc.write_bytes(city, stops, landmarks, nodes, edges, os.path.join(folder, "city.bytes"))
        x0, z0, x1, z1 = city.bounds_m()
        print(f"{city.name}: {len(tiles)} döşeme, {(x1 - x0) / 1000:.1f} × {(z1 - z0) / 1000:.1f} km, {len(nodes)} düğüm, "
              f"{len(edges)} kenar, {len(stops)} durak, {len(landmarks)} / {len(curated.get(cid, []))} mekân")
        # mekânın OpenStreetMap noktasına kayması (elle verilen konumdan)
        given = {name: city.meters(city.gp(lon, lat)) for name, _kind, lat, lon, _fame in curated.get(cid, [])}
        for name, _kind, x, z, _fame in landmarks:
            gx, gz = given[name]
            shift = math.hypot(x - gx, z - gz)
            if shift > 1:
                print(f"  {name}: OSM noktasına {shift:.0f} m kaydı")


if __name__ == "__main__":
    main()
