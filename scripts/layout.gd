extends RefCounted
## Floor plan: one unbroken chain of rooms on a 1 m tile grid, joined by doorways or winding halls.
## No branches and no loops, so walking to the exit takes you through every room.
## Each theme has its own mix of rooms and its own way of filling them.

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

# halls: chance that two rooms are joined by a winding hall instead of a plain doorway
# rooms: [weight, min width, max width, min depth, max depth, grows on later floors]
const THEMES := {
	"basement": {"halls": 0.45, "bends": [1, 2], "width": [3, 3], "rooms": {
		"closet": [0.8, 5, 7, 5, 7, false],
		"cellar": [3.0, 11, 16, 11, 16, true],      # broken walls and heaps of crates
		"piers": [1.8, 12, 16, 12, 16, true],       # thick foundation blocks
		"storage": [2.0, 10, 14, 12, 17, true],     # rows of shelving
		"split": [1.0, 8, 11, 10, 14, false],       # walls jut in from alternate sides
	}},
	"laundry": {"halls": 0.2, "bends": [1, 1], "width": [3, 5], "rooms": {
		"closet": [0.7, 6, 8, 5, 8, false],
		"aisles": [4.0, 14, 20, 14, 20, true],      # islands of machines, like a supermarket
		"plaza": [2.2, 15, 20, 13, 18, true],       # wide open, columns, side rooms
	}},
	# a carnival, closed, at night: tent canvas for walls and nothing overhead
	"carnival": {"halls": 0.5, "bends": [1, 2], "width": [3, 4], "rooms": {
		"closet": [0.6, 5, 7, 5, 7, false],         # behind a ticket booth, the porta-potties
		"midway": [3.0, 10, 13, 16, 22, true],      # game stalls down both sides, string lights over
		"carousel": [1.6, 15, 18, 15, 18, true],    # the merry-go-round, turning, nobody on it
		"bigtop": [1.4, 16, 20, 16, 20, true],      # under the big tent: the ring, bleachers, a spotlight
		"lot": [1.6, 13, 18, 13, 18, true],         # open ground, carts and hay, the ferris wheel over the fence
	}},
	# an old house, shut up for years: narrow halls, rooms off them, everything under dust sheets
	"house": {"halls": 0.55, "bends": [1, 2], "width": [2, 3], "rooms": {
		"closet": [0.7, 5, 7, 5, 7, false],         # a pantry, a box room
		"parlor": [2.6, 11, 15, 11, 15, true],      # sheeted chairs and a sofa, the fireplace, the clock
		"dining": [2.0, 10, 13, 13, 17, true],      # a long table laid for a dinner nobody ate
		"library": [2.0, 12, 16, 12, 16, true],     # rows of bookcases you can't see past
		"bedroom": [1.6, 10, 13, 10, 13, true],     # the four-poster, the wardrobe, the rocking chair
	}},
	# 3 a.m. at a club nobody remembers going to. one big dance floor or two, a bar, booths
	"club": {"halls": 0.35, "bends": [1, 2], "width": [3, 4], "rooms": {
		"closet": [0.6, 5, 7, 5, 7, false],         # coat check, the toilets
		"dancefloor": [3.0, 16, 22, 16, 22, true],  # LED floor, mirror ball, lights on trusses, a DJ stage
		"bar": [2.0, 14, 18, 10, 14, true],         # a long bar, the bottles lit from behind
		"lounge": [1.6, 12, 16, 12, 16, true],      # velvet booths, candles, red light
	}},
	"theater": {"halls": 0.4, "bends": [1, 2], "width": [3, 4], "rooms": {
		"closet": [0.5, 5, 7, 6, 8, false],
		"auditorium": [3.5, 16, 22, 17, 22, true],  # seats, screen, curtained bays
		"lobby": [2.0, 14, 20, 11, 15, true],       # counters and columns
		"backstage": [2.5, 13, 17, 13, 18, true],   # a mess of painted scenery
	}},
	# walls are thicket, there is no ceiling. trails wind between clearings
	"woods": {"halls": 0.6, "bends": [1, 2], "width": [3, 4], "rooms": {
		"hollow": [0.6, 6, 8, 6, 8, false],
		"clearing": [1.6, 12, 16, 12, 16, true],    # open, a few trunks, a fallen log
		"grove": [3.0, 13, 18, 13, 18, true],       # trunks everywhere, bushes between
		"thicket": [2.0, 11, 15, 12, 16, true],     # brush you can't see through, bays
		"creek": [1.4, 13, 18, 12, 16, true],       # a stream across it, logs to go round
		"fungal": [1.2, 14, 18, 14, 18, true],      # pale mushrooms as tall as the trees
	}},
	# daylight, what gets through the canopy. green walls, trails hacked between them
	"jungle": {"halls": 0.5, "bends": [1, 2], "width": [3, 4], "rooms": {
		"nook": [0.6, 6, 8, 6, 8, false],
		"kapok": [2.4, 14, 18, 14, 18, true],       # a few enormous trees, roots like walls
		"bamboo": [2.2, 12, 16, 12, 16, true],      # stands of cane: you can see through, and shoot through, in slivers
		"ruins": [2.4, 14, 18, 14, 18, true],       # broken walls and pillars round a big stone head
		"swamp": [1.8, 14, 18, 13, 17, true],       # still water, rotten logs, roots
		"palms": [1.6, 13, 17, 13, 17, true],       # thin trunks, deep undergrowth
	}},
	"escher": {"halls": 0.4, "bends": [1, 2], "width": [3, 4], "once": ["penrose"], "rooms": {
		"closet": [0.6, 5, 7, 5, 7, false],
		"relativity": [3.0, 13, 17, 13, 17, true],  # tall, with staircases on the floor, the walls and the ceiling
		"mirror": [2.0, 11, 15, 11, 15, true],      # the ceiling is the same room again, upside down
		"penrose": [1.4, 12, 14, 12, 14, false],    # a stair tower that climbs out through the ceiling and never stops
	}},
}
const WOODS_H := 9.0
const JUNGLE_H := 10.0
const CARNIVAL_H := 5.0

