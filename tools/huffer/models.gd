extends Node3D
## Candidate models for the paint-puking boss. Not in the game: this only builds them and takes pictures.
##   Godot --path . res://tools/huffer/models.tscn -- --out=DIR [--only=a|b|c]
## Skull units: y up, f (= -z) out of the face, about 1.3 each way. K metres to one.

const VOX := preload("res://scripts/voxels.gd")
const WALL := preload("res://tools/huffer/wall.gdshader")
const K := 1.25
const SKC := 0.045      # skull cell, in skull units
const RAIN := [Color(0.95, 0.12, 0.3), Color(1.0, 0.42, 0.1), Color(1.0, 0.85, 0.12), Color(0.25, 0.85, 0.3), Color(0.1, 0.65, 0.95), Color(0.45, 0.25, 0.9), Color(0.95, 0.3, 0.75)]
const SLUDGE := Color(0.5, 0.47, 0.39)

const SPECS := {
	"a": {"name": "THE GUSHER", "head": Vector3(0, 5.5, -1.3), "rot": Vector3(-8, 0, 0), "jaw": 42.0, "slew": 0.0, "wide": 3.5, "tall": 4.9,
		"hood": Vector3(1.32, 1.7, 1.4), "peak": 0.25, "holes": 0.0, "hands": 2, "eye": Color(1.0, 0.25, 0.45), "wall": 0, "pour": "flood"},
	"b": {"name": "THE LEANER", "head": Vector3(0.5, 4.6, -2.0), "rot": Vector3(-14, 24, 13), "jaw": 36.0, "slew": 9.0, "wide": 3.7, "tall": 4.5,
		"hood": Vector3(1.3, 1.55, 1.6), "peak": 0.05, "holes": 0.0, "hands": 1, "eye": Color(0.85, 0.45, 1.0), "wall": 1, "pour": "slab"},
	"c": {"name": "THE TOWER", "head": Vector3(0, 5.75, -1.1), "rot": Vector3(-16, 0, 0), "jaw": 9.0, "slew": 0.0, "wide": 4.0, "tall": 5.0,
		"hood": Vector3(1.45, 1.75, 1.35), "peak": 0.75, "holes": 1.0, "hands": 0, "eye": Color(1.0, 0.05, 0.03), "wall": 2, "pour": "strings"},
	# the Leaner with the Gusher's hands and the Tower's strings, hunched further out, jaw off its hinges
	"d": {"name": "THE COMBINED ONE", "head": Vector3(0.45, 4.75, -2.7), "rot": Vector3(-15, 20, 15), "jaw": 17.0, "slew": 8.0, "drop": Vector3(0.05, -0.36, -0.12), "wide": 3.7, "tall": 5.0,
		"hood": Vector3(1.32, 1.55, 1.6), "peak": 0.0, "holes": 0.0, "hands": 2, "eye": Color(1.0, 0.3, 0.6), "wall": 3, "pour": "mix"},
	# the same one between gushes: jaw back up but slack, a couple of drips, what's left of the last pool
	"e": {"name": "THE COMBINED ONE, DRY", "head": Vector3(0.45, 4.75, -2.7), "rot": Vector3(-20, 20, 15), "jaw": 9.0, "slew": 6.0, "drop": Vector3(0.03, -0.06, -0.03), "wide": 3.7, "tall": 5.0,
		"hood": Vector3(1.32, 1.55, 1.6), "peak": 0.0, "holes": 0.0, "hands": 2, "eye": Color(1.0, 0.3, 0.6), "wall": 3, "pour": "dry"},
	"f": {"old": true, "name": "THE COMBINED ONE, DRY, AS IT WAS", "head": Vector3(0.45, 4.75, -2.7), "rot": Vector3(-20, 20, 15), "jaw": 9.0, "slew": 6.0, "drop": Vector3(0.03, -0.06, -0.03), "wide": 3.7, "tall": 5.0,
		"hood": Vector3(1.32, 1.55, 1.6), "peak": 0.0, "holes": 0.0, "hands": 2, "eye": Color(1.0, 0.3, 0.6), "wall": 3, "pour": "dry"},
}

var spec: Dictionary
var ns := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	var out := "user://"
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--only="):
			only = a.substr(7)
	ns.seed = 5
	ns.frequency = 1.0
	for key in SPECS:
		if only != "" and only != key:
			continue
		await _shoot(key, out)
	get_tree().quit()


