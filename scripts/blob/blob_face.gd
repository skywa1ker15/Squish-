extends Node2D
## Blob face + outline + shield ring. Child of Blob, drawn unshaded on top of the jelly body.
## Drawn in a "design" frame: origin at the face centre, units where the body radius is 46.

const Art := preload("res://scripts/blob/blob_art.gd")

const INK := Color("2a1631")
const INK_LIGHT := Color("f3e9ff")
const WHITE := Color("fffdfc")
const MOUTH := Color("5b1433")
const TONGUE := Color("ff7f9d")
const BLUSH := Color(1.0, 0.36, 0.55, 0.42)
const GOLD := Color("ffcf3a")
const GOLD_DARK := Color("d8890f")
const HEART := Color("ff3d7a")
const HEART_DARK := Color("b8124f")
const DESIGN_R := 46.0

var eye_style := "classic"
var auto_blink := true
var outline_color := Color("a8346a")
var body_color := Color("ff7eb6")

# shape (set by Blob each draw)
var _outline := PackedVector2Array()
var _closed := PackedVector2Array()
var _c := Vector2.ZERO
var _half := Vector2(46, 46)
var _bbc := Vector2.ZERO

# state pulled from the blob in tick()
var _radius := 46.0
var _vel := Vector2.ZERO
var _expr := "idle"
var _shield := 0.0
var _rot := 0.0
var _t := 0.0
var _look := Vector2.ZERO
var _glance := Vector2.ZERO
var _glance_cd := 1.5
var _blink_cd := 2.5
var _blink_t := -1.0
var _double_blink := false
var _prev_vel := Vector2.ZERO
var _body_acc := Vector2.ZERO
var _gp: Array[Vector2] = [Vector2(0, 3), Vector2(0, 3)]
var _gv: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _xf := Transform2D.IDENTITY
var _rng := RandomNumberGenerator.new()
var _ink := INK


func _init() -> void:
	_rng.randomize()
	_blink_cd = _rng.randf_range(1.0, 4.0)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func set_shape(outline: PackedVector2Array, c: Vector2, half: Vector2, bbc: Vector2) -> void:
	_outline = outline
	_c = c
	_half = half
	_bbc = bbc


func blink_now() -> void:
	_blink_t = 0.0


func tick(delta: float, b) -> void:
	_t += delta
	_ink = INK if body_color.get_luminance() > 0.2 else INK_LIGHT
	_radius = b.radius
	_vel = b.velocity
	_expr = b.get_display_expression()
	_shield = b._shield
	_rot = b._rot
	if delta > 0.0:
		var acc: Vector2 = (_vel - _prev_vel) / delta
		_body_acc = _body_acc.lerp(acc.limit_length(30000.0), 0.5)
	_prev_vel = _vel

	# where the pupils look
	var want: Vector2 = b.look_dir
	if want == Vector2.ZERO:
		want = _vel / 700.0
		if _vel.length() < 80.0:
			_glance_cd -= delta
			if _glance_cd <= 0.0:
				_glance_cd = _rng.randf_range(1.2, 3.4)
				_glance = Vector2.ZERO if _rng.randf() < 0.35 else Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.4, 0.9)
			want += _glance
	want = want.limit_length(1.0)
	_look = _look.lerp(want, 1.0 - exp(-12.0 * delta))

	# blinks
	if _blink_t >= 0.0:
		_blink_t += delta
		if _blink_t > 0.15:
			_blink_t = -1.0
			if _double_blink:
				_double_blink = false
				_blink_cd = 0.12
			else:
				_blink_cd = _rng.randf_range(2.0, 5.5)
				_double_blink = _rng.randf() < 0.2
	elif auto_blink:
		_blink_cd -= delta
		if _blink_cd <= 0.0:
			_blink_t = 0.0

	# googly pupils: gravity + inertia from body acceleration, bouncing inside the eye
	if eye_style == "googly":
		var f := maxf(_radius / DESIGN_R, 0.2)
		for i in 2:
			var a := Vector2(0, 700.0) - _body_acc / f * 0.55
			var v := _gv[i] + a * delta
			v *= exp(-1.2 * delta)
			var p := _gp[i] + v * delta
			var lim := 5.6 if i == 0 else 4.8
			var pl := p.length()
			if pl > lim:
				var nrm := p / pl
				p = nrm * lim
				var vn := v.dot(nrm)
				if vn > 0.0:
					v -= nrm * vn * 1.55
				v *= 0.97
			_gp[i] = p
			_gv[i] = v


