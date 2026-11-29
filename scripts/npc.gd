extends Node3D
class_name NPC
## The synthwave rat (the one unreal thing in a real basement), and the ghost of your homie
## (who's only there when you're high).

const GHOST := preload("res://shaders/ghost.gdshader")

var kind := "rat"
var gift := "gun"          # what the rat brings you: "gun" or "can"
var on_done: Callable
var t := 0.0
var model: Node3D
var state := "approach"    # approach -> give -> idle
var give_t := 0.0
var arm_r: Node3D
var held: Node3D
var ghost_mat: ShaderMaterial
var ghost_spoke := false

const GHOST_QUIPS := [
	"pass the can.",
	"dude. the walls are breathing.",
	"i'm not dead, i'm just low poly now.",
	"the movie's about us charlie.",
	"remember when this was just a basement.",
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


func _face(target: Vector3, delta: float) -> void:
	var d := target - global_position
	model.rotation.y = lerp_angle(model.rotation.y, atan2(-d.x, -d.z), minf(1.0, delta * 5.0))


func _rat(delta: float) -> void:
	var p = G.player
	if p == null:
		return
	_face(p.global_position, delta)
	match state:
		"approach":
			model.position.y = absf(sin(t * 7.0)) * 0.06
			model.rotation.z = sin(t * 7.0) * 0.05
			if G.state != "play":
				return
			var d: Vector3 = p.global_position - global_position
			d.y = 0.0
			if d.length() > 1.6:
				global_position += d.normalized() * 2.8 * delta
			else:
				state = "give"
				give_t = 0.0
				model.rotation.z = 0.0
		"give":
			give_t += delta
			arm_r.rotation.x = lerpf(arm_r.rotation.x, -1.4, minf(1.0, delta * 10.0))
			if give_t > 0.45 and held.visible:
				held.visible = false
				G.play("squeak", global_position, -4.0, 0.8)
				if on_done.is_valid():
					on_done.call()
			if give_t > 0.9:
				state = "idle"
		_:
			arm_r.rotation.x = lerpf(arm_r.rotation.x, 0.3, minf(1.0, delta * 5.0))
			# nods to the beat
			model.position.y = absf(sin(t * PI * 92.0 / 60.0)) * 0.05


func _ghost(delta: float) -> void:
	var p = G.player
	if p != null:
		_face(p.global_position, delta)
	var presence := smoothstep(0.2, 0.55, G.fumes + G.trip * 0.8)
	if randf() < 0.03:
		presence *= 0.3
	ghost_mat.set_shader_parameter("presence", presence)
	model.visible = presence > 0.01
	model.position.y = sin(t * 1.3) * 0.06
	if presence > 0.6 and not ghost_spoke and p != null and p.global_position.distance_to(global_position) < 8.0:
		ghost_spoke = true
		G.main.hud.flash_msg("ghost of your homie: \"%s\"" % GHOST_QUIPS[randi() % GHOST_QUIPS.size()])


# ---------------------------------------------------------------- models

func _p(mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	(parent if parent != null else model).add_child(mi)
	return mi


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


func _smat(col: Color, metal := 0.0, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	return m


func _build_rat() -> void:
	model.scale = Vector3.ONE * 1.1
	# he is always synthwave. sober or not.
	var fur := G.neon_mat(Color(0.18, 0.08, 0.28), Color(0.1, 1.0, 1.0), 0.12, 1.3, 0.4, 0.2)
	var pink := G.emat(Color(1.0, 0.3, 0.7), 2.5)
	var black := _smat(Color(0.02, 0.02, 0.03), 0.9, 0.1)
	_p(_cap(0.36, 1.1), fur, Vector3(0, 0.75, 0))
	_p(_sph(0.28), fur, Vector3(0, 1.45, -0.05), Vector3.ZERO, Vector3(1.0, 0.9, 1.3))
	_p(_cyl(0.03, 0.15, 0.32), fur, Vector3(0, 1.4, -0.42), Vector3(-PI * 0.5, 0, 0))
	_p(_sph(0.05), pink, Vector3(0, 1.4, -0.6))
	for sx in [-1.0, 1.0]:
		_p(_cyl(0.15, 0.15, 0.03), pink, Vector3(sx * 0.2, 1.7, 0.0), Vector3(PI * 0.5, 0, sx * 0.3))
		_p(_cap(0.08, 0.45), fur, Vector3(sx * 0.18, 0.2, -0.05))
	# left arm hangs, right arm is on a shoulder pivot so it can hold the gift out
	_p(_cap(0.07, 0.5), fur, Vector3(-0.4, 0.9, -0.1), Vector3(0.3, 0, -0.3))
	arm_r = Node3D.new()
	arm_r.position = Vector3(0.38, 1.12, -0.05)
	arm_r.rotation.x = 0.6
	model.add_child(arm_r)
	_p(_cap(0.07, 0.5), fur, Vector3(0, -0.22, 0), Vector3.ZERO, Vector3.ONE, arm_r)
	held = Node3D.new()
	held.position = Vector3(0, -0.47, -0.05)
	arm_r.add_child(held)
	if gift == "gun":
		var metal := _smat(Color(0.17, 0.17, 0.19), 0.85, 0.35)
		_p(_boxm(Vector3(0.05, 0.08, 0.2)), metal, Vector3(0, 0, -0.05), Vector3.ZERO, Vector3.ONE, held)
		_p(_cyl(0.017, 0.017, 0.24), metal, Vector3(0, 0.02, -0.25), Vector3(PI * 0.5, 0, 0), Vector3.ONE, held)
		_p(_boxm(Vector3(0.04, 0.12, 0.055)), _smat(Color(0.36, 0.2, 0.1)), Vector3(0, -0.08, 0.06), Vector3(-0.35, 0, 0), Vector3.ONE, held)
	else:
		_p(_cyl(0.05, 0.05, 0.18), _smat(Color(0.75, 0.75, 0.78), 0.8, 0.3), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, held)
		_p(_cyl(0.051, 0.051, 0.06), _smat(Color(0.75, 0.15, 0.4)), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, held)
	# shades
	_p(_boxm(Vector3(0.5, 0.09, 0.05)), black, Vector3(0, 1.51, -0.34))
	_p(_boxm(Vector3(0.5, 0.015, 0.055)), G.emat(Color(1.0, 0.1, 0.8), 5.0), Vector3(0, 1.56, -0.34))
	# gold chain
	var tm := TorusMesh.new()
	tm.inner_radius = 0.22
	tm.outer_radius = 0.26
	_p(tm, G.emat(Color(1.0, 0.75, 0.2), 2.0), Vector3(0, 1.13, -0.05), Vector3(0.3, 0, 0))
	# tail
	for i in 6:
		_p(_cyl(0.03, 0.035, 0.22, 6), pink, Vector3(0, 0.15 + i * 0.05, 0.35 + i * 0.12), Vector3(1.2 - i * 0.2, 0, 0))
	var l := OmniLight3D.new()
	l.light_color = Color(0.3, 0.9, 1.0)
	l.light_energy = 1.2
	l.omni_range = 3.5
	l.position = Vector3(0, 1.6, -0.8)
	model.add_child(l)


func _build_ghost() -> void:
	ghost_mat = ShaderMaterial.new()
	ghost_mat.shader = GHOST
	ghost_mat.set_shader_parameter("rim_color", Color(0.3, 0.9, 1.0))
	ghost_mat.set_shader_parameter("core_color", Color(0.05, 0.15, 0.25))
	ghost_mat.set_shader_parameter("base_alpha", 0.35)
	ghost_mat.set_shader_parameter("presence", 0.0)
	var m := ghost_mat
	# the paint bucket he's sitting on is real. he isn't.
	var bk := MeshInstance3D.new()
	bk.mesh = _cyl(0.28, 0.25, 0.5)
	bk.material_override = G.neon_mat(Color(0.7, 0.7, 0.72), Color(1.0, 0.3, 0.8), 0.15, 0.0, 0.5, 0.3)
	bk.position.y = 0.25
	add_child(bk)
	_p(_cap(0.3, 0.9), m, Vector3(0, 0.95, 0.05), Vector3(-0.15, 0, 0))
	_p(_sph(0.22), m, Vector3(0, 1.55, -0.05))
	for sx in [-1.0, 1.0]:
		_p(_cap(0.1, 0.6), m, Vector3(sx * 0.15, 0.55, -0.3), Vector3(PI * 0.5, 0, 0))
		_p(_cap(0.09, 0.5), m, Vector3(sx * 0.15, 0.25, -0.58))
		_p(_sph(0.03), G.emat(Color(0.6, 1.0, 1.0), 6.0), Vector3(sx * 0.08, 1.58, -0.24))
	_p(_cap(0.07, 0.5), m, Vector3(0.32, 1.0, -0.2), Vector3(-1.0, 0, 0.3))
	_p(_cyl(0.045, 0.045, 0.17), _smat(Color(0.75, 0.75, 0.78), 0.8, 0.3), Vector3(0.36, 1.2, -0.42))
