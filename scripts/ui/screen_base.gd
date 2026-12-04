extends Control
## Base for menu screens: animated themed backdrop, safe-area aware margins, header, content column.
## Subclasses override _build() and may override on_back() -> bool.

const BackdropScript := preload("res://scripts/ui/ui_backdrop.gd")
const DialogScript := preload("res://scripts/ui/ui_dialog.gd")
const ConfettiScript := preload("res://scripts/ui/confetti.gd")

const PAD := 28.0

var backdrop: ColorRect
var root_margin: MarginContainer
var column: VBoxContainer
var header_node: Control
var params: Dictionary = {}


func setup(p: Dictionary) -> void:
	params = p


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	backdrop = BackdropScript.new()
	add_child(backdrop)
	backdrop.set_theme_id(Save.equipped("theme"))
	root_margin = MarginContainer.new()
	root_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_margin)
	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)
	column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 22)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_margin.add_child(column)
	_build()


func _apply_safe_area() -> void:
	var m := UiKit.safe_margins(get_viewport())
	root_margin.add_theme_constant_override("margin_left", int(PAD + m.x))
	root_margin.add_theme_constant_override("margin_top", int(PAD * 0.8 + m.y))
	root_margin.add_theme_constant_override("margin_right", int(PAD + m.z))
	root_margin.add_theme_constant_override("margin_bottom", int(PAD + m.w))


## Override in subclasses.
func _build() -> void:
	pass


func add_header(title: String, with_coins: bool = true) -> Control:
	header_node = UiKit.header_with_coins(title) if with_coins else UiKit.header(title)
	column.add_child(header_node)
	UiKit.pop_in(header_node.get_node("Back"), 0.05)
	var t: Control = header_node.get_node("Title")
	UiKit.pop_in(t, 0.0)
	return header_node


## Scrollable content area filling the remaining height; returns the inner VBox.
func add_scroll(separation: int = 22) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.follow_focus = false
	sc.mouse_filter = Control.MOUSE_FILTER_PASS
	column.add_child(sc)
	var mc := MarginContainer.new()
	mc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mc.add_theme_constant_override("margin_left", 4)
	mc.add_theme_constant_override("margin_right", 4)
	mc.add_theme_constant_override("margin_top", 8)
	mc.add_theme_constant_override("margin_bottom", 30)
	mc.mouse_filter = Control.MOUSE_FILTER_PASS
	sc.add_child(mc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", separation)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.mouse_filter = Control.MOUSE_FILTER_PASS
	mc.add_child(vb)
	return vb


func dialog(title: String, body: String, buttons: Array, content: Control = null, cancel_cb: Callable = Callable()) -> Control:
	return DialogScript.open(self, title, body, buttons, content, cancel_cb)


func confetti_burst(at: Vector2, count: int = 70) -> void:
	var c: Control = ConfettiScript.new()
	c.free_when_done = true
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.z_index = 60
	add_child(c)
	c.burst(at, count, 1000.0)


## Android back / Esc. Return true when handled (Router otherwise goes to the menu).
func on_back() -> bool:
	return false


func sfx(sfx_name: String, pitch: float = 1.0) -> void:
	Audio.play_sfx(sfx_name, pitch)


## Make a Button safe inside a ScrollContainer: ignores the press if the finger travelled (scroll gesture).
static func scroll_safe(b: BaseButton) -> void:
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	b.button_down.connect(func() -> void: b.set_meta("down_at", b.get_global_mouse_position()))
	b.set_meta("scroll_safe", true)


static func was_drag(b: BaseButton) -> bool:
	if not b.has_meta("down_at") or not b.is_inside_tree():
		return false
	var d: Vector2 = b.get_meta("down_at")
	b.remove_meta("down_at")
	return d.distance_to(b.get_global_mouse_position()) > 24.0
