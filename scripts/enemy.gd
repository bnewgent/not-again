extends CharacterBody3D
class_name Enemy
## Glitch rats, spore shrooms, dust moths, the small roaches the boss sheds, and out in the woods
## raccoons that steal your bullets, deer that only move when you're not looking, and owls that tell.

enum Kind { RAT, SHROOM, MOTH, ROACH, RACCOON, DEER, OWL }

const GLITCH := preload("res://shaders/glitch.gdshader")
const CLOUD := preload("res://scripts/spore_cloud.gd")
const WING := preload("res://shaders/moth_wing.gdshader")

var kind: int = Kind.RAT
var hp := 30.0
var speed := 6.0
var active := false
var attack_cd := 0.0
var shoot_cd := 2.0
var model: Node3D
var geo: Array = []
var col := Color(0.3, 1.0, 0.4)
var flash := 0.0
var waypoint := Vector3.ZERO
var path_t := 0.0
var knock := Vector3.ZERO
var t := 0.0
var seed_v := 0.0
var squeak_t := 0.0
var dying := false
var bite := 17.0           # six of anything and you're done
var startle := 0.0           # the beat between a rat seeing you and rushing you

const STARTLE := 0.35
const HEARING := 18.0        # how far off a gunshot brings rats over
var hunt = null              # where it heard a shot. it sneaks over, still silent
var flank := 0.0             # which side it swings round to when there's room
const STEM_H := 1.1          # mushroom stalk. the only place that hurts it
var stem: CollisionShape3D
var puff_cd := 0.0

# dust moth
const MOTH_SPEED := 2.8
const MOTH_SWOOP := 5.2      # still under Player.WALK
const MOTH_WINDUP := 0.55
var rest := 0.8              # circling time before the next swoop
var eyes: Array = []
var eye_mat := G.emat(Color(1.0, 0.06, 0.03), 3.0)   # what its eyes turn to once it has seen you
var wings: Array = []        # [pivot, side, phase]
var roost := Vector3.ZERO    # where it hangs about until it sees you
var moth_state := "roost"    # roost, circle, windup, swoop
var moth_t := 0.0
var swoop_to := Vector3.ZERO
var bit := false

# raccoon: goes for any bullet lying about and takes it home
const LOOT_RANGE := 18.0
var den := Vector3.ZERO
var carried := 0
var loot = null              # the BulletPickup it's after
var look_t := 0.0
var wander := Vector3.ZERO
var wander_t := 0.0
static var told_t := 0       # ms, so a raid doesn't fill the screen with messages

# deer: still as a photo while you look at it. look away and it comes
var deer_back := 0.0         # after a hit, it bounds off for a bit
var step_t := 0.0
var legs: Array = []

# owl: sits up a tree turning its head. if it sees you, everything near hears about it
const OWL_FOV := 0.72        # cos of the half-angle it sees in
const OWL_RANGE := 24.0
const OWL_NOTICE := 0.6      # seconds in its eyes before it shrieks
var head: Node3D
var head_turn := 0.0
var turn_wait := 0.0
var notice := 0.0
var shriek_cd := 0.0
var gaze: SpotLight3D
var owl_eye := G.emat(Color(1.0, 0.75, 0.2), 0.5)


func _ready() -> void:
	seed_v = randf() * 100.0
	t = seed_v
	collision_layer = 4
	# nothing bumps into each other: a pack would jam solid in a two-tile aisle.
	# rats and roaches keep apart by steering instead (_spread)
	collision_mask = 1
	model = Node3D.new()
	add_child(model)
	var mult := 1.0 + 0.12 * (G.floor_num - 1)
	match kind:
		Kind.RAT:
			_build_rat()
			hp = 30.0 * mult
			speed = minf(4.8 + 0.2 * G.floor_num, 5.6)   # always under Player.WALK (6.175), so you can back off
		Kind.SHROOM:
			_build_shroom()
			hp = 60.0 * mult
			collision_mask = 1
		Kind.ROACH:
			_build_roach()
			hp = 20.0 * mult
			speed = 4.4
			bite = 10.0
			flank = 0.0
		Kind.MOTH:
			_build_moth()
			hp = 60.0   # always one good shot
			collision_mask = 1
			position.y = randf_range(1.9, 2.3)
			roost = position
		Kind.RACCOON:
			_build_raccoon()
			hp = 45.0 * mult
			speed = 5.4      # you can run one down
			bite = 12.0
			den = position
		Kind.DEER:
			_build_deer()
			hp = 150.0 * mult   # two rounds sober, one if you're high
			speed = 7.0         # faster than you. only while you're not looking at it
			bite = 25.0
		Kind.OWL:
			_build_owl()
			hp = 30.0
			collision_mask = 0  # perched, never moves
			head_turn = randf_range(-2.0, 2.0)
	G.main.enemies.append(self)
	shoot_cd = randf_range(1.0, 3.0)
	squeak_t = randf_range(1.0, 5.0)
	flank = [-1.0, 0.0, 1.0][randi() % 3]


# ---------------------------------------------------------------- models