func _blink_open() -> float:
	if _blink_t < 0.0:
		return 1.0
	var k := clampf(_blink_t / 0.15, 0.0, 1.0)
	return 1.0 - sin(k * PI)


func _draw() -> void:
	var m := _outline.size()
	if m < 3:
		return
	var f := maxf(_radius / DESIGN_R, 0.15)
	# outline
	if _closed.size() != m + 1:
		_closed.resize(m + 1)
	for i in m:
		_closed[i] = _outline[i]
	_closed[m] = _outline[0]
	draw_polyline(_closed, outline_color, clampf(1.6 + 1.4 * f, 1.6, 4.4), true)

	var wr := clampf(_half.x / (_radius), 0.35, 1.8)
	var hr := clampf(_half.y / (_radius), 0.35, 1.8)
	var spd := _vel.length()
	var lean := (_vel / 1500.0).limit_length(1.0) * Vector2(5.0, 3.5) * f
	var fc := Vector2(_c.x, _c.y - _half.y * 0.1) + lean
	var rot := _rot * 0.7 + clampf(_vel.x / 4000.0, -0.1, 0.1)
	_xf = Transform2D(rot, Vector2(f, f), 0.0, fc)
	draw_set_transform_matrix(_xf)

	var e := _expr
	var eye_dx := 17.0 * wr
	var eye_y := -4.0 * hr
	var mouth_y := 13.5 * hr
	var sw := sqrt(wr)
	var sh := sqrt(hr)

	# cheeks
	var blush := BLUSH
	if e == "happy" or e == "excited":
		blush.a = 0.62
	elif e == "hurt" or e == "dizzy":
		blush.a = 0.25
	if eye_style != "cyclops":
		for s in [-1.0, 1.0]:
			_soft(Vector2(s * (eye_dx + 5.0 * wr), eye_y + 11.5 * hr), Vector2(14.0 * sw, 8.0 * sh), blush)
	else:
		for s in [-1.0, 1.0]:
			_soft(Vector2(s * 19.0 * wr, eye_y + 12.0 * hr), Vector2(13.0 * sw, 7.5 * sh), blush)

	_draw_eyes(e, eye_dx, eye_y, sw, sh, wr, hr)
	_draw_mouth(e, Vector2(0, mouth_y), clampf(wr, 0.6, 1.3), spd)
	_draw_extras(e, wr, hr, f)
	draw_set_transform_matrix(Transform2D.IDENTITY)

	if _shield > 0.01:
		var rr := maxf(_half.x, _half.y) * 1.22 + 4.0 * f
		var pulse := 1.0 + 0.03 * sin(_t * 5.0)
		rr *= pulse
		draw_arc(_bbc, rr, 0.0, TAU, 56, Color(0.85, 1.0, 0.96, 0.6 * _shield), maxf(1.5, 2.6 * f), true)
		draw_arc(_bbc, rr - 4.0 * f, -2.55, -1.55, 16, Color(1, 1, 1, 0.8 * _shield), maxf(1.5, 3.2 * f), true)
		for i in 3:
			var a := _t * 1.4 + TAU * float(i) / 3.0
			var sp := _bbc + Vector2(cos(a), sin(a)) * rr
			var tw := 0.6 + 0.4 * sin(_t * 7.0 + i * 2.0)
			Art.stamp(self, "twinkle", sp, Vector2.ONE * 14.0 * f * tw, Color(1, 1, 1, 0.9 * _shield), _t)


# ---------------------------------------------------------------- primitives (face frame)

