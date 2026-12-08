extends "res://scripts/world/obstacles/obstacle_base.gd"
## Telegraphed falling hazards: spouts at the top of the band drop goo balls down fixed lanes.
## Each lane warns first (blinking dashed column + target ring on the ground marker) for WARN s, then a drop
## falls through the band at `fall` px/s (relative to the world), splashes and the lane rests.
## params: lanes (Array[float] x), span (band height), period, fall (px/s), r (drop radius), phase (0..1),
##         stagger (phase offset between consecutive lanes, fraction of period).
## Lanes must be >= 240 px apart so even simultaneous drops leave a MIN_GAP corridor.

const WARN := 0.9
const SPLASH := 0.35

var lanes: Array = [180.0, 540.0]
var span := 520.0
var period := 2.6
var fall := 420.0
var r := 17.0
var phase := 0.0
var stagger := 0.5


func _build() -> void:
	display_name = "Goo Rain"
	hazard_kind = true
	lanes = params.get("lanes", [180.0, 540.0])
	span = params.get("span", 520.0)
	fall = params.get("fall", 420.0)
	r = params.get("r", 17.0)
	phase = params.get("phase", 0.0)
	stagger = params.get("stagger", 0.5)
	period = maxf(params.get("period", 2.6), WARN + span / fall + SPLASH + 0.25)
	height = span + 120.0
	pivot = Vector2(360, -span * 0.5 - 20.0)
	squish_axes = Vector2(0, 0.5)
	breathe = 0.0
	lean_amt = 0.0
	dyn = true
	var m := Art.buf()
	var hz := Art.hazard(style)
	var sd := Art.solid_dark(style)
	for lx in lanes:
		var x: float = lx
		var top := Vector2(x, -span * 0.5 - 22.0)
		# spout (little drain pipe with a goo lip)
		var pipe := Art.rrect(Rect2(x - 26.0, top.y - 26.0, 52.0, 34.0), 12.0, 4)
		m.convex(Art.shifted(pipe, Vector2(0, 4)), Color(0, 0, 0, 0.2))
		m.gpoly(pipe, Art.vgrad(pipe, Art.solid_light(style), sd))
		m.line(pipe, sd.darkened(0.4), 2.0, true)
		m.convex(Art.ellipse_pts(top + Vector2(0, 8), 16.0, 6.0, 0.0, 14), hz.darkened(0.2))
		m.circle(top + Vector2(-7, -14), 3.0, Color(1, 1, 1, 0.6), 6)
		# ground marker at the bottom of the lane
		var gm := Vector2(x, span * 0.5)
		m.arc(gm, r + 10.0, 0.0, TAU, Art.a(hz, 0.35), 2.0, 20)
		m.seg(gm + Vector2(-8, 0), gm + Vector2(8, 0), Art.a(hz, 0.35), 2.0)
		m.seg(gm + Vector2(0, -8), gm + Vector2(0, 8), Art.a(hz, 0.35), 2.0)
	set_mesh(m)


## Lane state at time: [state, f, y]: 0 idle, 1 warn, 2 falling (y = drop centre), 3 splash.
func lane_state(i: int, time: float) -> Array:
	var u := fposmod(time + (phase + float(i) * stagger) * period, period)
	if u < WARN:
		return [1, u / WARN, -span * 0.5]
	u -= WARN
	var ft := span / fall
	if u < ft:
		return [2, u / ft, -span * 0.5 + u * fall]
	u -= ft
	if u < SPLASH:
		return [3, u / SPLASH, span * 0.5]
	return [0, 0.0, -span * 0.5]


func _paint_dyn(m: RefCounted) -> void:
	var hz := Art.hazard(style)
	var hl := hz.lightened(0.4)
	for i in lanes.size():
		var x: float = lanes[i]
		var st := lane_state(i, t)
		var s: int = st[0]
		var f: float = st[1]
		var y: float = st[2]
		if s == 1:
			var k := (0.55 + 0.45 * sin(t * lerpf(10.0, 24.0, f))) * (0.5 + 0.5 * f)
			Art.warn_dash(m, Vector2(x, -span * 0.5 + 4.0), Vector2(x, span * 0.5 - r - 6.0), style, t, k, 3.5)
			var gm := Vector2(x, span * 0.5)
			m.arc(gm, (r + 10.0) * (1.4 - 0.4 * f), 0.0, TAU, Art.a(Art.warning(style), 0.9 * k), 3.5, 20)
			# drop swelling at the spout
			m.circle(Vector2(x, -span * 0.5 - 6.0 + f * 8.0), r * (0.4 + 0.5 * f), hz, 12)
		elif s == 2:
			var c := Vector2(x, y)
			if Tuning.quality >= 1:
				m.set_fx(0.0, 0.0, Art.gflags(style))
				m.glow_seg(c + Vector2(0, -60.0), c, r * 1.8, Art.a(Art.hglow(style), 0.4), Art.a(Art.hglow(style), 0.0), 4)
				m.reset_fx()
			# streak + teardrop
			m.seg(c + Vector2(0, -46.0), c + Vector2(0, -r), Art.a(hl, 0.5), r * 0.7)
			var drop := PackedVector2Array([c + Vector2(0, -r * 2.1)])
			for k2 in 12:
				var ang := lerpf(-PI * 0.5 + 0.55, PI * 1.5 - 0.55, float(k2) / 11.0)
				drop.append(c + Vector2(cos(ang), sin(ang)) * r)
			m.gpoly(drop, Art.lgrad(drop, hl, hz.darkened(0.3)))
			m.line(drop, hz.darkened(0.6), 1.8, true)
			m.circle(c + Vector2(-r * 0.35, -r * 0.3), r * 0.22, Color(1, 1, 1, 0.8), 8)
			# target marker brightens as it approaches
			m.arc(Vector2(x, span * 0.5), r + 10.0, 0.0, TAU, Art.a(Art.warning(style), 0.4 + 0.6 * f), 3.0, 20)
		elif s == 3:
			var c2 := Vector2(x, span * 0.5)
			var rr := r + 40.0 * f
			m.arc(c2, rr, PI, TAU, Art.a(hz, 1.0 - f), 4.0 * (1.0 - f) + 1.0, 14)
			for j in 5:
				var d := Vector2.from_angle(PI + PI * (float(j) + 0.5) / 5.0)
				m.circle(c2 + d * (r + 30.0 * f) + Vector2(0, 60.0 * f * f), 4.0 * (1.0 - f) + 1.0, Art.a(hz, 1.0 - f), 8)


func _debris_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in lanes.size():
		var st := lane_state(i, t)
		pts.append(Vector2(float(lanes[i]), float(st[2])))
	return pts


func _on_register(cw: CollisionWorld) -> void:
	for i in lanes.size():
		var st := lane_state(i, t)
		if int(st[0]) == 2:
			var x: float = lanes[i]
			var y: float = st[2]
			cw.add_hazard(Geo.capsule(g(Vector2(x, y - r * 0.9)), g(Vector2(x, y + r * 0.2)), r * 0.92), self)
	# the spouts are solid (blob can bump them)
	for lx in lanes:
		var x2: float = lx
		add_box_solid(cw, Rect2(x2 - 26.0, -span * 0.5 - 48.0, 52.0, 34.0), 8.0)
