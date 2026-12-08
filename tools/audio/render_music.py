"""Render the prototype's procedural boom-bap tracks (game.js TRACKS + `music` engine) to loops for Godot.

For each track: one 4-bar loop per intensity level (L0..L4: the prototype adds snares, hats, sub bass, the melody and
opens the sample filter as the fight heats up) and the boss variant (faster, darker, horn stabs). All loops of a track
are the same length and start on the downbeat, so Godot can crossfade between them in sync.
Output: audio/music/<id>/<id>_L0..L4.ogg, <id>_boss.ogg and data/audio/music/<id>.tres (MusicTrack, if missing).

Run from the project root:  python tools/audio/render_music.py [track ids]   (needs ffmpeg for .ogg)
"""
import os
import subprocess
import sys
import numpy as np
from scipy.io import wavfile
from scipy.signal import fftconvolve

sys.path.insert(0, os.path.dirname(__file__))
from nn_synth import SR, Buf, tone, hiss, filt, sat, exp_ramp, set_target, osc, rng  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))


def NOTE(n):
    return 440.0 * 2 ** ((n - 69) / 12)


BOSS_DRUMS = [[0, 3, 7, 10], [0, 6, 9, 10, 15]]
# game.js TRACKS (same data). id, title + the prototype fields.
TRACKS = {
    'gully_rhodes': dict(name='Gully Rhodes', bpm=88, bossBpm=102, swing=0.2, kicks=[[0, 7, 10], [0, 9, 10, 15]],
        prog=[[33, [60, 64, 67, 71]], [33, [60, 64, 67, 71]], [38, [53, 57, 60, 64]], [40, [56, 62, 67]]],
        bossProg=[[33, [45, 46, 52]], [33, [45, 48, 52]], [34, [46, 50, 53]], [32, [44, 47, 50, 53]]],
        layers=[dict(inst='ep', chops=[[0, 6, 0.5, 0], [7, 2, 0.36, 1], [10, 3, 0.42, 1], [14, 1, 0.28, 3]])],
        bossLayers=[dict(inst='piano', chops=[[0, 2.5, 0.55, 0], [3, 2.5, 0.5, 0], [6, 2.5, 0.5, 0], [10, 4, 0.55, 0]])],
        mel='vibe', melody=[[[2, 76], [5, 79], [8, 81]], [[2, 84], [6, 81]], [[3, 81], [6, 79], [10, 76]], [[2, 74], [8, 76]]]),
    'corner_soul': dict(name='Corner Soul', bpm=92, bossBpm=106, swing=0.16, kicks=[[0, 3, 10], [0, 6, 10, 13]],
        prog=[[41, [56, 60, 63, 67]], [46, [56, 61, 65, 68]], [39, [55, 58, 62, 65]], [37, [53, 56, 60, 65]]],
        bossProg=[[41, [48, 49, 56]], [41, [48, 51, 56]], [42, [49, 54, 58]], [40, [47, 50, 53, 56]]],
        layers=[dict(inst='organ', chops=[[0, 7, 0.4, 0], [8, 4, 0.32, 1], [12, 2, 0.28, 3]])],
        bossLayers=[dict(inst='organ', chops=[[0, 1.5, 0.5, 0], [3, 1.5, 0.45, 0], [8, 1.5, 0.5, 0], [11, 3, 0.5, 0]])],
        mel='vibe', melody=[[[2, 72], [5, 75], [8, 77]], [[2, 80], [6, 77]], [[3, 77], [6, 75], [10, 72]], [[2, 70], [8, 72]]]),
    'fire_escape_keys': dict(name='Fire Escape Keys', bpm=86, bossBpm=100, swing=0.22, kicks=[[0, 8, 10], [0, 7, 10, 14]],
        prog=[[38, [53, 57, 60, 64]], [43, [53, 58, 62, 65]], [46, [53, 57, 58, 62]], [45, [55, 61, 64, 67]]],
        bossProg=[[38, [50, 51, 57]], [38, [50, 53, 57]], [39, [51, 55, 58]], [37, [49, 52, 55, 58]]],
        layers=[dict(inst='keys', chops=[[0, 3, 0.48, 0], [3, 3, 0.38, 1], [6, 4, 0.44, 0], [10, 2, 0.34, 2], [12, 4, 0.38, 1]])],
        bossLayers=[dict(inst='piano', chops=[[0, 2, 0.55, 0], [2, 2, 0.45, 0], [6, 3, 0.5, 0], [10, 2, 0.5, 0], [13, 3, 0.5, 0]])],
        mel='flute', melody=[[[2, 74], [5, 77], [8, 79]], [[2, 81], [6, 79]], [[3, 77], [6, 74], [10, 72]], [[2, 69], [8, 74]]]),
}


