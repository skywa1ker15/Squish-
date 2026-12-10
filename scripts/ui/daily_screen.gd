extends "res://scripts/ui/screen_base.gd"
## Daily: today's challenge card (theme, modifier, objective, reward, PLAY) + 7-day login reward calendar with CLAIM.

const ItemPreview := preload("res://scripts/ui/item_preview.gd")
const DayTile := preload("res://scripts/ui/day_tile.gd")

var play_button: Button
var claim_button: Button
var _tiles: Array = []
var _timer_label: Label
var _claim_box: Control


func _build() -> void:
	add_header("DAILY")
	var box := add_scroll(20)
	var dc: Dictionary = Progress.get_daily_challenge()
	box.add_child(_challenge_card(dc))
	box.add_child(_calendar_card())


func _challenge_card(dc: Dictionary) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 44, 26)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	p.add_child(vb)
	var top := HBoxContainer.new()
	vb.add_child(top)
	var t := UiKit.label("TODAY'S CHALLENGE", 26, Color("e39a12"))
	t.add_theme_font_override("font", UiKit.font(700))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	var date := UiKit.label(_pretty_date(str(dc["date_key"])), 24, UiKit.C_MUTED)
	top.add_child(date)
	# theme preview with overlaid theme name
	var frame := Control.new()
	frame.custom_minimum_size = Vector2(0, 250)
	frame.clip_contents = true
	vb.add_child(frame)
	var bd: ColorRect = BackdropScript.new()
	frame.add_child(bd)
	bd.set_theme_id(dc["theme"])
	bd.set_vignette(0.0)
	var pv := ItemPreview.make("theme", dc["theme"], Vector2(16, 250))
	pv.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_child(pv)
	var tname := UiKit.chip(GameData.get_item("theme", dc["theme"]).get("name", ""), Color(UiKit.C_OUTLINE, 0.7), Color.WHITE, "palette", 26)
	tname.position = Vector2(16, 16)
	frame.add_child(tname)
	var mask := preload("res://scripts/ui/theme_card.gd")._CornerMask.new()
	mask.radius = 28.0
	mask.color = Color(1, 1, 1, 0.96)
	mask.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_child(mask)
	# modifier
	var mi: Dictionary = GameData.modifier_info(dc["modifier"])
	vb.add_child(_info_row(str(mi.get("icon", "star")), UiKit.C_GRAPE, str(mi["name"]), str(mi["desc"])))
	vb.add_child(_info_row("flag", UiKit.C_PINK, "Goal", str(dc["desc"])))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 16)
	vb.add_child(bottom)
	var rw := PanelContainer.new()
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color("fff3c4")
	rsb.set_corner_radius_all(30)
	rsb.content_margin_left = 22
	rsb.content_margin_right = 26
	rsb.anti_aliasing_size = 1.2
	rw.add_theme_stylebox_override("panel", rsb)
	var rh := HBoxContainer.new()
	rh.add_theme_constant_override("separation", 8)
	rw.add_child(rh)
	var rl := UiKit.label("REWARD", 22, Color("c77d00"))
	rl.add_theme_font_override("font", UiKit.font(700))
	rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rh.add_child(rl)
	rh.add_child(UiKit.price_tag(int(dc["reward"]), 32, UiKit.C_TEXT))
	bottom.add_child(rw)
	if bool(dc["completed"]):
		play_button = UiKit.icon_text_button("check", "DONE · PLAY", "accent", 32, Vector2(0, 100))
	else:
		play_button = UiKit.icon_text_button("play", "PLAY", "primary", 40, Vector2(0, 100))
	play_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_button.pressed.connect(func() -> void: Router.goto("game", {"mode": "daily"}))
	bottom.add_child(play_button)
	var foot := "Completed! Come back tomorrow for a new challenge." if bool(dc["completed"]) else "Reward is paid once per day. Play as often as you like!"
	if int(dc.get("best", 0)) > 0:
		foot = "Today's best: %s. %s" % [UiKit.fmt(int(dc["best"])), foot]
	var fl := UiKit.label(foot, 22, UiKit.C_MUTED)
	fl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(fl)
	UiKit.pop_in(p, 0.05)
	return p


