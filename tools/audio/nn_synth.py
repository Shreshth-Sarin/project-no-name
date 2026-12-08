"""NO NAME offline synth: a port of the prototype's WebAudio code (game.js: tone(), hiss(), SFX.*, the boom-bap
`music` engine) to numpy, so the Godot build gets the same sounds as files.

  python tools/audio/render_sfx.py    -> audio/sfx/*.wav       (one file per SFX variant)
  python tools/audio/render_music.py  -> audio/music/<track>/  (one loop per intensity level + the boss drop)

WebAudio semantics kept: exponentialRampToValueAtTime envelopes, setTargetAtTime, biquad filters (Audio EQ cookbook;
lowpass / highpass Q is in dB like WebAudio), WaveShaper tanh saturation, oscillator types.
"""
import numpy as np
from scipy.signal import lfilter

SR = 44100
rng = np.random.default_rng(7)


def rand(a, b):
    return a + rng.random() * (b - a)


# ───────────── envelopes ─────────────

def exp_ramp(v0, v1, n):
    """WebAudio exponentialRampToValueAtTime over n samples."""
    if n <= 0:
        return np.zeros(0)
    v0 = max(v0, 1e-6)
    v1 = max(v1, 1e-6)
    k = np.arange(n) / n
    return v0 * (v1 / v0) ** k


def env_ad(att, dur, peak):
    """prototype: 0.0001 -> peak over att (exp), -> 0.0001 over dur (exp), + 30 ms of silence."""
    a = exp_ramp(0.0001, max(peak, 0.0002), max(1, int(att * SR)))
    d = exp_ramp(max(peak, 0.0002), 0.0001, max(1, int(dur * SR)))
    return np.concatenate([a, d, np.zeros(int(0.03 * SR))])


def set_target(n, v0, v1, tc):
    t = np.arange(n) / SR
    return v1 + (v0 - v1) * np.exp(-t / max(tc, 1e-4))


# ───────────── oscillators ─────────────

def osc(kind, freq):
    """freq: per-sample array (Hz). Band-unlimited but fine at these levels."""
    ph = np.cumsum(freq) / SR
    ph = ph - np.floor(ph)
    if kind == 'sine':
        return np.sin(2 * np.pi * ph)
    if kind == 'square':
        return np.where(ph < 0.5, 1.0, -1.0) * 0.9
    if kind == 'sawtooth':
        return (2 * ph - 1) * 0.9
    if kind == 'triangle':
        return (1 - 4 * np.abs(ph - 0.5)) * 1.0
    raise ValueError(kind)


def freq_curve(f0, f1, dur, n):
    if f1 and f1 != f0:
        a = exp_ramp(f0, f1, int(dur * SR))
        if len(a) < n:
            a = np.concatenate([a, np.full(n - len(a), f1)])
        return a[:n]
    return np.full(n, float(f0))


# ───────────── biquad (Audio EQ cookbook, WebAudio flavour) ─────────────

def biquad_coefs(kind, f, q):
    f = min(max(f, 10.0), SR * 0.49)
    w0 = 2 * np.pi * f / SR
    cw, sw = np.cos(w0), np.sin(w0)
    if kind in ('lowpass', 'highpass'):
        alpha = sw / (2 * 10 ** (q / 20.0))          # WebAudio: Q in dB for LP / HP
    else:
        alpha = sw / (2 * max(q, 1e-4))
    if kind == 'lowpass':
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
    elif kind == 'highpass':
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
    elif kind == 'bandpass':
        b = [alpha, 0.0, -alpha]
    else:
        raise ValueError(kind)
    a = [1 + alpha, -2 * cw, 1 - alpha]
    return np.array(b) / a[0], np.array(a) / a[0]


def filt(x, kind, f0, q=1.0, f1=0, dur=0):
    """Biquad with an optional exponential frequency sweep f0 -> f1 over dur (block-wise coefficients)."""
    if not f1 or f1 == f0:
        b, a = biquad_coefs(kind, f0, q)
        return lfilter(b, a, x)
    out = np.zeros_like(x)
    zi = np.zeros(2)
    blk = 64
    nsw = max(1, int(dur * SR))
    for i in range(0, len(x), blk):
        k = min(i / nsw, 1.0)
        f = f0 * (f1 / f0) ** k
        b, a = biquad_coefs(kind, f, q)
        # transposed direct form II state carry
        y, zi = lfilter(b, a, x[i:i + blk], zi=zi)
        out[i:i + blk] = y
    return out


def sat(x, k):
    return np.tanh(k * x) / np.tanh(k)


# ───────────── voices (prototype tone() / hiss()) ─────────────

class Buf:
    """A stereo mix buffer. add(sig, at_seconds, pan)."""

    def __init__(self, seconds):
        self.n = int(seconds * SR) + 1
        self.l = np.zeros(self.n)
        self.r = np.zeros(self.n)

    def add(self, sig, t, pan=0.0, gain=1.0):
        i = int(round(t * SR))
        if i >= self.n or len(sig) == 0:
            return
        if i < 0:
            sig = sig[-i:]
            i = 0
        m = min(len(sig), self.n - i)
        # WebAudio StereoPanner (equal power)
        p = (min(max(pan, -1), 1) + 1) * np.pi / 4
        self.l[i:i + m] += sig[:m] * np.cos(p) * gain
        self.r[i:i + m] += sig[:m] * np.sin(p) * gain

    def mono(self):
        return (self.l + self.r) * 0.5


def tone(kind, f0, f1, dur, peak, att=0.002):
    env = env_ad(att, dur, peak)
    n = len(env)
    return osc(kind, freq_curve(f0, f1, att + dur, n)) * env


def hiss(dur, peak, kind, freq, q=0.7, att=0.001, freq1=0):
    env = env_ad(att, dur, peak)
    n = len(env)
    noise = rng.uniform(-1, 1, n)
    return filt(noise, kind, freq, q, freq1, dur) * env