func _glitch_mat(c: Color, glow := 1.6, real := Color(0.3, 0.27, 0.24), sober_glow := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GLITCH
	m.set_shader_parameter("color", c)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("real_color", real)
	m.set_shader_parameter("sober_glow", sober_glow)
	return m


func _part(mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO, flashy := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	model.add_child(mi)
	if flashy:
		geo.append(mi)
		if mat is ShaderMaterial and (mat as ShaderMaterial).shader == GLITCH:
			mi.set_instance_shader_parameter("seed", seed_v + geo.size())
	return mi


func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _cyl(rt: float, rb: float, h: float, segs := 10) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = segs
	return c


func _sph(r: float, h: float, hemi := false) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = h
	s.is_hemisphere = hemi
	s.radial_segments = 14
	s.rings = 7
	return s


func _shape(sh: Shape3D, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = sh
	cs.position = pos
	add_child(cs)


func _build_rat() -> void:
	var cols := [Color(0.3, 1.0, 0.3), Color(1.0, 0.2, 0.8), Color(0.2, 0.9, 1.0), Color(1.0, 0.9, 0.2)]
	col = cols[randi() % cols.size()]
	var m := _glitch_mat(col, 1.8, Color.from_hsv(randf_range(0.05, 0.1), randf_range(0.15, 0.35), randf_range(0.18, 0.32)))
	_part(_box(Vector3(0.45, 0.38, 0.75)), m, Vector3(0, 0.3, 0))
	_part(_box(Vector3(0.32, 0.3, 0.34)), m, Vector3(0, 0.4, -0.5))
	_part(_box(Vector3(0.16, 0.14, 0.18)), m, Vector3(0, 0.34, -0.72))
	for sx in [-1.0, 1.0]:
		_part(_box(Vector3(0.13, 0.15, 0.04)), m, Vector3(sx * 0.13, 0.6, -0.46))
		_part(_box(Vector3(0.05, 0.05, 0.03)), G.emat(Color(1, 0.05, 0.05), 1.2), Vector3(sx * 0.09, 0.45, -0.67), Vector3.ZERO, false)
		for lz in [-0.25, 0.25]:
			_part(_box(Vector3(0.09, 0.15, 0.09)), m, Vector3(sx * 0.18, 0.07, lz))
	_part(_box(Vector3(0.05, 0.05, 0.75)), m, Vector3(0, 0.28, 0.7), Vector3(0.35, 0, 0))
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.5, 0.5, 0.95)
	_shape(sh, Vector3(0, 0.3, -0.1))


func _build_shroom() -> void:
	var hues := [0.85, 0.05, 0.75, 0.95]
	col = Color.from_hsv(hues[randi() % hues.size()], 0.85, 1.0)
	_part(_cyl(0.18, 0.26, STEM_H), G.neon_mat(Color(0.8, 0.75, 0.65), Color(1, 1, 1), 0.15, 0.0, 1.0, 0.4), Vector3(0, STEM_H * 0.5, 0))
	_part(_sph(0.65, 0.65), _glitch_mat(col, 1.4, Color(0.55, 0.12, 0.08)), Vector3(0, STEM_H + 0.17, 0))
	var spot := StandardMaterial3D.new()
	spot.albedo_color = Color(0.9, 0.88, 0.8)
	for i in 7:
		var a := randf() * TAU
		var e := randf_range(0.3, 1.2)
		var p := Vector3(cos(a) * sin(e) * 0.6, cos(e) * 0.3 + STEM_H + 0.17, sin(a) * sin(e) * 0.6)
		_part(_sph(0.07, 0.14), spot, p, Vector3.ZERO, false)
	# one big eye on the stem
	_part(_sph(0.11, 0.22), G.emat(Color(1, 0.95, 0.9), 0.4), Vector3(0, 0.62, -0.18), Vector3.ZERO, false)
	_part(_sph(0.05, 0.1), _black(), Vector3(0, 0.62, -0.27), Vector3.ZERO, false)
	var sh := CylinderShape3D.new()
	sh.radius = 0.26
	sh.height = STEM_H
	_shape(sh, Vector3(0, STEM_H * 0.5, 0))
	stem = get_child(get_child_count() - 1)
	_shape(_sph(0.65, 0.65).create_convex_shape(), Vector3(0, STEM_H + 0.17, 0))


func _build_roach() -> void:
	col = Color(1.0, 0.45, 0.08)
	var m := _glitch_mat(col, 1.1, Color(0.27, 0.12, 0.06))
	var dark := _glitch_mat(Color(0.9, 0.2, 0.1), 0.8, Color(0.13, 0.06, 0.04))
	for i in 3:
		_part(_sph(0.2, 0.4), m, Vector3(0, 0.15, -0.14 + i * 0.17)).scale = Vector3(1.0 - i * 0.12, 0.5, 0.8)
	_part(_sph(0.11, 0.22), dark, Vector3(0, 0.13, -0.34)).scale = Vector3(1.1, 0.7, 0.9)
	for sx in [-1.0, 1.0]:
		_part(_box(Vector3(0.012, 0.012, 0.36)), dark, Vector3(sx * 0.11, 0.2, -0.54), Vector3(0.25, -sx * 0.4, 0))
		for k in 3:
			_part(_box(Vector3(0.26, 0.022, 0.022)), dark, Vector3(sx * 0.27, 0.09, -0.16 + k * 0.17), Vector3(0, sx * (0.4 - k * 0.4), -sx * 0.45))
	var sh := SphereShape3D.new()
	sh.radius = 0.26
	_shape(sh, Vector3(0, 0.27, 0))


func _wing_mesh(pts: Array, center: Vector2) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in pts.size():
		for q in [center, pts[i], pts[(i + 1) % pts.size()]]:
			st.set_uv(q)
			st.add_vertex(Vector3(q.x, 0, q.y))
	return st.commit()


func _build_moth() -> void:
	col = Color(1.0, 0.45, 0.1)
	var fur := _glitch_mat(Color(0.65, 0.25, 1.0), 1.0, Color(0.34, 0.31, 0.27))
	var dark := _glitch_mat(Color(1.0, 0.5, 0.1), 1.0, Color(0.2, 0.17, 0.14))
	var body := _part(_sph(0.13, 0.26), fur, Vector3(0, 0, -0.12))
	body.scale = Vector3(1.1, 1.0, 1.3)
	for i in 4:   # tapering, banded abdomen
		var r := 0.125 - i * 0.02
		_part(_sph(r, r * 2.0), dark if i % 2 == 0 else fur, Vector3(0, -0.01 - i * 0.012, 0.08 + i * 0.115))
	_part(_sph(0.085, 0.17), fur, Vector3(0, 0.0, -0.33))
	var eye := _glitch_mat(Color(1.0, 0.08, 0.05), 2.2, Color(0.05, 0.03, 0.03))
	for sx in [-1.0, 1.0]:
		eyes.append(_part(_sph(0.045, 0.09), eye, Vector3(sx * 0.065, 0.02, -0.37)))
		# feathered antennae
		_part(_box(Vector3(0.014, 0.014, 0.34)), dark, Vector3(sx * 0.12, 0.07, -0.53), Vector3(0.25, -sx * 0.45, 0))
		for k in 4:
			_part(_box(Vector3(0.11 - k * 0.018, 0.008, 0.016)), dark, Vector3(sx * (0.075 + k * 0.032), 0.04 + k * 0.02, -0.44 - k * 0.065), Vector3(0, -sx * 0.45, 0))
		for k in 3:
			_part(_box(Vector3(0.2, 0.014, 0.014)), dark, Vector3(sx * 0.15, -0.12, -0.2 + k * 0.1), Vector3(0, 0, -sx * 0.7))
	var fore := _wing_mesh([Vector2(0, -0.14), Vector2(0.4, -0.46), Vector2(0.85, -0.66), Vector2(1.2, -0.68), Vector2(1.28, -0.5), Vector2(1.16, -0.33), Vector2(1.15, -0.12), Vector2(0.98, -0.06), Vector2(0.9, 0.1), Vector2(0.68, 0.08), Vector2(0.45, 0.17), Vector2(0, 0.12)], Vector2(0.55, -0.2))
	var hind := _wing_mesh([Vector2(0, -0.02), Vector2(0.45, 0.0), Vector2(0.82, 0.12), Vector2(0.92, 0.34), Vector2(0.8, 0.46), Vector2(0.76, 0.64), Vector2(0.58, 0.66), Vector2(0.46, 0.8), Vector2(0.28, 0.68), Vector2(0.06, 0.4)], Vector2(0.42, 0.34))
	for side in [1.0, -1.0]:
		for w in [[fore, Vector2(0.8, -0.32), 0.2, 0.0, 0.02], [hind, Vector2(0.52, 0.36), 0.16, 0.5, 0.0]]:
			var pivot := Node3D.new()
			pivot.position = Vector3(side * 0.06, 0.05 + w[4], -0.05)
			model.add_child(pivot)
			var mat := ShaderMaterial.new()
			mat.shader = WING
			mat.set_shader_parameter("eye", w[1])
			mat.set_shader_parameter("eye_r", w[2])
			var mi := MeshInstance3D.new()
			mi.mesh = w[0]
			mi.material_override = mat
			mi.scale.x = side
			pivot.add_child(mi)
			geo.append(mi)
			wings.append([pivot, side, w[3]])
	var sh := SphereShape3D.new()
	sh.radius = 0.5
	_shape(sh, Vector3.ZERO)


## Grey and fat, black mask, ringed tail. High, the mask is a neon band.
func _build_raccoon() -> void:
	col = Color(0.2, 0.9, 1.0)
	var fur := _glitch_mat(Color(0.6, 0.3, 1.0), 1.3, Color(0.36, 0.34, 0.31))
	var pale := _glitch_mat(Color(0.9, 0.9, 1.0), 1.0, Color(0.68, 0.66, 0.6))
	var dark := _glitch_mat(Color(0.1, 1.0, 1.0), 2.6, Color(0.05, 0.05, 0.05))
	_part(_sph(0.3, 0.6), fur, Vector3(0, 0.36, 0.05)).scale = Vector3(1.0, 0.8, 1.35)
	_part(_sph(0.2, 0.4), fur, Vector3(0, 0.45, -0.38)).scale = Vector3(1.05, 0.9, 0.95)
	_part(_sph(0.14, 0.28), pale, Vector3(0, 0.44, -0.5)).scale = Vector3(1.2, 0.75, 0.9)
	_part(_sph(0.07, 0.14), pale, Vector3(0, 0.39, -0.63)).scale = Vector3(0.8, 0.7, 1.4)
	_part(_sph(0.025, 0.05), _black(), Vector3(0, 0.41, -0.73), Vector3.ZERO, false)
	_part(_box(Vector3(0.34, 0.075, 0.1)), dark, Vector3(0, 0.49, -0.5))   # the mask
	for sx in [-1.0, 1.0]:
		_part(_sph(0.025, 0.05), G.emat(Color(1.0, 0.85, 0.5), 0.35), Vector3(sx * 0.07, 0.5, -0.56), Vector3.ZERO, false)
		_part(_box(Vector3(0.09, 0.1, 0.04)), fur, Vector3(sx * 0.12, 0.62, -0.36), Vector3(0, 0, sx * 0.3))
		for lz in [-0.22, 0.26]:
			var leg := _part(_box(Vector3(0.09, 0.22, 0.09)), dark if lz < 0 else fur, Vector3(sx * 0.17, 0.11, lz))
			legs.append(leg)
	for k in 6:   # ringed tail
		_part(_sph(0.085 - k * 0.006, 0.15), dark if k % 2 == 0 else fur, Vector3(0, 0.36 - k * 0.02, 0.45 + k * 0.1))
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.5, 0.6, 1.0)
	_shape(sh, Vector3(0, 0.32, 0))


## A whitetail doe or buck. Sober it's a deer, eyes catching the light. High, the antlers burn.
func _build_deer() -> void:
	col = Color(1.0, 0.25, 0.7)
	var hide := _glitch_mat(Color(1.0, 0.5, 0.2), 1.0, Color(0.36, 0.25, 0.15))
	var belly := _glitch_mat(Color(1.0, 0.8, 0.6), 0.8, Color(0.62, 0.56, 0.48))
	var horn := _glitch_mat(Color(1.0, 0.2, 0.8), 3.2, Color(0.5, 0.45, 0.36))
	_part(_box(Vector3(0.5, 0.55, 1.25)), hide, Vector3(0, 1.12, 0))
	_part(_box(Vector3(0.44, 0.15, 1.0)), belly, Vector3(0, 0.86, 0))
	_part(_box(Vector3(0.2, 0.62, 0.24)), hide, Vector3(0, 1.48, -0.6), Vector3(0.55, 0, 0))
	head = Node3D.new()
	head.position = Vector3(0, 1.78, -0.78)
	model.add_child(head)
	var hp_ := [[_box(Vector3(0.22, 0.24, 0.36)), hide, Vector3(0, 0, -0.08)], [_box(Vector3(0.14, 0.14, 0.18)), hide, Vector3(0, -0.04, -0.33)],
		[_box(Vector3(0.08, 0.06, 0.05)), _black(), Vector3(0, -0.02, -0.43)]]
	for q in hp_:
		var mi := _part(q[0], q[1], Vector3.ZERO)
		mi.reparent(head, false)
		mi.position = q[2]
	for sx in [-1.0, 1.0]:
		# eyeshine: a real deer's eyes throw the light back at you
		var eye := _part(_sph(0.03, 0.06), G.emat(Color(0.75, 1.0, 0.85), 0.9), Vector3.ZERO, Vector3.ZERO, false)
		eye.reparent(head, false)
		eye.position = Vector3(sx * 0.11, 0.05, -0.16)
		var ear := _part(_box(Vector3(0.06, 0.2, 0.12)), hide, Vector3.ZERO)
		ear.reparent(head, false)
		ear.position = Vector3(sx * 0.14, 0.16, 0.04)
		ear.rotation.z = -sx * 0.7
		# antlers: a beam curving forward with three tines
		var beam := _part(_box(Vector3(0.04, 0.04, 0.42)), horn, Vector3.ZERO)
		beam.reparent(head, false)
		beam.position = Vector3(sx * 0.15, 0.32, -0.04)
		beam.rotation = Vector3(0.5, sx * 0.35, 0)
		var base := _part(_box(Vector3(0.04, 0.24, 0.04)), horn, Vector3.ZERO)
		base.reparent(head, false)
		base.position = Vector3(sx * 0.1, 0.2, 0.06)
		base.rotation.z = -sx * 0.4
		for k in 3:
			var tine := _part(_box(Vector3(0.03, 0.2 - k * 0.03, 0.03)), horn, Vector3.ZERO)
			tine.reparent(head, false)
			tine.position = Vector3(sx * (0.16 + k * 0.03), 0.42 + k * 0.02, 0.06 - k * 0.12)
			tine.rotation.z = -sx * 0.15
		for lz in [-0.5, 0.5]:
			var leg := _part(_box(Vector3(0.08, 0.86, 0.08)), hide, Vector3(sx * 0.17, 0.43, lz))
			legs.append(leg)
	_part(_box(Vector3(0.12, 0.2, 0.06)), belly, Vector3(0, 1.3, 0.64), Vector3(-0.5, 0, 0))
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.55, 1.5, 1.35)
	_shape(sh, Vector3(0, 1.05, -0.05))
	var sh2 := BoxShape3D.new()
	sh2.size = Vector3(0.35, 0.5, 0.5)
	_shape(sh2, Vector3(0, 1.75, -0.8))


