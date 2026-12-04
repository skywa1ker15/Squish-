class_name ThemePreview
extends Control
## Animated mini preview of a theme: rounded background (same shader, own material), a few ambient
## particles, and sample obstacle art (solid block, spinning hazard, droplets) in the theme palette.

const SHADER := preload("res://assets/shaders/background.gdshader")
const U := preload("res://scripts/fx/fx_util.gd")
const Ambient := preload("res://scripts/fx/ambient_particles.gd")

var theme_id := "candy"

var _st: Dictionary = {}
var _rect: ColorRect
var _mat: ShaderMaterial
var _amb: Node2D
var _art: Node2D
var _frame: Control
var _t := 0.0
var _built := false


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_rect.material = _mat
	add_child(_rect)
	_art = Node2D.new()
	_art.draw.connect(_draw_art)
	add_child(_art)
	_amb = Ambient.new()
	add_child(_amb)
	_frame = Control.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.draw.connect(_draw_frame)
	add_child(_frame)
	resized.connect(_layout)


func _ready() -> void:
	_t = randf() * 10.0
	set_theme_id(theme_id)


func set_theme_id(p: String) -> void:
	theme_id = p if ThemeStyles.IDS.has(p) else "candy"
	_st = ThemeStyles.get_style(theme_id)
	U.apply_bg_params(_mat, _st)
	_mat.set_shader_parameter("time_offset", float(ThemeStyles.IDS.find(theme_id)) * 5.1)
	_built = true
	_layout()


func _radius() -> float:
	return clampf(minf(size.x, size.y) * 0.12, 10.0, 30.0)


func _layout() -> void:
	if not _built:
		return
	var sz := size
	if sz.x < 2.0 or sz.y < 2.0:
		sz = custom_minimum_size
	if sz.x < 2.0 or sz.y < 2.0:
		return
	_rect.position = Vector2.ZERO
	_rect.size = sz
	_mat.set_shader_parameter("size", sz)
	_mat.set_shader_parameter("corner_radius", _radius())
	var sc := clampf(sz.y / 1280.0 * 2.2, 0.3, 1.0)
	var r := _radius()
	_amb.configure(String(_st.ambient), _st.ambient_colors, Rect2(Vector2(r * 0.4, r * 0.4), sz - Vector2(r * 0.8, r * 0.8)), sc, 1.0)
	_frame.position = Vector2.ZERO
	_frame.size = sz
	_frame.queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	var sy := size.y if size.y > 2.0 else 300.0
	_mat.set_shader_parameter("scroll", _t * sy * 0.12)
	_amb.apply_scroll(delta * sy * 0.05)
	_art.queue_redraw()


# --------------------------------------------------------------------------------------------- art

func _rrect(r: Rect2, rad: float, seg: int = 4) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var rr := minf(rad, minf(r.size.x, r.size.y) * 0.5)
	var cs := [Vector2(r.end.x - rr, r.position.y + rr), Vector2(r.end.x - rr, r.end.y - rr), Vector2(r.position.x + rr, r.end.y - rr), Vector2(r.position.x + rr, r.position.y + rr)]
	for k in 4:
		var a0 := -PI * 0.5 + PI * 0.5 * float(k)
		for j in seg + 1:
			var a := a0 + PI * 0.5 * float(j) / float(seg)
			pts.append((cs[k] as Vector2) + Vector2(cos(a), sin(a)) * rr)
	return pts