func _soft(p: Vector2, size: Vector2, col: Color) -> void:
	draw_texture_rect(Art.tex("soft"), Rect2(p - size * 0.5, size), false, col)


func _disc(p: Vector2, r: float, col: Color) -> void:
	draw_texture_rect(Art.tex("disc"), Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, col)


func _oval(p: Vector2, rx: float, ry: float, col: Color) -> void:
	draw_texture_rect(Art.tex("disc"), Rect2(p - Vector2(rx, ry), Vector2(rx, ry) * 2.0), false, col)


func _stamp_rot(kind: String, p: Vector2, size: Vector2, col: Color, rot: float) -> void:
	draw_set_transform_matrix(_xf * Transform2D(rot, p))
	draw_texture_rect(Art.tex(kind), Rect2(-size * 0.5, size), false, col)
	draw_set_transform_matrix(_xf)


func _stroke(pts: PackedVector2Array, col: Color, w: float) -> void:
	draw_polyline(pts, col, w, true)
	_disc(pts[0], w * 0.5, col)
	_disc(pts[pts.size() - 1], w * 0.5, col)


# ---------------------------------------------------------------- eyes

func _draw_eyes(e: String, dx: float, ey: float, sw: float, sh: float, wr: float, hr: float) -> void:
	var cyc := eye_style == "cyclops"
	var centers: Array[Vector2] = []
	if cyc:
		centers.append(Vector2(0, ey - 1.0))
	else:
		centers.append(Vector2(-dx, ey))
		centers.append(Vector2(dx, ey))
	var rx := (15.0 if cyc else 10.2) * sw
	var ry := (17.0 if cyc else 12.4) * sh

	# expression overrides (glasses stay on)
	if eye_style != "shades":
		if e == "happy" or e == "excited" and eye_style == "dot":
			for c in centers:
				_stroke(Art.quad_points(c + Vector2(-rx * 0.95, ry * 0.3), c + Vector2(0, -ry * 1.15), c + Vector2(rx * 0.95, ry * 0.3), 12), _ink, 3.2)
			return
		if e == "hurt":
			for i in centers.size():
				var c := centers[i]
				var s := 1.0 if (i == 0 and not cyc) else -1.0
				if cyc:
					s = 1.0
				var pts := PackedVector2Array([c + Vector2(-s * rx * 0.75, -ry * 0.62), c + Vector2(s * rx * 0.6, 0), c + Vector2(-s * rx * 0.75, ry * 0.62)])
				_stroke(pts, _ink, 3.2)
			return
		if e == "dizzy":
			for i in centers.size():
				var c := centers[i]
				var s := 1.0 if i == 0 else -1.0
				var pts := PackedVector2Array()
				for k in 30:
					var t := float(k) / 29.0
					var a := t * TAU * 1.9 * s + _t * 7.0 * s
					pts.append(c + Vector2(cos(a) * rx, sin(a) * ry) * (0.12 + 0.85 * t))
				draw_polyline(pts, _ink, 2.4, true)
			return
		if e == "sleepy":
			for i in centers.size():
				var c := centers[i]
				_stroke(Art.quad_points(c + Vector2(-rx * 0.95, -ry * 0.05), c + Vector2(0, ry * 0.8), c + Vector2(rx * 0.95, -ry * 0.05), 12), _ink, 3.0)
				var s := -1.0 if i == 0 else 1.0
				_stroke(PackedVector2Array([c + Vector2(s * rx * 0.9, ry * 0.02), c + Vector2(s * rx * 1.25, -ry * 0.2)]), _ink, 2.2)
			return

	var open := _blink_open()
	var lid := 1.0          # 1 = fully open lids
	var slope := 0.0        # inner-corner slant of the top lid
	var bot := 0.0          # lower lid raise (0..1)
	var scale := 1.0
	var pupil := 1.0
	match e:
		"surprised":
			scale = 1.16
			pupil = 0.62
		"excited":
			scale = 1.08
			pupil = 1.12
		"squint":
			lid = 0.5
			bot = 0.5
			pupil = 0.9
		"determined":
			lid = 0.78
			slope = 0.45
		"happy":
			bot = 0.3
	if eye_style == "sleepy":
		lid = minf(lid, 0.56)
	elif eye_style == "angry":
		slope = maxf(slope, 0.62)
		lid = minf(lid, 0.85)
		pupil *= 0.88

	var look := _look
	match eye_style:
		"shades":
			_draw_shades(centers, rx, ry, e, wr)
		"dot":
			for c in centers:
				var dc := c + look * Vector2(1.8, 1.4) + Vector2(0, 2.0)
				var drx := 3.9 * sw * scale
				var dry := 5.0 * sh * scale * maxf(open, 0.12)
				if open < 0.2:
					_stroke(Art.quad_points(dc + Vector2(-4.0, 0), dc + Vector2(0, 2.2), dc + Vector2(4.0, 0), 6), _ink, 2.4)
				else:
					Art.aa_polygon(self, Art.ellipse_points(dc, drx, dry, 18), _ink)
					_disc(dc + Vector2(-drx * 0.32, -dry * 0.4), drx * 0.36, WHITE)
		"heart":
			var beat := 1.0 + 0.12 * pow(maxf(0.0, sin(_t * 5.5)), 8.0)
			for c in centers:
				var hc := c + look * Vector2(1.6, 1.2)
				var hs := rx * 1.08 * scale * beat
				if open < 0.2:
					_stroke(Art.quad_points(hc + Vector2(-rx * 0.85, 0), hc + Vector2(0, ry * 0.45), hc + Vector2(rx * 0.85, 0), 10), _ink, 2.8)
					continue
				var hp := Art.heart_points(hc, hs, 32)
				for k in hp.size():
					hp[k].y = hc.y + (hp[k].y - hc.y) * open
				Art.aa_polygon(self, hp, HEART)
				_soft(hc + Vector2(0, hs * 0.3), Vector2(hs * 1.2, hs * 0.7), Color(1.0, 0.55, 0.7, 0.55))
				Art.closed_line(self, hp, HEART_DARK, 2.0)
				_oval(hc + Vector2(-hs * 0.45, -hs * 0.38 * open), hs * 0.24, hs * 0.17 * open, Color(1, 1, 1, 0.95))
				_disc(hc + Vector2(hs * 0.38, hs * 0.05), hs * 0.08, Color(1, 1, 1, 0.8))
		"googly":
			for i in centers.size():
				var c := centers[i]
				var er := (11.8 if i == 0 else 10.4) * sqrt(sw * sh) * scale
				var gc := c + Vector2(0, -1.5 if i == 0 else 0.5)
				var scl := Art.ellipse_points(gc, er, er, 30)
				Art.aa_polygon(self, scl, WHITE)
				if open > 0.3:
					var pr := er * 0.47 * pupil
					var pc := gc + _gp[i] * (er / 11.0)
					_disc(pc, pr, INK)
					_disc(pc + Vector2(-pr * 0.35, -pr * 0.38), pr * 0.3, WHITE)
				else:
					# blink: the body-coloured lid closes over the eye
					Art.aa_polygon(self, scl, body_color.lightened(0.1))
					_stroke(Art.quad_points(gc + Vector2(-er * 0.85, 0), gc + Vector2(0, er * 0.4), gc + Vector2(er * 0.85, 0), 8), _ink, 2.4)
				Art.closed_line(self, scl, INK, 2.2)
		_:
			for i in centers.size():
				var s := -1.0 if i == 0 else 1.0   # -1 left eye (inner side is +x)
				if cyc:
					s = 0.0
				_draw_eye(centers[i], rx * scale, ry * scale, open, lid, -s * slope, bot, look, pupil, s)

	# brows
	if eye_style != "shades" and (eye_style == "angry" or e == "determined"):
		for i in centers.size():
			var c := centers[i]
			var s := -1.0 if i == 0 else 1.0
			if cyc:
				_stroke(PackedVector2Array([c + Vector2(-rx * 0.9, -ry * 1.05), c + Vector2(0, -ry * 0.82), c + Vector2(rx * 0.9, -ry * 1.05)]), _ink, 3.4)
				continue
			var outer := c + Vector2(s * rx * 1.05, -ry * 1.22)
			var inner := c + Vector2(-s * rx * 0.75, -ry * (0.78 if eye_style == "angry" else 0.92))
			_stroke(PackedVector2Array([outer, inner]), _ink, 3.4)
	elif e == "surprised" and eye_style != "shades":
		for i in centers.size():
			var c := centers[i]
			_stroke(Art.quad_points(c + Vector2(-rx * 0.8, -ry * 1.5), c + Vector2(0, -ry * 1.85), c + Vector2(rx * 0.8, -ry * 1.5), 8), _ink, 2.4)


