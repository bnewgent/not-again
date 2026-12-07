extends Node3D
class_name Level
## Builds a floor from its plan (layout.gd) and dresses it per theme. The cellar is the boss arena.
const BEAR_TRAP := preload("res://scripts/bear_trap.gd")

const S := 16.0      # boss arena is 3 x 3 of these
const T := 0.5       # wall thickness
const LAYOUT := preload("res://scripts/layout.gd")
const SCREEN := preload("res://shaders/screen.gdshader")
const SWIRL := preload("res://shaders/swirl.gdshader")
const FUNGUS := preload("res://shaders/fungus.gdshader")
const BOSS := preload("res://scripts/boss.gd")

var theme := "basement"
var H := 15.0        # boss arena height
var floor_num := 1
var plan
var parts: Array = []     # one node per area, so the ones you can't see can be hidden
var here: Node3D = self   # what new pieces get added to
var shown := -99
var exit_pos := Vector3.ZERO
var rng := RandomNumberGenerator.new()
var m := {}
var blocked := {}      # area -> floor already taken
var flicker_lights: Array = []
var high_lights: Array = []   # [light, energy], only shine when you're high
var fire_lights: Array = []   # campfires and lanterns, a soft flicker
var signs: Array = []
var open := {}         # every tile you can walk to
var sealed := {}       # and the odd one you can't
var t := 0.0


func build(p_floor: int, p_theme: String, seed_v: int) -> void:
	floor_num = p_floor
	theme = p_theme
	rng.seed = seed_v
	_make_mats()
	if theme == "cellar":
		_build_cellar()
		return
	plan = LAYOUT.new()
	if not plan.generate(rng, theme, floor_num):
		push_error("no floor plan for seed %d" % seed_v)
	_reserve(0, Rect2(-2.0, -6.8, 4.0, 11.8))   # you and the rat
	if theme == "woods":
		_moon()
	_build_geometry()
	var last: int = plan.areas.size() - 1
	var door := area_center(last)
	_reserve(last, _rect_at(door, 1.4))
	for i in plan.areas.size():
		here = parts[i]
		match theme:
			"basement":
				_decor_basement(i)
			"laundry":
				_decor_laundry(i)
			"theater":
				_decor_theater(i)
			"woods":
				_decor_woods(i)
		if i > 0 and not plan.is_link(i) and floor_num > 1 and rng.randf() < 0.25:
			_intrusion(i)
	var d: Vector2i = plan.areas[last]["in"]
	_make_exit_door(door, atan2(-d.x, -d.y))   # facing you as you come in
	_find_open()
	_spawn_contents()


## Only draw the areas you could see into from the one you're in.
func _hide_far() -> void:
	var now := area_of(G.player.global_position)
	if now < 0:
		return
	if now != shown:
		shown = now
		for i in parts.size():
			parts[i].visible = plan.visible_from[now].has(i)
	for e in G.main.enemies:
		var a := area_of(e.global_position)
		e.visible = a < 0 or plan.visible_from[now].has(a)


func _process(delta: float) -> void:
	t += delta
	if not parts.is_empty():
		_hide_far()
	var hi := clampf(G.fumes + G.trip * 0.7, 0.0, 1.0)
	for h in high_lights:
		h[0].light_energy = h[1] * hi
	for l in flicker_lights:
		var light: OmniLight3D = l
		var base: float = light.get_meta("base")
		light.light_energy = base * (0.15 if rng.randf() < 0.04 else 1.0)
	for k in fire_lights.size():
		var fl: OmniLight3D = fire_lights[k]
		fl.light_energy = fl.get_meta("base") * (0.8 + 0.12 * sin(t * 11.0 + k) + 0.08 * sin(t * 23.7 + k * 2.0))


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
	exit_pos = Vector3(9999, 0, 9999)   # no way out until it's dead
	var mid := Vector3(0, 0, -S)
	for x in [-S, 0.0, S]:
		for z in [0.0, -S, -S * 2.0]:
			_box(Vector3(S, T, S), Vector3(x, -T * 0.5, z), m["floor"])
			_box(Vector3(S, T, S), Vector3(x, H + T * 0.5, z), m["ceil"])
	for d in LAYOUT.DIRS:
		for k in [-S, 0.0, S]:
			var size := Vector3(T, H, S + T) if d.x != 0 else Vector3(S + T, H, T)
			_box(size, mid + Vector3(d.x, 0, d.y) * S * 1.5 + Vector3(absi(d.y), 0, absi(d.x)) * k + Vector3(0, H * 0.5, 0), m["wall"])
	# rough rock over the flat walls
	for d in LAYOUT.DIRS:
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
	boss.position = mid + Vector3(0, 0, 8)   # right by the way in. it's on you as soon as you land
	boss.rotation.y = PI
	G.main.world.add_child(boss)


func _giant(p: Vector3, s: float, neon: Color) -> void:
	var hgt := 7.0 * s
	var root := Node3D.new()
	root.position = p
	root.rotation.y = rng.randf() * TAU
	here.add_child(root)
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
	var at := Vector3.ZERO
	for q in [Vector3.ZERO, Vector3(0, 0, -S * 2.0), Vector3(0, 0, -S)]:
		var d: float = q.distance_to(G.player.global_position)
		if d < best and q.distance_to(away_from) > 8.5:
			best = d
			at = q
	_make_exit_door(at, rng.randi_range(0, 3) * PI * 0.5)
	G.play("portal", at, -4.0, 0.6)


# ---------------------------------------------------------------- layout

## Which piece of the floor a point is in. Pieces are numbered in walking order, the start room is 0.
func area_of(p: Vector3) -> int:
	if theme == "cellar":
		return 0 if p.z > -S * 0.5 and absf(p.x) < S * 0.5 else 1
	return plan.area_at(p)


func area_center(i: int) -> Vector3:
	if theme == "cellar":
		return Vector3.ZERO
	var r: Rect2i = plan.areas[i]["main"]
	return Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)


func start_pos() -> Vector3:
	return Vector3(0, 0.1, 3.0)


## Where an enemy at `from` should walk to reach `to`.
func next_waypoint(from: Vector3, to: Vector3) -> Vector3:
	return to if theme == "cellar" else plan.step_toward(from, to)


func _rect_at(p: Vector3, radius: float) -> Rect2:
	return Rect2(p.x - radius, p.z - radius, radius * 2.0, radius * 2.0)


## Room here for something this size? Furniture has to stay off the route.
func _fits(i: int, p: Vector3, radius: float, on_route := false) -> bool:
	var r := _rect_at(p, radius)
	for x in range(floori(r.position.x), ceili(r.end.x)):
		for y in range(floori(r.position.y), ceili(r.end.y)):
			var c := Vector2i(x, y)
			if plan.tile.get(c, -1) != i or plan.isl.has(c) or sealed.has(c) or (not on_route and plan.lane.has(c)):
				return false
	for b in blocked.get(i, []):
		if (b as Rect2).intersects(r):
			return false
	return true


func _reserve(i: int, r: Rect2) -> void:
	if not blocked.has(i):
		blocked[i] = []
	blocked[i].append(r)


## Random free spot in area i. Returns Vector3 or null.
func _spot(i: int, radius: float, on_route := false, within = null):
	for k in 40:
		var p := _any(i, within)
		if _fits(i, p, radius, on_route) and (radius < 0.5 or _keeps_open(p, radius)):
			_reserve(i, _rect_at(p, radius))
			return p
	return null


## Would something this big here leave the floor around it in one piece? Props must not wall off a corner.
func _keeps_open(p: Vector3, radius: float) -> bool:
	var r := _rect_at(p, radius)
	var x0 := floori(r.position.x) - 1
	var y0 := floori(r.position.y) - 1
	var x1 := ceili(r.end.x)
	var y1 := ceili(r.end.y)
	var ring := {}
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			if (x == x0 or x == x1 or y == y0 or y == y1) and plan.walkable(Vector2i(x, y)):
				ring[Vector2i(x, y)] = true
	return ring.is_empty() or _flood(ring.keys()[0], func(c): return ring.has(c)).size() == ring.size()


func _flood(from: Vector2i, ok: Callable) -> Dictionary:
	var seen := {from: true}
	var todo: Array[Vector2i] = [from]
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not seen.has(c + d) and ok.call(c + d):
				seen[c + d] = true
				todo.append(c + d)
	return seen


## Everywhere you can walk to. Anything the furniture still cut off is closed for good.
func _find_open() -> void:
	open = _flood(plan.path[0], func(c): return plan.walkable(c))
	for c in plan.tile:
		if plan.walkable(c) and not open.has(c):
			sealed[c] = true
	for c in sealed:
		plan.nav.set_point_solid(c, true)


## Where a bullet lying at p should be instead, if you could never get near it. Returns p when it's fine.
func reachable_spot(p: Vector3) -> Vector3:
	if plan == null:
		return p
	var best := p
	var bd := INF
	for c in open:
		var d := Vector2(c.x + 0.5 - p.x, c.y + 0.5 - p.z).length_squared()
		if d < bd:
			bd = d
			best = plan.pos(c)
	return p if bd < 4.0 else best


## Enemies walk around this.
func _solid(p: Vector3, half: Vector2) -> void:
	for x in range(floori(p.x - half.x + 0.02), ceili(p.x + half.x - 0.02)):
		for y in range(floori(p.z - half.y + 0.02), ceili(p.z + half.y - 0.02)):
			if plan.tile.has(Vector2i(x, y)):
				plan.nav.set_point_solid(Vector2i(x, y), true)


## Any open point in area i, side rooms included.
func _any(i: int, within = null) -> Vector3:
	var rs: Array = plan.areas[i]["rects"] + plan.areas[i]["alcoves"]
	var total := 0
	for q in rs:
		total += q.get_area()
	for k in 30:
		var r: Rect2i = rs[0]
		if within != null:
			r = within
		else:
			var pick := rng.randi() % total
			for q in rs:
				pick -= q.get_area()
				if pick < 0:
					r = q
					break
		var p := Vector3(rng.randf_range(r.position.x, r.end.x), 0, rng.randf_range(r.position.y, r.end.y))
		if plan.tile.get(plan.at(p), -1) == i and not plan.isl.has(plan.at(p)):
			return p
	return area_center(i)


func _walls_of(i: int, min_len := 0.0) -> Array:
	return plan.walls.filter(func(w): return w["area"] == i and w["len"] >= min_len)


