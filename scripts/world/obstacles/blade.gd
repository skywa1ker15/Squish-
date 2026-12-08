extends "res://scripts/world/obstacles/obstacle_base.gd"
## Spinning saw, optionally travelling on a rail between a and b (local).
## params: a (Vector2), b (Vector2), r (radius), freq (rail cycles/s), phase (0..1), spin (rad/s).
## Art: rail = static mesh; saw = a moving part (glow + shadow) with a spinning child part (cached blade mesh).

var pa := Vector2(360, 0)
var pb := Vector2(360, 0)
var r := 40.0
var freq := 0.3
var phase := 0.0
var spin := 9.0
var rail := false
var saw_pos: Node2D
var saw_spin: Node2D


func _build() -> void:
	display_name = "Spinning Saw"
	hazard_kind = true
	pa = params.get("a", Vector2(W * 0.5, 0))
	pb = params.get("b", pa)
	r = params.get("r", 40.0)
	freq = params.get("freq", 0.3)
	phase = params.get("phase", 0.0)
	spin = params.get("spin", 9.0)
	rail = pa.distance_to(pb) > 2.0
	height = absf(pa.y - pb.y) + (r + 14.0) * 2.0 + 20.0
	pivot = (pa + pb) * 0.5
	squish_axes = Vector2(0, 0)
	breathe = 0.0
	lean_amt = 0.0
	if saw_pos == null:
		saw_pos = make_part()
		saw_spin = Part.new()
		saw_spin.material = Art.world_material()
		saw_pos.add_child(saw_spin)
	var key := [Art.sid(style), Art.hazard(style), Art.hazard_glow(style), r, Tuning.quality]
	(saw_pos as Part).mesh = Art.cached(["saw_under"] + key, func(m: RefCounted) -> void: Art.saw_under(m, Vector2.ZERO, r, style))
	(saw_spin as Part).mesh = Art.cached(["saw"] + key, func(m: RefCounted) -> void:
		Art.saw(m, Vector2.ZERO, r, 0.0, style)
		Art.saw_over(m, Vector2.ZERO, r))
	saw_pos.queue_redraw()
	saw_spin.queue_redraw()
	var m := Art.buf()
	if rail:
		var groove := Art.solid_dark(style).darkened(0.35)
		m.seg(pa, pb, Color(0, 0, 0, 0.18), 16.0)
		m.seg(pa, pb, Art.a(groove, 0.85), 11.0)
		m.seg(pa, pb, Art.a(Art.solid_dark(style).lightened(0.15), 0.9), 4.0)
		for e in [pa, pb]:
			var ev: Vector2 = e
			m.circle(ev, 11.0, groove, 14)
			m.circle(ev, 7.0, Art.solid(style), 12)
			m.circle(ev + Vector2(-2, -2), 2.5, Color(1, 1, 1, 0.7), 6)
	set_mesh(m)
	_animate(0.0)


func pos_at(time: float) -> Vector2:
	if not rail:
		return pa
	var f := 0.5 - 0.5 * cos(TAU * (freq * time + phase))
	return pa.lerp(pb, f)


func _animate(_dt: float) -> void:
	saw_pos.position = pos_at(t)
	saw_spin.rotation = spin * t


func _debris_points() -> PackedVector2Array:
	var c := pos_at(t)
	var pts := PackedVector2Array()
	for i in 6:
		pts.append(c + Vector2.from_angle(TAU * float(i) / 6.0) * r * 0.7)
	return pts


func get_smash_center() -> Vector2:
	return pos_at(t)


func _on_register(cw: CollisionWorld) -> void:
	cw.add_hazard(Geo.circle(g(pos_at(t)), r * 0.88), self)
