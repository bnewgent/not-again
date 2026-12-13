extends Node3D
class_name Level
## Builds a floor from its plan (layout.gd) and dresses it per theme. The cellar is the boss arena.
const BEAR_TRAP := preload("res://scripts/bear_trap.gd")

const S := 16.0      # boss arena is 3 x 3 of these
const T := 0.5       # wall thickness
const LAYOUT := preload("res://scripts/layout.gd")
const SCREEN := preload("res://shaders/screen.gdshader")
const SWIRL := preload("res://shaders/swirl.gdshader")
const WATER := preload("res://shaders/water.gdshader")
const FUNGUS := preload("res://shaders/fungus.gdshader")
const BOSS := preload("res://scripts/boss.gd")
const LITHO := preload("res://shaders/litho.gdshader")
const LAP := 4.8         # one time round the Penrose stair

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
var sun: DirectionalLight3D
var fire_lights: Array = []   # campfires and lanterns, a soft flicker
var signs: Array = []
const SIGN_GAP := 3.0      # no two exit signs closer than this
var open := {}         # every tile you can walk to
var sealed := {}       # and the odd one you can't
var t := 0.0
var walk_tag := false  # colliders made while this is on are surfaces you can walk up (the house of stairs)
var tower := Rect2()   # inside of the Penrose stair, in plan space
var tower_laps := 0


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
	if theme in OPEN_SKY:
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
			"club":
				_decor_club(i)
			"carnival":
				_decor_carnival(i)
			"house":
				_decor_house(i)
			"woods":
				_decor_woods(i)
			"jungle":
				_decor_jungle(i)
			"escher":
				_decor_escher(i)
		if i > 0 and not plan.is_link(i) and floor_num > 1 and rng.randf() < 0.25:
			_intrusion(i)
	var d: Vector2i = plan.areas[last]["in"]
	if theme == "escher":
		_ceiling_exit(door, plan.areas[last]["h"])
	else:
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
	if theme == "jungle":   # see DAY_SKY in main.gd
		var day := clampf((G.fumes + G.trip) * 1.4, 0.0, 1.0)
		sun.light_energy = 2.1 * (1.0 - 0.8 * day)
		m["ray"].set_shader_parameter("strength", 0.075 * (1.0 - 0.6 * day))
	if theme == "club":
		_club_tick(delta)
	elif theme == "carnival":
		_carnival_tick(delta)
	elif theme == "house":
		_house_tick(delta)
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
	_fit(shelf)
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
		"carnival":
			# trodden dirt and sawdust, tent canvas, painted wood gone grey
			m["floor"] = G.neon_mat(Color(0.2, 0.16, 0.11), Color(1.0, 0.3, 0.6), 1.5, 0.0, 1.0, 0.95, 1.0)
			m["floor"].set_shader_parameter("blotch", 0.0)
			m["wall"] = ShaderMaterial.new()
			m["wall"].shader = preload("res://shaders/canvas.gdshader")
			m["ceil"] = m["wall"]
			m["door"] = G.neon_mat(Color(0.3, 0.22, 0.15), Color(1.0, 0.55, 0.15), 0.3, 0.0)
			m["light"] = Color(1.0, 0.72, 0.42)
			m["roof"] = ShaderMaterial.new()
			m["roof"].shader = m["wall"].shader
			m["roof"].set_shader_parameter("use_uv", 1.0)
			m["paint_r"] = G.neon_mat(Color(0.5, 0.08, 0.06), Color(1.0, 0.15, 0.45), 0.25, 0.0, 1.0, 0.7, 0.8)
			m["paint_c"] = G.neon_mat(Color(0.62, 0.57, 0.46), Color(0.2, 1.0, 0.8), 0.25, 0.0, 1.0, 0.7, 0.8)
			m["paint_y"] = G.neon_mat(Color(0.62, 0.45, 0.1), Color(1.0, 0.85, 0.1), 0.25, 0.0, 1.0, 0.6, 0.7)
			m["paint_b"] = G.neon_mat(Color(0.12, 0.2, 0.38), Color(0.3, 0.5, 1.0), 0.25, 0.0, 1.0, 0.6, 0.7)
			m["horse"] = G.neon_mat(Color(0.7, 0.67, 0.6), Color(1.0, 1.0, 1.0), 0.3, 0.0, 1.0, 0.8, 0.5)
			m["gold"] = G.neon_mat(Color(0.55, 0.42, 0.15), Color(1.0, 0.8, 0.2), 0.1, 0.0, 1.0, 0.3, 0.3, 0.8)
			m["iron"] = G.neon_mat(Color(0.2, 0.2, 0.21), Color(0.3, 0.6, 1.0), 0.2, 0.0, 1.0, 0.6, 0.6, 0.6)
			m["straw"] = G.neon_mat(Color(0.55, 0.45, 0.22), Color(1.0, 0.9, 0.2), 1.2, 0.0, 1.0, 0.8, 1.0)
			m["sawdust"] = G.neon_mat(Color(0.5, 0.4, 0.27), Color(1.0, 0.6, 0.2), 2.0, 0.0, 1.0, 0.9, 1.0)
			m["face"] = G.neon_mat(Color(0.82, 0.8, 0.74), Color(1.0, 1.0, 1.0), 0.15, 0.0, 1.0, 0.5, 0.6)
			m["bulb"] = G.emat(Color(1.0, 0.76, 0.42), 3.5)
			m["dead"] = G.neon_mat(Color(0.25, 0.24, 0.22), Color(1.0, 0.8, 0.4), 0.1, 0.0, 1.0, 0.2, 0.3)
			m["balloon"] = G.neon_mat(Color(0.55, 0.04, 0.05), Color(1.0, 0.1, 0.4), 0.2, 0.0, 1.0, 0.1, 0.25)
		"house":
			# floorboards, faded green damask paper, cracked plaster. high, it all comes alive
			m["floor"] = G.neon_mat(Color(0.2, 0.13, 0.08), Color(1.0, 0.45, 0.15), 1.2, 0.0, 1.0, 0.8, 0.7)
			m["wall"] = G.neon_mat(Color(0.17, 0.2, 0.15), Color(0.65, 0.2, 1.0), 1.4, 0.0, 1.0, 0.85, 0.95)
			m["wall"].set_shader_parameter("blotch", 0.3)
			m["ceil"] = G.neon_mat(Color(0.26, 0.25, 0.22), Color(0.2, 0.9, 1.0), 2.0, 0.0, 1.0, 0.9, 1.0)
			m["door"] = G.neon_mat(Color(0.18, 0.1, 0.06), Color(1.0, 0.5, 0.15), 0.3, 0.0)
			m["light"] = Color(1.0, 0.62, 0.3)
			m["panel"] = G.neon_mat(Color(0.13, 0.075, 0.045), Color(1.0, 0.35, 0.1), 0.6, 0.0, 1.0, 0.6, 0.55)
			m["sheet"] = G.neon_mat(Color(0.5, 0.48, 0.43), Color(0.75, 0.9, 1.0), 0.5, 0.0, 1.0, 0.85, 1.0)
			m["sheet"].set_shader_parameter("blotch", 0.0)
			m["velvet"] = G.neon_mat(Color(0.26, 0.04, 0.05), Color(1.0, 0.1, 0.4), 0.3, 0.0, 1.0, 0.6, 1.0)
			m["cloth"] = G.neon_mat(Color(0.55, 0.52, 0.45), Color(1.0, 1.0, 0.6), 0.4, 0.0, 1.0, 0.8, 1.0)
			m["cloth"].set_shader_parameter("blotch", 0.0)
			m["stone"] = G.neon_mat(Color(0.28, 0.27, 0.25), Color(0.4, 0.5, 1.0), 2.0, 0.0, 1.0, 0.9, 0.95)
			m["brass"] = G.neon_mat(Color(0.45, 0.33, 0.12), Color(1.0, 0.8, 0.2), 0.1, 0.0, 1.0, 0.5, 0.35, 0.8)
			m["gilt"] = G.neon_mat(Color(0.42, 0.32, 0.12), Color(1.0, 0.75, 0.15), 0.2, 0.0, 1.0, 0.6, 0.45, 0.7)
			m["iron"] = G.neon_mat(Color(0.12, 0.12, 0.12), Color(0.3, 0.6, 1.0), 0.2, 0.0, 1.0, 0.6, 0.6, 0.6)
			m["piano"] = G.neon_mat(Color(0.03, 0.025, 0.025), Color(1.0, 0.2, 0.7), 0.3, 0.0, 1.0, 0.4, 0.25, 0.2)
			m["china"] = G.neon_mat(Color(0.7, 0.68, 0.62), Color(0.4, 1.0, 1.0), 0.2, 0.0, 1.0, 0.5, 0.4)
			m["dial"] = G.neon_mat(Color(0.66, 0.62, 0.52), Color(1.0, 1.0, 0.6), 0.2, 0.0, 1.0, 0.7, 0.6)
			m["paper"] = G.neon_mat(Color(0.6, 0.56, 0.45), Color(1.0, 1.0, 0.5), 0.2, 0.0, 1.0, 0.6, 0.9)
			m["skin"] = G.neon_mat(Color(0.4, 0.33, 0.27), Color(1.0, 0.5, 0.6), 0.2, 0.0, 1.0, 0.6, 0.9)
			m["wax"] = G.neon_mat(Color(0.7, 0.66, 0.55), Color(1.0, 0.9, 0.6), 0.2, 0.0, 1.0, 0.5, 0.8)
			m["flame"] = G.emat(Color(1.0, 0.65, 0.25), 6.0)
			var mir := StandardMaterial3D.new()
			mir.albedo_color = Color(0.18, 0.19, 0.2)
			mir.metallic = 1.0
			mir.roughness = 0.25
			m["mirror"] = mir
			var gl := StandardMaterial3D.new()
			gl.albedo_color = Color(0.5, 0.55, 0.5, 0.3)
			gl.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gl.roughness = 0.05
			m["glass"] = gl
			var pane := StandardMaterial3D.new()   # night through old glass; the lightning sets it alight
			pane.albedo_color = Color(0.02, 0.025, 0.04)
			pane.emission_enabled = true
			pane.emission = Color(0.35, 0.42, 0.6)
			pane.emission_energy_multiplier = 0.25
			pane.roughness = 0.1
			m["pane"] = pane
			var spines := [Color(0.3, 0.07, 0.05), Color(0.08, 0.14, 0.09), Color(0.24, 0.18, 0.1), Color(0.1, 0.1, 0.18)]
			var glows := [Color(1.0, 0.2, 0.3), Color(0.2, 1.0, 0.5), Color(1.0, 0.7, 0.2), Color(0.4, 0.4, 1.0)]
			for k in 4:
				m["book%d" % k] = G.neon_mat(spines[k], glows[k], 0.3, 0.0, 1.0, 0.7, 0.9)
		"club":
			m["floor"] = G.neon_mat(Color(0.07, 0.065, 0.075), Color(1.0, 0.1, 0.7), 1.0, 0.0, 1.0, 0.4, 0.3)
			m["wall"] = G.neon_mat(Color(0.05, 0.045, 0.06), Color(0.45, 0.2, 1.0), 1.5, 0.0, 1.0, 0.5, 0.9)
			m["ceil"] = G.neon_mat(Color(0.02, 0.02, 0.025), Color(0.1, 0.9, 1.0), 2.0, 0.0, 1.0, 0.5, 0.9)
			m["door"] = G.neon_mat(Color(0.08, 0.08, 0.09), Color(1.0, 0.15, 0.6), 0.3, 0.0, 1.0, 0.3, 0.5, 0.6)
			m["light"] = Color(1.0, 0.3, 0.8)
			m["truss"] = G.neon_mat(Color(0.55, 0.56, 0.6), Color(0.2, 0.9, 1.0), 0.1, 0.0, 1.0, 0.1, 0.3, 0.9)
			m["speaker"] = G.neon_mat(Color(0.025, 0.025, 0.03), Color(0.6, 0.2, 1.0), 0.4, 0.0, 1.0, 0.3, 0.9)
			m["cone"] = G.neon_mat(Color(0.06, 0.06, 0.065), Color(1.0, 0.2, 0.6), 0.1, 0.0, 1.0, 0.2, 0.7)
			m["velvet"] = G.neon_mat(Color(0.28, 0.02, 0.07), Color(1.0, 0.1, 0.4), 0.3, 0.0, 1.0, 0.4, 1.0)
			m["bartop"] = G.neon_mat(Color(0.06, 0.05, 0.05), Color(1.0, 0.6, 0.2), 0.2, 0.0, 1.0, 0.2, 0.12, 0.3)
			m["chrome"] = G.neon_mat(Color(0.7, 0.7, 0.72), Color(1.0, 0.4, 0.85), 0.06, 0.0, 1.0, 0.1, 0.15, 1.0)
			m["uv"] = G.emat(Color(0.45, 0.15, 1.0), 4.0)
			m["led"] = ShaderMaterial.new()
			m["led"].shader = preload("res://shaders/dancefloor.gdshader")
			m["ledwall"] = ShaderMaterial.new()
			m["ledwall"].shader = preload("res://shaders/ledwall.gdshader")
			m["ball"] = ShaderMaterial.new()
			m["ball"].shader = preload("res://shaders/mirrorball.gdshader")
			beat_mats = [m["led"], m["ledwall"]]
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
			m["water"] = _water_mat(Color(0.02, 0.035, 0.04))
		"jungle":
			m["floor"] = G.neon_mat(Color(0.25, 0.19, 0.12), Color(1.0, 0.35, 0.5), 1.5, 0.0, 1.0, 0.95, 1.0)
			m["wall"] = G.neon_mat(Color(0.06, 0.09, 0.04), Color(0.1, 0.9, 0.5), 2.5, 0.0, 1.0, 1.0, 1.0)
			m["ceil"] = m["wall"]
			m["door"] = G.neon_mat(Color(0.32, 0.2, 0.11), Color(1.0, 0.55, 0.15), 0.3, 0.0)
			m["light"] = Color(1.0, 0.85, 0.5)
			m["bark0"] = _fungus(Color(0.36, 0.31, 0.24), Color(1.0, 0.3, 0.1), 0.7, 0.0)
			m["bark1"] = _fungus(Color(0.27, 0.26, 0.18), Color(1.0, 0.1, 0.6), 0.7, 0.0)
			m["fin0"] = m["bark0"]
			m["log"] = _fungus(Color(0.2, 0.15, 0.09), Color(1.0, 0.6, 0.1), 0.5, 0.0)
			for k in ["bark0", "bark1", "log"]:
				m[k].set_shader_parameter("glow", 0.55)
			m["leaf0"] = G.neon_mat(Color(0.13, 0.21, 0.07), Color(0.3, 1.0, 0.1), 0.9, 0.0, 1.0, 0.8, 1.0)
			m["leaf1"] = G.neon_mat(Color(0.09, 0.17, 0.07), Color(0.0, 1.0, 0.6), 0.9, 0.0, 1.0, 0.8, 1.0)
			m["leaf2"] = G.neon_mat(Color(0.1, 0.16, 0.06), Color(0.6, 1.0, 0.1), 1.2, 0.0, 1.0, 0.9, 1.0)   # the canopy
			m["fern"] = G.neon_mat(Color(0.15, 0.28, 0.06), Color(0.5, 1.0, 0.1), 0.4, 0.0, 1.0, 0.5, 0.8)
			m["broad0"] = G.neon_mat(Color(0.14, 0.26, 0.09), Color(0.1, 1.0, 0.4), 0.45, 0.0, 1.0, 0.4, 0.45)
			m["broad1"] = G.neon_mat(Color(0.25, 0.33, 0.12), Color(1.0, 0.9, 0.1), 0.45, 0.0, 1.0, 0.4, 0.45)
			m["palm0"] = G.neon_mat(Color(0.14, 0.25, 0.06), Color(0.1, 1.0, 0.8), 0.5, 0.0, 1.0, 0.5, 0.6)
			m["cane0"] = G.neon_mat(Color(0.3, 0.36, 0.1), Color(0.4, 1.0, 0.2), 0.45, 0.0, 1.0, 0.4, 0.5)
			m["cane1"] = G.neon_mat(Color(0.4, 0.36, 0.17), Color(1.0, 0.8, 0.1), 0.45, 0.0, 1.0, 0.4, 0.5)
			m["vine"] = G.neon_mat(Color(0.13, 0.15, 0.06), Color(1.0, 0.2, 0.8), 0.4, 0.0, 1.0, 0.7, 1.0)
			m["petal0"] = G.neon_mat(Color(0.6, 0.06, 0.04), Color(1.0, 0.1, 0.3), 0.2, 0.0, 1.0, 0.2, 0.5)
			m["petal1"] = G.neon_mat(Color(0.7, 0.35, 0.05), Color(1.0, 0.6, 0.0), 0.2, 0.0, 1.0, 0.2, 0.5)
			m["moss"] = G.neon_mat(Color(0.14, 0.22, 0.05), Color(0.3, 1.0, 0.3), 0.5, 0.0, 1.0, 0.9, 1.0)
			m["rock"] = G.neon_mat(Color(0.26, 0.26, 0.22), Color(0.5, 0.3, 1.0), 0.6, 0.0, 1.0, 0.8, 0.9)
			m["stone"] = G.neon_mat(Color(0.33, 0.33, 0.27), Color(0.2, 0.9, 1.0), 0.55, 0.0, 1.0, 0.95, 0.95)
			m["eye"] = G.neon_mat(Color(0.06, 0.06, 0.05), Color(1.0, 0.15, 0.1), 0.08, 0.0, 1.0, 0.3, 0.6)
			for k in ["floor", "wall", "leaf0", "leaf1", "leaf2", "fern", "broad0", "broad1", "palm0", "cane0", "cane1", "vine", "moss", "rock", "stone", "petal0", "petal1", "eye"]:
				m[k].set_shader_parameter("blotch", 0.0)
			m["water"] = _water_mat(Color(0.035, 0.05, 0.025))
			var ray := ShaderMaterial.new()
			ray.shader = BEAM
			ray.set_shader_parameter("color", Color(1.0, 0.93, 0.62))
			ray.set_shader_parameter("strength", 0.05)
			m["ray"] = ray
		"escher":
			m["floor"] = _litho(Color(0.7, 0.67, 0.6), 2.0, 0.5)
			m["wall"] = _litho(Color(0.8, 0.77, 0.7), 2.0, 0.55)
			m["ceil"] = _litho(Color(0.86, 0.84, 0.78), 0.0, 0.5)
			m["checks"] = _litho(Color(0.84, 0.82, 0.76), 0.0, 0.25, 1.0)
			m["stair"] = _litho(Color(0.84, 0.81, 0.74), 0.0, 0.6)
			m["door"] = _litho(Color(0.13, 0.12, 0.11), 0.0, 0.2)
			m["dark"] = _litho(Color(0.2, 0.18, 0.16), 0.0, 0.3)
			var black := StandardMaterial3D.new()
			black.albedo_color = Color(0.0, 0.0, 0.0)
			black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m["void"] = black
			m["light"] = Color(1.0, 0.96, 0.88)
	m["crate"] = G.neon_mat(Color(0.38, 0.24, 0.12), Color(1.0, 0.6, 0.1), 0.35, 0.0)
	m["pipe"] = G.neon_mat(Color(0.25, 0.27, 0.26), Color(0.2, 1.0, 0.7), 0.22, 0.0, 1.0, 0.3, 0.6)
	m["metal"] = G.neon_mat(Color(0.3, 0.31, 0.33), Color(0.3, 0.6, 1.0), 0.3, 0.0, 1.0, 0.3, 0.5)
	m["seat"] = G.neon_mat(Color(0.42, 0.05, 0.08), Color(1.0, 0.3, 0.6), 0.3, 0.0, 1.0, 0.6)
	m["seat_trip"] = G.neon_mat(Color(0.42, 0.05, 0.08), Color(0.3, 1.0, 0.3), 0.12, 0.0, 1.0, 0.6)
	m["wood"] = G.neon_mat(Color(0.3, 0.18, 0.1), Color(1.0, 0.5, 0.2), 0.5, 0.0)
	m["stem"] = G.neon_mat(Color(0.75, 0.7, 0.6), Color(1.0, 1.0, 1.0), 0.2, 0.0, 1.0, 0.3)


func _litho(paper: Color, block := 2.0, hatch := 0.55, check := 0.0) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = LITHO
	mat.set_shader_parameter("paper", paper)
	mat.set_shader_parameter("block", block)
	mat.set_shader_parameter("hatch", hatch)
	mat.set_shader_parameter("check", check)
	return mat


