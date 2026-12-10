extends Node2D
## Blob face: animation state + geometry. Child of Blob; it draws nothing itself — build() writes eyes, brows,
## mouth, cheeks, extras and the shield ring into the blob's single triangle batch (one draw call per blob).
## Geometry is built in a "design" frame: origin at the face centre, units where the body radius is 46.
##
## Expressions are a set of continuous parameters (lid, eye scale, pupil size, lid slant, brows, mouth width /
## curve / opening / roundness / wave / zigzag / tilt, blush, sweat ...) that ease toward per-expression targets,
## so faces blend instead of popping. Eye shapes that can't be interpolated (^^ arcs, > <, spirals, closed sleepy
## arcs) switch through a quick blink-like close/open morph.

const Art := preload("res://scripts/blob/blob_art.gd")
const BatchScript := preload("res://scripts/blob/blob_batch.gd")
const AccessoryScript := preload("res://scripts/blob/blob_accessory.gd")

const INK := Color("2a1631")
const INK_LIGHT := Color("f3e9ff")
const WHITE := Color("fffdfc")
const MOUTH := Color("5b1433")
const TONGUE := Color("ff7f9d")
const BLUSH := Color(1.0, 0.36, 0.55, 1.0)
const GOLD := Color("ffcf3a")
const GOLD_DARK := Color("d8890f")
const HEART := Color("ff3d7a")
const HEART_DARK := Color("b8124f")
const SWEAT := Color(0.62, 0.88, 1.0, 0.95)
const SWEAT_LINE := Color(0.25, 0.55, 0.85, 0.9)
const DESIGN_R := 46.0

# eye families (shapes that can't be blended continuously)
const F_OPEN := 0
const F_ARC := 1
const F_HURT := 2
const F_DIZZY := 3
const F_SLEEP := 4

# animated parameters
const P_LID := 0       ## top lid: 1 open .. 0 low
const P_SCALE := 1
const P_PUPIL := 2
const P_BOT := 3       ## lower lid raise
const P_SLOPE := 4     ## > 0 angry (inner corner down), < 0 worried (inner corner up)
const P_BROW := 5      ## slanted brows visibility
const P_BROWUP := 6    ## raised arc brows (surprise)
const P_SPARK := 7     ## sparkly highlights
const M_W := 8         ## mouth half width
const M_CURVE := 9     ## smile curvature (corners up > 0)
const M_OPEN := 10     ## opening depth
const M_ROUND := 11    ## 0 = D grin, 1 = O
const M_WAVE := 12
const M_ZIG := 13
const M_TILT := 14     ## smirk
const X_BLUSH := 15
const X_SWEAT := 16
const X_ZZ := 17
const X_STARS := 18
const X_TWINKLE := 19
const X_SHUT := 20     ## eyes squeezed shut (yawn / relief)
const NP := 21

var eye_style := "classic"
## v1.2 accessory hook: hat to wear ("" = the equipped hat from Save, "none" = bare head). See blob_accessory.gd.
var hat_override := ""
var _acc: AccessoryScript
var auto_blink := true
var outline_color := Color("a8346a")
var body_color := Color("ff7eb6")

# shape (set by Blob each draw)
var _outline := PackedVector2Array()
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

var _p := PackedFloat32Array()
var _pt := PackedFloat32Array()
var _fam := F_OPEN
var _fam_want := F_OPEN
var _morph := 1.0
var _rate := 16.0
var _react := ""
var _react_k := 0.0      ## reaction envelope 0..1
var _react_t := 0.0
var _charge := 0.0
var _fever := 0.0
var _idle_act := ""
var _idle_k := 0.0
var _head := Vector2.ZERO   ## small face shift toward the gaze (head turn)
var _dash_dir := Vector2.ZERO


func _init() -> void:
	_rng.randomize()
	_blink_cd = _rng.randf_range(1.0, 4.0)
	_p.resize(NP)
	_pt.resize(NP)
	_targets("idle")
	for i in NP:
		_p[i] = _pt[i]


func set_shape(outline: PackedVector2Array, c: Vector2, half: Vector2, bbc: Vector2) -> void:
	_outline = outline
	_c = c
	_half = half
	_bbc = bbc


func blink_now() -> void:
	_blink_t = 0.0


func on_react(kind: String) -> void:
	if kind == "near_miss":
		_blink_t = -1.0
	elif kind == "relief" or kind == "celebrate":
		_blink_t = -1.0


func on_idle(act: String) -> void:
	if act == "look":
		_glance_cd = 0.0


## Base targets of an expression.
func _targets(e: String) -> void:
	var t := _pt
	t[P_LID] = 1.0
	t[P_SCALE] = 1.0
	t[P_PUPIL] = 1.0
	t[P_BOT] = 0.0
	t[P_SLOPE] = 0.0
	t[P_BROW] = 0.0
	t[P_BROWUP] = 0.0
	t[P_SPARK] = 0.0
	t[M_W] = 6.2
	t[M_CURVE] = 1.0
	t[M_OPEN] = 0.0
	t[M_ROUND] = 0.0
	t[M_WAVE] = 0.0
	t[M_ZIG] = 0.0
	t[M_TILT] = 0.0
	t[X_BLUSH] = 0.42
	t[X_SWEAT] = 0.0
	t[X_ZZ] = 0.0
	t[X_STARS] = 0.0
	t[X_TWINKLE] = 0.0
	t[X_SHUT] = 0.0
	match e:
		"happy":
			t[M_W] = 8.5
			t[M_CURVE] = 0.3
			t[M_OPEN] = 10.5
			t[X_BLUSH] = 0.62
			t[P_BOT] = 0.3
		"excited":
			t[P_SCALE] = 1.08
			t[P_PUPIL] = 1.12
			t[P_SPARK] = 1.0
			t[M_W] = 10.0
			t[M_CURVE] = 0.3
			t[M_OPEN] = 13.5
			t[X_BLUSH] = 0.62
			t[X_TWINKLE] = 1.0
		"squint":
			t[P_LID] = 0.5
			t[P_BOT] = 0.5
			t[P_PUPIL] = 0.9
			t[M_W] = 4.8
			t[M_CURVE] = 0.0
			t[M_WAVE] = 1.3
		"surprised":
			t[P_SCALE] = 1.16
			t[P_PUPIL] = 0.62
			t[P_BROWUP] = 1.0
			t[M_W] = 4.6
			t[M_CURVE] = 0.0
			t[M_OPEN] = 12.0
			t[M_ROUND] = 1.0
			t[X_SWEAT] = 1.0
		"hurt":
			t[M_W] = 7.2
			t[M_CURVE] = -0.3
			t[M_ZIG] = 1.8
			t[X_BLUSH] = 0.25
			t[X_SWEAT] = 1.0
		"dizzy":
			t[M_W] = 7.5
			t[M_CURVE] = 0.0
			t[M_WAVE] = 1.8
			t[X_BLUSH] = 0.25
			t[X_STARS] = 1.0
		"sleepy":
			t[M_W] = 2.4
			t[M_CURVE] = 0.0
			t[M_OPEN] = 5.8
			t[M_ROUND] = 1.0
			t[X_ZZ] = 1.0
		"determined":
			t[P_LID] = 0.78
			t[P_SLOPE] = 0.45
			t[P_BROW] = 1.0
			t[M_W] = 6.4
			t[M_CURVE] = 0.55
			t[M_TILT] = 0.5


