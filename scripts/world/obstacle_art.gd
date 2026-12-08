extends RefCounted
## Shared procedural art for obstacles (owner: world agent).
## Everything is accumulated into MeshKit triangle buffers (one draw call per buffer, see mesh_kit.gd) and drawn
## with the shared world shader material (alpha pulses, travelling glints and additive glows are evaluated on the
## GPU from per-vertex UV tags, so static art never needs a CPU redraw). Static solids are pre-built once into
## cached "skins"; animated hazards are built into cached meshes that are moved/rotated by node transforms.
## Every theme flavour is keyed by style.obstacle_style:
##   candy, bubble, neon, ocean, galaxy, jungle, crystal, sunset, aurora, lava.

const MK := preload("res://scripts/world/mesh_kit.gd")
const DARK_STYLES := ["neon", "galaxy", "lava", "aurora"]
const LIGHT_DIR := Vector2(-0.45, -0.89)
const SHADER_CODE := """
shader_type canvas_item;
render_mode blend_premul_alpha;
varying vec2 lp;
void vertex() {
	lp = VERTEX;
}
void fragment() {
	vec4 col = COLOR;
	float fl = floor(UV.y * 0.125 + 0.0001);
	float ph = UV.y - fl * 8.0;
	if (UV.x > 0.0) {
		col.a *= 0.55 + 0.45 * sin(TIME * UV.x + ph);
	}
	if (mod(fl, 4.0) >= 1.5) {
		float u = fract((lp.x + lp.y * 0.6) * 0.0011 - TIME * 0.13 + ph * 0.159);
		col.a *= smoothstep(0.0, 0.03, u) * (1.0 - smoothstep(0.03, 0.075, u));
	}
	col.rgb *= col.a;
	if (mod(fl, 2.0) >= 0.5) {
		col.a = 0.0;
	}
	COLOR = col;
}
"""

static var _mat: ShaderMaterial = null
static var _skin_cache: Dictionary = {}
static var _mesh_cache: Dictionary = {}


# ---------------------------------------------------------------------------------------------------------------
# Material / buffers
# ---------------------------------------------------------------------------------------------------------------

## The one material every world art canvas item uses (premultiplied alpha: normal + additive in one batch).
static func world_material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = SHADER_CODE
		_mat = ShaderMaterial.new()
		_mat.shader = sh
	return _mat


static func buf() -> RefCounted:
	return MK.new()


## Cached mesh by key (built once by `builder.call(m)`); cleared when it grows too large.
static func cached(key: Variant, builder: Callable) -> RefCounted:
	var h: int = hash(key)
	if _mesh_cache.has(h):
		return _mesh_cache[h]
	if _mesh_cache.size() > 300:
		_mesh_cache.clear()
	var m := MK.new()
	builder.call(m)
	_mesh_cache[h] = m
	return m


# ---------------------------------------------------------------------------------------------------------------
# Palette helpers
# ---------------------------------------------------------------------------------------------------------------

static func sid(style: Dictionary) -> String:
	return String(style.get("obstacle_style", "candy"))


static func col(style: Dictionary, key: String, fallback: Color) -> Color:
	var v: Variant = style.get(key, fallback)
	return v if v is Color else fallback


static func solid(style: Dictionary) -> Color:
	return col(style, "solid", Color("8fd3ff"))


static func solid_light(style: Dictionary) -> Color:
	return col(style, "solid_light", Color("d6f1ff"))


static func solid_dark(style: Dictionary) -> Color:
	return col(style, "solid_dark", Color("4a8fc9"))


static func hazard(style: Dictionary) -> Color:
	return col(style, "hazard", Color("ff4d6d"))


static func hazard_glow(style: Dictionary) -> Color:
	return col(style, "hazard_glow", Color("ffb3c1"))


## Colour for hazard halos: the soft glow colour on dark themes, the saturated hazard colour on light ones.
static func hglow(style: Dictionary) -> Color:
	if is_dark(style):
		return hazard_glow(style)
	return hazard(style).lerp(hazard_glow(style), 0.2)


static func warning(style: Dictionary) -> Color:
	return col(style, "warning", Color("ffd23f"))


static func accent(style: Dictionary) -> Color:
	var arr: Variant = style.get("droplet_colors", [])
	if arr is Array and (arr as Array).size() > 0 and (arr as Array)[0] is Color:
		return (arr as Array)[0]
	return Color("5ef2d0")


## True when glows should be additive (dark backgrounds / glowing themes).
static func is_dark(style: Dictionary) -> bool:
	if sid(style) in DARK_STYLES:
		return true
	var bt := col(style, "bg_top", Color.WHITE)
	var bb := col(style, "bg_bottom", Color.WHITE)
	return (bt.get_luminance() + bb.get_luminance()) * 0.5 < 0.3


## Glow flags for a style: additive on dark themes.
static func gflags(style: Dictionary) -> int:
	return MK.FX_ADD if is_dark(style) else 0


static func a(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * alpha)


static func pulse(t: float, speed: float = 3.0, ph: float = 0.0) -> float:
	return 0.5 + 0.5 * sin(t * speed + ph)


# ---------------------------------------------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------------------------------------------

static func rrect(r: Rect2, rad: float, seg: int = 5) -> PackedVector2Array:
	rad = clampf(rad, 0.0, minf(r.size.x, r.size.y) * 0.5)
	var pts := PackedVector2Array()
	if rad < 0.75:
		pts.append(r.position)
		pts.append(Vector2(r.end.x, r.position.y))
		pts.append(r.end)
		pts.append(Vector2(r.position.x, r.end.y))
		return pts
	var cs := [Vector2(r.end.x - rad, r.position.y + rad), Vector2(r.end.x - rad, r.end.y - rad),
		Vector2(r.position.x + rad, r.end.y - rad), Vector2(r.position.x + rad, r.position.y + rad)]
	for k in 4:
		var a0 := -PI * 0.5 + k * PI * 0.5
		for i in seg + 1:
			var ang := a0 + PI * 0.5 * float(i) / float(seg)
			pts.append((cs[k] as Vector2) + Vector2(cos(ang), sin(ang)) * rad)
	return pts


