extends Node
## Global game state (autoload "G").

const NEON := preload("res://shaders/neon_surface.gdshader")

var main = null
var player = null
var level = null
var state := "title"   # title, play, paused, dead
var fumes := 0.0       # 0..1, from huffing paint
var trip := 0.0        # 0..1, from shrooms / spores
var floor_num := 1
var runs := 0
var kills := 0
var sounds := {}
var binds := {}        # action -> {"keys": [...], "buttons": [...]}, filled by main._bind


## Is any key/button bound to this action physically held right now?
## Reads raw key/button state, so a held modifier (like Shift) can never stop
## another action from registering the way modifier-matching in the action map can.
var held_override := {}   # test runs press buttons through this


func held(action: String) -> bool:
	if held_override.has(action):
		return held_override[action]
	var b = binds.get(action)
	if b == null:
		return Input.is_action_pressed(action)
	for k in b["keys"]:
		if Input.is_physical_key_pressed(k):
			return true
	for m in b["buttons"]:
		if Input.is_mouse_button_pressed(m):
			return true
	return false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	sounds = Sfx.build_all()


func _process(_delta: float) -> void:
	RenderingServer.global_shader_parameter_set("fumes", fumes)
	RenderingServer.global_shader_parameter_set("trip", trip)


func enemy_time_scale() -> float:
	return lerpf(1.0, 0.5, clampf(fumes, 0.0, 1.0))


func theme_for(n: int) -> String:
	return ["basement", "laundry", "theater", "woods", "cellar"][(n - 1) % 5]


func floor_title(n: int) -> String:
	var names := {
		"basement": "THE BASEMENT",
		"laundry": "THE LAUNDRY ROOM",
		"theater": "THE CINEMA (WHERE THE LAUNDRY ROOM WAS)",
		"woods": "THE WOODS (BEHIND THE SCREEN)",
		"cellar": "THE ROOT CELLAR",
	}
	var s: String = names[theme_for(n)]
	if n > 5:
		s += " (DEEPER)"
	return "FLOOR %d  //  %s" % [n, s]


func neon_mat(base: Color, line: Color, grid := 2.0, base_line := 0.1, wobble := 1.0, grime := 0.5, rough := 0.85, metal := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = NEON
	m.set_shader_parameter("base_color", base)
	m.set_shader_parameter("line_color", line)
	m.set_shader_parameter("grid", grid)
	m.set_shader_parameter("base_line", base_line)
	m.set_shader_parameter("wobble", wobble)
	m.set_shader_parameter("grime", grime)
	m.set_shader_parameter("rough", rough)
	m.set_shader_parameter("metallic_v", metal)
	return m


func emat(col: Color, energy := 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col * 0.3
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	return m


func play(sname: String, pos = null, vol_db := 0.0, pitch := 1.0) -> void:
	if not sounds.has(sname):
		return
	if pos == null or main == null:
		var p := AudioStreamPlayer.new()
		p.stream = sounds[sname]
		p.volume_db = vol_db
		p.pitch_scale = pitch
		add_child(p)
		p.play()
		p.finished.connect(p.queue_free)
	else:
		var p3 := AudioStreamPlayer3D.new()
		p3.stream = sounds[sname]
		p3.volume_db = vol_db
		p3.pitch_scale = pitch
		p3.unit_size = 6.0
		p3.max_distance = 70.0
		main.world.add_child(p3)
		p3.global_position = pos
		p3.play()
		p3.finished.connect(p3.queue_free)
