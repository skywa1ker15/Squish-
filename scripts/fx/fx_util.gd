extends RefCounted
## Shared FX resources: soft glow texture, additive material, unit shapes (built once, reused by all FX nodes).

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


## Applies the shader parameters of a theme to a background ShaderMaterial.
static func apply_bg_params(mat: ShaderMaterial, st: Dictionary) -> void:
	mat.set_shader_parameter("mode", int(st.get("bg_mode", 0)))
	mat.set_shader_parameter("c_top", st.get("bg_top", Color.WHITE))
	mat.set_shader_parameter("c_bottom", st.get("bg_bottom", Color.WHITE))
	mat.set_shader_parameter("c_accent", st.get("bg_accent", Color.WHITE))
	mat.set_shader_parameter("c_accent2", st.get("bg_accent2", Color.WHITE))
