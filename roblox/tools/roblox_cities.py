"""
Roblox sürümünün şehir listesi (yalnız Roblox; Unity oyununun listesi Tools/build_city.py'deki CITIES'tir ve
değişmez). İstanbul'un verisi Unity oyununun haritasından (Assets/StreamingAssets/Cities/istanbul/city.bytes) okunur;
Avrupa ve dünya şehirlerinin city.bytes dosyası roblox/tools/build_world_city.py ile git'e girmeyen önbelleğe
(Tools/.cache/roblox-cities/<kimlik>/) üretilir.

Bütçe (oyunun parça bütçeleri İstanbul ölçeğine göre): ızgara en çok 1260 × 700 hücre (1 stud = 8 m, hücre 4 stud:
~40 km × 22 km), en çok 13 665 düğüm ve 17 455 kenar, en çok 2 yol + 3 arazi + 4 bina modülü, 60–110 durak, 16 garaj.
Kalabalık şehirlerde (Paris, Londra) kutu tarihî merkezin çevresinde daha dar tutulur. Dubai'de sınır satır sayısıdır
(Dubai Marina'dan Deira'ya ~22 km), Rio de Janeiro'da durak sayısı (dağ, orman ve körfez geniş yer kaplar).
"""
import os
import sys
from collections import namedtuple

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, "Tools"))
import build_city as bc  # noqa: E402

UNITY_CITIES = os.path.join(REPO, "Assets", "StreamingAssets", "Cities")
CACHE = os.path.join(REPO, "Tools", ".cache", "roblox-cities")  # git'e girmez (.gitignore: Tools/.cache/)

# kimlik, görünen ad (oyunun kaynak dili Türkçe), sınırlar (batı, güney, doğu, kuzey), Luau modülü, city.bytes kaynağı
RobloxCity = namedtuple("RobloxCity", "cid name bbox module unity")

_ISTANBUL = next(spec for spec in bc.CITIES if spec[0] == "istanbul")

CITIES = [
    RobloxCity(*_ISTANBUL, module="Istanbul", unity=True),
    # Mitte ortada; batıda Spandau kalesi ve Olympiastadion, doğuda Köpenick (~25,7 × 15,6 km; bina verisi sınırda)
    RobloxCity("berlin", "Berlin", (13.20, 52.445, 13.58, 52.585), "Berlin", False),
    # Paris surlarının içi ve yakın banliyö: batıda La Défense, kuzeyde Stade de France, doğuda Vincennes (~19 × 15 km)
    RobloxCity("paris", "Paris", (2.20, 48.80, 2.46, 48.935), "Paris", False),
    # Westminster ve City ortada: kuzeybatıda Wembley, güneydoğuda Greenwich (~21,5 × 13,9 km)
    RobloxCity("london", "Londra", (-0.29, 51.445, 0.02, 51.57), "London", False),
    # Tarihî merkez ve Vatikan ortada, kuzeyde Stadio Olimpico, güneyde EUR (~28 × 20 km)
    RobloxCity("rome", "Roma", (12.32, 41.81, 12.66, 41.99), "Rome", False),
    # Dünya şehirleri (mekânlar roblox/tools/world_landmarks.json)
    # Manhattan (Washington Heights'a dek), Jersey City, Hoboken, Brooklyn ve Queens'in kıyısı, Bronx'ta Yankee Stadium
    # (~16 × 21,2 km)
    RobloxCity("new_york", "New York", (-74.07, 40.655, -73.88, 40.845), "NewYork", False),
    # Merkez semtler: Ikebukuro'dan Shinagawa ve Odaiba'ya, Shinjuku'dan Skytree'ye (~14 × 14,5 km; bina çok yoğun)
    RobloxCity("tokyo", "Tokyo", (139.67, 35.615, 139.825, 35.745), "Tokyo", False),
    # Kıyı şeridi: güneybatıda Dubai Marina ve Palm Jumeirah, kuzeydoğuda Deira ve Garhoud (~26,2 × 22,3 km)
    RobloxCity("dubai", "Dubai", (55.11, 25.072, 55.37, 25.272), "Dubai", False),
    # Centro'dan Copacabana, Ipanema ve Lagoa'ya; batıda Maracanã ve Méier, doğuda köprüyle Niterói (~23,6 × 16,7 km)
    RobloxCity("rio_de_janeiro", "Rio de Janeiro", (-43.32, -23.0, -43.09, -22.85), "RioDeJaneiro", False),
]

BY_ID = {city.cid: city for city in CITIES}
MODULE = {city.cid: city.module for city in CITIES}


def get(cid):
    return BY_ID[cid]


def spec(cid):
    """build_city.City(*spec) için (kimlik, ad, sınırlar)."""
    city = BY_ID[cid]
    return city.cid, city.name, city.bbox


def source_dir(cid):
    """city.bytes dosyasının klasörü: İstanbul Unity oyunundan, ötekiler önbellekten."""
    return os.path.join(UNITY_CITIES if BY_ID[cid].unity else CACHE, cid)
