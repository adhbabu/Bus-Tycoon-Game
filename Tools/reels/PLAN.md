# "Otobüs oyunu yapıyorum" — 30 bölümlük yapım serisi

Seri geriye dönük hazırlanır: "Gün N" bölüm numarasıdır, takvim günü değildir. Sıra ve bilgiler git geçmişinden.
Oyun henüz herkese açık değil: "indir" yok, "yakında" var.

| Gün | Konu | Kanca | Kaynak |
|---|---|---|---|
| 1 | Fikir ve ilk harita | Otobüs oyunu yapıyorum ama otobüsü sen sürmüyorsun. | 0ae89db, 39209b3 |
| 2 | Bilet fiyatı | Bileti pahalı yaparsan ne olur? | 0ae89db |
| 3 | İlk oynanabilir sürüm | Play'e bastım, oyun kendini kurdu. | 39209b3 |
| 4 | Tarayıcı sürümü ve ilk hatalar | Oyunu tarayıcıya koydum, görüntü bozuldu. | bb77f77, 9666fd9 |
| 5 | Gerçek yollar | Otobüsler artık gerçek yollardan gidiyor. | 76453f5 |
| 6 | Arayüz iki kez değişti | Önce şeker gibi yaptım, sonra vazgeçtim. | 157a6a3, aeb12bc |
| 7 | 3B otobüsler ve mini harita | Her otobüsün kendi modeli oldu. | 632b36e |
| 8 | Gece, gündüz ve şehir ikonları | Oyunda akşam oldu, farlar yandı. | 13c6127 |
| 9 | Otogarın içi | Haritadaki şehre dokun, otogara gir. | 6c4dd3d, 1433596 |
| 10 | Arıza ve bakım asistanı | Otobüslerin sürekli bozuluyordu. | 9024b08 |
| 11 | Arkadaşınla yarış denemesi | Kod gönder, aynı anda şirket kurun. (mağaza sürümünde kapalı) | 01d8e86 |
| 12 | Oyun sesleri | Bu kornayı kodla yaptım. | fe7916f |
| 13 | Telefona sığdırma | Telefonda yazılar okunmuyordu. | cfa1996 |
| 14 | Akıcı hareket | Haritayı parmağınla fırlat. | 2f4239e |
| 15 | Avrupa | Harita Lizbon'a kadar uzadı. | 073d1ce |
| 16 | Kasma avı | Oyun neden takılıyordu? | 382ec24 |
| 17 | Sade harita | Haritayı silip baştan çizdim. | 3ebf866 |
| 18 | Yeni arayüz altyapısı | Bütün menüleri baştan yazdım. | 322097c, 7738fd9 |
| 19 | Koyu tema ve ana ekran | Oyunun rengi tamamen değişti. | 9c7f113, ce53451 |
| 20 | Şirketini kur | Adını yaz, logonu seç, şehrini seç. | 34b4dd7 |
| 21 | Gerçek sokaklar | 10 şehrin gerçek sokakları oyunda. | f1af4fd |
| 22 | Dolmuş hattı | İki durağa dokun, hat hazır. | 1d2cc3c |
| 23 | Öğretici | İlk kez açan ne yapacağını bilmiyorsa? | 9ffd3f6 |
| 24 | Önemli günler | Maç günü stadyum hattı dolup taşıyor. | 16136de |
| 25 | Logo | Eski logo, yeni logo. | c2be103 |
| 26 | Türk lirası ve komik bir hata | Oyun yolcuları lirayla saydı. | 60e357b, cd3fd61 |
| 27 | Araçlar baştan | 11 aracı yeniden tasarladım. | 958e8b7 |
| 28 | İhaleler | Okuldan servis teklifi geldi. Kabul mü? | e850dda |
| 29 | Mağaza hazırlığı | Oyun bitti mi? Hayır, şimdi evrak işi. | d88165f |
| 30 | Bugünkü hâli | Gün 1'den buraya. Yakında. | e98a700 |

## Üretim

Her bölüm üç dosyadır: `gunNN.json` (süre, sahne zamanları, altyazı kelimeleri), `gunNN.html` (sahneler) ve seslendirme (depoya konmaz).
Örnek ve kalıp: `gun01.json` + `gun01.html`. Videolar ve ses dosyaları depoya konmaz.

1. **Metin.** Tablodaki konuya göre 20-24 saniyelik, 8-9 kısa cümle. İlk cümle hep "Otobüs oyunu yapıyorum, gün N."; son cümle ertesi günü merak ettirir.
   Bilgiler tablodaki commit'lerden ve oyunun kodundan okunur; uydurma olay, sayı, indirme ya da yorum yazılmaz. Marka ve başka oyun adı yok. "İndir" yok, "yakında" var.
2. **Ses.** `python3 Tools/reels/ses.py metin.txt ses.mp3 kelimeler.json` (her satır bir altyazı cümlesi). Çıkan liste `gunNN.json` içindeki `captions` olur;
   ilk cümleye `"hidden": true` eklenir (girişte yazı ayrıca çizilir). `duration` = sesin süresi + yaklaşık 1 sn; `scenes` zamanları cümle başlangıçlarıdır.
3. **Sahne.** `gun01.html` kopyalanıp o günün konusuna göre sahneler yazılır: üst köşede "Gün N / 30", girişte "Gün N", sonda logo + "Yakında".
   Oyundan görsel gerekiyorsa `Assets/_Project/Resources/BusTycoon/` altındaki gerçek dosyalar ya da git geçmişindeki eski sürümleri kullanılır.
4. **Video.** `node Tools/reels/render.js gunNN cikti.mp4 --voice ses.mp3` (müzikli) ve sonuna `--muziksiz` eklenerek müziksiz.
   Giriş kendiliğinden gece şehir çekimini (`giris/gece.mp4`) kullanır. Gerekenler: ffmpeg, Playwright, numpy, Inter yazı tipi (`fc-list | grep -i inter`; yoksa `apt-get install -y fonts-inter`)
   ve git geçmişinde `5b94975` (`git cat-file -e 5b94975` başarısızsa `git fetch --unshallow origin`).
5. **Kontrol.** `--stills 0.5,2,5,...` ile her sahneden bir kare çizilip bakılır: taşan ya da çakışan yazı, boş sahne, yanlış gün numarası. Sonra videonun süresi ve sesi doğrulanır.
6. **Teslim.** İki mp4 + açıklama metni + etiketler + "yapay zekâ sesi" etiketini açma hatırlatması. Paylaşımı kullanıcı kendi yapar.
