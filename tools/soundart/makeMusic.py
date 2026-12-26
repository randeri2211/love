# Makes the music of the game out of instruments built from sines and noise: a harp, a wooden flute, bowed strings
# Run from the game folder: python tools/soundart/makeMusic.py [folder] [name ...], needs numpy and scipy
# Every piece is a circle: a note or echo running past the end goes on at the start, so it loops without a seam
import os, sys, wave
import numpy as np
from scipy.signal import butter, sosfiltfilt

RATE = 44100
rng = np.random.default_rng(11)


def hz(note): return 440 * 2 ** ((note - 69) / 12)      # From a midi note, 60 is the middle C
def t(sec): return np.arange(int(RATE * sec)) / RATE
def filtered(x, f, kind): return sosfiltfilt(butter(2, f, kind, fs=RATE, output="sos"), x)


class Piece:
    def __init__(self, bpm, bars, beats=4):
        self.beat = 60 / bpm
        self.beats = beats
        self.n = int(round(bars * beats * self.beat * RATE))
        self.dry, self.wet = np.zeros((2, self.n)), np.zeros((2, self.n))

    def add(self, beat, x, gain, pan=0., echo=.3, loose=.012):
        """Lays a sound at a beat, a little early or late like a hand would. pan -1 left to 1 right"""
        i = int((beat * self.beat + rng.normal(0, loose)) * RATE)
        at = np.arange(i, i + len(x)) % self.n
        for side, g in enumerate((np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4))):
            np.add.at(self.dry[side], at, x * gain * g)
            np.add.at(self.wet[side], at, x * gain * g * echo)

    def finish(self, room, dark, loud):
        """The echo of a room(seconds it lasts, how high its tones go), then everything to the same loudness"""
        out = []
        for side in range(2):
            a = t(room * 1.3)
            tail = filtered(rng.normal(0, 1, len(a)), dark, "low") * .6 + filtered(rng.normal(0, 1, len(a)), dark * .3, "low") * np.exp(-a * 1.0)
            tail = filtered(tail, 140, "high") * np.exp(-a * 6.9 / room) * np.minimum(1, a / .025)
            tail /= np.sqrt(np.sum(tail ** 2))
            out.append(self.dry[side] + np.fft.irfft(np.fft.rfft(self.wet[side]) * np.fft.rfft(tail, self.n), self.n))
        y = np.array(out)
        y -= y.mean(axis=1, keepdims=True)
        y *= 10 ** (loud / 20) / np.sqrt(np.mean(y ** 2))
        return np.tanh(y * 1.1) / 1.1


# Instruments
def harp(note, sec=3.5, bright=1.):
    """A plucked string: its high tones die first, so it starts clear and turns warm"""
    f, a, y = hz(note), t(sec), 0
    for k in range(1, 16):
        fk = f * k * np.sqrt(1 + .00012 * k * k)
        if fk > 9000:
            break
        y = y + np.sin(2 * np.pi * fk * a + rng.uniform(0, 6)) * abs(np.sin(np.pi * k * .23)) / k ** (1.75 - .3 * bright) * np.exp(-a * (.75 + f / 420 + k * .55))
    pluck = filtered(rng.normal(0, 1, len(a)), [300, 2200], "band") * np.exp(-a * 160) * .05
    return (y + pluck) * np.minimum(1, a / .004) * np.minimum(1, (sec - a) / .2)


def flute(note, sec, soft=.09):
    """Wood and breath: few overtones, a shake that comes in late, air blowing over it"""
    a = t(sec + .18)
    e = np.minimum(1, a / soft) ** 1.3 * np.clip((sec + .18 - a) / .22, 0, 1) ** 1.4 * (.86 + .14 * np.exp(-a * 3))
    shake = np.sin(2 * np.pi * 4.7 * a + rng.uniform(0, 1)) * np.clip((a - .35) / .6, 0, 1)
    drift = filtered(rng.normal(0, 1, len(a)), 3, "low")
    drift /= np.abs(drift).max() + 1e-9
    ph = 2 * np.pi * np.cumsum(hz(note) * (1 + .0032 * shake + .0012 * drift - .012 * np.exp(-a * 28))) / RATE
    y = np.sin(ph) + .2 * np.sin(2 * ph + .4) * e + .09 * np.sin(3 * ph) * e + .025 * np.sin(4 * ph)
    air = filtered(rng.normal(0, 1, len(a)), [hz(note) * .9, min(9000, hz(note) * 4)], "band")
    return (y * (1 + .06 * shake) + air * (.05 + .16 * np.exp(-a * 14))) * e