func _shoot(key: String, out: String) -> void:
	spec = SPECS[key]
	rng.seed = 77
	var t0 := Time.get_ticks_msec()
	var vp := SubViewport.new()
	vp.size = Vector2i(1200, 1200)
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.0
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var root := Node3D.new()
	vp.add_child(root)
	var wall := _room(root)
	_robe(root)
	var head := Node3D.new()
	root.add_child(head)
	head.position = spec.head
	head.rotation_degrees = spec.rot
	head.scale = Vector3.ONE * K
	_hood(head)
	_skull(head)
	_pour(root, head)
	for i in spec.hands:
		_hand(root, 1.0 if i == 0 else -1.0)
	_dummy(root)
	var key_l := _lamp(root, Vector3(2.5, 7.8, -6.5), Color(1.0, 0.86, 0.66), 5.0, 16.0)
	key_l.shadow_enabled = true
	var fill := _lamp(root, Vector3(-4.5, 2.5, -7.0), Color(0.6, 0.7, 1.0), 1.2, 14.0)
	var rim := _lamp(root, Vector3(-3.5, 7.5, 1.6), Color(0.7, 0.75, 1.0), 2.5, 9.0)
	var eyes := _lamp(head, Vector3(0, 0.0, -1.1), spec.eye, 0.0, 2.6)
	_lamp(root, spec.head + Vector3(1.4, -1.9, -2.6), Color(1.0, 0.9, 0.75), 1.1, 4.0)
	var cam := Camera3D.new()
	cam.fov = 52.0
	vp.add_child(cam)
	print("[Info] %s built in %d ms" % [spec.name, Time.get_ticks_msec() - t0])
	for high in [0.0, 1.0]:
		RenderingServer.global_shader_parameter_set("fumes", 0.0)
		RenderingServer.global_shader_parameter_set("trip", 0.0)
		RenderingServer.global_shader_parameter_set("look_high", high)
		wall.set_shader_parameter("high", high)
		env.ambient_light_color = Color(0.5, 0.45, 0.42).lerp(Color(0.5, 0.4, 0.8), high)
		env.ambient_light_energy = lerpf(0.35, 0.5, high)
		key_l.light_energy = lerpf(5.0, 3.5, high)
		rim.light_color = Color(0.7, 0.75, 1.0).lerp(Color(0.6, 0.3, 1.0), high)
		rim.light_energy = lerpf(2.5, 4.0, high)
		eyes.light_energy = lerpf(0.0, 0.6, high)
		for view in [["wide", 14.0, 17.5, 1.7, 3.6], ["front", 0.0, 12.0, 1.7, 4.1], ["side", 50.0, 12.0, 1.7, 4.1], ["face", 0.0, 6.2 - minf(0.0, spec.head.z + 1.3), 2.6, spec.head.y - 0.5], ["mouth", -8.0, 5.0, 3.6, spec.head.y - 1.0], ["mouth2", 70.0, 5.2, 3.6, spec.head.y - 1.0], ["profile", 90.0, 0.0, 0.0, 0.0]]:
			var an := deg_to_rad(view[1])
			cam.position = Vector3(sin(an) * view[2], view[3], -cos(an) * view[2])
			cam.look_at(Vector3(0, view[4], -0.6))
			if view[0].begins_with("mouth"):   # round the mouth itself
				var m: Vector3 = head.transform * Vector3(0, -0.9, -0.6)
				cam.position = m + Vector3(sin(an) * 2.6, -0.5, -cos(an) * 2.6)
				cam.look_at(m + Vector3(0, 0.2, 0))
			head.get_node("Hood").visible = view[0] != "profile"
			if view[0] == "profile":   # square on to the skull, whatever way it's leaning
				cam.near = 1.6   # past the sleeve
				cam.look_at_from_position(head.transform * Vector3(3.0, -0.3, -0.3), head.transform * Vector3(0, -0.3, -0.3), head.basis.y)
			else:
				cam.near = 0.05
			for i in 3:
				await get_tree().process_frame
			RenderingServer.force_draw(false)   # a minimized window never draws by itself
			var f := "%s/%s_%s_%s.png" % [out, key, view[0], "high" if high > 0.5 else "sober"]
			print("[Info] %s %s" % [f, error_string(vp.get_texture().get_image().save_png(f))])
	vp.queue_free()


# ---------------------------------------------------------------- set

func _lamp(parent: Node3D, at: Vector3, c: Color, e: float, r: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = c
	l.light_energy = e
	l.omni_range = r
	l.position = at
	parent.add_child(l)
	return l


func _room(root: Node3D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WALL
	m.set_shader_parameter("kind", spec.wall)
	var q := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(40, 22, 0.1)
	q.mesh = b
	q.position = Vector3(0, 10, 3.2)
	q.material_override = m
	root.add_child(q)
	var fl := MeshInstance3D.new()
	var p := PlaneMesh.new()
	p.size = Vector2(40, 40)
	fl.mesh = p
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.07, 0.065, 0.06)
	fm.roughness = 0.85
	fl.material_override = fm
	root.add_child(fl)
	return m


## You, 1.75 m, for size.
func _dummy(root: Node3D) -> void:
	var mi := MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = 0.28
	c.height = 1.75
	mi.mesh = c
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 0.5, 0.48)
	mi.material_override = m
	mi.position = Vector3(-3.9, 0.875, -3.4)
	root.add_child(mi)


