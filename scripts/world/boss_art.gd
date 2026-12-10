extends RefCounted
## Boss body art (owner: adventure/world agent). Static meshes built once per (world, style, quality) into
## MeshKit buffers, centred on (0, 0) with body radius R; boss.gd places them with a part transform.
## Dynamic bits (eyes, mouth, weak point, attacks) are painted by boss.gd every frame.

const MK := preload("res://scripts/world/mesh_kit.gd")
const Art := preload("res://scripts/world/obstacle_art.gd")

## Body palette per world: [main, light, dark, detail]
const PALETTE := {
	"w1": [Color("ff5c9a"), Color("ffb3d1"), Color("c2306b"), Color("ffd23f")],
	"w2": [Color("9b5cff"), Color("d2b8ff"), Color("5a2fb0"), Color("ff8ad8")],
	"w3": [Color("5fc947"), Color("bff59a"), Color("2c7a2a"), Color("ff4f6a")],
	"w4": [Color("2a1650"), Color("5a3fa0"), Color("120826"), Color("22e4ff")],
	"w5": [Color("5a3a34"), Color("8a6458"), Color("2a1612"), Color("ff7a1a")],
	"w6": [Color("1d0f47"), Color("4a3290"), Color("0a0420"), Color("ff9bf2")],
}


static func palette(world: String) -> Array:
	return PALETTE.get(world, PALETTE["w1"])


static func build(m: RefCounted, world: String, r: float, style: Dictionary) -> void:
	var p := palette(world)
	var main: Color = p[0]
	var light: Color = p[1]
	var dark: Color = p[2]
	var det: Color = p[3]
	var glow := Art.gflags(style)
	match world:
		"w1":
			_gummy(m, r, main, light, dark, det, glow)
		"w2":
			_kraken(m, r, main, light, dark, det, glow)
		"w3":
			_plant(m, r, main, light, dark, det, glow)
		"w4":
			_prism(m, r, main, light, dark, det, glow)
		"w5":
			_golem(m, r, main, light, dark, det, glow)
		_:
			_void(m, r, main, light, dark, det, glow)


static func _halo(m: RefCounted, r: float, c: Color, glow: int, k: float = 1.0) -> void:
	if Tuning.quality >= 1:
		m.set_fx(1.6, 0.0, glow)
		m.fan(Vector2.ZERO, r * 1.55, Art.a(c, 0.42 * k), Art.a(c, 0.0), 32)
		m.reset_fx()


static func _blob_body(m: RefCounted, pts: PackedVector2Array, light: Color, main: Color, dark: Color) -> void:
	m.convex(Art.shifted(pts, Vector2(0, 12)), Color(0, 0, 0, 0.22))
	m.gpoly(pts, Art.lgrad(pts, light.lerp(main, 0.35), dark))
	m.line(pts, dark.darkened(0.35), 3.0, true)


static func _gloss(m: RefCounted, r: float) -> void:
	m.convex(Art.ellipse_pts(Vector2(-r * 0.42, -r * 0.5), r * 0.32, r * 0.14, -0.6, 18), Color(1, 1, 1, 0.55))
	m.circle(Vector2(-r * 0.7, -r * 0.2), r * 0.06, Color(1, 1, 1, 0.6), 10)


