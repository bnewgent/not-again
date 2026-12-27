"""The game's own drive_* songs, played by Serum 2 and real drums instead of the synths in synth.py.

drive.py composes them as before; its instruments are swapped for recorders, so every note, hit and pushed
chord is the original's. Nothing in ../../music is touched.

Usage: python drive_vst.py [basement house theater_a theater_b cellar woods jungle_a jungle_b]
  -> out/game_<floor>_*.wav and out/listen/game_<floor>.mp3
"""
import sys
from concurrent.futures import ProcessPoolExecutor

import drive
import trap
from loop import *

GAME = Path(__file__).resolve().parents[2] / "music"


class Recorder:
    """Stands in for synth.py inside drive.compose: every sound is (instrument, midi, seconds, velocity)."""
    secs = staticmethod(secs)
    kick = staticmethod(lambda v=1.0, *a: ("kick", 0, 0, v))
    snare = staticmethod(lambda v=1.0, *a: ("snare", 0, 0, v))
    clap = staticmethod(lambda v=1.0, *a: ("clap", 0, 0, v))
    hat = staticmethod(lambda v=1.0, open_=False: ("ohat" if open_ else "hat", 0, 0, v))
    crash = staticmethod(lambda v=1.0, *a: ("crash", 0, 0, v))
    juno_pad = staticmethod(lambda m, dur, **k: ("pad", m, dur, 0.7))
    sub_note = staticmethod(lambda m, dur, v=1.0: ("sub", m, dur, v))
    bass_note = staticmethod(lambda m, dur, v=1.0, *a: ("bass", m, dur, v))
    mute_pluck = staticmethod(lambda m, dur, v=1.0: ("pluck", m, dur, v))
    shadow_lead = staticmethod(lambda m, dur, v=1.0: ("lead", m, dur, v))


def perform(seed, tonic, bpm, kit):
    """Compose drive_s<seed>'s loop and collect it: drums straight onto buses, notes for part().
    The number in a track's name is its seed, except drive_s7, which was made with 23."""
    s = Song(bpm, 32)
    events = []

    class Bus:
        def __init__(self, n):
            pass

        def add(self, what, start, gain=1.0, pan=0.0):
            events.append((what, start, pan))
    keep = drive.S, drive.Bus, drive.TONIC
    drive.S, drive.Bus, drive.TONIC = Recorder, Bus, tonic
    try:
        hook = drive.setup(seed, None)
        drive.compose(drive.loop_plan()[:1], bpm, hook)
    finally:
        drive.S, drive.Bus, drive.TONIC = keep
    for (what, m, dur, v), start, pan in events:
        if what in kit:
            s.add({"clap": "snare", "ohat": "hat", "crash": "hat"}.get(what, what),
                  kit[what](v * s.rng.uniform(0.92, 1.04)), 0, start / SR / s.step, pan=pan)
            if what == "kick":
                s.kicks.append(start)
        else:
            s.notes.setdefault(what, []).append((start / SR, start / SR + dur, m, int(np.clip(v * 115, 1, 127))))
    return s


def game_song(seed, tonic, bpm, kit, bass, pad, pluck, lead, drive_=4.0, dirt=0.5, top=4500.0, room=0.35, pad_hi=3500.0, perc=()):
    s = perform(seed, tonic, bpm, {k: hit(*v) for k, v in kit.items()})
    for layers, bars, gain, pan in perc:
        fn = hit(*layers)
        for b in range(s.bars):
            s.hits("perc", fn, b, bars[b % len(bars)], gain, pan)
    pump, pump_b = s.duck(9, 0.75 * s.beat), s.duck(14, 0.38 * s.beat)
    b = low_split(part(s, "bass", bass, True), 90)
    b = fx(grit(b, dirt, drive_, top), LowpassFilter(top * 1.6))
    p = sweep(low_split(part(s, "pad", pad), 200), s.lfo(19, pad_hi * 0.35, pad_hi))
    a = fx(part(s, "pluck", pluck), HighpassFilter(120), Delay(s.beat * 0.75, 0.2, 0.15))
    ld = low_split(part(s, "lead", lead), 160)
    ld = fx(ld, LowpassFilter(5000))
    return s, {
        "drums": drum_mix(s, room, 0.14, 1.0, 0.85, 0.34, drv=1.35),
        "bass": (b * 0.75 + sub(s, "sub", 0.6)) * pump_b,
        "keys": p * 0.4 * pump + a * 0.45 * s.duck(5, 0.3 * s.beat) + verb(p * 0.3 + a * 0.4, 0.8, 0.5) * 0.14 * pump,
        "lead": ld * 0.4 * s.duck(4, 0.4 * s.beat) + fx(ld, Delay(s.beat * 0.75, 0.4, 1.0)) * 0.1 + verb(ld, 0.9, 0.4) * 0.16,
    }, bpm