# ---------------------------------------------------------------- shapes

func _ell(p: Vector3, c: Vector3, r: Vector3) -> float:
	return (((p - c) / r).length() - 1.0) * minf(r.x, minf(r.y, r.z))


func _cap(p: Vector3, a: Vector3, b: Vector3, ra: float, rb: float) -> float:
	var h := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
	return p.distance_to(a.lerp(b, h)) - lerpf(ra, rb, h)


func _smin(a: float, b: float, k: float) -> float:
	var h := maxf(k - absf(a - b), 0.0) / k
	return minf(a, b) - h * h * k * 0.25


func _rain(h: float) -> Color:
	h = fposmod(h, 1.0) * RAIN.size()
	var i := int(h)
	var c: Color = RAIN[i % RAIN.size()]
	return c.lerp(RAIN[(i + 1) % RAIN.size()], snappedf(h - i, 0.34))


func _bone(v, c: Vector3i, dark: float) -> void:
	var k := lerpf(1.0, 0.16, clampf(dark, 0.0, 1.0))
	var stain := clampf(ns.get_noise_3dv(Vector3(c) * 0.09) * 1.4, 0.0, 0.5)
	var real := Color(0.7, 0.64, 0.5).lerp(Color(0.36, 0.27, 0.16), stain)
	var neon := Color(0.9, 0.85, 0.72).lerp(Color(0.5, 0.36, 0.62), stain)
	v.put(c, Color(real.r * k, real.g * k, real.b * k), Color(neon.r * k, neon.g * k, neon.b * k), 0.0)


## The curve the teeth stand on, x and f. s -1 is the upper row, 1 the lower, a touch inside it.
func _arch(an: float, s: float) -> Vector2:
	return Vector2(sin(an) * 0.44, 0.33 + cos(an) * 0.5) if s < 0.0 else Vector2(sin(an) * 0.4, 0.3 + cos(an) * 0.44)


## The bone the teeth are rooted in, y0 to y1.
func _ridge(p: Vector3, s: float, y0: float, y1: float, r: float) -> float:
	var a := _arch(clampf(atan2(p.x / 0.44, (p.z - 0.33) / 0.5), -1.35, 1.35), s)
	return p.distance_to(Vector3(a.x, clampf(p.y, y0, y1), a.y)) - r


## The skull without its jaw. p is (|x|, y, f).
func _skull_d(p: Vector3) -> float:
	var d := _ell(p, Vector3(0, 0.55, -0.22), Vector3(0.86, 0.82, 1.0))
	d = _smin(d, _ell(p, Vector3(0, 0.5, 0.42), Vector3(0.68, 0.42, 0.4)), 0.2)
	d = _smin(d, _ell(p, Vector3(0, -0.32, 0.4), Vector3(0.46, 0.5, 0.42)), 0.18)
	if not spec.has("old"):   # the bone comes out to the teeth: a muzzle they're rooted in
		d = _smin(d, _ridge(p, -1.0, -0.54 - 0.03 * cos(p.x * 60.0), -0.42, 0.085), 0.22)
	d = _smin(d, _cap(p, Vector3(0.12, 0.27, 0.82), Vector3(0.62, 0.3, 0.58), 0.12, 0.12), 0.1)     # brow
	d = _smin(d, _cap(p, Vector3(0.0, 0.2, 0.82), Vector3(0.0, -0.04, 0.95), 0.1, 0.08), 0.1)         # nose bridge
	d = _smin(d, _cap(p, Vector3(0.3, -0.27, 0.7), Vector3(0.7, -0.16, 0.5), 0.13, 0.14), 0.1)       # cheekbone
	d = _smin(d, _cap(p, Vector3(0.7, -0.16, 0.5), Vector3(0.86, -0.05, -0.1), 0.11, 0.07), 0.06)
	d = _smin(d, _cap(p, Vector3(0.64, 0.28, 0.58), Vector3(0.7, -0.16, 0.5), 0.1, 0.1), 0.06)       # outside of the socket
	d = maxf(d, -_ell(p, Vector3(0.36, 0.04, 0.84), Vector3(0.28, 0.25, 0.55)))                        # socket
	d = maxf(d, -_ell(p, Vector3(0.085, -0.3, 0.95), Vector3(0.11, 0.18, 0.45)))                      # nose, two lobes and a point
	d = maxf(d, -_ell(p, Vector3(0.0, -0.15, 0.98), Vector3(0.075, 0.13, 0.35)))
	d = maxf(d, -_ell(p, Vector3(0.98, 0.25, 0.3), Vector3(0.24, 0.3, 0.36)))                         # temple
	d = maxf(d, -_ell(p, Vector3(0.7, -0.52, 0.42), Vector3(0.24, 0.24, 0.5)))                        # under the cheekbone
	d = maxf(d, -_ell(p, Vector3(0.0, -0.85, 0.2), Vector3(0.33, 0.3, 0.5)))                          # roof of the mouth
	return d