var rng: RandomNumberGenerator
var theme := ""
var floor_num := 1
var tile := {}              # Vector2i -> area index, for every tile with floor
var rect_id := {}           # Vector2i -> which rect carved it
var rects := 0
var areas: Array = []       # in walking order: room, link, room, link, ... see _area()
var islands: Array = []     # {area, rect, kind}: furniture you walk around
var isl := {}               # tiles an island stands on
var nav := AStarGrid2D.new()
var path: Array[Vector2i] = []
var lane := {}              # tiles near the route: loose furniture stays off these
var walls: Array = []       # {area, mid, along, n, len, h}
var lintels: Array = []     # {mid, along, len, y0, y1}
var visible_from: Array = []  # per area, the set of areas you could see from inside it

# where the next piece attaches: direction, first tile along it, low side tile, width
var cd := Vector2i(0, -1)
var cp := 0
var cl := 0
var cw := 3


func generate(p_rng: RandomNumberGenerator, p_theme: String, p_floor: int) -> bool:
	rng = p_rng
	theme = p_theme
	floor_num = p_floor
	var n_rooms := mini(5 + ceili(floor_num * 0.5), 9)
	for attempt in 40:
		if not _try(n_rooms):
			continue
		for a in areas:
			if a["type"] == "hall":
				_niches(a)
			elif not a["type"] in ["door", "start", "exit", "closet", "hollow"]:
				_side_rooms(a)
		islands.clear()
		isl.clear()
		for a in areas:
			_fill(a)
		_make_nav()
		if not path.is_empty():
			_make_walls()
			_make_sight()
			return true
	return false


