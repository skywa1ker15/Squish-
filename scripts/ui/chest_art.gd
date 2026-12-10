extends Control
## Vector-drawn Goo chest (no image assets): candy-coloured body with gold trim, domed lid that swings open,
## light spilling out of the mouth, optional glow aura and idle bob. Used by the chest overlay, Shop, Pass and menu.

var color := Color("5ab8ff"):
	set(v):
		color = v
		queue_redraw()
## 0 = closed, 1 = lid fully swung back
var open := 0.0:
	set(v):
		open = v
		queue_redraw()
## 0..1 aura strength
var glow := 0.0:
	set(v):
		glow = v
		queue_redraw()
## gentle idle bob/breathe (menu & shop cards)
var idle := false:
	set(v):
		idle = v
		set_process(v)
## dims + desaturates (locked / not affordable)
var dim := false:
	set(v):
		dim = v
		queue_redraw()

var _t := 0.0
var _sb := StyleBoxFlat.new()
var _o := Vector2.ZERO
var _s := 1.0


static func make(p_color: Color, sz: float, p_idle: bool = false) -> Control:
	var c: Control = (load("res://scripts/ui/chest_art.gd") as GDScript).new()
	c.color = p_color
	c.custom_minimum_size = Vector2(sz, sz)
	c.size = Vector2(sz, sz)
	c.idle = p_idle
	return c


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func _ready() -> void:
	resized.connect(queue_redraw)
	_t = randf() * 10.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _p(x: float, y: float) -> Vector2:
	return _o + Vector2(x, y) * _s


