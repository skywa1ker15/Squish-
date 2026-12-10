extends Button
## Collection card: live preview, name, rarity accent, and state footer (price / requirement / owned / equipped).

const ItemPreview := preload("res://scripts/ui/item_preview.gd")

var kind := "skin"
var item_id := ""
var preview: Control
var _footer: Control
var _check: Control
var _lock: Control
var _name: Label
var _vb: VBoxContainer
var _preview_size := Vector2(190, 170)


func setup(p_kind: String, p_id: String, card_size: Vector2) -> void:
	kind = p_kind
	item_id = p_id
	custom_minimum_size = card_size
	focus_mode = Control.FOCUS_NONE
	UiKit.add_press_feedback(self, "")
	_preview_size = Vector2(card_size.x - 24, card_size.y - 112)
	var it: Dictionary = GameData.get_item(kind, item_id)
	_vb = VBoxContainer.new()
	_vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vb.offset_left = 10
	_vb.offset_right = -10
	_vb.offset_top = 10
	_vb.offset_bottom = -16
	_vb.add_theme_constant_override("separation", 2)
	_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vb)
	var stage := Panel.new()
	stage.custom_minimum_size = _preview_size
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ssb := StyleBoxFlat.new()
	var rc := GameData.rarity_color(it.get("rarity", "common"))
	ssb.bg_color = rc.lightened(0.82)
	ssb.set_corner_radius_all(26)
	ssb.anti_aliasing_size = 1.2
	stage.add_theme_stylebox_override("panel", ssb)
	stage.clip_contents = kind == "trail" or kind == "effect"
	_vb.add_child(stage)
	preview = ItemPreview.make(kind, item_id, _preview_size)
	stage.add_child(preview)
	_name = UiKit.label(str(it.get("name", item_id)), 25, UiKit.C_TEXT)
	_name.add_theme_font_override("font", UiKit.font(700))
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.custom_minimum_size = Vector2(card_size.x - 24, 0)
	_vb.add_child(_name)
	_footer = CenterContainer.new()
	_footer.custom_minimum_size = Vector2(0, 40)
	_footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vb.add_child(_footer)
	# rarity gem (top-left)
	var gem := UiIcon.make("sparkle", 30, rc)
	gem.position = Vector2(16, 16)
	gem.visible = it.get("rarity", "common") != "common"
	add_child(gem)
	# v1.2: "NEW" ribbon for items acquired since the collection tab was last viewed
	if Save.has_method("is_new") and Save.is_new(kind, item_id):
		var nc := UiKit.chip("NEW", Color("ff3d5e"), Color.WHITE, "", 18)
		var nsb := nc.get_theme_stylebox("panel") as StyleBoxFlat
		nsb.border_color = Color.WHITE
		nsb.set_border_width_all(3)
		nc.position = Vector2(8, 8)
		nc.rotation = -0.12
		add_child(nc)
		gem.visible = false
	_lock = PanelContainer.new()
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color(UiKit.C_TEXT, 0.78)
	lsb.set_corner_radius_all(30)
	lsb.set_content_margin_all(8)
	lsb.anti_aliasing_size = 1.2
	_lock.add_theme_stylebox_override("panel", lsb)
	_lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lock.add_child(UiIcon.make("lock", 30, Color.WHITE))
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
	_check.add_child(UiIcon.make("check", 32, Color.WHITE))
	add_child(_check)
	resized.connect(_place_badges)
	refresh()


func _place_badges() -> void:
	_lock.position = Vector2(size.x - 62, 14)
	_check.position = Vector2(size.x - 66, 8)
	_check.pivot_offset = Vector2(25, 25)


func _card_box(border: Color, bw: int, edge: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.96)
	sb.set_corner_radius_all(32)
	sb.corner_detail = 10
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.border_width_bottom = bw + 6
	sb.shadow_color = Color(0.35, 0.08, 0.28, 0.16)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 7)
	sb.anti_aliasing_size = 1.2
	if bw == 0:
		sb.border_color = edge
		sb.border_width_bottom = 7
	return sb


func refresh() -> void:
	var it: Dictionary = GameData.get_item(kind, item_id)
	var owned := Save.is_owned(kind, item_id)
	var eq := Save.equipped(kind) == item_id
	var rc := GameData.rarity_color(it.get("rarity", "common"))
	var normal := _card_box(UiKit.C_MINT, 5, Color("ead3df")) if eq else _card_box(Color.WHITE, 0, rc.lightened(0.35).lerp(Color("ead3df"), 0.5))
	add_theme_stylebox_override("normal", normal)
	add_theme_stylebox_override("hover", normal)
	var pr := normal.duplicate() as StyleBoxFlat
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
		_footer.add_child(_footer_text("EQUIPPED", UiKit.C_MINT.darkened(0.15)))
	elif owned:
		_footer.add_child(_footer_text("TAP TO EQUIP", UiKit.C_MUTED))
	elif unlock == "coins":
		var price := int(it.get("price", 0))
		var tag := UiKit.price_tag(price, 26, UiKit.C_TEXT if Save.coins >= price else Color("d0485e"))
		_footer.add_child(tag)
	else:
		var l := _footer_text(GameData.short_unlock_text(it), rc.darkened(0.25))
		l.add_theme_font_size_override("font_size", 20)
		_footer.add_child(l)
	preview.modulate = Color(1, 1, 1, 1) if owned else Color(0.92, 0.9, 0.93, 1)


func _footer_text(t: String, c: Color) -> Label:
	var l := UiKit.label(t, 22, c)
	l.add_theme_font_override("font", UiKit.font(700))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func celebrate() -> void:
	_check.scale = Vector2(0.2, 0.2)
	var tw := create_tween()
	tw.tween_property(_check, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	if preview is BlobPreview:
		(preview as BlobPreview).jiggle(0.9)