## A great horned owl. Ear tufts, a pale face, eyes that catch the light. High, you can see where
## it's looking: its gaze lights the ground.
func _build_owl() -> void:
	col = Color(1.0, 0.8, 0.2)
	var feather := _glitch_mat(Color(1.0, 0.6, 0.1), 1.2, Color(0.33, 0.25, 0.17))
	var face := _glitch_mat(Color(1.0, 0.9, 0.3), 1.8, Color(0.58, 0.5, 0.38))
	_part(_sph(0.24, 0.6), feather, Vector3(0, 0.3, 0)).scale = Vector3(1.0, 1.0, 0.9)
	_part(_sph(0.16, 0.2), face, Vector3(0, 0.22, -0.1)).scale = Vector3(1.0, 1.4, 0.6)   # pale chest
	for sx in [-1.0, 1.0]:
		var w := _part(_sph(0.12, 0.5), feather, Vector3(sx * 0.2, 0.3, 0.03))
		w.scale = Vector3(0.6, 1.0, 1.0)
		_part(_box(Vector3(0.04, 0.08, 0.04)), _black(), Vector3(sx * 0.07, 0.02, -0.05))
	head = Node3D.new()
	head.position = Vector3(0, 0.66, 0)
	model.add_child(head)
	var parts := [[_sph(0.2, 0.36), feather, Vector3.ZERO, Vector3(1.0, 1.0, 0.95)], [_sph(0.17, 0.34), face, Vector3(0, -0.01, -0.12), Vector3(1.0, 0.95, 0.4)],
		[_box(Vector3(0.04, 0.08, 0.05)), _black(), Vector3(0, -0.06, -0.21), Vector3.ONE]]
	for q in parts:
		var mi := _part(q[0], q[1], Vector3.ZERO)
		mi.reparent(head, false)
		mi.position = q[2]
		mi.scale = q[3]
	for sx in [-1.0, 1.0]:
		var e := _part(_sph(0.045, 0.09), owl_eye, Vector3.ZERO, Vector3.ZERO, false)
		e.reparent(head, false)
		e.position = Vector3(sx * 0.075, 0.03, -0.18)
		var tuft := _part(_box(Vector3(0.05, 0.14, 0.04)), feather, Vector3.ZERO)
		tuft.reparent(head, false)
		tuft.position = Vector3(sx * 0.12, 0.2, -0.02)
		tuft.rotation.z = -sx * 0.3
	gaze = SpotLight3D.new()
	gaze.light_color = Color(1.0, 0.75, 0.25)
	gaze.light_energy = 0.0
	gaze.spot_range = OWL_RANGE
	gaze.spot_angle = rad_to_deg(acos(OWL_FOV))
	gaze.position = Vector3(0, 0, -0.2)
	gaze.rotation.x = -0.35
	head.add_child(gaze)
	var sh := SphereShape3D.new()
	sh.radius = 0.36
	_shape(sh, Vector3(0, 0.4, 0))


