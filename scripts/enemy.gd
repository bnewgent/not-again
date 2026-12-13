extends CharacterBody3D
class_name Enemy
## Glitch rats, spore shrooms, bats, the small roaches the boss sheds, and out in the woods
## raccoons that steal your bullets, and deer that hide from you and come when your back's turned.

enum Kind { RAT, SHROOM, BAT, ROACH, RACCOON, DEER, MARMOSET, CAT }

const GLITCH := preload("res://shaders/glitch.gdshader")
const CLOUD := preload("res://scripts/spore_cloud.gd")
const WING := preload("res://shaders/bat_wing.gdshader")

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

# bat: asleep on the ceiling until you come close or fire a gun
const BAT_DIVE := 8.0        # faster than you. step aside, don't run
const BAT_TURN := 0.95       # how hard it can steer in a dive, radians a second. this is what you dodge
const BAT_TELL := 0.45       # it stops dead in the air and shrieks first: shoot it now
const BAT_EARS := 13.0       # a gunshot this close wakes it
const BAT_HANG := 0.47       # ceiling to the middle of it
var fly := "hang"            # hang, prowl, drop, hunt, tell, dive, past, perch
var fly_t := 0.0
var fly_v := Vector3.ZERO    # where it's really going: it has momentum
var fly_spd := 5.6
var flap_ph := 0.0
var dart_off := Vector3.ZERO # the spot near you (or its roost) it's flitting to
var rest := 1.0              # time until it fancies another go at you
var aimed := 0.0             # how long your sights have been on it
var alarm := -1.0            # woken by something, up in this many seconds
var lost := 0.0              # how long since it could see you
var roost := Vector3.ZERO
var settled := false
static var bat_gap := 0      # physics frame: no dive before this, so they don't chain
var bit := false
var eyes: Array = []
var eye_mat := G.emat(Color(1.0, 0.06, 0.03), 3.0)   # what its eyes turn to once it's after you
var wings: Array = []        # [arm, hand] each side

# raccoon: goes for any bullet lying about and takes it home
const LOOT_RANGE := 18.0
var den := Vector3.ZERO
var carried := 0
var loot = null              # the BulletPickup it's after
var look_t := 0.0
var wander := Vector3.ZERO
var wander_t := 0.0
static var told_t := 0       # ms, so a raid doesn't fill the screen with messages

# deer: keeps out of your sight. look away and it comes
var deer_back := 0.0         # after a ram, it wheels off for a moment
var lunge := 0.0             # committed to a charge: it doesn't stop for being looked at until it lands
const DEER_LUNGE := 5.0      # this close and unwatched, it drops its head and goes
const DEER_LUNGE_SPEED := 11.0
const DEER_BOLT_SPEED := 9.0
const DEER_STARE := 0.4      # caught in the open, it freezes this long before it runs
const DEER_CORNERED := 8.0   # nowhere to hide and you're this close: it fights
var deer_mode := "stalk"     # stalk, bolt (for cover), hide
var hide_at := Vector3.ZERO
var hide_t := 0.0
var seen_t := 0.0            # how long you've had it in view
var cover_t := 0.0
var stuck_t := 0.0          # up against something
var step_t := 0.0
var legs: Array = []

var head: Node3D
# raccoon, provoked: fast, erratic, worse in a tight space
var fury := 0.0              # seconds of it left (kept up while it can see you close)
const FURY := 6.0
var dart_t := 0.0
var dart := Vector3.ZERO
var zig := 1.0
var tight := 0.0             # 0 open floor .. 1 boxed in
var tight_t := 0.0
# marmoset: a stuffed one, hung on lines from the canopy and worked like a puppet
var rig: MarmosetRig
var hips: Node3D
var held_rat: Node3D         # the rat in its hand while it winds up
const MM_SIZE := 2.8         # bigger than you are
const MM_ARC := 6.5          # metres from one end of a swing to the other
const MM_PACE := 3.0         # average metres a second along it
const MM_DIP := 1.9          # how far it drops at the bottom
const MM_LEAN := 0.5
var mm_state := "hang"       # hang, windup, lean, swing
var mm_from := Vector3.ZERO  # this swing, end to end (both up at the canopy)
var mm_to := Vector3.ZERO
var mm_long := 1.0           # seconds it takes
var mm_side := 1.0           # which way round you: back and forth
var mm_threw := false
var mm_t := 0.0
var mm_twitch := 0.0
var anchor := Vector3.ZERO   # where its lines go up to, in the canopy
var hang := 5.5              # how far below that it dangles
var swing := Vector3.ZERO    # its velocity on the lines
var mm_hands: Array = []     # the joints the lines are tied to (with its head)
var mm_neck: Node3D
var lines: Array = []        # [MeshInstance3D, tied to, offset up top]
var line_mat: StandardMaterial3D
var my_rats: Array = []      # the rats it threw that are still about
const MM_RANGE := 26.0
const MM_THROW := 22.0       # how fast the rats come
const MM_CANOPY := 9.5       # how high its lines go
const MM_RATS := 4           # it won't have more than this many of its rats loose at once
# a rat it threw: flying, then on its back for a moment
var thrown := false
var flipped := 0.0
var tumble := Vector3.ZERO

func _ready() -> void:
	seed_v = randf() * 100.0
	t = seed_v
	collision_layer = 4
	# nothing bumps into each other: a pack would jam solid in a two-tile aisle.
	# rats and roaches keep apart by steering instead (_spread)
	collision_mask = 1 | 32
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
			collision_mask = 1 | 32
		Kind.ROACH:
			_build_roach()
			hp = 20.0 * mult
			speed = 4.4
			bite = 10.0
			flank = 0.0
		Kind.BAT:
			_build_bat()
			hp = 35.0   # one shot, or one good swing
			bite = 9.0
			roost = position
			rest = randf_range(0.3, 1.6)
			flap_ph = randf() * TAU
		Kind.RACCOON:
			_build_raccoon()
			hp = 45.0 * mult
			speed = 5.4      # you can run one down
			bite = 12.0
			den = position
		Kind.DEER:
			_build_deer()
			hp = 150.0 * mult   # two rounds sober, one if you're high
			speed = 7.5         # faster than you
			bite = 30.0
		Kind.MARMOSET:
			_build_marmoset()
			hp = 55.0 * mult
			collision_mask = 0   # it hangs; nothing it touches stops it
			anchor = position + Vector3(0, MM_CANOPY, 0)
			hang = MM_CANOPY - 3.9
			position = anchor + Vector3(0, -hang, 0)
		Kind.CAT:
			_setup()
	G.main.enemies.append(self)
	shoot_cd = randf_range(1.0, 3.0)
	squeak_t = randf_range(1.0, 5.0)
	flank = [-1.0, 0.0, 1.0][randi() % 3]
	if thrown:
		tumble = Vector3(randf_range(12.0, 20.0), randf_range(-5.0, 5.0), randf_range(-4.0, 4.0))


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


