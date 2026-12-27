extends Node
## Watching one enemy go at you: play.bat watch KIND. It builds a floor that kind lives on, picks one of its
## rooms, and stands a dummy of you in it that can't be hurt. Every 10 to 15 s the dummy turns up somewhere
## else in the room. A camera follows the enemy, keeping the dummy in shot. Nothing is played for you: the
## dummy doesn't shoot, it just stands and faces where it's told, so you can see what the thing does.
## Keys: 1-9 pick the enemy, Tab or ] the next one (Shift+Tab or [ back), N a new room, Space move the dummy now, L where it looks, C the camera,
## M makes the dummy side-step, - and = slower and faster, drag to swing the camera round, wheel to zoom, WASD nudge the dummy.

const KINDS := ["rat", "shroom", "bat", "raccoon", "deer", "marmoset", "cat", "roach", "elephant"]
const FLOORS := {"rat": [1, 2, 3], "shroom": [1, 2, 3], "bat": [1, 2, 3, 5, 6], "raccoon": [5], "deer": [5],
	"marmoset": [5, 6], "cat": [6], "roach": [4], "elephant": [4]}
const LOOKS := ["random", "at it", "away"]
const CAMS := ["follow", "behind it", "dummy's eyes"]
const SPEEDS := [0.25, 0.5, 0.75, 1.0]

var kind := "rat"
var area := -1
var target = null           # the enemy (or the boss)
var look := 0
var cam_mode := 0
var speed_i := 3
var speed := 1.0
var move_in := 12.0         # until the dummy moves
var face_yaw := 0.0         # for "random"
var hits: Array = []        # [time, damage, by]
var clock := 0.0
var orbit := 0.0            # how far the camera's been swung round by hand
var zoom := 1.0
var dragging := false
var cam_dir := Vector3.RIGHT
var last_state := ""
var cap_test := 0
var strafe := false          # the dummy side-steps back and forth, to see what leads its shots
var strafe_t := 0.0
var strafe_dir := 1.0
var high_look := false       # creatures look as if you were high (look_high in the shaders), the camera stays sober

var cam: Camera3D
var dummy: Node3D
var label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	cam = Camera3D.new()
	cam.fov = 70.0
	add_child(cam)
	dummy = _build_dummy()
	add_child(dummy)
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	strafe = "--strafe" in OS.get_cmdline_user_args()
	high_look = "--high" in OS.get_cmdline_user_args()
	RenderingServer.global_shader_parameter_set("look_high", 1.0 if high_look else 0.0)
	label = Label.new()
	label.position = Vector2(18, 14)
	label.add_theme_font_size_override("font_size", 17)
	label.add_theme_color_override("font_color", Color(0.95, 0.93, 0.86))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)


## Plain grey, with a nose so you can see which way it's facing.
func _build_dummy() -> Node3D:
	var n := Node3D.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.55, 0.52)
	m.roughness = 0.9
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.3
	cap.height = 1.75
	body.mesh = cap
	body.material_override = m
	body.position.y = 0.875
	n.add_child(body)
	var nose := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.14, 0.1, 0.3)
	nose.mesh = b
	var nm := StandardMaterial3D.new()
	nm.albedo_color = Color(0.85, 0.3, 0.2)
	nose.material_override = nm
	nose.position = Vector3(0, 1.6, -0.3)
	n.add_child(nose)
	return n


func start(k: String) -> void:
	kind = k if k in KINDS else "rat"
	var main = G.main
	var floors: Array = FLOORS[kind]
	var n: int = floors[randi() % floors.size()]
	if kind in ["roach", "elephant"]:
		main.boss_pick = kind
	G.runs = 1
	G.floor_num = n
	main.player.reset_run()
	G.state = "play"
	main.load_floor(n)
	main.mus.muted = true   # no music in here
	main.peace = false
	main.hud.visible = false
	for e in main.npcs:
		e.queue_free()
	main.npcs.clear()
	hits.clear()
	clock = 0.0
	orbit = 0.0
	target = null
	if _boss_kind():
		target = main.boss
		area = -1
	else:
		for e in main.enemies:
			e.queue_free()
		main.enemies.clear()
		area = _pick_room()
		_spawn()
	_move_dummy()
	cam.global_position = main.player.global_position + Vector3(4, 4, 4)
	print("[Info] watching %s on floor %d, area %d" % [kind, n, area])


