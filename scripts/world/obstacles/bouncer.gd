extends "res://scripts/world/obstacles/obstacle_base.gd"
## Springy kick pad mounted on a side wall; launches the blob inward and upward. Safe.
## params: side ("left"|"right"), len (pad length), tilt (deg above horizontal of the launch direction),
##         reach (how far the pad face sits from the wall), power (impulse px/s).
## Call bounced() when a blob hits it (optional, plays the squash animation).
## Art: wedge = static mesh; springs = part scaled along the launch normal; pad (+chevrons) = part slid along it.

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
var springs: Node2D
var pad: Node2D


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
	pivot = pc
	squish_axes = Vector2(1, 1)
	breathe = 0.01
	_bounce_t = 10.0
	_touching = false
	skin = Art.build_solid(Art.fillet(wedge, 10.0, 3), style, rseed)
	var acc := Art.accent(style)
	var m := Art.buf()
	if Tuning.quality >= 1:
		m.set_fx(3.0, 0.0, Art.gflags(style))
		m.glow_seg(pc - along * len_ * 0.4 + nrm * 14.0, pc + along * len_ * 0.4 + nrm * 14.0, 26.0, Art.a(acc, 0.45), Art.a(acc, 0.0))
		m.reset_fx()
	Art.add_skin(m, skin)
	set_mesh(m)
	if springs == null:
		springs = make_part()
		pad = make_part()
	# springs at rest length (base -> base + nrm * 20)
	var sm := Art.buf()
	var coil := Art.solid_dark(style).darkened(0.25)
	for f in [0.22, 0.78]:
		var base := (pc - along * len_ * 0.5).lerp(pc + along * len_ * 0.5, f) - nrm * 14.0
		var top := base + nrm * 20.0
		var zz := PackedVector2Array()
		for i in 7:
			var q := base.lerp(top, float(i) / 6.0)
			zz.append(q + along * (7.0 if i % 2 == 1 else -7.0) * (0.0 if i == 0 or i == 6 else 1.0))
		sm.line(zz, coil, 3.5)
		sm.line(zz, coil.lightened(0.4), 1.4)
	(springs as Part).mesh = sm
	# pad at rest offset 14 + launch chevrons (sequential GPU pulses read as "travelling" arrows)
	var pm := Art.buf()
	var p0 := pc - along * len_ * 0.42 + nrm * 14.0
	var p1 := pc + along * len_ * 0.42 + nrm * 14.0
	var padp := Art.pill(p0, p1, 9.0, 6)
	pm.convex(Art.shifted(padp, Vector2(0, 4)), Color(0, 0, 0, 0.2))
	pm.gpoly(padp, Art.lgrad(padp, acc.lightened(0.45), acc.darkened(0.2)))
	pm.seg(p0.lerp(p1, 0.1) + nrm * 3.5, p0.lerp(p1, 0.7) + nrm * 3.5, Color(1, 1, 1, 0.75), 3.0)
	pm.line(padp, acc.darkened(0.45), 2.0, true)
	for i in 3:
		var c := pc + nrm * (14.0 + 32.0 + float(i) * 22.0)
		pm.set_fx(5.0, -float(i) * 1.2, 0)
		pm.chevron(c, nrm, 18.0, Art.a(Color.WHITE, 0.85), 5.0)
		pm.chevron(c, nrm, 18.0, Art.a(acc, 0.6), 2.0)
		pm.reset_fx()
	(pad as Part).mesh = pm
	springs.queue_redraw()
	pad.queue_redraw()
	_animate(0.0)


func bounced() -> void:
	_bounce_t = 0.0
	bump(to_global(pc), 0.8)


func observe_blobs(blobs: Array) -> void:
	super.observe_blobs(blobs)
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


func _animate(_dt: float) -> void:
	var o := _pad_offset()
	pad.position = nrm * o
	# scale the springs along nrm about their base line: k = new length / rest length (20)
	var k := clampf((20.0 + o) / 20.0, 0.3, 2.0)
	var base := pc - nrm * 14.0
	var bx := Vector2(1.0 + (k - 1.0) * nrm.x * nrm.x, (k - 1.0) * nrm.x * nrm.y)
	var by := Vector2((k - 1.0) * nrm.x * nrm.y, 1.0 + (k - 1.0) * nrm.y * nrm.y)
	var xf := Transform2D(bx, by, Vector2.ZERO)
	xf.origin = base - xf.basis_xform(base)
	springs.transform = xf


func _on_register(cw: CollisionWorld) -> void:
	cw.add_solid(poly_shape(wedge), self, solid_bounce, vel())
	var e0 := pc - along * len_ * 0.45 + nrm * 8.0
	var e1 := pc + along * len_ * 0.45 + nrm * 8.0
	cw.add_bouncer(Geo.capsule(g(e0), g(e1), 14.0), nrm * power, self)
