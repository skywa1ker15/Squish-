extends Control
## Main menu: equipped-theme background, wobbly logo, player level + XP bar, big live blob of the equipped
## skin/eyes/hat (tap to jiggle), profile title chip (tap -> title picker), free chest (4 h timer), Goo Capsule
## machine, NEXT GOAL + missions-at-a-glance card, PLAY, ADVENTURE (total stars) + DAILY (badge + streak),
## SHOP / PASS / WARDROBE / MISSIONS tiles with notification dots, SETTINGS / THEMES / STATS, coin pill,
## comeback gift dialog after a few days away.

const LogoScript := preload("res://scripts/ui/logo.gd")
const BackdropScript := preload("res://scripts/ui/ui_backdrop.gd")
const DialogScript := preload("res://scripts/ui/ui_dialog.gd")
const LevelBadgeScript := preload("res://scripts/ui/level_badge.gd")
const GoalCardScript := preload("res://scripts/ui/goal_card.gd")
const MachineScript := preload("res://scripts/ui/capsule_machine.gd")
const CapsuleOverlay := preload("res://scripts/ui/capsule_overlay.gd")
const ChestArt := preload("res://scripts/ui/chest_art.gd")
const ChestOverlay := preload("res://scripts/ui/chest_overlay.gd")
const ScreenBaseScript := preload("res://scripts/ui/screen_base.gd")
const WORLD_MAP := "res://scripts/ui/world_map_screen.gd"

var level_badge: Button
var goal_card: Button
var capsule_button: Button
var _capsule_badge: Control
var _capsule_price: Control
var _preview: BlobPreview
var _daily_badge: Control
var _bg: Node
var _buttons := {}
var _t := 0.0
var _play: Button
var _dots := {}
var chest_button: Button
var _chest_art: Control
var _chest_label: Label
var _chest_badge: Control
var _title_chip: Button


