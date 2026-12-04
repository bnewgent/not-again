extends Node3D
class_name Level
## Procedural floor: a grid of rooms joined by doorways, dressed per theme.

const S := 16.0      # room cell size
const DOOR := 4.0    # doorway width
const T := 0.5       # wall thickness
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const SCREEN := preload("res://shaders/screen.gdshader")
const SWIRL := preload("res://shaders/swirl.gdshader")
const FUNGUS := preload("res://shaders/fungus.gdshader")
const BOSS := preload("res://scripts/boss.gd")

var theme := "basement"
var H := 4.5
var floor_num := 1
var rooms := {}
var adj := {}
var dist_from_start := {}
var start_cell := Vector2i.ZERO
var exit_cell := Vector2i.ZERO
var exit_pos := Vector3.ZERO
var rng := RandomNumberGenerator.new()
var m := {}
var blocked := {}
var path_cache := {}
var flicker_lights: Array = []
var high_lights: Array = []   # [light, energy], only shine when you're high
var lamps := {}        # cell -> [{light, glow, lit}], what dust moths go for
var t := 0.0


func build(p_floor: int, p_theme: String, seed_v: int) -> void:
	floor_num = p_floor
	theme = p_theme
	rng.seed = seed_v
	match theme:
		"basement":
			H = 4.5
		"laundry":
			H = 3.8
		"theater":
			H = 7.5
		"cellar":
			H = 15.0
	_make_mats()
	if theme == "cellar":
		_build_cellar()
		return
	_gen_layout()
	_build_geometry()
	for c in rooms.keys():
		match theme:
			"basement":
				_decor_basement(c)
			"laundry":
				_decor_laundry(c)
			"theater":
				_decor_theater(c)
		if c != start_cell and floor_num > 1 and rng.randf() < 0.25:
			_intrusion(c)
	_make_exit_door()
	_spawn_contents()


func _process(delta: float) -> void:
	t += delta
	var hi := clampf(G.fumes + G.trip * 0.7, 0.0, 1.0)
	for h in high_lights:
		h[0].light_energy = h[1] * hi
	for l in flicker_lights:
		var light: OmniLight3D = l
		var base: float = light.get_meta("base")
		light.light_energy = base * (0.15 if rng.randf() < 0.04 else 1.0)


# ---------------------------------------------------------------- boss arena

func _fungus(real: Color, neon: Color, gills := 0.0, spots := 1.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = FUNGUS
	mat.set_shader_parameter("real_color", real)
	mat.set_shader_parameter("color", neon)
	mat.set_shader_parameter("gills", gills)
	mat.set_shader_parameter("spots", spots)
	return mat


## One big open cave, 3 x 3 cells with no walls between them. Flat floor.
func _build_cellar() -> void:
	for x in [-1, 0, 1]:
		for z in [0, -1, -2]:
			rooms[Vector2i(x, z)] = true
			adj[Vector2i(x, z)] = []
	for c in rooms.keys():
		for d in DIRS:
			if rooms.has(c + d):
				_link(c, c + d)
	start_cell = Vector2i.ZERO
	dist_from_start = _bfs(start_cell)
	exit_pos = Vector3(9999, 0, 9999)   # no way out until it's dead
	var mid := cell_pos(Vector2i(0, -1))
	for c in rooms.keys():
		_box(Vector3(S, T, S), cell_pos(c) + Vector3(0, -T * 0.5, 0), m["floor"])
		_box(Vector3(S, T, S), cell_pos(c) + Vector3(0, H + T * 0.5, 0), m["ceil"])
		for d in DIRS:
			if not rooms.has(c + d):
				_edge(c, d)
	# rough rock over the flat walls
	for d in DIRS:
		var out := Vector3(d.x, 0, d.y)
		var along := Vector3(d.y, 0, -d.x)
		var a := -S * 1.5 + 1.0
		while a < S * 1.5:
			var wd := rng.randf_range(2.5, 4.5)
			var hgt := rng.randf_range(4.0, H)
			var dep := rng.randf_range(0.8, 2.6)
			var b := _box(Vector3(wd + 0.8, hgt, dep * 2.0), mid + out * S * 1.5 + along * a + Vector3(0, hgt * 0.5 - 0.2, 0), m["wall"])
			b.rotation.y = atan2(out.x, out.z) + rng.randf_range(-0.12, 0.12)
			a += wd * 0.85
	for i in 34:
		var sh := rng.randf_range(1.5, 6.0)
		_cyl(rng.randf_range(0.3, 1.1), 0.02, sh, mid + Vector3(rng.randf_range(-22, 22), H - sh * 0.5, rng.randf_range(-22, 22)), m["wall"], false, null, 7)
	for i in 26:
		var rl := rng.randf_range(2.0, 7.0)
		var rt := _cyl(0.09, 0.02, rl, mid + Vector3(rng.randf_range(-21, 21), H - rl * 0.5, rng.randf_range(-21, 21)), m["wood"], false, null, 5)
		rt.rotation = Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
	# the paint river
	var rz := 2.0
	while rz > -38.0:
		var pm := PlaneMesh.new()
		pm.size = Vector2(rng.randf_range(3.5, 5.5), 6.0)
		pm.subdivide_width = 4
		pm.subdivide_depth = 4
		_mi(pm, Vector3(sin(rz * 0.16) * 4.0, 0.012 + fmod(absf(rz), 3.0) * 0.004, rz), m["river"]).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rz -= 3.7
	# mushrooms as tall as trees, around the edge: the trunks are your cover
	var neons := [Color(0.5, 0.08, 1.0), Color(0.08, 0.7, 1.0), Color(0.95, 0.12, 0.8), Color(0.35, 0.15, 1.0)]
	var n := 12
	for i in range(1, n - 1):   # none right where you walk in
		var an := (i + 0.5) * TAU / n + rng.randf_range(-0.12, 0.12)
		var p := mid + Vector3(sin(an), 0, cos(an)) * rng.randf_range(15.5, 19.5)
		var neon: Color = neons[i % neons.size()]
		_giant(p, rng.randf_range(0.75, 1.25), neon)
		for k in 5:
			_shroom_model(p + Vector3(rng.randf_range(-2.5, 2.5), 0, rng.randf_range(-2.5, 2.5)), rng.randf_range(0.8, 2.6))
		if i % 2 == 0:
			var gl := OmniLight3D.new()
			gl.light_color = neon
			gl.light_energy = 0.0
			gl.omni_range = 15.0
			gl.position = p + Vector3(0, 3.5, 0) + (mid - p).normalized() * 2.5
			add_child(gl)
			high_lights.append([gl, 3.5])
	# somebody ran work lights down here once
	for q in [Vector3(0, 0, 14), Vector3(-9, 0, 3), Vector3(9, 0, -3), Vector3(0, 0, -13)]:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.8, 0.55)
		l.light_energy = 9.0
		l.omni_range = 27.0
		l.position = mid + q + Vector3(0, 8.0, 0)
		l.shadow_enabled = q.x != 0.0
		add_child(l)
		_sphere(0.16, 0.32, l.position, G.emat(Color(1.0, 0.8, 0.5), 6.0))
		_cyl(0.015, 0.015, H - 8.0, l.position + Vector3(0, (H - 8.0) * 0.5, 0), m["metal"])
	# the one shelf still standing
	var shelf := Node3D.new()
	shelf.position = Vector3(-6.0, 0, 3.5)
	shelf.rotation.y = 0.5
	add_child(shelf)
	for sx in [-1.2, 1.2]:
		_box(Vector3(0.1, 2.2, 0.6), Vector3(sx, 1.1, 0), m["wood"], false, shelf)
	for y in [0.35, 1.1, 1.85]:
		_box(Vector3(2.4, 0.07, 0.6), Vector3(0, y, 0), m["wood"], false, shelf)
		for k in rng.randi_range(2, 5):
			_cyl(0.08, 0.08, 0.26, Vector3(rng.randf_range(-1.0, 1.0), y + 0.17, rng.randf_range(-0.15, 0.15)), _paint_mat(), false, shelf, 10)
	_collider(shelf, _shape_box(Vector3(2.5, 2.2, 0.6)), Vector3(0, 1.1, 0))
	for q in [Vector3(4.0, 0, 2.5), Vector3(-12, 0, -16), Vector3(12, 0, -16)]:
		G.main.spawn_pickup("paint", q)
	G.main.spawn_pickup("shroom", Vector3(-11, 0, -28))
	G.main.spawn_pickup("shroom", Vector3(11, 0, -5))
	var boss := BOSS.new()
	boss.arena = mid
	boss.position = mid + Vector3(0, 0, -8)
	boss.rotation.y = PI
	G.main.world.add_child(boss)


