extends Button
## Animated pill switch. Pressing flips `value` and emits value_toggled.

signal value_toggled(on: bool)

var value := false:
	set(v):
		value = v
		_animate()
var on_color := Color("3fd8b4")
var _k := 0.0   # 0 = off, 1 = on (animated)
var _tw: Tween


func _init() -> void:
	custom_minimum_size = Vector2(124, 68)
	flat = true
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	for s in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		add_theme_stylebox_override(s, StyleBoxEmpty.new())
	pressed.connect(_on_pressed)


func set_value_no_anim(v: bool) -> void:
	value = v
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_k = 1.0 if v else 0.0
	queue_redraw()


func _on_pressed() -> void:
	value = not value
	var audio := get_node_or_null("/root/Audio")
	if audio != null:
		audio.play_sfx("ui_toggle", 1.1 if value else 0.9)
		audio.haptic("light")
	value_toggled.emit(value)


func _animate() -> void:
	if not is_inside_tree():
		_k = 1.0 if value else 0.0
		queue_redraw()
		return
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.tween_method(_set_k, _k, 1.0 if value else 0.0, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _set_k(v: float) -> void:
	_k = v
	queue_redraw()


func _draw() -> void:
	var w := custom_minimum_size.x
	var h := custom_minimum_size.y
	var o := Vector2((size.x - w) * 0.5, (size.y - h) * 0.5)
	var off := Color("e7d6e0")
	var col := off.lerp(on_color, clampf(_k, 0.0, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(h * 0.5))
	sb.border_color = col.darkened(0.14)
	sb.border_width_top = 5
	sb.anti_aliasing_size = 1.2
	draw_style_box(sb, Rect2(o, Vector2(w, h)))
	var kr := h * 0.4
	var kx := lerpf(o.x + h * 0.5, o.x + w - h * 0.5, _k)
	var c := Vector2(kx, o.y + h * 0.5)
	_aa_disc(c + Vector2(0, 4), kr, Color(0.3, 0.05, 0.25, 0.2))
	_aa_disc(c, kr, Color.WHITE)
	draw_arc(c - Vector2(kr * 0.25, kr * 0.35), kr * 0.4, PI * 1.05, PI * 1.6, 10, Color(col, 0.5), 3.0, true)


func _aa_disc(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 32:
		pts.append(c + Vector2.from_angle(TAU * i / 32.0) * r)
	draw_colored_polygon(pts, col)
	pts.append(pts[0])
	draw_polyline(pts, col, 1.2, true)
