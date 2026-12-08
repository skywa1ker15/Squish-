extends Button
## Player level widget for the menu: tier-coloured level badge + title + XP bar ("120 / 260 XP").
## Drawn in one canvas item. animate_from(seen_level, seen_xp) ticks the bar up to the current XP, rolling over
## levels with a pop + sparkle (the reward fly-in for XP earned in the last runs). Tap -> level rewards road.

const ConfettiScript := preload("res://scripts/ui/confetti.gd")

var level := 1
var xp := 0.0
var xp_next := 50
var title_text := "Fresh Goo"
var tint := Color("ff6fa8")

var _pop := 0.0
var _sb := StyleBoxFlat.new()
var _confetti: Control


func _init() -> void:
	flat = true
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(0, 86)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		add_theme_stylebox_override(st, StyleBoxEmpty.new())
	UiKit.add_press_feedback(self)


func _ready() -> void:
	_confetti = ConfettiScript.new()
	_confetti.set_anchors_preset(Control.PRESET_FULL_RECT)
	_confetti.gravity = 900.0
	add_child(_confetti)
	var info: Dictionary = Progress.get_level_info()
	set_info(int(info["level"]), int(info["xp"]))


func set_info(p_level: int, p_xp: int) -> void:
	level = p_level
	xp = float(p_xp)
	xp_next = GameData.xp_for_level(level)
	title_text = GameData.level_title(level)
	tint = GameData.level_color(level)
	queue_redraw()


## Tick the bar from what the player saw last time to the current state (level-ups roll over with a pop).
func animate_from(seen_level: int, seen_xp: int, delay: float = 0.45) -> void:
	var info: Dictionary = Progress.get_level_info()
	var to_level := int(info["level"])
	var to_xp := int(info["xp"])
	if seen_level > to_level or (seen_level == to_level and seen_xp >= to_xp):
		return
	if seen_level < to_level - 3:
		# don't replay a huge backlog
		seen_level = to_level - 3
		seen_xp = 0
	set_info(seen_level, seen_xp)
	var tw := create_tween()
	tw.tween_interval(delay)
	var start := float(seen_xp)
	var lv := seen_level
	while lv < to_level:
		tw.tween_method(_set_xp, start, float(GameData.xp_for_level(lv)), 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		var nl := lv + 1
		tw.tween_callback(func() -> void: _level_pop(nl))
		tw.tween_interval(0.35)
		start = 0.0
		lv += 1
	tw.tween_method(_set_xp, start, float(to_xp), 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _set_xp(v: float) -> void:
	xp = v
	queue_redraw()


func _level_pop(new_level: int) -> void:
	set_info(new_level, 0)
	_pop = 1.0
	var tw := create_tween()
	tw.tween_property(self, "_pop", 0.0, 0.7).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(_v: float) -> void: queue_redraw(), 0.0, 1.0, 0.7)
	Audio.play_sfx("level_up")
	Audio.haptic("success")
	if _confetti != null:
		_confetti.burst(Vector2(size.y * 0.5, size.y * 0.5), 40, 700.0, [tint, tint.lightened(0.4), Color.WHITE, Color("ffd23f")])


func _draw() -> void:
	var h := size.y
	if h < 8.0 or size.x < h * 2.0:
		return
	var r := h * 0.5
	var bx := h * 0.55                     # badge centre x
	var body := Rect2(Vector2(h * 0.45, h * 0.12), Vector2(size.x - h * 0.45, h * 0.76))
	# pill body
	_sb.bg_color = Color(1, 1, 1, 0.95)
	_sb.set_corner_radius_all(int(body.size.y * 0.5))
	_sb.corner_detail = 10
	_sb.anti_aliasing_size = 1.2
	_sb.border_color = Color("ecd3e1")
	_sb.border_width_bottom = 6
	_sb.shadow_color = Color(0.35, 0.08, 0.28, 0.16)
	_sb.shadow_size = 10
	_sb.shadow_offset = Vector2(0, 6)
	draw_style_box(_sb, body)
	_sb.shadow_size = 0
	_sb.border_width_bottom = 0
	# title + xp text
	var fnt := UiKit.font(700)
	var tx := h * 1.18
	draw_string(fnt, Vector2(tx, h * 0.43), title_text.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, tint.darkened(0.15))
	var xt := "%s / %s XP" % [UiKit.fmt(int(xp)), UiKit.fmt(xp_next)]
	var xw := fnt.get_string_size(xt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	draw_string(fnt, Vector2(size.x - xw - h * 0.32, h * 0.43), xt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, UiKit.C_MUTED)
	# bar
	var bar := Rect2(Vector2(tx, h * 0.52), Vector2(size.x - tx - h * 0.3, h * 0.2))
	_sb.bg_color = Color("f3e3ec")
	_sb.set_corner_radius_all(int(bar.size.y * 0.5))
	draw_style_box(_sb, bar)
	var f := clampf(xp / maxf(float(xp_next), 1.0), 0.0, 1.0)
	if f > 0.0:
		var fr := Rect2(bar.position, Vector2(maxf(bar.size.x * f, bar.size.y), bar.size.y))
		_sb.bg_color = tint
		draw_style_box(_sb, fr)
		_sb.bg_color = Color(1, 1, 1, 0.38)
		_sb.set_corner_radius_all(int(bar.size.y * 0.2))
		if fr.size.x > bar.size.y * 1.2:
			draw_style_box(_sb, Rect2(fr.position + Vector2(bar.size.y * 0.4, bar.size.y * 0.15), Vector2(fr.size.x - bar.size.y * 0.8, bar.size.y * 0.25)))
	# badge (scalloped burst + disc), pops on level-up
	var bc := Vector2(bx, r)
	var s := 1.0 + _pop * 0.35
	var br := r * 0.98 * s
	var burst := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0 + _pop * 1.5
		burst.append(bc + Vector2(cos(a), sin(a)) * br * (1.0 if i % 2 == 0 else 0.88))
	draw_colored_polygon(burst, tint.darkened(0.22))
	draw_circle(bc + Vector2(0, -2), br * 0.84, tint)
	draw_arc(bc + Vector2(0, -2), br * 0.84, 0, TAU, 40, Color.WHITE, 4.0, true)
	draw_arc(bc + Vector2(0, -2), br * 0.62, PI * 1.1, PI * 1.6, 12, Color(1, 1, 1, 0.45), 4.0, true)
	var lt := str(level)
	var fs := int((34 if level < 100 else 28) * s)
	var lw := fnt.get_string_size(lt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var lp := bc + Vector2(-lw * 0.5, fs * 0.36 - 2)
	draw_string_outline(fnt, lp, lt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, tint.darkened(0.45))
	draw_string(fnt, lp, lt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	var lv := "LV"
	var lvw := fnt.get_string_size(lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	draw_string_outline(fnt, bc + Vector2(-lvw * 0.5, -br * 0.42), lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, tint.darkened(0.45))
	draw_string(fnt, bc + Vector2(-lvw * 0.5, -br * 0.42), lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