## Generic eye: sclera + styled pupil + highlights, with lids (lid/slope/bot) and blink (open).
func _draw_eye(c: Vector2, rx: float, ry: float, open: float, lid: float, slope: float, bot: float, look: Vector2, pupil: float, side: float) -> void:
	if open < 0.18:
		_stroke(Art.quad_points(c + Vector2(-rx * 0.9, 0), c + Vector2(0, ry * 0.45), c + Vector2(rx * 0.9, 0), 10), _ink, 2.8)
		return
	var ery := ry * open
	var ec := c + Vector2(0, ry - ery) * 0.35
	var top := -INF
	if lid < 0.999:
		top = ec.y - ery + (1.0 - lid) * ery * 1.6
	elif slope != 0.0:
		top = ec.y - ery * 0.82
	var botl := INF
	if bot > 0.0:
		botl = ec.y + ery - bot * ery * 0.7
	var big := eye_style == "sparkle" or eye_style == "cyclops"
	if eye_style == "sparkle":
		rx *= 1.12
		ery *= 1.1
	var sclera := Art.ellipse_points(ec, rx, ery, 30, top, slope, botl)
	draw_colored_polygon(sclera, WHITE)

	var pr := rx * (0.66 if not big else 0.74) * pupil
	var pry := pr * 1.1 * open
	var reach := Vector2(maxf(rx - pr * 0.95, 0.0), maxf(ery - pry * 0.95, 0.0)) * 0.85
	var pc := ec + look * reach + Vector2(0, ery * 0.06)
	match eye_style:
		"star":
			var sp := Art.clip_lids(Art.star_points(pc, pr * 1.18, pr * 0.52, sin(_t * 1.5) * 0.15), ec.x, top, slope, botl)
			Art.aa_polygon(self, sp, GOLD)
			Art.closed_line(self, sp, GOLD_DARK, 1.4)
			_disc(pc + Vector2(-pr * 0.25, -pr * 0.3), pr * 0.22, Color(1, 1, 1, 0.95))
		"sparkle", "cyclops":
			var irc := Color.from_hsv(fposmod(body_color.h + (0.0 if eye_style == "sparkle" else 0.45), 1.0), 0.72, 0.42)
			var irl := Color.from_hsv(fposmod(body_color.h + (0.04 if eye_style == "sparkle" else 0.45), 1.0), 0.55, 0.92)
			var ip := Art.ellipse_points(pc, pr, pry, 26, top, slope, botl)
			Art.aa_polygon(self, ip, irc)
			var low := Art.ellipse_points(pc + Vector2(0, pry * 0.38), pr * 0.72, pry * 0.5, 22, top, slope, botl)
			Art.aa_polygon(self, low, irl.lerp(irc, 0.25))
			var pp := Art.ellipse_points(pc, pr * 0.48, pry * 0.5, 18, top, slope, botl)
			Art.aa_polygon(self, pp, INK)
			if _visible_y(pc + Vector2(-pr * 0.35, -pry * 0.42), top, slope, ec.x):
				_oval(pc + Vector2(-pr * 0.35, -pry * 0.42), pr * 0.36, pry * 0.3, WHITE)
			_disc(pc + Vector2(pr * 0.42, pry * 0.42), pr * 0.15, Color(1, 1, 1, 0.9))
			var tw := 0.75 + 0.25 * sin(_t * 4.0 + side)
			if _visible_y(pc + Vector2(pr * 0.4, -pry * 0.5), top, slope, ec.x):
				_stamp_rot("twinkle", pc + Vector2(pr * 0.42, -pry * 0.5), Vector2.ONE * pr * 0.95 * tw, WHITE, 0.0)
		_:
			var pp2 := Art.ellipse_points(pc, pr, pry, 24, top, slope, botl)
			Art.aa_polygon(self, pp2, INK)
			var hpos := pc + Vector2(-pr * 0.34, -pry * 0.38)
			if _visible_y(hpos, top, slope, ec.x):
				_disc(hpos, pr * 0.36, WHITE)
			_disc(pc + Vector2(pr * 0.38, pry * 0.36), pr * 0.15, Color(1, 1, 1, 0.85))
			if _expr == "excited":
				_stamp_rot("twinkle", pc + Vector2(pr * 0.3, -pry * 0.55), Vector2.ONE * pr * 1.1, WHITE, 0.0)
	Art.closed_line(self, sclera, INK, 1.8)
	if eye_style == "sparkle" and side != 0.0:
		# two lashes at the outer corner
		var oc := ec + Vector2(side * rx * 0.82, -ery * 0.62)
		_stroke(PackedVector2Array([oc, oc + Vector2(side * 4.2, -2.6)]), _ink, 2.0)
		var oc2 := ec + Vector2(side * rx * 0.98, -ery * 0.25)
		_stroke(PackedVector2Array([oc2, oc2 + Vector2(side * 4.4, -0.8)]), _ink, 2.0)
	if lid < 0.999 or slope != 0.0:
		# lid line
		var a := Vector2(ec.x - rx * 1.02, (top if top > -INF else ec.y - ery) + slope * (-rx * 1.02))
		var b := Vector2(ec.x + rx * 1.02, (top if top > -INF else ec.y - ery) + slope * (rx * 1.02))
		if top > -INF:
			_stroke(PackedVector2Array([a, b]), _ink, 2.6)


