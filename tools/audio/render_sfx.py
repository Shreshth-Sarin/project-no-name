"""Render the prototype's synthesized SFX (game.js SFX.*) to WAV files for Godot: audio/sfx/<event>[_<variant>]_<n>.wav
Each event gets a few takes (the prototype randomises pitch / filter a little on every call); Godot picks one at random
and adds its own pitch spread (SfxEvent.pitch_min / pitch_max).
Then writes one SfxEvent resource per event into data/audio/sfx/<event>.tres (only if it doesn't exist yet, so
your own edits to a .tres are kept; delete it to regenerate).

Run from the project root:  python tools/audio/render_sfx.py
"""
import os
import sys
import numpy as np
from scipy.io import wavfile

sys.path.insert(0, os.path.dirname(__file__))
from nn_synth import SR, Buf, tone, hiss, rand, rng  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
WAV_DIR = os.path.join(ROOT, 'audio', 'sfx')
TRES_DIR = os.path.join(ROOT, 'data', 'audio', 'sfx')


def mix(parts, seconds=None):
    """parts: [(t, signal)] -> mono array."""
    end = max(t + len(s) / SR for t, s in parts)
    b = Buf(seconds or end + 0.02)
    for t, s in parts:
        b.add(s, t)
    return b.mono()


# ───────────── the prototype's SFX, one function per event (args = the variant) ─────────────

def whoosh(heavy):
    v = rand(0.9, 1.12)
    return mix([(0, hiss(0.17 if heavy else 0.11, 0.32 if heavy else 0.22, 'bandpass', 450 * v, 1.1, 0.012, (1700 if heavy else 2300) * v))])


def hit(heavy):
    v = rand(0.92, 1.08)
    p = [(0, tone('sine', (125 if heavy else 160) * v, 45, 0.17 if heavy else 0.11, 0.95 if heavy else 0.75)),
         (0, hiss(0.06, 0.55, 'lowpass', 1500 * v, 0.7)),
         (0, hiss(0.022, 0.4, 'highpass', 3200 * v, 0.7))]
    if heavy:
        p.append((0, tone('sine', 62, 32, 0.28, 0.55)))
    return mix(p)


def block():
    return mix([(0, tone('sine', 115, 62, 0.09, 0.6)), (0, hiss(0.08, 0.35, 'lowpass', 650, 0.7)),
                (0, hiss(0.03, 0.18, 'bandpass', 2100, 2.5))])


def parry():
    v = rand(0.97, 1.03)
    p = [(0, hiss(0.035, 1.0, 'highpass', 2600, 0.7, 0.0005))]
    for f, d, g in [[1660, 0.26, 0.13], [2490, 0.2, 0.09], [3320, 0.14, 0.06], [4150, 0.1, 0.04]]:
        p.append((0, tone('sine', f * v, f * v * 0.995, d, g, 0.001)))
    p.append((0, tone('sine', 125, 58, 0.09, 0.7)))
    p.append((0, hiss(0.55, 0.13, 'highpass', 6800, 0.7, 0.002)))
    return mix(p)


def scratch():
    n = int(0.36 * SR)
    t = np.arange(n) / SR
    pts = [(0, 180), (0.07, 950), (0.15, 220), (0.22, 820), (0.32, 120)]
    f = np.interp(t, [p[0] for p in pts], [np.log(p[1]) for p in pts])
    f = np.exp(f)
    ph = np.cumsum(f) / SR
    saw = (2 * (ph - np.floor(ph)) - 1) * 0.9
    from nn_synth import filt
    s = filt(saw, 'bandpass', 1300, 1.2)
    g = np.interp(t, [0, 0.01, 0.28, 0.34, 0.36], [0.0001, 0.3, 0.3, 0.0001, 0])
    return mix([(0, s * g), (0, hiss(0.32, 0.16, 'bandpass', 1800, 1.5, 0.005, 700))])


def crash(g=0.32):
    p = [(0, hiss(1.4, g, 'highpass', 4200, 0.6, 0.002)), (0, hiss(0.7, g * 0.7, 'bandpass', 7800, 1.2, 0.002))]
    for f in [740, 1090, 1480, 1930, 2560]:
        p.append((0, tone('square', f * rand(0.98, 1.02), f, 0.5, g * 0.045)))
    return mix(p)


