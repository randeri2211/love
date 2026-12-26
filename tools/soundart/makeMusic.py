# Makes the music of the game out of instruments built from sines and noise: strings, winds, voices, wood, glass and metal
# Run from the game folder: python tools/soundart/makeMusic.py [name ...], needs numpy, scipy and av(it writes the mp3)
# Writes assets/sounds/music/<name>.mp3, what plays when is in world_utils/music
# Every piece is a circle: a note or echo running past the end goes on at the start, so it loops without a seam
import os, sys
import av
import numpy as np
from scipy.signal import butter, sosfiltfilt

RATE = 44100
rng = np.random.default_rng(11)     # Every piece starts it over, so it comes out the same however many are made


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


def bell(note, sec=4.):
    """Ice or glass struck lightly: a few tones that dont quite belong together"""
    f, a = hz(note), t(sec)
    y = sum(g * np.sin(2 * np.pi * f * r * a + rng.uniform(0, 6)) * np.exp(-a * d) for r, g, d in ((1, 1, 1.3), (2.0, .3, 2.2), (2.76, .22, 3.4), (5.4, .07, 7)))
    return y * np.minimum(1, a / .006) * np.minimum(1, (sec - a) / .3)


def choir(note, sec, vowel="oo", rise=1.4):
    """A few people singing one vowel: the throat lets some tones through and holds the others back"""
    a, y = t(sec + rise), 0
    throat = {"oo": ((330, 1, 90), (780, .35, 130), (2500, .03, 250)), "ah": ((680, 1, 150), (1120, .6, 170), (2700, .12, 300))}[vowel]
    for _ in range(6):
        wobble = .004 * np.sin(2 * np.pi * rng.uniform(4.6, 5.8) * a + rng.uniform(0, 6)) * np.clip(a / 1.2, 0, 1)
        f = hz(note) * 2 ** (rng.normal(0, 7) / 1200)
        ph = 2 * np.pi * np.cumsum(f * (1 + wobble)) / RATE + rng.uniform(0, 6)
        for k in range(1, 24):
            if f * k > 3600:
                break
            y = y + np.sin(ph * k + k) * (.12 / k + sum(g * np.exp(-((f * k - c) / w) ** 2) for c, g, w in throat)) / k ** .5
    e = np.clip(a / rise, 0, 1) * np.clip((sec + rise - a) / rise, 0, 1)
    breath = filtered(rng.normal(0, 1, len(a)), [500, 2600], "band") * .02
    return (y / 6 + breath) * np.sin(e * np.pi / 2) ** 1.6


def clarinet(note, sec, soft=.07):
    """A reed in a tube, which only sounds every other overtone: hollow and dark"""
    a = t(sec + .14)
    e = np.minimum(1, a / soft) * np.clip((sec + .14 - a) / .16, 0, 1) ** 1.2
    ph = 2 * np.pi * np.cumsum(hz(note) * (1 + .0022 * np.sin(2 * np.pi * 4.9 * a) * np.clip((a - .5) / .6, 0, 1) - .01 * np.exp(-a * 30))) / RATE
    y = sum(g * np.sin(k * ph) * e ** (k * .25) for k, g in ((1, 1), (2, .05), (3, .42), (4, .04), (5, .2), (7, .1), (9, .04)))
    return (y + filtered(rng.normal(0, 1, len(a)), [600, 2500], "band") * .02) * e


def horn(note, sec, soft=.09):
    """Brass: the harder it is blown the brighter it gets, so its high tones come after the low ones"""
    a, y = t(sec + .2), 0
    e = np.minimum(1, a / soft) ** 1.5 * np.clip((sec + .2 - a) / .24, 0, 1) * (.8 + .2 * np.exp(-a * 5))
    for _ in range(3):
        f = hz(note) * 2 ** (rng.normal(0, 4) / 1200)
        ph = 2 * np.pi * np.cumsum(f * (1 + .0018 * np.sin(2 * np.pi * 5.1 * a + rng.uniform(0, 6)) - .015 * np.exp(-a * 25))) / RATE
        for k in range(1, 14):
            if f * k > 5000:
                break
            y = y + np.sin(k * ph) * e ** (1 + k * .35) / k ** .75 / (1 + (f * k / 1500) ** 2)
    return y / 3