func _black() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0, 0, 0)
	return m


# ---------------------------------------------------------------- AI

func _physics_process(delta: float) -> void:
	if dying:
		return
	flash = maxf(0.0, flash - delta * 5.0)
	for g in geo:
		g.set_instance_shader_parameter("flash", flash)
	if G.state != "play":
		return
	var p = G.player
	if p == null or p.dead:
		return
	var ts := G.enemy_time_scale()
	var dt := delta * ts
	t += dt
	attack_cd -= dt
	puff_cd -= dt
	shoot_cd -= dt
	var to_p: Vector3 = p.global_position - global_position
	var flat := Vector3(to_p.x, 0, to_p.z)
	var dist := flat.length()
	if not active and not G.main.peace and kind != Kind.OWL:
		if dist < (14.0 if kind == Kind.MOTH else 22.0) and _los(p):   # it has to actually see you. no hearing through walls
			_wake()
	match kind:
		Kind.RAT, Kind.ROACH:
			_ai_rat(delta, dt, ts, p, dist, to_p)
		Kind.SHROOM:
			_ai_shroom(dt, p, dist, flat)
		Kind.MOTH:
			_ai_moth(dt, ts, p, flat)
		Kind.RACCOON:
			_ai_raccoon(delta, dt, ts, p, dist)
		Kind.DEER:
			_ai_deer(delta, dt, ts, p, dist, flat)
		Kind.OWL:
			_ai_owl(dt, p)
	if global_position.y < -30.0:
		G.main.enemies.erase(self)
		queue_free()


