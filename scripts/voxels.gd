extends RefCounted
## Rough shapes out of little blocks. Fill cells with balls, tubes and boxes, carve some back out, then
## build() draws the ones on the surface as one MultiMesh.

const MAT := preload("res://shaders/voxel.gdshader")
const GLOW := preload("res://shaders/voxel_glow.gdshader")

static var mat: ShaderMaterial
static var glow_mat: ShaderMaterial
static var cube: BoxMesh

var size := 0.14
var cells := {}             # Vector3i -> Color, in sRGB. alpha is how much it glows sober
var glow := {}              # Vector3i -> Color: its own neon colour when high, alpha how much it glows. see put()
var tint := Color(0, 0, 0, -1.0)   # set it (alpha = how much it glows) and what the palette calls fill gets it as their neon colour
var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()


func _init(cell: float, seed_v: int) -> void:
	size = cell
	rng.seed = seed_v
	noise.seed = seed_v
	noise.frequency = 0.11


## palette: [common colours, patch colours]. patches follow the noise, like rot does.
func _pick(c: Vector3i, palette: Array) -> Color:
	var set_i := 1 if palette.size() > 1 and noise.get_noise_3dv(Vector3(c)) > 0.22 else 0
	var list: Array = palette[set_i]
	var col: Color = list[rng.randi() % list.size()]
	var k := rng.randf_range(0.82, 1.15)
	if tint.a >= 0.0:
		var jn := rng.randf_range(0.92, 1.08)
		glow[c] = Color(minf(1.0, tint.r * jn), minf(1.0, tint.g * jn), minf(1.0, tint.b * jn), tint.a)
	return Color(col.r * k, col.g * k, col.b * k, 0.0)


func ball(at: Vector3, r: Vector3, palette: Array, lumpy := 0.0) -> void:
	var lo := Vector3i(((at - r * 1.2) / size).floor())
	var hi := Vector3i(((at + r * 1.2) / size).ceil())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var c := Vector3i(x, y, z)
				var d := ((Vector3(c) * size - at) / r).length()
				if lumpy > 0.0 and d > 0.7 and d < 1.3:
					d += noise.get_noise_3dv(Vector3(c) * 1.7) * lumpy
				if d < 1.0:
					cells[c] = _pick(c, palette)


## Along a line of points, r0 thick at the start and r1 at the end.
func tube(points: Array, r0: float, r1: float, palette: Array) -> void:
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var n := maxi(1, ceili(a.distance_to(b) / (size * 0.6)))
		for k in n + 1:
			var f := (i + float(k) / n) / (points.size() - 1)
			ball(a.lerp(b, float(k) / n), Vector3.ONE * maxf(lerpf(r0, r1, f), size * 0.51), palette)


func carve(at: Vector3, r: Vector3) -> void:
	var lo := Vector3i(((at - r) / size).floor())
	var hi := Vector3i(((at + r) / size).ceil())
	var n := hi - lo + Vector3i.ONE
	if n.x * n.y * n.z > cells.size():
		for c in cells.keys():
			if ((Vector3(c) * size - at) / r).length() < 1.0:
				cells.erase(c)
		return
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var c := Vector3i(x, y, z)
				if cells.has(c) and ((Vector3(c) * size - at) / r).length() < 1.0:
					cells.erase(c)


## Recolour what's already there.
func paint(at: Vector3, r: Vector3, palette: Array) -> void:
	var lo := Vector3i(((at - r) / size).floor())
	var hi := Vector3i(((at + r) / size).ceil())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var c := Vector3i(x, y, z)
				if cells.has(c) and ((Vector3(c) * size - at) / r).length() < 1.0:
					cells[c] = _pick(c, palette)


## A solid box, half its size each way from at.
func box(at: Vector3, half: Vector3, palette: Array) -> void:
	var lo := Vector3i(((at - half) / size).floor())
	var hi := Vector3i(((at + half) / size).ceil())
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var d := (Vector3(x, y, z) * size - at).abs()
				if d.x <= half.x and d.y <= half.y and d.z <= half.z:
					cells[Vector3i(x, y, z)] = _pick(Vector3i(x, y, z), palette)


## Points along a line, and how thick it is at each.
func _along(points: Array, r0: float, r1: float) -> Array:
	var out := []
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var n := maxi(1, ceili(a.distance_to(b) / (size * 0.6)))
		for k in n + 1:
			var f := (i + float(k) / n) / (points.size() - 1)
			out.append([a.lerp(b, float(k) / n), maxf(lerpf(r0, r1, f), size * 0.51)])
	return out


## A groove: like tube, but taking blocks away.
func carve_tube(points: Array, r0: float, r1: float) -> void:
	for q in _along(points, r0, r1):
		carve(q[0], Vector3.ONE * q[1])


## A stripe: like tube, but only recolouring.
func paint_tube(points: Array, r0: float, r1: float, palette: Array) -> void:
	for q in _along(points, r0, r1):
		paint(q[0], Vector3.ONE * q[1], palette)


## Knock random surface blocks out, so it looks chewed.
func rot(amount: float) -> void:
	for c in cells.keys():
		if rng.randf() < amount and _open(c):
			cells.erase(c)


func _open(c: Vector3i) -> bool:
	for d in [Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
		if not cells.has(c + d):
			return true
	return false


## One block with its own colours: real is sober, neon is high, g how much it glows from inside then.
## A grid with any of these draws with the glow shader, every block from its neon colour.
func put(c: Vector3i, real: Color, neon: Color, g: float) -> void:
	var j := rng.randf_range(0.92, 1.06)
	var jn := rng.randf_range(0.95, 1.05)
	cells[c] = Color(real.r * j, real.g * j, real.b * j, 0.0)
	glow[c] = Color(minf(1.0, neon.r * jn), minf(1.0, neon.g * jn), minf(1.0, neon.b * jn), g)


func build(parent: Node3D) -> MultiMeshInstance3D:
	if mat == null:
		mat = ShaderMaterial.new()
		mat.shader = MAT
		glow_mat = ShaderMaterial.new()
		glow_mat.shader = GLOW
		cube = BoxMesh.new()
		cube.size = Vector3.ONE
	var show: Array = cells.keys().filter(_open)
	var glowing := not glow.is_empty()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = glowing
	mm.mesh = cube
	mm.instance_count = show.size()
	for i in show.size():
		var s := size * rng.randf_range(0.98, 1.14)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(show[i]) * size))
		mm.set_instance_color(i, cells[show[i]].srgb_to_linear())
		if glowing:
			var n: Color = glow.get(show[i], Color(0.5, 0.5, 0.5, 0.0))
			var lin := n.srgb_to_linear()
			mm.set_instance_custom_data(i, Color(lin.r, lin.g, lin.b, n.a))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = glow_mat if glowing else mat
	parent.add_child(mi)
	return mi