def finisher():
    return mix([(0, tone('sine', 175, 30, 0.5, 1.0)), (0, hiss(0.14, 0.75, 'lowpass', 2200)),
                (0, hiss(0.05, 0.5, 'highpass', 3000)), (0.04, tone('sine', 58, 26, 1.1, 0.55)),
                (0, tone('sawtooth', 90, 40, 0.25, 0.12)), (0, crash(0.45))])


def splat():
    return mix([(0, tone('sine', 95, 38, 0.24, 0.95)), (0, hiss(0.2, 0.6, 'lowpass', 2000, 0.7, 0.001, 200)),
                (0, hiss(0.06, 0.4, 'bandpass', 900, 2))])


def tell(h):
    f = [1320, 830, 470][h]
    return mix([(0, tone('triangle', f, f, 0.07, 0.2)), (0, tone('sine', f * 2, f * 2, 0.035, 0.06, 0.001))])


def tell_red():
    return mix([(0, tone('sawtooth', 196, 185, 0.32, 0.12, 0.01)), (0, tone('sawtooth', 207, 196, 0.32, 0.1, 0.01)),
                (0, hiss(0.3, 0.12, 'lowpass', 600, 1, 0.01))])


def feint():
    return mix([(0, tone('square', 700, 350, 0.05, 0.07, 0.001))])


def hurt():
    return mix([(0, tone('sine', 95, 38, 0.26, 1.0)), (0, hiss(0.14, 0.65, 'lowpass', 950)),
                (0.03, tone('sine', 3900, 3880, 0.7, 0.02, 0.05))])


def dodge():
    return mix([(0, hiss(0.2, 0.32, 'bandpass', 260, 1, 0.02, 1500))])


def grab():
    return mix([(0, hiss(0.09, 0.32, 'bandpass', 1300, 0.8)), (0, tone('sine', 210, 140, 0.07, 0.35))])


def throw_s():
    return mix([(0, hiss(0.3, 0.42, 'bandpass', 280, 0.8, 0.02, 1700))])


def step():
    return mix([(0, hiss(0.05, 0.05 * rand(0.7, 1.2), 'lowpass', 420 * rand(0.8, 1.2)))])


def broken():
    return mix([(0, tone('triangle', 196, 190, 0.8, 0.22, 0.003)), (0, tone('sine', 294, 290, 0.7, 0.14, 0.003)),
                (0, tone('sine', 98, 96, 0.9, 0.3))])


def guard():
    return mix([(0, hiss(0.04, 0.06, 'bandpass', 900, 1.2))])


def stance(h):
    return mix([(0, tone('triangle', [900, 660, 480][h], 0, 0.025, 0.035))])


def ui():
    return mix([(0, tone('square', 880, 880, 0.03, 0.05))])


def die():
    return mix([(0, tone('sawtooth', 220, 40, 1.1, 0.16, 0.01)), (0, tone('sine', 80, 30, 1.2, 0.6))])


def riser(dur=3.0):
    return mix([(0, hiss(dur, 0.22, 'bandpass', 250, 1.2, dur * 0.8, 4500)), (0, tone('sawtooth', 70, 300, dur, 0.05, dur * 0.7))])


def rewind():
    n = int(0.75 * SR)
    t = np.arange(n) / SR
    pts = [(0, 900), (0.18, 120), (0.42, 1100), (0.7, 60), (0.75, 60)]
    f = np.exp(np.interp(t, [p[0] for p in pts], [np.log(p[1]) for p in pts]))
    ph = np.cumsum(f) / SR
    saw = (2 * (ph - np.floor(ph)) - 1) * 0.9
    from nn_synth import filt
    s = filt(saw, 'bandpass', 1100, 1)
    g = np.interp(t, [0, 0.02, 0.62, 0.72, 0.75], [0.0001, 0.28, 0.28, 0.0001, 0])
    return s * g


def glass():
    p = [(0, hiss(0.3, 0.6, 'highpass', 3000))]
    for _ in range(9):
        p.append((rand(0, 0.25), tone('sine', rand(2800, 7000), 0, rand(0.05, 0.2), 0.05)))
    return mix(p)


