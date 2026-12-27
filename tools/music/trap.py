"""Trap, half-time and drum and bass for PAINT HUFFING SIMULATOR: distorted 808s and breaks, no four-on-the-floor.

Unlike drive.py there is no shared arrangement and no seed that picks one: every track below is written
out by hand, with its own tempo, groove, bass, instruments and form. The drums are real ones out of the
Live library and the synths are Serum 2 presets, both played from loop.py.

  liquid_dnb 174, liquid drum and bass: a live break recut, long analog bass notes, electric piano
  house    138, trap: music box and upright piano, 808 that answers the kick
  theater   64, screwed: triplet grid, warped organ, walking blown 808
  cellar   152, rage: galloping bass under a phrygian stab riff, stops and snare rolls (the boss floor)
  woods    170, half-time drum and bass: growling 8ths under wide pads
  jungle   144, drill: 3-3-2 hats, late snare, sliding 808, mallets, hand drums

Usage:
  python trap.py [track ...] [--game]      default: all of them, in parallel
      -> out/trap_<track>_{drums,bass,keys,lead,full}.wav, .ogg stems and a .json, and the song as
         out/listen/<track>.mp3. Nothing outside out/ is touched.
  --game puts the .ogg stems and .json in ../../music/ instead and re-imports them. Which floor plays
  what is TRACKS in scripts/music.gd.
The json's bpm is the tempo you nod to (half the written one for half-time), for the rat and the layers.
"""
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor

import pyloudnorm as pyln

from loop import *

STEMS = ("drums", "bass", "keys", "lead")
HERE = Path(__file__).resolve().parent


def step_to(a, b, scale):
    """The scale note next to b on a's side: a way into the next chord."""
    d = -1 if b > a else 1
    n = b + d
    while n % 12 not in scale:
        n += d
    return n


# ------------------------------------------------------------------ liquid_dnb: liquid drum and bass
def liquid(rng):
    s = Song(174, 64)
    T = 36  # C2; the bass hangs around and under it
    scale = {0, 2, 3, 5, 7, 8, 10}
    brk = Break(s, "Drum and Bass Live 170 bpm", 2)
    kick = hit(("Kick/Jungle SP 1", 0.8), ("Kick/Short and Solid 1", 0.7))
    snare = hit(("Snare/Stick Hit Hard British Vintage", 1.0, 5), ("Snare/Crispy", 0.8, 5), ("Snare/Impact 1", 0.35, 5, 0.14))
    ghost = hit(("Snare/Stick Hit Soft Dry Session", 1.0),)
    hat, ride = hit(("Hihat/Closed Stick Tip Medium", 1.0),), hit(("Ride/Stick Mid Medium Dry Session", 1.0, 0, 0.5),)
    crash = hit(("Cymbal/=Crash Dry Session Hard 1", 1.0, 0, 2.5),)
    R = list(range(32))
    # the break recut, two bars at a time
    cuts = [R, R[:24] + [16, 17, 4, 23, 28, 29, 4, 5], R[:8] + [0, 1, 10, 11] + R[12:28] + [4, 5, 12, 4],
            R[:20] + [20, 21, 20, 21, 6, 7, 28, 29, 28, 5, 4, 12]]
    cm9, ab, fm9, gm, eb, bb = (0, (27, 31, 34, 38)), (-4, (24, 27, 31, 34)), (-7, (20, 24, 27, 31)), \
        (-5, (22, 26, 29, 34)), (3, (22, 26, 29, 31)), (-2, (22, 26, 29, 36))
    prog = {"A": [cm9, ab, fm9, gm], "B": [ab, bb, cm9, eb]}
    comp = [[(0, 7, 92), (10, 5, 70), (19, 11, 84)], [(0, 5, 88), (6, 9, 78), (22, 8, 88)], [(3, 12, 90), (16, 5, 72), (26, 5, 80)]]
    # a few long notes that leave the break room: on the one, a push off the beat, and a way into the next chord
    roll = [[(0, 8, 0, 118), (10, 5, 0), (16, 10, 0, 112)], [(0, 9, 0, 118), (12, 4, 0), (19, 8, 0, 112)]]
    form = [("intro", "A"), ("roll", "A"), ("roll", "B"), ("air", "A"), ("roll", "A"), ("full", "B"), ("air", "B"), ("full", "A")]
    for q, (how, key) in enumerate(form):
        for p, (root, vc) in enumerate(prog[key]):
            b = q * 8 + p * 2
            nxt = (prog[key] + prog[form[(q + 1) % 8][1]])[p + 1][0]
            into = step_to(root, nxt, scale) - root
            for st, ln, v in (comp[(p + q) % 3] if how != "air" else [(0, 30, 74)]):
                for k, n in enumerate(vc):
                    s.note("ep", T + n, b, st + 0.06 * k, ln, v)
            for n in vc:
                s.note("pad", T + n, b, 0, 31.5, 80)
            if how in ("air", "intro"):
                tune = (((6, 8, 43), (14, 6, 41), (20, 12, 39)), ((4, 18, 38), (22, 10, 36)),
                        ((6, 6, 39), (12, 12, 36), (24, 8, 34)), ((8, 22, 38),))[p]
                for st, ln, n in tune:
                    s.note("piano", T + n, b, st, ln, 78)
            if how == "air":
                s.line("bass", T + root, b, [(0, 15, 0), (16, 10, 0), (28, 3.5, into)], 90)
                s.hits("hat", hat, b, "x.o.x.o.x.o.x.o.", 0.8, 0.2)
                s.hits("hat", hat, b + 1, "x.o.x.o.x.o.x.oo", 0.8, 0.2)
                if p >= 2:
                    brk.play("break", b, R, 0.5)
                if p == 3:
                    s.roll("snare", ghost, b + 1, 8, 8, 12, 0.3, 1.0)
                continue
            if how != "intro" or p >= 2:
                s.line("bass", T + root, b, roll[(p + q) % 2])
                s.line("bass", T + root, b + 1, [(12, 3.6, into)])
            brk.play("break", b, cuts[3 if p == 3 else (p + q) % 3], under=(4, 12, 20, 28))
            for i in range(2):
                late = p == 3 and i == 1
                s.kick(b + i, "X.........X....." if (p + i) % 2 == 0 else "X..o......X..x..", kick)
                s.hits("snare", snare, b + i, "....X.......X..." if not late else "....X.......X.x.")
                s.hits("snare", ghost, b + i, ".......-.o.....-", 0.5, 0.1)
                if how != "intro":
                    s.hits("hat", ride, b + i, "x...x...x...x..." if how == "roll" else "x.o.x.o.x.o.x.o.", 0.5, -0.3)
        if how in ("roll", "full"):
            s.add("hat", crash(0.8), q * 8, 0, 0.8, -0.2)
        if how in ("air", "full"):
            for st, ln, n in ((0, 28, 31), (32, 30, 34), (64, 46, 31), (112, 14, 29)):
                s.note("voice", T + n, q * 8, st, ln, 84)
    ep = fx(part(s, "ep", "E Piano/EP - Mark1 Stage"), HighpassFilter(160))
    pad = sweep(low_split(part(s, "pad", "Pad/PD - Analog Silk Sweep"), 200), s.lfo(22, 700, 3500))
    piano = fx(part(s, "piano", "Piano/PN - Emotional Upright"), HighpassFilter(180))
    piano = piano + fx(piano, Delay(s.step * 6, 0.4, 1.0), LowpassFilter(3000)) * 0.35
    voice = low_split(part(s, "voice", "Pad/PD - Airy Chant"), 250)
    rs = low_split(part(s, "bass", "Bass/Retro Analog/BA - Neon Drive", True), 90)
    rs = grit(fx(rs, PeakFilter(700, 4, 0.8)), 0.5, 4.0, 3500.0)
    d = s.duck(7, 0.08)
    return s, {
        "drums": drum_mix(s, 0.3, 0.12, 0.9, 1.0, 0.3, brk=1.1, drv=1.3, body=290.0),
        "bass": (rs * 0.6 + sub(s, "bass", 0.75)) * d,
        "keys": ep * 0.5 + pad * 0.2 * s.duck(3, 0.2) + piano * 0.35 + verb(ep * 0.4 + piano * 0.6, 0.8, 0.4) * 0.14,
        "lead": voice * 0.4 + verb(voice, 0.9, 0.4) * 0.2,
    }, 87.0


