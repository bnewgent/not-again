class_name Sfx
extends RefCounted
## Procedurally generated sound effects. The only audio files are the spray can, the revolver's reload and the bear trap (sounds/) and the music (music/).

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


static func _file(path: String) -> AudioStream:
	if ResourceLoader.exists(path):
		return load(path)
	return AudioStreamOggVorbis.load_from_file(ProjectSettings.globalize_path(path))   # not imported yet


## A generated sound and sounds/NAME.ogg, together.
static func _both(made: AudioStream, file: String) -> AudioStream:
	var s := AudioStreamSynchronized.new()
	s.stream_count = 2
	s.set_sync_stream(0, made)
	s.set_sync_stream(1, _file("res://sounds/%s.ogg" % file))
	s.set_sync_stream_volume(1, -3.0)
	return s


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
	# the revolver's reload: a generated one and a recorded one (tools/sounds/reload_cuts.py) at the same time.
	# cylinder swing-out: latch click then a dry ratchet
	d["cyl_open"] = _both(wav(concat([add_noise(tone(0.04, 1900, 1600, 1, 90, 0.25), r, 0.5, 120, 0.9), buf(0.03),
		add_noise(tone(0.03, 1200, 1100, 1, 120, 0.12), r, 0.3, 150, 0.9), buf(0.02),
		add_noise(tone(0.03, 1150, 1050, 1, 120, 0.1), r, 0.25, 150, 0.9)])), "cyl_open")
	# flick it shut: snap plus a spinning tick-tick-tick. it waits for the recorded snap
	d["cyl_close"] = _both(wav(concat([buf(0.135), add_noise(tone(0.07, 700, 400, 1, 60, 0.4), r, 0.6, 70, 0.7),
		add_noise(tone(0.02, 2400, 2300, 0, 150, 0.08), r, 0.15, 200, 0.95), buf(0.03),
		add_noise(tone(0.02, 2400, 2300, 0, 150, 0.06), r, 0.1, 200, 0.95), buf(0.045),
		add_noise(tone(0.02, 2400, 2300, 0, 150, 0.04), r, 0.08, 200, 0.95)])), "cyl_close")
	# a round sliding into a chamber: brass clink + seat
	d["load"] = _both(wav(concat([add_noise(tone(0.05, 3200, 2900, 0, 50, 0.22), r, 0.15, 90, 0.95), buf(0.02),
		add_noise(tone(0.05, 420, 300, 0, 60, 0.3), r, 0.3, 80, 0.5)])), "load")
	d["trap"] = _file("res://sounds/trap.ogg")   # a bear trap snapping shut (tools/sounds/trap_cut.py)
	d["huff"] = wav(_huff(r))   # the breath. the can itself is sounds/spray.ogg
	d["shake"] = wav(_shake(r))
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
	d["bat_flap"] = wav(_bat_flap())
	d["bat_chirp"] = wav(_bat_chirp(3, 0.028, 5200.0, 3600.0))
	d["bat_shriek"] = wav(_bat_chirp(6, 0.05, 3300.0, 4700.0))
	d["screech"] = wav(_screech())
	d["trumpet"] = wav(_trumpet())
	d["boom"] = wav(add_noise(tone(0.7, 95, 28, 0, 5, 0.9), r, 1.6, 6, 0.18))
	d["gat"] = wav(add_noise(tone(0.07, 260, 90, 1, 45, 0.25), r, 0.6, 55, 0.6))
	d["stomp"] = wav(tone(0.22, 85, 38, 0, 16, 0.8))
	d["chomp"] = wav(concat([tone(0.05, 900, 300, 2, 40, 0.5), tone(0.2, 130, 50, 1, 18, 0.6)]))
	d["splat"] = wav(_splat())
	d["wail"] = wav(_wail(r))
	d["fizzle"] = wav(_fizzle())
	d["cat_growl"] = wav(_cat_growl())
	d["cat_scream"] = wav(_cat_scream())
	d["thunk"] = wav(add_noise(tone(0.12, 150, 60, 0, 25, 0.7), r, 0.5, 40, 0.3))
	# a stick breaking underfoot somewhere behind you
	d["twig"] = wav(concat([add_noise(tone(0.03, 1600, 900, 1, 110, 0.15), r, 0.9, 140, 0.15), buf(0.04),
		add_noise(tone(0.02, 1200, 800, 1, 150, 0.08), r, 0.6, 180, 0.2)]))
	# raccoon chatter: quick little churrs
	d["chitter"] = wav(concat([tone(0.05, 1500, 1100, 2, 30, 0.2), buf(0.02), tone(0.05, 1700, 1200, 2, 30, 0.18), buf(0.02), tone(0.07, 1400, 900, 2, 25, 0.2)]))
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


## A big cat, close: a chest full of gravel, each pulse of it separate, swelling. The hiss and the
## mouth noise on top are what tell you which way to turn. Own noise source, as the wings have.
static func _cat_growl() -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 21
	var dur := 1.15
	var s := buf(dur)
	var ph := 0.0
	var lp := 0.0
	var hp := 0.0
	var b1 := 0.0
	var b2 := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var k := t / dur
		ph += (31.0 + 9.0 * k + 3.0 * sin(t * 23.0)) / RATE
		var pulse := exp(-fmod(ph, 1.0) * 4.5)   # vocal folds slapping, slow enough to hear each one
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.22
		hp += (lp - hp) * 0.03
		var x := (lp - hp) * 2.2 + sin(ph * TAU * 3.0) * 0.5 + sin(ph * TAU * 5.0) * 0.3
		# the throat: one resonance, opening
		var w := TAU * (420.0 + 330.0 * k) / RATE
		b1 += w * (x * pulse - b2 - 0.35 * b1)
		b2 += w * b1
		var env := minf(1.0, t / 0.05) * (0.55 + 0.45 * k) * minf(1.0, (dur - t) / 0.12)
		s[i] = tanh((b2 * 0.9 + b1 * 0.5 + x * pulse * 0.5 + nz * 0.06 * pulse) * 2.4) * env * 0.85
	return s


