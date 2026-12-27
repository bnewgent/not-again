extends Control
class_name Menu
## Title, pause, settings, controls and death screens. main.gd hands it the input.
## White on black slabs down the middle. The title and the one you're on are painted.

const FONT_PATH := "res://fonts/Anton-Regular.ttf"
const SPIN_UP := 0.45   # seconds between firing "wake up" and waking up
const PAINT := [Color("ff3fc8"), Color("ff9a2e"), Color("f6f03a"), Color("35eb9b"), Color("4aa8ff")]

var font: Font
var mono: Font         # the death screen's
var sub := ""           # "settings" or "controls", opened on top of the title or pause screen
var sel := 0
var sure := ""          # a row that wants a second click
var drag := ""          # the slider being dragged
var hits: Array = []    # [Rect2, row index], as last drawn
var bars := {}          # slider id -> Rect2, as last drawn
var hot := {}           # row id -> 0..1, how much you're on it
var was := ""
var starting := -1.0    # counting down to a run
var kick := 0.0
var stencil: Control    # the title: the letters, and the paint that shows through them
var fill: Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	font = load(FONT_PATH)
	var mf := SystemFont.new()
	mf.font_names = PackedStringArray(["Consolas", "Lucida Console", "Courier New", "monospace"])
	mf.font_weight = 700
	mono = mf
	stencil = Control.new()
	stencil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stencil.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	stencil.draw.connect(_draw_stencil)
	add_child(stencil)
	fill = Control.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.draw.connect(_draw_fill)
	stencil.add_child(fill)


func screen() -> String:
	if G.state == "play":
		return ""
	if sub != "":
		return sub
	return {"title": "title", "paused": "pause", "dead": "dead"}.get(G.state, "")


## The rows of a screen: [id, label, kind]. kind is go, toggle, slider or bind.
func rows() -> Array:
	match screen():
		"title":
			return [["start", "WAKE UP", "go"], ["settings", "SETTINGS", "go"], ["controls", "CONTROLS", "go"], ["quit", "QUIT", "go"]]
		"pause":
			return [["resume", "KEEP GOING", "go"], ["settings", "SETTINGS", "go"], ["controls", "CONTROLS", "go"],
				["restart", "START OVER", "go"], ["title", "MAIN MENU", "go"], ["quit", "QUIT", "go"]]
		"settings":
			return [["mouse_speed", "MOUSE SPEED", "slider"], ["invert", "INVERT MOUSE", "toggle"], ["fov", "FIELD OF VIEW", "slider"],
				["vol_all", "VOLUME", "slider"], ["vol_music", "MUSIC", "slider"], ["fullscreen", "FULLSCREEN", "toggle"], ["back", "BACK", "go"]]
		"controls":
			var r: Array = []
			for a in G.ACTIONS:
				r.append([a[0], a[1], "bind"])
			r.append(["reset", "RESET CONTROLS", "go"])
			r.append(["back", "BACK", "go"])
			return r
	return []


# ---------------------------------------------------------------- input

func input(event: InputEvent) -> void:
	if starting >= 0.0 or screen() == "":
		return
	if G.state == "dead":   # anything wakes you up
		if G.main.dead_t > 1.2 and event.is_pressed() and not event.is_echo():
			G.main.start_run()
		return
	if event is InputEventMouseMotion:
		if drag != "":
			_drag_to(event.position.x)
		else:
			var i := _row_at(event.position)
			if i >= 0:
				_select(i)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			if drag != "":
				drag = ""
				G.save_controls()
			return
		var i := _row_at(event.position)
		if i < 0:
			sure = ""
			return
		_select(i)
		var r: Array = rows()[i]
		if r[2] == "slider":
			if (bars[r[0]] as Rect2).grow(14.0).has_point(event.position):
				drag = r[0]
				_drag_to(event.position.x)
		else:
			choose(r[0])
	elif event is InputEventKey and event.pressed:
		var all := rows()
		sel = clampi(sel, 0, all.size() - 1)
		match event.physical_keycode:
			KEY_UP, KEY_W:
				_select(posmod(sel - 1, all.size()))
			KEY_DOWN, KEY_S:
				_select(posmod(sel + 1, all.size()))
			KEY_LEFT, KEY_A:
				_nudge(all[sel], -0.05)
			KEY_RIGHT, KEY_D:
				_nudge(all[sel], 0.05)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if not event.echo and all[sel][2] != "slider":
					choose(all[sel][0])