func _ai_rat(delta: float, dt: float, ts: float, p, dist: float, to_p: Vector3) -> void:
	if not active:
		var creep := Vector3.ZERO
		if hunt != null:
			var w: Vector3 = G.level.next_waypoint(global_position, hunt) - global_position
			w.y = 0.0
			if global_position.distance_to(Vector3(hunt.x, global_position.y, hunt.z)) < 1.5:
				hunt = null
			else:
				creep = w.normalized() * speed * 0.6 * ts
				_face(creep.normalized())
		velocity = Vector3(creep.x, velocity.y - 20.0 * delta, creep.z)
		move_and_slide()
		return
	if startle > 0.0:
		startle -= dt
		model.position.y = maxf(0.0, sin(clampf((STARTLE - startle) / STARTLE, 0.0, 1.0) * PI)) * 0.3
		velocity = Vector3(0, velocity.y - 20.0 * delta, 0)
		move_and_slide()
		_face(Vector3(to_p.x, 0, to_p.z).normalized())
		return
	model.position.y = absf(sin(t * 16.0)) * (0.12 if kind == Kind.RAT else 0.03)
	path_t -= dt
	if path_t <= 0.0:
		path_t = 0.25
		waypoint = G.level.next_waypoint(global_position, _flank_spot(p, to_p, dist))
	var dir := waypoint - global_position
	dir.y = 0.0
	if dir.length() > 0.01:
		dir = dir.normalized()
	if dist > 3.0:
		dir = dir.rotated(Vector3.UP, sin(t * 5.0 + seed_v) * 0.2)
	dir = (dir + _spread()).normalized()
	knock = knock.move_toward(Vector3.ZERO, 20.0 * dt)
	velocity.x = dir.x * speed * ts + knock.x
	velocity.z = dir.z * speed * ts + knock.z
	velocity.y -= 20.0 * delta
	move_and_slide()
	_face(dir)
	if dist < 1.3 and absf(to_p.y) < 1.5 and attack_cd <= 0.0:
		p.take_damage(bite)
		attack_cd = 0.8
		G.play("squeak", global_position, 0.0, randf_range(0.8, 1.2))
	squeak_t -= dt
	if squeak_t <= 0.0:
		squeak_t = randf_range(2.0, 5.0)
		G.play("squeak", global_position, -6.0 if kind == Kind.RAT else -14.0, randf_range(0.7, 1.4) * (1.0 if kind == Kind.RAT else 1.7))


## A nudge away from any of the pack it's right on top of.
func _spread() -> Vector3:
	var push := Vector3.ZERO
	for e in G.main.enemies:
		if e == self or not is_instance_valid(e) or e.kind != kind:
			continue
		var d: Vector3 = global_position - e.global_position
		d.y = 0.0
		var l := d.length()
		if l < 0.75:
			push += (d / l if l > 0.01 else Vector3(cos(seed_v), 0, sin(seed_v))) * (0.75 - l) / 0.75
	return push * 1.6


## Come round the side if there's floor there. Two of them won't line up for one bullet.
func _flank_spot(p, to_p: Vector3, dist: float) -> Vector3:
	var at: Vector3 = p.global_position
	if flank == 0.0 or dist < 3.5 or G.level.plan == null:
		return at
	var out := Vector3(to_p.z, 0, -to_p.x).normalized() * flank * minf(dist * 0.55, 5.0)
	var spot := at + out
	return spot if G.level.plan.walkable(G.level.plan.at(spot)) and G.level.plan.clear(spot, at) else at


## A gunshot. Rats come to see, without a sound. Nothing else cares.
func hear(pos: Vector3) -> void:
	if kind == Kind.RAT and not active and not dying and global_position.distance_to(pos) < HEARING:
		hunt = pos