func _water_mat(real: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = WATER
	mat.set_shader_parameter("real_color", real)
	return mat


func _swirl_mat(real: Color, ragged: float, lift: float, rough: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SWIRL
	mat.set_shader_parameter("real_color", real)
	mat.set_shader_parameter("ragged", ragged)
	mat.set_shader_parameter("lift", lift)
	mat.set_shader_parameter("rough", rough)
	return mat


## Many copies of one mesh in one draw call.
func _multi(mesh: Mesh, mat: Material, xforms: Array, collide := false) -> MultiMeshInstance3D:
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
	if collide:
		_fit(mi)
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
	if walk_tag:
		sb.set_meta("walk", true)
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
		_fit(mi)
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
	root.set_meta("shroom", true)   # (decor: tests tell it from the furniture it grows on)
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
	walk_tag = theme == "escher"   # in the house of stairs every floor, wall and ceiling is somewhere to stand
	for i in plan.areas.size():
		var a: Dictionary = plan.areas[i]
		here = Node3D.new()
		add_child(here)
		parts.append(here)
		var fm: Material = m["checks"] if a["type"] == "mirror" else m["floor"]
		var cm: Material = m["checks"] if a["type"] == "mirror" else m["ceil"]
		var hole := _tower_rect(i)
		for r in a["rects"] + a["alcoves"]:
			var mid := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
			_box(Vector3(r.size.x, T, r.size.y), mid + Vector3(0, -T * 0.5, 0), fm)
			if not theme in OPEN_SKY:
				for c in _cut(r, hole):
					var cmid := Vector3(c.position.x + c.size.x * 0.5, 0, c.position.y + c.size.y * 0.5)
					_box(Vector3(c.size.x, T, c.size.y), cmid + Vector3(0, a["h"] + T * 0.5, 0), cm)
		_area_lights(i)
	for w in plan.walls:
		here = parts[w["area"]]
		_slab(w, 0.0, w["h"])
	for l in plan.lintels:
		here = parts[l["area"]]
		_slab(l, l["y0"], l["y1"])
	walk_tag = false
	if not theme in OPEN_SKY:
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
			var fr := Node3D.new()
			here.add_child(fr)
			for s in [-1.0, 1.0]:
				_box(Vector3(0.14, h, 0.14), mid + along * s * (w * 0.5 - 0.05) + Vector3(0, h * 0.5, 0), m["door"], false, fr)
			_box(Vector3(0.14, 0.14, 0.14) + along * (w - 0.14), mid + Vector3(0, h - 0.05, 0), m["door"], false, fr)
			_fit(fr)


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
		if theme == "carnival":
			# no lintel to hang it from: the exit sign is on a post beside the way on
			var sd := Vector3(absi(d.y), 0, absi(d.x)) * (r.size.x if d.y != 0 else r.size.y) * 0.5
			var post := mid - out * 0.6 + sd * (1.0 if rng.randf() < 0.5 else -1.0) * 1.15
			_cyl(0.06, 0.07, 2.6, post + Vector3(0, 1.3, 0), m["wood"], true, null, 6)
			_sign(post + Vector3(0, 2.4, 0) - out * 0.08, -out, "", 1.0)
			var sl := OmniLight3D.new()
			sl.light_color = Color(1.0, 0.16, 0.1)
			sl.light_energy = 1.4
			sl.omni_range = 5.0
			sl.position = post - out * 0.6 + Vector3(0, 2.3, 0)
			here.add_child(sl)
			continue
		if theme == "woods":
			# a lantern on a stake beside every trail on, none on the way back
			var side := Vector3(absi(d.y), 0, absi(d.x)) * (r.size.x if d.y != 0 else r.size.y) * 0.5
			_stake_lantern(mid - out * 0.6 + side * (1.0 if rng.randf() < 0.5 else -1.0) * 1.15)
			continue
		if theme == "jungle":   # a torch by every trail on
			var side := Vector3(absi(d.y), 0, absi(d.x)) * (r.size.x if d.y != 0 else r.size.y) * 0.5
			_torch(mid - out * 0.6 + side * (1.0 if rng.randf() < 0.5 else -1.0) * 1.15)
			continue
		var y := clampf(link["h"] + 0.32, 2.35, a["h"] - 0.2)
		_sign(mid - out * 0.12 + Vector3(0, y, 0), -out, "", 1.0)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.16, 0.1)
		l.light_energy = 1.6
		l.omni_range = 5.5
		l.position = mid - out * 0.9 + Vector3(0, y - 0.1, 0)
		here.add_child(l)
	if theme in ["basement", "woods", "jungle", "carnival", "house"]:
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
			if plan.areas[plan.tile[path[q]]]["type"] != "door" and plan.clear(plan.pos(path[k]), plan.pos(path[q]), 0.1, true) and _sign_room(plan.pos(path[q])):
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


## Far enough from every other sign (and the exit's own) to hang another here.
func _sign_room(p: Vector3) -> bool:
	if p.distance_to(plan.pos(plan.path[-1])) < SIGN_GAP:
		return false
	for g in signs:
		if Vector2(g["at"].x - p.x, g["at"].z - p.z).length() < SIGN_GAP:
			return false
	return true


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
	_box(Vector3(1.15, 0.36, 0.09), Vector3.ZERO, m["wood"] if theme in ["basement", "house"] else m["metal"], false, root)
	var red := G.emat(Color(1.0, 0.16, 0.1), 2.2)
	var label := Label3D.new()
	label.text = "DOWN" if theme in ["basement", "house"] else "EXIT"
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
	if theme == "jungle":
		_jungle_light(i)
		return
	if theme == "carnival":
		_carnival_light(i)
		return
	if theme == "house":
		_house_light(i)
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
	elif a["type"] == "dancefloor":
		return  # lit by its own rig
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
		"club":
			# pin spots set in the ceiling, each its own colour
			var lt: String = plan.areas[i]["type"]
			l.light_color = Color(1.0, 0.15, 0.2) if lt == "lounge" else Color(1.0, 0.6, 0.3) if lt == "bar" and rng.randf() < 0.6 else CLUB_COLS[rng.randi() % CLUB_COLS.size()]
			energy *= 1.5
			l.position = at + Vector3(0, h - 0.3, 0)
			glow = [_cyl(0.09, 0.09, 0.03, Vector3(at.x, h - 0.015, at.z), G.emat(l.light_color, 5.0), false, null, 10)]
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
	_multi(box, m["crate"], xf, true)


## A long piece of furniture along the rect, local X running down its length. (size is only a note
## of how big it is: _fit the root once it's built.)
func _long(r: Rect2i, size: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
	if r.size.y > r.size.x:
		root.rotation.y = PI * 0.5
	here.add_child(root)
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
	_multi(box, m["crate"], boxes, true)
	_multi(can, _paint_mat(), cans, true)
	_fit(root)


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
	_fit(root)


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
	_fit(root)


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
		_multi(km[0], km[1], parts[key], true)


func _heap(i: int, within) -> void:
	var spot = _spot(i, 0.7, false, within)   # never on the way through: a heap in a hall plugs it
	if spot == null:
		return
	_fit(_clothes(spot, rng.randf_range(0.8, 1.1), null))
	_solid(spot, Vector2(0.5, 0.5))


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
	_fit(root)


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
	_clothes(Vector3(-0.6, 0.93, 0), 0.6, root)
	if rng.randf() < 0.6:
		_clothes(Vector3(0.7, 0.93, 0.1), 0.45, root)
	# detergent jugs
	for k in rng.randi_range(0, 3):
		var jug := G.neon_mat(Color.from_hsv(float([0.0, 0.08, 0.6, 0.35][rng.randi() % 4]), 0.75, 0.6), Color(1, 0.4, 0.8), 0.2, 0.0, 1.0, 0.2, 0.4)
		_box(Vector3(0.14, 0.26, 0.1), Vector3(rng.randf_range(0.0, 1.1), 1.06, rng.randf_range(-0.45, 0.45)), jug, false, root).rotation.y = rng.randf() * TAU
	_fit(root)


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
	_fit(root)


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
	_fit(root)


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
	_fit(stick)


## A heap of somebody's laundry.
func _clothes(pos: Vector3, scl: float, parent: Node3D) -> Node3D:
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
	return root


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
	_fit(root)


func _shape_box(size: Vector3) -> BoxShape3D:
	var sh := BoxShape3D.new()
	sh.size = size
	return sh


## Every prop gets two sets of collision.
## Layer 16, SHOT: one exact shape per visible part, nothing more, for bullets and sight, so a shot
## through a sliver of a gap goes through. Tiny bits (LEDs, screws) and wires are left out.
## Layer 32, WALK: what you and the rats bump into, smoothed so nothing snags. Little things (cups,
## books, candles, trim) aren't there at all, so the top of a table is flat to your feet. Posts and legs
## are round. Everything else is the upright outline of the part with its corners cut off, and low parts
## reach down to the floor so there is nothing to catch a foot under.
## A part that moves (spinners, bobbers, ducks...) gets its own bodies under it, so its collision goes
## where it goes. Call once the prop is built.
func _fit(root: Node3D) -> void:
	var moving := {}
	for list in [spinners, sliders, bobbers, turners, swingers, gondolas, rockers, pendulums]:
		for e in list:
			moving[e[0]] = true
	var bodies := []
	var body := _fit_body(root)
	bodies.append(body)
	_fit_walk(root, root, Transform3D.IDENTITY, moving, body, bodies)
	for b in bodies:
		_walk_build(b)


var t_walk := 0   # usec spent on walking shapes and on the exact fit, for the build timing in tests
var t_fit := 0


## [exact body or null, walk parts, anchor]
func _fit_body(anchor: Node3D) -> Array:
	return [null, [], anchor]


func _fit_walk(n: Node, anchor: Node3D, xf: Transform3D, moving: Dictionary, body: Array, bodies: Array) -> void:
	if n is CollisionObject3D:
		return   # solid on its own already
	if n is MeshInstance3D and not n.get_children().any(func(c): return c is CollisionObject3D):
		_fit_mesh(n.mesh, xf, anchor, body)
	elif n is MultiMeshInstance3D and n.multimesh != null:
		var mm: MultiMesh = n.multimesh
		for k in mm.instance_count:
			_fit_mesh(mm.mesh, xf * mm.get_instance_transform(k), anchor, body)
	for c in n.get_children():
		if not c is Node3D:
			continue
		if moving.has(c):
			var nb := _fit_body(c)
			bodies.append(nb)
			_fit_walk(c, c, Transform3D.IDENTITY, moving, nb, bodies)
		else:
			_fit_walk(c, anchor, xf * c.transform, moving, body, bodies)


## Parts of the same mesh turned the same way (every seat in a cinema, every log in a pile) share
## their work and their shapes: only where they stand differs. Keyed by mesh and basis.
var part_cache := {}


## A mesh's corners, each once (get_faces gives every triangle's three). Kept per mesh.
var mesh_points := {}


func _mesh_points(mesh: Mesh) -> PackedVector3Array:
	var id := mesh.get_instance_id()
	if mesh_points.has(id):
		return mesh_points[id]
	# round primitives are read at 24 segments around for this: within 1% of the drawn surface, and a
	# fraction of the points (a default sphere is 4000 triangles, and a hull of all of them is slow)
	if mesh is CylinderMesh:
		# a cylinder or a cone is its two rims and nothing else
		var cm := mesh as CylinderMesh
		var segs := mini(cm.radial_segments, 24)
		var rim := PackedVector3Array()
		for i in segs:
			var an := TAU * i / segs
			var dir := Vector3(cos(an), 0, sin(an))
			if cm.top_radius > 0.0005:
				rim.append(dir * cm.top_radius + Vector3(0, cm.height * 0.5, 0))
			if cm.bottom_radius > 0.0005:
				rim.append(dir * cm.bottom_radius - Vector3(0, cm.height * 0.5, 0))
		if cm.top_radius <= 0.0005:
			rim.append(Vector3(0, cm.height * 0.5, 0))
		if cm.bottom_radius <= 0.0005:
			rim.append(Vector3(0, -cm.height * 0.5, 0))
		mesh_points[id] = rim
		return rim
	var src := mesh
	if (mesh is SphereMesh or mesh is CylinderMesh or mesh is CapsuleMesh) and mesh.radial_segments > 24:
		src = mesh.duplicate()
		src.radial_segments = 24
		src.rings = mini(src.rings, 12 if mesh is SphereMesh or mesh is CapsuleMesh else src.rings)
	var seen := {}
	var pts := PackedVector3Array()
	for v in src.get_faces():
		var k := v.snapped(Vector3.ONE * 0.002)
		if not seen.has(k):
			seen[k] = true
			pts.append(v)
	mesh_points[id] = pts
	return pts


func _part(mesh: Mesh, b: Basis) -> Dictionary:
	var key := hash([mesh.get_instance_id(), b.x, b.y, b.z])
	if part_cache.has(key):
		return part_cache[key]
	var info := {"key": key}
	part_cache[key] = info
	var sc := Vector3(b.x.length(), b.y.length(), b.z.length())
	var ext := mesh.get_aabb().size * sc
	var e := [ext.x, ext.y, ext.z]
	e.sort()
	info["skip"] = e[2] < 0.12 or e[1] < 0.015   # a speck or a wire
	info["walk"] = e[2] >= 0.45   # anything smaller isn't there to walk into
	if info["skip"]:
		return info
	var nx := b.x / sc.x
	var ny := b.y / sc.y
	var nz := b.z / sc.z
	var square := absf(nx.dot(ny)) < 0.001 and absf(nx.dot(nz)) < 0.001 and absf(ny.dot(nz)) < 0.001 and b.determinant() > 0.0
	info["basis"] = Basis(nx, ny, nz)
	var cm := mesh as CylinderMesh
	var sm := mesh as SphereMesh
	# the part's own points, turned but not placed
	var pts := PackedVector3Array()
	if mesh is BoxMesh:
		var h: Vector3 = (mesh as BoxMesh).size * 0.5
		for k in 8:
			pts.append(b * Vector3(h.x * (1 if k & 1 else -1), h.y * (1 if k & 2 else -1), h.z * (1 if k & 4 else -1)))
	else:
		for v in _mesh_points(mesh):
			pts.append(b * v)
	if square and mesh is BoxMesh:
		info["shape"] = _shape_box((mesh as BoxMesh).size * sc)
	elif square and cm != null and is_equal_approx(cm.top_radius, cm.bottom_radius) and is_equal_approx(sc.x, sc.z):
		info["shape"] = _cyl_shape(cm.top_radius * sc.x, cm.height * sc.y)
	elif square and sm != null and not sm.is_hemisphere and is_equal_approx(sm.height, sm.radius * 2.0) \
			and is_equal_approx(sc.x, sc.y) and is_equal_approx(sc.x, sc.z):
		var sp := SphereShape3D.new()
		sp.radius = sm.radius * sc.x
		info["shape"] = sp
	else:
		# anything else (cones, squashed lumps, tilted and stretched parts): the hull of its own vertices
		var cv := ConvexPolygonShape3D.new()
		cv.points = pts
		info["shape"] = cv
		info["basis"] = Basis()   # the points are turned already
	if not info["walk"]:
		return info
	# the upright outline, for walking
	var flat := PackedVector2Array()
	var y0 := INF
	var y1 := -INF
	for w in pts:
		flat.append(Vector2(w.x, w.z))
		y0 = minf(y0, w.y)
		y1 = maxf(y1, w.y)
	var hull := Geometry2D.convex_hull(flat)
	if hull.size() > 1 and hull[0].is_equal_approx(hull[hull.size() - 1]):
		hull.remove_at(hull.size() - 1)
	if hull.size() < 3:
		info["walk"] = false
		return info
	# narrowest and widest across (rotating calipers, by brute force: hulls are small)
	var narrow := INF
	var wide := 0.0
	for i in hull.size():
		var ed: Vector2 = hull[(i + 1) % hull.size()] - hull[i]
		if ed.length() < 1e-4:
			continue
		var nrm := Vector2(-ed.y, ed.x).normalized()
		var lo := INF
		var hi := -INF
		for q in hull:
			lo = minf(lo, q.dot(nrm))
			hi = maxf(hi, q.dot(nrm))
		narrow = minf(narrow, hi - lo)
		for q in hull:
			wide = maxf(wide, q.distance_to(hull[i]))
	var c := Vector2.ZERO
	for q in hull:
		c += q
	info.merge({"hull": hull, "y0": y0, "y1": y1, "narrow": narrow, "wide": wide, "centre": c / hull.size()})
	return info


func _fit_mesh(mesh: Mesh, xf: Transform3D, anchor: Node3D, body: Array) -> void:
	if mesh == null or mesh is QuadMesh or mesh is PlaneMesh:
		return
	var tf := Time.get_ticks_usec()
	var info := _part(mesh, xf.basis)
	if info["skip"]:
		return
	if body[0] == null:
		var sb := StaticBody3D.new()   # goes into the tree once it's full (_walk_build): adding shapes one by one to a body that's in already is slow
		sb.collision_layer = 16   # SHOT
		sb.collision_mask = 0
		body[0] = sb
	var cs := CollisionShape3D.new()
	cs.shape = info["shape"]
	cs.transform = Transform3D(info["basis"], xf.origin)
	body[0].add_child(cs)
	if info["walk"]:
		body[1].append([info, xf.origin])
	t_fit += Time.get_ticks_usec() - tf


## Build the walking shapes of a body from the parts noted for it.
var walk_cache := {}


func _walk_build(body: Array) -> void:
	if body[0] != null and not (body[0] as Node).is_inside_tree():
		(body[2] as Node3D).add_child(body[0])
	var parts: Array = body[1]
	if parts.is_empty():
		return
	var tw := Time.get_ticks_usec()
	var floor_y := INF
	for pt in parts:
		floor_y = minf(floor_y, pt[0]["y0"] + pt[1].y)
	var sb := StaticBody3D.new()
	sb.collision_layer = 32   # WALK
	sb.collision_mask = 0
	for pt in parts:
		var info: Dictionary = pt[0]
		var at: Vector3 = pt[1]
		var narrow: float = info["narrow"]
		var y1: float = info["y1"]
		var y0: float = info["y0"]
		if narrow < 0.1 and y1 - y0 < 1.2:
			continue   # trim, drapes, boards, frames on the wall: something to see and shoot, not to trip on
		if y0 + at.y - floor_y < 0.9:
			y0 = floor_y - at.y   # low parts go down to the floor: nothing under them to catch on
		var key := hash([info["key"], snappedf(y0, 0.01), snappedf(y1, 0.01)])
		var cs := CollisionShape3D.new()
		var round_ := float(info["wide"]) < 0.35
		if not walk_cache.has(key):
			if round_:
				# a post or a leg: round, so you slide off it
				walk_cache[key] = _cyl_shape(maxf(narrow * 0.5, 0.03), y1 - y0)
			else:
				# the outline with every corner cut, stood straight up
				var hull: PackedVector2Array = info["hull"]
				var cut := minf(0.12, narrow * 0.3)
				var pts := PackedVector3Array()
				var n := hull.size()
				for i in n:
					var p0: Vector2 = hull[i]
					var prev: Vector2 = hull[(i - 1 + n) % n]
					var next: Vector2 = hull[(i + 1) % n]
					var d := minf(cut, minf(p0.distance_to(prev), p0.distance_to(next)) * 0.45)
					for q in [p0 + (prev - p0).normalized() * d, p0 + (next - p0).normalized() * d]:
						pts.append(Vector3(q.x, y0, q.y))
						pts.append(Vector3(q.x, y1, q.y))
				var cv := ConvexPolygonShape3D.new()
				cv.points = pts
				walk_cache[key] = cv
		cs.shape = walk_cache[key]
		if round_:
			var c: Vector2 = info["centre"]
			cs.position = at + Vector3(c.x, (y0 + y1) * 0.5, c.y)
		else:
			cs.position = at
		sb.add_child(cs)
	(body[2] as Node3D).add_child(sb)
	t_walk += Time.get_ticks_usec() - tw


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
					_cyl(0.13, 0.16, h, w["mid"] + w["along"] * (k - (n - 1) * 0.5) * 0.3 + w["n"] * 0.03 + Vector3(0, h * 0.5, 0), m["seat"], true, null, 8)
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
				for s in row:
					var v := 1 if rng.randf() < 0.15 else 0
					seats[v].append(Transform3D(b, s + Vector3(0, 0.25, 0)))
					backs[v].append(Transform3D(b, s + b * Vector3(0, 0.8, 0.3)))
					if rng.randf() < 0.1:
						_fit(_shroom_model(s + Vector3(0, 0.48, 0), rng.randf_range(0.6, 1.1)))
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
		_multi(sb, m["seat_trip"] if v == 1 else m["seat"], seats[v], true)
		_multi(bb, m["seat_trip"] if v == 1 else m["seat"], backs[v], true)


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
			_box(Vector3(0.75, 0.45, 0.7), Vector3(0, 0.25, 0), m["seat_trip"], false, row)
			_box(Vector3(0.75, 0.85, 0.14), Vector3(0, 0.8, 0.3), m["seat_trip"], false, row)
			_shroom_model(Vector3(0, 0.48, 0), 1.2, row)
			_fit(row)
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
	_box(Vector3(1.38, 0.14, 0.18), Vector3(0, 2.37, 0), frame, true, root)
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
	var plain: bool = theme in ["basement", "cellar", "woods", "jungle", "carnival", "house"]
	_box(Vector3(1.08, 2.25, 0.05), Vector3(0.54, 1.13, 0), m["wood"] if plain else m["metal"], true, hinge)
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
var bush_body := []   # the body the lumps of the bush being built go into (see _fit_body)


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
	if theme != "jungle":
		return
	kit["broad"] = _frond_mesh(7, 8, 0.85, 1.0, 0.75, 0.19, 0.35, false)
	kit["palm"] = _frond_mesh(11, 14, 2.7, 0.9, 1.9, 0.34, 0.05, true)
	var cane := CylinderMesh.new()
	cane.top_radius = 0.05
	cane.bottom_radius = 0.05
	cane.height = 1.0
	cane.radial_segments = 7
	cane.rings = 8
	kit["cane"] = cane
	var vine := CylinderMesh.new()
	vine.top_radius = 0.022
	vine.bottom_radius = 0.014
	vine.height = 1.0
	vine.radial_segments = 5
	vine.rings = 4
	kit["vine"] = vine
	var fin := PrismMesh.new()
	fin.left_to_right = 0.0
	fin.size = Vector3(1.0, 1.0, 0.13)
	kit["fin"] = fin
	var petal := CylinderMesh.new()
	petal.top_radius = 0.0
	petal.bottom_radius = 0.06
	petal.height = 0.26
	petal.radial_segments = 5
	petal.rings = 1
	kit["petal"] = petal


## Long leaves out of one point: n of them, reaching out, rising by lift and drooping at the tip.
## `stalk` is how much of it is bare stem. Ragged makes every other bit narrow, like a palm.
func _frond_mesh(n: int, segs: int, reach: float, lift: float, droop: float, wide: float, stalk: float, ragged: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in n:
		var a := k * TAU / n + (0.25 if k % 2 == 0 else -0.1)
		var dir := Vector3(sin(a), 0, cos(a))
		var side := dir.cross(Vector3.UP).normalized()
		var long := reach * (0.8 + 0.1 * float(k % 4))
		var up := lift * (1.0 + 0.2 * float(k % 3))
		var prev := Vector3.ZERO
		var wp := 0.012
		for j in range(1, segs + 1):
			var f := float(j) / segs
			var p := dir * long * f + Vector3(0, up * sin(f * PI * 0.6) - droop * f * f * f, 0)
			var b := clampf((f - stalk) / (1.0 - stalk), 0.0, 1.0)
			var wd := maxf(0.012, sin(pow(b, 0.7) * PI) * wide)
			if ragged and j % 2 == 0:
				wd *= 0.45
			if j == segs:
				wd = 0.0
			var nrm := (p - prev).normalized().cross(-side).normalized()
			# creased down the middle: the edges sit a bit higher than the rib
			var e0 := nrm * wp * 0.35
			var e1 := nrm * wd * 0.35
			for tri in [[prev, p, prev + side * wp + e0], [prev + side * wp + e0, p, p + side * wd + e1], [prev, prev - side * wp + e0, p], [prev - side * wp + e0, p - side * wd + e1, p]]:
				for v in tri:
					st.set_normal(nrm)
					st.add_vertex(v)
				for v in [tri[0], tri[2], tri[1]]:
					st.set_normal(-nrm)
					st.add_vertex(v)
			prev = p
			wp = wd
	return st.commit()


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
	moon.light_color = Color(0.62, 0.72, 0.95)
	moon.light_energy = 2.2 if theme == "woods" else 0.7   # cloud over the carnival
	if theme == "jungle":   # no moon at all: the sun, through leaves
		moon.light_color = Color(1.0, 0.92, 0.68)
		moon.light_energy = 2.6
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 40.0
	moon.rotation = Vector3(deg_to_rad(-68.0), deg_to_rad(rng.randf_range(0.0, 360.0)), 0)
	add_child(moon)
	sun = moon


## A tree. Most of them have no collider: they stand in the thicket at the edge.
func _wtrunk(p: Vector3, r: float, hgt: float, collide := false) -> void:
	var key := "bark%d" % (rng.randi() % 2)
	var b := Basis.from_euler(Vector3(rng.randf_range(-0.04, 0.04), rng.randf() * TAU, rng.randf_range(-0.04, 0.04)))
	_wpush(key, Transform3D(b * Basis.from_scale(Vector3(r, hgt, r)), p + Vector3(0, hgt * 0.5 - 0.3, 0)))
	# flared roots
	_wpush(key, Transform3D(b * Basis.from_scale(Vector3(r * 1.7, 0.9, r * 1.7)), p + Vector3(0, 0.3, 0)))
	if collide:
		var body := _fit_body(here)
		for k in 2:
			var xf: Transform3D = wx[key][2][-1 - k]
			_fit_mesh(kit["bark"], xf, here, body)
		_walk_build(body)


## A clump of brush: s wide, hgt tall.
func _wbush(p: Vector3, s: float, hgt: float, shadow := true, collide := false) -> void:
	# a few lumps, not one ball, so it reads as leaves and not a boulder
	var key := "leaf%d" % (rng.randi() % 2)
	for k in 4:
		var e := rng.randf_range(0.55, 0.8) if k > 0 else 1.0
		var off := Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6)) * s if k > 0 else Vector3.ZERO
		var hh := hgt * (e if k > 0 else 0.85)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4)))
		var xf := Transform3D(b * Basis.from_scale(Vector3(s * 1.5 * e, hh * 1.1, s * 1.3 * e)), p + off + Vector3(0, hh * 0.42 + (hgt - hh) * 0.6, 0))
		_wpush(key, xf, shadow)
		if collide:
			if bush_body.is_empty():
				bush_body = _fit_body(here)
			_fit_mesh(kit["leaf"], xf, here, bush_body)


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
						_wbush(Vector3(x + 0.5, 0, y + 0.5), rng.randf_range(0.75, 1.0), rng.randf_range(1.8, 2.4), true, true)
				if not bush_body.is_empty():
					_walk_build(bush_body)
				bush_body = []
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
	_fit(root)