## The same animal letting go of it.
static func _cat_scream() -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 22
	var dur := 0.6
	var s := buf(dur)
	var ph := 0.0
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var k := t / dur
		ph += (210.0 + 260.0 * sin(PI * minf(1.0, k * 1.5 + 0.1)) + 25.0 * sin(t * TAU * 38.0)) / RATE
		var saw := fmod(ph, 1.0) * 2.0 - 1.0
		lp += (r.randf_range(-1.0, 1.0) - lp) * 0.45
		var rough := 0.6 + 0.4 * sin(t * TAU * 46.0)
		s[i] = tanh((saw * 0.7 + sin(ph * TAU * 2.0) * 0.4 + lp * 1.1) * rough * 1.8) * minf(1.0, t / 0.02) * pow(1.0 - k, 0.8) * 0.8
	return s


## Shaking a spray can: the mixing ball clacks against each end, a few shakes. A hard tick, the thin
## tin ringing high for a moment after.
static func _shake(r: RandomNumberGenerator) -> PackedFloat32Array:
	var s := buf(0.62)
	var hits := []
	for k in 4:
		var t0 := 0.02 + k * 0.145 + r.randf_range(-0.01, 0.01)
		hits.append([t0, 1.0 - k * 0.08])
		hits.append([t0 + r.randf_range(0.05, 0.065), 0.65 - k * 0.06])   # back the other way, softer
	for h in hits:
		var at := int(h[0] * RATE)
		var g: float = h[1] * r.randf_range(0.85, 1.0)
		var f1 := r.randf_range(2900.0, 3400.0)   # the tin
		var f2 := r.randf_range(5200.0, 6100.0)
		var f0 := r.randf_range(950.0, 1100.0)   # the body of the can
		for i in int(0.05 * RATE):
			if at + i >= s.size():
				break
			var t := float(i) / RATE
			var click := r.randf_range(-1.0, 1.0) * exp(-t * 2500.0)
			var ring := sin(TAU * f1 * t) * exp(-t * 160.0) * 0.5 + sin(TAU * f2 * t) * exp(-t * 260.0) * 0.3 \
				+ sin(TAU * f0 * t) * exp(-t * 90.0) * 0.25
			s[at + i] += (click * 0.7 + ring) * g * 0.45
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


## The marmoset rearing up: a baby's wail pitched up into a monkey's shriek, stuttering.
static func _wail(r: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 0.6
	var s := buf(dur)
	var ph := 0.0
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var k := t / dur
		var f := 900.0 + 800.0 * sin(PI * minf(1.0, k * 1.4)) + 140.0 * sin(t * TAU * 27.0)
		ph += f / RATE
		var saw := fmod(ph, 1.0) * 2.0 - 1.0
		var x := sin(ph * TAU) * 0.55 + saw * 0.3 + sin(ph * TAU * 2.0) * 0.2
		lp += (r.randf_range(-1.0, 1.0) - lp) * 0.3
		var gate := 0.55 + 0.45 * signf(sin(t * TAU * 17.0))   # the stutter
		s[i] = (x + lp * 0.25) * gate * sin(PI * k) * 0.45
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


## An elephant, with something wrong in its throat.
static func _trumpet() -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 44
	var dur := 1.25
	var s := buf(dur)
	var ph := 0.0
	var ph2 := 0.0
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var k := t / dur
		lp += (r.randf_range(-1.0, 1.0) - lp) * 0.25
		var f := 270.0 + 260.0 * sin(PI * pow(k, 0.6)) + 14.0 * sin(t * 47.0) + lp * 60.0
		ph += f / RATE
		ph2 += f * 0.253 / RATE   # a rattle two octaves down
		var x := fmod(ph, 1.0) * 2.0 - 1.0
		var y := 1.0 if fmod(ph2, 1.0) < 0.35 else -0.4
		s[i] = tanh((x * 0.9 + sin(ph * TAU * 2.0) * 0.4 + y * 0.45 + lp * 1.1) * 1.8) * pow(maxf(0.0, sin(PI * pow(k, 0.5))), 0.7) * 0.5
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


## Leather wings, a few quick slaps. Own noise source so the other sounds stay exactly as they were.
static func _bat_flap() -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var s := buf(0.42)
	var lp := 0.0
	var lp2 := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var nz := r.randf_range(-1.0, 1.0)
		lp += (nz - lp) * 0.3
		lp2 += (lp - lp2) * 0.05
		var beat := fmod(t, 0.1)
		s[i] = tanh((lp - lp2) * 2.2) * minf(1.0, beat * 250.0) * exp(-beat * 48.0) * (1.0 - t / 0.42) * 0.8
	return s


## Squeaks in a row, each sliding from f0 to f1, rough round the edges.
static func _bat_chirp(n: int, each: float, f0: float, f1: float) -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = 12 + n
	var out := PackedFloat32Array()
	for k in n:
		var s := buf(each)
		var ph := 0.0
		for i in s.size():
			var q := float(i) / s.size()
			ph += (lerpf(f0, f1, q) * (1.0 + 0.05 * k) + r.randf_range(-500.0, 500.0)) / RATE
			s[i] = (sin(ph * TAU) + 0.35 * sin(ph * PI)) * sin(PI * q) * 0.35
		out.append_array(s)
		out.append_array(buf(each * r.randf_range(0.25, 0.7)))
	return out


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