func _giant(p: Vector3, s: float, neon: Color) -> void:
	var hgt := 7.0 * s
	var root := Node3D.new()
	root.position = p
	root.rotation.y = rng.randf() * TAU
	add_child(root)
	_cyl(0.55 * s, 1.0 * s, hgt, Vector3(0, hgt * 0.5, 0), _fungus(Color(0.42, 0.38, 0.3), neon.lerp(Color(0.4, 0.8, 1.0), 0.25), 0.35, 0.0), true, root, 14)
	var cap := _sphere(3.4 * s, 1.9 * s, Vector3(0, hgt - 0.3 * s, 0), _fungus(Color(0.27, 0.18, 0.12), neon), root, true)
	cap.rotation = Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
	var gill := CylinderMesh.new()
	gill.top_radius = 3.35 * s
	gill.bottom_radius = 0.6 * s
	gill.height = 0.8 * s
	gill.radial_segments = 28
	_mi(gill, Vector3(0, -0.4 * s, 0), _fungus(Color(0.45, 0.4, 0.31), neon.lerp(Color.WHITE, 0.35), 1.0, 0.0), cap)


## The boss is dead: a door stands where there wasn't one, well clear of the body.
func open_exit(away_from: Vector3) -> void:
	var best := 1e9
	for c in [Vector2i(0, 0), Vector2i(0, -2), Vector2i(0, -1)]:
		var d := cell_pos(c).distance_to(G.player.global_position)
		if d < best and cell_pos(c).distance_to(away_from) > 8.5:
			best = d
			exit_cell = c
	_make_exit_door()
	G.play("portal", cell_pos(exit_cell), -4.0, 0.6)


func lit_lamps(c: Vector2i) -> Array:
	return lamps.get(c, []).filter(func(l): return l["lit"])


func _add_lamp(c: Vector2i, light: OmniLight3D, glow: Array) -> void:
	if not lamps.has(c):
		lamps[c] = []
	lamps[c].append({"light": light, "glow": glow, "lit": true})


## k = 1 is full brightness
func dim_lamp(lamp: Dictionary, k: float) -> void:
	var light: OmniLight3D = lamp["light"]
	light.light_energy = float(light.get_meta("base")) * k


## Out for good. A dying filament's worth of light stays so the room is dark, not black.
func kill_lamp(lamp: Dictionary) -> void:
	lamp["lit"] = false
	flicker_lights.erase(lamp["light"])
	dim_lamp(lamp, 0.14)
	var dead := StandardMaterial3D.new()
	dead.albedo_color = Color(0.16, 0.14, 0.12)
	for g in lamp["glow"]:
		g.material_override = dead


# ---------------------------------------------------------------- layout

func cell_pos(c: Vector2i) -> Vector3:
	return Vector3(c.x * S, 0.0, c.y * S)


func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / S), roundi(p.z / S))


func start_pos() -> Vector3:
	return cell_pos(start_cell) + Vector3(0, 0.1, 3.0)


func _link(a: Vector2i, b: Vector2i) -> void:
	if not adj[a].has(b):
		adj[a].append(b)
	if not adj[b].has(a):
		adj[b].append(a)


func _gen_layout() -> void:
	var target := mini(6 + floor_num * 2, 15)
	rooms[Vector2i.ZERO] = true
	adj[Vector2i.ZERO] = []
	var order: Array[Vector2i] = [Vector2i.ZERO]
	var guard := 0
	while rooms.size() < target and guard < 2000:
		guard += 1
		var from: Vector2i = order[rng.randi() % order.size()]
		var n: Vector2i = from + DIRS[rng.randi() % 4]
		if rooms.has(n):
			continue
		rooms[n] = true
		adj[n] = []
		_link(from, n)
		order.append(n)
	for c in rooms.keys():
		for d in DIRS:
			var n: Vector2i = c + d
			if rooms.has(n) and not adj[c].has(n) and rng.randf() < 0.2:
				_link(c, n)
	start_cell = Vector2i.ZERO
	dist_from_start = _bfs(start_cell)
	var best := -1
	for c in dist_from_start.keys():
		if dist_from_start[c] > best:
			best = dist_from_start[c]
			exit_cell = c
	_reserve(start_cell, Rect2(-2.5, -2.5, 5.0, 7.0))
	_reserve(start_cell, Rect2(-3.6, -5.0, 2.8, 2.8))
	_reserve(start_cell, Rect2(0.8, -5.3, 2.8, 2.8))
	_reserve(exit_cell, Rect2(-2.5, -2.5, 5.0, 5.0))


