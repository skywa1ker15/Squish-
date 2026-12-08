extends "res://scripts/world/obstacles/obstacle_base.gd"
## Sticky goo patch: never hurts, but while the blob overlaps it the blob's velocity is damped toward the
## world's scroll velocity (it gets "glued" to the world and dragged down). Implemented as a field
## (field_force) because CollisionWorld has no per-solid friction: the force is -(v_blob - v_scroll) * drag,
## using the blob velocity observed each frame (observe_blobs).
## params: x, w, h (patch size), [drag] (1/s, default 5.5).

var x := 360.0
var w := 260.0
var h := 140.0
var drag := 5.5
var _shape := PackedVector2Array()
var _vel_by_blob: Array = []     ## [[center, velocity], ...] from observe_blobs (screen)
var _c_screen := Vector2(-9999, -9999)
var _stuck := 0.0


func _build() -> void:
	display_name = "Sticky Goo"
	hazard_kind = false
	x = params.get("x", W * 0.5)
	w = params.get("w", 260.0)
	h = params.get("h", 140.0)
	drag = params.get("drag", 5.5)
	height = h + 40.0
	pivot = Vector2(x, 0)
	squish_axes = Vector2(1, 1)
	breathe = 0.035
	lean_amt = 0.0
	_stuck = 0.0
	_vel_by_blob.clear()
	set_mesh(Art.cached(["goo", Art.sid(style), Art.accent(style), w, h, rseed % 3, Tuning.quality], _build_mesh))


func goo_color() -> Color:
	var base := Color("8ee05a")
	if Art.is_dark(style):
		base = Color("b26bff")
	return base.lerp(Art.accent(style), 0.25)


func _build_mesh(m: RefCounted) -> void:
	var gc := goo_color()
	var rng := RandomNumberGenerator.new()
	rng.seed = rseed % 3 * 977 + 5
	var n := 32
	var pts := PackedVector2Array()
	for i in n:
		var ang := TAU * float(i) / float(n)
		var wob := 1.0 + 0.07 * sin(ang * 3.0 + 1.3) + 0.05 * sin(ang * 5.0 + 0.4)
		pts.append(Vector2(x + cos(ang) * w * 0.5 * wob, sin(ang) * h * 0.5 * wob))
	_shape = pts
	if Tuning.quality >= 1:
		m.set_fx(1.5, 0.0, Art.gflags(style))
		m.line(pts, Art.a(gc, 0.35), 16.0, true)
		m.reset_fx()
	m.convex(Art.shifted(pts, Vector2(0, 6)), Color(gc.darkened(0.6), 0.3))
	m.gpoly(pts, Art.vgrad(pts, Art.a(gc.lightened(0.2), 0.88), Art.a(gc.darkened(0.3), 0.92)))
	# glossy top
	var gl := Art.ellipse_pts(Vector2(x - w * 0.12, -h * 0.22), w * 0.3, h * 0.12, -0.08, 16)
	m.convex(gl, Color(1, 1, 1, 0.35))
	m.set_fx(0.0, 0.0, MK.FX_GLINT)
	m.convex(gl, Color(1, 1, 1, 0.9))
	m.reset_fx()
	# slow-popping bubbles
	for i in 7:
		var p := Vector2(x + rng.randf_range(-0.36, 0.36) * w, rng.randf_range(-0.3, 0.3) * h)
		var br := rng.randf_range(4.0, 9.0)
		m.set_fx(rng.randf_range(1.5, 3.0), rng.randf() * TAU, 0)
		m.line(Art.circle_pts(p, br, 12), Art.a(gc.lightened(0.5), 0.9), 2.0, true)
		m.circle(p + Vector2(-br * 0.35, -br * 0.35), br * 0.3, Color(1, 1, 1, 0.8), 6)
		m.reset_fx()
	# drips on the lower rim
	for i in 4:
		var px := x + lerpf(-0.3, 0.3, float(i) / 3.0) * w + rng.randf_range(-12.0, 12.0)
		var py := h * 0.5 * sqrt(maxf(0.0, 1.0 - pow((px - x) / (w * 0.5), 2.0))) - 4.0
		var dl := rng.randf_range(10.0, 22.0)
		m.convex(PackedVector2Array([Vector2(px - 6, py), Vector2(px + 6, py), Vector2(px + 3, py + dl), Vector2(px - 3, py + dl)]), Art.a(gc.darkened(0.15), 0.9))
		m.circle(Vector2(px, py + dl), 4.5, Art.a(gc.darkened(0.15), 0.9), 10)
	m.line(pts, Art.a(gc.darkened(0.5), 0.9), 2.5, true)


func observe_blobs(blobs: Array) -> void:
	super.observe_blobs(blobs)
	_vel_by_blob.clear()
	for b in blobs:
		if b == null or not is_instance_valid(b) or b.dead:
			continue
		_vel_by_blob.append([b.center, b.velocity])


func _inside(p: Vector2) -> bool:
	var d := p - _c_screen
	var ex := d.x / (w * 0.5)
	var ey := d.y / (h * 0.5)
	return ex * ex + ey * ey < 1.0


func field_force(p: Vector2) -> Vector2:
	if not _inside(p) or _vel_by_blob.is_empty():
		return Vector2.ZERO
	var v := Vector2.ZERO
	var best := INF
	for e in _vel_by_blob:
		var d := (e[0] as Vector2).distance_squared_to(p)
		if d < best:
			best = d
			v = e[1]
	var rel := v - Vector2(0.0, scroll_speed)
	return (-rel * drag * strength_mult).limit_length(2600.0)


func _on_tick(dt: float) -> void:
	var any := false
	for e in _vel_by_blob:
		if _c_screen.x > -9000.0 and _inside(e[0]):
			any = true
	var was := _stuck
	_stuck = move_toward(_stuck, 1.0 if any else 0.0, dt * 4.0)
	if any and was <= 0.0:
		bump(_c_screen, 1.0)


func is_sticking() -> bool:
	return _stuck > 0.5


func _on_register(cw: CollisionWorld) -> void:
	_c_screen = g(Vector2(x, 0))
	cw.add_field(self)