func _ai_shroom(dt: float, p, dist: float, flat: Vector3) -> void:
	# the countdown keeps running while it can't see you, so it spits the moment it does.
	# it only squashes when you're in view.
	var sees: bool = shoot_cd < 0.6 and active and dist < 28.0 and _los(p)
	var pulse := 1.0 + clampf(0.6 - shoot_cd, 0.0, 0.6) * 0.4 if sees else 1.0
	model.scale = Vector3(pulse, 1.0 / pulse, pulse)
	if not active:
		return
	_face(flat.normalized())
	if sees and shoot_cd <= 0.0:
		shoot_cd = randf_range(1.6, 2.6)
		_shoot(p, global_position + Vector3(0, STEM_H + 0.17, 0), 18.0)
	velocity = Vector3(0, velocity.y - 20.0 * dt, 0)
	move_and_slide()


## Hangs about up near the ceiling with the others. Once one of them sees you they all come:
## circle you out of reach, wind up, and swoop through where you were standing. Keep moving.
func _ai_moth(dt: float, ts: float, p, flat: Vector3) -> void:
	moth_t += dt
	var flap := 9.0
	var spread := 0.55
	var pitch := 0.0
	var target := global_position
	var spd := MOTH_SPEED
	var flutter := 1.0
	match moth_state:
		"roost":
			target = roost + Vector3(sin(t * 0.7 + seed_v) * 0.4, sin(t * 1.3) * 0.15, cos(t * 0.6 + seed_v) * 0.4)
			spd = 0.8
			flutter = 0.15
			flap = 4.0
			spread = 0.3
			if active:
				_moth_to("circle")
		"circle":
			# circling you, out of reach. each one on its own orbit so they don't stack up
			var a := t * 1.3 + seed_v
			var r := 3.5 + fmod(seed_v, 1.5)
			target = p.global_position + Vector3(cos(a) * r, 2.0 + fmod(seed_v, 0.6), sin(a) * r)
			spd = 4.5
			if moth_t > rest and _los(p):
				G.play("flutter", global_position, 4.0, 1.35)
				_moth_to("windup")
		"windup":
			flap = 26.0
			spread = 0.9
			pitch = 0.5
			flutter = 0.0
			if moth_t > MOTH_WINDUP:
				# commits to where you are right now and flies on through. so move
				bit = false
				var at: Vector3 = p.global_position + Vector3(0, 1.2, 0)
				swoop_to = at + (at - global_position).normalized() * 1.5
				_moth_to("swoop")
		"swoop":
			target = swoop_to
			spd = MOTH_SWOOP
			flap = 16.0
			flutter = 0.0
			if not bit and global_position.distance_to(p.global_position + Vector3(0, 1.1, 0)) < 1.2:
				bit = true
				p.take_damage(17.0)
			if bit or global_position.distance_to(swoop_to) < 0.4 or moth_t > 3.0:
				rest = randf_range(1.0, 2.2)
				_moth_to("circle")
	if moth_state == "circle" and G.level.plan != null and not _los(p):
		# no sight of you: come round through the doorways, under the frames
		target = G.level.next_waypoint(global_position, p.global_position)
		target.y = 1.8
	squeak_t -= dt
	if active and squeak_t <= 0.0:
		squeak_t = randf_range(0.7, 1.1)
		G.play("flutter", global_position, -2.0, randf_range(0.85, 1.05))
	var to := target - global_position
	var want := to.limit_length(1.0) * spd
	want += Vector3(sin(t * 3.1 + seed_v), sin(t * 4.7) * 0.8, cos(t * 2.6 + seed_v)) * flutter
	knock = knock.move_toward(Vector3.ZERO, 8.0 * dt)
	velocity = want * ts + knock
	move_and_slide()
	if moth_state in ["windup", "circle"]:
		_face(flat.normalized())
	else:
		_face(Vector3(to.x, 0, to.z).normalized())
	model.rotation.x = lerp_angle(model.rotation.x, pitch, minf(1.0, dt * 5.0))
	if active:
		eye_mat.emission_energy_multiplier = 9.0 if moth_state in ["windup", "swoop"] else 3.0
	for w in wings:
		w[0].rotation.z = w[1] * (0.12 + sin(t * flap - w[2]) * spread)


## Walk toward goal along the floor plan.
func _walk(goal: Vector3, spd: float, delta: float, dt: float, ts: float) -> Vector3:
	path_t -= dt
	if path_t <= 0.0:
		path_t = 0.25
		waypoint = G.level.next_waypoint(global_position, goal)
	var dir := waypoint - global_position
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.05 else Vector3.ZERO
	knock = knock.move_toward(Vector3.ZERO, 20.0 * dt)
	velocity.x = dir.x * spd * ts + knock.x
	velocity.z = dir.z * spd * ts + knock.z
	velocity.y -= 20.0 * delta
	move_and_slide()
	_face(dir)
	return dir