## A point beside a random wall of area i.
func _wall_hug(i: int, margin := 0.5) -> Vector3:
	var ws := _walls_of(i, 1.0)
	var w: Dictionary = ws[rng.randi() % ws.size()]
	return w["mid"] + w["n"] * margin + w["along"] * rng.randf_range(-0.5, 0.5) * (w["len"] - 0.8)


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
			m["floor"] = G.neon_mat(Color(0.42, 0.4, 0.33), cyan, 1.6, 0.0, 1.0, 0.7, 0.45)
			m["floor"].set_shader_parameter("check", 0.8)
			m["floor"].set_shader_parameter("check_color", Color(0.05, 0.1, 0.1))
			m["wall"] = G.neon_mat(Color(0.09, 0.19, 0.19), cyan, 1.6, 0.0, 1.0, 0.6, 0.5)
			m["tile"] = G.neon_mat(Color(0.5, 0.47, 0.38), Color(1.0, 0.5, 0.2), 4.0, 0.0, 1.0, 0.8, 0.4)
			m["trim"] = G.neon_mat(Color(0.05, 0.06, 0.06), Color(1.0, 0.2, 0.6), 0.5, 0.0, 1.0, 0.3, 0.5)
			m["ceil"] = G.neon_mat(Color(0.13, 0.14, 0.13), cyan, 1.6, 0.0)
			m["ceil"].set_shader_parameter("check", 0.8)
			m["ceil"].set_shader_parameter("check_color", Color(0.1, 0.11, 0.1))
			m["door"] = G.neon_mat(Color(0.3, 0.31, 0.32), Color(0.4, 0.5, 1.0), 0.3, 0.0, 1.0, 0.3, 0.5)
			m["light"] = Color(0.82, 1.0, 0.9)
			# old enamel: almond, harvest gold, avocado, steel, white gone yellow
			var enamel := [Color(0.6, 0.55, 0.44), Color(0.52, 0.36, 0.1), Color(0.28, 0.33, 0.12), Color(0.42, 0.44, 0.47), Color(0.66, 0.65, 0.58)]
			var glow := [Color(1.0, 0.6, 0.2), Color(1.0, 0.85, 0.1), Color(0.4, 1.0, 0.2), Color(0.3, 0.6, 1.0), Color(0.6, 0.35, 1.0)]
			for k in enamel.size():
				m["enamel%d" % k] = G.neon_mat(enamel[k], glow[k], 0.46, 0.0, 1.0, 0.45, 0.4)
			m["chrome"] = G.neon_mat(Color(0.55, 0.56, 0.58), Color(1.0, 0.4, 0.85), 0.06, 0.0, 1.0, 0.1, 0.22, 0.6)
			m["panel"] = G.neon_mat(Color(0.03, 0.03, 0.035), Color(0.2, 0.9, 1.0), 0.1, 0.0, 1.0, 0.1, 0.3)
			m["glass"] = _swirl_mat(Color(0.03, 0.04, 0.045), 0.0, 0.0, 0.12)
			m["glass_on"] = G.emat(Color(1.0, 0.62, 0.28), 1.6)
			m["led_r"] = G.emat(Color(1.0, 0.1, 0.05), 4.0)
			m["led_g"] = G.emat(Color(0.2, 1.0, 0.3), 4.0)
			m["plastic"] = G.neon_mat(Color(0.62, 0.28, 0.08), Color(1.0, 0.4, 0.1), 0.3, 0.0, 1.0, 0.3, 0.35)
			m["plastic2"] = G.neon_mat(Color(0.1, 0.32, 0.36), Color(0.1, 1.0, 0.9), 0.3, 0.0, 1.0, 0.3, 0.35)
			m["cork"] = G.neon_mat(Color(0.42, 0.29, 0.17), Color(1.0, 0.6, 0.2), 1.0, 0.0, 1.0, 0.6, 1.0)
			m["paper"] = G.neon_mat(Color(0.75, 0.73, 0.66), Color(1.0, 1.0, 0.5), 0.2, 0.0, 1.0, 0.3, 0.9)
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
		"woods":
			# sober: bark, brush and leaf litter under a moon. high: the mushroom grove from the boss picture
			m["floor"] = G.neon_mat(Color(0.2, 0.15, 0.1), Color(0.1, 1.0, 0.55), 1.5, 0.0, 1.0, 0.95, 1.0)
			m["floor"].set_shader_parameter("blotch", 0.0)
			m["wall"] = G.neon_mat(Color(0.05, 0.07, 0.05), Color(0.1, 0.7, 0.8), 2.5, 0.0, 1.0, 1.0, 1.0)
			m["ceil"] = m["wall"]
			m["door"] = G.neon_mat(Color(0.32, 0.2, 0.11), Color(1.0, 0.55, 0.15), 0.3, 0.0)
			m["light"] = Color(1.0, 0.7, 0.4)
			m["bark0"] = _fungus(Color(0.32, 0.27, 0.22), Color(0.45, 0.1, 1.0), 0.7, 0.0)
			m["bark1"] = _fungus(Color(0.26, 0.25, 0.22), Color(0.05, 0.75, 1.0), 0.7, 0.0)
			m["log"] = _fungus(Color(0.21, 0.16, 0.1), Color(1.0, 0.25, 0.7), 0.5, 0.0)
			for k in ["bark0", "bark1", "log"]:
				m[k].set_shader_parameter("glow", 0.55)
			m["leaf0"] = G.neon_mat(Color(0.08, 0.13, 0.05), Color(0.15, 1.0, 0.35), 0.9, 0.0, 1.0, 0.8, 1.0)
			m["leaf1"] = G.neon_mat(Color(0.06, 0.1, 0.05), Color(0.1, 0.9, 0.8), 0.9, 0.0, 1.0, 0.8, 1.0)
			m["fern"] = G.neon_mat(Color(0.12, 0.2, 0.07), Color(0.3, 1.0, 0.2), 0.4, 0.0, 1.0, 0.5, 0.9)
			m["moss"] = G.neon_mat(Color(0.13, 0.17, 0.06), Color(0.3, 1.0, 0.3), 0.5, 0.0, 1.0, 0.9, 1.0)
			m["rock"] = G.neon_mat(Color(0.22, 0.22, 0.2), Color(0.5, 0.3, 1.0), 0.6, 0.0, 1.0, 0.8, 0.9)
			for k in ["wall", "leaf0", "leaf1", "fern", "moss", "rock"]:
				m[k].set_shader_parameter("blotch", 0.0)
			m["water"] = _swirl_mat(Color(0.02, 0.035, 0.04), 0.8, 0.06, 0.04)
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
func _multi(mesh: Mesh, mat: Material, xforms: Array) -> MultiMeshInstance3D:
	if xforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	here.add_child(mi)
	return mi


func _add(n: Node3D, parent: Node3D) -> void:
	if parent == null:
		here.add_child(n)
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
	if scl < 0.9:
		for ch in root.get_children():
			ch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root


func _splat(pos: Vector3) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.from_hsv(rng.randf(), 0.7, 0.7)
	mat.roughness = 0.25
	var b := _box(Vector3(rng.randf_range(0.4, 1.6), 0.01, rng.randf_range(0.4, 1.6)), pos + Vector3(0, 0.006, 0), mat, false)
	b.rotation.y = rng.randf() * TAU


# ---------------------------------------------------------------- geometry

func _build_geometry() -> void:
	for i in plan.areas.size():
		var a: Dictionary = plan.areas[i]
		here = Node3D.new()
		add_child(here)
		parts.append(here)
		for r in a["rects"] + a["alcoves"]:
			var mid := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
			_box(Vector3(r.size.x, T, r.size.y), mid + Vector3(0, -T * 0.5, 0), m["floor"])
			if theme != "woods":   # open sky
				_box(Vector3(r.size.x, T, r.size.y), mid + Vector3(0, a["h"] + T * 0.5, 0), m["ceil"])
		_area_lights(i)
	for w in plan.walls:
		here = parts[w["area"]]
		_slab(w, 0.0, w["h"])
	for l in plan.lintels:
		here = parts[l["area"]]
		_slab(l, l["y0"], l["y1"])
	if theme != "woods":
		_door_frames()
	_signs()


func _slab(w: Dictionary, y0: float, y1: float) -> void:
	var along: Vector3 = w["along"]
	var size: Vector3 = Vector3(T, y1 - y0, T) + along * (w["len"] - T)
	_box(size, w["mid"] - w["n"] * T * 0.5 + Vector3(0, (y0 + y1) * 0.5, 0), m["wall"])


## Trim around every hall mouth, so you can read where a room starts.
func _door_frames() -> void:
	for i in range(0, plan.areas.size(), 2):
		here = parts[i]
		for k in [i - 1, i + 1]:
			if k < 0 or k >= plan.areas.size():
				continue
			var hall: Dictionary = plan.areas[k]
			var r: Rect2i = hall["rects"][0 if k > i else hall["rects"].size() - 1]
			var d: Vector2i = -hall["in"] if k > i else hall["out"]
			var mid := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
			mid += Vector3(d.x * r.size.x, 0, d.y * r.size.y) * 0.5
			var along := Vector3(absi(d.y), 0, absi(d.x))
			var w := float(r.size.x if d.y != 0 else r.size.y)
			var h: float = minf(hall["h"], plan.areas[i]["h"])
			for s in [-1.0, 1.0]:
				_box(Vector3(0.14, h, 0.14), mid + along * s * (w * 0.5 - 0.05) + Vector3(0, h * 0.5, 0), m["door"], false)
			_box(Vector3(0.14, 0.14, 0.14) + along * (w - 0.14), mid + Vector3(0, h - 0.05, 0), m["door"], false)


## The way on is marked, the way back isn't. A lit sign over every doorway you haven't been through
## yet, and in the bright places hanging arrows along the route, blank on the back.
func _signs() -> void:
	for i in range(0, plan.areas.size() - 1, 2):
		here = parts[i]
		var a: Dictionary = plan.areas[i]
		var link: Dictionary = plan.areas[i + 1]
		var r: Rect2i = link["rects"][0]
		var d: Vector2i = link["in"]
		var out := Vector3(d.x, 0, d.y)
		var mid := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5) - Vector3(d.x * r.size.x, 0, d.y * r.size.y) * 0.5
		if theme == "woods":
			# a lantern on a stake beside every trail on, none on the way back
			var side := Vector3(absi(d.y), 0, absi(d.x)) * (r.size.x if d.y != 0 else r.size.y) * 0.5
			_stake_lantern(mid - out * 0.6 + side * (1.0 if rng.randf() < 0.5 else -1.0) * 1.15)
			continue
		var y := clampf(link["h"] + 0.32, 2.35, a["h"] - 0.2)
		_sign(mid - out * 0.12 + Vector3(0, y, 0), -out, "", 1.0)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.16, 0.1)
		l.light_energy = 1.6
		l.omni_range = 5.5
		l.position = mid - out * 0.9 + Vector3(0, y - 0.1, 0)
		here.add_child(l)
	if theme in ["basement", "woods"]:
		return
	# walk the route, and wherever no sign would be in view, hang one up ahead
	var path: Array = plan.path
	var blind := 0
	for k in range(3, path.size() - 8):
		blind = 0 if _sign_in_view(path[k]) else blind + 1
		if blind < 2:
			continue
		var at := -1
		for q in range(k + 3, k + 8):
			if plan.areas[plan.tile[path[q]]]["type"] != "door" and plan.clear(plan.pos(path[k]), plan.pos(path[q]), 0.1, true):
				at = q
		if at < 0:
			continue
		blind = 0
		var came := _snap_dir(path[at] - path[k])
		var go: Vector2i = path[mini(at + 5, path.size() - 1)] - path[at]
		var right := go.x * -came.y + go.y * came.x
		var ahead := go.x * came.x + go.y * came.y
		var arrow := ""
		if absi(right) > ahead:
			arrow = "right" if right > 0 else "left"
		_hang_sign(path[at], came, arrow)


func _sign_in_view(c: Vector2i) -> bool:
	var p: Vector3 = plan.pos(c)
	for g in signs:
		var at := Vector3(g["at"].x, 0, g["at"].z)
		var to := at - p
		if to.length() > 0.5 and to.length() < 20.0 and g["face"].dot(-to.normalized()) > 0.35 and plan.clear(p, at + g["face"] * 0.3, 0.05, true):
			return true
	return false


func _hang_sign(c: Vector2i, came: Vector2i, arrow: String) -> void:
	var i: int = plan.tile[c]
	var h: float = plan.areas[i]["h"]
	var y := minf(h - 0.25, 3.0)
	here = parts[i]
	var at: Vector3 = plan.pos(c) + Vector3(0, y, 0)
	_sign(at, -Vector3(came.x, 0, came.y), arrow, 0.85)
	var side := Vector3(absi(came.y), 0, absi(came.x)) * 0.35
	for e in [-1.0, 1.0]:
		if h - y > 0.3:
			_cyl(0.012, 0.012, h - y - 0.15, at + side * e + Vector3(0, (h - y) * 0.5 + 0.07, 0), m["metal"], false, null, 5)


func _snap_dir(v: Vector2i) -> Vector2i:
	return Vector2i(signi(v.x), 0) if absi(v.x) >= absi(v.y) else Vector2i(0, signi(v.y))