## Black water. High, the ripples light up.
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
	var fire := Node3D.new()
	here.add_child(fire)
	for k in 9:
		var an := k * TAU / 9.0
		var e := rng.randf_range(0.18, 0.26)
		_box(Vector3(e * 1.3, e, e), p + Vector3(sin(an), 0, cos(an)) * 0.62 + Vector3(0, e * 0.4, 0), m["rock"], false, fire).rotation.y = an + rng.randf_range(-0.3, 0.3)
	for k in 4:
		var st := _cyl(0.06, 0.07, 0.9, p + Vector3(0, 0.18, 0), m["log"], false, fire, 6)
		st.rotation = Vector3(0, k * PI * 0.5 + 0.3, 1.25)
	_sphere(0.32, 0.18, p + Vector3(0, 0.05, 0), G.emat(Color(1.0, 0.35, 0.08), 3.0), fire)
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
			var lg := _cyl(0.22, 0.24, 1.6, sp + Vector3(0, 0.22, 0), m["log"], false, fire, 8)
			lg.rotation = Vector3(0, an, PI * 0.5)
			_solid(sp, Vector2(0.6, 0.6))
	_fit(fire)


## An old hurricane lantern hanging off a shepherd's hook.
func _lantern_post(p: Vector3) -> void:
	_cyl(0.025, 0.03, 2.3, p + Vector3(0, 1.15, 0), m["metal"], true)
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
	_cyl(0.035, 0.04, 1.15, p + Vector3(0, 0.57, 0), m["wood"], true)
	var at := p + Vector3(0, 1.28, 0)
	_cyl(0.06, 0.075, 0.18, at, G.emat(Color(1.0, 0.7, 0.35), 3.0), true)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.68, 0.38)
	l.light_energy = 1.3
	l.omni_range = 6.5
	l.position = at
	l.set_meta("base", 1.3)
	here.add_child(l)
	fire_lights.append(l)


# ---------------------------------------------------------------- the jungle

## A tree with roots like walls. They're solid: you can stand behind one.
func _kapok(c: Vector3, rad: float, reach: float, hgt: float, collide: bool) -> void:
	_wtrunk(c, rad, hgt, collide)
	var body := _fit_body(here)
	var n := rng.randi_range(4, 6)
	var a0 := rng.randf() * TAU
	for k in n:
		var b := Basis(Vector3.UP, a0 + k * TAU / n + rng.randf_range(-0.2, 0.2))
		var up := rng.randf_range(1.3, 3.2)
		var out := reach * rng.randf_range(0.85, 1.0)
		var xf := Transform3D(b * Basis.from_scale(Vector3(out, up, 1.0)), c + b * Vector3(rad * 0.75 + out * 0.5, 0, 0) + Vector3(0, up * 0.5 - 0.03, 0))
		_wpush("fin0", xf)
		if collide:
			_fit_mesh(kit["fin"], xf, here, body)
	if collide:
		_walk_build(body)


func _palm(c: Vector3, collide: bool) -> void:
	var hgt := rng.randf_range(4.0, 7.5)
	var lean := Vector3(rng.randf_range(-0.12, 0.12), 1.0, rng.randf_range(-0.12, 0.12)).normalized()
	var q := Quaternion(Vector3.UP, lean)
	var r := rng.randf_range(0.13, 0.19)
	var xf := Transform3D(Basis(q) * Basis.from_scale(Vector3(r, hgt, r)), c + lean * (hgt * 0.5 - 0.1))
	_wpush("bark1", xf)
	if collide:
		var body := _fit_body(here)
		_fit_mesh(kit["bark"], xf, here, body)
		_walk_build(body)
	_wpush("palm0", Transform3D(Basis(q) * Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.15)), c + lean * (hgt - 0.15)))


## Canes a hand's breadth apart. Nobody gets through, but a bullet might.
func _bamboo(r: Rect2i, collide := true) -> void:
	var body := _fit_body(here)
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			for k in 7:
				var p := Vector3(x + (k % 3 + 0.5) / 3.0 + rng.randf_range(-0.1, 0.1), 0, y + (k / 3 + 0.5) / 3.0 + rng.randf_range(-0.1, 0.1))
				if k == 6:
					p.x = x + rng.randf_range(0.2, 0.8)
				_cane(p, body if collide else [])
	if collide:
		_walk_build(body)


func _cane(p: Vector3, body: Array) -> void:
	var hgt := rng.randf_range(5.5, 10.0)
	var w := rng.randf_range(0.7, 1.25)
	var b := Basis.from_euler(Vector3(rng.randf_range(-0.035, 0.035), rng.randf() * TAU, rng.randf_range(-0.035, 0.035)))
	var xf := Transform3D(b * Basis.from_scale(Vector3(w, hgt, w)), p + Vector3(0, hgt * 0.5 - 0.05, 0))
	_wpush("cane%d" % (0 if rng.randf() < 0.8 else 1), xf)
	if not body.is_empty():
		_fit_mesh(kit["cane"], xf, here, body)
	if rng.randf() < 0.5:
		_wpush("broad1", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(0.8, 0.5, 0.8)), p + Vector3(0, hgt * rng.randf_range(0.45, 0.95), 0)), false)


func _broad(p: Vector3, s: float) -> void:
	_wpush("broad%d" % (0 if rng.randf() < 0.7 else 1), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.2), s)), p), s > 1.3)
	if rng.randf() < 0.12:   # in flower
		var k := rng.randi() % 2
		for j in 3:
			_wpush("petal%d" % k, Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.7, 0.7), 0, rng.randf_range(-0.7, 0.7))).scaled(Vector3.ONE * s), p + Vector3(0, s * (0.75 + j * 0.13), 0)), false)


func _vine(p: Vector3, top: float, bottom: float) -> void:
	var l := top - bottom
	var b := Basis.from_euler(Vector3(rng.randf_range(-0.05, 0.05), rng.randf() * TAU, rng.randf_range(-0.05, 0.05)))
	_wpush("vine", Transform3D(b * Basis.from_scale(Vector3(rng.randf_range(0.8, 1.8), l, 1.0)), p + Vector3(0, bottom + l * 0.5, 0)), false)


func _canopy(at: Vector3, s: float) -> void:
	_wpush("leaf2", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.5, s * 0.55, s * 1.5)), at))


func _decor_jungle(i: int) -> void:
	_wkit()
	var a: Dictionary = plan.areas[i]
	var h: float = a["h"]
	var type: String = a["type"]
	# the edges: a wall of green
	for w in _walls_of(i, 0.3):
		var n: Vector3 = w["n"]
		var along: Vector3 = w["along"]
		var span: float = w["len"]
		var x := -span * 0.5 + rng.randf_range(0.2, 1.5)
		while x < span * 0.5:
			var at: Vector3 = w["mid"] + along * x
			if type == "bamboo" or rng.randf() < 0.15:
				for k in 5:
					_cane(at + along * rng.randf_range(-0.6, 0.6) - n * rng.randf_range(-0.05, 0.25), [])
				x += rng.randf_range(0.8, 1.4)
			elif type == "palms" and rng.randf() < 0.4:
				_palm(at - n * 0.1, false)
				x += rng.randf_range(1.2, 2.4)
			else:
				var r := rng.randf_range(0.25, 0.75)
				var out := rng.randf_range(-0.45, -0.1)
				_wtrunk(at + n * out, r, h + rng.randf_range(1.0, 4.0), r + out > 0.3)
				x += rng.randf_range(1.5, 3.2)
		x = -span * 0.5
		while x < span * 0.5:
			var at: Vector3 = w["mid"] + along * x
			_wbush(at + n * rng.randf_range(-0.3, 0.1), rng.randf_range(0.6, 1.2), rng.randf_range(0.8, 2.6))
			_broad(at + along * 0.3 + n * rng.randf_range(-0.1, 0.25), rng.randf_range(0.7, 1.3))
			if rng.randf() < 0.5:
				_wfern(at + along * 0.5 + n * rng.randf_range(0.4, 0.9), rng.randf_range(0.7, 1.4))
			if rng.randf() < 0.55:
				_vine(at + n * rng.randf_range(0.0, 0.4), h, rng.randf_range(2.4, 6.0))
			x += rng.randf_range(0.6, 1.2)
		x = -span * 0.5
		while x < span * 0.5:
			_canopy(w["mid"] + along * x + n * rng.randf_range(-0.6, 2.0) + Vector3(0, h + rng.randf_range(-2.0, 1.0), 0), rng.randf_range(1.6, 2.8))
			x += rng.randf_range(1.8, 3.2)
	for q in plan.islands:
		if q["area"] != i:
			continue
		var r: Rect2i = q["rect"]
		var c := Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
		match q["kind"]:
			"kapok":
				_kapok(c, rng.randf_range(0.6, 0.8), 0.85, h + rng.randf_range(2.0, 4.0), true)
				for k in 3:
					_canopy(c + Vector3(rng.randf_range(-2, 2), h + rng.randf_range(-1.0, 1.0), rng.randf_range(-2, 2)), rng.randf_range(2.5, 4.0))
				for k in rng.randi_range(2, 5):
					var an := rng.randf() * TAU
					_vine(c + Vector3(sin(an), 0, cos(an)) * rng.randf_range(0.8, 2.2), h, rng.randf_range(2.2, 6.0))
			"trunk":
				_wtrunk(c, rng.randf_range(0.3, 0.42), h + rng.randf_range(1.0, 4.0), true)
				_canopy(c + Vector3(0, h + rng.randf_range(-1.0, 1.0), 0), rng.randf_range(2.0, 3.2))
			"palm":
				_palm(c, true)
				for k in rng.randi_range(0, 2):
					_broad(c + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6)), rng.randf_range(0.6, 1.1))
			"bamboo":
				_bamboo(r)
			"bush":
				for x in range(r.position.x, r.end.x):
					for y in range(r.position.y, r.end.y):
						# you can see over them: they hide a rat, not the room
						_wbush(Vector3(x + 0.5, 0, y + 0.5), rng.randf_range(0.7, 0.95), rng.randf_range(0.9, 1.2), true, true)
						if rng.randf() < 0.5:
							_broad(Vector3(x + rng.randf(), rng.randf_range(0.1, 0.3), y + rng.randf()), rng.randf_range(0.7, 1.0))
				if not bush_body.is_empty():
					_walk_build(bush_body)
				bush_body = []
			"log":
				_log(r)
			"ruin":
				_ruin(r)
			"pillar":
				_pillar(c)
			"idol":
				_idol(c, a["in"])
	if a.has("creek"):
		_creek_water(i)
		_swamp(i)
	# underfoot
	var tiles := 0
	for q in a["rects"] + a["alcoves"]:
		tiles += q.get_area()
	for k in tiles / 5:   # knee high, and next to nothing on the trail
		var p := _any(i)
		var lane: bool = plan.lane.has(plan.at(p))
		if lane and rng.randf() < 0.85:
			continue
		if rng.randf() < 0.35:
			_broad(p, rng.randf_range(0.35, 0.5 if lane else 0.7))
		else:
			_wfern(p, rng.randf_range(0.5, 1.0))
	for k in tiles / 30:
		var p := _any(i)
		var s := rng.randf_range(0.2, 0.5)
		_wpush("rock", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.4, s * 0.6, s)), p), false)
	# overhead: patches of canopy with sky between, so the sun lands in pieces
	for k in tiles / 34:
		_canopy(_any(i) + Vector3(0, h + rng.randf_range(-0.8, 1.5), 0), rng.randf_range(1.6, 3.2))
	for k in tiles / 30:
		_vine(_any(i), h, rng.randf_range(3.4, 6.5))
	_wflush()


## What's left of a wall: big squared blocks, some gone, moss along the top.
func _ruin(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.1
	var root := _long(r, Vector3(l, 2.0, 0.8))
	var n := maxi(2, roundi(l / 0.95))
	var bw := l / n
	var tall := rng.randf_range(1.0, 4.2)
	for k in n:
		var x := -l * 0.5 + bw * (k + 0.5)
		var up := clampi(roundi(tall + rng.randf_range(-1.3, 1.0)), 1, 4)
		for j in up:
			var b := _box(Vector3(bw - 0.02, 0.56, 0.74), Vector3(x, 0.28 + j * 0.57, rng.randf_range(-0.03, 0.03)), m["stone"], false, root)
			if j == up - 1 and j > 0:
				b.rotation.y = rng.randf_range(-0.12, 0.12)
		if rng.randf() < 0.6:
			_sphere(0.5, 1.0, Vector3(x, up * 0.57, 0), m["moss"], root).scale = Vector3(bw * 0.95, 0.14, 0.8)
	_fit(root)
	if rng.randf() < 0.7:
		var at := root.transform * Vector3(rng.randf_range(-0.4, 0.4) * l, 0, 0.5)
		_broad(at, rng.randf_range(0.7, 1.2))


func _pillar(c: Vector3) -> void:
	var root := Node3D.new()
	root.position = c
	root.rotation.y = rng.randf() * TAU
	here.add_child(root)
	_box(Vector3(0.94, 0.22, 0.94), Vector3(0, 0.11, 0), m["stone"], false, root)
	var n := rng.randi_range(2, 7)
	for k in n:
		_cyl(0.33, 0.35, 0.58, Vector3(rng.randf_range(-0.02, 0.02), 0.22 + 0.3 + k * 0.59, rng.randf_range(-0.02, 0.02)), m["stone"], false, root, 12)
	if n >= 5:
		_box(Vector3(0.9, 0.24, 0.9), Vector3(0, 0.34 + n * 0.59, 0), m["stone"], false, root)
	else:
		_sphere(0.5, 1.0, Vector3(0, 0.22 + n * 0.59, 0), m["moss"], root).scale = Vector3(0.66, 0.16, 0.66)
	_fit(root)


## Somebody, a long time ago, carved a very big rat. It watches the way in.
func _idol(c: Vector3, d: Vector2i) -> void:
	var root := Node3D.new()
	root.position = c
	root.rotation.y = atan2(-d.x, -d.y) + rng.randf_range(-0.15, 0.15)   # +Z is its face
	here.add_child(root)
	var st: Material = m["stone"]
	_box(Vector3(2.7, 0.4, 2.7), Vector3(0, 0.2, 0), st, false, root)
	_box(Vector3(2.2, 0.35, 2.2), Vector3(0, 0.57, 0), st, false, root)
	_box(Vector3(1.45, 1.25, 1.1), Vector3(0, 1.4, -0.5), st, false, root)      # skull
	_box(Vector3(1.2, 0.2, 0.5), Vector3(0, 1.98, -0.1), st, false, root).rotation.x = 0.25     # brow
	_box(Vector3(1.05, 0.85, 0.6), Vector3(0, 1.28, 0.2), st, false, root)     # cheeks
	_box(Vector3(0.78, 0.6, 0.55), Vector3(0, 1.24, 0.68), st, false, root)
	_box(Vector3(0.5, 0.4, 0.5), Vector3(0, 1.22, 1.12), st, false, root)      # snout
	_box(Vector3(0.2, 0.14, 0.1), Vector3(0, 1.37, 1.38), m["eye"], false, root)
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.11, 0.34, 0.09), Vector3(sx * 0.065, 0.9, 1.27), st, false, root)   # teeth
		var ear := _cyl(0.3, 0.34, 0.16, Vector3(sx * 0.62, 2.1, -0.75), st, false, root, 16)
		ear.rotation = Vector3(PI * 0.5, 0, -sx * 0.25)
		var inner := _cyl(0.19, 0.19, 0.04, Vector3(sx * 0.62, 2.1, -0.66), m["eye"], false, root, 16)
		inner.rotation.x = PI * 0.5
		_sphere(0.12, 0.24, Vector3(sx * 0.5, 1.62, 0.42), m["eye"], root)
		for k in 3:   # whiskers, cut into the cheek
			_box(Vector3(0.03, 0.03, 0.4), Vector3(sx * 0.39, 1.12 + k * 0.11, 0.7), m["eye"], false, root).rotation.x = (1 - k) * 0.2
	var moss := _sphere(0.5, 1.0, Vector3(0.1, 2.02, -0.6), m["moss"], root)
	moss.scale = Vector3(1.25, 0.2, 0.9)
	_fit(root)
	for k in 5:
		var an := rng.randf() * TAU
		_broad(c + Vector3(sin(an), 0, cos(an)) * rng.randf_range(1.45, 1.8), rng.randf_range(0.5, 0.9))
	var gl := OmniLight3D.new()
	gl.light_color = Color(1.0, 0.15, 0.1)
	gl.light_energy = 0.0
	gl.omni_range = 8.0
	gl.position = root.transform * Vector3(0, 1.8, 1.8)
	here.add_child(gl)
	high_lights.append([gl, 2.5])


## More standing water either side of the creek, lily pads on it.
func _swamp(i: int) -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(4.2, 4.2)
	pm.subdivide_width = 4
	pm.subdivide_depth = 4
	for k in 26:
		var p := _any(i)
		if not _fits(i, p, 1.3, true):
			continue
		p.y = 0.022 + k * 0.002
		_mi(pm, p, m["water"]).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for j in rng.randi_range(3, 8):
			var an := rng.randf() * TAU
			var r := rng.randf_range(0.12, 0.3)
			var at := p + Vector3(sin(an), 0, cos(an)) * rng.randf_range(0.2, 1.3)
			at.y = 0.045
			_cyl(r, r, 0.012, at, m["broad0"], false, null, 11)
			if rng.randf() < 0.15:
				_wpush("petal%d" % (rng.randi() % 2), Transform3D(Basis.from_scale(Vector3(1.2, 0.5, 1.2)), at + Vector3(0, 0.06, 0)), false)


## Shafts of sun where there's a hole overhead.
func _jungle_light(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var n := 1 if plan.is_link(i) else clampi(roundi(a["main"].get_area() / 45.0), 2, 5)
	for k in n:
		if plan.is_link(i) and rng.randf() < 0.5:
			continue
		var p := _any(i)
		var top := p + Vector3(rng.randf_range(-1.5, 1.5), 12.0, rng.randf_range(-1.5, 1.5))
		var foot := p + (p - top).normalized() * 0.6
		var l := top.distance_to(foot)
		var cm := CylinderMesh.new()
		cm.top_radius = rng.randf_range(0.25, 0.5)
		cm.bottom_radius = cm.top_radius + 0.7
		cm.height = l
		cm.cap_top = false
		cm.cap_bottom = false
		var beam := _mi(cm, (top + foot) * 0.5, m["ray"])
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.basis = Basis(Quaternion(Vector3.UP, (top - p).normalized()))
		var sp := SpotLight3D.new()
		sp.light_color = Color(1.0, 0.9, 0.6)
		sp.light_energy = 7.0
		sp.spot_range = l + 2.0
		sp.spot_angle = 9.0
		sp.basis = Basis(Quaternion(Vector3.FORWARD, (p - top).normalized()))
		sp.position = top
		here.add_child(sp)


## A bamboo pole with a burning rag on it: this way on.
func _torch(p: Vector3) -> void:
	_cyl(0.035, 0.045, 1.7, p + Vector3(0, 0.85, 0), m["cane1"], true, null, 8)
	_cyl(0.075, 0.05, 0.2, p + Vector3(0, 1.75, 0), m["vine"], false, null, 8)
	_cyl(0.0, 0.07, 0.3, p + Vector3(0, 1.98, 0), G.emat(Color(1.0, 0.45, 0.1), 5.0), false, null, 7)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.55, 0.22)
	l.light_energy = 2.6
	l.omni_range = 7.5
	l.position = p + Vector3(0, 2.1, 0)
	l.set_meta("base", 2.6)
	here.add_child(l)
	fire_lights.append(l)


# ---------------------------------------------------------------- contents

const BAT_CHANCE := {"house": 0.45, "carnival": 0.3, "basement": 0.3, "laundry": 0.3, "club": 0.3, "theater": 0.4, "woods": 0.4, "jungle": 0.4, "escher": 0.35}

## How busy each area is, x0.5 to x2 its usual count: a random walk along the floor that
## drifts rather than jumps, so busy and quiet stretches come and go without any set pattern.
var heat: Array = []


func _roll_heat() -> void:
	heat.clear()
	var h := rng.randf_range(-0.6, 0.6)
	for i in plan.areas.size():
		h = clampf(h * 0.6 + rng.randf_range(-0.75, 0.75), -1.0, 1.0)
		heat.append(pow(2.0, h))


func _spawn_contents() -> void:
	_roll_heat()
	if theme == "jungle":   # one, for the whole floor, outside it
		G.main.spawn_enemy(Enemy.Kind.CAT, Vector3.ZERO)
	for i in range(1, plan.areas.size() - 1):
		var a: Dictionary = plan.areas[i]
		if a["type"] == "door":
			continue
		if a["type"] == "hall":
			_hall_enemies(i)
			continue
		_room_enemies(i)
		_pockets(i)
		_bear_traps(i)
		for k in maxi(1, roundi(_size_k(i))):
			var kinds := {"paint": 0.25, "shroom": 0.25, "ammo": 0.015}   # ammo basically never: go get your bullets back
			for q in kinds.keys():
				if rng.randf() < kinds[q]:
					var ps = _spot(i, 0.4, true)
					if ps != null:
						G.main.spawn_pickup(q, ps)


## A side room is worth the look: something to pick up in every one, and often something
## sat with it.
func _pockets(i: int) -> void:
	for r in plan.areas[i]["pockets"]:
		var ps = _spot(i, 0.4, true, r)
		if ps != null:
			G.main.spawn_pickup("paint" if rng.randf() < 0.55 else "shroom", ps)
		if rng.randf() < 0.4:
			var ep = _spot(i, 0.45, true, r)
			if ep != null:
				G.main.spawn_enemy(Enemy.Kind.RAT, ep)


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
	var hk: float = heat[i]
	for r in a["alcoves"]:
		if left > 0 and rng.randf() < minf(0.95, 0.6 * hk):
			var p = _spot(i, 0.45, true, r)
			if p != null:
				G.main.spawn_enemy(Enemy.Kind.RAT, p)
				left -= 1
	if rng.randf() < 0.12 * hk and not theme in OPEN_SKY:
		_bat(_bat_spot(i), false)
	var rs: Array = a["rects"]
	for k in range(1, rs.size()):
		if left <= 0 or rng.randf() > minf(0.9, 0.45 * hk):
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
	var usual := area / 88.0 * (0.95 + 0.04 * floor_num) + rng.randf_range(-0.5, 0.8)
	var left := clampi(roundi(usual * heat[i]), 1, 12)   # never an empty room
	left -= _bats(i, area)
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
		var lair = _lair(i, door, within)
		var pack := mini(left, rng.randi_range(1, 2 if floor_num < 3 else 3))
		left -= pack
		if lair == null:
			continue
		G.main.spawn_enemy(Enemy.Kind.RAT, lair)
		if left > 0 and rng.randf() < 0.25:   # a shroom covering the pack from a few metres off
			var sp = _beside(i, lair, 3.0, 5.0)
			if sp != null:
				G.main.spawn_enemy(Enemy.Kind.SHROOM, sp)
				left -= 1
		for k in pack - 1:
			for tries in 12:
				var p: Vector3 = lair + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
				if _fits(i, p, 0.4, true):
					_reserve(i, _rect_at(p, 0.4))
					G.main.spawn_enemy(Enemy.Kind.RAT, p)
					break


## Bats, never the same way twice: one on its own, a huddle of them, a few dotted about the whole
## ceiling, over the way out, or already up and flying about. Returns how much of the room's
## count they use up (they're small, so half each).
func _bats(i: int, area: int) -> int:
	if rng.randf() > BAT_CHANCE[theme] * clampf(heat[i], 0.7, 1.5):
		return 0
	var most := 2 if area < 60 else 3 if area < 110 else 5
	var n := 0
	var roll := rng.randf()
	if theme in OPEN_SKY or roll < 0.2:   # up and about
		n = rng.randi_range(1, mini(3, most))
		for k in n:
			_bat(_any(i) + Vector3(0, rng.randf_range(1.8, 2.8), 0), true)
	elif roll < 0.4:   # just the one
		n = 1
		_bat(_bat_spot(i), false)
	elif roll < 0.65:   # dotted about
		n = rng.randi_range(2, most)
		for k in n:
			_bat(_bat_spot(i), false)
	else:   # a huddle, now and then right over the way out
		n = rng.randi_range(2, most)
		var at: Vector3 = _bat_spot(i)
		if roll > 0.85:
			var d: Rect2i = plan.areas[i + 1]["rects"][0]
			var out := Vector3(d.position.x + d.size.x * 0.5, 0, d.position.y + d.size.y * 0.5)
			for tries in 30:
				var p := _any(i)
				if p.distance_to(out) < at.distance_to(out):
					at = p
		for k in n:
			var p := at + Vector3(rng.randf_range(-0.9, 0.9), 0, rng.randf_range(-0.9, 0.9))
			_bat(p if plan.area_at(p) == i else at, false)
	return ceili(n * 0.5)


