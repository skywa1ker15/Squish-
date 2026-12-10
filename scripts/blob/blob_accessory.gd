extends RefCounted
## v1.2 accessories ("hat" cosmetics) drawn in code into the blob's single triangle batch (no extra draw call).
## Called by blob_face.gd at the end of build(). Every hat is built in a "head" frame anchored to the wobbling
## top of the soft body: origin = top of the head, x along the local surface tangent (so the hat tilts with the
## wobble), scaled with the body's current width / height (so it squashes and stretches with the blob).
## Units are the face's design units (body radius 46, y down). Side pieces (ears, horns, headphone cups) get
## their own frames on the surface at +-angle from the top.
## Hat id: face.hat_override ("" = follow Save.equipped("hat"), "none" = bare head).

const Art := preload("res://scripts/blob/blob_art.gd")

const R := 46.0
const INK_W := 2.1

var _b
var _ink := Color("3a1633")
var _hat := ""
var _poll := 0.0
var _tilt := 0.0        ## smoothed extra tilt from lateral acceleration (floppy lag)
var _top_xf := Transform2D.IDENTITY
var _t := 0.0


## Resolved hat id for this blob ("none" when bare).
func hat_id(face) -> String:
	if str(face.hat_override) != "":
		return str(face.hat_override)
	if _poll <= 0.0 or _hat == "":
		_poll = 0.5
		_hat = "none"
		var ml := Engine.get_main_loop()
		if ml is SceneTree:
			var sv := (ml as SceneTree).root.get_node_or_null("Save")
			if sv != null and sv.has_method("equipped"):
				_hat = str(sv.equipped("hat"))
	return _hat


func build(b, face) -> void:
	var dt := 1.0 / 60.0
	_poll -= dt
	var id := hat_id(face)
	if id == "" or id == "none":
		return
	var outline: PackedVector2Array = face._outline
	var m := outline.size()
	if m < 6:
		return
	_b = b
	_t = face._t
	var c: Vector2 = face._c
	var r: float = maxf(face._radius, 4.0)
	var f := r / R
	var rot: float = face._rot
	# anchors on the surface: top and +-40 degrees (rotated with the body's visual tilt)
	var up := Vector2(0, -1).rotated(rot)
	var top := _surface(outline, c, up)
	var lft := _surface(outline, c, up.rotated(-0.7))
	var rgt := _surface(outline, c, up.rotated(0.7))
	var span := rgt - lft
	var ang := span.angle()
	var acc: Vector2 = face._body_acc
	_tilt = lerpf(_tilt, clampf(-acc.x / 14000.0, -0.22, 0.22), 0.12)
	var wr := clampf(span.length() / (1.2856 * r), 0.6, 1.6)
	var hr := clampf((face._half.y as float) / r, 0.55, 1.5)
	var sx := f * pow(wr, 0.85)
	var sy := f * pow(hr, 0.9)
	_top_xf = _frame(top, ang, sx, sy)
	var col: Color = Color.WHITE
	var col2: Color = Color.WHITE
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var gd := (ml as SceneTree).root.get_node_or_null("GameData")
		if gd != null:
			var it: Dictionary = gd.get_item("hat", id)
			col = it.get("color", Color.WHITE)
			col2 = it.get("color2", Color.WHITE)
	_ink = Color(col.darkened(0.62).lerp(Color("2a1631"), 0.45), 0.95)
	var side := {"l": lft, "r": rgt, "c": c, "sx": sx, "sy": sy, "f": f}
	match id:
		"party":
			_party(col, col2)
		"bow":
			_bow(col, col2)
		"flower":
			_flower(col, col2)
		"beanie":
			_beanie(col, col2)
		"sprout":
			_sprout(col, col2, face)
		"catears":
			_ears(side, col, col2, outline)
		"chef":
			_chef(col, col2)
		"headphones":
			_headphones(col, col2)
		"sunglasses":
			_shades(col, col2)
		"tophat":
			_tophat(col, col2)
		"pirate":
			_pirate(col, col2)
		"wizard":
			_wizard(col, col2)
		"horns":
			_horns(side, col, col2, outline)
		"viking":
			_viking(col, col2)
		"halo":
			_halo(col, col2)
		"crown":
			_crown(col, col2)
		"bunny":
			_bunny(col, col2)
		"propeller":
			_propeller(col, col2)
		"antenna":
			_antenna(col, col2)
		"jolly":
			_jolly(col, col2)
	b.xf = face._xf


