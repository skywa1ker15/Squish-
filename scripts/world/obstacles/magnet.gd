extends "res://scripts/world/obstacles/obstacle_base.gd"
## Spiky magnetic orb (hazard) with a pull field shown by inward-travelling rings.
## params: x, r (orb radius), field_r, strength (px/s^2 at the core), [orbit] (px amplitude), [orbit_freq].
## Art: field rings/streaks = one static mesh whose staggered GPU pulses read as inward motion (slowly rotating
## part); spikes = rotating part; core + magnet mark = vis mesh. The whole thing orbits via vis_shift.

var x := 360.0
var r := 28.0
var field_r := 220.0
var strength := 1200.0
var orbit := 0.0
var orbit_freq := 0.25
var _c_screen := Vector2(-99999, -99999)
var field_part: Node2D
var spike_part: Node2D


func _build() -> void:
	display_name = "Spiky Magnet"
	hazard_kind = true
	x = params.get("x", W * 0.5)
	r = params.get("r", 28.0)
	field_r = params.get("field_r", 220.0)
	strength = params.get("strength", 1200.0)
	orbit = params.get("orbit", 0.0)
	orbit_freq = params.get("orbit_freq", 0.25)
	height = field_r * 2.0 + 20.0
	_c_screen = Vector2(-99999, -99999)
	pivot = Vector2.ZERO
	squish_axes = Vector2(1, 1)
	breathe = 0.03
	lean_amt = 6.0
	if field_part == null:
		field_part = make_part(true)
		spike_part = make_part(true)
	var key := [Art.sid(style), Art.hazard(style), Art.hazard_glow(style), r, field_r, Tuning.quality]
	(field_part as Part).mesh = Art.cached(["mag_field"] + key, _build_field)
	(spike_part as Part).mesh = Art.cached(["mag_spikes"] + key, func(m: RefCounted) -> void: Art.spiky_orb(m, Vector2.ZERO, r, 0.0, style))
	field_part.queue_redraw()
	spike_part.queue_redraw()
	var m := Art.buf()
	var hz := Art.hazard(style)
	var hl := hz.lightened(0.45)
	var core := Art.circle_pts(Vector2.ZERO, r, 24)
	m.gpoly(core, Art.lgrad(core, hl.lerp(Color.WHITE, 0.2), hz.darkened(0.25)))
	m.line(core, hz.darkened(0.45), 1.6, true)
	Art.orb_face(m, Vector2.ZERO, r, style)
	set_mesh(m)
	_animate(0.0)


func _build_field(m: RefCounted) -> void:
	var gc := Art.hglow(style)
	var hz := Art.hazard(style)
	var fl := Art.gflags(style)
	if Tuning.quality >= 1:
		m.set_fx(0.0, 0.0, fl)
		m.fan(Vector2.ZERO, field_r, Art.a(gc, 0.16), Art.a(gc, 0.0), 32)
		m.set_fx(4.0, 0.0, fl)
		m.fan(Vector2.ZERO, r * 2.6, Art.a(gc, 0.55), Art.a(gc, 0.0), 24)
		m.reset_fx()
	# dashed field boundary
	var segs := 28
	for i in segs:
		if i % 2 == 0:
			var a0 := TAU * float(i) / float(segs)
			m.arc(Vector2.ZERO, field_r, a0, a0 + TAU / float(segs), Art.a(gc, 0.6), 2.5, 3)
	# inward pulse rings (phase lags with radius => the bright band travels toward the core)
	var nr := 6
	for i in nr:
		var f := float(i) / float(nr - 1)
		var rr := lerpf(field_r * 0.92, r * 1.6, f)
		m.set_fx(3.4, -f * 4.2, 0)
		m.arc(Vector2.ZERO, rr, 0.0, TAU, Art.a(gc.lerp(hz, f * 0.6), 0.5), lerpf(2.0, 4.0, f), 40)
		m.reset_fx()
	# drift streaks toward the core
	for i in 8:
		var d := Vector2.from_angle(TAU * float(i) / 8.0 + 0.2)
		for k in 3:
			var f2 := float(k) / 3.0
			var p0 := d * lerpf(field_r * 0.9, r * 2.2, f2)
			m.set_fx(4.0, -f2 * 3.0 - float(i) * 0.7, 0)
			m.seg(p0, p0 - d * 16.0, Art.a(gc, 0.75), 3.0)
			m.reset_fx()


func center_at(time: float) -> Vector2:
	if orbit <= 0.0:
		return Vector2(x, 0)
	return Vector2(x + sin(TAU * orbit_freq * time) * orbit, 0)


func _animate(_dt: float) -> void:
	vis_shift = center_at(t)
	_apply_vis_transform()
	field_part.rotation = t * 0.25
	spike_part.rotation = t * 0.8


func field_force(p: Vector2) -> Vector2:
	var d := _c_screen - p
	var dist := d.length()
	if dist >= field_r or dist < 1.0:
		return Vector2.ZERO
	var k := 1.0 - dist / field_r
	return d / dist * strength * strength_mult * (0.35 + 0.65 * k) * k * 1.6


func _debris_points() -> PackedVector2Array:
	var c := center_at(t)
	var pts := PackedVector2Array()
	for i in 8:
		pts.append(c + Vector2.from_angle(TAU * float(i) / 8.0) * r * 1.1)
	return pts


func _on_register(cw: CollisionWorld) -> void:
	var c := center_at(t)
	_c_screen = g(c)
	cw.add_hazard(Geo.circle(_c_screen, r * 1.18), self)
	cw.add_field(self)
