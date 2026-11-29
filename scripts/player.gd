extends CharacterBody3D
class_name Player
## Charlie. Revolver, nail bat, a can of paint, and a rag.

const WALK := 6.5
const SPRINT := 9.5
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
var huff_snd_t := 0.0
var hurt_flash := 0.0
var blackout := 0.0
var bob_t := 0.0
var recoil := 0.0
var cyl_rot := 0.0
var cyl_vis := 0.0
var flash_t := 0.0
var mouse_delta := Vector2.ZERO
var safe_pos := Vector3.ZERO
var safe_t := 0.0
var sens := 0.0022
var prompt := ""


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.3
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)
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


# ---------------------------------------------------------------- input / update

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and G.state == "play":
		var rel: Vector2 = event.relative
		yaw -= rel.x * sens
		pitch = clampf(pitch - rel.y * sens, -1.5, 1.5)
		mouse_delta += rel


func _physics_process(delta: float) -> void:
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

	# movement
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish := Basis(Vector3.UP, yaw) * Vector3(input.x, 0, input.y)
	if G.fumes > 0.4:
		wish = wish.rotated(Vector3.UP, sin(Time.get_ticks_msec() * 0.0013) * 0.4 * (G.fumes - 0.4))
	var spd := SPRINT if Input.is_action_pressed("sprint") else WALK
	if huffing:
		spd *= 0.55
	var accel := 60.0 if is_on_floor() else 18.0
	velocity.x = move_toward(velocity.x, wish.x * spd, accel * delta)
	velocity.z = move_toward(velocity.z, wish.z * spd, accel * delta)
	if not is_on_floor():
		velocity.y -= GRAV * delta
	elif Input.is_action_just_pressed("jump") and not blocked:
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

	_update_huff(delta, blocked)
	_update_bat(delta)

	if not blocked:
		if Input.is_action_just_pressed("fire"):
			fire()
		if Input.is_action_just_pressed("melee"):
			swing()
		if Input.is_action_just_pressed("reload"):
			toggle_cylinder()
	_update_interact(blocked)


func _update_huff(delta: float, blocked: bool) -> void:
	huffing = Input.is_action_pressed("huff") and not blocked and can_charge > 0.0
	if huffing:
		can_charge = maxf(0.0, can_charge - 18.0 * delta)
		G.fumes = minf(1.0, G.fumes + 0.26 * delta)
		hp = minf(max_hp, hp + 11.0 * delta)
		huff_snd_t -= delta
		if huff_snd_t <= 0.0:
			G.play("huff", null, -3.0, randf_range(0.9, 1.1) - G.fumes * 0.2)
			huff_snd_t = 0.95
	else:
		huff_snd_t = 0.0
		G.fumes = maxf(0.0, G.fumes - 0.055 * delta)
	if Input.is_action_just_pressed("huff") and can_charge <= 0.0 and not blocked:
		G.main.hud.flash_msg("the can's empty. find more paint.")
	G.trip = maxf(0.0, G.trip - 0.018 * delta)
	if G.fumes >= 0.92:
		blackout = minf(1.0, blackout + delta * 0.35)
		take_damage(9.0 * delta, true)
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
		G.play("cyl_close", null, -2.0)
		cyl_rot += TAU * 1.5   # give it a spin
		G.main.shake(0.08)


## LMB with the cylinder open: thumb one round from your pocket into a chamber.
func load_round() -> void:
	if load_cd > 0.0:
		return
	load_cd = 0.16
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
	cyl_rot += TAU / 6.0
	G.play("load", null, -4.0, randf_range(0.95, 1.1))


func _update_interact(blocked: bool) -> void:
	prompt = ""
	var lv = G.level
	var at_exit := false
	if lv != null:
		var d := Vector2(global_position.x - lv.exit_pos.x, global_position.z - lv.exit_pos.z).length()
		if d < 2.6:
			at_exit = true
			prompt = "[E] go deeper"
	if blocked:
		return
	if Input.is_action_just_pressed("interact") and at_exit:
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
	G.main.peace = false   # everything heard that
	recoil = 1.0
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
	for e in G.main.enemies.duplicate():
		if not is_instance_valid(e):
			continue
		var to: Vector3 = e.global_position + Vector3(0, 0.6, 0) - origin
		if to.length() < 2.9 and to.normalized().dot(fwd) > 0.4:
			e.take_damage(40.0 * (1.0 + G.fumes), fwd)
			hit_any = true
	for s in get_tree().get_nodes_in_group("spores"):
		if s.global_position.distance_to(origin) < 2.9:
			s.deflect(fwd)
			hit_any = true
	if hit_any:
		G.play("bonk")
		G.main.shake(0.2)


func take_damage(amount: float, silent := false) -> void:
	if dead or G.state != "play":
		return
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
			G.play("spray")
			G.main.hud.flash_msg("+ paint. smells like home.")
		"shroom":
			hp = minf(max_hp, hp + 25.0)
			G.trip = minf(1.0, G.trip + 0.35)
			G.fumes = minf(1.0, G.fumes + 0.08)
			G.play("gulp")
			G.main.hud.flash_msg("ate a floor mushroom. +25 hp. oh no.")
		"ammo":
			pocket += 2
			G.play("pickup")
			G.main.hud.flash_msg("+2 heavy bullets")


# ---------------------------------------------------------------- view

