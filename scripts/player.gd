extends CharacterBody3D
class_name Player
## Charlie. Revolver, nail bat, a can of paint, and a rag.

const WALK := 6.175     # 6.5 - 5%
const JUMP := 5.6
const GRAV := 17.0

var head: Node3D
var cam: Camera3D
var vm: Node3D
var gun: Node3D
var drum: Node3D
var drum_rounds: Array = []
var can_node: Node3D
var can_band: StandardMaterial3D
var bat: Node3D
var flash_light: OmniLight3D
var flash_mesh: MeshInstance3D

var hp := 100.0
var max_hp := 100.0
var chamber := 6
var pocket := 0
var can_charge := 100.0
var has_gun := false
var dead := false

var yaw := 0.0
var pitch := 0.0
var fire_cd := 0.0
var cyl_open := false
var open_k := 0.0
var load_cd := 0.0
var bat_cd := 0.0
var bat_t := -1.0
var bat_hit_done := false
var huffing := false
var huff_held := 0.0      # real seconds of this huff, for bullet time
var trapped := 0.0       # seconds left with your leg in a bear trap
var trapped_at := Vector3.ZERO
var bot_wish := Vector3.ZERO   # test runs only: walk this way instead of reading keys
## How fast a can goes. Everything a huff does to you runs at this, so whatever it's set to a whole can is
## worth the same: the healing, the fumes, the trip, and how far it takes you into a blackout.
const HUFF_PACE := 1.5
const NUMB := 0.8          # on paint you take 20% less from everything
const SPRAY_PATH := "res://sounds/spray.ogg"   # Everyday Cinematic Sounds (credited in the README and the exe's properties)
const SPRAY_LOOP := 0.3    # loops from here to the end; same as LOOP in tools/sounds/spray_loop.py
const SPRAY_DB := -10.0    # back in the mix
const BREATH_DB := -15.0   # you breathing it in, under the spray
var huff_snd_t := 0.0
var spray: AudioStreamPlayer
var spray_on := false
var spray_k := 0.0         # fades out fast when you let go
var hurt_flash := 0.0
var blackout := 0.0
var bob_t := 0.0
var recoil := 0.0
## the round under the hammer (index chamber-1) sits at the top of the drum
const CYL_HOME := PI * 0.5 - 5.0 * TAU / 6.0
const LOAD_TIME := 0.2
const VM_LAYER := 1 << 10   # only the viewmodel key light touches this
var cyl_rot := CYL_HOME
var cyl_vis := CYL_HOME
var crane: Node3D
var hammer: Node3D
var chamber_marks: Array = []   # rear-face centre of each chamber (drum space)
var lhand: Node3D
var rarm: Node3D
var loose: Node3D               # the round between your fingers
var vis_loaded := 6
var load_t := -1.0
var load_idx := 0
var load_from := Transform3D()
var hammer_k := 0.0
var lhand_k := 0.0
var flash_t := 0.0
var shots := 0                 # total fired and where from
var shot_pos := Vector3.ZERO
var mouse_delta := Vector2.ZERO
var safe_pos := Vector3.ZERO
var safe_t := 0.0
var sens := 0.0022
var prompt := ""
# the house of stairs: your down is whatever you're standing on
var esc := false             # this floor lets you walk on walls
var tilt := Basis()          # turns the world's up into yours. you face tilt * Basis(UP, yaw)
var safe_tilt := Basis()
var view_off := Transform3D()   # after a turn the camera starts where it was and eases into place
var roll := 0.0
var flip_cd := 0.0
var air_t := 0.0
var flips := 0
var hint_t := 0.0
var exit_told := false
var cap_shape: CapsuleShape3D


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 32   # walls and floors, and the smoothed walking shapes of props (not their exact ones)
	if "--exactwalk" in OS.get_cmdline_user_args():
		collision_mask = 1 | 16   # test: walk on the exact (bullet) shapes, to compare
	floor_snap_length = 0.3
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)
	cap_shape = cap
	head = Node3D.new()
	head.position.y = 1.6
	add_child(head)
	cam = Camera3D.new()
	cam.fov = 82.0
	cam.near = 0.03
	cam.far = 3000.0
	head.add_child(cam)
	cam.current = true
	_build_viewmodel()


func reset_run() -> void:
	hp = max_hp
	chamber = 6
	pocket = 0
	can_charge = 100.0
	dead = false
	blackout = 0.0
	hurt_flash = 0.0
	cyl_open = false
	load_t = -1.0
	cyl_rot = CYL_HOME
	cyl_vis = CYL_HOME
	has_gun = false
	bat_t = -1.0
	G.fumes = 0.0
	G.trip = 0.0


func place(pos: Vector3, yaw_v := 0.0) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	yaw = yaw_v
	pitch = 0.0
	safe_pos = pos
	esc = G.level != null and G.level.theme == "escher"
	tilt = Basis()
	safe_tilt = Basis()
	view_off = Transform3D()
	up_direction = Vector3.UP
	transform.basis = Basis(Vector3.UP, yaw)
	air_t = 0.0
	flips = 0
	hint_t = 0.0
	exit_told = false


# ---------------------------------------------------------------- input / update

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and G.state == "play":
		var rel: Vector2 = event.relative
		yaw -= rel.x * sens
		pitch = clampf(pitch + rel.y * sens * (1.0 if G.invert_y else -1.0), -1.5, 1.5)
		mouse_delta += rel


## Edge-detect the held state once per physics tick (see G.held for why not the action map).
const EDGE_ACTIONS := ["fire", "melee", "reload", "jump", "interact", "huff"]
var held_prev := {}
var just := {}


func _poll_input() -> void:
	for a in EDGE_ACTIONS:
		var now := G.held(a)
		just[a] = now and not held_prev.get(a, false)
		held_prev[a] = now


func pressed_now(a: String) -> bool:
	return just.get(a, false)


