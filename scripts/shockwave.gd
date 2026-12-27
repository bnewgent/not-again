extends Node3D
## A ripple in the floor from a stomp, running out to the walls. Jump it.

const SPEED := 9.0
const DMG := 20.0
const THICK := 0.45

var r := 1.5
var reach := 34.0
var hit := false
var tm: TorusMesh


func _ready() -> void:
	add_to_group("shockwaves")
	var mi := MeshInstance3D.new()
	tm = TorusMesh.new()
	tm.rings = 48
	tm.ring_segments = 6
	mi.mesh = tm
	mi.scale.y = 0.9
	mi.material_override = G.neon_mat(Color(0.42, 0.32, 0.22), Color(1.0, 0.45, 0.1), 3.0, 0.4, 0.0, 1.0, 1.0)
	add_child(mi)
	_size()


func _size() -> void:
	tm.inner_radius = r - THICK * 0.5
	tm.outer_radius = r + THICK * 0.5


func _physics_process(delta: float) -> void:
	if G.state != "play":
		return
	r += SPEED * delta * G.enemy_time_scale()
	_size()
	var p = G.player
	var to := Vector3(p.global_position.x - global_position.x, 0, p.global_position.z - global_position.z)
	if not hit and absf(to.length() - r) < THICK * 0.5 + 0.25 and p.global_position.y < 0.3:
		hit = true
		p.take_damage(DMG)
		p.velocity += to.normalized() * 6.0 + Vector3(0, 4.5, 0)
		G.play("thunk", p.global_position, 2.0, 0.8)
	if r > reach:
		queue_free()