func _bfs(from: Vector2i) -> Dictionary:
	var dist := {from: 0}
	var q: Array[Vector2i] = [from]
	var i := 0
	while i < q.size():
		var c := q[i]
		i += 1
		for n in adj[c]:
			if not dist.has(n):
				dist[n] = dist[c] + 1
				q.append(n)
	return dist


func path_next(a: Vector2i, b: Vector2i) -> Vector2i:
	var key := Vector4i(a.x, a.y, b.x, b.y)
	if path_cache.has(key):
		return path_cache[key]
	var parent := {a: a}
	var q: Array[Vector2i] = [a]
	var i := 0
	while i < q.size():
		var c := q[i]
		i += 1
		if c == b:
			break
		for n in adj[c]:
			if not parent.has(n):
				parent[n] = c
				q.append(n)
	var result := a
	if parent.has(b):
		var cur := b
		while parent[cur] != a:
			cur = parent[cur]
		result = cur
	path_cache[key] = result
	return result


## Where an enemy at `from` should walk to reach `to`, routing through doorways.
func next_waypoint(from: Vector3, to: Vector3) -> Vector3:
	if theme == "cellar":
		return to   # open floor, nothing to route around
	var a := cell_of(from)
	var b := cell_of(to)
	if a == b or not rooms.has(a) or not rooms.has(b):
		return to
	var nxt := path_next(a, b)
	if nxt == a:
		return to
	var door := (cell_pos(a) + cell_pos(nxt)) * 0.5
	var flat := Vector2(from.x - door.x, from.z - door.z).length()
	if flat < 1.6:
		return door + (cell_pos(nxt) - cell_pos(a)).normalized() * 3.0
	return door


func _reserve(c: Vector2i, r: Rect2) -> void:
	if not blocked.has(c):
		blocked[c] = []
	blocked[c].append(r)


## Random free spot inside room c. Returns Vector3 or null.
func _spot(c: Vector2i, radius: float, margin := 2.0, avoid_lanes := true):
	for i in 30:
		var x := rng.randf_range(-S * 0.5 + margin, S * 0.5 - margin)
		var z := rng.randf_range(-S * 0.5 + margin, S * 0.5 - margin)
		if avoid_lanes and (absf(x) < 2.6 or absf(z) < 2.6):
			continue
		var r := Rect2(x - radius, z - radius, radius * 2.0, radius * 2.0)
		var ok := true
		for b in blocked.get(c, []):
			if (b as Rect2).intersects(r):
				ok = false
				break
		if ok:
			_reserve(c, r)
			return cell_pos(c) + Vector3(x, 0, z)
	return null


# ---------------------------------------------------------------- materials / helpers

func _make_mats() -> void:
	match theme:
		"basement":
			m["floor"] = G.neon_mat(Color(0.2, 0.19, 0.17), Color(1.0, 0.45, 0.1), 1.0, 0.0)
			m["wall"] = G.neon_mat(Color(0.27, 0.25, 0.22), Color(0.2, 1.0, 0.45), 2.0, 0.0)
			m["ceil"] = G.neon_mat(Color(0.1, 0.09, 0.08), Color(0.2, 0.8, 1.0), 1.0, 0.0)
			m["door"] = G.neon_mat(Color(0.32, 0.2, 0.11), Color(1.0, 0.55, 0.15), 0.3, 0.0)
			m["light"] = Color(1.0, 0.72, 0.45)
		"laundry":
			var cyan := Color(0.15, 0.85, 1.0)
			m["floor"] = G.neon_mat(Color(0.5, 0.49, 0.41), cyan, 1.6, 0.0, 1.0, 0.5, 0.45)
			m["floor"].set_shader_parameter("check", 0.8)
			m["floor"].set_shader_parameter("check_color", Color(0.2, 0.29, 0.25))
			m["wall"] = G.neon_mat(Color(0.4, 0.42, 0.35), cyan, 1.6, 0.0, 1.0, 0.6)
			m["ceil"] = G.neon_mat(Color(0.36, 0.37, 0.33), cyan, 1.6, 0.0)
			m["ceil"].set_shader_parameter("check", 0.8)
			m["ceil"].set_shader_parameter("check_color", Color(0.3, 0.31, 0.27))
			m["door"] = G.neon_mat(Color(0.3, 0.31, 0.32), Color(0.4, 0.5, 1.0), 0.3, 0.0, 1.0, 0.3, 0.5)
			m["light"] = Color(0.95, 0.98, 0.9)
			m["washer"] = G.neon_mat(Color(0.6, 0.61, 0.58), Color(0.5, 0.35, 1.0), 0.46, 0.0, 1.0, 0.3, 0.4)
			m["chrome"] = G.neon_mat(Color(0.5, 0.51, 0.53), Color(1.0, 0.4, 0.85), 0.06, 0.0, 1.0, 0.1, 0.25, 0.3)
			m["panel"] = G.neon_mat(Color(0.04, 0.04, 0.05), Color(0.2, 0.9, 1.0), 0.1, 0.0, 1.0, 0.1, 0.3)
			m["glass"] = _swirl_mat(Color(0.035, 0.045, 0.055), 0.0, 0.0, 0.12)
			m["suds"] = _swirl_mat(Color(0.2, 0.21, 0.18), 1.0, 0.07, 0.06)
		"cellar":
			m["floor"] = G.neon_mat(Color(0.23, 0.17, 0.11), Color(0.1, 0.5, 0.35), 2.0, 0.0, 1.0, 0.9, 1.0)
			m["wall"] = G.neon_mat(Color(0.2, 0.16, 0.12), Color(0.05, 0.55, 0.5), 2.0, 0.0, 1.0, 0.9, 1.0)
			m["ceil"] = G.neon_mat(Color(0.1, 0.08, 0.06), Color(0.05, 0.4, 0.45), 3.0, 0.0, 1.0, 0.9, 1.0)
			m["door"] = G.neon_mat(Color(0.32, 0.2, 0.11), Color(1.0, 0.55, 0.15), 0.3, 0.0)
			m["wall"].set_shader_parameter("blotch", 0.0)
			m["ceil"].set_shader_parameter("blotch", 0.0)
			m["river"] = _swirl_mat(Color(0.15, 0.17, 0.19), 0.8, 0.08, 0.05)
		"theater":
			m["floor"] = G.neon_mat(Color(0.2, 0.04, 0.07), Color(1.0, 0.1, 0.7), 0.8, 0.0)
			m["wall"] = G.neon_mat(Color(0.26, 0.03, 0.06), Color(0.6, 0.2, 1.0), 1.5, 0.0, 1.0, 0.7)
			m["ceil"] = G.neon_mat(Color(0.05, 0.03, 0.06), Color(1.0, 0.2, 0.8), 2.0, 0.0)
			m["door"] = G.neon_mat(Color(0.12, 0.12, 0.13), Color(1.0, 0.15, 0.6), 0.3, 0.0, 1.0, 0.3, 0.5, 0.6)
			m["light"] = Color(1.0, 0.75, 0.55)
	m["crate"] = G.neon_mat(Color(0.38, 0.24, 0.12), Color(1.0, 0.6, 0.1), 0.35, 0.0)
	m["pipe"] = G.neon_mat(Color(0.25, 0.27, 0.26), Color(0.2, 1.0, 0.7), 0.22, 0.0, 1.0, 0.3, 0.6)
	m["metal"] = G.neon_mat(Color(0.3, 0.31, 0.33), Color(0.3, 0.6, 1.0), 0.3, 0.0, 1.0, 0.3, 0.5)
	m["seat"] = G.neon_mat(Color(0.42, 0.05, 0.08), Color(1.0, 0.3, 0.6), 0.3, 0.0, 1.0, 0.6)
	m["seat_trip"] = G.neon_mat(Color(0.42, 0.05, 0.08), Color(0.3, 1.0, 0.3), 0.12, 0.0, 1.0, 0.6)
	m["wood"] = G.neon_mat(Color(0.3, 0.18, 0.1), Color(1.0, 0.5, 0.2), 0.5, 0.0)
	m["stem"] = G.neon_mat(Color(0.75, 0.7, 0.6), Color(1.0, 1.0, 1.0), 0.2, 0.0, 1.0, 0.3)


