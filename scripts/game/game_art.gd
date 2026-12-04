extends RefCounted
## Shared drawing helpers for the game screen UI (HUD, pause, results): glossy jelly discs / pills,
## vector icons, hearts, stars and label factories. All static; call from a CanvasItem's _draw().

const C_TEXT := Color("4a2040")
const C_LIGHT := Color("fff7fb")
const C_PINK := Color("ff6fa8")
const C_MINT := Color("3fd8b4")
const C_SKY := Color("5ab8ff")
const C_LEMON := Color("ffd23f")
const C_GRAPE := Color("9b6bff")
const C_CORAL := Color("ff7a59")
const C_HEART := Color("ff4f7b")
const C_GOLD := Color("ffc93c")

static var _fonts := {}


## Fredoka at a given weight. Built here (not via UiKit.font) because a variable-font axis only applies
## when variation_opentype is keyed by the integer OpenType tag (a String key silently renders the default weight).
static func font(weight: int = 600) -> Font:
	if _fonts.has(weight):
		return _fonts[weight]
	var base: Font = null
	if ResourceLoader.exists(UiKit.FONT_PATH):
		base = load(UiKit.FONT_PATH) as Font
	if base == null:
		var ff := FontFile.new()
		if ff.load_dynamic_font(UiKit.FONT_PATH) == OK:
			base = ff
	var f: Font = ThemeDB.fallback_font
	if base != null:
		var fv := FontVariation.new()
		fv.base_font = base
		var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
		fv.variation_opentype = {tag: clampi(weight, 300, 700)}
		f = fv
	_fonts[weight] = f
	return f


static func label_settings(size: int, color: Color, outline: int = 0, outline_color: Color = Color(0, 0, 0, 0.25),
		shadow: bool = false, weight: int = 700) -> LabelSettings:
	var ls := LabelSettings.new()
	ls.font = font(weight)
	ls.font_size = size
	ls.font_color = color
	ls.outline_size = outline
	ls.outline_color = outline_color
	if shadow:
		ls.shadow_size = maxi(2, size / 10)
		ls.shadow_color = Color(0.18, 0.04, 0.16, 0.28)
		ls.shadow_offset = Vector2(0, maxf(2.0, size * 0.07))
	return ls


static func make_label(text: String, size: int, color: Color, outline: int = 0,
		outline_color: Color = Color(0, 0, 0, 0.25), shadow: bool = false, weight: int = 700) -> Label:
	var l := Label.new()
	l.text = text
	l.label_settings = label_settings(size, color, outline, outline_color, shadow, weight)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## "12,345"
