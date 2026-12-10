"""Generates the demo's soundtrack: an original lo-fi background track plus
UI sound effects timed to scene.html. Everything is synthesized here, so there
is no third-party audio and no licensing to worry about.

    python3 audio.py out.wav          (needs numpy)
"""
import sys
import wave
import numpy as np

SR = 44100
DUR = 25.5
N = int(SR * DUR)
rng = np.random.default_rng(7)

# ---- Timeline (keep in sync with scene.html) ----
CLICKS = [2.8, 6.3, 8.2, 9.4, 11.7, 13.5, 15.5, 18.6, 20.05, 21.1]
POP_OPEN, POP_CLOSE = [3.0, 18.75], [15.55, 21.15]
DISCARDS = [6.35, 8.25] + [13.55 + i * 0.09 for i in range(4)]
KEYS = [9.55, 9.77, 9.99]
DROP, WAKE, SWITCH, END = 13.5, 15.55, 20.1, 21.8

BEAT = 60 / 100          # 100 BPM
BAR = 4 * BEAT
FIRST_BAR = DROP - 6 * BAR   # puts a downbeat exactly on the Discard All click


def midi(n): return 440.0 * 2 ** ((n - 69) / 12)


def seg(t0, dur):
    i0 = max(0, int(t0 * SR)); i1 = min(N, int((t0 + dur) * SR))
    return i0, i1, np.arange(i1 - i0) / SR + (i0 / SR - t0)


def lowpass(x, cutoff):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(X / np.sqrt(1 + (f / cutoff) ** 4), len(x))


def bandpass(x, lo, hi):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / SR)
    g = 1 / np.sqrt(1 + (f / hi) ** 8) * (1 - 1 / np.sqrt(1 + (f / lo) ** 8))
    return np.fft.irfft(X * g, len(x))


L = np.zeros(N); R = np.zeros(N)
kick_env = np.zeros(N)


def add(buf, t0, sig):
    i0 = int(t0 * SR); i1 = min(N, i0 + len(sig))
    if i0 < 0: sig = sig[-i0:]; i0 = 0
    if i1 > i0: buf[i0:i1] += sig[: i1 - i0]


# ---------------- Music ----------------
CHORDS = [[53, 57, 60, 64], [52, 55, 59, 62], [50, 53, 57, 60], [48, 52, 55, 59]]  # Fmaj7 Em7 Dm7 Cmaj7
bars = [FIRST_BAR + k * BAR for k in range(-1, 12) if FIRST_BAR + k * BAR < DUR]
padL = np.zeros(N); padR = np.zeros(N); mus = np.zeros(N); arpR = np.zeros(N)

for k, b in enumerate(bars):
    chord = CHORDS[k % 4]
    last = b + BAR > 23.0
    length = (DUR - b) if last else BAR + 0.9
    # Pad: two slightly detuned voices per note, slow attack/release
    for n in chord:
        for buf, det in ((padL, 0.9985), (padR, 1.0015)):
            i0, i1, t = seg(b, length)
            f = midi(n + 12) * det
            env = np.minimum(1, t / 0.45) * np.minimum(1, np.maximum(0, (length - t) / (2.0 if last else 0.9)))
            buf[i0:i1] += env * (np.sin(2 * np.pi * f * t) + 0.25 * np.sin(4 * np.pi * f * t)) * 0.05

    # Bass: root on beat 1 and the "and" of 2
    if 6.0 <= b < 21.0:
        for off in (0, 1.5 * BEAT):
            i0, i1, t = seg(b + off, 0.9)
            f = midi(chord[0] - 12)
            mus[i0:i1] += np.exp(-t * 3.2) * np.minimum(1, t / 0.01) * (np.sin(2 * np.pi * f * t) + 0.3 * np.sin(4 * np.pi * f * t)) * 0.16

    # Arpeggio plucks on 8th notes
    if 3.5 <= b < 21.0:
        pattern = [0, 2, 1, 3, 2, 1, 3, 2]
        for j, p in enumerate(pattern):
            t0 = b + j * BEAT / 2
            i0, i1, t = seg(t0, 0.6)
            f = midi(chord[p] + 24)
            vel = 0.75 + 0.25 * (j % 2 == 0)
            s = np.exp(-t * 7) * np.minimum(1, t / 0.004) * (np.sin(2 * np.pi * f * t) + 0.35 * np.exp(-t * 14) * np.sin(4 * np.pi * f * t))
            mus[i0:i1] += s * 0.06 * vel
            add(arpR, t0 + 0.012, s * 0.03 * vel)   # slight delay on the right for width

    # Drums: kick 1 & 3; break before the drop; snare + hats after it
    if (6.0 <= b < 11.0) or (DROP - 0.01 <= b < 21.0):
        for beat in (0, 2):
            t0 = b + beat * BEAT
            i0, i1, t = seg(t0, 0.35)
            f = 45 + 75 * np.exp(-t * 28)
            ph = 2 * np.pi * np.cumsum(f) / SR
            env = np.exp(-t * 9)
            mus[i0:i1] += np.sin(ph) * env * 0.42
            kick_env[i0:i1] = np.maximum(kick_env[i0:i1], env)
    if DROP - 0.01 <= b < 21.0:
        for beat in (1, 3):
            i0, i1, t = seg(b + beat * BEAT, 0.25)
            noise = bandpass(rng.standard_normal(i1 - i0), 1500, 7000)
            mus[i0:i1] += (noise * np.exp(-t * 22) * 0.12 + np.sin(2 * np.pi * 190 * t) * np.exp(-t * 30) * 0.08)
    if 8.5 <= b < 23.0:
        for j in range(4):
            i0, i1, t = seg(b + (j + 0.5) * BEAT, 0.08)
            hat = bandpass(rng.standard_normal(i1 - i0), 7000, 16000) * np.exp(-t * 70)
            add(R if j % 2 else L, b + (j + 0.5) * BEAT, hat * 0.05)

