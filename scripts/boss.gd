extends Node3D
## FUNGAL ROACH BEHEMOTH. Shoot off every big mushroom and both eyes and it dies.
## One continuous fight: it stalks you, snaps its jaws, spits spores from whatever
## mushrooms it has left, and sheds small roaches.

const PART := preload("res://scripts/boss_part.gd")
const GLITCH := preload("res://shaders/glitch.gdshader")
const FUNGUS := preload("res://shaders/fungus.gdshader")
const VOX := preload("res://scripts/voxels.gd")

const TITLE := "FUNGAL ROACH BEHEMOTH"
const WALK := 3.7
const CHARGE := 4.6         # when you're across the room. you can always walk away from it
const TURN := 1.35
const STAGGER := 0.5        # how long losing a mushroom or an eye stops it
const STAND := 2.35
const ROAM := 7.3           # how far its middle gets from the middle of the room, each way. its jaws reach the corners from there
const FEMUR := 2.4
const TIBIA := 3.2
const BITE_REACH := 4.3
const BITE_WINDUP := 0.9
const SPIT_WINDUP := 1.0
const STOMP_WINDUP := 0.75
const STOMP_REACH := 6.0    # you can get out of this one if you go when it rears up

var arena := Vector3.ZERO
var awake := false
var dead := false
var state := "sleep"        # sleep, rise, walk, bite_wind, bite, spit_wind, stomp_wind, stomp, stagger, dead
var st := 0.0
var t := 0.0
var bite_cd := 1.5
var spit_cd := 0.6
var stomp_cd := 1.5
var brood_cd := 0.3
var crush_cd := 0.0
var total := 1.0
var told_shell := false
var drops := 0
var opened := false

var body: Node3D
var head: Node3D
var jaws: Array = []        # [pivot, side]
var feelers: Array = []     # [segment, side, index]
var legs: Array = []
var weak: Array = []
var jaw_open := 0.2
var head_z := 0.0
var flinch := 0.0


func _ready() -> void:
	body = Node3D.new()
	body.position.y = 1.0
	add_child(body)
	var t0 := Time.get_ticks_msec()
	_build_body()
	_build_head()
	_build_legs()
	print("[Info] roach built in %d ms" % (Time.get_ticks_msec() - t0))
	var loops := floori((G.floor_num - 1) / 4.0)
	total = 0.0
	for p in weak:
		p.hp *= 1.0 + 0.4 * loops
		p.max_hp = p.hp
		total += p.hp
	G.main.boss = self


# ---------------------------------------------------------------- model

func _chitin(real: Color, neon: Color, glow := 0.35) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GLITCH
	m.set_shader_parameter("color", neon)
	m.set_shader_parameter("real_color", real)
	m.set_shader_parameter("glow", glow)
	return m


