# Bus Empire Tycoon (Otobüs İmparatoru): Roblox sürümü

Oyunun Roblox'taki hâli. Roblox'taki adı **Bus Empire Tycoon**, Türkçe adı *Otobüs İmparatoru*. Oyun iki dillidir:
oyuncunun Roblox dili Türkçeyse menüler ve bildirimler Türkçe, değilse İngilizce görünür (`src/shared/Strings.luau`,
`src/client/Ui/Text.luau`). Para birimi iki dilde de dolardır, simge başta: İngilizce `$2,500`, `$12.5K`;
Türkçe `$2.500`, `$12,5 B` (`src/shared/Util/Format.luau`).

* **Tür:** ortak şehirde tycoon. Sunucudaki her oyuncu **gerçek İstanbul haritasında** bir garaj alır. Galeriden
  otobüs alır, haritada iki durağa dokunup hat açar. Otobüsler gerçek sokaklarda yolcu taşır, kasaya para akar.
  Duraklardaki yolcular bütün oyunculara ortaktır; sıralama tablosunda en zengin şirket görünür.
* **Kamera:** oyuncunun karakteri yoktur. Kuş bakışı 3B harita kamerası vardır: kaydırma, yakınlaştırma, döndürme
  ve eğme. Fare, dokunmatik ekran ve oyun kolu desteklenir.
* **Görünüm:** sade, renkli bir toplu taşıma haritası. Kara krem, deniz açık mavi, parklar soluk yeşil, yollar
  beyaz. Simge yapılar ve ağaçlar soluk "kâğıt maket" tonundadır; sıradan binalar kâğıt tonuna %60 çekilir
  (`Style.buildingTint`: duvarlar hafif pastel, çatılar yumuşak kiremit; harita dışındaki kenar halkasının blokları
  da aynı tonda, sınırda renk dikişi yok). Canlı renk hatlarda ve otobüslerdedir: 12 canlı hat rengi (gri ya
  da kahve yok), kendi hatların 1,25 kat kalın (`Style.LINE_OWN_SCALE`). Bütün renkler ve görünüm sabitleri tek
  dosyadadır: `src/shared/Style.luau`.