static func thousands(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	var n := s.length()
	for i in n:
		out += s[i]
		var left := n - i - 1
		if left > 0 and left % 3 == 0:
			out += ","
	return ("-" if v < 0 else "") + out


static func time_text(sec: float) -> String:
	var s := int(sec)
	return "%d:%02d" % [s / 60, s % 60]


# ------------------------------------------------------------------ shapes

static func circle_pts(c: Vector2, r: float, n: int = 40) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(n)
	for i in n:
		var a := TAU * float(i) / float(n)
		pts[i] = c + Vector2(cos(a), sin(a)) * r
	return pts


static func ellipse_pts(c: Vector2, rx: float, ry: float, rot: float = 0.0, n: int = 24) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(n)
	var cs := cos(rot)
	var sn := sin(rot)
	for i in n:
		var a := TAU * float(i) / float(n)
		var p := Vector2(cos(a) * rx, sin(a) * ry)
		pts[i] = c + Vector2(p.x * cs - p.y * sn, p.x * sn + p.y * cs)
	return pts


static func rrect_pts(r: Rect2, rad: float, seg: int = 6) -> PackedVector2Array:
	rad = minf(rad, minf(r.size.x, r.size.y) * 0.5)
	var pts := PackedVector2Array()
	var cs := [r.position + Vector2(r.size.x - rad, rad), r.position + Vector2(r.size.x - rad, r.size.y - rad),
		r.position + Vector2(rad, r.size.y - rad), r.position + Vector2(rad, rad)]
	var start := [-PI * 0.5, 0.0, PI * 0.5, PI]
	for k in 4:
		for i in seg + 1:
			var a: float = start[k] + PI * 0.5 * float(i) / float(seg)
			pts.append((cs[k] as Vector2) + Vector2(cos(a), sin(a)) * rad)
	return pts


static func closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	if out.size() > 0:
		out.append(out[0])
	return out


## Heart centred at c, s = half width.
static func heart_pts(c: Vector2, s: float, n: int = 36) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var t := TAU * float(i) / float(n)
		var x := 16.0 * pow(sin(t), 3.0)
		var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		pts.append(c + Vector2(x, y + 2.0) * (s / 16.0))
	return pts


const _FLAME := [Vector2(0.0, -0.98), Vector2(0.22, -0.56), Vector2(0.42, -0.66), Vector2(0.6, -0.18), Vector2(0.62, 0.24),
	Vector2(0.42, 0.6), Vector2(0.0, 0.76), Vector2(-0.42, 0.6), Vector2(-0.62, 0.2), Vector2(-0.5, -0.2), Vector2(-0.3, -0.06),
	Vector2(-0.24, -0.46)]


## Catmull-Rom smoothed closed outline of unit points (scaled by s around c).
static func _smooth_closed(src: Array, c: Vector2, s: float, sub: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := src.size()
	for i in n:
		var p0: Vector2 = src[(i - 1 + n) % n]
		var p1: Vector2 = src[i]
		var p2: Vector2 = src[(i + 1) % n]
		var p3: Vector2 = src[(i + 2) % n]
		for k in sub:
			var t := float(k) / float(sub)
			var t2 := t * t
			var t3 := t2 * t
			var p := 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
			out.append(c + p * s)
	return out


static func star_pts(c: Vector2, ro: float, ri: float, n: int = 5, rot: float = -PI * 0.5) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n * 2:
		var a := rot + PI * float(i) / float(n)
		pts.append(c + Vector2(cos(a), sin(a)) * (ro if i % 2 == 0 else ri))
	return pts


## Polygon filled with a vertical gradient (top colour -> bottom colour).
static func vgrad_poly(ci: CanvasItem, pts: PackedVector2Array, top: Color, bottom: Color) -> void:
	if pts.size() < 3:
		return
	var y0 := INF
	var y1 := -INF
	for p in pts:
		y0 = minf(y0, p.y)
		y1 = maxf(y1, p.y)
	var h := maxf(y1 - y0, 0.001)
	var cols := PackedColorArray()
	cols.resize(pts.size())
	for i in pts.size():
		cols[i] = top.lerp(bottom, (pts[i].y - y0) / h)
	ci.draw_polygon(pts, cols)


## Glossy jelly disc: soft drop shadow, gradient body, dark rim, top gloss + specular dot.
static func glossy_disc(ci: CanvasItem, c: Vector2, r: float, col: Color, shadow: float = 1.0) -> void:
	if shadow > 0.0:
		ci.draw_colored_polygon(ellipse_pts(c + Vector2(0, r * 0.16), r * 1.02, r * 0.98, 0.0, 40), Color(0.2, 0.05, 0.18, 0.22 * shadow))
	var body := circle_pts(c, r, 48)
	vgrad_poly(ci, body, col.lightened(0.28), col.darkened(0.14))
	# inner bottom glow (subsurface)
	ci.draw_colored_polygon(ellipse_pts(c + Vector2(0, r * 0.45), r * 0.62, r * 0.34, 0.0, 28), Color(col.lightened(0.45), 0.35))
	ci.draw_polyline(closed(body), col.darkened(0.38), maxf(2.0, r * 0.07), true)
	# gloss
	ci.draw_colored_polygon(ellipse_pts(c + Vector2(-r * 0.12, -r * 0.48), r * 0.6, r * 0.26, -0.12, 28), Color(1, 1, 1, 0.42))
	ci.draw_circle(c + Vector2(r * 0.46, -r * 0.42), r * 0.08, Color(1, 1, 1, 0.75))


## Glossy pill / rounded panel with a vertical gradient, rim and gloss strip.
static func glossy_rrect(ci: CanvasItem, r: Rect2, rad: float, col: Color, rim: Color = Color(0, 0, 0, 0),
		shadow: float = 1.0, gloss: float = 1.0) -> void:
	if shadow > 0.0:
		var so := clampf(r.size.y * 0.08, 4.0, 12.0) * minf(shadow, 1.3)
		ci.draw_colored_polygon(rrect_pts(Rect2(r.position + Vector2(0, so), r.size), rad), Color(0.2, 0.05, 0.18, 0.2 * minf(shadow, 1.0)))
	var pts := rrect_pts(r, rad)
	vgrad_poly(ci, pts, col.lightened(0.2), col.darkened(0.1))
	var rim_c := rim if rim.a > 0.0 else col.darkened(0.35)
	ci.draw_polyline(closed(pts), rim_c, maxf(2.0, minf(r.size.y * 0.06, 5.0)), true)
	if gloss > 0.0:
		var g := Rect2(r.position + Vector2(rad * 0.45, r.size.y * 0.09), Vector2(r.size.x - rad * 0.9, r.size.y * 0.36))
		ci.draw_colored_polygon(rrect_pts(g, g.size.y * 0.5), Color(1, 1, 1, 0.3 * gloss))


# ------------------------------------------------------------------ icons

## Vector icon centred at c, s = size (box edge).
static func icon(ci: CanvasItem, name: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(2.0, s * 0.13)
	var h := s * 0.5
	match name:
		"pause":
			var bw := s * 0.2
			ci.draw_colored_polygon(rrect_pts(Rect2(c + Vector2(-h * 0.62, -h * 0.72), Vector2(bw, h * 1.44)), bw * 0.45), col)
			ci.draw_colored_polygon(rrect_pts(Rect2(c + Vector2(h * 0.62 - bw, -h * 0.72), Vector2(bw, h * 1.44)), bw * 0.45), col)
		"play":
			var p := PackedVector2Array([c + Vector2(-h * 0.5, -h * 0.72), c + Vector2(h * 0.78, 0), c + Vector2(-h * 0.5, h * 0.72)])
			ci.draw_colored_polygon(p, col)
			ci.draw_polyline(closed(p), col, w * 0.6, true)
		"restart":
			ci.draw_arc(c, h * 0.68, -PI * 0.35, PI * 1.45, 28, col, w, true)
			var a0 := -PI * 0.35
			var tip := c + Vector2(cos(a0), sin(a0)) * h * 0.68
			var tri := PackedVector2Array([tip + Vector2(h * 0.38, -h * 0.02), tip + Vector2(-h * 0.2, -h * 0.34), tip + Vector2(-h * 0.05, h * 0.34)])
			ci.draw_colored_polygon(tri, col)
		"home":
			var roof := PackedVector2Array([c + Vector2(-h * 0.85, -h * 0.05), c + Vector2(0, -h * 0.8), c + Vector2(h * 0.85, -h * 0.05)])
			ci.draw_polyline(roof, col, w, true)
			var body := PackedVector2Array([c + Vector2(-h * 0.58, -h * 0.2), c + Vector2(-h * 0.58, h * 0.72), c + Vector2(h * 0.58, h * 0.72), c + Vector2(h * 0.58, -h * 0.2)])
			ci.draw_polyline(body, col, w, true)
			ci.draw_colored_polygon(rrect_pts(Rect2(c + Vector2(-h * 0.17, h * 0.22), Vector2(h * 0.34, h * 0.5)), h * 0.08), col)
		"music":
			ci.draw_line(c + Vector2(-h * 0.25, h * 0.45), c + Vector2(-h * 0.25, -h * 0.62), col, w, true)
			ci.draw_line(c + Vector2(h * 0.6, h * 0.3), c + Vector2(h * 0.6, -h * 0.78), col, w, true)
			ci.draw_line(c + Vector2(-h * 0.25, -h * 0.62), c + Vector2(h * 0.6, -h * 0.78), col, w * 1.3, true)
			ci.draw_colored_polygon(ellipse_pts(c + Vector2(-h * 0.48, h * 0.5), h * 0.3, h * 0.22, -0.4, 16), col)
			ci.draw_colored_polygon(ellipse_pts(c + Vector2(h * 0.37, h * 0.35), h * 0.3, h * 0.22, -0.4, 16), col)
		"sound":
			var sp := PackedVector2Array([c + Vector2(-h * 0.85, -h * 0.28), c + Vector2(-h * 0.45, -h * 0.28), c + Vector2(h * 0.05, -h * 0.72),
				c + Vector2(h * 0.05, h * 0.72), c + Vector2(-h * 0.45, h * 0.28), c + Vector2(-h * 0.85, h * 0.28)])
			ci.draw_colored_polygon(sp, col)
			ci.draw_arc(c + Vector2(h * 0.08, 0), h * 0.42, -0.9, 0.9, 12, col, w * 0.8, true)
			ci.draw_arc(c + Vector2(h * 0.08, 0), h * 0.76, -0.9, 0.9, 14, col, w * 0.8, true)
		"vibrate":
			ci.draw_polyline(closed(rrect_pts(Rect2(c + Vector2(-h * 0.36, -h * 0.75), Vector2(h * 0.72, h * 1.5)), h * 0.16)), col, w * 0.85, true)
			ci.draw_line(c + Vector2(-h * 0.1, h * 0.5), c + Vector2(h * 0.1, h * 0.5), col, w * 0.8, true)
			for sx in [-1.0, 1.0]:
				ci.draw_polyline(PackedVector2Array([c + Vector2(sx * h * 0.6, -h * 0.4), c + Vector2(sx * h * 0.8, -h * 0.2), c + Vector2(sx * h * 0.6, 0),
					c + Vector2(sx * h * 0.8, h * 0.2), c + Vector2(sx * h * 0.6, h * 0.4)]), col, w * 0.6, true)
		"split":
			ci.draw_circle(c + Vector2(-h * 0.42, h * 0.08), h * 0.4, col)
			ci.draw_circle(c + Vector2(h * 0.42, h * 0.08), h * 0.4, col)
			ci.draw_line(c + Vector2(-h * 0.95, -h * 0.62), c + Vector2(-h * 0.6, -h * 0.62), col, w * 0.7, true)
			ci.draw_line(c + Vector2(h * 0.95, -h * 0.62), c + Vector2(h * 0.6, -h * 0.62), col, w * 0.7, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-h * 1.02, -h * 0.62), c + Vector2(-h * 0.8, -h * 0.8), c + Vector2(-h * 0.8, -h * 0.44)]), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(h * 1.02, -h * 0.62), c + Vector2(h * 0.8, -h * 0.8), c + Vector2(h * 0.8, -h * 0.44)]), col)
		"squeeze":
			ci.draw_colored_polygon(ellipse_pts(c, h * 0.3, h * 0.66, 0.0, 22), col)
			for sx in [-1.0, 1.0]:
				var base := c + Vector2(sx * h * 0.98, 0)
				ci.draw_line(base, base + Vector2(-sx * h * 0.42, 0), col, w * 0.8, true)
				ci.draw_colored_polygon(PackedVector2Array([base + Vector2(-sx * h * 0.56, 0), base + Vector2(-sx * h * 0.3, -h * 0.2), base + Vector2(-sx * h * 0.3, h * 0.2)]), col)
		"coin":
			ci.draw_circle(c + Vector2(0, h * 0.06), h * 0.86, col.darkened(0.3))
			ci.draw_circle(c, h * 0.84, col)
			ci.draw_arc(c, h * 0.62, 0, TAU, 28, col.darkened(0.2), w * 0.45, true)
			ci.draw_colored_polygon(star_pts(c, h * 0.4, h * 0.18), col.darkened(0.22))
			ci.draw_colored_polygon(ellipse_pts(c + Vector2(-h * 0.25, -h * 0.42), h * 0.28, h * 0.11, -0.5, 14), Color(1, 1, 1, 0.55))
		"drop":
			var dp := PackedVector2Array()
			for i in 25:
				var t := float(i) / 24.0
				var a := lerpf(-PI * 0.5, PI * 1.5, t)
				var rr := h * 0.62
				var p := Vector2(cos(a), sin(a)) * rr
				if p.y < 0.0:
					p.x *= 1.0 + p.y / rr * 0.92
					p.y *= 1.55
				dp.append(c + p + Vector2(0, h * 0.2))
			ci.draw_colored_polygon(dp, col)
			ci.draw_colored_polygon(ellipse_pts(c + Vector2(-h * 0.2, h * 0.12), h * 0.12, h * 0.2, 0.3, 12), Color(1, 1, 1, 0.55))
		"clock":
			ci.draw_arc(c, h * 0.78, 0, TAU, 32, col, w * 0.85, true)
			ci.draw_line(c, c + Vector2(0, -h * 0.5), col, w * 0.8, true)
			ci.draw_line(c, c + Vector2(h * 0.36, h * 0.12), col, w * 0.8, true)
		"star":
			ci.draw_colored_polygon(star_pts(c, h * 0.92, h * 0.42), col)
		"bolt":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(h * 0.15, -h * 0.9), c + Vector2(-h * 0.55, h * 0.12), c + Vector2(-h * 0.02, h * 0.12),
				c + Vector2(-h * 0.18, h * 0.9), c + Vector2(h * 0.55, -h * 0.15), c + Vector2(h * 0.02, -h * 0.15)]), col)
		"heart":
			ci.draw_colored_polygon(heart_pts(c, h * 0.85), col)
		"trophy":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-h * 0.55, -h * 0.75), c + Vector2(h * 0.55, -h * 0.75), c + Vector2(h * 0.42, -h * 0.05),
				c + Vector2(0, h * 0.22), c + Vector2(-h * 0.42, -h * 0.05)]), col)
			ci.draw_arc(c + Vector2(-h * 0.55, -h * 0.42), h * 0.25, PI * 0.5, PI * 1.5, 10, col, w * 0.6, true)
			ci.draw_arc(c + Vector2(h * 0.55, -h * 0.42), h * 0.25, -PI * 0.5, PI * 0.5, 10, col, w * 0.6, true)
			ci.draw_line(c + Vector2(0, h * 0.2), c + Vector2(0, h * 0.55), col, w, true)
			ci.draw_colored_polygon(rrect_pts(Rect2(c + Vector2(-h * 0.42, h * 0.52), Vector2(h * 0.84, h * 0.26)), h * 0.08), col)
		"check":
			ci.draw_polyline(PackedVector2Array([c + Vector2(-h * 0.6, 0), c + Vector2(-h * 0.15, h * 0.45), c + Vector2(h * 0.65, -h * 0.5)]), col, w * 1.1, true)
		"flame":
			var fo := _smooth_closed(_FLAME, c, h, 3)
			ci.draw_colored_polygon(fo, col)
			var fi := _smooth_closed(_FLAME, c + Vector2(0, h * 0.3), h * 0.5, 3)
			ci.draw_colored_polygon(fi, Color(1, 1, 1, 0.35 * col.a))
		"skull":
			ci.draw_circle(c + Vector2(0, -h * 0.12), h * 0.62, col)
			ci.draw_colored_polygon(rrect_pts(Rect2(c + Vector2(-h * 0.36, h * 0.2), Vector2(h * 0.72, h * 0.5)), h * 0.12), col)
		"target":
			ci.draw_arc(c, h * 0.8, 0, TAU, 28, col, w * 0.7, true)
			ci.draw_arc(c, h * 0.45, 0, TAU, 22, col, w * 0.7, true)
			ci.draw_circle(c, h * 0.16, col)
		_:
			ci.draw_circle(c, h * 0.5, col)


