class_name UiIcon
extends Control
## Vector icons drawn with _draw (no image assets). Icons:
## pause, play, back, home, restart, settings, star, coin, heart, lock, check, music, sound, vibrate, trophy,
## calendar, palette, shirt, chart, split, squeeze, gift, close, drop, eye, sparkle, flag, target, clock, bolt
## (+ plus, info, skull, sound_off, music_off, flame, capsule, dice, crown)
## (+ v1.2 meta: chest, ticket, hat, map, magnet, shield, double, giant, ghost, hourglass, cart)
## All geometry is built in pixel space (no scaled transforms) so antialiased edges stay crisp at any size.

const ICONS := ["pause", "play", "back", "home", "restart", "settings", "star", "coin", "heart", "lock", "check",
	"music", "sound", "vibrate", "trophy", "calendar", "palette", "shirt", "chart", "split", "squeeze", "gift",
	"close", "drop", "eye", "sparkle", "flag", "target", "clock", "bolt", "plus", "info", "skull", "sound_off", "music_off",
	"flame", "capsule", "dice", "crown", "chest", "ticket", "hat", "map", "magnet", "shield", "double", "giant",
	"ghost", "hourglass", "cart"]

var icon := "star":
	set(v):
		icon = v
		queue_redraw()
var color := Color.WHITE:
	set(v):
		color = v
		queue_redraw()
## Soft drop shadow under the glyph (good on coloured buttons).
var shadow := false:
	set(v):
		shadow = v
		queue_redraw()
var shadow_color := Color(0, 0, 0, 0.25)

var _o := Vector2.ZERO   # origin of the unit box (px)
var _s := 1.0            # unit box size (px)
var _col := Color.WHITE
var _detail := Color.WHITE
var _flat := false       # shadow pass: everything in one colour


static func make(p_icon: String, size: float = 48.0, p_color: Color = Color.WHITE) -> UiIcon:
	var i := UiIcon.new()
	i.icon = p_icon
	i.color = p_color
	i.custom_minimum_size = Vector2(size, size)
	i.size = Vector2(size, size)
	return i


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var sz := size
	if sz.x < 2.0 or sz.y < 2.0:
		sz = custom_minimum_size
	_s = minf(sz.x, sz.y)
	var base_o := (sz - Vector2(_s, _s)) * 0.5
	if shadow:
		_o = base_o + Vector2(0, _s * 0.06)
		_col = shadow_color
		_detail = shadow_color
		_flat = true
		_draw_icon()
	_o = base_o
	_col = color
	_detail = _detail_of(color)
	_flat = false
	_draw_icon()


static func _detail_of(c: Color) -> Color:
	# a contrasting tone for inner details (keyholes, ribbons, door...)
	if c.get_luminance() > 0.75:
		return Color(c.darkened(0.28), c.a)
	return Color(c.lightened(0.45), c.a)


# ------------------------------------------------------------------------------------------------ geometry

func _p(x: float, y: float) -> Vector2:
	return _o + Vector2(x, y) * _s


func _pts(arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, arr.size(), 2):
		out.append(_p(arr[i], arr[i + 1]))
	return out


func _fill(pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 3:
		return
	draw_colored_polygon(pts, col)
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, col, 1.0, true)


func _disc(c: Vector2, r: float, col: Color, segs: int = 0) -> void:
	var n := segs if segs > 0 else clampi(int(r * 1.2) + 12, 14, 48)
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	_fill(pts, col)


func _ellipse(c: Vector2, rx: float, ry: float, col: Color, rot: float = 0.0) -> void:
	var n := 32
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	_fill(pts, col)


## Thick line with round caps & joins.
func _stroke(pts: PackedVector2Array, w: float, col: Color, closed: bool = false) -> void:
	if pts.size() < 2:
		return
	var p2 := pts.duplicate()
	if closed:
		p2.append(pts[0])
	draw_polyline(p2, col, w, true)
	for p in pts:
		_disc(p, w * 0.5, col)


