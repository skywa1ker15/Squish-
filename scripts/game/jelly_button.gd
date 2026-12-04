extends Control
## Glossy jelly button used by the pause menu and results panel (single touch via emulated mouse).
## Squashes on press, springs back with overshoot, plays "ui_click" + light haptic.
## toggle_mode: shows on/off (off = greyed with a slash) and flips `on` when pressed.

const Art := preload("res://scripts/game/game_art.gd")

signal pressed

var text := ""
var icon := ""
var color := Art.C_PINK
var text_color := Color.WHITE
var font_size := 40
var circle := false           ## circular icon button
var toggle_mode := false
var on := true

var _held := false
var _scale := 1.0
var _sv := 0.0
var _t := 0.0


static func make(p_text: String, p_icon: String, p_color: Color, p_size: Vector2, p_font: int = 40) -> Control:
	var b: Control = load("res://scripts/game/jelly_button.gd").new()
	b.text = p_text
	b.icon = p_icon
	b.color = p_color
	b.font_size = p_font
	b.custom_minimum_size = p_size
	b.size = p_size
	if p_color.get_luminance() > 0.8:
		b.text_color = Art.C_TEXT
	return b


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	pivot_offset = size * 0.5


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_held = true
			_sv -= 5.0
			accept_event()
		elif _held:
			_held = false
			_sv += 4.0
			accept_event()
			if Rect2(Vector2.ZERO, size).grow(16.0).has_point(mb.position):
				activate()


## Programmatic press (tests / keyboard).
func activate() -> void:
	if toggle_mode:
		on = not on
		Audio.play_sfx("ui_toggle")
	else:
		Audio.play_sfx("ui_click")
	Audio.haptic("light")
	pressed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		pivot_offset = size * 0.5
	elif what == NOTIFICATION_MOUSE_EXIT:
		_held = false


func _process(delta: float) -> void:
	_t += delta
	var tgt := 0.9 if _held else 1.0
	_sv += ((tgt - _scale) * 420.0 - _sv * 17.0) * delta
	_scale += _sv * delta
	scale = Vector2(1.0 + (1.0 - _scale) * 0.4, _scale)
	queue_redraw()


func _draw() -> void:
	var col := color if (on or not toggle_mode) else color.lerp(Color("c8b9cf"), 0.75)
	var r := Rect2(Vector2(4, 2), size - Vector2(8, 10))
	if circle:
		var rad := minf(r.size.x, r.size.y) * 0.5
		Art.glossy_disc(self, r.get_center(), rad, col, 1.0)
		var ic := text_color if col.get_luminance() < 0.8 else Art.C_TEXT
		Art.icon(self, icon, r.get_center() + Vector2(0, 2), rad * 0.95, Color(0.2, 0.05, 0.18, 0.22))
		Art.icon(self, icon, r.get_center(), rad * 0.95, ic)
		if toggle_mode and not on:
			draw_line(r.get_center() + Vector2(-rad * 0.55, -rad * 0.55), r.get_center() + Vector2(rad * 0.55, rad * 0.55), Color("ff4f7b"), 7.0, true)
		return
	Art.glossy_rrect(self, r, minf(r.size.y * 0.5, 44.0), col, col.darkened(0.4), 1.0, 1.0)
	var tw := Art.text_width(text, font_size, 700)
	var iw := font_size * 1.1 if icon != "" else 0.0
	var gap := 14.0 if icon != "" else 0.0
	var x0 := r.get_center().x - (tw + iw + gap) * 0.5
	var cy := r.get_center().y
	var oc := col.darkened(0.45)
	if icon != "":
		Art.icon(self, icon, Vector2(x0 + iw * 0.5, cy + 2.0), iw, Color(0.2, 0.05, 0.18, 0.22))
		Art.icon(self, icon, Vector2(x0 + iw * 0.5, cy), iw, text_color)
	var outline := 7 if text_color.get_luminance() > 0.7 else 0
	Art.text(self, Vector2(x0 + iw + gap + tw * 0.5, cy), text, font_size, text_color, outline, oc, 700)