func _fungus(real: Color, neon: Color, gills := 0.0, spots := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FUNGUS
	m.set_shader_parameter("real_color", real)
	m.set_shader_parameter("color", neon)
	m.set_shader_parameter("gills", gills)
	m.set_shader_parameter("spots", spots)
	m.set_shader_parameter("wobble", 0.0)   # targets must be where they look like they are
	return m


func _plain(c: Color, rough := 0.7) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	parent.add_child(mi)
	return mi


func _sph(r: float, h: float, hemi := false) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = h
	s.is_hemisphere = hemi
	s.radial_segments = 20
	s.rings = 10
	return s


func _cyl(rt: float, rb: float, h: float, segs := 10) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return c


func _part(parent: Node3D, pos: Vector3, kind: String, r: float, hp := 0.0) -> AnimatableBody3D:
	var p = PART.new()
	p.boss = self
	p.kind = kind
	p.weak = hp > 0.0
	p.hp = hp
	p.position = pos
	p.add_sphere(r)
	parent.add_child(p)
	if p.weak:
		p.add_to_group("boss_weak")
		weak.append(p)
	return p


# The Brood Mother, out of blocks: a swollen back half split open and packed with eggs, little ones
# riding on it, toadstools pushing out of the cracks. Sober they're real toadstools; high they're pastel
# neon lit from inside (voxel_glow.gdshader). Positions are in the body's space, its middle at 0.

const SHELL_V := 0.075
const CAP_V := 0.06
const FINE_V := 0.04
const CHITIN := [[Color(0.17, 0.085, 0.05), Color(0.14, 0.07, 0.045), Color(0.21, 0.11, 0.06)]]
const CHITIN2 := [[Color(0.26, 0.13, 0.07), Color(0.24, 0.12, 0.06)]]
const SEAM := [[Color(0.07, 0.035, 0.025)]]
const BELLY := [[Color(0.1, 0.055, 0.04), Color(0.12, 0.065, 0.045)]]
const LEG := [[Color(0.2, 0.1, 0.06), Color(0.17, 0.085, 0.05)]]
const THORN := [[Color(0.5, 0.38, 0.2)]]
const EYE := [[Color(0.5, 0.03, 0.02), Color(0.42, 0.02, 0.02)]]
const EYERIM := [[Color(0.12, 0.2, 0.08)]]
const SHINE := [[Color(0.95, 0.85, 0.8)]]
const MEAT := [[Color(0.34, 0.12, 0.12), Color(0.3, 0.1, 0.1)]]
const TOOTH := [[Color(0.75, 0.69, 0.53), Color(0.68, 0.6, 0.45)]]
const SLIME := [[Color(0.2, 0.24, 0.1), Color(0.17, 0.2, 0.08)]]
const EGG := [[Color(0.78, 0.72, 0.55), Color(0.72, 0.66, 0.5)]]
# what each part is when high: neon colour, alpha how much it glows
const N_CHITIN := Color(0.32, 0.05, 0.045, 0.1)
const N_CHITIN2 := Color(0.42, 0.08, 0.05, 0.1)
const N_SEAM := Color(0.5, 0.06, 0.45, 0.4)
const N_BELLY := Color(0.22, 0.04, 0.2, 0.06)
const N_LEG := Color(0.36, 0.05, 0.1, 0.1)
const N_THORN := Color(1.0, 0.6, 0.12, 0.5)
const N_EYE := Color(1.0, 0.08, 0.05, 0.75)
const N_EYERIM := Color(0.25, 1.0, 0.35, 0.6)
const N_SHINE := Color(1, 1, 1, 1.0)
const N_MEAT := Color(1.0, 0.2, 0.5, 0.25)
const N_TOOTH := Color(1.0, 0.95, 0.8, 0.3)
const N_SLIME := Color(0.35, 1.0, 0.45, 0.7)
const N_EGG := Color(1.0, 0.97, 0.65, 0.75)
const VIOLET := Color(0.62, 0.2, 1.0)
const CYAN := Color(0.15, 0.85, 1.0)
const PINK := Color(1.0, 0.3, 0.8)
const LIME := Color(0.55, 1.0, 0.3)
const BLUE := Color(0.3, 0.45, 1.0)


func _partner(h: Color) -> Color:
	if h == VIOLET: return PINK
	if h == CYAN: return VIOLET
	if h == PINK: return CYAN
	if h == LIME: return CYAN
	return PINK


## Catmull-Rom through the points, n steps between each pair.
func _spline(pts: Array, n: int) -> Array:
	var out := []
	for i in pts.size() - 1:
		var p0: Vector3 = pts[maxi(0, i - 1)]
		var p1: Vector3 = pts[i]
		var p2: Vector3 = pts[i + 1]
		var p3: Vector3 = pts[mini(pts.size() - 1, i + 2)]
		for k in n:
			var t := float(k) / n
			out.append(0.5 * (2.0 * p1 + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t * t * t))
	out.append(pts[-1])
	return out


func _build_body() -> void:
	var v := VOX.new(SHELL_V, 81)
	v.tint = N_CHITIN
	v.ball(Vector3(0, 0, -0.6), Vector3(1.7, 1.15, 1.6), CHITIN, 0.1)
	v.tint = N_CHITIN2
	v.ball(Vector3(0, 0.2, 2.0), Vector3(2.2, 1.6, 2.4), CHITIN2, 0.12)
	v.tint = N_BELLY
	# dark seams between the back plates, and the belly
	var zs := [-1.5, -0.5, 0.5, 1.4, 2.3, 3.2]
	var hit := []
	for c in v.cells:
		var z: float = c.z * SHELL_V
		if c.y * SHELL_V < -0.9:
			v.cells[c] = v._pick(c, BELLY)
		elif c.y * SHELL_V > -0.2:
			for z0 in zs:
				if absf(z - z0) < SHELL_V * 0.6:
					hit.append(c)
					break
	v.tint = N_SEAM
	var gone := hit.filter(func(c): return not v.cells.has(c + Vector3i.UP) or not v.cells.has(c + Vector3i.RIGHT) or not v.cells.has(c + Vector3i.LEFT))
	for c in gone:
		v.cells.erase(c)
	for c in hit:
		if v.cells.has(c):
			v.cells[c] = v._pick(c, SEAM)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# three splits down the back half, eggs bulging through
	var f := VOX.new(FINE_V, 82)
	f.tint = N_EGG
	for cx in [-0.9, 0.9, 0.0]:
		v.carve_tube([Vector3(cx * 0.6, 1.55, 0.6), Vector3(cx, 1.4, 2.0), Vector3(cx * 0.8, 1.0, 3.4)], 0.32, 0.22)
		var a := Vector3(cx * 0.6, 1.25, 0.6)
		var b := Vector3(cx, 1.15, 2.0)
		var c := Vector3(cx * 0.8, 0.75, 3.4)
		for i in 14:
			var t := i / 13.0
			var p := a.lerp(b, minf(1.0, t * 2.0)).lerp(c, maxf(0.0, t * 2.0 - 1.0))
			f.ball(p + Vector3((rng.randf() - 0.5) * 0.25, (rng.randf() - 0.3) * 0.15, (rng.randf() - 0.5) * 0.15), Vector3(0.13, 0.1, 0.17), EGG)
	var sl := VOX.new(SHELL_V, 83)
	sl.tint = N_SLIME
	for i in 20:
		var a := rng.randf_range(-1.2, 1.2)
		var z := rng.randf_range(-1.26, 2.26)
		sl.ball(Vector3(sin(a) * 1.71, cos(a) * 1.1, z), Vector3.ONE * rng.randf_range(0.12, 0.3), SLIME)
	# passengers
	var rider := VOX.new(FINE_V, 88)
	rider.tint = N_CHITIN2
	f.build(body)   # the eggs
	f = rider
	_tiny(f, Vector3(-0.5, 1.55, 1.6), 0.4, 1.0)
	_tiny(f, Vector3(0.7, 1.5, 2.6), -0.9, 0.9)
	_tiny(f, Vector3(0.2, 1.15, 0.2), 2.6, 0.85)
	_tiny(f, Vector3(-1.6, 0.6, 2.4), 1.6, 0.9)
	# a crowd of small toadstools in the cracks (not targets: the shell takes those shots)
	var g := VOX.new(CAP_V, 84)
	var crowd := [CYAN, PINK, LIME, VIOLET, BLUE]
	var shapes := ["dome", "bell", "umbrella"]
	for i in 22:
		var ca := rng.randf_range(-1.3, 1.3)
		var cz := rng.randf_range(-1.6, 3.0)
		var back := cz > 0.2
		var base := Vector3(sin(ca) * 1.75 * (1.2 if back else 1.0), cos(ca) * 1.2 * (1.3 if back else 1.0) + (0.2 if back else 0.0), cz)
		var dir := Vector3(sin(ca) * 0.9 + rng.randf_range(-0.2, 0.2), 1.0, rng.randf_range(-0.25, 0.25))
		var o := {"shape": shapes[i % 3], "tall": rng.randf_range(1.3, 2.1), "spots": 2 + i % 3, "seed": i}
		_shroom_fill(_shroom_geo(base, dir, rng.randf_range(0.28, 0.6), o), g, Vector3.ZERO, g, Vector3.ZERO, crowd[i % 5], o)
	v.build(body)
	sl.build(body)
	rider.build(body)
	g.build(body)
	var sh := _part(body, Vector3(0, 0, 1.3), "shell", 1.25)
	sh.add_sphere(1.05, Vector3(0, -0.05, 1.5))
	sh.add_sphere(1.15, Vector3(0, 0, -1.2))
	sh.add_sphere(0.9, Vector3(0, 0, -2.5))
	sh.add_sphere(1.35, Vector3(0, 0.3, 0.9))
	sh.add_sphere(1.2, Vector3(0, 0.1, 2.6))
	# the big ones: these are what you shoot off
	_cap(Vector3(0.0, 1.05, -0.5), Vector3(0, 1, -0.15), 1.45, VIOLET, {"shape": "umbrella"}, 200.0)
	_cap(Vector3(-1.35, 0.9, 1.0), Vector3(-0.6, 1, 0), 1.05, CYAN, {"shape": "dome"}, 200.0)
	_cap(Vector3(1.4, 0.95, 1.2), Vector3(0.6, 1, 0.1), 1.1, PINK, {"shape": "bell"}, 200.0)
	_cap(Vector3(-1.2, 0.9, 3.2), Vector3(-0.4, 1, 0.5), 0.95, LIME, {"shape": "bell"}, 200.0)
	_cap(Vector3(1.15, 0.85, 3.3), Vector3(0.4, 1, 0.5), 0.95, PINK, {"shape": "dome"}, 200.0)
	_cap(Vector3(-0.6, 1.25, -1.2), Vector3(-0.5, 1, -0.6), 0.7, BLUE, {"shape": "umbrella", "tall": 1.5}, 140.0)


## A small roach, riding.
func _tiny(f: VOX, at: Vector3, yaw: float, k: float) -> void:
	var T := func(p: Vector3) -> Vector3: return at + p.rotated(Vector3.UP, yaw) * k
	var C2 := CHITIN2
	f.ball(T.call(Vector3(0, 0.25, 0.1)), Vector3(0.3, 0.17, 0.5) * k, C2)
	f.ball(T.call(Vector3(0, 0.22, -0.45)), Vector3(0.2, 0.13, 0.16) * k, CHITIN)
	for i in 3:
		for sd in [-1.0, 1.0]:
			f.tube([T.call(Vector3(sd * 0.2, 0.2, -0.25 + i * 0.3)), T.call(Vector3(sd * 0.55, 0.0, -0.35 + i * 0.4))], 0.04, 0.03, LEG)
	for sd in [-1.0, 1.0]:
		f.tube([T.call(Vector3(sd * 0.08, 0.3, -0.58)), T.call(Vector3(sd * 0.35, 0.5, -1.1))], 0.03, 0.03, LEG)


## One of the big mushrooms: the stem stays on the body, the cap is the target and breaks off.
func _cap(base: Vector3, dir: Vector3, s: float, hue: Color, o: Dictionary, hp: float) -> void:
	var root := Node3D.new()
	root.position = base
	body.add_child(root)
	var geo := _shroom_geo(Vector3.ZERO, dir, s, o)
	var at: Vector3 = geo["top"] + geo["up"] * geo["hc"] * 0.35
	var p := _part(root, at, "cap", geo["r"] * 0.95, hp)
	var vis := Node3D.new()
	p.add_child(vis)
	p.vis = vis
	var sv := VOX.new(CAP_V, 90 + weak.size())
	var cv := VOX.new(CAP_V, 100 + weak.size())
	_shroom_fill(geo, sv, Vector3.ZERO, cv, at, hue, o)
	sv.build(root)
	p.geo.append(cv.build(vis))


## The shape of a mushroom: dome, umbrella or bell, standing on base and leaning along dir.
func _shroom_geo(base: Vector3, dir: Vector3, s: float, o: Dictionary) -> Dictionary:
	var shape: String = o.get("shape", "dome")
	var up := dir.normalized()
	var ref := Vector3.RIGHT if absf(up.y) > 0.9 else Vector3.UP
	var rt := ref.cross(up).normalized()
	var fw := up.cross(rt)
	var tall: float = o.get("tall", 1.2)
	var L := tall * s * (1.25 if shape == "umbrella" else 0.9 if shape == "bell" else 1.0)
	var bend := 0.12 * s
	return {"shape": shape, "s": s, "base": base, "up": up, "rt": rt, "fw": fw, "l": L, "bend": bend,
		"r": s * (0.92 if shape == "umbrella" else 0.62 if shape == "bell" else 0.85),
		"hc": s * (0.42 if shape == "umbrella" else 0.85 if shape == "bell" else 0.5),
		"top": base + up * L + rt * bend * sin(PI)}


func _profile(shape: String, hc: float, q: float) -> Vector2:   # bottom and top of the cap over the stem top, q 0 middle .. 1 rim
	if shape == "umbrella":
		var tp := hc * sqrt(maxf(0.0, 1.0 - q * q)) * 0.85 + hc * 0.25 * pow(q, 6.0)
		return Vector2(tp - hc * (0.55 * (1.0 - q) + 0.22), tp)
	if shape == "bell":
		return Vector2(hc * 0.62 * (1.0 - pow(q, 1.4)) - hc * 0.12, hc * pow(maxf(0.0, 1.0 - pow(q, 1.7)), 0.65))
	return Vector2(hc * 0.32 * (1.0 - q * q) - hc * 0.1, hc * pow(maxf(0.0, 1.0 - q * q), 0.62))


## Fill the stem into sv and the cap into cv. so and co: where each grid's 0 sits in the mushroom's space.
## Sober a real toadstool: rusty orange paling to the middle, cream spots and gills, an off-white stem.
## High: a pale glowing middle shading to a deep rim, glowing spots and veins in a second colour,
## striped glowing gills, a pale glowing stem.
func _shroom_fill(geo: Dictionary, sv: VOX, so: Vector3, cv: VOX, co: Vector3, hue: Color, o: Dictionary) -> void:
	var shape: String = geo["shape"]
	var s: float = geo["s"]
	var base: Vector3 = geo["base"]
	var up: Vector3 = geo["up"]
	var rt: Vector3 = geo["rt"]
	var fw: Vector3 = geo["fw"]
	var L: float = geo["l"]
	var R: float = geo["r"]
	var hc: float = geo["hc"]
	var bend: float = geo["bend"]
	var top: Vector3 = geo["top"]
	var hue2: Color = o.get("hue2", _partner(hue))
	var pale := hue.lerp(Color.WHITE, 0.38)
	var stem_n := hue.lerp(Color.WHITE, 0.6)
	var gill_n := hue2.lerp(Color.WHITE, 0.4)
	var r1 := (0.11 if shape == "bell" else 0.14) * s + 0.03
	var r0 := r1 * 1.35
	# stem: fat at the foot, a slight curve, a skirt under the cap on umbrellas
	var z := sv.size
	var pad := r0 * 1.8
	var lo := Vector3i(((base.min(top) - Vector3.ONE * pad - so) / z).floor())
	var hi := Vector3i(((base.max(top) + Vector3.ONE * pad - so) / z).ceil())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for w in range(lo.z, hi.z + 1):
				var p := Vector3(x, y, w) * z + so
				var u := (p - base).dot(up)
				if u < -0.02 or u > L:
					continue
				var off := p - (base + up * u + rt * bend * sin(PI * minf(1.0, u / L)))
				var rr := (off - up * off.dot(up)).length()
				var t := u / L
				var r := r1 + (r0 - r1) * pow(1.0 - t, 3.0) * 1.6 + r1 * 0.15 * (1.0 - t)
				var skirt := r1 * 1.9 * (1.0 - absf(t - 0.78) / 0.035 * 0.5) if shape == "umbrella" and absf(t - 0.78) < 0.035 else 0.0
				if rr < maxf(r, skirt):
					var stripe := 0.9 + 0.1 * sin(atan2(off.dot(fw), off.dot(rt)) * 7.0)
					sv.put(Vector3i(x, y, w), Color(0.62, 0.57, 0.46).lerp(Color(0.84, 0.8, 0.7), t * stripe), stem_n.lerp(Color.WHITE, 0.15 + 0.25 * t), 0.55 + 0.2 * t)
	# cap
	var rng := RandomNumberGenerator.new()
	rng.seed = int(o.get("seed", 0)) * 131 + int(s * 1000.0) + int(absf(base.x) * 97.0 + absf(base.z) * 53.0)
	var lobes := 4 + rng.randi() % 3
	var ph := rng.randf() * TAU
	var spots := []
	var ns: int = o.get("spots", roundi(6 + s * 6))
	for i in ns:
		var q := sqrt(rng.randf()) * 0.85
		var a := rng.randf() * TAU
		var h := _profile(shape, hc, q).y
		spots.append([top + up * h + (rt * cos(a) + fw * sin(a)) * q * R, (0.07 + rng.randf() * 0.08) * s + 0.03])
	z = cv.size
	var c_lo := top + up * (-hc * 0.2)
	var c_hi := top + up * (hc * 1.1)
	pad = R * 1.15
	lo = Vector3i(((c_lo.min(c_hi) - Vector3.ONE * pad - co) / z).floor())
	hi = Vector3i(((c_lo.max(c_hi) + Vector3.ONE * pad - co) / z).ceil())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for w in range(lo.z, hi.z + 1):
				var p := Vector3(x, y, w) * z + co
				var d := p - top
				var u := d.dot(up)
				var flat := d - up * u
				var rr := flat.length()
				var ang := atan2(flat.dot(fw), flat.dot(rt))
				var re := R * (1.0 + 0.055 * sin(lobes * ang + ph) + 0.03 * sin(11.0 * ang))
				if rr > re:
					continue
				var q := rr / re
				var pr := _profile(shape, hc, q)
				if u < pr.x or u > pr.y:
					continue
				var c := Vector3i(x, y, w)
				var under := u - pr.x < z * 1.6 and q < 0.95
				var surf := pr.y - u < z * 2.2
				if under and not surf:   # gills: fine ribs
					var rib := 1.0 if sin(ang * 46.0) > 0.0 else 0.72
					cv.put(c, Color(0.74, 0.64, 0.5) * rib, gill_n * (0.75 + 0.25 * rib), 0.85)
					continue
				var done := false
				if surf:
					for sp in spots:
						if p.distance_to(sp[0]) < sp[1]:
							cv.put(c, Color(0.9, 0.85, 0.72), hue2.lerp(Color.WHITE, 0.45), 1.0)
							done = true
							break
					if not done and q > 0.22 and q < 0.9 and sin(ang * (lobes + 5) + q * 2.5 + ph) > 0.94:   # veins
						cv.put(c, Color(0.62, 0.3, 0.12), hue2.lerp(Color.WHITE, 0.3), 0.95)
						done = true
				if done:
					continue
				var t := pow(q, 1.4)
				var streak := 0.06 * sin(ang * 13.0 + q * 5.0)
				var neon := hue.lerp(hue2.lerp(Color.BLACK, 0.35), (q - 0.86) / 0.14 * 0.8) if q > 0.86 else pale.lerp(hue, clampf(t + streak, 0.0, 1.0))
				var real := Color(0.78, 0.5, 0.22).lerp(Color(0.5, 0.16, 0.05), minf(1.0, t + streak + (0.2 if q > 0.9 else 0.0)))
				cv.put(c, real, neon, 0.42 + 0.3 * (1.0 - t))


func _build_head() -> void:
	head = Node3D.new()
	head.position = Vector3(0, 0.05, -2.45)
	body.add_child(head)
	var v := VOX.new(SHELL_V, 85)
	v.tint = N_CHITIN
	v.ball(Vector3(0, -0.2, -0.05), Vector3(1.15, 0.9, 0.8), CHITIN, 0.08)
	v.tint = N_CHITIN2
	v.ball(Vector3(0, 0.35, 0.25), Vector3(1.45, 0.3, 0.85), CHITIN2, 0.05)   # the shield over the head
	v.build(head)
	_part(head, Vector3(0, -0.15, -0.1), "shell", 0.62)
	var f := VOX.new(FINE_V, 86)
	for sx in [-1.0, 1.0]:
		# one big wet eye a side (the target), a row of little ones over it
		var p := _part(head, Vector3(sx * 0.55, 0.05, -0.75), "eye", 0.46, 250.0)
		var vis := Node3D.new()
		p.add_child(vis)
		p.vis = vis
		var e := VOX.new(FINE_V, 87 + int(sx))
		var n := Vector3(sx * 0.45, 0.1, -1.0).normalized()
		e.tint = N_EYERIM
		e.ball(Vector3.ZERO, Vector3.ONE * 0.46, EYERIM)
		e.tint = N_EYE
		e.ball(n * 0.05, Vector3.ONE * 0.4, EYE)
		e.tint = N_SHINE
		var right := Vector3.UP.cross(n).normalized()
		var upv := n.cross(right).normalized()
		e.paint(n * 0.36 + upv * 0.18 - right * 0.14, Vector3.ONE * 0.1, SHINE)
		p.geo.append(e.build(vis))
		var cc := Vector3(sx * 0.35, 0.45, -0.7)
		var cn := Vector3(sx * 0.2, 0.6, -1.0).normalized()
		var cr := Vector3.UP.cross(cn).normalized()
		for j in 3:
			var q := cc + cr * (j - 1) * 0.18 - cn * (((j - 1) * 0.18) * ((j - 1) * 0.18) * 0.35)
			f.tint = N_EYERIM
			f.ball(q - cn * 0.03, Vector3.ONE * 0.13, EYERIM)
			f.tint = N_EYE
			f.ball(q + cn * 0.02, Vector3.ONE * 0.09, EYE)
		_jaw(sx)
		_feeler(sx)
	# a ring of fangs under the face
	f.tint = N_TOOTH
	for i in 7:
		var x := (i - 3) / 6.0 * 1.0
		var zz := -0.7 - cos(x * 2.2) * 0.25
		f.tube([Vector3(x, -0.7, zz), Vector3(x * 1.05, -0.7 - 0.45 * (0.7 + 0.3 * cos(x * 3.0)), zz - 0.06)], 0.08, 0.02, TOOTH)
	f.build(head)


## A hooked jaw with teeth down the inside. It swings on its pivot.
func _jaw(side: float) -> void:
	var k := 0.85
	var c := Vector3(0, -0.2, -0.2)
	var pts := [Vector3(side * 0.55, -0.45, -0.45), Vector3(side * 1.15, -0.6, -1.0), Vector3(side * 1.2, -0.65, -1.75), Vector3(side * 0.75, -0.6, -2.35), Vector3(side * 0.25, -0.55, -2.55)]
	var pivot := Node3D.new()
	pivot.position = c + pts[0] * k
	head.add_child(pivot)
	jaws.append([pivot, side])
	for i in pts.size():
		pts[i] = c + pts[i] * k - pivot.position
	var path := _spline(pts, 6)
	var v := VOX.new(0.045, 120 + int(side))
	v.tint = N_MEAT
	v.tube(path, 0.32 * k, 0.08 * k, MEAT)
	v.tint = N_TOOTH
	for i in range(2, path.size() - 3, 2):
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 2]
		var inward := (b - a).normalized().cross(Vector3(0, side, 0)).normalized()
		if inward.x * side > 0.0:
			inward = -inward
		var r := 0.32 * k * (1.0 - float(i) / path.size()) + 0.06
		var root := a + inward * r * 0.7
		v.tube([root, root + inward * (0.22 * k + 0.05) + Vector3(0, -0.06, 0)], 0.07, 0.03, TOOTH)
	v.build(pivot)


