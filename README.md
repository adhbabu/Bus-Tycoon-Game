# 🚌 Bus Tycoon — Otobüs İşletmeciliği Strateji Oyunu (Unity)

Otobüsü sürmediğiniz, **tamamen şirketi yönettiğiniz** 3D bir tycoon oyunu. Gerçek harita üzerinde
81 il + 12 komşu ülke şehri (Avrupa Paketi ile 31 ülke daha, toplam 221 şehir) arasında hat açar, bilet fiyatını
talep esnekliğine göre ayarlar, eski bir minibüsle başlayıp VIP ve çift katlı otobüslere kadar filonuzu büyütürsünüz.

## ▶ Hemen oyna (tarayıcıda)

**https://adhbabu.github.io/Bus-Tycoon-Game/oyna/** — bilgisayarda ve telefonun tarayıcısında, kurulum gerekmez.
(Site, "Web sitesi ve web oyunu" iş akışıyla yayınlanır; bkz. [store/BULUT-DERLEME.md](store/BULUT-DERLEME.md).)

## ▶ Unity'de açmak için (3 adım)

1. **Unity Hub**'ı kurun ve bu depoyu bilgisayarınıza indirin (GitHub ▸ **Code ▸ Download ZIP** ya da `git clone`).
2. Unity Hub → **Add ▸ Add project from disk** → depo klasörünü seçin. Hub, projenin sürümünü
   (**Unity 6.6 — 6000.6.7f1**) kurmayı önerir; kabul edin. Web sürümü için en az 6000.6 gerekir (bkz. docs/04 · 4.15).
   İlk açılışta Unity paketleri indirip scriptleri derler (birkaç dakika).
3. Açılan sahnede **Play ▶** tuşuna basın.

> Kendi projenize eklemek isterseniz yalnızca **`Assets/_Project`** klasörünü projenin `Assets` klasörüne
> kopyalamanız da yeterlidir (Unity 6 veya 2022.3 LTS, Built-in veya URP).

Başka hiçbir şey gerekmez: sahne, prefab, asset bağlama, TextMeshPro kaynakları veya Input System ayarı yok.
Oyun Play'e basınca kendini kodla kurar (`GameBootstrap`): kamera, ışık, gerçek harita dokusu, şehirler,
hatlar, hareket eden otobüsler ve tüm arayüz.

> **Not:** Bu depo Unity editörü olmayan bir ortamda geliştirildi. Kod, Unity API'lerini taklit eden bir test
> katmanıyla derlendi. Arayüz otomatik testlerle ve tam bir oyun akışıyla sınandı (menü → hat açma → fiyat → filo →
> kaydet/yükle → zafer/iflas → çok oyunculu). Her PR bulutta WebGL olarak derlenir; ekran görüntüleriyle denetlenir.
> Yine de gerçek Unity'de ilk açılışta konsolda bir uyarı/hata görürseniz mesajı paylaşın.

## Nasıl oynanır?

| Adım | Ne yapılır |
|---|---|
| **Şirketi kur** | Ana menü → Yeni Oyun → şirket adı → haritadan merkez şehri seçin (İstanbul: kolay başlangıç). 40.000 $ ve 2. el bir minibüsle başlarsınız. |
| **Hat aç** | **Yeni Hat** (N) ile kalkış ve varış şehrine tıklayın ya da bir durağa girip **Buradan hat aç**'a basın. Planlayıcı en kârlı hedefleri de önerir. Teklif kartında mesafe, talep, önerilen bilet ve otobüs sayısı görünür → **HATTI AÇ**. |
| **Durağa gir** | Haritada bir durağa tıklayın: kamera içeri dalar. Hat işlettiğiniz duraklara kafe, simit büfesi, dijital pano gibi geliştirmeler yapın; her biri durakta görünür ve o duraktan geçen hatların talebini artırır. |
| **Fiyatı ayarla** | Hat panelinin **Fiyat** sekmesinde kaydırıcıyı oynatın: kâr eğrisi, yeşil "ideal bölge" ve canlı yolcu/doluluk/kâr tahmini. Çok ucuz → otobüs dolar ama kâr kaçar; çok pahalı → yolcu kaçar. **UYGULA**. |
| **Büyü** | Galeri'den otobüs alın, hatlara atayın. Yolcu taşıdıkça seviye atlarsınız: yeni otobüs modelleri, daha fazla hat ve yeni ülkeler (Bölgeler) açılır. |
| **Kazan** | Görevleri takip edin (sol alt). Kasada **10.000.000 $**'a ulaşınca oyunu kazanırsınız; sonra serbest devam. Kasa 30 gün eksi kalırsa iflas. |