## A fruit bat, a big one: fox face, tall ears, leather wings on long thin fingers. The wings fold
## twice (shoulder and wrist), so asleep it's wrapped up in them.
func _build_bat() -> void:
	col = Color(0.75, 0.2, 1.0)
	var fur := _glitch_mat(Color(0.75, 0.2, 1.0), 1.2, Color(0.15, 0.1, 0.075))
	var ruff := _glitch_mat(Color(1.0, 0.45, 0.1), 1.4, Color(0.33, 0.18, 0.08))
	var skin := _glitch_mat(Color(1.0, 0.15, 0.7), 1.8, Color(0.07, 0.05, 0.045))
	_part(_sph(0.11, 0.22), fur, Vector3(0, 0, 0.02)).scale = Vector3(1.1, 1.0, 2.0)
	_part(_sph(0.115, 0.23), ruff, Vector3(0, 0.005, -0.1)).scale = Vector3(1.05, 1.0, 0.9)
	_part(_sph(0.08, 0.16), fur, Vector3(0, 0.03, -0.23)).scale = Vector3(1.0, 0.95, 1.1)
	_part(_cyl(0.022, 0.045, 0.12, 8), fur, Vector3(0, 0.01, -0.33), Vector3(-PI * 0.5, 0, 0))
	_part(_sph(0.022, 0.04), skin, Vector3(0, 0.012, -0.39))
	for sx in [-1.0, 1.0]:
		_part(_cyl(0.0, 0.042, 0.16, 6), skin, Vector3(sx * 0.055, 0.135, -0.2), Vector3(0.15, 0, -sx * 0.3)).scale = Vector3(1.0, 1.0, 0.45)
		eyes.append(_part(_sph(0.017, 0.034), _glitch_mat(Color(1.0, 0.08, 0.05), 2.2, Color(0.03, 0.02, 0.02)), Vector3(sx * 0.045, 0.05, -0.3)))
		_part(_box(Vector3(0.018, 0.018, 0.12)), skin, Vector3(sx * 0.04, -0.01, 0.28))   # feet
	# flat in XZ, out along +X from the shoulder. the left one is the same thing mirrored
	var arm := _wing_mesh([Vector2(0, -0.12), Vector2(0.16, -0.2), Vector2(0.32, -0.17), Vector2(0.32, 0.2), Vector2(0.2, 0.13), Vector2(0.1, 0.22), Vector2(0, 0.2)], Vector2(0.17, 0.0))
	var hand := _wing_mesh([Vector2(0, -0.17), Vector2(0.18, -0.27), Vector2(0.4, -0.2), Vector2(0.56, -0.02), Vector2(0.4, 0.01), Vector2(0.36, 0.19), Vector2(0.21, 0.11), Vector2(0.13, 0.27), Vector2(0.05, 0.15), Vector2(0, 0.2)], Vector2(0.14, -0.06))
	for side in [1.0, -1.0]:
		var root := Node3D.new()
		root.position = Vector3(side * 0.07, 0.03, -0.04)
		root.scale.x = side
		model.add_child(root)
		var a := Node3D.new()
		root.add_child(a)
		var b := Node3D.new()
		b.position.x = 0.32
		a.add_child(b)
		_skin(arm, a)
		_skin(hand, b)
		_bone(a, Vector2(0, -0.1), Vector2(0.16, -0.2), 0.014, skin)
		_bone(a, Vector2(0.16, -0.2), Vector2(0.32, -0.17), 0.012, skin)
		for tip in [Vector2(0.18, -0.27), Vector2(0.56, -0.02), Vector2(0.36, 0.19), Vector2(0.13, 0.27)]:
			_bone(b, Vector2(0, -0.17), tip, 0.008, skin)
		wings.append([a, b])
	model.scale = Vector3.ONE * 1.5
	var sh := SphereShape3D.new()
	sh.radius = 0.39
	_shape(sh, Vector3.ZERO)


func _skin(mesh: Mesh, on: Node3D) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = WING
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	on.add_child(mi)
	geo.append(mi)


func _bone(on: Node3D, from: Vector2, to: Vector2, w: float, mat: Material) -> void:
	var d := to - from
	var mi := _part(_box(Vector3(w, w, d.length())), mat, Vector3.ZERO)
	mi.reparent(on, false)
	mi.position = Vector3((from.x + to.x) * 0.5, 0, (from.y + to.y) * 0.5)
	mi.rotation = Vector3(0, atan2(d.x, d.y), 0)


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
	# the neck: deep where it leaves the chest, slim behind the jaw, up and forward
	var neck := [Vector3(0, 1.16, -0.47), Vector3(0, 1.5, -0.74), Vector3(0, 1.88, -0.89)]
	var thick := [0.25, 0.165, 0.115]
	for k in 2:
		var v: Vector3 = neck[k + 1] - neck[k]
		_part(_cyl(thick[k + 1], thick[k], v.length(), 10), hide, (neck[k] + neck[k + 1]) * 0.5, Vector3(atan2(v.z, v.y), 0, 0)).scale.x = 0.8
	for k in 3:   # rounds off the joins, and the top one is what the head turns on
		_part(_sph(thick[k], thick[k] * 2.0), hide, neck[k]).scale.x = 0.8
	head = Node3D.new()
	head.position = Vector3(0, 1.93, -0.94)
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
	sh2.size = Vector3(0.35, 0.6, 0.65)
	_shape(sh2, Vector3(0, 1.83, -0.97))


