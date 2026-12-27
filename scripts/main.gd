extends Node
## PAINT HUFFING SIMULATOR - game manager. Builds everything in code.
const BEAR_TRAP := preload("res://scripts/bear_trap.gd")
const MUSIC := preload("res://scripts/music.gd")

const POST := preload("res://shaders/postfx.gdshader")

var world: Node3D
var level: Level
var player: Player
var env: Environment
var post_mat: ShaderMaterial
var hud: HUD
var menu: Menu
var music: AudioStreamPlayer
var mus   # music.gd
var enemies: Array = []
var npcs: Array = []
var boss = null
var shake_amt := 0.0
var dead_t := 0.0
var input_block := 0.0
## true at the start of each floor: nothing wakes up until you leave the first room or fire
var peace := true
var lowpass: AudioEffectLowPassFilter
var reverb: AudioEffectReverb
var huff_mix := 0.0       # 0..1, eases in and out with the huff
var reverb_mix := 0.04
var slow_hold := 0.0      # seconds bullet time still hangs on after you stop huffing
var slow_target := 1.0
const SLOW_MIN := 0.45  # the slowest bullet time gets
var phaser: AudioEffectPhaser
var base_fog := Color(0.1, 0.06, 0.04)
var base_ambient := 0.35
const DAY_SKY := Color(0.55, 0.62, 0.45)   # what shows through the jungle canopy

# debug screenshot mode: godot --path . -- --shot=out.png --floor=2 --fumes=0.6
var start_floor := 1
var bullets_home := false   # the boss is dead: every bullet flies back to you
var boss_pick := "roach"     # or "elephant"
var rebinding := ""   # the action waiting for a key on the pause screen
var woods_loop := false   # play.bat woods (or jungle): every floor is a fresh woods, dying starts you in the woods again
var testing := false   # any "-- --flag" run: never touches the real mouse or takes focus
var watch_kind := ""   # play.bat watch KIND: spectate one enemy going at a dummy of you (watch.gd)
var watch = null
var visuals = null   # play.bat visuals: psychedelic visual dev room
var shot_path := ""
var shot_frames := 0
var shot_fumes := 0.0
var shot_trip := 0.0
var shot_floor := 1
var shot_yaw := 0.0
var shot_pitch := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	G.main = self
	for a in OS.get_cmdline_user_args():
		if a == "--start=woods":   # the woods, over and over
			woods_loop = true
			start_floor = 5
		elif a == "--start=jungle":   # same for the jungle
			woods_loop = true
			start_floor = 6
		elif a == "--start=elephant":   # the other boss, being tried out. not in the normal run
			boss_pick = "elephant"
			start_floor = 4
		elif a.begins_with("--watch"):   # a window you use, so not a test. no kind: the rat, Tab for the rest
			watch_kind = a.substr(8) if a.length() > 8 else "rat"
			if watch_kind == "":
				watch_kind = "rat"
		elif a == "--high":
			pass   # the dev room's high look (watch.gd and --bosslook read it): not a test by itself
		elif a == "--visuals":
			pass   # visual dev room (visuals.gd): interactive, not a test
		elif a.begins_with("--start="):   # a normal game, just from a later floor
			start_floor = maxi(1, a.substr(8).to_int())
		else:
			testing = true
			if a.begins_with("--boss="):
				boss_pick = a.substr(7)
	if testing:
		get_window().unfocusable = true
	_setup_input()
	_setup_audio()
	world = Node3D.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	player = Player.new()
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(player)
	G.player = player
	_setup_env()
	_setup_canvas()
	_parse_args()
	if watch_kind != "":
		watch = load("res://scripts/watch.gd").new()
		add_child(watch)
		watch.start(watch_kind)
		if shot_end_override > 0:
			shot_end = shot_end_override
	elif "--visuals" in OS.get_cmdline_user_args():
		_grab_mouse()
		visuals = load("res://scripts/visuals.gd").new()
		add_child(visuals)
	elif shot_path != "" and not ("--title" in OS.get_cmdline_user_args()):
		_start_shot()
	else:
		start_title()


# ---------------------------------------------------------------- setup

func _setup_input() -> void:
	G.load_controls(not testing)
	if G.fullscreen and not testing:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _key_bound(k: int) -> bool:
	for a in G.binds:
		if k in G.binds[a]["keys"]:
			return true
	return false


## Waiting for the new key: the next key or mouse button press takes the action. Esc cancels.
func _catch_rebind(event: InputEvent) -> void:
	var key := 0
	var button := 0
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			rebinding = ""
			get_viewport().set_input_as_handled()
			return
		key = event.physical_keycode
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
			button = event.button_index
	if key == 0 and button == 0:
		return
	G.rebind(rebinding, key, button)
	rebinding = ""
	get_viewport().set_input_as_handled()


func _setup_audio() -> void:
	lowpass = AudioEffectLowPassFilter.new()
	lowpass.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(0, lowpass)
	reverb = AudioEffectReverb.new()
	reverb.room_size = 0.85
	reverb.wet = 0.04
	AudioServer.add_bus_effect(0, reverb)
	phaser = AudioEffectPhaser.new()   # a faint slow swirl while you trip. it used to be a siren
	phaser.depth = 0.3
	phaser.feedback = 0.15
	phaser.rate_hz = 0.12
	phaser.range_min_hz = 300.0
	phaser.range_max_hz = 1600.0
	AudioServer.add_bus_effect(0, phaser)
	AudioServer.set_bus_effect_enabled(0, 2, false)
	mus = MUSIC.new()
	add_child(mus)
	music = mus.player
	mus.start()


func _setup_env() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR   # every floor is indoors
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.15
	we.environment = env
	add_child(we)


func _setup_canvas() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 1
	add_child(cl)
	var cr := ColorRect.new()
	cr.set_anchors_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_mat = ShaderMaterial.new()
	post_mat.shader = POST
	cr.material = post_mat
	cl.add_child(cr)
	var cl2 := CanvasLayer.new()
	cl2.layer = 2
	add_child(cl2)
	hud = HUD.new()
	cl2.add_child(hud)
	menu = Menu.new()
	cl2.add_child(menu)


func _apply_theme(theme: String) -> void:
	env.background_color = Color(0.07, 0.09, 0.14) if theme == "woods" else DAY_SKY if theme == "jungle" else Color(0.045, 0.04, 0.07) if theme == "carnival" else Color.BLACK   # night sky
	match theme:
		"jungle":
			# day, somewhere above the canopy. down here it's green haze and what the leaves let through
			env.ambient_light_color = Color(0.66, 0.72, 0.56)
			env.ambient_light_energy = 2.5
			base_fog = Color(0.4, 0.47, 0.31)
			env.fog_density = 0.026
		"woods":
			env.ambient_light_color = Color(0.4, 0.47, 0.6)
			env.ambient_light_energy = 2.1
			base_fog = Color(0.13, 0.16, 0.22)   # moonlit mist: far trees go grey-blue, not black
			env.fog_density = 0.028
		"basement":
			env.ambient_light_color = Color(0.45, 0.35, 0.28)
			env.ambient_light_energy = 0.35
			base_fog = Color(0.12, 0.07, 0.04)
			env.fog_density = 0.035
		"laundry":
			# 3 a.m. laundromat: pools of tube light, dark teal between them
			env.ambient_light_color = Color(0.3, 0.44, 0.44)
			env.ambient_light_energy = 0.2
			base_fog = Color(0.02, 0.07, 0.07)
			env.fog_density = 0.03
		"carnival":
			# a cloudy night, mist on the ground, the string lights doing what they can
			env.ambient_light_color = Color(0.4, 0.4, 0.55)
			env.ambient_light_energy = 0.7
			base_fog = Color(0.08, 0.075, 0.1)
			env.fog_density = 0.032
		"house":
			# a storm outside, candles inside, the cold blue of the windows between them
			env.ambient_light_color = Color(0.36, 0.38, 0.5)
			env.ambient_light_energy = 0.5
			base_fog = Color(0.05, 0.05, 0.07)
			env.fog_density = 0.03
		"club":
			# dark, hazy, and all the light is coloured
			env.ambient_light_color = Color(0.4, 0.25, 0.6)
			env.ambient_light_energy = 0.3
			base_fog = Color(0.09, 0.04, 0.13)
			env.fog_density = 0.035
		"cellar":
			env.ambient_light_color = Color(0.42, 0.42, 0.38)
			env.ambient_light_energy = 0.75
			base_fog = Color(0.035, 0.06, 0.055)
			env.fog_density = 0.009
		"theater":
			env.ambient_light_color = Color(0.45, 0.2, 0.45)
			env.ambient_light_energy = 0.35
			base_fog = Color(0.3, 0.06, 0.25)
			env.fog_density = 0.03
	env.fog_light_color = base_fog
	base_ambient = env.ambient_light_energy


# ---------------------------------------------------------------- flow

func start_title() -> void:
	G.state = "title"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	player.reset_run()
	load_floor(1)
	hud.banner_t = 0.0


func start_run() -> void:
	G.runs += 1
	G.floor_num = start_floor
	G.kills = 0
	player.reset_run()
	player.has_gun = start_floor > 1   # on floor 1 it's lying on the table
	G.state = "play"
	input_block = 0.3
	_grab_mouse()
	load_floor(start_floor)


func next_floor() -> void:
	if not woods_loop:
		G.floor_num += 1
	G.play("portal")
	load_floor(G.floor_num)


func load_floor(n: int) -> void:
	for ch in world.get_children():
		world.remove_child(ch)
		ch.queue_free()
	enemies.clear()
	npcs.clear()
	boss = null
	bullets_home = false
	peace = true
	level = Level.new()
	world.add_child(level)
	G.level = level
	var th := G.theme_for(n)
	var t_build := Time.get_ticks_usec()
	level.build(n, th, randi())
	if testing:
		print("[Info] floor %d built in %.0f ms (walk shapes %.0f ms, exact fit %.0f ms)" % [n, (Time.get_ticks_usec() - t_build) / 1000.0,
			level.t_walk / 1000.0, level.t_fit / 1000.0])
	_apply_theme(th)
	mus.set_area(th)
	player.place(level.start_pos(), 0.0)
	_spawn_npcs()
	hud.banner(G.floor_title(n))


func game_over() -> void:
	G.state = "dead"
	dead_t = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	G.play("death", null, 0.0, 0.4)


func _pause(on: bool) -> void:
	if on:
		G.state = "paused"
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		G.state = "play"
		get_tree().paused = false
		input_block = 0.2
		_grab_mouse()


func _grab_mouse() -> void:
	if not testing and watch_kind == "":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_fullscreen() -> bool:
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]


func toggle_fullscreen() -> void:
	G.fullscreen = not is_fullscreen()
	G.save_controls()
	if not G.fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _unhandled_input(event: InputEvent) -> void:
	if rebinding != "":
		_catch_rebind(event)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F11 or (event.physical_keycode == KEY_ENTER and event.alt_pressed):
			toggle_fullscreen()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_M and not _key_bound(KEY_M):
			mus.toggle_mute()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("pause"):
		if G.state == "play":
			_pause(true)
		else:
			menu.back()
		return
	var clicked: bool = event is InputEventMouseButton and event.pressed
	match G.state:
		"title", "dead", "paused":
			menu.input(event)
		"play":
			if clicked and not testing and watch == null and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				_grab_mouse()
				input_block = 0.2