func _jaw_d(p: Vector3) -> float:
	var d := _cap(p, Vector3(0.74, -0.22, -0.02), Vector3(0.68, -0.85, 0.08), 0.1, 0.14)
	d = _smin(d, _cap(p, Vector3(0.68, -0.85, 0.08), Vector3(0.32, -1.1, 0.7), 0.15, 0.17), 0.08)
	d = _smin(d, _cap(p, Vector3(0.32, -1.1, 0.7), Vector3(0.0, -1.14, 0.8), 0.17, 0.18), 0.08)
	return _smin(d, _cap(p, Vector3(0.56, -0.72, 0.3), Vector3(0.3, -0.9, 0.7), 0.09, 0.09), 0.1)


func _fill(v, lo: Vector3, hi: Vector3, sdf: Callable, at: Vector3) -> void:
	var a := Vector3i((lo / v.size).floor())
	var b := Vector3i((hi / v.size).ceil())
	for x in range(a.x, b.x + 1):
		for y in range(a.y, b.y + 1):
			for z in range(a.z, b.z + 1):
				var c := Vector3i(x, y, z)
				var p: Vector3 = Vector3(c) * v.size + at
				var q := Vector3(absf(p.x), p.y, -p.z)
				var d: float = sdf.call(q)
				if d < 0.0 and d > -0.16:
					# chips and cracks, and shade in anything sunk into it
					if d > -v.size and ns.get_noise_3dv(q * 4.0 + Vector3(p.x, 0, 0)) > 0.6:
						continue
					var dark := 0.0
					if sdf == Callable(self, "_skull_d"):
						dark = maxf(1.35 - ((q - Vector3(0.36, 0.04, 0.7)) / Vector3(0.27, 0.24, 0.5)).length(), 0.0) * 3.0 if q.z < 0.72 else 0.0
						dark = maxf(dark, 1.0 if q.x < 0.2 and q.y < 0.02 and q.y > -0.5 and q.z < 0.72 else 0.0)
						dark = maxf(dark, 0.7 if q.y < -0.35 and q.z < 0.4 else 0.0)
						dark = maxf(dark, smoothstep(0.2, 0.0, absf(q.x - 0.3 - sin(q.y * 9.0) * 0.05) + maxf(0.0, 0.65 - q.y)) * 0.8)
					_bone(v, c, dark)


## A row of teeth round the front. s -1 hangs down, 1 stands up.
func _teeth(parent: Node3D, y: float, s: float, at: Vector3) -> void:
	var v = VOX.new(0.028, 9)
	for i in 11:
		if s > 0.0 and i in [2, 7] or s < 0.0 and i == 8:
			continue   # lost those
		var an := lerpf(-1.25, 1.25, i / 10.0)
		var a := _arch(an, s)
		var p := Vector3(a.x, y, a.y)
		var ln := (0.3 if absf(an) < 0.5 else 0.24) + (0.08 if s < 0.0 and not spec.has("old") else 0.0) + rng.randf_range(-0.03, 0.03)
		var pts := [p, p + Vector3(0, s * ln, 0)]
		for k in 7:
			var q: Vector3 = (pts[0] as Vector3).lerp(pts[1], k / 6.0)
			var w := lerpf(0.043, 0.03, k / 6.0)
			var c0 := Vector3i(((Vector3(q.x, q.y, -q.z) - at) / v.size).round())
			for dx in range(-2, 3):
				for dy in range(-1, 2):
					for dz in range(-2, 3):
						if Vector2(dx, dz).length() * v.size <= w:
							var g := k / 6.0
							var c := Color(0.5025, 0.366, 0.2115).lerp(Color(0.8, 0.74, 0.56), g)
							v.put(c0 + Vector3i(dx, dy, dz), c, Color(0.6175, 0.44, 0.6375).lerp(Color(1.0, 0.95, 0.85), g), 0.08)
	v.build(parent)