# ------------------------------------------------------------------ house: trap with a music box
def house(rng):
    s = Song(138, 40)
    T = 29  # F1
    kick = hit(("Kick/Short and Solid 1", 1.0), ("Kick/808 Click Layer", 0.4))
    snare = hit(("Snare/Heavy", 1.0), ("Snare/Stacked", 0.6), ("Clap/Trap Layer", 0.5))
    hat, ohat = hit(("Hihat/Closed Crisp", 1.0),), hit(("Hihat/Open 808", 1.0, 0, 0.35),)
    rim, crash = hit(("Rim/808", 1.0),), hit(("Cymbal/=Crash Gen Purpose", 1.0, 0, 2.5),)
    A = [(0, "i"), (0, "i"), (8, "VI"), (7, "V")]
    box = {"i": [(0, 7), (3, 8), (6, 7), (16, 3), (22, 2), (24, 0)], "VI": [(0, 8), (6, 7), (12, 3), (22, 5), (24, 3)],
           "V": [(0, 7), (3, 11), (6, 7), (18, 2), (24, -1)], "iv": [(0, 5), (12, 8), (24, 7)], "II": [(0, 1), (12, 5), (28, 1)]}
    chord = {"i": (0, 7, 15), "VI": (-4, 8, 15), "V": (-5, 4, 14), "iv": (5, 8, 12), "II": (1, 8, 17)}
    # the 808 answers the kick and keeps going under the snare; overlaps slide
    lines = [[(0, 3, 0, 120), (3, 3, 0), (6, 2, 0), (8, 2, 0, 90), (10, 2, 0, 120), (12, 2.5, 12), (14, 2, 0),
              (16, 3, 0, 120), (19, 3, 0), (22, 2, 0), (24, 2, 0, 90), (26, 3, 0, 120), (29, 1.5, 12), (30, 2, 7)],
             [(0, 3, 0, 120), (3, 2, 0), (5, 1, 0), (6, 4, 0), (10, 3, 0, 120), (13, 3, -2), (16, 3, 0, 120), (19, 2, 0),
              (21, 1, 12), (22, 3, 0), (25, 1, 0), (26, 2, 0, 120), (28, 2.5, 7), (30, 2, 0)]]
    kicks = [("X..x......X...x.", "X..x......X..x.."), ("X.....x...X..x..", "X..x..x...X.....")]
    for sec in range(5):
        broken = sec == 2
        for p in range(4):
            b = sec * 8 + p * 2
            root, ch = [(5, "iv"), (5, "iv"), (1, "II"), (1, "II")][p] if broken else A[p]
            for st, n in box[ch]:
                s.add("box", struck(T + 48 + n, MUSIC_BOX, 0.5 + 0.3 * (st % 16 == 0)), b, st + rng.uniform(0, 0.1),
                      pan=rng.uniform(-0.3, 0.3))
                if sec:
                    s.note("piano", T + 24 + n, b, st, 6, 70 + 15 * (st % 16 == 0))
            for n in chord[ch]:
                s.note("pad", T + 24 + n, b, 0, 31.5, 80)
            if broken:
                s.line("bass", T + root, b, [(0, 12, 0), (12, 4, 0), (16, 8, 0), (24, 4.5, 12), (28, 4, 0)])
                s.kick(b, "X...........x...", kick)
                s.hits("snare", rim, b, "........X.......", 0.7)
                s.hits("snare", rim, b + 1, "........X..o..o.", 0.7)
                s.hits("hat", hat, b, "x...x...x...x...", 0.7, 0.2)
                s.hits("hat", hat, b + 1, "x...x...x.......", 0.7, 0.2)
                s.roll("hat", hat, b + 1, 12, 4, 6 if p % 2 else 9, 0.2, 0.7, pan=0.2)
                if p == 3:
                    s.roll("snare", snare, b + 1, 8, 8, 8, 0.15, 0.8)
                continue
            v = (p + sec) % 2
            s.line("bass", T + root, b, lines[v])
            for i in range(2):
                s.kick(b + i, kicks[v][i], kick)
                s.hits("snare", snare, b + i, "........X.......")
                s.hits("hat", hat, b + i, "x.o.x.o.x.o.x.o." if sec < 2 else "xoo.xoo.x.ooxoo.", pan=0.15)
            s.roll("hat", hat, b, 14, 2, 4, 0.3, 0.7, pan=0.35)
            s.roll("hat", hat, b + 1, (4, 10, 12, 4)[p], (2, 2, 4, 4)[p], (6, 3, 12, 6)[p], 0.8, 0.25, pan=-0.35)
            s.hits("hat", ohat, b + 1, "......x.........", 0.6, -0.2)
            if p == 3:
                s.roll("snare", snare, b + 1, 12, 4, 3 if sec % 2 else 6, 0.25, 0.7)
        if not broken:
            s.add("hat", crash(0.7), sec * 8, 0, 0.7, 0.2)
        if sec in (1, 3, 4):
            for st, ln, n in ((0, 30, 31), (32, 30, 32), (64, 46, 27), (112, 14, 23)):
                s.note("voice", T + n, sec * 8, st, ln, 90)
    box_ = warp(s, sweep(s.get("box"), 5200.0), 2.2, 3.1)
    piano = warp(s, fx(part(s, "piano", "Piano/PN - Emotional Upright"), HighpassFilter(150), LowpassFilter(3500)), 2.2, 3.1)
    pad = sweep(low_split(part(s, "pad", "Pad/PD - Dark Space"), 160), s.lfo(14, 600, 2200))
    voice = low_split(part(s, "voice", "Pad/PD - Ghost Voices"), 200)
    bass = line808(s, "bass", 6.0, 0.8)
    edge = low_split(part(s, "bass", "Bass/Reese/BA - Gnarly Reese", True, porta_time="50 ms"), 250)
    return s, {
        "drums": drum_mix(s, 0.35, 0.12, 1.0, 1.0, 0.32),
        "bass": (grit(bass, 0.9, 6.0) + edge * 0.22) * s.duck(6, 0.07),
        "keys": box_ * 0.3 + verb(box_, 0.9, 0.3) * 0.2 + piano * 0.3 + pad * 0.18,
        "lead": voice * 0.35 + verb(voice, 0.92, 0.4) * 0.2,
    }, 69.0