# ---------------------------------------------------------------------------------------------- 1 King Gummy
static func _gummy(m: RefCounted, r: float, main: Color, light: Color, dark: Color, det: Color, glow: int) -> void:
	_halo(m, r, main.lightened(0.3), glow, 0.7)
	# ears
	for sx: float in [-1.0, 1.0]:
		var ec := Vector2(sx * r * 0.72, -r * 0.78)
		m.circle(ec + Vector2(0, 6), r * 0.3, Color(0, 0, 0, 0.18), 20)
		m.circle(ec, r * 0.3, main.darkened(0.08), 20)
		m.circle(ec, r * 0.17, light.lerp(main, 0.4), 16)
		m.line(Art.circle_pts(ec, r * 0.3, 20), dark.darkened(0.3), 2.5, true)
	var pts := PackedVector2Array()
	for i in 40:
		var a := TAU * float(i) / 40.0
		var rr := r * (1.0 + 0.05 * sin(a * 3.0)) * (1.08 if sin(a) > 0.0 else 1.0)
		pts.append(Vector2(cos(a) * rr * 1.12, sin(a) * rr * 0.95))
	_blob_body(m, pts, light, main, dark)
	# translucent belly + candy stripes on the cheeks
	m.convex(Art.ellipse_pts(Vector2(0, r * 0.42), r * 0.6, r * 0.36, 0.0, 22), Art.a(light, 0.55))
	for sx: float in [-1.0, 1.0]:
		m.convex(Art.ellipse_pts(Vector2(sx * r * 0.66, r * 0.12), r * 0.15, r * 0.09, 0.0, 14), Art.a(Color("ff8fb8"), 0.8))
	_gloss(m, r)
	# crown
	var cy := -r * 0.95
	var crown := PackedVector2Array([Vector2(-r * 0.5, cy + 10), Vector2(-r * 0.56, cy - r * 0.38), Vector2(-r * 0.26, cy - r * 0.12),
		Vector2(0, cy - r * 0.5), Vector2(r * 0.26, cy - r * 0.12), Vector2(r * 0.56, cy - r * 0.38), Vector2(r * 0.5, cy + 10)])
	m.poly(Art.shifted(crown, Vector2(0, 5)), Color(0, 0, 0, 0.2))
	m.poly(crown, det)
	m.line(crown, det.darkened(0.45), 3.0, true)
	m.rect(Rect2(-r * 0.5, cy - 4, r, 14), det.darkened(0.12))
	for i in 3:
		var gx := -r * 0.3 + float(i) * r * 0.3
		m.circle(Vector2(gx, cy + 3), 6.0, [Color("3fd8b4"), Color("ff4f7b"), Color("5ab8ff")][i], 10)
	for q in [Vector2(-r * 0.56, cy - r * 0.38), Vector2(0, cy - r * 0.5), Vector2(r * 0.56, cy - r * 0.38)]:
		m.circle(q, 7.0, det.lightened(0.35), 10)


# ---------------------------------------------------------------------------------------------- 2 Kraken Queen
static func _kraken(m: RefCounted, r: float, main: Color, light: Color, dark: Color, det: Color, glow: int) -> void:
	_halo(m, r, det, glow, 0.6)
	# tentacles (behind the head)
	for i in 6:
		var f := (float(i) + 0.5) / 6.0
		var x0 := lerpf(-r * 0.85, r * 0.85, f)
		var dir := 1.0 if x0 > 0.0 else -1.0
		var pts := PackedVector2Array()
		for k in 7:
			var u := float(k) / 6.0
			pts.append(Vector2(x0 + dir * u * r * 0.55 + sin(u * 4.0 + float(i)) * 12.0, r * 0.5 + u * r * 0.85))
		for k in range(pts.size() - 1):
			var w := lerpf(r * 0.17, r * 0.05, float(k) / 6.0)
			m.convex(Art.pill(pts[k], pts[k + 1], w, 5), main.darkened(0.1 + 0.03 * float(k)))
		for k in range(1, 6, 2):
			m.circle(pts[k] + Vector2(-dir * 4.0, 0), r * 0.035, light, 8)
	var head := Art.ellipse_pts(Vector2(0, -r * 0.08), r * 1.02, r * 1.0, 0.0, 40)
	_blob_body(m, head, light, main, dark)
	# spots
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 7:
		var a := rng.randf_range(-PI * 0.95, -PI * 0.05)
		var d := rng.randf_range(0.45, 0.85) * r
		m.circle(Vector2(cos(a) * d, sin(a) * d * 0.95 - r * 0.08), rng.randf_range(7.0, 14.0), Art.a(dark, 0.55), 12)
	_gloss(m, r)
	# tiara
	var ty := -r * 1.02
	for i in 5:
		var tx := -r * 0.36 + float(i) * r * 0.18
		var hh := r * (0.22 if i == 2 else 0.14)
		m.tri(Vector2(tx - 9, ty + 8), Vector2(tx + 9, ty + 8), Vector2(tx, ty - hh), det)
	m.circle(Vector2(0, ty - r * 0.06), 6.0, Color("7df9ff"), 10)