func _physics_process(delta: float) -> void:
	_poll_input()
	if G.state == "title":
		yaw += delta * 0.12
		return
	if G.state != "play" or dead:
		return
	var blocked: bool = G.main.input_block > 0.0
	fire_cd -= delta
	load_cd -= delta
	bat_cd -= delta
	flash_t -= delta
	hurt_flash = maxf(0.0, hurt_flash - delta * 2.5)

	if esc:
		_move_surface(delta, blocked)
	else:
		_move_flat(delta, blocked)

	_update_huff(delta, blocked)
	_update_bat(delta)

	if not blocked:
		if pressed_now("fire"):
			fire()
		if pressed_now("melee"):
			swing()
		if pressed_now("reload"):
			toggle_cylinder()
	_update_interact(blocked)


func _move_flat(delta: float, blocked: bool) -> void:
	var input := Vector2(float(G.held("move_right")) - float(G.held("move_left")), float(G.held("move_back")) - float(G.held("move_forward")))
	if input.length() > 1.0:
		input = input.normalized()
	var wish := Basis(Vector3.UP, yaw) * Vector3(input.x, 0, input.y)
	if bot_wish != Vector3.ZERO:
		wish = bot_wish   # a test bot is steering
	if G.fumes > 0.4:
		wish = wish.rotated(Vector3.UP, sin(Time.get_ticks_msec() * 0.0013) * 0.4 * (G.fumes - 0.4))
	var spd := WALK
	if trapped > 0.0:
		trapped -= delta
		wish = Vector3.ZERO
		velocity.x = 0.0
		velocity.z = 0.0
		global_position.x = trapped_at.x
		global_position.z = trapped_at.z
	if huffing:
		spd *= 0.55
	var accel := 60.0 if is_on_floor() else 18.0
	velocity.x = move_toward(velocity.x, wish.x * spd, accel * delta)
	velocity.z = move_toward(velocity.z, wish.z * spd, accel * delta)
	if not is_on_floor():
		velocity.y -= GRAV * delta
	elif pressed_now("jump") and not blocked and trapped <= 0.0:
		velocity.y = JUMP
	move_and_slide()

	if is_on_floor():
		safe_t += delta
		if safe_t > 0.5:
			safe_t = 0.0
			safe_pos = global_position
	if global_position.y < -25.0:
		take_damage(20.0)
		global_position = safe_pos + Vector3.UP
		velocity = Vector3.ZERO
		G.main.hud.flash_msg("you fell into the void. it fell into you.")


## Walking in the house of stairs. The same as anywhere else, except up is whatever the surface
## under you says it is.
func _move_surface(delta: float, blocked: bool) -> void:
	var u := tilt.y.normalized()
	var input := Vector2(float(G.held("move_right")) - float(G.held("move_left")), float(G.held("move_back")) - float(G.held("move_forward")))
	if input.length() > 1.0:
		input = input.normalized()
	var face := tilt * Basis(Vector3.UP, yaw)
	var wish := face * Vector3(input.x, 0, input.y)
	if bot_wish != Vector3.ZERO:
		wish = (bot_wish - u * bot_wish.dot(u)).limit_length(1.0)   # a test bot is steering
	if G.fumes > 0.4:
		wish = wish.rotated(u, sin(Time.get_ticks_msec() * 0.0013) * 0.4 * (G.fumes - 0.4))
	var spd := WALK
	var vu := velocity.dot(u)
	var vp := velocity - u * vu
	if trapped > 0.0:
		trapped -= delta
		wish = Vector3.ZERO
		vp = Vector3.ZERO
		global_position = trapped_at + u * (global_position - trapped_at).dot(u)
	if huffing:
		spd *= 0.55
	var accel := 60.0 if is_on_floor() else 18.0
	vp = vp.move_toward(wish * spd, accel * delta)
	if not is_on_floor():
		vu -= GRAV * delta
	elif pressed_now("jump") and not blocked and trapped <= 0.0:
		vu = JUMP
	velocity = vp + u * vu
	up_direction = u
	transform.basis = face
	move_and_slide()

	flip_cd -= delta
	if is_on_floor():
		air_t = 0.0
		safe_t += delta
		if safe_t > 0.5:
			safe_t = 0.0
			safe_pos = global_position
			safe_tilt = tilt
		if flip_cd <= 0.0 and wish.length() > 0.3:
			_try_flip(wish)
	else:
		air_t += delta
		# walked off the edge of a wall: after a moment the house's own down takes you back
		if not u.is_equal_approx(Vector3.UP) and air_t > 0.12 and not _ground_below(u, 2.5):
			_turn_to(Vector3.UP, global_position + u * 0.875)
	if air_t > 4.0 or global_position.y < -25.0 or global_position.y > 60.0:
		take_damage(20.0)
		tilt = safe_tilt
		global_position = safe_pos + tilt.y * 0.5
		velocity = Vector3.ZERO
		air_t = 0.0
		G.main.hud.flash_msg("you fell into the void. it fell into you.")
	hint_t += delta
	if flips == 0 and hint_t > 3.0 and hint_t - delta <= 3.0:
		G.main.hud.flash_msg("walk into a wall and keep walking.")


## Walking into a wall you can stand on tips you over onto it.
func _try_flip(wish: Vector3) -> void:
	var u := tilt.y.normalized()
	for k in get_slide_collision_count():
		var c := get_slide_collision(k)
		var n := _axis(c.get_normal())
		if absf(n.dot(u)) > 0.5 or wish.normalized().dot(-n) < 0.6:
			continue
		var col := c.get_collider()
		if col == null or not col.has_meta("walk"):
			continue
		var center := global_position + u * 0.875
		var feet := center - n * (n.dot(center) - n.dot(c.get_position()) - 0.03)
		if _turn_to(n, center, feet):
			return