func _feeler(side: float) -> void:
	var at: Node3D = head
	for i in 10:
		var seg := Node3D.new()
		if i == 0:
			seg.position = Vector3(side * 0.35, 0.55, -0.5)
			seg.rotation = Vector3(0.95, -side * 0.6, 0)
		else:
			seg.position.z = -0.5
		at.add_child(seg)
		var r := 0.085 * (1.0 - i * 0.07)
		var v := VOX.new(0.035, 130 + i + int(side * 20.0))
		v.tint = N_LEG
		v.tube([Vector3.ZERO, Vector3(0, 0, -0.52)], r, r * 0.8, LEG)
		v.build(seg)
		feelers.append([seg, side, i])
		at = seg


func _build_legs() -> void:
	var hips := [Vector3(1.0, -0.2, -1.8), Vector3(1.15, -0.25, -0.6), Vector3(1.15, -0.25, 0.6)]
	var homes := [Vector3(3.0, 0, -3.0), Vector3(4.0, 0, 0.1), Vector3(3.3, 0, 3.4)]
	for i in 3:
		for side in [-1.0, 1.0]:
			var flip := Vector3(side, 1, 1)
			# each bone along its own y, hip (or knee) end at -y; _bone stretches it between the joints
			var femur := Node3D.new()
			add_child(femur)
			var fv := VOX.new(0.06, 140 + i * 2 + int(side))
			fv.tint = N_LEG
			fv.tube([Vector3(0, -FEMUR * 0.5, 0), Vector3(0, FEMUR * 0.5, 0)], 0.24, 0.16, LEG)
			fv.ball(Vector3(0, FEMUR * 0.5, 0), Vector3.ONE * 0.19, LEG)
			fv.build(femur)
			var tibia := Node3D.new()
			add_child(tibia)
			var tv := VOX.new(0.045, 150 + i * 2 + int(side))
			tv.tint = N_LEG
			tv.tube([Vector3(0, -TIBIA * 0.5, 0), Vector3(0, TIBIA * 0.5, 0)], 0.15, 0.05, LEG)
			tv.tint = N_THORN
			for k in 6:
				var y := -TIBIA * 0.5 + (k + 1) * TIBIA / 7.0
				var r := lerpf(0.15, 0.05, (k + 1) / 7.0)
				tv.tube([Vector3(r, y, 0), Vector3(r + 0.26, y - 0.12, 0)], 0.06, 0.025, THORN)
				tv.tube([Vector3(-r, y, 0), Vector3(-r - 0.19, y - 0.1, 0)], 0.05, 0.025, THORN)
			for e in [-1.0, 1.0]:
				tv.tube([Vector3(0, TIBIA * 0.5, 0), Vector3(e * 0.15, TIBIA * 0.5 + 0.05, -0.2 * e)], 0.06, 0.025, THORN)
			tv.build(tibia)
			legs.append({"hip": hips[i] * flip, "home": homes[i] * flip, "foot": Vector3.ZERO, "from": Vector3.ZERO, "to": Vector3.ZERO,
				"k": 1.0, "set": (i + (0 if side > 0.0 else 1)) % 2, "femur": femur, "tibia": tibia, "planted": false})


