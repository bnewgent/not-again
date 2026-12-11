"""Loudness of each music state, as scripts/music.gd mixes it (stem levels and its lowpass).

Usage: python states.py [track ...]      default: every drive_s*.json in ../../music
Prints integrated LUFS per state and the jump from exploring to fighting. Keep that jump small:
intensity should come from brightness and the drums, not from the whole track getting louder.
"""
import json
import sys
from pathlib import Path

import numpy as np
import pyloudnorm as pyln
import soundfile as sf
from pedalboard import Pedalboard, LowpassFilter

MUSIC = Path(__file__).resolve().parents[2] / "music"
OUT = Path(__file__).parent / "out"
# keep in step with MIX in scripts/music.gd
MIX = {
    "calm":    {"drums": 0.0, "bass": 0.6, "keys": 0.85, "lead": 0.0, "cut": 2400.0},
    "explore": {"drums": 0.6, "bass": 0.8, "keys": 0.8, "lead": 0.0, "cut": 3200.0},
    "fight":   {"drums": 0.85, "bass": 0.85, "keys": 0.8, "lead": 0.0, "cut": 9000.0},
    "high":    {"drums": 0.85, "bass": 0.85, "keys": 0.8, "lead": 0.7, "cut": 20000.0},
}
STEMS = ("drums", "bass", "keys", "lead")


def main(names):
    meter = None
    for name in names:
        stems = {}
        for k in STEMS:
            x, sr = sf.read(OUT / f"{name}_{k}.wav", dtype="float32")
            stems[k] = x
        meter = meter or pyln.Meter(sr)
        res = {}
        for st, m in MIX.items():
            mix = sum(stems[k] * m[k] for k in STEMS)
            mix = Pedalboard([LowpassFilter(m["cut"])])(mix.T, sr).T
            res[st] = meter.integrated_loudness(mix)
        jump = res["fight"] - res["explore"]
        print(f"{name}: " + "  ".join(f"{k} {v:6.1f}" for k, v in res.items()) +
              f"   explore->fight {jump:+.1f} dB  [{'Pass' if jump < 4.0 else 'Fail'}]")


if __name__ == "__main__":
    args = sys.argv[1:] or sorted(p.stem for p in list(MUSIC.glob("drive_s*.json")))
    main(args)
