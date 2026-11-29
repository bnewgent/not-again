extends Node3D
class_name NPC
## The synthwave rat (the one unreal thing in a real basement), and the ghost of your homie
## (who's only there when you're high).

const GHOST := preload("res://shaders/ghost.gdshader")
const BEAT := 60.0 / 92.0   # the music's tempo; the rat nods to it

var kind := "rat"
var gift := "gun"          # what the rat brings you: "gun" or "can"
var on_done: Callable
var t := 0.0
var model: Node3D
var state := "approach"    # approach -> give -> idle
var give_t := 0.0
var held: Node3D
var walk_t := 0.0
var walk_k := 0.0

# rat rig
var torso: Node3D
var head: Node3D
var leg_l: Node3D
var leg_r: Node3D
var arm_r: Node3D
var elbow_r: Node3D
var arm_l: Node3D
var ears: Array = []
var whiskers: Array = []
var tail: Array = []
var speakers: Array = []
var point_t := -1.0

# ghost rig
var ghost_mat: ShaderMaterial
var puff_mat: ShaderMaterial
var g_torso: Node3D
var g_head: Node3D
var g_arm_l: Node3D
var g_elbow_l: Node3D
var puff: CPUParticles3D
var huff_t := 0.0
var puffed := false
var quip_cd := 4.0
var last_quip := -1

const GHOST_QUIPS := [
	"pass the can.",
	"dude. the walls are breathing.",
	"i'm not dead, i'm just low poly now.",
	"the movie's about us charlie.",
	"remember when this was just a basement.",
	"charlie. charlie. you're doing it again.",
	"that rat's been here longer than me.",
	"don't look at the light, it's just a bulb. it's just a bulb.",
]


func _ready() -> void:
	t = randf() * 10.0
	model = Node3D.new()
	add_child(model)
	if kind == "rat":
		_build_rat()
	else:
		_build_ghost()
	G.main.npcs.append(self)


func _process(delta: float) -> void:
	t += delta
	if kind == "rat":
		_rat(delta)
	else:
		_ghost(delta)


func _face(target: Vector3, delta: float, rate := 5.0) -> void:
	var d := target - global_position
	model.rotation.y = lerp_angle(model.rotation.y, atan2(-d.x, -d.z), minf(1.0, delta * rate))


# ---------------------------------------------------------------- the rat

