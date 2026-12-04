extends PanelContainer
## One day of the 7-day login calendar. States: claimed / today / future. Day 7 is the big gift tile.

var day := 1
var state := "future"
var _icon: UiIcon
var _amount: Label
var _title: Label
var _check: Control
var _t := 0.0


func setup(p_day: int, sz: Vector2) -> void:
	day = p_day
	custom_minimum_size = sz
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 0)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vb)
	_title = UiKit.label("DAY %d" % day, 20, UiKit.C_MUTED)
	_title.add_theme_font_override("font", UiKit.font(700))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_title)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 0)
	vb.add_child(hb)
	_icon = UiIcon.make("gift" if day == 7 else "coin", sz.y * 0.4, UiKit.C_PINK if day == 7 else Color.WHITE)
	hb.add_child(_icon)
	if day == 7 and not Progress.daily_reward_item_preview().is_empty():
		var plus := UiKit.label("+", 30, UiKit.C_TEXT)
		plus.add_theme_font_override("font", UiKit.font(700))
		plus.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hb.add_child(plus)
		hb.add_child(UiIcon.make("coin", sz.y * 0.4))
	_amount = UiKit.label(str(Progress.daily_reward_coins(day)), 26, UiKit.C_TEXT)
	_amount.add_theme_font_override("font", UiKit.font(700))
	_amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if day == 7 and not Progress.daily_reward_item_preview().is_empty():
		_amount.text = "%d + GIFT" % Progress.daily_reward_coins(day)
	vb.add_child(_amount)
	_check = PanelContainer.new()
	var csb := StyleBoxFlat.new()
	csb.bg_color = UiKit.C_MINT
	csb.set_corner_radius_all(24)
	csb.border_color = Color.WHITE
	csb.set_border_width_all(3)
	csb.set_content_margin_all(5)
	csb.anti_aliasing_size = 1.2
	_check.add_theme_stylebox_override("panel", csb)
	_check.add_child(UiIcon.make("check", 26, Color.WHITE))
	_check.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_check.top_level = false
	add_child(_check)
	set_state("future")


func _style(bg: Color, border: Color, bw: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(26)
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.border_width_bottom = bw + 5
	sb.set_content_margin_all(6)
	sb.anti_aliasing_size = 1.2
	return sb


func set_state(s: String) -> void:
	state = s
	match s:
		"claimed":
			add_theme_stylebox_override("panel", _style(Color("e3f8f1"), Color("bfeadb"), 0))
			_title.add_theme_color_override("font_color", UiKit.C_MINT.darkened(0.2))
			modulate = Color(1, 1, 1, 0.85)
		"today":
			add_theme_stylebox_override("panel", _style(Color("fff3c4"), Color("ffb31a"), 5))
			_title.add_theme_color_override("font_color", Color("c77d00"))
			modulate = Color.WHITE
		_:
			add_theme_stylebox_override("panel", _style(Color("f7eef3"), Color("eadbe3"), 0))
			_title.add_theme_color_override("font_color", UiKit.C_MUTED)
			modulate = Color.WHITE
	_check.visible = s == "claimed"
	set_process(s == "today")
	scale = Vector2.ONE


func _process(delta: float) -> void:
	_t += delta
	pivot_offset = size * 0.5
	var k := 1.0 + 0.04 * sin(_t * 5.0)
	scale = Vector2(k, k)


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN and _check != null:
		# PanelContainer stretches children; keep the check badge small in the corner
		_check.size = _check.get_combined_minimum_size()
		_check.position = Vector2(size.x - _check.size.x - 4, 4)


func celebrate() -> void:
	pivot_offset = size * 0.5
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector2(1.2, 1.2), 0.12)
	tw.tween_property(self, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	if _check.visible:
		_check.pivot_offset = _check.size * 0.5
		var t2 := create_tween()
		t2.tween_property(_check, "scale", Vector2.ONE, 0.5).from(Vector2(0.2, 0.2)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