# ------------------------------------------------------------------ theater: screwed, on a triplet grid
def theater(rng):
    s = Song(64, 20, spb=3)
    T = 31  # G1
    kick = hit(("Kick/Vinyl 70s", 1.0), ("Kick/808 Thud", 0.5))
    snare = hit(("Snare/70s Funk MPC", 1.0, -1), ("Clap/808", 0.6), ("Snare/Hard Source", 0.5, -2))
    hat, ohat = hit(("Hihat/Closed Memphis", 1.0),), hit(("Hihat/Open 606", 1.0, -2, 0.5),)
    rim = hit(("Rim/Lofi Vinyl", 1.0),)
    i_, ii, vi, v_, dim = (0, (12, 19, 22, 27)), (1, (13, 20, 24, 29)), (-4, (15, 20, 24, 27)), (-5, (14, 18, 24, 26)), \
        (6, (12, 18, 21, 27))
    phrases = [[i_, i_, ii, i_], [i_, dim, vi, v_], [i_, i_, ii, i_], [ii, ii, i_, dim], [i_, dim, vi, v_]]
    kicks = ["X.x..x.x....", "X.x....xx..x", "X.x..x.X..x.", "X.x..x..x.x."]
    # long-short shuffle all the way through, like a walking bass that's been slowed down
    lines = [[(0, 2, 0, 122), (2, 1, 0), (3, 2, 0), (5, 1, 12), (6, 2, 0, 116), (8, 1, 0), (9, 2, 0), (11, 1, 7)],
             [(0, 2, 0, 122), (2, 1, 0), (3, 1, 7), (4, 1, 0), (5, 1, 0), (6, 2, 0, 116), (8, 1.4, 12), (9, 2, 0), (11, 1, -2)],
             [(0, 2, 0, 122), (2, 3, 0), (5, 1, 0), (6, 1, 12), (7, 1, 0, 116), (8, 1, 0), (9, 2, 7), (11, 1, 0)],
             [(0, 2, 0, 122), (2, 1, 0), (3, 2, 0), (5, 1, 12), (6, 1, 0), (7, 1, 7), (8, 1, 0), (9, 1, 3), (10, 1, 0), (11, 1, -2)]]
    bell = [[(0, 12), (2, 12), (3, 15), (5, 12), (8, 10)], [(0, 12), (2, 12), (3, 18), (5, 17), (8, 15), (11, 12)]]
    for p, phrase in enumerate(phrases):
        empty = p == 3
        for i, (root, vc) in enumerate(phrase):
            b = p * 4 + i
            for st, ln, v in ((0, 4.6, 95), (5, 6.2, 78)) if not empty else ((0, 11.5, 85),):
                for n in vc:
                    s.note("organ", T + 12 + n, b, st, ln, v)
            if empty:
                s.line("bass", T + root, b, [(0, 5, 0), (5, 1, 0), (6, 4, 0), (10, 2, 0)])
                s.hits("snare", rim, b, "...x.....x..", 0.8)
                s.hits("hat", ohat, b, "......x.....", 0.5)
                if i == 3:
                    s.roll("snare", snare, b, 9, 3, 9, 0.12, 0.7)
                continue
            s.line("bass", T + root, b, lines[i])
            s.kick(b, kicks[i], kick)
            s.hits("snare", snare, b, "...X.....X..")
            s.hits("hat", hat, b, "x.ox.ox.ox.o" if p % 2 == 0 else "xoox.oxoox.o", pan=0.2)
            if i % 2:
                s.roll("hat", hat, b, 7, 2, 8, 0.7, 0.2, pan=-0.3)
            if i == 3:
                s.roll("snare", snare, b, 10, 2, 4, 0.2, 0.6)
            s.hits("hat", ohat, b, "..........x." if i % 2 == 0 else "....x.......", 0.5, -0.25)
            if p in (1, 2, 4):
                for st, n in bell[i % 2]:
                    if not (p == 2 and i % 2 == 0 and st > 3):
                        s.note("bell", T + 24 + n, b, st, 0.9, 96)
    org = warp(s, fx(part(s, "organ", "Organ/OR - Leslie Organ"), HighpassFilter(150), LowpassFilter(2600)), 7.0, 4.7, 0.08)
    bell_ = warp(s, low_split(part(s, "bell", "Lead/LD - Super Phonk"), 200), 4.0, 4.7)
    cr = fx(crackle(s, rng), HighpassFilter(900), LowpassFilter(7000))
    bass = line808(s, "bass", 9.0, 1.1)
    edge = low_split(part(s, "bass", "Bass/Hard/BA - Neurotic", True), 250)
    return s, {
        "drums": drum_mix(s, 0.5, 0.16, 1.0, 1.0, 0.3),
        "bass": (grit(bass, 1.3, 10.0, 2600.0) + fx(edge, LowpassFilter(2500)) * 0.2) * s.duck(6, 0.1),
        "keys": org * 0.5 + verb(org, 0.75, 0.6, 200, 3500) * 0.15 + cr * 0.12,
        "lead": bell_ * 0.4 + verb(bell_, 0.85, 0.5, 300, 4000) * 0.15,
    }, 64.0