def marimba(note, sec=1.4):
    """A wooden bar over a tube, hit with something soft"""
    f, a = hz(note), t(sec)
    y = np.sin(2 * np.pi * f * a) * np.exp(-a * (3.2 + f / 260)) + .28 * np.sin(2 * np.pi * f * 3.93 * a) * np.exp(-a * 16) + .08 * np.sin(2 * np.pi * f * 9.2 * a) * np.exp(-a * 40)
    knock = filtered(rng.normal(0, 1, len(a)), [250, 1500], "band") * np.exp(-a * 110) * .25
    return (y + knock) * np.minimum(1, a / .003) * np.minimum(1, (sec - a) / .1)


def musicbox(note, sec=2.6):
    """Small steel teeth plucked by a turning drum"""
    f, a = hz(note), t(sec)
    y = sum(g * np.sin(2 * np.pi * f * r * a + rng.uniform(0, 6)) * np.exp(-a * d) for r, g, d in ((1, 1, 2.1), (2.003, .18, 4), (3.01, .1, 6), (6.27, .12, 18)) if f * r < 9000)
    return y * np.minimum(1, a / .002) * np.minimum(1, (sec - a) / .2)


def glass(note, sec, rise=.7):
    """A wet finger around the rim of a glass"""
    a = t(sec + rise)
    ph = 2 * np.pi * np.cumsum(hz(note) * (1 + .0015 * np.sin(2 * np.pi * .7 * a + rng.uniform(0, 6)))) / RATE
    y = np.sin(ph) + .12 * np.sin(2.32 * ph) + .06 * np.sin(4.25 * ph)
    return y * (.8 + .2 * np.sin(2 * np.pi * 3.3 * a + rng.uniform(0, 6))) * np.sin(np.clip(a / rise, 0, 1) * np.clip((sec + rise - a) / rise, 0, 1) * np.pi / 2) ** 1.4


def moan(f, sec, bend=-.12):
    """Metal rods bowed over water: tones that dont belong together, all sliding the same way"""
    a = t(sec)
    slide = 1 + bend * np.sin(np.linspace(0, np.pi * 1.3, len(a))) + .006 * np.sin(2 * np.pi * 2.3 * a)
    ph = 2 * np.pi * np.cumsum(f * slide) / RATE
    y = sum(g * np.sin(r * ph + rng.uniform(0, 6)) * (.7 + .3 * np.sin(2 * np.pi * rng.uniform(.4, 1.3) * a + rng.uniform(0, 6))) for r, g in ((1, 1), (1.43, .6), (2.17, .4), (2.91, .2), (4.3, .08)))
    return y * np.sin(np.linspace(0, np.pi, len(a))) ** 1.5


def shaker(sec=.12, lo=2500, hi=7000):
    a = t(sec)
    return filtered(rng.normal(0, 1, len(a)), [lo, hi], "band") * np.minimum(1, a / .025) * np.exp(-a * 32)


def drum(f=70, sec=.7, skin=.25):
    """A big frame drum: the note falls as it fades, a soft beater on the skin"""
    a = t(sec)
    y = np.sin(2 * np.pi * np.cumsum(f * (1 + .7 * np.exp(-a * 30))) / RATE) * np.exp(-a * 6.5)
    return (y + filtered(rng.normal(0, 1, len(a)), [150, 1100], "band") * np.exp(-a * 38) * skin) * np.minimum(1, a / .003) * np.minimum(1, (sec - a) / .1)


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
    B1 = ((83, 2), (81, 1), (79, 1), (81, 1.5), (79, .5), (76, 2), (81, 1), (78, 1), (73, 2), (74, 1.5), (76, .5), (78, 2),
        (79, 1), (78, 1), (76, 1), (71, 1), (74, 1.5), (76, .5), (79, 2), (78, 1), (76, 3), (None, 4))
    blow = lambda gain: lambda at, note, long: p.add(at, flute(note, long * p.beat * .94), gain * rng.uniform(.9, 1.05), .2, .55)
    tune(p, 32, WALK, blow(.23))
    tune(p, 64, B1, blow(.22))
    tune(p, 96, WALK[:-2] + ((76, 2), (None, 2)), lambda at, note, long: p.add(at, harp(note, 3.5, 1.2), .6, .2, .5))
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


