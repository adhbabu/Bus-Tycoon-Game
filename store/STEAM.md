# Steam'de Yayın — Otobüs İmparatoru (Windows)

Steam sürümü, telefon ve web sürümüyle aynı oyundur. Tek farkı görünümüdür: **piksel-art "cozy" görünüm**.
Piksel şehir haritaları gündüzden akşama geçer, Türkiye/Avrupa haritası da piksel çizimdir. Arayüzde mor
paneller ve Jersey piksel yazı tipi kullanılır. Bu görünüm Windows, macOS ve Linux'ta kendiliğinden açılır
(`Game/ArtStyle.cs`). Telefon ve web sürümü klasik koyu temada kalır.

Depoda hazır olanlar:

| Ne | Nerede |
|---|---|
| Windows derlemesi (GitHub'ın sunucusunda, Unity açmadan) | Actions ▸ **Steam (Windows)** ▸ Run workflow |
| Steam'e otomatik yükleme (SteamPipe) | Aynı iş akışında **Steam'e yükle** kutusu |
| Unity menüsünden yerel derleme | **Bus Tycoon ▸ Mağaza ▸ 5 - Windows sürümü derle (Steam)** → `Builds/Windows/` |
| Mağaza metinleri (kaynak olarak kullanılabilir) | `store/listing-tr.md`, `store/listing-en.md` |

Bu rehber, **yalnızca sizin yapabileceğiniz** adımları sırayla anlatır.

> Steam kuralları, ücretleri ve görsel ölçüleri değişebilir. Aşağıdaki bilgiler yazıldığı tarihe aittir
> (Aralık 2026). Steamworks'teki güncel belgeleri ve uyarıları her zaman esas alın:
> [Steam Direct](https://partner.steamgames.com/steamdirect),
> [uygulama ücreti](https://partner.steamgames.com/doc/gettingstarted/appfee),
> [mağaza görselleri](https://partner.steamgames.com/doc/store/assets/standard),
> [kütüphane görselleri](https://partner.steamgames.com/doc/store/assets/libraryassets).

---

## 1. Steamworks hesabı ve Steam Direct ücreti

1. Kendi Steam hesabınızla [partner.steamgames.com](https://partner.steamgames.com/) adresine girip
   **Steamworks'e katılın**. Kişi ya da şirket bilgilerinizi girin.
2. **Banka bilgileri:** Satış gelirinin yatacağı hesabın IBAN ve SWIFT bilgileri gerekir.
3. **Vergi görüşmesi:** Steamworks sizi formlarda adım adım yönlendirir. ABD dışındaki bir kişi için genellikle
   W-8BEN formu doldurulur. Türkiye–ABD vergi anlaşması stopajı düşürebilir; emin değilseniz bir mali müşavire danışın.
4. **Kimlik doğrulaması:** Steamworks'ün istediği belgeleri yükleyin.
5. **Steam Direct ücreti:** Oyun başına **100 USD** ödenir. Ücreti yalnızca Admin yetkili kullanıcı ödeyebilir.
   Ödemeden sonra yayına kadar Valve'ın belirttiği bir bekleme süresi vardır. Mağaza sayfası da yayından önce **en az
   2 hafta "Yakında" (Coming Soon)** olarak herkese açık görünmelidir. Takvimi buna göre planlayın.

Ödemeden sonra Steamworks size bir **App ID** verir. Windows için de bir **Depot ID** oluşur; bu genellikle App ID + 1'dir.

## 2. Uygulama ayarları (Steamworks ▸ uygulamanız ▸ Edit Steamworks Settings)

| Bölüm | Ayar |
|---|---|
| **Installation ▸ General** | Launch Option: Executable `OtobusImparatoru.exe`, Operating System: **Windows**, 64-bit |
| **SteamPipe ▸ Depots** | Windows depotu (genellikle App ID + 1). Dil: Tüm diller. İşletim sistemi: Windows 64-bit |
| **Installation ▸ Redistributables** | Gerekmez (Unity Windows sürümü tek klasördür) |
| **Application ▸ Steam Cloud** | İsteğe bağlı. Kayıt dosyası: `%USERPROFILE%/AppData/LocalLow/adhbabu/Otobüs İmparatoru/` |

Ayarları kaydettikten sonra **Publish** sekmesinden yayınlayın. Steamworks ayarları ancak yayınlanınca geçerli olur.

## 3. Yükleme hesabı (builder) ve GitHub sırları

Otomatik yükleme için **ayrı bir Steam hesabı** açmanız önerilir. Böylece ana hesabınızın şifresi hiçbir yere girmez.

1. Yeni bir Steam hesabı açın (ör. `otobus-builder`). Steam Guard açık kalsın.
2. Steamworks ▸ **Users & Permissions ▸ Manage Users** ▸ bu hesabı davet edin. Yalnızca bu uygulama için
   **Edit App Metadata** ve **Publish App Changes To Steam** izinlerini verin.
3. **Oturum dosyasını (config.vdf) alın.** Bunu kendi bilgisayarınızda bir kez yaparsınız:
   * [SteamCMD](https://developer.valvesoftware.com/wiki/SteamCMD)'yi indirip bir klasöre açın.
   * Komut isteminde: `steamcmd +login otobus-builder +quit`. Şifreyi ve Steam Guard kodunu yalnızca bu pencereye
     yazın.
   * Giriş başarılı olunca `steamcmd\config\config.vdf` dosyası oluşur. PowerShell'de dosyayı base64'e çevirip panoya
     kopyalayın:
     `[Convert]::ToBase64String([IO.File]::ReadAllBytes("config\config.vdf")) | Set-Clipboard`
4. GitHub ▸ depo ▸ **Settings ▸ Secrets and variables ▸ Actions** bölümüne şunları ekleyin:

   | Tür | Ad | Değer |
   |---|---|---|
   | Secret | `STEAM_USERNAME` | builder hesabının kullanıcı adı |
   | Secret | `STEAM_CONFIG_VDF` | panodaki base64 metin |
   | Variable (**Variables** sekmesi) | `STEAM_APP_ID` | App ID (ör. 1234560) |
   | Variable (isteğe bağlı) | `STEAM_DEPOT_ID` | Depot ID App ID + 1 değilse |

> Şifreleri, Steam Guard kodlarını ve config.vdf içeriğini kimseyle paylaşmayın, sohbete de yapıştırmayın.
> Bu değerler yalnızca GitHub Secrets'a girer. Oturum dosyası bir süre sonra geçersiz olursa 3. adımı tekrarlayıp
> sırrı güncelleyin.

## 4. Derle, yükle, dene

1. GitHub ▸ **Actions ▸ Steam (Windows) ▸ Run workflow**. Şu seçimleri yapın:
   * **Steam'e yükle:** işaretli
   * **Steam dalı:** `beta`. Bu dalı önce Steamworks ▸ SteamPipe ▸ **Builds** sayfasında bir kez oluşturun.
2. Derleme yaklaşık 15–30 dakika sürer. Bittiğinde özet sayfasında **BuildID** görünür. Derleme ayrıca
   **steam-windows** adlı zip olarak da indirilebilir; bunu Steam'siz denemek için doğrudan açabilirsiniz.
3. Steam istemcisinde oyun ▸ **Özellikler ▸ Betalar** ▸ `beta` dalını seçin, oyunu indirip oynayın.
4. Her şey yolundaysa Steamworks ▸ SteamPipe ▸ **Builds** sayfasında aynı derlemeyi **default** dalına alın
   (Set build live). Herkese açık dal güvenlik gereği elle yayınlanır.

## 5. Mağaza sayfası

Steamworks ▸ **Store Page Admin** bölümünde şunları hazırlayın:

* **Ad:** Otobüs İmparatoru: Bus Tycoon
* **Kısa açıklama** ve **uzun açıklama:** `store/listing-tr.md` ve `store/listing-en.md` metinlerinden uyarlayın.
  Steam'de uygulama içi dükkan yoktur, oyunun tamamı açıktır. Metindeki dükkan ve fiyat cümlelerini çıkarın.
* **Etiketler:** Simulation, Strategy, Management, Pixel Graphics, Cozy, Economy, Transportation, Building, 2D,
  Singleplayer
* **Kontroller:** Fare ve klavye. Oyun kumandası desteği yoktur.
* **Diller:** Türkçe (arayüz, altyazı).
* **İçerik anketi** ve **yaş derecelendirmesi** (IARC): Steamworks'teki soruları yanıtlayın. Şiddet, kumar ve
  uygunsuz içerik yoktur.
* **Fiyat:** Steamworks ▸ Pricing bölümünden belirlenir. Valve bölgesel fiyat önerisi sunar.

**Görseller** (ölçüler yazıldığı tarihe aittir; yüklemeden önce Steamworks'teki şablonları kontrol edin):

| Görsel | Ölçü (px) |
|---|---|
| Header capsule | 920 × 430 |
| Small capsule | 462 × 174 |
| Main capsule | 1232 × 706 |
| Vertical capsule | 748 × 896 |
| Library capsule | 600 × 900 |
| Library header | 920 × 430 |
| Library hero | 3840 × 1240 (yazısız) |
| Library logo | 1280 genişlik ve/veya 720 yükseklik, saydam PNG |
| Ekran görüntüleri | en az 5 adet, 1920 × 1080 (piksel görünümden; gündüz ve akşam) |
| Fragman | isteğe bağlı ama önerilir |

## 6. Yayın öncesi kontrol listesi

- [ ] Steam Direct ücreti ödendi, bekleme süresi doldu
- [ ] Mağaza sayfası en az 2 hafta "Yakında" olarak yayında kaldı
- [ ] Mağaza sayfası ve derleme Valve incelemesinden geçti (Steamworks ▸ Release ▸ Review)
- [ ] `beta` dalında bir bilgisayarda baştan sona oynandı (yeni oyun, kayıt/yükleme, şehir haritası, ihaleler)
- [ ] Derleme `default` dalına alındı
- [ ] Steamworks ▸ **Release** ▸ **Release App** düğmesine basıldı

## Sorun giderme

| Belirti | Çözüm |
|---|---|
| İş akışı "Unity sırları eksik" diyor | `store/BULUT-DERLEME.md` §1: UNITY_LICENSE, UNITY_EMAIL, UNITY_PASSWORD |
| Özet sayfası "Steam'e yüklenmedi" diyor | STEAM_USERNAME, STEAM_CONFIG_VDF sırları ve STEAM_APP_ID değişkeni eksik |
| SteamCMD girişte "Invalid Password" ya da Steam Guard hatası veriyor | config.vdf süresi dolmuştur: 3. adımı tekrarlayın |
| "Failed to set build live" | Dal Steamworks'te yoktur ya da builder hesabında **Publish** izni eksiktir |
| Oyun açılıyor ama klasik (koyu) görünüyor | Kısayola `-stil klasik` parametresi eklenmiş olabilir; `-stil piksel` ile zorlayın |
