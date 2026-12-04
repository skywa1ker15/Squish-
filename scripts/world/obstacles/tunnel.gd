extends "res://scripts/world/obstacles/obstacle_base.gd"
## Long corridor carved through two solid masses. params: len (vertical length), w (channel width),
## centers (Array[float]: channel centre x from bottom (entry) to top (exit), evenly spaced).

var len_ := 400.0
var w := 200.0
var centers: Array = []
var ys: PackedFloat32Array = PackedFloat32Array()
var left_quads: Array = []
var right_quads: Array = []
var skins: Array = []
var lights: Array = []      ## [Vector2 pos, float order]


func _build() -> void:
	display_name = "Tunnel"
	hazard_kind = false
	len_ = params.get("len", 400.0)
	w = params.get("w", 200.0)
	centers = params.get("centers", [W * 0.5, W * 0.5])
	if centers.size() < 2:
		centers = [W * 0.5, W * 0.5]
	height = len_ + 40.0
	var n := centers.size()
	ys.resize(n)
	for i in n:
		ys[i] = len_ * 0.5 - len_ * float(i) / float(n - 1)
	var lp := PackedVector2Array([Vector2(-90, ys[0])])
	var rp := PackedVector2Array([Vector2(W + 90, ys[0])])
	for i in n:
		lp.append(Vector2(float(centers[i]) - w * 0.5, ys[i]))
	lp.append(Vector2(-90, ys[n - 1]))
	for i in n:
		rp.append(Vector2(float(centers[i]) + w * 0.5, ys[i]))
	rp.append(Vector2(W + 90, ys[n - 1]))
	rp.reverse()
	left_quads.clear()
	right_quads.clear()
	for i in n - 1:
		var y0 := ys[i] + 0.5
		var y1 := ys[i + 1] - 0.5
		var c0: float = centers[i]
		var c1: float = centers[i + 1]
		left_quads.append(PackedVector2Array([Vector2(-90, y0), Vector2(c0 - w * 0.5, y0), Vector2(c1 - w * 0.5, y1), Vector2(-90, y1)]))
		right_quads.append(PackedVector2Array([Vector2(c0 + w * 0.5, y0), Vector2(W + 90, y0), Vector2(W + 90, y1), Vector2(c1 + w * 0.5, y1)]))
	skins.clear()
	for p in [lp, rp]:
		var rounded := Art.fillet(p, 12.0, 3)
		skins.append(Art.build_solid(rounded, style, rseed + skins.size(), {"bevel": 9.0}))
	lights.clear()
	for i in n:
		var c: float = centers[i]
		lights.append([Vector2(c - w * 0.5 - 9.0, ys[i]), float(i)])
		lights.append([Vector2(c + w * 0.5 + 9.0, ys[i]), float(i)])


func _draw() -> void:
	for s in skins:
		Art.draw_skin(self, s, "body", t)
	var acc := Art.accent(style) if band_hint != "squeeze" else Art.warning(style)
	var n := centers.size()
	for l in lights:
		var ph := fposmod(t * 1.6 - float(l[1]) / float(n) * 1.5, 1.0)
		var k := clampf(1.0 - ph * 2.5, 0.0, 1.0)
		var p: Vector2 = l[0]
		draw_circle(p + Vector2(0, 2), 6.5, Color(0, 0, 0, 0.22))
		draw_circle(p, 6.0, acc.darkened(0.45))
		draw_circle(p, 4.5, acc.darkened(0.15).lerp(Color.WHITE, 0.75 * k))
		draw_circle(p + Vector2(-1.5, -1.5), 1.6, Color(1, 1, 1, 0.8))
	if band_hint == "squeeze":
		var wc := Art.warning(style)
		var kk := Art.pulse(t, 5.0)
		var c0: float = centers[0]
		for side: float in [-1.0, 1.0]:
			var c := Vector2(c0 + side * (w * 0.5 + 34.0 - kk * 6.0), ys[0] + 30.0)
			Art.chevron(self, c, Vector2(-side, 0), 16.0, Art.a(wc, 0.6 + 0.4 * kk), 5.0)


func _draw_glow_back() -> void:
	for s in skins:
		Art.draw_skin(glow_back, s, "glow_back", t)


func _draw_glow_front() -> void:
	for s in skins:
		Art.draw_skin(glow_front, s, "glow_front", t)
	var acc := Art.accent(style) if band_hint != "squeeze" else Art.warning(style)
	var n := centers.size()
	for l in lights:
		var ph := fposmod(t * 1.6 - float(l[1]) / float(n) * 1.5, 1.0)
		var k := clampf(1.0 - ph * 2.5, 0.0, 1.0)
		if k > 0.02:
			Art.fan(glow_front, l[0], 20.0, Art.a(acc.lightened(0.3), 0.6 * k), Art.a(acc, 0.0), 14)


func _on_register(cw: CollisionWorld) -> void:
	for q in left_quads:
		cw.add_solid(poly_shape(q), self, solid_bounce, vel())
	for q in right_quads:
		cw.add_solid(poly_shape(q), self, solid_bounce, vel())