func _swirl_mat(real: Color, ragged: float, lift: float, rough: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SWIRL
	mat.set_shader_parameter("real_color", real)
	mat.set_shader_parameter("ragged", ragged)
	mat.set_shader_parameter("lift", lift)
	mat.set_shader_parameter("rough", rough)
	return mat


## Many copies of one mesh in one draw call.
func _multi(mesh: Mesh, mat: Material, xforms: Array) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	add_child(mi)


func _add(n: Node3D, parent: Node3D) -> void:
	if parent == null:
		add_child(n)
	else:
		parent.add_child(n)


func _mi(mesh: Mesh, pos: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	_add(mi, parent)
	return mi


func _collider(parent: Node3D, shape: Shape3D, offset := Vector3.ZERO) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = offset
	sb.add_child(cs)
	parent.add_child(sb)
	return sb


func _box(size: Vector3, pos: Vector3, mat: Material, collide := true, parent: Node3D = null) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	bm.subdivide_width = clampi(int(size.x / 1.5), 0, 12)
	bm.subdivide_height = clampi(int(size.y / 1.5), 0, 12)
	bm.subdivide_depth = clampi(int(size.z / 1.5), 0, 12)
	var mi := _mi(bm, pos, mat, parent)
	if collide:
		var sh := BoxShape3D.new()
		sh.size = size
		_collider(mi, sh)
	return mi


func _cyl(r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, collide := false, parent: Node3D = null, segs := 12) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = maxi(1, int(h / 1.0))
	var mi := _mi(cm, pos, mat, parent)
	if collide:
		var sh := CylinderShape3D.new()
		sh.radius = maxf(r_top, r_bot)
		sh.height = h
		_collider(mi, sh)
	return mi


func _sphere(r: float, h: float, pos: Vector3, mat: Material, parent: Node3D = null, hemi := false) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = h
	sm.is_hemisphere = hemi
	sm.radial_segments = 16
	sm.rings = 8
	return _mi(sm, pos, mat, parent)


func _paint_mat() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.from_hsv(rng.randf(), 0.75, 0.8)
	mat.metallic = 0.6
	mat.roughness = 0.4
	return mat


func _shroom_model(pos: Vector3, scl: float, parent: Node3D = null) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.scale = Vector3.ONE * scl
	root.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2))
	_add(root, parent)
	_cyl(0.06, 0.09, 0.5, Vector3(0, 0.25, 0), m["stem"], false, root, 8)
	# real brown/tan caps sober; they light up neon when you're high
	var real := Color.from_hsv(rng.randf_range(0.05, 0.1), rng.randf_range(0.3, 0.6), rng.randf_range(0.3, 0.6))
	var hues := [0.85, 0.5, 0.3, 0.08, 0.75]
	var neon := Color.from_hsv(hues[rng.randi() % hues.size()], 0.8, 1.0)
	_sphere(0.28, 0.28, Vector3(0, 0.48, 0), G.neon_mat(real, neon, 0.05, 0.0, 1.0, 0.4, 0.7), root, true)
	return root


func _splat(pos: Vector3) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.from_hsv(rng.randf(), 0.7, 0.7)
	mat.roughness = 0.25
	var b := _box(Vector3(rng.randf_range(0.4, 1.6), 0.01, rng.randf_range(0.4, 1.6)), pos + Vector3(0, 0.006, 0), mat, false)
	b.rotation.y = rng.randf() * TAU


func _wall_hug(margin := 0.7) -> Vector3:
	var along := rng.randf_range(-S * 0.42, S * 0.42)
	var e := S * 0.5 - margin
	match rng.randi() % 4:
		0:
			return Vector3(e, 0, along)
		1:
			return Vector3(-e, 0, along)
		2:
			return Vector3(along, 0, e)
		_:
			return Vector3(along, 0, -e)


