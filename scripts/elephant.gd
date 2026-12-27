extends Node3D
## DEAD WAR ELEPHANT. Somebody bolted a tank turret to a war elephant and it kept going after it died.
## First you take its guns off it: every one has a green lamp, and that's what you shoot. The fuel tanks
## take a gun with them. With the guns gone the armour falls off, and what's holding it up is showing:
## the brain, the burst chest, a hole in each haunch, and the thing behind its ribs, which you only get at
## from the side.
## -Z is forward. Same outside as boss.gd: awake, dead, state, arena, health(), part_hit().

const PART := preload("res://scripts/boss_part.gd")
const VOX := preload("res://scripts/voxels.gd")
const WAVE := preload("res://scripts/shockwave.gd")
const ORDNANCE := preload("res://scripts/ordnance.gd")
const GLITCH := preload("res://shaders/glitch.gdshader")
const CORE := preload("res://shaders/core.gdshader")

const TITLE := "DEAD WAR ELEPHANT"
const V := 0.13             # block size
const WALK := 2.7
const WALK_BARE := 3.5      # without all that iron on it
const TURN := 1.3
const CHARGE_SPEED := 9.0
const CHARGE_WINDUP := 1.1
const STOMP_WINDUP := 0.6
const OFF_WINDUP := 0.45
const OFF_TIME := 0.55
const OFF_REACH := 5.2
const STAGGER := 0.5
const THIGH := 1.3
const SHIN := 1.3

const SKIN := [Color(0.25, 0.27, 0.17), Color(0.2, 0.22, 0.15), Color(0.31, 0.31, 0.21), Color(0.28, 0.26, 0.2)]
const FLESH := [Color(0.34, 0.07, 0.06), Color(0.25, 0.05, 0.05), Color(0.43, 0.17, 0.14)]
const BONE := [Color(0.68, 0.61, 0.46), Color(0.6, 0.52, 0.38), Color(0.73, 0.67, 0.53)]
const DARK := [Color(0.1, 0.03, 0.03), Color(0.14, 0.04, 0.04)]
const BILE := [Color(0.42, 0.5, 0.1), Color(0.35, 0.44, 0.08)]

var arena := Vector3.ZERO
var roam := 9.8             # how far its middle gets from the middle of the room, each way
var edge := 12.3
var awake := false
var dead := false
var state := "sleep"        # sleep, rise, walk, charge_wind, charge, slam, stomp_wind, stomp, off_wind, off, stagger, strip, dead
var st := 0.0
var t := 0.0
var bare := false           # the guns and armour are off
var charge_cd := 5.0
var stomp_cd := 1.5
var crowd := 0.0            # how long you've been hanging round it
var spew_cd := 2.0
var crush_cd := 0.0
var charge_hit := false
var total := 1.0
var told_shell := false
var drops := 0
var opened := false
var flinch := 0.0
var fresh := true           # the first charge of a run winds up for longer
var charges := 0            # more to come straight after this one

var body: Node3D
var head: Node3D
var jaw: Node3D
var ears: Array = []
var trunks: Array = []      # [joints, rest angles]
var tail: Array = []
var legs: Array = []
var weak: Array = []
var inner: Array = []       # the spots under the armour
var armour: Array = []      # what falls off when it's stripped
var guns := {}              # name -> {part, lit, on, root}
var turret: Node3D
var cannon: Node3D
var pods: Node3D
var was_at := Vector3.ZERO
var launchers: Array = []   # the shoulder pods
var cannon_cd := 6.0
var cannon_t := -1.0        # winding up since
var sight: MeshInstance3D
var rocket_cd := 3.0
var rockets_left := 0
var rocket_t := 0.0

static var _iron_mat: ShaderMaterial


func _ready() -> void:
	body = Node3D.new()
	add_child(body)
	_build_body()
	_build_head()
	_build_legs()
	_build_iron()
	var loops := floori((G.floor_num - 1) / 6.0)
	total = 0.0
	for p in weak:
		p.hp *= 1.0 + 0.4 * loops
		p.max_hp = p.hp
		total += p.hp
	roam = G.level.arena_half - 4.2
	edge = G.level.arena_half - 1.7
	G.main.boss = self


# ---------------------------------------------------------------- model

