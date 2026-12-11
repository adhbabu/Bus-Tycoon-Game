"""
Roblox sürümünün bölge (şehirlerarası) haritaları: ilk rebirth'ten sonra oyuncunun haritası sokak ölçeğindeki şehirden
şehirlerin durak olduğu, otobüslerin otoyollarda gittiği bir bölge haritasına "genişler"; her yeni rebirth aynı büyük
haritaya bir bölge daha ekler. Bütün bölgeler TEK dünya izdüşümünü kullanır: her bölge dünya haritasının gerçek yerindeki
bir kırpıntısıdır, Avrupa ile Doğu Avrupa ve Çin ile Japonya yan yana çizildiğinde dikişsiz birleşir.

Veri roblox/tools/build_region_data.py ile Natural Earth 1:10m verisinden (kamu malı) üretilir; biçim o dosyanın başında.

İzdüşüm (bütün bölgeler, değişirse bütün bölge verisi yeniden üretilmeli):
  küresel Mercator, x = S · rad(boylam − LON0), z = −S · (ln tan(π/4 + enlem/2) − ln tan(π/4 + LAT0/2)), S = 8000
  X doğu, Z güney (kuzey −Z), şehir haritalarıyla aynı yön. 1 stud ≈ 0,80 km · cos(enlem): 45°'de ~0,56 km, Tokyo'da
  ~0,65 km, Berlin'de ~0,49 km. Dünya kökeni (0, 0) = 10°D, 45°K (Alpler). Beş bölge x −18 970 … +19 020, z −3 830 …
  +4 520 arasında: Roblox'un ±25 000 stud'luk rahat bölgesinin içinde; ileride Hindistan, Avustralya, Güney Amerika da sığar.

Ölçek seçimi: tek ölçekle her bölge 4000–7000 stud olamaz, çünkü bölgeler gerçekte çok farklı büyüklükte (Japonya ~1 500 km,
ABD ~4 600 km genişlikte). S = 8000 orta boy bölgeleri (Avrupa, Doğu Avrupa, Çin) ~5000–5500 stud'a getirir; Kuzey Amerika
~8 300 stud genişliğe çıkar (bütçe 1260 sütunun içinde), Japonya ~2 500 × 2 700 stud'da kalır. Bölgeye özel ölçek dikişleri
bozacağı için seçilmedi.
"""
from collections import namedtuple

# ---- dünya izdüşümü (bütün bölgeler)
STUDS_PER_RADIAN = 8000.0
LON0 = 10.0
LAT0 = 45.0
CELL = 8  # arazi ızgarası hücresi (stud); hücre köşeleri dünya genelinde 8'in katlarında: bölgelerin ızgaraları çakışır

# Bölge: kimlik, Luau modül adı, Türkçe / İngilizce ad, sıra (1'den), kırpma kutusu (batı, güney, doğu, kuzey; derece),
# tamamı bölgeye ait ülkeler (Natural Earth ADM0_A3), kısmen ait ülkeler için il/eyalet listesi (ADM0_A3 → ISO 3166-2),
# mutlaka seçilecek şehirler (Natural Earth NAME ya da NAME_EN; aynı adlı iki şehirde "ad@boylam"), dışarıda kalacaklar,
# hedef şehir sayısı, kendiliğinden seçilen şehirler arası en az uzaklık (km).
Region = namedtuple("Region", "rid module name_tr name_en order clip countries admin1 must exclude count spacing_km")