# ---------------------------------------------------------------- geometry

func _build_geometry() -> void:
	for c in rooms.keys():
		var cp := cell_pos(c)
		_box(Vector3(S, T, S), cp + Vector3(0, -T * 0.5, 0), m["floor"])
		_box(Vector3(S, T, S), cp + Vector3(0, H + T * 0.5, 0), m["ceil"])
		for d in DIRS:
			var n: Vector2i = c + d
			if (d.x < 0 or d.y < 0) and rooms.has(n):
				continue
			_edge(c, d)
		_room_light(c)


func _wall(center: Vector3, length: float, along_x: bool, h: float, y0 := 0.0) -> void:
	var size := Vector3(length, h, T) if along_x else Vector3(T, h, length)
	_box(size, center + Vector3(0, y0 + h * 0.5, 0), m["wall"])


func _edge(c: Vector2i, d: Vector2i) -> void:
	var n: Vector2i = c + d
	var center := cell_pos(c) + Vector3(d.x, 0, d.y) * S * 0.5
	var open: bool = adj[c].has(n)
	var along_x := d.y != 0
	if not open:
		_wall(center, S + T, along_x, H)
		return
	var seg := (S - DOOR) * 0.5
	var off := DOOR * 0.5 + seg * 0.5 + T * 0.25
	for s in [-1.0, 1.0]:
		var p := center + (Vector3(off * s, 0, 0) if along_x else Vector3(0, 0, off * s))
		_wall(p, seg + T * 0.5, along_x, H)
	var door_h := 3.2
	_wall(center, DOOR, along_x, H - door_h, door_h)
	# neon door frame
	for s in [-1.0, 1.0]:
		var pp := center + (Vector3(DOOR * 0.5 * s, 0, 0) if along_x else Vector3(0, 0, DOOR * 0.5 * s))
		_box(Vector3(0.12, door_h, T + 0.08), pp + Vector3(0, door_h * 0.5, 0), m["door"], false).rotation.y = 0.0 if along_x else PI * 0.5
	var top := _box(Vector3(DOOR + 0.12, 0.12, T + 0.08), center + Vector3(0, door_h, 0), m["door"], false)
	top.rotation.y = 0.0 if along_x else PI * 0.5


func _room_light(c: Vector2i) -> void:
	var cp := cell_pos(c)
	var l := OmniLight3D.new()
	var glow := []
	l.light_color = m["light"]
	match theme:
		"basement":
			l.light_energy = 1.7
			l.omni_range = 13.0
			l.position = cp + Vector3(rng.randf_range(-3, 3), H - 0.9, rng.randf_range(-3, 3))
			l.shadow_enabled = true
			glow = [_sphere(0.1, 0.2, l.position, G.emat(Color(1.0, 0.8, 0.5), 6.0))]
			_cyl(0.01, 0.01, 0.85, l.position + Vector3(0, 0.45, 0), m["metal"])
			if rng.randf() < 0.35:
				flicker_lights.append(l)
		"laundry":
			l.light_energy = 2.8
			l.omni_range = 14.0
			l.position = cp + Vector3(0, H - 0.45, -3.4)
			l.shadow_enabled = true
			glow = _tube(l.position)
			if rng.randf() < 0.25:
				flicker_lights.append(l)
			# second tube: no shadows, to keep it cheap
			var l2 := OmniLight3D.new()
			l2.light_color = m["light"]
			l2.light_energy = 1.9
			l2.omni_range = 11.0
			l2.position = cp + Vector3(0, H - 0.45, 3.4)
			l2.set_meta("base", l2.light_energy)
			add_child(l2)
			_add_lamp(c, l2, _tube(l2.position))
		"theater":
			l.light_energy = 2.2
			l.omni_range = 15.0
			l.position = cp + Vector3(rng.randf_range(-3, 3), H - 1.5, rng.randf_range(-3, 3))
			l.light_color = Color.from_hsv(rng.randf_range(0.02, 0.1), 0.45, 1.0)
			l.light_energy = 1.4
			l.shadow_enabled = true
			glow = [_sphere(0.14, 0.28, l.position, G.emat(Color(1.0, 0.78, 0.5), 3.0))]
			_cyl(0.012, 0.012, H - l.position.y, Vector3(l.position.x, (H + l.position.y) * 0.5, l.position.z), m["metal"])
	l.set_meta("base", l.light_energy)
	add_child(l)
	_add_lamp(c, l, glow)


# ---------------------------------------------------------------- decoration

func _decor_basement(c: Vector2i) -> void:
	var cp := cell_pos(c)
	var along_x := rng.randf() < 0.5
	for i in rng.randi_range(1, 3):
		var off := rng.randf_range(-S * 0.42, S * 0.42)
		var r := rng.randf_range(0.08, 0.2)
		var y := H - 0.25 - rng.randf_range(0.0, 0.7)
		var p := _cyl(r, r, S, Vector3.ZERO, m["pipe"])
		if along_x:
			p.rotation.z = PI * 0.5
			p.position = cp + Vector3(0, y, off)
		else:
			p.rotation.x = PI * 0.5
			p.position = cp + Vector3(off, y, 0)
	if rng.randf() < 0.6:
		var sx := 1.0 if rng.randf() < 0.5 else -1.0
		var sz := 1.0 if rng.randf() < 0.5 else -1.0
		_cyl(0.18, 0.18, H, cp + Vector3(sx * (S * 0.5 - 0.7), H * 0.5, sz * (S * 0.5 - 0.7)), m["pipe"], true)
	for i in rng.randi_range(1, 4):
		var sz2 := rng.randf_range(0.9, 1.5)
		var spot = _spot(c, sz2 * 0.75)
		if spot == null:
			continue
		var cr := _box(Vector3(sz2, sz2, sz2), spot + Vector3(0, sz2 * 0.5, 0), m["crate"])
		cr.rotation.y = rng.randf() * TAU
		if rng.randf() < 0.35:
			var s2 := sz2 * 0.6
			var cr2 := _box(Vector3(s2, s2, s2), spot + Vector3(0, sz2 + s2 * 0.5, 0), m["crate"])
			cr2.rotation.y = rng.randf() * TAU
	if rng.randf() < 0.55:
		_workbench(c)
	if rng.randf() < 0.4:
		var spot2 = _spot(c, 0.8)
		if spot2 != null:
			_cyl(0.5, 0.5, 2.0, spot2 + Vector3(0, 1.0, 0), m["metal"], true)
			_box(Vector3(0.12, 0.08, 0.02), spot2 + Vector3(0, 0.3, 0.51), G.emat(Color(0.2, 0.5, 1.0), 4.0), false)
	for i in rng.randi_range(2, 5):
		var base := cp + _wall_hug()
		for k in rng.randi_range(3, 7):
			_shroom_model(base + Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5)), rng.randf_range(0.5, 1.4))
	for i in rng.randi_range(2, 5):
		_splat(cp + Vector3(rng.randf_range(-7, 7), 0, rng.randf_range(-7, 7)))