func _mat(real: Color, neon: Color, glow := 0.35, sober := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GLITCH
	m.set_shader_parameter("color", neon)
	m.set_shader_parameter("real_color", real)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("sober_glow", sober)
	return m


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _cyl(r: float, h: float, segs := 10) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return c


func _sph(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 16
	s.rings = 8
	return s


func _node(parent: Node3D, pos: Vector3, rot := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation = rot
	parent.add_child(n)
	return n


## A lump you can hit. With hp it's a weak spot, without it just stops bullets.
func _part(parent: Node3D, pos: Vector3, kind: String, r: float, hp := 0.0, covered := false) -> AnimatableBody3D:
	var p = PART.new()
	p.boss = self
	p.kind = kind
	p.weak = hp > 0.0
	p.hp = hp
	p.position = pos
	p.add_sphere(r)
	parent.add_child(p)
	if p.weak:
		weak.append(p)
		if covered:
			p.collision_layer = 0
			inner.append(p)
		else:
			p.add_to_group("boss_weak")
	p.vis = Node3D.new()
	p.add_child(p.vis)
	return p


func _build_body() -> void:
	var v := VOX.new(V, 7)
	v.ball(Vector3(0, 2.95, 0.3), Vector3(1.35, 1.3, 2.3), [SKIN, FLESH], 0.25)
	v.ball(Vector3(0, 3.2, -1.5), Vector3(1.3, 1.25, 1.1), [SKIN, FLESH], 0.2)      # shoulders
	v.ball(Vector3(0, 3.05, 1.7), Vector3(1.25, 1.25, 1.05), [SKIN, FLESH], 0.2)    # haunches
	v.ball(Vector3(0.7, 3.9, 0.9), Vector3(0.7, 0.6, 0.8), [FLESH], 0.5)            # something grew there
	v.ball(Vector3(0, 3.2, -2.3), Vector3(0.75, 0.75, 0.7), [SKIN, FLESH], 0.1)     # neck
	# the sides are gone, right through
	v.carve(Vector3(1.1, 2.85, 0.3), Vector3(1.2, 0.85, 1.0))
	v.carve(Vector3(-1.1, 2.85, 0.3), Vector3(1.2, 0.85, 1.0))
	v.rot(0.05)
	v.build(body)
	var ribs := VOX.new(V * 0.8, 9)
	for side in [-1.0, 1.0]:
		for i in 6:
			var z := -0.6 + i * 0.36
			var pts := []
			for k in 8:
				var a := lerpf(1.05, -0.95, k / 7.0)
				if i == 3 and side > 0.0 and k > 4:
					break   # one's snapped off
				pts.append(Vector3(side * cos(a) * 1.36, 2.85 + sin(a) * 1.1, z + sin(a * 2.0) * 0.08))
			ribs.tube(pts, 0.075, 0.055, [BONE])
	ribs.build(body)
	# spine poking out along the back
	var spine := VOX.new(V, 3)
	for i in 5:
		spine.tube([Vector3(0, 4.1, 1.6 + i * 0.25), Vector3(0, 4.45 - i * 0.12, 1.75 + i * 0.28)], 0.12, 0.05, [BONE])
	spine.build(body)
	for q in [[Vector3(0, 3.1, -1.75), 1.15], [Vector3(0, 3.0, 2.0), 1.1], [Vector3(0, 4.0, 0.2), 0.45]]:
		_part(body, q[0], "shell", q[1])
	# the core
	var c := _part(body, Vector3(0, 2.85, 0.3), "core", 0.82, 400.0, true)
	var cm := ShaderMaterial.new()
	cm.shader = CORE
	c.geo.append(_mesh(_sph(0.66), cm, Vector3.ZERO, c.vis))
	var gl := OmniLight3D.new()
	gl.light_color = Color(1.0, 0.45, 0.15)
	gl.light_energy = 1.6
	gl.omni_range = 3.5
	c.vis.add_child(gl)
	_wound(body, Vector3(0, 2.35, -2.45), "chest", 0.42, 200.0)
	_wound(body, Vector3(-1.12, 3.1, 2.0), "haunch", 0.36, 100.0)
	_wound(body, Vector3(1.12, 3.1, 2.0), "haunch", 0.36, 100.0)
	# tail, mostly bone by now
	var at := _node(body, Vector3(0, 3.3, 2.75), Vector3(0.9, 0, 0))
	for i in 6:
		var tv := VOX.new(V * 0.8, 20 + i)
		tv.tube([Vector3.ZERO, Vector3(0, 0, 0.32)], 0.1 - i * 0.008, 0.09 - i * 0.008, [BONE if i % 2 == 1 else SKIN, FLESH])
		tv.build(at)
		tail.append(at)
		at = _node(at, Vector3(0, 0, 0.32))


## A hole with a coal burning in it.
func _wound(parent: Node3D, pos: Vector3, kind: String, r: float, hp: float) -> void:
	var p := _part(parent, pos, kind, r, hp, true)
	p.geo.append(_mesh(_sph(r * 0.8), _mat(Color(0.9, 0.3, 0.06), Color(1.0, 0.35, 0.05), 1.6, 0.8), Vector3.ZERO, p.vis))
	var rim := VOX.new(0.1, int(pos.z * 40.0) + int(pos.x * 9.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(pos.z * 100.0)
	var out := Vector3(signf(pos.x), 0, 0) if absf(pos.x) > 0.5 else Vector3(0, -0.3, -1).normalized()
	var a := out.cross(Vector3.UP).normalized()
	var b := out.cross(a)
	for i in 14:
		var an := i * TAU / 14.0
		rim.ball((a * cos(an) + b * sin(an)) * r * 1.05 + out * rng.randf_range(0.0, 0.12), Vector3.ONE * rng.randf_range(0.08, 0.15), [FLESH])
	rim.build(p)


## The Rictus. The lips have rotted back off the gums and molars, so it grins whatever it's doing. Eyes wide,
## sunk and milked over, cheekbones through the cheeks, the lower lip hanging slack and drooling.
## The face is in finer blocks than the rest of it (HV, and EV for the eyes), or there'd be no room for a lid.
const HV := 0.055
const EV := 0.028
const MOTTLE := [Color(0.42, 0.36, 0.3), Color(0.48, 0.4, 0.33)]
const CREASE := [Color(0.13, 0.14, 0.09), Color(0.11, 0.12, 0.08)]
const LID := [Color(0.2, 0.2, 0.14), Color(0.17, 0.17, 0.12)]
const LIDRIM := [Color(0.3, 0.14, 0.12), Color(0.26, 0.11, 0.1)]
const MILK := [Color(0.6, 0.66, 0.66), Color(0.55, 0.6, 0.62)]
const SCLERA := [Color(0.55, 0.5, 0.4)]
const GUM := [Color(0.45, 0.17, 0.18), Color(0.38, 0.13, 0.15)]
const MOLAR := [Color(0.66, 0.58, 0.4), Color(0.5, 0.42, 0.28)]
const VEIN := [Color(0.16, 0.1, 0.09), Color(0.2, 0.09, 0.08)]

var _fb := Basis()          # the skin frame _eye works in
var _fat := Vector3.ZERO


func _fine(cell: float, seed_v: int) -> VOX:
	var v := VOX.new(cell, seed_v)
	v.noise.frequency = 0.11 * cell / V   # rot patches the same size as on the coarse blocks
	return v


func _build_head() -> void:
	head = _node(body, Vector3(0, 3.3, -3.15))
	head.scale = Vector3.ONE * 1.18
	var v := _fine(HV, 51)
	var e := _fine(EV, 52)
	var t := _fine(0.035, 53)
	# the skull: two domes on top with a crease between, the face, cheeks, the lower jaw
	v.ball(Vector3(0, 0.15, 0.08), Vector3(0.8, 0.8, 0.82), [SKIN, FLESH], 0.15)
	for side in [-1.0, 1.0]:
		v.ball(Vector3(side * 0.24, 0.66, -0.2), Vector3(0.34, 0.32, 0.34), [SKIN], 0.1)
	v.carve_tube([Vector3(0, 1.05, -0.1), Vector3(0, 0.82, -0.42), Vector3(0, 0.55, -0.6)], 0.07, 0.05)
	v.paint_tube([Vector3(0, 1.0, -0.1), Vector3(0, 0.8, -0.42), Vector3(0, 0.5, -0.6)], 0.1, 0.08, [CREASE])
	v.ball(Vector3(0, -0.05, -0.45), Vector3(0.58, 0.72, 0.48), [SKIN, FLESH], 0.1)
	for side in [-1.0, 1.0]:
		v.ball(Vector3(side * 0.44, -0.32, -0.48), Vector3(0.3, 0.32, 0.32), [SKIN], 0.1)
		v.carve(Vector3(side * 0.84, 0.32, -0.22), Vector3(0.2, 0.26, 0.3))    # temples
	v.ball(Vector3(0, -0.55, -0.25), Vector3(0.45, 0.3, 0.45), [SKIN, FLESH], 0.1)
	for i in 2:   # forehead wrinkles over the trunk
		var y := 0.3 + i * 0.09
		var z := -0.86 + i * 0.03
		var line := [Vector3(-0.28, y - 0.03, z + 0.06), Vector3(0, y, z), Vector3(0.28, y - 0.03, z + 0.06)]
		v.carve_tube(line, 0.035, 0.035)
		v.paint_tube(line, 0.065, 0.065, [CREASE])
	for side in [-1.0, 1.0]:
		_eye(v, e, Vector3(side * 0.48, 0.18, -0.7), Vector3(side * 0.62, 0.1, -0.78))
		# cheeks sunk to the bone
		v.carve(Vector3(side * 0.66, -0.25, -0.45), Vector3(0.16, 0.2, 0.22))
		v.tube([Vector3(side * 0.6, -0.02, -0.55), Vector3(side * 0.7, -0.1, -0.35), Vector3(side * 0.74, -0.08, -0.15)], 0.055, 0.05, [BONE])
		# the lips rotted back from the corners, round the front: gum and molar plates
		v.carve(Vector3(side * 0.3, -0.52, -0.6), Vector3(0.2, 0.12, 0.2))
		t.ball(Vector3(side * 0.3, -0.53, -0.56), Vector3(0.15, 0.09, 0.16), [GUM])
		for i in 4:
			var z := -0.74 + i * 0.09
			var x: float = side * (0.22 + i * 0.045)
			t.box(Vector3(x, -0.48, z), Vector3(0.035, 0.04, 0.03), [MOLAR])
			t.box(Vector3(x, -0.59, z + 0.02), Vector3(0.035, 0.03, 0.028), [MOLAR])
		v.paint(Vector3(side * 0.3, -0.52, -0.6), Vector3(0.27, 0.18, 0.27), [FLESH])
	# the mouth under the trunk, open on the gum
	v.carve(Vector3(0, -0.6, -0.62), Vector3(0.28, 0.11, 0.22))
	v.ball(Vector3(0, -0.6, -0.5), Vector3(0.24, 0.09, 0.16), [GUM])
	# pegs that shouldn't be there
	for i in 5:
		t.tube([Vector3(-0.16 + i * 0.08, -0.6, -0.72), Vector3(-0.16 + i * 0.08, -0.7, -0.74)], 0.028, 0.02, [BONE])
	# tusks in their sheaths, ringed where they grew
	for side in [-1.0, 1.0]:
		var pts := [Vector3(side * 0.32, -0.45, -0.72), Vector3(side * 0.48, -0.78, -1.0), Vector3(side * 0.56, -0.9, -1.45), Vector3(side * 0.5, -0.75, -1.95)]
		v.tube(pts, 0.11, 0.05, [BONE])
		for i in [1, 2]:
			v.paint(pts[i], Vector3.ONE * 0.1, [[Color(0.55, 0.48, 0.34)]])
		v.ball(Vector3(side * 0.32, -0.42, -0.72), Vector3(0.17, 0.15, 0.17), [SKIN], 0.15)
		v.paint(Vector3(side * 0.32, -0.42, -0.85), Vector3.ONE * 0.1, [CREASE])
	# where the plate goes, over the brain
	v.carve(Vector3(0.45, 0.66, -0.25), Vector3(0.36, 0.3, 0.36))
	v.paint(Vector3(0.45, 0.66, -0.25), Vector3(0.46, 0.4, 0.46), [FLESH])
	v.build(head)
	e.build(head)
	t.build(head)
	_part(head, Vector3(0, 0, 0.05), "shell", 0.74)
	var b := _part(head, Vector3(0.42, 0.62, -0.25), "brain", 0.42, 200.0, true)
	var bv := VOX.new(0.085, 31)
	bv.ball(Vector3.ZERO, Vector3(0.36, 0.3, 0.4), [[Color(0.75, 0.33, 0.38), Color(0.66, 0.25, 0.32)], [Color(0.45, 0.12, 0.2)]], 0.5)
	b.geo.append(bv.build(b.vis))
	b.vis.visible = false   # under the plate till that comes off
	# a plate bolted over it
	var plate := _node(head, Vector3(0.5, 0.72, -0.28), Vector3(-0.25, 0.1, -0.6))
	_mesh(_box(Vector3(0.95, 0.12, 1.0)), _iron(), Vector3(0, 0.22, 0), plate)
	for x in [-0.4, 0.4]:
		for z in [-0.42, 0.42]:
			_mesh(_cyl(0.05, 0.05, 6), _mat(Color(0.3, 0.27, 0.22), Color(0.5, 0.9, 1.0)), Vector3(x, 0.3, z), plate)
	armour.append(plate)
	# the lower lip, slack and long, on the jaw so it gapes
	jaw = _node(head, Vector3(0, -0.6, -0.3))
	var j := _fine(HV, 54)
	var at := -jaw.position
	j.tube([Vector3(-0.3, -0.68, -0.5) + at, Vector3(-0.15, -0.72, -0.66) + at, Vector3(0, -1.08, -0.76) + at, Vector3(0.15, -0.72, -0.66) + at, Vector3(0.3, -0.68, -0.5) + at], 0.075, 0.075, [SKIN, FLESH])
	j.tube([Vector3(-0.2, -0.75, -0.66) + at, Vector3(0, -1.12, -0.74) + at, Vector3(0.2, -0.75, -0.66) + at], 0.08, 0.08, [FLESH, SKIN])
	j.paint_tube([Vector3(-0.26, -0.66, -0.58) + at, Vector3(0, -0.74, -0.7) + at, Vector3(0.26, -0.66, -0.58) + at], 0.06, 0.06, [LIDRIM])
	for side in [-1.0, 1.0]:
		j.paint_tube([Vector3(side * 0.3, -0.68, -0.5) + at, Vector3(side * 0.36, -0.75, -0.42) + at], 0.05, 0.04, [CREASE])
	j.build(jaw)
	var drool := VOX.new(0.04, 50)
	for i in 5:
		var x := -0.12 + i * 0.06
		drool.tube([Vector3(x, -1.12, -0.76 + absf(x) * 0.3) + at, Vector3(x * 1.1, -1.25 - fmod(i * 0.37, 0.3), -0.78) + at], 0.025, 0.018, [BILE])
	drool.build(jaw)
	for side in [-1.0, 1.0]:
		var ear := _node(head, Vector3(side * 0.72, 0.2, 0.27))
		_ear(ear, side)
		ears.append([ear, side])
	# one trunk, ringed down the front, gaping at the end
	_trunk(Vector3(0, 0.0, -0.85), [-1.3, -0.15, -0.05, 0.0, 0.1, 0.2, 0.3, 0.4], 0.28, 60, 0.2)


## A frame on the skin: x along the eye toward the front, y up, z out of the skin.
func _frame(at: Vector3, n: Vector3) -> void:
	n = n.normalized()
	var f := (Vector3.FORWARD - n * Vector3.FORWARD.dot(n)).normalized()
	var up := f.cross(n)
	if up.y < 0.0:
		up = -up
	_fb = Basis(f, up, n)
	_fat = at


func _p(a: float, b: float, c: float) -> Vector3:
	return _fat + _fb * Vector3(a, b, c)


## A wide, blind, sunken eye: socket, milky ball, lids pulled back off it, brow, crow's feet, bags.
func _eye(v, e, at: Vector3, n: Vector3) -> void:
	_frame(at, n)
	var R := 0.185
	var K := R / 0.13
	var SUNK := 0.05
	var BROW := 0.3
	var LOWER := -0.25
	var bh := 0.2 * K
	v.tube([_p(0.3 * K, bh + BROW * 0.1, -0.04), _p(0.12 * K, bh + 0.02 + BROW * 0.04, 0.0), _p(-0.08 * K, bh + 0.03 - BROW * 0.02, -0.01), _p(-0.3 * K, bh - 0.02 - BROW * 0.09, -0.06)], 0.11, 0.09, [SKIN])
	v.ball(_p(0, -0.01, -0.14 - SUNK * 0.5), Vector3(0.25, 0.21, 0.25) * K, [SKIN], 0.15)
	v.carve(_p(0, -0.01, 0.06 - SUNK), Vector3.ONE * (R + 0.07))
	v.paint(_p(0, -0.01, 0.02), Vector3.ONE * (R + 0.12), [MOTTLE])
	v.paint(_p(0, -0.01, 0.0), Vector3.ONE * (R + 0.07), [LID])
	e.ball(_p(0, -0.01, -0.035 - SUNK), Vector3.ONE * R, [SCLERA])
	e.paint(_p(0, -0.01, R - 0.015 - SUNK), Vector3.ONE * R * 0.78, [MILK])
	# lids: skin over the ball above the top edge and below the bottom one, rims a bit proud and red
	var A := R * 1.45
	var a := -A
	while a <= A:
		var w := cos(minf(1.0, absf(a) / A) * PI * 0.5)
		var top := R * w - (1.0 - w) * 0.02
		var bot := -R * 0.78 * w + LOWER * R * 0.7 * w + 0.02 * (1.0 - w)
		var b := -A
		while b <= A:
			if a * a + b * b <= A * A and (b > top or b < bot):
				e.ball(_p(a, b, _lid(a, b, 0.03)), Vector3.ONE * 0.03, [LID])
			b += 0.012
		if absf(a) < A * 0.97:
			e.ball(_p(a, top + 0.01, _lid(a, top, 0.045)), Vector3.ONE * 0.03, [LIDRIM])
			e.ball(_p(a, bot - 0.01, _lid(a, bot, 0.045)), Vector3.ONE * 0.026, [LIDRIM])
		a += 0.012
	var fold := []
	a = -A * 1.05
	while a <= A * 1.05:
		var w := cos(minf(1.0, absf(a) / (A * 1.05)) * PI * 0.5)
		var y := R * w - (1.0 - w) * 0.02 + 0.07 * w * K + 0.03
		fold.append(_p(a, y, _lid(a, minf(y, R), 0.06)))
		a += 0.03
	e.tube(fold, 0.032, 0.032, [LID])
	for i in 3:
		var yy := (i - 1) * 0.07 * K
		var line := [_p(-A - 0.04, yy * 0.6, -0.02), _p(-A - 0.14, yy * 1.1 - 0.01, -0.04), _p(-A - 0.26, yy * 1.6 - 0.02, -0.07)]
		v.carve_tube(line, 0.035, 0.025)
		v.paint_tube(line, 0.07, 0.05, [CREASE])
	for i in 2:
		var by := -R * 1.05 - 0.04 - i * 0.075
		e.tube([_p(A * 0.8, by + 0.05, _lid(A * 0.6, R * 0.5, 0.06) - 0.02), _p(0, by, _lid(0, R * 0.9, 0.08) - 0.01), _p(-A * 0.85, by + 0.04, _lid(A * 0.6, R * 0.5, 0.06) - 0.02)], 0.035, 0.03, [LID])


## How far out of the skin the lid is at (a, b), on a ball a little bigger than the eye.
func _lid(a: float, b: float, extra: float) -> float:
	var R := 0.185
	return sqrt(maxf(0.0, (R + extra) * (R + extra) - a * a - b * b)) - 0.035 - 0.05


## A flat ear hanging off its node: rolled over along the top, veined behind, torn.
func _ear(node: Node3D, side: float) -> void:
	var v := _fine(HV, 40 + int(side))
	var tears := [[0.6, -0.2, 0.12, 0.18], [0.9, 0.4, 0.1, 0.12]] if side < 0.0 else [[0.75, -0.6, 0.18, 0.15], [0.35, 0.3, 0.07, 0.1]]
	var u := 0.0
	while u <= 1.0:
		var w := -1.3
		while w <= 1.1:
			if _in_ear(u, w, tears):
				var edge := not _in_ear(u + 0.05, w, tears) or not _in_ear(u, w + 0.07, tears) or not _in_ear(u, w - 0.07, tears)
				v.ball(_ear_at(side, u, w), Vector3.ONE * (0.06 if edge else 0.045), [LID] if edge else [SKIN, [MOTTLE[0], Color(0.26, 0.25, 0.18)]])
			w += 0.025
		u += 0.02
	var rim := []
	u = 0.05
	while u <= 0.85:
		rim.append(_ear_at(side, u, (1.0 - 0.25 * u * u) - 0.15 * u - 0.05) + Vector3(0, 0.02, -0.07))
		u += 0.08
	v.tube(rim, 0.07, 0.05, [SKIN, FLESH])
	var back := Vector3(0, 0, 0.06)
	v.paint_tube([_ear_at(side, 0.08, 0.1) + back, _ear_at(side, 0.3, 0.2) + back, _ear_at(side, 0.55, 0.35) + back, _ear_at(side, 0.75, 0.3) + back], 0.05, 0.035, [VEIN])
	v.paint_tube([_ear_at(side, 0.3, 0.2) + back, _ear_at(side, 0.45, -0.2) + back, _ear_at(side, 0.55, -0.5) + back], 0.045, 0.03, [VEIN])
	v.paint_tube([_ear_at(side, 0.55, 0.35) + back, _ear_at(side, 0.7, 0.6) + back], 0.04, 0.03, [VEIN])
	v.build(node)


func _ear_at(side: float, u: float, w: float) -> Vector3:
	return Vector3(side * u * 1.1 * (1.0 - 0.15 * absf(w)), w * 0.85 - 0.4 * u * u, 0.135 * u + 0.05 * sin(u * PI) - 0.08 * w * w)


func _in_ear(u: float, w: float, tears: Array) -> bool:
	if u < 0.0 or u > 1.0:
		return false
	var ww := w + 0.15 * u
	if ww > 1.0 - 0.25 * u * u or ww < -1.0 + 0.45 * pow(u, 1.5) - 0.7 * (1.0 - u) * 0.4:
		return false
	for q in tears:
		if (u - q[0]) * (u - q[0]) / (q[2] * q[2]) + (w - q[1]) * (w - q[1]) / (q[3] * q[3]) < 1.0:
			return false
	return true


func _trunk(pos: Vector3, rest: Array, r: float, seed_v: int, lean: float) -> void:
	var at := head
	var joints := []
	var place := pos
	for i in rest.size():
		at = _node(at, place, Vector3(rest[i], 0, 0))
		joints.append(at)
		var k := 1.0 - float(i) / rest.size() * 0.5
		var v := _fine(HV, seed_v + i)
		v.ball(Vector3(0, 0, -0.16), Vector3(r * k, r * k, 0.2), [SKIN, FLESH], 0.1)
		# rings round the front and sides, every other one deeper
		if i < rest.size() - 1:
			for g in 3:
				var gz := -0.04 - g * 0.11
				var deep := 0.72 if g == 1 else 0.84
				for c in v.cells.keys():
					var q: Vector3 = Vector3(c) * HV
					if absf(q.z - gz) < HV * 0.45 and Vector2(q.x, q.y).length() > r * k * deep and q.y > -r * k * 0.3:
						v.cells.erase(c)
		if i == rest.size() - 1:   # ends in a mouth
			v.ball(Vector3(0, 0, -0.3), Vector3(r * k + 0.08, r * k + 0.08, 0.1), [FLESH])
			v.carve(Vector3(0, 0, -0.36), Vector3(r * k * 0.7, r * k * 0.7, 0.2))
			v.ball(Vector3(0, 0, -0.22), Vector3(r * k * 0.55, r * k * 0.55, 0.06), [DARK])
		v.build(at)
		place = Vector3(0, 0, -0.33)
	trunks.append([joints, rest, lean])   # lean: off to one side, so it isn't all you see


func _build_legs() -> void:
	var iron := _iron()
	for i in 4:
		var side := -1.0 if i % 2 == 0 else 1.0
		var front := i < 2
		var thigh := _node(self, Vector3.ZERO)
		var tv := VOX.new(V, 100 + i)
		tv.ball(Vector3(0, 0.15, 0), Vector3(0.6, 0.95, 0.66), [SKIN, FLESH], 0.2)
		tv.rot(0.05)
		tv.build(thigh)
		var shin := _node(self, Vector3.ZERO)
		var sv := VOX.new(V, 110 + i)
		sv.tube([Vector3(0, 0.7, 0), Vector3(0, -0.5, 0)], 0.46, 0.42, [SKIN, FLESH])
		sv.ball(Vector3(0, -0.58, 0), Vector3(0.56, 0.2, 0.58), [SKIN, FLESH])
		for k in 4:
			sv.ball(Vector3(-0.33 + k * 0.22, -0.62, 0.5), Vector3.ONE * 0.11, [BONE])
		sv.rot(0.05)
		sv.build(shin)
		_part(shin, Vector3(0, 0.1, 0), "shell", 0.38)
		_part(thigh, Vector3(0, 0, 0), "shell", 0.45)
		# greaves, with spikes
		var g := _node(shin, Vector3(0, 0.05, 0))
		for k in 4:
			var a := k * PI * 0.5
			var pl := _mesh(_box(Vector3(0.86, 0.62, 0.1)), iron, Vector3(sin(a) * 0.53, 0, cos(a) * 0.53), g, Vector3(0, a, 0))
			for q in [-0.2, 0.2]:
				var c := _cyl(0.07, 0.24, 6)
				c.top_radius = 0.0
				_mesh(c, iron, Vector3(q, 0, 0.16), pl, Vector3(PI * 0.5, 0, 0))
		armour.append(g)
		legs.append({"hip": Vector3(side * 0.85, 2.6, -1.5 if front else 1.75), "home": Vector3(side * 0.95, 0, -1.6 if front else 1.7),
			"foot": Vector3.ZERO, "from": Vector3.ZERO, "to": Vector3.ZERO, "k": 1.0, "set": 0 if i in [0, 3] else 1,
			"bend": 1.0 if front else -1.0, "thigh": thigh, "shin": shin, "planted": false})


# ---------------------------------------------------------------- the iron

func _iron() -> ShaderMaterial:
	if _iron_mat == null:
		_iron_mat = G.neon_mat(Color(0.33, 0.27, 0.19), Color(0.25, 0.75, 1.0), 1.5, 0.0, 0.0, 1.0, 0.6, 0.5)
		_iron_mat.set_shader_parameter("blotch", 0.0)
	return _iron_mat


## The green lamp on a gun. Shoot it and the gun comes off.
func _lamp(gun: String, parent: Node3D, pos: Vector3, hp: float, size: float) -> void:
	_mesh(_box(Vector3(size * 2.6, size * 2.2, size * 2.0)), _iron(), pos, parent)
	var p := _part(parent, pos, gun, size * 1.9, hp)
	var lit := G.emat(Color(0.15, 1.0, 0.3), 3.5)
	for q in [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)]:
		var glass := _mesh(_box(Vector3(size * 1.6, size * 1.3, 0.05)), lit, q * Vector3(size * 1.3, 0, size * 1.0), p.vis)
		glass.rotation.y = atan2(q.x, q.z)
	var l := OmniLight3D.new()
	l.light_color = Color(0.2, 1.0, 0.35)
	l.light_energy = 0.8
	l.omni_range = 2.2
	p.vis.add_child(l)
	guns[gun] = {"part": p, "lit": lit, "on": true}


func _build_iron() -> void:
	var iron := _iron()
	var black := _mat(Color(0.07, 0.065, 0.06), Color(0.2, 0.9, 1.0), 0.6)
	# plates over the ribs, the haunches and the chest
	for side in [-1.0, 1.0]:
		var flank := _node(body, Vector3(side * 1.42, 2.8, 0.3), Vector3(0, 0, side * 0.06))
		for i in 3:
			_mesh(_box(Vector3(0.1, 1.75 - absf(i - 1.0) * 0.2, 0.74)), iron, Vector3(side * (0.03 if i == 1 else 0.0), 0, (i - 1) * 0.76), flank, Vector3(0, (i - 1) * side * -0.14, 0))
		for i in 8:
			_mesh(_cyl(0.05, 0.06, 6), black, Vector3(side * 0.08, 0.6 if i < 4 else -0.6, -0.9 + (i % 4) * 0.6), flank, Vector3(0, 0, PI * 0.5))
		armour.append(flank)
		var rear := _node(body, Vector3(side * 1.32, 3.1, 2.0), Vector3(0, side * 0.25, 0))
		_mesh(_box(Vector3(0.1, 0.95, 0.95)), iron, Vector3(side * 0.1, 0, 0), rear)
		armour.append(rear)
	# bullets hit the plates, not what's behind them
	var plates := _part(body, Vector3(0, 2.85, 0.3), "shell", 1.2)
	armour.append(plates)
	var bib := _node(body, Vector3(0, 2.3, -2.7), Vector3(0.3, 0, 0))
	_mesh(_box(Vector3(1.0, 1.0, 0.1)), iron, Vector3(0, 0, -0.1), bib)
	armour.append(bib)
	# the platform it all sits on, strapped round the belly
	var deck := _node(body, Vector3(0, 4.3, 0.2))
	_mesh(_box(Vector3(2.5, 0.28, 2.6)), iron, Vector3.ZERO, deck)
	_mesh(_box(Vector3(2.0, 0.5, 2.0)), iron, Vector3(0, 0.35, 0.1), deck)
	for z in [-0.9, 0.95]:
		for side in [-1.0, 1.0]:
			_mesh(_box(Vector3(0.08, 1.1, 0.22)), black, Vector3(side * 1.22, -0.5, z), deck)
	_part(deck, Vector3(0, 0.2, 0), "shell", 0.95)
	for i in 3:   # exhausts
		_mesh(_cyl(0.07, 0.8, 8), black, Vector3(-0.5 + i * 0.25, 0.8, 1.2), deck, Vector3(0.25, 0, 0))
	armour.append(deck)
	# turret, and the twin cannon in it
	turret = _node(deck, Vector3(0, 0.6, -0.1))
	_mesh(_box(Vector3(1.5, 0.6, 1.5)), iron, Vector3(0, 0.32, 0), turret)
	_mesh(_box(Vector3(1.0, 0.25, 1.0)), iron, Vector3(0, 0.72, 0.1), turret)
	for side in [-1.0, 1.0]:
		_mesh(_box(Vector3(0.12, 0.5, 1.1)), iron, Vector3(side * 0.82, 0.32, 0), turret, Vector3(0, 0, side * 0.2))
	_part(turret, Vector3(0, 0.3, 0.1), "shell", 0.7)
	cannon = _node(turret, Vector3(0, 0.35, -0.7))
	_mesh(_box(Vector3(0.75, 0.42, 0.35)), iron, Vector3.ZERO, cannon)
	for side in [-1.0, 1.0]:
		_mesh(_cyl(0.1, 2.0), iron, Vector3(side * 0.19, 0, -1.1), cannon, Vector3(PI * 0.5, 0, 0))
		_mesh(_cyl(0.15, 0.35), black, Vector3(side * 0.19, 0, -2.1), cannon, Vector3(PI * 0.5, 0, 0))
	_lamp("cannon", cannon, Vector3(0, 0.68, 0.1), 200.0, 0.22)
	guns["cannon"]["root"] = cannon
	sight = _mesh(_box(Vector3(0.025, 0.025, 1.0)), G.emat(Color(1.0, 0.1, 0.05), 4.0), Vector3.ZERO, self)
	sight.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sight.visible = false
	# rockets, on a stalk over the back
	pods = _node(deck, Vector3(0.75, 1.5, 1.0))
	_mesh(_cyl(0.12, 1.0), black, Vector3(-0.1, -0.7, 0), pods)
	_mesh(_box(Vector3(0.95, 0.85, 1.1)), iron, Vector3.ZERO, pods, Vector3(0.35, 0, 0))
	var tip := _mat(Color(0.45, 0.07, 0.05), Color(1.0, 0.1, 0.1), 1.0)
	for x in 3:
		for y in 3:
			_mesh(_sph(0.11), tip, Basis(Vector3.RIGHT, 0.35) * Vector3((x - 1) * 0.29, (y - 1) * 0.26, -0.57), pods)
	_lamp("javelins", pods, Vector3(0, 0.62, -0.1), 200.0, 0.2)
	guns["javelins"]["root"] = pods
	# a pod on each shoulder, for the ones that come straight at you
	for side in [-1.0, 1.0]:
		var gun_name := "pod L" if side < 0.0 else "pod R"
		var root := _node(body, Vector3(side * 1.85, 3.75, -0.4))
		_mesh(_box(Vector3(0.7, 0.14, 0.35)), iron, Vector3(-side * 0.45, -0.2, 0.1), root)
		var gun := _node(root, Vector3.ZERO)
		_mesh(_box(Vector3(0.72, 0.62, 1.1)), iron, Vector3.ZERO, gun)
		for x in 2:
			for y in 2:
				var at := Vector3((x - 0.5) * 0.33, (y - 0.5) * 0.28, -0.5)
				_mesh(_cyl(0.135, 0.14), black, at, gun, Vector3(PI * 0.5, 0, 0))
				_mesh(_sph(0.1), tip, at + Vector3(0, 0, -0.06), gun)
		_lamp(gun_name, gun, Vector3(0, 0.46, 0.05), 100.0, 0.16)
		guns[gun_name]["root"] = root
		launchers.append({"name": gun_name, "side": side, "gun": gun, "cd": 1.6 + (side + 1.0) * 0.9, "left": 0, "gap": 0.0})
	# fuel, glowing hot
	var rack := _node(deck, Vector3(-1.2, 0.5, 0.55))
	var fuel := _part(rack, Vector3.ZERO, "fuel", 0.5, 100.0)
	for i in 3:
		fuel.geo.append(_mesh(_cyl(0.14, 0.62, 10), _mat(Color(1.0, 0.42, 0.07), Color(1.0, 0.5, 0.05), 1.5, 0.9), Vector3(0, 0, (i - 1) * 0.31), fuel.vis))
		_mesh(_cyl(0.16, 0.08, 10), black, Vector3(0, 0.33, (i - 1) * 0.31), fuel.vis)
	_mesh(_box(Vector3(0.4, 0.1, 1.1)), iron, Vector3(0, -0.36, 0), rack)


# ---------------------------------------------------------------- legs

## Stand a limb piece between two joints, its own Y along it and its Z (the toes) to the front.
func _limb(n: Node3D, top: Vector3, bottom: Vector3) -> void:
	var y := (top - bottom).normalized()
	var x := y.cross(-global_transform.basis.z).normalized()
	n.global_transform = Transform3D(Basis(x, y, x.cross(y)), (top + bottom) * 0.5)


func _update_legs(dt: float) -> void:
	var moving := [false, false]
	var need := [0.0, 0.0]      # how far each pair's behind. the worse one goes first
	var vel := (global_position - was_at) / maxf(dt, 0.001)
	was_at = global_position
	for l in legs:
		if not l["planted"]:
			l["planted"] = true
			l["foot"] = to_global(l["home"])
		if l["k"] < 1.0:
			moving[l["set"]] = true
		else:
			need[l["set"]] = maxf(need[l["set"]], l["foot"].distance_to(to_global(l["home"])))
	var go := 0 if need[0] >= need[1] else 1
	var resting: bool = not moving[0] and not moving[1]
	var quick := 0.2 if state == "charge" else 0.38
	for l in legs:
		var want: Vector3 = to_global(l["home"])
		if l["k"] >= 1.0:
			if not dead and resting and l["set"] == go and l["foot"].distance_to(want) > 0.35:
				l["k"] = 0.0
				l["from"] = l["foot"]
				l["to"] = want + (vel * quick * 1.4).limit_length(1.1)   # where it'll want to be when it lands
		else:
			l["k"] = minf(1.0, l["k"] + dt / quick)
			l["foot"] = l["from"].lerp(l["to"], smoothstep(0.0, 1.0, l["k"])) + Vector3(0, sin(l["k"] * PI) * 0.4, 0)
			if l["k"] >= 1.0:
				G.play("stomp", l["foot"], -6.0, randf_range(0.6, 0.75))
		var h := body.to_global(l["hip"])
		var f: Vector3 = l["foot"] + Vector3(0, 0.12, 0)
		var to := f - h
		var d := clampf(to.length(), 0.6, THIGH + SHIN - 0.02)
		var dir := to.normalized()
		var fwd: Vector3 = -global_transform.basis.z * l["bend"]
		var out := (fwd - dir * dir.dot(fwd)).normalized()
		var ca := clampf((THIGH * THIGH + d * d - SHIN * SHIN) / (2.0 * THIGH * d), -1.0, 1.0)
		var knee := h + dir * THIGH * ca + out * THIGH * sqrt(1.0 - ca * ca)
		_limb(l["thigh"], h, knee)
		_limb(l["shin"], knee, f)


# ---------------------------------------------------------------- getting shot

func health() -> float:
	var s := 0.0
	for p in weak:
		s += maxf(0.0, p.hp)
	return s / total


func part_hit(p, d: float) -> void:
	if dead:
		return
	if state == "sleep":
		_wake()
	if not p.weak or p.hp <= 0.0:
		G.play("splat" if bare else "ric", p.global_position, -8.0, 0.55)
		if not told_shell:
			told_shell = true
			G.main.hud.flash_msg("it doesn't feel that. shoot what's lit up.")
		return
	if p.collision_layer == 0:
		return   # still covered
	p.hp -= d
	p.flash = 1.0
	flinch = 1.0
	G.play("hit", p.global_position, 2.0, 0.6)
	G.main.spawn_burst(p.global_position, _goo(p), 16, 6.0)
	if p.hp <= 0.0:
		_break(p)


func _goo(p) -> Color:
	if guns.has(p.kind) or p.kind == "fuel":
		return Color(1.0, 0.6, 0.2)
	return Color(0.4, 0.03, 0.02).lerp(Color(0.5, 1.0, 0.1), clampf(G.fumes + G.trip, 0.0, 1.0))


## Out of action, and what was lit goes dark.
func _out(p) -> void:
	p.hp = 0.0
	p.collision_layer = 0
	if p.is_in_group("boss_weak"):
		p.remove_from_group("boss_weak")
	p.geo.clear()
	p.vis.queue_free()


func _break(p) -> void:
	G.main.shake(0.6)
	var at: Vector3 = p.global_position
	var goo := _goo(p)
	_out(p)
	if guns.has(p.kind):
		_lose(p.kind)
	elif p.kind == "fuel":
		_boom(at)
		for g in ["pod L", "javelins", "cannon", "pod R"]:   # takes whatever gun's nearest with it
			if guns[g]["on"]:
				_out(guns[g]["part"])
				_lose(g)
				break
	else:
		G.play("splat", at, 3.0)
		G.main.spawn_burst(at, goo, 50, 9.0)
	G.play("trumpet", head.global_position, -3.0, randf_range(1.0, 1.2))
	_to("stagger")
	drops += 1
	if drops % 2 == 0:   # something useful falls off, on your side of it
		var out: Vector3 = G.player.global_position - global_position
		out.y = 0.0
		var spot := global_position + out.normalized().rotated(Vector3.UP, randf_range(-0.6, 0.6)) * 4.5
		spot = Vector3(clampf(spot.x, arena.x - edge, arena.x + edge), 0, clampf(spot.z, arena.z - edge, arena.z + edge))
		G.main.spawn_pickup("paint" if drops % 4 == 2 else "shroom", spot)
	if not bare:
		if guns.values().all(func(g): return not g["on"]):
			_strip()
	elif weak.all(func(w): return w.hp <= 0.0):
		_die()


func _boom(at: Vector3) -> void:
	G.play("boom", at, 5.0)
	G.main.spawn_burst(at, Color(1.0, 0.5, 0.15), 40, 9.0)


func _lose(gun: String) -> void:
	guns[gun]["on"] = false
	_boom(guns[gun]["root"].global_position)
	_shed(guns[gun]["root"], 4.0)
	if gun == "cannon":
		sight.visible = false
		cannon_t = -1.0
	elif gun == "javelins":
		rockets_left = 0


## Comes off and clatters down next to it. You can walk through it, and it doesn't stop bullets.
func _shed(n: Node3D, force: float) -> void:
	var xf := n.global_transform
	for c in n.find_children("*", "AnimatableBody3D", true, false):
		c.collision_layer = 0
	var rb := RigidBody3D.new()
	rb.collision_layer = 0
	rb.collision_mask = 1
	rb.mass = 5.0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.6, 0.35, 0.9)
	cs.shape = sh
	rb.add_child(cs)
	G.main.world.add_child(rb)
	rb.global_transform = xf.orthonormalized()
	n.get_parent().remove_child(n)
	rb.add_child(n)
	n.transform = Transform3D()
	var away := xf.origin - global_position
	away.y = 0.0
	away = away.normalized() if away.length() > 0.2 else -global_transform.basis.x
	rb.linear_velocity = away * force + Vector3(0, randf_range(2.0, 4.0), 0)
	rb.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-3, 3), randf_range(-4, 4))


## The last gun's gone. Everything bolted to it goes too.
func _strip() -> void:
	bare = true
	for p in weak:
		if p.kind == "fuel" and p.hp > 0.0:
			_out(p)
	for n in armour:
		if n is AnimatableBody3D:
			n.queue_free()   # the plates' hitbox
		else:
			_shed(n, randf_range(2.5, 5.0))
	armour.clear()
	for p in inner:
		p.collision_layer = 4
		p.vis.visible = true
		p.add_to_group("boss_weak")
	G.play("thunk", global_position, 6.0, 0.5)
	G.play("trumpet", head.global_position, 5.0, 0.75)
	G.main.shake(1.0)
	G.main.hud.flash_msg("the iron's off. now you can see what's keeping it up.")
	charge_cd = 0.8
	_to("strip")


func _die() -> void:
	dead = true
	G.main.bullets_home = true
	_to("dead")
	G.kills += 1
	G.play("trumpet", head.global_position, 5.0, 0.5)
	G.main.shake(1.0)


# ---------------------------------------------------------------- brain

func _to(s: String) -> void:
	state = s
	st = 0.0


func _wake() -> void:
	awake = true
	_to("rise")
	G.play("trumpet", head.global_position, 5.0, 0.8)
	G.main.shake(0.7)


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, v.z)


