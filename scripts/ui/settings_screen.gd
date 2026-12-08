extends "res://scripts/ui/screen_base.gd"
## Settings: music / sfx volume (live), sensitivity, vibration, screen shake, left-handed, show FPS,
## Graphics quality (Auto / Low / Medium / High, applied to Tuning.quality immediately),
## credits / about, reset progress (double confirm).

const SliderScript := preload("res://scripts/ui/candy_slider.gd")
const ToggleScript := preload("res://scripts/ui/candy_toggle.gd")
const TabBarScript := preload("res://scripts/ui/tab_bar.gd")
const QUALITY_LABELS := [["AUTO", "auto"], ["LOW", "low"], ["MEDIUM", "medium"], ["HIGH", "high"]]
const QUALITY_HINTS := {
	"auto": "Adapts to your phone to keep the game smooth.",
	"low": "Fewest effects. Best for older phones & battery.",
	"medium": "Balanced effects and performance.",
	"high": "All the glow, particles and juice.",
}

var sliders := {}
var toggles := {}
## Segmented controls (key -> tab bar). "quality": AUTO / LOW / MEDIUM / HIGH.
var segments := {}
var _quality_hint: Label
var _sens_label: Label


func _build() -> void:
	add_header("SETTINGS", false)
	var box := add_scroll(20)

	var audio := _section(box, "SOUND", 0.05)
	_slider_row(audio, "music_volume", "music", "Music", UiKit.C_PINK, 0.0, 1.0, 0.05)
	_slider_row(audio, "sfx_volume", "sound", "Sound effects", UiKit.C_SKY, 0.0, 1.0, 0.05)
	_toggle_row(audio, "vibration", "vibrate", "Vibration")

	var ctl := _section(box, "CONTROLS", 0.12)
	_slider_row(ctl, "sensitivity", "target", "Drag sensitivity", UiKit.C_GRAPE, 0.6, 1.6, 0.05)
	_toggle_row(ctl, "left_handed", "split", "Left-handed buttons")

	var disp := _section(box, "DISPLAY", 0.19)
	_quality_row(disp)
	_toggle_row(disp, "screen_shake", "bolt", "Screen shake")
	_toggle_row(disp, "show_fps", "chart", "Show FPS")

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var credits := UiKit.icon_text_button("info", "ABOUT", "sky", 32, Vector2(0, 96))
	credits.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	credits.pressed.connect(_show_credits)
	row.add_child(credits)
	var reset := UiKit.icon_text_button("restart", "RESET", "danger", 32, Vector2(0, 96))
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.pressed.connect(_confirm_reset)
	row.add_child(reset)
	UiKit.pop_in(row, 0.26)
	var ver := UiKit.label("Squish v%s" % ProjectSettings.get_setting("application/config/version", "1.0"), 22, Color(1, 1, 1, 0.85), 6, Color(UiKit.C_OUTLINE, 0.6))
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(ver)


func _section(box: VBoxContainer, title: String, delay: float) -> VBoxContainer:
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 40, 26)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	p.add_child(vb)
	var t := UiKit.label(title, 24, UiKit.C_PINK.darkened(0.05))
	t.add_theme_font_override("font", UiKit.font(700))
	vb.add_child(t)
	box.add_child(p)
	UiKit.pop_in(p, delay)
	return vb


func _icon_badge(icon_name: String, col: Color) -> Control:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(22)
	sb.border_color = col.darkened(0.18)
	sb.border_width_bottom = 5
	sb.set_content_margin_all(10)
	sb.content_margin_bottom = 14
	sb.anti_aliasing_size = 1.2
	pc.add_theme_stylebox_override("panel", sb)
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ic := UiIcon.make(icon_name, 40, Color.WHITE)
	ic.shadow = true
	ic.shadow_color = Color(col.darkened(0.45), 0.45)
	pc.add_child(ic)
	return pc