## Esc: out of settings or controls, or back into the game.
func back() -> void:
	if sub != "":
		choose("back")
	elif G.state == "paused":
		choose("resume")
	elif G.state == "dead":
		choose("title")


func _row_at(p: Vector2) -> int:
	for h in hits:
		if (h[0] as Rect2).has_point(p):
			return h[1]
	return -1


func _select(i: int) -> void:
	if i == sel:
		return
	sel = i
	sure = ""
	G.play("click", null, -16.0, 1.5)


func _nudge(r: Array, by: float) -> void:
	if r[2] == "slider":
		G.set_slider(r[0], G.slider(r[0]) + by)
		G.save_controls()
		G.play("click", null, -16.0, 1.2 + G.slider(r[0]))


func _drag_to(x: float) -> void:
	var b: Rect2 = bars[drag]
	G.set_slider(drag, (x - b.position.x) / b.size.x)


func _open(s: String, at := 0) -> void:
	sub = s
	sel = at
	sure = ""


func choose(id: String) -> void:
	# throwing away a run takes two clicks
	if G.state == "paused" and id in ["restart", "title", "quit"] and sure != id:
		sure = id
		G.play("cyl_open", null, -8.0)
		return
	sure = ""
	match id:
		"start", "restart":
			starting = SPIN_UP
			kick = 1.0
			G.play("shot", null, -6.0, 0.9)
			return
		"resume":
			G.main._pause(false)
		"title":
			get_tree().paused = false
			G.main.start_title()
		"quit":
			get_tree().quit()
		"settings", "controls":
			_open(id)
		"back":
			var from := sub
			sub = ""
			_open("", 1 if from == "settings" else 2)
		"invert":
			G.invert_y = not G.invert_y
			G.save_controls()
		"fullscreen":
			G.main.toggle_fullscreen()
		"reset":
			G.reset_controls()
		_:
			G.main.rebinding = id
	G.play("cyl_close" if id in ["back", "resume"] else "cyl_open", null, -8.0)


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	var dt := delta / maxf(Engine.time_scale, 0.01)
	var s := screen()
	visible = s != ""
	if s != was:
		if was == "" or s == "title" and was != "settings" and was != "controls":
			sel = 0
		was = s
		hot.clear()
		drag = ""
	if G.state == "play":
		sub = ""
		sel = 0
	if s == "":
		return
	kick = maxf(0.0, kick - dt * 3.0)
	stencil.visible = s == "title"
	if s == "dead":
		queue_redraw()
		return
	var all := rows()
	sel = clampi(sel, 0, all.size() - 1)
	for i in all.size():
		hot[all[i][0]] = move_toward(hot.get(all[i][0], 0.0), 1.0 if i == sel else 0.0, dt * (7.0 if i == sel else 10.0))
	if starting >= 0.0:
		starting -= dt
		if starting < 0.0:
			get_tree().paused = false
			G.main.start_run()
			visible = false
			return
	queue_redraw()
	stencil.queue_redraw()
	fill.queue_redraw()


# ---------------------------------------------------------------- drawing

## The rainbow, going round for ever.
func _paint(u: float) -> Color:
	var x := fposmod(u, 1.0) * PAINT.size()
	var i := int(x) % PAINT.size()   # fposmod can round up to the whole way round
	return (PAINT[i] as Color).lerp(PAINT[(i + 1) % PAINT.size()], fposmod(x, 1.0))


## The slab you're on, in the same sliding rainbow as the title.
func _rainbow(r: Rect2, off: float, tt: float, a: float) -> void:
	var x := 0.0
	while x < r.size.x:
		var c := _paint((r.position.x + x) / 640.0 + off - tt * 0.05)
		c.a = a
		draw_rect(Rect2(r.position.x + x, r.position.y, minf(2.0, r.size.x - x), r.size.y), c)
		x += 2.0


var painted: Array = []   # the lines in the stencil: text, where, size


func _draw_stencil() -> void:
	var out := 1.0 if starting < 0.0 else clampf(starting / SPIN_UP * 1.5, 0.0, 1.0)
	for q in painted:
		stencil.draw_string(font, Vector2(0, q["y"]), q["text"], HORIZONTAL_ALIGNMENT_CENTER, q["w"], q["sz"], Color(1, 1, 1, out))