func _physics_process(delta: float) -> void:
	if G.state != "play":
		return
	var p = G.player
	var dt: float = delta * (1.0 if dead else G.enemy_time_scale())
	t += dt
	st += dt
	flinch = maxf(0.0, flinch - dt * 4.0)
	var to := _flat(p.global_position - global_position)
	var ang := wrapf(atan2(-to.x, -to.z) - rotation.y, -PI, PI)
	var drop := 0.0          # how far the body sinks
	var pitch := 0.0         # + is front end up
	var nod := 0.0
	var gape := 0.2 + sin(t * 1.7) * 0.08
	var flare := 0.3 + sin(t * 1.3) * 0.1
	var curl := 0.0
	var swish := sin(t * 1.1) * 0.06
	match state:
		"sleep":
			drop = 0.5
			nod = -0.4
			if t > 0.2:
				_wake()
		"rise":
			pitch = 0.12
			gape = 0.7
			flare = 1.0
			curl = 0.12
			if st > 0.8:
				_to("walk")
		"walk":
			charge_cd -= dt
			stomp_cd -= dt
			spew_cd -= dt
			_turn(ang, TURN * (1.25 if bare else 1.0) * dt)
			if to.length() > 4.2 and absf(ang) < 1.8:
				_step((WALK_BARE if bare else WALK) * dt)
			crowd = maxf(0.0, crowd + (dt if to.length() < OFF_REACH - 0.5 else -dt))
			if crowd > 1.0:
				G.play("trumpet", head.global_position, -6.0, 1.6)
				_to("off_wind")
			elif stomp_cd <= 0.0 and to.length() > 3.5:
				G.play("trumpet", head.global_position, -5.0, 1.0)
				_to("stomp_wind")
			elif charge_cd <= 0.0 and to.length() > 6.0 and absf(ang) < 0.35:
				G.play("trumpet", head.global_position, 3.0, 0.9)
				charges = 2 if bare else 0
				fresh = true
				_to("charge_wind")
			elif bare and spew_cd <= 0.0 and absf(ang) < 0.8:
				spew_cd = 2.6
				_spew(p)
		"charge_wind":
			# head down, ears out. get out of its way, not away from it
			nod = -0.45
			flare = 1.2
			pitch = -0.05
			var wind := CHARGE_WINDUP if fresh else 0.8
			if st < wind - 0.2:
				_turn(ang, 2.2 * dt)
				if to.length() > 6.0:
					_step(WALK * 0.5 * dt)
			if st > wind:
				charge_hit = false
				_to("charge")
		"charge":
			nod = -0.5
			flare = 1.2
			gape = 0.8
			var was := global_position
			_step(CHARGE_SPEED * dt)
			if not charge_hit and _under(p, 1.75, -5.2, 2.0):
				charge_hit = true
				p.take_damage(32.0)
				var l := to_local(p.global_position)
				p.velocity += global_transform.basis * Vector3(signf(l.x) * 7.0, 8.0, -5.0)   # up off the tusks
				G.play("thunk", p.global_position, 4.0, 0.6)
			if global_position.distance_to(was) < CHARGE_SPEED * dt * 0.5 or st > 3.0:
				G.play("stomp", head.global_position, 8.0, 0.4)
				G.main.shake(0.7)
				G.main.spawn_burst(head.global_position, Color(0.4, 0.33, 0.25), 30, 7.0)
				_to("slam")
		"slam":
			# head in the wall. this is when you go round the side of it
			nod = 0.25 + sin(t * 25.0) * 0.04
			gape = 0.9
			if charges > 0 and st > 0.35:   # round again
				charges -= 1
				fresh = false
				G.play("trumpet", head.global_position, 1.0, 1.1)
				_to("charge_wind")
			elif st > 0.9:
				charge_cd = 4.0 if bare else 6.0
				_to("walk")
		"stomp_wind":
			pitch = 0.32 * clampf(st / STOMP_WINDUP, 0.0, 1.0)
			_turn(ang, TURN * dt)
			if to.length() > 5.0:
				_step(WALK * 0.6 * dt)
			curl = 0.1
			if st > STOMP_WINDUP:
				_stomp()
				_to("stomp")
		"stomp":
			pitch = -0.06
			drop = 0.25
			if st > 0.35:
				stomp_cd = 4.0 if bare else 5.5
				_to("walk")
		"off_wind":
			# get off me: winds itself up, then goes right round
			swish = 0.2
			nod = -0.2
			drop = 0.25 * clampf(st / OFF_WINDUP, 0.0, 1.0)
			if st > OFF_WINDUP:
				charge_hit = false
				G.play("swing", head.global_position, 6.0, 0.4)
				G.play("trumpet", head.global_position, 0.0, 1.3)
				_to("off")
		"off":
			swish = -0.2
			flare = 1.2
			_turn(TAU, TAU / OFF_TIME * dt)
			if not charge_hit and to.length() < OFF_REACH:
				charge_hit = true
				p.take_damage(16.0)
				p.velocity += to.normalized() * 17.0 + Vector3(0, 4.0, 0)
				G.play("thunk", p.global_position, 4.0, 0.7)
			if st > OFF_TIME:
				crowd = 0.0
				_to("walk")
		"stagger":
			nod = 0.35
			gape = 0.9
			drop = 0.2 + sin(t * 22.0) * 0.04
			if st > STAGGER:
				_to("walk")
		"strip":
			pitch = 0.2
			gape = 1.0
			flare = 1.2
			curl = 0.14
			if st > 1.0:
				_to("walk")
		"dead":
			drop = 1.45
			nod = -0.5
			gape = 0.7
			if st > 2.6 and not opened:
				opened = true
				G.level.open_exit(global_position)
				G.main.hud.flash_msg("it's dead again. there's a door now.")
	if awake and not dead:
		_crush(p, dt)
		_smash()
		if not bare:
			_fire(p, dt)
	var quick := minf(1.0, dt * (20.0 if state in ["stomp", "off", "charge"] else 6.0))
	body.position.y = lerpf(body.position.y, -drop + (sin(t * 5.0) * 0.04 if state == "walk" else 0.0), minf(1.0, dt * (2.0 if dead else 10.0)))
	body.rotation.x = lerpf(body.rotation.x, pitch + flinch * 0.04, quick)
	body.rotation.z = lerpf(body.rotation.z, 0.3 if dead else sin(t * 2.5) * 0.03, minf(1.0, dt * 2.0))
	head.rotation.x = lerpf(head.rotation.x, nod, quick)
	head.rotation.y = lerp_angle(head.rotation.y, 0.0 if dead or state == "charge" else clampf(ang, -0.5, 0.5), minf(1.0, dt * 4.0))
	jaw.rotation.x = lerpf(jaw.rotation.x, -gape * 0.6, quick)
	for e in ears:
		e[0].rotation.y = lerpf(e[0].rotation.y, e[1] * (0.9 - flare * 0.9) * -1.0, minf(1.0, dt * 6.0))
	var live := 0.0 if dead else 1.0
	for i in trunks.size():
		var joints: Array = trunks[i][0]
		for k in joints.size():
			var j: Node3D = joints[k]
			j.rotation.x = lerp_angle(j.rotation.x, (trunks[i][1][k] + curl + sin(t * 1.9 - k * 0.55 + i * 2.0) * 0.09) * live - 0.1 * (1.0 - live), quick)
			j.rotation.y = lerp_angle(j.rotation.y, (swish + (trunks[i][2] if k == 0 else 0.0) + sin(t * 1.3 - k * 0.5 + i) * 0.07) * live, quick)
	for i in tail.size():
		tail[i].rotation.y = sin(t * 2.2 - i * 0.5) * 0.14 * live
	for w in weak:
		if w.hp <= 0.0:
			continue
		w.flash = maxf(0.0, w.flash - delta * 5.0)
		for g in w.geo:
			g.set_instance_shader_parameter("flash", w.flash)
		if w in inner:
			w.vis.scale = Vector3.ONE * (1.0 + sin(t * 4.0 + w.position.z) * 0.06)
	for g in guns.values():
		if g["on"]:
			g["lit"].emission_energy_multiplier = 3.5 + g["part"].flash * 10.0
	_update_legs(dt)


