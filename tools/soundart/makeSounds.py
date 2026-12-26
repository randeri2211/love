# Makes the placeholder sound effects of the game out of noise and simple waves, one wav each in assets/sounds
# Run from the game folder: python tools/soundart/makeSounds.py [name ...]
# It only writes a file that isnt there yet, so a sound you replaced is safe. Name some to make those again
import os, sys, wave
import numpy as np
from scipy.signal import butter, sosfilt

RATE = 44100
OUT = os.path.join("assets", "sounds")
rng = np.random.default_rng(7)

def t(sec): return np.arange(int(RATE * sec)) / RATE
def noise(sec): return rng.uniform(-1, 1, int(RATE * sec))
def band(x, low, high):
    return sosfilt(butter(2, [low, min(high, RATE / 2 - 100)], "band", fs=RATE, output="sos"), x)
def low(x, f): return sosfilt(butter(2, f, "low", fs=RATE, output="sos"), x)
def decay(sec, k, attack=0.003):
    a = t(sec); return np.minimum(1, a / attack) * np.exp(-a * k)
def sweep(sec, f0, f1, shape="sine", curve=1.0):
    # A tone sliding from f0 to f1
    p = (t(sec) / sec) ** curve; f = f0 * (f1 / f0) ** p; ph = np.cumsum(f) / RATE
    if shape == "square": return np.sign(np.sin(2 * np.pi * ph)) * 0.6
    if shape == "tri": return 2 * np.abs(2 * (ph % 1) - 1) - 1
    if shape == "saw": return (2 * (ph % 1) - 1) * 0.6
    return np.sin(2 * np.pi * ph)
def mix(*parts):
    # (start second, samples) laid over each other
    n = max(int(s * RATE) + len(x) for s, x in parts); y = np.zeros(n)
    for s, x in parts: i = int(s * RATE); y[i:i + len(x)] += x
    return y
def notes(freqs, step, sec, k, shape="tri"):
    return mix(*[(i * step, sweep(sec, f, f, shape) * decay(sec, k)) for i, f in enumerate(freqs)])
def crumbs(sec, count, lo, hi, k):
    # Little knocks scattered over a moment: rubble, chips, splinters
    return mix(*[(rng.uniform(0, sec) ** 1.3, band(noise(0.05), lo, hi) * decay(0.05, k) * rng.uniform(0.3, 1)) for _ in range(count)])
def chime(freqs, sec, k):
    return sum(np.sin(2 * np.pi * f * t(sec)) * decay(sec, k * (1 + i * 0.4)) / (i + 1) for i, f in enumerate(freqs))
def looped(x, fade=0.3):
    # The end crossfaded into the start, so it goes round without a click
    n = int(fade * RATE); r = np.sqrt(np.linspace(0, 1, n)); y = x[:-n].copy(); y[:n] = x[:n] * r + x[-n:] * r[::-1]; return y

def swell(sec, peak, fall=3.0):
    # Grows up to peak(a part of its length), then dies away
    p = t(sec) / sec; return np.where(p < peak, (p / peak) ** 1.6, np.exp(-(p - peak) / (1 - peak) * fall))
def rough(sec, rate, depth):
    # An uneven shaking, 1 - depth to 1: grinding stone, flames, wind
    r = low(noise(sec), rate); r = (r - r.min()) / (r.max() - r.min()); return 1 - depth + depth * r
def ring(freqs, sec, k):
    # Struck metal: tones that dont fit together, each beating with a close twin
    return sum((np.sin(2 * np.pi * f * t(sec)) + np.sin(2 * np.pi * f * 1.004 * t(sec))) * decay(sec, k * (1 + i * 0.3)) / (i + 2) for i, f in enumerate(freqs))
def croak(sec, rate0, rate1, tones):
    # Throat pulses, each a short ringing of the tones
    y, at = [], 0.0
    while at < sec:
        rate = rate0 + (rate1 - rate0) * at / sec
        y.append((at, sum(np.sin(2 * np.pi * f * t(0.07)) * a for f, a in tones) * decay(0.07, 55, 0.001) * rng.uniform(0.75, 1))); at += 1 / rate
    return mix(*y)