# ------------------------------------------------------------------ cellar: rage, the boss
def cellar(rng):
    s = Song(152, 48)
    T = 28  # E1
    kick = hit(("Kick/Distorted", 1.0, 0, 0.15), ("Kick/Punch", 0.8, 0, 0.14))
    snare = hit(("Snare/Heavy", 1.0), ("Snare/Strong", 0.7), ("Clap/Super Layer", 0.5))
    hat, ohat = hit(("Hihat/Closed Sharp", 1.0),), hit(("Hihat/Open Drill", 1.0, 0, 0.35),)
    crash, tom = hit(("Cymbal/=Crash Heavy Rock", 1.0, 0, 2.5),), drum_skin(82, 0.22)
    riff = {"A": [(0, 2, 0), (3, 2, 0), (6, 4, 1), (12, 2, 0), (14, 2, -2), (16, 2, 0), (19, 2, 0), (22, 5, 6), (28, 4, 5)],
            "A2": [(0, 2, 0), (3, 2, 0), (6, 4, 1), (12, 2, 0), (14, 2, -2), (16, 6, 3), (22, 3, 1), (26, 6, 0)],
            "D": [(0, 5, 0), (6, 4, 8), (12, 4, 7), (16, 5, 1), (22, 4, 8), (28, 4, 6)]}
    # gallop: 8th and two 16ths, following the riff's roots
    roots = {"A": (0, 0, 0, 1, 1, 0, 0, -2, 0, 0, 0, 6, 6, 6, 5, 5), "A2": (0, 0, 0, 1, 1, 1, 0, -2, 3, 3, 3, 1, 1, 0, 0, 0),
             "D": (0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1)}
    kicks = {"A": ("X.x...X.....x.x.", "X.x...X.....X..x"), "A2": ("X..x..X.......x.", "X.x...X...x...x."),
             "D": ("X.....X.....X...", "X.....X.....X.x.")}
    form = ["A", "B", "C", "D", "A", "B"]
    for q, name in enumerate(form):
        for p in range(4):
            b = q * 8 + p * 2
            key = "D" if name == "D" else ("A2" if p % 2 else "A")
            stop = p == 3  # the last bar of every eight drops out
            cut = 24 if stop else 99
            if name == "C":  # one bass note hammered in 8ths, then 16ths, the snare building over it
                n0, every = (0, 1, 0, 6)[p], 2 if p < 2 else 1
                for st in range(0, 32 if not stop else 28, every):
                    s.note("bass", T + n0 + (12 if st % 8 == 6 else 0), b, st, every * 0.85, 118 if st % 4 == 0 else 92)
                s.kick(b, "X.......X.......", kick)
                s.kick(b + 1, "X.......X......." if not stop else "X...X...X.......", kick)
                s.hits("perc", tom, b, "......x...x.....")
                n = (4, 4, 8, 16)[p]
                for i in range(2):
                    end = stop and i
                    s.roll("snare", snare, b + i, 0, 12 if end else 16, 12 if end else n, 0.12 + 0.12 * p, 0.2 + 0.18 * p)
                s.note("riff", T + 24 + n0, b, 0, 28, 80)
                continue
            for st, ln, n in riff[key]:
                if st < cut:
                    s.note("riff", T + 24 + n, b, st, ln * 0.9, 112)
                    if name == "B":
                        s.note("riff", T + 36 + n, b, st, ln * 0.5, 84)
            for k, n in enumerate(roots[key]):
                st = k * 2
                if st >= cut:
                    break
                if name == "D":
                    s.note("bass", T + n + (12 if k % 8 == 7 else 0), b, st, 1.7, 122 if k % 4 == 0 else 100)
                elif k % 2 == 0:
                    s.note("bass", T + n, b, st, 1.7, 122)
                else:
                    s.note("bass", T + n, b, st, 0.85, 96)
                    s.note("bass", T + n + (12 if k % 8 == 7 else 0), b, st + 1, 0.85, 108)
            for i in range(2):
                half = stop and i == 1
                s.kick(b + i, kicks[key][i][:8] if half else kicks[key][i], kick)
                s.hits("snare", snare, b + i, "........X.......")
                h = {"A": "x.x.x.x.x.x.x.x.", "B": "xoxoxoxoxoxoxoxo", "D": "x..x..x.x..x..x."}[name]
                s.hits("hat", hat, b + i, h[:8] if half else h, pan=0.15)
                if not half:
                    s.hits("hat", ohat, b + i, "..............x." if i else "......x.........", 0.6, -0.2)
            if not stop:
                s.roll("hat", hat, b + 1, 10, 2, (4, 6, 3)[p], 0.8, 0.3, pan=-0.3)
            else:
                s.roll("snare", snare, b + 1, 12, 4, 8 if q % 2 else 4, 0.3, 0.95)
        if name != "C":
            s.add("hat", crash(0.9), q * 8, 0, 0.9, -0.15)
        if name in ("B", "D"):
            for st, ln, n, fall in ((0, 40, 0, 0), (48, 14, 1, 0), (64, 44, 6, 1), (112, 10, 5, 5)):
                s.add("horn", horn(T + 24 + n, ln * s.step, fall), q * 8, st)
                s.add("horn", horn(T + 31 + n, ln * s.step, fall), q * 8, st, 0.5, 0.25)
        elif name == "A" and q:
            s.add("horn", horn(T + 24, 28 * s.step, 2), q * 8 + 6, 0)
    riff_ = low_split(part(s, "riff", "Lead/LD - Sawblade Rush"), 140)
    hrn = fx(s.get("horn"), HighpassFilter(150))
    bass = low_split(part(s, "bass", "Bass/Hard/BA - Neurotic", True))
    d = s.duck(6, 0.06)
    return s, {
        "drums": drum_mix(s, 0.3, 0.1, 1.0, 1.0, 0.32, 1.0, drv=1.6),
        "bass": (grit(bass, 0.7, 6.0, 4500.0) * 0.65 + sub(s, "bass", 0.7)) * d,
        "keys": riff_ * 0.45 * s.duck(4, 0.1) + verb(riff_, 0.6, 0.5, 300, 5000) * 0.08,
        "lead": hrn * 0.35 + verb(hrn, 0.85, 0.4, 250, 4500) * 0.15,
    }, 76.0


