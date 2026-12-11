#!/usr/bin/env python3
"""Oyunun sesleri: tamamen sentezle üretilen, özgün ses efektleri ve arka plan müziği (yalnız numpy).

Kullanım (roblox/ içinden):
    python3 tools/make_sounds.py                 # assets/audio/ altına yazar, src/shared/Sounds.luau bölgelerini günceller
    python3 tools/make_sounds.py --wav           # ffmpeg olsa da .wav yaz

İki dosya üretilir:
  * sfx-sprite.ogg: bütün kısa efektler tek dosyada, aralarında ~0,3 sn sessizlik (Roblox'ta tek ses varlığı;
    istemci Sound.PlaybackRegion ile istediği parçayı çalar). Parçaların başlangıç ve bitiş saniyeleri
    sounds.json dosyasına ve src/shared/Sounds.luau içindeki işaretli bloğa yazılır.
  * music-loop.ogg: sakin, dikişsiz dönen arka plan müziği (80 sn; yumuşak pad akorları, Rhodes benzeri ezgi,
    alçak bas ve çok hafif ritim). Döngü dairesel üretilir: notaların kuyrukları ve yankı başa sarılır, bütün
    süzgeçler FFT ile dairesel uygulanır; son örnekten ilk örneğe geçişte sıçrama olmaz.

ffmpeg (libvorbis) varsa .ogg yazılır, yoksa .wav. Rastgelelik sabit tohumludur: aynı komut aynı sesi üretir.
"""

import argparse
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import wave

import numpy as np

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "audio")
SOUNDS_LUAU = os.path.join(ROOT, "src", "shared", "Sounds.luau")
GAP = 0.3  # efektler arası sessizlik (sn)
LEAD = 0.05  # dosyanın başındaki sessizlik (sn)

rng = np.random.default_rng(20261211)


# ---------------------------------------------------------------- temel yapı taşları

def secs(duration):
    return np.arange(int(SR * duration)) / SR


def midi(note):
    return 440.0 * 2 ** ((note - 69) / 12)


def envelope(n, attack, tau, release=0.012):
    """Hızlı yükselip üstel sönen zarf; sonunda kısa bırakış (tık olmasın)."""
    x = np.arange(n) / SR
    e = np.exp(-x / tau)
    a = max(1, int(SR * attack))
    e[:a] *= np.linspace(0, 1, a) ** 1.5
    r = min(n // 3, int(SR * release))
    if r > 0:
        e[-r:] *= np.linspace(1, 0, r) ** 2
    return e


def adsr(n, attack, release):
    """Pad zarfı: yumuşak yükseliş, düz gövde, yumuşak bırakış (sinüs eğrileri)."""
    e = np.ones(n)
    a = min(n, int(SR * attack))
    r = min(n - a, int(SR * release))
    if a > 0:
        e[:a] = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, a))
    if r > 0:
        e[n - r:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, r))
    return e


def partials(freq, duration, spec, detune=0.0):
    """Kısmi seslerin toplamı: spec = ((oran, genlik, sönüm_tau|None), ...)."""
    x = secs(duration)
    out = np.zeros_like(x)
    f = freq * 2 ** (detune / 1200)
    for ratio, amp, tau in spec:
        tone = np.sin(2 * np.pi * f * ratio * x)
        if tau:
            tone *= np.exp(-x / tau)
        out += amp * tone
    return out


def fm(freq, duration, ratio=1.0, index=1.2, index_tau=0.35, floor=0.15):
    """Yumuşak FM tını (elektrikli piyano benzeri): modülasyon derinliği zamanla azalır."""
    x = secs(duration)
    depth = index * np.exp(-x / index_tau) + floor
    return np.sin(2 * np.pi * freq * x + depth * np.sin(2 * np.pi * freq * ratio * x))


def spectrum_filter(sig, response, circular=False):
    """FFT süzgeci (sıfır faz). response(f) → kazanç. circular: dairesel (döngü için), değilse sıfır dolgulu."""
    n = len(sig)
    size = n if circular else 1 << int(math.ceil(math.log2(n + SR)))
    spec = np.fft.rfft(sig, size)
    freqs = np.fft.rfftfreq(size, 1 / SR)
    spec *= response(freqs)
    return np.fft.irfft(spec, size)[:n]