class Engine:
    """One render pass of the prototype's music.play() at a fixed intensity level L (or the boss variant)."""

    def __init__(self, track, L, boss):
        self.T = track
        self.L = 4 if boss else L
        self.B = boss
        self.bpm = track['bossBpm'] if boss else track['bpm']
        self.swing = track['swing'] * (0.7 if boss else 1.0)
        self.bar_s = 60.0 / self.bpm * 4
        self.n_bars = 8                               # render 8, keep bars 5-8 (tails of bar 4 wrap into the loop)
        secs = self.bar_s * self.n_bars + 2.0
        self.drum = Buf(secs)
        self.samp = Buf(secs)
        self.bass_b = Buf(secs)
        self.verb_in = Buf(secs)

    def run(self):
        sd = 60.0 / self.bpm / 4
        for bar_i in range(self.n_bars):
            bar = bar_i % 4
            for s in range(16):
                t = bar_i * self.bar_s + s * sd + (sd * self.swing if s % 2 == 1 else 0.0)
                self.play(s, bar, t, sd)
        return self.master()

    def hum(self):
        return (rng.random() * 2 - 1) * 0.004

    def play(self, s, bar, t, sd):
        T, B, L = self.T, self.B, self.L
        A = bar % 2 == 0
        root, chord = (T['bossProg'] if B else T['prog'])[bar]
        kicks = BOSS_DRUMS[0 if A else 1] if B else T['kicks'][0 if A else 1]
        if s in kicks:
            self.kick(t + self.hum(), (1 if s == 0 else 0.82) * (0.55 if L == 0 else 1))
        if L >= 4 and not B and A and s == 3:
            self.kick(t, 0.55)
        if L >= 1 and s in (4, 12):
            self.snare(t + (0.004 if B else 0.01) + self.hum(), 1)
        if L >= 3 and ((A and s == 15) or (not A and s == 6)):
            self.snare(t + self.hum(), 0.22)
        if B and bar == 3 and s > 12:
            self.snare(t, 0.3 + (s - 12) * 0.18)
        if B and bar == 0 and s == 0:
            self.drum.add(crash_hit(0.18), t)
        if s % 2 == 0:
            self.hat(t + self.hum(), (1 if s % 4 == 2 else 0.65) * (0.55 if L == 0 else 1), False)
        elif L >= 3:
            self.hat(t + self.hum(), 0.45 if B else 0.32, False)
        if L >= 2 and not A and s == 14:
            self.hat(t, 0.7, True)
        if L >= 4 and s % 2 == 1:
            self.drum.add(hiss(0.05, 0.07, 'bandpass', 6500, 1.5, 0.012), t)
        if L >= 2:
            if s == 0:
                self.bass(t, root, sd * 6, 0.65)
            elif s in kicks:
                self.bass(t, root + (7 if s == 10 and not B else 0), sd * 2.5, 0.55)
        for ly in (T['bossLayers'] if B else T['layers']):
            if 'arp' in ly:
                if L >= ly['minL'] and s % ly['arp'] == 0:
                    self.inst(ly['inst'], t, [chord[(s // ly['arp']) % len(chord)] + 12], sd * ly['arp'] * 1.5, ly['v'])
                continue
            for cs, cd, cv, cl in ly['chops']:
                if cs == s and L >= cl:
                    self.inst(ly['inst'], t, chord, sd * cd, cv)
        if B and bar in (0, 2) and s in (0, 3):
            self.horn(t, [n + 12 for n in chord], sd * 2 if s == 0 else sd, 0.16)
        if L >= 4 and not B:
            for ms, n in T['melody'][bar]:
                if ms == s:
                    self.inst(T['mel'], t, [n], sd * 3, 0.22)

    # ── instruments (prototype music.*) ──
    def inst(self, name, t, notes, dur, v):
        if name == 'ep': return self.ep(t, notes, dur, v)
        if name == 'keys': return self.ep(t, notes, dur, v, 2.6)
        if name == 'piano': return self.ep(t, notes, dur, v, 3.4)
        if name == 'vibe': return self.ep(t, notes, dur, v, 0.5)
        if name == 'organ': return self.organ(t, notes, dur, v)
        if name == 'flute': return self.flute(t, notes, dur, v)

    def kick(self, t, v):
        n = int(0.8 * SR)
        f = np.concatenate([exp_ramp(118, 52, int(0.055 * SR)), exp_ramp(52, 43, int(0.345 * SR))])
        f = np.concatenate([f, np.full(n - len(f), 43.0)])
        a = exp_ramp(0.0001, v, int(0.003 * SR))
        hold = np.full(int(0.027 * SR), v)
        rel = set_target(n - len(a) - len(hold), v, 0.0001, 0.14)
        g = np.concatenate([a, hold, rel])
        self.drum.add(osc('sine', f) * g, t)
        self.drum.add(tone('triangle', 1500, 260, 0.012, v * 0.32), t)
        self.drum.add(hiss(0.014, v * 0.28, 'lowpass', 4200), t)

    def snare(self, t, v):
        self.drum.add(tone('triangle', 235, 178, 0.09, v * 0.42), t)
        self.drum.add(tone('sine', 340, 290, 0.05, v * 0.18), t)
        self.drum.add(hiss(0.2, v * 0.62, 'bandpass', 2200, 0.55), t)
        self.drum.add(hiss(0.07, v * 0.32, 'highpass', 4800), t)
        for o in (0, 0.011, 0.023):
            self.drum.add(hiss(0.013, v * 0.3, 'bandpass', 1300, 1.2), t + o)
        self.verb_in.add(hiss(0.12, v * 0.4, 'bandpass', 2000, 0.6), t)

    def hat(self, t, v, open_):
        dur = 0.28 if open_ else 0.045
        n = int((dur + 0.02) * SR)
        x = sum(osc('square', np.full(n, f)) for f in (205.3, 304.4, 369.6, 522.7, 540, 800))
        x = filt(filt(x, 'bandpass', 10000, 0.9), 'highpass', 7000)
        g = np.concatenate([exp_ramp(0.0001, v * 0.55, int(0.002 * SR)), exp_ramp(v * 0.55, 0.0001, int((dur - 0.002) * SR))])
        g = np.concatenate([g, np.zeros(n - len(g))])
        self.drum.add(x * g * 0.18, t)
        self.drum.add(hiss(dur * 0.8, v * 0.12, 'highpass', 8500), t)

    def bass(self, t, m, dur, v):
        n = int((dur + 0.45) * SR)
        a = exp_ramp(0.0001, v, int(0.008 * SR))
        mid = set_target(max(1, int((dur - 0.05) * SR)), v, v * 0.6, 0.2)
        g = np.concatenate([a, np.full(int(0.042 * SR), v), mid])
        g = np.concatenate([g, set_target(n - len(g), g[-1], 0.0001, 0.05)])[:n]
        x = osc('sine', np.full(n, NOTE(m))) + 0.35 * osc('sine', np.full(n, NOTE(m) * 2))
        self.bass_b.add(x * g, t)

    def ep(self, t, notes, dur, v, idx=2.0):
        pk = v / np.sqrt(len(notes)) * 0.55
        n = int((dur + 0.5) * SR)
        tt = np.arange(n) / SR
        wow = 8.0 * np.sin(2 * np.pi * 0.55 * (tt + t))          # tape wow, cents
        out = np.zeros(n)
        for note in notes:
            f = NOTE(note)
            mi = f * 0.2 + (f * idx - f * 0.2) * np.exp(-tt / 0.22)
            mod = np.sin(2 * np.pi * f * tt) * mi
            ti = f * 0.9 * np.exp(-tt / 0.025)
            tine = np.sin(2 * np.pi * f * 14 * tt) * ti
            fi = (f + mod + tine) * 2 ** (wow / 1200)
            car = np.sin(2 * np.pi * np.cumsum(fi) / SR)
            g = np.concatenate([exp_ramp(0.0001, pk, int(0.005 * SR)), np.full(int(0.005 * SR), pk)])
            g = np.concatenate([g, set_target(max(1, int(dur * SR) - len(g)), pk, pk * 0.35, 0.3)])
            g = np.concatenate([g, set_target(n - len(g), g[-1], 0.0001, 0.06)])[:n]
            out += car * g
        self.samp.add(out, t)
        self.verb_in.add(out * 0.22, t)

    def organ(self, t, notes, dur, v):
        n = int((dur + 0.4) * SR)
        tt = np.arange(n) / SR
        trem = 0.78 + 0.22 * np.sin(2 * np.pi * 5.6 * tt)
        pk = v / np.sqrt(len(notes)) * 0.32
        g = np.concatenate([exp_ramp(0.0001, pk, int(0.01 * SR))])
        g = np.concatenate([g, np.full(max(1, int(dur * SR) - len(g)), pk)])
        g = np.concatenate([g, set_target(n - len(g), pk, 0.0001, 0.05)])[:n]
        x = np.zeros(n)
        for note in notes:
            for m, a in ((1, 1), (2, 0.55), (3, 0.3), (4, 0.18)):
                x += np.sin(2 * np.pi * NOTE(note) * m * tt) * a
        out = x * g * trem
        self.samp.add(out, t)
        self.verb_in.add(out * 0.15, t)

    def flute(self, t, notes, dur, v):
        n = int((dur + 0.6) * SR)
        tt = np.arange(n) / SR
        out = np.zeros(n)
        for note in notes:
            f = NOTE(note) * 2 ** (9 * np.sin(2 * np.pi * 5.2 * tt) / 1200)
            ph = np.cumsum(f) / SR
            x = np.sin(2 * np.pi * ph) + 0.08 * (1 - 4 * np.abs((2 * ph) % 1 - 0.5))
            g = set_target(int(dur * SR), 0.0001, v * 0.45, 0.04)
            g = np.concatenate([g, set_target(n - len(g), g[-1], 0.0001, 0.08)])
            out += x * g
            out += np.concatenate([hiss(dur, v * 0.06, 'bandpass', NOTE(note) * 2, 3, 0.05), np.zeros(n)])[:n]
        self.samp.add(out, t)
        self.verb_in.add(out * 0.3, t)

    def horn(self, t, notes, dur, v):
        n = int((dur + 0.3) * SR)
        x = np.zeros(n)
        for note in notes:
            for det in (-7, 7):
                x += osc('sawtooth', np.full(n, NOTE(note) * 2 ** (det / 1200)))
        # filter sweep 300 -> 2400 -> 700
        x = filt(x, 'lowpass', 300, 2, 2400, 0.03)
        g = np.concatenate([exp_ramp(0.0001, v, int(0.015 * SR)), np.full(max(1, int(dur * 0.7 * SR) - int(0.015 * SR)), v)])
        g = np.concatenate([g, set_target(n - len(g), v, 0.0001, 0.05)])[:n]
        self.samp.add(x * g, t)

    # ── buses (prototype init()) ──
    def master(self):
        drum = sat(self.drum.mono() * 0.85, 2.4) * 1.5
        drum = compress(drum, -20, 5)
        lp = 2800 if self.B else [1400, 1900, 2500, 3200, 4200][self.L]
        samp = filt(self.samp.mono() * 0.9, 'highpass', 170, 0.7)
        samp = filt(samp, 'lowpass', lp, 0.8)
        samp = sat(samp, 1.7)
        bass = filt(sat(self.bass_b.mono(), 1.8), 'lowpass', 340, 1.0)
        verb = self.reverb(self.verb_in.mono()) * 0.45 * 0.25 / 0.25
        n = len(drum)
        crackle = (rng.uniform(-1, 1, n) * 0.012 + (rng.random(n) < 0.0007) * rng.uniform(-1, 1, n) * 0.7)
        crackle = filt(crackle, 'bandpass', 2600, 0.4) * 0.55
        mix = drum + samp + bass + verb + crackle
        # keep bars 5-8: one loop that already carries bar 4's tails at its start
        a = int(round(4 * self.bar_s * SR))
        b = int(round(8 * self.bar_s * SR))
        loop = mix[a:b].copy()
        # seamless wrap: crossfade the loop's last 12 ms into what leads into its first sample (mix[a - F:a])
        F = int(0.012 * SR)
        w = np.linspace(0, 1, F)
        loop[-F:] = loop[-F:] * (1 - w) + mix[a - F:a] * w
        return loop

    def reverb(self, x):
        n = int(1.0 * SR)
        ir = rng.uniform(-1, 1, n) * (1 - np.arange(n) / n) ** 3
        y = fftconvolve(x, ir)[:len(x)]
        return y * 0.08


def compress(x, thr_db, ratio):
    thr = 10 ** (thr_db / 20)
    a = np.abs(x)
    env = np.maximum.accumulate(a[::-1])[::-1] * 0 + a          # instantaneous (cheap) detector
    from scipy.ndimage import maximum_filter1d
    env = maximum_filter1d(a, int(0.005 * SR))
    gain = np.where(env > thr, (thr * (env / thr) ** (1 / ratio)) / np.maximum(env, 1e-9), 1.0)
    from scipy.ndimage import uniform_filter1d
    gain = uniform_filter1d(gain, int(0.01 * SR))
    return x * gain


def crash_hit(g):
    from nn_synth import Buf as _B
    b = _B(1.5)
    b.add(hiss(1.4, g, 'highpass', 4200, 0.6, 0.002), 0)
    b.add(hiss(0.7, g * 0.7, 'bandpass', 7800, 1.2, 0.002), 0)
    for f in [740, 1090, 1480, 1930, 2560]:
        b.add(tone('square', f, f, 0.5, g * 0.045), 0)
    return b.mono()


def write_ogg(path, x, peak_norm):
    x = x / peak_norm * 0.89
    x = np.tanh(x * 1.1) / np.tanh(1.1)                         # prototype master compressor, roughly
    tmp = path[:-4] + '.wav'
    wavfile.write(tmp, SR, (np.clip(x, -1, 1) * 32767).astype(np.int16))
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', tmp, '-ar', '32000', '-c:a', 'libvorbis', '-q:a', '3', path], check=True)
    os.remove(tmp)


def tres(tid, track, files):
    lines = ['[gd_resource type="Resource" script_class="MusicTrack" load_steps=%d format=3]' % (len(files) + 2), '',
             '[ext_resource type="Script" path="res://scripts/audio/music_track.gd" id="0"]']
    for i, p in enumerate(files):
        lines.append('[ext_resource type="AudioStream" path="%s" id="%d"]' % (p, i + 1))
    lines += ['', '[resource]', 'script = ExtResource("0")', 'title = "%s"' % track['name'], 'bpm = %.1f' % track['bpm'],
              'boss_bpm = %.1f' % track['bossBpm'],
              'layers = Array[AudioStream]([%s])' % ', '.join('ExtResource("%d")' % (i + 1) for i in range(5)),
              'boss = ExtResource("6")']
    return '\n'.join(lines) + '\n'


def main():
    ids = [a for a in sys.argv[1:] if not a.startswith('--')] or ['gully_rhodes']
    for tid in ids:
        tr = TRACKS[tid]
        out = os.path.join(ROOT, 'audio', 'music', tid)
        os.makedirs(out, exist_ok=True)
        loops = [Engine(tr, L, False).run() for L in range(5)]
        boss = Engine(tr, 4, True).run()
        peak = max(np.max(np.abs(l)) for l in loops + [boss])
        files = []
        for L, x in enumerate(loops):
            p = os.path.join(out, '%s_L%d.ogg' % (tid, L))
            write_ogg(p, x, peak)
            files.append('res://audio/music/%s/%s_L%d.ogg' % (tid, tid, L))
        write_ogg(os.path.join(out, '%s_boss.ogg' % tid), boss, peak)
        files.append('res://audio/music/%s/%s_boss.ogg' % (tid, tid))
        os.makedirs(os.path.join(ROOT, 'data', 'audio', 'music'), exist_ok=True)
        tp = os.path.join(ROOT, 'data', 'audio', 'music', tid + '.tres')
        if not os.path.exists(tp) or '--force' in sys.argv:
            open(tp, 'w').write(tres(tid, tr, files))
        print(tid, 'loop %.2fs' % (len(loops[0]) / SR), 'boss %.2fs' % (len(boss) / SR))


if __name__ == '__main__':
    main()
