extends "res://scripts/world/obstacles/obstacle_base.gd"
## Wall fan blowing a horizontal wind stream across the lane (pushes the blob sideways; never hurts).
## params: side ("left"|"right", where the fan sits), span (stream height), strength (px/s^2 at the fan),
##         reach (stream length, px).
## Art: housing = vis mesh; rotor = rotating part; air streams = static streaks whose staggered GPU pulses
## travel downwind (no per-frame CPU drawing).

const HOUSING := 64.0

var side := "left"
var span := 220.0
var strength := 900.0
var reach := 620.0
var sx := 1.0
var rotor: Node2D
var streams: Node2D
var _rect_screen := Rect2()
var _face_x := 0.0


func _build() -> void:
	display_name = "Wind Fan"
	hazard_kind = false
	side = params.get("side", "left")
	span = params.get("span", 220.0)
	strength = params.get("strength", 900.0)
	reach = params.get("reach", 620.0)
	sx = 1.0 if side == "left" else -1.0
	var wall := 0.0 if side == "left" else W
	_face_x = wall + sx * HOUSING
	height = span + 40.0
	pivot = Vector2(wall + sx * HOUSING * 0.5, 0)
	squish_axes = Vector2(0.5, 1)
	breathe = 0.012
	lean_amt = 0.0
	var hr := Rect2(-90.0, -span * 0.36, 90.0 + HOUSING, span * 0.72) if side == "left" else Rect2(W - HOUSING, -span * 0.36, HOUSING + 90.0, span * 0.72)
	var skin := Art.build_solid(Art.rrect(hr, 18.0), style, rseed)
	var m := Art.buf()
	Art.add_skin(m, skin)
	# grille
	var gd := Art.solid_dark(style).darkened(0.3)
	m.circle(Vector2(_face_x - sx * 6.0, 0), span * 0.3, Art.a(gd, 0.9), 22)
	for i in 4:
		var y := lerpf(-span * 0.24, span * 0.24, float(i) / 3.0)
		m.seg(Vector2(_face_x - sx * 2.0, y), Vector2(_face_x - sx * 12.0, y), Art.a(Art.solid_light(style), 0.6), 2.0)
	set_mesh(m)
	if streams == null:
		streams = make_part(true)
		rotor = make_part()
	(rotor as Part).mesh = Art.cached(["fan_rotor", Art.sid(style), Art.solid(style), span], _build_rotor)
	rotor.position = Vector2(_face_x - sx * 26.0, 0)
	(streams as Part).mesh = Art.cached(["fan_streams", Art.sid(style), Art.accent(style), span, reach, sx, Tuning.quality], _build_streams)
	rotor.queue_redraw()
	streams.queue_redraw()
	_animate(0.0)


func _build_rotor(m: RefCounted) -> void:
	var c := Art.solid_light(style)
	var rr := span * 0.27
	for i in 3:
		var aa := TAU * float(i) / 3.0
		var d := Vector2.from_angle(aa)
		var o := d.orthogonal()
		var blade := PackedVector2Array([d * 6.0 + o * 5.0, d * rr + o * 12.0, d * rr * 1.02 - o * 2.0, d * 6.0 - o * 5.0])
		m.convex(blade, c)
		m.line(blade, Art.solid_dark(style), 1.5, true)
	m.circle(Vector2.ZERO, 7.0, Art.solid_dark(style), 10)


func _build_streams(m: RefCounted) -> void:
	var acc := Art.accent(style).lerp(Color.WHITE, 0.55)
	var rows := 6
	var per := int(reach / 70.0)
	for rI in rows:
		var y := lerpf(-span * 0.42, span * 0.42, (float(rI) + 0.5) / float(rows)) + (6.0 if rI % 2 == 0 else -6.0)
		for k in per:
			var f := float(k) / float(per)
			var x0 := _face_x + sx * (20.0 + f * reach)
			var L := lerpf(34.0, 18.0, f)
			var al := lerpf(0.75, 0.15, f)
			m.set_fx(5.0, -float(k) * 0.9 - float(rI) * 1.7, 0)
			var wav := sin(f * 9.0 + float(rI)) * 5.0
			m.line(PackedVector2Array([Vector2(x0, y + wav), Vector2(x0 + sx * L * 0.5, y + wav - 3.0), Vector2(x0 + sx * L, y + wav)]), Art.a(acc, al), 3.0)
			m.reset_fx()
	if Tuning.quality >= 1:
		m.set_fx(2.0, 0.0, Art.gflags(style))
		m.glow_seg(Vector2(_face_x + sx * 30.0, 0), Vector2(_face_x + sx * reach * 0.6, 0), span * 0.45, Art.a(acc, 0.12), Art.a(acc, 0.0), 4)
		m.reset_fx()


func _animate(_dt: float) -> void:
	rotor.rotation = t * 14.0


func field_force(p: Vector2) -> Vector2:
	if not _rect_screen.has_point(p):
		return Vector2.ZERO
	var dx := absf(p.x - _face_x_screen())
	var fy := clampf(1.0 - absf(p.y - _rect_screen.get_center().y) / (_rect_screen.size.y * 0.5), 0.0, 1.0)
	var fx := clampf(1.0 - dx / reach, 0.0, 1.0)
	return Vector2(sx * strength * strength_mult * (0.35 + 0.65 * fx) * (fy * fy * (3.0 - 2.0 * fy)), 0.0)


func _face_x_screen() -> float:
	return to_global(Vector2(_face_x, 0)).x


func _on_register(cw: CollisionWorld) -> void:
	var hr := Rect2(-90.0, -span * 0.36, 90.0 + HOUSING, span * 0.72) if side == "left" else Rect2(W - HOUSING, -span * 0.36, HOUSING + 90.0, span * 0.72)
	add_box_solid(cw, hr, 18.0 * 0.6)
	var a := g(Vector2(_face_x, -span * 0.5))
	var b := g(Vector2(_face_x + sx * reach, span * 0.5))
	_rect_screen = Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs())
	cw.add_field(self)
