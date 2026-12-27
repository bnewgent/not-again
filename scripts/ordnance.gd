extends Node3D
## What the war elephant fires: "rocket" (at you, bending a little), "javelin" (up to the roof,
## then down on the mark) and "shell" (the cannon: fast, dead straight).

var kind := "rocket"
var vel := Vector3.ZERO
var mark := Vector3.ZERO    # javelins: where it's coming down
var offset := Vector3.ZERO
var arena := Vector3.ZERO
var life := 0.0
var ring: MeshInstance3D


func _ready() -> void:
	match kind:
		"shell":
			_capsule(0.11, 0.55, G.emat(Color(1.0, 0.5, 0.15), 4.0))
			_light(Color(1.0, 0.5, 0.2), 2.0, 6.0)
		"rocket", "javelin":
			var dull := StandardMaterial3D.new()
			dull.albedo_color = Color(0.45, 0.42, 0.36)
			_capsule(0.09, 0.6, dull)
			var fire := _capsule(0.07, 0.4, G.emat(Color(1.0, 0.55, 0.15), 6.0))
			fire.position.z = 0.4
			_light(Color(1.0, 0.5, 0.2), 1.5, 5.0)
			if kind == "rocket":
				return
			# where it's coming down
			ring = MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 1.55
			tm.outer_radius = 1.75
			tm.rings = 24
			tm.ring_segments = 4
			ring.mesh = tm
			ring.scale.y = 0.15
			ring.material_override = G.emat(Color(1.0, 0.12, 0.05), 2.5)
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			G.main.world.add_child(ring)
			ring.global_position = mark + Vector3(0, 0.05, 0)


func _capsule(r: float, h: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = h
	cm.radial_segments = 8
	cm.rings = 2
	mi.mesh = cm
	mi.rotation.x = PI * 0.5
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _light(col: Color, energy: float, reach: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	add_child(l)


func _face(dir: Vector3) -> void:
	if dir.length() > 0.01:
		look_at(global_position + dir, Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.RIGHT)


func _physics_process(delta: float) -> void:
	if G.state != "play":
		return
	var dt := delta * G.enemy_time_scale()
	life += dt
	if kind == "javelin":
		_javelin(dt)
		return
	if kind == "rocket" and life < 0.9:
		var want: Vector3 = (G.player.global_position + Vector3(0, 0.7, 0) - global_position).normalized()
		var now := vel.normalized()
		var off := now.angle_to(want)
		if off > 0.001 and off < 1.2:
			vel = now.slerp(want, minf(1.0, 0.7 * dt / off)) * vel.length()
	_face(vel)
	var to := global_position + vel * dt
	var q := PhysicsRayQueryParameters3D.create(global_position, to, 1 | 2 | 16)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		global_position = to
		if life > 3.0:
			queue_free()
		return
	if kind == "shell":
		blast(hit["position"], 2.6, 30.0)
	else:
		blast(hit["position"], 1.8, 18.0)
	queue_free()


## Up, over, down. The ring keeps up with you (nearly) until it commits.
const RISE := 0.6
const COMMIT := 1.25
const LAND := 1.8

func _javelin(dt: float) -> void:
	var was := global_position
	if life < COMMIT:
		var edge: float = G.level.arena_half - 1.0
		var want: Vector3 = G.player.global_position + offset
		want = Vector3(clampf(want.x, arena.x - edge, arena.x + edge), 0, clampf(want.z, arena.z - edge, arena.z + edge))
		mark = mark.move_toward(want, 5.0 * dt)
	var roof: float = G.level.H - 0.7
	if life < RISE:
		global_position.y = lerpf(global_position.y, roof, minf(1.0, dt * 7.0))
	elif life < COMMIT:
		global_position = global_position.lerp(Vector3(mark.x, roof, mark.z), minf(1.0, dt * 9.0))
	else:
		var k := clampf((life - COMMIT) / (LAND - COMMIT), 0.0, 1.0)
		global_position = Vector3(mark.x, lerpf(roof, 0.1, k * k), mark.z)
	_face(global_position - was)
	ring.global_position = mark + Vector3(0, 0.05, 0)
	var tight := 1.0 if life > COMMIT else 1.25
	ring.scale = Vector3(tight, 0.15, tight)
	if life >= LAND:
		blast(mark, 1.9, 20.0)
		queue_free()


func _exit_tree() -> void:
	if ring != null and is_instance_valid(ring):
		ring.queue_free()


static func blast(at: Vector3, r: float, dmg: float) -> void:
	G.play("boom", at, 5.0, randf_range(0.9, 1.15))
	G.main.shake(0.45)
	G.main.spawn_burst(at + Vector3(0, 0.2, 0), Color(1.0, 0.5, 0.15), 26, 8.0)
	G.main.spawn_burst(at + Vector3(0, 0.2, 0), Color(0.2, 0.17, 0.14), 16, 5.0)
	var p = G.player
	var d: Vector3 = p.global_position + Vector3(0, 0.8, 0) - at
	if d.length() < r:
		p.take_damage(dmg * (1.0 - 0.5 * d.length() / r))
		p.velocity += Vector3(d.x, 0, d.z).normalized() * 6.0 + Vector3(0, 2.0, 0)
	G.level.smash_pillars(at, r * 0.6)
