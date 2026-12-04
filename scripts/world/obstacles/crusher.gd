extends "res://scripts/world/obstacles/obstacle_base.gd"
## Two toothed jaws that slam toward each other from the sides, then retract.
## params: cx, gap_closed (distance between tooth tips when shut), gap_open, th (jaw height), period, phase (0..1).
## Cycle: open -> WARN (flash + guide lines, 0.6 s) -> slam (0.22 s) -> hold (0.35 s) -> retract (0.45 s).

const WARN := 0.6
const CLOSE := 0.22
const HOLD := 0.35
const OPEN := 0.45
const SH := 22.0
const PIECE := 640.0

var cx := 360.0
var gap_closed := 200.0
var gap_open := 520.0
var th := 110.0
var period := 2.8
var phase := 0.0
var skin_l: Dictionary = {}
var skin_r: Dictionary = {}


func _build() -> void:
	display_name = "Crusher"
	hazard_kind = true
	cx = params.get("cx", W * 0.5)
	gap_closed = params.get("gap_closed", 200.0)
	gap_open = params.get("gap_open", 520.0)
	th = params.get("th", 110.0)
	period = maxf(params.get("period", 2.8), WARN + CLOSE + HOLD + OPEN + 0.3)
	phase = params.get("phase", 0.0)
	height = th + 60.0
	var rad := minf(18.0, th * 0.25)
	skin_l = Art.build_solid(Art.rrect(Rect2(-PIECE, -th * 0.5, PIECE, th), rad), style, rseed)
	skin_r = Art.build_solid(Art.rrect(Rect2(0, -th * 0.5, PIECE, th), rad), style, rseed + 1)


## Returns [gap, state] where state: 0 open, 1 warn, 2 closing, 3 closed, 4 opening.
func state_at(time: float) -> Array:
	var u := fposmod(time + phase * period, period)
	var open_hold := period - (WARN + CLOSE + HOLD + OPEN)
	if u < open_hold:
		return [gap_open, 0, u / open_hold]
	u -= open_hold
	if u < WARN:
		return [gap_open, 1, u / WARN]
	u -= WARN
	if u < CLOSE:
		var f := u / CLOSE
		return [lerpf(gap_open, gap_closed, f * f), 2, f]
	u -= CLOSE
	if u < HOLD:
		return [gap_closed, 3, u / HOLD]
	u -= HOLD
	var f2 := u / OPEN
	return [lerpf(gap_closed, gap_open, smoothstep(0.0, 1.0, f2)), 4, f2]


func faces(time: float) -> Vector2:
	var gap: float = state_at(time)[0]
	return Vector2(cx - gap * 0.5 - SH, cx + gap * 0.5 + SH)


func _draw() -> void:
	var st := state_at(t)
	var state: int = st[1]
	var f := faces(t)
	var shake := 0.0
	if state == 1:
		shake = sin(t * 70.0) * 1.6 * float(st[2])
	var xl := f.x + shake
	var xr := f.y - shake
	# guide lines where the teeth will meet
	if state == 1 or state == 2:
		var k := 0.75 + 0.25 * sin(t * 24.0)
		for x in [cx - gap_closed * 0.5, cx + gap_closed * 0.5]:
			Art.warn_dash(self, Vector2(x, -th * 0.5 - 8), Vector2(x, th * 0.5 + 8), style, t, k, 3.5)
	# teeth
	Art.spikes(self, Vector2(xl, -th * 0.5 + 8), Vector2(xl, th * 0.5 - 8), Vector2.RIGHT, SH, style, t)
	Art.spikes(self, Vector2(xr, th * 0.5 - 8), Vector2(xr, -th * 0.5 + 8), Vector2.LEFT, SH, style, t)
	Art.draw_skin(self, skin_l, "body", t, Vector2(xl, 0))
	Art.draw_skin(self, skin_r, "body", t, Vector2(xr, 0))
	# hazard chevrons painted on the jaws (point toward the centre)
	var hz := Art.hazard(style)
	for side: float in [-1.0, 1.0]:
		var face_x := xl if side < 0.0 else xr
		for i in 2:
			var c := Vector2(face_x + side * (30.0 + i * 20.0), 0)
			Art.chevron(self, c, Vector2(-side, 0), th * 0.32, Art.a(hz, 0.75), 6.0)
	if state == 1:
		var k2 := 0.5 + 0.5 * sin(t * 30.0)
		var wc2 := Art.a(Art.warning(style), 0.55 * k2)
		var rad := minf(18.0, th * 0.25)
		draw_colored_polygon(Art.rrect(Rect2(xl - PIECE, -th * 0.5, PIECE, th), rad), wc2)
		draw_colored_polygon(Art.rrect(Rect2(xr, -th * 0.5, PIECE, th), rad), wc2)
		Art.warn_icon(self, Vector2(cx, -th * 0.5 - 34.0), 20.0, style, 0.6 + 0.4 * k2)


func _draw_glow_back() -> void:
	var f := faces(t)
	var st := state_at(t)
	var boost := 1.0 if int(st[1]) in [1, 2, 3] else 0.55
	var gc := Art.hglow(style)
	for x in [f.x + SH * 0.5, f.y - SH * 0.5]:
		Art.glow_segment(glow_back, Vector2(x, -th * 0.5 + 10), Vector2(x, th * 0.5 - 10), SH * 2.2, Art.a(gc, 0.5 * boost), Art.a(gc, 0.0))
	Art.draw_skin(glow_back, skin_l, "glow_back", t, Vector2(f.x, 0))
	Art.draw_skin(glow_back, skin_r, "glow_back", t, Vector2(f.y, 0))


func _draw_glow_front() -> void:
	var f := faces(t)
	Art.draw_skin(glow_front, skin_l, "glow_front", t, Vector2(f.x, 0))
	Art.draw_skin(glow_front, skin_r, "glow_front", t, Vector2(f.y, 0))


func _on_register(cw: CollisionWorld) -> void:
	var f := faces(t)
	var f2 := faces(t + 1.0 / 60.0)
	var vl := (f2.x - f.x) * 60.0
	var vr := (f2.y - f.y) * 60.0
	var rad := minf(18.0, th * 0.25) * 0.6
	add_box_solid(cw, Rect2(-90.0, -th * 0.5, f.x + 90.0, th), rad, Vector2(vl, 0))
	add_box_solid(cw, Rect2(f.y, -th * 0.5, W + 90.0 - f.y, th), rad, Vector2(vr, 0))
	var d := SH * 0.75
	cw.add_hazard(poly_shape(PackedVector2Array([Vector2(f.x, -th * 0.5 + 8), Vector2(f.x + d, -th * 0.5 + 8), Vector2(f.x + d, th * 0.5 - 8), Vector2(f.x, th * 0.5 - 8)])), self)
	cw.add_hazard(poly_shape(PackedVector2Array([Vector2(f.y - d, -th * 0.5 + 8), Vector2(f.y, -th * 0.5 + 8), Vector2(f.y, th * 0.5 - 8), Vector2(f.y - d, th * 0.5 - 8)])), self)
