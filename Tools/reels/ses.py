"""Seslendirme: metni ElevenLabs ile okutur, kelime zamanlarını çıkarır.
Kullanım: python3 Tools/reels/ses.py metin.txt ses.mp3 kelimeler.json
  metin.txt : her satır bir altyazı cümlesi (boş satırlar atlanır)
  kelimeler.json : [{"start":..,"end":..,"words":[["Kelime",başlangıç,bitiş],..]}, ..]  -> gunNN.json "captions" alanına konur
Anahtar gerekmez: bulut oturumunda api.elevenlabs.io isteklerine anahtarı ağ katmanı ekler. Her çalıştırma kredi harcar; körlemesine yineleme."""
import sys, json, base64, urllib.request
SES, MODEL = 'IuRRIAcbQK5AQk1XevPj', 'eleven_v4'          # Doga; gun01.json ile aynı
satirlar = [s.strip() for s in open(sys.argv[1], encoding='utf-8') if s.strip()]
metin = ' '.join(satirlar)
r = urllib.request.Request(f'https://api.elevenlabs.io/v1/text-to-speech/{SES}/with-timestamps?output_format=mp3_44100_128',
    data=json.dumps({'text': metin, 'model_id': MODEL, 'language_code': 'tr'}).encode(), headers={'Content-Type': 'application/json', 'xi-api-key': 'sk_dummy'})
try: d = json.load(urllib.request.urlopen(r, timeout=180))
except urllib.error.HTTPError as e: sys.exit(f'ElevenLabs hata {e.code}: {e.read().decode()[:600]}')
open(sys.argv[2], 'wb').write(base64.b64decode(d['audio_base64']))
a = d.get('normalized_alignment') or d['alignment']; ch, t0, t1 = a['characters'], a['character_start_times_seconds'], a['character_end_times_seconds']
kel, w, b = [], '', None                                  # karakter zamanlarından kelimeler
for c, s, e in zip(ch, t0, t1):
    if c.isspace():
        if w: kel.append([w, round(b, 3), round(son, 3)]); w = ''
    else:
        if not w: b = s
        w += c; son = e
if w: kel.append([w, round(b, 3), round(son, 3)])
out, i = [], 0                                            # kelimeleri satırlara dağıt
for s in satirlar:
    n = len(s.split()); ws = kel[i:i + n]; i += n
    if ws: out.append({'start': ws[0][1], 'end': ws[-1][2], 'words': ws})
for k in range(len(out) - 1): out[k]['end'] = out[k + 1]['start']
json.dump(out, open(sys.argv[3], 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(f'{len(metin)} karakter, {len(kel)} kelime, {t1[-1]:.2f} sn -> {sys.argv[2]}' + ('' if i == len(kel) else f'  UYARI: kelime sayısı tutmadı ({i} / {len(kel)})'))