## A stuffed marmoset, badly: matted grey fur gone bald in patches, a seam stitched up its belly,
## its mouth sewn shut, one glass eye and one button, wire out of a wrist. Its limbs are jointed
## nodes the rig throws around (marmoset_rig.gd). Fishing line runs from its head and hands up into
## the canopy: you can barely see it sober; high, it burns.
func _build_marmoset() -> void:
	col = Color(0.75, 1.0, 0.2)
	var fur := _glitch_mat(Color(0.75, 1.0, 0.2), 1.4, Color(0.25, 0.23, 0.2))
	var dark := _glitch_mat(Color(0.6, 0.2, 1.0), 1.8, Color(0.07, 0.065, 0.06))
	var tuft := _glitch_mat(Color(0.9, 0.95, 1.0), 1.0, Color(0.86, 0.85, 0.8))
	var bald := _glitch_mat(Color(1.0, 0.35, 0.65), 1.2, Color(0.55, 0.45, 0.4))
	var thread := StandardMaterial3D.new()
	thread.albedo_color = Color(0.06, 0.05, 0.05)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.55, 0.3, 0.06)
	glass.roughness = 0.05
	glass.emission_enabled = true   # catches the light, as a glass eye does
	glass.emission = Color(0.9, 0.55, 0.15)
	glass.emission_energy_multiplier = 0.25
	var wire := StandardMaterial3D.new()
	wire.albedo_color = Color(0.45, 0.45, 0.47)
	wire.metallic = 0.8
	wire.roughness = 0.4
	rig = MarmosetRig.new()
	hips = _joint(model, "hips", Vector3(0, 0.42, 0))
	var torso := _joint(hips, "torso", Vector3.ZERO)
	_limb_part(torso, _sph(0.13, 0.26), fur, Vector3(0, 0.15, 0)).scale = Vector3(1.0, 1.25, 0.9)
	_limb_part(torso, _sph(0.045, 0.09), bald, Vector3(0.08, 0.24, -0.06))   # mange
	_limb_part(torso, _sph(0.035, 0.07), bald, Vector3(-0.09, 0.08, 0.05))
	_limb_part(torso, _box(Vector3(0.012, 0.24, 0.01)), thread, Vector3(0, 0.14, -0.118), false)   # the seam
	for k in 6:
		_limb_part(torso, _box(Vector3(0.045, 0.007, 0.008)), thread, Vector3(0, 0.04 + k * 0.042, -0.12), false)
	mm_neck = _joint(torso, "head", Vector3(0, 0.33, 0))
	_limb_part(mm_neck, _sph(0.1, 0.2), fur, Vector3(0, 0.08, 0.01))
	_limb_part(mm_neck, _sph(0.075, 0.15), dark, Vector3(0, 0.065, -0.055)).scale = Vector3(1.0, 1.05, 0.65)
	_limb_part(mm_neck, _box(Vector3(0.03, 0.05, 0.012)), tuft, Vector3(0, 0.13, -0.085))   # white blaze
	_limb_part(mm_neck, _sph(0.022, 0.044), glass, Vector3(-0.03, 0.08, -0.1), false)
	_limb_part(mm_neck, _cyl(0.024, 0.024, 0.01, 8), _black(), Vector3(0.032, 0.078, -0.1), false).rotation.x = PI * 0.5   # the button
	_limb_part(mm_neck, _box(Vector3(0.05, 0.004, 0.006)), thread, Vector3(0, 0.03, -0.108), false)   # mouth sewn shut
	for k in 3:
		_limb_part(mm_neck, _box(Vector3(0.006, 0.03, 0.006)), thread, Vector3(-0.018 + k * 0.018, 0.03, -0.11), false)
	for sx in [-1.0, 1.0]:
		_limb_part(mm_neck, _box(Vector3(0.02, 0.15, 0.12)), tuft, Vector3(sx * 0.11, 0.1, 0.0)).rotation.z = sx * 0.55   # ear tufts
		var sh_ := _joint(torso, "arm_%d" % int(sx), Vector3(sx * 0.12, 0.27, 0))
		_limb_part(sh_, _cyl(0.024, 0.02, 0.22, 6), fur, Vector3(0, -0.11, 0))
		var el := _joint(sh_, "elbow_%d" % int(sx), Vector3(0, -0.22, 0))
		_limb_part(el, _cyl(0.02, 0.017, 0.22, 6), fur, Vector3(0, -0.11, 0))
		var hand := _limb_part(el, _box(Vector3(0.04, 0.06, 0.03)), dark, Vector3(0, -0.25, 0))
		mm_hands.append(hand)
		if sx < 0.0:
			_limb_part(el, _cyl(0.005, 0.005, 0.1, 4), wire, Vector3(0.02, -0.28, 0.01), false).rotation.z = 0.5   # wire out of the wrist
		else:
			held_rat = Node3D.new()
			hand.add_child(held_rat)
			held_rat.position = Vector3(0, -0.3, 0)
			held_rat.rotation.x = -PI * 0.5   # by the tail, the rest of it hanging
			var rf := StandardMaterial3D.new()
			rf.albedo_color = Color(0.26, 0.22, 0.19)
			for q in [[Vector3(0.22, 0.2, 0.36), Vector3.ZERO], [Vector3(0.16, 0.15, 0.16), Vector3(0, 0.02, -0.24)], [Vector3(0.03, 0.03, 0.4), Vector3(0, 0, 0.36)]]:
				var mi := MeshInstance3D.new()
				mi.mesh = _box(q[0])
				mi.material_override = rf
				mi.position = q[1]
				held_rat.add_child(mi)
			held_rat.visible = false
		var hp_ := _joint(hips, "leg_%d" % int(sx), Vector3(sx * 0.07, 0.0, 0.02))
		_limb_part(hp_, _cyl(0.03, 0.024, 0.2, 6), fur, Vector3(0, -0.1, 0))
		var kn := _joint(hp_, "knee_%d" % int(sx), Vector3(0, -0.2, 0))
		_limb_part(kn, _cyl(0.022, 0.018, 0.2, 6), fur, Vector3(0, -0.1, 0))
		_limb_part(kn, _box(Vector3(0.045, 0.025, 0.08)), dark, Vector3(0, -0.21, -0.02))
	var parent := hips
	for k in 9:   # long ringed tail, hanging
		var seg := _joint(parent, "tail%d" % k, Vector3(0, -0.02, 0.06) if k == 0 else Vector3(0, -0.1, 0))
		_limb_part(seg, _cyl(0.025 - k * 0.0015, 0.025 - k * 0.0015, 0.11, 6), dark if k % 2 == 0 else fur, Vector3(0, -0.05, 0))
		parent = seg
	model.scale = Vector3.ONE * MM_SIZE
	held_rat.scale = Vector3.ONE / MM_SIZE   # the same size as the rat it turns into
	_mm_pose("hang", true)
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.42, 0.79, 0.38) * MM_SIZE
	_shape(sh, Vector3(0, 0.46, 0) * MM_SIZE)
	# its lines: head and both hands, up into the dark
	line_mat = StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.albedo_color = Color(0.8, 0.8, 0.75, 0.3)
	line_mat.emission_enabled = true
	line_mat.emission = Color(0.75, 1.0, 0.2)
	line_mat.emission_energy_multiplier = 0.0
	var cyl := _cyl(1.0, 1.0, 1.0, 4)
	for tie in [mm_neck, mm_hands[0], mm_hands[1]]:
		var l := MeshInstance3D.new()
		l.mesh = cyl
		l.material_override = line_mat
		l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		l.top_level = true
		add_child(l)
		if tie == mm_hands[0]:   # the one it swings on is a real vine
			l.material_override = _glitch_mat(Color(0.6, 1.0, 0.2), 1.4, Color(0.16, 0.17, 0.07))
			lines.append([l, tie, Vector3.ZERO])
			continue
		lines.append([l, tie, Vector3(randf_range(-0.7, 0.7), 0, randf_range(-0.7, 0.7))])


func _joint(parent: Node3D, name: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	rig.add(name, n)
	return n


func _limb_part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, flashy := true) -> MeshInstance3D:
	var mi := _part(mesh, mat, pos, Vector3.ZERO, flashy)
	mi.reparent(parent, false)
	mi.position = pos
	return mi


## Poses: hung up by its hands, head lolling; gone slack when the lines drop it; one arm back
## over its head with a rat; the throw. Any joint not named keeps its last target.
const MM_POSES := {
	"hang": {"torso": Vector3(0.1, 0, 0), "head": Vector3(0.7, 0.2, 0.55), "arm_1": Vector3(2.9, 0, 0.3), "arm_-1": Vector3(2.9, 0, -0.3),
		"elbow_1": Vector3(0.35, 0, 0), "elbow_-1": Vector3(0.25, 0, 0), "leg_1": Vector3(0.1, 0, 0.12), "leg_-1": Vector3(0.05, 0, -0.1),
		"knee_1": Vector3(-0.2, 0, 0), "knee_-1": Vector3(-0.35, 0, 0), "hips": Vector3.ZERO,
		"tail0": Vector3(0.3, 0, -0.04), "tail1": Vector3(0.3, 0, 0.06), "tail2": Vector3(0.3, 0, -0.04), "tail3": Vector3(0.3, 0, 0.06), "tail4": Vector3(0.3, 0, -0.04), "tail5": Vector3(0.3, 0, 0.06), "tail6": Vector3(0.3, 0, -0.04), "tail7": Vector3(0.3, 0, 0.06), "tail8": Vector3(0.3, 0, -0.04)},
	"limp": {"torso": Vector3(0.45, 0, 0.2), "head": Vector3(1.1, 0, 0.9), "arm_1": Vector3(0.3, 0, 0.35), "arm_-1": Vector3(0.1, 0, -0.4),
		"elbow_1": Vector3(0.4, 0, 0), "elbow_-1": Vector3(0.2, 0, 0), "leg_1": Vector3(0.4, 0, 0.3), "leg_-1": Vector3(0.2, 0, -0.2),
		"knee_1": Vector3(-0.6, 0, 0), "knee_-1": Vector3(-0.3, 0, 0)},
	"windup": {"torso": Vector3(0.3, 0, 0), "head": Vector3(-0.2, 0, 0.7), "arm_1": Vector3(-2.6, 0, 0.2), "elbow_1": Vector3(-1.0, 0, 0),
		"arm_-1": Vector3(2.9, 0, -0.3), "elbow_-1": Vector3(0.2, 0, 0)},
	"swing": {"torso": Vector3(0.1, 0, 0), "head": Vector3(0.1, 0, 0.5), "arm_1": Vector3(0.5, 0, 0.9), "elbow_1": Vector3(0.5, 0, 0),
		"arm_-1": Vector3(2.9, 0, -0.1), "elbow_-1": Vector3(0.1, 0, 0), "leg_1": Vector3(0.9, 0, 0.15), "leg_-1": Vector3(0.5, 0, -0.15),
		"knee_1": Vector3(-0.9, 0, 0), "knee_-1": Vector3(-0.6, 0, 0)},
	"throw": {"torso": Vector3(-0.5, 0, 0), "head": Vector3(0.5, 0, -0.5), "arm_1": Vector3(1.5, 0, 0), "elbow_1": Vector3(0.1, 0, 0)},
}


