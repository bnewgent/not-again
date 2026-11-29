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

# shadow person
var sh_mat: ShaderMaterial
var sh_eye_mat: StandardMaterial3D
var sh_teeth_mat: StandardMaterial3D
var sh_spine: Node3D
var sh_head: Node3D
var sh_mouth: Node3D
var sh_arms: Array = []
var sh_state := "stalk"     # stalk -> windup -> lunge -> recover; stagger when hit
var sh_t := 0.0
var sh_watched := false
var sh_los_t := 0.0
var sh_los := false
var sh_blink_cd := 6.0
var sh_whisper_cd := 3.0
var sh_jerk_t := 0.0
var sh_jerk := Vector3.ZERO
var sh_lunge_dir := Vector3.ZERO
var sh_hit_done := false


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
			speed = (6.0 + 0.25 * G.floor_num) * 0.95
		Kind.SHADOW:
			_build_shadow()
			hp = 150.0 * mult
			speed = 2.6 + 0.12 * G.floor_num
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


## Shadow person: gaunt, stooped, too tall, arms past its knees, lower half trailing off as smoke.
## Sober it's a dark smudge with two pinprick eyes; high, it gets a glowing rim.
func _build_shadow() -> void:
	col = Color(0.5, 0.22, 0.95)
	sh_mat = ShaderMaterial.new()
	sh_mat.shader = GHOST
	sh_mat.set_shader_parameter("rim_color", col)
	sh_mat.set_shader_parameter("core_color", Color(0.01, 0.0, 0.02))
	sh_mat.set_shader_parameter("base_alpha", 0.75)
	sh_mat.set_shader_parameter("scan", 0.25)
	sh_mat.set_shader_parameter("snap", 0.0)
	var m := sh_mat
	sh_eye_mat = G.emat(Color(1.0, 0.95, 0.9), 3.0)
	sh_teeth_mat = G.emat(Color(1.0, 0.85, 0.8), 2.0)

	sh_spine = _sn(model, Vector3(0, 0.95, 0))
	_sp(sh_spine, _cap(0.21, 1.05), m, Vector3(0, 0.45, 0), Vector3.ZERO, Vector3(1.0, 1.0, 0.6))
	_sp(sh_spine, _cyl(0.2, 0.04, 1.0), m, Vector3(0, -0.45, 0.02))                                   # trails off into smoke
	_sp(sh_spine, _cap(0.085, 0.78), m, Vector3(0, 0.93, 0.04), Vector3(0, 0, PI * 0.5))                # high bony shoulders
	for i in 4:
		_sp(sh_spine, _cap(0.03, 0.42 - i * 0.04), m, Vector3(0, 0.75 - i * 0.12, -0.11), Vector3(0, 0, PI * 0.5))   # ribs
	var neck := _sn(sh_spine, Vector3(0, 0.98, -0.03), Vector3(-0.55, 0, 0))
	_sp(neck, _cap(0.05, 0.34), m, Vector3(0, 0.13, 0))
	sh_head = _sn(neck, Vector3(0, 0.3, 0), Vector3(0.35, 0, 0))
	_sp(sh_head, _sph(0.14, 0.28), m, Vector3(0, 0.14, 0), Vector3.ZERO, Vector3(0.82, 1.65, 1.0))
	for sx in [-1.0, 1.0]:
		_sp(sh_head, _sph(0.018, 0.036), sh_eye_mat, Vector3(sx * 0.045, 0.14, -0.128), Vector3.ZERO, Vector3(1.0, 0.7, 1.0), false)
	# the grin: a slit and a row of teeth that only open when it's about to get you
	sh_mouth = _sn(sh_head, Vector3(0, 0.0, -0.118))
	_sp(sh_mouth, _box(Vector3(0.15, 0.05, 0.02)), _black(), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, false)
	for i in 11:
		var x := (i - 5) * 0.013
		var y := 0.012 - absf(x) * 0.25
		_sp(sh_mouth, _box(Vector3(0.008, 0.03, 0.012)), sh_teeth_mat, Vector3(x, y, -0.008), Vector3(0, 0, x * 2.0), Vector3.ONE, false)
		_sp(sh_mouth, _box(Vector3(0.008, 0.025, 0.012)), sh_teeth_mat, Vector3(x, y - 0.028, -0.008), Vector3(0, 0, -x * 2.0), Vector3.ONE, false)
	sh_mouth.scale = Vector3(0.6, 0.05, 1.0)

	for sx in [-1.0, 1.0]:
		var shn := _sn(sh_spine, Vector3(sx * 0.37, 0.92, 0.03))
		_sp(shn, _cap(0.045, 0.62), m, Vector3(0, -0.28, 0))
		var el := _sn(shn, Vector3(0, -0.57, 0))
		_sp(el, _cap(0.038, 0.62), m, Vector3(0, -0.28, 0))
		var hand := _sn(el, Vector3(0, -0.58, 0))
		_sp(hand, _sph(0.05, 0.08), m, Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 1.0, 0.6))
		var fingers: Array = []
		for f in 4:
			var fn := _sn(hand, Vector3((f - 1.5) * 0.025, -0.02, 0), Vector3(0, 0, (f - 1.5) * 0.12 * sx))
			_sp(fn, _cyl(0.004, 0.013, 0.3, 5), m, Vector3(0, -0.15, 0))
			fingers.append(fn)
		sh_arms.append({"sh": shn, "el": el, "fingers": fingers, "sx": sx})

	# smoke dragging behind it
	var smoke := CPUParticles3D.new()
	smoke.amount = 26
	smoke.lifetime = 1.6
	smoke.local_coords = false
	var sm := _sph(0.12, 0.24)
	sm.radial_segments = 8
	sm.rings = 4
	smoke.mesh = sm
	smoke.material_override = sh_mat
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smoke.emission_box_extents = Vector3(0.18, 0.45, 0.12)
	smoke.position = Vector3(0, 0.55, 0)
	smoke.direction = Vector3.UP
	smoke.spread = 40.0
	smoke.gravity = Vector3(0, 0.4, 0)
	smoke.initial_velocity_min = 0.05
	smoke.initial_velocity_max = 0.3
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 1.0))
	sc.add_point(Vector2(1.0, 0.0))
	smoke.scale_amount_curve = sc
	model.add_child(smoke)

	var shp := CapsuleShape3D.new()
	shp.radius = 0.4
	shp.height = 2.3
	_shape(shp, Vector3(0, 1.2, 0))


