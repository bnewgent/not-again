"""Cuts the revolver's reload sounds out of "Revolver Reload Sound Effects" by GordonFreeman,
https://youtu.be/l1Yn07MHcs0 : the cylinder opening, one round going in, the cylinder closing.
sfx.gd plays each one together with a generated one.

python reload_cuts.py source.wav out_dir      (source: 44.1 kHz mono 16 bit)
Writes cyl_open.wav, load.wav and cyl_close.wav. They go in sounds/ as ogg (ffmpeg -c:a libvorbis -q:a 6).
"""
import os, sys, wave
import numpy as np

R = 44100
CUTS = {   # from, to (seconds), peak
    "cyl_open": (0.632, 0.975, 0.75),
    "load": (1.700, 1.860, 0.55),       # all six in the recording are the same take. the game varies the pitch
    "cyl_close": (5.715, 6.050, 0.75),  # starts late in it, so the snap lands as the cylinder does
}

w = wave.open(sys.argv[1])
assert w.getframerate() == R and w.getnchannels() == 1
x = np.frombuffer(w.readframes(-1), "<i2") / 32768.0
for name, (a, b, peak) in CUTS.items():
    s = x[int(a * R):int(b * R)].copy()
    s *= peak / abs(s).max()
    s[:66] *= np.linspace(0, 1, 66)
    s[-1323:] *= np.linspace(1, 0, 1323)
    v = wave.open(os.path.join(sys.argv[2], name + ".wav"), "wb")
    v.setnchannels(1); v.setsampwidth(2); v.setframerate(R)
    v.writeframes((s * 32767).astype("<i2").tobytes())
    print("[Info] %s %.2f s, loudest at %.3f s" % (name, len(s) / R, abs(s).argmax() / R))