func _visible_y(p: Vector2, top: float, slope: float, cx: float) -> bool:
	return top == -INF or p.y > top + slope * (p.x - cx) + 0.5


func _draw_shades(centers: Array[Vector2], rx: float, ry: float, e: String, wr: float) -> void:
	var tilt := 0.0
	if e == "hurt" or e == "dizzy":
		tilt = 0.18 * sin(_t * 3.0) + 0.12
	var lens_w := rx * 1.32
	var lens_h := ry * 0.92
	var frame := Color("161020")
	var lens := Color("2a1f3d")
	var lenses: Array[PackedVector2Array] = []
	for c in centers:
		var pts := PackedVector2Array()
		var segs := 28
		for k in segs:
			var a := TAU * float(k) / float(segs)
			var cx := cos(a)
			var sy := sin(a)
			var x := signf(cx) * pow(absf(cx), 0.55) * lens_w
			var y := signf(sy) * pow(absf(sy), 0.55 if sy < 0.0 else 0.8) * lens_h
			if sy < 0.0:
				y *= 0.8
			var p := Vector2(x, y + 0.5).rotated(tilt)
			pts.append(c + p)
		lenses.append(pts)
	# temples + bridge behind the lenses
	var l0 := centers[0]
	var l1 := centers[centers.size() - 1]
	var yb := -lens_h * 0.55
	draw_line(l0 + Vector2(-lens_w * 0.95, yb).rotated(tilt), l0 + Vector2(-lens_w * 1.7 * wr, yb - 1.0).rotated(tilt), frame, 2.6, true)
	draw_line(l1 + Vector2(lens_w * 0.95, yb).rotated(tilt), l1 + Vector2(lens_w * 1.7 * wr, yb - 1.0).rotated(tilt), frame, 2.6, true)
	if centers.size() > 1:
		_stroke(Art.quad_points(l0 + Vector2(lens_w * 0.8, yb).rotated(tilt), (l0 + l1) * 0.5 + Vector2(0, yb - 3.0), l1 + Vector2(-lens_w * 0.8, yb).rotated(tilt), 8), frame, 3.0)
	for pts in lenses:
		Art.aa_polygon(self, pts, lens)
		# lower gradient glow inside the lens
		var c2 := Vector2.ZERO
		for p in pts:
			c2 += p
		c2 /= float(pts.size())
		_soft(c2 + Vector2(0, lens_h * 0.45), Vector2(lens_w * 1.7, lens_h * 1.1), Color(0.62, 0.36, 0.95, 0.45))
		# glare streaks
		var g1a := c2 + Vector2(-lens_w * 0.55, lens_h * 0.1)
		var g1b := c2 + Vector2(-lens_w * 0.05, -lens_h * 0.55)
		_stroke(PackedVector2Array([g1a, g1b]), Color(1, 1, 1, 0.75), 2.4)
		var g2a := c2 + Vector2(-lens_w * 0.1, lens_h * 0.25)
		var g2b := c2 + Vector2(lens_w * 0.22, -lens_h * 0.2)
		_stroke(PackedVector2Array([g2a, g2b]), Color(1, 1, 1, 0.45), 1.6)
		Art.closed_line(self, pts, frame, 2.4)
	if e == "determined" or e == "squint":
		for i in centers.size():
			var s := -1.0 if i == 0 else 1.0
			var c := centers[i]
			_stroke(PackedVector2Array([c + Vector2(s * lens_w * 0.9, -lens_h * 1.45), c + Vector2(-s * lens_w * 0.5, -lens_h * 1.05)]), _ink, 3.2)


