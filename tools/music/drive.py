"""Driving darksynth for NOT AGAIN. Generative composer + arranger + mixer.

Carries on from chess_music/song.py (the chill club-bathroom version), retuned to drive:
straight four-on-the-floor, a rolling 16th distorted bass, 16th arps, a riffy lead,
two bars per chord, short intro, one short break, every kick pumps the mix.

Usage: python drive.py [seed] [bpm] [tonic_midi] [out_name]
  tonic_midi = bass root, e.g. 40 = E2
"""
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
    "swing": 0.5,           # straight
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
AEOLIAN = [0, 2, 3, 5, 7, 8, 10]
# rolling bass, 16 steps: semitones from the chord root, None = rest
BASS_PATS = [
    [0, 0, 12, 0] * 4,                                                  # gallop with octave
    [0, None, 0, 0] * 4,                                                # chug
    [0, 0, 0, 0, 0, 0, 12, 0, 0, 0, 0, 0, 0, 12, 10, 7],                # chug with a turnaround
    [None, 0, 12, 0] * 4,                                               # off the kick
    [0, 12, 0, 0, 12, 0, 0, 12, 0, 0, 12, 0, 0, 12, 0, 12],             # 3-3-2 octave push
]
TONIC = 40


def tones_of(roman):
    root, q = CHORDS[roman]
    return root, [0, 3 if q == "m" else 4, 7]


def broot_of(roman):
    root, _ = CHORDS[roman]
    return root if root <= 6 else root - 12


def expand(prog, bars_per_chord=2, reps=1):
    return [c for _ in range(reps) for c in prog for _ in range(bars_per_chord)]


def arrangement(prog):
    """(name, chords per bar, layers, filter 0..1 at start, filter at end)."""
    return [
        ("intro", expand(prog, 2), {"kick", "bass", "hat_q"}, 0.0, 0.55),
        ("A", expand(prog, 2, 2), {"kick", "clap", "hat", "ohat", "bass", "sub", "arp", "pad"}, 0.75, 0.9),
        ("B", expand(prog, 2, 2), {"kick", "clap", "hat", "ohat", "bass", "sub", "arp", "pad", "lead"}, 1.0, 1.0),
        ("break", expand(prog, 2), {"pad", "arp", "sublong", "riser", "roll"}, 0.5, 0.9),
        ("C", expand(prog, 2, 2), {"kick", "clap", "hat", "ohat", "bass", "sub", "arp", "pad", "lead", "lead_hi",
                                   "impact"}, 1.0, 1.0),
        ("outro", expand(prog, 2), {"kick", "clap", "hat", "bass", "sub"}, 0.9, 0.0),
    ]


