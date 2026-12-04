extends Control
## Wobbly "SQUISH" logo: per-letter bounce/squash wave, chunky plum outline with a 3D extrusion, candy gradient
## fill (shader on a child so the outline stays unshaded), sweeping shine, tap to make the letters jump.

const FILL_SHADER := preload("res://assets/shaders/logo_fill.gdshader")

var text := "SQUISH"
var font_size := 150
var outline := 30
var colors := [Color("fff0f7"), Color("ff7fb8"), Color("e83f86")]

var _t := 0.0
var _kick := PackedFloat32Array()
var _fill: Control
var _mat: ShaderMaterial
var _font: Font
var _adv := PackedFloat32Array()
var _total := 0.0


class Fill extends Control:
	var logo: Control
	func _draw() -> void:
		logo._draw_letters(self, false)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = UiKit.font(700)


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = FILL_SHADER
	_fill = Fill.new()
	_fill.logo = self
	_fill.material = _mat
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_fill)
	_measure()
	custom_minimum_size = Vector2(_total + outline * 2.0, font_size * 1.1)
	_mat.set_shader_parameter("top_color", colors[0])
	_mat.set_shader_parameter("mid_color", colors[1])
	_mat.set_shader_parameter("bottom_color", colors[2])


func _measure() -> void:
	_adv.resize(text.length())
	_kick.resize(text.length())
	_total = 0.0
	for i in text.length():
		var w := _font.get_string_size(text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		_adv[i] = w - font_size * 0.02
		_kick[i] = 0.0
		_total += _adv[i]


func _process(delta: float) -> void:
	_t += delta
	for i in _kick.size():
		_kick[i] = maxf(_kick[i] - delta * 1.8, 0.0)
	var sweep := fmod(_t * 0.35, 2.4) - 0.6
	_mat.set_shader_parameter("shine", sweep)
	# glyph-local coordinates (draw transforms are not part of VERTEX): baseline at y = 0
	_mat.set_shader_parameter("y_top", -font_size * 0.74)
	_mat.set_shader_parameter("y_bottom", font_size * 0.02)
	queue_redraw()
	_fill.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		var x0 := (size.x - _total) * 0.5
		for i in text.length():
			var dist := absf(mb.position.x - (x0 + _adv[i] * 0.5))
			x0 += _adv[i]
			_kick[i] = maxf(_kick[i], clampf(1.0 - dist / 260.0, 0.2, 1.0))
		var audio := get_node_or_null("/root/Audio")
		if audio != null:
			audio.play_sfx("boing", randf_range(1.0, 1.25))
			audio.haptic("light")
		accept_event()


func _letter_xform(i: int) -> Transform2D:
	var x0 := (size.x - _total) * 0.5
	for k in i:
		x0 += _adv[k]
	var base := size.y * 0.5 + font_size * 0.36
	var ph := _t * 2.6 - i * 0.55
	var wave := sin(ph)
	var hop := maxf(wave, 0.0)
	var k2 := _kick[i]
	var jump := -hop * hop * font_size * 0.07 - sin(k2 * PI) * font_size * 0.35 * k2
	var sq := 1.0 + (0.05 * sin(ph * 2.0 + 1.0)) + k2 * 0.12 * sin(k2 * 14.0)
	var sx := 1.0 / sqrt(maxf(sq, 0.6))
	var rot := sin(ph * 0.5 + i) * 0.045 + k2 * 0.2 * sin(k2 * 9.0)
	var cx := x0 + _adv[i] * 0.5
	# pivot at the glyph bottom centre so squash plants the letter on the baseline
	var xf := Transform2D(rot, Vector2(sx, sq), 0.0, Vector2(cx, base + jump))
	return xf


func _draw() -> void:
	_draw_letters(self, true)


func _draw_letters(ci: CanvasItem, outline_pass: bool) -> void:
	for i in text.length():
		var xf := _letter_xform(i)
		ci.draw_set_transform_matrix(xf)
		var p := Vector2(-_adv[i] * 0.5, 0)
		var ch := text[i]
		if outline_pass:
			# 3D extrusion + outline
			for d in [14.0, 10.0, 6.0]:
				ci.draw_string_outline(_font, p + Vector2(0, d), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline, Color("3a0f33"))
			ci.draw_string(_font, p + Vector2(0, 14.0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color("3a0f33"))
			ci.draw_string_outline(_font, p, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline, UiKit.C_OUTLINE)
			ci.draw_string_outline(_font, p, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, int(outline * 0.35), Color("ffffff"))
		else:
			ci.draw_string(_font, p, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