func setup(_params: Dictionary) -> void:
	pass


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_build_background()
	Progress.check_comeback()
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := UiKit.safe_margins(get_viewport())
	margin.add_theme_constant_override("margin_left", int(28 + sm.x))
	margin.add_theme_constant_override("margin_right", int(28 + sm.z))
	margin.add_theme_constant_override("margin_top", int(22 + sm.y))
	margin.add_theme_constant_override("margin_bottom", int(28 + sm.w))
	add_child(margin)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 0)
	margin.add_child(col)

	# --- top bar: settings | themes | stats ........ coins
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 12)
	col.add_child(top)
	var k := 0
	for t in [["settings", "settings"], ["themes", "palette"], ["stats", "chart"]]:
		var b := UiKit.icon_button(t[1], "secondary", 84)
		var target: String = t[0]
		b.pressed.connect(func() -> void: Router.goto(target))
		top.add_child(b)
		_buttons[target] = b
		UiKit.pop_in(b, 0.08 + k * 0.03)
		k += 1
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(sp)
	var pill := UiKit.coin_pill()
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(pill)
	UiKit.pop_in(pill, 0.15)

	# --- logo
	var logo: Control = LogoScript.new()
	logo.font_size = 100
	logo.outline = 22
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(logo)
	UiKit.pop_in(logo, 0.05)

	# --- player level + XP bar (ticks up with the XP earned since the menu was last seen)
	level_badge = LevelBadgeScript.new()
	level_badge.size_flags_horizontal = Control.SIZE_FILL
	level_badge.pressed.connect(_show_level_road)
	col.add_child(level_badge)
	_buttons["level"] = level_badge
	UiKit.pop_in(level_badge, 0.12)
	var seen: Dictionary = Progress.consume_seen_level()
	level_badge.animate_from(int(seen["level"]), int(seen["xp"]), 0.55)

	# --- blob stage: profile title + free chest (left), blob wearing its hat, capsule machine (right)
	var stage := Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.custom_minimum_size = Vector2(0, 300)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(stage)
	_preview = BlobPreview.new()
	_preview.interactive = true
	_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview.offset_left = 120
	_preview.offset_right = -150
	_preview.offset_top = 40
	_preview.blob_scale = 1.0
	_configure_preview()
	stage.add_child(_preview)
	_preview.tapped.connect(_on_blob_tapped)
	_build_title_chip(stage)
	_build_chest_button(stage)
	_build_capsule_button(stage)

	# --- next goal + missions at a glance
	goal_card = GoalCardScript.new()
	goal_card.pressed.connect(func() -> void: Router.goto("missions"))
	col.add_child(goal_card)
	_buttons["goals"] = goal_card
	UiKit.pop_in(goal_card, 0.22)
	col.add_child(_gap(16))

	# --- play
	_play = UiKit.icon_text_button("play", "PLAY", "primary", 62, Vector2(0, 126))
	_play.size_flags_horizontal = Control.SIZE_FILL
	_play.pressed.connect(func() -> void: Router.goto("game", {"mode": "endless"}))
	col.add_child(_play)
	_buttons["play"] = _play
	UiKit.pop_in(_play, 0.28)
	col.add_child(_gap(16))

	# --- adventure + daily
	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 16)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(mid)
	var adv := UiKit.icon_text_button("map", "ADVENTURE", "sky", 32, Vector2(0, 100))
	adv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	adv.pressed.connect(_open_adventure)
	mid.add_child(adv)
	_buttons["adventure"] = adv
	var stars: int = Progress.adventure_total_stars()
	if stars >= 0:
		var stc := UiKit.chip("%d" % stars, Color("ffb31a"), Color.WHITE, "star", 20)
		var stsb := stc.get_theme_stylebox("panel") as StyleBoxFlat
		stsb.border_color = Color.WHITE
		stsb.set_border_width_all(3)
		adv.add_child(stc)
		stc.position = Vector2(16, -16)
		_buttons["stars"] = stc
	UiKit.pop_in(adv, 0.33)
	var daily := UiKit.icon_text_button("calendar", "DAILY", "gold", 32, Vector2(0, 100))
	daily.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	daily.pressed.connect(func() -> void: Router.goto("daily"))
	mid.add_child(daily)
	_buttons["daily"] = daily
	_daily_badge = _badge()
	daily.add_child(_daily_badge)
	_daily_badge.position = Vector2(0, -10)
	daily.resized.connect(func() -> void: _daily_badge.position = Vector2(daily.size.x - 46, -14))
	var streak: int = Progress.daily_streak()
	if streak > 0:
		var sc := UiKit.chip("%d-DAY" % streak, Color("ff7a2f"), Color.WHITE, "flame", 20)
		var ssb := sc.get_theme_stylebox("panel") as StyleBoxFlat
		ssb.border_color = Color.WHITE
		ssb.set_border_width_all(3)
		daily.add_child(sc)
		sc.position = Vector2(16, -16)
		_buttons["streak"] = sc
	UiKit.pop_in(daily, 0.36)
	col.add_child(_gap(16))

	# --- tiles (with notification dots for claimables)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(row)
	var tiles := [["shop", "cart", "SHOP", "coral"], ["pass", "ticket", "PASS", "grape"],
		["collection", "shirt", "WARDROBE", "sky"], ["missions", "flag", "MISSIONS", "accent"]]
	var i := 0
	for t in tiles:
		var b := _tile(t[1], t[2], t[3])
		var target: String = t[0]
		b.pressed.connect(func() -> void: Router.goto(target))
		row.add_child(b)
		_buttons[target] = b
		var dot := _badge()
		dot.visible = false
		b.add_child(dot)
		b.resized.connect(func() -> void: dot.position = Vector2(b.size.x - 40, -14))
		_dots[target] = dot
		UiKit.drop_in(b, 0.38 + i * 0.05)
		i += 1

	_refresh_badges()
	Save.equipped_changed.connect(_on_equipped)
	Save.coins_changed.connect(func(_c: int) -> void: _refresh_badges())
	Progress.item_unlocked.connect(func(_k: String, _i: String) -> void: _refresh_badges())
	if Progress.has_signal("meta_changed"):
		Progress.meta_changed.connect(_refresh_badges)
	var tick := Timer.new()
	tick.wait_time = 1.0
	tick.autostart = true
	tick.timeout.connect(_refresh_chest)
	add_child(tick)
	if not Progress.comeback_pending().is_empty():
		var tw0 := create_tween()
		tw0.tween_interval(0.7)
		tw0.tween_callback(_show_comeback)
	elif Progress.can_claim_daily_reward():
		# gently draw attention to the claimable reward
		var tw := create_tween()
		tw.tween_interval(1.2)
		tw.tween_callback(func() -> void: _nudge(daily))


