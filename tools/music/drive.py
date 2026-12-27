"""Driving darksynth for PAINT HUFFING SIMULATOR. Generative composer + arranger + mixer.

Carries on from chess_music/song.py (the chill club-bathroom version), retuned to drive:
straight four-on-the-floor, a rolling 16th distorted bass, 16th arps, a sparse dark lead,
uneven chord lengths with some changes pushed an 8th early, voice-led pads, every kick pumps the mix.

Usage:
  python drive.py [seed] [bpm] [tonic_midi] [out_name]          full song -> out/<name>.wav
  python drive.py loop [seed] [bpm] [tonic_midi] [out_name]     seamless 32-bar loop as stems
      -> out/<name>_{drums,bass,keys,lead}.wav, plus .ogg copies and <name>.json in ../../music/
  tonic_midi = bass root, e.g. 40 = E2
"""
import itertools
import os
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
import pyloudnorm as pyln
import soundfile as sf
from pedalboard import Pedalboard, Reverb, Delay, Compressor, Limiter, HighpassFilter, LowpassFilter, \
    PeakFilter, Chorus

import synth as S
from synth import SR

STYLE = {
    "open_lp": 15000.0,     # master lowpass once the track is open
    "room": 0.12,           # small room on the master
    "hall_room": 0.8,
    "pump_db": 12.0,        # sidechain depth on pads / arp / hall
    "bass_pump_db": 16.0,   # sidechain depth on the rolling bass and sub
    "bass_drive": 3.2,
    "master_blown": 1.4,
    "lufs": -8.5,
}

CHORDS = {"i": (0, "m"), "iv": (5, "m"), "v": (7, "m"), "V": (7, "M"), "bVI": (8, "M"), "bVII": (10, "M"),
          "bIII": (3, "M"), "bII": (1, "M")}
PROGS = [["i", "bVI", "bIII", "bVII"], ["i", "bVI", "iv", "V"], ["i", "iv", "bVI", "bVII"],
         ["i", "bVII", "bVI", "V"], ["i", "bII", "bVI", "V"]]
# bars per chord over an 8-bar phrase: uneven lengths so the changes don't land like a metronome
RHYTHMS = [[3, 1, 2, 2], [2, 2, 3, 1], [3, 1, 3, 1], [4, 2, 1, 1], [2, 1, 3, 2]]
# a second version of the progression for the B halves: one chord swapped for a neighbour
SUBS = {"bVII": ["v", "bIII"], "bVI": ["iv", "bII"], "bIII": ["bVII", "bVI"], "iv": ["bVI", "bII"],
        "V": ["bVII", "v"], "bII": ["iv"], "v": ["bVII"]}
PENTA = [0, 3, 5, 7, 10]
# rolling bass, 16 steps: semitones from the chord root, None = rest
BASS_PATS = [
    [0, 0, 12, 0] * 4,                                                  # gallop with octave
    [0, None, 0, 0] * 4,                                                # chug
    [0, 0, 0, 0, 0, 0, 12, 0, 0, 0, 0, 0, 0, 12, 10, 7],                # chug with a turnaround
    [None, 0, 12, 0] * 4,                                               # off the kick
    [0, 12, 0, 0, 12, 0, 0, 12, 0, 0, 12, 0, 0, 12, 0, 12],             # 3-3-2 octave push
]
STEMS = ("drums", "bass", "keys", "lead")
TONIC = 40


def tones_of(roman):
    root, q = CHORDS[roman]
    return root, [0, 3 if q == "m" else 4, 7]


def broot_of(roman):
    root, _ = CHORDS[roman]
    return root if root <= 6 else root - 12


class Harmony:
    """Everything chord-related a seed decides once: progression, its variant, chord lengths, which changes
    arrive an 8th early."""

    def __init__(self, rng):
        self.prog = PROGS[rng.integers(len(PROGS))]
        self.rhythm = RHYTHMS[rng.integers(len(RHYTHMS))]
        k = int(rng.choice([2, 3]))
        self.alt = list(self.prog)
        self.alt[k] = str(rng.choice(SUBS[self.prog[k]]))
        pairs = list(zip(self.prog, self.prog[1:] + self.prog[:1])) + list(zip(self.alt, self.alt[1:] + self.alt[:1]))
        self.push = {p for p in pairs if rng.random() < 0.5}
        self.push.discard((self.prog[-1], self.prog[0]))  # the turn back to i lands on the one

    def phrase(self, alt=False):
        return list(zip(self.alt if alt else self.prog, self.rhythm))