## Ceiling fixture with two fluorescent tubes. Returns the tubes.
func _tube(p: Vector3) -> Array:
	var top := Vector3(p.x, H - 0.06, p.z)
	_box(Vector3(2.0, 0.12, 0.42), top, m["metal"], false)
	var out := []
	for dz in [-0.1, 0.1]:
		var tb := _cyl(0.025, 0.025, 1.85, top + Vector3(0, -0.1, dz), G.emat(Color(0.88, 1.0, 0.9), 2.5), false, null, 8)
		tb.rotation.z = PI * 0.5
		tb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.append(tb)
	return out


const WASH_W := 0.92

func _decor_laundry(c: Vector2i) -> void:
	var cp := cell_pos(c)
	var parts := {"body": [], "ring": [], "glass": [], "panel": []}
	for d in DIRS:
		if adj[c].has(c + d):
			for side in [-1.0, 1.0]:   # either side of the doorway
				if rng.randf() < 0.5:
					_washers(cp, d, side * 4.5, 3, parts)
		elif rng.randf() < 0.2:
			_lost_sign(cp, d)
		else:
			_washers(cp, d, 0.0, 13, parts)
	var body := BoxMesh.new()
	body.size = Vector3(0.9, 0.96, 0.78)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.25
	ring.outer_radius = 0.33
	ring.rings = 20
	ring.ring_segments = 6
	var glass := QuadMesh.new()
	glass.size = Vector2(0.56, 0.56)
	var panel := BoxMesh.new()
	panel.size = Vector3(0.5, 0.09, 0.03)
	_multi(body, m["washer"], parts["body"])
	_multi(ring, m["chrome"], parts["ring"])
	_multi(glass, m["glass"], parts["glass"])
	_multi(panel, m["panel"], parts["panel"])
	if rng.randf() < 0.7:
		_folding_table(c)
	for i in rng.randi_range(1, 3):
		var spot = _spot(c, 0.8)
		if spot != null:
			_clothes(spot, rng.randf_range(0.8, 1.2), null)
			_collider(self, _shape_box(Vector3(1.0, 0.5, 1.0)), spot + Vector3(0, 0.25, 0))   # solid, so bullets can't hide inside
	for i in rng.randi_range(1, 2):
		var pm := PlaneMesh.new()
		var sz := rng.randf_range(2.0, 4.5)
		pm.size = Vector2(sz, sz * rng.randf_range(0.6, 1.0))
		pm.subdivide_width = 4
		pm.subdivide_depth = 4
		var pud := _mi(pm, cp + Vector3(rng.randf_range(-4.5, 4.5), 0.012 + 0.004 * i, rng.randf_range(-4.5, 4.5)), m["suds"])
		pud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in rng.randi_range(0, 2):
		_shroom_model(cp + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6)), rng.randf_range(0.5, 1.0))


## A run of n washers against the wall on side d, centered `off` meters along it.
func _washers(cp: Vector3, d: Vector2i, off: float, n: int, parts: Dictionary) -> void:
	var out := Vector3(d.x, 0, d.y)
	var along := Vector3(d.y, 0, -d.x)
	var b := Basis(Vector3.UP, atan2(-out.x, -out.z))   # local +Z looks into the room
	var wall := cp + out * (S * 0.5 - T * 0.5 - 0.41) + along * off
	var upper := n if rng.randf() < 0.45 else rng.randi_range(0, n)
	for row in 2:
		var cnt := n if row == 0 else upper
		if cnt == 0:
			continue
		for i in cnt:
			var p := wall + along * (i - (n - 1) * 0.5) * WASH_W + Vector3(0, row * 0.98, 0)
			parts["body"].append(Transform3D(b, p + Vector3(0, 0.48, 0)))
			parts["ring"].append(Transform3D(b * Basis(Vector3.RIGHT, PI * 0.5), p + b * Vector3(0, 0.42, 0.4)))
			parts["glass"].append(Transform3D(b, p + b * Vector3(0, 0.42, 0.425)))
			parts["panel"].append(Transform3D(b, p + b * Vector3(-0.12, 0.86, 0.395)))
		var holder := Node3D.new()
		holder.position = wall + along * ((cnt - 1) - (n - 1)) * 0.5 * WASH_W + Vector3(0, row * 0.98 + 0.49, 0)
		holder.basis = b
		add_child(holder)
		_collider(holder, _shape_box(Vector3(cnt * WASH_W, 0.98, 0.8)))


func _lost_sign(cp: Vector3, d: Vector2i) -> void:
	var out := Vector3(d.x, 0, d.y)
	var root := Node3D.new()
	root.position = cp + out * (S * 0.5 - T * 0.5 - 0.03) + Vector3(0, 2.2, 0)
	root.rotation.y = atan2(-out.x, -out.z)
	add_child(root)
	_box(Vector3(1.7, 0.8, 0.04), Vector3.ZERO, G.neon_mat(Color(0.6, 0.57, 0.46), Color(1.0, 0.5, 0.2), 0.4, 0.0, 0.0, 0.5), false, root)
	var label := Label3D.new()
	label.text = "LOST"
	label.font_size = 128
	label.pixel_size = 0.0042
	label.outline_size = 0
	label.modulate = Color(0.5, 0.06, 0.05)
	label.shaded = true
	label.position = Vector3(0, 0, 0.035)
	root.add_child(label)


