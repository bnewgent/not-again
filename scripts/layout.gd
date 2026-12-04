extends RefCounted
## Floor plan: one unbroken chain of rooms joined by twisting halls, on a 1 m tile grid.
## No branches and no loops, so walking to the exit takes you through every room.

const HALL := 3             # hall width in tiles
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

# [weight, min width, max width, min depth, max depth]
const TYPES := {
	"closet": [2.0, 5, 6, 5, 7],
	"split": [3.5, 8, 11, 10, 14],     # walls jut in from alternate sides
	"pillars": [2.0, 11, 14, 11, 14],  # thick floor-to-ceiling blocks
	"open": [2.5, 11, 16, 11, 16],
}

var rng: RandomNumberGenerator
var theme := ""
var tile := {}              # Vector2i -> area index, for every walkable tile
var rect_id := {}           # Vector2i -> which rect carved it
var rects := 0
var areas: Array = []       # in walking order. see _area()
var nav := AStarGrid2D.new()
var path: Array[Vector2i] = []
var lane := {}              # tiles near the route: furniture stays off these
var walls: Array = []       # {area, mid, along, n, len, h}
var lintels: Array = []     # {mid, along, len, y0, y1}

# where the next piece attaches: direction, first tile along it, low side tile, width
var cd := Vector2i(0, -1)
var cp := 0
var cl := 0
var cw := HALL


func generate(p_rng: RandomNumberGenerator, p_theme: String, n_rooms: int) -> bool:
	rng = p_rng
	theme = p_theme
	for attempt in 40:
		if _try(n_rooms):
			_alcoves()
			for a in areas:
				_carve(a)
			_make_nav()
			if not path.is_empty():
				_make_walls()
				return true
	return false


func _area(type: String, h: float) -> Dictionary:
	return {"type": type, "rects": [], "alcoves": [], "h": h, "main": Rect2i(), "in": Vector2i.ZERO, "out": Vector2i.ZERO, "in_l": 0}


func _try(n_rooms: int) -> bool:
	tile.clear()
	rect_id.clear()
	areas.clear()
	rects = 0
	var start := _area("start", _height("start"))
	start["main"] = Rect2i(-5, -7, 10, 14)
	_put(start, start["main"])
	areas.append(start)
	for tries in 250:
		var made := (areas.size() - 1) / 2
		if made > n_rooms:
			return true
		_leave_room(areas[-1])
		if _hall() and _room("exit" if made == n_rooms else _pick(areas[-2]["type"])):
			continue
		# boxed in. clear what got placed and try again, sometimes from further back
		var keep := made * 2 + 1
		if rng.randf() < 0.3:
			keep = maxi(1, keep - 4)
		_undo(keep)
	return false


func _undo(keep: int) -> void:
	areas.resize(keep)
	rects = areas[-1]["last_rect"] + 1
	for c in tile.keys():
		if rect_id[c] >= rects:
			tile.erase(c)
			rect_id.erase(c)


func _pick(last: String) -> String:
	var total := 0.0
	for k in TYPES:
		total += TYPES[k][0] if k != last else 0.0
	var r := rng.randf() * total
	for k in TYPES:
		if k == last:
			continue
		r -= TYPES[k][0]
		if r <= 0.0:
			return k
	return "open" if last != "open" else "split"


func _height(type: String) -> float:
	match theme:
		"laundry":
			if type == "hall":
				return 2.8 if rng.randf() < 0.7 else 4.6
			return 4.2 if type == "exit" else 3.8
		"theater":
			if type == "hall":
				return [3.0, 6.0, 8.0][rng.randi() % 3]
			return 4.2 if type in ["closet", "exit"] else 7.5
	if type == "hall":
		return [2.6, 2.9, 5.5][rng.randi() % 3]
	return 4.5 if type in ["start", "exit"] else rng.randf_range(3.3, 5.0)


# ---------------------------------------------------------------- placing pieces

func _side(d: Vector2i) -> int:
	return d.x + d.y


## n tiles along d starting at p, w tiles wide starting at l.
func _strip(d: Vector2i, p: int, n: int, l: int, w: int) -> Rect2i:
	var lo := p if _side(d) > 0 else p - n + 1
	return Rect2i(lo, l, n, w) if d.x != 0 else Rect2i(l, lo, w, n)


## Free, with a tile of solid wall all round? The piece it's joined to (rect `join`) doesn't count.
func _free(r: Rect2i, join: int) -> bool:
	var g := r.grow(1)
	for x in range(g.position.x, g.end.x):
		for y in range(g.position.y, g.end.y):
			var id: int = rect_id.get(Vector2i(x, y), -1)
			if id >= 0 and (id != join or r.has_point(Vector2i(x, y))):
				return false
	return true


