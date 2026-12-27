"""Building blocks for trap.py: a loop that wraps round on itself, samples, Serum, and a few synths.

Needs Ableton Live's Core Library and Serum 2 on this machine, and: pip install zstandard cbor2
"""
import hashlib
import json
import os
import re
import struct
from functools import lru_cache
from pathlib import Path

import cbor2
import numpy as np
import soundfile as sf
import zstandard
from pedalboard import Pedalboard, Reverb, Delay, Compressor, HighpassFilter, LowpassFilter, PeakFilter, \
    HighShelfFilter, load_plugin

import drive
import synth as S
from synth import SR, secs, mtof, svf, noise

LIVE = Path("C:/ProgramData/Ableton/Live 11 Suite/Resources/Core Library/Samples")
SERUM = "C:/Program Files/Common Files/VST3/Serum2.vst3/Contents/x86_64-win/Serum2.vst3"
PRESETS = Path.home() / "Documents/Xfer/Serum 2 Presets/Presets/Factory"
VEL = {"X": 1.0, "x": 0.75, "o": 0.5, "-": 0.28}


# ------------------------------------------------------------------ the loop: everything wraps round
class Song:
    """Buses as long as the loop. Whatever rings past the end lands at the start, so the loop has no seam."""

    def __init__(self, bpm, bars, spb=4):
        self.beat = 60.0 / bpm
        self.spbar = 4 * spb
        self.step = self.beat / spb
        self.bars = bars
        self.n = secs(bars * self.spbar * self.step)
        self.bus = {}
        self.kicks = []
        self.rng = np.random.default_rng(7)
        self.notes = {}
        self.swing = 0.0   # how late the off 16ths of hits() and kick() land, in steps

    def add(self, bus, sig, bar, st, gain=1.0, pan=0.0):
        x = self.bus.setdefault(bus, np.zeros((2, self.n)))
        if sig.ndim == 1:
            a = (pan + 1) * np.pi / 4
            sig = np.stack([sig * np.cos(a), sig * np.sin(a)]) * np.sqrt(2)
        pos = secs((bar * self.spbar + st) * self.step) % self.n
        i = 0
        while i < sig.shape[1]:
            m = min(sig.shape[1] - i, self.n - pos)
            x[:, pos:pos + m] += sig[:, i:i + m] * gain
            i += m
            pos = 0

    def hits(self, bus, fn, bar, pattern, gain=1.0, pan=0.0):
        """One character per step: X x o - are velocities, anything else a rest. fn(vel) makes the sound."""
        for st, c in enumerate(pattern.replace("|", "")):
            if c in VEL:
                self.add(bus, fn(VEL[c] * self.rng.uniform(0.88, 1.06)), bar, st + self.swing * (st % 2), gain, pan)

    def roll(self, bus, fn, bar, st, length, count, v0=0.3, v1=0.9, gain=1.0, pan=0.0):
        """count hits squeezed evenly into length steps, getting louder or softer."""
        for k in range(count):
            self.add(bus, fn(v0 + (v1 - v0) * k / max(1, count - 1)), bar, st + length * k / count, gain, pan)

    def kick(self, bar, pattern, fn):
        self.hits("kick", fn, bar, pattern)
        self.kicks += [secs((bar * self.spbar + st + self.swing * (st % 2)) * self.step)
                       for st, c in enumerate(pattern.replace("|", "")) if c in VEL]

    def note(self, name, midi, bar, st, steps, vel=100):
        """Collect a note for part() to play. Overlap two notes on a mono patch and it glides."""
        a = (bar * self.spbar + st) * self.step
        self.notes.setdefault(name, []).append((a, a + steps * self.step - 0.004, midi, vel))

    def line(self, name, root, bar, notes, vel=104):
        """A bass line: (step, length, semitones from root[, velocity])."""
        for st, ln, n, *v in notes:
            self.note(name, root + n, bar, st, ln, v[0] if v else vel)

    def duck(self, db, release):
        n = self.n
        h = np.array(sorted(self.kicks))
        return drive.duck(3 * n, np.concatenate([h, h + n, h + 2 * n]), db, release)[n:2 * n]

    def lfo(self, seconds, lo=0.0, hi=1.0, phase=0.0):
        """Sine that fits a whole number of cycles into the loop."""
        cyc = max(1, round(self.n / SR / seconds))
        return lo + (hi - lo) * (0.5 - 0.5 * np.cos(2 * np.pi * (cyc * np.arange(self.n) / self.n + phase)))

    def get(self, bus):
        return self.bus.get(bus, np.zeros((2, self.n)))