func _turn(ang: float, step: float) -> void:
	rotation.y += clampf(ang, -step, step)


func _step(d: float) -> void:
	var off := global_position - global_transform.basis.z * d - arena
	global_position = arena + Vector3(clampf(off.x, -roam, roam), 0, clampf(off.z, -roam, roam))


func _under(p, half: float, z0: float, z1: float) -> bool:
	var l := to_local(p.global_position)
	return absf(l.x) < half and l.z > z0 and l.z < z1


## You can't just stand under it.
func _crush(p, dt: float) -> void:
	crush_cd -= dt
	if crush_cd <= 0.0 and _under(p, 1.35, -2.8, 2.8):
		crush_cd = 1.1
		p.take_damage(8.0)
		var l := to_local(p.global_position)
		p.velocity += global_transform.basis.x * (1.0 if l.x >= 0.0 else -1.0) * 13.0 + Vector3(0, 3.0, 0)
		G.play("stomp", p.global_position, 0.0, 0.8)


## Anything standing where it wants to be, isn't.
func _smash() -> void:
	for q in G.level.pillars.duplicate():
		var l := to_local(q.global_position)
		if absf(l.x) < 1.9 and l.z > -4.3 and l.z < 3.2:
			G.level.smash_pillars(q.global_position, 0.5)


