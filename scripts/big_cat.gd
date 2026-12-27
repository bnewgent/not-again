extends Enemy
class_name BigCat
## The jungle's own. A jaguar that's never in the room with you: it keeps to the far side of the green
## wall, where you can't go. It shoves its head through the leaves and growls, and a second later it
## jumps. Turn to the growl and shoot it, or it has half your health. Any hit stops the jump and sends
## it off; two sober rounds kill it, or one if you're properly high. Get something solid in between
## and it jumps into that instead. Then it's back over the wall and round to somewhere else.

const WARN := 1.0            # growl to jump
const LEAP := 24.0           # how fast it comes, m/s
const REACH := 1.25
const HURT := 0.5            # of your full health
const NEAR := 5.0            # how far off it likes to be
const FAR := 12.5
const FIRST := [2.5, 6.0]   # seconds in the rooms before it starts, and between goes after that
const AGAIN := [12.0, 22.0]
const AWAY_Y := -15.0

var st := "away"             # away, growl, leap, land, leave
var st_t := 0.0
var wait := 0.0
var in_room := 0.0
var wall_n := Vector3.FORWARD   # into the room, from where it came through
var from := Vector3.ZERO
var to := Vector3.ZERO
var leap_s := 0.5
var arc := 1.0
var struck := false
var neck: Node3D
var jaw: Node3D
var hip: Array = []          # front left, front right, back left, back right
var knee: Array = []
var tail: Array = []
var lamp: Array = []         # its eyes
var shine: StandardMaterial3D
var glare: OmniLight3D       # on the leaves round its face while it growls
var tally := {"growls": 0, "leaps": 0, "bites": 0, "blocked": 0, "shot": 0}   # for --cat


func _setup() -> void:
	hp = 200.0
	collision_mask = 0
	wait = randf_range(FIRST[0], FIRST[1])
	_build()
	_go_away()


func _on(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, scl := Vector3.ONE, flashy := true) -> MeshInstance3D:
	var mi := _part(mesh, mat, pos, Vector3.ZERO, flashy)
	mi.reparent(parent, false)
	mi.position = pos
	mi.scale = scl
	return mi


func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