def fx(x, *board):
    """Run twice round the loop and keep the second, with the tails already ringing."""
    n = x.shape[1]
    return Pedalboard(list(board))(np.tile(x, 2).astype(np.float32), SR)[:, n:].astype(float)


def sweep(x, cutoff, res=0.1, mode="lp"):
    n = x.shape[1]
    c = np.tile(cutoff, 2) if np.ndim(cutoff) else cutoff
    return S.svf_stereo(np.tile(x, 2), c, res, mode)[:, n:]


def verb(x, room=0.8, damp=0.5, hp=250, lp=6000, pre=0.0):
    return fx(x, Delay(pre, 0.0, 1.0) if pre else HighpassFilter(20), HighpassFilter(hp),
              Reverb(room, damp, 1.0, 0.0, 1.0, 0.0), LowpassFilter(lp))


def warp(song, x, depth_ms, seconds, spread=0.0):
    """Tape wow: the playback position drifts. With spread the two sides drift apart (a slow chorus)."""
    n = x.shape[1]
    idx = np.arange(n, dtype=float)
    out = []
    for ch in range(2):
        d = song.lfo(seconds, 0, 1, spread * ch) * 0.75 + song.lfo(seconds * 0.23, 0, 1, spread * ch) * 0.25
        p = (idx - d * depth_ms * 0.001 * SR) % n
        i = p.astype(int)
        f = p - i
        out.append(x[ch][i % n] * (1 - f) + x[ch][(i + 1) % n] * f)
    return np.stack(out)


# ------------------------------------------------------------------ synths
def crush(x, drive_, asym=0.2):
    """Lopsided tanh that stays within 1 at any drive (S.blown doesn't: its long side grows without limit)."""
    c = np.tanh(drive_ * asym)
    return (np.tanh(drive_ * (x + asym)) - c) / (1 + abs(c))


def n808(song, midi, steps, slides=(), drive_=5.0, decay=1.4, vel=1.0, asym=0.2, clean=0.35):
    """Distorted 808. slides: (step offset, midi, glide seconds). The drive eats the decay, so it stays
    thick and gets cleaner as it dies; the harmonics carry the note on speakers with no sub."""
    ng = secs(steps * song.step)
    n = ng + secs(0.03)
    t = np.arange(n) / SR
    m = np.full(n, float(midi))
    cur = float(midi)
    for off, to, g in slides:
        a, L = secs(off * song.step), secs(g)
        x = np.clip((np.arange(n) - a) / L, 0, 1)
        m += (to - cur) * x * x * (3 - 2 * x)
        cur = float(to)
    f = mtof(m) * (1 + 0.9 * np.exp(-t / 0.014))
    amp = np.exp(-np.maximum(0, t - 0.08) / decay) * np.minimum(1, t / 0.002)
    s = np.sin(2 * np.pi * np.cumsum(f) / SR) * amp
    y = clean * s + (1 - clean) * crush(s, drive_, asym)
    y[ng:] *= np.linspace(1, 0, n - ng)
    return y * vel


def grit(x, amount, drive_=7.0, top=3200.0):
    """Blown-speaker layer for an 808: its harmonics overdriven again with the sub kept out of it, so the
    growl sits on top and the low end stays solid."""
    h = fx(x, HighpassFilter(140), HighpassFilter(140))
    h = h / (np.percentile(np.abs(h), 99) + 1e-9)
    h = fx(crush(h, drive_, 0.3), HighpassFilter(220), PeakFilter(850, 4, 0.8), LowpassFilter(top), LowpassFilter(top))
    return x + h * amount * np.percentile(np.abs(x), 99)


def drum_skin(freq, tau=0.14, slap=0.3):
    """Conga / tom: a pitched skin with a little slap."""
    def f(vel):
        n = secs(tau * 5)
        t = np.arange(n) / SR
        p = freq * (1 + 0.35 * np.exp(-t / 0.02))
        y = np.sin(2 * np.pi * np.cumsum(p) / SR) * np.exp(-t / tau)
        y += 0.4 * np.sin(2 * np.pi * np.cumsum(p * 1.59) / SR) * np.exp(-t / (tau * 0.4))
        y += slap * svf(noise(n), 1800, 0.3, "bp") * np.exp(-t / 0.008)
        return S.softclip(y, 1.4) * vel
    return f