def strings(note, sec, rise=1.2, dark=1100):
    """A few players bowing together, none quite in tune with the others"""
    a, y = t(sec + rise), 0
    for _ in range(5):
        f = hz(note) * 2 ** (rng.normal(0, 5) / 1200)
        ph = 2 * np.pi * np.cumsum(f * (1 + .002 * np.sin(2 * np.pi * rng.uniform(4, 5.5) * a + rng.uniform(0, 6)))) / RATE + rng.uniform(0, 6)
        for k in range(1, 12):
            if f * k > 5000:
                break
            y = y + np.sin(ph * k) / k / (1 + (f * k / dark) ** 2)
    e = np.clip(a / rise, 0, 1) * np.clip((sec + rise - a) / rise, 0, 1)
    return y / 5 * np.sin(e * np.pi / 2) ** 1.5


def drop():
    """Water falling into a pool far off"""
    a = t(.25)
    f = rng.uniform(500, 900)
    return np.sin(2 * np.pi * np.cumsum(f * (1 + .7 * a / .25)) / RATE) * np.exp(-a * 34) * np.minimum(1, a / .004)


def air(n, lo, hi):
    """Wind through a tunnel, coming and going. As long as the piece and already a circle"""
    f = np.fft.rfft(rng.normal(0, 1, n))
    q = np.fft.rfftfreq(n, 1 / RATE)
    y = np.fft.irfft(f * np.exp(-((np.log(np.maximum(q, 1)) - np.log(np.sqrt(lo * hi))) / np.log(hi / lo) * 2) ** 2), n)
    p = np.arange(n) / n * 2 * np.pi
    return y / np.abs(y).max() * (.55 + .25 * np.sin(p * 3 + 1) + .2 * np.sin(p * 7))


# Pieces
def tune(piece, beat, notes, play):
    """Notes one after the other: (note or None, beats)"""
    for note, long in notes:
        if note is not None:
            play(beat, note, long)
        beat += long


def day():
    """A calm walk in D: the harp alone, the flute joins, the strings lift it, and the harp takes the tune home"""
    p = Piece(80, 32)
    D, Bm, G, A, Fm, Em = (38, 57, 62, 66), (35, 54, 62, 66), (31, 55, 59, 66), (33, 57, 61, 64), (42, 57, 61, 66), (40, 55, 59, 66)
    Gb, As = (31, 55, 62, 71), (33, 57, 62, 64)
    first, middle = (D, Bm, G, A, D, Fm, G, As), (Gb, A, Fm, Bm, Em, G, As, A)
    song = first + first + middle + first
    walk = ((0, 0), (.5, 1), (1, 2), (1.5, 3), (2, 2), (2.5, 1), (3, 3), (3.5, 2))
    for bar, chord in enumerate(song):
        part, b = bar // 8, bar * 4
        for i, (at, k) in enumerate(walk):
            if part == 0 and bar % 2 == 1 and i in (5, 7) or part == 3 and i in (1, 5):
                continue        # Room to breathe
            note = chord[k] + (12 if k == 0 else 0)
            p.add(b + at, harp(note), (.5 if i == 0 else .3 + .05 * (i == 4)) * rng.uniform(.85, 1.1), -.35 + .1 * k, .35)
        p.add(b, harp(chord[0], 4.5, .6), .5, -.1, .2)
        if part > 0:
            level = (0, .1, .17, .11)[part]
            for k in (1, 2, 3):
                p.add(b, strings(chord[k], 4 * p.beat), level, (-.6, .1, .6)[k - 1], .5, 0)
            p.add(b, strings(chord[0] + 12, 4 * p.beat, .8, 500), level * 1.3, 0, .3, 0)
    A1 = ((69, 1.5), (71, .5), (74, 2), (78, 1.5), (76, .5), (74, 2), (71, 1), (74, 1), (76, 1), (74, 1), (73, 1.5), (71, .5), (69, 2),
        (69, 1.5), (71, .5), (74, 1), (78, 1), (81, 1.5), (78, .5), (73, 2), (74, 1), (71, 1), (79, 1.5), (78, .5), (76, 3), (None, 1))
    B1 = ((83, 2), (81, 1), (79, 1), (81, 1.5), (79, .5), (76, 2), (81, 1), (78, 1), (73, 2), (74, 1.5), (76, .5), (78, 2),
        (79, 1), (78, 1), (76, 1), (71, 1), (74, 1.5), (76, .5), (79, 2), (78, 1), (76, 3), (None, 4))
    blow = lambda gain: lambda at, note, long: p.add(at, flute(note, long * p.beat * .94), gain * rng.uniform(.9, 1.05), .2, .55)
    tune(p, 32, A1, blow(.23))
    tune(p, 64, B1, blow(.22))
    tune(p, 96, A1[:-2] + ((76, 2), (None, 2)), lambda at, note, long: p.add(at, harp(note, 3.5, 1.2), .6, .2, .5))
    for bar, note in ((2, 78), (4, 81), (7, 76), (23, 81), (31, 81)):        # High drops of the harp where the tune rests
        p.add(bar * 4 + 2, harp(note, 3), .3, .5, .8)
        p.add(bar * 4 + 2.5, harp(note - 5 if note != 76 else 74, 3), .22, .55, .8)
    return p.finish(1.9, 4200, -21)


