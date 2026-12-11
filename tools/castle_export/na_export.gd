extends Node3D
## Builds Rook & Rot's act one castle (as its dev/castle/castle_test.gd does) and saves
## a static copy (meshes with plain materials, colliders, lamps) as NOT AGAIN's
## dev/castle.scn. It runs inside the rooknrot project, so copy this folder in first:
##
##   cp -r tools/castle_export ../rooknrot/game/dev/na_export && rm ../rooknrot/game/dev/na_export/.gdignore
##   ./Godot_v4.7.2-stable_win64.exe --headless --audio-driver Dummy --path ../rooknrot/game \
##       res://dev/na_export/na_export.tscn -- --out="<absolute path to this repo>/dev/castle.scn"
##   rm -r ../rooknrot/game/dev/na_export
##
## Built headless, multimeshes come out empty, so they are skipped (a few reeds and the like).

const PLAYER := preload("res://world/player/player.tscn")

var _act: CastleAct
var _run: RookRun
var _frames := 0
var _out := ""
var _skipped := {}
var _counts := {"mesh": 0, "multimesh": 0, "shape": 0, "light": 0}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.substr(6)
	_run = RookRun.start("lantern", 0, 7, 0.0)
	while _run.get_screen().kind == "draft":
		_run.draft_pick(_run.get_screen().options[0])
	_run.begin_act()
	var player: Player = PLAYER.instantiate()
	add_child(player)
	var board := CarriedBoard.new()
	add_child(board)
	board.build(6, 6, 1)
	board.state = CarriedBoard.State.CARRIED
	board.follow = player.head()
	board.tucked = true
	_act = CastleAct.new()
	_act.free_all = true
	_act.castle_layout = "three_two"
	_act.host(player, board, null)
	add_child(_act)
	_act.build(_run.layout(), 1, _run)
	_act.refresh(_run, false)
	_act.world.lowered()
	_act.world.inside.set_doors(1.0)   # the gatehouse's inner doors
	_act.world.climb.set_door(1.0)     # the landing door, out to the towers
	_act.world.outside.set_weather(false)


func _process(_delta: float) -> void:
	_frames += 1
	if _frames < 20:
		return
	set_process(false)
	var root := Node3D.new()
	root.name = "Castle"
	var body := StaticBody3D.new()
	body.name = "Solid"
	root.add_child(body)
	var lights := Node3D.new()
	lights.name = "Lamps"
	root.add_child(lights)
	var meshes := Node3D.new()
	meshes.name = "Meshes"
	root.add_child(meshes)
	_walk(_act, meshes, body, lights)
	for n in [body, lights, meshes]:
		_own(n, root)
	print("[export] counts ", _counts)
	print("[export] skipped shaders ", _skipped)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, _out, ResourceSaver.FLAG_BUNDLE_RESOURCES | ResourceSaver.FLAG_COMPRESS)
	print("[export] saved %s: %s" % [_out, error_string(err)])
	get_tree().quit()


func _own(n: Node, root: Node) -> void:
	n.owner = root
	for c in n.get_children():
		_own(c, root)


func _walk(n: Node, meshes: Node3D, body: StaticBody3D, lights: Node3D) -> void:
	if n is Node3D and not (n as Node3D).is_visible_in_tree() and not n is CollisionObject3D:
		# hidden visuals still can hold colliders below them
		_walk_shapes_only(n, body)
		return
	if n is MeshInstance3D:
		_mesh(n, meshes)
	elif n is CollisionShape3D:
		_shape(n, body)
	elif n is OmniLight3D or n is SpotLight3D:
		_light(n, lights)
	for c in n.get_children():
		_walk(c, meshes, body, lights)


func _walk_shapes_only(n: Node, body: StaticBody3D) -> void:
	if n is CollisionShape3D:
		_shape(n, body)
	for c in n.get_children():
		_walk_shapes_only(c, body)


