extends Level
class_name CastleRoom
## Dev room: a static copy of Rook & Rot's act one castle (dev/castle.scn, made by
## rooknrot's game/dev/na_export) with this game's enemies dropped in the great hall.
## Start it with `play.bat castle`. No floor plan: enemies walk straight at you.

const SCENE_PATH := "res://dev/castle.scn"
## Where you stand: inside the great hall's doors, looking down the hall.
const SPAWN := Vector3(0.0, 0.1, -58.5)
## Enemies turn up anywhere on the map: this many at the start, then one every
## REFILL seconds while fewer than that are alive. Never nearer you than NEAR metres.
const COUNT := 160
const REFILL := 5.0
const NEAR := 12.0
## What can turn up (roaches stay in the boss room).
const KINDS := [Enemy.Kind.RAT, Enemy.Kind.RAT, Enemy.Kind.RAT, Enemy.Kind.SHROOM,
		Enemy.Kind.MOTH, Enemy.Kind.MOTH, Enemy.Kind.RACCOON, Enemy.Kind.DEER]
## Neon line colours handed out to the castle's materials when you're high.
const LINES := [Color(1.0, 0.2, 0.9), Color(0.2, 1.0, 0.45), Color(0.2, 0.8, 1.0), Color(1.0, 0.55, 0.15), Color(0.6, 0.35, 1.0)]


func build(p_floor: int, _p_theme: String, seed_v: int) -> void:
	floor_num = p_floor
	theme = "castle"
	rng.seed = seed_v
	if not ResourceLoader.exists(SCENE_PATH):
		push_error("dev/castle.scn is missing: export it from rooknrot (game/dev/na_export)")
		return
	var castle: Node3D = (load(SCENE_PATH) as PackedScene).instantiate()
	add_child(castle)
	for sh in castle.get_node("Solid").get_children():
		_spots.append((sh as Node3D).position)
	_neon(castle)
	for l in castle.get_node("Lamps").get_children():
		(l as Light3D).shadow_enabled = false
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.62, 0.72, 0.95)
	moon.light_energy = 1.2
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 60.0
	moon.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(200.0), 0)
	add_child(moon)
	exit_pos = Vector3(0.0, -1000.0, 1e6)   # no way out: "go deeper" would only load the castle again


## Every collider's middle: spawns are rolled near one of these.
var _spots: Array = []
var _refill_t := 0.0
var _ready_to_spawn := false


## The first lot, once the castle's colliders are in the physics world.
func spawn_enemies() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	for i in COUNT:
		_spawn_one()
	_ready_to_spawn = true
	if G.main.testing:
		var box := AABB(G.main.enemies[0].global_position, Vector3.ZERO) if not G.main.enemies.is_empty() else AABB()
		for e in G.main.enemies:
			box = box.expand(e.global_position)
		print("[Info] castle: %d enemies from %d spots, spread over %s m" % [G.main.enemies.size(), _spots.size(), str(box.size.snapped(Vector3.ONE))])


## One enemy at a random spot: near a random collider, dropped onto whatever is
## under it (floor, roof, bridge, marsh bank) if that's flat enough to stand on.
func _spawn_one() -> bool:
	if _spots.is_empty():
		return false
	var space := get_world_3d().direct_space_state
	for attempt in 30:
		var c: Vector3 = _spots[rng.randi() % _spots.size()]
		var top := c + Vector3(rng.randf_range(-4.0, 4.0), 30.0, rng.randf_range(-4.0, 4.0))
		var q := PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 80.0, 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or (hit["normal"] as Vector3).y < 0.7:
			continue
		var at: Vector3 = hit["position"]
		if G.player != null and at.distance_to(G.player.global_position) < NEAR:
			continue
		var kind: int = KINDS[rng.randi() % KINDS.size()]
		G.main.spawn_enemy(kind, at + (Vector3.UP * 3.0 if kind == Enemy.Kind.MOTH else Vector3.ZERO))
		return true
	return false


## Swap the castle's plain materials for this game's neon ones (sober they look the same).
func _neon(root: Node) -> void:
	var done := {}
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (n as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null or mat.emission_enabled or mat.metallic > 0.0:
				continue   # lamps and windows keep their glow, the water its shine
			if not done.has(mat):
				var nm := G.neon_mat(mat.albedo_color, LINES[done.size() % LINES.size()], 1.5, 0.0, 1.0, 0.3)
				nm.set_shader_parameter("blotch", 0.2)
				nm.set_shader_parameter("use_vertex", mat.vertex_color_use_as_albedo)
				done[mat] = nm
			mesh.surface_set_material(s, done[mat])


func _process(delta: float) -> void:
	if not _ready_to_spawn or G.state != "play":
		return
	_refill_t += delta
	if _refill_t >= REFILL:
		_refill_t = 0.0
		if G.main.enemies.size() < COUNT:
			_spawn_one()


func open_exit(_away_from: Vector3) -> void:
	pass


func area_of(_p: Vector3) -> int:
	return 1


func area_center(_i: int) -> Vector3:
	return SPAWN


func start_pos() -> Vector3:
	return SPAWN


func next_waypoint(_from: Vector3, to: Vector3) -> Vector3:
	return to


func reachable_spot(p: Vector3) -> Vector3:
	return p