## Make nu your up. You end up standing at feet (or under center, if no feet are given), and the
## camera starts out exactly where it was and eases round. False if you wouldn't fit there.
func _turn_to(nu: Vector3, center: Vector3, feet = null) -> bool:
	var u := tilt.y.normalized()
	var axis := u.cross(nu)
	if axis.length() < 0.01:
		axis = (tilt * Basis(Vector3.UP, yaw)).x   # straight overhead: go over forwards
	var turn := Basis(axis.normalized(), u.angle_to(nu))
	var new_tilt := (turn * tilt).orthonormalized()
	var at: Vector3 = feet if feet != null else center - nu * 0.875
	if feet != null and not _fits_at(at, new_tilt):
		return false
	var old_head := head.global_transform
	tilt = new_tilt
	global_position = at
	velocity = turn * velocity
	transform.basis = tilt * Basis(Vector3.UP, yaw)
	up_direction = nu
	view_off = global_transform.affine_inverse() * old_head * _head_rest().affine_inverse()
	flip_cd = 0.35
	air_t = 0.0
	if feet != null:
		flips += 1
		if flips == 1:
			G.main.hud.flash_msg("the wall is the floor now.")
	G.play("swing", null, -16.0, 0.45)
	return true


func _head_rest() -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(pitch, 0.0, roll)), Vector3(0, 1.6, 0))


func _fits_at(feet: Vector3, b: Basis) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap_shape
	q.transform = Transform3D(b, feet + b.y * 0.875)
	q.collision_mask = collision_mask   # whatever the body itself collides with
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _ground_below(u: Vector3, dist: float) -> bool:
	var from := global_position + u * 0.875
	var q := PhysicsRayQueryParameters3D.create(from, from - u * (0.875 + dist), collision_mask)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


static func _axis(v: Vector3) -> Vector3:
	var a := v.abs()
	if a.x >= a.y and a.x >= a.z:
		return Vector3(signf(v.x), 0, 0)
	if a.y >= a.z:
		return Vector3(0, signf(v.y), 0)
	return Vector3(0, 0, signf(v.z))


## The can spraying, for as long as you hold it. main.gd calls this every frame, paused or dead too, so it
## always stops. Through the music's own bus, so it's muffled and slowed down with it.
func update_spray(on: bool, real_dt: float) -> void:
	if spray == null:
		var s: AudioStreamOggVorbis = null
		if ResourceLoader.exists(SPRAY_PATH):
			s = load(SPRAY_PATH)
		else:   # not imported yet
			s = AudioStreamOggVorbis.load_from_file(ProjectSettings.globalize_path(SPRAY_PATH))
		if s != null:
			s.loop = true
			s.loop_offset = SPRAY_LOOP
		spray = AudioStreamPlayer.new()
		spray.process_mode = Node.PROCESS_MODE_ALWAYS
		spray.stream = s
		spray.bus = "Music"
		add_child(spray)
	if on and not spray_on:
		spray.play()
	spray_on = on
	spray_k = 1.0 if on else move_toward(spray_k, 0.0, real_dt / 0.08)
	if not on and spray_k <= 0.0:
		if spray.playing:
			spray.stop()
		return
	spray.volume_db = SPRAY_DB + linear_to_db(spray_k)
	spray.pitch_scale = (1.0 - G.fumes * 0.15) * G.main.music.pitch_scale


func _update_huff(delta: float, blocked: bool) -> void:
	huffing = G.held("huff") and not blocked and can_charge > 0.0
	huff_held = huff_held + delta / maxf(Engine.time_scale, 0.01) if huffing else 0.0
	if huffing:
		# a full can is ~6.3 s of game time, about 14 s on the clock with bullet time, and enough to overdose
		var d := delta * HUFF_PACE
		can_charge = maxf(0.0, can_charge - 10.5 * d)
		G.fumes = minf(1.0, G.fumes + 0.15 * d)
		G.trip = minf(1.0, G.trip + 0.07 * d + 0.03 * delta)   # (the 0.03 is what wears off below) a few seconds of huffing is about a shroom; a couple of breathers between bursts gets you to a full trip
		hp = minf(max_hp, hp + 11.0 * d)
		huff_snd_t -= delta
		if huff_snd_t <= 0.0:
			G.play("huff", null, BREATH_DB, (randf_range(0.92, 1.05) - G.fumes * 0.15) * G.main.music.pitch_scale, "Music")
			huff_snd_t = 0.95
	else:
		huff_snd_t = 0.0
		G.fumes = maxf(0.0, G.fumes - 0.1 * delta)   # full bar clears in 10 s
	if pressed_now("huff") and can_charge <= 0.0 and not blocked:
		G.main.hud.flash_msg("the can's empty. find more paint.")
	G.trip = maxf(0.0, G.trip - 0.03 * delta)   # one shroom (0.35) lasts about 12 s, a full trip about 33 s
	if G.fumes >= 0.92:
		var pace := HUFF_PACE if huffing else 1.0
		blackout = minf(1.0, blackout + delta * 0.35 * pace)
		take_damage(9.0 * delta * pace, true)
	else:
		blackout = maxf(0.0, blackout - delta * 0.6)


## R: swing the cylinder out / snap it shut.
func toggle_cylinder() -> void:
	if not has_gun or bat_t >= 0.0:
		return
	cyl_open = not cyl_open
	fire_cd = 0.2
	if cyl_open:
		G.play("cyl_open", null, -3.0)
	else:
		_finish_load()
		G.play("cyl_close", null, -2.0)
		cyl_rot += TAU * 2.0   # flick it shut with a spin (whole turns keep the chambers lined up)
		G.main.shake(0.08)