def crash(n):
    return [(f"Cymbal/=Crash {n}", 1.0, 0, 2.5)]


SONGS = {
    "game_basement": (1, 40, 122.0, dict(
        kit=dict(kick=[("Kick/909 1", 1.0, 0, 0.3), ("Kick/Punch", 0.5, 0, 0.12)], snare=[("Snare/Crispy", 1.0, 3)],
                 clap=[("Clap/909", 0.7)], hat=[("Hihat/Closed 909", 1.0)], ohat=[("Hihat/Open 909", 1.0, 0, 0.22)],
                 crash=crash("909")),
        bass="Bass/Retro Analog/BA - Neon Drive", pad="Pad/PD - Analog Soundtrack", pluck="Pluck/PL - Dark Room",
        lead="Lead/LD - Analog Glow")),
    "game_house": (6, 37, 96.0, dict(
        kit=dict(kick=[("Kick/LD", 1.0, 0, 0.3), ("Kick/Solid", 0.5, 0, 0.15)], snare=[("Snare/Bluesbreak 1", 1.0, 2)],
                 clap=[("Clap/Vinyl", 0.6)], hat=[("Hihat/Closed LD", 1.0)], ohat=[("Hihat/Open LD", 1.0, 0, 0.25)],
                 crash=crash("LD")),
        bass="Bass/Retro Analog/BA - Neon Drive", pad="Pad/PD - Dark Space", pluck="Pluck/PL - Membrane Harp",
        lead="Lead/LD - Lush and Vintage", drive_=3.0, dirt=0.35, top=2600.0, room=0.5, pad_hi=2600.0)),
    "game_theater_a": (3, 41, 126.0, dict(   # dark and heavy
        kit=dict(kick=[("Kick/Heavy", 1.0, 0, 0.25), ("Kick/909 Click Layer", 0.4)], snare=[("Snare/Heavy Future 1", 1.0, 4)],
                 clap=[("Clap/Vintage 5", 0.6)], hat=[("Hihat/Closed 707", 1.0)], ohat=[("Hihat/Open 707", 1.0, 0, 0.2)],
                 crash=crash("707")),
        bass="Bass/Retro Analog/BA - Neon Drive", pad="Pad/PD - Vocaloid", pluck="Pluck/PL - Imperfect Memories",
        lead="Lead/LD - Drift Pluck", drive_=6.0, dirt=0.65, top=3800.0, room=0.45)),
    "game_theater_b": (3, 41, 126.0, dict(   # dusty, sampled kit under a wide reese
        kit=dict(kick=[("Kick/Vinyl DLA 1", 1.0, 0, 0.25), ("Kick/Punch", 0.6, 0, 0.14)],
                 snare=[("Snare/90s MPC 1", 1.0, 4), ("Snare/Vinyl DLJ 1", 0.5, 2)], clap=[("Clap/Vinyl SP", 0.5)],
                 hat=[("Hihat/Closed Vinyl SP 1", 1.0)], ohat=[("Hihat/Open Vinyl SP 1", 1.0, 0, 0.22)], crash=crash("Real SP 1")),
        bass="Bass/Retro Analog/BA - Neon Drive", pad="Pad/PD - Midnight", pluck="Pluck/PL - Moon Sailor",
        lead="Lead/LD - EDM Adagio", drive_=3.0, dirt=0.25, top=6000.0, pad_hi=2800.0)),
    "game_cellar": (4, 39, 132.0, dict(
        kit=dict(kick=[("Kick/Distorted", 1.0, 0, 0.15), ("Kick/909 2", 0.9, 0, 0.25)],
                 snare=[("Snare/909 Hard 1", 1.0, 4), ("Snare/Strong", 0.6, 2)], clap=[("Clap/Crunch", 0.6)],
                 hat=[("Hihat/Closed Sharp", 1.0)], ohat=[("Hihat/Open Noise Metal", 1.0, 0, 0.2)], crash=crash("Heavy Rock")),
        bass="Bass/Retro Analog/BA - Neon Drive", pad="Pad/PD - Replicant", pluck="Pluck/PL - Resonant Pluck",
        lead="Lead/LD - Iridium", drive_=9.0, dirt=1.0, top=5500.0, room=0.25)),
    "game_woods": (5, 36, 100.0, dict(
        kit=dict(kick=[("Kick/Solid", 1.0, 0, 0.25), ("Kick/Felt Hard Dry Session", 0.5)],
                 snare=[("Snare/Stick Hit Hard British Vintage", 1.0, 4), ("Snare/Acoustic", 0.5, 4)], clap=[("Clap/Finger", 0.3)],
                 hat=[("Hihat/Closed Stick Tip Hard 1", 1.0)], ohat=[("Hihat/Open Stick Tip Soft 1", 1.0, 0, 0.3)],
                 crash=crash("Dry Session Hard 1")),
        bass="Bass/Retro Analog/BA - Lately Bass 2025", pad="Pad/PD - Interstellar", pluck="Pluck/PL - Plucked Bottle",
        lead="Lead/LD - Analog Crispy Cotton", dirt=0.3, room=0.6)),
    "game_jungle_a": (23, 38, 104.0, dict(   # congas and a live kit
        kit=dict(kick=[("Kick/Solid Jazz", 0.6, 0, 0.2), ("Kick/Solid", 1.0, 0, 0.22)],
                 snare=[("Snare/Acoustic", 1.0, 5), ("Snare/Crispy", 0.6, 4)], clap=[("Rim/Sidestick Punch", 0.6)],
                 hat=[("Shaker/Egg", 0.9)], ohat=[("Hihat/Open Stick Tip Soft 2", 1.0, 0, 0.22)], crash=crash("Dry Session Hard 2")),
        perc=[([("Conga/Open Hard", 1.0)], ("...x..x....x..o.", "...x..x...x.o.x."), 0.8, 0.3),
              ([("Conga/Low Ring 1", 1.0)], ("x.......o.......", "x.......o..o...."), 0.8, -0.3)],
        bass="Bass/Synth/BA - Goa Pepper", pad="Pad/PD - Violins + Flute Grains", pluck="Mallet/MAL - Tropical Wood",
        lead="Lead/LD - Lush and Vintage", room=0.45)),
    "game_jungle_b": (23, 38, 104.0, dict(   # 90s jungle samplers
        kit=dict(kick=[("Kick/Jungle SP 1", 1.0), ("Kick/Punch", 0.7, 0, 0.14)],
                 snare=[("Snare/Jungle 2 SP1200R", 1.0), ("Snare/90s MPC 2", 0.8, 5)], clap=[("Wood/Block High", 0.35)],
                 hat=[("Hihat/Closed Vinyl SP 3", 1.0)], ohat=[("Hihat/Open SP", 1.0, 0, 0.22)], crash=crash("Real SP 2")),
        perc=[([("Bongo/High Open Hard", 1.0)], ("..o..x....o..x..", "..o..x..o.x..o.x"), 0.6, 0.35),
              ([("Bongo/Low Open Hard", 1.0)], ("o......x.......x", "o......x...x...."), 0.7, -0.35)],
        bass="Bass/Synth/BA - Goa Pepper", pad="Pad/PD - Liminal Autumn ", pluck="Mallet/MAL - Hybrid Balafon",
        lead="Lead/LD - Synth Lead", pad_hi=2800.0)),
}


def levels(seed):
    """The original's own balance between stems, with the bass a little further forward."""
    out = {}
    for k in trap.STEMS:
        x, sr = sf.read(GAME / f"drive_s{seed}_{k}.ogg")
        out[k] = pyln_meter(sr).integrated_loudness(x) + (1.5 if k == "bass" else 0.0)
    return out


def pyln_meter(sr):
    return trap.pyln.Meter(sr)


def render(name):
    seed, tonic, bpm, how = SONGS[name]
    trap.TRACKS[name] = lambda rng: game_song(seed, tonic, bpm, **how)
    trap.BALANCE[name] = levels(7 if "jungle" in name else seed)
    return trap.render(name, prefix="")


if __name__ == "__main__":
    names = [f"game_{a}" for a in sys.argv[1:]] or list(SONGS)
    with ProcessPoolExecutor(min(4, len(names))) as ex:
        for line in ex.map(render, names):
            print(line, flush=True)