# ---------------------------------------------------------------- NPCs

const RAT_IS_IN := false

func _spawn_npcs() -> void:
	# the synthwave rat used to walk up in the very first room and hand you the gun. he's out for now:
	# it's on a table instead (level.gd, _gun_table)
	if not RAT_IS_IN or G.floor_num != 1:
		return
	var cp := level.area_center(0)
	var rat := NPC.new()
	rat.kind = "rat"
	rat.position = cp + Vector3(0.0, 0, -6.0)
	rat.gift = "gun"
	rat.on_done = _give_gun
	world.add_child(rat)


func take_gun() -> void:
	player.has_gun = true
	player.chamber = 6
	G.play("cyl_close")
	hud.flash_msg("a revolver. six heavy rounds.")


func _give_gun() -> void:
	take_gun()
	hud.flash_msg("the rat hands you a revolver. six heavy rounds.")


# ---------------------------------------------------------------- spawning

## Test: at the top of a jump, does your head hit anything along the way through, doorways and halls?
func _jump_check() -> void:
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.75
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1 | 32
	q.exclude = [player.get_rid()]
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var top: float = player.JUMP * player.JUMP / (2.0 * player.GRAV)
	var bumps := 0
	var low := 99.0
	for i in level.plan.areas.size():
		if i % 2 == 1:
			low = minf(low, level.plan.areas[i]["h"])
	var spots := 0
	for k in level.plan.path.size() - 1:
		for f in 4:
			var at: Vector3 = level.plan.pos(level.plan.path[k]).lerp(level.plan.pos(level.plan.path[k + 1]), f / 4.0)
			var hit := []
			for y in [0.05, top + 0.02]:
				q.transform = Transform3D(Basis(), at + Vector3(0, y + 0.875, 0))
				hit.append(space.intersect_shape(q, 4))
			if not hit[0].is_empty():
				continue   # furniture. you can't stand there anyway
			spots += 1
			if not hit[1].is_empty():
				bumps += 1
				print("[Info] head hits ", hit[1][0].collider.get_path(), " at ", at, " in ", level.plan.areas[level.plan.tile[level.plan.path[k]]]["type"])
	q.transform = Transform3D(Basis(), level.exit_pos + Vector3(0, top + 0.02 + 0.875, 0))
	for hit in space.intersect_shape(q, 4):   # the door down
		bumps += 1
		print("[Info] head hits ", hit.collider.get_path(), " in the door down")
	print("[%s] jumped at %d spots, %d bumps. you reach %.2f m, lowest way through %.2f m" % ["Fail" if bumps else "Pass", spots, bumps, top + 1.75, low])


func spawn_enemy(kind: int, pos: Vector3) -> void:
	var e: Enemy = load("res://scripts/big_cat.gd").new() if kind == Enemy.Kind.CAT else Enemy.new()
	e.kind = kind
	e.position = pos + Vector3(0, 0.1, 0)
	world.add_child(e)


func spawn_pickup(kind: String, pos: Vector3) -> void:
	var p := Pickup.new()
	p.kind = kind
	p.position = pos
	world.add_child(p)


func spawn_bullet_pickup(pos: Vector3, vel: Vector3) -> void:
	var b := BulletPickup.new()
	b.position = pos
	b.linear_velocity = vel
	world.add_child(b)


func spawn_burst(pos: Vector3, col: Color, count: int, speed: float) -> void:
	var b := Burst.new()
	b.position = pos
	world.add_child(b)
	b.setup(col, count, speed)


func shake(a: float) -> void:
	shake_amt = maxf(shake_amt, a)


# ---------------------------------------------------------------- per frame

func _hue(c: Color, a: float) -> Color:
	var h := fmod(c.h + a, 1.0)
	return Color.from_hsv(h, c.s, c.v)


func _process(delta: float) -> void:
	input_block = maxf(0.0, input_block - delta)
	if G.state == "play" and level != null and level.area_of(player.global_position) != 0:
		peace = false
		# the rat's done his part; once you're out of the room he's gone
		for n in npcs.duplicate():
			if is_instance_valid(n) and n.kind == "rat" and n.state == "idle":
				npcs.erase(n)
				n.queue_free()
	var tt := Time.get_ticks_msec() * 0.001
	player.vm.visible = G.state != "title"
	if G.state == "title":
		G.fumes = 0.45 + 0.35 * sin(tt * 0.5)
		G.trip = 0.2
	if G.state == "dead":
		dead_t += delta

	var f := G.fumes
	var tr := G.trip
	post_mat.set_shader_parameter("hurt", player.hurt_flash)
	var bo: float = player.blackout
	if G.state == "dead":
		bo = minf(0.75, dead_t)
	post_mat.set_shader_parameter("blackout", bo)

	shake_amt = maxf(0.0, shake_amt - delta * 1.8)
	var sh := shake_amt * shake_amt * 0.12
	player.cam.h_offset = randf_range(-sh, sh)
	player.cam.v_offset = randf_range(-sh, sh)

	# daylight goes down as you come up, or the neon would be lost in it
	var day := clampf((f + tr) * 1.4, 0.0, 1.0) if level != null and level.theme == "jungle" else 0.0
	env.ambient_light_energy = base_ambient * (1.0 - 0.75 * day)
	env.fog_light_color = _hue(base_fog, (G.hue_fumes + G.hue_trip) * tt * 0.05) * (1.0 + f * 1.5) * (1.0 - 0.82 * day)
	if day > 0.0 or (level != null and level.theme == "jungle"):
		env.background_color = DAY_SKY * (1.0 - 0.85 * day)
	env.glow_intensity = 0.9 + f * 0.8

	# bullet time drags the music down with the world
	music.pitch_scale = clampf(1.0 - f * 0.12 + sin(tt * 1.7) * 0.02 * (f + tr) - bo * 0.3
			- (1.0 - Engine.time_scale) * 0.1, 0.5, 1.2)
	var real_dt := delta / maxf(Engine.time_scale, 0.01)
	# smoothed in and out, so starting and stopping a huff fades instead of switching
	huff_mix = move_toward(huff_mix, 1.0 if player.huffing and G.state == "play" else 0.0, real_dt * 1.4)
	player.update_spray(player.huffing and G.state == "play" and not player.dead, real_dt)
	# eased, and in octaves rather than hertz, so the muffle glides instead of snapping
	lowpass.cutoff_hz = lerpf(20000.0, 700.0, clampf(bo, 0.0, 1.0)) * pow(0.55, smoothstep(0.0, 1.0, huff_mix))
	# bullet time: front-loaded, so it's already useful half a second in (about 0.6x), then eases
	# toward SLOW_MIN. let go and it hangs on for a bit (up to a second, for half a can) before it comes back
	var live: bool = G.state == "play" and not player.dead
	if player.huffing and live:
		slow_hold = minf(1.0, player.huff_held * Player.HUFF_PACE / 5.0)
		slow_target = lerpf(1.0, SLOW_MIN, 1.0 - exp(-player.huff_held * Player.HUFF_PACE / 0.4))
	elif slow_hold > 0.0 and live:
		slow_hold = maxf(0.0, slow_hold - real_dt)
		if slow_hold <= 0.0:
			slow_target = 1.0
	else:
		slow_target = 1.0
	if watch != null:
		slow_target = watch.speed
	Engine.time_scale = move_toward(Engine.time_scale, slow_target, real_dt * (3.0 if slow_target < Engine.time_scale else 1.2))
	var bt := (1.0 - Engine.time_scale) / (1.0 - SLOW_MIN)
	reverb_mix = lerpf(reverb_mix, 0.04 + 0.2 * f + 0.22 * bt, minf(1.0, real_dt * 4.0))
	reverb.wet = reverb_mix
	reverb.room_size = 0.8 + 0.12 * bt
	AudioServer.set_bus_effect_enabled(0, 2, tr > 0.08)
	phaser.depth = 0.2 + tr * 0.8

	if shot_path != "":
		_shot_tick()
		if "--film" in OS.get_cmdline_user_args():
			_film()


# ---------------------------------------------------------------- debug screenshot

func _parse_args() -> void:
	if testing:
		# never cap. run tests with Godot's --fixed-fps 60 so frames still == game time
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
		elif a.begins_with("--fumes="):
			shot_fumes = a.substr(8).to_float()
		elif a.begins_with("--trip="):
			shot_trip = a.substr(7).to_float()
		elif a.begins_with("--floor="):
			shot_floor = a.substr(8).to_int()
		elif a.begins_with("--yaw="):
			shot_yaw = a.substr(6).to_float()
		elif a.begins_with("--pitch="):
			shot_pitch = a.substr(8).to_float()
		elif a.begins_with("--look="):
			shot_look = a.substr(7)
		elif a.begins_with("--fwd="):
			shot_fwd = a.substr(6).to_float()
		elif a.begins_with("--end="):
			shot_end_override = a.substr(6).to_int()
		elif a.begins_with("--seed="):   # the same floor every run
			seed(a.substr(7).to_int())
		elif a.begins_with("--area="):   # stand in the middle of area N
			shot_area = a.substr(7).to_int()


var shot_combat := false
var shot_handoff := false
var shot_reload := false
var shot_end := 150
var shot_end_override := 0
var shot_fwd := 0.0
var shot_area := -1
var shot_clock := 0
var shot_last := 0
var shot_worst := 0
var deer_seen := 0
var shot_look := ""   # "rat:2.0" - stand 2 m from the rat, facing it