# ---------------------------------------------------------------- legs

func _bone(mi: Node3D, a: Vector3, b: Vector3, length: float) -> void:

	var y := b - a
	var l := maxf(y.length(), 0.01)
	y /= l
	var x := y.cross(Vector3.UP)
	x = x.normalized() if x.length() > 0.01 else Vector3.RIGHT
	mi.global_transform = Transform3D(Basis(x, y * (l / length), x.cross(y)), (a + b) * 0.5)


func _update_legs(dt: float) -> void:
	var moving := [false, false]
	for l in legs:
		if not l["planted"]:
			l["planted"] = true
			l["foot"] = to_global(l["home"])
		if l["k"] < 1.0:
			moving[l["set"]] = true
	for l in legs:
		var want: Vector3 = to_global(l["home"])
		if l["k"] >= 1.0:
			# three feet at a time, the way insects do it
			if not dead and not moving[1 - l["set"]] and l["foot"].distance_to(want) > 0.8:
				l["k"] = 0.0
				l["from"] = l["foot"]
				l["to"] = want + (want - l["foot"]).limit_length(0.8)
				moving[l["set"]] = true
		else:
			l["k"] = minf(1.0, l["k"] + dt / 0.26)
			l["foot"] = l["from"].lerp(l["to"], smoothstep(0.0, 1.0, l["k"])) + Vector3(0, sin(l["k"] * PI) * 0.9, 0)
			if l["k"] >= 1.0 and absf(l["home"].z) > 1.0 and l["home"].x > 0.0:
				G.play("stomp", l["foot"], -5.0, randf_range(0.85, 1.1))
		var h := body.to_global(l["hip"])
		var f: Vector3 = l["foot"]
		var to := f - h
		var d := clampf(to.length(), 1.0, FEMUR + TIBIA - 0.05)
		var dir := to.normalized()
		var up := (Vector3.UP - dir * dir.y).normalized()
		var ca := clampf((FEMUR * FEMUR + d * d - TIBIA * TIBIA) / (2.0 * FEMUR * d), -1.0, 1.0)
		var knee := h + dir * FEMUR * ca + up * FEMUR * sqrt(1.0 - ca * ca)
		_bone(l["femur"], h, knee, FEMUR)
		_bone(l["tibia"], knee, f, TIBIA)