static func _family(e: String, style: String) -> int:
	if style == "shades":
		return F_OPEN
	match e:
		"happy":
			return F_ARC
		"excited":
			return F_ARC if style == "dot" else F_OPEN
		"hurt":
			return F_HURT
		"dizzy":
			return F_DIZZY
		"sleepy":
			return F_SLEEP
	return F_OPEN


## Blend a set of overlay targets with weight w (pairs of index, value).
func _over(w: float, vals: Array) -> void:
	if w <= 0.001:
		return
	var i := 0
	while i < vals.size():
		var k: int = vals[i]
		_pt[k] = lerpf(_pt[k], float(vals[i + 1]), w)
		i += 2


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

	# ---- parameter targets: expression, then overlays (fever, danger, charge, idle, dash, reaction)
	_targets(_expr)
	var dead: bool = b.dead
	_fever = b._fever_s
	_charge = b._charge_s
	var danger: float = b._danger_s
	_react = b._react
	_react_t = b._react_t
	var rd: float = b._react_dur
	_react_k = 0.0
	if _react != "" and rd > 0.0:
		var u := _react_t / rd
		_react_k = clampf(_react_t / 0.06, 0.0, 1.0) * clampf((1.0 - u) / 0.3, 0.0, 1.0)
	_idle_act = b._idle_act
	var it: float = b._idle_act_t
	_idle_k = 0.0
	if _idle_act == "yawn":
		_idle_k = sin(clampf(it / 1.7, 0.0, 1.0) * PI)
	elif _idle_act != "":
		_idle_k = sin(clampf(it / 0.9, 0.0, 1.0) * PI)
	var dash_k := 1.0 if b._dash_t >= 0.0 else clampf(b._dash_snap / 0.35, 0.0, 1.0)
	_dash_dir = b._dash_dir
	var fam := _family(_expr, eye_style)
	var neutral := _expr == "idle" or _expr == "squint"
	if not dead:
		if _fever > 0.0 and (neutral or _expr == "determined"):
			_over(_fever, [P_LID, 0.86, P_SLOPE, 0.12, P_PUPIL, 1.05, P_SPARK, 0.8, M_W, 9.0, M_CURVE, 0.75,
				M_OPEN, 7.0, M_ROUND, 0.0, M_WAVE, 0.0, M_TILT, 0.35, X_BLUSH, 0.55])
		if _fever > 0.0:
			_pt[X_TWINKLE] = maxf(_pt[X_TWINKLE], _fever * 0.8)
		if danger > 0.01:
			var dk := danger
			_pt[P_SCALE] *= 1.0 + 0.22 * dk
			_pt[P_PUPIL] *= 1.0 - 0.32 * dk
			_pt[P_SLOPE] = lerpf(_pt[P_SLOPE], -0.5, smoothstep(0.1, 0.7, dk))
			_pt[P_BROW] = maxf(_pt[P_BROW], smoothstep(0.2, 0.75, dk))
			_pt[P_LID] = lerpf(_pt[P_LID], 1.0, dk)
			_pt[P_BOT] *= 1.0 - dk
			if neutral:
				_over(smoothstep(0.15, 0.85, dk), [M_CURVE, -0.35, M_WAVE, 0.9, M_W, 5.4, M_OPEN, 0.0])
			_pt[X_SWEAT] = maxf(_pt[X_SWEAT], smoothstep(0.5, 0.9, dk))
		if _charge > 0.01:
			_over(_charge, [P_LID, 0.74, P_SLOPE, 0.55, P_BROW, 1.0, P_PUPIL, 0.8, M_W, 6.8, M_CURVE, -0.1,
				M_OPEN, 0.0, M_ROUND, 0.0, M_WAVE, 0.0, M_ZIG, 0.9, M_TILT, 0.0])
			fam = F_OPEN
		match _idle_act:
			"yawn":
				_over(_idle_k, [X_SHUT, 1.0, M_W, 5.2, M_CURVE, 0.0, M_OPEN, 13.0, M_ROUND, 1.0, M_WAVE, 0.0, X_ZZ, 0.6,
					P_BROWUP, 0.6])
			"wiggle", "bounce":
				_over(_idle_k, [M_W, 8.0, M_CURVE, 0.4, M_OPEN, 8.0, M_ROUND, 0.0, X_BLUSH, 0.62])
				if _idle_act == "wiggle" and _idle_k > 0.3:
					fam = _family("happy", eye_style)
		if dash_k > 0.0:
			_over(dash_k, [P_LID, 0.72, P_SLOPE, 0.5, P_BROW, 1.0, P_PUPIL, 0.85, P_SCALE, 1.0, M_W, 7.2, M_CURVE, 0.1,
				M_OPEN, 4.0, M_ROUND, 0.0, M_WAVE, 0.0, M_ZIG, 0.0, M_TILT, 0.2])
			fam = F_OPEN
		if _react_k > 0.0:
			var k := _react_k
			match _react:
				"near_miss":
					_over(k, [P_LID, 1.0, P_SCALE, 1.42, P_PUPIL, 0.5, P_BOT, 0.0, P_SLOPE, 0.0, P_BROW, 0.0, P_BROWUP, 1.0,
						M_W, 4.2, M_CURVE, 0.0, M_OPEN, 8.0, M_ROUND, 1.0, M_WAVE, 0.0, M_ZIG, 0.0, X_SWEAT, 1.0])
					fam = F_OPEN
				"nervous":
					_over(k, [P_LID, 1.0, P_SCALE, 1.1, P_PUPIL, 0.7, P_SLOPE, -0.6, P_BROW, 1.0, M_W, 5.6, M_CURVE, -0.45,
						M_OPEN, 0.0, M_WAVE, 1.3, X_SWEAT, 1.0])
					fam = F_OPEN
				"relief":
					_over(k, [X_SHUT, 0.92, P_SLOPE, -0.3, P_BROW, 0.7, M_W, 3.6, M_CURVE, 0.0, M_OPEN, 6.5, M_ROUND, 1.0,
						M_WAVE, 0.0, X_BLUSH, 0.55, X_SWEAT, 0.0])
					fam = F_OPEN
				"celebrate":
					_over(k, [P_LID, 1.0, P_SCALE, 1.16, P_PUPIL, 1.18, P_SPARK, 1.0, P_SLOPE, 0.0, P_BROW, 0.0, M_W, 10.5,
						M_CURVE, 0.35, M_OPEN, 14.0, M_ROUND, 0.0, M_WAVE, 0.0, X_BLUSH, 0.75, X_TWINKLE, 1.0])
					fam = F_OPEN
				"bored":
					_over(k, [P_LID, 0.5, P_PUPIL, 0.9, P_BOT, 0.15, P_SLOPE, 0.0, P_BROW, 0.0, M_W, 5.0, M_CURVE, -0.15,
						M_OPEN, 0.0, M_TILT, 0.35, M_WAVE, 0.0])
					fam = F_OPEN
				"charge":
					_over(k, [P_SLOPE, 0.55, P_BROW, 1.0, P_LID, 0.75, M_ZIG, 0.9, M_CURVE, -0.1, M_OPEN, 0.0])
	if eye_style == "angry":
		_pt[P_SLOPE] = maxf(_pt[P_SLOPE], 0.62)
		_pt[P_BROW] = 1.0
		_pt[P_LID] = minf(_pt[P_LID], 0.85)
		_pt[P_PUPIL] *= 0.88
	elif eye_style == "sleepy":
		_pt[P_LID] = minf(_pt[P_LID], 0.56)

	# ---- ease parameters (fast pop for a near miss)
	var rate := 34.0 if (_react == "near_miss" and _react_t < 0.15) else 15.0
	var a := 1.0 - exp(-rate * delta)
	for i in NP:
		_p[i] += (_pt[i] - _p[i]) * a
	# eye family switch through a quick close/open
	_fam_want = fam
	if _fam != _fam_want:
		_morph -= delta / 0.06
		if _morph <= 0.0:
			_morph = 0.0
			_fam = _fam_want
	else:
		_morph = minf(1.0, _morph + delta / 0.08)

	# ---- where the pupils look
	var want: Vector2 = b.look_dir
	var idle_look: bool = _idle_act != "" or b._undriven > 2.0
	if _react_k > 0.0 and _react == "nervous":
		want = Vector2(sin(_t * 9.0) * 0.8, 0.1)
	elif _react_k > 0.0 and _react == "bored":
		want = Vector2(0.75, 0.3)
	elif dash_k > 0.5:
		want = _dash_dir
	elif want == Vector2.ZERO:
		want = _vel / 700.0
		if _vel.length() < 80.0:
			_glance_cd -= delta * (1.8 if idle_look else 1.0)
			if _glance_cd <= 0.0:
				_glance_cd = _rng.randf_range(1.2, 3.4)
				_glance = Vector2.ZERO if _rng.randf() < 0.35 else Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.4, 0.9)
				if idle_look and _rng.randf() < 0.6:
					_glance = Vector2(signf(_rng.randf() - 0.5), _rng.randf_range(-0.4, 0.2)).normalized() * 0.95
			want += _glance
	want = want.limit_length(1.0)
	_look = _look.lerp(want, 1.0 - exp(-12.0 * delta))
	var head_want := _look * (3.2 if idle_look else 1.6)
	_head = _head.lerp(head_want, 1.0 - exp(-6.0 * delta))

	# ---- blinks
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
	elif auto_blink and not (_react == "near_miss" and _react_k > 0.0):
		_blink_cd -= delta
		if _blink_cd <= 0.0:
			_blink_t = 0.0

	# googly pupils: gravity + inertia from body acceleration, bouncing inside the eye
	if eye_style == "googly":
		var f := maxf(_radius / DESIGN_R, 0.2)
		for i in 2:
			var ga := Vector2(0, 700.0) - _body_acc / f * 0.55
			var v := _gv[i] + ga * delta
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