func _start_shot() -> void:
	var args := OS.get_cmdline_user_args()
	shot_handoff = "--handoff" in args
	shot_reload = "--reload" in args
	if shot_handoff:
		shot_end = 220
	if shot_reload:
		shot_end = 175
	if shot_end_override > 0:
		shot_end = shot_end_override
	G.runs = 1
	G.floor_num = shot_floor
	player.reset_run()
	G.state = "play"
	load_floor(shot_floor)
	if shot_area >= 0 and level.plan != null:
		var ac := level.area_center(clampi(shot_area, 0, level.plan.areas.size() - 1))
		player.global_position = Vector3(ac.x, player.global_position.y, ac.z)
	for a in args:
		if a.begins_with("--room=") and level.plan != null:   # just inside the first room of this type, looking in
			for k in level.plan.areas.size():
				var ar: Dictionary = level.plan.areas[k]
				if ar["type"] == a.substr(7):
					var r: Rect2i = ar["main"]
					var d: Vector2i = ar["in"]
					var c := level.area_center(k)
					var back := c + Vector3(d.x, 0, d.y) * (r.size.x if d.x != 0 else r.size.y) * 0.32
					var v := c - back
					player.place(Vector3(back.x, player.global_position.y, back.z), atan2(-v.x, -v.z))   # looking at the middle
					break
	if "--idol" in args and level.plan != null:   # stood in front of the stone head
		for q in level.plan.islands:
			if q["kind"] == "idol":
				var ar: Dictionary = level.plan.areas[q["area"]]
				var c: Vector2 = Vector2(q["rect"].position) + Vector2(q["rect"].size) * 0.5
				var back := Vector3(c.x, player.global_position.y, c.y) - Vector3(ar["in"].x, 0, ar["in"].y) * 4.2
				player.place(back, atan2(-float(ar["in"].x), -float(ar["in"].y)))
				shot_yaw = player.yaw
				break
	if "--pacing" in args and level.plan != null:   # each area's heat and how many are in it
		var per := {}
		for e in enemies:
			var ar: int = level.area_of(e.global_position)
			per[ar] = per.get(ar, 0) + 1
		var line := ""
		for i in level.plan.areas.size():
			var ty: String = level.plan.areas[i]["type"]
			if ty == "door":
				continue
			line += "%s%d:%s x%.1f=%d  " % ["" if line == "" else "", i, ty.substr(0, 4), level.heat[i] if i < level.heat.size() else 1.0, per.get(i, 0)]
		print("[Info] floor %d pacing: %s" % [G.floor_num, line])
		var kinds := {}
		for e in enemies:
			var kn: String = Enemy.Kind.keys()[e.kind].to_lower()
			kinds[kn] = kinds.get(kn, 0) + 1
		print("[Info] floor %d kinds: %s" % [G.floor_num, str(kinds)])
	if "--peace" in args:   # nothing to fight, just look
		for e in enemies.duplicate():
			e.queue_free()
		enemies.clear()
	player.yaw = shot_yaw
	player.pitch = shot_pitch
	player.global_position += Basis(Vector3.UP, shot_yaw) * Vector3(0, 0, -shot_fwd)
	if shot_look != "":
		var parts := shot_look.split(":")
		for n in npcs:
			if n.kind == parts[0]:
				var from: Vector3 = player.global_position - n.global_position
				from.y = 0.0
				from = from.normalized().rotated(Vector3.UP, shot_yaw)
				var dist := parts[1].to_float() if parts.size() > 1 else 2.0
				player.global_position = n.global_position + from * dist
				player.yaw = atan2(from.x, from.z)
	shot_frames = 0
	if not shot_handoff:
		player.has_gun = true
		for n in npcs:
			if n.kind == "rat":
				n.state = "idle"
				n.held.visible = false
	for a in args:
		if a.begins_with("--hitcount="):   # one of these right by you. how many hits until you die?
			peace = false
			hit_kind = a.substr(11)
			for e in enemies.duplicate():
				e.queue_free()
			enemies.clear()
			var k: int = {"rat": Enemy.Kind.RAT, "bat": Enemy.Kind.BAT, "shroom": Enemy.Kind.SHROOM, "roach": Enemy.Kind.ROACH,
				"raccoon": Enemy.Kind.RACCOON, "deer": Enemy.Kind.DEER, "marmoset": Enemy.Kind.MARMOSET}[hit_kind]
			var at: Vector3 = player.global_position + Basis(Vector3.UP, shot_yaw) * Vector3(0, 0, -5.0)
			spawn_enemy(k, Vector3(at.x, 0.1 if k != Enemy.Kind.BAT else 2.2, at.z))
			enemies[-1].active = true
			if k == Enemy.Kind.BAT:
				enemies[-1].fly = "hunt"
				enemies[-1]._bat_wake()
	if "--count-traps" in args:
		var n := 0
		for c in level.find_children("*", "StaticBody3D", true, false):
			if c.get_script() == BEAR_TRAP:
				n += 1
		print("[Info] floor %d: %d bear traps" % [G.floor_num, n])
	if "--traps" in args:   # three open traps just ahead, one rat walking into one
		var fw := Basis(Vector3.UP, shot_yaw)
		for k in 3:
			var bt := BEAR_TRAP.new()
			world.add_child(bt)
			bt.global_position = player.global_position * Vector3(1, 0, 1) + fw * Vector3((k - 1) * 1.1, 0, -3.0 - absf(k - 1) * 0.6)
		if "--trapwalk" in args:
			player.bot_wish = fw * Vector3(0, 0, -1)
		if "--trapbat" in args:   # swing at it 0.5 s after it bites
			get_tree().create_timer(1.5).timeout.connect(func() -> void:
				player.swing())
			get_tree().create_timer(1.75).timeout.connect(func() -> void: print("[%s] swinging straight ahead doesn't free you" % ("Pass" if player.trapped > 0.0 else "Fail")))
			get_tree().create_timer(2.2).timeout.connect(func() -> void:
				player.pitch = -1.2
				player.swing())
			get_tree().create_timer(2.45).timeout.connect(func() -> void: print("[%s] looking down and swinging does" % ("Pass" if player.trapped <= 0.0 else "Fail")))
	if "--bullets" in args:   # a few dropped rounds just out of grabbing range
		for k in 5:
			spawn_bullet_pickup(player.global_position + Basis(Vector3.UP, shot_yaw) * Vector3((k - 2) * 0.9, 0.3, -4.5 - k * 0.4), Vector3.ZERO)
	var fwd := Basis(Vector3.UP, shot_yaw)
	for a in args:
		if a.begins_with("--critter="):   # one of them standing 3 m ahead under a light, to look at
			for e in enemies.duplicate():
				e.queue_free()
			enemies.clear()
			var kk: int = {"raccoon": Enemy.Kind.RACCOON, "deer": Enemy.Kind.DEER, "marmoset": Enemy.Kind.MARMOSET, "bat": Enemy.Kind.BAT, "cat": Enemy.Kind.CAT}[a.substr(10)]
			var at: Vector3 = player.global_position * Vector3(1, 0, 1) + fwd * Vector3(0, 0, -3.2 if kk != Enemy.Kind.DEER else -4.5)
			spawn_enemy(kk, at)
			enemies[-1].rotation.y = shot_yaw + PI * 0.75
			if kk == Enemy.Kind.CAT:   # stood there. --leap: stretched out
				var ct = enemies[-1]
				ct.set_physics_process(false)
				ct.global_position = at + fwd * Vector3(0, 0.6 if "--leap" in args else 0.0, 0.4)
				ct.model.visible = true
				if "--front" in args:
					ct.rotation.y = shot_yaw + PI * 0.9
				for k in 2:
					if "--leap" in args:
						ct._pose(1.75, -0.25, -1.1, 0.5, 0.1, -0.75, 0.05, 1.0)
					else:
						ct._pose(0.1, -0.1, 0.15, -0.3, -0.05, -0.3, -0.08, 1.0)
			if kk == Enemy.Kind.BAT:   # held still, wings out; --asleep for hanging up
				var bt = enemies[-1]
				bt.set_physics_process(false)
				bt.global_position = at + fwd * Vector3(0, 1.65, 1.6)
				bt._wings(0.0, "--asleep" in args, 1.0)
				if "--front" in args:
					bt.rotation.y = shot_yaw + PI * 0.15
				if "--asleep" in args:
					bt.model.rotation.x = -PI * 0.5
			for b in args:
				if b.begins_with("--mmpose=") and kk == Enemy.Kind.MARMOSET:   # hold it in a pose to look at
					enemies[-1].mm_twitch = 999.0
					enemies[-1]._mm_pose(b.substr(9), true)
					enemies[-1].held_rat.visible = b.substr(9) == "windup"
					var mm = enemies[-1]   # lowered to eye height, to look it in the face
					mm.hang = Enemy.MM_CANOPY - 0.9
					mm.hang_to = mm.hang
					mm.global_position = mm.anchor + Vector3(0, -mm.hang, 0)
					mm.rotation.y = shot_yaw + PI   # facing you
			var l := OmniLight3D.new()
			l.light_energy = 2.5
			l.omni_range = 7.0
			world.add_child(l)
			l.global_position = at + Vector3(1.5, 3.0, 1.0)
	if "--raccoon" in args:   # five dropped bullets ahead, a raccoon off to the side
		peace = false
		for e in enemies.duplicate():
			e.queue_free()
		enemies.clear()
		for k in 5:
			spawn_bullet_pickup(player.global_position + fwd * Vector3((k - 2) * 0.8, 0.3, -6.0), Vector3.ZERO)
		spawn_enemy(Enemy.Kind.RACCOON, player.global_position * Vector3(1, 0, 1) + fwd * Vector3(-3.5, 0, -3.0))
	if "--deer" in args:   # a deer 10 m ahead. look at it 3 s, turn your back 3 s, look again
		peace = false
		for e in enemies.duplicate():
			e.queue_free()
		enemies.clear()
		var spot: Vector3 = player.global_position * Vector3(1, 0, 1) + fwd * Vector3(0, 0, -9.0)
		if level.plan != null:   # on open floor you can see, whichever way that is
			for k in 64:
				var q: Vector3 = player.global_position * Vector3(1, 0, 1) + fwd.rotated(Vector3.UP, k * TAU / 16.0) * Vector3(0, 0, -9.0 + k / 16)
				if level.plan.clear(player.global_position, q):
					spot = q
					break
		spawn_enemy(Enemy.Kind.DEER, spot)
		enemies[-1].active = true
	if "--marmoset" in args:   # one 8 m ahead, awake, throwing. you stand still and take it
		peace = false
		for e in enemies.duplicate():
			e.queue_free()
		enemies.clear()
		spawn_enemy(Enemy.Kind.MARMOSET, player.global_position * Vector3(1, 0, 1) + fwd * Vector3(0, 0, -8.0))
		enemies[-1].active = true
	if "--fury" in args:   # a raccoon 3 m ahead, provoked. how fast does it take you apart here?
		peace = false
		for e in enemies.duplicate():
			e.queue_free()
		enemies.clear()
		spawn_enemy(Enemy.Kind.RACCOON, player.global_position * Vector3(1, 0, 1) + fwd * Vector3(0, 0, -3.0))
		enemies[-1].active = true
		enemies[-1]._provoke()
	if "--bats" in args:   # four asleep on the ceiling ahead; a gunshot at 1 s. --batwalk strafes, --batswing swings at each dive
		peace = false
		for e in enemies.duplicate():
			e.queue_free()
		enemies.clear()
		for k in 4:
			spawn_enemy(Enemy.Kind.BAT, player.global_position * Vector3(1, 0, 1) + fwd * Vector3(k * 0.9 - 1.4, 2.0, -6.0))
	if "--cat" in args:   # nothing but the big cat, and it doesn't hang about. --cataim: turn and shoot it (--slow: half a second later than you'd need to)
		peace = false
		for e in enemies.duplicate():
			if e.kind != Enemy.Kind.CAT:
				enemies.erase(e)
				e.queue_free()
		for e in enemies:
			e.wait = 1.0
	if "--batcount" in args:
		_bat_count()
	if "--floorcount" in args:
		_floor_count()
	if "--bathide" in args:   # one after you, then you vanish a long way off: it should roost again
		get_tree().create_timer(3.0).timeout.connect(func() -> void: player.global_position += Vector3(0, 60, 0))
	shot_combat = "--combat" in args
	if "--pausemenu" in args:   # pause, flip invert, rebind jump to K, check it took
		var tr := get_tree()
		tr.create_timer(0.5).timeout.connect(_pause.bind(true))
		tr.create_timer(0.8).timeout.connect(menu.choose.bind("invert"))
		tr.create_timer(1.0).timeout.connect(menu.choose.bind("jump"))
		tr.create_timer(1.2).timeout.connect(_sim_key.bind(KEY_K, true))
		tr.create_timer(1.25).timeout.connect(_sim_key.bind(KEY_K, false))
		tr.create_timer(1.4).timeout.connect(menu.choose.bind("melee"))
		tr.create_timer(1.6).timeout.connect(func() -> void:
			print("[%s] invert mouse on" % ("Pass" if G.invert_y else "Fail"))
			print("[%s] jump is K: %s" % ["Pass" if G.binds["jump"]["keys"] == [KEY_K] and G.binds["jump"]["buttons"].is_empty() else "Fail", G.bind_name("jump")])
			print("[%s] K held reads as jump: %s" % ["Pass" if InputMap.action_has_event("jump", _key_ev(KEY_K)) else "Fail", G.bind_name("jump")])
			print("[%s] melee waiting for a key" % ("Pass" if rebinding == "melee" else "Fail")))
	if shot_combat:
		var cp := level.area_center(0)
		spawn_enemy(Enemy.Kind.RAT, cp + Vector3(-1.5, 0, -1.0))
		spawn_enemy(Enemy.Kind.SHROOM, cp + Vector3(1.5, 0, -1.5))


