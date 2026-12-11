#!/usr/bin/env python3
"""
Roblox sürümünün Avrupa ve dünya şehirleri (roblox/tools/roblox_cities.py) için city.bytes üretir. Unity oyununun
şehir kurucusu Tools/build_city.py modül olarak kullanılır; Unity oyununa ve onun şehir listesine dokunulmaz:
  - çıktı klasörü (build_city.OUT) Tools/.cache/roblox-cities/<kimlik>/ olur (git'e girmez),
  - ünlü mekânlar Tools/city_landmarks.json yerine roblox/tools/europe_landmarks.json ve world_landmarks.json'dan
    okunur ve yalnız mekân türündeki OpenStreetMap noktalarına oturtulur (Avrupa'da durak, istasyon, taksi durağı çoğu
    kez simgenin adını taşır); dünya şehirlerinde noktanın İngilizce ve Latin harfli adları da denenir (Tokyo, Dubai),
  - durak adları tek biçime getirilir: Paris'in belediye bölgeleri OSM'de karışık adlıdır ("15. arrondissement",
    "Paris'in 7. bölgesi", "Paris 5. bölge"); hepsi "15e arrondissement" olur, "Centre-Ville", "Église" gibi genel adlar atılır,
  - elle seçilmiş duraklar (europe_landmarks.json ve world_landmarks.json "_duraklar"): OSM'de yer adı noktası seyrek
    olan tarihî merkezlere ya da kendiliğinden seçimde kalan ünlü semtlere gerçek adlı duraklar eklenir; yanındaki
    (CURATED_CLEAR m) kendiliğinden durak atılır,
  - dünya şehirlerinde durak adı yerel yazımla (New York, Rio de Janeiro) ya da Latin harfli adla (Tokyo, Dubai)
    yazılır (bkz. STOP_NAMES); Tokyo'nun numaralı blokları ("Ginza 1", "Ariake 4-chome") ve yön adları atılır,
  - harita resmi (map.jpg) çizilmez: Roblox verisi yalnız city.bytes'ı ve vektör döşemelerini okur.
Döşemeler Tools/.cache/tiles önbelleğine iner (tiles.openfreemap.org; veri © OpenStreetMap katkıcıları, ODbL).

Sonra Luau verisi: python3 roblox/tools/build_city_data.py --city <kimlik>

Kullanım: python3 roblox/tools/build_world_city.py [--fetch-only] [kimlik ...]   (boşsa bütün Avrupa ve dünya şehirleri)
"""
import argparse
import builtins
import io
import json
import math
import os
import re
import unicodedata

import roblox_cities as rc

bc = rc.bc

LANDMARK_FILES = [os.path.join(rc.HERE, "europe_landmarks.json"), os.path.join(rc.HERE, "world_landmarks.json")]
UNITY_LANDMARKS = os.path.abspath(os.path.join(bc.REPO, "Tools", "city_landmarks.json"))


def curated_landmarks():
    """Roblox'un elle seçilmiş mekânları: şehir kimliği → [ad, tür, enlem, boylam, ün] (Avrupa + dünya); "_duraklar":
    şehir kimliği → [ad, enlem, boylam, ağırlık] (iki dosyanınki birleşir)."""
    merged, stops = {}, {}
    for path in LANDMARK_FILES:
        data = json.load(builtins.open(path, encoding="utf-8"))
        stops.update(data.pop("_duraklar", {}))
        merged.update(data)
    merged["_duraklar"] = stops
    return merged


def _open(path, *args, **kwargs):
    """build_city.build_landmarks'ın açtığı Unity mekân listesini Roblox'un listelerine çevirir."""
    if isinstance(path, str) and os.path.abspath(path) == UNITY_LANDMARKS:
        return io.StringIO(json.dumps(curated_landmarks(), ensure_ascii=False))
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

