extends Control
## Goo Capsule machine drawn with _draw (one canvas item): glass dome full of two-tone capsules, candy base,
## turning knob and a chute. Scales to its rect (design box 200x280). Idle: capsules bob, dome glints.
## `shake` (0..1) rattles the capsules, `knob_angle` turns the handle (used by the capsule overlay).

const DESIGN := Vector2(200, 316)
const TOP := 36.0   ## design units above the dome cap (star)
const CAPSULE_COLORS := [Color("ff6fa8"), Color("5ab8ff"), Color("ffd23f"), Color("3fd8b4"), Color("b26bff"),
	Color("ff8a65"), Color("ffb31a"), Color("7ce0ff"), Color("ff5a6a")]
## capsule layout inside the dome (design coords, centre-relative) and radius
const PILE := [[-46, 34, 23], [-4, 40, 24], [40, 32, 23], [-28, 4, 22], [16, 6, 23], [52, -2, 19], [-55, -6, 18],
	[-12, -26, 21], [28, -26, 20]]

var body_color := Color("ff6fa8")
var knob_angle := 0.0:
	set(v):
		knob_angle = v
		queue_redraw()
var shake := 0.0
var animate := true
## Hide one capsule (it is "in the chute" during the reveal).
var dispensing := false

var _t := 0.0
var _frame := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = DESIGN * 0.8


func _process(delta: float) -> void:
	if not animate or not is_visible_in_tree():
		return
	_t += delta
	_frame += 1
	# idle motion is subtle: 30 fps redraw is plenty unless shaking
	if shake > 0.01 or _frame % 2 == 0:
		queue_redraw()


## Global position of the chute opening (where capsules come out).
func chute_global() -> Vector2:
	var k := _k()
	return get_global_transform() * (_origin() + Vector2(0, 228) * k)


func _k() -> float:
	return minf(size.x / DESIGN.x, size.y / DESIGN.y)


func _origin() -> Vector2:
	var k := _k()
	return Vector2((size.x - DESIGN.x * k) * 0.5 + DESIGN.x * 0.5 * k, (size.y - DESIGN.y * k) * 0.5 + TOP * k)