**Kontroller (dokunmatik):** dokun = seç · tek parmakla sürükle = kaydır · iki parmak = yakınlaştır ·
ekrandaki +/- · panelde parmakla kaydır · Android geri tuşu = geri / menü.

**Kontroller (klavye/fare):** Sol tık seç · sürükle / WASD / ok tuşları kaydır · tekerlek / Q-E yakınlaştır · sağ tık iptal ·
Boşluk duraklat · 1/2/3 hız · N yeni hat · R hatlar · F filo · G galeri · K finans · B bölgeler · J görevler ·
L günlük · H yardım · F5 kaydet · Esc geri / menü. Oyun her 7 günde ve çıkışta otomatik kaydeder.

## 📱 Mobil (Android / iOS) ve mağaza yayını

Oyun telefon ve tablette oynanacak şekilde uyarlandı: dokunmatik seçim ve sürükleme, iki parmakla yakınlaştırma,
ekrandaki +/- düğmeleri, telefona özel düzen (alt menü çubuğu, büyük düğmeler), çentik/güvenli alan desteği,
keskin yazılar (ekran yoğunluğuna göre gerçek piksel ölçekleme), Android geri tuşu, yatay ekran ve uygulama
arka plana alınınca otomatik kayıt.

Mağazaya çıkarmak için: **Bus Tycoon ▸ Mağaza** menüsü ayarları uygular ve Android `.aab` / iOS Xcode projesi
derler. İkonlar, Play tanıtım görseli, TR/EN mağaza metinleri ve gizlilik politikası `store/` klasöründe;
hesap açmaktan incelemeye kadar tüm adımlar **[store/YAYIN-REHBERI.md](store/YAYIN-REHBERI.md)** içinde.
Mağaza hesapları (Google Play 25 $ bir kez, Apple 99 $/yıl), imza anahtarı ve yükleme sizin tarafınızdan yapılmalıdır.

**Mac'iniz yoksa:** GitHub Actions iş akışları (`.github/workflows/`) oyunu GitHub'ın sunucularında derler —
Android `.aab`/`.apk` Linux'ta, iOS ise kiralık bir Mac'te imzalanıp doğrudan **TestFlight**'a yüklenir.
Kurulum (bir kerelik sırlar) ve kullanım: **[store/BULUT-DERLEME.md](store/BULUT-DERLEME.md)**.

## İçerik