# ---------------------------------------------------------------- build (into the blob batch)

var _b: BatchScript
var _segs := 22
var _ys := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])


func build(b: BatchScript, _blob) -> void:
	var m := _outline.size()
	if m < 3:
		return
	_b = b
	var f := maxf(_radius / DESIGN_R, 0.15)
	_segs = clampi(int(14.0 + 10.0 * f), 12, 26)
	b.aa = 1.0
	var wr := clampf(_half.x / _radius, 0.35, 1.8)
	var hr := clampf(_half.y / _radius, 0.35, 1.8)
	var spd := _vel.length()
	var lean := (_vel / 1500.0).limit_length(1.0) * Vector2(5.0, 3.5) * f
	var fc := Vector2(_c.x, _c.y - _half.y * 0.1) + lean + _head * f
	var rot := _rot * 0.7 + clampf(_vel.x / 4000.0, -0.1, 0.1)
	_xf = Transform2D(rot, Vector2(f, f), 0.0, fc)
	b.xf = _xf

	var eye_dx := 17.0 * wr
	var eye_y := -4.0 * hr
	var mouth_y := 13.5 * hr
	var sw := sqrt(wr)
	var sh := sqrt(hr)

	# cheeks
	var blush := BLUSH
	blush.a = _p[X_BLUSH]
	if eye_style != "cyclops":
		for s in 2:
			var sg := -1.0 if s == 0 else 1.0
			b.d_sprite(Art.A_SOFT, Vector2(sg * (eye_dx + 5.0 * wr), eye_y + 11.5 * hr), Vector2(14.0 * sw, 8.0 * sh), blush)
	else:
		for s in 2:
			var sg2 := -1.0 if s == 0 else 1.0
			b.d_sprite(Art.A_SOFT, Vector2(sg2 * 19.0 * wr, eye_y + 12.0 * hr), Vector2(13.0 * sw, 7.5 * sh), blush)

	_draw_eyes(eye_dx, eye_y, sw, sh, wr, hr)
	_draw_mouth(Vector2(0, mouth_y), clampf(wr, 0.6, 1.3), spd)
	_draw_extras(wr, hr, f)
	# v1.2: hat / accessory on the wobbling top (same batch)
	if _acc == null:
		_acc = AccessoryScript.new()
	_acc.build(b, self)

	if _shield > 0.01:
		b.xf = Transform2D.IDENTITY
		var rr := maxf(_half.x, _half.y) * 1.22 + 4.0 * f
		rr *= 1.0 + 0.03 * sin(_t * 5.0)
		b.d_clear()
		b.d_ellipse(_bbc, rr, rr, 40)
		b.d_stroke(maxf(1.5, 2.6 * f), Color(0.85, 1.0, 0.96, 0.6 * _shield), true)
		b.d_clear()
		var r2 := rr - 4.0 * f
		for k in 13:
			var ang := -2.55 + 1.0 * float(k) / 12.0
			b.d_add(_bbc + Vector2(cos(ang), sin(ang)) * r2)
		b.d_stroke(maxf(1.5, 3.2 * f), Color(1, 1, 1, 0.8 * _shield), false)
		for i in 3:
			var an := _t * 1.4 + TAU * float(i) / 3.0
			var sp := _bbc + Vector2(cos(an), sin(an)) * rr
			var tw := 0.6 + 0.4 * sin(_t * 7.0 + i * 2.0)
			b.sprite_at(Art.A_TWINKLE, sp, Vector2.ONE * 14.0 * f * tw, Color(1, 1, 1, 0.9 * _shield))
		b.xf = _xf