def struck(midi, partials, vel=1.0, attack=0.001):
    """Anything hit: partials = (ratio, level, decay seconds)."""
    n = secs(max(p[2] for p in partials) * 5)
    t = np.arange(n) / SR
    f = float(mtof(midi))
    y = sum(a * np.sin(2 * np.pi * f * r * t) * np.exp(-t / d) for r, a, d in partials if f * r < 18000)
    return y * np.minimum(1, t / attack) * vel


MUSIC_BOX = ((1, 1.0, 0.55), (2.0, 0.18, 0.35), (3.01, 0.3, 0.16), (5.43, 0.16, 0.06))


def flute(midi, dur, vel=1.0, breath=0.35, bend=0.0):
    ng = secs(dur)
    n = ng + secs(0.35)
    t = np.arange(n) / SR
    m = float(midi) - bend * np.exp(-t / 0.09) + 0.12 * np.sin(2 * np.pi * 4.4 * t) * np.clip((t - 0.4) / 0.6, 0, 1)
    f = mtof(m)
    y = S.sine(f) + 0.22 * S.sine(f * 2) + 0.07 * S.sine(f * 3)
    y += breath * svf(noise(n), f * 2, 0.75, "bp")
    return y * S.adsr(ng, 0.09, 0.8, 0.8, 0.35)[:n] * vel


def horn(midi, dur, fall=0.0):
    """Low brass swell that sags at the end."""
    ng = secs(dur)
    n = ng + secs(0.4)
    t = np.arange(n) / SR
    m = float(midi) - fall * np.clip((t - dur * 0.7) / (dur * 0.3 + 0.4), 0, 1) ** 2
    f = mtof(m)
    o = S.saw(f) + S.saw(f * 1.005, 0.4) + 0.6 * S.saw(f * 0.501, 0.7)
    c = 250 + 1300 * np.clip(t / (dur * 0.5), 0, 1) ** 1.5
    return S.softclip(svf(o * 0.4, c, 0.15), 2.0) * S.adsr(ng, 0.12, 1.0, 0.9, 0.4)[:n]


def crackle(song, rng, per_sec=7.0):
    x = np.zeros((2, song.n))
    for p in rng.integers(0, song.n - 400, int(per_sec * song.n / SR)):
        k = int(rng.integers(8, 60))
        x[rng.integers(2), p:p + k] += rng.uniform(-1, 1, k) * np.linspace(1, 0, k) * rng.random() ** 3
    return x


# ------------------------------------------------------------------ real drums, from the Live library
def _read(path):
    for e in (".wav", ".aif"):
        if os.path.exists(f"{path}{e}"):
            return sf.read(f"{path}{e}", always_2d=True)
    raise FileNotFoundError(path)


def _stretch(x, n):
    """Resample to n samples (changes the pitch, like a sampler)."""
    i = np.linspace(0, x.shape[-1] - 1, n)
    return np.stack([np.interp(i, np.arange(x.shape[-1]), c) for c in np.atleast_2d(x)])


