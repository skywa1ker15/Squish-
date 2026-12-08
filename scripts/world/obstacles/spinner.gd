extends "res://scripts/world/obstacles/obstacle_base.gd"
## Rotating hazard bar(s) around a solid hub. params: cx, L (arm length from hub centre), arms (2..4),
## hw (bar half thickness), speed (rad/s, signed), phase, hub_r.
## Art: the arms (+ motion-blur sweep + glow) are ONE cached mesh on a part rotated by its transform.

var cx := 360.0
var L := 150.0
var arms := 2
var hw := 13.0
var speed := 1.6
var phase := 0.0
var hub_r := 24.0
var hub_skin: Dictionary = {}
var arm_part: Node2D


func _build() -> void:
	display_name = "Spinner Bar"
	hazard_kind = true
	cx = params.get("cx", W * 0.5)
	L = params.get("L", 150.0)
	arms = params.get("arms", 2)
	hw = params.get("hw", 13.0)
	speed = params.get("speed", 1.6)
	phase = params.get("phase", 0.0)
	hub_r = params.get("hub_r", 24.0)
	height = (L + hw * 1.6) * 2.0 + 20.0
	pivot = Vector2(cx, 0)
	squish_axes = Vector2(1, 1)
	breathe = 0.008
	hub_skin = Art.build_solid(Art.circle_pts(Vector2.ZERO, hub_r, 26), style, rseed, {"deco": false, "bevel": 5.0})
	if arm_part == null:
		arm_part = make_part(true)
	var sgn := signf(speed)
	(arm_part as Part).mesh = Art.cached(["spin_arms", Art.sid(style), Art.hazard(style), Art.warning(style), L, arms, hw, hub_r, sgn, Tuning.quality],
		func(m: RefCounted) -> void: _build_arms(m, sgn))
	arm_part.position = Vector2(cx, 0)
	arm_part.queue_redraw()
	var m := Art.buf()
	Art.add_skin(m, hub_skin, Vector2(cx, 0))
	var c := Vector2(cx, 0)
	m.circle(c, hub_r * 0.36, Art.solid_dark(style).darkened(0.2), 14)
	m.circle(c, hub_r * 0.22, Art.solid_light(style).lightened(0.3), 12)
	set_mesh(m)
	_animate(0.0)


func _build_arms(m: RefCounted, sgn: float) -> void:
	var gc := Art.hglow(style)
	for i in arms:
		var aa := TAU * float(i) / float(arms)
		var xf := Transform2D(aa, Vector2.ZERO)
		if Tuning.quality >= 1:
			m.set_fx(5.0, 0.0, Art.gflags(style))
			m.set_xf(xf)
			m.glow_seg(Vector2(hub_r, 0), Vector2(L, 0), hw * 3.2, Art.a(gc, 0.5), Art.a(gc, 0.0))
			m.reset_fx()
		# motion-blur sweep trailing behind the arm
		m.clear_xf()
		_sweep(m, aa, -sgn * clampf(absf(speed) * 0.22, 0.2, 0.55), Art.hglow(style))
		m.set_xf(xf)
		Art.hazard_bar(m, hub_r * 0.6, L, hw, style)
		m.clear_xf()


func angle_at(time: float) -> float:
	return phase + speed * time


func _animate(_dt: float) -> void:
	arm_part.rotation = angle_at(t)


func _debris_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var ang := angle_at(t)
	for i in arms:
		var aa := ang + TAU * float(i) / float(arms)
		for k in 3:
			pts.append(Vector2(cx, 0) + Vector2.from_angle(aa) * lerpf(hub_r, L, (float(k) + 0.5) / 3.0))
	return pts


func _on_register(cw: CollisionWorld) -> void:
	var ang := angle_at(t)
	var c := Vector2(cx, 0)
	for i in arms:
		var aa := ang + TAU * float(i) / float(arms)
		var a0 := c + Vector2(hub_r * 0.7, 0).rotated(aa)
		var a1 := c + Vector2(L - hw * 0.3, 0).rotated(aa)
		cw.add_hazard(Geo.capsule(g(a0), g(a1), hw * 1.05), self)
	# Tangential velocity of the hub surface is negligible; hub is a solid so the blob can't sit in the axle.
	cw.add_solid(Geo.circle(g(c), hub_r), self, solid_bounce, vel())


func _sweep(m: RefCounted, aa: float, span: float, col: Color) -> void:
	var n := 8
	for k in n:
		var f0 := float(k) / float(n)
		var f1 := float(k + 1) / float(n)
		var d0 := Vector2.from_angle(aa + span * f0)
		var d1 := Vector2.from_angle(aa + span * f1)
		var al0 := 0.3 * (1.0 - f0) * (1.0 - f0)
		var al1 := 0.3 * (1.0 - f1) * (1.0 - f1)
		m.tri3(d0 * hub_r, d0 * L, d1 * hub_r, Art.a(col, al0 * 0.3), Art.a(col, al0), Art.a(col, al1 * 0.3))
		m.tri3(d1 * hub_r, d0 * L, d1 * L, Art.a(col, al1 * 0.3), Art.a(col, al0), Art.a(col, al1))