## Lit on the side that faces `face`.
func _sign(at: Vector3, face: Vector3, arrow: String, s: float) -> void:
	signs.append({"at": at, "face": face, "arrow": arrow})
	var root := Node3D.new()
	root.position = at
	root.rotation.y = atan2(face.x, face.z)
	root.scale = Vector3.ONE * s
	here.add_child(root)
	_box(Vector3(1.15, 0.36, 0.09), Vector3.ZERO, m["wood"] if theme == "basement" else m["metal"], false, root)
	var red := G.emat(Color(1.0, 0.16, 0.1), 2.2)
	var label := Label3D.new()
	label.text = "DOWN" if theme == "basement" else "EXIT"
	label.font_size = 96
	label.pixel_size = 0.0031
	label.outline_size = 0
	label.double_sided = false
	label.shaded = false
	label.modulate = Color(2.6, 0.3, 0.2)
	label.position = Vector3(0, 0, 0.05)
	root.add_child(label)
	if arrow != "":
		var x := 1.0 if arrow == "right" else -1.0   # viewer's right is local +X
		label.position.x = -x * 0.14
		label.pixel_size = 0.0027
		for q in [-1.0, 1.0]:
			var b := _box(Vector3(0.17, 0.045, 0.02), Vector3(x * 0.42, q * 0.045, 0.055), red, false, root)
			b.rotation.z = -x * q * 0.75


func _area_lights(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	if a["type"] == "door":
		return
	if theme == "woods":
		_woods_light(i)
		return
	if a["type"] == "hall":
		# not every stretch gets a bulb
		var dark := false
		for r in a["rects"]:
			dark = not dark and rng.randf() < 0.2
			if not dark:
				_lamp(i, Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5), 2.2, 10.0)
		return
	# fewer lamps than it needs, so big rooms always have corners you can't see into. side rooms get none
	var r: Rect2i = a["main"]
	var n := clampi(roundi(r.get_area() / (70.0 if theme == "laundry" else 45.0 if a["type"] == "split" else 85.0)), 1, 5)
	if a["type"] == "auditorium":
		n = 2   # mostly lit by the screen
	var taken := []
	for k in n:
		var best = null
		var bs := -1.0
		for tries in 30:
			var p := _any(i)
			var score := 6.0
			for q in taken:
				score = minf(score, p.distance_to(q))
			for x in [-1.3, 0.0, 1.3]:
				for z in [-1.0, 0.0, 1.0]:
					if plan.area_at(p + Vector3(x, 0, z)) != i:
						score -= 2.0
			score -= p.distance_to(area_center(i)) * 0.1
			if best == null or score > bs:
				best = p
				bs = score
		taken.append(best)
		_lamp(i, best, 2.6, 14.0)


func _lamp(i: int, at: Vector3, energy: float, reach: float) -> void:
	var h: float = plan.areas[i]["h"]
	var l := OmniLight3D.new()
	l.light_color = m["light"]
	l.omni_range = reach
	l.shadow_enabled = true
	l.distance_fade_enabled = true
	l.distance_fade_begin = 30.0
	l.distance_fade_shadow = 24.0
	l.distance_fade_length = 6.0
	var glow := []
	match theme:
		"laundry":
			# harsh pools with dark between them
			energy *= 1.35
			l.omni_range = reach * 0.62
			l.position = at + Vector3(0, h - 0.45, 0)
			glow = _tube(at, h)
			if rng.randf() < 0.3:
				flicker_lights.append(l)
		_:
			# bulbs hang at head-and-a-bit height even when the ceiling is way up there
			var y := minf(h - 0.5, 3.6 if theme == "basement" else 4.6)
			l.position = at + Vector3(0, y, 0)
			if theme == "theater":
				l.light_color = Color.from_hsv(rng.randf_range(0.02, 0.1), 0.45, 1.0)
				energy *= 1.3
			glow = [_sphere(0.1, 0.2, l.position, G.emat(Color(1.0, 0.8, 0.5), 5.0))]
			_cyl(0.01, 0.01, h - y, at + Vector3(0, (h + y) * 0.5, 0), m["metal"])
			if theme == "basement" and rng.randf() < 0.3:
				flicker_lights.append(l)
	for g in glow:
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.light_energy = energy
	l.set_meta("base", energy)
	here.add_child(l)


# ---------------------------------------------------------------- decoration

## How much stuff an area gets, 1 being a big open room.
func _size_k(i: int) -> float:
	return minf(plan.areas[i]["main"].get_area() / 180.0, 1.6)


func _decor_basement(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var h: float = a["h"]
	var hall: bool = plan.is_link(i)
	for w in _walls_of(i, 3.0):
		if rng.randf() < 0.4:
			for k in rng.randi_range(1, 2):
				var pr := rng.randf_range(0.05, 0.12)
				var p := _cyl(pr, pr, w["len"], w["mid"] + w["n"] * (pr + 0.02) + Vector3(0, minf(h, 4.5) - 0.3 - k * 0.3, 0), m["pipe"], false, null, 8)
				if w["along"].x > 0.5:
					p.rotation.z = PI * 0.5
				else:
					p.rotation.x = PI * 0.5
	for k in a["alcoves"]:
		if rng.randf() < 0.5:
			_crate(i, rng.randf_range(0.6, 0.8), k)
	for q in plan.islands:
		if q["area"] == i:
			if q["kind"] == "shelf":
				_shelf(q["rect"])
			else:
				_crate_pile(q["rect"])
	if not hall:
		var k := _size_k(i)
		for n in roundi(rng.randf_range(0.0, 3.0) * k):
			_crate(i, rng.randf_range(0.9, 1.5), null)
		if rng.randf() < k:
			_workbench(i)
		if rng.randf() < 0.4:
			var spot = _spot(i, 0.6)
			if spot != null:
				_solid(spot, Vector2(0.5, 0.5))
				_cyl(0.5, 0.5, 2.0, spot + Vector3(0, 1.0, 0), m["metal"], true)
				_box(Vector3(0.12, 0.08, 0.02), spot + Vector3(0, 0.3, 0.51), G.emat(Color(0.2, 0.5, 1.0), 4.0), false)
	for n in rng.randi_range(1, 3):
		var base := _wall_hug(i, 0.35)
		for j in rng.randi_range(2, 6):
			_shroom_model(base + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), rng.randf_range(0.4, 1.2))
	for n in rng.randi_range(1, 3):
		_splat(_any(i))


## A heap of crates, taller in the middle than you are.
func _crate_pile(r: Rect2i) -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var xf := []
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			var h := 0.0
			for k in rng.randi_range(1, 3):
				var e := rng.randf_range(0.82, 0.98) - k * 0.08
				var b := Basis(Vector3.UP, rng.randf_range(-0.12, 0.12)).scaled(Vector3.ONE * e)
				xf.append(Transform3D(b, Vector3(x + 0.5, h + e * 0.5, y + 0.5)))
				h += e
			var sb := _collider(here, _shape_box(Vector3(1.0, h, 1.0)))
			sb.position = Vector3(x + 0.5, h * 0.5, y + 0.5)
	_multi(box, m["crate"], xf)


## A long piece of furniture along the rect, local X running down its length.
func _long(r: Rect2i, size: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
	if r.size.y > r.size.x:
		root.rotation.y = PI * 0.5
	here.add_child(root)
	_collider(root, _shape_box(size), Vector3(0, size.y * 0.5, 0))
	return root


## Steel shelving with a backboard, so you can't see through it.
func _shelf(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y))
	var root := _long(r, Vector3(l, 2.2, 0.9))
	_box(Vector3(l, 2.15, 0.04), Vector3(0, 1.1, 0), m["wood"], false, root)
	for e in [-1.0, 1.0]:
		_box(Vector3(0.05, 2.2, 0.9), Vector3(e * (l * 0.5 - 0.03), 1.1, 0), m["metal"], false, root)
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var can := CylinderMesh.new()
	can.top_radius = 0.1
	can.bottom_radius = 0.1
	can.height = 0.28
	can.radial_segments = 10
	var boxes := []
	var cans := []
	for y in [0.12, 0.8, 1.48]:
		_box(Vector3(l - 0.06, 0.04, 0.86), Vector3(0, y, 0), m["metal"], false, root)
		for side in [-1.0, 1.0]:
			var x := -l * 0.5 + 0.3
			while x < l * 0.5 - 0.3:
				if rng.randf() < 0.45:
					var e := rng.randf_range(0.25, 0.42)
					boxes.append(root.transform * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)).scaled(Vector3(e, e, 0.32)), Vector3(x, y + 0.02 + e * 0.5, side * 0.24)))
				elif rng.randf() < 0.6:
					cans.append(root.transform * Transform3D(Basis(), Vector3(x, y + 0.16, side * 0.26)))
				x += 0.44
	_multi(box, m["crate"], boxes)
	_multi(can, _paint_mat(), cans)


## Concession counter. Low enough to shoot over, high enough to hide a rat.
func _counter(r: Rect2i) -> void:
	var l := maxi(r.size.x, r.size.y) - 0.1
	var root := _long(r, Vector3(l, 1.12, 1.5))
	_box(Vector3(l, 1.05, 1.4), Vector3(0, 0.52, 0), m["seat"], false, root)
	_box(Vector3(l + 0.08, 0.08, 1.56), Vector3(0, 1.08, 0), m["wood"], false, root)
	for k in rng.randi_range(1, 2):
		var x := rng.randf_range(-0.35, 0.35) * l
		_box(Vector3(0.62, 0.16, 0.55), Vector3(x, 1.2, 0), m["metal"], false, root)
		_box(Vector3(0.54, 0.5, 0.48), Vector3(x, 1.53, 0), G.neon_mat(Color(0.55, 0.45, 0.2), Color(1.0, 0.8, 0.2), 0.12, 0.0, 1.0, 0.8, 0.3), false, root)
		_box(Vector3(0.66, 0.16, 0.58), Vector3(x, 1.86, 0), m["seat"], false, root)


## A painted backdrop on a wooden frame.
func _flat(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y))
	var h := rng.randf_range(2.4, 3.6)
	var root := _long(r, Vector3(l, h, 0.3))
	root.rotation.y += PI if rng.randf() < 0.5 else 0.0
	var sky := Color.from_hsv(rng.randf_range(0.5, 0.75), 0.35, 0.3)
	var hill := Color.from_hsv(rng.randf_range(0.15, 0.4), 0.4, 0.24)
	_box(Vector3(l, h, 0.06), Vector3(0, h * 0.5, 0), G.neon_mat(sky, Color.from_hsv(rng.randf(), 0.8, 1.0), 0.6, 0.0), false, root)
	var ink := G.neon_mat(hill, Color(0.3, 1.0, 0.5), 0.4, 0.0)
	for k in 3:
		var w := l * rng.randf_range(0.3, 0.5)
		var hh := h * rng.randf_range(0.2, 0.45)
		_box(Vector3(w, hh, 0.02), Vector3(rng.randf_range(-0.5, 0.5) * (l - w), hh * 0.5, -0.04), ink, false, root)
	var sun := _sphere(0.3, 0.04, Vector3(rng.randf_range(-0.3, 0.3) * l, h * 0.78, -0.035), G.neon_mat(Color(0.6, 0.5, 0.25), Color(1.0, 0.6, 0.1), 0.2, 0.0), root)
	sun.rotation.x = PI * 0.5
	for x in [-l * 0.5 + 0.06, 0.0, l * 0.5 - 0.06]:
		_box(Vector3(0.08, h, 0.06), Vector3(x, h * 0.5, 0.06), m["wood"], false, root)
	for y in [0.06, h * 0.5, h - 0.06]:
		_box(Vector3(l, 0.08, 0.05), Vector3(0, y, 0.07), m["wood"], false, root)


## Two rows of machines back to back.
func _crate(i: int, s: float, within) -> void:
	var spot = _spot(i, s * 0.62, plan.is_link(i), within)   # niches are beside the route, side rooms can be on it
	if spot == null:
		return
	_solid(spot, Vector2.ONE * s * 0.6)
	var turn := rng.randf_range(-0.3, 0.3)
	_box(Vector3.ONE * s, spot + Vector3(0, s * 0.5, 0), m["crate"]).rotation.y = turn
	if rng.randf() < 0.45:
		var s2 := s * 0.65
		_box(Vector3.ONE * s2, spot + Vector3(0, s + s2 * 0.5, 0), m["crate"]).rotation.y = rng.randf() * TAU


## Ceiling fixture with two fluorescent tubes. Returns the tubes.
func _tube(p: Vector3, h: float) -> Array:
	var top := Vector3(p.x, h - 0.06, p.z)
	_box(Vector3(2.0, 0.12, 0.42), top, m["metal"], false)
	var out := []
	for dz in [-0.1, 0.1]:
		var tb := _cyl(0.025, 0.025, 1.85, top + Vector3(0, -0.1, dz), G.emat(Color(0.88, 1.0, 0.9), 2.5), false, null, 8)
		tb.rotation.z = PI * 0.5
		out.append(tb)
	return out


