extends CanvasLayer
## Pause overlay (layer 20, runs while the tree is paused): resume, restart, home and quick
## music / sound / vibration toggles. Opens with a soft pop, resumes instantly behind a short fade.

const Art := preload("res://scripts/game/game_art.gd")
const JellyButton := preload("res://scripts/game/jelly_button.gd")

signal resume_pressed
signal restart_pressed
signal home_pressed

var backdrop: ColorRect
var card: Control
var resume_btn: Control
var restart_btn: Control
var home_btn: Control
var music_btn: Control
var sfx_btn: Control
var vib_btn: Control

var is_open := false
var score_text := ""
var _anim := 0.0
var _closing := false
var _t := 0.0


func _init() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	backdrop = ColorRect.new()
	backdrop.color = Color(0.13, 0.03, 0.12, 0.6)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	card = Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size = Vector2(600, 820)
	card.draw.connect(_draw_card)
	add_child(card)
	resume_btn = JellyButton.make("RESUME", "play", Art.C_MINT, Vector2(480, 120), 46)
	restart_btn = JellyButton.make("RESTART", "restart", Art.C_SKY, Vector2(480, 104), 38)
	home_btn = JellyButton.make("HOME", "home", Color("fff3f8"), Vector2(480, 104), 38)
	music_btn = _toggle("music", Art.C_GRAPE)
	sfx_btn = _toggle("sound", Art.C_PINK)
	vib_btn = _toggle("vibrate", Art.C_CORAL)
	for b in [resume_btn, restart_btn, home_btn, music_btn, sfx_btn, vib_btn]:
		card.add_child(b)
	resume_btn.position = Vector2(60, 250)
	restart_btn.position = Vector2(60, 392)
	home_btn.position = Vector2(60, 518)
	music_btn.position = Vector2(80, 664)
	sfx_btn.position = Vector2(245, 664)
	vib_btn.position = Vector2(410, 664)
	resume_btn.pressed.connect(func() -> void: resume_pressed.emit())
	restart_btn.pressed.connect(func() -> void: restart_pressed.emit())
	home_btn.pressed.connect(func() -> void: home_pressed.emit())
	music_btn.pressed.connect(_on_music)
	sfx_btn.pressed.connect(_on_sfx)
	vib_btn.pressed.connect(_on_vib)


func _toggle(icon: String, col: Color) -> Control:
	var b: Control = JellyButton.make("", icon, col, Vector2(112, 112))
	b.circle = true
	b.toggle_mode = true
	return b


func open(p_score_text: String) -> void:
	score_text = p_score_text
	is_open = true
	_closing = false
	visible = true
	_anim = 0.0
	music_btn.on = float(Save.get_setting("music_volume", 0.8)) > 0.01
	sfx_btn.on = float(Save.get_setting("sfx_volume", 0.9)) > 0.01
	vib_btn.on = bool(Save.get_setting("vibration", true))
	_layout()


## Starts the short fade-out; emits nothing (the game already resumed).
func close() -> void:
	if not is_open:
		return
	is_open = false
	_closing = true


## Desktop: Esc / P resumes (the game's InputController is paused with the tree).
func _input(event: InputEvent) -> void:
	if not is_open or not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.pressed and not k.echo and (k.keycode == KEY_ESCAPE or k.keycode == KEY_P):
		get_viewport().set_input_as_handled()
		resume_pressed.emit()


func _layout() -> void:
	var view := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(Tuning.VIEW_W, Tuning.VIEW_H)
	card.position = (view - card.size) * 0.5
	card.pivot_offset = card.size * 0.5


func _process(delta: float) -> void:
	_t += delta
	if _closing:
		_anim = move_toward(_anim, 0.0, delta * 7.0)
		if _anim <= 0.0:
			_closing = false
			visible = false
	elif is_open:
		_anim = move_toward(_anim, 1.0, delta * 5.0)
	var e := _ease_back(_anim) if is_open else _anim
	backdrop.modulate.a = _anim
	card.modulate.a = clampf(_anim * 1.6, 0.0, 1.0)
	card.scale = Vector2.ONE * lerpf(0.82, 1.0, e)
	card.queue_redraw()


func _ease_back(x: float) -> float:
	var c1 := 1.9
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)


func _draw_card() -> void:
	var r := Rect2(Vector2(0, 40), card.size - Vector2(0, 40))
	Art.glossy_rrect(card, r, 56.0, Color("fff7fb"), Color(0.29, 0.1, 0.27, 0.25), 1.6, 0.0)
	# header ribbon
	var hr := Rect2(Vector2(90, 0), Vector2(card.size.x - 180, 110))
	Art.glossy_rrect(card, hr, 55.0, Art.C_PINK, Art.C_PINK.darkened(0.4), 1.0, 1.0)
	Art.text(card, hr.get_center() + Vector2(0, -2), "PAUSED", 60, Color.WHITE, 12, Art.C_PINK.darkened(0.5), 700, 1.0)
	# little blob drops on the ribbon
	for i in 3:
		var x := hr.position.x + 60.0 + i * (hr.size.x - 120.0) * 0.5
		var y := hr.end.y - 4.0 + 6.0 * sin(_t * 2.0 + i)
		card.draw_circle(Vector2(x, y), 9.0 - i % 2 * 3.0, Art.C_PINK.darkened(0.05))
	if score_text != "":
		Art.text(card, Vector2(card.size.x * 0.5, 180), score_text, 40, Art.C_TEXT, 0, Color.BLACK, 700)
	for p in [[music_btn, "Music"], [sfx_btn, "Sound"], [vib_btn, "Vibrate"]]:
		var b: Control = p[0]
		Art.text(card, b.position + Vector2(b.size.x * 0.5, b.size.y + 12), p[1], 22, Color(Art.C_TEXT, 0.75), 0, Color.BLACK, 600)


func _on_music() -> void:
	_flip_volume("music_volume", 0.8, music_btn.on)


func _on_sfx() -> void:
	_flip_volume("sfx_volume", 0.9, sfx_btn.on)


func _on_vib() -> void:
	Save.set_setting("vibration", vib_btn.on)
	if vib_btn.on:
		Audio.haptic("medium")


func _flip_volume(key: String, def: float, now_on: bool) -> void:
	if now_on:
		var prev := float(Save.get_setting(key + "_restore", def))
		Save.set_setting(key, prev if prev > 0.01 else def)
	else:
		var cur := float(Save.get_setting(key, def))
		if cur > 0.01:
			Save.set_setting(key + "_restore", cur)
		Save.set_setting(key, 0.0)
	Audio.apply_settings()
