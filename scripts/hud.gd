extends Control
class_name HUD
## All 2D drawing: HUD, title / death / pause screens.

var font: Font
var msg := ""
var msg_t := 0.0
var banner_text := ""
var banner_sub := ""
var banner_t := 0.0
var cyl_vis := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Consolas", "Lucida Console", "Courier New", "monospace"])
	sf.font_weight = 700
	font = sf


func flash_msg(s: String) -> void:
	msg = s
	msg_t = 3.0


func banner(s: String, sub := "") -> void:
	banner_text = s
	banner_sub = sub
	banner_t = 4.5


func _process(delta: float) -> void:
	msg_t -= delta
	banner_t -= delta
	var p = G.player
	if p != null:
		cyl_vis = lerpf(cyl_vis, p.cyl_rot, minf(1.0, delta * 12.0))
	queue_redraw()


func _text(s: String, pos: Vector2, sz: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string_outline(font, pos, s, align, width, sz, maxi(4, sz / 5), Color(0, 0, 0, 0.85 * col.a))
	draw_string(font, pos, s, align, width, sz, col)


func _ctext(s: String, y: float, sz: int, col: Color) -> void:
	_text(s, Vector2(0, y), sz, col, HORIZONTAL_ALIGNMENT_CENTER, get_viewport_rect().size.x)


func _chroma_title(s: String, y: float, sz: int) -> void:
	var tt := Time.get_ticks_msec() * 0.001
	var off := 4.0 + sin(tt * 2.0) * 3.0
	var w := get_viewport_rect().size.x
	draw_string(font, Vector2(-off, y + sin(tt * 1.3) * 3.0), s, HORIZONTAL_ALIGNMENT_CENTER, w, sz, Color(1.0, 0.1, 0.7, 0.9))
	draw_string(font, Vector2(off, y - sin(tt * 1.1) * 3.0), s, HORIZONTAL_ALIGNMENT_CENTER, w, sz, Color(0.1, 1.0, 0.9, 0.9))
	draw_string(font, Vector2(0, y), s, HORIZONTAL_ALIGNMENT_CENTER, w, sz, Color(1, 1, 1))


func _bar(pos: Vector2, sz: Vector2, frac: float, col: Color, label: String) -> void:
	_text(label, pos + Vector2(0, -4), 13, Color(1, 1, 1, 0.85))
	draw_rect(Rect2(pos, sz), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(pos, Vector2(sz.x * clampf(frac, 0.0, 1.0), sz.y)), col)
	draw_rect(Rect2(pos, sz), Color(1, 1, 1, 0.35), false, 1.0)


func _draw() -> void:
	var vs := get_viewport_rect().size
	var w := vs.x
	var h := vs.y
	var tt := Time.get_ticks_msec() * 0.001
	match G.state:
		"title":
			_draw_title(w, h, tt)
			return
		"dead":
			_draw_dead(w, h, tt)
			return
	var p = G.player
	if p == null:
		return
	_draw_play(p, w, h, tt)
	if G.state == "paused":
		_draw_pause(w, h, tt)


func _draw_play(p, w: float, h: float, tt: float) -> void:
	var f := G.fumes
	# crosshair
	var c := Vector2(w * 0.5, h * 0.5)
	var hc := Color.from_hsv(fmod(tt * 0.3, 1.0), 0.8 * f, 1.0, 0.85)
	var gap := 6.0 + f * 6.0 * (1.0 + sin(tt * 3.0))
	for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + d * gap, c + d * (gap + 7.0), hc, 2.0)
	draw_circle(c, 1.5, hc)

	# bars
	var by := h - 100.0
	_bar(Vector2(30, by), Vector2(280, 16), p.hp / p.max_hp, Color(0.95, 0.2, 0.3), "HP")
	var fc := Color.from_hsv(fmod(0.8 + tt * 0.5 * f, 1.0), 0.8, 1.0)
	_bar(Vector2(30, by + 36), Vector2(280, 16), f, fc, "FUMES")
	_bar(Vector2(30, by + 70), Vector2(160, 10), p.can_charge / 100.0, Color(0.75, 0.78, 0.85), "PAINT CAN")
	if G.trip > 0.01:
		_bar(Vector2(210, by + 70), Vector2(100, 10), G.trip, Color(0.4, 1.0, 0.4), "SHROOMS")
	if f > 0.85:
		var a := 0.5 + 0.5 * sin(tt * 10.0)
		_text("YOU'RE TOO HIGH. STOP HUFFING.", Vector2(330, by + 50), 16, Color(1.0, 0.3, 0.4, a))
	elif f > 0.5:
		_text("ricochet rounds", Vector2(330, by + 50), 13, Color(fc, 0.8))

	# revolver cylinder
	if p.has_gun:
		var ok: float = p.open_k
		var cc: Vector2 = Vector2(w - 95.0, h - 95.0) + Vector2(-60.0, -40.0) * ok
		var ring := Color(0.6, 0.6, 0.7).lerp(Color(1.0, 0.8, 0.4), ok)
		draw_circle(cc, 52.0, Color(0.06, 0.06, 0.08, 0.85))
		draw_arc(cc, 52.0, 0.0, TAU, 48, ring, 2.0 + ok * 2.0)
		for i in 6:
			var a := -cyl_vis + i * TAU / 6.0 - PI * 0.5
			var pp: Vector2 = cc + Vector2(cos(a), sin(a)) * 30.0
			if i < p.chamber:
				draw_circle(pp, 11.0, Color(0.95, 0.72, 0.3))
				draw_circle(pp, 5.0, Color(0.7, 0.45, 0.15))
			else:
				draw_circle(pp, 11.0, Color(0.02, 0.02, 0.03))
				draw_arc(pp, 11.0, 0.0, TAU, 20, Color(0.4, 0.4, 0.45), 1.5)
		draw_circle(cc, 6.0, Color(0.3, 0.3, 0.35))
		_text("+%d" % p.pocket, Vector2(w - 190.0, h - 40.0), 22, Color(0.95, 0.75, 0.35))
		if p.cyl_open:
			_text("CYLINDER OPEN", Vector2(w - 330.0, h - 205.0), 18, Color(1.0, 0.85, 0.5))
			_text("LMB  load a round", Vector2(w - 330.0, h - 182.0), 14, Color(1, 1, 1, 0.8))
			_text("R    snap it shut", Vector2(w - 330.0, h - 164.0), 14, Color(1, 1, 1, 0.8))
		elif p.chamber == 0 and p.pocket > 0:
			_text("[R] OPEN THE CYLINDER", Vector2(w - 300.0, h - 160.0), 16, Color(1.0, 0.85, 0.5, 0.6 + 0.4 * sin(tt * 8.0)))
		elif p.chamber == 0 and p.pocket == 0:
			_text("PICK UP YOUR BULLETS", Vector2(w - 300.0, h - 160.0), 16, Color(1.0, 0.4, 0.4, 0.6 + 0.4 * sin(tt * 8.0)))

	# floor + kills
	_text(G.floor_title(G.floor_num), Vector2(24, 34), 16, Color(1, 1, 1, 0.75))
	_text("animals murdered: %d" % G.kills, Vector2(24, 56), 14, Color(1, 1, 1, 0.55))

	# boss
	var b = G.main.boss
	if b != null and is_instance_valid(b) and b.awake and not b.dead:
		var bw := minf(620.0, w * 0.5)
		var r := Rect2((w - bw) * 0.5, 50, bw, 20)
		_ctext(b.TITLE, 38.0, 24, Color(1, 1, 1))
		draw_rect(r.grow(4.0), Color(0.42, 0.29, 0.56))
		draw_rect(r, Color(0.05, 0.04, 0.05))
		var fw: float = bw * b.health()
		draw_rect(Rect2(r.position, Vector2(fw, 20)), Color(0.85, 0.2, 0.16))
		draw_rect(Rect2(r.position + Vector2(maxf(0.0, fw - 4.0), 0), Vector2(4, 20)), Color(1.0, 0.82, 0.29))

	# prompt
	if p.prompt != "":
		_ctext(p.prompt, h * 0.62, 20, Color(1, 1, 1, 0.9))

	# message
	if msg_t > 0.0:
		_ctext(msg, 110.0, 20, Color(1.0, 0.9, 0.6, clampf(msg_t, 0.0, 1.0)))

	# banner
	if banner_t > 0.0 and G.state != "paused":
		var a2 := clampf(banner_t, 0.0, 1.0) * clampf((4.5 - banner_t) * 3.0, 0.0, 1.0)
		var col := Color(1, 1, 1, a2)
		_ctext(banner_text, h * 0.3, 30, col)
		if banner_sub != "":
			_ctext(banner_sub, h * 0.3 + 34.0, 18, Color(0.8, 0.9, 1.0, a2))