func _sn(parent: Node3D, pos: Vector3, rot := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation = rot
	parent.add_child(n)
	return n


func _sp(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE, flashy := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	if flashy:
		geo.append(mi)
	return mi


func _cap(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 10
	c.rings = 4
	return c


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
	sh_t += dt
	var h := clampf(G.vis_fumes() + G.vis_trip() * 0.8, 0.0, 1.0)
	var presence := 0.5 + 0.5 * smoothstep(0.0, 0.6, h)
	var dir := flat.normalized() if dist > 0.01 else Vector3.ZERO

	# is Charlie looking right at it? (it's a corner-of-your-eye thing)
	sh_los_t -= delta
	if sh_los_t <= 0.0:
		sh_los_t = 0.15
		sh_los = _los(p)
	var cam_fwd: Vector3 = -p.cam.global_transform.basis.z
	var to_me: Vector3 = (global_position + Vector3(0, 1.4, 0) - p.cam.global_position).normalized()
	sh_watched = active and sh_los and cam_fwd.dot(to_me) > 0.9

	knock = knock.move_toward(Vector3.ZERO, 8.0 * dt)
	var move := Vector3.ZERO
	var rear := 0.0          # 0 hunched .. 1 reared up
	var reach := 0.0         # arms out toward you
	var spread := 0.0        # arms flung wide
	var grin := 0.0
	var eye := 3.0

	if not active:
		sh_state = "stalk"
		presence *= 0.8
	else:
		match sh_state:
			"stalk":
				move = dir * speed * (0.12 if sh_watched else 1.9)
				sh_whisper_cd -= dt
				if sh_whisper_cd <= 0.0:
					sh_whisper_cd = randf_range(4.0, 8.0)
					G.play("whisper", global_position + Vector3(0, 1.6, 0), -6.0, randf_range(0.8, 1.1))
				sh_blink_cd -= dt
				if sh_blink_cd <= 0.0 and not sh_watched and dist > 9.0:
					_shadow_blink(p)
				if dist < 3.0 and attack_cd <= 0.0:
					sh_state = "windup"
					sh_t = 0.0
					G.play("shriek", global_position + Vector3(0, 1.8, 0), 0.0, randf_range(0.9, 1.05))
			"windup":
				var k := clampf(sh_t / 0.75, 0.0, 1.0)
				rear = smoothstep(0.0, 0.6, k)
				spread = smoothstep(0.0, 0.7, k)
				grin = smoothstep(0.2, 0.8, k)
				eye = lerpf(3.0, 14.0, k)
				presence = 1.0
				move = -dir * 0.4   # leans back before it comes
				if sh_t >= 0.75:
					sh_state = "lunge"
					sh_t = 0.0
					sh_hit_done = false
					sh_lunge_dir = dir
					G.play("swing", global_position, 2.0, 0.55)
			"lunge":
				rear = 0.5
				reach = 1.0
				grin = 1.0
				eye = 14.0
				presence = 1.0
				move = sh_lunge_dir * 15.0
				if not sh_hit_done and dist < 1.6:
					sh_hit_done = true
					p.take_damage(26.0)
					G.main.shake(0.6)
				if sh_t >= 0.22:
					sh_state = "recover"
					sh_t = 0.0
			"recover":
				# drifts back with its guard down: this is when to unload on it
				move = -dir * 1.6
				presence *= 0.75
				grin = 1.0 - smoothstep(0.0, 0.5, sh_t)
				if sh_t >= 1.1:
					sh_state = "stalk"
					attack_cd = randf_range(1.0, 2.0)
			"stagger":
				if fmod(sh_t, 0.1) < 0.05:
					presence *= 0.6
				if sh_t >= 0.5:
					sh_state = "stalk"

	global_position += (move + knock) * dt
	global_position.y = lerpf(global_position.y, p.global_position.y, minf(1.0, delta * 2.0))
	if sh_state != "lunge":
		_face(dir)

	# while you stare at it: it locks up and glitches. otherwise: sudden head tilts.
	sh_jerk_t -= delta
	if sh_jerk_t <= 0.0:
		sh_jerk_t = randf_range(0.04, 0.12) if sh_watched else randf_range(0.6, 2.0)
		sh_jerk = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * (0.06 if sh_watched else 0.0)
		if not sh_watched and randf() < 0.5:
			sh_head.rotation.z = randf_range(-0.5, 0.5)
	model.position = Vector3(0, sin(t * 1.5) * 0.06, 0) + sh_jerk
	sh_mat.set_shader_parameter("snap", 1.0 if sh_watched else 0.0)
	sh_mat.set_shader_parameter("presence", presence)
	sh_mat.set_shader_parameter("fade_y0", global_position.y + 0.05)
	sh_mat.set_shader_parameter("fade_y1", global_position.y + 1.0)
	sh_eye_mat.emission_energy_multiplier = eye * (0.6 + 0.4 * presence)
	sh_teeth_mat.emission_energy_multiplier = 1.0 + grin * 3.0

	var l := minf(1.0, delta * 12.0)
	sh_spine.rotation.x = lerpf(sh_spine.rotation.x, -0.12 + rear * 0.3 - reach * 0.35, l)
	sh_spine.scale.y = lerpf(sh_spine.scale.y, 1.0 + rear * 0.12, l)
	sh_mouth.scale = sh_mouth.scale.lerp(Vector3(0.6 + grin * 0.6, 0.05 + grin * 1.1, 1.0), l)
	sh_head.rotation.x = lerpf(sh_head.rotation.x, 0.35 - rear * 0.5, l)
	sh_head.rotation.z = lerpf(sh_head.rotation.z, 0.0, delta * 1.5)
	for a in sh_arms:
		var sx: float = a["sx"]
		var sway := sin(t * 1.1 + sx) * 0.08
		var shn: Node3D = a["sh"]
		var el: Node3D = a["el"]
		shn.rotation.x = lerpf(shn.rotation.x, -reach * 1.5 - spread * 0.5 + sway, l)
		shn.rotation.z = lerpf(shn.rotation.z, sx * (0.06 + spread * 1.9), l)
		el.rotation.x = lerpf(el.rotation.x, -0.15 - spread * 0.4 + reach * 0.15, l)
		var fs: Array = a["fingers"]
		for i in fs.size():
			var fn: Node3D = fs[i]
			fn.rotation.x = -0.2 - spread * 0.5 + sin(t * 7.0 + i * 1.3 + sx) * 0.12


## Out of sight and far away: suddenly it's a lot closer, somewhere you aren't looking.
func _shadow_blink(p) -> void:
	sh_blink_cd = randf_range(7.0, 11.0)
	var cam_fwd: Vector3 = -p.cam.global_transform.basis.z
	cam_fwd.y = 0.0
	cam_fwd = cam_fwd.normalized()
	var off := cam_fwd.rotated(Vector3.UP, randf_range(PI * 0.6, PI * 1.4)) * randf_range(5.0, 6.5)
	global_position = Vector3(p.global_position.x + off.x, p.global_position.y, p.global_position.z + off.z)
	G.play("whisper", global_position + Vector3(0, 1.6, 0), 0.0, 0.7)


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
	if kind == Kind.SHADOW:
		if sh_state == "recover":
			d *= 1.5
		elif sh_state == "windup" or sh_state == "stalk":
			sh_state = "stagger"   # a hit breaks its wind-up
			sh_t = 0.0
			attack_cd = maxf(attack_cd, 0.6)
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
	if kind == Kind.SHADOW:
		_shadow_death()
	var floor_pos := Vector3(global_position.x, 0.0, global_position.z)
	var r := randf()
	if r < 0.22:
		G.main.spawn_pickup("paint", floor_pos)
	elif r < 0.4:
		G.main.spawn_pickup("shroom", floor_pos)
	queue_free()


## It tears apart; for a second the eyes are still there, looking at you.
func _shadow_death() -> void:
	G.main.spawn_burst(global_position + Vector3(0, 1.0, 0), Color(0.03, 0.0, 0.06), 30, 3.0)
	G.play("whisper", global_position + Vector3(0, 1.6, 0), 2.0, 0.55)
	var eyes := Node3D.new()
	G.main.world.add_child(eyes)
	var em := G.emat(Color(1.0, 0.95, 0.9), 8.0)
	for e in sh_head.get_children():
		if e is MeshInstance3D and (e as MeshInstance3D).material_override == sh_eye_mat:
			var mi := MeshInstance3D.new()
			mi.mesh = (e as MeshInstance3D).mesh
			mi.material_override = em
			eyes.add_child(mi)
			mi.global_transform = (e as MeshInstance3D).global_transform
	var tw := eyes.create_tween()
	tw.tween_interval(1.1)
	tw.tween_property(eyes, "scale", Vector3(1.0, 0.0, 1.0), 0.08)
	tw.tween_callback(eyes.queue_free)


func _fx_col() -> Color:
	var h := clampf((G.vis_fumes() + G.vis_trip()) * 1.4, 0.0, 1.0)
	if kind == Kind.JELLY or kind == Kind.SHADOW:
		h = 1.0
	return Color(0.4, 0.03, 0.03).lerp(col, h)