## LMB with the cylinder open: thumb one round from your pocket into a chamber.
## The round visibly travels from your left hand into the next empty chamber.
func load_round() -> void:
	if load_cd > 0.0 or load_t >= 0.0:
		return
	load_cd = LOAD_TIME + 0.05
	if chamber >= 6:
		G.main.hud.flash_msg("cylinder's full. [R] to close it.")
		G.play("click", null, -10.0, 0.6)
		return
	if pocket <= 0:
		G.main.hud.flash_msg("no bullets in your pocket. go pick 'em up.")
		G.play("click", null, -10.0, 0.6)
		return
	pocket -= 1
	chamber += 1
	load_idx = chamber - 1
	load_t = 0.0
	load_from = loose.global_transform


func _finish_load() -> void:
	if load_t < 0.0:
		return
	load_t = -1.0
	cyl_rot -= TAU / 6.0   # index the next empty chamber round to the loading spot
	G.play("load", null, -4.0, randf_range(0.95, 1.1))


func _update_interact(blocked: bool) -> void:
	prompt = ""
	var lv = G.level
	var at_exit := false
	if lv != null:
		var d := Vector2(global_position.x - lv.exit_pos.x, global_position.z - lv.exit_pos.z).length()
		if esc:
			# the hatch is in the ceiling, so you have to be standing up there with it
			d = global_position.distance_to(lv.exit_pos) if tilt.y.dot(Vector3.DOWN) > 0.7 else 99.0
			if not exit_told and lv.area_of(global_position) == lv.plan.areas.size() - 1:
				exit_told = true
				G.main.hud.flash_msg("the way on is up on the ceiling.")
		if d < 2.6:
			at_exit = true
			prompt = "[E] go deeper"
	if blocked:
		return
	if pressed_now("interact") and at_exit:
		G.main.next_floor()


# ---------------------------------------------------------------- combat

func fire() -> void:
	if not has_gun or bat_t >= 0.0:
		return
	if cyl_open:
		load_round()
		return
	if fire_cd > 0.0:
		return
	if chamber <= 0:
		G.play("click")
		fire_cd = 0.3
		if pocket > 0:
			G.main.hud.flash_msg("empty. [R] open the cylinder and load up.")
		else:
			G.main.hud.flash_msg("empty. go get your bullets back.")
		return
	chamber -= 1
	fire_cd = 0.34
	shots += 1
	shot_pos = cam.global_position
	G.main.peace = false
	for e in G.main.enemies:
		e.hear(global_position)
	recoil = 1.0
	hammer_k = 1.0
	cyl_rot += TAU / 6.0
	var dir := -cam.global_transform.basis.z
	var b := Bullet.new()
	G.main.world.add_child(b)
	b.launch(cam.global_position + dir * 0.2, dir * 80.0, 100.0 * (1.0 + G.fumes), 1 if G.fumes > 0.5 else 0)
	G.play("shot", null, -2.0, randf_range(0.92, 1.05) - G.fumes * 0.15)
	G.main.shake(0.35)
	pitch = minf(1.5, pitch + 0.035)
	flash_t = 0.06


func swing() -> void:
	if bat_cd > 0.0 or bat_t >= 0.0:
		return
	bat_cd = 0.6
	bat_t = 0.0
	bat_hit_done = false
	G.play("swing", null, -2.0, randf_range(0.9, 1.1))


func _update_bat(delta: float) -> void:
	if bat_t < 0.0:
		return
	bat_t += delta
	if bat_t >= 0.12 and not bat_hit_done:
		bat_hit_done = true
		_bat_hit()
	if bat_t > 0.42:
		bat_t = -1.0


func _bat_hit() -> void:
	var fwd := -cam.global_transform.basis.z
	var origin := cam.global_position
	var hit_any := false
	var jaws := Vector3(trapped_at.x, global_position.y + 0.1, trapped_at.z)
	if trapped > 0.0 and (jaws - origin).normalized().dot(fwd) > 0.77:   # look down and hit it: one good whack and it lets go
		trapped = 0.0
		hit_any = true
		G.play("thunk", jaws, 4.0, 1.6)
		G.main.spawn_burst(jaws, Color(1.0, 0.8, 0.4), 8, 3.5)
	for e in G.main.enemies.duplicate():
		if not is_instance_valid(e):
			continue
		var to: Vector3 = e.global_position + Vector3(0, 0.0 if e.kind == Enemy.Kind.BAT else 0.6, 0) - origin
		if to.length() < 2.9 and to.normalized().dot(fwd) > 0.4:
			if e.kind == Enemy.Kind.SHROOM:
				# same rule as bullets: you have to be swinging at the stalk
				var q := PhysicsRayQueryParameters3D.create(origin, origin + fwd * 3.2, 4)
				var h := get_world_3d().direct_space_state.intersect_ray(q)
				if h.is_empty() or h["collider"] != e:
					continue
				e.hit_shape(h["shape"], 40.0 * (1.0 + G.fumes), fwd)
			else:
				e.take_damage(40.0 * (1.0 + G.fumes), fwd)
			hit_any = true
	for b in get_tree().get_nodes_in_group("boss_weak"):
		var tb: Vector3 = b.global_position - origin
		if tb.length() - b.radius < 2.2 and tb.normalized().dot(fwd) > 0.4:
			b.take_damage(40.0 * (1.0 + G.fumes), fwd)
			hit_any = true
			break
	for s in get_tree().get_nodes_in_group("spores"):
		if s.global_position.distance_to(origin) < 2.9:
			s.deflect(fwd)
			hit_any = true
	if hit_any:
		G.play("bonk")
		G.main.shake(0.2)


## Stepped in a bear trap: you're stuck there a while. You can still look and shoot.
func trap(t: Node3D) -> void:
	trapped = t.HOLD
	trapped_at = Vector3(t.global_position.x, global_position.y, t.global_position.z)


