extends Node3D
## Spores hanging in the air after a mushroom is hit in the cap or killed. Breathe it and you trip.

const LIFE := 6.0
const REACH := 2.4
const DOSE := 0.13          # trip per second while you stand in it

var col := Color(1, 1, 1)
var t := 0.0
var puffs: Array = []       # [mesh, drift]
var mat := StandardMaterial3D.new()


func _ready() -> void:
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	mat.emission_enabled = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.proximity_fade_enabled = true
	mat.proximity_fade_distance = 0.6
	var soft := Gradient.new()
	soft.set_color(0, Color(1, 1, 1, 1))
	soft.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = soft
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	mat.albedo_texture = tex
	mat.emission_texture = tex
	mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	var sm := QuadMesh.new()
	sm.size = Vector2(2.0, 2.0)
	for i in 18:
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		puffs.append([mi, Vector3(randf_range(-1, 1), randf_range(-0.45, 0.35), randf_range(-1, 1)) * 1.7, randf_range(0.6, 1.3)])


func _process(delta: float) -> void:
	if G.state != "play":
		return
	t += delta
	var k := 1.0 - exp(-t * 2.2)
	for p in puffs:
		p[0].position = p[1] * k
		p[0].scale = Vector3.ONE * (0.25 + k * p[2])
	var high := clampf((G.fumes + G.trip) * 1.3, 0.0, 1.0)
	var fade := clampf((LIFE - t) / 2.0, 0.0, 1.0)
	var c := Color(0.62, 0.55, 0.36).lerp(col, high)
	# dim coloured smoke, not a lamp: there are 18 puffs on top of each other, so whatever one of them
	# gives off, the middle of the cloud gives off many times over
	c = c.lerp(col * 0.45, high)
	c.a = lerpf(0.3, 0.22, high) * fade
	mat.albedo_color = c
	mat.emission = col
	mat.emission_energy_multiplier = high * 0.25
	var d: float = global_position.distance_to(G.player.global_position + Vector3(0, 1.2, 0))
	if d < REACH and t < LIFE - 1.0 and not G.player.dead:
		if G.trip < 0.05:
			G.main.hud.flash_msg("you're breathing spores. move.")
		G.trip = minf(1.0, G.trip + DOSE * delta)
	if t > LIFE:
		queue_free()