const WASH_W := 0.92
const ENAMELS := 5
var kit := {}         # shared meshes for the laundromat machines, built once
var glow_lights := 0  # warm lights from running dryers, kept few


## A 3 a.m. laundromat. Tube light in pools, dark teal tile, a cream band along the bottom of the walls,
## old machines in mismatched enamel, and the stuff people leave lying around.
func _decor_laundry(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var link: bool = plan.is_link(i)
	var parts := {}
	for w in _walls_of(i, 0.3):
		_wainscot(w)
	for w in _walls_of(i, 2.0):
		var roll := rng.randf()
		if link:
			if roll < 0.45:
				_washers(i, w, parts, roll < 0.1)
			elif roll < 0.55:
				_chairs(i, w)
			continue
		if roll < 0.42:
			_washers(i, w, parts, false)
		elif roll < 0.56:
			_washers(i, w, parts, true)
		elif roll < 0.68:
			_chairs(i, w)
		elif roll < 0.78:
			_vending(i, w)
		elif roll < 0.9:
			_corkboard(w)
		elif w["len"] >= 3.0:
			_lost_sign(w)
	for q in plan.islands:
		if q["area"] == i:
			_washer_island(q["rect"], parts)
	_kit_draw(parts)
	if not link:
		var k := _size_k(i)
		for n in roundi(k * (2.0 if a["type"] == "plaza" else 1.0)):
			_folding_table(i)
		for n in roundi(rng.randf_range(0.5, 2.0) * k):
			_cart(i)
		if rng.randf() < 0.6 * k:
			_rack(i)
		if rng.randf() < 0.5:
			_heap(i, null)
		if rng.randf() < 0.35:
			_mop_bucket(i)
	for k in a["alcoves"]:
		if rng.randf() < 0.4:
			_heap(i, k)
	for k in rng.randi_range(0, 1):
		var pm := PlaneMesh.new()
		var sz := rng.randf_range(1.4, 2.6)
		pm.size = Vector2(sz, sz * rng.randf_range(0.6, 1.0))
		pm.subdivide_width = 4
		pm.subdivide_depth = 4
		_mi(pm, _any(i) + Vector3(0, 0.012, 0), m["suds"]).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if rng.randf() < 0.4:
		_shroom_model(_wall_hug(i, 0.4), rng.randf_range(0.5, 1.0))


## Cream tile up to waist height with a dark trim on top.
func _wainscot(w: Dictionary) -> void:
	var along: Vector3 = w["along"]
	var wl: float = w["len"]
	var size := Vector3(0.04, 1.1, 0.04) + along * (wl - 0.04)
	_box(size, w["mid"] + w["n"] * 0.02 + Vector3(0, 0.55, 0), m["tile"], false).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	size = Vector3(0.07, 0.07, 0.07) + along * (wl - 0.07)
	_box(size, w["mid"] + w["n"] * 0.035 + Vector3(0, 1.12, 0), m["trim"], false).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _kit_mesh(key: String) -> Array:
	if kit.has(key):
		return kit[key]
	var mesh
	var mat: Material
	if key.begins_with("body"):
		mesh = BoxMesh.new()
		mesh.size = Vector3(0.9, 0.96, 0.78)
		mat = m["enamel" + key.substr(4)]
	elif key.begins_with("top"):
		mesh = BoxMesh.new()
		mesh.size = Vector3(0.84, 0.9, 0.7)
		mat = m["enamel" + key.substr(3)]
	elif key.begins_with("console"):
		mesh = BoxMesh.new()
		mesh.size = Vector3(0.84, 0.24, 0.12)
		mat = m["enamel" + key.substr(7)]
	else:
		match key:
			"bezel":
				mesh = TorusMesh.new()
				mesh.inner_radius = 0.165
				mesh.outer_radius = 0.215
				mesh.rings = 20
				mesh.ring_segments = 6
				mat = m["chrome"]
			"glass", "glass_on":
				mesh = CylinderMesh.new()
				mesh.top_radius = 0.17
				mesh.bottom_radius = 0.17
				mesh.height = 0.012
				mesh.radial_segments = 18
				mesh.rings = 1
				mat = m[key]
			"strip":
				mesh = BoxMesh.new()
				mesh.size = Vector3(0.86, 0.15, 0.02)
				mat = m["panel"]
			"kick":
				mesh = BoxMesh.new()
				mesh.size = Vector3(0.86, 0.07, 0.02)
				mat = m["panel"]
			"slot":
				mesh = BoxMesh.new()
				mesh.size = Vector3(0.07, 0.1, 0.02)
				mat = m["chrome"]
			"led_r", "led_g":
				mesh = BoxMesh.new()
				mesh.size = Vector3(0.03, 0.03, 0.02)
				mat = m[key]
			"lid":
				mesh = BoxMesh.new()
				mesh.size = Vector3(0.62, 0.02, 0.46)
				mat = m["chrome"]
			"knob":
				mesh = CylinderMesh.new()
				mesh.top_radius = 0.045
				mesh.bottom_radius = 0.045
				mesh.height = 0.04
				mesh.radial_segments = 10
				mesh.rings = 1
				mat = m["chrome"]
	kit[key] = [mesh, mat]
	return kit[key]


func _kit_put(parts: Dictionary, key: String, xf: Transform3D) -> void:
	if not parts.has(key):
		parts[key] = []
	parts[key].append(xf)


func _kit_draw(parts: Dictionary) -> void:
	for key in parts:
		var km := _kit_mesh(key)
		_multi(km[0], km[1], parts[key])


func _heap(i: int, within) -> void:
	var spot = _spot(i, 0.7, false, within)   # never on the way through: a heap in a hall plugs it
	if spot == null:
		return
	_clothes(spot, rng.randf_range(0.8, 1.1), null)
	_solid(spot, Vector2(0.5, 0.5))
	_collider(here, _shape_box(Vector3(1.0, 0.5, 1.0)), spot + Vector3(0, 0.25, 0))   # solid, so bullets can't hide inside


## Machines along a wall, wherever they don't narrow the way through.
func _washers(i: int, w: Dictionary, parts: Dictionary, top_loaders: bool) -> void:
	var n := floori((w["len"] - 0.04) / WASH_W)
	var group := []
	for k in n + 1:
		var p: Vector3 = w["mid"] + w["along"] * (k - (n - 1) * 0.5) * WASH_W + w["n"] * 0.41
		if k < n and _fits_wall(i, p, w["along"]):
			group.append(p)
			continue
		if group.size() >= 2 and rng.randf() < 0.85:
			if top_loaders:
				_top_loader_row(i, group, w, parts)
			else:
				_washer_row(i, group, w, parts)
		group = []


func _fits_wall(i: int, p: Vector3, along: Vector3) -> bool:
	return _fits(i, p, 0.4) and _fits(i, p + along * 0.06, 0.4) and _fits(i, p - along * 0.06, 0.4)


## A run of front loaders, maybe with dryers stacked on top. One enamel per run, they were bought together.
func _washer_row(i: int, group: Array, w: Dictionary, parts: Dictionary, stacked := -1) -> void:
	var b := Basis(Vector3.UP, atan2(w["n"].x, w["n"].z))   # local +Z looks into the room
	var face := b * Basis(Vector3.RIGHT, PI * 0.5)
	var n := group.size()
	var upper := n if rng.randf() < 0.5 else rng.randi_range(0, n)
	if stacked >= 0:
		upper = stacked
	var body := "body%d" % (rng.randi() % ENAMELS)
	var running := []
	for row in 2:
		var cnt := n if row == 0 else upper
		if cnt == 0:
			continue
		for k in cnt:
			var p: Vector3 = group[k] + Vector3(0, row * 0.98, 0)
			var on := rng.randf() < 0.22
			_kit_put(parts, body, Transform3D(b, p + Vector3(0, 0.48, 0)))
			_kit_put(parts, "bezel", Transform3D(face, p + b * Vector3(0, 0.44, 0.4)))
			_kit_put(parts, "glass_on" if on else "glass", Transform3D(face, p + b * Vector3(0, 0.44, 0.392)))
			_kit_put(parts, "strip", Transform3D(b, p + b * Vector3(0, 0.86, 0.395)))
			_kit_put(parts, "slot", Transform3D(b, p + b * Vector3(0.28, 0.86, 0.41)))
			_kit_put(parts, "led_g" if on else "led_r", Transform3D(b, p + b * Vector3(-0.3, 0.86, 0.41)))
			if row == 0:
				_kit_put(parts, "kick", Transform3D(b, p + b * Vector3(0, 0.05, 0.395)))
			if on:
				running.append(p + b * Vector3(0, 0.44, 0.9))
			elif rng.randf() < 0.05:
				_out_of_order(p + b * Vector3(0, 0.64, 0.42), b)
		var holder := Node3D.new()
		holder.position = (group[0] + group[cnt - 1]) * 0.5 + Vector3(0, row * 0.98 + 0.49, 0)
		holder.basis = b
		here.add_child(holder)
		_collider(holder, _shape_box(Vector3(cnt * WASH_W, 0.98, 0.8)))
	_dryer_glow(running)
	if i < 0:
		return   # an island: the plan already knows
	for p in group:
		_reserve(i, _rect_at(p, 0.4))
		_solid(p, Vector2(0.46, 0.4) if w["along"].x > 0.5 else Vector2(0.4, 0.46))


## Waist-high top loaders with the dial console at the back.
func _top_loader_row(i: int, group: Array, w: Dictionary, parts: Dictionary) -> void:
	var b := Basis(Vector3.UP, atan2(w["n"].x, w["n"].z))
	var face := b * Basis(Vector3.RIGHT, PI * 0.5)
	var e := rng.randi() % ENAMELS
	for p in group:
		_kit_put(parts, "top%d" % e, Transform3D(b, p + b * Vector3(0, 0.45, 0.04)))
		_kit_put(parts, "lid", Transform3D(b, p + b * Vector3(0, 0.91, 0.1)))
		_kit_put(parts, "console%d" % e, Transform3D(b, p + b * Vector3(0, 1.02, -0.25)))
		_kit_put(parts, "knob", Transform3D(face, p + b * Vector3(0.22, 1.04, -0.18)))
		_kit_put(parts, "slot", Transform3D(b, p + b * Vector3(-0.2, 1.04, -0.18)))
		_kit_put(parts, "kick", Transform3D(b, p + b * Vector3(0, 0.05, 0.395)))
	var holder := Node3D.new()
	holder.position = (group[0] + group[-1]) * 0.5 + Vector3(0, 0.57, 0)
	holder.basis = b
	here.add_child(holder)
	_collider(holder, _shape_box(Vector3(group.size() * WASH_W, 1.14, 0.8)))
	if i < 0:
		return
	for p in group:
		_reserve(i, _rect_at(p, 0.4))
		_solid(p, Vector2(0.46, 0.4) if w["along"].x > 0.5 else Vector2(0.4, 0.46))


## Running dryers throw a little warm light on the floor in front of them.
func _dryer_glow(spots: Array) -> void:
	if spots.is_empty() or glow_lights >= 10:
		return
	glow_lights += 1
	var at := Vector3.ZERO
	for p in spots:
		at += p
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.3)
	l.light_energy = 0.5 + 0.15 * spots.size()
	l.omni_range = 3.0
	l.position = at / spots.size()
	here.add_child(l)


func _out_of_order(at: Vector3, b: Basis) -> void:
	var root := Node3D.new()
	root.position = at
	root.basis = b
	root.rotation.z = rng.randf_range(-0.15, 0.15)
	here.add_child(root)
	_box(Vector3(0.36, 0.22, 0.005), Vector3.ZERO, m["paper"], false, root)
	var label := Label3D.new()
	label.text = "OUT OF\nORDER"
	label.font_size = 48
	label.pixel_size = 0.0022
	label.outline_size = 0
	label.modulate = Color(0.08, 0.08, 0.1)
	label.shaded = true
	label.position = Vector3(0, 0, 0.004)
	root.add_child(label)