func _front(v) -> Dictionary:   # Vector2i -> the z of the block nearest you
	var f := {}
	for c in v.cells:
		var k := Vector2i(c.x, c.y)
		if not f.has(k) or c.z < f[k]:
			f[k] = c.z
	return f


func _skull(head: Node3D) -> void:
	var v = VOX.new(SKC, 3)
	_fill(v, Vector3(-1.05, -0.95, -1.15), Vector3(1.05, 1.45, 1.25), _skull_d, Vector3.ZERO)
	var f := _front(v)
	_traces(v, f)
	if not spec.pour in ["strings", "dry"]:
		_tears(v, f)
	v.build(head)
	# nothing behind the teeth but dark
	var th = VOX.new(0.06, 6)
	for x in range(-7, 8):
		for y in range(-22, -9):
			for z in range(-4, 2):
				if Vector2(x / 7.5, (y + 15.0) / 7.0).length() < 1.0:
					th.put(Vector3i(x, y, z), Color(0.012, 0.008, 0.008), Color(0.03, 0.0, 0.03), 0.0)
	th.build(head)
	_teeth(head, -0.68 if spec.has("old") else -0.6, -1.0, Vector3.ZERO)
	# eyes: a coal a long way back in the socket
	for side in [-1.0, 1.0]:
		var e = VOX.new(0.03, 5)
		var big := 0.075 if spec.pour == "strings" and side > 0.0 else 0.085
		for x in range(-6, 7):
			for y in range(-6, 7):
				for z in range(-6, 7):
					var r := Vector3(x, y, z).length() * 0.03
					if r < big:
						var hot: Color = (spec.eye as Color).lerp(Color.WHITE, 0.65 if Vector2(x, y).length() * 0.03 < big * 0.5 else 0.0)
						e.put(Vector3i(x, y, z), Color(0.22, 0.05, 0.05), hot, 2.2)
		e.build(head).position = Vector3(side * 0.36, 0.02, -0.62)
	var hinge := Vector3(0, -0.25, 0.0)
	var jaw := Node3D.new()
	jaw.position = hinge + spec.get("drop", Vector3.ZERO)
	jaw.rotation_degrees = Vector3(-spec.jaw, spec.slew, -spec.slew * 0.7)
	head.add_child(jaw)
	var j = VOX.new(SKC, 4)
	_fill(j, Vector3(-0.95, -1.4, -1.15) - hinge, Vector3(0.95, -0.05, 0.2) - hinge, _jaw_d, hinge)
	j.build(jaw)
	_teeth(jaw, -0.95, 1.0, hinge)


## Wiring crawling out of the sockets: hairline cracks sober.
func _traces(v, f: Dictionary) -> void:
	for i in 30:
		var side := 1 if i % 2 == 0 else -1
		var an := rng.randf_range(-0.6, 3.6)
		var c := Vector2i(roundi((side * 0.36 + cos(an) * 0.27 * side) / SKC), roundi((0.04 + sin(an) * 0.25) / SKC))
		var dir := Vector2i(side, 0) if rng.randf() < 0.5 else Vector2i(0, 1 if sin(an) > 0.0 else -1)
		var hue: Color = [RAIN[4], RAIN[0], RAIN[6], RAIN[2]][rng.randi() % 4]
		for s in rng.randi_range(5, 17):
			if f.has(c):
				v.put(Vector3i(c.x, c.y, f[c]), Color(0.34, 0.27, 0.18), hue, 0.9)
			if rng.randf() < 0.28:
				dir = Vector2i(dir.y, dir.x) if rng.randf() < 0.5 else Vector2i(side * absi(dir.y), absi(dir.x))
			c += dir


## Paint out of the bottom of each socket, down the cheek, then off the edge of it.
func _tears(v, f: Dictionary) -> void:
	for side in [-1, 1]:
		for k in 3:
			var x := roundi(side * (0.38 + k * 0.05) / SKC)
			var z := 0
			var hang := 0
			for s in 70 - k * 13:
				var y := roundi(-0.17 / SKC) - s
				if s == 6 + k * 2:
					x += side
				if f.has(Vector2i(x, y)) and hang == 0 and (s == 0 or absi(f[Vector2i(x, y)] - z) < 5):
					z = f[Vector2i(x, y)]
				else:
					hang += 1
				if hang > 12 and (hang / 3) % 3 == 0:
					continue
				v.put(Vector3i(x, y, z - 1), SLUDGE, _rain(s * 0.022 + k * 0.3), 1.0)


# ---------------------------------------------------------------- cloth