## The pause screen's rows, as last drawn: [Rect2, id]. id is "resume", "invert", "reset" or an action.
var menu_rows: Array = []


func menu_hit(p: Vector2) -> String:
	for r in menu_rows:
		if (r[0] as Rect2).has_point(p):
			return r[1]
	return ""


func _draw_pause(w: float, h: float, tt: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0.7))
	_chroma_title("PAUSED", h * 0.13, 56)
	var rows: Array = [["resume", "KEEP GOING", ""], ["invert", "INVERT MOUSE", "ON" if G.invert_y else "OFF"]]
	for a in G.ACTIONS:
		var val: String = G.bind_name(a[0])
		if G.main.rebinding == a[0]:
			val = "press a key or button   (esc: never mind)" if fmod(tt, 1.0) < 0.75 else ""
		rows.append([a[0], a[1], val])
	rows.append(["reset", "RESET CONTROLS", ""])
	var rh := clampf(h * 0.042, 22.0, 34.0)
	var y0 := h * 0.2
	var col_w := minf(w * 0.7, 820.0)
	var x0 := (w - col_w) * 0.5
	var mouse := get_viewport().get_mouse_position()
	menu_rows.clear()
	for i in rows.size():
		var y := y0 + i * rh + (rh * 0.5 if i >= 2 else 0.0) + (rh * 0.5 if i == rows.size() - 1 else 0.0)
		var rect := Rect2(x0, y, col_w, rh)
		menu_rows.append([rect, rows[i][0]])
		var hot: bool = rect.has_point(mouse) and G.main.rebinding == ""
		if hot or G.main.rebinding == rows[i][0]:
			draw_rect(rect, Color(1.0, 0.3, 0.9, 0.18))
		var sz := int(rh * 0.6)
		var col := Color(1, 1, 1, 0.95) if hot else Color(0.85, 0.85, 0.95, 0.85)
		_text(rows[i][1], Vector2(x0 + 12.0, y + rh * 0.72), sz, col)
		if rows[i][2] != "":
			_text(rows[i][2], Vector2(x0, y + rh * 0.72), sz, Color(0.55, 1.0, 0.9, 0.95), HORIZONTAL_ALIGNMENT_RIGHT, col_w - 12.0)
	_ctext("click a control to change it.   ESC to keep going.   F11 fullscreen   M mute music",
			y0 + (rows.size() + 2.3) * rh, int(rh * 0.5), Color(1, 1, 1, 0.6))


