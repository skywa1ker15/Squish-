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
var skin_l: Dictionary = {}
var skin_r: Dictionary = {}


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
	var rad := minf(th * 0.5, 22.0)
	skin_l = Art.build_solid(Art.rrect(Rect2(-PIECE, -th * 0.5, PIECE, th), rad), style, rseed)
	skin_r = Art.build_solid(Art.rrect(Rect2(0, -th * 0.5, PIECE, th), rad), style, rseed + 1)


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


func _draw() -> void:
	var inf := info_at(t)
	var w: float = inf[0]
	var nxt: float = inf[1]
	var until: float = inf[2]
	var xl := gx - w * 0.5
	var xr := gx + w * 0.5
	# next-size ghost (behind the walls when shrinking, in the open gap when growing)
	if until < PREVIEW and absf(nxt - w) > 4.0:
		var k := 1.0 - until / PREVIEW
		var blink := 0.7 + 0.3 * sin(t * 20.0)
		var strength := (0.55 + 0.45 * k) * blink
		var wc := Art.a(Art.warning(style), strength)
		var ink := Color(0.16, 0.06, 0.1, 0.5 * strength)
		for x in [gx - nxt * 0.5, gx + nxt * 0.5]:
			Art.warn_dash(self, Vector2(x, -th * 0.5 - 6), Vector2(x, th * 0.5 + 6), style, t, strength, 3.5)
		var shrinking := nxt < w
		for side: float in [-1.0, 1.0]:
			var edge := gx + side * w * 0.5
			var dir := Vector2(-side if shrinking else side, 0)
			for yy in [-th * 0.5 - 18.0, th * 0.5 + 18.0]:
				var c := Vector2(edge + dir.x * 16.0, yy)
				Art.chevron(self, c, dir, 13.0, ink, 7.5)
				Art.chevron(self, c, dir, 13.0, wc, 4.0)
	Art.draw_skin(self, skin_l, "body", t, Vector2(xl, 0))
	Art.draw_skin(self, skin_r, "body", t, Vector2(xr, 0))
	# pulsing energy core on each face
	var acc := Art.accent(style)
	var pk := Art.pulse(t, 6.0)
	for x in [xl - 12.0, xr + 12.0]:
		draw_line(Vector2(x, -th * 0.5 + 14), Vector2(x, th * 0.5 - 14), Art.a(acc.lightened(0.3), 0.55 + 0.4 * pk), 4.0, true)


func _draw_glow_back() -> void:
	var w := width_at(t)
	Art.draw_skin(glow_back, skin_l, "glow_back", t, Vector2(gx - w * 0.5, 0))
	Art.draw_skin(glow_back, skin_r, "glow_back", t, Vector2(gx + w * 0.5, 0))


func _draw_glow_front() -> void:
	var w := width_at(t)
	Art.draw_skin(glow_front, skin_l, "glow_front", t, Vector2(gx - w * 0.5, 0))
	Art.draw_skin(glow_front, skin_r, "glow_front", t, Vector2(gx + w * 0.5, 0))
	var acc := Art.accent(style)
	for x in [gx - w * 0.5 - 12.0, gx + w * 0.5 + 12.0]:
		Art.glow_segment(glow_front, Vector2(x, -th * 0.5 + 16), Vector2(x, th * 0.5 - 16), 10.0, Art.a(acc, 0.35), Art.a(acc, 0.0))


func _on_register(cw: CollisionWorld) -> void:
	var w := width_at(t)
	var w2 := width_at(t + 1.0 / 60.0)
	var dv := (w2 - w) * 60.0 * 0.5
	var ch := minf(th * 0.5, 22.0) * 0.6
	var xl := gx - w * 0.5
	var xr := gx + w * 0.5
	add_box_solid(cw, Rect2(-90.0, -th * 0.5, xl + 90.0, th), ch, Vector2(-dv, 0))
	add_box_solid(cw, Rect2(xr, -th * 0.5, W + 90.0 - xr, th), ch, Vector2(dv, 0))
