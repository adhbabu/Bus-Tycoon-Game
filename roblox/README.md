# Bus Empire Tycoon (Otobüs İmparatoru): Roblox sürümü

Oyunun Roblox'taki hâli. Roblox'taki adı **Bus Empire Tycoon**, Türkçe adı *Otobüs İmparatoru*. Oyun iki dillidir:
oyuncunun Roblox dili Türkçeyse menüler ve bildirimler Türkçe, değilse İngilizce görünür (`src/shared/Strings.luau`,
`src/client/Ui/Text.luau`).

* **Tür:** ortak şehirde tycoon. Sunucudaki her oyuncu **gerçek İstanbul haritasında** bir garaj alır. Galeriden
  otobüs alır, haritada iki durağa dokunup hat açar. Otobüsler gerçek sokaklarda yolcu taşır, kasaya para akar.
  Duraklardaki yolcular bütün oyunculara ortaktır; sıralama tablosunda en zengin şirket görünür.
* **Kamera:** oyuncunun karakteri yoktur. Kuş bakışı 3B harita kamerası vardır: kaydırma, yakınlaştırma, döndürme
  ve eğme. Fare, dokunmatik ekran ve oyun kolu desteklenir.
* **Görünüm:** sade, renkli bir toplu taşıma haritası. Kara krem, deniz açık mavi, parklar soluk yeşil, yollar
  beyaz. Yapılar soluk "kâğıt maket" tonundadır. Canlı renk yalnızca oyuncunun hatlarında ve otobüslerindedir.
  Bütün renkler ve görünüm sabitleri tek dosyadadır: `src/shared/Style.luau`.
* **Ortak harita:** başka oyuncuların hatları da haritada görünür ama açıkça ikincildir: kendi hatlarının ~%55'i
  kadar ince, rengi soluk, hep kendi hatlarının altında. Onların otobüsleri de bu soluk şeritlerin üstünden gider.
  Sunucu hatları `LineMap` olayıyla küçük bir buffer olarak yollar: güzergâh yol ağının düğüm numaralarıdır, bir
  düğümün konumu her oyuncuya yalnız bir kez gider (`src/shared/Util/LineMapCodec.luau`, `Systems/LineMap.luau`).
  Katılan oyuncu herkesin hatlarını alır, sonra yalnız değişenler gelir; çıkan oyuncunun hatları kalkar. İstemci en
  çok 60 başka hat çizer: kameraya en yakın olanlar (`Controllers/OtherLines.luau`).
* **İlk dakika rehberi:** yeni oyuncu alt çubuğun üstünde dört adımlık küçük bir kart görür: otobüs al, hat aç,
  otobüsü hatta çıkar, ilk bileti bekle. Adım oyuncunun gerçek durumundan ilerler, gereken çubuk düğmesi vurgulanır.
  İlk sefer geliriyle rehber biter ve bir kez başlangıç ödülü verilir (`Config.TUTORIAL_REWARD`). "Atla" rehberi
  ödülsüz kapatır. Durum kayıttadır (`Profile.tutorial`, kayıt sürümü 2); otobüsü ya da hattı olan eski oyuncular
  rehberi bitirmiş sayılır.
* **Günlük ödül:** her UTC gününün ilk girişinde (sunucu saati) ortada yedi günlük seri şeridiyle bir ödül kartı
  açılır; 7. gün en büyüğüdür, sonra seri 1. günden başlar, bir gün kaçarsa seri 1. güne döner. Tutar taban
  (`Config.DAILY_REWARDS`) × (1 + önceki oynanan günün sefer geliri / `DAILY_INCOME_STEP`, en çok
  `DAILY_MAX_BONUS`) olarak ekonomiyle büyür (`src/shared/Util/DailyReward.luau`). Alım `ClaimDaily` isteğiyle,
  sunucuda ve günde bir kez olur.