func _bat_spot(i: int) -> Vector3:
	var p := _any(i)
	for tries in 12:
		if _fits(i, p, 0.4, true):
			break
		p = _any(i)
	return p


## One bat. Asleep, it finds the ceiling by itself, and what's on the floor under it gives it away.
func _bat(p: Vector3, up: bool) -> void:
	G.main.spawn_enemy(Enemy.Kind.BAT, p if up else Vector3(p.x, 2.0, p.z))
	if up:
		G.main.enemies[-1].fly = "prowl"
		return
	if not m.has("guano"):
		m["guano"] = G.neon_mat(Color(0.6, 0.58, 0.5), Color(0.6, 1.0, 0.3), 0.2, 0.0)
	for k in rng.randi_range(4, 8):
		var r := rng.randf_range(0.015, 0.055)
		_cyl(r, r, 0.008, Vector3(p.x + rng.randfn(0.0, 0.16), 0.006, p.z + rng.randfn(0.0, 0.16)), m["guano"], false, null, 7)


## Out in the woods: a raccoon's den, a deer at the far edge. In the jungle, marmosets up in the
## canopy. Returns how many.
func _woods_animals(i: int, door: Vector3) -> int:
	var n := 0
	if theme == "jungle" and plan.areas[i]["type"] in ["kapok", "bamboo", "ruins", "swamp", "palms"] and rng.randf() < 0.45:
		var mp = _hidden(i, door, null)
		if mp != null:
			G.main.spawn_enemy(Enemy.Kind.MARMOSET, mp)
			n += 1
	if theme != "woods":
		return n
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
	if plan.areas[i]["type"] in ["clearing", "grove", "fungal", "creek", "thicket"] and rng.randf() < 0.3:
		var mp = _hidden(i, door, null)
		if mp != null:
			G.main.spawn_enemy(Enemy.Kind.MARMOSET, mp)
			n += 1
	return n


## A spot you can't see from `eye`: beside the doorway, behind a wall, past the corner.
## Where a group waits: mostly out of sight of the door you come in by, but now and then
## right beside it (you walk into them), or just out in the open.
func _lair(i: int, door: Vector3, within):
	var r := rng.randf()
	if r < 0.18:
		var p = _beside(i, door, 2.5, 5.0)
		if p != null:
			return p
	elif r < 0.33:
		var p = _spot(i, 0.62, true, within)
		if p != null:
			return p
	return _hidden(i, door, within)


## A free spot in area i between near and far metres from `at`, or null.
func _beside(i: int, at: Vector3, near: float, far: float):
	for k in 24:
		var a := rng.randf() * TAU
		var p := at + Vector3(cos(a), 0, sin(a)) * rng.randf_range(near, far)
		p.y = 0.0
		if _fits(i, p, 0.62, true):
			_reserve(i, _rect_at(p, 0.6))
			return p
	return null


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


# ---------------------------------------------------------------- the club

const BEAM := preload("res://shaders/beam.gdshader")
const OPEN_SKY := ["woods", "jungle", "carnival"]
const CLUB_COLS := [Color(1.0, 0.1, 0.6), Color(0.15, 0.4, 1.0), Color(0.6, 0.15, 1.0), Color(0.1, 1.0, 0.8), Color(1.0, 0.45, 0.1)]
const NEON_WORDS := ["NOT AGAIN", "LAST CALL", "NO RE-ENTRY", "DRINK WATER", "OPEN", "VIP", "HYDRATE", "EXIT?"]
var beat_mats: Array = []   # shaders that keep time with the music
var movers: Array = []      # [pivot, phase, colour offset, beam material, spot, base energy]
var spinners: Array = []    # [node, radians per second]
var lasers: Array = []      # [pivot, [beam nodes], phase]
var floor_glows: Array = [] # [light, colour offset]
var dots_tex: ImageTexture


## A club at 3 a.m. Sober it is a real one: black walls, haze, and the only light is the rig,
## coloured and moving. The dance floor and the LED wall keep time with the music.
func _decor_club(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	for w in _walls_of(i, 1.0):
		if rng.randf() < (0.8 if plan.is_link(i) else 0.5):
			_uv_strip(w)
	for q in plan.islands:
		if q["area"] == i:
			if q["kind"] == "bar":
				_bar_counter(i, q["rect"])
			elif q["kind"] == "booth":
				_booth(q["rect"])
	match a["type"]:
		"dancefloor":
			_dancefloor(i)
		"bar":
			var ws := _walls_of(i, 3.5)
			ws.shuffle()
			for k in mini(2, ws.size()):
				_backbar(i, ws[k])
		"lounge":
			pass
	if not plan.is_link(i) and a["type"] != "start":
		var word: String = NEON_WORDS[rng.randi() % NEON_WORDS.size()]
		var ws := _walls_of(i, word.length() * 0.36 + 1.0)   # room for the whole word
		if not ws.is_empty() and rng.randf() < 0.7:
			_neon_word(ws[rng.randi() % ws.size()], word)
		_floor_trash(i)
	if rng.randf() < 0.3:
		_shroom_model(_wall_hug(i, 0.4), rng.randf_range(0.5, 1.0))


## A purple LED strip where the wall meets the floor.
func _uv_strip(w: Dictionary) -> void:
	var b := _box(Vector3(w["len"] - 0.2, 0.03, 0.03), w["mid"] + w["n"] * 0.03 + Vector3(0, 0.05, 0), m["uv"], false)
	b.rotation.y = atan2(w["n"].x, w["n"].z)
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _dancefloor(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var h: float = a["h"]
	var r: Rect2i = a["main"]
	var c := area_center(i)
	# the floor, lit from under
	var pm := PlaneMesh.new()
	pm.size = Vector2(r.size.x - 2, r.size.y - 2)
	var lf := _mi(pm, Vector3(c.x, 0.012, c.z), m["led"])
	lf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m["led"].set_shader_parameter("centre", Vector2(c.x, c.z))
	for k in 2:   # it lights the room a little, in whatever colour it's playing
		var gl := OmniLight3D.new()
		gl.position = c + Vector3((k - 0.5) * r.size.x * 0.4, 0.4, 0)
		gl.omni_range = maxf(r.size.x, r.size.y) * 0.6
		gl.light_energy = 0.9
		here.add_child(gl)
		floor_glows.append([gl, k * 2])
	# the stage goes against the far wall
	var d: Vector2i = a["in"]
	var ws := _walls_of(i, 6.0)
	ws.sort_custom(func(x, y): return x["n"].dot(-Vector3(d.x, 0, d.y)) * 10.0 + x["len"] > y["n"].dot(-Vector3(d.x, 0, d.y)) * 10.0 + y["len"])
	var n := -Vector3(d.x, 0, d.y)
	var along := Vector3(absf(n.z), 0, absf(n.x))
	if not ws.is_empty():
		n = ws[0]["n"]
		along = ws[0]["along"]
		_stage(i, ws[0])
	var depth := float(r.size.x if absf(n.x) > 0.5 else r.size.y)
	var width := float(r.size.y if absf(n.x) > 0.5 else r.size.x)
	var back := c - n * depth * 0.5
	# two trusses across the room, three moving heads on each
	for f in [0.35, 0.7]:
		var mid: Vector3 = back + n * depth * f
		mid.y = h - 0.7
		_truss(mid, along, width - 1.5)
		for k in 3:
			_mover(mid + along * (k - 1) * width * 0.3 + Vector3(0, -0.2, 0), h - 0.9)
	# the mirror ball, on a chain from the ceiling
	var bp := c + Vector3(0, h - 1.9, 0)
	_cyl(0.008, 0.008, 1.4, bp + Vector3(0, 1.15, 0), m["truss"], false, null, 4)
	var ball := _sphere(0.42, 0.84, bp, m["ball"])
	(ball.mesh as SphereMesh).radial_segments = 32
	(ball.mesh as SphereMesh).rings = 16
	spinners.append([ball, 0.5])
	var dots := OmniLight3D.new()
	dots.position = bp
	dots.light_projector = _dots_texture()
	dots.shadow_enabled = true
	dots.light_energy = 14.0
	dots.omni_range = maxf(width, depth) * 0.75
	dots.omni_attenuation = 0.4
	dots.light_color = Color(1.0, 0.95, 0.9)
	here.add_child(dots)
	spinners.append([dots, 0.5])
	var pin := SpotLight3D.new()   # the pin spot that makes it sparkle
	pin.position = bp + Vector3(0.5, 2.0, 0.5)
	pin.look_at_from_position(pin.position, bp)
	pin.spot_angle = 6.0
	pin.light_energy = 12.0
	pin.spot_range = 4.0
	here.add_child(pin)


## Specks of light all over: what a mirror ball throws.
func _dots_texture() -> ImageTexture:
	if dots_tex != null:
		return dots_tex
	var img := Image.create_empty(512, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color.BLACK)
	for k in 700:
		var p := Vector2i(rng.randi() % 512, 32 + rng.randi() % 224)
		var rad := rng.randi_range(1, 2)
		for x in range(-rad, rad + 1):
			for y in range(-rad, rad + 1):
				if x * x + y * y <= rad * rad:
					img.set_pixel((p.x + x + 512) % 512, clampi(p.y + y, 0, 255), Color.WHITE)
	dots_tex = ImageTexture.create_from_image(img)
	return dots_tex


## A square truss: four rails with rungs.
func _truss(mid: Vector3, along: Vector3, span: float) -> void:
	var b := Basis(Vector3.UP, atan2(along.x, along.z))
	var rods := []
	for ox in [-0.15, 0.15]:
		for oy in [-0.15, 0.15]:
			rods.append(Transform3D(b * Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3(1, span, 1)), mid + b * Vector3(ox, oy, 0)))
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.025
	cm.height = 1.0
	cm.radial_segments = 6
	_multi(cm, m["truss"], rods)
	var rungs := []
	var n := int(span / 0.5)
	for k in n:
		var z := (k - (n - 1) * 0.5) * 0.5
		for side in [-0.15, 0.15]:
			rungs.append(Transform3D(b.scaled(Vector3(0.3, 0.012, 0.012)), mid + b * Vector3(side * 0, side, z)))
			rungs.append(Transform3D(b * Basis(Vector3.FORWARD, PI * 0.5).scaled(Vector3(0.3, 0.012, 0.012)), mid + b * Vector3(side, 0, z)))
	var bx := BoxMesh.new()
	_multi(bx, m["truss"], rungs)
	for s in [-1.0, 1.0]:   # chains up to the ceiling
		_cyl(0.01, 0.01, 0.7, mid + along * s * span * 0.45 + Vector3(0, 0.5, 0), m["truss"], false, null, 4)


## A moving head: a housing on the truss, a narrow spot and the shaft it cuts through the haze.
func _mover(at: Vector3, reach: float) -> void:
	_box(Vector3(0.3, 0.25, 0.3), at, m["speaker"], false)
	var pivot := Node3D.new()
	pivot.position = at + Vector3(0, -0.2, 0)
	here.add_child(pivot)
	_sphere(0.16, 0.32, Vector3.ZERO, m["speaker"], pivot)
	var len := reach * 1.35
	var cm := CylinderMesh.new()
	cm.top_radius = 0.07
	cm.bottom_radius = len * 0.1
	cm.height = len
	cm.radial_segments = 16
	cm.cap_top = false
	cm.cap_bottom = false
	var bm := ShaderMaterial.new()
	bm.shader = BEAM
	var beam := _mi(cm, Vector3(0, -len * 0.5 - 0.1, 0), bm, pivot)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lens := _cyl(0.1, 0.1, 0.02, Vector3(0, -0.15, 0), G.emat(Color.WHITE, 6.0), false, pivot, 12)
	var sp := SpotLight3D.new()
	sp.rotation.x = -PI * 0.5
	sp.spot_angle = 11.0
	sp.spot_range = len + 2.0
	sp.light_energy = 9.0
	pivot.add_child(sp)
	movers.append([pivot, rng.randf() * TAU, rng.randi() % CLUB_COLS.size(), bm, sp, 9.0, lens])


## The DJ's stage: a riser against the wall, the booth on it, the LED wall behind, stacks either side,
## and the lasers.
func _stage(i: int, w: Dictionary) -> void:
	var n: Vector3 = w["n"]
	var along: Vector3 = w["along"]
	var h: float = plan.areas[i]["h"]
	var b := Basis(Vector3.UP, atan2(n.x, n.z))   # local +Z points out into the room
	var span := minf(w["len"] - 1.0, 9.0)
	# the riser, only if it doesn't get in the way of the route
	var dep := 0.0
	for try_dep in [3.0, 2.0]:
		var ok := true
		for k in range(-int(span * 0.5), int(span * 0.5) + 1):
			for dd in range(0, int(try_dep)):
				if not _fits(i, w["mid"] + n * (dd + 0.5) + along * k, 0.45):
					ok = false
		if ok:
			dep = try_dep
			break
	var root := Node3D.new()
	root.position = w["mid"]
	root.basis = b
	here.add_child(root)
	var wall_h := minf(h - 1.8, 4.2)
	var scr := QuadMesh.new()
	scr.size = Vector2(span, wall_h)
	_mi(scr, Vector3(0, 0.6 + wall_h * 0.5 + 0.3, 0.04), m["ledwall"], root)
	if dep <= 0.0:
		return
	_reserve(i, Rect2(minf(w["mid"].x, (w["mid"] + n * dep).x) - absf(along.x) * span * 0.5, minf(w["mid"].z, (w["mid"] + n * dep).z) - absf(along.z) * span * 0.5,
			absf(along.x) * span + absf(n.x) * dep, absf(along.z) * span + absf(n.z) * dep))
	_solid(w["mid"] + n * dep * 0.5, Vector2(absf(along.x) * span * 0.5 + absf(n.x) * dep * 0.5, absf(along.z) * span * 0.5 + absf(n.z) * dep * 0.5))
	_box(Vector3(span, 0.6, dep), Vector3(0, 0.3, dep * 0.5), m["speaker"], true, root)
	_box(Vector3(span, 0.04, 0.04), Vector3(0, 0.58, dep + 0.01), m["uv"], false, root)
	# the booth
	_box(Vector3(2.4, 1.1, 0.8), Vector3(0, 1.15, dep * 0.55), m["speaker"], false, root)
	_box(Vector3(2.5, 0.05, 0.9), Vector3(0, 1.72, dep * 0.55), m["bartop"], false, root)
	_box(Vector3(2.3, 0.06, 0.02), Vector3(0, 1.05, dep * 0.55 + 0.41), m["ledwall"], false, root)
	for s in [-0.75, 0.75]:
		_box(Vector3(0.55, 0.08, 0.45), Vector3(s, 1.78, dep * 0.55), m["chrome"], false, root)
		var plat := _cyl(0.18, 0.18, 0.02, Vector3(s, 1.83, dep * 0.55), G.neon_mat(Color(0.03, 0.03, 0.03), Color(1, 0.2, 0.7), 0.1, 0.0, 1.0, 0.1, 0.2), false, root, 20)
		_box(Vector3(0.02, 0.005, 0.15), Vector3(0, 0.012, 0.08), m["chrome"], false, plat)
		spinners.append([plat, 3.5])
	_box(Vector3(0.4, 0.1, 0.35), Vector3(0, 1.79, dep * 0.55), m["speaker"], false, root)
	_fit(root)   # the booth on the riser (the riser has its own)
	for k in 6:   # the mixer's little lights
		_box(Vector3(0.02, 0.01, 0.02), Vector3(-0.15 + k * 0.06, 1.85, dep * 0.55 + 0.1), G.emat(CLUB_COLS[k % CLUB_COLS.size()], 5.0), false, root)
	# the lasers come off the front of the booth
	var lp := Node3D.new()
	lp.position = Vector3(0, 1.9, dep * 0.55 + 0.4)
	root.add_child(lp)
	var beams := []
	var lm := G.emat(Color(0.05, 1.0, 0.15), 2.5)
	lm.albedo_color = Color(0.05, 1.0, 0.15)
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for k in 7:
		var holder := Node3D.new()
		holder.rotation = Vector3(-0.06 - 0.025 * absf(k - 3), (k - 3) * 0.16, 0)   # up over everyone's heads
		lp.add_child(holder)
		var bx := _box(Vector3(0.012, 0.012, 1.0), Vector3(0, 0, 0.5), lm, false, holder)
		bx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beams.append(holder)
	lasers.append([lp, beams, rng.randf() * TAU])
	# stacks either side of the stage, on the floor
	for s in [-1.0, 1.0]:
		var p: Vector3 = w["mid"] + along * s * (span * 0.5 + 0.7) + n * 0.6
		if _fits(i, p, 0.6):
			_reserve(i, _rect_at(p, 0.6))
			_solid(p, Vector2(0.6, 0.6))
			var st := Node3D.new()
			st.position = p
			st.basis = b
			here.add_child(st)
			for k in 2:
				_box(Vector3(1.1, 1.25, 0.9), Vector3(0, 0.63 + k * 1.28, 0), m["speaker"], false, st)
				var cone := _cyl(0.38 - k * 0.12, 0.38 - k * 0.12, 0.06, Vector3(0, 0.63 + k * 1.28, 0.45), m["cone"], false, st, 20)
				cone.rotation.x = PI * 0.5
				spinners.append([cone, 0.0])   # (its pump is done in _club_tick)
			_fit(st)


## A long bar: black front with a strip of light along the bottom, a polished top, glasses on it,
## stools along the customers' side.
func _bar_counter(i: int, r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.1
	var root := _long(r, Vector3(l, 1.1, 0.75))
	_box(Vector3(l, 1.05, 0.7), Vector3(0, 0.52, 0), m["speaker"], false, root)
	_box(Vector3(l + 0.1, 0.06, 0.85), Vector3(0, 1.08, 0), m["bartop"], false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(l - 0.1, 0.03, 0.03), Vector3(0, 0.08, s * 0.37), m["uv"], false, root)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.7, 0.85, 0.9, 0.35)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	for k in rng.randi_range(2, 5):
		_cyl(0.035, 0.03, 0.12, Vector3(rng.randf_range(-0.45, 0.45) * l, 1.17, rng.randf_range(-0.2, 0.2)), glass, false, root, 8)
	# low pendants over the bar
	for k in maxi(1, int(l / 2.5)):
		var p := Vector3((k - (maxi(1, int(l / 2.5)) - 1) * 0.5) * 2.5, 2.4, 0)
		var y_top: float = plan.areas[i]["h"]
		_cyl(0.006, 0.006, y_top - p.y, p + Vector3(0, (y_top - p.y) * 0.5, 0), m["chrome"], false, root, 4)
		_cyl(0.06, 0.18, 0.22, p, m["chrome"], false, root, 12)
		_cyl(0.05, 0.05, 0.02, p + Vector3(0, -0.11, 0), G.emat(Color(1.0, 0.75, 0.45), 5.0), false, root, 10)
		var pl := OmniLight3D.new()
		pl.position = p + Vector3(0, -0.2, 0)
		pl.light_color = Color(1.0, 0.7, 0.4)
		pl.light_energy = 1.6
		pl.omni_range = 4.0
		root.add_child(pl)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var n := int(l / 0.8)
	for k in n:
		var p := Vector3((k - (n - 1) * 0.5) * 0.8, 0, side * 0.75)
		_cyl(0.025, 0.025, 0.72, p + Vector3(0, 0.36, 0), m["chrome"], false, root, 6)
		_cyl(0.19, 0.19, 0.07, p + Vector3(0, 0.75, 0), m["velvet"], false, root, 12)
	_fit(root)


## Shelves of bottles against a wall, lit from behind.
func _backbar(i: int, w: Dictionary) -> void:
	var n: Vector3 = w["n"]
	var along: Vector3 = w["along"]
	var span := minf(w["len"] - 0.6, 5.0)
	for k in range(-int(span * 0.5), int(span * 0.5) + 1):
		if not _fits(i, w["mid"] + n * 0.35 + along * k, 0.3):
			return
	_reserve(i, _rect_at(w["mid"] + n * 0.2, 0.25))
	var root := Node3D.new()
	root.position = w["mid"]
	root.basis = Basis(Vector3.UP, atan2(n.x, n.z))
	here.add_child(root)
	var warm := rng.randf() < 0.6
	var back_col := Color(1.0, 0.55, 0.2) if warm else Color(0.2, 0.7, 1.0)
	_box(Vector3(span, 1.6, 0.04), Vector3(0, 1.75, 0.03), G.emat(back_col, 0.45), false, root)
	var bl := OmniLight3D.new()
	bl.position = Vector3(0, 1.8, 0.6)
	bl.light_color = back_col
	bl.light_energy = 1.0
	bl.omni_range = 4.5
	root.add_child(bl)
	_box(Vector3(span, 0.9, 0.45), Vector3(0, 0.45, 0.23), m["speaker"], true, root)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bottle := CylinderMesh.new()
	bottle.top_radius = 0.025
	bottle.bottom_radius = 0.045
	bottle.height = 0.3
	bottle.radial_segments = 8
	mm.mesh = bottle
	var xf := []
	var cols := []
	var glass_cols := [Color(0.35, 0.18, 0.05), Color(0.1, 0.35, 0.12), Color(0.8, 0.85, 0.9), Color(0.6, 0.1, 0.1), Color(0.15, 0.2, 0.5)]
	for shelf in 3:
		var y := 1.1 + shelf * 0.5
		_box(Vector3(span, 0.025, 0.26), Vector3(0, y, 0.15), m["chrome"], false, root)
		var x := -span * 0.5 + 0.1
		while x < span * 0.5 - 0.1:
			xf.append(Transform3D(Basis(), Vector3(x, y + 0.165, 0.15)))
			var gc: Color = glass_cols[rng.randi() % glass_cols.size()]
			gc.a = 0.85
			cols.append(gc)
			x += rng.randf_range(0.1, 0.18)
	mm.instance_count = xf.size()
	for k in xf.size():
		mm.set_instance_transform(k, xf[k])
		mm.set_instance_color(k, cols[k])
	var bmat := StandardMaterial3D.new()
	bmat.vertex_color_use_as_albedo = true
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.roughness = 0.1
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = bmat
	root.add_child(mi)
	_fit(root)


## A velvet booth, open on one side, a little table in it with a candle.
func _booth(r: Rect2i) -> void:
	var sx := float(r.size.x) - 0.1
	var sz := float(r.size.y) - 0.1
	var root := Node3D.new()
	root.position = Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)
	root.rotation.y = [0.0, PI][rng.randi() % 2]
	here.add_child(root)
	_box(Vector3(sx, 1.0, 0.25), Vector3(0, 0.5, -sz * 0.5 + 0.125), m["velvet"], false, root)
	_box(Vector3(sx - 0.5, 0.42, 0.55), Vector3(0, 0.21, -sz * 0.5 + 0.52), m["velvet"], false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.25, 1.0, sz - 0.25), Vector3(s * (sx * 0.5 - 0.125), 0.5, 0.125), m["velvet"], false, root)
		_box(Vector3(0.55, 0.42, sz - 0.8), Vector3(s * (sx * 0.5 - 0.52), 0.21, 0.4), m["velvet"], false, root)
	_cyl(0.05, 0.05, 0.68, Vector3(0, 0.34, 0.2), m["chrome"], false, root, 6)
	_cyl(0.42, 0.42, 0.04, Vector3(0, 0.7, 0.2), m["bartop"], false, root, 16)
	_cyl(0.03, 0.03, 0.06, Vector3(0, 0.75, 0.2), G.emat(Color(1.0, 0.5, 0.15), 3.0), false, root, 8)
	_fit(root)
	var fl := OmniLight3D.new()
	fl.position = Vector3(0, 0.95, 0.2)
	fl.light_color = Color(1.0, 0.55, 0.2)
	fl.light_energy = 0.8
	fl.omni_range = 2.5
	fl.set_meta("base", 0.8)
	root.add_child(fl)
	fire_lights.append(fl)