REGIONS = [
    Region(
        "europe", "Europe", "Avrupa", "Europe", 1,
        (-11.0, 35.95, 20.0, 61.0),
        ["PRT", "ESP", "AND", "GIB", "FRA", "MCO", "GBR", "IRL", "IMN", "JEY", "GGY", "BEL", "NLD", "LUX", "DEU", "DNK",
         "CHE", "LIE", "AUT", "ITA", "SMR", "VAT", "NOR", "SWE"],
        {},
        ["London", "Paris", "Berlin", "Rome", "Madrid", "Barcelona", "Lisbon", "Amsterdam", "Brussels", "Vienna",
         "Munich", "Milan", "Hamburg", "Copenhagen", "Stockholm", "Oslo", "Dublin", "Zürich", "Venice", "Florence",
         "Naples", "Edinburgh", "Manchester", "Frankfurt", "Lyon", "Marseille"],
        ["Southend-on-Sea", "Salerno", "Mannheim", "Duisburg", "Essen", "Wuppertal"],
        40, 85,
    ),
    Region(
        "eastern_europe", "EasternEurope", "Doğu Avrupa", "Eastern Europe", 2,
        (12.0, 34.7, 32.5, 60.0),
        ["POL", "CZE", "SVK", "HUN", "ROU", "BGR", "LTU", "LVA", "EST", "SVN", "HRV", "BIH", "SRB", "KOS", "MNE",
         "ALB", "MKD", "GRC", "MDA"],
        {
            # Batı Ukrayna + Kiev ve Odessa (Moldova ile Romanya'nın komşusu)
            "UKR": ["UA-07", "UA-56", "UA-18", "UA-30", "UA-32", "UA-46", "UA-61", "UA-68", "UA-05", "UA-21", "UA-26",
                    "UA-77", "UA-51"],
            # Doğu Trakya: oyunun ilk şehri İstanbul bölge haritasında da var (Asya yakası İstanbul ilinin sınırına kadar)
            "TUR": ["TR-22", "TR-39", "TR-59", "TR-34"],
        },
        ["Istanbul", "Athens", "Warsaw", "Budapest", "Bucharest", "Prague", "Sofia", "Belgrade", "Kyiv", "Zagreb",
         "Ljubljana", "Bratislava", "Vilnius", "Riga", "Tallinn", "Kraków", "Thessaloniki", "Sarajevo", "Skopje",
         "Tirana", "Podgorica", "Chișinău", "Lviv", "Odessa", "Pristina", "Split", "Dubrovnik"],
        ["Bytom", "Gliwice", "Piraeus"],
        38, 85,
    ),
    Region(
        "china", "China", "Çin", "China", 3,
        (102.0, 18.0, 131.5, 47.5),
        ["CHN", "HKG", "MAC"],
        {},
        ["Shanghai", "Beijing", "Guangzhou", "Shenzhen", "Hong Kong", "Chongqing", "Chengdu", "Xi'an", "Wuhan",
         "Hangzhou", "Nanjing", "Tianjin", "Harbin", "Qingdao", "Xiamen", "Kunming", "Shenyang", "Dalian", "Changsha",
         "Zhengzhou", "Suzhou@120.6", "Guilin", "Haikou", "Lanzhou"],
        ["Hechi", "Jinxi", "Dongguan", "Zibo", "Xiangtan", "Shuyang", "Suzhou@117.0"],
        36, 130,
    ),
    Region(
        "japan", "Japan", "Japonya", "Japan", 4,
        (128.4, 30.9, 146.0, 45.6),
        ["JPN"],
        {},
        ["Tokyo", "Yokohama", "Osaka", "Kyoto", "Kōbe", "Nagoya", "Sapporo", "Fukuoka", "Hiroshima", "Sendai",
         "Kanazawa", "Nagasaki", "Kagoshima", "Niigata", "Hakodate"],
        ["Kawasaki", "Hachiōji", "Ōtsu"],
        30, 45,
    ),
    Region(
        "america", "America", "Kuzey Amerika", "North America", 5,
        (-125.5, 24.4, -66.6, 54.0),
        ["USA"],
        {"CAN": ["CA-BC", "CA-AB", "CA-SK", "CA-MB", "CA-ON", "CA-QC"]},
        ["New York", "Los Angeles", "Chicago", "Toronto", "Montréal", "Vancouver", "San Francisco", "Washington",
         "Boston", "Philadelphia", "Miami", "Seattle", "Las Vegas", "Houston", "Dallas", "Atlanta", "Detroit", "Denver",
         "Phoenix", "San Diego", "New Orleans", "Orlando", "Nashville", "Ottawa", "Calgary"],
        ["Irvine", "Long Beach", "San Bernardino", "Oakland", "Fort Lauderdale", "Mesa", "Ft.  Worth", "Fort Worth",
         "West Palm Beach", "St. Petersburg", "Virginia Beach", "Norfolk", "Bridgeport", "New Haven"],
        40, 140,
    ),
]

BY_ID = {region.rid: region for region in REGIONS}

# Natural Earth 1:10m yol verisinde olmayan geçişler: (bölge, ad, (boylam, enlem) …, sınıf). Uçlar en yakın yola bağlanır.
CROSSINGS = [
    ("europe", "Manş Tüneli (Folkestone–Calais)", [(1.137, 51.094), (1.812, 50.935)], "motorway"),
    ("europe", "Öresund Köprüsü (Kopenhag–Malmö)", [(12.650, 55.620), (12.930, 55.570)], "motorway"),
    ("china", "Qiongzhou Boğazı feribotu (Hai'an–Haikou)", [(110.20, 20.27), (110.28, 20.06)], "ferry"),
]

# Bölgeler arası bağlantılar (gerçek hatlar; Natural Earth'te yok): kırık çizgi ve geçit noktasının sırası. Geçit noktası iki
# bölgenin ortak düğümüdür: ilk parça birinci bölgeye, kalan ikinciye düşer.
LINKS = [
    ("china", "japan", "Şanghay–Fukuoka feribotu",
     [(121.50, 31.39), (122.30, 31.40), (125.50, 32.20), (128.60, 33.45), (129.50, 33.55), (130.20, 33.66),
      (130.40, 33.61)], 3, "ferry"),
]

# Natural Earth adlarının düzeltmesi: (ADM0_A3, NAME) → Türkçe / İngilizce ad
NAME_TR = {
    ("USA", "Washington,  D.C."): "Washington",
    ("USA", "St. Petersburg"): "St. Petersburg",
    ("CHN", "Tianjin"): "Tianjin",
    ("CHN", "Suzhou"): "Suzhou",
    ("CHN", "Xian"): "Şian",
    ("UKR", "Kyiv"): "Kiev",
    ("UKR", "Odessa"): "Odessa",
    ("ROU", "Constanța"): "Köstence",
    ("ROU", "Iași"): "Yaş",
    ("ROU", "Timișoara"): "Temeşvar",
    ("GRC", "Athens"): "Atina",
    ("HRV", "Dubrovnik"): "Dubrovnik",
    ("JPN", "Kōbe"): "Kobe",
    ("JPN", "Nagasaki"): "Nagasaki",
}
NAME_EN = {
    ("USA", "Washington,  D.C."): "Washington, D.C.",
    ("USA", "New York"): "New York",
    ("CHN", "Jilin"): "Jilin",
    ("UKR", "Odessa"): "Odesa",
    ("UKR", "Kyiv"): "Kyiv",
}
COUNTRY_TR = {"CHN": "Çin", "USA": "ABD", "TWN": "Tayvan", "CYP": "Kıbrıs", "PRK": "Kuzey Kore", "KOR": "Güney Kore",
              "GBR": "Birleşik Krallık", "MKD": "Kuzey Makedonya", "BIH": "Bosna-Hersek", "CZE": "Çekya"}
COUNTRY_EN = {"CHN": "China", "USA": "United States", "TWN": "Taiwan", "KOR": "South Korea", "PRK": "North Korea",
              "GBR": "United Kingdom", "CZE": "Czechia", "BIH": "Bosnia and Herzegovina"}