* **Harita:** Natural Earth 1:10m verisinden Mercator dokusu: gölgeli dağlar, göller, nehirler, il ve ülke sınırları — Lizbon'dan Kafkasya'ya, Sicilya'dan Norveç'e (boylam −11°…47°, enlem 34°…61°). Genel görünüm 4096 px; yakınlaşınca kameranın çevresindeki yüksek çözünürlüklü döşemeler indirilir (`StreamingAssets/MapTiles`). Canlı deniz (dalga, güneş yansıması, kıyı köpüğü), bulut gölgeleri ve ufuk pusu. Harita "tak" diye bitmez: çevresi uzaklaştıkça bulanıklaşarak denize karışır.
* **Karayolları:** Natural Earth otoyol, devlet yolu ve feribot ağı (+ Osmangazi, 1915 Çanakkale ve Öresund köprüleri, Manş Tüneli, İrlanda feribotu); hatlar ve otobüsler bu yolları izler.
* **Her şehrin kendi ikonu:** 221 şehrin her birine nesiyle ünlü olduğunu anlatan bir ikon (İstanbul'a köprü, Rize'ye çay, Van'a kedi, Kapadokya'ya balon…); haritada adının yanında, ipucunda kısa açıklamasıyla.
* **Şehirler = otobüs durakları:** her şehir haritada büyüklüğüne göre küçük durak, otogar, büyük otogar ya da metropol terminali olarak görünür (çatı rengi: merkez, hatlı, kilitli). Tıklayınca durağın içine girilir: kesit görünümlü 3B salon, peronlarda otobüsler, yolcular (popülerliğe göre kalabalık), cadde trafiği, şehrin adı ve ikonu tabelalarda, kalkış panosunda hatlarınız. 16 geliştirme (koltuk, bitki, aydınlatma, simit-çay büfesi, dijital pano, Wi-Fi, gişe, kafe, emanet, taksi, peron çatısı, oyun alanı, hediyelik eşya, VIP salon, süs havuzu, saat kulesi) sahnede belirir ve talebi artırır.
* **Gece-gündüz döngüsü:** güneş doğar ve batar, gece harita kararır, şehirlerin ışıkları yanar, otobüsler farlarını açar (duraklatma menüsünden kapatılabilir).
* **Otobüs modelleri:** her model için 3B model (kaputlu minibüs, midibüs, şehirlerarası, VIP, çift katlı) ve yandan çizim (galeri, filo, planlayıcı); köşedeki mini haritada otobüsler hatlarında hareket eder.
* **93 şehir:** 81 il merkezi (GeoNames koordinatları ve il nüfusları) + Bulgaristan, Yunanistan, Gürcistan, Romanya'dan 12 şehir.
* **5 ülke / bölge:** Türkiye başlangıçta açık; diğerleri seviye + lisans ücretiyle açılır.
* **Avrupa Paketi (DLC, web'de ücretsiz):** Kıta Avrupası + Britanya, 31 ülke, 128 şehir (Londra, Paris, Berlin, Viyana, Roma, Madrid…), her ülkeye kendi ekonomisi (Batı'da bilet de maaş da yüksek), seviye 8–20 arası kilitler, 2 Avrupa otobüsü (Nordstar E12 Elektrik, Alpina Reisestar 50), 3 Avrupa görevi ve çok oyunculuda Avrupa başkentleri. Sahiplik `Runtime/Data/ContentPacks.cs` (`Entitlements`); mağaza içi satın alma eklendiğinde yalnız orası değişir.
* **8 otobüs modeli, 6 segment:** minibüs → midibüs → şehirlerarası → konfor → VIP 2+1 → çift katlı.
* **Ekonomi:** çekim (gravity) talep modeli, yarı-logaritmik fiyat esnekliği, otomatik sefer planı, yakıt/şoför/bakım/otoyol/otogar/ikram/sigorta giderleri, arıza ve yıpranma, itibar döngüsü, pazar araştırması belirsizliği.
* **15 görev** (öğretici zincir + ödüller), zafer ve iflas sonu, kayıt/yükleme.
* **Bakım asistanı:** yıpranan otobüsleri revizyona sokar, arızalananı acil tamirle hattına döndürür; "Hepsini onar ve hatlara gönder" tek tuşla bütün filoyu onarır.
* **Çok oyunculu (web):** ana menüden **Çok Oyunculu → Oda kur**; arkadaşın 5 karakterlik oda kodunu (ya da `oyna/?oda=KOD` bağlantısını) girer. Herkes kendi şirketini kurar, oyun günlerini kurucunun saati belirler; canlı sıralamada hedef kasaya ilk ulaşan kazanır: **Blitz** $1.000.000 (2x hız), **Normal** $10.000.000 (1x). Bağlantı tarayıcıdan tarayıcıya (PeerJS / WebRTC): sunucu ya da hesap gerekmez.

## Dokümanlar

| # | Doküman | İçerik |
|---|---|---|
| 1 | [Mimari ve Dünya Haritası](docs/01-Mimari-ve-Dunya-Haritasi.md) | Katmanlı mimari, ScriptableObject ↔ save ayrımı, şehir/bölge verisi, projeksiyonlar, veri hattı |
| 2 | [Hat ve Talep Esnekliği](docs/02-Hat-ve-Talep-Esnekligi.md) | Çekim modeli, esneklik formülü, kapasite, maliyetler, **sayısal örnek**, denge rehberi |
| 3 | [Filo ve Progression](docs/03-Filo-ve-Progression.md) | Segmentler, kilitler, XP eğrisi, satın al / 2. el / takas / revizyon |
| 4 | [UI Akış Planı](docs/04-UI-Akis-Plani.md) | Tasarım ilkeleri, ekran haritası, wireframe'ler, 3 tıkla hat açma, fiyat paneli |

**Talep formülü (özet):**