# ---------------------------------------------------------------------------------------------- 3 Chompzilla
static func _plant(m: RefCounted, r: float, main: Color, light: Color, dark: Color, det: Color, glow: int) -> void:
	_halo(m, r, Color("d4ff5e"), glow, 0.5)
	# petals
	for i in 9:
		var a := TAU * float(i) / 9.0 + 0.2
		var c := Vector2(cos(a), sin(a)) * r * 0.95
		var pts := Art.ellipse_pts(c, r * 0.42, r * 0.2, a, 16)
		m.convex(Art.shifted(pts, Vector2(0, 6)), Color(0, 0, 0, 0.16))
		m.gpoly(pts, Art.lgrad(pts, Color("9be36a"), Color("2f7a2e")))
		m.seg(c - Vector2(cos(a), sin(a)) * r * 0.3, c + Vector2(cos(a), sin(a)) * r * 0.32, Art.a(Color("1f5a24"), 0.6), 2.5)
	var body := Art.circle_pts(Vector2.ZERO, r * 0.98, 40)
	_blob_body(m, body, light, main, dark)
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	for i in 9:
		var a2 := rng.randf() * TAU
		var d := rng.randf_range(0.3, 0.82) * r
		m.circle(Vector2(cos(a2), sin(a2)) * d, rng.randf_range(5.0, 10.0), Art.a(Color("fff38a"), 0.75), 10)
	_gloss(m, r)
	# little sprout on top
	m.convex(Art.ellipse_pts(Vector2(-14, -r * 1.05), 22.0, 10.0, -0.5, 14), Color("8fe36a"))
	m.convex(Art.ellipse_pts(Vector2(16, -r * 1.08), 22.0, 10.0, 0.5, 14), Color("6fcf4a"))


# ---------------------------------------------------------------------------------------------- 4 DJ Prism
static func _prism(m: RefCounted, r: float, main: Color, light: Color, dark: Color, det: Color, glow: int) -> void:
	_halo(m, r, det, glow, 0.9)
	var oct := PackedVector2Array()
	for i in 8:
		var a := TAU * float(i) / 8.0 + PI / 8.0
		oct.append(Vector2(cos(a) * r * 1.05, sin(a) * r * 0.98))
	m.convex(Art.shifted(oct, Vector2(0, 12)), Color(0, 0, 0, 0.3))
	m.gpoly(oct, Art.vgrad(oct, light, dark))
	# facets
	var cols := [Color("ff3fd1"), Color("22e4ff"), Color("8b4dff"), Color("ffe94a")]
	for i in 8:
		var a0 := oct[i]
		var a1 := oct[(i + 1) % 8]
		var mid := (a0 + a1) * 0.5 * 0.55
		m.tri(a0 * 0.92, a1 * 0.92, mid, Art.a(cols[i % 4], 0.16))
		m.seg(a0 * 0.92, mid, Art.a(cols[i % 4], 0.5), 1.5)
	if Tuning.quality >= 1:
		m.set_fx(3.0, 0.0, glow)
		m.line(oct, Art.a(det, 0.6), 12.0, true)
		m.reset_fx()
	m.line(oct, det.lightened(0.3), 3.5, true)
	# headphones
	var band := PackedVector2Array()
	for i in 17:
		var a2 := PI + PI * float(i) / 16.0
		band.append(Vector2(cos(a2) * r * 1.12, sin(a2) * r * 1.12 - r * 0.05))
	m.line(band, Color("ff3fd1"), 12.0, false)
	m.line(band, Color("ff9ae8"), 4.0, false)
	for sx: float in [-1.0, 1.0]:
		var cup := Art.rrect(Rect2(sx * r * 1.1 - r * 0.16, -r * 0.3, r * 0.32, r * 0.52), r * 0.12, 4)
		m.gpoly(cup, Art.vgrad(cup, Color("ff6fd8"), Color("8a1f7a")))
		m.line(cup, Color("ffd0f4"), 2.5, true)


