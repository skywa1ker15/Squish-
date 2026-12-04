extends "res://scripts/world/obstacles/obstacle_base.gd"
## Telegraphed laser beam between two emitters. Dotted warning line for WARN seconds, then the beam.
## params: a, b (local endpoints; emitters sit there), period, on (beam duration), phase (seconds offset),
##         [emit_b] (bool, emitter pod at b too; default true), hw (beam half width).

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
var pod_skin: Dictionary = {}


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
	pod_skin = Art.build_solid(Art.rrect(Rect2(-POD.x * 0.5, -POD.y * 0.5, POD.x, POD.y), 9.0), style, rseed, {"deco": false, "bevel": 4.0})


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


func _draw() -> void:
	var st := state_at(t)
	var s: int = st[0]
	var f: float = st[1]
	var ends := _beam_ends()
	if s == 1:
		Art.beam_warning(self, ends[0], ends[1], style, t, f)
	elif s == 2:
		var k := clampf(f * 10.0, 0.0, 1.0) * clampf((1.0 - f) * 12.0, 0.0, 1.0)
		Art.beam(self, ends[0], ends[1], hw, style, t, maxf(k, 0.15))
	_draw_pod(pa, dir, s, f)
	if emit_b:
		_draw_pod(pb, -dir, s, f)


func _draw_pod(p: Vector2, d: Vector2, s: int, f: float) -> void:
	var rot := d.angle() - PI * 0.5
	Art.draw_skin(self, pod_skin, "body", t, p, rot)
	var lens_c := p + d * POD.y * 0.42
	var hz := Art.hazard(style)
	var lc := Art.solid_dark(style).darkened(0.4)
	if s == 1:
		lc = Art.warning(style).lerp(hz, f)
		if fposmod(t * lerpf(6.0, 14.0, f), 1.0) < 0.5:
			lc = lc.lightened(0.4)
	elif s == 2:
		lc = hz.lightened(0.5)
	draw_circle(lens_c, 8.5, Color(0.1, 0.08, 0.12, 0.9))
	draw_circle(lens_c, 6.0, lc)
	draw_circle(lens_c + Vector2(-2, -2), 2.0, Color(1, 1, 1, 0.8))


func _draw_glow_back() -> void:
	var st := state_at(t)
	var s: int = st[0]
	var f: float = st[1]
	var ends := _beam_ends()
	if s == 2:
		Art.beam_glow(glow_back, ends[0], ends[1], hw, style, t, 1.0)
	elif s == 1:
		var wc := Art.warning(style)
		Art.fan(glow_back, pa + dir * POD.y * 0.42, 26.0, Art.a(wc, 0.6 * f), Art.a(wc, 0.0), 18)
		if emit_b:
			Art.fan(glow_back, pb - dir * POD.y * 0.42, 26.0, Art.a(wc, 0.6 * f), Art.a(wc, 0.0), 18)
	Art.draw_skin(glow_back, pod_skin, "glow_back", t, pa, dir.angle() - PI * 0.5)


func _draw_glow_front() -> void:
	var st := state_at(t)
	if int(st[0]) == 2:
		var ends := _beam_ends()
		var hz := Art.hglow(style)
		Art.fan(glow_front, pa + dir * POD.y * 0.42, 22.0, Art.a(Color.WHITE, 0.8), Art.a(hz, 0.0), 18)
		if emit_b:
			Art.fan(glow_front, pb - dir * POD.y * 0.42, 22.0, Art.a(Color.WHITE, 0.8), Art.a(hz, 0.0), 18)
		Art.glow_segment(glow_front, ends[0], ends[1], hw * 1.6, Art.a(hz, 0.35), Art.a(hz, 0.0))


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
