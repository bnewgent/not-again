extends Node
## Visual dev room. play.bat visuals to launch. 1-7 switch modes.

const TAU := 6.283185

const MODES := [
	["CURRENT",      "baseline  |  full spectrum"],
	["COLD SNAP",    "reversed swirl x1.8  |  aberration x2.8  |  cyan/blue band (~80 deg)"],
	["TOXIC",        "speed x2.8  |  melt freq x3.5  |  scanlines x5  |  green band (~80 deg)"],
	["MOLTEN",       "speed x0.3  |  breathing x3.5  |  double vision x3  |  warm band: amber/orange/red (~30 deg)"],
	["VOID",         "near-still  |  aberration x4.5  |  nearly monochrome  |  shot swells reverb"],
	["KALEIDOSCOPE", "speed x2  |  swirl x2.2  |  kaleido blended  |  pink/purple band (~100 deg)"],
	["COMBO",        "aberration x2.8  |  cyan/blue band (~80 deg)"],
]

const MODE_HUE := [0.0, 0.57, 0.32, 0.08, 0.0, 0.72, 0.55]
const MODE_HUE_RANGE := [TAU, 0.8, 1.4, 0.5, 0.08, 1.8, 1.4]

var mode := 0
var ripple_t := -1.0
var prev_shots := 0
var label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var main = G.main
	G.runs = 1
	G.floor_num = main.start_floor
	main.player.reset_run()
	main.player.has_gun = true
	main.player.chamber = 6
	main.player.pocket = 99
	G.state = "play"
	main.load_floor(main.start_floor)
	main.peace = false
	main.mus.muted = true
	main.hud.visible = true
	prev_shots = main.player.shots
	G.fumes = 0.7
	G.trip = 0.4
	_set_mode(0)
	_build_label()


func _build_label() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	label = Label.new()
	label.position = Vector2(14, 10)
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.95, 0.93, 0.86, 0.8))
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override("outline_size", 5)
	layer.add_child(label)
	_update_label()


func _update_label() -> void:
	var lines := ""
	for i in MODES.size():
		var m: Array = MODES[i]
		if i == mode:
			lines += "[%d] %s  —  %s\n" % [i + 1, m[0], m[1]]
		else:
			lines += "[%d] %s\n" % [i + 1, m[0]]
	label.text = lines


func _set_mode(m: int) -> void:
	mode = m
	var main = G.main
	main.post_mat.set_shader_parameter("vis_mode", mode)
	main.post_mat.set_shader_parameter("ripple_t", -1.0)
	ripple_t = -1.0
	RenderingServer.global_shader_parameter_set("vis_hue", MODE_HUE[mode])
	RenderingServer.global_shader_parameter_set("vis_hue_range", MODE_HUE_RANGE[mode])
	_apply_audio(main)
	if label != null:
		_update_label()


func _apply_audio(main) -> void:
	AudioServer.set_bus_effect_enabled(0, 2, true)
	match mode:
		0:
			main.reverb.room_size = 0.85
			main.reverb.wet = 0.22
			main.phaser.depth = 0.9
			main.phaser.rate_hz = 0.12
			main.lowpass.cutoff_hz = 2200.0
		1:   # cold snap — big reverb, open highs, no phaser
			main.reverb.room_size = 0.98
			main.reverb.wet = 0.5
			main.phaser.depth = 0.0
			main.phaser.rate_hz = 0.1
			main.lowpass.cutoff_hz = 10000.0
		2:   # toxic — tight room, buzzy phaser
			main.reverb.room_size = 0.25
			main.reverb.wet = 0.07
			main.phaser.depth = 1.5
			main.phaser.rate_hz = 0.45
			main.lowpass.cutoff_hz = 20000.0
		3:   # molten — massive reverb, heavy low-pass
			main.reverb.room_size = 0.98
			main.reverb.wet = 0.65
			main.phaser.depth = 0.5
			main.phaser.rate_hz = 0.05
			main.lowpass.cutoff_hz = 800.0
		4:   # void — dry, shot swells it
			main.reverb.room_size = 0.4
			main.reverb.wet = 0.04
			main.phaser.depth = 0.0
			main.lowpass.cutoff_hz = 20000.0
		5:   # kaleidoscope
			main.reverb.room_size = 0.95
			main.reverb.wet = 0.65
			main.phaser.depth = 1.8
			main.phaser.rate_hz = 0.38
			main.lowpass.cutoff_hz = 1600.0
		6:   # drift
			main.reverb.room_size = 0.88
			main.reverb.wet = 0.3
			main.phaser.depth = 0.7
			main.phaser.rate_hz = 0.15
			main.lowpass.cutoff_hz = 3000.0


func _process(delta: float) -> void:
	if G.state != "play":
		return
	var main = G.main
	main.player.can_charge = 100.0
	main.player.pocket = maxi(main.player.pocket, 6)
	main.input_block = 0.0
	if main.player.shots != prev_shots:
		prev_shots = main.player.shots
		_trigger_ripple(main)
	if ripple_t >= 0.0:
		ripple_t = maxf(-1.0, ripple_t - delta * 0.9)
		main.post_mat.set_shader_parameter("ripple_t", ripple_t)


func _trigger_ripple(main) -> void:
	ripple_t = 1.0
	main.post_mat.set_shader_parameter("ripple_pos", Vector2(0.5, 0.5))
	main.post_mat.set_shader_parameter("ripple_t", ripple_t)
	if mode == 4:
		main.reverb.wet = 0.9
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			if mode == 4:
				main.reverb.wet = 0.04)


func _unhandled_input(event: InputEvent) -> void:
	if G.state != "play":
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode
		for i in MODES.size():
			if k == KEY_1 + i:
				_set_mode(i)
				get_viewport().set_input_as_handled()
				return
