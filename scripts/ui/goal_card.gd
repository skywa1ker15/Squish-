extends Button
## Menu "short-term objectives" card: NEXT GOAL (score target above your best + its Goo reward, progress from
## best) and the 3 active missions at a glance as progress rings. Tap -> Missions screen.

const BarScript := preload("res://scripts/ui/candy_bar.gd")


class Ring extends Control:
	var frac := 0.0
	var done := false
	var col := Color("ff6fa8")
	var _shown := 0.0
	var _icon: UiIcon

	func setup(icon_name: String, p_frac: float, p_done: bool, p_col: Color) -> void:
		frac = clampf(p_frac, 0.0, 1.0)
		done = p_done
		col = UiKit.C_MINT if done else p_col
		custom_minimum_size = Vector2(72, 72)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon = UiIcon.make("check" if done else icon_name, 34, col.darkened(0.1) if not done else Color.WHITE)
		add_child(_icon)
		_icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		_icon.offset_left = 19
		_icon.offset_top = 19
		_icon.offset_right = -19
		_icon.offset_bottom = -19

	func grow(delay: float) -> void:
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_method(func(v: float) -> void:
			_shown = v
			queue_redraw(), 0.0, 1.0, 0.8).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 5.0
		if done:
			draw_circle(c, r + 3.0, col)
		else:
			draw_circle(c, r, Color(col, 0.12))
			draw_arc(c, r, 0, TAU, 40, Color("f0dde8"), 7.0, true)
			var f := frac * _shown
			if f > 0.0:
				draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * f, 40, col, 7.0, true)


var rings: Array = []
var _goal_label: Label
var _bar: Control


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(0, 128)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.95)
	sb.set_corner_radius_all(38)
	sb.corner_detail = 10
	sb.border_color = Color("ecd3e1")
	sb.border_width_bottom = 8
	sb.shadow_color = Color(0.35, 0.08, 0.28, 0.16)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 8)
	sb.anti_aliasing_size = 1.2
	var sbp := sb.duplicate() as StyleBoxFlat
	sbp.bg_color = Color("fff3f8")
	sbp.border_width_bottom = 4
	for st in ["normal", "hover", "focus", "disabled"]:
		add_theme_stylebox_override(st, sb)
	add_theme_stylebox_override("pressed", sbp)
	add_theme_stylebox_override("hover_pressed", sbp)
	UiKit.add_press_feedback(self)


func _ready() -> void:
	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 22
	hb.offset_right = -18
	hb.offset_top = 10
	hb.offset_bottom = -16
	hb.add_theme_constant_override("separation", 14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hb)
	# --- next goal
	var goal: Dictionary = Progress.get_next_goal()
	var gv := VBoxContainer.new()
	gv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gv.alignment = BoxContainer.ALIGNMENT_CENTER
	gv.add_theme_constant_override("separation", 2)
	gv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(gv)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gv.add_child(top)
	var cap := UiKit.label("NEXT GOAL", 19, Color("e39a12"))
	cap.add_theme_font_override("font", UiKit.font(700))
	top.add_child(cap)
	var rw := UiKit.chip("+%s" % UiKit.fmt(int(goal["reward"])), Color("fff1c2"), Color("a35f00"), "coin", 18)
	top.add_child(rw)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gv.add_child(row)
	var tro := UiIcon.make("trophy", 36, Color("ffb31a"))
	tro.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tro)
	_goal_label = UiKit.label(UiKit.fmt(int(goal["score"])), 38, UiKit.C_TEXT)
	_goal_label.add_theme_font_override("font", UiKit.font(700))
	row.add_child(_goal_label)
	_bar = BarScript.new()
	_bar.custom_minimum_size = Vector2(0, 22)
	_bar.show_text = Save.best_score > 0
	_bar.font_size = 15
	_bar.text_override = "BEST %s" % UiKit.fmt(Save.best_score)
	_bar.fill_color = Color("ffc531")
	_bar.max_value = float(goal["score"])
	_bar.value = float(Save.best_score)
	gv.add_child(_bar)
	# --- divider
	var div := ColorRect.new()
	div.color = Color("f0dde8")
	div.custom_minimum_size = Vector2(4, 0)
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(div)
	# --- missions at a glance
	var mv := VBoxContainer.new()
	mv.alignment = BoxContainer.ALIGNMENT_CENTER
	mv.add_theme_constant_override("separation", 2)
	mv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(mv)
	var ms: Array = Progress.get_active_missions()
	var done := 0
	for m in ms:
		if bool(m["done"]):
			done += 1
	var mc := UiKit.label("MISSIONS  %d/%d" % [done, ms.size()], 19, Color("1fa587"))
	mc.add_theme_font_override("font", UiKit.font(700))
	mc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mv.add_child(mc)
	var rr := HBoxContainer.new()
	rr.add_theme_constant_override("separation", 4)
	rr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mv.add_child(rr)
	var cols := [Color("ff6fa8"), Color("5ab8ff"), Color("9b6bff")]
	for i in ms.size():
		var m: Dictionary = ms[i]
		var ring := Ring.new()
		ring.setup(str(m.get("icon", "target")), float(m["progress"]) / maxf(float(m["target"]), 1.0), bool(m["done"]), cols[i % 3])
		rr.add_child(ring)
		rings.append(ring)
		ring.grow(0.45 + i * 0.1)
	_bar.animate_in(0.4)
