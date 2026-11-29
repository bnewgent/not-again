extends CharacterBody3D
class_name Enemy
## Glitch rats, shadow people, spore shrooms, space jellies.

enum Kind { RAT, SHADOW, SHROOM, JELLY }

const GLITCH := preload("res://shaders/glitch.gdshader")
const GHOST := preload("res://shaders/ghost.gdshader")

var kind: int = Kind.RAT
var hp := 30.0
var speed := 6.0
var active := false
var attack_cd := 0.0
var shoot_cd := 2.0
var model: Node3D
var geo: Array = []
var tendrils: Array = []
var col := Color(0.3, 1.0, 0.4)
var flash := 0.0
var waypoint := Vector3.ZERO
var path_t := 0.0
var knock := Vector3.ZERO
var t := 0.0
var seed_v := 0.0
var squeak_t := 0.0
var dying := false


func _ready() -> void:
	seed_v = randf() * 100.0
	t = seed_v
	collision_layer = 4
	collision_mask = 1 | 4
	model = Node3D.new()
	add_child(model)
	var mult := 1.0 + 0.12 * (G.floor_num - 1)
	match kind:
		Kind.RAT:
			_build_rat()
			hp = 30.0 * mult
			speed = 6.0 + 0.25 * G.floor_num
		Kind.SHADOW:
			_build_shadow()
			hp = 160.0 * mult
			speed = 2.4 + 0.12 * G.floor_num
			collision_mask = 0
		Kind.SHROOM:
			_build_shroom()
			hp = 60.0 * mult
			collision_mask = 1
		Kind.JELLY:
			_build_jelly()
			hp = 70.0 * mult
			speed = 3.2
			collision_mask = 1
			position.y = 2.2
	G.main.enemies.append(self)
	shoot_cd = randf_range(1.0, 3.0)
	squeak_t = randf_range(1.0, 5.0)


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


func _build_shadow() -> void:
	col = Color(0.55, 0.1, 1.0)
	var m := ShaderMaterial.new()
	m.shader = GHOST
	m.set_shader_parameter("rim_color", Color(0.55, 0.1, 1.0))
	m.set_shader_parameter("base_alpha", 0.6)
	var body := CapsuleMesh.new()
	body.radius = 0.38
	body.height = 1.75
	_part(body, m, Vector3(0, 0.95, 0))
	_part(_sph(0.28, 0.56), m, Vector3(0, 2.0, 0))
	for sx in [-1.0, 1.0]:
		var arm := CapsuleMesh.new()
		arm.radius = 0.07
		arm.height = 1.2
		_part(arm, m, Vector3(sx * 0.46, 1.05, -0.05), Vector3(0.2, 0, sx * 0.15))
		_part(_sph(0.05, 0.1), G.emat(Color(1, 1, 1), 8.0), Vector3(sx * 0.1, 2.03, -0.24), Vector3.ZERO, false)
	var sh := CapsuleShape3D.new()
	sh.radius = 0.45
	sh.height = 2.2
	_shape(sh, Vector3(0, 1.1, 0))


func _build_shroom() -> void:
	var hues := [0.85, 0.05, 0.75, 0.95]
	col = Color.from_hsv(hues[randi() % hues.size()], 0.85, 1.0)
	_part(_cyl(0.16, 0.24, 0.85), G.neon_mat(Color(0.8, 0.75, 0.65), Color(1, 1, 1), 0.15, 0.0, 1.0, 0.4), Vector3(0, 0.42, 0))
	_part(_sph(0.65, 0.65), _glitch_mat(col, 1.4, Color(0.55, 0.12, 0.08)), Vector3(0, 0.95, 0))
	var spot := StandardMaterial3D.new()
	spot.albedo_color = Color(0.9, 0.88, 0.8)
	for i in 7:
		var a := randf() * TAU
		var e := randf_range(0.3, 1.2)
		var p := Vector3(cos(a) * sin(e) * 0.6, cos(e) * 0.3 + 0.95, sin(a) * sin(e) * 0.6)
		_part(_sph(0.07, 0.14), spot, p, Vector3.ZERO, false)
	# one big eye on the stem
	_part(_sph(0.11, 0.22), G.emat(Color(1, 0.95, 0.9), 0.4), Vector3(0, 0.55, -0.17), Vector3.ZERO, false)
	_part(_sph(0.05, 0.1), _black(), Vector3(0, 0.55, -0.26), Vector3.ZERO, false)
	var sh := CylinderShape3D.new()
	sh.radius = 0.6
	sh.height = 1.3
	_shape(sh, Vector3(0, 0.65, 0))


