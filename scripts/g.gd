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
var binds := {}        # action -> {"keys": [...], "buttons": [...]}, see load_controls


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


# ---------------------------------------------------------------- controls

const SETTINGS_PATH := "user://settings.cfg"
## What you can rebind, in the order the pause screen lists them: [action, label].
const ACTIONS := [
	["move_forward", "MOVE FORWARD"], ["move_back", "MOVE BACK"],
	["move_left", "STRAFE LEFT"], ["move_right", "STRAFE RIGHT"],
	["jump", "JUMP"], ["fire", "FIRE / LOAD A ROUND"],
	["reload", "CYLINDER OPEN / SHUT"], ["huff", "HUFF PAINT"],
	["melee", "NAIL BAT"], ["interact", "PICK UP / GO DEEPER"],
]
## Factory bindings: action -> {"keys": [physical keycodes], "buttons": [mouse buttons]}.
## Esc always pauses and is not rebindable.
const DEFAULT_BINDS := {
	"move_forward": {"keys": [KEY_W, KEY_UP], "buttons": []},
	"move_back": {"keys": [KEY_S, KEY_DOWN], "buttons": []},
	"move_left": {"keys": [KEY_A, KEY_LEFT], "buttons": []},
	"move_right": {"keys": [KEY_D, KEY_RIGHT], "buttons": []},
	"jump": {"keys": [KEY_SPACE], "buttons": []},
	"reload": {"keys": [KEY_R], "buttons": []},
	"interact": {"keys": [KEY_E], "buttons": []},
	"melee": {"keys": [KEY_F, KEY_V], "buttons": [MOUSE_BUTTON_MIDDLE]},
	"fire": {"keys": [], "buttons": [MOUSE_BUTTON_LEFT]},
	"huff": {"keys": [KEY_Q], "buttons": [MOUSE_BUTTON_RIGHT]},
	"pause": {"keys": [KEY_ESCAPE], "buttons": []},
}
var invert_y := false
## The settings screen's sliders: id -> [least, most]. The values are kept as they're used.
const SLIDERS := {"mouse_speed": [0.2, 3.0], "fov": [60.0, 110.0], "vol_all": [0.0, 1.0], "vol_music": [0.0, 1.0]}
const SLIDER_DEFAULTS := {"mouse_speed": 1.0, "fov": 82.0, "vol_all": 1.0, "vol_music": 1.0}
var tuned := SLIDER_DEFAULTS.duplicate()
var fullscreen := false
var _persist := false   # test runs never read or write settings.cfg


## Factory bindings, then whatever settings.cfg changed. Test runs ignore the file.
func load_controls(use_saved: bool) -> void:
	for a in DEFAULT_BINDS:
		binds[a] = DEFAULT_BINDS[a].duplicate(true)
	invert_y = false
	_persist = use_saved
	if use_saved:
		var cf := ConfigFile.new()
		if cf.load(SETTINGS_PATH) == OK:
			invert_y = cf.get_value("mouse", "invert_y", false)
			fullscreen = cf.get_value("settings", "fullscreen", false)
			for s in SLIDERS:
				tuned[s] = clampf(float(cf.get_value("settings", s, SLIDER_DEFAULTS[s])), SLIDERS[s][0], SLIDERS[s][1])
			_apply_volume()
			for a in ACTIONS:
				var v = cf.get_value("controls", a[0], null)
				if v is Dictionary and v.has("keys") and v.has("buttons"):
					binds[a[0]] = {"keys": Array(v["keys"]), "buttons": Array(v["buttons"])}
	for a in binds:
		_push_bind(a)


func save_controls() -> void:
	if not _persist:
		return
	var cf := ConfigFile.new()
	cf.load(SETTINGS_PATH)
	cf.set_value("mouse", "invert_y", invert_y)
	cf.set_value("settings", "fullscreen", fullscreen)
	for s in SLIDERS:
		cf.set_value("settings", s, tuned[s])
	for a in ACTIONS:
		cf.set_value("controls", a[0], binds[a[0]])
	cf.save(SETTINGS_PATH)


## Where a slider sits, 0..1.
func slider(id: String) -> float:
	return inverse_lerp(SLIDERS[id][0], SLIDERS[id][1], tuned[id])


func set_slider(id: String, k: float) -> void:
	tuned[id] = lerpf(SLIDERS[id][0], SLIDERS[id][1], clampf(k, 0.0, 1.0))
	if id == "vol_all":
		_apply_volume()