func _put(a: Dictionary, r: Rect2i) -> void:
	var idx := areas.find(a)
	if idx < 0:
		idx = areas.size()
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			tile[Vector2i(x, y)] = idx
			rect_id[Vector2i(x, y)] = rects
	a["rects"].append(r)
	a["last_rect"] = rects
	rects += 1


## Pick a way out of the room: straight on, or through a side wall near the far end.
func _leave_room(a: Dictionary) -> void:
	var r: Rect2i = a["main"]
	var d: Vector2i = a["in"] if a["in"] != Vector2i.ZERO else Vector2i(0, -1)
	var out := d
	if a["type"] != "split" and rng.randf() < 0.6:
		out = Vector2i(d.y, d.x) * (1 if rng.randf() < 0.5 else -1)
	a["out"] = out
	cd = out
	cw = HALL
	if theme == "laundry" and rng.randf() < 0.4:
		cw = 4   # room for a row of machines
	var lo := r.position.y if out.x != 0 else r.position.x
	var size := r.size.y if out.x != 0 else r.size.x
	var slack := size - cw
	var k := rng.randi_range(0, slack)
	if out != d:
		k = rng.randi_range(0, slack / 3)      # tiles from the far end
		if _side(d) > 0:
			k = slack - k
	cl = lo + k
	var edge := r.position if _side(out) < 0 else r.end - Vector2i.ONE
	cp = (edge.x if out.x != 0 else edge.y) + _side(out)


## 2 to 4 straights with a corner between each, so you never see through one.
func _hall() -> bool:
	var a := _area("hall", _height("hall"))
	a["in"] = cd
	var n := rng.randi_range(2, 4)
	for i in n:
		var ok := false
		for k in 14:
			var length := rng.randi_range(cw + 1, cw + 6)
			var r := _strip(cd, cp, length, cl, cw)
			if not _free(r, rects - 1):
				continue
			_put(a, r)
			var s := _side(cd)
			var e := cp + s * (length - 1)
			if i == n - 1:
				cp = e + s
			else:
				var turn := Vector2i(cd.y, cd.x) * (1 if rng.randf() < 0.5 else -1)
				var corner := mini(e, e - s * (cw - 1))
				cp = cl + cw if _side(turn) > 0 else cl - 1
				cl = corner
				cd = turn
			ok = true
			break
		if not ok:
			return false
	a["out"] = cd
	a["main"] = a["rects"][0]
	areas.append(a)
	return true


func _room(type: String) -> bool:
	var lim: Array = [1.0, 7, 8, 8, 9] if type == "exit" else TYPES[type]
	for k in 24:
		var w := rng.randi_range(lim[1], lim[2])
		var dep := rng.randi_range(lim[3], lim[4])
		var l := cl - rng.randi_range(0, w - cw)
		var r := _strip(cd, cp, dep, l, w)
		if not _free(r, rects - 1):
			continue
		var a := _area(type, _height(type))
		a["main"] = r
		a["in"] = cd
		a["in_l"] = cl - l
		_put(a, r)
		areas.append(a)
		return true
	return false


## Shallow niches off the halls. Something might be standing in one.
func _alcoves() -> void:
	for a in areas:
		if a["type"] != "hall":
			continue
		for i in a["rects"].size():
			if rng.randf() > 0.4:
				continue
			var r: Rect2i = a["rects"][i]
			var along_x := r.size.x > r.size.y
			var d := (Vector2i(0, 1) if along_x else Vector2i(1, 0)) * (1 if rng.randf() < 0.5 else -1)
			var lo := r.position.x if along_x else r.position.y
			var length := r.size.x if along_x else r.size.y
			var w := rng.randi_range(2, 3)
			var edge := r.position if _side(d) < 0 else r.end - Vector2i.ONE
			var p := (edge.y if along_x else edge.x) + _side(d)
			var n := _strip(d, p, rng.randi_range(2, 3), lo + rng.randi_range(0, length - w), w)
			if _free(n, rect_id[r.position]):
				_put(a, n)
				a["rects"].pop_back()
				a["alcoves"].append(n)


func _block(r: Rect2i) -> void:
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			tile.erase(Vector2i(x, y))


## Floor-to-ceiling walls inside a room.
func _carve(a: Dictionary) -> void:
	var r: Rect2i = a["main"]
	var d: Vector2i = a["in"]
	if a["type"] == "split":
		var w := r.size.y if d.x != 0 else r.size.x
		var dep := r.size.x if d.x != 0 else r.size.y
		var lat := r.position.y if d.x != 0 else r.position.x
		var first := r.position if _side(d) > 0 else r.end - Vector2i.ONE
		var p0 := first.x if d.x != 0 else first.y
		var gap_low: bool = a["in_l"] + cw * 0.5 > w * 0.5   # opposite where you come in
		var k := 3
		while k <= dep - 4:
			var gap := 3 if rng.randf() < 0.75 else 2
			_block(_strip(d, p0 + _side(d) * k, 1, lat + (gap if gap_low else 0), w - gap))
			gap_low = not gap_low
			k += rng.randi_range(4, 5)
	elif a["type"] == "pillars":
		var x := 3
		while x + 2 <= r.size.x - 2:
			var y := 3
			while y + 2 <= r.size.y - 2:
				if rng.randf() < 0.85:
					var s := Vector2i(rng.randi_range(1, 3), rng.randi_range(2, 3))
					if rng.randf() < 0.35:   # some run long, so the aisles aren't a neat grid
						s = Vector2i(3, 1) if rng.randf() < 0.5 else Vector2i(1, 3)
					s = s.min(r.size - Vector2i(x, y) - Vector2i(2, 2))
					_block(Rect2i(r.position + Vector2i(x, y), s))
				y += 5
			x += 5


