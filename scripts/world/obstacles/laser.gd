extends "res://scripts/world/obstacles/obstacle_base.gd"
## Telegraphed laser beam between two emitters. Dotted warning line for WARN seconds, then the beam.
## params: a, b (local endpoints; emitters sit there), period, on (beam duration), phase (seconds offset),
##         [emit_b] (bool, emitter pod at b too; default true), hw (beam half width).
## Art: pods = static mesh; beam/telegraph = fxp (behind the pods, painted only while warning/firing);
## lenses = small front part repainted only while active.

const WARN := 0.9
const POD := Vector2(34.0, 26.0)

var pa := Vector2(360, 200)
var pb := Vector2(360, -200)
var period := 3.0
var on_time := 1.1
var phase := 0.0
var emit_b := true
var hw := 8.0
var dir := Vector2.UP
var lens_part: Node2D
var _lens_dirty := true


func _build() -> void:
	display_name = "Laser Beam"
	hazard_kind = true
	pa = params.get("a", Vector2(W * 0.5, 200))
	pb = params.get("b", Vector2(W * 0.5, -200))
	on_time = params.get("on", 1.1)
	period = maxf(params.get("period", 3.0), on_time + WARN + 0.5)
	phase = params.get("phase", 0.0)
	emit_b = params.get("emit_b", true)
	hw = params.get("hw", 8.0)
	dir = (pb - pa).normalized()
	height = absf(pa.y - pb.y) + 80.0
	pivot = (pa + pb) * 0.5
	squish_axes = Vector2(0, 0)
	breathe = 0.0
	lean_amt = 0.0
	move_child(fxp, 0)
	if lens_part == null:
		lens_part = make_part()
		(lens_part as Part).painter = _paint_lens
	var pod_skin := Art.build_solid(Art.rrect(Rect2(-POD.x * 0.5, -POD.y * 0.5, POD.x, POD.y), 9.0), style, rseed, {"deco": false, "bevel": 4.0})
	var m := Art.buf()
	for e in ([pa, pb] if emit_b else [pa]):
		var ev: Vector2 = e
		var d := dir if ev == pa else -dir
		Art.add_skin(m, pod_skin, ev, d.angle() - PI * 0.5)
		var lens_c := ev + d * POD.y * 0.42
		m.circle(lens_c, 8.5, Color(0.1, 0.08, 0.12, 0.9), 14)
		m.circle(lens_c, 6.0, Art.solid_dark(style).darkened(0.4), 12)
		m.circle(lens_c + Vector2(-2, -2), 2.0, Color(1, 1, 1, 0.8), 6)
	set_mesh(m)
	_lens_dirty = true
	lens_part.queue_redraw()


## [state, f]: state 0 idle, 1 warning, 2 firing; f = progress 0..1 within the state.
func state_at(time: float) -> Array:
	var u := fposmod(time + phase, period)
	var idle := period - on_time - WARN
	if u < idle:
		return [0, u / idle]
	if u < idle + WARN:
		return [1, (u - idle) / WARN]
	return [2, (u - idle - WARN) / on_time]


func is_firing(time: float) -> bool:
	return int(state_at(time)[0]) == 2


func _beam_ends() -> Array:
	var inset := POD.y * 0.5
	return [pa + dir * inset, pb - dir * (inset if emit_b else 0.0)]


func _animate(_dt: float) -> void:
	var s: int = state_at(t)[0]
	var was := dyn
	dyn = s != 0
	if dyn or was:
		lens_part.queue_redraw()


func _paint_dyn(m: RefCounted) -> void:
	var st := state_at(t)
	var s: int = st[0]
	var f: float = st[1]
	var ends := _beam_ends()
	if s == 1:
		if Tuning.quality >= 1:
			var wc := Art.warning(style)
			m.set_fx(0.0, 0.0, Art.gflags(style))
			m.fan(pa + dir * POD.y * 0.42, 26.0, Art.a(wc, 0.6 * f), Art.a(wc, 0.0), 14)
			if emit_b:
				m.fan(pb - dir * POD.y * 0.42, 26.0, Art.a(wc, 0.6 * f), Art.a(wc, 0.0), 14)
			m.reset_fx()
		Art.beam_warning(m, ends[0], ends[1], style, t, f)
	elif s == 2:
		var k := clampf(f * 10.0, 0.0, 1.0) * clampf((1.0 - f) * 12.0, 0.0, 1.0)
		if Tuning.quality >= 1:
			Art.beam_glow(m, ends[0], ends[1], hw, style, 1.0)
		Art.beam(m, ends[0], ends[1], hw, style, t, maxf(k, 0.15))


func _paint_lens(ci: CanvasItem) -> void:
	if smashed:
		return
	var st := state_at(t)
	var s: int = st[0]
	if s == 0:
		return
	var f: float = st[1]
	var m: RefCounted = _dyn_lens()
	m.clear()
	var hz := Art.hazard(style)
	var lc := Art.warning(style).lerp(hz, f)
	if s == 1 and fposmod(t * lerpf(6.0, 14.0, f), 1.0) < 0.5:
		lc = lc.lightened(0.4)
	elif s == 2:
		lc = hz.lightened(0.5)
	for e in ([pa, pb] if emit_b else [pa]):
		var ev: Vector2 = e
		var d := dir if ev == pa else -dir
		var lens_c := ev + d * POD.y * 0.42
		m.circle(lens_c, 6.0, lc, 12)
		m.circle(lens_c + Vector2(-2, -2), 2.0, Color(1, 1, 1, 0.8), 6)
		if s == 2 and Tuning.quality >= 1:
			m.set_fx(0.0, 0.0, Art.gflags(style))
			m.fan(lens_c, 22.0, Art.a(Color.WHITE, 0.8), Art.a(Art.hglow(style), 0.0), 14)
			m.reset_fx()
	m.draw(ci)


var _lens_buf: RefCounted = null


func _dyn_lens() -> RefCounted:
	if _lens_buf == null:
		_lens_buf = MK.new()
	return _lens_buf


func _debris_points() -> PackedVector2Array:
	var pts := PackedVector2Array([pa, pa + dir * 10.0])
	if emit_b:
		pts.append(pb)
		pts.append(pb - dir * 10.0)
	return pts


func _on_register(cw: CollisionWorld) -> void:
	for e in ([pa, pb] if emit_b else [pa]):
		var ev: Vector2 = e
		var rot := (dir if ev == pa else -dir).angle() - PI * 0.5
		var pts := PackedVector2Array([Vector2(-POD.x, -POD.y), Vector2(POD.x, -POD.y), Vector2(POD.x, POD.y), Vector2(-POD.x, POD.y)])
		for i in 4:
			pts[i] = ev + (pts[i] * 0.5).rotated(rot)
		cw.add_solid(poly_shape(pts), self, solid_bounce, vel())
	if is_firing(t):
		var ends := _beam_ends()
		cw.add_hazard(Geo.capsule(g(ends[0]), g(ends[1]), hw), self)