# ---------------------------------------------------------------- frames

## Smooth surface point of the outline in direction `dir` from c (weighted toward the outline points facing dir).
func _surface(o: PackedVector2Array, c: Vector2, dir: Vector2) -> Vector2:
	var acc := Vector2.ZERO
	var wsum := 0.0
	var far := 0.0
	for q in o:
		var d := q - c
		var l := d.length()
		if l < 0.001:
			continue
		var k := d.dot(dir) / l
		if k <= 0.6:
			continue
		var w := k * k
		w *= w
		w *= w
		w *= w   # k^16
		acc += q * w
		wsum += w
		far = maxf(far, d.dot(dir))
	if wsum <= 0.0:
		return c + dir * 10.0
	var p := acc / wsum
	# the weighted mean sits slightly inside the curve: push it out to the farthest extent
	var along := (p - c).dot(dir)
	return p + dir * maxf(far - along, 0.0) * 0.85


func _frame(origin: Vector2, angle: float, sx: float, sy: float) -> Transform2D:
	var a := angle + _tilt
	var xa := Vector2(cos(a), sin(a)) * sx
	var ya := Vector2(-sin(a), cos(a)) * sy
	return Transform2D(xa, ya, origin)


## Frame on the surface (side pieces): origin at p, "up" = away from the body centre.
func _side_frame(p: Vector2, c: Vector2, sx: float, sy: float, extra: float = 0.0) -> Transform2D:
	var n := (p - c).normalized()
	var a := n.angle() + PI * 0.5 + extra
	return _frame(p, a, sx, sy)


# ---------------------------------------------------------------- primitives (current xf, design units)

func _poly(pts: Array, fill: Color, ink: bool = true, w: float = INK_W) -> void:
	_b.d_clear()
	for p in pts:
		_b.d_add(p)
	_b.d_fill(fill, true)
	if ink:
		_b.d_stroke(w, _ink, true, false)