func _mm_pose(name: String, snap_it := false) -> void:
	rig.pose(MM_POSES[name], snap_it)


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
	if thrown:
		_fly(delta, ts, p)
		return
	if flipped > 0.0:
		flipped -= dt
		model.rotation.z = PI + sin(t * 22.0) * 0.16   # rocking, trying to get over
		velocity = Vector3(0, velocity.y - 20.0 * delta, 0)
		move_and_slide()
		if flipped <= 0.0:   # rights itself and goes
			model.rotation = Vector3.ZERO
			model.position.y = 0.0
			active = true
		return
	if kind == Kind.CAT:
		_ai_cat(dt, p)
		return
	if not active and not G.main.peace:
		var sight := 22.0
		if kind == Kind.BAT:   # asleep you can creep past. one that's up and about notices sooner
			sight = 9.0 if fly == "prowl" else 5.0
		if dist < sight and _los(p):   # it has to actually see you. no hearing through walls
			_wake()
	match kind:
		Kind.RAT, Kind.ROACH:
			_ai_rat(delta, dt, ts, p, dist, to_p)
		Kind.SHROOM:
			_ai_shroom(dt, p, dist, flat)
		Kind.BAT:
			_ai_bat(dt, ts, p)
		Kind.RACCOON:
			_ai_raccoon(delta, dt, ts, p, dist)
		Kind.DEER:
			_ai_deer(delta, dt, ts, p, dist, flat)
		Kind.MARMOSET:
			_ai_marmoset(delta, dt, ts, p, dist, flat)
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


## A gunshot. Rats come to see, without a sound, and it gets the bats up. Nothing else cares.
func hear(pos: Vector3) -> void:
	if kind == Kind.BAT and not active and not dying and alarm < 0.0 and global_position.distance_to(pos) < BAT_EARS:
		alarm = randf_range(0.15, 1.1)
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


## Asleep on the ceiling till you get close or a gun goes off, then it's all over the place: short
## darts round you with real momentum, off at an angle if you hold your sights on it. The opening is
## when it comes for you. It stops dead and shrieks, then dives, and it can't turn tightly. Shoot it,
## swing at it or sidestep. Get out of its sight for long enough and it roosts wherever it's got to.
func _ai_bat(dt: float, ts: float, p) -> void:
	if not settled:
		settled = true
		if fly == "hang" and not _hang_up():
			_fly_to("prowl")   # nothing overhead to hang off
	fly_t += dt
	if alarm >= 0.0 and not G.main.peace:
		alarm -= dt
		if alarm < 0.0 and not active:
			_bat_wake()
	var chest: Vector3 = p.global_position + Vector3(0, 1.2, 0)
	var to := chest - global_position
	var far := to.length()
	var goal := global_position
	var accel := 24.0
	var flap := 20.0
	var sees := false
	if active:
		sees = _los(p)
		lost = 0.0 if sees else lost + dt
	match fly:
		"hang":
			if active:
				_fly_to("drop")
			_wings(0.0, true, dt)
			model.rotation.x = -PI * 0.5
			model.rotation.z = sin(t * 0.9) * 0.07   # swaying a bit, breathing
			return
		"drop":   # lets go, falls, opens up
			fly_v = Vector3(fly_v.x, -5.0, fly_v.z)
			goal = global_position + Vector3.DOWN
			fly_spd = 5.0
			if fly_t > 0.22:
				_fly_to("hunt")
		"prowl":
			if active:
				_fly_to("hunt")
			fly_spd = 4.0
			accel = 14.0
			if fly_t > rest:
				fly_t = 0.0
				rest = randf_range(0.4, 1.3)
				var a := randf() * TAU
				dart_off = Vector3(cos(a), 0, sin(a)) * randf_range(1.0, 4.0) + Vector3(0, randf_range(-0.7, 0.4), 0)
			goal = roost + dart_off
		"hunt":
			rest -= dt
			dart_t -= dt
			if not sees:
				# round through the doorways, under the frames
				goal = G.level.next_waypoint(global_position, p.global_position)
				goal.y = p.global_position.y + 1.7
				fly_spd = 5.2
				dart_t = 0.0
				if lost > 6.0:
					_fly_to("perch")
			else:
				if _in_sights(p, far):
					aimed += dt
				else:
					aimed = maxf(0.0, aimed - dt * 2.0)
				if aimed > 0.28:   # it felt that. gone, sideways
					aimed = -0.7
					var side := to.cross(Vector3.UP).normalized() * (1.0 if randf() < 0.5 else -1.0)
					_dart(global_position + side * randf_range(2.5, 4.0) + Vector3(0, randf_range(-1.0, 1.0), 0) - chest, 8.5, 0.45)
				elif dart_t <= 0.0:
					var a := atan2(-to.z, -to.x) + randf_range(0.4, 2.2) * (1.0 if randf() < 0.5 else -1.0)
					var out := randf_range(2.2, 5.5)
					_dart(Vector3(cos(a) * out, randf_range(-0.3, 2.0), sin(a) * out), randf_range(4.5, 7.3), randf_range(0.25, 0.75))
				goal = chest + dart_off
				if rest <= 0.0 and far > 2.5 and far < 8.5 and _my_turn():
					_fly_to("tell")
					G.play("bat_shriek", global_position, 2.0, randf_range(0.9, 1.15))
		"tell":
			fly_spd = 0.0
			accel = 32.0
			flap = 34.0
			if fly_t > BAT_TELL:
				bit = false
				# a little off line, and it curves in
				fly_v = to.normalized().rotated(Vector3.UP, randf_range(-0.4, 0.4)) * BAT_DIVE
				_fly_to("dive")
		"dive":
			var d := fly_v.normalized()
			var ang := d.angle_to(to)
			if ang > 0.001:
				d = d.slerp(to.normalized(), minf(1.0, BAT_TURN * dt / ang))
			fly_v = d * BAT_DIVE
			flap = 15.0
			if far < 0.75:
				bit = true
				p.take_damage(bite)
				G.play("chomp", global_position, -6.0, 1.7)
			if bit or ang > PI * 0.5 or fly_t > 1.6:
				bat_gap = Engine.get_physics_frames() + randi_range(10, 55)
				rest = randf_range(0.7, 2.8)
				_dart(Vector3.ZERO, BAT_DIVE, 0.0)
				_fly_to("past")
		"past":   # on by and up
			goal = global_position + Vector3(fly_v.x, 2.5, fly_v.z)
			fly_spd = 6.5
			accel = 12.0
			if fly_t > 0.55:
				_fly_to("hunt")
		"perch":
			if sees:
				_fly_to("hunt")
			goal = global_position + Vector3.UP
			fly_spd = 4.0
			if is_on_ceiling():
				active = false
				alarm = -1.0
				lost = 0.0
				fly_v = Vector3.ZERO
				if _hang_up():
					fly = "hang"
					return
			if fly_t > 4.0:   # no ceiling here
				active = false
				roost = global_position
				roost.y = minf(roost.y, p.global_position.y + 3.0)
				_fly_to("prowl")
	if fly != "dive":
		var want := (goal - global_position).limit_length(1.0) * fly_spd
		want += Vector3(sin(t * 13.0 + seed_v), sin(t * 17.0) * 0.7, cos(t * 11.0 + seed_v)) * (0.3 if fly == "tell" else 1.3)
		fly_v = fly_v.move_toward(want, accel * dt)
	knock = knock.move_toward(Vector3.ZERO, 8.0 * dt)
	velocity = fly_v * ts + knock
	var was := fly_v
	move_and_slide()
	if get_slide_collision_count() > 0 and fly in ["dive", "past", "prowl"] or (fly == "hunt" and sees and get_slide_collision_count() > 0):
		fly_v = fly_v.bounce(get_slide_collision(0).get_normal()) * 0.6
		dart_t = 0.0
		if fly == "dive":
			rest = randf_range(0.7, 2.0)
			_fly_to("past")
		elif fly == "prowl":
			rest = 0.0
	squeak_t -= dt
	if active and squeak_t <= 0.0:
		squeak_t = randf_range(0.25, 1.1)
		if randf() < 0.45:
			G.play("bat_chirp", global_position, -7.0, randf_range(0.85, 1.25))
		else:
			G.play("bat_flap", global_position, -3.0, randf_range(0.9, 1.25))
	# nose where it's going (or at you), leaning into the turns
	var nose := to if fly in ["tell", "dive"] else fly_v
	if Vector2(nose.x, nose.z).length() > 0.5:
		rotation.y = lerp_angle(rotation.y, atan2(-nose.x, -nose.z), minf(1.0, dt * 14.0))
	var pull := (fly_v - was).dot(global_transform.basis.x) / maxf(dt, 0.001)
	model.rotation.z = lerp_angle(model.rotation.z, clampf(-pull * 0.03, -0.9, 0.9), minf(1.0, dt * 9.0))
	var tip := 0.75 if fly == "tell" else clampf(fly_v.y * 0.07, -0.7, 0.5)
	model.rotation.x = lerp_angle(model.rotation.x, tip, minf(1.0, dt * 11.0))
	eye_mat.emission_energy_multiplier = 9.0 if fly in ["tell", "dive"] else 3.0
	_wings(flap, false, dt)