# ---------------------------------------------------------------------------------------------- 5 Magma Golem
static func _golem(m: RefCounted, r: float, main: Color, light: Color, dark: Color, det: Color, glow: int) -> void:
	_halo(m, r, det, glow, 0.8)
	# horns
	for sx: float in [-1.0, 1.0]:
		var horn := PackedVector2Array([Vector2(sx * r * 0.45, -r * 0.72), Vector2(sx * r * 0.95, -r * 1.35), Vector2(sx * r * 0.78, -r * 0.62)])
		m.convex(horn, Color("3a2420"))
		m.line(horn, Color("ffb02e"), 2.0, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 55
	var pts := PackedVector2Array()
	for i in 14:
		var a := TAU * float(i) / 14.0
		var rr := r * rng.randf_range(0.92, 1.1)
		pts.append(Vector2(cos(a) * rr * 1.1, sin(a) * rr))
	m.convex(Art.shifted(pts, Vector2(0, 12)), Color(0, 0, 0, 0.3))
	m.gpoly(pts, Art.lgrad(pts, light, dark))
	# glowing cracks
	if Tuning.quality >= 1:
		m.set_fx(2.4, 0.0, glow)
	for i in 6:
		var a0 := rng.randf() * TAU
		var p0 := Vector2(cos(a0), sin(a0)) * r * 0.95
		var p1 := p0 * 0.55 + Vector2(rng.randf_range(-20, 20), rng.randf_range(-20, 20))
		var p2 := p1 * 0.5 + Vector2(rng.randf_range(-14, 14), rng.randf_range(-14, 14))
		m.line(PackedVector2Array([p0, p1, p2]), Art.a(det, 0.9), 5.0, false)
		m.line(PackedVector2Array([p0, p1, p2]), Art.a(Color("ffe07a"), 0.9), 2.0, false)
	m.reset_fx()
	m.line(pts, Color("1a0a08"), 3.0, true)
	# rocky chunks
	for i in 5:
		var a3 := rng.randf() * TAU
		var c := Vector2(cos(a3), sin(a3)) * r * rng.randf_range(0.3, 0.75)
		m.convex(Art.circle_pts(c, rng.randf_range(8.0, 14.0), 6), Art.a(light.lightened(0.1), 0.5))


# ---------------------------------------------------------------------------------------------- 6 Void Eye
static func _void(m: RefCounted, r: float, main: Color, light: Color, dark: Color, det: Color, glow: int) -> void:
	_halo(m, r, Color("a24dff"), glow, 1.0)
	# orbit ring (back half)
	var ring_back := PackedVector2Array()
	var ring_front := PackedVector2Array()
	for i in 33:
		var a := PI * float(i) / 32.0
		ring_back.append(Vector2(cos(a + PI) * r * 1.5, sin(a + PI) * r * 0.32))
		ring_front.append(Vector2(cos(a) * r * 1.5, sin(a) * r * 0.32))
	m.line(ring_back, Art.a(det, 0.5), 6.0, false)
	var body := Art.circle_pts(Vector2.ZERO, r, 44)
	m.convex(Art.shifted(body, Vector2(0, 12)), Color(0, 0, 0, 0.3))
	m.gpoly(body, Art.lgrad(body, light, dark))
	m.line(body, Art.a(Color("c9a8ff"), 0.9), 3.0, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 66
	for i in 12:
		var a2 := rng.randf() * TAU
		var d := rng.randf_range(0.2, 0.9) * r
		m.sparkle(Vector2(cos(a2), sin(a2)) * d, rng.randf_range(3.0, 6.0), Art.a(Color.WHITE, 0.8), a2)
	m.line(ring_front, Art.a(det, 0.9), 6.0, false)
	m.line(ring_front, Art.a(Color.WHITE, 0.6), 2.0, false)