# ---------------------------------------------------------------- mouth

func _draw_mouth(e: String, m: Vector2, wm: float, spd: float) -> void:
	match e:
		"happy", "excited":
			var w := (8.5 if e == "happy" else 10.0) * wm
			var d := 10.5 if e == "happy" else 13.5
			var poly := Art.quad_points(m + Vector2(-w, -1.5), m + Vector2(0, 0.4), m + Vector2(w, -1.5), 8)
			for k in range(1, 16):
				var a := PI * float(k) / 16.0
				var u := cos(a)
				poly.append(m + Vector2(u * w, -1.5 + sin(a) * d * (0.82 + 0.18 * absf(u))))
			draw_colored_polygon(poly, MOUTH)
			var tongue := Art.ellipse_points(m + Vector2(0, d * 0.52), w * 0.45, d * 0.24, 18)
			_clip_to_mouth(tongue, m, w, d)
			Art.aa_polygon(self, tongue, TONGUE)
			Art.closed_line(self, poly, _ink, 2.2)
		"surprised":
			var o := Art.ellipse_points(m + Vector2(0, 2.0), 4.6, 6.0, 22)
			Art.aa_polygon(self, o, MOUTH)
			Art.closed_line(self, o, _ink, 2.0)
		"hurt":
			var pts := PackedVector2Array()
			for k in 7:
				pts.append(m + Vector2(-7.2 * wm + k * 2.4 * wm, 2.0 + (1.8 if k % 2 == 0 else -1.8)))
			_stroke(pts, _ink, 2.4)
		"dizzy":
			var pts2 := PackedVector2Array()
			for k in 14:
				var x := -7.5 * wm + k * (15.0 * wm / 13.0)
				pts2.append(m + Vector2(x, 2.0 + sin(k * 1.2 + _t * 6.0) * 1.8))
			_stroke(pts2, _ink, 2.4)
		"sleepy":
			var s := 1.0 + 0.25 * sin(_t * 2.0)
			var o2 := Art.ellipse_points(m + Vector2(0, 2.0), 2.4 * s, 2.9 * s, 16)
			Art.aa_polygon(self, o2, MOUTH)
			Art.closed_line(self, o2, _ink, 1.6)
		"squint":
			var pts3 := PackedVector2Array()
			for k in 9:
				var x2 := -4.8 * wm + k * (9.6 * wm / 8.0)
				pts3.append(m + Vector2(x2, 2.2 + sin(float(k) / 8.0 * TAU) * 1.3))
			_stroke(pts3, _ink, 2.4)
		"determined":
			_stroke(Art.quad_points(m + Vector2(-6.0 * wm, 1.0), m + Vector2(1.0, 5.0), m + Vector2(6.8 * wm, -2.2), 10), _ink, 2.7)
		_:
			if spd > 1000.0:
				var k2 := clampf((spd - 1000.0) / 900.0, 0.0, 1.0)
				var o3 := Art.ellipse_points(m + Vector2(0, 2.0), 3.2 + k2 * 1.6, 3.8 + k2 * 2.4, 18)
				Art.aa_polygon(self, o3, MOUTH)
				Art.closed_line(self, o3, _ink, 1.8)
			else:
				_stroke(Art.quad_points(m + Vector2(-6.2 * wm, -0.5), m + Vector2(0, 6.2), m + Vector2(6.2 * wm, -0.5), 12), _ink, 2.7)


