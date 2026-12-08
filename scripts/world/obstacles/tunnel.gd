extends "res://scripts/world/obstacles/obstacle_base.gd"
## Long corridor carved through two solid masses. params: len (vertical length), w (channel width),
## centers (Array[float]: channel centre x from bottom (entry) to top (exit), evenly spaced).
## Perfect-squeeze support: get_slot_center_x() (entry centre), slot_center_at(screen_y), slot_y_range().

var len_ := 400.0
var w := 200.0
var centers: Array = []
var ys: PackedFloat32Array = PackedFloat32Array()
var left_quads: Array = []
var right_quads: Array = []
var skins: Array = []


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
	var avg := 0.0
	for i in n:
		ys[i] = len_ * 0.5 - len_ * float(i) / float(n - 1)
		avg += float(centers[i]) / float(n)
	pivot = Vector2(avg, 0)
	squish_axes = Vector2(0, 0.25)
	breathe = 0.01
	lean_amt = 0.0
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
	var m := Art.buf()
	for s in skins:
		Art.add_skin(m, s)
	# guide lights: a travelling pulse runs up the channel (GPU pulse with staggered phases)
	var acc := Art.accent(style) if band_hint != "squeeze" else Art.warning(style)
	for i in n:
		var c: float = centers[i]
		var ph := -float(i) / float(n) * 1.5 * TAU
		for side: float in [-1.0, 1.0]:
			var p := Vector2(c + side * (w * 0.5 + 9.0), ys[i])
			if Tuning.quality >= 1:
				m.set_fx(10.0, ph, Art.gflags(style))
				m.fan(p, 20.0, Art.a(acc.lightened(0.3), 0.55), Art.a(acc, 0.0), 12)
				m.reset_fx()
			m.circle(p + Vector2(0, 2), 6.5, Color(0, 0, 0, 0.22), 10)
			m.circle(p, 6.0, acc.darkened(0.45), 10)
			m.circle(p, 4.5, acc.darkened(0.15), 10)
			m.set_fx(10.0, ph, 0)
			m.circle(p, 4.5, Art.a(acc.darkened(0.15).lerp(Color.WHITE, 0.8), 0.9), 10)
			m.reset_fx()
			m.circle(p + Vector2(-1.5, -1.5), 1.6, Color(1, 1, 1, 0.8), 6)
	if band_hint == "squeeze":
		var wc := Art.warning(style)
		var c0: float = centers[0]
		for side: float in [-1.0, 1.0]:
			var c := Vector2(c0 + side * (w * 0.5 + 32.0), ys[0] + 30.0)
			m.set_fx(5.0, 0.0, 0)
			m.chevron(c, Vector2(-side, 0), 16.0, Art.a(wc, 0.95), 5.0)
			m.reset_fx()
	set_mesh(m)


## SCREEN-space x of the channel centre at its entry (bottom end); see slot_center_at() for any row.
func get_slot_center_x() -> float:
	return to_global(Vector2(float(centers[0]), 0)).x


## Screen x of the channel centre at screen row y (clamped to the tunnel).
func slot_center_at(screen_y: float) -> float:
	var ly := to_local(Vector2(0, screen_y)).y
	var n := centers.size()
	var f := clampf((len_ * 0.5 - ly) / len_, 0.0, 1.0) * float(n - 1)
	var i := mini(int(f), n - 2)
	return to_global(Vector2(lerpf(float(centers[i]), float(centers[i + 1]), f - float(i)), 0)).x


## SCREEN-space Vector2(top_y, bottom_y) of the channel band (top < bottom).
func slot_y_range() -> Vector2:
	return Vector2(to_global(Vector2(0, -len_ * 0.5)).y, to_global(Vector2(0, len_ * 0.5)).y)


func slot_width() -> float:
	return w


func _on_register(cw: CollisionWorld) -> void:
	var xf := get_global_transform()
	var v := vel()
	for q in left_quads:
		cw.add_solid(Geo.poly(xf * (q as PackedVector2Array)), self, solid_bounce, v)
	for q in right_quads:
		cw.add_solid(Geo.poly(xf * (q as PackedVector2Array)), self, solid_bounce, v)