# ------------------------------------------------------------------ text

## Draws text centred at c (both axes) with an optional outline and soft drop shadow.
static func text(ci: CanvasItem, c: Vector2, s: String, size: int, col: Color, outline: int = 0,
		outline_col: Color = Color(0.29, 0.13, 0.25, 1.0), weight: int = 700, shadow: float = 0.0) -> void:
	var f := font(weight)
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var base := Vector2(c.x - w * 0.5, c.y + (f.get_ascent(size) - f.get_descent(size)) * 0.5)
	if shadow > 0.0:
		var sc := Color(0.18, 0.04, 0.16, 0.3 * shadow * col.a)
		var so := Vector2(0, maxf(2.0, size * 0.07))
		if outline > 0:
			ci.draw_string_outline(f, base + so, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, sc)
		ci.draw_string(f, base + so, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, sc)
	if outline > 0:
		ci.draw_string_outline(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, Color(outline_col, outline_col.a * col.a))
	ci.draw_string(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## Sticker-style title text: thick dark outer outline, coloured inner band, white fill, drop shadow.
static func title(ci: CanvasItem, c: Vector2, s: String, size: int, col: Color, alpha: float = 1.0) -> void:
	var f := font(700)
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var base := Vector2(c.x - w * 0.5, c.y + (f.get_ascent(size) - f.get_descent(size)) * 0.5)
	var o1 := maxi(6, size / 4)
	var o2 := maxi(3, size / 9)
	var dark := col.darkened(0.55)
	ci.draw_string_outline(f, base + Vector2(0, size * 0.08), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, o1, Color(0.15, 0.03, 0.13, 0.35 * alpha))
	ci.draw_string_outline(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, o1, Color(dark, alpha))
	ci.draw_string_outline(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, o2, Color(col, alpha))
	ci.draw_string(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1, 1, 1, alpha))


static func text_width(s: String, size: int, weight: int = 700) -> float:
	return font(weight).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