func _build_jelly() -> void:
	col = Color.from_hsv(randf_range(0.45, 0.6), 0.8, 1.0)
	var m := _glitch_mat(col, 1.6, col * 0.3, 0.8)
	_part(_sph(0.75, 0.75, true), m, Vector3(0, 0, 0))
	_part(_sph(0.25, 0.5), G.emat(Color(1, 0.3, 0.9), 4.0), Vector3(0, 0.15, 0), Vector3.ZERO, false)
	for i in 6:
		var a := i * TAU / 6.0
		var tn := _part(_cyl(0.04, 0.01, 1.4, 5), m, Vector3(cos(a) * 0.45, -0.7, sin(a) * 0.45))
		tendrils.append(tn)
	var sh := SphereShape3D.new()
	sh.radius = 0.75
	_shape(sh, Vector3(0, 0, 0))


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
	shoot_cd -= dt
	var to_p: Vector3 = p.global_position - global_position
	var flat := Vector3(to_p.x, 0, to_p.z)
	var dist := flat.length()
	if not active and not G.main.peace:
		if dist < 7.0 or (dist < 22.0 and _los(p)):
			_wake()
	match kind:
		Kind.RAT:
			_ai_rat(delta, dt, ts, p, dist, to_p)
		Kind.SHADOW:
			_ai_shadow(delta, dt, p, dist, flat)
		Kind.SHROOM:
			_ai_shroom(dt, p, dist, flat)
		Kind.JELLY:
			_ai_jelly(delta, dt, ts, p, dist, flat)
	if global_position.y < -30.0:
		G.main.enemies.erase(self)
		queue_free()


func _ai_rat(delta: float, dt: float, ts: float, p, dist: float, to_p: Vector3) -> void:
	if not active:
		velocity = Vector3(0, velocity.y - 20.0 * delta, 0)
		move_and_slide()
		return
	model.position.y = absf(sin(t * 16.0)) * 0.12
	path_t -= dt
	if path_t <= 0.0:
		path_t = 0.25
		waypoint = G.level.next_waypoint(global_position, p.global_position)
	var dir := waypoint - global_position
	dir.y = 0.0
	if dir.length() > 0.01:
		dir = dir.normalized()
	if dist > 3.0:
		dir = dir.rotated(Vector3.UP, sin(t * 5.0 + seed_v) * 0.35)
	knock = knock.move_toward(Vector3.ZERO, 20.0 * dt)
	velocity.x = dir.x * speed * ts + knock.x
	velocity.z = dir.z * speed * ts + knock.z
	velocity.y -= 20.0 * delta
	move_and_slide()
	_face(dir)
	if dist < 1.3 and absf(to_p.y) < 1.5 and attack_cd <= 0.0:
		p.take_damage(10.0)
		attack_cd = 0.8
		G.play("squeak", global_position, 0.0, randf_range(0.8, 1.2))
	squeak_t -= dt
	if squeak_t <= 0.0:
		squeak_t = randf_range(2.0, 5.0)
		G.play("squeak", global_position, -6.0, randf_range(0.7, 1.4))


func _ai_shadow(delta: float, dt: float, p, dist: float, flat: Vector3) -> void:
	model.position.y = sin(t * 1.5) * 0.08
	if not active:
		return
	var dir := flat.normalized() if dist > 0.01 else Vector3.ZERO
	knock = knock.move_toward(Vector3.ZERO, 8.0 * dt)
	global_position += (dir * speed + knock) * dt
	global_position.y = lerpf(global_position.y, p.global_position.y, minf(1.0, delta * 2.0))
	_face(dir)
	if dist < 1.2:
		p.take_damage(28.0 * dt, attack_cd > 0.0)
		if attack_cd <= 0.0:
			attack_cd = 0.6