```
Q(P) = Q_ref × e^(−ε_ref × (P/P_ref − 1))      →  kârı maksimize eden fiyat:  P* = c + P_ref / ε_ref
Q_ref = K × √(Nüfus_A × Nüfus_B) × f(mesafe) × turizm × itibar × olgunluk × konfor
```

## Proje yapısı

```
Assets/_Project/
├─ Resources/BusTycoon/   cities.csv (221 şehir), roads.txt (karayolu ağı), Shaders/ (harita yüzeyi, yollar, şehir rozetleri, tabela yazısı), UI/ (App.uss stilleri, Theme.tss, ikon atlasları)
├─ Scripts/
│  ├─ Runtime/            BusTycoon.Runtime — oyun kuralları (Unity'den bağımsız test edilebilir)
│  │  ├─ Core/            GameSession, SimulationClock, CsvUtility, OpResult
│  │  ├─ Data/            CityData, RegionData, BusModelData, EconomyConfig, ProgressionConfig, DefaultContent ...
│  │  ├─ World/           GeoCoordinate (Haversine), Mercator/Globe projeksiyon, WorldGraph
│  │  ├─ Economy/         DemandModel, RouteEconomics, PriceOptimizer, PricingAdvisor, FinanceSystem
│  │  ├─ Routes/          RouteSystem, RouteState, RouteAdvisor
│  │  ├─ Fleet/           FleetSystem, BusInstance
│  │  ├─ Progression/     ProgressionSystem
│  │  ├─ Stations/        StationSystem (durak geliştirmeleri, popülerlik, talep bonusu), StationCatalog
│  │  └─ Save/            CompanyState, SaveSystem
│  ├─ Game/               BusTycoon.Game — OYNANABİLİR KATMAN (kurulumsuz)
│  │  ├─ GameBootstrap    Play'de her şeyi kurar
│  │  ├─ WorldRenderer    3D harita, şehirler, hat yayları, hareket eden otobüsler
│  │  ├─ MapCamera        kaydırma / yakınlaştırma / odaklanma
│  │  ├─ GoalTracker      görev zinciri
│  │  ├─ Stations/        haritadaki durak modelleri, durağın içi (StationScene/StationView), yolcular, araçlar, tabelalar
│  │  ├─ UI/              GameUI: menü, HUD, planlayıcı, fiyat, filo, galeri, finans ... (GameUI.Toolkit*.cs yeni arayüz)
│  │  └─ UIToolkit/       UiHost (UI Toolkit belgesi ve panel ayarları kodla), Ui (öğe yardımcıları)
│  ├─ Presentation/       BusTycoon.Presentation — opsiyonel uGUI/TextMeshPro + prefab tabanlı arayüz iskeleti
│  └─ Editor/             CSV şehir içe aktarıcı, "Create Default Content", mağaza/bulut derleme (StoreBuild)
└─ Tests/EditMode/        38 NUnit testi (talep modeli, ekonomi sistemleri, duraklar, içerik)
Packages/manifest.json     Unity paketleri (Input System, Test Framework, gerekli modüller)
ProjectSettings/           Unity sürümü (6000.6.7f1); diğer ayarları Unity ilk açılışta üretir
.github/workflows/         Bulutta Android, iOS (TestFlight), web sitesi + web oyunu, mağaza ekran görüntüleri
Assets/WebGLTemplates/     Web sürümünün sayfa şablonu (tam ekran, yükleme çubuğu, telefonu yan çevir uyarısı)
site/                      Web sitesinin giriş sayfası (Tools/build_site.py ile üretilir)
Tools/store-screenshots.mjs Web sürümünden mağaza ekran görüntüleri (Playwright)
Tools/build_world_data.py  GeoNames → cities.csv üretir
Tools/build_pixel_city.py  Steam (piksel-art) sürümünün şehir haritaları: gündüz + akşam paleti (StreamingAssets/PixelCities)
Tools/build_map.py         Natural Earth 1:10m → sade harita dokuları (StreamingAssets/Map: harita, çevre, deniz maskesi; --tiles ile yakın plan döşemeleri) ve roads.txt (yol ağı) üretir
Tools/make_store_art.py    Uygulama ikonu, mağaza tanıtım görseli ve ana menüdeki otobüs çizimi
Tools/make_fonts.py        Inter yazı tipinden arayüzün üç kalınlığını üretir (Resources/BusTycoon/Fonts)
Tools/make_pixel_fonts.py  Steam sürümünün piksel yazı tipleri: Jersey 10/15 + ₺ (Resources/BusTycoon/Fonts)
Tools/make_pixel_uss.py    Steam sürümünün piksel arayüz teması: App.uss'ten Pixel.uss üretir (App.uss değişince çalıştırın)
Tools/make_icons.py        Twemoji ikonlarından arayüz ikon atlasını üretir (Resources/BusTycoon/UI/icons.png)
Tools/vehicles/            Araç modelleri (SketchUp), galeri atlası ve harita örgüleri (bkz. Tools/vehicles/README.md)
Tools/make_city_icons.py   Her şehrin ikonu ve "nesiyle ünlü" açıklaması (Resources/BusTycoon/UI/cities.png, city_icons.txt)
Tools/make_sounds.py       Oyun sesleri: tıklama, para, korna, bildirim, uyarı, başarı, hata (Resources/BusTycoon/Audio)
Tools/webtest/             Web eklentilerinin (jslib) Unity'siz tarayıcı testleri: dokunuş/klavye/paylaşım ve çok oyunculu bağlantı
store/                     Mağaza metinleri, gizlilik politikası, görseller, YAYIN-REHBERI.md, BULUT-DERLEME.md, STEAM.md
```

