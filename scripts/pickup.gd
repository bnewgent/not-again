extends Node3D
class_name Pickup
## paint can / floor shroom / spare bullets

var kind := "paint"
var t := 0.0
var vis: Node3D


func _ready() -> void:
	t = randf() * 10.0
	vis = Node3D.new()
	add_child(vis)
	var col := Color(1, 1, 1)
	match kind:
		"paint":
			col = Color.from_hsv(randf(), 0.9, 1.0)
			_part(_cyl(0.11, 0.11, 0.34), _mat(Color(0.75, 0.75, 0.8), 0.0, 0.8), Vector3.ZERO)
			_part(_cyl(0.112, 0.112, 0.14), _mat(col * 0.8), Vector3.ZERO)
			_part(_cyl(0.06, 0.11, 0.07), _mat(Color(0.7, 0.7, 0.75), 0.0, 0.8), Vector3(0, 0.2, 0))
		"shroom":
			col = Color.from_hsv(randf_range(0.7, 1.0), 0.8, 1.0)
			_part(_cyl(0.07, 0.1, 0.35), _mat(Color(0.85, 0.8, 0.7)), Vector3(0, -0.05, 0))
			var cap := SphereMesh.new()
			cap.radius = 0.25
			cap.height = 0.25
			cap.is_hemisphere = true
			_part(cap, G.neon_mat(Color(0.5, 0.35, 0.22), col, 0.05, 0.0, 1.0, 0.4, 0.7), Vector3(0, 0.12, 0))
		_:
			col = Color(1.0, 0.75, 0.3)
			_part(_box(Vector3(0.3, 0.14, 0.2)), _mat(Color(0.25, 0.3, 0.2)), Vector3.ZERO)
			for i in 2:
				_part(_cyl(0.025, 0.025, 0.14), _mat(col, 0.9, 0.3), Vector3(-0.05 + i * 0.1, 0.13, 0))


func _process(delta: float) -> void:
	t += delta
	vis.rotation.y += delta * 1.5
	vis.position.y = 0.5 + sin(t * 2.5) * 0.1
	var p = G.player
	if p != null and G.state == "play" and not p.dead and global_position.distance_to(p.global_position) < 1.4:
		p.collect(kind)
		queue_free()


func _part(mesh: Mesh, mat: Material, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	vis.add_child(mi)


func _cyl(rt: float, rb: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = 12
	return c


func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _mat(col: Color, metal := 0.0, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	return m
