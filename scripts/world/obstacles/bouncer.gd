extends "res://scripts/world/obstacles/obstacle_base.gd"
## Springy kick pad mounted on a side wall; launches the blob inward and upward. Safe.
## params: side ("left"|"right"), len (pad length), tilt (deg above horizontal of the launch direction),
##         reach (how far the pad face sits from the wall), power (impulse px/s).
## Call bounced() when a blob hits it (optional, plays the squash animation).

var side := "left"
var len_ := 130.0
var tilt := 35.0
var reach := 72.0
var power := 1150.0
var nrm := Vector2.RIGHT
var along := Vector2.DOWN
var pc := Vector2.ZERO
var wedge := PackedVector2Array()
var skin: Dictionary = {}
var _bounce_t := 10.0
var _touching := false


func _build() -> void:
	display_name = "Bounce Pad"
	hazard_kind = false
	side = params.get("side", "left")
	len_ = params.get("len", 130.0)
	tilt = params.get("tilt", 35.0)
	reach = params.get("reach", 72.0)
	power = params.get("power", 1500.0)
	var th := deg_to_rad(tilt)
	var sx := 1.0 if side == "left" else -1.0
	nrm = Vector2(cos(th) * sx, -sin(th))
	along = Vector2(sin(th) * sx, cos(th))
	var x_face := reach if side == "left" else W - reach
	pc = Vector2(x_face, 0)
	var e0 := pc - along * len_ * 0.5
	var e1 := pc + along * len_ * 0.5
	var wall_x := -90.0 if side == "left" else W + 90.0
	wedge = PackedVector2Array([Vector2(wall_x, e0.y - 10.0), e0 - nrm * 14.0, e1 - nrm * 14.0, Vector2(wall_x, e1.y + 10.0)])
	if Geometry2D.is_polygon_clockwise(wedge):
		wedge.reverse()
	height = len_ + 80.0
	skin = Art.build_solid(Art.fillet(wedge, 10.0, 3), style, rseed)
	_bounce_t = 10.0
	_touching = false


func bounced() -> void:
	_bounce_t = 0.0


func observe_blobs(blobs: Array) -> void:
	var a0 := g(pc - along * len_ * 0.45 + nrm * 8.0)
	var a1 := g(pc + along * len_ * 0.45 + nrm * 8.0)
	var touch := false
	for b in blobs:
		if b == null or not is_instance_valid(b) or b.dead:
			continue
		var c: Vector2 = b.center
		var q := Geometry2D.get_closest_point_to_segment(c, a0, a1)
		if q.distance_to(c) < float(b.radius) * 0.9 + 14.0:
			touch = true
			break
	if touch and not _touching:
		bounced()
	_touching = touch


func _on_tick(dt: float) -> void:
	_bounce_t += dt


func _pad_offset() -> float:
	if _bounce_t < 0.08:
		return -lerpf(0.0, 9.0, _bounce_t / 0.08)
	var u := _bounce_t - 0.08
	return -9.0 * exp(-u * 9.0) * cos(u * 30.0) + 3.0 * sin(t * 4.0) * 0.4


func _draw() -> void:
	Art.draw_skin(self, skin, "body", t)
	var off := 14.0 + _pad_offset()
	var acc := Art.accent(style)
	var e0 := pc - along * len_ * 0.42
	var e1 := pc + along * len_ * 0.42
	# springs
	var coil := Art.solid_dark(style).darkened(0.25)
	for f in [0.22, 0.78]:
		var base := (pc - along * len_ * 0.5).lerp(pc + along * len_ * 0.5, f) - nrm * 14.0
		var top := base + nrm * (off + 6.0)
		var zz := PackedVector2Array()
		for i in 7:
			var q := base.lerp(top, float(i) / 6.0)
			zz.append(q + along * (7.0 if i % 2 == 1 else -7.0) * (0.0 if i == 0 or i == 6 else 1.0))
		draw_polyline(zz, coil, 3.5, true)
		draw_polyline(zz, coil.lightened(0.4), 1.4, true)
	# pad
	var p0 := e0 + nrm * off
	var p1 := e1 + nrm * off
	var pad := Art.pill(p0, p1, 9.0, 6)
	draw_colored_polygon(Art.shifted(pad, Vector2(0, 4)), Color(0, 0, 0, 0.2))
	draw_polygon(pad, Art.lgrad(pad, acc.lightened(0.45), acc.darkened(0.2)))
	draw_line(p0.lerp(p1, 0.1) + nrm * 3.5, p0.lerp(p1, 0.7) + nrm * 3.5, Color(1, 1, 1, 0.75), 3.0, true)
	Art.outline(self, pad, acc.darkened(0.45), 2.0)
	# launch chevrons
	for i in 3:
		var ph := fposmod(t * 1.6 + float(i) / 3.0, 1.0)
		var c := pc + nrm * (off + 26.0 + ph * 60.0)
		var al := sin(ph * PI)
		Art.chevron(self, c, nrm, 18.0, Art.a(Color.WHITE, 0.85 * al), 5.0)
		Art.chevron(self, c, nrm, 18.0, Art.a(acc, 0.6 * al), 2.0)


func _draw_glow_back() -> void:
	Art.draw_skin(glow_back, skin, "glow_back", t)
	var acc := Art.accent(style)
	var off := 14.0 + _pad_offset()
	Art.glow_segment(glow_back, pc - along * len_ * 0.4 + nrm * off, pc + along * len_ * 0.4 + nrm * off, 26.0, Art.a(acc, 0.45), Art.a(acc, 0.0))


func _draw_glow_front() -> void:
	Art.draw_skin(glow_front, skin, "glow_front", t)


func _on_register(cw: CollisionWorld) -> void:
	cw.add_solid(poly_shape(wedge), self, solid_bounce, vel())
	var e0 := pc - along * len_ * 0.45 + nrm * 8.0
	var e1 := pc + along * len_ * 0.45 + nrm * 8.0
	cw.add_bouncer(Geo.capsule(g(e0), g(e1), 14.0), nrm * power, self)
