extends "res://scripts/world/obstacles/obstacle_base.gd"
## Glowing safe bubble: the blob is immune inside and regenerates energy. params: x, r, [drift] (px amplitude).

var x := 360.0
var r := 88.0
var drift := 0.0
var motes: PackedVector3Array = PackedVector3Array()   ## x offset, phase, speed
var _occupied := 0.0      ## 0..1, eases up while a blob is inside (brighter shield)
var _inside := false


func _build() -> void:
	display_name = "Safe Bubble"
	hazard_kind = false
	x = params.get("x", W * 0.5)
	r = params.get("r", 88.0)
	drift = params.get("drift", 0.0)
	height = r * 2.0 + 60.0
	_occupied = 0.0
	_inside = false
	var rng := RandomNumberGenerator.new()
	rng.seed = rseed
	motes.resize(9)
	for i in motes.size():
		motes[i] = Vector3(rng.randf_range(-0.7, 0.7), rng.randf(), rng.randf_range(0.25, 0.5))


func observe_blobs(blobs: Array) -> void:
	_inside = false
	var c := g(center_at(t))
	for b in blobs:
		if b != null and is_instance_valid(b) and not b.dead and (b.center as Vector2).distance_to(c) < r:
			_inside = true
			break


func _on_tick(dt: float) -> void:
	_occupied = move_toward(_occupied, 1.0 if _inside else 0.0, dt * 3.0)


func center_at(time: float) -> Vector2:
	return Vector2(x + sin(time * 0.9) * drift, sin(time * 1.3) * 4.0)


func _wobble_pts(c: Vector2, rad: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(n)
	for i in n:
		var ang := TAU * float(i) / float(n)
		var rr := rad * (1.0 + 0.018 * sin(ang * 3.0 + t * 2.4) + 0.012 * sin(ang * 5.0 - t * 3.1))
		pts[i] = c + Vector2(cos(ang), sin(ang)) * rr
	return pts


func _draw() -> void:
	var c := center_at(t)
	var acc := Art.accent(style)
	var body := _wobble_pts(c, r, 48)
	var cols := PackedColorArray()
	cols.resize(body.size())
	for i in body.size():
		var lit := clampf((body[i] - c).normalized().dot(Vector2(0.5, 0.85)) * 0.5 + 0.5, 0.0, 1.0)
		cols[i] = Art.a(acc.lightened(0.35), lerpf(0.1, 0.3, lit))
	Art.fan(self, c, r, Art.a(acc, 0.06 + 0.12 * _occupied), Art.a(acc.lightened(0.3), 0.26 + 0.2 * _occupied), 32)
	# iridescent rim
	var rim := PackedVector2Array()
	var rc := PackedColorArray()
	for i in body.size() + 1:
		var p := body[i % body.size()]
		rim.append(p)
		var hue := fposmod(float(i) / float(body.size()) + t * 0.08, 1.0)
		rc.append(Color.from_hsv(hue, 0.35, 1.0, 0.75))
	draw_polyline_colors(rim, rc, 4.0, true)
	draw_polyline(Art.closed(_wobble_pts(c, r - 6.0, 40)), Art.a(Color.WHITE, 0.35), 2.0, true)
	# highlights
	draw_colored_polygon(Art.ellipse_pts(c + Vector2(-r * 0.38, -r * 0.45), r * 0.3, r * 0.13, -0.7, 18), Color(1, 1, 1, 0.7))
	draw_circle(c + Vector2(-r * 0.62, -r * 0.12), r * 0.06, Color(1, 1, 1, 0.75))
	draw_arc(c, r * 0.8, 0.2, 1.1, 14, Color(1, 1, 1, 0.3), 3.0, true)
	# rising energy motes (+)
	for m in motes:
		var ph := fposmod(m.y + t * m.z, 1.0)
		var p := c + Vector2(m.x * r * 0.8, r * 0.6 - ph * r * 1.3)
		if p.distance_to(c) > r * 0.86:
			continue
		var al := sin(ph * PI) * 0.9
		var s := 5.0
		draw_line(p - Vector2(s, 0), p + Vector2(s, 0), Art.a(Color.WHITE, al), 2.5, true)
		draw_line(p - Vector2(0, s), p + Vector2(0, s), Art.a(Color.WHITE, al), 2.5, true)
	# shield sparkle orbit
	for i in 3:
		var aa := t * 0.9 + TAU * float(i) / 3.0
		Art.sparkle(self, c + Vector2(cos(aa), sin(aa)) * (r + 10.0), 7.0 + 2.0 * sin(t * 4.0 + i), Art.a(Color.WHITE, 0.9), t)


func _draw_glow_back() -> void:
	var c := center_at(t)
	var acc := Art.accent(style)
	var k := (0.8 + 0.2 * sin(t * 2.0)) * (1.0 + 0.8 * _occupied)
	Art.ring(glow_back, c, r * 0.9, r * (1.45 + 0.2 * _occupied), Art.a(acc.lightened(0.2), 0.45 * k), Art.a(acc, 0.0), 40)


func _on_register(cw: CollisionWorld) -> void:
	cw.add_safe_zone(Geo.circle(g(center_at(t)), r * 0.96), self)