func _stomp() -> void:
	var at := to_global(Vector3(0, 0, -1.8))
	G.play("stomp", at, 8.0, 0.4)
	G.play("boom", at, 0.0, 0.7)
	G.main.shake(0.8)
	G.main.spawn_burst(at + Vector3(0, 0.3, 0), Color(0.45, 0.35, 0.25), 24, 9.0)
	var w := WAVE.new()
	w.position = Vector3(at.x, 0, at.z)
	G.main.world.add_child(w)


## Out of the trunk, a fan of six. Bat them back if you like.
func _spew(p) -> void:
	var end: Node3D = trunks[0][0][-1]
	var from := end.to_global(Vector3(0, 0, -0.4))
	var aim: Vector3 = (p.global_position + Vector3(0, 1.0, 0) - from).normalized()
	for k in 6:
		var s := Spore.new()
		G.main.world.add_child(s)
		s.global_position = from
		s.vel = aim.rotated(Vector3.UP, (k - 2.5) * 0.09) * (13.0 + k % 3)
	G.play("splat", head.global_position, 2.0, 0.7)
	G.play("spore", head.global_position, 2.0, 0.6)


# ---------------------------------------------------------------- guns

func _shoot(kind: String, from: Vector3, dir: Vector3, speed: float) -> void:
	var o := ORDNANCE.new()
	o.kind = kind
	o.vel = dir * speed
	o.position = from
	G.main.world.add_child(o)