func _build() -> void:
	col = Color(1.0, 0.55, 0.05)
	shine = G.emat(Color(1.0, 0.72, 0.12), 1.2)
	var fur := _glitch_mat(Color(1.0, 0.5, 0.05), 1.3, Color(0.5, 0.31, 0.12))
	var pale := _glitch_mat(Color(1.0, 0.9, 0.5), 0.9, Color(0.68, 0.6, 0.46))
	var spot := _glitch_mat(Color(0.6, 0.0, 1.0), 2.4, Color(0.05, 0.035, 0.025))
	var mouth := _glitch_mat(Color(1.0, 0.0, 0.25), 2.2, Color(0.3, 0.06, 0.06))
	var tooth := _glitch_mat(Color(0.9, 1.0, 1.0), 2.0, Color(0.85, 0.8, 0.66))
	var r := RandomNumberGenerator.new()
	r.seed = 9
	# [radius, centre, stretch]: deep chest, long back, heavy haunches
	var lumps := [[0.31, Vector3(0, 0.78, -0.42), Vector3(0.95, 1.05, 1.15)], [0.27, Vector3(0, 0.76, 0.05), Vector3(0.92, 0.95, 1.7)],
		[0.3, Vector3(0, 0.78, 0.5), Vector3(0.95, 1.0, 1.15)]]
	for l in lumps:
		_on(model, _sph(l[0], l[0] * 2.0), fur, l[1], l[2])
		for k in 24:   # spots, lying on the skin
			var d := Vector3(r.randf_range(-1, 1), r.randf_range(-0.35, 1.0), r.randf_range(-1, 1)).normalized()
			var at: Vector3 = l[1] + d * l[0] * l[2]
			var inside := false
			for o in lumps:
				if o != l and ((at - o[1]) / (o[0] * o[2])).length() < 0.98:
					inside = true
			if inside:
				continue
			var s := _on(model, _sph(0.05, 0.1), spot, at)
			s.basis = Basis(Quaternion(Vector3.UP, d)) * Basis.from_scale(Vector3(r.randf_range(0.6, 1.15), 0.16, r.randf_range(0.6, 1.15)))
	_on(model, _sph(0.24, 0.48), pale, Vector3(0, 0.64, 0.02), Vector3(0.85, 0.8, 1.9))   # belly
	neck = _pivot(model, Vector3(0, 0.92, -0.66))
	_on(neck, _sph(0.2, 0.4), fur, Vector3(0, 0.0, -0.02), Vector3(1.0, 1.0, 1.3))
	_on(neck, _sph(0.2, 0.4), fur, Vector3(0, 0.07, -0.29), Vector3(0.95, 0.78, 1.15))
	_on(neck, _box(Vector3(0.13, 0.1, 0.2)), fur, Vector3(0, 0.075, -0.49)).rotation.x = -0.22   # the bridge of the nose
	for sx in [-1.0, 1.0]:
		_on(neck, _sph(0.075, 0.15), pale, Vector3(sx * 0.052, 0.015, -0.52), Vector3(1.0, 0.75, 1.15))
		_on(neck, _sph(0.07, 0.14), fur, Vector3(sx * 0.13, 0.03, -0.36), Vector3(0.8, 1.0, 1.3))   # cheekbones
		var brow := _on(neck, _box(Vector3(0.105, 0.035, 0.09)), fur, Vector3(sx * 0.085, 0.158, -0.465))
		brow.rotation = Vector3(0.2, 0, sx * 0.42)
	_on(neck, _box(Vector3(0.07, 0.04, 0.03)), _black(), Vector3(0, 0.07, -0.6), Vector3.ONE, false)
	for k in 5:
		_on(neck, _sph(0.03, 0.06), spot, Vector3((k - 2) * 0.055, 0.215 - absf(k - 2) * 0.014, -0.33 + absf(k - 2) * 0.03), Vector3(0.7, 0.3, 1.2))
	jaw = _pivot(neck, Vector3(0, -0.03, -0.34))
	_on(jaw, _box(Vector3(0.15, 0.045, 0.2)), pale, Vector3(0, -0.035, -0.1))
	_on(jaw, _box(Vector3(0.11, 0.02, 0.17)), mouth, Vector3(0, -0.005, -0.1))
	_on(neck, _box(Vector3(0.13, 0.02, 0.16)), mouth, Vector3(0, -0.035, -0.46))
	for sx in [-1.0, 1.0]:
		for q in [[neck, Vector3(sx * 0.055, -0.07, -0.54), -1.0], [jaw, Vector3(sx * 0.05, 0.025, -0.17), 1.0]]:
			var f := _on(q[0], _cyl(0.0, 0.016, 0.085, 6), tooth, q[1])
			f.rotation.x = PI if q[2] < 0.0 else 0.0
		var ear := _on(neck, _sph(0.052, 0.104), fur, Vector3(sx * 0.135, 0.2, -0.17), Vector3(0.9, 1.0, 0.45))
		ear.rotation = Vector3(0.5, 0, -sx * 0.7)   # laid back
		lamp.append(_on(neck, _sph(0.026, 0.052), shine, Vector3(sx * 0.082, 0.125, -0.49), Vector3(1.15, 0.8, 0.7), false))
	for lz in [-0.5, 0.56]:
		var back: bool = lz > 0.0
		for sx in [-1.0, 1.0]:
			var h := _pivot(model, Vector3(sx * 0.19, 0.72, lz))
			_on(h, _sph(0.13, 0.26), fur, Vector3(0, -0.06, 0), Vector3(0.85, 1.5, 1.35 if back else 1.0))
			_on(h, _cyl(0.085, 0.065, 0.3), fur, Vector3(0, -0.22, 0))
			var k := _pivot(h, Vector3(0, -0.36, 0))
			_on(k, _cyl(0.065, 0.05, 0.32), fur, Vector3(0, -0.15, 0))
			_on(k, _sph(0.08, 0.12), pale, Vector3(0, -0.31, -0.04), Vector3(1.0, 0.85, 1.35))
			for c in 3:
				_on(h if c < 2 else k, _sph(0.03, 0.06), spot, Vector3(sx * 0.08, -0.12 - c * 0.12 if c < 2 else -0.08, 0.02), Vector3(0.35, 1.0, 1.0))
			hip.append(h)
			knee.append(k)
	var p: Node3D = model
	for k in 8:
		p = _pivot(p, Vector3(0, 0.86, 0.8) if k == 0 else Vector3(0, 0, 0.13))
		var w := 0.045 - k * 0.002
		_on(p, _cyl(w, w, 0.15, 8), spot if k in [3, 5, 7] else fur, Vector3(0, 0, 0.065)).rotation.x = PI * 0.5
		tail.append(p)
	glare = OmniLight3D.new()
	glare.light_color = Color(1.0, 0.7, 0.3)
	glare.omni_range = 3.2
	glare.light_energy = 0.0
	neck.add_child(glare)
	glare.position = Vector3(0, 0.3, -1.0)
	# easy to hit if you're pointing the right way
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.75, 0.85, 1.5)
	_shape(sh, Vector3(0, 0.75, 0.05))
	var sh2 := SphereShape3D.new()
	sh2.radius = 0.38
	_shape(sh2, Vector3(0, 0.97, -0.98))


