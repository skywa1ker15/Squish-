extends PanelContainer
## Coin ("Goo") counter pill. Live-updates from Save.coins_changed with a count-up tick and a bounce.

var _label: Label
var _icon: Control
var _shown := 0
var _tw: Tween


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.96)
	sb.set_corner_radius_all(100)
	sb.border_color = Color("f2c94c")
	sb.border_width_bottom = 6
	sb.shadow_color = Color(0.35, 0.1, 0.25, 0.18)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 5)
	sb.content_margin_left = 10
	sb.content_margin_right = 26
	sb.content_margin_top = 6
	sb.content_margin_bottom = 10
	sb.anti_aliasing_size = 1.2
	add_theme_stylebox_override("panel", sb)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hb)
	_icon = UiIcon.make("coin", 50)
	hb.add_child(_icon)
	_label = UiKit.label("0", 36, UiKit.C_TEXT)
	_label.add_theme_font_override("font", UiKit.font(700))
	_label.custom_minimum_size = Vector2(70, 0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(_label)


func _ready() -> void:
	_shown = Save.coins
	_label.text = GameData.format_int(_shown)
	Save.coins_changed.connect(_on_coins)
	resized.connect(func() -> void: pivot_offset = size * 0.5)


func _on_coins(c: int) -> void:
	if not is_inside_tree():
		return
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	var from := _shown
	_tw.tween_method(_set_shown, float(from), float(c), clampf(absf(c - from) / 300.0, 0.25, 0.9)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	pivot_offset = size * 0.5
	var bt := create_tween()
	bt.tween_property(self, "scale", Vector2(1.12, 0.92), 0.08)
	bt.tween_property(self, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_icon.pivot_offset = _icon.size * 0.5
	var it := create_tween()
	it.tween_property(_icon, "rotation", TAU, 0.45).from(0.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _set_shown(v: float) -> void:
	_shown = int(round(v))
	_label.text = GameData.format_int(_shown)


## Global centre of the coin icon (for fly-to-pill coin animations).
func coin_global_center() -> Vector2:
	return _icon.get_global_rect().get_center()
