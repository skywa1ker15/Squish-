extends Control
## Rounded candy progress bar with glossy fill and optional "x / y" text.

var value := 0.0:
	set(v):
		value = v
		queue_redraw()
var max_value := 1.0:
	set(v):
		max_value = v
		queue_redraw()
var fill_color := Color("ff6fa8"):
	set(v):
		fill_color = v
		queue_redraw()
var track_color := Color("f3e3ec")
var show_text := true
var text_override := ""
var font_size := 22
var _anim := 0.0
var _shown := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(120, 34)


## Animate fill from 0 to the current value.
func animate_in(delay: float = 0.0) -> void:
	_shown = 0.0
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_method(func(v: float) -> void:
		_shown = v
		queue_redraw(), 0.0, 1.0, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _ready() -> void:
	_shown = 1.0


func _draw() -> void:
	var h := size.y
	var r := h * 0.5
	var track := StyleBoxFlat.new()
	track.bg_color = track_color
	track.set_corner_radius_all(int(r))
	track.corner_detail = 10
	track.anti_aliasing_size = 1.2
	track.border_color = track_color.darkened(0.08)
	track.border_width_top = 3
	draw_style_box(track, Rect2(Vector2.ZERO, size))
	var f := clampf(value / maxf(max_value, 0.0001), 0.0, 1.0) * _shown
	if f > 0.0:
		var w := maxf(size.x * f, h)
		var fill := StyleBoxFlat.new()
		fill.bg_color = fill_color
		fill.set_corner_radius_all(int(r))
		fill.corner_detail = 10
		fill.anti_aliasing_size = 1.2
		fill.border_color = fill_color.darkened(0.15)
		fill.border_width_bottom = int(h * 0.16)
		draw_style_box(fill, Rect2(0, 0, w, h))
		var gl := StyleBoxFlat.new()
		gl.bg_color = Color(1, 1, 1, 0.35)
		gl.set_corner_radius_all(int(h * 0.18))
		gl.anti_aliasing_size = 1.0
		if w > h * 0.8:
			draw_style_box(gl, Rect2(h * 0.3, h * 0.14, w - h * 0.6, h * 0.24))
	if show_text:
		var t := text_override if text_override != "" else "%s / %s" % [UiKit.fmt(int(value)), UiKit.fmt(int(max_value))]
		var fnt := UiKit.font(700)
		var tw := fnt.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var pos := Vector2((size.x - tw) * 0.5, h * 0.5 + font_size * 0.36)
		draw_string_outline(fnt, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 6, Color(UiKit.C_TEXT, 0.85))
		draw_string(fnt, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
