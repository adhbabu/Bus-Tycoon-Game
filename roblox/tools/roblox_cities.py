"""
Roblox sürümünün şehir listesi (yalnız Roblox; Unity oyununun listesi Tools/build_city.py'deki CITIES'tir ve
değişmez). Türkiye'nin on şehri (İstanbul, Ankara, İzmir, Antalya, Bursa, Konya, Adana, Gaziantep, Kayseri, Samsun)
Unity oyununun haritasından (Assets/StreamingAssets/Cities/<kimlik>/city.bytes) okunur; adları ve sınırları
Tools/build_city.py'deki CITIES'ten gelir, duraklar ve ünlü mekânlar (Tools/city_landmarks.json) Unity oyunundakilerle
aynıdır. Avrupa şehirlerinin city.bytes dosyası roblox/tools/build_world_city.py ile git'e girmeyen önbelleğe
(Tools/.cache/roblox-cities/<kimlik>/) üretilir.

Bütçe (oyunun parça bütçeleri İstanbul ölçeğine göre): ızgara en çok 1260 × 700 hücre (1 stud = 8 m, hücre 4 stud:
~40 km × 22 km), en çok 13 665 düğüm ve 17 455 kenar, en çok 2 yol + 3 arazi + 4 bina modülü, 60–110 durak, 16 garaj.
Kalabalık şehirlerde (Paris, Londra) kutu tarihî merkezin çevresinde daha dar tutulur. Unity şehirlerinin kutusu
Unity oyunununkidir; Bursa, Konya, Adana, Gaziantep, Kayseri ve Samsun'da Unity oyununun durak sayısı 60'ın altındadır
(40–59) ve öyle kalır.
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

_UNITY = {spec[0]: spec for spec in bc.CITIES}  # kimlik → (kimlik, ad, sınırlar), Unity oyununun listesi


def _unity(cid, module):
    return RobloxCity(*_UNITY[cid], module=module, unity=True)


CITIES = [
    _unity("istanbul", "Istanbul"),
    _unity("ankara", "Ankara"),
    _unity("izmir", "Izmir"),
    _unity("antalya", "Antalya"),
    _unity("bursa", "Bursa"),
    _unity("konya", "Konya"),
    _unity("adana", "Adana"),
    _unity("gaziantep", "Gaziantep"),
    _unity("kayseri", "Kayseri"),
    _unity("samsun", "Samsun"),
    # Mitte ortada; batıda Spandau kalesi ve Olympiastadion, doğuda Köpenick (~25,7 × 15,6 km; bina verisi sınırda)
    RobloxCity("berlin", "Berlin", (13.20, 52.445, 13.58, 52.585), "Berlin", False),
    # Paris surlarının içi ve yakın banliyö: batıda La Défense, kuzeyde Stade de France, doğuda Vincennes (~19 × 15 km)
    RobloxCity("paris", "Paris", (2.20, 48.80, 2.46, 48.935), "Paris", False),
    # Westminster ve City ortada: kuzeybatıda Wembley, güneydoğuda Greenwich (~21,5 × 13,9 km)
    RobloxCity("london", "Londra", (-0.29, 51.445, 0.02, 51.57), "London", False),
    # Tarihî merkez ve Vatikan ortada, kuzeyde Stadio Olimpico, güneyde EUR (~28 × 20 km)
    RobloxCity("rome", "Roma", (12.32, 41.81, 12.66, 41.99), "Rome", False),
]

# Unity şehirlerinin durak adlarında Roblox'a geçerken düzeltilenler (Unity verisi değişmez; İstanbul'da düzeltme yok).
# None: durak atılır. Kaynak OpenStreetMap'in yer adları: "Mahallesi" eki atıldığı için tek başına sıfat ya da genel
# ad kalanlar resmî mahalle adıyla yazılır; şirket adı taşıyan ve name:tr etiketi yanlış olanlar düzeltilir.
STOP_NAMES = {
    "izmir": {
        "Mavişehir (Didim)": "Mavişehir",  # name:tr Didim'deki Mavişehir'in; nokta Karşıyaka'da (name: Mavişehir)
        "Org.Nafiz Gürman": "Orgeneral Nafiz Gürman",
        "Merkez": "Merkez Mahallesi",
    },
    "konya": {"Dere Mah.": "Dere Mahallesi"},
    "adana": {
        "P.T.T": None,  # kurum (şirket) adı
        "Yeni": "Yenimahalle",  # name: Yenimahalle, name:tr yanlışlıkla "Yeni"
    },
    "kayseri": {"Yıldırım Beyazit": "Yıldırım Beyazıt", "Yeni": "Yeni Mahalle", "Yukarı": "Yukarı Mahalle"},
    "samsun": {"Yukarı": "Yukarı Mahalle", "Okul": "Okul Mahallesi"},
}

# Köprü yan sınaması (build_city_data.py): kenarın ortası suda ve yola dik iki yanı da suda ise köprü. Kıyıya ya da
# kanala paralel uzanan yollar (Adana'nın sulama kanalları boyunca 270'i aşkın kenar; Bursa'da sahte bir asma köprü)
# böylece köprü sayılmaz. İstanbul ve Avrupa şehirlerinin verisi değişmesin diye onlarda yalnız orta nokta sınanır.
BRIDGE_SIDE_CHECK = {"ankara", "izmir", "antalya", "bursa", "konya", "adana", "gaziantep", "kayseri", "samsun"}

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