## Back to back machines standing out in the room.
func _washer_island(r: Rect2i, parts_out: Dictionary) -> void:
	var l := maxi(r.size.x, r.size.y)
	var along := Vector3(1, 0, 0) if r.size.x >= r.size.y else Vector3(0, 0, 1)
	var out := Vector3(along.z, 0, along.x)
	var mid := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
	var n := floori(l / WASH_W)
	for side in [-1.0, 1.0]:
		var row := []
		for k in n:
			row.append(mid + out * side * 0.41 + along * (k - (n - 1) * 0.5) * WASH_W)
		_washer_row(-1, row, {"n": out * side, "along": along}, parts_out, n)


## Find room against wall w for something `width` long and `depth` deep. Returns its centre on the floor, or null.
func _wall_run(i: int, w: Dictionary, width: float, depth: float):
	var slack: float = w["len"] - width - 0.2
	if slack < 0.0:
		return null
	for tries in 6:
		var p: Vector3 = w["mid"] + w["along"] * rng.randf_range(-0.5, 0.5) * slack + w["n"] * depth * 0.5
		var ok := true
		var k := -width * 0.5 + depth * 0.5
		while k <= width * 0.5 - depth * 0.5 + 0.01:
			if not _fits(i, p + w["along"] * k, depth * 0.5):
				ok = false
				break
			k += 0.35
		if ok:
			var half := Vector2(width, depth) * 0.5 if w["along"].x > 0.5 else Vector2(depth, width) * 0.5
			_reserve(i, Rect2(p.x - half.x, p.z - half.y, half.x * 2.0, half.y * 2.0))
			_solid(p, half)
			return p
	return null


## A row of moulded plastic chairs, waiting.
func _chairs(i: int, w: Dictionary) -> void:
	var n := rng.randi_range(3, 5)
	var p = _wall_run(i, w, n * 0.55, 0.6)
	if p == null:
		return
	var root := Node3D.new()
	root.position = p
	root.basis = Basis(Vector3.UP, atan2(w["n"].x, w["n"].z))
	here.add_child(root)
	var mat: Material = m["plastic"] if rng.randf() < 0.6 else m["plastic2"]
	_box(Vector3(n * 0.55, 0.05, 0.08), Vector3(0, 0.38, -0.05), m["metal"], false, root)   # the shared rail
	for k in n:
		if rng.randf() < 0.12:
			continue   # one missing
		var x := (k - (n - 1) * 0.5) * 0.55
		_box(Vector3(0.46, 0.05, 0.44), Vector3(x, 0.44, 0.02), mat, false, root)
		var back := _box(Vector3(0.46, 0.42, 0.04), Vector3(x, 0.7, -0.22), mat, false, root)
		back.rotation.x = -0.12
		for lx in [-0.18, 0.18]:
			_box(Vector3(0.03, 0.4, 0.03), Vector3(x + lx, 0.2, 0.0), m["metal"], false, root)
		if rng.randf() < 0.15:
			_clothes(Vector3(x, 0.47, 0.02), 0.4, root)
	_collider(root, _shape_box(Vector3(n * 0.55, 0.9, 0.55)), Vector3(0, 0.45, 0))


## A lit vending machine: soap, softener, snacks nobody buys. It lights its corner of the room.
func _vending(i: int, w: Dictionary) -> void:
	var p = _wall_run(i, w, 1.1, 0.85)
	if p == null:
		return
	var root := Node3D.new()
	root.position = p
	root.basis = Basis(Vector3.UP, atan2(w["n"].x, w["n"].z))
	here.add_child(root)
	_box(Vector3(1.0, 1.9, 0.8), Vector3(0, 0.95, 0), m["panel"], true, root)
	var hue: float = [0.0, 0.58, 0.08][rng.randi() % 3]
	var face := G.emat(Color(0.85, 0.95, 1.0), 0.7)
	_box(Vector3(0.62, 1.2, 0.02), Vector3(-0.12, 1.05, 0.405), face, false, root)
	_box(Vector3(0.92, 0.22, 0.02), Vector3(0, 1.75, 0.405), G.emat(Color.from_hsv(hue, 0.85, 1.0), 2.5), false, root)
	_box(Vector3(0.18, 0.5, 0.02), Vector3(0.34, 1.2, 0.405), m["chrome"], false, root)
	_box(Vector3(0.6, 0.16, 0.03), Vector3(-0.12, 0.28, 0.405), m["trim"], false, root)
	var items := []
	var box := BoxMesh.new()
	box.size = Vector3(0.08, 0.13, 0.06)
	for shelf in 5:
		for k in 5:
			items.append(Transform3D(Basis(), Vector3(-0.36 + k * 0.12, 0.55 + shelf * 0.24, 0.36)))
	var colors := [Color(0.8, 0.2, 0.1), Color(0.1, 0.4, 0.8), Color(0.9, 0.75, 0.1)]
	var root_items := Node3D.new()
	root.add_child(root_items)
	var saved := here
	here = root_items
	for c in colors.size():
		var mine := []
		for k in items.size():
			if k % colors.size() == c and rng.randf() < 0.8:
				mine.append(items[k])
		var mat := StandardMaterial3D.new()
		mat.albedo_color = colors[c]
		_multi(box, mat, mine)
	here = saved
	var l := OmniLight3D.new()
	l.light_color = Color(0.8, 0.92, 1.0)
	l.light_energy = 1.1
	l.omni_range = 4.0
	l.position = Vector3(0, 1.2, 0.9)
	root.add_child(l)


## Cork board of flyers: lost cat, rooms to rent, a band.
func _corkboard(w: Dictionary) -> void:
	var root := Node3D.new()
	root.position = w["mid"] + w["n"] * 0.03 + Vector3(0, 1.65, 0)
	root.rotation.y = atan2(w["n"].x, w["n"].z)
	here.add_child(root)
	var wd := minf(w["len"] - 0.4, rng.randf_range(1.2, 1.8))
	_box(Vector3(wd + 0.08, 0.98, 0.04), Vector3.ZERO, m["trim"], false, root)
	_box(Vector3(wd, 0.9, 0.03), Vector3(0, 0, 0.01), m["cork"], false, root)
	var tints := [Color(0.75, 0.73, 0.66), Color(0.75, 0.7, 0.4), Color(0.6, 0.7, 0.75), Color(0.75, 0.55, 0.6)]
	for k in rng.randi_range(4, 9):
		var fw := rng.randf_range(0.16, 0.3)
		var f := _box(Vector3(fw, fw * rng.randf_range(1.1, 1.4), 0.004), Vector3(rng.randf_range(-0.5, 0.5) * (wd - 0.3), rng.randf_range(-0.28, 0.28), 0.03), G.neon_mat(tints[rng.randi() % tints.size()], Color(1, 1, 0.5), 0.2, 0.0, 1.0, 0.4, 0.9), false, root)
		f.rotation.z = rng.randf_range(-0.15, 0.15)
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for j in 2:
			var stripe := _box(Vector3(fw * rng.randf_range(0.4, 0.8), 0.012, 0.002), Vector3(0, 0.03 - j * 0.04, 0.003), m["trim"], false, f)
			stripe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _lost_sign(w: Dictionary) -> void:
	var root := Node3D.new()
	root.position = w["mid"] + w["n"] * 0.03 + Vector3(0, 2.0, 0)
	root.rotation.y = atan2(w["n"].x, w["n"].z)
	here.add_child(root)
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


func _folding_table(i: int) -> void:
	var spot = _spot(i, 1.35)
	if spot == null:
		return
	var root := Node3D.new()
	root.position = spot
	root.rotation.y = rng.randi_range(0, 1) * PI * 0.5
	here.add_child(root)
	_solid(spot, Vector2(0.6, 1.3) if root.rotation.y > 0.1 else Vector2(1.3, 0.6))
	_box(Vector3(2.6, 0.05, 1.2), Vector3(0, 0.9, 0), m["tile"], false, root)
	_box(Vector3(2.64, 0.06, 1.24), Vector3(0, 0.86, 0), m["trim"], false, root)
	for lx in [-1.2, 1.2]:
		for lz in [-0.5, 0.5]:
			_box(Vector3(0.06, 0.84, 0.06), Vector3(lx, 0.42, lz), m["chrome"], false, root)
	_collider(root, _shape_box(Vector3(2.6, 0.94, 1.2)), Vector3(0, 0.47, 0))
	_clothes(Vector3(-0.6, 0.93, 0), 0.6, root)
	if rng.randf() < 0.6:
		_clothes(Vector3(0.7, 0.93, 0.1), 0.45, root)
	# detergent jugs
	for k in rng.randi_range(0, 3):
		var jug := G.neon_mat(Color.from_hsv(float([0.0, 0.08, 0.6, 0.35][rng.randi() % 4]), 0.75, 0.6), Color(1, 0.4, 0.8), 0.2, 0.0, 1.0, 0.2, 0.4)
		_box(Vector3(0.14, 0.26, 0.1), Vector3(rng.randf_range(0.0, 1.1), 1.06, rng.randf_range(-0.45, 0.45)), jug, false, root).rotation.y = rng.randf() * TAU


## A wheeled wire cart with a hanging rail, half full.
func _cart(i: int) -> void:
	var spot = _spot(i, 0.55)
	if spot == null:
		return
	_solid(spot, Vector2(0.45, 0.35))
	var root := Node3D.new()
	root.position = spot
	root.rotation.y = rng.randf() * TAU
	here.add_child(root)
	var wire: Material = m["chrome"]
	# open basket: four sides and a bottom
	_box(Vector3(0.8, 0.02, 0.55), Vector3(0, 0.42, 0), wire, false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.8, 0.36, 0.015), Vector3(0, 0.6, s * 0.27), wire, false, root)
		_box(Vector3(0.015, 0.36, 0.55), Vector3(s * 0.4, 0.6, 0), wire, false, root)
	for x in [-0.38, 0.38]:
		for z in [-0.25, 0.25]:
			_box(Vector3(0.025, 0.4, 0.025), Vector3(x, 0.22, z), wire, false, root)
			_cyl(0.04, 0.04, 0.03, Vector3(x, 0.04, z), m["trim"], false, root, 8).rotation.x = PI * 0.5
	for x in [-0.38, 0.38]:
		_box(Vector3(0.025, 1.3, 0.025), Vector3(x, 1.05, -0.25), wire, false, root)
	_box(Vector3(0.8, 0.025, 0.025), Vector3(0, 1.7, -0.25), wire, false, root)
	if rng.randf() < 0.7:
		_clothes(Vector3(0, 0.45, 0), 0.5, root)
	if rng.randf() < 0.5:
		_hang_shirts(root, Vector3(0, 1.7, -0.25), 0.7, rng.randi_range(1, 3))
	_collider(root, _shape_box(Vector3(0.82, 1.0, 0.58)), Vector3(0, 0.5, 0))


## A rolling garment rack of things nobody came back for.
func _rack(i: int) -> void:
	var spot = _spot(i, 0.9)
	if spot == null:
		return
	_solid(spot, Vector2(0.85, 0.3))
	var root := Node3D.new()
	root.position = spot
	root.rotation.y = rng.randi_range(0, 1) * PI * 0.5
	here.add_child(root)
	for x in [-0.8, 0.8]:
		_box(Vector3(0.03, 1.7, 0.03), Vector3(x, 0.85, 0), m["chrome"], false, root)
		_box(Vector3(0.03, 0.03, 0.5), Vector3(x, 0.04, 0), m["chrome"], false, root)
	_box(Vector3(1.6, 0.03, 0.03), Vector3(0, 1.68, 0), m["chrome"], false, root)
	_hang_shirts(root, Vector3(0, 1.68, 0), 1.45, rng.randi_range(4, 8))
	_collider(root, _shape_box(Vector3(1.66, 1.7, 0.5)), Vector3(0, 0.85, 0))


