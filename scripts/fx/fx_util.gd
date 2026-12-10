extends RefCounted
## Shared FX resources: soft glow texture, additive material, unit shapes (built once, reused by all FX nodes),
## and the sprite-atlas draw helpers. All FX systems draw every sprite from ONE atlas texture
## (scripts/fx/atlas_baker.gd) with draw_texture_rect_region so gl_compatibility batches each canvas item
## into a single instanced draw call (draw_circle / draw_arc / draw_line each cost a draw call).

const Baker := preload("res://scripts/fx/atlas_baker.gd")
const PAD := 1.08

static var _glow: GradientTexture2D = null
static var _add: CanvasItemMaterial = null
static var _shapes: Dictionary = {}


## Soft radial white blob (alpha falloff), 64 px. Draw it tinted with draw_texture_rect.
static func glow_tex() -> Texture2D:
	if _glow == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.18, 0.45, 0.75, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.3), Color(1, 1, 1, 0.07), Color(1, 1, 1, 0)])
		_glow = GradientTexture2D.new()
		_glow.gradient = g
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(1.0, 0.5)
		_glow.width = 64
		_glow.height = 64
	return _glow


static func add_material() -> CanvasItemMaterial:
	if _add == null:
		_add = CanvasItemMaterial.new()
		_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _add


## Unit-radius 5-point star.
static func star() -> PackedVector2Array:
	if not _shapes.has("star"):
		var pts := PackedVector2Array()
		for i in 10:
			var a := -PI * 0.5 + TAU * float(i) / 10.0
			var r := 1.0 if i % 2 == 0 else 0.47
			pts.append(Vector2(cos(a), sin(a)) * r)
		_shapes["star"] = pts
	return _shapes["star"]


## Unit 4-point sparkle (thin, concave).
static func sparkle() -> PackedVector2Array:
	if not _shapes.has("sparkle"):
		var pts := PackedVector2Array()
		for i in 8:
			var a := -PI * 0.5 + TAU * float(i) / 8.0
			var r := 1.0 if i % 2 == 0 else 0.22
			pts.append(Vector2(cos(a), sin(a)) * r)
		_shapes["sparkle"] = pts
	return _shapes["sparkle"]


## Unit heart (~1 radius, centred).
static func heart() -> PackedVector2Array:
	if not _shapes.has("heart"):
		var pts := PackedVector2Array()
		for i in 28:
			var t := TAU * float(i) / 28.0
			var x := 16.0 * pow(sin(t), 3.0)
			var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
			pts.append(Vector2(x, y + 2.0) / 16.0)
		_shapes["heart"] = pts
	return _shapes["heart"]


## Unit leaf pointing +x (length 1, half-width ~0.32), base at origin.
static func leaf() -> PackedVector2Array:
	if not _shapes.has("leaf"):
		var pts := PackedVector2Array()
		for i in 9:
			var u := float(i) / 8.0
			pts.append(Vector2(u, -sin(PI * pow(u, 0.8)) * 0.32))
		for i in range(7, 0, -1):
			var u := float(i) / 8.0
			pts.append(Vector2(u, sin(PI * pow(u, 0.8)) * 0.32))
		_shapes["leaf"] = pts
	return _shapes["leaf"]


## Unit square (half size 1).
static func square() -> PackedVector2Array:
	if not _shapes.has("square"):
		_shapes["square"] = PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)])
	return _shapes["square"]


## Closed outline copy of a polygon (for antialiased draw_polyline).
static func closed(key: String, pts: PackedVector2Array) -> PackedVector2Array:
	var k := key + "_closed"
	if not _shapes.has(k):
		var c := pts.duplicate()
		c.append(pts[0])
		_shapes[k] = c
	return _shapes[k]


## Applies the shader parameters of a theme (and one of its environment variants, < 0 = the theme default)
## to a background ShaderMaterial.
static func apply_bg_params(mat: ShaderMaterial, st: Dictionary, variant: int = -1) -> void:
	mat.set_shader_parameter("mode", int(st.get("bg_mode", 0)))
	apply_variant_params(mat, ThemeStyles.variant_params(String(st.get("id", "candy")), variant))


## Sets the palette / sky / landmark uniforms of a variant parameter dict (ThemeStyles.variant_params).
const VARIANT_UNIFORMS := ["c_top", "c_bottom", "c_accent", "c_accent2", "c_land", "c_rim", "sky_body", "body_col",
	"glow_col", "stars", "lights", "c_fog"]