func _boss_kind() -> bool:
	return kind in ["roach", "elephant"]


## A room, not a hall or a door, and a decent size.
func _pick_room() -> int:
	var lv = G.level
	var best := []
	for i in range(1, lv.plan.areas.size()):
		var a: Dictionary = lv.plan.areas[i]
		if a["type"] in ["door", "hall"]:
			continue
		var r: Rect2i = a["main"]
		if r.size.x * r.size.y >= 40:
			best.append(i)
	if best.is_empty():
		return 1
	return best[randi() % best.size()]


func _spawn() -> void:
	var main = G.main
	var lv = G.level
	var k: int = {"rat": Enemy.Kind.RAT, "shroom": Enemy.Kind.SHROOM, "bat": Enemy.Kind.BAT, "raccoon": Enemy.Kind.RACCOON,
		"deer": Enemy.Kind.DEER, "marmoset": Enemy.Kind.MARMOSET, "cat": Enemy.Kind.CAT}[kind]
	var at = lv._spot(area, 0.5)
	if at == null:
		at = lv.area_center(area)
	if k == Enemy.Kind.CAT:
		at = Vector3.ZERO   # it finds its own way in from outside
	main.spawn_enemy(k, Vector3(at.x, 2.2 if k == Enemy.Kind.BAT else 0.0, at.z))
	target = main.enemies[-1]
	target.active = true
	if k == Enemy.Kind.BAT:
		target.fly = "hunt"
		target._bat_wake()
	elif k == Enemy.Kind.RACCOON:
		target._provoke()   # left alone it only steals


## Somewhere free in the room, 4 to 12 m from the enemy.
func _move_dummy() -> void:
	var p = G.player
	var lv = G.level
	var from: Vector3 = target.global_position if is_instance_valid(target) else p.global_position
	var spot = null
	for k in 40:
		var q
		if _boss_kind():
			var h: float = lv.arena_half - 2.0
			q = target.arena + Vector3(randf_range(-h, h), 0, randf_range(-h, h)) if target != null else null
		else:
			q = lv._spot(area, 0.5)
		if q == null:
			continue
		var d := Vector2(q.x - from.x, q.z - from.z).length()
		if d >= (6.0 if _boss_kind() else 4.0) and d <= (14.0 if _boss_kind() else 12.0):
			spot = q
			break
		if spot == null:
			spot = q
	if spot == null:
		spot = lv.start_pos()
	face_yaw = randf() * TAU
	p.place(Vector3(spot.x, 0.1, spot.z), face_yaw)
	p.trapped = 0.0
	move_in = randf_range(10.0, 15.0)