func _slider_row(parent: VBoxContainer, key: String, icon_name: String, title: String, col: Color, lo: float, hi: float, st: float) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	parent.add_child(vb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	vb.add_child(hb)
	hb.add_child(_icon_badge(icon_name, col))
	var l := UiKit.label(title, 30, UiKit.C_TEXT)
	l.add_theme_font_override("font", UiKit.font(700))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(l)
	var val := UiKit.label("", 28, UiKit.C_MUTED)
	val.add_theme_font_override("font", UiKit.font(700))
	hb.add_child(val)
	var s: Control = SliderScript.new()
	s.min_value = lo
	s.max_value = hi
	s.step = st
	s.fill_color = col
	s.value = float(Save.get_setting(key))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(s)
	var fmt := func(v: float) -> String:
		return ("%.2fx" % v) if key == "sensitivity" else ("%d%%" % int(round(v * 100.0)))
	val.text = fmt.call(s.value)
	s.value_changed.connect(func(v: float) -> void:
		val.text = fmt.call(v)
		Save.set_setting(key, v)
		if key != "sensitivity":
			Audio.apply_settings())
	s.drag_ended.connect(func(_v: float) -> void:
		if key == "sfx_volume":
			Audio.play_sfx("collect")
		Audio.haptic("tick"))
	sliders[key] = s


func _toggle_row(parent: VBoxContainer, key: String, icon_name: String, title: String) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	parent.add_child(hb)
	hb.add_child(_icon_badge(icon_name, UiKit.C_MINT if key != "show_fps" else UiKit.C_CORAL))
	var l := UiKit.label(title, 30, UiKit.C_TEXT)
	l.add_theme_font_override("font", UiKit.font(700))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(l)
	var t: Button = ToggleScript.new()
	t.set_value_no_anim(bool(Save.get_setting(key)))
	t.value_toggled.connect(func(on: bool) -> void:
		Save.set_setting(key, on)
		if key == "vibration" and on:
			Audio.haptic("medium"))
	hb.add_child(t)
	toggles[key] = t


func _quality_row(parent: VBoxContainer) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	parent.add_child(vb)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	vb.add_child(hb)
	hb.add_child(_icon_badge("sparkle", UiKit.C_SKY))
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_child(tv)
	var l := UiKit.label("Graphics", 30, UiKit.C_TEXT)
	l.add_theme_font_override("font", UiKit.font(700))
	tv.add_child(l)
	_quality_hint = UiKit.label("", 21, UiKit.C_MUTED)
	_quality_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tv.add_child(_quality_hint)
	var cur: String = Save.quality_setting()
	var idx := 0
	var specs: Array = []
	for i in QUALITY_LABELS.size():
		specs.append([QUALITY_LABELS[i][0], ""])
		if QUALITY_LABELS[i][1] == cur:
			idx = i
	var seg: PanelContainer = TabBarScript.new()
	seg.active_style = "sky"
	seg.setup(specs, idx)
	vb.add_child(seg)
	for b in seg.get_tab_buttons():
		(b as Button).add_theme_font_size_override("font_size", 24)
	seg.tab_changed.connect(func(i: int) -> void:
		var q: String = QUALITY_LABELS[i][1]
		Save.set_setting("quality", q)
		_quality_hint.text = QUALITY_HINTS.get(q, "")
		Audio.haptic("tick"))
	_quality_hint.text = QUALITY_HINTS.get(cur, "")
	segments["quality"] = seg


func _show_credits() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	vb.custom_minimum_size = Vector2(520, 0)
	var lines := [
		["Game design, code & art", "Made with love in Godot Engine 4"],
		["Art", "Every blob, obstacle and icon is drawn in code. No stock assets."],
		["Audio", "All music and sound effects are original, synthesized for Squish."],
		["Font", "Fredoka by Milena Brandão, SIL Open Font License 1.1"],
		["Engine", "Godot Engine, MIT License, godotengine.org"],
	]
	for ln in lines:
		var t := UiKit.label(ln[0], 26, UiKit.C_PINK.darkened(0.05))
		t.add_theme_font_override("font", UiKit.font(700))
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(t)
		var b := UiKit.label(ln[1], 24, UiKit.C_TEXT)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(b)
	dialog("About Squish", "Thanks for playing!", [["CLOSE", "primary", Callable()]], vb)


func _confirm_reset() -> void:
	dialog("Reset progress?", "This erases your Goo, cosmetics, missions, achievements and stats. Settings are kept.", [
		["KEEP", "secondary", Callable()],
		["RESET", "danger", _confirm_reset_2],
	])


func _confirm_reset_2() -> void:
	dialog("Are you really sure?", "This cannot be undone.", [
		["CANCEL", "accent", Callable()],
		["ERASE ALL", "danger", _do_reset],
	])


func _do_reset() -> void:
	Save.reset_all()
	Audio.play_sfx("squish")
	Audio.haptic("heavy")
	Notify.toast("Progress reset. Fresh start!", UiKit.C_GRAPE, "restart")
	Router.goto("menu")
