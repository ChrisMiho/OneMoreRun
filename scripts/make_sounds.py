"""Synthesises the addon's drop sounds into media/.

    coin.mp3     a coin dropped on a hard surface: it lands, chatters and settles
    chaching.mp3 a cash register: coins jingling, the bell, the drawer slamming
    epic.mp3     a choir opening up on a chord

They are generated, not recorded, so the addon ships no one else's audio. The
player supplied a reference recording for each; what is taken from those is
measurements (which tones ring and for how long, when each hit lands, the
chords the choir sings), and every sample here is computed from them.

Needs numpy and lameenc (pip install numpy lameenc). Run from the repo root:

    python scripts/make_sounds.py

The output is the same on every run (fixed seeds). The game only plays .mp3 and
.ogg. Listen to the result in game with /omr sound test; nothing here can check
that it sounds right.
"""

import os

import lameenc
import numpy as np

R = 44100
TAU = 2 * np.pi


def buf(seconds):
    return np.zeros(int(R * seconds))


def add(track, start, s, gain=1.0):
    i = int(R * start)
    n = min(len(s), len(track) - i)
    if n > 0:
        track[i:i + n] += s[:n] * gain


# --- a coin: the ringing tones measured in the reference clinks -------------
COIN_MODES = [(602, .39), (861, 1.0), (1076, .39), (1421, .28), (1808, .30), (2110, .62), (2497, .44),
              (2627, .33), (2928, .27), (3574, .28), (3746, .64), (3832, .52), (4005, .40), (4392, .26),
              (4823, .48), (4952, .77), (5124, .35), (5254, .32), (5512, .41), (5943, .27), (6115, .59),
              (6201, .43), (6287, .46), (6416, .30), (6503, .45), (7300, .25), (8100, .2), (9400, .12)]

def hiss(rng, n, lo=750, hi=7000, top=15000):
    """Noise with the coin's overall colour: nothing below lo, level to hi, gone by top."""
    spec = np.fft.rfft(rng.normal(0, 1, n))
    f = np.fft.rfftfreq(n, 1 / R)
    g = np.clip((f - lo * 0.8) / (lo * 0.2), 0, 1) * np.clip((top - f) / (top - hi), 0, 1) ** 2
    return np.fft.irfft(spec * g, n)

def strike(rng, scale=1.0, seconds=0.4, damp=1.0, bright=1.0, extra=110, lo=750):
    """One coin touching down: its measured tones, a dense wash of smaller ones between
    them (each rung by a different amount every time), and the rattle of contact."""
    n = int(R * seconds); t = np.arange(n) / R
    out = np.zeros(n)
    modes = [(f, l) for f, l in COIN_MODES if f > 700]
    modes += [(float(np.exp(rng.uniform(np.log(900), np.log(13000)))), 0.22) for _ in range(extra)]
    for f, level in modes:
        f *= scale * (1 + rng.normal(0, 0.004))
        decay = (21 if f < 1300 else 30 if f < 4500 else 24 if f < 5600 else 34 + f / 400) * damp * rng.uniform(0.7, 1.4)
        g = level * rng.lognormal(0, 0.5) * (bright if f > 3000 else 1.0)
        out += g * np.exp(-t * decay) * np.sin(TAU * f * t + rng.uniform(0, TAU))
    out += hiss(rng, n, lo) * np.exp(-t * 28 * damp) * 0.9 * bright
    k = int(R * 0.0004); out[:k] *= np.linspace(0, 1, k)
    return out

# Each drop: when the coin touches and how hard (seconds, level), as in the reference:
# a hard landing, then a quickening chatter as it settles.
DROPS = [
    (0.00, 0.96, [(0, .72), (.061, .14), (.098, .25), (.143, .17)]),
    (0.26, 1.03, [(0, .51), (.022, .71), (.063, .26), (.101, .26), (.137, .40), (.188, .20), (.273, .22), (.312, .15)]),
    (0.86, 1.00, [(0, 1.0), (.080, .21), (.112, .37), (.140, .31), (.165, .21), (.222, .30), (.257, .14)]),
    (1.15, 0.94, [(0, .96), (.098, .33), (.128, .19), (.188, .18), (.235, .31), (.282, .16), (.302, .13)]),
    (1.84, 1.05, [(0, .76), (.022, .41), (.048, .30), (.075, .17), (.096, .28), (.138, .16)]),
    (2.63, 0.98, [(0, .55), (.056, .26), (.082, .17)]),
    (3.17, 1.02, [(0, .68), (.045, .24), (.096, .14)]),
    (3.66, 0.97, [(0, .41), (.033, .20)]),
]