var bat_log := {"dives": 0, "bites": 0, "far": 0.0, "top": 0.0}
var bat_was := {}

## --batcount: 25 floors of this theme. Where do they end up?
func _bat_count() -> void:
	var tot := {"floors": 0, "none": 0, "asleep": 0, "up": 0, "stuck": 0, "low": 0, "most": 0}
	peace = true
	for k in 25:
		load_floor(shot_floor)
		peace = true
		for f in 20:
			await get_tree().physics_frame
		var bats := enemies.filter(func(e): return e.kind == Enemy.Kind.BAT)
		var at := bats.map(func(e): return e.global_position)
		for f in 270:   # long enough that one just hovering has moved on
			await get_tree().physics_frame
		tot["floors"] += 1
		tot["none"] += 1 if bats.is_empty() else 0
		tot["most"] = maxi(tot["most"], bats.size())
		for b in bats.size():
			if bats[b].fly == "hang":
				tot["asleep"] += 1
				tot["low"] += 1 if bats[b].global_position.y < 1.9 else 0
			else:
				tot["up"] += 1
				tot["stuck"] += 1 if bats[b].global_position.distance_to(at[b]) < 0.15 else 0
	print("[Info] floor %d bats: %s" % [shot_floor, str(tot)])
	get_tree().quit()


## --floorcount: 30 of each floor, without playing them. How close do the exit signs get, how much of
## the route has none in view, and how much healing is there to find?
func _floor_count() -> void:
	for fl in range(1, 8):
		if fl == 4:   # the boss
			continue
		var close := 0
		var nearest := INF
		var n_signs := 0
		var blind := 0
		var longest := 0
		var cells := 0
		var heals := 0
		var foes := 0
		for k in 30:
			seed(fl * 1000 + k)
			load_floor(fl)
			var sg: Array = level.signs
			n_signs += sg.size()
			for a in sg.size():
				for b in range(a + 1, sg.size()):
					var d := Vector2(sg[a]["at"].x - sg[b]["at"].x, sg[a]["at"].z - sg[b]["at"].z).length()
					nearest = minf(nearest, d)
					close += 1 if d < Level.SIGN_GAP else 0
			var run := 0
			for c in range(3, level.plan.path.size() - 8):
				cells += 1
				run = 0 if level._sign_in_view(level.plan.path[c]) else run + 1
				blind += 1 if run > 0 else 0
				longest = maxi(longest, run)
			heals += world.get_children().filter(func(c): return c is Pickup).size()
			foes += enemies.size()
			await get_tree().process_frame
		print("[Info] floor %d %s: %.1f signs, %d pairs under %.0f m (nearest %.1f), route with none in view %.1f%% (longest %d m) | healing lying about %.1f, enemies %.1f" % [
			fl, level.theme, n_signs / 30.0, close, Level.SIGN_GAP, nearest, 100.0 * blind / maxi(cells, 1), longest, heals / 30.0, foes / 30.0])
	get_tree().quit()


var cat_seen := ""

func _cat_test() -> void:
	var args := OS.get_cmdline_user_args()
	for e in enemies:
		if e.kind != Enemy.Kind.CAT:
			continue
		if "--cat" in args:   # --catwatch: just the printout, at its own pace
			e.wait = minf(e.wait, 1.5)
		if e.st != cat_seen:
			var to: Vector3 = e.global_position - player.global_position
			var off := rad_to_deg(absf(wrapf(atan2(-to.x, -to.z) - player.yaw, -PI, PI)))
			print("[Info] t=%.2fs %s -> %s, %.1f m off, %.0f degrees from where you're looking; your hp %.0f, its hp %.0f  %s" % [shot_frames / 60.0, cat_seen, e.st, to.length(), off, player.hp, e.hp, str(e.tally)])
			if cat_seen == "land":
				player.hp = player.max_hp
			cat_seen = e.st
			if e.st == "growl" and "--catshot" in args:
				get_tree().create_timer(0.5).timeout.connect(func() -> void:
					if "--look" in args:
						get_viewport().get_texture().get_image().save_png(shot_path.replace(".png", "_%d.png" % e.tally["growls"])))
		if e.st in ["growl", "leap"] and ("--look" in args or "--cataim" in args):
			var d: Vector3 = e.global_position + Vector3(0, 0.95, 0) - e.wall_n * -0.6 - player.cam.global_position
			if e.st == "leap":
				d = e.global_position + Vector3(0, 0.8, 0) - player.cam.global_position
			if e.st_t > 0.3 or e.st == "leap":
				player.yaw = lerp_angle(player.yaw, atan2(-d.x, -d.z), 0.25)
				player.pitch = lerpf(player.pitch, atan2(d.y, Vector2(d.x, d.z).length()), 0.25)
			if "--cataim" in args and (e.st == "leap" if "--slow" in args else e.st_t > 0.8) and player.fire_cd <= 0.0:
				player.chamber = 6
				player.fire()


func _bat_test() -> void:
	var args := OS.get_cmdline_user_args()
	if shot_frames == 60:
		for e in enemies:
			e.hear(player.global_position)
	if "--batwalk" in args:
		player.bot_wish = Basis(Vector3.UP, shot_yaw) * Vector3(1.0 if (shot_frames / 50) % 2 == 0 else -1.0, 0, 0)
	for e in enemies:
		if e.kind != Enemy.Kind.BAT:
			continue
		if e.fly == "dive" and bat_was.get(e, "") == "tell":
			bat_log["dives"] += 1
		if e.fly == "past" and bat_was.get(e, "") == "dive" and e.bit:
			bat_log["bites"] += 1
		if e.fly == "dive" and "--batswing" in args and ("--film" not in args or shot_frames > 540):   # on film, dodge for a while first
			player.yaw = atan2(player.global_position.x - e.global_position.x, player.global_position.z - e.global_position.z)
			player.pitch = 0.1
			if e.global_position.distance_to(player.cam.global_position) < 3.6:
				player.swing()
		bat_was[e] = e.fly
		if e.active:
			bat_log["top"] = maxf(bat_log["top"], e.velocity.length())
			bat_log["far"] = maxf(bat_log["far"], e.global_position.distance_to(player.global_position))
	if "--film" in args:   # keep the nearest one in shot
		var near = null
		for e in enemies:
			if e.kind == Enemy.Kind.BAT and (near == null or e.global_position.distance_squared_to(player.global_position) < near.global_position.distance_squared_to(player.global_position)):
				near = e
		if near != null:
			var to: Vector3 = near.global_position - player.cam.global_position
			player.yaw = atan2(-to.x, -to.z)
			player.pitch = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.3, 0.6)
	if not "--mortal" in args:
		player.hp = 100.0
	if shot_frames % 60 == 0:
		print("[Info] t=%.0fs %s | %s hp=%.0f" % [shot_frames / 60.0, ", ".join(enemies.map(func(e): return "%s y%.1f" % [e.fly, e.global_position.y])), str(bat_log), player.hp])


var film_yaw := INF
var film_pitch := 0.0

## --film: for footage (tools/changelog). No music (the video has its own), no floor name, and the
## test bots turn their head like a person would instead of snapping round.
func _film() -> void:
	mus.muted = true
	hud.banner_t = 0.0
	if "--pan" in OS.get_cmdline_user_args():
		player.yaw = shot_yaw + sin(shot_frames / 60.0 * 0.6) * 0.4
	if film_yaw == INF:
		film_yaw = player.yaw
		film_pitch = player.pitch
	var k := 0.14 if "--bats" in OS.get_cmdline_user_args() else 0.05
	film_yaw = lerp_angle(film_yaw, player.yaw, k)
	film_pitch = lerpf(film_pitch, player.pitch, k)
	player.yaw = film_yaw
	player.pitch = film_pitch


## --menutest (with --title): goes through every screen with fake keys and clicks, and saves a picture of each
var mt_step := 0

