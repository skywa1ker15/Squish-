extends "res://scripts/world/obstacles/obstacle_base.gd"
## Wall whose gap alternates between wide and narrow. Telegraph: dashed ghost edges + arrows show the NEXT
## size ~0.8 s before it changes. params: gx, w_min, w_max, th, period (full cycle), phase (0..1).

const TRANS := 0.4
const PREVIEW := 0.8
const PIECE := 700.0

var gx := 360.0
var w_min := 180.0
var w_max := 380.0
var th := 62.0
var period := 3.0
var phase := 0.0
var wall_l: Node2D
var wall_r: Node2D


func _build() -> void:
	display_name = "Pulse Gate"
	hazard_kind = false
	gx = params.get("gx", W * 0.5)
	w_min = params.get("w_min", 180.0)
	w_max = params.get("w_max", 380.0)
	th = params.get("th", 62.0)
	period = maxf(params.get("period", 3.0), 2.0 * (TRANS + 0.5))
	phase = params.get("phase", 0.0)
	height = th + 70.0
	pivot = Vector2(gx, 0)
	squish_axes = Vector2(0, 1)
	breathe = 0.015
	lean_amt = 0.0
	if wall_l == null:
		wall_l = make_part()
		wall_r = make_part()
	var rad := minf(th * 0.5, 22.0)
	var skin_l := Art.build_solid(Art.rrect(Rect2(-PIECE, -th * 0.5, PIECE, th), rad), style, rseed)
	var skin_r := Art.build_solid(Art.rrect(Rect2(0, -th * 0.5, PIECE, th), rad), style, rseed + 1)
	(wall_l as Part).mesh = _wall_mesh(skin_l, -1.0)
	(wall_r as Part).mesh = _wall_mesh(skin_r, 1.0)
	wall_l.queue_redraw()
	wall_r.queue_redraw()
	set_mesh(null)
	_animate(0.0)


func _wall_mesh(skin: Dictionary, side: float) -> RefCounted:
	var m := Art.buf()
	Art.add_skin(m, skin)
	var acc := Art.accent(style)
	var x := side * 12.0
	if Tuning.quality >= 1:
		m.set_fx(6.0, 0.0, Art.gflags(style))
		m.glow_seg(Vector2(x, -th * 0.5 + 16), Vector2(x, th * 0.5 - 16), 10.0, Art.a(acc, 0.45), Art.a(acc, 0.0))
		m.reset_fx()
	m.set_fx(6.0, 0.0, 0)
	m.seg(Vector2(x, -th * 0.5 + 14), Vector2(x, th * 0.5 - 14), Art.a(acc.lightened(0.3), 0.95), 4.0)
	m.reset_fx()
	return m


## [width, next_width, time_until_change]
func info_at(time: float) -> Array:
	var half := period * 0.5
	var u := fposmod(time + phase * period, period)
	if u < half - TRANS:
		return [w_max, w_min, half - TRANS - u]
	if u < half:
		var f := (u - (half - TRANS)) / TRANS
		return [lerpf(w_max, w_min, smoothstep(0.0, 1.0, f)), w_min, 0.0]
	if u < period - TRANS:
		return [w_min, w_max, period - TRANS - u]
	var f2 := (u - (period - TRANS)) / TRANS
	return [lerpf(w_min, w_max, smoothstep(0.0, 1.0, f2)), w_max, 0.0]


func width_at(time: float) -> float:
	return info_at(time)[0]


func _animate(_dt: float) -> void:
	var inf := info_at(t)
	var w: float = inf[0]
	wall_l.position = Vector2(gx - w * 0.5, 0)
	wall_r.position = Vector2(gx + w * 0.5, 0)
	dyn = float(inf[2]) < PREVIEW and absf(float(inf[1]) - w) > 4.0


func _paint_dyn(m: RefCounted) -> void:
	var inf := info_at(t)
	var w: float = inf[0]
	var nxt: float = inf[1]
	var until: float = inf[2]
	if until >= PREVIEW or absf(nxt - w) <= 4.0:
		return
	var k := 1.0 - until / PREVIEW
	var blink := 0.7 + 0.3 * sin(t * 20.0)
	var strength := (0.55 + 0.45 * k) * blink
	var wc := Art.a(Art.warning(style), strength)
	var ink := Color(0.16, 0.06, 0.1, 0.5 * strength)
	for x in [gx - nxt * 0.5, gx + nxt * 0.5]:
		Art.warn_dash(m, Vector2(x, -th * 0.5 - 6), Vector2(x, th * 0.5 + 6), style, t, strength, 3.5)
	var shrinking := nxt < w
	for side: float in [-1.0, 1.0]:
		var edge := gx + side * w * 0.5
		var dir := Vector2(-side if shrinking else side, 0)
		for yy in [-th * 0.5 - 18.0, th * 0.5 + 18.0]:
			var c := Vector2(edge + dir.x * 16.0, yy)
			m.chevron(c, dir, 13.0, ink, 7.5)
			m.chevron(c, dir, 13.0, wc, 4.0)


func _on_register(cw: CollisionWorld) -> void:
	var w := width_at(t)
	var w2 := width_at(t + 1.0 / 60.0)
	var dv := (w2 - w) * 60.0 * 0.5
	var ch := minf(th * 0.5, 22.0) * 0.6
	var xl := gx - w * 0.5
	var xr := gx + w * 0.5
	add_box_solid(cw, Rect2(-90.0, -th * 0.5, xl + 90.0, th), ch, Vector2(-dv, 0))
	add_box_solid(cw, Rect2(xr, -th * 0.5, W + 90.0 - xr, th), ch, Vector2(dv, 0))