func _build_background() -> void:
	# fallback backdrop on a lower canvas layer so the GameBackground (layer -10) draws above it when present
	var under := CanvasLayer.new()
	under.layer = -11
	add_child(under)
	var bd: ColorRect = BackdropScript.new()
	under.add_child(bd)
	bd.set_theme_id(Save.equipped("theme"))
	_bg = GameBackground.new()
	add_child(_bg)
	_bg.set_theme(Save.equipped("theme"), true)
	_bg.set_scroll(0.0, 0.0)
	# soft wash so the UI pops over busy themes
	var wash := ColorRect.new()
	wash.set_anchors_preset(Control.PRESET_FULL_RECT)
	wash.color = Color(1, 1, 1, 0.08)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wash)


func _process(delta: float) -> void:
	_t += delta
	if _bg != null:
		_bg.set_scroll(_t * 40.0, 0.0)
	if _daily_badge != null and _daily_badge.visible:
		var s := 1.0 + 0.1 * maxf(sin(_t * 5.0), 0.0)
		_daily_badge.scale = Vector2(s, s)
	if _capsule_badge != null and _capsule_badge.visible:
		var s2 := 1.0 + 0.1 * maxf(sin(_t * 5.0 + 1.5), 0.0)
		_capsule_badge.scale = Vector2(s2, s2)
	var s3 := 1.0 + 0.1 * maxf(sin(_t * 5.0 + 0.7), 0.0)
	for d in _dots.values():
		if d.visible:
			d.scale = Vector2(s3, s3)
	if _chest_badge != null and _chest_badge.visible:
		_chest_badge.scale = Vector2(s3, s3)


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _tile(icon_name: String, text: String, style: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 140)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiKit.style_button(b, style, 24, 36)
	var c: Array = UiKit.style_colors(style)
	var depth: int = b.get_meta("ui_depth", 10)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_bottom = -depth
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 4)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)
	var ic := UiIcon.make(icon_name, 62, Color.WHITE)
	ic.shadow = true
	ic.shadow_color = Color(c[3], 0.6)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(ic)
	var l := UiKit.label(text, 23, Color.WHITE)
	l.add_theme_font_override("font", UiKit.font(700))
	l.add_theme_color_override("font_shadow_color", c[3])
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(l)
	b.button_down.connect(func() -> void: vb.position.y = depth * 0.6)
	b.button_up.connect(func() -> void: vb.position.y = 0)
	return b


func _badge() -> Control:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("ff3d5e")
	sb.set_corner_radius_all(30)
	sb.border_color = Color.WHITE
	sb.set_border_width_all(4)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 0
	sb.content_margin_bottom = 2
	sb.shadow_color = Color(0, 0, 0, 0.2)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 3)
	sb.anti_aliasing_size = 1.2
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(52, 52)
	var l := UiKit.label("!", 34, Color.WHITE)
	l.add_theme_font_override("font", UiKit.font(700))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.pivot_offset = Vector2(26, 26)
	return p


func _refresh_badges() -> void:
	var cl: Dictionary = Progress.claimables() if Progress.has_method("claimables") else {}
	var counts := {"shop": int(cl.get("chests", 0)), "pass": int(cl.get("pass", 0)),
		"collection": int(cl.get("new_items", 0)), "missions": int(cl.get("weekly", 0))}
	for key in _dots:
		var dot: Control = _dots[key]
		var n := int(counts.get(key, 0))
		dot.visible = n > 0
		(dot.get_child(0) as Label).text = str(n) if n < 10 else "9+"
	_refresh_chest()
	if _title_chip != null and _title_chip.has_meta("label"):
		(_title_chip.get_meta("label") as Label).text = str(Progress.current_title().get("name", ""))
	if _daily_badge != null:
		_daily_badge.visible = Progress.can_claim_daily_reward() or not bool(Progress.get_daily_challenge()["completed"])
	if _capsule_badge != null:
		_capsule_badge.visible = Progress.can_open_capsule(false) or Progress.can_open_capsule(true)
	if _capsule_price != null:
		var tokens: int = Progress.capsule_tokens()
		var l: Label = _capsule_price.get_meta("label")
		l.text = ("TOKEN x%d" % tokens) if tokens > 0 else UiKit.fmt(Progress.capsule_price())
		var ic: Node = _capsule_price.get_meta("icon")
		ic.icon = "capsule" if tokens > 0 else "coin"
		ic.color = UiKit.C_GRAPE if tokens > 0 else Color.WHITE
		if Progress.capsule_pool().is_empty():
			l.text = "ALL OWNED"