func _menu_test() -> void:
	if shot_frames % 50 != 0:
		return
	mt_step += 1
	var ok := func(b: bool, what: String) -> void: print("[%s] %s" % ["Pass" if b else "Fail", what])
	var snap := func(n: String) -> void:
		RenderingServer.force_draw(false)   # minimized windows don't always draw by themselves
		get_viewport().get_texture().get_image().save_png(shot_path.replace(".png", "_%s.png" % n))
	var key := func(k: int) -> void:
		var e := _key_ev(k)
		e.pressed = true
		_unhandled_input(e)
	var click := func(id: String) -> void:
		for h in menu.hits:
			if menu.rows()[h[1]][0] == id:
				var at: Vector2 = menu.bars[id].get_center() if menu.bars.has(id) else (h[0] as Rect2).get_center()
				for down in [true, false]:
					var e := InputEventMouseButton.new()
					e.button_index = MOUSE_BUTTON_LEFT
					e.pressed = down
					e.position = at
					_unhandled_input(e)
				return
	match mt_step:
		2:
			snap.call("title")
			key.call(KEY_J)
			ok.call(G.state == "title" and menu.starting < 0.0, "a stray key doesn't start a run")
			click.call("settings")
		3:
			ok.call(menu.screen() == "settings", "settings opens")
			click.call("vol_all")
			ok.call(absf(G.tuned["vol_all"] - 0.5) < 0.02 and AudioServer.get_bus_volume_db(0) < -5.0, "clicking the middle of volume halves it")
			click.call("mouse_speed")
			ok.call(absf(G.tuned["mouse_speed"] - 1.6) < 0.05, "mouse speed slider: %.2f" % G.tuned["mouse_speed"])
			click.call("fov")
			click.call("invert")
			ok.call(G.invert_y, "invert mouse")
		4:
			snap.call("settings")
			ok.call(absf(player.cam.fov - 85.0) < 8.0, "field of view reaches the camera: %.0f" % player.cam.fov)
			key.call(KEY_ESCAPE)
			ok.call(menu.screen() == "title", "esc goes back to the title")
			click.call("start")
		5:
			ok.call(G.state == "play" and menu.screen() == "" and not menu.visible, "wake up starts a run")
			key.call(KEY_ESCAPE)
			ok.call(G.state == "paused" and get_tree().paused, "esc pauses")
			key.call(KEY_DOWN)
			ok.call(menu.sel == 1, "arrow keys move")
		6:
			snap.call("pause")
			click.call("controls")
		7:
			click.call("jump")
			key.call(KEY_K)
			ok.call(G.bind_name("jump") == "K", "rebinding jump: " + G.bind_name("jump"))
			click.call("reset")
			ok.call(G.bind_name("jump") == "SPACE" and G.invert_y, "reset puts keys back and leaves invert alone")
			click.call("huff")
		8:
			snap.call("controls")
			key.call(KEY_ESCAPE)
			ok.call(rebinding == "" and menu.screen() == "controls", "esc cancels a rebind and stays")
			key.call(KEY_ESCAPE)
			ok.call(menu.screen() == "pause", "esc goes back to pause")
		9:
			G.kills = 7
			click.call("restart")
			ok.call(G.state == "paused" and menu.sure == "restart", "start over asks first")
			click.call("restart")
		10:
			ok.call(G.state == "play" and G.kills == 0 and not get_tree().paused, "start over starts a new run")
			G.kills = 23
			player.take_damage(9999.0)
			ok.call(G.state == "dead", "dead")
		12:
			snap.call("dead")
			key.call(KEY_ESCAPE)
			ok.call(G.state == "title" and not player.dead, "esc on the death screen goes to the main menu")
			G.state = "dead"
			dead_t = 0.5
			key.call(KEY_J)
			ok.call(G.state == "dead", "no waking up in the first second")
			dead_t = 2.0
			key.call(KEY_J)
			ok.call(G.state == "play" and not player.dead, "then any key or click wakes you up")
			get_tree().quit()


func _shot_tick() -> void:
	shot_frames += 1
	if "--menutest" in OS.get_cmdline_user_args():
		_menu_test()
		return
	if G.state == "title":
		if shot_frames == 150:
			RenderingServer.force_draw(false)
			get_viewport().get_texture().get_image().save_png(shot_path)
			print("[Pass] saved title screenshot")
			get_tree().quit()
		return
	if shot_frames == 5 and "--seatcheck" in OS.get_cmdline_user_args():
		_seat_check()
	if shot_frames == 10 and "--jumpcheck" in OS.get_cmdline_user_args():
		_jump_check()
	if "--nexttest" in OS.get_cmdline_user_args():
		_next_test()
		return
	if "--wallcheck" in OS.get_cmdline_user_args() and shot_frames >= 5:
		_wall_check()
		return
	if "--cornercheck" in OS.get_cmdline_user_args() and shot_frames >= 5:
		_corner_check()
		return
	if not "--late" in " ".join(OS.get_cmdline_user_args()):
		G.fumes = shot_fumes
		G.trip = shot_trip
	if shot_handoff:   # walk up to the table and take it
		player.bot_wish = Vector3(0, 0, -1) if shot_frames < 75 else Vector3.ZERO
		G.held_override = {"interact": shot_frames in [10, 11, 12, 130, 131, 132]}
		if shot_frames == 20:
			print("[%s] can't take it from across the room, no rat: %d npcs" % ["Pass" if not player.has_gun and npcs.is_empty() and player.prompt == "" else "Fail", npcs.size()])
		elif shot_frames == 120:
			print("[%s] at the table: \"%s\", stopped %.2f m short of the middle" % ["Pass" if "pick up" in player.prompt and level.gun_prop.visible and not player.has_gun else "Fail", player.prompt, player.global_position.z + 1.2])
			get_viewport().get_texture().get_image().save_png(shot_path.replace(".png", "_table.png"))
		elif shot_frames == 150:
			print("[%s] picked it up: chamber %d, gone from the table: %s" % ["Pass" if player.has_gun and player.chamber == 6 and not level.gun_prop.visible else "Fail", player.chamber, not level.gun_prop.visible])
	if shot_reload:
		# fire 3, pocket 3 spares, open, load two, leave it open with one round in hand
		player.hurt_flash = 0.0
		player.hp = 100.0
		if shot_frames in [20, 45, 70]:
			player.fire_cd = 0.0
			player.fire()
		elif shot_frames == 80:
			player.pocket += 3
			player.toggle_cylinder()
		elif shot_frames in [95, 115]:
			var before := "chamber=%d pocket=%d" % [player.chamber, player.pocket]
			player.fire()
			print("[Info] LMB while open: ", before, " -> chamber=%d pocket=%d" % [player.chamber, player.pocket])
		elif shot_frames == 160:
			print("[Info] after load: chamber=", player.chamber, " pocket=", player.pocket, " open=", player.cyl_open)
	if "--shiftsim" in OS.get_cmdline_user_args():
		_shift_sim()
	if "--hufftime" in OS.get_cmdline_user_args():   # hold the can up for 6 s, then let go
		G.held_override = {"huff": shot_frames < 360}
		if shot_frames % 15 == 0 and (shot_frames <= 60 or shot_frames >= 330 and shot_frames <= 480) or shot_frames % 60 == 0:
			print("[Info] real %.2fs: time scale %.2f, reverb %.2f, lowpass %.0f, spray %s at %.2fs" % [shot_frames / 60.0, Engine.time_scale, reverb.wet, lowpass.cutoff_hz,
					"on" if player.spray.playing else "off", player.spray.get_playback_position()])
		if shot_frames >= 540:
			get_tree().quit()
	if hit_kind != "":
		_hit_count()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bosslook=") and boss != null:
			_boss_look(a.substr(11).split(","))
	if "--bossrun" in OS.get_cmdline_user_args() and boss != null:
		_boss_run()
		return
	if "--bosstest" in OS.get_cmdline_user_args() and boss != null:
		_boss_test()
		return
	if "--ratsim" in OS.get_cmdline_user_args():
		_rat_sim()
		return
	if "--walk" in OS.get_cmdline_user_args():
		_walk_bot()
		if "--catwatch" in OS.get_cmdline_user_args():
			_cat_test()
		return
	if "--trapwalk" in OS.get_cmdline_user_args() and shot_frames in [30, 90, 150, 200]:
		print("[Info] t=%.1fs hp %.0f, trapped %.1f s, pos %s" % [shot_frames / 60.0, player.hp, player.trapped, str(player.global_position.snapped(Vector3.ONE * 0.1))])
		if "--verbose" in OS.get_cmdline_user_args():
			print("    ", _hits(player))
		if shot_frames == 200:
			player.bot_wish = Vector3.ZERO
	var cl := OS.get_cmdline_user_args()
	if "--raccoon" in cl and shot_frames % 60 == 0:
		var st := []
		for e in enemies:
			if e.kind == Enemy.Kind.RACCOON:
				st.append("carrying %d, %.1f m from den" % [e.carried, e.global_position.distance_to(e.den)])
		var loose := 0
		var stash := 0
		for b in get_tree().get_nodes_in_group("bullet_pickup"):
			if b.has_meta("stash"):
				stash += 1
			else:
				loose += 1
		print("[Info] t=%.0fs raccoon %s; bullets loose %d, in its stash %d" % [shot_frames / 60.0, ", ".join(st), loose, stash])
	if "--deer" in cl:
		var turned := shot_frames > 180 and shot_frames <= 360
		player.yaw = shot_yaw + (PI if turned else 0.0)
		if "--deeraim" in cl:   # never take your eyes off it. how much do you get to see?
			turned = false
			for e in enemies:
				if e.kind == Enemy.Kind.DEER:
					var dv: Vector3 = e.global_position - player.global_position
					player.yaw = atan2(-dv.x, -dv.z)
					deer_seen += 1 if e._watched(player) else 0
			if shot_frames == shot_end - 1:
				print("[Info] t=end in view %.0f%% of the time" % (100.0 * deer_seen / shot_frames))
		player.hp = 100.0 if shot_frames < 170 else player.hp
		if shot_frames % 30 == 0:
			for e in enemies:
				if e.kind == Enemy.Kind.DEER:
					print("[Info] t=%.1fs %s: deer %s, %s, %.1f m away, hp %.0f" % [shot_frames / 60.0, "back turned" if turned else "looking at it", "lunge" if e.lunge > 0.0 else e.deer_mode, "in view" if e._watched(player) else "hidden", e.global_position.distance_to(player.global_position), player.hp])
	if ("--marmoset" in cl or "--fury" in cl) and shot_frames % 30 == 0:
		for e in enemies:
			if e.kind == Enemy.Kind.MARMOSET:
				print("[Info] t=%.1fs marmoset %s, feet %.1f m up, %.1f m off, %s; rats in the air %d; your hp %.0f" % [shot_frames / 60.0, e.mm_state, e.global_position.y,
						e.global_position.distance_to(player.global_position), "sees you" if e._los(player) else "no sight", get_tree().get_nodes_in_group("spores").size(), player.hp])
			if e.kind == Enemy.Kind.RACCOON:
				print("[Info] t=%.1fs raccoon fury %.1f, tight %.2f, %.1f m off; your hp %.0f" % [shot_frames / 60.0, e.fury, e.tight,
						e.global_position.distance_to(player.global_position), player.hp])
	if "--bats" in OS.get_cmdline_user_args():
		_bat_test()
	if "--cat" in OS.get_cmdline_user_args() or "--catwatch" in OS.get_cmdline_user_args():
		_cat_test()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--late="):   # run the clock on this many seconds first, then huff the whole can
			var skip := a.substr(7).to_float()
			if shot_frames < 100:
				Engine.time_scale = maxf(1.0, skip / 100.0 * 60.0)
				G.fumes = 0.0
				player.can_charge = 100.0
			elif shot_frames == 100:
				Engine.time_scale = 1.0
			G.held_override = {"huff": shot_frames >= 150 and player.can_charge > 0.0}
			player.hp = 100.0
			if shot_frames >= 150 and shot_frames % 30 == 0:
				print("[Info] huff %.1fs can %.0f fumes %.2f trip %.2f blackout %.2f" % [(shot_frames - 150) / 60.0, player.can_charge, G.fumes, G.trip, player.blackout])
	if "--hold" in OS.get_cmdline_user_args():   # fumes and trip stay put, for recording with --write-movie. --pan looks slowly round
		G.fumes = shot_fumes
		G.trip = shot_trip
		player.blackout = 0.0
		player.hurt_flash = 0.0
		player.hp = 100.0
		if "--pan" in OS.get_cmdline_user_args():
			player.yaw = shot_yaw + sin(shot_frames / 60.0 * 0.8) * 0.5
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cloud=") and shot_frames == 20:   # stood inside this many spore clouds. --hue=0..1 for their colour
			var hue := 0.85
			var away := 0.6   # --away=M: look at them from this far off instead
			for b in OS.get_cmdline_user_args():
				if b.begins_with("--hue="):
					hue = b.substr(6).to_float()
				elif b.begins_with("--away="):
					away = b.substr(7).to_float()
			for k in a.substr(8).to_int():
				var c = load("res://scripts/spore_cloud.gd").new()
				c.col = Color.from_hsv(hue, 0.85, 1.0)
				world.add_child(c)
				c.global_position = player.global_position + Basis(Vector3.UP, player.yaw) * Vector3(k * 0.5, 1.1, -away)
	if shot_combat and shot_frames % 12 == 0:
		player.hp = 100.0
		var best = null
		var bd := 999.0
		for e in enemies:
			var d: float = e.global_position.distance_to(player.global_position)
			if d < bd:
				bd = d
				best = e
		if best != null:
			var to: Vector3 = best.global_position + Vector3(0, 0.6, 0) - player.cam.global_position
			player.yaw = atan2(-to.x, -to.z)
			player.pitch = atan2(to.y, Vector2(to.x, to.z).length())
			if shot_frames % 24 == 0:
				player.swing()
			else:
				player.fire_cd = 0.0
				player.fire()
		if shot_frames == 120:
			print("[Info] enemies left: ", enemies.size(), " kills: ", G.kills, " chamber: ", player.chamber, " pocket: ", player.pocket, " pickups on floor: ", get_tree().get_nodes_in_group("x").size())
	if shot_frames == 30:
		shot_clock = Time.get_ticks_usec()   # skip loading
	elif shot_frames > 30:
		var now := Time.get_ticks_usec()
		shot_worst = maxi(shot_worst, now - shot_last)
		shot_last = now
	if shot_frames == 30:
		shot_last = shot_clock
	if shot_frames == shot_end:
		if shot_end > 40:
			var avg := (shot_end - 30) / ((Time.get_ticks_usec() - shot_clock) / 1e6)
			print("[Info] real fps: avg %.0f, worst frame %.1f ms" % [avg, shot_worst / 1000.0])
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot_path)
		print("[Pass] saved screenshot to ", shot_path)
		get_tree().quit()