def lowpass(sig, cutoff, order=2, circular=False):
    return spectrum_filter(sig, lambda f: 1 / np.sqrt(1 + (f / cutoff) ** (2 * order)), circular)


def highpass(sig, cutoff, order=2, circular=False):
    def response(f):
        ratio = np.where(f > 0, cutoff / np.maximum(f, 1e-9), 1e9)
        return 1 / np.sqrt(1 + ratio ** (2 * order))
    return spectrum_filter(sig, response, circular)


def bandpass(sig, low, high, circular=False):
    return highpass(lowpass(sig, high, 2, circular), low, 2, circular)


def place(total, parts):
    """Parçaları (başlangıç sn, sinyal) zaman çizgisine koyar."""
    buf = np.zeros(int(round(SR * total)))
    for start, sig in parts:
        i = int(round(SR * start))
        n = min(len(sig), len(buf) - i)
        if n > 0:
            buf[i:i + n] += sig[:n]
    return buf


def trim_tail(sig, threshold=5e-4, pad=0.02):
    """Sondaki duyulmaz kuyruğu keser ve kısa bir sönüşle bitirir."""
    peak = np.max(np.abs(sig)) or 1.0
    loud = np.nonzero(np.abs(sig) > peak * threshold)[0]
    end = min(len(sig), (loud[-1] if len(loud) else 0) + int(SR * pad))
    out = sig[:end].copy()
    fade = min(len(out) // 4, int(SR * 0.015))
    if fade > 0:
        out[-fade:] *= np.linspace(1, 0, fade) ** 2
    return out


def normalize(sig, peak):
    return sig / max(1e-9, np.max(np.abs(sig))) * peak


def room(sig, seconds=0.35, mix=0.12, seed=3):
    """Kısa, yumuşak oda yankısı (doğrusal evrişim; kuyruk sona eklenir)."""
    n = int(SR * seconds)
    local = np.random.default_rng(seed)
    ir = local.normal(0, 1, n) * np.exp(-np.arange(n) / (SR * seconds / 5))
    ir = lowpass(ir, 4500)
    ir /= np.sqrt(np.sum(ir ** 2))
    size = 1 << int(math.ceil(math.log2(len(sig) + n)))
    wet = np.fft.irfft(np.fft.rfft(sig, size) * np.fft.rfft(ir, size), size)[: len(sig) + n]
    dry = np.concatenate([sig, np.zeros(n)])
    return dry + mix * wet


# ---------------------------------------------------------------- efektler (yumuşak, kısa, tekrarda yormayan)

MARIMBA = ((1, 1.0, 0.16), (3.98, 0.18, 0.03), (9.2, 0.04, 0.012))
GLASS = ((1, 1.0, None), (2.01, 0.22, 0.12), (3.0, 0.08, 0.06), (5.4, 0.03, 0.03))
KALIMBA = ((1, 1.0, None), (2.0, 0.12, 0.2), (5.9, 0.08, 0.02))
VIBE = ((1, 1.0, None), (4.0, 0.1, 0.25), (10.0, 0.02, 0.04))


def fx_tap():
    """Arayüz dokunuşu: çok kısa, yumuşak tahta "tok"."""
    d = 0.075
    n = int(SR * d)
    f = np.linspace(1250, 900, n)
    tone = np.sin(2 * np.pi * np.cumsum(f) / SR) * envelope(n, 0.001, 0.014)
    click = rng.normal(0, 1, n) * envelope(n, 0.0004, 0.0025) * 0.2
    return lowpass(tone + click, 5200)


def fx_open():
    """Panel açılışı: yukarı doğru iki yumuşak marimba notası ve hafif hava."""
    a = partials(midi(79), 0.22, MARIMBA) * envelope(int(SR * 0.22), 0.002, 0.07)
    b = partials(midi(86), 0.26, MARIMBA) * envelope(int(SR * 0.26), 0.002, 0.08)
    n = int(SR * 0.16)
    air = bandpass(rng.normal(0, 1, n), 1500, 6000) * adsr(n, 0.1, 0.06) * 0.06
    return lowpass(place(0.32, [(0, a * 0.8), (0.05, b), (0, air)]), 7000)


def fx_close():
    """Panel kapanışı: açılışın aynası, aşağı doğru ve biraz daha sessiz."""
    a = partials(midi(86), 0.2, MARIMBA) * envelope(int(SR * 0.2), 0.002, 0.06)
    b = partials(midi(79), 0.24, MARIMBA) * envelope(int(SR * 0.24), 0.002, 0.07)
    return lowpass(place(0.3, [(0, a * 0.7), (0.045, b * 0.85)]), 6000)


def fx_purchase():
    """Satın alma / onay: hızlı yükselen majör üçlü (kalimba) ve küçük parıltı."""
    notes = [72, 76, 79, 84]
    parts = []
    for i, note in enumerate(notes):
        d = 0.5 if i == len(notes) - 1 else 0.22
        tau = 0.22 if i == len(notes) - 1 else 0.09
        tone = partials(midi(note), d, KALIMBA) * envelope(int(SR * d), 0.002, tau)
        parts.append((i * 0.055, tone * (0.75 + 0.08 * i)))
    n = int(SR * 0.3)
    sparkle = highpass(rng.normal(0, 1, n), 7000) * envelope(n, 0.01, 0.06) * 0.025
    parts.append((0.17, sparkle))
    return room(lowpass(place(0.75, parts), 8000), 0.3, 0.1)


def fx_cash():
    """Gelir "dinn"i: tek, yumuşak cam zil (sık çalınca da yormasın: kısa, sivri değil)."""
    d = 0.42
    n = int(SR * d)
    tone = partials(midi(88), d, GLASS) * envelope(n, 0.003, 0.11)
    under = partials(midi(81), d, ((1, 1.0, None),)) * envelope(n, 0.004, 0.07) * 0.25
    return lowpass(tone + under, 6500)


def fx_arrival():
    """Durağa varış: iki notalı, titreşimli vibrafon çanı (yükselen dörtlü)."""
    parts = []
    for i, note in enumerate([76, 81]):
        d = 0.85
        n = int(SR * d)
        tremolo = 1 - 0.18 * (0.5 - 0.5 * np.cos(2 * np.pi * 5.2 * secs(d)))
        tone = partials(midi(note), d, VIBE) * envelope(n, 0.004, 0.3) * tremolo
        parts.append((i * 0.16, tone * (0.85 if i == 0 else 1.0)))
    return room(lowpass(place(1.05, parts), 7000), 0.4, 0.12)


def fx_fanfare():
    """Hedef / başarı: kısa yükselen arpej ve tutulan parlak akor (pad altlıklı)."""
    run = [72, 76, 79]
    parts = []
    for i, note in enumerate(run):
        d = 0.3
        tone = partials(midi(note), d, KALIMBA) * envelope(int(SR * d), 0.002, 0.1)
        parts.append((i * 0.09, tone * 0.8))
    chord_start = 0.27
    d = 1.1
    n = int(SR * d)
    for note, amp in [(84, 1.0), (88, 0.7), (91, 0.55), (79, 0.5)]:
        tone = partials(midi(note), d, GLASS) * envelope(n, 0.004, 0.35)
        parts.append((chord_start, tone * amp * 0.55))
    pad = np.zeros(n)
    for note in [60, 64, 67]:
        pad += partials(midi(note), d, ((1, 1.0, None), (2, 0.3, None)), detune=4)
        pad += partials(midi(note), d, ((1, 1.0, None),), detune=-4)
    pad *= adsr(n, 0.12, 0.6) * 0.06
    parts.append((chord_start, pad))
    n = int(SR * 0.6)
    sparkle = highpass(rng.normal(0, 1, n), 8000) * envelope(n, 0.02, 0.15) * 0.02
    parts.append((chord_start, sparkle))
    return room(lowpass(place(1.5, parts), 8500), 0.5, 0.14)


def fx_error():
    """Hata / reddedildi: iki kısa, alçak, yumuşak "bup" (sert vızıltı değil)."""
    def bup(freq, d):
        n = int(SR * d)
        x = secs(d)
        tone = np.sin(2 * np.pi * freq * x) + 0.3 * np.sin(2 * np.pi * freq * 2 * x) + 0.12 * np.sin(
            2 * np.pi * freq * 3 * x
        )
        return lowpass(tone * envelope(n, 0.006, 0.08, 0.02), 1400)
    return place(0.36, [(0, bup(233.08, 0.14)), (0.15, bup(196.0, 0.18) * 0.9)])


# Efektlerin sırası dosyadaki sırasıdır; adlar Sounds.luau'daki anahtarlardır. Değer: (üretici, tepe genliği)
EFFECTS = [
    ("tap", fx_tap, 0.42),
    ("open", fx_open, 0.5),
    ("close", fx_close, 0.45),
    ("purchase", fx_purchase, 0.62),
    ("cash", fx_cash, 0.5),
    ("arrival", fx_arrival, 0.55),
    ("fanfare", fx_fanfare, 0.7),
    ("error", fx_error, 0.4),
]


def build_sprite():
    pieces = []
    regions = {}
    cursor = LEAD
    for name, make, peak in EFFECTS:
        sig = normalize(trim_tail(make()), peak)
        start_ms = int(math.ceil(cursor * 1000))
        start = start_ms / 1000
        end_ms = start_ms + int(math.ceil(len(sig) / SR * 1000))
        regions[name] = (start, end_ms / 1000)
        pieces.append((start, sig))
        cursor = end_ms / 1000 + GAP
    total = cursor - GAP + LEAD
    return place(total, pieces), regions, total


# ---------------------------------------------------------------- müzik (dikişsiz döngü)

BPM = 72
BEAT = 60 / BPM
BAR = 4 * BEAT
BARS = 24  # üç kez sekiz ölçü: A, B, A'
LOOP = BARS * BAR  # 80 sn

# Sekiz ölçülük akor döngüsü (iki ölçü bir akor): Fmaj9 → Em7 → Dm9 → Cmaj9 (inen, sakin)
CHORDS = [
    (41, [53, 60, 64, 67, 69]),
    (40, [52, 59, 62, 67, 71]),
    (38, [50, 57, 60, 64, 65]),
    (36, [48, 55, 59, 62, 64]),
]

# Ezgi: (ölçü, vuruş, nota, süre vuruş, şiddet). Döngü başına sekiz ölçü; seyrek, çok boşluklu.
MELODY_A = [
    (0, 0.0, 76, 1.5, 0.8), (0, 2.0, 72, 1.0, 0.6), (1, 0.0, 69, 3.0, 0.7),
    (2, 0.5, 74, 1.5, 0.75), (2, 2.5, 71, 1.0, 0.55), (3, 0.0, 67, 3.0, 0.65),
    (4, 0.0, 77, 1.5, 0.8), (4, 2.0, 76, 1.0, 0.6), (5, 0.0, 72, 3.0, 0.7),
    (6, 0.5, 71, 1.0, 0.6), (6, 1.5, 74, 1.5, 0.7), (7, 0.0, 76, 3.5, 0.75),
]
MELODY_B = [
    (0, 0.0, 81, 1.0, 0.75), (0, 1.0, 79, 0.5, 0.55), (0, 1.5, 76, 1.5, 0.7), (1, 1.0, 72, 0.5, 0.5),
    (1, 2.0, 74, 2.0, 0.65), (2, 0.0, 79, 1.0, 0.7), (2, 1.5, 74, 1.0, 0.6), (2, 3.0, 71, 1.0, 0.5),
    (3, 0.5, 74, 3.0, 0.65), (4, 0.0, 81, 1.0, 0.75), (4, 1.0, 77, 1.0, 0.6), (4, 2.5, 76, 1.5, 0.65),
    (5, 1.0, 72, 2.5, 0.6), (6, 0.0, 74, 1.0, 0.65), (6, 1.0, 76, 1.0, 0.6), (6, 2.0, 79, 2.0, 0.7),
    (7, 1.0, 76, 2.5, 0.6),
]
MELODY_C = [
    (0, 0.0, 76, 2.0, 0.7), (1, 0.0, 72, 1.0, 0.5), (1, 1.5, 69, 2.0, 0.6),
    (2, 0.5, 74, 2.5, 0.65), (3, 2.0, 71, 1.5, 0.5),
    (4, 0.0, 77, 2.0, 0.7), (5, 0.0, 76, 1.0, 0.5), (5, 1.5, 72, 2.0, 0.6),
    (6, 1.0, 71, 1.0, 0.5), (6, 2.0, 72, 1.0, 0.55), (7, 0.0, 67, 3.5, 0.6),
]
# Üçüncü döngüde yüksek, seyrek "müzik kutusu" parıltıları
SPARKLES = [(0, 3.0, 88), (2, 3.0, 86), (4, 3.0, 89), (6, 3.5, 88), (7, 2.0, 84)]


class Loop:
    """Dairesel stereo tampon: sona taşan kuyruklar başa eklenir (döngü dikişsiz)."""

    def __init__(self, seconds):
        self.n = int(round(SR * seconds))
        self.buf = np.zeros((2, self.n))

    def add(self, start, sig, pan=0.0, gain=1.0):
        mono = sig.ndim == 1
        left = sig if mono else sig[0]
        right = sig if mono else sig[1]
        angle = (pan + 1) * np.pi / 4  # eşit güçte yön
        gl, gr = math.cos(angle) * math.sqrt(2) * gain, math.sin(angle) * math.sqrt(2) * gain
        i = int(round(SR * start)) % self.n
        for ch, data, g in ((0, left, gl), (1, right, gr)):
            pos = 0
            while pos < len(data):
                at = (i + pos) % self.n
                count = min(len(data) - pos, self.n - at)
                self.buf[ch, at:at + count] += data[pos:pos + count] * g
                pos += count


def pad_voice(note, duration):
    """Pad sesi: iki hafif ayrık (detune) üçgen benzeri ses, iki kanalda farklı (genişlik)."""
    out = []
    for cents in (-5, 5):
        tone = partials(midi(note), duration, ((1, 1.0, None), (2, 0.18, None), (3, 0.08, None)), detune=cents)
        tone += 0.5 * partials(midi(note), duration, ((1, 1.0, None),), detune=-cents * 0.6)
        out.append(tone)
    return np.array(out)


def music_pads(loop):
    duration = 2 * BAR + 2.6  # akor süresi + bırakış (bir sonrakiyle örtüşür)
    for cycle in range(BARS // 8):
        for index, (_, voicing) in enumerate(CHORDS):
            start = (cycle * 8 + index * 2) * BAR
            for k, note in enumerate(voicing):
                voice = pad_voice(note, duration) * adsr(int(SR * duration), 1.6, 2.8)
                loop.add(start, voice, pan=(k - 2) * 0.18, gain=0.05)


def music_bass(loop):
    for cycle in range(BARS // 8):
        for index, (root, _) in enumerate(CHORDS):
            for bar in range(2):
                start = (cycle * 8 + index * 2 + bar) * BAR
                for beat, length, amp in ((0.0, 2.6, 1.0), (2.5, 1.3, 0.6)):
                    d = length * BEAT
                    n = int(SR * d)
                    tone = partials(midi(root), d, ((1, 1.0, None), (2, 0.25, 0.4)))
                    tone *= adsr(n, 0.02, 0.25) * np.exp(-secs(d) / 2.5)
                    loop.add(start + beat * BEAT, tone, gain=0.065 * amp)


def music_melody(loop):
    for cycle, melody in enumerate([MELODY_A, MELODY_B, MELODY_C]):
        for bar, beat, note, length, velocity in melody:
            start = (cycle * 8 + bar) * BAR + beat * BEAT
            d = length * BEAT + 1.2
            n = int(SR * d)
            tone = fm(midi(note), d, 1.0, 1.1, 0.3, 0.12) + 0.06 * partials(midi(note), d, ((7.0, 1.0, 0.05),))
            tone *= envelope(n, 0.006, 0.9, 0.3)
            pan = 0.15 * math.sin(note)  # notadan notaya hafif yön farkı
            loop.add(start, tone, pan=pan, gain=0.15 * velocity)
    for bar, beat, note in SPARKLES:
        start = (16 + bar) * BAR + beat * BEAT
        d = 1.4
        tone = partials(midi(note), d, KALIMBA) * envelope(int(SR * d), 0.003, 0.4, 0.2)
        loop.add(start, tone, pan=0.35 if note % 2 else -0.35, gain=0.04)


def music_drums(loop):
    """Çok hafif ritim (yalnız ikinci ve üçüncü döngüde): yumuşak bas davul, fırça, salıngaçlı çalkalayıcı."""
    kick_d = 0.35
    n = int(SR * kick_d)
    sweep = np.linspace(85, 48, n)
    kick = np.sin(2 * np.pi * np.cumsum(sweep) / SR) * envelope(n, 0.003, 0.11, 0.05)
    brush_d = 0.22
    brush = bandpass(rng.normal(0, 1, int(SR * brush_d)), 1200, 5000) * envelope(int(SR * brush_d), 0.008, 0.06)
    shaker_d = 0.07
    swing = 0.58  # ikinci sekizlik biraz geç (salıngaç)
    for bar in range(8, BARS):
        base = bar * BAR
        loop.add(base, kick, gain=0.06)
        loop.add(base + 2.5 * BEAT, kick, gain=0.035)
        for beat in (1, 3):
            loop.add(base + beat * BEAT, brush, pan=0.1, gain=0.035)
        for beat in range(4):
            for half, amp in ((0.0, 0.6), (swing, 1.0)):
                shaker = highpass(rng.normal(0, 1, int(SR * shaker_d)), 6000) * envelope(
                    int(SR * shaker_d), 0.004, 0.015
                )
                loop.add(base + (beat + half) * BEAT, shaker, pan=-0.3, gain=0.012 * amp)


def circular_reverb(stereo, seconds=2.6, mix=0.22):
    """Dairesel evrişimle yankı (döngünün sonu başını besler: dikiş yok)."""
    n = int(SR * seconds)
    out = np.empty_like(stereo)
    for ch in range(2):
        local = np.random.default_rng(100 + ch)
        ir = local.normal(0, 1, n) * np.exp(-np.arange(n) / (SR * seconds / 6.5))
        ir = lowpass(ir, 3800)
        ir /= np.sqrt(np.sum(ir ** 2))
        padded = np.zeros(stereo.shape[1])
        padded[:n] = ir
        wet = np.fft.irfft(np.fft.rfft(stereo[ch]) * np.fft.rfft(padded), stereo.shape[1])
        out[ch] = stereo[ch] + mix * wet
    return out


def build_music():
    pads = Loop(LOOP)
    music_pads(pads)
    rest = Loop(LOOP)
    music_bass(rest)
    music_melody(rest)
    drums = Loop(LOOP)
    music_drums(drums)

    # pad: yumuşak, döngüyle tam katlı yavaş nefes (LFO döngüde tam sayıda devir yapar: dikişsiz)
    t = np.arange(pads.n) / SR
    breath = 1 - 0.12 * (0.5 - 0.5 * np.cos(2 * np.pi * 6 * t / LOOP))
    pads.buf *= breath
    for ch in range(2):
        pads.buf[ch] = lowpass(pads.buf[ch], 2200, 2, circular=True)
    mix = circular_reverb(pads.buf + rest.buf, 2.8, 0.3) + drums.buf
    for ch in range(2):
        mix[ch] = lowpass(mix[ch], 7500, 1, circular=True)  # sıcak, "lo-fi" tepe
        mix[ch] = highpass(mix[ch], 32, 2, circular=True)  # duyulmaz alt uç
        mix[ch] -= np.mean(mix[ch])
    # hafif yumuşak sınırlayıcı, sonra tepe -3 dB civarı
    mix = np.tanh(mix / np.max(np.abs(mix)) * 1.15)
    return normalize(mix, 0.7)


# ---------------------------------------------------------------- yazma

def write_wav(path, data):
    data = np.atleast_2d(data)
    pcm = (np.clip(data.T, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as handle:
        handle.setnchannels(data.shape[0])
        handle.setsampwidth(2)
        handle.setframerate(SR)
        handle.writeframes(pcm.tobytes())


def write_audio(base, data, quality, force_wav):
    """ffmpeg (libvorbis) varsa .ogg, yoksa .wav yazar. Yazılan dosyanın yolunu döndürür."""
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg and not force_wav:
        with tempfile.TemporaryDirectory() as tmp:
            wav = os.path.join(tmp, "in.wav")
            write_wav(wav, data)
            path = base + ".ogg"
            subprocess.run(
                [ffmpeg, "-loglevel", "error", "-y", "-i", wav, "-map_metadata", "-1", "-fflags", "+bitexact",
                 "-flags:a", "+bitexact", "-c:a", "libvorbis", "-q:a", str(quality), path],
                check=True,
            )
        return path
    path = base + ".wav"
    write_wav(path, data)
    return path


def update_luau(regions, sprite_length, music_length):
    """Sounds.luau'daki işaretli bloğu (bölgeler ve uzunluklar) yeniden yazar; varlık numaralarına dokunmaz."""
    if not os.path.exists(SOUNDS_LUAU):
        print(f"uyarı: {SOUNDS_LUAU} yok, bölgeler yalnız JSON'a yazıldı")
        return
    with open(SOUNDS_LUAU, encoding="utf-8") as handle:
        source = handle.read()
    lines = [f"Sounds.SPRITE_LENGTH = {sprite_length:.3f}", f"Sounds.MUSIC_LENGTH = {music_length:.3f}",
             "Sounds.REGIONS = table.freeze({"]
    for name, _, _ in EFFECTS:
        start, end = regions[name]
        lines.append(f"\t{name} = table.freeze({{ start = {start:.3f}, stop = {end:.3f} }}),")
    lines.append("} :: { [string]: Region })")
    block = "-- <bolgeler: tools/make_sounds.py yazar>\n" + "\n".join(lines) + "\n-- </bolgeler>"
    pattern = re.compile(r"-- <bolgeler: tools/make_sounds.py yazar>.*?-- </bolgeler>", re.S)
    if not pattern.search(source):
        print("uyarı: Sounds.luau içinde bölge işaretleri yok, dokunulmadı")
        return
    with open(SOUNDS_LUAU, "w", encoding="utf-8") as handle:
        handle.write(pattern.sub(lambda _: block, source))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--wav", action="store_true", help="ffmpeg olsa da .wav yaz")
    parser.add_argument("--out", default=OUT_DIR, help="çıktı klasörü")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)

    sprite, regions, sprite_length = build_sprite()
    sprite_path = write_audio(os.path.join(args.out, "sfx-sprite"), sprite, 6, args.wav)
    music = build_music()
    music_path = write_audio(os.path.join(args.out, "music-loop"), music, 3, args.wav)
    music_length = music.shape[1] / SR

    meta = {
        "sprite": {
            "file": os.path.basename(sprite_path),
            "length": round(sprite_length, 3),
            "regions": {name: {"start": s, "stop": e} for name, (s, e) in regions.items()},
        },
        "music": {"file": os.path.basename(music_path), "length": round(music_length, 3), "bpm": BPM},
    }
    with open(os.path.join(args.out, "sounds.json"), "w", encoding="utf-8") as handle:
        json.dump(meta, handle, indent=2, ensure_ascii=False)
        handle.write("\n")
    update_luau(regions, sprite_length, music_length)

    for path in (sprite_path, music_path):
        print(f"{os.path.relpath(path, ROOT)}: {os.path.getsize(path) / 1024:.0f} KB")
    print(f"efekt dosyası {sprite_length:.2f} sn, müzik {music_length:.2f} sn")
    for name, (start, end) in regions.items():
        print(f"  {name:9s} {start:6.3f} – {end:6.3f} ({(end - start) * 1000:.0f} ms)")


if __name__ == "__main__":
    sys.exit(main())
