extends Button
## Theme card: framed live ThemePreview, name, description and state footer.

const ItemPreview := preload("res://scripts/ui/item_preview.gd")
const BackdropScript := preload("res://scripts/ui/ui_backdrop.gd")

var kind := "theme"
var item_id := ""
var preview: Control
var _footer: CenterContainer
var _check: Control
var _lock: Control


func setup(id: String, card_size: Vector2) -> void:
	item_id = id
	custom_minimum_size = card_size
	focus_mode = Control.FOCUS_NONE
	UiKit.add_press_feedback(self, "")
	var it: Dictionary = GameData.get_item("theme", id)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 12
	vb.offset_right = -12
	vb.offset_top = 12
	vb.offset_bottom = -18
	vb.add_theme_constant_override("separation", 4)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vb)
	var frame := Control.new()
	var ps := Vector2(card_size.x - 24, card_size.y * 0.56)
	frame.custom_minimum_size = ps
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(frame)
	# palette backdrop behind the preview (also a graceful fallback)
	var bd: ColorRect = BackdropScript.new()
	frame.add_child(bd)
	bd.set_theme_id(id)
	bd.set_vignette(0.0)
	preview = ItemPreview.make("theme", id, ps)
	frame.add_child(preview)
	# rounded corner mask in the card colour
	var mask := _CornerMask.new()
	mask.radius = 26.0
	mask.color = Color(1, 1, 1, 0.96)
	mask.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_child(mask)
	var nm := UiKit.label(str(it.get("name", id)), 30, UiKit.C_TEXT)
	nm.add_theme_font_override("font", UiKit.font(700))
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.custom_minimum_size = Vector2(ps.x, 0)
	vb.add_child(nm)
	var ds := UiKit.label(str(it.get("desc", "")), 20, UiKit.C_MUTED)
	ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ds.custom_minimum_size = Vector2(ps.x, 52)
	ds.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(ds)
	_footer = CenterContainer.new()
	_footer.custom_minimum_size = Vector2(0, 40)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_footer)
	_lock = PanelContainer.new()
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color(UiKit.C_TEXT, 0.78)
	lsb.set_corner_radius_all(30)
	lsb.set_content_margin_all(8)
	lsb.anti_aliasing_size = 1.2
	_lock.add_theme_stylebox_override("panel", lsb)
	_lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lock.add_child(UiIcon.make("lock", 32, Color.WHITE))
	add_child(_lock)
	_check = PanelContainer.new()
	var csb := StyleBoxFlat.new()
	csb.bg_color = UiKit.C_MINT
	csb.set_corner_radius_all(30)
	csb.border_color = Color.WHITE
	csb.set_border_width_all(4)
	csb.set_content_margin_all(7)
	csb.anti_aliasing_size = 1.2
	_check.add_theme_stylebox_override("panel", csb)
	_check.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_check.add_child(UiIcon.make("check", 34, Color.WHITE))
	add_child(_check)
	resized.connect(func() -> void:
		_lock.position = Vector2(size.x - 70, 22)
		_check.position = Vector2(size.x - 74, 18)
		_check.pivot_offset = Vector2(26, 26))
	refresh()


class _CornerMask extends Control:
	var radius := 24.0
	var color := Color.WHITE
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)
	func _draw() -> void:
		var r := radius
		var corners := [[Vector2(0, 0), Vector2(r, r), PI], [Vector2(size.x, 0), Vector2(size.x - r, r), PI * 1.5],
			[Vector2(size.x, size.y), Vector2(size.x - r, size.y - r), 0.0], [Vector2(0, size.y), Vector2(r, size.y - r), PI * 0.5]]
		for c in corners:
			var pts := PackedVector2Array([c[0]])
			for i in 11:
				var a: float = c[2] + (PI * 0.5) * i / 10.0
				pts.append(c[1] + Vector2(cos(a), sin(a)) * r)
			draw_colored_polygon(pts, color)
			var arc := PackedVector2Array()
			for i in 11:
				var a: float = c[2] + (PI * 0.5) * i / 10.0
				arc.append(c[1] + Vector2(cos(a), sin(a)) * r)
			draw_polyline(arc, color, 1.5, true)


func refresh() -> void:
	var it: Dictionary = GameData.get_item("theme", item_id)
	var owned := Save.is_owned("theme", item_id)
	var eq := Save.equipped("theme") == item_id
	var rc := GameData.rarity_color(it.get("rarity", "common"))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.96)
	sb.set_corner_radius_all(36)
	sb.corner_detail = 10
	sb.anti_aliasing_size = 1.2
	if eq:
		sb.border_color = UiKit.C_MINT
		sb.set_border_width_all(5)
		sb.border_width_bottom = 11
	else:
		sb.border_color = rc.lightened(0.35).lerp(Color("ead3df"), 0.5)
		sb.border_width_bottom = 8
	sb.shadow_color = Color(0.35, 0.08, 0.28, 0.16)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 8)
	add_theme_stylebox_override("normal", sb)
	add_theme_stylebox_override("hover", sb)
	var pr := sb.duplicate() as StyleBoxFlat
	pr.bg_color = Color("fbeef5")
	add_theme_stylebox_override("pressed", pr)
	add_theme_stylebox_override("hover_pressed", pr)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for c in _footer.get_children():
		c.queue_free()
	_lock.visible = not owned
	_check.visible = eq
	var unlock := str(it.get("unlock", "coins"))
	if eq:
		_footer.add_child(_txt("EQUIPPED", UiKit.C_MINT.darkened(0.15)))
	elif owned:
		_footer.add_child(_txt("TAP TO EQUIP", UiKit.C_MUTED))
	elif unlock == "coins":
		var price := int(it.get("price", 0))
		_footer.add_child(UiKit.price_tag(price, 28, UiKit.C_TEXT if Save.coins >= price else Color("d0485e")))
	else:
		var l := _txt(GameData.short_unlock_text(it), rc.darkened(0.25))
		_footer.add_child(l)


func _txt(t: String, c: Color) -> Label:
	var l := UiKit.label(t, 24, c)
	l.add_theme_font_override("font", UiKit.font(700))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func celebrate() -> void:
	_check.scale = Vector2(0.2, 0.2)
	var tw := create_tween()
	tw.tween_property(_check, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
