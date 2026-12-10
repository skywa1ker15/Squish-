extends CanvasLayer
## Autoload "Notify" — layer 50. Queued toasts (stacking pills that slide in from the top) and animated
## unlock cards with a live preview + confetti (process_mode ALWAYS so they also work while paused).

const ItemPreview := preload("res://scripts/ui/item_preview.gd")
const ConfettiScript := preload("res://scripts/ui/confetti.gd")
const RaysScript := preload("res://scripts/ui/rays.gd")

const MAX_VISIBLE := 3
const TOAST_HOLD := 2.6
const TOAST_W := 620.0

var _root: Control
var _toast_root: Control
var _queue: Array = []        # pending toast specs
var _active: Array = []       # visible toast panels
var _cards: Array = []        # pending unlock card specs
var _card_open: Control = null


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_toast_root = Control.new()
	_toast_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_toast_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_root)


func _in_game() -> bool:
	var r := get_node_or_null("/root/Router")
	return r != null and str(r.current_name) == "game"


# ================================================================================================ toasts

func toast(text: String, color: Color = Color("ff6fa8"), icon: String = "") -> void:
	_queue.append({"title": text, "sub": "", "color": color, "icon": icon if icon != "" else "sparkle"})
	_pump()


## Animated unlock card with live preview + confetti.
func unlock(kind: String, id: String) -> void:
	var it: Dictionary = GameData.get_item(kind, id)
	Audio.play_sfx("unlock")
	Audio.haptic("success")
	if _in_game() or DisplayServer.get_name() == "headless":
		_queue.append({"title": "%s unlocked!" % it.get("name", id), "sub": "New %s" % GameData.KIND_NAMES.get(kind, kind).to_lower(),
			"color": GameData.rarity_color(it.get("rarity", "common")), "icon": "gift"})
		_pump()
		return
	_cards.append({"kind": kind, "id": id})
	_next_card()


func achievement(title: String, desc: String) -> void:
	Audio.play_sfx("reward")
	_queue.append({"title": title, "sub": desc, "color": Color("ffb31a"), "icon": "trophy", "badge": "ACHIEVEMENT"})
	_pump()


func mission_complete(desc: String, reward: int) -> void:
	Audio.play_sfx("reward", 1.1)
	_queue.append({"title": "Mission complete!", "sub": "%s  ·  +%d Goo" % [desc, reward], "color": Color("3fd8b4"), "icon": "check"})
	_pump()


## Out-of-run toasts announce a level reached (menus, capsule...).
func level_up(level: int, reward_text: String) -> void:
	Audio.play_sfx("level_up")
	_queue.append({"title": "Level %d!" % level, "sub": reward_text, "color": GameData.level_color(level), "icon": "star",
		"badge": "LEVEL UP"})
	_pump()


## v1.2: Goo Pass tier reached (works in-game as a compact pill).
func pass_tier(tier: int, reward_text: String) -> void:
	Audio.play_sfx("pass_tier")
	_queue.append({"title": "Goo Pass tier %d!" % tier, "sub": reward_text, "color": Color("ffb31a"), "icon": "ticket",
		"badge": "GOO PASS"})
	_pump()


## v1.2: generic reward toast (chests, comeback, weekly...).
func reward(title: String, sub: String, icon: String = "gift", color: Color = Color("3fd8b4")) -> void:
	Audio.play_sfx("reward")
	_queue.append({"title": title, "sub": sub, "color": color, "icon": icon})
	_pump()


## During gameplay toasts become compact pills placed below the HUD's top bar (score / hearts / combo).
## Game may adjust this (e.g. to sit right under its HUD top bar).
var game_top_y := 262.0
const GAME_MAX_VISIBLE := 2


func _top_y() -> float:
	var m := UiKit.safe_margins(get_viewport())
	if _in_game():
		return game_top_y + m.y
	return 24.0 + m.y


func _pump() -> void:
	var cap := GAME_MAX_VISIBLE if _in_game() else MAX_VISIBLE
	while _active.size() < cap and _queue.size() > 0:
		var spec: Dictionary = _queue.pop_front()
		if _in_game():
			_show_pill(spec)
		else:
			_show_toast(spec)