def metal():
    p = [(0, tone('sine', 70, 40, 0.35, 1.0)), (0, hiss(0.25, 0.7, 'lowpass', 1500))]
    for f in [310, 467, 733, 1190]:
        p.append((0, tone('square', f, f * 0.98, 0.6, 0.04)))
    return mix(p)


def thud():
    return mix([(0, tone('sine', 90, 30, 0.4, 1.0)), (0, hiss(0.3, 0.5, 'lowpass', 600, 0.7, 0.002, 150))])


def crack():
    return mix([(o, hiss(0.012, 0.35, 'highpass', 2200)) for o in [0, 0.07, 0.15]])


def cash():
    return mix([(i * 0.03, hiss(0.03, 0.1, 'bandpass', rand(2500, 4500), 2)) for i in range(10)])


def gate():
    p = [(i * 0.05, hiss(0.05, 0.22, 'bandpass', rand(1200, 2200), 4)) for i in range(6)]
    p.append((0, tone('sine', 140, 60, 0.2, 0.4)))
    return mix(p)


def door():
    return mix([(0, tone('sine', 110, 45, 0.18, 0.7)), (0, hiss(0.08, 0.4, 'bandpass', 800, 1.5))])


def boom():
    return mix([(0, tone('sine', 60, 25, 1.2, 1.0)), (0, hiss(0.5, 0.6, 'lowpass', 900, 0.7, 0.002, 120)), (0, crash(0.35))])


def gun(sg):
    return mix([(0, hiss(0.22 if sg else 0.1, 1.0 if sg else 0.8, 'lowpass', 2500 if sg else 4000, 0.7, 0.0008)),
                (0, hiss(0.03, 0.8, 'highpass', 2500, 0.7, 0.0005)),
                (0, tone('sine', 120 if sg else 180, 40, 0.3 if sg else 0.15, 1.0, 0.001)),
                (0.03, hiss(0.6 if sg else 0.35, 0.12, 'bandpass', 800, 0.6, 0.01))])


def whiz():
    return mix([(0, tone('sawtooth', 2400, 600, 0.12, 0.05, 0.005)), (0, hiss(0.1, 0.15, 'bandpass', 3000, 3, 0.01, 900))])


def laser():
    # the prototype stretched this rising whine over the whole aim (~1.1 s); Godot plays it once per aim
    return mix([(0, tone('sine', 900, 1900, 0.9, 0.035, 0.8))])


def lock():
    return mix([(0, tone('square', 2200, 2200, 0.04, 0.05, 0.001)), (0.07, tone('square', 2200, 2200, 0.04, 0.05, 0.001))])


def click():
    return mix([(0, hiss(0.015, 0.3, 'highpass', 3000)), (0, tone('square', 1200, 900, 0.02, 0.06))])


def pickup():
    return mix([(0, tone('triangle', 660, 660, 0.06, 0.12)), (0.06, tone('triangle', 990, 990, 0.08, 0.12))])


def break_w():
    return mix([(0, hiss(0.15, 0.6, 'bandpass', 900, 1.5)), (0, tone('sine', 200, 80, 0.1, 0.4))])


def gore():
    return mix([(0, hiss(0.12, 0.35, 'lowpass', 900, 1.5, 0.004, 250)), (0, tone('sine', 140, 60, 0.1, 0.35))])


def stim_prep():
    return mix([(0, hiss(0.05, 0.15, 'bandpass', 4000, 2)), (0.25, tone('square', 1500, 1500, 0.02, 0.04))])


def stim_hit():
    return mix([(0, hiss(0.35, 0.25, 'highpass', 5000, 0.7, 0.01)), (0, tone('sine', 60, 55, 0.14, 0.7)),
                (0.28, tone('sine', 60, 55, 0.12, 0.5))])


def swing(w):
    if w == 'bat':
        return mix([(0, hiss(0.22, 0.4, 'bandpass', 300, 1.2, 0.03, 900))])
    if w == 'katana':
        return mix([(0, hiss(0.16, 0.38, 'bandpass', 2500, 2.5, 0.01, 5500)), (0, tone('sine', 3200, 2600, 0.12, 0.03, 0.01))])
    return mix([(0, hiss(0.08, 0.3, 'bandpass', 3500, 2, 0.004, 6000))])


