extends "res://scripts/world/obstacles/obstacle_base.gd"
## Glowing safe bubble: the blob is immune inside and regenerates energy. params: x, r, [drift] (px amplitude).
## Art: shield fill (part, alpha follows occupancy via modulate), highlights + twinkling motes (vis mesh),
## iridescent rim + orbiting sparkles (slowly rotating part). Drift / wobble are transforms only.

var x := 360.0
var r := 88.0
var drift := 0.0
var _occupied := 0.0      ## 0..1, eases up while a blob is inside (brighter shield)
var _inside := false
var shield: Node2D
var rim: Node2D


func _build() -> void:
	display_name = "Safe Bubble"
	hazard_kind = false
	x = params.get("x", W * 0.5)
	r = params.get("r", 88.0)
	drift = params.get("drift", 0.0)
	height = r * 2.0 + 60.0
	_occupied = 0.0
	_inside = false
	pivot = Vector2.ZERO
	squish_axes = Vector2(1, 1)
	breathe = 0.022
	lean_amt = 5.0
	var acc := Art.accent(style)
	if shield == null:
		shield = make_part(true)
		rim = make_part()
	var sm := Art.buf()
	if Tuning.quality >= 1:
		sm.set_fx(2.0, 0.0, Art.gflags(style))
		sm.ring(Vector2.ZERO, r * 0.9, r * 1.5, Art.a(acc.lightened(0.2), 0.5), Art.a(acc, 0.0), 32)
		sm.reset_fx()
	sm.fan(Vector2.ZERO, r, Art.a(acc, 0.14), Art.a(acc.lightened(0.3), 0.4), 28)
	(shield as Part).mesh = sm
	var m := Art.buf()
	m.line(Art.circle_pts(Vector2.ZERO, r - 6.0, 36), Art.a(Color.WHITE, 0.35), 2.0, true)
	m.convex(Art.ellipse_pts(Vector2(-r * 0.38, -r * 0.45), r * 0.3, r * 0.13, -0.7, 16), Color(1, 1, 1, 0.7))
	m.circle(Vector2(-r * 0.62, -r * 0.12), r * 0.06, Color(1, 1, 1, 0.75), 10)
	m.arc(Vector2.ZERO, r * 0.8, 0.2, 1.1, Color(1, 1, 1, 0.3), 3.0, 10)
	var rng := RandomNumberGenerator.new()
	rng.seed = rseed
	for i in 7:
		var p := Vector2(rng.randf_range(-0.6, 0.6) * r, rng.randf_range(-0.55, 0.5) * r)
		var s := 5.0
		m.set_fx(rng.randf_range(2.0, 3.5), rng.randf() * TAU, 0)
		m.seg(p - Vector2(s, 0), p + Vector2(s, 0), Art.a(Color.WHITE, 0.9), 2.5)
		m.seg(p - Vector2(0, s), p + Vector2(0, s), Art.a(Color.WHITE, 0.9), 2.5)
		m.reset_fx()
	set_mesh(m)
	var rm := Art.buf()
	var n := 48
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for i in n + 1:
		var ang := TAU * float(i) / float(n)
		pts.append(Vector2(cos(ang), sin(ang)) * r)
		cols.append(Color.from_hsv(fposmod(float(i) / float(n), 1.0), 0.35, 1.0, 0.75))
	rm.cline(pts, cols, 4.0)
	for i in 3:
		var aa := TAU * float(i) / 3.0
		rm.set_fx(4.0, float(i) * 2.0, 0)
		rm.sparkle(Vector2(cos(aa), sin(aa)) * (r + 10.0), 8.0, Art.a(Color.WHITE, 0.95), aa)
		rm.reset_fx()
	(rim as Part).mesh = rm
	shield.queue_redraw()
	rim.queue_redraw()
	_animate(0.0)


func observe_blobs(blobs: Array) -> void:
	super.observe_blobs(blobs)
	var was := _inside
	_inside = false
	var c := g(center_at(t))
	for b in blobs:
		if b != null and is_instance_valid(b) and not b.dead and (b.center as Vector2).distance_to(c) < r:
			_inside = true
			break
	if _inside != was:
		bump(c + Vector2(0, -r), 0.6)


func _on_tick(dt: float) -> void:
	_occupied = move_toward(_occupied, 1.0 if _inside else 0.0, dt * 3.0)


func center_at(time: float) -> Vector2:
	return Vector2(x + sin(time * 0.9) * drift, sin(time * 1.3) * 4.0)


func _animate(_dt: float) -> void:
	vis_shift = center_at(t)
	_apply_vis_transform()
	rim.rotation = t * 0.5
	shield.modulate.a = 0.55 + 0.45 * _occupied


func _on_register(cw: CollisionWorld) -> void:
	cw.add_safe_zone(Geo.circle(g(center_at(t)), r * 0.96), self)