var hit_kind := ""
var hit_last := 100.0
var hit_n := 0

## Test: count the hits it takes to kill you.
func _hit_count() -> void:
	if player.hp < hit_last - 0.5:
		hit_n += 1
		print("[Info] hit %d: -%.0f, %.0f hp left" % [hit_n, hit_last - player.hp, player.hp])
	hit_last = player.hp
	if player.dead or player.hp <= 0.0:
		print("[Info] %s killed you in %d hits, %.1f s" % [hit_kind, hit_n, shot_frames / 60.0])
		get_tree().quit()
	elif shot_frames > 60 * 60:
		print("[Info] %s: still alive after 60 s, %d hits, %.0f hp" % [hit_kind, hit_n, player.hp])
		get_tree().quit()

var boss_taken := 0.0
var boss_states := {}

var look_cam: Camera3D

## Test: --bosslook=ANGLE,DISTANCE[,bare] stands the boss still under a lamp and looks at it. 0 is from the front. --high: as if high.
func _boss_look(v: PackedStringArray) -> void:
	player.hp = 100.0
	hud.visible = false
	player.visible = false
	player.global_position = boss.arena + Vector3(0, 0, -9)
	boss.global_position = boss.arena
	boss.rotation.y = 0.0
	boss.state = "hold"
	if look_cam == null:
		RenderingServer.global_shader_parameter_set("look_high", 1.0 if "--high" in OS.get_cmdline_user_args() else 0.0)
		for q in level.pillars:
			q.visible = false
		look_cam = Camera3D.new()
		look_cam.fov = 60.0
		world.add_child(look_cam)
		var an := deg_to_rad(v[0].to_float())
		var dist := v[1].to_float()
		look_cam.global_position = boss.arena + Vector3(sin(an) * dist, 2.2 if v.size() < 4 else v[3].to_float(), -cos(an) * dist)
		look_cam.look_at(boss.arena + Vector3(0, 3.3, 0))
		look_cam.current = true
		var l := OmniLight3D.new()
		l.light_energy = 6.0
		l.omni_range = 25.0
		world.add_child(l)
		l.global_position = look_cam.global_position + Vector3(0, 3.5, 0)
	if shot_frames == 60 or shot_frames == 160:   # from how much of the floor can you hit each spot? sideways is 90
		for w in boss.weak:
			if w.hp <= 0.0 or w.collision_layer == 0:
				continue
			var can := []
			for k in 24:
				var n := 0
				for dist in [5.0, 6.5, 8.0]:
					var eye: Vector3 = boss.arena + Vector3(sin(k * TAU / 24.0), 0, -cos(k * TAU / 24.0)) * dist + Vector3(0, 1.6, 0)
					var q := PhysicsRayQueryParameters3D.create(eye, w.global_position, 4)
					var h := player.get_world_3d().direct_space_state.intersect_ray(q)
					n += 1 if not h.is_empty() and h["collider"] == w else 0
				if n > 0:
					can.append(k * 15)
			print("[%s] %s: hittable from %d of 24 directions %s" % ["Pass" if can.size() >= 4 else "Fail", w.kind, can.size(), str(can)])
	if v.size() > 2 and v[2] == "bare" and shot_frames == 80:
		for w in boss.weak:
			if boss.guns.has(w.kind):
				w.take_damage(9999.0, Vector3.FORWARD)


var br_hits := {}
var br_gone := 0.0
var br_still := 0
var br_why := {}
var br_last := Vector3.ZERO
var br_out := 0
var br_far := 0.0

## Test: keep circling the boss, backing off when it's close, and break a piece off every 7 s until it's
## dead, then walk to the door. It runs from bites and stomps 0.35 s after they start. What hits you, how much of the time does it stand still, does anything end
## up in a wall?
func _boss_run() -> void:
	var p: Vector3 = player.global_position
	if player.hp < 100.0:
		br_hits[snappedf(100.0 - player.hp, 0.1)] = br_hits.get(snappedf(100.0 - player.hp, 0.1), 0) + 1
		player.hp = 100.0
	var mid: Vector3 = boss.arena
	var half: float = level.arena_half
	if shot_frames == 30:   # six spent bullets, all over
		player.chamber = 0
		player.pocket = 0
		for k in 6:
			spawn_bullet_pickup(mid + Vector3(-1 if k % 2 == 0 else 1, 0, (k / 2 - 1)) * (half - 2.2) + Vector3(0, 0.5, 0), Vector3.ZERO)
	var away: Vector3 = (p - boss.global_position) * Vector3(1, 0, 1)
	var rim := (mid - p) * Vector3(1, 0, 1)
	var dir := away.normalized().rotated(Vector3.UP, PI * 0.5)
	if away.length() < 7.0:
		dir += away.normalized() * 0.8
	dir += rim.normalized() * maxf(0.0, rim.length() - (half - 4.0)) * 0.6
	for w in get_tree().get_nodes_in_group("shockwaves"):
		var gap: float = Vector2(p.x - w.global_position.x, p.z - w.global_position.z).length() - w.r
		if gap > 0.0 and gap < 2.6 and player.is_on_floor():
			player.velocity.y = Player.JUMP
	if boss.state == "charge" or (boss.state == "charge_wind" and boss.st > 0.35):   # sideways, not back
		var across: Vector3 = boss.global_transform.basis.x
		dir = across * (1.0 if boss.to_local(p).x >= 0.0 else -1.0)
		var end2: Vector3 = p + dir * 2.0 - mid
		if maxf(absf(end2.x), absf(end2.z)) > half - 0.7:
			dir = -dir
	if boss.state in ["bite_wind", "stomp_wind", "off_wind"] and boss.st > 0.35:   # you've seen it rear up: run for it
		var best := -1.0
		for k in 16:
			var c := Vector3.FORWARD.rotated(Vector3.UP, k * TAU / 16.0)
			var end: Vector3 = p + c * 3.0 - mid
			end = Vector3(clampf(end.x, 1.0 - half, half - 1.0), 0, clampf(end.z, 1.0 - half, half - 1.0)) + mid
			if end.distance_to(boss.head.global_position * Vector3(1, 0, 1)) > best:
				best = end.distance_to(boss.head.global_position * Vector3(1, 0, 1))
				dir = c
	if player.dead:
		print("[Fail] it killed you at %.0f s (%s, you at %s, its middle at %s)" % [shot_frames / 60.0, boss.state, str((p - mid).snapped(Vector3.ONE * 0.1)), str((boss.global_position - mid).snapped(Vector3.ONE * 0.1))])
		get_tree().quit()
		return
	if boss.dead:
		dir = (level.exit_pos - p) * Vector3(1, 0, 1) if level.exit_pos.x < 999.0 else Vector3.ZERO
	else:
		br_gone = shot_frames / 60.0
		br_far += away.length()
		if boss.global_position.distance_to(br_last) < 0.01:
			br_still += 1
			br_why[boss.state] = br_why.get(boss.state, 0) + 1
		br_last = boss.global_position
		if shot_frames % 420 == 0:
			var left: Array = boss.weak.filter(func(w): return w.hp > 0.0 and w.collision_layer != 0)
			print("[Info] t=%.0fs breaking 1 of %d, boss %s at %s, %.1f m away" % [br_gone, left.size(), boss.state, str(boss.global_position.snapped(Vector3.ONE * 0.1)), away.length()])
			left[0].take_damage(9999.0, Vector3.FORWARD)
	for n in world.get_children():
		if (n is Enemy or n is Pickup or n is BulletPickup) and maxf(absf(n.global_position.x - mid.x), absf(n.global_position.z - mid.z)) > half:
			br_out += 1
	player.bot_wish = dir.normalized()
	if boss.dead and level.exit_pos.distance_to(p) < 1.6:
		print("[Info] %.0f s moving: hits by size %s, %.1f m away on average, boss stood still %.0f%% (frames by state %s)" % [br_gone, str(br_hits), br_far / (br_gone * 60.0), 100.0 * br_still / (br_gone * 60.0), str(br_why)])
		print("[%s] nothing in the walls (%d)" % ["Pass" if br_out == 0 else "Fail", br_out])
		print("[%s] %d of 6 bullets came back" % ["Pass" if player.chamber + player.pocket == 6 else "Fail", player.chamber + player.pocket])
		print("[Pass] dead, and reached the door")
		get_tree().quit()
	elif shot_frames > 60 * 90:
		print("[Fail] never got out: boss %s, you %s, door %s" % [boss.state, str(p), str(level.exit_pos)])
		get_tree().quit()