# ---------------------------------------------------------------- getting shot

func health() -> float:
	var s := 0.0
	for p in weak:
		s += maxf(0.0, p.hp)
	return s / total


func living(kind: String) -> Array:
	return weak.filter(func(p): return p.kind == kind and p.hp > 0.0)


func part_hit(p, d: float) -> void:
	if dead:
		return
	if state == "sleep":
		_wake()
	if not p.weak or p.hp <= 0.0:
		G.play("ric", p.global_position, -8.0, 0.55)
		if not told_shell:
			told_shell = true
			G.main.hud.flash_msg("the shell eats bullets. go for the mushrooms and the eyes.")
		return
	p.hp -= d
	p.flash = 1.0
	flinch = 1.0
	G.play("hit", p.global_position, 2.0, 0.6)
	G.main.spawn_burst(p.global_position, _goo(p), 16, 6.0)
	if p.hp <= 0.0:
		_break(p)


func _goo(p) -> Color:
	var cap: bool = p.kind == "cap"
	var sober := Color(0.7, 0.4, 0.12) if cap else Color(0.45, 0.03, 0.02)
	return sober.lerp(Color(0.8, 0.3, 1.0) if cap else Color(1.0, 0.2, 0.1), clampf(G.fumes + G.trip, 0.0, 1.0))