# ---------------------------------------------------------------- walking it

func _make_nav() -> void:
	path.clear()
	lane.clear()
	var box := Rect2i(tile.keys()[0], Vector2i.ONE)
	for c in tile:
		box = box.expand(c)
	box = box.grow(2)
	nav = AStarGrid2D.new()
	nav.region = box
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	nav.update()
	nav.fill_solid_region(box, true)
	for c in tile:
		nav.set_point_solid(c, false)
	path.assign(nav.get_id_path(Vector2i(0, 3), exit_front()))
	for c in path:
		for x in [-1, 0, 1]:
			for y in [-1, 0, 1]:
				lane[c + Vector2i(x, y)] = true


func exit_front() -> Vector2i:
	var a: Dictionary = areas[-1]
	return a["main"].get_center() - a["in"] * 2


static func at(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x), floori(p.z))


static func pos(c: Vector2i) -> Vector3:
	return Vector3(c.x + 0.5, 0.0, c.y + 0.5)


func area_at(p: Vector3) -> int:
	return tile.get(at(p), -1)


func walkable(c: Vector2i) -> bool:
	return tile.has(c) and not nav.is_point_solid(c)


## Can something `r` meters wide each side go straight from a to b? Furniture counts unless walls_only.
func clear(a: Vector3, b: Vector3, r := 0.3, walls_only := false) -> bool:
	var to := Vector3(b.x - a.x, 0, b.z - a.z)
	var n := maxi(1, ceili(to.length() / 0.3))
	var side := to.normalized().cross(Vector3.UP) * r
	for i in n + 1:
		var p := a + to * (float(i) / n)
		for q in [p + side, p - side]:
			var c := at(q)
			if not (tile.has(c) if walls_only else walkable(c)):
				return false
	return true


## Next point to head for on the way from a to b.
func step_toward(a: Vector3, b: Vector3) -> Vector3:
	if clear(a, b):
		return b
	var ca := at(a)
	var cb := at(b)
	if not nav.region.has_point(ca) or not nav.region.has_point(cb):
		return b
	var ids := nav.get_id_path(ca, cb, true)
	if ids.size() < 2:
		return b
	var best := 1
	for i in range(2, mini(ids.size(), 12)):
		if not clear(a, pos(ids[i])):
			break
		best = i
	return pos(ids[best])


# ---------------------------------------------------------------- walls

func _make_walls() -> void:
	walls.clear()
	lintels.clear()
	for d in DIRS:
		var runs := {}       # wall line -> sorted tiles along it
		for c in tile:
			var n: Vector2i = c + d
			var other: int = tile.get(n, -1)
			if other >= 0 and areas[other]["h"] >= areas[tile[c]]["h"]:
				continue
			# [line, area, neighbour] so a run never mixes two heights
			var key := Vector3i(c.x if d.x != 0 else c.y, tile[c], other)
			if not runs.has(key):
				runs[key] = []
			runs[key].append(c.y if d.x != 0 else c.x)
		for key in runs:
			var t: Array = runs[key]
			t.sort()
			var from := 0
			for i in t.size():
				if i + 1 < t.size() and t[i + 1] == t[i] + 1:
					continue
				_run(d, key, t[from], t[i] + 1)
				from = i + 1


func _run(d: Vector2i, key: Vector3i, lo: int, hi: int) -> void:
	var line := key.x + (1.0 if _side(d) > 0 else 0.0)
	var mid := (lo + hi) * 0.5
	var m := Vector3(line, 0, mid) if d.x != 0 else Vector3(mid, 0, line)
	var along := Vector3(0, 0, 1) if d.x != 0 else Vector3(1, 0, 0)
	var h: float = areas[key.y]["h"]
	if key.z >= 0:
		lintels.append({"mid": m, "along": along, "n": Vector3(-d.x, 0, -d.y), "len": float(hi - lo), "y0": areas[key.z]["h"], "y1": h, "area": key.y})
	else:
		walls.append({"area": key.y, "mid": m, "along": along, "n": Vector3(-d.x, 0, -d.y), "len": float(hi - lo), "h": h})