func _mesh(src: MeshInstance3D, into: Node3D) -> void:
	if src.mesh == null:
		return
	var mesh: Mesh = src.mesh.duplicate()
	var keep := false
	for s in mesh.get_surface_count():
		var m: Material = src.material_override
		if m == null:
			m = src.get_surface_override_material(s)
		if m == null:
			m = mesh.surface_get_material(s)
		var plain := _plain(m)
		if plain != null:
			keep = true
		mesh.surface_set_material(s, plain)
	if not keep:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = src.global_transform
	mi.cast_shadow = src.cast_shadow
	into.add_child(mi)
	_counts.mesh += 1


func _multimesh(src: MultiMeshInstance3D, into: Node3D) -> void:
	if src.multimesh == null or src.multimesh.mesh == null:
		return
	var mm: MultiMesh = src.multimesh.duplicate()
	var mesh: Mesh = mm.mesh.duplicate()
	var keep := false
	for s in mesh.get_surface_count():
		var m: Material = src.material_override
		if m == null:
			m = mesh.surface_get_material(s)
		var plain := _plain(m)
		if plain != null:
			keep = true
		mesh.surface_set_material(s, plain)
	if not keep:
		return
	mm.mesh = mesh
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.transform = src.global_transform
	into.add_child(mmi)
	_counts.multimesh += 1


func _shape(src: CollisionShape3D, body: StaticBody3D) -> void:
	if src.disabled or src.shape == null:
		return
	var owner_body := src.get_parent()
	if not (owner_body is StaticBody3D or owner_body is AnimatableBody3D):
		return
	if (owner_body as CollisionObject3D).collision_layer & 1 == 0:
		return
	var c := CollisionShape3D.new()
	c.shape = src.shape
	c.transform = src.global_transform
	body.add_child(c)
	_counts.shape += 1


func _light(src: Light3D, into: Node3D) -> void:
	var l: Light3D = src.duplicate(0)
	for c in l.get_children():
		l.remove_child(c)
		c.free()
	l.set_script(null)
	l.transform = src.global_transform
	l.light_cull_mask = 0xFFFFF
	into.add_child(l)
	_counts.light += 1


var _cache := {}


## A plain StandardMaterial3D for a linocut one, null for what isn't worth keeping.
func _plain(m: Material) -> Material:
	if m == null:
		var d := StandardMaterial3D.new()
		d.albedo_color = Color(0.5, 0.5, 0.5)
		return d
	if _cache.has(m):
		return _cache[m]
	var out: Material = null
	if m is StandardMaterial3D or m is ORMMaterial3D:
		out = m
		if (m as BaseMaterial3D).albedo_texture is ViewportTexture:
			out = m.duplicate()
			out.albedo_texture = null
	elif m is ShaderMaterial:
		var sm := m as ShaderMaterial
		var albedo = sm.get_shader_parameter("albedo")
		if albedo is Color:
			var s := StandardMaterial3D.new()
			s.albedo_color = albedo
			s.roughness = 0.9
			if sm.get_shader_parameter("use_vertex_color") == true:
				s.vertex_color_use_as_albedo = true
			var tex = sm.get_shader_parameter("albedo_map")
			if sm.get_shader_parameter("use_map") == true and tex is Texture2D and not tex is ViewportTexture:
				s.albedo_texture = tex
			var em = sm.get_shader_parameter("emission")
			if em is Color and (em as Color).get_luminance() > 0.001:
				s.emission_enabled = true
				s.emission = em
				var e = sm.get_shader_parameter("emission_energy")
				s.emission_energy_multiplier = e if e is float else 1.0
			if sm.get_shader_parameter("outside_own") == true:
				s.cull_mode = BaseMaterial3D.CULL_DISABLED
			out = s
		elif sm.shader and sm.shader.resource_path.ends_with("castle_water.gdshader"):
			var w := StandardMaterial3D.new()
			w.albedo_color = Color(0.05, 0.07, 0.06)
			w.roughness = 0.08
			w.metallic = 0.3
			out = w
		else:
			var key := sm.shader.resource_path if sm.shader else "?"
			_skipped[key] = _skipped.get(key, 0) + 1
	_cache[m] = out
	return out