# The tune of the day, the title plays it too. 8 bars in D
WALK = ((69, 1.5), (71, .5), (74, 2), (78, 1.5), (76, .5), (74, 2), (71, 1), (74, 1), (76, 1), (74, 1), (73, 1.5), (71, .5), (69, 2),
    (69, 1.5), (71, .5), (74, 1), (78, 1), (81, 1.5), (78, .5), (73, 2), (74, 1), (71, 1), (79, 1.5), (78, .5), (76, 3), (None, 1))


def pad(p, beat, chord, beats, gain, rise=1.6, dark=900, echo=.6):
    """A chord bowed softly: its lowest note low, the others spread from left to right"""
    p.add(beat, strings(chord[0] + 12, beats * p.beat, rise, dark * .5), gain * 1.4, 0, echo * .6, 0)
    for k in (1, 2, 3):
        p.add(beat, strings(chord[k], beats * p.beat, rise, dark), gain, (-.6, .1, .6)[k - 1], echo, 0)


def title():
    """The tune of the day, slower and wide open: harp first, then strings under it, then the flute"""
    p = Piece(63, 24)
    chords = ((38, 57, 62, 66), (35, 54, 62, 66), (31, 55, 59, 66), (33, 57, 61, 64), (38, 57, 62, 66), (42, 57, 61, 66), (31, 55, 59, 66), (33, 57, 62, 64))
    for bar in range(24):
        part, b, c = bar // 8, bar * 4, chords[bar % 8]
        for at, note, gain in ((0, c[0], .5), (1, c[1], .28), (1.5, c[2], .28), (2, c[3], .32), (3, c[2], .26)):
            if part != 1 or at != 1.5:
                p.add(b + at, harp(note, 4.5, .7), gain * rng.uniform(.88, 1.08), rng.uniform(-.4, .2), .55)
        pad(p, b, c, 4, (.07, .12, .14)[part])
        if bar % 4 == 3:
            p.add(b + 2.5, harp(81, 3.5), .2, .5, 1.1)
            p.add(b + 3, harp(76, 3.5), .16, .55, 1.1)
    tune(p, 32, WALK, lambda at, note, long: p.add(at, harp(note, 4.5, 1.1), .55, .15, .6))
    tune(p, 64, WALK, lambda at, note, long: p.add(at, flute(note, long * p.beat * .94, .13), .22, .2, .9))
    return p.finish(3.2, 3800, -21)