# Dünya şehirlerinde durak adının alındığı OSM alanları (sırayla ilk dolu olan). OSM'nin name:tr alanı bu şehirlerde
# çoğu kez Vikipedi başlığıdır ("Akasaka (Tokyo)", "Ipanema District", "Bedford–Stuyvesant, Brooklyn"), doğal bir Türkçe
# karşılık değildir; kullanılmaz. Tokyo ve Dubai'nin yerel adı Latin harfli değildir: İngilizce / Latin harfli ad alınır.
STOP_NAMES = {
    "new_york": ("name",),
    "tokyo": ("name:en", "name:latin"),
    "dubai": ("name:en", "name:latin"),
    "rio_de_janeiro": ("name",),
}
# Tokyo'nun numaralı blokları semtin adına indirilir ("Ueno 7", "Yotsuya 3-chome" → "Ueno", "Yotsuya"); aynı ad bir kez
# durak olur (build_city.build_stops). Dubai'nin numaralı mahalleleri ("Al Barsha 1", "Jumeirah 2") resmî adlardır, kalır.
NUMBER_SUFFIX = {"tokyo": re.compile(r"\s+\d+(?:-chome)?$", re.IGNORECASE)}
# Semt anlamı taşımayan yön/merkez adları (Tokyo'da "Higashi" doğu, "Chuo" merkez demek)
GENERIC_WORLD_STOP_NAMES = {"Chuo", "Downtown", "Higashi", "Honcho", "Honmachi", "Kita", "Midori", "Minami", "Nishi", "Sakura"}
# Herkesin bildiği semtler önce durak olur (yoksa daha düşük sıralı komşu bir mahalle onların yerini alabilir)
FAMOUS_STOPS = {
    "new_york": ["Financial District", "Tribeca", "Chinatown", "SoHo", "Greenwich Village", "East Village", "Chelsea",
                 "Midtown", "Hell's Kitchen", "Upper West Side", "Upper East Side", "Harlem", "Dumbo", "Brooklyn Heights",
                 "Williamsburg", "Long Island City", "Astoria", "Hoboken", "Downtown Jersey City", "Lower East Side",
                 "Flatiron District", "Murray Hill", "Park Slope", "Greenpoint", "Washington Heights"],
    "tokyo": ["Shinjuku", "Shibuya", "Ginza", "Asakusa", "Akihabara", "Roppongi", "Ueno", "Ikebukuro", "Marunouchi",
              "Nihonbashi", "Ebisu", "Jingumae", "Akasaka", "Daiba", "Shinbashi", "Tsukiji", "Yanaka", "Oshiage", "Toyosu",
              "Hamamatsucho", "Takanawa", "Iidabashi", "Kasumigaseki", "Otemachi", "Gotanda", "Yotsuya", "Nishi-Shinjuku"],
    "dubai": ["Dubai Marina", "Downtown Dubai", "Business Bay", "Deira", "Bur Dubai", "Jumeirah", "Al Barsha", "Al Karama",
              "Al Satwa", "Palm Jumeirah", "Umm Suqeim", "Al Quoz", "Al Rigga", "Port Saeed", "Al Garhoud", "Al Jaddaf"],
    "rio_de_janeiro": ["Centro", "Copacabana", "Ipanema", "Leblon", "Botafogo", "Flamengo", "Lapa", "Santa Teresa", "Urca",
                       "Lagoa", "Gávea", "Tijuca", "Maracanã", "Glória", "Catete", "Laranjeiras", "Leme", "Jardim Botânico",
                       "São Cristóvão", "Gamboa", "Saúde", "Humaitá", "Cosme Velho", "Vila Isabel", "Rocinha", "Vidigal"],
}
# OSM'deki resmî ad yerine bilinen adı (Dubai'de "Burj Khalifa" mahallesi ile aynı adlı kule karışmasın)
RENAMED_STOPS = {"dubai": {"Burj Khalifa": "Downtown Dubai", "Nakhlat Jumeira": "Palm Jumeirah", "MBR- Al Merkad": "Al Merkad",
                           "Za’abeel 1": "Zabeel 1", "Za'abeel 2": "Zabeel 2", "Al Thanyah First": "Al Thanyah 1",
                           "Al Quoz Industrial Area": "Al Quoz Industrial", "Ras Al Khor Industrial Area": "Ras Al Khor Industrial",
                           "Ras Al Khor Ind 2": "Ras Al Khor Industrial 2"},
                 "tokyo": {"Yamagibashi": "Yanagibashi",  # OSM'deki yazım hatası
                           "Ichigayata-machi": "Ichigaya-Tamachi"}}  # OSM'nin Latin harfli adı bitişik yazılmış