func _draw_controls(y: float) -> void:
	var n := func(a: String) -> String: return G.bind_name(a)
	var lines := [
		"%s %s %s %s move   %s jump" % [n.call("move_forward"), n.call("move_left"), n.call("move_back"), n.call("move_right"), n.call("jump")],
		"%s  fire revolver  (6 heavy bullets. go pick them back up.)" % n.call("fire"),
		"%s  huff paint  (heals. gets you high: slow-mo, harder hits, less pain, ricochets)" % n.call("huff"),
		"%s  swing nail bat  (bat spores back at them)" % n.call("melee"),
		"%s  swing the cylinder open / shut.  %s while open loads one round" % [n.call("reload"), n.call("fire")],
		"%s go deeper   ESC pause (controls in there)   F11 fullscreen   M mute music" % n.call("interact"),
	]
	for i in lines.size():
		_ctext(lines[i], y + i * 24.0, 16, Color(0.85, 0.85, 0.95, 0.85))


func _draw_title(w: float, h: float, tt: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0.35))
	_chroma_title("NOT AGAIN", h * 0.3, 110)
	_ctext("charlie wakes up in a strange place.", h * 0.3 + 50.0, 20, Color(1, 1, 1, 0.85))
	_ctext("he fell asleep down here sniffin' paint with the ghost of his homie.", h * 0.3 + 76.0, 20, Color(1, 1, 1, 0.85))
	_ctext("a synthwave rat walks up and hands him a gun.", h * 0.3 + 102.0, 20, Color(1, 1, 1, 0.85))
	_draw_controls(h * 0.6)
	var a := 0.5 + 0.5 * sin(tt * 4.0)
	_ctext("[ click to wake up ]", h * 0.88, 26, Color(1.0, 0.4, 0.9, a))


func _draw_dead(w: float, h: float, tt: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0.08, 0.0, 0.03, 0.75))
	_chroma_title("YOU BLACKED OUT", h * 0.38, 72)
	_ctext("floor %d   //   %d animals murdered" % [G.floor_num, G.kills], h * 0.38 + 50.0, 22, Color(1, 1, 1, 0.85))
	if G.main.dead_t > 1.2:
		var a := 0.5 + 0.5 * sin(tt * 4.0)
		_ctext("[ click to wake up in the basement. again. ]", h * 0.7, 22, Color(1.0, 0.4, 0.9, a))
