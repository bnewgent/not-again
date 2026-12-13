extends StaticBody3D
## A bear trap lying open on the floor. Rusty and dark when you're sober, easy to miss;
## the jaws light up when you're high. Step in it and it bites and holds you, till you
## look down and hit it with the bat, or it lets go by itself.
## Rats and roaches set it off too, and it kills them. Shoot it to snap it shut safely.

const HOLD := 2.5
const DAMAGE := 25.0
const REACH := 0.42

var shut := false
var jaws: Array = []     # [pivot, side]
var close_t := 0.0
var glow: StandardMaterial3D


func _ready() -> void:
	collision_layer = 4      # bullets hit it, nothing walks into it
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.7, 0.12, 0.7)
	cs.shape = sh
	cs.position.y = 0.06
	add_child(cs)
	var iron := G.neon_mat(Color(0.2, 0.15, 0.12), Color(1.0, 0.25, 0.35), 9.0, 0.0, 0.6, 0.9, 0.55, 0.6)
	glow = StandardMaterial3D.new()     # the teeth: dull steel sober, burning when you're high
	glow.albedo_color = Color(0.32, 0.3, 0.28)
	glow.metallic = 0.8
	glow.roughness = 0.4
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.25, 0.5)
	glow.emission_energy_multiplier = 0.0
	var teeth := glow
	_box(Vector3(0.62, 0.03, 0.05), Vector3(0, 0.015, 0), iron, self)            # the spring bar
	_cyl(0.09, 0.025, Vector3(0, 0.02, 0), iron, self)                            # the plate you step on
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(0, 0.03, 0)
		add_child(pivot)
		# a half ring of iron with teeth along its edge, lying flat when open
		for k in 9:
			var a := PI * (k + 0.5) / 9.0
			var p := Vector3(cos(a) * 0.3, 0, side * sin(a) * 0.3)
			var seg := _box(Vector3(0.11, 0.025, 0.03), p, iron, pivot)
			seg.rotation.y = -side * a + PI * 0.5
			if k > 0 and k < 8:
				var tooth := _box(Vector3(0.025, 0.07, 0.025), p * 0.9 + Vector3(0, 0.035, 0), teeth, pivot)
				tooth.rotation.y = seg.rotation.y
		jaws.append([pivot, side])


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cyl(r: float, h: float, pos: Vector3, mat: Material, parent: Node3D) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


func _process(_delta: float) -> void:
	var high := clampf((G.fumes + G.trip) * 1.4, 0.0, 1.0)
	glow.emission_energy_multiplier = high * high * 4.0


func _physics_process(delta: float) -> void:
	if shut:
		# jaws slam up and meet in the middle
		close_t = minf(1.0, close_t + delta * 14.0)
		for j in jaws:
			j[0].rotation.x = j[1] * close_t * PI * 0.5
		if close_t >= 1.0:
			set_physics_process(false)
		return
	if G.state != "play":
		return
	var p = G.player
	if p != null and not p.dead and p.is_on_floor() and _near(p.global_position):
		snap()
		p.take_damage(DAMAGE)
		p.trap(self)
		G.main.hud.flash_msg("your leg's in a bear trap.")
		return
	for e in G.main.enemies:
		if is_instance_valid(e) and not e.dying and e.kind in [Enemy.Kind.RAT, Enemy.Kind.ROACH] and _near(e.global_position):
			snap()
			e.take_damage(500.0, Vector3.UP)
			return


func _near(at: Vector3) -> bool:
	return Vector2(at.x - global_position.x, at.z - global_position.z).length() < REACH and absf(at.y - global_position.y) < 1.0


## Shut, whoever did it. A shut trap is just scrap on the floor.
func snap() -> void:
	if shut:
		return
	shut = true
	collision_layer = 0
	G.play("chomp", global_position, 4.0, 1.4)
	G.play("stomp", global_position, 0.0, 2.2)
	G.main.spawn_burst(global_position + Vector3(0, 0.15, 0), Color(1.0, 0.8, 0.4), 6, 2.5)


## A bullet. Snaps it shut and drops where it hit.
func take_damage(_d: float, _dir: Vector3) -> void:
	snap()