def dusk():
    """The day going down, played once before the night. A low D slips in under the day, then its tune loses its light"""
    p = Piece(66, 17)
    for b, low, gain in ((0, 38, .3), (16, 38, .45), (34, 38, .6)):
        p.add(b, strings(low, 20 * p.beat, 5, 300), gain, -.1, .4, 0)
        p.add(b, strings(low + 7, 20 * p.beat, 5.5, 380), gain * .5, .2, .5, 0)
    for b, chord, gain in ((8, (38, 57, 62, 66), .3), (12, (35, 54, 62, 66), .28), (16, (31, 55, 58, 62), .25), (20, (38, 57, 62, 65), .2)):      # The third chord is the first dark one
        for at, k in ((0, 0), (1, 1), (2, 2), (3, 3)):
            p.add(b + at, harp(chord[k], 4.5, .6), gain, -.3 + .2 * k, .7, .02)
    tune(p, 8, ((69, 1.5), (71, .5), (74, 2), (78, 1.5), (76, .5), (74, 2)), lambda at, note, long: p.add(at, flute(note, long * p.beat * .95, .13), .15, .2, .9))
    tune(p, 20, ((69, 2), (70, 1), (74, 3), (77, 2), (76, 1), (74, 4)), lambda at, note, long: p.add(at, musicbox(note), .28, .3, 1.1, .02))
    for b, note, pan in ((22, 57, 0), (24, 62, -.4), (26, 65, .4)):
        p.add(b, choir(note, 13 * p.beat, "oo", 4), .19, pan, 1.1, 0)
    p.add(36, moan(310, 6), .05, .6, 1.4, 0)
    tune(p, 37, ((69, 3), (70, 3), (69, 6)), lambda at, note, long: p.add(at, glass(note, long * p.beat), .05, -.2, 1.3, .02))
    p.add(46, choir(57, 8 * p.beat, "oo", 4), .18, .1, 1.1, 0)
    p.add(48, drum(48, 1.1, .05), .4, 0, .7)
    p.add(53, moan(230, 7, .1), .06, -.6, 1.4, 0)
    return p.finish(4.2, 2600, -23)


# What night() and nightLit() share, so the game can blend one into the other at any moment and only the color changes:
# the speed, the beat under them, when the box plucks and the rhythm of the tune. (light note, dark note, beats)
NIGHT_PLUCKS = (0, 1, 2, 2.5, 3, 4, 5, 6, 7), (0, 1, 2, 4, 5, 6, 6.5)       # One bar pair, the next
NIGHT_TUNE = ((69, 69, 1.5), (72, 70, .5), (74, 74, 2), (77, 77, 3), (76, 75, 1), (74, 74, 2), (70, 70, 1), (72, 69, 1), (74, 65, 4),
    (72, 69, 2), (69, 68, 1), (72, 69, 1), (77, 74, 3), (None, None, 1), (79, 75, 2), (77, 74, 1), (75, 70, 1), (74, 67, 4),
    (69, 69, 1.5), (72, 70, .5), (74, 74, 2), (77, 77, 3), (79, 80, 1), (79, 79, 2), (77, 77, 1), (74, 74, 1), (70, 70, 4),
    (75, 75, 2), (74, 74, 1), (70, 70, 1), (67, 67, 4), (69, 69, 3), (74, 70, 1), (73, 73, 3), (None, None, 1))


def night():
    """Something is out there: voices without words over a D that never moves, bowed metal, and the day's tune gone wrong"""
    p = Piece(60, 32)
    Dm, Bb, Eb, A, Gm = (57, 62, 65), (58, 62, 65), (55, 58, 63), (57, 61, 64), (55, 58, 62)
    chords = (Dm, Bb, Dm, Eb, Dm, Gm, Eb, A) * 2       # 2 bars each
    for i, c in enumerate(chords):
        b = i * 8
        p.add(b, strings(38, 8 * p.beat, 2.5, 260), .5, 0, .35, 0)
        for k in range(3):
            p.add(b + .4 * k, choir(c[k], 7 * p.beat, "oo", 2.6), .11, (-.7, 0, .7)[k], 1., 0)
        for at in (0, 4):       # A heart, on the beat the wood keeps in the light
            p.add(b + at, drum(46, 1.1, .06), .5, 0, .6, .004)
            p.add(b + at + .5, drum(42, 1.1, .04), .26, 0, .6, .004)
        for e, at in enumerate(NIGHT_PLUCKS[i % 2]):       # A clockwork that never finds the right note
            note = 68 if at == 2 and i % 4 != 3 else c[(0, 1, 2, 1, 0, 2, 1, 2, 1)[e]]
            p.add(b + at, musicbox(note, 2.4), .13 * rng.uniform(.85, 1.1), -.3 + .1 * (e % 4), 1., .004)
    for b, f, bend, pan in ((13, 290, -.14, .7), (30, 205, .1, -.7), (46, 350, -.1, .5), (61, 240, -.16, -.6), (77, 300, .12, .7), (93, 190, -.1, 0), (110, 330, -.15, -.7)):
        p.add(b, moan(f, rng.uniform(5, 7.5), bend), .07, pan, 1.5, 0)
    dark = [(note, beats) for _, note, beats in NIGHT_TUNE]
    tune(p, 0, dark, lambda at, note, long: p.add(at, clarinet(note - 24, long * p.beat * .95, .14), .15, -.15, .9, .004))
    tune(p, 64, dark, lambda at, note, long: p.add(at, glass(note, long * p.beat * .95, .25), .07, .2, 1.3, .004))
    for side in range(2):
        p.dry[side] += air(p.n, 180, 620) * .05
    return p.finish(4.8, 2500, -22.5)


