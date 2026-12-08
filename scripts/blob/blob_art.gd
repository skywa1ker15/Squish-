extends RefCounted
## Procedural art helpers shared by the blob, its face and its trail.
## Small anti-aliased shape textures are rasterised once (SDF -> Image) and cached; drawing them with
## draw_texture_rect gives smooth edges at any scale (2D polygon fills are aliased in Godot).

const TEX_SIZE := 64
const DISC_SIZE := 128

static var _cache: Dictionary = {}

# ---- shared sprite atlas: every blob / face / trail shape in ONE texture so each system batches into one draw
const A_DISC := 0
const A_SOFT := 1
const A_RING := 2
const A_STAR := 3
const A_HEART := 4
const A_TWINKLE := 5
const A_FLAKE := 6
const A_BUBBLE := 7
const ATLAS_KINDS := ["disc", "soft", "ring", "star", "heart", "twinkle", "flake", "bubble"]
const ATLAS_SIZE := 256
## cell rects in pixels: disc gets a big cell (it is drawn largest), the rest 64 px cells. Shapes are rasterised
## into the cell minus a transparent pad so mip levels do not bleed between neighbours.
const ATLAS_CELLS := [Rect2(0, 0, 128, 128), Rect2(128, 0, 64, 64), Rect2(192, 0, 64, 64), Rect2(128, 64, 64, 64),
	Rect2(192, 64, 64, 64), Rect2(0, 128, 64, 64), Rect2(64, 128, 64, 64), Rect2(128, 128, 64, 64)]
static var _atlas: ImageTexture = null
static var _atlas_uv: Array[Rect2] = []


## The shared atlas texture (built once, mipmapped). Use atlas_uv(kind) for the UV rect of a shape.
static func atlas() -> ImageTexture:
	if _atlas != null:
		return _atlas
	var sz := ATLAS_SIZE
	var data := PackedByteArray()
	data.resize(sz * sz * 4)
	data.fill(255)
	for i in sz * sz:
		data[i * 4 + 3] = 0
	_atlas_uv.clear()
	for k in ATLAS_KINDS.size():
		var cell: Rect2 = ATLAS_CELLS[k]
		var pad := 6 if k == A_DISC else 4
		var x0 := int(cell.position.x) + pad
		var y0 := int(cell.position.y) + pad
		var n := int(cell.size.x) - pad * 2
		var half := n * 0.5
		var px := 1.0 / half
		var kind: String = ATLAS_KINDS[k]
		for y in n:
			var row := ((y0 + y) * sz + x0) * 4 + 3
			for x in n:
				var p := Vector2((x + 0.5 - half) / half, (y + 0.5 - half) / half)
				var a := clampf(_shape_alpha(kind, p, px), 0.0, 1.0)
				data[row + x * 4] = int(a * 255.0 + 0.5)
		_atlas_uv.append(Rect2(float(x0) / sz, float(y0) / sz, float(n) / sz, float(n) / sz))
	var img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	_atlas = ImageTexture.create_from_image(img)
	return _atlas


## UV rect (0..1) of an atlas shape (A_* constant).
static func atlas_uv(kind: int) -> Rect2:
	if _atlas == null:
		atlas()
	return _atlas_uv[kind]


## UV of a fully opaque white texel (centre of the disc) for untextured fills.
static func atlas_white() -> Vector2:
	return atlas_uv(A_DISC).get_center()


## kind: disc | soft | ring | star | heart | twinkle | flake | bubble
static func tex(kind: String) -> Texture2D:
	if _cache.has(kind):
		return _cache[kind]
	var size := DISC_SIZE if kind == "disc" else TEX_SIZE
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := size * 0.5
	var px := 1.0 / half   # one pixel in normalised units
	for y in size:
		for x in size:
			var p := Vector2((x + 0.5 - half) / half, (y + 0.5 - half) / half)   # -1..1
			var a := _shape_alpha(kind, p, px)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[kind] = t
	return t


static func _cov(d: float, px: float) -> float:
	## coverage of a signed distance (negative inside) with ~1.2 px smoothing
	return clampf(0.5 - d / (px * 1.2), 0.0, 1.0)