func _draw() -> void:
	var k := _k()
	if k < 0.05:
		return
	var o := _origin()
	var P := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * k
	var plum := Color("5a1f4a")
	var edge := body_color.darkened(0.25)
	# ground shadow
	_ellipse(P.call(0, 272), 84 * k, 9 * k, Color(0.3, 0.05, 0.25, 0.18))
	# --- base
	var base_r := Rect2(P.call(-74, 150), Vector2(148, 118) * k)
	_rrect(Rect2(base_r.position + Vector2(0, 8 * k), base_r.size), 26 * k, edge)
	_rrect(base_r, 26 * k, body_color)
	_rrect(Rect2(base_r.position + Vector2(10, 8) * k, Vector2(128, 14) * k), 7 * k, Color(1, 1, 1, 0.28))
	# chute
	_rrect(Rect2(P.call(-34, 208), Vector2(68, 40) * k), 16 * k, plum.darkened(0.2))
	_rrect(Rect2(P.call(-28, 214), Vector2(56, 14) * k), 7 * k, Color(0, 0, 0, 0.25))
	# flap highlight
	_rrect(Rect2(P.call(-34, 240), Vector2(68, 8) * k), 4 * k, edge.darkened(0.15))
	# knob
	var kc: Vector2 = P.call(42, 184)
	draw_circle(kc + Vector2(0, 4 * k), 20 * k, edge.darkened(0.1))
	draw_circle(kc, 20 * k, Color("fff7fb"))
	draw_arc(kc, 20 * k, 0, TAU, 32, Color("e6c3d6"), 3 * k, true)
	var hd := Vector2(cos(knob_angle), sin(knob_angle)) * 15 * k
	draw_line(kc - hd, kc + hd, plum, 7 * k, true)
	draw_circle(kc + hd, 4.5 * k, plum)
	draw_circle(kc - hd, 4.5 * k, plum)
	draw_circle(kc, 5 * k, body_color)
	# coin slot
	_rrect(Rect2(P.call(-52, 172), Vector2(36, 26) * k), 8 * k, Color("ffd23f"))
	_rrect(Rect2(P.call(-40, 178), Vector2(12, 14) * k), 4 * k, Color("6b3a00"))
	# --- neck
	_rrect(Rect2(P.call(-50, 138), Vector2(100, 20) * k), 9 * k, edge)
	# --- dome (glass)
	var dc: Vector2 = P.call(0, 78)
	var dr := 80.0 * k
	draw_circle(dc, dr, Color(1, 1, 1, 0.38))
	# capsules
	var amp := 1.0 + shake * 6.0
	for i in PILE.size():
		if dispensing and i == 1:
			continue
		var e: Array = PILE[i]
		var ph := _t * (2.0 + shake * 30.0) + i * 1.7
		var off := Vector2(sin(ph) * 0.6 * shake * 5.0, (sin(ph * 0.9) * 0.8) * amp) * k
		var rot := sin(ph * 0.7) * (0.15 + shake * 0.8) + i
		_capsule(dc + Vector2(e[0], e[1]) * k + off, e[2] * k, rot, CAPSULE_COLORS[i % CAPSULE_COLORS.size()])
	# glass rim + highlights
	draw_arc(dc, dr, 0, TAU, 64, Color(1, 1, 1, 0.9), 5 * k, true)
	draw_arc(dc, dr - 4 * k, 0, TAU, 64, Color(plum, 0.18), 2 * k, true)
	var gl := 0.55 + 0.25 * sin(_t * 1.3)
	draw_arc(dc, dr * 0.78, PI * 1.12, PI * 1.42, 20, Color(1, 1, 1, gl), 9 * k, true)
	draw_circle(dc + Vector2(-34, -48) * k, 5 * k, Color(1, 1, 1, gl))
	# cap on top
	_rrect(Rect2(P.call(-26, -10), Vector2(52, 20) * k), 10 * k, edge)
	_rrect(Rect2(P.call(-26, -13), Vector2(52, 18) * k), 9 * k, body_color)
	var star := PackedVector2Array()
	var sc: Vector2 = P.call(0, -22)
	for j in 10:
		var a := -PI * 0.5 + PI * j / 5.0 + sin(_t * 2.0) * 0.15
		star.append(sc + Vector2(cos(a), sin(a)) * (13.0 if j % 2 == 0 else 5.5) * k)
	draw_colored_polygon(star, Color("ffd23f"))
	star.append(star[0])
	draw_polyline(star, Color("e39a12"), 2.0 * k, true)


func _capsule(c: Vector2, r: float, rot: float, col: Color) -> void:
	_half(c, r, rot, Color.WHITE)
	_half(c, r, rot + PI, col)
	draw_arc(c, r, 0, TAU, 24, col.darkened(0.25), maxf(r * 0.12, 1.2), true)
	var d := Vector2(cos(rot), sin(rot)) * r
	draw_line(c - d, c + d, col.darkened(0.2), maxf(r * 0.12, 1.0), true)
	draw_circle(c + Vector2(-r * 0.35, -r * 0.4), r * 0.18, Color(1, 1, 1, 0.75))


func _half(c: Vector2, r: float, rot: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 13:
		var a := rot + PI * i / 12.0
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	draw_colored_polygon(pts, col)


func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)


## One reused StyleBoxFlat (draw_style_box emits its geometry immediately, so mutating it afterwards is safe).
var _sb := StyleBoxFlat.new()


func _rrect(r: Rect2, rad: float, col: Color) -> void:
	_sb.bg_color = col
	_sb.set_corner_radius_all(int(rad))
	_sb.corner_detail = 8
	_sb.anti_aliasing_size = 1.0
	draw_style_box(_sb, r)