func _ell(c: Vector2, rx: float, ry: float, fill: Color, ink: bool = true, rot: float = 0.0, segs: int = 20) -> void:
	_b.d_clear()
	if rot == 0.0:
		_b.d_ellipse(c, rx, ry, segs)
	else:
		for i in segs:
			var a := TAU * float(i) / float(segs)
			_b.d_add(c + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	_b.d_fill(fill, true)
	if ink:
		_b.d_stroke(INK_W, _ink, true, false)


## Upper half of an ellipse (dome) sitting on y = base.
func _dome(cx: float, base: float, rx: float, ry: float, fill: Color, ink: bool = true) -> void:
	_b.d_clear()
	for i in 17:
		var a := PI + PI * float(i) / 16.0
		_b.d_add(Vector2(cx + cos(a) * rx, base + sin(a) * ry))
	_b.d_fill(fill, true)
	if ink:
		_b.d_stroke(INK_W, _ink, true, false)


func _rect(x0: float, y0: float, x1: float, y1: float, rad: float, fill: Color, ink: bool = true) -> void:
	_b.d_clear()
	rad = minf(rad, minf(x1 - x0, y1 - y0) * 0.5)
	var cs := [Vector2(x1 - rad, y0 + rad), Vector2(x1 - rad, y1 - rad), Vector2(x0 + rad, y1 - rad), Vector2(x0 + rad, y0 + rad)]
	var st := [-PI * 0.5, 0.0, PI * 0.5, PI]
	for k in 4:
		for i in 4:
			var a: float = st[k] + PI * 0.5 * float(i) / 3.0
			_b.d_add(cs[k] + Vector2(cos(a), sin(a)) * rad)
	_b.d_fill(fill, true)
	if ink:
		_b.d_stroke(INK_W, _ink, true, false)


func _line(pts: Array, w: float, col: Color, closed: bool = false) -> void:
	_b.d_clear()
	for p in pts:
		_b.d_add(p)
	_b.d_stroke(w, col, closed, true)


func _disc(p: Vector2, r: float, col: Color) -> void:
	_b.d_sprite(Art.A_DISC, p, Vector2(r, r) * 2.0, col)


func _dot(p: Vector2, r: float, fill: Color) -> void:
	_ell(p, r, r, fill, true, 0.0, 12)


func _shine(p: Vector2, rx: float, ry: float, a: float = 0.55) -> void:
	_b.d_sprite(Art.A_SOFT, p, Vector2(rx, ry) * 2.0, Color(1, 1, 1, a))


static func _lit(c: Color, k: float = 0.25) -> Color:
	return c.lightened(k)


static func _dim(c: Color, k: float = 0.18) -> Color:
	return c.darkened(k)


# ---------------------------------------------------------------- hats (top frame)

func _party(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(0.12, Vector2.ZERO)
	_poly([Vector2(-17, 5), Vector2(17, 5), Vector2(3, -42), Vector2(-1, -42)], c1)
	# stripes (bands across the cone)
	for k in 2:
		var y0 := -6.0 - k * 15.0
		var y1 := y0 - 6.0
		var h0 := lerpf(2.0, 17.0, (y0 + 42.0) / 47.0)
		var h1 := lerpf(2.0, 17.0, (y1 + 42.0) / 47.0)
		_poly([Vector2(-h0, y0), Vector2(h0, y0), Vector2(h1, y1), Vector2(-h1, y1)], c2, false)
	_line([Vector2(-17, 5), Vector2(-1, -42), Vector2(3, -42), Vector2(17, 5)], INK_W, _ink)
	_shine(Vector2(-6, -14), 3.0, 10.0, 0.45)
	_ell(Vector2(0, 5), 18.0, 4.0, _dim(c1, 0.12))
	# pom-pom
	_dot(Vector2(1, -45), 6.0, c2)
	_disc(Vector2(-1, -47), 2.0, Color(1, 1, 1, 0.8))


func _bow(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(-0.18, Vector2(6, 3))
	var wig := sin(_t * 3.0) * 0.05
	# tails
	_poly([Vector2(-3, 0), Vector2(-9, 13), Vector2(-4, 11), Vector2(1, 2)], _dim(c1))
	_poly([Vector2(3, 0), Vector2(10, 12), Vector2(4, 11), Vector2(-1, 2)], _dim(c1))
	for s in [-1.0, 1.0]:
		var cx: float = s * 12.0
		var rot: float = s * (0.32 + wig)
		_ell(Vector2(cx, -5), 13.0, 9.0, c1, true, rot, 22)
		_ell(Vector2(s * 9.0, -5), 6.0, 4.0, _dim(c1, 0.22), false, rot, 12)
		_shine(Vector2(s * 15.0, -9), 4.0, 2.5, 0.6)
	# polka dots
	_disc(Vector2(-17, -3), 1.8, c2)
	_disc(Vector2(16, -8), 1.8, c2)
	_disc(Vector2(-11, -11), 1.5, c2)
	_rect(-5, -10, 5, 1, 4.0, _lit(c1, 0.08))


func _flower(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(0.35 + sin(_t * 2.0) * 0.06, Vector2(17, 6))
	# leaf
	_ell(Vector2(-9, 4), 8.0, 3.5, Color("5ccf4a"), true, 0.5, 14)
	for i in 8:
		var a := TAU * float(i) / 8.0 + 0.2
		var p := Vector2(cos(a), sin(a)) * 8.5
		_ell(p, 4.6, 7.0, c1, true, a + PI * 0.5, 14)
	_dot(Vector2.ZERO, 5.5, c2)
	_disc(Vector2(-1.5, -1.5), 1.6, Color(1, 1, 1, 0.7))


func _beanie(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf
	_dome(0.0, 7.0, 25.0, 31.0, c1)
	# knit ribs
	for x in [-12.0, 0.0, 12.0]:
		_line([Vector2(x * 1.0, 3.0), Vector2(x * 0.75, -18.0)], 1.4, Color(_dim(c1, 0.2), 0.8))
	_shine(Vector2(-10, -12), 5.0, 9.0, 0.35)
	_rect(-27, -2, 27, 10, 6.0, c2)
	for i in 9:
		var x := -22.0 + i * 5.5
		_line([Vector2(x, 0.5), Vector2(x, 7.5)], 1.2, Color(_dim(c2, 0.2), 0.9))
	_dot(Vector2(0, -26), 8.0, c2)
	_shine(Vector2(-3, -29), 3.0, 2.5, 0.6)


func _sprout(c1: Color, c2: Color, face) -> void:
	var sway := sin(_t * 2.3) * 0.14 - clampf((face._vel as Vector2).x / 3000.0, -0.3, 0.3)
	_b.xf = _top_xf * Transform2D(sway, Vector2(0, 3))
	_line([Vector2(0, 2), Vector2(-1, -7), Vector2(0, -15)], 4.6, _ink)
	_line([Vector2(0, 2), Vector2(-1, -7), Vector2(0, -15)], 2.6, c2)
	_ell(Vector2(-8, -18), 9.0, 4.6, c1, true, 0.45, 16)
	_ell(Vector2(8, -21), 9.0, 4.6, c1, true, -0.45, 16)
	_line([Vector2(-2, -15), Vector2(-14, -21)], 1.2, Color(_dim(c1, 0.25), 0.9))
	_line([Vector2(2, -17), Vector2(14, -24)], 1.2, Color(_dim(c1, 0.25), 0.9))
	_shine(Vector2(-10, -20), 3.0, 1.6, 0.5)


func _chef(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(0.08, Vector2.ZERO)
	_dot(Vector2(-12, -25), 12.5, c1)
	_dot(Vector2(12, -25), 12.5, c1)
	_dot(Vector2(0, -33), 14.0, c1)
	_rect(-17, -18, 17, 5, 3.0, c1)
	for x in [-9.0, -3.0, 3.0, 9.0]:
		_line([Vector2(x, -15), Vector2(x, 2)], 1.2, Color(c2.darkened(0.15), 0.9))
	_shine(Vector2(-6, -38), 5.0, 3.5, 0.7)


func _shades(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(0.0, Vector2(0, 11))
	_line([Vector2(-21, 0), Vector2(-28, 6)], 2.6, c1)
	_line([Vector2(21, 0), Vector2(28, 6)], 2.6, c1)
	_line([Vector2(-5, -1), Vector2(0, -3), Vector2(5, -1)], 2.4, c1)
	for s in [-1.0, 1.0]:
		var cx: float = s * 13.0
		_poly([Vector2(cx - 9, -6), Vector2(cx + 9, -6), Vector2(cx + 8, 3), Vector2(cx, 6), Vector2(cx - 8, 3)], c1)
		_line([Vector2(cx - 9, -6), Vector2(cx + 9, -6)], 2.0, c2)
		_line([Vector2(cx - 5, -3), Vector2(cx - 1, -3)], 1.6, Color(1, 1, 1, 0.75))
		_disc(Vector2(cx + 4, 0), 1.2, Color(1, 1, 1, 0.6))


func _tophat(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(-0.14, Vector2(-1, 0))
	_ell(Vector2(0, 3), 25.0, 5.5, c1)
	_poly([Vector2(-15, 2), Vector2(15, 2), Vector2(17, -34), Vector2(-17, -34)], c1)
	_poly([Vector2(-15.4, -6), Vector2(15.4, -6), Vector2(15, 1), Vector2(-15, 1)], c2, false)
	_line([Vector2(-15.4, -6), Vector2(15.4, -6)], 1.4, _ink)
	_ell(Vector2(0, -34), 17.0, 4.0, _lit(c1, 0.18))
	_shine(Vector2(-9, -20), 2.6, 10.0, 0.3)


func _pirate(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(0.05, Vector2(0, 2))
	var pts := [Vector2(-32, 5), Vector2(-25, -7), Vector2(-13, -18), Vector2(0, -22), Vector2(13, -18), Vector2(25, -7),
		Vector2(32, 5), Vector2(14, 1), Vector2(0, 0), Vector2(-14, 1)]
	_poly(pts, c1)
	_line([Vector2(-29, 1), Vector2(-23, -8), Vector2(-12, -16), Vector2(0, -19.5), Vector2(12, -16), Vector2(23, -8), Vector2(29, 1)], 2.2, c2)
	# skull & crossbones
	_line([Vector2(-6, -4), Vector2(6, -13)], 2.0, Color.WHITE)
	_line([Vector2(6, -4), Vector2(-6, -13)], 2.0, Color.WHITE)
	_disc(Vector2(0, -10), 5.0, Color.WHITE)
	_disc(Vector2(-1.8, -10.5), 1.3, c1)
	_disc(Vector2(1.8, -10.5), 1.3, c1)


func _wizard(c1: Color, c2: Color) -> void:
	var flop := sin(_t * 1.7) * 2.0
	_b.xf = _top_xf * Transform2D(0.06, Vector2.ZERO)
	_ell(Vector2(0, 4), 27.0, 6.5, _dim(c1, 0.08))
	_poly([Vector2(-19, 4), Vector2(19, 4), Vector2(9, -28), Vector2(18 + flop, -46), Vector2(-3, -31)], c1)
	_poly([Vector2(-18.5, -2), Vector2(18.5, -2), Vector2(17, 4), Vector2(-17, 4)], c2, false)
	_line([Vector2(-18.5, -2), Vector2(18.5, -2)], 1.4, _ink)
	_b.d_sprite(Art.A_STAR, Vector2(-6, -12), Vector2(9, 9), c2, 0.2)
	_b.d_sprite(Art.A_STAR, Vector2(6, -22), Vector2(6.5, 6.5), c2, -0.3)
	_disc(Vector2(18 + flop, -46), 2.6, c2)
	_shine(Vector2(-7, -14), 2.6, 8.0, 0.3)


func _viking(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf
	# horns behind the dome
	for s in [-1.0, 1.0]:
		var hx: float = s
		_poly([Vector2(hx * 18, 0), Vector2(hx * 26, -3), Vector2(hx * 33, -12), Vector2(hx * 36, -24),
			Vector2(hx * 29, -16), Vector2(hx * 21, -11)], c2)
	_dome(0.0, 7.0, 25.0, 25.0, c1)
	_shine(Vector2(-9, -11), 5.0, 7.0, 0.5)
	_line([Vector2(0, -17), Vector2(0, 3)], 3.4, Color(_dim(c1, 0.2), 1.0))
	_rect(-26, -1, 26, 9, 3.0, Color("c9a24a"))
	for x in [-18.0, -6.0, 6.0, 18.0]:
		_disc(Vector2(x, 4), 1.8, Color("fff0c8"))


func _halo(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(0.0, Vector2(0, -14 + sin(_t * 2.2) * 2.2))
	_b.d_sprite(Art.A_SOFT, Vector2.ZERO, Vector2(56, 22), Color(c1, 0.45))
	_b.d_clear()
	_b.d_ellipse(Vector2.ZERO, 20.0, 6.0, 28)
	_b.d_stroke(6.5, c1.darkened(0.25), true, false)
	_b.d_clear()
	_b.d_ellipse(Vector2.ZERO, 20.0, 6.0, 28)
	_b.d_stroke(3.6, c2, true, false)
	for i in 2:
		var ph := fposmod(_t * 0.9 + i * 0.5, 1.0)
		var s := sin(ph * PI)
		_b.d_sprite(Art.A_TWINKLE, Vector2(-18.0 + 36.0 * i, -4.0 - ph * 6.0), Vector2.ONE * 9.0 * s, Color(1, 1, 0.85, s))


func _crown(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf * Transform2D(0.1, Vector2(0, 1))
	_poly([Vector2(-21, -3), Vector2(-11, -3), Vector2(-21, -21)], c1)
	_poly([Vector2(-9, -3), Vector2(9, -3), Vector2(0, -27)], c1)
	_poly([Vector2(11, -3), Vector2(21, -3), Vector2(21, -21)], c1)
	_rect(-22, -6, 22, 5, 2.5, c1)
	_line([Vector2(-20, -1), Vector2(20, -1)], 1.2, Color(_dim(c1, 0.25), 0.8))
	_dot(Vector2(0, -1), 3.4, c2)
	_dot(Vector2(-13, -1), 2.4, Color("3fd8b4"))
	_dot(Vector2(13, -1), 2.4, Color("5ab8ff"))
	_dot(Vector2(-21, -22), 2.2, _lit(c1, 0.3))
	_dot(Vector2(0, -28), 2.6, _lit(c1, 0.3))
	_dot(Vector2(21, -22), 2.2, _lit(c1, 0.3))
	_shine(Vector2(-4, -12), 2.5, 5.0, 0.55)
	var tw := 0.5 + 0.5 * sin(_t * 3.0)
	_b.d_sprite(Art.A_TWINKLE, Vector2(7, -15), Vector2.ONE * 8.0 * tw, Color(1, 1, 1, 0.9 * tw))


func _bunny(c1: Color, c2: Color) -> void:
	for s in [-1.0, 1.0]:
		var sw: float = sin(_t * 2.0 + s) * 0.06
		_b.xf = _top_xf * Transform2D(s * 0.22 + sw, Vector2(s * 9.0, 3.0))
		_ell(Vector2(0, -17), 7.5, 19.0, c1, true, 0.0, 24)
		_ell(Vector2(0, -16), 3.6, 13.0, c2, false, 0.0, 16)


func _propeller(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf
	_dome(0.0, 6.0, 21.0, 19.0, c1)
	_poly([Vector2(-7, -12.6), Vector2(7, -12.6), Vector2(5, 6), Vector2(-5, 6)], c2, false)
	_line([Vector2(-21, 6), Vector2(21, 6)], 2.4, _ink)
	_shine(Vector2(-9, -4), 3.5, 5.0, 0.45)
	_line([Vector2(0, -13), Vector2(0, -20)], 2.4, _ink)
	var spin := _t * 13.0
	var w := absf(cos(spin))
	_ell(Vector2(-10.0 * w, -21), 10.0 * w + 1.5, 2.6, Color("ff5a6a"), true, 0.0, 14)
	_ell(Vector2(10.0 * w, -21), 10.0 * w + 1.5, 2.6, c2, true, 0.0, 14)
	_dot(Vector2(0, -21), 2.4, c1)


func _antenna(c1: Color, c2: Color) -> void:
	for s in [-1.0, 1.0]:
		var sw: float = sin(_t * 3.1 + s * 1.3) * 3.0
		_b.xf = _top_xf
		var base := Vector2(s * 9.0, 3.0)
		var tip := Vector2(s * 15.0 + sw, -25.0)
		var ctrl := Vector2(s * 4.0, -14.0)
		_b.d_clear()
		_b.d_quad(base, ctrl, tip, 8)
		_b.d_stroke(4.4, _ink, false, true)
		_b.d_clear()
		_b.d_quad(base, ctrl, tip, 8)
		_b.d_stroke(2.4, c1, false, true)
		_b.d_sprite(Art.A_SOFT, tip, Vector2(20, 20), Color(c2, 0.45))
		_dot(tip, 5.2, c2)
		_disc(tip + Vector2(-1.6, -1.6), 1.6, Color(1, 1, 1, 0.8))


func _jolly(c1: Color, c2: Color) -> void:
	var flop := sin(_t * 1.8) * 1.5
	_b.xf = _top_xf
	_poly([Vector2(-20, 1), Vector2(20, 1), Vector2(30 + flop, -14), Vector2(10, -24), Vector2(-8, -22)], c1)
	_shine(Vector2(-6, -12), 4.0, 6.0, 0.35)
	_dot(Vector2(31 + flop, -15), 6.0, c2)
	_rect(-24, -4, 24, 8, 6.0, c2)
	for x in [-16.0, -5.0, 6.0, 17.0]:
		_disc(Vector2(x, -4), 3.2, c2)


# ---------------------------------------------------------------- side pieces

func _ears(side: Dictionary, c1: Color, c2: Color, outline: PackedVector2Array) -> void:
	for s in [-1.0, 1.0]:
		var p: Vector2 = _surface(outline, side["c"], (Vector2(0, -1).rotated(s * 0.55)))
		var fr := _side_frame(p, side["c"], side["sx"], side["sy"], s * 0.12)
		_b.xf = fr * Transform2D(0.0, Vector2(0, 4))
		_poly([Vector2(-10, 3), Vector2(10, 3), Vector2(3, -17), Vector2(-1, -17)], c1)
		_poly([Vector2(-5, 1), Vector2(5, 1), Vector2(1.5, -10), Vector2(-0.5, -10)], c2, false)


func _horns(side: Dictionary, c1: Color, c2: Color, outline: PackedVector2Array) -> void:
	for s in [-1.0, 1.0]:
		var p: Vector2 = _surface(outline, side["c"], (Vector2(0, -1).rotated(s * 0.5)))
		var fr := _side_frame(p, side["c"], side["sx"], side["sy"], s * 0.1)
		_b.xf = fr * Transform2D(0.0, Vector2(0, 4))
		var k: float = s
		_poly([Vector2(-5 * k, 3), Vector2(5 * k, 3), Vector2(6 * k, -6), Vector2(9 * k, -16), Vector2(3 * k, -9), Vector2(-2 * k, -4)], c1)
		_disc(Vector2(7.5 * k, -13), 1.6, Color(c2, 0.9))
		_shine(Vector2(-1 * k, -2), 1.6, 3.0, 0.5)


func _headphones(c1: Color, c2: Color) -> void:
	_b.xf = _top_xf
	var band: Array = []
	for i in 15:
		var a := lerpf(-PI * 0.86, -PI * 0.14, float(i) / 14.0)
		band.append(Vector2(cos(a) * 51.0, 47.0 + sin(a) * 51.0))
	_line(band, 7.0, _ink)
	_line(band, 4.4, c1)
	var hl: Array = []
	for i in 7:
		var a2 := lerpf(-PI * 0.62, -PI * 0.38, float(i) / 6.0)
		hl.append(Vector2(cos(a2) * 51.0, 46.0 + sin(a2) * 51.0))
	_line(hl, 1.4, Color(1, 1, 1, 0.45))
	for s in [-1.0, 1.0]:
		var a3: float = -PI * 0.5 + s * 1.02
		var cp := Vector2(cos(a3) * 49.0, 47.0 + sin(a3) * 49.0)
		_ell(cp, 8.0, 12.0, c1, true, a3 + PI * 0.5, 18)
		_ell(cp + Vector2(cos(a3), sin(a3)) * 1.5, 4.5, 8.0, c2, false, a3 + PI * 0.5, 14)