def w_hit(w):
    if w == 'bat':
        return mix([(0, tone('sine', 110, 45, 0.18, 1.0, 0.001)), (0, hiss(0.06, 0.8, 'bandpass', 1400, 1.5, 0.001, 600)),
                    (0, tone('triangle', 520, 300, 0.05, 0.25, 0.001))])
    if w == 'katana':
        return mix([(0, hiss(0.14, 0.7, 'highpass', 2500, 0.7, 0.001)), (0, tone('sine', 180, 70, 0.1, 0.6, 0.001)),
                    (0.02, hiss(0.18, 0.3, 'lowpass', 1200, 1, 0.005, 300))])
    return mix([(0, hiss(0.07, 0.6, 'bandpass', 2000, 1.8, 0.001, 700)), (0, tone('sine', 220, 90, 0.06, 0.4, 0.001)),
                (0.03, hiss(0.1, 0.3, 'lowpass', 900, 1.5, 0.004, 250))])


def clang():
    return mix([(0, tone('square', 1900, 1750, 0.25, 0.12, 0.001)), (0, tone('sine', 2850, 2700, 0.35, 0.1, 0.001)),
                (0, hiss(0.04, 0.5, 'highpass', 3000, 0.7, 0.001))])


def huh():
    """NOT in the prototype (Dec 7): the boss notices you. Two quick rising blips + a low sting."""
    return mix([(0, tone('triangle', 520, 900, 0.09, 0.22, 0.004)), (0.11, tone('triangle', 700, 1300, 0.14, 0.24, 0.004)),
                (0, tone('sine', 110, 70, 0.4, 0.5)), (0, hiss(0.25, 0.12, 'bandpass', 1500, 1.5, 0.01, 3000))])


def megaphone():
    """NOT in the prototype (Dec 7): a megaphone squawk under the boss's speech (gibberish formant bursts)."""
    n = int(1.6 * SR)
    t = np.arange(n) / SR
    from nn_synth import filt, osc
    f0 = 140 + 40 * np.sin(t * 9.0) + 25 * np.sin(t * 23.0)
    buzz = osc('sawtooth', f0)
    syl = (np.sin(t * 2 * np.pi * 4.6) > -0.2).astype(float)
    syl = np.convolve(syl, np.ones(400) / 400, 'same')
    form = filt(buzz, 'bandpass', 1100, 2.5) + 0.6 * filt(buzz, 'bandpass', 2300, 3.0)
    form = np.tanh(form * 3.0) * 0.25
    env = np.minimum(1, t / 0.03) * np.minimum(1, (1.6 - t) / 0.1)
    return filt(form * syl * env, 'highpass', 500, 1.0)