func slider_text(id: String) -> String:
	match id:
		"mouse_speed":
			return "%.2f" % tuned[id]
		"fov":
			return "%d" % roundi(tuned[id])
	return "%d%%" % roundi(tuned[id] * 100.0)


func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(tuned["vol_all"], 0.0001)))


func reset_controls() -> void:
	var keep := _persist
	var inv := invert_y
	load_controls(false)
	invert_y = inv
	_persist = keep
	save_controls()


## Bind one key or mouse button to an action, replacing what it had. Whatever else
## had that input loses it.
func rebind(action: String, key: int, button: int) -> void:
	for a in ACTIONS:
		var b: Dictionary = binds[a[0]]
		b["keys"].erase(key)
		b["buttons"].erase(button)
	binds[action] = {"keys": [key] if key != 0 else [], "buttons": [button] if button != 0 else []}
	for a in ACTIONS:
		_push_bind(a[0])
	save_controls()


func _push_bind(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	for k in binds[action]["keys"]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)
	for b in binds[action]["buttons"]:
		var mb := InputEventMouseButton.new()
		mb.button_index = b
		InputMap.action_add_event(action, mb)


## "W / UP", "LMB", or "(unbound)".
func bind_name(action: String) -> String:
	var b: Dictionary = binds.get(action, {"keys": [], "buttons": []})
	var names: Array = []
	for k in b["keys"]:
		names.append(OS.get_keycode_string(k).to_upper())
	for m in b["buttons"]:
		names.append({MOUSE_BUTTON_LEFT: "LMB", MOUSE_BUTTON_RIGHT: "RMB", MOUSE_BUTTON_MIDDLE: "MMB",
				MOUSE_BUTTON_XBUTTON1: "MOUSE 4", MOUSE_BUTTON_XBUTTON2: "MOUSE 5"}.get(m, "MOUSE %d" % m))
	return " / ".join(names) if not names.is_empty() else "(unbound)"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	sounds = Sfx.build_all()


## The colours strobe because hue = fumes * TIME, so they go as fast as the fumes climb. These two climb
## no faster than fumes and trip did before HUFF_PACE, so a quicker huff doesn't mean quicker strobing.
## For the hue * TIME lines only. (jumps, like a floor mushroom, go straight through)
var hue_fumes := 0.0
var hue_trip := 0.0
var _was := Vector2.ZERO


func _follow(hue: float, was: float, now: float, rate: float, delta: float) -> float:
	if absf(now - was) > 0.05:
		hue += now - was
	return move_toward(hue, now, rate * delta)


func _process(delta: float) -> void:
	hue_fumes = _follow(hue_fumes, _was.x, fumes, 0.15, delta)
	hue_trip = _follow(hue_trip, _was.y, trip, 0.07, delta)
	_was = Vector2(fumes, trip)
	RenderingServer.global_shader_parameter_set("hue_fumes", hue_fumes)
	RenderingServer.global_shader_parameter_set("hue_trip", hue_trip)
	RenderingServer.global_shader_parameter_set("fumes", fumes)
	RenderingServer.global_shader_parameter_set("trip", trip)


func enemy_time_scale() -> float:
	return lerpf(1.0, 0.5, clampf(fumes, 0.0, 1.0))


func theme_for(n: int) -> String:
	return ["basement", "house", "theater", "cellar", "woods", "jungle"][(n - 1) % 6]   # (the laundry, the club and the carnival are out of the rotation)


func floor_title(n: int) -> String:
	var names := {
		"basement": "THE BASEMENT",
		"laundry": "THE LAUNDRY ROOM",
		"club": "THE CLUB",
		"carnival": "THE CARNIVAL",
		"house": "THE OLD HOUSE",
		"theater": "THE CINEMA",
		"woods": "THE WOODS",
		"jungle": "THE JUNGLE",
		"cellar": "THE ROOT CELLAR",
	}
	return "FLOOR %d  //  %s" % [n, names[theme_for(n)]]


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


func play(sname: String, pos = null, vol_db := 0.0, pitch := 1.0, bus := "Master") -> void:
	if not sounds.has(sname):
		return
	if pos == null or main == null:
		var p := AudioStreamPlayer.new()
		p.stream = sounds[sname]
		p.volume_db = vol_db
		p.pitch_scale = pitch
		p.bus = bus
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
