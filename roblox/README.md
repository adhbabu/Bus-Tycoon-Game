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
* **Robux:** üç oyun geçişi vardır: **2x Gelir**, **Altın VIP Otobüs** ve **Büyük Garaj** (`Config.GAME_PASSES`).

Kod bir [Rojo](https://rojo.space) projesidir. Harita, yollar, binalar, duraklar, garajlar ve otobüsler açılışta
koddan kurulur. Dışarıdan model ya da görsel yüklemek gerekmez.

## Klasörler

| Yol | Roblox'taki yeri | İçerik |
|---|---|---|
| `src/shared` | ReplicatedStorage/Shared | Türler, ayarlar (`Config`), görünüm (`Style`), şehir sabitleri (`City`), İstanbul verisi (`Data/`), yol bulma, ekonomi, otobüs modelleri |
| `src/server/World` | ServerScriptService/Server/World | Şehri kuranlar: düz harita zemini ve deniz (`Terrain`), yollar, köprüler, garajlar, duraklar, ünlü yapılar, binalar, ağaçlar, ışık |
| `src/server/Systems` | ServerScriptService/Server/Systems | Kayıt (DataStore oturum kilidi), garajlar, hatlar, filo, yolcular, otobüs simülasyonu, geçişler, ilk dakika rehberi, günlük ödül ve hedefler |
| `src/client/Controllers` | StarterPlayerScripts/Client | Kamera, haritada durak seçimi, hat şeritleri, otobüs ve durak çizimi, kazanç efektleri, ana arayüz |
| `src/client/Ui` | StarterPlayerScripts/Client/Ui | Paneller (hatlar, filo, garaj, galeri, hedefler, geçişler), hat kurma akışı, rehber kartı, günlük ödül kartı, tema, metinler |
| `tests/run.luau` | — | Saf testler (Roblox'suz): ekonomi, yol ağı, şehir verisi |
| `tests/sim` | — | Sahte Roblox (`Roblox.luau`) üstünde sunucu ve istemcinin baştan sona denemesi (`main.luau`) |
| `tools/` | — | Şehir verisi üretici, sahte Roblox paketleyici, harita resmi çizici, Open Cloud yardımcısı |
| `store/` | — | Oyun simgesi, tanıtım görseli, TR/EN açıklama metinleri |

## Denetimler (CI)

`.github/workflows/roblox.yml` her değişiklikte şunları çalıştırır:

1. **StyLua** (biçim), **Selene** (lint), **luau-lsp** (katı tip denetimi)
2. **Saf testler** (`luau tests/run.luau`)
3. **rojo build**: `OtobusImparatoru.rbxl`
4. **Canlandırma** (`tools/sim_bundle.py` + `luau tests/sim/main.luau`): oyun sahte bir Roblox API'si üstünde
   baştan sona çalışır. Şehir kurulur, bir oyuncu katılır, garaj alır, hat açar, otobüs alır, seferler yapılır, kayıt
   ve yeniden giriş denenir. İkinci bir oyuncu hat açar: ilk oyuncunun ekranında soluk şeridi ve otobüsü denetlenir. Arayüz düğmeleri ve kamera girdileri de denenir. Ayrıca parça bütçeleri denetlenir
   (şehir en çok 56 000 parça). Son satır `SONUÇ: BAŞARILI` ya da `SONUÇ: BAŞARISIZ` olur.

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

Kaynak dilin (İngilizce) simgesi ve tanıtım görseli Open Cloud ile yüklenemez. Bunları Studio'da **Game Settings ▸
Basic Info** bölümünden yükleyin: `store/icon-512.png`, `store/thumbnail-1920x1080.jpg`. Açıklama metinleri
`store/description-en.txt` ve `store/description-tr.txt` dosyalarındadır.

Oyun geçişlerinin numaraları `src/shared/Config.luau` ▸ `GAME_PASSES` listesindedir. Numarası 0 olan geçiş oyunda
"Yakında" görünür ve satın alınamaz.