func _break(p) -> void:
	p.collision_layer = 0
	p.remove_from_group("boss_weak")
	G.play("splat", p.global_position, 3.0)
	G.play("screech", head.global_position, -2.0, randf_range(0.9, 1.1))
	G.main.spawn_burst(p.global_position, _goo(p), 50, 9.0)
	G.main.shake(0.6)
	p.vis.queue_free()
	p.geo.clear()
	if p.kind == "eye":
		_mesh(_sph(0.34, 0.68), _plain(Color(0.04, 0.005, 0.005), 0.2), Vector3(0, 0, 0.14), p)
	_to("stagger")
	# something useful falls off, on your side of it
	var out: Vector3 = G.player.global_position - global_position
	out.y = 0.0
	var spot := _inside(global_position + out.normalized().rotated(Vector3.UP, randf_range(-0.6, 0.6)) * 5.5)
	G.main.spawn_pickup(["paint", "shroom"][drops % 2], Vector3(spot.x, 0, spot.z))
	drops += 1
	if living("cap").is_empty() and living("eye").is_empty():
		_die()


func _die() -> void:
	dead = true
	G.main.bullets_home = true
	_to("dead")
	G.kills += 1
	G.play("screech", head.global_position, 4.0, 0.6)
	G.main.shake(1.0)
	for e in G.main.enemies.duplicate():
		if is_instance_valid(e):
			e.take_damage(9999.0, Vector3.UP)


