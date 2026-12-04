extends Control
## Modal candy dialog: dimmed backdrop, pop-in card with title, message, optional custom content and buttons.
## Usage: Dialog.open(parent, "Title", "Body", [["OK", "primary", callable], ...], content_control)
## Back (Android / Esc) closes the topmost dialog (Router checks the "ui_dialog" group first).

signal closed

var _card: PanelContainer
var _dim: ColorRect
var _closing := false
var _cancel_cb: Callable = Callable()


static func open(parent: Node, title: String, body: String, buttons: Array, content: Control = null, cancel_cb: Callable = Callable()) -> Control:
	var d: Control = (load("res://scripts/ui/ui_dialog.gd") as GDScript).new()
	d._build(title, body, buttons, content)
	d._cancel_cb = cancel_cb
	parent.add_child(d)
	return d


func _build(title: String, body: String, buttons: Array, content: Control) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group("ui_dialog")
	z_index = 50
	_dim = ColorRect.new()
	_dim.color = Color(0.22, 0.05, 0.2, 0.0)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_card = UiKit.panel(Color("fff7fb"), 48, 40)
	_card.custom_minimum_size = Vector2(600, 0)
	center.add_child(_card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 22)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	_card.add_child(vb)
	if title != "":
		var t := UiKit.label(title, 50, UiKit.C_TEXT)
		t.add_theme_font_override("font", UiKit.font(700))
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(t)
	if content != null:
		content.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		vb.add_child(content)
	if body != "":
		var b := UiKit.label(body, 32, UiKit.C_MUTED)
		b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(500, 0)
		vb.add_child(b)
	if buttons.size() > 0:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 20)
		vb.add_child(row)
		for spec in buttons:
			var txt: String = spec[0]
			var style: String = spec[1] if spec.size() > 1 else "primary"
			var cb: Callable = spec[2] if spec.size() > 2 else Callable()
			var icon_name: String = spec[3] if spec.size() > 3 else ""
			var min_sz := Vector2(240 if buttons.size() > 1 else 300, 100)
			var btn := UiKit.icon_text_button(icon_name, txt, style, 36, min_sz) if icon_name != "" else UiKit.button(txt, style, 36, min_sz)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.pressed.connect(func() -> void: _choose(cb))
			row.add_child(btn)


func _ready() -> void:
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_dim, "color:a", 0.55, 0.2)
	UiKit.pop_in(_card, 0.0)


func _choose(cb: Callable) -> void:
	if _closing:
		return
	close()
	if cb.is_valid():
		cb.call()


## Back / outside cancel.
func cancel() -> void:
	if _closing:
		return
	close()
	if _cancel_cb.is_valid():
		_cancel_cb.call()


func close() -> void:
	if _closing:
		return
	_closing = true
	remove_from_group("ui_dialog")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.pivot_offset = _card.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_dim, "color:a", 0.0, 0.18)
	tw.tween_property(_card, "scale", Vector2(0.85, 0.85), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(_card, "modulate:a", 0.0, 0.16)
	tw.chain().tween_callback(func() -> void:
		closed.emit()
		queue_free())


func _gui_input(event: InputEvent) -> void:
	# tap on the dim area outside the card cancels
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and not _card.get_global_rect().has_point(get_global_mouse_position()):
		cancel()