## Neon words on a wall.
func _neon_word(w: Dictionary, text: String) -> void:
	var col: Color = CLUB_COLS[rng.randi() % CLUB_COLS.size()]
	var lb := Label3D.new()
	lb.text = text
	lb.font_size = 110
	lb.pixel_size = 0.005
	lb.shaded = false
	lb.double_sided = false
	lb.modulate = col * 3.0
	lb.outline_size = 28
	lb.outline_modulate = Color(col.r, col.g, col.b, 0.35)
	lb.position = w["mid"] + w["n"] * 0.05 + Vector3(0, 2.4 if plan.areas[w["area"]]["h"] > 3.5 else 2.0, 0)
	lb.rotation.y = atan2(w["n"].x, w["n"].z)
	here.add_child(lb)
	var gl := OmniLight3D.new()
	gl.position = lb.position + w["n"] * 0.6
	gl.light_color = col
	gl.light_energy = 1.2
	gl.omni_range = 4.0
	here.add_child(gl)


## Cups, glowsticks and the odd flyer.
func _floor_trash(i: int) -> void:
	var red := G.neon_mat(Color(0.55, 0.05, 0.05), Color(1.0, 0.3, 0.3), 0.1, 0.0, 1.0, 0.3, 0.4)
	for k in rng.randi_range(3, 9):
		var p := _any(i)
		var cup := _cyl(0.045, 0.035, 0.11, p + Vector3(0, 0.055, 0), red, false, null, 8)
		if rng.randf() < 0.7:
			cup.rotation = Vector3(PI * 0.5, rng.randf() * TAU, 0)
			cup.position.y = 0.045
	for k in rng.randi_range(2, 6):
		var stick := _cyl(0.008, 0.008, 0.15, _any(i) + Vector3(0, 0.01, 0), G.emat(CLUB_COLS[rng.randi() % CLUB_COLS.size()], 4.0), false, null, 6)
		stick.rotation = Vector3(PI * 0.5, rng.randf() * TAU, 0)


func _club_tick(delta: float) -> void:
	var beat: float = G.main.mus.beats() if G.main != null and G.main.mus != null else t * 2.0
	var ph := fmod(beat, 1.0)
	var bar := floori(beat / 4.0)
	var kick := exp(-ph * 5.0)
	var hi := clampf(G.fumes + G.trip * 0.7, 0.0, 1.0)
	for mt in beat_mats:
		mt.set_shader_parameter("beat", beat)
	var sp := 1.0 + hi * 1.5
	for mv in movers:
		var p: Node3D = mv[0]
		var phs: float = mv[1]
		p.rotation.x = sin(t * 0.55 * sp + phs) * 0.75
		p.rotation.z = sin(t * 0.4 * sp + phs * 1.7) * 0.75
		var col: Color = CLUB_COLS[(bar + mv[2]) % CLUB_COLS.size()]
		mv[3].set_shader_parameter("color", col)
		var s: SpotLight3D = mv[4]
		s.light_color = col
		var strobe := 1.0
		if hi > 0.4 and int(beat * 4.0) % 2 == 0:
			strobe = 0.1   # high, they strobe on the 16ths
		s.light_energy = mv[5] * (0.55 + 0.45 * kick) * strobe
		mv[3].set_shader_parameter("strength", 0.25 * (0.6 + 0.4 * kick) * strobe)
	for sn in spinners:
		var nd: Node3D = sn[0]
		if sn[1] == 0.0:
			nd.scale = Vector3.ONE * (1.0 + kick * 0.12)   # a woofer, pumping
		else:
			nd.rotate_y(delta * sn[1] * (1.0 + hi))
	for lz in lasers:
		var lp: Node3D = lz[0]
		var on := bar % 4 != 1 or hi > 0.3
		lp.visible = on
		if not on:
			continue
		lp.rotation.y = sin(t * 0.8 * sp + lz[2]) * 0.6
		lp.rotation.x = sin(t * 0.37 * sp) * 0.06
		var space := get_world_3d().direct_space_state
		for hd in lz[1]:
			var hn: Node3D = hd
			var from := hn.global_position
			var dir := hn.global_basis.z.normalized()
			var q := PhysicsRayQueryParameters3D.create(from, from + dir * 30.0, 1 | 16)
			var res := space.intersect_ray(q)
			hn.scale = Vector3(1, 1, (from.distance_to(res["position"]) if not res.is_empty() else 30.0))
	for fg in floor_glows:
		var gl: OmniLight3D = fg[0]
		gl.light_color = CLUB_COLS[(bar + fg[1]) % CLUB_COLS.size()]
		gl.light_energy = 0.5 + 0.7 * kick


# ---------------------------------------------------------------- the carnival

const STALL_WORDS := ["EVERYONE WINS", "NO REFUNDS", "TRY AGAIN", "STEP RIGHT UP", "3 FOR $1", "YOU AGAIN?", "WINNER"]
const CART_WORDS := ["POPCORN", "CORN DOGS", "COTTON CANDY", "FUNNEL CAKE", "LEMONADE"]
var turners: Array = []    # [node, axis, radians per second]: the carousel, the wheel
var bobbers: Array = []    # [node, base y, phase, height]: horses, balloons
var gondolas: Array = []   # [cab, wheel]: kept hanging level as the wheel turns
var swingers: Array = []   # [node, phase]: the trapeze
var sliders: Array = []    # [node, span, speed]: shooting gallery ducks
static var waltz: AudioStreamWAV


## A carnival, closed for the night and not empty. Sober: a real one, filthy canvas, half the bulbs
## dead, the merry-go-round still turning with nobody on it. High: the seams in the canvas burn.
func _decor_carnival(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	for q in plan.islands:
		if q["area"] == i:
			if q["kind"] == "hay":
				_hay(q["rect"])
			elif q["kind"] == "cart":
				_food_cart(q["rect"])
	match a["type"]:
		"midway":
			_midway(i)
		"carousel":
			_carousel(i)
		"bigtop":
			_bigtop(i)
		"lot":
			_ferris_wheel(i)
	if not plan.is_link(i):
		for k in rng.randi_range(0, 2):
			_balloon(_any(i))
		if rng.randf() < 0.35:
			var ws := _walls_of(i, 2.0)
			if not ws.is_empty():
				_clown_board(i, ws[rng.randi() % ws.size()])
		_litter(i)
	if rng.randf() < 0.3:
		_shroom_model(_wall_hug(i, 0.4), rng.randf_range(0.5, 1.0))


## Lights for an area that its set pieces don't already light: string lights zigzagging across
## halls, a lamp on a pole in the small rooms.
func _carnival_light(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	if plan.is_link(i):
		for r in a["rects"]:
			if maxi(r.size.x, r.size.y) >= 4:
				_zigzag_lights(r, 3.9, 1)
		return
	if a["type"] in ["start", "exit", "closet"]:
		for k in (2 if a["type"] != "closet" else 1):
			var p = _spot(i, 0.4)
			if p != null:
				_pole_lamp(p)


## Zigzag of string lights across a rect, wall to wall, the long way.
func _zigzag_lights(r: Rect2i, y: float, lamps: int) -> void:
	var along_x := r.size.x >= r.size.y
	var length := float(r.size.x if along_x else r.size.y)
	var w := float(r.size.y if along_x else r.size.x)
	var pts: Array[Vector3] = []
	var k := 0
	var d := 1.0
	while d < length - 0.5:
		var side := -0.5 if k % 2 == 0 else 0.5
		if along_x:
			pts.append(Vector3(r.position.x + d, y, r.position.y + w * 0.5 + side * (w - 0.1)))
		else:
			pts.append(Vector3(r.position.x + w * 0.5 + side * (w - 0.1), y, r.position.y + d))
		d += rng.randf_range(2.6, 3.6)
		k += 1
	var every := maxi(1, (pts.size() - 1) / maxi(1, lamps))
	for j in pts.size() - 1:
		_string_lights(pts[j], pts[j + 1], 0.45, 1 if j % every == 0 else 0)


## A sagging wire of bulbs from a to b. Some are dead. lamps: how many of them really light anything.
func _string_lights(a: Vector3, b: Vector3, sag: float, lamps: int) -> void:
	var n := maxi(3, int(a.distance_to(b) / 0.5))
	var pts: Array[Vector3] = []
	for k in n + 1:
		var t0 := float(k) / n
		pts.append(a.lerp(b, t0) - Vector3(0, sag * 4.0 * t0 * (1.0 - t0), 0))
	var wire := []
	var lit := []
	var dead := []
	for k in n:
		wire.append(_seg_xform(pts[k], pts[k + 1], 0.012))
		if k > 0:
			var bx := Transform3D(Basis().scaled(Vector3(1, 1.3, 1)), pts[k] + Vector3(0, -0.07, 0))
			if rng.randf() < 0.22:
				dead.append(bx)
			else:
				lit.append(bx)
	var w := _multi(_unit_cyl(4), m["iron"], wire)
	if w != null:
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for g in [[lit, m["bulb"]], [dead, m["dead"]]]:
		var mi := _multi(_bulb_mesh(0.045), g[1], g[0])
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for k in lamps:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.72, 0.42)
		l.light_energy = 1.5
		l.omni_range = 7.5
		l.position = pts[n / 2] + Vector3(0, -0.3, 0)
		l.set_meta("base", 1.5)
		here.add_child(l)
		if rng.randf() < 0.25:
			flicker_lights.append(l)


func _unit_cyl(segs: int) -> CylinderMesh:
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = segs
	cm.rings = 1
	return cm


func _bulb_mesh(r: float) -> SphereMesh:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 8
	sm.rings = 4
	return sm


## A transform that stretches a unit cylinder from p to q.
func _seg_xform(p: Vector3, q: Vector3, r: float) -> Transform3D:
	var d := q - p
	var y := d.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	return Transform3D(Basis(x * r, y * d.length(), z * r), (p + q) * 0.5)


## A wooden pole with a bare bulb on an arm.
func _pole_lamp(p: Vector3) -> void:
	_solid(p, Vector2(0.15, 0.15))
	_cyl(0.07, 0.09, 3.8, p + Vector3(0, 1.9, 0), m["wood"], true, null, 6)
	_box(Vector3(0.7, 0.06, 0.06), p + Vector3(0.3, 3.7, 0), m["wood"])
	_cyl(0.004, 0.004, 0.3, p + Vector3(0.6, 3.55, 0), m["iron"], false, null, 4)
	_sphere(0.07, 0.14, p + Vector3(0.6, 3.36, 0), m["bulb"])
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.72, 0.42)
	l.light_energy = 2.4
	l.omni_range = 10.0
	l.shadow_enabled = true
	l.position = p + Vector3(0.6, 3.2, 0)
	l.set_meta("base", 2.4)
	here.add_child(l)
	if rng.randf() < 0.3:
		flicker_lights.append(l)


## Is the floor clear in front of wall w, span long, depth deep, centred `off` along it?
func _wall_clear(i: int, w: Dictionary, off: float, span: float, depth: float) -> bool:
	var n: Vector3 = w["n"]
	var along: Vector3 = w["along"]
	var mid: Vector3 = w["mid"]
	var x := -span * 0.5 + 0.45
	while x <= span * 0.5 - 0.45 + 0.01:
		var y := 0.45
		while y <= depth - 0.45 + 0.01:
			if not _fits(i, mid + along * (off + x) + n * y, 0.44):
				return false
			y += 0.8
		x += 0.8
	return true


func _claim_wall(i: int, w: Dictionary, off: float, span: float, depth: float) -> void:
	var n: Vector3 = w["n"]
	var along: Vector3 = w["along"]
	var c: Vector3 = w["mid"] + along * off + n * depth * 0.5
	var half := Vector2(absf(along.x) * span * 0.5 + absf(n.x) * depth * 0.5, absf(along.z) * span * 0.5 + absf(n.z) * depth * 0.5)
	_reserve(i, Rect2(c.x - half.x, c.z - half.y, half.x * 2.0, half.y * 2.0))
	_solid(c, half)


## Put a node _multi made under another parent (its transforms are then in that parent's space).
func _move_under(n: Node3D, parent: Node3D) -> void:
	if n == null:
		return
	n.get_parent().remove_child(n)
	parent.add_child(n)


# ---------------------------------------------------------------- midway

func _midway(i: int) -> void:
	var r: Rect2i = plan.areas[i]["main"]
	for w in _walls_of(i, 3.6):
		var wl: float = w["len"]
		var off := -wl * 0.5 + 1.8
		while off <= wl * 0.5 - 1.8:
			if rng.randf() < 0.85 and _wall_clear(i, w, off, 3.0, 1.6):
				_claim_wall(i, w, off, 3.0, 1.6)
				_stall(w, off)
				off += 3.6
			else:
				off += 1.0
	_zigzag_lights(r, 4.3, 3)


## A game stall against the canvas: counter, posts, a striped awning with a scalloped edge, a bulb,
## prizes hanging by their necks, and the game.
func _stall(w: Dictionary, off: float) -> void:
	var n: Vector3 = w["n"]
	var root := Node3D.new()
	root.position = w["mid"] + w["along"] * off
	root.basis = Basis(Vector3.UP, atan2(n.x, n.z))   # +Z out into the room
	here.add_child(root)
	var pa: Material = [m["paint_r"], m["paint_b"], m["paint_y"]][rng.randi() % 3]
	_box(Vector3(3.0, 1.0, 0.45), Vector3(0, 0.5, 1.35), pa, false, root)
	_box(Vector3(3.1, 0.06, 0.55), Vector3(0, 1.03, 1.35), m["wood"], false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.1, 2.9, 0.1), Vector3(s * 1.45, 1.45, 1.5), m["wood"], false, root)
	# the awning, stripe by stripe
	var ns := 6
	for k in ns:
		var st := _box(Vector3(3.2 / ns, 0.04, 1.9), Vector3(-1.6 + (k + 0.5) * 3.2 / ns, 3.05, 1.0), m["paint_r"] if k % 2 == 0 else m["paint_c"], false, root)
		st.rotation.x = 0.28
	for k in 8:
		var sc := _cyl(0.2, 0.2, 0.03, Vector3(-1.4 + k * 0.4, 2.72, 1.95), m["paint_r"] if k % 2 == 0 else m["paint_c"], false, root, 10)
		sc.rotation.x = PI * 0.5
	var lb := Label3D.new()
	lb.text = STALL_WORDS[rng.randi() % STALL_WORDS.size()]
	lb.font_size = 64
	lb.pixel_size = 0.005
	lb.modulate = Color(0.95, 0.85, 0.55)
	lb.outline_modulate = Color(0.2, 0.05, 0.02)
	lb.outline_size = 12
	lb.position = Vector3(0, 2.45, 1.98)
	root.add_child(lb)
	_cyl(0.004, 0.004, 0.4, Vector3(0, 2.6, 1.0), m["iron"], false, root, 4)
	var dead := rng.randf() < 0.2
	_sphere(0.07, 0.14, Vector3(0, 2.36, 1.0), m["dead"] if dead else m["bulb"], root)
	if not dead:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.7, 0.4)
		l.light_energy = 1.8
		l.omni_range = 6.0
		l.shadow_enabled = rng.randf() < 0.35
		l.position = Vector3(0, 2.2, 1.2)
		l.set_meta("base", 1.8)
		root.add_child(l)
		if rng.randf() < 0.25:
			flicker_lights.append(l)
	# prizes: stuffed bears hung by the neck along a bar
	_cyl(0.02, 0.02, 2.8, Vector3(0, 2.4, 0.3), m["iron"], false, root, 6).rotation.z = PI * 0.5
	var furs := [Color(0.55, 0.35, 0.2), Color(0.6, 0.15, 0.25), Color(0.25, 0.4, 0.6), Color(0.55, 0.55, 0.2), Color(0.5, 0.48, 0.45)]
	for k in rng.randi_range(4, 7):
		var x := -1.2 + k * 0.4
		var f: Color = furs[rng.randi() % furs.size()]
		var fm := G.neon_mat(f, Color.from_hsv(f.h, 0.9, 1.0), 0.3, 0.0, 1.0, 0.6, 1.0)
		var bear := Node3D.new()
		bear.position = Vector3(x, 2.2, 0.3)
		bear.rotation.z = rng.randf_range(-0.15, 0.15)
		root.add_child(bear)
		_cyl(0.004, 0.004, 0.2, Vector3(0, 0.1, 0), m["iron"], false, bear, 4)
		_sphere(0.09, 0.18, Vector3(0, -0.06, 0), fm, bear)
		_sphere(0.12, 0.26, Vector3(0, -0.28, 0), fm, bear)
		for s in [-1.0, 1.0]:
			_sphere(0.035, 0.07, Vector3(s * 0.07, 0.02, 0), fm, bear)
			_cyl(0.035, 0.03, 0.18, Vector3(s * 0.05, -0.48, 0), fm, false, bear, 6)
			_box(Vector3(0.02, 0.02, 0.01), Vector3(s * 0.03, -0.05, 0.085), _black_mat(), false, bear)
	# the game
	match rng.randi() % 3:
		0:   # milk bottles
			for row in 3:
				for k in 3 - row:
					_cyl(0.05, 0.07, 0.24, Vector3(-0.15 + k * 0.15 + row * 0.075, 1.18 + row * 0.24, 1.35), m["face"], false, root, 8)
		1:   # a shooting gallery: tin ducks going along a track
			_box(Vector3(2.8, 0.05, 0.08), Vector3(0, 1.4, 0.6), m["iron"], false, root)
			for k in 5:
				var duck := Node3D.new()
				duck.position = Vector3(-1.2 + k * 0.6, 1.55, 0.6)
				root.add_child(duck)
				_box(Vector3(0.22, 0.14, 0.03), Vector3.ZERO, m["paint_y"], false, duck)
				_box(Vector3(0.09, 0.1, 0.03), Vector3(0.1, 0.1, 0), m["paint_y"], false, duck)
				sliders.append([duck, 1.4, 0.5])
		2:   # a clown's head with its mouth open: throw the ball in
			var face := _cyl(0.75, 0.75, 0.06, Vector3(0, 1.85, 0.25), m["face"], false, root, 20)
			face.rotation.x = PI * 0.5
			_sphere(0.1, 0.2, Vector3(0, 1.9, 0.33), m["paint_r"], root)
			for s in [-1.0, 1.0]:
				var e := _cyl(0.1, 0.1, 0.02, Vector3(s * 0.25, 2.12, 0.29), _black_mat(), false, root, 10)
				e.rotation.x = PI * 0.5
				_sphere(0.22, 0.3, Vector3(s * 0.75, 2.2, 0.25), m["paint_r"], root)   # tufts of hair
			var mouth := _cyl(0.24, 0.24, 0.02, Vector3(0, 1.55, 0.29), _black_mat(), false, root, 14)
			mouth.rotation.x = PI * 0.5
			mouth.scale = Vector3(1.4, 1, 0.8)
	_fit(root)


func _black_mat() -> Material:
	if not m.has("black"):
		m["black"] = G.neon_mat(Color(0.02, 0.02, 0.02), Color(1.0, 0.1, 0.4), 0.1, 0.0, 1.0, 0.1, 0.4)
	return m["black"]


# ---------------------------------------------------------------- carousel

func _carousel(i: int) -> void:
	var r: Rect2i = plan.areas[i]["main"]
	var c := area_center(i)
	var big := clampf(minf(r.size.x, r.size.y) * 0.5 - 3.2, 3.0, 5.0)
	if not _fits(i, c, big, true):
		big = 3.0
		if not _fits(i, c, big, true):
			_zigzag_lights(r, 4.3, 3)
			return
	_reserve(i, _rect_at(c, big + 0.3))
	_solid(c, Vector2(big, big))
	var root := Node3D.new()
	root.position = c
	here.add_child(root)
	_cyl(big + 0.25, big + 0.3, 0.3, Vector3(0, 0.15, 0), m["paint_b"], false, root, 32)
	var spin := Node3D.new()
	root.add_child(spin)
	turners.append([spin, Vector3.UP, 0.32])
	_cyl(big, big, 0.12, Vector3(0, 0.36, 0), m["wood"], false, spin, 32)
	# the middle: gold and mirrors
	_cyl(0.95, 0.95, 3.3, Vector3(0, 2.0, 0), m["gold"], false, spin, 12)
	var mirror := StandardMaterial3D.new()
	mirror.albedo_color = Color(0.6, 0.6, 0.62)
	mirror.metallic = 1.0
	mirror.roughness = 0.12
	for k in 6:
		var ang := k * TAU / 6.0
		var pn := _box(Vector3(0.7, 1.4, 0.03), Vector3(sin(ang) * 0.97, 2.1, cos(ang) * 0.97), mirror, false, spin)
		pn.rotation.y = ang
	# canopy: a striped cone, a scalloped edge, a ring of bulbs (a lot of them dead)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.2
	cone.bottom_radius = big + 0.5
	cone.height = 1.5
	cone.radial_segments = 32
	cone.cap_bottom = false
	var roof := m["roof"].duplicate() as ShaderMaterial
	roof.set_shader_parameter("stripes", 32.0)
	_mi(cone, Vector3(0, 4.4, 0), roof, spin)
	_cyl(big + 0.5, big + 0.5, 0.35, Vector3(0, 3.5, 0), m["gold"], false, spin, 32)
	var lit := []
	var dead := []
	for k in 40:
		var ang := k * TAU / 40.0
		var tr := Transform3D(Basis(), Vector3(sin(ang) * (big + 0.53), 3.5, cos(ang) * (big + 0.53)))
		if rng.randf() < 0.3:
			dead.append(tr)
		else:
			lit.append(tr)
	_move_under(_multi(_bulb_mesh(0.05), m["bulb"], lit), spin)
	_move_under(_multi(_bulb_mesh(0.05), m["dead"], dead), spin)
	for k in 16:
		var ang := (k + 0.5) * TAU / 16.0
		var sc := _cyl(0.32, 0.32, 0.03, Vector3(sin(ang) * (big + 0.52), 3.2, cos(ang) * (big + 0.52)), m["paint_r"] if k % 2 else m["paint_c"], false, spin, 10)
		sc.rotation = Vector3(PI * 0.5, ang, 0)
		sc.scale = Vector3(1, 1, 0.6)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.72, 0.45)
	l.light_energy = 3.0
	l.omni_range = big + 7.0
	l.shadow_enabled = true
	l.position = Vector3(0, 3.0, big * 0.6)
	spin.add_child(l)
	# horses, one or two rings of them, going up and down on their poles
	var rings: Array = [[big - 0.8, 10], [big - 2.0, 6]] if big > 3.5 else [[big - 0.8, 7]]
	var headless := rng.randi() % 7
	var watcher := 3 + rng.randi() % 4
	var nh := 0
	for ring in rings:
		var rr: float = ring[0]
		var cnt: int = ring[1]
		for k in cnt:
			var ang: float = (k + (0.5 if rr < big - 1.0 else 0.0)) * TAU / cnt
			var at := Vector3(sin(ang), 0, cos(ang)) * rr
			_cyl(0.025, 0.025, 3.0, at + Vector3(0, 1.9, 0), m["gold"], false, spin, 6)
			var hz := Node3D.new()
			hz.position = at + Vector3(0, 1.3, 0)
			hz.rotation.y = ang + PI * 0.5   # facing round the way it turns
			spin.add_child(hz)
			_horse(hz, nh == headless, nh == watcher)
			bobbers.append([hz, 1.3, rng.randf() * TAU, 0.22])
			nh += 1
	_fit(root)
	# a music box waltz, a little slow, a little out of tune
	var mb := AudioStreamPlayer3D.new()
	mb.stream = _waltz()
	mb.unit_size = 5.0
	mb.max_distance = 30.0
	mb.volume_db = -6.0
	mb.position = c + Vector3(0, 2.5, 0)
	mb.autoplay = true
	here.add_child(mb)