func _fly_to(s: String) -> void:
	fly = s
	fly_t = 0.0


func _dart(off: Vector3, spd: float, secs: float) -> void:
	dart_off = off
	fly_spd = spd
	dart_t = secs


## Straight up to whatever's overhead and hang off it. False if that's only sky.
func _hang_up() -> bool:
	var from := Vector3(global_position.x, maxf(0.5, global_position.y - 2.5), global_position.z)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * 12.0, 1 | 16)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit["normal"].y > -0.7:
		return false
	global_position.y = hit["position"].y - BAT_HANG
	return global_position.y > 1.6


## Are you pointing the gun right at it?
func _in_sights(p, far: float) -> bool:
	var d: Vector3 = (global_position - p.cam.global_position).normalized()
	return d.dot(-p.cam.global_transform.basis.z) > cos(atan(0.45 / maxf(far, 1.0)))


## One dives at a time, so there's always just the one to deal with.
func _my_turn() -> bool:
	if Engine.get_physics_frames() < bat_gap:
		return false
	for e in G.main.enemies:
		if e != self and is_instance_valid(e) and e.kind == Kind.BAT and e.fly in ["tell", "dive"]:
			return false
	return true


## Shoulder and wrist. The wrist trails the shoulder, which is what makes it look like a wing.
func _wings(rate: float, folded: bool, dt: float) -> void:
	flap_ph += rate * dt
	var a := 0.12 + sin(flap_ph) * 0.75
	var b := -0.2 + sin(flap_ph - 1.1) * 0.65
	if fly == "dive":   # half tucked
		a = 0.35 + sin(flap_ph) * 0.2
		b = -0.75
	if not folded:
		model.position.y = -sin(flap_ph) * 0.05
	var k := 1.0 if folded else minf(1.0, dt * 40.0)
	for i in wings.size():
		var w: Array = wings[i]
		# folded, the skin bunches up, and one wing goes over the other
		w[0].scale.x = lerpf(w[0].scale.x, 0.62 if folded else 1.0, k)
		w[1].scale.x = lerpf(w[1].scale.x, 0.6 if folded else 1.0, k)
		if folded:
			w[0].rotation.z = -1.0 - i * 0.12
			w[1].rotation.z = -1.75
			continue
		w[0].rotation.z = lerpf(w[0].rotation.z, a, k)
		w[1].rotation.z = lerpf(w[1].rotation.z, b, k)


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
	if active and dist < 1.6 and fury <= 0.0:
		_provoke()   # you trod on it
	if fury > 0.0:
		_raccoon_fury(delta, dt, ts, p, dist)
		return
	var goal: Vector3
	var spd := speed
	if loot != null:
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


## Shot, batted or trodden on: it drops everything and goes for you.
func _provoke() -> void:
	if fury <= 0.0:
		G.play("chitter", global_position, 6.0, 0.6)
		G.play("squeak", global_position, 2.0, 0.55)
		dart_t = 0.0
	fury = FURY
	loot = null
	active = true


## How boxed in it is: rays out in eight directions, 0 on open floor, 1 in a closet.
func _measure_tight() -> void:
	var space := get_world_3d().direct_space_state
	var total := 0.0
	var from := global_position + Vector3(0, 0.4, 0)
	for k in 8:
		var d := Vector3(cos(k * TAU / 8.0), 0, sin(k * TAU / 8.0))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + d * 7.0, 1 | 32))
		total += from.distance_to(hit["position"]) if not hit.is_empty() else 7.0
	tight = clampf((6.5 - total / 8.0) / 4.0, 0.0, 1.0)