# event -> list of (variant key or '', generator, takes)
EVENTS = {
    'whoosh': [('light', lambda: whoosh(False), 3), ('heavy', lambda: whoosh(True), 3)],
    'hit': [('light', lambda: hit(False), 3), ('heavy', lambda: hit(True), 3)],
    'block': [('', block, 3)], 'parry': [('', parry, 3)], 'scratch': [('', scratch, 1)],
    'crash': [('', crash, 2)], 'finisher': [('', finisher, 2)], 'splat': [('', splat, 3)],
    'tell': [('high', lambda: tell(0), 1), ('mid', lambda: tell(1), 1), ('low', lambda: tell(2), 1)],
    'tell_red': [('', tell_red, 1)], 'feint': [('', feint, 1)], 'hurt': [('', hurt, 2)], 'dodge': [('', dodge, 2)],
    'grab': [('', grab, 2)], 'throw': [('', throw_s, 2)], 'step': [('', step, 4)], 'broken': [('', broken, 1)],
    'guard': [('', guard, 2)], 'stance': [('high', lambda: stance(0), 1), ('mid', lambda: stance(1), 1), ('low', lambda: stance(2), 1)],
    'ui': [('', ui, 1)], 'die': [('', die, 1)], 'riser': [('', riser, 1)], 'rewind': [('', rewind, 1)],
    'glass': [('', glass, 3)], 'metal': [('', metal, 2)], 'thud': [('', thud, 2)], 'crack': [('', crack, 1)],
    'cash': [('', cash, 3)], 'gate': [('', gate, 1)], 'door': [('', door, 2)], 'boom': [('', boom, 1)],
    'gun': [('pistol', lambda: gun(False), 3), ('shotgun', lambda: gun(True), 2)], 'whiz': [('', whiz, 2)],
    'laser': [('', laser, 1)], 'lock': [('', lock, 1)], 'click': [('', click, 1)], 'pickup': [('', pickup, 1)],
    'weapon_break': [('', break_w, 2)], 'gore': [('', gore, 3)], 'stim_prep': [('', stim_prep, 1)], 'stim_hit': [('', stim_hit, 1)],
    'swing': [('fist', lambda: swing('knife'), 2), ('knife', lambda: swing('knife'), 2), ('bat', lambda: swing('bat'), 2), ('katana', lambda: swing('katana'), 2)],
    'weapon_hit': [('knife', lambda: w_hit('knife'), 3), ('bat', lambda: w_hit('bat'), 3), ('katana', lambda: w_hit('katana'), 3)],
    'clang': [('', clang, 2)], 'huh': [('', huh, 1)], 'megaphone': [('', megaphone, 2)],
}

# Godot-side event settings: (variant_arg, pan_arg, volume_db, pitch spread, max_voices, extra)
#   variant_arg = which Fight.play() argument picks the variant (bools map to heavy/light, ints to high/mid/low ...)
EVENT_CFG = {
    'whoosh': dict(variant_arg=0, variant_map={'true': 'heavy', 'false': 'light'}, pitch=0.06),
    'hit': dict(variant_arg=0, variant_map={'true': 'heavy', 'false': 'light'}, pan_arg=1, pitch=0.05, voices=6, heat=0.25),
    'block': dict(pan_arg=0, pitch=0.04),
    'parry': dict(pan_arg=1, pitch_arg=0, pitch_per_unit=0.06, pitch_cap=4, voices=3, duck=0.5, duck_ms=180, heat=0.7),
    'crash': dict(volume=-3, heat=0.8), 'finisher': dict(duck=0.2, duck_ms=600, heat=1.5),
    'splat': dict(pan_arg=0, duck=0.4, duck_ms=300, heat=1.2),
    'tell': dict(variant_arg=0, variant_map={'0': 'high', '1': 'mid', '2': 'low'}, pan_arg=1, setting='audio_tells'),
    'tell_red': dict(pan_arg=0), 'feint': dict(pan_arg=0),
    'hurt': dict(duck=0.35, duck_ms=260, pitch=0.04), 'dodge': dict(pitch=0.05),
    'throw': dict(heat=0.6), 'step': dict(volume=-4, pitch=0.12, voices=2, cooldown=90),
    'broken': dict(pan_arg=0), 'guard': dict(volume=-2, voices=2),
    'stance': dict(variant_arg=0, variant_map={'0': 'high', '1': 'mid', '2': 'low'}, voices=2, bus='UI'),
    'ui': dict(bus='UI', voices=2), 'click': dict(bus='UI'),
    'glass': dict(pan_arg=0), 'door': dict(pan_arg=0, heat=0.3),
    'gun': dict(variant_arg=0, variant_map={'true': 'shotgun', 'false': 'pistol'}, pan_arg=1, pitch=0.04),
    'whiz': dict(pan_arg=0), 'laser': dict(pan_arg=1, volume=-2), 'lock': dict(pan_arg=0),
    'gore': dict(pan_arg=0, pitch=0.08), 'cash': dict(voices=3, pitch=0.05),
    'swing': dict(variant_arg=0, pitch=0.05), 'weapon_hit': dict(variant_arg=0, pan_arg=1, pitch=0.05, heat=0.25),
    'clang': dict(pan_arg=0), 'megaphone': dict(volume=-2), 'huh': dict(volume=0),
}


OUT_SR = 22050          # half rate: the game ships to phones and the browser, and nothing here needs more