# ---------------------------------------------------------------- primitives (design frame)

func _disc(p: Vector2, r: float, col: Color) -> void:
	_b.d_sprite(Art.A_DISC, p, Vector2(r, r) * 2.0, col)


func _oval(p: Vector2, rx: float, ry: float, col: Color) -> void:
	_b.d_sprite(Art.A_DISC, p, Vector2(rx, ry) * 2.0, col)


## Open stroke through the current design polygon with round caps.
func _stroke(col: Color, w: float) -> void:
	_b.d_stroke(w, col, false, true)


func _line(a: Vector2, c: Vector2, col: Color, w: float) -> void:
	_b.d_clear()
	_b.d_add(a)
	_b.d_add(c)
	_b.d_stroke(w, col, false, true)


func _curve(a: Vector2, ctrl: Vector2, c: Vector2, segs: int, col: Color, w: float) -> void:
	_b.d_clear()
	_b.d_quad(a, ctrl, c, segs)
	_b.d_stroke(w, col, false, true)


# ---------------------------------------------------------------- eyes

func _draw_eyes(dx: float, ey: float, sw: float, sh: float, wr: float, hr: float) -> void:
	var cyc := eye_style == "cyclops"
	var c0 := Vector2(0, ey - 1.0) if cyc else Vector2(-dx, ey)
	var c1 := Vector2(dx, ey)
	var ne := 1 if cyc else 2
	var rx := (15.0 if cyc else 10.2) * sw
	var ry := (17.0 if cyc else 12.4) * sh
	var mo := _morph * _morph * (3.0 - 2.0 * _morph)

	if eye_style != "shades" and _fam != F_OPEN:
		for i in ne:
			var c := c0 if i == 0 else c1
			match _fam:
				F_ARC:
					_curve(c + Vector2(-rx * 0.95, ry * 0.3), c + Vector2(0, ry * (0.3 - 1.45 * mo)), c + Vector2(rx * 0.95, ry * 0.3), 10, _ink, 3.2)
				F_HURT:
					var s := 1.0 if (i == 0 and not cyc) else -1.0
					if cyc:
						s = 1.0
					_b.d_clear()
					_b.d_add(c + Vector2(-s * rx * 0.75, -ry * 0.62 * mo))
					_b.d_add(c + Vector2(s * rx * 0.6, 0))
					_b.d_add(c + Vector2(-s * rx * 0.75, ry * 0.62 * mo))
					_stroke(_ink, 3.2)
				F_DIZZY:
					var s2 := 1.0 if i == 0 else -1.0
					_b.d_clear()
					for k in 26:
						var t := float(k) / 25.0
						var an := t * TAU * 1.9 * s2 + _t * 7.0 * s2
						_b.d_add(c + Vector2(cos(an) * rx, sin(an) * ry) * (0.12 + 0.85 * t) * mo)
					_b.d_stroke(2.4, _ink, false, true)
				F_SLEEP:
					_curve(c + Vector2(-rx * 0.95, -ry * 0.05), c + Vector2(0, ry * 0.8 * mo), c + Vector2(rx * 0.95, -ry * 0.05), 10, _ink, 3.0)
					var s3 := -1.0 if i == 0 else 1.0
					_line(c + Vector2(s3 * rx * 0.9, ry * 0.02), c + Vector2(s3 * rx * 1.25, -ry * 0.2), _ink, 2.2)
		return

	var open := _blink_open() * (mo if _fam == F_OPEN else 1.0) * (1.0 - _p[X_SHUT])
	var lid := _p[P_LID]
	var slope := _p[P_SLOPE]
	var bot := _p[P_BOT]
	var scale := _p[P_SCALE]
	var pupil := _p[P_PUPIL]
	var look := _look
	match eye_style:
		"shades":
			_draw_shades(c0, c1, ne, rx, ry, wr)
		"dot":
			for i in ne:
				var c := c0 if i == 0 else c1
				var dc := c + look * Vector2(1.8, 1.4) + Vector2(0, 2.0)
				var drx := 3.9 * sw * scale
				var dry := 5.0 * sh * scale * maxf(open, 0.12)
				if open < 0.2:
					_curve(dc + Vector2(-4.0, 0), dc + Vector2(0, 2.2), dc + Vector2(4.0, 0), 6, _ink, 2.4)
				else:
					_b.d_clear()
					_b.d_ellipse(dc, drx, dry, 14)
					_b.d_fill(_ink)
					_disc(dc + Vector2(-drx * 0.32, -dry * 0.4), drx * 0.36 * (1.0 + 0.4 * _p[P_SPARK]), WHITE)
		"heart":
			var beat := 1.0 + 0.12 * pow(maxf(0.0, sin(_t * 5.5)), 8.0)
			for i in ne:
				var c := c0 if i == 0 else c1
				var hc := c + look * Vector2(1.6, 1.2)
				var hs := rx * 1.08 * scale * beat
				if open < 0.2:
					_curve(hc + Vector2(-rx * 0.85, 0), hc + Vector2(0, ry * 0.45), hc + Vector2(rx * 0.85, 0), 8, _ink, 2.8)
					continue
				_b.d_clear()
				var hn := 26
				for k in hn:
					var t := TAU * float(k) / float(hn)
					var x := 16.0 * pow(sin(t), 3)
					var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
					var hp := hc + Vector2(x, -y - 2.5) * (hs / 16.0)
					hp.y = hc.y + (hp.y - hc.y) * open
					_b.d_add(hp)
				_b.commit()
				_b.fill(HEART, false)
				_b.stroke(2.0 * _xf.x.length(), HEART_DARK, true, false)
				_b.d_sprite(Art.A_SOFT, hc + Vector2(0, hs * 0.3), Vector2(hs * 1.2, hs * 0.7), Color(1.0, 0.55, 0.7, 0.55))
				_oval(hc + Vector2(-hs * 0.45, -hs * 0.38 * open), hs * 0.24, hs * 0.17 * open, Color(1, 1, 1, 0.95))
				_disc(hc + Vector2(hs * 0.38, hs * 0.05), hs * 0.08, Color(1, 1, 1, 0.8))
		"googly":
			for i in ne:
				var c := c0 if i == 0 else c1
				var er := (11.8 if i == 0 else 10.4) * sqrt(sw * sh) * scale
				var gc := c + Vector2(0, -1.5 if i == 0 else 0.5)
				_b.d_clear()
				_b.d_ellipse(gc, er, er, _segs)
				_b.commit()
				if open > 0.3:
					_b.fill(WHITE, false)
					var pr := er * 0.47 * pupil
					var pc := gc + _gp[i] * (er / 11.0)
					_disc(pc, pr, INK)
					_disc(pc + Vector2(-pr * 0.35, -pr * 0.38), pr * 0.3, WHITE)
				else:
					_b.fill(body_color.lightened(0.1), false)
				_b.stroke(2.2 * _xf.x.length(), INK, true, false)
				if open <= 0.3:
					_curve(gc + Vector2(-er * 0.85, 0), gc + Vector2(0, er * 0.4), gc + Vector2(er * 0.85, 0), 8, _ink, 2.4)
		_:
			for i in ne:
				var s := -1.0 if i == 0 else 1.0   # -1 left eye (inner side is +x)
				if cyc:
					s = 0.0
				_draw_eye(c0 if i == 0 else c1, rx * scale, ry * scale, open, lid, -s * slope, bot, look, pupil, s)

	# brows: slanted (angry > 0 / worried < 0) and raised surprise arcs, both fade in
	if eye_style != "shades" and _fam == F_OPEN:
		var bw := _p[P_BROW]
		var tilt := clampf(slope / 0.6, -1.0, 1.0)
		if bw > 0.02:
			var col := Color(_ink, _ink.a * minf(bw * 1.4, 1.0))
			for i in ne:
				var c := c0 if i == 0 else c1
				var s := -1.0 if i == 0 else 1.0
				var lift := (1.0 - bw) * ry * 0.25
				if cyc:
					var dip := 0.82 if tilt >= 0.0 else 1.25
					_b.d_clear()
					_b.d_add(c + Vector2(-rx * 0.9, -ry * 1.05 - lift))
					_b.d_add(c + Vector2(0, -ry * lerpf(1.05, dip, absf(tilt)) - lift))
					_b.d_add(c + Vector2(rx * 0.9, -ry * 1.05 - lift))
					_stroke(col, 3.4)
					continue
				var outer := c + Vector2(s * rx * 1.05, -ry * (1.22 - 0.04 * minf(tilt, 0.0)) - lift)
				var inner := c + Vector2(-s * rx * 0.75, -ry * (1.2 - 0.36 * tilt) - lift)
				_line(outer, inner, col, 3.4)
		var bu := _p[P_BROWUP]
		if bu > 0.02:
			var col2 := Color(_ink, _ink.a * minf(bu * 1.3, 1.0))
			var up := 1.25 + 0.25 * bu
			for i in ne:
				var c := c0 if i == 0 else c1
				_curve(c + Vector2(-rx * 0.8, -ry * up), c + Vector2(0, -ry * (up + 0.35)), c + Vector2(rx * 0.8, -ry * up), 8, col2, 2.4)