## Provoked. Darts in short zigzags, doubles back, hops, ricochets off walls, and bites in a flurry.
## In a tight room it's faster and bites quicker, and there's nowhere to put distance on it.
func _raccoon_fury(delta: float, dt: float, ts: float, p, dist: float) -> void:
	var sees := _los(p)
	fury -= dt
	if sees and dist < 10.0:
		fury = maxf(fury, 1.5)
	tight_t -= dt
	if tight_t <= 0.0:
		tight_t = 0.4
		_measure_tight()
	var spd := lerpf(8.5, 11.5, tight)   # faster than you anywhere, much faster boxed in
	var to: Vector3 = p.global_position - global_position
	to.y = 0.0
	if not sees or dist > 7.0:
		_walk(p.global_position, spd, delta, dt, ts)   # round corners after you
	else:
		dart_t -= dt
		if dart_t <= 0.0:
			dart_t = randf_range(0.1, 0.32) * (1.0 - 0.35 * tight)
			zig = -zig
			var r := randf()
			var toward := to.normalized()
			if attack_cd <= 0.0 and dist < 3.0 and r < 0.7:
				dart = toward.rotated(Vector3.UP, randf_range(-0.25, 0.25))   # ready to bite: straight in
			elif r < 0.15 and dist < 4.0:
				dart = -toward.rotated(Vector3.UP, randf_range(-0.8, 0.8))   # doubles back, to come again
			elif dist < 2.2:
				dart = toward.rotated(Vector3.UP, zig * randf_range(0.0, 1.4))   # all over you
			else:
				dart = toward.rotated(Vector3.UP, zig * randf_range(0.35, 1.1))   # zigzag in
			if is_on_floor() and randf() < 0.22:
				velocity.y = randf_range(3.5, 5.5)   # a hop
		knock = knock.move_toward(Vector3.ZERO, 20.0 * dt)
		velocity.x = dart.x * spd * ts + knock.x
		velocity.z = dart.z * spd * ts + knock.z
		velocity.y -= 20.0 * delta
		move_and_slide()
		if is_on_wall():
			var n := get_wall_normal()
			n.y = 0.0
			dart = dart.bounce(n.normalized()).normalized()   # off the wall and straight back in
			dart_t = maxf(dart_t, 0.12)
		rotation.y = atan2(-dart.x, -dart.z)
	model.rotation.z = randf_range(-0.3, 0.3)
	model.position.y = absf(sin(t * 32.0)) * 0.1
	for k in legs.size():
		(legs[k] as Node3D).rotation.x = sin(t * 40.0 + k * 1.7) * 0.9
	if dist < 1.5 and absf(p.global_position.y - global_position.y) < 1.5 and attack_cd <= 0.0:
		p.take_damage(bite)
		attack_cd = lerpf(0.75, 0.35, tight) * randf_range(0.8, 1.2)
		G.play("chitter", global_position, 4.0, randf_range(0.6, 0.85))
		G.main.shake(0.25)
	squeak_t -= dt
	if squeak_t <= 0.0:
		squeak_t = randf_range(0.25, 0.7)
		G.play("chitter", global_position, 0.0, randf_range(0.5, 1.4))
	if fury <= 0.0:
		model.rotation.z = 0.0
		for l in legs:
			(l as Node3D).rotation.x = 0.0


## Hangs in the trees on its lines, twitching. Once it has seen you it is worked like a puppet:
## dead still for a beat, then yanked across the clearing on its lines so it swings, or dropped
## almost to the ground, slack, and hauled back up. Every couple of seconds it hauls a rat up
## by the tail and throws it at you. The rats are real: they land, lie on their backs a moment,
## and come for you.
func _ai_marmoset(_delta: float, dt: float, _ts: float, p, dist: float, flat: Vector3) -> void:
	var off := global_position - _mm_rest()   # how far it's been knocked about
	rig.step(dt)
	mm_t -= dt
	mm_twitch -= dt
	var toward: Vector3 = flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD
	if not active:
		if mm_twitch <= 0.0:
			mm_twitch = randf_range(0.5, 2.5)
			rig.twitch(1, 0.8, randf() < 0.6)
			_mm_pose("hang")
	else:
		rotation.y = lerp_angle(rotation.y, atan2(-toward.x, -toward.z), minf(1.0, dt * 3.0))
		if mm_twitch <= 0.0:   # something works one limb at a time
			mm_twitch = randf_range(0.5, 1.2)
			rig.twitch(1, 0.7, mm_state != "swing")
		match mm_state:
			"hang":
				if mm_t <= 0.0:
					my_rats = my_rats.filter(func(r): return is_instance_valid(r) and not r.dying)
					if not mm_threw and shoot_cd <= 0.0 and _los(p) and dist < MM_RANGE and my_rats.size() < MM_RATS:
						mm_state = "windup"
						mm_t = 0.8
						_mm_pose("windup", true)
						held_rat.visible = true
						G.play("wail", global_position, 0.0, randf_range(0.85, 1.15))
					else:
						mm_threw = false
						var to = _mm_next(p)
						if to == null:   # hemmed in: stays put
							mm_t = 0.8
						else:
							mm_state = "lean"
							mm_t = MM_LEAN
							mm_from = anchor
							mm_to = to
							_mm_pose("swing")
							G.play("twig", global_position, -2.0, 0.6)
			"lean":   # rocks back on the vine first, so you can see which way it's about to go
				if mm_t <= 0.0:
					mm_state = "swing"
					mm_long = clampf(mm_from.distance_to(mm_to) / MM_PACE, 1.4, 2.6)
					mm_t = mm_long
					G.play("swing", global_position, -4.0, 0.4)
			"swing":
				if mm_t <= 0.0:
					mm_state = "hang"
					mm_t = 0.45
					anchor = mm_to
					_mm_pose("hang")
			"windup":
				if mm_t <= 0.0:
					_mm_throw(p)
	knock = knock.move_toward(Vector3.ZERO, 20.0 * dt)
	swing += (-off * 16.0 - swing * 4.0) * dt
	off += (swing + knock) * dt
	global_position = _mm_rest() + off
	# its whole body hangs in line with the vine
	var up := global_basis.inverse() * (_mm_pivot() - global_position)
	model.rotation.x = clampf(atan2(up.z, up.y), -0.9, 0.9)
	model.rotation.z = clampf(-atan2(up.x, up.y), -0.9, 0.9)
	_draw_lines()


## How far through the arc it is, 0 to 1: slow at the ends and quickest at the bottom, as a swing is.
func _mm_along() -> float:
	return 0.5 - 0.5 * cos(PI * clampf(1.0 - mm_t / mm_long, 0.0, 1.0))


## Where it would be if nothing had knocked it about.
func _mm_rest() -> Vector3:
	match mm_state:
		"lean":
			var back := (mm_from - mm_to).normalized()
			var k := sin(PI * 0.5 * clampf(1.0 - mm_t / MM_LEAN, 0.0, 1.0))
			return mm_from + Vector3(0, -hang, 0) + (back * 0.5 + Vector3(0, 0.15, 0)) * k
		"swing":
			var f := _mm_along()
			var back := (mm_from - mm_to).normalized()
			return mm_from.lerp(mm_to, f) + Vector3(0, -hang - MM_DIP * 4.0 * f * (1.0 - f), 0) + (back * 0.5 + Vector3(0, 0.15, 0)) * (1.0 - f) * (1.0 - f)
	return anchor + Vector3(0, -hang, 0)


## Where its vine is tied. Straight overhead while it hangs, over the middle of the arc while it swings.
func _mm_pivot() -> Vector3:
	var mid := (mm_from + mm_to) * 0.5
	match mm_state:
		"lean":
			return mm_from.lerp(mid, smoothstep(0.0, 1.0, 1.0 - mm_t / MM_LEAN))
		"swing":
			return mid.lerp(mm_to, smoothstep(0.75, 1.0, 1.0 - mm_t / mm_long))
	return anchor