func _rat(delta: float) -> void:
	var p = G.player
	if p == null:
		return
	_face(p.global_position, delta)
	var walking := false
	match state:
		"approach":
			if G.state == "play":
				var d: Vector3 = p.global_position - global_position
				d.y = 0.0
				if d.length() > 1.6:
					global_position += d.normalized() * 2.66 * delta   # 2.8 - 5%
					walking = true
				else:
					state = "give"
					give_t = 0.0
		"give":
			give_t += delta
			if give_t > 0.45 and held.visible:
				held.visible = false
				G.play("squeak", global_position, -4.0, 0.8)
				if on_done.is_valid():
					on_done.call()
			if give_t > 1.1:
				state = "idle"
				point_t = 2.0
		_:
			# every so often: finger guns at you
			point_t -= delta
			if point_t < -1.4:
				point_t = randf_range(4.0, 8.0)

	walk_k = lerpf(walk_k, 1.0 if walking else 0.0, minf(1.0, delta * 8.0))
	walk_t += delta * 9.0 * walk_k
	var beat_ph := fmod(t, BEAT) / BEAT
	var nod := pow(1.0 - beat_ph, 3.0)   # sharp hit on the beat, eases off
	var sw := sin(walk_t)

	# legs + hips
	leg_l.rotation.x = sw * 0.7 * walk_k
	leg_r.rotation.x = -sw * 0.7 * walk_k
	torso.position.y = 0.55 + absf(cos(walk_t)) * 0.05 * walk_k + (1.0 - walk_k) * nod * 0.025
	torso.rotation.z = sw * 0.06 * walk_k
	torso.rotation.x = -0.08 * walk_k
	# head bops to the beat when he's standing still
	head.rotation.x = lerpf(head.rotation.x, (1.0 - walk_k) * (nod * 0.22 - 0.05) + walk_k * cos(walk_t * 2.0) * 0.05, minf(1.0, delta * 20.0))
	head.rotation.z = sin(t * 0.7) * 0.06

	# right arm: carries the gift, holds it out, then finger guns
	var ax := sw * 0.5 * walk_k + 0.15
	var ez := -0.25
	var ex := -0.2
	if state == "give":
		ax = -1.45
		ex = 0.0
	elif state == "idle" and point_t < 0.0:
		ax = -1.35 + absf(sin(point_t * 9.0)) * 0.2   # pew pew
		ex = -0.25
	arm_r.rotation.x = lerpf(arm_r.rotation.x, ax, minf(1.0, delta * 10.0))
	arm_r.rotation.z = ez
	elbow_r.rotation.x = lerpf(elbow_r.rotation.x, ex, minf(1.0, delta * 10.0))
	# left arm keeps the boombox up on his shoulder, bouncing a little
	arm_l.rotation.x = -0.15 + nod * 0.05

	# ears + whiskers twitch, speaker cones thump
	for i in ears.size():
		var e: Node3D = ears[i]
		e.rotation.x = sin(t * 13.0 + i) * 0.08 * maxf(0.0, sin(t * 0.9 + i * 2.0) - 0.7) * 6.0
	for i in whiskers.size():
		var w: Node3D = whiskers[i]
		w.rotation.x = sin(t * 30.0 + i * 1.7) * 0.06
	for s in speakers:
		(s as Node3D).scale = Vector3.ONE * (1.0 + nod * 0.25)
	# tail: droops to the floor, swings, curls at the tip
	for i in tail.size():
		var seg: Node3D = tail[i]
		var base := 1.0 if i == 0 else (0.18 if i < 5 else -0.2)
		seg.rotation.x = base + sin(t * 2.2 - i * 0.5) * 0.04
		seg.rotation.y = sin(t * 2.6 - i * 0.45) * (0.14 + walk_k * 0.12)


# ---------------------------------------------------------------- the ghost

func _ghost(delta: float) -> void:
	var p = G.player
	if p != null:
		_face(p.global_position, delta, 1.5)
	var presence := smoothstep(0.2, 0.55, G.fumes + G.trip * 0.8)
	if randf() < 0.03:
		presence *= 0.3
	ghost_mat.set_shader_parameter("presence", presence)
	puff_mat.set_shader_parameter("presence", presence)
	ghost_mat.set_shader_parameter("fade_y0", global_position.y + 0.02)
	ghost_mat.set_shader_parameter("fade_y1", global_position.y + 0.42)
	model.visible = presence > 0.01

	# slow breathing, head bobbing to the music (he still loves this song)
	var beat_ph := fmod(t, BEAT * 2.0) / (BEAT * 2.0)
	g_torso.scale = Vector3(1.0, 1.0 + sin(t * 1.4) * 0.025, 1.0 + sin(t * 1.4) * 0.04)
	model.position.y = sin(t * 1.3) * 0.03

	# huff cycle: raise the rag, hold it there, lower it and exhale a coloured cloud
	huff_t += delta
	if huff_t > 8.0:
		huff_t = 0.0
		puffed = false
	var lift := smoothstep(0.0, 0.9, huff_t) * (1.0 - smoothstep(2.4, 3.1, huff_t))
	g_arm_l.rotation.x = lerpf(0.55, 1.05, lift)
	g_arm_l.rotation.z = lerpf(0.15, 0.55, lift)
	g_elbow_l.rotation.x = lerpf(1.0, 2.35, lift)
	var head_x := lerpf(0.1 + sin(beat_ph * TAU) * 0.08, 0.35, lift)
	g_head.rotation.x = head_x
	g_head.rotation.z = sin(t * 0.5) * 0.12 * (1.0 - lift)
	if huff_t > 1.2 and huff_t < 1.25 and presence > 0.3 and not puffed:
		G.play("huff", global_position, -14.0, 0.7)
	if huff_t > 2.9 and not puffed:
		puffed = true
		puff.restart()
		puff.emitting = true

	# says something, now and then, when you're close and he's really there
	quip_cd -= delta
	if presence > 0.6 and quip_cd <= 0.0 and p != null and p.global_position.distance_to(global_position) < 8.0:
		quip_cd = randf_range(25.0, 40.0)
		var i := randi() % GHOST_QUIPS.size()
		if i == last_quip:
			i = (i + 1) % GHOST_QUIPS.size()
		last_quip = i
		G.main.hud.flash_msg("ghost of your homie: \"%s\"" % GHOST_QUIPS[i])