## Paint sliding through the letters, sagging as it goes down.
func _draw_fill() -> void:
	var tt := Time.get_ticks_msec() * 0.001 * 2.25   # quicker than the slabs
	for n in painted.size():
		var b: Rect2 = painted[n]["box"]
		var x := b.position.x
		while x < b.end.x:
			var sag := sin(x * 0.021 + tt * 0.7) * 0.05 + sin(x * 0.053 - tt * 0.4) * 0.025
			for k in 24:
				fill.draw_rect(Rect2(x, b.position.y + b.size.y * k / 24.0, 4.0, b.size.y / 24.0 + 1.0),
						_paint((x - b.position.x) / 640.0 + (k + n * 26) * 0.009 + sag - tt * 0.05))
			x += 4.0


func _label(t: String, p: Vector2, sz: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	if col.get_luminance() > 0.5:   # still readable with paint running over it
		draw_string_outline(font, p, t, align, width, sz, maxi(4, sz / 6), Color.BLACK)
	draw_string(font, p, t, align, width, sz, col)


## Where a line of text sits so it's in the middle of a box, up and down.
func _base(y: float, box_h: float, sz: int) -> float:
	return y + box_h * 0.5 + sz * 0.43


func _shade(w: float, h: float) -> void:
	if G.state == "title":   # the basement shows through
		draw_rect(Rect2(0, 0, w, h), Color(0.01, 0.0, 0.02, 0.6 if sub != "" else 0.18))
	else:
		draw_rect(Rect2(0, 0, w, h), Color(0.01, 0.0, 0.02, 0.8))


## Pink and cyan ghosts drifting either side of the white.
func _chroma_title(s: String, y: float, sz: int, w: float, tt: float) -> void:
	var off := 4.0 + sin(tt * 2.0) * 3.0
	draw_string(mono, Vector2(-off, y + sin(tt * 1.3) * 3.0), s, HORIZONTAL_ALIGNMENT_CENTER, w, sz, Color(1.0, 0.1, 0.7, 0.9))
	draw_string(mono, Vector2(off, y - sin(tt * 1.1) * 3.0), s, HORIZONTAL_ALIGNMENT_CENTER, w, sz, Color(0.1, 1.0, 0.9, 0.9))
	draw_string(mono, Vector2(0, y), s, HORIZONTAL_ALIGNMENT_CENTER, w, sz, Color(1, 1, 1))


func _ctext(s: String, y: float, sz: int, w: float, col: Color) -> void:
	draw_string_outline(mono, Vector2(0, y), s, HORIZONTAL_ALIGNMENT_CENTER, w, sz, maxi(4, sz / 5), Color(0, 0, 0, 0.85 * col.a))
	draw_string(mono, Vector2(0, y), s, HORIZONTAL_ALIGNMENT_CENTER, w, sz, col)


func _draw_dead(w: float, h: float, tt: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0.08, 0.0, 0.03, 0.75))
	_chroma_title("YOU BLACKED OUT", h * 0.38, 72, w, tt)
	_ctext("floor %d   //   %d animals murdered" % [G.floor_num, G.kills], h * 0.38 + 50.0, 22, w, Color(1, 1, 1, 0.85))
	if G.main.dead_t > 1.2:
		_ctext("[ click to wake up in the basement. again. ]", h * 0.7, 22, w, Color(1.0, 0.4, 0.9, 0.5 + 0.5 * sin(tt * 4.0)))
		_ctext("esc  main menu", h * 0.94, 15, w, Color(1, 1, 1, 0.4))