func take_damage(amount: float, silent := false) -> void:
	if dead or G.state != "play":
		return
	if not silent and (huffing or G.fumes > 0.05):   # you can't feel it. (silent is the overdose: that still costs the lot)
		amount *= NUMB
	hp -= amount
	if not silent:
		hurt_flash = 1.0
		G.play("hurt", null, -3.0, randf_range(0.9, 1.1))
		G.main.shake(0.3)
	if hp <= 0.0:
		hp = 0.0
		dead = true
		G.main.game_over()


func collect_bullet() -> void:
	pocket += 1
	G.play("pickup", null, -8.0, 1.4)


func collect(kind: String) -> void:
	match kind:
		"paint":
			can_charge = minf(100.0, can_charge + 50.0)
			G.play("shake", null, -6.0, randf_range(0.95, 1.05))
			G.main.hud.flash_msg("+ paint. smells like home.")
		"shroom":
			hp = minf(max_hp, hp + 25.0)
			G.trip = minf(1.0, G.trip + 0.35)
			G.fumes = minf(1.0, G.fumes + 0.08)
			G.play("gulp")
			G.main.hud.flash_msg("ate a floor mushroom. +25 hp. oh no.")
		"ammo":
			pocket += 1
			G.play("pickup")
			G.main.hud.flash_msg("a single heavy bullet. someone dropped it a long time ago.")


# ---------------------------------------------------------------- view

func _process(delta: float) -> void:
	var tt := Time.get_ticks_msec() * 0.001
	var f := G.fumes
	var tr := G.trip
	roll = sin(tt * 0.9) * 0.08 * f + sin(tt * 0.37) * 0.12 * tr
	if esc:
		transform.basis = tilt * Basis(Vector3.UP, yaw)
		view_off = view_off.interpolate_with(Transform3D.IDENTITY, minf(1.0, delta * 9.0))
		head.transform = view_off * _head_rest()
	else:
		rotation.y = yaw
		head.rotation.x = pitch
		head.rotation.z = roll
	var fov_t := 82.0 + sin(tt * 1.3) * 6.0 * f + tr * 8.0 * sin(tt * 0.5) - (6.0 if huffing else 0.0)
	cam.fov = lerpf(cam.fov, fov_t, minf(1.0, delta * 6.0))
	_animate_viewmodel(delta)


func _animate_viewmodel(delta: float) -> void:
	var spd := Vector2(velocity.x, velocity.z).length() if not esc else (velocity - tilt.y * velocity.dot(tilt.y)).length()
	if is_on_floor():
		bob_t += delta * spd * 1.6
	var amt := clampf(spd / 6.0, 0.0, 1.5)
	var bob := Vector3(sin(bob_t) * 0.012, -absf(cos(bob_t)) * 0.014, 0) * amt
	mouse_delta = mouse_delta.lerp(Vector2.ZERO, minf(1.0, delta * 10.0))
	var sway := Vector3(-mouse_delta.x * 0.0003, mouse_delta.y * 0.0003, 0).clamp(Vector3(-0.05, -0.05, 0), Vector3(0.05, 0.05, 0))
	recoil = maxf(0.0, recoil - delta * 6.0)

	gun.visible = has_gun
	open_k = lerpf(open_k, 1.0 if cyl_open else 0.0, minf(1.0, delta * 14.0))
	var gt := Vector3(0.2, -0.19, -0.36) + bob + sway
	var grot := Vector3(recoil * 0.45, 0, 0)
	# cylinder open: bring the gun across your chest, muzzle down, rolled so you look into the chambers
	gt += Vector3(-0.11, 0.08, 0.07) * open_k
	grot += Vector3(-0.62, 0.1, -0.5) * open_k
	if huffing:
		gt += Vector3(0.1, -0.16, 0.08)
	if bat_t >= 0.0:
		gt += Vector3(0.05, -0.3, 0.1)
	gun.position = gun.position.lerp(gt, minf(1.0, delta * 14.0)) + Vector3(0, 0, recoil * 0.02)
	gun.rotation = gun.rotation.lerp(grot, minf(1.0, delta * 16.0))
	# the crane swings out to the left; snaps back faster than it opens
	var crane_t := 1.75 if cyl_open else 0.0
	crane.rotation.z = lerpf(crane.rotation.z, crane_t, minf(1.0, delta * (16.0 if cyl_open else 28.0)))
	cyl_vis = lerpf(cyl_vis, cyl_rot, minf(1.0, delta * (9.0 if cyl_open else 14.0)))
	drum.rotation.z = cyl_vis
	hammer_k = maxf(0.0, hammer_k - delta * 9.0)
	# double action: hammer rides back as the trigger comes up again, falls on the shot
	hammer.rotation.x = 0.75 * (1.0 - hammer_k) * clampf(1.0 - fire_cd * 3.0, 0.0, 1.0) * (1.0 - open_k) if chamber > 0 else 0.0
	var wrist: Vector3 = vm.to_local(gun.to_global(Vector3(0.008, -0.1, 0.085)))
	rarm.position = wrist
	rarm.basis = Basis.looking_at(-Vector3(0.3, -0.9, 0.12), Vector3.FORWARD)
	if load_t < 0.0:
		vis_loaded = chamber
	for i in drum_rounds.size():
		drum_rounds[i].visible = i < vis_loaded
	_animate_load(delta)

	var flash_on := flash_t > 0.0
	flash_light.position = Vector3(0, 0.032, -0.3)
	flash_light.light_energy = 6.0 if flash_on else 0.0
	flash_mesh.visible = flash_on
	if flash_on:
		flash_mesh.scale = Vector3.ONE * randf_range(0.7, 1.4)

	var ct := Vector3(-0.28, -0.27, -0.42) + bob * 0.8 + sway
	var crot := Vector3(0.1, 0.3, 0.15)
	# the can hand drops out of the way while the other hand is busy loading
	ct += Vector3(-0.08, -0.32, 0.12) * open_k
	if huffing:
		ct = Vector3(-0.04, -0.1, -0.2) + Vector3(sin(Time.get_ticks_msec() * 0.01) * 0.005, 0, 0)
		crot = Vector3(0.9, 0.2, 0.3)
	can_node.position = can_node.position.lerp(ct, minf(1.0, delta * 10.0))
	can_node.rotation = can_node.rotation.lerp(crot, minf(1.0, delta * 10.0))
	can_band.emission = Color.from_hsv(fmod(Time.get_ticks_msec() * 0.0002 * (1.0 + G.fumes * 4.0), 1.0), 0.9, 1.0)
	can_band.emission_energy_multiplier = G.fumes * 2.0

	bat.visible = bat_t >= 0.0
	if bat_t >= 0.0:
		var p := clampf(bat_t / 0.28, 0.0, 1.0)
		p = 1.0 - pow(1.0 - p, 3.0)
		bat.rotation = Vector3(lerpf(-0.4, -1.3, p), lerpf(0.4, -0.3, p), lerpf(-1.0, 1.5, p))
		bat.position = Vector3(lerpf(0.35, 0.0, p), -0.4, -0.3)