# ---------------------------------------------------------------- brain

func _to(s: String) -> void:
	state = s
	st = 0.0


func _wake() -> void:
	awake = true
	_to("rise")
	G.play("screech", head.global_position, 4.0, 0.8)
	G.main.shake(0.7)


func _physics_process(delta: float) -> void:
	if G.state != "play":
		return
	var p = G.player
	var dt: float = delta * (1.0 if dead else G.enemy_time_scale())
	t += dt
	st += dt
	flinch = maxf(0.0, flinch - dt * 4.0)
	var to: Vector3 = p.global_position - global_position
	to.y = 0.0
	var ang := wrapf(atan2(-to.x, -to.z) - rotation.y, -PI, PI)
	var stand := STAND
	var want_jaw := 0.15 + sin(t * 1.7) * 0.08
	var want_head := 0.0
	var squash := 0.0
	match state:
		"sleep":
			stand = 1.0 + sin(t * 1.2) * 0.05
			want_jaw = -0.1
			if t > 0.2:   # it was waiting for you
				_wake()
		"rise":
			want_jaw = 0.7
			if st > 0.8:
				_to("walk")
		"walk":
			bite_cd -= dt
			spit_cd -= dt
			brood_cd -= dt
			stomp_cd -= dt
			_turn(ang, TURN * dt)
			if to.length() > 4.5 and absf(ang) < 1.2:
				_step((CHARGE if to.length() > 8.0 else WALK) * dt)
			if bite_cd <= 0.0 and _in_jaws(p, 0.2):
				G.play("screech", head.global_position, -8.0, 1.5)
				_to("bite_wind")
			elif stomp_cd <= 0.0 and to.length() < STOMP_REACH - 1.0:
				G.play("screech", head.global_position, -4.0, 0.7)
				_to("stomp_wind")
			elif spit_cd <= 0.0 and not living("cap").is_empty():
				_to("spit_wind")
			elif brood_cd <= 0.0:
				_brood()
		"bite_wind":
			# rears back with its jaws wide open. get out of the way
			want_jaw = 0.75
			want_head = 0.55
			stand = STAND + 0.3
			_turn(ang, TURN * 0.6 * dt)
			if to.length() > 4.5:
				_step(WALK * 0.35 * dt)   # keeps coming, slowly enough to get away from
			if st > BITE_WINDUP:
				G.play("chomp", head.global_position, 2.0)
				G.main.shake(0.35)
				if _in_jaws(p, 0.0):
					p.take_damage(999.0)   # it bites, you die
				_to("bite")
		"bite":
			want_jaw = -0.35
			want_head = -0.8
			stand = STAND - 0.35
			if st > 0.4:
				bite_cd = 2.5
				_to("walk")
		"stomp_wind":
			# rears up on its legs. anywhere near it is about to be a bad place to be
			stand = STAND + 1.1 * clampf(st / STOMP_WINDUP, 0.0, 1.0)
			want_jaw = 0.6
			if st > STOMP_WINDUP:
				_stomp(p, to)
				_to("stomp")
		"stomp":
			stand = STAND - 0.6
			if st > 0.35:
				stomp_cd = 3.8
				_to("walk")
		"spit_wind":
			squash = clampf(st / SPIT_WINDUP, 0.0, 1.0)
			# doesn't stop for it
			_turn(ang, TURN * dt)
			if to.length() > 4.5 and absf(ang) < 1.2:
				_step(WALK * 0.6 * dt)
			if st > SPIT_WINDUP:
				_spit(p)
				spit_cd = 2.0
				_to("walk")
		"stagger":
			want_jaw = 0.9
			want_head = 0.4
			stand = STAND - 0.7 + sin(t * 22.0) * 0.05
			if st > STAGGER:
				_to("walk")
		"dead":
			stand = 0.75
			want_jaw = 0.5
			if st > 2.6 and not opened:
				opened = true
				G.level.open_exit(global_position)
				G.main.hud.flash_msg("it stops moving. there's a door now.")
	if awake and not dead:
		_crush(p, to, dt)
	var rate := 1.6 if state in ["rise", "dead"] else (30.0 if state == "stomp" else 7.0)
	body.position.y = lerpf(body.position.y, stand + (sin(t * 3.0) * 0.06 if awake and not dead else 0.0), minf(1.0, dt * rate))
	body.rotation.z = lerpf(body.rotation.z, 0.2 if dead else sin(t * 1.5) * 0.025, minf(1.0, dt * 2.0))
	body.rotation.x = flinch * 0.06
	jaw_open = lerpf(jaw_open, want_jaw, minf(1.0, dt * (22.0 if state == "bite" else 6.0)))
	head_z = lerpf(head_z, want_head, minf(1.0, dt * (18.0 if state == "bite" else 5.0)))
	head.position.z = -2.45 + head_z
	head.rotation.y = lerp_angle(head.rotation.y, 0.0 if dead or state == "sleep" else clampf(ang, -0.5, 0.5), minf(1.0, dt * 3.0))
	for j in jaws:
		j[0].rotation.y = -j[1] * jaw_open
	for f in feelers:
		var i: int = f[2]
		if i > 0:
			f[0].rotation = Vector3(-0.17 + sin(t * 1.6 - i * 0.5 + f[1]) * 0.07, sin(t * 1.1 - i * 0.4) * 0.06 - f[1] * 0.03, 0)
	for w in weak:
		if w.hp <= 0.0:
			continue
		w.flash = maxf(0.0, w.flash - delta * 5.0)
		for g in w.geo:
			g.set_instance_shader_parameter("flash", w.flash)
		if w.kind == "cap":
			# they breathe, then flatten right before they spit
			var b := 1.0 + sin(t * 2.4 + w.get_parent().position.z * 2.0) * 0.05
			w.vis.scale = Vector3(b + squash * 0.22, b - squash * 0.4, b + squash * 0.22)
	_update_legs(dt)