# ------------------------------------------------------------------ woods: half-time drum and bass
def woods(rng):
    s = Song(170, 48)
    T = 33  # A1
    kick = hit(("Kick/Punch", 1.0, 0, 0.17), ("Kick/Jungle SP 2", 0.6, 0, 0.15))
    snare = hit(("Snare/Impact 1", 1.0), ("Snare/Acoustic", 0.8), ("Snare/Room", 0.4))
    ghost = hit(("Snare/Stick Hit Soft Dry Session", 1.0),)
    hat, rim = hit(("Hihat/Closed Stick Tip Hard 1", 1.0),), hit(("Rim/Sidestick Punch", 1.0),)
    ohat, crash = hit(("Hihat/Open Stick Tip Soft 1", 1.0, 0, 0.5),), hit(("Cymbal/=Crash Dry Session Hard 2", 1.0, 0, 3.0),)
    prog = [(0, (24, 27, 31, 38)), (-4, (24, 27, 32, 34)), (5, (24, 29, 32, 39)), (-5, (22, 26, 31, 34))]
    breaks = [("X.....x...x.....", "...-..o....o.-..", "x.o.o.x...o.o.x."), ("X.x.......X..x..", ".o....-..-..o..-", "o.x...o.x...o.x."),
              ("X.....x...x..x..", "..-..o...o.-..o.", "x.o.o...x.o.o.x."), ("X..x..x.....x...", "......o..-o.o.oo", "o.x.o.x...x.o...")]
    # two bars: 8ths that lean on the off beats, with a hole for the snare to land in
    lines = [[(0, 2, 0, 122), (2, 1, 0), (3, 2, 0), (6, 2, 12, 112), (10, 2, 0, 118), (12, 1, 0), (13, 2, 0), (15, 1, 7),
              (16, 2, 0, 122), (18, 1, 0), (19, 2, 0), (22, 1, 12), (23, 1, 0), (26, 2, 0, 118), (28, 2, 7), (30, 2, -2)],
             [(0, 3, 0, 122), (3, 3, 0), (6, 1, 0), (7, 1, 12), (10, 1, 0, 118), (11, 1, 0), (12, 2, 12), (14, 2, 0),
              (17, 1, 0), (18, 2, 0, 122), (20, 2, 7), (22, 2, 0), (26, 1, 0), (27, 1, 0), (28, 1, 12), (29, 1, 0), (30, 2, -2)]]
    for c in range(12):
        b = c * 4
        root, vc = prog[c % 4]
        how = "sparse" if c < 2 else "clear" if c in (6, 7) else "full"
        for n in vc:
            s.note("pad", T + n, b, 0, 63, 85)
        for st, n in ([(6, vc[2]), (30, vc[3]), (44, vc[1])], [(0, vc[3]), (22, vc[2])], [(12, vc[1] + 12), (38, vc[2])])[c % 3]:
            s.note("piano", T + 12 + n, b, st, 12, 74)
        if how == "clear":
            s.line("bass", T + root, b, [(0, 10, 0), (10, 4, 0), (16, 14, 0), (32, 10, 0), (42, 4, 0), (48, 8, 0), (56, 8, 7)], 96)
        else:
            s.line("bass", T + root, b, lines[c % 2])
            s.line("bass", T + root, b + 2, lines[(c + 1) % 2])
        for i in range(4):
            k, g, h = breaks[(i + c) % 4 if c % 2 else i]
            if how == "clear":
                s.kick(b + i, "X..............." if i % 2 == 0 else "..........x.....", kick)
                s.hits("snare", rim, b + i, "........X.......")
                s.hits("hat", hat, b + i, "o.-.o.-.x.-.o.-.", 0.7, 0.3)
                continue
            s.kick(b + i, k, kick)
            s.hits("snare", snare, b + i, "........X.......")
            s.hits("hat", hat, b + i, h, 0.9, 0.25)
            if how == "full":
                s.hits("snare", ghost, b + i, g, 0.5, 0.15)
                s.hits("hat", ohat, b + i, "......x.......o." if i % 2 else "..............x.", 0.6, -0.3)
        if c in (1, 5, 7, 11):
            s.roll("snare", ghost if how != "clear" else snare, b + 3, 10, 6, 9, 0.25, 0.9)
        if c in (0, 2, 4, 8, 10):
            s.add("hat", crash(0.7), b, 0, 0.7, -0.2)
        if c in (4, 6, 8, 10):
            for st, ln, n in ((0, 40, 31), (48, 26, 34), (80, 40, 29)):
                s.add("call", flute(T + n, ln * s.step, 0.8, 0.6, 1.0), b, st, pan=-0.15)
    pad = sweep(low_split(part(s, "pad", "Pad/PD - Interstellar"), 180), s.lfo(17, 800, 3500))
    piano = fx(part(s, "piano", "Piano/PN - Piano Space"), HighpassFilter(150))
    piano = piano + fx(piano, Delay(s.beat * 1.5, 0.4, 1.0), LowpassFilter(3000)) * 0.35
    call = fx(s.get("call"), HighpassFilter(200), LowpassFilter(3000))
    bass = low_split(part(s, "bass", "Bass/Hard/BA - Amazing DNB Bass", True))
    return s, {
        "drums": drum_mix(s, 0.5, 0.15, 1.0, 1.0, 0.32),
        "bass": (fx(bass, LowpassFilter(5000)) * 0.55 + sub(s, "bass", 0.75)) * s.duck(7, 0.08),
        "keys": pad * 0.4 * s.duck(3, 0.25) + piano * 0.35 + verb(piano, 0.9, 0.3) * 0.12,
        "lead": call * 0.2 + verb(call, 0.95, 0.35) * 0.3,
    }, 85.0