func _fire(p, dt: float) -> void:
	var chest: Vector3 = p.global_position + Vector3(0, 1.0, 0)
	var armed: bool = state in ["walk", "stomp", "slam"]
	for g in launchers:
		if guns[g["name"]]["on"]:
			_launcher(g, chest, armed, dt)
	if guns["cannon"]["on"]:
		_cannon(chest, armed, dt)
	if guns["javelins"]["on"]:
		_javelins(p, armed, dt)


## Three in a row, straight at you. They bend a little on the way, so run across them, not back.
func _launcher(g: Dictionary, chest: Vector3, armed: bool, dt: float) -> void:
	var gun: Node3D = g["gun"]
	var l := body.to_local(chest) - body.to_local(gun.global_position)
	var yaw := atan2(-l.x, -l.z)
	# only its own side and the front
	var sees: bool = yaw * -g["side"] > -0.5 and absf(yaw) < 2.4
	if sees:
		gun.rotation.y += clampf(wrapf(yaw - gun.rotation.y, -PI, PI), -2.5 * dt, 2.5 * dt)
		gun.rotation.x = lerpf(gun.rotation.x, atan2(l.y, Vector2(l.x, l.z).length()), minf(1.0, dt * 5.0))
	g["cd"] -= dt
	if g["cd"] <= 0.0 and armed and sees:
		g["cd"] = 3.4
		g["left"] = 3
		g["gap"] = 0.0
		G.play("blip", gun.global_position, 2.0, 1.2)
	if g["left"] > 0:
		g["gap"] -= dt
		if g["gap"] <= 0.0:
			g["gap"] = 0.28
			g["left"] -= 1
			var muzzle := gun.to_global(Vector3(randf_range(-0.16, 0.16), randf_range(-0.14, 0.14), -0.9))
			var dir := (-gun.global_transform.basis.z + Vector3(randf_range(-1, 1), randf_range(-0.5, 0.5), randf_range(-1, 1)) * 0.05).normalized()
			_shoot("rocket", muzzle, dir, 15.0)
			G.play("fizzle", muzzle, 2.0, 1.2)