func _folding_table(c: Vector2i) -> void:
	var spot = _spot(c, 1.6)
	if spot == null:
		return
	var root := Node3D.new()
	root.position = spot
	root.rotation.y = rng.randi_range(0, 1) * PI * 0.5
	add_child(root)
	_box(Vector3(2.6, 0.08, 1.2), Vector3(0, 0.9, 0), m["washer"], false, root)
	for lx in [-1.2, 1.2]:
		for lz in [-0.5, 0.5]:
			_box(Vector3(0.07, 0.86, 0.07), Vector3(lx, 0.43, lz), m["metal"], false, root)
	_collider(root, _shape_box(Vector3(2.6, 0.94, 1.2)), Vector3(0, 0.47, 0))
	_clothes(Vector3(-0.6, 0.93, 0), 0.6, root)
	if rng.randf() < 0.6:
		_clothes(Vector3(0.7, 0.93, 0.1), 0.45, root)


## A heap of somebody's laundry.
func _clothes(pos: Vector3, scl: float, parent: Node3D) -> void:
	var real := [Color(0.42, 0.38, 0.3), Color(0.35, 0.1, 0.09), Color(0.13, 0.19, 0.3), Color(0.5, 0.48, 0.43), Color(0.2, 0.22, 0.17)]
	var neon := [Color(1.0, 0.8, 0.1), Color(1.0, 0.15, 0.5), Color(0.2, 0.6, 1.0), Color(0.7, 0.3, 1.0), Color(0.2, 1.0, 0.6)]
	var root := Node3D.new()
	root.position = pos
	root.scale = Vector3.ONE * scl
	_add(root, parent)
	for i in 8:
		var k := rng.randi() % real.size()
		var a := i * 2.4
		var r := 0.12 * sqrt(float(i)) if i > 0 else 0.0
		var lump := _sphere(0.34, 0.68, Vector3(cos(a) * r, 0.22 - r * 0.45 + rng.randf_range(0.0, 0.06), sin(a) * r) * Vector3(1.4, 1.0, 1.4), G.neon_mat(real[k], neon[k], 0.15, 0.0, 1.0, 0.6, 1.0), root)
		lump.scale = Vector3(rng.randf_range(0.8, 1.2), rng.randf_range(0.35, 0.6), rng.randf_range(0.6, 0.9))
		lump.rotation = Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4))


func _workbench(c: Vector2i) -> void:
	var spot = _spot(c, 1.6)
	if spot == null:
		return
	var root := Node3D.new()
	root.position = spot
	root.rotation.y = rng.randi_range(0, 3) * PI * 0.5
	add_child(root)
	_box(Vector3(2.4, 0.1, 1.0), Vector3(0, 0.95, 0), m["wood"], false, root)
	for lx in [-1.1, 1.1]:
		for lz in [-0.42, 0.42]:
			_box(Vector3(0.08, 0.9, 0.08), Vector3(lx, 0.45, lz), m["wood"], false, root)
	_collider(root, _shape_box(Vector3(2.4, 1.0, 1.0)), Vector3(0, 0.5, 0))
	for i in rng.randi_range(2, 5):
		var cn := _cyl(0.06, 0.06, 0.24, Vector3(rng.randf_range(-1.0, 1.0), 1.12, rng.randf_range(-0.35, 0.35)), _paint_mat(), false, root, 10)
		if rng.randf() < 0.3:
			cn.rotation.z = PI * 0.5
			cn.position.y = 1.06
	for i in rng.randi_range(2, 6):
		_shroom_model(Vector3(rng.randf_range(-1.0, 1.0), 1.0, rng.randf_range(-0.35, 0.35)), rng.randf_range(0.3, 0.6), root)
	var brass := G.emat(Color(0.9, 0.65, 0.25), 0.4)
	for i in rng.randi_range(3, 8):
		var b := _cyl(0.012, 0.012, 0.07, Vector3(rng.randf_range(-1.0, 1.0), 1.015, rng.randf_range(-0.4, 0.4)), brass, false, root, 6)
		b.rotation = Vector3(0, rng.randf() * TAU, PI * 0.5)


func _shape_box(size: Vector3) -> BoxShape3D:
	var sh := BoxShape3D.new()
	sh.size = size
	return sh


func _decor_theater(c: Vector2i) -> void:
	var cp := cell_pos(c)
	var north: Vector2i = c + Vector2i(0, -1)
	var has_screen: bool = not adj[c].has(north)
	if has_screen:
		var q := QuadMesh.new()
		q.size = Vector2(10.0, 4.6)
		var sm := ShaderMaterial.new()
		sm.shader = SCREEN
		_mi(q, cp + Vector3(0, 3.9, -S * 0.5 + T * 0.5 + 0.06), sm)
		for sx in [-1.0, 1.0]:
			_box(Vector3(1.3, H, 0.6), cp + Vector3(sx * 5.9, H * 0.5, -S * 0.5 + 0.6), m["wall"], true)
		var sl := OmniLight3D.new()
		sl.light_color = Color(1.0, 0.2, 0.8)
		sl.light_energy = 2.5
		sl.omni_range = 12.0
		sl.position = cp + Vector3(0, 3.5, -S * 0.5 + 2.5)
		add_child(sl)
		# projector beam
		var beam := CylinderMesh.new()
		beam.top_radius = 0.15
		beam.bottom_radius = 2.6
		beam.height = S - 1.0
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		bm.albedo_color = Color(0.5, 0.3, 0.6, 0.06)
		bm.cull_mode = BaseMaterial3D.CULL_DISABLED
		var bmi := _mi(beam, cp + Vector3(0, 4.6, 0), bm)
		bmi.rotation.x = -PI * 0.5 - 0.06
	for z in [-4.5, -2.5, 2.5, 4.5]:
		for side in [-1.0, 1.0]:
			var row := Node3D.new()
			row.position = cp + Vector3(side * 4.6, 0, z)
			add_child(row)
			_collider(row, _shape_box(Vector3(3.8, 1.15, 0.8)), Vector3(0, 0.57, 0))
			var x := -1.6
			while x <= 1.65:
				var mat: Material = m["seat_trip"] if rng.randf() < 0.15 else m["seat"]
				_box(Vector3(0.75, 0.45, 0.7), Vector3(x, 0.25, 0), mat, false, row)
				_box(Vector3(0.75, 0.85, 0.14), Vector3(x, 0.8, 0.3), mat, false, row)
				if rng.randf() < 0.12:
					_shroom_model(Vector3(x, 0.48, 0), rng.randf_range(0.6, 1.1), row)
				x += 0.8
	var pop := StandardMaterial3D.new()
	pop.albedo_color = Color(0.95, 0.85, 0.5)
	var bucket := G.neon_mat(Color(0.8, 0.1, 0.1), Color(1, 1, 1), 0.1, 0.0, 1.0, 0.1)
	for i in rng.randi_range(2, 5):
		var p := cp + Vector3(rng.randf_range(-7, 7), 0, rng.randf_range(-7, 7))
		var bk := _cyl(0.16, 0.11, 0.3, p + Vector3(0, 0.15, 0), bucket, false, null, 10)
		if rng.randf() < 0.5:
			bk.rotation.z = PI * 0.5
			bk.position.y = 0.15
		for k in 8:
			_box(Vector3(0.06, 0.05, 0.06), p + Vector3(rng.randf_range(-0.5, 0.5), 0.025, rng.randf_range(-0.5, 0.5)), pop, false)
	for i in rng.randi_range(1, 3):
		_splat(cp + Vector3(rng.randf_range(-7, 7), 0, rng.randf_range(-7, 7)))