func _cloth(v, c: Vector3i, fold: float, inside: bool) -> void:
	var k := clampf(0.5 + fold * 0.5, 0.0, 1.0)
	if inside:
		v.put(c, Color(0.02, 0.018, 0.018), Color(0.03, 0.01, 0.05), 0.0)
	else:
		v.put(c, Color(0.035, 0.034, 0.037).lerp(Color(0.24, 0.24, 0.27), k * k), Color(0.02, 0.015, 0.05).lerp(Color(0.27, 0.23, 0.38), k * k), 0.0)


func _hood(head: Node3D) -> void:
	var v = VOX.new(0.062, 12)
	var r: Vector3 = spec.hood
	for x in range(-28, 29):
		for y in range(-32, 46):
			for z in range(-34, 34):
				var c := Vector3i(x, y, z)
				var p := Vector3(c) * 0.062
				var lift: float = spec.peak * exp(-pow(p.x / 0.55, 2.0)) * smoothstep(0.3, 1.8, p.y)
				var q := Vector3(p.x, p.y - 0.08 - lift, -p.z + 0.12)
				if q.y < 0.0:
					q.x *= 1.0 + q.y * 0.12   # hangs out wide at the bottom
				var a := atan2(q.x, q.y + 0.6)
				var fold := sin(a * 11.0 + q.z * 2.4 + ns.get_noise_3dv(p * 0.8) * 3.0)
				var d := (q / r).length() - fold * 0.022
				if d > 1.0 or d < 0.87:
					continue
				# the face hole: open at the bottom, with a rolled edge
				var o := Vector2(p.x / 0.98, (p.y + 0.35) / (1.45 + spec.peak * 0.25)).length() if p.y > -0.35 else absf(p.x) / 0.98
				o += ns.get_noise_2d(p.y * 2.0, p.x * 2.0) * 0.12
				if q.z > 0.25 and o < 1.0:
					continue
				if spec.holes > 0.0 and d > 0.95 and ns.get_noise_3dv(p * 1.9) > 0.4:
					continue
				_cloth(v, c, 0.95 if q.z > 0.25 and o < 1.1 else fold, d < 0.93)
	v.build(head).name = "Hood"


func _robe(root: Node3D) -> void:
	var cell := 0.13
	var v = VOX.new(cell, 14)
	var tall: float = spec.tall
	var wide: float = spec.wide
	var lean: float = spec.head.z * 0.75
	for y in range(0, ceili(tall / cell) + 1):
		var t := y * cell / tall
		var w := wide * (1.0 - pow(t, 5.0) * 0.72) * lerpf(1.0, 0.86, t)
		var dp := 1.75 * (1.0 - pow(t, 5.0) * 0.45)
		var mid := Vector2(spec.head.x * t * t, lean * t * t)
		for x in range(-38, 39):
			for z in range(-26, 24):
				var p := Vector2(x, z) * cell - mid
				var q := p / Vector2(w, dp)
				var r := q.length()
				if r > 1.2 or r < 0.72:
					continue
				# open down the front under the jaw, nothing in there but dark
				var gape: float = 1.3 * smoothstep(0.32, 0.95, t) if spec.pour != "strings" else 0.95 * smoothstep(0.45, 0.95, t)
				var off := absf(p.x)
				if q.y < 0.0 and off < gape:
					continue
				var a := atan2(q.x, -q.y)
				var amp := lerpf(0.09, 0.025, t)
				var fold := sin(a * 13.0 + ns.get_noise_2d(a * 1.5, t * 1.7) * 5.0) * 0.7 + sin(a * 29.0 + t * 4.0) * 0.3
				if r > 1.0 + fold * amp:
					continue
				var hole: bool = spec.holes > 0.0 and ns.get_noise_3d(x * 0.16, y * 0.11, z * 0.16) > 0.32 and r > 0.88
				if hole or (y < 5 and rng.randf() < 0.12):
					continue
				_cloth(v, Vector3i(x, y, z), 0.9 if q.y < 0.0 and gape > 0.1 and off < gape + 0.16 else fold, r < 0.86)
	v.build(root)