# Durak olmayan yerler: marka adı taşıyanlar (Jersey City'deki eski fabrika alanı, Queens'teki piyano fabrikası semti,
# Dubai'de emlak projelerinin adları, Rio'da futbol kulübünün adını taşıyan mahalle ve bir teknoloji parkı), yolu
# olmayan adalar (Governors Island'daki park; durak altından geçen tünele oturur), sadeleşmiş yol ağından kilometrelerce
# uzakta kalan iç kesim siteleri (Dubai), semt adı olmayan planlama bölgeleri (Niterói), emlak projesi adları ("The
# Island District") ve yol ağına komşusuyla aynı noktadan bağlanan yerler (Dubai'de Umm Al Sheif, Umm Suqeim 3'ün 60 m yanı)
DROPPED_STOPS = {
    "new_york": {"Colgate Center", "Steinway", "Nolan Park"},
    "dubai": {"The Island District", "Umm Al Sheif", "Falcon City of Wonders", "Fairways 1", "Fairways 2", "Hills Grove", "JLT cluster Q", "Living Legends", "Majan",
              "Maple 1", "Maple 2", "Maple 3", "Sidra 1", "Sidra 2", "Sidra 3", "Wadi Al Safa", "Hills View"},
    # Gragoatá (Niterói) ve Morro do Pau-Ferro: yol ağıyla kuş uçuşunun dört katından uzak (körfez, Tijuca dağları);
    # Salsa e Merengue: bir televizyon dizisinin adını taşıyan yerleşim
    "rio_de_janeiro": {"Parque Tecnológico da UFRJ", "Região Praias da Baía", "Vasco da Gama", "Gragoatá", "Morro do Pau-Ferro",
                       "Salsa e Merengue"},
}
PARENTHESES = re.compile(r"\s*\([^)]*\)")
EDGE_MARGIN = 600  # build_city.build_stops: kenara bu kadar yakın yer durak olmaz (metre)
MAX_PULL = 1500  # ünlü semtin noktası en çok bu kadar içeri çekilir (metre)


def fold(text):
    """Uzun ünlü işaretleri atılır (Tokyo: "Hongō" → "Hongo"; İngilizcedeki yaygın yazım)."""
    return unicodedata.normalize("NFC", "".join(ch for ch in unicodedata.normalize("NFD", text) if not unicodedata.combining(ch)))


def latin(text):
    return all(ord(ch) < 0x250 or ch in "’‘" for ch in text)


def landmark_layers(layers, cid=None):
    """build_city.build_landmarks'a giden katmanlar: durak, istasyon, taksi, bilgi panosu gibi aynı adlı noktalar atılır.
    Dünya şehirlerinde her nokta İngilizce, Latin harfli ve işaretsiz adlarıyla da eklenir (elle verilen ad hangisiyse)."""
    poi = []
    for kind, parts, props in layers.get("poi", []):
        if not (props.get("class") in LANDMARK_POI_CLASSES or props.get("subclass") in LANDMARK_POI_SUBCLASSES):
            continue
        if props.get("subclass") == "viewpoint":
            continue
        poi.append((kind, parts, props))
        if cid in STOP_NAMES:
            aliases = {props.get(key) for key in ("name", "name:en", "name:latin") if props.get(key)}
            aliases |= {fold(alias) for alias in aliases}
            for alias in sorted(aliases):
                poi.append((kind, parts, dict(props, name=alias, **{"name:tr": alias})))
    return dict(layers, poi=poi)