func _hang_shirts(root: Node3D, bar: Vector3, span: float, n: int) -> void:
	var real := [Color(0.42, 0.38, 0.3), Color(0.35, 0.1, 0.09), Color(0.13, 0.19, 0.3), Color(0.5, 0.48, 0.43), Color(0.2, 0.22, 0.17), Color(0.45, 0.3, 0.32)]
	var neon := [Color(1.0, 0.8, 0.1), Color(1.0, 0.15, 0.5), Color(0.2, 0.6, 1.0), Color(0.7, 0.3, 1.0), Color(0.2, 1.0, 0.6), Color(1.0, 0.4, 0.2)]
	for k in n:
		var c := rng.randi() % real.size()
		var x := (k - (n - 1) * 0.5) * span / maxf(n, 1.0) + rng.randf_range(-0.03, 0.03)
		var mat := G.neon_mat(real[c], neon[c], 0.15, 0.0, 1.0, 0.6, 1.0)
		var shirt := Node3D.new()
		shirt.position = bar + Vector3(x, 0, 0)
		shirt.rotation.y = PI * 0.5 + rng.randf_range(-0.2, 0.2)
		root.add_child(shirt)
		_box(Vector3(0.36, 0.02, 0.02), Vector3(0, -0.07, 0), m["chrome"], false, shirt)    # hanger
		var long := rng.randf_range(0.55, 0.9)
		_box(Vector3(0.44, long, 0.05), Vector3(0, -0.08 - long * 0.5, 0), mat, false, shirt)
		for s in [-1.0, 1.0]:
			var sleeve := _box(Vector3(0.12, 0.3, 0.05), Vector3(s * 0.25, -0.22, 0), mat, false, shirt)
			sleeve.rotation.z = s * 0.35


## Yellow mop bucket, mop standing in it.
func _mop_bucket(i: int) -> void:
	var spot = _spot(i, 0.4)
	if spot == null:
		return
	var yellow := G.neon_mat(Color(0.75, 0.6, 0.08), Color(1.0, 0.9, 0.1), 0.3, 0.0, 1.0, 0.5, 0.4)
	_box(Vector3(0.5, 0.36, 0.38), spot + Vector3(0, 0.2, 0), yellow, true).rotation.y = rng.randf() * TAU
	var stick := _cyl(0.015, 0.015, 1.4, spot + Vector3(0.05, 0.85, 0), m["wood"], false, null, 6)
	stick.rotation = Vector3(0.25, 0, 0.15)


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


func _workbench(i: int) -> void:
	var spot = _spot(i, 1.25)
	if spot == null:
		return
	var root := Node3D.new()
	root.position = spot
	var turn := rng.randi_range(0, 3)
	root.rotation.y = turn * PI * 0.5
	here.add_child(root)
	_solid(spot, Vector2(1.2, 0.5) if turn % 2 == 0 else Vector2(0.5, 1.2))
	_box(Vector3(2.4, 0.1, 1.0), Vector3(0, 0.95, 0), m["wood"], false, root)
	for lx in [-1.1, 1.1]:
		for lz in [-0.42, 0.42]:
			_box(Vector3(0.08, 0.9, 0.08), Vector3(lx, 0.45, lz), m["wood"], false, root)
	_collider(root, _shape_box(Vector3(2.4, 1.0, 1.0)), Vector3(0, 0.5, 0))
	for k in rng.randi_range(2, 5):
		var cn := _cyl(0.06, 0.06, 0.24, Vector3(rng.randf_range(-1.0, 1.0), 1.12, rng.randf_range(-0.35, 0.35)), _paint_mat(), false, root, 10)
		if rng.randf() < 0.3:
			cn.rotation.z = PI * 0.5
			cn.position.y = 1.06
	for k in rng.randi_range(2, 6):
		_shroom_model(Vector3(rng.randf_range(-1.0, 1.0), 1.0, rng.randf_range(-0.35, 0.35)), rng.randf_range(0.3, 0.6), root)
	var brass := G.emat(Color(0.9, 0.65, 0.25), 0.4)
	for k in rng.randi_range(3, 8):
		var b := _cyl(0.012, 0.012, 0.07, Vector3(rng.randf_range(-1.0, 1.0), 1.015, rng.randf_range(-0.4, 0.4)), brass, false, root, 6)
		b.rotation = Vector3(0, rng.randf() * TAU, PI * 0.5)


func _shape_box(size: Vector3) -> BoxShape3D:
	var sh := BoxShape3D.new()
	sh.size = size
	return sh


func _decor_theater(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var h: float = a["h"]
	for q in plan.islands:
		if q["area"] == i:
			if q["kind"] == "flat":
				_flat(q["rect"])
			else:
				_counter(q["rect"])
	if a["type"] == "auditorium":
		_auditorium(i)
	elif a["type"] != "start" and a["type"] != "exit":
		for w in _walls_of(i, 2.5):
			if rng.randf() < 0.3:
				_poster(w)
	# heavy curtains hanging in the tall bits
	if h > 5.0:
		for w in _walls_of(i, 2.0):
			if rng.randf() < 0.3:
				var n := int(minf(w["len"], 5.0) / 0.3)
				for k in n:
					_cyl(0.13, 0.16, h, w["mid"] + w["along"] * (k - (n - 1) * 0.5) * 0.3 + w["n"] * 0.03 + Vector3(0, h * 0.5, 0), m["seat"], false, null, 8)
	if not plan.is_link(i):
		var pop := StandardMaterial3D.new()
		pop.albedo_color = Color(0.95, 0.85, 0.5)
		var bucket := G.neon_mat(Color(0.8, 0.1, 0.1), Color(1, 1, 1), 0.1, 0.0, 1.0, 0.1)
		for n in rng.randi_range(1, 3):
			var p := _any(i)
			var bk := _cyl(0.16, 0.11, 0.3, p + Vector3(0, 0.15, 0), bucket, false, null, 10)
			if rng.randf() < 0.5:
				bk.rotation.z = PI * 0.5
			var bits := []
			for k in 8:
				bits.append(Transform3D(Basis(), p + Vector3(rng.randf_range(-0.5, 0.5), 0.025, rng.randf_range(-0.5, 0.5))))
			var bit := BoxMesh.new()
			bit.size = Vector3(0.06, 0.05, 0.06)
			_multi(bit, pop, bits)
	_splat(_any(i))


## Rows of seats facing a screen on the longest clear wall.
func _auditorium(i: int) -> void:
	var ws := _walls_of(i, 4.5)
	if ws.is_empty():
		return
	ws.sort_custom(func(x, y): return x["len"] > y["len"])
	var w: Dictionary = ws[0]
	var n: Vector3 = w["n"]
	var along: Vector3 = w["along"]
	var b := Basis(Vector3.UP, atan2(n.x, n.z))   # local +Z points away from the screen
	var wide := minf(13.0, w["len"] - 0.6)
	var q := QuadMesh.new()
	q.size = Vector2(wide, wide * 0.46)
	var sm := ShaderMaterial.new()
	sm.shader = SCREEN
	var scr := _mi(q, w["mid"] + n * 0.06 + Vector3(0, 1.6 + wide * 0.23, 0), sm)
	scr.basis = b
	var sl := OmniLight3D.new()
	sl.light_color = Color(1.0, 0.2, 0.8)
	sl.light_energy = 3.5
	sl.omni_range = 17.0
	sl.shadow_enabled = true
	sl.position = w["mid"] + n * 2.5 + Vector3(0, 3.5, 0)
	sl.set_meta("base", sl.light_energy)
	here.add_child(sl)
	var r: Rect2i = plan.areas[i]["main"]
	var depth := float(r.size.x if absf(n.x) > 0.5 else r.size.y)
	var width := float(r.size.y if absf(n.x) > 0.5 else r.size.x)
	var mid := area_center(i)
	var front: Vector3 = mid - n * depth * 0.5
	var seats := [[], []]
	var backs := [[], []]
	var d := 3.5   # rows sit square on the tiles, so there is always a way along between them
	while d < depth - 1.2:
		var row := []
		var cnt := int((width - 0.6) / 0.8)
		for k in cnt + 1:
			var p := front + n * d + along * (k - (cnt - 1) * 0.5) * 0.8
			# a walkway at both ends, and beside any wall in the way
			if k < cnt and _fits(i, p, 0.39) and _floor_at(i, p + along * 1.4) and _floor_at(i, p - along * 1.4):
				row.append(p)
				continue
			if row.size() >= 2:
				var holder := Node3D.new()
				holder.position = (row[0] + row[-1]) * 0.5
				holder.basis = b
				here.add_child(holder)
				_collider(holder, _shape_box(Vector3(row.size() * 0.8, 1.15, 0.8)), Vector3(0, 0.57, 0))
				for s in row:
					var v := 1 if rng.randf() < 0.15 else 0
					seats[v].append(Transform3D(b, s + Vector3(0, 0.25, 0)))
					backs[v].append(Transform3D(b, s + b * Vector3(0, 0.8, 0.3)))
					if rng.randf() < 0.1:
						_shroom_model(s + Vector3(0, 0.48, 0), rng.randf_range(0.6, 1.1))
				for s in row:
					_reserve(i, _rect_at(s, 0.38))
					_solid(s, Vector2(0.4, 0.4))
			row = []
		d += 3.0
	var sb := BoxMesh.new()
	sb.size = Vector3(0.75, 0.45, 0.7)
	var bb := BoxMesh.new()
	bb.size = Vector3(0.75, 0.85, 0.14)
	for v in 2:
		_multi(sb, m["seat_trip"] if v == 1 else m["seat"], seats[v])
		_multi(bb, m["seat_trip"] if v == 1 else m["seat"], backs[v])


func _floor_at(i: int, p: Vector3) -> bool:
	var c: Vector2i = plan.at(p)
	return plan.tile.get(c, -1) == i and not plan.isl.has(c)


func _poster(w: Dictionary) -> void:
	var root := Node3D.new()
	root.position = w["mid"] + w["n"] * 0.03 + Vector3(0, 1.7, 0)
	root.rotation.y = atan2(w["n"].x, w["n"].z)
	here.add_child(root)
	_box(Vector3(1.1, 1.6, 0.05), Vector3.ZERO, m["metal"], false, root)
	var hue := rng.randf()
	var bg := Color.from_hsv(hue, 0.4, 0.22)
	_box(Vector3(0.96, 1.46, 0.02), Vector3(0, 0, 0.025), G.neon_mat(bg, Color.from_hsv(hue, 0.9, 1.0), 0.24, 0.0), false, root)
	var ink := G.neon_mat(Color.from_hsv(fmod(hue + 0.45, 1.0), 0.35, 0.5), Color.from_hsv(fmod(hue + 0.45, 1.0), 0.9, 1.0), 0.12, 0.0)
	_sphere(rng.randf_range(0.2, 0.34), 0.03, Vector3(rng.randf_range(-0.15, 0.15), 0.2, 0.035), ink, root).rotation.x = PI * 0.5
	for k in 2:
		_box(Vector3(rng.randf_range(0.4, 0.8), 0.07, 0.01), Vector3(0, -0.42 - k * 0.14, 0.04), ink, false, root)


func _intrusion(i: int) -> void:
	## Stuff that doesn't belong here. The house is leaking into itself.
	var spot = _spot(i, 0.7)
	if spot == null:
		return
	_solid(spot, Vector2(0.45, 0.45))
	match rng.randi() % 3:
		0:
			var row := Node3D.new()
			row.position = spot
			row.rotation.y = rng.randf() * TAU
			here.add_child(row)
			_collider(row, _shape_box(Vector3(0.8, 1.15, 0.8)), Vector3(0, 0.57, 0))
			_box(Vector3(0.75, 0.45, 0.7), Vector3(0, 0.25, 0), m["seat_trip"], false, row)
			_box(Vector3(0.75, 0.85, 0.14), Vector3(0, 0.8, 0.3), m["seat_trip"], false, row)
			_shroom_model(Vector3(0, 0.48, 0), 1.2, row)
		1:
			var tv := Node3D.new()
			tv.position = spot
			tv.rotation.y = rng.randf() * TAU
			here.add_child(tv)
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
func _make_exit_door(cp: Vector3, turn: float) -> void:
	exit_pos = cp
	var root := Node3D.new()
	root.position = cp
	root.rotation.y = turn
	here.add_child(root)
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
	var plain: bool = theme in ["basement", "cellar", "woods"]
	_box(Vector3(1.08, 2.25, 0.05), Vector3(0.54, 1.13, 0), m["wood"] if plain else m["metal"], false, hinge)
	var label := Label3D.new()
	label.font_size = 96
	label.pixel_size = 0.004
	label.outline_size = 0
	label.double_sided = true
	if plain:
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


# ---------------------------------------------------------------- the woods

## A wood at night. Sober it is only trees: bark, brush, ferns and leaf litter, a moon up there
## somewhere. High, it turns into the mushroom grove from the boss picture: trunks glow violet and
## cyan, the brush lights up green, and the creek runs with paint.
var wx := {}   # batches for the area being dressed: key -> [mesh, material, transforms, shadow]


func _wpush(key: String, xf: Transform3D, shadow := true) -> void:
	if not wx.has(key):
		var mesh_key := key.rstrip("0123456789")
		wx[key] = [kit[mesh_key], m[key if m.has(key) else mesh_key], [], shadow]
	wx[key][2].append(xf)


func _wflush() -> void:
	for k in wx:
		var mi := _multi(wx[k][0], wx[k][1], wx[k][2])
		if mi != null and not wx[k][3]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wx.clear()


func _wkit() -> void:
	if kit.has("bark"):
		return
	var c := CylinderMesh.new()
	c.top_radius = 0.62
	c.bottom_radius = 1.0
	c.height = 1.0
	c.radial_segments = 10
	c.rings = 6
	kit["bark"] = c
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	s.radial_segments = 7
	s.rings = 4
	kit["leaf"] = s
	kit["moss"] = s
	var rk := SphereMesh.new()
	rk.radius = 0.5
	rk.height = 1.0
	rk.radial_segments = 6
	rk.rings = 3
	kit["rock"] = rk
	kit["fern"] = _fern_mesh()


## Seven fronds arcing up and out from the middle, both sides drawn.
func _fern_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 7:
		var a := k * TAU / 7.0 + (0.3 if k % 2 == 0 else -0.2)
		var dir := Vector3(sin(a), 0, cos(a))
		var side := dir.cross(Vector3.UP).normalized()
		var reach := 0.65 + 0.15 * float(k % 3)
		var prev := Vector3.ZERO
		var wp := 0.0
		for j in range(1, 6):
			var f := j / 5.0
			var p := dir * f * reach + Vector3(0, sin(f * PI * 0.85) * 0.42 * reach, 0)
			var wd := sin(f * PI) * 0.11
			var quad := [prev + side * wp, p + side * wd, prev - side * wp, p - side * wd]
			for tri in [[0, 1, 2], [2, 1, 3]]:
				for v in tri:
					st.set_normal(Vector3.UP)
					st.add_vertex(quad[v])
				for v in [tri[0], tri[2], tri[1]]:
					st.set_normal(Vector3.DOWN)
					st.add_vertex(quad[v])
			prev = p
			wp = wd
	return st.commit()


func _moon() -> void:
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.66, 0.95)
	moon.light_energy = 1.1
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 40.0
	moon.rotation = Vector3(deg_to_rad(-68.0), deg_to_rad(rng.randf_range(0.0, 360.0)), 0)
	add_child(moon)