## Generic eye: sclera + styled pupil + highlights, with lids (lid/slope/bot) and blink (open).
func _draw_eye(c: Vector2, rx: float, ry: float, open: float, lid: float, slope: float, bot: float, look: Vector2, pupil: float, side: float) -> void:
	var b := _b
	var sc := _xf.x.length()
	if open < 0.18:
		_curve(c + Vector2(-rx * 0.9, 0), c + Vector2(0, ry * 0.45), c + Vector2(rx * 0.9, 0), 8, _ink, 2.8)
		return
	var ery := ry * open
	var ec := c + Vector2(0, ry - ery) * 0.35
	var cut := (1.0 - lid) * 1.6 + 0.18 * minf(absf(slope) / 0.3, 1.0)
	var top := -INF
	if cut > 0.002:
		top = ec.y - ery + cut * ery
	var botl := INF
	if bot > 0.002:
		botl = ec.y + ery - bot * ery * 0.7
	var big := eye_style == "sparkle" or eye_style == "cyclops"
	if eye_style == "sparkle":
		rx *= 1.12
		ery *= 1.1
	b.d_clear()
	b.d_ellipse(ec, rx, ery, _segs)
	b.d_clip(ec.x, top, slope, botl)
	if b.d_count() < 3:
		return
	b.commit()
	b.fill(WHITE, false)
	# keep the sclera outline in the output scratch for later: re-stroke after the pupil
	var spark := _p[P_SPARK]
	var pr := rx * (0.66 if not big else 0.74) * pupil
	var pry := pr * 1.1 * open
	var reach := Vector2(maxf(rx - pr * 0.95, 0.0), maxf(ery - pry * 0.95, 0.0)) * 0.85
	var pc := ec + look * reach + Vector2(0, ery * 0.06)
	var ps := maxi(_segs - 4, 10)
	match eye_style:
		"star":
			b.d_clear()
			var srot := sin(_t * 1.5) * 0.15
			for k in 10:
				var an := -PI * 0.5 + srot + k * PI / 5.0
				var rr := pr * 1.18 if k % 2 == 0 else pr * 0.52
				b.d_add(pc + Vector2(cos(an), sin(an)) * rr)
			b.d_clip(ec.x, top, slope, botl)
			b.commit()
			b.fill(GOLD)
			b.stroke(1.4 * sc, GOLD_DARK, true, false)
			_disc(pc + Vector2(-pr * 0.25, -pr * 0.3), pr * 0.22, Color(1, 1, 1, 0.95))
		"sparkle", "cyclops":
			var irc := Color.from_hsv(fposmod(body_color.h + (0.0 if eye_style == "sparkle" else 0.45), 1.0), 0.72, 0.42)
			var irl := Color.from_hsv(fposmod(body_color.h + (0.04 if eye_style == "sparkle" else 0.45), 1.0), 0.55, 0.92)
			b.d_clear()
			b.d_ellipse(pc, pr, pry, ps)
			b.d_clip(ec.x, top, slope, botl)
			b.d_fill(irc)
			b.d_clear()
			b.d_ellipse(pc + Vector2(0, pry * 0.38), pr * 0.72, pry * 0.5, ps - 2)
			b.d_clip(ec.x, top, slope, botl)
			b.d_fill(irl.lerp(irc, 0.25))
			b.d_clear()
			b.d_ellipse(pc, pr * 0.48, pry * 0.5, 12)
			b.d_clip(ec.x, top, slope, botl)
			b.d_fill(INK)
			if _visible_y(pc + Vector2(-pr * 0.35, -pry * 0.42), top, slope, ec.x):
				_oval(pc + Vector2(-pr * 0.35, -pry * 0.42), pr * 0.36, pry * 0.3, WHITE)
			_disc(pc + Vector2(pr * 0.42, pry * 0.42), pr * 0.15, Color(1, 1, 1, 0.9))
			var tw := 0.75 + 0.25 * sin(_t * 4.0 + side)
			if _visible_y(pc + Vector2(pr * 0.4, -pry * 0.5), top, slope, ec.x):
				b.d_sprite(Art.A_TWINKLE, pc + Vector2(pr * 0.42, -pry * 0.5), Vector2.ONE * pr * 0.95 * tw * (1.0 + 0.5 * spark), WHITE)
		_:
			b.d_clear()
			b.d_ellipse(pc, pr, pry, ps)
			b.d_clip(ec.x, top, slope, botl)
			b.d_fill(INK)
			var hpos := pc + Vector2(-pr * 0.34, -pry * 0.38)
			if _visible_y(hpos, top, slope, ec.x):
				_disc(hpos, pr * 0.36 * (1.0 + 0.25 * spark), WHITE)
			_disc(pc + Vector2(pr * 0.38, pry * 0.36), pr * 0.15, Color(1, 1, 1, 0.85))
			if spark > 0.05:
				var tw2 := (0.85 + 0.15 * sin(_t * 9.0 + side * 2.0)) * spark
				b.d_sprite(Art.A_TWINKLE, pc + Vector2(pr * 0.3, -pry * 0.55), Vector2.ONE * pr * 1.25 * tw2, Color(1, 1, 1, minf(spark * 1.5, 1.0)))
	# sclera outline
	b.d_clear()
	b.d_ellipse(ec, rx, ery, _segs)
	b.d_clip(ec.x, top, slope, botl)
	b.d_stroke(1.8, INK, true, false)
	if eye_style == "sparkle" and side != 0.0:
		# two lashes at the outer corner
		var oc := ec + Vector2(side * rx * 0.82, -ery * 0.62)
		_line(oc, oc + Vector2(side * 4.2, -2.6), _ink, 2.0)
		var oc2 := ec + Vector2(side * rx * 0.98, -ery * 0.25)
		_line(oc2, oc2 + Vector2(side * 4.4, -0.8), _ink, 2.0)
	if top > -INF:
		# lid line (fades in with the cut so it never pops)
		var la := clampf(cut / 0.12, 0.0, 1.0)
		var y0 := top + slope * (-rx * 1.02)
		var y1 := top + slope * (rx * 1.02)
		_line(Vector2(ec.x - rx * 1.02, y0), Vector2(ec.x + rx * 1.02, y1), Color(_ink, _ink.a * la), 2.6)