func _process(delta: float) -> void:
	if G.state != "play":
		return
	var main = G.main
	var p = G.player
	var dt := delta / maxf(Engine.time_scale, 0.01)   # real time, for the camera
	clock += delta
	main.input_block = 1.0   # the dummy doesn't fire, jump or swing
	# it can't be hurt: note the hit, put the health back
	if p.hp < 100.0:
		hits.push_front([clock, 100.0 - p.hp])
		print("[Info] %.1fs: dummy hit for %.0f" % [clock, 100.0 - p.hp])   # by it, or by something it threw
		if hits.size() > 6:
			hits.pop_back()
		p.hp = 100.0
	p.dead = false
	G.fumes = 0.0   # spores trip you: the camera stays sober
	G.trip = 0.0
	if cam_mode != 2:
		p.hurt_flash = 0.0   # the red's for the dummy's eyes only
	if not is_instance_valid(target) or (not _boss_kind() and target.dying):
		if _boss_kind():
			start(kind)
			return
		_spawn()
	if "--cycletest" in OS.get_cmdline_user_args() and clock >= 1.0:   # test: press Tab every second
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_TAB
		ev.pressed = true
		Input.parse_input_event(ev)
		return
	if kind == "cat" and "--leapshot" in OS.get_cmdline_user_args() and target.st == "leap" and not target.dying:   # test: one round mid-leap
		target.take_damage(35.0, Vector3.FORWARD)
		print("[%s] shot once mid-leap: hp %.0f, dying %s" % ["Pass" if target.dying else "Fail", target.hp, target.dying])
		get_tree().quit()
	if kind == "shroom" and "--capshot" in OS.get_cmdline_user_args() and clock > 0.5:   # test: two to the cap, then one to the stalk of a new one
		var n := 0
		for o in target.get_shape_owners():
			n += target.shape_owner_get_shape_count(o)
		var cap := -1
		var stalk := -1
		for i in n:
			if target.shape_owner_get_owner(target.shape_find_owner(i)) == target.stem:
				stalk = i
			else:
				cap = i
		if cap_test == 0:
			target.hit_shape(cap, 100.0, Vector3.FORWARD)
			print("[%s] one to the cap: dying %s" % ["Pass" if not target.dying else "Fail", target.dying])
			target.hit_shape(cap, 100.0, Vector3.FORWARD)
			print("[%s] two to the cap: dying %s" % ["Pass" if target.dying else "Fail", target.dying])
			cap_test = 1
			return
		elif cap_test == 1 and not target.dying:
			target.hit_shape(stalk, 100.0, Vector3.FORWARD)
			print("[%s] one to the stalk: dying %s" % ["Pass" if target.dying else "Fail", target.dying])
			get_tree().quit()
	move_in -= delta
	if move_in <= 0.0:
		_move_dummy()
	# which way the dummy looks
	var to: Vector3 = target.global_position - p.global_position
	match LOOKS[look]:
		"random":
			p.yaw = face_yaw
		"at it":
			p.yaw = atan2(-to.x, -to.z)
		"away":
			p.yaw = atan2(to.x, to.z)
	p.pitch = 0.0
	p.bot_wish = Vector3.ZERO
	if strafe:
		strafe_t -= delta
		if strafe_t <= 0.0:
			strafe_t = randf_range(0.8, 1.8)
			strafe_dir = -strafe_dir
		var across := Vector3(-to.z, 0, to.x).normalized()
		p.bot_wish = across * strafe_dir
	dummy.global_position = p.global_position
	dummy.rotation.y = p.yaw
	dummy.visible = cam_mode != 2
	p.visible = cam_mode == 2
	var now := _state()
	if now != last_state and not now.begins_with("fury"):
		print("[Info] %.1fs: %s %s -> %s" % [clock, kind, last_state, now])
		last_state = now
	_camera(dt)
	_text()


func _camera(dt: float) -> void:
	var p = G.player
	if cam_mode == 2:
		p.cam.current = true
		return
	cam.current = true
	var e: Vector3 = target.global_position
	var big := 3.0 if _boss_kind() else 1.0
	var look_at_p: Vector3 = e.lerp(p.global_position, 0.35) + Vector3(0, 1.0 * big, 0)
	var sep := Vector2(e.x - p.global_position.x, e.z - p.global_position.z)
	var top := 7.0
	if area >= 0 and G.level.plan != null and G.level.plan.areas[area].has("h"):
		top = minf(top, float(G.level.plan.areas[area]["h"]) - 0.4)
	var dir: Vector3     # which way from the middle of it all
	var dist: float
	var rise: float
	if cam_mode == 0:
		# off to the side of the line between them, so both are in shot; it keeps to the side it's on
		if sep.length() > 0.6:
			var side := Vector3(-sep.y, 0, sep.x).normalized()
			if side.dot(cam_dir) < 0.0:
				side = -side
			cam_dir = side
		dir = cam_dir
		dist = clampf(sep.length() * 0.8 + 4.0, 5.0, 13.0) * big * zoom
		rise = 2.2 * big
	else:
		var back: Vector3 = target.global_basis.z
		back.y = 0.0
		dir = back.normalized() if back.length() > 0.1 else Vector3.BACK
		dist = 4.5 * big * zoom
		rise = 2.0 * big
		look_at_p = e + (p.global_position - e) * 0.5 + Vector3(0, 1.0 * big, 0)
	# try round the fight for the clearest view, under the ceiling, out of the walls
	var space := cam.get_world_3d().direct_space_state
	var skip: Array[RID] = [p.get_rid()]
	if target is CollisionObject3D:
		skip.append(target.get_rid())
	var best := -INF
	var want := look_at_p + Vector3(0, 2, 0)
	for a in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.3, -2.3, PI]:
		var w: Vector3 = look_at_p + dir.rotated(Vector3.UP, orbit + a) * dist + Vector3(0, rise, 0)
		w.y = minf(w.y, maxf(top, 1.5))
		var q := PhysicsRayQueryParameters3D.create(look_at_p, w, 1 | 32)
		q.exclude = skip
		var hit := space.intersect_ray(q)
		var clear := look_at_p.distance_to(w)
		if not hit.is_empty():
			clear = maxf(0.0, look_at_p.distance_to(hit["position"]) - 0.4)
		var score := minf(clear, dist) / dist - absf(a) * 0.12
		if score > best:
			best = score
			want = look_at_p + (w - look_at_p).normalized() * clear
	if want.distance_to(look_at_p) < 1.5:   # boxed in: straight up over it instead
		want = look_at_p + Vector3(0, minf(3.0, maxf(top - look_at_p.y, 1.0)), 0) + dir * 0.5
	cam.global_position = cam.global_position.lerp(want, minf(1.0, dt * 3.0))
	if cam.global_position.distance_to(look_at_p) > 0.3:
		cam.look_at(look_at_p)