## A tree. Most of them have no collider: they stand in the thicket at the edge.
func _wtrunk(p: Vector3, r: float, hgt: float, collide := false) -> void:
	var key := "bark%d" % (rng.randi() % 2)
	var b := Basis.from_euler(Vector3(rng.randf_range(-0.04, 0.04), rng.randf() * TAU, rng.randf_range(-0.04, 0.04)))
	_wpush(key, Transform3D(b * Basis.from_scale(Vector3(r, hgt, r)), p + Vector3(0, hgt * 0.5 - 0.3, 0)))
	# flared roots
	_wpush(key, Transform3D(b * Basis.from_scale(Vector3(r * 1.7, 0.9, r * 1.7)), p + Vector3(0, 0.3, 0)))
	if collide:
		var sh := CylinderShape3D.new()
		sh.radius = r * 1.05
		sh.height = 4.0
		_collider(here, sh, p + Vector3(0, 2.0, 0))


## A clump of brush: s wide, hgt tall.
func _wbush(p: Vector3, s: float, hgt: float, shadow := true) -> void:
	# a few lumps, not one ball, so it reads as leaves and not a boulder
	var key := "leaf%d" % (rng.randi() % 2)
	for k in 4:
		var e := rng.randf_range(0.55, 0.8) if k > 0 else 1.0
		var off := Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6)) * s if k > 0 else Vector3.ZERO
		var hh := hgt * (e if k > 0 else 0.85)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4)))
		_wpush(key, Transform3D(b * Basis.from_scale(Vector3(s * 1.5 * e, hh * 1.1, s * 1.3 * e)), p + off + Vector3(0, hh * 0.42 + (hgt - hh) * 0.6, 0)), shadow)


func _wfern(p: Vector3, s: float) -> void:
	_wpush("fern", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), p), false)


func _decor_woods(i: int) -> void:
	_wkit()
	var a: Dictionary = plan.areas[i]
	var h: float = a["h"]
	var link: bool = plan.is_link(i)
	# the edges: trunks crowding in, brush at their feet and canopy over the top, so a wall reads as woods
	for w in _walls_of(i, 0.3):
		var n: Vector3 = w["n"]
		var along: Vector3 = w["along"]
		var span: float = w["len"]
		var x := -span * 0.5 + rng.randf_range(0.0, 0.8)
		while x < span * 0.5:
			var r := rng.randf_range(0.16, 0.48)
			var out := rng.randf_range(-0.25, 0.05)
			_wtrunk(w["mid"] + along * x + n * out, r, h + rng.randf_range(1.0, 5.0), r + out > 0.3)
			x += rng.randf_range(0.9, 2.1)
		x = -span * 0.5
		while x < span * 0.5:
			_wbush(w["mid"] + along * x + n * rng.randf_range(-0.2, 0.25), rng.randf_range(0.5, 1.1), rng.randf_range(0.5, 1.6))
			if rng.randf() < 0.5:
				_wfern(w["mid"] + along * (x + 0.4) + n * rng.randf_range(0.4, 0.9), rng.randf_range(0.6, 1.2))
			x += rng.randf_range(0.6, 1.3)
		x = -span * 0.5
		while x < span * 0.5:
			var s := rng.randf_range(1.8, 3.4)
			var at: Vector3 = w["mid"] + along * x + n * rng.randf_range(-0.6, 1.6) + Vector3(0, h + rng.randf_range(-2.5, 0.6), 0)
			_wpush("leaf%d" % (rng.randi() % 2), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.5, s * 0.65, s * 1.5)), at), false)
			x += rng.randf_range(1.4, 2.6)
	for q in plan.islands:
		if q["area"] != i:
			continue
		var r: Rect2i = q["rect"]
		var c := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
		match q["kind"]:
			"trunk":
				var rad := 0.3 + 0.1 * rng.randf() if r.size.x == 1 else rng.randf_range(0.6, 0.85)
				_wtrunk(c + Vector3(rng.randf_range(-0.1, 0.1), 0, rng.randf_range(-0.1, 0.1)), rad, h + rng.randf_range(1.0, 5.0), true)
				var s := rng.randf_range(2.0, 3.5)
				_wpush("leaf%d" % (rng.randi() % 2), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.5, s * 0.6, s * 1.5)), c + Vector3(0, h + rng.randf_range(-1.5, 1.5), 0)), false)
				for k in rng.randi_range(0, 3):
					_wfern(c + Vector3(rng.randf_range(-1.2, 1.2), 0, rng.randf_range(-1.2, 1.2)), rng.randf_range(0.5, 1.0))
				if rng.randf() < 0.3:
					for k in rng.randi_range(2, 5):
						var an := rng.randf() * TAU
						_shroom_model(c + Vector3(sin(an), 0, cos(an)) * (rad + 0.12), rng.randf_range(0.35, 0.8))
			"bush":
				# taller than you, so you can't see what's behind it
				for x in range(r.position.x, r.end.x):
					for y in range(r.position.y, r.end.y):
						_wbush(Vector3(x + 0.5, 0, y + 0.5), rng.randf_range(0.75, 1.0), rng.randf_range(1.8, 2.4))
				_collider(here, _shape_box(Vector3(r.size.x - 0.2, 2.0, r.size.y - 0.2)), c + Vector3(0, 1.0, 0))
			"log":
				_log(r)
			"giant":
				var neons := [Color(0.5, 0.08, 1.0), Color(0.08, 0.7, 1.0), Color(0.95, 0.12, 0.8), Color(0.35, 0.15, 1.0)]
				var neon: Color = neons[rng.randi() % neons.size()]
				_giant(c, r.size.x * rng.randf_range(0.26, 0.3), neon)
				for k in rng.randi_range(2, 5):
					_shroom_model(c + Vector3(rng.randf_range(-1.6, 1.6), 0, rng.randf_range(-1.6, 1.6)), rng.randf_range(0.6, 1.6))
				if rng.randf() < 0.5:
					var gl := OmniLight3D.new()
					gl.light_color = neon
					gl.light_energy = 0.0
					gl.omni_range = 11.0
					gl.position = c + Vector3(0, 3.0, 0)
					here.add_child(gl)
					high_lights.append([gl, 3.0])
	if a.has("creek"):
		_creek_water(i)
	# the floor: ferns, stones, and a few mushrooms at the foot of the trees
	var tiles := 0
	for q in a["rects"] + a["alcoves"]:
		tiles += q.get_area()
	for k in tiles / (4 if link else 3):
		var p := _any(i)
		if plan.lane.has(plan.at(p)) and rng.randf() < 0.7:
			continue
		_wfern(p, rng.randf_range(0.45, 1.0))
	for k in tiles / 25:
		var p := _any(i)
		var s := rng.randf_range(0.2, 0.55)
		_wpush("rock", Transform3D(Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)).scaled(Vector3(s * 1.4, s * 0.6, s)), p), false)
	for k in rng.randi_range(0, 2):
		var base := _wall_hug(i, 0.45)
		for j in rng.randi_range(2, 6):
			_shroom_model(base + Vector3(rng.randf_range(-0.35, 0.35), 0, rng.randf_range(-0.35, 0.35)), rng.randf_range(0.4, 1.1))
	_wflush()


## A fallen tree, waist high. You go round it or shoot over it.
func _log(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.15
	var rad := rng.randf_range(0.34, 0.46)
	var root := _long(r, Vector3(l, rad * 1.8, rad * 2.0))
	var lg := _cyl(rad * 0.9, rad, l, Vector3(0, rad * 0.88, 0), m["log"], false, root, 10)
	lg.rotation.z = PI * 0.5
	var moss := _sphere(0.5, 1.0, Vector3(rng.randf_range(-0.2, 0.2) * l, rad * 1.6, 0), m["moss"], root)
	moss.scale = Vector3(l * 0.55, 0.18, rad * 1.5)
	if rng.randf() < 0.6:
		var st := _cyl(0.05, 0.08, 0.7, Vector3(rng.randf_range(-0.35, 0.35) * l, rad * 1.5, 0), m["log"], false, root, 6)
		st.rotation = Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.6, 0.6))
	for k in rng.randi_range(0, 4):
		_shroom_model(Vector3(rng.randf_range(-0.45, 0.45) * l, rad * 1.65, rng.randf_range(-0.1, 0.1)), rng.randf_range(0.3, 0.6), root)


## Black water sober, a river of paint high.
func _creek_water(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var cr: Dictionary = a["creek"]
	var r: Rect2i = a["main"]
	var d: Vector2i = cr["d"]
	var across_x: bool = d.y != 0   # the creek runs along x when you came in along z
	var lo := float(r.position.x if across_x else r.position.y)
	var hi := float(r.end.x if across_x else r.end.y)
	var mid := float(cr["at"]) + 0.5
	var s := lo + 1.3
	while s < hi - 1.2:
		var wob := sin(s * 0.45) * 0.8
		var pm := PlaneMesh.new()
		var wide := rng.randf_range(2.2, 3.2)
		pm.size = Vector2(2.8, wide) if across_x else Vector2(wide, 2.8)
		pm.subdivide_width = 3
		pm.subdivide_depth = 3
		var p := Vector3(s, 0, mid + wob) if across_x else Vector3(mid + wob, 0, s)
		p.y = 0.012 + fmod(s, 3.0) * 0.003
		var wm := _mi(pm, p, m["water"])
		wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if rng.randf() < 0.6:
			var bank := Vector3(0, 0, 1) if across_x else Vector3(1, 0, 0)
			var e := rng.randf_range(0.25, 0.5)
			var rp := p + bank * (wide * 0.5 + 0.1) * (1.0 if rng.randf() < 0.5 else -1.0)
			_wpush("rock", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(e * 1.5, e * 0.7, e)), Vector3(rp.x, 0, rp.z)), false)
		s += 2.0