# ------------------------------------------------------------------ melody: a riff, not a sigh
def make_riff(rng):
    """2-bar riff (32 steps) on 8ths with a few held notes. Returns [(step, len, semis_from_tonic)].
    Bar 1 is the call, bar 2 repeats its opening and answers differently."""
    call_starts = sorted(rng.choice(range(0, 16, 2), size=int(rng.integers(4, 7)), replace=False).tolist())
    if 0 not in call_starts:
        call_starts[0] = 0
    deg = int(rng.choice([4, 5, 7]))  # 5th, b6, octave
    call = []
    for s in call_starts:
        call.append((s, deg))
        deg = int(np.clip(deg + rng.choice([-2, -1, -1, 1, 1, 2, -3]), 0, 9))
    half = len(call) // 2
    answer = [(s + 16, d) for s, d in call[:half]]
    deg = answer[-1][1]
    for s in sorted(rng.choice(range(8, 16, 2), size=int(rng.integers(2, 4)), replace=False).tolist()):
        if s + 16 > answer[-1][0]:
            deg = int(np.clip(deg + rng.choice([-2, -1, 1, 2]), 0, 9))
            answer.append((s + 16, deg))
    answer[-1] = (answer[-1][0], int(rng.choice([0, 4, 7])))  # land on root / 5th / octave
    out = []
    seq = call + answer
    for k, (s, d) in enumerate(seq):
        end = seq[k + 1][0] if k + 1 < len(seq) else 32
        if k + 1 < len(seq) and seq[k + 1][0] == 16:
            end = min(end, s + 4)  # leave a breath before the answer
        semis = AEOLIAN[d % 7] + 12 * (d // 7)
        out.append((int(s), int(max(1, min(end - s, 6))), semis))
    return out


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


# ------------------------------------------------------------------ render
def render(seed=1, bpm=122.0, out=None, style=None):
    st_ = dict(STYLE, **(style or {}))
    out = out or f"drive_s{seed}"
    rng = np.random.default_rng(seed)
    beat = 60.0 / bpm
    step = beat / 4
    sw = st_["swing"]
    prog = PROGS[rng.integers(len(PROGS))]
    bpat = BASS_PATS[rng.integers(len(BASS_PATS))]
    riff = make_riff(rng)
    sections = arrangement(prog)
    total_bars = sum(len(c) for _, c, _, _, _ in sections)
    N = S.secs(total_bars * 4 * beat + 6.0)
    print(f"[Info] {out}: {bpm:.0f} bpm, {' '.join(prog)}, {total_bars} bars")

    def t_of(bar, st):
        b, s = divmod(st, 4)
        return S.secs((bar * 4 + b + [0, sw / 2, sw, sw + (1 - sw) / 2][s]) * beat)

    names = ("kick", "snare", "hat", "bass", "sub", "pad", "lead", "arp", "fx")
    B = {k: Bus(N) for k in names}
    kick_hits, snare_hits = [], []
    filt = np.ones(N)  # 0..1 "how open" per sample, drives bass cutoff and the master lowpass

    bar0 = 0
    for name, chords, L, f0, f1 in sections:
        nb = len(chords)
        s0, s1 = S.secs(bar0 * 4 * beat), S.secs((bar0 + nb) * 4 * beat)
        filt[s0:s1] = np.linspace(f0, f1, s1 - s0)
        for i, ch in enumerate(chords):
            bar = bar0 + i
            root, tones = tones_of(ch)
            broot = broot_of(ch)
            new_chord = i == 0 or chords[i - 1] != ch
            hold = 1
            while i + hold < nb and chords[i + hold] == ch:
                hold += 1
            phrase_end = i % 8 == 7
            last_bar = i == nb - 1
            op = f0 + (f1 - f0) * (i / max(1, nb - 1))
            # ---------------- drums
            if "kick" in L:
                for b in range(4):
                    t = t_of(bar, b * 4)
                    B["kick"].add(S.kick(1.0, 0.36, 50.0), t)
                    kick_hits.append(t)
                if phrase_end and rng.random() < 0.5:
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
                    for st in (13, 14, 15):
                        B["snare"].add(S.snare(0.25 + 0.12 * (st - 13)), t_of(bar, st), pan=0.15)
            if "roll" in L and i >= nb - 2:
                k0 = (i - (nb - 2)) * 16
                for st in range(0, 16, 1 if i == nb - 1 else 2):
                    if last_bar and st >= 12:
                        break  # a beat of silence before the drop
                    v = 0.2 + 0.7 * (k0 + st) / 32
                    t = t_of(bar, st)
                    B["snare"].add(S.snare(v), t)
                    snare_hits.append(t)
            if "hat" in L:
                for st in range(16):
                    v = (0.8 if st % 4 == 2 else 0.45 if st % 2 == 0 else 0.3)
                    if "ohat" in L and st % 4 == 2:
                        B["hat"].add(S.hat(0.55, True), t_of(bar, st), pan=-0.35)
                    else:
                        B["hat"].add(S.hat(v), t_of(bar, st), pan=0.4)
            elif "hat_q" in L and i >= nb // 2:
                for st in (2, 6, 10, 14):
                    B["hat"].add(S.hat(0.6), t_of(bar, st), pan=0.4)
            if new_chord and i % 8 == 0 and ("impact" in L or (name in ("A", "B") and i == 0)):
                B["fx"].add(S.crash(0.9, 2.4), t_of(bar, 0), pan=-0.2)
            # ---------------- rolling bass (the engine) + sub
            if "bass" in L:
                cut = 140 + 420 * op ** 1.5
                env_amt = 300 + 2200 * op
                for st, semi in enumerate(bpat):
                    if semi is None:
                        continue
                    if last_bar and name == "outro" and st >= 8:
                        break
                    m = TONIC + broot + semi
                    if phrase_end and st >= 12:
                        m = TONIC + broot + [0, 3, 5, 7][st - 12] + 12 * (rng.random() < 0.3)
                    acc = 1.0 if st % 4 == 2 else 0.8
                    B["bass"].add(S.bass_note(m, step * 0.8, acc, cut, env_amt, 0.07, 0.5, st_["bass_drive"]),
                                  t_of(bar, st))
            if "sub" in L:
                for b in range(4):
                    B["sub"].add(S.sub_note(TONIC - 12 + broot + 12 * (TONIC - 12 + broot < 33),
                                            beat * 0.95, 0.9), t_of(bar, b * 4))
            if "sublong" in L and new_chord:
                m = TONIC - 12 + broot + 12 * (TONIC - 12 + broot < 33)
                B["sub"].add(S.sub_note(m, hold * 4 * beat * (0.75 if i + hold >= nb else 0.98), 0.8),
                             t_of(bar, 0))
            # ---------------- pad
            if "pad" in L and new_chord:
                voicing = [TONIC + 12 + root + t for t in tones] + [TONIC + 24 + root]
                voicing = [v - 12 if v > TONIC + 30 else v for v in voicing]
                for v in voicing:
                    B["pad"].add(S.juno_pad(v, hold * 4 * beat - 0.05, a=0.08, r=0.6), t_of(bar, 0), gain=0.3)
            # ---------------- 16th arp, up-down through two octaves
            if "arp" in L:
                ladder = [0, tones[1], 7, 12, 12 + tones[1], 19, 12 + tones[1], 12, 7, tones[1]]
                for st in range(16):
                    if "roll" in L and last_bar and st >= 12:
                        break
                    m = TONIC + 24 + root + ladder[(st + i * 16) % len(ladder)]
                    m = m - 12 if m > TONIC + 48 else m
                    B["arp"].add(S.pluck(m, step * 0.9, 0.75 if st % 4 else 1.0), t_of(bar, st),
                                 pan=(-0.75, 0.75)[st % 2])
            # ---------------- lead riff on every other bar pair
            if "lead" in L and i % 2 == 0:
                up = 12 if "lead_hi" in L else 0
                prev = None
                vary = (i // 2) % 4 == 3
                for k, (st, ln, semis) in enumerate(riff):
                    b2, s2 = divmod(st, 16)
                    if i + b2 >= nb:
                        break
                    if vary and k == len(riff) - 1:
                        semis += 2 if semis % 12 in (0, 5) else -2
                    semis = fit_to_chord(semis, chords[i + b2], s2 % 4 == 0)
                    m = TONIC + 24 + semis + up
                    B["lead"].add(S.lead_note(m, ln * step * 0.92, 0.85, prev, cutoff=2600 + 1200 * (up > 0)),
                                  t_of(bar + b2, s2))
                    if up:
                        B["lead"].add(S.supersaw(m - 12, ln * step * 0.92, 5, 12.0, 2400, 0.01, 0.25), t_of(bar + b2, s2),
                                      gain=0.35)
                    prev = m
        if "riser" in L:
            d = 4 * 4 * beat
            B["fx"].add(S.riser(d), S.secs((bar0 + nb - 1) * 4 * beat + 3 * beat) - S.secs(d), gain=0.45)
        if "impact" in L:
            B["fx"].add(S.impact(3.0), S.secs(bar0 * 4 * beat), gain=0.8)
        bar0 += nb
    end = S.secs(bar0 * 4 * beat)
    filt[end:] = filt[end - 1]

    # ------------------------------------------------------------- mix
    print("[Info] mixing")
    kick_hits = np.array(sorted(kick_hits))
    d_pump = duck(N, kick_hits, st_["pump_db"], 0.75 * beat)
    d_bass = duck(N, kick_hits, st_["bass_pump_db"], 0.4 * beat)
    d_lead = duck(N, kick_hits, 5, 0.5 * beat)

    kick = fx(B["kick"].x, Pedalboard([PeakFilter(60, 1.0, 1.0), PeakFilter(300, -4, 1.0)]))
    snare = fx(B["snare"].x, Pedalboard([HighpassFilter(160), PeakFilter(220, 3, 1), PeakFilter(4000, 3, 0.8)]))
    gated = fx(snare, Pedalboard([Reverb(0.9, 0.2, 1.0, 0.0, 1.0)])) * gate_curve(N, snare_hits)
    hats = fx(B["hat"].x, Pedalboard([HighpassFilter(7000)]))
    drums = kick * 1.7 + snare * 1.4 + gated * 0.8 + hats * 1.0
    drums = S.knee_clip(fx(drums, Pedalboard([Compressor(-14, 3, 5, 60)])) * 1.4, 0.6) * 1.5

    bass = B["bass"].x.mean(axis=0, keepdims=True).repeat(2, axis=0)
    bass = fx(bass, Pedalboard([HighpassFilter(70), PeakFilter(900, 3, 1.0), LowpassFilter(5000)])) * d_bass
    sub = B["sub"].x.mean(axis=0, keepdims=True).repeat(2, axis=0)
    sub = fx(sub, Pedalboard([LowpassFilter(120)])) * d_bass

    pad = fx(B["pad"].x, Pedalboard([Chorus(0.6, 0.6, 9.0, 0.0, 0.8), HighpassFilter(220)]))
    pad = S.svf_stereo(pad, 900 + 2600 * filt, 0.15, "lp")
    arp = fx(B["arp"].x, Pedalboard([HighpassFilter(350), Delay(beat * 0.75, 0.35, 0.3)]))
    arp = S.svf_stereo(arp, 1200 + 6000 * filt ** 2, 0.25, "lp")
    lead = fx(B["lead"].x, Pedalboard([Chorus(0.3, 0.25, 6.0, 0.0, 0.35), HighpassFilter(250),
                                       Delay(beat * 0.75, 0.3, 0.25)]))
    fxb = B["fx"].x

    send = pad * 0.5 + lead * 0.45 + arp * 0.4 + snare * 0.15 + fxb * 0.4
    hall = fx(send, Pedalboard([Reverb(st_["hall_room"], 0.5, 1.0, 0.0, 1.0, 1.0), HighpassFilter(250),
                                LowpassFilter(7000)])) * d_pump

    mix = (drums + bass * 0.65 + sub * 0.3 + pad * d_pump * 0.35 + arp * d_pump * 0.45
           + lead * d_lead * 0.55 + fxb * 0.35 + hall * 0.45)
    mix = mix[:, : end + S.secs(4)]
    cut = np.geomspace(400, st_["open_lp"], 256)[np.clip((filt[: mix.shape[1]] * 255).astype(int), 0, 255)]
    cut = np.convolve(cut, np.ones(2048) / 2048, mode="same")

    # ------------------------------------------------------------- master
    print("[Info] mastering")
    meter = pyln.Meter(SR)
    mix *= 10 ** ((-14 - meter.integrated_loudness(mix.T)) / 20)
    m = S.blown(mix * 1.4, st_["master_blown"], 0.08)
    m = fx(m, Pedalboard([PeakFilter(55, 2.5, 0.9), PeakFilter(400, -2.5, 0.8), PeakFilter(3000, 3.0, 0.6), PeakFilter(9000, 2.0, 0.7)]))
    m = S.svf_stereo(m, cut, 0.2, "lp")
    m = fx(m, Pedalboard([Reverb(0.2, 0.2, st_["room"], 1.0, 0.9), HighpassFilter(25),
                          Compressor(-10, 2.0, 15, 120)]))
    fade = S.secs(3)
    m[:, -fade:] *= np.linspace(1, 0, fade) ** 2
    g = 1.0
    for _ in range(6):
        o = fx(S.knee_clip(m * g, 0.8) * 0.97, Pedalboard([Limiter(-0.3, 120)]))
        lufs = meter.integrated_loudness(o.T)
        g *= 10 ** ((st_["lufs"] - lufs) / 20)
    outdir = Path(__file__).parent / "out"
    outdir.mkdir(exist_ok=True)
    wav = outdir / f"{out}.wav"
    sf.write(wav, o.T.astype(np.float32), SR, subtype="PCM_24")
    print(f"[Pass] wrote {wav}  ({o.shape[1] / SR:.1f}s, {lufs:.2f} LUFS)")
    return wav


if __name__ == "__main__":
    seed = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    bpm = float(sys.argv[2]) if len(sys.argv) > 2 else 122.0
    if len(sys.argv) > 3:
        TONIC = int(sys.argv[3])
    render(seed, bpm, out=sys.argv[4] if len(sys.argv) > 4 else None)