def save(path, x):
    from scipy.signal import resample_poly
    x = resample_poly(x, 1, SR // OUT_SR)
    nz = np.nonzero(np.abs(x) > 1e-4)[0]          # trim the silent tail
    if len(nz):
        x = x[:nz[-1] + int(0.01 * OUT_SR)]
    peak = np.max(np.abs(x)) if len(x) else 1.0
    if peak > 0.98:
        x = x * (0.98 / peak)
    wavfile.write(path, OUT_SR, (np.clip(x, -1, 1) * 32767).astype(np.int16))


def tres(name, files, cfg):
    """SfxEvent resource text. files: {variant: [res paths]} ('' = default)."""
    paths = [p for v in files.values() for p in v]
    ext = '\n'.join('[ext_resource type="AudioStream" path="%s" id="%d"]' % (p, i + 1) for i, p in enumerate(paths))
    idx = {p: i + 1 for i, p in enumerate(paths)}

    def arr(ps):
        return 'Array[AudioStream]([%s])' % ', '.join('ExtResource("%d")' % idx[p] for p in ps)
    lines = ['[gd_resource type="Resource" script_class="SfxEvent" load_steps=%d format=3]' % (len(paths) + 2), '',
             '[ext_resource type="Script" path="res://scripts/audio/sfx_event.gd" id="0"]', ext, '', '[resource]',
             'script = ExtResource("0")']
    if '' in files:
        lines.append('streams = %s' % arr(files['']))
    var = {k: v for k, v in files.items() if k != ''}
    if var:
        lines.append('variants = {%s}' % ', '.join('"%s": [%s]' % (k, ', '.join('ExtResource("%d")' % idx[p] for p in v)) for k, v in var.items()))
    if 'variant_arg' in cfg:
        lines.append('variant_arg = %d' % cfg['variant_arg'])
    if 'variant_map' in cfg:
        lines.append('variant_map = {%s}' % ', '.join('"%s": "%s"' % kv for kv in cfg['variant_map'].items()))
    if 'pan_arg' in cfg:
        lines.append('pan_arg = %d' % cfg['pan_arg'])
    if 'volume' in cfg:
        lines.append('volume_db = %.1f' % cfg['volume'])
    if 'pitch' in cfg:
        lines.append('pitch_spread = %.3f' % cfg['pitch'])
    if 'pitch_arg' in cfg:
        lines.append('pitch_arg = %d' % cfg['pitch_arg'])
        lines.append('pitch_per_unit = %.3f' % cfg['pitch_per_unit'])
        lines.append('pitch_cap = %d' % cfg.get('pitch_cap', 4))
    if 'voices' in cfg:
        lines.append('max_voices = %d' % cfg['voices'])
    if 'cooldown' in cfg:
        lines.append('cooldown_ms = %.1f' % cfg['cooldown'])
    if 'bus' in cfg:
        lines.append('bus = &"%s"' % cfg['bus'])
    if 'setting' in cfg:
        lines.append('requires_setting = "%s"' % cfg['setting'])
    if 'duck' in cfg:
        lines.append('music_duck = %.2f' % cfg['duck'])
        lines.append('music_duck_ms = %.1f' % cfg['duck_ms'])
    if 'heat' in cfg:
        lines.append('heat = %.2f' % cfg['heat'])
    return '\n'.join(lines) + '\n'


def main():
    os.makedirs(WAV_DIR, exist_ok=True)
    os.makedirs(TRES_DIR, exist_ok=True)
    only = [a for a in sys.argv[1:] if not a.startswith("--")]
    for name, variants in EVENTS.items():
        if only and name not in only:
            continue
        files = {}
        for key, gen, takes in variants:
            for i in range(takes):
                fn = '%s%s_%d.wav' % (name, '_' + key if key else '', i + 1)
                save(os.path.join(WAV_DIR, fn), np.asarray(gen(), dtype=float))
                files.setdefault(key, []).append('res://audio/sfx/' + fn)
        tp = os.path.join(TRES_DIR, name + '.tres')
        if not os.path.exists(tp) or '--force' in sys.argv:
            open(tp, 'w').write(tres(name, files, EVENT_CFG.get(name, {})))
    print('rendered', len(EVENTS), 'events')


if __name__ == '__main__':
    main()