## Doesn't care about you until you're on top of it or you hurt it. Cares a lot about any bullet
## lying on the floor: runs to it, picks it up and takes it back to its den, up to three at a time.
## Its den is where it started. Kill it and it drops what it's carrying; its stash stays at the den.
func _ai_raccoon(delta: float, dt: float, ts: float, p, dist: float) -> void:
	look_t -= dt
	wander_t -= dt
	if loot != null and (not is_instance_valid(loot) or loot.coming):
		loot = null
	if look_t <= 0.0:
		look_t = 0.3
		if loot == null and carried < 3 and not G.main.peace:
			loot = _find_loot()
	var goal: Vector3
	var spd := speed
	var fight: bool = active and dist < 4.0 and carried == 0 and loot == null
	if fight:
		goal = p.global_position   # cornered, or you hit it: it fights
	elif loot != null:
		goal = loot.global_position
	elif carried > 0:
		goal = den
	else:
		if wander_t <= 0.0:
			wander_t = randf_range(1.5, 4.0)
			wander = den + Vector3(randf_range(-2.0, 2.0), 0, randf_range(-2.0, 2.0))
		goal = wander
		spd = speed * 0.3
	var moving := goal.distance_to(global_position) > 0.4
	if moving:
		_walk(goal, spd, delta, dt, ts)
	else:
		velocity = Vector3(0, velocity.y - 20.0 * delta, 0)
		move_and_slide()
	model.position.y = absf(sin(t * 14.0)) * 0.05 if moving and spd > 2.0 else 0.0
	if loot != null and global_position.distance_to(loot.global_position) < 0.75:
		loot.queue_free()
		loot = null
		carried += 1
		G.play("chitter", global_position, 0.0, randf_range(0.9, 1.15))
		if dist < 18.0 and Time.get_ticks_msec() - told_t > 6000:
			told_t = Time.get_ticks_msec()
			G.main.hud.flash_msg("a raccoon took one of your bullets.")
	if carried > 0 and loot == null and global_position.distance_to(Vector3(den.x, global_position.y, den.z)) < 0.8:
		for k in carried:
			var b := BulletPickup.new()
			b.set_meta("stash", true)   # its own pile. it leaves those alone
			b.position = den + Vector3(randf_range(-0.35, 0.35), 0.15, randf_range(-0.35, 0.35))
			G.main.world.add_child(b)
		carried = 0
		G.play("chitter", global_position, -3.0, 0.8)
	if fight and dist < 1.2 and attack_cd <= 0.0:
		p.take_damage(bite)
		attack_cd = 0.9
		G.play("chitter", global_position, 3.0, 0.7)


func _find_loot():
	var best = null
	var bd := LOOT_RANGE
	for b in get_tree().get_nodes_in_group("bullet_pickup"):
		if b.coming or b.has_meta("stash") or b.linear_velocity.length() > 1.0:
			continue
		var taken := false
		for e in G.main.enemies:
			if e != self and e.kind == Kind.RACCOON and e.loot == b:
				taken = true
		if taken:
			continue
		var d := global_position.distance_to(b.global_position)
		if d < bd:
			bd = d
			best = b
	return best


## Is any of it on your screen, with nothing in the way?
func _watched(p) -> bool:
	var cam: Camera3D = p.cam
	for at in [global_position + Vector3(0, 1.1, 0), global_position + Vector3(0, 1.8, 0) + global_basis * Vector3(0, 0, -0.8)]:
		if cam.is_position_in_frustum(at):
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, at, 1)
			if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				return true
	return false


## Grazing until it sees you. Then: while it's on your screen it doesn't move at all, just stares.
## Look away and it comes, faster than you can walk, with a twig snapping now and then.
## When it reaches you it rams you and bounds off, then starts again.
func _ai_deer(delta: float, dt: float, ts: float, p, dist: float, flat: Vector3) -> void:
	if not active:
		head.rotation.x = lerp_angle(head.rotation.x, -0.9 + sin(t * 0.8) * 0.15, minf(1.0, dt * 3.0))   # head down, grazing
		velocity = Vector3(0, velocity.y - 20.0 * delta, 0)
		move_and_slide()
		return
	head.rotation.x = lerp_angle(head.rotation.x, 0.0, minf(1.0, dt * 8.0))
	if deer_back > 0.0:
		deer_back -= dt
		var away := -flat.normalized()
		velocity = Vector3(away.x * speed * 0.8 * ts, velocity.y - 20.0 * delta, away.z * speed * 0.8 * ts)
		move_and_slide()
		_face(away)
		_trot(dt, 12.0)
		return
	if _watched(p):
		velocity = Vector3(0, velocity.y - 20.0 * delta, 0)
		move_and_slide()
		return   # not even turning its head
	_walk(p.global_position, speed, delta, dt, ts)
	_trot(dt, 14.0)
	step_t -= dt
	if step_t <= 0.0:
		step_t = randf_range(0.7, 1.4)
		G.play("twig", global_position, -1.0, randf_range(0.8, 1.2))
	if dist < 1.7 and absf(flat.length()) < 1.7:
		p.take_damage(bite)
		G.play("thunk", global_position, 4.0, 0.6)
		G.main.shake(0.6)
		deer_back = 1.1


func _trot(dt: float, rate: float) -> void:
	for k in legs.size():
		legs[k].rotation.x = sin(t * rate + k * PI * 0.5) * 0.5


## Sits on its branch and turns its head, a long look one way then the other. If you're in its
## eyes for a moment it shrieks, and everything nearby wakes and comes for you.
func _ai_owl(dt: float, p) -> void:
	shriek_cd -= dt
	turn_wait -= dt
	var eye_at := head.global_position
	var to: Vector3 = p.global_position + Vector3(0, 1.5, 0) - eye_at
	var look := head.global_basis * Vector3(0, 0, -1)
	var sees: bool = not G.main.peace and to.length() < OWL_RANGE and look.normalized().dot(to.normalized()) > OWL_FOV
	if sees:
		var q := PhysicsRayQueryParameters3D.create(eye_at, eye_at + to, 1)
		sees = get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	if sees:
		notice = minf(notice + dt, OWL_NOTICE * 2.0)
		active = true
		# locks on and follows you
		var local := global_basis.inverse() * to
		head_turn = atan2(-local.x, -local.z)
		head.rotation.x = lerp_angle(head.rotation.x, atan2(to.y, Vector2(to.x, to.z).length()), minf(1.0, dt * 6.0))
	else:
		notice = maxf(0.0, notice - dt * 0.4)
		head.rotation.x = lerp_angle(head.rotation.x, -0.25, minf(1.0, dt * 2.0))
		if turn_wait <= 0.0:
			turn_wait = randf_range(1.6, 3.6)
			head_turn = randf_range(-2.3, 2.3)
	var turn := wrapf(head_turn - head.rotation.y, -PI, PI)   # the short way round
	head.rotation.y = wrapf(head.rotation.y + clampf(turn, -dt * (5.0 if sees else 2.4), dt * (5.0 if sees else 2.4)), -PI, PI)
	owl_eye.emission_energy_multiplier = 0.5 + notice * 10.0
	gaze.light_energy = 6.0 * clampf(G.fumes + G.trip, 0.0, 1.0) + notice * 4.0
	gaze.light_color = Color(1.0, 0.75, 0.25).lerp(Color(1.0, 0.1, 0.05), clampf(notice / OWL_NOTICE, 0.0, 1.0))
	if notice >= OWL_NOTICE and shriek_cd <= 0.0:
		shriek_cd = 6.0
		_shriek()