func _area(type: String, h: float) -> Dictionary:
	return {"id": areas.size(), "type": type, "rects": [], "alcoves": [], "pockets": [], "h": h, "main": Rect2i(), "in": Vector2i.ZERO, "out": Vector2i.ZERO, "in_l": 0, "last_rect": 0}


func is_link(i: int) -> bool:
	return i % 2 == 1


func _try(n_rooms: int) -> bool:
	tile.clear()
	rect_id.clear()
	areas.clear()
	rects = 0
	var start := _area("start", _height("start"))
	start["main"] = Rect2i(-5, -7, 10, 14)
	_put(start, start["main"])
	areas.append(start)
	for tries in 400:
		var made := (areas.size() - 1) / 2
		if made > n_rooms:
			return true
		_leave_room(areas[-1])
		var hall: bool = made == 0 or rng.randf() < THEMES[theme]["halls"]
		if _link(hall) and _room("exit" if made == n_rooms else _pick(areas[-2]["type"])):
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
	var types: Dictionary = THEMES[theme]["rooms"]
	var skip := [last]
	for k in THEMES[theme].get("once", []):
		if areas.any(func(a): return a["type"] == k):
			skip.append(k)
	var total := 0.0
	for k in types:
		total += types[k][0] if not k in skip else 0.0
	var r := rng.randf() * total
	for k in types:
		if k in skip:
			continue
		r -= types[k][0]
		if r <= 0.0:
			return k
	return types.keys()[1]


func _height(type: String) -> float:
	match theme:
		"woods":
			return WOODS_H   # all one height, so no lintels: it's open sky
		"jungle":
			return JUNGLE_H
		"laundry":
			if type == "hall":
				return 2.8
			return {"door": 2.6, "exit": 4.2, "aisles": 4.4, "plaza": 5.0}.get(type, 3.6)
		"carnival":
			return CARNIVAL_H   # open sky, so all one height: no lintels
		"house":
			if type == "hall":
				return 2.7
			return {"door": 2.4, "start": 3.8, "exit": 3.8, "closet": 2.7, "parlor": 3.8, "dining": 3.6,
					"library": 4.2, "bedroom": 3.3}.get(type, 3.4)
		"club":
			if type == "hall":
				return 2.8
			return {"door": 2.6, "exit": 4.2, "closet": 3.0, "dancefloor": 7.5, "bar": 4.2, "lounge": 3.6}.get(type, 3.8)
		"theater":
			if type == "hall":
				return [3.0, 6.0, 8.0][rng.randi() % 3]
			return {"door": 3.0, "exit": 4.2, "closet": 4.0, "lobby": 5.5, "auditorium": 9.0}.get(type, 7.0)
		"escher":
			# tall, so a wall is somewhere worth walking
			if type == "hall":
				return [3.2, 3.6, 4.5][rng.randi() % 3]
			return {"door": 3.0, "start": 6.0, "exit": 6.0, "closet": 4.0, "relativity": 10.0, "mirror": 6.5, "penrose": 6.0}.get(type, 6.0)
	if type == "hall":
		return [2.6, 2.9, 5.5][rng.randi() % 3]
	if type == "door":
		return 2.4
	return 4.5 if type in ["start", "exit"] else rng.randf_range(3.2, 4.6)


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


func _put(a: Dictionary, r: Rect2i, extra := false) -> void:
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			tile[Vector2i(x, y)] = a["id"]
			rect_id[Vector2i(x, y)] = rects
	a["alcoves" if extra else "rects"].append(r)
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
	var ws: Array = THEMES[theme]["width"]
	cw = rng.randi_range(ws[0], ws[1])
	var lo := r.position.y if out.x != 0 else r.position.x
	var size := r.size.y if out.x != 0 else r.size.x
	cw = mini(cw, size)
	var slack := size - cw
	var k := rng.randi_range(0, slack)
	if out != d:
		k = rng.randi_range(0, slack / 3)      # tiles from the far end
		if _side(d) > 0:
			k = slack - k
	cl = lo + k
	var edge := r.position if _side(out) < 0 else r.end - Vector2i.ONE
	cp = (edge.x if out.x != 0 else edge.y) + _side(out)