def coins(drops, seed=3):
    rng = np.random.default_rng(seed)
    last = drops[-1]
    track = buf(last[0] + last[2][-1][0] + 0.45)
    for start, scale, hits in drops:
        for dt, level in hits:
            add(track, 0.01 + start + dt, strike(rng, scale * rng.uniform(0.99, 1.01)), level)
    return track

def coin():
    """The first two drops. The player preferred this to all eight (4 s)."""
    return coins(DROPS[:2])

# --- cha-ching ---------------------------------------------------------------
# The player called this one perfect: do not change it. Every random draw below
# is part of the sound, so reordering a line changes what is heard.
def env_curve(points, seconds):
    t = np.arange(int(R * seconds)) / R
    xs, ys = zip(*points)
    return np.interp(t, xs, ys)

def jingle(rng, seconds, density):
    """Loose coins shaking: hundreds of tiny strikes."""
    track = buf(seconds)
    for _ in range(int(seconds * density)):
        s = strike(rng, rng.uniform(0.9, 1.7), 0.07, damp=2.5, bright=1.4, extra=40, lo=300)
        add(track, rng.uniform(0, seconds - 0.07), s, rng.lognormal(-1, 0.6))
    return track

def tones(modes, seconds, rng):
    t = np.arange(int(R * seconds)) / R
    return sum(g * np.exp(-t * d) * np.sin(TAU * f * t + rng.uniform(0, TAU)) for f, g, d in modes)

def chaching():
    rng = np.random.default_rng(11)
    L = 1.1
    track = buf(L)
    shape = [(0, 0), (.06, .05), (.10, .45), (.14, .4), (.17, .6), (.19, 1.4), (.21, 1.4), (.24, .45), (.28, .08),
             (.46, .05), (.475, .6), (.49, .15), (.53, .25), (.555, 1.0), (.58, .35), (.62, .1), (.675, .06),
             (.685, .2), (.70, .06), (.815, .03), (.825, .1), (.84, .03), (1.0, 0), (L, 0)]
    j = jingle(rng, L, 350)
    j /= np.sqrt(np.mean(j ** 2))
    track += j * env_curve(shape, L) * 0.30 * 2.2
    # "cha": the lever, a dull knock under the jingle
    n = int(R * 0.12)
    add(track, 0.09, hiss(rng, n, 250, 1200, 2500) * np.exp(-np.arange(n) / R * 35), 0.5)
    # "ching": the register bell
    bell = tones([(2097, 1.0, 3.1), (2027, .35, 9), (4804, .55, 4.6), (7453, .45, 40), (7734, .40, 40),
                  (5085, .2, 25), (2589, .2, 25)], L - 0.185, rng)
    bell[: int(R * 0.002)] *= np.linspace(0, 1, int(R * 0.002))
    damp = env_curve([(0, 1), (.36, 1), (.39, .5), (L, .5)], L - 0.185)   # the drawer knocks it
    add(track, 0.185, bell * damp, 0.42)
    # the drawer hitting its stop, and the till settling
    for start, gain in [(.475, .45), (.555, 1.0), (.685, .25), (.825, .12)]:
        add(track, start, strike(rng, 1.25, 0.2, damp=2.0, bright=1.5, lo=300), gain * 0.9)
    # what is left ringing in the room
    add(track, 0.2, hiss(rng, int(R * 0.85), 250, 1500, 5000) * env_curve([(0, .6), (.4, .5), (.5, .8), (.85, 0)], 0.85), 0.05)
    return track

# --- epic: a choir -----------------------------------------------------------
def vowel(f):
    """How loud a harmonic at f comes out on "aah", as measured: strong 600-1250 Hz, gone by 2 kHz."""
    return (np.exp(-((f - 740) / 230) ** 2) + 0.55 * np.exp(-((f - 1220) / 170) ** 2)
            + 0.25 * np.exp(-((f - 1560) / 120) ** 2) + 0.10 * np.exp(-((f - 350) / 250) ** 2) + 0.004)

