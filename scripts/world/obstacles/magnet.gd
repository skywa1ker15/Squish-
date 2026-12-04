extends "res://scripts/world/obstacles/obstacle_base.gd"
## Spiky magnetic orb (hazard) with a pull field shown by inward-travelling rings.
## params: x, r (orb radius), field_r, strength (px/s^2 at the core), [orbit] (px amplitude), [orbit_freq].

var x := 360.0
var r := 28.0
var field_r := 220.0
var strength := 1200.0
var orbit := 0.0
var orbit_freq := 0.25
var _c_screen := Vector2(-99999, -99999)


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


func center_at(time: float) -> Vector2:
	if orbit <= 0.0:
		return Vector2(x, 0)
	return Vector2(x + sin(TAU * orbit_freq * time) * orbit, 0)


func field_force(p: Vector2) -> Vector2:
	var d := _c_screen - p
	var dist := d.length()
	if dist >= field_r or dist < 1.0:
		return Vector2.ZERO
	var k := 1.0 - dist / field_r
	return d / dist * strength * strength_mult * (0.35 + 0.65 * k) * k * 1.6


func _draw() -> void:
	var c := center_at(t)
	var gc := Art.hglow(style)
	var hz := Art.hazard(style)
	# field boundary
	var segs := 28
	for i in segs:
		if i % 2 == 0:
			var a0 := TAU * float(i) / float(segs) + t * 0.25
			draw_arc(c, field_r, a0, a0 + TAU / float(segs), 4, Art.a(gc, 0.55), 2.5, true)
	# inward travelling rings
	for i in 4:
		var f := fposmod(t * 0.55 + float(i) / 4.0, 1.0)
		var rr := lerpf(field_r, r * 1.5, f)
		var al := sin(f * PI) * 0.55
		draw_arc(c, rr, 0.0, TAU, 48, Art.a(gc.lerp(hz, f * 0.6), al), lerpf(2.0, 4.5, f), true)
	# drift streaks toward the core
	for i in 8:
		var aa := TAU * float(i) / 8.0 + t * 0.15
		var f2 := fposmod(t * 0.8 + float(i) * 0.37, 1.0)
		var d := Vector2(cos(aa), sin(aa))
		var p0 := c + d * lerpf(field_r * 0.95, r * 2.0, f2)
		draw_line(p0, p0 - d * 16.0, Art.a(gc, sin(f2 * PI) * 0.7), 3.0, true)
	Art.spiky_orb(self, c, r, t * 0.8, style, t)


func _draw_glow_back() -> void:
	var c := center_at(t)
	var k := 0.6 + 0.4 * sin(t * 4.0)
	var gc := Art.hglow(style)
	Art.fan(glow_back, c, field_r, Art.a(gc, 0.16), Art.a(gc, 0.0), 40)
	Art.fan(glow_back, c, r * 2.6, Art.a(gc, 0.55 * k), Art.a(gc, 0.0), 28)


func _on_register(cw: CollisionWorld) -> void:
	var c := center_at(t)
	_c_screen = g(c)
	cw.add_hazard(Geo.circle(_c_screen, r * 1.18), self)
	cw.add_field(self)