## A plain doorway through a thick wall, or a hall with corners so you never see through it.
func _link(hall: bool) -> bool:
	var a := _area("hall" if hall else "door", _height("hall" if hall else "door"))
	a["in"] = cd
	var bends: Array = THEMES[theme]["bends"]
	if hall:
		cw = mini(cw, 4)
	var n := rng.randi_range(bends[0], bends[1]) + 1 if hall else 1
	for i in n:
		var ok := false
		for k in 14:
			var length := rng.randi_range(cw + 1, cw + (8 if theme == "theater" else 5)) if hall else 2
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
	var lim: Array = [1.0, 7, 8, 8, 9, false] if type == "exit" else THEMES[theme]["rooms"][type]
	var grow := mini(floor_num - 1, 8) if lim[5] else 0
	for k in 24:
		var w := maxi(cw, rng.randi_range(lim[1] + grow / 3, lim[2] + grow))
		var dep := rng.randi_range(lim[3] + grow / 3, lim[4] + grow)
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
func _niches(a: Dictionary) -> void:
	for r in a["rects"]:
		if rng.randf() < (0.2 if theme in ["woods", "jungle"] else 0.4):
			var b := _bump(r, 2, 3, 2, 3)
			if _free(b, rect_id[r.position]):
				_put(a, b, true)


## Recesses that break up a room's outline, and now and then a little side room with a narrow
## mouth. Every side room gets something in it (see level.gd _pockets), so none is a dead end
## for nothing. The woods and the jungle get no side rooms at all, just a ragged edge.
func _side_rooms(a: Dictionary) -> void:
	var r: Rect2i = a["main"]
	var id: int = rect_id[r.position]
	if theme in ["woods", "jungle"]:
		for k in 10:
			var b := _bump(r, 5, 9, 1, 2)   # wide and shallow: the treeline wobbles, it doesn't open up
			if _free(b, id):
				_put(a, b, true)
		return
	var want := clampi(roundi(r.get_area() / (120.0 if theme == "theater" else 90.0)), 1, 4)
	var rooms := 0
	for k in 18:
		if want <= 0:
			return
		if theme == "theater" or rooms >= 1 or rng.randf() < 0.65:   # in the cinema, anything door shaped is the way on
			var b := _bump(r, 5, 8, 2, 3)
			if _free(b, id):
				_put(a, b, true)
				want -= 1
			continue
		var neck := _bump(r, 2, 2, 1, 1)
		if not _free(neck, id):
			continue
		var d := Vector2i.ZERO
		for q in DIRS:
			if r.has_point(neck.position - q):
				d = q
		var w := rng.randi_range(4, 6)
		var lat := neck.position.y if d.x != 0 else neck.position.x
		var p := (neck.position.x if d.x != 0 else neck.position.y) + _side(d)
		var room := _strip(d, p, rng.randi_range(3, 5), lat - rng.randi_range(0, w - 2), w)
		_put(a, neck, true)
		if _free(room, rects - 1):
			_put(a, room, true)
			a["pockets"].append(room)
			rooms += 1
			want -= 1
		else:
			a["alcoves"].pop_back()
			rects -= 1
			a["last_rect"] = id
			for x in range(neck.position.x, neck.end.x):
				for y in range(neck.position.y, neck.end.y):
					tile.erase(Vector2i(x, y))
					rect_id.erase(Vector2i(x, y))