# ---------------------------------------------------------------- model helpers

func _p(mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	(parent if parent != null else model).add_child(mi)
	return mi


func _node(parent: Node3D, pos: Vector3, rot := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation = rot
	parent.add_child(n)
	return n


func _cyl(rt: float, rb: float, h: float, segs := 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = segs
	return c


func _sph(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	return s


func _cap(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	return c


func _boxm(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _torus(inner: float, outer: float) -> TorusMesh:
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	return tm


func _smat(col: Color, metal := 0.0, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	return m


# ---------------------------------------------------------------- rat model

## Faces -Z. Bomber jacket, sunset shades, gold chain, high-tops, boombox on the shoulder.
## He is always synthwave. Sober or not.
func _build_rat() -> void:
	var X := Vector3(PI * 0.5, 0, 0)
	var fur := G.neon_mat(Color(0.3, 0.27, 0.4), Color(0.1, 1.0, 1.0), 0.09, 0.55, 0.3, 0.15, 0.9)
	var belly := G.neon_mat(Color(0.62, 0.55, 0.72), Color(0.1, 1.0, 1.0), 0.09, 0.3, 0.3, 0.1, 0.9)
	var jacket := G.neon_mat(Color(0.28, 0.04, 0.4), Color(1.0, 0.2, 0.85), 0.16, 0.9, 0.3, 0.1, 0.35, 0.2)
	var pink := G.emat(Color(1.0, 0.35, 0.7), 1.6)
	var pink_skin := _smat(Color(0.95, 0.55, 0.65), 0.0, 0.7)
	var cyan := G.emat(Color(0.2, 1.0, 1.0), 4.0)
	var gold := G.emat(Color(1.0, 0.75, 0.25), 1.6)
	gold.metallic = 1.0
	gold.roughness = 0.2
	var black := _smat(Color(0.02, 0.02, 0.03), 0.9, 0.1)
	var white := _smat(Color(0.92, 0.92, 0.95), 0.0, 0.5)

	# legs: short thighs into chunky high-tops
	leg_l = _node(model, Vector3(-0.14, 0.55, 0.02))
	leg_r = _node(model, Vector3(0.14, 0.55, 0.02))
	for leg in [leg_l, leg_r]:
		_p(_cap(0.095, 0.42), fur, Vector3(0, -0.2, 0), Vector3.ZERO, Vector3.ONE, leg)
		_p(_boxm(Vector3(0.15, 0.13, 0.27)), white, Vector3(0, -0.47, -0.05), Vector3.ZERO, Vector3.ONE, leg)
		_p(_boxm(Vector3(0.155, 0.025, 0.28)), G.emat(Color(1.0, 0.2, 0.8), 2.5), Vector3(0, -0.53, -0.05), Vector3.ZERO, Vector3.ONE, leg)
		_p(_boxm(Vector3(0.157, 0.02, 0.1)), cyan, Vector3(0, -0.44, 0.0), Vector3.ZERO, Vector3.ONE, leg)

	torso = _node(model, Vector3(0, 0.55, 0))
	# body: bomber jacket, open at the front over a pale belly
	_p(_sph(0.37), jacket, Vector3(0, 0.4, 0.03), Vector3.ZERO, Vector3(1.04, 1.22, 0.98), torso)
	_p(_sph(0.27), belly, Vector3(0, 0.36, -0.2), Vector3.ZERO, Vector3(0.82, 1.25, 0.62), torso)
	for sx in [-1.0, 1.0]:
		_p(_boxm(Vector3(0.018, 0.62, 0.02)), cyan, Vector3(sx * 0.15, 0.4, -0.3), Vector3(sx * 0.0, 0, sx * 0.08), Vector3.ONE, torso)
	_p(_torus(0.15, 0.22), cyan, Vector3(0, 0.82, 0.02), Vector3(0.15, 0, 0), Vector3(1.0, 1.4, 1.0), torso)   # collar
	_p(_torus(0.2, 0.27), jacket, Vector3(0, 0.07, 0.03), Vector3.ZERO, Vector3(1.0, 1.0, 0.95), torso)       # waistband
	# gold chain + medallion
	_p(_torus(0.17, 0.2), gold, Vector3(0, 0.68, -0.14), Vector3(0.75, 0, 0), Vector3(1.0, 1.0, 1.3), torso)
	_p(_cyl(0.05, 0.05, 0.015, 16), gold, Vector3(0, 0.5, -0.33), Vector3(1.35, 0, 0), Vector3.ONE, torso)

	# head
	head = _node(torso, Vector3(0, 0.98, -0.02))
	_p(_sph(0.25), fur, Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 0.92, 1.05), head)
	_p(_sph(0.13), fur, Vector3(0, -0.09, -0.17), Vector3.ZERO, Vector3(1.4, 0.9, 1.0), head)   # cheeks
	_p(_cyl(0.05, 0.16, 0.34, 14), fur, Vector3(0, -0.07, -0.3), Vector3(-PI * 0.5, 0, 0), Vector3(1.0, 1.0, 0.8), head)
	_p(_sph(0.045), pink, Vector3(0, -0.05, -0.475), Vector3.ZERO, Vector3(1.2, 1.0, 1.0), head)
	for sx in [-1.0, 1.0]:
		_p(_boxm(Vector3(0.026, 0.055, 0.012)), white, Vector3(sx * 0.015, -0.15, -0.41), Vector3.ZERO, Vector3.ONE, head)   # buck teeth
		for j in 3:
			var wn := _node(head, Vector3(sx * 0.07, -0.08 + j * 0.02, -0.41), Vector3(0, sx * (0.25 - j * 0.12), sx * (0.12 - j * 0.12)))
			_p(_cyl(0.004, 0.004, 0.34, 4), cyan, Vector3(sx * 0.17, 0, 0), Vector3(0, 0, PI * 0.5), Vector3.ONE, wn)
			whiskers.append(wn)
		var ear := _node(head, Vector3(sx * 0.19, 0.2, 0.04), Vector3(0, -sx * 0.25, -sx * 0.35))
		_p(_cyl(0.16, 0.16, 0.035, 20), fur, Vector3.ZERO, X, Vector3.ONE, ear)
		_p(_cyl(0.115, 0.115, 0.01, 20), pink, Vector3(0, -0.01, -0.02), X, Vector3.ONE, ear)
		ears.append(ear)
	# gold hoop in the left ear
	_p(_torus(0.035, 0.045), gold, Vector3(-0.3, 0.09, 0.0), Vector3(0, 0, PI * 0.5), Vector3.ONE, head)
	# sunset shades
	_p(_boxm(Vector3(0.46, 0.1, 0.04)), black, Vector3(0, 0.04, -0.235), Vector3.ZERO, Vector3.ONE, head)
	for sx in [-1.0, 1.0]:
		_p(_boxm(Vector3(0.18, 0.04, 0.012)), G.emat(Color(1.0, 0.2, 0.6), 2.2), Vector3(sx * 0.11, 0.06, -0.258), Vector3.ZERO, Vector3.ONE, head)
		_p(_boxm(Vector3(0.18, 0.04, 0.012)), G.emat(Color(1.0, 0.55, 0.15), 2.2), Vector3(sx * 0.11, 0.02, -0.258), Vector3.ZERO, Vector3.ONE, head)
	_p(_boxm(Vector3(0.47, 0.012, 0.045)), cyan, Vector3(0, 0.09, -0.236), Vector3.ZERO, Vector3.ONE, head)

	# right arm (the one that hands you things)
	arm_r = _node(torso, Vector3(0.36, 0.72, -0.02))
	_p(_cap(0.085, 0.34), jacket, Vector3(0, -0.15, 0), Vector3.ZERO, Vector3.ONE, arm_r)
	elbow_r = _node(arm_r, Vector3(0, -0.3, 0))
	_p(_torus(0.055, 0.085), cyan, Vector3(0, 0.0, 0), Vector3.ZERO, Vector3.ONE, elbow_r)
	_p(_cap(0.06, 0.26), fur, Vector3(0, -0.12, 0), Vector3.ZERO, Vector3.ONE, elbow_r)
	_p(_sph(0.07), pink_skin, Vector3(0, -0.27, -0.01), Vector3.ZERO, Vector3(1.0, 1.1, 1.2), elbow_r)
	held = _node(elbow_r, Vector3(0, -0.3, -0.04))
	if gift == "gun":
		var steel := _smat(Color(0.3, 0.31, 0.36), 0.85, 0.3)
		# held by the barrel, grip toward you
		_p(_boxm(Vector3(0.045, 0.075, 0.09)), steel, Vector3(0, 0, 0), Vector3.ZERO, Vector3.ONE, held)
		_p(_cyl(0.034, 0.034, 0.07, 12), steel, Vector3(0, -0.005, -0.005), X, Vector3.ONE, held)
		_p(_cyl(0.013, 0.013, 0.19, 10), steel, Vector3(0, 0.025, 0.13), X, Vector3.ONE, held)
		_p(_boxm(Vector3(0.035, 0.11, 0.045)), _smat(Color(0.36, 0.2, 0.1)), Vector3(0, -0.075, -0.06), Vector3(0.35, 0, 0), Vector3.ONE, held)
		held.rotation = Vector3(-PI * 0.5, 0, 0)
	else:
		_p(_cyl(0.05, 0.05, 0.18), _smat(Color(0.75, 0.75, 0.78), 0.8, 0.3), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, held)
		_p(_cyl(0.051, 0.051, 0.06), _smat(Color(0.75, 0.15, 0.4)), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, held)

	# left arm up, boombox on the shoulder
	arm_l = _node(torso, Vector3(-0.36, 0.72, -0.02))
	var upper := _node(arm_l, Vector3.ZERO, Vector3(0, 0, -2.4))
	_p(_cap(0.085, 0.32), jacket, Vector3(0, -0.14, 0), Vector3.ZERO, Vector3.ONE, upper)
	var fore := _node(upper, Vector3(0, -0.28, 0), Vector3(0, 0, 1.9))
	_p(_torus(0.055, 0.085), cyan, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, fore)
	_p(_cap(0.06, 0.24), fur, Vector3(0, -0.11, 0), Vector3.ZERO, Vector3.ONE, fore)
	_p(_sph(0.07), pink_skin, Vector3(0, -0.25, 0), Vector3.ZERO, Vector3.ONE, fore)
	var box := _node(arm_l, Vector3(-0.08, 0.42, 0.05), Vector3(0, 0.25, 0.12))
	var plastic := _smat(Color(0.12, 0.1, 0.16), 0.3, 0.35)
	_p(_boxm(Vector3(0.5, 0.26, 0.14)), plastic, Vector3.ZERO, Vector3.ZERO, Vector3.ONE, box)
	_p(_boxm(Vector3(0.12, 0.08, 0.02)), _smat(Color(0.5, 0.5, 0.55), 0.9, 0.2), Vector3(0, 0.03, -0.072), Vector3.ZERO, Vector3.ONE, box)   # tape deck
	_p(_boxm(Vector3(0.3, 0.025, 0.03)), _smat(Color(0.6, 0.6, 0.65), 0.9, 0.2), Vector3(0, 0.17, 0), Vector3.ZERO, Vector3.ONE, box)       # handle
	_p(_boxm(Vector3(0.5, 0.012, 0.145)), G.emat(Color(1.0, 0.2, 0.8), 3.0), Vector3(0, -0.12, 0), Vector3.ZERO, Vector3.ONE, box)
	for sx in [-1.0, 1.0]:
		_p(_cyl(0.085, 0.085, 0.02, 20), black, Vector3(sx * 0.155, -0.01, -0.07), X, Vector3.ONE, box)
		var cone := _node(box, Vector3(sx * 0.155, -0.01, -0.08))
		_p(_torus(0.055, 0.07), cyan, Vector3.ZERO, X, Vector3.ONE, cone)
		_p(_sph(0.03), pink, Vector3(0, 0, -0.005), Vector3.ZERO, Vector3(1, 1, 0.5), cone)
		speakers.append(cone)

	# tail: a chain of segments so it can swing and curl
	var parent: Node3D = _node(torso, Vector3(0, 0.08, 0.33))
	for i in 12:
		var seg := _node(parent, Vector3.ZERO if i == 0 else Vector3(0, 0, 0.1))
		var r := lerpf(0.045, 0.012, i / 11.0)
		_p(_cyl(r * 0.9, r, 0.105, 8), pink_skin, Vector3(0, 0, 0.05), X, Vector3.ONE, seg)
		tail.append(seg)
		parent = seg

	var l := OmniLight3D.new()
	l.light_color = Color(0.3, 0.9, 1.0)
	l.light_energy = 1.2
	l.omni_range = 3.5
	l.position = Vector3(0, 1.6, -0.8)
	model.add_child(l)
	var l2 := OmniLight3D.new()
	l2.light_color = Color(1.0, 0.25, 0.75)
	l2.light_energy = 0.8
	l2.omni_range = 2.5
	l2.position = Vector3(-0.5, 1.9, -0.3)
	model.add_child(l2)


# ---------------------------------------------------------------- ghost model

## Your homie. Hood up, slumped on a paint bucket, rag in one hand, can in the other.
## Translucent, scanlined, his legs trail off into smoke. Faces -Z.
func _build_ghost() -> void:
	var X := Vector3(PI * 0.5, 0, 0)
	ghost_mat = ShaderMaterial.new()
	ghost_mat.shader = GHOST
	ghost_mat.set_shader_parameter("rim_color", Color(0.3, 0.9, 1.0))
	ghost_mat.set_shader_parameter("core_color", Color(0.05, 0.15, 0.25))
	ghost_mat.set_shader_parameter("base_alpha", 0.35)
	ghost_mat.set_shader_parameter("presence", 0.0)
	ghost_mat.set_shader_parameter("scan", 0.6)
	ghost_mat.set_shader_parameter("snap", 1.0)
	var m := ghost_mat
	var eye := G.emat(Color(0.6, 1.0, 1.0), 6.0)

	# the paint bucket he's sitting on is real. he isn't.
	var bk := MeshInstance3D.new()
	bk.mesh = _cyl(0.28, 0.25, 0.5)
	bk.material_override = G.neon_mat(Color(0.7, 0.7, 0.72), Color(1.0, 0.3, 0.8), 0.15, 0.0, 0.5, 0.3)
	bk.position.y = 0.25
	add_child(bk)
	var lid := MeshInstance3D.new()
	lid.mesh = _cyl(0.29, 0.29, 0.02)
	lid.material_override = G.neon_mat(Color(0.6, 0.6, 0.62), Color(1.0, 0.3, 0.8), 0.15, 0.0, 0.5, 0.3)
	lid.position.y = 0.505
	add_child(lid)
	var drip := MeshInstance3D.new()
	drip.mesh = _boxm(Vector3(0.08, 0.2, 0.01))
	drip.material_override = G.neon_mat(Color(0.75, 0.15, 0.4), Color(1.0, 0.3, 0.8), 0.15, 0.0, 0.5, 0.2)
	drip.position = Vector3(0.1, 0.4, -0.265)
	add_child(drip)

	# legs: thighs forward off the bucket, shins down, fading out before the floor
	for sx in [-1.0, 1.0]:
		var hip := _node(model, Vector3(sx * 0.12, 0.6, -0.02), Vector3(PI * 0.5 + 0.15, sx * 0.12, 0))
		_p(_cap(0.1, 0.46), m, Vector3(0, -0.2, 0), Vector3.ZERO, Vector3.ONE, hip)
		var knee := _node(hip, Vector3(0, -0.4, 0), Vector3(-PI * 0.5 - 0.3, 0, 0))
		_p(_cap(0.085, 0.46), m, Vector3(0, -0.2, 0), Vector3.ZERO, Vector3.ONE, knee)
		_p(_boxm(Vector3(0.12, 0.09, 0.26)), m, Vector3(0, -0.44, -0.06), Vector3.ZERO, Vector3.ONE, knee)

	# hoodie, slumped forward
	g_torso = _node(model, Vector3(0, 0.56, 0.04), Vector3(-0.28, 0, 0))
	_p(_cap(0.22, 0.66), m, Vector3(0, 0.3, 0), Vector3.ZERO, Vector3(1.15, 1.0, 0.85), g_torso)
	_p(_boxm(Vector3(0.26, 0.11, 0.04)), m, Vector3(0, 0.16, -0.18), Vector3.ZERO, Vector3.ONE, g_torso)   # kangaroo pocket
	for sx in [-1.0, 1.0]:
		_p(_cyl(0.008, 0.008, 0.15, 4), m, Vector3(sx * 0.05, 0.44, -0.2), Vector3.ZERO, Vector3.ONE, g_torso)   # drawstrings
	_p(_torus(0.12, 0.2), m, Vector3(0, 0.6, 0.04), Vector3(0.3, 0, 0), Vector3.ONE, g_torso)   # bunched hood at the neck

	# head in the hood
	g_head = _node(g_torso, Vector3(0, 0.74, -0.03))
	_p(_sph(0.15), m, Vector3.ZERO, Vector3.ZERO, Vector3(0.9, 1.05, 0.95), g_head)
	_p(_sph(0.2), m, Vector3(0, 0.035, 0.05), Vector3.ZERO, Vector3(1.05, 1.08, 1.05), g_head)   # hood
	_p(_torus(0.13, 0.17), m, Vector3(0, 0.02, -0.12), X, Vector3(1.0, 1.0, 1.15), g_head)      # hood opening
	for sx in [-1.0, 1.0]:
		_p(_sph(0.022), eye, Vector3(sx * 0.05, 0.02, -0.135), Vector3.ZERO, Vector3(1.0, 0.6, 1.0), g_head)
	_p(_boxm(Vector3(0.05, 0.008, 0.01)), eye, Vector3(0.005, -0.065, -0.135), Vector3(0, 0, 0.12), Vector3.ONE, g_head)   # lopsided grin

	# right arm: forearm on his knee, can in hand
	var sh_r := _node(g_torso, Vector3(0.25, 0.52, 0.0), Vector3(0.6, 0, 0.12))
	_p(_cap(0.075, 0.34), m, Vector3(0, -0.15, 0), Vector3.ZERO, Vector3.ONE, sh_r)
	var el_r := _node(sh_r, Vector3(0, -0.3, 0), Vector3(0.9, 0, 0))
	_p(_cap(0.065, 0.3), m, Vector3(0, -0.13, 0), Vector3.ZERO, Vector3.ONE, el_r)
	_p(_sph(0.06), m, Vector3(0, -0.29, 0), Vector3.ZERO, Vector3.ONE, el_r)
	_p(_cyl(0.045, 0.045, 0.17), _smat(Color(0.75, 0.75, 0.78), 0.8, 0.3), Vector3(0, -0.3, -0.04), Vector3(-0.9, 0, 0), Vector3.ONE, el_r)

	# left arm: the rag. comes up to his face every few seconds.
	g_arm_l = _node(g_torso, Vector3(-0.25, 0.52, 0.0))
	_p(_cap(0.075, 0.34), m, Vector3(0, -0.15, 0), Vector3.ZERO, Vector3.ONE, g_arm_l)
	g_elbow_l = _node(g_arm_l, Vector3(0, -0.3, 0))
	_p(_cap(0.065, 0.3), m, Vector3(0, -0.13, 0), Vector3.ZERO, Vector3.ONE, g_elbow_l)
	_p(_sph(0.06), m, Vector3(0, -0.29, 0), Vector3.ZERO, Vector3.ONE, g_elbow_l)
	_p(_boxm(Vector3(0.13, 0.16, 0.04)), _smat(Color(0.55, 0.53, 0.5), 0.0, 1.0), Vector3(0, -0.33, -0.05), Vector3(0.2, 0, 0.3), Vector3.ONE, g_elbow_l)

	# he's always coming apart a little: wisps drifting up off him
	var wisps := CPUParticles3D.new()
	wisps.amount = 22
	wisps.lifetime = 2.6
	wisps.local_coords = false
	var wm := _sph(0.07)
	wm.radial_segments = 8
	wm.rings = 4
	wisps.mesh = wm
	wisps.material_override = ghost_mat
	wisps.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	wisps.emission_box_extents = Vector3(0.25, 0.4, 0.3)
	wisps.position = Vector3(0, 0.75, -0.1)
	wisps.direction = Vector3.UP
	wisps.spread = 25.0
	wisps.gravity = Vector3(0, 0.35, 0)
	wisps.initial_velocity_min = 0.05
	wisps.initial_velocity_max = 0.2
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.3))
	sc.add_point(Vector2(0.3, 1.0))
	sc.add_point(Vector2(1.0, 0.0))
	wisps.scale_amount_curve = sc
	model.add_child(wisps)

	# the exhale: a pink cloud out of the hood after each huff
	puff_mat = ghost_mat.duplicate()
	puff_mat.set_shader_parameter("rim_color", Color(1.0, 0.3, 0.8))
	puff_mat.set_shader_parameter("core_color", Color(0.3, 0.05, 0.2))
	puff_mat.set_shader_parameter("fade_y0", -1000.0)
	puff_mat.set_shader_parameter("fade_y1", -999.0)
	puff_mat.set_shader_parameter("scan", 0.0)
	puff = CPUParticles3D.new()
	puff.one_shot = true
	puff.emitting = false
	puff.amount = 16
	puff.lifetime = 2.2
	puff.explosiveness = 0.85
	puff.local_coords = false
	var pm := _sph(0.09)
	pm.radial_segments = 8
	pm.rings = 4
	puff.mesh = pm
	puff.material_override = puff_mat
	puff.direction = Vector3(0, 0.4, -1.0)
	puff.spread = 30.0
	puff.gravity = Vector3(0, 0.25, 0)
	puff.initial_velocity_min = 0.3
	puff.initial_velocity_max = 0.7
	puff.damping_min = 0.4
	puff.damping_max = 0.8
	var pc := Curve.new()
	pc.add_point(Vector2(0.0, 0.4))
	pc.add_point(Vector2(0.4, 1.4))
	pc.add_point(Vector2(1.0, 0.0))
	puff.scale_amount_curve = pc
	g_head.add_child(puff)
	puff.position = Vector3(0, -0.05, -0.15)