# ------------------------------------------------------------------------------------------------ capsule

func _build_capsule_button(stage: Control) -> void:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.offset_left = -190
	b.offset_top = -290
	b.offset_right = 6
	b.offset_bottom = 0
	b.custom_minimum_size = Vector2(196, 290)
	UiKit.add_press_feedback(b, "ui_click")
	stage.add_child(b)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.add_theme_constant_override("separation", -6)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)
	var m: Control = MachineScript.new()
	m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(m)
	# price plate under the machine
	var plate := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("fff7fb")
	sb.set_corner_radius_all(30)
	sb.border_color = Color("e6c3d6")
	sb.border_width_bottom = 5
	sb.content_margin_left = 12
	sb.content_margin_right = 16
	sb.content_margin_top = 2
	sb.content_margin_bottom = 6
	sb.shadow_color = Color(0.35, 0.08, 0.28, 0.18)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 4)
	sb.anti_aliasing_size = 1.2
	plate.add_theme_stylebox_override("panel", sb)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(hb)
	var ic := UiIcon.make("coin", 32)
	hb.add_child(ic)
	var l := UiKit.label("", 24, UiKit.C_TEXT)
	l.add_theme_font_override("font", UiKit.font(700))
	hb.add_child(l)
	plate.set_meta("label", l)
	plate.set_meta("icon", ic)
	plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(plate)
	_capsule_price = plate
	_capsule_badge = _badge()
	b.add_child(_capsule_badge)
	_capsule_badge.position = Vector2(136, 10)
	b.pressed.connect(_open_capsule)
	capsule_button = b
	_buttons["capsule"] = b
	UiKit.drop_in(b, 0.3)


func _open_capsule() -> void:
	if get_tree().get_nodes_in_group("ui_dialog").size() > 0:
		return
	var o: Control = CapsuleOverlay.open(self)
	o.closed.connect(_refresh_badges)


# ------------------------------------------------------------------------------------------------ free chest

func _build_chest_button(stage: Control) -> void:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	b.offset_left = -6
	b.offset_top = -196
	b.offset_right = 140
	b.offset_bottom = 0
	b.custom_minimum_size = Vector2(146, 196)
	UiKit.add_press_feedback(b, "ui_click")
	stage.add_child(b)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.add_theme_constant_override("separation", -8)
	vb.alignment = BoxContainer.ALIGNMENT_END
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)
	_chest_art = ChestArt.make(Color("ffb020"), 136, true)
	_chest_art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(_chest_art)
	var plate := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("fff7fb")
	sb.set_corner_radius_all(30)
	sb.border_color = Color("e6c3d6")
	sb.border_width_bottom = 5
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 2
	sb.content_margin_bottom = 6
	sb.shadow_color = Color(0.35, 0.08, 0.28, 0.18)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 4)
	sb.anti_aliasing_size = 1.2
	plate.add_theme_stylebox_override("panel", sb)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_chest_label = UiKit.label("", 22, UiKit.C_TEXT)
	_chest_label.add_theme_font_override("font", UiKit.font(800))
	_chest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.add_child(_chest_label)
	vb.add_child(plate)
	_chest_badge = _badge()
	b.add_child(_chest_badge)
	_chest_badge.position = Vector2(100, 8)
	b.pressed.connect(_open_free_chest)
	chest_button = b
	_buttons["chest"] = b
	UiKit.drop_in(b, 0.26)
	_refresh_chest()