## The other end of its next swing: round you to one side, then back to the other, at the same distance.
## Only where there's open floor under the whole arc, so it never goes through a tree.
func _mm_next(p):
	var plan = G.level.plan
	var me := anchor * Vector3(1, 0, 1)
	var you: Vector3 = p.global_position * Vector3(1, 0, 1)
	var out := me - you
	var r := clampf(out.length(), 7.0, 12.0)
	mm_side = -mm_side
	for long in [MM_ARC, MM_ARC * 0.7, MM_ARC * 0.45]:
		for sd in [mm_side, -mm_side]:
			var at: Vector3 = you + out.normalized().rotated(Vector3.UP, sd * long / r) * r
			at = me + (at - me).limit_length(MM_ARC * 1.3)
			if at.distance_to(me) > 2.0 and (plan == null or plan.clear(me, at)):
				mm_side = sd
				return Vector3(at.x, anchor.y, at.z)
	if plan != null:   # no room that way: along the trail to you, if you're a way off
		var way: Vector3 = me + (plan.step_toward(me, you) - me).limit_length(MM_ARC)
		if way.distance_to(me) > 2.0 and way.distance_to(you) > 5.0 and plan.clear(me, way):
			return Vector3(way.x, anchor.y, way.z)
	return null


func _draw_lines() -> void:
	var high := clampf(G.fumes + G.trip * 0.8, 0.0, 1.0)
	line_mat.albedo_color = Color(0.8, 0.8, 0.75, lerpf(0.25, 0.9, high))
	line_mat.emission_energy_multiplier = high * 4.0
	var r := lerpf(0.006, 0.02, high)
	for l in lines:
		var a: Vector3 = (l[1] as Node3D).global_position
		var b: Vector3 = _mm_pivot() + l[2]
		var d := b - a
		var y := d.normalized()
		var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD).normalized()
		var z := x.cross(y)
		var w := 0.05 if l[1] == mm_hands[0] else r
		(l[0] as MeshInstance3D).global_transform = Transform3D(Basis(x * w, y * d.length(), z * w), (a + b) * 0.5)


## The rat it was holding comes off its tail and at you: a real rat, on a lob that lands where
## you are standing now.
func _mm_throw(p) -> void:
	held_rat.visible = false
	_mm_pose("throw", true)
	var from: Vector3 = held_rat.global_position
	var target: Vector3 = p.global_position + Vector3(0, 0.6, 0)
	var d := target - from
	var flight := maxf(0.15, Vector2(d.x, d.z).length() / MM_THROW)
	var r := Enemy.new()
	r.kind = Kind.RAT
	r.thrown = true
	r.velocity = Vector3(d.x / flight, d.y / flight + 0.5 * THROWN_G * flight, d.z / flight)
	G.main.world.add_child(r)
	r.global_position = from
	my_rats.append(r)
	G.play("squeak", from, 3.0, 1.7)
	G.play("swing", from, 0.0, 1.3)
	shoot_cd = randf_range(1.8, 3.2)
	mm_state = "hang"
	mm_threw = true
	mm_t = 0.6


# ---------------------------------------------------------------- thrown rats

const THROWN_G := 14.0
const STUN := 1.0            # on its back this long


## In the air, tumbling. Whatever it hits first, you included, it lands.
func _fly(delta: float, ts: float, p) -> void:
	velocity.y -= THROWN_G * delta * ts
	model.rotation += tumble * delta * ts
	var keep := velocity
	velocity = keep * ts
	move_and_slide()
	velocity = keep
	var chest: Vector3 = p.global_position + Vector3(0, 0.9, 0)
	if (global_position + Vector3(0, 0.3, 0)).distance_to(chest) < 0.9:
		p.take_damage(bite)
		G.main.shake(0.4)
		_land()
	elif get_slide_collision_count() > 0:
		_land()


## On its back, legs in the air, for a second. Then up and at you.
func _land() -> void:
	thrown = false
	flipped = STUN
	velocity = Vector3(0, velocity.y if velocity.y < 0.0 else 0.0, 0)
	model.rotation = Vector3(0, model.rotation.y, PI)
	model.position.y = 0.6
	G.play("squeak", global_position, 0.0, randf_range(0.6, 0.8))
	G.play("hit", global_position, -6.0, 0.6)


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
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, at, 1 | 16)
			if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				return true
	return false


## Grazing until it sees you. It's prey, and it knows what the gun is: catch it in the open and it
## stares for a moment, then bolts for the nearest thing that will hide it from you. It waits there,
## then comes again, faster than you can walk, with a twig snapping now and then. Look at it and
## it's off to cover again. Turn your back and inside a few metres it lowers its antlers and lunges,
## and once it's lunging, looking at it won't stop it. Corner it, with nowhere to hide, and it
## lunges too. The ram throws you; it wheels off for half a second.
func _ai_deer(delta: float, dt: float, ts: float, p, dist: float, flat: Vector3) -> void:
	if not active:
		head.rotation.x = lerp_angle(head.rotation.x, -0.9 + sin(t * 0.8) * 0.15, minf(1.0, dt * 3.0))   # head down, grazing
		velocity = Vector3(0, velocity.y - 20.0 * delta, 0)
		move_and_slide()
		return
	# antlers down while it lunges
	head.rotation.x = lerp_angle(head.rotation.x, -0.55 if lunge > 0.0 else 0.0, minf(1.0, dt * 10.0))
	var seen := _watched(p)
	seen_t = seen_t + dt if seen else 0.0
	cover_t -= dt
	if deer_back > 0.0:
		deer_back -= dt
		var away := -flat.normalized()
		velocity = Vector3(away.x * speed * 0.8 * ts, velocity.y - 20.0 * delta, away.z * speed * 0.8 * ts)
		move_and_slide()
		_face(away)
		_trot(dt, 12.0)
		return
	var goal: Vector3 = p.global_position
	var spd := speed
	if lunge > 0.0:
		lunge -= dt
		spd = DEER_LUNGE_SPEED
	else:
		match deer_mode:
			"stalk":
				if seen:
					if seen_t < DEER_STARE:
						_deer_stand(delta, dt, flat)
						return
					_deer_bolt(p, dist)
				elif dist < DEER_LUNGE:
					_deer_lunge()
			"bolt":
				hide_t -= dt
				stuck_t = stuck_t + dt if get_real_velocity().length() < 1.0 else 0.0
				if Vector2(hide_at.x - global_position.x, hide_at.z - global_position.z).length() < 0.6 or (stuck_t > 0.2 and not seen):
					deer_mode = "hide"
					hide_t = randf_range(1.0, 2.4)
				elif hide_t <= 0.0:   # it's taking too long
					deer_mode = "stalk"
				elif cover_t <= 0.0:   # you've moved: is that still out of your sight?
					cover_t = 0.4
					if not _covered(p, hide_at):
						_deer_bolt(p, dist)
			"hide":
				hide_t -= dt
				if seen and seen_t > 0.15:   # found it
					_deer_bolt(p, dist)
				elif hide_t <= 0.0 or (not seen and dist < DEER_LUNGE * 0.7):
					deer_mode = "stalk"
		if lunge > 0.0:
			spd = DEER_LUNGE_SPEED
		elif deer_mode == "bolt":
			goal = hide_at
			spd = DEER_BOLT_SPEED
		elif deer_mode == "hide":
			_deer_stand(delta, dt, flat)
			return
	_walk(goal, spd, delta, dt, ts)
	_trot(dt, 20.0 if spd > speed else 14.0)
	step_t -= dt
	if step_t <= 0.0:
		step_t = randf_range(0.25, 0.4) if spd > speed else randf_range(0.7, 1.4)
		G.play("twig", global_position, -1.0, randf_range(0.8, 1.2))
	if dist < 1.8 and deer_mode != "bolt":
		p.take_damage(bite)
		# thrown back and off your feet
		var shove := flat.normalized() * 10.0
		p.velocity = Vector3(shove.x, 4.5, shove.z)
		G.play("thunk", global_position, 6.0, 0.5)
		G.main.shake(0.9)
		lunge = 0.0
		deer_back = 0.5