def lowpass_noise(rng, n, hz):
    """A slow random wander between -1 and 1, about hz changes a second."""
    k = int(n / R * hz * 2) + 4
    pts = rng.uniform(-1, 1, k)
    x = np.linspace(0, k - 1, n)
    i = np.minimum(x.astype(int), k - 2); u = x - i
    u = (1 - np.cos(np.pi * u)) / 2
    return pts[i] * (1 - u) + pts[i + 1] * u

def singer(rng, freq, seconds):
    n = int(R * seconds); t = np.arange(n) / R
    f = freq * (1 + rng.normal(0, 0.006))
    vib = rng.uniform(0.003, 0.007) * np.minimum(1, t / 0.5) * np.sin(TAU * rng.uniform(4.8, 6.0) * t + rng.uniform(0, TAU))
    drift = 0.004 * lowpass_noise(rng, n, 1.5)
    inst = f * (1 + vib + drift)
    phase = np.cumsum(TAU * inst / R) + rng.uniform(0, TAU)
    out = np.zeros(n)
    k = 1
    while k * f < 2400:
        out += vowel(k * inst) * np.sin(k * phase) / k ** 0.3
        k += 1
    return out * (1 + 0.3 * lowpass_noise(rng, n, 3))

def chord(rng, notes, seconds, attack, release, voices=8):
    n = int(R * seconds); out = np.zeros(n)
    for freq, level in notes:
        for _ in range(voices):
            out += singer(rng, freq, seconds) * level / voices
    t = np.arange(n) / R
    return out * np.minimum(1, t / attack) ** 1.5 * np.minimum(1, (seconds - t) / release) ** 1.5

def reverb(rng, x, seconds=0.5, wet=0.3):
    n = int(R * seconds)
    ir = rng.normal(0, 1, n) * np.exp(-np.arange(n) / R * 9.0)
    ir = np.convolve(ir, np.hanning(12), 'same')      # darker tail
    m = len(x) + n
    y = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(ir, m), m)
    y *= np.sqrt(np.mean(x ** 2)) / np.sqrt(np.mean(y[: len(x)] ** 2))
    out = np.zeros(m); out[: len(x)] = x
    return out * (1 - wet) + y * wet

def choir():
    rng = np.random.default_rng(5)
    track = buf(5.5)
    # the top voice walks down G - F - E flat over E flat, B flat and C minor chords
    add(track, 0.0, chord(rng, [(155.6, .45), (233.1, .5), (311.1, .5), (466.2, .45), (622.3, .5), (784.0, 1.0)], 1.7, 0.8, 0.7))
    add(track, 1.0, chord(rng, [(233.1, .6), (466.2, .5), (587.3, .55), (698.5, 1.0)], 2.8, 0.6, 0.7))
    add(track, 3.1, chord(rng, [(261.6, .5), (392.0, .5), (523.3, .35), (587.3, .3), (622.3, 1.0), (784.0, .2)], 2.4, 0.6, 1.0), 1.15)
    return reverb(rng, track)


def epic():
    """The first half of the choir phrase, faded out: the player liked the whole
    5.5 s but found it too long. All of it is still sung, then cut, because the
    hall's echo is drawn after the last chord."""
    cut = choir()[: int(R * 2.75)].copy()
    n = int(R * 0.6)
    cut[-n:] *= np.linspace(1, 0, n) ** 1.5
    return cut

def write(name, track):
    track = np.asarray(track, dtype=float)
    track = track / np.abs(track).max() * 0.85
    fade = int(R * 0.03)
    track[-fade:] *= np.linspace(1, 0, fade)  # fade the last 30 ms out
    encoder = lameenc.Encoder()
    encoder.set_bit_rate(128)
    encoder.set_in_sample_rate(R)
    encoder.set_channels(1)
    encoder.set_quality(2)
    data = encoder.encode((track * 32767).astype("<i2").tobytes()) + encoder.flush()
    os.makedirs("media", exist_ok=True)
    path = os.path.join("media", name)
    with open(path, "wb") as handle:
        handle.write(data)
    print(f"{path}: {len(track) / R:.2f}s, {len(data)} bytes")


if __name__ == "__main__":
    write("coin.mp3", coin())
    write("chaching.mp3", chaching())
    write("epic.mp3", epic())
