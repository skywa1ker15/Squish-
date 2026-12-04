extends Control
## Chunky candy slider (touch friendly). Emits value_changed while dragging and drag_ended on release.

signal value_changed(value: float)
signal drag_ended(value: float)

var min_value := 0.0
var max_value := 1.0
var step := 0.01
var value := 0.5:
	set(v):
		value = clampf(v, min_value, max_value)
		queue_redraw()
var fill_color := Color("ff6fa8")
var _dragging := false


func _init() -> void:
	custom_minimum_size = Vector2(300, 72)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func set_value_no_signal(v: float) -> void:
	value = v


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_dragging = true
			_set_from_x(mb.position.x)
			accept_event()
		elif _dragging:
			_dragging = false
			drag_ended.emit(value)
			accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm != null and _dragging:
		_set_from_x(mm.position.x)
		accept_event()


func _set_from_x(x: float) -> void:
	var pad := size.y * 0.5
	var f := clampf((x - pad) / maxf(size.x - pad * 2.0, 1.0), 0.0, 1.0)
	var v := lerpf(min_value, max_value, f)
	if step > 0.0:
		v = snappedf(v, step)
	if not is_equal_approx(v, value):
		value = v
		value_changed.emit(value)


func _draw() -> void:
	var h := size.y
	var pad := h * 0.5
	var th := h * 0.36
	var ty := (h - th) * 0.5
	var f := (value - min_value) / maxf(max_value - min_value, 0.0001)
	var track := StyleBoxFlat.new()
	track.bg_color = Color("f1dfe9")
	track.set_corner_radius_all(int(th * 0.5))
	track.border_color = Color("e2c8d6")
	track.border_width_top = 4
	track.anti_aliasing_size = 1.2
	draw_style_box(track, Rect2(pad - th * 0.5, ty, size.x - pad * 2.0 + th, th))
	var kx := pad + (size.x - pad * 2.0) * f
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(int(th * 0.5))
	fill.border_color = fill_color.darkened(0.15)
	fill.border_width_bottom = 4
	fill.anti_aliasing_size = 1.2
	draw_style_box(fill, Rect2(pad - th * 0.5, ty, kx - pad + th, th))
	# knob
	var kr := h * 0.4 * (1.08 if _dragging else 1.0)
	var c := Vector2(kx, h * 0.5)
	_aa_disc(c + Vector2(0, 4), kr, Color(0.35, 0.08, 0.28, 0.2))
	_aa_disc(c, kr, fill_color.darkened(0.12))
	_aa_disc(c - Vector2(0, 3), kr * 0.92, Color.WHITE)
	_aa_disc(c - Vector2(0, 3), kr * 0.42, fill_color)
	draw_arc(c - Vector2(kr * 0.28, kr * 0.38), kr * 0.36, PI * 1.05, PI * 1.6, 10, Color(1, 1, 1, 0.9), 3.0, true)


func _aa_disc(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 32:
		pts.append(c + Vector2.from_angle(TAU * i / 32.0) * r)
	draw_colored_polygon(pts, col)
	pts.append(pts[0])
	draw_polyline(pts, col, 1.2, true)