def timeline(chords):
    """[(roman, bars)] -> roman per 16th step, with pushed changes arriving an 8th early."""
    cs = [r for r, b in chords for _ in range(b * 16)]
    pos = 0
    for k in range(len(chords) - 1):
        pos += chords[k][1] * 16
        if (chords[k][0], chords[k + 1][0]) in H.push:
            cs[pos - 2:pos] = [chords[k + 1][0]] * 2
    return cs


def voice(roman, prev, lo):
    """Four-note voicing (m7 / add9), the one closest to the previous voicing."""
    root, q = CHORDS[roman]
    pcs = [root, root + (3 if q == "m" else 4), root + 7, root + (10 if q == "m" else 14)]
    cands = []
    for combo in itertools.product(*[[lo + ((p - lo) % 12) + 12 * k for k in (0, 1)] for p in pcs]):
        s = sorted(combo)
        if s[-1] - s[0] <= 14 and len(set(s)) == 4:
            cands.append(s)
    centre = lo + 9
    if prev is None:
        return min(cands, key=lambda s: abs(sum(s) / 4 - centre))
    return min(cands, key=lambda s: sum(abs(a - b) for a, b in zip(s, prev)) + 0.3 * abs(sum(s) / 4 - centre))


# ------------------------------------------------------------------ melody: a few long notes, lots of space
def make_hook(rng):
    """2-bar hook (32 steps): 3-4 long notes on the minor pentatonic. Returns [(step, len, semis_from_tonic)]."""
    starts = sorted(rng.choice([0, 6, 8, 12, 14, 16, 20, 22, 24], size=int(rng.integers(3, 5)), replace=False))
    deg = int(rng.choice([2, 3, 4]))
    notes = []
    for i, s in enumerate(starts):
        end = starts[i + 1] if i + 1 < len(starts) else 32
        if i:
            deg = int(np.clip(deg + rng.choice([-2, -1, -1, 1, 1, 0]), 0, 6))
        if i == len(starts) - 1:
            deg = int(rng.choice([0, 3, 5]))
        notes.append((int(s), int(end - s), PENTA[deg % 5] + 12 * (deg // 5)))
    return notes


def fit_to_chord(semis, roman, strong):
    root, tones = tones_of(roman)
    pcs = [(root + t) % 12 for t in tones]
    if not strong or semis % 12 in pcs:
        return semis
    return min(range(semis - 3, semis + 4), key=lambda m: (min(abs(m % 12 - p) for p in pcs) != 0, abs(m - semis)))


# ------------------------------------------------------------------ mixing helpers
class Bus:
    def __init__(self, n):
        self.x = np.zeros((2, n))

    def add(self, sig, start, gain=1.0, pan=0.0):
        if sig.ndim == 1:
            a = (pan + 1) * np.pi / 4
            sig = np.stack([sig * np.cos(a), sig * np.sin(a)]) * np.sqrt(2)
        start = max(0, start)
        end = min(start + sig.shape[1], self.x.shape[1])
        if start < end:
            self.x[:, start:end] += sig[:, : end - start] * gain


def duck(n, hits, depth_db, release):
    """Pumping sidechain: fast dip on each hit, smoothstep recovery over `release` seconds."""
    g = np.ones(n)
    d = 1 - 10 ** (-depth_db / 20)
    L = S.secs(release)
    x = np.linspace(0, 1, L)
    seg = (1 - d) + d * (x * x * (3 - 2 * x))
    pre = S.secs(0.003)
    for h in hits:
        a = max(0, h - pre)
        if h > a:
            g[a:h] = np.minimum(g[a:h], np.linspace(1, 1 - d, h - a))
        e = min(n, h + L)
        g[h:e] = np.minimum(g[h:e], seg[: e - h])
    return g


def gate_curve(n, hits, open_s=0.2, fade_s=0.025):
    g = np.zeros(n)
    o, f = S.secs(open_s), S.secs(fade_s)
    for h in hits:
        e1, e2 = min(n, h + o), min(n, h + o + f)
        g[h:e1] = 1
        g[e1:e2] = np.maximum(g[e1:e2], np.linspace(1, 0, e2 - e1))
    return g


def fx(x, board):
    return board(x.astype(np.float32), SR).astype(float)


# ------------------------------------------------------------------ arrangements
def song_plan():
    p, a = H.phrase(), H.phrase(True)
    brk = [(H.prog[0], 4), (H.prog[1], 2), (H.prog[3], 2)]
    full = {"kick", "clap", "hat", "ohat", "bass", "sub", "arp", "pad"}
    return [
        ("intro", p, {"kick", "bass", "hat_q"}, 0.0, 0.55),
        ("A", p + a, full, 0.75, 0.9),
        ("B", p + a, full | {"lead"}, 1.0, 1.0),
        ("break", brk, {"pad", "arp", "sublong", "riser", "roll"}, 0.5, 0.9),
        ("C", p + a, full | {"lead", "lead_big", "impact"}, 1.0, 1.0),
        ("outro", p, {"kick", "clap", "hat", "bass", "sub"}, 0.9, 0.0),
    ]


def loop_plan():
    """One 32-bar loop, everything on (the game decides what you hear). Rendered three times so reverb and
    delay tails from the end are already ringing at the start; the middle copy is the loop."""
    p, a = H.phrase(), H.phrase(True)
    sec = ("loop", p + a + p + a, {"kick", "clap", "hat", "ohat", "bass", "sub", "arp", "pad", "lead", "crash"},
           1.0, 1.0)
    return [sec, sec, sec]


# ------------------------------------------------------------------ compose
def compose(plan, bpm, hook):
    beat = 60.0 / bpm
    step = beat / 4
    total_bars = sum(b for _, ch, _, _, _ in plan for _, b in ch)
    N = S.secs(total_bars * 4 * beat + 6.0)

    def t_of(bar, st):
        return S.secs((bar * 4 + st / 4) * beat)

    B = {k: Bus(N) for k in ("kick", "snare", "hat", "bass", "sub", "pad", "lead", "arp", "fx")}
    kick_hits, snare_hits = [], []
    filt = np.ones(N)

    bar0 = 0
    for name, chords, L, f0, f1 in plan:
        cs = timeline(chords)
        nb = len(cs) // 16
        s0, s1 = S.secs(bar0 * 4 * beat), S.secs((bar0 + nb) * 4 * beat)
        filt[s0:s1] = np.linspace(f0, f1, s1 - s0)
        # pad / held-sub events: wherever the chord changes
        events = [k for k in range(len(cs)) if k == 0 or cs[k] != cs[k - 1]]
        prev_v = None
        for j, k in enumerate(events):
            nxt = events[j + 1] if j + 1 < len(events) else len(cs)
            ch = cs[k]
            dur = (nxt - k) * step
            if "pad" in L:
                v = voice(ch, prev_v, TONIC + 10)
                prev_v = v
                for m in v:
                    B["pad"].add(S.juno_pad(m, dur - 0.04, a=0.08, r=0.6), t_of(bar0, k), gain=0.25)
            if "sublong" in L:
                m = TONIC - 12 + broot_of(ch)
                m += 12 * (m < 33)
                B["sub"].add(S.sub_note(m, dur * (0.75 if nxt == len(cs) else 0.98), 0.8), t_of(bar0, k))

        for i in range(nb):
            bar = bar0 + i
            phrase_end = i % 8 == 7
            last_bar = i == nb - 1
            fill = (i // 8) % 2 == 1  # every other phrase ends with a bigger fill
            op = f0 + (f1 - f0) * (i / max(1, nb - 1))
            # ---------------- drums
            if "kick" in L:
                for b in range(4):
                    t = t_of(bar, b * 4)
                    B["kick"].add(S.kick(1.0, 0.36, 50.0), t)
                    kick_hits.append(t)
                if phrase_end and fill:
                    t = t_of(bar, 14)
                    B["kick"].add(S.kick(0.6, 0.2, 50.0), t)
                    kick_hits.append(t)
            if "clap" in L:
                for st in (4, 12):
                    t = t_of(bar, st)
                    B["snare"].add(S.snare(1.0), t)
                    B["snare"].add(S.clap(0.9), t)
                    snare_hits.append(t)
                if phrase_end:
                    for st in ((13, 14, 15) if fill else (15,)):
                        B["snare"].add(S.snare(0.25 + 0.12 * (st - 13)), t_of(bar, st), pan=0.15)
            if "roll" in L and i >= nb - 2:
                k0 = (i - (nb - 2)) * 16
                for st in range(0, 16, 1 if last_bar else 2):
                    if last_bar and st >= 12:
                        break  # a beat of silence before the drop
                    t = t_of(bar, st)
                    B["snare"].add(S.snare(0.2 + 0.7 * (k0 + st) / 32), t)
                    snare_hits.append(t)
            if "hat" in L:
                for st in range(16):
                    if "ohat" in L and st % 4 == 2:
                        B["hat"].add(S.hat(0.55, True), t_of(bar, st), pan=-0.35)
                    else:
                        B["hat"].add(S.hat(0.8 if st % 4 == 2 else 0.45 if st % 2 == 0 else 0.3), t_of(bar, st),
                                     pan=0.4)
            elif "hat_q" in L and i >= nb // 2:
                for st in (2, 6, 10, 14):
                    B["hat"].add(S.hat(0.6), t_of(bar, st), pan=0.4)
            if i == 0 and ("crash" in L or "impact" in L or name in ("A", "B")):
                B["fx" if "crash" not in L else "hat"].add(S.crash(0.9, 2.4), t_of(bar, 0), pan=-0.2)
            # ---------------- rolling bass (the engine) + sub on the beats
            if "bass" in L:
                cut = 140 + 420 * op ** 1.5
                env_amt = 300 + 2200 * op
                for st, semi in enumerate(BPAT):
                    if semi is None:
                        continue
                    if last_bar and name == "outro" and st >= 8:
                        break
                    ch = cs[i * 16 + st]
                    m = TONIC + broot_of(ch) + semi
                    if phrase_end and st >= 12:
                        m = TONIC + broot_of(ch) + [0, 3, 5, 7][st - 12] + (12 if fill and st == 15 else 0)
                    acc = 1.0 if st % 4 == 2 else 0.8
                    B["bass"].add(S.bass_note(m, step * 0.8, acc, cut, env_amt, 0.07, 0.5, ST["bass_drive"]),
                                  t_of(bar, st))
            if "sub" in L:
                for b in range(4):
                    m = TONIC - 12 + broot_of(cs[i * 16 + b * 4])
                    B["sub"].add(S.sub_note(m + 12 * (m < 33), beat * 0.95, 0.9), t_of(bar, b * 4))
            # ---------------- a low muted 8th pulse on the chord root, with gaps: felt more than heard.
            # (it was a bright 16th arp up and down two octaves, ping-ponged: the busy, cheesy part)
            if "arp" in L:
                gaps = ((1, 0, 1, 1, 0, 1, 0, 1), (1, 0, 0, 1, 0, 1, 1, 0))[(i // 2) % 2]
                for e in range(8):
                    st = e * 2
                    if not gaps[e] or ("roll" in L and last_bar and st >= 12):
                        continue
                    root, tones = tones_of(cs[i * 16 + st])
                    m = TONIC + 12 + root + (7 if e == 6 and i % 4 == 3 else 0)
                    B["arp"].add(S.mute_pluck(m, step * 1.5, 1.0 if e == 0 else 0.7), t_of(bar, st),
                                 pan=(-0.15, 0.15)[e % 2])
            # ---------------- lead: three long low notes in the back half of every 16 bars, then nothing.
            # (it used to play the hook every 4 bars on a bright gliding saw: too busy, too cheesy)
            if "lead" in L and i % 16 == 8:
                for k, (st, ln, semis) in enumerate(hook[:3]):
                    b2 = k * 2
                    if i + b2 >= nb:
                        break
                    semis = fit_to_chord(semis, cs[(i + b2) * 16], True)
                    m = TONIC + 12 + semis
                    dur = 2 * 16 * step * (0.9 if k < 2 else 1.4)
                    B["lead"].add(S.shadow_lead(m, dur, 0.8), t_of(bar + b2, 0))
                    if "lead_big" in L:
                        B["lead"].add(S.supersaw(m - 12, dur, 5, 10.0, 900, 0.05, 0.4), t_of(bar + b2, 0), gain=0.2)
        if "riser" in L:
            d = 4 * 4 * beat
            B["fx"].add(S.riser(d), S.secs((bar0 + nb - 1) * 4 * beat + 3 * beat) - S.secs(d), gain=0.45)
        if "impact" in L:
            B["fx"].add(S.impact(3.0), S.secs(bar0 * 4 * beat), gain=0.8)
        bar0 += nb
    end = S.secs(bar0 * 4 * beat)
    filt[end:] = filt[end - 1]
    return B, N, end, filt, np.array(sorted(kick_hits)), snare_hits


def mix_stems(B, N, filt, beat, kick_hits, snare_hits):
    """Each stem carries its own share of the hall, so any subset of stems sounds right on its own."""
    d_pump = duck(N, kick_hits, ST["pump_db"], 0.75 * beat)
    d_bass = duck(N, kick_hits, ST["bass_pump_db"], 0.4 * beat)
    d_lead = duck(N, kick_hits, 5, 0.5 * beat)

    def hall(x):
        return fx(x, Pedalboard([Reverb(ST["hall_room"], 0.5, 1.0, 0.0, 1.0, 1.0), HighpassFilter(250),
                                 LowpassFilter(7000)])) * d_pump

    kick = fx(B["kick"].x, Pedalboard([PeakFilter(60, 1.0, 1.0), PeakFilter(300, -4, 1.0)]))
    snare = fx(B["snare"].x, Pedalboard([HighpassFilter(160), PeakFilter(220, 3, 1), PeakFilter(4000, 3, 0.8)]))
    gated = fx(snare, Pedalboard([Reverb(0.9, 0.2, 1.0, 0.0, 1.0)])) * gate_curve(N, snare_hits)
    hats = fx(B["hat"].x, Pedalboard([HighpassFilter(7000)]))
    drums = kick * 1.7 + snare * 1.4 + gated * 0.8 + hats * 1.0
    drums = S.knee_clip(fx(drums, Pedalboard([Compressor(-14, 3, 5, 60)])) * 1.4, 0.6) * 1.5
    drums += hall(snare * 0.15) * 0.45

    bass = B["bass"].x.mean(axis=0, keepdims=True).repeat(2, axis=0)
    bass = fx(bass, Pedalboard([HighpassFilter(70), PeakFilter(900, 3, 1.0), LowpassFilter(5000)])) * d_bass
    sub = B["sub"].x.mean(axis=0, keepdims=True).repeat(2, axis=0)
    sub = fx(sub, Pedalboard([LowpassFilter(120)])) * d_bass

    pad = fx(B["pad"].x, Pedalboard([Chorus(0.6, 0.6, 9.0, 0.0, 0.8), HighpassFilter(220)]))
    pad = S.svf_stereo(pad, 900 + 2600 * filt, 0.15, "lp")
    arp = fx(B["arp"].x, Pedalboard([HighpassFilter(120), Delay(beat * 0.75, 0.2, 0.15)]))
    arp = S.svf_stereo(arp, 700 + 1800 * filt ** 2, 0.15, "lp")
    lead = fx(B["lead"].x, Pedalboard([HighpassFilter(180), LowpassFilter(3500)]))
    fxb = B["fx"].x
    return {
        "drums": drums,
        "bass": bass * 0.65 + sub * 0.3,
        "keys": pad * d_pump * 0.35 + arp * d_pump * 0.45 + hall(pad * 0.5 + arp * 0.4) * 0.45,
        "lead": lead * d_lead * 0.55 + hall(lead * 0.45) * 0.45,
        "fx": fxb * 0.35 + hall(fxb * 0.4) * 0.45,
    }


MASTER_EQ = [PeakFilter(55, 2.5, 0.9), PeakFilter(400, -2.5, 0.8), PeakFilter(3000, 3.0, 0.6),
             PeakFilter(9000, 2.0, 0.7)]


# ------------------------------------------------------------------ renders
def setup(seed, style):
    global H, BPAT, ST
    ST = dict(STYLE, **(style or {}))
    rng = np.random.default_rng(seed)
    H = Harmony(rng)
    BPAT = BASS_PATS[rng.integers(len(BASS_PATS))]
    return make_hook(rng)


def describe(out, bpm):
    print(f"[Info] {out}: {bpm:.0f} bpm, {' '.join(f'{r}x{b}' for r, b in H.phrase())}"
          f" / alt {' '.join(H.alt)}, pushed {sorted(H.push)}")


def render(seed=1, bpm=122.0, out=None, style=None):
    out = out or f"drive_s{seed}"
    hook = setup(seed, style)
    describe(out, bpm)
    B, N, end, filt, kh, sh = compose(song_plan(), bpm, hook)
    print("[Info] mixing")
    st = mix_stems(B, N, filt, 60.0 / bpm, kh, sh)
    mix = sum(st.values())[:, : end + S.secs(4)]
    cut = np.geomspace(400, ST["open_lp"], 256)[np.clip((filt[: mix.shape[1]] * 255).astype(int), 0, 255)]
    cut = np.convolve(cut, np.ones(2048) / 2048, mode="same")

    print("[Info] mastering")
    meter = pyln.Meter(SR)
    mix *= 10 ** ((-14 - meter.integrated_loudness(mix.T)) / 20)
    m = S.blown(mix * 1.4, ST["master_blown"], 0.08)
    m = fx(m, Pedalboard(MASTER_EQ))
    m = S.svf_stereo(m, cut, 0.2, "lp")
    m = fx(m, Pedalboard([Reverb(0.2, 0.2, ST["room"], 1.0, 0.9), HighpassFilter(25),
                          Compressor(-10, 2.0, 15, 120)]))
    fade = S.secs(3)
    m[:, -fade:] *= np.linspace(1, 0, fade) ** 2
    g = 1.0
    for _ in range(6):
        o = fx(S.knee_clip(m * g, 0.8) * 0.97, Pedalboard([Limiter(-0.3, 120)]))
        lufs = meter.integrated_loudness(o.T)
        g *= 10 ** ((ST["lufs"] - lufs) / 20)
    outdir = Path(__file__).parent / "out"
    outdir.mkdir(exist_ok=True)
    wav = outdir / f"{out}.wav"
    sf.write(wav, o.T.astype(np.float32), SR, subtype="PCM_24")
    print(f"[Pass] wrote {wav}  ({o.shape[1] / SR:.1f}s, {lufs:.2f} LUFS)")
    return wav


def render_loop(seed=1, bpm=122.0, out=None, style=None, lufs=-11.0):
    """Seamless loop stems for the game. No master saturation (it isn't linear, and the stems are summed live);
    the same EQ and one shared gain on every stem, then a gentle per-stem clip."""
    out = out or f"drive_s{seed}"
    hook = setup(seed, style)
    describe(out, bpm)
    plan = loop_plan()
    B, N, end, filt, kh, sh = compose(plan, bpm, hook)
    print("[Info] mixing stems")
    st = mix_stems(B, N, filt, 60.0 / bpm, kh, sh)
    loop_bars = sum(b for _, b in plan[0][1])
    L = S.secs(loop_bars * 4 * 60.0 / bpm)
    stems = {k: fx(st[k], Pedalboard(MASTER_EQ + [HighpassFilter(25)]))[:, L: 2 * L] for k in STEMS}
    meter = pyln.Meter(SR)
    full = sum(stems.values())
    g = 10 ** ((lufs - meter.integrated_loudness(full.T)) / 20)
    stems = {k: S.knee_clip(v * g, 0.85) for k, v in stems.items()}
    full = sum(stems.values())
    peak = np.abs(full).max()
    if peak > 0.98:  # all four at full must not clip the game's bus
        stems = {k: v * 0.98 / peak for k, v in stems.items()}
        full *= 0.98 / peak
    outdir = Path(__file__).parent / "out"
    outdir.mkdir(exist_ok=True)
    game = Path(__file__).resolve().parents[2] / "music"
    game.mkdir(exist_ok=True)
    for k, v in list(stems.items()) + [("full", full)]:
        wav = outdir / f"{out}_{k}.wav"
        sf.write(wav, v.T.astype(np.float32), SR, subtype="PCM_16")
        if k != "full":
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "6",
                            str(game / f"{out}_{k}.ogg")], check=True)
    (game / f"{out}.json").write_text(json.dumps({"bpm": bpm, "bars": loop_bars, "stems": list(STEMS)}))
    print(f"[Pass] {out}: {loop_bars} bars, {L / SR:.2f}s loop, {meter.integrated_loudness(full.T):.2f} LUFS "
          f"all-in, peak {20 * np.log10(np.abs(full).max()):.2f} dBFS -> {game}")


def reimport():
    root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    exe = os.path.join(root, "Godot_v4.7.2-stable_win64.exe")
    if not os.path.exists(exe):
        print("[Fail] no Godot exe to re-import with: open the project in the editor once")
        return
    import subprocess
    r = subprocess.run([exe, "--headless", "--path", root, "--import"], capture_output=True, text=True)
    print("[Pass] re-imported into the game" if r.returncode == 0 else "[Fail] re-import: " + r.stderr[-400:])


if __name__ == "__main__":
    args = sys.argv[1:]
    loop = bool(args) and args[0] == "loop"
    if loop:
        args = args[1:]
    seed = int(args[0]) if len(args) > 0 else 1
    bpm = float(args[1]) if len(args) > 1 else 122.0
    if len(args) > 2:
        TONIC = int(args[2])
    name = args[3] if len(args) > 3 else None
    (render_loop if loop else render)(seed, bpm, out=name)
    # the game plays Godot's imported copies, not these files: without a re-import it keeps the old song
    if "--no-import" not in sys.argv:
        reimport()