## A sleeve coming out of the robe and a bone hand planted on the floor.
func _hand(root: Node3D, side: float) -> void:
	var wr := Vector3(side * 2.55, 1.05, -2.5 if not spec.pour in ["mix", "dry"] else (-3.3 if side > 0.0 else -2.3))
	var sh := Vector3(side * 2.5, spec.tall * 0.72, -0.4)
	var el := Vector3(side * 3.5, 2.3, -1.2)
	var s = VOX.new(0.13, 21)
	var pts := []
	for i in 26:
		var t := i / 25.0
		pts.append(sh.lerp(el, t).lerp(el.lerp(wr, t), t))
	for i in pts.size():
		var rad := lerpf(1.0, 0.62, i / 25.0) + 0.16 * smoothstep(0.75, 1.0, i / 25.0)
		var n := ceili(rad * 1.2 / 0.13)
		var c0 := Vector3i((pts[i] / 0.13).round())
		for x in range(-n, n + 1):
			for y in range(-n, n + 1):
				for z in range(-n, n + 1):
					var o := Vector3(x, y, z) * 0.13
					var fold := sin(atan2(o.x, o.z) * 7.0 + i * 0.12)
					if o.length() < rad * (1.0 + fold * 0.07) and c0.y + y >= 0:
						_cloth(s, c0 + Vector3i(x, y, z), fold, i > 23 and o.length() < rad * 0.75)
	s.build(root)
	var h = VOX.new(0.07, 22)
	var lines := [[wr + Vector3(0, 0.25, 0.4), wr + Vector3(0, -0.15, -0.55), 0.2, 0.17]]
	for i in 4:
		var sp := (i - 1.5) * 0.27
		var k0 := wr + Vector3(sp * 0.7, -0.2, -0.6)
		var k1 := wr + Vector3(sp * 1.5, 0.05 - absf(sp) * 0.3, -1.15)
		var k2 := wr + Vector3(sp * 2.0, -0.45, -1.65)
		var k3 := wr + Vector3(sp * 2.15, -1.0, -1.8 + absf(sp) * 0.3)
		lines.append_array([[wr + Vector3(sp * 0.4, -0.1, -0.3), k0, 0.1, 0.12], [k0, k1, 0.12, 0.1], [k1, k2, 0.13, 0.085], [k2, k3, 0.11, 0.05]])
	lines.append_array([[wr + Vector3(-side * 0.15, -0.1, -0.2), wr + Vector3(-side * 0.7, -0.35, -0.6), 0.13, 0.11], [wr + Vector3(-side * 0.7, -0.35, -0.6), wr + Vector3(-side * 0.85, -1.0, -1.0), 0.12, 0.05]])
	for l in lines:
		var n := ceili((l[0] as Vector3).distance_to(l[1]) / 0.04)
		for i in n + 1:
			var p: Vector3 = (l[0] as Vector3).lerp(l[1], float(i) / n)
			var rad := lerpf(l[2], l[3], float(i) / n)
			var c0 := Vector3i((p / 0.07).round())
			for x in range(-3, 4):
				for y in range(-3, 4):
					for z in range(-3, 4):
						if Vector3(x, y, z).length() * 0.07 <= rad and c0.y + y >= 0:
							_bone(h, c0 + Vector3i(x, y, z), 0.45 if i < 2 else 0.05)
	h.build(root)


# ---------------------------------------------------------------- paint

