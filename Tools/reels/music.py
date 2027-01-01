"""Özgün, sade fon müziği (telif yok): yumuşak tını + hafif vuruş. Kullanım: music.py çıktı.wav süre"""
import sys, wave
import numpy as np
SR, DUR, BEAT = 48000, float(sys.argv[2]), 60 / 104
n = int(SR * DUR); mix = np.zeros(n + SR * 2)
def add(t, s, g):
    i = int(t * SR)
    if i < n: mix[i:i + len(s)] += g * s[:len(mix) - i]
def pluck(m, d=.9):
    t = np.arange(int(SR * d)) / SR; f = 440 * 2 ** ((m - 69) / 12)
    return (np.sin(2*np.pi*f*t) + .35*np.sin(4*np.pi*f*t)*np.exp(-9*t) + .12*np.sin(8*np.pi*f*t)*np.exp(-20*t)) * np.exp(-5*t) * np.minimum(1, t/.004)
t = np.arange(int(SR * .22)) / SR
kick = np.sin(2*np.pi*(48*t + 9*(1 - np.exp(-28*t)))) * np.exp(-16*t)
r = np.random.default_rng(1); h = r.standard_normal(int(SR * .05)); hat = np.diff(h, prepend=0) * np.exp(-np.arange(len(h)) / SR * 90)
chords = [(60, 64, 67, 72), (57, 60, 64, 69), (53, 57, 60, 65), (55, 59, 62, 67)]
arp = [0, 2, 1, 3, 2, 1, 3, 2]
for b in range(int(DUR / BEAT) + 1):
    c = chords[b // 4 % 4]; T = b * BEAT
    for e in range(2): add(T + e*BEAT/2, pluck(c[arp[(b*2 + e) % 8]] + 12), .16)
    if b % 4 == 0: add(T, pluck(c[0] - 12, 2.0), .32)
    if b % 2 == 0: add(T, kick, .38)
    add(T + BEAT/2, hat, .035)
mix = mix[:n]; k = int(SR * .8); mix[-k:] *= np.linspace(1, 0, k)
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
w.writeframes((np.clip(mix, -1, 1) * 30000).astype('<i2').tobytes()); w.close()