def plates(sec, count):
    # Armor knocking together: short and dull, the tones die before they can ring
    def knock():
        f = rng.uniform(380, 900); return (band(noise(0.06), f * 0.7, f * 3.2) * 1.5 + sweep(0.06, f, f * 0.9) * 0.35 + sweep(0.06, f * 2.37, f * 2.2) * 0.2) * decay(0.06, 75, 0.001)
    return mix(*[(at, knock() * rng.uniform(0.5, 1)) for at in rng.uniform(0, sec, count)])
def hoof(size):
    # A hoof on soft ground: a dull thud and the dirt it throws, no knock in it. A bigger one is lower(size under 1)
    return mix((0, sweep(0.13, 170 * size, 75 * size) * decay(0.13, 30, 0.004) * 0.45), (0, band(noise(0.12), 170 * size, 900 * size) * decay(0.12, 36, 0.004) * 2.4), (0.015, band(noise(0.12), 500, 2200) * decay(0.12, 32, 0.012) * 1))
def step(low_, high, sec, body=0.3, grit=0, dirt=(900, 4000), toe=0.05):
    # A foot put down: the heel, the toe right after it and what crunches under them(grit little knocks). Only noise and a
    # touch of weight(body), a tone in it would knock. Every one is a little different
    a, b, c = rng.uniform(0.88, 1.12, 3)
    heel = band(noise(sec), low_ * a, high * a) * decay(sec, 4.5 / sec, 0.016)
    front = band(noise(sec), low_ * 1.2 * b, high * 1.15 * b) * decay(sec, 5.5 / sec, 0.018) * 0.55
    parts = [(0, heel * 2), (toe * c, front * 2), (0, low(noise(0.09), 150) * decay(0.09, 40, 0.012) * body * 6)]
    if grit: parts.append((0.004, crumbs(sec * 0.7, grit, dirt[0], dirt[1], 110) * 0.8))
    return mix(*parts)
def heel(low_, high, k, weight):
    # A high heel on a hard floor: the heel's tick, then the sole, softer. Many tones at once(low_ to high) that die at once(k),
    # a few clear ones ring like a hollow box
    def tick(f0, f1, sec=0.05):
        ring = sum(np.sin(2 * np.pi * f * t(sec) + rng.uniform(0, 6.28)) * decay(sec, k * (f / f0) ** 0.5, 0.001) for f in np.geomspace(f0, f1, 14) * rng.uniform(0.93, 1.07, 14))
        return ring / 5 + band(noise(sec), f0, f1) * decay(sec, k * 1.4, 0.001) * 1.6
    a = rng.uniform(0.95, 1.05)
    return mix((0, tick(low_ * a, high * a)), (0, low(noise(0.06), 220) * decay(0.06, 80, 0.003) * weight), (rng.uniform(0.06, 0.075), tick(low_ * 0.8 * a, high * 0.6 * a) * 0.3), (0.06, band(noise(0.07), 400, 1500) * decay(0.07, 60, 0.008) * 0.35))
def flutter(sec, rate0, rate1):
    # Lips flapping, slower and slower and never quite even: the opening between them, 0 to 1
    rate = np.linspace(rate0, rate1, int(RATE * sec)) * (0.8 + 0.4 * rough(sec, 6, 1)); return np.maximum(0, np.sin(2 * np.pi * np.cumsum(rate) / RATE)) ** 0.7
def snort(sec, rate0, rate1):
    # Breath blown out through the nose and lips
    f = 0.12 + 0.88 * flutter(sec, rate0, rate1); e = np.minimum(1, t(sec) / 0.03) * np.clip((sec - t(sec)) / (sec * 0.6), 0, 1)
    return (band(noise(sec), 180, 1100) * 1.5 + band(noise(sec), 1100, 3600) * 0.5 + low(noise(sec), 160) * 2) * f * e
def whinny(sec):
    # A horse's cry: up at once, then down in shakes, through the shape of a throat, with breath in it
    p = t(sec) / sec; shake = np.sin(2 * np.pi * np.cumsum(9 + 3 * p) / RATE)
    f0 = np.interp(p, (0, 0.12, 0.3, 1), (620, 980, 900, 430)) * (1 + 0.09 * np.clip(p * 5 - 0.6, 0, 1) * shake) * (1 + 0.012 * (rough(sec, 60, 2)))
    ph = np.cumsum(f0) / RATE; src = sum(np.sin(2 * np.pi * h * ph) / h ** 0.8 for h in range(1, 13)) + noise(sec) * 0.9
    voice = band(src, 700, 1300) + band(src, 1500, 2300) * 0.8 + band(src, 2800, 3800) * 0.45 + low(src, 600) * 0.3
    return voice * (0.55 + 0.45 * np.clip(shake + 0.4, 0, 1)) * np.minimum(1, t(sec) / 0.04) * np.clip((1 - p) / 0.35, 0, 1)