# Riser into the drop, and a soft crash on it
i0, i1, t = seg(DROP - 1.2, 1.2)
riser = bandpass(rng.standard_normal(i1 - i0), 2000, 9000) * (t / 1.2) ** 2.5 * 0.10
mus[i0:i1] += riser
i0, i1, t = seg(DROP, 2.2)
mus[i0:i1] += bandpass(rng.standard_normal(i1 - i0), 5000, 15000) * np.exp(-t * 2.2) * 0.06

# Sidechain-style ducking of pad and arps under the kick
duck = 1 - 0.35 * kick_env
padL = lowpass(padL, 2200) * duck; padR = lowpass(padR, 2200) * duck
music_L = padL + mus * duck + L          # L/R hold the panned hi-hats
music_R = padR + mus * duck + arpR * duck + R
# Fade in, and fade out over the end card
fade = np.ones(N); tt = np.arange(N) / SR
fade *= np.minimum(1, tt / 1.2)
fade *= np.clip((DUR - tt) / 2.5, 0, 1)
music_L *= fade; music_R *= fade

# ---------------- Sound effects ----------------
sfx = np.zeros(N)


def click(t0, vol=1.0):
    i0, i1, t = seg(t0, 0.03)
    n = bandpass(rng.standard_normal(i1 - i0), 2500, 9000) * np.exp(-t * 400)
    tick = np.sin(2 * np.pi * 1800 * t) * np.exp(-t * 300)
    sfx[i0:i1] += (n * 0.35 + tick * 0.25) * vol


def whoosh(t0, dur, vol):
    i0, i1, t = seg(t0, dur)
    n = rng.standard_normal(i1 - i0)
    a = bandpass(n, 500, 2500); b_ = bandpass(n, 2500, 8000)
    x = t / dur
    sfx[i0:i1] += (a * (1 - x) + b_ * x) * np.sin(np.pi * x) ** 2 * vol


def pop(t0, semis=0, vol=0.28):
    i0, i1, t = seg(t0, 0.18)
    f = (520 + 380 * (1 - np.exp(-t * 60))) * 2 ** (semis / 12)
    ph = 2 * np.pi * np.cumsum(f) / SR
    sfx[i0:i1] += (np.sin(ph) + 0.3 * np.sin(2 * ph)) * np.exp(-t * 26) * np.minimum(1, t / 0.002) * vol


def bell(t0, note, vol, decay=1.4):
    i0, i1, t = seg(t0, decay * 2)
    f = midi(note)
    s = sum(a * np.sin(2 * np.pi * f * m * t) * np.exp(-t * (1 / decay) * m) for m, a in ((1, 1), (2.76, 0.4), (5.4, 0.2)))
    sfx[i0:i1] += s * np.minimum(1, t / 0.003) * vol


for c in CLICKS: click(c)
for o in POP_OPEN: whoosh(o - 0.02, 0.32, 0.26)
for c in POP_CLOSE: whoosh(c, 0.22, 0.13)
for k, d in enumerate(DISCARDS): pop(d, semis=(0 if k < 2 else 2 * (k - 2)), vol=0.26 if k < 2 else 0.2)
for k, n in enumerate([84, 88, 91, 96]): bell(DROP + 0.05 + k * 0.07, n, 0.05)          # shimmer on Discard All
for k in KEYS: click(k, vol=0.6)
click(11.75, 0.5)                                                                           # clear search
i0, i1, t = seg(WAKE + 0.05, 0.35)                                                          # wake "bloop"
f = 380 + 360 * (t / 0.35); ph = 2 * np.pi * np.cumsum(f) / SR
sfx[i0:i1] += np.sin(ph) * np.sin(np.pi * t / 0.35) * 0.22
pop(SWITCH + 0.03, semis=7, vol=0.22)                                                       # toggle
for k, n in enumerate([72, 76, 79, 84]): bell(END + 0.1 + k * 0.09, n, 0.085, decay=2.0)   # end-card chime

# ---------------- Mix ----------------
out_L = music_L * 0.75 + sfx
out_R = music_R * 0.75 + sfx
peak = max(np.abs(out_L).max(), np.abs(out_R).max())
out = np.stack([out_L, out_R], axis=1) / peak * 0.89
out = np.tanh(out * 1.1) / np.tanh(1.1)
pcm = (out * 32767).astype(np.int16)
with wave.open(sys.argv[1] if len(sys.argv) > 1 else "soundtrack.wav", "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
print("wrote", sys.argv[1] if len(sys.argv) > 1 else "soundtrack.wav")
