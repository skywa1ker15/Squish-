extends PanelContainer
## Segmented tab control: translucent pill track with candy buttons; the active tab is filled.

signal tab_changed(index: int)

var tabs: Array = []          # [[text, icon], ...]
var current := 0
var active_style := "primary"
var _buttons: Array = []


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.35)
	sb.set_corner_radius_all(48)
	sb.set_content_margin_all(8)
	sb.anti_aliasing_size = 1.2
	add_theme_stylebox_override("panel", sb)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(p_tabs: Array, p_current: int = 0) -> void:
	tabs = p_tabs
	current = p_current
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	add_child(hb)
	for i in tabs.size():
		var spec: Array = tabs[i]
		var b := UiKit.icon_text_button(spec[1], spec[0], "secondary", 26, Vector2(0, 80)) if spec.size() > 1 and spec[1] != "" \
			else UiKit.button(spec[0], "secondary", 26, Vector2(0, 80))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.x = 0
		var idx := i
		b.pressed.connect(func() -> void: select(idx, true))
		hb.add_child(b)
		_buttons.append(b)
	_restyle()


func select(i: int, emit: bool = true) -> void:
	if i == current and emit:
		return
	current = clampi(i, 0, tabs.size() - 1)
	_restyle()
	if emit:
		tab_changed.emit(current)


func get_tab_buttons() -> Array:
	return _buttons


func _restyle() -> void:
	for i in _buttons.size():
		var b: Button = _buttons[i]
		var st := active_style if i == current else "secondary"
		UiKit.style_button(b, st, 26, 36)
		var c: Array = UiKit.style_colors(st)
		var tc: Color = c[2] if i == current else UiKit.C_MUTED
		if b.has_meta("label"):
			var l: Label = b.get_meta("label")
			l.add_theme_color_override("font_color", tc)
			l.add_theme_color_override("font_shadow_color", c[3] if i == current else Color(0, 0, 0, 0))
		if b.has_meta("icon"):
			var ic: UiIcon = b.get_meta("icon")
			ic.color = tc
			ic.shadow = i == current
			ic.shadow_color = Color(c[3], 0.5)
		var g := b.get_node_or_null("Gloss")
		if g != null:
			g.queue_redraw()