## Left hand: comes up from below while the cylinder is open, pinching a round from your pocket.
## On LMB the round travels from the fingers to the next empty chamber and gets thumbed home.
func _animate_load(delta: float) -> void:
	lhand_k = lerpf(lhand_k, 1.0 if (cyl_open and has_gun) else 0.0, minf(1.0, delta * 12.0))
	lhand.visible = lhand_k > 0.02
	if not lhand.visible:
		loose.visible = false
		if load_t >= 0.0:
			_finish_load()
		return
	var db := drum.global_basis.orthonormalized()
	var axis := db.z   # out the back of the cylinder
	var nxt: int = mini(chamber, 5)
	var mark: Vector3 = (chamber_marks[nxt] as Node3D).global_position
	var cb := cam.global_basis
	var ready_pos := mark + axis * 0.05 - cb.y * 0.045 - cb.x * 0.04
	var hidden := ready_pos - cb.y * 0.3 + cb.z * 0.08
	var hold := Transform3D(db * Basis(Vector3.RIGHT, 0.7), hidden.lerp(ready_pos, lhand_k))
	if load_t < 0.0:
		loose.global_transform = hold
		loose.visible = pocket > 0 and chamber < 6
	else:
		load_t += delta
		var k := clampf(load_t / LOAD_TIME, 0.0, 1.0)
		var mk: Vector3 = (chamber_marks[load_idx] as Node3D).global_position
		if k < 0.6:
			var s := smoothstep(0.0, 1.0, k / 0.6)
			loose.global_transform = Transform3D(load_from.basis.orthonormalized().slerp(db, s), load_from.origin.lerp(mk + axis * 0.045, s))
		else:
			var s := (k - 0.6) / 0.4
			loose.global_transform = Transform3D(db, mk + axis * lerpf(0.045, 0.0, s * s))
		loose.visible = true
		if k >= 1.0:
			_finish_load()
			vis_loaded = chamber
			loose.global_transform = hold
			loose.visible = pocket > 0 and chamber < 6
	# the hand follows the round: fingertips pinched on the rim
	lhand.global_position = loose.global_transform * Vector3(0, 0, 0.006)