func _refresh_chest() -> void:
	if _chest_label == null or not Progress.has_method("free_chests_ready"):
		return
	var ready: int = Progress.free_chests_ready()
	_chest_art.glow = 0.9 if ready > 0 else 0.0
	_chest_art.dim = ready <= 0
	_chest_badge.visible = ready > 0
	(_chest_badge.get_child(0) as Label).text = str(ready)
	if ready > 0:
		_chest_label.text = "OPEN!"
		_chest_label.add_theme_color_override("font_color", Color("e0761a"))
	else:
		var sec: int = Progress.free_chest_seconds_left()
		_chest_label.text = ("%dh %02dm" % [sec / 3600, (sec % 3600) / 60]) if sec >= 3600 else ("%dm %02ds" % [sec / 60, sec % 60])
		_chest_label.add_theme_color_override("font_color", UiKit.C_MUTED)


func _open_free_chest() -> void:
	if get_tree().get_nodes_in_group("ui_dialog").size() > 0:
		return
	if Progress.free_chests_ready() <= 0:
		# not ready yet: show where chests come from
		Router.goto("shop", {"tab": "chests"})
		return
	var o: Control = ChestOverlay.open(self, Progress.open_free_chest())
	if o:
		o.closed.connect(_refresh_badges)


# ------------------------------------------------------------------------------------------------ titles

func _build_title_chip(stage: Control) -> void:
	var b := UiKit.icon_text_button("crown", str(Progress.current_title().get("name", "")), "secondary", 22, Vector2(0, 60))
	b.position = Vector2(0, 10)
	b.pressed.connect(_show_titles)
	stage.add_child(b)
	_title_chip = b
	_buttons["title"] = b
	UiKit.pop_in(b, 0.2)


func _show_titles() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	vb.custom_minimum_size = Vector2(560, 0)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(560, 560)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	sc.add_child(list)
	for t in Progress.titles():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		list.add_child(row)
		var tv := VBoxContainer.new()
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_theme_constant_override("separation", 0)
		row.add_child(tv)
		var nm := UiKit.label(str(t["name"]), 28, UiKit.C_TEXT if t["unlocked"] else UiKit.C_MUTED)
		nm.add_theme_font_override("font", UiKit.font(800))
		tv.add_child(nm)
		var how := "Starter title" if str(t["ach"]) == "" else "%s: %s" % [t["ach_name"], t["ach_desc"]]
		var hl := UiKit.label(how, 20, UiKit.C_MUTED)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tv.add_child(hl)
		if t["equipped"]:
			row.add_child(UiKit.chip("ON", UiKit.C_MINT, Color.WHITE, "check", 22))
		elif t["unlocked"]:
			var b := UiKit.button("WEAR", "accent", 24, Vector2(120, 64))
			var id := str(t["id"])
			ScreenBaseScript.scroll_safe(b)
			b.pressed.connect(func() -> void:
				if ScreenBaseScript.was_drag(b):
					return
				Progress.set_title(id)
				Audio.play_sfx("ui_toggle", 1.1)
				_refresh_badges()
				var open_d: Array = get_tree().get_nodes_in_group("ui_dialog")
				if open_d.size() > 0 and open_d[-1].has_method("close"):
					open_d[-1].close())
			row.add_child(b)
		else:
			var lk := UiIcon.make("lock", 40, UiKit.C_MUTED)
			lk.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(lk)
	vb.add_child(sc)
	DialogScript.open(self, "Titles", "%d / %d unlocked. Earn more with achievements!" % [Progress.unlocked_title_count(), GameData.TITLES.size()],
		[["DONE", "primary", Callable()]], vb)


# ------------------------------------------------------------------------------------------------ adventure & comeback

func _open_adventure() -> void:
	if ResourceLoader.exists(WORLD_MAP):
		Router.goto("world_map")
	else:
		Audio.play_sfx("error")
		Notify.toast("Adventure is on its way!", UiKit.C_SKY, "map")