# ------------------------------------------------------------------ jungle: drill
def jungle(rng):
    s = Song(144, 40)
    T = 30  # F#1
    kick = hit(("Kick/Tight Gen Purpose", 1.0), ("Kick/Short and Solid 2", 0.6))
    snare = hit(("Snare/Strong", 1.0), ("Snare/Short And Solid", 0.8), ("Clap/Tight", 0.5))
    hat, rim = hit(("Hihat/Closed Short and Solid", 1.0),), hit(("Rim/Clean Thin Res", 1.0),)
    ohat, crash = hit(("Hihat/Open Drill", 1.0, 0, 0.3),), hit(("Cymbal/=Crash Gen Purpose 2", 1.0, 0, 2.5),)
    lo, mid, hi = hit(("Bongo/Low Open Hard", 1.0, -5),), hit(("Bongo/Low Open Soft", 1.0),), hit(("Bongo/High Open Hard", 1.0),)
    hats = ("x..x..x.x..x..x.", "x..x..x.x..x..x.")
    # two-bar cells: (root, 808 line, kicks). an overlap into a far note is the drill slide
    cells = {"i": (0, [(0, 3, 0, 120), (3, 3, 0), (6, 2, 0), (8, 2, 0, 92), (11, 2.6, 0, 120), (13, 3, 12), (16, 1, 0), (17, 3, 0, 120),
                       (20, 2, 0), (22, 3, 3), (25, 2, 0), (27, 3.6, 0, 120), (30, 2, 12)],
                   ("X..x.......X....", ".X...x.....x..x.")),
             "i2": (0, [(0, 3, 0, 120), (3, 2, 0), (5, 1, 12), (6, 4, 0), (10, 3, -2, 120), (13, 3, -2), (16, 3, 0, 120), (19, 3, 0),
                        (22, 2.6, 12), (24, 3, 0), (27, 3.6, 10, 120), (30, 2, 0)],
                    ("X..x......X.....", "X..x..X....x....")),
             "VI": (8, [(0, 3, 0, 120), (3, 3, 0), (6, 3, 0), (9, 2, 0), (11, 2.6, 0, 120), (13, 4, -12), (17, 3, -12, 120), (20, 2, -12),
                        (22, 3, 0), (25, 2, 0), (27, 3.6, -1, 120), (30, 2, -8)],
                    ("X..x..x....x....", ".X....X....x....")),
             "v": (7, [(0, 3, 0, 120), (3, 3, 0), (6, 2, 0), (8, 3, 0), (11, 2.6, 0, 120), (13, 4, 3), (17, 3, -7, 120), (20, 2, -7),
                       (22, 3, -7), (25, 2, 0), (27, 3.6, -2, 120), (30, 2, -7)],
                   ("X..x.......X....", ".X...x.....x...."))}
    mar = {"i": [(0, 12), (3, 19), (6, 15), (11, 12), (14, 10), (19, 12), (22, 15)], "i2": [(0, 12), (3, 19), (6, 22), (11, 19), (17, 17), (22, 15), (27, 10)],
           "VI": [(0, 8), (3, 15), (6, 20), (11, 15), (19, 12), (22, 8)], "v": [(0, 7), (3, 14), (6, 17), (11, 14), (17, 10), (22, 7)]}
    form = [("drums", ["i", "i2", "i", "i2"]), ("A", ["i", "i2", "VI", "v"]), ("A", ["i", "i2", "VI", "v"]),
            ("thin", ["i2", "i2", "VI", "VI"]), ("A", ["i", "VI", "v", "i2"])]
    for q, (name, row) in enumerate(form):
        for p, key in enumerate(row):
            b = q * 8 + p * 2
            root, line, ks = cells[key]
            s.hits("perc", lo, b, "x.....o...x.....", 0.7, -0.2)
            s.hits("perc", mid, b, "...o.......o..x.", 0.7, 0.35)
            s.hits("perc", lo, b + 1, "x.......o.......", 0.7, -0.2)
            s.hits("perc", mid, b + 1, "...o..x....o.o..", 0.7, 0.35)
            s.hits("perc", hi, b + 1, ".....-....o.-.x-" if p % 2 else "..............o.", 0.6, 0.5)
            if name == "thin":
                s.line("bass", T + root, b, [(0, 11, 0), (11, 3.4, 0), (14, 8, 12 if root < 5 else -12), (22, 5, 0), (27, 5, 0)])
                s.hits("snare", rim, b, "........x.......", 0.8)
                s.hits("snare", rim, b + 1, "............x.o.", 0.8)
                if p == 3:
                    s.roll("snare", snare, b + 1, 8, 8, 12, 0.15, 0.8)
            else:
                s.line("bass", T + root, b, line)
                for i in range(2):
                    s.kick(b + i, ks[i], kick)
                    s.hits("hat", hat, b + i, hats[i], pan=0.2)
                s.hits("snare", snare, b, "........X.......")
                s.hits("snare", snare, b + 1, "............X..." if p % 2 == 0 else "..........o...X.")
                s.hits("hat", ohat, b + 1, "......x.........", 0.5, -0.25)
                s.roll("hat", hat, b + (p % 2), 12, 2, 3, 0.7, 0.3, pan=-0.35)
                if p == 3:
                    s.roll("hat", hat, b + 1, 4, 4, 9, 0.3, 0.7, pan=-0.35)
                    s.roll("perc", mid, b + 1, 8, 4, 3, 0.5, 0.9, 0.8, 0.2)
            if name != "thin" or p % 2 == 0:
                for st, n in mar[key]:
                    if name != "drums" or st <= 8:
                        s.note("mallet", T + 24 + n, b, st, 2.5, 100 if st % 8 == 0 else 78)
            for n in (24, 31):
                s.note("pad", T + n + root % 12, b, 0, 31.5, 80)
        if name == "A":
            s.add("hat", crash(0.7), q * 8, 0, 0.7, -0.2)
        if q in (2, 3, 4):
            for st, ln, n in ((4, 18, 31), (24, 8, 34), (32, 26, 29), (72, 20, 27), (96, 24, 24)):
                s.add("pipe", flute(T + n, ln * s.step, 0.9, 1.0, 2.0), q * 8, st, pan=0.2)
    m = fx(part(s, "mallet", "Mallet/MAL - Hybrid Balafon"), HighpassFilter(150))
    echo = fx(m, Delay(s.step * 3, 0.35, 1.0), HighpassFilter(300), LowpassFilter(2500))
    pad = sweep(low_split(part(s, "pad", "Pad/PD - Analog Soundtrack"), 150), s.lfo(11, 450, 1600))
    pipe = fx(s.get("pipe"), HighpassFilter(250), LowpassFilter(3800))
    bass = line808(s, "bass", 6.0, 1.0, 0.09)
    edge = low_split(part(s, "bass", "Bass/Reese/BA - Gnarly Reese", True, porta_time="70 ms"), 250)
    return s, {
        "drums": drum_mix(s, 0.35, 0.12, 1.0, 1.0, 0.32, 0.5),
        "bass": (grit(bass, 1.1, 7.0, 3000.0) + edge * 0.2) * s.duck(6, 0.07),
        "keys": m * 0.5 + echo * 0.12 + verb(m, 0.7, 0.4) * 0.08 + pad * 0.18,
        "lead": pipe * 0.24 + fx(pipe, Delay(s.step * 6, 0.3, 1.0)) * 0.07 + verb(pipe, 0.88, 0.4) * 0.22,
    }, 72.0


