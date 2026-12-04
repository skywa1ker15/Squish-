extends Control
## Main menu: equipped-theme background, wobbly logo, big live blob of the equipped skin/eyes (tap to jiggle),
## PLAY, DAILY (badge), COLLECTION / THEMES / MISSIONS / STATS tiles, SETTINGS, coin pill, best score.

const LogoScript := preload("res://scripts/ui/logo.gd")
const BackdropScript := preload("res://scripts/ui/ui_backdrop.gd")
const DialogScript := preload("res://scripts/ui/ui_dialog.gd")

var _preview: BlobPreview
var _daily_badge: Control
var _bg: Node
var _buttons := {}
var _t := 0.0
var _play: Button


func setup(_params: Dictionary) -> void:
	pass


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_build_background()
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := UiKit.safe_margins(get_viewport())
	margin.add_theme_constant_override("margin_left", int(28 + sm.x))
	margin.add_theme_constant_override("margin_right", int(28 + sm.z))
	margin.add_theme_constant_override("margin_top", int(24 + sm.y))
	margin.add_theme_constant_override("margin_bottom", int(30 + sm.w))
	add_child(margin)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 0)
	margin.add_child(col)

	# --- top bar: settings | best | coins
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 14)
	col.add_child(top)
	var settings := UiKit.icon_button("settings", "secondary", 96)
	settings.pressed.connect(func() -> void: Router.goto("settings"))
	top.add_child(settings)
	_buttons["settings"] = settings
	UiKit.pop_in(settings, 0.1)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(sp)
	var pill := UiKit.coin_pill()
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(pill)
	UiKit.pop_in(pill, 0.15)

	# --- logo + best
	var logo: Control = LogoScript.new()
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(logo)
	UiKit.pop_in(logo, 0.05)
	var best := UiKit.chip("BEST  %s" % UiKit.fmt(Save.best_score), Color(0.3, 0.06, 0.26, 0.42), Color.WHITE, "trophy", 28)
	best.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	best.visible = Save.best_score > 0
	col.add_child(best)
	UiKit.pop_in(best, 0.2)

	# --- blob stage
	var stage := Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.custom_minimum_size = Vector2(0, 330)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(stage)
	_preview = BlobPreview.new()
	_preview.interactive = true
	_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview.blob_scale = 0.95
	_preview.configure(Save.equipped("skin"), Save.equipped("eyes"), "", "idle")
	stage.add_child(_preview)
	_preview.tapped.connect(_on_blob_tapped)

	# --- play
	_play = UiKit.icon_text_button("play", "PLAY", "primary", 66, Vector2(0, 150))
	_play.size_flags_horizontal = Control.SIZE_FILL
	_play.pressed.connect(func() -> void: Router.goto("game", {"mode": "endless"}))
	col.add_child(_play)
	_buttons["play"] = _play
	UiKit.pop_in(_play, 0.25)
	col.add_child(_gap(22))

	# --- daily
	var daily := UiKit.icon_text_button("calendar", "DAILY CHALLENGE", "gold", 38, Vector2(0, 108))
	daily.pressed.connect(func() -> void: Router.goto("daily"))
	col.add_child(daily)
	_buttons["daily"] = daily
	_daily_badge = _badge()
	daily.add_child(_daily_badge)
	_daily_badge.position = Vector2(0, -10)
	daily.resized.connect(func() -> void: _daily_badge.position = Vector2(daily.size.x - 50, -14))
	UiKit.pop_in(daily, 0.32)
	col.add_child(_gap(22))

	# --- tiles
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(row)
	var tiles := [["collection", "shirt", "SKINS", "grape"], ["themes", "palette", "THEMES", "sky"],
		["missions", "flag", "MISSIONS", "accent"], ["stats", "chart", "STATS", "coral"]]
	var i := 0
	for t in tiles:
		var b := _tile(t[1], t[2], t[3])
		var target: String = t[0]
		b.pressed.connect(func() -> void: Router.goto(target))
		row.add_child(b)
		_buttons[target] = b
		UiKit.pop_in(b, 0.38 + i * 0.06)
		i += 1

	_refresh_badges()
	Save.equipped_changed.connect(_on_equipped)
	Save.coins_changed.connect(func(_c: int) -> void: _refresh_badges())
	if Progress.can_claim_daily_reward():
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


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _tile(icon_name: String, text: String, style: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 156)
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
	var ic := UiIcon.make(icon_name, 70, Color.WHITE)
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
	if _daily_badge != null:
		_daily_badge.visible = Progress.can_claim_daily_reward() or not bool(Progress.get_daily_challenge()["completed"])


func _nudge(b: Control) -> void:
	if not is_instance_valid(b):
		return
	b.pivot_offset = b.size * 0.5
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2(1.06, 0.94), 0.1)
	tw.tween_property(b, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _on_blob_tapped() -> void:
	_preview.jiggle(0.8)


func _on_equipped(kind: String, _id: String) -> void:
	if kind == "skin" or kind == "eyes":
		_preview.configure(Save.equipped("skin"), Save.equipped("eyes"), "", "idle")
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