def world_stop_name(cid, props):
    """Dünya şehrinde durağın adı; uygun ad yoksa None."""
    name = next((props.get(key) for key in STOP_NAMES[cid] if props.get(key)), None)
    if not name:
        return None
    name = PARENTHESES.sub("", name).strip()
    if cid == "tokyo":
        name = fold(name)
    if cid in NUMBER_SUFFIX:
        name = NUMBER_SUFFIX[cid].sub("", name)
    name = RENAMED_STOPS.get(cid, {}).get(name, name)
    if (cid == "tokyo" and re.search(r"\d", name)) or not latin(name) or name in GENERIC_STOP_NAMES or name in GENERIC_WORLD_STOP_NAMES:
        return None
    return name


def pull_inside(city, point):
    """Ünlü semtin etiket noktası haritanın kenar payında (build_city.build_stops: 600 m) kalıyorsa semt içinde biraz
    içeri çekilir (Dubai'de Deira'nın noktası kuzey kenarın hemen dışında). Çok uzaktaysa None."""
    x, z = city.meters(point)
    x0, z0, x1, z1 = city.bounds_m()
    inset = EDGE_MARGIN + 50
    px, pz = min(max(x, x0 + inset), x1 - inset), min(max(z, z0 + inset), z1 - inset)
    if math.hypot(px - x, pz - z) > MAX_PULL:
        return None
    return px / city.m_per_px + city.cx, -pz / city.m_per_px + city.cy


def world_stop_layers(layers, cid):
    """Dünya şehrinin yer adları: ad seçilir, ünlü mekânla aynı adlı yerler atılır ("Ueno Park" semti ile parkı),
    ünlü semtler (FAMOUS_STOPS) listedeki sırayla öne alınır. Kasabalar (New Jersey'deki komşu belediyeler) semtlerle
    aynı sırada yarışır: şehrin kendi semtlerinden önce ve daha kalabalık durak olmasınlar."""
    city = bc.City(*rc.spec(cid))
    landmarks = {row[0] for row in curated_landmarks().get(cid, [])}
    famous = {name: index for index, name in enumerate(FAMOUS_STOPS.get(cid, []))}
    places = []
    for kind, parts, props in layers.get("place", []):
        name = world_stop_name(cid, props)
        if not name or name in landmarks or name in DROPPED_STOPS.get(cid, ()):
            continue
        props = dict(props, name=name, **{"name:tr": name})
        if props.get("class") == "town":
            props["class"] = "suburb"
        if name in famous and props.get("class") in ("suburb", "quarter", "neighbourhood"):
            props.update({"class": "suburb", "rank": famous[name]})
            if kind == "Point":
                inside = pull_inside(city, parts[0])
                parts = [inside] if inside else parts
        places.append((kind, parts, props))
    return dict(layers, place=places)


def stop_layers(layers, cid=None):
    """build_city.build_stops'a giden yer adları (bkz. üstteki açıklama)."""
    if cid in STOP_NAMES:
        return world_stop_layers(layers, cid)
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
    world = [city.cid for city in rc.CITIES if not city.unity]
    wanted = args.cities or world
    for cid in wanted:
        if cid not in world:
            raise SystemExit(f"{cid}: Roblox'a özel şehir değil (İstanbul'un verisi Unity oyunundan gelir)")
    curated = curated_landmarks()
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
        stops = bc.build_stops(city, stop_layers(layers, cid), nodes)
        stops = curated_stops(city, curated["_duraklar"].get(cid, []), stops, nodes)
        landmarks = bc.build_landmarks(city, landmark_layers(layers, cid))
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