func _vpart(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = VM_LAYER
	parent.add_child(mi)
	return mi


func _boxm(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _cylm(rt: float, rb: float, h: float, segs := 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = segs
	return c


func _smat(col: Color, metal := 0.0, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	m.rim_enabled = true
	m.rim = 0.4
	return m


func _build_viewmodel() -> void:
	vm = Node3D.new()
	cam.add_child(vm)
	var metal := _smat(Color(0.17, 0.17, 0.19), 0.85, 0.35)
	var dark := _smat(Color(0.09, 0.09, 0.1), 0.9, 0.3)
	var wood := _smat(Color(0.36, 0.2, 0.1), 0.0, 0.7)
	var brass := G.emat(Color(0.95, 0.7, 0.3), 0.5)
	var skin := _smat(Color(0.8, 0.6, 0.48), 0.0, 0.8)
	var shirt := _smat(Color(0.55, 0.47, 0.36), 0.0, 0.95)

	_build_revolver(metal, dark, wood, brass, skin, shirt)

	# spray can + rag in the left hand
	can_node = Node3D.new()
	can_node.position = Vector3(-0.28, -0.27, -0.42)
	vm.add_child(can_node)
	_vpart(can_node, _cylm(0.045, 0.045, 0.17), _smat(Color(0.75, 0.75, 0.78), 0.8, 0.3), Vector3.ZERO)
	can_band = G.emat(Color(1.0, 0.2, 0.8), 0.0)
	can_band.albedo_color = Color(0.75, 0.15, 0.4)
	_vpart(can_node, _cylm(0.046, 0.046, 0.06), can_band, Vector3(0, 0.0, 0))
	_vpart(can_node, _cylm(0.03, 0.045, 0.03), _smat(Color(0.7, 0.7, 0.72), 0.8, 0.3), Vector3(0, 0.1, 0))
	_vpart(can_node, _cylm(0.01, 0.01, 0.02), _smat(Color(0.1, 0.1, 0.1)), Vector3(0, 0.12, 0))
	var rag := _vpart(can_node, _boxm(Vector3(0.1, 0.13, 0.03)), _smat(Color(0.5, 0.5, 0.48), 0.0, 1.0), Vector3(0.0, 0.07, -0.05), Vector3(0.3, 0.2, 0.1))
	rag.scale = Vector3(1.0, 1.0, 1.0)
	_vpart(can_node, _boxm(Vector3(0.09, 0.08, 0.1)), skin, Vector3(0.0, -0.06, 0.02))
	_vpart(can_node, _boxm(Vector3(0.1, 0.1, 0.28)), shirt, Vector3(0.0, -0.1, 0.2), Vector3(-0.3, 0, 0))

	# nail bat
	bat = Node3D.new()
	bat.position = Vector3(0.35, -0.4, -0.3)
	vm.add_child(bat)
	_vpart(bat, _cylm(0.04, 0.022, 0.85), wood, Vector3(0, 0.42, 0))
	var nail := _smat(Color(0.6, 0.6, 0.62), 0.9, 0.3)
	for i in 7:
		var a := i * 2.4
		_vpart(bat, _cylm(0.004, 0.004, 0.12, 4), nail, Vector3(cos(a) * 0.04, 0.6 + i * 0.03, sin(a) * 0.04), Vector3(0, -a, PI * 0.5))
	_vpart(bat, _boxm(Vector3(0.08, 0.09, 0.09)), skin, Vector3(0, 0.03, 0))
	bat.visible = false


## A six-shot revolver with a swing-out cylinder. Gun space: muzzle toward -Z, sights up +Y.
## The cylinder sits on a crane that hinges at the lower left of the frame and swings out left.
func _build_revolver(_metal: Material, dark: Material, wood: Material, _brass: Material, skin: Material, shirt: Material) -> void:
	var steel := _smat(Color(0.3, 0.31, 0.36), 0.85, 0.3)
	var bright := _smat(Color(0.55, 0.56, 0.6), 0.95, 0.2)
	var hole := _smat(Color(0.0, 0.0, 0.0), 0.0, 1.0)
	hole.rim_enabled = false
	var case_brass := _smat(Color(0.86, 0.62, 0.25), 0.9, 0.25)
	case_brass.emission_enabled = true
	case_brass.emission = Color(0.9, 0.6, 0.2)
	case_brass.emission_energy_multiplier = 0.25
	var primer := _smat(Color(0.75, 0.72, 0.68), 0.9, 0.3)
	var lead := _smat(Color(0.42, 0.42, 0.46), 0.6, 0.5)
	var X := Vector3(PI * 0.5, 0, 0)   # turns a Y cylinder to lie along Z

	gun = Node3D.new()
	gun.position = Vector3(0.2, -0.19, -0.36)
	vm.add_child(gun)
	# frame: top strap, bottom, recoil shield, front
	_vpart(gun, _boxm(Vector3(0.036, 0.012, 0.078)), steel, Vector3(0, 0.049, -0.045))
	_vpart(gun, _boxm(Vector3(0.05, 0.018, 0.078)), steel, Vector3(0, -0.027, -0.045))
	_vpart(gun, _boxm(Vector3(0.066, 0.078, 0.022)), steel, Vector3(0, 0.012, 0.0))
	_vpart(gun, _boxm(Vector3(0.04, 0.07, 0.016)), steel, Vector3(0, 0.02, -0.09))
	_vpart(gun, _boxm(Vector3(0.006, 0.006, 0.022)), dark, Vector3(0, 0.058, 0.0))   # rear sight
	# barrel, underlug, vent rib, front sight
	_vpart(gun, _cylm(0.0125, 0.0125, 0.18, 14), steel, Vector3(0, 0.032, -0.188), X)
	_vpart(gun, _cylm(0.006, 0.006, 0.004, 10), hole, Vector3(0, 0.032, -0.2785), X)
	_vpart(gun, _boxm(Vector3(0.019, 0.026, 0.17)), steel, Vector3(0, 0.014, -0.183))
	_vpart(gun, _boxm(Vector3(0.01, 0.007, 0.18)), dark, Vector3(0, 0.047, -0.188))
	_vpart(gun, _boxm(Vector3(0.005, 0.016, 0.014)), dark, Vector3(0, 0.056, -0.27))
	# hammer on its pivot
	hammer = Node3D.new()
	hammer.position = Vector3(0, 0.038, 0.016)
	gun.add_child(hammer)
	_vpart(hammer, _boxm(Vector3(0.009, 0.028, 0.012)), dark, Vector3(0, 0.01, 0.0))
	_vpart(hammer, _boxm(Vector3(0.012, 0.008, 0.022)), dark, Vector3(0, 0.022, 0.012), Vector3(0.3, 0, 0))
	# trigger guard + trigger
	var tg := TorusMesh.new()
	tg.inner_radius = 0.017
	tg.outer_radius = 0.022
	tg.rings = 12
	tg.ring_segments = 6
	_vpart(gun, tg, steel, Vector3(0, -0.044, -0.028), Vector3(0, 0, PI * 0.5)).scale = Vector3(1.0, 0.35, 1.1)
	_vpart(gun, _boxm(Vector3(0.006, 0.03, 0.007)), bright, Vector3(0, -0.044, -0.026), Vector3(0.35, 0, 0))
	# grip: wood panels on a steel frame
	_vpart(gun, _boxm(Vector3(0.024, 0.11, 0.04)), steel, Vector3(0, -0.07, 0.034), Vector3(-0.35, 0, 0))
	for sx in [-1.0, 1.0]:
		_vpart(gun, _boxm(Vector3(0.008, 0.1, 0.042)), wood, Vector3(sx * 0.015, -0.072, 0.036), Vector3(-0.35, 0, 0))

	# crane + cylinder
	crane = Node3D.new()
	crane.position = Vector3(-0.012, -0.02, -0.045)
	gun.add_child(crane)
	_vpart(crane, _boxm(Vector3(0.008, 0.03, 0.008)), steel, Vector3(0.006, 0.016, -0.04))
	drum = Node3D.new()
	drum.position = Vector3(0.012, 0.032, 0)
	crane.add_child(drum)
	_vpart(drum, _cylm(0.03, 0.03, 0.066, 18), steel, Vector3.ZERO, X)
	_vpart(drum, _cylm(0.012, 0.012, 0.004, 6), bright, Vector3(0, 0, 0.034), X)   # ratchet star
	_vpart(drum, _cylm(0.0035, 0.0035, 0.075, 8), bright, Vector3(0, 0, -0.07), X)  # ejector rod
	_vpart(drum, _cylm(0.006, 0.006, 0.01, 10), bright, Vector3(0, 0, -0.108), X)
	for i in 6:
		var a := i * TAU / 6.0
		var c := Vector3(cos(a), sin(a), 0.0) * 0.018
		# flutes between chambers
		var fa := a + TAU / 12.0
		_vpart(drum, _boxm(Vector3(0.006, 0.004, 0.05)), dark, Vector3(cos(fa), sin(fa), 0.0) * 0.029, Vector3(0, 0, fa + PI * 0.5))
		# chamber mouths, front and back
		_vpart(drum, _cylm(0.0085, 0.0085, 0.002, 10), hole, c + Vector3(0, 0, 0.0335), X)
		_vpart(drum, _cylm(0.0085, 0.0085, 0.002, 10), hole, c + Vector3(0, 0, -0.0335), X)
		var mark := Node3D.new()
		mark.position = c + Vector3(0, 0, 0.033)
		drum.add_child(mark)
		chamber_marks.append(mark)
		# a seated round: just the case head and primer showing
		var rd := Node3D.new()
		rd.position = c + Vector3(0, 0, 0.0345)
		drum.add_child(rd)
		_vpart(rd, _cylm(0.0098, 0.0098, 0.003, 12), case_brass, Vector3.ZERO, X)
		_vpart(rd, _cylm(0.0032, 0.0032, 0.0012, 8), primer, Vector3(0, 0, 0.0016), X)
		_vpart(rd, _cylm(0.0085, 0.0085, 0.004, 10), lead, Vector3(0, 0, -0.0685), X)  # nose at the front
		drum_rounds.append(rd)

	# a soft key light that only lights your hands and the gun, so it reads in a dark basement
	var key := OmniLight3D.new()
	key.light_cull_mask = VM_LAYER
	key.light_color = Color(1.0, 0.9, 0.8)
	key.light_energy = 0.6
	key.omni_range = 1.2
	key.position = Vector3(-0.15, 0.25, 0.05)
	vm.add_child(key)

	# right hand wrapped round the grip, sleeve behind it
	_vpart(gun, _boxm(Vector3(0.052, 0.075, 0.062)), skin, Vector3(0.006, -0.075, 0.05), Vector3(-0.35, 0, 0))
	for j in 3:
		_vpart(gun, _boxm(Vector3(0.05, 0.017, 0.022)), skin, Vector3(0.004, -0.064 - j * 0.021, 0.006 + j * 0.007), Vector3(-0.35, 0, 0))
	_vpart(gun, _boxm(Vector3(0.012, 0.014, 0.034)), skin, Vector3(0.006, -0.034, -0.02), Vector3(0.2, 0, 0))   # trigger finger
	_vpart(gun, _boxm(Vector3(0.016, 0.016, 0.05)), skin, Vector3(0.022, -0.012, 0.0), Vector3(0.1, 0.1, 0))    # thumb
	# forearm lives in view space and always trails off the bottom-right corner,
	# so tipping the gun over to load doesn't swing a sleeve across your face
	rarm = Node3D.new()
	vm.add_child(rarm)
	_vpart(rarm, _boxm(Vector3(0.085, 0.085, 0.42)), shirt, Vector3(0, 0, 0.21))
	_vpart(rarm, _boxm(Vector3(0.06, 0.055, 0.06)), skin, Vector3(0, 0, 0.0))

	flash_light = OmniLight3D.new()
	flash_light.omni_range = 6.0
	flash_light.light_color = Color(1.0, 0.7, 0.35)
	flash_light.light_energy = 0.0
	gun.add_child(flash_light)
	var fm := SphereMesh.new()
	fm.radius = 0.05
	fm.height = 0.1
	flash_mesh = _vpart(gun, fm, G.emat(Color(1.0, 0.75, 0.3), 12.0), Vector3(0, 0.032, -0.32))
	flash_mesh.visible = false

	# left (loading) hand. origin = the pinch between thumb and index.
	lhand = Node3D.new()
	lhand.rotation = Vector3(0.25, 0.3, -0.45)
	lhand.scale = Vector3.ONE * 0.8
	vm.add_child(lhand)
	_vpart(lhand, _boxm(Vector3(0.07, 0.075, 0.026)), skin, Vector3(0.012, -0.07, 0.018))
	_vpart(lhand, _boxm(Vector3(0.015, 0.05, 0.016)), skin, Vector3(0.012, -0.022, 0.004), Vector3(0, 0, -0.15))   # index
	_vpart(lhand, _boxm(Vector3(0.017, 0.048, 0.018)), skin, Vector3(-0.012, -0.03, 0.012), Vector3(0.2, 0, 0.6))  # thumb
	_vpart(lhand, _boxm(Vector3(0.05, 0.022, 0.028)), skin, Vector3(0.028, -0.04, 0.02), Vector3(0, 0, -0.2))     # curled fingers
	_vpart(lhand, _boxm(Vector3(0.09, 0.2, 0.08)), shirt, Vector3(0.012, -0.2, 0.04))
	lhand.visible = false
	# the loose round: origin at the case head, bullet pointing -Z
	loose = Node3D.new()
	vm.add_child(loose)
	_vpart(loose, _cylm(0.0098, 0.0098, 0.003, 12), case_brass, Vector3(0, 0, -0.0015), X)
	_vpart(loose, _cylm(0.0088, 0.0088, 0.03, 12), case_brass, Vector3(0, 0, -0.018), X)
	_vpart(loose, _cylm(0.0032, 0.0032, 0.0012, 8), primer, Vector3(0, 0, 0.0004), X)
	_vpart(loose, _cylm(0.004, 0.0086, 0.014, 12), lead, Vector3(0, 0, -0.04), X)
	loose.visible = false