func _cyl_shape(r: float, h: float) -> CylinderShape3D:
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	return s


## A carousel horse in boxes: off-white, chipped, a red saddle, mid-gallop.
func _horse(root: Node3D, headless: bool, watching: bool) -> void:
	var hm: Material = m["horse"]
	_box(Vector3(0.3, 0.38, 0.95), Vector3.ZERO, hm, false, root)
	_box(Vector3(0.32, 0.1, 0.4), Vector3(0, 0.22, 0.05), m["paint_r"], false, root)
	_box(Vector3(0.33, 0.05, 0.42), Vector3(0, 0.08, 0.05), m["gold"], false, root)
	var neck := Node3D.new()
	neck.position = Vector3(0, 0.12, -0.42)
	neck.rotation.x = 0.7
	root.add_child(neck)
	_box(Vector3(0.2, 0.5, 0.22), Vector3(0, 0.22, 0), hm, false, neck)
	_box(Vector3(0.05, 0.45, 0.12), Vector3(0, 0.22, 0.12), m["gold"], false, neck)   # mane
	if not headless:
		var head := Node3D.new()
		head.position = Vector3(0, 0.48, 0)
		if watching:
			head.rotation.y = PI * 0.45   # this one looks at you as it goes round
		neck.add_child(head)
		_box(Vector3(0.18, 0.18, 0.4), Vector3(0, 0.0, -0.12), hm, false, head).rotation.x = -0.5
		for s in [-1.0, 1.0]:
			_box(Vector3(0.04, 0.1, 0.04), Vector3(s * 0.06, 0.13, 0.02), hm, false, head)
			_sphere(0.025, 0.05, Vector3(s * 0.092, 0.03, -0.1), _black_mat(), head)
	else:
		_cyl(0.07, 0.09, 0.04, Vector3(0, 0.48, 0), _black_mat(), false, neck, 8)
	for leg in [[-0.1, -0.35, 0.9], [0.1, -0.35, 1.2], [-0.1, 0.38, -0.6], [0.1, 0.38, -0.9]]:
		var lg := Node3D.new()
		lg.position = Vector3(leg[0], -0.12, leg[1])
		lg.rotation.x = leg[2]
		root.add_child(lg)
		_box(Vector3(0.07, 0.45, 0.08), Vector3(0, -0.22, 0), hm, false, lg)
		_box(Vector3(0.08, 0.06, 0.1), Vector3(0, -0.45, 0), m["gold"], false, lg)
	_box(Vector3(0.06, 0.35, 0.06), Vector3(0, 0.0, 0.55), m["gold"], false, root).rotation.x = 0.6


## A waltz on a music box: a minor-key tune over oom-pah-pah, the whole thing drifting in pitch
## like a worn-out tape. Made once, looped.
func _waltz() -> AudioStreamWAV:
	if waltz != null:
		return waltz
	var rate := 16000
	var beat := 0.6
	var mel := [[0, 7], [1, 12], [2, 15], [3, 14], [5, 12], [6, 11], [7, 12], [8, 14], [9, 7],
		[12, 8], [13, 12], [14, 17], [15, 15], [17, 12], [18, 14], [19, 11], [20, 7], [21, 12]]
	var bars := [[-12, 3], [-17, 4], [-17, 4], [-12, 3], [-19, 3], [-12, 3], [-17, 4], [-12, 3]]
	var notes := []   # [start s, semitones from A4, loudness]
	for q in mel:
		notes.append([q[0] * beat, q[1], 0.5])
	for b in bars.size():
		var root_n: int = bars[b][0]
		var third: int = bars[b][1]
		notes.append([b * 3 * beat, root_n, 0.45])
		for k in [1, 2]:
			notes.append([(b * 3 + k) * beat, root_n + 12 + third, 0.16])
			notes.append([(b * 3 + k) * beat, root_n + 19, 0.13])
	var total := 24 * beat
	var n := int(total * rate)
	var s := PackedFloat32Array()
	s.resize(n)
	var ring := int(1.1 * rate)
	for nt in notes:
		var f0: float = 440.0 * pow(2.0, float(nt[1]) / 12.0)
		var i0 := int(float(nt[0]) * rate)
		var amp: float = nt[2]
		var ph := 0.0
		for j in ring:
			var idx := (i0 + j) % n   # wraps round, so the loop is seamless
			var tt := float(j) / rate
			var tabs := float(i0 + j) / rate
			ph += f0 * (1.0 + 0.012 * sin(TAU * 0.23 * tabs) + 0.004 * sin(TAU * 1.7 * tabs)) / rate
			var x := sin(TAU * ph) + 0.35 * sin(TAU * ph * 2.0) + 0.12 * sin(TAU * ph * 5.4)
			s[idx] += x * exp(-tt * 3.2) * amp * minf(1.0, tt * 400.0)
	for j in n:
		s[j] = tanh(s[j] * 0.7) * 0.8
	waltz = Sfx.wav(s, rate, true)
	return waltz


# ---------------------------------------------------------------- big top

func _bigtop(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var r: Rect2i = a["main"]
	var c := area_center(i)
	var h: float = a["h"]
	# the tent: a striped cone over the whole room, up from the tops of the walls
	var rad := Vector2(r.size).length() * 0.5 + 0.6
	var cone := CylinderMesh.new()
	cone.top_radius = 0.25
	cone.bottom_radius = rad
	cone.height = 6.5
	cone.radial_segments = 28
	cone.cap_bottom = false
	cone.cap_top = false
	var roof := m["roof"].duplicate() as ShaderMaterial
	roof.set_shader_parameter("stripes", 28.0)
	_mi(cone, Vector3(c.x, h + 3.25, c.z), roof)
	_cyl(0.18, 0.2, h + 6.6, Vector3(c.x, (h + 6.6) * 0.5, c.z), m["wood"], true, null, 8)
	_solid(c, Vector2(0.25, 0.25))
	_reserve(i, _rect_at(c, 0.4))
	# the ring
	var ring_r := clampf(minf(r.size.x, r.size.y) * 0.5 - 3.0, 3.0, 6.0)
	_cyl(ring_r, ring_r, 0.02, Vector3(c.x, 0.012, c.z), m["sawdust"], false, null, 32)
	for k in 28:
		var ang := k * TAU / 28.0
		var cb := _box(Vector3(ring_r * TAU / 28.0 - 0.04, 0.3, 0.22), c + Vector3(sin(ang), 0, cos(ang)) * (ring_r + 0.1) + Vector3(0, 0.15, 0), m["paint_r"] if k % 2 else m["paint_c"], false)
		cb.rotation.y = ang
	var drum := _cyl(0.45, 0.45, 0.6, c + Vector3(ring_r * 0.45, 0.3, 0), m["paint_b"], true, null, 16)
	_cyl(0.47, 0.47, 0.06, drum.position + Vector3(0, 0.3, 0), m["gold"], true, null, 16)
	_solid(drum.position, Vector2(0.47, 0.47))
	# one spot on the ring, from up in the roof
	var sp := SpotLight3D.new()
	sp.position = c + Vector3(1.0, h + 4.0, 1.0)
	here.add_child(sp)
	var target := c + Vector3(ring_r * 0.2, 0, 0)
	sp.look_at(target, Vector3.FORWARD)
	sp.spot_angle = 16.0
	sp.spot_range = h + 10.0
	sp.light_energy = 9.0
	sp.light_color = Color(1.0, 0.92, 0.8)
	sp.shadow_enabled = true
	var bm := ShaderMaterial.new()
	bm.shader = BEAM
	bm.set_shader_parameter("color", Color(1.0, 0.9, 0.75))
	bm.set_shader_parameter("strength", 0.16)
	var len := sp.position.distance_to(target)
	var bcm := CylinderMesh.new()
	bcm.top_radius = 0.15
	bcm.bottom_radius = len * tan(deg_to_rad(16.0)) * 0.9
	bcm.height = len
	bcm.cap_top = false
	bcm.cap_bottom = false
	var beam := _mi(bcm, (sp.position + target) * 0.5, bm)
	beam.look_at(target, Vector3.FORWARD)
	beam.rotate_object_local(Vector3.RIGHT, PI * 0.5)   # the narrow end up at the lamp
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# a trapeze, still swinging
	var tp := Node3D.new()
	tp.position = c + Vector3(-ring_r * 0.4, h + 3.0, 0)
	here.add_child(tp)
	for s in [-0.5, 0.5]:
		_cyl(0.01, 0.01, 4.0, Vector3(s, -2.0, 0), m["iron"], false, tp, 4)
	_cyl(0.025, 0.025, 1.0, Vector3(0, -4.0, 0), m["iron"], false, tp, 6).rotation.z = PI * 0.5
	swingers.append([tp, rng.randf() * TAU])
	# bleachers along the walls
	for w in _walls_of(i, 5.0):
		var span := minf(float(w["len"]) - 1.0, 8.0)
		if rng.randf() < 0.7 and _wall_clear(i, w, 0.0, span, 2.4):
			_claim_wall(i, w, 0.0, span, 2.4)
			_bleachers(w, span)
	# string lights round the top of the walls
	for w in _walls_of(i, 3.0):
		var e: Vector3 = w["along"] * (float(w["len"]) * 0.5 - 0.3)
		var base: Vector3 = w["mid"] + w["n"] * 0.15 + Vector3(0, h - 0.4, 0)
		_string_lights(base - e, base + e, 0.35, 1)


func _bleachers(w: Dictionary, span: float) -> void:
	var n: Vector3 = w["n"]
	var root := Node3D.new()
	root.position = w["mid"]
	root.basis = Basis(Vector3.UP, atan2(n.x, n.z))
	here.add_child(root)
	for k in 3:
		var y := 0.4 + k * 0.45
		var z := 2.0 - k * 0.75
		_box(Vector3(span, 0.08, 0.5), Vector3(0, y, z), m["wood"], false, root)
		_box(Vector3(span, y, 0.06), Vector3(0, y * 0.5, z + 0.22), m["iron"], false, root)
	_fit(root)


# ---------------------------------------------------------------- the lot

## A ferris wheel standing outside the fence, over the canvas, turning slowly.
func _ferris_wheel(i: int) -> void:
	var ws := _walls_of(i, 6.0)
	ws.shuffle()
	for w in ws:
		var n: Vector3 = w["n"]
		var along: Vector3 = w["along"]
		var mid: Vector3 = w["mid"]
		var clear := true
		for x in range(-9, 10, 3):
			for d in [2.0, 4.0, 6.0, 8.0, 10.0]:
				if plan.tile.has(plan.at(mid - n * d + along * x)):
					clear = false
		if not clear:
			continue
		var rad := 8.0
		var root := Node3D.new()
		root.position = mid - n * 7.5 + Vector3(0, rad + 4.0, 0)
		root.basis = Basis(Vector3.UP, atan2(n.x, n.z))   # its face toward the room
		here.add_child(root)
		for s in [-1.0, 1.0]:
			for z in [-1.0, 1.0]:
				_mi_seg(Vector3(s * 4.5, -rad - 4.0, z * 1.6), Vector3(0, 0, z * 0.6), 0.12, m["iron"], root)
		var wheel := Node3D.new()
		root.add_child(wheel)
		turners.append([wheel, Vector3.BACK, 0.06])
		_cyl(0.5, 0.5, 1.4, Vector3.ZERO, m["iron"], false, wheel, 12).rotation.x = PI * 0.5
		var segs := []
		var lit := []
		var dead := []
		var spokes := 16
		for z in [-0.6, 0.6]:
			for k in 48:
				var a0 := k * TAU / 48.0
				var a1 := (k + 1) * TAU / 48.0
				segs.append(_seg_xform(Vector3(cos(a0) * rad, sin(a0) * rad, z), Vector3(cos(a1) * rad, sin(a1) * rad, z), 0.08))
				var bt := Transform3D(Basis(), Vector3(cos(a0) * (rad + 0.12), sin(a0) * (rad + 0.12), z))
				if rng.randf() < 0.22:
					dead.append(bt)
				else:
					lit.append(bt)
			for k in spokes:
				var a0 := k * TAU / spokes
				segs.append(_seg_xform(Vector3(0, 0, z), Vector3(cos(a0) * rad, sin(a0) * rad, z), 0.04))
		for g in [[segs, _unit_cyl(6), m["iron"]], [lit, _bulb_mesh(0.15), m["bulb"]], [dead, _bulb_mesh(0.15), m["dead"]]]:
			var inst := _multi(g[1], g[2], g[0])
			if inst != null:
				_move_under(inst, wheel)
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for k in 12:
			var a0 := k * TAU / 12.0
			var hang := Node3D.new()
			hang.position = Vector3(cos(a0) * rad, sin(a0) * rad, 0)
			wheel.add_child(hang)
			var cab := Node3D.new()
			hang.add_child(cab)
			gondolas.append([cab, root])
			var pm: Material = m["paint_r"] if k % 2 else m["paint_b"]
			_box(Vector3(1.2, 0.08, 1.0), Vector3(0, -1.4, 0), pm, false, cab)
			_box(Vector3(1.2, 0.5, 0.06), Vector3(0, -1.15, 0.47), pm, false, cab)
			_box(Vector3(1.2, 0.5, 0.06), Vector3(0, -1.15, -0.47), pm, false, cab)
			_box(Vector3(1.3, 0.06, 1.1), Vector3(0, -0.15, 0), m["paint_c"], false, cab)
			_cyl(0.02, 0.02, 1.3, Vector3(0, -0.75, 0), m["iron"], false, cab, 4)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.6, 0.45)
		l.light_energy = 2.0
		l.omni_range = 16.0
		l.position = mid + n * 2.0 + Vector3(0, 6.0, 0)
		var hub := OmniLight3D.new()   # so the spokes and the cars show against the sky
		hub.light_color = Color(1.0, 0.7, 0.45)
		hub.light_energy = 3.0
		hub.omni_range = rad + 4.0
		hub.position = Vector3(0, 0, 2.0)
		root.add_child(hub)
		here.add_child(l)
		_zigzag_lights(plan.areas[i]["main"], 4.3, 2)
		return
	_zigzag_lights(plan.areas[i]["main"], 4.3, 3)


## A strut from p to q (in parent space).
func _mi_seg(p: Vector3, q: Vector3, r: float, mat: Material, parent: Node3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _unit_cyl(6)
	mi.material_override = mat
	mi.transform = _seg_xform(p, q, r)
	parent.add_child(mi)


func _hay(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.1
	var d := float(mini(r.size.x, r.size.y)) - 0.1
	var root := _long(r, Vector3(l, 0.9, d))
	var nb := maxi(1, int(l / 1.0))
	var rows := 2 if d > 1.5 else 1
	for k in nb:
		var x := -l * 0.5 + (k + 0.5) * l / nb
		for row in rows:
			_box(Vector3(l / nb - 0.05, 0.45, 0.48), Vector3(x, 0.23, (row - (rows - 1) * 0.5) * 0.5), m["straw"], false, root)
		if rng.randf() < 0.5:
			_box(Vector3(l / nb - 0.1, 0.42, 0.46), Vector3(x, 0.68, 0), m["straw"], false, root).rotation.y = rng.randf_range(-0.2, 0.2)
	_fit(root)


## A food cart: wheels, a striped canopy, a sign.
func _food_cart(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.4
	var root := _long(r, Vector3(l, 1.3, 1.2))
	_box(Vector3(l, 1.0, 1.1), Vector3(0, 0.75, 0), m["paint_c"], false, root)
	_box(Vector3(l + 0.04, 0.25, 1.14), Vector3(0, 0.38, 0), m["paint_r"], false, root)
	for s in [-1.0, 1.0]:
		var wh := _cyl(0.3, 0.3, 0.08, Vector3(s * (l * 0.5 - 0.4), 0.3, 0.6), m["iron"], false, root, 12)
		wh.rotation.x = PI * 0.5
		_box(Vector3(0.05, 1.3, 0.05), Vector3(s * (l * 0.5 - 0.05), 1.9, 0.5), m["iron"], false, root)
		_box(Vector3(0.05, 1.3, 0.05), Vector3(s * (l * 0.5 - 0.05), 1.9, -0.5), m["iron"], false, root)
	var ns := 6
	for k in ns:
		_box(Vector3(l / ns, 0.04, 1.3), Vector3(-l * 0.5 + (k + 0.5) * l / ns, 2.58, 0), m["paint_r"] if k % 2 == 0 else m["paint_c"], false, root)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.8, 0.85, 0.8, 0.25)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_box(Vector3(0.8, 0.6, 0.7), Vector3(0, 1.55, 0), glass, false, root)
	for side in [1.0, -1.0]:
		var lb := Label3D.new()
		lb.text = CART_WORDS[rng.randi() % CART_WORDS.size()]
		lb.font_size = 56
		lb.pixel_size = 0.005
		lb.modulate = Color(0.55, 0.1, 0.08)
		lb.outline_size = 0
		lb.position = Vector3(0, 0.85, 0.56 * side)
		lb.rotation.y = 0.0 if side > 0.0 else PI
		root.add_child(lb)
	_fit(root)


## A red balloon on a string, tied to nothing, not drifting off.
func _balloon(p: Vector3) -> void:
	var root := Node3D.new()
	var y := rng.randf_range(1.6, 2.6)
	root.position = Vector3(p.x, y, p.z)
	here.add_child(root)
	_sphere(0.22, 0.5, Vector3.ZERO, m["balloon"], root).scale = Vector3(1, 1.1, 1)
	_cyl(0.003, 0.003, y - 0.2, Vector3(0, -(y - 0.2) * 0.5 - 0.25, 0), m["iron"], false, root, 3)
	bobbers.append([root, y, rng.randf() * TAU, 0.08])
	_fit(root)


## A painted board to put your face through: a clown, the face cut out.
func _clown_board(i: int, w: Dictionary) -> void:
	if not _wall_clear(i, w, 0.0, 1.6, 0.9):
		return
	_claim_wall(i, w, 0.0, 1.6, 0.9)
	var n: Vector3 = w["n"]
	var root := Node3D.new()
	root.position = w["mid"] + n * 0.3
	root.basis = Basis(Vector3.UP, atan2(n.x, n.z))
	here.add_child(root)
	_box(Vector3(1.4, 2.1, 0.05), Vector3(0, 1.05, 0), m["paint_y"], true, root)
	_box(Vector3(0.9, 0.9, 0.01), Vector3(0, 0.75, 0.03), m["paint_b"], false, root)
	for s in [-1.0, 1.0]:
		_sphere(0.12, 0.24, Vector3(s * 0.22, 0.95, 0.05), m["paint_r"], root)
		_sphere(0.17, 0.3, Vector3(s * 0.32, 1.62, 0.04), m["paint_r"], root)
	var hole := _cyl(0.2, 0.2, 0.02, Vector3(0, 1.6, 0.03), _black_mat(), false, root, 14)
	hole.rotation.x = PI * 0.5
	hole.scale = Vector3(1, 1, 1.25)
	_box(Vector3(0.4, 0.3, 0.01), Vector3(0, 2.0, 0.03), m["paint_r"], false, root)
	_fit(root)


## Popcorn boxes and tickets on the ground.
func _litter(i: int) -> void:
	var tickets := []
	for k in rng.randi_range(6, 18):
		tickets.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU), _any(i) + Vector3(0, 0.012, 0)))
	var tm := BoxMesh.new()
	tm.size = Vector3(0.11, 0.004, 0.05)
	_multi(tm, m["paint_r"], tickets)
	for k in rng.randi_range(1, 4):
		var bx := _box(Vector3(0.12, 0.16, 0.08), _any(i) + Vector3(0, 0.08, 0), m["paint_c"], false)
		bx.rotation.y = rng.randf() * TAU
		if rng.randf() < 0.6:
			bx.rotation.z = PI * 0.5
			bx.position.y = 0.04


func _carnival_tick(delta: float) -> void:
	var hi := clampf(G.fumes + G.trip * 0.7, 0.0, 1.0)
	for tn in turners:
		(tn[0] as Node3D).rotate_object_local(tn[1], delta * float(tn[2]) * (1.0 + hi * 0.6))
	for g in gondolas:
		(g[0] as Node3D).global_basis = (g[1] as Node3D).global_basis
	for b in bobbers:
		var nd: Node3D = b[0]
		nd.position.y = float(b[1]) + sin(t * 1.6 + float(b[2])) * float(b[3])
	for s in swingers:
		(s[0] as Node3D).rotation.z = sin(t * 0.9 + float(s[1])) * 0.35
	for sl in sliders:
		var d: Node3D = sl[0]
		d.position.x += delta * float(sl[2])
		if d.position.x > float(sl[1]):
			d.position.x -= float(sl[1]) * 2.0


# ---------------------------------------------------------------- the house

## An old house, shut up for years. Sober it is only that: dust sheets over the furniture, paper
## coming off the walls, candles somebody keeps lighting, rain-dark windows and a storm outside.
## High, the paper crawls with colour like everything else.
var rockers: Array = []        # [node, phase, swing]: rocking chairs with nobody in them
var pendulums: Array = []      # [node, phase]: the clocks
var window_lights: Array = []  # moonlight through the windows; the lightning goes through them too
var flash_t := 7.0             # seconds to the next lightning
var flash := 0.0               # how lit the windows are right now, 0..1
var thunder_t := -1.0          # seconds until the thunder after a flash
var thunder: AudioStreamPlayer
var tick_wav: AudioStreamWAV
var rumble_wav: AudioStreamWAV


func _decor_house(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var type: String = a["type"]
	for w in _walls_of(i, 0.3):
		_house_wainscot(w)
	for q in plan.islands:
		if q["area"] != i:
			continue
		match q["kind"]:
			"sofa":
				_sofa(q["rect"])
			"table":
				_dining_table(q["rect"])
			"books":
				_bookcase(q["rect"])
			"bed":
				_bed(q["rect"])
	if plan.is_link(i):
		for w in _walls_of(i, 2.5):
			if rng.randf() < 0.45:
				_portrait(w, rng.randf_range(-0.3, 0.3) * (w["len"] - 1.0), rng.randf_range(1.5, 1.8))
		if rng.randf() < 0.2:
			var ws := _walls_of(i, 1.5)
			if not ws.is_empty():
				_grandfather_clock(i, ws[rng.randi() % ws.size()])
		return
	var ws := _walls_of(i, 2.6)
	ws.shuffle()
	# windows first, so the big furniture keeps clear of them
	var wins := 0
	for w in ws:
		if wins < (2 if type in ["parlor", "dining", "start", "library"] else 1) and rng.randf() < 0.7:
			if _window(i, w):
				wins += 1
	ws.shuffle()
	match type:
		"parlor":
			if not ws.is_empty():
				_fireplace(i, ws[0])
			if ws.size() > 1 and rng.randf() < 0.5:
				_piano(i, ws[1])
			if ws.size() > 2:
				_grandfather_clock(i, ws[2])
			for k in rng.randi_range(2, 4):
				_armchair(i)
			if rng.randf() < 0.5:
				_rocking_chair(i)
			_rug(i)
		"dining":
			if not ws.is_empty():
				_sideboard(i, ws[0])
			if ws.size() > 1 and rng.randf() < 0.5:
				_fireplace(i, ws[1])
			_rug(i)
		"library":
			if not ws.is_empty() and rng.randf() < 0.6:
				_fireplace(i, ws[0])
			for k in rng.randi_range(1, 2):
				_armchair(i)
		"bedroom":
			if not ws.is_empty():
				_wardrobe(i, ws[0])
			if ws.size() > 1:
				_dresser(i, ws[1])
			_rocking_chair(i)
			_rug(i)
		"closet":
			for k in rng.randi_range(1, 3):
				_crate(i, rng.randf_range(0.5, 0.8), null)
		_:
			for k in rng.randi_range(1, 2):
				_armchair(i)
			if ws.size() > 0 and rng.randf() < 0.5:
				_grandfather_clock(i, ws[0])
	for w in _walls_of(i, 2.0):
		if rng.randf() < 0.35:
			_portrait(w, rng.randf_range(-0.3, 0.3) * (w["len"] - 1.0), rng.randf_range(1.6, 2.0))
	if rng.randf() < 0.35:
		var base := _wall_hug(i, 0.4)
		for k in rng.randi_range(2, 5):   # the damp gets in
			_shroom_model(base + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), rng.randf_range(0.4, 0.9))
	_splat(_any(i))