func _clip_to_mouth(pts: PackedVector2Array, m: Vector2, w: float, d: float) -> void:
	# keep inside the lower parabola of the open mouth: y <= m.y - 1.5 + d*1.25*0.5*(1-(x/w)^2)*2 ...
	for i in pts.size():
		var p := pts[i]
		var u := clampf((p.x - m.x) / w, -1.0, 1.0)
		var ymax := m.y - 1.5 + sqrt(maxf(1.0 - u * u, 0.0)) * d * 0.85 - 1.0
		p.y = minf(p.y, ymax)
		pts[i] = p


# ---------------------------------------------------------------- extras

func _draw_extras(e: String, wr: float, hr: float, f: float) -> void:
	var top_y := -_half.y / f * 0.9
	match e:
		"sleepy":
			for i in 3:
				var ph := fposmod(_t * 0.45 + float(i) / 3.0, 1.0)
				var s := 2.4 + ph * 3.2
				var p := Vector2(20.0 * wr + ph * 16.0, top_y - 2.0 - ph * 26.0)
				var col := outline_color
				col.a = sin(ph * PI) * 0.95
				var z := PackedVector2Array([p + Vector2(-s, -s), p + Vector2(s, -s), p + Vector2(-s, s), p + Vector2(s, s)])
				draw_polyline(z, col, 2.2, true)
		"dizzy":
			for i in 3:
				var a := _t * 5.0 + TAU * float(i) / 3.0
				var p2 := Vector2(cos(a) * 19.0 * wr, top_y - 3.0 + sin(a) * 5.0)
				var front := sin(a) > 0.0
				var sz := 11.0 if front else 8.0
				_stamp_rot("star", p2, Vector2(sz, sz), Color(GOLD, 1.0 if front else 0.7), a)
		"surprised", "hurt":
			var dp := Vector2(23.0 * wr, -14.0 * hr)
			var drop := PackedVector2Array()
			for k in 16:
				var a2 := TAU * float(k) / 16.0
				var r := 3.6 * (1.0 - 0.55 * pow(maxf(0.0, -sin(a2)), 3.0))
				drop.append(dp + Vector2(cos(a2) * r, sin(a2) * r * 1.25 - pow(maxf(0.0, -sin(a2)), 6.0) * 4.0))
			Art.aa_polygon(self, drop, Color(0.62, 0.88, 1.0, 0.95))
			Art.closed_line(self, drop, Color(0.25, 0.55, 0.85, 0.9), 1.2)
			_disc(dp + Vector2(-1.0, 0.5), 1.0, Color(1, 1, 1, 0.9))
		"excited":
			for i in 2:
				var ph2 := fposmod(_t * 1.3 + i * 0.5, 1.0)
				var s2 := sin(ph2 * PI)
				var p3 := Vector2((-1.0 if i == 0 else 1.0) * 30.0 * wr, top_y + 8.0 - ph2 * 6.0)
				_stamp_rot("twinkle", p3, Vector2.ONE * 12.0 * s2, Color(1, 1, 0.85, s2), 0.0)
