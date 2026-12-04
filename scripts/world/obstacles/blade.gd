extends "res://scripts/world/obstacles/obstacle_base.gd"
## Spinning saw, optionally travelling on a rail between a and b (local).
## params: a (Vector2), b (Vector2), r (radius), freq (rail cycles/s), phase (0..1), spin (rad/s).

var pa := Vector2(360, 0)
var pb := Vector2(360, 0)
var r := 40.0
var freq := 0.3
var phase := 0.0
var spin := 9.0
var rail := false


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


func pos_at(time: float) -> Vector2:
	if not rail:
		return pa
	var f := 0.5 - 0.5 * cos(TAU * (freq * time + phase))
	return pa.lerp(pb, f)


func _draw() -> void:
	if rail:
		var groove := Art.solid_dark(style).darkened(0.35)
		draw_line(pa, pb, Color(0, 0, 0, 0.18), 16.0, true)
		draw_line(pa, pb, Art.a(groove, 0.85), 11.0, true)
		draw_line(pa, pb, Art.a(Art.solid_dark(style).lightened(0.15), 0.9), 4.0, true)
		for e in [pa, pb]:
			var ev: Vector2 = e
			draw_circle(ev, 11.0, groove)
			draw_circle(ev, 7.0, Art.solid(style))
			draw_circle(ev + Vector2(-2, -2), 2.5, Color(1, 1, 1, 0.7))
	var p := pos_at(t)
	Art.saw(self, p, r, spin * t, style, t)


func _draw_glow_back() -> void:
	Art.saw_glow(glow_back, pos_at(t), r, style, t)


func _on_register(cw: CollisionWorld) -> void:
	cw.add_hazard(Geo.circle(g(pos_at(t)), r * 0.88), self)
