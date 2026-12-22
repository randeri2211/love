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
    "bossHurt": lambda: mix((0, sweep(0.16, 130, 72, "saw") * decay(0.16, 18)), (0, low(noise(0.12), 800) * decay(0.12, 30) * 1.4)),
    "bossDie": lambda: mix((0, low(sweep(1.8, 150, 32, "saw"), 900) * decay(1.8, 1.9)), (0, low(noise(1.6), 330) * decay(1.6, 2.4) * 3), (0.5, chime([392, 523, 784], 1.5, 2.6) * 0.7)),
    "gate": lambda: mix((0, low(noise(0.75), 420) * (0.6 + 0.4 * np.sin(2 * np.pi * 17 * t(0.75))) * decay(0.75, 1.6, 0.05) * 2.4), (0.68, sweep(0.3, 105, 48) * decay(0.3, 13) * 1.4)),
    # Weather, goes round
    "rain": lambda: looped(band(noise(3.4), 900, 7500) * 0.8 + mix((0, np.zeros(int(RATE * 3.4))), (0, crumbs(3, 260, 1800, 7000, 150)))[:int(RATE * 3.4)] * 0.9),
}

os.makedirs(OUT, exist_ok=True)
asked = sys.argv[1:]
for name, make in SOUNDS.items():
    path = os.path.join(OUT, name + ".wav")
    if (asked and name not in asked) or (not asked and os.path.exists(path)):
        continue
    x = make(); x = x - x.mean()
    x = np.tanh(x / np.abs(x).max() * 1.3)
    x = x / np.abs(x).max() * 0.85
    if name not in ("rain", "laser"):
        n = min(len(x) // 4, 300); x[-n:] *= np.linspace(1, 0, n)      # No click at the end
    with wave.open(path, "wb") as f:
        f.setnchannels(1); f.setsampwidth(2); f.setframerate(RATE)
        f.writeframes((x * 32767).astype("<i2").tobytes())
    print(f"{name:14s} {len(x)/RATE:5.2f}s  loudness {np.sqrt((x**2).mean()):.2f}")