func _visible_y(p: Vector2, top: float, slope: float, cx: float) -> bool:
	return top == -INF or p.y > top + slope * (p.x - cx) + 0.5


func _draw_shades(c0: Vector2, c1: Vector2, ne: int, rx: float, ry: float, wr: float) -> void:
	var b := _b
	var sc := _xf.x.length()
	var tilt := 0.0
	if _expr == "hurt" or _expr == "dizzy":
		tilt = 0.18 * sin(_t * 3.0) + 0.12
	var lens_w := rx * 1.32
	var lens_h := ry * 0.92
	var frame := Color("161020")
	var lens := Color("2a1f3d")
	var yb := -lens_h * 0.55
	# temples + bridge behind the lenses
	_line(c0 + Vector2(-lens_w * 0.95, yb).rotated(tilt), c0 + Vector2(-lens_w * 1.7 * wr, yb - 1.0).rotated(tilt), frame, 2.6)
	_line(c1 + Vector2(lens_w * 0.95, yb).rotated(tilt), c1 + Vector2(lens_w * 1.7 * wr, yb - 1.0).rotated(tilt), frame, 2.6)
	if ne > 1:
		_curve(c0 + Vector2(lens_w * 0.8, yb).rotated(tilt), (c0 + c1) * 0.5 + Vector2(0, yb - 3.0), c1 + Vector2(-lens_w * 0.8, yb).rotated(tilt), 8, frame, 3.0)
	for i in ne:
		var c := c0 if i == 0 else c1
		b.d_clear()
		var segs := 24
		for k in segs:
			var a := TAU * float(k) / float(segs)
			var cx := cos(a)
			var sy := sin(a)
			var x := signf(cx) * pow(absf(cx), 0.55) * lens_w
			var y := signf(sy) * pow(absf(sy), 0.55 if sy < 0.0 else 0.8) * lens_h
			if sy < 0.0:
				y *= 0.8
			b.d_add(c + Vector2(x, y + 0.5).rotated(tilt))
		b.commit()
		b.fill(lens, false)
		var c2 := c + Vector2(0, lens_h * 0.08)
		b.d_sprite(Art.A_SOFT, c2 + Vector2(0, lens_h * 0.45), Vector2(lens_w * 1.7, lens_h * 1.1), Color(0.62, 0.36, 0.95, 0.45))
		_line(c2 + Vector2(-lens_w * 0.55, lens_h * 0.1), c2 + Vector2(-lens_w * 0.05, -lens_h * 0.55), Color(1, 1, 1, 0.75), 2.4)
		_line(c2 + Vector2(-lens_w * 0.1, lens_h * 0.25), c2 + Vector2(lens_w * 0.22, -lens_h * 0.2), Color(1, 1, 1, 0.45), 1.6)
		# re-emit the lens outline
		b.d_clear()
		for k in segs:
			var a2 := TAU * float(k) / float(segs)
			var cx2 := cos(a2)
			var sy2 := sin(a2)
			var x2 := signf(cx2) * pow(absf(cx2), 0.55) * lens_w
			var y2 := signf(sy2) * pow(absf(sy2), 0.55 if sy2 < 0.0 else 0.8) * lens_h
			if sy2 < 0.0:
				y2 *= 0.8
			b.d_add(c + Vector2(x2, y2 + 0.5).rotated(tilt))
		b.commit()
		b.stroke(2.4 * sc, frame, true, false)
	var bw := maxf(_p[P_BROW], 1.0 if (_expr == "squint") else 0.0)
	if bw > 0.05:
		for i in ne:
			var s := -1.0 if i == 0 else 1.0
			var c := c0 if i == 0 else c1
			var tl := clampf(_p[P_SLOPE] / 0.6, -1.0, 1.0)
			_line(c + Vector2(s * lens_w * 0.9, -lens_h * 1.45), c + Vector2(-s * lens_w * 0.5, -lens_h * (1.25 - 0.2 * tl)), Color(_ink, _ink.a * minf(bw, 1.0)), 3.2)


