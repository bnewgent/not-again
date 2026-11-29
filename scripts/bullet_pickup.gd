extends RigidBody3D
class_name BulletPickup
## A spent heavy bullet lying around. Walk near it to grab it.

var t := 0.0
var light: OmniLight3D


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1
	mass = 0.2
	continuous_cd = true
	linear_damp = 0.6
	angular_damp = 1.0
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.09
	cs.shape = sh
	add_child(cs)
	var mesh := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.045
	cm.height = 0.22
	mesh.mesh = cm
	mesh.rotation.z = PI * 0.5
	mesh.material_override = G.emat(Color(1.0, 0.72, 0.3), 0.8)
	add_child(mesh)
	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.3)
	light.light_energy = 0.5
	light.omni_range = 2.8
	light.position.y = 0.3
	add_child(light)


func _physics_process(delta: float) -> void:
	t += delta
	light.light_energy = 0.35 + sin(t * 5.0) * 0.2 + G.vis_fumes() * 1.2
	var p = G.player
	if p == null or p.dead or G.state != "play":
		return
	var target: Vector3 = p.global_position + Vector3(0, 0.8, 0)
	var d := global_position.distance_to(target)
	if t > 0.35 and d < 3.0:
		linear_velocity = (target - global_position).normalized() * 12.0
	if t > 0.35 and d < 1.0:
		p.collect_bullet()
		queue_free()
		return
	if global_position.y < -20.0:
		global_position = p.safe_pos + Vector3(0, 1.5, 0)
		linear_velocity = Vector3.ZERO