## Dark panelling to waist height with a rail along the top.
func _house_wainscot(w: Dictionary) -> void:
	var root := Node3D.new()   # shootable, but too thin to walk into (see _fit)
	here.add_child(root)
	var b := _box(Vector3(w["len"], 0.95, 0.025), w["mid"] + w["n"] * 0.0125 + Vector3(0, 0.475, 0), m["panel"], false, root)
	b.rotation.y = atan2(w["n"].x, w["n"].z)
	var rail := _box(Vector3(w["len"], 0.05, 0.05), w["mid"] + w["n"] * 0.025 + Vector3(0, 0.97, 0), m["panel"], false, root)
	rail.rotation.y = b.rotation.y
	_fit(root)


## A root standing on the floor against wall w, +Z out into the room.
func _against(i: int, w: Dictionary, width: float, depth: float) -> Node3D:
	var p = _wall_run(i, w, width, depth)
	if p == null:
		return null
	var root := Node3D.new()
	root.position = p - w["n"] * depth * 0.5
	root.rotation.y = atan2(w["n"].x, w["n"].z)
	here.add_child(root)
	return root


func _house_light(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	if a["type"] == "door":
		return
	var ws := _walls_of(i, 1.4)
	ws.shuffle()
	var want := 1 if plan.is_link(i) else clampi(roundi(a["main"].get_area() / 60.0), 2, 4)
	if plan.is_link(i):
		want = clampi(a["rects"].size(), 1, 3)
	for k in mini(want, ws.size()):
		_sconce(i, ws[k])
	if a["type"] in ["parlor", "dining", "start", "exit"]:
		_chandelier(i)


## A brass sconce with a candle, a little flickering pool of light.
func _sconce(i: int, w: Dictionary) -> void:
	var root := Node3D.new()
	root.position = w["mid"] + Vector3(0, 1.85, 0)
	root.rotation.y = atan2(w["n"].x, w["n"].z)
	here.add_child(root)
	_box(Vector3(0.1, 0.22, 0.02), Vector3(0, 0, 0.01), m["brass"], false, root)
	_box(Vector3(0.03, 0.03, 0.16), Vector3(0, -0.05, 0.09), m["brass"], false, root)
	_cyl(0.05, 0.03, 0.03, Vector3(0, -0.04, 0.17), m["brass"], false, root, 8)
	_cyl(0.018, 0.018, 0.12, Vector3(0, 0.03, 0.17), m["wax"], false, root, 6)
	_sphere(0.014, 0.04, Vector3(0, 0.11, 0.17), m["flame"], root)
	_fit(root)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.62, 0.3)
	l.position = Vector3(0, 0.15, 0.4)
	l.omni_range = 6.5
	l.shadow_enabled = rng.randf() < 0.5
	l.light_energy = 1.3
	l.set_meta("base", 1.3)
	root.add_child(l)
	fire_lights.append(l)
	_reserve(i, _rect_at(w["mid"] + w["n"] * 0.3, 0.3))   # no wardrobe in front of it


## Hanging candles over the middle of the room.
func _chandelier(i: int) -> void:
	var h: float = plan.areas[i]["h"]
	var c := area_center(i)
	var y := minf(h - 0.9, 2.9)
	var root := Node3D.new()
	root.position = c + Vector3(0, y, 0)
	here.add_child(root)
	_cyl(0.01, 0.01, h - y, Vector3(0, (h - y) * 0.5, 0), m["iron"], false, root, 4)
	_cyl(0.06, 0.03, 0.3, Vector3.ZERO, m["brass"], false, root, 8)
	for k in 6:
		var an := k * TAU / 6.0
		var at := Vector3(sin(an), 0, cos(an)) * 0.42
		var arm := _cyl(0.012, 0.012, 0.44, at * 0.5 + Vector3(0, -0.05, 0), m["brass"], false, root, 4)
		arm.rotation = Vector3(0, an, PI * 0.5)
		_cyl(0.016, 0.016, 0.1, at + Vector3(0, 0.0, 0), m["wax"], false, root, 6)
		if rng.randf() < 0.8:
			_sphere(0.013, 0.035, at + Vector3(0, 0.07, 0), m["flame"], root)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.3)
	l.light_energy = 2.4
	l.omni_range = 10.0
	l.shadow_enabled = true
	l.position = Vector3(0, -0.2, 0)
	l.set_meta("base", 2.4)
	root.add_child(l)
	fire_lights.append(l)


## A tall sash window, black night beyond it and rain on it, curtains half drawn. Lightning lights it up.
func _window(i: int, w: Dictionary) -> bool:
	var off: float = rng.randf_range(-0.3, 0.3) * (w["len"] - 2.0)
	var at: Vector3 = w["mid"] + w["along"] * off
	var front: Rect2 = _rect_at(at + w["n"] * 0.35, 0.6)
	if blocked.has(i):
		for r in blocked[i]:
			if r.intersects(front):
				return false
	_reserve(i, front)
	var root := Node3D.new()
	root.position = at
	root.rotation.y = atan2(w["n"].x, w["n"].z)
	here.add_child(root)
	_box(Vector3(1.0, 1.5, 0.02), Vector3(0, 1.75, 0.01), m["pane"], false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.08, 1.6, 0.08), Vector3(s * 0.54, 1.75, 0.04), m["panel"], false, root)
		var cur := _box(Vector3(0.38, 2.5, 0.06), Vector3(s * 0.66, 1.55, 0.12), m["velvet"], false, root)
		cur.rotation.z = s * -0.03
	_box(Vector3(1.16, 0.08, 0.08), Vector3(0, 2.54, 0.04), m["panel"], false, root)
	_box(Vector3(1.2, 0.05, 0.2), Vector3(0, 0.98, 0.1), m["panel"], false, root)   # the sill
	_box(Vector3(1.0, 0.05, 0.04), Vector3(0, 1.75, 0.03), m["panel"], false, root)
	_box(Vector3(0.04, 1.5, 0.04), Vector3(0, 1.75, 0.03), m["panel"], false, root)
	_box(Vector3(1.6, 0.04, 0.04), Vector3(0, 2.82, 0.08), m["brass"], false, root)   # the curtain rod
	_fit(root)
	var l := OmniLight3D.new()
	l.light_color = Color(0.55, 0.65, 1.0)
	l.light_energy = 0.35
	l.omni_range = 6.0
	l.position = Vector3(0, 1.8, 0.9)
	root.add_child(l)
	window_lights.append(l)
	return true


## A painting in a heavy frame. Some of the faces have been scratched out.
func _portrait(w: Dictionary, off: float, y: float) -> void:
	var root := Node3D.new()
	root.position = w["mid"] + w["along"] * off + w["n"] * 0.03 + Vector3(0, y, 0)
	root.rotation = Vector3(0, atan2(w["n"].x, w["n"].z), rng.randf_range(-0.05, 0.05))
	here.add_child(root)
	var big := rng.randf_range(0.8, 1.2)
	root.scale = Vector3.ONE * big
	_box(Vector3(0.72, 0.92, 0.06), Vector3.ZERO, m["gilt"], false, root)
	var bg := Color.from_hsv(rng.randf_range(0.02, 0.12), 0.5, 0.09)
	_box(Vector3(0.58, 0.78, 0.01), Vector3(0, 0, 0.032), G.neon_mat(bg, Color.from_hsv(rng.randf(), 0.8, 1.0), 0.3, 0.0, 1.0, 0.9, 1.0), false, root)
	var coat := G.neon_mat(Color(0.05, 0.04, 0.04), Color(0.6, 0.2, 1.0), 0.3, 0.0, 1.0, 0.9, 1.0)
	var shoulders := _sphere(0.24, 0.3, Vector3(0, -0.36, 0.035), coat, root, true)
	shoulders.scale = Vector3(1, 1, 0.08)
	var face := _sphere(0.1, 0.27, Vector3(0, 0.05, 0.038), m["skin"], root)
	face.scale = Vector3(1, 1, 0.1)
	if rng.randf() < 0.35:
		for k in 5:
			var cut := _box(Vector3(0.22, 0.012, 0.004), Vector3(rng.randf_range(-0.03, 0.03), 0.12 - k * 0.04, 0.05), _black(), false, root)
			cut.rotation.z = rng.randf_range(-0.5, 0.5)
	_fit(root)


func _black() -> Material:
	if not m.has("black"):
		m["black"] = G.neon_mat(Color(0.02, 0.02, 0.02), Color(1.0, 0.1, 0.4), 0.1, 0.0, 1.0, 0.1, 0.4)
	return m["black"]


## Stone fireplace, a fire somebody lit, a mirror over the mantel gone dark.
func _fireplace(i: int, w: Dictionary) -> void:
	var root := _against(i, w, 2.0, 0.9)
	if root == null:
		return
	for s in [-1.0, 1.0]:
		_box(Vector3(0.36, 1.15, 0.5), Vector3(s * 0.72, 0.575, 0.25), m["stone"], false, root)
	_box(Vector3(1.8, 0.22, 0.45), Vector3(0, 1.04, 0.225), m["stone"], false, root)
	_box(Vector3(2.0, 0.08, 0.6), Vector3(0, 1.19, 0.3), m["panel"], false, root)   # the mantel
	_box(Vector3(1.08, 0.93, 0.08), Vector3(0, 0.465, 0.04), _black(), false, root)
	_box(Vector3(2.0, 0.05, 0.9), Vector3(0, 0.025, 0.45), m["stone"], false, root)   # the hearth
	for k in 3:
		var lg := _cyl(0.06, 0.07, 0.7, Vector3(rng.randf_range(-0.1, 0.1), 0.12 + k * 0.06, 0.28), m["wood"], false, root, 6)
		lg.rotation = Vector3(0, rng.randf_range(-0.5, 0.5), PI * 0.5)
	_sphere(0.28, 0.2, Vector3(0, 0.1, 0.28), G.emat(Color(1.0, 0.4, 0.1), 3.0), root)
	for s in [-1.0, 1.0]:
		_cyl(0.04, 0.05, 0.28, Vector3(s * 0.75, 1.37, 0.3), m["brass"], false, root, 8)
		_cyl(0.018, 0.018, 0.14, Vector3(s * 0.75, 1.58, 0.3), m["wax"], false, root, 6)
	var mir := _box(Vector3(0.9, 0.7, 0.04), Vector3(0, 1.8, 0.05), m["mirror"], false, root)
	mir.rotation.x = -0.06
	_box(Vector3(1.0, 0.8, 0.03), Vector3(0, 1.8, 0.03), m["gilt"], false, root)
	_fit(root)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.5, 0.2)
	l.light_energy = 2.6
	l.omni_range = 9.0
	l.shadow_enabled = true
	l.position = Vector3(0, 0.6, 0.9)
	l.set_meta("base", 2.6)
	root.add_child(l)
	fire_lights.append(l)


func _grandfather_clock(i: int, w: Dictionary) -> void:
	var root := _against(i, w, 0.7, 0.5)
	if root == null:
		return
	_box(Vector3(0.5, 1.5, 0.36), Vector3(0, 0.75, 0.18), m["panel"], false, root)
	_box(Vector3(0.58, 0.55, 0.4), Vector3(0, 1.77, 0.2), m["panel"], false, root)
	_box(Vector3(0.64, 0.08, 0.44), Vector3(0, 2.08, 0.2), m["panel"], false, root)
	var face := _cyl(0.19, 0.19, 0.02, Vector3(0, 1.8, 0.41), m["dial"], false, root, 20)
	face.rotation.x = PI * 0.5
	for hand in [[0.14, rng.randf() * TAU], [0.1, rng.randf() * TAU]]:
		var hd := Node3D.new()
		hd.position = Vector3(0, 1.8, 0.425)
		hd.rotation.z = hand[1]
		root.add_child(hd)
		_box(Vector3(0.012, hand[0], 0.004), Vector3(0, hand[0] * 0.5, 0), _black(), false, hd)
	_box(Vector3(0.3, 1.0, 0.01), Vector3(0, 0.85, 0.365), m["pane"], false, root)
	var pend := Node3D.new()
	pend.position = Vector3(0, 1.3, 0.3)
	root.add_child(pend)
	_box(Vector3(0.01, 0.6, 0.01), Vector3(0, -0.3, 0), m["brass"], false, pend)
	_cyl(0.07, 0.07, 0.015, Vector3(0, -0.62, 0), m["brass"], false, pend, 12).rotation.x = PI * 0.5
	pendulums.append([pend, rng.randf() * TAU])
	_fit(root)
	var tick := AudioStreamPlayer3D.new()
	tick.stream = _tick_wav()
	tick.unit_size = 2.5
	tick.max_distance = 14.0
	tick.volume_db = -10.0
	tick.position = Vector3(0, 1.6, 0.4)
	tick.autoplay = true
	root.add_child(tick)


func _wardrobe(i: int, w: Dictionary) -> void:
	var root := _against(i, w, 1.3, 0.65)
	if root == null:
		return
	_box(Vector3(1.2, 2.05, 0.6), Vector3(0, 1.1, 0.3), m["panel"], false, root)
	_box(Vector3(1.3, 0.1, 0.66), Vector3(0, 2.17, 0.33), m["panel"], false, root)
	_box(Vector3(1.24, 0.08, 0.62), Vector3(0, 0.04, 0.31), m["panel"], false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.54, 1.7, 0.02), Vector3(s * 0.29, 1.15, 0.61), m["wood"], false, root)
		_sphere(0.02, 0.04, Vector3(s * 0.04, 1.15, 0.63), m["brass"], root)
	_fit(root)


## A chest of drawers with a tilting mirror on it.
func _dresser(i: int, w: Dictionary) -> void:
	var root := _against(i, w, 1.3, 0.55)
	if root == null:
		return
	_box(Vector3(1.2, 0.85, 0.5), Vector3(0, 0.45, 0.25), m["panel"], false, root)
	for k in 3:
		_box(Vector3(1.1, 0.22, 0.02), Vector3(0, 0.2 + k * 0.26, 0.51), m["wood"], false, root)
	_box(Vector3(1.26, 0.04, 0.54), Vector3(0, 0.89, 0.25), m["wood"], false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.04, 0.9, 0.04), Vector3(s * 0.4, 1.35, 0.12), m["wood"], false, root)
	var mr := _box(Vector3(0.7, 0.8, 0.03), Vector3(0, 1.4, 0.12), m["mirror"], false, root)
	mr.rotation.x = -0.12
	_cyl(0.035, 0.045, 0.16, Vector3(0.45, 0.99, 0.3), m["brass"], false, root, 8)
	_fit(root)


func _sideboard(i: int, w: Dictionary) -> void:
	var root := _against(i, w, 2.1, 0.55)
	if root == null:
		return
	_box(Vector3(2.0, 0.9, 0.5), Vector3(0, 0.47, 0.25), m["panel"], false, root)
	_box(Vector3(2.06, 0.04, 0.54), Vector3(0, 0.94, 0.25), m["wood"], false, root)
	for x in [-0.66, 0.0, 0.66]:
		_box(Vector3(0.6, 0.6, 0.02), Vector3(x, 0.45, 0.51), m["wood"], false, root)
	_candelabra(root, Vector3(-0.6, 0.96, 0.25), false)
	for k in 3:
		var pl := _cyl(0.13, 0.13, 0.02, Vector3(0.2 + k * 0.03, 1.0 + k * 0.02, 0.25), m["china"], false, root, 14)
		pl.rotation.x = -1.3   # plates stood up against the wall
		pl.position.z = 0.1
	_fit(root)


func _piano(i: int, w: Dictionary) -> void:
	var root := _against(i, w, 1.6, 1.1)
	if root == null:
		return
	_box(Vector3(1.5, 1.25, 0.55), Vector3(0, 0.63, 0.28), m["piano"], false, root)
	_box(Vector3(1.5, 0.1, 0.28), Vector3(0, 0.74, 0.69), m["piano"], false, root)
	_box(Vector3(1.38, 0.03, 0.15), Vector3(0, 0.8, 0.72), m["china"], false, root)
	for x in [-0.7, 0.7]:
		_box(Vector3(0.06, 0.72, 0.06), Vector3(x, 0.36, 0.78), m["piano"], false, root)
	_box(Vector3(0.5, 0.33, 0.02), Vector3(0, 1.0, 0.56), m["paper"], false, root).rotation.x = -0.2
	# the stool, pushed back as if someone just got up
	_box(Vector3(0.7, 0.06, 0.36), Vector3(0.1, 0.5, 1.05), m["velvet"], false, root)
	for x in [-0.28, 0.48]:
		for z in [0.9, 1.2]:
			_box(Vector3(0.04, 0.47, 0.04), Vector3(x, 0.235, z), m["piano"], false, root)
	_fit(root)


## A dust sheet over a chair or a sofa: the shape of the thing underneath, with the cloth hanging off it.
func _sheeted(root: Node3D, wide: float, mat: Material) -> void:
	_box(Vector3(wide, 0.44, 0.8), Vector3(0, 0.22, 0.05), mat, false, root)
	_box(Vector3(wide, 0.55, 0.2), Vector3(0, 0.7, -0.27), mat, false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(0.18, 0.62, 0.8), Vector3(s * (wide * 0.5 - 0.06), 0.31, 0.05), mat, false, root)
	if mat == m["sheet"]:
		for s in [-1.0, 1.0]:
			var drape := _box(Vector3(wide + 0.1, 0.5, 0.03), Vector3(0, 0.24, s * 0.46 + 0.05), mat, false, root)
			drape.rotation.x = s * 0.08
		var top := _sphere(0.5, 0.3, Vector3(0, 0.95, -0.25), mat, root, true)
		top.scale = Vector3(wide * 1.05, 0.6, 0.45)


