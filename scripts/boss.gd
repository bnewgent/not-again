extends Node3D
## FUNGAL ROACH BEHEMOTH. Shoot off every big mushroom and both eyes and it dies.
## One continuous fight: it stalks you, snaps its jaws, spits spores from whatever
## mushrooms it has left, and sheds small roaches.

const PART := preload("res://scripts/boss_part.gd")
const GLITCH := preload("res://shaders/glitch.gdshader")
const FUNGUS := preload("res://shaders/fungus.gdshader")

const TITLE := "FUNGAL ROACH BEHEMOTH"
const WALK := 3.7
const CHARGE := 4.6         # when you're across the room. you can always walk away from it
const TURN := 1.35
const STAGGER := 0.5        # how long losing a mushroom or an eye stops it
const STAND := 2.35
const OFF_WALL := 4.2       # how close its middle gets to a wall. its jaws reach the corners from there
const FEMUR := 2.4
const TIBIA := 3.2
const BITE_REACH := 4.3
const BITE_WINDUP := 0.9
const SPIT_WINDUP := 1.0
const STOMP_WINDUP := 0.75
const STOMP_REACH := 6.0    # you can get out of this one if you go when it rears up

var arena := Vector3.ZERO
var room := 11.5            # from the middle of the room to each wall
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
	_build_body()
	_build_head()
	_build_legs()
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


func _build_body() -> void:
	var shell := _chitin(Color(0.17, 0.085, 0.05), Color(0.75, 0.22, 0.08))
	var belly := _chitin(Color(0.1, 0.055, 0.04), Color(0.5, 0.1, 0.4))
	# overlapping back plates, biggest in the middle: [z, half width, half height]
	var plates := [[-0.5, 1.45, 1.0], [0.4, 1.7, 1.15], [1.3, 1.75, 1.2], [2.2, 1.55, 1.05], [3.0, 1.2, 0.8], [3.65, 0.75, 0.5]]
	for i in plates.size():
		var p: Array = plates[i]
		var mi := _mesh(_sph(1.0, 2.0), shell, Vector3(0, 0.05 - i * 0.04, p[0]), body, Vector3(p[1], p[2], 0.85))
		mi.rotation.x = 0.22
	_mesh(_sph(1.0, 2.0), belly, Vector3(0, -0.35, 1.3), body, Vector3(1.4, 0.75, 2.5))
	_mesh(_sph(1.0, 2.0), shell, Vector3(0, 0.1, -1.4), body, Vector3(1.5, 0.95, 1.1))
	var sh := _part(body, Vector3(0, 0, 1.3), "shell", 1.25)
	sh.add_sphere(1.05, Vector3(0, -0.05, 1.5))
	sh.add_sphere(1.15, Vector3(0, 0, -1.2))
	sh.add_sphere(0.9, Vector3(0, 0, -2.5))
	# rot: little lumps that are clearly not the targets
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var slime := _fungus(Color(0.2, 0.24, 0.1), Color(0.2, 1.0, 0.35), 0.0, 0.0)
	for i in 26:
		var a := rng.randf_range(-1.2, 1.2)
		var z := rng.randf_range(-2.0, 3.2)
		var rad := 1.6 - absf(z - 0.9) * 0.22
		_mesh(_sph(1.0, 2.0), slime, Vector3(sin(a) * rad, cos(a) * rad * 0.68, z), body, Vector3(1, 0.5, 1) * rng.randf_range(0.07, 0.2))
	var violet := Color(0.6, 0.1, 1.0)
	var cyan := Color(0.1, 0.8, 1.0)
	var pink := Color(1.0, 0.15, 0.75)
	_cap(Vector3(0.1, 1.0, 1.1), Vector3(0.05, 0, 0.0), 1.45, violet)
	_cap(Vector3(-1.0, 0.75, 0.1), Vector3(-0.15, 0, 0.5), 1.05, cyan)
	_cap(Vector3(1.05, 0.75, 0.3), Vector3(-0.1, 0, -0.5), 1.1, pink)
	_cap(Vector3(-0.95, 0.75, 2.3), Vector3(0.25, 0, 0.5), 1.1, pink)
	_cap(Vector3(0.95, 0.7, 2.5), Vector3(0.3, 0, -0.5), 1.0, cyan)


## One of the five big mushrooms. s = size.
func _cap(base: Vector3, lean: Vector3, s: float, neon: Color) -> void:
	var root := Node3D.new()
	root.position = base
	root.rotation = lean
	body.add_child(root)
	var stem_h := 1.25 * s
	_mesh(_cyl(0.16 * s, 0.26 * s, stem_h), _fungus(Color(0.55, 0.5, 0.4), neon.lerp(Color.WHITE, 0.35), 0.0, 0.0), Vector3(0, stem_h * 0.5, 0), root)
	var p := _part(root, Vector3(0, stem_h + 0.12 * s, 0), "cap", 0.78 * s, 200.0)
	var vis := Node3D.new()
	p.add_child(vis)
	p.vis = vis
	# sober: sore orange with pale warts, the only bright thing on a brown animal
	p.geo.append(_mesh(_sph(0.85 * s, 0.62 * s, true), _fungus(Color(0.62, 0.24, 0.07), neon), Vector3(0, -0.12 * s, 0), vis))
	p.geo.append(_mesh(_cyl(0.83 * s, 0.2 * s, 0.2 * s, 24), _fungus(Color(0.6, 0.52, 0.38), neon.lerp(Color.WHITE, 0.4), 1.0, 0.0), Vector3(0, -0.21 * s, 0), vis))