# What is walked on(see world_utils/footsteps), three of each so a walk isnt one sound over and over. Heard all the time, so
# they stay soft: little above 2000 Hz and no hard start(but for the heels on stone)
STEPS = {
    "Grass": lambda: mix((0, step(220, 1100, 0.14, 0.3)), (0.01, band(noise(0.15), 900, 2300) * swell(0.15, 0.35) * 0.45)),
    "Dirt": lambda: step(150, 850, 0.13, 0.45, 4, (350, 1100)),
    "Sand": lambda: mix((0, step(280, 1200, 0.18, 0.2)), (0, band(noise(0.21), 800, 2600) * swell(0.21, 0.35) * 0.6)),
    "Snow": lambda: mix((0, step(200, 950, 0.17, 0.3)), (0.01, crumbs(0.13, 26, 450, 1700, 90) * 0.8)),
    "Mud": lambda: mix((0, step(130, 800, 0.15, 0.5)), (0.05, band(noise(0.13), 350, 1500) * rough(0.13, 55, 0.95) * swell(0.13, 0.5) * 1.6)),
    "Wood": lambda: mix((0, step(160, 900, 0.1, 0.7)), (0, band(noise(0.09), 210, 420) * decay(0.09, 42, 0.004) * 2)),
    "Stone": lambda: heel(420, 2300, 130, 3.5),
}
def shaped(x, env): return x[:len(env)] * env[:len(x)]