@lru_cache(None)
def shot(name, semis=0.0, length=0.0):
    """One-shot as mono, cut to its attack, peak 1. "Snare/Crispy" is Snare/Snare Crispy; "Cymbal/=Crash LD"
    is Cymbal/Crash LD."""
    kind, rest = name.split("/")
    x, sr = _read(LIVE / "One Shots/Drums" / kind / (rest[1:] if rest[0] == "=" else f"{kind} {rest}"))
    x = x.mean(axis=1)
    x = x[max(0, np.argmax(np.abs(x) > 0.03 * np.abs(x).max()) - 20):]
    x = _stretch(x, int(len(x) * SR / sr / 2 ** (semis / 12)))[0]
    if length:
        x = x[:secs(length)].copy()
    f = min(len(x) // 3, secs(0.02))
    x = np.concatenate([x[:-f], x[-f:] * np.linspace(1, 0, f)])
    return x / np.abs(x).max()


def hit(*layers):
    """Drum from layered one-shots: (name, gain, semitones, seconds). Soft hits are duller as well as quieter."""
    xs = [shot(n, *a) * g for n, g, *a in layers]
    y = np.zeros(max(map(len, xs)))
    for x in xs:
        y[:len(x)] += x
    y /= np.abs(y).max()
    soft = svf(y, 3200.0, 0.0)

    def f(vel):
        k = min(1.0, vel / 0.8)
        return (y * k + soft * (1 - k)) * vel
    return f


class Break:
    """A recorded drum loop fitted to the song's tempo and cut into 16ths, to be played in any order."""

    def __init__(self, song, name, bars):
        x, _ = _read(LIVE / "Loops/Drums/Full" / name)
        self.song = song
        self.x = _stretch(x.T, secs(bars * 16 * song.step))
        self.x /= np.abs(self.x).max()

    def play(self, bus, bar, order, gain=1.0, under=()):
        """under: steps where another snare lands, so the recorded one steps back."""
        pre = secs(0.003)
        ramp = np.linspace(0, 1, pre)
        for st, k in enumerate(order):
            a, b = secs(k * self.song.step), secs((k + 1) * self.song.step)
            y = self.x[:, np.arange(a - pre, b) % self.x.shape[1]].copy()
            y[:, :pre] *= ramp
            y[:, -pre:] *= ramp[::-1]
            self.song.add(bus, y, bar, st - pre / SR / self.song.step, gain * (0.3 if st in under else 1.0))


# ------------------------------------------------------------------ Serum 2, played from here
_B64 = ".ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"


class Serum:
    """One instance per process. Presets are rebuilt as plugin state: both are a JSON header followed by
    zstd-packed CBOR, and the host wraps the state in JUCE's own base64."""
    one = None

    def __init__(self):
        self.p = load_plugin(SERUM, plugin_name="Serum 2")
        self.init = self.p.raw_state
        self.body = re.search(rb"<IComponent>([^<]*)<", self.init)[1]
        n, d = self.body.decode().split(".", 1)
        v = sum(_B64.index(c) << (6 * i) for i, c in enumerate(d))
        self.head, self.base = self.unpack((v & ((1 << 8 * int(n)) - 1)).to_bytes(int(n), "little"))

    @classmethod
    def get(cls):
        cls.one = cls.one or cls()
        return cls.one

    @staticmethod
    def unpack(b):
        n = struct.unpack("<Q", b[9:17])[0]
        return json.loads(b[17:17 + n]), cbor2.loads(
            zstandard.ZstdDecompressor().decompress(b[25 + n:], max_output_size=1 << 28))

    def load(self, preset):
        h, d = self.unpack((PRESETS / f"{preset}.SerumPreset").read_bytes())
        j = json.dumps(dict(self.head, version=h["version"], productVersion=h["productVersion"]),
                       separators=(",", ":")).encode()
        raw = cbor2.dumps({**self.base, **d})
        b = b"XferJson\0" + struct.pack("<Q", len(j)) + j + struct.pack("<II", len(raw), 2) + \
            zstandard.ZstdCompressor().compress(raw)
        bits = np.unpackbits(np.frombuffer(b, np.uint8), bitorder="little")
        bits = np.pad(bits, (0, -len(bits) % 6)).reshape(-1, 6) @ (1 << np.arange(6))
        t = (f"{len(b)}." + "".join(_B64[i] for i in bits)).encode()
        s = self.init.replace(self.body, t)
        self.p.raw_state = s[:4] + struct.pack("<I", struct.unpack("<I", s[4:8])[0] + len(s) - len(self.init)) + s[8:]

    def run(self, notes, n):
        """notes: (start, end, midi, velocity) in seconds."""
        ev = [(bytes([0x90, int(m), int(v)]), a) for a, b, m, v in notes] + \
             [(bytes([0x80, int(m), 0]), b) for a, b, m, v in notes]
        ev.sort(key=lambda e: (round(e[1], 5), e[0][0]))
        y = self.p(ev, duration=n / SR, sample_rate=SR, reset=True).astype(float)
        return np.pad(y, ((0, 0), (0, max(0, n - y.shape[1]))))[:, :n]

    def pitch(self, midi=40):
        """How far from the written note a held note sounds, in semitones."""
        y = self.run([(0, 1.5, midi, 100)], secs(1.5)).mean(axis=0)[secs(0.35):]
        X = np.abs(np.fft.rfft(y * np.hanning(len(y)), 1 << 18))
        f = np.fft.rfftfreq(1 << 18, 1 / SR)
        # the loudest partial that sits on a whole octave of the note, favouring the lowest
        lev = [X[np.abs(f / (mtof(midi) * 2.0 ** o) - 1) < 0.03].max() for o in (-2, -1, 0, 1)]
        return 12 * next(o for o, v in zip((-2, -1, 0, 1), lev) if v > 0.25 * max(lev))


def part(song, name, preset, bass=False, **params):
    """Render the notes collected under name (Song.note) through a Serum preset, twice round the loop.
    A bass is moved by whole octaves until it sounds where it's written."""
    key = hashlib.md5(repr(("v2", preset, bass, params, song.n, song.notes[name])).encode()).hexdigest()[:16]
    keep = Path(__file__).parent / "out" / "cache" / f"{key}.npy"
    if keep.exists():
        return np.load(keep).astype(float)
    z = Serum.get()
    z.load(preset)
    for k, v in params.items():
        setattr(z.p, k, v)
    shift = -z.pitch() if bass else 0
    L = song.n / SR
    ev = [(a + k * L, b + k * L, m + shift, v) for k in (0, 1) for a, b, m, v in song.notes[name]]
    two = z.run(ev, 2 * song.n)
    y = two[:, song.n:].copy()
    # the oscillators run free, so the end wouldn't meet the start: fade into what led up to the start
    k = secs(0.03)
    w = np.linspace(0, 1, k)
    y[:, -k:] = y[:, -k:] * (1 - w) + two[:, song.n - k:song.n] * w
    y /= np.percentile(np.abs(y), 99.5) + 1e-9
    keep.parent.mkdir(parents=True, exist_ok=True)
    np.save(keep, y.astype(np.float32))
    print(f"    {name}: {preset}, {len(song.notes[name])} notes" + (f", moved {shift:+d}" if bass else ""), flush=True)
    return y


def sub(song, name, gain=1.0):
    """A clean sine under a part, from the same notes."""
    for a, b, m, v in song.notes[name]:
        song.add("_sub", n808(song, m, (b - a) / song.step, (), 1.3, 4.0, asym=0.0), 0, a / song.step)
    s = song.bus.pop("_sub")
    return s / (np.percentile(np.abs(s), 99.5) + 1e-9) * gain


def line808(song, name, drive_=6.0, decay=0.9, glide=0.07, asym=0.25):
    """The notes collected under name on our own 808. Overlapping notes slide into each other.
    (Serum's 808 presets are mostly not tuned to the key they're played on.)"""
    chains = []
    for a, b, m, v in sorted(song.notes[name]):
        if chains and a < chains[-1][1] - 0.01:
            c = chains[-1]
            c[1] = b
            c[4].append(((a - c[0]) / song.step, m, glide))
        else:
            chains.append([a, b, m, v, []])
    for a, b, m, v, sl in chains:
        song.add("_808", n808(song, m, (b - a) / song.step, sl, drive_, decay, v / 120, asym, 0.4), 0, a / song.step)
    s = song.bus.pop("_808")
    return s / (np.percentile(np.abs(s), 99.5) + 1e-9)


def low_split(x, hz=120):
    """Take the bottom off; the low end belongs to the sub and the kick."""
    return fx(x, HighpassFilter(hz), HighpassFilter(hz))


def drum_mix(song, room=0.35, wet=0.14, kick=1.0, snare=1.0, hat=0.4, perc=0.6, brk=0.0, drv=1.25, snap=2.5, body=200.0):
    """The snare stays out of the kick's compressor, so it keeps its crack."""
    sn = fx(song.get("snare"), HighpassFilter(110), PeakFilter(body, 1.5, 1.0), PeakFilter(3800, snap, 0.7),
            Compressor(-10, 2.5, 12, 80))
    pc = song.get("perc")
    br = fx(song.get("break"), HighpassFilter(150), HighpassFilter(150), Compressor(-18, 4, 5, 60))
    y = song.get("kick") * kick + br * brk + pc * perc
    y = fx(y, Compressor(-10, 2, 10, 70)) + sn * snare
    y = S.knee_clip(y * drv, 0.65) + fx(song.get("hat"), HighpassFilter(300)) * hat
    return y + verb(sn + pc * 0.4 + br * brk * 0.3, room, 0.5, 300, 8000) * wet