func _shriek() -> void:
	G.play("screech", global_position, 4.0, 1.7)
	G.main.shake(0.25)
	var woke := 0
	for e in G.main.enemies.duplicate():
		if e == self or not is_instance_valid(e) or e.active or e.global_position.distance_to(global_position) > 26.0:
			continue
		woke += 1
		if e.kind in [Kind.RAT, Kind.MOTH]:
			e._wake()
		else:
			e.active = true
	if G.main.testing:
		print("[Info] owl shrieks, wakes %d" % woke)


func _moth_to(s: String) -> void:
	moth_state = s
	moth_t = 0.0


## Its eyes light up red, and the rest of the roost comes with it.
func _moth_wake(stagger: float) -> void:
	active = true
	rest = 0.6 + stagger
	for e in eyes:
		geo.erase(e)
		e.material_override = eye_mat
		e.scale = Vector3.ONE * 1.5


func _shoot(p, from: Vector3, spd: float) -> void:
	var s := Spore.new()
	G.main.world.add_child(s)
	s.global_position = from
	var target: Vector3 = p.global_position + Vector3(0, 1.1, 0)
	s.vel = (target - from).normalized() * spd
	G.play("spore", from, 0.0, randf_range(0.8, 1.2))


func _face(dir: Vector3) -> void:
	if dir.length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 0.2)


func _los(p) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, -0.1 if kind == Kind.MOTH else 0.8, 0), p.global_position + Vector3(0, 1.5, 0), 1)   # a moth is up at the ceiling already
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _los_to(at: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.6, 0), at + Vector3(0, 0.6, 0), 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _wake() -> void:
	active = true
	if kind == Kind.MOTH:
		G.play("flutter", global_position, 4.0, 1.5)
		_moth_wake(0.0)
		var late := 0.0
		for e in G.main.enemies:
			if e != self and e.kind == Kind.MOTH and not e.active and e.global_position.distance_to(global_position) < 5.0:
				late += 0.7
				e._moth_wake(late)
	if kind == Kind.RAT:
		startle = STARTLE
		G.play("squeak", global_position, 0.0, 1.3)
		# the rest of the pack goes with it, one after another
		var late := 0.0
		for e in G.main.enemies:
			if e != self and e.kind == Kind.RAT and not e.active and e.global_position.distance_to(global_position) < 7.0 and e._los_to(global_position):
				late += 0.3
				e.active = true
				e.startle = STARTLE + late


## A bullet or the bat landed on collision shape `idx`. Mushrooms only feel it in the stalk.
func hit_shape(idx: int, d: float, dir: Vector3) -> void:
	if kind == Kind.SHROOM and shape_owner_get_owner(shape_find_owner(idx)) != stem:
		_cap_hit()
	else:
		take_damage(d, dir)


## Shooting the cap just knocks the spores out of it, and annoys it.
func _cap_hit() -> void:
	active = true
	shoot_cd = minf(shoot_cd, 0.3)
	G.play("splat", global_position, -6.0, 1.5)
	puff()


func puff() -> void:
	if puff_cd > 0.0:
		return
	puff_cd = 1.0
	var c := CLOUD.new()
	c.col = col
	G.main.world.add_child(c)
	c.global_position = global_position + Vector3(0, STEM_H, 0)


func take_damage(d: float, dir: Vector3) -> void:
	if dying:
		return
	hp -= d
	flash = 1.0
	if kind == Kind.MOTH and not active:
		_wake()   # shot before it saw you: the whole roost comes
	active = true
	var k := Vector3(dir.x, 0, dir.z)
	if k.length() > 0.01:
		knock = k.normalized() * (7.0 if kind == Kind.RAT else 0.0 if kind in [Kind.OWL, Kind.DEER] else 3.0)
	G.play("hit", global_position, 0.0, randf_range(0.9, 1.2))
	G.main.spawn_burst(global_position + Vector3(0, 0.6, 0), _fx_col(), 6, 4.0)
	if hp <= 0.0:
		die()


func die() -> void:
	dying = true
	G.kills += 1
	G.main.enemies.erase(self)
	G.play("death", global_position, 0.0, randf_range(0.8, 1.2))
	var center := global_position + Vector3(0, 0.6, 0)
	G.main.spawn_burst(center, _fx_col(), 26, 7.0)
	if kind == Kind.SHROOM:
		puff()   # so drop it from a distance
	for k in carried:
		G.main.spawn_bullet_pickup(global_position + Vector3(0, 0.4, 0), Vector3(randf_range(-2, 2), 2.0, randf_range(-2, 2)))
	var floor_pos := Vector3(global_position.x, 0.0, global_position.z)
	var r := randf()
	if kind == Kind.ROACH:
		r *= 2.5   # there are always more of them
	if r < 0.22:
		G.main.spawn_pickup("paint", floor_pos)
	elif r < 0.4:
		G.main.spawn_pickup("shroom", floor_pos)
	queue_free()


func _fx_col() -> Color:
	var h := clampf((G.fumes + G.trip) * 1.4, 0.0, 1.0)
	return Color(0.4, 0.03, 0.03).lerp(col, h)
