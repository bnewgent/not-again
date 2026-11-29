extends Node3D
class_name Burst
## A pop of glitchy voxel debris.

var parts: Array = []
var life := 0.0
const DUR := 0.9


func setup(col: Color, count: int, speed: float) -> void:
	var mat := G.emat(col, 2.2)
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.09
	for i in count:
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var v := Vector3(randf_range(-1, 1), randf_range(0.2, 1.4), randf_range(-1, 1)).normalized() * speed * randf_range(0.4, 1.0)
		parts.append([mi, v])


func _process(delta: float) -> void:
	life += delta
	var k := 1.0 - life / DUR
	for p in parts:
		var mi: MeshInstance3D = p[0]
		var v: Vector3 = p[1]
		v.y -= 14.0 * delta
		p[1] = v
		mi.position += v * delta
		if mi.position.y + global_position.y < 0.03:
			mi.position.y = 0.03 - global_position.y
			p[1] = Vector3(v.x * 0.6, absf(v.y) * 0.3, v.z * 0.6)
		mi.rotation += Vector3(5, 3, 4) * delta
		mi.scale = Vector3.ONE * maxf(0.01, k)
	if life > DUR:
		queue_free()