## Test: stand still in the cellar for 30 s. How much does the boss hurt you, and how?
func _boss_test() -> void:
	boss_taken += 100.0 - player.hp
	player.hp = 100.0
	boss_states[boss.state] = true
	if shot_frames % 120 == 0:
		print("[Info] t=%.0fs boss %s, %.1f m away, damage so far %.0f" % [shot_frames / 60.0, boss.state, Vector2(boss.global_position.x - player.global_position.x, boss.global_position.z - player.global_position.z).length(), boss_taken])
	if shot_frames == 60 * 30:
		print("[Info] 30 s standing still: %.0f damage, states seen %s" % [boss_taken, str(boss_states.keys())])
		get_tree().quit()

var rat_last := {}
var rat_stuck := {}

## Test: does what you stand on match what you see? Drops rays onto cinema seats and carnival
## bleachers and compares the hit height with the top of the drawn part.
func _seat_check() -> void:
	var space := level.get_world_3d().direct_space_state
	var tally := {"bad": 0, "n": 0}
	var probe := func(p: Vector3, want: float, what: String) -> void:
		var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 3.0, 0), p + Vector3(0, -0.5, 0), 1 | 16)
		var h := space.intersect_ray(q)
		if not h.is_empty() and h["collider"].get_parent().has_meta("shroom"):
			return   # a mushroom growing on it: you stand on that, fine
		var got: float = h["position"].y if not h.is_empty() else -1.0
		tally["n"] += 1
		if absf(got - want) > 0.02:
			tally["bad"] += 1
			if tally["bad"] <= 8:
				print("[Fail] %s at %s: stands at %.2f, drawn top %.2f" % [what, str(p.snapped(Vector3.ONE * 0.01)), got, want])
	for mi in level.find_children("*", "MultiMeshInstance3D", true, false):
		var mm: MultiMesh = mi.multimesh
		if not (mm.mesh is BoxMesh and (mm.mesh as BoxMesh).size.is_equal_approx(Vector3(0.75, 0.45, 0.7))):
			continue
		for k in mm.instance_count:
			var xf: Transform3D = mi.global_transform * mm.get_instance_transform(k)
			probe.call(xf * Vector3(0, 0, 0), 0.475, "seat")
			probe.call(xf * Vector3(0, 0, -0.3), 0.475, "seat front edge")
			probe.call(xf * Vector3(0.3, 0, 0.1), 0.475, "seat side")
			probe.call(xf * Vector3(0, 0.55, 0.3), 1.225, "seat back")
	for mi in level.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh is BoxMesh and is_equal_approx((mi.mesh as BoxMesh).size.z, 0.5) and is_equal_approx((mi.mesh as BoxMesh).size.y, 0.08) and level.theme == "carnival":
			probe.call(mi.global_position, mi.global_position.y + 0.04, "bleacher step")
	print("[%s] seat check (%s): %d of %d probes off" % ["Pass" if tally["bad"] == 0 else "Fail", level.theme, tally["bad"], tally["n"]])
	get_tree().quit()


## What a CharacterBody3D actually ran into on its last move. For test logs.
func _hits(b: CharacterBody3D) -> String:
	var what := []
	for k in b.get_slide_collision_count():
		var c := b.get_slide_collision(k)
		var o = c.get_collider()
		if o is Enemy:
			what.append("rat")
		elif c.get_normal().y > 0.7:
			continue
		else:
			var sz := ""
			for ch in o.get_children():
				if ch is CollisionShape3D:
					sz = str(ch.shape.size.snapped(Vector3.ONE * 0.01)) if ch.shape is BoxShape3D else ch.shape.get_class()
			what.append("%s %s n%s @%s" % [o.get_parent().name, sz, str(c.get_normal().snapped(Vector3.ONE * 0.1)), str(c.get_position().snapped(Vector3.ONE * 0.1))])
	return "vel %s, hits: %s" % [str(b.velocity.snapped(Vector3.ONE * 0.1)), ", ".join(what)]


## What solid things are within r of a body. For test logs.
func _touching(body: CollisionObject3D, r: float) -> String:
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := SphereShape3D.new()
	sh.radius = r
	q.shape = sh
	q.transform = Transform3D(Basis(), body.global_position + Vector3(0, 0.4, 0))
	q.collision_mask = 1 | 4 | 32
	q.exclude = [body.get_rid()]
	var what := []
	for h in body.get_world_3d().direct_space_state.intersect_shape(q, 8):
		var c: Node = h["collider"]
		if c is Enemy:
			what.append("rat")
			continue
		var sz := ""
		for ch in c.get_children():
			if ch is CollisionShape3D and ch.shape is BoxShape3D:
				sz = str(ch.shape.size.snapped(Vector3.ONE * 0.01))
		what.append("%s%s rot%.2f @%s" % [c.get_parent().name, sz, c.global_rotation.y, str(c.global_position.snapped(Vector3.ONE * 0.1))])
	return ", ".join(what)


## Test: rats chase you across a cinema auditorium. Report any that stop short of you.
func _rat_sim() -> void:
	player.hp = 100.0
	player.hurt_flash = 0.0
	if shot_frames == 1:
		peace = false
		var aud := -1
		for i in level.plan.areas.size():
			if level.plan.areas[i]["type"] == "auditorium":
				aud = i
				break
		if aud < 0:
			print("[Fail] no auditorium on this floor")
			get_tree().quit()
			return
		for e in enemies.duplicate():
			e.queue_free()
		enemies.clear()
		var r: Rect2i = level.plan.areas[aud]["main"]
		player.global_position = Vector3(r.position.x + 1.5, player.global_position.y, r.position.y + 1.5)
		var n := 0
		for k in 400:
			if n >= 10:
				break
			var c := Vector2i(r.position.x + randi() % r.size.x, r.position.y + randi() % r.size.y)
			if level.plan.walkable(c) and level.open.has(c) and level.plan.pos(c).distance_to(player.global_position) > 6.0:
				spawn_enemy(Enemy.Kind.RAT, level.plan.pos(c))
				n += 1
		print("[Info] auditorium area %d, %d rats" % [aud, n])
	if shot_frames == 20:
		for e in enemies:
			e.active = true
	if shot_frames % 60 == 0 and shot_frames > 30:
		for e in enemies:
			var id: int = e.get_instance_id()
			var p: Vector3 = e.global_position
			var d: float = Vector2(p.x - player.global_position.x, p.z - player.global_position.z).length()
			if rat_last.has(id) and p.distance_to(rat_last[id]) < 0.3 and d > 2.5:
				rat_stuck[id] = rat_stuck.get(id, 0) + 1
				if rat_stuck[id] == 2:
					print("[Info] rat stuck at %s (%.1f m from you), waypoint %s, solid tile: %s, touching: %s" % [str(p.snapped(Vector3.ONE * 0.1)), d, str(e.waypoint.snapped(Vector3.ONE * 0.1)), str(level.plan.nav.is_point_solid(level.plan.at(p))), _hits(e)])
			else:
				rat_stuck[id] = 0
			rat_last[id] = p
	if shot_frames == 60 * 25:
		var near := 0
		for e in enemies:
			if Vector2(e.global_position.x - player.global_position.x, e.global_position.z - player.global_position.z).length() < 2.0:
				near += 1
		print("[Info] after 25 s: %d of %d rats reached you" % [near, enemies.size()])
		get_tree().quit()

var walk_from := Vector3.ZERO
## --cornercheck: walk past every corner of the sofas, armchairs and tables, grazing it, and see how
## much of your speed you keep. --exactwalk walks on the exact (bullet) shapes instead, to compare.
var cc_props := []
var cc_run := -1
var cc_t := 0
var cc_from := Vector3.ZERO
var cc_dir := Vector3.ZERO
var cc_res := []
var cc_clear := true
const CC_FRAMES := 40


func _corner_check() -> void:
	if cc_run < 0:
		if "--exactwalk" in OS.get_cmdline_user_args():
			player.collision_mask = 1 | 16
		for n in level.find_children("*", "Node3D", true, false):
			if n.has_meta("cornercheck"):
				cc_props.append(n)
		cc_props = cc_props.slice(0, 8)
		cc_run = 0
		cc_t = 0
	if cc_t == CC_FRAMES:
		var got := (player.global_position - cc_from).dot(cc_dir) / (Player.WALK * CC_FRAMES / 60.0)
		if cc_clear:
			cc_res.append(got)
		if "--verbose" in OS.get_cmdline_user_args():
			print("  run %d %s %s: %.2f%s" % [cc_run, cc_props[cc_run / 16].get_meta("cornercheck"), "leave" if cc_run & 8 else "clip ", got, "" if cc_clear else " (blocked, not counted)"])
			if cc_clear and got < 0.5:
				var r0: Node3D = cc_props[cc_run / 16]
				print("    at %s (local %s) %s" % [str(player.global_position.snapped(Vector3.ONE * 0.01)),
					str((r0.global_transform.affine_inverse() * player.global_position).snapped(Vector3.ONE * 0.01)), _hits(player)])
		cc_run += 1
		cc_t = 0
	if cc_run >= cc_props.size() * 16:
		var stuck := cc_res.filter(func(x): return x < 0.5).size()
		var mean := 0.0
		for x in cc_res:
			mean += x
		mean /= maxf(1.0, cc_res.size())
		print("[%s] corners: %d clear runs past %d props, %d stuck (under half speed), mean speed kept %.0f%%" % [
			"Pass" if stuck == 0 else "Fail", cc_res.size(), cc_props.size(), stuck, mean * 100.0])
		get_tree().quit()
		return
	if cc_t == 0:
		var root: Node3D = cc_props[cc_run / 16]
		var box := AABB()
		var first := true
		for mi in root.find_children("*", "MeshInstance3D", true, false):
			var b: AABB = root.global_transform.affine_inverse() * (mi.global_transform * mi.get_aabb())
			box = b if first else box.merge(b)
			first = false
		var c := box.get_center()
		var hx := box.size.x * 0.5
		var hz := box.size.z * 0.5
		var k: int = cc_run % 16
		var sx := 1.0 if k & 1 else -1.0
		var sz := 1.0 if k & 2 else -1.0
		var along_x := (k & 4) != 0
		var leave := (k & 8) != 0
		var h_along := hx if along_x else hz
		var h_side := hz if along_x else hx
		var lat: float   # how far out from the prop's centre line, across
		var lon: float   # where along
		if leave:
			lat = h_side + 0.38 + 0.02   # beside the side, touching, drifting into it, walking out past the end
			lon = 0.0
		else:
			lat = h_side + 0.38 - 0.12   # your shoulder clips the corner, walking straight
			lon = h_along + 0.9
		var drift := -0.2 if leave else 0.0
		var start: Vector3
		var dir: Vector3
		var axis: Vector3
		if along_x:
			start = Vector3(c.x + (sx * lon if not leave else 0.0), 0, c.z + sz * lat)
			axis = Vector3(-sx, 0, 0) if not leave else Vector3(sx, 0, 0)
			dir = axis + Vector3(0, 0, sz * drift)
		else:
			start = Vector3(c.x + sx * lat, 0, c.z + (sz * lon if not leave else 0.0))
			axis = Vector3(0, 0, -sz) if not leave else Vector3(0, 0, sz)
			dir = axis + Vector3(sx * drift, 0, 0)
		var g0 := root.global_transform * start
		g0.y = root.global_position.y + 0.05
		var gd := (root.global_basis * dir).normalized()
		player.global_position = g0
		player.velocity = Vector3.ZERO
		player.bot_wish = gd
		cc_from = g0
		var ax := root.global_basis * axis
		cc_dir = Vector3(ax.x, 0, ax.z).normalized()
		# is the way past clear of everything else? (a capsule run along just outside the prop)
		var out := (Vector3(0, 0, sz * 0.3) if along_x else Vector3(sx * 0.3, 0, 0))
		var sh := CapsuleShape3D.new()
		sh.radius = 0.38
		sh.height = 1.75
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = sh
		q.collision_mask = 1 | 32
		var skip := [player.get_rid()]
		for bd in root.find_children("*", "StaticBody3D", true, false):
			skip.append(bd.get_rid())
		q.exclude = skip
		cc_clear = true
		for f in 7:
			var lp := start + out + axis * (f * 0.6)
			var gp := root.global_transform * lp
			gp.y = root.global_position.y + 0.05 + 0.875 + 0.06
			q.transform = Transform3D(Basis(), gp)
			if not player.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
				cc_clear = false
	cc_t += 1


