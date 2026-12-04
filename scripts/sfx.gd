class_name Sfx
extends RefCounted
## Procedurally generated sound effects and music. No audio files needed.

const RATE := 22050


static func wav(s: PackedFloat32Array, rate: int = RATE, loop := false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(s.size() * 2)
	for i in s.size():
		data.encode_s16(i * 2, int(clampf(s[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = s.size()
	return w


static func buf(dur: float) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	s.resize(int(dur * RATE))
	return s


static func tone(dur: float, f0: float, f1: float, wave: int, decay: float, vol := 0.6) -> PackedFloat32Array:
	var s := buf(dur)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var f := f0 * pow(f1 / f0, t / dur)
		ph += f / RATE
		var x := 0.0
		match wave:
			0:
				x = sin(ph * TAU)
			1:
				x = 1.0 if fmod(ph, 1.0) < 0.5 else -1.0
			_:
				x = fmod(ph, 1.0) * 2.0 - 1.0
		s[i] = x * exp(-t * decay) * minf(1.0, t * 400.0) * vol
	return s


static func add_noise(s: PackedFloat32Array, r: RandomNumberGenerator, vol: float, decay: float, smooth := 0.5) -> PackedFloat32Array:
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += (r.randf_range(-1.0, 1.0) - lp) * smooth
		s[i] += lp * exp(-t * decay) * vol
	return s


static func concat(parts: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in parts:
		out.append_array(p)
	return out


static func build_all() -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = 1337
	var d := {}
	d["shot"] = wav(_shot(r))
	d["click"] = wav(add_noise(tone(0.05, 2200, 1800, 0, 120, 0.4), r, 0.5, 250, 0.9))
	d["reload"] = wav(concat([add_noise(tone(0.06, 1800, 1500, 1, 80, 0.2), r, 0.4, 120, 0.9), buf(0.1), add_noise(tone(0.08, 900, 700, 1, 60, 0.25), r, 0.5, 90, 0.8)]))
	# cylinder swing-out: latch click then a dry ratchet
	d["cyl_open"] = wav(concat([add_noise(tone(0.04, 1900, 1600, 1, 90, 0.25), r, 0.5, 120, 0.9), buf(0.03),
		add_noise(tone(0.03, 1200, 1100, 1, 120, 0.12), r, 0.3, 150, 0.9), buf(0.02),
		add_noise(tone(0.03, 1150, 1050, 1, 120, 0.1), r, 0.25, 150, 0.9)]))
	# flick it shut: snap plus a spinning tick-tick-tick
	d["cyl_close"] = wav(concat([add_noise(tone(0.07, 700, 400, 1, 60, 0.4), r, 0.6, 70, 0.7),
		add_noise(tone(0.02, 2400, 2300, 0, 150, 0.08), r, 0.15, 200, 0.95), buf(0.03),
		add_noise(tone(0.02, 2400, 2300, 0, 150, 0.06), r, 0.1, 200, 0.95), buf(0.045),
		add_noise(tone(0.02, 2400, 2300, 0, 150, 0.04), r, 0.08, 200, 0.95)]))
	# a round sliding into a chamber: brass clink + seat
	d["load"] = wav(concat([add_noise(tone(0.05, 3200, 2900, 0, 50, 0.22), r, 0.15, 90, 0.95), buf(0.02),
		add_noise(tone(0.05, 420, 300, 0, 60, 0.3), r, 0.3, 80, 0.5)]))
	d["huff"] = wav(_huff(r))
	d["hit"] = wav(tone(0.13, 520, 240, 1, 18, 0.3))
	d["death"] = wav(_death(r))
	d["pickup"] = wav(concat([tone(0.06, 660, 660, 1, 12, 0.2), tone(0.06, 990, 990, 1, 12, 0.2), tone(0.12, 1320, 1320, 1, 14, 0.2)]))
	d["hurt"] = wav(add_noise(tone(0.25, 150, 80, 1, 9, 0.35), r, 0.4, 14, 0.4))
	d["swing"] = wav(_swing(r))
	d["bonk"] = wav(add_noise(tone(0.18, 190, 80, 0, 18, 0.9), r, 0.6, 30, 0.6))
	d["spore"] = wav(_spore())
	d["squeak"] = wav(_squeak())
	d["portal"] = wav(_portal())
	d["blip"] = wav(tone(0.035, 620, 600, 1, 30, 0.18))
	d["gulp"] = wav(tone(0.3, 240, 80, 0, 6, 0.6))
	d["spray"] = wav(_spray(r))
	d["ric"] = wav(add_noise(tone(0.3, 2600, 1700, 0, 12, 0.3), r, 0.3, 60, 0.7))
	# brass settling on concrete: how you find a lost bullet
	d["tink"] = wav(concat([tone(0.07, 3400, 3300, 0, 45, 0.25), tone(0.14, 4100, 4050, 0, 30, 0.14)]))
	d["flutter"] = wav(_flutter())
	d["screech"] = wav(_screech())
	d["stomp"] = wav(tone(0.22, 85, 38, 0, 16, 0.8))
	d["chomp"] = wav(concat([tone(0.05, 900, 300, 2, 40, 0.5), tone(0.2, 130, 50, 1, 18, 0.6)]))
	d["splat"] = wav(_splat())
	d["fizzle"] = wav(_fizzle())
	d["thunk"] = wav(add_noise(tone(0.12, 150, 60, 0, 25, 0.7), r, 0.5, 40, 0.3))
	return d


static func _shot(r: RandomNumberGenerator) -> PackedFloat32Array:
	var s := buf(0.7)
	var lp := 0.0
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * (0.08 + 0.7 * exp(-t * 40.0))
		ph += (38.0 + 160.0 * exp(-t * 30.0)) / RATE
		var body := sin(ph * TAU) * exp(-t * 6.0)
		var crack := nz * exp(-t * 90.0)
		s[i] = tanh((lp * exp(-t * 7.0) * 1.4 + body * 1.1 + crack * 0.8) * 1.6) * 0.9
	return s


static func _huff(r: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 0.9
	var s := buf(dur)
	var lp := 0.0
	var lp2 := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var k := t / dur
		lp += (r.randf_range(-1.0, 1.0) - lp) * (0.03 + 0.25 * k)
		lp2 += (lp - lp2) * 0.5
		var env := pow(sin(PI * k), 0.7)
		s[i] = lp2 * env * 1.6 + sin(TAU * 90.0 * t) * env * 0.04
	return s


static func _death(r: RandomNumberGenerator) -> PackedFloat32Array:
	var s := add_noise(tone(0.5, 380, 40, 2, 4, 0.45), r, 0.35, 8, 0.6)
	for i in s.size():
		s[i] = round(s[i] * 5.0) / 5.0
	return s


static func _swing(r: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 0.28
	var s := buf(dur)
	var a := 0.0
	var b := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var nz := r.randf_range(-1.0, 1.0)
		a += (nz - a) * 0.35
		b += (nz - b) * 0.06
		s[i] = (a - b) * sin(PI * t / dur) * 0.9
	return s


static func _spore() -> PackedFloat32Array:
	var dur := 0.2
	var s := buf(dur)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		ph += (300.0 + 500.0 * t / dur + sin(t * 120.0) * 60.0) / RATE
		s[i] = sin(ph * TAU) * sin(PI * t / dur) * 0.4
	return s


static func _squeak() -> PackedFloat32Array:
	var dur := 0.18
	var s := buf(dur)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		ph += (1900.0 + 450.0 * sin(t * 70.0)) / RATE
		s[i] = sin(ph * TAU) * sin(PI * t / dur) * 0.3
	return s


static func _portal() -> PackedFloat32Array:
	var dur := 1.3
	var s := buf(dur)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		ph += (180.0 * pow(4.0, t / dur)) / RATE
		var x := 0.0
		for k in range(1, 5):
			x += sin(ph * TAU * k + sin(t * 9.0 * k)) / k
		s[i] = x * sin(PI * t / dur) * 0.3
	return s


static func _screech() -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 8
	var dur := 1.3
	var s := buf(dur)
	var ph := 0.0
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var k := t / dur
		lp += (r.randf_range(-1.0, 1.0) - lp) * 0.3
		ph += (520.0 - 260.0 * k + 70.0 * sin(t * 190.0) + lp * 220.0) / RATE
		var x := fmod(ph, 1.0) * 2.0 - 1.0
		s[i] = tanh((x * 0.6 + lp * 0.8) * 1.5) * pow(maxf(0.0, sin(PI * sqrt(k))), 0.8) * 0.5
	return s


static func _splat() -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 9
	var s := buf(0.45)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += (r.randf_range(-1.0, 1.0) - lp) * (0.05 + 0.4 * exp(-t * 14.0))
		s[i] = tanh(lp * 3.0) * exp(-t * 9.0) * (0.7 + 0.3 * sin(t * 160.0)) * 0.8
	return s


## Big soft wings. Own noise source so the other sounds stay exactly as they were.
static func _flutter() -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var dur := 0.7
	var s := buf(dur)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += (r.randf_range(-1.0, 1.0) - lp) * 0.12
		s[i] = lp * pow(absf(sin(t * PI * 11.0)), 3.0) * sin(PI * t / dur) * 1.3
	return s


## A bulb giving up.
static func _fizzle() -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 6
	var s := tone(0.35, 120, 60, 2, 9, 0.2)
	for i in s.size():
		var t := float(i) / RATE
		if r.randf() < 0.05 * exp(-t * 6.0):
			s[i] += r.randf_range(-0.6, 0.6)
	return s


static func _spray(r: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 0.4
	var s := buf(dur)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.2
		s[i] = (nz - lp) * sin(PI * t / dur) * 0.5
	return s


func music_inst() -> AudioStreamWAV:
	return Sfx.music()


static func midi(n: float) -> float:
	return 440.0 * pow(2.0, (n - 69.0) / 12.0)


## A loopable synthwave track: Am - F - C - G, bass, arp, pad, drums.
static func music() -> AudioStreamWAV:
	var rate := 16000
	var bpm := 92.0
	var beat := 60.0 / bpm
	var bars := 8
	var n := int(beat * 4.0 * bars * rate)
	var s := PackedFloat32Array()
	s.resize(n)
	var roots := PackedInt32Array([45, 41, 48, 43])
	var quals := [PackedInt32Array([0, 3, 7]), PackedInt32Array([0, 4, 7]), PackedInt32Array([0, 4, 7]), PackedInt32Array([0, 4, 7])]
	var pat := PackedInt32Array([0, 1, 2, 1, 0, 2, 1, 2])
	var r := RandomNumberGenerator.new()
	r.seed = 7
	var bass_lp := 0.0
	var hat_lp := 0.0
	var bass_ph := 0.0
	var arp_ph := 0.0
	var pad_ph := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	for i in n:
		var t := float(i) / rate
		var bar := int(t / (beat * 4.0))
		var ci := (bar / 2) % 4
		var root := roots[ci]
		var q: PackedInt32Array = quals[ci]
		var tb := fmod(t, beat)
		var bi := int(t / beat)
		var t8 := fmod(t, beat * 0.5)
		var i8 := int(t / (beat * 0.5))
		var t16 := fmod(t, beat * 0.25)
		var i16 := int(t / (beat * 0.25))
		# bass
		var bn := root + (12 if i8 % 2 == 1 else 0)
		bass_ph += midi(bn) / rate
		var saw := fmod(bass_ph, 1.0) * 2.0 - 1.0
		bass_lp += (saw - bass_lp) * (0.06 + 0.25 * exp(-t8 * 12.0))
		var bass := bass_lp * (0.55 + 0.45 * exp(-t8 * 5.0))
		# arp
		var an := root + 24 + q[pat[i16 % 8]] + (12 if (i16 / 8) % 2 == 1 else 0)
		arp_ph += midi(an) / rate
		var sq := 1.0 if fmod(arp_ph, 1.0) < 0.3 else -1.0
		var arp := sq * exp(-t16 * 14.0) * 0.13
		# pad (detuned triangles)
		var pad := 0.0
		for k in 3:
			var pf := midi(root + 12 + q[k])
			pad_ph[k] += pf / rate
			pad_ph[k + 3] += pf * 1.006 / rate
			var tri := absf(fmod(pad_ph[k], 1.0) * 4.0 - 2.0) - 1.0
			var tri2 := absf(fmod(pad_ph[k + 3], 1.0) * 4.0 - 2.0) - 1.0
			pad += (tri + tri2) * 0.055
		var pump := 1.0 - 0.6 * exp(-tb * 8.0)
		# drums
		var kph := 45.0 * tb + 120.0 * (1.0 - exp(-tb * 30.0)) / 30.0
		var kick := sin(kph * TAU) * exp(-tb * 7.0) * 0.85
		var sn := 0.0
		if bi % 2 == 1:
			sn = r.randf_range(-1.0, 1.0) * exp(-tb * 16.0) * 0.3 + sin(TAU * 190.0 * tb) * exp(-tb * 20.0) * 0.22
		var nz := r.randf_range(-1.0, 1.0)
		hat_lp += (nz - hat_lp) * 0.5
		var hat := (nz - hat_lp) * exp(-t8 * 60.0) * (0.16 if i8 % 2 == 1 else 0.06)
		var mixv := bass * 0.5 + arp + pad * pump + kick + sn + hat
		s[i] = tanh(mixv * 0.9) * 0.8
	return wav(s, rate, true)