* **Hedefler:** alt çubuktaki **Hedefler** paneli 12 aşamalı hedefi (ilk otobüs, ilk hat, 3 hat, 5 otobüs, bir
  hatta 3 otobüs, garaj büyütme, 100/1.000/10.000 yolcu, toplam 10 B/100 B/1 Mn TL kazanç; `Config.GOALS`)
  ilerleme çubuklarıyla gösterir. Hedef kendiliğinden tamamlanır (kısa bildirim), ödülü oyuncu "Al" ile ister
  (`ClaimGoal`, bir kez). Alınacak bir ödül varken düğmede rozet yanar. Kayıt sürümü 3: günlük seri, yolcu sayacı
  ve hedefler ömür boyu, gelir sayacı tur başınadır (ileride rebirth'te sıfırlanabilir).
* **Sesler:** sakin, döngüde çalan bir arka plan müziği (80 sn; kısık sesle yavaşça açılır) ve kısa efektler:
  düğmeye dokunuş, panel açılıp kapanması, satın alma, sefer geliri "dinn"i (en çok 0,4 sn'de bir, sıklaştıkça
  kısılır), yeni hatta durak çanı, hedef ya da rehber bitince kısa kutlama, hata. Bütün efektler tek ses
  dosyasındadır; istemci parçayı `Sound.PlaybackRegion` ile çalar (`src/shared/Sounds.luau`,
  `Controllers/SoundController.luau`). Harita düğmelerinin altındaki hoparlör düğmesi küçük bir kart açar: müzik ve
  efektler ayrı ayrı açılıp kapanır. Seçim kayıttadır (`SetSetting`, `Profile.settings`, kayıt sürümü 4) ve ömür
  boyudur (ileride rebirth'te de korunur).
* **Robux:** üç oyun geçişi vardır: **2x Gelir**, **Altın VIP Otobüs** ve **Büyük Garaj** (`Config.GAME_PASSES`).
* **Şehirler:** her sunucu tek bir şehir çalıştırır. Herkese açık sunucular başlangıç şehrini (İstanbul), öteki
  şehirler (Berlin, Paris, Londra, Roma) ayrılmış sunucuları çalıştırır. Yerlerin kaydı `src/shared/Cities.luau`'dadır:
  her yerin bir türü (`kind`: bugün hepsi `"city"`), adı (TR/EN), ülkesi ve veri klasörü vardır. Başlangıç şehirleri
  `Cities.START`, rebirth'lerin sırayla açtığı bölgeler `Cities.REGIONS` (1. bölge Avrupa).
  * Şehir açılışta, hiçbir sistem şehir verisini istemeden önce seçilir (`src/server/Lib/CityBoot.luau`). Ayrılmış
    sunucu şehrini DataStore kaydından (`ps_<PrivateServerId>` → şehir + giriş kodu; sunucuyu ayıran, oyuncuyu
    yollamadan önce yazar; birkaç deneme) okur. Kayıt yoksa ilk oyuncunun doğrulanmış TeleportData'sına (yalnız bu
    oyunun yerinden, `SourcePlaceId`, gelen ışınlanmanınki), o da yoksa İstanbul'a döner. Studio'da ServerStorage'ın `DevCityId` niteliği başka şehri açtırır.
  * Seçilen şehrin özeti (`src/server/Data/<Şehir>/Meta.luau`) ReplicatedStorage'a `CityMeta` olarak kopyalanır ve
    `CityId` niteliği yazılır. Ortak `City.luau` ve istemci bu niteliği bekler. Öteki şehirlerin verisi sunucuda
    kalır: istemciye beş şehrin özeti (~72 KB) yerine yalnız etkin şehrinki (13–16 KB) gider.
  * Yolculuk `Systems/Travel.luau`'dadır: `TeleportAsync` + `TeleportOptions` (TeleportData `{ cityId }`), birkaç
    deneme ve bildirim. Açık şehir sunucuları MemoryStore sıralı haritasındadır; ayrılmış sunucu 30 sn'de bir nabız
    atar. Yeri olan en kalabalık sunucu seçilir, yoksa yeni sunucu ayrılır (kurallar `Util/Matchmaking.luau`). Kendi
    şehri bu sunucu olmayan oyuncu "Şehrine gidiliyor…" kartıyla kendi şehrine gönderilir. Işınlanma olmazsa kart
    "Tekrar dene" ve (yeni turdaysa) "Burada devam et" sunar. Studio'da ışınlanma yoktur.
  * Yeni oyuncu başlangıç şehrini seçer; tek başlangıç şehri varken kart kendiliğinden geçilir.
* **Rebirth:** alt çubuktaki **Rebirth** paneli (ya da üstteki şehir hapı) bu turun sefer kazancını eşiğe göre
  gösterir. Eşik `Config.REBIRTH_BASE` (400 B TL, olağan oyunla ~1 saat), her rebirth'te `REBIRTH_GROWTH` (×3) katı.
  * İki adımlı onaydan sonra para, otobüsler, hatlar ve garaj seviyesi sıfırlanır.
  * Kalıcı gelir çarpanı `1 + 0,5 × rebirth` olur; yalnız sefer gelirine uygulanır (2x Gelir geçişiyle çarpılır).
  * Sıradaki bölge açılır. Hepsi açıksa rebirth yine yapılır: "yeni bölgeler yakında".
  * Korunanlar: geçişler, ayarlar, rehber, günlük seri, toplam kazanç, yolcu sayacı, hedefler.
  * Ardından oyuncu bir sonraki şehrini başlangıç şehirleri + açtığı bölgelerin şehirleri arasından seçer.
  * Kurallar `Util/Rebirth.luau`'da, sunucu tarafı `Systems/Progress.luau`'da. Kayıt sürümü 5: `cityId`,
    `rebirths`, `regions`, `runEarned`, `pick`. Eski oyuncular İstanbul'daki ilerlemesiyle sürer.

Kod bir [Rojo](https://rojo.space) projesidir. Harita, yollar, binalar, duraklar, garajlar ve otobüsler açılışta
koddan kurulur. Dışarıdan model ya da görsel yüklemek gerekmez.

## Klasörler

| Yol | Roblox'taki yeri | İçerik |
|---|---|---|
| `src/shared` | ReplicatedStorage/Shared | Türler, ayarlar (`Config`), görünüm (`Style`), yer kaydı (`Cities`), etkin şehrin sabitleri (`City`), yol bulma, ekonomi, rebirth ve eşleştirme kuralları, otobüs modelleri |
| `src/server/Data` | ServerScriptService/Server/Data | Şehirlerin verisi (İstanbul, Berlin, Paris, Londra, Roma): `Meta` (yalnız etkin şehrinki istemciye kopyalanır) ve yol ağı, arazi, bina parçaları |
| `src/server/World` | ServerScriptService/Server/World | Şehri kuranlar: düz harita zemini ve deniz (`Terrain`), yollar, köprüler, garajlar, duraklar, ünlü yapılar, binalar, ağaçlar, ışık |
| `src/server/Systems` | ServerScriptService/Server/Systems | Kayıt (DataStore oturum kilidi), garajlar, hatlar, filo, yolcular, otobüs simülasyonu, geçişler, ilk dakika rehberi, günlük ödül ve hedefler, şehirler arası yolculuk, rebirth |
| `src/client/Controllers` | StarterPlayerScripts/Client | Kamera, haritada durak seçimi, hat şeritleri, otobüs ve durak çizimi, kazanç efektleri, sesler, ana arayüz |
| `src/client/Ui` | StarterPlayerScripts/Client/Ui | Paneller (hatlar, filo, garaj, galeri, hedefler, geçişler, rebirth), hat kurma akışı, rehber kartı, günlük ödül kartı, şehir kartı, ses kartı, tema, metinler |
| `tests/run.luau` | — | Saf testler (Roblox'suz): ekonomi, yol ağı, bütün şehirlerin verisi, yer kaydı, rebirth kuralları ve ilk rebirth süresi, eşleştirme, ses bölgeleri ve ayarlar |
| `tests/sim` | — | Sahte Roblox (`Roblox.luau`) üstünde sunucu ve istemcinin baştan sona denemesi (`main.luau`) ve öteki şehirlerin sunucu açılışları (`boot.luau`) |
| `tools/` | — | Şehir verisi üretici, ses üretici, sahte Roblox paketleyici, harita resmi çizici, Open Cloud yardımcısı |
| `assets/audio` | — (Open Cloud ile yüklenir) | Oyunun iki ses dosyası (efektler, müzik) ve efekt bölgeleri (`sounds.json`) |
| `store/` | — | Oyun simgesi, tanıtım görseli, TR/EN açıklama metinleri |

## Denetimler (CI)

`.github/workflows/roblox.yml` her değişiklikte şunları çalıştırır:

1. **StyLua** (biçim), **Selene** (lint), **luau-lsp** (katı tip denetimi)
2. **Saf testler** (`luau tests/run.luau`)
3. **rojo build**: `OtobusImparatoru.rbxl`
4. **Canlandırma** (`tools/sim_bundle.py` + `luau tests/sim/main.luau`): oyun sahte bir Roblox API'si üstünde
   baştan sona çalışır. Şehir kurulur, bir oyuncu katılır, garaj alır, hat açar, otobüs alır, seferler yapılır, kayıt
   ve yeniden giriş denenir. İkinci bir oyuncu hat açar: ilk oyuncunun ekranında soluk şeridi ve otobüsü denetlenir. Arayüz düğmeleri ve kamera girdileri de denenir. Sesler: çalan her efektin bölgesi, gelir sesinin seyreltilmesi, müzik ve efektlerin
   ses kartından kapatılması ve kayıtta kalması denetlenir. Rebirth akışı (eşik, iki adımlı onay, sıfırlanan ve
   korunan alanlar, şehir kartı, başarısız ve başarılı ışınlanma, "Burada devam et") ve başlangıç şehri seçimi de
   denenir. Ayrıca parça bütçeleri denetlenir (şehir en çok 56 000 parça). Ardından `tests/sim/boot.luau` öteki
   şehirlerin ayrılmış sunucu açılışlarını ayrı süreçlerde dener (kayıttan, TeleportData'dan, başka yerden gelen
   TeleportData'yı yok sayma, bozuk kayıtta varsayılan şehre dönüş): şehir niteliği, istemciye giden tek özet, karadaki
   simge yapılar, parça bütçesi, nabız, oyuncunun yerleşmesi, durak kimliklerinin istek kapısından geçmesi, araç alıp
   hat açması ya da kendi şehrine ışınlanması. Her denemenin son satırı `SONUÇ: BAŞARILI` ya da `SONUÇ: BAŞARISIZ`
   olur. Bu adım bilgilendiricidir (düşse de iş kırmızı olmaz); sonucu `STATUS` dosyasının `sim=` satırındadır.

Bütün çıktılar tek commit'lik **`roblox-build`** dalına konur: `STATUS`, `OtobusImparatoru.rbxl`, `stylua.patch`
(biçim farkı varsa), `selene.log`, `types.log`, `tests.log`, `rojo.log`, `sim.log`, `sim-world.txt.gz`
(dünyanın parça dökümü) ve `sim-showcase.txt.gz` (birkaç hat ve aracın çalıştığı vitrin anının dökümü). Ağı kısıtlı bir ortamdan şöyle alınır:

```sh
git fetch origin roblox-build
git show origin/roblox-build:STATUS
git show origin/roblox-build:stylua.patch | git apply     # biçim farkını uygula
```

**Harita resmi:** `python3 tools/render_sim.py sim-world.txt.gz out/` dökümden kuşbakışı genel resim ve oyun
kamerası açısından görünümler çizer (`overview.png`, `view-*.png`). Bu resimler Roblox ekran görüntüsü değildir;
Roblox'un ışığı ve gölgeleri yaklaşık taklit edilir. `--size 1920x1080` ile boyut seçilir.

**Kapak görseli:** vitrin dökümünden çizilen bir görünümün üstüne başlık kartı konur:

```sh
python3 tools/render_sim.py sim-showcase.txt.gz out/ --views merkez --size 1920x1080
python3 tools/make_thumbnail.py out/view-merkez.png store/thumbnail-1920x1080.jpg
```

## Sesler

Sesler tamamen kodla sentezlenir; dışarıdan örnek ya da müzik kullanılmaz:

```sh
python3 tools/make_sounds.py     # numpy gerekir; ffmpeg varsa .ogg, yoksa .wav yazar
```

Betik `assets/audio/sfx-sprite.ogg` (8 efekt, aralarında 0,3 sn sessizlik), `assets/audio/music-loop.ogg` (80 sn,
dikişsiz döngü) ve `assets/audio/sounds.json` dosyalarını yazar. Efekt bölgelerini `src/shared/Sounds.luau`
içindeki işaretli bloğa da yazar. Çıktı her çalıştırmada aynıdır (sabit tohum). Dosyalar değişirse Open Cloud ile
yeniden yüklenir ve yeni numaralar `Sounds.SPRITE_ID` / `Sounds.MUSIC_ID` alanlarına yazılır:

```sh
tools/roblox-cloud.sh audio 12013472490 "Bus Empire UI Sounds" assets/audio/sfx-sprite.ogg   # → işlem numarası
tools/roblox-cloud.sh operation <işlem numarası>                                          # → response.assetId
tools/roblox-cloud.sh asset <assetId>                                                     # denetim: Approved
```

Ses varlıkları yükleyen kullanıcıya aittir. Deneyim başka bir hesaba ya da gruba aitse, o deneyime sesi kullanma
izni verilmelidir (Creator Hub ▸ ses ▸ Permissions). Numarası 0 olan ses oyunda hiç kurulmaz; oyun sessiz çalışır.

## Studio'da açmak

**En kolay yol:** `roblox-build` dalındaki (ya da Actions ▸ Roblox çalışmasındaki) `OtobusImparatoru.rbxl`
dosyasını Roblox Studio ile açıp **Play** düğmesine basın.

**Kodla birlikte geliştirmek için:**

1. [Rokit](https://github.com/rojo-rbx/rokit) kurun, bu klasörde `rokit install` çalıştırın. Rojo, Selene, StyLua
   ve luau-lsp kurulur.
2. `rojo serve` çalıştırın, Studio'da Rojo eklentisiyle **Connect** düğmesine basın.
3. Kayıt Studio'da da çalışsın isterseniz **Game Settings ▸ Security ▸ Enable Studio Access to API Services**
   ayarını açın. Kapalıysa oyun geçici kayıtla açılır.
4. Çok oyunculu deneme: **Test ▸ Clients and Servers ▸ 2 oyuncu**.

Studio'da para, garaj seviyesi ve geçiş komutları açıktır (`Cheat` olayı). Canlı sunucularda bu komutlar
yalnız `Systems/Cheats.luau` içindeki izinli kullanıcı numaralarına açıktır.

## Yayınlamak

Deneyim: **Bus Empire Tycoon**, Universe ID `10783787394`, Place ID `134999638558618`.

**Elle (Open Cloud anahtarıyla):**

```sh
git show origin/roblox-build:OtobusImparatoru.rbxl > OtobusImparatoru.rbxl
ROBLOX_API_KEY=… tools/roblox-cloud.sh publish 10783787394 134999638558618 OtobusImparatoru.rbxl
```

**GitHub Actions ile:** depo ayarlarında `ROBLOX_API_KEY` sırrını ve `ROBLOX_UNIVERSE_ID` / `ROBLOX_PLACE_ID`
değişkenlerini tanımlayın. Sonra **Actions ▸ Roblox ▸ Run workflow** sayfasında **Roblox'a yayınla** kutusunu
işaretleyin.

Open Cloud anahtarının izinleri (Creator Hub ▸ Open Cloud ▸ API Keys):

| İş | Gereken izin |
|---|---|
| Yer dosyası yayını | `universe-places` ▸ Write |
| Açıklama, sunucu boyu (`description`, `server-size`) | `universe.place` ▸ Write |
| Dil başına ad, açıklama, simge, görsel (`l10n-*`) | `legacy-universe` ▸ Manage |
| Ses yükleme ve denetim durumu (`audio`, `operation`, `asset`) | `asset` ▸ Read, Write |

Kaynak dilin (İngilizce) simgesi ve tanıtım görseli Open Cloud ile yüklenemez. Bunları Studio'da **Game Settings ▸
Basic Info** bölümünden yükleyin: `store/icon-512.png`, `store/thumbnail-1920x1080.jpg`. Açıklama metinleri
`store/description-en.txt` ve `store/description-tr.txt` dosyalarındadır.

Oyun geçişlerinin numaraları `src/shared/Config.luau` ▸ `GAME_PASSES` listesindedir. Numarası 0 olan geçiş oyunda
"Yakında" görünür ve satın alınamaz.