def nightLit():
    """The night beside a fire: a thumb piano, a warm clarinet and then a flute, fireflies"""
    p = Piece(60, 32)
    chords = ((38, 57, 60, 65), (34, 58, 62, 65), (41, 57, 60, 65), (39, 58, 62, 67), (38, 57, 60, 65), (43, 58, 62, 65), (39, 55, 58, 63), (33, 57, 61, 64)) * 2      # 2 bars each
    for i, c in enumerate(chords):
        b = i * 8
        for at in (0, 4):
            p.add(b + at, marimba(c[0] + 12, 2.2), .42 if at == 0 else .32, 0, .5, .004)
            p.add(b + at + .5, marimba(c[0] + 12, 1.6), .13, 0, .5, .004)
        for e, at in enumerate(NIGHT_PLUCKS[i % 2]):
            k = (1, 2, 3, 2, 1, 3, 2, 3, 2)[e]
            p.add(b + at, musicbox(c[k] + (12 if at % 1 else 0), 3), (.1 if at % 1 else .24) * rng.uniform(.85, 1.1), -.3 + .1 * (e % 4), .6, .004)
        for k in (1, 2, 3):
            p.add(b, strings(c[k], 8 * p.beat, 2.2, 620), .075, (-.6, 0, .6)[k - 1], .6, 0)
        for _ in range(2):
            p.add(b + rng.uniform(0, 7), bell(c[rng.integers(1, 4)] + 24, 3), rng.uniform(.02, .035), rng.uniform(-.9, .9), 1.5)
    light = [(note, beats) for note, _, beats in NIGHT_TUNE]
    tune(p, 0, light, lambda at, note, long: p.add(at, clarinet(note - 12, long * p.beat * .94, .11), .17, -.15, .7, .004))
    tune(p, 64, light, lambda at, note, long: p.add(at, flute(note, long * p.beat * .94, .13), .15, .2, .9, .004))
    return p.finish(3., 3400, -22.5)