## A rect w0-w1 wide and d0-d1 deep, stuck on the outside of a random side of r.
func _bump(r: Rect2i, w0: int, w1: int, d0: int, d1: int) -> Rect2i:
	var d: Vector2i = DIRS[rng.randi() % 4]
	var size := r.size.y if d.x != 0 else r.size.x
	var w := mini(rng.randi_range(w0, w1), size)
	var lo := (r.position.y if d.x != 0 else r.position.x) + rng.randi_range(0, size - w)
	var edge := r.position if _side(d) < 0 else r.end - Vector2i.ONE
	return _strip(d, (edge.x if d.x != 0 else edge.y) + _side(d), rng.randi_range(d0, d1), lo, w)


# ---------------------------------------------------------------- filling rooms

## Is there open floor under r and for `gap` tiles around it? Two tiles all round means you can
## always get past, so nothing placed this way can seal a room.
func _open(a: Dictionary, r: Rect2i, gap := 2) -> bool:
	var g := r.grow(gap)
	for x in range(g.position.x, g.end.x):
		for y in range(g.position.y, g.end.y):
			var c := Vector2i(x, y)
			if tile.get(c, -1) != a["id"] or isl.has(c):
				return false
	return true


## Solid, floor to ceiling.
func _block(r: Rect2i) -> void:
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			tile.erase(Vector2i(x, y))


func _island(a: Dictionary, r: Rect2i, kind: String) -> void:
	islands.append({"area": a["id"], "rect": r, "kind": kind})
	for x in range(r.position.x, r.end.x):
		for y in range(r.position.y, r.end.y):
			isl[Vector2i(x, y)] = true


func _somewhere(a: Dictionary, size: Vector2i) -> Rect2i:
	var r: Rect2i = a["main"]
	var room := (r.size - size).max(Vector2i.ONE)
	return Rect2i(r.position + Vector2i(rng.randi() % room.x, rng.randi() % room.y), size)


func _turned(x: int, y: int) -> Vector2i:
	return Vector2i(x, y) if rng.randf() < 0.5 else Vector2i(y, x)


func _scatter(a: Dictionary, tries: int, kind: String, s0: Vector2i, s1: Vector2i) -> void:
	for k in tries:
		var r := _somewhere(a, _turned(rng.randi_range(s0.x, s1.x), rng.randi_range(s0.y, s1.y)))
		if _open(a, r):
			if kind == "wall":
				_block(r)
			else:
				_island(a, r, kind)


## Wall stubs, some of them L shaped.
func _ruins(a: Dictionary, tries: int) -> void:
	for k in tries:
		var s := rng.randi_range(3, 5)
		var r := _somewhere(a, Vector2i(s, s))
		if not _open(a, r):
			continue
		var h := Rect2i(r.position + Vector2i(0, rng.randi_range(0, 1) * (s - 1)), Vector2i(s, 1))
		var v := Rect2i(r.position + Vector2i(rng.randi_range(0, 1) * (s - 1), 0), Vector2i(1, s))
		var kind := rng.randi() % 3
		if kind != 1:
			_block(h)
		if kind != 0:
			_block(v)


## Walls sticking out from the sides, making bays you can't see into until you're level with them.
func _bays(a: Dictionary, tries: int) -> void:
	var r: Rect2i = a["main"]
	for k in tries:
		var d: Vector2i = DIRS[rng.randi() % 4]
		var size := r.size.y if d.x != 0 else r.size.x
		var edge := r.position if _side(d) > 0 else r.end - Vector2i.ONE
		var p := edge.x if d.x != 0 else edge.y
		var lat := (r.position.y if d.x != 0 else r.position.x) + rng.randi_range(2, size - 3)
		var j := _strip(d, p, rng.randi_range(3, 4), lat, 1)
		# the strip, the floor beside and beyond it, and solid wall behind it
		if _open(a, _strip(d, p, 6, lat - 2, 5), 0):
			var back := true
			for q in range(-2, 3):
				var c := Vector2i(p - _side(d), lat + q) if d.x != 0 else Vector2i(lat + q, p - _side(d))
				back = back and not tile.has(c)
			if back:
				_block(j)