func _sofa(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.2
	var root := _long(r, Vector3(l, 1.0, 0.9))
	root.rotation.y += PI if rng.randf() < 0.5 else 0.0
	_sheeted(root, l, m["sheet"] if rng.randf() < 0.7 else m["velvet"])
	_fit(root)
	root.set_meta("cornercheck", "sofa")


func _armchair(i: int) -> void:
	var spot = _spot(i, 0.6)
	if spot == null:
		return
	_solid(spot, Vector2(0.5, 0.5))
	var root := Node3D.new()
	root.position = spot
	root.rotation.y = rng.randf() * TAU
	here.add_child(root)
	_sheeted(root, 0.9, m["sheet"] if rng.randf() < 0.75 else m["velvet"])
	_fit(root)
	root.set_meta("cornercheck", "armchair")


func _rocking_chair(i: int) -> void:
	var spot = _spot(i, 0.6)
	if spot == null:
		return
	_solid(spot, Vector2(0.45, 0.5))
	var root := Node3D.new()
	root.position = spot
	root.rotation.y = rng.randf() * TAU
	here.add_child(root)
	var rock := Node3D.new()
	root.add_child(rock)
	for x in [-0.24, 0.24]:
		for k in 5:   # the runner, a shallow curve
			var z := -0.4 + k * 0.2
			var seg := _box(Vector3(0.04, 0.04, 0.22), Vector3(x, 0.02 + z * z * 0.18, z), m["wood"], false, rock)
			seg.rotation.x = -z * 0.36
		for z in [-0.18, 0.2]:
			_box(Vector3(0.04, 0.42, 0.04), Vector3(x, 0.25, z), m["wood"], false, rock)
		_box(Vector3(0.04, 0.04, 0.5), Vector3(x, 0.66, 0.02), m["wood"], false, rock)   # arms
	_box(Vector3(0.5, 0.05, 0.46), Vector3(0, 0.46, 0.02), m["wood"], false, rock)
	var back := Node3D.new()
	back.position = Vector3(0, 0.46, -0.2)
	back.rotation.x = -0.25
	rock.add_child(back)
	for x in [-0.22, -0.11, 0.0, 0.11, 0.22]:
		_box(Vector3(0.03, 0.75, 0.03), Vector3(x, 0.38, 0), m["wood"], false, back)
	_box(Vector3(0.5, 0.08, 0.04), Vector3(0, 0.78, 0), m["wood"], false, back)
	rockers.append([rock, rng.randf() * TAU, rng.randf_range(0.06, 0.12)])
	_fit(root)


## A long table laid for a dinner nobody ate.
func _dining_table(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.3
	var root := _long(r, Vector3(l, 0.8, 1.2))
	_box(Vector3(l, 0.06, 1.2), Vector3(0, 0.76, 0), m["wood"], false, root)
	_box(Vector3(l + 0.06, 0.01, 1.26), Vector3(0, 0.795, 0), m["cloth"], false, root)
	for s in [-1.0, 1.0]:
		_box(Vector3(l + 0.06, 0.28, 0.01), Vector3(0, 0.66, s * 0.63), m["cloth"], false, root)
	for x in [-l * 0.5 + 0.12, l * 0.5 - 0.12]:
		for z in [-0.5, 0.5]:
			_box(Vector3(0.08, 0.73, 0.08), Vector3(x, 0.365, z), m["wood"], false, root)
	var n := int(l / 0.75)
	for k in n:
		var x := (k - (n - 1) * 0.5) * 0.75
		for s in [-1.0, 1.0]:
			if rng.randf() < 0.85:
				var ch := Node3D.new()
				ch.position = Vector3(x, 0, s * 0.82 + rng.randf_range(-0.05, 0.12) * s)
				ch.rotation.y = (0.0 if s < 0 else PI) + rng.randf_range(-0.15, 0.15)   # facing the table
				root.add_child(ch)
				_chair(ch, rng.randf() < 0.06)
			_cyl(0.13, 0.11, 0.02, Vector3(x, 0.81, s * 0.38), m["china"], false, root, 14)
			if rng.randf() < 0.5:
				_cyl(0.035, 0.025, 0.16, Vector3(x + 0.2, 0.88, s * 0.3), m["glass"], false, root, 8)
	_candelabra(root, Vector3(0, 0.8, 0), true)
	if l > 3.0:
		var dome := _sphere(0.22, 0.2, Vector3(l * 0.25, 0.8, 0), m["brass"], root, true)
		dome.scale = Vector3(1.2, 1.0, 1.0)
	_fit(root)
	root.set_meta("cornercheck", "table")


func _chair(root: Node3D, fallen: bool) -> void:
	var c := Node3D.new()
	root.add_child(c)
	if fallen:
		c.rotation.x = -PI * 0.5
		c.position = Vector3(0, 0.03, 0.4)
	_box(Vector3(0.44, 0.05, 0.42), Vector3(0, 0.46, 0), m["wood"], false, c)
	_box(Vector3(0.44, 0.55, 0.05), Vector3(0, 0.76, -0.2), m["panel"], false, c)
	for x in [-0.19, 0.19]:
		for z in [-0.18, 0.18]:
			_box(Vector3(0.04, 0.44, 0.04), Vector3(x, 0.22, z), m["wood"], false, c)


func _candelabra(root: Node3D, at: Vector3, lit: bool) -> void:
	_cyl(0.07, 0.09, 0.03, at + Vector3(0, 0.015, 0), m["brass"], false, root, 10)
	_cyl(0.015, 0.015, 0.3, at + Vector3(0, 0.17, 0), m["brass"], false, root, 6)
	_box(Vector3(0.32, 0.02, 0.02), at + Vector3(0, 0.3, 0), m["brass"], false, root)
	for x in [-0.15, 0.0, 0.15]:
		_cyl(0.016, 0.016, 0.12, at + Vector3(x, 0.37, 0), m["wax"], false, root, 6)
		if lit and rng.randf() < 0.85:
			_sphere(0.013, 0.035, at + Vector3(x, 0.45, 0), m["flame"], root)
	if lit:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.6, 0.3)
		l.light_energy = 1.4
		l.omni_range = 5.5
		l.position = at + Vector3(0, 0.5, 0)
		l.set_meta("base", 1.4)
		root.add_child(l)
		fire_lights.append(l)


## A bookcase, books both sides (the library's rows stand out in the room).
func _bookcase(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.1
	var root := _long(r, Vector3(l, 2.4, 0.9))
	var hgt := 2.4
	_box(Vector3(l, hgt, 0.04), Vector3(0, hgt * 0.5, 0), m["panel"], false, root)
	for e in [-1.0, 1.0]:
		_box(Vector3(0.05, hgt, 0.9), Vector3(e * (l * 0.5 - 0.025), hgt * 0.5, 0), m["panel"], false, root)
	_box(Vector3(l + 0.06, 0.06, 0.96), Vector3(0, hgt + 0.03, 0), m["panel"], false, root)
	var shelves := [0.08, 0.55, 1.02, 1.49, 1.96]
	for y in shelves:
		_box(Vector3(l - 0.1, 0.03, 0.88), Vector3(0, y, 0), m["wood"], false, root)
	_fit(root)
	# the books: inside the case, so they don't need their own collision
	var bk := BoxMesh.new()
	bk.size = Vector3.ONE
	var groups := [[], [], [], []]
	for y in shelves:
		for side in [-1.0, 1.0]:
			var x := -l * 0.5 + 0.08
			while x < l * 0.5 - 0.1:
				if rng.randf() < 0.1:
					x += rng.randf_range(0.1, 0.35)   # a gap, a book lying flat
					continue
				var wdt := rng.randf_range(0.03, 0.07)
				var bh := rng.randf_range(0.24, 0.38)
				var lean := rng.randf_range(-0.12, 0.12) if rng.randf() < 0.2 else 0.0
				var xf := Transform3D(Basis(Vector3.FORWARD, lean).scaled(Vector3(wdt, bh, rng.randf_range(0.2, 0.26))),
						Vector3(x + wdt * 0.5, y + 0.015 + bh * 0.5, side * 0.3))
				groups[rng.randi() % 4].append(root.transform * xf)
				x += wdt + 0.004
	for g in 4:
		_multi(bk, m["book%d" % g], groups[g])


func _bed(r: Rect2i) -> void:
	var l := float(maxi(r.size.x, r.size.y)) - 0.2
	var root := _long(r, Vector3(l, 2.2, 1.6))
	root.rotation.y += PI if rng.randf() < 0.5 else 0.0
	var wd := 1.5
	_box(Vector3(l, 0.3, wd), Vector3(0, 0.3, 0), m["panel"], false, root)
	_box(Vector3(l - 0.1, 0.22, wd - 0.1), Vector3(0, 0.56, 0), m["cloth"], false, root)
	var cover := _box(Vector3(l * 0.62, 0.1, wd - 0.04), Vector3(l * 0.17, 0.7, 0), m["sheet"], false, root)
	cover.rotation.z = 0.02
	for s in [-1.0, 1.0]:
		var pw := _sphere(0.3, 0.2, Vector3(-l * 0.5 + 0.3, 0.72, s * 0.35), m["cloth"], root)
		pw.scale = Vector3(1.0, 1.0, 1.3)
	_box(Vector3(0.08, 1.2, wd), Vector3(-l * 0.5 + 0.04, 0.75, 0), m["panel"], false, root)
	_box(Vector3(0.08, 0.6, wd), Vector3(l * 0.5 - 0.04, 0.45, 0), m["panel"], false, root)
	for x in [-l * 0.5 + 0.05, l * 0.5 - 0.05]:
		for z in [-wd * 0.5 + 0.05, wd * 0.5 - 0.05]:
			_cyl(0.045, 0.045, 2.2, Vector3(x, 1.1, z), m["panel"], false, root, 8)
	for z in [-wd * 0.5 + 0.05, wd * 0.5 - 0.05]:
		_box(Vector3(l, 0.08, 0.06), Vector3(0, 2.2, z), m["panel"], false, root)
	for x in [-l * 0.5 + 0.05, l * 0.5 - 0.05]:
		_box(Vector3(0.06, 0.08, wd), Vector3(x, 2.2, 0), m["panel"], false, root)
	# the curtains round it, half rotten, tied back at the foot
	for z in [-wd * 0.5 + 0.06, wd * 0.5 - 0.06]:
		_box(Vector3(l * 0.3, 1.7, 0.02), Vector3(-l * 0.32, 1.3, z), m["velvet"], false, root)
		_box(Vector3(0.2, 1.7, 0.08), Vector3(l * 0.5 - 0.15, 1.3, z), m["velvet"], false, root)
	_fit(root)


## A worn rug in the middle of the room. Flat on the floor: you walk over it.
func _rug(i: int) -> void:
	var r: Rect2i = plan.areas[i]["main"]
	var sz := Vector2(minf(r.size.x - 5, 6.0), minf(r.size.y - 5, 4.5))
	if sz.x < 2.0 or sz.y < 2.0:
		return
	var c := area_center(i)
	var base := G.neon_mat(Color(0.25, 0.06, 0.05), Color(1.0, 0.6, 0.15), 0.8, 0.0, 1.0, 0.9, 1.0)
	base.set_shader_parameter("check", 0.5)
	base.set_shader_parameter("check_color", Color(0.15, 0.04, 0.05))
	_box(Vector3(sz.x, 0.008, sz.y), c + Vector3(0, 0.004, 0), base, false).rotation.y = rng.randf_range(-0.08, 0.08)


func _tick_wav() -> AudioStreamWAV:
	if tick_wav != null:
		return tick_wav
	var rate := 16000
	var n := rate * 2   # tick ... tock ...
	var s := PackedFloat32Array()
	s.resize(n)
	for k in 2:
		var f := 2600.0 if k == 0 else 2100.0
		var i0 := k * rate
		for j in int(0.05 * rate):
			var tt := float(j) / rate
			s[i0 + j] = (sin(TAU * f * tt) * 0.5 + randf_range(-0.5, 0.5)) * exp(-tt * 120.0) * 0.7
	tick_wav = Sfx.wav(s, rate, true)
	return tick_wav


func _rumble_wav() -> AudioStreamWAV:
	if rumble_wav != null:
		return rumble_wav
	var rate := 16000
	var n := int(rate * 4.5)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for j in n:
		var tt := float(j) / rate
		lp += (randf_range(-1.0, 1.0) - lp) * 0.02
		lp2 += (lp - lp2) * 0.05
		var crack := randf_range(-1.0, 1.0) * exp(-tt * 9.0) * 0.12
		var env := minf(1.0, tt * 6.0) * exp(-tt * 0.9) * (0.75 + 0.25 * sin(tt * 7.3) * sin(tt * 2.1))
		s[j] = tanh((lp2 * 14.0 + crack) * env)
	rumble_wav = Sfx.wav(s, rate, false)
	return rumble_wav


func _house_tick(delta: float) -> void:
	var hi := clampf(G.fumes + G.trip * 0.7, 0.0, 1.0)
	for r in rockers:
		(r[0] as Node3D).rotation.x = sin(t * 1.3 + float(r[1])) * float(r[2]) * (1.0 + hi)
	for p in pendulums:
		(p[0] as Node3D).rotation.z = sin(t * PI + float(p[1])) * 0.12
	# the storm: now and then lightning, two quick flashes, then the thunder rolls in
	flash_t -= delta
	if flash_t <= 0.0:
		flash_t = rng.randf_range(9.0, 22.0)
		flash = 1.0
		thunder_t = rng.randf_range(0.6, 2.2)
	var lit := flash
	if flash > 0.0:
		var age := 1.0 - flash
		lit = flash if age < 0.08 or (age > 0.16 and age < 0.3) else flash * 0.15
		flash = maxf(0.0, flash - delta * 1.6)
	for l in window_lights:
		(l as OmniLight3D).light_energy = 0.35 + lit * 9.0
	(m["pane"] as StandardMaterial3D).emission_energy_multiplier = 0.25 + lit * 12.0
	if thunder_t >= 0.0:
		thunder_t -= delta
		if thunder_t < 0.0:
			if thunder == null:
				thunder = AudioStreamPlayer.new()
				thunder.stream = _rumble_wav()
				add_child(thunder)
			thunder.volume_db = rng.randf_range(-12.0, -5.0)
			thunder.pitch_scale = rng.randf_range(0.8, 1.1)
			thunder.play()


# ---------------------------------------------------------------- the house of stairs

func _decor_escher(i: int) -> void:
	var a: Dictionary = plan.areas[i]
	var h: float = a["h"]
	for q in plan.islands:
		if q["area"] != i:
			continue
		match q["kind"]:
			"stairs":
				_floor_stairs(q["rect"])
			"table":
				_furniture(Transform3D(Basis(), _rect_mid(q["rect"])), q["rect"])
				_furniture(Transform3D(Basis(Vector3.RIGHT, PI), _rect_mid(q["rect"]) + Vector3(0, h, 0)), q["rect"])   # and again on the ceiling
			"tower":
				_penrose(q["rect"])
	match a["type"]:
		"relativity":
			_wall_flights(i, 3)
			_ceiling_flight(i)
			for w in _pick_walls(i, 2, 3.0):
				_lamp_from(w["mid"] + Vector3(0, rng.randf_range(3.0, h - 2.0), 0), w["n"])
		"start":
			_wall_flights(i, 1)   # one right away, so you try walking up to it
		"mirror":
			_lamp_from(area_center(i), Vector3.UP)   # the ceiling's lamp, hanging up off the floor
		"closet":
			var r: Rect2i = a["main"]
			_furniture(Transform3D(Basis(Vector3.RIGHT, PI), _rect_mid(r) + Vector3(0, h, 0)), Rect2i(r.get_center() - Vector2i(1, 1), Vector2i(2, 2)))
	if not plan.is_link(i) and a["type"] != "exit":
		for w in _pick_walls(i, 2, 3.5):
			if rng.randf() < 0.6:
				_odd_door(w, h)


func _rect_mid(r: Rect2i) -> Vector3:
	return Vector3(r.position.x + r.size.x * 0.5, 0, r.position.y + r.size.y * 0.5)


## Up to n walls of area i at least min_len long, picked at random.
func _pick_walls(i: int, n: int, min_len: float) -> Array:
	var ws := _walls_of(i, min_len)
	for k in range(ws.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var tmp = ws[k]
		ws[k] = ws[j]
		ws[j] = tmp
	return ws.slice(0, n)


## A frame whose up is `up` and whose front is `fwd` (they must be square to each other).
func _frame(up: Vector3, fwd: Vector3) -> Basis:
	return Basis(up.cross(fwd), up, fwd)


## A flight of stairs in its own frame: b.y is its up and it climbs toward b.z. Solid underneath,
## with a ramp to walk on so you don't catch on every step.
func _flight(at: Vector3, b: Basis, width: float, run: float, rise: float, landing := 1.2) -> Node3D:
	var root := Node3D.new()
	root.transform = Transform3D(b, at)
	here.add_child(root)
	var n := maxi(3, roundi(rise / 0.22))
	for k in n:
		var top := rise * (k + 1) / n
		_box(Vector3(width, top, run / n), Vector3(0, top * 0.5, (k + 0.5) * run / n), m["stair"], false, root)
	if landing > 0.0:
		_box(Vector3(width, rise, landing), Vector3(0, rise * 0.5, run + landing * 0.5), m["stair"], true, root)
	var hw := width * 0.5
	var wedge := ConvexPolygonShape3D.new()
	wedge.points = PackedVector3Array([Vector3(-hw, 0, 0), Vector3(hw, 0, 0), Vector3(-hw, 0, run), Vector3(hw, 0, run), Vector3(-hw, rise, run), Vector3(hw, rise, run)])
	_collider(root, wedge)
	return root


## Stairs standing on the floor, going up to a landing and nowhere else.
func _floor_stairs(r: Rect2i) -> void:
	var along_x := r.size.x > r.size.y
	var length := float(maxi(r.size.x, r.size.y))
	var width := float(mini(r.size.x, r.size.y)) - 0.4
	var landing := 1.2
	var run := length - landing - 0.2
	var dir := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	if rng.randf() < 0.5:
		dir = -dir
	_flight(_rect_mid(r) - dir * (length * 0.5 - 0.1), _frame(Vector3.UP, dir), width, run, minf(run / 1.5, 3.2), landing)


## Stairs that belong to a wall. They stand out from it and climb straight up it, or along it,
## always above head height so nothing on the floor runs into them.
func _wall_flights(i: int, count: int) -> void:
	var h: float = plan.areas[i]["h"]
	for w in _pick_walls(i, count, 4.0):
		var n: Vector3 = w["n"]
		var along: Vector3 = w["along"] * (1.0 if rng.randf() < 0.5 else -1.0)
		if h >= 8.0 and rng.randf() < 0.5:
			_flight(w["mid"] + Vector3(0, 2.6, 0), _frame(n, Vector3.UP), 2.2, minf(h - 4.6, 6.0), 1.8, 1.0)
		else:
			var run := minf(w["len"] - 2.6, 6.5)
			var y := clampf(h * 0.6, 3.8, h - 1.6)
			_flight(w["mid"] - along * (run + 1.0) * 0.5 + Vector3(0, y, 0), _frame(n, along), 2.2, run, 1.6, 1.0)


## A flight hanging off the ceiling, for whoever's down is up.
func _ceiling_flight(i: int) -> void:
	var r: Rect2i = plan.areas[i]["main"]
	if r.size.x < 10 or r.size.y < 10:
		return
	var h: float = plan.areas[i]["h"]
	var dir: Vector3 = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)][rng.randi() % 4]
	var c := area_center(i) + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
	_flight(c - dir * 3.0 + Vector3(0, h, 0), _frame(Vector3.DOWN, dir), 2.4, 5.0, 2.0, 1.0)


## A bulb on a cord that hangs toward its own down: from a wall it sticks out sideways.
func _lamp_from(at: Vector3, n: Vector3, cord := 1.4) -> void:
	var cyl := _cyl(0.012, 0.012, cord, at + n * cord * 0.5, m["dark"])
	cyl.basis = _frame(n, Vector3.UP if absf(n.y) < 0.5 else Vector3.RIGHT)
	var bulb := _sphere(0.1, 0.2, at + n * cord, G.emat(Color(1.0, 0.95, 0.85), 5.0))
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var l := OmniLight3D.new()
	l.light_color = m["light"]
	l.light_energy = 1.5
	l.omni_range = 9.0
	l.position = at + n * (cord + 0.2)
	here.add_child(l)


## A door in a wall that would only make sense if down were somewhere else: on its side, or upside down.
func _odd_door(w: Dictionary, h: float) -> void:
	var n: Vector3 = w["n"]
	var along: Vector3 = w["along"]
	var upv: Vector3 = [along, -along, Vector3.DOWN][rng.randi() % 3]
	var y := h - 1.45 if upv == Vector3.DOWN else clampf(h * 0.55, 3.2, h - 1.0)
	var c: Vector3 = w["mid"] + along * rng.randf_range(-0.3, 0.3) * (w["len"] - 3.2) + Vector3(0, y, 0)
	var root := Node3D.new()
	root.transform = Transform3D(Basis(upv.cross(n), upv, n), c)   # local up is the door's up, local +z comes out of the wall
	here.add_child(root)
	var q := QuadMesh.new()
	q.size = Vector2(1.1, 2.3)
	_mi(q, Vector3(0, 0, 0.02), m["void"], root)
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.14, 2.44, 0.12), Vector3(sx * 0.62, 0, 0.06), m["door"], false, root)
	_box(Vector3(1.38, 0.14, 0.12), Vector3(0, 1.22, 0.06), m["door"], false, root)
	_box(Vector3(1.5, 0.12, 0.5), Vector3(0, -1.21, 0.25), m["stair"], false, root)   # its doorstep, sticking out where its floor would be


## A table and two chairs filling rect r, in whatever frame xf says (upside down on a ceiling, say).
func _furniture(xf: Transform3D, r: Rect2i) -> void:
	var root := Node3D.new()
	root.transform = xf
	here.add_child(root)
	var tw := float(r.size.x) - 0.7
	var td := float(r.size.y) - 0.7
	_box(Vector3(tw, 0.08, td), Vector3(0, 0.74, 0), m["dark"], false, root)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(Vector3(0.07, 0.7, 0.07), Vector3(sx * (tw * 0.5 - 0.08), 0.35, sz * (td * 0.5 - 0.08)), m["dark"], false, root)
	var long_x := tw >= td
	for s in [-1.0, 1.0]:
		var ch := Node3D.new()
		ch.position = Vector3(s * (tw * 0.5 - 0.1), 0, 0) if long_x else Vector3(0, 0, s * (td * 0.5 - 0.1))
		ch.rotation.y = (PI * 0.5 if long_x else 0.0) + (PI if s > 0 else 0.0)
		root.add_child(ch)
		_box(Vector3(0.42, 0.05, 0.42), Vector3(0, 0.45, 0), m["dark"], false, ch)
		_box(Vector3(0.42, 0.5, 0.05), Vector3(0, 0.72, -0.2), m["dark"], false, ch)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_box(Vector3(0.04, 0.45, 0.04), Vector3(sx * 0.18, 0.22, sz * 0.18), m["dark"], false, ch)
	_collider(root, _shape_box(Vector3(tw, 0.8, td)), Vector3(0, 0.4, 0))


## The way on is a hatch in the ceiling. You have to walk up a wall to get to it.
func _ceiling_exit(cp: Vector3, h: float) -> void:
	exit_pos = cp + Vector3(0, h, 0)
	var root := Node3D.new()
	root.transform = Transform3D(Basis(Vector3.RIGHT, PI), exit_pos)   # upside down: local up points at the floor
	here.add_child(root)
	var q := QuadMesh.new()
	q.size = Vector2(1.1, 2.1)
	var hole := _mi(q, Vector3(0, 0.01, 0), m["void"], root)
	hole.rotation.x = -PI * 0.5
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.14, 0.12, 2.36), Vector3(sx * 0.62, 0.06, 0), m["door"], false, root)
		_box(Vector3(1.38, 0.12, 0.14), Vector3(0, 0.06, sx * 1.12), m["door"], false, root)
	var hinge := Node3D.new()
	hinge.position = Vector3(0, 0.05, -1.05)
	hinge.rotation.x = -1.9   # the hatch, flung open
	root.add_child(hinge)
	_box(Vector3(1.08, 0.05, 2.05), Vector3(0, 0, 1.02), m["dark"], false, hinge)
	var label := Label3D.new()
	label.text = "EXIT"
	label.font_size = 96
	label.pixel_size = 0.004
	label.outline_size = 0
	label.double_sided = true
	label.shaded = false
	label.modulate = Color(3.0, 0.2, 0.15)
	label.position = Vector3(0, 1.4, 1.3)
	root.add_child(label)
	var red := OmniLight3D.new()
	red.light_color = Color(1.0, 0.15, 0.1)
	red.light_energy = 1.4
	red.omni_range = 6.0
	red.position = Vector3(0, 1.4, 0.6)
	root.add_child(red)


func _tower_rect(i: int) -> Rect2i:
	for q in plan.islands:
		if q["area"] == i and q["kind"] == "tower":
			return q["rect"]
	return Rect2i()


## r with the hole cut out of it, as up to four rects.
func _cut(r: Rect2i, hole: Rect2i) -> Array:
	if hole.size == Vector2i.ZERO or not r.intersects(hole):
		return [r]
	var out := []
	for q in [Rect2i(r.position.x, r.position.y, r.size.x, hole.position.y - r.position.y),
			Rect2i(r.position.x, hole.end.y, r.size.x, r.end.y - hole.end.y),
			Rect2i(r.position.x, hole.position.y, hole.position.x - r.position.x, hole.size.y),
			Rect2i(hole.end.x, hole.position.y, r.end.x - hole.end.x, hole.size.y)]:
		if q.size.x > 0 and q.size.y > 0:
			out.append(q)
	return out


## The Penrose stair: a tower of four flights round a solid core, every flight going up. It is built
## four laps high, and once you climb into the third lap you are moved down one, onto a lap that
## looks the same in every direction, so up never ends. Down gets you back to the door.
func _penrose(r: Rect2i) -> void:
	var o := Vector3(r.position.x, 0, r.position.y)
	var top := LAP * 4.0 + 4.0
	tower = Rect2(o.x + 0.5, o.z + 0.5, 7.0, 7.0)
	# its surfaces repeat every lap, so being moved down one changes nothing you can see
	var mats := {}
	for k in ["wall", "floor", "stair"]:
		mats[k] = m[k].duplicate()
		mats[k].set_shader_parameter("wrap_y", LAP)
	var keep := m.duplicate()
	m.merge(mats, true)
	_box(Vector3(8.0, top, 0.5), o + Vector3(4.0, top * 0.5, 0.25), m["wall"])
	_box(Vector3(8.0, top, 0.5), o + Vector3(4.0, top * 0.5, 7.75), m["wall"])
	_box(Vector3(0.5, top, 7.0), o + Vector3(7.75, top * 0.5, 4.0), m["wall"])
	_box(Vector3(0.5, top, 5.0), o + Vector3(0.25, top * 0.5, 5.0), m["wall"])
	_box(Vector3(0.5, top - 2.6, 2.0), o + Vector3(0.25, 2.6 + (top - 2.6) * 0.5, 1.5), m["wall"])   # over the door
	_box(Vector3(3.0, top, 3.0), o + Vector3(4.0, top * 0.5, 4.0), m["wall"])   # the core
	_box(Vector3(8.0, 0.5, 8.0), o + Vector3(4.0, top + 0.25, 4.0), m["wall"])
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.14, 2.6, 0.14), o + Vector3(-0.05, 1.3, 1.5 + sx * 1.0), m["door"], false)
	var corners := [Vector3(1.5, 0, 1.5), Vector3(6.5, 0, 1.5), Vector3(6.5, 0, 6.5), Vector3(1.5, 0, 6.5)]
	var starts := [Vector3(2.5, 0, 1.5), Vector3(6.5, 0, 2.5), Vector3(5.5, 0, 6.5), Vector3(1.5, 0, 5.5)]
	var dirs := [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)]
	var step := LAP / 4.0
	for lap in range(-1, 3):
		var y0 := (lap + 1) * LAP
		for k in 4:
			var y := y0 + k * step
			# the bottom lap is solid down to the ground, the rest are slabs with room to walk under
			var under := y if lap < 0 else 0.3
			if under > 0.0:
				_box(Vector3(2.0, under, 2.0), o + corners[k] + Vector3(0, y - under * 0.5, 0), m["floor"])
				var along: Vector3 = dirs[k]
				var size := Vector3(3.0, under, 2.0) if along.x != 0.0 else Vector3(2.0, under, 3.0)
				_box(size, o + starts[k] + along * 1.5 + Vector3(0, y - under * 0.5, 0), m["stair"])
			_flight(o + starts[k] + Vector3(0, y, 0), _frame(Vector3.UP, dirs[k]), 2.0, 3.0, step, 0.0)
			var l := OmniLight3D.new()
			l.light_color = m["light"]
			l.light_energy = 1.4
			l.omni_range = 4.2
			l.position = o + corners[k] + Vector3(0, y + 2.4, 0)
			here.add_child(l)
	m = keep
	G.main.spawn_pickup("paint", o + corners[2] + Vector3(0, LAP + 2.0 * step + 0.05, 0))   # halfway up, for the trouble


func _physics_process(_delta: float) -> void:
	if tower.size == Vector2.ZERO or G.player == null or G.state != "play":
		return
	var p: Vector3 = G.player.global_position
	if p.y > LAP * 2.0 + 0.6 and tower.has_point(Vector2(p.x, p.z)):
		G.player.global_position.y -= LAP
		G.player.safe_pos.y = minf(G.player.safe_pos.y, LAP * 2.0)
		tower_laps += 1
		if tower_laps == 2:
			G.main.hud.flash_msg("these stairs keep going.")
		elif tower_laps == 4:
			G.main.hud.flash_msg("every flight goes up. try going down.")