func _info_row(icon_name: String, col: Color, title: String, desc: String) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(24)
	sb.border_color = col.darkened(0.18)
	sb.border_width_bottom = 5
	sb.set_content_margin_all(11)
	sb.content_margin_bottom = 15
	sb.anti_aliasing_size = 1.2
	pc.add_theme_stylebox_override("panel", sb)
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ic := UiIcon.make(icon_name, 44, Color.WHITE)
	ic.shadow = true
	ic.shadow_color = Color(col.darkened(0.45), 0.45)
	pc.add_child(ic)
	hb.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", -2)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	var t := UiKit.label(title, 30, UiKit.C_TEXT)
	t.add_theme_font_override("font", UiKit.font(700))
	vb.add_child(t)
	var d := UiKit.label(desc, 24, UiKit.C_MUTED)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(d)
	return hb


func _calendar_card() -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 44, 26)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	p.add_child(vb)
	var top := HBoxContainer.new()
	vb.add_child(top)
	var t := UiKit.label("DAILY REWARDS", 26, UiKit.C_PINK.darkened(0.05))
	t.add_theme_font_override("font", UiKit.font(700))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	var sk := UiKit.label("Log in every day!", 22, UiKit.C_MUTED)
	top.add_child(sk)
	var rows: Array = []
	for r in 2:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		vb.add_child(hb)
		rows.append(hb)
	for d in range(1, 8):
		var tile: Control = DayTile.new()
		tile.setup(d, Vector2(0, 150))
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.size_flags_stretch_ratio = 2.08 if d == 7 else 1.0
		rows[0 if d <= 4 else 1].add_child(tile)
		_tiles.append(tile)
	_claim_box = VBoxContainer.new()
	(_claim_box as VBoxContainer).add_theme_constant_override("separation", 6)
	vb.add_child(_claim_box)
	claim_button = UiKit.icon_text_button("gift", "CLAIM", "gold", 40, Vector2(0, 104))
	claim_button.pressed.connect(_claim)
	_claim_box.add_child(claim_button)
	_timer_label = UiKit.label("", 24, UiKit.C_MUTED)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_claim_box.add_child(_timer_label)
	# v1.2 streak shield: one missed day per week doesn't break the login streak
	if Progress.has_method("streak_shield_ready"):
		var ready: bool = Progress.streak_shield_ready("login")
		var sh := UiKit.chip("Streak shield ready: 1 missed day / week is forgiven" if ready else "Streak shield used this week",
			UiKit.C_SKY if ready else Color("cdb9c6"), Color.WHITE, "shield", 19)
		sh.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_claim_box.add_child(sh)
	_refresh_calendar()
	UiKit.pop_in(p, 0.14)
	return p


func _refresh_calendar() -> void:
	var can := Progress.can_claim_daily_reward()
	var day := Progress.daily_reward_day()
	var claimed := Progress.daily_reward_claimed_count()
	for i in _tiles.size():
		var d := i + 1
		var state := "future"
		if d <= claimed:
			state = "claimed"
		elif d == day and can:
			state = "today"
		_tiles[i].set_state(state)
	claim_button.disabled = not can
	if can:
		claim_button.get_meta("label").text = "CLAIM DAY %d" % day
	else:
		claim_button.get_meta("label").text = "CLAIMED"
	_update_timer()


func _update_timer() -> void:
	if Progress.can_claim_daily_reward():
		var day := Progress.daily_reward_day()
		_timer_label.text = "Day %d reward is ready!" % day if day > 1 else "Start your streak today!"
	else:
		var s := Progress.seconds_to_midnight()
		_timer_label.text = "Next reward in %02d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]


var _acc := 0.0


func _process(delta: float) -> void:
	_acc += delta
	if _acc >= 1.0 and _timer_label != null:
		_acc = 0.0
		_update_timer()


func _claim() -> void:
	if not Progress.can_claim_daily_reward():
		Audio.play_sfx("error")
		return
	var r: Dictionary = Progress.claim_daily_reward()
	if r.is_empty():
		return
	Audio.play_sfx("reward")
	Audio.haptic("success")
	var tile: Control = _tiles[int(r["day"]) - 1]
	var c := tile.get_global_rect().get_center()
	confetti_burst(c, 80)
	_refresh_calendar()
	tile.celebrate()
	Notify.toast("+%d Goo  ·  Day %d reward" % [int(r["coins"]), int(r["day"])], Color("ffb31a"), "coin")
	var item: Dictionary = r.get("item", {})
	if not item.is_empty():
		Notify.unlock(item["kind"], item["id"])


func _pretty_date(key: String) -> String:
	var parts := key.split("-")
	if parts.size() != 3:
		return key
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%s %d" % [months[clampi(int(parts[1]) - 1, 0, 11)], int(parts[2])]
