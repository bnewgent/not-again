extends AnimatableBody3D
## One shootable piece of the boss. Weak parts have hp, the shell just stops bullets.

var boss
var weak := false
var kind := "shell"      # shell, cap, eye
var hp := 0.0
var max_hp := 0.0
var radius := 1.0
var flash := 0.0
var vis: Node3D          # what breaks off
var geo: Array = []      # meshes that flash when hit


func _init() -> void:
	sync_to_physics = false
	collision_layer = 4
	collision_mask = 0


func add_sphere(r: float, pos := Vector3.ZERO) -> void:
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = r
	cs.shape = sh
	cs.position = pos
	add_child(cs)
	radius = r


func take_damage(d: float, _dir: Vector3) -> void:
	boss.part_hit(self, d)