# ---------------------------------------------------------------- mouth

## One parametric mouth for every expression: a centre line (width, smile curve, tilt, wave, zigzag) opened into
## a D grin (round 0) or an O (round 1) by `open`. All parameters blend, so mouths morph smoothly.
func _draw_mouth(m: Vector2, wm: float, spd: float) -> void:
	var b := _b
	var w := _p[M_W] * wm
	var curve := _p[M_CURVE]
	var open := _p[M_OPEN]
	var rnd := clampf(_p[M_ROUND], 0.0, 1.0)
	var wave := _p[M_WAVE]
	var zig := _p[M_ZIG]
	var tilt := _p[M_TILT]
	# a fast blob gasps a little "o"
	if (_expr == "idle" or _expr == "squint") and spd > 1000.0 and open < 3.0:
		var k2 := clampf((spd - 1000.0) / 900.0, 0.0, 1.0)
		open = lerpf(open, 7.6 + 4.0 * k2, k2)
		rnd = lerpf(rnd, 1.0, k2)
		w = lerpf(w, 3.4 + 1.6 * k2, k2)
		curve *= 1.0 - k2
	var bend := curve * 3.35 * (1.0 - 0.5 * rnd)
	var ns := 12
	var ph := _t * 6.0 if _expr == "dizzy" else 0.0
	var ys := _ys
	for k in ns + 1:
		var u := -1.0 + 2.0 * float(k) / float(ns)
		var y := m.y - 0.5 + 2.0 * rnd + bend * (1.0 - u * u) * 0.5 - curve * 0.5 + tilt * u * -2.6
		y += wave * sin(u * PI * 1.5 + ph)
		if zig > 0.0:
			y += zig * (1.0 if k % 2 == 0 else -1.0)
		ys[k] = y
	if open < 0.6:
		b.d_clear()
		for k in ns + 1:
			var u2 := -1.0 + 2.0 * float(k) / float(ns)
			b.d_add(Vector2(m.x + u2 * w, ys[k]))
		_stroke(_ink, 2.6)
		return
	# filled mouth: top edge left -> right, bottom edge right -> left
	b.d_clear()
	for k in ns + 1:
		var u3 := -1.0 + 2.0 * float(k) / float(ns)
		var s3 := sqrt(maxf(1.0 - u3 * u3, 0.0))
		b.d_add(Vector2(m.x + u3 * w, ys[k] - rnd * open * 0.5 * s3))
	for k in range(ns - 1, 0, -1):
		var u4 := -1.0 + 2.0 * float(k) / float(ns)
		var s4 := sqrt(maxf(1.0 - u4 * u4, 0.0))
		var depth := open * s4 * lerpf(0.82 + 0.18 * absf(u4), 1.0, rnd)
		b.d_add(Vector2(m.x + u4 * w, ys[k] - rnd * open * 0.5 * s4 + depth))
	b.d_fill(MOUTH, false)
	# tongue in open grins
	var ta := clampf((open - 4.0) / 4.0, 0.0, 1.0) * (1.0 - rnd)
	if ta > 0.02:
		var tc := Vector2(m.x, ys[ns / 2] + open * 0.62)
		b.d_clear()
		b.d_ellipse(tc, w * 0.45, open * 0.24, 14)
		var lim := ys[ns / 2] + open * 0.82
		for i in b.d_count():
			var p := b.d_get(i)
			var uu := clampf((p.x - m.x) / w, -1.0, 1.0)
			var ymax := ys[ns / 2] + sqrt(maxf(1.0 - uu * uu, 0.0)) * open * 0.85 - 1.0
			p.y = minf(p.y, minf(ymax, lim))
			b.d_set(i, p)
		b.d_fill(Color(TONGUE, ta))
	# outline of the opening (re-emit the polygon)
	b.d_clear()
	for k in ns + 1:
		var u5 := -1.0 + 2.0 * float(k) / float(ns)
		var s5 := sqrt(maxf(1.0 - u5 * u5, 0.0))
		b.d_add(Vector2(m.x + u5 * w, ys[k] - rnd * open * 0.5 * s5))
	for k in range(ns - 1, 0, -1):
		var u6 := -1.0 + 2.0 * float(k) / float(ns)
		var s6 := sqrt(maxf(1.0 - u6 * u6, 0.0))
		var depth2 := open * s6 * lerpf(0.82 + 0.18 * absf(u6), 1.0, rnd)
		b.d_add(Vector2(m.x + u6 * w, ys[k] - rnd * open * 0.5 * s6 + depth2))
	b.d_stroke(lerpf(2.2, 2.0, rnd), _ink, true, false)


