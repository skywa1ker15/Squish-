extends "res://scripts/world/obstacles/obstacle_base.gd"
## Event entity: the Goo Monster. A wall of goo rising from the bottom of the SCREEN (it is screen-anchored: the
## generator calls anchor(bottom_local) every frame, so it does not scroll with the world). It rises over RISE s,
## then periodically surges up by `surge` px after a 0.8 s telegraph (dashed line at the surge height, angry eyes).
## Its top edge never comes higher than reach + surge + 10 px (<= 250) above the screen bottom.
## retreat() (or a fever smash) makes it sink back down; is_done() turns true once it is gone and the generator
## recycles it. Hazard: one convex box below the (forgiving) top edge.
## params: reach (rest height, default 170), surge (extra px, 70), period (surge period s, 3.4).

const RISE := 1.4
const SINK := 1.0
const WARN := 0.8
const UP := 0.25
const HOLD := 0.45
const DOWN := 0.6
const WAVE := 160.0
const DEPTH := 560.0

var reach := 170.0
var surge := 70.0
var period := 3.4
var cur_h := 0.0
var retreating := false
var _rise := 0.0
var _sink := 0.0
var _look := Vector2.UP
var body: Node2D
var rim: Node2D


func _build() -> void:
	display_name = "Goo Monster"
	hazard_kind = true
	reach = params.get("reach", 170.0)
	surge = params.get("surge", 70.0)
	period = maxf(params.get("period", 3.4), WARN + UP + HOLD + DOWN + 0.6)
	height = 2000.0      # never recycled by distance; the generator removes it when is_done()
	retreating = false
	_rise = 0.0
	_sink = 0.0
	cur_h = -40.0
	pivot = Vector2(360, 0)
	squish_axes = Vector2(0, 0.6)
	breathe = 0.0
	lean_amt = 0.0
	dyn = true
	set_mesh(null)
	if body == null:
		body = make_part()
		rim = make_part()
	var key := ["chaser", Art.sid(style), Art.hazard(style), Art.accent(style), Tuning.quality]
	(body as Part).mesh = Art.cached(key + ["body"], _build_body)
	(rim as Part).mesh = Art.cached(key + ["rim"], _build_rim)
	body.queue_redraw()
	rim.queue_redraw()


func goo_color() -> Color:
	return Color("2fcf9f") if not Art.is_dark(style) else Color("26e0a8")