static func circle_pts(c: Vector2, r: float, n: int = 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(n)
	for i in n:
		var ang := TAU * float(i) / float(n)
		pts[i] = c + Vector2(cos(ang), sin(ang)) * r
	return pts


static func ellipse_pts(c: Vector2, rx: float, ry: float, rot: float = 0.0, n: int = 20) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(n)
	for i in n:
		var ang := TAU * float(i) / float(n)
		pts[i] = c + Vector2(cos(ang) * rx, sin(ang) * ry).rotated(rot)
	return pts


## Capsule outline around segment a-b.
static func pill(pa: Vector2, pb: Vector2, r: float, seg: int = 8) -> PackedVector2Array:
	var d := pb - pa
	var ang := d.angle() if d.length_squared() > 0.0001 else 0.0
	var pts := PackedVector2Array()
	for i in seg + 1:
		var t0 := ang - PI * 0.5 + PI * float(i) / float(seg)
		pts.append(pb + Vector2(cos(t0), sin(t0)) * r)
	for i in seg + 1:
		var t1 := ang + PI * 0.5 + PI * float(i) / float(seg)
		pts.append(pa + Vector2(cos(t1), sin(t1)) * r)
	return pts


static func shifted(pts: PackedVector2Array, off: Vector2) -> PackedVector2Array:
	var o := pts.duplicate()
	for i in o.size():
		o[i] += off
	return o


static func bounds_of(pts: PackedVector2Array) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


static func centroid(pts: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	return c / maxf(1.0, float(pts.size()))


static func closed(pts: PackedVector2Array) -> PackedVector2Array:
	var o := pts.duplicate()
	if o.size() > 0:
		o.append(o[0])
	return o


static func offset(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var res: Array = Geometry2D.offset_polygon(pts, d, Geometry2D.JOIN_MITER)
	var best := PackedVector2Array()
	var best_area := -1.0
	for p in res:
		var pp: PackedVector2Array = p
		if Geometry2D.is_polygon_clockwise(pp) != Geometry2D.is_polygon_clockwise(pts) and res.size() > 1:
			continue
		var br := bounds_of(pp)
		var ar := br.size.x * br.size.y
		if ar > best_area:
			best_area = ar
			best = pp
	return best


## Round every corner of a simple polygon with a small fillet (cheap, low vertex count).
static func fillet(pts: PackedVector2Array, rad: float, seg: int = 3) -> PackedVector2Array:
	var n := pts.size()
	if n < 3 or rad <= 0.5:
		return pts
	var out := PackedVector2Array()
	for i in n:
		var p := pts[i]
		var prev := pts[(i - 1 + n) % n]
		var nxt := pts[(i + 1) % n]
		var d0 := prev - p
		var d1 := nxt - p
		var l0 := d0.length()
		var l1 := d1.length()
		if l0 < 0.01 or l1 < 0.01:
			continue
		var r := minf(rad, minf(l0, l1) * 0.45)
		var a0 := p + d0 / l0 * r
		var a1 := p + d1 / l1 * r
		for k in seg + 1:
			var f := float(k) / float(seg)
			# quadratic bezier a0 -> p -> a1
			out.append(a0.lerp(p, f).lerp(p.lerp(a1, f), f))
	return out


static func clip(poly: PackedVector2Array, mask: PackedVector2Array) -> Array:
	if poly.size() < 3 or mask.size() < 3:
		return []
	var out: Array = []
	for p in Geometry2D.intersect_polygons(poly, mask):
		var pp: PackedVector2Array = p
		if pp.size() >= 3:
			out.append(pp)
	return out


static func clip_line(line: PackedVector2Array, mask: PackedVector2Array) -> Array:
	if line.size() < 2 or mask.size() < 3:
		return []
	return Geometry2D.intersect_polyline_with_polygon(line, mask)


static func vgrad(pts: PackedVector2Array, c_top: Color, c_bot: Color, y0: float = INF, y1: float = INF) -> PackedColorArray:
	if y0 == INF:
		var b := bounds_of(pts)
		y0 = b.position.y
		y1 = b.end.y
	var cols := PackedColorArray()
	cols.resize(pts.size())
	var span := maxf(1.0, y1 - y0)
	for i in pts.size():
		cols[i] = c_top.lerp(c_bot, clampf((pts[i].y - y0) / span, 0.0, 1.0))
	return cols


## Gradient along the light direction (top-left light).
static func lgrad(pts: PackedVector2Array, c_lit: Color, c_shade: Color) -> PackedColorArray:
	var lo := INF
	var hi := -INF
	for p in pts:
		var d := p.dot(-LIGHT_DIR)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	var cols := PackedColorArray()
	cols.resize(pts.size())
	var span := maxf(1.0, hi - lo)
	for i in pts.size():
		cols[i] = c_lit.lerp(c_shade, clampf((pts[i].dot(-LIGHT_DIR) - lo) / span, 0.0, 1.0))
	return cols


# ---------------------------------------------------------------------------------------------------------------
# Skins (pre-built static art)
# ---------------------------------------------------------------------------------------------------------------

static func _apply_extra(m: RefCounted, extra: Dictionary) -> bool:
	if extra.has("pulse"):
		m.set_fx(float(extra.pulse), float(extra.get("ph", 0.0)), int(extra.get("flags", 0)))
		return true
	if extra.has("flags"):
		m.set_fx(0.0, 0.0, int(extra.flags))
		return true
	return false


static func _poly(m: RefCounted, pts: PackedVector2Array, c: Color, extra: Dictionary = {}) -> void:
	if pts.size() < 3:
		return
	var fxd := _apply_extra(m, extra)
	m.poly(pts, c)
	if fxd:
		m.reset_fx()


static func _gpoly(m: RefCounted, pts: PackedVector2Array, cols: PackedColorArray) -> void:
	if pts.size() < 3:
		return
	m.gpoly(pts, cols)


static func _line(m: RefCounted, pts: PackedVector2Array, c: Color, w: float, extra: Dictionary = {}) -> void:
	if pts.size() < 2:
		return
	var fxd := _apply_extra(m, extra)
	var n := pts.size()
	if n >= 4 and pts[0].distance_squared_to(pts[n - 1]) < 0.01:
		m.line(pts, c, w, true)
	else:
		m.line(pts, c, w, false)
	if fxd:
		m.reset_fx()


static func _cline(m: RefCounted, pts: PackedVector2Array, cols: PackedColorArray, w: float) -> void:
	if pts.size() < 2:
		return
	m.cline(pts, cols, w, false)


static func _fan(m: RefCounted, c: Vector2, r: float, c_in: Color, c_out: Color, extra: Dictionary = {}) -> void:
	var fxd := _apply_extra(m, extra)
	m.fan(c, r, c_in, c_out, 20)
	if fxd:
		m.reset_fx()


## Skin = {"body": MeshKit, "glow_back": MeshKit, "glow_front": MeshKit} (+ merged meshes cached per quality).
static func empty_skin(dark: bool = false) -> Dictionary:
	var gb := MK.new()
	var gf := MK.new()
	if dark:
		gb.set_base_flags(MK.FX_ADD)
		gf.set_base_flags(MK.FX_ADD)
	return {"body": MK.new(), "glow_back": gb, "glow_front": gf}


## One merged mesh (glow_back + body + glow_front) for the current quality tier; cached inside the skin.
static func solid_mesh(skin: Dictionary) -> RefCounted:
	var q := Tuning.quality
	var key := "_m%d" % q
	if skin.has(key):
		return skin[key]
	var m := MK.new()
	if q >= 1:
		m.append(skin.glow_back)
	m.append(skin.body)
	if q >= 1:
		m.append(skin.glow_front)
	skin[key] = m
	return m


## Append a skin (all layers for the current quality) into `m`, translated by `off`.
static func add_skin(m: RefCounted, skin: Dictionary, off: Vector2 = Vector2.ZERO, rot: float = 0.0) -> void:
	if skin.is_empty():
		return
	var src: RefCounted = solid_mesh(skin)
	if off == Vector2.ZERO and rot == 0.0:
		m.append(src)
	else:
		m.append(src, Transform2D(rot, off))


## Compatibility: submit one skin layer directly to a canvas item.
static func draw_skin(ci: CanvasItem, skin: Dictionary, layer: String, _t: float = 0.0, off: Vector2 = Vector2.ZERO, rot: float = 0.0, _alpha: float = 1.0) -> void:
	if skin.is_empty() or not skin.has(layer):
		return
	var transformed := off != Vector2.ZERO or rot != 0.0
	if transformed:
		ci.draw_set_transform(off, rot, Vector2.ONE)
	(skin[layer] as RefCounted).draw(ci)
	if transformed:
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Build a soft, safe-looking solid with the theme's flavour. `pts` = outline polygon (local coords).
## opts: "bevel" (px), "deco" (bool, flavour decorations; default true), "rim_only_top" (bool).
static func build_solid(pts: PackedVector2Array, style: Dictionary, seed_v: int, opts: Dictionary = {}) -> Dictionary:
	var key := hash([sid(style), solid(style), solid_dark(style), warning(style), pts, posmod(seed_v, 4), opts])
	if _skin_cache.has(key):
		return _skin_cache[key]
	if _skin_cache.size() > 400:
		_skin_cache.clear()
	var sk := _build_solid(pts, style, posmod(seed_v, 4) * 7919 + 17, opts)
	_skin_cache[key] = sk
	return sk


static func _build_solid(pts: PackedVector2Array, style: Dictionary, seed_v: int, opts: Dictionary) -> Dictionary:
	var sk := empty_skin(is_dark(style))
	if pts.size() < 3:
		return sk
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var b := bounds_of(pts)
	var minside := minf(b.size.x, b.size.y)
	var bevel: float = opts.get("bevel", clampf(minside * 0.14, 4.0, 10.0))
	var deco: bool = opts.get("deco", true)
	var c := solid(style)
	var cl := solid_light(style)
	var cd := solid_dark(style)
	var body: RefCounted = sk.body
	var s := sid(style)
	var shadow_a := 0.2 if not is_dark(style) else 0.35
	_poly(body, shifted(pts, Vector2(0, bevel * 0.9 + 2.0)), Color(cd.darkened(0.55), shadow_a))
	var inner := offset(pts, -1.5)
	if inner.size() < 3:
		inner = pts
	var face := _face(inner, bevel)
	match s:
		"bubble":
			_gpoly(body, pts, vgrad(pts, a(cl, 0.62), a(c, 0.78)))
			if face.size() >= 3:
				_gpoly(body, face, vgrad(face, a(cl.lightened(0.3), 0.35), a(c, 0.1)))
			var rim := offset(pts, -minf(5.0, minside * 0.12))
			if rim.size() >= 3:
				_line(body, closed(rim), Color(1, 1, 1, 0.38), 3.0)
				_sheen(body, rim, b)
			_gloss(body, face if face.size() >= 3 else pts, b, 0.75)
			_specks(body, rng, face if face.size() >= 3 else pts, b, 2, Color(1, 1, 1, 0.85), 2.0, 3.5)
			_line(body, closed(pts), Color(1, 1, 1, 0.9), 2.5)
			_line(sk.glow_back, closed(pts), a(cl, 0.25), 9.0)
		"neon":
			var fill := cd.darkened(0.72)
			_gpoly(body, pts, vgrad(pts, Color(fill.lightened(0.08), 0.94), Color(fill.darkened(0.3), 0.94)))
			if deco:
				var y := b.position.y + 14.0
				while y < b.end.y - 6.0:
					for seg in clip_line(PackedVector2Array([Vector2(b.position.x - 4, y), Vector2(b.end.x + 4, y)]), offset(pts, -5.0)):
						_line(body, seg, a(c, 0.16), 1.5)
					y += 16.0
			var inr := offset(pts, -5.0)
			if inr.size() >= 3:
				_line(body, closed(inr), a(c, 0.45), 1.5)
			_line(body, closed(pts), cl.lightened(0.25), 3.0)
			_line(sk.glow_back, closed(pts), a(c, 0.55), 12.0, {"pulse": 2.2, "ph": rng.randf() * TAU})
			_line(sk.glow_back, closed(pts), a(c, 0.18), 26.0)
			_line(sk.glow_front, closed(pts), a(cl, 0.35), 6.0, {"pulse": 2.2, "ph": rng.randf() * TAU})
		"ocean":
			_gpoly(body, pts, vgrad(pts, cd, cd.darkened(0.22)))
			if face.size() >= 3:
				_gpoly(body, face, lgrad(face, cl, c))
				if deco:
					_spots(body, rng, face, b, cd, cl)
					for i in 2:
						var yy := b.position.y + 10.0 + i * 12.0
						var wl := PackedVector2Array()
						var x := b.position.x - 10.0
						var ph := rng.randf() * TAU
						while x <= b.end.x + 10.0:
							wl.append(Vector2(x, yy + sin(x * 0.07 + ph) * 3.5))
							x += 10.0
						for seg in clip_line(wl, offset(face, -3.0)):
							_line(body, seg, Color(1, 1, 1, 0.42), 2.0, {"pulse": 1.6 + i * 0.7, "ph": ph})
				_gloss(body, face, b, 0.4)
			if deco:
				_tufts(body, rng, pts, b, c.lerp(Color("4fd1a5"), 0.55))
			_line(body, closed(pts), cd.darkened(0.35), 2.0)
		"galaxy":
			var rock := _rocky(pts, rng, minf(5.0, minside * 0.12))
			_gpoly(body, rock, vgrad(rock, cd.lightened(0.05), cd.darkened(0.35)))
			var rface := _face(offset(rock, -1.5), bevel)
			if rface.size() >= 3:
				_gpoly(body, rface, lgrad(rface, c.lerp(cl, 0.25), c.darkened(0.3)))
				if deco:
					_craters(body, rng, rface, b, cd, cl)
					_specks(body, rng, rface, b, int(clampf(b.size.x * b.size.y / 900.0, 3, 26)), a(cl.lightened(0.5), 0.85), 0.8, 1.8)
			_line(body, closed(rock), cl.lightened(0.2), 1.8)
			_line(sk.glow_back, closed(rock), a(cl, 0.35), 10.0, {"pulse": 1.3, "ph": rng.randf() * TAU})
		"jungle":
			_gpoly(body, pts, vgrad(pts, cd, cd.darkened(0.25)))
			if face.size() >= 3:
				_gpoly(body, face, vgrad(face, c.lightened(0.08), c.darkened(0.08)))
				if deco:
					_grain(body, rng, face, b, cd)
				_gloss(body, face, b, 0.22)
			_line(body, closed(pts), cd.darkened(0.45), 2.2)
			if deco:
				_leaves(body, rng, pts, b, c)
		"crystal":
			_facets(body, pts, b, c, cl, cd)
			if deco:
				_line(body, PackedVector2Array([b.position + Vector2(b.size.x * 0.18, b.size.y * 0.25), b.position + Vector2(b.size.x * 0.32, b.size.y * 0.12)]), Color(1, 1, 1, 0.75), 2.0)
			_line(body, closed(pts), cl.lightened(0.45), 1.8)
			_line(sk.glow_back, closed(pts), a(cl, 0.22), 8.0)
		"sunset":
			var sil := cd.darkened(0.35)
			_gpoly(body, pts, vgrad(pts, sil.lerp(c, 0.25), sil.darkened(0.25)))
			if face.size() >= 3 and deco:
				_gpoly(body, face, vgrad(face, a(c, 0.35), a(sil, 0.0)))
			var rim := _top_edges(pts)
			for seg in rim:
				_line(body, seg, cl.lightened(0.35), 3.0)
				_line(sk.glow_back, seg, a(warning(style).lerp(cl, 0.4), 0.45), 12.0)
			if deco:
				_specks(body, rng, offset(pts, -6.0), b, 3, a(cl, 0.5), 1.0, 2.0)
			_line(body, closed(pts), sil.darkened(0.4), 1.8)
		"aurora":
			_gpoly(body, pts, vgrad(pts, a(cl, 0.95), a(c, 0.92)))
			if face.size() >= 3:
				_gpoly(body, face, lgrad(face, a(Color.WHITE, 0.45), a(c, 0.05)))
				if deco:
					_cracks(body, rng, face, b, Color(1, 1, 1, 0.45), 1.4, 2)
			if deco:
				_frost(body, rng, pts, b)
				_icicles(body, rng, pts, b, cl)
			_line(body, closed(pts), Color(1, 1, 1, 0.85), 2.0)
			_line(sk.glow_back, closed(pts), a(cl, 0.3), 10.0, {"pulse": 1.1, "ph": rng.randf() * TAU})
		"lava":
			var obs := cd.darkened(0.78)
			_gpoly(body, pts, vgrad(pts, obs.lightened(0.06), obs.darkened(0.5)))
			if face.size() >= 3:
				_gpoly(body, face, lgrad(face, obs.lerp(c, 0.22), obs))
				if deco:
					var hot := warning(style)
					var hz := hazard(style)
					var crack_lines := _crack_paths(rng, face, b, int(clampf(b.size.x * b.size.y / 9000.0, 1, 6)))
					for seg in crack_lines:
						_line(sk.glow_front, seg, a(hz, 0.55), 9.0, {"pulse": 2.0, "ph": rng.randf() * TAU})
						_line(body, seg, hot.lerp(hz, 0.3), 2.6)
						_line(body, seg, hot.lightened(0.5), 1.0)
				_gloss(body, face, b, 0.16)
			_line(body, closed(pts), Color(0, 0, 0, 0.85), 2.0)
			for seg in _bottom_edges(pts):
				_line(sk.glow_back, seg, a(hazard(style), 0.35), 10.0, {"pulse": 1.5})
		_:
			# candy (default)
			_gpoly(body, pts, vgrad(pts, cd.lightened(0.05), cd.darkened(0.2)))
			if face.size() >= 3:
				_gpoly(body, face, vgrad(face, cl, c))
				if deco:
					_stripes(body, face, b, Color(1, 1, 1, 0.2))
				_gloss(body, face, b, 0.6)
				_specks(body, rng, face, b, 1, Color(1, 1, 1, 0.8), 2.0, 3.0)
			_line(body, closed(pts), cd.darkened(0.3), 2.5)
	# glint running along the lit (top) edges
	if deco:
		for seg in _top_edges(pts):
			_line(body, seg, Color(1, 1, 1, 0.9), 3.0, {"flags": MK.FX_GLINT})
	return sk


## Face = polygon minus a bottom bevel band (3D "lip" look).
static func _face(pts: PackedVector2Array, bevel: float) -> PackedVector2Array:
	if pts.size() < 3:
		return PackedVector2Array()
	var res := clip(pts, shifted(pts, Vector2(0, -bevel)))
	var best := PackedVector2Array()
	var best_n := 0.0
	for p in res:
		var pp: PackedVector2Array = p
		var br := bounds_of(pp)
		if br.size.x * br.size.y > best_n:
			best_n = br.size.x * br.size.y
			best = pp
	return best


static func _gloss(body: RefCounted, face: PackedVector2Array, b: Rect2, strength: float) -> void:
	var fb := bounds_of(face)
	var gh := clampf(fb.size.y * 0.22, 4.0, 14.0)
	var gw := clampf(fb.size.x * 0.55, 10.0, 220.0)
	var gr := Rect2(fb.position + Vector2(minf(14.0, fb.size.x * 0.12), minf(5.0, fb.size.y * 0.12)), Vector2(gw, gh))
	var g := rrect(gr, gh * 0.5, 4)
	for p in clip(g, offset(face, -2.0)):
		_gpoly(body, p, vgrad(p, Color(1, 1, 1, strength), Color(1, 1, 1, strength * 0.15)))
		# travelling glint over the gloss (visible only while the shader's sweep passes)
		body.set_fx(0.0, 0.0, MK.FX_GLINT)
		body.poly(p, Color(1, 1, 1, minf(1.0, strength + 0.35)))
		body.reset_fx()
	# small round glint
	var dot_c := gr.position + Vector2(gw + gh * 0.9, gh * 0.5)
	if Geometry2D.is_point_in_polygon(dot_c, face) and fb.size.y > 26.0:
		_poly(body, circle_pts(dot_c, gh * 0.32, 10), Color(1, 1, 1, strength * 0.9))


static func _stripes(body: RefCounted, face: PackedVector2Array, b: Rect2, c: Color) -> void:
	var step := 46.0
	var sw := 16.0
	var x := b.position.x - b.size.y - step
	while x < b.end.x + step:
		var band := PackedVector2Array([Vector2(x, b.end.y + 2), Vector2(x + sw, b.end.y + 2),
			Vector2(x + sw + b.size.y + 4, b.position.y - 2), Vector2(x + b.size.y + 4, b.position.y - 2)])
		for p in clip(band, face):
			_poly(body, p, c)
		x += step


static func _specks(body: RefCounted, rng: RandomNumberGenerator, face: PackedVector2Array, b: Rect2, n: int, c: Color, r0: float, r1: float) -> void:
	var tries := 0
	var placed := 0
	while placed < n and tries < n * 8:
		tries += 1
		var p := Vector2(rng.randf_range(b.position.x + 6, b.end.x - 6), rng.randf_range(b.position.y + 6, b.end.y - 6))
		var r := rng.randf_range(r0, r1)
		if Geometry2D.is_point_in_polygon(p, face):
			_poly(body, circle_pts(p, r, 8), c)
			placed += 1


static func _sheen(body: RefCounted, rim: PackedVector2Array, b: Rect2) -> void:
	var cen := b.get_center()
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var hues := [0.92, 0.12, 0.5, 0.62]
	var sel := PackedVector2Array()
	for p in rim:
		if p.y < cen.y - b.size.y * 0.05 and p.x < cen.x + b.size.x * 0.15:
			sel.append(p)
	if sel.size() < 3:
		return
	for i in sel.size():
		var f := float(i) / float(sel.size() - 1)
		var h: float = lerpf(hues[0], hues[3], f)
		pts.append(sel[i] + (cen - sel[i]).normalized() * 3.0)
		cols.append(Color.from_hsv(fposmod(h, 1.0), 0.45, 1.0, 0.55 * sin(f * PI)))
	_cline(body, pts, cols, 4.0)


static func _spots(body: RefCounted, rng: RandomNumberGenerator, face: PackedVector2Array, b: Rect2, cd: Color, cl: Color) -> void:
	var n := int(clampf(b.size.x * b.size.y / 2500.0, 2, 10))
	for i in n:
		var p := Vector2(rng.randf_range(b.position.x, b.end.x), rng.randf_range(b.position.y + b.size.y * 0.3, b.end.y))
		var r := rng.randf_range(2.5, 7.0)
		for q in clip(ellipse_pts(p, r * 1.3, r, 0.0, 12), face):
			_poly(body, q, a(cd, 0.35))
		for q in clip(ellipse_pts(p + Vector2(-1, -1.2), r * 0.6, r * 0.4, 0.0, 10), face):
			_poly(body, q, a(cl, 0.35))


static func _tufts(body: RefCounted, rng: RandomNumberGenerator, pts: PackedVector2Array, b: Rect2, moss: Color) -> void:
	for seg in _top_edges(pts):
		var s: PackedVector2Array = seg
		if s.size() < 2:
			continue
		var L := 0.0
		for i in s.size() - 1:
			L += s[i].distance_to(s[i + 1])
		var n := int(L / 70.0)
		for k in n:
			var f := (float(k) + rng.randf_range(0.25, 0.75)) / float(maxi(1, n))
			var p := _along(s, f)
			var r := rng.randf_range(5.0, 8.0)
			_poly(body, circle_pts(p + Vector2(-r * 0.7, 1), r * 0.8, 10), moss.darkened(0.15))
			_poly(body, circle_pts(p + Vector2(r * 0.6, 0), r * 0.9, 10), moss)
			_poly(body, circle_pts(p + Vector2(0, -r * 0.5), r, 10), moss.lightened(0.12))
			_poly(body, circle_pts(p + Vector2(-r * 0.3, -r * 0.9), r * 0.3, 8), Color(1, 1, 1, 0.45))


static func _along(s: PackedVector2Array, f: float) -> Vector2:
	var total := 0.0
	for i in s.size() - 1:
		total += s[i].distance_to(s[i + 1])
	var target := total * clampf(f, 0.0, 1.0)
	for i in s.size() - 1:
		var d := s[i].distance_to(s[i + 1])
		if target <= d:
			return s[i].lerp(s[i + 1], target / maxf(0.001, d))
		target -= d
	return s[s.size() - 1]


## Polylines of edges facing up (normal.y < -0.5).
static func _top_edges(pts: PackedVector2Array) -> Array:
	return _edges_facing(pts, Vector2.UP, 0.55)


static func _bottom_edges(pts: PackedVector2Array) -> Array:
	return _edges_facing(pts, Vector2.DOWN, 0.55)


static func _edges_facing(pts: PackedVector2Array, dir: Vector2, thr: float) -> Array:
	var out: Array = []
	var cur := PackedVector2Array()
	var cw := Geometry2D.is_polygon_clockwise(pts)
	var n := pts.size()
	for i in n:
		var p0 := pts[i]
		var p1 := pts[(i + 1) % n]
		var e := p1 - p0
		if e.length_squared() < 0.001:
			continue
		var nrm := Vector2(e.y, -e.x).normalized()
		if cw:
			nrm = -nrm
		if nrm.dot(dir) > thr:
			if cur.is_empty():
				cur.append(p0)
			cur.append(p1)
		elif not cur.is_empty():
			out.append(cur)
			cur = PackedVector2Array()
	if not cur.is_empty():
		out.append(cur)
	return out


static func _rocky(pts: PackedVector2Array, rng: RandomNumberGenerator, amp: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cen := centroid(pts)
	var n := pts.size()
	for i in n:
		var p0 := pts[i]
		var p1 := pts[(i + 1) % n]
		var L := p0.distance_to(p1)
		var steps := maxi(1, int(L / 16.0))
		for k in steps:
			var p := p0.lerp(p1, float(k) / float(steps))
			var inward := (cen - p).normalized()
			out.append(p + inward * rng.randf_range(0.0, amp))
	return out


static func _craters(body: RefCounted, rng: RandomNumberGenerator, face: PackedVector2Array, b: Rect2, cd: Color, cl: Color) -> void:
	var n := int(clampf(b.size.x * b.size.y / 5000.0, 1, 7))
	for i in n:
		var r := rng.randf_range(4.0, minf(14.0, minf(b.size.x, b.size.y) * 0.22))
		var p := Vector2(rng.randf_range(b.position.x + r, b.end.x - r), rng.randf_range(b.position.y + r, b.end.y - r))
		if not Geometry2D.is_point_in_polygon(p, face):
			continue
		for q in clip(ellipse_pts(p + Vector2(0.8, 1.2), r, r * 0.75, 0.0, 14), face):
			_poly(body, q, a(cl, 0.3))
		for q in clip(ellipse_pts(p, r, r * 0.75, 0.0, 14), face):
			_poly(body, q, a(cd.darkened(0.3), 0.55))


static func _grain(body: RefCounted, rng: RandomNumberGenerator, face: PackedVector2Array, b: Rect2, cd: Color) -> void:
	var y := b.position.y + 9.0
	while y < b.end.y - 4.0:
		var ln := PackedVector2Array()
		var ph := rng.randf() * TAU
		var x := b.position.x - 4.0
		while x <= b.end.x + 4.0:
			ln.append(Vector2(x, y + sin(x * 0.045 + ph) * 2.2))
			x += 12.0
		for seg in clip_line(ln, face):
			_line(body, seg, a(cd, 0.38), 1.4)
		y += rng.randf_range(9.0, 15.0)
	# plank seams
	if b.size.x > 150.0:
		var sx := b.position.x + rng.randf_range(70.0, 110.0)
		while sx < b.end.x - 40.0:
			for seg in clip_line(PackedVector2Array([Vector2(sx, b.position.y), Vector2(sx, b.end.y)]), face):
				_line(body, seg, a(cd.darkened(0.2), 0.6), 2.0)
				var sg: PackedVector2Array = seg
				if sg.size() >= 2:
					_poly(body, circle_pts(sg[0] + Vector2(-6, 8), 2.0, 8), a(cd.darkened(0.4), 0.8))
			sx += rng.randf_range(90.0, 140.0)
	# knots
	var n := int(clampf(b.size.x * b.size.y / 9000.0, 1, 4))
	for i in n:
		var p := Vector2(rng.randf_range(b.position.x + 12, b.end.x - 12), rng.randf_range(b.position.y + 10, b.end.y - 8))
		for q in clip(ellipse_pts(p, 6.0, 3.2, 0.0, 12), face):
			_poly(body, q, a(cd, 0.55))


static func _leaves(body: RefCounted, rng: RandomNumberGenerator, pts: PackedVector2Array, b: Rect2, c: Color) -> void:
	var leaf := Color.from_hsv(0.3, 0.62, 0.62).lerp(c, 0.15)
	for seg in _top_edges(pts):
		var s: PackedVector2Array = seg
		var L := 0.0
		for i in s.size() - 1:
			L += s[i].distance_to(s[i + 1])
		if L < 30.0:
			continue
		var n := maxi(1, int(L / 120.0))
		for k in n:
			var p := _along(s, (float(k) + rng.randf_range(0.3, 0.7)) / float(n))
			for j in 3:
				var ang := -PI * 0.5 + (float(j) - 1.0) * 0.75 + rng.randf_range(-0.2, 0.2)
				var lc := leaf.lightened(0.1 * float(j))
				var tip := p + Vector2(cos(ang), sin(ang)) * rng.randf_range(13.0, 19.0)
				var mid := (p + tip) * 0.5
				var nrm := (tip - p).normalized().orthogonal() * 5.5
				var lp := PackedVector2Array([p, mid + nrm, tip, mid - nrm])
				_poly(body, lp, lc)
				_line(body, PackedVector2Array([p, tip]), lc.darkened(0.3), 1.2)


static func _facets(body: RefCounted, pts: PackedVector2Array, b: Rect2, c: Color, cl: Color, cd: Color) -> void:
	var inset := clampf(minf(b.size.x, b.size.y) * 0.22, 5.0, 16.0)
	var inner := PackedVector2Array()
	var cen := centroid(pts)
	var n := pts.size()
	# simplify for facets: sample every k-th point of rounded outline
	var step := maxi(1, n / 12)
	var outer := PackedVector2Array()
	for i in range(0, n, step):
		outer.append(pts[i])
	var m := outer.size()
	for i in m:
		var p := outer[i]
		var d := cen - p
		var sx := clampf(inset / maxf(1.0, absf(d.x)), 0.0, 0.9)
		var sy := clampf(inset / maxf(1.0, absf(d.y)), 0.0, 0.9)
		inner.append(p + Vector2(d.x * sx, d.y * sy))
	_poly(body, pts, cd)
	for i in m:
		var j := (i + 1) % m
		var q := PackedVector2Array([outer[i], outer[j], inner[j], inner[i]])
		var e := outer[j] - outer[i]
		var nrm := Vector2(e.y, -e.x).normalized()
		if Geometry2D.is_polygon_clockwise(outer):
			nrm = -nrm
		var lit := clampf(nrm.dot(-LIGHT_DIR) * 0.5 + 0.5, 0.0, 1.0)
		var fc := cd.lerp(cl.lightened(0.25), lit)
		if Geometry2D.triangulate_polygon(q).size() > 0:
			_poly(body, q, fc)
			_line(body, PackedVector2Array([outer[i], inner[i]]), a(cl.lightened(0.5), 0.45), 1.0)
	if inner.size() >= 3 and Geometry2D.triangulate_polygon(inner).size() > 0:
		_gpoly(body, inner, lgrad(inner, cl.lerp(c, 0.25), c.darkened(0.12)))
		var ib := bounds_of(inner)
		# table facets: two diagonal planes
		var diag := PackedVector2Array([ib.position + Vector2(ib.size.x * 0.55, 0), ib.end, Vector2(ib.end.x, ib.position.y)])
		for q in clip(diag, inner):
			_poly(body, q, a(cd, 0.22))
		var diag2 := PackedVector2Array([ib.position, ib.position + Vector2(ib.size.x * 0.4, 0), ib.position + Vector2(0, ib.size.y * 0.9)])
		for q in clip(diag2, inner):
			_poly(body, q, Color(1, 1, 1, 0.22))
		_line(body, closed(inner), a(cl.lightened(0.6), 0.6), 1.2)


static func _frost(body: RefCounted, rng: RandomNumberGenerator, pts: PackedVector2Array, b: Rect2) -> void:
	var grown := offset(pts, 2.5)
	if grown.size() < 3:
		return
	for seg in _top_edges(pts):
		var s: PackedVector2Array = seg
		var L := 0.0
		for i in s.size() - 1:
			L += s[i].distance_to(s[i + 1])
		var n := maxi(2, int(L / 9.0))
		for k in n + 1:
			var p := _along(s, float(k) / float(n))
			var r := rng.randf_range(3.5, 7.0)
			for q in clip(circle_pts(p + Vector2(0, rng.randf_range(-1.0, 2.5)), r, 10), grown):
				_poly(body, q, Color(1, 1, 1, 0.92))


static func _icicles(body: RefCounted, rng: RandomNumberGenerator, pts: PackedVector2Array, b: Rect2, cl: Color) -> void:
	for seg in _bottom_edges(pts):
		var s: PackedVector2Array = seg
		var L := 0.0
		for i in s.size() - 1:
			L += s[i].distance_to(s[i + 1])
		var n := int(L / 34.0)
		for k in n:
			var p := _along(s, (float(k) + rng.randf_range(0.3, 0.7)) / float(maxi(1, n)))
			var w := rng.randf_range(4.0, 7.0)
			var h := rng.randf_range(8.0, 16.0)
			var tri := PackedVector2Array([p + Vector2(-w, -2), p + Vector2(w, -2), p + Vector2(0, h)])
			_gpoly(body, tri, PackedColorArray([a(cl, 0.95), a(cl, 0.95), Color(1, 1, 1, 0.9)]))


static func _cracks(body: RefCounted, rng: RandomNumberGenerator, face: PackedVector2Array, b: Rect2, c: Color, w: float, n: int) -> void:
	for seg in _crack_paths(rng, face, b, n):
		_line(body, seg, c, w)


static func _crack_paths(rng: RandomNumberGenerator, face: PackedVector2Array, b: Rect2, n: int) -> Array:
	var out: Array = []
	for i in n:
		var p := Vector2(rng.randf_range(b.position.x + 8, b.end.x - 8), rng.randf_range(b.position.y + 6, b.end.y - 6))
		var ln := PackedVector2Array([p])
		var ang := rng.randf_range(-0.6, 0.6) + (PI if rng.randf() < 0.5 else 0.0)
		var steps := rng.randi_range(3, 6)
		for k in steps:
			ang += rng.randf_range(-0.7, 0.7)
			p += Vector2(cos(ang), sin(ang) * 0.6) * rng.randf_range(10.0, 22.0)
			ln.append(p)
			if k == 1 and rng.randf() < 0.7:
				var br := PackedVector2Array([p])
				var ba := ang + rng.randf_range(0.8, 1.4) * (1.0 if rng.randf() < 0.5 else -1.0)
				br.append(p + Vector2(cos(ba), sin(ba)) * rng.randf_range(8.0, 16.0))
				for s in clip_line(br, face):
					out.append(s)
		for s in clip_line(ln, face):
			out.append(s)
	return out


# ---------------------------------------------------------------------------------------------------------------
# Hazards (built into MeshKit buffers; animated parts are cached and moved by node transforms)
# ---------------------------------------------------------------------------------------------------------------

## Warning triangle with "!" — used by telegraphs.
static func warn_icon(m: RefCounted, c: Vector2, s: float, style: Dictionary, alpha: float) -> void:
	if alpha <= 0.01:
		return
	var w := warning(style)
	var tri := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 1.05, s * 0.75), c + Vector2(-s * 1.05, s * 0.75)])
	m.convex(shifted(tri, Vector2(0, 3)), Color(0, 0, 0, 0.22 * alpha))
	m.convex(tri, a(w, alpha))
	m.line(tri, a(w.darkened(0.45), alpha), 2.5, true)
	var ink := Color(0.18, 0.08, 0.1, alpha)
	m.seg(c + Vector2(0, -s * 0.45), c + Vector2(0, s * 0.18), ink, s * 0.2)
	m.circle(c + Vector2(0, s * 0.45), s * 0.11, ink, 8)


## Row of spikes along segment a->b, pointing toward `nrm` (unit), height h.
static func spikes(m: RefCounted, pa: Vector2, pb: Vector2, nrm: Vector2, h: float, style: Dictionary, spacing: float = 0.0) -> void:
	var L := pa.distance_to(pb)
	if L < 4.0:
		return
	if spacing <= 0.0:
		spacing = h * 0.95
	var n := maxi(1, int(round(L / spacing)))
	var u := (pb - pa) / L
	var bw := L / float(n)
	var s := sid(style)
	var hz := hazard(style)
	var hl := hz.lightened(0.45)
	var hd := hz.darkened(0.4)
	var tipc := hl
	if s == "lava":
		tipc = warning(style).lightened(0.3)
	elif s == "aurora":
		tipc = Color(0.95, 1.0, 1.0)
	elif s == "galaxy":
		tipc = hazard_glow(style).lightened(0.3)
	var lt := hz.lightened(0.32)
	var dk := hz.darkened(0.28)
	var ink := hz.darkened(0.6)
	if s == "lava":
		lt = warning(style).lerp(hz, 0.35)
	elif s == "aurora":
		lt = hz.lerp(Color.WHITE, 0.45)
	var shadow := Color(0, 0, 0, 0.16)
	for i in n:
		var b0 := pa + u * (bw * i)
		var b1 := b0 + u * bw
		var mid := (b0 + b1) * 0.5
		var tip := mid + nrm * h
		if s == "jungle":
			tip += u * h * 0.22
		m.tri(b0 + Vector2(0, 3), tip + Vector2(0, 3), b1 + Vector2(0, 3), shadow)
	for i in n:
		var b0 := pa + u * (bw * i)
		var b1 := b0 + u * bw
		var mid := (b0 + b1) * 0.5
		var tip := mid + nrm * h
		if s == "jungle":
			tip += u * h * 0.22
		var tri := PackedVector2Array([b0, tip, b1])
		match s:
			"neon":
				m.tri(b0, tip, b1, Color(hd.darkened(0.6), 0.92))
				m.line(tri, hl, 2.2, true)
			"crystal":
				var kp := mid + nrm * h * 0.2
				m.tri(b0, tip, kp, hl)
				m.tri(kp, tip, b1, dk)
				m.tri(b0, kp, b1, hz)
				m.line(tri, ink, 1.6, true)
			_:
				m.tri3(b0, tip, mid, lt, tipc, hz.lightened(0.12))
				m.tri3(mid, tip, b1, hz, tipc.lerp(hz, 0.5), dk)
				m.seg(b0.lerp(tip, 0.25), b0.lerp(tip, 0.75), Color(1, 1, 1, 0.6), 1.6)
				m.line(tri, ink, 1.8, true)
	# base strip
	m.quad(pa, pb, pb + nrm * h * 0.16, pa + nrm * h * 0.16, dk)


static func spike_glow(m: RefCounted, pa: Vector2, pb: Vector2, nrm: Vector2, h: float, style: Dictionary) -> void:
	var g := hglow(style)
	var amt := 0.45 if is_dark(style) else 0.26
	m.set_fx(5.0, 0.0, gflags(style))
	m.glow_seg(pa + nrm * h * 0.45, pb + nrm * h * 0.45, h * 1.3, a(g, amt), a(g, 0.0))
	m.reset_fx()


## Spinning saw blade centred at c, at rotation ang (build once at ang 0 and rotate the node).
static func saw(m: RefCounted, c: Vector2, r: float, ang: float, style: Dictionary) -> void:
	var s := sid(style)
	var hz := hazard(style)
	var hd := hz.darkened(0.22)
	var hl := hz.lightened(0.42)
	var teeth := 12
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for i in teeth:
		var a0 := ang + TAU * float(i) / float(teeth)
		var a1 := a0 + TAU / float(teeth) * 0.62
		var a2 := a0 + TAU / float(teeth)
		var p0 := c + Vector2(cos(a0), sin(a0)) * r * 0.8
		var p1 := c + Vector2(cos(a1), sin(a1)) * r
		var p2 := c + Vector2(cos(a2 - 0.02), sin(a2 - 0.02)) * r * 0.8
		pts.append(p0)
		pts.append(p1)
		pts.append(p2)
		for p in [p0, p1, p2]:
			var lit := clampf(((p as Vector2) - c).normalized().dot(-LIGHT_DIR) * 0.5 + 0.5, 0.0, 1.0)
			cols.append(hd.lerp(hl, lit))
	if s == "neon":
		m.poly(pts, Color(hd.darkened(0.6), 0.95))
		m.line(pts, hl, 2.5, true)
	else:
		m.gpoly(pts, cols)
		m.line(pts, hz.darkened(0.6), 2.0, true)
	var disc := circle_pts(c, r * 0.66, 24)
	var dark_metal := Color(0.22, 0.2, 0.26) if s != "candy" and s != "bubble" else hd
	m.gpoly(disc, lgrad(disc, hz.lerp(Color.WHITE, 0.25), hz.darkened(0.2)))
	for i in 4:
		var aa := ang + TAU * float(i) / 4.0 + 0.4
		var q0 := c + Vector2(cos(aa), sin(aa)) * r * 0.28
		var q1 := c + Vector2(cos(aa + 0.5), sin(aa + 0.5)) * r * 0.55
		m.seg(q0, q1, a(hd, 0.75), maxf(2.0, r * 0.09))
	m.line(disc, hz.darkened(0.5), 1.6, true)
	m.circle(c, r * 0.22, dark_metal, 14)
	m.circle(c, r * 0.13, hl.lerp(Color.WHITE, 0.5), 10)


## Non-rotating saw extras (drop shadow, glow, static specular arc) drawn under/over the spinning disc.
static func saw_under(m: RefCounted, c: Vector2, r: float, style: Dictionary) -> void:
	if Tuning.quality >= 1:
		var amt := 0.5 if is_dark(style) else 0.3
		m.set_fx(6.0, 0.0, gflags(style))
		m.fan(c, r * 1.7, a(hglow(style), amt), a(hglow(style), 0.0), 24)
		m.reset_fx()
	m.circle(c + Vector2(0, 5), r * 0.92, Color(0, 0, 0, 0.2), 20)


static func saw_over(m: RefCounted, c: Vector2, r: float) -> void:
	m.arc(c, r * 0.5, PI * 1.05, PI * 1.55, Color(1, 1, 1, 0.55), 2.5, 8)
	m.circle(c + Vector2(-r * 0.05, -r * 0.05), r * 0.05, Color.WHITE, 8)


## Hazard bar along +X from x0 to x1 (local frame), half-thickness hw.
static func hazard_bar(m: RefCounted, x0: float, x1: float, hw: float, style: Dictionary) -> void:
	var s := sid(style)
	var hz := hazard(style)
	var ink := hz.darkened(0.6)
	var hl := hz.lightened(0.35)
	var w := warning(style)
	var tn := int((x1 - x0) / (hw * 1.5))
	for i in tn:
		var tx := x0 + hw * 1.2 + float(i) * (x1 - x0 - hw * 2.4) / float(maxi(1, tn - 1))
		for sg: float in [-1.0, 1.0]:
			var tri := PackedVector2Array([Vector2(tx - hw * 0.5, sg * hw * 0.7), Vector2(tx, sg * hw * 1.55), Vector2(tx + hw * 0.5, sg * hw * 0.7)])
			if s == "neon":
				m.line(tri, hl, 1.6, true)
			else:
				m.convex(tri, hz.lightened(0.15) if sg < 0.0 else hz.darkened(0.1))
				m.line(tri, ink, 1.4, true)
	var body := pill(Vector2(x0, 0), Vector2(x1, 0), hw, 6)
	if s == "neon":
		m.convex(body, Color(hz.darkened(0.7), 0.95))
	else:
		m.gpoly(body, vgrad(body, hl, hz.darkened(0.12)))
	var step := hw * 2.4
	var x := x0 + hw * 0.6
	var stripe_c := w if s != "neon" else hz
	while x < x1 - hw * 1.6:
		m.quad(Vector2(x, hw * 0.62), Vector2(x + hw * 0.8, hw * 0.62), Vector2(x + hw * 1.4, -hw * 0.62), Vector2(x + hw * 0.6, -hw * 0.62), a(stripe_c, 0.95))
		x += step
	m.seg(Vector2(x0 + hw * 0.4, -hw * 0.55), Vector2(x1 - hw * 0.6, -hw * 0.55), Color(1, 1, 1, 0.55), 2.2)
	m.line(body, ink if s != "neon" else hl, 2.4, true)
	m.circle(Vector2(x1 - hw * 0.5, 0), hw * 0.42, hl.lerp(Color.WHITE, 0.5), 10)


## Spiky orb (magnet core), spikes at rotation `spin`.
static func spiky_orb(m: RefCounted, c: Vector2, r: float, spin: float, style: Dictionary) -> void:
	var s := sid(style)
	var hz := hazard(style)
	var hd := hz.darkened(0.45)
	var hl := hz.lightened(0.45)
	var n := 10
	var star := PackedVector2Array()
	for i in n * 2:
		var ang := spin + TAU * float(i) / float(n * 2)
		var rr := r * 1.42 if i % 2 == 0 else r * 0.92
		star.append(c + Vector2(cos(ang), sin(ang)) * rr)
	if s == "neon":
		m.poly(star, Color(hd.darkened(0.6), 0.95))
		m.line(star, hl, 2.2, true)
	else:
		m.gpoly(star, lgrad(star, hl, hd))
		m.line(star, hd.darkened(0.3), 1.6, true)
	var core := circle_pts(c, r, 24)
	m.gpoly(core, lgrad(core, hl.lerp(Color.WHITE, 0.2), hz.darkened(0.25)))
	m.line(core, hd, 1.6, true)


static func orb_face(m: RefCounted, c: Vector2, r: float, style: Dictionary) -> void:
	var w := warning(style)
	m.arc(c + Vector2(0, -r * 0.05), r * 0.42, 0.15, PI - 0.15, Color(1, 1, 1, 0.95), r * 0.18, 10)
	m.seg(c + Vector2(-r * 0.42, -r * 0.05), c + Vector2(-r * 0.42, -r * 0.42), w, r * 0.18)
	m.seg(c + Vector2(r * 0.42, -r * 0.05), c + Vector2(r * 0.42, -r * 0.42), w, r * 0.18)
	m.arc(c, r * 0.72, PI * 1.08, PI * 1.5, Color(1, 1, 1, 0.6), 3.0, 8)


## Laser beam (on): core + colour body. k = intensity 0..1.
static func beam(m: RefCounted, pa: Vector2, pb: Vector2, hw: float, style: Dictionary, t: float, k: float) -> void:
	var hz := hazard(style)
	var flick := 0.88 + 0.12 * sin(t * 47.0)
	var w := hw * (0.8 + 0.2 * k) * flick
	m.seg(pa, pb, a(hz, 0.35 * k), w * 3.6)
	m.seg(pa, pb, a(hz, 0.95 * k), w * 1.9)
	m.seg(pa, pb, a(hz.lightened(0.55), k), w * 1.05)
	m.seg(pa, pb, a(Color(1, 1, 0.97), k), maxf(2.0, w * 0.45))
	var L := pa.distance_to(pb)
	if L > 1.0:
		var u := (pb - pa) / L
		var s := fposmod(t * 520.0, 60.0)
		while s < L:
			m.seg(pa + u * s, pa + u * minf(L, s + 14.0), a(Color.WHITE, 0.6 * k), w * 0.9)
			s += 60.0


static func beam_glow(m: RefCounted, pa: Vector2, pb: Vector2, hw: float, style: Dictionary, k: float) -> void:
	var amt := 0.6 if is_dark(style) else 0.38
	m.set_fx(0.0, 0.0, gflags(style))
	m.glow_seg(pa, pb, hw * 5.0, a(hglow(style), amt * k), a(hglow(style), 0.0))
	m.reset_fx()


## High-contrast marching warning dashes (dark under-stroke + warning colour), k = 0..1 strength.
static func warn_dash(m: RefCounted, pa: Vector2, pb: Vector2, style: Dictionary, t: float, k: float, w: float = 4.0) -> void:
	if k <= 0.01:
		return
	var wc := warning(style)
	var ink := Color(0.16, 0.06, 0.1)
	m.dashed(pa, pb, Color(ink, 0.6 * k), w + 4.0, 14.0, 10.0, t * 90.0)
	m.dashed(pa, pb, a(wc.lightened(0.15), minf(1.0, k * 1.5)), w, 14.0, 10.0, t * 90.0)


## Telegraph: animated dashed warning line; f = 0..1 progress to firing.
static func beam_warning(m: RefCounted, pa: Vector2, pb: Vector2, style: Dictionary, t: float, f: float) -> void:
	var blink := 0.75 + 0.25 * sin(t * lerpf(10.0, 26.0, f))
	if f > 0.35:
		m.seg(pa, pb, a(hazard(style), 0.25 + 0.5 * (f - 0.35)), 2.0 + 3.0 * f)
	warn_dash(m, pa, pb, style, t, blink, 5.0)


## Little cartoon eye (white + pupil looking along `look`), used by chompers / the chaser.
static func eye(m: RefCounted, c: Vector2, r: float, look: Vector2, lid: float = 0.0, iris: Color = Color(0.12, 0.06, 0.1)) -> void:
	m.circle(c + Vector2(0, 2), r * 1.08, Color(0, 0, 0, 0.25), 14)
	m.circle(c, r, Color(1, 1, 1), 16)
	var pp := c + look.limit_length(1.0) * r * 0.42
	m.circle(pp, r * 0.52, iris, 12)
	m.circle(pp + Vector2(-r * 0.18, -r * 0.2), r * 0.17, Color(1, 1, 1, 0.9), 8)
	if lid > 0.01:
		# upper lid (angry/telegraph squint)
		var y := c.y - r + r * 2.0 * clampf(lid, 0.0, 1.0) * 0.6
		var pts := PackedVector2Array()
		for i in 9:
			var ang := PI + PI * float(i) / 8.0
			var q := c + Vector2(cos(ang), sin(ang)) * (r + 1.0)
			pts.append(Vector2(q.x, minf(q.y, y)))
		pts.append(Vector2(c.x + r + 1.0, y))
		pts.append(Vector2(c.x - r - 1.0, y))
		m.convex(pts, Color(0.1, 0.05, 0.08, 0.95))


## Debris shard (a small irregular triangle) — used by smash breakups.
static func shard(m: RefCounted, c: Vector2, s: float, rot: float, col_: Color) -> void:
	var p0 := c + Vector2(cos(rot), sin(rot)) * s
	var p1 := c + Vector2(cos(rot + 2.3), sin(rot + 2.3)) * s * 0.8
	var p2 := c + Vector2(cos(rot + 4.1), sin(rot + 4.1)) * s * 0.65
	m.tri3(p0, p1, p2, col_.lightened(0.25), col_, col_.darkened(0.25))