static func _shape_alpha(kind: String, p: Vector2, px: float) -> float:
	match kind:
		"disc":
			return _cov(p.length() - 0.96, px)
		"soft":
			var r := p.length()
			var k := clampf(1.0 - r, 0.0, 1.0)
			return k * k * (3.0 - 2.0 * k)
		"ring":
			return _cov(absf(p.length() - 0.84) - 0.1, px)
		"bubble":
			var r2 := p.length()
			var rim := _cov(absf(r2 - 0.86) - 0.08, px)
			var fill := _cov(r2 - 0.9, px) * 0.16
			var hl := _cov((p - Vector2(-0.38, -0.4)).length() - 0.17, px)
			return maxf(maxf(rim, fill), hl)
		"star":
			return _cov(sd_star(p * Vector2(1, -1) + Vector2(0, -0.05), 0.95, 0.45), px)
		"heart":
			return _cov(sd_heart(Vector2(p.x, -p.y) * 1.05 + Vector2(0, 0.55)), px)
		"twinkle":
			var f := sqrt(absf(p.x)) + sqrt(absf(p.y))
			var star4 := clampf((0.98 - f) / 0.07, 0.0, 1.0)
			var glow := clampf(1.0 - p.length() * 1.6, 0.0, 1.0)
			return maxf(star4, glow * glow * 0.6)
		"flake":
			var r3 := p.length()
			var ang := atan2(p.y, p.x)
			var sector := fposmod(ang + PI / 6.0, PI / 3.0) - PI / 6.0
			var q := Vector2(cos(sector), sin(sector)) * r3
			var arm := absf(q.y) - 0.07
			arm = maxf(arm, q.x - 0.92)
			var b := Vector2(q.x - 0.55, absf(q.y))
			var branch := absf(b.y - b.x * 0.9) - 0.06
			branch = maxf(branch, maxf(-b.x, b.x - 0.28))
			var hub := r3 - 0.18
			return _cov(minf(minf(arm, branch), hub), px)
	return 0.0


## iq's 5-point star SDF (y up). r outer radius, rf inner ratio.
static func sd_star(p: Vector2, r: float, rf: float) -> float:
	var k1 := Vector2(0.809016994375, -0.587785252292)
	var k2 := Vector2(-k1.x, k1.y)
	p.x = absf(p.x)
	p -= 2.0 * maxf(k1.dot(p), 0.0) * k1
	p -= 2.0 * maxf(k2.dot(p), 0.0) * k2
	p.x = absf(p.x)
	p.y -= r
	var ba := rf * Vector2(-k1.y, k1.x) - Vector2(0, 1)
	var h := clampf(p.dot(ba) / ba.dot(ba), 0.0, r)
	return (p - ba * h).length() * signf(p.y * ba.x - p.x * ba.y)


## iq's heart SDF (y up, tip at origin, ~1 tall).
static func sd_heart(p: Vector2) -> float:
	p.x = absf(p.x)
	if p.y + p.x > 1.0:
		return (p - Vector2(0.25, 0.75)).length() - sqrt(2.0) / 4.0
	var a := (p - Vector2(0.0, 1.0)).length_squared()
	var m := 0.5 * maxf(p.x + p.y, 0.0)
	var b := (p - Vector2(m, m)).length_squared()
	return sqrt(minf(a, b)) * signf(p.x - p.y)


## Draw a texture centred at pos with size (w,h), rotation and tint.
static func stamp(ci: CanvasItem, kind: String, pos: Vector2, size: Vector2, color: Color, rot: float = 0.0) -> void:
	var t := tex(kind)
	if rot == 0.0:
		ci.draw_texture_rect(t, Rect2(pos - size * 0.5, size), false, color)
	else:
		ci.draw_set_transform(pos, rot, Vector2.ONE)
		ci.draw_texture_rect(t, Rect2(-size * 0.5, size), false, color)
		ci.draw_set_transform_matrix(Transform2D.IDENTITY)


