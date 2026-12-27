"""Cuts sounds/trap.ogg (a bear trap snapping shut) out of "Big Bear Trap Snaps Shut Take 6" from The Hollywood
Edge Sound Effects Library, https://youtu.be/V8yo6CFHP3s .

python trap_cut.py source.wav out.wav      (source: 44.1 kHz mono 16 bit)
Then ffmpeg -i out.wav -c:a libvorbis -q:a 6 sounds/trap.ogg
"""
import sys, wave
import numpy as np

R = 44100
FROM, TO, RING = 0.196, 1.25, 0.6   # from just before the snap. the last RING seconds fade out

w = wave.open(sys.argv[1])
assert w.getframerate() == R and w.getnchannels() == 1
s = np.frombuffer(w.readframes(-1), "<i2")[int(FROM * R):int(TO * R)] / 32768.0
s = s * 0.9 / abs(s).max()
s[:66] *= np.linspace(0, 1, 66)
n = int(RING * R)
s[-n:] *= np.linspace(1, 0, n) ** 2
v = wave.open(sys.argv[2], "wb")
v.setnchannels(1); v.setsampwidth(2); v.setframerate(R)
v.writeframes((s * 32767).astype("<i2").tobytes())
print("[Info] %.2f s, loudest at %.3f s" % (len(s) / R, abs(s).argmax() / R))