def caves():
    """Slow and dark in D minor: a low bowed floor, single strings far apart, a flute somewhere further in"""
    p = Piece(56, 24)
    chords = ((38, 57, 62, 64), (34, 58, 62, 65), (31, 58, 62, 64), (33, 57, 62, 64),
        (38, 57, 60, 65), (41, 57, 60, 67), (34, 57, 62, 65), (33, 56, 59, 64),
        (31, 55, 58, 62), (38, 57, 62, 65), (39, 55, 58, 62), (33, 57, 62, 64))
    for i, c in enumerate(chords):
        b, sec = i * 8, 8 * p.beat
        p.add(b, strings(c[0], sec, 2.6, 320), .5, 0, .35, 0)
        p.add(b, strings(c[0] + 12, sec, 3, 420), .2, -.2, .5, 0)
        for k in (1, 2, 3):
            p.add(b + .5 * k, strings(c[k], sec - 1.5, 3.2, 650), .085, (-.7, .2, .7)[k - 1], .9, 0)
        picks = ((0, 0, .5), (1.5, 1, .3), (3, 3, .34), (5, 2, .26)) if i % 3 != 2 else ((0, 0, .5), (4, 3, .3), (4.5, 1, .2))
        for at, k, gain in picks:
            p.add(b + at, harp(c[k] + (12 if k == 0 else 0), 5, .5), gain, rng.uniform(-.6, .6), 1.0, .03)
    far = lambda at, note, long: p.add(at, flute(note, long * p.beat, .22), .1, .45, 1.9, .03)
    tune(p, 18, ((74, 2), (77, 1), (76, 3), (None, 2), (74, 1), (72, 1), (69, 4)), far)
    tune(p, 50, ((69, 1.5), (74, 1.5), (72, 3), (None, 2), (71, 2), (68, 1), (69, 1), (70, 4)), far)
    tune(p, 80, ((70, 2), (67, 3), (None, 3), (69, 4)), far)
    for _ in range(15):
        p.add(rng.uniform(0, 96), drop(), rng.uniform(.03, .08), rng.uniform(-.9, .9), 1.8)
    for side in range(2):
        p.dry[side] += air(p.n, 90, 420) * .1
    return p.finish(4.6, 2600, -22)


def save(path, y):
    """A wav in full quality, the game's own format comes after"""
    with wave.open(path, "wb") as out:
        out.setnchannels(2); out.setsampwidth(2); out.setframerate(RATE)
        out.writeframes((np.clip(y.T, -1, 1) * 32767).astype("<i2").tobytes())


PIECES = {"day": day, "caves": caves}
if __name__ == "__main__":
    folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join("previews", "music")
    os.makedirs(folder, exist_ok=True)
    for name in sys.argv[2:] or PIECES:
        save(os.path.join(folder, name + ".wav"), PIECES[name]())
        print("made", name)