## Polygon points for a 5-point star (y down, point up).
static func star_points(c: Vector2, r_out: float, r_in: float, rot: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(10)
	for i in 10:
		var a := -PI * 0.5 + rot + i * PI / 5.0
		var r := r_out if i % 2 == 0 else r_in
		pts[i] = c + Vector2(cos(a), sin(a)) * r
	return pts


## Polygon points for a heart (y down, tip at bottom), width ~ 2*s.
static func heart_points(c: Vector2, s: float, segs: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(segs)
	for i in segs:
		var t := TAU * float(i) / float(segs)
		var x := 16.0 * pow(sin(t), 3)
		var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
		pts[i] = c + Vector2(x, -y - 2.5) * (s / 16.0)
	return pts


## Filled, anti-aliased polygon: aliased fill + thin AA rim of the same colour.
static func aa_polygon(ci: CanvasItem, pts: PackedVector2Array, color: Color, rim_w: float = 1.0) -> void:
	if pts.size() < 3:
		return
	ci.draw_colored_polygon(pts, color)
	var closed := pts.duplicate()
	closed.append(pts[0])
	ci.draw_polyline(closed, color, rim_w, true)


static func closed_line(ci: CanvasItem, pts: PackedVector2Array, color: Color, width: float) -> void:
	if pts.size() < 2:
		return
	var closed := pts.duplicate()
	closed.append(pts[0])
	ci.draw_polyline(closed, color, width, true)


## Ellipse polygon, optionally clipped by a top line y >= top_y + top_slope * (x - c.x)
## and a bottom line y <= bot_y (both in absolute coords). Use -INF / INF to disable.
static func ellipse_points(c: Vector2, rx: float, ry: float, segs: int = 26, top_y: float = -INF, top_slope: float = 0.0, bot_y: float = INF) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(segs)
	for i in segs:
		var a := TAU * float(i) / float(segs)
		pts[i] = c + Vector2(cos(a) * rx, sin(a) * ry)
	return clip_lids(pts, c.x, top_y, top_slope, bot_y)


## Clips a convex polygon to the region below the top line and above the bottom line (Sutherland-Hodgman).
static func clip_lids(pts: PackedVector2Array, cx: float, top_y: float, top_slope: float, bot_y: float) -> PackedVector2Array:
	if top_y > -INF:
		pts = _clip_half(pts, Vector2(cx, top_y), Vector2(-top_slope, 1.0))
	if bot_y < INF:
		pts = _clip_half(pts, Vector2(cx, bot_y), Vector2(0.0, -1.0))
	return pts


## Keeps the part of the polygon where (p - a) . n >= 0.
static func _clip_half(pts: PackedVector2Array, a: Vector2, n: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var m := pts.size()
	if m < 3:
		return out
	for i in m:
		var p := pts[i]
		var q := pts[(i + 1) % m]
		var dp := (p - a).dot(n)
		var dq := (q - a).dot(n)
		if dp >= 0.0:
			out.append(p)
		if (dp >= 0.0) != (dq >= 0.0):
			var t := dp / (dp - dq)
			var x := p.lerp(q, t)
			if out.is_empty() or out[out.size() - 1].distance_squared_to(x) > 0.0004:
				out.append(x)
	if out.size() >= 2 and out[0].distance_squared_to(out[out.size() - 1]) < 0.0004:
		out.resize(out.size() - 1)
	return out


## Quadratic curve points a -> b with control point ctrl.
static func quad_points(a: Vector2, ctrl: Vector2, b: Vector2, segs: int = 12) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(segs + 1)
	for i in segs + 1:
		var t := float(i) / float(segs)
		var u := 1.0 - t
		pts[i] = a * (u * u) + ctrl * (2.0 * u * t) + b * (t * t)
	return pts


static func shade(c: Color, v: float) -> Color:
	## v < 0 darkens (towards a deep, slightly saturated tone), v > 0 lightens
	if v < 0.0:
		var h := c.h
		var s := minf(1.0, c.s * (1.0 - v * 0.35) + 0.04)
		var val := c.v * (1.0 + v)
		return Color.from_hsv(h, s, val, c.a)
	return c.lerp(Color(1, 1, 1, c.a), v)