def snow():
    """A slow waltz in E minor: a music box left out in the snow, voices far off, glass and ice"""
    p = Piece(76, 40, 3)
    chords = ((40, 59, 64, 67), (36, 60, 64, 67), (43, 59, 62, 67), (38, 57, 62, 66), (45, 60, 64, 69), (40, 59, 64, 67), (36, 60, 64, 67), (38, 57, 62, 66))
    for bar in range(40):
        part, b, c = bar // 8, bar * 3, chords[bar % 8]
        for at, note, gain in ((0, c[1] + 12, .26), (1, c[2] + 12, .17), (2, c[3] + 12, .19)):
            p.add(b + at, musicbox(note), gain * rng.uniform(.88, 1.08), -.35 + .15 * at, .7, .008)
        p.add(b, marimba(c[0] + 12, 1.8), .4, 0, .5)
        if part > 0:
            for k in (1, 2, 3):
                p.add(b, choir(c[k], 3 * p.beat, "oo", 1.3), .1, (-.7, 0, .7)[k - 1], .9, 0)
        if part in (2, 4):
            p.add(b, strings(c[0], 3 * p.beat, 1.4, 420), .22, 0, .4, 0)
        if bar % 2 == 0:
            p.add(b + 1.5, bell(c[1 + bar // 2 % 3] + 24), .05, .6, 1.3)
    song = ((71, 3), (76, 2), (74, 1), (74, 3), (69, 2), (71, 1), (72, 2), (71, 1), (67, 3), (67, 2), (64, 1), (66, 3))
    high = ((76, 2), (79, 1), (79, 2), (76, 1), (74, 2), (71, 1), (74, 3), (76, 2), (72, 1), (71, 2), (67, 1), (72, 2), (76, 1), (74, 2), (None, 1))
    tune(p, 24, song, lambda at, note, long: p.add(at, glass(note, long * p.beat * .9, .3), .16, .2, .9))
    tune(p, 48, high, lambda at, note, long: p.add(at, clarinet(note - 12, long * p.beat * .94, .1), .19, -.15, .7))
    tune(p, 72, high, lambda at, note, long: p.add(at, choir(note, long * p.beat * .85, "ah", .3), .16, .1, 1.))
    tune(p, 96, song, lambda at, note, long: p.add(at, bell(note + 12, 4), .17, .15, .9))
    for side in range(2):
        p.dry[side] += air(p.n, 300, 900) * .035
    return p.finish(3.4, 5200, -21.5)


def marsh():
    """Mud and reeds: a wooden marimba that limps along in G minor, a clarinet, rattling seeds, drops in the water"""
    p = Piece(84, 32)
    chords = ((43, 55, 58, 62), (36, 55, 60, 64), (43, 55, 58, 62), (41, 57, 60, 65), (43, 55, 58, 62), (39, 55, 58, 63), (41, 57, 60, 65), (43, 55, 58, 62))
    for bar in range(32):
        part, b, c = bar // 8, bar * 4, chords[bar % 8]
        for at, note, gain in ((0, c[0], .6), (.75, c[1], .32), (1.5, c[2], .34), (2, c[0] + 7, .45), (2.75, c[3], .32), (3.25, c[2], .26), (3.5, c[1], .3)):
            if not (bar % 4 == 3 and at in (.75, 3.25)) and not (part == 0 and at == 3.25):
                p.add(b + at, marimba(note), gain * rng.uniform(.85, 1.1), rng.uniform(-.45, .3), .35, .008)
        for at in (0, 1, 1.5, 2, 3, 3.5):
            if part > 0:
                p.add(b + at, shaker(), (.1 if at in (1, 3) else .05) * rng.uniform(.8, 1.1), .5, .3, .006)
        p.add(b, drum(58, .8, .12), .4, 0, .4)
        p.add(b + 2.5, drum(70, .5, .15), .22, .2, .4)
        if part in (2, 3):
            for k in (1, 2, 3):
                p.add(b, choir(c[k] - 12, 4 * p.beat, "oo", 1.), .1, (-.6, 0, .6)[k - 1], .6, 0)
    song = ((67, 2), (70, 1), (69, 1), (67, 2), (64, 2), (62, 3), (65, 1), (65, 2), (60, 2), (62, 1), (67, 3), (70, 2), (67, 2), (69, 2), (65, 2), (67, 3), (None, 1))
    tune(p, 32, song, lambda at, note, long: p.add(at, clarinet(note, long * p.beat * .88), .2, -.2, .55, .01))
    tune(p, 64, song, lambda at, note, long: p.add(at, harp(note, 2.6, .9), .42, .3, .6, .01))
    tune(p, 96, song, lambda at, note, long: p.add(at, clarinet(note - 12, long * p.beat * .88), .22, -.25, .55, .01))
    tune(p, 96, song, lambda at, note, long: p.add(at, flute(note, long * p.beat * .9, .08), .13, .3, .8, .01))
    for _ in range(22):
        p.add(rng.uniform(0, 128), drop(), rng.uniform(.03, .08), rng.uniform(-.9, .9), 1.2)
    return p.finish(2., 3200, -21.5)


def deep():
    """Far under everything: a low choir, a heart beating slowly, stone struck in the dark, metal moaning. C minor"""
    p = Piece(52, 24)
    chords = ((36, 55, 60, 63), (37, 56, 61, 65), (36, 55, 60, 63), (32, 56, 60, 63), (29, 56, 60, 65), (36, 55, 60, 63),
        (37, 56, 61, 65), (31, 55, 59, 62), (36, 55, 60, 63), (32, 56, 60, 63), (29, 56, 60, 65), (31, 55, 59, 62))
    for i, c in enumerate(chords):
        b, sec = i * 8, 8 * p.beat
        p.add(b, strings(c[0], sec, 3, 240), .5, 0, .4, 0)
        p.add(b, choir(c[0] + 12, sec - 1, "oo", 2.6), .26, .1, .7, 0)
        for k in (1, 2, 3):
            p.add(b + .7 * k, choir(c[k] - 12 * (i % 3 == 0), sec - 3, "ah" if i in (7, 11) else "oo", 3), .085, (.7, -.2, -.7)[k - 1], 1.1, 0)
        for at in (0, 4):
            p.add(b + at, drum(46, 1., .06), .55, 0, .6, .01)
            p.add(b + at + .55, drum(43, 1., .04), .33, 0, .6, .01)
        for at, k in ((2, 3), (2.75, 2), (6, 1)) if i % 2 == 0 else ((3, 1), (3.33, 2), (5.5, 3)):
            p.add(b + at, marimba(c[k] + 12, 1.2), .17, rng.uniform(-.7, .7), 1.9, .03)
        if i % 3 == 2:
            p.add(b + 3, moan(rng.uniform(130, 210), 7, rng.choice((-.12, .1))), .09, rng.uniform(-.7, .7), 1.4, 0)
    tune(p, 34, ((48, 3), (51, 1), (48, 4), (None, 2), (53, 2), (48, 4)), lambda at, note, long: p.add(at, horn(note, long * p.beat, .5), .15, -.4, 1.6, .02))
    tune(p, 66, ((75, 3), (72, 1), (75, 2), (None, 2), (72, 2), (68, 4)), lambda at, note, long: p.add(at, glass(note, long * p.beat), .08, .4, 1.8, .03))
    for side in range(2):
        p.dry[side] += air(p.n, 50, 220) * .13
    return p.finish(5., 2100, -22)


def boss():
    """A fight in D minor: big drums and short bows that never stop, horns carry the tune, a choir answers them"""
    p = Piece(132, 48)
    Dm, Bb, C, Gm, A, F = (38, 57, 62, 65), (34, 58, 62, 65), (36, 55, 60, 64), (31, 55, 58, 62), (33, 57, 61, 64), (41, 57, 60, 65)
    A1, B1 = (Dm, Dm, Bb, C, Dm, Gm, A, A), (F, C, Gm, Dm, Bb, Gm, A, A)
    parts = (A1, A1, B1, A1, B1, A1)        # Drums and bows alone, the tune, its answer, a breath, the answer, the tune in full
    for part, chords in enumerate(parts):
        for i, c in enumerate(chords):
            b, calm = (part * 8 + i) * 4, part == 3
            for e in range(8):
                note = (c[0] + 12, c[0] + 12, c[1], c[0] + 12, c[2], c[0] + 12, c[1], c[3])[e]
                if not calm:
                    p.add(b + e * .5, strings(note, .1, .055, 1900), .4 if e in (0, 3, 6) else .25, -.3 + .2 * (e % 3), .3, .004)
                elif e % 2 == 0:
                    p.add(b + e * .5, marimba(note), .4, -.3 + .2 * (e % 3), .6, .004)
            for at, gain in ((0, .95), (1.5, .55), (2.5, .7)) + (((3.5, .45),) if i % 2 else ()):
                p.add(b + at, drum(58, .7, .3), gain * (.55 if calm else 1), 0, .4, .004)
            if not calm:
                p.add(b + 1, drum(150, .25, .5), .22, .4, .4, .005)
                p.add(b + 3, drum(150, .25, .5), .26, .4, .4, .005)
                for e in range(8):
                    p.add(b + e * .5, shaker(.08), .07 if e % 2 else .035, -.5, .2, .004)
            if i == 7:
                for k in range(4):
                    p.add(b + 2 + k * .5, drum(105 - k * 12, .4, .4), .35 + .08 * k, .3 - .2 * k, .4, .004)
            if part > 0:
                for k in (1, 2, 3):
                    p.add(b, choir(c[k], 4 * p.beat, "oo" if calm else "ah", .3), (.1, .1, .13, .13, .15, .15)[part], (-.7, 0, .7)[k - 1], .6, 0)
            if part in (2, 4, 5) and i % 2 == 0:
                p.add(b, horn(c[0] + 12, 1.6 * p.beat), .3, -.4, .5, .004)
    first = ((74, 1.5), (77, .5), (81, 2), (79, 1), (77, 1), (76, 1), (74, 1), (74, 2), (70, 1), (74, 1), (76, 3), (72, 1),
        (77, 1.5), (76, .5), (74, 2), (79, 2), (82, 2), (81, 2), (79, 1), (76, 1), (73, 4))
    answer = ((81, 3), (79, 1), (79, 2), (76, 2), (74, 2), (79, 2), (77, 4), (82, 3), (81, 1), (79, 2), (74, 2), (76, 2), (73, 2), (69, 4))
    blow = lambda gain, up: lambda at, note, long: p.add(at, horn(note + up, long * p.beat * .88, .05), gain, .2, .5, .006)
    sing = lambda gain: lambda at, note, long: p.add(at, choir(note, long * p.beat * .85, "ah", .12), gain, -.1, .8, .006)
    bow = lambda gain: lambda at, note, long: p.add(at, strings(note, long * p.beat * .9, .09, 2600), gain, .3, .5, .006)
    tune(p, 32, first, blow(.42, -12))
    tune(p, 64, answer, sing(.26))
    tune(p, 64, answer, bow(.16))
    tune(p, 96, first, lambda at, note, long: p.add(at, clarinet(note - 12, long * p.beat * .9), .2, .2, .7, .006))
    tune(p, 128, answer, blow(.4, -12))
    tune(p, 128, answer, sing(.16))
    tune(p, 160, first, blow(.4, -12))
    tune(p, 160, first, bow(.22))
    tune(p, 160, first, sing(.18))
    return p.finish(1.8, 4000, -20)


def save(path, y):
    """An mp3 that says how long it really is, so the game loops it without a gap"""
    with av.open(path, "w", format="mp3") as out:
        stream = out.add_stream("libmp3lame", rate=RATE, layout="stereo")
        stream.bit_rate = 160000
        stream.codec_context.format = "fltp"
        frame = av.AudioFrame.from_ndarray(np.ascontiguousarray(np.clip(y, -1, 1).astype("<f4")), format="fltp", layout="stereo")
        frame.sample_rate = RATE
        for packet in stream.encode(frame):
            out.mux(packet)
        for packet in stream.encode(None):
            out.mux(packet)


PIECES = {f.__name__: f for f in (title, day, dusk, night, nightLit, snow, marsh, caves, deep, boss)}
if __name__ == "__main__":
    folder = os.path.join("assets", "sounds", "music")
    os.makedirs(folder, exist_ok=True)
    for name in sys.argv[1:] or PIECES:
        rng = np.random.default_rng(11)
        y = PIECES[name]()
        save(os.path.join(folder, name + ".mp3"), y)
        print("made", name, round(y.shape[1] / RATE, 1), "s, loudness", round(20 * np.log10(np.sqrt(np.mean(y ** 2))), 1), "peak", round(np.abs(y).max(), 2))