func _pour(root: Node3D, head: Node3D) -> void:
	var v = VOX.new(0.075, 30)
	var kind: String = spec.pour
	var strands := []   # x in the mouth, half width, how far down (1 = floor), depth
	if kind == "flood":
		strands = [[0.0, 0.27, 1.0, 0.18], [-0.27, 0.04, 0.8, 0.04], [0.29, 0.04, 0.9, 0.04], [-0.36, 0.04, 0.45, 0.04], [0.38, 0.04, 0.6, 0.04]]
	elif kind == "slab":
		strands = [[0.08, 0.3, 1.0, 0.13], [-0.22, 0.04, 0.7, 0.04], [0.33, 0.04, 0.8, 0.04], [0.4, 0.04, 0.5, 0.04]]
	elif kind == "dry":
		strands = [[0.16, 0.02, 0.34, 0.02], [-0.1, 0.02, 0.12, 0.02], [0.3, 0.02, 0.2, 0.02]]
	elif kind == "mix":
		strands = [[0.12, 0.2, 1.0, 0.13], [-0.18, 0.02, 0.7, 0.02], [-0.33, 0.02, 1.0, 0.02], [0.42, 0.02, 0.6, 0.02]]
	else:
		for i in 7:
			var x := (i - 3) * 0.125
			strands.append([x, 0.05, 1.0 if i % 2 == 1 else rng.randf_range(0.3, 0.8), 0.05])
	var land := Vector3.ZERO
	for s in strands:
		var p0: Vector3 = head.transform * Vector3(s[0], -1.0 if kind == "dry" else -1.0, -0.4 if kind == "mix" else -0.84 if kind == "dry" else -0.5 if kind != "strings" else -0.84 + s[0] * s[0] * 0.8)
		var out: Vector3 = (head.basis * Vector3(0, 0, -1)).normalized() * Vector3(1, 0, 1)
		var throw := 0.8 if kind == "mix" else 0.1 if kind == "dry" else 0.6 if kind != "strings" else 0.5
		var y := p0.y
		var lost := 0
		while y > 0.0:
			var fall := (p0.y - y) / p0.y
			if fall > s[2]:
				break
			var at := p0 + out * throw * minf(1.0, sqrt(fall * 2.5))
			at.y = y
			var w: float = s[1]
			if kind == "strings":   # thick at the teeth, a thread, then flaring at the floor
				w = lerpf(0.1, 0.035, smoothstep(0.0, 0.1, fall)) + 0.4 * pow(fall, 14.0)
			else:
				w *= (1.0 + 0.16 * sin(y * 3.0 + s[0] * 20.0)) * lerpf(0.55 if kind == "mix" else 0.8, 1.35, smoothstep(0.12, 0.6, fall))
			var nx := ceili(w / 0.075) if kind != "strings" and s[1] > 0.03 else roundi(w / 0.075)
			var nz := ceili(s[3] / 0.075) if kind != "strings" and s[1] > 0.03 else mini(nx, 2)
			for x in range(-nx, nx + 1):
				# columns let go at different heights, and what's below falls in chunks
				var let := 0.45 + 0.5 * absf(ns.get_noise_2d(x * 0.9 + s[0] * 50.0, 3.0))
				var gap: bool = kind != "strings" and fall > let and absi(x) > nx * 0.5 and ns.get_noise_2d(x * 5.0 + s[0] * 9.0, floorf(y * 2.5) * 3.0) > -0.1
				if gap:
					continue
				for z in range(-nz, nz + 1):
					if Vector2(float(x) / (nx + 0.3), float(z) / (nz + 0.3)).length() > 1.0:
						continue
					var c := Vector3i((at / 0.075).round()) + Vector3i(x, 0, z)
					var hue: float
					if kind == "strings":
						hue = 0.0 + clampf((s[0] + 0.42) / 0.98, 0.0, 0.8)
					elif kind == "slab" or kind == "mix":
						hue = c.x * 0.055 + ns.get_noise_2d(c.x * 0.13, y * 0.7) * 0.5 + y * 0.1
					else:
						hue = ns.get_noise_2d(c.x * 0.16, y * 0.55) * 1.1 + y * 0.13
					var k := 0.8 + 0.35 * ns.get_noise_2d(c.x * 0.5, y * 1.5)
					v.put(c, SLUDGE * k, _rain(hue), 0.85)
			y -= 0.07
		if s[2] >= 1.0 or kind == "dry":
			land = p0 + out * throw
	land.y = 0.0
	# the pool, with arms thrown out of it
	var big: float = {"flood": 2.3, "slab": 1.9, "mix": 2.0, "dry": 0.8, "strings": 1.5}[kind]
	var arms: float = {"flood": 0.5, "slab": 0.35, "mix": 1.7, "dry": 0.5, "strings": 2.6}[kind]
	for x in range(-75, 76):
		for z in range(-50, 51):
			var p := Vector2(x, z) * 0.075
			var a := p.angle()
			var r := p.length()
			var arm := pow(absf(ns.get_noise_2d(cos(a) * 3.0 + 7.0, sin(a) * 3.0)) * 1.5, 2.5) * 2.0
			var edge := big * (0.75 + ns.get_noise_2d(cos(a) * 1.3, sin(a) * 1.3) * 0.5) + minf(arm, 1.0) * arms
			if r > edge:
				if not (r < edge + 1.6 and ns.get_noise_2d(x * 0.35, z * 0.35) > 0.62):
					continue
			var hue := clampf(0.4 + p.x * 0.2, 0.0, 0.8) + ns.get_noise_2d(p.x * 1.2, p.y * 1.2) * 0.12 if kind == "strings" else r * 0.3 + ns.get_noise_2d(p.x * 0.8, p.y * 0.8) * 0.8
			var up := 1 + int(6.0 * exp(-r * r * 9.0)) if kind == "strings" else 1
			for y in up:
				v.put(Vector3i((land / 0.075).round()) + Vector3i(x, y, z), SLUDGE * (0.7 + 0.3 * ns.get_noise_2d(p.x * 2.0, p.y * 2.0)), _rain(hue), 0.7)
	# loose pixels round it
	for i in 0 if kind == "dry" else 80 if kind != "strings" else 35:
		var c := Vector3(land.x + rng.randfn(0.0, 0.55), rng.randf_range(0.2, spec.head.y - 0.6), land.z + rng.randf_range(-0.2, 0.5))
		var b := Vector3i((c / 0.075).round())
		var hue := rng.randf() if kind != "strings" else clampf(0.4 + (c.x - land.x) * 0.3, 0.0, 0.8)
		for dy in rng.randi_range(1, 3):
			v.put(b + Vector3i(0, dy, 0), SLUDGE, _rain(hue), 1.0)
	v.build(root)