## No lamps out here. A campfire somebody left, a lantern on a hook, or just the moon.
func _woods_light(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	if plan.is_link(i) or i == 0:
		if i == 0:
			_lantern_post(area_center(i) + Vector3(2.5, 0, -2.0))
		return
	var roll := rng.randf()
	var fire := 0.5 if a["type"] in ["clearing", "hollow", "exit"] else 0.2
	if roll < fire:
		var p = _spot(i, 1.1)
		if p != null:
			_campfire(i, p)
			return
	if roll < fire + 0.45:
		_lantern_post(_wall_hug(i, 0.6))


func _campfire(i: int, p: Vector3) -> void:
	_solid(p, Vector2(0.7, 0.7))
	_collider(here, _shape_box(Vector3(1.2, 0.4, 1.2)), p + Vector3(0, 0.2, 0))
	for k in 9:
		var an := k * TAU / 9.0
		var e := rng.randf_range(0.18, 0.26)
		_box(Vector3(e * 1.3, e, e), p + Vector3(sin(an), 0, cos(an)) * 0.62 + Vector3(0, e * 0.4, 0), m["rock"], false).rotation.y = an + rng.randf_range(-0.3, 0.3)
	for k in 4:
		var st := _cyl(0.06, 0.07, 0.9, p + Vector3(0, 0.18, 0), m["log"], false, null, 6)
		st.rotation = Vector3(0, k * PI * 0.5 + 0.3, 1.25)
	_sphere(0.32, 0.18, p + Vector3(0, 0.05, 0), G.emat(Color(1.0, 0.35, 0.08), 3.0))
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.55, 0.22)
	l.light_energy = 3.2
	l.omni_range = 11.0
	l.shadow_enabled = true
	l.position = p + Vector3(0, 0.7, 0)
	l.set_meta("base", 3.2)
	here.add_child(l)
	fire_lights.append(l)
	# a log to sit on
	if rng.randf() < 0.7:
		var an := rng.randf() * TAU
		var sp := p + Vector3(sin(an), 0, cos(an)) * 1.9
		if _fits(i, sp, 0.6):
			var lg := _cyl(0.22, 0.24, 1.6, sp + Vector3(0, 0.22, 0), m["log"], false, null, 8)
			lg.rotation = Vector3(0, an, PI * 0.5)


## An old hurricane lantern hanging off a shepherd's hook.
func _lantern_post(p: Vector3) -> void:
	_cyl(0.025, 0.03, 2.3, p + Vector3(0, 1.15, 0), m["metal"])
	var arm := _cyl(0.02, 0.02, 0.45, p + Vector3(0.2, 2.28, 0), m["metal"])
	arm.rotation.z = PI * 0.5
	var at := p + Vector3(0.42, 1.98, 0)
	_cyl(0.07, 0.09, 0.22, at, G.emat(Color(1.0, 0.7, 0.35), 3.0))
	_cyl(0.1, 0.1, 0.04, at + Vector3(0, 0.13, 0), m["metal"])
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.68, 0.38)
	l.light_energy = 2.2
	l.omni_range = 9.0
	l.shadow_enabled = true
	l.position = at
	l.set_meta("base", 2.2)
	here.add_child(l)
	fire_lights.append(l)


## A short stake with a lantern on it, marking the trail on.
func _stake_lantern(p: Vector3) -> void:
	_cyl(0.035, 0.04, 1.15, p + Vector3(0, 0.57, 0), m["wood"])
	var at := p + Vector3(0, 1.28, 0)
	_cyl(0.06, 0.075, 0.18, at, G.emat(Color(1.0, 0.7, 0.35), 3.0))
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.68, 0.38)
	l.light_energy = 1.3
	l.omni_range = 6.5
	l.position = at
	l.set_meta("base", 1.3)
	here.add_child(l)
	fire_lights.append(l)


# ---------------------------------------------------------------- contents

const MOTH_CHANCE := {"basement": 0.15, "laundry": 0.45, "theater": 0.25, "woods": 0.4}

func _spawn_contents() -> void:
	for i in range(1, plan.areas.size() - 1):
		var a: Dictionary = plan.areas[i]
		if a["type"] == "door":
			continue
		if a["type"] == "hall":
			_hall_enemies(i)
			continue
		_room_enemies(i)
		_bear_traps(i)
		for k in maxi(1, roundi(_size_k(i))):
			var kinds := {"paint": 0.4, "shroom": 0.4, "ammo": 0.015}   # ammo basically never: go get your bullets back
			for q in kinds.keys():
				if rng.randf() < kinds[q]:
					var ps = _spot(i, 0.4, true)
					if ps != null:
						G.main.spawn_pickup(q, ps)


## Now and then a bear trap, open on the floor. Not in the first room, and more the deeper you go.
func _bear_traps(i: int) -> void:
	if i < 2 or theme == "cellar":
		return
	var n := 0
	for k in maxi(1, roundi(_size_k(i))):
		if rng.randf() < 0.25 + 0.05 * floor_num:
			n += 1
	for k in n:
		var p = _spot(i, 0.45, rng.randf() < 0.5)   # half of them right where you'd walk
		if p == null:
			continue
		var bt := BEAR_TRAP.new()
		bt.position = Vector3(p.x, 0.0, p.z)
		bt.rotation.y = rng.randf() * TAU
		here.add_child(bt)
		_reserve(i, _rect_at(p, 0.45))


## One waiting past a corner, or in a niche. Never a crowd: there's no room to dodge in here.
func _hall_enemies(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var left := 1 if floor_num < 5 else 2
	for r in a["alcoves"]:
		if left > 0 and rng.randf() < 0.6:
			var p = _spot(i, 0.45, true, r)
			if p != null:
				G.main.spawn_enemy(Enemy.Kind.RAT, p)
				left -= 1
	var rs: Array = a["rects"]
	for k in range(1, rs.size()):
		if left <= 0 or rng.randf() > 0.45:
			continue
		var before := Vector3(rs[k - 1].position.x + rs[k - 1].size.x * 0.5, 0, rs[k - 1].position.y + rs[k - 1].size.y * 0.5)
		var p = _hidden(i, before, rs[k])
		if p != null:
			G.main.spawn_enemy(Enemy.Kind.RAT, p)
			left -= 1


## Packs of rats tucked out of sight, with mushrooms covering the open floor.
func _room_enemies(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var r: Rect2i = plan.areas[i - 1]["rects"][-1]
	var door := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
	door += Vector3(a["in"].x * r.size.x, 0, a["in"].y * r.size.y) * 0.5 - Vector3(a["in"].x, 0, a["in"].y) * 0.6
	var area := 0
	for q in a["rects"] + a["alcoves"]:
		area += q.get_area()
	var left := clampi(roundi(area / 88.0 * (0.95 + 0.04 * floor_num) + rng.randf_range(-0.5, 0.8)), 1, 8)
	if area > 100 and rng.randf() < MOTH_CHANCE[theme]:
		var mp = _hidden(i, door, null)
		if mp != null:
			# a little swarm of two or three, roosting together
			for k in rng.randi_range(2, 3):
				G.main.spawn_enemy(Enemy.Kind.MOTH, mp + Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8)))
			left -= 2
	left -= _woods_animals(i, door)
	if i > 2 and theme != "woods" and rng.randf() < 0.12:
		var rp = _hidden(i, door, null)   # the odd raccoon indoors too
		if rp != null:
			G.main.spawn_enemy(Enemy.Kind.RACCOON, rp)
			left -= 1
	for k in roundi(left * rng.randf_range(0.2, 0.4)):
		var sp = _hidden(i, door, null)
		if sp != null:
			G.main.spawn_enemy(Enemy.Kind.SHROOM, sp)
			left -= 1
	while left > 0:
		var within = null
		if not a["alcoves"].is_empty() and rng.randf() < 0.45:
			within = a["alcoves"][rng.randi() % a["alcoves"].size()]
		var lair = _hidden(i, door, within)
		var pack := mini(left, rng.randi_range(1, 2 if floor_num < 3 else 3))
		left -= pack
		if lair == null:
			continue
		G.main.spawn_enemy(Enemy.Kind.RAT, lair)
		for k in pack - 1:
			for tries in 12:
				var p: Vector3 = lair + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
				if _fits(i, p, 0.4, true):
					_reserve(i, _rect_at(p, 0.4))
					G.main.spawn_enemy(Enemy.Kind.RAT, p)
					break


## Out in the woods: a raccoon's den, a deer at the far edge, an owl up a tree. Returns how many.
func _woods_animals(i: int, door: Vector3) -> int:
	if theme != "woods":
		return 0
	var n := 0
	if rng.randf() < 0.35:
		var rp = _hidden(i, door, null)
		if rp != null:
			G.main.spawn_enemy(Enemy.Kind.RACCOON, rp)
			n += 1
	if plan.areas[i]["type"] in ["clearing", "grove", "fungal", "creek"] and rng.randf() < 0.35:
		var best = null
		var bd := 0.0
		for k in 6:   # as far from where you come in as it can get
			var dp = _hidden(i, door, null)
			if dp != null and dp.distance_to(door) > bd:
				best = dp
				bd = dp.distance_to(door)
		if best != null:
			G.main.spawn_enemy(Enemy.Kind.DEER, best)
			n += 1
	if rng.randf() < 0.4 and _owl_perch(i):
		n += 1
	return n


## On a branch off one of the room's trees, or on top of a dead snag if there isn't one.
func _owl_perch(i: int) -> bool:
	var mid := area_center(i)
	var trunks: Array = plan.islands.filter(func(q): return q["area"] == i and q["kind"] == "trunk")
	var at: Vector3
	var face: Vector3
	if not trunks.is_empty():
		var r: Rect2i = trunks[rng.randi() % trunks.size()]["rect"]
		var c := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
		var out := (mid - c).normalized() if c.distance_to(mid) > 0.5 else Vector3(1, 0, 0)
		at = c + out * (r.size.x * 0.4 + 0.75) + Vector3(0, 3.3, 0)
		var br := _cyl(0.06, 0.1, r.size.x * 0.4 + 1.0, c + out * (r.size.x * 0.2 + 0.5) + Vector3(0, 3.22, 0), m["log"])
		br.basis = Basis(Vector3.UP, out, Vector3.UP.cross(out))   # lying along `out`
		face = out
	else:
		var sp = _spot(i, 0.5)
		if sp == null:
			return false
		_solid(sp, Vector2(0.4, 0.4))
		_cyl(0.18, 0.3, 3.3, sp + Vector3(0, 1.65, 0), m["log"], true, null, 8)
		at = sp + Vector3(0, 3.3, 0)
		face = (mid - sp).normalized()
	G.main.spawn_enemy(Enemy.Kind.OWL, at - Vector3(0, 0.1, 0))
	G.main.enemies[-1].rotation.y = atan2(-face.x, -face.z)
	return true


## A spot you can't see from `eye`: beside the doorway, behind a wall, past the corner.
func _hidden(i: int, eye: Vector3, within):
	var best = null
	var bs := -1.0
	for k in 24:
		var p := _any(i, within)
		if not _fits(i, p, 0.62, true):
			continue
		var d := p.distance_to(eye)
		var score := rng.randf_range(0.0, 1.5) + (2.0 if not plan.clear(eye, p, 0.1, true) else 0.0) - (3.0 if d < 2.5 else 0.0)
		if score > bs:
			best = p
			bs = score
	if best != null:
		_reserve(i, _rect_at(best, 0.6))
	return best