func _ai_shroom(dt: float, p, dist: float, flat: Vector3) -> void:
	var pulse := 1.0 + maxf(0.0, 0.6 - shoot_cd) * 0.4
	model.scale = Vector3(pulse, 1.0 / pulse, pulse)
	if not active:
		return
	_face(flat.normalized())
	if shoot_cd <= 0.0 and dist < 28.0 and _los(p):
		shoot_cd = randf_range(1.6, 2.6)
		_shoot(p, global_position + Vector3(0, 1.0, 0), 9.0)
	velocity = Vector3(0, velocity.y - 20.0 * dt, 0)
	move_and_slide()


func _ai_jelly(delta: float, dt: float, ts: float, p, dist: float, flat: Vector3) -> void:
	for i in tendrils.size():
		var tn: MeshInstance3D = tendrils[i]
		tn.rotation = Vector3(sin(t * 3.0 + i) * 0.3, 0, cos(t * 2.5 + i * 1.7) * 0.3)
	var hover: float = p.global_position.y + 2.2 + sin(t) * 0.3
	if not active:
		global_position.y = lerpf(global_position.y, hover, minf(1.0, delta))
		return
	var dir := Vector3.ZERO
	if dist > 9.0:
		path_t -= dt
		if path_t <= 0.0:
			path_t = 0.3
			waypoint = G.level.next_waypoint(global_position, p.global_position)
		dir = waypoint - global_position
		dir.y = 0.0
		dir = dir.normalized()
	elif dist < 5.0:
		dir = -flat.normalized()
	else:
		dir = flat.normalized().rotated(Vector3.UP, PI * 0.5) * 0.5
	knock = knock.move_toward(Vector3.ZERO, 8.0 * dt)
	velocity = dir * speed * ts + knock
	velocity.y = (hover - global_position.y) * 2.0
	move_and_slide()
	if shoot_cd <= 0.0 and dist < 24.0 and _los(p):
		shoot_cd = randf_range(1.2, 2.0)
		_shoot(p, global_position + Vector3(0, -0.4, 0), 11.0)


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
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.8, 0), p.global_position + Vector3(0, 1.5, 0), 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _wake() -> void:
	active = true
	if kind == Kind.RAT:
		G.play("squeak", global_position, 0.0, 1.3)


func take_damage(d: float, dir: Vector3) -> void:
	if dying:
		return
	hp -= d
	flash = 1.0
	active = true
	var k := Vector3(dir.x, 0, dir.z)
	if k.length() > 0.01:
		knock = k.normalized() * (7.0 if kind == Kind.RAT else 3.0)
	G.play("hit", global_position, 0.0, randf_range(0.9, 1.2))
	G.main.spawn_burst(global_position + Vector3(0, 0.6, 0), _fx_col(), 6, 4.0)
	if hp <= 0.0:
		die()


func die() -> void:
	dying = true
	G.kills += 1
	G.main.enemies.erase(self)
	G.play("death", global_position, 0.0, randf_range(0.8, 1.2))
	var center := global_position + Vector3(0, 0.6 if kind != Kind.SHADOW else 1.2, 0)
	G.main.spawn_burst(center, _fx_col(), 26, 7.0)
	var floor_pos := Vector3(global_position.x, 0.0, global_position.z)
	var r := randf()
	if r < 0.22:
		G.main.spawn_pickup("paint", floor_pos)
	elif r < 0.4:
		G.main.spawn_pickup("shroom", floor_pos)
	queue_free()


func _fx_col() -> Color:
	var h := clampf((G.fumes + G.trip) * 1.4, 0.0, 1.0)
	if kind == Kind.JELLY or kind == Kind.SHADOW:
		h = 1.0
	return Color(0.4, 0.03, 0.03).lerp(col, h)