func _build_head() -> void:
	head = Node3D.new()
	head.position = Vector3(0, 0.05, -2.45)
	body.add_child(head)
	var skull := _chitin(Color(0.14, 0.07, 0.045), Color(0.2, 0.7, 0.25), 0.3)
	_mesh(_sph(1.0, 2.0), skull, Vector3(0, 0, -0.2), head, Vector3(1.05, 0.85, 0.8))
	_part(head, Vector3(0, -0.15, -0.1), "shell", 0.62)
	for sx in [-1.0, 1.0]:
		# one huge wet eye per side with a few small ones around it
		var p := _part(head, Vector3(sx * 0.56, 0.3, -0.78), "eye", 0.46, 250.0)
		var vis := Node3D.new()
		p.add_child(vis)
		p.vis = vis
		var red := _chitin(Color(0.5, 0.03, 0.02), Color(1.0, 0.1, 0.04), 1.6)
		p.geo.append(_mesh(_sph(0.43, 0.86), red, Vector3.ZERO, vis))
		_mesh(_sph(0.07, 0.14), _plain(Color(0.95, 0.85, 0.8)), Vector3(-0.12, 0.2, -0.35), vis)
		for q in [Vector3(sx * 0.4, 0.28, 0.05), Vector3(sx * 0.42, -0.18, 0.02), Vector3(-sx * 0.18, 0.45, 0.02)]:
			p.geo.append(_mesh(_sph(0.15, 0.3), red, q, vis))
		_jaw(sx)
		_feeler(sx)
	var bone := _plain(Color(0.72, 0.66, 0.5))
	for i in 7:
		var f := _mesh(_cyl(0.0, 0.07, 0.4, 6), bone, Vector3((i - 3) * 0.14, -0.7, -0.6 - cos((i - 3) * 0.4) * 0.2), head)
		f.rotation.x = PI


func _jaw(side: float) -> void:
	var meat := _chitin(Color(0.34, 0.12, 0.12), Color(1.0, 0.2, 0.5), 0.7)
	var bone := _plain(Color(0.75, 0.69, 0.53))
	var pivot := Node3D.new()
	pivot.position = Vector3(side * 0.6, -0.45, -0.45)
	head.add_child(pivot)
	jaws.append([pivot, side])
	var at: Node3D = pivot
	for i in 8:
		var seg := Node3D.new()
		seg.rotation.y = side * (-0.85 if i == 0 else 0.3)
		if i > 0:
			seg.position.z = -0.4
		at.add_child(seg)
		var r := 0.34 * (1.0 - i * 0.105)
		var mi := _mesh(_cyl(r * 0.86 if i < 7 else 0.0, r, 0.5, 8), meat, Vector3(0, 0, -0.2), seg)
		mi.rotation.x = -PI * 0.5
		if i > 1:
			var th := _mesh(_cyl(0.0, 0.085, 0.36, 6), bone, Vector3(-side * (r + 0.1), 0, -0.2), seg)
			th.rotation.z = side * PI * 0.5
		at = seg


func _feeler(side: float) -> void:
	var mat := _chitin(Color(0.2, 0.07, 0.05), Color(0.9, 0.2, 0.15), 0.5)
	var at: Node3D = head
	for i in 10:
		var seg := Node3D.new()
		if i == 0:
			seg.position = Vector3(side * 0.35, 0.65, -0.5)
			seg.rotation = Vector3(0.95, -side * 0.6, 0)
		else:
			seg.position.z = -0.5
		at.add_child(seg)
		var r := 0.085 * (1.0 - i * 0.07)
		var mi := _mesh(_cyl(r * 0.8, r, 0.52, 6), mat, Vector3(0, 0, -0.25), seg)
		mi.rotation.x = -PI * 0.5
		feelers.append([seg, side, i])
		at = seg


func _build_legs() -> void:
	var mat := _chitin(Color(0.2, 0.1, 0.06), Color(0.55, 0.2, 0.75), 0.4)
	var thorn := _chitin(Color(0.5, 0.38, 0.2), Color(1.0, 0.65, 0.1), 0.9)
	var hips := [Vector3(1.0, -0.2, -1.8), Vector3(1.15, -0.25, -0.6), Vector3(1.15, -0.25, 0.6)]
	var homes := [Vector3(3.0, 0, -3.0), Vector3(4.0, 0, 0.1), Vector3(3.3, 0, 3.4)]
	for i in 3:
		for side in [-1.0, 1.0]:
			var flip := Vector3(side, 1, 1)
			var femur := _mesh(_cyl(0.2, 0.3, FEMUR, 8), mat, Vector3.ZERO, self)
			var tibia := _mesh(_cyl(0.05, 0.2, TIBIA, 8), mat, Vector3.ZERO, self)
			_mesh(_sph(0.27, 0.54), mat, Vector3(0, FEMUR * 0.5, 0), femur)
			for k in 5:
				for e in [-1.0, 1.0]:
					var sp := _mesh(_cyl(0.0, 0.06, 0.34, 5), thorn, Vector3(e * 0.17, -TIBIA * 0.35 + k * 0.45, 0), tibia)
					sp.rotation.z = -e * 1.2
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
	var far := room - OFF_WALL
	global_position = arena + Vector3(clampf(off.x, -far, far), 0, clampf(off.z, -far, far))


## The same spot, or the nearest one that isn't in the wall.
func _inside(p: Vector3) -> Vector3:
	var far := room - 2.2
	return Vector3(clampf(p.x, arena.x - far, arena.x + far), p.y, clampf(p.z, arena.z - far, arena.z + far))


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
