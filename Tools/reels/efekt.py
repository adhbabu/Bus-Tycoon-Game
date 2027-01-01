"""Giriş efektleri (özgün): yaklaşan otobüs uğultusu, "Gün 1" vuruşu, sahne geçişi. Kullanım: efekt.py çıktı.wav süre"""
import sys, wave
import numpy as np
SR = 48000; n = int(SR * float(sys.argv[2])); out = np.zeros(n); r = np.random.default_rng(3)
def add(t, s, g): i = int(t * SR); out[i:i + len(s)] += g * s[:n - i]
def noise(d, k): x = r.standard_normal(int(SR * d)); return np.convolve(x, np.ones(k) / k ** .5, 'same')
def sweep(d, peak):  # hızla yaklaşıp geçen rüzgâr sesi
    t = np.linspace(0, 1, int(SR * d)); e = np.where(t < peak, (t / peak) ** 2.5, ((1 - t) / (1 - peak)) ** 2)
    return (noise(d, 60) * .6 + noise(d, 14) * .4 * e) * e
def boom(d=.7):
    t = np.arange(int(SR * d)) / SR; return np.sin(2 * np.pi * (42 * t + 5 * (1 - np.exp(-22 * t)))) * np.exp(-6 * t)
add(0, sweep(1.3, .25), .16); add(0, boom(), .5)
add(1.38, boom(), .75); add(1.36, sweep(.35, .15), .12)
add(1.75, sweep(1.0, .68), .34); add(2.42, boom(.9), .6)
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
w.writeframes((np.clip(out, -1, 1) * 30000).astype('<i2').tobytes()); w.close()