## A red line on you, then it stops following, then it goes off.
func _cannon(chest: Vector3, armed: bool, dt: float) -> void:
	cannon_cd -= dt
	var l := body.to_local(chest) - body.to_local(cannon.global_position)
	var locked := cannon_t > 0.75
	if not locked:
		turret.rotation.y += clampf(wrapf(atan2(-l.x, -l.z) - turret.rotation.y, -PI, PI), -1.9 * dt, 1.9 * dt)
		cannon.rotation.x = lerpf(cannon.rotation.x, clampf(atan2(l.y, Vector2(l.x, l.z).length()), -0.8, 0.2), minf(1.0, dt * 6.0))
	var muzzle := cannon.to_global(Vector3(0, 0, -2.4))
	var dir := -cannon.global_transform.basis.z
	if cannon_t < 0.0:
		if armed and cannon_cd <= 0.0 and dir.dot((chest - muzzle).normalized()) > 0.97:
			cannon_t = 0.0
			G.play("blip", muzzle, 4.0, 0.7)
	else:
		cannon_t += dt
		if cannon_t > 1.0:
			cannon_t = -1.0
			cannon_cd = 7.0
			_shoot("shell", muzzle, dir, 34.0)
			G.play("boom", muzzle, 3.0, 1.5)
			G.main.shake(0.3)
	sight.visible = cannon_t >= 0.0
	if sight.visible:
		var q := PhysicsRayQueryParameters3D.create(muzzle, muzzle + dir * 30.0, 1 | 16)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		var far: float = 30.0 if hit.is_empty() else muzzle.distance_to(hit["position"])
		var fat := 2.5 if locked else 1.0
		var x := dir.cross(Vector3.UP).normalized()
		sight.global_transform = Transform3D(Basis(x * fat, x.cross(dir) * fat, -dir * far), muzzle + dir * far * 0.5)


## Straight up to the roof, and then down on your head. The red ring follows you, then it stops.
func _javelins(p, armed: bool, dt: float) -> void:
	if rockets_left <= 0:
		rocket_cd -= dt
		if rocket_cd <= 0.0 and armed:
			rocket_cd = 5.0
			rockets_left = 4
			rocket_t = 0.0
		return
	rocket_t -= dt
	if rocket_t > 0.0:
		return
	rocket_t = 0.4
	rockets_left -= 1
	var o := ORDNANCE.new()
	o.kind = "javelin"
	o.position = pods.to_global(Vector3(randf_range(-0.3, 0.3), 0.5, -0.5))
	# the first right on you, the rest round about
	o.offset = Vector3.ZERO if rockets_left == 3 else Vector3(randf_range(-2.8, 2.8), 0, randf_range(-2.8, 2.8))
	o.mark = _flat(p.global_position) + o.offset
	o.arena = arena
	G.main.world.add_child(o)
	G.play("fizzle", o.position, 3.0, 0.9)