func _draw() -> void:
	var sz := size
	if sz.x < 2.0 or sz.y < 2.0:
		sz = custom_minimum_size
	_s = minf(sz.x, sz.y)
	_o = (sz - Vector2(_s, _s)) * 0.5
	var bob := 0.0
	var breathe := 0.0
	if idle:
		bob = sin(_t * 2.2) * 0.012
		breathe = sin(_t * 4.4) * 0.012
	_o.y += bob * _s
	var col := color
	if dim:
		col = col.lerp(Color(0.75, 0.72, 0.76), 0.65)
	var dark := col.darkened(0.32)
	var light := col.lightened(0.3)
	var gold := Color("ffd23f") if not dim else Color("d9cfa8")
	var gold_d := Color("e39a12") if not dim else Color("b0a68a")
	var ink := col.darkened(0.6)
	# aura
	if glow > 0.01:
		for i in 6:
			var r := (0.36 + i * 0.07) * _s * (1.0 + breathe)
			draw_circle(_p(0.5, 0.56), r, Color(col.lightened(0.5), 0.09 * glow * (1.0 - i / 6.0)))
	# ground shadow
	_ellipse(_p(0.5, 0.93), 0.38 * _s * (1.0 - bob * 4.0), 0.045 * _s, Color(0, 0, 0, 0.16))
	# light from the mouth (behind the lid, above the body)
	if open > 0.02:
		var a := clampf(open * 1.4, 0.0, 1.0)
		var beam := PackedVector2Array([_p(0.2, 0.5), _p(0.8, 0.5), _p(1.02, -0.05), _p(-0.02, -0.05)])
		draw_colored_polygon(beam, Color(1, 0.97, 0.8, 0.28 * a))
		var beam2 := PackedVector2Array([_p(0.32, 0.5), _p(0.68, 0.5), _p(0.8, 0.0), _p(0.2, 0.0)])
		draw_colored_polygon(beam2, Color(1, 1, 0.92, 0.35 * a))
	# body
	_rrect(0.1, 0.48, 0.9, 0.92, 0.07, ink)                     # outline
	_rrect(0.125, 0.5, 0.875, 0.895, 0.055, col)
	_rrect(0.125, 0.76, 0.875, 0.895, 0.055, dark)               # bottom shade
	_rrect(0.125, 0.5, 0.875, 0.56, 0.02, light)                 # top highlight
	# vertical gold straps
	for x in [0.22, 0.7]:
		_rrect(x, 0.5, x + 0.08, 0.895, 0.015, gold)
		_rrect(x + 0.055, 0.5, x + 0.08, 0.895, 0.01, gold_d)
	# inside of the mouth when open
	if open > 0.02:
		_rrect(0.14, 0.46, 0.86, 0.52, 0.02, Color(1, 0.95, 0.75, clampf(open * 2.0, 0.0, 1.0)))
	# lid (rotates back around the rear hinge)
	var ang := -open * 1.15
	var hinge := _p(0.1, 0.49)
	draw_set_transform(hinge + Vector2(0, -open * 0.05 * _s), ang, Vector2.ONE)
	var lid_o := PackedVector2Array()
	var lid := PackedVector2Array()
	for i in 21:
		var t := PI + PI * i / 20.0
		lid_o.append(_p(0.5 + cos(t) * 0.415, 0.495 + sin(t) * 0.28) - hinge)
		lid.append(_p(0.5 + cos(t) * 0.39, 0.495 + sin(t) * 0.255) - hinge)
	lid_o.append(_p(0.915, 0.515) - hinge)
	lid_o.append(_p(0.085, 0.515) - hinge)
	lid.append(_p(0.89, 0.495) - hinge)
	lid.append(_p(0.11, 0.495) - hinge)
	draw_colored_polygon(lid_o, ink)
	draw_colored_polygon(lid, col)
	# lid shine + straps + rim
	var shine := PackedVector2Array()
	for i in 9:
		var t := PI * 1.15 + PI * 0.35 * i / 8.0
		shine.append(_p(0.5 + cos(t) * 0.31, 0.47 + sin(t) * 0.19) - hinge)
	draw_polyline(shine, Color(1, 1, 1, 0.55), 0.035 * _s, true)
	for x in [0.22, 0.7]:
		var strap := PackedVector2Array()
		for i in 7:
			var y := lerpf(0.495, 0.26, i / 6.0)
			strap.append(_p(x + 0.04, y) - hinge)
		draw_polyline(strap, gold, 0.08 * _s, false)
	var rim0 := _p(0.09, 0.48) - hinge
	var rim1 := _p(0.91, 0.48) - hinge
	draw_rect(Rect2(rim0, rim1 - rim0 + Vector2(0, 0.045 * _s)), gold)
	draw_rect(Rect2(rim0 + Vector2(0, 0.03 * _s), Vector2(rim1.x - rim0.x, 0.015 * _s)), gold_d)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# lock plate (on the body, stays put)
	_rrect(0.41, 0.5, 0.59, 0.7, 0.04, ink)
	_rrect(0.425, 0.512, 0.575, 0.688, 0.03, gold)
	draw_circle(_p(0.5, 0.585), 0.026 * _s, gold_d)
	_rrect(0.49, 0.59, 0.51, 0.65, 0.008, gold_d)
	# sparkles when glowing
	if glow > 0.2 and not dim:
		for i in 3:
			var ph := fmod(_t * 0.8 + i * 0.33, 1.0)
			var p := _p(0.18 + i * 0.32, 0.36 - ph * 0.25)
			var r := 0.035 * _s * sin(ph * PI) * glow
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r * 2), p + Vector2(r * 0.5, 0), p + Vector2(0, r * 2), p + Vector2(-r * 0.5, 0)]), Color(1, 1, 1, 0.9))
			draw_colored_polygon(PackedVector2Array([p + Vector2(-r * 2, 0), p + Vector2(0, r * 0.5), p + Vector2(r * 2, 0), p + Vector2(0, -r * 0.5)]), Color(1, 1, 1, 0.9))


func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * i / 28.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)


func _rrect(x0: float, y0: float, x1: float, y1: float, rad: float, col: Color) -> void:
	var r := Rect2(_p(x0, y0), Vector2(x1 - x0, y1 - y0) * _s)
	# one reused StyleBoxFlat (draw_style_box emits the commands immediately) -> no per-frame allocations
	_sb.bg_color = col
	_sb.set_corner_radius_all(int(rad * _s))
	_sb.anti_aliasing_size = 0.8
	draw_style_box(_sb, r)