**Arayüz:** Oynanabilir sürüm UI Toolkit ile kodla kurulan arayüzü kullanır (sıfır kurulum; stiller
`Resources/BusTycoon/UI/App.uss`). Arayüz kalıcı bir öğe ağacıdır; her kare yeniden kurulmaz, yalnız değişen değerler
yazılır. Eski IMGUI arayüzü bir süre daha `?arayuz=eski` (masaüstünde `-arayuz eski`) ile açılabilir. Ayrıntı:
[docs/04 · 4.15](docs/04-UI-Akis-Plani.md#415-yeni-arayüz-ui-toolkit).
`BusTycoon.Presentation` ise sahne/prefab ile kurulacak bir uGUI arayüzünün scriptleridir; sahneye kendi
`GameSession`'ınızı koyarsanız `GameBootstrap` devre dışı kalır ve o yolu kullanabilirsiniz. uGUI/TextMeshPro
paketleri yoksa bu assembly derlenmez, oyunu etkilemez.

**Görünüm:** Steam (bilgisayar) sürümü piksel-art "cozy" görünümdedir: şehir haritaları piksel çizimdir
(`Tools/build_pixel_city.py`; gündüz ve akşam paleti oyun saatine göre karışır), dünya ~360 satırlık dokuya çizilip
keskin büyütülür (`Game/PixelCamera.cs`). Türkiye/Avrupa haritası da aynı paletle piksel suya (köpük, sığ, derin), kıyı
kumuna ve akşam geçişine döner (`MapSurface.shader`). Arayüz mor panelli piksel temaya (`Resources/BusTycoon/UI/Pixel.uss`) ve
Jersey piksel yazı tiplerine geçer. Telefon ve web sürümü klasik koyu temadadır. Web'de `?stil=piksel`
(masaüstünde `-stil piksel`/`-stil klasik`) görünümü zorlar (`Game/ArtStyle.cs`).

**Dengeyi değiştirmek:** Tüm katsayılar `DefaultContent.cs` (otobüsler, bölgeler) ve `EconomyConfig` /
`ProgressionConfig` varsayılanlarındadır. Inspector'da düzenlemek için **Bus Tycoon ▸ Create Default Content**
asset'leri üretir. **Testler:** Window ▸ General ▸ Test Runner ▸ EditMode ▸ Run All.

## Veri kaynakları

* Harita: [Natural Earth](https://www.naturalearthdata.com/) (kamu malı)
* Şehirler: [GeoNames](https://www.geonames.org/) (CC BY 4.0). Komşu ülke şehirlerinin nüfusları yaklaşık bölge/metro değerleridir.
* Yazı tipi: [Inter](https://github.com/rsms/inter) (SIL Open Font License 1.1; lisans metni `Assets/_Project/Resources/BusTycoon/Fonts/OFL.txt`)
* Arayüz simgeleri: [Twemoji](https://github.com/jdecked/twemoji) (grafikler CC BY 4.0)
