# Bus Tycoon (Otobüs İmparatoru) — Roblox sürümü

Aynı oyunun Roblox'taki hâli. Roblox'taki adı **Bus Tycoon** (Türkçe adı *Otobüs İmparatoru*). Oyun **iki dillidir**:
oyuncunun Roblox dili Türkçeyse menüler ve bildirimler Türkçe, değilse İngilizce görünür (`Strings.luau`,
`client/Ui/Text.luau`). Durak adları (Kadıköy, Moda…) iki dilde de aynıdır. Tür olarak **ortak şehirde tycoon**: sunucudaki her oyuncu sevimli low-poly bir sahil
şehrinde kendi garajını alır. Galeriden otobüs alır, iki durak arasında hat açar. Otobüsler şehirde dolaşıp yolcu
taşır ve kasaya para akar. Duraklardaki yolcular bütün oyunculara ortaktır, sıralama tablosunda en zengin şirket
görünür. Robux ile alınan üç oyun geçişi vardır: **2x Gelir**, **Altın VIP Otobüs** ve **Büyük Garaj**.

Kod [Rojo](https://rojo.space) projesidir. Dünya (yollar, binalar, duraklar, garajlar) ve otobüsler koddan kurulur,
dışarıdan model ya da görsel yüklemek gerekmez.

## Klasörler

| Yol | Roblox'taki yeri | İçerik |
|---|---|---|
| `src/shared` | ReplicatedStorage/Shared | Türler, ayarlar (`Config.luau`: fiyatlar, araçlar, geçişler), şehir planı, yol ağı, ekonomi, otobüs modelleri |
| `src/server` | ServerScriptService/Server | Sunucu sistemleri: dünya, kayıt (DataStore), garajlar, otobüs simülasyonu, hatlar, filo, geçişler |
| `src/client` | StarterPlayerScripts/Client | Arayüz (galeri, hatlar, filo, garaj, mağaza), otobüslerin çizimi, durak yolcuları, gece ışıkları |
| `tests/run.luau` | — | Para hesapları, yol ağı ve şehir planı testleri (Roblox'suz, düz Luau) |
| `store/` | — | Oyun simgesi (512×512) ve tanıtım görseli (1920×1080) |

## Studio'da açmak

**En kolay yol:** GitHub ▸ Actions ▸ **Roblox** iş akışının son çalışmasından **roblox-place** dosyasını indirin.
`OtobusImparatoru.rbxl` dosyasını Roblox Studio ile açıp **Play** düğmesine basın.

**Kodla birlikte geliştirmek için:**

1. [Rokit](https://github.com/rojo-rbx/rokit) kurun, sonra bu klasörde `rokit install` çalıştırın. Rojo, Selene,
   StyLua ve luau-lsp kurulur.
2. `rojo serve` çalıştırın. Studio'da Rojo eklentisiyle **Connect** düğmesine basın.
3. Kayıt (DataStore) Studio'da da çalışsın isterseniz: **Game Settings ▸ Security ▸ Enable Studio Access to API
   Services**. Kapalıysa oyun Studio'da geçici bir kayıtla açılır ve ilerleme kaydedilmez.
4. Çok oyunculu deneme için: **Test ▸ Clients and Servers ▸ 2 oyuncu**.

Studio'da test için para, garaj seviyesi ve geçiş komutları açıktır (`Cheat` olayı). Canlı sunucularda bu komutlar
yalnız `Systems/Cheats.luau` içindeki izinli kullanıcı numaralarına açılır.

## Roblox'ta yayınlamak

### 1. Deneyimi oluşturun (bir kez)

1. `OtobusImparatoru.rbxl` dosyasını Studio'da açın. **File ▸ Publish to Roblox** ile yeni bir deneyim olarak
   yayınlayın. Ad: **Bus Tycoon**. Türkçe ad için Creator Hub ▸ deneyim ▸ **Localization** bölümünde Türkçe
   (Turkish) dilini ekleyin, adı *Otobüs İmparatoru* olarak, açıklamayı da aşağıdaki Türkçe metinle girin.
2. [Creator Hub](https://create.roblox.com/dashboard/creations) ▸ deneyiminiz bölümüne girin. Adres çubuğundaki
   **Universe ID** (deneyim numarası) ile **Place ID** (yer numarası) değerlerini not edin.
3. Oyun sayfası: simge için `store/icon-512.png`, tanıtım görseli için `store/thumbnail-1920x1080.jpg` dosyasını
   yükleyin. Açıklama aşağıda hazır. Tür: **Strategy** ya da **Simulation**.
4. **Maturity & Compliance** anketini yanıtlayın. Oyunda şiddet, kumar ya da sohbet dışı kullanıcı içeriği yoktur.

### 2. Oyun geçişlerini oluşturun

Creator Hub ▸ deneyim ▸ **Monetization ▸ Passes** bölümünde üç geçiş oluşturun. Fiyatları siz belirlersiniz; ilk
fiyat için öneri tabloda var:

| Geçiş | `Config.luau` anahtarı | Önerilen fiyat |
|---|---|---|
| 2x Income (2x Gelir) | `doubleIncome` | 199 Robux |
| Gold VIP Bus (Altın VIP Otobüs) | `vipBus` | 149 Robux |
| Big Garage (Büyük Garaj) | `bigGarage` | 99 Robux |

Her geçişin numarasını (**Pass ID**) `src/shared/Config.luau` dosyasındaki `GAME_PASSES` listesinde ilgili `id = 0`
yerine yazın. Numara 0 kaldıkça geçiş oyunda "Yakında" görünür ve satın alınamaz.

### 3. Otomatik yayın (GitHub Actions)

1. Creator Hub ▸ **Open Cloud ▸ API Keys ▸ Create API Key**:
   * **Access Permissions:** *universe-places* ▸ deneyiminizi seçin ▸ **Write**
   * **Accepted IP Addresses:** `0.0.0.0/0` (GitHub sunucularının adresi sabit değil)
   * Bir son kullanma tarihi seçin. Anahtarı **yalnızca** GitHub'a girin; sohbete ya da dosyaya yazmayın.
2. GitHub ▸ depo ▸ **Settings ▸ Secrets and variables ▸ Actions**:

   | Tür | Ad | Değer |
   |---|---|---|
   | Secret | `ROBLOX_API_KEY` | Open Cloud anahtarı |
   | Variable | `ROBLOX_UNIVERSE_ID` | Universe ID |
   | Variable | `ROBLOX_PLACE_ID` | Place ID |

3. **Actions ▸ Roblox ▸ Run workflow** ▸ **Roblox'a yayınla** kutusunu işaretleyip çalıştırın. Denetimler geçerse yeni
   sürüm yayınlanır ve özet sayfasında sürüm numarası görünür.

## Oyun sayfası metni

**English (ana dil):**

> 🚌 Become the bus emperor of a cozy seaside town! Claim your own garage, buy buses from a tiny yellow minibus to a
> golden double-decker, and open lines between stops. Watch your buses carry passengers and your money grow, upgrade
> your garage and race your friends to build the richest company in town!
>
> ✨ 6 buses · 12 stops · day-night cycle · garage upgrades · leaderboard · English & Turkish

**Türkçe (Localization ▸ Turkish):**

> 🚌 Şehrin otobüs imparatoru ol! Sahil kasabasında kendi garajını al, sarı dolmuştan altın iki katlıya kadar
> otobüsler satın al ve duraklar arasında hatlar aç. Otobüslerin yolcu taşıdıkça kasan dolsun, garajını büyüt ve
> arkadaşlarınla aynı şehirde en zengin şirket olmak için yarış!
>
> ✨ 6 farklı otobüs · 12 durak · gece-gündüz döngüsü · garaj seviyeleri · sıralama tablosu · Türkçe ve İngilizce

## Denetimler

CI (`.github/workflows/roblox.yml`) her değişiklikte şunları çalıştırır. Yerelde de aynı komutlarla denenebilir:

```sh
stylua --check src tests      # biçim
selene src                    # lint (Roblox standart kütüphanesi)
luau tests/run.luau           # saf testler
rojo build default.project.json --output build/OtobusImparatoru.rbxl
luau-lsp analyze --definitions:@roblox=globalTypes.d.luau --sourcemap=sourcemap.json --base-luaurc=.luaurc src
```