func _draw() -> void:
	var s := screen()
	if s == "":
		return
	var vs := get_viewport_rect().size
	var w := vs.x
	var h := vs.y
	var tt := Time.get_ticks_msec() * 0.001
	painted = []
	if s == "dead":
		_draw_dead(w, h, tt)
		return
	_shade(w, h)
	hits.clear()
	bars.clear()
	var big := s in ["title", "pause"]
	var all := rows()

	# the title
	var lines: Array = {"title": ["PAINT HUFFING", "SIMULATOR"], "pause": ["PAUSED"], "settings": ["SETTINGS"], "controls": ["CONTROLS"]}[s]
	var ts := int(h * (0.145 if s == "title" else 0.15 if big else 0.09))
	var lh := ts * 1.12
	var tw := 0.0
	for l in lines:
		tw = maxf(tw, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x)
	var slab := Rect2((w - tw) * 0.5 - ts * 0.3, h * (0.055 if s == "title" else 0.09 if big else 0.04), tw + ts * 0.6, lh * lines.size() + ts * 0.16)
	draw_rect(slab, Color.BLACK)
	for i in lines.size():
		var ly := _base(slab.position.y + ts * 0.08 + i * lh, lh, ts)
		if s == "title":
			painted.append({"text": lines[i], "y": ly, "w": w, "sz": ts, "box": Rect2(slab.position.x, ly - ts, slab.size.x, ts * 1.1)})
		else:
			_label(lines[i], Vector2(0, ly), ts, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, w)

	# the rows
	var rh := h * (0.112 if s == "title" else 0.104 if big else 0.105 if s == "settings" else 0.062)
	var y0 := h * (0.475 if s == "title" else 0.33 if big else 0.235 if s == "settings" else 0.215)
	var sz := int(rh * (0.58 if big else 0.6))
	var wide := minf(w * 0.7, 1000.0)
	var boxes: Array = []
	var txts: Array = []
	for i in all.size():
		var id: String = all[i][0]
		var k: float = hot.get(id, 0.0)
		k = 1.0 - (1.0 - k) * (1.0 - k)
		var txt: String = all[i][1]
		if sure == id:
			txt = "SURE? CLICK AGAIN" if id != "restart" else "LOSE THIS RUN? CLICK AGAIN"
		var bw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x + sz * (0.9 + 1.1 * k)
		if all[i][2] != "go":
			bw = wide + 30.0 * k
		var box := Rect2((w - bw) * 0.5, y0 + i * rh, bw, rh * (0.76 if big else 0.8))
		if starting >= 0.0 and i == sel:
			box = box.grow(kick * 10.0)
		boxes.append(box)
		txts.append(txt)
		hits.append([Rect2((w - maxf(bw, w * 0.3)) * 0.5, y0 + i * rh, maxf(bw, w * 0.3), rh), i])
		draw_rect(box, Color.BLACK)
	for i in all.size():
		var k: float = hot.get(all[i][0], 0.0)
		if k > 0.01:
			_rainbow(boxes[i], i * 0.39 + 0.13, tt, k)
	for i in all.size():
		var id: String = all[i][0]
		var box: Rect2 = boxes[i]
		var k: float = hot.get(id, 0.0)
		var ink := Color.WHITE.lerp(Color.BLACK, k)
		var by := _base(box.position.y, box.size.y, sz)
		if all[i][2] == "go":
			_label(txts[i], Vector2(0, by), sz, ink, HORIZONTAL_ALIGNMENT_CENTER, w)
			continue
		var l := (w - wide) * 0.5 + sz * 0.45
		var full := wide - sz * 0.9
		_label(txts[i], Vector2(l, by), sz, ink)
		var val := ""
		match all[i][2]:
			"slider":
				var b := Rect2(w * 0.5 - wide * 0.1, box.position.y + box.size.y * 0.34, wide * 0.42, box.size.y * 0.32)
				bars[id] = b
				var on := b.size.x * G.slider(id)
				draw_rect(b, Color(1, 1, 1, 0.16).lerp(Color(0, 0, 0, 0.3), k))
				var x := 0.0
				while x < on:
					draw_rect(Rect2(b.position.x + x, b.position.y, minf(4.0, on - x), b.size.y), _paint(x / 640.0 - tt * 0.05).lerp(Color.BLACK, k))
					x += 4.0
				draw_rect(Rect2(b.position.x + on - 4.0, b.position.y - 7.0, 8.0, b.size.y + 14.0), ink)
				val = G.slider_text(id)
			"toggle":
				val = "ON" if (G.invert_y if id == "invert" else G.main.is_fullscreen()) else "OFF"
			"bind":
				val = "PRESS A KEY OR BUTTON  (ESC: NEVER MIND)" if G.main.rebinding == id else G.bind_name(id)
		_label(val, Vector2(l, by), sz, ink, HORIZONTAL_ALIGNMENT_RIGHT, full)
	if starting >= 0.0:   # muzzle flash, then out
		draw_rect(Rect2(0, 0, w, h), Color(1.0, 0.9, 0.7, kick * kick * 0.7))
		draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 1.0 - clampf(starting / SPIN_UP * 1.5, 0.0, 1.0)))