SOUNDS = {
    # Screens and items
    "click": lambda: sweep(0.05, 900, 600, "tri") * decay(0.05, 70),
    "open": lambda: mix((0, band(noise(0.12), 300, 1400) * decay(0.12, 30)), (0.05, sweep(0.16, 190, 260, "tri") * decay(0.16, 22) * 0.7)),
    "pickup": lambda: notes([660, 990], 0.05, 0.12, 28),
    "craft": lambda: mix((0, chime([520, 1310, 2150], 0.3, 16)), (0.13, chime([620, 1560, 2600], 0.4, 12)), (0, band(noise(0.04), 800, 4000) * decay(0.04, 80))),
    "levelUp": lambda: notes([392, 523, 659, 784, 1047], 0.08, 0.5, 7),
    "learn": lambda: mix((0, chime([330, 495, 742, 1113], 1.6, 2.6)), (0.18, chime([440, 660, 990], 1.4, 3)), (0.4, chime([587, 880, 1320], 1.2, 3))),
    "place": lambda: mix((0, sweep(0.1, 170, 90) * decay(0.1, 35)), (0, band(noise(0.06), 300, 1800) * decay(0.06, 60) * 0.7)),
    # Blocks breaking, by what they are made of(see Block.sound)
    "breakStone": lambda: mix((0, band(noise(0.14), 250, 2200) * decay(0.14, 32)), (0, sweep(0.12, 150, 70) * decay(0.12, 30)), (0.02, crumbs(0.18, 9, 900, 4500, 90))),
    "breakDirt": lambda: mix((0, low(noise(0.18), 900) * decay(0.18, 26) * 2), (0.02, crumbs(0.12, 6, 200, 1200, 70))),
    "breakWood": lambda: mix((0, band(noise(0.09), 400, 1600) * decay(0.09, 45)), (0, sweep(0.12, 260, 150, "tri") * decay(0.12, 32)), (0.03, crumbs(0.12, 6, 700, 2600, 110))),
    "breakCrystal": lambda: mix((0, chime([1870, 2790, 4130, 5230], 0.4, 13)), (0, crumbs(0.2, 10, 3000, 9000, 100) * 0.8)),
    # Spells going off, by form
    "castBullet": lambda: mix((0, sweep(0.16, 720, 260, "tri") * decay(0.16, 20)), (0, band(noise(0.1), 900, 4000) * decay(0.1, 40) * 0.4)),
    "castLaser": lambda: mix((0, sweep(0.28, 420, 1250, "saw", 0.6) * decay(0.28, 11, 0.02) * 0.6), (0, sweep(0.28, 845, 2510, "sine", 0.6) * decay(0.28, 11, 0.02) * 0.4)),
    "castArea": lambda: mix((0, sweep(0.45, 210, 55) * decay(0.45, 8)), (0, low(noise(0.4), 1100) * decay(0.4, 11, 0.02))),
    "castSelf": lambda: notes([440, 554, 659], 0.06, 0.4, 9, "sine"),
    "castBlock": lambda: mix((0, chime([660, 1320, 1980], 0.35, 13)), (0, sweep(0.12, 130, 210) * decay(0.12, 22))),
    "castTrap": lambda: mix((0, sweep(0.14, 330, 180, "tri") * decay(0.14, 24)), (0.09, sweep(0.1, 900, 940) * decay(0.1, 34) * 0.5)),
    "laser": lambda: looped(low((sweep(1.8, 110, 110, "saw") + sweep(1.8, 165.5, 165.5, "saw") * 0.6) * (1 + 0.25 * np.sin(2 * np.pi * 10 * t(1.8))), 1800)),
    # Spells landing, by element
    "hit": lambda: mix((0, sweep(0.09, 320, 120) * decay(0.09, 38)), (0, band(noise(0.07), 600, 3000) * decay(0.07, 55) * 0.6)),
    "hitFire": lambda: mix((0, band(noise(0.35), 200, 1700) * decay(0.35, 13, 0.008) * 1.4), (0.03, crumbs(0.25, 9, 1500, 6000, 160) * 0.7)),
    "hitFrost": lambda: mix((0, chime([2350, 3520, 4700], 0.28, 18)), (0, crumbs(0.14, 8, 2500, 9000, 120))),
    "hitPoison": lambda: mix((0, sweep(0.1, 210, 480) * decay(0.1, 24)), (0.06, sweep(0.09, 260, 620) * decay(0.09, 30) * 0.8), (0, low(noise(0.16), 1300) * decay(0.16, 22))),
    "hitLightning": lambda: mix((0, band(noise(0.13), 1800, 9000) * decay(0.13, 30)), (0, sweep(0.1, 1700, 240, "square") * decay(0.1, 32) * 0.6)),
    "slam": lambda: mix((0, sweep(0.5, 120, 34) * decay(0.5, 8) * 1.5), (0, low(noise(0.35), 700) * decay(0.35, 12) * 1.6), (0.06, crumbs(0.35, 14, 300, 2200, 60) * 0.6)),
    "zap": lambda: band(noise(0.2), 1500, 9000) * decay(0.2, 18) * (0.4 + 0.6 * (np.sin(2 * np.pi * 63 * t(0.2)) > 0)),
    "thunder": lambda: mix((0, band(noise(0.25), 700, 7000) * decay(0.25, 16)), (0.03, low(noise(2.4), 210) * decay(2.4, 1.9, 0.03) * (0.7 + 0.3 * np.sin(2 * np.pi * 3.1 * t(2.4))) * 6)),
    "steam": lambda: band(noise(0.7), 2200, 9000) * decay(0.7, 5, 0.06),
    # Creatures
    "playerHurt": lambda: mix((0, sweep(0.18, 300, 140, "saw") * decay(0.18, 17)), (0, low(noise(0.1), 1500) * decay(0.1, 35))),
    "playerDie": lambda: notes([330, 262, 208, 131], 0.16, 0.5, 6),
    "jump": lambda: sweep(0.12, 210, 390) * decay(0.12, 20, 0.01),
    "block": lambda: mix((0, chime([830, 1390, 2270, 3310], 0.4, 14)), (0, band(noise(0.03), 1500, 7000) * decay(0.03, 110))),
    "enemyHurt": lambda: mix((0, sweep(0.14, 190, 105, "saw") * decay(0.14, 21)), (0, low(noise(0.08), 1100) * decay(0.08, 45))),
    "enemyDie": lambda: mix((0, sweep(0.5, 170, 58, "saw") * decay(0.5, 7)), (0.3, low(noise(0.2), 500) * decay(0.2, 22) * 2)),
    "slimeHurt": lambda: sweep(0.13, 420, 170) * decay(0.13, 20) * (1 + 0.5 * np.sin(2 * np.pi * 38 * t(0.13))),
    "slimeDie": lambda: mix((0, sweep(0.24, 520, 90) * decay(0.24, 12) * (1 + 0.6 * np.sin(2 * np.pi * 30 * t(0.24)))), (0.05, low(noise(0.2), 1500) * decay(0.2, 20))),
    "slimeHop": lambda: sweep(0.14, 130, 330) * decay(0.14, 19, 0.01),
    "boneHurt": lambda: crumbs(0.09, 5, 900, 3200, 95),
    "boneDie": lambda: mix((0, crumbs(0.45, 16, 700, 3400, 85)), (0, sweep(0.12, 240, 120, "tri") * decay(0.12, 28) * 0.6)),
    "bow": lambda: mix((0, sweep(0.16, 240, 150, "tri") * decay(0.16, 24)), (0.01, band(noise(0.16), 1500, 6000) * decay(0.16, 24, 0.02) * 0.5)),
    "swing": lambda: band(noise(0.26), 500, 2600) * np.sin(np.pi * t(0.26) / 0.26) ** 2,
    # Bosses
    "bossWake": lambda: mix((0, low(sweep(1.5, 62, 88, "saw", 0.5) + sweep(1.5, 93, 131, "saw", 0.5), 750) * decay(1.5, 1.8, 0.25) * 1.3), (0, low(noise(1.4), 260) * decay(1.4, 2.4, 0.2) * 3)),
    "bossCast": lambda: mix((0, sweep(0.5, 180, 540, "tri", 1.4) * np.minimum(1, t(0.5) / 0.3) * decay(0.5, 3)), (0, sweep(0.5, 271, 812, "sine", 1.4) * np.minimum(1, t(0.5) / 0.3) * decay(0.5, 3) * 0.5)),
    # What each boss sounds like before an attack(Tell) and when it goes off(see Boss.tellSound, Spell.castSound)
    "golemTell": lambda: mix((0, band(noise(0.95), 140, 850) * rough(0.95, 14, 0.9) * swell(0.95, 0.75) * 3.2), (0, sweep(0.95, 48, 72) * swell(0.95, 0.75) * 0.35), (0.1, crumbs(0.7, 18, 300, 1800, 60) * 1.1)),
    "golemFire": lambda: mix((0, sweep(0.5, 125, 42) * decay(0.5, 11)), (0, low(noise(0.4), 650) * decay(0.4, 11) * 2.8), (0.02, band(noise(0.5), 300, 1800) * rough(0.5, 30, 0.8) * decay(0.5, 9, 0.04) * 1.6), (0.05, crumbs(0.4, 12, 500, 2600, 80) * 0.5)),
    "golemBreath": lambda: mix((0, low(noise(1.9), 900) * rough(1.9, 18, 0.65) * np.minimum(1, t(1.9) / 0.2) * np.clip((1.9 - t(1.9)) / 0.5, 0, 1) * 2.4), (0, low(noise(1.9), 140) * np.minimum(1, t(1.9) / 0.2) * np.clip((1.9 - t(1.9)) / 0.5, 0, 1) * 4), (0.1, crumbs(1.5, 40, 900, 4000, 120) * 0.5)),
    "stormTell": lambda: mix((0, mix(*[(0.85 * u ** 0.55, band(noise(0.03), 1500, 9000) * decay(0.03, 130) * (0.3 + 0.7 * u)) for u in rng.uniform(0, 1, 42)])), (0, shaped(low(sweep(0.9, 60, 60, "saw") + sweep(0.9, 121, 121, "saw") * 0.6, 700) * rough(0.9, 25, 0.5), swell(0.9, 0.85) * 0.8))),
    "stormFire": lambda: mix((0, band(noise(0.06), 1200, 10000) * decay(0.06, 60) * 1.6), (0.03, band(noise(0.3), 900, 7000) * rough(0.3, 60, 1) ** 2 * decay(0.3, 12) * 1.5), (0, sweep(0.25, 150, 42) * decay(0.25, 15) * 1.1)),
    "stormGather": lambda: shaped(sum(band(noise(2.3), f, f * 1.7) * swell(2.3, p, 5) * g for f, p, g in ((160, 0.45, 1.2), (380, 0.7, 1), (800, 0.92, 0.9))) * rough(2.3, 5, 0.55), np.clip((2.3 - t(2.3)) / 0.15, 0, 1)),
    "phoenixTell": lambda: mix((0, shaped(sum(np.sin(2 * np.pi * h * np.cumsum(1150 + 650 * np.sin(np.pi * (t(0.6) / 0.6) ** 0.7) + 35 * np.sin(2 * np.pi * 31 * t(0.6))) / RATE) / h ** 1.1 for h in (1, 2, 3)) * rough(0.6, 90, 0.6), swell(0.6, 0.3, 3.5) * 0.6)), (0, band(noise(0.6), 2000, 7000) * swell(0.6, 0.3, 3.5) * 0.9), (0.1, crumbs(0.6, 14, 3000, 9000, 130) * 0.6)),
    "phoenixScreech": lambda: shaped(sum(np.sin(2 * np.pi * h * np.cumsum(np.interp(t(0.7) / 0.7, (0, 0.15, 0.5, 1), (900, 1750, 1500, 700)) * (1 + 0.03 * rough(0.7, 70, 2))) / RATE) / h for h in (1, 2, 3, 4)) * 0.5 * rough(0.7, 110, 0.75) + band(noise(0.7), 1200, 6000) * 0.8, swell(0.7, 0.15, 3)),
    "phoenixSwoop": lambda: mix((0, shaped(sum(band(noise(0.9), f, f * 2) * swell(0.9, p, 4) * g for f, p, g in ((220, 0.5, 1.4), (600, 0.42, 1.1), (1500, 0.36, 0.6))), np.clip((0.9 - t(0.9)) / 0.1, 0, 1)))),
    "phoenixIce": lambda: mix((0, mix(*[(0.75 * u, band(noise(0.04), 900, 7000) * decay(0.04, 95, 0.001) * (0.4 + 0.6 * u)) for u in rng.uniform(0, 1, 26)])), (0, band(noise(0.8), 350, 1500) * rough(0.8, 30, 0.9) * swell(0.8, 0.8, 4) * 0.7)),
    "phoenixGale": lambda: shaped(sum(band(noise(1.6), f, f * 1.6) * rough(1.6, r, 0.7) * g for f, r, g in ((180, 4, 1.4), (420, 6, 1.1), (1000, 9, 0.8), (2600, 14, 0.4))), np.minimum(1, t(1.6) / 0.12) * np.clip((1.6 - t(1.6)) / 0.5, 0, 1)),
    "phoenixFire": lambda: mix((0, band(noise(0.32), 2200, 8000) * np.sin(np.pi * t(0.32) / 0.32) ** 2 * 1.2), (0, crumbs(0.16, 12, 2500, 9500, 130)), (0.02, ring([2650, 3890, 5230], 0.25, 20) * 0.5)),
    "toadTell": lambda: mix((0, shaped(croak(0.8, 19, 34, ((150, 1), (330, 0.7), (780, 0.3))), swell(0.87, 0.8))), (0, low(noise(0.8), 260) * swell(0.8, 0.8) * 1.5)),
    "toadLeap": lambda: mix((0, shaped(croak(0.22, 26, 60, ((190, 1), (420, 0.7), (900, 0.3))), decay(0.22, 9, 0.01)) * 0.8), (0.03, band(noise(0.35), 200, 1300) * swell(0.35, 0.3, 3) * 1.2), (0, band(noise(0.12), 400, 2600) * decay(0.12, 35, 0.004))),
    "toadLand": lambda: mix((0, sweep(0.35, 120, 42) * decay(0.35, 11, 0.003) * 1.2), (0, band(noise(0.3), 160, 900) * decay(0.3, 13, 0.003) * 2.2), (0.02, band(noise(0.35), 700, 3800) * rough(0.35, 38, 0.8) * decay(0.35, 13, 0.01) * 0.9), (0.1, crumbs(0.4, 10, 300, 1800, 45) * 0.35)),
    "toadTongue": lambda: mix((0, band(noise(0.1), 900, 5000) * swell(0.1, 0.8, 3) * 0.7), (0.08, band(noise(0.1), 300, 2200) * decay(0.1, 42, 0.002) * 1.8), (0.09, sweep(0.09, 260, 110) * decay(0.09, 34) * 0.7)),
    "toadBite": lambda: mix((0, band(noise(0.09), 250, 1900) * decay(0.09, 40, 0.002) * 2), (0, sweep(0.16, 160, 70) * decay(0.16, 20, 0.002)), (0.12, band(noise(0.25), 180, 1000) * rough(0.25, 24, 0.95) * decay(0.25, 10, 0.03) * 1.3)),
    "toadGulp": lambda: shaped(sum(band(noise(2.2), f, f * 1.7) * rough(2.2, r, d) * g for f, r, d, g in ((160, 17, 0.9, 1.5), (380, 21, 0.8, 1.2), (900, 9, 0.6, 0.8), (2200, 12, 0.5, 0.4))), np.minimum(1, t(2.2) / 0.25) * np.clip((2.2 - t(2.2)) / 0.2, 0, 1)),
    "toadSink": lambda: mix((0, band(noise(0.8), 140, 700) * rough(0.8, 14, 1) * swell(0.8, 0.35, 2) * 1.8), *[(u * 0.7, (band(noise(0.07), 250, 1400) * 1.2 + sweep(0.07, 170 + 120 * u, 330 + 160 * u) * 0.35) * decay(0.07, 38, 0.006)) for u in rng.uniform(0, 1, 11)]),
    "toadBurst": lambda: mix((0, sweep(0.5, 105, 38) * decay(0.5, 8, 0.004) * 1.1), (0, band(noise(0.55), 180, 1500) * decay(0.55, 7, 0.004) * 2), (0, band(noise(0.45), 1200, 5200) * rough(0.45, 34, 0.8) * decay(0.45, 9, 0.01) * 0.8), (0.25, crumbs(0.6, 18, 250, 1800, 40) * 0.45)),
    "toadPop": lambda: mix((0, band(noise(0.05), 900, 6000) * decay(0.05, 90, 0.001) * 1.4), (0.01, band(noise(0.18), 300, 2000) * rough(0.18, 40, 0.8) * decay(0.18, 22, 0.004) * 1.2)),
    "toadFire": lambda: mix((0, sweep(0.16, 210, 75) * decay(0.16, 20) * 1.3), (0, low(noise(0.22), 1500) * rough(0.22, 45, 0.8) * decay(0.22, 16) * 1.8), (0.05, sweep(0.08, 240, 640) * decay(0.08, 32) * 0.7), (0.11, sweep(0.07, 310, 820) * decay(0.07, 38) * 0.5), (0.17, sweep(0.07, 260, 700) * decay(0.07, 38) * 0.4)),
    # The Knight Lord is weight: plates knocking, boots, a blade that lands. No ringing steel, it sounds like bells
    "lordTell": lambda: mix((0, plates(0.16, 6) * 1.6), (0.05, sweep(0.22, 105, 52) * decay(0.22, 17) * 0.7), (0.22, plates(0.2, 7) * 1.4), (0.28, sweep(0.25, 90, 45) * decay(0.25, 15) * 0.8), (0.1, band(noise(0.4), 250, 1100) * swell(0.4, 0.5) * 0.9)),
    "lordStep": lambda: mix((0, sweep(0.18, 110, 46) * decay(0.18, 22) * 0.7), (0, band(noise(0.1), 150, 900) * decay(0.1, 34) * 1.8), (0.02, plates(0.09, 5) * 1.1)),
    "lordSwing": lambda: band(noise(0.34), 110, 900) * np.sin(np.pi * (t(0.34) / 0.34) ** 1.5) ** 2,
    "lordHit": lambda: mix((0, sweep(0.55, 135, 34) * decay(0.55, 10) * 0.8), (0, band(noise(0.09), 300, 4500) * decay(0.09, 40) * 2.6), (0, band(noise(0.35), 150, 1000) * decay(0.35, 14) * 2.6), (0.01, plates(0.1, 5) * 1.2), (0.05, crumbs(0.45, 24, 350, 2800, 65) * 1.6)),
    "lordFire": lambda: mix((0, band(noise(0.45), 120, 1000) * np.sin(np.pi * (t(0.45) / 0.45) ** 0.5) ** 2 * 1.7), (0.03, sweep(0.4, 140, 40) * decay(0.4, 11) * 1.2), (0.03, low(noise(0.25), 700) * decay(0.25, 17) * 1.8)),
    # The Unicorn is a horse first
    "unicornSnort": lambda: mix((0, snort(0.55, 27, 15))),
    "unicornWhinny": lambda: mix((0, whinny(1.05)), (0.95, snort(0.3, 24, 17) * 0.35)),
    "unicornScrape": lambda: mix(*[(at, band(noise(0.2), 250, 2600) * rough(0.2, 80, 0.9) * swell(0.2, 0.35) * 1.2) for at in (0, 0.28)], *[(at, crumbs(0.16, 9, 300, 1800, 80) * 0.7) for at in (0.05, 0.33)], (0, hoof(1) * 0.5), (0.28, hoof(1) * 0.5)),
    "unicornHoof": lambda: hoof(1),
    "unicornGallop": lambda: mix((0, hoof(1.1) * 0.7), (0.09, hoof(1) * 0.8), (0.18, hoof(0.85) * 1.1)),
    "unicornStomp": lambda: mix((0, hoof(0.7) * 1.2), (0.045, hoof(0.62) * 1.2), (0, sweep(0.45, 120, 36) * decay(0.45, 11) * 0.5), (0, band(noise(0.3), 150, 1400) * decay(0.3, 15) * 2.2), (0.05, crumbs(0.35, 16, 300, 2000, 70) * 1.3)),
    "unicornFire": lambda: mix((0, band(noise(1), 350, 3200) * rough(1, 40, 0.5) * np.minimum(1, t(1) / 0.05) * np.clip((1 - t(1)) / 0.4, 0, 1)), (0, low(noise(1), 220) * decay(1, 3.5, 0.02) * 2.5), (0, sweep(0.3, 170, 55) * decay(0.3, 13))),
    "bossHurt": lambda: mix((0, sweep(0.16, 130, 72, "saw") * decay(0.16, 18)), (0, low(noise(0.12), 800) * decay(0.12, 30) * 1.4)),
    "bossDie": lambda: mix((0, low(sweep(1.8, 150, 32, "saw"), 900) * decay(1.8, 1.9)), (0, low(noise(1.6), 330) * decay(1.6, 2.4) * 3), (0.5, chime([392, 523, 784], 1.5, 2.6) * 0.7)),
    "gate": lambda: mix((0, low(noise(0.75), 420) * (0.6 + 0.4 * np.sin(2 * np.pi * 17 * t(0.75))) * decay(0.75, 1.6, 0.05) * 2.4), (0.68, sweep(0.3, 105, 48) * decay(0.3, 13) * 1.4)),
    # Weather, goes round
    "rain": lambda: looped(band(noise(3.4), 900, 7500) * 0.8 + mix((0, np.zeros(int(RATE * 3.4))), (0, crumbs(3, 260, 1800, 7000, 150)))[:int(RATE * 3.4)] * 0.9),
}
SOUNDS.update({f"step{ground}{i}": lambda make=make, top=4000 if ground == "Stone" else 2000: low(make(), top) for ground, make in STEPS.items() for i in (1, 2, 3)})

os.makedirs(OUT, exist_ok=True)
asked = sys.argv[1:]
for name, make in SOUNDS.items():
    path = os.path.join(OUT, name + ".wav")
    if (asked and name not in asked) or (not asked and os.path.exists(path)):
        continue
    x = make(); x = x - x.mean()
    x = np.tanh(x / np.abs(x).max() * 1.3)
    x = x / np.abs(x).max() * 0.85
    if name.startswith("step"): x *= min(1, 0.14 / np.sqrt((x ** 2).mean()))      # All as loud, or a walk limps
    if name not in ("rain", "laser"):
        n = min(len(x) // 4, 300); x[-n:] *= np.linspace(1, 0, n)      # No click at the end
    with wave.open(path, "wb") as f:
        f.setnchannels(1); f.setsampwidth(2); f.setframerate(RATE)
        f.writeframes((x * 32767).astype("<i2").tobytes())
    print(f"{name:14s} {len(x)/RATE:5.2f}s  loudness {np.sqrt((x**2).mean()):.2f}")