TRACKS = {"liquid_dnb": liquid, "house": house, "theater": theater, "cellar": cellar, "woods": woods, "jungle": jungle}
# what each stem should measure on its own (LUFS), before the whole thing is brought up to LOUD
BALANCE = {"liquid_dnb": {"drums": -14.0, "bass": -14.5, "keys": -19.0, "lead": -23.0},
           "house":    {"drums": -14.5, "bass": -14.0, "keys": -20.0, "lead": -23.0},
           "theater":  {"drums": -14.5, "bass": -14.0, "keys": -19.5, "lead": -22.0},
           "cellar":   {"drums": -14.0, "bass": -13.5, "keys": -18.5, "lead": -21.5},
           "woods":    {"drums": -14.5, "bass": -14.0, "keys": -19.5, "lead": -23.0},
           "jungle":   {"drums": -14.5, "bass": -14.0, "keys": -19.5, "lead": -22.5}}
LOUD = -12.2
EQ = (HighpassFilter(28), PeakFilter(350, -2.0, 0.8), PeakFilter(3000, 1.5, 0.6), HighShelfFilter(9000, 1.5))


def render(name, to_game=False, prefix="trap_"):
    S._rng = np.random.default_rng(sum(map(ord, name)))
    song, stems, felt = TRACKS[name](np.random.default_rng(len(name) * 101))
    meter = pyln.Meter(SR)
    bal = BALANCE[name]
    stems = {k: fx(stems[k], *EQ) for k in STEMS}
    stems = {k: v * 10 ** ((bal[k] - meter.integrated_loudness(v.T)) / 20) for k, v in stems.items()}
    g = 10 ** ((LOUD - meter.integrated_loudness(sum(stems.values()).T)) / 20)
    # each stem is clipped on its own (they're summed live), low enough that all four together fit
    ceil = {"drums": 0.62, "bass": 0.5, "keys": 0.4, "lead": 0.35}
    stems = {k: S.knee_clip(v * g / ceil[k], 0.6) * ceil[k] for k, v in stems.items()}
    full = sum(stems.values())
    peak = np.abs(full).max()
    if peak > 1.1:  # the game plays them at 0.85 or less, and the bus at -3 dB
        stems = {k: v * 1.1 / peak for k, v in stems.items()}
        full = sum(stems.values())
    out = HERE / "out"
    game = HERE.parents[1] / "music" if to_game else out
    (out / "listen").mkdir(parents=True, exist_ok=True)
    (out / ".gdignore").touch()  # Godot was importing every wav in here
    for k, v in list(stems.items()) + [("full", full * 0.85)]:
        wav = out / f"{prefix}{name}_{k}.wav"
        sf.write(wav, v.T.astype(np.float32), SR, subtype="PCM_16")
        if k != "full":
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "6",
                            str(game / f"{prefix}{name}_{k}.ogg")], check=True)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(out / f"{prefix}{name}_full.wav"), "-b:a", "320k",
                    str(out / "listen" / f"{name}.mp3")], check=True)
    (game / f"{prefix}{name}.json").write_text(json.dumps({"bpm": felt, "bars": song.bars, "stems": list(STEMS)}))
    # the jump over the seam against the jumps at the other bar lines (a kick lands on those too)
    lines = [secs(b * song.spbar * song.step) for b in range(1, song.bars)]
    worst = max((np.abs(v[:, 0] - v[:, -1]).max() / max(np.abs(v[:, i + d] - v[:, i + d - 1]).max()
                 for i in lines for d in (-1, 0, 1)), k) for k, v in stems.items())
    # (or no bigger than the steps inside an ordinary wave: in a ducked bass the bar lines are nearly silent)
    small = all(np.abs(v[:, 0] - v[:, -1]).max() <= np.percentile(np.abs(np.diff(v)), 90) for v in stems.values())
    return f"[{'Pass' if worst[0] <= 1.3 or small else 'Fail'}] {prefix}{name}: {song.n / SR:.1f}s, " \
           f"{meter.integrated_loudness(full.T):.1f} LUFS all-in, peak {np.abs(full).max():.2f}, " \
           f"seam {worst[0]:.2f}x the biggest bar line ({worst[1]})"


if __name__ == "__main__":
    names = [a for a in sys.argv[1:] if not a.startswith("-")] or list(TRACKS)
    with ProcessPoolExecutor(min(4, len(names))) as ex:
        for line in ex.map(render, names, ["--game" in sys.argv] * len(names)):
            print(line, flush=True)
    if "--game" in sys.argv:
        drive.reimport()