## Static body below the wave band (local y 0 = rest top edge, +y downwards).
func _build_body(m: RefCounted) -> void:
	var gc := goo_color()
	var r := Rect2(-80.0, 14.0, W + 160.0, DEPTH)
	m.gpoly(Art.rrect(r, 2.0, 1), Art.vgrad(Art.rrect(r, 2.0, 1), gc, gc.darkened(0.55), r.position.y, r.position.y + 260.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# bubbles rising inside (GPU pulsing)
	for i in 14:
		var p := Vector2(rng.randf_range(20.0, W - 20.0), rng.randf_range(60.0, 260.0))
		var br := rng.randf_range(5.0, 14.0)
		m.set_fx(rng.randf_range(1.2, 2.6), rng.randf() * TAU, 0)
		m.line(Art.circle_pts(p, br, 12), Art.a(gc.lightened(0.45), 0.8), 2.0, true)
		m.circle(p + Vector2(-br * 0.35, -br * 0.35), br * 0.3, Color(1, 1, 1, 0.7), 6)
		m.reset_fx()
	# grin with teeth across the middle
	var mc := Vector2(W * 0.5, 92.0)
	var mouth := PackedVector2Array()
	for i in 17:
		var f := float(i) / 16.0
		mouth.append(mc + Vector2(lerpf(-150.0, 150.0, f), 26.0 * sin(PI * f)))
	for i in 17:
		var f2 := 1.0 - float(i) / 16.0
		mouth.append(mc + Vector2(lerpf(-150.0, 150.0, f2), 26.0 * sin(PI * f2) + 40.0 * sin(PI * f2) * 0.9 + 6.0))
	m.poly(mouth, Color(0.14, 0.03, 0.08, 0.95))
	for i in 9:
		var f3 := (float(i) + 0.5) / 9.0
		var tx := lerpf(-140.0, 140.0, f3)
		var ty := 26.0 * sin(PI * (tx + 150.0) / 300.0)
		m.tri(mc + Vector2(tx - 11.0, ty - 1.0), mc + Vector2(tx + 11.0, ty - 1.0), mc + Vector2(tx, ty + 15.0), Color(1, 1, 0.95))
	# glint
	m.set_fx(0.0, 0.0, MK.FX_GLINT)
	m.rect(Rect2(-80.0, 16.0, W + 160.0, 30.0), Color(1, 1, 1, 0.5))
	m.reset_fx()


## Seamless wavy top band from x = -WAVE .. W + 2*WAVE (slid horizontally by WAVE per loop).
func _build_rim(m: RefCounted) -> void:
	var gc := goo_color()
	var pts := PackedVector2Array()
	var x0 := -WAVE * 2.0
	var x1 := W + WAVE * 2.0
	var n := int((x1 - x0) / 10.0)
	for i in n + 1:
		var x := x0 + float(i) * 10.0
		pts.append(Vector2(x, 6.0 * sin(TAU * x / WAVE) + 4.0 * sin(TAU * x / (WAVE * 0.5) + 1.0)))
	var top := pts.duplicate()
	pts.append(Vector2(x1, 20.0))
	pts.append(Vector2(x0, 20.0))
	if Tuning.quality >= 1:
		m.set_fx(2.0, 0.0, Art.gflags(style))
		m.line(top, Art.a(Art.hglow(style).lerp(gc, 0.5), 0.5), 18.0, false)
		m.reset_fx()
	m.poly(pts, gc.lightened(0.12))
	m.line(top, gc.lightened(0.5), 3.0, false)
	# drips hanging off the crests are drawn as small blobs
	for i in int((x1 - x0) / WAVE):
		var cx := x0 + (float(i) + 0.25) * WAVE
		m.circle(Vector2(cx, -8.0), 7.0, gc.lightened(0.2), 10)
		m.circle(Vector2(cx - 2.0, -10.0), 2.0, Color(1, 1, 1, 0.7), 6)


## Generator: keep the monster glued to the bottom of the screen (local y of the screen bottom).
func anchor(bottom_local: float) -> void:
	position.y = bottom_local


## Surge state at time: [state, f]: 0 rest, 1 warn, 2 up, 3 hold, 4 down.
func surge_state(time: float) -> Array:
	var u := fposmod(time - RISE - 0.6, period)
	if time < RISE + 0.6 or retreating:
		return [0, 0.0]
	var rest := period - WARN - UP - HOLD - DOWN
	if u < rest:
		return [0, u / rest]
	u -= rest
	if u < WARN:
		return [1, u / WARN]
	u -= WARN
	if u < UP:
		return [2, u / UP]
	u -= UP
	if u < HOLD:
		return [3, u / HOLD]
	u -= HOLD
	return [4, u / DOWN]


func _surge_k(st: Array) -> float:
	match int(st[0]):
		2:
			return ease(float(st[1]), 0.4)
		3:
			return 1.0
		4:
			return 1.0 - smoothstep(0.0, 1.0, float(st[1]))
	return 0.0


func _on_tick(dt: float) -> void:
	if retreating:
		_sink = minf(1.0, _sink + dt / SINK)
	else:
		_rise = minf(1.0, _rise + dt / RISE)
	var base := reach * ease(_rise, -1.8)
	var st := surge_state(t)
	cur_h = base + surge * _surge_k(st)
	cur_h = lerpf(cur_h, -60.0, ease(_sink, 1.6))


func retreat() -> void:
	retreating = true


func is_done() -> bool:
	return retreating and _sink >= 1.0


func top_y() -> float:
	return -cur_h


func get_local_bounds() -> Rect2:
	return Rect2(0, -maxf(cur_h, 0.0) - 30.0, W, maxf(cur_h, 0.0) + 60.0)


## Fever / dash: the monster flinches and retreats (counts as a smash once).
func smash(p: Vector2) -> bool:
	if retreating:
		return false
	retreat()
	_smash_t = 0.0
	_spawn_debris(to_local(p))
	bump(p, 1.5)
	return true


func get_smash_color() -> Color:
	return goo_color()


func _debris_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		pts.append(Vector2(W * (float(i) + 0.5) / 6.0, -cur_h))
	return pts


func observe_blobs(blobs: Array) -> void:
	var c := g(Vector2(W * 0.5, -cur_h + 40.0))
	var best := INF
	for b in blobs:
		if b == null or not is_instance_valid(b) or b.dead:
			continue
		var d: Vector2 = (b.center as Vector2) - c
		if d.length() < best:
			best = d.length()
			_look = d / maxf(1.0, d.length())


func _animate(_dt: float) -> void:
	var y := -cur_h
	body.position = Vector2(0, y)
	rim.position = Vector2(-fposmod(t * 70.0, WAVE), y)
	vis_shift = Vector2.ZERO


func _paint_dyn(m: RefCounted) -> void:
	var st := surge_state(t)
	var s: int = st[0]
	var y := -cur_h
	if s == 1:
		var k := (0.55 + 0.45 * sin(t * lerpf(10.0, 26.0, float(st[1]))))
		var sy := -(reach + surge)
		Art.warn_dash(m, Vector2(24.0, sy), Vector2(W - 24.0, sy), style, t, k, 4.0)
		Art.warn_icon(m, Vector2(W * 0.5, sy - 34.0), 16.0, style, k)
	# eyes
	var angry := s == 1 or s == 2 or s == 3
	var hz := Art.hazard(style)
	for ex: float in [-110.0, 110.0]:
		var ep := Vector2(W * 0.5 + ex, y + 46.0)
		m.circle(ep, 30.0, goo_color().lightened(0.25), 18)
		Art.eye(m, ep, 24.0, _look, 0.5 if angry else 0.05, Color(0.9, 0.05, 0.1) if angry else hz.darkened(0.6))


func tick(dt: float) -> void:
	super.tick(dt)
	if _smash_t >= 0.0 and not smashed:
		_smash_t += dt
		_update_debris(dt)
		vis.modulate.a = 1.0
		vis.visible = true
		if _smash_t > DEBRIS_TIME:
			_smash_t = -1.0


func _on_register(cw: CollisionWorld) -> void:
	if cur_h < 10.0:
		return
	var top := -cur_h + 22.0
	var r := Rect2(-60.0, top, W + 120.0, DEPTH)
	cw.add_hazard(Geo.poly(get_global_transform() * PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])), self)
