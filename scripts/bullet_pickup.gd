extends RigidBody3D
class_name BulletPickup
## A spent heavy bullet lying around. Walk near it to grab it.

const TINK_EVERY := 2.0
const NEG := preload("res://shaders/photoneg.gdshader")

var t := 0.0
var tink_t := TINK_EVERY * randf_range(0.6, 1.0)   # so a pile of them does not tink in unison
var light: OmniLight3D
var coming := false     # on its way to your hand, through the furniture if need be
var checked := false


func _ready() -> void:
	add_to_group("bullet_pickup")
	collision_layer = 8
	collision_mask = 1 | 16   # lands on what you see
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
	cm.radius = 0.055
	cm.height = 0.26
	mesh.mesh = cm
	mesh.rotation.z = PI * 0.5
	mesh.material_override = G.emat(Color(1.0, 0.72, 0.3), 1.3)
	add_child(mesh)
	# pulses the world behind it into a negative, so it still reads when everything else is neon
	var shell := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.3
	sm.height = 0.6
	sm.radial_segments = 16
	sm.rings = 8
	shell.mesh = sm
	var neg := ShaderMaterial.new()
	neg.shader = NEG
	shell.material_override = neg
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shell)
	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.3)
	light.light_energy = 0.5
	light.omni_range = 3.4
	light.position.y = 0.3
	add_child(light)


func _physics_process(delta: float) -> void:
	t += delta
	light.light_energy = 0.6 + sin(t * 5.0) * 0.25 + G.fumes * 1.2
	var p = G.player
	if p == null or p.dead or G.state != "play":
		return
	var target: Vector3 = p.global_position + Vector3(0, 0.8, 0)
	var d := global_position.distance_to(target)
	if t > 0.35 and d < 3.0 and not coming and G.level.area_of(global_position) == G.level.area_of(p.global_position):
		coming = true
		collision_mask = 0
	if G.main.bullets_home and t > 0.35 and not coming:
		coming = true
		collision_mask = 0
		sleeping = false
	if coming or (t > 0.35 and d < 3.0):
		linear_velocity = (target - global_position).normalized() * (22.0 if G.main.bullets_home else 12.0)
	if t > 0.35 and d < 1.0:
		p.collect_bullet()
		queue_free()
		return
	if linear_velocity.length() < 0.5:
		if not checked and t > 1.0:
			checked = true
			var ok: Vector3 = G.level.reachable_spot(global_position)
			if ok != global_position:
				global_position = ok + Vector3(0, 0.5, 0)
		tink_t -= delta
		if tink_t <= 0.0:
			tink_t = TINK_EVERY
			G.play("tink", global_position, 3.0, randf_range(0.95, 1.05))
	if global_position.y < -20.0:
		global_position = p.safe_pos + Vector3(0, 1.5, 0)
		linear_velocity = Vector3.ZERO