* **Küçük canlılık:** yakın görünümde (kamera 600 stud'dan yakın) yollarda en çok 15 yumuşak renkli, yassı süs araba
  gezer (yalnız istemcide, hat şeritlerinin altında, dünya haritasında yok; `Controllers/Traffic.luau`,
  `Util/Traffic.luau`). Kendi seferinin "+$" yazısı biraz büyük ve para yeşilidir. Yalnız rebirth'te ve yeni bölge
  açılınca ekranda 1,8 sn'lik kısa bir konfeti patlar (`Controllers/Confetti.luau`, `Util/Confetti.luau`); başka
  hiçbir eylem konfeti atmaz.
* **Harita kenarı:** şehir oynanan alanın sınırında kesilmez. Sunucu haritanın kenar profilini (dört kenarda kara,
  yeşil ve deniz koşuları, kenar boyunca yapı yoğunluğu, sınıra değen yollar; ~2 KB) şehir klasörünün `Outskirts`
  niteliğine yazar; her istemci bundan haritanın çevresine yalnız kendi ekranında bir kenar halkası kurar
  (`src/shared/Util/Outskirts.luau`, `Controllers/Backdrop.luau`): kara, park ve deniz dışarı sürer (kıyılar bant
  bant kıvrılır; uzakta dar kalan şeritler dil gibi incelip biter, yalnız geniş biçimler ufka uzanır), yollar
  dışarıda incelerek zemine karışır, kenarın yapılı yerlerinde ve yol boylarında seyrek alçak bloklar uzaklaştıkça
  azalır, renkler ufka doğru hafif bir pusa yaklaşır. Halka süstür (çarpışma, sorgu, gölge
  yok; ~1 300 parça, en çok 2 500). Kamera odağı harita sınırına ekranda görünen yarı genişliğin %80'inden çok
  yaklaşmaz, uzaklaştıkça merkeze çekilir: kenardaki garajlarda da ilk görünümde ham kenar ya da köşe çıkmaz.
* **Ortak harita:** başka oyuncuların hatları da haritada görünür ama açıkça ikincildir: kendi hatlarının ~%44'ü
  kadar ince, rengi soluk ama renkli (`Style.muteLine`), hep kendi hatlarının altında. Onların otobüsleri de bu soluk şeritlerin üstünden gider.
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
  hatta 3 otobüs, garaj büyütme, 100/1.000/10.000 yolcu, toplam $10 B/$100 B/$1 Mn kazanç; `Config.GOALS`)
  ilerleme çubuklarıyla gösterir. Hedef kendiliğinden tamamlanır (kısa bildirim), ödülü oyuncu "Al" ile ister
  (`ClaimGoal`, bir kez). Alınacak bir ödül varken düğmede rozet yanar. Kayıt sürümü 3: günlük seri, yolcu sayacı
  ve hedefler ömür boyu, gelir sayacı tur başınadır (ileride rebirth'te sıfırlanabilir).
* **Otobüsleri ayarla:** hatlar panelinde her hattın altında bir öneri ("Önerilen: 4 otobüs (+2, $18.000)") ve
  **Otobüsleri ayarla** düğmesi vardır. Öneri hattın yolcu talebinden ve bir otobüsün o hattaki taşımasından
  hesaplanır (`src/shared/Util/FleetPlanner.luau`): durağa dakikada 60 × `PASSENGER_RATE` × ağırlık yolcu gelir, o duraktan
  geçen bütün hatlara bölünür (ortak haritadaki başka oyuncularınki de sayılır: durumdaki `othersA`/`othersB`; durak
  yükseltmesinin yalnız sana gelen ek yolcusu yalnız senin hatlarına), kalabalık uç belirler; bir otobüs bir duraktan dakikada kapasite × 60 / tur
  süresi yolcu alır (tur = 2 × uzunluk / hız + 2 × `DWELL_SECONDS`). İlk dokunuş planı gösterir, ikincisi onaylar:
  önce garajdaki boş otobüsler hatta çıkar, sonra para ve park yeri içinde en iyi değerli modeller alınır (fiyat +
  park yerinin değeri: erken oyunda dolmuş, büyük garajda körüklü), fazlası garaja döner (satılmaz). Hat başına en çok
  `AUTO_FLEET_MAX_PER_LINE` (8) otobüs; talebin `AUTO_FLEET_SLACK` (%10) kadarı açıkta kalabilir. Plan sunucuda
  kayıttan yeniden kurulur (`Systems/AutoFleet`, `AutoFleet` isteği) ve tek seferde uygulanır; onayda plan oyuncunun
  gördüğü bedel kadar parayla kurulur (arada gelen gelir planı pahalılaştırıp onayı boşa çıkarmaz), ikinci basış bir
  şey değiştirmez. Hatlar paneli planları önbellekte tutar: yalnız para değiştiyse bir plan en çok saniyede bir
  yenilenir. Yeni hat açılınca (rehber bittiyse) üstte "Ayarla" düğmeli
  bir öneri çıkar.
* **Garaj binası büyür:** garaj avlusunun arka köşesindeki bina sahibinin garaj seviyesiyle büyür
  (`Config.GARAGE_LEVELS`, `World/Depots.luau`): 1 Kulübe/Shed (tek kapı) → 2 Atölye/Workshop (iki kapı, beşik çatı,
  ofis) → 3 Depo/Depot (üç kapılı hal, ışıklık, saçaklı peron) → 4 İstasyon/Station (saat kulesi) → 5 Otogar/Terminal
  (tonozlu hal, cam cephe, kapıda kemer) → 6 Büyük Otogar/Grand Terminal (sütunlu giriş, kubbeli ikiz kule, bayraklar).
  Bina sunucuda kurulur, herkes görür; çatı ve vurgular sahibin rengi, tabela sahibin adıdır. Bina arsadan taşmaz,
  park bölmelerine girmez (kemer kapının üstünde, otobüs boyundan yüksek); seviye başına 10–64 parça. Boşalan garaj
  kulübeye döner. Garaj panelinden büyütünce panel kapanır, kamera garaja süzülür, sahibin ekranında "<bina> açıldı!"
  yazısı, yerde yayılan altın halkalar ve fanfar çıkar. Panel sonraki binanın adını yazar ("Sonraki: Otogar · 16 park
  yeri"). Kayıt değişmez (seviye zaten `garageLevel`).
* **Durak kartı ve durak yükseltmeleri:** hat seçimi sürmüyorken haritada bir durağa dokununca yanında küçük bir kart
  açılır: durağın adı, şimdi bekleyen yolcu, yoğunluk (beş nokta, bir sözcük, dakikada gelen yolcu), duraktan geçen
  kendi hatların (renk hapları) ve durak yükseltmen (yatay telefonda kart kısalır: iki küçük satır gizlenir, düğmeler
  44 px kalır; kart sol üstteki para hapının ya da sağdaki harita düğmelerinin altına girmez, yanlarına kayar). Boş
  haritaya dokunmak, ✕, Esc ya da bir panel kartı kapatır; hat
  seçimi sürerken durak dokunuşları eskisi gibi seçiciye gider. Yükseltme üç seviyedir: **Bank → Sundurma → Bekleme
  salonu** (`Config.STOP_UPGRADES`, `src/shared/Util/StopUpgrade.luau`). Yükselten oyuncu için durakta ayrı bir yolcu
  akışı doğar (ortak hızın %25 / %50 / %100'ü, en çok 15 / 30 / 60 yolcu birikir); onu yalnız o oyuncunun otobüsleri
  alır, araç önce ortak havuzdan yükseltme yokmuş gibi alır, boş kalan yeri kendi havuzundan doldurur: başka oyuncunun
  yükseltmesi senin yolcunu ne alır ne sana yolcu verir (`Systems/Passengers`). Bu yüzden kart kazancı "en çok +n
  yolcu/dk" diye yazar: otobüslerin ortak havuzdan zaten dolu kalkıyorsa ek yolcu binmez. Bedel durağın ağırlığıyla orantılıdır
  ($2.500 / $4.000 / $10.000 × ağırlık); 500 stud'luk hatta geri ödeme ~6 / ~9 / ~12 dk. Alım `UpgradeStop` isteğiyle
  sunucuda, seviye seviye ve tek adımda olur (oyuncunun bir hattı duraktan geçmeli); "Otobüsleri ayarla" yükseltilmiş
  durağın ek yolcusunu da hesaba katar. Büyüyen simge ve altın kenar yalnız yükseltenin ekranında görünür. Seviyeler
  kayıtta `Profile.stopLevels` (kayıt sürümü 5; eski kayıtta boş başlar. Sürüm, güncellemede eski sürümle açık
  kalan sunucunun bu alanı bilmeden silmemesi için arttı: eski sunucu v5 kaydını yüklemez) ve tur başınadır: rebirth
  `StopUpgrades.reset` / `StopUpgrade.reset` ile sıfırlar.
* **Sesler:** sakin, döngüde çalan bir arka plan müziği (80 sn; kısık sesle yavaşça açılır) ve kısa efektler:
  düğmeye dokunuş, panel açılıp kapanması, satın alma, sefer geliri "dinn"i (en çok 0,6 sn'de bir, sıklaştıkça
  kısılır, perdesi her çalışta biraz oynar), yeni hatta durak çanı, hedef ya da rehber bitince kısa kutlama, hata. Bütün efektler tek ses
  dosyasındadır; istemci parçayı `Sound.PlaybackRegion` ile çalar (`src/shared/Sounds.luau`,
  `Controllers/SoundController.luau`). Harita düğmelerinin altındaki hoparlör düğmesi küçük bir kart açar: müzik ve
  efektler ayrı ayrı açılıp kapanır. Seçim kayıttadır (`SetSetting`, `Profile.settings`, kayıt sürümü 4) ve ömür
  boyudur (ileride rebirth'te de korunur).
* **Robux:** üç oyun geçişi vardır: **2x Gelir**, **Altın VIP Otobüs** ve **Büyük Garaj** (`Config.GAME_PASSES`).
* **Oyuncu getiren oyuncu** (kurallar `src/shared/Util/Growth.luau`, ayarlar `Config`):
  * **Arkadaşını davet et:** sol üstteki hapların en altında küçük bir hap (şehir hapı gibi krem, mercan "iki kişi"
    simgesi, 44 px dokunma hedefi; `Ui/InviteButton.luau`) Roblox'un kendi davet penceresini açar
    (`SocialService:CanSendGameInviteAsync` → `PromptGameInvite`); gönderilemiyorsa küçük bir bildirim çıkar. Davetle
    gelen **yeni** oyuncu (kaydı ilk kez açılan; `PlayerData.isFresh`) $1.000 hoş geldin hediyesi (`INVITE_WELCOME`),
    davet eden $2.500 × (1 + günlük ödülle aynı gelir payı) alır (`INVITE_REWARD`: yeni oyuncuya $2.500, büyük filoya
    en çok $25.000). Davet eden günde en çok 5 arkadaş için ödül alır (`INVITE_DAILY_CAP`); her yeni oyuncu ömründe
    tek bir davet edene sayılır, kendini davet ve ışınlanmayla gelen (şehir yolculuğu, dünya haritası:
    `SourcePlaceId`/`TeleportData` dolu) sayılmaz. Kayıt profilden **ayrı** bir DataStore'dadır
    (`OtobusImparatoru_referrals_v1`; `Systems/Referrals.luau`): `in_<davetli>` (ilk yazan kazanır) ve `q_<davet eden>`
    (günün sayacı ve en çok 30 bekleyen). Davet eden aynı sunucudaysa ödülü hemen, değilse girişinde ya da 2 dakikada
    bir yapılan bakışta alır; sıra boşaltma yazısı başarısızsa ödeme yapılmaz, ödül sırada kalır. Profil sürümü (v6)
    değişmez. `INVITE_ENABLED = false` düğmeyi ve ödülleri kapatır.
  * **Roblox grubu:** `Config.GROUP_ID` (0 = grup yok: kart gizli, hiç sorgu yok). Ayarlıysa sunucu girişte ve
    Mağaza'daki grup kartının "Katıl" düğmesinden sonra (`GroupService:PromptJoinAsync`, ardından `CheckGroup` isteği;
    hız sınırı ve oyuncu başına 10 sn bekleme; bekleme içindeki istek bitince bir kez sorulur) üyeliği sorar
    (`GroupService:GetGroupsAsync`, yedek `IsInGroupAsync`; `Systems/Group.luau`). Üyeye kalıcı +%5 sefer geliri (`GROUP_BONUS`): 2x geçişi × rebirth çarpanıyla çarpılır
    (ör. 2x + 1 rebirth + grup = ×3,15). Şirket hapında "grup +%5" yazar, kart "Üyesin ✓" olur.
  * **Rozetler:** `Config.BADGES` (hoş geldin, ilk hat, milyoner $1.000.000, ilk rebirth, dünya gezgini; numara 0 =
    kapalı). Sunucu koşulu sağlanan rozeti oturumda bir kez dener: `UserHasBadgeAsync`, sonra `AwardBadge` (3 deneme,
    artan bekleme), hepsi ayrı iş parçacığında (`Systems/Badges.luau`). Simgeler ve TR/EN ad ve açıklamalar
    `store/badges/` altında (`python3 tools/make_badges.py`). Rozetler Creator Hub'da oluşturulunca numaraları
    `Config.BADGES`'e yazılır.
* **Şehirler:** her sunucu tek bir şehir çalıştırır. Herkese açık sunucular varsayılan şehri (İstanbul), öteki
  şehirler ayrılmış sunucuları çalıştırır: Türkiye'nin on şehri (İstanbul, Ankara, İzmir, Antalya, Bursa, Konya, Adana,
  Gaziantep, Kayseri, Samsun), dünya şehirleri (New York, Tokyo, Dubai, Rio de Janeiro) ve Avrupa şehirleri (Berlin,
  Paris, Londra, Roma). Yerlerin kaydı `src/shared/Cities.luau`'dadır: her yerin bir türü (`kind`: `"city"` ya da
  dünya haritası için `"world"`), adı (TR/EN), ülkesi ve veri klasörü vardır. Başlangıç şehirleri `Cities.START` (18
  şehrin hepsi, seçim kartında önce Türkiye), rebirth'lerin açtığı bölgeler `Cities.REGIONS` (Avrupa, Doğu Avrupa,
  Çin, Japonya, Kuzey Amerika).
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
* **Dünya haritası (şehirlerarası):** tek bir ayrılmış sunucu türü (`Cities.WORLD`, kaydında `kind = "world"`; açık
  sunucular `OtobusImparatoru_open_world`). Beş bölge (`src/server/RegionData/<Bölge>/`) gerçek yerlerinde üst üste
  kurulur (`Util/RegionLoader.luau`: çözme, komşu bölgelerin ortak geçit düğümlerini birleştirme, ±25 000 stud):
  ~37 bin düğümlük tek yol ağı, bölgelerin şehirleri durak (ad TR/EN, nüfus ağırlığı), büyük şehirlerin yanında 16
  sade garaj. İstemciye yalnız bölge özetleri (`RegionMeta`, ~51 KB) gider; duraklar ondan hesaplanır.
  * Çizim (`World/WorldMap.luau`, ~25–30 bin parça): deniz levhaları, 16 stud'luk kaba araziden dikdörtgenler
    (bölgelere ait kara krem, öteki kara gri; `Region` niteliği), ülke sınırları ince, bölge kenarları kalın çizgi,
    otoyollar sadeleşmiş şeritler (ana hat geniş beyaz, öteki otoyol ve ana yol ince, feribot mavi), şehirler nüfusla
    büyüyen lekeler. Kıyı çizgisi parça bütçesi için çizilmez (kara ve deniz zaten ayrı renk). Kamera 320–11 000 stud.
  * Oynanış: hat yalnız oyuncunun açtığı bölgelerin şehirleri arasında açılır (sunucu denetler; kayıttaki kilitli hat
    yüklemede kapanır, ruhsat iade edilir). Yalnız şehirlerarası otobüsler (`Config.COACHES`: Bölgesel $3.500 / 18
    kişi / 30 stud/sn, Şehirlerarası $30.000 / 46 / 36, İki Katlı $140.000 / 78 / 42) satılır; şehir otobüsleri
    dünyada, koçlar şehirde satılmaz. Bilet `Config.WORLD` (taban $6 + stud başına $0,032: Paris–Berlin ~$76), ruhsat
    $500 + $0,4/stud, yolcu gelişi 2/sn × şehir ağırlığı (en çok 80), durakta 4 sn; durak yükseltmeleri ×3 bedel.
    Paris–Berlin seferi ~75 sn. Aynı oyun süresinde dünya turunun kazancı son şehir turununkinin ~1,8–2,6 katı
    (20–60. dakika; rebirth çarpanından ayrı; `tests/run.luau` denetler). Etkin haritanın kuralları `Shared/Rules`.
  * Garajdan hattın şehrine karayolu yoksa (başka kıta) koç hattın ilk şehrinde başlar.
  * Dünya sunucusu en çok 8 oyuncu alır (`Travel.WORLD_MAX`: herkesin açık olduğu Avrupa'daki garaj sayısı); fazlası
    kilitli bölgede garaj alırdı. Aracı olmayan oyuncu, ruhsattan sonra geçişsiz en ucuz aracı (`Config.starterPrice`:
    şehirde $2.500, dünyada $3.500) alamayacağı hattı açamaz (`Economy.strandsFleet`; sunucu ve hat seçici): rebirth
    sonrası $5.000 ile dünyada ~2 500 stud'dan uzun ilk hat oyuncuyu ertesi günün ödülüne dek kilitlerdi. Yönetici
    yolculuğunda (şehir ↔ dünya) o haritada çalışmayan araçlar yüklemede satılır (satış bedeli iade).
  * İstemci: şehir simgeleri kıta ölçeğinde büyür (`Style.stopSize`, 6–110 stud); şehir yazıları bölgesindeki
    sırasına göre bantlanır (~1 700 stud'dan yakında hepsi, ~3 800'e dek her bölgenin ilk 12'si, ~7 000'e dek ilk 6'sı,
    uzakta ilk 3'ü). Kilitli bölgenin karası, şehir lekeleri ve durak simgeleri yalnız o oyuncunun ekranında soluk
    gri, şehirlerinin ortasında "🔒 Çin · Rebirth ile açılır" tabelası (yakın görünümde gizli;
    `Controllers/RegionShade.luau`). Şehir kartı nüfusu ve bölgeyi yazar ("9,9 Mn nüfus · Avrupa"), kilitli şehirde
    yükseltme yerine kilit, bekleyen yolcu ve yoğunluk yazmaz; hat seçici kilitli şehre "rebirth ile açılır" der. Sol üstte şehir hapı
    "Dünya Haritası · ×2,0" (çarpan hep bir ondalıklı) ve altında yol lejantı (otoyol, ana yol, feribot, kilitli;
    `Ui/WorldLegend.luau`).
* **Rebirth:** alt çubuktaki **Rebirth** paneli (ya da üstteki şehir hapı) bu turun sefer kazancını eşiğe göre
  gösterir. Eşik `Config.REBIRTH_BASE` ($400 B, olağan oyunla ~1 saat), her rebirth'te `REBIRTH_GROWTH` (×3) katı.
  * İki adımlı onaydan sonra para, otobüsler, hatlar, garaj seviyesi ve durak yükseltmeleri sıfırlanır; bırakılan
    garajın binası kulübeye döner, oyuncunun durak havuzları boşalır.
  * Kalıcı gelir çarpanı `1 + 0,5 × rebirth` olur; yalnız sefer gelirine uygulanır (2x Gelir geçişiyle çarpılır).
  * 1. rebirth Avrupa'yı kendiliğinden açar. Sonraki her rebirth'te oyuncu seçim kartından kilitli kalan bölgelerden
    birini seçer (`ChooseRegion`; seçene dek kart açık kalır). Hepsi açıksa rebirth yine yapılır: "yeni bölgeler
    yakında".
  * Korunanlar: geçişler, ayarlar, rehber, günlük seri, toplam kazanç, yolcu sayacı, hedefler.
  * Ardından oyuncu nerede oynayacağını seçer: başlangıç şehirlerinden biri ya da (en az bir bölge açıksa) dünya
    haritası.
  * Arayüz: Rebirth paneli rebirth'in açacağı yeri küçük bir dünya kartıyla gösterir (ilk rebirth "Avrupa haritası
    açılır", sonrakiler "Yeni bölge seç"). Bölge seçim kartında Avrupa dışındaki her bölge bir satırdır: bölgenin
    dünyadaki yerini gösteren küçük harita (`Ui/RegionMap.luau`, `Shared/RegionSketch.luau`: sınırlar ve en kalabalık
    şehirler; `tools/region_sketch.py` üretir), ad, "🔒 Kilitli · 36 şehir" ya da "✓ Açık"; satıra dokunup alttaki
    "Çin bölgesini aç" ile onaylanır. Yer seçim kartında en üstte "Şehirlerarası: 🌍 Dünya Haritası · 2 bölge",
    altında şehirler öbek öbek (Türkiye, Dünya, Avrupa; `Cities.group`) iki sütunlu ızgarada. Kartlar 844×390 ve
    390×844 ekranlara sığar, bütün düğmeler en az 44 px.
  * Yönetici paneli (yalnız sahip; `Systems/Cheats.luau`): `rebirth` (eşiksiz), `unlock` (bütün bölgeler), `world`
    (dünya sunucusuna git), `city <kimlik>`. Panelde düğmeleri: Hemen rebirth, Bütün bölgeleri aç, Dünya Haritası'na
    git, Şehre git… (başlangıç şehirlerinin listesini açar).
  * Kurallar `Util/Rebirth.luau`'da, sunucu tarafı `Systems/Progress.luau`'da. Kayıt sürümü 6: `cityId`,
    `rebirths`, `regions`, `runEarned`, `pick` (`"region"`: bölge seçimi bekliyor; v5 → v6 geçişi). Dünya
    haritasının oyuncusunun `cityId`'si `"world"`, hatları bölge şehirlerinin kimlikleriyle. Eski oyuncular İstanbul'daki ilerlemesiyle sürer, durak
    yükseltmeleri (v5) korunur.

* **Sen yokken kazanç** (`Systems/Offline.luau`, kurallar `Util/Offline.luau`, ayarlar `Config.OFFLINE`): oyuncu
  dönünce son ölçülen sefer gelirinin **üçte biri** kadar kazanç, en çok **8 saat**; 5 dakikadan kısa ayrılık
  kazandırmaz.
  * Hız sunucuda ölçülür: yerleşik oyuncunun sefer geliri dakikada bir (`SAMPLE_SECONDS` 60) örneklenir, üstel
    ortalamaya (`SMOOTHING` 0,15) katılır. Yerleştikten sonraki ilk 2 dakika (`WARMUP_SECONDS`) sayılmaz. 2x bileti ve
    arkadaş bonusu ölçüden ayrılır. Hız, sahip olunan otobüslerin kuramsal en çoğunu (her ayak tam dolu; hat seviyesi
    ve kalıcı çarpanlar dahil) aşamaz. Otobüsü kalmayan oyuncunun (rebirth) hızı sıfırlanır.
  * Saat hep sunucunun `os.time()`'ı: her örnekte ve çıkışta `offline.seen` yazılır. Hız kayıttadır, şehirler ve dünya
    haritası arasında sürer.
  * Dönüşte ortada küçük kart: "Sen yokken otobüslerin $X kazandı" ve tek düğme **Al** (`ClaimOffline`). Alınmazsa
    90 sn sonra (`AUTO_CLAIM_SECONDS`) ya da çıkışta kendiliğinden kasaya geçer; kaybolmaz. Bu para bu turun
    kazancına (rebirth eşiği), toplam kazanca ve sıralamaya yazılmaz. Kart açıkken günlük ödül kartı ve ipucu bekler.
  * Sonraki işler için `Offline.claimed` sinyali (oyuncu, tutar, kendiliğinden mi); `offline.claims` alım sayısıdır.
* **Süreli 2x Gelir Bileti** (`Systems/Boost.luau`, `Systems/Products.luau`, kurallar `Util/Boost.luau`): Robux ile
  15 dk / 1 sa / 4 sa (`Config.BOOSTS`). Sefer gelirini ×2 yapar; 2x Gelir geçişi, rebirth, grup ve arkadaş
  bonusuyla çarpılır.
  * Süre yalnız oyuncu kendi şehrinde oyundayken azalır; süreler birikir; kayda yazılır (yeniden giriş ve yolculuk
    sonrası sürer). Satın alma 24 saati (`BOOST_CAP_MINUTES`) aşacaksa düğme "Dolu".
  * Para hapında gelirin yanında "2x 14:32". Mağaza'da geçişlerin altında bilet kartı: üç düğme, fiyat
    `GetProductInfo`'dan.
  * `ProcessReceipt`'in tek sahibi `Systems/Products.luau`; yeni ürünler `Products.register` ile eklenir. Oyuncu
    sunucuda değilse ya da kaydı yüklenmediyse `NotProcessedYet`. Alım numarası kayıttaki listeye (`receipts`, en çok
    50) yazılır, ürün bir kez verilir. `PurchaseGranted` yalnız kayıt yazıldıktan sonra döner.
* **Arkadaşla oyna** (`Systems/Friends.luau`): aynı sunucudaki her Roblox arkadaşı sefer gelirine **+%10**, en çok
  2 arkadaş (+%20; `Config.FRIEND_BONUS`, `FRIEND_MAX`). Arkadaşlık `IsFriendsWith` ile (pcall) bir kez sorulur ve
  önbelleğe alınır; giriş ve çıkışta yenilenir. Şirket hapı " · arkadaş +%10" yazar, arkadaş gelince bildirim çıkar.
* **Hat seviyesi** (`Util/LineLevel.luau`, `UpgradeLine`): Normal → Hızlı (+%25 bilet) → Ekspres (+%60) → VIP
  Hat (+%100) (`Config.LINE_LEVELS`). Bedel hattın biletiyle ölçeklenir: bilet × 600 / 1.500 / 3.500, $50'ye
  yukarı yuvarlı (500 stud'luk hat, bilet $19: $11.400 / $28.500 / $66.500). Hatlar panelinde her satırın sağ
  üstünde seviye düğmesi (ilk dokunuş bedeli gösterir, ikincisi yükseltir). Seviye hatla kaydedilir. Hat kapanınca
  ve rebirth'te gider. Ekonomi modeli seviyeli oyunda da ilk rebirth'ü 45–75 dakikada tutar (`tests/run.luau`).
* **Gelir çarpanları** tek yerde (`Systems/Income.luau`): kalıcı (2x geçişi × rebirth × grup) × anlık (arkadaş × 2x
  bileti); hat seviyesi hattın kendi çarpanıdır (BusSim ayrıca çarpar).
* **Kayıt:** yeni alanlar (`offline`, `boostLeft`, `receipts`, hatlarda `level`) sürüm 6'ya eklenen isteğe bağlı
  alanlardır. Sürüm artmadı: eski sunucu (geri alınan yayın) bilmediği alanları okumaz, kayıtta da tutmaz. Böylece
  oyuncu kilitlenmez; yalnız bu alanlar sıfırlanır. Sürüm 7'ye geçseydik eski sunucu kaydı "yeni sürüm" diye
  reddederdi.
* **Yönetici paneli:** `away [sn]` (varsayılan 2 saat yokmuş gibi kazanç; hız ölçülmediyse kuramsal en çoğun yarısı),
  `boost [dk]` (ücretsiz bilet, varsayılan 15), `boostoff`, `friends [n]` (arkadaş sayısını zorla; sayısız:
  0 → 1 → 2 → gerçek). Panelde düğmeleri: "2 sa yokmuş gibi", "+15 dk 2x bilet", "2x bileti bitir",
  "Arkadaş bonusu: sıradaki".
* **Günlük görevler** (`Systems/Quests.luau`, kurallar `Util/Quests.luau`, ayarlar `Config.QUESTS`): her UTC
  günü 3 görev, oyuncu numarası ve günden (Park–Miller) her sunucuda aynı seçilir: iki akış görevi ("N yolcu taşı",
  "N sefer tamamla", "Seferlerden $X kazan") ve bir iş görevi ("Bir hatta 3 otobüs çalıştır", "Bir durağı yükselt",
  "Yeni bir hat aç", "Bir hattın seviyesini yükselt"; yapılamayacak olan çıkmaz). Al-sat döngüsüyle dolan görev yok.
  Hedefler o anki filoya göre: yolcu = otobüs × 100 (50–5.000), sefer = otobüs × 15 (10–600), kazanç = ölçülen
  dakikalık gelir × 15 ($2.000'den), iki anlamlı basamağa yuvarlı. Ödül görev başına $1.000, üçü de bitince bonus
  $1.500; ikisi de günlük ödül gibi gelir payıyla × (1 + gelir / 20.000, en çok ×10). Ödüller seferden kazanılmış
  sayılmaz (rebirth eşiği, toplam kazanç ve sıralama dışı). İlerlemeyi sunucu sayar (`Lib/Activity.luau`).
  Gün dönünce tamamlanıp alınmamış ödüller kaybolmaz ve kendiliğinden de ödenmez: "Dünden kalan görev ödülü"
  satırından **Al** ile alınır (`ClaimQuest("owed")`). Hedefler panelinin en üstünde, günlük kartın altında
  gösterilir; 12 ömürlük hedefin bölümü "Gizle/Göster" ile kapanır (telefon boyu). Ekonomi modeli: görevlerle de ilk
  rebirth 45–75 dakika.
* **Haftalık sıralama** (`Systems/Weekly.luau`, kurallar `Util/Weekly.luau`, ayarlar `Config.WEEKLY`): her ISO
  haftası (UTC Pazartesi) için ayrı OrderedDataStore (`OtobusImparatoru_week_YYYYMMDD`), değer oyuncunun o haftaki
  sefer geliri (tam sayı; UpdateAsync büyük olanı tutar). Yazma oyuncu başına en çok 5 dakikada bir ve çıkışta,
  bütçe azsa ertelenir; her sunucu ilk 100'ü 3 dakikada bir okur. Hedefler panelindeki "Bu hafta" kartı ilk 10
  şirketi ("<görünen ad> Turizm"; oyuncunun yazdığı metin yok), oyuncunun kazancını ve sırasını (ilk 100'ün dışında
  "100+") gösterir. Hafta bitince ilk 10'a $25.000 / $15.000 / $10.000 / 7 × $5.000 (× gelir payı); ödül bir kez
  verilir: hafta bitip son yazılar için 10 dk beklendikten sonra oyuncu oyundaysa hemen, değilse bir sonraki
  girişinde (`Profile.weekly.check/prior/rewarded`). Bakılmamış bir hafta yeni haftanın kontrolüyle ezilmez: en çok
  iki hafta sırayla bekler, önce eskisi çözülür.
* **Kod kutusu** (`Systems/Codes.luau`, kurallar `Util/Codes.luau`): ses menüsünde "Kod gir". Kodlar
  `Config.CODES` (`money`, `boostMinutes`, `expires`); büyük-küçük harf ve boşluk fark etmez, Türkçe İ/ı = I. Her
  kod hesap başına bir kez (`Profile.codes`, en çok 100). Hız sınırı 3 sn'de bir (en çok 3 art arda). Tohum kodlar:
  **OTOBUS** ($1.500) ve **IMPARATOR** (5 dk 2x bileti; bilet doluysa kod harcanmaz). Not: `Config` istemciye de
  gider; gizli kod gerekiyorsa listeyi sunucuya taşıyın. Ekonomi notu: iki tohum kodu hemen kullanan yeni oyuncunun
  ilk rebirth'ü de 45–75 dk içinde kalmalı (`tests/run.luau`, "both codes"); kodları büyütürseniz bu deneme uyarır.
* **Kayıt (ek 2):** `quests`, `weekly`, `codes` de sürüm 6'ya eklenen isteğe bağlı alanlardır (aynı gerekçe). Geri
  alınan yayında bunlar sıfırlanır: bugünün görevleri yeniden kurulur, haftalık sayaç sıfırlanır (depodaki değer
  küçülmez) ve kullanılmış kodlar unutulur (kod yeniden kullanılabilir).
* **Yönetici paneli (ek 2):** `quests` (görevleri baştan kur), `questsdone` (hepsini tamamla), `board` (haftalık
  kazancı hemen yaz, listeyi yeniden oku), `weekreward [n]` (geçen haftayı n. bitirmiş gibi ödül), `codes`
  (kullanılmış kodları unut). Panelde aynı adlı düğmeler.
* **Yoğun saat** (`Systems/RushHour.luau`, kurallar `Util/Rush.luau`, ayarlar `Config.RUSH`): sunucu çapında ortalama
  12 dakikada bir (± 2 dk), üstünden en az bir hat geçen bir durakta 3 dakika boyunca ortak yolcu gelişi 2 katı
  (`Systems/Passengers.setRush`). Durağın bekleyen sınırı (`PASSENGER_CAP`) yine geçerli.
  * Durak ağırlıklı rastgele seçilir: puan = durağın ağırlığı × (1 + üstünden geçen hat, en çok 4). Az önceki durak,
    başka aday varsa seçilmez. Uygun durak yoksa 60 sn sonra yeniden bakılır.
  * Olay `ReplicatedStorage` niteliği `RushStop` ile herkese gider; geç gelen de halkayı görür.
  * İstemci (`Controllers/RushHour.luau`) üstte kısa bir bildirim gösterir: "Yoğun saat: <durak>!" ve **Göster**.
    Göster paneli kapatır ve kamerayı durağa götürür (260 stud). Durakta vurgu renginde ince, nabız gibi atan bir halka
    durur (rehber halkasıyla aynı biçim: 2 px çizgi, 44 px'ten 70 px'e büyüyüp söner, 1,4 sn).
  * Ses menüsünde yeni satır **Yoğun saat** (Açık/Kapalı) bildirimi susturur (`settings.rush`, varsayılan açık).
    Halka yine görünür. Bildirim yalnız oyuncu kendi şehrinde oynarken ve rehber bittiyse çıkar.
* **Hepsini ayarla** (`AutoFleetAll`, `FleetPlanner.runAll` ve `planAll`): Hatlar panelinin üstünde (hat varsa) bir
  düğme. Bütün hatlara sırayla kendi "Otobüsleri ayarla" planı uygulanır.
  * 1. tur parasızdır ve yalnız hattı tam karşılayan planlar uygulanır: fazlalıklar garaja döner, garajdaki boş
    otobüsler talebi tek başına karşıladıkları hatta çıkar. Sonraki turlar parayla (en çok 3 tur).
  * İlk dokunuş planı bildirimle yazar ("Hepsini ayarla: 3 hat · +4, $18.000 · 2 garaja. Onaylamak için yeniden
    dokun.") ve düğme "Onayla · $18.000" olur. 5 sn içinde ikinci dokunuş onaylar.
  * Sunucu planı kayıttan yeniden kurar; gösterilen bedelden ve kasadan fazla harcamaz. Sonuç tek bildirimle gelir
    ("Bütün hatlar ayarlandı (3 hat): …").
* **Otomatik** (`Systems/Dispatch.luau`, kural `FleetPlanner.dispatch`, ayarlar `Config.AUTO_DISPATCH`): Hatlar
  panelindeki anahtar (varsayılan kapalı, kayıtta `settings.auto`).
  * Açıkken 3 dakikada bir (açılınca ilk kez 15 sn sonra) en çok eksiği olan hatlara en çok 3 otobüs geçer: önce
    garajda boş bekleyenler, yoksa talebin 1,25 katından fazlasını taşıyan (en az iki otobüslü) hatlardakiler.
  * Para harcamaz, otobüs almaz ya da satmaz. Oyuncunun son 60 sn içinde elle dokunduğu otobüse dokunmaz: aldığı,
    hatta verdiği, garaja çektiği ya da "Otobüsleri ayarla"/"Hepsini ayarla" ile değişen otobüs (`Lib/BusTouch.luau`).
  * Taşıma olunca tek kısa bildirim: "Otomatik: 2 otobüs kalabalık hatlara geçti."
  * Yerleşim: geniş listede (≥ 700 px) iki öğe başlık satırında, "+ Yeni hat"ın solunda durur ("Hepsini ayarla"
    160×44, "Otomatik" 190×44). Dar ekranda başlığın altında ayrı bir satırdır; liste 50 px aşağı kayar.
* **Deneyim bildirimleri** (`Systems/Reminders.luau`, `Controllers/NotifyOptIn.luau`, kurallar `Util/Reminder.luau`,
  ayarlar `Config.NOTIFY`). **`Config.NOTIFY.templateId` boşken her şey kapalıdır:** izin sorulmaz, MemoryStore'a
  yazılmaz, istek gitmez, döngü çalışmaz. Açmak için sahibin adımları aşağıda ("Deneyim bildirimleri").
  * İzin: oyuncunun ilk "sen yokken" alımından sonra bir kez sorulur (`Profile.notifyAsked`). Roblox'un kendi
    penceresi açılır (`ExperienceNotificationService`, pcall). "Hayır" diyen oyuncuya bir daha sorulmaz.
  * Kuyruk: izni sorulmuş, ölçülmüş bir geliri ve otobüsü olan oyuncu çıkınca, "sen yokken" kazancının dolacağı an
    (çıkış + 8 sa) MemoryStore sıralı haritasına (`OtobusImparatoru_notify`) yazılır. Oyuncu herhangi bir sunucuya
    dönünce kaydı silinir.
  * Gönderim: her sunucu dakikada bir vadesi gelen en çok 20 kaydı alır. Kaydı önce kendine ayırır (iki sunucu aynı
    bildirimi göndermesin), oyuncu oyundaysa ya da bugün bildirim aldıysa siler. Değilse Open Cloud isteğini
    (`POST /cloud/v2/users/{id}/notifications`) `HttpService` ile yollar; anahtar `HttpService:GetSecret` ile okunur,
    kodda yoktur. Oyuncu başına günde en çok 1 bildirim. Geçici hatada (429, 5xx) en çok 3 deneme, 10 dk arayla.
  * Metin, sahibin Creator Hub'da yazdığı bildirim metnidir. Oyun yalnız hangisinin gideceğini seçer.
* **Kayıt (ek 3):** `notifyAsked` ile ayarlardaki `rush` ve `auto` da sürüm 6'ya eklenen isteğe bağlı alanlardır
  (aynı gerekçe). Geri alınan yayında bunlar varsayılana döner (izin bir kez daha sorulabilir, Otomatik kapanır).
* **Yönetici paneli (ek 3):** `rush` (yoğun saati hemen başlat), `dispatch` (otomatik dağıtımı bir kez çalıştır;
  anahtar kapalı olsa da), `notify` (bildirimler açıksa izin penceresini yeniden aç ve kendine hemen bir deneme
  bildirimi gönder; kapalıysa yalnız "kapalı" der). Panelde düğmeleri: "Yoğun saati başlat", "Otomatik dağıtımı
  çalıştır", "Bildirim denemesi".
* **Terminalim** (`Systems/Terminal.luau`, kurallar `Util/Terminal.luau`, katalog `TerminalCatalog.luau`): haritada
  her terminalin (garaj binası) üstünde ekranda hep aynı boyda kalan küçük bir rozet durur
  (`Controllers/TerminalMarkers.luau`).
  * Rozet: beyaz yuvarlak içinde terminal simgesi, çevresinde sahibin renginde halka. Kendi terminalin 44 px (4 px
    halka, altında "Terminalim" yazısı), başka şirketinki 38 px, boş terminal 34 px soluk gri. Dokunma alanı en az
    48 px. Kamera yakınken (şehirde 260, dünyada 700 stud'dan yakın), hat seçimi sürerken ve yakın bakışta gizlidir;
    yakındaki durak simgesini örtmesin diye ekranda en çok 90 px kenara kayar.
  * Kendi rozetine, kendi terminal binana ya da garaj panelindeki **Terminalim** düğmesine dokununca kamera terminale
    0,7 sn'de yumuşakça iner (`Camera.orbit`: 40° eğim; sürükleyerek çevresinde döndürülür, yakınlaştırılır; kaydırma
    binanın yakınında kalır). Bina, panelin dışında kalan alanın ortasına sığar (telefon dönünce yeniden sığar). Sağda
    (dikey telefonda altta) **Terminalim** paneli açılır (`Ui/TerminalPanel.luau`), bu sırayla: 12 renk + Otomatik
    (ücretsiz), 3 cephe stili (Klasik, Modern, Tarihî; ücretsiz), 6 süs ($2.000–$50.000, bir kez alınır), en sonda
    seviye ve "Büyüt". Yakın bakışta alt çubuk, harita düğmeleri ve para hapı gizlenir; "Haritaya dön", ✕ ya da Esc
    önceki görünüme döndürür. Başka şirketin rozeti aynı yakın bakışı yalnız okunur küçük bir kartla açar (ad,
    seviye, stil, süs sayısı).
  * Sunucu (`TerminalSetColor`, `TerminalSetStyle`, `TerminalBuyDecor`; saniyede 2 istek, en çok 4 birikir) seçimi
    doğrular, süs parasını önce harcar, sonra kayda yazar; alınmış süse para alınmaz. Görünüm binaya
    `WorldApi.setGarageLook` ile her değişimde ve garaj verilince uygulanır. Garaj modelinde sahibin numarası, adı ve
    rengi nitelik olarak durur (`OwnerUserId`, `OwnerName`, `OwnerColor`; boş garajda 0 ve "").
  * Seçim ömür boyudur: rebirth'te ve QA sıfırlamasında kalır, yeni garaja yeniden uygulanır. Yönetici komutu
    `terminal` (panelde "Terminalim'i sıfırla") Terminalim'i varsayılana döndürür.
  * **Kayıt (ek 4):** `terminal = { color, style, decor }` sürüm 6'ya eklenen isteğe bağlı bir alandır (sürüm
    artmaz). Okurken temizlenir: renk 0..12, stil 1..3 tam sayı, süsler yalnız katalogdaki anahtarlar, tekrarsız,
    katalog sırasıyla (en çok 64 öğe okunur). Geri alınan yayında yalnız Terminalim varsayılana döner (aynı gerekçe).

Kod bir [Rojo](https://rojo.space) projesidir. Harita, yollar, binalar, duraklar, garajlar ve otobüsler açılışta
koddan kurulur. Dışarıdan model ya da görsel yüklemek gerekmez.

## Klasörler

| Yol | Roblox'taki yeri | İçerik |
|---|---|---|
| `src/shared` | ReplicatedStorage/Shared | Türler, ayarlar (`Config`), görünüm (`Style`), yer kaydı (`Cities`), etkin şehrin sabitleri (`City`), yol bulma, ekonomi, rebirth ve eşleştirme kuralları, otobüs modelleri |
| `src/server/Data` | ServerScriptService/Server/Data | Şehirlerin verisi (18 şehir, `tools/roblox_cities.py`): `Meta` (yalnız etkin şehrinki istemciye kopyalanır) ve yol ağı, arazi, bina parçaları |
| `src/server/World` | ServerScriptService/Server/World | Şehri kuranlar: düz harita zemini ve deniz (`Terrain`), yollar, köprüler, garajlar, duraklar, ünlü yapılar, binalar, ağaçlar, ışık |
| `src/server/Systems` | ServerScriptService/Server/Systems | Kayıt (DataStore oturum kilidi), garajlar, hatlar, filo, yolcular, otobüs simülasyonu, geçişler, ilk dakika rehberi, günlük ödül ve hedefler, şehirler arası yolculuk, rebirth |
| `src/client/Controllers` | StarterPlayerScripts/Client | Kamera, haritada durak seçimi, hat şeritleri, otobüs ve durak çizimi, kazanç efektleri, sesler, ana arayüz |
| `src/client/Ui` | StarterPlayerScripts/Client/Ui | Paneller (hatlar, filo, garaj, galeri, hedefler, geçişler, rebirth), hat kurma akışı, rehber kartı, günlük ödül kartı, şehir kartı, ses kartı, tema, metinler |
| `tests/run.luau` | — | Saf testler (Roblox'suz): ekonomi, yol ağı, bütün şehirlerin verisi, yer kaydı, rebirth kuralları ve ilk rebirth süresi, eşleştirme, ses bölgeleri ve ayarlar |
| `tests/sim` | — | Sahte Roblox (`Roblox.luau`) üstünde sunucu ve istemcinin baştan sona denemesi (`main.luau`) ve öteki şehirlerin sunucu açılışları (`boot.luau`) |
| `tools/` | — | Şehir verisi üretici, ses üretici, sahte Roblox paketleyici, harita resmi çizici, mağaza görseli üretici, Open Cloud yardımcısı |
| `assets/audio` | — (Open Cloud ile yüklenir) | Oyunun iki ses dosyası (efektler, müzik) ve efekt bölgeleri (`sounds.json`) |
| `store/` | — | EN/TR oyun simgesi, tanıtım görselleri (`thumbnails/`), TR/EN açıklama metinleri, rozet simgeleri ve adları (`badges/`) |

## Denetimler (CI)

`.github/workflows/roblox.yml` her değişiklikte şunları çalıştırır:

1. **StyLua** (biçim), **Selene** (lint), **luau-lsp** (katı tip denetimi)
2. **Saf testler** (`luau tests/run.luau`)
3. **rojo build**: `OtobusImparatoru.rbxl`
4. **Canlandırma** (`tools/sim_bundle.py` + `luau tests/sim/main.luau`): oyun sahte bir Roblox API'si üstünde
   baştan sona çalışır. Şehir kurulur, bir oyuncu katılır, garaj alır, hat açar, otobüs alır, seferler yapılır, kayıt
   ve yeniden giriş denenir. İkinci bir oyuncu hat açar: ilk oyuncunun ekranında soluk şeridi ve otobüsü denetlenir. Arayüz düğmeleri ve kamera girdileri de denenir. Sesler: çalan her efektin bölgesi, gelir sesinin seyreltilmesi, müzik ve efektlerin
   ses kartından kapatılması ve kayıtta kalması denetlenir. "Otobüsleri ayarla" gerçek bir hatta basılır: otobüs sayıları, para ve gerçek tur süresi
   tahminle karşılaştırılır. Garaj binası her seviyede kurulur; her seviyede büyüdüğü, arsadan ve park bölmelerinden
   taşmadığı, panelden büyütmede kameranın garaja gittiği ve kutlamanın çıktığı denetlenir. Rebirth akışı (eşik, iki
   adımlı onay, sıfırlanan ve korunan alanlar; durak yükseltmeleri ve garaj binası da sıfırlanır, şehir kartı,
   telefon boyu ekranda şehir kartı, başarısız ve başarılı ışınlanma, "Burada devam et") ve başlangıç şehri seçimi de
   denenir. Kayıt göçleri: v4 ve v5 (durak yükseltmeli) kayıtlar v6'ya taşınır, v7 kaydı silinmeden reddedilir.
   Davet, grup ve rozetler: davet hapı ve davet penceresi, davetle gelen yeni oyuncu ve aynı sunucudaki davet eden,
   yeniden giriş ve silinen kayıtta tekrar ödül yok, kendini davet ve ışınlanmayla gelen ödülsüz, çevrimdışı davet
   edenin günlük sınırlı sırası girişte alınır; grup kapalıyken kart gizli ve sorgu yok, "Katıl"dan sonra üyeye ×1,05,
   art arda istek sorgu yapmaz; rozetler numarası 0 iken hiç, numara yazılınca koşulu sağlananlar oturumda bir kez
   (geçici hatada yeniden denenir), sahip olunan yeniden verilmez.
   Ayrıca parça bütçeleri denetlenir (şehir en çok 56 000 parça, bütün garajlar en üst seviyedeyken en çok 57 000;
   istemcinin kenar halkası en çok 2 500, süs ve harita dışında). Ardından `tests/sim/boot.luau` öteki
   şehirlerin ayrılmış sunucu açılışlarını ayrı süreçlerde dener (kayıttan, TeleportData'dan, başka yerden gelen
   TeleportData'yı yok sayma, bozuk kayıtta varsayılan şehre dönüş): şehir niteliği, istemciye giden tek özet, karadaki
   simge yapılar, parça bütçesi, nabız, kenar halkasının o şehrin kenar profilinden kurulması, oyuncunun yerleşmesi,
   durak kimliklerinin istek kapısından geçmesi, araç alıp hat açması ya da kendi şehrine ışınlanması. Her denemenin
   son satırı `SONUÇ: BAŞARILI` ya da `SONUÇ: BAŞARISIZ` olur. Bu adım bilgilendiricidir (düşse de iş kırmızı olmaz);
   sonucu `STATUS` dosyasının `sim=` satırındadır.

Bütün çıktılar tek commit'lik **`roblox-build`** dalına konur: `STATUS`, `OtobusImparatoru.rbxl`, `stylua.patch`
(biçim farkı varsa), `selene.log`, `types.log`, `tests.log`, `rojo.log`, `sim.log`, `sim-world.txt.gz`
(dünyanın parça dökümü) ve `sim-showcase.txt.gz` (birkaç hat ve aracın çalıştığı vitrin anının dökümü). Ağı kısıtlı bir ortamdan şöyle alınır:

```sh
git fetch origin roblox-build
git show origin/roblox-build:STATUS
git show origin/roblox-build:stylua.patch | git apply     # biçim farkını uygula
```

**Harita resmi:** `python3 tools/render_sim.py sim-world.txt.gz out/` dökümden kuşbakışı genel resim ve oyun
kamerası açısından görünümler çizer (`overview.png`, `view-*.png`). `--pad 2500` genel resmi harita dışına taşırır
(kenar halkası görünsün). Vitrin dökümünde her garaj seviyesinin binası boş bir garajda örnek sahipli durur;
`sim.log`'daki "garaj vitrini" satırları yerlerini yazar, `--at seviye6:x:z:110:50:yön` ile yakından çizilir.
Bu resimler Roblox ekran görüntüsü değildir;
Roblox'un ışığı ve gölgeleri yaklaşık taklit edilir. `--size 1920x1080` ile boyut seçilir.

**Kapak görseli:** vitrin dökümünden çizilen bir görünümün üstüne başlık kartı konur:

```sh
python3 tools/render_sim.py sim-showcase.txt.gz out/ --views merkez --size 1920x1080
python3 tools/make_thumbnail.py out/view-merkez.png store/thumbnail-1920x1080.jpg
```

**Mağaza görselleri:** simge ve beş tanıtım görseli (EN ve TR) tek komutla vitrin dökümünden üretilir:

```sh
git show origin/roblox-build:sim-showcase.txt.gz > sim-showcase.txt.gz
python3 tools/make_store_art.py sim-showcase.txt.gz            # numpy ve Pillow gerekir
python3 tools/make_store_art.py sim-showcase.txt.gz --only icon,en-1   # yalnız bazıları
```

Çıktılar: `store/icon-512.png`, `store/icon-512-tr.png` ve `store/thumbnails/{en,tr}-{1..5}.jpg` (1920×1080).
`en-1` ayrıca `store/thumbnail-1920x1080.jpg` olarak yazılır. Sıra: 1 başlık, 2 gerçek şehir haritası, 3 filo,
4 birlikte oynama, 5 günlük ödüller ve hedefler. Arka planlar `render_sim.py` ile oyunun kendi haritasından çizilir;
otobüsler `Models/BusModels.luau` modellerinin aynısıdır. Görsellerde yalnız oyunda olan özellikler gösterilir;
henüz olmayanlar (rebirth, yeni şehirler) "YAKINDA" etiketiyle yazılır. Yazı tipi depodaki Inter ExtraBold'dur (OFL).
Görünüm çizimleri geçici klasörde önbelleğe alınır; `--cache` ile yeri seçilir.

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
Basic Info** bölümünden yükleyin: `store/icon-512.png` ve `store/thumbnails/en-1.jpg` … `en-5.jpg` (bu sırayla).
Türkçe simge ve görseller (`store/icon-512-tr.png`, `store/thumbnails/tr-*.jpg`) `l10n-icon` ve `l10n-thumbnail`
komutlarıyla yüklenir. Açıklama metinleri `store/description-en.txt` ve `store/description-tr.txt` dosyalarındadır.

Oyun geçişlerinin numaraları `src/shared/Config.luau` ▸ `GAME_PASSES` listesindedir. Numarası 0 olan geçiş oyunda
"Yakında" görünür ve satın alınamaz.

**2x Gelir Bileti ürünleri:** üç geliştirici ürünü açık (Creator Hub ▸ deneyim ▸ **Monetization ▸ Developer
Products**): "2x Income - 15 min" / "2x Gelir - 15 dk" (15 Robux, 3745619402), "2x Income - 1 hour" / "2x Gelir -
1 saat" (49 Robux, 3745619409), "2x Income - 4 hours" / "2x Gelir - 4 saat" (149 Robux, 3745619412). Numaraları
`src/shared/Config.luau` ▸ `DEV_PRODUCTS` (`boost15`, `boost60`, `boost240`) alanlarında; fiyat yalnız Creator Hub'dan
değişir (oyun GetProductInfo ile okur). Numarası 0 yazılan bilet "Yakında" görünür ve satın alınamaz.

**Kodlar (isteğe bağlı):** yeni kod için `src/shared/Config.luau` ▸ `CODES` listesine ekleyin (ör.
`YAZ2027 = { money = 10000, expires = 1819756800 }`; `expires` isteğe bağlı bitiş anıdır, UTC Unix saniyesi:
1819756800 = 1 Eylül 2027 00:00 UTC; yazılmazsa kod süresizdir), sonra yayınlayın. Günlük görevler, haftalık sıralama ve kodlar
için Creator Hub'da yapılacak bir şey yok (ürün, rozet yok; sıralama depoları kendiliğinden açılır).

**Deneyim bildirimleri (sahibin yapacağı, isteğe bağlı).** `Config.NOTIFY.templateId` boş kaldıkça özellik
kapalıdır; yayınlamak güvenlidir. Açmak için:

1. Creator Hub ▸ deneyim ▸ **Engagement ▸ Notifications** ▸ **Create a Notification String**. Dürüst, kısa bir metin
   yazın. Öneri (EN): "Your buses kept earning while you were away. Your offline earnings are ready." (TR çevirisi:
   "Sen yokken otobüslerin kazanmaya devam etti. Birikimin hazır."). Abartı, sahte aciliyet ya da "kaçırırsın" dili
   kullanmayın.
2. Metnin numarasını (Notification String ID) `src/shared/Config.luau` ▸ `NOTIFY.templateId` alanına yazın.
3. Creator Hub ▸ **Open Cloud ▸ API Keys** ▸ yeni anahtar: **user-notification ▸ Write** izni
   (`user.user-notification:write`), deneyim olarak yalnız Bus Empire Tycoon (`10783787394`). Roblox sunucularının
   adresi sabit olmadığından izinli IP olarak `0.0.0.0/0` gerekir; bu yüzden anahtara başka hiçbir izin vermeyin.
4. Creator Hub ▸ deneyim ▸ **Secrets** ▸ **Create Secret**: ad `notify_api_key` (`Config.NOTIFY.secretName`),
   değer anahtarın kendisi, alan adı `apis.roblox.com`. Anahtarı koda ya da depoya yazmayın.
5. Studio ▸ **Game Settings ▸ Security ▸ Allow HTTP Requests** açık olsun.
6. Yayınlayın. Denemek için: oyunda yönetici panelinde **Bildirim denemesi** (izin penceresini açar ve size hemen bir
   bildirim gönderir; sunucu günlüğünde `[Yönetici] … bildirim denemesi → ok 200`). Bildirim yalnız izin veren
   oyunculara gider; Roblox ayrıca kendi sınırlarını uygular.