## Compact in-game toast: small rounded pill (icon disc + one line), translucent, never blocks input.
func _show_pill(spec: Dictionary) -> void:
	var col: Color = spec["color"]
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.92)
	sb.set_corner_radius_all(40)
	sb.border_color = col
	sb.border_width_bottom = 5
	sb.shadow_color = Color(0.3, 0.05, 0.25, 0.18)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = 8
	sb.content_margin_right = 22
	sb.content_margin_top = 6
	sb.content_margin_bottom = 9
	sb.anti_aliasing_size = 1.2
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(hb)
	var disc := PanelContainer.new()
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = col
	dsb.set_corner_radius_all(30)
	dsb.set_content_margin_all(7)
	dsb.anti_aliasing_size = 1.2
	disc.add_theme_stylebox_override("panel", dsb)
	disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	disc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ic := UiIcon.make(spec["icon"], 34, Color.WHITE)
	disc.add_child(ic)
	hb.add_child(disc)
	var title := str(spec["title"])
	var t := UiKit.label(title, 26, UiKit.C_TEXT)
	t.add_theme_font_override("font", UiKit.font(700))
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(t)
	var sub := str(spec.get("sub", ""))
	if sub != "":
		var s := UiKit.label(sub, 22, UiKit.C_MUTED)
		s.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		s.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		s.clip_text = true
		var tw0 := UiKit.font(700).get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		s.custom_minimum_size = Vector2(clampf(540.0 - tw0, 80.0, 380.0), 0)
		hb.add_child(s)
	_toast_root.add_child(p)
	p.reset_size()
	var vw := get_viewport().get_visible_rect().size.x
	p.position = Vector2((vw - p.size.x) * 0.5, _top_y())
	p.pivot_offset = p.size * 0.5
	p.scale = Vector2(0.5, 0.5)
	p.modulate.a = 0.0
	var pt := p.create_tween().set_parallel(true)
	pt.tween_property(p, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pt.tween_property(p, "modulate:a", 1.0, 0.15)
	_active.append(p)
	_layout_toasts()
	var tw := p.create_tween()
	tw.tween_interval(2.0 if _queue.size() < 2 else 1.3)
	tw.tween_callback(func() -> void: _dismiss(p))


func _show_toast(spec: Dictionary) -> void:
	var col: Color = spec["color"]
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.97)
	sb.set_corner_radius_all(52)
	sb.border_color = col
	sb.border_width_bottom = 7
	sb.shadow_color = Color(0.3, 0.05, 0.25, 0.25)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 8)
	sb.content_margin_left = 14
	sb.content_margin_right = 30
	sb.content_margin_top = 12
	sb.content_margin_bottom = 16
	sb.anti_aliasing_size = 1.2
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(TOAST_W, 0)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(hb)
	var badge := PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = col
	bsb.set_corner_radius_all(40)
	bsb.border_color = col.darkened(0.2)
	bsb.border_width_bottom = 5
	bsb.set_content_margin_all(12)
	bsb.content_margin_bottom = 15
	bsb.anti_aliasing_size = 1.2
	badge.add_theme_stylebox_override("panel", bsb)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ic := UiIcon.make(spec["icon"], 52, Color.WHITE)
	ic.shadow = true
	ic.shadow_color = Color(col.darkened(0.4), 0.5)
	badge.add_child(ic)
	hb.add_child(badge)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(vb)
	if spec.has("badge"):
		var bl := UiKit.label(spec["badge"], 20, col.darkened(0.15))
		bl.add_theme_font_override("font", UiKit.font(700))
		vb.add_child(bl)
	var t := UiKit.label(spec["title"], 32, UiKit.C_TEXT)
	t.add_theme_font_override("font", UiKit.font(700))
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.custom_minimum_size = Vector2(440, 0)
	vb.add_child(t)
	if str(spec["sub"]) != "":
		var s := UiKit.label(spec["sub"], 24, UiKit.C_MUTED)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s.custom_minimum_size = Vector2(440, 0)
		vb.add_child(s)
	_toast_root.add_child(p)
	p.reset_size()
	var vw := get_viewport().get_visible_rect().size.x
	p.position = Vector2((vw - p.size.x) * 0.5, -p.size.y - 40.0)
	p.pivot_offset = p.size * 0.5
	_active.append(p)
	_layout_toasts()
	var tw := p.create_tween()
	tw.tween_interval(TOAST_HOLD if _queue.size() < 2 else TOAST_HOLD * 0.6)
	tw.tween_callback(func() -> void: _dismiss(p))
	ic.pivot_offset = Vector2(26, 26)
	var it := ic.create_tween()
	it.tween_property(ic, "scale", Vector2(1.3, 1.3), 0.15).from(Vector2(0.3, 0.3)).set_delay(0.12)
	it.tween_property(ic, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _layout_toasts() -> void:
	var y := _top_y()
	var vw := get_viewport().get_visible_rect().size.x
	for p in _active:
		var pc := p as Control
		var tw := pc.create_tween()
		tw.tween_property(pc, "position", Vector2((vw - pc.size.x) * 0.5, y), 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		y += pc.size.y + (8.0 if _in_game() else 14.0)


func _dismiss(p: Control) -> void:
	if not is_instance_valid(p):
		return
	_active.erase(p)
	var tw := p.create_tween().set_parallel(true)
	if _in_game():
		tw.tween_property(p, "scale", Vector2(0.7, 0.7), 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	else:
		tw.tween_property(p, "position:y", p.position.y - 60.0, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(p, "modulate:a", 0.0, 0.25)
	tw.chain().tween_callback(p.queue_free)
	_layout_toasts()
	_pump()


## Remove every toast/card instantly (used by tests and screen resets).
func clear_all() -> void:
	_queue.clear()
	_cards.clear()
	for p in _active:
		if is_instance_valid(p):
			p.queue_free()
	_active.clear()
	if _card_open != null and is_instance_valid(_card_open):
		_card_open.queue_free()
	_card_open = null


# ================================================================================================ unlock cards

func _next_card() -> void:
	if _card_open != null and is_instance_valid(_card_open):
		return
	if _cards.is_empty():
		return
	var spec: Dictionary = _cards.pop_front()
	_card_open = _build_card(spec["kind"], spec["id"])
	_root.add_child(_card_open)


func _build_card(kind: String, id: String) -> Control:
	var it: Dictionary = GameData.get_item(kind, id)
	var rc := GameData.rarity_color(it.get("rarity", "common"))
	var ov := Control.new()
	ov.set_anchors_preset(Control.PRESET_FULL_RECT)
	ov.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.2, 0.04, 0.18, 0.0)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ov.add_child(dim)
	var rays: Control = RaysScript.new()
	rays.color = Color(rc.lightened(0.4), 0.3)
	rays.set_anchors_preset(Control.PRESET_FULL_RECT)
	rays.modulate.a = 0.0
	ov.add_child(rays)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ov.add_child(center)
	var card := UiKit.panel(Color("fff7fb"), 56, 36)
	card.custom_minimum_size = Vector2(560, 0)
	center.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(vb)
	var head := UiKit.chip("NEW %s!" % GameData.KIND_NAMES.get(kind, kind).to_upper(), rc, Color.WHITE, "sparkle", 30)
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(head)
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = rc.lightened(0.78)
	fsb.set_corner_radius_all(40)
	fsb.border_color = rc.lightened(0.45)
	fsb.set_border_width_all(5)
	fsb.anti_aliasing_size = 1.2
	frame.add_theme_stylebox_override("panel", fsb)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.clip_contents = kind == "theme"
	vb.add_child(frame)
	frame.add_child(ItemPreview.make(kind, id, Vector2(380, 320), true))
	var nm := UiKit.label(str(it.get("name", id)), 52, UiKit.C_TEXT)
	nm.add_theme_font_override("font", UiKit.font(700))
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(nm)
	var rl := UiKit.label(str(it.get("rarity", "common")).to_upper(), 26, rc.darkened(0.1))
	rl.add_theme_font_override("font", UiKit.font(700))
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(rl)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	vb.add_child(row)
	var close_cb := func() -> void: _close_card(ov)
	if Save.is_owned(kind, id) and Save.equipped(kind) != id:
		var eq := UiKit.button("EQUIP", "accent", 36, Vector2(220, 100))
		eq.pressed.connect(func() -> void:
			Save.equip(kind, id)
			_close_card(ov))
		row.add_child(eq)
	var ok := UiKit.button("AWESOME!", "primary", 36, Vector2(260, 100))
	ok.pressed.connect(close_cb)
	row.add_child(ok)
	ov.set_meta("close", close_cb)
	# entrance
	var tw := ov.create_tween().set_parallel(true)
	tw.tween_property(dim, "color:a", 0.6, 0.25)
	tw.tween_property(rays, "modulate:a", 1.0, 0.5)
	UiKit.pop_in(card, 0.05)
	var conf: Control = ConfettiScript.new()
	conf.set_anchors_preset(Control.PRESET_FULL_RECT)
	ov.add_child(conf)
	var vs := get_viewport().get_visible_rect().size
	ov.ready.connect(func() -> void:
		conf.burst(Vector2(vs.x * 0.5, vs.y * 0.42), 90, 1300.0)
		conf.burst(Vector2(vs.x * 0.15, vs.y * 0.55), 30, 900.0)
		conf.burst(Vector2(vs.x * 0.85, vs.y * 0.55), 30, 900.0), CONNECT_ONE_SHOT)
	return ov


func _close_card(ov: Control) -> void:
	if not is_instance_valid(ov) or ov.has_meta("closing"):
		return
	ov.set_meta("closing", true)
	ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := ov.create_tween()
	tw.tween_property(ov, "modulate:a", 0.0, 0.2)
	tw.tween_callback(func() -> void:
		ov.queue_free()
		if _card_open == ov:
			_card_open = null
		_next_card())


## Called by Router back handling for the unlock card overlay.
func close_top_card() -> bool:
	if _card_open != null and is_instance_valid(_card_open):
		_close_card(_card_open)
		return true
	return false