func _show_comeback() -> void:
	var cb: Dictionary = Progress.comeback_pending()
	if cb.is_empty() or get_tree().get_nodes_in_group("ui_dialog").size() > 0:
		return
	var r: Dictionary = cb["reward"]
	var art := ChestArt.make(GameData.CHESTS[str(r.get("chest", "rare"))]["color"], 220, true)
	art.glow = 1.0
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	Audio.play_sfx("reward")
	DialogScript.open(self, "Welcome back!", "Your blob missed you for %d days! Here's a gift: %s." % [int(cb["days"]), GameData.reward_label(r)],
		[["CLAIM", "accent", _claim_comeback, "gift"]], art, _claim_comeback)


func _claim_comeback() -> void:
	var res: Dictionary = Progress.claim_comeback()
	if res.is_empty():
		return
	Audio.play_sfx("coin_fly")
	Notify.toast("+%s Goo  ·  +%d Pass XP" % [UiKit.fmt(int(res.get("coins", 0))), int(res.get("pass_xp", 0))], Color("ffb020"), "gift")
	var opened: Array = []
	for t in res.get("chests", []):
		var o: Dictionary = Progress.open_chest(str(t))
		if not o.is_empty():
			opened.append(o)
	if not opened.is_empty():
		var ov: Control = ChestOverlay.open(self, opened)
		if ov:
			ov.closed.connect(_refresh_badges)
	_refresh_badges()


# ------------------------------------------------------------------------------------------------ level road

func _show_level_road() -> void:
	var info: Dictionary = Progress.get_level_info()
	var lvl := int(info["level"])
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	vb.custom_minimum_size = Vector2(540, 0)
	var head := UiKit.label("%s  ·  %s / %s XP" % [info["title"], UiKit.fmt(int(info["xp"])), UiKit.fmt(int(info["xp_next"]))], 26, GameData.level_color(lvl).darkened(0.2))
	head.add_theme_font_override("font", UiKit.font(700))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(head)
	for i in range(1, 5):
		var l := lvl + i
		var r: Dictionary = GameData.level_rewards(l)
		var parts: Array = ["+%d Goo" % int(r["coins"])]
		if int(r["tokens"]) > 0:
			parts.append("+%d capsule token%s" % [int(r["tokens"]), "s" if int(r["tokens"]) > 1 else ""])
		for it in r["items"]:
			parts.append(str(GameData.get_item(it["kind"], it["id"]).get("name", "")))
		if str(r["title"]) != "":
			parts.append("title \"%s\"" % r["title"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var chip := UiKit.chip("LV %d" % l, GameData.level_color(l), Color.WHITE, "", 24)
		chip.custom_minimum_size = Vector2(110, 0)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(chip)
		var t := UiKit.label(", ".join(parts), 25, UiKit.C_TEXT)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(t)
		vb.add_child(row)
	var tip := UiKit.label("Earn XP every run: score, droplets, near misses, perfect squeezes, smashes and new zones.", 22, UiKit.C_MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tip)
	DialogScript.open(self, "Level %d" % lvl, "", [["LET'S GO!", "primary", Callable()]], vb)


func _nudge(b: Control) -> void:
	if not is_instance_valid(b):
		return
	b.pivot_offset = b.size * 0.5
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2(1.06, 0.94), 0.1)
	tw.tween_property(b, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _on_blob_tapped() -> void:
	_preview.jiggle(0.8)


func _configure_preview() -> void:
	_preview.hat_id = ""
	_preview.headroom = 0.2 if Save.equipped("hat") != "none" else 0.0
	_preview.configure(Save.equipped("skin"), Save.equipped("eyes"), "", "idle")


func _on_equipped(kind: String, _id: String) -> void:
	if kind == "skin" or kind == "eyes" or kind == "hat":
		_configure_preview()
	elif kind == "theme" and _bg != null:
		_bg.set_theme(Save.equipped("theme"), false)


## Android back on the menu: ask before quitting.
func on_back() -> bool:
	if get_tree().get_nodes_in_group("ui_dialog").size() > 0:
		return true
	DialogScript.open(self, "Leaving already?", "Your blob will miss you!", [
		["STAY", "accent", Callable()],
		["QUIT", "danger", func() -> void:
			Save.flush()
			get_tree().quit()],
	])
	return true


## Test hook: name -> Button
func get_buttons() -> Dictionary:
	return _buttons
