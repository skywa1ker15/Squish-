extends "res://scripts/world/obstacles/obstacle_base.gd"
## Horizontally moving soft platform. params: x0, x1 (centre travel range), w, h, freq (cycles/s), phase (0..1),
## [track] (bool, draw the guide rail; default true).
## Art: the platform mesh is static; the whole visual slides via vis_shift (no redraw). Track = fixed part.

var x0 := 200.0
var x1 := 520.0
var w := 200.0
var h := 46.0
var freq := 0.3
var phase := 0.0
var track := true
var skin: Dictionary = {}
var track_part: Node2D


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
	pivot = Vector2.ZERO
	squish_axes = Vector2(1, 1) if w < 600.0 else Vector2(0, 1)
	breathe = 0.012
	skin = Art.build_solid(Art.rrect(Rect2(-w * 0.5, -h * 0.5, w, h), minf(h * 0.5, 22.0)), style, rseed)
	var m := Art.buf()
	Art.add_skin(m, skin)
	if w < 600.0:
		# direction chevrons on both ends, blinking alternately (GPU pulse)
		for side: float in [-1.0, 1.0]:
			for i in 2:
				m.set_fx(4.0, side * 1.6 + float(i) * 0.8, 0)
				m.chevron(Vector2(side * (w * 0.5 - 22.0 - i * 12.0), 0), Vector2(side, 0), 11.0, Art.a(Color.WHITE, 0.7), 3.5)
				m.reset_fx()
	set_mesh(m)
	if track_part == null:
		track_part = Part.new()
		track_part.material = Art.world_material()
		add_child(track_part)
		move_child(track_part, 0)
	var tm := Art.buf()
	if track:
		var lo := minf(x0, x1)
		var hi := maxf(x0, x1)
		var c := Art.a(Art.solid_dark(style), 0.35)
		var a := Vector2(maxf(lo - w * 0.5 + 10.0, 8.0), 0)
		var b := Vector2(minf(hi + w * 0.5 - 10.0, W - 8.0), 0)
		var x := a.x
		while x <= b.x:
			tm.circle(Vector2(x, 0), 3.0, c, 8)
			x += 16.0
	(track_part as Part).mesh = tm
	track_part.queue_redraw()
	_animate(0.0)


func x_at(time: float) -> float:
	return lerpf(x0, x1, 0.5 - 0.5 * cos(TAU * (freq * time + phase)))


func vx_at(time: float) -> float:
	return (x1 - x0) * 0.5 * sin(TAU * (freq * time + phase)) * TAU * freq


func _animate(_dt: float) -> void:
	vis_shift = Vector2(x_at(t), 0)
	_apply_vis_transform()


func _on_register(cw: CollisionWorld) -> void:
	var x := x_at(t)
	add_box_solid(cw, Rect2(x - w * 0.5, -h * 0.5, w, h), minf(h * 0.5, 22.0) * 0.6, Vector2(vx_at(t), 0))