func _pose(front: float, front_k: float, back: float, back_k: float, neck_x: float, jaw_x: float, tail_x: float, dt: float) -> void:
	var k := minf(1.0, dt * 16.0)
	for i in 4:
		hip[i].rotation.x = lerpf(hip[i].rotation.x, (front if i < 2 else back) + (0.12 if i % 2 == 0 else -0.12), k)
		knee[i].rotation.x = lerpf(knee[i].rotation.x, front_k if i < 2 else back_k, k)
	neck.rotation.x = lerpf(neck.rotation.x, neck_x, k)
	jaw.rotation.x = lerpf(jaw.rotation.x, jaw_x, k)
	for i in tail.size():
		tail[i].rotation.x = lerpf(tail[i].rotation.x, tail_x + sin(t * 9.0 - i * 0.7) * 0.05, k)
		tail[i].rotation.y = sin(t * 6.0 - i * 0.6) * 0.13


func hear(_pos: Vector3) -> void:
	pass


func _to(s: String) -> void:
	st = s
	st_t = 0.0


func _go_away() -> void:
	_to("away")
	active = false
	model.visible = false
	collision_layer = 0
	in_room = 0.0
	global_position.y = AWAY_Y


func _leaves(at: Vector3, n: int) -> void:
	G.main.spawn_burst(at, Color(0.03, 0.09, 0.02).lerp(Color(0.2, 0.9, 0.1), clampf(G.fumes + G.trip, 0.0, 1.0)), n, 5.0)


func _solid(a: Vector3, b: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1 | 16))


## Somewhere along the outside of this room with nothing beyond it and a clear jump at you. Mostly
## not where you're already looking. [point on the wall, its normal], or [] if there's nowhere.
func _pick(p, area: int) -> Array:
	var plan = G.level.plan
	var chest: Vector3 = p.global_position + Vector3(0, 1.1, 0)
	var look: Vector3 = -p.cam.global_transform.basis.z
	look.y = 0.0
	look = look.normalized()
	var walls: Array = plan.walls.filter(func(w): return w["area"] == area and w["len"] >= 2.0)
	var best := []
	var bs := -INF
	for k in 40:
		if walls.is_empty():
			break
		var w: Dictionary = walls[randi() % walls.size()]
		var n: Vector3 = w["n"]
		var at: Vector3 = w["mid"] + w["along"] * randf_range(-0.5, 0.5) * (w["len"] - 1.6)
		var d := Vector2(at.x - chest.x, at.z - chest.z).length()
		if d < NEAR or d > FAR:
			continue
		var out := true
		for q in [0.5, 1.5, 2.5]:   # the real outside, not the back of another room
			out = out and not plan.tile.has(plan.at(at - n * q))
		if not out:
			continue
		at.y = randf_range(1.3, 1.9)
		var face := at + n * 1.0 + Vector3(0, 0.97, 0)
		var ball := PhysicsShapeQueryParameters3D.new()
		ball.shape = _sph3(0.3)
		ball.transform.origin = face
		ball.collision_mask = 1 | 16
		if not get_world_3d().direct_space_state.intersect_shape(ball, 1).is_empty() or not _solid(face, chest).is_empty() \
				or not _solid(face, chest + Vector3(0, 0.6, 0)).is_empty() or not _clear_jump(at, chest):
			continue
		var score := randf() * 1.5 - look.dot(Vector3(at.x - chest.x, 0, at.z - chest.z).normalized())
		if score > bs:
			bs = score
			best = [at, n]
	return best