func _intrusion(c: Vector2i) -> void:
	## Stuff that doesn't belong here. The house is leaking into itself.
	var spot = _spot(c, 1.0)
	if spot == null:
		return
	match rng.randi() % 3:
		0:
			var row := Node3D.new()
			row.position = spot
			row.rotation.y = rng.randf() * TAU
			add_child(row)
			_collider(row, _shape_box(Vector3(0.8, 1.15, 0.8)), Vector3(0, 0.57, 0))
			_box(Vector3(0.75, 0.45, 0.7), Vector3(0, 0.25, 0), m["seat_trip"], false, row)
			_box(Vector3(0.75, 0.85, 0.14), Vector3(0, 0.8, 0.3), m["seat_trip"], false, row)
			_shroom_model(Vector3(0, 0.48, 0), 1.2, row)
		1:
			var tv := Node3D.new()
			tv.position = spot
			tv.rotation.y = rng.randf() * TAU
			add_child(tv)
			_box(Vector3(0.9, 0.75, 0.75), Vector3(0, 0.38, 0), m["metal"], true, tv)
			var q := QuadMesh.new()
			q.size = Vector2(0.7, 0.55)
			var sm := ShaderMaterial.new()
			sm.shader = SCREEN
			_mi(q, Vector3(0, 0.4, -0.38), sm, tv).rotation.y = PI
		_:
			var p := _cyl(0.25, 0.25, 3.0, spot + Vector3(0, 1.5, 0), m["pipe"], true)
			p.rotation.z = rng.randf_range(-0.3, 0.3)


## A plain door standing in the middle of the room, going nowhere. Or down.
func _make_exit_door() -> void:
	var cp := cell_pos(exit_cell)
	exit_pos = cp
	var root := Node3D.new()
	root.position = cp
	root.rotation.y = rng.randi_range(0, 3) * PI * 0.5
	add_child(root)
	var frame: Material = m["door"]
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.14, 2.3, 0.18), Vector3(sx * 0.62, 1.15, 0), frame, true, root)
	_box(Vector3(1.38, 0.14, 0.18), Vector3(0, 2.37, 0), frame, false, root)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.0, 0.0, 0.0)
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.cull_mode = BaseMaterial3D.CULL_DISABLED
	var q := QuadMesh.new()
	q.size = Vector2(1.1, 2.3)
	_mi(q, Vector3(0, 1.15, 0), dark, root)
	# the door itself, swung open
	var hinge := Node3D.new()
	hinge.position = Vector3(-0.55, 0, 0.05)
	hinge.rotation.y = -1.9
	root.add_child(hinge)
	_box(Vector3(1.08, 2.25, 0.05), Vector3(0.54, 1.13, 0), m["wood"] if theme in ["basement", "cellar"] else m["metal"], false, hinge)
	var label := Label3D.new()
	label.font_size = 96
	label.pixel_size = 0.004
	label.outline_size = 0
	label.double_sided = true
	if theme in ["basement", "cellar"]:
		label.text = "DOWN"
		label.modulate = Color(0.75, 0.08, 0.05)
		label.shaded = true
		label.position = Vector3(0, 2.75, 0.1)
		label.rotation.z = 0.08
		var bulb := OmniLight3D.new()
		bulb.light_color = Color(1.0, 0.75, 0.5)
		bulb.light_energy = 1.6
		bulb.omni_range = 6.0
		bulb.position = Vector3(0, 3.3, 0.6)
		root.add_child(bulb)
		_sphere(0.08, 0.16, bulb.position, G.emat(Color(1.0, 0.8, 0.5), 6.0), root)
	else:
		label.text = "EXIT"
		label.modulate = Color(3.0, 0.2, 0.15)
		label.shaded = false
		label.position = Vector3(0, 2.7, 0.1)
		var red := OmniLight3D.new()
		red.light_color = Color(1.0, 0.15, 0.1)
		red.light_energy = 1.2
		red.omni_range = 5.0
		red.position = Vector3(0, 2.7, 0.6)
		root.add_child(red)
	root.add_child(label)


# ---------------------------------------------------------------- contents

func _pick_kind() -> int:
	var r := rng.randf()
	var rats := 0.67 if theme == "basement" else 0.6
	return Enemy.Kind.RAT if r < rats else Enemy.Kind.SHROOM


const MOTH_CHANCE := {"basement": 0.15, "laundry": 0.45, "theater": 0.25}

func _spawn_contents() -> void:
	for c in rooms.keys():
		if c == start_cell:
			continue
		var d: int = dist_from_start.get(c, 1)
		var count := mini(1 + int(floor_num * 0.4) + rng.randi_range(0, 1), 4)
		if d <= 1:
			count = maxi(1, count - 1)
		for i in count:
			var spot = _spot(c, 0.6, 2.0, false)
			if spot == null:
				continue
			var kind := _pick_kind()
			if i == 0 and rng.randf() < MOTH_CHANCE[theme]:
				kind = Enemy.Kind.MOTH   # never more than one to a room
			G.main.spawn_enemy(kind, spot)
		var kinds := {"paint": 0.35, "shroom": 0.3, "ammo": 0.015}   # ammo basically never: go get your bullets back
		for k in kinds.keys():
			if rng.randf() < kinds[k]:
				var ps = _spot(c, 0.5, 2.0, false)
				if ps != null:
					G.main.spawn_pickup(k, ps)
