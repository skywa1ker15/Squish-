extends "res://scripts/world/obstacles/obstacle_base.gd"
## Horizontally moving soft platform. params: x0, x1 (centre travel range), w, h, freq (cycles/s), phase (0..1),
## [track] (bool, draw the guide rail; default true).

var x0 := 200.0
var x1 := 520.0
var w := 200.0
var h := 46.0
var freq := 0.3
var phase := 0.0
var track := true
var skin: Dictionary = {}


func _build() -> void:
	display_name = "Moving Platform"
	hazard_kind = false
	x0 = params.get("x0", 200.0)
	x1 = params.get("x1", 520.0)
	w = params.get("w", 200.0)
	h = params.get("h", 46.0)
	freq = params.get("freq", 0.3)
	phase = params.get("phase", 0.0)
	track = params.get("track", true)
	height = h + 40.0
	skin = Art.build_solid(Art.rrect(Rect2(-w * 0.5, -h * 0.5, w, h), minf(h * 0.5, 22.0)), style, rseed)


func x_at(time: float) -> float:
	return lerpf(x0, x1, 0.5 - 0.5 * cos(TAU * (freq * time + phase)))


func vx_at(time: float) -> float:
	return (x1 - x0) * 0.5 * sin(TAU * (freq * time + phase)) * TAU * freq


func _draw() -> void:
	var x := x_at(t)
	if track:
		var lo := minf(x0, x1)
		var hi := maxf(x0, x1)
		var c := Art.a(Art.solid_dark(style), 0.35)
		Art.dotted(self, Vector2(maxf(lo - w * 0.5 + 10.0, 8.0), 0), Vector2(minf(hi + w * 0.5 - 10.0, W - 8.0), 0), c, 3.0, 16.0)
	Art.draw_skin(self, skin, "body", t, Vector2(x, 0))
	# motion chevrons on the leading end
	var vx := vx_at(t)
	var k := clampf(absf(vx) / 220.0, 0.0, 1.0)
	if k > 0.05 and w < 600.0:
		var dir := signf(vx)
		var wc := Art.a(Color.WHITE, 0.65 * k)
		for i in 2:
			Art.chevron(self, Vector2(x + dir * (w * 0.5 - 22.0 - i * 12.0), 0), Vector2(dir, 0), 11.0, wc, 3.5)


func _draw_glow_back() -> void:
	Art.draw_skin(glow_back, skin, "glow_back", t, Vector2(x_at(t), 0))


func _draw_glow_front() -> void:
	Art.draw_skin(glow_front, skin, "glow_front", t, Vector2(x_at(t), 0))


func _on_register(cw: CollisionWorld) -> void:
	var x := x_at(t)
	add_box_solid(cw, Rect2(x - w * 0.5, -h * 0.5, w, h), minf(h * 0.5, 22.0) * 0.6, Vector2(vx_at(t), 0))