func _draw_art() -> void:
	var sz := _rect.size
	if sz.x < 4.0:
		return
	var u := minf(sz.x, sz.y)
	var solid: Color = _st.solid
	var light: Color = _st.solid_light
	var dark: Color = _st.solid_dark
	var haz: Color = _st.hazard
	var hglow: Color = _st.hazard_glow
	var bob := sin(_t * 1.6)
	# --- solid block (left, lower) with 3D base edge + gloss
	var br := Rect2(Vector2(sz.x * 0.08, sz.y * 0.6), Vector2(sz.x * 0.44, maxf(u * 0.16, 12.0)))
	var rad := br.size.y * 0.32
	_art.draw_colored_polygon(_rrect(Rect2(br.position + Vector2(0, br.size.y * 0.16), br.size), rad), Color(0, 0, 0, 0.16))
	_art.draw_colored_polygon(_rrect(Rect2(br.position + Vector2(0, br.size.y * 0.1), br.size), rad), dark)
	_art.draw_colored_polygon(_rrect(br, rad), solid)
	var top := Rect2(br.position + Vector2(br.size.y * 0.18, br.size.y * 0.14), Vector2(br.size.x - br.size.y * 0.36, br.size.y * 0.3))
	_art.draw_colored_polygon(_rrect(top, top.size.y * 0.5), Color(light, 0.75))
	var outline := _rrect(br, rad)
	outline.append(outline[0])
	_art.draw_polyline(outline, dark.darkened(0.2), maxf(u * 0.008, 1.2), true)
	# --- second solid: wall from the right edge (mid)
	var wr := Rect2(Vector2(sz.x * 0.7, sz.y * 0.78), Vector2(sz.x * 0.34, maxf(u * 0.13, 10.0)))
	var wrad := wr.size.y * 0.32
	_art.draw_colored_polygon(_rrect(Rect2(wr.position + Vector2(0, wr.size.y * 0.1), wr.size), wrad), dark)
	_art.draw_colored_polygon(_rrect(wr, wrad), solid)
	var wtop := Rect2(wr.position + Vector2(wr.size.y * 0.18, wr.size.y * 0.14), Vector2(wr.size.x * 0.6, wr.size.y * 0.28))
	_art.draw_colored_polygon(_rrect(wtop, wtop.size.y * 0.5), Color(light, 0.7))
	# --- spinning spiky hazard (right, upper) with pulsing glow
	var hc := Vector2(sz.x * 0.68, sz.y * 0.3 + bob * u * 0.02)
	var hr := u * 0.15
	var pulse := 0.5 + 0.5 * sin(_t * 5.0)
	var tex := U.glow_tex()
	var gr := hr * (2.2 + 0.25 * pulse)
	_art.draw_texture_rect(tex, Rect2(hc - Vector2(gr, gr), Vector2(gr, gr) * 2.0), false, Color(hglow, 0.45 + 0.2 * pulse))
	var spikes := PackedVector2Array()
	var n := 10
	var rot := _t * 2.4
	for i in n * 2:
		var a := rot + TAU * float(i) / float(n * 2)
		var rr := hr if i % 2 == 0 else hr * 0.66
		spikes.append(hc + Vector2(cos(a), sin(a)) * rr)
	_art.draw_colored_polygon(spikes, haz)
	var sp2 := spikes.duplicate()
	sp2.append(spikes[0])
	_art.draw_polyline(sp2, haz.darkened(0.35), maxf(u * 0.007, 1.0), true)
	_art.draw_circle(hc, hr * 0.5, haz.darkened(0.25))
	_art.draw_circle(hc, hr * 0.34, hglow.lerp(haz, 0.3))
	_art.draw_circle(hc + Vector2(-0.12, -0.12) * hr, hr * 0.12, Color(1, 1, 1, 0.7))
	# --- droplets bobbing
	var drops: Array = _st.droplet_colors
	var dpos := [Vector2(0.28, 0.3), Vector2(0.42, 0.44), Vector2(0.56, 0.62)]
	for i in 3:
		var c: Color = drops[i % drops.size()]
		var p := Vector2(sz.x * dpos[i].x, sz.y * dpos[i].y + sin(_t * 2.2 + float(i) * 1.7) * u * 0.02)
		_draw_drop(p, u * 0.048, c)


func _draw_drop(p: Vector2, r: float, c: Color) -> void:
	var tex := U.glow_tex()
	_art.draw_texture_rect(tex, Rect2(p - Vector2(r, r) * 2.0, Vector2(r, r) * 4.0), false, Color(c, 0.35))
	var pts := PackedVector2Array()
	pts.append(p + Vector2(0, -r * 1.85))
	for i in 13:
		var a := -PI * 0.5 + 0.72 + (TAU - 1.44) * float(i) / 12.0
		pts.append(p + Vector2(cos(a), sin(a)) * r)
	_art.draw_colored_polygon(pts, c)
	var cl := pts.duplicate()
	cl.append(pts[0])
	_art.draw_polyline(cl, c.darkened(0.35), maxf(r * 0.12, 1.0), true)
	_art.draw_circle(p + Vector2(-0.32, -0.25) * r, r * 0.26, Color(1, 1, 1, 0.75))


func _draw_frame() -> void:
	var sz := _frame.size
	if sz.x < 4.0:
		return
	var r := _radius()
	var pts := _rrect(Rect2(Vector2(1.5, 1.5), sz - Vector2(3, 3)), r - 1.5, 6)
	pts.append(pts[0])
	var dark: bool = _st.get("dark", false)
	# inner shade + rim light
	_frame.draw_polyline(pts, Color(0, 0, 0, 0.18 if dark else 0.1), 4.0, true)
	_frame.draw_polyline(pts, Color(1, 1, 1, 0.55), 2.0, true)
	# glossy top-left rim highlight
	_frame.draw_arc(Vector2(r, r), r - 4.0, PI * 1.05, PI * 1.5, 10, Color(1, 1, 1, 0.55), 2.5, true)
	_frame.draw_polyline_colors(PackedVector2Array([Vector2(r, 4.0), Vector2(sz.x * 0.6, 4.0)]), PackedColorArray([Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.0)]), 2.5, true)
	_frame.draw_polyline_colors(PackedVector2Array([Vector2(4.0, r), Vector2(4.0, sz.y * 0.4)]), PackedColorArray([Color(1, 1, 1, 0.45), Color(1, 1, 1, 0.0)]), 2.5, true)