func _turn(ang: float, step: float) -> void:
	rotation.y += clampf(ang, -step, step)


func _step(d: float) -> void:
	var off := global_position - global_transform.basis.z * d - arena
	global_position = arena + Vector3(clampf(off.x, -ROAM, ROAM), 0, clampf(off.z, -ROAM, ROAM))


## The same spot, or the nearest one that isn't in the wall.
func _inside(p: Vector3) -> Vector3:
	return Vector3(clampf(p.x, arena.x - 9.3, arena.x + 9.3), p.y, clampf(p.z, arena.z - 9.3, arena.z + 9.3))


func _in_jaws(p, slack: float) -> bool:
	var to: Vector3 = p.global_position - head.global_position
	to.y = 0.0
	var fwd := -global_transform.basis.z
	return to.length() < BITE_REACH - slack and (to.length() < 1.2 or to.normalized().dot(fwd) > 0.7)


## You can't just stand under it.
func _crush(p, to: Vector3, dt: float) -> void:
	crush_cd -= dt
	var l := to_local(p.global_position)
	if crush_cd <= 0.0 and absf(l.x) < 1.4 and l.z > -2.6 and l.z < 3.6:
		crush_cd = 1.1
		p.take_damage(8.0)
		var away := to.normalized() if to.length() > 0.1 else global_transform.basis.x
		p.velocity += away * 13.0 + Vector3(0, 3.0, 0)
		G.play("stomp", p.global_position, 0.0, 0.8)


## Slams down. Everything around it takes it.
func _stomp(p, to: Vector3) -> void:
	G.play("stomp", global_position, 6.0, 0.5)
	G.main.shake(0.8)
	G.main.spawn_burst(global_position + Vector3(0, 0.3, 0), Color(0.45, 0.35, 0.25), 24, 9.0)
	if to.length() < STOMP_REACH:
		p.take_damage(22.0)
		var away := to.normalized() if to.length() > 0.1 else global_transform.basis.x
		p.velocity += away * 14.0 + Vector3(0, 4.0, 0)


func _spit(p) -> void:
	var caps := living("cap")
	for i in caps.size():
		var from: Vector3 = caps[i].global_position + Vector3(0, 0.3, 0)
		var aim: Vector3 = p.global_position + Vector3(0, 1.1, 0) - from
		for k in 2:   # two from every cap: the air fills up
			var s := Spore.new()
			G.main.world.add_child(s)
			s.global_position = from
			s.vel = aim.normalized().rotated(Vector3.UP, (i - (caps.size() - 1) * 0.5) * 0.17 + (k - 0.5) * 0.12) * 15.0
	G.play("spore", global_position + Vector3(0, 4, 0), 4.0, 0.6)


func _brood() -> void:
	brood_cd = 6.0
	var alive := 0
	for e in G.main.enemies:
		if e.kind == Enemy.Kind.ROACH:
			alive += 1
	for i in mini(3, 7 - alive):
		var at := _inside(to_global(Vector3(-1.6 + i * 1.6, 0, 3.8)))
		G.main.spawn_enemy(Enemy.Kind.ROACH, Vector3(at.x, 0.1, at.z))
		G.main.enemies[-1].active = true