func _state() -> String:
	var e = target
	match kind:
		"bat":
			return e.fly
		"deer":
			return e.deer_mode + (" (lunging)" if e.lunge > 0.0 else "")
		"marmoset":
			return e.mm_state
		"raccoon":
			return "fury %.1fs" % e.fury if e.fury > 0.0 else "thief"
		"cat":
			return e.st
		"roach", "elephant":
			return e.state
		"rat":
			return "hunting" if e.hunt != null else "startled" if e.startle > 0.0 else "rushing"
	return ""


func _text() -> void:
	var p = G.player
	var d := Vector2(target.global_position.x - p.global_position.x, target.global_position.z - p.global_position.z).length()
	var s := "WATCHING %s   %s   %.1f m away   dummy moves in %.0f s   speed %.2fx\n" % [kind.to_upper(), _state(), d, maxf(0.0, move_in), speed]
	s += "dummy looks: %s   moving: %s   camera: %s   look: %s\n" % [LOOKS[look], "side-stepping" if strafe else "standing", CAMS[cam_mode], "high" if high_look else "sober"]
	if hits.is_empty():
		s += "no hits yet\n"
	else:
		var parts := []
		for h in hits:
			parts.append("-%.0f at %.1fs" % [h[1], h[0]])
		s += "hits: " + ", ".join(parts) + "\n"
	s += "\n"
	for i in KINDS.size():
		s += ("[%d %s]   " if KINDS[i] == kind else "%d %s   ") % [i + 1, KINDS[i]]
	s += "Tab / ] next   Shift+Tab / [ back"
	s += "\nN new room   Space move the dummy now   L where it looks   M side-step   H high look   C camera   - = speed   drag to swing round   wheel zoom   WASD nudge the dummy"
	label.text = s


func _unhandled_input(event: InputEvent) -> void:
	if G.state != "play":
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode
		if k >= KEY_1 and k <= KEY_9 and k - KEY_1 < KINDS.size():
			start(KINDS[k - KEY_1])
		elif k == KEY_TAB or k == KEY_BRACKETRIGHT or k == KEY_BRACKETLEFT:   # the next one along, or back
			var back: bool = k == KEY_BRACKETLEFT or (k == KEY_TAB and event.shift_pressed)
			start(KINDS[wrapi(KINDS.find(kind) + (-1 if back else 1), 0, KINDS.size())])
		elif k == KEY_N:
			start(kind)
		elif k == KEY_SPACE:
			_move_dummy()
		elif k == KEY_M:
			strafe = not strafe
		elif k == KEY_H:
			high_look = not high_look
			RenderingServer.global_shader_parameter_set("look_high", 1.0 if high_look else 0.0)
		elif k == KEY_L:
			look = (look + 1) % LOOKS.size()
		elif k == KEY_C:
			cam_mode = (cam_mode + 1) % CAMS.size()
			orbit = 0.0
		elif k == KEY_MINUS:
			speed_i = maxi(0, speed_i - 1)
		elif k == KEY_EQUAL:
			speed_i = mini(SPEEDS.size() - 1, speed_i + 1)
		else:
			return
		speed = SPEEDS[speed_i]
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = maxf(0.4, zoom * 0.9)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = minf(2.5, zoom * 1.1)
	elif event is InputEventMouseMotion and dragging:
		orbit -= event.relative.x * 0.008