## Straight rows of furniture with gaps to cut through, `thick` deep, `pitch` apart.
func _rows(a: Dictionary, kind: String, thick: int, pitch: int, l0: int, l1: int) -> void:
	var r: Rect2i = a["main"]
	var across := rng.randf() < 0.5
	var lines := r.size.y if across else r.size.x
	var length := r.size.x if across else r.size.y
	var y := 2 + rng.randi_range(0, 1)
	while y + thick <= lines - 2:
		var x := 2 + rng.randi_range(0, 2)
		while x < length - 4:
			var n := mini(rng.randi_range(l0, l1), length - 2 - x)
			var q := Rect2i(x, y, n, thick) if across else Rect2i(y, x, thick, n)
			q.position += r.position
			if n >= 2 and rng.randf() < 0.88 and _open(a, q):
				_island(a, q, kind)
			x += n + rng.randi_range(2, 3)
		y += pitch


func _fill(a: Dictionary) -> void:
	var r: Rect2i = a["main"]
	var big := r.get_area()
	match a["type"]:
		"split":
			_zigzag(a)
		"cellar":
			_ruins(a, big / 12)
			_scatter(a, big / 8, "crates", Vector2i(2, 2), Vector2i(2, 4))
		"piers":
			_scatter(a, big / 4, "wall", Vector2i(2, 2), Vector2i(3, 3))
			_scatter(a, 6, "crates", Vector2i(1, 2), Vector2i(2, 2))
		"storage":
			_rows(a, "shelf", 1, 4, 3, 5)
		"aisles":
			_rows(a, "washers", 2, 5, 4, 8)
		"plaza":
			_bays(a, 5)
			_scatter(a, big / 30, "wall", Vector2i(2, 2), Vector2i(2, 2))
			_scatter(a, big / 20, "washers", Vector2i(2, 3), Vector2i(2, 5))
		"auditorium":
			_bays(a, 14)
		"midway":
			_scatter(a, 2, "cart", Vector2i(2, 2), Vector2i(2, 3))
		"lot":
			_scatter(a, big / 40, "hay", Vector2i(1, 2), Vector2i(2, 2))
			_scatter(a, 2, "cart", Vector2i(2, 2), Vector2i(2, 3))
		"parlor":
			_bays(a, 3)
			_scatter(a, 2, "sofa", Vector2i(1, 2), Vector2i(1, 3))
		"dining":
			var tl := clampi(maxi(r.size.x, r.size.y) - 7, 4, 8)   # down the long way of the room
			_one(a, "table", Vector2i(2, tl) if r.size.x <= r.size.y else Vector2i(tl, 2))
		"library":
			_rows(a, "books", 1, 4, 3, 5)
		"bedroom":
			_one(a, "bed", _turned(3, 2))
		"dancefloor":
			_scatter(a, big / 110, "wall", Vector2i(1, 1), Vector2i(1, 1))   # a few pillars, the rest open
		"bar":
			_scatter(a, 3, "bar", Vector2i(1, 5), Vector2i(1, 8))
			_scatter(a, big / 60, "booth", Vector2i(2, 3), Vector2i(3, 3))
		"lounge":
			_bays(a, 4)
			_scatter(a, big / 16, "booth", Vector2i(2, 3), Vector2i(3, 3))
		"lobby":
			_scatter(a, big / 16, "counter", Vector2i(2, 4), Vector2i(2, 6))
			_scatter(a, big / 12, "wall", Vector2i(1, 1), Vector2i(2, 2))
		"backstage":
			_scatter(a, big / 9, "flat", Vector2i(1, 3), Vector2i(1, 5))
		"clearing":
			_scatter(a, big / 40, "trunk", Vector2i(1, 1), Vector2i(2, 2))
			_scatter(a, 2, "log", Vector2i(1, 4), Vector2i(1, 6))
			_scatter(a, big / 50, "bush", Vector2i(2, 2), Vector2i(2, 3))
		"grove":
			_scatter(a, big / 6, "trunk", Vector2i(1, 1), Vector2i(2, 2))
			_scatter(a, big / 30, "bush", Vector2i(2, 2), Vector2i(2, 4))
		"thicket":
			_bays(a, 6)
			_scatter(a, big / 10, "bush", Vector2i(2, 2), Vector2i(3, 5))
			_scatter(a, big / 25, "trunk", Vector2i(1, 1), Vector2i(1, 1))
		"creek":
			_creek(a)
			_scatter(a, big / 22, "trunk", Vector2i(1, 1), Vector2i(2, 2))
			_scatter(a, big / 30, "bush", Vector2i(2, 2), Vector2i(2, 3))
		"kapok":
			_scatter(a, big / 45, "kapok", Vector2i(3, 3), Vector2i(3, 3))
			_scatter(a, big / 28, "bush", Vector2i(2, 2), Vector2i(2, 3))
			_scatter(a, 1, "log", Vector2i(1, 4), Vector2i(1, 6))
		"bamboo":
			_bays(a, 4)
			_scatter(a, big / 9, "bamboo", Vector2i(1, 2), Vector2i(2, 4))
		"ruins":
			_one(a, "idol", Vector2i(3, 3))
			_scatter(a, big / 24, "ruin", Vector2i(1, 3), Vector2i(1, 5))
			_scatter(a, big / 30, "pillar", Vector2i(1, 1), Vector2i(1, 1))
			_scatter(a, big / 60, "bush", Vector2i(2, 2), Vector2i(2, 2))
		"swamp":
			_creek(a)
			_scatter(a, big / 70, "kapok", Vector2i(3, 3), Vector2i(3, 3))
			_scatter(a, big / 30, "trunk", Vector2i(1, 1), Vector2i(1, 1))
			_scatter(a, big / 40, "bush", Vector2i(2, 2), Vector2i(2, 3))
		"palms":
			_scatter(a, big / 10, "palm", Vector2i(1, 1), Vector2i(1, 1))
			_scatter(a, big / 22, "bush", Vector2i(2, 2), Vector2i(2, 4))
		"fungal":
			_scatter(a, big / 22, "giant", Vector2i(2, 2), Vector2i(3, 3))
			_scatter(a, big / 25, "trunk", Vector2i(1, 1), Vector2i(1, 1))
			_scatter(a, 2, "log", Vector2i(1, 3), Vector2i(1, 5))
		"relativity":
			_scatter(a, 2 + big / 150, "stairs", Vector2i(3, 6), Vector2i(3, 7))
		"mirror":
			_scatter(a, big / 18, "table", Vector2i(2, 2), Vector2i(2, 3))
		"penrose":
			# the stair tower stands in the middle with two tiles of floor all round it
			var tower := Rect2i(r.get_center() - Vector2i(4, 4), Vector2i(8, 8))
			if _open(a, tower):
				_island(a, tower, "tower")