## --wallcheck: go along every wall, both ways, leaning into it (30, 50 and 65 degrees off straight), from one
## end to just past the other. Says where you stop and on what. --verbose lists every one. --peace with it.
var wc_run := 0
var wc_t := 0
var wc_slow := 0
var wc_last := Vector3.ZERO
var wc_by := {}
var wc_done := 0

func _wall_check() -> void:
	var walls: Array = level.plan.walls.filter(func(w): return w["len"] >= 2.0)
	if wc_run >= walls.size() * 6:
		print("[%s] floor %d %s walls: %d runs, what stopped you: %s" % ["Fail" if wc_by.has("trim") else "Pass", shot_floor, level.theme, wc_done, str(wc_by)])
		get_tree().quit()
		return
	var w: Dictionary = walls[wc_run / 6]
	var along: Vector3 = w["along"] * (1.0 if wc_run % 2 == 0 else -1.0)
	var lean := deg_to_rad([30.0, 50.0, 65.0][(wc_run % 6) / 2])
	var half: float = w["len"] * 0.5
	if wc_t == 0:
		player.global_position = w["mid"] - along * (half - 0.6) + w["n"] * 0.42 + Vector3(0, 0.05, 0)
		player.velocity = Vector3.ZERO
		player.trapped = 0.0
		player.hp = 100.0
		wc_slow = 0
		player.bot_wish = along * cos(lean) - w["n"] * sin(lean)
	var at: float = (player.global_position - w["mid"]).dot(along)
	var moved: float = (player.global_position - wc_last).dot(along) * 60.0
	if wc_t > 12:
		wc_slow = wc_slow + 1 if moved < Player.WALK * cos(lean) * 0.25 else 0
	wc_last = player.global_position
	wc_t += 1
	var corner := false   # the next wall of the room: that's meant to stop you
	for k in player.get_slide_collision_count():
		var c := player.get_slide_collision(k)
		if c.get_normal().dot(along) < -0.95 and (c.get_collider() as CollisionObject3D).collision_layer == 1:
			corner = corner or half - at < 0.6
	if wc_slow > 20 or at > half + 0.3 or wc_t > 400:
		wc_done += 1
		if wc_slow > 20 and not corner:
			var what := "wedged"   # in a gap behind something, mostly
			for k in player.get_slide_collision_count():
				var c := player.get_slide_collision(k)
				if c.get_normal().y > 0.7 or absf(c.get_normal().dot(w["n"])) > 0.99:
					continue
				var o: Node = c.get_collider()
				var root: Node = o.get_parent()
				# it ought to stop you if it's a piece of furniture. not if it's barely off the wall
				var sticks_out: float = (c.get_position() - w["mid"]).dot(w["n"])
				what = "trim" if sticks_out < 0.2 else "furniture"
			wc_by[what] = wc_by.get(what, 0) + 1
			if "--verbose" in OS.get_cmdline_user_args():
				print("  %s: lean %.0f, %.2f m from the end, at %s area %d, %s" % [what, rad_to_deg(lean), half - at, str(player.global_position.snapped(Vector3.ONE * 0.01)), w["area"], _hits(player)])
		wc_run += 1
		wc_t = 0


## --nexttest: take the stairs at 2 s, and time it: the switch itself, then the frames after.
var nt_t0 := 0
var nt_frames := []


func _next_test() -> void:
	var now := Time.get_ticks_usec()
	if shot_frames == 120:
		var t0 := Time.get_ticks_usec()
		next_floor()
		print("[Info] next_floor() took %.0f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
		nt_t0 = Time.get_ticks_usec()
	elif shot_frames > 120 and shot_frames <= 300:
		nt_frames.append((now - nt_t0) / 1000.0)
		nt_t0 = now
	elif shot_frames > 300:
		var worst := 0.0
		var slow := 0
		for f in nt_frames:
			worst = maxf(worst, f)
			slow += 1 if f > 50.0 else 0
		var first := []
		for f in nt_frames.slice(0, 8):
			first.append("%.0f" % f)
		print("[Info] after: first frames %s ms, worst %.0f ms, %d frames over 50 ms" % [" ".join(first), worst, slow])
		get_tree().quit()


var walk_k := 0
var walk_snags := 0

## Test: walk the route to the exit the way a rat would path, and report every place we get stuck.
func _walk_bot() -> void:
	var p: Vector3 = player.global_position
	var goal: Vector3 = level.exit_pos
	var wp: Vector3 = level.plan.step_toward(p, goal)
	if "--human" in OS.get_cmdline_user_args():
		# like a person: head for a spot a few tiles on along the route, drifting side to side
		var path: Array = level.plan.path
		var here := 0
		var bd := INF
		for k in range(maxi(0, walk_k - 4), mini(path.size(), walk_k + 12)):
			var dd: float = Vector2(path[k].x + 0.5 - p.x, path[k].y + 0.5 - p.z).length()
			if dd < bd:
				bd = dd
				here = k
		walk_k = maxi(walk_k, here)
		var aim: Vector3 = level.plan.pos(path[mini(walk_k + 3, path.size() - 1)])
		var side := Vector3(aim.z - p.z, 0, p.x - aim.x).normalized()
		wp = aim + side * sin(shot_frames * 0.013) * 0.6
	var d := Vector3(wp.x - p.x, 0, wp.z - p.z)
	player.bot_wish = d.normalized() if d.length() > 0.05 else Vector3.ZERO
	if d.length() > 0.05:
		player.yaw = atan2(-d.x, -d.z)
	if shot_frames == 1:
		walk_from = p
	if Vector2(goal.x - p.x, goal.z - p.z).length() < 1.6:
		print("[Pass] floor %d: reached the exit in %.0f s, %d snags" % [shot_floor, shot_frames / 60.0, walk_snags])
		get_tree().quit()
		return
	if shot_frames % 90 == 0:
		if p.distance_to(walk_from) < 0.6:
			walk_snags += 1
			var q := PhysicsShapeQueryParameters3D.new()
			var sh := SphereShape3D.new()
			sh.radius = 0.6
			q.shape = sh
			q.transform = Transform3D(Basis(), p + Vector3(0, 0.7, 0))
			q.collision_mask = 1 | 16 | 32
			q.exclude = [player.get_rid()]
			var what := []
			for h in player.get_world_3d().direct_space_state.intersect_shape(q, 8):
				var c: Node = h["collider"]
				var owner_n: Node = c.get_parent()
				var label := String(owner_n.name)
				if owner_n is MeshInstance3D and owner_n.mesh != null:
					label = owner_n.mesh.get_class()
					if owner_n.mesh is BoxMesh:
						label += str(owner_n.mesh.size)
				var sz := ""
				for ch in c.get_children():
					if ch is CollisionShape3D and ch.shape is BoxShape3D:
						sz = str(ch.shape.size)
				what.append("%s%s @%s" % [label, sz, str(c.global_position.snapped(Vector3.ONE * 0.1))])
			print("[Info] snag at %s area %d (%s), heading to %s, touching: %s" % [str(p.snapped(Vector3.ONE * 0.1)), level.area_of(p), level.plan.areas[maxi(level.area_of(p), 0)]["type"], str(wp.snapped(Vector3.ONE * 0.1)), ", ".join(what)])
			if "--verbose" in OS.get_cmdline_user_args():
				print("    trapped %.1f floor %s wish %s %s" % [player.trapped, player.is_on_floor(), str(player.bot_wish.snapped(Vector3.ONE * 0.1)), _hits(player)])
			player.global_position = Vector3(wp.x, p.y + 0.2, wp.z)   # get past it and keep looking
		walk_from = player.global_position
	if shot_frames > 60 * 400:
		print("[Fail] floor %d: never reached the exit, %d snags" % [shot_floor, walk_snags])
		get_tree().quit()


## Test: holding Shift changes nothing. Same walk speed, and everything else still registers.
func _shift_sim() -> void:
	var f := shot_frames
	if f == 20:
		_sim_key(KEY_W, true)
	elif f == 40:
		print("[Info] W: speed=%.2f (walk is %.2f)" % [Vector2(player.velocity.x, player.velocity.z).length(), player.WALK])
		_sim_key(KEY_SHIFT, true)
	elif f == 60:
		print("[Info] shift+W: speed=%.2f (walk is %.2f)" % [Vector2(player.velocity.x, player.velocity.z).length(), player.WALK])
		_sim_mouse(MOUSE_BUTTON_LEFT, true)
	elif f == 62:
		_sim_mouse(MOUSE_BUTTON_LEFT, false)
	elif f == 70:
		print("[Info] shift+click: chamber=%d (was 6)" % player.chamber)
		_sim_key(KEY_R, true)
	elif f == 72:
		_sim_key(KEY_R, false)
	elif f == 80:
		print("[Info] shift+R: cylinder open=%s" % player.cyl_open)
		_sim_key(KEY_R, true)
	elif f == 82:
		_sim_key(KEY_R, false)
		_sim_key(KEY_SPACE, true)
	elif f == 86:
		print("[Info] shift+space: vertical speed=%.2f" % player.velocity.y)
		_sim_key(KEY_SPACE, false)
		_sim_key(KEY_W, false)
		_sim_key(KEY_SHIFT, false)
		print("[Pass] mouse left alone" if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE else "[Fail] test grabbed the mouse")


func _sim_key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	e.shift_pressed = Input.is_physical_key_pressed(KEY_SHIFT) or (k == KEY_SHIFT and down)
	Input.parse_input_event(e)


func _sim_mouse(b: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	e.shift_pressed = Input.is_physical_key_pressed(KEY_SHIFT)
	Input.parse_input_event(e)


func _key_ev(k: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e
