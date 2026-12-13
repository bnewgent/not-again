"""Cuts sounds/spray.ogg (the huff) out of "Spray Paint | HQ Sound Effects" by Everyday Cinematic Sounds,
https://youtu.be/N977TkSyfcM : one real press, then its steadiest sprays blended into a loop.

python spray_loop.py source.wav out.wav      (source: 44.1 kHz mono 16 bit)
The loop runs from LOOP seconds to the end of the file. player.gd's SPRAY_LOOP must match it.
"""
import sys, wave
import numpy as np

R = 44100
LOOP = 0.3
XF = int(0.09 * R)
SPRAYS = [(26.895, 28.20), (22.84, 23.83), (19.60, 20.38)]

w = wave.open(sys.argv[1])
assert w.getframerate() == R and w.getnchannels() == 1
x = np.frombuffer(w.readframes(-1), "<i2") / 32768.0

up = np.sin(np.linspace(0, np.pi / 2, XF))   # equal power: the sprays are unrelated noise
down = up[::-1]


def join(a, b):
    return np.concatenate([a[:-XF], a[-XF:] * down + b[:XF] * up, b[XF:]])


parts = []
for a, b in SPRAYS:
    s = x[int(a * R):int(b * R)].copy()
    parts.append(s * 0.1 / s[int(0.1 * R):].std())
out = parts[0]
for p in parts[1:]:
    out = join(out, p)
L = int(LOOP * R)
out[-XF:] = out[-XF:] * down + parts[0][L - XF:L] * up   # the end runs into the loop point
out[:88] *= np.linspace(0, 1, 88)
assert abs(out).max() < 1.0
v = wave.open(sys.argv[2], "wb")
v.setnchannels(1); v.setsampwidth(2); v.setframerate(R)
v.writeframes((out * 32767).astype("<i2").tobytes())
print("[Info] %.2f s, peak %.2f, seam step %.3f" % (len(out) / R, abs(out).max(), abs(out[-1] - out[L])))
