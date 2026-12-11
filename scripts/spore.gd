extends Node3D
class_name Spore
## Slow glowing spore. Hits make you trip. Bat it back at them.

var vel := Vector3.ZERO
var life := 0.0
var friendly := false
var mat: StandardMaterial3D


func _ready() -> void:
	add_to_group("spores")
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.18
	sm.height = 0.36
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mat = G.emat(Color(0.5, 1.0, 0.2), 4.0)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _physics_process(delta: float) -> void:
	if G.state != "play":
		return
	var dt := delta * (1.0 if friendly else G.enemy_time_scale())
	life += dt
	scale = Vector3.ONE * (1.0 + sin(life * 18.0) * 0.15)
	var from := global_position
	var to := from + vel * dt
	var mask := (1 | 4 | 16) if friendly else (1 | 2 | 16)
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var col = hit["collider"]
		if col is Player:
			col.take_damage(17.0)
			G.trip = minf(1.0, G.trip + 0.14)
		elif friendly and col.has_method("take_damage"):
			col.take_damage(90.0, vel.normalized())
		G.main.spawn_burst(hit["position"], mat.emission, 8, 3.0)
		queue_free()
		return
	global_position = to
	if life > 7.0:
		queue_free()


func deflect(dir: Vector3) -> void:
	if friendly:
		return
	friendly = true
	vel = dir * maxf(vel.length(), 8.0) * 1.8
	mat.emission = Color(1.0, 0.3, 0.9)
	G.play("ric", global_position, 0.0, 1.5)
