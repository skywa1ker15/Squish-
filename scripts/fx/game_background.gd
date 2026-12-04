class_name GameBackground
extends CanvasLayer
## layer = -10. Full-screen animated theme background (shader) + ambient particles + speed streaks.
## Theme changes cross-fade (shader + ambient) over FADE_TIME.

const SHADER := preload("res://assets/shaders/background.gdshader")
const U := preload("res://scripts/fx/fx_util.gd")
const Ambient := preload("res://scripts/fx/ambient_particles.gd")
const FADE_TIME := 0.9

var theme_id := ""

var _view := Vector2(720, 1280)
var _cur: Control = null        # holder: ColorRect + ambient
var _old: Control = null
var _fade := 1.0
var _scroll := 0.0
var _speed := 0.0


func _init() -> void:
	layer = -10


func _ready() -> void:
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()
	if theme_id == "":
		set_theme("candy", true)


func _on_resize() -> void:
	if not is_inside_tree():
		return
	_view = get_viewport().get_visible_rect().size
	for h in [_cur, _old]:
		if h != null:
			_fit(h)


func set_theme(p_theme_id: String, instant: bool = false) -> void:
	var id := p_theme_id if ThemeStyles.IDS.has(p_theme_id) else "candy"
	if is_inside_tree():
		_view = get_viewport().get_visible_rect().size
	if id == theme_id and _cur != null:
		return
	theme_id = id
	if _old != null:
		_old.queue_free()
		_old = null
	var h := _make_holder(id)
	add_child(h)
	if _cur == null or instant:
		if _cur != null:
			_cur.queue_free()
		_cur = h
		_fade = 1.0
		h.modulate.a = 1.0
	else:
		_old = _cur
		_cur = h
		_fade = 0.0
		h.modulate.a = 0.0


## Scroll distance in px (parallax) and speed 0..1 (ambient intensity/streaks).
func set_scroll(px: float, speed01: float = 0.0) -> void:
	var d := px - _scroll
	_scroll = px
	_speed = clampf(speed01, 0.0, 1.0)
	for h in [_cur, _old]:
		if h == null:
			continue
		var rect: ColorRect = h.get_meta("rect")
		var mat := rect.material as ShaderMaterial
		mat.set_shader_parameter("scroll", px)
		mat.set_shader_parameter("speed", _speed)
		var amb: Node2D = h.get_meta("amb")
		amb.apply_scroll(d)
		amb.speed01 = _speed


func get_style() -> Dictionary:
	return ThemeStyles.get_style(theme_id if theme_id != "" else "candy")


func _process(delta: float) -> void:
	if _old != null:
		_fade = minf(_fade + delta / FADE_TIME, 1.0)
		_cur.modulate.a = smoothstep(0.0, 1.0, _fade)
		if _fade >= 1.0:
			_old.queue_free()
			_old = null


func _make_holder(id: String) -> Control:
	var st: Dictionary = ThemeStyles.get_style(id)
	var h := Control.new()
	h.name = "Bg_" + id
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rect := ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = Color.WHITE
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	U.apply_bg_params(mat, st)
	mat.set_shader_parameter("scroll", _scroll)
	mat.set_shader_parameter("time_offset", float(ThemeStyles.IDS.find(id)) * 7.3)
	rect.material = mat
	h.add_child(rect)
	var amb: Node2D = Ambient.new()
	h.add_child(amb)
	amb.configure(String(st.ambient), st.ambient_colors, Rect2(Vector2.ZERO, _view))
	amb.speed01 = _speed
	h.set_meta("rect", rect)
	h.set_meta("amb", amb)
	_fit(h)
	return h


func _fit(h: Control) -> void:
	h.position = Vector2.ZERO
	h.size = _view
	var rect: ColorRect = h.get_meta("rect")
	rect.position = Vector2.ZERO
	rect.size = _view
	(rect.material as ShaderMaterial).set_shader_parameter("size", _view)
	var amb: Node2D = h.get_meta("amb")
	amb.set_area(Rect2(Vector2.ZERO, _view))