static func apply_variant_params(mat: ShaderMaterial, vp: Dictionary) -> void:
	for k in VARIANT_UNIFORMS:
		mat.set_shader_parameter(k, vp[k])


## Linear blend of two variant parameter dicts (colours, Vector4 sky body, floats).
static func lerp_variant(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for k in b:
		var va: Variant = a.get(k, b[k])
		var vb: Variant = b[k]
		if vb is Color:
			out[k] = (va as Color).lerp(vb, t)
		elif vb is Vector4:
			var a4: Vector4 = va
			var b4: Vector4 = vb
			if a4.w == b4.w:
				out[k] = a4.lerp(b4, t)
			else:
				# sun <-> moon / none: the old body shrinks away, the new one grows in (kind flips halfway)
				var r := a4.z * (1.0 - 2.0 * t) if t < 0.5 else b4.z * (2.0 * t - 1.0)
				out[k] = Vector4(lerpf(a4.x, b4.x, t), lerpf(a4.y, b4.y, t), r, a4.w if t < 0.5 else b4.w)
		elif vb is float:
			out[k] = lerpf(float(va), float(vb), t)
		else:
			out[k] = vb
	return out


# =============================================================================================== atlas sprites

## The baked atlas or null while it is still baking (callers skip drawing for those 1-2 frames).
static func atlas() -> Texture2D:
	return Baker.texture


static func ensure_atlas(n: Node) -> void:
	if Baker.texture == null and n.is_inside_tree():
		Baker.ensure(n.get_tree())


## Axis-aligned sprite of visual radius r (no transform; fastest path).
static func spr(ci: CanvasItem, tex: Texture2D, id: int, p: Vector2, r: float, c: Color) -> void:
	var h := r * PAD
	ci.draw_texture_rect_region(tex, Rect2(p.x - h, p.y - h, h * 2.0, h * 2.0), Baker.region(id), c)


## Rotated / non-uniformly scaled sprite: half extents (hx, hy) along its local axes, rotated by rot.
static func spr_xf(ci: CanvasItem, tex: Texture2D, id: int, p: Vector2, rot: float, hx: float, hy: float, c: Color) -> void:
	# draw_set_transform scales in parent space after rotating (non-uniform scale would skew), so build
	# the local-scale transform explicitly.
	ci.draw_set_transform_matrix(Transform2D(rot, Vector2(hx * PAD, hy * PAD), 0.0, p))
	ci.draw_texture_rect_region(tex, Rect2(-1.0, -1.0, 2.0, 2.0), Baker.region(id), c)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Crisp ring of centre-line radius rad and line width w (closest of 4 baked thickness ratios).
## sq < 1 squashes it along the local y axis (rotated by rot) for directional shockwaves.
static func ring_spr(ci: CanvasItem, tex: Texture2D, p: Vector2, rad: float, w: float, c: Color, rot: float = 0.0, sq: float = 1.0) -> void:
	var ratio := w / maxf(rad, 0.5)
	var k := 0
	var best := 99.0
	for i in 4:
		var t: float = Baker.RING_T[i]
		var e := absf(t / (0.96 - t * 0.5) - ratio)
		if e < best:
			best = e
			k = i
	var tk: float = Baker.RING_T[k]
	var h := rad / (0.96 - tk * 0.5)
	if sq == 1.0 and rot == 0.0:
		ci.draw_texture_rect_region(tex, Rect2(p.x - h, p.y - h, h * 2.0, h * 2.0), Baker.ring_region(k), c)
	else:
		ci.draw_set_transform_matrix(Transform2D(rot, Vector2(h, h * sq), 0.0, p))
		ci.draw_texture_rect_region(tex, Rect2(-1.0, -1.0, 2.0, 2.0), Baker.ring_region(k), c)
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Soft glow ring (additive layers): centre-line radius rad.
static func soft_ring(ci: CanvasItem, tex: Texture2D, p: Vector2, rad: float, c: Color) -> void:
	var h := rad / 0.68 * PAD
	ci.draw_texture_rect_region(tex, Rect2(p.x - h, p.y - h, h * 2.0, h * 2.0), Baker.region(Baker.SOFT_RING), c)


## Particle-count multiplier for Tuning.quality (0: ~40 %, 1: ~70 %, 2: 100 %).
static func qmul() -> float:
	var q: int = Tuning.quality
	return 0.4 if q <= 0 else (0.7 if q == 1 else 1.0)


static func ease_out_back(x: float, s: float = 1.70158) -> float:
	var t := clampf(x, 0.0, 1.0) - 1.0
	return 1.0 + t * t * ((s + 1.0) * t + s)
