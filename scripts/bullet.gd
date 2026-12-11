extends Node3D
class_name Bullet
## A heavy bullet. Hits hard, then drops on the floor so you can go get it back.
const BEAR_TRAP := preload("res://scripts/bear_trap.gd")

const BOSS_PART := preload("res://scripts/boss_part.gd")

var vel := Vector3.ZERO
var dmg := 100.0
var bounces := 0
var life := 0.0


func _ready() -> void:
	var mesh := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.035
	cm.height = 0.7
	mesh.mesh = cm
	mesh.rotation.x = PI * 0.5
	mesh.material_override = G.emat(Color(1.0, 0.75, 0.35), 6.0)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.7, 0.3)
	l.light_energy = 1.5
	l.omni_range = 3.5
	add_child(l)


func launch(pos: Vector3, v: Vector3, d: float, b: int) -> void:
	global_position = pos
	vel = v
	dmg = d
	bounces = b
	_orient()


func _physics_process(delta: float) -> void:
	life += delta
	vel.y -= 4.0 * delta
	var from := global_position
	var to := from + vel * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4 | 16)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var col = hit["collider"]
		var hp: Vector3 = hit["position"]
		var n: Vector3 = hit["normal"]
		if col is Enemy:
			col.hit_shape(hit["shape"], dmg, vel.normalized())
			_drop(hp - vel.normalized() * 0.4, Vector3.UP * 2.0)
			return
		if col is BEAR_TRAP:
			col.take_damage(dmg, vel.normalized())
			_drop(hp + Vector3.UP * 0.2, Vector3.UP * 2.0)
			return
		if col is BOSS_PART:
			col.take_damage(dmg, vel.normalized())
			G.main.spawn_burst(hp, Color(1.0, 0.8, 0.4), 5, 3.0)
			_drop(hp - vel.normalized() * 0.4, -vel.normalized() * 4.0 + Vector3.UP * 2.0)   # back toward you, not under it
			return
		if bounces > 0:
			bounces -= 1
			vel = vel.bounce(n) * 0.85
			global_position = hp + n * 0.05
			G.play("ric", hp, -4.0, randf_range(0.8, 1.3))
			G.main.spawn_burst(hp, Color(1.0, 0.4, 0.9), 6, 4.0)
			return
		G.play("thunk", hp, -2.0)
		G.main.spawn_burst(hp, Color(1.0, 0.8, 0.4), 5, 3.0)
		_drop(hp + n * 0.15, n * 2.0)
		return
	global_position = to
	_orient()
	if life > 2.5 or global_position.y < -20.0:
		_lost()


func _orient() -> void:
	if vel.length() < 0.1:
		return
	var dir := vel.normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	look_at(global_position + dir, up)


func _drop(pos: Vector3, v: Vector3) -> void:
	G.main.spawn_bullet_pickup(pos, v)
	queue_free()


func _lost() -> void:
	var p = G.player
	var pos: Vector3 = p.safe_pos + Vector3(randf_range(-1.5, 1.5), 1.5, randf_range(-1.5, 1.5))
	G.main.spawn_bullet_pickup(pos, Vector3.ZERO)
	G.main.hud.flash_msg("a rat brought your bullet back. weird.")
	queue_free()