func _deer_stand(delta: float, dt: float, flat: Vector3) -> void:
	velocity = Vector3(0, velocity.y - 20.0 * delta, 0)
	move_and_slide()
	_face(flat.normalized())
	for l in legs:
		l.rotation.x = lerpf(l.rotation.x, 0.0, minf(1.0, dt * 12.0))


func _deer_lunge() -> void:
	deer_mode = "stalk"
	lunge = 0.9
	path_t = 0.0
	G.play("stomp", global_position, 3.0, 1.3)


## Off to somewhere you can't see it. Nowhere to go and you're close: it comes at you instead.
func _deer_bolt(p, dist: float) -> void:
	var spot = _find_cover(p)
	cover_t = 0.4
	path_t = 0.0
	if spot == null:
		if dist < DEER_CORNERED:
			_deer_lunge()
			return
		spot = _away_from(p)
	if deer_mode != "bolt":
		hide_t = 4.0
		stuck_t = 0.0
	deer_mode = "bolt"
	hide_at = spot


## Is this spot hidden from where you're stood? All of a deer, not just its middle.
func _covered(p, at: Vector3) -> bool:
	var eye: Vector3 = p.cam.global_position
	var side := (at - eye).cross(Vector3.UP).normalized() * 0.4
	var space := get_world_3d().direct_space_state
	for q in [at + Vector3(0, 1.0, 0), at + Vector3(0, 1.0, 0) + side, at + Vector3(0, 1.0, 0) - side, at + Vector3(0, 1.75, 0)]:
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, q, 1 | 16)).is_empty():
			return false
	return true


## The handiest bit of cover: a short run, not past you, and not so far off that it's out of the fight.
func _find_cover(p):
	var plan = G.level.plan
	var best = null
	var least := INF
	var me := global_position * Vector3(1, 0, 1)
	var you: Vector3 = p.global_position * Vector3(1, 0, 1)
	for k in 40:
		var an := k * TAU / 40.0 * 7.0 + randf() * 0.15   # seven times round, further out as it goes
		var at := me + Vector3(sin(an), 0, cos(an)) * (2.0 + k * 0.3)
		var off := at.distance_to(you)
		if off < 5.0:
			continue
		var run := at.distance_to(me)
		if plan != null:
			if not plan.walkable(plan.at(at)):
				continue
			at = plan.pos(plan.at(at))
		elif not _los_to(at):
			continue
		if run + maxf(0.0, off - 14.0) >= least or not _covered(p, at):
			continue
		if plan != null and not plan.clear(me, at):   # the long way round, if it has to go round
			if not plan.nav.region.has_point(plan.at(me)) or plan.nav.is_point_solid(plan.at(me)):
				continue
			var way: Array = plan.nav.get_id_path(plan.at(me), plan.at(at))
			if way.is_empty() or way.any(func(c): return plan.pos(c).distance_to(you) < 3.0):
				continue
			run = way.size()
		elif Geometry3D.get_closest_point_to_segment(you, me, at).distance_to(you) < 3.0:
			continue
		var cost := run + maxf(0.0, off - 14.0)
		if cost < least:
			least = cost
			best = at
	return best


## No cover anywhere: at least get further away.
func _away_from(p) -> Vector3:
	var plan = G.level.plan
	var me := global_position * Vector3(1, 0, 1)
	var out: Vector3 = (me - p.global_position * Vector3(1, 0, 1)).normalized()
	for turn in [0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5]:
		var at: Vector3 = me + out.rotated(Vector3.UP, turn) * 6.0
		if plan.clear(me, at) if plan != null else _los_to(at):
			return at
	return me


func _trot(dt: float, rate: float) -> void:
	for k in legs.size():
		legs[k].rotation.x = sin(t * rate + k * PI * 0.5) * 0.5


## Up, eyes lit, and the ones hanging near it go too, each in its own time.
func _bat_wake() -> void:
	active = true
	lost = 0.0
	G.play("bat_chirp", global_position, 1.0, randf_range(0.9, 1.1))
	for e in eyes:
		geo.erase(e)
		e.material_override = eye_mat
		e.scale = Vector3.ONE * 1.4
	for e in G.main.enemies:
		if e != self and e.kind == Kind.BAT and not e.active and e.alarm < 0.0 and e.global_position.distance_to(global_position) < 5.0:
			e.alarm = randf_range(0.1, 1.2)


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
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, -0.1 if kind == Kind.BAT else 0.8, 0), p.global_position + Vector3(0, 1.5, 0), 1 | 16)   # a bat is up at the ceiling already
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _los_to(at: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.6, 0), at + Vector3(0, 0.6, 0), 1 | 16)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _wake() -> void:
	active = true
	if kind == Kind.BAT:
		_bat_wake()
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
	if kind == Kind.BAT and not active:
		_wake()   # hit in its sleep: the rest of them come
	if kind == Kind.RACCOON:
		_provoke()
	if kind == Kind.MARMOSET:
		rig.convulse(1.5)
		swing += Vector3(randf_range(-3, 3), 4.0, randf_range(-3, 3))   # yanked when it's hit
	active = true
	if kind == Kind.DEER and lunge <= 0.0 and hp > 0.0:   # hurt: anywhere but here
		deer_mode = "stalk"
		_deer_bolt(G.player, global_position.distance_to(G.player.global_position))
	var k := Vector3(dir.x, 0, dir.z)
	if k.length() > 0.01:
		knock = k.normalized() * (7.0 if kind == Kind.RAT else 0.0 if kind == Kind.DEER else 3.0)
	G.play("hit", global_position, 0.0, randf_range(0.9, 1.2))
	G.main.spawn_burst(global_position + Vector3(0, 0.0 if kind == Kind.BAT else 0.6, 0), _fx_col(), 6, 4.0)
	if hp <= 0.0:
		die()


func die() -> void:
	dying = true
	G.kills += 1
	G.main.enemies.erase(self)
	G.play("death", global_position, 0.0, randf_range(0.8, 1.2))
	var center := global_position + Vector3(0, 0.0 if kind == Kind.BAT else 0.6, 0)
	G.main.spawn_burst(center, _fx_col(), 26, 7.0)
	if kind == Kind.SHROOM:
		puff()   # so drop it from a distance
	for k in carried:
		G.main.spawn_bullet_pickup(global_position + Vector3(0, 0.4, 0), Vector3(randf_range(-2, 2), 2.0, randf_range(-2, 2)))
	var floor_pos := _drop_spot()
	var r := randf()
	if kind == Kind.ROACH:
		r *= 2.5   # there are always more of them
	if r < 0.12:
		G.main.spawn_pickup("paint", floor_pos)
	elif r < 0.22:
		G.main.spawn_pickup("shroom", floor_pos)
	queue_free()


func _drop_spot() -> Vector3:
	return Vector3(global_position.x, 0.0, global_position.z)


## The big cat has its own script (big_cat.gd), which fills these in.
func _setup() -> void:
	pass


func _ai_cat(_dt: float, _p) -> void:
	pass


func _fx_col() -> Color:
	var h := clampf((G.fumes + G.trip) * 1.4, 0.0, 1.0)
	return Color(0.4, 0.03, 0.03).lerp(col, h)