# ---------------------------------------------------------------- extras

func _draw_extras(wr: float, hr: float, f: float) -> void:
	var b := _b
	var top_y := -_half.y / f * 0.9
	var zz := _p[X_ZZ]
	if zz > 0.02:
		for i in 3:
			var ph := fposmod(_t * 0.45 + float(i) / 3.0, 1.0)
			var s := 2.4 + ph * 3.2
			var p := Vector2(20.0 * wr + ph * 16.0, top_y - 2.0 - ph * 26.0)
			var col := outline_color
			col.a = sin(ph * PI) * 0.95 * minf(zz * 1.2, 1.0)
			b.d_clear()
			b.d_add(p + Vector2(-s, -s))
			b.d_add(p + Vector2(s, -s))
			b.d_add(p + Vector2(-s, s))
			b.d_add(p + Vector2(s, s))
			b.d_stroke(2.2, col, false, false)
	var st := _p[X_STARS]
	if st > 0.02:
		for i in 3:
			var a := _t * 5.0 + TAU * float(i) / 3.0
			var p2 := Vector2(cos(a) * 19.0 * wr, top_y - 3.0 + sin(a) * 5.0)
			var front := sin(a) > 0.0
			var sz := (11.0 if front else 8.0) * minf(st * 1.3, 1.0)
			b.d_sprite(Art.A_STAR, p2, Vector2(sz, sz), Color(GOLD, (1.0 if front else 0.7) * minf(st * 1.3, 1.0)), a)
	var sw := _p[X_SWEAT]
	if sw > 0.02:
		var drip := fposmod(_t * 0.7, 1.0)
		var dp := Vector2(23.0 * wr, -14.0 * hr + drip * 5.0 * sw)
		var sc := 0.6 + 0.4 * minf(sw * 1.4, 1.0)
		b.d_clear()
		for k in 14:
			var a2 := TAU * float(k) / 14.0
			var r := 3.6 * sc * (1.0 - 0.55 * pow(maxf(0.0, -sin(a2)), 3.0))
			b.d_add(dp + Vector2(cos(a2) * r, sin(a2) * r * 1.25 - pow(maxf(0.0, -sin(a2)), 6.0) * 4.0 * sc))
		var al := minf(sw * 1.5, 1.0) * (1.0 - smoothstep(0.75, 1.0, drip) * 0.6)
		b.d_fill(Color(SWEAT, SWEAT.a * al), false)
		b.d_stroke(1.2, Color(SWEAT_LINE, SWEAT_LINE.a * al), true, false)
		_disc(dp + Vector2(-1.0, 0.5) * sc, 1.0 * sc, Color(1, 1, 1, 0.9 * al))
	var tw := _p[X_TWINKLE]
	if tw > 0.02:
		for i in 2:
			var ph2 := fposmod(_t * 1.3 + i * 0.5, 1.0)
			var s2 := sin(ph2 * PI)
			var p3 := Vector2((-1.0 if i == 0 else 1.0) * 30.0 * wr, top_y + 8.0 - ph2 * 6.0)
			b.d_sprite(Art.A_TWINKLE, p3, Vector2.ONE * 12.0 * s2 * (0.6 + 0.4 * tw), Color(1, 1, 0.85, s2 * minf(tw * 1.3, 1.0)))
		if _fever > 0.05 or (_react == "celebrate" and _react_k > 0.05):
			var k := maxf(_fever, _react_k if _react == "celebrate" else 0.0)
			for i in 4:
				var an := _t * 2.2 + TAU * float(i) / 4.0
				var rr := Vector2(_half.x, _half.y) / f * 1.18
				var p4 := Vector2(cos(an) * rr.x, sin(an) * rr.y * 0.9 + 4.0)
				var tw3 := 0.55 + 0.45 * sin(_t * 8.0 + i * 1.7)
				b.d_sprite(Art.A_TWINKLE, p4, Vector2.ONE * 13.0 * tw3, Color(1.0, 0.93, 0.55, 0.9 * k * tw3))
	# relief exhale puff
	if _react == "relief" and _react_t < 0.8:
		var u := _react_t / 0.8
		var pp := Vector2(10.0 + u * 16.0, 16.0 * hr - u * 6.0)
		var ps := 5.0 + u * 9.0
		b.d_sprite(Art.A_SOFT, pp, Vector2(ps, ps * 0.8) * 1.6, Color(1, 1, 1, 0.75 * (1.0 - u)))
		b.d_sprite(Art.A_SOFT, pp + Vector2(5.0, -3.0) * (0.5 + u), Vector2(ps, ps) * 1.1, Color(1, 1, 1, 0.5 * (1.0 - u)))
	# charge: crackling sparks at full charge
	if _charge > 0.85:
		var ck := (_charge - 0.85) / 0.15
		for i in 3:
			var an2 := _t * 11.0 + TAU * float(i) / 3.0
			var rr2 := Vector2(_half.x, _half.y) / f * (1.05 + 0.08 * sin(_t * 30.0 + i))
			var p5 := Vector2(cos(an2) * rr2.x, sin(an2) * rr2.y + 4.0)
			b.d_sprite(Art.A_TWINKLE, p5, Vector2.ONE * 11.0 * ck, Color(1, 1, 0.9, 0.9 * ck), an2)