func _process(delta: float) -> void:
	rotation.y = yaw
	head.rotation.x = pitch
	var tt := Time.get_ticks_msec() * 0.001
	var f := G.fumes
	var tr := G.trip
	head.rotation.z = sin(tt * 0.9) * 0.08 * f + sin(tt * 0.37) * 0.12 * tr
	var fov_t := 82.0 + sin(tt * 1.3) * 6.0 * f + tr * 8.0 * sin(tt * 0.5) - (6.0 if huffing else 0.0)
	cam.fov = lerpf(cam.fov, fov_t, minf(1.0, delta * 6.0))
	_animate_viewmodel(delta)


func _animate_viewmodel(delta: float) -> void:
	var spd := Vector2(velocity.x, velocity.z).length()
	if is_on_floor():
		bob_t += delta * spd * 1.6
	var amt := clampf(spd / 6.0, 0.0, 1.5)
	var bob := Vector3(sin(bob_t) * 0.012, -absf(cos(bob_t)) * 0.014, 0) * amt
	mouse_delta = mouse_delta.lerp(Vector2.ZERO, minf(1.0, delta * 10.0))
	var sway := Vector3(-mouse_delta.x * 0.0003, mouse_delta.y * 0.0003, 0).clamp(Vector3(-0.05, -0.05, 0), Vector3(0.05, 0.05, 0))
	recoil = maxf(0.0, recoil - delta * 6.0)

	gun.visible = has_gun
	open_k = lerpf(open_k, 1.0 if cyl_open else 0.0, minf(1.0, delta * 14.0))
	var gt := Vector3(0.22, -0.2, -0.38) + bob + sway
	var grot := Vector3(recoil * 0.45, 0, 0)
	# cylinder open: bring the gun in, roll it over so you can see into the chambers
	gt += Vector3(-0.14, 0.03, 0.08) * open_k
	grot += Vector3(0.55, 0.35, 1.25) * open_k
	drum.position = Vector3(-0.065 * open_k, 0.005 - 0.015 * open_k, -0.05)
	if huffing:
		gt += Vector3(0.1, -0.16, 0.08)
	if bat_t >= 0.0:
		gt += Vector3(0.05, -0.3, 0.1)
	gun.position = gun.position.lerp(gt, minf(1.0, delta * 14.0)) + Vector3(0, 0, recoil * 0.02)
	gun.rotation = gun.rotation.lerp(grot, minf(1.0, delta * 16.0))
	cyl_vis = lerpf(cyl_vis, cyl_rot, minf(1.0, delta * 14.0))
	drum.rotation.z = cyl_vis
	for i in drum_rounds.size():
		drum_rounds[i].visible = i < chamber

	var flash_on := flash_t > 0.0
	flash_light.light_energy = 6.0 if flash_on else 0.0
	flash_mesh.visible = flash_on
	if flash_on:
		flash_mesh.scale = Vector3.ONE * randf_range(0.7, 1.4)

	var ct := Vector3(-0.28, -0.27, -0.42) + bob * 0.8 + sway
	var crot := Vector3(0.1, 0.3, 0.15)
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


func _vpart(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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

	# revolver
	gun = Node3D.new()
	gun.position = Vector3(0.22, -0.2, -0.38)
	vm.add_child(gun)
	_vpart(gun, _boxm(Vector3(0.045, 0.075, 0.2)), metal, Vector3(0, 0, -0.02))
	_vpart(gun, _cylm(0.016, 0.016, 0.24), metal, Vector3(0, 0.02, -0.22), Vector3(PI * 0.5, 0, 0))
	_vpart(gun, _boxm(Vector3(0.018, 0.016, 0.24)), dark, Vector3(0, 0.04, -0.22))
	_vpart(gun, _boxm(Vector3(0.008, 0.02, 0.01)), dark, Vector3(0, 0.055, -0.33))
	_vpart(gun, _boxm(Vector3(0.012, 0.03, 0.02)), dark, Vector3(0, 0.05, 0.07))
	_vpart(gun, _boxm(Vector3(0.04, 0.12, 0.055)), wood, Vector3(0, -0.08, 0.075), Vector3(-0.35, 0, 0))
	_vpart(gun, _boxm(Vector3(0.008, 0.035, 0.01)), dark, Vector3(0, -0.05, -0.01))
	drum = Node3D.new()
	drum.position = Vector3(0, 0.005, -0.05)
	gun.add_child(drum)
	_vpart(drum, _cylm(0.042, 0.042, 0.075, 12), dark, Vector3.ZERO, Vector3(PI * 0.5, 0, 0))
	for i in 6:
		var a := i * TAU / 6.0
		drum_rounds.append(_vpart(drum, _cylm(0.01, 0.01, 0.078, 6), brass, Vector3(cos(a) * 0.026, sin(a) * 0.026, 0.001), Vector3(PI * 0.5, 0, 0)))
	_vpart(gun, _boxm(Vector3(0.085, 0.085, 0.11)), skin, Vector3(0.01, -0.09, 0.09), Vector3(-0.3, 0, 0))
	_vpart(gun, _boxm(Vector3(0.11, 0.11, 0.3)), shirt, Vector3(0.03, -0.14, 0.27), Vector3(-0.2, 0, 0))
	flash_light = OmniLight3D.new()
	flash_light.position = Vector3(0, 0.02, -0.38)
	flash_light.omni_range = 6.0
	flash_light.light_color = Color(1.0, 0.7, 0.35)
	flash_light.light_energy = 0.0
	gun.add_child(flash_light)
	var fm := SphereMesh.new()
	fm.radius = 0.05
	fm.height = 0.1
	flash_mesh = _vpart(gun, fm, G.emat(Color(1.0, 0.75, 0.3), 12.0), Vector3(0, 0.02, -0.37))
	flash_mesh.visible = false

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