## One island of this size, somewhere it doesn't block the way.
func _one(a: Dictionary, kind: String, size: Vector2i) -> void:
	for k in 12:
		var r := _somewhere(a, size)
		if _open(a, r):
			_island(a, r, kind)
			return


## A stream running across the room, the long way round from where you came in. The water is
## just floor you can wade; fallen logs lie along it to break it up.
func _creek(a: Dictionary) -> void:
	var r: Rect2i = a["main"]
	var d: Vector2i = a["in"]
	var dep := r.size.x if d.x != 0 else r.size.y
	var k := dep / 2 + rng.randi_range(-1, 1)
	var first := r.position if _side(d) > 0 else r.end - Vector2i.ONE
	var p0 := (first.x if d.x != 0 else first.y) + _side(d) * k
	a["creek"] = {"along": Vector2i(absi(d.y), absi(d.x)), "at": p0, "d": d}
	var lat := r.position.y if d.x != 0 else r.position.x
	var w := r.size.y if d.x != 0 else r.size.x
	var x := 1 + rng.randi_range(0, 2)
	while x < w - 4:
		var n := rng.randi_range(3, 5)
		var off := rng.randi_range(-3, 3)
		if off == 0:
			off = 2
		var q := _strip(d, p0 + _side(d) * off, 1, lat + x, mini(n, w - 1 - x))
		if rng.randf() < 0.6 and _open(a, q):
			_island(a, q, "log")
		x += n + rng.randi_range(2, 4)