func _arc(c: Vector2, r: float, a0: float, a1: float, w: float, col: Color, caps: bool = true) -> void:
	var n := clampi(int(absf(a1 - a0) * r / 4.0) + 8, 8, 64)
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	draw_polyline(pts, col, w, true)
	if caps:
		_disc(pts[0], w * 0.5, col)
		_disc(pts[pts.size() - 1], w * 0.5, col)


func _rrect_pts(r: Rect2, rad: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	rad = minf(rad, minf(r.size.x, r.size.y) * 0.5)
	var corners := [r.position + Vector2(r.size.x - rad, rad), r.position + Vector2(r.size.x - rad, r.size.y - rad),
		r.position + Vector2(rad, r.size.y - rad), r.position + Vector2(rad, rad)]
	var starts := [-PI * 0.5, 0.0, PI * 0.5, PI]
	for k in 4:
		for i in 7:
			var a: float = starts[k] + (PI * 0.5) * i / 6.0
			pts.append(corners[k] + Vector2(cos(a), sin(a)) * rad)
	return pts


func _rrect(x0: float, y0: float, x1: float, y1: float, rad: float, col: Color) -> void:
	_fill(_rrect_pts(Rect2(_p(x0, y0), Vector2(x1 - x0, y1 - y0) * _s), rad * _s), col)


## Polygon with rounded corners: fill + stroke of width w around it.
func _round_poly(arr: Array, w: float, col: Color) -> void:
	var pts := _pts(arr)
	_fill(pts, col)
	_stroke(pts, w * _s, col, true)


func _star_pts(c: Vector2, ro: float, ri: float, n: int = 5, rot: float = -PI * 0.5) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n * 2:
		var a := rot + PI * i / n
		var r := ro if i % 2 == 0 else ri
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


func _heart_pts(c: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 40:
		var t := TAU * i / 40.0
		var x := 16.0 * pow(sin(t), 3)
		var y := -(13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t))
		pts.append(c + Vector2(x, y) * s / 17.0)
	return pts


# ------------------------------------------------------------------------------------------------ icons

func _draw_icon() -> void:
	var c := _col
	var d := _detail
	match icon:
		"pause":
			_rrect(0.22, 0.16, 0.42, 0.84, 0.07, c)
			_rrect(0.58, 0.16, 0.78, 0.84, 0.07, c)
		"play":
			_round_poly([0.32, 0.2, 0.8, 0.5, 0.32, 0.8], 0.12, c)
		"back":
			_stroke(_pts([0.62, 0.18, 0.3, 0.5, 0.62, 0.82]), 0.17 * _s, c)
		"home":
			_stroke(_pts([0.12, 0.5, 0.5, 0.15, 0.88, 0.5]), 0.12 * _s, c)
			_round_poly([0.26, 0.48, 0.74, 0.48, 0.74, 0.84, 0.6, 0.84, 0.6, 0.64, 0.4, 0.64, 0.4, 0.84, 0.26, 0.84], 0.06, c)
		"restart":
			var cc := _p(0.5, 0.54)
			var rr := 0.3 * _s
			var ah := -PI * 0.5
			_arc(cc, rr, ah - PI * 1.55, ah - 0.12, 0.13 * _s, c)
			var pt := cc + Vector2.from_angle(ah) * rr
			var tg := Vector2(1, 0)
			var nm := Vector2(0, 1)
			var head := PackedVector2Array([pt + tg * 0.17 * _s, pt - nm * 0.16 * _s - tg * 0.05 * _s, pt + nm * 0.16 * _s - tg * 0.05 * _s])
			_fill(head, c)
			_stroke(head, 0.05 * _s, c, true)
		"settings":
			var gc := _p(0.5, 0.5)
			for i in 8:
				var a := TAU * i / 8.0
				var dv := Vector2.from_angle(a)
				var tv := dv.orthogonal()
				var tooth := PackedVector2Array([gc + dv * 0.27 * _s + tv * 0.09 * _s, gc + dv * 0.43 * _s + tv * 0.065 * _s,
					gc + dv * 0.43 * _s - tv * 0.065 * _s, gc + dv * 0.27 * _s - tv * 0.09 * _s])
				_fill(tooth, c)
				_stroke(tooth, 0.03 * _s, c, true)
			_arc(gc, 0.235 * _s, 0.0, TAU, 0.15 * _s, c, false)
		"star":
			var sp := _star_pts(_p(0.5, 0.53), 0.42 * _s, 0.2 * _s)
			_fill(sp, c)
			_stroke(sp, 0.07 * _s, c, true)
		"coin":
			_draw_coin()
		"heart":
			_fill(_heart_pts(_p(0.5, 0.52), 0.42 * _s), c)
			if not _flat:
				_ellipse(_p(0.32, 0.36), 0.07 * _s, 0.045 * _s, Color(1, 1, 1, 0.45 * c.a), -0.6)
		"lock":
			_arc(_p(0.5, 0.42), 0.17 * _s, PI, TAU, 0.1 * _s, c, false)
			_stroke(_pts([0.33, 0.42, 0.33, 0.5]), 0.1 * _s, c)
			_stroke(_pts([0.67, 0.42, 0.67, 0.5]), 0.1 * _s, c)
			_rrect(0.2, 0.46, 0.8, 0.88, 0.1, c)
			if not _flat:
				_disc(_p(0.5, 0.63), 0.065 * _s, d)
				_stroke(_pts([0.5, 0.64, 0.5, 0.75]), 0.06 * _s, d)
		"check":
			_stroke(_pts([0.18, 0.52, 0.41, 0.75, 0.82, 0.28]), 0.15 * _s, c)
		"plus":
			_stroke(_pts([0.5, 0.2, 0.5, 0.8]), 0.15 * _s, c)
			_stroke(_pts([0.2, 0.5, 0.8, 0.5]), 0.15 * _s, c)
		"close":
			_stroke(_pts([0.24, 0.24, 0.76, 0.76]), 0.15 * _s, c)
			_stroke(_pts([0.76, 0.24, 0.24, 0.76]), 0.15 * _s, c)
		"music", "music_off":
			_ellipse(_p(0.3, 0.74), 0.13 * _s, 0.1 * _s, c, -0.35)
			_ellipse(_p(0.72, 0.66), 0.13 * _s, 0.1 * _s, c, -0.35)
			_stroke(_pts([0.405, 0.72, 0.405, 0.24]), 0.07 * _s, c)
			_stroke(_pts([0.825, 0.64, 0.825, 0.16]), 0.07 * _s, c)
			_round_poly([0.405, 0.2, 0.825, 0.12, 0.825, 0.26, 0.405, 0.34], 0.05, c)
			if icon == "music_off":
				_slash(c)
		"sound", "sound_off":
			_round_poly([0.12, 0.38, 0.28, 0.38, 0.5, 0.18, 0.5, 0.82, 0.28, 0.62, 0.12, 0.62], 0.07, c)
			if icon == "sound":
				_arc(_p(0.5, 0.5), 0.16 * _s, -PI * 0.3, PI * 0.3, 0.08 * _s, c)
				_arc(_p(0.5, 0.5), 0.31 * _s, -PI * 0.32, PI * 0.32, 0.08 * _s, c)
			else:
				_stroke(_pts([0.64, 0.36, 0.88, 0.64]), 0.09 * _s, c)
				_stroke(_pts([0.88, 0.36, 0.64, 0.64]), 0.09 * _s, c)
		"vibrate":
			_rrect(0.32, 0.14, 0.68, 0.86, 0.09, c)
			if not _flat:
				_rrect(0.38, 0.22, 0.62, 0.7, 0.04, d)
			_stroke(_pts([0.2, 0.3, 0.13, 0.4, 0.2, 0.5, 0.13, 0.6, 0.2, 0.7]), 0.05 * _s, c)
			_stroke(_pts([0.8, 0.3, 0.87, 0.4, 0.8, 0.5, 0.87, 0.6, 0.8, 0.7]), 0.05 * _s, c)
		"trophy":
			var cup := PackedVector2Array()
			cup.append(_p(0.24, 0.16))
			cup.append(_p(0.76, 0.16))
			for i in 13:
				var a := PI * i / 12.0
				cup.append(_p(0.5 + cos(a) * 0.26, 0.3 + sin(a) * 0.3))
			_fill(cup, c)
			_stroke(PackedVector2Array([cup[0], cup[1]]), 0.06 * _s, c)
			_arc(_p(0.24, 0.34), 0.12 * _s, PI * 0.5, PI * 1.5, 0.06 * _s, c)
			_arc(_p(0.76, 0.34), 0.12 * _s, -PI * 0.5, PI * 0.5, 0.06 * _s, c)
			_rrect(0.44, 0.56, 0.56, 0.74, 0.02, c)
			_rrect(0.28, 0.72, 0.72, 0.87, 0.05, c)
			if not _flat:
				var st := _star_pts(_p(0.5, 0.33), 0.11 * _s, 0.05 * _s)
				_fill(st, d)
		"calendar":
			_rrect(0.14, 0.2, 0.86, 0.86, 0.1, c)
			if not _flat:
				_rrect(0.14, 0.2, 0.86, 0.36, 0.0, d)
				_rrect(0.14, 0.2, 0.86, 0.3, 0.1, d)
				for gy in 2:
					for gx in 3:
						_rrect(0.24 + gx * 0.19, 0.46 + gy * 0.17, 0.36 + gx * 0.19, 0.57 + gy * 0.17, 0.025, d)
			_stroke(_pts([0.33, 0.12, 0.33, 0.26]), 0.08 * _s, c)
			_stroke(_pts([0.67, 0.12, 0.67, 0.26]), 0.08 * _s, c)
		"palette":
			var pal := PackedVector2Array()
			for i in 40:
				var a := TAU * i / 40.0
				var r := 0.4
				var dd := absf(angle_difference(a, PI * 0.28))
				if dd < 0.55:
					r -= 0.14 * (1.0 - dd / 0.55)
				pal.append(_p(0.5 + cos(a) * r * 1.05, 0.5 + sin(a) * r * 0.92))
			_fill(pal, c)
			if not _flat:
				_disc(_p(0.33, 0.36), 0.075 * _s, Color("ff6fa8"))
				_disc(_p(0.54, 0.27), 0.075 * _s, Color("ffd23f"))
				_disc(_p(0.74, 0.4), 0.075 * _s, Color("3fd8b4"))
				_disc(_p(0.3, 0.6), 0.075 * _s, Color("5ab8ff"))
		"shirt":
			_round_poly([0.32, 0.17, 0.42, 0.17, 0.5, 0.25, 0.58, 0.17, 0.68, 0.17, 0.88, 0.36, 0.77, 0.48, 0.7, 0.42,
				0.7, 0.85, 0.3, 0.85, 0.3, 0.42, 0.23, 0.48, 0.12, 0.36], 0.06, c)
		"chart":
			_rrect(0.15, 0.56, 0.35, 0.86, 0.05, c)
			_rrect(0.4, 0.34, 0.6, 0.86, 0.05, c)
			_rrect(0.65, 0.14, 0.85, 0.86, 0.05, c)
		"split":
			_disc(_p(0.3, 0.57), 0.2 * _s, c)
			_disc(_p(0.7, 0.43), 0.2 * _s, c)
			if not _flat:
				_disc(_p(0.25, 0.51), 0.045 * _s, d)
				_disc(_p(0.65, 0.37), 0.045 * _s, d)
			_stroke(_pts([0.12, 0.2, 0.22, 0.14]), 0.06 * _s, c)
			_stroke(_pts([0.78, 0.86, 0.88, 0.8]), 0.06 * _s, c)
		"squeeze":
			_ellipse(_p(0.5, 0.5), 0.15 * _s, 0.36 * _s, c)
			_stroke(_pts([0.08, 0.36, 0.22, 0.5, 0.08, 0.64]), 0.08 * _s, c)
			_stroke(_pts([0.92, 0.36, 0.78, 0.5, 0.92, 0.64]), 0.08 * _s, c)
		"gift":
			_rrect(0.18, 0.44, 0.82, 0.86, 0.06, c)
			_rrect(0.12, 0.3, 0.88, 0.46, 0.06, c)
			if not _flat:
				_rrect(0.44, 0.3, 0.56, 0.86, 0.0, d)
				_rrect(0.18, 0.46, 0.82, 0.5, 0.0, Color(d, d.a * 0.5))
			_ellipse(_p(0.37, 0.22), 0.13 * _s, 0.075 * _s, c, 0.5)
			_ellipse(_p(0.63, 0.22), 0.13 * _s, 0.075 * _s, c, -0.5)
			_disc(_p(0.5, 0.27), 0.06 * _s, c)
		"drop":
			var dp := PackedVector2Array()
			dp.append(_p(0.5, 0.1))
			for i in 25:
				var a := lerpf(-PI * 0.2, PI * 1.2, i / 24.0)
				dp.append(_p(0.5 + cos(a) * 0.28, 0.6 + sin(a) * 0.28))
			_fill(dp, c)
			if not _flat:
				_ellipse(_p(0.39, 0.58), 0.05 * _s, 0.09 * _s, Color(1, 1, 1, 0.55 * c.a), 0.3)
		"eye":
			var al := PackedVector2Array()
			for i in 17:
				var t := i / 16.0
				al.append(_p(lerpf(0.1, 0.9, t), 0.5 - sin(t * PI) * 0.28))
			for i in range(15, 0, -1):
				var t := i / 16.0
				al.append(_p(lerpf(0.1, 0.9, t), 0.5 + sin(t * PI) * 0.28))
			_stroke(al, 0.075 * _s, c, true)
			_disc(_p(0.5, 0.5), 0.15 * _s, c)
			if not _flat:
				_disc(_p(0.45, 0.45), 0.045 * _s, d)
		"sparkle":
			var s1 := _four_star(_p(0.42, 0.56), 0.36 * _s)
			_fill(s1, c)
			var s2 := _four_star(_p(0.78, 0.2), 0.16 * _s)
			_fill(s2, c)
			_disc(_p(0.8, 0.74), 0.06 * _s, c)
		"flag":
			_stroke(_pts([0.24, 0.14, 0.24, 0.88]), 0.08 * _s, c)
			var fl := PackedVector2Array()
			for i in 13:
				var t := i / 12.0
				fl.append(_p(0.27 + t * 0.56, 0.17 + sin(t * TAU) * 0.04))
			for i in range(12, -1, -1):
				var t := i / 12.0
				fl.append(_p(0.27 + t * 0.56, 0.52 + sin(t * TAU) * 0.04))
			_fill(fl, c)
		"target":
			_arc(_p(0.5, 0.5), 0.36 * _s, 0.0, TAU, 0.1 * _s, c, false)
			_arc(_p(0.5, 0.5), 0.19 * _s, 0.0, TAU, 0.09 * _s, c, false)
			_disc(_p(0.5, 0.5), 0.07 * _s, c)
		"clock":
			_arc(_p(0.5, 0.5), 0.36 * _s, 0.0, TAU, 0.1 * _s, c, false)
			_stroke(_pts([0.5, 0.5, 0.5, 0.29]), 0.08 * _s, c)
			_stroke(_pts([0.5, 0.5, 0.65, 0.58]), 0.08 * _s, c)
		"bolt":
			_round_poly([0.6, 0.1, 0.22, 0.56, 0.47, 0.56, 0.38, 0.9, 0.78, 0.42, 0.53, 0.42, 0.64, 0.1], 0.05, c)
		"info":
			_disc(_p(0.5, 0.5), 0.42 * _s, c)
			if not _flat:
				_disc(_p(0.5, 0.3), 0.065 * _s, d)
				_stroke(_pts([0.5, 0.45, 0.5, 0.72]), 0.11 * _s, d)
		"skull":
			_disc(_p(0.5, 0.44), 0.33 * _s, c)
			_rrect(0.33, 0.55, 0.67, 0.84, 0.07, c)
			if not _flat:
				_disc(_p(0.37, 0.46), 0.085 * _s, d)
				_disc(_p(0.63, 0.46), 0.085 * _s, d)
				_stroke(_pts([0.44, 0.72, 0.44, 0.8]), 0.04 * _s, d)
				_stroke(_pts([0.56, 0.72, 0.56, 0.8]), 0.04 * _s, d)
		"flame":
			_fill(_flame_pts(0.3, 0.68, 0.15, 0.2, -0.6), c)
			_fill(_flame_pts(0.56, 0.62, 0.28, 0.3, 0.9), c)
			if not _flat:
				_fill(_flame_pts(0.55, 0.72, 0.13, 0.12, 0.5), d)
		"capsule":
			_disc(_p(0.5, 0.5), 0.4 * _s, c)
			if not _flat:
				var hp := PackedVector2Array()
				for i in 25:
					var a := PI + PI * i / 24.0
					hp.append(_p(0.5, 0.5) + Vector2(cos(a), sin(a)) * 0.4 * _s)
				_fill(hp, d)
				_stroke(_pts([0.1, 0.5, 0.9, 0.5]), 0.07 * _s, c)
				_disc(_p(0.36, 0.33), 0.06 * _s, Color(1, 1, 1, 0.8 * c.a))
		"dice":
			_rrect(0.14, 0.14, 0.86, 0.86, 0.16, c)
			if not _flat:
				for q in [[0.32, 0.32], [0.68, 0.32], [0.5, 0.5], [0.32, 0.68], [0.68, 0.68]]:
					_disc(_p(q[0], q[1]), 0.075 * _s, d)
		"crown":
			_round_poly([0.12, 0.3, 0.32, 0.5, 0.5, 0.2, 0.68, 0.5, 0.88, 0.3, 0.8, 0.78, 0.2, 0.78], 0.06, c)
			if not _flat:
				_disc(_p(0.5, 0.6), 0.06 * _s, d)
		"chest":
			_rrect(0.12, 0.44, 0.88, 0.86, 0.07, c)
			var lid := PackedVector2Array()
			for i in 17:
				var a := PI + PI * i / 16.0
				lid.append(_p(0.5 + cos(a) * 0.38, 0.42 + sin(a) * 0.22))
			lid.append(_p(0.88, 0.46))
			lid.append(_p(0.12, 0.46))
			_fill(lid, c)
			if not _flat:
				_rrect(0.12, 0.43, 0.88, 0.5, 0.0, d)
				_rrect(0.42, 0.38, 0.58, 0.6, 0.04, d)
				_disc(_p(0.5, 0.5), 0.035 * _s, c)
		"ticket":
			var tk := PackedVector2Array()
			for q in [[0.1, 0.26], [0.9, 0.26]]:
				tk.append(_p(q[0], q[1]))
			for i in 9:
				var a := -PI * 0.5 - PI * i / 8.0
				tk.append(_p(0.9 + cos(a) * 0.08, 0.5 + sin(a) * 0.08))
			tk.append(_p(0.9, 0.74))
			tk.append(_p(0.1, 0.74))
			for i in 9:
				var a := PI * 0.5 - PI * i / 8.0
				tk.append(_p(0.1 + cos(a) * 0.08, 0.5 + sin(a) * 0.08))
			_fill(tk, c)
			if not _flat:
				for i in 4:
					_disc(_p(0.66, 0.33 + i * 0.113), 0.022 * _s, d)
				_fill(_star_pts(_p(0.4, 0.5), 0.15 * _s, 0.065 * _s), d)
		"hat":
			_ellipse(_p(0.5, 0.74), 0.4 * _s, 0.1 * _s, c)
			_round_poly([0.28, 0.74, 0.32, 0.2, 0.68, 0.2, 0.72, 0.74], 0.05, c)
			if not _flat:
				_rrect(0.31, 0.56, 0.69, 0.66, 0.0, d)
		"map":
			_round_poly([0.1, 0.22, 0.36, 0.14, 0.64, 0.24, 0.9, 0.16, 0.9, 0.78, 0.64, 0.86, 0.36, 0.76, 0.1, 0.84], 0.04, c)
			if not _flat:
				_stroke(_pts([0.36, 0.16, 0.36, 0.76]), 0.03 * _s, d)
				_stroke(_pts([0.64, 0.24, 0.64, 0.84]), 0.03 * _s, d)
				_stroke(_pts([0.2, 0.66, 0.34, 0.52, 0.5, 0.6, 0.64, 0.42]), 0.045 * _s, d)
				_stroke(_pts([0.68, 0.3, 0.8, 0.42]), 0.045 * _s, d)
				_stroke(_pts([0.8, 0.3, 0.68, 0.42]), 0.045 * _s, d)
		"magnet":
			_arc(_p(0.5, 0.46), 0.25 * _s, 0.0, PI, 0.2 * _s, c, false)
			_rrect(0.15, 0.2, 0.35, 0.47, 0.0, c)
			_rrect(0.65, 0.2, 0.85, 0.47, 0.0, c)
			if not _flat:
				_rrect(0.15, 0.14, 0.35, 0.3, 0.03, d)
				_rrect(0.65, 0.14, 0.85, 0.3, 0.03, d)
			else:
				_rrect(0.15, 0.14, 0.35, 0.3, 0.03, c)
				_rrect(0.65, 0.14, 0.85, 0.3, 0.03, c)
		"shield":
			var sh := PackedVector2Array()
			sh.append(_p(0.5, 0.1))
			for i in 13:
				var t := i / 12.0
				var q := Vector2(0.84, 0.22).lerp(Vector2(0.84, 0.66), t).lerp(Vector2(0.84, 0.66).lerp(Vector2(0.5, 0.9), t), t)
				sh.append(_p(q.x, q.y))
			for i in range(11, -1, -1):
				var t := i / 12.0
				var q := Vector2(0.16, 0.22).lerp(Vector2(0.16, 0.66), t).lerp(Vector2(0.16, 0.66).lerp(Vector2(0.5, 0.9), t), t)
				sh.append(_p(q.x, q.y))
			_fill(sh, c)
			if not _flat:
				_fill(_star_pts(_p(0.5, 0.45), 0.17 * _s, 0.075 * _s), d)
		"double":
			_stroke(_pts([0.1, 0.5, 0.32, 0.74]), 0.08 * _s, c)
			_stroke(_pts([0.32, 0.5, 0.1, 0.74]), 0.08 * _s, c)
			var tc := _p(0.66, 0.36)
			var two := PackedVector2Array()
			for k in 15:
				var a := PI * 1.08 + PI * 1.17 * k / 14.0
				two.append(tc + Vector2(cos(a), sin(a)) * 0.18 * _s)
			two.append(_p(0.46, 0.8))
			two.append(_p(0.88, 0.8))
			_stroke(two, 0.11 * _s, c)
		"giant":
			_stroke(_pts([0.12, 0.34, 0.12, 0.12, 0.34, 0.12]), 0.08 * _s, c)
			_stroke(_pts([0.66, 0.12, 0.88, 0.12, 0.88, 0.34]), 0.08 * _s, c)
			_stroke(_pts([0.12, 0.66, 0.12, 0.88, 0.34, 0.88]), 0.08 * _s, c)
			_stroke(_pts([0.66, 0.88, 0.88, 0.88, 0.88, 0.66]), 0.08 * _s, c)
			_stroke(_pts([0.2, 0.2, 0.36, 0.36]), 0.07 * _s, c)
			_stroke(_pts([0.8, 0.8, 0.64, 0.64]), 0.07 * _s, c)
			_ellipse(_p(0.5, 0.52), 0.2 * _s, 0.17 * _s, c)
		"ghost":
			var gh := PackedVector2Array()
			for i in 17:
				var a := PI + PI * i / 16.0
				gh.append(_p(0.5 + cos(a) * 0.32, 0.44 + sin(a) * 0.32))
			for i in 13:
				var t := i / 12.0
				gh.append(_p(0.82 - t * 0.64, 0.84 - absf(sin(t * PI * 3.0)) * 0.08))
			_fill(gh, c)
			if not _flat:
				_ellipse(_p(0.4, 0.44), 0.05 * _s, 0.075 * _s, d)
				_ellipse(_p(0.6, 0.44), 0.05 * _s, 0.075 * _s, d)
		"hourglass":
			_rrect(0.2, 0.1, 0.8, 0.2, 0.04, c)
			_rrect(0.2, 0.8, 0.8, 0.9, 0.04, c)
			_fill(_pts([0.28, 0.2, 0.72, 0.2, 0.54, 0.5, 0.72, 0.8, 0.28, 0.8, 0.46, 0.5]), c)
			if not _flat:
				_fill(_pts([0.36, 0.28, 0.64, 0.28, 0.5, 0.44]), d)
				_fill(_pts([0.5, 0.6, 0.66, 0.76, 0.34, 0.76]), d)
		"cart":
			_stroke(_pts([0.06, 0.18, 0.2, 0.18, 0.3, 0.64, 0.8, 0.64]), 0.08 * _s, c)
			_round_poly([0.24, 0.28, 0.9, 0.28, 0.82, 0.56, 0.3, 0.56], 0.04, c)
			_disc(_p(0.36, 0.8), 0.085 * _s, c)
			_disc(_p(0.74, 0.8), 0.085 * _s, c)
		_:
			_disc(_p(0.5, 0.5), 0.35 * _s, c)


func _flame_pts(cx: float, cy: float, r: float, tip: float, lean: float = 0.2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 40:
		var a := TAU * i / 40.0
		var sa := sin(a)
		var x := cx + cos(a) * r
		var y := cy + sa * r
		if sa < 0.0:
			var u := -sa
			y = cy - u * r - pow(u, 4.0) * tip
			x += u * u * u * r * lean
		pts.append(_p(x, y))
	return pts


func _four_star(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := 48
	for i in n:
		var a := TAU * i / n
		# superellipse-ish astroid: |x|^(2/3)+|y|^(2/3)=r^(2/3)
		var ca := cos(a)
		var sa := sin(a)
		var k := pow(pow(absf(ca), 0.6) + pow(absf(sa), 0.6), -1.0 / 0.6)
		pts.append(c + Vector2(ca, sa) * r * k)
	return pts


func _slash(c: Color) -> void:
	var bg := Color(_detail_of(c), c.a)
	if not _flat:
		_stroke(_pts([0.14, 0.14, 0.86, 0.86]), 0.16 * _s, bg)
	_stroke(_pts([0.14, 0.14, 0.86, 0.86]), 0.09 * _s, c)


func _draw_coin() -> void:
	var cc := _p(0.5, 0.5)
	if _flat:
		_disc(cc, 0.44 * _s, _col)
		return
	var tint := color
	var gold := Color("ffc531")
	var rim := Color("e38f0c")
	var inner := Color("ffd95a")
	var mark := Color("f0a417")
	if tint != Color.WHITE:
		gold = gold.lerp(tint, 0.85)
		rim = rim.lerp(tint.darkened(0.3), 0.85)
		inner = inner.lerp(tint.lightened(0.1), 0.85)
		mark = mark.lerp(tint.darkened(0.15), 0.85)
	_disc(cc + Vector2(0, 0.03 * _s), 0.44 * _s, rim)
	_disc(cc, 0.44 * _s, gold)
	_disc(cc, 0.33 * _s, inner)
	_arc(cc, 0.33 * _s, 0.0, TAU, 0.035 * _s, rim.lerp(gold, 0.4), false)
	# embossed goo droplet
	var dp := PackedVector2Array()
	dp.append(cc + Vector2(0, -0.2) * _s)
	for i in 19:
		var a := lerpf(-PI * 0.18, PI * 1.18, i / 18.0)
		dp.append(cc + Vector2(cos(a) * 0.13, 0.06 + sin(a) * 0.13) * _s)
	_fill(dp, mark)
	# highlight
	_arc(cc, 0.37 * _s, PI * 1.1, PI * 1.45, 0.05 * _s, Color(1, 1, 1, 0.75))