## Room for the whole of it, all the way along the jump.
func _clear_jump(a: Vector3, chest: Vector3) -> bool:
	var b := chest - Vector3(0, 0.95, 0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _sph3(0.3)
	q.collision_mask = 1 | 16
	var high := 0.35 + 0.05 * a.distance_to(chest)
	for i in range(3, 12):
		var k := i / 12.0
		q.transform.origin = a.lerp(b, k) + Vector3.UP * (0.85 + high * 4.0 * k * (1.0 - k))
		if not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			return false
	return true


func _sph3(r: float) -> SphereShape3D:
	var s := SphereShape3D.new()
	s.radius = r
	return s


func _ai_cat(dt: float, p) -> void:
	st_t += dt
	var hot: bool = st == "growl" or st == "leap"
	shine.emission_energy_multiplier = 7.0 if hot else 1.2
	glare.light_energy = move_toward(glare.light_energy, 2.2 if st == "growl" else 0.0, dt * 14.0)
	for e in lamp:
		e.scale = Vector3(1.15, 0.8, 0.7) * (1.35 if hot else 1.0)
	var chest: Vector3 = p.global_position + Vector3(0, 1.1, 0)
	match st:
		"away":
			var area: int = G.level.plan.area_at(p.global_position) if G.level.plan != null else -1
			if G.main.peace or area < 0 or G.level.plan.is_link(area) or G.level.plan.areas[area]["type"] in ["start", "exit", "nook"]:
				in_room = 0.0
				return
			in_room += dt
			wait -= dt
			if wait > 0.0 or in_room < 1.2:
				return
			var spot := _pick(p, area)
			if spot.is_empty():
				wait = 0.5
				return
			wall_n = spot[1]
			from = spot[0]
			global_position = from - wall_n * 0.9
			rotation = Vector3(0, atan2(-wall_n.x, -wall_n.z), 0)
			model.rotation = Vector3.ZERO
			model.visible = true
			collision_layer = 4
			active = true
			struck = false
			tally["growls"] += 1
			_to("growl")
			var mouth_at: Vector3 = spot[0] + wall_n * 0.6 + Vector3(0, 1.0, 0)
			G.play("cat_growl", mouth_at, 9.0, randf_range(0.94, 1.06))
			_leaves(mouth_at, 16)
		"growl":
			# head and shoulders through the leaves, eyes on you
			var k := clampf(st_t / 0.14, 0.0, 1.0)
			global_position = from - wall_n * 0.9 * (1.0 - k) + wall_n.cross(Vector3.UP) * sin(t * 47.0) * 0.012
			if st_t > WARN - 0.16:
				global_position -= wall_n * 0.18   # gathers itself
			var d := chest - (global_position + Vector3(0, 0.97, 0))
			neck.rotation.y = clampf(wrapf(atan2(-d.x, -d.z) - rotation.y, -PI, PI), -1.1, 1.1)
			_pose(0.9, -0.9, 0.6, -1.0, -0.12, -0.38 + sin(t * 40.0) * 0.05, 0.1, dt)
			if st_t >= WARN:
				_to("leap")
				tally["leaps"] += 1
				from = global_position
				leap_s = clampf(from.distance_to(chest) / LEAP, 0.26, 0.6)
				arc = 0.35 + 0.05 * from.distance_to(chest)
				neck.rotation.y = 0.0
				G.play("cat_scream", from + Vector3(0, 1, 0), 6.0, randf_range(0.95, 1.05))
				_leaves(from + wall_n + Vector3(0, 0.9, 0), 22)
		"leap":
			to = chest - Vector3(0, 0.95, 0)   # it doesn't miss. shoot it, or have something in the way
			var k := clampf(st_t / leap_s, 0.0, 1.0)
			var at := from.lerp(to, k) + Vector3.UP * arc * 4.0 * k * (1.0 - k)
			var mid := Vector3(0, 0.85, 0)
			var was := global_position
			_face_now(to - from)
			model.rotation.x = lerpf(0.25, -0.3, k)
			_pose(1.75, -0.25, -1.1, 0.5, 0.1, -0.75, 0.05, dt)
			if k > 0.12 and not _solid(was + mid, at + mid).is_empty():
				tally["blocked"] += 1
				G.play("thunk", was, 2.0, 0.6)
				G.main.shake(0.25)
				_down()
				return
			global_position = at
			if (at + mid).distance_to(chest) < REACH or k >= 1.0:
				tally["bites"] += 1
				struck = true
				p.take_damage(p.max_hp * HURT)
				G.play("chomp", p.global_position, 4.0, 0.7)
				G.main.shake(0.9)
				var shove := (to - from) * Vector3(1, 0, 1)
				shove = shove.normalized() * 6.0
				p.velocity = Vector3(shove.x, 3.0, shove.z)
				_down()
		"land":   # on the ground by you for a moment
			global_position.y = move_toward(global_position.y, 0.0, dt * 9.0)
			model.rotation.x = lerpf(model.rotation.x, 0.0, minf(1.0, dt * 12.0))
			model.rotation.z = lerpf(model.rotation.z, 0.0, minf(1.0, dt * 8.0))
			_pose(0.35, -0.7, 0.5, -0.9, 0.2, -0.3, 0.1, dt)
			if st_t > 0.45 and global_position.y <= 0.01:
				_leave()
		"leave":   # two bounds and over the wall
			var k := clampf(st_t / leap_s, 0.0, 1.0)
			var two := fmod(k * 2.0, 1.0)
			var high := 0.7 if k < 0.5 else 1.6
			global_position = from.lerp(to, k) + Vector3.UP * (high * 4.0 * two * (1.0 - two) + (maxf(0.0, k - 0.5) * 2.0 * to.y))
			global_position.y = maxf(global_position.y - to.y * k, 0.0) if k < 0.5 else global_position.y - to.y * k + maxf(0.0, k - 0.5) * 2.0 * to.y
			var reach := sin(two * PI)
			_pose(1.5 * reach, -0.5, -1.0 * reach, 0.3, 0.0, -0.1, 0.1, dt)
			if k >= 1.0:
				_leaves(to + wall_n + Vector3(0, 1.0, 0), 14)
				wait = randf_range(AGAIN[0], AGAIN[1])
				_go_away()
		"back":   # hit with its head through the leaves: gone
			global_position -= wall_n * dt * 7.0
			if st_t > 0.3:
				wait = randf_range(AGAIN[0], AGAIN[1])
				_go_away()


func _face_now(d: Vector3) -> void:
	rotation.y = atan2(-d.x, -d.z)


func _down() -> void:
	_to("land")


## Away over the nearest bit of outside wall it can get to.
func _leave() -> void:
	var plan = G.level.plan
	var best: Vector3 = from
	var bd := INF
	for w in plan.walls:
		var along: Vector3 = w["along"]
		var at: Vector3 = w["mid"] + along * clampf((global_position - w["mid"]).dot(along), -w["len"] * 0.5 + 0.6, w["len"] * 0.5 - 0.6)
		var n: Vector3 = w["n"]
		if w["len"] < 1.6 or plan.tile.has(plan.at(at - n * 0.5)) or plan.tile.has(plan.at(at - n * 1.5)):
			continue
		var d := Vector2(at.x - global_position.x, at.z - global_position.z).length()
		var eye := Vector3(0, 0.8, 0)
		if d < 2.0 or not _solid(global_position + eye, at + n * 0.5 + eye).is_empty():
			d += 20.0
		if d < bd:
			bd = d
			best = at
			wall_n = n
	from = global_position
	to = best - wall_n * 1.6 + Vector3(0, 1.2, 0)
	leap_s = clampf(from.distance_to(to) / 11.0, 0.5, 1.3)
	model.rotation = Vector3.ZERO
	_face_now(to - from)
	_to("leave")


func take_damage(d: float, dir: Vector3) -> void:
	if dying or st == "away":
		return
	tally["shot"] += 1
	if st == "leap":
		d = maxf(d, hp + 1.0)   # caught in the air, one shot does it
	super(d, dir)
	if dying:
		return
	G.play("cat_scream", global_position, 3.0, 1.35)
	if st == "growl":
		_to("back")
	elif st == "leap":
		model.rotation.z = 0.9 if randf() < 0.5 else -0.9   # knocked out of the air
		_down()


func _drop_spot() -> Vector3:   # it may have died half way through a wall
	var at := Vector3(global_position.x, 0.0, global_position.z)
	for k in 8:
		if G.level.plan.walkable(G.level.plan.at(at)):
			break
		at += wall_n * 0.5
	return at
