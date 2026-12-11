extends RefCounted
class_name MarmosetRig
## The marmoset's limbs. Each joint is an under-damped spring toward a target angle, so
## left alone they flop and swing like a ragdoll's. Something else works it: `snap` puts a
## joint straight into a pose with no motion in between, `twitch` jerks random joints.

## name -> {n: Node3D, ang: Vector3, vel: Vector3, target: Vector3}
var joints := {}
var stiff := 70.0     # how hard joints pull to their targets
var damp := 4.0       # low: they overshoot and wobble


func add(name: String, n: Node3D) -> void:
	joints[name] = {"n": n, "ang": n.rotation, "vel": Vector3.ZERO, "target": n.rotation}


func step(dt: float) -> void:
	for j in joints.values():
		var acc: Vector3 = (j["target"] - j["ang"]) * stiff - j["vel"] * damp
		j["vel"] += acc * dt
		j["ang"] += j["vel"] * dt
		(j["n"] as Node3D).rotation = j["ang"]


## Aim joints at a pose: {joint: Vector3}. Joints it doesn't name keep their targets.
func pose(p: Dictionary, snap_it := false) -> void:
	for k in p:
		if joints.has(k):
			joints[k]["target"] = p[k]
			if snap_it:
				snap(k, p[k])


## Straight into an angle, no motion between: the possessed jerk.
func snap(name: String, ang: Vector3) -> void:
	var j: Dictionary = joints[name]
	j["ang"] = ang
	j["vel"] = Vector3.ZERO
	(j["n"] as Node3D).rotation = ang


## Jerk `count` random joints by up to `amount` radians, snapped or flung.
func twitch(count: int, amount: float, snap_it: bool) -> void:
	var names := joints.keys()
	for i in count:
		var k: String = names[randi() % names.size()]
		var j: Dictionary = joints[k]
		var off := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * amount
		if snap_it:
			snap(k, j["target"] + off)
		else:
			j["vel"] += off * 14.0


## Every joint flung at once (when it's shot).
func convulse(amount: float) -> void:
	for j in joints.values():
		j["vel"] += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * amount * 16.0