func _zigzag(a: Dictionary) -> void:
	var r: Rect2i = a["main"]
	var d: Vector2i = a["in"]
	var w := r.size.y if d.x != 0 else r.size.x
	var dep := r.size.x if d.x != 0 else r.size.y
	var lat := r.position.y if d.x != 0 else r.position.x
	var first := r.position if _side(d) > 0 else r.end - Vector2i.ONE
	var p0 := first.x if d.x != 0 else first.y
	var gap_low: bool = a["in_l"] + 1.5 > w * 0.5   # opposite where you come in
	var k := 3
	while k <= dep - 4:
		_block(_strip(d, p0 + _side(d) * k, 1, lat + (3 if gap_low else 0), w - 3))
		gap_low = not gap_low
		k += rng.randi_range(4, 5)


# ---------------------------------------------------------------- what you can see from where

## Points across one end of link k.
func _mouth(k: int, far: bool) -> Array:
	var a: Dictionary = areas[k]
	var r: Rect2i = a["rects"][-1 if far else 0]
	var d: Vector2i = a["out"] if far else -a["in"]
	var out := []
	var w := r.size.y if d.x != 0 else r.size.x
	for i in w * 2:
		var lat := (r.position.y if d.x != 0 else r.position.x) + 0.25 + i * 0.5
		var e := (r.position.x if d.x != 0 else r.position.y) + (0.05 if _side(d) < 0 else (r.size.x if d.x != 0 else r.size.y) - 0.05)
		out.append(Vector2(e, lat) if d.x != 0 else Vector2(lat, e))
	return out


func _line(p: Vector2, q: Vector2) -> bool:
	var n := maxi(1, ceili(p.distance_to(q) / 0.4))
	for i in n + 1:
		var c := p.lerp(q, float(i) / n)
		if not tile.has(Vector2i(floori(c.x), floori(c.y))):
			return false
	return true


## Any view from area i to a later area j goes in through i's first link and out through the one before j.
func _sees(i: int, j: int) -> bool:
	var from := _mouth(i, true) if is_link(i) else _mouth(i + 1, false)
	var to := _mouth(j, false) if is_link(j) else _mouth(j - 1, true)
	for p in from:
		for q in to:
			if _line(p, q):
				return true
	return false


func _make_sight() -> void:
	visible_from.clear()
	for i in areas.size():
		visible_from.append({i: true})
	for i in areas.size():
		for j in range(i + 1, areas.size()):
			if j > i + 2 and not _sees(i, j):
				break
			visible_from[i][j] = true
			visible_from[j][i] = true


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
		nav.set_point_solid(c, isl.has(c))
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


## Can something `r` meters wide each side go straight from a to b? Loose furniture counts unless walls_only.
func clear(a: Vector3, b: Vector3, r := 0.42, walls_only := false) -> bool:
	var to := Vector3(b.x - a.x, 0, b.z - a.z)
	var n := maxi(1, ceili(to.length() / 0.3))
	var side := to.normalized().cross(Vector3.UP) * r
	for i in n + 1:
		var p := a + to * (float(i) / n)
		for q in [p + side, p - side]:
			var c := at(q)
			if not (tile.has(c) and not isl.has(c) if walls_only else walkable(c)):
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
	if nav.is_point_solid(ca):   # shoved up against something: step off it first
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			if walkable(ca + d):
				return pos(ca + d)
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
