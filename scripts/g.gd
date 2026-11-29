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

## The trip palette (mirror of shaders/palette.gdshaderinc): amber, teal, bone, coral.
const PAL := [Color(1.0, 0.52, 0.16), Color(0.06, 0.7, 0.64), Color(0.95, 0.87, 0.7), Color(1.0, 0.26, 0.3)]
const PAL_WEIGHTS := [0.4, 0.35, 0.1, 0.15]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	sounds = Sfx.build_all()


func _process(_delta: float) -> void:
	RenderingServer.global_shader_parameter_set("fumes", vis_fumes())
	RenderingServer.global_shader_parameter_set("trip", vis_trip())


## What the eyes and ears get. Gameplay uses raw fumes/trip; visuals and audio use these eased
## curves so a hit or two is a hint, the middle builds, and full-on only arrives near the top.
## raw 0.2 -> 0.03, 0.4 -> 0.13, 0.6 -> 0.33, 0.8 -> 0.61, 1.0 -> 1.0
func vis_fumes() -> float:
	return pow(clampf(fumes, 0.0, 1.0), 2.2)


func vis_trip() -> float:
	return pow(clampf(trip, 0.0, 1.0), 1.7)


## A palette colour, weighted toward the two main ones. Pass an rng for seeded level gen.
func pal_pick(r: RandomNumberGenerator = null) -> Color:
	var x := r.randf() if r != null else randf()
	for i in PAL.size():
		x -= PAL_WEIGHTS[i]
		if x <= 0.0:
			return PAL[i]
	return PAL[0]


func enemy_time_scale() -> float:
	return lerpf(1.0, 0.5, clampf(fumes, 0.0, 1.0))


func theme_for(n: int) -> String:
	return ["basement", "theater", "space"][(n - 1) % 3]


func floor_title(n: int) -> String:
	var names := {
		"basement": "THE BASEMENT",
		"theater": "THE CINEMA (WHERE THE LAUNDRY ROOM WAS)",
		"space": "OUTER SPACE, SOMEHOW",
	}
	var s: String = names[theme_for(n)]
	if n > 3:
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
