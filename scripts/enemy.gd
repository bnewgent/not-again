extends CharacterBody3D
class_name Enemy
## Glitch rats, spore shrooms, dust moths, and the small roaches the boss sheds.

enum Kind { RAT, SHROOM, MOTH, ROACH }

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
var bite := 10.0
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
const MOTH_EAT := 1.0        # seconds from seeing you to lights out
const MOTH_WINDUP := 0.55
var wake_t := 0.0
var rest := 0.8              # circling time before the next swoop
var blacked := false
var eyes: Array = []
var eye_mat := G.emat(Color(1.0, 0.06, 0.03), 3.0)   # what its eyes turn to in the dark
var wings: Array = []        # [pivot, side, phase]
var home := 0                # area it lives in
var lamp = null
var moth_state := "seek"     # seek, cling, dark, windup, swoop
var moth_t := 0.0
var swoop_to := Vector3.ZERO
var bit := false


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
			speed = minf(4.8 + 0.2 * G.floor_num, 5.6)   # always under Player.WALK (6.175), so you can back off
		Kind.SHROOM:
			_build_shroom()
			hp = 60.0 * mult
			collision_mask = 1
		Kind.ROACH:
			_build_roach()
			hp = 20.0 * mult
			speed = 4.4
			bite = 5.0
			flank = 0.0
		Kind.MOTH:
			_build_moth()
			hp = 60.0   # always one good shot
			collision_mask = 1
			position.y = 2.0
			home = G.level.area_of(position)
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
	if not active and not G.main.peace:
		if dist < (14.0 if kind == Kind.MOTH else 22.0) and _los(p):   # it has to actually see you. no hearing through walls
			_wake()
	match kind:
		Kind.RAT, Kind.ROACH:
			_ai_rat(delta, dt, ts, p, dist, to_p)
		Kind.SHROOM:
			_ai_shroom(dt, p, dist, flat)
		Kind.MOTH:
			_ai_moth(dt, ts, p, flat)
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
		_shoot(p, global_position + Vector3(0, STEM_H + 0.17, 0), 9.0)
	velocity = Vector3(0, velocity.y - 20.0 * dt, 0)
	move_and_slide()


## Sits on a lamp. One second after it sees you the whole room goes black and it comes for you.
## Shoot it off the lamp in time and none of that happens. Kill it later and the lights come back.
func _ai_moth(dt: float, ts: float, p, flat: Vector3) -> void:
	moth_t += dt
	var flap := 9.0
	var spread := 0.55
	var pitch := 0.0
	var target := global_position
	var spd := MOTH_SPEED
	var flutter := 1.0
	if active and not blacked:
		wake_t += dt
		for l in G.level.lamps.get(home, []):
			if l["lit"]:
				G.level.dim_lamp(l, 0.3 if randf() < wake_t * 0.5 else 1.0)
		if wake_t >= MOTH_EAT:
			_black_out()
	match moth_state:
		"seek":
			if lamp == null or not lamp["lit"]:
				lamp = _nearest_lamp()
			if lamp != null:
				target = _perch()
				if global_position.distance_to(target) < 0.35:
					_moth_to("cling")
				elif global_position.distance_to(target) < 1.5:
					flutter = 0.0
		"cling":
			# flat against the lamp, eye spots staring. this is the time to shoot it
			target = _perch()
			spd = 1.5
			flutter = 0.0
			flap = 30.0 if active else 1.5
			spread = 0.25 if active else 0.12
			pitch = PI * 0.5
		"dark":
			# circling you, out of reach
			var a := t * 1.3 + seed_v
			target = p.global_position + Vector3(cos(a) * 4.0, 2.2, sin(a) * 4.0)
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
				p.take_damage(14.0)
			if bit or global_position.distance_to(swoop_to) < 0.4 or moth_t > 3.0:
				rest = randf_range(0.8, 1.6)
				_moth_to("dark")
	if moth_state == "dark" and G.level.plan != null:
		# no sight of you: come round through the doorways, under the frames
		if not _los(p):
			target = G.level.next_waypoint(global_position, p.global_position)
			target.y = 1.8
	elif moth_state == "seek" and G.level.area_of(global_position) != home:
		target = G.level.next_waypoint(global_position, G.level.area_center(home))
		target.y = 1.8
	squeak_t -= dt
	if active and squeak_t <= 0.0 and moth_state != "cling":
		squeak_t = randf_range(0.7, 1.1)
		G.play("flutter", global_position, -2.0, randf_range(0.85, 1.05))
	var to := target - global_position
	var want := to.limit_length(1.0) * spd
	want += Vector3(sin(t * 3.1 + seed_v), sin(t * 4.7) * 0.8, cos(t * 2.6 + seed_v)) * flutter
	knock = knock.move_toward(Vector3.ZERO, 8.0 * dt)
	velocity = want * ts + knock
	move_and_slide()
	if moth_state == "cling":
		_face(-flat.normalized())
	elif moth_state in ["windup", "dark"]:
		_face(flat.normalized())
	else:
		_face(Vector3(to.x, 0, to.z).normalized())
	model.rotation.x = lerp_angle(model.rotation.x, pitch, minf(1.0, dt * 5.0))
	if blacked:
		eye_mat.emission_energy_multiplier = 9.0 if moth_state in ["windup", "swoop"] else 3.0
	for w in wings:
		w[0].rotation.z = w[1] * (0.12 + sin(t * flap - w[2]) * spread)


func _black_out() -> void:
	blacked = true
	for e in eyes:
		geo.erase(e)
		e.material_override = eye_mat
		e.scale = Vector3.ONE * 1.5
	lamp = null
	G.level.blackout(home)
	G.play("fizzle", global_position, 4.0)
	G.main.spawn_burst(global_position, Color(0.45, 0.42, 0.36), 10, 2.0)
	G.main.hud.flash_msg("lights out. it's still in here.")
	rest = 0.8
	_moth_to("dark")


func _moth_to(s: String) -> void:
	moth_state = s
	moth_t = 0.0


## Just behind the lamp as you see it, so the light falls on its wings.
func _perch() -> Vector3:
	var l: Vector3 = lamp["light"].global_position
	var away: Vector3 = l - G.player.global_position
	away.y = 0.0
	return l + away.normalized() * 0.5 + Vector3(0, -0.3, 0)


func _nearest_lamp():
	var best = null
	for l in G.level.lit_lamps(home):
		if best == null or global_position.distance_to(l["light"].global_position) < global_position.distance_to(best["light"].global_position):
			best = l
	return best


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
	if kind == Kind.MOTH:
		for l in G.level.lamps.get(home, []):
			if l["lit"]:
				G.level.dim_lamp(l, 1.0)
		if blacked:
			G.level.blackout(home, false)   # lights come back
	G.kills += 1
	G.main.enemies.erase(self)
	G.play("death", global_position, 0.0, randf_range(0.8, 1.2))
	var center := global_position + Vector3(0, 0.6, 0)
	G.main.spawn_burst(center, _fx_col(), 26, 7.0)
	if kind == Kind.SHROOM:
		puff()   # so drop it from a distance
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
